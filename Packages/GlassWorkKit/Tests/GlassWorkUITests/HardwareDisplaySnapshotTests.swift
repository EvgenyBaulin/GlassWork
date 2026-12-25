import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct HardwareDisplaySnapshotTests {
    nonisolated static let modules: [ModuleID] = [
        .overview,
        .cpu,
        .memory,
        .disk,
        .network,
        .gpu,
        .sensors,
        .fans,
        .battery,
        .deviceBatteries,
    ]
    nonisolated static let kinds: [WidgetKind] = [
        .activity,
        .battery,
        .macHealth,
        .storage,
        .temperature,
        .topApps,
        .network,
        .devices,
        .diskActivity,
        .fans,
    ]

    func settings(module: ModuleID, dark: Bool, russian: Bool, empty: Bool = false) throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = SettingsFile(url: directory.appending(path: "settings.json"))
        var settings = AppSettings()
        for module in Self.modules {
            settings.update(module) { $0.options = HardwareDisplaySamples.options[module.rawValue] ?? [:] }
        }
        if empty { settings.update(.deviceBatteries) { $0.options = [:] } }
        try file.save(settings)
        let store = SettingsStore(file: file)
        let sample = HardwareDisplaySamples.snapshot
        AppLocalization.$override.withValue(russian ? .russian : .english) {
            let content = HardwareSettingsSection(
                module: module, store: store, sensors: sample.sensors,
                devices: empty ? [] : sample.instanceData?.hardware?.devices ?? [], showsAdvanced: true
            )
            snapshotPanel(
                // Small switches make the sensor page measure differently from run to run, so its height is fixed.
                content.padding(20).frame(width: 720).frame(height: module == .sensors ? 818 : nil, alignment: .top)
                    .environment(\.locale, Locale(identifier: russian ? "ru_RU" : "en_US")),
                name: "\(module.rawValue)-\(empty ? "empty" : "configured")-\(russian ? "ru" : "en")",
                dark: dark, testName: "settings"
            )
        }
    }

    func widget(kind: WidgetKind, dark: Bool, russian: Bool) {
        var selection = WidgetInstanceSelection()
        selection.hardware.sensorID = "sensor:Tg01"
        selection.hardware.volumeID = "external"
        selection.hardware.interfaceID = "en5"
        selection.hardware.deviceIDs = ["keyboard", "headphones"]
        selection.hardware.graphMinutes = 5
        selection.hardware.ranking = .memory
        selection.hardware.count = 3
        let previousUnit = Format.temperatureUnit
        Format.temperatureUnit = .fahrenheit
        defer { Format.temperatureUnit = previousUnit }
        let source = HardwareDisplaySamples.snapshot
        let snapshot = selection.project(source, at: source.date, kind: kind)
        let size: WidgetSize = [.topApps, .devices, .fans, .macHealth].contains(kind) ? .large : .medium
        AppLocalization.$override.withValue(russian ? .russian : .english) {
            widgetSnapshot(
                WidgetFace(kind: kind, size: size, snapshot: snapshot, now: source.date)
                    .environment(\.locale, Locale(identifier: russian ? "ru_RU" : "en_US")),
                size: size, dark: dark,
                named: "\(kind.rawValue)-configured-\(russian ? "ru" : "en")-\(dark ? "dark" : "light")",
                testName: "widgets"
            )
        }
    }

    @Test(arguments: modules, [true, false])
    func sections(module: ModuleID, dark: Bool) throws { try settings(module: module, dark: dark, russian: false) }

    @Test(arguments: kinds, [true, false])
    func widgets(kind: WidgetKind, dark: Bool) { widget(kind: kind, dark: dark, russian: false) }

    @Test(arguments: [true, false])
    func noAccessories(dark: Bool) throws { try settings(
        module: .deviceBatteries,
        dark: dark,
        russian: false,
        empty: true
    ) }
}

@MainActor
@Suite(
    .serialized,
    .enabled(if: AppLocalization.available.contains("ru")),
    .enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil)
)
struct HardwareDisplayRussianSnapshotTests {
    @Test(arguments: HardwareDisplaySnapshotTests.modules, [true, false])
    func sections(module: ModuleID, dark: Bool) throws {
        try HardwareDisplaySnapshotTests().settings(module: module, dark: dark, russian: true)
    }

    @Test(arguments: HardwareDisplaySnapshotTests.kinds, [true, false])
    func widgets(kind: WidgetKind, dark: Bool) {
        HardwareDisplaySnapshotTests().widget(kind: kind, dark: dark, russian: true)
    }

    @Test(arguments: [true, false])
    func noAccessories(dark: Bool) throws {
        try HardwareDisplaySnapshotTests().settings(module: .deviceBatteries, dark: dark, russian: true, empty: true)
    }
}
