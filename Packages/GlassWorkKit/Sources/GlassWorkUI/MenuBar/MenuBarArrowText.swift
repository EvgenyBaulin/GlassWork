import AppKit
import SwiftUI

/// Menu bar text with its marks drawn as SF Symbols: system weight, the text's own size and colour. The marks are
/// the directions (↑ ↓) and the small glyph that says what a number of Overview is.
enum MenuBarArrowText {
    static let cpuMark: Character = "\u{E000}"
    static let memoryMark: Character = "\u{E001}"
    static let graphicsMark: Character = "\u{E002}"
    static let diskMark: Character = "\u{E003}"

    private static let symbols: [Character: String] = [
        "↑": "arrow.up", "↓": "arrow.down", cpuMark: "cpu", memoryMark: "memorychip", graphicsMark: "cube",
        diskMark: "internaldrive",
    ]

    /// The same marks for a SwiftUI label, which would otherwise show them as missing characters.
    static func label(_ string: String) -> Text {
        string.reduce(Text(verbatim: "")) { result, character in
            let part = symbols[character].map { Text(Image(systemName: $0)) } ?? Text(verbatim: String(character))
            return Text("\(result)\(part)")
        }
    }

    static func attributed(_ string: String, attributes: [NSAttributedString.Key: Any]) -> NSAttributedString {
        guard string.contains(where: { symbols[$0] != nil }) else {
            return NSAttributedString(string: string, attributes: attributes)
        }
        let font = attributes[.font] as? NSFont ?? .menuBarFont(ofSize: 12)
        let color = attributes[.foregroundColor] as? NSColor ?? .labelColor
        let configuration = NSImage.SymbolConfiguration(pointSize: font.pointSize * 0.85, weight: .semibold)
            .applying(.init(paletteColors: [color]))
        let result = NSMutableAttributedString()
        for character in string {
            guard let name = symbols[character],
                  let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                      .withSymbolConfiguration(configuration)
            else {
                result.append(NSAttributedString(string: String(character), attributes: attributes))
                continue
            }
            let attachment = NSTextAttachment()
            attachment.image = image
            let size = image.size
            attachment.bounds = CGRect(
                x: 0,
                y: (font.capHeight - size.height) / 2,
                width: size.width,
                height: size.height
            )
            result.append(NSAttributedString(attachment: attachment))
        }
        return result
    }
}
