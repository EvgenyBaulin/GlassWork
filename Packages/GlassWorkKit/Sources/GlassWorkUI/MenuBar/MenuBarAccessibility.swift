import GlassWorkCore

public extension MenuBarItemRenderer {
    /// A current reading without tooltip history, including state hidden by bitmap rendering.
    func accessibilityValue() -> String {
        let content = ItemContent.content(module, monitor: monitor, style: .precise, options: options)
        if case let .battery(level, state) = content.glyph {
            let power = switch state {
            case .charging: loc("Charging")
            case .pluggedIn: loc("Plugged in")
            case .discharging: loc("On battery")
            }
            return "\(Format.percent(level)), \(power)"
        }
        var values = [
            content.prefix,
            content.figure,
            content.secondLine,
            content.accent?.text,
            content.detail,
            content.note,
        ]
        .compactMap(\.self).filter { !$0.isEmpty }
        if module == .nowPlaying, let session = monitor.nowPlaying.session {
            values.append(session.isPlaying ? loc("Playing") : loc("Paused"))
        }
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }.joined(separator: ", ")
    }
}
