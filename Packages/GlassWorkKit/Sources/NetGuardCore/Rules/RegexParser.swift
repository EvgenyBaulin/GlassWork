import Foundation

/// A set of characters for the regex analysis: exact for ASCII, one bucket for everything else. Letters
/// always come with their other case, so the sets hold with or without case-insensitive matching.
struct RegexCharSet: Equatable {
    var low: UInt64 = 0
    var high: UInt64 = 0
    /// Contains characters outside ASCII.
    var other = false

    static let empty = RegexCharSet()
    static let all = RegexCharSet(low: .max, high: .max, other: true)
    static let digits = RegexCharSet(range: 0x30 ... 0x39)
    static let word: RegexCharSet = {
        var set = RegexCharSet(range: 0x30 ... 0x39)
        set.insert(range: 0x41 ... 0x5A)
        set.insert(range: 0x61 ... 0x7A)
        set.insert(0x5F)
        set.other = true
        return set
    }()

    static let space: RegexCharSet = {
        var set = RegexCharSet(range: 0x09 ... 0x0D)
        set.insert(0x20)
        set.other = true
        return set
    }()

    init(low: UInt64 = 0, high: UInt64 = 0, other: Bool = false) {
        self.low = low
        self.high = high
        self.other = other
    }

    init(range: ClosedRange<UInt32>) {
        insert(range: range)
    }

    init(scalar: Unicode.Scalar) {
        insert(range: scalar.value ... scalar.value)
    }

    mutating func insert(_ value: UInt32) {
        insert(range: value ... value)
    }

    mutating func insert(range: ClosedRange<UInt32>) {
        if range.upperBound > 127 {
            other = true
        }
        guard range.lowerBound <= 127 else { return }
        for value in range.lowerBound ... min(range.upperBound, 127) {
            if value < 64 {
                low |= 1 << UInt64(value)
            } else {
                high |= 1 << UInt64(value - 64)
            }
        }
    }

    func union(_ set: RegexCharSet) -> RegexCharSet {
        RegexCharSet(low: low | set.low, high: high | set.high, other: other || set.other)
    }

    func intersects(_ set: RegexCharSet) -> Bool {
        low & set.low != 0 || high & set.high != 0 || (other && set.other)
    }

    /// Everything not in the set (characters outside ASCII are assumed to be in both).
    var inverted: RegexCharSet {
        RegexCharSet(low: ~low, high: ~high, other: true)
    }

    /// Adds the other case of every ASCII letter in the set.
    var caseClosed: RegexCharSet {
        // Bits 1...26 of `high` are A...Z (65...90), bits 33...58 are a...z (97...122).
        let letters: UInt64 = 0x03FF_FFFF << 1
        let upper = high & letters
        let lower = (high >> 32) & letters
        return RegexCharSet(low: low, high: high | (upper << 32) | lower, other: other)
    }
}

/// A parsed regular expression, reduced to what decides its matching cost.
indirect enum RegexNode {
    case char(RegexCharSet)
    /// A zero-width assertion; `start` for `^` and `\A`.
    case anchor(start: Bool)
    /// Alternatives, each a sequence.
    case group([[RegexNode]])
    case repetition(RegexNode, min: Int, max: Int?)
}

/// Parses the ICU syntax used by `NSRegularExpression`, accepting only constructs whose behaviour is
/// understood: no backreferences, lookaround, set operations, comments, free-spacing mode, or escapes
/// whose meaning is not a plain set of characters. Returns nil for anything else.
struct RegexParser {
    static let maxDepth = 32
    static let maxCount = 255

    let chars: [Unicode.Scalar]
    private var index = 0
    private var depth = 0

    init(_ pattern: String) {
        chars = Array(pattern.unicodeScalars)
    }

    mutating func parse() -> [RegexNode]? {
        guard let branches = alternation(), index == chars.count else { return nil }
        return branches.count == 1 ? branches[0] : [.group(branches)]
    }

    /// Branches up to a closing parenthesis or the end.
    private mutating func alternation() -> [[RegexNode]]? {
        var branches: [[RegexNode]] = [[]]
        while index < chars.count, chars[index] != ")" {
            if chars[index] == "|" {
                branches.append([])
                index += 1
                continue
            }
            guard let atoms = atom() else { return nil }
            guard let node = atoms.first else {
                // Inline flags: nothing to repeat.
                if index < chars.count, "*+?{".unicodeScalars.contains(chars[index]) {
                    return nil
                }
                continue
            }
            guard let repeated = quantified(node) else { return nil }
            branches[branches.count - 1].append(repeated)
        }
        return branches
    }

    /// One atom; empty for inline flags such as `(?i)`.
    private mutating func atom() -> [RegexNode]? {
        let char = chars[index]
        index += 1
        switch char {
        case "\\":
            return escape().map { [$0] }
        case "[":
            return charClass().map { [.char($0)] }
        case "(":
            return group()
        case ".":
            return [.char(.all)]
        case "^":
            return [.anchor(start: true)]
        case "$":
            return [.anchor(start: false)]
        case "*", "+", "?", "{":
            return nil
        default:
            return [.char(RegexCharSet(scalar: char).caseClosed)]
        }
    }

