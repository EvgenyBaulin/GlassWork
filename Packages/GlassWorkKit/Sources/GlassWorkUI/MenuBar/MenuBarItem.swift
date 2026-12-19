import GlassWorkCore
import SwiftUI

/// A small drawing used instead of a sparkline.
public enum ItemGlyph: Equatable {
    case ring(Double)
    /// One dot per thing, up to five: filled first, then faint.
    case dots(filled: Int, faint: Int)
    /// The module has no history to draw, so the graph repeats its symbol.
    case symbol
    /// Level meter bars, each from 0 to 1.
    case bars([Double])
    /// A thin horizontal bar filled from 0 to 1, for items that measure progress instead of keeping a history.
    case progress(Double)
    /// A battery filled to the charge, with a bolt while charging and a plug when powered but not charging.
    case battery(level: Double, state: BatteryPowerState)
}

/// Where the Mac gets its power, as the battery glyph shows it.
public enum BatteryPowerState: Equatable, Sendable {
    case discharging
    case charging
    case pluggedIn

    public init(_ sample: BatterySample) {
        self = if sample.isCharging {
            .charging
        } else if sample.isOnAC {
            .pluggedIn
        } else {
            .discharging
        }
    }
}

/// The charging look of the Battery item: a green battery, and a green bolt after the figure.
@MainActor
enum ChargingLook {
    /// Room the bolt takes after the figure, with the gap before it.
    static let boltWidth: CGFloat = 8
    static let boltGap: CGFloat = 2

    static func isCharging(_ content: ItemContent) -> Bool {
        if case .battery(_, .charging) = content.glyph {
            return true
        }
        return false
    }

    /// Styles that write the figure get the bolt beside it; the others keep it inside the battery.
    static func boltFollowsFigure(_ style: DisplayStyle) -> Bool {
        style == .figure || style == .graphAndFigure || style == .labelled
    }

    /// The system green on a dark bar. On a light bar it is too pale against white, so a deeper green is used.
    static func green(dark: Bool) -> NSColor {
        dark ? NSColor(srgbRed: 0.188, green: 0.820, blue: 0.345, alpha: 1)
            : NSColor(srgbRed: 0.141, green: 0.541, blue: 0.239, alpha: 1)
    }
}

/// Keys in `ModuleSettings.options`.
public enum ModuleOption {
    public static let sensor = "sensor"
    public static let fanFigure = "figure"
    public static let eachFan = "eachFan"
    public static let maxWidth = "maxWidth"
    public static let defaultMaxWidth = 180.0
    public static let hideWhenIdle = "hideWhenIdle"
    public static let onlineLyrics = "onlineLyrics"
}

public extension SensorChoice {
    /// The temperature a module's options ask for. Anything unreadable means the default.
    static func shown(by options: [String: String]) -> SensorChoice {
        options[ModuleOption.sensor].flatMap(SensorChoice.init(rawValue:)) ?? .averageCPU
    }
}

/// What a module shows in the menu bar right now.
@MainActor
public struct ItemContent {
    public var figure: String
    public var secondLine: String?
    public var metric: Metric?
    public var domain: ClosedRange<Double>?
    /// Set only for alerts; items are monochrome otherwise.
    public var alert: Color?
    /// Longest expected text, so the item keeps one width as figures change.
    public var template: String
    /// Replaces the module's symbol, for items whose glyph carries meaning.
    public var symbol: String?
    /// False for items that read fine as text alone.
    public var showsSymbol = true
    /// Fills the symbol with a colour of its own, which keeps the image from being a template.
    public var swatch: Color?
    /// Drawn before the figure, except in the Labelled style, where the label says the same.
    public var prefix: String?
    /// Replaces the module's short label in the Labelled style.
    public var label: String?
    /// Drawn after the figure, in its own color.
    public var accent: ItemAccent?
    /// Graph points for modules that do not come from the system monitor.
    public var values: [Double]?
    /// Faded, because the data is old or the module is paused.
    public var isDimmed = false
    /// Drawn by the graph styles instead of a sparkline.
    public var glyph: ItemGlyph?
    /// How much of a variable symbol is drawn, from 0 to 1.
    public var symbolLevel: Double?
    /// Extra tooltip line.
    public var detail: String?
    /// A few words the Hub tile shows where a graph would go.
    public var note: String?
    /// Cover drawn in place of the symbol. The image is no longer a template then.
    public var artwork: Data?
    /// Long text is cut to this width instead of the item taking the template's width.
    public var figureWidth: CGFloat?
    /// Takes no room in the menu bar. The item stays, so it can come back by itself.
    public var isHidden = false
    /// Seconds of history the graph styles draw for a system metric.
    public var graphSpan: TimeInterval = 60

