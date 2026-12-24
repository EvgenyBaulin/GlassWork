import Foundation

/// Presentation travels with the reading, keeping the collected limits available for other windows.
public struct AIUsagePresentation: Codable, Sendable, Equatable {
    public var order: [AITool] = []
    public enum Window: String, Codable, Sendable {
        case all, fiveHour, week, month
    }

    public var window = Window.all

    public init(options: [String: String] = [:]) {
        var seen: Set<AITool> = []
        order = (options["toolOrder"] ?? "").split(separator: "\n").compactMap { AITool(rawValue: String($0)) }
            .filter { seen.insert($0).inserted }
        window = Window(rawValue: options["widgetWindow"] ?? "") ?? .all
    }

    private enum CodingKeys: String, CodingKey { case order, window }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        order = (try? values.decode([AITool].self, forKey: .order)) ?? []
        window = (try? values.decode(Window.self, forKey: .window)) ?? .all
    }

    public static func resetting(_ values: [String: String]) -> [String: String] {
        let keys = [
            "toolOrder",
            "widgetWindow",
            "refreshMinutes",
            AIUsageOption.window,
            AIUsageOption.widgetTool,
            AIUsageOption.menuBarTool,
            AIUsageOption.warnPercent,
            AIUsageOption.notifyAtWarning,
        ] + AITool.allCases.map(AIUsageOption.enabledKey)
        return values.filter { !keys.contains($0.key) }
    }

    /// The chosen tools first, the rest as they were found.
    public func sorted(_ tools: [AIToolUsage]) -> [AIToolUsage] {
        order.compactMap { id in tools.first { $0.tool == id } } + tools.filter { !order.contains($0.tool) }
    }

    /// What the widget lists. A tool without the chosen window keeps the windows it has rather than none.
    public func apply(_ tools: [AIToolUsage]) -> [AIToolUsage] {
        sorted(tools).map { usage in
            var result = usage
            let chosen = usage.windows.filter {
                window == .all || (window == .fiveHour && $0.kind == .fiveHour)
                    || (window == .week && $0.kind == .week) || (window == .month && $0.kind == .month)
            }
            result.windows = chosen.isEmpty ? usage.windows : chosen
            return result
        }
    }
}

public extension AIUsageReading {
    func presenting(_ options: AIUsagePresentation) -> AIUsageReading {
        var result = self
        result.presentation = options
        return result
    }
}
