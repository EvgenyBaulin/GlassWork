import AppKit
import GlassWorkCore
import SwiftUI

/// The Keep Awake page: whether it is on and why, how long it runs, and what turns it on by itself. It reads and
/// writes the options of the Keep Awake module, so the menu bar module's options stay the same.
struct KeepAwakeSettingsContent: View {
    let state: KeepAwakeCardState
    @Binding var options: [String: String]
    var apps: [KeepAwakeApp] = []
    var addable: [KeepAwakeApp] = []
    var locale = Locale.current
    var timeZone = TimeZone.current
    var onSwitch: (Bool) -> Void = { _ in }
    var onStart: (Int?) -> Void = { _ in }
    var addApp: (String) -> Void = { _ in }
    var removeApp: (String) -> Void = { _ in }
    var chooseApp: () -> Void = {}
    var chooseFolder: () -> Void = {}
    var showsDeveloperTriggers = true
    @State var showsAdvanced = false
    @Environment(\.settingsHighlight) private var highlight

    /// A search result inside Advanced has to be seen, so it opens the section.
    private var advancedIsOpen: Binding<Bool> {
        Binding(
            get: { showsAdvanced || ["keepAwake.presets", "keepAwake.ownLength"].contains(highlight) },
            set: { showsAdvanced = $0 }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            now
            start
            behaviour
            automatic
            if rule.triggers.enabled.contains(.schedule) {
                KeepAwakeScheduleSettings(options: $options)
            }
            appList
            KeepAwakeAdvancedSettings(options: $options, isExpanded: advancedIsOpen, chooseFolder: chooseFolder)
            Text(loc("If you turn Keep Awake off while a condition holds, it stays off until they all end."))
                .font(.system(size: 11))
                .foregroundStyle(PageStyle.caption)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Now

    private func clock(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: timeZone))
    }

    private var now: some View {
        SettingsGroup(loc("Now")) {
            SettingsRow(
                DockSystemText.title(state.status),
                caption: nowCaption,
                height: 56,
                systemImage: state.isOn ? "cup.and.saucer.fill" : "cup.and.saucer"
            ) {
                SetupSwitch(isOn: Binding(get: { state.isOn }, set: onSwitch))
            }
        }
    }

    private var nowCaption: String {
        var lines = [DockSystemText.detail(state.status, clock: clock)]
        if let keepsDisplayOn = state.keepsDisplayOn {
            lines.append(keepsDisplayOn ? loc("The display stays on too") : loc("The display can sleep"))
        }
        return lines.joined(separator: " · ")
    }

    private var start: some View {
        SettingsGroup(loc("Keep awake now")) {
            SettingsRow(
                loc("Pick how long"),
                caption: loc("If it is already on, the time starts again"),
                systemImage: "timer"
            )
            SettingsButtonRow {
                ForEach(rule.presets.map(Optional.some) + [nil], id: \.self) { minutes in
                    SettingsButton(KeepAwakeText.length(minutes)) { onStart(minutes) }
                        .fixedSize()
                }
            }
        }
    }

    // MARK: Behaviour

    private var rule: KeepAwakeRule {
        KeepAwakeRule(options: options)
    }

    private var behaviour: some View {
        SettingsGroup(loc("How it works")) {
            SettingsRow(
                loc("Default duration"),
                caption: loc("How long the switch keeps the Mac awake"),
                systemImage: "clock"
            ) {
                SettingsPopUp(
                    rule.durationChoices.map { ($0, Self.durationTitle($0)) },
                    selection: Binding(
                        get: { rule.minutes },
                        set: { options.setOption(ItemOption.keepAwakeMinutes, to: String($0), default: "0") }
                    )
                )
            }
            SettingsDivider()
            // The same way round as the panel's switch; the stored option says the opposite.
            SettingsToggleRow(
                loc("Keep the screen on"),
                caption: loc("Off: the screen turns off while the Mac keeps running. Applies from the next time on."),
                isOn: keepsScreenOn,
                systemImage: "display"
            )
            SettingsDivider()
            SettingsRow(
                loc("Stop on battery below"),
                caption: loc("A Mac on power keeps going, whatever its charge"),
                systemImage: "battery.25percent"
            ) {
                SettingsPopUp(
                    KeepAwakeRule.batteryFloorChoices.map { ($0, Self.floorTitle($0)) },
                    selection: Binding(
                        get: { rule.batteryFloor },
                        set: { options.setOption(ItemOption.keepAwakeBatteryFloor, to: String($0), default: "20") }
                    )
                )
            }
        }
    }

