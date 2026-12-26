import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// The Keep Awake panel in its states, in both languages and themes, from fixed values.
@MainActor
@Suite(.serialized, .enabled(if: Coverage.snapshotsAreOn))
struct KeepAwakePanelSnapshotTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func shoot(
        _ name: String,
        dark: Bool,
        isOn: Bool = false,
        ends: Date? = nil,
        reason: KeepAwakeReason? = nil,
        length: Int? = nil,
        options: [String: String] = [:],
        appNames: [String] = [],
        showsCustom: Bool = false,
        mode: KeepAwakePanelContent.CustomMode = .length,
        testName: String = #function
    ) {
        for language in Coverage.languages {
            AppLocalization.$override.withValue(language) {
                let view = KeepAwakePanelContent(
                    isOn: isOn, ends: ends, reason: reason, length: length, now: now, options: options,
                    appNames: appNames, locale: Coverage.locale(language), timeZone: .gmt,
                    showsCustom: showsCustom, mode: mode
                )
                .environment(\.locale, Coverage.locale(language))
                .environment(\.hardware, .all)
                snapshotPanel(
                    view, name: "keepawake-panel-\(name)-\(Coverage.suffix(language))", dark: dark,
                    testName: testName
                )
            }
        }
    }

    @Test(arguments: [true, false])
    func panel(dark: Bool) {
        shoot("off", dark: dark, testName: "panel")
    }

    @Test(arguments: [true, false])
    func onWithoutLimit(dark: Bool) {
        shoot("on", dark: dark, isOn: true, length: 0, options: ["whileOnPower": "true"])
    }

    @Test(arguments: [true, false])
    func onUntilATime(dark: Bool) {
        shoot("until", dark: dark, isOn: true, ends: now.addingTimeInterval(80 * 60), length: 120)
    }

    @Test(arguments: [true, false])
    func onByItself(dark: Bool) {
        shoot(
            "auto", dark: dark, isOn: true, reason: .power,
            options: ["whileOnPower": "true", "whileApps": "true", "apps": "com.apple.dt.Xcode"],
            appNames: ["Xcode"]
        )
    }

    @Test(arguments: [true, false])
    func otherLength(dark: Bool) {
        shoot("custom", dark: dark, options: ["scheduleDays": ""], showsCustom: true)
    }

    @Test(arguments: [true, false])
    func untilAClockTime(dark: Bool) {
        shoot("custom-clock", dark: dark, showsCustom: true, mode: .clock)
    }
}
