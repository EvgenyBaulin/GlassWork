import AppKit
import Foundation
@testable import GlassWorkCore
import ImageIO
import Synchronization
import Testing

private let epoch = Date(timeIntervalSince1970: 1_800_000_000)

/// A long text with a marker that only the full text has, as `marker` after `filler` characters.
private func longEntry(_ number: Int, marker: String, filler: Int = 20000) -> ClipboardEntry {
    let text = "item \(number) " + String(repeating: "lorem ipsum ", count: filler / 12) + marker
    return ClipboardEntry(
        kind: .text, text: text, byteCount: text.utf8.count, appName: "Notes",
        date: epoch.addingTimeInterval(-Double(number)), fingerprint: ClipboardReader.fingerprint(
            kind: .text,
            text: text
        )
    )
}

/// Everything a resident entry holds in strings, as a rough measure of what stays in memory.
private func residentBytes(_ entry: ClipboardEntry) -> Int {
    let metadata = entry.metadata
    return entry.text.utf8.count + metadata.preview.utf8.count + metadata.title.utf8.count
        + metadata.searchText.utf8.count + metadata.paths.reduce(0) { $0 + $1.utf8.count }
}

@MainActor
private final class TIFFPasteboard: PasteboardReading {
    let tiff: Data
    init(tiff: Data) { self.tiff = tiff }
    var typeNames: [String] { ["public.tiff"] }
    func plainText() -> String? { nil }
    func declaredSource() -> String? { nil }
    func filePaths() -> [String] { [] }
    func colorHex() -> String? { nil }
    func imagePNG(limit _: Int) -> Data? { nil }
    func imageTIFF() -> Data? { tiff }
}

struct ClipboardSummaryTests {
    @Test func loadedHistoryHoldsSummariesOnly() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let full = (0 ..< 500).map { longEntry($0, marker: "tail-\($0)") }
        let fullBytes = full.reduce(0) { $0 + $1.text.utf8.count }
        try await ClipboardDisk(folder: folder).save(ClipboardHistory(entries: full))

        let loaded = try await ClipboardDisk(folder: folder).load()

