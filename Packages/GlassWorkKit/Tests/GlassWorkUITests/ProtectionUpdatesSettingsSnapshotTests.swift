@testable import GlassWorkCore
@testable import GlassWorkUI
import NetGuardCore
import SwiftUI
import Testing

@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct ProtectionUpdatesSettingsSnapshotTests {
    func capture(dark: Bool, russian: Bool, protection: Bool, developer: Bool = false) {
        AppLocalization.$override.withValue(russian ? .russian : .english) {
            var guardSettings = GuardSettings()
            guardSettings.rulesText = "domain:example.com\ngeosite:missing"
            guardSettings.intervalAllowed = 15
            guardSettings.goodChecksToUnblock = 3
            guardSettings.sources = Array(guardSettings.sources.prefix(1))
            var updates = UpdatesSettings()
            updates.intervalHours = 12
            updates.excludedIDs = ["npm:typescript", "brew:cask:editor"]
            snapshotPanel(
                VStack(alignment: .leading, spacing: 14) {
                    if protection {
                        NetGuardDamagedSettings {}
                        NetGuardRuleCheckView(result: RuleCheck(host: "sub.example.com", settings: guardSettings))
                        NetGuardRuleCheckView(result: RuleCheck(host: "https://invalid", settings: guardSettings))
                        NetGuardAdvancedSettings(settings: .constant(guardSettings))
                    } else {
                        UpdatesSettingsContent(settings: .constant(updates), showsDeveloper: developer)
                    }
                }
                .padding(24).frame(width: 720)
                .background { SetupWallpaper(angle: 135.80693); MainChrome.windowFill }
                .environment(\.locale, Locale(identifier: russian ? "ru_RU" : "en_US"))
                .environment(\.colorScheme, dark ? .dark : .light),
                name: "\(protection ? "protection" : developer ? "developer" : "updates")-\(russian ? "ru" : "en")",
                dark: dark, testName: protection ? "protection" : "updates"
            )
        }
    }

    /// The settings under the page and in the Dock sheet: before the first country, and with added sites.
    func captureSection(dark: Bool, russian: Bool, configured: Bool, advanced: Bool = false) throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let names = try #require(XPCNames(
            teamIdentifier: "ABCDEFGHIJ",
            teamPrefix: "ABCDEFGHIJ.",
            appIdentifier: "io.example.test",
            appGroup: "ABCDEFGHIJ.io.example.test"
        ))
        let store = NetGuardSettingsStore(url: directory.appending(path: "netguard.json"))
        if configured {
            store.update {
                $0.addCountry("DE")
                $0.rulesText = "domain:example.com\nkeyword:video"
            }
        }
        let controller = NetGuardController(
            names: names, store: store, siteLists: SiteListStore(directory: directory.appending(path: "lists"))
        )
        AppLocalization.$override.withValue(russian ? .russian : .english) {
            let state = advanced ? "advanced" : configured ? "sites" : "empty"
            let name = "section-\(state)-\(russian ? "ru" : "en")"
            snapshotPanel(
                NetGuardSettingsSection(controller: controller, showsAdvanced: advanced)
                    .padding(24).frame(width: 640)
                    .background { SetupWallpaper(angle: 135.80693); MainChrome.windowFill }
                    .environment(\.locale, Locale(identifier: russian ? "ru_RU" : "en_US"))
                    .environment(\.colorScheme, dark ? .dark : .light),
                name: name, dark: dark, testName: "section"
            )
        }
    }

    @Test(arguments: [true, false])
    func protection(dark: Bool) { capture(dark: dark, russian: false, protection: true) }

    @Test(arguments: [true, false])
    func updates(dark: Bool) {
        capture(dark: dark, russian: false, protection: false)
        capture(dark: dark, russian: false, protection: false, developer: true)
    }

    @Test(arguments: [true, false])
    func section(dark: Bool) throws {
        try captureSection(dark: dark, russian: false, configured: false)
        try captureSection(dark: dark, russian: false, configured: true)
        try captureSection(dark: dark, russian: false, configured: true, advanced: true)
    }
}

@MainActor
@Suite(
    .serialized, .enabled(if: AppLocalization.available.contains("ru")),
    .enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil)
)
struct ProtectionUpdatesRussianSnapshotTests {
    @Test(arguments: [true, false])
    func protection(dark: Bool) {
        ProtectionUpdatesSettingsSnapshotTests().capture(dark: dark, russian: true, protection: true)
    }

    @Test(arguments: [true, false])
    func updates(dark: Bool) {
        ProtectionUpdatesSettingsSnapshotTests().capture(dark: dark, russian: true, protection: false)
        ProtectionUpdatesSettingsSnapshotTests().capture(
            dark: dark, russian: true, protection: false, developer: true
        )
    }

    @Test(arguments: [true, false])
    func section(dark: Bool) throws {
        try ProtectionUpdatesSettingsSnapshotTests().captureSection(dark: dark, russian: true, configured: false)
        try ProtectionUpdatesSettingsSnapshotTests().captureSection(dark: dark, russian: true, configured: true)
        try ProtectionUpdatesSettingsSnapshotTests().captureSection(
            dark: dark, russian: true, configured: true, advanced: true
        )
    }
}
