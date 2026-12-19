import GlassWorkCore
import GlassWorkUI
import SwiftUI

/// What the Dock section's screens have no room for: presets of your own, the schedule, how folders are made and
/// the system Dock's saved settings. Shown in a sheet from "Dock Options…".
struct DockOptionsPane: View {
    let store: SettingsStore

    var body: some View {
        Form {
            DockPresetsSection(store: store)
            DockScheduleSection(store: store)
            Section {
                Text(
                    loc("Drag one app onto another in the Dock to make a folder, or drop an app on a folder to add it.")
                )
                Text(loc("Right-click an empty part of the Dock → New Folder, or an app → Options → Add to Folder."))
            } header: {
                Text(loc("Folders"))
            }
            .font(.callout)
            DockSystemSection(store: store)
        }
        .formStyle(.grouped)
    }
}

/// Dock settings: the presets, to use, save, delete or turn off.
struct DockPresetsSection: View {
    let store: SettingsStore

    private var presets: [DockPreset] {
        DockPresets.offered(in: store.settings.dock)
    }

    private func use(_ preset: DockPreset) {
        let current = presets.first { $0.id == store.settings.dock.activePreset }
        store.update { DockPresets.apply(preset, current: current, to: &$0.dock) }
    }

    private func activate(_ preset: DockPreset) {
        if store.settings.dock.activePreset == preset.id {
            store.update { settings in
                let saved = DockPresets.capture(settings.dock, id: preset.id, name: preset.name)
                DockPresets.store(saved, in: &settings.dock)
            }
        } else {
            use(preset)
        }
    }

    private func presetRow(_ preset: DockPreset) -> some View {
        let dock = store.settings.dock
        let isActive = dock.activePreset == preset.id
        return HStack {
            VStack(alignment: .leading) {
                Text(preset.title)
                Text(loc("\(preset.widgets.count) widgets")).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if isActive {
                Text(loc("In use")).font(.caption).foregroundStyle(Palette.blue)
                Button(loc("Save Changes")) {
                    activate(preset)
                }
            } else {
                Button(loc("Use")) { use(preset) }
            }
            if !preset.isBuiltIn {
                Button(loc("Delete")) { store.update { DockPresets.remove(preset, from: &$0.dock) } }
            } else if DockPresets.isEdited(preset, in: dock) {
                Button(loc("Restore Original")) { store.update { DockPresets.remove(preset, from: &$0.dock) } }
            }
        }
    }

    var body: some View {
        Section {
            KeyboardNavigationRows(presets, activate: activate) { presetRow($0) }
            if let active = presets.first(where: { $0.id == store.settings.dock.activePreset }) {
                Button(loc("Turn Off Presets")) {
                    store.update { DockPresets.turnOff(current: active, in: &$0.dock) }
                }
            }
        } header: {
            Text(loc("Presets"))
        } footer: {
            Text(loc("A preset changes widgets and its own folders. Your apps and stacks stay."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
