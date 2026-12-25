import GlassWorkCore
import SwiftUI

/// The same hardware settings content is used by module options, gallery details and Dock cards.
public struct HardwareSettingsSection: View {
    let module: ModuleID
    let store: SettingsStore
    let sensors: SensorSample?
    let devices: [DeviceBattery]
    @State private var showsAdvanced: Bool
    @Environment(\.settingsHighlight) private var highlight

    public init(
        module: ModuleID, store: SettingsStore, sensors: SensorSample? = nil,
        devices: [DeviceBattery] = [], showsAdvanced: Bool = false
    ) {
        self.module = module
        self.store = store
        self.sensors = sensors
        self.devices = devices
        _showsAdvanced = State(initialValue: showsAdvanced)
    }

    private var options: [String: String] { store.settings.module(module)?.options ?? [:] }
    private var specs: [ModuleOptionSpec] { ModuleOptionSpec.rows(for: module) }
    private var dataKeys: Set<String> {
        [
            ItemOption.graphMinutes,
            ItemOption.networkInterface,
            ItemOption.gpuName,
            ItemOption.volumePath,
            ItemOption.topAppsAverage,
            ItemOption.topAppsProcesses,
            ItemOption.appsHistoryMinutes,
        ]
    }

    private var appearanceKeys: Set<String> {
        [
            ItemOption.temperatureUnit,
            ItemOption.rateUnit,
            ItemOption.memoryFigure,
            ItemOption.diskFigure,
            ItemOption.batteryFigure,
            ItemOption.colorsByPressure,
            ItemOption.showsSensorKeys,
        ]
    }

