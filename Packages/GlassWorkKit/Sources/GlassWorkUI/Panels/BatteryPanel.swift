import GlassWorkCore
import SwiftUI

struct BatteryPanel: View {
    let monitor: SystemMonitor
    @Environment(\.chargeControl) private var control
    @Environment(\.panelActions) private var actions

    var body: some View {
        BatteryPanelContent(
            battery: monitor.battery,
            apps: monitor.apps.apps,
            display: HardwareDisplayOptions(options: actions.moduleOptions(.battery)),
            charging: chargingState,
            chargingActions: chargingActions
        )
        .onAppear {
            monitor.apps.refresh()
            // Approval happens in System Settings, so the state may have changed since last time.
            control?.refreshHelperState()
        }
    }

    /// Nil on a Mac whose firmware has no charging switch: there is nothing to offer.
    private var chargingState: ChargingPanelState? {
        guard let control, control.capabilities.canLimit else { return nil }
        return ChargingPanelState(
            settings: control.settings,
            capabilities: control.capabilities,
            activity: control.activity,
            isHelperReady: control.canControl,
            isToppingUp: control.isToppingUp,
            isDischarging: control.isDischarging,
            hasProblem: control.problem != nil
        )
    }

    private var chargingActions: ChargingPanelActions {
        ChargingPanelActions(
            update: { change in control?.updateSettings(change) },
            setTopUp: { start in start ? control?.startTopUp() : control?.stopTopUp() },
            setDischarge: { start in start ? control?.startDischarge() : control?.stopDischarge() },
            openSettings: { actions.openSettings(.battery) }
        )
    }
}

/// The Battery panel for a reading and the apps running. Plugged in or not, the list shows who uses the most.
struct BatteryPanelContent: View {
    let battery: BatterySample?
    let apps: [AppUsage]
    var display = HardwareDisplayOptions()
    var charging: ChargingPanelState?
    var chargingActions = ChargingPanelActions()
    @Environment(\.panelActions) private var actions

    /// The design lists three apps, each as High or Medium.
    static let listLength = 3

    /// "High" from half a core, "Medium" from a tenth; below that an app is not listed.
    static func energyLevel(_ cpu: Double) -> String? {
        if cpu >= 50 { return loc("High") }
        if cpu >= 10 { return loc("Medium") }
        return nil
    }

    /// The busiest apps, by CPU since the last read.
    static func energyApps(_ apps: [AppUsage]) -> [AppUsage] {
        Array(apps.sorted(by: .cpu).filter { energyLevel($0.cpu) != nil }.prefix(listLength))
    }

    /// The design's row pitch.
    private static let row: CGFloat = 22

    var body: some View {
        PanelFrame(
            module: .battery,
            // Without a battery there is no power source to name and nothing to set up in System Settings.
            subtitle: battery.map { display.showsState ? Self.sourceText($0) : "" } ?? "",
            footerTitle: battery == nil ? nil : loc("Battery Settings…"),
            footerAction: {
                actions.openURL(URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension")!)
            }
        ) {
            if let battery {
                summary(battery)
                if let charging {
                    Divider()
                    BatteryChargingSection(state: charging, battery: battery, actions: chargingActions)
                }
                Divider()
                details(battery)
                energyApps
            } else {
                Text(loc("This Mac has no battery"))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            }
        }
    }

    private static func sourceText(_ battery: BatterySample) -> String {
        battery.isOnAC ? loc("Power Adapter") : loc("On battery")
    }

    /// The ring is 72 pt with a 7 pt stroke; the time starts 16 pt to its right and 4 pt below its top.
    private func summary(_ battery: BatterySample) -> some View {
        HStack(alignment: .top, spacing: 16) {
            RingGauge(
                value: battery.charge,
                tint: battery.charge < 0.2 ? Palette.red : Palette.green,
                lineWidth: 7,
                readout: RingReadout(usedTitle: loc("Charged"), freeTitle: loc("Empty"))
            ) {
                Text(Format.percent(battery.charge)).font(.system(size: 18, weight: .heavy, design: .rounded))
            }
            .frame(width: 72, height: 72)
            VStack(alignment: .leading, spacing: 3) {
                if display.showsTime { Text(Self.timeText(battery)).font(.system(size: 16, weight: .semibold)) }
                if display.showsState { Text(Self.caption(battery, status: status(battery)))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.top, 4)
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var energyApps: some View {
        let top = Self.energyApps(apps)
        if !top.isEmpty {
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                Text(loc("Using significant energy"))
                    .font(.system(size: 12, weight: .semibold))
                    .frame(height: 24, alignment: .top)
                KeyboardNavigationRows(top) { app in
                    HStack(spacing: 6) {
                        Image("PanelBolt", bundle: .module).frame(width: 12, height: 12)
                        Text(app.name).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(Self.energyLevel(app.cpu) ?? "").foregroundStyle(.secondary)
                    }
                    .font(.system(size: 12))
                    .frame(height: Self.row, alignment: .top)
                }
            }
        }
    }

    /// Time left or to full; on the adapter without charging, what the battery is doing instead.
    static func timeText(_ battery: BatterySample) -> String {
        if battery.isOnAC, !battery.isCharging {
            return battery.charge >= 0.995 ? loc("Charged") : loc("Not charging")
        }
        guard let minutes = battery.minutesRemaining else { return loc("Calculating…") }
        let time = "\(minutes / 60):" + String(format: "%02d", minutes % 60)
        return battery.isCharging ? loc("\(time) to full") : loc("\(time) left")
    }

    /// Why the battery charges or not: GlassWork's own reason first, then what macOS reports.
    private func status(_ battery: BatterySample) -> ChargeStatus {
        ChargeStatus.classify(
            battery: battery,
            activity: charging?.activity ?? .idle,
            systemLimit: charging?.capabilities.systemLimit
        )
    }

    static func caption(_ battery: BatterySample, status: ChargeStatus? = nil) -> String {
        (status ?? ChargeStatus.classify(battery: battery)).caption
    }

    /// "Normal · 91% capacity"; under 80% of the design capacity the system recommends service.
    static func healthText(_ health: Double) -> String {
        let state = health >= 0.8 ? loc("Normal") : loc("Service recommended")
        return "\(state) · " + loc("\(Format.percent(health)) capacity")
    }

    private func details(_ battery: BatterySample) -> some View {
        VStack(spacing: 0) {
            if display.showsHealth, let health = battery.health {
                InfoRow(title: loc("Health"), value: Self.healthText(health)).frame(height: Self.row, alignment: .top)
            }
            if display.showsHealth, let cycles = battery.cycleCount {
                InfoRow(title: loc("Cycle count"), value: "\(cycles)").frame(height: Self.row, alignment: .top)
            }
            InfoRow(title: loc("Power source"), value: battery.isOnAC ? loc("Power Adapter") : loc("Battery"))
                .frame(height: Self.row, alignment: .top)
            if let watts = battery.adapterWatts {
                InfoRow(title: loc("Adapter"), value: "\(watts) W").frame(height: Self.row, alignment: .top)
            }
            if let celsius = battery.temperature {
                InfoRow(title: loc("Temperature"), value: Format.temperature(celsius))
                    .frame(height: Self.row, alignment: .top)
            }
        }
    }
}
