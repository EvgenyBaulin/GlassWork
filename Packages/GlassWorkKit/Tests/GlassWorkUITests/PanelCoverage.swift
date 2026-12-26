@testable import GlassWorkCore
@testable import GlassWorkUI

/// Where each module's panel or Dock card is photographed. The switch has no `default`, so a new module stops the
/// build until it is given a place.
enum PanelCoverage: Equatable {
    /// A click does the job; there is no panel.
    case clickAction
    /// Photographed with nothing read yet by `PanelGallerySnapshotTests`.
    case gallery
    /// Photographed by another suite, which fixes the time or the data the panel needs.
    case elsewhere([String])

    private static func info(_ name: String) -> PanelCoverage {
        .elsewhere(["InfoModuleSamples/assertPanel-_-width-height-dark-name.\(name)"])
    }

    // One exhaustive table: splitting it would need a `default`, which is what it exists to avoid.
    // swiftlint:disable:next function_body_length
    static func of(_ module: ModuleID) -> PanelCoverage {
        switch module {
        case .stopwatch, .appearance:
            .clickAction
        case .keepAwake:
            .elsewhere(["KeepAwakePanelSnapshotTests/panel.keepawake-panel-off-en"])
        case .overview, .cpu, .memory, .disk, .network, .battery, .gpu, .sensors, .fans, .aiUsage, .git, .devServers,
             .docker, .ping, .vpn, .wifi, .timers, .nowPlaying, .notes, .todos, .colours, .deviceBatteries,
             .clipboard, .weather, .rates, .shelf:
            .gallery
        case .updates:
            .elsewhere([
                "UpdatesSnapshotTests/panel-dark-russian.panel-en", "UpdatesSnapshotTests/panel-dark-russian.panel-ru",
                "UpdatesSnapshotTests/empty-dark-russian.empty-en", "UpdatesSnapshotTests/empty-dark-russian.empty-ru",
            ])
        case .calendar:
            .elsewhere([
                "YourDayPanelSnapshotTests/calendar-dark.calendar-panel",
                "YourDayPanelSnapshotTests/calendarWithNothingLeftToday-dark.calendar-panel-empty",
            ])
        case .endsIn:
            .elsewhere([
                "YourDayPanelSnapshotTests/endsIn-dark.ends-in-panel",
                "YourDayPanelSnapshotTests/endsInWhenFree-dark.ends-in-panel-free",
            ])
        case .worldClocks:
            .elsewhere(["YourDayPanelSnapshotTests/worldClocks-dark.world-clocks-panel"])
        case .countdown:
            .elsewhere(["YourDayPanelSnapshotTests/countdown-dark.countdown-panel"])
        case .date:
            .elsewhere([
                "AgendaEverydayPanelSnapshotTests/dateShowsWeekNumbersAndEventDots-dark.date-weeks-events",
            ])
        case .sunMoon:
            .elsewhere(["YourDayPanelSnapshotTests/sunAndMoonInTheMorning-dark.sun-moon-panel"])
        case .uptime:
            .elsewhere([
                "InfoModuleSamples/assertPanel-_-width-height-dark-name.uptime-history",
                "InfoModuleSamples/assertPanel-_-width-height-dark-name.uptime-no-sleeps",
            ])
        case .eject:
            .elsewhere(["DeviceBatteriesEjectSnapshotTests/eject-dark.eject"])
        case .sound: info("dock-sound-card")
        case .micCamera: info("dock-mic-card-idle")
        case .counter: info("dock-counter-card")
        case .breathe: info("dock-breathe-card")
        case .screenTime: info("dock-screentime-card")
        case .qrCode: info("dock-qr-card")
        case .generator: info("dock-generator-card")
        case .textTools: info("dock-texttools-card")
        case .shortcuts: info("dock-shortcuts-card")
        case .calculator: info("dock-calculator-card")
        case .emoji: info("dock-emoji-card")
        case .dictionary: info("dock-dictionary-card")
        case .converter: info("dock-converter-card")
        case .github: info("dock-github-card")
        case .endpoints: info("dock-endpoints-card")
        case .simulators: info("dock-simulators-card")
        case .timestamp: info("dock-timestamp-card")
        case .photoFrame: info("dock-photo-frame-card")
        case .mirror: info("dock-mirror-card")
        }
    }
}
