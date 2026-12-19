import AppKit
import Foundation
@testable import GlassWorkCore
import Testing

struct ClipboardRecoveryTests {
    private let manager = FileManager.default
    private let date = Date(timeIntervalSince1970: 1_800_000_000)

    private func sample(_ text: String) -> ClipboardEntry {
        ClipboardEntry(
            kind: .text,
            text: text,
            byteCount: text.utf8.count,
            appName: nil,
            date: date,
            fingerprint: text
        )
    }

    private func writeJSON(_ value: Any, to url: URL) throws {
        try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]).write(to: url)
    }

    private func indexRows(_ folder: URL) throws -> [[String: Any]] {
        let data = try Data(contentsOf: folder.appending(path: "index.json"))
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try #require(object["entries"] as? [[String: Any]])
    }

    private func backups(_ folder: URL) throws -> [URL] {
        try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("index.corrupt-") && $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func writeLegacy(_ history: ClipboardHistory, to folder: URL) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(history)
        try data.write(to: folder.appending(path: "history.json"))
        return data
    }

    @Test func badIndexElementsDoNotHideFollowingEntries() async throws {
        let folder = temporaryFolder()
        defer { try? manager.removeItem(at: folder) }
        let first = sample("first")
        var last = sample("last")
        last.isPinned = true
        try await ClipboardDisk(folder: folder).save(ClipboardHistory(entries: [first, last]))
        let rows = try indexRows(folder)
        let elements: [Any] = [
            rows[0],
            NSNull(),
            "invalid",
            [],
            ["id": "invalid"],
            ["id": UUID().uuidString, "isPinned": "invalid"],
            rows[1],
        ]
        let index = folder.appending(path: "index.json")
        try writeJSON(["version": 1, "entries": elements], to: index)
        let original = try Data(contentsOf: index)

        let disk = ClipboardDisk(folder: folder)
        let history = try await disk.load()
        #expect(history.entries == [first, last])
        try await disk.save(history)
        #expect(try Data(contentsOf: index) == original)
        #expect(try backups(folder).isEmpty)

        var changed = history
        changed.togglePin(first.id)
        try await disk.save(changed)
        let backup = try #require(backups(folder).first)
        #expect(try Data(contentsOf: backup) == original)
        #expect(try indexRows(folder).count == 2)
        changed.togglePin(last.id)
        try await disk.save(changed)
        #expect(try backups(folder).count == 1)
        #expect(try Data(contentsOf: backup) == original)
    }

    @Test(arguments: ["missing", "invalidJSON", "unknownKind", "wrongID"])
    func damagedPayloadIsSkippedAndPreserved(damage: String) async throws {
        let folder = temporaryFolder()
        defer { try? manager.removeItem(at: folder) }
        let entries = [sample("first"), sample("damaged"), sample("last")]
        try await ClipboardDisk(folder: folder).save(ClipboardHistory(entries: entries))
        let payload = folder.appending(path: "Entries/\(entries[1].id).json")
        switch damage {
        case "missing": try manager.removeItem(at: payload)
        case "invalidJSON": try Data("{".utf8).write(to: payload)
        default:
            let data = try Data(contentsOf: payload)
            var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            if damage == "unknownKind" {
                object["kind"] = "futureKind"
            } else {
                object["id"] = UUID().uuidString
            }
            try writeJSON(object, to: payload)
        }
        let damagedData = try? Data(contentsOf: payload)
        let index = folder.appending(path: "index.json")
        let original = try Data(contentsOf: index)
        let orphan = folder.appending(path: "Images/preserve.png")
        try Data([1]).write(to: orphan)

        let disk = ClipboardDisk(folder: folder)
        let history = try await disk.load()
        #expect(history.entries == [entries[0], entries[2]])
        try await disk.save(history)
        #expect(try Data(contentsOf: index) == original)
        #expect((try? Data(contentsOf: payload)) == damagedData)
        #expect(manager.fileExists(atPath: orphan.path))
        #expect(try backups(folder).isEmpty)
        var changed = history
        changed.togglePin(entries[0].id)
        try await disk.save(changed)
        #expect(try Data(contentsOf: #require(backups(folder).first)) == original)
    }

    @Test func duplicateIDsAreSkippedWithoutCrashing() async throws {
        let folder = temporaryFolder()
        defer { try? manager.removeItem(at: folder) }
        let entry = sample("first")
        try await ClipboardDisk(folder: folder).save(ClipboardHistory(entries: [entry]))
        let row = try #require(indexRows(folder).first)
        try writeJSON(["version": 1, "entries": [row, row]], to: folder.appending(path: "index.json"))
        let loaded = try await ClipboardDisk(folder: folder).load()
        #expect(loaded.entries == [entry])
    }

    @Test(arguments: [true, false])
    func unreadableIndexIsRenamedAndLegacyIsUsedWhenAvailable(hasLegacy: Bool) async throws {
        let folder = temporaryFolder()
        defer { try? manager.removeItem(at: folder) }
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let expected = ClipboardHistory(entries: hasLegacy ? [sample("restored")] : [])
        let legacyData = hasLegacy ? try writeLegacy(expected, to: folder) : nil
        let corrupt = Data("not JSON".utf8)
        let index = folder.appending(path: "index.json")
        try corrupt.write(to: index)
        let disk = ClipboardDisk(folder: folder)

        let history = try await disk.load()
        #expect(history == expected)
        #expect(!manager.fileExists(atPath: index.path))
        #expect(try backups(folder).count == 1)
        let backup = try #require(backups(folder).first)
        #expect(try Data(contentsOf: backup) == corrupt)
        let permissions = try manager.attributesOfItem(atPath: backup.path)[.posixPermissions] as? Int
        #expect(permissions == 0o600)
        try await disk.save(history)
        #expect(!manager.fileExists(atPath: index.path))
        if let legacyData { #expect(try Data(contentsOf: folder.appending(path: "history.json")) == legacyData) }

        var changed = history
        changed.insert(sample("new"))
        try await disk.save(changed)
        #expect(try backups(folder).count == 1)
        let relaunched = try await ClipboardDisk(folder: folder).load()
        #expect(relaunched == changed)
    }

    @Test func corruptLegacyBackupStartsEmptyAndIsNotRewritten() async throws {
        let folder = temporaryFolder()
        defer { try? manager.removeItem(at: folder) }
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let index = folder.appending(path: "index.json")
        let legacy = folder.appending(path: "history.json")
        let corrupt = Data("{".utf8)
        try corrupt.write(to: index)
        try corrupt.write(to: legacy)
        let loaded = try await ClipboardDisk(folder: folder).load()
        #expect(loaded.entries.isEmpty)
        #expect(try Data(contentsOf: legacy) == corrupt)
        #expect(try backups(folder).count == 1)
    }

    @Test func legacyUnknownKindDoesNotHideGoodEntries() async throws {
        let folder = temporaryFolder()
        defer { try? manager.removeItem(at: folder) }
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let entries = [sample("first"), sample("future"), sample("last")]
        let data = try writeLegacy(ClipboardHistory(entries: entries), to: folder)
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var rows = try #require(object["entries"] as? [[String: Any]])
        rows[1]["kind"] = "futureKind"
        object["entries"] = rows
        let legacy = folder.appending(path: "history.json")
        try writeJSON(object, to: legacy)
        let original = try Data(contentsOf: legacy)
        let disk = ClipboardDisk(folder: folder)
        let loaded = try await disk.load()
        #expect(loaded.entries == [entries[0], entries[2]])
        try await disk.save(loaded)
        #expect(try Data(contentsOf: legacy) == original)
        #expect(!manager.fileExists(atPath: folder.appending(path: "index.json").path))
    }

    @Test @MainActor func automaticPruningDoesNotRewritePartialHistory() async throws {
        let folder = temporaryFolder()
        defer { try? manager.removeItem(at: folder) }
        let entries = [sample("old"), sample("missing")]
        try await ClipboardDisk(folder: folder).save(ClipboardHistory(entries: entries))
        try manager.removeItem(at: folder.appending(path: "Entries/\(entries[1].id).json"))
        let index = folder.appending(path: "index.json")
        let original = try Data(contentsOf: index)
        let store = ClipboardStore(folder: folder)
        let future = date.addingTimeInterval(60 * 86400)
        await store.load(at: future)
        await store.load(at: future)
        store.tick(at: future.addingTimeInterval(3600))
        // Even a no-op user action must not flush the skipped index rows.
        store.delete(sample("absent"))
        await store.flush()
        #expect(store.history.entries == [entries[0]])
        #expect(try Data(contentsOf: index) == original)
        #expect(try backups(folder).isEmpty)

        store.togglePin(entries[0])
        await store.flush()
        #expect(try backups(folder).count == 1)
        #expect(try Data(contentsOf: #require(backups(folder).first)) == original)
    }

    @Test func repeatedRecoveryKeepsOnlyTheThreeNewestBackups() async throws {
        let folder = temporaryFolder()
        defer { try? manager.removeItem(at: folder) }
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        for number in 0 ..< 5 {
            let index = folder.appending(path: "index.json")
            try Data("broken \(number)".utf8).write(to: index)
            _ = try await ClipboardDisk(folder: folder).load()
        }
        let kept = try backups(folder)
        #expect(kept.count == 3)
        let contents = try kept.map { try String(contentsOf: $0, encoding: .utf8) }
        #expect(contents == ["broken 2", "broken 3", "broken 4"])
    }

    @Test @MainActor func badThumbnailKeepsTheEntryAndUsesTheOriginalWhenReadable() async throws {
        let folder = temporaryFolder()
        defer { try? manager.removeItem(at: folder) }
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 3, pixelsHigh: 2, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        let data = try #require(bitmap.representation(using: .png, properties: [:]))
        var entry = sample("")
        entry.kind = .image
        entry.imageName = "sample.png"
        try await ClipboardDisk(folder: folder).save(
            ClipboardHistory(entries: [entry]), images: ["sample.png": data]
        )
        let thumbnail = folder.appending(path: "Thumbnails/sample.png")
        try Data("bad thumbnail".utf8).write(to: thumbnail)
        let loaded = try await ClipboardDisk(folder: folder).load()
        // The byte count is measured from the stored original.
        var expected = entry
        expected.byteCount = data.count
        #expect(loaded.entries == [expected])
        let recovered = await ClipboardThumbnails().load(thumbnail, size: 56)
        #expect(recovered != nil)
        try Data("bad original".utf8).write(to: folder.appending(path: "Images/sample.png"))
        let unavailable = await ClipboardThumbnails().load(thumbnail, size: 56)
        #expect(unavailable == nil)
        try manager.removeItem(at: thumbnail)
        let missing = await ClipboardThumbnails().load(thumbnail, size: 56)
        #expect(missing == nil)
    }
}
