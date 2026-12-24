import Foundation
import Observation

/// The current session, and the adapter that reports it.
@MainActor
@Observable
public final class NowPlayingStore {
    /// What the adapter said, before the player filter.
    public private(set) var reported: NowPlayingSession?
    /// What every surface shows: the reported session, unless its player is filtered out.
    public var session: NowPlayingSession? {
        reported.flatMap { options.allows($0) ? $0 : nil }
    }

    public var options = NowPlayingOptions() {
        didSet {
            guard options != oldValue else { return }
            findLyrics()
            findQueueArtwork()
            changed()
        }
    }

    public private(set) var artwork: Data?
    /// Small covers of the songs coming up, by `NowPlayingTrack.artworkKey`.
    public private(set) var queueArtwork: [String: Data] = [:]
    /// False until the adapter has answered, so nothing claims "nothing playing" before it knows.
    public private(set) var hasLoaded = false
    /// macOS refused the adapter, so restarting it would not help.
    public private(set) var isUnavailable = false
    public var outputDevice: String?
    /// True while a Lyrics widget exists and online lyrics are allowed. Nothing is sent otherwise.
    public var wantsLyrics = false {
        didSet { findLyrics() }
    }

    /// True while a widget lists the songs coming up and looking up their covers online is allowed.
    public var wantsQueueArtwork = false {
        didSet { findQueueArtwork() }
    }

    /// Called when a widget would look different. Position reports alone do not count.
    @ObservationIgnored public var onChange: (() -> Void)?
    /// The same moments, for the menu bar. VLC reports every second, which must not redraw every item.
    @ObservationIgnored public var onUpdate: (() -> Void)?

    @ObservationIgnored private let makeSource: @Sendable () -> NowPlayingSource?
    @ObservationIgnored private let appName: @MainActor (String) -> String?
    /// The time an adapter exit is stamped with. Tests pass their own, so a slow machine does not change the wait.
    @ObservationIgnored private let now: @MainActor () -> Date
    @ObservationIgnored private var appNames: [String: String] = [:]
    @ObservationIgnored private var source: NowPlayingSource?
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var retryAt = Date.distantPast
    @ObservationIgnored private var keepRunningUntil = Date.distantPast
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private let lyricsFetcher: (any HTTPFetching)?
    @ObservationIgnored private let artworkCache: QueueArtworkCache?
    /// Covers asked for already, found or not: a song without one is not asked about again.
    @ObservationIgnored private var askedArtwork: Set<String> = []
    /// One request per track, whatever the answer: a song with no lyrics stays that way.
    @ObservationIgnored private var askedLyricsURL: URL?
    @ObservationIgnored private var foundLyrics: FoundLyrics?

    private static let unavailableStatus: Int32 = 3
    private static let longestRetry: TimeInterval = 300
    /// A command from a widget can arrive when nothing else needs the adapter.
    private static let commandGrace: TimeInterval = 15

    /// `appName` names an app from its bundle identifier. Browsers report a helper process otherwise.
    public init(
        makeSource: @escaping @Sendable () -> NowPlayingSource? = { nil },
        appName: @escaping @MainActor (String) -> String? = { _ in nil },
        lyricsFetcher: (any HTTPFetching)? = nil,
        artworkCache: QueueArtworkCache? = nil,
        now: @escaping @MainActor () -> Date = { Date() }
    ) {
        self.now = now
        self.makeSource = makeSource
        self.appName = appName
        self.lyricsFetcher = lyricsFetcher
        self.artworkCache = artworkCache
    }

    /// How many songs of the queue get a cover. The widgets show up to six.
    public static let queueArtworkCount = 6

    public var isRunning: Bool {
        source != nil
    }

    /// Runs with the monitor's loop: starts the adapter when something needs it and ends it when nothing does.
    public func tick(wanted: Bool, at date: Date) {
        if wanted || date < keepRunningUntil {
            start(at: date)
        } else {
            stop()
        }
    }

    /// Ends the adapter. It starts again on the next tick if it is still needed.
    ///
    /// What it last said may no longer be true by then, so that goes too. The widgets' file stays:
    /// a Mac going to sleep is no reason to redraw them.
    public func stop() {
        guard let running = source else { return }
        generation += 1
        source = nil
        running.stop()
        reported = nil
        artwork = nil
        queueArtwork = [:]
        askedArtwork = []
        hasLoaded = false
    }

    public func perform(_ command: NowPlayingCommand, at date: Date = Date()) {
        // A button must not control a player the user chose not to see.
        guard reported == nil || session != nil else { return }
        keepRunningUntil = date.addingTimeInterval(Self.commandGrace)
        start(at: date)
        source?.send(command.line)
    }

    private func start(at date: Date) {
        guard source == nil, !isUnavailable, date >= retryAt, let next = makeSource() else { return }
        generation += 1
        let current = generation
        do {
            try next.start(
                onLine: { [weak self] line in
                    Task { @MainActor in self?.receive(line, generation: current) }
                },
                onExit: { [weak self] status in
                    Task { @MainActor in
                        guard let self else { return }
                        self.exited(status, generation: current, at: self.now())
                    }
                }
            )
            source = next
        } catch {
            failed(at: date)
        }
    }

    private func receive(_ line: String, generation current: Int) {
        guard current == generation, let event = NowPlayingParser.parse(line) else { return }
        apply(event)
    }

