import GlassWorkCore
import SwiftUI

/// Example values for previews and galleries: a dash teaches nothing about what a module will show.
/// Live items never use them, so they keep saying honestly that nothing has been read yet.
extension ItemContent {
    /// Fills a missing reading (a dash) with an example. `isTile` asks for the short form a Dock tile has room for.
    mutating func fillSample(_ module: ModuleID, numbers: NumberStyle, isTile: Bool = false) {
        if accent?.text == "—" {
            accent?.text = "↑ " + 0.4.formatted(.number.precision(.fractionLength(1))) + "%"
        }
        // Overview writes one dash per number, anywhere in the line; everything else ends with its dash.
        guard figure.hasSuffix("—") || (module == .overview && figure.contains("—")) else { return }
        switch module {
        case .overview:
            let samples = ["42%", "63%", "28%", "71%"]
            figure = Self.fill(figure, with: samples)
            markedFigure = markedFigure.map { Self.fill($0, with: samples) }
        case .network:
            let download = "↓ \(LocalizedFormat.rate(1_200_000, style: numbers))"
            if figure == "—" {
                secondLine = "↑ \(LocalizedFormat.rate(240_000, style: numbers))"
                metric = .download
                glyph = nil
                figure = download
            } else {
                // Only one direction is under the "hide slower than" limit.
                figure = figure.replacing("↓ —", with: download)
                    .replacing("↑ —", with: "↑ \(LocalizedFormat.rate(240_000, style: numbers))")
            }
        default:
            guard let sample = Self.sample(module, isTile: isTile) else { return }
            // Sensors write which reading it is before the dash, so only the dash is replaced.
            figure = figure.replacing("—", with: sample)
            if module == .colours { swatch = Color(hex: sample); symbol = "circle.fill" }
            // The idle note is as short as its dash; the example needs its own room.
            if module == .nowPlaying { figureWidth = nil }
        }
        isDimmed = false
    }

    private static func fill(_ text: String, with samples: [String]) -> String {
        var parts = text.components(separatedBy: "—")
        var result = parts.removeFirst()
        for (index, part) in parts.enumerated() {
            result += samples[index % samples.count] + part
        }
        return result
    }

    private static func sample(_ module: ModuleID, isTile: Bool) -> String? {
        switch module {
        case .cpu, .memory, .gpu, .disk, .aiUsage: "42%"
        case .battery, .deviceBatteries: "82%"
        case .sensors: "54°"
        case .weather: "12°"
        case .fans: loc("\(Format.rpm(1850)) rpm")
        case .calendar where isTile: loc("\(25) min")
        case .calendar: loc("in \(span(25 * 60)) · \(loc("gallery.event"))")
        case .nowPlaying where isTile: "1:24"
        case .nowPlaying: loc("gallery.song")
        case .worldClocks: "14:30"
        case .timers: "4:12"
        case .countdown: loc("\(12) d")
        case .todos: "3"
        case .eject: "1"
        case .sunMoon: "↓ 19:40"
        case .colours: "#3478F6"
        case .git: "main ±3"
        case .devServers: ":3000"
        case .docker: "3"
        case .ping: loc("\(24) ms")
        case .wifi: DeveloperText.decibels(-54)
        case .rates: 92.5.formatted(.number.precision(.fractionLength(2)))
        default: nil
        }
    }
}

extension EnvironmentValues {
    /// Set on previews and galleries of Dock tiles, so a tile with nothing read yet shows an example value.
    @Entry var showsSampleValues = false
}
