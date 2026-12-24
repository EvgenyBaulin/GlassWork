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
    /// Full entries of long texts not on disk yet. The history itself only keeps their summaries.
    @ObservationIgnored private var pendingFull: [UUID: ClipboardEntry] = [:]
    @ObservationIgnored let textCache = ClipboardTextCache()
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

    /// Drops what can be read again: the cached full texts and the decoded thumbnails.
    public nonisolated func releaseCaches() {
        textCache.removeAll()
        Task.detached(priority: .utility) { await ClipboardThumbnails.shared.removeAll() }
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
            // Decoding the payloads leaves many freed pages behind; give them back off the main thread.
            Task.detached(priority: .utility) { MemoryRelief.trim() }
        } catch {
            // A damaged index or failed migration must never be replaced with an empty history.
            loadFailed = true
        }
    }

    public func apply(_ new: ClipboardSettings) {
        guard new != settings else { return }
        let retentionChanged = new.retentionDays != settings.retentionDays || new.historyLimit != settings.historyLimit
            || new.byteLimit != settings.byteLimit || new.kindRules != settings.kindRules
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
        let summary = capture.entry.summarized()
        if summary.isSummary {
            pendingFull[summary.id] = capture.entry
            textCache.set(capture.entry.text, for: summary.id)
        }
        if let old = history.insert(summary) { pendingFull[old.id] = nil }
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
        if let removed = history.remove(entry.id) { forget([removed]) }
        save()
    }

    public func clearAll() {
        if !history.recent.isEmpty { defersPruning = false }
        forget(history.removeUnpinned())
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

    /// The whole text of an entry: the summary when it is already complete, otherwise the cache or the disk.
    /// Nil when the entry is a summary and its payload cannot be read: a cut text is never handed out, or cached.
    public func fullText(for entry: ClipboardEntry) async -> String? {
        guard entry.isSummary else { return entry.text }
        if let cached = textCache.text(for: entry.id) { return cached }
        let held = pendingFull[entry.id]?.text
        let stored = held == nil ? await disk.payloadText(id: entry.id) : nil
        guard let text = held ?? stored else { return nil }
        textCache.set(text, for: entry.id)
        return text
    }

    /// Removed entries leave no full text behind, in memory or in the cache.
    private func forget(_ entries: [ClipboardEntry]) {
        for entry in entries {
            textCache.remove(entry.id)
            pendingFull[entry.id] = nil
        }
    }

    /// For `ClipboardSearch.update`: reads full texts through this store, never on the main thread's time.
    public var payloadMatcher: ClipboardPayloadMatcher {
        { [self] ids, query in await payloadMatches(ids: ids, query: query) }
    }

    /// Which of the entries have the query inside their full text, for searching past the summaries.
    /// Works in chunks and stops early when the calling task is cancelled.
    public func payloadMatches(ids: [UUID], query: String) async -> Set<UUID> {
        let needle = ClipboardMetadata.normalize(query)
        var found = Set<UUID>()
        var onDisk: [UUID] = []
        for id in ids {
            if let held = pendingFull[id] {
                if ClipboardMetadata.normalize(held.text).contains(needle) { found.insert(id) }
            } else {
                onDisk.append(id)
            }
        }
        if !onDisk.isEmpty, !Task.isCancelled { await found.formUnion(disk.payloadMatches(ids: onDisk, query: needle)) }
        return found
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
            byteLimit: settings.byteLimit,
            rules: settings.kindRules
        )
        forget(removed)
        guard !removed.isEmpty, saveChanges else { return }
        save()
    }

    /// Small index writes are ordered; payloads are written only for newly captured entries.
    private func save() {
        guard !loadFailed else { return }
        let previous = saveTask
        let snapshot = history
        let images = pendingImages
        let kept = Set(snapshot.entries.map(\.id))
        pendingFull = pendingFull.filter { kept.contains($0.key) }
        let payloads = pendingFull
        saveTask = Task { [disk] in
            await previous?.value
            do {
                try await disk.save(snapshot, images: images, payloads: payloads)
                for (id, entry) in payloads where pendingFull[id]?.text == entry.text { pendingFull[id] = nil }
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
