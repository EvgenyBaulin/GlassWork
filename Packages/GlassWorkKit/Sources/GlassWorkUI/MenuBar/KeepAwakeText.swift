import GlassWorkCore

/// Words for why Keep Awake is on by itself, shared by the menu bar, the Hub and the Dock.
enum KeepAwakeText {
    static func reason(_ reason: KeepAwakeReason) -> String {
        switch reason {
        case let .app(name): loc("\(name) is running")
        case .building: loc("Building")
        case .agents: loc("AI agent running")
        case .downloading: loc("Downloading")
        case .scheduled: loc("On schedule")
        case .power: loc("On power")
        }
    }

    /// A length of Keep Awake on a button or in a list. Nil is until it is turned off.
    static func length(_ minutes: Int?) -> String {
        guard let minutes, minutes > 0 else { return loc("Until off") }
        switch minutes {
        case 60: return loc("1 hour")
        case 120: return loc("2 hours")
        case 300: return loc("5 hours")
        case ..<60: return loc("\(minutes) min")
        default:
            let (hours, rest) = (minutes / 60, minutes % 60)
            return rest == 0 ? loc("\(hours) h") : loc("\(hours) h \(rest) min")
        }
    }
}
