import GlassWorkCore
import SwiftUI

/// A glyph file, its size at the reference square, that square, and where the drawing's centre sits against the
/// square's centre.
struct ClipboardGlyphSpec {
    let name: String
    let width: CGFloat
    let height: CGFloat
    let reference: CGFloat
    var shift = CGSize.zero
}

/// The small icons of the Clipboard section, exported from the design. Each file is the drawn part of a glyph, so it is
/// placed by the centre of that part inside the glyph's square.
struct ClipboardGlyph: View {
    enum Kind {
        case text, link, file, pin, search, clock, module

        var spec: ClipboardGlyphSpec {
            switch self {
            case .text: ClipboardGlyphSpec(name: "ClipboardText", width: 9.33333, height: 10.5, reference: 14)
            case .link: ClipboardGlyphSpec(name: "ClipboardLink", width: 10.3606, height: 10.3606, reference: 14)
            case .file:
                ClipboardGlyphSpec(
                    name: "ClipboardFile", width: 8.75, height: 12.25, reference: 14,
                    shift: CGSize(width: 0.2917, height: 0)
                )
            case .pin: ClipboardGlyphSpec(name: "ClipboardPin", width: 8.1667, height: 11.6667, reference: 14)
            case .search: ClipboardGlyphSpec(name: "ClipboardSearch", width: 10.5, height: 10.5, reference: 14)
            case .clock: ClipboardGlyphSpec(name: "ClipboardClock", width: 10, height: 10, reference: 12)
            case .module:
                ClipboardGlyphSpec(
                    name: "ClipboardGlyph", width: 10.6667, height: 13.6667, reference: 16,
                    shift: CGSize(width: 0, height: -0.1667)
                )
            }
        }
    }

    let kind: Kind
    let box: CGFloat
    var color: Color = .primary

    var body: some View {
        let spec = kind.spec
        let scale = box / spec.reference
        Image(spec.name, bundle: .module)
            .renderingMode(.template)
            .resizable()
            .frame(width: spec.width * scale, height: spec.height * scale)
            .foregroundStyle(color)
            .offset(x: spec.shift.width * scale, y: spec.shift.height * scale)
            .frame(width: box, height: box)
    }
}

/// The square at the start of a row: the picture, the colour or a glyph of the type.
struct ClipboardTile: View {
    let entry: ClipboardEntry
    let imageURL: URL?
    var isSelected = false
    @State private var thumbnail: CGImage?

    var body: some View {
        content
            .frame(width: 28, height: 28)
            .clipShape(.rect(cornerRadius: 6))
            .task(id: imageURL) { thumbnail = await ClipboardIcon.load(imageURL, size: 56) }
    }

    @ViewBuilder
    private var content: some View {
        switch entry.kind {
        case .image:
            if let thumbnail {
                Image(decorative: thumbnail, scale: 1).resizable().scaledToFill()
            } else {
                ClipboardCard.pictureFallback
            }
        case .color:
            (Color(hexText: entry.text) ?? .clear)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.white.opacity(0x33 / 255), lineWidth: 1))
        case .text:
            glyph(.text, opacity: 0.85)
        case .link:
            glyph(.link, opacity: 1)
        case .file:
            glyph(.file, opacity: 0.85)
        }
    }

    private func glyph(_ kind: ClipboardGlyph.Kind, opacity: Double) -> some View {
        ClipboardGlyph(kind: kind, box: 14, color: isSelected ? .white : .primary)
            .opacity(opacity)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(isSelected ? Color.white.opacity(0x33 / 255) : SetupStyle.control)
    }
}

/// What the Clipboard section says about the chosen entry: the content, what it is, where it came from and what to do
/// with it. It sits to the right of the list.
struct ClipboardCard: View {
    let entry: ClipboardEntry
    let imageURL: URL?
    let now: Date
    let canPaste: Bool
    let onUse: (Bool) -> Void
    let onPin: () -> Void
    let onDelete: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone
    @Environment(\.calendar) private var calendar
    @State private var image: CGImage?

    /// The picture of an image that cannot be read, in the colours of the design.
    static var pictureFallback: some View {
        LinearGradient(
            colors: [
                Color(red: 0x2E / 255, green: 0x3A / 255, blue: 0x8C / 255),
                Color(red: 0x6B / 255, green: 0x5B / 255, blue: 0xB5 / 255),
                Color(red: 0xC9 / 255, green: 0xA2 / 255, blue: 0xD4 / 255),
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    private static let previewLines = 5

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            preview
            VStack(alignment: .leading, spacing: 2) {
                Text(heading).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Text(detail).font(.system(size: 11)).foregroundStyle(SetupStyle.note).lineLimit(1)
            }
            Rectangle().fill(SetupStyle.control).frame(height: 1)
            if let app = entry.appName {
                VStack(alignment: .leading, spacing: 1) {
                    (Text(loc("Copied from") + " ").foregroundStyle(.primary.opacity(0.6))
                        + Text(app).fontWeight(.medium))
                        .lineLimit(1)
                }
                .font(.system(size: 11))
            }
            HStack(spacing: 6) {
                ClipboardGlyph(kind: .clock, box: 12).opacity(0.55)
                Text(when).font(.system(size: 11)).foregroundStyle(SetupStyle.note)
            }
            actions
        }
        .padding(12)
        .frame(maxWidth: 300, alignment: .leading)
        .background {
            // The shadow belongs to the glass only: on the card it would blur the text through the fill.
            RoundedRectangle(cornerRadius: 16)
                .fill(glassFill)
                .shadow(color: .black.opacity(0x47 / 255), radius: 7, y: 10)
        }
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(glassStroke, lineWidth: 1))
        .task(id: imageURL) { image = await ClipboardIcon.load(imageURL, size: 520) }
    }

