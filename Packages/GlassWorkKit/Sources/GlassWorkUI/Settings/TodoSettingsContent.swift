import GlassWorkCore
import SwiftUI

/// The same task choices are shown from modules, the gallery and Dock settings.
struct TodoSettingsContent: View {
    let access: DataAccess
    let lists: [CalendarChoice]
    @Binding var values: [String: String]
    @State var showsAdvanced = false

    private var options: TodoOptions { TodoOptions(options: values) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsGroup(loc("What to show")) {
                choice(loc("Default filter"), key: ItemOption.todoDefaultFilter, fallback: "all", choices: [
                    ("all", loc("All")), ("today", loc("Today")), ("overdue", loc("Overdue")),
                    ("flagged", loc("High priority (Reminders)")),
                ])
                SettingsDivider()
                choice(loc("Due within"), key: "todoHorizon", fallback: "any", choices: [
                    ("any", loc("Any time")), ("today", loc("Today")), ("week", loc("7 days")),
                    ("month", loc("30 days")),
                ])
                SettingsDivider()
                choice(loc("Minimum priority"), key: "todoMinimumPriority", fallback: "0", choices: [
                    ("0", loc("Any priority")), ("1", loc("Low")), ("2", loc("Medium")), ("3", loc("High")),
                ])
                SettingsDivider()
                flag(loc("Include items without a date"), key: ItemOption.todoIncludesUndated)
            }
            SettingsGroup(loc("Data")) {
                if access == .granted {
                    if lists.isEmpty { SettingsRow(loc("No reminder lists available")) }
                    ForEach(lists) { list in
                        SettingsRow(list.title, caption: list.account) {
                            Circle().fill(Color(hex: list.color)).frame(width: 8, height: 8)
                            Toggle(list.title, isOn: Binding(
                                get: { options.shows(list) },
                                set: { values[ItemOption.hiddenTodoLists] = options.stored(after: list, isShown: $0) }
                            )).labelsHidden().toggleStyle(.checkbox)
                        }
                    }
                } else {
                    SettingsRow(loc("Allow reminders access in the To-Dos panel to choose lists."))
                }
                SettingsDivider()
                choice(
                    loc("New reminders go to"),
                    key: ItemOption.todoNewItemList,
                    fallback: "",
                    choices: [("", loc("Default Reminders list"))] + lists.filter(\.isEditable).map {
                        ($0.id, $0.account.isEmpty ? $0.title : "\($0.title) · \($0.account)")
                    }
                )
            }
            SettingsGroup(loc("Appearance")) {
                choice(loc("Sort"), key: ItemOption.todoSort, fallback: "manual", choices: [
                    ("manual", loc("Manual")), ("dueDate", loc("Due date")), ("title", loc("Title")),
                ])
                SettingsDivider()
                choice(loc("Maximum rows"), key: "todoRowLimit", fallback: "0", choices: [
                    ("0", loc("Automatic")), ("3", "3"), ("5", "5"), ("10", "10"), ("20", "20"),
                ])
                SettingsDivider()
                flag(loc("Group by list"), key: ItemOption.todoGroupsByList)
                SettingsDivider()
                flag(loc("Show due date"), key: "todoShowDue")
                SettingsDivider()
                flag(loc("Show reminder list"), key: "todoShowList")
                SettingsDivider()
                flag(loc("Show priority"), key: "todoShowPriority")
            }
            SettingsGroup(loc("Advanced")) {
                DisclosureGroup(loc("Advanced"), isExpanded: $showsAdvanced) {
                    choice(loc("Completed items"), key: ItemOption.todoCompleted, fallback: "hide", choices: [
                        ("hide", loc("Hide at once")), ("day", loc("Hide after 1 day")), (
                            "week",
                            loc("Hide after 1 week")
                        ),
                    ])
                    choice(loc("Count in the menu bar"), key: ItemOption.todoCountMode, fallback: "open", choices: [
                        ("open", loc("Open items")), ("dueToday", loc("Due today")), ("overdue", loc("Overdue")),
                    ])
                    flag(loc("Hide when all are done"), key: ItemOption.hidesWhenDone)
                    Text(loc("Flagged means high priority in Reminders."))
                        .font(.caption).foregroundStyle(.secondary).padding(.top, 6)
                    Text(loc("Due-date horizons always include overdue items."))
                        .font(.caption).foregroundStyle(.secondary).padding(.bottom, 6)
                    Button(loc("Restore task defaults")) { reset() }.padding(.bottom, 8)
                }.padding(.vertical, 8)
            }
            Text(loc("These settings apply to all task views."))
                .font(.caption).foregroundStyle(.secondary)
            Text(loc("Use Edit Widget on the desktop to choose its lists and filter."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func flag(_ title: String, key: String) -> some View {
        SettingsToggleRow(title, isOn: Binding(
            get: { values.flag(key, default: true) }, set: { values[key] = String($0) }
        ))
    }

    private func choice(_ title: String, key: String, fallback: String, choices: [(String, String)]) -> some View {
        SettingsRow(title) {
            SettingsPopUp(choices, selection: Binding(
                get: {
                    let value = values[key] ?? fallback
                    return choices.contains { $0.0 == value } ? value : fallback
                }, set: { values[key] = $0 }
            ))
        }
    }

    private func reset() {
        values = TodoOptions.resetting(values)
    }
}
