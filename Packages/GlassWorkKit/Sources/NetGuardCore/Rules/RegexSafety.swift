import Foundation

/// Rejects `regexp:` rules that could take exponential time: patterns longer than `maxLength`, and a
/// group containing a quantifier that is itself quantified, such as `(a+)+`, `(\w*)*`, `(a|aa){2,}`.
/// Host names are at most 253 bytes, so the remaining patterns run in bounded time.
public enum RegexSafety {
    public static let maxLength = 256

    public static func isSafe(_ pattern: String) -> Bool {
        let chars = Array(pattern.unicodeScalars)
        guard chars.count <= maxLength else { return false }
        // For each open group: does it contain a quantifier or alternation?
        var groups: [Bool] = []
        var index = 0
        var inClass = false
        var lastClosedGroupRepeats = false
        while index < chars.count {
            let char = chars[index]
            var closedGroupRepeats = false
            switch char {
            case "\\":
                index += 2
                lastClosedGroupRepeats = false
                continue
            case "[" where !inClass:
                inClass = true
            case "]" where inClass:
                inClass = false
            case _ where inClass:
                break
            case "(":
                groups.append(false)
            case ")":
                closedGroupRepeats = groups.popLast() ?? false
                if closedGroupRepeats, !groups.isEmpty {
                    groups[groups.count - 1] = true
                }
            case "*", "+", "{", "?":
                let isLazyOrPossessive = (char == "?" || char == "+") && index > 0
                    && ["*", "+", "?", "}"].contains(chars[index - 1])
                if !isLazyOrPossessive {
                    if lastClosedGroupRepeats, char != "?" {
                        return false
                    }
                    if !groups.isEmpty {
                        groups[groups.count - 1] = true
                    }
                }
            case "|":
                if !groups.isEmpty {
                    groups[groups.count - 1] = true
                }
            default:
                break
            }
            lastClosedGroupRepeats = closedGroupRepeats
            index += 1
        }
        return true
    }
}
