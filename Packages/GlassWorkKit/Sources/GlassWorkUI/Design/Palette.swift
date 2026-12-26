import GlassWorkCore
import SwiftUI
import WidgetKit

/// Accent colors shared by panels, tiles, charts and widgets.
public enum Palette {
    public static let indigo = Color(red: 0.388, green: 0.400, blue: 0.949)
    public static let blue = Color(red: 0.231, green: 0.510, blue: 0.965)
    public static let green = Color(red: 0.357, green: 0.831, blue: 0.373)
    public static let purple = Color(red: 0.659, green: 0.333, blue: 0.969)
    public static let orange = Color(red: 0.961, green: 0.620, blue: 0.043)
    public static let red = Color(red: 0.937, green: 0.267, blue: 0.267)
    public static let cyan = Color(red: 0.431, green: 0.776, blue: 0.878)
    public static let yellow = Color(red: 0.961, green: 0.784, blue: 0.259)
    public static let pink = Color(red: 0.925, green: 0.282, blue: 0.600)
    public static let teal = Color(red: 0.078, green: 0.722, blue: 0.651)
    public static let gray = Color(red: 0.557, green: 0.557, blue: 0.576)
}

public extension Color {
    /// The colour to write text in (`accent-text/*`): the accent itself in dark, a darker shade that stays readable
    /// on light glass. A colour without a text shade comes back as it is. Fills, bars and icons keep the accent.
    var asText: Color {
        let shade: String? = switch self {
        case Palette.blue, .blue: "Blue"
        case Palette.green, .green: "Green"
        case Palette.purple, .purple: "Purple"
        case Palette.orange, .orange: "Orange"
        case Palette.red, .red: "Red"
        case Palette.cyan, .cyan: "Cyan"
        case Palette.yellow, .yellow: "Yellow"
        case Palette.pink, .pink: "Pink"
        case Palette.teal, .teal: "Teal"
        default: nil
        }
        return shade.map { Color("AccentText/\($0)", bundle: .module) } ?? self
    }
}

/// Localized text from this package's string catalog, in the language the app shows now. A view that calls it
/// is redrawn when that language changes.
public func loc(_ key: String.LocalizationValue) -> String {
    let current = AppLocalization.current
    return String(localized: key, bundle: current.bundle, locale: current.locale)
}

/// For a text whose English words are already a key with another translation. The English is given here, so a
/// build without the compiled catalog still shows it rather than the key.
func loc(_ key: StaticString, english: String.LocalizationValue) -> String {
    let current = AppLocalization.current
    return String(localized: key, defaultValue: english, bundle: current.bundle, locale: current.locale)
}

public extension ModuleID {
    var title: String {
        switch self {
        case .updates: loc("Updates")
        case .overview: loc("Overview")
        case .cpu: loc("CPU")
        case .memory: loc("Memory")
        case .disk: loc("Disk")
        case .network: loc("Network")
        case .battery: loc("Battery")
        case .gpu: loc("GPU")
        case .sensors: loc("Sensors")
        case .fans: loc("Fans")
        case .uptime: loc("Uptime")
        case .aiUsage: loc("AI Usage")
        case .git: loc("Git")
        case .devServers: loc("Dev Servers")
        case .docker: loc("Docker")
        case .ping: loc("Internet response")
        case .vpn: loc("VPN")
        case .wifi: loc("Wi-Fi")
        case .worldClocks: loc("World Clocks")
        case .timers: loc("Timers")
        case .keepAwake: loc("Keep Awake")
        case .nowPlaying: loc("Now Playing")
        case .notes: loc("Notes")
        case .countdown: loc("Countdown")
        case .stopwatch: loc("Stopwatch")
        case .colours: loc("Colours")
        case .appearance: loc("Appearance")
        case .eject: loc("Eject")
        case .sunMoon: loc("Sun and Moon")
        case .date: loc("Date")
        case .deviceBatteries: loc("Device Batteries")
        case .calendar: loc("Calendar")
        case .endsIn: loc("Ends In")
        case .todos: loc("To-Dos")
        case .weather: loc("Weather")
        case .rates: loc("Rates")
        case .clipboard: loc("Clipboard")
        case .shelf: loc("Shelf")
        case .sound: loc("Sound")
        case .micCamera: loc("Mic & Camera")
        case .counter: loc("Counter")
        case .breathe: loc("Breathe")
        case .screenTime: loc("Screen Time")
        case .qrCode: loc("QR Code")
        case .generator: loc("Generator")
        case .textTools: loc("Text Tools")
        case .shortcuts: loc("Shortcuts")
        case .calculator: loc("Calculator")
        case .emoji: loc("Emoji")
        case .dictionary: loc("Dictionary")
        case .converter: loc("Converter")
        case .github: loc("GitHub")
        case .endpoints: loc("Endpoints")
        case .simulators: loc("Simulators")
        case .timestamp: loc("Timestamp")
        case .photoFrame: loc("Photo Frame")
        case .mirror: loc("Mirror")
        default: rawValue
        }
    }

