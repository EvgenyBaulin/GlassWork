import Foundation
@testable import NetGuardCore
import Testing

struct MatchCase: Sendable, CustomTestStringConvertible {
    let rule: String
    let host: String
    let expected: Bool
    var testDescription: String {
        "\(rule) vs \(host)"
    }
}

private let table: [MatchCase] = [
    .init(rule: "domain:google.com", host: "google.com", expected: true),
    .init(rule: "domain:google.com", host: "a.b.google.com", expected: true),
    .init(rule: "domain:google.com", host: "notgoogle.com", expected: false),
    .init(rule: "full:cp.cloudflare.com", host: "cp.cloudflare.com", expected: true),
    .init(rule: "full:cp.cloudflare.com", host: "x.cp.cloudflare.com", expected: false),
    .init(rule: "keyword:cloudflare", host: "cp.cloudflare.com", expected: true),
    .init(rule: #"regexp:^api\d+\.example\.com$"#, host: "api12.example.com", expected: true),
    .init(rule: "example", host: "my.example.org", expected: true),
    .init(rule: "domain:Example.COM.", host: "example.com", expected: true),
    .init(rule: "\"domain:a.com\",", host: "b.a.com", expected: true),
    .init(rule: "geosite:google", host: "google.com", expected: false),
]

@Test(arguments: table)
func matcherTable(_ matchCase: MatchCase) {
    let (rules, _) = RuleSet.parse(matchCase.rule)
    #expect((rules.match(matchCase.host) != nil) == matchCase.expected)
}

@Test func geoipAndExtProduceWarnings() {
    let (rules, issues) = RuleSet.parse("geoip:ru\next:file.dat:x")
    #expect(rules.isEmpty)
    #expect(issues == [
        RuleIssue(line: 1, kind: .unsupported("geoip")),
        RuleIssue(line: 2, kind: .unsupported("ext")),
    ])
}

@Test func geositeLineIsSupportedWhenTheNameIsValid() {
    let (rules, issues) = RuleSet.parse("geosite:google\ngeosite:google@cn\nGeoSite:category-ads-all")
    #expect(rules.isEmpty) // expanded by the app, never by the rule set
    #expect(issues.isEmpty)
}

@Test func geositeWithABadNameIsReported() {
    let (_, issues) = RuleSet.parse("geosite:../etc/passwd\ngeosite:\ngeosite:Google Maps")
    #expect(issues == [
        RuleIssue(line: 1, kind: .invalidListName("../etc/passwd")),
        RuleIssue(line: 2, kind: .invalidListName("")),
        RuleIssue(line: 3, kind: .invalidListName("Google Maps")),
    ])
}

@Test func matchReturnsNormalizedRule() {
    let (rules, _) = RuleSet.parse("domain:Example.COM.")
    #expect(rules.match("a.example.com") == "domain:example.com")
}

@Test func issuesHaveLineNumbers() {
    let (rules, issues) = RuleSet.parse("domain:a.com\nfoo:bar\nregexp:(\ngeoip:ru\ndomain:")
    #expect(issues == [
        RuleIssue(line: 2, kind: .unknownPrefix("foo")),
        RuleIssue(line: 3, kind: .invalidRegex),
        RuleIssue(line: 4, kind: .unsupported("geoip")),
        RuleIssue(line: 5, kind: .emptyValue),
    ])
    #expect(rules.count == 1)
}

@Test func commentsAndBlanksIgnored() {
    let (rules, issues) = RuleSet.parse("# x\n// y\n\n  \nfull:a.com")
    #expect(rules.count == 1)
    #expect(issues.isEmpty)
}

@Test func messyWhitespace() {
    let (rules, issues) = RuleSet.parse("\u{FEFF}  domain:a.com \r\n\tfull:b.com\u{00A0}\r\n")
    #expect(rules.match("x.a.com") == "domain:a.com")
    #expect(rules.match("b.com") == "full:b.com")
    #expect(issues.isEmpty)
}

@Test func idnHost() {
    let (rules, issues) = RuleSet.parse("domain:пример.рф")
    #expect(issues.isEmpty)
    #expect(rules.match("xn--e1afmkfd.xn--p1ai") != nil)
    #expect(rules.match("www.ПРИМЕР.рф.") != nil)
}

