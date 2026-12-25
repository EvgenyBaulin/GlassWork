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

    /// Permissions macOS has never asked about. Those can bring up the macOS prompt.
    static func notAsked() async -> Set<Permission> {
        var result = Set<Permission>()
        if EKEventStore.authorizationStatus(for: .event) == .notDetermined {
            result.insert(.calendars)
        }
        if EKEventStore.authorizationStatus(for: .reminder) == .notDetermined {
            result.insert(.reminders)
        }
        if CLLocationManager().authorizationStatus == .notDetermined {
            result.insert(.location)
        }
        if await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .notDetermined {
            result.insert(.notifications)
        }
        if SystemPhotoLibrary().access() == .notAsked {
            result.insert(.photos)
        }
        if SystemBirthdays().access() == .notAsked {
            result.insert(.contacts)
        }
        return result
    }

    static func openSettings(_ permission: Permission) {
        NSWorkspace.shared.open(permission.settingsURL)
    }
}

/// Brings a permission that is not granted to where the user can allow it. Only a button leads here.
@MainActor
enum PermissionAsker {
    /// Keeps the location manager alive while macOS shows its prompt.
    private static var locationManager: CLLocationManager?

    static func fix(_ permission: Permission, isNotAsked: Bool) async {
        // A granted permission is only shown in System Settings: clearing its record would take it away.
        if await PermissionReader.granted().contains(permission) {
            PermissionReader.openSettings(permission)
            return
        }
        switch PermissionFix.fix(for: permission, isNotAsked: isNotAsked) {
        case .ask:
            await ask(permission)
        case .resetAndAsk:
            if let service = permission.privacyService {
                await resetRecord(service)
            }
            await ask(permission)
        case .openSettings:
            PermissionReader.openSettings(permission)
        }
    }

    private static func ask(_ permission: Permission) async {
        switch permission {
        case .calendars: _ = try? await EKEventStore().requestFullAccessToEvents()
        case .reminders: _ = try? await EKEventStore().requestFullAccessToReminders()
        case .location:
            let manager = CLLocationManager()
            locationManager = manager
            manager.requestWhenInUseAuthorization()
        case .notifications:
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        case .photos: _ = await SystemPhotoLibrary().requestAccess()
        case .contacts: _ = await SystemBirthdays().requestAccess()
        case .accessibility:
            // These two only add the app to the list; the switch itself is in System Settings.
            Accessibility.requestAccess()
            PermissionReader.openSettings(permission)
        case .screenRecording:
            CGRequestScreenCaptureAccess()
            PermissionReader.openSettings(permission)
        case .menuBar, .fullDiskAccess:
            PermissionReader.openSettings(permission)
        }
    }

    /// Clears this app's own record of one permission, so that macOS asks again for the current build.
    private static func resetRecord(_ service: String) async {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        _ = try? await ProcessRunner().run("/usr/bin/tccutil", arguments: ["reset", service, bundleID], timeout: 5)
    }
}

/// Starts GlassWork again: Screen Recording applies only to a newly started app.
@MainActor
enum AppRelauncher {
    static func relaunch() {
        let path = Bundle.main.bundleURL.path(percentEncoded: false)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        // Waits for this process to end, then opens the app again. It outlives the app, so it cannot go
        // through ProcessRunner, which waits for the command it starts.
        process.arguments = [
            "-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$2\"",
            "relaunch", String(ProcessInfo.processInfo.processIdentifier), path,
        ]
        guard (try? process.run()) != nil else { return }
        NSApp.terminate(nil)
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

/// The Shortcuts page, told whether Text Capture may read the screen yet.
struct ShortcutsSettingsPane: View {
    let store: SettingsStore
    let shortcuts: ShortcutCenter
    @State private var isGranted = true
    @State private var isAsked = false

    var body: some View {
        ShortcutsPane(
            store: store,
            refused: shortcuts.refused,
            screenRecording: isGranted ? .granted : isAsked ? .needsRestart : .missing,
            allowScreenRecording: {
                isAsked = true
                Task { await PermissionAsker.fix(.screenRecording, isNotAsked: false) }
            },
            restart: AppRelauncher.relaunch
        ) { shortcuts.setRecording($0) }
            .task {
                while !Task.isCancelled {
                    isGranted = CGPreflightScreenCaptureAccess()
                    try? await Task.sleep(for: .seconds(2))
                }
            }
    }
}

struct PermissionsPane: View {
    let store: SettingsStore
    let monitor: SystemMonitor
    @State private var granted: Set<Permission> = []
    @State private var notAsked: Set<Permission> = []
    /// Set once Screen Recording was asked for in this run: macOS applies it only after a restart.
    @State private var askedForScreenRecording = false

    var body: some View {
        PermissionsPaneView(
            rows: rows,
            needsRestart: askedForScreenRecording && !granted.contains(.screenRecording),
            open: { permission in
                if permission == .screenRecording {
                    askedForScreenRecording = true
                }
                Task {
                    await PermissionAsker.fix(permission, isNotAsked: notAsked.contains(permission))
                    await refresh()
                }
            },
            restart: AppRelauncher.relaunch
        )
        // System Settings changes these while the page is open, and it does not always tell the app:
        // the page looks again every two seconds while it is on screen.
        .task {
            while !Task.isCancelled {
                await refresh()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func refresh() async {
        let nowGranted = await PermissionReader.granted()
        let nowNotAsked = await PermissionReader.notAsked()
        if nowGranted != granted {
            granted = nowGranted
        }
        if nowNotAsked != notAsked {
            notAsked = nowNotAsked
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
