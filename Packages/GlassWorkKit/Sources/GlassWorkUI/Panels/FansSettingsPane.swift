import GlassWorkCore
import SwiftUI

public extension SensorChoice {
    var title: String {
        switch self {
        case .averageCPU: loc("avg CPU")
        case .hottestCPU: loc("max CPU core")
        case .averageGPU: loc("avg GPU")
        case .averageSoC: loc("avg SoC")
        case let .sensor(key): key
        }
    }

    /// The word in front of the figure in the menu bar.
    var menuPrefix: String {
        switch self {
        case .averageCPU: loc("avg")
        case .hottestCPU: loc("max")
        case .averageGPU: loc("GPU avg")
        case .averageSoC: loc("SoC avg")
        case let .sensor(key): key
        }
    }
}

/// Settings › Fans: helper and safety on one tab, the curve editor on the other.
public struct FansSettingsPane: View {
    private enum Tab {
        case control, curves
    }

    private let control: FanControlModel
    private let sample: SensorSample?
    private let isOnAC: Bool
    @State private var tab: Tab

    public init(control: FanControlModel, sample: SensorSample?, isOnAC: Bool, showsCurves: Bool = false) {
        self.control = control
        self.sample = sample
        self.isOnAC = isOnAC
        _tab = State(initialValue: showsCurves ? .curves : .control)
    }

    public var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                Text(loc("Control")).tag(Tab.control)
                Text(loc("My modes")).tag(Tab.curves)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 220)
            .padding(.top, 14)
            switch tab {
            case .control: FanControlForm(control: control)
            case .curves: FanCurvesForm(control: control, sample: sample, isOnAC: isOnAC)
            }
        }
        .onAppear { control.refreshHelperState() }
    }
}

/// Helper status, the launch mode and what is always guaranteed.
struct FanControlForm: View {
    let control: FanControlModel
    @State private var confirmsUninstall = false

    private var isEnabled: Binding<Bool> {
        Binding(
            get: { control.canControl },
            set: { value in
                if value, control.helperState != .installed {
                    control.install()
                } else {
                    control.setControlEnabled(value)
                }
            }
        )
    }

    var body: some View {
        SettingsPageScroll {
            SettingsCard {
                SettingsToggleRow(
                    loc("Enable fan control"),
                    caption: loc("Asks for your Mac password once"),
                    isOn: isEnabled
                )
                note(FanHelperCard.usuallyNotNeeded)
                SettingsDivider()
                SettingsRow(loc("Helper program")) { statusChip }
                if control.helperState == .needsApproval {
                    SettingsDivider()
                    note(FanHelperCard.ifRefused)
                    SettingsButtonRow {
                        SettingsButton(loc("Open Login Items")) { control.openApproval() }
                    }
                }
                SettingsDivider()
                SettingsRow(loc("Default mode on launch")) {
                    Picker(loc("Default mode on launch"), selection: launchMode) {
                        ForEach(FanMode.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .disabled(!control.canControl)
                }
            }
            SettingsGroup(loc("Safety (always on)")) {
                FanSafetyRow("checkmark.shield", loc("Returns to Auto on quit, sleep, restart or crash."))
                SettingsDivider()
                FanSafetyRow("timer", loc("The helper returns to Auto if the app is silent for 10 s."))
                SettingsDivider()
                FanSafetyRow("thermometer.high", loc("""
                In “By temperature” and “Custom”, the fans switch to Max when the processor gets above 95 °C.
                """))
                SettingsDivider()
                FanSafetyRow(
                    "arrow.left.and.right",
                    loc("Speed never goes beyond the limits Apple set for each fan.")
                )
            }
            if control.helperState == .installed {
                VStack(alignment: .leading, spacing: 6) {
                    SettingsCard {
                        SettingsButtonRow {
                            SettingsButton(loc("Uninstall helper program…")) { confirmsUninstall = true }
                        }
                    }
                    Text(loc("Removes the helper program; fans go back to Auto."))
                        .font(.system(size: 11))
                        .foregroundStyle(PageStyle.caption)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 12)
                }
            }
        }
        .confirmationDialog(loc("Uninstall the fan helper program?"), isPresented: $confirmsUninstall) {
            Button(loc("Uninstall"), role: .destructive) {
                Task { await control.uninstall() }
            }
            Button(loc("Cancel"), role: .cancel) {}
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(PageStyle.caption)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 6)
    }

    private var launchMode: Binding<FanMode> {
        Binding(
            get: { control.settings.launchMode },
            set: { value in control.updateSettings { $0.launchMode = value } }
        )
    }

    private var statusChip: some View {
        let (text, color): (String, Color) = switch control.helperState {
        case .installed: (loc("Installed"), Palette.green)
        case .needsApproval: (loc("Waiting for approval"), Palette.orange)
        case .installing: (loc("Installing…"), Palette.gray)
        case .notInstalled: (loc("Not installed"), Palette.gray)
        case .failed: (loc("Failed"), Palette.red)
        }
        return Text(text)
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(color.opacity(0.2), in: Capsule())
            .foregroundStyle(color.asText)
    }
}

struct FanSafetyRow: View {
    private let symbol: String
    private let text: String

