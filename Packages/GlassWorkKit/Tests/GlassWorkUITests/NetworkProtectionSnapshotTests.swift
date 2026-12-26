import GlassWorkCore
@testable import GlassWorkUI
import NetGuardCore
import SwiftUI
import Testing

/// The Network Protection page of the main window, in the states the status line can be in. Pixel snapshots run
/// locally only.
@MainActor
private enum NetworkProtectionSamples {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    static func model(
        _ display: NetGuardDisplay,
        paused: Bool = false,
        legacy: Bool = false,
        country: String? = "DE"
    ) -> NetworkProtectionPageModel {
        var settings = GuardSettings()
        settings.allowedCountries = ["DE", "NL"]
        settings.protectionEnabled = display != .off
        if display == .blocked(.proxyDown) {
            settings.proxyWatch = ProxyEndpoint(host: "127.0.0.1", port: 1080)
        }
        let pauseEnds = paused ? now.addingTimeInterval(900) : nil
        var issue: NetGuardFilterIssue?
        if case let .unprotected(value) = display { issue = value }
        return NetworkProtectionPageModel(
            status: NetworkProtectionStatusModel(
                display: display, settings: settings, pauseEnds: pauseEnds, legacyDetected: legacy
            ),
            protectionOn: settings.protectionEnabled || paused,
            pauseEnds: pauseEnds,
            filterIssue: issue,
            installError: nil,
            check: NetGuardPanelModel(
                display: display,
                settings: settings,
                country: country,
                address: "203.0.113.7",
                lastCheckAt: now.addingTimeInterval(-12),
                blockedSince: display.isBlocked ? now.addingTimeInterval(-40) : nil
            ),
            proxyAlternative: display == .blocked(.proxyDown) ? ProxyEndpoint(host: "127.0.0.1", port: 10808) : nil
        )
    }

    /// A fresh install: nothing is allowed yet, so the switch is off.
    static func noCountries() -> NetworkProtectionPageModel {
        var page = model(.off, country: nil)
        let settings = GuardSettings()
        page.status = NetworkProtectionStatusModel(
            display: .off, settings: settings, pauseEnds: nil, legacyDetected: false
        )
        page.protectionOn = settings.switchIsOn
        page.check.settings = settings
        return page
    }

    static func drawProxyRow(dark: Bool, language: AppLanguage, name: String, testName: String) {
        let previous = RegionalFormat.settings
        defer { RegionalFormat.apply(previous) }
        var regional = RegionalSettings()
        regional.language = language
        regional.timeFormat = language == .russian ? .twentyFourHour : .twelveHour
        RegionalFormat.apply(regional)
        AppLocalization.$override.withValue(language) {
            let page = model(.blocked(.proxyDown))
            snapshotPanel(
                NetworkProtectionRow(
                    status: page.status, watched: page.check.settings.proxyWatch,
                    alternative: page.proxyAlternative
                ).padding(14).frame(width: 340),
                name: name, dark: dark, testName: testName
            )
        }
    }

    /// The model holds texts, so it is made here, in the language the drawing is set to.
    static func draw(
        _ model: @autoclosure () -> NetworkProtectionPageModel,
        name: String,
        dark: Bool,
        language: AppLanguage = .english,
        testName: String
    ) {
        let previous = RegionalFormat.settings
        defer { RegionalFormat.apply(previous) }
        var regional = RegionalSettings()
        regional.language = language
        regional.timeFormat = language == .russian ? .twentyFourHour : .twelveHour
        RegionalFormat.apply(regional)
        AppLocalization.$override.withValue(language) {
            snapshotPanel(
                NetworkProtectionContent(model: model(), now: now).padding(20).frame(width: 640),
                name: name,
                dark: dark,
                testName: testName
            )
        }
    }
}

