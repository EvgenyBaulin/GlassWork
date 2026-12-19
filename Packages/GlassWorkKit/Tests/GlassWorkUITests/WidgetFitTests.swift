import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// No widget is ever cut off. Each one is drawn as the extension does, inside the container macOS offers, on a
/// larger canvas with nothing clipping it, and the ink must stay within the container on every edge.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct WidgetFitTests {
    struct Container: CustomStringConvertible, Sendable {
        let name: String
        let width: CGFloat
        let height: CGFloat

        var description: String {
            "\(name) \(Int(width))x\(Int(height))"
        }
    }

    /// The room between the ink and each edge of the container, in points. Negative: the ink is cut off there.
    struct Overflow: Equatable {
        var top: Double = 0
        var bottom: Double = 0
        var left: Double = 0
        var right: Double = 0

        var isClipped: Bool {
            min(top, bottom, left, right) <= -1
        }

        var text: String {
            [("top", top), ("bottom", bottom), ("left", left), ("right", right)]
                .filter { $0.1 <= -1 }
                .map { "\($0.0) \(Int((-$0.1).rounded(.up)))" }
                .joined(separator: ", ")
        }
    }

    /// The container sizes of each widget size: as designed, as measured on the desktop of this Mac, and Apple's
    /// smaller desktop sizes.
    static func containers(for size: WidgetSize) -> [Container] {
        switch size {
        case .small:
            [
                Container(name: "design", width: 170, height: 170),
                Container(name: "real", width: 180, height: 180),
                Container(name: "compact", width: 158, height: 158),
                Container(name: "roomy", width: 190, height: 190),
            ]
        case .medium:
            [
                Container(name: "design", width: 364, height: 170),
                Container(name: "real", width: 360, height: 180),
                Container(name: "compact", width: 338, height: 158),
                Container(name: "roomy", width: 400, height: 190),
            ]
        case .large:
            [
                Container(name: "design", width: 364, height: 382),
                Container(name: "real", width: 360, height: 360),
                Container(name: "compact", width: 338, height: 354),
                Container(name: "roomy", width: 400, height: 400),
            ]
        case .extraLarge:
            [
                Container(name: "design", width: 760, height: 382),
                Container(name: "real", width: 720, height: 360),
                Container(name: "roomy", width: 800, height: 400),
            ]
        }
    }

    /// Known failures that are fixed elsewhere or still to do. Each entry is `kind-size`, with the containers it
    /// fails in.
    static let knownIssues: [String: Set<String>] = [:]

    /// Up Next has its own fit test.
    nonisolated static let kinds = WidgetKind.allCases.filter { $0 != .upNext }

    /// Whether `GW_FIT_ONLY`, a comma separated list of `kind-size`, names this widget.
    static func only(_ kind: WidgetKind, _ size: WidgetSize) -> Bool {
        let list = ProcessInfo.processInfo.environment["GW_FIT_ONLY"] ?? ""
        return list.split(separator: ",").contains("\(kind.rawValue)-\(size.rawValue)")
    }

    /// A thin line round the container, drawn only when pictures are asked for.
    @ViewBuilder
    private static func outline(_ container: Container) -> some View {
        if ProcessInfo.processInfo.environment["GW_FIT_PNG"] != nil {
            Rectangle().strokeBorder(Color.red.opacity(0.7), lineWidth: 0.5)
                .frame(width: container.width, height: container.height)
        }
    }

    /// Draws the widget in the container, in the middle of a canvas `spare` points larger on every side, and
    /// reads how far the ink reaches beyond the container.
    static func overflow(
        kind: WidgetKind,
        size: WidgetSize,
        in container: Container,
        dark: Bool = true
    ) -> Overflow? {
        let face = WidgetFace(
            kind: kind, size: size, snapshot: WidgetFitSamples.snapshot(for: kind), now: sampleNow, showsSeconds: false
        )
        return overflow(of: face, name: "\(kind.rawValue)-\(size.rawValue)", in: container, dark: dark)
    }

    /// The same for any view, which is given the container as the widget face is. `name` tells the pictures apart.
    static func overflow(
        of face: some View,
        name: String,
        in container: Container,
        dark: Bool = true
    ) -> Overflow? {
        let spare: CGFloat = 90
        let view = face
            .padding(16)
            .frame(width: container.width, height: container.height)
            .frame(width: container.width + 2 * spare, height: container.height + 2 * spare)
            .overlay { outline(container) }
            .background(ProcessInfo.processInfo.environment["GW_FIT_PNG"] == nil ? Color.clear : Color(white: 0.2))
            .environment(\.colorScheme, dark ? .dark : .light)
        let canvas = CGRect(x: 0, y: 0, width: container.width + 2 * spare, height: container.height + 2 * spare)
        let host = NSHostingView(rootView: view)
        host.frame = canvas
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
        host.cacheDisplay(in: host.bounds, to: rep)
        if let folder = ProcessInfo.processInfo.environment["GW_FIT_PNG"],
           ProcessInfo.processInfo.environment["GW_FIT_ONLY"]?.split(separator: ",").contains(Substring(name)) == true,
           let png = rep.representation(using: .png, properties: [:])
        {
            try? png.write(to: URL(fileURLWithPath: folder).appendingPathComponent(
                "\(name)-\(container.name).png"
            ))
        }
        return measure(rep, canvas: canvas.size, spare: spare, container: container)
    }

    /// The room between the ink of the picture and the edges of the container, which lies `spare` points in.
    private static func measure(
        _ rep: NSBitmapImageRep,
        canvas: CGSize,
        spare: CGFloat,
        container: Container
    ) -> Overflow? {
        guard let data = rep.bitmapData else { return nil }
        let scale = Double(rep.pixelsWide) / Double(canvas.width)
        let bytesPerPixel = rep.bitsPerPixel / 8
        let wide = rep.pixelsWide
        let high = rep.pixelsHigh
        let inner = (
            left: Int(Double(spare) * scale), right: Int(Double(spare + container.width) * scale),
            top: Int(Double(spare) * scale), bottom: Int(Double(spare + container.height) * scale)
        )
        func inked(_ x: Int, _ y: Int) -> Bool {
            data[y * rep.bytesPerRow + x * bytesPerPixel + bytesPerPixel - 1] > 12
        }
        var ink = Overflow()
        for y in 0 ..< high where (0 ..< wide).contains(where: { inked($0, y) }) {
            ink.top = Double(y - inner.top) / scale
            break
        }
        for y in (0 ..< high).reversed() where (0 ..< wide).contains(where: { inked($0, y) }) {
            ink.bottom = Double(inner.bottom - (y + 1)) / scale
            break
        }
        for x in 0 ..< wide where (0 ..< high).contains(where: { inked(x, $0) }) {
            ink.left = Double(x - inner.left) / scale
            break
        }
        for x in (0 ..< wide).reversed() where (0 ..< high).contains(where: { inked(x, $0) }) {
            ink.right = Double(inner.right - (x + 1)) / scale
            break
        }
        return ink
    }

    @Test(arguments: kinds)
    func nothingIsCutOff(kind: WidgetKind) throws {
        if ProcessInfo.processInfo.environment["GW_FIT_ONLY"] != nil,
           !WidgetSize.allCases.contains(where: { Self.only(kind, $0) })
        {
            return
        }
        for size in WidgetSize.allCases {
            let allowed = Self.knownIssues["\(kind.rawValue)-\(size.rawValue)"] ?? []
            for container in Self.containers(for: size) {
                let overflow = try #require(Self.overflow(kind: kind, size: size, in: container))
                if let report = ProcessInfo.processInfo.environment["GW_FIT_REPORT"],
                   report == "all" || overflow.isClipped
                {
                    let room = "room t\(Int(overflow.top)) b\(Int(overflow.bottom)) l\(Int(overflow.left)) r\(Int(overflow.right))"
                    print("FIT \(kind.rawValue) \(size.rawValue) \(container): \(overflow.text) \(room)")
                }
                if allowed.contains(container.name) { continue }
                #expect(!overflow.isClipped, "\(kind.rawValue) \(size.rawValue) in \(container): \(overflow.text)")
            }
        }
    }

    /// In the roomier container the content keeps to its corner or its middle: the room it did not have before
    /// shows up as free space, but not as more than the extra room itself plus a line of text that now reflows.
    @Test(arguments: kinds)
    func extraRoomIsNotLostToDeadBands(kind: WidgetKind) throws {
        let reflow = 24.0
        for size in WidgetSize.allCases {
            let all = Self.containers(for: size)
            guard let design = all.first(where: { $0.name == "design" }),
                  let roomy = all.first(where: { $0.name == "roomy" }) else { continue }
            let before = try #require(Self.overflow(kind: kind, size: size, in: design))
            let after = try #require(Self.overflow(kind: kind, size: size, in: roomy))
            let bottom = after.bottom - before.bottom - Double(roomy.height - design.height)
            let right = after.right - before.right - Double(roomy.width - design.width)
            #expect(bottom <= reflow, "\(kind.rawValue) \(size.rawValue): \(Int(bottom)) pt of bottom room lost")
            #expect(right <= reflow, "\(kind.rawValue) \(size.rawValue): \(Int(right)) pt of right room lost")
        }
    }

    /// The widgets rebuilt to fit keep their padding on every edge, also in containers smaller than macOS usually
    /// offers, and Up Next keeps two songs.
    @Test(arguments: [WidgetKind.macHealth, WidgetKind.nowPlaying])
    func paddingIsKept(kind: WidgetKind) throws {
        let tight: [WidgetSize: [Container]] = [
            .large: [
                Container(name: "tight", width: 330, height: 322),
                Container(name: "tiny", width: 330, height: 300),
            ],
            .extraLarge: [Container(name: "tight", width: 700, height: 330)],
        ]
        for size in [WidgetSize.large, .extraLarge] {
            for container in Self.containers(for: size) + (tight[size] ?? []) {
                let overflow = try #require(Self.overflow(kind: kind, size: size, in: container))
                let least = min(overflow.top, overflow.bottom, overflow.left, overflow.right)
                #expect(least >= 15, "\(kind.rawValue) \(size.rawValue) in \(container): \(overflow)")
            }
        }
    }

    /// The exclusions must not outlive the problems they stand for.
    @Test func knownIssuesAreStillIssues() throws {
        for (key, names) in Self.knownIssues {
            let parts = key.split(separator: "-", omittingEmptySubsequences: false)
            let sizeName = String(parts.last ?? "")
            let kindName = parts.dropLast().joined(separator: "-")
            let kind = try #require(WidgetKind(rawValue: kindName))
            let size = try #require(WidgetSize(rawValue: sizeName))
            for container in Self.containers(for: size) where names.contains(container.name) {
                let overflow = try #require(Self.overflow(kind: kind, size: size, in: container))
                #expect(overflow.isClipped, "\(key) in \(container) fits now: drop it from the list")
            }
        }
    }
}
