import Foundation
@testable import GlassWorkCore
import Testing

/// SMC values as a MacBook Pro M3 Pro on macOS 27.3 reports them: an adapter switch, no charge switch,
/// and macOS's own limit at 80 %.
enum ThisMac {
    static let keys: [String: SMCClient.Value] = [
        "CHIE": .init(type: "hex_", bytes: [0]),
        "CHLT": .init(type: "hex_", bytes: [0x50, 0x01, 0x05]),
        "CHBI": .init(type: "ui32", bytes: [0, 0, 0, 0]),
    ]
}

func chargeCapabilities(_ keys: [String: SMCClient.Value]) -> ChargeCapabilities {
    ChargeCapabilities.probe { keys[$0] }
}

let newerChargeKeys: [String: SMCClient.Value] = [
    "CHTE": .init(type: "ui32", bytes: [0, 0, 0, 0]),
    "CHIE": .init(type: "hex_", bytes: [0]),
]

let olderChargeKeys: [String: SMCClient.Value] = [
    "CH0B": .init(type: "hex_", bytes: [0]),
    "CH0C": .init(type: "hex_", bytes: [0]),
    "CH0I": .init(type: "hex_", bytes: [0]),
]

struct ChargingSettingsTests {
    @Test func everythingStartsOff() {
        let settings = ChargingSettings()
        #expect(!settings.isEnabled)
        #expect(settings.limit == 80)
        #expect(!settings.isSailingEnabled && !settings.isHeatProtectionEnabled)
        #expect(!settings.isTopUpEnabled && !settings.isDischargeEnabled && !settings.keepsLimitDuringSleep)
    }

    @Test func aBadHandEditKeepsTheRest() throws {
        let json = #"{"isEnabled": true, "limit": "lots", "sailingRange": 7, "heatCelsius": null}"#
        let settings = try JSONDecoder().decode(ChargingSettings.self, from: Data(json.utf8))
        #expect(settings.isEnabled)
        #expect(settings.limit == 80)
        #expect(settings.sailingRange == 7)
        #expect(settings.heatCelsius == 35)
    }

    @Test func survivesTheSettingsFile() throws {
        var settings = AppSettings()
        settings.charging.isEnabled = true
        settings.charging.limit = 70
        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: data)
        #expect(decoded.charging == settings.charging)
    }

    @Test func anOlderFileHasNoCharging() throws {
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"version": 1}"#.utf8))
        #expect(decoded.charging == ChargingSettings())
    }

    @Test func valuesStayInRange() {
        var settings = ChargingSettings()
        settings.limit = 5
        settings.sailingRange = 90
        settings.heatCelsius = .nan
        #expect(settings.clampedLimit == 20)
        #expect(settings.clampedSailingRange == 20)
        #expect(settings.clampedHeatCelsius == 35)
        settings.limit = 150
        #expect(settings.clampedLimit == 100)
    }

    @Test func chargingResumesOnePercentBelowOrAtTheSailingFloor() {
        var settings = ChargingSettings()
        #expect(settings.resumePercent == 79)
        settings.isSailingEnabled = true
        #expect(settings.resumePercent == 70)
        settings.sailingRange = 5
        #expect(settings.resumePercent == 75)
    }

    @Test func sailingNeverDrainsBelowTheLowestLimit() {
        var settings = ChargingSettings()
        settings.isSailingEnabled = true
        settings.sailingRange = 20
        settings.limit = 30
        #expect(settings.resumePercent == 20)
        settings.limit = 20
        #expect(settings.resumePercent == 19)
    }
}

struct ChargeCapabilitiesTests {
    @Test func thisMacHasOnlyTheAdapterSwitch() {
        let found = chargeCapabilities(ThisMac.keys)
        #expect(found.chargeSwitch == nil)
        #expect(found.adapterSwitch == .chie)
        #expect(found.systemLimit == 80)
        #expect(found.canLimit && found.canDischarge && found.holdsOnBattery)
        #expect(!found.canKeepLimitDuringSleep)
    }

