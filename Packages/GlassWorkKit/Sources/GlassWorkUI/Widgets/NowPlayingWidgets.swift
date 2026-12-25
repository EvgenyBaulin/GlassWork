import GlassWorkCore
import SwiftUI

private let musicURL = URL(string: "music://")

/// Cover, track, progress and controls. S shows the track, each size up adds to it.
struct NowPlayingWidget: View {
    let size: WidgetSize
    let data: NowPlayingWidgetData?
    let now: Date
    /// True in WidgetKit, where the system moves the progress.
    let isSystemTimed: Bool
    @Environment(\.nowPlayingButton) private var maker
    @Environment(\.widgetSlack) private var slack

    /// Two queue rows in the design, never fewer: a widget with less room shrinks the player above them instead.
    /// Each row is about 40 pt with its gap, and a widget with more room shows another.
    static func queueRows(slack: WidgetSlack) -> Int {
        min(max(slack.rows(base: 2, pitch: 40), 2), 6)
    }

    var body: some View {
        if let data {
            switch size {
            case .small: small(data)
            case .medium: medium(data)
            case .large: large(data, queueRows: Self.queueRows(slack: slack))
            case .extraLarge: extraLarge(data)
            }
        } else {
            NotPlayingFace(size: size)
        }
    }

    private var show: NowPlayingOptions { data?.display ?? NowPlayingOptions() }

    private func labels(
        _ data: NowPlayingWidgetData, titleSize: CGFloat = 15, titleLines: Int = 1, album: Bool = true
    ) -> some View {
        TrackLabels(
            track: data.session.track, titleSize: titleSize, titleLines: titleLines,
            showsAlbum: album && show.showsAlbum, scale: show.textSize.scale
        )
    }

    @ViewBuilder
    private func bar(_ data: NowPlayingWidgetData, showsTimes: Bool = true) -> some View {
        if show.showsProgress {
            PlaybackBar(
                session: data.session, now: now, isSystemTimed: isSystemTimed, showsTimes: showsTimes,
                showsRemaining: show.showsRemaining
            )
        }
    }

    @ViewBuilder
    private func art(_ data: NowPlayingWidgetData, size: CGFloat) -> some View {
        if show.showsArtwork {
            ArtworkTile(data: data.artwork, size: size)
        }
    }

