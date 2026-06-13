import Foundation

struct RefreshRunner: Sendable {
    private let scanner: FileScanner
    private let reader: FileHashReader

    init(scanner: FileScanner = FileScanner(), reader: FileHashReader = FileHashReader()) {
        self.scanner = scanner
        self.reader = reader
    }

    func run(
        folderURL: URL,
        checksumEnabled: Bool,
        parallelism: Int,
        onState: @escaping @Sendable @MainActor (CheckState) -> Void,
        onProgressPrepared: @escaping @Sendable @MainActor (Int, Int64, Int) -> Void,
        onCurrentFile: @escaping @Sendable @MainActor (String?) -> Void,
        onBytesRead: @escaping @Sendable @MainActor (Int64) -> Void,
        onFileProcessed: @escaping @Sendable @MainActor () -> Void,
        onReadError: @escaping @Sendable @MainActor () -> Void,
        onChecksumMismatch: @escaping @Sendable @MainActor () -> Void,
        onScanErrors: @escaping @Sendable @MainActor (Int) -> Void,
        onLog: @escaping @Sendable @MainActor (LogEntry) -> Void
    ) async {
        await onState(.scanning)
        await onLog(LogEntry(.info, "スキャン開始: \(folderURL.path)"))

        let scanResult = scanner.scan(folderURL: folderURL)
        let passCount = checksumEnabled ? 2 : 1
        let totalWorkBytes = scanResult.totalBytes * Int64(passCount)

        await onProgressPrepared(scanResult.files.count, totalWorkBytes, scanResult.errors.count)
        await onScanErrors(scanResult.errors.count)

        for error in scanResult.errors {
            await onLog(error)
        }

        if Task.isCancelled {
            await onState(.completed)
            await onLog(LogEntry(.warning, "開始前にキャンセルされました。"))
            return
        }

        await onState(.running)
        await onLog(LogEntry(.info, "対象ファイル数: \(scanResult.files.count), 総読み込み量: \(totalWorkBytes.byteCountText)"))

        do {
            if max(1, parallelism) == 1 {
                try await processSequentially(
                    files: scanResult.files,
                    checksumEnabled: checksumEnabled,
                    onCurrentFile: onCurrentFile,
                    onBytesRead: onBytesRead,
                    onFileProcessed: onFileProcessed,
                    onReadError: onReadError,
                    onChecksumMismatch: onChecksumMismatch,
                    onLog: onLog
                )
            } else {
                try await processInParallel(
                    files: scanResult.files,
                    checksumEnabled: checksumEnabled,
                    parallelism: min(2, max(1, parallelism)),
                    onCurrentFile: onCurrentFile,
                    onBytesRead: onBytesRead,
                    onFileProcessed: onFileProcessed,
                    onReadError: onReadError,
                    onChecksumMismatch: onChecksumMismatch,
                    onLog: onLog
                )
            }
        } catch is CancellationError {
            await onState(.completed)
            await onCurrentFile(nil)
            await onLog(LogEntry(.warning, "キャンセルしました。"))
            return
        } catch {
            await onState(.failed)
            await onCurrentFile(nil)
            await onLog(LogEntry(.error, "処理を継続できません: \(error.localizedDescription)"))
            return
        }

        await onCurrentFile(nil)
        await onState(.completed)
        await onLog(LogEntry(.info, "完了しました。"))
    }

    private func processSequentially(
        files: [FileItem],
        checksumEnabled: Bool,
        onCurrentFile: @escaping @Sendable @MainActor (String?) -> Void,
        onBytesRead: @escaping @Sendable @MainActor (Int64) -> Void,
        onFileProcessed: @escaping @Sendable @MainActor () -> Void,
        onReadError: @escaping @Sendable @MainActor () -> Void,
        onChecksumMismatch: @escaping @Sendable @MainActor () -> Void,
        onLog: @escaping @Sendable @MainActor (LogEntry) -> Void
    ) async throws {
        for file in files {
            try Task.checkCancellation()
            let result = try await processFile(
                file,
                checksumEnabled: checksumEnabled,
                onCurrentFile: onCurrentFile,
                onBytesRead: onBytesRead
            )
            await apply(result, onFileProcessed: onFileProcessed, onReadError: onReadError, onChecksumMismatch: onChecksumMismatch, onLog: onLog)
        }
    }

