import AppKit
import GlassWorkCore
import GlassWorkUI
import SwiftUI

struct AboutPane: View {
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    private var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
    }

    var body: some View {
        AboutPageView(
            icon: Image(nsImage: NSApp.applicationIconImage),
            version: version,
            build: build,
            openGuide: AppHelp.openGuide,
            reportProblem: AppHelp.reportProblem
        )
    }
}

@MainActor
extension SettingsChange {
    /// What the toast names after an undo or redo.
    var title: String {
        if let module {
            return module.title
        }
        return switch area {
        case .modules: loc("Module settings")
        case .numberStyle: loc("Number style")
        case .hiding: loc("Hiding")
        case .alerts: loc("Alerts")
        case .widgets: loc("Widgets")
        case .personalWidgets: loc("Personal widgets")
        case .dock: loc("Dock")
        case .weather: loc("Weather")
        case .rates: loc("Rates")
        case .clipboard: loc("Clipboard")
        case .fans: loc("Fans")
        case .windowTiles: loc("Window Tiles")
        case .hub: loc("GlassWork list")
        case .island: loc("Island")
        case .diagnosticLog: loc("Diagnostic log")
        case .shortcuts: loc("Shortcuts")
        case .regional: loc("Language and time")
        case .other: loc("Settings")
        }
    }
}
