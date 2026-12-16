import Foundation

/// Accepts only `regexp:` rules whose matching time is provably small on a host name (at most
/// `maxSubject` bytes). Anything the check cannot prove safe is rejected:
/// - longer than `maxLength`, backreferences, lookaround and other `(?…)` constructs except `(?:`;
/// - a group containing a variable quantifier or an alternation that is itself repeated, such as
///   `(a+)+`, `(\w*)*`, `(a|aa){2,}` or `(a+){3}`;
/// - more variable quantifiers (`*`, `+`, `?`, `{n,}`, `{n,m}`) than one, or two when the pattern is
///   anchored with `^`. Adjacent overlapping repetitions (`a*a*a*…`) are therefore refused: each one
///   multiplies the work by the subject length.
public enum RegexSafety {
    public static let maxLength = 256
    /// Host names are at most 253 bytes; longer subjects are never matched against a regular expression.
    public static let maxSubject = 253

    public static func isSafe(_ pattern: String) -> Bool {
        var scanner = Scanner(chars: Array(pattern.unicodeScalars))
        guard !scanner.chars.isEmpty, scanner.chars.count <= maxLength, scanner.run() else { return false }
        return scanner.variable <= (scanner.chars.first == "^" ? 2 : 1)
    }

    private struct Scanner {
        let chars: [Unicode.Scalar]
        var index = 0
        /// Per open group: it contains a variable quantifier or an alternation.
        var groups: [Bool] = []
        var variable = 0
        var lastWasRiskyGroup = false
        var lastWasQuantifier = false

        mutating func run() -> Bool {
            while index < chars.count {
                let char = chars[index]
                var quantifier = false
                var riskyGroup = false
                switch char {
                case "\\":
                    guard escape() else { return false }
                case "[":
                    guard skipClass() else { return false }
                case "(":
                    guard openGroup() else { return false }
                case ")":
                    guard let risky = groups.popLast() else { return false }
                    if risky {
                        markRisky()
                    }
                    riskyGroup = risky
                case "|":
                    markRisky()
                case "*", "+", "?", "{":
                    if lastWasQuantifier, char == "?" || char == "+" {
                        break // lazy or possessive modifier of the previous quantifier
                    }
                    guard quantify(char) else { return false }
                    quantifier = true
                default:
                    break
                }
                lastWasRiskyGroup = riskyGroup
                lastWasQuantifier = quantifier
                index += 1
            }
            return groups.isEmpty
        }

        /// Marks the innermost open group (if any) as containing something that repeats or branches.
        mutating func markRisky() {
            if !groups.isEmpty {
                groups[groups.count - 1] = true
            }
        }

        mutating func escape() -> Bool {
            guard index + 1 < chars.count else { return false }
            let next = chars[index + 1]
            // Backreferences (\1…\9, \k<name>) make matching exponential in general.
            if ("1" ... "9").contains(next) || next == "k" {
                return false
            }
            index += 1
            return true
        }

        mutating func skipClass() -> Bool {
            index += 1
            if index < chars.count, chars[index] == "^" {
                index += 1
            }
            if index < chars.count, chars[index] == "]" {
                index += 1 // a leading ] is literal
            }
            while index < chars.count {
                switch chars[index] {
                case "\\": index += 2
                case "[": return false // nested sets and set operations are not analysed
                case "]": return true
                default: index += 1
                }
            }
            return false
        }

        mutating func openGroup() -> Bool {
            if index + 1 < chars.count, chars[index + 1] == "?" {
                guard index + 2 < chars.count, chars[index + 2] == ":" else { return false }
                index += 2
            }
            groups.append(false)
            return true
        }

        /// `{n}`, `{n,}`, `{n,m}`, `*`, `+`, `?`.
        mutating func quantify(_ char: Unicode.Scalar) -> Bool {
            var repeats = char != "?"
            var isVariable = true
            if char == "{" {
                guard let close = chars[index...].firstIndex(of: "}") else { return false }
                let body = String(String.UnicodeScalarView(chars[(index + 1) ..< close]))
                let parts = body.split(separator: ",", omittingEmptySubsequences: false)
                guard (1 ... 2).contains(parts.count), let low = Int(parts[0]), low <= 255 else { return false }
                if parts.count == 1 {
                    isVariable = false
                    repeats = low > 1
                } else if parts[1].isEmpty {
                    repeats = true
                } else {
                    guard let high = Int(parts[1]), high >= low, high <= 255 else { return false }
                    isVariable = high > low
                    repeats = high > 1
                }
                index = close
            }
            if lastWasRiskyGroup, repeats {
                return false
            }
            if isVariable {
                variable += 1
                markRisky()
            }
            return true
        }
    }
}
