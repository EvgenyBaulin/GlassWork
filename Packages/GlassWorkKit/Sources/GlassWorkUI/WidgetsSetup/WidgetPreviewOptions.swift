import GlassWorkCore
import SwiftUI

/// Uses the same projection as configured desktop widgets without changing the app's sources.
struct WidgetPreviewOptions: View {
    let kind: WidgetKind
    let snapshot: WidgetSnapshot
    @Binding var selection: WidgetInstanceSelection

    /// Widgets whose source can be chosen for one instance on the desktop.
    static func applies(to kind: WidgetKind) -> Bool {
        switch kind.sharedSettingsModule {
        case .calendar, .endsIn, .todos, .rates, .weather, .worldClocks: true
        default: false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(loc("Preview settings")).font(.system(size: 11.5, weight: .semibold))
            Text(loc("Only this preview changes."))
                .font(.system(size: 11)).foregroundStyle(.secondary)
            pickers
            if sourceUnavailable {
                Text(loc("The selected source is unavailable. Shared settings are shown."))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if selection != WidgetInstanceSelection() {
                Button(loc("Reset preview")) { selection = WidgetInstanceSelection() }
                    .controlSize(.small)
            }
        }
        .pickerStyle(.menu)
        .controlSize(.small)
    }

    @ViewBuilder private var pickers: some View {
        switch kind.sharedSettingsModule {
        case .calendar, .endsIn:
            Picker(loc("Calendar"), selection: first($selection.calendarIDs)) {
                Text(loc("As in settings")).tag("")
                ForEach(snapshot.instanceData?.calendars ?? []) { Text($0.title).tag($0.id) }
            }
        case .todos:
            Picker(loc("List"), selection: first($selection.todoListIDs)) {
                Text(loc("As in settings")).tag("")
                ForEach(snapshot.instanceData?.reminderLists ?? []) { Text($0.title).tag($0.id) }
            }
            Picker(loc("Filter"), selection: Binding(
                get: { selection.todoFilter?.rawValue ?? "" },
                set: { selection.todoFilter = TodoFilter(rawValue: $0) }
            )) {
                Text(loc("As in settings")).tag("")
                ForEach(TodoFilter.allCases, id: \.self) { Text(filterTitle($0)).tag($0.rawValue) }
            }
        case .rates:
            Picker(loc("Pair"), selection: first($selection.pairIDs)) {
                Text(loc("As in settings")).tag("")
                ForEach(snapshot.rates?.settings?.pairs ?? []) { Text($0.id).tag($0.id) }
            }
        case .weather:
            Picker(loc("City"), selection: Binding(
                get: { selection.weatherCityID ?? Int.min },
                set: { selection.weatherCityID = $0 == Int.min ? nil : $0 }
            )) {
                Text(loc("As in settings")).tag(Int.min)
                ForEach(snapshot.instanceData?.weatherPlaces ?? []) { Text($0.name).tag($0.id) }
            }
        case .worldClocks:
            Picker(loc("City"), selection: first($selection.clockCityIDs)) {
                Text(loc("As in settings")).tag("")
                ForEach(snapshot.everyday.cities) { Text($0.name).tag($0.id) }
            }
        default:
            EmptyView()
        }
    }

    private var sourceUnavailable: Bool {
        if !selection.calendarIDs.isEmpty {
            return !Set(selection.calendarIDs).isSubset(of: snapshot.instanceData?.loadedCalendarIDs ?? [])
        }
        if !selection.todoListIDs.isEmpty {
            return !Set(selection.todoListIDs).isSubset(of: snapshot.instanceData?.loadedReminderListIDs ?? [])
        }
        if !selection.pairIDs.isEmpty {
            return !Set(selection.pairIDs).isSubset(of: Set(snapshot.rates?.settings?.pairs.map(\.id) ?? []))
        }
        if let city = selection.weatherCityID {
            return snapshot.instanceData?.weatherPlaces.contains { $0.id == city } != true
        }
        return !Set(selection.clockCityIDs).isSubset(of: Set(snapshot.everyday.cities.map(\.id)))
    }

    private func filterTitle(_ filter: TodoFilter) -> String {
        switch filter {
        case .all: loc("All")
        case .today: loc("Today")
        case .overdue: loc("Overdue")
        case .flagged: loc("Flagged")
        }
    }

    private func first(_ values: Binding<[String]>) -> Binding<String> {
        Binding(get: { values.wrappedValue.first ?? "" }, set: { values.wrappedValue = $0.isEmpty ? [] : [$0] })
    }
}
