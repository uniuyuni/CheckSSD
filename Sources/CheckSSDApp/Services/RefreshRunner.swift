import Foundation

struct RefreshRunner: Sendable {
    private let scanner: FileScanner
    private let reader: FileHashReader

    init(scanner: FileScanner = FileScanner(), reader: FileHashReader = FileHashReader()) {
        self.scanner = scanner
        self.reader = reader
    }

    /// The final `.state` event is always the last event sent.
    @concurrent
    func run(
        folderURL: URL,
        checksumEnabled: Bool,
        parallelism: Int,
        log: RunLog,
        onEvent: @escaping @Sendable @MainActor (RunEvent) -> Void
    ) async {
        let reporter = Reporter(log: log, onEvent: onEvent)
        await reporter.send(.state(.scanning))
        await reporter.log(.info, "開始します。Checksum: \(checksumEnabled ? "有効" : "無効"), 並列処理: \(parallelism > 1 ? "ON (2)" : "OFF")")

        // Never let a read download an iCloud file.
        if setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_PROCESS, IOPOL_MATERIALIZE_DATALESS_FILES_OFF) != 0 {
            await reporter.log(.warning, "クラウドファイルの自動ダウンロードを無効にできません: \(String(cString: strerror(errno)))")
        }

        await reporter.log(.info, "スキャン開始: \(folderURL.path)")

        let scan = scanner.scan(folderURL: folderURL)
        let passCount = checksumEnabled ? 2 : 1
        let totalWorkBytes = scan.totalBytes * Int64(passCount)

        await reporter.update(force: true) {
            $0.totalFiles = scan.files.count
            $0.totalBytes = totalWorkBytes
            $0.scanErrorCount = scan.errors.count
            $0.skippedCount = scan.skippedCount
            $0.symlinkCount = scan.symlinkCount
        }

        for entry in scan.errors + scan.notes {
            await reporter.log(entry)
        }

        if !Task.isCancelled {
            await reporter.send(.state(.running))
            await reporter.log(.info, "対象ファイル数: \(scan.files.count), 総読み込み量: \(totalWorkBytes.byteCountText)")

            await withTaskGroup(of: Void.self) { group in
                var iterator = scan.files.makeIterator()

                func submitNext() {
                    guard !Task.isCancelled, let file = iterator.next() else {
                        return
                    }

                    group.addTask {
                        await process(file, passCount: passCount, reporter: reporter)
                    }
                }

                for _ in 0..<min(2, max(1, parallelism)) {
                    submitNext()
                }

                while await group.next() != nil {
                    submitNext()
                }
            }
        }

        let cancelled = Task.isCancelled
        await reporter.finish(
            state: cancelled ? .cancelled : .completed,
            message: cancelled ? "キャンセルしました。" : "完了しました。"
        )
    }

    private func process(_ file: FileItem, passCount: Int, reporter: Reporter) async {
        let path = file.url.path
        await reporter.update { $0.currentPath = path }

        var countedBytes: Int64 = 0
        var entry: LogEntry?
        var countOutcome: @Sendable (inout CheckProgress) -> Void = { _ in }

        do {
            var passes: [FileHashResult] = []
            for _ in 0..<passCount {
                var passBytes: Int64 = 0
                passes.append(try await reader.readHash(url: file.url) { count in
                    let added = min(Int64(count), file.size - passBytes)
                    passBytes += added
                    countedBytes += added
                    await reporter.update { $0.processedBytes += added }
                })
            }

            let first = passes[0]
            let stable = passes.allSatisfy {
                $0.before == first.before && $0.after == first.before && $0.bytesRead == file.size
            }

            if !stable {
                countOutcome = { $0.changedCount += 1 }
                entry = LogEntry(.warning, "読み込み中に変更: \(path)")
            } else if passes.contains(where: { $0.hash != first.hash }) {
                countOutcome = { $0.checksumMismatchCount += 1 }
                entry = LogEntry(.error, "ハッシュ不一致: \(path)")
            }
        } catch is CancellationError {
            return
        } catch {
            switch ReadFailure(error) {
            case .inaccessible:
                countOutcome = { $0.skippedCount += 1 }
                entry = LogEntry(.warning, "アクセス不可/消失: \(path) - \(errorDetail(error))")
            case .cloudOnly:
                countOutcome = { $0.skippedCount += 1 }
                entry = LogEntry(.warning, "クラウドのみのためスキップ: \(path) - \(errorDetail(error))")
            case .readError:
                countOutcome = { $0.readErrorCount += 1 }
                entry = LogEntry(.error, "読み込みエラー: \(path) - \(errorDetail(error))")
            }
        }

        let remainder = file.size * Int64(passCount) - countedBytes
        let count = countOutcome
        if let entry {
            await reporter.log(entry)
        }
        await reporter.update(force: entry != nil) {
            $0.processedBytes += remainder
            $0.processedFiles += 1
            count(&$0)
        }
    }
}

/// Collects progress off the main actor and forwards it at most every 0.1 s.
private actor Reporter {
    private let runLog: RunLog
    private let onEvent: @Sendable @MainActor (RunEvent) -> Void
    private let interval: Duration = .milliseconds(100)
    private var progress = CheckProgress()
    private var lastSent: ContinuousClock.Instant?
    private var trailing: Task<Void, Never>?
    private var finished = false

    init(log: RunLog, onEvent: @escaping @Sendable @MainActor (RunEvent) -> Void) {
        runLog = log
        self.onEvent = onEvent
    }

    func send(_ event: RunEvent) async {
        await onEvent(event)
    }

    func log(_ level: LogEntry.Level, _ message: String) async {
        await log(LogEntry(level, message))
    }

    func log(_ entry: LogEntry) async {
        let warning = runLog.append(entry)
        await send(.log(entry))
        if let warning {
            await send(.log(warning))
        }
    }

    func update(force: Bool = false, _ change: @Sendable (inout CheckProgress) -> Void) async {
        change(&progress)

        if force || lastSent.map({ $0.duration(to: .now) >= interval }) ?? true {
            await flush()
        } else if trailing == nil {
            // Keeps the current path up to date even if a read then stalls.
            trailing = Task {
                try? await Task.sleep(for: interval)
                await flushTrailing()
            }
        }
    }

    func finish(state: CheckState, message: String) async {
        finished = true
        trailing?.cancel()
        progress.currentPath = nil
        await flush()
        await log(.info, message)
        await log(.info, "サマリ: ファイル \(progress.processedFiles)/\(progress.totalFiles), 読み込みエラー \(progress.readErrorCount), ハッシュ不一致 \(progress.checksumMismatchCount), 読み込み中に変更 \(progress.changedCount), スキップ \(progress.skippedCount), スキャンエラー \(progress.scanErrorCount), シンボリックリンク(対象外) \(progress.symlinkCount), ログ: \(runLog.isWritable ? runLog.url.path : "保存できませんでした")")
        await send(.state(state))
    }

    private func flush() async {
        lastSent = .now
        await send(.progress(progress))
    }

    private func flushTrailing() async {
        trailing = nil
        if !finished {
            await flush()
        }
    }
}
