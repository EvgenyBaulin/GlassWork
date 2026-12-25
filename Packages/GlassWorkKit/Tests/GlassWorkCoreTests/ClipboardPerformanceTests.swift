import AppKit
import Foundation
@testable import GlassWorkCore
import ImageIO
import Testing

private func clipboardSample(_ text: String, kind: ClipboardKind = .text) -> ClipboardEntry {
    ClipboardEntry(
        kind: kind, text: text, byteCount: text.utf8.count, appName: "Notes",
        date: Date(timeIntervalSince1970: 1_800_000_000), fingerprint: "\(kind):\(text)"
    )
}

struct ClipboardMetadataTests {
    @Test(arguments: ["", "hello", "\nfirst\nsecond", "one\r\ntwo\n", "Привет 👨‍👩‍👧‍👦 café\tworld"])
    func countsMatchTheExistingPresentation(text: String) {
        let metadata = clipboardSample(text).metadata
        #expect(metadata.characterCount == text.count)
        #expect(metadata.wordCount == text.split(whereSeparator: \.isWhitespace).count)
        #expect(metadata.lineCount == text.components(separatedBy: .newlines).count)
    }

    @Test func previewsAreBoundedButSearchIncludesTheTail() {
        let text = String(repeating: "a", count: 100_000) + " needle"
        let entry = clipboardSample(text)
        #expect(entry.title.count == 300)
        #expect(entry.metadata.preview.count == 360)
        #expect(ClipboardHistory(entries: [entry]).matching("NEEDLE", kind: nil).count == 1)
        #expect(entry.text == text)
    }

    @Test func metadataTracksContentChangesAndFileNames() {
        var entry = clipboardSample("hello")
        entry.text = "/tmp/a.pdf\n/tmp/b.pdf"
        entry.kind = .file
        entry.appName = "Finder"
        #expect(entry.title == "a.pdf +1")
        #expect(entry.paths == ["/tmp/a.pdf", "/tmp/b.pdf"])
        #expect(ClipboardHistory(entries: [entry]).matching("finder", kind: .file).count == 1)
    }

    @Test func searchPreservesOrderKindsAndDiacriticMatching() {
        let entries = [clipboardSample("CAFÉ"), clipboardSample("Привет"), clipboardSample("#ABC", kind: .color)]
        let history = ClipboardHistory(entries: entries)
        #expect(history.matching("cafe", kind: nil).map(\.id) == [entries[0].id])
        #expect(history.matching("ПРИВЕТ", kind: .text).map(\.id) == [entries[1].id])
        #expect(history.matching("notes", kind: nil).map(\.id) == entries.map(\.id))
        #expect(history.matching("", kind: .color).map(\.id) == [entries[2].id])
    }
}

struct ClipboardDiskTests {
    private func legacyData(_ entries: [ClipboardEntry]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(ClipboardHistory(entries: entries))
        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var rows = try #require(json["entries"] as? [[String: Any]])
        for index in rows.indices { rows[index].removeValue(forKey: "metadata") }
        json["entries"] = rows
        return try JSONSerialization.data(withJSONObject: json)
    }

    @Test func migrationKeepsEveryFieldTheOriginalFileAndImages() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let images = folder.appending(path: "Images")
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        var pinned = clipboardSample("Pinned café\nsecond line")
        pinned.isPinned = true
        var image = clipboardSample("", kind: .image)
        image.imageName = "sample.png"
        image.pixelWidth = 1200
        image.pixelHeight = 800
        let imageURL = images.appending(path: "sample.png")
        let imageData = Data([1, 2, 3])
        try imageData.write(to: imageURL)
        let entries = [pinned, image, clipboardSample("/tmp/a.pdf", kind: .file)]
        let original = try legacyData(entries)
        let legacy = folder.appending(path: "history.json")
        try original.write(to: legacy)

