import Foundation

public struct DockerImage: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let repository: String
    public let tag: String
    public let sizeBytes: Int64?
}

public struct DockerVolume: Codable, Sendable, Equatable, Identifiable {
    public let name: String
    public let driver: String

    public var id: String { name }
}

public struct DockerInventory: Codable, Sendable, Equatable {
    /// Nil means the command failed; an empty array means Docker has none.
    public let images: [DockerImage]?
    public let volumes: [DockerVolume]?

    /// Images with several tags count once. This is their listed size, including shared layers.
    public var totalImageBytes: Int64? {
        guard let images, images.allSatisfy({ $0.sizeBytes != nil }) else { return nil }
        return images.compactMap(\.sizeBytes).reduce(0, +)
    }
}

public extension DockerParser {
    static func images(_ text: String) -> [DockerImage] {
        let decoder = JSONDecoder()
        var seen = Set<String>()
        return text.split(whereSeparator: \.isNewline).compactMap { line in
            guard let row = try? decoder.decode(DockerImageLine.self, from: Data(line.utf8)),
                  !row.id.isEmpty, seen.insert(row.id).inserted
            else { return nil }
            return DockerImage(id: row.id, repository: row.repository, tag: row.tag, sizeBytes: imageBytes(row.size))
        }
    }

    static func volumes(_ text: String) -> [DockerVolume] {
        let decoder = JSONDecoder()
        var seen = Set<String>()
        return text.split(whereSeparator: \.isNewline).compactMap { line in
            guard let row = try? decoder.decode(DockerVolumeLine.self, from: Data(line.utf8)),
                  !row.name.isEmpty, seen.insert(row.name).inserted
            else { return nil }
            return DockerVolume(name: row.name, driver: row.driver)
        }
    }

    /// Docker's human-readable sizes use decimal units, rather than binary disk units.
    static func imageBytes(_ text: String) -> Int64? {
        let value = text.trimmingCharacters(in: .whitespaces)
        let number = value.prefix { $0.isNumber || $0 == "." }
        let unit = value.dropFirst(number.count).trimmingCharacters(in: .whitespaces)
        let units: [String: Double] = ["B": 1, "kB": 1e3, "MB": 1e6, "GB": 1e9, "TB": 1e12, "PB": 1e15]
        guard let amount = Double(number), let multiplier = units[unit] else { return nil }
        let bytes = amount * multiplier
        guard bytes.isFinite, bytes >= 0, bytes < Double(Int64.max) else { return nil }
        return Int64(bytes.rounded())
    }
}

private struct DockerImageLine: Decodable {
    let id: String
    let repository: String
    let tag: String
    let size: String

    enum CodingKeys: String, CodingKey {
        case id = "ID", repository = "Repository", tag = "Tag", size = "Size"
    }
}

private struct DockerVolumeLine: Decodable {
    let name: String
    let driver: String

    enum CodingKeys: String, CodingKey {
        case name = "Name", driver = "Driver"
    }
}
