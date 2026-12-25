import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import Testing

/// The states the matrix does not reach: errors, missing permissions and tools, and lists that are empty because
/// there is really nothing. Every size, light in English and dark in Russian. Pixel snapshots run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct WidgetStateSnapshotTests {
    struct State: Sendable, CustomStringConvertible {
        let kind: WidgetKind
        let description: String
        let data: @MainActor @Sendable () -> WidgetSnapshot
    }

    private nonisolated static func state(
        _ kind: WidgetKind,
        _ name: String,
        _ data: @escaping @MainActor @Sendable () -> WidgetSnapshot
    ) -> State {
        State(kind: kind, description: "\(kind)-\(name)", data: data)
    }

    private nonisolated static func snapshot(_ change: (inout WidgetSnapshot) -> Void) -> WidgetSnapshot {
        var snapshot = WidgetSnapshot(date: sampleNow)
        change(&snapshot)
        return snapshot
    }

    nonisolated static let states: [State] = [
        state(.containers, "not-installed") { snapshot { $0.docker = .notInstalled } },
        state(.containers, "no-access") { snapshot { $0.docker = .permissionDenied } },
        state(.containers, "failed") { snapshot { $0.docker = .failed("boom") } },
        state(.devServers, "failed") { snapshot { $0.devServers = .failed } },
        state(.devServers, "none") { snapshot { $0.devServers = .servers([]) } },
        state(.wifiSignal, "not-connected") { snapshot { $0.wifi = .notConnected } },
        state(.wifiSignal, "no-hardware") { snapshot { $0.wifi = .noHardware } },
        state(.fans, "control-off") { DataSamples.fans { $0.fans?.control = .off } },
        state(.todo, "all-done") {
            snapshot { $0.todoSummary = WidgetTodoSummary(open: 0, done: 5) }
        },
        state(.endsIn, "free-until") {
            snapshot {
                $0.events = [AgendaEvent(
                    id: "later", title: "Yoga", start: sampleNow.addingTimeInterval(5400),
                    end: sampleNow.addingTimeInterval(9000)
                )]
            }
        },
        // The next two have no access to Calendar, as the app reports it.
        state(.endsIn, "no-calendar-access") { snapshot { $0.eventsAccess = .denied } },
        state(.todayAtAGlance, "no-calendar-access") { snapshot { $0.eventsAccess = .denied } },
        state(.timer, "paused") {
            snapshot {
                var timer = CountdownTimer(title: "Tea", duration: 300, start: sampleNow)
                timer.pausedRemaining = 125
                timer.endDate = nil
                $0.everyday.timers = [timer]
            }
        },
        state(.stopwatch, "zero") { snapshot { $0.everyday.stopwatch = Stopwatch() } },
        state(.pomodoro, "not-started") { snapshot { $0.everyday.pomodoro = PomodoroSession() } },
        state(.github, "nothing-open") {
            snapshot { $0.github = WidgetGitHub(updatedAt: sampleNow) }
        },
        state(.githubReviews, "nothing-to-review") { snapshot { $0.githubAccess = .ready } },
        state(.commands, "never-run") {
            snapshot { $0.commands = [UserCommand(name: "Build", command: "make build")] }
        },
        state(.endpoints, "not-checked") {
            snapshot { data in
                data.endpoints = [URL(string: "https://example.test")].compactMap(\.self).map { Endpoint(url: $0) }
            }
        },
    ]

    @Test(arguments: states)
    func everySize(state: State) {
        for size in WidgetSize.allCases {
            for (language, dark) in [(AppLanguage.english, false), (.russian, true)] {
                WidgetMatrix.snapshot(
                    state.kind, size, state.data(),
                    language: language,
                    dark: dark,
                    named: "\(state)-\(size.rawValue)-\(language == .russian ? "ru-dark" : "en-light")",
                    testName: "state"
                )
            }
        }
    }
}
