import Foundation
import Testing
@testable import CheckSSDApp

private func makeTempDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "CheckSSDTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func pattern(_ count: Int) -> Data {
    Data((0..<count).map { UInt8(truncatingIfNeeded: $0 &* 31) })
}

@Test func fractionCompletedEdgeCases() {
    #expect(CheckProgress().fractionCompleted == 0)
    #expect(CheckProgress(totalFiles: 4, processedFiles: 1).fractionCompleted == 0.25)
    #expect(CheckProgress(totalBytes: 10, processedBytes: 5).fractionCompleted == 0.5)
}

@Test func durationText() {
    #expect(TimeInterval(0).durationText == "0秒")
    #expect(TimeInterval(59).durationText == "59秒")
    #expect(TimeInterval(3600).durationText == "1時間0分")
    #expect(TimeInterval.infinity.durationText == "計算中")
    #expect(TimeInterval(-1).durationText == "計算中")
}

@Test func remainingTimeEstimate() {
    #expect(estimateRemaining(processedBytes: 25, totalBytes: 100, elapsed: 10) == 30)
    #expect(estimateRemaining(processedBytes: 0, totalBytes: 100, elapsed: 10) == nil)
    #expect(estimateRemaining(processedBytes: 1, totalBytes: 100, elapsed: 0) == nil)
}

@Test func readFailureClassification() {
    #expect(ReadFailure(POSIXError(.EIO)) == .readError)
    #expect(ReadFailure(CocoaError(.fileReadUnknown, userInfo: [NSUnderlyingErrorKey: POSIXError(.EIO)])) == .readError)
    #expect(ReadFailure(CocoaError(.fileReadNoPermission)) == .inaccessible)
    #expect(ReadFailure(CocoaError(.fileReadNoSuchFile)) == .inaccessible)
}

@Test func scannerClassifiesEntries() throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    try pattern(10).write(to: root.appending(path: "regular"))
    try Data().write(to: root.appending(path: ".empty"))
    try FileManager.default.createDirectory(at: root.appending(path: "sub"), withIntermediateDirectories: false)
    try pattern(3).write(to: root.appending(path: "sub/nested"))
    try FileManager.default.createSymbolicLink(atPath: root.appending(path: "link").path, withDestinationPath: "regular")
    try FileManager.default.createSymbolicLink(atPath: root.appending(path: "broken").path, withDestinationPath: "missing")

    let scan = FileScanner().scan(folderURL: root)

    #expect(Set(scan.files.map(\.url.lastPathComponent)) == ["regular", ".empty", "nested"])
    #expect(scan.totalBytes == 13)
    #expect(scan.symlinkCount == 1)
    #expect(scan.errors.count == 1)
    #expect(scan.errors.first?.message.contains("broken") == true)
}

@MainActor
private final class Events {
    var all: [RunEvent] = []
}

@MainActor
@Test func runnerEndToEnd() async throws {
    let root = try makeTempDirectory()
    let logs = try makeTempDirectory()
    defer {
        try? FileManager.default.removeItem(at: root)
        try? FileManager.default.removeItem(at: logs)
    }
    for index in 0..<4 {
        try pattern(1000 * index).write(to: root.appending(path: "file\(index)"))
    }
    let locked = root.appending(path: "locked")
    try pattern(500).write(to: locked)
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: locked.path)

    let events = Events()
    let log = RunLog(directory: logs)
    await RefreshRunner().run(folderURL: root, checksumEnabled: true, parallelism: 2, log: log) {
        events.all.append($0)
    }

    let progress = try #require(events.all.compactMap { if case let .progress(value) = $0 { value } else { nil } }.last)
    #expect(progress.totalFiles == 5)
    #expect(progress.processedFiles == 5)
    #expect(progress.totalBytes == 13000)
    #expect(progress.processedBytes == progress.totalBytes)
    #expect(progress.skippedCount == 1)
    #expect(progress.readErrorCount == 0)
    #expect(progress.checksumMismatchCount == 0)
    #expect(progress.changedCount == 0)
    #expect(progress.currentPath == nil)
    guard case .state(.completed) = events.all.last else {
        Issue.record("final event is not .completed")
        return
    }
    let written = try String(contentsOf: log.url, encoding: .utf8)
    #expect(written.contains("EACCES"))
    #expect(written.contains("サマリ: ファイル 5/5"))
}

@Test func hashIsIndependentOfChunkSize() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appending(path: "file")
    try pattern(1000).write(to: file)

    let small = try await FileHashReader(chunkSize: 7).readHash(url: file) { _ in }
    let large = try await FileHashReader().readHash(url: file) { _ in }

    #expect(small.hash == large.hash)
    #expect(small.bytesRead == 1000)
}

@MainActor
@Test func cancelledRunEndsAsCancelled() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    try pattern(10).write(to: root.appending(path: "file"))

    let events = Events()
    let task = Task {
        await RefreshRunner().run(folderURL: root, checksumEnabled: false, parallelism: 1, log: RunLog(directory: root.appending(path: "logs"))) {
            events.all.append($0)
        }
    }
    task.cancel()
    await task.value

    guard case .state(.cancelled) = events.all.last else {
        Issue.record("final event is not .cancelled")
        return
    }
}

@Test func changeDuringReadShowsInStamps() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appending(path: "file")
    try pattern(100).write(to: file)

    var appended = false
    let result = try await FileHashReader(chunkSize: 10).readHash(url: file) { _ in
        guard !appended, let handle = try? FileHandle(forWritingTo: file) else { return }
        appended = true
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Data([1]))
        try? handle.close()
    }

    #expect(result.before != result.after)
    #expect(result.bytesRead == 101)
}

private func residentFraction(_ url: URL, size: Int) throws -> Double {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    let mapping = try #require(mmap(nil, size, PROT_READ, MAP_SHARED, handle.fileDescriptor, 0))
    try #require(mapping != MAP_FAILED)
    defer { munmap(mapping, size) }
    var pages = [CChar](repeating: 0, count: size / Int(getpagesize()))
    try #require(mincore(mapping, size, &pages) == 0)
    return Double(pages.filter { $0 & 1 != 0 }.count) / Double(pages.count)
}

@Test func readingDoesNotPopulatePageCache() async throws {
    let root = try makeTempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appending(path: "file")
    let size = 8 * 1024 * 1024

    let buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: Int(getpagesize()))
    defer { buffer.deallocate() }
    memset(buffer, 0x5a, size)
    let descriptor = open(file.path, O_WRONLY | O_CREAT, 0o644)
    try #require(descriptor >= 0)
    try #require(fcntl(descriptor, F_NOCACHE, 1) == 0)
    try #require(write(descriptor, buffer, size) == size)
    try #require(fsync(descriptor) == 0)
    close(descriptor)

    _ = try await FileHashReader().readHash(url: file) { _ in }
    let afterReader = try residentFraction(file, size: size)
    #expect(afterReader < 0.1, "resident after F_NOCACHE read: \(afterReader)")

    // Control: proves mincore does see pages cached by an ordinary read.
    let plain = try FileHandle(forReadingFrom: file)
    _ = try plain.readToEnd()
    try plain.close()
    let afterPlain = try residentFraction(file, size: size)
    #expect(afterPlain > 0.9, "resident after ordinary read: \(afterPlain)")
}
