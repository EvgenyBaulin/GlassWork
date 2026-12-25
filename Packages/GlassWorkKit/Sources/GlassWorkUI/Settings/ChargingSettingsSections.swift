import GlassWorkCore
import SwiftUI

/// Settings › Menu Bar › Battery: the charge limit and everything that works with it, one switch each.
public struct ChargingSettingsPane: View {
    let control: ChargeControlModel
    let battery: BatterySample?
    let openBatterySettings: () -> Void

    public init(control: ChargeControlModel, battery: BatterySample?, openBatterySettings: @escaping () -> Void) {
        self.control = control
        self.battery = battery
        self.openBatterySettings = openBatterySettings
    }

    public var body: some View {
        ChargingSettingsSections(
            settings: control.settings,
            capabilities: control.capabilities,
            helperState: control.helperState,
            status: battery.map {
                ChargeStatus.classify(
                    battery: $0,
                    activity: control.activity,
                    systemLimit: control.capabilities.systemLimit
                )
            },
            hasProblem: control.problem != nil,
            actions: ChargingSettingsActions(
                update: { control.updateSettings($0) },
                install: { control.install() },
                openApproval: { control.openApproval() },
                openBatterySettings: openBatterySettings
            )
        )
        .onAppear { control.refreshHelperState() }
    }
}

struct ChargingSettingsActions {
    var update: ((inout ChargingSettings) -> Void) -> Void = { _ in }
    var install: () -> Void = {}
    var openApproval: () -> Void = {}
    var openBatterySettings: () -> Void = {}
}

/// The sections themselves. They take plain values, so every state can be tested without a helper.
struct ChargingSettingsSections: View {
    let settings: ChargingSettings
    let capabilities: ChargeCapabilities
    let helperState: FanHelperState
    var status: ChargeStatus?
    var hasProblem = false
    var actions = ChargingSettingsActions()

    private var isReady: Bool {
        helperState == .installed
    }

    /// Options under the limit work only while it is on.
    private var isLimitOn: Bool {
        isReady && settings.isEnabled
    }

    private func binding(_ keyPath: WritableKeyPath<ChargingSettings, Bool>) -> Binding<Bool> {
        Binding(
            get: { settings[keyPath: keyPath] },
            set: { value in actions.update { $0[keyPath: keyPath] = value } }
        )
    }