    @Test func newerFirmwareUsesCHTE() {
        let found = chargeCapabilities(newerChargeKeys)
        #expect(found.chargeSwitch == .chte)
        #expect(found.adapterSwitch == .chie)
        #expect(!found.holdsOnBattery && found.canKeepLimitDuringSleep)
    }

    @Test func olderFirmwareUsesTheCH0Keys() {
        let found = chargeCapabilities(olderChargeKeys)
        #expect(found.chargeSwitch == .ch0b)
        #expect(found.adapterSwitch == .ch0i)
    }

    @Test func halfAPairIsNoSwitch() {
        let found = chargeCapabilities(["CH0B": .init(type: "hex_", bytes: [0])])
        #expect(found.chargeSwitch == nil)
        #expect(!found.canLimit)
    }

    @Test func aKeyOfTheWrongSizeIsNotTrusted() {
        let found = chargeCapabilities([
            "CHTE": .init(type: "ui8 ", bytes: [0]),
            "CHIE": .init(type: "hex_", bytes: [0, 0]),
        ])
        #expect(found == .none)
    }

    @Test func noKeysMeansNoControl() {
        let found = chargeCapabilities([:])
        #expect(!found.canLimit && !found.canDischarge)
    }

    @Test func aSystemLimitOfFullIsNoLimit() {
        #expect(ChargeCapabilities.systemLimit(fromCHLT: [100, 0, 5]) == nil)
        #expect(ChargeCapabilities.systemLimit(fromCHLT: [0x5A, 1, 5]) == 90)
        #expect(ChargeCapabilities.systemLimit(fromCHLT: []) == nil)
    }
}

struct ChargeEngineTests {
    private var settings: ChargingSettings = {
        var settings = ChargingSettings()
        settings.isEnabled = true
        return settings
    }()

    private let pausable = chargeCapabilities(newerChargeKeys)
    private let adapterOnly = chargeCapabilities(ThisMac.keys)
    private let paused = ChargeOutput(allowsCharging: false, adapterOn: true)
    private let onBattery = ChargeOutput(allowsCharging: true, adapterOn: false)

    private func input(
        _ percent: Int?,
        plugged: Bool = true,
        celsius: Double? = 30,
        settings: ChargingSettings? = nil,
        capabilities: ChargeCapabilities? = nil
    ) -> ChargeInput {
        ChargeInput(
            percent: percent,
            isPluggedIn: plugged,
            celsius: celsius,
            settings: settings ?? self.settings,
            capabilities: capabilities ?? pausable
        )
    }

    @Test func offLeavesChargingAlone() {
        var engine = ChargeEngine()
        var off = settings
        off.isEnabled = false
        #expect(engine.step(input(95, settings: off)) == .normal)
        #expect(engine.activity == .idle)
    }

    @Test func aMacWithoutSwitchesIsLeftAlone() {
        var engine = ChargeEngine()
        #expect(engine.step(input(95, capabilities: ChargeCapabilities.none)) == .normal)
        #expect(engine.activity == .idle)
    }

    @Test func noReadingMeansNoChange() {
        var engine = ChargeEngine()
        #expect(engine.step(input(nil)) == .normal)
    }

    @Test func chargesUpToTheLimitThenPauses() {
        var engine = ChargeEngine()
        #expect(engine.step(input(70)) == .normal)
        #expect(engine.activity == .charging(limit: 80))
        #expect(engine.step(input(80)) == paused)
        #expect(engine.activity == .holding(limit: 80))
    }

    @Test func withoutSailingChargingResumesOnePercentDown() {
        var engine = ChargeEngine()
        _ = engine.step(input(80))
        #expect(engine.step(input(79)) == .normal)
        #expect(engine.activity == .charging(limit: 80))
    }