@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct NetworkProtectionSnapshotTests {
    @Test(arguments: [true, false])
    func proxyDownRowWithHint(dark: Bool) {
        NetworkProtectionSamples.drawProxyRow(
            dark: dark, language: .english, name: "proxy-row-en", testName: #function
        )
    }

    @Test(arguments: [true, false])
    func proxyDownWithHint(dark: Bool) {
        NetworkProtectionSamples.draw(
            NetworkProtectionSamples.model(.blocked(.proxyDown)),
            name: "proxy-down-en", dark: dark, testName: #function
        )
    }

    @Test(arguments: [true, false])
    func on(dark: Bool) {
        NetworkProtectionSamples.draw(
            NetworkProtectionSamples.model(.allowed), name: "on-en", dark: dark, testName: #function
        )
    }

    @Test(arguments: [true, false])
    func paused(dark: Bool) {
        NetworkProtectionSamples.draw(
            NetworkProtectionSamples.model(.off, paused: true), name: "paused-en", dark: dark, testName: #function
        )
    }

    @Test(arguments: [true, false])
    func notInstalled(dark: Bool) {
        NetworkProtectionSamples.draw(
            NetworkProtectionSamples.model(.unprotected(.notInstalled), country: nil),
            name: "not-installed-en", dark: dark, testName: #function
        )
    }

    @Test(arguments: [true, false])
    func missingList(dark: Bool) {
        var page = NetworkProtectionSamples.model(.blocked(.countryNotAllowed), country: "US")
        page.check.listMissing = true
        NetworkProtectionSamples.draw(page, name: "missing-list-en", dark: dark, testName: #function)
    }

    @Test(arguments: [true, false])
    func legacyDetected(dark: Bool) {
        NetworkProtectionSamples.draw(
            NetworkProtectionSamples.model(.allowed, legacy: true),
            name: "legacy-en", dark: dark, testName: #function
        )
    }

    @Test(arguments: [true, false])
    func noCountries(dark: Bool) {
        NetworkProtectionSamples.draw(
            NetworkProtectionSamples.noCountries(), name: "no-countries-en", dark: dark, testName: #function
        )
    }

    @Test(arguments: [true, false])
    func compactRow(dark: Bool) {
        let status = NetworkProtectionSamples.model(.allowed).status
        snapshotPanel(
            NetworkProtectionRow(status: status).padding(14).frame(width: 340),
            name: "row-en", dark: dark, testName: #function
        )
    }
}

@MainActor
@Suite(.enabled(
    if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil
        && AppLocalization.available.contains("ru")
))
struct NetworkProtectionRussianSnapshotTests {
    private func draw(
        _ model: @autoclosure () -> NetworkProtectionPageModel, name: String, dark: Bool, testName: String
    ) {
        AppLocalization.$override.withValue(.russian) {
            NetworkProtectionSamples.draw(model(), name: name, dark: dark, language: .russian, testName: testName)
        }
    }

    @Test(arguments: [true, false])
    func proxyDownRowWithHint(dark: Bool) {
        NetworkProtectionSamples.drawProxyRow(
            dark: dark, language: .russian, name: "proxy-row-ru", testName: #function
        )
    }

    @Test(arguments: [true, false])
    func proxyDownWithHint(dark: Bool) {
        draw(
            NetworkProtectionSamples.model(.blocked(.proxyDown)),
            name: "proxy-down-ru", dark: dark, testName: #function
        )
    }

    @Test(arguments: [true, false])
    func on(dark: Bool) {
        draw(NetworkProtectionSamples.model(.allowed), name: "on-ru", dark: dark, testName: #function)
    }

    @Test(arguments: [true, false])
    func paused(dark: Bool) {
        draw(NetworkProtectionSamples.model(.off, paused: true), name: "paused-ru", dark: dark, testName: #function)
    }

    @Test(arguments: [true, false])
    func notInstalled(dark: Bool) {
        draw(
            NetworkProtectionSamples.model(.unprotected(.notInstalled), country: nil),
            name: "not-installed-ru", dark: dark, testName: #function
        )
    }

    @Test(arguments: [true, false])
    func noCountries(dark: Bool) {
        draw(NetworkProtectionSamples.noCountries(), name: "no-countries-ru", dark: dark, testName: #function)
    }

    @Test(arguments: [true, false])
    func legacyDetected(dark: Bool) {
        draw(
            NetworkProtectionSamples.model(.allowed, legacy: true),
            name: "legacy-ru", dark: dark, testName: #function
        )
    }
}
