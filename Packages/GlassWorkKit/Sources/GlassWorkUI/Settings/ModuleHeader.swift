import GlassWorkCore
import SwiftUI

public extension ModuleID {
    /// What the module does, in one line. Empty for the Dock-only cards, which have no settings page.
    var about: String {
        switch self {
        case .overview: loc("How busy your Mac is: processor and memory side by side")
        case .cpu: loc("How busy the processor is and which apps load it")
        case .memory: loc("How much memory is in use")
        case .disk: loc("How much space is left on your disks")
        case .network: loc("Internet speed right now")
        case .battery: loc("Battery charge and wear")
        case .gpu: loc("How busy the graphics processor is")
        case .sensors: loc("Temperatures inside the Mac")
        case .fans: loc("How fast the fans spin")
        case .updates: loc("Program updates on this Mac")
        case .aiUsage: loc("How much of your AI tool limits is used")
        case .git: loc("Unsaved changes in your code repositories")
        case .devServers: loc("Local servers you are running for development")
        case .docker: loc("Docker containers and whether they run")
        case .ping: loc("Checks whether the internet answers quickly")
        case .vpn: loc("Whether a VPN is connected")
        case .wifi: loc("Wi-Fi signal and network name")
        case .uptime: loc("How long the Mac has been on")
        case .calendar: loc("Your next meeting from Calendar")
        case .worldClocks: loc("Time in other cities")
        case .timers: loc("Countdown timers for any task")
        case .keepAwake: loc("Stops the Mac from falling asleep")
        case .nowPlaying: loc("The song or podcast playing now")
        case .endsIn: loc("How long until the current meeting ends")
        case .notes: loc("A quick note that is always at hand")
        case .todos: loc("What is on your list in Reminders")
        case .countdown: loc("Days left until an important date")
        case .stopwatch: loc("Measures how long something takes")
        case .shelf: loc("A temporary place for files: drop them here, take them later")
        case .colours: loc("Picks any color on the screen and keeps the history")
        case .appearance: loc("Switches macOS between light and dark")
        case .deviceBatteries: loc("Charge of your mouse, keyboard and headphones")
        case .eject: loc("Safely removes drives and disk images")
        case .sunMoon: loc("Sunrise, sunset and the Moon")
        case .date: loc("Today's date in the menu bar")
        case .clipboard: loc("Keeps what you copied, so you can paste it again")
        case .weather: loc("Weather in your city")
        case .rates: loc("Currency and crypto exchange rates")
        case .sound, .micCamera, .counter, .breathe, .screenTime, .qrCode, .generator, .textTools, .shortcuts,
             .calculator, .emoji, .dictionary, .converter, .github, .endpoints, .simulators, .timestamp,
             .photoFrame, .mirror:
            ""
        }
    }
}

/// The top of a module's settings page: its icon, name and what it does.
public struct ModuleHeader<Accessory: View>: View {
    private let module: ModuleID
    private let accessory: Accessory

    public init(_ module: ModuleID, @ViewBuilder accessory: () -> Accessory) {
        self.module = module
        self.accessory = accessory()
    }

    public var body: some View {
        HStack(spacing: 10) {
            ModuleIcon(module, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(module.title).font(.title3.weight(.semibold))
                if !module.about.isEmpty {
                    Text(verbatim: module.about)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
            accessory
        }
    }
}
