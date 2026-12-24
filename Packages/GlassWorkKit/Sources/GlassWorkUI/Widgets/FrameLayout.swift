import GlassWorkCore
import SwiftUI

/// The ink the widget designs use: white on dark glass, near-black on light, at 100, 60 and 35 %.
struct WidgetInk {
    let isDark: Bool

    init(scheme: ColorScheme) {
        isDark = scheme == .dark
    }

    var strong: Color {
        isDark ? .white : Color(hex: "#1D1D1F")
    }

    var normal: Color {
        strong.opacity(0x99 / 255)
    }

    var faint: Color {
        strong.opacity(0x59 / 255)
    }

    /// The fill of a card inside a widget.
    var plate: Color {
        strong.opacity(0x14 / 255)
    }

    /// The track of a bar and the fill of a dot not yet reached.
    var track: Color {
        strong.opacity(0.14)
    }

    var divider: Color {
        strong.opacity(0x1A / 255)
    }
}

/// How much more room (positive) or less room (negative) a widget has than the size it was designed for.
///
/// The design sizes are 170, 364 and 760 wide and 170 and 382 high. What macOS offers depends on the display: on
/// some Macs a large widget is 360 by 360. `WidgetFace` measures the room it is given and passes the difference
/// down, so a widget can stretch its flexible parts, move what sits at the bottom or the right edge, and drop
/// what no longer fits. At the design size the difference is zero and nothing changes.
struct WidgetSlack: Equatable {
    var width: CGFloat = 0
    var height: CGFloat = 0

    static let none = WidgetSlack()

    /// How many rows a list shows when the design has `base` of them, each `pitch` tall with its gap. Whole rows
    /// only: a list gives up its last rows when the widget lacks the room, and takes another when it has plenty.
    /// A few points either way are not enough to change it.
    func rows(base: Int, pitch: CGFloat) -> Int {
        max(base + Int(((height + 4) / pitch).rounded(.down)), 1)
    }
}

extension EnvironmentValues {
    @Entry var widgetSlack: WidgetSlack = .none
}

/// How far a layout moves what sits at its right or bottom edge: the room the widget has beyond the design
/// (positive) or the room it can do without (negative, down to `-give`). A layout adds it to the position of what
/// is anchored to those edges, to the width or height of what spans them, and to the gaps of what is spread
/// between them. At the design size it is zero and nothing moves.
struct FrameShift: Equatable {
    var wide: CGFloat = 0
    var high: CGFloat = 0

    static let none = FrameShift()

    init(wide: CGFloat, high: CGFloat) {
        self.wide = wide
        self.high = high
    }

    /// `give` is how much narrower and lower than the design the layout can get by closing its gaps.
    init(slack: WidgetSlack = .none, give: CGSize = .zero) {
        wide = max(slack.width, -give.width)
        high = max(slack.height, -give.height)
    }
}

extension View {
    /// Measures the room this view is offered and hands it down as the difference from the design size of `size`.
    func measuringSlack(for size: WidgetSize, alignment: Alignment = .center) -> some View {
        GeometryReader { proxy in
            let margin = FrameLayout<EmptyView>.margin * 2
            let slack = WidgetSlack(
                width: proxy.size.width + margin - CGFloat(size.width),
                height: proxy.size.height + margin - CGFloat(size.height)
            )
            environment(\.widgetSlack, slack)
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: alignment)
        }
    }
}

/// A canvas the size of the widget whose children are put at the design's own coordinates.
///
/// What sits at the right or the bottom edge, or spreads between edges, follows `shift`, which the closure
/// receives, so the margins stay where the design has them and the gaps take up the difference. Where the room
/// is less than the layout can give up (`give`), the whole canvas is made smaller to fit, from its top left
/// corner: the last resort. Where there is more, the canvas stays at the corner and the shifted parts take it up.
struct FrameLayout<Content: View>: View {
    let size: WidgetSize
    let give: CGSize
    private let content: (FrameShift) -> Content
    @Environment(\.widgetSlack) private var slack

    init(size: WidgetSize, give: CGSize = .zero, @ViewBuilder content: @escaping (FrameShift) -> Content) {
        self.size = size
        self.give = give
        self.content = content
    }

    init(size: WidgetSize, @ViewBuilder content: @escaping () -> Content) {
        self.init(size: size) { _ in content() }
    }

    /// WidgetKit leaves this much around its content; the design counts from the widget's own edge.
    static var margin: CGFloat {
        16
    }

