import Foundation

public struct EmojiEntry: Equatable, Hashable, Sendable {
    public let character: String
    /// The Unicode name in lower case, which the search reads.
    public let name: String
}

/// The emoji the system's Unicode data knows, found by name, and the ones used last.
public enum EmojiCatalog {
    public static let recentKey = "emoji.recent"
    public static let recentLimit = 16
    public static let defaultRecent = [
        "😀", "😂", "🥲", "😍", "🤔", "🙌", "👍", "🔥", "🎉", "✅", "🚀", "☕️", "💡", "📌", "❤️", "👀",
    ]

    /// Every single-character emoji, in Unicode order. Built once, from the standard library's Unicode tables.
    public static let all: [EmojiEntry] = build()

    private static let ranges: [ClosedRange<UInt32>] = [0x203C ... 0x3299, 0x1F004 ... 0x1FAFF]
    private static let skipped: [ClosedRange<UInt32>] = [0x1F1E6 ... 0x1F1FF, 0x1F3FB ... 0x1F3FF]

    static func build() -> [EmojiEntry] {
        var entries: [EmojiEntry] = []
        for range in ranges {
            for value in range {
                guard let scalar = Unicode.Scalar(value), !skipped.contains(where: { $0.contains(value) }) else {
                    continue
                }
                let properties = scalar.properties
                guard properties.isEmoji, !properties.isEmojiModifier, let name = properties.name else { continue }
                // Symbols that default to text need the selector to be drawn as a picture.
                let character = properties.isEmojiPresentation ? String(scalar) : String(scalar) + "\u{FE0F}"
                entries.append(EmojiEntry(character: character, name: name.lowercased()))
            }
        }
        return entries
    }

    /// Entries whose name holds every word typed; names that start with the first word come first.
    public static func search(_ query: String, in entries: [EmojiEntry] = all, limit: Int = recentLimit)
        -> [EmojiEntry]
    {
        let words = query.lowercased().split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard let first = words.first else { return [] }
        let matches = entries.filter { entry in words.allSatisfy { entry.name.contains($0) } }
        let leading = matches.filter { $0.name.hasPrefix(first) }
        let rest = matches.filter { !$0.name.hasPrefix(first) }
        return Array((leading + rest).prefix(limit))
    }

    // MARK: Recent

    public static func recent(options: [String: String]) -> [String] {
        let saved = options[recentKey]?.split(separator: " ").map(String.init) ?? []
        return saved.isEmpty ? defaultRecent : Array(saved.prefix(recentLimit))
    }

    /// The emoji just used goes first; a repeat moves up instead of adding a copy. The first use replaces the
    /// suggestions, which were never chosen.
    public static func pushed(_ emoji: String, options: [String: String]) -> [String: String] {
        let used = options[recentKey]?.split(separator: " ").map(String.init) ?? []
        let list = Array(([emoji] + used.filter { $0 != emoji }).prefix(recentLimit))
        var result = options
        result[recentKey] = list.joined(separator: " ")
        return result
    }
}
