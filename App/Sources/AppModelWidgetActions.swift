import AppKit
import GlassWorkCore
import GlassWorkUI
import WidgetKit

/// Actions that widgets ask for.
extension AppModel {
    var commandOutputs: CommandOutputFiles { CommandOutputFiles() }

    /// For a click on a system widget, whose frame the app never learns.
    func showPanelAtPointer(_ module: ModuleID) {
        showPanel(module, beside: CGRect(origin: NSEvent.mouseLocation, size: .zero))
    }

    func copyToPasteboard(_ text: String) {
        clipboard.copy(text)
    }

    /// Dock-only widgets have no page of their own: the Endpoints list and the Photo Frame folder are edited with the
    /// widgets.
    func showSettingsForDockOnly(_ module: ModuleID) {
        if [.github, .simulators].contains(module) {
            settingsNavigation.selection = .module(module)
            showMainWindow(.menuBar)
            return
        }
        settingsNavigation.selection = [.endpoints, .photoFrame].contains(module) ? .widgets : .dock
        showMainWindow(.settings)
    }

    /// Commands from WidgetKit arrive through the shared container; a leftover from before launch is dropped.
    func observeWidgetCommands() {
        monitor.activity.onCommandOutput = { [weak self] id, output in
            guard let self, store.settings.widgets.commands.contains(where: { $0.id == id }) else { return }
            commandOutputs.save(output, for: id)
        }
        _ = WidgetCommandInbox().drain()
        WidgetCommandSignal.observe { [weak self] in
            MainActor.assumeIsolated { self?.handleWidgetCommands() }
        }
    }

    func handleWidgetCommands() {
        for command in WidgetCommandInbox().drain() {
            perform(command.action)
        }
    }

    /// Does what a widget button asks. Nothing here trusts the request: each case checks it against current state.
    func perform(_ action: WidgetCommand.Action) {
        switch action {
        case .toggleFanMax, .setFanMode, .selectFanPreset, .setFanCustom:
            fans.perform(action)
        case let .setTodo(id, completed):
            if let item = monitor.agenda.todos.first(where: { $0.id == id }) {
                monitor.agenda.setCompleted(item, completed)
            }
        case let .startTimer(seconds):
            if (1 ... 86400).contains(seconds) {
                monitor.everyday.startTimer(title: loc("Timer"), duration: seconds)
            }
        case let .toggleTimer(id):
            monitor.everyday.update { data in
                if let index = data.timers.firstIndex(where: { $0.id == id }) {
                    data.timers[index].togglePause(at: Date())
                }
            }
        case let .eject(path):
            if monitor.ejectableVolumes.contains(where: { $0.path == path }) {
                try? NSWorkspace.shared.unmountAndEjectDevice(at: URL(filePath: path))
            }
        case let .runCommand(id):
            runCommand(id, action: action)
            return
        case .stopCommand, .copyCommandOutput, .showCommandOutput, .openCommandInTerminal, .checkEndpoints,
             .refreshDocker,
             .selectGitRepository, .copyDevServer, .revealDevServer:
            performDeveloper(action)
            return
        case let .setTopAppsRanking(ranking):
            store.update(undoable: false) { settings in
                settings.update(.cpu) { TopAppsOptions.set(ranking, in: &$0.options) }
            }
        }
        widgetsChanged(by: action)
    }

    /// Actions of the developer widgets. Each one writes the widget again once it is done.
    private func performDeveloper(_ action: WidgetCommand.Action) {
        switch action {
        case let .stopCommand(id):
            monitor.activity.stop(id)
        case let .copyCommandOutput(id):
            guard store.settings.widgets.commands.contains(where: { $0.id == id }) else { return }
            if let output = commandOutputs.read(id) ?? monitor.activity.commandResults[id]?.output {
                clipboard.copy(output)
            }
        case let .showCommandOutput(id):
            guard store.settings.widgets.commands.contains(where: { $0.id == id }) else { return }
            let file = commandOutputs.url(for: id)
            if FileManager.default.fileExists(atPath: file.path) {
                NSWorkspace.shared.open(file)
            }
        case let .openCommandInTerminal(id):
            openInTerminal(id)
        case .checkEndpoints:
            checkEndpointsNow(action: action)
            return
        case .refreshDocker:
            Task {
                await monitor.developer.refreshDocker()
                widgetsChanged(by: action)
            }
            return
        case let .selectGitRepository(path):
            if monitor.developer.git?.repositories.contains(where: { $0.path == path }) == true {
                widgetGitSelection = path
            }
        case let .copyDevServer(id):
            if let server = monitor.developer.devServers?.servers.first(where: { $0.id == id }) {
                clipboard.copy(server.copyText)
            }
        case let .revealDevServer(id):
            revealDevServer(id)
        default:
            break
        }
        widgetsChanged(by: action)
    }

    /// A command marked "ask first" never runs from a widget, where a stray click would be enough.
    private func runCommand(_ id: UUID, action: WidgetCommand.Action) {
        guard let command = store.settings.widgets.commands.first(where: { $0.id == id && !$0.asksFirst })
        else { return }
        Task {
            let run = Task { await monitor.activity.run(command) }
            // Let the run begin, so the widget can show it running before it ends.
            await Task.yield()
            widgetsChanged(by: action)
            await run.value
            widgetsChanged(by: action)
        }
    }

    private func checkEndpointsNow(action: WidgetCommand.Action) {
        Task {
            await monitor.activity.check(store.settings.widgets.endpoints, force: true)
            widgetsChanged(by: action)
        }
    }

    /// Runs the saved command in Terminal, where its whole output can be read. A command that asks first never
    /// starts from a widget.
    private func openInTerminal(_ id: UUID) {
        guard let command = store.settings.widgets.commands.first(where: { $0.id == id && !$0.asksFirst })
        else { return }
        let file = FileManager.default.temporaryDirectory.appending(path: "GlassWork-\(id.uuidString).command")
        do {
            try CommandRunner.terminalScript(for: command).write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
            NSWorkspace.shared.open(file)
        } catch {
            return
        }
    }

    private func revealDevServer(_ id: String) {
        guard let path = monitor.developer.devServers?.servers.first(where: { $0.id == id })?.directory else { return }
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), isFolder.boolValue else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: path)])
    }

    /// Without this the widget would keep showing the old state until the next minute.
    private func widgetsChanged(by action: WidgetCommand.Action) {
        guard writeWidgetSnapshot() else { return }
        for kind in action.affectedKinds {
            WidgetCenter.shared.reloadTimelines(ofKind: kind.rawValue)
        }
    }
}

extension AppModel {
    /// With the icon hidden GlassWork runs as a menu bar app: the menu bar, widgets, Dock and island keep working,
    /// and its window opens from the Hub or the menu bar item.
    static func applyDockIcon(shows: Bool) {
        let policy: NSApplication.ActivationPolicy = shows ? .regular : .accessory
        guard NSApp.activationPolicy() != policy else { return }
        let hadKeyWindow = NSApp.keyWindow != nil
        NSApp.setActivationPolicy(policy)
        // Turning the icon off deactivates the app; the window the switch was flipped in stays in front.
        if hadKeyWindow {
            NSApp.activate()
        }
    }
}
