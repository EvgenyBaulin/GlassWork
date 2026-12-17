import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// The widgets laid out on a design canvas (clocks, the passed countdown, desktop batteries, the placeholder) use
/// the room they are offered: nothing is cut off, and at a size other than the design's the content still reaches
/// the same distance from the right and bottom edges as at the design size, instead of sitting in a shrunken or
/// unmoved canvas with a dead band beside it.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct WidgetFrameFitTests {
    struct Case: CustomStringConvertible, Sendable {
        let name: String
        let size: WidgetSize

        var description: String {
            "\(name)-\(size.rawValue)"
        }
    }

    /// How much farther from the right or bottom edge than at the design size the ink may end, in points.
    /// A row that no longer fits is dropped as a whole, so what remains may end earlier by less than that.
    static let tolerance = 6.0

    nonisolated static let cases: [Case] = {
        let sizes: [(String, [WidgetSize])] = [
            ("modularClock", [.medium, .large, .extraLarge]),
            ("digitalClock", [.medium, .large, .extraLarge]),
            ("countdownPassed", WidgetSize.allCases),
            ("accessoryBatteries", WidgetSize.allCases),
            ("placeholder", WidgetSize.allCases),
        ]
        return sizes.flatMap { name, list in list.map { Case(name: name, size: $0) } }
    }()

    static func snapshot(for item: Case) -> WidgetSnapshot {
        var snapshot = WidgetFitSamples.snapshot(for: .digitalClock)
        switch item.name {
        case "countdownPassed":
            let past = sampleNow.addingTimeInterval(-86400 * 9)
            snapshot.everyday.dates = [ImportantDate(title: "Launch day", date: past)]
        case "accessoryBatteries":
            snapshot.battery = nil
            snapshot.devices = [
                DeviceBattery(name: "Keyboard", kind: .keyboard, charge: 0.15),
                DeviceBattery(name: "Mouse", kind: .mouse, charge: 0.8, isCharging: true),
                DeviceBattery(name: "AirPods Pro", kind: .headphones, charge: 0.9),
                DeviceBattery(name: "Trackpad", kind: .trackpad, charge: 0.55),
                DeviceBattery(name: "Game controller", kind: .other, charge: 0.3),
            ]
        default: break
        }
        return snapshot
    }

    @ViewBuilder
    static func view(for item: Case) -> some View {
        switch item.name {
        case "modularClock":
            WidgetFace(kind: .modularClock, size: item.size, snapshot: snapshot(for: item), now: sampleNow)
        case "digitalClock":
            WidgetFace(
                kind: .digitalClock, size: item.size, snapshot: snapshot(for: item), now: sampleNow, showsSeconds: false
            )
        case "countdownPassed":
            WidgetFace(kind: .countdown, size: item.size, snapshot: snapshot(for: item), now: sampleNow)
        case "accessoryBatteries":
            WidgetFace(kind: .battery, size: item.size, snapshot: snapshot(for: item), now: sampleNow)
        default:
            WidgetPlaceholder(size: item.size)
        }
    }

    static func overflow(
        _ item: Case,
        in container: WidgetFitTests.Container,
        dark: Bool = true
    ) -> WidgetFitTests.Overflow? {
        WidgetFitTests.overflow(of: view(for: item), name: item.description, in: container, dark: dark)
    }

    @Test(arguments: cases)
    func nothingIsCutOff(item: Case) throws {
        for container in WidgetFitTests.containers(for: item.size) {
            for dark in [true, false] {
                let overflow = try #require(Self.overflow(item, in: container, dark: dark))
                #expect(!overflow.isClipped, "\(item) in \(container): \(overflow.text)")
            }
        }
    }

    /// The passed countdown keeps its picture in the middle, so it takes half of the extra room on each side. The
    /// small battery is plain left-aligned text, which has no right edge to reach.
    static func allowance(_ item: Case, extra: CGSize) -> (right: Double, bottom: Double) {
        if item.name == "countdownPassed" {
            return (max(Double(extra.width), 0) / 2, max(Double(extra.height), 0) / 2)
        }
        if item.name == "accessoryBatteries", item.size == .small {
            return (.infinity, 0)
        }
        return (0, 0)
    }

    /// The sizes the layouts adapt to without shrinking: the real desktop sizes and a roomier one. Smaller
    /// containers are the scale-to-fit fallback and are only checked for clipping.
    @Test(arguments: cases)
    func contentFollowsTheEdges(item: Case) throws {
        let all = WidgetFitTests.containers(for: item.size)
        let design = try #require(all.first { $0.name == "design" })
        let before = try #require(Self.overflow(item, in: design))
        for container in all where ["real", "roomy"].contains(container.name) {
            let after = try #require(Self.overflow(item, in: container))
            let extra = CGSize(width: container.width - design.width, height: container.height - design.height)
            let allowed = Self.allowance(item, extra: extra)
            // Content that grows or moves with the container ends as far from the edge as it did at the design
            // size; a shrunken canvas or one left at its corner ends farther away.
            let right = after.right - before.right
            let bottom = after.bottom - before.bottom
            #expect(
                right <= Self.tolerance + allowed.right,
                "\(item) in \(container): \(Int(right)) pt of room unused at the right"
            )
            #expect(
                bottom <= Self.tolerance + allowed.bottom,
                "\(item) in \(container): \(Int(bottom)) pt of room unused at the bottom"
            )
        }
    }

    /// Where the layout can close its gaps, the real desktop sizes do not shrink the canvas at all.
    @Test func realSizesDoNotScale() {
        let giving = CGSize(width: 8, height: 24)
        let large = WidgetSlack(width: -4, height: -22)
        let medium = WidgetSlack(width: -4, height: 10)
        #expect(FrameLayout<EmptyView>.scale(for: .large, slack: large, give: giving) == 1)
        #expect(FrameLayout<EmptyView>.scale(for: .medium, slack: medium, give: giving) == 1)
        #expect(FrameLayout<EmptyView>.scale(for: .large, slack: large) < 1)
        let shift = FrameShift(slack: WidgetSlack(width: -40, height: -22), give: giving)
        #expect(shift == FrameShift(wide: -8, high: -22))
    }
}
