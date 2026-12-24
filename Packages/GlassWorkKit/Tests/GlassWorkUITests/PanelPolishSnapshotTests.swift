import AppKit
import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct PanelPolishSnapshotTests {
    @Test(arguments: [true, false], [true, false])
    func framedPin(dark: Bool, detached: Bool) {
        let panel = PanelFrame(module: .worldClocks, subtitle: "2") {
            Text("London · Tokyo")
        }
        .environment(\.panelDetached, detached)
        .frame(width: 340)
        snapshotPanel(panel, name: detached ? "floating-pin" : "attached-pin", dark: dark)
    }

    @Test(arguments: [true, false], [true, false])
    func clockSettingsHaveAnOpaqueTopEdge(dark: Bool, expanded: Bool) throws {
        let view = WorldClockSettingsContent(
            cities: [
                WorldCity(name: "London", timeZone: "Europe/London"),
                WorldCity(name: "Tokyo", timeZone: "Asia/Tokyo"),
            ],
            values: .constant(["clockFormat": "twelveHour"]), showsAdvanced: expanded
        )
        .padding(24)
        .frame(width: 720)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(MainChrome.windowFill)
        let host = panelSnapshotHost(view, dark: dark)
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        for y in [0, bitmap.pixelsHigh - 1] {
            for x in [0, bitmap.pixelsWide / 2, bitmap.pixelsWide - 1] {
                let color = try #require(bitmap.colorAt(x: x, y: y))
                #expect(color.alphaComponent > 0.99)
            }
        }
        snapshotPanel(view, name: expanded ? "clocks-expanded" : "clocks-collapsed", dark: dark)
    }
}
