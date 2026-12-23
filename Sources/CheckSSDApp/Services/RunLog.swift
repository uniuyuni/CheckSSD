import Foundation

/// Appends every log entry of one run to a file.
final class RunLog: @unchecked Sendable {
    static let defaultDirectory = FileManager.default
        .urls(for: .libraryDirectory, in: .userDomainMask)[0]
        .appending(path: "Logs/CheckSSD", directoryHint: .isDirectory)

    let url: URL
    private let lock = NSLock()
    private var handle: FileHandle?
    private var pendingFailure: String?

    init(directory: URL = RunLog.defaultDirectory, date: Date = Date()) {
        url = directory.appending(path: "\(DateFormatter.logFileName.string(from: date)).log")

        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let descriptor = open(url.path, O_WRONLY | O_CREAT | O_APPEND, 0o644)
            guard descriptor >= 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        } catch {
            pendingFailure = error.localizedDescription
        }
    }

    var isWritable: Bool {
        lock.withLock { handle != nil }
    }

    /// Returns a warning to show, once, if the file cannot be written.
    func append(_ entry: LogEntry) -> LogEntry? {
        lock.withLock {
            if let handle {
                let line = "\(DateFormatter.logFileLine.string(from: entry.timestamp)) \(entry.level.rawValue) \(entry.message)\n"
                do {
                    try handle.write(contentsOf: Data(line.utf8))
                } catch {
                    self.handle = nil
                    pendingFailure = error.localizedDescription
                }
            }

            defer { pendingFailure = nil }
            return pendingFailure.map { LogEntry(.warning, "ログファイルに書き込めません: \($0)") }
        }
    }
}