    /// The share of the design that fits: its content, 16 pt in from every edge, is what has to fit once the
    /// layout has closed the gaps it can.
    static func scale(for size: WidgetSize, slack: WidgetSlack, give: CGSize = .zero) -> CGFloat {
        let shift = FrameShift(slack: slack, give: give)
        let inner = (width: CGFloat(size.width) - margin, height: CGFloat(size.height) - margin)
        let wide = (inner.width + min(slack.width, 0)) / (inner.width + min(shift.wide, 0))
        let high = (inner.height + min(slack.height, 0)) / (inner.height + min(shift.high, 0))
        return min(1, wide, high)
    }

    var body: some View {
        let scale = Self.scale(for: size, slack: slack, give: give)
        let shift = FrameShift(slack: slack, give: give)
        let canvas = CGSize(width: size.width, height: size.height)
        ZStack(alignment: .topLeading) { content(shift) }
            .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(
                width: (canvas.width + min(shift.wide, 0)) * scale,
                height: (canvas.height + min(shift.high, 0)) * scale,
                alignment: .topLeading
            )
            .padding(-Self.margin)
    }
}

/// Where a card of the two-column, three-row grid of the extra large widgets sits: 166 by 108 and 12 and 10 apart
/// at the design size, and the columns and rows share the room that is left otherwise.
struct FrameCardSlot {
    let x: CGFloat
    let y: CGFloat
    let width: CGFloat
    let height: CGFloat

    init(column: Int, row: Int, shift: FrameShift) {
        width = 166 + shift.wide / 2
        height = 108 + shift.high / 3
        x = 400 + CGFloat(column) * (width + 12)
        y = 16 + CGFloat(row) * (height + 10)
    }
}

/// One line of text at an exact spot of a `FrameLayout`.
struct FrameText: View {
    let text: String
    let x: CGFloat
    let y: CGFloat
    var size: CGFloat = 12
    var weight: Font.Weight = .regular
    var design: Font.Design = .default
    let color: Color
    var tracking: CGFloat = 0
    var width: CGFloat?
    var alignment: Alignment = .leading

    var body: some View {
        Text(text)
            .font(.system(size: size, weight: weight, design: design))
            .tracking(tracking)
            .foregroundStyle(color.asText)
            .placed(x: x, y: y, width: width, alignment: alignment)
    }
}

/// A card of the widget designs: 12 pt corners, a faint fill.
struct FramePlate: View {
    let x: CGFloat
    let y: CGFloat
    let width: CGFloat
    let height: CGFloat
    let ink: WidgetInk

    var body: some View {
        RoundedRectangle(cornerRadius: 12)
            .fill(ink.plate)
            .frame(width: width, height: height)
            .offset(x: x, y: y)
    }
}

/// Progress as dots 6 pt wide and 3 pt apart, as many as fit in `width`; the filled ones are the share done.
struct FrameDotBar: View {
    let value: Double
    let tint: Color
    let width: CGFloat
    let ink: WidgetInk

    static func count(fitting width: CGFloat) -> Int {
        max(Int(((width + 3) / 9).rounded(.down)), 1)
    }

    var body: some View {
        let count = Self.count(fitting: width)
        let filled = Int((min(max(value, 0), 1) * Double(count)).rounded())
        HStack(spacing: 3) {
            ForEach(0 ..< count, id: \.self) { index in
                Circle().fill(index < filled ? tint : ink.track).frame(width: 6, height: 6)
            }
        }
        .frame(width: width, height: 6, alignment: .leading)
        .widgetAccentable()
    }
}

/// The seconds of a clock as `:32`. WidgetKit cannot redraw every second, so it counts them with a timer text
/// that starts at the top of the minute and is replaced by the next entry; a fixed `now` stops it for pictures.
struct ClockSeconds: View {
    let now: Date
    /// True in WidgetKit, where the system keeps the count running. Otherwise the seconds of `now` are shown.
    let isLive: Bool
    let size: CGFloat
    let color: Color
    var design: Font.Design = .rounded
    var weight: Font.Weight = .heavy

    var body: some View {
        let minute = Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
        // The timer reads `0:32`. The hidden `:00` is as wide as `:32`, and the timer is cut at its left edge.
        Text(verbatim: ":00")
            .font(.system(size: size, weight: weight, design: design))
            .monospacedDigit()
            .hidden()
            .overlay(alignment: .trailing) {
                Text(
                    timerInterval: minute ... minute.addingTimeInterval(60),
                    pauseTime: isLive ? nil : now,
                    countsDown: false,
                    showsHours: false
                )
                .font(.system(size: size, weight: weight, design: design))
                .monospacedDigit()
                .fixedSize()
            }
            .clipped()
            .foregroundStyle(color.asText)
    }
}
