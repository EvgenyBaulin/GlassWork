import Foundation
import os

/// Serial disk transactions: payloads first, then an atomic index, then obsolete files.
actor ClipboardDisk {
    private let folder: URL
    private let manager = FileManager.default
    private let log = Logger(subsystem: "io.github.evgenybaulin.GlassWork", category: "clipboard")
    private var persisted: [UUID: ClipboardEntry] = [:]
    private var legacyImages: Set<String> = []
    private var isLoaded = false
    private var pendingImages: [String: Data] = [:]
    private(set) var needsRecovery = false
    private var recoveryHistory: ClipboardHistory?
    private var needsIndexBackup = false

    init(folder: URL) { self.folder = folder }

    private var indexURL: URL { folder.appending(path: "index.json") }
    private var legacyURL: URL { folder.appending(path: "history.json") }
    private var payloads: URL { folder.appending(path: "Entries", directoryHint: .isDirectory) }
    private var images: URL { folder.appending(path: "Images", directoryHint: .isDirectory) }
    private var thumbnails: URL { folder.appending(path: "Thumbnails", directoryHint: .isDirectory) }

    private func payloadURL(_ id: UUID) -> URL { payloads.appending(path: "\(id.uuidString).json") }

    func load() throws -> ClipboardHistory {
        if isLoaded { return ClipboardHistory(entries: loadedEntries) }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard manager.fileExists(atPath: indexURL.path) else {
            return try loadLegacy(using: decoder)
        }
        let index: ClipboardIndex
        do {
            index = try decoder.decode(ClipboardIndex.self, from: boundedData(indexURL, limit: 1024 * 1024))
            guard index.version == 1 else { throw CocoaError(.fileReadCorruptFile) }
        } catch {
            log.warning("Skipped 1 unreadable clipboard index; trying the legacy backup")
            // If preservation fails, leave the original in place and refuse subsequent writes.
            try preserveIndex(move: true)
            needsRecovery = true
            return try loadLegacy(using: decoder)
        }
        legacyImages = index.legacyImages ?? []
        var entries: [ClipboardEntry] = []
        var seen = Set<UUID>()
        var skipped = index.skippedCount
        for item in index.entries {
            do {
                var entry = try decoder.decode(
                    ClipboardEntry.self,
                    from: boundedData(payloadURL(item.id), limit: 12 * 1024 * 1024)
                )
                guard entry.id == item.id, seen.insert(entry.id).inserted else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                entry.isPinned = item.isPinned
                entries.append(entry)
            } catch {
                skipped += 1
            }
        }
        if skipped > 0 {
            log
                .warning(
                    "Skipped \(skipped, privacy: .public) clipboard entries; loaded \(entries.count, privacy: .public)"
                )
            needsRecovery = true
            needsIndexBackup = true
        }
        persisted = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        isLoaded = true
        fillByteCounts(&entries)
        loadedEntries = entries
        let history = ClipboardHistory(entries: entries)
        if needsRecovery { recoveryHistory = history } else { cleanOrphans() }
        return history
    }

    private var loadedEntries: [ClipboardEntry] = []

    private func fillByteCounts(_ entries: inout [ClipboardEntry]) {
        for position in entries.indices {
            if entries[position].kind == .file {
                entries[position].byteCount = ClipboardReader.fileBytes(paths: entries[position].paths)
            } else if let name = entries[position].imageName,
                      let size = try? images.appending(path: name).resourceValues(forKeys: [.fileSizeKey]).fileSize
            {
                entries[position].byteCount = size
            }
        }
    }

    func imageData(name: String) -> Data? {
        try? boundedData(images.appending(path: name), limit: ClipboardReader.imageLimit)
    }

    private func boundedData(_ url: URL, limit: Int) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: limit + 1) ?? Data()
        guard data.count <= limit else { throw CocoaError(.fileReadTooLarge) }
        return data
    }

    private func loadLegacy(using decoder: JSONDecoder) throws -> ClipboardHistory {
        // A previous launch may have preserved a broken index without writing a replacement yet.
        let names = (try? manager.contentsOfDirectory(atPath: folder.path)) ?? []
        if names.contains(where: { $0.hasPrefix("index.corrupt-") && $0.hasSuffix(".json") }) {
            needsRecovery = true
        }
        var legacy: ClipboardLegacyHistory?
        if manager.fileExists(atPath: legacyURL.path) {
            do {
                legacy = try decoder.decode(
                    ClipboardLegacyHistory.self,
                    from: boundedData(legacyURL, limit: ClipboardHistory.byteLimit)
                )
            } catch {
                log.warning("Skipped 1 unreadable clipboard legacy backup; loaded 0 entries")
                needsRecovery = true
            }
        }
        let history = ClipboardHistory(entries: legacy?.entries ?? [])
        legacyImages = Set(history.entries.compactMap(\.imageName))
        if let legacy, legacy.skippedCount > 0 {
            needsRecovery = true
            log
                .warning(
                    "Skipped \(legacy.skippedCount, privacy: .public) legacy clipboard entries; loaded \(history.entries.count, privacy: .public)"
                )
        }
        // The untouched legacy file remains a migration backup, including its image references.
        if legacy != nil, !needsRecovery {
            isLoaded = true
            do { try save(history) } catch {
                isLoaded = false
                throw error
            }
        } else {
            persisted = [:]
            isLoaded = true
            if needsRecovery { recoveryHistory = history } else { cleanOrphans() }
        }
        loadedEntries = history.entries
        return history
    }

    func save(_ history: ClipboardHistory, images newImages: [String: Data] = [:]) throws {
        // Recording may start before startup loading finishes. Never overwrite unread history.
        if !isLoaded, manager.fileExists(atPath: indexURL.path) || manager.fileExists(atPath: legacyURL.path) {
            throw CocoaError(.fileReadUnknown)
        }
        // Loading a partial history alone must not replace the original index or its payloads.
        if history == recoveryHistory, newImages.isEmpty { return }
        if needsIndexBackup {
            try preserveIndex(move: false)
            needsIndexBackup = false
        }
        pendingImages.merge(newImages, uniquingKeysWith: { _, new in new })
        try prepare()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        for (name, data) in pendingImages {
            try write(data, to: images.appending(path: name))
        }
        for entry in history.entries where persisted[entry.id] == nil {
            try write(encoder.encode(entry), to: payloadURL(entry.id))
            if let name = entry.imageName,
               let thumbnail = ClipboardThumbnails.png(from: images.appending(path: name), size: 56)
            {
                try? write(thumbnail, to: thumbnails.appending(path: name))
            }
        }
        let index = ClipboardIndex(
            entries: history.entries.map { ClipboardIndex.Item(id: $0.id, isPinned: $0.isPinned) },
            legacyImages: legacyImages
        )
        try write(encoder.encode(index), to: indexURL)
        let current = Dictionary(history.entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let keptImages = Set(history.entries.compactMap(\.imageName)).union(legacyImages)
        for (id, entry) in persisted where current[id] == nil {
            try? manager.removeItem(at: payloadURL(id))
            if let name = entry.imageName, !keptImages.contains(name) {
                try? manager.removeItem(at: images.appending(path: name))
                try? manager.removeItem(at: thumbnails.appending(path: name))
            }
        }
        persisted = current
        pendingImages = [:]
        isLoaded = true
        loadedEntries = history.entries
        needsRecovery = false
        recoveryHistory = nil
    }

    private func preserveIndex(move: Bool) throws {
        let stamp = Date().ISO8601Format(.iso8601(timeZone: .gmt, includingFractionalSeconds: true))
            .replacingOccurrences(of: ":", with: "-")
        var suffix = 0
        var backup = folder.appending(path: "index.corrupt-\(stamp)-000000.json")
        while manager.fileExists(atPath: backup.path) {
            suffix += 1
            let sequence = String(format: "%06d", suffix)
            backup = folder.appending(path: "index.corrupt-\(stamp)-\(sequence).json")
        }
        if move {
            try manager.moveItem(at: indexURL, to: backup)
        } else {
            try manager.copyItem(at: indexURL, to: backup)
        }
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup.path)
        let backups = try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("index.corrupt-") && $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        for old in backups.dropFirst(3) { try manager.removeItem(at: old) }
    }

    private func cleanOrphans() {
        let keptImages = Set(persisted.values.compactMap(\.imageName)).union(legacyImages)
        let keptPayloads = Set(persisted.keys.map { "\($0.uuidString).json" })
        for (directory, kept) in [(images, keptImages), (thumbnails, keptImages), (payloads, keptPayloads)] {
            let names = (try? manager.contentsOfDirectory(atPath: directory.path)) ?? []
            for name in names where !kept.contains(name) {
                try? manager.removeItem(at: directory.appending(path: name))
            }
        }
    }

    private func prepare() throws {
        for directory in [folder, images, thumbnails, payloads] {
            try manager.createDirectory(
                at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
        }
    }

    private func write(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
