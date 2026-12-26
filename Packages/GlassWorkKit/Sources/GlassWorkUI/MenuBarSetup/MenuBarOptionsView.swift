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
                    message: loc("How hidden icons open, and when an icon shows by itself."),
                    restore: nil,
                    toggleMark: toggleMark
                )
                HidingSwitchCard(isOn: hiding.isEnabled)
                if !store.settings.hiding.isEnabled {
                    Text(loc("The greyed-out settings work when Hide icons is on."))
                        .font(.system(size: 11))
                        .foregroundStyle(SetupStyle.note)
                        .padding(.leading, 14)
                }
                Text(loc("How to open hidden icons")).font(.system(size: 14, weight: .semibold)).padding(.leading, 14)
                VStack(spacing: 0) {
                    needsHiding(row(loc("Open with")) {
                        SetupChip(title: hiding.wrappedValue.showsOnHover ? loc("Hover") : loc("Click")) {
                            Button(loc("Click")) { hiding.wrappedValue.showsOnHover = false }
                            Button(loc("Hover")) { hiding.wrappedValue.showsOnHover = true }
                        }
                    })
                    needsHiding(row(loc("Shortcut")) { shortcutChip(.hiddenBar) })
                    // The search works without hiding, over every item of the menu bar.
                    row(loc("Find an item"), note: loc("Search all menu bar icons")) {
                        shortcutChip(.searchMenuBar)
                    }
                    needsHiding(row(loc("Close after"), note: loc("Hidden icons stay while your pointer is on them")) {
                        closeAfter
                    })
                    needsHiding(row(loc("Count on the icon"), note: loc("How many items are hidden")) {
                        SetupSwitch(isOn: hiding.showsHiddenCount)
                    })
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 3)
                .setupCard()
                needsHiding(peeks)
                Button(action: openMore) {
                    Text(loc("Hiding and GlassWork list settings…"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Palette.blue)
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    /// What has no effect while hiding is off is greyed out.
    private func needsHiding(_ content: some View) -> some View {
        let isOn = store.settings.hiding.isEnabled
        return content.disabled(!isOn).opacity(isOn ? 1 : 0.45)
    }

    private var peeks: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(loc("Show an item for a moment")).font(.system(size: 14, weight: .semibold)).padding(.leading, 14)
            VStack(spacing: 0) {
                if hardware.hasBattery {
                    row(loc("Battery"), note: loc("When unplugged")) { SetupSwitch(isOn: hiding.peeksOnBattery) }
                }
                row(loc("VPN"), note: loc("When it connects")) { SetupSwitch(isOn: hiding.peeksOnVPN) }
                row(loc("Calendar"), note: loc("10 minutes before an event")) {
                    SetupSwitch(isOn: hiding.peeksBeforeEvents)
                }
                row(loc("Any item"), note: loc("For 5 seconds when its status changes")) {
                    SetupSwitch(isOn: hiding.peeksOnItemChange)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 3)
            .setupCard()
        }
    }

    /// The hiding arrow in the picture, with an example count while "Count on the icon" is on.
    private var toggleMark: MenuBarToggleMark? {
        let hiding = store.settings.hiding
        return hiding.isEnabled ? MenuBarToggleMark(count: hiding.showsHiddenCount ? "3" : nil) : nil
    }

    private func row(_ title: String, note: String? = nil, @ViewBuilder control: () -> some View) -> some View {
        LabeledContent {
            control()
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12.5, weight: .medium))
                if let note {
                    Text(note).font(.system(size: 11)).foregroundStyle(SetupStyle.note)
                }
            }
        }
        .labeledContentStyle(SetupLabeledContentStyle())
        .frame(height: 39)
    }

    /// The key combination, which the Shortcuts page changes.
    private func shortcutChip(_ action: ShortcutAction) -> some View {
        Button(action: openShortcuts) {
            Text(store.settings.shortcuts.shortcut(for: action)?.shownLabel ?? loc("Record Shortcut"))
                .font(.system(size: 11.5, weight: .medium))
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background(SetupStyle.control, in: .rect(cornerRadius: 6))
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
                .background(SetupStyle.control, in: .rect(cornerRadius: 6))
                .contentShape(.rect(cornerRadius: 6))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}
