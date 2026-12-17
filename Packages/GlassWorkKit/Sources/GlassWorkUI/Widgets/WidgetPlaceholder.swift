import GlassWorkCore
import SwiftUI

/// What a widget looks like before it has data: grey bars where the text and figures go, laid out as in the
/// widget gallery. WidgetKit draws it for the gallery and until the first timeline entry.
public struct WidgetPlaceholder: View {
    private let size: WidgetSize
    @Environment(\.colorScheme) private var scheme

    public init(size: WidgetSize) {
        self.size = size
    }

    /// One grey bar in the widget's own coordinates.
    private struct Bar {
        let x: CGFloat
        let y: CGFloat
        let width: CGFloat
        let height: CGFloat
        let radius: CGFloat
    }

    private static func lines(_ rows: [[CGFloat]]) -> [Bar] {
        rows.map { Bar(x: $0[0], y: $0[1], width: $0[2], height: $0[3], radius: $0[4]) }
    }

    private var bars: [Bar] {
        switch size {
        case .small:
            Self.lines([
                [14, 16, 70, 10, 5], [14, 42, 96, 36, 8], [14, 96, 142, 8, 5], [14, 112, 100, 8, 5],
                [14, 140, 120, 6, 3],
            ])
        case .medium:
            Self.lines([
                [16, 16, 80, 10, 5], [16, 42, 60, 40, 8], [16, 96, 110, 8, 4], [16, 134, 100, 10, 5],
                [186, 20, 140, 10, 5], [186, 38, 100, 8, 4], [186, 68, 140, 10, 5], [186, 86, 100, 8, 4],
                [186, 116, 140, 10, 5], [186, 134, 100, 8, 4],
            ])
        case .large:
            large
        case .extraLarge:
            extraLarge
        }
    }

    private var large: [Bar] {
        var bars = Self.lines([[16, 16, 90, 10, 5], [16, 40, 70, 36, 8], [96, 56, 150, 10, 5], [16, 96, 332, 8, 4]])
        for index in 0 ..< 5 {
            let y = 128 + CGFloat(index) * 44
            bars += Self.lines([[40, y, 200, 10, 5], [40, y + 18, 130, 8, 4], [300, y + 6, 48, 10, 5]])
        }
        return bars
    }

    private var extraLarge: [Bar] {
        var bars = Self.lines([
            [16, 16, 90, 10, 5],
            [380, 16, 1, 350, 0],
            [396, 16, 160, 14, 5],
            [396, 48, 348, 110, 10],
        ])
        for index in 0 ..< 6 {
            let y = 48 + CGFloat(index) * 50
            bars += Self.lines([[40, y, 220, 10, 5], [40, y + 18, 140, 8, 4], [310, y + 6, 54, 10, 5]])
        }
        for index in 0 ..< 4 {
            let y = 180 + CGFloat(index) * 28
            bars += Self.lines([[396, y, 120, 10, 5], [644, y, 100, 10, 5]])
        }
        return bars + Self.lines([[396, 300, 348, 40, 10]])
    }

    /// What the layout can give up in width and height before the whole picture has to shrink.
    private var give: CGSize {
        CGSize(width: size == .extraLarge ? 48 : 8, height: size == .small ? 0 : 24)
    }

    /// A bar as the room asks for it: bars keep their height (a divider takes the extra), rows are spread over the
    /// height, and what ends at
    /// the right edge moves with it (a bar in the right half) or grows to it (one that spans from the left).
    private func fitted(_ bar: Bar, _ shift: FrameShift) -> Bar {
        let width = CGFloat(size.width)
        let reachesRight = bar.x + bar.width > width - 40
        let spreads = bar.x + bar.width / 2 > width / 2
        let rows = 1 + shift.high / (CGFloat(size.height) - FrameLayout<EmptyView>.margin)
        return Bar(
            x: reachesRight && spreads ? bar.x + shift.wide : bar.x,
            y: 16 + (bar.y - 16) * rows,
            width: reachesRight && !spreads ? bar.width + shift.wide : bar.width,
            height: bar.width == 1 ? bar.height + shift.high : bar.height,
            radius: bar.radius
        )
    }

    public var body: some View {
        let ink = WidgetInk(scheme: scheme)
        FrameLayout(size: size, give: give) { shift in
            ForEach(Array(bars.enumerated()), id: \.offset) { _, source in
                let bar = fitted(source, shift)
                RoundedRectangle(cornerRadius: bar.radius)
                    .fill(bar.width == 1 ? ink.divider : ink.track)
                    .frame(width: bar.width, height: bar.height)
                    .offset(x: bar.x, y: bar.y)
            }
        }
        .measuringSlack(for: size, alignment: .topLeading)
    }
}
