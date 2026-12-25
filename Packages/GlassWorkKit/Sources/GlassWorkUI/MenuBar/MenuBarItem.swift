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
    /// The figure with the glyph marks of `MenuBarArrowText`, drawn in the bar instead of `figure`.
    var markedFigure: String?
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
    public var artworkID: String?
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
        case .download, .upload, .diskRead, .diskWrite: LocalizedFormat.rate(value)
        case .temperature: Format.temperature(value)
        default: "\(Int(value))"
        }
    }

    /// How fast the fan glyph turns, from 0 (stopped) to 1.
    public var spin = 0.0

    /// Gives the content its Labelled text, so the item can be measured without knowing the module.
    mutating func nameLabel(_ module: ModuleID) {
        if label == nil, !module.shortLabel.isEmpty {
            label = module.shortLabel
        }
    }

    static func content(
        _ module: ModuleID,
        monitor: SystemMonitor,
        style: NumberStyle,
        options: [String: String] = [:]
    ) -> ItemContent {
        var result = baseContent(module, monitor: monitor, style: style, options: options)
        result.nameLabel(module)
        if HardwareDisplayOptions.modules.contains(module) {
            let display = HardwareDisplayOptions(options: options)
            if let period = display.period { result.graphSpan = period }
            if !display.showsHistory { result.metric = nil; result.values = [] }
        }
        return result
    }

    private static func baseContent(
        _ module: ModuleID,
        monitor: SystemMonitor,
        style: NumberStyle,
        options: [String: String] = [:]
    ) -> ItemContent {
        switch module {
        case .updates: updates(
                count: monitor.softwareUpdates.count, checked: monitor.softwareUpdates.store.lastCheckDate,
                options: options
            )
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
        case .deviceBatteries: deviceBatteries(
                monitor.knownDeviceBatteries.isEmpty ? monitor.deviceBatteries : monitor.knownDeviceBatteries,
                options: options
            )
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
        let requested = SensorChoice.shown(by: options)
        let choice = monitor.sensors?.celsius(for: requested) == nil ? SensorChoice.averageCPU : requested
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

/// A preview drawn by the status item's renderer, at the menu bar's 24 pt height.
public struct MenuBarItemView: View {
    private let module: ModuleID
    private let style: DisplayStyle
    private let numbers: NumberStyle
    private let options: [String: String]
    private let monitor: SystemMonitor
    /// As wide as what it shows now, so a preview lines up with the rows around it.
    private let fitsContent: Bool

    public init(
        module: ModuleID,
        style: DisplayStyle,
        numbers: NumberStyle,
        options: [String: String] = [:],
        monitor: SystemMonitor,
        fitsContent: Bool = false
    ) {
        self.module = module
        self.style = style
        self.numbers = numbers
        self.options = options
        self.monitor = monitor
        self.fitsContent = fitsContent
    }

    public var body: some View {
        var content = ItemContent.content(module, monitor: monitor, style: numbers, options: options)
        if fitsContent {
            content.template = content.text(for: style)
        }
        return MenuBarItemPreview(
            module: module,
            style: style,
            content: content,
            numbers: numbers,
            monitor: monitor
        )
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
        func measured(_ text: String) -> CGFloat {
            ceil(MenuBarArrowText.attributed(text, attributes: [.font: font]).size().width)
        }
        let accent = content.accent.map { 4 + measured($0.text) } ?? 0
        var text = content.figureWidth ?? max(
            measured(content.template),
            measured(content.text(for: style)) + accent,
            measured(content.secondLine ?? "")
        )
        if ChargingLook.isCharging(content), ChargingLook.boltFollowsFigure(style) {
            text += ChargingLook.boltGap + ChargingLook.boltWidth
        }
        let padding: CGFloat = 8
        if content.isHidden {
            return 0
        }
        let graph = MenuBarItemRenderer.graphWidth(content, style: style)
        let graphGap: CGFloat = graph > 0 ? 4 : 0
        return switch style {
        case .symbol: 16 + padding
        case .figure: (content.showsSymbol ? 16 + 4 : 0) + text + padding
        case .graph:
            if case .battery = content.glyph {
                graph + padding
            } else {
                16 + graphGap + graph + padding
            }
        case .graphAndFigure: graph + graphGap + text + padding
        case .labelled: (content.label.map { MenuBarItemRenderer.labelWidth($0) + 4 } ?? 0) + text + padding
        }
    }
}
