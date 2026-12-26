import Foundation
import GlassWorkCore
@testable import GlassWorkUI
import NetGuardCore
import Testing

@MainActor
@Suite(.serialized)
struct NetworkProtectionStatusModelTests {
    private func status(
        _ display: NetGuardDisplay,
        pauseEnds: Date? = nil,
        legacy: Bool = false
    ) -> NetworkProtectionStatusModel {
        NetworkProtectionStatusModel(
            display: display, settings: GuardSettings(), pauseEnds: pauseEnds, legacyDetected: legacy
        )
    }

    @Test(arguments: [NetGuardDisplay.allowed, .checking])
    func aWorkingFilterIsOn(display: NetGuardDisplay) {
        let model = status(display)
        #expect(model.kind == .active)
        #expect(model.tone == .good)
        #expect(model.title == loc("Protection is on"))
        #expect(model.rowTitle == loc("Network protection is on"))
    }

    @Test func pausedTrafficIsOnButRed() {
        let model = status(.blocked(.countryNotAllowed))
        #expect(model.kind == .trafficPaused)
        #expect(model.tone == .bad)
    }

    @Test(arguments: [BlockMode.blockListed, .allowOnlyListed])
    func proxyDownNamesTheProblemAndPausedTraffic(mode: BlockMode) {
        var settings = GuardSettings()
        settings.proxyWatch = ProxyEndpoint(host: "127.0.0.1", port: 1080)
        settings.mode = mode
        let model = NetworkProtectionStatusModel(
            display: .blocked(.proxyDown), settings: settings, pauseEnds: nil, legacyDetected: false
        )
        #expect(model.kind == .trafficPaused)
        #expect(model.tone == .bad)
        #expect(model.title == loc("VPN not answering"))
        // The address is an expert detail: it stays under "Advanced".
        #expect(model.detail?.contains("127.0.0.1") == false)
        let paused = mode == .blockListed
            ? loc("Sites from the list are paused.") : loc("Sites not on the list are paused.")
        #expect(model.detail?.contains(paused) == true)
    }

    @Test func aTimedPauseNamesTheEndAndWinsOverTheState() {
        let end = Date(timeIntervalSince1970: 1_800_000_000)
        let model = status(.off, pauseEnds: end)
        #expect(model.kind == .paused)
        #expect(model.tone == .warning)
        #expect(model.title == loc("Protection is paused until \(end.timeText)"))
    }

    @Test(arguments: [AppLanguage.english, .russian], [TimeFormat.twelveHour, .twentyFourHour])
    func pauseUsesTheAppsRegionalClock(language: AppLanguage, format: TimeFormat) {
        let previous = RegionalFormat.settings
        defer { RegionalFormat.apply(previous) }
        var regional = RegionalSettings()
        regional.language = language
        regional.timeFormat = format
        RegionalFormat.apply(regional)
        AppLocalization.$override.withValue(language) {
            let end = Date(timeIntervalSince1970: 1_800_000_000)
            let time = end.formatted(Date.FormatStyle(date: .omitted, time: .shortened).regional)
            let model = status(.off, pauseEnds: end)
            #expect(model.title == loc("Protection is paused until \(time)"))
            #expect(RegionalFormat.locale.hourCycle == (format == .twelveHour ? .oneToTwelve : .zeroToTwentyThree))
            if language == .russian, format == .twentyFourHour {
                #expect(!model.title.contains("AM"))
                #expect(!model.title.contains("PM"))
            }
        }
    }

    @Test func switchedOffIsNeutral() {
        let model = status(.off)
        #expect(model.kind == .off)
        #expect(model.tone == .neutral)
        #expect(model.title == loc("Protection is off"))
        #expect(model.rowTitle == loc("Network protection is off"))
    }

    @Test func aMissingFilterIsNotInstalled() {
        let model = status(.unprotected(.notInstalled))
        #expect(model.kind == .notInstalled)
        #expect(model.tone == .warning)
        #expect(model.title == loc("Not installed"))
    }

    @Test func approvalIsWaitedFor() {
        let model = status(.unprotected(.awaitingApproval))
        #expect(model.kind == .awaitingApproval)
        #expect(model.title == loc("Waiting for approval in System Settings"))
    }

    @Test(arguments: [NetGuardFilterIssue.failed, .notResponding, .filterOff])
    func otherFilterTroubleIsAProblem(issue: NetGuardFilterIssue) {
        let model = status(.unprotected(issue))
        #expect(model.kind == .filterProblem)
        #expect(model.tone == .warning)
        #expect(model.title == NetGuardText.label(.unprotected(issue)))
    }

    @Test func theOldFilterTurnsWorkingProtectionIntoAWarning() {
        let model = status(.allowed, legacy: true)
        #expect(model.kind == .active)
        #expect(model.tone == .warning)
        #expect(model.legacyDetected)
        #expect(model.detail == loc("The old SafeNet app is still on."))
    }

    @Test func theOldFilterDoesNotHideOtherStates() {
        #expect(status(.off, legacy: true).tone == .neutral)
        #expect(status(.blocked(.tunnelLost), legacy: true).tone == .bad)
        #expect(status(.unprotected(.notInstalled), legacy: true).kind == .notInstalled)
    }

    @Test func pauseOptionsEndAtTheRightTime() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let now = Date(timeIntervalSince1970: 1_800_000_000) // 2027-01-15 08:00 UTC
        #expect(NetworkProtectionPause.quarterHour.end(from: now, calendar: calendar) == now.addingTimeInterval(900))
        #expect(NetworkProtectionPause.hour.end(from: now, calendar: calendar) == now.addingTimeInterval(3600))
        let tomorrow = NetworkProtectionPause.untilTomorrow.end(from: now, calendar: calendar)
        #expect(tomorrow == Date(timeIntervalSince1970: 1_800_057_600))
    }
}

@Suite(.enabled(if: AppLocalization.available.contains("ru")))
struct NetworkProtectionProxyLocalizationTests {
    @Test func russianProxyStateAndUnits() {
        AppLocalization.$override.withValue(.russian) {
            let watched = ProxyEndpoint(host: "127.0.0.1", port: 1080)
            let alternative = ProxyEndpoint(host: "127.0.0.1", port: 10808)
            var settings = GuardSettings()
            settings.proxyWatch = watched
            let status = NetworkProtectionStatusModel(
                display: .blocked(.proxyDown), settings: settings, pauseEnds: nil, legacyDetected: false
            )
            #expect(status.title == "VPN не отвечает")
            #expect(NetGuardText.proxyHint == "Ваше VPN-приложение не отвечает. Найдено другое. Следить за ним?")
            #expect(NetGuardText.proxyAddresses(watched: watched, alternative: alternative)
                == "127.0.0.1:1080 → 127.0.0.1:10808")
            #expect(status.rowTitle == "Защита сети: VPN не отвечает")
            #expect(CompactDuration.localized(40) == "40 с")
            #expect(NetGuardText.countryName("DE") == "Германия")
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            #expect(!NetGuardText.checked(now.addingTimeInterval(-120), now: now).contains("min"))
        }
    }
}