    private var glassFill: Color {
        scheme == .dark
            ? Color(red: 0x1C / 255, green: 0x1A / 255, blue: 0x2A / 255).opacity(0x8C / 255)
            : Color.white.opacity(0.62)
    }

    private var glassStroke: Color {
        scheme == .dark ? Color.white.opacity(0x1F / 255) : Color.black.opacity(0.1)
    }

    // MARK: Content

    @ViewBuilder
    private var preview: some View {
        switch entry.kind {
        case .image: picture
        case .color: swatch
        case .text, .link: words(entry.text, lines: entry.text.components(separatedBy: .newlines).count)
        case .file: words(entry.paths.joined(separator: "\n"), lines: entry.paths.count)
        }
    }

    private func words(_ text: String, lines: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(text)
                .font(.system(size: 12))
                .lineSpacing(2.68)
                .lineLimit(Self.previewLines)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            if lines > Self.previewLines {
                Text(loc("+ \(lines - Self.previewLines) more lines"))
                    .font(.system(size: 10))
                    .foregroundStyle(.primary.opacity(0.35))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0x0F / 255), in: .rect(cornerRadius: 10))
    }

    private var picture: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
            } else {
                Self.pictureFallback.frame(height: 120)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: 170)
        .clipShape(.rect(cornerRadius: 10))
    }

    private var swatch: some View {
        (Color(hexText: entry.text) ?? .clear)
            .frame(maxWidth: .infinity)
            .frame(height: 96)
            .clipShape(.rect(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0x33 / 255), lineWidth: 1))
    }

    // MARK: Facts

    private var heading: String {
        switch entry.kind {
        case .text: loc("Text · \(entry.text.count) characters")
        case .link: loc("Link")
        case .image: loc("Image · \(entry.title)")
        case .file: fileHeading
        case .color: loc("Colour")
        }
    }

    private var fileHeading: String {
        entry.paths.count > 1 ? loc("\(entry.paths.count) files") : loc("File")
    }

    private var detail: String {
        switch entry.kind {
        case .text:
            let words = entry.text.split(whereSeparator: \.isWhitespace).count
            let lines = entry.text.components(separatedBy: .newlines).count
            let wordCount = CountedText.choose(words, singular: loc("1 word"), plural: loc("\(words) words"))
            let lineCount = CountedText.choose(lines, singular: loc("1 line"), plural: loc("\(lines) lines"))
            return wordCount + " · " + lineCount
        case .link: return URL(string: entry.text)?.host() ?? entry.title
        case .image: return Format.bytes(Double(entry.byteCount), style: .precise)
        case .file: return entry.title
        case .color: return entry.text.uppercased()
        }
    }

    /// "Today, 09:37": the day in words when there is one, then the time.
    private var when: String {
        var calendar = calendar
        calendar.timeZone = timeZone
        let time = formatted(.omitted, time: .shortened)
        if calendar.isDate(entry.date, inSameDayAs: now) {
            return loc("Today") + ", " + time
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(entry.date, inSameDayAs: yesterday)
        {
            return loc("Yesterday") + ", " + time
        }
        return formatted(.abbreviated, time: .omitted) + ", " + time
    }

    private func formatted(_ date: Date.FormatStyle.DateStyle, time: Date.FormatStyle.TimeStyle) -> String {
        entry.date.formatted(Date.FormatStyle(date: date, time: time, locale: locale, timeZone: timeZone))
    }

    // MARK: Actions

    private var actions: some View {
        HStack(spacing: 8) {
            cardButton(canPaste ? loc("Paste") : loc("Copy"), fill: SetupStyle.selection, text: .white) {
                onUse(NSEvent.modifierFlags.contains(.option))
            }
            Button(action: onPin) {
                Image(systemName: entry.isPinned ? "pin.slash" : "pin")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(entry.isPinned ? Palette.orange : .primary)
                    .frame(width: 32, height: 28)
                    .background(SetupStyle.control, in: .rect(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .help(entry.isPinned ? loc("Unpin") : loc("Pin"))
            .accessibilityLabel(entry.isPinned ? loc("Unpin") : loc("Pin"))
            Spacer(minLength: 0)
            cardButton(loc("Delete"), fill: SetupStyle.control, text: Palette.red, action: onDelete)
        }
    }

    private func cardButton(_ title: String, fill: Color, text: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(text)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(fill, in: .rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }
}
