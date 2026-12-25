import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import Testing

/// Every picture in the catalogs is used, and every picture the code asks for is in them.
@MainActor
struct AssetCatalogTests {
    /// Exported from the design and drawn nowhere yet. Using one of them, or removing it, fails the test below,
    /// so this list cannot go stale.
    private static let knownOrphans: Set<String> = [
        "MainSearch", "MenuBarToggleOff", "MenuBarToggleOffLight", "MenuBarToggleOn", "SettingsChevronUpDown",
        "StatusFailLarge",
    ]

    /// Names that are put together at run time.
    private static var computedNames: Set<String> {
        var names = Set<String>()
        // Lock Screen accessories: "Accessory<kind><size>"; only the mouse is drawn at 22.
        for kind in [DeviceBattery.Kind.headphones, .mouse, .keyboard, .trackpad] {
            guard let glyph = kind.glyphName else { continue }
            for size in kind == .mouse ? [14, 18, 22] : [14, 18] {
                names.insert("Accessory\(glyph)\(size)")
            }
        }
        for color in ["Blue", "Green", "Purple", "Orange", "Red", "Cyan", "Yellow", "Pink", "Teal"] {
            names.insert("AccentText/\(color)")
        }
        return names
    }

    nonisolated static let catalog = Coverage.repository
        .appending(path: "Packages/GlassWorkKit/Sources/GlassWorkUI/Resources/Assets.xcassets")

    /// Catalog entries of one kind, with the folder path of a namespaced one (`AccentText/Blue`).
    nonisolated static func assets(_ type: String, in folder: URL = catalog) -> [String] {
        let paths = FileManager.default.enumerator(atPath: folder.path)?.compactMap { $0 as? String } ?? []
        return paths.filter { $0.hasSuffix(".\(type)") }.map { String($0.dropLast(type.count + 1)) }.sorted()
    }

    private static let sources: [String] = [
        "Packages/GlassWorkKit/Sources", "App/Sources", "Widgets",
    ].flatMap { root -> [String] in
        let folder = Coverage.repository.appending(path: root)
        let paths = FileManager.default.enumerator(atPath: folder.path)?.compactMap { $0 as? String } ?? []
        return paths.filter { $0.hasSuffix(".swift") }
            .compactMap { try? String(contentsOf: folder.appending(path: $0), encoding: .utf8) }
    }

    @Test func theCatalogIsFound() {
        #expect(Self.assets("imageset").count > 100)
        #expect(Self.sources.count > 100)
    }

    /// The CI toolchain compiles the catalog differently (namespaced colours and some glyphs are not found in a
    /// plain package build), like the snapshots; the local run with Xcode's toolchain checks loading.
    nonisolated static let checksBuiltBundle = ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil

    @Test(arguments: assets("imageset"))
    func imageLoadsAndIsUsed(name: String) {
        if Self.checksBuiltBundle {
            let image = AppLocalization.bundle(for: nil).image(forResource: name)
            #expect(image != nil, "\(name) is not in the built bundle")
            #expect((image?.size.width ?? 0) > 0 && (image?.size.height ?? 0) > 0)
        }
        let isUsed = Self.computedNames.contains(name) || Self.sources.contains { $0.contains("\"\(name)\"") }
        #expect(isUsed != Self.knownOrphans.contains(name), "\(name): unused, or no longer an orphan")
    }

    @Test(arguments: assets("colorset"))
    func colourLoadsAndIsUsed(name: String) {
        if Self.checksBuiltBundle {
            #expect(NSColor(named: name, bundle: AppLocalization.bundle(for: nil)) != nil, "\(name) is not built")
        }
        #expect(Self.computedNames.contains(name), "\(name) is not used")
    }

    @Test func computedNamesAreAllInTheCatalog() {
        let existing = Set(Self.assets("imageset") + Self.assets("colorset"))
        #expect(Self.computedNames.subtracting(existing) == [])
    }

    /// The names the enums map to, which a string search alone would not prove complete.
    @Test func mappedNamesExist() {
        let existing = Set(Self.assets("imageset"))
        let mapped = MainSection.allCases.map(\.glyphAsset).filter { !$0.isEmpty }
            + IconSamples.dockGlyphs.map(\.asset) + IconSamples.devGlyphs.map(\.asset)
            + IconSamples.panelGlyphs.map(\.spec.name) + IconSamples.clipboardGlyphs.map(\.spec.name)
        #expect(Set(mapped).subtracting(existing) == [])
    }

    /// Image literals in the code: a misspelled name draws nothing and no other test notices.
    @Test func everyImageLiteralExists() {
        let existing = Set(Self.assets("imageset"))
        let pattern = /(?:Image\(|EverydayGlyph\(name: |SetupAsset\(|asset\()"([A-Z][A-Za-z0-9]+)"/
        var missing = Set<String>()
        for source in Self.sources {
            for match in source.matches(of: pattern) where !existing.contains(String(match.1)) {
                missing.insert(String(match.1))
            }
        }
        #expect(missing == [])
    }

    @Test func appIconHasEverySize() throws {
        let folder = Coverage.repository.appending(path: "App/Resources/Assets.xcassets/AppIcon.appiconset")
        let data = try Data(contentsOf: folder.appending(path: "Contents.json"))
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let images = try #require(root["images"] as? [[String: String]])
        #expect(images.count == 10)
        for image in images {
            let file = try #require(image["filename"])
            let side = try #require(image["size"]?.split(separator: "x").first.flatMap { Int($0) })
            let scale = try #require(image["scale"].flatMap { Int($0.dropLast()) })
            let bitmap = try #require(NSBitmapImageRep(data: Data(contentsOf: folder.appending(path: file))))
            #expect(bitmap.pixelsWide == side * scale && bitmap.pixelsHigh == side * scale, "\(file)")
        }
    }
}
