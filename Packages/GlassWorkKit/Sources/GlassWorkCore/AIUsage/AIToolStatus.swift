import Foundation

/// What GlassWork knows about one tool on this Mac.
public enum AIToolStatus: Sendable, Equatable, CaseIterable {
    /// Installed and answering with limits or spend: it has a valid session.
    case signedIn
    /// Installed, but nothing to show: no sign-in, or no usage written yet.
    case notSignedIn
    /// Installed and has usage files that could not be read.
    case unreadable
    /// Not installed on this Mac.
    case notFound
    /// Switched off in Settings.
    case switchedOff

    /// The one rule for every surface outside Settings: only tools that are found and signed in are listed.
    /// A signed-in tool whose latest refresh failed still has its last known numbers, so it stays shown.
    public var isShownOutsideSettings: Bool {
        self == .signedIn
    }
}

public extension AIToolUsage {
    var status: AIToolStatus {
        if hasNumbers {
            .signedIn
        } else if isUnreadable {
            .unreadable
        } else {
            .notSignedIn
        }
    }
}

public extension AIUsageReading {
    func status(of tool: AITool) -> AIToolStatus {
        if (disabled ?? []).contains(tool) {
            return .switchedOff
        }
        return tools.first { $0.tool == tool }?.status ?? .notFound
    }

    /// The tools to list outside Settings, in display order.
    var shownTools: [AIToolUsage] {
        let shown = tools.filter(\.status.isShownOutsideSettings)
        return presentation?.sorted(shown) ?? shown
    }
}

public extension AIUsageReading {
    /// What the widget lists: the shown tools, with the tool chosen for the widget first.
    var widgetTools: [AIToolUsage] {
        let shown = (presentation ?? AIUsagePresentation()).apply(shownTools)
        guard let chosen = widgetTool, let index = shown.firstIndex(where: { $0.tool == chosen }) else {
            return shown
        }
        return [shown[index]] + shown.enumerated().filter { $0.offset != index }.map(\.element)
    }

    /// The tool chosen for the widget when it is no longer found or signed in, or has been switched off.
    var unavailableWidgetTool: AITool? {
        guard let chosen = widgetTool, !shownTools.contains(where: { $0.tool == chosen }) else { return nil }
        return chosen
    }
}
