import GlassWorkCore
import SwiftUI

/// What the Shortcuts, Calculator, Emoji, Dictionary and Converter tiles show, on the design's 56 pt tile and scaled.
struct DockToolTileFace: View {
    let module: ModuleID
    let size: CGFloat
    @Environment(\.panelActions) private var actions

    private var unit: CGFloat {
        size / 56
    }

    var body: some View {
        switch module {
        case .shortcuts: shortcuts
        case .calculator: calculator
        case .emoji: emoji
        case .dictionary: dictionary
        default: converter
        }
    }

    private var shortcuts: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 9 * unit)
                .fill(LinearGradient(colors: [Palette.pink, Palette.purple], startPoint: .top, endPoint: .bottom))
                .frame(width: 36 * unit, height: 36 * unit)
                .padding(9 * unit)
            DockGlyphView(glyph: .layers, box: 20 * unit)
                .foregroundStyle(.white)
                .padding(17 * unit)
        }
        .frame(width: size, height: size, alignment: .topLeading)
    }

    private var calculator: some View {
        ZStack(alignment: .topLeading) {
            Text("= 42")
                .font(.system(size: 14 * unit, weight: .heavy, design: .rounded))
                .padding(.leading, 17 * unit)
                .padding(.top, 7 * unit)
            ForEach(0 ..< 8, id: \.self) { index in
                RoundedRectangle(cornerRadius: 2 * unit)
                    .fill(index % 4 == 3 ? Palette.orange : Color.primary.opacity(0.2))
                    .frame(width: 8 * unit, height: 6 * unit)
                    .padding(.leading, (8 + 10 * Double(index % 4)) * unit)
                    .padding(.top, (29 + 9 * Double(index / 4)) * unit)
            }
        }
        .frame(width: size, height: size, alignment: .topLeading)
    }

    private var emoji: some View {
        Text(EmojiCatalog.recent(options: actions.moduleOptions(.emoji)).first ?? "😀")
            .font(.system(size: 26 * unit))
            .padding(.top, 10 * unit)
            .frame(width: size, height: size, alignment: .top)
    }

    private var dictionary: some View {
        ZStack(alignment: .top) {
            DockGlyphView(glyph: .book, box: 20 * unit)
                .foregroundStyle(Color.primary)
                .padding(.top, 6 * unit)
            Text(loc("Define"))
                .font(.system(size: 8 * unit))
                .foregroundStyle(DockUtilityInk.secondary)
                .padding(.top, 34 * unit)
        }
        .frame(width: size, height: size, alignment: .top)
    }

    private var converter: some View {
        ZStack(alignment: .top) {
            Text("12°C")
                .font(.system(size: 10 * unit, weight: .bold, design: .monospaced))
                .padding(.top, 7 * unit)
            DockGlyphView(glyph: .swap, box: 12 * unit)
                .foregroundStyle(Palette.blue)
                .padding(.top, 21 * unit)
            Text("54°F")
                .font(.system(size: 10 * unit, weight: .bold, design: .monospaced))
                .padding(.top, 36 * unit)
        }
        .frame(width: size, height: size, alignment: .top)
    }
}
