import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// The Settings pages in the main window's content area (680 × 596 under the header).
/// Pixel snapshots depend on the exact macOS and Xcode version, so they run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct SettingsPagesSnapshotTests {
    /// 31 October 2026, 03:12 in the fixture's time zone.
    private let lastBuild = Date(timeIntervalSince1970: 1_793_416_320)
    private let nextCheck = Date(timeIntervalSince1970: 1_793_880_000)

    private func page(_ content: some View, dark: Bool) -> some View {
        content
            .frame(width: 680, height: 596, alignment: .top)
            .background {
                ZStack {
                    SetupWallpaper(angle: 135.80693)
                    MainChrome.windowFill
                }
            }
            .environment(\.locale, Locale(identifier: "en_US"))
            .environment(\.timeZone, TimeZone(identifier: "UTC")!)
            .environment(\.colorScheme, dark ? .dark : .light)
    }

    private var updates: AutoUpdateStatus {
        AutoUpdateStatus(isInstalled: true, lastBuild: lastBuild, nextCheck: nextCheck, nextBuild: nextCheck)
    }

    @Test(arguments: [true, false])
    func general(dark: Bool) {
        let content = SettingsPageScroll {
            SettingsGroup("Startup") {
                SettingsToggleRow(
                    "Launch at login",
                    caption: "GlassWork starts by itself when you turn the Mac on",
                    isOn: .constant(true)
                )
            }
            RegionalSection(
                settings: .constant(RegionalSettings()),
                temperature: .constant(.system),
                runningLanguage: .system
            )
            AutoUpdateSection(
                status: updates, hasLog: true, usesLocalBuild: true, checkoutPath: "~/Developer/GlassWork",
                viewLog: {}
            ) {}
        }
        snapshotPanel(page(content, dark: dark), name: "general", dark: dark)
    }

    @Test(arguments: [true, false])
    func generalFile(dark: Bool) {
        let content = SettingsPageScroll {
            SettingsFileSection(
                path: "~/Library/Application Support/GlassWork/settings.json",
                backups: [SettingsBackupRow(id: "1", title: "31 Oct 2026 at 03:12") {}],
                error: nil,
                reveal: {}, reload: {}, export: {}, importFile: {}, reset: {}
            )
        }
        snapshotPanel(page(content, dark: dark), name: "general-file", dark: dark)
    }

    /// settings.json cannot be read: the reason, and the two ways out.
    @Test(arguments: [true, false])
    func generalFileUnreadable(dark: Bool) {
        let content = SettingsPageScroll {
            SettingsFileSection(
                path: "~/Library/Application Support/GlassWork/settings.json",
                backups: [],
                error: "The data couldn’t be read because it isn’t in the correct format.",
                isUnreadable: true,
                reveal: {}, reload: {}, export: {}, importFile: {}, reset: {}
            )
        }
        snapshotPanel(page(content, dark: dark), name: "general-file-unreadable", dark: dark)
    }

    @Test(arguments: [true, false])
    func permissions(dark: Bool) {
        let rows = [
            PermissionRowModel(permission: .calendars, state: .granted),
            PermissionRowModel(permission: .reminders, state: .notGranted),
            PermissionRowModel(permission: .contacts, state: .notNeeded),
            PermissionRowModel(permission: .location, state: .granted),
            PermissionRowModel(permission: .accessibility, state: .notGranted),
            PermissionRowModel(permission: .fullDiskAccess, state: .notNeeded),
            PermissionRowModel(permission: .screenRecording, state: .notNeeded),
        ]
        snapshotPanel(page(PermissionsPaneView(rows: rows) { _ in }, dark: dark), name: "permissions", dark: dark)
    }

    /// Screen Recording was allowed in this run: the page offers to start GlassWork again.
    @Test(arguments: [true, false])
    func permissionsRestart(dark: Bool) {
        let rows = [
            PermissionRowModel(permission: .calendars, state: .granted),
            PermissionRowModel(permission: .screenRecording, state: .notGranted),
        ]
        let view = PermissionsPaneView(rows: rows, needsRestart: true, open: { _ in }, restart: {})
        snapshotPanel(page(view, dark: dark), name: "permissions-restart", dark: dark)
    }

    @Test(arguments: [true, false])
    func about(dark: Bool) {
        // Stands in for the app icon, which the app reads from its bundle.
        let icon = RoundedRectangle(cornerRadius: 24)
            .fill(LinearGradient(
                colors: [
                    .init(red: 46 / 255, green: 58 / 255, blue: 140 / 255),
                    .init(red: 201 / 255, green: 162 / 255, blue: 212 / 255),
                ],
                startPoint: .topLeading, endPoint: .bottomTrailing
            ))
            .frame(width: 100, height: 100)
        let image = Image(nsImage: ImageRenderer(content: icon).nsImage ?? NSImage())
        let content = AboutPageView(icon: image, version: "1.0", build: "2026.10.31")
        snapshotPanel(page(content, dark: dark), name: "about", dark: dark)
    }
}