        #expect(loaded.entries.count == 500)
        #expect(loaded.entries.allSatisfy { $0.isSummary && $0.text.count == ClipboardEntry.summaryLimit })
        #expect(loaded.entries.allSatisfy { $0.metadata.preview.count <= ClipboardEntry.summaryLimit })
        // Exact counts and the byte budget survive without the text.
        #expect(loaded.entries.map(\.storageByteCount) == full.map(\.storageByteCount))
        #expect(loaded.entries.map(\.fingerprint) == full.map(\.fingerprint))
        #expect(loaded.entries.map(\.metadata.characterCount) == full.map(\.metadata.characterCount))
        let resident = loaded.entries.reduce(0) { $0 + residentBytes($1) }
        print("clipboard fixture: \(fullBytes) full bytes, \(resident) resident string bytes")
        #expect(resident < 500 * 2000)
        #expect(fullBytes > 10 * resident)
    }

    @Test func shortEntriesAreKeptWhole() {
        let entry = ClipboardEntry(
            kind: .text, text: "short", byteCount: 5, appName: nil, date: epoch, fingerprint: "text:short"
        )
        #expect(entry.summarized() == entry)
        #expect(!entry.summarized().isSummary)
    }

    @MainActor
    @Test func fullTextComesFromDiskAndRespectsTheCacheCap() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let full = (0 ..< 60).map { longEntry($0, marker: "tail-\($0)", filler: 200_000) }
        try await ClipboardDisk(folder: folder).save(ClipboardHistory(entries: full))
        let store = ClipboardStore(folder: folder)
        await store.load(at: epoch)

        for entry in store.history.entries {
            let text = await store.fullText(for: entry)
            let original = try #require(full.first { $0.id == entry.id })
            #expect(text == original.text)
        }
        // 60 texts of about 200 KB would be 12 MB; the cache never holds more than its cap.
        #expect(store.textCache.byteCount <= ClipboardTextCache.defaultLimit)
        #expect(store.textCache.count < 60)
    }

    @Test func cacheEvictsTheLeastRecentlyUsedFirst() {
        let cache = ClipboardTextCache(limit: 1000)
        let ids = (0 ..< 3).map { _ in UUID() }
        let text = String(repeating: "x", count: 400)
        cache.set(text, for: ids[0])
        cache.set(text, for: ids[1])
        #expect(cache.text(for: ids[0]) != nil)
        cache.set(text, for: ids[2])
        #expect(cache.text(for: ids[1]) == nil)
        #expect(cache.text(for: ids[0]) != nil)
        #expect(cache.byteCount <= 1000)
        cache.set(String(repeating: "y", count: 2000), for: UUID())
        #expect(cache.byteCount <= 1000)
        cache.removeAll()
        #expect(cache.count == .zero)
        #expect(cache.byteCount == .zero)
    }

    @MainActor
    @Test func searchFindsTextThatIsOnlyInThePayload() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var full = (0 ..< 500).map { longEntry($0, marker: "tail-\($0)") }
        full[321] = longEntry(321, marker: "zebrafish-needle")
        try await ClipboardDisk(folder: folder).save(ClipboardHistory(entries: full))
        let store = ClipboardStore(folder: folder)
        await store.load(at: epoch)

        // The summaries alone do not have it.
        #expect(store.history.matching("zebrafish", kind: nil).isEmpty)

        let search = ClipboardSearch()
        await search.update(
            history: store.history,
            request: ClipboardSearchRequest(query: "ZEBRAFISH", kind: nil, revision: 1),
            payloads: store.payloadMatcher
        )
        #expect(search.result.entries.map(\.id) == [full[321].id])

        // The scan is the costly part; its CPU time does not grow with other suites running alongside.
        let elapsed = await ClipboardDisk(folder: folder).costOfScan(ids: full.map(\.id), query: "zebrafish")
        print("full-text search over 500 payloads of about 20 KB: \(elapsed) of CPU")
        #expect(elapsed < .seconds(5))
    }

    @MainActor
    @Test func searchHitsAppearChunkByChunk() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let full = (0 ..< 60).map { longEntry($0, marker: "needle-\($0)") }
        try await ClipboardDisk(folder: folder).save(ClipboardHistory(entries: full))
        let store = ClipboardStore(folder: folder)
        await store.load(at: epoch)
        let search = ClipboardSearch()
        let counts = CountLog()
        let matcher: ClipboardPayloadMatcher = { ids, query in
            let hits = await store.payloadMatches(ids: ids, query: query)
            await counts.add(ids.count)
            return hits
        }

        await search.update(
            history: store.history,
            request: ClipboardSearchRequest(query: "needle-", kind: nil, revision: 1),
            payloads: matcher
        )

        #expect(search.result.entries.count == 60)
        let sizes = await counts.values
        #expect(sizes.count == 3)
        #expect(sizes.allSatisfy { $0 <= 25 })
    }

    @MainActor
    @Test func aNewLongCopyCanBePastedBeforeAndAfterItIsSaved() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ClipboardStore(folder: folder)
        await store.load(at: epoch)
        let entry = longEntry(1, marker: "fresh-tail")
        store.add(ClipboardCapture(entry: entry, image: nil))
        let resident = try #require(store.history.entries.first)
        #expect(resident.isSummary)
        #expect(resident.text.count == ClipboardEntry.summaryLimit)

        #expect(await store.fullText(for: resident) == entry.text)
        await store.flush()
        store.textCache.removeAll()
        #expect(await store.fullText(for: resident) == entry.text)
        let payload = try String(
            contentsOf: folder.appending(path: "Entries/\(entry.id.uuidString).json"), encoding: .utf8
        )
        #expect(payload.contains("fresh-tail"))
        let index = try String(contentsOf: folder.appending(path: "index.json"), encoding: .utf8)
        #expect(!index.contains("fresh-tail"))
    }

    @MainActor
    @Test func releasingCachesKeepsTheHistoryAndPasting() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ClipboardStore(folder: folder)
        await store.load(at: epoch)
        let entry = longEntry(2, marker: "kept-tail")
        store.add(ClipboardCapture(entry: entry, image: nil))
        await store.flush()
        #expect(store.textCache.count == 1)
        store.releaseCaches()
        #expect(store.textCache.count == .zero)
        let resident = try #require(store.history.entries.first)
        #expect(await store.fullText(for: resident) == entry.text)
    }
}

@MainActor
extension ClipboardSummaryTests {
    @Test func anUnreadablePayloadYieldsNoTextAndCachesNothing() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let full = longEntry(7, marker: "gone")
        try await ClipboardDisk(folder: folder).save(ClipboardHistory(entries: [full]))
        let store = ClipboardStore(folder: folder)
        await store.load(at: epoch)
        let resident = try #require(store.history.entries.first)
        try FileManager.default.removeItem(at: folder.appending(path: "Entries/\(full.id.uuidString).json"))

