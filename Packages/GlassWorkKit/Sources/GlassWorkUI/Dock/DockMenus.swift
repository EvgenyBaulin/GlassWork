import GlassWorkCore
import SwiftUI

public extension DockPreset {
    /// The name to show. A built-in's is translated, and the owner's stays as typed.
    var title: String {
        switch DockPresetID(rawValue: id) {
        case .everyday: loc("Preset everyday")
        case .developer: loc("Preset developer")
        case .productivity: loc("Preset productivity")
        case .student: loc("Preset student")
        case .systemMonitor: loc("Preset system monitor")
        case nil: name
        }
    }

    /// One line about what a built-in preset puts in the Dock. Nil for the owner's presets and for a built-in
    /// whose widgets were changed, where the line would no longer be true.
    var summary: String? {
        guard let id = DockPresetID(rawValue: id),
              widgets.filter({ $0 != .battery })
              == DockPresets.builtIn(id, exists: { _ in false }).widgets.filter({ $0 != .battery })
        else { return nil }
        return switch id {
        case .everyday: loc("Clocks, calendar, music and notes")
        case .developer: loc("Servers, Git, Docker and AI tools")
        case .productivity: loc("Meetings, reminders, timers and clipboard")
        case .student: loc("Calendar, timers and countdown")
        case .systemMonitor: loc("Load, network and disk")
        }
    }
}

public extension DockPresets {
    /// Every preset on offer, on this Mac and in this language. A Mac without a battery gets no Battery widget.
    static func offered(
        in dock: DockSettings,
        hardware: HardwareAvailability = .current
    ) -> [DockPreset] {
        var presets = all(in: dock, exists: { FileManager.default.fileExists(atPath: $0) }, title: folderTitle)
        if !hardware.hasBattery {
            for index in presets.indices {
                presets[index].widgets.removeAll { $0 == .battery }
            }
        }
        return presets
    }

    /// The key is built first: written inside the value it would become "Folder %@", which is not in the catalog.
    internal static func folderTitle(_ name: String) -> String {
        let key = "Folder \(name)"
        return loc(String.LocalizationValue(key))
    }
}

/// Right-click on an app. Holding ⌥ swaps Hide and Quit for their stronger forms, as in the system Dock.
struct DockAppMenu: View {
    let app: DockApp
    let actions: DockActions
    /// The Dock's folders. Nil inside a folder's card, where the app is not on the bar and has no Options.
    var folders: [AppFolder]?
    /// False for an app that is only running or was used lately: Keep in Dock then pins it.
    var isPinned = true
    /// Windows minimised into this app's tile.
    var minimized: [DockMinimizedWindow] = []
    /// Opens a card by item id, for a folder that has just been made.
    var openCard: (String) -> Void = { _ in }

    var body: some View {
        let commands = actions.commands(app)
        if commands.contains(.open) {
            button(loc("Open"), .open)
        }
        if let folders, !app.isFinder {
            if isPinned {
                options(folders)
            } else {
                Button(loc("Keep in Dock")) { actions.update { DockLayout.pinning(app, in: $0) } }
            }
            Divider()
        }
        minimizedList()
        if commands.contains(.showAllWindows) {
            windowList()
            if actions.canOpenNewWindow(app) {
                Button(loc("New Window")) { actions.newWindow(app) }
            }
            button(loc("Show All Windows"), .showAllWindows)
        }
        if commands.contains(.hide) {
            button(loc("Hide"), .hide).modifierKeyAlternate(.option) {
                button(loc("Hide Others"), .hideOthers)
            }
            Divider()
        }
        if folders == nil || app.isFinder || !isPinned {
            button(loc("Show in Finder"), .showInFinder)
        }
        if commands.contains(.quit) {
            Divider()
            button(loc("Quit"), .quit).modifierKeyAlternate(.option) {
                button(loc("Force Quit"), .forceQuit)
            }
        }
    }

    /// One line per window: its title, or "Window 2" when the title cannot be read.
    @ViewBuilder
    private func windowList() -> some View {
        // Minimised ones have lines of their own above.
        let windows = actions.windows(app).filter { window in
            !minimized.contains { $0.frame == window.bounds && (window.title == nil || $0.title == window.title) }
        }
        if !windows.isEmpty {
            ForEach(windows) { window in
                Button(window.title ?? loc("Window \(window.number)")) { actions.raiseWindow(app, window) }
            }
            Divider()
        }
    }

