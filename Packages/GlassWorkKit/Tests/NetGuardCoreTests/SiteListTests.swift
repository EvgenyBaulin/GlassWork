import Foundation
@testable import NetGuardCore
import Testing

/// Real files from the upstream list repository, saved once under Fixtures/geosite.
private func fixture(_ name: String) throws -> String {
    let url = try #require(Bundle.module.url(forResource: "Fixtures/geosite/\(name)", withExtension: nil))
    return try String(contentsOf: url, encoding: .utf8)
}

private func files(_ names: [String]) throws -> [String: SiteListFile] {
    try Dictionary(uniqueKeysWithValues: names.map { try ($0, SiteListFile.parse(fixture($0))) })
}

private func reference(_ text: String) throws -> SiteListReference {
    try #require(SiteListReference.parse(text))
}

struct SiteListNameTests {
    @Test(arguments: ["google", "category-ads-all", "geolocation-!cn", "a.b_c", "x1"])
    func validNames(_ name: String) {
        #expect(SiteListName.isValid(name))
        #expect(SiteListName.url(for: name) != nil)
    }

    @Test(arguments: [
        "",
        "../x",
        "a/b",
        "Google",
        "a b",
        ".hidden",
        "a?b",
        "a#b",
        "a@b",
        "é",
        String(repeating: "a", count: 65)
    ])
    func invalidNames(_ name: String) {
        #expect(!SiteListName.isValid(name))
        #expect(SiteListName.url(for: name) == nil)
    }

    @Test func urlPointsAtTheDataDirectory() {
        #expect(SiteListName.url(for: "google")?.absoluteString
            == "https://raw.githubusercontent.com/v2fly/domain-list-community/master/data/google")
        #expect(SiteListName.url(for: "geolocation-!cn")?.lastPathComponent == "geolocation-!cn")
    }

    @Test func referenceParsesAttributesAndKeepsACanonicalKey() throws {
        #expect(try reference("Google@CN").key == "geosite:google@cn")
        #expect(try reference("google@ads@-cn").filters == [
            .init(attribute: "ads", negated: false), .init(attribute: "cn", negated: true),
        ])
        #expect(SiteListReference.parse("google@") == nil)
        #expect(SiteListReference.parse("google@a b") == nil)
        #expect(SiteListReference.parse("../x") == nil)
    }
}

struct SiteListParserTests {
    @Test func parsesEveryLineKindAndAttributes() {
        let text = """
        # comment
        include:another
        include:big @ads @-cn
        domain:Example.com @a @b
        full:www.example.com
        keyword:track
        regexp:^odd[1-7]\\.example\\.org$
        bare.example.net # trailing comment
        analytics.example.com @ads &other

        unknown:thing
        """
        let file = SiteListFile.parse(text)
        #expect(file.includes.map(\.reference.key) == ["geosite:another", "geosite:big@ads@-cn"])
        #expect(file.entries.map(\.rule) == [
            "domain:example.com", "full:www.example.com", "keyword:track",
            #"regexp:^odd[1-7]\.example\.org$"#, "domain:bare.example.net", "domain:analytics.example.com",
        ])
        #expect(file.entries[0].attributes == ["a", "b"])
        #expect(file.entries[5].attributes == ["ads"])
        #expect(file.entries[4].attributes.isEmpty)
    }

    @Test func realTelegramFile() throws {
        let file = try SiteListFile.parse(fixture("telegram"))
        #expect(file.includes.isEmpty)
        #expect(file.entries.count == 21)
        #expect(file.entries.allSatisfy { $0.kind == .domain })
        #expect(file.entries.contains(SiteListEntry(kind: .domain, value: "t.me")))
    }

    @Test func realGoogleFileHasIncludesFullsAndAttributes() throws {
        let file = try SiteListFile.parse(fixture("google"))
        #expect(file.includes.count == 18)
        #expect(file.includes.first?.reference.name == "android")
        #expect(file.entries.count > 400)
        let analytics = file.entries.first { $0.value == "analytics.google.com" }
        #expect(analytics?.kind == .full)
        #expect(analytics?.attributes == ["ads"])
        // A commented-out rule is not a rule.
        #expect(!file.entries.contains { $0.value == "fundingchoicesmessages.google.com" })
    }

    @Test func realAppleFileKeepsCnAttributeAndSkipsCommentedRegexps() throws {
        let file = try SiteListFile.parse(fixture("apple"))
        #expect(file.includes.count > 5)
        #expect(file.entries.contains { $0.attributes.contains("cn") })
        #expect(!file.entries.contains { $0.kind == .regexp })
    }

    @Test func realCategoryAdsAllMixesIncludesAndTaggedEntries() throws {
        let file = try SiteListFile.parse(fixture("category-ads-all"))
        #expect(file.includes.first?.reference.name == "category-ads")
        #expect(file.includes.count == 12)
        #expect(file.entries.count == 21)
        #expect(file.entries.allSatisfy { $0.attributes == ["ads"] })
    }
}

