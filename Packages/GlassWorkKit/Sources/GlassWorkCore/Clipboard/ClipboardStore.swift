import Foundation
import Observation

/// The clipboard history shown by the panels. The app feeds it; it never reads the pasteboard itself.
@MainActor
@Observable
public final class ClipboardStore {
    public private(set) var history = ClipboardHistory() {
        didSet {
            revision &+= 1
            searchResult = ClipboardSearchResult(entries: history.entries)
        }
    }

    public private(set) var revision: UInt64 = 0
    public private(set) var searchResult = ClipboardSearchResult()
    public private(set) var settings = ClipboardSettings()
    public private(set) var lastCapture: Date?
    /// The user set this app to "Don't Allow" for pasteboard access in System Settings.
    public var isAccessDenied = false

    @ObservationIgnored public let folder: URL
    @ObservationIgnored private let disk: ClipboardDisk
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var pendingImages: [String: Data] = [:]
    public private(set) var readyImages: Set<String> = []
    @ObservationIgnored private var loadFailed = false
    @ObservationIgnored private var lastPrune = Date.distantPast
    @ObservationIgnored private var defersPruning = false

    public static var defaultFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "GlassWork/Clipboard", directoryHint: .isDirectory)
    }

    public init(folder: URL = ClipboardStore.defaultFolder) {
        self.folder = folder
        disk = ClipboardDisk(folder: folder)
    }

    /// Reads the history. Separate from `init`, so a monitor made in a test leaves the user's files alone.
    public func load(at date: Date = Date()) async {
        do {
            let loaded = try await disk.load()
            readyImages.formUnion(loaded.entries.compactMap(\.imageName))
            // Copies made while the disk was loading belong ahead of the restored history.
            let needsRecovery = await disk.needsRecovery
            let hasNewEntries = !history.entries.isEmpty && history != loaded
            defersPruning = needsRecovery && !hasNewEntries
            var merged = loaded
            for entry in history.entries.reversed() { merged.insert(entry) }
            history = merged
            loadFailed = false
            prune(at: date)
            if hasNewEntries { save() }
        } catch {
            // A damaged index or failed migration must never be replaced with an empty history.
            loadFailed = true
        }
    }

    public func apply(_ new: ClipboardSettings) {
        guard new != settings else { return }
        let retentionChanged = new.retentionDays != settings.retentionDays || new.historyLimit != settings.historyLimit
            || new.byteLimit != settings.byteLimit
        settings = new
        if retentionChanged {
            defersPruning = false
            prune(at: Date())
        }
    }

    public func add(_ capture: ClipboardCapture) {
        defersPruning = false
        if let image = capture.image, let name = capture.entry.imageName {
            pendingImages[name] = image
        }
        history.insert(capture.entry)
        lastCapture = capture.entry.date
        prune(at: capture.entry.date, saveChanges: false)
        save()
    }

    public func togglePin(_ entry: ClipboardEntry) {
        if history.entries.contains(where: { $0.id == entry.id }) { defersPruning = false }
        history.togglePin(entry.id)
        save()
    }

    public func delete(_ entry: ClipboardEntry) {
        if history.entries.contains(where: { $0.id == entry.id }) { defersPruning = false }
        history.remove(entry.id)
        save()
    }

    public func clearAll() {
        if !history.recent.isEmpty { defersPruning = false }
        history.removeUnpinned()
        save()
    }

    public func imageURL(for entry: ClipboardEntry) -> URL? {
        entry.imageName.flatMap { name in
            guard readyImages.contains(name) else { return nil }
            return folder.appending(path: "Images", directoryHint: .isDirectory)
                .appending(path: name, directoryHint: .notDirectory)
        }
    }

    public func thumbnailURL(for entry: ClipboardEntry) -> URL? {
        entry.imageName.flatMap { name in
            readyImages.contains(name) ? folder.appending(path: "Thumbnails").appending(path: name) : nil
        }
    }

    /// New captures can be copied while their disk transaction is still pending.
    public func imageData(for entry: ClipboardEntry) async -> Data? {
        guard let name = entry.imageName else { return nil }
        if let data = pendingImages[name] { return data }
        return await disk.imageData(name: name)
    }

    /// Called on every monitor read. Old entries only need checking now and then.
    public func tick(at date: Date) {
        guard date.timeIntervalSince(lastPrune) >= 3600 else { return }
        prune(at: date)
    }

    /// Writes are finished, for tests that read the folder back.
    func flush() async {
        await saveTask?.value
    }

    private func prune(at date: Date, saveChanges: Bool = true) {
        guard !defersPruning else { return }
        lastPrune = date
        let removed = history.prune(
            at: date,
            retentionDays: settings.retentionDays,
            limit: max(settings.historyLimit, 1),
            byteLimit: settings.byteLimit
        )
        guard !removed.isEmpty, saveChanges else { return }
        save()
    }

    /// Small index writes are ordered; payloads are written only for newly captured entries.
    private func save() {
        guard !loadFailed else { return }
        let previous = saveTask
        let snapshot = history
        let images = pendingImages
        saveTask = Task { [disk] in
            await previous?.value
            do {
                try await disk.save(snapshot, images: images)
                readyImages = Set(snapshot.entries.compactMap(\.imageName))
                for (name, data) in images where pendingImages[name] == data { pendingImages[name] = nil }
            } catch {
                // Keep image bytes available for a later retry after a transient write failure.
                for (name, data) in images where pendingImages[name] == nil {
                    pendingImages[name] = data
                }
            }
        }
    }
}