/// Host names are lower-cased before matching, and so are the letters of a pattern.
@Test func regexpCapitalsMatchLowerCasedHosts() {
    let (rules, _) = RuleSet.parse(#"regexp:^API\d+$"#)
    #expect(rules.match("api1") != nil)
    #expect(rules.match("API1") != nil)
}

@Test func hostNormalizer() {
    #expect(HostNormalizer.normalize("Example.COM.") == "example.com")
    #expect(HostNormalizer.normalize("") == nil)
    #expect(HostNormalizer.normalize(".") == nil)
    #expect(HostNormalizer.normalize("пример.рф") == "xn--e1afmkfd.xn--p1ai")
    #expect(HostNormalizer.normalize("bücher.de") == "xn--bcher-kva.de")
}

@Test func xrayImport() {
    #expect(XrayImport.lines(from: "[\"domain:a.com\", \"full:b.com\"]") == "domain:a.com\nfull:b.com")
    #expect(XrayImport.lines(from: #"{"domain": ["keyword:x"]}"#) == "keyword:x")
}

@Test func xrayImportIgnoresNonDomainKeys() {
    let json = #"{"type":"field","domain":["a.com"],"outboundTag":"proxy"}"#
    #expect(XrayImport.lines(from: json) == "a.com")
    let routing = #"{"routing":{"rules":[{"type":"field","domain":["a.com"],"outboundTag":"p"}]}}"#
    #expect(XrayImport.lines(from: routing) == "a.com")
}

@Test func xrayImportTrailingCommaFragment() {
    #expect(XrayImport.lines(from: #""domain": ["a.com", "full:b.com"],"#) == "a.com\nfull:b.com")
}

@Test func xrayImportMultilineTrailingComma() {
    let text = "\"domain\": [\n  \"domain:a.com\",\n  \"full:b.com\",\n],\n"
    #expect(XrayImport.lines(from: text) == "domain:a.com\nfull:b.com")
    let trailingCommaLines = "\"domain:x.com\",\n\"full:y.com\","
    #expect(XrayImport.lines(from: trailingCommaLines) == "domain:x.com\nfull:y.com")
}

@Test func xrayImportKeepsCommasInsideStrings() {
    #expect(XrayImport.lines(from: #"["regexp:^a.{2,}$", "regexp:[a-z,]x"]"#) == "regexp:^a.{2,}$\nregexp:[a-z,]x")
    #expect(XrayImport.lines(from: #""domain": ["regexp:^a.{2,}$",],"#) == "regexp:^a.{2,}$")
}

struct RegexSafetyTests {
    @Test(arguments: [
        "(a+)+", "(\\w*)*", "(a|aa)+", "(a|a)*", "((ab)*)+", "(x+){3}", "(.*a){20}",
        // Adjacent overlapping repetitions: no nesting, but each one multiplies the work.
        "^" + String(repeating: "a*", count: 12) + "b$", "a*a*a*b", "^a*a*a*a*b",
        // Cubic: each split of the first two is scanned again by the third.
        "^a*a*a*b", "^[a.]*[a.]*[a.]*b$",
        // Chains of alternatives that cannot be told apart double the work with each group.
        String(repeating: "(a|a)", count: 10) + "b", String(repeating: "(a|a)", count: 20) + "b",
        "^" + String(repeating: "(a|ab)", count: 20) + "c",
        // Not analysed: backreferences, lookaround, nested sets, free-spacing mode, code points.
        "(a)\\1", "^(?=a)a", "[[a]]", "(?x)a", "\\x41+", "\\p{L}+",
    ])
    func unprovablePatternsRejected(pattern: String) {
        #expect(!RegexSafety.isSafe(pattern))
        let parsed = RuleSet.parse("regexp:\(pattern)")
        #expect(parsed.issues == [RuleIssue(line: 1, kind: .unsafeRegex)])
        #expect(parsed.rules.isEmpty)
    }

    static let ordinaryPatterns = [
        "^(www\\.)?example\\.com$", "\\.ru$", "^[a-z]+\\.test$", "(ab)?c", "^a+b*c", "[\\(\\+\\)]+",
        "^(api|cdn)\\.x\\.com$", "^(.+\\.)?google\\.com$", "^ad[0-9]{1,3}\\.", "(^|\\.)tracker\\.net$",
        "^[a-z0-9.-]+$", "^[^.]+\\.example$", "\\bads\\b", "^(?:cdn|img)[0-9]*\\.",
        // The next character decides where each repetition ends.
        "a+b*c", "\\(a+\\)+", "(a|b){2,}",
    ]

    @Test(arguments: ordinaryPatterns)
    func ordinaryPatternsAccepted(pattern: String) {
        #expect(RegexSafety.isSafe(pattern))
        #expect(RuleSet.parse("regexp:\(pattern)").issues.isEmpty)
    }

    @Test func longPatternRejected() {
        #expect(!RegexSafety.isSafe(String(repeating: "a", count: 257)))
        #expect(RegexSafety.isSafe(String(repeating: "a", count: 256)))
    }

    /// The worst accepted shapes stay fast on the longest host name.
    @Test func acceptedPatternsAreBoundedOnAdversarialHosts() {
        let hosts = [
            String(repeating: "a", count: 252) + "c", String(repeating: "1.", count: 126) + "x",
            String(repeating: "a.", count: 126) + "x", String(repeating: "ad.", count: 84) + "x",
        ]
        let clock = ContinuousClock()
        let shapes = [
            "^a*a*b$", "^(a+)?b$", "a*b", "^.*.*x$", "^(a|aa)?a*c$", String(repeating: "(a|a)", count: 4) + "b",
        ]
        for pattern in shapes + Self.userPatterns + Self.ordinaryPatterns {
            #expect(RegexSafety.isSafe(pattern), "\(pattern)")
            let rules = RuleSet.parse("regexp:\(pattern)").rules
            for host in hosts {
                let start = clock.now
                _ = rules.match(host)
                #expect(clock.now - start < .milliseconds(100), "\(pattern) on \(host.prefix(4))")
            }
        }
    }

    /// Shapes people write for host names; each is bounded by the character after its repetitions.
    static let userPatterns = [
        "^([a-z0-9-]+\\.)*example\\.com$", "\\d+\\.\\d+\\.example", "(^|\\.)ads?[0-9]*\\.",
        "^(.+\\.)?(foo|bar)\\d*\\.com$", "[0-9]+\\.[0-9]+\\.[0-9]+\\.[0-9]+", "example",
    ]

    /// Syntax whose meaning in ICU the analysis does not model exactly is refused, whether it compiles
    /// or not. A bracket starting with `:` is a POSIX class in ICU: `^(?:[:alpha:]+b)*$` is exponential.
    @Test(arguments: [
        "^(?:[:alpha:]+b)*$", "[:alpha:]", "[:word:]", "[:^lower:]", "[:L:]", "[: alpha :]", "[^:alpha:]",
        "[[:alpha:]]", "[a-z&&[^b]]", "[a-z--[b]]", "[a[b]]", "[a&&b]",
        "\\N{LATIN SMALL LETTER A}", "\\X", "\\R", "\\h", "\\v", "\\G", "\\Aa", "a\\Z", "a\\z", "\\c?",
        "\\0101", "\\u0061", "\\U00000061", "\\e", "\\t", "\\Qa\\E", "\\k<n>",
        "(?s)a", "(?m)a", "(?x)a", "(?w)a", "(?-i)a", "(?i-i)a", "a(?i)b", "(?i:a)", "(?>a+)b", "(?<n>a)", "(?#c)a",
        "(?=a)", "(?!a)", "(?<=a)b", "(?<!a)b",
        "a*+", "a++", "a?+", "a*?", "a+?", "a??", "a{2,3}?", "a{2}+", "a{,3}", "a{ 2}",
        "a]", "a}", "a b", "a#b", "a/b",
    ])
    func unmodelledSyntaxIsRefused(pattern: String) {
        #expect(!RegexSafety.isSafe(pattern), "\(pattern)")
        let parsed = RuleSet.parse("regexp:\(pattern)")
        #expect(parsed.rules.isEmpty, "\(pattern)")
        #expect(parsed.issues.count == 1, "\(pattern)")
    }

    /// The case flag is refused, but host names are matched in lower case, so it is not needed.
    @Test func lowerCasePatternMatchesWithoutTheFlag() {
        #expect(RuleSet.parse("regexp:example").rules.match("WWW.EXAMPLE.ORG") != nil)
    }

    @Test(arguments: userPatterns)
    func commonHostPatternsAccepted(pattern: String) {
        #expect(RuleSet.parse("regexp:\(pattern)").issues.isEmpty)
    }

    @Test func userPatternsStillMatch() {
        let rules = RuleSet.parse(Self.userPatterns.map { "regexp:\($0)" }.joined(separator: "\n")).rules
        for host in ["a.b-c.example.com", "10.20.example.org", "x.ads1.y", "www.foo7.com", "1.2.3.4", "EXAMPLE.net"] {
            #expect(rules.match(host) != nil, "\(host)")
        }
        #expect(rules.match("example.org") != nil)
        #expect(rules.match("bad.test") == nil)
    }

    /// Chains of alternatives that take seconds per match on a long host are refused.
    @Test func alternationChainsAreRejected() {
        for count in [10, 16, 22, 50] {
            #expect(!RegexSafety.isSafe(String(repeating: "(a|a)", count: count) + "b"), "\(count)")
        }
    }

    /// Unicode case folding is not modelled: the Kelvin sign matches `k` without the analysis knowing.
    @Test func nonASCIIPatternsAreRejected() {
        for pattern in ["(?i)^(k*\u{212A})*b$", "café", "^\\é$"] {
            #expect(!RegexSafety.isSafe(pattern), "\(pattern)")
            #expect(RuleSet.parse("regexp:\(pattern)").issues == [RuleIssue(line: 1, kind: .nonASCIIRegex)])
        }
    }

    @Test func overLongSubjectsAreNotMatched() {
        let rules = RuleSet.parse("regexp:^a+$").rules
        #expect(rules.match(String(repeating: "a", count: 253)) != nil)
        #expect(rules.match(String(repeating: "a", count: 254)) == nil)
    }
}

/// Host names are matched in lower case: letters in a pattern are lower-cased so the rule works as
/// written, without changing what escapes mean.
struct RegexCaseTests {
    private func matches(_ pattern: String, _ host: String) -> Bool {
        RuleSet.parse("regexp:\(pattern)").rules.match(host) != nil
    }

    @Test func capitalLettersMatch() {
        #expect(RuleSet.parse("regexp:^Ads\\.").issues.isEmpty)
        #expect(matches("^Ads\\.", "ads.example.com"))
        #expect(matches("^[A-Z]+\\.test$", "abc.test"))
        #expect(!matches("^[A-Z]+\\.test$", "a1.test"))
    }

    @Test func leadingCaseFlagIsAccepted() {
        #expect(RuleSet.parse("regexp:(?i)example").issues.isEmpty)
        #expect(matches("(?i)example", "www.example.org"))
        #expect(matches("(?i)^EXAMPLE\\.", "example.org"))
    }

    @Test func classEscapesKeepTheirMeaning() {
        #expect(matches("^\\D+$", "abc"))
        #expect(!matches("^\\D+$", "a1c"))
        #expect(matches("^a\\Wb$", "a.b"))
        #expect(matches("^a\\Sb$", "acb"))
        #expect(matches("a\\Bb", "xab"))
        #expect(!matches("a\\Bb", "a.b"))
        #expect(matches("^[\\D]$", "q"))
    }

    /// A range covering capitals keeps the other characters it covers.
    @Test func mixedRangesKeepTheirOtherCharacters() {
        #expect(RegexCase.lowercased("[A-z]") == "[\\[-za-z]")
        #expect(matches("^[A-z]+$", "a_b"))
        #expect(RegexCase.lowercased("[0-Z]") == "[0-\\@a-z]")
        #expect(RegexCase.lowercased("[^A-Z\\d]") == "[^a-z\\d]")
    }

    /// Sets whose meaning would change are left alone, for the checks to refuse.
    @Test func setsWithOtherMeaningsAreLeftAlone() {
        for pattern in ["[:Alpha:]", "[A[B]]", "[A&&B]", "[A--B]", "[Z-A]", "[A-C-E]"] {
            #expect(RegexCase.lowercased(pattern) == pattern, "\(pattern)")
            #expect(!RuleSet.parse("regexp:\(pattern)").issues.isEmpty, "\(pattern)")
        }
    }

    /// A leading `-` in a set is literal in ICU, as in host-name lists (`[-a-z0-9]`).
    @Test func leadingDashInASetIsLiteral() {
        #expect(RuleSet.parse("regexp:^[-a-z0-9]+\\.test$").issues.isEmpty)
        #expect(matches("^[-a-z0-9]+\\.test$", "a-1.test"))
        #expect(matches("^[^-a]$", "b"))
        #expect(!matches("^[^-a]$", "-"))
        #expect(!RuleSet.parse("regexp:[--a]").issues.isEmpty)
        // The analysis reads the dash as written too (not only after the case rewrite escapes it).
        #expect(RegexSafety.isSafe("^[-a-z0-9]+$"))
        #expect(RegexSafety.isSafe("^[^-.]+$"))
        #expect(!RegexSafety.isSafe("[--a]"))
    }
}

/// A pattern that can match an empty piece of a host matches every host: refused.
struct RegexEmptyMatchTests {
    @Test(arguments: ["a|", "|", "(foo|)", "a*", "^", "$", "^a*", "a*$", "\\b", "(?:)", "x?", "(a|b)*", "^|a$"])
    func patternsMatchingEverySiteAreRefused(pattern: String) {
        #expect(RegexEmptyMatch.matchesEveryHost(pattern) == true, "\(pattern)")
        #expect(RuleSet.parse("regexp:\(pattern)").issues.map(\.kind) == [.regexMatchesEverything], "\(pattern)")
    }

    /// An empty match that needs both `^` and `$` only matches an empty name; a pattern that must
    /// consume a character does not match every host.
    @Test(arguments: ["^$", "^(a|)$", "^a?$", "^a*$", "a", "^(foo|)bar", "(a|b)+", "\\bads\\b"])
    func patternsThatNeedACharacterOrAnEmptyNameAreKept(pattern: String) {
        #expect(RegexEmptyMatch.matchesEveryHost(pattern) == false, "\(pattern)")
        #expect(RuleSet.parse("regexp:\(pattern)").issues.isEmpty, "\(pattern)")
    }

    @Test func refusedPatternsReallyMatchAnyHost() throws {
        for pattern in ["a|", "a*", "\\b", "^", "$"] {
            let regex = try NSRegularExpression(pattern: pattern)
            for host in ["example.com", "x", "1.2.3.4"] {
                #expect(regex.firstMatch(in: host, range: NSRange(host.startIndex..., in: host)) != nil)
            }
        }
    }
}

/// All regular expressions of a rule set share one step budget per host name.
struct RegexBudgetTests {
    /// About half a million counted steps each (unanchored, eight chains of alternatives).
    private static func heavy(_ tag: Int) -> String {
        String(repeating: "(a|a)", count: 8) + "b\\.v\(tag)"
    }

    private static var fit: Int {
        get throws {
            let steps = try #require(RegexSafety.steps(of: heavy(0)))
            return Int(RegexSafety.maxTotalSteps / steps)
        }
    }

    @Test func rulesBeyondTheBudgetAreRefusedInOrder() throws {
        let fit = try Self.fit
        #expect(fit >= 2)
        let text = (0 ... fit).map { "regexp:" + Self.heavy($0 % 10) }.joined(separator: "\n") + "\nregexp:^cheap$"
        let parsed = RuleSet.parse(text)
        #expect(parsed.issues == [RuleIssue(line: fit + 1, kind: .regexBudgetExceeded)])
        #expect(parsed.rules.count == fit + 1)
    }

    /// The worst rule set the budget allows stays well under 100 ms on hostile host names.
    @Test func fullBudgetStaysFast() throws {
        let fit = try Self.fit
        let parsed = RuleSet.parse((0 ..< fit).map { "regexp:" + Self.heavy($0 % 10) }.joined(separator: "\n"))
        #expect(parsed.issues.isEmpty)
        let clock = ContinuousClock()
        for host in [String(repeating: "a", count: 252) + "c", String(repeating: "a.", count: 126) + "x"] {
            let start = clock.now
            _ = parsed.rules.match(host)
            #expect(clock.now - start < .milliseconds(100))
        }
    }
}
