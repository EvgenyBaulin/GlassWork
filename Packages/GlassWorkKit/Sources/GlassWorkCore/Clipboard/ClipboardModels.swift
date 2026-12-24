import Foundation

public enum ClipboardKind: String, Codable, Sendable, CaseIterable {
    case text, link, image, file, color
}

/// A type's own limits. Zero follows the general ones.
public struct ClipboardKindRule: Codable, Sendable, Equatable {
    public var retentionDays = 0
    public var limit = 0

    public init(retentionDays: Int = 0, limit: Int = 0) {
        self.retentionDays = retentionDays
        self.limit = limit
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        retentionDays = try values.decodeIfPresent(Int.self, forKey: .retentionDays) ?? 0
        limit = try values.decodeIfPresent(Int.self, forKey: .limit) ?? 0
    }
}

public struct ClipboardSettings: Codable, Sendable, Equatable {
    /// Bundle identifiers of password managers. Nothing copied while one of them is in front is kept.
    public static let defaultExcludedApps = [
        "com.1password.1password", "com.agilebits.onepassword7", "com.agilebits.onepassword-osx",
        "com.apple.Passwords", "com.apple.keychainaccess", "com.bitwarden.desktop", "com.dashlane.dashlanephonefinal",
        "com.lastpass.LastPass", "com.markmcguill.strongbox.mac", "in.sinew.Enpass-Desktop",
        "me.proton.pass.electron", "org.keepassxc.keepassxc",
    ]

    /// Off until the user starts it: reading the pasteboard makes macOS show an access alert.
    public var isRecording = false
    /// Off by default: pasting into another app needs Accessibility.
    public var pasteOnClick = false
    public var retentionDays = 30
    /// How many entries are kept, pinned ones aside.
    public var historyLimit = ClipboardHistory.entryLimit
    public var byteLimit = ClipboardHistory.byteLimit
    public static let historyLimits = [50, 100, 250, 500]
    /// Pastes without formatting unless ⌥ is held, instead of the other way round.
    public var pastesPlainByDefault = false
    public var excludedApps = ClipboardSettings.defaultExcludedApps
    /// The menu bar shows the last item instead of the count. Off, so it stays private on shared screens.
    public var showsLastItem = false
    /// Raw kinds that are not saved. Strings, so a kind from a newer version stays in the file.
    public var ignoredKinds: [String] = []
    /// Larger pictures are not saved.
    public var imageByteLimit = ClipboardReader.imageLimit
    /// By raw kind. Every kind is written, so a reset is not undone by the older file.
    public var kindRules = ClipboardSettings.defaultKindRules
    public static let kindLimits = [10, 25, 50, 100]
    static var defaultKindRules: [String: ClipboardKindRule] {
        Dictionary(uniqueKeysWithValues: ClipboardKind.allCases.map { ($0.rawValue, ClipboardKindRule()) })
    }

    public init() {}

    public func saves(_ kind: ClipboardKind) -> Bool {
        !ignoredKinds.contains(kind.rawValue)
    }

    public mutating func setSaves(_ kind: ClipboardKind, _ saves: Bool) {
        ignoredKinds.removeAll { $0 == kind.rawValue }
        if !saves { ignoredKinds.append(kind.rawValue) }
    }

    public func rule(for kind: ClipboardKind) -> ClipboardKindRule {
        kindRules[kind.rawValue] ?? ClipboardKindRule()
    }

    /// The defaults, with the history left on or off as it was.
    public func restoringDefaults() -> ClipboardSettings {
        var result = ClipboardSettings()
        result.isRecording = isRecording
        return result
    }

