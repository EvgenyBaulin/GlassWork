import Foundation

/// What an open panel needs from the monitor. A panel known to need only a few readings asks for those; any
/// other panel keeps asking for everything, so a panel never opens without data.
public struct PanelDemand: Equatable, Sendable {
    /// Nothing is open.
    public static let none = PanelDemand(isOpen: false, isFull: false, readings: MonitorDemand())
    /// A panel is open that may show anything.
    public static let full = PanelDemand(isOpen: true, isFull: true, readings: MonitorDemand())

    public let isOpen: Bool
    /// The panel may show anything, so every reading runs.
    public let isFull: Bool
    /// What a panel with known needs reads. Empty when `isFull`.
    public let readings: MonitorDemand

    /// The needs of one module's panel.
    public static func module(_ module: ModuleID) -> PanelDemand {
        var demand = MonitorDemand()
        switch module {
        case .cpu, .memory, .battery:
            // Their lists of apps come from the process list.
            demand.liveApps = true
            demand.processes = true
            demand.cpu = module == .cpu
            demand.memory = module == .memory
        case .disk:
            demand.disk = true
        case .gpu:
            demand.gpu = true
        case .sensors, .fans:
            demand.sensors = true
            demand.sensorDetail = .live
        case .counter, .breathe, .qrCode, .generator, .textTools, .shortcuts, .calculator, .emoji, .dictionary,
             .timestamp, .mirror, .colours, .keepAwake:
            // Panels that show nothing from the monitor.
            break
        default:
            return .full
        }
        return PanelDemand(isOpen: true, isFull: false, readings: demand)
    }

    /// The Hub shows a tile for each module that is on: the union of what they need.
    public static func hub(modules: some Sequence<ModuleID>) -> PanelDemand {
        modules.reduce(PanelDemand.none) { $0.union(.module($1)) }
            .union(PanelDemand(isOpen: true, isFull: false, readings: MonitorDemand()))
    }

    /// Both panels open at once.
    public func union(_ other: PanelDemand) -> PanelDemand {
        guard isOpen else { return other }
        guard other.isOpen else { return self }
        if isFull || other.isFull { return .full }
        return PanelDemand(isOpen: true, isFull: false, readings: readings.adding(other.readings))
    }

    private init(isOpen: Bool, isFull: Bool, readings: MonitorDemand) {
        self.isOpen = isOpen
        self.isFull = isFull
        self.readings = readings
    }
}
