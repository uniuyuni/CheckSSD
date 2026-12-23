import Foundation

extension Int64 {
    var byteCountText: String {
        ByteCountFormatter.string(fromByteCount: self, countStyle: .file)
    }
}

extension DateFormatter {
    static let logTime = fixed("HH:mm:ss")
    static let logFileName = fixed("yyyyMMdd-HHmmss")
    static let logFileLine = fixed("yyyy-MM-dd HH:mm:ss")

    private static func fixed(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter
    }
}

func estimateRemaining(processedBytes: Int64, totalBytes: Int64, elapsed: TimeInterval) -> TimeInterval? {
    guard totalBytes > 0, processedBytes > 0, elapsed > 0 else {
        return nil
    }

    return Double(max(0, totalBytes - processedBytes)) * elapsed / Double(processedBytes)
}

extension TimeInterval {
    var durationText: String {
        guard isFinite, self >= 0 else {
            return "計算中"
        }

        let totalSeconds = Int(self.rounded())
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60

        if hours > 0 {
            return "\(hours)時間\(minutes)分"
        }

        if minutes > 0 {
            return "\(minutes)分\(seconds)秒"
        }

        return "\(seconds)秒"
    }
}
