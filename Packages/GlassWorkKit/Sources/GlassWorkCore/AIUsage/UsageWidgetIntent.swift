import AppIntents
import Foundation

public struct WidgetUsageToolEntity: AppEntity {
    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Usage tool")
    public static let defaultQuery = WidgetUsageToolQuery()
    public var id: String
    public var name: String
    public var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
    public init(id: String, name: String) { self.id = id; self.name = name }
}

public struct WidgetUsageToolQuery: EntityQuery {
    private var store: SnapshotStore
    public init() { store = SnapshotStore() }
    public init(store: SnapshotStore) { self.store = store }
    public func suggestedEntities() async throws -> [WidgetUsageToolEntity] {
        let source = store.read(WidgetSnapshot.self, for: WidgetSnapshot.key)
        return (source?.aiUsage?.shownTools ?? [])
            .map { WidgetUsageToolEntity(id: $0.tool.rawValue, name: $0.tool.title) }
    }

    public func entities(for identifiers: [String]) async throws -> [WidgetUsageToolEntity] {
        let rows = try await suggestedEntities()
        return identifiers.map { id in
            rows.first { $0.id == id } ?? WidgetUsageToolEntity(
                id: id,
                name: String(localized: "Source is no longer available")
            )
        }
    }
}

public enum WidgetUsageWindow: String, AppEnum {
    case app, all, fiveHour, week, month
    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Widget window")
    public static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .app: "Use app settings", .all: "All", .fiveHour: "5 hours", .week: "This week", .month: "This month",
    ]
}

public struct UsageWidgetIntent: SnapshotConfigurationIntent {
    public static let title: LocalizedStringResource = "Widget usage"
    @Parameter(title: "Usage tools") public var tools: [WidgetUsageToolEntity]?
    @Parameter(title: "Widget window", default: .app) public var window: WidgetUsageWindow
    public init() {}
    public var selection: WidgetInstanceSelection {
        var result = WidgetInstanceSelection()
        result.usageToolIDs = tools?.map(\.id) ?? []
        result.usageWindow = window == .app ? nil : window.rawValue
        return result
    }
}

public extension WidgetInstanceSelection {
    func projectUsage(_ source: WidgetSnapshot) -> WidgetSnapshot {
        var result = source
        guard !usageToolIDs.isEmpty || usageWindow != nil, var reading = source.aiUsage else { return result }
        var presentation = reading.presentation ?? AIUsagePresentation()
        if !usageToolIDs.isEmpty,
           Set(usageToolIDs).isSubset(of: Set(reading.shownTools.map(\.tool.rawValue)))
        {
            presentation.order = usageToolIDs.compactMap(AITool.init(rawValue:))
            reading = AIUsageReading(
                tools: usageToolIDs.compactMap { id in reading.tools.first { $0.tool.rawValue == id } },
                readAt: reading.readAt
            )
            .warning(at: reading.warnLevel).choosingWidgetTool(nil)
        }
        if let usageWindow { presentation.window = AIUsagePresentation.Window(rawValue: usageWindow) ?? .all }
        result.aiUsage = reading.presenting(presentation)
        return result
    }
}
