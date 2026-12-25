import GlassWorkCore
import SwiftUI

/// The selected item's enlarged preview and its five menu bar formats.
struct MenuBarItemStylePicker: View {
    let module: ModuleID
    let content: ItemContent
    let numbers: NumberStyle
    let monitor: SystemMonitor
    @Binding var selection: DisplayStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SetupWallpaper(angle: 167.1095196796931)
                .frame(height: 46)
                .overlay { item(selection, scale: 1.25).padding(.horizontal, 4) }
                .clipShape(.rect(cornerRadius: 8))
            Text(loc("Style"))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.primary.opacity(0.6))
            ForEach(Array(stride(from: 0, to: styles.count, by: 3)), id: \.self) { start in
                HStack(alignment: .top, spacing: 6) {
                    ForEach(styles[start ..< min(start + 3, styles.count)], id: \.self) { styleCell($0) }
                }
            }
        }
    }

    private var styles: [DisplayStyle] {
        module.supportedStyles
    }

    private func item(_ style: DisplayStyle, scale: CGFloat = 1) -> some View {
        MenuBarItemPreview(
            module: module, style: style, content: content, numbers: numbers, monitor: monitor, scale: scale
        )
    }

    private func styleCell(_ style: DisplayStyle) -> some View {
        let isSelected = style == module.shownStyle(selection)
        return Button {
            selection = style
        } label: {
            VStack(spacing: 4) {
                SetupStyle.field
                    .frame(height: 34)
                    .overlay { item(style).padding(.horizontal, 2) }
                    .clipShape(.rect(cornerRadius: 7))
                    .overlay {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 7).strokeBorder(Palette.blue, lineWidth: 2)
                        }
                    }
                Text(style.title)
                    .font(.system(size: 10.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.7))
                    .lineLimit(1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }
}