        let disk = ClipboardDisk(folder: folder)
        let loaded = try await disk.load()
        #expect(loaded.entries == entries)
        #expect(try Data(contentsOf: legacy) == original)
        #expect(try Data(contentsOf: imageURL) == imageData)
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "index.json").path))
        let relaunched = try await ClipboardDisk(folder: folder).load()
        // Sizes are measured from the stored files on a normal load, so only identity and content must match.
        #expect(relaunched.entries.map(\.id) == loaded.entries.map(\.id))
        #expect(relaunched.entries.map(\.text) == loaded.entries.map(\.text))
        // Deleting an entry after migration must not resurrect it from the backup.
        try await disk.save(ClipboardHistory(entries: [pinned]))
        let afterDeletion = try await ClipboardDisk(folder: folder).load()
        #expect(afterDeletion.entries == [pinned])
        #expect(try Data(contentsOf: legacy) == original)
        #expect(try Data(contentsOf: imageURL) == imageData)
    }

    @Test func addingAndPinningDoNotRewriteExistingPayloads() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let disk = ClipboardDisk(folder: folder)
        var first = clipboardSample("original payload")
        try await disk.save(ClipboardHistory(entries: [first]))
        let payload = folder.appending(path: "Entries/\(first.id.uuidString).json")
        let sentinel = Date(timeIntervalSince1970: 1000)
        try FileManager.default.setAttributes([.modificationDate: sentinel], ofItemAtPath: payload.path)
        first.isPinned = true
        let second = clipboardSample("new payload")

        try await disk.save(ClipboardHistory(entries: [second, first]))

        let attributes = try FileManager.default.attributesOfItem(atPath: payload.path)
        #expect(attributes[.modificationDate] as? Date == sentinel)
        #expect(attributes[.posixPermissions] as? Int == 0o600)
        let loaded = try await ClipboardDisk(folder: folder).load()
        #expect(loaded.entries == [second, first])
        let index = try String(contentsOf: folder.appending(path: "index.json"), encoding: .utf8)
        #expect(!index.contains("original payload"))
    }

    @Test func failedMigrationCanBeRetriedWithoutLosingTheOriginal() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let entries = [clipboardSample("keep me")]
        let original = try legacyData(entries)
        let legacy = folder.appending(path: "history.json")
        try original.write(to: legacy)
        let blocked = folder.appending(path: "Entries")
        try Data([0]).write(to: blocked)

        await #expect(throws: (any Error).self) { try await ClipboardDisk(folder: folder).load() }
        #expect(try Data(contentsOf: legacy) == original)
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "index.json").path))

        try FileManager.default.removeItem(at: blocked)
        let recovered = try await ClipboardDisk(folder: folder).load()
        #expect(recovered.entries == entries)
    }

    @Test @MainActor func corruptIndexDoesNotErasePayloadsOrImages() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let disk = ClipboardDisk(folder: folder)
        let entry = clipboardSample("keep me")
        try await disk.save(ClipboardHistory(entries: [entry]))
        let image = folder.appending(path: "Images/keep.png")
        try Data([1]).write(to: image)
        let index = folder.appending(path: "index.json")
        let corrupt = Data("invalid".utf8)
        try corrupt.write(to: index)

        let store = ClipboardStore(folder: folder)
        await store.load()
        store.add(ClipboardCapture(entry: clipboardSample("new")))
        await store.flush()

        let backups = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("index.corrupt-") }
        #expect(backups.count == 1)
        #expect(try Data(contentsOf: #require(backups.first)) == corrupt)
        #expect(FileManager.default.fileExists(atPath: image.path))
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "Entries/\(entry.id).json").path))
        let reloaded = try await ClipboardDisk(folder: folder).load()
        #expect(reloaded.entries.map(\.text) == ["new"])
    }

    @Test func loadAndSearchTwoThousandEntries() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let entries = (0 ..< 2000).map { clipboardSample("item \($0) " + String(repeating: "text ", count: 200)) }
        try await ClipboardDisk(folder: folder).save(ClipboardHistory(entries: entries))
        let (loaded, loadTime) = try await ClipboardDisk(folder: folder).costOfLoad()
        let (matches, searchTime) = await Task.detached {
            var matches: [ClipboardEntry] = []
            let cost = threadCPUTime { matches = loaded.matching("item 1999", kind: .text) }
            return (matches, cost)
        }.value
        #expect(loaded.entries.count == 2000)
        #expect(matches.map(\.id) == [entries[1999].id])
        // CPU time of the reading thread: other suites on a shared runner do not count.
        #expect(loadTime < .seconds(15))
        #expect(searchTime < .seconds(30))
        print("Clipboard 2000 entries: load=\(loadTime), search=\(searchTime) of CPU")
    }

    @Test func aMissingPayloadIsSkippedWithoutCleanup() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let entry = clipboardSample("keep me")
        try await ClipboardDisk(folder: folder).save(ClipboardHistory(entries: [entry]))
        let index = folder.appending(path: "index.json")
        let original = try Data(contentsOf: index)
        try FileManager.default.removeItem(at: folder.appending(path: "Entries/\(entry.id).json"))
        let image = folder.appending(path: "Images/keep.png")
        try Data([1]).write(to: image)

        let loaded = try await ClipboardDisk(folder: folder).load()
        #expect(loaded.entries.isEmpty)

        #expect(try Data(contentsOf: index) == original)
        #expect(FileManager.default.fileExists(atPath: image.path))
    }

    @Test @MainActor func copiesMadeBeforeStartupLoadingAreMergedAndPersisted() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let old = clipboardSample("restored")
        let new = clipboardSample("just copied")
        try await ClipboardDisk(folder: folder).save(ClipboardHistory(entries: [old]))
        let store = ClipboardStore(folder: folder)
        store.add(ClipboardCapture(entry: new))
        await store.load(at: new.date)
        await store.flush()

        #expect(store.history.entries.map(\.id) == [new.id, old.id])
        let relaunched = try await ClipboardDisk(folder: folder).load()
        #expect(relaunched.entries.map(\.id) == [new.id, old.id])
    }
}

