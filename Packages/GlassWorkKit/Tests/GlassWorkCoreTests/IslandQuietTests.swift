@testable import GlassWorkCore
import Testing

struct IslandQuietTests {
    private var settings: IslandSettings {
        var settings = IslandSettings()
        settings.isEnabled = true
        settings.automaticallyExpands = true
        settings.quietInFullScreen = true
        return settings
    }

    @Test func fullScreenIsNotLookedAtWhenTheIslandNeverOpensByItself() {
        var settings = settings
        settings.automaticallyExpands = false
        var asked = false
        let quiet = settings.suppressesExpansion(frontAppID: nil) {
            asked = true
            return true
        }
        #expect(!quiet)
        #expect(!asked)
        #expect(!settings.watchesFullScreen)
    }

    @Test func fullScreenSuppressesOnlyWhenAsked() {
        var settings = settings
        #expect(settings.watchesFullScreen)
        #expect(settings.suppressesExpansion(frontAppID: "a") { true })
        #expect(!settings.suppressesExpansion(frontAppID: "a") { false })
        settings.quietInFullScreen = false
        #expect(!settings.watchesFullScreen)
        #expect(!settings.suppressesExpansion(frontAppID: "a") { true })
    }

    @Test func aQuietAppSuppressesWithoutLookingAtTheScreen() {
        var settings = settings
        settings.quietApps = ["com.example.player"]
        var asked = false
        let quiet = settings.suppressesExpansion(frontAppID: "com.example.player") {
            asked = true
            return false
        }
        #expect(quiet)
        #expect(!asked)
    }
}
