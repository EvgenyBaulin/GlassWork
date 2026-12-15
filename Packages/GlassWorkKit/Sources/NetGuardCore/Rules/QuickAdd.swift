import Foundation

/// Turns what the user typed or pasted into one rule line.
public enum QuickAdd {
    public enum Outcome: Equatable, Sendable {
        case add(String)
        case duplicate(String)
        case invalid
    }

    /// - Parameters:
    ///   - input: a host, a pasted URL, a list name, or a ready rule such as `full:a.example.com`.
    ///   - knownLists: names of the available site lists; a bare word among them becomes `geosite:<word>`.
    ///   - existingRules: the current rule text, to avoid adding the same rule twice.
    public static func resolve(_ input: String, knownLists: Set<String>, existingRules: String) -> Outcome {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let rule = rule(for: text, knownLists: knownLists) else { return .invalid }
        let present = Set(existingRules.split(whereSeparator: \.isNewline).map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        })
        return present.contains(rule.lowercased()) ? .duplicate(rule) : .add(rule)
    }

    private static func rule(for text: String, knownLists: Set<String>) -> String? {
        if let colon = text.firstIndex(of: ":"), !text.contains("://") {
            let prefix = text[..<colon].lowercased()
            let value = String(text[text.index(after: colon)...])
            switch prefix {
            case "geosite":
                return SiteListReference.parse(value)?.key
            case "domain", "full":
                return HostNormalizer.normalize(value).flatMap { isHost($0) ? prefix + ":" + $0 : nil }
            case "keyword", "regexp":
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                let line = prefix + ":" + trimmed
                return trimmed.isEmpty || !RuleSet.parse(line).issues.isEmpty ? nil : line
            default:
                break
            }
        }
        let lower = text.lowercased()
        if knownLists.contains(lower), SiteListName.isValid(lower) {
            return "geosite:" + lower
        }
        guard let host = host(in: text) else { return nil }
        return "domain:" + host
    }

    /// The host of a pasted URL or bare address, without `www.`, port, path or credentials.
    static func host(in text: String) -> String? {
        var rest = Substring(text)
        if let scheme = rest.range(of: "://") {
            rest = rest[scheme.upperBound...]
        }
        if let end = rest.firstIndex(where: { "/?#".contains($0) }) {
            rest = rest[..<end]
        }
        if let atSign = rest.lastIndex(of: "@") {
            rest = rest[rest.index(after: atSign)...]
        }
        if let colon = rest.lastIndex(of: ":"), rest[rest.index(after: colon)...].allSatisfy(\.isNumber) {
            rest = rest[..<colon]
        }
        guard var host = HostNormalizer.normalize(String(rest)) else { return nil }
        if host.hasPrefix("www."), host.count > 4 {
            host.removeFirst(4)
        }
        return isHost(host) ? host : nil
    }

    /// Dot-separated labels of letters, digits, `-` and `_`, at least two labels (or an IPv4 address).
    private static func isHost(_ host: String) -> Bool {
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, host.count <= 253 else { return false }
        return labels.allSatisfy { label in
            !label.isEmpty && label.count <= 63 && label
                .allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
        }
    }
}

public extension QuickAdd {
    /// Rule text with the plain `geosite:<name>` line added, or removed when it is there.
    static func toggling(list name: String, in text: String) -> String {
        let line = "geosite:" + name
        var lines = text.split(whereSeparator: \.isNewline).map(String.init)
        let before = lines.count
        lines.removeAll { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == line }
        if lines.count == before {
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }
}
