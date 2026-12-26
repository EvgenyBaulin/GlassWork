import GlassWorkCore
import SwiftUI

/// The card the island opens while a window is dragged to the notch: the layouts as small screens. It stands on
/// the fixed measures of `TileDropGrid`, which the pointer is tested against.
struct IslandWindowDropZone: View {
    let drop: IslandWindowDrop

    var body: some View {
        VStack(alignment: .leading, spacing: TileDropGrid.headerSpacing) {
            header
            VStack(spacing: TileDropGrid.spacing) {
                ForEach(TileDropGrid.rows, id: \.self) { row in
                    HStack(spacing: TileDropGrid.spacing) {
                        ForEach(row, id: \.self) { layout in
                            IslandTileCell(layout: layout, isHighlighted: drop.highlighted == layout)
                        }
                    }
                }
            }
        }
        .frame(
            width: TileDropGrid.cardWidth - TileDropGrid.margin * 2, height: TileDropGrid.contentHeight,
            alignment: .top
        )
        .accessibilityElement(children: .combine)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "rectangle.split.2x2")
                .font(.system(size: 16, weight: .medium))
                .frame(width: 30, height: 30)
                .background(Palette.teal, in: .rect(cornerRadius: 9))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(loc("Drop on a layout")).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Text(loc("Release elsewhere or press Esc to cancel"))
                    .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .frame(height: TileDropGrid.headerHeight)
    }
}

private struct IslandTileCell: View {
    let layout: TileLayout
    let isHighlighted: Bool

    var body: some View {
        VStack(spacing: 4) {
            screen
            Text(layout.title)
                .font(.system(size: 11, weight: isHighlighted ? .semibold : .regular))
                .foregroundStyle(.white.opacity(isHighlighted ? 1 : 0.6))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(width: TileDropGrid.cellWidth, height: TileDropGrid.cellHeight)
        .background(isHighlighted ? Palette.blue.opacity(0.25) : .clear, in: .rect(cornerRadius: 10))
        .overlay {
            if isHighlighted {
                RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.blue.opacity(0.8), lineWidth: 1.5)
            }
        }
        .accessibilityAddTraits(isHighlighted ? .isSelected : [])
    }

    /// A small screen with the place filled in, from the same shares the windows use.
    private var screen: some View {
        let region = layout.region()
        let size = CGSize(width: 68, height: 40)
        return RoundedRectangle(cornerRadius: 3)
            .fill(isHighlighted ? Palette.blue : .white.opacity(0.45))
            .frame(
                width: (region.right - region.left) * size.width - 2,
                height: (region.bottom - region.top) * size.height - 2
            )
            .offset(x: region.left * size.width + 1, y: region.top * size.height + 1)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .background(.white.opacity(0.1), in: .rect(cornerRadius: 5))
    }
}
