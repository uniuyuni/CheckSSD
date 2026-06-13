import Foundation

@MainActor
final class CheckViewModel: ObservableObject {
    @Published var selectedFolderURL: URL?
    @Published var checksumEnabled = false
    @Published var parallelEnabled = false
    @Published var state: CheckState = .idle
    @Published var progress = CheckProgress()
    @Published var logs: [LogEntry] = []
    @Published var estimatedRemainingSeconds: TimeInterval?

    private let folderSelectionService = FolderSelectionService()
    private let runner = RefreshRunner()
    private var task: Task<Void, Never>?
    private let maxLogCount = 1_000
    private var runStartedAt: Date?

    var canStart: Bool {
        selectedFolderURL != nil && (state == .idle || state == .completed || state == .failed)
    }

    var canCancel: Bool {
        state == .scanning || state == .running
    }

    var canUsePrimaryButton: Bool {
        canStart || canCancel
    }

    var primaryButtonTitle: String {
        canCancel || state == .cancelling ? "キャンセル" : "開始"
    }

    var primaryButtonSystemImage: String {
        canCancel || state == .cancelling ? "xmark.circle.fill" : "play.fill"
    }

    var selectedFolderText: String {
        selectedFolderURL?.path ?? "フォルダ未選択"
    }

    var estimatedRemainingText: String {
        guard state == .running || state == .scanning else {
            return "-"
        }

        guard let estimatedRemainingSeconds else {
            return "計算中"
        }

        return estimatedRemainingSeconds.durationText
    }

    var stateText: String {
        switch state {
        case .idle:
            "待機中"
        case .scanning:
            "スキャン中"
        case .running:
            "実行中"
        case .cancelling:
            "停止中"
        case .completed:
            "完了"
        case .failed:
            "失敗"
        }
    }

    func selectFolder() {
        guard !canCancel else {
            appendLog(.warning, "実行中はフォルダを変更できません。")
            return
        }

        if let url = folderSelectionService.selectFolder() {
            selectedFolderURL = url
            state = .idle
            resetProgress()
            appendLog(.info, "フォルダ選択: \(url.path)")
        }
    }

    func start() {
        guard let folderURL = selectedFolderURL else {
            appendLog(.warning, "先にフォルダを選択してください。")
            return
        }

        guard canStart else {
            return
        }

        resetProgress()
        runStartedAt = Date()
        let parallelism = parallelEnabled ? 2 : 1
        appendLog(.info, "開始します。Checksum: \(checksumEnabled ? "有効" : "無効"), 並列処理: \(parallelEnabled ? "ON (2)" : "OFF")")

        task?.cancel()
        task = Task { [weak self] in
            guard let self else { return }

            let didAccess = folderURL.startAccessingSecurityScopedResource()
            defer {
                if didAccess {
                    folderURL.stopAccessingSecurityScopedResource()
                }
            }

            await runner.run(
                folderURL: folderURL,
                checksumEnabled: checksumEnabled,
                parallelism: parallelism,
                onState: { [weak self] newState in
                    self?.state = newState
                    if newState == .completed || newState == .failed {
                        self?.estimatedRemainingSeconds = nil
                    }
                },
                onProgressPrepared: { [weak self] totalFiles, totalBytes, scanErrors in
                    guard let self else { return }
                    self.progress.totalFiles = totalFiles
                    self.progress.totalBytes = totalBytes
                    self.progress.scanErrorCount = scanErrors
                },
                onCurrentFile: { [weak self] path in
                    self?.progress.currentPath = path
                },
                onBytesRead: { [weak self] bytes in
                    guard let self else { return }
                    self.progress.processedBytes = min(self.progress.totalBytes, self.progress.processedBytes + bytes)
                    self.updateEstimatedRemainingTime()
                },
                onFileProcessed: { [weak self] in
                    guard let self else { return }
                    self.progress.processedFiles += 1
                },
                onReadError: { [weak self] in
                    self?.progress.readErrorCount += 1
                },
                onChecksumMismatch: { [weak self] in
                    self?.progress.checksumMismatchCount += 1
                },
                onScanErrors: { [weak self] count in
                    self?.progress.scanErrorCount = count
                },
                onLog: { [weak self] entry in
                    self?.appendLog(entry)
                }
            )
        }
    }

    func primaryAction() {
        if canCancel {
            cancel()
        } else {
            start()
        }
    }

    func cancel() {
        guard canCancel else {
            return
        }

        state = .cancelling
        appendLog(.warning, "停止要求を受け付けました。")
        task?.cancel()
    }

    func clearLog() {
        logs.removeAll()
    }

    private func resetProgress() {
        progress = CheckProgress()
        estimatedRemainingSeconds = nil
        runStartedAt = nil
    }

    private func updateEstimatedRemainingTime() {
        guard let runStartedAt, progress.totalBytes > 0, progress.processedBytes > 0 else {
            estimatedRemainingSeconds = nil
            return
        }

        let elapsed = Date().timeIntervalSince(runStartedAt)
        guard elapsed > 0 else {
            estimatedRemainingSeconds = nil
            return
        }

        let bytesPerSecond = Double(progress.processedBytes) / elapsed
        guard bytesPerSecond > 0 else {
            estimatedRemainingSeconds = nil
            return
        }

        let remainingBytes = max(0, progress.totalBytes - progress.processedBytes)
        estimatedRemainingSeconds = Double(remainingBytes) / bytesPerSecond
    }

    private func appendLog(_ level: LogEntry.Level, _ message: String) {
        appendLog(LogEntry(level, message))
    }

    private func appendLog(_ entry: LogEntry) {
        logs.append(entry)
        if logs.count > maxLogCount {
            logs.removeFirst(logs.count - maxLogCount)
        }
    }
}