    static func durationTitle(_ minutes: Int) -> String {
        minutes == 0 ? loc("Until turned off") : KeepAwakeText.length(minutes)
    }

    static func floorTitle(_ percent: Int) -> String {
        percent == 0 ? loc("Never") : "\(percent)%"
    }

    // MARK: Automatic

    private var automatic: some View {
        SettingsGroup(loc("Turns on by itself")) {
            ForEach(Array(triggerRows.enumerated()), id: \.element.trigger) { index, row in
                if index > 0 {
                    SettingsDivider()
                }
                SettingsToggleRow(
                    row.title,
                    caption: row.caption,
                    isOn: flag(row.trigger.optionKey, default: false),
                    systemImage: row.symbol
                )
            }
        }
    }

    /// The conditions about code are shown to people who use the programmer modules, or who already turned one on.
    private var triggerRows: [KeepAwakeTriggerRow] {
        KeepAwakeTriggerRow.all.filter { row in
            ![.agents, .building].contains(row.trigger) || showsDeveloperTriggers
                || rule.triggers.enabled.contains(row.trigger)
        }
    }

    private var appList: some View {
        SettingsGroup(loc("Apps that keep this Mac awake")) {
            if apps.isEmpty {
                SettingsRow(loc("No apps chosen yet."), height: 33)
                SettingsDivider()
            }
            KeyboardNavigationRows(apps, activate: { removeApp($0.id) }) { app in
                SettingsRow(app.name) {
                    SettingsButton(loc("Remove")) { removeApp(app.id) }
                }
                SettingsDivider()
            }
            SettingsRow(
                loc("Apps"),
                caption: loc("Used once “Turn on while chosen apps are running” is on.")
            ) {
                Menu {
                    ForEach(addable) { app in
                        Button(app.name) { addApp(app.id) }
                    }
                    if !addable.isEmpty {
                        Divider()
                    }
                    Button(loc("Choose an App…"), action: chooseApp)
                } label: {
                    Text(loc("Add App"))
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(PageStyle.button, in: .rect(cornerRadius: 10))
                        .contentShape(.rect(cornerRadius: 10))
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
            }
        }
    }

    private var keepsScreenOn: Binding<Bool> {
        let letsSleep = flag(ItemOption.letsDisplaySleep, default: false)
        return Binding(get: { !letsSleep.wrappedValue }, set: { letsSleep.wrappedValue = !$0 })
    }

    private func flag(_ key: String, default fallback: Bool) -> Binding<Bool> {
        Binding(
            get: { options.flag(key, default: fallback) },
            set: { options.setFlag(key, to: $0, default: fallback) }
        )
    }
}

/// What each condition is called and what it watches.
private struct KeepAwakeTriggerRow {
    let trigger: KeepAwakeTrigger
    let title: String
    let caption: String
    let symbol: String

