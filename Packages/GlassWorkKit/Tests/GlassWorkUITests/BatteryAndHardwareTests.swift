import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import Testing

@MainActor
struct BatteryAndHardwareTests {
    // MARK: Hardware availability

    @Test func aMacWithoutABatteryHidesBattery() {
        let desktop = HardwareAvailability(hasBattery: false)
        #expect(!ModuleID.battery.isAvailable(on: desktop))
        #expect(ModuleID.battery.isAvailable(on: .all))
        #expect(ModuleID.cpu.isAvailable(on: desktop))
    }

    @Test func aMacWithoutWiFiHidesWiFi() {
        let wired = HardwareAvailability(hasWiFi: false)
        #expect(!ModuleID.wifi.isAvailable(on: wired))
        #expect(ModuleID.wifi.isAvailable(on: .all))
        #expect(ModuleID.battery.isAvailable(on: wired))
    }

    @Test func aMacWithoutFansHidesFans() {
        #expect(!ModuleID.fans.isAvailable(on: HardwareAvailability(hasFans: false)))
        #expect(ModuleID.fans.isAvailable(on: .all))
    }

    // MARK: Tooltip

    private let since = Date(timeIntervalSince1970: 1_800_000_000)
    private let timeStyle = Date.FormatStyle(
        date: .omitted,
        time: .shortened,
        locale: Locale(identifier: "en_US"),
        timeZone: .gmt
    )

    @Test func tooltipShowsValueRangeAndStart() {
        let extremes = ItemTooltip.Extremes([0.04, 0.91, 0.23], since: since)
        let text = ItemTooltip.text(
            title: "CPU",
            figure: "23%",
            extremes: extremes,
            format: { Format.percent($0) },
            timeStyle: timeStyle
        )
        #expect(text == "CPU 23% · \(loc("min")) 4% · \(loc("max")) 91% \(loc("since \(since.formatted(timeStyle))"))")
        #expect(text.contains("min"))
        #expect(text.contains("4%") && text.contains("91%"))
    }

    @Test func tooltipWithoutHistoryKeepsContext() {
        #expect(ItemTooltip.Extremes([], since: nil) == nil)
        let text = ItemTooltip.text(
            title: "Network",
            figure: "↓ 1 MB/s",
            extremes: nil,
            format: { "\($0)" },
            secondLine: "↑ 2 KB/s",
            detail: "en0"
        )
        #expect(text == "Network ↓ 1 MB/s\n↑ 2 KB/s\nen0")
    }

    @Test func tooltipOfAFreshModuleUsesTheMonitorHistory() {
        let monitor = SystemMonitor()
        let renderer = MenuBarItemRenderer(module: .battery, style: .figure, numbers: .precise, monitor: monitor)
        // Battery has no metric, so there is no range, only the figure.
        #expect(renderer.tooltip().hasPrefix(ModuleID.battery.title))
        #expect(!renderer.tooltip().contains(loc("max")))
    }

    // MARK: Battery glyph

    @Test func batteryGlyphFollowsChargeAndPower() {
        func glyph(charging: Bool, onAC: Bool, charge: Double = 0.6) -> ItemGlyph? {
            let sample = BatterySample(charge: charge, isCharging: charging, isOnAC: onAC)
            return ItemContent.battery(sample, style: .compact, options: [:]).glyph
        }
        #expect(glyph(charging: false, onAC: false) == .battery(level: 0.6, state: .discharging))
        #expect(glyph(charging: true, onAC: true) == .battery(level: 0.6, state: .charging))
        #expect(glyph(charging: false, onAC: true, charge: 1) == .battery(level: 1, state: .pluggedIn))
        #expect(ItemContent.battery(nil, style: .compact, options: [:]).glyph == nil)
    }

