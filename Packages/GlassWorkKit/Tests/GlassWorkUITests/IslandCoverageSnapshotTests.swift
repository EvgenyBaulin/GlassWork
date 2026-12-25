@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// `agents` is a settings choice that no feed raises yet, so there is nothing to draw for it.
private let kindsWithoutAnEvent: Set<IslandEventKind> = [.agents]

@MainActor
struct IslandCoverageTests {
    /// Every kind of event has a sample, so it is photographed compact and expanded by `IslandSnapshotTests`.
    @Test func everyEventKindHasASample() {
        // A drop on the shelf is not fed by a reading; `shelfDropAdded` photographs it on its own.
        let drop = IslandStore()
        drop.update(input: IslandInput(), now: islandNow)
        drop.showShelfDrop(count: 2, now: islandNow)
        let stores = IslandSample.allCases.map { IslandSamples.store($0) } + [drop]
        let shown = Set(stores.flatMap { $0.queue.events.map(\.kind) })
        #expect(Set(IslandEventKind.allCases).subtracting(shown) == kindsWithoutAnEvent)
    }

    @Test(arguments: IslandSample.allCases.map(\.rawValue))
    func everySampleHasCompactAndExpandedSnapshots(sample: String) {
        for state in ["compact", "expanded"] {
            #expect(Coverage.hasSnapshots("IslandSnapshotTests/island.\(state)-\(sample)"))
        }
    }
}

/// The island in Russian, compact and expanded, for every feed.
@MainActor
@Suite(.serialized, .enabled(if: Coverage.snapshotsAreOn))
struct IslandRussianSnapshotTests {
    private func render(_ store: IslandStore, name: String, dark: Bool, height: CGFloat) {
        var island = IslandView(store: store, geometry: IslandSamples.geometry)
        island.fixedNow = islandNow
        let view = ZStack(alignment: .top) {
            IslandBackdrop(dark: dark)
            island
        }
        .frame(width: 620, height: height)
        .environment(\.locale, Coverage.locale(.russian))
        .environment(\.timeZone, TimeZone(secondsFromGMT: 3 * 3600) ?? .gmt)
        .transaction { $0.animation = nil; $0.disablesAnimations = true }
        snapshotPanel(view, name: name, dark: dark, testName: "island")
    }

    /// Dark only: the island is black in both appearances, and the English pictures cover the light backdrop.
    @Test func compactAndExpanded() {
        AppLocalization.$override.withValue(.russian) {
            for sample in IslandSample.allCases {
                render(IslandSamples.store(sample), name: "compact-\(sample.rawValue)", dark: true, height: 120)
                render(
                    IslandSamples.store(sample, expanded: true),
                    name: "expanded-\(sample.rawValue)", dark: true, height: 370
                )
            }
        }
    }
}
