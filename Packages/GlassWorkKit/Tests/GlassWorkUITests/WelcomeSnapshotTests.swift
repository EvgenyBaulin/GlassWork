import AppKit
import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// The welcome's four steps and what else a new user meets first, in both languages and themes.
/// Pixel snapshots depend on the exact macOS and Xcode version, so they run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct WelcomeSnapshotTests {
    private nonisolated static let cases: [(AppLanguage, Bool)] = [
        (.english, false), (.english, true), (.russian, false), (.russian, true),
    ]
    /// 2 November 2026, 09:41 UTC.
    private let now = Date(timeIntervalSince1970: 1_793_612_460)

    private func flow(sets: Set<OnboardingSet>, step: WelcomeFlow.Step) -> (WelcomeFlow, SettingsStore) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "GlassWorkWelcome-\(UUID().uuidString)")
        let store = SettingsStore(file: SettingsFile(url: folder.appending(path: "settings.json")))
        let flow = WelcomeFlow(store: store, isLaunchAtLoginOn: false) { _ in }
        flow.sets = sets
        while flow.step != step, flow.step != .done {
            flow.next()
        }
        return (flow, store)
    }

    private func check(
        _ view: @autoclosure () -> some View,
        name: String,
        language: AppLanguage,
        dark: Bool,
        hardware: HardwareAvailability = .all,
        testName: String = #function
    ) {
        AppLocalization.$override.withValue(language) {
            let localized = view()
                .environment(\.locale, Locale(identifier: language == .russian ? "ru_RU" : "en_US"))
                .environment(\.timeZone, .gmt)
                .environment(\.hardware, hardware)
            snapshotPanel(
                localized,
                name: "\(name)-\(language == .russian ? "ru" : "en")",
                dark: dark,
                testName: testName
            )
        }
    }

    private func window(
        sets: Set<OnboardingSet>,
        step: WelcomeFlow.Step,
        granted: Set<Permission> = [],
        needsRestart: Bool = false
    ) -> some View {
        let (flow, store) = flow(sets: sets, step: step)
        var view = WelcomeFlowView(
            flow: flow,
            store: store,
            // Stopped: the readings stay empty on every machine.
            monitor: SystemMonitor(),
            granted: granted,
            needsRestart: needsRestart,
            allow: { _ in },
            leave: { _ in }
        )
        view.now = now
        return view
    }

    @Test(arguments: cases)
    func welcome(language: AppLanguage, dark: Bool) {
        check(window(sets: [.mac], step: .welcome), name: "welcome", language: language, dark: dark)
    }

    @Test(arguments: cases)
    func whatToShow(language: AppLanguage, dark: Bool) {
        check(window(sets: [.mac], step: .sets), name: "sets", language: language, dark: dark)
    }

    /// A desktop Mac: neither the first step nor the sets mention a battery.
    @Test(arguments: cases)
    func withoutBattery(language: AppLanguage, dark: Bool) {
        for (step, name) in [(WelcomeFlow.Step.welcome, "welcome"), (.sets, "sets")] {
            check(
                window(sets: [.mac], step: step),
                name: "desktop-\(name)", language: language, dark: dark,
                hardware: HardwareAvailability(hasBattery: false)
            )
        }
    }

    @Test(arguments: cases)
    func access(language: AppLanguage, dark: Bool) {
        check(
            window(sets: [.mac, .day], step: .access, granted: [.calendars]),
            name: "access", language: language, dark: dark
        )
    }

    @Test(arguments: cases)
    func allSet(language: AppLanguage, dark: Bool) {
        check(window(sets: [.mac], step: .done), name: "done", language: language, dark: dark)
    }

    /// The tallest access step. No card asks to record the screen, so the card to restart stays away even when the
    /// app says it was asked for.
    @Test(arguments: cases)
    func accessWithRestart(language: AppLanguage, dark: Bool) {
        check(
            window(sets: [.mac, .day, .developer], step: .access, needsRestart: true),
            name: "access-restart", language: language, dark: dark
        )
    }

    @Test(arguments: cases)
    func permissionsPage(language: AppLanguage, dark: Bool) {
        let rows = [
            PermissionRowModel(permission: .calendars, state: .granted),
            PermissionRowModel(permission: .accessibility, state: .notGranted),
            PermissionRowModel(permission: .screenRecording, state: .notGranted),
            PermissionRowModel(permission: .fullDiskAccess, state: .notNeeded),
        ]
        check(
            PermissionsPaneView(rows: rows) { _ in }.frame(width: 680, height: 420, alignment: .top),
            name: "permissions", language: language, dark: dark
        )
    }

    /// The Text Capture shortcut without Screen Recording, and right after asking for it.
    @Test(arguments: cases)
    func textCaptureAccess(language: AppLanguage, dark: Bool) {
        let store = flow(sets: [], step: .welcome).1
        for (access, name) in [(ScreenRecordingAccess.missing, "missing"), (.needsRestart, "restart")] {
            check(
                ShortcutsPane(store: store, refused: [], screenRecording: access) { _ in }
                    .frame(width: 680, height: 320),
                name: "textCapture-\(name)", language: language, dark: dark
            )
        }
    }

    @Test(arguments: cases)
    func undoHint(language: AppLanguage, dark: Bool) {
        check(SettingsUndoHint().padding(8), name: "undoHint", language: language, dark: dark)
    }
}
