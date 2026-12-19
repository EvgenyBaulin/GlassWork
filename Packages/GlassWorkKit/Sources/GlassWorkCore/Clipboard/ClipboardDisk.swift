import Foundation

/// Serial disk transactions: payloads first, then an atomic index, then obsolete files.
actor ClipboardDisk {
    private struct Item: Codable {
        let id: UUID
        let isPinned: Bool
    }

    private struct Index: Codable {
        var version = 1
        let entries: [Item]
        let legacyImages: Set<String>?
    }

    private let folder: URL
    private let manager = FileManager.default
    private var persisted: [UUID: ClipboardEntry] = [:]
    private var legacyImages: Set<String> = []
    private var isLoaded = false
    private var pendingImages: [String: Data] = [:]

    init(folder: URL) { self.folder = folder }

    private var indexURL: URL { folder.appending(path: "index.json") }
    private var legacyURL: URL { folder.appending(path: "history.json") }
    private var payloads: URL { folder.appending(path: "Entries", directoryHint: .isDirectory) }
    private var images: URL { folder.appending(path: "Images", directoryHint: .isDirectory) }
    private var thumbnails: URL { folder.appending(path: "Thumbnails", directoryHint: .isDirectory) }

    private func payloadURL(_ id: UUID) -> URL { payloads.appending(path: "\(id.uuidString).json") }

    func load() throws -> ClipboardHistory {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        // The untouched legacy file remains a migration backup, including its image references.
        if !manager.fileExists(atPath: indexURL.path), manager.fileExists(atPath: legacyURL.path) {
            let legacy = try decoder.decode(ClipboardHistory.self, from: Data(contentsOf: legacyURL))
            legacyImages = Set(legacy.entries.compactMap(\.imageName))
            isLoaded = true
            try save(legacy)
            return legacy
        }
        var entries: [ClipboardEntry] = []
        if manager.fileExists(atPath: indexURL.path) {
            let index = try decoder.decode(Index.self, from: Data(contentsOf: indexURL))
            legacyImages = index.legacyImages ?? []
            guard index.version == 1 else { throw CocoaError(.fileReadCorruptFile) }
            for item in index.entries {
                var entry = try decoder.decode(ClipboardEntry.self, from: Data(contentsOf: payloadURL(item.id)))
                guard entry.id == item.id else { throw CocoaError(.fileReadCorruptFile) }
                entry.isPinned = item.isPinned
                entries.append(entry)
            }
        }
        persisted = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        isLoaded = true
        cleanOrphans()
        return ClipboardHistory(entries: entries)
    }

    func save(_ history: ClipboardHistory, images newImages: [String: Data] = [:]) throws {
        // Recording may start before startup loading finishes. Never overwrite unread history.
        if !isLoaded, manager.fileExists(atPath: indexURL.path) || manager.fileExists(atPath: legacyURL.path) {
            throw CocoaError(.fileReadUnknown)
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
        let index = Index(
            entries: history.entries.map { Item(id: $0.id, isPinned: $0.isPinned) },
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