    private mutating func group() -> [RegexNode]? {
        if index < chars.count, chars[index] == "?" {
            index += 1
            // Flags that do not change how the pattern is read: i, m, s, w (and turning them off).
            while index < chars.count, "imsw-".unicodeScalars.contains(chars[index]) {
                index += 1
            }
            guard index < chars.count else { return nil }
            if chars[index] == ")" {
                index += 1
                return []
            }
            guard chars[index] == ":" else { return nil }
            index += 1
        }
        depth += 1
        defer { depth -= 1 }
        guard depth <= Self.maxDepth, let branches = alternation(), index < chars.count, chars[index] == ")"
        else { return nil }
        index += 1
        return [.group(branches)]
    }

    /// `*`, `+`, `?`, `{n}`, `{n,}`, `{n,m}` after `node`, with an optional lazy or possessive mark.
    private mutating func quantified(_ node: RegexNode) -> RegexNode? {
        guard index < chars.count else { return node }
        let bounds: (min: Int, max: Int?)
        switch chars[index] {
        case "*": bounds = (0, nil)
        case "+": bounds = (1, nil)
        case "?": bounds = (0, 1)
        case "{":
            guard let interval = interval() else { return nil }
            bounds = interval
        default: return node
        }
        if case .anchor = node {
            return nil
        }
        index += 1
        if index < chars.count, chars[index] == "?" || chars[index] == "+" {
            index += 1
        }
        return .repetition(node, min: bounds.min, max: bounds.max)
    }

    /// Reads `{…}` and leaves `index` on its `}`.
    private mutating func interval() -> (min: Int, max: Int?)? {
        guard let close = chars[index...].firstIndex(of: "}") else { return nil }
        let body = String(String.UnicodeScalarView(chars[(index + 1) ..< close]))
        let parts = body.split(separator: ",", omittingEmptySubsequences: false)
        guard (1 ... 2).contains(parts.count), let low = Int(parts[0]), low <= Self.maxCount else { return nil }
        index = close
        if parts.count == 1 {
            return (low, low)
        }
        if parts[1].isEmpty {
            return (low, nil)
        }
        guard let high = Int(parts[1]), high >= low, high <= Self.maxCount else { return nil }
        return (low, high)
    }

    /// After a backslash outside a set.
    private mutating func escape() -> RegexNode? {
        guard index < chars.count else { return nil }
        let char = chars[index]
        index += 1
        switch char {
        case "b", "B", "z", "Z": return .anchor(start: false)
        case "A": return .anchor(start: true)
        default: return Self.escapedSet(char).map { .char($0) }
        }
    }

    /// The set an escape stands for, in or out of a bracket set; nil when it is not understood.
    private static func escapedSet(_ char: Unicode.Scalar) -> RegexCharSet? {
        switch char {
        case "d": return .digits
        case "D": return RegexCharSet.digits.inverted
        case "w": return .word
        case "W": return RegexCharSet.word.inverted
        case "s": return .space
        case "S": return RegexCharSet.space.inverted
        case "t", "n", "r", "f", "e", "a": return controlSet
        default:
            // Other letters and digits are backreferences, properties, code points or quoting.
            guard !char.properties.isAlphabetic, !("0" ... "9").contains(char) else { return nil }
            return RegexCharSet(scalar: char)
        }
    }

    private static let controlSet = RegexCharSet(range: 0x00 ... 0x1F)

    /// After `[`: the set, case-closed. Nested sets and set operations are refused.
    private mutating func charClass() -> RegexCharSet? {
        var set = RegexCharSet.empty
        var negated = false
        if index < chars.count, chars[index] == "^" {
            negated = true
            index += 1
        }
        var first = true
        while index < chars.count {
            let char = chars[index]
            if char == "]", !first {
                index += 1
                return (negated ? set.inverted : set).caseClosed
            }
            first = false
            guard char != "[", !(char == "&" && next == "&"), !(char == "-" && next == "-"),
                  let item = classItem() else { return nil }
            set = set.union(item)
        }
        return nil
    }

    private var next: Unicode.Scalar? {
        index + 1 < chars.count ? chars[index + 1] : nil
    }

    /// One character, escape or range inside a bracket set.
    private mutating func classItem() -> RegexCharSet? {
        guard let low = classChar() else { return nil }
        guard case let .single(lowScalar) = low else {
            if case let .set(set) = low {
                return set
            }
            return nil
        }
        guard index + 1 < chars.count, chars[index] == "-", chars[index + 1] != "]" else {
            return RegexCharSet(scalar: lowScalar)
        }
        index += 1
        guard case let .single(highScalar) = classChar(), highScalar.value >= lowScalar.value else { return nil }
        return RegexCharSet(range: lowScalar.value ... highScalar.value)
    }

    private enum ClassChar {
        case single(Unicode.Scalar)
        case set(RegexCharSet)
    }

    private mutating func classChar() -> ClassChar? {
        guard index < chars.count else { return nil }
        let char = chars[index]
        index += 1
        guard char == "\\" else { return .single(char) }
        guard index < chars.count else { return nil }
        let escaped = chars[index]
        index += 1
        guard let set = Self.escapedSet(escaped) else { return nil }
        let isLiteral = !escaped.properties.isAlphabetic
        return isLiteral ? .single(escaped) : .set(set)
    }
}
