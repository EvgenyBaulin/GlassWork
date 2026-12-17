import AppKit
import ApplicationServices
import CoreLocation
import EventKit
import GlassWorkCore
import GlassWorkUI
import SwiftUI
import UserNotifications

/// Reads what macOS allows, without ever asking: every call here only looks.
@MainActor
enum PermissionReader {
    static func granted() async -> Set<Permission> {
        var result = Set<Permission>()
        if MenuBarAllowanceReader.isAllowed {
            result.insert(.menuBar)
        }
        if EKEventStore.authorizationStatus(for: .event) == .fullAccess {
            result.insert(.calendars)
        }
        if EKEventStore.authorizationStatus(for: .reminder) == .fullAccess {
            result.insert(.reminders)
        }
        switch CLLocationManager().authorizationStatus {
        case .authorizedAlways, .authorized: result.insert(.location)
        default: break
        }
        if CGPreflightScreenCaptureAccess() {
            result.insert(.screenRecording)
        }
        if AXIsProcessTrusted() {
            result.insert(.accessibility)
        }
        let notifications = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        if notifications == .authorized || notifications == .provisional {
            result.insert(.notifications)
        }
        if FullDiskAccessProbe.isGranted(open: Self.openForReading) {
            result.insert(.fullDiskAccess)
        }
        if SystemPhotoLibrary().access() == .granted {
            result.insert(.photos)
        }
        if SystemBirthdays().access() == .granted {
            result.insert(.contacts)
        }
        return result
    }

    /// Opens and closes the file. Only opening it tells whether macOS lets this app in.
    private static func openForReading(_ path: String) -> Int32 {
        let descriptor = open(path, O_RDONLY)
        guard descriptor >= 0 else { return errno }
        close(descriptor)
        return 0
    }

    static func openSettings(_ permission: Permission) {
        NSWorkspace.shared.open(permission.settingsURL)
    }
}

/// Whether macOS shows GlassWork's items in the menu bar.
///
/// "Allow in the Menu Bar" off in System Settings hides every item of the app. Its window then stays out of
/// sight. Asking Control Center's own records would mean reading another app's data, which macOS guards with a
/// prompt, so the app looks at its own GlassWork icon instead.
@MainActor
enum MenuBarAllowanceReader {
    /// The GlassWork icon's window, set by the status bar.
    static var hubWindow: () -> NSWindow? = { nil }

    static var isAllowed: Bool {
        guard let window = hubWindow() else { return true }
        // The menu bar is out of sight in a full-screen space; nothing can be told then.
        guard !(NSApp.keyWindow?.styleMask.contains(.fullScreen) ?? false) else { return true }
        // A menu bar that hides itself covers the icon too; that says nothing about the setting.
        guard NSMenu.menuBarVisible() else { return true }
        return window.occlusionState.contains(.visible)
    }
}

struct PermissionsPane: View {
    let store: SettingsStore
    let monitor: SystemMonitor
    @State private var granted: Set<Permission> = []

    var body: some View {
        PermissionsPaneView(rows: rows, open: PermissionReader.openSettings)
            .task { granted = await PermissionReader.granted() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                Task { granted = await PermissionReader.granted() }
            }
    }

    private var rows: [PermissionRowModel] {
        let needed = PermissionNeeds.needed(
            in: store.settings,
            needsFullDiskAccess: monitor.timeMachine?.state == .needsPermission
        )
        return Permission.allCases.map { permission in
            PermissionRowModel(
                permission: permission,
                state: PermissionNeeds.state(
                    isNeeded: needed.contains(permission),
                    isGranted: granted.contains(permission)
                )
            )
        }
    }
}
