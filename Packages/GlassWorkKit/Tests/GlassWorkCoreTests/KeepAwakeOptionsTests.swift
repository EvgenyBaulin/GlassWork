@testable import GlassWorkCore
import Testing

struct KeepAwakeOptionsTests {
    @Test func aDefaultValueIsNotStored() {
        var options = [ItemOption.keepAwakeMinutes: "60"]
        options.setOption(ItemOption.keepAwakeMinutes, to: "0", default: "0")
        #expect(options.isEmpty)
    }

    @Test func anotherValueIsStoredAndRead() {
        var options: [String: String] = [:]
        options.setOption(ItemOption.keepAwakeBatteryFloor, to: "30", default: "20")
        options.setFlag(ItemOption.keepAwakeOnPower, to: true, default: false)
        let rule = KeepAwakeRule(options: options)
        #expect(rule.batteryFloor == 30)
        #expect(rule.triggers.enabled == [.power])
    }

    @Test func aFlagBackAtItsDefaultIsRemoved() {
        var options: [String: String] = [:]
        options.setFlag(ItemOption.letsDisplaySleep, to: true, default: false)
        #expect(options.flag(ItemOption.letsDisplaySleep, default: false))
        options.setFlag(ItemOption.letsDisplaySleep, to: false, default: false)
        #expect(options[ItemOption.letsDisplaySleep] == nil)
    }

    @Test(arguments: KeepAwakeTrigger.allCases)
    func aTriggerSwitchWritesOnlyItsOwnOption(trigger: KeepAwakeTrigger) {
        var options = ["presets": "15"]
        options.setTrigger(trigger, isOn: true)
        #expect(options == ["presets": "15", trigger.optionKey: "true"])
        #expect(KeepAwakeTriggers(options: options).enabled == [trigger])
        options.setTrigger(trigger, isOn: false)
        #expect(options == ["presets": "15"])
    }

    @Test func theDefaultsAreAmongTheChoices() {
        let rule = KeepAwakeRule()
        #expect(rule.durationChoices.contains(rule.minutes))
        #expect(KeepAwakeRule.batteryFloorChoices.contains(rule.batteryFloor))
    }
}
