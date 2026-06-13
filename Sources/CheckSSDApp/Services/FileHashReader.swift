import CryptoKit
import Foundation

struct FileHashReader: Sendable {
    let chunkSize: Int

    init(chunkSize: Int = 4 * 1024 * 1024) {
        self.chunkSize = chunkSize
    }

    func readHash(
        url: URL,
        progress: @Sendable (Int) async -> Void
    ) async throws -> FileHashResult {
        let handle = try FileHandle(forReadingFrom: url)
        defer {
            try? handle.close()
        }

        var context = SHA256()
        var bytesRead: Int64 = 0

        while true {
            try Task.checkCancellation()

            let data = try handle.read(upToCount: chunkSize) ?? Data()
            if data.isEmpty {
                break
            }

            context.update(data: data)
            bytesRead += Int64(data.count)
            await progress(data.count)
        }

        let digest = context.finalize()
        return FileHashResult(hash: FileHash(bytes: Array(digest)), bytesRead: bytesRead)
    }
}
