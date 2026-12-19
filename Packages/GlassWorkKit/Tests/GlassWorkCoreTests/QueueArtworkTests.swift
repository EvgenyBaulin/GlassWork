import CoreGraphics
import Foundation
@testable import GlassWorkCore
import ImageIO
import Testing

private func jpeg(side: Int = 300) throws -> Data {
    let context = try #require(CGContext(
        data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))
    context.setFillColor(CGColor(red: 0.9, green: 0.3, blue: 0.4, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: side, height: side))
    let image = try #require(context.makeImage())
    let output = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(output, "public.jpeg" as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    return output as Data
}

struct QueueArtworkKeyTests {
    @Test func thePlayersOwnNameWins() {
        let track = NowPlayingTrack(title: "T", artist: "A", album: "B", artworkID: "x1")
        #expect(track.artworkKey == "id:x1")
    }

    @Test func theAlbumSharesOneCoverAcrossItsSongs() {
        let first = NowPlayingTrack(title: "One", artist: " Mira Vale ", album: "Glass")
        let second = NowPlayingTrack(title: "Two", artist: "mira vale", album: "GLASS")
        #expect(first.artworkKey != nil)
        #expect(first.artworkKey == second.artworkKey)
    }

    @Test func aSongWithoutAnAlbumIsKeyedByItsTitle() {
        #expect(NowPlayingTrack(title: "One", artist: "A").artworkKey != NowPlayingTrack(title: "Two", artist: "A")
            .artworkKey)
    }

    @Test func nothingToTellItByIsNoKey() {
        #expect(NowPlayingTrack(title: "Stream").artworkKey == nil)
        #expect(NowPlayingTrack(title: "Stream", artist: "").artworkKey == nil)
    }
}

struct QueueArtworkSearchTests {
    @Test func asksForTheAlbumWhenThereIsOne() throws {
        let track = NowPlayingTrack(title: "Paper Kites", artist: "Low Tide Choir", album: "Static Bloom")
        let url = try #require(QueueArtworkSearch.url(for: track))
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(url.host() == "itunes.apple.com")
        #expect(items.first { $0.name == "term" }?.value == "Low Tide Choir Static Bloom")
        #expect(items.first { $0.name == "entity" }?.value == "album")
        #expect(items.first { $0.name == "limit" }?.value == "1")
    }

    @Test func asksForTheSongWhenThereIsNoAlbum() throws {
        let url = try #require(QueueArtworkSearch.url(for: NowPlayingTrack(title: "Single", artist: "Someone")))
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(items.first { $0.name == "entity" }?.value == "song")
        #expect(items.first { $0.name == "term" }?.value == "Someone Single")
    }

    @Test func aSongWithoutAnArtistIsNotLookedUp() {
        #expect(QueueArtworkSearch.url(for: NowPlayingTrack(title: "Stream")) == nil)
    }

    @Test func theCoverComesInTheSizeAsked() throws {
        let json = """
        {"resultCount":1,"results":[{"artworkUrl100":"https://is1-ssl.mzstatic.com/image/thumb/a/100x100bb.jpg"}]}
        """
        let url = try #require(QueueArtworkSearch.imageURL(from: Data(json.utf8), pixels: 120))
        #expect(url.absoluteString == "https://is1-ssl.mzstatic.com/image/thumb/a/120x120bb.jpg")
    }

    @Test func onlyAppleImageHostsAreFollowed() {
        let other = #"{"results":[{"artworkUrl100":"https://example.com/100x100.jpg"}]}"#
        let plain = #"{"results":[{"artworkUrl100":"http://is1-ssl.mzstatic.com/100x100.jpg"}]}"#
        #expect(QueueArtworkSearch.imageURL(from: Data(other.utf8)) == nil)
        #expect(QueueArtworkSearch.imageURL(from: Data(plain.utf8)) == nil)
    }

    @Test func noResultsNoCover() {
        #expect(QueueArtworkSearch.imageURL(from: Data(#"{"resultCount":0,"results":[]}"#.utf8)) == nil)
        #expect(QueueArtworkSearch.imageURL(from: Data("nope".utf8)) == nil)
    }
}