    static var all: [KeepAwakeTriggerRow] {
        [
            KeepAwakeTriggerRow(
                trigger: .apps, title: loc("Turn on while chosen apps are running"),
                caption: loc("Pick the apps below"), symbol: "app.badge"
            ),
            KeepAwakeTriggerRow(
                trigger: .schedule, title: loc("Turn on by schedule"),
                caption: loc("Chosen hours and days"), symbol: "calendar.badge.clock"
            ),
            KeepAwakeTriggerRow(
                trigger: .power, title: loc("Turn on while the Mac is charging"),
                caption: loc("Whenever the charger is plugged in"), symbol: "bolt"
            ),
            KeepAwakeTriggerRow(
                trigger: .agents, title: loc("Turn on while AI agents are running"),
                caption: loc("For developers: while an AI assistant is coding"), symbol: "terminal"
            ),
            KeepAwakeTriggerRow(
                trigger: .building, title: loc("Turn on while something is building"),
                caption: loc("For developers: while a project builds"), symbol: "hammer"
            ),
            KeepAwakeTriggerRow(
                trigger: .downloads, title: loc("Turn on while a download is in progress"),
                caption: loc("A file coming into a download folder"), symbol: "arrow.down.circle"
            ),
        ]
    }
}

extension KeepAwakeTrigger: Identifiable {
    public var id: String {
        rawValue
    }
}

/// The page in the app: live state from the monitor, options from the settings.
public struct KeepAwakeSettingsPane: View {
    private let store: SettingsStore
    private let monitor: SystemMonitor

    public init(store: SettingsStore, monitor: SystemMonitor) {
        self.store = store
        self.monitor = monitor
    }

    public var body: some View {
        SettingsPageScroll {
            KeepAwakeSettingsSection(store: store, everyday: monitor.everyday)
        }
    }
}

/// The page's content, also shown from the Dock card's settings.
struct KeepAwakeSettingsSection: View {
    let store: SettingsStore
    let everyday: EverydayStore
    @State private var runningApps: [KeepAwakeApp] = []

    private var options: Binding<[String: String]> {
        Binding(
            get: { store.settings.module(.keepAwake)?.options ?? [:] },
            set: { new in store.update { settings in settings.update(.keepAwake) { $0.options = new } } }
        )
    }

    private var chosen: [String] {
        KeepAwakeTriggers(options: options.wrappedValue).apps
    }

    private func saveApps(_ apps: [String]) {
        store.update { $0.update(.keepAwake) { $0.options[ItemOption.keepAwakeApps] = KeepAwakeTriggers.stored(apps) } }
    }

    var body: some View {
        KeepAwakeSettingsContent(
            state: KeepAwakeCardState(
                isOn: everyday.isKeepingAwake,
                ends: everyday.keepAwakeEnds,
                reason: everyday.keepAwakeReason,
                keepsDisplayOn: !everyday.letsDisplaySleep,
                blockers: []
            ),
            options: options,
            apps: chosen.map(KeepAwakeApp.init(bundleID:)),
            addable: runningApps.filter { !chosen.contains($0.id) },
            onSwitch: { isOn in
                if isOn != everyday.isKeepingAwake {
                    everyday.toggleKeepAwake()
                }
            },
            onStart: { everyday.startKeepAwake(minutes: $0) },
            addApp: { saveApps(chosen + [$0]) },
            removeApp: { id in saveApps(chosen.filter { $0 != id }) },
            chooseApp: chooseApp,
            chooseFolder: chooseFolder,
            showsDeveloperTriggers: OnboardingSet.developer.modules.contains {
                (store.settings.module($0)?.mode ?? .off) != .off
            }
        )
        .task { runningApps = KeepAwakeApp.running() }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = loc("Add")
        NSApp.activate()
        guard panel.runModal() == .OK else { return }
        var folders = KeepAwakeTriggers(options: options.wrappedValue).downloadFolders
        folders += panel.urls.map { $0.path(percentEncoded: false) }.filter { !folders.contains($0) }
        options.wrappedValue["downloadFolders"] = folders.joined(separator: "\n")
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(filePath: "/Applications")
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.prompt = loc("Add")
        NSApp.activate()
        guard panel.runModal() == .OK else { return }
        saveApps(chosen + panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier })
    }
}
