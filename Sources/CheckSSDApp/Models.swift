import Foundation

enum CheckState: Equatable {
    case idle
    case scanning
    case running
    case cancelling
    case completed
    case failed
}

struct FileItem: Identifiable, Sendable {
    let id = UUID()
    let url: URL
    let size: Int64
}

struct ScanResult: Sendable {
    var files: [FileItem]
    var errors: [LogEntry]

    var totalBytes: Int64 {
        files.reduce(0) { $0 + $1.size }
    }
}

struct CheckProgress: Equatable {
    var totalFiles = 0
    var processedFiles = 0
    var totalBytes: Int64 = 0
    var processedBytes: Int64 = 0
    var readErrorCount = 0
    var checksumMismatchCount = 0
    var scanErrorCount = 0
    var currentPath: String?

    var fractionCompleted: Double {
        guard totalBytes > 0 else {
            return totalFiles == 0 ? 0 : 1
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

struct FileHashResult: Sendable {
    let hash: FileHash
    let bytesRead: Int64
}

enum CheckError: Error, LocalizedError {
    case noFolderSelected
    case securityScopeDenied(URL)

    var errorDescription: String? {
        switch self {
        case .noFolderSelected:
            "フォルダが選択されていません。"
        case let .securityScopeDenied(url):
            "フォルダへのアクセス許可を開始できませんでした: \(url.path)"
        }
    }
}