    init(_ symbol: String, _ text: String) {
        self.symbol = symbol
        self.text = text
    }

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.system(size: 12))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 33, alignment: .leading)
    }
}

/// Settings › Sensors: which value the menu bar item shows.
public struct SensorsMenuBarSection: View {
    private let selection: Binding<SensorChoice>
    private let sample: SensorSample?

    public init(selection: Binding<SensorChoice>, sample: SensorSample?) {
        self.selection = selection
        self.sample = sample
    }

    private static let averages: [SensorChoice] = [.averageCPU, .averageGPU, .averageSoC]

    private var isSingleSensor: Bool {
        if case .sensor = selection.wrappedValue {
            return true
        }
        return false
    }

    public var body: some View {
        Section(loc("Show in menu bar")) {
            Picker(loc("Value"), selection: kind) {
                ForEach(Self.averages, id: \.self) { Text($0.title).tag($0.rawValue) }
                Text(loc("One sensor")).tag(Self.sensorTag)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if isSingleSensor {
                Picker(loc("Sensor"), selection: selection) {
                    ForEach(sensorKeys, id: \.self) { Text($0).tag(SensorChoice.sensor($0)) }
                }
            }
        }
    }

    private static let sensorTag = "sensor"

    private var sensorKeys: [String] {
        let known = sample?.readings.map(\.key) ?? []
        if case let .sensor(key) = selection.wrappedValue, !known.contains(key) {
            return [key] + known
        }
        return known
    }

    private var kind: Binding<String> {
        Binding(
            get: { isSingleSensor ? Self.sensorTag : selection.wrappedValue.rawValue },
            set: { tag in
                if tag == Self.sensorTag {
                    if let key = sample?.readings.first?.key {
                        selection.wrappedValue = .sensor(key)
                    }
                } else if let choice = SensorChoice(rawValue: tag) {
                    selection.wrappedValue = choice
                }
            }
        )
    }
}

/// Settings › Sensors: which groups the Sensors panel lists.
public struct SensorGroupsSection: View {
    private let store: SettingsStore

    public init(store: SettingsStore) {
        self.store = store
    }

    public var body: some View {
        let options = SensorGroupOptions(options: store.settings.module(.sensors)?.options ?? [:])
        SensorGroupsList(options: options, change: change)
    }

    private func change(_ group: SensorGroup, _ isShown: Bool) {
        store.update { settings in
            settings.update(.sensors) { SensorGroupOptions.set(group, isShown: isShown, in: &$0.options) }
        }
    }
}

struct SensorGroupsList: View {
    let options: SensorGroupOptions
    let change: (SensorGroup, Bool) -> Void

    var body: some View {
        Section(loc("Sensor groups in the panel")) {
            KeyboardNavigationRows(
                SensorGroup.allCases,
                id: \.self,
                activate: { change($0, !options.shows($0)) }
            ) { group in
                Toggle(group.title, isOn: Binding(get: { options.shows(group) }, set: { change(group, $0) }))
                    .toggleStyle(.checkbox)
            }
        }
    }
}

/// Settings › Fans module: what the menu bar item shows.
public struct FansMenuBarSection: View {
    private let showsEachFan: Binding<Bool>

    public init(showsEachFan: Binding<Bool>) {
        self.showsEachFan = showsEachFan
    }

    public var body: some View {
        Section(loc("Menu bar shows")) {
            Picker(loc("Value"), selection: showsEachFan) {
                Text(loc("Average")).tag(false)
                Text(loc("Each fan")).tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }
}
