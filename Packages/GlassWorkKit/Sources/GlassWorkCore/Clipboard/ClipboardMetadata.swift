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

    /// Keeps the counts of the full text and rebuilds the rest from its first characters.
    init(summarizing full: ClipboardMetadata, text head: String, kind: ClipboardKind, appName: String?) {
        let short = ClipboardMetadata(text: head, kind: kind, appName: appName)
        characterCount = full.characterCount
        wordCount = full.wordCount
        lineCount = full.lineCount
        paths = short.paths
        title = short.title
        preview = short.preview
        linkHost = full.linkHost
        searchText = short.searchText
        searchApp = short.searchApp
    }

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
            title = String(text.replacing(/^https?:\/\//, with: "").prefix(300))
        default:
            title = String(text.drop(while: \.isNewline).prefix(while: { !$0.isNewline }).prefix(300))
        }
        preview = String(text.prefix(ClipboardEntry.summaryLimit))
        linkHost = kind == .link ? URL(string: text)?.host() : nil
        searchText = Self.normalize(text)
        searchApp = Self.normalize(appName ?? "")
    }

    static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
            .lowercased()
    }
}