    /// Text for a raw metric value, used by tooltips.
    func format(_ value: Double) -> String {
        switch metric {
        case .cpu, .memory, .gpu: Format.percent(value)
        case .download, .upload, .diskRead, .diskWrite: Format.rate(value)
        case .temperature: Format.temperature(value)
        default: "\(Int(value))"
        }
    }

    /// How fast the fan glyph turns, from 0 (stopped) to 1.
    public var spin = 0.0

    static func content(
        _ module: ModuleID,
        monitor: SystemMonitor,
        style: NumberStyle,
        options: [String: String] = [:]
    ) -> ItemContent {
        switch module {
        case .overview: overview(monitor, options: options)
        case .cpu: cpu(monitor, style: style, options: options)
        case .memory: memory(monitor.memory, style: style, options: options)
        case .gpu: gpu(monitor, style: style, options: options)
        case .disk: disk(monitor.volumes.first, activity: monitor.diskActivity, style: style, options: options)
        case .network: network(
                monitor.network, style: style, options: options,
                ethernet: monitor.developer.ethernet,
                ping: monitor.developer.ethernetProbes.latest,
                loss: monitor.developer.ethernetProbes.loss,
                wifi: monitor.developer.wifi
            )
        case .battery: battery(monitor.battery, style: style, options: options)
        case .sensors, .fans: thermal(module, monitor, options: options)
        case .uptime: uptime(since: SystemClock.bootTime() ?? .now, options: options)
        case .timers, .stopwatch, .countdown, .worldClocks, .date:
            everyday(module, monitor.everyday, options: options)
        case .sunMoon:
            sunMoon(monitor.sunPlace, zone: monitor.sunZone, options: options)
        case .calendar: calendar(monitor.agenda.events, at: Date(), options: options)
        case .endsIn: endsIn(monitor.agenda.events, at: Date(), options: options)
        case .todos: todos(monitor.agenda, at: Date(), options: options)
        case .eject:
            eject(monitor.ejectableVolumes, activity: EjectActivity.shared, options: options)
        case .deviceBatteries: deviceBatteries(monitor.deviceBatteries, options: options)
        case .keepAwake: keepAwake(monitor.everyday)
        case .notes: notes(monitor.everyday.data.note)
        case .colours: colours(monitor.everyday)
        case .vpn: vpn(monitor.developer.vpn, options: options, netGuard: monitor.netGuard?.display)
        case _ where ModuleID.developerCollected.contains(module):
            developer(module, monitor.developer, options: options)
        case .weather: weather(monitor.weather)
        case .rates: rates(monitor.rates)
        case .clipboard: clipboard(monitor.clipboard)
        case .shelf: shelf(monitor.shelf)
        case .nowPlaying: nowPlaying(monitor.nowPlaying, options: options)
        default: ItemContent(figure: "—", template: "—")
        }
    }

    init(
        figure: String,
        secondLine: String? = nil,
        metric: Metric? = nil,
        domain: ClosedRange<Double>? = nil,
        alert: Color? = nil,
        template: String
    ) {
        self.figure = figure
        self.secondLine = secondLine
        self.metric = metric
        self.domain = domain
        self.alert = alert
        self.template = template
    }

    /// "On" or "Off" in the bar; why it is on by itself goes to the tooltip and the Hub tile.
    static func keepAwake(_ store: EverydayStore) -> ItemContent {
        var item = ItemContent(figure: store.isKeepingAwake ? loc("On") : loc("Off"), template: "Off")
        if let reason = store.keepAwakeReason {
            item.detail = KeepAwakeText.reason(reason)
            item.note = item.detail
        }
        return item
    }

