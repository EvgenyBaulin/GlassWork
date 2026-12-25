import GlassWorkCore
import SwiftUI

public extension OnboardingSet {
    var title: String {
        switch self {
        case .mac: loc("My Mac")
        case .day: loc("My day")
        case .developer: loc("For programmers")
        }
    }

    /// What the set shows on this Mac: no battery, no word about one.
    func summary(hasBattery: Bool) -> String {
        switch self {
        case .mac where hasBattery: loc("Load, memory, disk, network, battery, temperature")
        case .mac: loc("Load, memory, disk, network, temperature")
        case .day: loc("Calendar, timers, clocks of other cities, music")
        case .developer: loc("Git, Docker, servers, AI tool usage. Skip it if you don't write code.")
        }
    }

    var symbol: String {
        switch self {
        case .mac: "desktopcomputer"
        case .day: "sun.max"
        case .developer: "hammer"
        }
    }
}

/// Cards for the three sets; a tap adds or removes one.
public struct OnboardingSetPicker: View {
    @Binding private var selected: Set<OnboardingSet>
    @Environment(\.hardware) private var hardware

    public init(selected: Binding<Set<OnboardingSet>>) {
        _selected = selected
    }

    public var body: some View {
        VStack(spacing: 8) {
            ForEach(OnboardingSet.allCases) { set in
                let isOn = selected.contains(set)
                Button {
                    if isOn {
                        selected.remove(set)
                    } else {
                        selected.insert(set)
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: set.symbol).font(.title3).frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(set.title).font(.headline)
                            Text(set.summary(hasBattery: hardware.hasBattery))
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        // Squares, not circles: more than one card can be ticked.
                        Image(systemName: isOn ? "checkmark.square.fill" : "square")
                            .foregroundStyle(isOn ? Color.accentColor : .secondary)
                    }
                    .padding(10)
                    .background(isOn ? Color.accentColor.opacity(0.12) : .clear, in: .rect(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(isOn ? Color.accentColor : .secondary.opacity(0.3))
                    )
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }
}

/// The permissions the chosen sets ask for, with the same rows as the Permissions page.
public struct OnboardingPermissionsView: View {
    private let rows: [PermissionRowModel]
    private let needsRestart: Bool
    private let open: (Permission) -> Void
    private let restart: () -> Void

    public init(
        rows: [PermissionRowModel],
        needsRestart: Bool = false,
        open: @escaping (Permission) -> Void,
        restart: @escaping () -> Void = {}
    ) {
        self.rows = rows
        self.needsRestart = needsRestart
        self.open = open
        self.restart = restart
    }

    public var body: some View {
        VStack(spacing: 12) {
            ForEach(rows) { row in
                PermissionRow(row) { open(row.permission) }
            }
            if needsRestart {
                RestartToFinishCard(restart: restart)
            }
        }
    }
}

/// The last step: launch at login, and where to go next.
public struct OnboardingSummaryView: View {
    @Binding private var launchAtLogin: Bool
    private let openApp: () -> Void
    private let addWidgets: () -> Void
    private let tryDock: () -> Void

    public init(
        launchAtLogin: Binding<Bool>,
        openApp: @escaping () -> Void,
        addWidgets: @escaping () -> Void,
        tryDock: @escaping () -> Void
    ) {
        _launchAtLogin = launchAtLogin
        self.openApp = openApp
        self.addWidgets = addWidgets
        self.tryDock = tryDock
    }

    public var body: some View {
        VStack(spacing: 12) {
            Toggle(loc("Start when the Mac turns on"), isOn: $launchAtLogin)
                .toggleStyle(.checkbox)
                .padding(.bottom, 8)
            // Optional ways on, all alike: the window's own Done button is the main one.
            Group {
                Button(loc("Open the GlassWork window"), action: openApp)
                Button(loc("Add desktop widgets"), action: addWidgets)
                Button(loc("Try the GlassWork Dock"), action: tryDock)
            }
            .buttonStyle(.link)
        }
    }
}
