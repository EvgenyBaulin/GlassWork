import Foundation

/// Upper due-date bound, including overdue items and handling undated items separately.
public enum TodoHorizon: String, Codable, CaseIterable, Sendable {
    case any, today, week, month

    public func end(at date: Date, calendar: Calendar) -> Date? {
        let days: Int
        switch self {
        case .any: return nil
        case .today: days = 1
        case .week: days = 7
        case .month: days = 30
        }
        return calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: date))
    }
}

/// The order of the to-do list, which the panel and the widgets share.
public struct TodoOptions: Codable, Sendable, Equatable {
    public var sort = TodoSort.manual
    public var completed = CompletedTodos.hide
    public var groupsByList = true
    public var defaultFilter = TodoFilter.all
    public var countMode = TodoCountMode.open
    /// False hides reminders that have no due date, everywhere the list shows.
    public var includesUndated = true
    public var horizon = TodoHorizon.any
    public var minimumPriority = TodoPriority.none
    /// Zero keeps each surface's existing capacity.
    public var rowLimit = 0
    public var showsDue = true
    public var showsList = true
    public var showsPriority = true
    /// The list new reminders go to, remembered from the panel. Nil or a missing list means the Mac's default.
    public var newItemList: String?
    /// Nil until the first choice: every list shows.
    private var hidden: Set<String>?

    public init() {}

    public init(options: [String: String]) {
        horizon = options.choice("todoHorizon", default: .any)
        minimumPriority = options["todoMinimumPriority"].flatMap(Int.init)
            .flatMap(TodoPriority.init(rawValue:)) ?? .none
        rowLimit = min(max(options.number("todoRowLimit", default: 0), 0), 50)
        showsDue = options.flag("todoShowDue", default: true)
        showsList = options.flag("todoShowList", default: true)
        showsPriority = options.flag("todoShowPriority", default: true)
        sort = options.choice(ItemOption.todoSort, default: .manual)
        completed = options.choice(ItemOption.todoCompleted, default: .hide)
        groupsByList = options.flag(ItemOption.todoGroupsByList, default: true)
        defaultFilter = options.choice(ItemOption.todoDefaultFilter, default: .all)
        countMode = options.choice(ItemOption.todoCountMode, default: .open)
        includesUndated = options.flag(ItemOption.todoIncludesUndated, default: true)
        newItemList = options[ItemOption.todoNewItemList].flatMap { $0.isEmpty ? nil : $0 }
        hidden = options[ItemOption.hiddenTodoLists].map { text in
            Set(text.split(separator: ",").map(String.init))
        }
    }

    public func shows(_ list: CalendarChoice) -> Bool {
        !(hidden?.contains(list.id) ?? false)
    }

    /// The stored value after one list is shown or hidden.
    public func stored(after list: CalendarChoice, isShown: Bool) -> String {
        var names = hidden ?? []
        if isShown {
            names.remove(list.id)
        } else {
            names.insert(list.id)
        }
        return names.sorted().joined(separator: ",")
    }

    /// Open items first, then the ticked ones still on the list, the latest of them first.
    public func arranged(_ allItems: [TodoItem], now: Date, calendar: Calendar = .current) -> [TodoItem] {
        let end = horizon.end(at: now, calendar: calendar)
        let items = allItems.filter { item in
            guard !(item.listID.map { hidden?.contains($0) ?? false } ?? false),
                  item.level >= minimumPriority else { return false }
            guard let due = item.due else { return includesUndated }
            return end.map { due < $0 } ?? true
        }
        let open = items.filter { !$0.isCompleted }
        let oldest = completed.seconds.map { now.addingTimeInterval(-$0) }
        let done = items.filter { item in
            guard item.isCompleted, let oldest, let finished = item.completedAt else { return false }
            return finished >= oldest
        }
        return sorted(open) + done.sorted { ($0.completedAt ?? now) > ($1.completedAt ?? now) }
    }

    public func selecting(_ identifiers: Set<String>, among lists: [CalendarChoice]) -> Self {
        var result = self
        result.hidden = Set(lists.map(\.id)).subtracting(identifiers)
        return result
    }

    public func filtered(_ items: [TodoItem], at now: Date, calendar: Calendar = .current) -> [TodoItem] {
        defaultFilter.apply(to: arranged(items, now: now, calendar: calendar), now: now, calendar: calendar)
    }

    public func limited(_ items: [TodoItem]) -> [TodoItem] {
        rowLimit == 0 ? items : Array(items.prefix(rowLimit))
    }

    /// Explicit values make reset survive the settings file overlay.
    public var values: [String: String] {
        var result = [
            ItemOption.todoSort: sort.rawValue, ItemOption.todoCompleted: completed.rawValue,
            ItemOption.todoGroupsByList: String(groupsByList), ItemOption.todoDefaultFilter: defaultFilter.rawValue,
            ItemOption.todoCountMode: countMode.rawValue, ItemOption.todoIncludesUndated: String(includesUndated),
            ItemOption.todoNewItemList: newItemList ?? "",
            ItemOption.hiddenTodoLists: hidden?.sorted().joined(separator: ",") ?? "",
            "todoHorizon": horizon.rawValue, "todoMinimumPriority": String(minimumPriority.rawValue),
            "todoRowLimit": String(rowLimit), "todoShowDue": String(showsDue),
            "todoShowList": String(showsList), "todoShowPriority": String(showsPriority),
        ]
        if hidden == nil { result.removeValue(forKey: ItemOption.hiddenTodoLists) }
        return result
    }

    public static func resetting(_ values: [String: String]) -> [String: String] {
        let defaults = TodoOptions().values
        let keys = Set(defaults.keys).union([ItemOption.hiddenTodoLists, ItemOption.todoNewItemList])
        var result = values.filter { !keys.contains($0.key) }
        result.merge(defaults) { _, value in value }
        result[ItemOption.hidesWhenDone] = "true"
        return result
    }

    public init(from decoder: Decoder) throws {
        try self.init(options: decoder.singleValueContainer().decode([String: String].self))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(values)
    }

    private func sorted(_ items: [TodoItem]) -> [TodoItem] {
        switch sort {
        case .manual:
            items
        case .title:
            items.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .dueDate:
            // No date goes last, and the sort has to keep the list's order among equals.
            items.enumerated().sorted { first, second in
                let left = first.element.due ?? .distantFuture
                let right = second.element.due ?? .distantFuture
                return left == right ? first.offset < second.offset : left < right
            }.map(\.element)
        }
    }
}
