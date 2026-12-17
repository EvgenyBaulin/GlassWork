import GlassWorkCore
import SwiftUI

/// The search field of the design: 288 by 28, a magnifier, white 8% fill.
struct DockSearchField: View {
    @Binding var text: String
    let prompt: String

    var body: some View {
        HStack(spacing: 6) {
            DockGlyphView(glyph: .search, box: 14)
                .foregroundStyle(Color.primary)
                .opacity(0.55)
            TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Color.primary.opacity(0.55)))
                .textFieldStyle(.plain)
                .font(.system(size: 12))
        }
        .padding(.horizontal, 8)
        .frame(width: 288, height: 28, alignment: .leading)
        .background(DockUtilityInk.field, in: .rect(cornerRadius: 10))
    }
}

/// The small grey line at the foot of a card.
struct DockCardCaption: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(DockUtilityInk.tertiary)
            .lineLimit(1)
    }
}
