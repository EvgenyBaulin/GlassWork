import Foundation

/// What the Dictionary widget shows for a word typed in it.
public enum DictionaryCardResult: Equatable, Sendable {
    case empty
    case found(DictionaryCardEntry)
    case notFound(String)
}

public struct DictionaryCardEntry: Equatable, Sendable {
    public var headword: String
    public var pronunciation: String?
    public var partOfSpeech: String?
    /// The meaning; for a thesaurus entry, its sample sentence or its related words.
    public var text: String

    public init(headword: String, pronunciation: String? = nil, partOfSpeech: String? = nil, text: String) {
        self.headword = headword
        self.pronunciation = pronunciation
        self.partOfSpeech = partOfSpeech
        self.text = text
    }
}

/// Looks a word up in the dictionaries of the Mac and shapes the answer for the card. The reading and the parsing
/// are the ones Word of the Day uses.
public enum DictionaryCardLookup {
    public static let maxWordLength = 80

    public static func look(
        up word: String,
        read: (String) -> String? = { WordOfDayProvider.systemDefinition(for: $0) }
    ) -> DictionaryCardResult {
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }
        guard trimmed.count <= maxWordLength, let raw = read(trimmed) else { return .notFound(trimmed) }
        let entry = DictionaryEntryParser.parse(raw, word: trimmed)
        let text = entry.definition ?? entry.example
            ?? (entry.synonyms.isEmpty ? nil : entry.synonyms.joined(separator: ", "))
        guard let text, !text.isEmpty else { return .notFound(trimmed) }
        return .found(DictionaryCardEntry(
            headword: trimmed,
            pronunciation: entry.pronunciation,
            partOfSpeech: entry.partOfSpeech,
            text: text
        ))
    }

    /// The link that opens a word in the Dictionary app.
    public static func openURL(for word: String) -> URL? {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/")
        guard let encoded = word.trimmingCharacters(in: .whitespacesAndNewlines)
            .addingPercentEncoding(withAllowedCharacters: allowed)
        else { return nil }
        return URL(string: "dict://\(encoded)")
    }
}
