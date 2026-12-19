import SwiftUI

extension Text {
    /// A string whose direction marks (↑ ↓ ▲ ▼) are drawn as SF Symbols that follow the text's size and weight,
    /// as Activity Monitor and Stocks draw them. The rest of the string is plain text.
    static func arrows(_ string: String) -> Text {
        guard let index = string.firstIndex(where: { ArrowText.symbols[$0] != nil }),
              let symbol = ArrowText.symbols[string[index]] else { return Text(verbatim: string) }
        let head = String(string[..<index])
        let tail = String(string[string.index(after: index)...])
        return Text("\(head)\(Image(systemName: symbol))\(Text.arrows(tail))")
    }
}

enum ArrowText {
    static let symbols: [Character: String] = [
        "↑": "arrow.up", "↓": "arrow.down", "▲": "arrowtriangle.up.fill", "▼": "arrowtriangle.down.fill",
    ]
}
