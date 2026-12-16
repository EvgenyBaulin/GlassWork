import Foundation

public struct RuleIssue: Equatable, Sendable {
    public let line: Int
    public let kind: Kind

    public enum Kind: Equatable, Sendable {
        case unknownPrefix(String)
        case emptyValue
        case invalidRegex
        /// Too long, or matching could take too long (catastrophic backtracking).
        case unsafeRegex
        /// Characters outside ASCII: their case folding is not analysed, so the pattern cannot be proven safe.
        case nonASCIIRegex
        /// Can match an empty piece of any host name, so it matches every site.
        case regexMatchesEverything
        /// Together with the regular expressions before it, matching would take too long per connection.
        case regexBudgetExceeded
        case unsupported(String)
        /// A `geosite:` line whose list name or attribute is not valid.
        case invalidListName(String)
    }

    public init(line: Int, kind: Kind) {
        self.line = line
        self.kind = kind
    }
}

/// Immutable compiled rule list (Xray-style). Safe to share across threads.
public struct RuleSet: Sendable {
    /// NSRegularExpression is not Sendable; it is never mutated after compilation
    /// and `firstMatch` is thread-safe, so sharing it read-only is sound.
    private struct CompiledRegex: @unchecked Sendable {
        let rule: String
        let regex: NSRegularExpression
    }

    private var full: [String: String] = [:]
    private var domain: [String: String] = [:]
    private var keywords: [(value: String, rule: String)] = []
    private var regexes: [CompiledRegex] = []

    public var isEmpty: Bool {
        full.isEmpty && domain.isEmpty && keywords.isEmpty && regexes.isEmpty
    }

    public var count: Int {
        full.count + domain.count + keywords.count + regexes.count
    }

    private static let junk = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}\u{00A0}"))

    public static func parse(_ text: String) -> (rules: RuleSet, issues: [RuleIssue]) {
        var set = RuleSet()
        var issues: [RuleIssue] = []
        var regexSteps = 0.0
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        for (idx, raw) in lines.enumerated() {
            let lineNo = idx + 1
            let line = clean(raw)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("//") {
                continue
            }
            func fail(_ kind: RuleIssue.Kind) {
                issues.append(RuleIssue(line: lineNo, kind: kind))
            }

            var prefix = "keyword"
            var value = line
            if let colon = line.firstIndex(of: ":") {
                prefix = line[..<colon].lowercased()
                value = String(line[line.index(after: colon)...])
            }
            switch prefix {
            case "geosite":
                // Lists are expanded by the app into the other kinds before the filter sees them.
                if SiteListReference.parse(value) == nil {
                    fail(.invalidListName(value.trimmingCharacters(in: junk)))
                }
            case "geoip", "ext":
                fail(.unsupported(prefix))
            case "domain", "full":
                guard let host = HostNormalizer.normalize(value) else { fail(.emptyValue); continue }
                let rule = "\(prefix):\(host)"
                if prefix == "full" {
                    set.full[host] = rule
                } else {
                    set.domain[host] = rule
                }
            case "keyword":
                let keyword = value.trimmingCharacters(in: junk).lowercased()
                guard !keyword.isEmpty else { fail(.emptyValue); continue }
                set.keywords.append((keyword, "keyword:\(keyword)"))
            case "regexp":
                if let problem = set.addRegex(value.trimmingCharacters(in: junk), steps: &regexSteps) {
                    fail(problem)
                }
            default:
                fail(.unknownPrefix(prefix))
            }
        }
        return (set, issues)
    }

    /// The `geosite:` references in rule text, in order, without duplicates. Invalid ones are left out.
    public static func listReferences(in text: String) -> [SiteListReference] {
        var seen = Set<SiteListReference>()
        var references: [SiteListReference] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = clean(String(raw))
            guard let colon = line.firstIndex(of: ":"), line[..<colon].lowercased() == "geosite",
                  let reference = SiteListReference.parse(String(line[line.index(after: colon)...])),
                  seen.insert(reference).inserted
            else { continue }
            references.append(reference)
        }
        return references
    }

    /// True for a `geosite:` line, valid or not.
    public static func isListLine(_ raw: String) -> Bool {
        clean(raw).lowercased().hasPrefix("geosite:")
    }

    private static func clean(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: junk)
        if text.hasSuffix(",") {
            text.removeLast(); text = text.trimmingCharacters(in: junk)
        }
        if text.count >= 2, let quote = text.first, quote == "\"" || quote == "'", text.last == quote {
            text = String(text.dropFirst().dropLast()).trimmingCharacters(in: junk)
        }
        return text
    }

    /// Adds a `regexp:` rule while the per-host budget allows it (rules are taken in order); returns why
    /// it was refused.
    private mutating func addRegex(_ pattern: String, steps used: inout Double) -> RuleIssue.Kind? {
        switch Self.compileRegex(pattern) {
        case let .success((compiled, steps)):
            guard used + steps <= RegexSafety.maxTotalSteps else { return .regexBudgetExceeded }
            used += steps
            regexes.append(compiled)
            return nil
        case let .failure(problem):
            return problem.kind
        }
    }

    private struct RegexProblem: Error {
        let kind: RuleIssue.Kind
    }

    /// Checks in order: not empty, compiles, ASCII only, provably fast, does not match every host. The
    /// pattern is lower-cased first (see `RegexCase`); the rule keeps the text as written. Returns the
    /// compiled rule and its step bound.
    private static func compileRegex(_ pattern: String) -> Result<(CompiledRegex, Double), RegexProblem> {
        guard !pattern.isEmpty else { return .failure(RegexProblem(kind: .emptyValue)) }
        let effective = RegexCase.lowercased(pattern)
        guard let regex = try? NSRegularExpression(pattern: effective) else {
            return .failure(RegexProblem(kind: .invalidRegex))
        }
        guard RegexSafety.isASCII(pattern) else { return .failure(RegexProblem(kind: .nonASCIIRegex)) }
        guard let steps = RegexSafety.steps(of: effective), steps <= RegexSafety.maxSteps else {
            return .failure(RegexProblem(kind: .unsafeRegex))
        }
        guard RegexEmptyMatch.matchesEveryHost(effective) == false else {
            return .failure(RegexProblem(kind: .regexMatchesEverything))
        }
        return .success((CompiledRegex(rule: "regexp:\(pattern)", regex: regex), steps))
    }

    /// Returns the normalized rule that matched, or nil. Order: full, domain, keyword, regexp.
    public func match(_ host: String) -> String? {
        guard let normalizedHost = HostNormalizer.normalize(host) else { return nil }
        if let matchedRule = full[normalizedHost] {
            return matchedRule
        }
        if !domain.isEmpty {
            var candidate = Substring(normalizedHost)
            while true {
                if let matchedRule = domain[String(candidate)] {
                    return matchedRule
                }
                guard let dot = candidate.firstIndex(of: ".") else { break }
                candidate = candidate[candidate.index(after: dot)...]
            }
        }
        for keyword in keywords where normalizedHost.contains(keyword.value) {
            return keyword.rule
        }
        // Regular expressions only run on names of a valid length (see `RegexSafety`).
        guard normalizedHost.utf8.count <= RegexSafety.maxSubject else { return nil }
        let range = NSRange(normalizedHost.startIndex..., in: normalizedHost)
        for matchedRule in regexes where matchedRule.regex.firstMatch(in: normalizedHost, range: range) != nil {
            return matchedRule.rule
        }
        return nil
    }
}