        #expect(await store.fullText(for: resident) == nil)
        #expect(store.textCache.count == .zero)
    }

    @Test func deletingClearingAndPruningForgetFullTexts() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ClipboardStore(folder: folder)
        await store.load(at: epoch)
        let first = longEntry(1, marker: "a")
        let second = longEntry(2, marker: "b")
        let third = longEntry(3, marker: "c")
        for entry in [first, second, third] { store.add(ClipboardCapture(entry: entry, image: nil)) }
        #expect(store.textCache.count == 3)

        try store.delete(#require(store.history.entries.first { $0.id == first.id }))
        #expect(store.textCache.text(for: first.id) == nil)
        #expect(store.textCache.count == 2)

        store.clearAll()
        #expect(store.textCache.count == .zero)
        await store.flush()
        #expect(store.history.entries.isEmpty)
    }

    @Test func pruningDropsCachedTexts() async {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ClipboardStore(folder: folder)
        await store.load(at: epoch)
        let old = longEntry(1, marker: "old")
        store.add(ClipboardCapture(entry: old, image: nil))
        #expect(store.textCache.count == 1)
        store.tick(at: epoch.addingTimeInterval(90 * 86400))
        #expect(store.history.entries.isEmpty)
        #expect(store.textCache.count == .zero)
    }

    @Test func payloadSearchNormalizesLikeTheSummarySearch() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try await ClipboardDisk(folder: folder).save(ClipboardHistory(entries: [longEntry(
            1,
            marker: "Crème Brûlée ПРИВЕТ"
        )]))
        let store = ClipboardStore(folder: folder)
        await store.load(at: epoch)
        let ids = store.history.entries.map(\.id)
        #expect(await store.payloadMatches(ids: ids, query: "CREME BRULEE") == Set(ids))
        #expect(await store.payloadMatches(ids: ids, query: "привет") == Set(ids))
        #expect(await store.payloadMatches(ids: ids, query: "absent") == [])
    }

    @Test func aNewRevisionOnlyScansNewEntries() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = (0 ..< 30).map { longEntry($0, marker: "needle-\($0)") }
        try await ClipboardDisk(folder: folder).save(ClipboardHistory(entries: first))
        let store = ClipboardStore(folder: folder)
        await store.load(at: epoch)
        let search = ClipboardSearch()
        let counts = CountLog()
        let matcher: ClipboardPayloadMatcher = { ids, query in
            await counts.add(ids.count)
            return await store.payloadMatches(ids: ids, query: query)
        }
        let request = { (revision: UInt64) in ClipboardSearchRequest(query: "needle-", kind: nil, revision: revision) }

        await search.update(history: store.history, request: request(1), payloads: matcher)
        #expect(await counts.values.reduce(0, +) == 30)
        await search.update(history: store.history, request: request(2), payloads: matcher)
        #expect(await counts.values.reduce(0, +) == 30)
        #expect(search.result.entries.count == 30)

        store.add(ClipboardCapture(entry: longEntry(99, marker: "needle-new"), image: nil))
        await search.update(history: store.history, request: request(3), payloads: matcher)
        #expect(await counts.values.reduce(0, +) == 31)
        #expect(search.result.entries.count == 31)
    }
}

private actor CountLog {
    private(set) var values: [Int] = []
    func add(_ value: Int) { values.append(value) }
}

struct ClipboardImageLimitTests {
    @MainActor
    @Test func aHugeTIFFIsShrunkBeforeConversion() async throws {
        let width = 4200
        let height = 3000
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, "public.tiff" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        #expect(width * height > ClipboardReader.conversionPixelLimit)

        let pending = try #require(ClipboardReader.captureInBackground(
            from: TIFFPasteboard(tiff: output as Data), app: nil, settings: ClipboardSettings(), at: epoch
        ))
        let result = try #require(await pending.value)
        let longest = max(result.entry.pixelWidth ?? 0, result.entry.pixelHeight ?? 0)
        #expect(longest > 0 && longest <= 4096)
    }

    @MainActor
    @Test func aSourceOverThePixelLimitIsRejected() {
        #expect(!ClipboardReader.acceptsDimensions(width: 10000, height: 5000))
        #expect(ClipboardReader.acceptsDimensions(width: 4000, height: 3000))
    }
}

struct MemoryReliefCenterTests {
    @Test func relieveRunsEveryRegisteredRelease() {
        let counter = ReleaseCounter()
        MemoryReliefCenter.register { counter.hit() }
        MemoryReliefCenter.register { counter.hit() }
        MemoryReliefCenter.relieve()
        #expect(counter.count == 2)
    }
}

private final class ReleaseCounter: Sendable {
    private let value = Mutex(0)
    func hit() { value.withLock { $0 += 1 } }
    var count: Int { value.withLock { $0 } }
}

private extension ClipboardDisk {
    func costOfScan(ids: [UUID], query: String) -> Duration {
        var found: Set<UUID> = []
        let cost = threadCPUTime { found = payloadMatches(ids: ids, query: query) }
        #expect(found.count == 1)
        return cost
    }
}