    static func notes(_ note: String) -> ItemContent {
        let firstLine = note.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: \.isNewline).first.map(String.init)?
            .trimmingCharacters(in: .whitespaces) ?? ""
        var item = ItemContent(
            figure: firstLine.isEmpty ? loc("No note") : CalendarItem.title(firstLine, limit: 20),
            template: String(repeating: "m", count: 20)
        )
        item.isDimmed = firstLine.isEmpty
        item.glyph = .symbol
        item.figureWidth = 120
        item.detail = firstLine.isEmpty ? nil : firstLine
        return item
    }

    private static func thermal(
        _ module: ModuleID,
        _ monitor: SystemMonitor,
        options: [String: String]
    ) -> ItemContent {
        module == .fans ? fans(monitor, options: options) : sensors(monitor, options: options)
    }

    private static func sensors(_ monitor: SystemMonitor, options: [String: String]) -> ItemContent {
        let choice = SensorChoice.shown(by: options)
        let celsius = monitor.sensors?.celsius(for: choice)
        return ItemContent(
            figure: "\(choice.menuPrefix) \(celsius.map(Format.temperature) ?? "—")",
            metric: .temperature,
            domain: 20 ... 110,
            alert: (celsius ?? 0) >= Double(options.number(ItemOption.warnAbove, default: 95))
                ? Palette.orange : nil,
            template: "\(choice.menuPrefix) \(Format.temperature(100))"
        )
    }

    private static func fans(_ monitor: SystemMonitor, options: [String: String]) -> ItemContent {
        let fans = monitor.sensors?.fans ?? []
        let eachFan = options[ModuleOption.fanFigure] == ModuleOption.eachFan && fans.count >= 2
        let average = monitor.sensors?.averageFanRPM
        let figure = if eachFan {
            loc("L \(Format.rpm(fans[0].rpm)) · R \(Format.rpm(fans[1].rpm))")
        } else {
            average.map { loc("\(Format.rpm($0)) rpm") } ?? "—"
        }
        var content = ItemContent(
            figure: figure,
            metric: .fan,
            // Max is the only state that earns the alert color.
            alert: fans.contains { $0.isManual && $0.target >= $0.maximum } ? Palette.orange : nil,
            template: eachFan ? loc("L \(Format.rpm(5800)) · R \(Format.rpm(5800))") : loc("\(Format.rpm(5800)) rpm")
        )
        let moving = fans.filter { $0.rpm > 0 }
        content.spin = moving.isEmpty ? 0 : max(moving.map(\.share).max() ?? 0, 0.1)
        return content
    }

    private static func everyday(
        _ module: ModuleID,
        _ store: EverydayStore,
        options: [String: String]
    ) -> ItemContent {
        let now = Date()
        switch module {
        case .timers:
            return timers(store.data.timers, finished: store.data.finishedTimers, at: now, options: options)
        case .stopwatch:
            return ItemContent(figure: store.data.stopwatch.elapsed(at: now).clockText, template: "88:88:88")
        case .countdown:
            let next = store.data.sortedDates(from: now).first
            var item = ItemContent(figure: next.map { loc("\($0.daysLeft(from: now)) d") } ?? "—", template: "888 d")
            item.glyph = .progress(ItemProgress.countdown(store.data.dates, at: now))
            return item
        case .worldClocks:
            return worldClocks(store.data.cities, at: now, options: options)
        default:
            let date = DateItemText(options: options)
            let template = date.showsWeek ? "Wed, 28 Sep · W52" : "Wed, 28 Sep"
            return ItemContent(figure: date.text(for: now), template: template)
        }
    }
}

/// A module in one of the five display styles, at the menu bar's 24 pt height.
public struct MenuBarItemView: View {
    private let module: ModuleID
    private let style: DisplayStyle
    private let numbers: NumberStyle
    private let options: [String: String]
    private let monitor: SystemMonitor

    public init(
        module: ModuleID,
        style: DisplayStyle,
        numbers: NumberStyle,
        options: [String: String] = [:],
        monitor: SystemMonitor
    ) {
        self.module = module
        self.style = style
        self.numbers = numbers
        self.options = options
        self.monitor = monitor
    }

