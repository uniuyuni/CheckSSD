import CryptoKit
import Foundation

struct FileHashReader: Sendable {
    let chunkSize: Int

    init(chunkSize: Int = 4 * 1024 * 1024) {
        self.chunkSize = chunkSize
    }

    func readHash(
        url: URL,
        progress: (Int) async -> Void
    ) async throws -> FileHashResult {
        let handle = try FileHandle(forReadingFrom: url)
        defer {
            try? handle.close()
        }

        let descriptor = handle.fileDescriptor
        // Without this a second pass would be served from the page cache instead of the SSD.
        guard fcntl(descriptor, F_NOCACHE, 1) != -1 else {
            throw currentPOSIXError()
        }

        let before = try stamp(descriptor)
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
        return FileHashResult(
            hash: FileHash(bytes: Array(digest)),
            bytesRead: bytesRead,
            before: before,
            after: try stamp(descriptor)
        )
    }

    private func stamp(_ descriptor: Int32) throws -> FileStamp {
        var info = stat()
        guard fstat(descriptor, &info) == 0 else {
            throw currentPOSIXError()
        }

        return FileStamp(
            size: info.st_size,
            modifiedSeconds: info.st_mtimespec.tv_sec,
            modifiedNanoseconds: info.st_mtimespec.tv_nsec
        )
    }

    private func currentPOSIXError() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
}
