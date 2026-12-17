import Foundation
@testable import GlassWorkCore
import Testing

struct FanSettingsEdgeTests {
    @Test func malformedFieldsFallBackIndependently() throws {
        let json = """
        {"customRPM":4200,"customRPMs":[1000,"bad"],"customPerFan":true,"sensor":"sensor:",
         "draftPoints":false,"userPresets":{},"fanPresetIDs":null,
         "powerRules":{"isEnabled":true,"adapterPresetID":17,"batteryPresetID":"silent"}}
        """
        let settings = try JSONDecoder().decode(FanSettings.self, from: Data(json.utf8))
        #expect(settings.customRPM == 4200)
        #expect(settings.customPerFan)
        #expect(settings.customRPMs.isEmpty)
        #expect(settings.sensor == .averageCPU)
        #expect(settings.draftPoints.isEmpty && settings.userPresets.isEmpty && settings.fanPresetIDs.isEmpty)
        #expect(settings.powerRules.isEnabled)
        #expect(settings.powerRules.adapterPresetID == FanPreset.balanced.id)
        #expect(settings.powerRules.batteryPresetID == FanPreset.silent.id)
    }

    @Test func customTargetsHandleEmptyAndOutOfBoundsIndices() {
        var settings = FanSettings()
        settings.customRPM = 2300
        settings.customPerFan = true
        #expect(settings.customTarget(forFan: 0) == 2300)
        settings.customRPMs = [1700, 0]
        #expect(settings.customTarget(forFan: 0) == 1700)
        #expect(settings.customTarget(forFan: 1) == 0)
        for index in [Int.min, -1, 2, Int.max] {
            #expect(settings.customTarget(forFan: index) == 2300)
        }
        settings.customPerFan = false
        #expect(settings.customTarget(forFan: 0) == 2300)
    }

    @Test func powerRulesOverrideDraftsAndSeparateFanCurves() {
        var settings = FanSettings()
        settings.applyEdit(FanPreset.silent.curve)
        settings.separateCurves = true
        settings.fanPresetIDs = [FanPreset.balanced.id, "missing"]
        #expect(settings.curve(forFan: 0, isOnAC: true) == FanPreset.silent.curve)
        #expect(settings.curve(forFan: 1, isOnAC: true) == FanPreset.balanced.curve)
        #expect(settings.curve(forFan: -1, isOnAC: true) == FanPreset.silent.curve)
        settings.powerRules.isEnabled = true
        settings.powerRules.adapterPresetID = "missing"
        settings.powerRules.batteryPresetID = FanPreset.silent.id
        #expect(settings.curve(forFan: Int.max, isOnAC: true) == FanPreset.balanced.curve)
        #expect(settings.curve(forFan: 0, isOnAC: false) == FanPreset.silent.curve)
    }

    @Test func nonFiniteHandOverThresholdsUseTheDefault() {
        var settings = FanSettings()
        settings.handsOverWhenCool = true
        for value in [Double.nan, .infinity, -.infinity] {
            settings.handOverCelsius = value
            #expect(settings.handOverThreshold == 45)
        }
        settings.handOverCelsius = -Double.greatestFiniteMagnitude
        #expect(settings.handOverThreshold == 30)
        settings.handOverCelsius = Double.greatestFiniteMagnitude
        #expect(settings.handOverThreshold == 80)
    }
}
