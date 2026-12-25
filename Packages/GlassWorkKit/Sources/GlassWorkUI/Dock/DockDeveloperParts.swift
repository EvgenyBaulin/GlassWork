import GlassWorkCore
import SwiftUI

/// The glyphs the design draws for the GitHub, Endpoints, Simulators and Timestamp widgets. Each lies in a
/// square of `designBox` points; the numbers say where the exported artwork sits in it, strokes included.
enum DevGlyph {
    case pullRequest, phone, braces, pulse, warn, globe

    var asset: String {
        switch self {
        case .pullRequest: "DockGlyphPR"
        case .phone: "DockGlyphPhone"
        case .braces: "DockGlyphBraces"
        case .pulse: "DockGlyphPulse"
        case .warn: "DockGlyphWarn"
        case .globe: "DockGlyphGlobe"
        }
    }

    /// Side of the square the artwork's position is given in.
    var designBox: Double {
        switch self {
        case .pullRequest, .phone, .braces: 18
        case .pulse: 16
        case .warn, .globe: 28
        }
    }

    /// The glyph's size in a module icon tile.
    var cardBox: Double {
        designBox
    }

    /// Width and height of the artwork.
    var artwork: CGSize {
        switch self {
        case .pullRequest: CGSize(width: 14.25, height: 14.25)
        case .phone: CGSize(width: 10.5, height: 16.5)
        case .braces: CGSize(width: 15, height: 15)
        case .pulse: CGSize(width: 16, height: 16)
        case .warn: CGSize(width: 25.6667, height: 23.3333)
        case .globe: CGSize(width: 23.3333, height: 23.3333)
        }
    }

    /// Top left corner of the artwork in the square.
    var corner: CGPoint {
        switch self {
        case .pullRequest: CGPoint(x: 1.875, y: 1.875)
        case .phone: CGPoint(x: 3.75, y: 0.75)
        case .braces: CGPoint(x: 1.5, y: 1.5)
        case .pulse: .zero
        case .warn: CGPoint(x: 1.1667, y: 2.3333)
        case .globe: CGPoint(x: 2.3333, y: 2.3333)
        }
    }

    static func of(_ module: ModuleID) -> DevGlyph? {
        switch module {
        case .github: .pullRequest
        case .simulators: .phone
        case .timestamp: .braces
        case .endpoints: .pulse
        default: nil
        }
    }
}

/// A glyph in the colour of the surroundings, drawn at `box` points for the design's `designBox`.
struct DevGlyphView: View {
    let glyph: DevGlyph
    var box: Double

    var body: some View {
        let scale = box / glyph.designBox
        Image(glyph.asset, bundle: .module)
            .renderingMode(.template)
            .resizable()
            .frame(width: glyph.artwork.width * scale, height: glyph.artwork.height * scale)
            .padding(.leading, glyph.corner.x * scale)
            .padding(.top, glyph.corner.y * scale)
            .frame(width: box, height: box, alignment: .topLeading)
    }
}

/// The 8 point status dot in front of a row.
struct DevDot: View {
    let tint: Color

    var body: some View {
        Circle().fill(tint).frame(width: 8, height: 8)
    }
}

/// Bars of response times. The size, the gap and the corner are the design's for the place it is drawn in.
struct DevHistogram: View {
    let bars: [DockEndpointsModel.Bar]
    let size: CGSize
    let gap: Double
    let corner: Double
    /// Bars in one colour (the offline card), instead of by kind.
    var monochrome: Color?

    static func tint(_ kind: DockEndpointsModel.Bar.Kind) -> Color {
        switch kind {
        case .ok: Palette.green
        case .slow: Palette.orange
        case .down: Palette.red
        case .empty: DockUtilityInk.tertiary
        }
    }

    var body: some View {
        let count = Double(max(bars.count, 1))
        let barWidth = (size.width - gap * (count - 1)) / count
        HStack(alignment: .bottom, spacing: gap) {
            ForEach(Array(bars.enumerated()), id: \.offset) { _, bar in
                RoundedRectangle(cornerRadius: corner)
                    .fill(monochrome ?? Self.tint(bar.kind))
                    .frame(width: barWidth, height: size.height * bar.fraction)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .bottomLeading)
    }
}

/// The note at the right end of a card's header line: a count, a verdict.
struct DevHeaderNote: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(tint.asText)
            .lineLimit(1)
            .frame(width: 288, alignment: .trailing)
            .placed(15, 20)
    }
}

/// A row of a list: a dot, a name and a line of detail under it. Rows sit 40 or more points apart.
struct DevRowText: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(DockUtilityInk.strong)
                .lineLimit(1)
                .truncationMode(.middle)
            Text(detail)
                .font(.system(size: 11))
                .foregroundStyle(DockUtilityInk.secondary)
                .lineLimit(1)
        }
    }
}

/// What a card says when it has nothing to list: a glyph, a title and a line of explanation.
struct DevNotice: View {
    let glyph: DevGlyph
    let title: String
    let message: String
    var tint: Color = DockUtilityInk.secondary

    var body: some View {
        DevGlyphView(glyph: glyph, box: 28)
            .foregroundStyle(tint)
            .placed(15, 55)
        Text(title)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(DockUtilityInk.strong)
            .frame(width: 248, alignment: .leading)
            .placed(55, 53)
        Text(message)
            .font(.system(size: 12))
            .foregroundStyle(DockUtilityInk.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: 248, alignment: .leading)
            .placed(55, 75)
    }
}

/// A command to type, in a box of its own, as the design has it.
struct DevCommandBox: View {
    let command: String

    var body: some View {
        Text(command)
            .font(.system(size: 12, weight: .medium, design: .monospaced))
            .foregroundStyle(DockUtilityInk.strong)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(width: 288, height: 30, alignment: .leading)
            .background(DockUtilityInk.field, in: .rect(cornerRadius: 8))
    }
}

/// How long ago, in the short form the cards use: "12 min ago", "2 h ago", "1 day ago".
enum DevAge {
    static func label(_ date: Date, now: Date) -> String {
        let minutes = max(Int(now.timeIntervalSince(date) / 60), 0)
        switch minutes {
        case ..<1: return loc("just now")
        case ..<60: return loc("\(minutes) min ago")
        case ..<1440: return loc("\(minutes / 60) h ago")
        case ..<2880: return loc("1 day ago")
        default: return loc("\(minutes / 1440) days ago")
        }
    }
}

/// "09:12" today, a weekday within the last week, a date beyond it.
enum DevSince {
    static func label(
        _ date: Date,
        now: Date,
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = calendar.timeZone
        if calendar.isDate(date, inSameDayAs: now) {
            formatter.setLocalizedDateFormatFromTemplate("HH:mm")
        } else if now.timeIntervalSince(date) < 6 * 86400 {
            formatter.setLocalizedDateFormatFromTemplate("EEE")
        } else {
            formatter.setLocalizedDateFormatFromTemplate("d MMM")
        }
        return formatter.string(from: date)
    }
}
