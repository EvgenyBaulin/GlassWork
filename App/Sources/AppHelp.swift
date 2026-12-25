import AppKit
import GlassWorkCore
import GlassWorkUI

/// Where the Help menu, the menu bar menu and About lead.
@MainActor
enum AppHelp {
    private static let guide = URL(string: "https://github.com/EvgenyBaulin/GlassWork#readme")
    private static let issues = URL(string: "https://github.com/EvgenyBaulin/GlassWork/issues")

    static func openGuide() {
        if let guide {
            NSWorkspace.shared.open(guide)
        }
    }

    /// Opens a draft and stops there: sending it, and to whom, stays with the user. The diagnostic log goes
    /// with it when there is one. Without a mail app, the project's issues page opens instead.
    static func reportProblem() {
        let log = DiagnosticLog.defaultURL
        let hasLog = FileManager.default.fileExists(atPath: log.path(percentEncoded: false))
        let items: [Any] = hasLog ? [log] : [loc("Describe what went wrong:")]
        guard let service = NSSharingService(named: .composeEmail), service.canPerform(withItems: items) else {
            if let issues {
                NSWorkspace.shared.open(issues)
            }
            return
        }
        service.subject = hasLog ? loc("GlassWork diagnostic log") : loc("GlassWork problem report")
        service.perform(withItems: items)
    }
}
