import AppKit
import GlassWorkCore
@testable import GlassWorkUI
import SnapshotTesting
import SwiftUI
import Testing

/// Pixel snapshots depend on the exact macOS and Xcode version, so they run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct GeneralSettingsSnapshotTests {
    private let rows = [
        PermissionRowModel(permission: .calendars, state: .granted),
        PermissionRowModel(permission: .reminders, state: .notGranted),
        PermissionRowModel(permission: .location, state: .notNeeded),
        PermissionRowModel(permission: .screenRecording, state: .notGranted),
    ]

    @Test(arguments: [true, false])
    func onboardingSets(dark: Bool) {
        let view = OnboardingSetPicker(selected: .constant([.developer, .mac]))
            .padding(24)
            .frame(width: 480, height: 280)
        snapshotPanel(view, name: "sets", dark: dark)
    }

    @Test(arguments: [true, false])
    func onboardingPermissions(dark: Bool) {
        let view = OnboardingPermissionsView(rows: Array(rows.prefix(2))) { _ in }
            .padding(24)
            .frame(width: 480, height: 160)
        snapshotPanel(view, name: "onboardingPermissions", dark: dark)
    }

    @Test(arguments: [true, false])
    func onboardingSummary(dark: Bool) {
        let view = OnboardingSummaryView(
            sets: [.developer, .mac],
            launchAtLogin: .constant(true),
            openSettings: {},
            addWidgets: {}
        )
        .padding(24)
        .frame(width: 480, height: 240)
        snapshotPanel(view, name: "summary", dark: dark)
    }
}
