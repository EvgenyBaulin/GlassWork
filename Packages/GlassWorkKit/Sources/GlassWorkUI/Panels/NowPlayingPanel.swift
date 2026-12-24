import GlassWorkCore
import SwiftUI

/// The current track with its cover, a seek bar and transport controls.
struct NowPlayingPanel: View {
    let store: NowPlayingStore
    /// Set by tests to freeze the clock.
    var fixedNow: Date?
    @Environment(\.panelActions) private var actions
    @Environment(\.colorScheme) private var scheme
    @Environment(\.windowIsVisible) private var isVisible

    /// Buttons that send the command to the player.
    private var maker: NowPlayingButtonMaker {
        NowPlayingButtonMaker { command in store.perform(command) }
    }

    var body: some View {
        PanelFrame(
            module: .nowPlaying,
            subtitle: store.options.showsSource ? store.session?.sourceName ?? "" : "",
            footerTitle: footerTitle,
            footerAction: footerAction
        ) {
            if let session = store.session {
                track(session)
            } else {
                empty
            }
        }
    }

    private var footerTitle: String? {
        store.session?.sourceName.map { loc("Open \($0)") }
    }

    private var footerAction: (() -> Void)? {
        guard let id = store.session?.bundleID else { return nil }
        return { actions.openApp(id) }
    }

    private func track(_ session: NowPlayingSession) -> some View {
        let ink = EverydayInk(scheme: scheme)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                if store.options.showsArtwork {
                    ArtworkTile(data: store.artwork, size: 76, radius: 10)
                }
                VStack(alignment: .leading, spacing: 0) {
                    let scale = store.options.textSize.scale
                    Text(session.track.title)
                        .font(.system(size: 15 * scale, weight: .semibold))
                        .foregroundStyle(ink.strong)
                    if let artist = session.track.artist {
                        Text(artist).font(.system(size: 12 * scale)).foregroundStyle(ink.normal).padding(.top, 4)
                    }
                    if store.options.showsAlbum, let album = session.track.album {
                        Text(album).font(.system(size: 11 * scale)).foregroundStyle(ink.faint).padding(.top, 3)
                    }
                }
                .lineLimit(1)
                .padding(.top, 6)
                Spacer(minLength: 0)
            }
            if store.options.showsProgress {
                progress(session).padding(.top, 13)
            }
            transport(session).padding(.top, 12)
        }
    }

    /// Back and forward around a round play or pause button, as drawn in the design.
    private func transport(_ session: NowPlayingSession) -> some View {
        let ink = EverydayInk(scheme: scheme)
        return HStack(spacing: 29) {
            skip(.previous, name: "NowPlayingPrevious", shift: -0.4167, isEnabled: session.canGoPrevious, ink: ink)
            maker.button(
                .toggle,
                label: Group {
                    if session.isPlaying {
                        EverydayGlyph(name: "NowPlayingPause", width: 11.6667, height: 15, box: 20, color: ink.strong)
                    } else {
                        EverydayGlyph(
                            name: "TimersPlay", width: 12.5, height: 15, box: 20, shift: CGSize(width: 1.25, height: 0),
                            color: ink.strong
                        )
                    }
                }
                .frame(width: 42, height: 42)
                .background(ink.strong.opacity(0.14), in: Circle())
                .contentShape(Circle())
            )
            skip(.next, name: "NowPlayingNext", shift: 0.4167, isEnabled: session.canGoNext, ink: ink)
        }
        .frame(maxWidth: .infinity)
    }

    private func skip(
        _ command: NowPlayingCommand, name: String, shift: CGFloat, isEnabled: Bool, ink: EverydayInk
    ) -> some View {
        maker.button(
            command,
            label: EverydayGlyph(
                name: name, width: 15.8333, height: 13.3333, box: 20, shift: CGSize(width: shift, height: 0),
                color: ink.strong
            )
            .contentShape(.rect)
        )
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.35)
    }

    /// Ticks only while the track plays and the panel is open.
    @ViewBuilder
    private func progress(_ session: NowPlayingSession) -> some View {
        if let fixedNow {
            scrubber(session, now: fixedNow)
        } else if session.isPlaying {
            TimelineView(VisibleTimelineSchedule(isVisible: isVisible)) { context in
                scrubber(session, now: context.date)
            }
        } else {
            scrubber(session, now: Date())
        }
    }

    private func scrubber(_ session: NowPlayingSession, now: Date) -> some View {
        PlaybackScrubber(
            session: session, now: now, style: .panel, showsRemaining: store.options.showsRemaining, seek: seek
        )
    }

    private func seek(_ position: TimeInterval) {
        store.perform(.seek(position))
    }

    @ViewBuilder
    private var empty: some View {
        if store.hasLoaded {
            VStack(spacing: 8) {
                Image(systemName: "music.note")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(.tertiary)
                Text(store.isUnavailable ? loc("macOS did not answer") : loc("Nothing playing"))
                    .font(.system(size: 14, weight: .semibold))
                Text(
                    store.isUnavailable
                        ? loc("This version of macOS does not let GlassWork see what is playing.")
                        : loc("Start music or a podcast in any app.")
                )
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
        } else {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.vertical, 40)
        }
    }
}