    private var catalog: [HardwareWidgetChoice] {
        let saved = (options[ItemOption.seenDeviceIDs] ?? "").split(separator: "\n").map(String.init)
        let ids = saved + DeviceSelection(options: options).seen.filter { name in
            !saved.contains { options[ItemOption.deviceNamePrefix + $0] == name }
        } + devices.map(\.id)
        var seen = Set<String>()
        return ids.filter { seen.insert($0).inserted }.map { id in
            HardwareWidgetChoice(
                id: id,
                name: devices.first { $0.id == id }?.name ?? options[ItemOption.deviceNamePrefix + id] ?? id
            )
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(loc("These choices apply to all views. Edit a desktop widget to override its sources."))
                .font(.caption).foregroundStyle(.secondary)
            if !shownRows.isEmpty {
                SettingsGroup(loc("What to show")) { rows(shownRows) }
            }
            if !dataRows.isEmpty || [.sensors, .deviceBatteries, .cpu].contains(module) {
                SettingsGroup(loc("Data")) { dataContent }
            }
            if module == .cpu, options.flag(ItemOption.topAppsProcesses, default: false) {
                Text(loc("Individual processes show current readings; averaging applies to apps with their helpers."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !appearanceRows.isEmpty || module == .sensors {
                SettingsGroup(loc("Appearance")) { appearanceContent }
            }
            SettingsGroup(loc("Advanced")) {
                DisclosureGroup(isExpanded: Binding(
                    get: { showsAdvanced || specs.contains { $0.isAdvanced && $0.id == highlight } },
                    set: { showsAdvanced = $0 }
                )) {
                    VStack(alignment: .leading, spacing: 0) { advancedContent }
                        .frame(maxWidth: .infinity, alignment: .leading)
                } label: { Text(loc("More options")) }
                    .padding(.vertical, 8)
            }
        }
    }

    private var shownRows: [ModuleOptionSpec] {
        specs.filter { !$0.isAdvanced && !dataKeys.contains($0.key) && !appearanceKeys.contains($0.key) }
    }

    private var dataRows: [ModuleOptionSpec] { specs.filter { !$0.isAdvanced && dataKeys.contains($0.key) } }

    private var appearanceRows: [ModuleOptionSpec] {
        specs.filter { !$0.isAdvanced && appearanceKeys.contains($0.key) }
    }

    @ViewBuilder private var dataContent: some View {
        rows(dataRows)
        if module == .sensors {
            if !dataRows.isEmpty { SettingsDivider() }
            sensorChoice
        }
        if module == .deviceBatteries { accessoryChoices }
        if module == .cpu {
            if !dataRows.isEmpty { SettingsDivider() }
            SettingsRow(
                loc("Excluded apps or processes"),
                caption: loc("Exact name or bundle identifier; one per line.")
            ) {
                listField(ItemOption.excludedTopApps)
            }
            SettingsDivider()
            SettingsRow(
                loc("Pinned apps or processes"),
                caption: loc("One per line, in display order. Exclusions take priority.")
            ) {
                listField(ItemOption.pinnedTopApps)
            }
        }
    }

    /// A field of one name per line. The border keeps an empty one visible inside a grouped form.
    private func listField(_ key: String) -> some View {
        TextField("", text: text(key), axis: .vertical).textFieldStyle(.roundedBorder).labelsHidden()
            .frame(maxWidth: 250)
    }

    @ViewBuilder private var appearanceContent: some View {
        rows(appearanceRows)
        if module == .sensors {
            ForEach(SensorGroup.allCases, id: \.self) { group in
                if group != SensorGroup.allCases.first || !appearanceRows.isEmpty { SettingsDivider() }
                SettingsRow(group.title) {
                    Toggle(group.title, isOn: Binding(
                        get: { SensorGroupOptions(options: options).shows(group) },
                        set: { shown in store.update { settings in
                            settings.update(module) { SensorGroupOptions.set(group, isShown: shown, in: &$0.options) }
                        } }
                    )).labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
            }
        }
    }

    @ViewBuilder private var advancedContent: some View {
        rows(specs.filter(\.isAdvanced))
        if module == .deviceBatteries {
            Text(loc("Disconnected accessories show their last reading from this session."))
                .font(.caption).foregroundStyle(.secondary).padding(.vertical, 6)
        }
        if module == .cpu {
            Text(loc("CPU is measured per core; normalization divides it by the logical core count."))
                .font(.caption).foregroundStyle(.secondary).padding(.vertical, 6)
        }
        Button(loc("Reset display settings")) {
            let keys = Set(specs.map(\.key)).union([
                "sensor", ItemOption.hiddenSensorGroups, ItemOption.showsUnknownSensors,
                ItemOption.excludedDevices, ItemOption.deviceOrder, ItemOption.excludedTopApps,
                ItemOption.pinnedTopApps,
            ])
            store.update { settings in settings.update(module) { row in
                row.options = HardwareDisplayOptions.resetting(row.options, additionalKeys: keys)
            } }
        }.padding(.vertical, 8)
    }

    private func rows(_ rows: [ModuleOptionSpec]) -> some View {
        ForEach(rows) { spec in
            OptionRow(spec: spec, store: store).padding(.vertical, 7)
            if spec.id != rows.last?.id { SettingsDivider() }
        }
    }

    private func text(_ key: String, fallback: String = "") -> Binding<String> {
        Binding(get: { options[key] ?? fallback }, set: { value in
            store.update { $0.update(module) { $0.options[key] = value } }
        })
    }

    private var sensorChoice: some View {
        SettingsRow(loc("Temperature source")) {
            Picker(loc("Temperature source"), selection: text("sensor", fallback: "avgCPU")) {
                Text(loc("avg CPU")).tag("avgCPU")
                Text(loc("Hottest CPU")).tag("maxCPU")
                Text(loc("avg GPU")).tag("avgGPU")
                Text(loc("avg SoC")).tag("avgSoC")
                ForEach(sensors?.readings ?? []) { reading in
                    Text(verbatim: reading.key).tag(SensorChoice.sensor(reading.key).rawValue)
                }
                if let raw = options["sensor"], let choice = SensorChoice(rawValue: raw),
                   case let .sensor(key) = choice,
                   sensors?.readings.contains(where: { $0.key == key }) != true
                {
                    Text(loc("\(key) (not connected)")).tag(raw)
                }
            }.labelsHidden()
        }
    }

    @ViewBuilder private var accessoryChoices: some View {
        if catalog.isEmpty {
            Text(loc("Devices appear here once they have been connected. All are included until then."))
                .font(.caption).foregroundStyle(.secondary).padding(.vertical, 8)
        }
        ForEach(catalog, id: \.id) { device in
            if device.id != catalog.first?.id || !dataRows.isEmpty { SettingsDivider() }
            SettingsRow(device.name) {
                warningStepper(for: device.id)
                let selection = DeviceSelection(options: options)
                Toggle(device.name, isOn: Binding(
                    get: { selection.includes(device.id) && selection.includes(device.name) },
                    set: { included in
                        store.update { $0.update(module) { row in
                            var current = DeviceSelection(options: row.options)
                            row.options[ItemOption.excludedDevices] = current.stored(
                                after: device.name,
                                isIncluded: true
                            )
                            current = DeviceSelection(options: row.options)
                            row.options[ItemOption.excludedDevices] = current.stored(
                                after: device.id,
                                isIncluded: included
                            )
                        } }
                    }
                )).labelsHidden().toggleStyle(.checkbox)
                Button { move(device.id, offset: -1) } label: { Image(systemName: "chevron.up") }
                    .help(loc("Move up"))
                Button { move(device.id, offset: 1) } label: { Image(systemName: "chevron.down") }
                    .help(loc("Move down"))
            }
        }
    }

    /// The accessory's own warning level; until it is set, it follows the module's one.
    private func warningStepper(for id: String) -> some View {
        let key = ItemOption.deviceWarningPrefix + id
        let level = options.number(key, default: options.number(ItemOption.warnBelow, default: 20))
        return Stepper(value: Binding(
            get: { level },
            set: { value in store.update { $0.update(module) { $0.options[key] = String(value) } } }
        ), in: 0 ... 100) {
            Text(verbatim: "\(level)%").monospacedDigit().foregroundStyle(.secondary)
        }
        .help(loc("Warn below"))
        .accessibilityLabel(loc("Warn below"))
    }

    private func move(_ id: String, offset: Int) {
        let saved = (options[ItemOption.deviceOrder] ?? "").split(separator: "\n").map(String.init)
        var order = saved.filter { id in catalog.contains { $0.id == id } }
        order += catalog.map(\.id).filter { !order.contains($0) }
        guard let index = order.firstIndex(of: id) else { return }
        let next = min(max(0, index + offset), order.count - 1)
        order.swapAt(index, next)
        store.update { $0.update(module) { $0.options[ItemOption.deviceOrder] = order.joined(separator: "\n") } }
    }
}
