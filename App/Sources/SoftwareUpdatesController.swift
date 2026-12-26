import AppKit
import GlassWorkCore
import GlassWorkUI
import Observation

/// Owns automatic checks and the actions that need the app's workspace.
@MainActor
final class SoftwareUpdatesController {
    private let model: UpdatesModel
    private var settings = UpdatesSettings()
    private var schedule = UpdatesSchedule()
    private var moduleEnabled = false
    private var stopped = false
    private lazy var timer = UpdatesTimer { [weak self] in
        await self?.checkAutomatic()
        self?.refreshSchedule()
    }

    private var automaticCheck: Task<Void, Never>?
    private var workspaceObservers: [any NSObjectProtocol] = []
    private var sessionObservers: [any NSObjectProtocol] = []

    init(model: UpdatesModel, store: SettingsStore) {
        self.model = model
        model.exclude = { [weak model] update in
            guard let known = model?.store.knownUpdates else { return }
            store.update { $0.updates.exclude(update.id, known: known) }
        }
        model.open = { action in try await Self.open(action) }
        model.openTerminal = { updates in try await Self.openTerminal(updates) }
        observePauses()
        observeSchedule()
    }

    func apply(_ appSettings: AppSettings) {
        let settings = appSettings.updates
        self.settings = settings
        moduleEnabled = appSettings.module(.updates).map { $0.mode != .off } ?? false
        model.store.apply(settings)
        if !settings.autoCheck || !moduleEnabled { automaticCheck?.cancel() }
        refreshSchedule()
    }

    private func observeSchedule() {
        guard !stopped else { return }
        withObservationTracking {
            refreshSchedule()
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeSchedule() }
        }
    }

    private func refreshSchedule() {
        let busy = model.hasRunningUpdate || model.store.isChecking
        let due = schedule.nextRunDate(
            lastCheck: model.store.lastCheckDate, automatic: settings.autoCheck, moduleEnabled: moduleEnabled,
            interval: settings.checkInterval
        )
        timer.schedule(at: !stopped && !busy && !settings.enabledSources.isEmpty ? due : nil)
    }

    func stop() {
        stopped = true
        timer.schedule(at: nil)
        automaticCheck?.cancel()
        workspaceObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        sessionObservers.forEach(DistributedNotificationCenter.default().removeObserver)
        workspaceObservers = []
        sessionObservers = []
    }

    private func checkAutomatic() async {
        guard !model.hasRunningUpdate, !model.store.isChecking, !settings.enabledSources.isEmpty,
              schedule.isDue(
                  at: Date(), lastCheck: model.store.lastCheckDate,
                  automatic: settings.autoCheck, moduleEnabled: moduleEnabled, interval: settings.checkInterval
              )
        else { return }
        let previousCount = model.count
        let checking = Task { await model.check(ifDue: true) }
        automaticCheck = checking
        await checking.value
        automaticCheck = nil
        guard !Task.isCancelled, !checking.isCancelled, model.count > previousCount else { return }
        await AppModel.notifyIfAllowed(
            title: loc("Updates"), body: loc("\(model.count) updates available"), identifier: "software-updates"
        )
    }

    private func pause(_ reason: String, _ paused: Bool) {
        if paused {
            schedule.pauseReasons.insert(reason)
        } else {
            schedule.pauseReasons.remove(reason)
        }
        model.store.isPaused = !schedule.pauseReasons.isEmpty
        if model.store.isPaused { automaticCheck?.cancel() }
        refreshSchedule()
    }

    private func observePauses() {
        let pairs: [(reason: String, names: [Notification.Name])] = [
            ("sleep", [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification]),
            ("display", [NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification]),
            (
                "session",
                [NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification]
            ),
        ]
        let center = NSWorkspace.shared.notificationCenter
        for pair in pairs {
            for (index, name) in pair.names.enumerated() {
                let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.pause(pair.reason, index == 0) }
                }
                workspaceObservers.append(observer)
            }
        }
        for (name, paused) in [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)] {
            sessionObservers.append(DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name(name), object: nil, queue: .main
            ) { [weak self] _ in MainActor.assumeIsolated { self?.pause("lock", paused) } })
        }
    }

    private static func open(_ action: UpdateAction) async throws {
        switch action {
        case let .openURL(url):
            // Feed data is untrusted: only web pages and the App Store may be opened.
            guard url.scheme?.lowercased() == "https" && url.host != nil || url.scheme?.lowercased() == "macappstore",
                  NSWorkspace.shared.open(url)
            else { throw UpdateError.invalidOutput("Could not open URL") }
        case let .openApp(url):
            guard url.isFileURL, url.pathExtension == "app" else { throw UpdateError.invalidOutput("Not an app") }
            _ = try await NSWorkspace.shared.openApplication(at: url, configuration: .init())
        case let .command(argv, _):
            guard !argv.isEmpty else { throw UpdateError.invalidOutput("Empty command") }
            try await openScript(UpdateAction.terminalScript(commands: [argv], labels: terminalLabels))
        }
    }

    private static func openTerminal(_ updates: [AvailableUpdate]) async throws {
        let commands = updates.compactMap { update -> [String]? in
            if case let .command(argv, _) = update.action { return argv }
            return nil
        }
        guard !commands.isEmpty else { return }
        try await openScript(UpdateAction.terminalScript(
            commands: commands, names: updates.map(\.name), labels: terminalLabels, keepCredentials: true
        ))
    }

    private static var terminalLabels: UpdateTerminalLabels {
        UpdateTerminalLabels(summary: loc("Update summary"), success: loc("Updated"), failure: loc("Update failed"))
    }

    private static func openScript(_ contents: String) async throws {
        guard let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal")
        else { throw UpdateError.invalidOutput("Terminal unavailable") }
        // A private 0700 directory per run; the script removes itself and the directory when it ends.
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "GlassWork-update-\(UUID().uuidString)", directoryHint: .isDirectory)
        let script = directory.appending(path: "update.command")
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700]
            )
            try contents.write(to: script, atomically: false, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
            _ = try await NSWorkspace.shared.open([script], withApplicationAt: terminal, configuration: .init())
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }
}
