import GlassWorkCore
import SwiftUI

/// One line of a hover readout, for views outside the chart that show the shared tooltip.
public struct HoverRow: Equatable, Identifiable {
    public let id: String
    public let title: String
    public let value: String
    public let color: Color

    public init(title: String, value: String, color: Color = .secondary) {
        id = title
        self.title = title
        self.value = value
        self.color = color
    }

    var tooltipRow: ChartTooltip.Row {
        ChartTooltip.Row(id: id, title: title, value: value, color: color)
    }
}

/// Where the shared tooltip sits next to the cursor.
enum TooltipPlacement {
    /// 16 pt right of the cursor, flipping left near the edge and staying 8 pt inside the container.
    static func x(_ cursor: CGFloat, width: CGFloat, container: CGFloat) -> CGFloat {
        let right = cursor + 16
        if right + width <= container - 8 {
            return right
        }
        let left = cursor - 16 - width
        if left >= 8 {
            return left
        }
        return min(max(cursor - width / 2, 8), max(container - width - 8, 8))
    }

    /// Like `x`, but a view narrower than its tooltip gets the tooltip centered on it.
    static func x(forSmallView cursor: CGFloat, width: CGFloat, container: CGFloat) -> CGFloat {
        guard container >= width + 16 else { return (container - width) / 2 }
        return x(cursor, width: width, container: container)
    }

    /// The tooltip goes above the cursor in the lower half of the view and below it in the upper half.
    static func opensAbove(cursorY: CGFloat, container: CGFloat) -> Bool {
        cursorY > container / 2
    }

    /// Top edge of the tooltip, 14 pt from the cursor.
    static func top(cursorY: CGFloat, height: CGFloat, container: CGFloat) -> CGFloat {
        opensAbove(cursorY: cursorY, container: container) ? cursorY - 14 - height : cursorY + 14
    }

    /// The coordinate space of a whole widget, which its tooltips do not leave.
    static let widgetSpace = "gw-widget"

    /// Top left corner of the tooltip in the coordinates of the hovered view. `bounds`, the widget around that
    /// view in the same coordinates, keeps the tooltip inside. A view lower than its tooltip, like a bar or a
    /// dot, gets it above where there is room: what is below a bar is usually the rows that explain it.
    static func origin(cursor: CGPoint, tip: CGSize, container: CGSize, bounds: CGRect?) -> CGPoint {
        var x = x(forSmallView: cursor.x, width: tip.width, container: container.width)
        var y = top(cursorY: cursor.y, height: tip.height, container: container.height)
        guard let bounds else { return CGPoint(x: x, y: y) }
        let above = cursor.y - 14 - tip.height
        if container.height < tip.height, above >= bounds.minY {
            y = above
        }
        x = max(min(x, bounds.maxX - tip.width), bounds.minX)
        y = max(min(y, bounds.maxY - tip.height), bounds.minY)
        return CGPoint(x: x, y: y)
    }
}

/// Hover transitions are dropped when the person asks for less motion.
enum HoverMotion {
    static func animation(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.15)
    }

    /// Hover tracking never gets thinner than this, so a 4 pt bar is still easy to hit.
    static let minimumHit: CGFloat = 8

    static func hitSize(of size: CGSize, minimum: CGFloat = minimumHit) -> CGSize {
        CGSize(width: max(size.width, minimum), height: max(size.height, minimum))
    }
}

private extension EnvironmentValues {
    /// The size of the widget around a hovered view; nil outside widgets.
    @Entry var tooltipWidgetArea: CGSize?
}

extension View {
    /// Marks the view as a whole widget: the tooltips of its charts, bars and dots stay inside it.
    func keepsTooltipsInside() -> some View {
        GeometryReader { proxy in
            environment(\.tooltipWidgetArea, proxy.size)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .coordinateSpace(.named(TooltipPlacement.widgetSpace))
    }
}

/// Puts the tooltip at its computed place over the hovered view. A layout, so that the place is applied in the
/// first pass too, which alignment guides in an overlay did not do in offscreen snapshots.
private struct TooltipLayout: Layout {
    let cursor: CGPoint
    let bounds: CGRect?

