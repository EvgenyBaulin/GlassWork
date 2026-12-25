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
    /// "Done": closes the window and opens nothing.
    private let close: () -> Void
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
        close: @escaping () -> Void = {},
        leave: @escaping (MainSection) -> Void
    ) {
        self.flow = flow
        self.store = store
        self.monitor = monitor
        self.granted = granted
        self.needsRestart = needsRestart
        self.allow = allow
        self.restart = restart
        self.close = close
        self.leave = leave
    }

    public var body: some View {
        VStack(spacing: 14) {
            Text(loc("Step \(flow.step.rawValue) of \(WelcomeFlow.Step.allCases.count)"))
                .font(.callout)
                .foregroundStyle(.secondary)
            // The title stays at one height on every step; larger text scrolls instead of being cut off.
            GeometryReader { space in
                ScrollView {
                    VStack(spacing: 16) { content }
                        .padding(.top, 24)
                        .frame(maxWidth: .infinity, minHeight: space.size.height, alignment: .top)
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
            text(introduction)
            preview
            Text(loc("Nothing can break: any change can be undone with Command-Z or reset."))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        case .sets:
            title(loc("What to show"))
            text(loc("Pick one or more. You can change this later."))
            OnboardingSetPicker(selected: Binding(get: { flow.sets }, set: { flow.sets = $0 }))
        case .access:
            title(loc("Allow access"))
            text(loc("""
            You can say no: the app keeps working, that part just stays empty. \
            Turn it on later in Settings → Permissions.
            """))
            OnboardingPermissionsView(
                rows: permissionRows,
                // Only while the row it belongs to is here: the step may no longer ask for the screen.
                needsRestart: needsRestart && flow.permissions.contains(.screenRecording),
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

    /// A Mac without a battery hears nothing about one.
    private var introduction: String {
        hardware.hasBattery
            ? loc("""
            GlassWork shows how your Mac is doing right in the menu bar at the top of the screen: load, memory, \
            battery. Click the GlassWork icon to open the list with everything else.
            """)
            : loc("""
            GlassWork shows how your Mac is doing right in the menu bar at the top of the screen: load and memory. \
            Click the GlassWork icon to open the list with everything else.
            """)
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

    /// An example of the menu bar, with the GlassWork icon circled and named. The figures are made up: the
    /// picture must look the same before the first reading has arrived.
    private var preview: some View {
        MenuBarBanner(
            store: store,
            monitor: monitor,
            modules: [],
            now: now,
            highlightsGlassWork: true,
            samples: sampleItems,
            caption: loc("This is the GlassWork icon — click it")
        )
        .allowsHitTesting(false)
    }

    private var sampleItems: [MenuBarSample] {
        var items = [
            MenuBarSample(.cpu, ItemContent(figure: Format.percent(0.42), template: Format.percent(1))),
            MenuBarSample(.memory, ItemContent(figure: Format.percent(0.63), template: Format.percent(1))),
        ]
        if hardware.hasBattery {
            var battery = ItemContent(figure: Format.percent(0.82), template: Format.percent(1))
            battery.glyph = .battery(level: 0.82, state: .discharging)
            items.append(MenuBarSample(.battery, battery))
        }
        return items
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

    /// The last step has nothing left to skip, and ends with Done.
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
            } else {
                Button(loc("Done")) {
                    flow.finish()
                    close()
                }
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
