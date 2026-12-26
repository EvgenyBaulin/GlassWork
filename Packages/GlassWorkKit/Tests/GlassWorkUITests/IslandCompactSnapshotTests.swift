import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// The compact island on a 14" MacBook Pro: a 185 × 32 notch in the middle of a 1512 point wide screen.
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct IslandCompactSnapshotTests {
    private static let geometry = IslandGeometry(screen: IslandScreen(
        frame: CGRect(x: 0, y: 0, width: 1512, height: 982), safeAreaTop: 32,
        auxiliaryLeftWidth: 663.5, auxiliaryRightWidth: 663.5, menuBarHeight: 32
    ))

    private enum Scene: String, CaseIterable {
        case meetingBuild, inProgressBuild, inProgress, meetingNoLink, buildBesideStatusItem
        case buildDone, buildFailed, overheating

        @MainActor var input: IslandInput {
            var input = IslandInput()
            switch self {
            case .buildDone:
                input.build = IslandSamples.build(.buildSucceeded)
                return input
            case .buildFailed:
                input.build = IslandSamples.build(.buildFailed)
                return input
            case .overheating:
                input = IslandSamples.systemInput()
                input.volumes = []
                return input
            default: break
            }
            let isRunning = self == .inProgressBuild || self == .inProgress || self == .buildBesideStatusItem
            var meeting = AgendaEvent(
                id: "help", title: "Help Petr Lukyanchenko with the grant application",
                start: islandNow.addingTimeInterval(isRunning ? -900 : 240),
                end: islandNow.addingTimeInterval(isRunning ? 1500 : 2700),
                location: "Zoom"
            )
            if self == .meetingBuild { meeting.callURL = URL(string: "https://zoom.us/j/123") }
            input.calendarEvents = [meeting]
            if self != .inProgress, self != .meetingNoLink {
                input.build = IslandSamples.build(.buildRunning)
            }
            return input
        }
    }

    @Test(arguments: [AppLanguage.russian, .english])
    func compactCalendar(language: AppLanguage) {
        AppLocalization.$override.withValue(language) {
            for scene in Scene.allCases {
                let store = IslandStore()
                // A build is announced as finished only if it was seen running.
                if scene == .buildDone || scene == .buildFailed {
                    var previous = IslandInput()
                    previous.build = IslandSamples.build(.buildRunning)
                    store.update(input: previous, now: islandNow.addingTimeInterval(-120))
                }
                store.update(input: scene.input, now: islandNow)
                // A status item of our own right beside the notch leaves almost no room on that side.
                let statusMinX = scene == .buildBesideStatusItem ? Self.geometry.notch.maxX + 45 : nil
                var island = IslandView(store: store, geometry: Self.geometry, statusItemsMinX: statusMinX)
                island.fixedNow = islandNow
                let view = ZStack(alignment: .top) {
                    IslandBackdrop(dark: true)
                    island
                }
                .frame(width: 720, height: 120)
                .environment(\.locale, Locale(identifier: language == .russian ? "ru_RU" : "en_US"))
                .environment(\.timeZone, TimeZone(secondsFromGMT: 3 * 3600)!)
                .transaction { $0.animation = nil; $0.disablesAnimations = true }
                snapshotPanel(
                    view, name: "\(scene.rawValue)-\(language == .russian ? "ru" : "en")", testName: "compact"
                )
            }
        }
    }
}
