import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import Testing

@MainActor
struct MenuBarPreviewTests {
    @Test func aLiveHistoryAndItsDomainSurviveThePreview() {
        var content = ItemContent(figure: "18°", domain: -10 ... 30, template: "-88°")
        content.values = [12, 14, 17, 18]
        let preview = content.forPreview(module: .weather, monitor: SystemMonitor())
        #expect(preview.values == content.values)
        #expect(preview.domain == content.domain)
        #expect(preview.figure == content.figure)
    }

    @Test(arguments: [Metric.cpu, .memory, .download, .diskRead, .temperature, .fan])
    func aMissingHistoryGetsAStableSeriesInTheMetricsDomain(metric: Metric) throws {
        let content = ItemContent(figure: "42", metric: metric, domain: 20 ... 110, template: "100")
        let monitor = SystemMonitor()
        let preview = content.forPreview(module: .cpu, monitor: monitor)
        let values = try #require(preview.values)
        #expect(values.count > 1)
        #expect(values.allSatisfy { (20 ... 110).contains($0) })
        #expect(Set(values).count > 1)
        #expect(values == content.forPreview(module: .cpu, monitor: monitor).values)
        #expect(content.values == nil)
    }

    @Test func aBatteryKeepsItsChargeAndPowerStateInsteadOfGettingASparkline() {
        var content = ItemContent.battery(
            BatterySample(charge: 1, isCharging: true, isOnAC: true), style: .compact,
            options: [ItemOption.hidesWhenFull: "true"]
        )
        content.isHidden = true
        let preview = content.forPreview(module: .battery, monitor: SystemMonitor())
        #expect(preview.glyph == .battery(level: 1, state: .charging))
        #expect(preview.values == nil)
        #expect(!preview.isHidden)
        #expect(content.isHidden)
    }

    /// A store with nothing read yet: every preview shows an example, the live item keeps its dash.
    @Test(arguments: [
        ModuleID.cpu, .overview, .network, .calendar, .worldClocks, .todos, .git, .ping, .wifi, .rates, .sunMoon,
    ])
    func aPreviewNeverShowsADash(module: ModuleID) {
        let monitor = Coverage.monitor()
        let content = ItemContent.content(module, monitor: monitor, style: .compact)
        let preview = content.forPreview(module: module, monitor: monitor)
        #expect(!preview.figure.contains("—"))
        #expect(preview.markedFigure?.contains("—") != true)
        #expect(preview.accent?.text != "—")
    }

    @Test func aLabelledItemMakesRoomForItsWholeLabel() {
        var content = ItemContent(figure: "42%", template: "100%")
        let bare = MenuBarItemView.width(content, style: .labelled)
        content.label = "MEM"
        let labelled = MenuBarItemView.width(content, style: .labelled)
        #expect(labelled == bare + MenuBarItemRenderer.labelWidth("MEM") + 4)
        #expect(MenuBarItemRenderer.labelWidth("MEM") > 8)
    }

    @Test(arguments: [ModuleID.keepAwake, .clipboard])
    func aStateItemDoesNotAcquireAFictionalHistory(module: ModuleID) {
        let content = ItemContent(figure: "24", template: "999")
        #expect(content.forPreview(module: module, monitor: SystemMonitor()).values == nil)
    }

    @Test func aStateGraphDoesNotReserveAnEmptySparklineSlot() {
        var content = ItemContent(figure: "24", template: "999")
        for glyph in [nil, ItemGlyph.symbol] {
            content.glyph = glyph
            #expect(MenuBarItemView.width(content, style: .graph) == MenuBarItemView.width(content, style: .symbol))
            let combined = MenuBarItemView.width(content, style: .graphAndFigure)
            #expect(combined == MenuBarItemView.width(content, style: .figure))
        }
    }

    @Test func measurementIncludesBothLinesPrefixesAndAccents() {
        var content = ItemContent(figure: "42", secondLine: "999.9 MB/s", template: "9")
        content.prefix = "USD"
        content.accent = ItemAccent(text: "↑ 12.5%", color: nil)
        let font = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium)
        let first = MenuBarArrowText.attributed(content.text(for: .figure), attributes: [.font: font]).size().width
        let second = MenuBarArrowText.attributed(content.secondLine ?? "", attributes: [.font: font]).size().width
        let accent = ("↑ 12.5%" as NSString).size(withAttributes: [.font: font]).width
        let width = MenuBarItemView.width(content, style: .figure)
        #expect(width >= 28 + second)
        #expect(width >= 28 + first + 4 + accent)
    }
}