struct QueueArtworkCacheTests {
    private func cache(limit: Int = 300) -> QueueArtworkCache {
        QueueArtworkCache(
            directory: FileManager.default.temporaryDirectory
                .appending(path: "GlassWorkTests-\(UUID().uuidString)", directoryHint: .isDirectory),
            limit: limit
        )
    }

    @Test func aCoverIsKeptByItsKey() {
        let cache = cache()
        #expect(cache.image(forKey: "album:a|b") == nil)
        cache.store(Data([1, 2]), forKey: "album:a|b")
        #expect(cache.image(forKey: "album:a|b") == Data([1, 2]))
        #expect(cache.image(forKey: "album:a|c") == nil)
    }

    @Test func theOldestCoversGoFirst() throws {
        let cache = cache(limit: 2)
        for (index, key) in ["a", "b", "c"].enumerated() {
            cache.store(Data([UInt8(index)]), forKey: key)
            let file = try #require(FileManager.default.contentsOfDirectory(
                at: cache.directory, includingPropertiesForKeys: nil
            ).first { (try? Data(contentsOf: $0)) == Data([UInt8(index)]) })
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSince1970: Double(index) * 100)], ofItemAtPath: file.path
            )
        }
        cache.store(Data([9]), forKey: "d")
        #expect(cache.image(forKey: "a") == nil)
        #expect(cache.image(forKey: "d") == Data([9]))
    }
}

/// Answers the search and the image, and counts what it was asked.
private final class CoverFetcher: HTTPFetching, @unchecked Sendable {
    // @unchecked: `urls` is guarded by `lock`, the replies are immutable.
    private let lock = NSLock()
    private var urls: [URL] = []
    private let image: Data

    init(image: Data) {
        self.image = image
    }

    var requests: [URL] {
        lock.withLock { urls }
    }

    func data(from url: URL) async throws -> Data {
        lock.withLock { urls.append(url) }
        if url.host() == "itunes.apple.com" {
            return Data(#"{"results":[{"artworkUrl100":"https://is1-ssl.mzstatic.com/x/100x100bb.jpg"}]}"#.utf8)
        }
        return image
    }
}

@MainActor
struct QueueArtworkStoreTests {
    private func session(queue: [NowPlayingTrack]) -> NowPlayingSession {
        var session = NowPlayingSession(
            track: NowPlayingTrack(title: "Now", artist: "A", album: "Now"),
            isPlaying: true
        )
        session.queue = queue
        return session
    }

    private let queue = [
        NowPlayingTrack(title: "One", artist: "Mira Vale", album: "Glass"),
        NowPlayingTrack(title: "Two", artist: "Mira Vale", album: "Glass"),
        NowPlayingTrack(title: "Three", artist: "Northfield", album: "Engines"),
    ]

    private func settle(until done: () -> Bool) async {
        for _ in 0 ..< 400 where !done() {
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(1))
        }
    }

    @Test func coversAreLookedUpOncePerAlbumAndBecomeWidgetData() async throws {
        let fetcher = try CoverFetcher(image: jpeg())
        let store = NowPlayingStore(lyricsFetcher: fetcher)
        store.wantsQueueArtwork = true
        store.apply(.session(session(queue: queue)))
        await settle { store.queueArtwork.count == 2 }
        #expect(store.queueArtwork.count == 2)
        let searches = fetcher.requests.filter { $0.host() == "itunes.apple.com" }
        #expect(searches.count == 2)
        let cover = try #require(store.widgetData?.queueArtwork[queue[0].artworkKey ?? ""])
        let source = try #require(CGImageSourceCreateWithData(cover as CFData, nil))
        let size = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect((size[kCGImagePropertyPixelWidth] as? Int ?? 0) <= QueueArtworkSearch.pixels)
    }

    @Test func nothingIsSentUnlessAWidgetWantsIt() async throws {
        let fetcher = try CoverFetcher(image: jpeg())
        let store = NowPlayingStore(lyricsFetcher: fetcher)
        store.apply(.session(session(queue: queue)))
        await settle { !fetcher.requests.isEmpty }
        #expect(fetcher.requests.isEmpty)
    }