struct SiteListExpanderTests {
    @Test func includesAreFollowedAndMissingListsAreReported() throws {
        let known = try files(["category-ads-all", "category-ads", "addthis"])
        let result = try SiteListExpander.expand(reference("category-ads-all"), files: known)
        #expect(result.rules.contains("domain:addthis.com"))
        #expect(result.rules.contains("domain:adcolony.com"))
        #expect(result.missing.contains("adjust"))
        #expect(!result.missing.contains("addthis"))
        #expect(Set(result.rules).count == result.rules.count)
        #expect(!result.truncated)
    }

    @Test func attributeFilterKeepsOnlyMatchingEntries() throws {
        let known = try files(["google"])
        let ads = try SiteListExpander.expand(reference("google@ads"), files: known).rules
        #expect(ads.contains("full:analytics.google.com"))
        #expect(!ads.contains("domain:google.com"))
        let china = try SiteListExpander.expand(reference("google@cn"), files: known).rules
        #expect(china.contains("full:recaptcha.net"))
        #expect(!china.contains("full:analytics.google.com"))
        let notAds = try SiteListExpander.expand(reference("google@-ads"), files: known).rules
        #expect(notAds.contains("domain:google.com"))
        #expect(!notAds.contains("full:analytics.google.com"))
    }

    @Test func includeWithFiltersIsSelective() {
        let known = [
            "top": SiteListFile.parse("include:sub @ads @-cn"),
            "sub": SiteListFile.parse("a.com @ads\nb.com @ads @cn\nc.com\nd.com @cn"),
        ]
        let result = SiteListExpander.expand(SiteListReference(name: "top"), files: known)
        #expect(result.rules == ["domain:a.com"])
    }

    @Test func plainIncludeKeepsAttributesOfIncludedEntries() {
        let known = [
            "top": SiteListFile.parse("include:sub"),
            "sub": SiteListFile.parse("a.com @ads\nb.com"),
        ]
        let ads = SiteListReference(name: "top", filters: [.init(attribute: "ads", negated: false)])
        #expect(SiteListExpander.expand(ads, files: known).rules == ["domain:a.com"])
        #expect(SiteListExpander.expand(SiteListReference(name: "top"), files: known).rules.count == 2)
    }

    @Test func cyclesTerminate() {
        let known = [
            "a": SiteListFile.parse("a.com\ninclude:b"),
            "b": SiteListFile.parse("b.com\ninclude:c"),
            "c": SiteListFile.parse("c.com\ninclude:a\ninclude:c"),
        ]
        let result = SiteListExpander.expand(SiteListReference(name: "a"), files: known)
        #expect(Set(result.rules) == ["domain:a.com", "domain:b.com", "domain:c.com"])
        #expect(SiteListExpander.closure(of: [SiteListReference(name: "a")], files: known) == ["a", "b", "c"])
    }

    @Test func depthCapCutsLongChains() {
        var known: [String: SiteListFile] = [:]
        for index in 0 ..< 40 {
            known["l\(index)"] = SiteListFile.parse("h\(index).com\ninclude:l\(index + 1)")
        }
        var limits = SiteListExpander.Limits()
        limits.maxDepth = 5
        let result = SiteListExpander.expand(SiteListReference(name: "l0"), files: known, limits: limits)
        #expect(result.truncated)
        #expect(result.rules.count == 6)
    }

    @Test func sizeCapCutsHugeLists() {
        let text = (0 ..< 1000).map { "h\($0).com" }.joined(separator: "\n")
        var limits = SiteListExpander.Limits()
        limits.maxEntries = 100
        let result = SiteListExpander.expand(
            SiteListReference(name: "big"), files: ["big": SiteListFile.parse(text)], limits: limits
        )
        #expect(result.truncated)
        #expect(result.rules.count == 100)
    }

    @Test func diamondIncludesAreNotExpandedExponentially() {
        var known: [String: SiteListFile] = [:]
        for level in 0 ..< 30 {
            known["d\(level)"] = SiteListFile.parse("x\(level).com\ninclude:d\(level + 1)\ninclude:e\(level + 1)")
            known["e\(level)"] = SiteListFile.parse("y\(level).com\ninclude:d\(level + 1)\ninclude:e\(level + 1)")
        }
        var limits = SiteListExpander.Limits()
        limits.maxDepth = 40
        let result = SiteListExpander.expand(SiteListReference(name: "d0"), files: known, limits: limits)
        #expect(result.rules.count == 59)
    }
}

