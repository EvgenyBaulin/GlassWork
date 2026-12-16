import Foundation

/// Host names are matched in lower case, but regular expressions are case-sensitive: `^Ads\.` would
/// never match. Before a pattern is checked and compiled, its literal letters are lower-cased, outside
/// and inside bracket sets, so it matches as written. A leading `(?i)` is dropped (it then changes
/// nothing). Escapes are kept as written: `\D`, `\W`, `\S` and `\B` keep their meaning.
///
/// A range in a set covering upper-case letters is rewritten to the same characters with those letters
/// in lower case (`[A-Z]` → `[a-z]`, `[0-Z]` → `[0-@a-z]`), so nothing else in the range is lost.
/// Anything malformed is returned unchanged, for the later checks to refuse.
enum RegexCase {
    static func lowercased(_ pattern: String) -> String {
        var source = Substring(pattern)
        if source.hasPrefix("(?i)") {
            source = source.dropFirst(4)
        }
        let chars = Array(source.unicodeScalars)
        var out = String.UnicodeScalarView()
        var index = 0
        while index < chars.count {
            let char = chars[index]
            switch char {
            case "\\":
                out.append(char)
                if index + 1 < chars.count {
                    out.append(chars[index + 1])
                }
                index += 2
            case "[":
                guard let (set, next) = bracket(chars, from: index) else { return pattern }
                out.append(contentsOf: set.unicodeScalars)
                index = next
            default:
                out.append(lower(char))
                index += 1
            }
        }
        return String(out)
    }

    private static func lower(_ char: Unicode.Scalar) -> Unicode.Scalar {
        ("A" ... "Z").contains(char) ? Unicode.Scalar(char.value + 0x20) ?? char : char
    }

    private enum Item {
        /// A class escape such as `\d`, kept as written.
        case escape(Unicode.Scalar)
        case range(UInt32, UInt32)
    }

    /// The bracket set starting at `start`, rewritten, and the index after it; nil for a POSIX or
    /// property class, a nested set, set operations or a reversed range (left for the checks to refuse).
    private static func bracket(_ chars: [Unicode.Scalar], from start: Int) -> (String, Int)? {
        var index = start + 1
        var head = "["
        if index < chars.count, chars[index] == "^" {
            head += "^"
            index += 1
        }
        guard index < chars.count, chars[index] != ":" else { return nil }
        if chars[index] == "-", index + 1 < chars.count, chars[index + 1] == "-" {
            return nil
        }
        var items: [Item] = []
        var first = true
        while index < chars.count {
            if chars[index] == "]", !first {
                return (head + items.map(text).joined() + "]", index + 1)
            }
            let doubleAmpersand = chars[index] == "&" && index + 1 < chars.count && chars[index + 1] == "&"
            guard chars[index] != "[", !doubleAmpersand else { return nil }
            if chars[index] == "-", !first, index + 1 < chars.count, chars[index + 1] != "]" {
                return nil // `--` or a dash that is neither first, last, nor between two characters
            }
            first = false
            guard let (low, afterLow) = element(chars, at: index) else { return nil }
            index = afterLow
            guard case let .range(lowValue, _) = low, index + 1 < chars.count, chars[index] == "-",
                  chars[index + 1] != "]", let (high, afterHigh) = element(chars, at: index + 1),
                  case let .range(highValue, _) = high, highValue >= lowValue
            else {
                if index + 1 < chars.count, chars[index] == "-", chars[index + 1] != "]" {
                    return nil
                }
                items.append(low)
                continue
            }
            items.append(.range(lowValue, highValue))
            index = afterHigh
        }
        return nil
    }

    /// One character or escape inside a set.
    private static func element(_ chars: [Unicode.Scalar], at index: Int) -> (Item, Int)? {
        let char = chars[index]
        guard char == "\\" else { return (.range(char.value, char.value), index + 1) }
        guard index + 1 < chars.count else { return nil }
        let escaped = chars[index + 1]
        let isLiteral = escaped.isASCII && !escaped.properties.isAlphabetic && !("0" ... "9").contains(escaped)
        return (isLiteral ? .range(escaped.value, escaped.value) : .escape(escaped), index + 2)
    }

    private static func text(_ item: Item) -> String {
        switch item {
        case let .escape(char):
            return "\\" + String(char)
        case let .range(low, high):
            let upperLow: UInt32 = 0x41, upperHigh: UInt32 = 0x5A
            var parts: [(UInt32, UInt32)] = []
            if low < upperLow {
                parts.append((low, min(high, upperLow - 1)))
            }
            if high > upperHigh {
                parts.append((max(low, upperHigh + 1), high))
            }
            if low <= upperHigh, high >= upperLow {
                parts.append((max(low, upperLow) + 0x20, min(high, upperHigh) + 0x20))
            }
            return parts.filter { $0.0 <= $0.1 }.map { range(of: $0.0, $0.1) }.joined()
        }
    }

    /// One character or a range, each end escaped unless it is a letter or digit.
    private static func range(of low: UInt32, _ high: UInt32) -> String {
        low == high ? character(low) : character(low) + "-" + character(high)
    }

    private static func character(_ value: UInt32) -> String {
        guard let scalar = Unicode.Scalar(value) else { return "" }
        let plain = scalar.isASCII && (scalar.properties.isAlphabetic || ("0" ... "9").contains(scalar))
        return plain ? String(scalar) : "\\" + String(scalar)
    }
}
