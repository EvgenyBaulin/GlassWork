import Foundation

/// One rule line as the plain list of added sites shows it.
public struct RuleEntry: Equatable, Sendable, Identifiable {
    public enum Kind: Equatable, Sendable {
        /// A site with its subdomains, or one exact address.
        case site(String)
        case list(String)
        /// Every address containing the text.
        case containing(String)
        /// A pattern, or a line the filter cannot use: it can only be read in the text editor.
        case advanced
    }

    /// Index of the line in the rule text.
    public let id: Int
    public let kind: Kind

    public static func entries(in text: String) -> [RuleEntry] {
        text.components(separatedBy: "\n").enumerated().compactMap { index, raw in
            let line = RuleSet.clean(raw)
            guard !line.isEmpty, !line.hasPrefix("#"), !line.hasPrefix("//") else { return nil }
            return RuleEntry(id: index, kind: kind(of: line))
        }
    }

    /// The rule text without one line.
    public static func removing(_ entry: RuleEntry, from text: String) -> String {
        var lines = text.components(separatedBy: "\n")
        guard lines.indices.contains(entry.id) else { return text }
        lines.remove(at: entry.id)
        return lines.joined(separator: "\n")
    }

    private static func kind(of line: String) -> Kind {
        guard let colon = line.firstIndex(of: ":") else { return .containing(line) }
        let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty else { return .advanced }
        return switch line[..<colon].lowercased() {
        case "domain", "full": .site(value)
        case "geosite": .list(value)
        case "keyword": .containing(value)
        default: .advanced
        }
    }
}