    private func small(_ data: NowPlayingWidgetData) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                art(data, size: 78)
                Spacer()
                ModuleIcon(.nowPlaying, size: 20)
            }
            Spacer(minLength: 6)
            labels(data, titleSize: 13, album: false)
            Spacer(minLength: 6)
            HStack(spacing: 8) {
                bar(data, showsTimes: false)
                Spacer(minLength: 0)
                maker.button(.toggle, label: TransportGlyph(
                    symbol: data.session.isPlaying ? "pause.fill" : "play.fill",
                    size: 12
                ))
            }
        }
    }

    private func medium(_ data: NowPlayingWidgetData) -> some View {
        HStack(spacing: 14) {
            art(data, size: 138)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    labels(data)
                    Spacer(minLength: 4)
                    ModuleIcon(.nowPlaying, size: 20)
                }
                Spacer(minLength: 4)
                bar(data)
                TransportRow(session: data.session, size: 14, spacing: 14).padding(.top, 4)
            }
        }
    }

    private func large(_ data: NowPlayingWidgetData, queueRows: Int) -> some View {
        let hasQueue = !data.session.queue.isEmpty
        let rows = hasQueue ? data.session.queue.prefix(queueRows) : []
        // A smaller desktop widget keeps two songs coming up by shrinking the cover and the gaps above them.
        let tight = slack.height < -20
        // Without a cover or a queue the track takes the free height instead of leaving the lower half empty.
        let isTextOnly = !show.showsArtwork && !hasQueue
        return VStack(alignment: .leading, spacing: tight ? 6 : 10) {
            MediaHeader(title: loc("Now Playing"), source: show.showsSource ? data.session.shownSourceName : nil)
            if isTextOnly {
                Spacer(minLength: 0)
            }
            HStack(spacing: 14) {
                art(data, size: hasQueue ? (tight ? (slack.height < -60 ? 48 : 64) : 96) : 150)
                labels(data, titleSize: isTextOnly ? 30 : 17, titleLines: isTextOnly ? 3 : 2)
                Spacer(minLength: 0)
            }
            if isTextOnly {
                Spacer(minLength: 0)
            }
            bar(data)
            TransportRow(session: data.session)
            if !rows.isEmpty {
                Divider()
                Text(loc("Up Next").uppercased())
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                ForEach(Array(rows.enumerated()), id: \.offset) { _, track in
                    QueueRow(track: track, artwork: data.queueArtwork[track.artworkKey ?? ""])
                }
            }
            if !isTextOnly {
                Spacer(minLength: 0)
            }
        }
    }

    private func extraLarge(_ data: NowPlayingWidgetData) -> some View {
        HStack(spacing: 18) {
            player(data).frame(maxWidth: .infinity)
            Divider()
            queue(data).frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    /// The cover of the extra large widget gives up room when the desktop widget is lower than the design.
    private var cover: CGFloat {
        max(120, min(180, 180 + slack.height))
    }

    private func player(_ data: NowPlayingWidgetData) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            MediaHeader(title: loc("Now Playing"))
            HStack(alignment: .top, spacing: 14) {
                art(data, size: cover)
                VStack(alignment: .leading, spacing: 0) {
                    labels(data, titleSize: 20, titleLines: 3)
                    Spacer(minLength: 4)
                    if show.showsSource, let source = data.session.shownSourceName {
                        HStack(spacing: 6) {
                            ModuleIcon(.nowPlaying, size: 18)
                            Text(source).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                .frame(height: cover, alignment: .topLeading)
            }
            bar(data)
            TransportRow(session: data.session)
            Spacer(minLength: 0)
            if let device = data.outputDevice {
                Label(device, systemImage: "hifispeaker")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
    }

    private func queue(_ data: NowPlayingWidgetData) -> some View {
        let tracks = data.session.queue.prefix(min(max(6 + Int(((slack.height + 4) / 42).rounded(.down)), 2), 6))
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(loc("Up Next").uppercased())
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !tracks.isEmpty {
                    Text(summary(tracks)).font(.system(size: 11)).foregroundStyle(.tertiary)
                }
            }
            if tracks.isEmpty {
                Spacer()
                Text(emptyQueue(data))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                Spacer()
            } else {
                ForEach(Array(tracks.enumerated()), id: \.offset) { _, track in
                    QueueRow(track: track, artwork: data.queueArtwork[track.artworkKey ?? ""])
                }
                Spacer(minLength: 0)
            }
            if show.showsAlbum, let album = data.session.track.album {
                Text(loc("Playing from \(album)")).font(.system(size: 11)).foregroundStyle(.tertiary).lineLimit(1)
            }
        }
    }

    private func summary(_ tracks: ArraySlice<NowPlayingTrack>) -> String {
        let minutes = Int(tracks.compactMap(\.duration).reduce(0, +) / 60)
        let count = tracks.count
        return minutes > 0 ? "\(loc("\(count) songs")) · \(loc("\(minutes) min"))" : loc("\(count) songs")
    }

    private func emptyQueue(_ data: NowPlayingWidgetData) -> String {
        guard let source = data.session.shownSourceName else { return loc("This player does not share its queue.") }
        return loc("\(source) does not share its queue.")
    }
}

/// Shown when no app is playing. A click opens Music.
private struct NotPlayingFace: View {
    let size: WidgetSize

    var body: some View {
        switch size {
        case .small:
            optionalLink {
                VStack(alignment: .leading, spacing: 0) {
                    ArtworkTile(data: nil, size: 78)
                    Spacer(minLength: 6)
                    Text(loc("Not playing")).font(.system(size: 13, weight: .semibold))
                    Text(loc("Click to open Music")).font(.system(size: 11)).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
            }
        case .medium, .large, .extraLarge:
            HStack(spacing: 14) {
                ArtworkTile(data: nil, size: 138)
                VStack(alignment: .leading, spacing: 6) {
                    Text(loc("Not playing")).font(.system(size: 15, weight: .semibold))
                    Text(loc("Start something in Music, Spotify or any player and it shows up here."))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    optionalLink {
                        Text(loc("Open Music"))
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(.quaternary, in: Capsule())
                    }
                }
            }
            .frame(maxHeight: .infinity, alignment: size == .medium ? .top : .center)
        }
    }

    @ViewBuilder
    private func optionalLink(@ViewBuilder _ label: () -> some View) -> some View {
        if let musicURL {
            Link(destination: musicURL, label: label).buttonStyle(.plain)
        } else {
            label()
        }
    }
}

/// The current line of a song. The players that share lyrics give no timing, so the line is an estimate.
struct LyricsWidget: View {
    let size: WidgetSize
    let data: NowPlayingWidgetData?
    let now: Date
    let isSystemTimed: Bool

    var body: some View {
        if let data {
            if data.session.lyrics.isEmpty {
                NoLyricsFace(size: size, data: data)
            } else {
                lyrics(data)
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                MediaHeader(title: loc("Lyrics"), symbol: "quote.bubble")
                Spacer()
                Text(loc("Not playing")).font(.system(size: 15, weight: .semibold))
                Text(loc("Lyrics appear here when the player shares them."))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
    }

    private func current(_ data: NowPlayingWidgetData) -> Int {
        let session = data.session
        if let line = LyricsTiming.lineIndex(starts: session.lyricStarts, position: session.position(at: now)) {
            return line
        }
        return LyricsTiming.lineIndex(in: session.lyrics, progress: session.progress(at: now) ?? 0) ?? 0
    }

    @ViewBuilder
    private func lyrics(_ data: NowPlayingWidgetData) -> some View {
        switch size {
        case .small: small(data)
        case .medium: medium(data)
        case .large: large(data)
        case .extraLarge: extraLarge(data)
        }
    }

    private func small(_ data: NowPlayingWidgetData) -> some View {
        let lines = data.session.lyrics
        let index = current(data)
        return VStack(alignment: .leading, spacing: 6) {
            MediaHeader(title: loc("Lyrics"), symbol: "quote.bubble")
            Text(lines[index]).font(.system(size: 17 * scale, weight: .bold)).lineLimit(3)
            if index + 1 < lines.count {
                Text(lines[index + 1]).font(.system(size: 13 * scale)).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
            Text(data.session.track.title).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    private func medium(_ data: NowPlayingWidgetData) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            trackHeader(data)
            Spacer(minLength: 0)
            LyricLines(
                lines: data.session.lyrics,
                current: current(data),
                before: 1,
                after: 1,
                size: 13 * scale,
                currentSize: 16 * scale
            )
            Spacer(minLength: 0)
            bar(data, showsTimes: false)
        }
    }

    private func large(_ data: NowPlayingWidgetData) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            trackHeader(data)
            Spacer(minLength: 0)
            LyricLines(
                lines: data.session.lyrics,
                current: current(data),
                before: 2,
                after: 4,
                size: 14 * scale,
                currentSize: 18 * scale
            )
            Spacer(minLength: 0)
            bar(data)
        }
    }

    private func extraLarge(_ data: NowPlayingWidgetData) -> some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                MediaHeader(title: loc("Lyrics"), symbol: "quote.bubble")
                HStack(alignment: .top, spacing: 14) {
                    art(data, size: 150)
                    labels(data, titleSize: 17, titleLines: 3)
                }
                bar(data)
                TransportRow(session: data.session)
                Spacer(minLength: 0)
                Text(data.session.lyricStarts.isEmpty ? loc("Lyrics from the player") : loc("Lyrics from LRCLIB"))
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity)
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                LyricLines(
                    lines: data.session.lyrics,
                    current: current(data),
                    before: 2,
                    after: 5,
                    size: 15 * scale,
                    currentSize: 19 * scale
                )
                Spacer(minLength: 0)
                Text(
                    data.session.lyricStarts
                        .isEmpty ? loc("Line follows playback (estimated)") : loc("Line follows playback")
                )
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var show: NowPlayingOptions { data?.display ?? NowPlayingOptions() }
    private var scale: Double { show.textSize.scale }

    private func labels(
        _ data: NowPlayingWidgetData, titleSize: CGFloat, titleLines: Int = 1, album: Bool = true
    ) -> some View {
        TrackLabels(
            track: data.session.track, titleSize: titleSize, titleLines: titleLines,
            showsAlbum: album && show.showsAlbum, scale: scale
        )
    }

    @ViewBuilder
    private func bar(_ data: NowPlayingWidgetData, showsTimes: Bool = true) -> some View {
        if show.showsProgress {
            PlaybackBar(
                session: data.session, now: now, isSystemTimed: isSystemTimed, showsTimes: showsTimes,
                showsRemaining: show.showsRemaining
            )
        }
    }

    @ViewBuilder
    private func art(_ data: NowPlayingWidgetData, size: CGFloat) -> some View {
        if show.showsArtwork {
            ArtworkTile(data: data.artwork, size: size)
        }
    }

    private func trackHeader(_ data: NowPlayingWidgetData) -> some View {
        HStack(spacing: 10) {
            if show.showsArtwork {
                ArtworkTile(data: data.artwork, size: 30, radius: 6)
            }
            labels(data, titleSize: 13, album: false)
            Spacer(minLength: 4)
            Image(systemName: "quote.bubble").font(.system(size: 12)).foregroundStyle(Palette.pink)
        }
    }
}

/// The lines around the current one, which stands out with a pink mark.
private struct LyricLines: View {
    let lines: [String]
    let current: Int
    let before: Int
    let after: Int
    let size: CGFloat
    let currentSize: CGFloat

    var body: some View {
        let first = max(current - before, 0)
        let last = min(current + after, lines.count - 1)
        VStack(alignment: .leading, spacing: size * 0.65) {
            ForEach(first ... last, id: \.self) { index in
                if index == current {
                    HStack(spacing: 7) {
                        Capsule().fill(Palette.pink).frame(width: 3, height: currentSize + 4)
                        Text(lines[index]).font(.system(size: currentSize, weight: .bold)).lineLimit(2)
                    }
                } else {
                    Text(lines[index])
                        .font(.system(size: size, weight: .medium))
                        .foregroundStyle(index < current ? .tertiary : .secondary)
                        .lineLimit(1)
                }
            }
        }
    }
}

private struct NoLyricsFace: View {
    let size: WidgetSize
    let data: NowPlayingWidgetData

    var body: some View {
        if size == .small {
            VStack(alignment: .leading, spacing: 4) {
                MediaHeader(title: loc("Lyrics"), symbol: "quote.bubble")
                Spacer(minLength: 0)
                Image(systemName: "quote.closing").font(.system(size: 22)).foregroundStyle(.tertiary)
                Text(loc("No lyrics")).font(.system(size: 15, weight: .semibold))
                Text(loc("for \(data.session.track.title)"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    if data.display?.showsArtwork ?? true {
                        ArtworkTile(data: data.artwork, size: 30, radius: 6)
                    }
                    TrackLabels(track: data.session.track, titleSize: 13, showsAlbum: false)
                    Spacer(minLength: 4)
                }
                Spacer(minLength: 0)
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "quote.closing").font(.system(size: 26)).foregroundStyle(.tertiary)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(loc("No lyrics for this song")).font(.system(size: 15, weight: .semibold))
                        Text(loc("Lyrics appear here when the player shares them."))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}