    public var body: some View {
        let content = ItemContent.content(module, monitor: monitor, style: numbers, options: options)
        HStack(spacing: 4) {
            switch style {
            case .symbol: symbol(content)
            case .figure:
                if content.showsSymbol {
                    symbol(content)
                }
                figure(content)
            case .graph: symbol(content); graph(content)
            case .graphAndFigure: graph(content); figure(content)
            case .labelled: label(content); figure(content)
            }
        }
        .foregroundStyle(content.alert ?? .primary)
        .opacity(content.isDimmed ? 0.5 : 1)
        .frame(height: 22)
        .padding(.horizontal, 4)
        .allowsHitTesting(false)
    }

    /// Fixed item width, so the menu bar never jiggles as figures change.
    @MainActor
    public static func width(
        module: ModuleID,
        style: DisplayStyle,
        numbers: NumberStyle,
        options: [String: String] = [:],
        monitor: SystemMonitor
    ) -> CGFloat {
        let content = ItemContent.content(module, monitor: monitor, style: numbers, options: options)
        return width(content, style: style)
    }

    /// The width for content already read. A charging battery adds its bolt after the figure.
    static func width(_ content: ItemContent, style: DisplayStyle) -> CGFloat {
        let font = NSFont.monospacedDigitSystemFont(ofSize: content.secondLine == nil ? 12 : 9, weight: .medium)
        var text = content.figureWidth
            ?? ceil(MenuBarArrowText.attributed(content.template, attributes: [.font: font]).size().width)
        if ChargingLook.isCharging(content), ChargingLook.boltFollowsFigure(style) {
            text += ChargingLook.boltGap + ChargingLook.boltWidth
        }
        let padding: CGFloat = 8
        if content.isHidden {
            return 0
        }
        return switch style {
        case .symbol: 16 + padding
        case .figure: (content.showsSymbol ? 16 + 4 : 0) + text + padding
        case .graph: 16 + 4 + graphWidth + padding
        case .graphAndFigure: graphWidth + 4 + text + padding
        case .labelled: 8 + 4 + text + padding
        }
    }

    private static let graphWidth: CGFloat = 34

    private func symbol(_ content: ItemContent) -> some View {
        Image(systemName: content.symbol ?? module.symbol, variableValue: content.symbolLevel)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(content.swatch ?? .primary)
            .frame(width: 16)
    }

    private func figure(_ content: ItemContent) -> some View {
        VStack(alignment: .leading, spacing: -1) {
            HStack(spacing: 4) {
                Text.arrows(content.text(for: style))
                if let accent = content.accent {
                    Text(accent.text).foregroundStyle(accent.color ?? .primary)
                }
            }
            if let second = content.secondLine {
                Text.arrows(second)
            }
        }
        .font(.system(size: content.secondLine == nil ? 12 : 9, weight: .medium))
        .monospacedDigit()
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func graph(_ content: ItemContent) -> some View {
        switch content.glyph {
        case let .ring(value):
            Circle()
                .trim(from: 0, to: min(max(value, 0), 1))
                .stroke(style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: 12, height: 12)
        case let .dots(filled, faint):
            HStack(spacing: 2) {
                ForEach(0 ..< min(filled + faint, 5), id: \.self) { index in
                    Circle().opacity(index < filled ? 1 : 0.3).frame(width: 5, height: 5)
                }
            }
        case .symbol:
            if style == .graphAndFigure {
                symbol(content)
            }
        case let .progress(value):
            ZStack(alignment: .leading) {
                Capsule().opacity(0.25)
                Capsule().frame(width: Self.graphWidth * ItemProgress.clamp(value))
            }
            .frame(width: Self.graphWidth, height: 4)
        case .battery:
            symbol(content)
        case let .bars(levels):
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(Array(levels.enumerated()), id: \.offset) { _, level in
                    Capsule().frame(width: 3, height: 3 + 11 * level)
                }
            }
        case nil:
            if let values = content.graphValues(monitor) {
                Sparkline(
                    values: values,
                    domain: content.domain,
                    color: content.accent?.color ?? content.alert ?? .primary
                )
                .frame(width: Self.graphWidth, height: 16)
            }
        }
    }

    private func label(_ content: ItemContent) -> some View {
        let text = content.label ?? module.shortLabel
        let isLong = text.count > 3
        return VStack(spacing: isLong ? -1 : -1.5) {
            ForEach(Array(text.enumerated()), id: \.offset) { _, letter in
                Text(String(letter))
            }
        }
        .font(.system(size: isLong ? 5 : 6.5, weight: .bold))
        .frame(width: 8)
    }
}
