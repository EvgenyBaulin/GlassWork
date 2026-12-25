import GlassWorkCore
import SwiftUI

public extension Permission {
    var title: String {
        switch self {
        case .menuBar: loc("Menu Bar")
        case .calendars: loc("Calendars")
        case .reminders: loc("Reminders")
        // Its own key: "Location" elsewhere means a saved place.
        case .location: loc("Permission location")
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
        case .calendars: loc("Show your events")
        case .reminders: loc("The To-Do list")
        case .location: loc("Weather for where you are")
        case .screenRecording: loc("To copy text from a picture on screen")
        case .accessibility: loc("Lets GlassWork arrange windows and paste for you")
        case .notifications: loc("When a timer ends or something goes wrong")
        case .fullDiskAccess: loc("To show backup history. Usually not needed.")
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

/// A permission with its state and, while it is not granted, a button that asks for it.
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
                Text(model.permission.purpose)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Label(stateText, systemImage: stateSymbol)
                .foregroundStyle(stateColor)
                .font(.callout)
                .fixedSize()
            // Nothing is left to do for a granted one.
            if model.state != .granted {
                Button(loc("Allow…"), action: open).fixedSize()
            }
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
                Button(loc("Open Settings")) {}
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
        // Nothing is left to do: a bare "Open" did not say what it opens.
        case .granted: EmptyView()
        case .notGranted:
            // The short label: the full name of System Settings does not fit the row in Russian.
            let title = model.permission.canAsk ? loc("Allow…") : loc("Open Settings")
            SettingsButton(title, kind: .primary, action: open)
        case .notNeeded:
            // Nothing uses it yet, but it can be allowed ahead of time.
            SettingsButton(model.permission.canAsk ? loc("Allow…") : loc("Open Settings"), action: open)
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

    private var notNeededNote: String? {
        let unused = rows.filter { $0.state == .notNeeded }
        guard !unused.isEmpty else { return nil }
        return unused.allSatisfy { $0.permission == .fullDiskAccess }
            ? loc("“Not needed”: nothing you turned on uses it.")
            : loc("“Not needed yet”: nothing you turned on uses it.")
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
                    RestartToFinishCard(restart: restart)
                }
                // Explains a status only while some row shows it, in that row's words.
                if let note = notNeededNote {
                    Text(note)
                        .font(.system(size: 11))
                        .foregroundStyle(PageStyle.caption)
                }
                Text(loc("""
                On in System Settings but shown here as not granted? Click Allow… once more to fix it.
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
}

/// Screen Recording was allowed, and macOS applies it only to a new start of the app.
struct RestartToFinishCard: View {
    let restart: () -> Void

    var body: some View {
        SettingsCard {
            HStack(spacing: 12) {
                Image(systemName: "arrow.clockwise.circle.fill")
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: 22))
                    .foregroundStyle(.tint)
                    // As wide as a permission tile, so the texts line up with the rows above.
                    .frame(width: 28, height: 28)
                // The button sits under the words, so a long title has the whole width.
                VStack(alignment: .leading, spacing: 3) {
                    Text(loc("Restart GlassWork to finish turning on text copying from the screen"))
                        .font(.system(size: 13, weight: .medium))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(loc("macOS turns on Screen Recording for GlassWork after it starts again."))
                        .font(.system(size: 11))
                        .foregroundStyle(PageStyle.caption)
                        .fixedSize(horizontal: false, vertical: true)
                    SettingsButton(loc("Restart GlassWork"), kind: .primary, action: restart)
                        .padding(.top, 5)
                }
                Spacer(minLength: 0)
            }
            // Room above and below when a narrow window wraps the texts.
            .padding(.vertical, 8)
            .frame(minHeight: 51)
        }
    }
}