    @Test func aSavedCoverNeedsNoRequest() async throws {
        let cache = QueueArtworkCache(
            directory: FileManager.default.temporaryDirectory
                .appending(path: "GlassWorkTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        )
        let saved = try jpeg(side: 100)
        try cache.store(saved, forKey: #require(queue[0].artworkKey))
        let fetcher = try CoverFetcher(image: jpeg())
        let store = NowPlayingStore(lyricsFetcher: fetcher, artworkCache: cache)
        store.wantsQueueArtwork = true
        store.apply(.session(session(queue: [queue[0]])))
        await settle { store.queueArtwork.count == 1 }
        #expect(try store.queueArtwork[#require(queue[0].artworkKey)] == saved)
        #expect(fetcher.requests.isEmpty)
    }

    @Test func theCoverTheListenedPlayerSendsWins() throws {
        let tracks = [NowPlayingTrack(title: "One", artist: "A", album: "B", artworkID: "q1")]
        let store = NowPlayingStore()
        store.apply(.session(session(queue: tracks)))
        try store.apply(.artwork(id: "q1", data: jpeg()))
        #expect(store.queueArtwork["id:q1"] != nil)
    }

    @Test func coversOfSongsNoLongerComingUpGo() throws {
        let store = NowPlayingStore()
        let tracks = [NowPlayingTrack(title: "One", artist: "A", album: "B", artworkID: "q1")]
        store.apply(.session(session(queue: tracks)))
        try store.apply(.artwork(id: "q1", data: jpeg()))
        store.apply(.session(session(queue: [])))
        #expect(store.queueArtwork.isEmpty)
    }

    @Test func aCoverForNoOneInTheQueueIsIgnored() throws {
        let store = NowPlayingStore()
        store.apply(.session(session(queue: [])))
        try store.apply(.artwork(id: "stranger", data: jpeg()))
        #expect(store.queueArtwork.isEmpty)
    }
}

struct QueueArtworkSnapshotsTests {
    private func store() -> SnapshotStore {
        SnapshotStore(
            directory: FileManager.default.temporaryDirectory
                .appending(path: "GlassWorkTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        )
    }

    private var session: NowPlayingSession {
        var session = NowPlayingSession(track: NowPlayingTrack(title: "T"), isPlaying: true)
        session.queue = [NowPlayingTrack(title: "Next", artist: "A", album: "B")]
        return session
    }

    @Test func queueCoversReachTheWidget() throws {
        let snapshots = NowPlayingSnapshots(store: store())
        let data = NowPlayingWidgetData(session: session, queueArtwork: ["album:a|b": Data([7, 7])])
        try snapshots.write(data)
        #expect(snapshots.read()?.queueArtwork == ["album:a|b": Data([7, 7])])
    }

    @Test func coversThatWentAreGoneFromTheWidgetToo() throws {
        let snapshots = NowPlayingSnapshots(store: store())
        try snapshots.write(NowPlayingWidgetData(session: session, queueArtwork: ["album:a|b": Data([7])]))
        try snapshots.write(NowPlayingWidgetData(session: session))
        #expect(snapshots.read()?.queueArtwork == [:])
    }

    @Test func dataSavedBeforeCoversExistedStillReads() throws {
        let old = """
        {"session":{"track":{"title":"T"},"isPlaying":true,"elapsed":0,"elapsedAt":0,"canGoNext":false,
        "canGoPrevious":false,"canSeek":false,"queue":[],"lyrics":[],"lyricStarts":[]}}
        """
        let data = try JSONDecoder().decode(NowPlayingWidgetData.self, from: Data(old.utf8))
        #expect(data.queueArtwork.isEmpty)
    }

    @Test func theParserKeepsAQueueSongsArtworkID() {
        let line = """
        {"event":"state","isActive":true,"title":"T","queue":[{"title":"Next","artist":"A","artworkID":"zz"}]}
        """
        guard case let .session(session?) = NowPlayingParser.parse(line) else {
            Issue.record("no session")
            return
        }
        #expect(session.queue.first?.artworkID == "zz")
    }
}