    var symbol: String {
        switch self {
        case .updates: "arrow.down.circle"
        case .overview: "gauge.with.dots.needle.33percent"
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .disk: "internaldrive"
        case .network: "arrow.up.arrow.down"
        case .battery: "battery.75percent"
        case .gpu: "cube"
        case .sensors: "thermometer.medium"
        case .fans: "fan"
        case .uptime: "clock.arrow.circlepath"
        case .aiUsage: "sparkle"
        case .git: "arrow.triangle.branch"
        case .devServers: "server.rack"
        case .docker: "shippingbox"
        case .ping: "dot.radiowaves.left.and.right"
        case .vpn: "shield"
        case .wifi: "wifi"
        case .worldClocks: "globe"
        case .timers: "timer"
        case .keepAwake: "cup.and.heat.waves"
        case .nowPlaying: "music.note"
        case .notes: "note.text"
        case .countdown: "hourglass"
        case .stopwatch: "stopwatch"
        case .colours: "eyedropper"
        case .appearance: "circle.lefthalf.filled"
        case .eject: "eject"
        case .sunMoon: "sunrise"
        case .date, .calendar: "calendar"
        case .endsIn: "timer.circle"
        case .deviceBatteries: "battery.100percent.circle"
        case .todos: "checklist"
        case .weather: "cloud.sun"
        case .rates: "chart.line.uptrend.xyaxis"
        case .clipboard: "list.clipboard"
        case .shelf: "tray"
        case .sound: "speaker.wave.2.fill"
        case .micCamera: "mic.fill"
        case .counter: "number.circle"
        case .breathe: "wind"
        case .screenTime: "hourglass.bottomhalf.filled"
        case .qrCode: "qrcode"
        case .generator: "key"
        case .textTools: "textformat"
        case .shortcuts: "square.stack.3d.up"
        case .calculator: "plus.forwardslash.minus"
        case .emoji: "face.smiling"
        case .dictionary: "character.book.closed"
        case .converter: "arrow.left.arrow.right"
        case .github: "arrow.triangle.pull"
        case .endpoints: "waveform.path.ecg"
        case .simulators: "iphone"
        case .timestamp: "curlybraces"
        case .photoFrame: "photo"
        case .mirror: "video"
        default: "square.dashed"
        }
    }

    var tint: Color {
        switch self {
        case .overview, .uptime: Palette.gray
        case .cpu, .docker, .vpn, .wifi, .updates: Palette.blue
        case .aiUsage, .git: Palette.orange
        case .memory, .battery, .deviceBatteries, .devServers: Palette.green
        case .disk, .fans: Palette.cyan
        case .network, .ping: Palette.teal
        case .gpu: Palette.purple
        case .sensors, .date, .calendar, .endsIn: Palette.red
        case .todos: Palette.blue
        case .worldClocks: Palette.blue
        case .timers, .stopwatch, .sunMoon: Palette.orange
        case .notes: Palette.yellow
        case .countdown: Palette.purple
        case .colours, .nowPlaying: Palette.pink
        case .appearance: Palette.blue
        case .weather: Palette.cyan
        case .rates: Palette.green
        case .clipboard: Palette.teal
        case .shelf, .screenTime: Palette.purple
        case .sound: Palette.pink
        case .micCamera, .breathe: Palette.teal
        case .counter: Palette.orange
        case .qrCode: Palette.indigo
        case .generator: Palette.green
        case .textTools: Palette.purple
        case .shortcuts: Palette.pink
        case .calculator: Palette.orange
        case .emoji: Palette.yellow
        case .dictionary: Palette.gray
        case .converter: Palette.blue
        case .github: Palette.purple
        case .endpoints: Palette.teal
        case .simulators: Palette.gray
        case .timestamp: Palette.indigo
        case .photoFrame: Palette.orange
        case .mirror: Palette.purple
        default: Palette.gray
        }
    }

