import CryptoKit
import Foundation

public extension NowPlayingTrack {
    /// What the cover of this song is filed under: the player's own name for it, or the artist and album, or the
    /// artist and title for a song without an album. Nil when nothing tells one song's cover from another's.
    var artworkKey: String? {
        if let artworkID, !artworkID.isEmpty {
            return "id:\(artworkID)"
        }
        guard let artist = artist?.trimmingCharacters(in: .whitespaces), !artist.isEmpty else { return nil }
        if let album = album?.trimmingCharacters(in: .whitespaces), !album.isEmpty {
            return "album:\(artist.lowercased())|\(album.lowercased())"
        }
        return "song:\(artist.lowercased())|\(title.lowercased())"
    }
}

/// Finds the cover of a song that is not playing yet in the iTunes Search API, which needs only the artist and
/// the album (or the title) of the song.
public enum QueueArtworkSearch {
    /// Twice the size of a queue row's cover.
    public static let pixels = 120

    /// The address to ask, or nil for a song too vague to look up.
    public static func url(for track: NowPlayingTrack) -> URL? {
        guard let artist = track.artist, !artist.isEmpty else { return nil }
        let album = track.album.flatMap { $0.isEmpty ? nil : $0 }
        var components = URLComponents(string: "https://itunes.apple.com/search")
        components?.queryItems = [
            URLQueryItem(name: "term", value: "\(artist) \(album ?? track.title)"),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: album == nil ? "song" : "album"),
            URLQueryItem(name: "limit", value: "1"),
        ]
        return components?.url
    }

    private struct Result: Decodable {
        var artworkUrl100: String?
    }

    private struct Response: Decodable {
        var results: [Result]
    }

    /// The cover's address from the answer, at `pixels` square. Only Apple's own image hosts are followed.
    public static func imageURL(from data: Data, pixels: Int = pixels) -> URL? {
        guard let text = (try? JSONDecoder().decode(Response.self, from: data))?.results.first?.artworkUrl100,
              let url = URL(string: text.replacingOccurrences(of: "100x100", with: "\(pixels)x\(pixels)")),
              url.scheme == "https", let host = url.host(),
              host == "mzstatic.com" || host.hasSuffix(".mzstatic.com")
        else { return nil }
        return url
    }
}

/// Small covers on disk, one file per key, so a song is looked up once. Oldest files go first.
public struct QueueArtworkCache: Sendable {
    public let directory: URL
    public let limit: Int

    public init(directory: URL, limit: Int = 300) {
        self.directory = directory
        self.limit = limit
    }

    public func image(forKey key: String) -> Data? {
        try? Data(contentsOf: file(for: key))
    }

    public func store(_ image: Data, forKey key: String) {
        let manager = FileManager.default
        try? manager.createDirectory(at: directory, withIntermediateDirectories: true)
        try? image.write(to: file(for: key), options: .atomic)
        prune()
    }

    private func file(for key: String) -> URL {
        let digest = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appending(path: "\(digest.prefix(32)).jpg", directoryHint: .notDirectory)
    }

    private func prune() {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: keys
        ), files.count > limit else { return }
        let dated = files.map { (
            $0,
            (try? $0.resourceValues(forKeys: Set(keys)).contentModificationDate) ?? .distantPast
        ) }
        for (file, _) in dated.sorted(by: { $0.1 < $1.1 }).prefix(files.count - limit) {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
