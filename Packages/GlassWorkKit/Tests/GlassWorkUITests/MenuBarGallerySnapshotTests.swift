import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import Testing

private let allHardware = HardwareAvailability(hasBattery: true, hasWiFi: true, hasFans: true)

/// Modules that have a status item: everything but the Dock's own cards.
private let menuBarModules = ModuleID.allCases.filter { !$0.isDockOnly }

struct MenuBarCoverageTests {
    /// A module is either offered in the menu bar (and then sampled below) or lives only in the Dock.
    @MainActor
    @Test(arguments: ModuleID.allCases)
    func everyModuleIsInTheMenuBarOrInTheDock(module: ModuleID) async {
        #expect(module.isAvailable(on: allHardware) != module.isDockOnly)
        let content = await MenuBarSamples.content(for: module)
        #expect((content != nil) != module.isDockOnly)
    }
}

/// Each module's item as the status bar draws it: the five styles side by side, English above Russian.
@MainActor
@Suite(.enabled(if: Coverage.snapshotsAreOn))
struct MenuBarGallerySnapshotTests {
    private func row(_ module: ModuleID, language: AppLanguage, dark: Bool) async throws -> [NSImageView] {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        return try await AppLocalization.$override.withValue(language) {
            var content = try #require(await MenuBarSamples.content(for: module))
            // An item that would leave the bar still has to be seen here.
            content.isHidden = false
            // The app's items get their label this way; the samples are built by hand.
            content.nameLabel(module)
            return try DisplayStyle.allCases.map { style in
                let renderer = MenuBarItemRenderer(
                    module: module, style: style, numbers: .compact, monitor: Coverage.monitor()
                )
                renderer.appearance = appearance
                let size = CGSize(width: MenuBarItemView.width(content, style: style), height: 24)
                let view = NSImageView(frame: CGRect(origin: .zero, size: size))
                view.image = try #require(renderer.image(content: content, size: size, force: true))
                view.imageScaling = .scaleNone
                view.contentTintColor = .labelColor
                view.appearance = appearance
                return view
            }
        }
    }

    @Test(arguments: menuBarModules, [true, false])
    func item(module: ModuleID, dark: Bool) async throws {
        var rows: [[NSImageView]] = []
        for language in Coverage.languages {
            try await rows.append(row(module, language: language, dark: dark))
        }
        let gap: CGFloat = 12
        let width = rows.map { $0.reduce(gap) { $0 + $1.frame.width + gap } }.max() ?? 0
        let board = NSView(frame: CGRect(x: 0, y: 0, width: width, height: CGFloat(rows.count) * 28 + 4))
        board.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        board.wantsLayer = true
        board.layer?.backgroundColor = (dark ? NSColor.black : NSColor.white).cgColor
        for (line, views) in rows.enumerated() {
            var x = gap
            for view in views {
                view.setFrameOrigin(CGPoint(x: x, y: board.frame.height - CGFloat(line + 1) * 28))
                board.addSubview(view)
                x += view.frame.width + gap
            }
        }
        Coverage.assertImage(board, name: "\(module.rawValue)-\(dark ? "dark" : "light")", testName: "item")
    }
}
