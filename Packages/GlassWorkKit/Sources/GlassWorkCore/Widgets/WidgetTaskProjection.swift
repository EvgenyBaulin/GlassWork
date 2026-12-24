import Foundation

extension WidgetInstanceSelection {
    /// A filter can widen the app's filter, so it starts from the collected union rather than visible rows.
    func projectTasks(_ source: WidgetSnapshot, at date: Date) -> WidgetSnapshot {
        let data = source.instanceData
        var options = source.todoOptions ?? TodoOptions()
        var items = data?.todoItems ?? source.todos
        if !todoListIDs.isEmpty {
            guard let lists = data?.reminderLists, let loaded = data?.loadedReminderListIDs,
                  data?.todoItems != nil,
                  Set(todoListIDs).isSubset(of: Set(lists.map(\.id))),
                  Set(todoListIDs).isSubset(of: loaded)
            else {
                // A missing list falls back as a whole; the remaining choices must not silently narrow it.
                var fallback = self
                fallback.todoListIDs = []
                return todoFilter == nil ? source : fallback.projectTasks(source, at: date)
            }
            options = options.selecting(Set(todoListIDs), among: lists)
        } else if todoFilter == nil {
            return source
        }
        if data?.todoItems == nil { items = source.todos }
        if let todoFilter { options.defaultFilter = todoFilter }
        let arranged = options.arranged(items, now: date)
        let filtered = options.filtered(arranged, at: date)
        let visible = filtered + (options.defaultFilter == .all ? arranged.filter(\.isCompleted) : [])
        let capped = WidgetTodoSummary.capped(visible)
        var result = source
        result.todoOptions = options
        result.todos = capped.items
        result.todoSummary = capped.summary
        return result
    }
}