struct QuickAddTests {
    private func outcome(
        _ input: String,
        known: Set<String> = ["google", "telegram"],
        existing: String = ""
    ) -> QuickAdd.Outcome {
        QuickAdd.resolve(input, knownLists: known, existingRules: existing)
    }

    @Test func pastedAddressBecomesADomainRule() {
        #expect(outcome("https://www.example.com/path?q=1") == .add("domain:example.com"))
        #expect(outcome("http://user:pw@Sub.Example.com:8443/x") == .add("domain:sub.example.com"))
        #expect(outcome("example.com") == .add("domain:example.com"))
        #expect(outcome("  EXAMPLE.com.  ") == .add("domain:example.com"))
    }

    @Test func bareKnownWordIsOfferedAsAList() {
        #expect(outcome("google") == .add("geosite:google"))
        #expect(outcome("Telegram") == .add("geosite:telegram"))
        #expect(outcome("unknownword") == .invalid)
    }

    @Test func readyRulesPassThrough() {
        #expect(outcome("geosite:Google@CN") == .add("geosite:google@cn"))
        #expect(outcome("full:a.example.com") == .add("full:a.example.com"))
        #expect(outcome("keyword:track") == .add("keyword:track"))
        #expect(outcome("regexp:(") == .invalid)
        #expect(outcome("geosite:../x") == .invalid)
    }

    @Test func duplicatesAreNotAddedTwice() {
        #expect(outcome("example.com", existing: "domain:a.com\n  Domain:Example.com ") ==
            .duplicate("domain:example.com"))
        #expect(outcome("google", existing: "geosite:google") == .duplicate("geosite:google"))
    }

    @Test(arguments: ["", "   ", "not a host", "a..b", "http://", "-", "exa mple.com", "localhost"])
    func invalidInput(_ input: String) {
        #expect(outcome(input) == .invalid)
    }

    @Test func togglingAddsAndRemovesTheListLine() {
        #expect(QuickAdd.toggling(list: "google", in: "domain:a.com") == "domain:a.com\ngeosite:google")
        #expect(QuickAdd
            .toggling(list: "google", in: "domain:a.com\n geosite:Google \nfull:b.com") == "domain:a.com\nfull:b.com")
        #expect(QuickAdd.toggling(list: "google", in: "geosite:google@cn") == "geosite:google@cn\ngeosite:google")
    }
}

struct ListRulesInSnapshotTests {
    @Test func referencesAreCollectedOnceInOrder() {
        let text = [
            "domain:a.com", "geosite:Google", "\"geosite:telegram\",", "geosite:google",
            "geosite:bad name", "geosite:google@cn",
        ].joined(separator: "\n")
        #expect(RuleSet.listReferences(in: text).map(\.key) == [
            "geosite:google",
            "geosite:telegram",
            "geosite:google@cn",
        ])
    }

    @Test func expandedLinesMatchHostsThroughTheNormalRuleSet() throws {
        let known = try files(["telegram"])
        let rules = try SiteListExpander.expand(reference("telegram"), files: known).rules
        let set = RuleSet.parse(rules.joined(separator: "\n")).rules
        #expect(set.match("web.telegram.org") == "domain:telegram.org")
        #expect(set.match("t.me") == "domain:t.me")
        #expect(set.match("example.com") == nil)
    }

    @Test func matchingStaysFastWithTensOfThousandsOfRules() {
        let lines = (0 ..< 60000).map { "domain:site\($0).example\($0 % 97).com" }
        let parseStart = ContinuousClock.now
        let set = RuleSet.parse(lines.joined(separator: "\n")).rules
        let parseTime = ContinuousClock.now - parseStart
        #expect(set.count == 60000)

        let start = ContinuousClock.now
        var hits = 0
        for index in 0 ..< 20000 {
            if set.match("cdn.site\(index * 3).example\((index * 3) % 97).com") != nil { hits += 1 }
            if set.match("nothing\(index).other.org") != nil { hits += 1 }
        }
        let elapsed = ContinuousClock.now - start
        #expect(hits == 20000)
        // 40,000 lookups; a linear scan of 60,000 rules would take minutes.
        #expect(elapsed < .seconds(2))
        #expect(parseTime < .seconds(5))
    }
}
