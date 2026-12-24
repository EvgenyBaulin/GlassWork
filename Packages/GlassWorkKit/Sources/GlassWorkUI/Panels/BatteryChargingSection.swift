import GlassWorkCore
import SwiftUI

public extension EnvironmentValues {
    /// Charge limit control for the Battery panel and its settings. Nil in previews of unrelated panels.
    @Entry var chargeControl: ChargeControlModel?
}

extension ChargeStatus {
    /// One line under the time in the Battery panel.
    var caption: String {
        switch self {
        case .onBattery: loc("At current use")
        case .charging: loc("Charging")
        case .full, .notCharging: loc("On power adapter")
        case let .heldAtLimit(limit): loc("Charging paused at \(Self.percent(limit))")
        case let .sailing(resume): loc("Waiting until \(Self.percent(resume)) — top-up protection")
        case .heatPaused: loc("Charging paused — the battery is warm")
        case .toppingUp: loc("Topping up to \(Self.percent(100))")
        case let .discharging(limit): loc("Running on battery down to \(Self.percent(limit))")
        case let .heldBySystem(limit): loc("macOS holds the charge at \(Self.percent(limit))")
        case .systemWillFinishLater: loc("Charging on hold — macOS will finish charging later")
        }
    }

    /// For the status row in Settings, where "On power adapter" would say nothing.
    var settingsText: String {
        switch self {
        case .full: loc("Charged")
        case .notCharging: loc("Not charging")
        default: caption
        }
    }

    var symbol: String {
        switch self {
        case .onBattery, .discharging: "battery.75percent"
        case .charging, .toppingUp: "bolt.fill"
        case .full: "battery.100percent"
        case .heldAtLimit, .heldBySystem, .systemWillFinishLater, .notCharging: "pause.circle"
        case .sailing: "sailboat"
        case .heatPaused: "thermometer.high"
        }
    }

    static func percent(_ value: Int) -> String {
        Format.percent(Double(value) / 100)
    }
}

/// What the Battery panel's charging controls show, as plain values so every state can be tested.
struct ChargingPanelState: Equatable {
    var settings: ChargingSettings
    var capabilities: ChargeCapabilities
    var activity: ChargeActivity = .idle
    var isHelperReady: Bool
    var isToppingUp = false
    var isDischarging = false
    var hasProblem = false
}

struct ChargingPanelActions {
    var update: ((inout ChargingSettings) -> Void) -> Void = { _ in }
    var setTopUp: (Bool) -> Void = { _ in }
    var setDischarge: (Bool) -> Void = { _ in }
    var openSettings: () -> Void = {}
}

/// The limit switch, its slider and the one-off actions, in the system's own controls.
struct BatteryChargingSection: View {
    let state: ChargingPanelState
    let battery: BatterySample
    var actions = ChargingPanelActions()

    private var settings: ChargingSettings {
        state.settings
    }

    private var isEnabled: Binding<Bool> {
        Binding(
            get: { settings.isEnabled },
            set: { value in actions.update { $0.isEnabled = value } }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(loc("Limit charging"), systemImage: "battery.75percent")
                    .symbolRenderingMode(.hierarchical)
                Spacer()
                Toggle(loc("Limit charging"), isOn: isEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .disabled(!state.isHelperReady)
            }
            if !state.isHelperReady {
                HStack {
                    Text(loc("Needs the GlassWork helper"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(loc("Set Up…"), action: actions.openSettings)
                        .controlSize(.small)
                }
            } else if settings.isEnabled {
                CommitSlider.limit(settings.clampedLimit) { value in actions.update { $0.limit = value } }
                    .controlSize(.small)
                buttons
            }
            if state.hasProblem {
                Label(
                    loc("The helper did not answer, so charging is back to normal."),
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.caption)
                .foregroundStyle(Palette.orange.asText)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var showsTopUp: Bool {
        settings.isTopUpEnabled
    }

    private var showsDischarge: Bool {
        settings.isDischargeEnabled && state.capabilities.canDischarge
    }

    @ViewBuilder
    private var buttons: some View {
        if showsTopUp || showsDischarge {
            HStack(spacing: 8) {
                if showsTopUp {
                    Button {
                        actions.setTopUp(!state.isToppingUp)
                    } label: {
                        Label(state.isToppingUp ? loc("Stop Top Up") : loc("Top Up"), systemImage: "bolt.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(!state.isToppingUp && battery.percent >= 100)
                }
                if showsDischarge {
                    Button {
                        actions.setDischarge(!state.isDischarging)
                    } label: {
                        Label(
                            state.isDischarging ? loc("Stop Discharging") : loc("Discharge"),
                            systemImage: "powerplug"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .disabled(!state.isDischarging && battery.percent <= settings.clampedLimit)
                }
            }
            .controlSize(.small)
            .symbolRenderingMode(.hierarchical)
        }
    }
}

/// A slider that saves once, when the drag ends, rather than on every step.
struct CommitSlider: View {
    let title: String
    let value: Double
    let range: ClosedRange<Double>
    let text: (Double) -> String
    let commit: (Double) -> Void
    @State private var draft: Double?
    @State private var isEditing = false

    var body: some View {
        let shown = draft ?? value
        HStack(spacing: 8) {
            Text(title)
            Slider(
                value: Binding(get: { shown }, set: { newValue in
                    draft = newValue
                    // Keyboard and accessibility steps come without a drag around them.
                    if !isEditing {
                        finish()
                    }
                }),
                // Whole steps would draw a tick for every value; `text` and `commit` round instead.
                in: range,
                onEditingChanged: { editing in
                    isEditing = editing
                    if !editing {
                        finish()
                    }
                }
            )
            .labelsHidden()
            .accessibilityLabel(title)
            Text(text(shown))
                .monospacedDigit()
                .frame(minWidth: 40, alignment: .trailing)
        }
    }

    private func finish() {
        guard let draft else { return }
        commit(draft)
        self.draft = nil
    }
}

extension CommitSlider {
    /// The charge limit, 20–100 %.
    static func limit(_ limit: Int, title: String = loc("Limit"), commit: @escaping (Int) -> Void) -> CommitSlider {
        CommitSlider(
            title: title,
            value: Double(limit),
            range: Double(ChargingSettings.limitRange.lowerBound) ... Double(ChargingSettings.limitRange.upperBound),
            text: { ChargeStatus.percent(Int($0.rounded())) },
            commit: { commit(Int($0.rounded())) }
        )
    }
}
