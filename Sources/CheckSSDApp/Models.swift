import Foundation

enum CheckState: Equatable, Sendable {
    case idle
    case scanning
    case running
    case cancelling
    case cancelled
    case completed
}

enum RunEvent: Sendable {
    case state(CheckState)
    case progress(CheckProgress)
    case log(LogEntry)
}

struct FileItem: Identifiable, Sendable {
    let id = UUID()
    let url: URL
    let size: Int64
}

struct ScanResult: Sendable {
    var files: [FileItem] = []
    var errors: [LogEntry] = []
    var notes: [LogEntry] = []
    var skippedCount = 0
    var symlinkCount = 0

    var totalBytes: Int64 {
        files.reduce(0) { $0 + $1.size }
    }
}

struct CheckProgress: Equatable, Sendable {
    var totalFiles = 0
    var processedFiles = 0
    var totalBytes: Int64 = 0
    var processedBytes: Int64 = 0
    var readErrorCount = 0
    var checksumMismatchCount = 0
    var changedCount = 0
    var skippedCount = 0
    var scanErrorCount = 0
    var symlinkCount = 0
    var currentPath: String?

    var fractionCompleted: Double {
        guard totalBytes > 0 else {
            return totalFiles == 0 ? 0 : Double(processedFiles) / Double(totalFiles)
        }

        return min(1, Double(processedBytes) / Double(totalBytes))
    }
}

struct LogEntry: Identifiable, Equatable, Sendable {
    enum Level: String, Sendable {
        case info = "INFO"
        case warning = "WARN"
        case error = "ERROR"
    }

    let id = UUID()
    let timestamp: Date
    let level: Level
    let message: String

    init(_ level: Level, _ message: String, timestamp: Date = Date()) {
        self.timestamp = timestamp
        self.level = level
        self.message = message
    }
}

struct FileHash: Equatable, Sendable {
    let bytes: [UInt8]

    var hexString: String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }
}

struct FileStamp: Equatable, Sendable {
    let size: Int64
    let modifiedSeconds: Int
    let modifiedNanoseconds: Int
}

struct FileHashResult: Sendable {
    let hash: FileHash
    let bytesRead: Int64
    let before: FileStamp
    let after: FileStamp
}