    private enum CodingKeys: String, CodingKey {
        case isRecording, pasteOnClick, retentionDays, historyLimit, byteLimit, pastesPlainByDefault, excludedApps,
             showsLastItem, ignoredKinds, imageByteLimit, kindRules
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isRecording = try container.decodeIfPresent(Bool.self, forKey: .isRecording) ?? false
        pasteOnClick = try container.decodeIfPresent(Bool.self, forKey: .pasteOnClick) ?? false
        retentionDays = try container.decodeIfPresent(Int.self, forKey: .retentionDays) ?? 30
        historyLimit = try container.decodeIfPresent(Int.self, forKey: .historyLimit) ?? ClipboardHistory.entryLimit
        byteLimit = try container.decodeIfPresent(Int.self, forKey: .byteLimit) ?? ClipboardHistory.byteLimit
        pastesPlainByDefault = try container.decodeIfPresent(Bool.self, forKey: .pastesPlainByDefault) ?? false
        excludedApps = try container.decodeIfPresent([String].self, forKey: .excludedApps)
            ?? Self.defaultExcludedApps
        showsLastItem = try container.decodeIfPresent(Bool.self, forKey: .showsLastItem) ?? false
        ignoredKinds = (try? container.decodeIfPresent([String].self, forKey: .ignoredKinds)) ?? []
        imageByteLimit = (try? container.decodeIfPresent(Int.self, forKey: .imageByteLimit))
            ?? ClipboardReader.imageLimit
        kindRules = (try? container.decodeIfPresent([String: ClipboardKindRule].self, forKey: .kindRules))
            ?? Self.defaultKindRules
    }
}

public struct ClipboardEntry: Codable, Sendable, Equatable, Identifiable {
    public var id = UUID()
    public var kind: ClipboardKind { didSet { refreshMetadata() } }
    /// Text, link or hex color. For files, the paths on separate lines. Empty for images.
    public var text: String { didSet { refreshMetadata() } }
    /// Name of the image in the history folder.
    public var imageName: String?
    public var pixelWidth: Int?
    public var pixelHeight: Int?
    public var byteCount: Int
    public var appName: String? { didSet { refreshMetadata() } }
    public var date: Date
    public var isPinned = false
    /// Equal content has an equal fingerprint, so copying something twice keeps one entry.
    public var fingerprint: String
    public private(set) var metadata: ClipboardMetadata
    /// True when `text` is only the first `summaryLimit` characters; the full text lives in the payload file.
    public private(set) var isSummary = false
    /// How much of a text stays in memory; the rest is read from disk when pasting or searching.
    public static let summaryLimit = 360

    public init(
        kind: ClipboardKind,
        text: String,
        byteCount: Int,
        appName: String?,
        date: Date,
        fingerprint: String
    ) {
        self.kind = kind
        self.text = text
        self.byteCount = byteCount
        self.appName = appName
        self.date = date
        self.fingerprint = fingerprint == "\(kind.rawValue):\(text)"
            ? ClipboardReader.fingerprint(kind: kind, text: text) : fingerprint
        metadata = ClipboardMetadata(text: text, kind: kind, appName: appName)
    }

    private enum CodingKeys: String, CodingKey {
        case id, kind, text, imageName, pixelWidth, pixelHeight, byteCount, appName, date, isPinned, fingerprint,
             metadata
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        kind = try values.decode(ClipboardKind.self, forKey: .kind)
        text = try values.decode(String.self, forKey: .text)
        imageName = try values.decodeIfPresent(String.self, forKey: .imageName)
        pixelWidth = try values.decodeIfPresent(Int.self, forKey: .pixelWidth)
        pixelHeight = try values.decodeIfPresent(Int.self, forKey: .pixelHeight)
        byteCount = try values.decode(Int.self, forKey: .byteCount)
        appName = try values.decodeIfPresent(String.self, forKey: .appName)
        date = try values.decode(Date.self, forKey: .date)
        isPinned = try values.decode(Bool.self, forKey: .isPinned)
        fingerprint = try values.decode(String.self, forKey: .fingerprint)
        if fingerprint == "\(kind.rawValue):\(text)" {
            fingerprint = ClipboardReader.fingerprint(kind: kind, text: text)
        }
        metadata = try values.decodeIfPresent(ClipboardMetadata.self, forKey: .metadata)
            ?? ClipboardMetadata(text: text, kind: kind, appName: appName)
    }

    private mutating func refreshMetadata() {
        guard !isSummary else { return }
        metadata = ClipboardMetadata(text: text, kind: kind, appName: appName)
    }

    public var paths: [String] { metadata.paths }

    /// Referenced files stay outside history storage; only their paths occupy its budget.
    public var storageByteCount: Int { kind == .image || isSummary ? max(byteCount, 0) : text.utf8.count }

