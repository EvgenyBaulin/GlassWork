import GlassWorkCore
import SwiftUI

public extension Permission {
    var title: String {
        switch self {
        case .menuBar: loc("Menu Bar")
        case .calendars: loc("Calendars")
        case .reminders: loc("Reminders")
        case .location: loc("Location")
        case .screenRecording: loc("Screen Recording")
        case .accessibility: loc("Accessibility")
        case .notifications: loc("Notifications")
        case .fullDiskAccess: loc("Full Disk Access")
        case .photos: loc("Photos")
        case .contacts: loc("Contacts")
        }
    }

    var purpose: String {
        switch self {
        case .menuBar: loc("GlassWork's items in the menu bar")
        case .calendars: loc("Events in Calendar, Ends In and the agenda")
        case .reminders: loc("The To-Do list")
        case .location: loc("Weather for where you are")
        case .screenRecording: loc("Text Capture reads text from the screen")
        case .accessibility: loc("Paste on click and Window Tiles")
        case .notifications: loc("Alerts, timers, usage limits and outages")
        case .fullDiskAccess: loc("Time Machine backup history")
        case .photos: loc("On This Day")
        case .contacts: loc("Birthdays")
        }
    }

    var symbol: String {
        switch self {
        case .menuBar: "menubar.rectangle"
        case .calendars: "calendar"
        case .reminders: "checklist"
        case .location: "location"
        case .screenRecording: "rectangle.dashed.badge.record"
        case .accessibility: "accessibility"
        case .notifications: "bell.badge"
        case .fullDiskAccess: "externaldrive"
        case .photos: "photo"
        case .contacts: "person.crop.circle"
        }
    }
}

/// One permission and where it stands.
public struct PermissionRowModel: Identifiable, Equatable, Sendable {
    public let permission: Permission
    public let state: PermissionState

    public var id: String {
        permission.id
    }

    public init(permission: Permission, state: PermissionState) {
        self.permission = permission
        self.state = state
    }
}

/// A permission with its state and a button to the right pane of System Settings.
public struct PermissionRow: View {
    private let model: PermissionRowModel
    private let open: () -> Void

    public init(_ model: PermissionRowModel, open: @escaping () -> Void) {
        self.model = model
        self.open = open
    }

    public var body: some View {
        HStack(spacing: 10) {
            Image(systemName: model.permission.symbol)
                .frame(width: 24)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(model.permission.title)
                Text(model.permission.purpose).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Label(stateText, systemImage: stateSymbol)
                .foregroundStyle(stateColor)
                .font(.callout)
            Button(model.state == .granted ? loc("Open Settings") : loc("Allow…"), action: open)
        }
        .accessibilityElement(children: .combine)
    }

    private var stateText: String {
        switch model.state {
        case .granted: loc("Granted")
        case .notGranted: loc("Not granted")
        case .notNeeded: loc("Not needed")
        }
    }

    private var stateSymbol: String {
        switch model.state {
        case .granted: "checkmark.circle.fill"
        case .notGranted: "exclamationmark.circle.fill"
        case .notNeeded: "minus.circle"
        }
    }

    private var stateColor: Color {
        switch model.state {
        case .granted: .green
        case .notGranted: .orange
        case .notNeeded: .secondary
        }
    }
}

/// A permission of the Permissions page: a tile, what uses it, its state and the way to System Settings.
struct PermissionPageRow: View {
    private let model: PermissionRowModel
    private let open: () -> Void

    init(_ model: PermissionRowModel, open: @escaping () -> Void) {
        self.model = model
        self.open = open
    }

