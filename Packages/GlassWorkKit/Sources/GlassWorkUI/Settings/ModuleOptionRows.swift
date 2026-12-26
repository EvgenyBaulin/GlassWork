import GlassWorkCore
import SwiftUI

/// The sections a module's table entries add to its Settings page. Rare options fold away under Advanced.
public struct ModuleOptionRows: View {
    private let module: ModuleID
    private let store: SettingsStore
    @State private var showsAdvanced: Bool
    @Environment(\.settingsHighlight) private var highlight

    /// The day the custom date format is shown with; fixed by tests.
    private let exampleDate: Date

    public init(module: ModuleID, store: SettingsStore) {
        self.init(module: module, store: store, showsAdvanced: false)
    }

    init(module: ModuleID, store: SettingsStore, showsAdvanced: Bool, exampleDate: Date = Date()) {
        self.module = module
        self.store = store
        self.exampleDate = exampleDate
        _showsAdvanced = State(initialValue: showsAdvanced)
    }

    public var body: some View {
        if HardwareDisplayOptions.modules.contains(module) {
            HardwareSettingsSection(module: module, store: store, showsAdvanced: showsAdvanced)
        } else {
            standardRows
        }
    }

    @ViewBuilder private var standardRows: some View {
        let rows = ModuleOptionSpec.rows(for: module).filter { row in
            guard module != .aiUsage, module != .todos, module != .worldClocks,
                  !DeveloperSettingsSection.modules.contains(module) else { return false }
            return !((module == .calendar && [ItemOption.calendarWindowHours, ItemOption.skipsAllDay].contains(row.key))
                || (module == .endsIn && row.key == ItemOption.includesAllDay))
        }
        let main = rows.filter { !$0.isAdvanced }
        let advanced = rows.filter(\.isAdvanced)
        if module == .keepAwake {
            keepAwakeRows(main)
        } else if !main.isEmpty {
            // No heading: "Settings" on a settings page says nothing.
            Section {
                ForEach(main) { OptionRow(spec: $0, store: store) }
            }
        }
        if module == .keepAwake {
            KeepAwakeAppsSection(store: store)
        }
        if !advanced.isEmpty {
            Section {
                DisclosureGroup(isExpanded: advancedIsOpen(advanced)) {
                    ForEach(advanced) { OptionRow(spec: $0, store: store) }
                    if usesCustomDate {
                        LabeledContent(loc("Example")) {
                            Text(
                                verbatim: DateItemText(options: store.settings.module(.date)?.options ?? [:])
                                    .text(for: exampleDate)
                            )
                        }
                    }
                } label: {
                    AdvancedLabel()
                }
            }
        }
    }
}

private extension ModuleOptionRows {
    /// The same two groups, with the same headings and order, as the Keep Awake page of Settings.
    @ViewBuilder
    func keepAwakeRows(_ rows: [ModuleOptionSpec]) -> some View {
        let order = [ItemOption.keepAwakeMinutes, ItemOption.letsDisplaySleep, ItemOption.keepAwakeBatteryFloor]
        Section(loc("How it works")) {
            ForEach(order.compactMap { key in rows.first { $0.key == key } }) { OptionRow(spec: $0, store: store) }
        }
        Section(loc("Turns on by itself")) {
            ForEach(rows.filter { !order.contains($0.key) }) { OptionRow(spec: $0, store: store) }
        }
    }

    /// A search result inside Advanced has to be seen, so it opens the section.
    func advancedIsOpen(_ rows: [ModuleOptionSpec]) -> Binding<Bool> {
        Binding(
            get: { showsAdvanced || usesCustomDate || rows.contains { $0.id == highlight } },
            set: { showsAdvanced = $0 }
        )
    }

    /// The pattern is what "Custom" means, so choosing it shows the field and what it writes.
    var usesCustomDate: Bool {
        module == .date
            && store.settings.module(.date)?.options[ItemOption.dateFigure] == DateFigure.custom.rawValue
    }
}

/// Which of the Weather places the sun is worked out for.
public struct SunPlaceSection: View {
    private let store: SettingsStore

    public init(store: SettingsStore) {
        self.store = store
    }

    private var choices: [WeatherPlace] {
        let weather = store.settings.weather
        let current = WeatherPlace(
            id: WeatherPlace.currentLocationID,
            name: loc("Current location"),
            country: "",
            latitude: 0,
            longitude: 0
        )
        return (weather.useCurrentLocation ? [current] : []) + weather.places
    }

    private var selection: Binding<Int> {
        Binding(
            get: {
                let saved = store.settings.module(.sunMoon)?.options[ItemOption.sunPlace].flatMap { Int($0) }
                return SunLocation.place(in: choices, chosen: saved)?.id ?? WeatherPlace.currentLocationID
            },
            set: { id in store.update { $0.update(.sunMoon) { $0.options[ItemOption.sunPlace] = String(id) } } }
        )
    }

