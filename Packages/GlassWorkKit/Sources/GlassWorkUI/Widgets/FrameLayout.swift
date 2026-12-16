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

/// A canvas the size of the widget whose children are put at the design's own coordinates.
struct FrameLayout<Content: View>: View {
    let size: WidgetSize
    @ViewBuilder let content: Content

    /// WidgetKit leaves this much around its content; the design counts from the widget's own edge.
    static var margin: CGFloat {
        16
    }

    var body: some View {
        ZStack(alignment: .topLeading) { content }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .padding(-Self.margin)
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
            .foregroundStyle(color)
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
            .foregroundStyle(color)
    }
}
