import Foundation
@testable import GlassWorkCore
import Testing

private func temporaryHome() throws -> URL {
    let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    return home
}

private func writeLog(_ text: String, to url: URL, modifiedAt: Date) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try text.write(to: url, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.modificationDate: modifiedAt], ofItemAtPath: url.path)
}

private let usageRecord = #"{"type":"session.usage_record","data":{"usage":{"model":"m","cost":1}}}"#

struct UsageFileCacheTests {
    @Test func hundredsOfRotatingPassesStayBoundedAndRejectLateResults() {
        let cache = UsageFileCache<Int>()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var reads = 0
        var previous: [UsageFile] = []
        for pass in 0 ..< 400 {
            let files = (pass ..< pass + pass % 6).map {
                UsageFile(url: URL(filePath: "/usage/\($0)"), size: 10, modifiedAt: now)
            }
            cache.retain(files)
            for old in previous where !files.contains(old) {
                cache.store(-1, for: old)
                #expect(cache.cached(old) == nil)
            }
            for file in files where cache.cached(file) == nil {
                reads += 1
                cache.store(reads, for: file)
            }
            let afterFirstRead = reads
            for file in files where cache.cached(file) == nil { reads += 1 }
            #expect(reads == afterFirstRead)
            #expect(cache.count == files.count)
            previous = files
        }
        cache.retain([])
        #expect(cache.isEmpty)
    }

    @Test func successfulEmptyResultIsCachedAndChangedMetadataInvalidatesIt() {
        let cache = UsageFileCache<Int>()
        let file = UsageFile(url: URL(filePath: "/usage/log"), size: 10, modifiedAt: Date())
        cache.retain([file])
        cache.store(nil, for: file)
        #expect(cache.cached(file) != nil)
        #expect(cache.cached(file)?.value == nil)
        let changed = UsageFile(url: file.url, size: 11, modifiedAt: file.modifiedAt)
        cache.retain([changed])
        cache.store(9, for: file)
        #expect(cache.isEmpty)
        #expect(cache.cached(changed) == nil)
    }
}

struct CopilotUsageCacheTests {
    @Test func unchangedFileIsNotReadAndSizeAndDateChangesAreRead() throws {
        let home = try temporaryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let url = home.appending(path: ".copilot/session-state/\(UUID().uuidString)/events.jsonl")
        let cache = UsageFileCache<CopilotSessionUsage>()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))
        var reads = 0
        func read(at date: Date) -> AIToolUsage {
            CopilotUsageReader.read(home: home, at: date, calendar: calendar, cache: cache) { file in
                reads += 1
                return try CopilotUsageParser.parse(file: file.url, modifiedAt: file.modifiedAt)
            }
        }
        try writeLog(usageRecord, to: url, modifiedAt: now)
        let first = read(at: now)
        #expect(read(at: now) == first)
        #expect(reads == 1)
        try writeLog(usageRecord + "\n" + usageRecord, to: url, modifiedAt: now)
        #expect(read(at: now).spend?.today.premiumRequests == 2)
        #expect(reads == 2)
        try writeLog(usageRecord + "\n" + usageRecord, to: url, modifiedAt: now.addingTimeInterval(-1))
        #expect(read(at: now).spend?.today.premiumRequests == 2)
        #expect(reads == 3)
        try FileManager.default.removeItem(at: url)
        #expect(read(at: now).spend == nil)
        #expect(cache.isEmpty)
        try writeLog(usageRecord, to: url, modifiedAt: now)
        _ = read(at: now)
        #expect(cache.count == 1)
        #expect(read(at: now.addingTimeInterval(32 * 86400)).spend == nil)
        #expect(cache.isEmpty)
    }

    @Test func nilAccountingIsCachedButReadFailuresAreRetried() throws {
        let home = try temporaryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let now = Date()
        let url = home.appending(path: ".copilot/session-state/\(UUID().uuidString)/events.jsonl")
        try writeLog("{}", to: url, modifiedAt: now)
        let cache = UsageFileCache<CopilotSessionUsage>()
        var reads = 0
        for _ in 0 ..< 2 {
            let usage = CopilotUsageReader.read(home: home, at: now, calendar: .current, cache: cache) { _ in
                reads += 1
                if reads == 1 { throw CocoaError(.fileReadUnknown) }
                return nil
            }
            #expect(usage.isUnreadable == (reads == 1))
        }
        _ = CopilotUsageReader.read(home: home, at: now, calendar: .current, cache: cache) { _ in
            reads += 1
            return nil
        }
        #expect(reads == 2)
        #expect(cache.count == 1)
    }
}