/// The track position: hovering reads a time, and clicking or dragging moves there when the player allows it.
struct PlaybackScrubber: View {
    /// The island's larger times, or the panel's as its design draws them.
    enum Style { case standard, panel }

    let session: NowPlayingSession
    let now: Date
    var style = Style.standard
    var showsRemaining = true
    let seek: (TimeInterval) -> Void
    @State private var hover: Double?
    @State private var dragged: Double?
    @Environment(\.colorScheme) private var scheme

    /// `initialHover` starts it as if the cursor were there, for tests of the hover state.
    init(
        session: NowPlayingSession,
        now: Date,
        style: Style = .standard,
        initialHover: Double? = nil,
        showsRemaining: Bool = true,
        seek: @escaping (TimeInterval) -> Void
    ) {
        self.session = session
        self.now = now
        self.style = style
        self.showsRemaining = showsRemaining
        self.seek = seek
        _hover = State(initialValue: initialHover)
    }

    var body: some View {
        if let duration = session.track.duration {
            let isPanel = style == .panel
            VStack(spacing: isPanel ? 3 : 4) {
                track(duration).frame(height: isPanel ? 10 : 14)
                HStack {
                    Text(PlaybackTime.text(shownPosition(duration)))
                    Spacer()
                    Text(
                        showsRemaining
                            ? PlaybackTime.remaining(duration - shownPosition(duration)) : PlaybackTime.text(duration)
                    )
                }
                .font(.system(size: isPanel ? 10 : 11, weight: isPanel ? .regular : .medium))
                .monospacedDigit()
                .foregroundStyle(
                    isPanel ? AnyShapeStyle(EverydayInk(scheme: scheme).caption) :
                        AnyShapeStyle(.secondary)
                )
            }
        }
    }

    private func shownPosition(_ duration: TimeInterval) -> TimeInterval {
        dragged.map { $0 * duration } ?? session.position(at: now)
    }

    private func track(_ duration: TimeInterval) -> some View {
        GeometryReader { geometry in
            let share = shownPosition(duration) / duration
            let isActive = hover != nil || dragged != nil
            ZStack(alignment: .leading) {
                ThinBar(value: share, tint: Palette.pink)
                if session.canSeek {
                    Circle()
                        .fill(.white)
                        .shadow(radius: 1)
                        .frame(width: 10, height: 10)
                        .offset(x: geometry.size.width * share - 5)
                        .opacity(isActive || session.isPlaying ? 1 : 0.6)
                }
            }
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .onContinuousHover { phase in
                switch phase {
                case let .active(point): hover = fraction(point.x, geometry)
                case .ended: hover = nil
                }
            }
            .gesture(drag(duration, geometry))
            .overlay(alignment: .topLeading) { readout(duration, geometry) }
            .animation(.easeOut(duration: 0.15), value: hover == nil)
        }
    }

    private func fraction(_ x: CGFloat, _ geometry: GeometryProxy) -> Double {
        min(max(x / max(geometry.size.width, 1), 0), 1)
    }

    private func drag(_ duration: TimeInterval, _ geometry: GeometryProxy) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if session.canSeek {
                    dragged = fraction(value.location.x, geometry)
                }
            }
            .onEnded { value in
                guard session.canSeek else { return }
                dragged = nil
                seek(fraction(value.location.x, geometry) * duration)
            }
    }

    @ViewBuilder
    private func readout(_ duration: TimeInterval, _ geometry: GeometryProxy) -> some View {
        if let hover {
            let row = ChartTooltip.Row(
                id: "position",
                title: loc("Position"),
                value: PlaybackTime.text(hover * duration),
                color: Palette.pink
            )
            ChartTooltip(rows: [row])
                .fixedSize()
                .offset(x: min(max(geometry.size.width * hover - 50, 0), max(geometry.size.width - 110, 0)), y: -32)
                .allowsHitTesting(false)
        }
    }
}
