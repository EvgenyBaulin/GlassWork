import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import Testing

@MainActor
struct HardwareSettingsRoutingTests {
    @Test func everyHardwareGalleryDetailOpensTheSharedSettingsSection() {
        let mapping: [WidgetKind: ModuleID] = [
            .activity: .overview, .battery: .battery, .macHealth: .memory, .storage: .disk,
            .temperature: .sensors, .topApps: .cpu, .network: .network, .devices: .deviceBatteries,
            .diskActivity: .disk, .fans: .fans,
        ]
        for (kind, module) in mapping {
            #expect(kind.hasWidgetOptions)
            #expect(kind.sharedSettingsModule == module)
            #expect(HardwareDisplayOptions.modules.contains(module))
        }
    }

    @Test func aChosenGraphSpanStaysStoredAndResetKeepsUnknownValues() throws {
        var settings = AppSettings()
        let time = try #require(ModuleOptionSpec.rows(for: .battery).first { $0.key == ItemOption.showsBatteryTime })
        time.write(&settings, "false")
        time.write(&settings, "true")
        #expect(settings.module(.battery)?.options[ItemOption.showsBatteryTime] == nil)
        time.write(&settings, "false")
        let graph = try #require(ModuleOptionSpec.rows(for: .network).first { $0.key == ItemOption.graphMinutes })
        graph.write(&settings, "5")
        graph.write(&settings, "1")
        #expect(settings.module(.network)?.options[ItemOption.graphMinutes] == "1")
        settings.update(.battery) { $0.options["futureDisplay"] = "keep" }
        settings.update(.battery) { $0.options = HardwareDisplayOptions.resetting($0.options) }
        #expect(settings.module(.battery)?.options[ItemOption.showsBatteryTime] == nil)
        #expect(settings.module(.battery)?.options["futureDisplay"] == "keep")
    }
}
