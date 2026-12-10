import Foundation

/// Converts a pasted Xray JSON array or config fragment into one rule per line.
public enum XrayImport {
    public static func lines(from text: String) -> String {
        var trimmed = text
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}\u{00A0}")))
        trimmed = stripTrailingCommas(trimmed)
        for candidate in [trimmed, "{" + trimmed + "}", "[" + trimmed + "]"] {
            guard let data = candidate.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) else { continue }
            var out: [String] = []
            collect(json, takeStrings: true, into: &out)
            if !out.isEmpty {
                return out.joined(separator: "\n")
            }
        }
        // Not valid JSON: take every quoted string that is not an object key.
        var out: [String] = []
        if let regex = try? NSRegularExpression(pattern: #""([^"\\]*(?:\\.[^"\\]*)*)"(?!\s*:)"#) {
            for line in text.components(separatedBy: .newlines) {
                for match in regex.matches(in: line, range: NSRange(line.startIndex..., in: line)) {
                    if let range = Range(match.range(at: 1), in: line) {
                        out.append(String(line[range]))
                    }
                }
            }
        }
        return out.isEmpty ? text : out.joined(separator: "\n")
    }

    /// Drops commas outside string literals that are followed only by whitespace and
    /// then `]`, `}` or the end of input.
    private static func stripTrailingCommas(_ text: String) -> String {
        let chars = Array(text)
        var out = String()
        var inString = false, escaped = false
        for (i, character) in chars.enumerated() {
            if inString {
                out.append(character)
                if escaped {
                    escaped = false
                } else if character == "\\" {
                    escaped = true
                } else if character == "\"" {
                    inString = false
                }
                continue
            }
            if character == "\"" {
                inString = true
            }
            if character == "," {
                let next = chars[(i + 1)...].first { !$0.isWhitespace }
                if next == nil || next == "]" || next == "}" {
                    continue
                }
            }
            out.append(character)
        }
        return out
    }

    /// Strings count only at the top level or under a `domain` key; other keys
    /// (type, outboundTag, ...) are searched for nested `domain` keys only.
    private static func collect(_ node: Any, takeStrings: Bool, into out: inout [String]) {
        if let text = node as? String {
            if takeStrings {
                out.append(text)
            }
        } else if let elements = node as? [Any] {
            elements.forEach { collect($0, takeStrings: takeStrings, into: &out) }
        } else if let dictionary = node as? [String: Any] {
            for key in dictionary.keys.sorted() {
                collect(dictionary[key]!, takeStrings: key == "domain", into: &out)
            }
        }
    }
}
