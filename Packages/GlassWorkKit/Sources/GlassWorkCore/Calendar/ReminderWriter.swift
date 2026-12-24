import EventKit

@MainActor
public protocol ReminderWriting {
    func add(title: String, listID: String?) throws
    func setCompleted(_ item: TodoItem, _ completed: Bool) throws
}

public enum ReminderWriteError: Error {
    case unavailable
}

@MainActor
struct EventKitReminderWriter: ReminderWriting {
    let store: EKEventStore

    func add(title: String, listID: String?) throws {
        let chosen = listID.flatMap { store.calendar(withIdentifier: $0) }.flatMap {
            $0.allowsContentModifications ? $0 : nil
        }
        guard let calendar = chosen ?? store.defaultCalendarForNewReminders() else {
            throw ReminderWriteError.unavailable
        }
        let reminder = EKReminder(eventStore: store)
        reminder.title = title
        reminder.calendar = calendar
        try store.save(reminder, commit: true)
    }

    func setCompleted(_ item: TodoItem, _ completed: Bool) throws {
        guard let reminder = store.calendarItem(withIdentifier: item.id) as? EKReminder else {
            throw ReminderWriteError.unavailable
        }
        let previous = reminder.isCompleted
        let completionDate = reminder.completionDate
        reminder.isCompleted = completed
        do {
            try store.save(reminder, commit: true)
        } catch {
            reminder.isCompleted = previous
            reminder.completionDate = completionDate
            throw error
        }
    }
}

/// Shared by the panel's submit, toggle and undo actions. A failed write preserves the draft.
public struct TodoEditState {
    public var draft = ""
    public private(set) var hasError = false

    public init() {}

    @discardableResult
    public mutating func perform(_ write: () throws -> Void) -> Bool {
        do {
            try write()
            hasError = false
            return true
        } catch {
            hasError = true
            return false
        }
    }

    public mutating func submit(_ add: (String) throws -> Void) {
        let title = draft
        guard !title.isEmpty else { return }
        if perform({ try add(title) }) { draft = "" }
    }
}
