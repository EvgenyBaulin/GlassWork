import GlassWorkCore
import SwiftUI

/// The same hardware settings content is used by module options, gallery details and Dock cards.
public struct HardwareSettingsSection: View {
    /// `form`: top-level sections of a grouped `Form`, as on a module page. `cards`: the cards of a settings sheet.
    public enum Layout: Sendable { case form, cards }

    let module: ModuleID
    let store: SettingsStore
    let sensors: SensorSample?
    let devices: [DeviceBattery]
    let layout: Layout
    @State private var showsAdvanced: Bool
    @Environment(\.settingsHighlight) private var highlight

    public init(
        module: ModuleID, store: SettingsStore, sensors: SensorSample? = nil,
        devices: [DeviceBattery] = [], showsAdvanced: Bool = false, layout: Layout = .form
    ) {
        self.layout = layout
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
        if layout == .cards {
            VStack(alignment: .leading, spacing: 14) {
                caption(scopeNote)
                groups
            }
        } else {
            groups
        }
    }

    private var scopeNote: String {
        loc("These choices apply to all views. Edit a desktop widget to override its sources.")
    }

    private var processesNote: String? {
        guard module == .cpu, options.flag(ItemOption.topAppsProcesses, default: false) else { return nil }
        return loc("Individual processes show current readings; averaging applies to apps with their helpers.")
    }

    @ViewBuilder private var groups: some View {
        if !shownRows.isEmpty {
            group(loc("What to show")) { rows(shownRows) }
        }
        if !sourceRows.isEmpty || [.deviceBatteries, .sensors].contains(module) {
            group(loc("Source")) { dataContent }
        }
        // The graph's period is not a source, so it has a heading of its own.
        if !graphRows.isEmpty {
            group(loc("Graph")) { rows(graphRows) }
        }
        if module == .sensors {
            group(loc("Sensors to show")) { sensorGroupRows }
        }
        if !appearanceRows.isEmpty {
            group(loc("Appearance")) { rows(appearanceRows) }
        }
        if layout == .cards {
            AdvancedSettings(isExpanded: advancedIsOpen) { advancedContent }
        } else {
            // The note about all views closes the page: a caption alone would get a card of its own.
            Section {
                DisclosureGroup(isExpanded: advancedIsOpen) {
                    advancedContent
                } label: {
                    AdvancedLabel()
                }
            } footer: {
                caption(scopeNote)
            }
        }
    }

    /// A search result inside Advanced has to be seen, so it opens the section.
    private var advancedIsOpen: Binding<Bool> {
        Binding(
            get: { showsAdvanced || specs.contains { $0.isAdvanced && $0.id == highlight } },
            set: { showsAdvanced = $0 }
        )
    }

    @ViewBuilder private func group(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        if layout == .cards {
            SettingsGroup(title, content: content)
        } else {
            Section(title) { content() }
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
    }

    /// A form draws its own separators, and a divider there would be a row.
    @ViewBuilder private var divider: some View {
        if layout == .cards { SettingsDivider() }
    }

    private var shownRows: [ModuleOptionSpec] {
        specs.filter { !$0.isAdvanced && !dataKeys.contains($0.key) && !appearanceKeys.contains($0.key) }
    }

    private var dataRows: [ModuleOptionSpec] { specs.filter { !$0.isAdvanced && dataKeys.contains($0.key) } }

    private var graphRows: [ModuleOptionSpec] { dataRows.filter { $0.key == ItemOption.graphMinutes } }

    private var sourceRows: [ModuleOptionSpec] { dataRows.filter { $0.key != ItemOption.graphMinutes } }

    private var appearanceRows: [ModuleOptionSpec] {
        specs.filter { !$0.isAdvanced && appearanceKeys.contains($0.key) }
    }

    @ViewBuilder private var dataContent: some View {
        rows(sourceRows)
        if module == .sensors {
            if !sourceRows.isEmpty { divider }
            sensorChoice
        }
        if module == .deviceBatteries { accessoryChoices }
    }

    @ViewBuilder private var appLists: some View {
        SettingsRow(
            loc("Excluded apps or processes"),
            caption: loc("Exact name or bundle identifier; one per line.")
        ) {
            listField(ItemOption.excludedTopApps)
        }
        divider
        SettingsRow(
            loc("Pinned apps or processes"),
            caption: loc("One per line, in display order. Exclusions take priority.")
        ) {
            listField(ItemOption.pinnedTopApps)
        }
    }

    /// A field of one name per line. The border keeps an empty one visible inside a grouped form.
    private func listField(_ key: String) -> some View {
        TextField("", text: text(key), axis: .vertical).textFieldStyle(.roundedBorder).labelsHidden()
            .frame(maxWidth: 250)
    }

    /// The two kinds of processor core, which the top list shows as one "CPU" switch.
    private static let coreGroups: [SensorGroup] = [.cpuPerformance, .cpuEfficiency]

    @ViewBuilder private var sensorGroupRows: some View {
        sensorRow(loc("CPU"), Self.coreGroups)
        ForEach(SensorGroup.allCases.filter { !Self.coreGroups.contains($0) }, id: \.self) { group in
            divider
            sensorRow(group.title, [group])
        }
    }

    private func sensorRow(_ title: String, _ groups: [SensorGroup]) -> some View {
        SettingsRow(title) {
            Toggle(title, isOn: Binding(
                get: { groups.contains { SensorGroupOptions(options: options).shows($0) } },
                set: { shown in store.update { settings in
                    settings.update(module) { row in
                        for group in groups { SensorGroupOptions.set(group, isShown: shown, in: &row.options) }
                    }
                } }
            )).labelsHidden().toggleStyle(.switch)
                // Same size as the form's own switches; the card sheet keeps its larger ones.
                .controlSize(layout == .cards ? .small : .mini)
        }
    }

    @ViewBuilder private var advancedContent: some View {
        rows(specs.filter(\.isAdvanced))
        if module == .sensors {
            ForEach(Self.coreGroups, id: \.self) { sensorRow($0.title, [$0]) }
        }
        if module == .deviceBatteries {
            note(loc("Disconnected accessories show their last reading from this session."))
        }
        if module == .cpu {
            appLists
            if let processesNote { note(processesNote) }
            note(loc("CPU is measured per core; normalization divides it by the logical core count."))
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
        }
        // A form centres a lone button; it lines up with the rows like the rest.
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
    }

    private func note(_ text: String) -> some View {
        caption(text).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6)
    }

    private func rows(_ rows: [ModuleOptionSpec]) -> some View {
        ForEach(rows) { spec in
            OptionRow(spec: spec, store: store).padding(.vertical, layout == .cards ? 7 : 0)
            if spec.id != rows.last?.id { divider }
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
            if device.id != catalog.first?.id || !sourceRows.isEmpty { divider }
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
