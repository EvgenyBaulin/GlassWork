import Foundation
@testable import GlassWorkCore
import Testing

struct UpdateParserTests {
    @Test func systemTitlesVersionsAndRestart() throws {
        let rows = try MacOSUpdateSource.parse(UpdateFixture.text("softwareupdate.txt"))
        #expect(rows.map(\.name) == ["Safari", "macOS Sequoia 15.7.2"])
        #expect(rows.map(\.latestVersion) == ["26.1", "15.7.2"])
        #expect(rows[0].detail == nil)
        #expect(rows[1].detail == "Restart required")
        #expect(rows[1].action == .command(
            argv: ["/usr/sbin/softwareupdate", "--install", "macOS Sequoia 15.7.2-24G325"], needsTerminal: true
        ))
        #expect(MacOSUpdateSource.parse("No new software available.").isEmpty)
    }

    @Test func storeCommandAndLookup() throws {
        let rows = try AppStoreUpdateSource.parseOutdated(UpdateFixture.text("mas-outdated.txt"))
        #expect(rows.map(\.name) == ["Xcode", "Keynote"])
        #expect(rows[0].installedVersion == "16.1")
        #expect(rows[0].latestVersion == "16.2")
        #expect(try rows[0].action == .openURL(#require(URL(string: "https://apps.apple.com/app/id497799835"))))
        let lookup = try AppStoreUpdateSource.parseLookup(
            UpdateFixture.data("store-lookup.json"),
            app: UpdateFixture.app()
        )
        #expect(lookup.count == 1)
        #expect(lookup[0].id == "store:123456789")
        #expect(lookup[0].latestVersion == "1.3.0")
        #expect(try AppStoreUpdateSource.parseLookup(
            UpdateFixture.data("store-lookup.json"), app: UpdateFixture.app(version: "1.3.0")
        ).isEmpty)
        #expect(try AppStoreUpdateSource.parseLookup(Data(#"{"results":[]}"#.utf8), app: UpdateFixture.app()).isEmpty)
    }

    @Test func brewFormulaeCasksAndPins() throws {
        let rows = try HomebrewUpdateSource.parse(UpdateFixture.data("brew-outdated.json"))
        #expect(rows.count == 2)
        #expect(rows[0].installedVersion == "1.6, 1.7.1")
        #expect(rows[0].latestVersion == "1.8.1")
        #expect(rows[0].detail == "Pinned at 1.7.1")
        #expect(rows[1].detail == nil)
        #expect(rows[0].action == .command(argv: ["brew", "upgrade", "--formula", "jq"], needsTerminal: false))
        #expect(rows[1].action == .command(argv: ["brew", "upgrade", "--cask", "rectangle"], needsTerminal: true))
        #expect(try HomebrewUpdateSource.parse(Data(#"{"formulae":[],"casks":[]}"#.utf8)).isEmpty)
    }

    @Test func appBundleAndBothAppcastFormats() throws {
        let app = try #require(try InstalledUpdateApp.parse(
            plist: UpdateFixture.data("app-info.plist"), url: URL(filePath: "/Applications/Editor.app"),
            isAppStore: false, isHomebrew: false
        ))
        #expect(app.name == "Editor")
        #expect(app.version == "1.2.3")
        #expect(app.build == "456")
        #expect(app.bundleID == "com.example.Editor")
        #expect(app.feedURL?.scheme == "https")
        let newest = try #require(try SparkleUpdateParser.newest(UpdateFixture.data("appcast.xml")))
        #expect(newest.version == "1.3.0")
        #expect(newest.build == "500")
        let attributes = try #require(try SparkleUpdateParser.newest(UpdateFixture.data("appcast-attributes.xml")))
        #expect(attributes.version == "2.1")
        #expect(attributes.build == "23")
        #expect(try SparkleUpdateParser.newest(Data("<rss><channel/></rss>".utf8)) == nil)
        #expect(throws: UpdateError.invalidOutput("appcast")) {
            try SparkleUpdateParser.newest(Data("<rss>".utf8))
        }
    }

    @Test func npmUsesLatestRatherThanWanted() throws {
        let rows = try NPMUpdateSource.parse(UpdateFixture.data("npm-outdated.json"))
        #expect(rows.count == 2)
        #expect(rows[0].name == "@example/compiler")
        #expect(rows[0].latestVersion == "2.0.0")
        #expect(rows[0].action == .command(
            argv: ["npm", "install", "-g", "@example/compiler@latest"], needsTerminal: true
        ))
        #expect(try NPMUpdateSource.parse(Data("{}".utf8)).isEmpty)
        #expect(try NPMUpdateSource.parse(Data()).isEmpty)
    }

    @Test func pipxSkipsNonRegistryInstalls() throws {
        let packages = try PipxUpdateSource.parse(UpdateFixture.data("pipx-list.json"))
        #expect(packages.count == 1)
        #expect(packages[0].environment == "httpie")
        #expect(packages[0].version == "3.2.2")
        #expect(try PipxUpdateSource.parseLatest(UpdateFixture.data("pypi.json")) == "3.2.4")
        #expect(PipxUpdateSource.normalizedName("Some_Package.Name") == "some-package-name")
    }

    @Test func rustToolchainsAndSelfUpdate() throws {
        let rows = try RustupUpdateSource.parse(UpdateFixture.text("rustup-check.txt"))
        #expect(rows.count == 2)
        #expect(rows[0].installedVersion == "1.83.0")
        #expect(rows[0].latestVersion == "1.84.0")
        #expect(rows[0].action == .command(
            argv: ["rustup", "update", "stable-aarch64-apple-darwin"], needsTerminal: false
        ))
        #expect(rows[1].action == .command(argv: ["rustup", "self", "update"], needsTerminal: false))
    }

    @Test func rubyUpdates() throws {
        let rows = try GemUpdateSource.parse(UpdateFixture.text("gem-outdated.txt"))
        #expect(rows.count == 2)
        #expect(rows[0].name == "bigdecimal")
        #expect(rows[0].installedVersion == "3.1.5")
        #expect(rows[0].latestVersion == "3.1.9")
        #expect(rows[0].action == .command(argv: ["gem", "update", "bigdecimal"], needsTerminal: true))
    }

    @Test func malformedJSONIsAnError() {
        #expect(throws: (any Error).self) { try HomebrewUpdateSource.parse(Data("bad".utf8)) }
        #expect(throws: (any Error).self) { try NPMUpdateSource.parse(Data(#"{"error":{"code":"EACCES"}}"#.utf8)) }
        #expect(throws: (any Error).self) { try PipxUpdateSource.parse(Data("{}".utf8)) }
        #expect(throws: (any Error).self) { try PipxUpdateSource.parseLatest(Data("{}".utf8)) }
        #expect(throws: (any Error).self) {
            try AppStoreUpdateSource.parseLookup(Data("{}".utf8), app: UpdateFixture.app())
        }
    }
}

