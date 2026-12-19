import GlassWorkCore
import SwiftUI

/// Words for a tool's status. Tools that are not found or not signed in are listed only here, in Settings.
enum AIToolStatusText {
    static func title(_ status: AIToolStatus) -> String {
        switch status {
        case .signedIn: loc("Found, signed in")
        case .notSignedIn, .unreadable: loc("Found, not signed in")
        case .notFound: loc("Not found on this Mac")
        case .switchedOff: loc("Switched off")
        }
    }

    /// The short answer for a tool that has gone, as the small widget says it.
    static func headline(_ status: AIToolStatus) -> String {
        switch status {
        case .signedIn: ""
        case .notSignedIn, .unreadable: loc("Not signed in")
        case .notFound: loc("Not found")
        case .switchedOff: loc("Switched off")
        }
    }

    /// Why the tool is not shown, from what the collectors saw. Nil when nothing is wrong.
    static func reason(_ status: AIToolStatus, tool: AITool) -> String? {
        switch status {
        case .notSignedIn: loc("No usage yet")
        case .unreadable: loc("Can't read \(tool.title) usage")
        case .signedIn, .notFound, .switchedOff: nil
        }
    }

    /// How to fix it, for tools whose limits GlassWork can read.
    static func hint(_ status: AIToolStatus, tool: AITool) -> String? {
        switch status {
        case .signedIn, .switchedOff:
            return nil
        case .notSignedIn, .unreadable, .notFound:
            let command: String? = switch tool {
            case .claudeCode: "/login"
            case .codex: "codex login"
            case .copilotCLI: "gh auth login"
            case .geminiCLI, .openCode, .droid: nil
            }
            guard let command else { return nil }
            let name = tool.title
            return loc("Install \(name) and sign in with \(command).")
        }
    }

    static func tint(_ status: AIToolStatus) -> Color {
        switch status {
        case .signedIn: Palette.green
        case .notSignedIn, .unreadable: Palette.orange
        case .notFound, .switchedOff: .secondary
        }
    }
}

/// Every supported tool with its status, for the module's Settings page.
public struct AIToolStatusSection: View {
    private let reading: AIUsageReading?

    public init(reading: AIUsageReading?) {
        self.reading = reading
    }

    public var body: some View {
        Section(loc("Tools")) {
            if let reading {
                KeyboardNavigationRows(AITool.allCases) { tool in
                    row(tool, status: reading.status(of: tool))
                }
                Text(loc("Only tools that are found and signed in appear in the menu bar, panel and widgets."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text(loc("Reading usage…")).foregroundStyle(.secondary)
            }
        }
    }

    private func row(_ tool: AITool, status: AIToolStatus) -> some View {
        let detail = [AIToolStatusText.reason(status, tool: tool), AIToolStatusText.hint(status, tool: tool)]
            .compactMap(\.self)
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            AIToolBadge(tool: tool, size: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(tool.title)
                ForEach(detail, id: \.self) { line in
                    Text(line)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            Text(AIToolStatusText.title(status))
                .font(.system(size: 12))
                .foregroundStyle(AIToolStatusText.tint(status))
        }
    }
}