    func sizeThatFits(proposal: ProposedViewSize, subviews _: Subviews, cache _: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in frame: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        for tooltip in subviews {
            var proposal = ProposedViewSize.unspecified
            var size = tooltip.sizeThatFits(proposal)
            // Wider than the whole widget, as on a small one: the text wraps to fit it.
            if let bounds, size.width > bounds.width {
                proposal = ProposedViewSize(width: bounds.width, height: nil)
                size = tooltip.sizeThatFits(proposal)
            }
            let origin = TooltipPlacement.origin(cursor: cursor, tip: size, container: frame.size, bounds: bounds)
            tooltip.place(at: CGPoint(x: frame.minX + origin.x, y: frame.minY + origin.y), proposal: proposal)
        }
    }
}

private struct HoverReadoutModifier: ViewModifier {
    let resolve: (CGPoint, CGSize) -> [ChartTooltip.Row]?
    let onHoverChanged: (CGPoint?, CGSize) -> Void
    @State private var location: CGPoint?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.tooltipWidgetArea) private var widgetArea

    init(
        initialHover: CGPoint?,
        onHoverChanged: @escaping (CGPoint?, CGSize) -> Void,
        resolve: @escaping (CGPoint, CGSize) -> [ChartTooltip.Row]?
    ) {
        self.onHoverChanged = onHoverChanged
        self.resolve = resolve
        _location = State(initialValue: initialHover)
    }

    func body(content: Content) -> some View {
        content
            .overlay {
                GeometryReader { geometry in
                    let size = HoverMotion.hitSize(of: geometry.size)
                    // The widget in the tracking layer's coordinates, which is centered on the content.
                    let origin = geometry.frame(in: .named(TooltipPlacement.widgetSpace)).origin
                    let bounds = widgetArea.map {
                        CGRect(
                            x: (size.width - geometry.size.width) / 2 - origin.x,
                            y: (size.height - geometry.size.height) / 2 - origin.y,
                            width: $0.width, height: $0.height
                        )
                    }
                    layer(size: size, own: geometry.size, bounds: bounds)
                }
            }
            .animation(HoverMotion.animation(reduceMotion: reduceMotion), value: location != nil)
            // Among neighbors (a grid of dots) the hovered one draws its tooltip over the rest.
            .zIndex(location == nil ? 0 : 1)
    }

    /// The tracking layer is centered on the view and at least as big as the minimum hit target.
    private func layer(size: CGSize, own: CGSize, bounds: CGRect?) -> some View {
        Rectangle()
            .fill(.clear)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case let .active(point):
                    location = point
                    onHoverChanged(point, size)
                case .ended:
                    location = nil
                    onHoverChanged(nil, size)
                }
            }
            .overlay(alignment: .topLeading) {
                if let location, let rows = resolve(location, size), !rows.isEmpty {
                    TooltipLayout(cursor: location, bounds: bounds) {
                        ChartTooltip(rows: rows)
                    }
                    .allowsHitTesting(false)
                }
            }
            .frame(width: size.width, height: size.height)
            .offset(x: (own.width - size.width) / 2, y: (own.height - size.height) / 2)
    }
}

extension View {
    /// Shows the shared tooltip next to the cursor. `resolve` gets the cursor and the size of the hover area
    /// and returns nil where nothing is under it. `initialHover` starts as if the cursor were there, for tests.
    func hoverReadout(
        initialHover: CGPoint? = nil,
        onHoverChanged: @escaping (CGPoint?, CGSize) -> Void = { _, _ in },
        _ resolve: @escaping (CGPoint, CGSize) -> [ChartTooltip.Row]?
    ) -> some View {
        modifier(HoverReadoutModifier(
            initialHover: initialHover, onHoverChanged: onHoverChanged, resolve: resolve
        ))
    }
}
