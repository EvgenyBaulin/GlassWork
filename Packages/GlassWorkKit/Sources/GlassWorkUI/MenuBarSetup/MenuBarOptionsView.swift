import GlassWorkCore
import SwiftUI

/// Menu Bar → Options: how the list of hidden items opens and closes, and when an item shows by itself.
public struct MenuBarOptionsView: View {
    private let store: SettingsStore
    private let monitor: SystemMonitor
    private let now: Date?
    private let openShortcuts: () -> Void
    private let openMore: () -> Void
    @Environment(\.hardware) private var hardware

    public init(
        store: SettingsStore,
        monitor: SystemMonitor,
        now: Date? = nil,
        openShortcuts: @escaping () -> Void,
        openMore: @escaping () -> Void = {}
    ) {
        self.store = store
        self.monitor = monitor
        self.now = now
        self.openShortcuts = openShortcuts
        self.openMore = openMore
    }

    private var modules: [ModuleSettings] {
        store.settings.modules.filter { $0.id.isAvailable(on: hardware) }
    }

    private var hiding: Binding<HidingSettings> {
        Binding(get: { store.settings.hiding }, set: { new in store.update { $0.hiding = new } })
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                MenuBarBanner(
                    store: store,
                    monitor: monitor,
                    modules: modules,
                    now: now,
                    message: loc("How the list opens, and when an item shows by itself."),
                    restore: nil
                )
                Text(loc("Opening the list")).font(.system(size: 14, weight: .semibold))
                VStack(spacing: 0) {
                    row(loc("Open with")) {
                        MenuBarChip(title: hiding.wrappedValue.showsOnHover ? loc("Hover") : loc("Click")) {
                            Button(loc("Click")) { hiding.wrappedValue.showsOnHover = false }
                            Button(loc("Hover")) { hiding.wrappedValue.showsOnHover = true }
                        }
                    }
                    row(loc("Shortcut")) { shortcutChip(.hiddenBar) }
                    row(loc("Find an item"), note: loc("Opens the list with search ready")) {
                        shortcutChip(.searchMenuBar)
                    }
                    row(loc("Close after"), note: loc("The list stays while your pointer is on it")) {
                        closeAfter
                    }
                    row(loc("Count on the icon"), note: loc("How many items are hidden")) { unavailable() }
                    row(loc("Keep clear of the notch"), note: loc("Items that do not fit go to the list")) {
                        unavailable()
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 3)
                .menuBarCard()
                Text(loc("Show an item for a moment")).font(.system(size: 14, weight: .semibold))
                VStack(spacing: 0) {
                    row(loc("Battery"), note: loc("When unplugged")) { unavailable() }
                    row(loc("VPN"), note: loc("While connected")) { unavailable() }
                    row(loc("Calendar"), note: loc("10 minutes before an event")) { unavailable() }
                    row(loc("Any item"), note: loc("For 5 seconds after its picture changes")) { unavailable() }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 3)
                .menuBarCard()
                Button(action: openMore) {
                    Text(loc("Hiding and Hub settings…"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Palette.blue)
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    private func row(_ title: String, note: String? = nil, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12.5, weight: .medium))
                if let note {
                    Text(note).font(.system(size: 11)).foregroundStyle(MenuBarSetupStyle.note)
                }
            }
            Spacer(minLength: 0)
            control()
        }
        .frame(height: 39)
    }

    /// The key combination, which the Shortcuts page changes.
    private func shortcutChip(_ action: ShortcutAction) -> some View {
        Button(action: openShortcuts) {
            Text(store.settings.shortcuts.shortcut(for: action)?.label ?? loc("None"))
                .font(.system(size: 11.5, weight: .medium))
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background(MenuBarSetupStyle.control, in: .rect(cornerRadius: 6))
                .contentShape(.rect(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }

    private var closeAfter: some View {
        let seconds = hiding.wrappedValue.autoHideSeconds
        let choices = Array(Set([5, 10, 15, 30, 60, seconds])).sorted()
        return Menu {
            ForEach(choices, id: \.self) { value in
                Button(loc("\(value) s")) { hiding.wrappedValue.autoHideSeconds = value }
            }
        } label: {
            Text(loc("\(seconds) s"))
                .font(.system(size: 11.5, weight: .medium))
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background(MenuBarSetupStyle.control, in: .rect(cornerRadius: 6))
                .contentShape(.rect(cornerRadius: 6))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    /// A switch for something the settings file has no field for yet: shown as designed, and off limits.
    /// Options the app does not have yet stay off, so the switch never promises what does not happen.
    private func unavailable() -> some View {
        MenuBarSwitch(isOn: .constant(false))
            .disabled(true)
            .help(loc("Not available yet"))
    }
}