    /// Takes one adapter line, as if it had just been printed.
    public func apply(_ event: NowPlayingEvent) {
        failures = 0
        switch event {
        case let .session(report):
            let old = session
            let oldArtworkID = reported?.artworkID
            let new = report.map(named).map(withFoundLyrics)
            reported = new
            hasLoaded = true
            findLyrics()
            findQueueArtwork()
            if new?.artworkID != oldArtworkID {
                artwork = nil
            }
            if isDifferent(old, session) {
                changed()
            }
        case let .artwork(id, data):
            if id == reported?.artworkID {
                artwork = ArtworkImage.fitted(data)
                changed()
            } else if let track = queue.first(where: { $0.artworkID == id }), let key = track.artworkKey,
                      let image = ArtworkImage.fitted(data, pixels: QueueArtworkSearch.pixels)
            {
                // The player's own cover wins over one found online.
                receivedQueueArtwork(image, forKey: key)
            }
        case .unavailable:
            isUnavailable = true
            hasLoaded = true
            changed()
        }
    }

    private var queue: ArraySlice<NowPlayingTrack> {
        session?.queue.prefix(Self.queueArtworkCount) ?? []
    }

    /// The covers of the songs coming up: from the disk, else from the iTunes Search API. Off the main actor.
    private func findQueueArtwork() {
        let keys = Set(queue.compactMap(\.artworkKey))
        if queueArtwork.keys.contains(where: { !keys.contains($0) }) {
            queueArtwork = queueArtwork.filter { keys.contains($0.key) }
        }
        guard wantsQueueArtwork, let lyricsFetcher else { return }
        for track in queue {
            guard let key = track.artworkKey, queueArtwork[key] == nil, askedArtwork.insert(key).inserted else {
                continue
            }
            let cache = artworkCache
            Task { [weak self] in
                let image = await Self.cover(of: track, key: key, cache: cache, fetcher: lyricsFetcher)
                self?.receivedQueueArtwork(image, forKey: key)
            }
        }
    }

    private nonisolated static func cover(
        of track: NowPlayingTrack,
        key: String,
        cache: QueueArtworkCache?,
        fetcher: any HTTPFetching
    ) async -> Data? {
        if let saved = cache?.image(forKey: key) {
            return saved
        }
        guard let search = QueueArtworkSearch.url(for: track),
              let answer = try? await fetcher.data(from: search),
              let address = QueueArtworkSearch.imageURL(from: answer),
              let raw = try? await fetcher.data(from: address),
              let image = ArtworkImage.fitted(raw, pixels: QueueArtworkSearch.pixels)
        else { return nil }
        cache?.store(image, forKey: key)
        return image
    }

    private func receivedQueueArtwork(_ image: Data?, forKey key: String) {
        guard let image, queue.contains(where: { $0.artworkKey == key }), queueArtwork[key] != image else { return }
        queueArtwork[key] = image
        changed()
    }

    private func findLyrics() {
        guard wantsLyrics, let lyricsFetcher, let session, session.lyrics.isEmpty,
              let url = LRCLib.url(for: session.track), url != askedLyricsURL
        else { return }
        askedLyricsURL = url
        foundLyrics = nil
        Task { [weak self] in
            let data = try? await lyricsFetcher.data(from: url)
            self?.received(data.flatMap(LRCLib.lyrics), from: url)
        }
    }

    private func received(_ lyrics: FoundLyrics?, from url: URL) {
        guard url == askedLyricsURL, let lyrics else { return }
        foundLyrics = lyrics
        reported = reported.map(withFoundLyrics)
        changed()
    }

    /// The player reports every second, and each report would otherwise wipe the lines found.
    private func withFoundLyrics(_ session: NowPlayingSession) -> NowPlayingSession {
        guard session.lyrics.isEmpty, let foundLyrics, LRCLib.url(for: session.track) == askedLyricsURL else {
            return session
        }
        var filled = session
        filled.lyrics = foundLyrics.lines
        filled.lyricStarts = foundLyrics.starts
        return filled
    }

    private func changed() {
        onChange?()
        onUpdate?()
    }

    private func named(_ session: NowPlayingSession) -> NowPlayingSession {
        guard let id = session.bundleID else { return session }
        if appNames[id] == nil {
            appNames[id] = appName(id)
        }
        var named = session
        named.appName = appNames[id] ?? session.appName
        return named
    }

    private func isDifferent(_ old: NowPlayingSession?, _ new: NowPlayingSession?) -> Bool {
        guard let old, let new else { return old != nil || new != nil }
        return new.looksDifferent(from: old)
    }

    private func exited(_ status: Int32, generation current: Int, at date: Date) {
        guard current == generation else { return }
        source = nil
        if status == Self.unavailableStatus {
            isUnavailable = true
            hasLoaded = true
        } else {
            failed(at: date)
        }
    }

    /// Waits longer after each crash, so a broken script does not spin.
    private func failed(at date: Date) {
        failures += 1
        retryAt = date.addingTimeInterval(min(5 * pow(2, Double(failures - 1)), Self.longestRetry))
    }
}

public extension NowPlayingStore {
    /// What desktop widgets show.
    var widgetData: NowPlayingWidgetData? {
        session.map {
            NowPlayingWidgetData(
                session: $0, artwork: options.showsArtwork ? artwork : nil, outputDevice: outputDevice,
                queueArtwork: options.showsArtwork ? queueArtwork : [:], display: options
            )
        }
    }
}
