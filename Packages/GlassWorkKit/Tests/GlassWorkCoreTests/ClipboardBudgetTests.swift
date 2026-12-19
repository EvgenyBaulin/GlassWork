import Foundation
@testable import GlassWorkCore
import Testing

struct ClipboardBudgetTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func image(_ bytes: Int, age: Double, pinned: Bool = false) -> ClipboardEntry {
        var entry = ClipboardEntry(
            kind: .image, text: "", byteCount: bytes, appName: nil, date: now.addingTimeInterval(-age),
            fingerprint: UUID().uuidString
        )
        entry.isPinned = pinned
        return entry
    }

    @Test func byteBudgetEvictsOldestUnpinnedFirst() {
        let newest = image(40, age: 0)
        let older = image(40, age: 1)
        let pin = image(40, age: 2, pinned: true)
        var history = ClipboardHistory(entries: [newest, older, pin])
        let removed = history.prune(at: now, retentionDays: 30, byteLimit: 80)
        #expect(removed.map(\.id) == [older.id])
        #expect(history.entries.map(\.id) == [newest.id, pin.id])
    }

    @Test func pinsAreNeverEvictedByTheBudget() {
        let newest = image(60, age: 0, pinned: true)
        let old = image(60, age: 1, pinned: true)
        var history = ClipboardHistory(entries: [newest, old])
        let removed = history.prune(at: now, retentionDays: 30, byteLimit: 60)
        #expect(removed.isEmpty)
        #expect(history.entries.map(\.id) == [newest.id, old.id])
        history.prune(at: now, retentionDays: 30, byteLimit: 0)
        #expect(history.entries.map(\.id) == [newest.id, old.id])
    }

    @Test func pinsOverTheBudgetEvictAllUnpinned() {
        let pin = image(100, age: 5, pinned: true)
        let newest = image(10, age: 0)
        let older = image(10, age: 1)
        var history = ClipboardHistory(entries: [newest, older, pin])
        let removed = history.prune(at: now, retentionDays: 30, byteLimit: 50)
        #expect(Set(removed.map(\.id)) == [newest.id, older.id])
        #expect(history.entries.map(\.id) == [pin.id])
    }

    @Test func textUsesUtf8AndReferencedFilesUseOnlyStoredPaths() {
        let text = ClipboardEntry(kind: .text, text: "Привет", byteCount: 1, appName: nil, date: now, fingerprint: "a")
        let file = ClipboardEntry(
            kind: .file,
            text: "/a",
            byteCount: 900_000_000,
            appName: nil,
            date: now,
            fingerprint: "b"
        )
        #expect(text.storageByteCount == 12)
        #expect(file.storageByteCount == 2)
        var history = ClipboardHistory(entries: [text, file])
        history.prune(at: now, retentionDays: 30, byteLimit: 14)
        #expect(history.entries.count == 2)
    }

    @Test func oldSettingsDefaultToFiveHundredMegabytes() throws {
        let settings = try JSONDecoder().decode(ClipboardSettings.self, from: Data("{}".utf8))
        #expect(settings.byteLimit == 500_000_000)
    }

    @Test func imageDimensionsAreBoundedBeforeDecodeWithoutOverflow() {
        #expect(ClipboardReader.acceptsDimensions(width: 8000, height: 5000))
        #expect(!ClipboardReader.acceptsDimensions(width: 8001, height: 5000))
        #expect(!ClipboardReader.acceptsDimensions(width: Int.max, height: Int.max))
        #expect(!ClipboardReader.acceptsDimensions(width: 1, height: 0))
        #expect(!ClipboardReader.acceptsImage(Data([0])))
    }

    @Test func fingerprintsDoNotRepeatLargeTextAndMigrateLegacyValues() throws {
        let text = String(repeating: "large", count: 100_000)
        let entry = ClipboardEntry(
            kind: .text, text: text, byteCount: text.utf8.count, appName: nil, date: now, fingerprint: "text:\(text)"
        )
        #expect(entry.fingerprint.utf8.count == 69)
        #expect(entry.fingerprint == ClipboardReader.fingerprint(kind: .text, text: text))
        let decoded = try JSONDecoder().decode(ClipboardEntry.self, from: JSONEncoder().encode(entry))
        #expect(decoded == entry)
    }

    @Test func oversizedIndexIsPreservedAsCorruptWithoutBeingDecoded() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "index.json")
        let data = Data(repeating: 32, count: 1024 * 1024 + 1)
        try data.write(to: url)
        let history = try await ClipboardDisk(folder: folder).load()
        #expect(history.entries.isEmpty)
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        let backup = try #require(names.first { $0.hasPrefix("index.corrupt-") })
        #expect(try Data(contentsOf: folder.appending(path: backup)) == data)
    }
}
