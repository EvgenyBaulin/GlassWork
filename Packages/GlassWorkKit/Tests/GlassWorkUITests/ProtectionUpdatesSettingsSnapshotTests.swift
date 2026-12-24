import GlassWorkCore
@testable import GlassWorkUI
import NetGuardCore
import SwiftUI
import Testing

@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct ProtectionUpdatesSettingsSnapshotTests {
    func capture(dark: Bool, russian: Bool, protection: Bool) {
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
                        UpdatesSettingsContent(settings: .constant(updates))
                    }
                }
                .padding(24).frame(width: 720)
                .background { SetupWallpaper(angle: 135.80693); MainChrome.windowFill }
                .environment(\.locale, Locale(identifier: russian ? "ru_RU" : "en_US"))
                .environment(\.colorScheme, dark ? .dark : .light),
                name: "\(protection ? "protection" : "updates")-\(russian ? "ru" : "en")",
                dark: dark, testName: protection ? "protection" : "updates"
            )
        }
    }

    @Test(arguments: [true, false])
    func protection(dark: Bool) { capture(dark: dark, russian: false, protection: true) }

    @Test(arguments: [true, false])
    func updates(dark: Bool) { capture(dark: dark, russian: false, protection: false) }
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
    }
}
