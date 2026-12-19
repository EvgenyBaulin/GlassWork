import GlassWorkCore
import SwiftUI

/// The second line of a panel row: the app, and for pinned entries that they are pinned instead of when;
/// images and files add their size.
func clipboardPanelCaption(_ entry: ClipboardEntry, now: Date) -> String {
    let formatter = RelativeDateTimeFormatter()
    formatter.unitsStyle = .short
    let when = entry.isPinned ? loc("pinned") : formatter.localizedString(for: entry.date, relativeTo: now)
    var parts = [entry.appName, when].compactMap(\.self)
    if entry.kind == .image || entry.kind == .file, entry.byteCount > 0 {
        parts.append(Format.bytes(Double(entry.byteCount), style: .precise))
    }
    return parts.joined(separator: " · ")
}

/// The square at the start of a panel row: the picture, the colour with a light rim, or the type's glyph on a faint
/// tile.
struct ClipboardPanelTile: View {
    let entry: ClipboardEntry
    let imageURL: URL?
    @State private var thumbnail: CGImage?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let ink = EverydayInk(scheme: scheme)
        Group {
            switch entry.kind {
            case .image:
                Group {
                    if let thumbnail {
                        Image(decorative: thumbnail, scale: 1).resizable().scaledToFill()
                    } else {
                        ClipboardCard.pictureFallback
                    }
                }
                .clipShape(.rect(cornerRadius: 6))
            case .color:
                RoundedRectangle(cornerRadius: 7)
                    .fill(Color(hexText: entry.text) ?? .clear)
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.white.opacity(0x33 / 255), lineWidth: 1))
            case .text:
                glyph(ClipboardGlyph(kind: .text, box: 14, color: ink.strong.opacity(0.8)), ink: ink)
            case .link:
                glyph(ClipboardGlyph(kind: .link, box: 14, color: Palette.blue), ink: ink)
            case .file:
                glyph(ClipboardGlyph(kind: .file, box: 14, color: ink.strong.opacity(0.8)), ink: ink)
            }
        }
        .frame(width: 28, height: 28)
        .task(id: imageURL) { thumbnail = await ClipboardIcon.load(imageURL, size: 56) }
    }

    private func glyph(_ glyph: ClipboardGlyph, ink: EverydayInk) -> some View {
        glyph
            .frame(width: 28, height: 28)
            .background(ink.strong.opacity(0x1A / 255), in: .rect(cornerRadius: 7))
    }
}
