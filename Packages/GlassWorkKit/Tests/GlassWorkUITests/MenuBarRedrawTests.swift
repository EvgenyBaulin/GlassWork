import AppKit
import GlassWorkCore
@testable import GlassWorkUI
import Testing

@MainActor
struct MenuBarRedrawTests {
    private let percent = 0.0 ... 1.0

    @Test(arguments: [DisplayStyle.symbol, .graph])
    func hiddenFigureChangesDoNotRedraw(style: DisplayStyle) {
        let renderer = MenuBarItemRenderer(module: .cpu, style: style, numbers: .compact, monitor: SystemMonitor())
        let size = CGSize(width: 60, height: 24)
        var content = ItemContent(figure: "10%", template: "100%")
        content.values = [0.2, 0.3, 0.4]
        #expect(renderer.image(content: content, size: size) != nil)
        content.figure = "11%"
        content.secondLine = "hidden"
        #expect(renderer.image(content: content, size: size) == nil)
        content.symbol = "network"
        #expect(renderer.image(content: content, size: size) != nil)
        renderer.appearance = NSAppearance(named: .darkAqua)
        #expect(renderer.image(content: content, size: size) != nil)
        #expect(renderer.image(content: content, size: size) == nil)
        renderer.appearance = NSAppearance(named: .aqua)
        #expect(renderer.image(content: content, size: size) != nil)
    }

    @Test func visibleFiguresAndItemHeightInvalidateTheImage() {
        let renderer = MenuBarItemRenderer(module: .cpu, style: .figure, numbers: .compact, monitor: SystemMonitor())
        let size = CGSize(width: 60, height: 24)
        var content = ItemContent(figure: "10%", template: "100%")
        #expect(renderer.image(content: content, size: size) != nil)
        #expect(renderer.image(content: content, size: size) == nil)
        content.figure = "11%"
        #expect(renderer.image(content: content, size: size) != nil)
        #expect(renderer.image(content: content, size: CGSize(width: 60, height: 25)) != nil)
    }

    @Test
    func aChangeSmallerThanAPixelDrawsTheSameGraph() {
        let before = MenuBarItemRenderer.graphLevels([0.581, 0.582, 0.581], domain: percent)
        let after = MenuBarItemRenderer.graphLevels([0.582, 0.581, 0.583], domain: percent)
        #expect(before == after)
    }

    @Test
    func aVisibleChangeDrawsANewGraph() {
        let before = MenuBarItemRenderer.graphLevels([0.2, 0.2, 0.2], domain: percent)
        let after = MenuBarItemRenderer.graphLevels([0.2, 0.2, 0.3], domain: percent)
        #expect(before != after)
    }

    @Test
    func aLineMovingAlongTheGraphIsANewGraph() {
        let before = MenuBarItemRenderer.graphLevels([0.1, 0.5, 0.9], domain: percent)
        let after = MenuBarItemRenderer.graphLevels([0.5, 0.9, 0.1], domain: percent)
        #expect(before != after)
    }

    @Test
    func valuesOutsideTheDomainStopAtTheEdges() {
        #expect(MenuBarItemRenderer.graphLevels([-1, 2], domain: percent) == [0, 32])
    }

    @Test
    func withoutADomainTheHighestValueFillsTheGraph() {
        #expect(MenuBarItemRenderer.graphLevels([5, 10], domain: nil) == [16, 32])
    }
}
