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

@Test func regexpCaseKept() {
    let (rules, _) = RuleSet.parse(#"regexp:^API\d+$"#)
    #expect(rules.match("api1") == nil)
    #expect(rules.match("API1") == nil)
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
        "(a+)+", "(\\w*)*", "(a|aa)+", "(a|b){2,}", "((ab)*)+", "(x+){3}", "(.*a){20}",
        // Adjacent overlapping repetitions: no nesting, but each one multiplies the work.
        "^" + String(repeating: "a*", count: 12) + "b$", "a+b*c", "\\(a+\\)+", "^a*a*a*b",
        // Not analysed: backreferences, lookaround, nested sets.
        "(a)\\1", "^(?=a)a", "[[a]]",
    ])
    func unprovablePatternsRejected(pattern: String) {
        #expect(!RegexSafety.isSafe(pattern))
        let parsed = RuleSet.parse("regexp:\(pattern)")
        #expect(parsed.issues == [RuleIssue(line: 1, kind: .unsafeRegex)])
        #expect(parsed.rules.isEmpty)
    }

    @Test(arguments: [
        "^(www\\.)?example\\.com$", "\\.ru$", "^[a-z]+\\.test$", "(ab)?c", "^a+b*c", "[(+)]+",
        "^(api|cdn)\\.x\\.com$", "^(.+\\.)?google\\.com$", "^ad[0-9]{1,3}\\.", "(^|\\.)tracker\\.net$",
    ])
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
        let host = String(repeating: "a", count: 252) + "c"
        let clock = ContinuousClock()
        for pattern in ["^a*a*b$", "^(a+)?b$", "a*b", "^.*.*x$", "^(a|aa)?a*c$"] {
            #expect(RegexSafety.isSafe(pattern), "\(pattern)")
            let rules = RuleSet.parse("regexp:\(pattern)").rules
            let start = clock.now
            _ = rules.match(host)
            #expect(clock.now - start < .milliseconds(100), "\(pattern)")
        }
    }

    @Test func overLongSubjectsAreNotMatched() {
        let rules = RuleSet.parse("regexp:^a+$").rules
        #expect(rules.match(String(repeating: "a", count: 253)) != nil)
        #expect(rules.match(String(repeating: "a", count: 254)) == nil)
    }
}
