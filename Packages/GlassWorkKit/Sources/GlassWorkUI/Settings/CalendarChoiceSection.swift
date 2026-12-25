import AppKit
import GlassWorkCore
import SwiftUI

/// Shared calendar settings, used by module pages, gallery details and Dock cards.
public struct CalendarChoiceSection: View {
    private let agenda: AgendaStore
    private let store: SettingsStore
    private let showsScopeNote: Bool

    /// A module page passes false and puts `ModuleScopeNote` at its bottom, under its other sections.
    public init(agenda: AgendaStore, store: SettingsStore, showsScopeNote: Bool = true) {
        self.agenda = agenda
        self.store = store
        self.showsScopeNote = showsScopeNote
    }

    public var body: some View {
        CalendarSettingsContent(
            access: agenda.eventsAccess,
            calendars: agenda.calendars,
            values: Binding(
                get: { store.settings.module(.calendar)?.options ?? [:] },
                set: { value in store.update { $0.update(.calendar) { $0.options = value } } }
            ),
            request: requestAccess,
            showsScopeNote: showsScopeNote
        )
    }

    private static let privacy = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars"
    )

    /// macOS asks only once; after a refusal the switch lives in System Settings.
    private func requestAccess() {
        if agenda.eventsAccess == .notAsked {
            Task { await agenda.requestEventsAccess() }
        } else if let privacy = Self.privacy {
            NSWorkspace.shared.open(privacy)
        }
    }
}

struct CalendarSettingsContent: View {
    let access: DataAccess
    let calendars: [CalendarChoice]
    @Binding var values: [String: String]
    var request: () -> Void = {}
    var showsScopeNote = true

    private var options: CalendarOptions { CalendarOptions(options: values) }

    var body: some View {
        SettingsStack {
            SettingsGroup(loc("What to show")) {
                flag(loc("Skip all-day events"), key: ItemOption.skipsAllDay, fallback: true)
                SettingsDivider()
                flag(loc("Hide declined events"), key: "hideDeclined", fallback: true)
                SettingsDivider()
                flag(loc("Hide tentative events"), key: "hideTentative", fallback: false)
                SettingsDivider()
                flag(loc("Hide birthday and holiday calendars"), key: "hideSpecialCalendars", fallback: false)
            }
            SettingsGroup(loc("Which events")) {
                SettingsRow(loc("Show events starting within")) {
                    SettingsPopUp(
                        [
                            ("1", loc("1 hour")),
                            ("4", loc("4 hours")),
                            ("8", loc("8 hours")),
                            ("24", loc("24 hours")),
                            ("0", loc("Any time")),
                        ],
                        selection: Binding(
                            get: { values[ItemOption.calendarWindowHours] ?? "4" },
                            set: { values[ItemOption.calendarWindowHours] = $0 }
                        )
                    )
                }
                SettingsDivider()
                CalendarChoiceList(
                    access: access, calendars: calendars, options: options, request: request
                ) { calendar, shown in
                    values[ItemOption.hiddenCalendars] = options.stored(
                        after: calendar,
                        isShown: shown,
                        among: calendars
                    )
                }
            }
            SettingsGroup(loc("Appearance")) {
                flag(loc("Show event location"), key: "showLocation", fallback: true)
                SettingsDivider()
                flag(loc("Show video-call link"), key: "showCallLink", fallback: true)
            }
            if showsScopeNote {
                CalendarScopeText()
            }
        }
    }

    private func flag(_ title: String, key: String, fallback: Bool) -> some View {
        SettingsToggleRow(title, isOn: Binding(
            get: { values.flag(key, default: fallback) },
            set: { values[key] = String($0) }
        ))
    }
}

private struct CalendarScopeText: View {
    var body: some View {
        Text(loc("These settings apply to all calendar views."))
            .font(.caption).foregroundStyle(.secondary)
    }
}

/// The last section of a module page whose settings are shared by every view: Calendar and Ends In.
public struct ModuleScopeNote: View {
    private let module: ModuleID

    public init(module: ModuleID) {
        self.module = module
    }

    public var body: some View {
        if module == .calendar || module == .endsIn {
            Section {
                CalendarScopeText()
            }
        }
    }
}

struct CalendarChoiceList: View {
    let access: DataAccess
    let calendars: [CalendarChoice]
    let options: CalendarOptions
    /// Asks for calendar access from here; without it the note says where to go instead.
    var request: (() -> Void)?
    let change: (CalendarChoice, Bool) -> Void

    private var accounts: [String] { Set(calendars.map(\.account)).sorted() }

    var body: some View {
        if access == .granted {
            ForEach(accounts, id: \.self) { account in
                let group = calendars.filter { $0.account == account }
                SettingsRow(account.isEmpty ? loc("Calendars") : account) {
                    Button(loc("Select all")) { group.forEach { change($0, true) } }
                    Button(loc("Select none")) { group.forEach { change($0, false) } }
                }
                KeyboardNavigationRows(group, activate: { change($0, !options.shows($0)) }) { calendar in
                    SettingsRow(calendar.title) {
                        HStack(spacing: 8) {
                            Circle().fill(Color(hex: calendar.color)).frame(width: 8, height: 8)
                            Toggle(calendar.title, isOn: Binding(
                                get: { options.shows(calendar) },
                                set: { change(calendar, $0) }
                            ))
                            .labelsHidden().toggleStyle(.checkbox)
                        }
                    }
                }
            }
        } else if let request {
            SettingsNote(loc("To choose calendars, allow GlassWork to see them."))
            SettingsButtonRow {
                SettingsButton(loc("Allow access…"), action: request)
            }
        } else {
            SettingsNote(loc("Allow calendar access in the Calendar panel to choose calendars."))
        }
    }
}