    var body: some View {
        if capabilities.canLimit {
            limitSection
            sailingSection
            heatSection
            actionsSection
            sleepSection
            safetySection
        } else {
            Section(loc("Charging")) {
                Label(loc("This Mac does not let apps control charging."), systemImage: "battery.100percent")
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var limitSection: some View {
        Section {
            Toggle(isOn: binding(\.isEnabled)) {
                Text(loc("Limit charging"))
                Text(loc("Stops charging at the limit, which slows battery wear on a Mac that is often plugged in."))
            }
            .disabled(!isReady)
            if !isReady {
                helperRow
            }
            CommitSlider.limit(settings.clampedLimit, title: loc("Charge limit")) { value in
                actions.update { $0.limit = value }
            }
            .disabled(!isLimitOn)
            if let status, isReady {
                LabeledContent(loc("Status")) {
                    Label(status.settingsText, systemImage: status.symbol)
                        .symbolRenderingMode(.hierarchical)
                }
            }
            if capabilities.holdsOnBattery {
                note(
                    "info.circle",
                    loc("This Mac cannot pause charging: at the limit it runs from the battery, then charges again.")
                )
            }
            if let systemLimit = capabilities.systemLimit, systemLimit < settings.clampedLimit {
                VStack(alignment: .leading, spacing: 6) {
                    note(
                        "exclamationmark.triangle",
                        loc(
                            "macOS holds the charge at \(ChargeStatus.percent(systemLimit)). Set its limit to \(ChargeStatus.percent(100)) so this one can work above it."
                        )
                    )
                    Button(loc("Battery Settings…"), action: actions.openBatterySettings)
                }
            }
            if hasProblem {
                note("exclamationmark.triangle.fill", loc("The helper did not answer, so charging is back to normal."))
                    .foregroundStyle(.orange)
            }
        } header: {
            Text(loc("Charge Limit"))
        }
    }

    private var helperRow: some View {
        LabeledContent {
            switch helperState {
            case .needsApproval:
                Button(loc("Open Login Items…"), action: actions.openApproval)
            case .installing:
                ProgressView().controlSize(.small)
            case .installed:
                EmptyView()
            case .notInstalled, .failed:
                Button(loc("Install helper program…"), action: actions.install)
            }
        } label: {
            Text(loc("Helper program"))
            Text(helperCaption)
        }
    }

    private var helperCaption: String {
        switch helperState {
        case .needsApproval: loc("Allow GlassWork in Login Items to finish.")
        case let .failed(message): message
        default: loc("The same helper that controls the fans changes charging. Asks for your password once.")
        }
    }

    private var sailingSection: some View {
        Section {
            Toggle(isOn: binding(\.isSailingEnabled)) {
                Text(loc("Top-up protection"))
                Text(
                    loc(
                        "After the limit, charging waits until the charge drops, not every percent."
                    )
                )
            }
            Picker(loc("Allow dropping by"), selection: Binding(
                get: { settings.clampedSailingRange },
                set: { value in actions.update { $0.sailingRange = value } }
            )) {
                ForEach(sailingChoices, id: \.self) { value in
                    Text(ChargeStatus.percent(value)).tag(value)
                }
            }
            .disabled(!settings.isSailingEnabled)
            if settings.isSailingEnabled {
                Text(loc("Charges again at \(ChargeStatus.percent(settings.resumePercent))."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(loc("Top-up protection"))
        }
        .disabled(!isLimitOn)
    }

    /// The fixed steps, plus a value from a hand-edited file so the picker never shows nothing selected.
    private var sailingChoices: [Int] {
        Set(ChargingSettings.sailingRangeChoices + [settings.clampedSailingRange]).sorted()
    }

    private var heatSection: some View {
        Section {
            Toggle(isOn: binding(\.isHeatProtectionEnabled)) {
                Text(loc("Heat protection"))
                Text(loc("Pauses charging while the battery is warm. Heat wears a battery faster than anything else."))
            }
            CommitSlider(
                title: loc("Pause at"),
                value: settings.clampedHeatCelsius,
                range: ChargingSettings.heatRange,
                text: { Format.temperature($0.rounded()) },
                commit: { value in actions.update { $0.heatCelsius = value.rounded() } }
            )
            .disabled(!settings.isHeatProtectionEnabled)
        } header: {
            Text(loc("Heat Protection"))
        }
        .disabled(!isLimitOn)
    }

    private var actionsSection: some View {
        Section {
            Toggle(isOn: binding(\.isTopUpEnabled)) {
                Text(loc("Top Up"))
                Text(loc("Adds a button to the Battery panel that charges to full once, then returns to the limit."))
            }
            Toggle(isOn: binding(\.isDischargeEnabled)) {
                Text(loc("Discharge"))
                Text(
                    capabilities.canDischarge
                        ? loc("Adds a button that runs the Mac from the battery while plugged in, down to the limit.")
                        : loc("This Mac cannot switch off the power adapter.")
                )
            }
            .disabled(!capabilities.canDischarge)
        } header: {
            Text(loc("Top Up and Discharge"))
        }
        .disabled(!isLimitOn)
    }

    private var sleepSection: some View {
        Section {
            Toggle(isOn: binding(\.keepsLimitDuringSleep)) {
                Text(loc("Keep the limit during sleep"))
                Text(
                    capabilities.canKeepLimitDuringSleep
                        ?
                        loc(
                            "Off: charging goes back to normal before the Mac sleeps. On: the pause lasts up to a day."
                        )
                        : loc("This Mac holds the limit by running from the battery, which it cannot do asleep.")
                )
            }
            .disabled(!capabilities.canKeepLimitDuringSleep)
        } header: {
            Text(loc("Sleep"))
        }
        .disabled(!isLimitOn)
    }

    private var safetySection: some View {
        Section {
            note("arrow.uturn.backward.circle", loc("Normal charging comes back when GlassWork quits or crashes."))
            note(
                "timer",
                loc("Running from the battery while plugged in stops before sleep and when the app is silent for 10 s.")
            )
            note("moon", loc("A paused charge ends when the app is silent for a day, so a long sleep ends it too."))
            note("power", loc("Turning the limit off restores normal charging right away."))
        } header: {
            Text(loc("Safety (always on)"))
        }
    }

    private func note(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).symbolRenderingMode(.hierarchical)
        }
        .font(.callout)
    }
}