struct UsageChunkedReaderTests {
    @Test(arguments: [1, 2, 7, 31, 256 * 1024])
    func matchesCopilotFixture(chunkSize: Int) throws {
        let fixture = try #require(
            Bundle.module.url(forResource: "events", withExtension: "jsonl", subdirectory: "Fixtures")
        )
        let text = try String(contentsOf: fixture, encoding: .utf8)
        let modifiedAt = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(try CopilotUsageParser.parse(file: fixture, modifiedAt: modifiedAt, chunkSize: chunkSize)
            == CopilotUsageParser.parse(text, modifiedAt: modifiedAt))
    }

    @Test func emptyFinalUnterminatedLongAndUnicodeLinesMatchTextParser() throws {
        let home = try temporaryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let url = home.appending(path: "events.jsonl")
        let now = Date()
        let long = #"{"type":"user.message","data":""# + String(repeating: "é", count: 600_000) + #""}"#
        let texts = [
            "", usageRecord, long + "\n" + usageRecord,
            [usageRecord, long, usageRecord].joined(separator: "\r\n"),
            [usageRecord, usageRecord, usageRecord].joined(separator: "\u{85}"),
            [usageRecord, usageRecord, usageRecord].joined(separator: "\u{2028}"),
            [usageRecord, usageRecord, usageRecord].joined(separator: "\u{2029}"),
            usageRecord + "\u{B}" + usageRecord + "\u{C}" + usageRecord + "\r",
            "{broken}\n" + usageRecord + "\n{unfinished",
        ]
        for text in texts {
            try text.write(to: url, atomically: true, encoding: .utf8)
            let chunkSize = text.utf8.count > 1_000_000 ? 257 : 7
            #expect(try CopilotUsageParser.parse(file: url, modifiedAt: now, chunkSize: chunkSize)
                == CopilotUsageParser.parse(text, modifiedAt: now))
        }
    }

    @Test func repairsInvalidUTF8LikeTheTextParserAndEnforcesByteLimit() throws {
        let home = try temporaryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let url = home.appending(path: "events.jsonl")
        let now = Date()
        var bytes = Data(#"{"type":"session.usage_record","data":{"usage":{"model":""#.utf8)
        bytes.append(0xFF)
        bytes.append(contentsOf: #"","cost":1}}}"#.utf8)
        try bytes.write(to: url)
        #expect(try CopilotUsageParser.parse(file: url, modifiedAt: now, chunkSize: 1)
            == CopilotUsageParser.parse(String(decoding: bytes, as: UTF8.self), modifiedAt: now))
        #expect(throws: UsageLogLines.ReadError.self) {
            try UsageLogLines.read(url, chunkSize: 7, maximumBytes: bytes.count - 1) { _ in }
        }
        var lines = 0
        try UsageLogLines.read(url, chunkSize: 7, maximumBytes: bytes.count) { _ in lines += 1 }
        #expect(lines == 1)
    }

    @Test(arguments: [1, 7, 256 * 1024])
    func codexMatchesLatestValidLimits(chunkSize: Int) throws {
        let home = try temporaryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let fixture = try #require(
            Bundle.module.url(forResource: "rollout.jsonl", withExtension: nil, subdirectory: "AIUsageFixtures")
        )
        let original = try String(contentsOf: fixture, encoding: .utf8)
        let url = home.appending(path: "rollout.jsonl")
        let text = original + "\n{broken}\n" + #"{"payload":{"type":"token_count","rate_limits":null}}"#
        try text.write(to: url, atomically: true, encoding: .utf8)
        #expect(try CodexUsageParser.usage(file: url, chunkSize: chunkSize) == CodexUsageParser.usage(in: text))
    }
}