    var body: some View {
        HStack(spacing: 12) {
            PermissionTile(permission: model.permission)
            VStack(alignment: .leading, spacing: 3) {
                Text(model.permission.title).font(.system(size: 13, weight: .medium))
                Text(model.permission.purpose)
                    .font(.system(size: 11))
                    .foregroundStyle(PageStyle.caption)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            status
            // A column as wide as the widest button, so the status pills of all rows line up.
            ZStack(alignment: .trailing) {
                Button(loc("Open System Settings")) {}
                    .buttonStyle(.borderedProminent)
                    .hidden()
                    .accessibilityHidden(true)
                button
            }
        }
        .frame(minHeight: 51)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var button: some View {
        switch model.state {
        case .granted: SettingsButton(loc("Open"), action: open)
        case .notGranted:
            let title = model.permission.canAsk ? loc("Allow…") : loc("Open System Settings")
            SettingsButton(title, kind: .primary, action: open)
        case .notNeeded:
            // Nothing uses it yet, but it can be allowed ahead of time.
            SettingsButton(model.permission.canAsk ? loc("Allow…") : loc("Open System Settings"), action: open)
        }
    }

    private var status: some View {
        HStack(spacing: 5) {
            Image(dot, bundle: .module).resizable().frame(width: 6, height: 6)
            Text(stateText).font(.system(size: 11, weight: .medium))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(tint.opacity(0x2E / 255), in: .rect(cornerRadius: 8))
    }

    private var stateText: String {
        switch model.state {
        case .granted: loc("Granted")
        case .notGranted: loc("Not granted")
        case .notNeeded: notNeededText
        }
    }

    /// Full Disk Access is asked for only by a rare setup, so it is not "yet" needed but simply not needed.
    private var notNeededText: String {
        let isRare = model.permission == .fullDiskAccess
        return isRare ? loc("Not needed") : loc("Not needed yet")
    }

    private var dot: String {
        switch model.state {
        case .granted: "PermDotGreen"
        case .notGranted: "PermDotOrange"
        case .notNeeded: "PermDotGray"
        }
    }

    private var tint: Color {
        switch model.state {
        case .granted: PageStyle.green
        case .notGranted: Palette.orange
        case .notNeeded: PermissionTile.gray
        }
    }
}

/// The 28 × 28 tile of a permission. Those the design draws use its glyphs; the rest keep the system symbol.
struct PermissionTile: View {
    static let gray = Color(red: 0x8E / 255, green: 0x8E / 255, blue: 0x9A / 255)
    let permission: Permission

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            glyph
        }
        .frame(width: 28, height: 28)
        .background(color, in: .rect(cornerRadius: 7))
    }

    private var color: Color {
        switch permission {
        case .calendars: Palette.red
        case .reminders, .location, .accessibility: Palette.blue
        default: Self.gray
        }
    }

    /// The exports of Calendar and Reminders are cropped to their strokes, so they sit at an offset.
    @ViewBuilder
    private var glyph: some View {
        switch permission {
        case .calendars: asset("PermCalendar", size: CGSize(width: 13.4667, height: 13.4667), at: 7.2667)
        case .reminders: asset("PermReminders", size: CGSize(width: 12.1334, height: 12.1333), x: 7.9333, y: 8.6)
        case .contacts: asset("PermContacts", size: CGSize(width: 16.8, height: 16.8), at: 5.6)
        case .location: asset("PermLocation", size: CGSize(width: 16.8, height: 16.8), at: 5.6)
        case .accessibility: asset("PermAccessibility", size: CGSize(width: 16.8, height: 16.8), at: 5.6)
        case .fullDiskAccess: asset("PermFullDisk", size: CGSize(width: 16.8, height: 16.8), at: 5.6)
        case .menuBar, .screenRecording, .notifications, .photos:
            Image(systemName: permission.symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
        }
    }

    private func asset(_ name: String, size: CGSize, at origin: CGFloat) -> some View {
        asset(name, size: size, x: origin, y: origin)
    }

    private func asset(_ name: String, size: CGSize, x: CGFloat, y: CGFloat) -> some View {
        Image(name, bundle: .module)
            .renderingMode(.template)
            .resizable()
            .frame(width: size.width, height: size.height)
            .foregroundStyle(.white)
            .offset(x: x, y: y)
    }
}

/// The Permissions page: every permission the app may use.
public struct PermissionsPaneView: View {
    private let rows: [PermissionRowModel]
    private let needsRestart: Bool
    private let open: (Permission) -> Void
    private let restart: () -> Void

    /// `needsRestart`: Screen Recording was allowed in this run, and macOS applies it only to a new start.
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
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(loc("GlassWork asks only when you turn on something that needs it."))
                    .font(.system(size: 12))
                    .foregroundStyle(Color.primary.opacity(0x99 / 255))
                SettingsCard {
                    KeyboardNavigationRows(rows, activate: { open($0.permission) }) { row in
                        if row.id != rows.first?.id { SettingsDivider() }
                        PermissionPageRow(row) { open(row.permission) }
                    }
                }
                if needsRestart {
                    restartCard
                }
                Text(loc("Not needed means no enabled module uses it. The list updates by itself."))
                    .font(.system(size: 11))
                    .foregroundStyle(PageStyle.caption)
                Text(loc("""
                Switched on in System Settings but shown as not granted? macOS kept it for an earlier build \
                of GlassWork. Click Allow… to clear that and allow it again.
                """))
                .font(.system(size: 11))
                .foregroundStyle(PageStyle.caption)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    private var restartCard: some View {
        SettingsCard {
            HStack(spacing: 12) {
                Image(systemName: "arrow.clockwise.circle.fill")
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: 22))
                    .foregroundStyle(.tint)
                    // As wide as a permission tile, so the texts line up with the rows above.
                    .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 3) {
                    Text(loc("Restart to finish")).font(.system(size: 13, weight: .medium))
                    Text(loc("macOS turns on Screen Recording for GlassWork after it starts again."))
                        .font(.system(size: 11))
                        .foregroundStyle(PageStyle.caption)
                }
                Spacer(minLength: 8)
                SettingsButton(loc("Restart GlassWork"), kind: .primary, action: restart)
            }
            .frame(minHeight: 51)
        }
    }
}