    @Test func chargingTurnsTheItemGreenAndMakesRoomForTheBolt() throws {
        func content(charging: Bool, onAC: Bool) -> ItemContent {
            ItemContent.battery(
                BatterySample(charge: 0.6, isCharging: charging, isOnAC: onAC),
                style: .compact,
                options: [:]
            )
        }
        let charging = content(charging: true, onAC: true)
        let held = content(charging: false, onAC: true)
        let bolt = ChargingLook.boltGap + ChargingLook.boltWidth
        #expect(MenuBarItemView.width(charging, style: .figure) == MenuBarItemView.width(held, style: .figure) + bolt)
        // Without a figure the bolt stays inside the battery, so the item keeps its width.
        #expect(MenuBarItemView.width(charging, style: .symbol) == MenuBarItemView.width(held, style: .symbol))

        let renderer = MenuBarItemRenderer(
            module: .battery,
            style: .figure,
            numbers: .compact,
            monitor: SystemMonitor()
        )
        let size = CGSize(width: 80, height: 24)
        // Green cannot be a template image, which the bar would tint one colour; the held battery still is one.
        #expect(try #require(renderer.image(content: charging, size: size)).isTemplate == false)
        #expect(try #require(renderer.image(content: held, size: size)).isTemplate)
    }

    // MARK: Energy apps

    @Test func energyAppsAreTheBusiestThreeAtMediumOrHigh() {
        let apps = (0 ..< 8).map {
            AppUsage(id: "app\($0)", pid: Int32($0), name: "App \($0)", cpu: Double($0) * 10, memory: 0)
        } + [AppUsage(id: "idle", pid: 99, name: "Idle", cpu: 9.9, memory: 0)]
        let top = BatteryPanelContent.energyApps(apps)
        #expect(top.map(\.id) == ["app7", "app6", "app5"])
        #expect(BatteryPanelContent.energyApps([apps[0], apps[8]]).isEmpty)
        #expect(BatteryPanelContent.energyLevel(50) == "High")
        #expect(BatteryPanelContent.energyLevel(49.9) == "Medium")
        #expect(BatteryPanelContent.energyLevel(10) == "Medium")
        #expect(BatteryPanelContent.energyLevel(9.9) == nil)
    }

    @Test func pluggedInWithoutChargingSaysSoInsteadOfCalculating() {
        let held = BatterySample(charge: 0.8, isCharging: false, isOnAC: true)
        #expect(BatteryPanelContent.timeText(held) == "Not charging")
        #expect(BatteryPanelContent.caption(held) == "On power adapter")
        #expect(BatteryPanelContent.timeText(BatterySample(charge: 1, isCharging: false, isOnAC: true)) == "Charged")
        let charging = BatterySample(charge: 0.5, isCharging: true, isOnAC: true, minutesRemaining: 75)
        #expect(BatteryPanelContent.timeText(charging) == "1:15 to full")
        #expect(BatteryPanelContent.caption(charging) == "Charging")
        #expect(BatteryPanelContent
            .timeText(BatterySample(charge: 0.5, isCharging: false, isOnAC: false)) == "Calculating…")
    }

    @Test func healthReadsAsTheSystemSaysIt() {
        #expect(BatteryPanelContent.healthText(0.91) == "Normal · 91% capacity")
        #expect(BatteryPanelContent.healthText(0.72) == "Service recommended · 72% capacity")
    }
}

struct FanTooltipTests {
    @Test func curveTooltipNamesPresetSpeedsRangeAndCPU() {
        let text = ItemTooltip.fans(
            context: FanTooltipContext(mode: .curve, presetName: "Balanced"),
            average: 3400,
            eachFan: [3400, 3380],
            range: 2380 ... 3620,
            averageCPU: 62
        )
        let lines = text.split(separator: "\n").map(String.init)
        #expect(lines.count == 4)
        #expect(lines[0] == "Fans · \(loc("By temperature: Balanced"))")
        #expect(lines[1].contains("L 3400") && lines[1].contains("R 3380"))
        #expect(lines[2].contains("2380") && lines[2].contains("3620"))
        // The unit follows the machine's region, so compare with the formatter, not with a Celsius figure.
        #expect(lines[3].contains(Format.temperature(62)))
    }

    @Test func tooltipWithoutContextOrHistoryIsJustTheFigures() {
        let text = ItemTooltip.fans(context: nil, average: nil, eachFan: [], range: nil, averageCPU: nil)
        #expect(text == "Fans\n—")
        let max = FanTooltipContext(mode: .max, presetName: "Balanced")
        #expect(ItemTooltip.fans(context: max, average: 5800, eachFan: [5800], range: nil, averageCPU: nil)
            .hasPrefix("Fans · \(loc("Max"))"))
    }
}