    /// Short label for the Labelled style, small capitals on one line before the figure.
    var shortLabel: String {
        switch self {
        case .updates: loc("short.updates")
        case .overview: loc("short.overview")
        case .cpu: loc("short.cpu")
        case .memory: loc("short.memory")
        case .disk: loc("short.disk")
        case .network: loc("short.network")
        case .battery: loc("short.battery")
        case .gpu: loc("short.gpu")
        case .sensors: loc("short.sensors")
        case .fans: loc("short.fans")
        case .uptime: loc("short.uptime")
        case .aiUsage: loc("short.ai")
        case .git: "GIT"
        case .devServers: "DEV"
        case .docker: loc("short.docker")
        case .ping: loc("short.ping")
        case .vpn: "VPN"
        case .wifi: "WIFI"
        case .weather: loc("short.weather")
        case .rates: loc("short.rates")
        case .nowPlaying: loc("short.nowPlaying")
        case .clipboard: loc("short.clipboard")
        case .shelf: loc("short.shelf")
        default: ""
        }
    }

    /// Modules where a click does the job, so they have no panel.
    var isClickAction: Bool {
        self == .stopwatch || self == .appearance
    }

    /// Modules that already have a collector and a panel.
    var isAvailable: Bool {
        isAvailable(on: .current)
    }

    /// Whether the module has anything to show on a Mac with this hardware.
    func isAvailable(on hardware: HardwareAvailability) -> Bool {
        switch self {
        case .overview, .cpu, .memory, .disk, .network, .gpu, .sensors, .uptime, .updates: true
        case .battery: hardware.hasBattery
        case .worldClocks, .timers, .keepAwake, .notes, .countdown, .stopwatch: true
        case .colours, .appearance, .eject, .sunMoon, .date: true
        case .aiUsage, .git, .devServers, .docker, .ping, .vpn: true
        case .wifi: hardware.hasWiFi
        case .calendar, .endsIn, .todos, .deviceBatteries: true
        case .weather, .rates, .clipboard, .nowPlaying, .shelf: true
        case .fans: hardware.hasFans
        default: false
        }
    }
}

public extension ModuleGroup {
    var title: String {
        switch self {
        case .system: loc("System")
        case .developer: loc("Developer")
        case .yourDay: loc("Your Day")
        case .everyday: loc("Everyday")
        case .extra: loc("Extra")
        }
    }
}

/// Rounded colored square with a white glyph.
public struct ModuleIcon: View {
    private let module: ModuleID
    private let size: CGFloat
    @Environment(\.widgetRenderingMode) private var renderingMode

    public init(_ module: ModuleID, size: CGFloat = 28) {
        self.module = module
        self.size = size
    }

    public var body: some View {
        Image(systemName: module.symbol)
            .font(.system(size: size * 0.52, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(background, in: .rect(cornerRadius: size / 4))
    }

    /// A tinted or clear desktop paints everything in one colour, so a solid tile would hide its symbol.
    private var background: AnyShapeStyle {
        renderingMode == .fullColor ? AnyShapeStyle(module.tint.gradient) : AnyShapeStyle(.white.opacity(0.18))
    }
}

public extension EnvironmentValues {
    /// The hardware this Mac has. Tests set it so a snapshot reads the same on any Mac.
    @Entry var hardware: HardwareAvailability = .current
}
