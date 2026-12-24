import GlassWorkCore
import SwiftUI

/// One widget of the gallery: a preview, its name, what it shows and the sizes to preview it at.
struct WidgetGalleryCard: View {
    let kind: WidgetKind
    let size: WidgetSize
    let snapshot: WidgetSnapshot
    let now: Date
    let style: WidgetPreviewStyle
    let height: CGFloat
    let onDesktop: Int
    let isSelected: Bool
    let chooseSize: (WidgetSize) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            WidgetPreview(kind: kind, size: size, snapshot: snapshot, now: now, style: style)
            HStack(spacing: 6) {
                Text(kind.title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
                if onDesktop > 0 {
                    Text(loc("On desktop")).font(.system(size: 10.5, weight: .medium)).foregroundStyle(.secondary)
                }
            }
            Text(kind.gallerySummary)
                .font(.system(size: 11))
                .foregroundStyle(Color.primary.opacity(0x9E / 255))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .frame(height: 28, alignment: .topLeading)
            WidgetSizeChips(selection: size, choose: chooseSize)
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(height: height, alignment: .top)
        .setupCard()
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.blue, lineWidth: 2)
            }
        }
        .contentShape(.rect(cornerRadius: 10))
        .accessibilityElement(children: .contain)
    }
}

/// The four sizes of a card: S, M, L, XL.
struct WidgetSizeChips: View {
    let selection: WidgetSize
    let choose: (WidgetSize) -> Void

    var body: some View {
        Picker(loc("Size"), selection: Binding(get: { selection }, set: choose)) {
            ForEach(WidgetSize.allCases, id: \.self) { size in
                Text(size.label).tag(size)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.mini)
        .fixedSize()
    }
}

extension WidgetSize {
    var label: String {
        switch self {
        case .small: "S"
        case .medium: "M"
        case .large: "L"
        case .extraLarge: "XL"
        }
    }
}