@MainActor
struct ClipboardSearchTests {
    @Test func supersededSearchCannotPublishStaleResults() async throws {
        let history = ClipboardHistory(entries: [clipboardSample("first"), clipboardSample("second")])
        let search = ClipboardSearch()
        let first = Task {
            await search.update(
                history: history,
                request: ClipboardSearchRequest(query: "first", kind: nil, revision: 1)
            )
        }
        try await Task.sleep(for: .milliseconds(20))
        await search.update(history: history, request: ClipboardSearchRequest(query: "second", kind: nil, revision: 1))
        await first.value
        #expect(search.result.entries.map(\.text) == ["second"])
    }

    @Test func cancelledSearchDoesNotPublishAndGroupingKeepsHistoryOrder() async {
        var pinned = clipboardSample("pinned")
        pinned.isPinned = true
        let recent = clipboardSample("recent")
        let history = ClipboardHistory(entries: [recent, pinned])
        let search = ClipboardSearch(result: ClipboardSearchResult(entries: history.entries))
        let task = Task {
            await search.update(
                history: history,
                request: ClipboardSearchRequest(query: "absent", kind: nil, revision: 1)
            )
        }
        task.cancel()
        await task.value
        #expect(search.result.ordered.map(\.id) == [pinned.id, recent.id])
        #expect(search.result.sectionCount == 2)
    }
}

@MainActor
struct ClipboardThumbnailTests {
    @Test func downsamplingIsBoundedAndRowImagesAreCached() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 1200, pixelsHigh: 800, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        let data = try #require(bitmap.representation(using: .png, properties: [:]))
        let url = folder.appending(path: "sample.png")
        var entry = clipboardSample("", kind: .image)
        entry.imageName = "sample.png"
        try await ClipboardDisk(folder: folder).save(
            ClipboardHistory(entries: [entry]), images: ["sample.png": data]
        )
        let savedThumbnail = folder.appending(path: "Thumbnails/sample.png")
        let source = try #require(CGImageSourceCreateWithURL(savedThumbnail as CFURL, nil))
        let stored = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(max(stored.width, stored.height) == 56)
        try data.write(to: url)
        let cache = ClipboardThumbnails()
        let row = try #require(await cache.load(url, size: 56))
        let preview = try #require(await cache.load(url, size: 520))
        #expect(max(row.width, row.height) == 56)
        #expect(max(preview.width, preview.height) == 520)
        try FileManager.default.removeItem(at: url)
        let cached = await cache.load(url, size: 56)
        #expect(cached === row)
    }
}

private extension ClipboardDisk {
    func costOfLoad() throws -> (ClipboardHistory, Duration) {
        var history = ClipboardHistory()
        let cost = try threadCPUTime { history = try load() }
        return (history, cost)
    }
}
