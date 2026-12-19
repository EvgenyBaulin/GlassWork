import Foundation
@testable import GlassWorkCore
import Testing

/// Top-up protection: after the limit, charging stays paused until the charge has dropped by the allowed amount.
struct ChargeHysteresisTests {
    private func waiting(
        _ percent: Int,
        previous: Bool?,
        limit: Int = 80,
        resume: Int = 70,
        charging: Bool? = nil
    ) -> Bool {
        ChargeHysteresis.isWaiting(
            previous: previous,
            percent: percent,
            limit: limit,
            resume: resume,
            isChargingNow: charging
        )
    }

    @Test func reachingTheLimitStartsWaiting() {
        #expect(waiting(80, previous: false))
        #expect(waiting(85, previous: nil))
    }

    @Test func fallingToTheResumePointEndsWaiting() {
        #expect(!waiting(70, previous: true))
        #expect(!waiting(65, previous: true))
    }

    @Test func insideTheBandTheHistoryDecides() {
        #expect(waiting(75, previous: true))
        #expect(!waiting(75, previous: false))
    }

    @Test func withoutHistoryAPausedBatteryStaysPaused() {
        #expect(waiting(75, previous: nil, charging: false))
    }

    @Test func withoutHistoryAChargingBatteryKeepsCharging() {
        #expect(!waiting(75, previous: nil, charging: true))
        #expect(!waiting(75, previous: nil, charging: nil))
    }

    @Test func aLimitOfFullNeverWaits() {
        #expect(!waiting(100, previous: true, limit: 100, resume: 99))
    }
}

struct ChargeProtectionEngineTests {
    private let pausable = chargeCapabilities(newerChargeKeys)
    private let paused = ChargeOutput(allowsCharging: false, adapterOn: true)

    private var protected: ChargingSettings {
        var settings = ChargingSettings()
        settings.isEnabled = true
        settings.limit = 80
        settings.isSailingEnabled = true
        settings.sailingRange = 10
        return settings
    }

    private func input(
        _ percent: Int,
        plugged: Bool = true,
        charging: Bool? = nil,
        settings: ChargingSettings? = nil
    ) -> ChargeInput {
        ChargeInput(
            percent: percent,
            isPluggedIn: plugged,
            celsius: 30,
            isCharging: charging,
            settings: settings ?? protected,
            capabilities: pausable
        )
    }

    @Test func staysPausedUntilTheAllowedDropThenChargesToTheLimit() {
        var engine = ChargeEngine()
        #expect(engine.step(input(79)) == .normal)
        #expect(engine.step(input(80)) == paused)
        #expect(engine.activity == .holding(limit: 80))
        #expect(engine.step(input(79)) == paused)
        #expect(engine.activity == .sailing(resume: 70))
        #expect(engine.step(input(71)) == paused)
        #expect(engine.step(input(70)) == .normal)
        #expect(engine.activity == .charging(limit: 80))
        // Charging up again goes to the limit without a pause on the way.
        #expect(engine.step(input(76)) == .normal)
        #expect(engine.step(input(80)) == paused)
    }

    @Test func withoutProtectionChargingResumesRightBelowTheLimit() {
        var engine = ChargeEngine()
        var off = protected
        off.isSailingEnabled = false
        _ = engine.step(input(80, settings: off))
        #expect(engine.step(input(79, settings: off)) == .normal)
    }

    @Test func unpluggingAndReplugging() {
        var engine = ChargeEngine()
        _ = engine.step(input(80))
        // On the battery nothing is held back.
        #expect(engine.step(input(78, plugged: false)) == .normal)
        #expect(engine.activity == .idle)
        // Plugged in again inside the band: still waiting.
        #expect(engine.step(input(77, charging: false)) == paused)
        // Drained below the resume point on the battery: charges at once on return.
        _ = engine.step(input(69, plugged: false))
        #expect(engine.step(input(69)) == .normal)
    }

    @Test func aRestartInsideTheBandKeepsAPausedBatteryPaused() {
        var engine = ChargeEngine()
        #expect(engine.step(input(75, charging: false)) == paused)
        #expect(engine.activity == .sailing(resume: 70))
    }

    @Test func aRestartInsideTheBandKeepsChargingWhileCharging() {
        var engine = ChargeEngine()
        #expect(engine.step(input(75, charging: true)) == .normal)
        #expect(engine.activity == .charging(limit: 80))
        #expect(engine.step(input(80, charging: true)) == paused)
    }

    @Test func aRestartBelowTheBandChargesAndAboveItPauses() {
        var below = ChargeEngine()
        #expect(below.step(input(60, charging: false)) == .normal)
        var above = ChargeEngine()
        #expect(above.step(input(85, charging: false)) == paused)
    }

    @Test func sleepWithoutKeepingThePauseForgetsThePhase() {
        var engine = ChargeEngine()
        _ = engine.step(input(80))
        #expect(engine.willSleep(settings: protected, capabilities: pausable) == .normal)
        // After waking the battery says what it does.
        #expect(engine.step(input(75, charging: true)) == .normal)
    }

    @Test func sleepKeepingThePauseKeepsWaiting() {
        var engine = ChargeEngine()
        var keep = protected
        keep.keepsLimitDuringSleep = true
        _ = engine.step(input(80, settings: keep))
        #expect(engine.willSleep(settings: keep, capabilities: pausable) == paused)
        #expect(engine.step(input(76, settings: keep)) == paused)
    }

    @Test func raisingTheLimitAboveTheChargeResumesCharging() {
        var engine = ChargeEngine()
        _ = engine.step(input(80))
        var higher = protected
        higher.limit = 95
        #expect(engine.step(input(80, settings: higher)) == .normal)
    }

    @Test func loweringTheLimitBelowTheChargePauses() {
        var engine = ChargeEngine()
        _ = engine.step(input(72))
        var lower = protected
        lower.limit = 70
        #expect(engine.step(input(72, settings: lower)) == paused)
        #expect(engine.activity == .holding(limit: 70))
    }

    @Test func aLostHelperAllowsChargingAgain() {
        var engine = ChargeEngine()
        _ = engine.step(input(80))
        engine.reset()
        #expect(engine.output == .normal)
        #expect(engine.step(input(75, charging: true)) == .normal)
    }

    @Test func theDropIsNeverBelowTheLowestLimit() {
        var settings = protected
        settings.limit = 25
        settings.sailingRange = 20
        #expect(settings.resumePercent == 20)
    }
}

struct ChargeProtectionSettingsTests {
    @Test func defaultsAreOffWithADropOfTenPercent() {
        let settings = ChargingSettings()
        #expect(!settings.isSailingEnabled)
        #expect(settings.sailingRange == 10)
        #expect(ChargingSettings.sailingRangeChoices == [5, 10, 15, 20])
    }

    @Test func missingFieldsDecodeWithDefaults() throws {
        let settings = try JSONDecoder().decode(ChargingSettings.self, from: Data(#"{"isEnabled": true}"#.utf8))
        #expect(settings.isEnabled && !settings.isSailingEnabled && settings.sailingRange == 10)
    }

    @Test func theChoicesSurviveTheSettingsFile() throws {
        var app = AppSettings()
        app.charging.isSailingEnabled = true
        app.charging.sailingRange = 15
        let decoded = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(app))
        #expect(decoded.charging.isSailingEnabled && decoded.charging.sailingRange == 15)
    }
}
