import GlassWorkCore
import SwiftUI

/// The welcome window: four steps with Back, Skip and Continue. The app supplies what only it can read or do.
public struct WelcomeFlowView: View {
    private let flow: WelcomeFlow
    private let store: SettingsStore
    private let monitor: SystemMonitor
    private let granted: Set<Permission>
    private let needsRestart: Bool
    private let allow: (Permission) -> Void
    private let restart: () -> Void
    /// Closes the window and shows this section of the main window.
    private let leave: (MainSection) -> Void
    var now: Date?
    @Environment(\.hardware) private var hardware

    public init(
        flow: WelcomeFlow,
        store: SettingsStore,
        monitor: SystemMonitor,
        granted: Set<Permission>,
        needsRestart: Bool = false,
        allow: @escaping (Permission) -> Void,
        restart: @escaping () -> Void = {},
        leave: @escaping (MainSection) -> Void
    ) {
        self.flow = flow
        self.store = store
        self.monitor = monitor
        self.granted = granted
        self.needsRestart = needsRestart
        self.allow = allow
        self.restart = restart
        self.leave = leave
    }

    public var body: some View {
        VStack(spacing: 14) {
            Text(loc("Step \(flow.step.rawValue) of \(WelcomeFlow.Step.allCases.count)"))
                .font(.callout)
                .foregroundStyle(.secondary)
            // Centred while it fits; larger text scrolls instead of being cut off.
            GeometryReader { space in
                ScrollView {
                    VStack(spacing: 16) { content }
                        .frame(maxWidth: .infinity, minHeight: space.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            bottomBar
        }
        .padding(28)
        .frame(width: 520, height: 520)
    }

    @ViewBuilder
    private var content: some View {
        switch flow.step {
        case .welcome:
            title(loc("Welcome to GlassWork"))
            text(loc("""
            GlassWork shows how your Mac is doing right in the menu bar at the top of the screen: load, memory, \
            battery. Click the GlassWork icon to open the list with everything else.
            """))
            preview
            Text(loc("Nothing can break: any change can be undone with ⌘Z or reset."))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        case .sets:
            title(loc("What to show"))
            text(loc("Tick what you care about. You can change everything later."))
            OnboardingSetPicker(selected: Binding(get: { flow.sets }, set: { flow.sets = $0 }))
        case .access:
            title(loc("Allow access"))
            text(loc("""
            You can say no: the app keeps working, that part just stays empty. \
            Turn it on later in Settings → Permissions.
            """))
            OnboardingPermissionsView(
                rows: permissionRows,
                needsRestart: needsRestart,
                open: allow,
                restart: restart
            )
        case .done:
            title(loc("All set"))
            text(loc("GlassWork is already in your menu bar. Click any item to see the details."))
            OnboardingSummaryView(
                launchAtLogin: Binding(get: { flow.launchAtLogin }, set: { flow.launchAtLogin = $0 }),
                openApp: { finish(.overview) },
                addWidgets: { finish(.widgets) },
                tryDock: { finish(.dock) }
            )
        }
    }

    private func title(_ string: String) -> some View {
        Text(string)
            .font(.title.weight(.semibold))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func text(_ string: String) -> some View {
        Text(string)
            .multilineTextAlignment(.center)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The menu bar as it is now, with the GlassWork icon circled. Only a few items: the strip is narrow.
    private var preview: some View {
        let available = store.settings.modules.filter { $0.id.isAvailable(on: hardware) }
        let shown = available.filter { $0.mode == .menuBar }.prefix(4)
        return MenuBarBanner(
            store: store,
            monitor: monitor,
            modules: Array(shown) + available.filter { $0.mode == .hubOnly },
            now: now,
            highlightsGlassWork: true
        )
        .allowsHitTesting(false)
    }

    /// Only what the ticked cards need, including the permissions already given.
    private var permissionRows: [PermissionRowModel] {
        let needed = flow.permissions
        return Permission.allCases.filter(needed.contains).map { permission in
            PermissionRowModel(
                permission: permission,
                state: PermissionNeeds.state(isNeeded: true, isGranted: granted.contains(permission))
            )
        }
    }

    /// The last step has its own main button, and nothing left to skip.
    private var bottomBar: some View {
        HStack(spacing: 8) {
            if flow.step != .done {
                Button(loc("Skip")) {
                    flow.skip()
                    leave(.overview)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
            Spacer()
            if flow.step != .welcome {
                Button(loc("Back")) { flow.back() }
            }
            if flow.step != .done {
                Button(loc("Continue")) { flow.next() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .frame(minHeight: 24)
    }

    private func finish(_ section: MainSection) {
        flow.finish()
        leave(section)
    }
}
