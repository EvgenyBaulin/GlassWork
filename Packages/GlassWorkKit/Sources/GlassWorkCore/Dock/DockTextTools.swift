import Foundation

/// What the Text Tools widget does to a text.
public enum TextTransform: String, CaseIterable, Sendable, Equatable {
    case uppercase, lowercase, titleCase, camelCase, snakeCase, trim

    public static let optionKey = "textTools.transform"
    public static let defaultTransform = TextTransform.titleCase

    public init(options: [String: String]) {
        self = options[Self.optionKey].flatMap(Self.init(rawValue:)) ?? Self.defaultTransform
    }

    /// Defaults are not stored.
    public func write(to options: inout [String: String]) {
        options[Self.optionKey] = self == Self.defaultTransform ? nil : rawValue
    }

    public func apply(to text: String) -> String {
        switch self {
        case .uppercase: text.uppercased()
        case .lowercase: text.lowercased()
        case .titleCase: Self.titled(text)
        case .camelCase: Self.camel(text)
        case .snakeCase: Self.words(in: text).map { $0.lowercased() }.joined(separator: "_")
        case .trim: text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    // MARK: Case rules

    /// The first letter of every word in capitals and the rest in small letters. An apostrophe stays inside a word.
    static func titled(_ text: String) -> String {
        var result = ""
        var atStart = true
        for character in text {
            result += atStart && character.isLetter ? capitalized(character) : character.lowercased()
            atStart = !(character.isLetter || character.isNumber || character == "'" || character == "\u{2019}")
        }
        return result
    }

    /// One letter in capitals, as in a title: "ß" gives "Ss", not "SS".
    private static func capitalized(_ character: Character) -> String {
        let upper = character.uppercased()
        guard upper.count > 1, let first = upper.first else { return upper }
        return String(first) + upper.dropFirst().lowercased()
    }

    private static func camel(_ text: String) -> String {
        words(in: text).enumerated().map { index, word in
            index == 0 ? word.lowercased() : titled(word)
        }.joined()
    }

    /// The words of a text, whether they are set apart by spaces, punctuation, underscores or changes of case:
    /// "helloWorld", "hello_world" and "Hello World" all have two, and "HTTPServer" has "HTTP" and "Server".
    static func words(in text: String) -> [String] {
        var words: [String] = []
        var current: [Character] = []
        let characters = Array(text)
        for (index, character) in characters.enumerated() {
            guard character.isLetter || character.isNumber else {
                flush(&current, into: &words)
                continue
            }
            if let last = current.last, startsNewWord(last, character, next: characters[safe: index + 1]) {
                flush(&current, into: &words)
            }
            current.append(character)
        }
        flush(&current, into: &words)
        return words
    }

    private static func startsNewWord(_ previous: Character, _ character: Character, next: Character?) -> Bool {
        guard character.isUppercase else { return false }
        if previous.isLowercase || previous.isNumber {
            return true
        }
        // "HTTPServer": the last capital of a run begins the next word when a small letter follows it.
        return previous.isUppercase && next?.isLowercase == true
    }

    private static func flush(_ current: inout [Character], into words: inout [String]) {
        if !current.isEmpty {
            words.append(String(current))
            current = []
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

/// What the Text Tools card counts under the result.
public struct TextStats: Sendable, Equatable {
    /// Characters as a person sees them: an emoji or a letter with its accent is one.
    public let characters: Int
    public let words: Int

    public init(_ text: String) {
        characters = text.count
        var words = 0
        // Unicode joins words with an underscore; to a reader "snake_case" is two.
        let spaced = text.replacingOccurrences(of: "_", with: " ")
        spaced.enumerateSubstrings(in: spaced.startIndex..., options: .byWords) { _, _, _, _ in
            words += 1
        }
        self.words = words
    }
}
