import GlassWorkCore
import SwiftUI

/// Short text after an item's figure. `color` nil follows the bar, like the rest of the item.
public struct ItemAccent {
    public var text: String
    public var color: Color?

    public init(text: String, color: Color?) {
        self.text = text
        self.color = color
    }
}

/// Weather, Rates and Clipboard: items fed by their own stores instead of the system monitor.
extension ItemContent {
    /// How long the item shows a tick after something was copied.
    private static let copiedFlash: TimeInterval = 3
    private static let lastItemLength = 12

    /// The figure as a style shows it.
    func text(for style: DisplayStyle) -> String {
        guard let prefix, style != .labelled else { return figure }
        return "\(prefix) \(figure)"
    }

    /// Points for the graph styles, or nil for items without a graph.
    func graphValues(_ monitor: SystemMonitor) -> [Double]? {
        values ?? metric.map { monitor.graphValues($0, span: graphSpan, maxPoints: 30) }
    }

    /// Title and artist next to the cover while something plays, then only a note, or nothing if the user prefers.
    static func nowPlaying(_ store: NowPlayingStore, options: [String: String], at date: Date = Date()) -> ItemContent {
        guard let session = store.session else {
            var idle = ItemContent(figure: "—", template: "—")
            idle.isDimmed = true
            idle.glyph = .bars(equalizer(phase: nil))
            idle.isHidden = options[ModuleOption.hideWhenIdle] != "false"
            return idle
        }
        let show = NowPlayingOptions(options: options)
        let text = [session.track.title, session.track.artist].compactMap(\.self).joined(separator: " — ")
        var content = ItemContent(figure: text, template: text)
        content.figureWidth = figureWidth(text, options: options)
        content.detail = show.showsSource ? session.sourceName : nil
        content.isHidden = show.hidesPausedItem && !session.isPlaying
        content.glyph = .bars(equalizer(phase: session.isPlaying ? Int(date.timeIntervalSince1970 / 2) : nil))
        if session.isPlaying {
            content.artwork = show.showsArtwork ? store.artwork : nil
            content.artworkID = show.showsArtwork ? session.artworkID : nil
        } else {
            content.symbol = "pause.fill"
            content.isDimmed = true
        }
        return content
    }

    /// As wide as the text and no wider than the setting, so it changes with the track and not while it plays.
    private static func figureWidth(_ text: String, options: [String: String]) -> CGFloat {
        let limit = CGFloat(options[ModuleOption.maxWidth].flatMap(Double.init) ?? ModuleOption.defaultMaxWidth)
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        return min(ceil((text as NSString).size(withAttributes: [.font: font]).width), limit)
    }

    /// Bars for the graph styles. They change with each menu bar refresh: a real meter would need audio access.
    static func equalizer(phase: Int?) -> [Double] {
        guard let phase else { return [0.15, 0.15, 0.15, 0.15, 0.15] }
        return (0 ..< 5).map { bar in
            let value = (phase &* 7 &+ bar &* 13) % 10
            return Double(abs(value)) / 10 * 0.8 + 0.2
        }
    }

    static func weather(_ store: WeatherStore) -> ItemContent {
        guard let report = store.primaryReport else {
            var empty = ItemContent(figure: "—", template: "-88°")
            empty.isDimmed = store.status == .loading
            return empty
        }
        var content = ItemContent(figure: store.settings.options.degrees(report.current.temperature), template: "-88°")
        content.symbol = store.isStale ? "icloud.slash" : report.current.condition.symbol(isDay: report.current.isDay)
        content.label = report.place.isCurrentLocation ? nil : String(report.place.name.prefix(3)).uppercased()
        content.isDimmed = store.isStale
        content.values = report.hours.prefix(store.settings.options.hourCount(capacity: 12))
            .map { store.settings.options.temperatureValue($0.temperature) }
        content.domain = padded(content.values ?? [])
        return content
    }

    static func rates(_ store: RatesStore) -> ItemContent {
        guard let pair = store.settings.shownPair else { return ItemContent(figure: "—", template: "—") }
        let quote = store.snapshot.quote(for: pair)
        let isOld = store.isStale || store.isUnavailable(pair)
        var content = ItemContent(
            figure: quote.map { Format.exchangeRate($0.value, digits: store.settings.digits(for: pair)) } ?? "—",
            template: "\(pair.base) \(pair.source == .coinGecko ? "888,888" : "888.88") ↑ 99.9%"
        )
        content.showsSymbol = false
        content.prefix = store.settings.showsFlags ? store.settings.title(for: pair) : pair.base
        content.label = content.prefix
        content.isDimmed = isOld
        content.accent = store.settings.changeMode == .hidden ? nil
            : accent(quote, isOld: isOld, isMonochrome: store.settings.isMonochrome, settings: store.settings)
        content.values = quote.map { store.settings.history(of: $0).map(\.value) }
        content.domain = padded(content.values ?? [])
        return content
    }

    private static func accent(
        _ quote: RateQuote?,
        isOld: Bool,
        isMonochrome: Bool,
        settings: RatesSettings
    ) -> ItemAccent {
        guard let quote, !isOld else { return ItemAccent(text: "—", color: nil) }
        // The arrow carries the sign, so the figure is unsigned: the amount, or the percent by default.
        let change = settings.changeMode == .absolute
            ? Format.exchangeRateChange(quote.change, of: quote.value, digits: settings.digits(for: quote.pair))
            : abs(quote.changeShare * 100).formatted(.number.precision(.fractionLength(1))) + "%"
        // System green and red adapt to the bar, unlike the panel's green, which is too pale on a light one.
        return ItemAccent(
            text: "\(quote.isUp ? "↑" : "↓") \(change)",
            color: isMonochrome ? nil : quote.isUp ? .green : .red
        )
    }

    static func clipboard(_ store: ClipboardStore) -> ItemContent {
        let settings = store.settings
        let count = store.history.entries.count
        var content = ItemContent(figure: "\(count)", template: settings.showsLastItem ? "npm run dev…" : "999")
        if settings.showsLastItem, let last = store.history.entries.first {
            let title = last.kind == .image ? loc("Image") : last.title
            content.figure = title.count > lastItemLength ? "\(title.prefix(lastItemLength - 1))…" : title
        }
        content.isDimmed = !settings.isRecording
        if let copied = store.lastCapture, Date().timeIntervalSince(copied) < copiedFlash {
            content.symbol = "checkmark"
        }
        return content
    }

    /// A range that fills the graph: rates move by a percent, so a scale from zero would show a flat line.
    static func padded(_ values: [Double]) -> ClosedRange<Double>? {
        guard let low = values.min(), let high = values.max() else { return nil }
        let margin = high > low ? (high - low) * 0.15 : max(abs(high) * 0.01, 0.000_1)
        return (low - margin) ... (high + margin)
    }
}