    @Test func sailingDriftsDownBeforeCharging() {
        var engine = ChargeEngine()
        var sailing = settings
        sailing.isSailingEnabled = true
        sailing.sailingRange = 5
        _ = engine.step(input(80, settings: sailing))
        #expect(engine.step(input(78, settings: sailing)) == paused)
        #expect(engine.activity == .sailing(resume: 75))
        #expect(engine.step(input(76, settings: sailing)) == paused)
        #expect(engine.step(input(75, settings: sailing)) == .normal)
        #expect(engine.activity == .charging(limit: 80))
        // On the way back up there is no pause until the limit.
        #expect(engine.step(input(78, settings: sailing)) == .normal)
    }

    @Test func aboveTheLimitStaysPausedAndDoesNotDischarge() {
        var engine = ChargeEngine()
        #expect(engine.step(input(95)) == paused)
        #expect(engine.activity == .holding(limit: 80))
    }

    @Test func aLimitOfFullNeverPauses() {
        var engine = ChargeEngine()
        var full = settings
        full.limit = 100
        #expect(engine.step(input(100, settings: full)) == .normal)
    }

    @Test func withOnlyAnAdapterSwitchTheLimitRunsFromTheBattery() {
        var engine = ChargeEngine()
        #expect(engine.step(input(80, capabilities: adapterOnly)) == onBattery)
        #expect(engine.activity == .holding(limit: 80))
        // With the adapter off the Mac reports no power source; that must not end the hold.
        #expect(engine.step(input(80, plugged: false, capabilities: adapterOnly)) == onBattery)
        #expect(engine.step(input(79, plugged: false, capabilities: adapterOnly)) == .normal)
    }

    @Test func heatPausesChargingUntilTheBatteryCools() {
        var engine = ChargeEngine()
        var heat = settings
        heat.isHeatProtectionEnabled = true
        #expect(engine.step(input(50, celsius: 34, settings: heat)) == .normal)
        #expect(engine.step(input(50, celsius: 35, settings: heat)) == paused)
        #expect(engine.activity == .heatPaused(celsius: 35))
        #expect(engine.step(input(50, celsius: 34, settings: heat)) == paused)
        #expect(engine.step(input(50, celsius: nil, settings: heat)) == paused)
        #expect(engine.step(input(50, celsius: 33, settings: heat)) == .normal)
    }

    @Test func heatProtectionOffIgnoresHeat() {
        var engine = ChargeEngine()
        #expect(engine.step(input(50, celsius: 60)) == .normal)
    }

    @Test func heatOnAnAdapterOnlyMacStopsAtTheLowestLimit() {
        var engine = ChargeEngine()
        var heat = settings
        heat.isHeatProtectionEnabled = true
        #expect(engine.step(input(50, celsius: 40, settings: heat, capabilities: adapterOnly)) == onBattery)
        #expect(engine.step(input(20, celsius: 40, settings: heat, capabilities: adapterOnly)) == .normal)
    }

    @Test func topUpChargesToFullThenReturnsToTheLimit() {
        var engine = ChargeEngine()
        var topUp = settings
        topUp.isTopUpEnabled = true
        _ = engine.step(input(80, settings: topUp))
        engine.startTopUp()
        #expect(engine.step(input(80, settings: topUp)) == .normal)
        #expect(engine.activity == .toppingUp)
        #expect(engine.step(input(99, settings: topUp)) == .normal)
        #expect(engine.step(input(100, settings: topUp)) == paused)
        #expect(!engine.isToppingUp)
        #expect(engine.activity == .holding(limit: 80))
    }

    @Test func topUpEndsWhenMacOSSaysFull() {
        var engine = ChargeEngine()
        var topUp = settings
        topUp.isTopUpEnabled = true
        engine.startTopUp()
        var full = input(99, settings: topUp)
        full.isFull = true
        _ = engine.step(full)
        #expect(!engine.isToppingUp)
    }

