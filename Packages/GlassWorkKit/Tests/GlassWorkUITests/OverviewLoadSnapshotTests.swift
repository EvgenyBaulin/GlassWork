import Foundation
import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct OverviewLoadSnapshotTests {
    @Test(arguments: [true, false])
    func longList(dark: Bool) {
        let apps = (1 ... 18).map { index in
            AppUsage(
                id: "sample-\(index)",
                pid: -1,
                name: "Application \(index)",
                cpu: Double(19 - index) * 2.5,
                memory: 0
            )
        }
        let card = OverviewLoadCard(apps: apps, coveredSeconds: 7800, period: .constant(.twelveHours))
            .padding(16).frame(width: 620)
        snapshotPanel(card, name: "long-list", dark: dark)
    }

    @Test(arguments: [true, false])
    func emptyNarrowCard(dark: Bool) {
        let card = OverviewLoadCard(apps: [], period: .constant(.minute))
            .padding(16).frame(width: 480)
        snapshotPanel(card, name: "empty-narrow", dark: dark)
    }
}
