import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import Testing

/// The icon enums, which have no `CaseIterable` of their own. Each list is checked against an exhaustive switch,
/// so a new case stops the build here until it is listed.
@MainActor
enum IconSamples {
    static let dockGlyphs: [DockGlyph] = [
        .qrCode, .key, .textT, .layers, .bolt, .calc, .smile, .book, .swap, .search, .photo, .camera, .person, .lock,
    ]
    static let devGlyphs: [DevGlyph] = [.pullRequest, .phone, .braces, .pulse, .warn, .globe]
    static let panelGlyphs: [PanelGlyph.Kind] = [
        .gitBranch, .gitTerminal, .gitFolder, .copy, .openInBrowser, .shieldFill, .shield, .refresh, .sparkle, .chart,
        .headphones, .mouse, .keyboard, .trackpad, .bolt, .drive, .disc, .eject, .alert, .cloudSun, .cloud, .rain,
        .sun, .pin,
    ]
    static let clipboardGlyphs: [ClipboardGlyph.Kind] = [.text, .link, .file, .pin, .search, .clock, .module]

    static var listedCounts: [Int] {
        [dockGlyphs.count, devGlyphs.count, panelGlyphs.count, clipboardGlyphs.count]
    }

    static func covers(_ glyph: DockGlyph) {
        switch glyph {
        case .qrCode, .key, .textT, .layers, .bolt, .calc, .smile, .book, .swap, .search, .photo, .camera, .person,
             .lock: break
        }
    }

    static func covers(_ glyph: DevGlyph) {
        switch glyph {
        case .pullRequest, .phone, .braces, .pulse, .warn, .globe: break
        }
    }

    static func covers(_ kind: PanelGlyph.Kind) {
        switch kind {
        case .gitBranch, .gitTerminal, .gitFolder, .copy, .openInBrowser, .shieldFill, .shield, .refresh, .sparkle,
             .chart, .headphones, .mouse, .keyboard, .trackpad, .bolt, .drive, .disc, .eject, .alert, .cloudSun,
             .cloud, .rain, .sun, .pin: break
        }
    }

    static func covers(_ kind: ClipboardGlyph.Kind) {
        switch kind {
        case .text, .link, .file, .pin, .search, .clock, .module: break
        }
    }
}

/// Every name that is drawn as an icon resolves to a real picture.
@MainActor
struct IconTests {
    private static func exists(_ symbol: String) -> Bool {
        NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil
    }

    @Test(arguments: ModuleID.allCases)
    func everyModuleHasItsOwnIconAndTitle(module: ModuleID) {
        #expect(module.symbol != "square.dashed", "\(module) has no symbol")
        #expect(Self.exists(module.symbol), "\(module): \(module.symbol)")
        #expect(module.title != module.rawValue, "\(module) has no title")
    }

    @Test(arguments: MainSection.allCases)
    func everyMainSectionHasAnIcon(section: MainSection) {
        #expect(Self.exists(section.symbol), "\(section): \(section.symbol)")
    }

    @Test(arguments: WeatherCondition.allCases)
    func everyWeatherConditionHasAnIcon(condition: WeatherCondition) {
        #expect(Self.exists(condition.symbol(isDay: true)))
        #expect(Self.exists(condition.symbol(isDay: false)))
    }

    /// Modules with a fixed Dock glyph draw it instead of their symbol.
    @Test func dockGlyphModulesAreDockWidgets() {
        for module in ModuleID.allCases where DockGlyph.card(module) != nil || DevGlyph.of(module) != nil {
            #expect(ModuleID.dockWidgets.contains(module), "\(module)")
        }
    }

    /// Symbol names written in the code: a misspelled one draws an empty square and nothing else fails.
    @Test func everySymbolLiteralExists() {
        let pattern = /(?:systemName|systemImage|systemSymbolName): "([a-z0-9.]+)"/
        var names = Set<String>()
        for source in Self.sources {
            names.formUnion(source.matches(of: pattern).map { String($0.1) })
        }
        #expect(names.count > 50)
        #expect(names.filter { !Self.exists($0) } == [])
    }

    /// The same for the names returned by `symbol` properties and functions.
    @Test func everyMappedSymbolExists() {
        var names = Set<String>()
        for source in Self.sources {
            for match in source
                .matches(of: /(?:var symbol[A-Za-z]*: String|func [a-zA-Z]*[sS]ymbol\([^\n]*-> String)/)
            {
                names.formUnion(Self.literals(in: source[match.range.upperBound...]))
            }
        }
        #expect(names.count > 50)
        #expect(names.filter { !Self.exists($0) }.sorted() == [])
    }

    private static let sources: [String] = [
        "Packages/GlassWorkKit/Sources", "App/Sources", "Widgets",
    ].flatMap { root -> [String] in
        let folder = Coverage.repository.appending(path: root)
        let paths = FileManager.default.enumerator(atPath: folder.path)?.compactMap { $0 as? String } ?? []
        // Its `symbol` is a unit sign, not a picture.
        return paths.filter { $0.hasSuffix(".swift") && !$0.hasSuffix("DockConverter.swift") }
            .compactMap { try? String(contentsOf: folder.appending(path: $0), encoding: .utf8) }
    }

    /// The name-like string literals of the braces that open next.
    private static func literals(in text: Substring) -> [String] {
        var depth = 0
        var end = text.startIndex
        for index in text.indices {
            if text[index] == "{" {
                depth += 1
            } else if text[index] == "}" {
                depth -= 1
                if depth == 0 {
                    end = index
                    break
                }
            }
        }
        return text[..<end].matches(of: /"([a-z][a-z0-9]*(?:\.[a-z0-9]+)*)"/).map { String($0.1) }
    }
}