    @Test func unpluggingEndsTopUpAndDischarge() {
        var engine = ChargeEngine()
        var both = settings
        both.isTopUpEnabled = true
        engine.startTopUp()
        #expect(engine.step(input(85, plugged: false, settings: both)) == .normal)
        #expect(!engine.isToppingUp)
        #expect(engine.step(input(85, settings: both)) == paused)
    }

    @Test func topUpNeedsItsSwitch() {
        var engine = ChargeEngine()
        _ = engine.step(input(80))
        engine.startTopUp()
        #expect(engine.step(input(80)) == paused)
        #expect(!engine.isToppingUp)
    }

    @Test func heatBeatsTopUp() {
        var engine = ChargeEngine()
        var both = settings
        both.isTopUpEnabled = true
        both.isHeatProtectionEnabled = true
        engine.startTopUp()
        #expect(engine.step(input(85, celsius: 40, settings: both)) == paused)
        #expect(engine.isToppingUp)
    }

    @Test func dischargeRunsFromTheBatteryDownToTheLimit() {
        var engine = ChargeEngine()
        var discharge = settings
        discharge.isDischargeEnabled = true
        engine.startDischarge()
        #expect(engine.step(input(90, settings: discharge)) == onBattery)
        #expect(engine.activity == .discharging(limit: 80))
        #expect(engine.step(input(81, plugged: false, settings: discharge)) == onBattery)
        #expect(engine.step(input(80, settings: discharge)) == paused)
        #expect(!engine.isDischarging)
        #expect(engine.activity == .holding(limit: 80))
    }

    @Test func dischargeNeedsAnAdapterSwitch() {
        var engine = ChargeEngine()
        var discharge = settings
        discharge.isDischargeEnabled = true
        engine.startDischarge()
        let chargeOnly = ChargeCapabilities(chargeSwitch: .chte)
        #expect(engine.step(input(90, settings: discharge, capabilities: chargeOnly)) == paused)
        #expect(!engine.isDischarging)
    }

    @Test func dischargeBelowTheLimitDoesNothing() {
        var engine = ChargeEngine()
        var discharge = settings
        discharge.isDischargeEnabled = true
        engine.startDischarge()
        #expect(engine.step(input(60, settings: discharge)) == .normal)
        #expect(!engine.isDischarging)
    }

    @Test func unpluggedIsLeftAlone() {
        var engine = ChargeEngine()
        #expect(engine.step(input(90, plugged: false)) == .normal)
        #expect(engine.activity == .idle)
    }

    @Test func sleepRestoresNormalChargingByDefault() {
        var engine = ChargeEngine()
        _ = engine.step(input(85))
        #expect(engine.willSleep(settings: settings, capabilities: pausable) == .normal)
        #expect(engine.activity == .idle)
    }

    @Test func sleepCanKeepAPausedCharge() {
        var engine = ChargeEngine()
        var keep = settings
        keep.keepsLimitDuringSleep = true
        _ = engine.step(input(85, settings: keep))
        #expect(engine.willSleep(settings: keep, capabilities: pausable) == paused)
    }

    @Test func sleepNeverKeepsTheAdapterOff() {
        var engine = ChargeEngine()
        var keep = settings
        keep.keepsLimitDuringSleep = true
        keep.isDischargeEnabled = true
        engine.startDischarge()
        _ = engine.step(input(90, settings: keep))
        #expect(engine.willSleep(settings: keep, capabilities: pausable) == .normal)
        #expect(!engine.isDischarging)

        var adapterEngine = ChargeEngine()
        _ = adapterEngine.step(input(85, settings: keep, capabilities: adapterOnly))
        #expect(adapterEngine.willSleep(settings: keep, capabilities: adapterOnly) == .normal)
    }

    @Test func turningTheLimitOffRestoresNormalCharging() {
        var engine = ChargeEngine()
        _ = engine.step(input(85))
        var off = settings
        off.isEnabled = false
        #expect(engine.step(input(85, settings: off)) == .normal)
        #expect(engine.activity == .idle)
    }
}

