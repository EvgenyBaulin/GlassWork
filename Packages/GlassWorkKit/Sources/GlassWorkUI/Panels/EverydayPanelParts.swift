import GlassWorkCore
import SwiftUI

/// Text and line colours of the Your Day and Everyday panels: white on the dark glass, near black on the light one,
/// at the strengths the design gives.
struct EverydayInk {
    let isDark: Bool

    init(scheme: ColorScheme) {
        isDark = scheme == .dark
    }

    private var base: Color {
        isDark ? .white : Color(hex: "#1D1D1F")
    }

    /// Titles and figures.
    var strong: Color {
        base
    }

    /// Times and details (60%).
    var normal: Color {
        base.opacity(0x99 / 255)
    }

    /// Section captions and footnotes (55%).
    var caption: Color {
        base.opacity(0x8C / 255)
    }

    /// Paused and passed things (45%).
    var muted: Color {
        base.opacity(0x73 / 255)
    }

    /// Faint details (35%).
    var faint: Color {
        base.opacity(0x59 / 255)
    }

    /// Days of the next and last month (25%).
    var ghost: Color {
        base.opacity(0x40 / 255)
    }

    /// Dividers between sections (12%).
    var divider: Color {
        base.opacity(0x1F / 255)
    }

    /// Dividers between rows (8%).
    var rowDivider: Color {
        base.opacity(0x14 / 255)
    }

    /// Fields, chips and the row of what is on now (8%).
    var fill: Color {
        base.opacity(0x14 / 255)
    }

    /// Secondary buttons (12%).
    var button: Color {
        base.opacity(0x1F / 255)
    }

    /// Thin bar and ring tracks (14%).
    var track: Color {
        base.opacity(0x24 / 255)
    }
}

/// `TODAY`, `START A TIMER`: a small caps heading over a group of rows.
struct EverydayCaps: View {
    let title: String
    var opacity: Double = 0x8C / 255
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.4)
            .foregroundStyle(EverydayInk(scheme: scheme).strong.opacity(opacity))
            .lineLimit(1)
    }
}

/// A line between rows or sections, as thin as the design draws it.
struct EverydayDivider: View {
    var isRow = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let ink = EverydayInk(scheme: scheme)
        Rectangle().fill(isRow ? ink.rowDivider : ink.divider).frame(height: 1)
    }
}

/// The design's 28 pt button: blue for the main action, a faint fill for the others.
struct EverydayButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary }

    var kind = Kind.primary
    /// Stretches the label to the width it is given, for a grid of presets.
    var fills = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var isEnabled

    static let blue = Color(hex: "#2563EB")

    func makeBody(configuration: Configuration) -> some View {
        let ink = EverydayInk(scheme: scheme)
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(kind == .primary ? Color.white : ink.strong)
            // A stretched label is centered anyway; a wide padding would only cut long words off.
            .padding(.horizontal, fills ? 4 : 14)
            .frame(maxWidth: fills ? .infinity : nil, minHeight: 28, maxHeight: 28)
            .background(kind == .primary ? Self.blue : ink.button, in: .rect(cornerRadius: 10))
            .opacity(configuration.isPressed ? 0.75 : isEnabled ? 1 : 0.45)
            .contentShape(.rect(cornerRadius: 10))
    }
}

/// A glyph exported from the design. Each file is only the drawn part, so it is sized as drawn and placed by its
/// centre inside the glyph's square.
struct EverydayGlyph: View {
    let name: String
    let width: CGFloat
    let height: CGFloat
    let box: CGFloat
    var shift = CGSize.zero
    /// Recolours a template glyph; coloured glyphs keep their own colours.
    var color: Color?

    var body: some View {
        Group {
            if let color {
                Image(name, bundle: .module).renderingMode(.template).resizable().foregroundStyle(color)
            } else {
                Image(name, bundle: .module).resizable()
            }
        }
        .frame(width: width, height: height)
        .offset(shift)
        .frame(width: box, height: box)
    }
}

/// A round 26 pt button with a glyph, as in the Timers rows.
struct EverydayRoundButton: View {
    let glyph: EverydayGlyph
    var size: CGFloat = 26
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            glyph
                .frame(width: size, height: size)
                .background(EverydayInk(scheme: scheme).strong.opacity(0.1), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}
