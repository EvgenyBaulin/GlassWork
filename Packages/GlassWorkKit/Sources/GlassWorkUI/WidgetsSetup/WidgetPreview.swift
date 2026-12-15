import GlassWorkCore
import SwiftUI

/// Where a preview sits and how much room its widget gets, from the design. The numbers are in points.
struct WidgetPreviewStyle {
    var height: CGFloat
    /// The most room the widget may take, at its scaled size.
    var budget: CGSize
    /// The wallpaper angle in CSS degrees.
    var angle: Double

    /// Three cards in a row.
    static let wide = WidgetPreviewStyle(height: 112, budget: CGSize(width: 178.36, height: 102), angle: 141.33919)
    /// Two cards in a row, beside the selected widget.
    static let narrow = WidgetPreviewStyle(height: 94, budget: CGSize(width: 134.68, height: 85), angle: 138.56744)
    /// The selected widget.
    static let selected = WidgetPreviewStyle(
        height: 120,
        budget: CGSize(width: 240.24, height: 112.2),
        angle: 149.16217
    )
}

/// A real widget face at its real size, scaled to fit and set on the wallpaper.
struct WidgetPreview: View {
    let kind: WidgetKind
    let size: WidgetSize
    let snapshot: WidgetSnapshot
    let now: Date
    let style: WidgetPreviewStyle
    @Environment(\.colorScheme) private var scheme

    private var width: CGFloat {
        size.width
    }

    private var height: CGFloat {
        size.height
    }

    private var scale: CGFloat {
        min(style.budget.width / width, style.budget.height / height)
    }

    var body: some View {
        SetupWallpaper(angle: style.angle)
            .frame(height: style.height)
            .overlay {
                widget
            }
            .clipShape(.rect(cornerRadius: 8))
    }

    private var widget: some View {
        let radius: CGFloat = 22
        return WidgetFace(kind: kind, size: size, snapshot: snapshot, now: now)
            .padding(16)
            .frame(width: width, height: height)
            .background(glassFill)
            .clipShape(.rect(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(glassStroke, lineWidth: 1))
            .scaleEffect(scale)
            .frame(width: width * scale, height: height * scale)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// The widget glass of the design: the panel colour at 55% in the dark theme.
    private var glassFill: Color {
        scheme == .dark
            ? Color(red: 0x1C / 255, green: 0x1A / 255, blue: 0x2A / 255).opacity(0x8C / 255)
            : Color.white.opacity(0.62)
    }

    private var glassStroke: Color {
        scheme == .dark ? Color.white.opacity(0x1F / 255) : Color.black.opacity(0.1)
    }
}
