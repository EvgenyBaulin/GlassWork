@testable import NetGuardCore
import Testing

struct RulesDraftTests {
    /// The page and a Dock sheet are two editors of the same rules.
    @Test func anUntouchedEditorNeverOverwritesAnotherOne() {
        var page = RulesDraft("")
        page.sync(saved: "domain:sensitive.example")

        #expect(!page.isEdited)
        #expect(page.text == "domain:sensitive.example")
    }

    @Test func unsavedEditsKeepLinesAddedElsewhere() {
        var page = RulesDraft("domain:a.example")
        page.text = "domain:a.example\ndomain:typed.example"
        page.sync(saved: "domain:a.example\ndomain:sheet.example")

        #expect(page.text == "domain:a.example\ndomain:typed.example\ndomain:sheet.example")
        #expect(page.isEdited)
    }

    @Test func unsavedEditsKeepRemovalsMadeElsewhere() {
        var page = RulesDraft("domain:a.example\ndomain:b.example")
        page.text += "\ndomain:typed.example"
        page.sync(saved: "domain:b.example")

        #expect(page.text == "domain:b.example\ndomain:typed.example")
    }

    @Test func savingItsOwnTextLeavesNothingToSave() {
        var page = RulesDraft("")
        page.text = "domain:a.example"
        page.sync(saved: page.text)

        #expect(!page.isEdited)
        #expect(page.text == "domain:a.example")
    }
}

struct RuleEntryTests {
    @Test func plainNamesHideTheRuleSyntax() {
        let text = """
        domain:a.example
        # a comment

        "full:b.example",
        geosite:google
        keyword:video
        regexp:^ads\\.
        loose
        """

        #expect(RuleEntry.entries(in: text).map(\.kind) == [
            .site("a.example"), .site("b.example"), .list("google"), .containing("video"), .advanced,
            .containing("loose"),
        ])
    }

    @Test func removingOneLineKeepsTheOthers() throws {
        let text = "# mine\ndomain:a.example\ndomain:b.example"
        let first = try #require(RuleEntry.entries(in: text).first)

        #expect(RuleEntry.removing(first, from: text) == "# mine\ndomain:b.example")
    }
}

struct ProtectionSwitchTests {
    @Test func isOffUntilTheFirstCountry() {
        var settings = GuardSettings()
        #expect(!settings.switchIsOn)

        settings.addCountry("DE")
        #expect(settings.switchIsOn && settings.protectionEnabled)
    }

    @Test func theFirstCountryTurnsProtectionOnEvenIfItWasSwitchedOff() {
        var settings = GuardSettings()
        settings.protectionEnabled = false
        settings.addCountry("DE")

        #expect(settings.switchIsOn)
    }

    @Test func aLaterCountryLeavesTheSwitchOff() {
        var settings = GuardSettings()
        settings.addCountry("DE")
        settings.protectionEnabled = false
        settings.addCountry("NL")
        settings.addCountry("NL")

        #expect(!settings.switchIsOn)
        #expect(settings.allowedCountries == ["DE", "NL"])
    }

    @Test func removingTheLastCountrySwitchesOff() {
        var settings = GuardSettings()
        settings.addCountry("DE")
        settings.allowedCountries = []

        #expect(!settings.switchIsOn)
        #expect(!GuardStateMachine.isEnabled(settings))
    }

    @Test func anUnreadableFileStaysOn() {
        #expect(GuardSettings.unreadableFile.switchIsOn)
    }
}