struct ChargeStatusTests {
    /// `ioreg -rn AppleSmartBattery` on this Mac, held at 80 % by macOS's own limit.
    private let heldSmart: [String: Any] = [
        "ExternalConnected": true,
        "ChargerData": ["NotChargingReason": 16_777_216, "SlowChargingReason": 0, "IsCharging": 0],
        "Temperature": 3050,
    ]

    /// The power source description at the same moment.
    private let heldSource: [String: Any] = [
        "Current Capacity": 80, "Max Capacity": 100, "Is Charging": false, "Is Charged": false,
        "Power Source State": "AC Power", "Time to Full Charge": 0,
    ]

    @Test func readsTheChargerReasonFromTheRegistry() {
        let battery = BatteryReader.parse(heldSource, smart: heldSmart)
        #expect(battery.notChargingReason == 16_777_216)
        #expect(battery.isAdapterConnected == true)
        #expect(battery.isCharged == false)
        #expect(battery.percent == 80)
    }

    @Test func macOSLimitIsNamed() {
        let battery = BatteryReader.parse(heldSource, smart: heldSmart)
        #expect(ChargeStatus.classify(battery: battery, systemLimit: 80) == .heldBySystem(limit: 80))
    }

    @Test func aHoldWithoutALimitWillFinishLater() {
        let battery = BatteryReader.parse(heldSource, smart: heldSmart)
        #expect(ChargeStatus.classify(battery: battery) == .systemWillFinishLater)
        // A limit above today's charge is not what holds it.
        #expect(ChargeStatus.classify(battery: battery, systemLimit: 90) == .systemWillFinishLater)
    }

    @Test func glassWorkKnowsWhyItPaused() {
        let battery = BatteryReader.parse(heldSource, smart: heldSmart)
        #expect(ChargeStatus.classify(battery: battery, activity: .holding(limit: 80)) == .heldAtLimit(80))
        #expect(ChargeStatus.classify(battery: battery, activity: .sailing(resume: 75)) == .sailing(resume: 75))
        #expect(ChargeStatus.classify(battery: battery, activity: .heatPaused(celsius: 35)) == .heatPaused(celsius: 35))
        #expect(ChargeStatus.classify(battery: battery, activity: .discharging(limit: 80)) == .discharging(limit: 80))
    }

    @Test func charging() {
        var smart = heldSmart
        smart["ChargerData"] = ["NotChargingReason": 0, "IsCharging": 1]
        var source = heldSource
        source["Is Charging"] = true
        source["Current Capacity"] = 55
        let battery = BatteryReader.parse(source, smart: smart)
        #expect(ChargeStatus.classify(battery: battery) == .charging)
        #expect(ChargeStatus.classify(battery: battery, activity: .charging(limit: 80)) == .charging)
        #expect(ChargeStatus.classify(battery: battery, activity: .toppingUp) == .toppingUp)
    }

    @Test func noAdapter() {
        let smart: [String: Any] = ["ExternalConnected": false, "ChargerData": ["NotChargingReason": 128]]
        let source: [String: Any] = [
            "Current Capacity": 64, "Max Capacity": 100, "Is Charging": false, "Power Source State": "Battery Power",
        ]
        #expect(ChargeStatus.classify(battery: BatteryReader.parse(source, smart: smart)) == .onBattery)
    }

    @Test func full() {
        var source = heldSource
        source["Current Capacity"] = 100
        source["Is Charged"] = true
        let smart: [String: Any] = ["ExternalConnected": true, "ChargerData": ["NotChargingReason": 0]]
        #expect(ChargeStatus.classify(battery: BatteryReader.parse(source, smart: smart)) == .full)
    }

    @Test func anUnknownReasonIsJustNotCharging() {
        let smart: [String: Any] = ["ExternalConnected": true, "ChargerData": ["NotChargingReason": 4]]
        #expect(ChargeStatus.classify(battery: BatteryReader.parse(heldSource, smart: smart)) == .notCharging)
    }
}
