import GlassWorkCore
import SwiftUI

struct TodosPanel: View {
    let monitor: SystemMonitor
    @Environment(\.panelActions) private var actions

    var body: some View {
        let agenda = monitor.agenda
        let options = TodoOptions(options: actions.moduleOptions(.todos))
        TodosPanelContent(
            access: agenda.remindersAccess,
            todos: agenda.todos,
            lists: agenda.reminderLists.filter(\.isEditable),
            destination: destination(agenda, options),
            options: options,
            hasWriteError: agenda.reminderWriteFailed,
            now: Date(),
            toggle: { try agenda.setCompleted($0, $1) },
            add: { try agenda.addTodo(title: $0, listID: $1) },
            pickList: { id in
                actions.updateSettings { settings in
                    settings.update(.todos) { $0.options[ItemOption.todoNewItemList] = id }
                }
            },
            request: { Task { await agenda.requestRemindersAccess() } },
            openSettings: { AgendaPrivacy.reminders.map(actions.openURL) }
        )
        .onDisappear { agenda.dismissReminderError() }
    }

    /// The remembered list while it still exists, and the Mac's own pick otherwise.
    private func destination(_ agenda: AgendaStore, _ options: TodoOptions) -> String? {
        let editable = agenda.reminderLists.filter(\.isEditable)
        if let remembered = options.newItemList, editable.contains(where: { $0.id == remembered }) {
            return remembered
        }
        return agenda.defaultListID
    }
}