struct CodexUsageCacheTests {
    @Test func freshCollectorsReuseParsedCompressedLogsAndInvalidateMetadata() async throws {
        let home = try temporaryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let now = Date()
        let url = home.appending(path: ".codex/sessions/2026/12/01/rollout-a.jsonl.zst")
        try writeLog("compressed", to: url, modifiedAt: now)
        let fixture = try #require(
            Bundle.module.url(forResource: "rollout.jsonl", withExtension: nil, subdirectory: "AIUsageFixtures")
        )
        let text = try String(contentsOf: fixture, encoding: .utf8)
        let runner = FakeRunner { _, _ in ProcessOutput(status: 0, stdout: text, stderr: "") }
        let cache = UsageFileCache<AIToolUsage>()
        func read() async -> AIToolUsage {
            await AIUsageCollector(runner: runner, home: home.path) { _ in "/zstd" }.codexUsage(cache: cache)
        }
        let first = await read()
        #expect(await read() == first)
        #expect(runner.calls.count == 1)
        try writeLog("bigger compressed", to: url, modifiedAt: now)
        #expect(await read() == first)
        #expect(runner.calls.count == 2)
        try writeLog("bigger compressed", to: url, modifiedAt: now.addingTimeInterval(1))
        #expect(await read() == first)
        #expect(runner.calls.count == 3)
        try FileManager.default.removeItem(at: url)
        #expect(await read().windows.isEmpty)
        #expect(cache.isEmpty)
    }

    @Test func rotatingNewestFiveEvictsOldResultsAndCachesLogsWithNoLimits() async throws {
        let home = try temporaryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let runner = FakeRunner { _, _ in ProcessOutput(status: 0, stdout: "{}", stderr: "") }
        let cache = UsageFileCache<AIToolUsage>()
        for pass in 0 ..< 200 {
            let name = String(format: "rollout-%04d.jsonl.zst", pass)
            let url = home.appending(path: ".codex/sessions/2026/12/01/\(name)")
            try writeLog("compressed", to: url, modifiedAt: Date())
            let collector = AIUsageCollector(runner: runner, home: home.path) { _ in "/zstd" }
            #expect(await collector.codexUsage(cache: cache).windows.isEmpty)
            #expect(cache.count == min(pass + 1, 5))
            #expect(await collector.codexUsage(cache: cache).windows.isEmpty)
            #expect(runner.calls.count == pass + 1)
        }
    }
}

struct MemoryReliefTests {
    @Test func simultaneousRequestsShareTheLimit() async {
        let relief = MemoryRelief()
        let start = ContinuousClock.now
        let releases = await withTaskGroup(of: Int.self) { group in
            for _ in 0 ..< 100 {
                group.addTask {
                    var releases = 0
                    relief.trim(at: start) { releases += 1 }
                    return releases
                }
            }
            var total = 0
            for await count in group { total += count }
            return total
        }
        #expect(releases == 1)
    }

    @Test func trimsAtMostOncePerMinuteWithAMonotonicClock() {
        let relief = MemoryRelief()
        let start = ContinuousClock.now
        var releases = 0
        relief.trim(at: start) { releases += 1 }
        for seconds in 0 ..< 60 {
            relief.trim(at: start.advanced(by: .seconds(seconds))) { releases += 1 }
        }
        #expect(releases == 1)
        relief.trim(at: start.advanced(by: .seconds(60))) { releases += 1 }
        #expect(releases == 2)
        relief.trim(at: start.advanced(by: .seconds(119))) { releases += 1 }
        #expect(releases == 2)
        relief.trim(at: start.advanced(by: .seconds(120))) { releases += 1 }
        #expect(releases == 3)
    }
}

struct ProcessOutputMemoryTests {
    @Test(arguments: [1, 2, 3, 7, 256 * 1024])
    func chunkedOutputPreservesUnicodeAndMalformedSequences(chunkSize: Int) throws {
        let home = try temporaryHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let url = home.appending(path: "output")
        var bytes = Data("abc é € 🐈\r\n".utf8)
        // Invalid, overlong, surrogate, out-of-range and unfinished sequences use the same repair as String.
        bytes.append(contentsOf: [0xFF, 0xC0, 0x80, 0xED, 0xA0, 0x80, 0xF4, 0x90, 0x80, 0x80, 0xE2, 0x82])
        try bytes.write(to: url)
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        #expect(try ProcessRunner.readText(from: handle, chunkSize: chunkSize)
            == String(decoding: bytes, as: UTF8.self))
    }
}
