import GlassWorkCore

/// Words for why Keep Awake is on by itself, shared by the menu bar, the Hub and the Dock.
enum KeepAwakeText {
    static func reason(_ reason: KeepAwakeReason) -> String {
        switch reason {
        case let .app(name): loc("\(name) is running")
        case .building: loc("Building")
        case .agents: loc("AI agent running")
        case .downloading: loc("Downloading")
        case .power: loc("On power")
        }
    }
}
