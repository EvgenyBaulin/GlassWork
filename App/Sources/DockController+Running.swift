import AppKit
import GlassWorkCore
import SwiftUI

/// The running section: apps that are open and not pinned, and what a click on an app tile does.
extension DockController {
    /// Long enough for a burst of launches (login, a restart) to become one update.
    private static let runningDelay = Duration.milliseconds(120)

    /// Notifications come in bursts, so the list is rebuilt once after they settle. No polling.
    func scheduleRunningRefresh() {
        runningRefresh?.cancel()
        runningRefresh = Task { [weak self] in
            try? await Task.sleep(for: Self.runningDelay)
            guard let self, !Task.isCancelled else { return }
            refreshRunningApps()
        }
    }

    /// Rebuilds the list from what the system reports now.
    func refreshRunningApps() {
        let pinned = state.settings.apps
        var apps: [DockApp] = []
        if state.settings.showsRunningApps {
            for app in pinned where bundleIDs[app.path] == nil {
                bundleIDs[app.path] = Bundle(path: app.path)?.bundleIdentifier
            }
            let infos = NSWorkspace.shared.runningApplications.compactMap(Self.info(of:))
            apps = DockRunningSection.visible(
                infos,
                pinned: pinned,
                pinnedBundleIDs: Set(pinned.compactMap { bundleIDs[$0.path] })
            )
        }
        guard apps != state.runningApps else { return }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            state.runningApps = apps
        } else {
            withAnimation(.easeOut(duration: 0.22)) { state.runningApps = apps }
        }
        place()
        updateReveal()
    }

    private static func info(of running: NSRunningApplication) -> DockRunningInfo? {
        guard let url = running.bundleURL, url.pathExtension == "app" else { return nil }
        let app = DockApp(
            path: url.path(percentEncoded: false),
            name: running.localizedName ?? url.deletingPathExtension().lastPathComponent
        )
        // GlassWork has a Dock icon of its own, so it counts like any other app; one hidden from the Dock does not.
        return DockRunningInfo(
            app: app,
            bundleID: running.bundleIdentifier,
            isRegular: running.activationPolicy == .regular && !running.isTerminated,
            launchDate: running.launchDate
        )
    }

    /// A click on an app tile, by the keys held, as in the system Dock.
    func click(_ app: DockApp, modifiers: DockClickModifiers) {
        let running = runningApp(app)
        let front = NSWorkspace.shared.frontmostApplication
        let isFront = running != nil && running?.processIdentifier == front?.processIdentifier
        switch DockClickAction.route(modifiers: modifiers, isFrontmost: isFront) {
        case .open:
            model.closePanels()
            launch(app)
        case .openHidingFront:
            model.closePanels()
            launch(app)
            if let front, front.processIdentifier != running?.processIdentifier {
                front.hide()
            }
        case .hide:
            running?.hide()
        case .hideOthers:
            model.closePanels()
            if running == nil {
                launch(app)
            } else {
                hideOthers(than: running)
            }
        case .showInFinder:
            NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: app.path)])
        }
    }
}
