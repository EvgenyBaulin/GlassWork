import Foundation

/// Decoding one element through its own decoder lets the array advance even when it is invalid.
struct ClipboardLossyValue<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: Decoder) throws {
        value = try? Value(from: decoder)
    }
}

struct ClipboardIndex: Codable {
    struct Item: Codable {
        let id: UUID
        let isPinned: Bool
    }

    let version: Int
    let entries: [Item]
    let legacyImages: Set<String>?
    let skippedCount: Int

    private enum CodingKeys: String, CodingKey {
        case version, entries, legacyImages
    }

    init(entries: [Item], legacyImages: Set<String>) {
        version = 1
        self.entries = entries
        self.legacyImages = legacyImages
        skippedCount = 0
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = try values.decode(Int.self, forKey: .version)
        let rows = try values.decode([ClipboardLossyValue<Item>].self, forKey: .entries)
        entries = rows.compactMap(\.value)
        skippedCount = rows.count - entries.count
        legacyImages = try values.decodeIfPresent(Set<String>.self, forKey: .legacyImages)
    }
}

struct ClipboardLegacyHistory: Decodable {
    let entries: [ClipboardEntry]
    let skippedCount: Int

    private enum CodingKeys: String, CodingKey { case entries }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let rows = try values.decode([ClipboardLossyValue<ClipboardEntry>].self, forKey: .entries)
        var seen = Set<UUID>()
        entries = rows.compactMap(\.value).filter { seen.insert($0.id).inserted }
        skippedCount = rows.count - entries.count
    }
}

/// Just the text of a payload file, so pasting and searching do not decode the rest.
struct ClipboardPayloadText: Decodable {
    let text: String
}