    public var body: some View {
        Section(loc("Location")) {
            if choices.isEmpty {
                Text(loc("Add a city in Weather to see sunrise and sunset."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Picker(loc("Location"), selection: selection) {
                    ForEach(choices) { Text($0.name).tag($0.id) }
                }
            }
        }
    }
}

/// The Hub's rows, for the Menu Bar page.
public struct HubOptionRows: View {
    private let store: SettingsStore

    public init(store: SettingsStore) {
        self.store = store
    }

    public var body: some View {
        Section(loc("GlassWork list")) {
            ForEach(ModuleOptionSpec.hubOptions) { OptionRow(spec: $0, store: store) }
        }
    }
}

/// A picker of what this Mac has. A choice that is not connected now stays on the list, marked as such.
private struct LiveOptionPicker: View {
    let title: String
    let source: LiveOptionSource
    @Binding var value: String
    @State private var choices: [OptionChoice] = []

    private var isMissing: Bool {
        !value.isEmpty && !choices.contains { $0.value == value }
    }

    var body: some View {
        Picker(title, selection: $value) {
            Text(loc(String.LocalizationValue(source.automaticTitle))).tag("")
            ForEach(choices, id: \.value) { Text(verbatim: $0.title).tag($0.value) }
            if isMissing {
                Text(loc("\(value) (not connected)")).tag(value)
            }
        }
        .pickerStyle(.menu)
        .task { choices = source.choices() }
    }
}

/// One table entry as a control. Everything goes through `store.update`, so ⌘Z takes it back.
struct OptionRow: View {
    let spec: ModuleOptionSpec
    let store: SettingsStore
    @Environment(\.settingsHighlight) private var highlight

    private var value: Binding<String> {
        Binding(
            get: { spec.read(store.settings) },
            set: { new in store.update { spec.write(&$0, new) } }
        )
    }

    private var isOn: Binding<Bool> {
        Binding(get: { value.wrappedValue == "true" }, set: { value.wrappedValue = String($0) })
    }

    var body: some View {
        control
            .listRowBackground(highlight == spec.id ? Palette.yellow.opacity(0.18) : nil)
            .keyboardNavigationItem(spec.id, activate: activation)
    }

    private var activation: (() -> Void)? {
        if case .toggle = spec.kind { return { isOn.wrappedValue.toggle() } }
        return nil
    }

    @ViewBuilder
    private var control: some View {
        switch spec.kind {
        case .toggle:
            Toggle(spec.localizedTitle, isOn: isOn)
        case let .choice(choices):
            if isSegmented(choices) {
                picker(choices).pickerStyle(.segmented)
            } else {
                picker(choices).pickerStyle(.menu)
            }
        case let .live(source):
            LiveOptionPicker(title: spec.localizedTitle, source: source, value: value)
        case let .number(range, step, unit):
            LabeledContent(spec.localizedTitle) {
                HStack(spacing: 6) {
                    Text(verbatim: unitText(unit)).monospacedDigit()
                    Stepper("", value: number(range), in: range, step: step).labelsHidden()
                }
            }
        case let .text(placeholder):
            LabeledContent(spec.localizedTitle) {
                TextField("", text: value, prompt: Text(verbatim: placeholder))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 200)
            }
            // The border needs room, or the first row of a disclosure group cuts it.
            .padding(.vertical, 2)
        }
    }

    private func picker(_ choices: [OptionChoice]) -> some View {
        Picker(spec.localizedTitle, selection: value) {
            ForEach(choices, id: \.value) { choice in
                Text(loc(String.LocalizationValue(choice.title))).tag(choice.value)
            }
        }
    }

    /// Short lists read best side by side; anything longer would not fit the row.
    private func isSegmented(_ choices: [OptionChoice]) -> Bool {
        choices.count <= 3 && choices.allSatisfy { $0.title.count <= 12 }
    }

    private func number(_ range: ClosedRange<Int>) -> Binding<Int> {
        Binding(
            get: { min(max(Int(value.wrappedValue) ?? range.lowerBound, range.lowerBound), range.upperBound) },
            set: { value.wrappedValue = String($0) }
        )
    }

    private func unitText(_ unit: String) -> String {
        if unit == "characters" {
            return loc("\(Int(value.wrappedValue) ?? 0) characters")
        }
        let shown = unit == "min" || unit == "ms" ? loc(String.LocalizationValue(unit)) : unit
        return shown.isEmpty ? value.wrappedValue : "\(value.wrappedValue) \(shown)"
    }
}
