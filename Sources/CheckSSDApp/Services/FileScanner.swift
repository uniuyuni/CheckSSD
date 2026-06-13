import Foundation

struct FileScanner: Sendable {
    func scan(folderURL: URL) -> ScanResult {
        var files: [FileItem] = []
        var errors: [LogEntry] = []

        let keys: [URLResourceKey] = [
            .isRegularFileKey,
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .fileSizeKey,
            .totalFileAllocatedSizeKey
        ]

        guard let enumerator = FileManager.default.enumerator(
            at: folderURL,
            includingPropertiesForKeys: keys,
            options: [],
            errorHandler: { url, error in
                errors.append(LogEntry(.error, "スキャンエラー: \(url.path) - \(error.localizedDescription)"))
                return true
            }
        ) else {
            errors.append(LogEntry(.error, "フォルダを列挙できません: \(folderURL.path)"))
            return ScanResult(files: files, errors: errors)
        }

        for case let url as URL in enumerator {
            if Task.isCancelled {
                errors.append(LogEntry(.warning, "スキャンをキャンセルしました。"))
                break
            }

            do {
                let values = try url.resourceValues(forKeys: Set(keys))

                if values.isSymbolicLink == true {
                    continue
                }

                guard values.isRegularFile == true else {
                    continue
                }

                let size = Int64(values.fileSize ?? values.totalFileAllocatedSize ?? 0)
                files.append(FileItem(url: url, size: max(0, size)))
            } catch {
                errors.append(LogEntry(.error, "メタデータ取得エラー: \(url.path) - \(error.localizedDescription)"))
            }
        }

        return ScanResult(files: files, errors: errors)
    }
}