    /// The entry as the history keeps it in memory: long text and links are cut to `summaryLimit` characters,
    /// while the counts, fingerprint and the rest stay exact. Short entries come back unchanged.
    public func summarized() -> ClipboardEntry {
        guard kind == .text || kind == .link, !isSummary,
              let end = text.index(text.startIndex, offsetBy: Self.summaryLimit, limitedBy: text.endIndex),
              end < text.endIndex else { return self }
        var copy = self
        let head = String(text[..<end])
        copy.byteCount = text.utf8.count
        copy.isSummary = true
        copy.text = head
        copy.metadata = ClipboardMetadata(summarizing: metadata, text: head, kind: kind, appName: appName)
        return copy
    }

    /// A bounded first line for lists; image dimensions can be filled in after capture.
    public var title: String {
        kind == .image ? "\(pixelWidth ?? 0) × \(pixelHeight ?? 0)" : metadata.title
    }

    func matches(_ normalizedQuery: String) -> Bool {
        normalizedQuery.isEmpty || metadata.searchText.contains(normalizedQuery)
            || metadata.searchApp.contains(normalizedQuery)
    }
}

/// The history itself: newest first, no repeats, and the storage limits.
public struct ClipboardHistory: Codable, Sendable, Equatable {
    public static let entryLimit = 500
    public static let byteLimit = 500 * 1000 * 1000

    public private(set) var entries: [ClipboardEntry] = []

    public init(entries: [ClipboardEntry] = []) {
        self.entries = entries
    }

    public var pinned: [ClipboardEntry] {
        entries.filter(\.isPinned)
    }

    public var recent: [ClipboardEntry] {
        entries.filter { !$0.isPinned }
    }

    /// Copying something already in the history moves it to the top and keeps its pin.
    /// Returns the repeat it replaced, whose image is no longer needed.
    @discardableResult
    public mutating func insert(_ entry: ClipboardEntry) -> ClipboardEntry? {
        var new = entry
        let old = entries.first { $0.fingerprint == entry.fingerprint }
        new.isPinned = old?.isPinned ?? false
        entries.removeAll { $0.fingerprint == entry.fingerprint }
        entries.insert(new, at: 0)
        return old
    }

    /// Pins survive age, count and byte limits. The byte budget evicts only the oldest unpinned entries,
    /// so pins alone may exceed it.
    @discardableResult
    public mutating func prune(
        at date: Date, retentionDays: Int, limit: Int = entryLimit, byteLimit: Int = byteLimit,
        rules: [String: ClipboardKindRule] = [:]
    ) -> [ClipboardEntry] {
        let room = max(limit - pinned.count, 0)
        var kept = 0
        var keptOfKind: [ClipboardKind: Int] = [:]
        var removed: [ClipboardEntry] = []
        entries.removeAll { entry in
            guard !entry.isPinned else { return false }
            let rule = rules[entry.kind.rawValue] ?? ClipboardKindRule()
            let days = rule.retentionDays > 0 ? rule.retentionDays : retentionDays
            let ofKind = keptOfKind[entry.kind, default: 0]
            guard entry.date < date.addingTimeInterval(-Double(days) * 86400) || kept >= room
                || (rule.limit > 0 && ofKind >= rule.limit)
            else {
                kept += 1
                keptOfKind[entry.kind] = ofKind + 1
                return false
            }
            removed.append(entry)
            return true
        }
        var remaining = entries.reduce(0.0) { $0 + Double($1.storageByteCount) }
        let budget = Double(max(byteLimit, 0))
        var evicted: Set<UUID> = []
        for entry in entries.reversed() where !entry.isPinned && remaining > budget {
            evicted.insert(entry.id)
            remaining -= Double(entry.storageByteCount)
            removed.append(entry)
        }
        entries.removeAll { evicted.contains($0.id) }
        return removed
    }

    public mutating func togglePin(_ id: ClipboardEntry.ID) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].isPinned.toggle()
    }

    @discardableResult
    public mutating func remove(_ id: ClipboardEntry.ID) -> ClipboardEntry? {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return nil }
        return entries.remove(at: index)
    }

    /// Clears everything except what the user chose to keep.
    @discardableResult
    public mutating func removeUnpinned() -> [ClipboardEntry] {
        let removed = recent
        entries = pinned
        return removed
    }

    public func matching(_ query: String, kind: ClipboardKind?) -> [ClipboardEntry] {
        let normalized = ClipboardMetadata.normalize(query)
        return entries.filter { (kind == nil || $0.kind == kind) && $0.matches(normalized) }
    }
}
