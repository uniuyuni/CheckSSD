import Foundation

extension Int64 {
    var byteCountText: String {
        ByteCountFormatter.string(fromByteCount: self, countStyle: .file)
    }
}

extension DateFormatter {
    static let logTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()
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
