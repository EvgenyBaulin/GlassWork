import AppKit
import GlassWorkCore
import GlassWorkUI
import ServiceManagement
import SwiftUI

/// Gives the welcome steps what only the app can do: read and ask for permissions, and start at login.
struct WelcomeView: View {
    let store: SettingsStore
    let monitor: SystemMonitor
    let close: () -> Void
    let leave: (MainSection) -> Void
    @State private var flow: WelcomeFlow
    @State private var granted: Set<Permission> = []
    /// Set once Screen Recording was asked for here: macOS applies it only after a restart.
    @State private var askedForScreenRecording = false

    init(
        store: SettingsStore,
        monitor: SystemMonitor,
        close: @escaping () -> Void,
        leave: @escaping (MainSection) -> Void
    ) {
        self.store = store
        self.monitor = monitor
        self.close = close
        self.leave = leave
        _flow = State(initialValue: WelcomeFlow(
            store: store,
            isLaunchAtLoginOn: SMAppService.mainApp.status == .enabled
        ) { enabled in
            if enabled {
                try? SMAppService.mainApp.register()
            } else {
                try? SMAppService.mainApp.unregister()
            }
        })
    }

    var body: some View {
        WelcomeFlowView(
            flow: flow,
            store: store,
            monitor: monitor,
            granted: granted,
            needsRestart: askedForScreenRecording && !granted.contains(.screenRecording),
            allow: allow,
            restart: AppRelauncher.relaunch,
            close: close,
            leave: leave
        )
        // The answer comes from System Settings or a macOS prompt, so the window looks again on its own.
        .task(id: flow.step) {
            guard flow.step == .access else { return }
            while !Task.isCancelled {
                await refreshGranted()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func allow(_ permission: Permission) {
        if permission == .screenRecording {
            askedForScreenRecording = true
        }
        Task {
            let isNotAsked = await PermissionReader.notAsked().contains(permission)
            await PermissionAsker.fix(permission, isNotAsked: isNotAsked)
            await refreshGranted()
        }
    }

    private func refreshGranted() async {
        let now = await PermissionReader.granted()
        if now != granted {
            granted = now
        }
    }
}
