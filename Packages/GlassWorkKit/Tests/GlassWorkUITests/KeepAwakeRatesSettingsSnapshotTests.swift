import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// The Keep Awake and Rates settings pages, unscrolled so every group shows.
/// Pixel snapshots depend on the exact macOS and Xcode version, so they run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct KeepAwakeRatesSettingsSnapshotTests {
    private func page(_ content: some View, dark: Bool) -> some View {
        content
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .frame(width: 680, alignment: .top)
            .background {
                ZStack {
                    SetupWallpaper(angle: 135.80693)
                    MainChrome.windowFill
                }
            }
            .environment(\.locale, Locale(identifier: "en_US"))
            .environment(\.colorScheme, dark ? .dark : .light)
    }

    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test(arguments: [true, false])
    func keepAwakeAutomatic(dark: Bool) {
        let options = [
            ItemOption.keepAwakeWhileApps: "true",
            ItemOption.keepAwakeWhileBuilding: "true",
            ItemOption.keepAwakeBatteryFloor: "30",
            ItemOption.letsDisplaySleep: "true",
        ]
        let content = KeepAwakeSettingsContent(
            state: KeepAwakeCardState(
                isOn: true, ends: nil, reason: .app("Xcode"), keepsDisplayOn: false, blockers: [], at: Self.now
            ),
            options: .constant(options),
            apps: [KeepAwakeApp(id: "com.apple.dt.Xcode", name: "Xcode"), KeepAwakeApp(id: "x", name: "Final Cut Pro")],
            timeZone: TimeZone(identifier: "UTC") ?? .current
        )
        snapshotPanel(page(content, dark: dark), name: "keepawake-automatic", dark: dark)
    }

    @Test(arguments: [true, false])
    func keepAwakeOff(dark: Bool) {
        let content = KeepAwakeSettingsContent(
            state: KeepAwakeCardState(isOn: false, ends: nil, keepsDisplayOn: true, blockers: [], at: Self.now),
            options: .constant([:])
        )
        snapshotPanel(page(content, dark: dark), name: "keepawake-off", dark: dark)
    }

    /// Without any module for programmers, the triggers about AI agents and builds are not offered.
    @Test(arguments: [true, false])
    func keepAwakeEverydayTriggers(dark: Bool) {
        var content = KeepAwakeSettingsContent(
            state: KeepAwakeCardState(isOn: false, ends: nil, keepsDisplayOn: true, blockers: [], at: Self.now),
            options: .constant([:])
        )
        content.showsDeveloperTriggers = false
        snapshotPanel(page(content, dark: dark), name: "keepawake-everyday", dark: dark)
    }

    private func quote(_ base: String, _ quote: String, _ source: RateSource, _ value: Double) -> RateQuote {
        RateQuote(
            pair: RatePair(base: base, quote: quote), source: source, value: value, change: value / 100,
            history: [], date: Self.now
        )
    }

    @Test(arguments: [true, false])
    func rates(dark: Bool) {
        var settings = RatesSettings()
        settings.barPair = RatePair(base: "EUR", quote: "RUB")
        let snapshot = RatesSnapshot(
            quotes: [
                quote("USD", "RUB", .cbr, 81.42), quote("EUR", "RUB", .cbr, 94.1),
                quote("EUR", "USD", .frankfurter, 1.1558), quote("BTC", "USD", .coinGecko, 68420),
            ],
            updatedAt: Self.now
        )
        let content = RatesSettingsContent(
            settings: .constant(settings),
            snapshot: snapshot,
            failed: [.coinGecko],
            locale: Locale(identifier: "en_US")
        )
        snapshotPanel(page(content, dark: dark), name: "rates", dark: dark)
    }

    @Test(arguments: [true, false])
    func ratesEmpty(dark: Bool) {
        var settings = RatesSettings()
        settings.pairs = []
        let content = RatesSettingsContent(settings: .constant(settings))
        snapshotPanel(page(content, dark: dark), name: "rates-empty", dark: dark)
    }
}
