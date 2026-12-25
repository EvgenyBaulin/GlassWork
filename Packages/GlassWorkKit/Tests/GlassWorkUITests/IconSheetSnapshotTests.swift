@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// Every icon of the app on a few sheets, so a broken or changed one shows in a picture.
@MainActor
@Suite(.enabled(if: Coverage.snapshotsAreOn))
struct IconSheetSnapshotTests {
    private func cell(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(spacing: 4) {
            content()
            Text(verbatim: title).font(.system(size: 8)).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(width: 104)
    }

    private func sheet<Item: Hashable>(_ items: [Item], @ViewBuilder _ content: @escaping (Item) -> some View)
        -> some View
    {
        let rows = stride(from: 0, to: items.count, by: 6).map { Array(items[$0 ..< min($0 + 6, items.count)]) }
        return VStack(alignment: .leading, spacing: 10) {
            ForEach(rows, id: \.self) { row in
                HStack(alignment: .top, spacing: 8) {
                    ForEach(row, id: \.self) { content($0) }
                }
            }
        }
        .padding(12)
        .frame(width: 6 * 104 + 5 * 8 + 24, alignment: .leading)
    }

    /// The tile at every size the app draws it, and the plain symbol as the menu bar has it.
    @Test(arguments: [true, false])
    func modules(dark: Bool) {
        let view = sheet(ModuleID.allCases) { module in
            cell(module.rawValue) {
                HStack(spacing: 3) {
                    Image(systemName: module.symbol).font(.system(size: 12, weight: .medium)).frame(width: 16)
                    ModuleIcon(module, size: 18)
                    ModuleIcon(module, size: 24)
                    ModuleIcon(module, size: 32)
                }
            }
        }
        snapshotPanel(view, name: "modules", dark: dark)
    }

    @Test(arguments: [true, false])
    func mainSections(dark: Bool) {
        let view = sheet(MainSection.allCases) { section in
            cell(section.rawValue) {
                HStack(spacing: 6) {
                    MainNavTile(section: section)
                    if !section.glyphAsset.isEmpty {
                        // White artwork, so it needs something darker under it.
                        Image(section.glyphAsset, bundle: .module)
                            .padding(4)
                            .background(.gray, in: .rect(cornerRadius: 4))
                    }
                }
                .frame(height: 32)
            }
        }
        snapshotPanel(view, name: "main-sections", dark: dark)
    }

    /// Every exported picture at twice its size, as it is in the catalog.
    @Test(arguments: [true, false])
    func assets(dark: Bool) {
        let view = sheet(AssetCatalogTests.assets("imageset")) { name in
            cell(name) {
                Image(name, bundle: .module)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.primary)
                    .frame(width: 40, height: 40)
                    // A grey square under each, so white artwork shows on the light sheet too.
                    .padding(3)
                    .background(.gray.opacity(0.35), in: .rect(cornerRadius: 4))
            }
        }
        snapshotPanel(view, name: "assets", dark: dark)
    }

    /// The glyphs placed by numbers from the design, drawn by the views that place them.
    @Test(arguments: [true, false])
    func glyphs(dark: Bool) {
        let view = VStack(alignment: .leading, spacing: 0) {
            sheet(Array(IconSamples.dockGlyphs.indices)) { index in
                let glyph = IconSamples.dockGlyphs[index]
                cell(glyph.asset) { DockGlyphView(glyph: glyph, box: 28).border(.gray.opacity(0.4)) }
            }
            sheet(Array(IconSamples.devGlyphs.indices)) { index in
                let glyph = IconSamples.devGlyphs[index]
                cell(glyph.asset) { DevGlyphView(glyph: glyph, box: 28).border(.gray.opacity(0.4)) }
            }
            sheet(Array(IconSamples.panelGlyphs.indices)) { index in
                let kind = IconSamples.panelGlyphs[index]
                cell(kind.spec.name) { PanelGlyph(kind: kind, box: 28).border(.gray.opacity(0.4)) }
            }
            sheet(Array(IconSamples.clipboardGlyphs.indices)) { index in
                let kind = IconSamples.clipboardGlyphs[index]
                cell(kind.spec.name) { ClipboardGlyph(kind: kind, box: 28).border(.gray.opacity(0.4)) }
            }
        }
        snapshotPanel(view, name: "glyphs", dark: dark)
    }

    @Test(arguments: [true, false])
    func weatherConditions(dark: Bool) {
        let view = sheet(WeatherCondition.allCases) { condition in
            cell(condition.rawValue) {
                HStack(spacing: 8) {
                    Image(systemName: condition.symbol(isDay: true))
                    Image(systemName: condition.symbol(isDay: false))
                }
                .font(.system(size: 18))
                .frame(height: 24)
            }
        }
        snapshotPanel(view, name: "weather", dark: dark)
    }
}
