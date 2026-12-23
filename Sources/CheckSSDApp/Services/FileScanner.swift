import Foundation

struct FileScanner: Sendable {
    func scan(folderURL: URL) -> ScanResult {
        var result = ScanResult()
        var errors: [LogEntry] = []

        let keys: [URLResourceKey] = [.isVolumeKey, .volumeIdentifierKey]
        let rootVolume = (try? folderURL.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier

        guard let enumerator = FileManager.default.enumerator(
            at: folderURL,
            includingPropertiesForKeys: keys,
            options: [],
            errorHandler: { url, error in
                errors.append(LogEntry(.error, "スキャンエラー: \(url.path) - \(error.localizedDescription)"))
                return true
            }
        ) else {
            result.errors = [LogEntry(.error, "フォルダを列挙できません: \(folderURL.path)")]
            return result
        }

        for case let url as URL in enumerator {
            if Task.isCancelled {
                break
            }

            var info = stat()
            guard lstat(url.path, &info) == 0 else {
                errors.append(LogEntry(.error, "メタデータ取得エラー: \(url.path) - \(String(cString: strerror(errno)))"))
                continue
            }

            switch info.st_mode & S_IFMT {
            case S_IFDIR:
                let values = try? url.resourceValues(forKeys: Set(keys))
                var otherVolume = values?.isVolume == true
                if let rootVolume, let volume = values?.volumeIdentifier, !volume.isEqual(rootVolume) {
                    otherVolume = true
                }
                // Volume IDs alone are not enough: /System/Volumes/Data reports the same ID as /.
                if otherVolume {
                    enumerator.skipDescendants()
                    result.notes.append(LogEntry(.info, "別ボリュームをスキップ: \(url.path)"))
                }
            case S_IFREG:
                if info.st_flags & UInt32(SF_DATALESS) != 0 {
                    result.skippedCount += 1
                    result.notes.append(LogEntry(.warning, "クラウドのみのためスキップ: \(url.path)"))
                } else {
                    result.files.append(FileItem(url: url, size: info.st_size))
                }
            case S_IFLNK:
                var target = stat()
                if stat(url.path, &target) != 0, errno == ENOENT || errno == ELOOP || errno == ENOTDIR {
                    errors.append(LogEntry(.error, "壊れたシンボリックリンク: \(url.path)"))
                } else {
                    result.symlinkCount += 1
                }
            default:
                break
            }
        }

        result.errors = errors
        return result
    }
}