    /// A click brings the window back; ⌥ turns the line into Close.
    @ViewBuilder
    private func minimizedList() -> some View {
        if !minimized.isEmpty {
            Section(loc("Minimized Windows")) {
                ForEach(minimized) { window in
                    Button(window.name) { actions.restoreWindow(window) }
                        .modifierKeyAlternate(.option) {
                            Button(loc("Close \(window.name)")) { actions.closeWindow(window) }
                        }
                }
            }
            Divider()
        }
    }

    private func button(_ title: String, _ command: DockAppCommand) -> some View {
        Button(title) { actions.perform(command, app) }
    }

    /// Everything here stays in the Dock's own settings. Open at Login is left out: another app's login item can
    /// only be set by writing to the system or by scripting System Events, which raises a prompt.
    private func options(_ folders: [AppFolder]) -> some View {
        Menu(loc("Options")) {
            Toggle(loc("Keep in Dock"), isOn: Binding(
                get: { isPinned },
                set: { keep in
                    if keep {
                        actions.update { DockLayout.pinning(app, in: $0) }
                    } else {
                        remove()
                    }
                }
            ))
            button(loc("Show in Finder"), .showInFinder)
            Divider()
            Menu(loc("Add to Folder")) {
                ForEach(folders) { folder in
                    Button(folder.name) { actions.update { DockLayout.drop(app, into: folder, in: $0) } }
                }
                if !folders.isEmpty {
                    Divider()
                }
                Button(loc("New Folder…")) { makeFolder() }
            }
            Divider()
            Button(loc("Remove from Dock")) { remove() }
        }
    }

    private func remove() {
        actions.update { DockLayout.removing(.app(app), from: $0) }
    }

    /// Opens at once, for the name to be typed.
    private func makeFolder() {
        let folder = AppFolder(name: loc("New Folder"), apps: [app])
        actions.update { DockLayout.replacing(app, with: folder, in: $0) }
        openCard(DockItem.folder(folder).id)
    }
}

/// Right-click on empty space in the Dock.
struct DockBackgroundMenu: View {
    let settings: DockSettings
    let actions: DockActions
    /// Opens a card by item id, for a folder that has just been made.
    let openCard: (String) -> Void

    var body: some View {
        Button(settings.magnifies ? loc("Turn Magnification Off") : loc("Turn Magnification On")) {
            actions.change { $0.magnifies.toggle() }
        }
        Button(settings.autoHides ? loc("Turn Hiding Off") : loc("Turn Hiding On")) {
            actions.change { $0.autoHides.toggle() }
        }
        Menu(loc("Position on Screen")) {
            ForEach(DockPosition.allCases, id: \.self) { position in
                Toggle(position.title, isOn: Binding(
                    get: { settings.position == position },
                    set: { _ in actions.change { $0.position = position } }
                ))
            }
        }
        Divider()
        Button(loc("New Folder")) { makeFolder() }
        presets
        Divider()
        Button(loc("Dock Settings…")) { actions.openSettings() }
    }

    private var presets: some View {
        Menu(loc("Presets")) {
            Toggle(loc("No Preset"), isOn: Binding(
                get: { settings.activePreset == nil },
                set: { _ in actions.turnOffPreset?() }
            ))
            Divider()
            ForEach(actions.presets()) { preset in
                // Choosing the preset in use again turns presets off.
                Toggle(preset.title, isOn: Binding(
                    get: { settings.activePreset == preset.id },
                    set: { isOn in isOn ? actions.applyPreset(preset) : actions.turnOffPreset?() }
                ))
            }
            Divider()
            Button(loc("Save Current as Preset…")) { actions.savePreset() }
            Button(loc("Edit Presets…")) { actions.openSettings() }
        }
    }

    private func makeFolder() {
        let folder = DockLayout.newFolder(named: loc("New Folder"), in: settings.items)
        actions.update { DockLayout.addingFolder(folder, to: $0) }
        openCard(DockItem.folder(folder).id)
    }
}
