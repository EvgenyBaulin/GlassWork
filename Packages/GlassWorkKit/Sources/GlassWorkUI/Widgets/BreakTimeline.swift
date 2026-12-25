import GlassWorkCore
import SwiftUI

/// A day of work and breaks, with one shared hover target for the entire timeline.
struct BreakTimeline: View {
    let start: Date
    let end: Date
    let breaks: [ScreenBreak]
    let initialHover: CGFloat?
    @State private var hoveredFraction: CGFloat?

    init(start: Date, end: Date, breaks: [ScreenBreak], initialHover: CGFloat? = nil) {
        self.start = start
        self.end = end
        self.breaks = breaks
        self.initialHover = initialHover
        _hoveredFraction = State(initialValue: initialHover)
    }

    private struct Segment: Identifiable {
        let start: Date
        let end: Date
        let isBreak: Bool
        var id: Date { start }
        var tint: Color { isBreak ? Palette.green : Palette.purple }
    }

    private var span: TimeInterval { max(end.timeIntervalSince(start), 1) }

    private var segments: [Segment] {
        var result: [Segment] = []
        var cursor = start
        for item in breaks.sorted(by: { $0.start < $1.start }) {
            let begin = max(cursor, min(item.start, end))
            let finish = min(item.end, end)
            if begin > cursor {
                result.append(Segment(start: cursor, end: begin, isBreak: false))
            }
            if finish > begin {
                result.append(Segment(start: begin, end: finish, isBreak: true))
                cursor = finish
            } else {
                cursor = begin
            }
        }
        if cursor < end {
            result.append(Segment(start: cursor, end: end, isBreak: false))
        }
        return result
    }

    private func segment(at fraction: CGFloat) -> Segment? {
        let date = start.addingTimeInterval(Double(min(max(fraction, 0), 1)) * span)
        return segments.first { date >= $0.start && date < $0.end } ?? segments.last
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                ForEach(segments) { item in
                    Rectangle()
                        .fill(item.tint)
                        .frame(width: geometry.size.width * item.end.timeIntervalSince(item.start) / span)
                        .offset(x: geometry.size.width * item.start.timeIntervalSince(start) / span)
                }
            }
            .frame(width: geometry.size.width, height: 7, alignment: .leading)
            .clipShape(.capsule)
            .overlay(alignment: .leading) {
                if let hoveredFraction, let selected = segment(at: hoveredFraction) {
                    RoundedRectangle(cornerRadius: 3.5)
                        .strokeBorder(Color.primary.opacity(0.60), lineWidth: 1.5)
                        .frame(width: max(
                            geometry.size.width * selected.end.timeIntervalSince(selected.start) / span,
                            2
                        ))
                        .offset(x: geometry.size.width * selected.start.timeIntervalSince(start) / span)
                }
            }
            // The hover target is a point taller than the bar it draws.
            .frame(height: 8)
            .hoverReadout(
                initialHover: initialHover.map { CGPoint(x: $0 * geometry.size.width, y: 4) },
                onHoverChanged: { point, size in
                    hoveredFraction = point.map { $0.x / max(size.width, 1) }
                }
            ) { point, size in
                guard let selected = segment(at: point.x / max(size.width, 1)) else { return nil }
                return [HoverRow(
                    title: selected.isBreak ? loc("Break") : loc("Work"),
                    value: WidgetDuration.range(selected.start, selected.end), color: selected.tint
                ).tooltipRow, HoverRow(
                    title: loc("Duration"),
                    value: CompactDuration.localized(selected.end.timeIntervalSince(selected.start)),
                    color: selected.tint
                ).tooltipRow]
            }
        }
        .frame(height: 8)
        .padding(.vertical, -0.5)
        .widgetAccentable()
    }
}