    private func processInParallel(
        files: [FileItem],
        checksumEnabled: Bool,
        parallelism: Int,
        onCurrentFile: @escaping @Sendable @MainActor (String?) -> Void,
        onBytesRead: @escaping @Sendable @MainActor (Int64) -> Void,
        onFileProcessed: @escaping @Sendable @MainActor () -> Void,
        onReadError: @escaping @Sendable @MainActor () -> Void,
        onChecksumMismatch: @escaping @Sendable @MainActor () -> Void,
        onLog: @escaping @Sendable @MainActor (LogEntry) -> Void
    ) async throws {
        try await withThrowingTaskGroup(of: FileProcessResult.self) { group in
            var iterator = files.makeIterator()
            var runningTasks = 0

            func submitNext() {
                guard let file = iterator.next() else {
                    return
                }

                runningTasks += 1
                group.addTask {
                    try await processFile(
                        file,
                        checksumEnabled: checksumEnabled,
                        onCurrentFile: onCurrentFile,
                        onBytesRead: onBytesRead
                    )
                }
            }

            for _ in 0..<parallelism {
                submitNext()
            }

            while runningTasks > 0, let result = try await group.next() {
                runningTasks -= 1
                await apply(result, onFileProcessed: onFileProcessed, onReadError: onReadError, onChecksumMismatch: onChecksumMismatch, onLog: onLog)
                try Task.checkCancellation()
                submitNext()
            }
        }
    }

    private func processFile(
        _ file: FileItem,
        checksumEnabled: Bool,
        onCurrentFile: @escaping @Sendable @MainActor (String?) -> Void,
        onBytesRead: @escaping @Sendable @MainActor (Int64) -> Void
    ) async throws -> FileProcessResult {
        await onCurrentFile(file.url.path)

        do {
            let first = try await reader.readHash(url: file.url) { count in
                await onBytesRead(Int64(count))
            }

            if first.bytesRead < file.size {
                await onBytesRead(file.size - first.bytesRead)
            }

            var checksumMismatch = false
            var logs: [LogEntry] = []

            if checksumEnabled {
                let second = try await reader.readHash(url: file.url) { count in
                    await onBytesRead(Int64(count))
                }

                if second.bytesRead < file.size {
                    await onBytesRead(file.size - second.bytesRead)
                }

                if first.hash != second.hash {
                    checksumMismatch = true
                    logs.append(LogEntry(.error, "ハッシュ不一致: \(file.url.path)"))
                }
            }

            return FileProcessResult(readError: false, checksumMismatch: checksumMismatch, logs: logs)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return FileProcessResult(
                readError: true,
                checksumMismatch: false,
                logs: [LogEntry(.error, "読み込みエラー: \(file.url.path) - \(error.localizedDescription)")]
            )
        }
    }

    private func apply(
        _ result: FileProcessResult,
        onFileProcessed: @escaping @Sendable @MainActor () -> Void,
        onReadError: @escaping @Sendable @MainActor () -> Void,
        onChecksumMismatch: @escaping @Sendable @MainActor () -> Void,
        onLog: @escaping @Sendable @MainActor (LogEntry) -> Void
    ) async {
        if result.readError {
            await onReadError()
        }

        if result.checksumMismatch {
            await onChecksumMismatch()
        }

        for log in result.logs {
            await onLog(log)
        }

        await onFileProcessed()
    }
}

private struct FileProcessResult: Sendable {
    let readError: Bool
    let checksumMismatch: Bool
    let logs: [LogEntry]
}