/// The To-Dos panel for a set of reminders: the filters, the open items with their due dates and flags, and a field
/// that adds to the chosen list.
struct TodosPanelContent: View {
    let access: DataAccess
    let todos: [TodoItem]
    /// The lists a new reminder can go to.
    let lists: [CalendarChoice]
    let destination: String?
    var options = TodoOptions()
    var hasWriteError = false
    let now: Date
    let toggle: (TodoItem, Bool) throws -> Void
    let add: (String, String?) throws -> Void
    var pickList: (String) -> Void = { _ in }
    let request: () -> Void
    var openSettings: (() -> Void)?
    /// Nil until the user picks one, so the Settings choice applies until then.
    @State private var pickedFilter: TodoFilter?
    @State private var edit = TodoEditState()
    @State private var undoItem: TodoItem?
    @Environment(\.panelActions) private var actions
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let filter = pickedFilter ?? options.defaultFilter
        let available = options.arranged(todos, now: now)
        let items = filter.apply(to: available, now: now)
        PanelFrame(
            module: .todos,
            subtitle: loc("from Reminders"),
            footerTitle: loc("Open Reminders"),
            footerAction: { actions.openApp("com.apple.reminders") }
        ) {
            if access == .granted {
                TodoFilterPicker(
                    filter: Binding(get: { filter }, set: { pickedFilter = $0 }),
                    counts: TodoFilter.counts(in: available, now: now)
                )
                if items.isEmpty {
                    AllClear()
                }
                // Ticked items stay on the list for a while, so a slip can be undone.
                list(options.limited(items + (filter == .all ? available.filter(\.isCompleted) : []))).padding(.top, 3)
                if let undoItem {
                    UndoToast(message: loc("Completed")) {
                        if edit.perform({ try toggle(undoItem, false) }) {
                            self.undoItem = nil
                        }
                    }
                    // Restarts for each new item, and stops by itself if the panel closes.
                    .task(id: undoItem.id) {
                        try? await Task.sleep(for: .seconds(4))
                        if !Task.isCancelled {
                            self.undoItem = nil
                        }
                    }
                }
                addField
                if edit.hasError || hasWriteError {
                    Text(loc("Couldn’t save reminder. Try again."))
                        .font(.system(size: 12)).foregroundStyle(Palette.red)
                }
            } else {
                AccessRequest(
                    title: loc("See your reminders here"),
                    access: access,
                    request: request,
                    openSettings: openSettings
                )
            }
        }
    }

    @ViewBuilder
    private func list(_ shown: [TodoItem]) -> some View {
        let groups = TodoGroup.groups(of: shown)
        VStack(alignment: .leading, spacing: 0) {
            if options.groupsByList, options.showsList, groups.count > 1 {
                ForEach(groups) { group in
                    TodoGroupHeader(name: group.name, color: group.color).padding(.bottom, 8)
                    KeyboardNavigationRows(group.items, activate: activate) { row($0) }
                }
            } else {
                KeyboardNavigationRows(shown, activate: activate) { row($0) }
            }
        }
    }

    private func activate(_ item: TodoItem) {
        if edit.perform({ try toggle(item, !item.isCompleted) }) {
            undoItem = item.isCompleted ? nil : item
        }
    }

    private func row(_ item: TodoItem) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            TodoRow(
                item: item,
                now: now,
                showsDue: options.showsDue,
                showsList: options.showsList && !options.groupsByList,
                showsPriority: options.showsPriority
            ) {
                activate(item)
            }
            EverydayDivider(isRow: true)
                .opacity(0x0F / Double(0x14))
                .padding(.leading, 28)
                .padding(.bottom, 7)
        }
    }

    private var destinationList: CalendarChoice? {
        lists.first { $0.id == destination } ?? lists.first
    }

    /// "New reminder in Work"; Return adds it. With more than one list, the list can be changed beside it.
    private var addField: some View {
        let ink = EverydayInk(scheme: scheme)
        let prompt = destinationList.map { loc("New reminder in \($0.title)") } ?? loc("New reminder")
        return HStack(spacing: 8) {
            HStack(spacing: 6) {
                EverydayGlyph(name: "TodosPlus", width: 16, height: 16, box: 16)
                TextField("", text: $edit.draft, prompt: Text(prompt).foregroundStyle(ink.strong.opacity(0x66 / 255)))
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .onSubmit {
                        edit.submit { try add($0, destinationList?.id) }
                    }
                Text(verbatim: "↵").font(.system(size: 11)).foregroundStyle(ink.strong.opacity(0x4D / 255))
            }
            .padding(.leading, 10)
            .padding(.trailing, 12)
            .frame(height: 32)
            .background(ink.strong.opacity(0x0F / 255), in: .rect(cornerRadius: 10))
            if lists.count > 1 {
                listPicker
            }
        }
    }

    /// The list a new reminder goes to: its colour, its name and a chevron, as one capsule.
    private var listPicker: some View {
        let ink = EverydayInk(scheme: scheme)
        return Menu {
            ForEach(lists) { list in
                Button(list.title) { pickList(list.id) }
            }
        } label: {
            HStack(spacing: 6) {
                Circle().fill(Color(hex: destinationList?.color ?? "#3B82F6")).frame(width: 8, height: 8)
                Text(verbatim: destinationList?.title ?? "")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(ink.strong)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.leading, 10)
            .padding(.trailing, 6)
            .frame(height: 26)
            .background(ink.fill, in: Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

/// The name of a Reminders list, in the list's colour, above its items.
struct TodoGroupHeader: View {
    let name: String
    let color: String

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(Color(hex: color)).frame(width: 7, height: 7)
            Text(verbatim: name).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
        }
    }
}

/// The four filters as chips, each with how many reminders it holds.
struct TodoFilterPicker: View {
    @Binding var filter: TodoFilter
    let counts: [TodoFilter: Int]
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 6) {
            chip(loc("All"), .all)
            chip(loc("Today"), .today)
            chip(loc("Overdue"), .overdue)
            chip(loc("Flagged"), .flagged)
        }
    }

    private func chip(_ title: String, _ value: TodoFilter) -> some View {
        let ink = EverydayInk(scheme: scheme)
        let isOn = filter == value
        return Button {
            filter = value
        } label: {
            Text(verbatim: "\(title)  \(counts[value] ?? 0)")
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .foregroundStyle(isOn ? Color.white : ink.strong.opacity(0xCC / 255))
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(isOn ? EverydayButtonStyle.blue : ink.fill, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// A short note under a list that offers to take the last action back.
struct UndoToast: View {
    let message: String
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.green)
            Text(message).font(.system(size: 12))
            Spacer()
            Button(loc("Undo"), action: undo).buttonStyle(.link).font(.system(size: 12, weight: .medium))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
    }
}

/// Shown when no reminder is open.
struct AllClear: View {
    var body: some View {
        PanelMessage(symbol: "checkmark.circle", title: loc("All clear"), tint: Palette.green)
    }
}

/// One reminder: a circle in the list's colour that ticks it, the priority, the title, when it is due and a flag.
struct TodoRow: View {
    let item: TodoItem
    var now = Date()
    var showsDue = true
    var showsList = false
    var showsPriority = true
    let toggle: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let ink = EverydayInk(scheme: scheme)
        let color = Color(hex: item.listColor)
        let due = item.isCompleted || !showsDue ? nil : item.due
        HStack(alignment: .top, spacing: 10) {
            Button(action: toggle) {
                circle(color).frame(width: 18, height: 18).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                title(color, ink: ink)
                if due != nil || showsList {
                    let detail = [showsList ? item.listName : nil, due.map { TodoDueText.text($0, now: now) }]
                        .compactMap(\.self).joined(separator: " · ")
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(due.map { dueColor($0, ink: ink) } ?? ink.caption)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if showsPriority, item.isFlagged, !item.isCompleted {
                EverydayGlyph(name: "TodosFlag", width: 14, height: 14, box: 14).padding(.top, 2)
            }
        }
        .frame(height: due == nil && !showsList ? 24 : 36, alignment: .top)
    }

    @ViewBuilder
    private func circle(_ color: Color) -> some View {
        if item.isCompleted {
            Circle().fill(color.opacity(0.9))
                .overlay(Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white))
        } else {
            Circle().strokeBorder(color.opacity(0.9), lineWidth: 1.5)
        }
    }

    private func title(_ color: Color, ink: EverydayInk) -> some View {
        var text = AttributedString()
        if showsPriority, item.level != .none, !item.isCompleted {
            var marks = AttributedString(item.level.marks + " ")
            marks.font = .system(size: 13, weight: .bold)
            marks.foregroundColor = color.asText
            text += marks
        }
        var name = AttributedString(item.title)
        name.foregroundColor = item.isCompleted ? ink.caption : ink.strong
        if item.isCompleted {
            name.strikethroughStyle = .single
        }
        text += name
        return Text(text).font(.system(size: 13))
    }

    private func dueColor(_ due: Date, ink: EverydayInk) -> Color {
        let calendar = Calendar.current
        if due < calendar.startOfDay(for: now) {
            return Palette.red.asText
        }
        return calendar.isDate(due, inSameDayAs: now) ? Palette.orange.asText : ink.caption
    }
}

/// When a reminder is due, as the design words it: "Today, 18:00", "Yesterday", "Fri, 7 Nov", "12 Nov".
enum TodoDueText {
    static func text(_ due: Date, now: Date, calendar: Calendar = .current) -> String {
        let time = due.formatted(Date.FormatStyle(date: .omitted, time: .shortened).regional)
        let hasTime = calendar.dateComponents([.hour, .minute], from: due) != DateComponents(hour: 0, minute: 0)
        let day: String
        let start = calendar.startOfDay(for: now)
        let days = calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: due)).day ?? 0
        switch days {
        case 0: day = loc("Today")
        case -1: day = loc("Yesterday")
        case 1: day = loc("Tomorrow")
        case 2 ... 6: day = due.formatted(Date.FormatStyle().weekday(.abbreviated).day().month(.abbreviated).regional)
        default:
            let sameYear = calendar.component(.year, from: due) == calendar.component(.year, from: now)
            let style = sameYear ? Date.FormatStyle().day().month(.abbreviated) : Date.FormatStyle().day()
                .month(.abbreviated).year()
            day = due.formatted(style.regional)
        }
        guard hasTime, (-1 ... 1).contains(days) else { return day }
        return "\(day), \(time)"
    }
}