struct UpdateVersionTests {
    @Test(arguments: [
        ["1.10.0", "1.9.9"], ["26.1", "26.0.1"], ["500", "456"], ["1.2.3 (457)", "1.2.3 (456)"],
        ["1.2.3", "1.2.3-rc.2"], ["1.2.3-rc.10", "1.2.3-rc.2"], ["2.0.0-beta.2", "2.0.0-alpha.9"],
        ["v2.0.0", "1.9.9"], ["1.2.3.4", "1.2.3.3"], ["999999999999999999999999", "999999999999999999999998"],
        ["1.0rc2", "1.0rc1"],
        ["1.0.0-alpha2", "1.0.0-alpha10"], ["1.0.0-alpha2", "1.0.0-alpha.2"], ["1.0.0-alpha", "1.0.0-Alpha"],
    ])
    func newer(values: [String]) {
        #expect(UpdateVersion.isNewer(values[0], than: values[1]))
        #expect(UpdateVersion.compare(values[1], values[0]) == .orderedAscending)
    }

    @Test(arguments: [["1.2", "1.2.0"], ["v1.2.3", "1.2.3"], ["1.2.3+build.2", "1.2.3+build.9"], ["001.02", "1.2"]])
    func equal(values: [String]) { #expect(UpdateVersion.compare(values[0], values[1]) == .orderedSame) }
}
