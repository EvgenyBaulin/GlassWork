import Foundation

/// Prepared once, so rendering and searching never need to scan the original text.
public struct ClipboardMetadata: Codable, Sendable, Equatable {
    public let characterCount: Int
    public let wordCount: Int
    public let lineCount: Int
    public let paths: [String]
    public let title: String
    public let preview: String
    public let linkHost: String?
    let searchText: String
    let searchApp: String

    init(text: String, kind: ClipboardKind, appName: String?) {
        characterCount = text.count
        var words = 0
        var insideWord = false
        for character in text {
            if character.isWhitespace {
                insideWord = false
            } else if !insideWord {
                words += 1
                insideWord = true
            }
        }
        wordCount = words
        lineCount = 1 + text.unicodeScalars.count(where: { CharacterSet.newlines.contains($0) })
        paths = kind == .file ? text.components(separatedBy: "\n") : []
        switch kind {
        case .file:
            let name = paths.first.map { ($0 as NSString).lastPathComponent } ?? ""
            title = paths.count > 1 ? "\(name) +\(paths.count - 1)" : name
        case .link:
            title = String(text.replacing(/^https?:\/\//, with: "").prefix(512))
        default:
            title = String(text.drop(while: \.isNewline).prefix(while: { !$0.isNewline }).prefix(512))
        }
        preview = String(text.prefix(4096))
        linkHost = kind == .link ? URL(string: text)?.host() : nil
        searchText = Self.normalize(text)
        searchApp = Self.normalize(appName ?? "")
    }

    static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
            .lowercased()
    }
}
