import Foundation
import GlassWorkCore
@testable import GlassWorkUI
import NetGuardCore
import Testing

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
        #expect(model.title == loc("On"))
    }

    @Test func pausedTrafficIsOnButRed() {
        let model = status(.blocked(.countryNotAllowed))
        #expect(model.kind == .trafficPaused)
        #expect(model.tone == .bad)
    }

    @Test func aTimedPauseNamesTheEndAndWinsOverTheState() {
        let end = Date(timeIntervalSince1970: 1_800_000_000)
        let model = status(.off, pauseEnds: end)
        #expect(model.kind == .paused)
        #expect(model.tone == .warning)
        #expect(model.title == loc("Paused until \(end.timeText)"))
    }

    @Test func switchedOffIsNeutral() {
        let model = status(.off)
        #expect(model.kind == .off)
        #expect(model.tone == .neutral)
        #expect(model.title == loc("Off"))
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
        #expect(model.detail == loc("The old SafeNet filter is still on."))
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
