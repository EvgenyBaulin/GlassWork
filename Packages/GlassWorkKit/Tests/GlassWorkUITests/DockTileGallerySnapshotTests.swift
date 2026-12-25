@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// Tiles that write the time or the date of the moment they are drawn, which a committed picture cannot hold.
private let clockTiles: Set<ModuleID> = [.date, .uptime, .timestamp]

private let pictured = ModuleID.dockWidgets.filter { !clockTiles.contains($0) }

struct DockTileCoverageTests {
    /// Everything that can stand in the Dock is on the sheet; the clock tiles are only laid out.
    @MainActor
    @Test(arguments: ModuleID.dockWidgets)
    func everyDockWidgetDrawsATile(module: ModuleID) {
        #expect(pictured.contains(module) != clockTiles.contains(module))
        let tile = WidgetTile(
            module: module, size: 56, monitor: Coverage.monitor(), animates: false, screenTimeLog: ScreenTimeLog(),
            click: {}, hold: {}
        )
        let size = NSHostingView(rootView: tile).fittingSize
        #expect(size.width >= 56 && size.height >= 56, "\(module): \(size)")
    }
}

/// Every Dock widget's tile on one sheet, as a gallery shows them with nothing read yet.
@MainActor
@Suite(.enabled(if: Coverage.snapshotsAreOn))
struct DockTileGallerySnapshotTests {
    @Test(arguments: [true, false])
    func tiles(dark: Bool) {
        let monitor = Coverage.monitor()
        // The Sound and Mic & Camera tiles read only while the store is held.
        monitor.media.retain()
        let columns = 8
        let rows = stride(from: 0, to: pictured.count, by: columns)
            .map { Array(pictured[$0 ..< min($0 + columns, pictured.count)]) }
        for language in Coverage.languages {
            AppLocalization.$override.withValue(language) {
                let view = VStack(alignment: .leading, spacing: 10) {
                    ForEach(rows, id: \.self) { row in
                        HStack(spacing: 10) {
                            ForEach(row) { module in
                                VStack(spacing: 3) {
                                    WidgetTile(
                                        module: module, size: 56, monitor: monitor, animates: false,
                                        screenTimeLog: ScreenTimeLog(), click: {}, hold: {}
                                    )
                                    Text(verbatim: module.rawValue).font(.system(size: 8))
                                        .foregroundStyle(.secondary)
                                }
                                .frame(width: 76)
                            }
                        }
                    }
                }
                .padding(12)
                .frame(width: CGFloat(columns) * 86 + 14, alignment: .leading)
                .environment(\.locale, Coverage.locale(language))
                .environment(\.hardware, .all)
                .environment(\.showsSampleValues, true)
                snapshotPanel(view, name: "tiles-\(Coverage.suffix(language))", dark: dark)
            }
        }
    }
}
