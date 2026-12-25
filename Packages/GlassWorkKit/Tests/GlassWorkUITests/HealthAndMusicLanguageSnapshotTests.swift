import AppKit
import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// A colored square standing in for a cover.
@MainActor
private func cover(_ start: NSColor, _ end: NSColor) -> Data? {
    let image = NSImage(size: NSSize(width: 120, height: 120), flipped: false) { rect in
        NSGradient(starting: start, ending: end)?.draw(in: rect, angle: 45)
        return true
    }
    return image.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0) }?.representation(using: .png, properties: [:])
}

/// Mac Health and Now Playing in both languages, every size and both appearances. The language is set for the
/// drawing only, so the suites run side by side.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct HealthAndMusicLanguageSnapshotTests {
    private static let languages: [(AppLanguage, String)] = [(.russian, "ru"), (.english, "en")]

    /// Up for a day and a half, no swap in use and a snapshot a moment ahead of the clock: the figures that used
    /// to come out in the language of the process.
    static var health: WidgetSnapshot {
        var snapshot = MacHealthSnapshotTests.healthy
        snapshot.date = sampleNow.addingTimeInterval(1)
        snapshot.bootTime = sampleNow.addingTimeInterval(-(86400 + 14 * 3600))
        snapshot.memory?.swapUsed = 0
        snapshot.battery?.health = 0.86
        snapshot.battery?.cycleCount = 600
        return snapshot
    }

    static var healthAttention: WidgetSnapshot {
        var snapshot = MacHealthSnapshotTests.attention
        snapshot.battery?.health = 0.86
        snapshot.battery?.cycleCount = 600
        return snapshot
    }

    @Test(arguments: WidgetSize.allCases)
    func macHealth(size: WidgetSize) {
        for (language, code) in Self.languages {
            for dark in [true, false] {
                AppLocalization.$override.withValue(language) {
                    widgetSnapshot(
                        WidgetFace(kind: .macHealth, size: size, snapshot: Self.health, now: sampleNow),
                        size: size,
                        dark: dark,
                        named: "\(code)-\(size.rawValue)-\(dark ? "dark" : "light")"
                    )
                }
            }
        }
    }

    @Test(arguments: WidgetSize.allCases)
    func macHealthNeedsAttention(size: WidgetSize) {
        for (language, code) in Self.languages {
            for dark in [true, false] {
                AppLocalization.$override.withValue(language) {
                    widgetSnapshot(
                        WidgetFace(kind: .macHealth, size: size, snapshot: Self.healthAttention, now: sampleNow),
                        size: size,
                        dark: dark,
                        named: "\(code)-\(size.rawValue)-\(dark ? "dark" : "light")"
                    )
                }
            }
        }
    }

    static func nowPlaying(queue count: Int = 6) -> NowPlayingWidgetData {
        var session = NowPlayingSession(
            track: NowPlayingTrack(
                title: "Northern Lights",
                artist: "Paper Satellites",
                album: "Static Bloom",
                duration: 240
            ),
            isPlaying: true,
            elapsed: 168,
            elapsedAt: sampleNow
        )
        session.appName = "Music"
        session.bundleID = "com.apple.Music"
        session.canGoNext = true
        session.canGoPrevious = true
        session.canSeek = true
        session.artworkID = "cover"
        session.queue = [
            NowPlayingTrack(title: "Paper Kites", artist: "Low Tide Choir", album: "Kites", duration: 221),
            NowPlayingTrack(title: "Glass Harbour", artist: "Mira Vale", album: "Harbour", duration: 245),
            NowPlayingTrack(title: "Slow Satellites", artist: "Paper Satellites", album: "Static Bloom", duration: 192),
            NowPlayingTrack(title: "Copper Rain", artist: "The Long Weekend", album: "Rain", duration: 238),
            NowPlayingTrack(title: "Quiet Engines", artist: "Northfield", album: "Engines", duration: 262),
            NowPlayingTrack(title: "Lanterns", artist: "Ada & the Owls", album: "Lanterns", duration: 179),
        ].prefix(count).map(\.self)
        let colors: [(NSColor, NSColor)] = [
            (.systemTeal, .systemBlue), (.systemGreen, .systemYellow), (.systemOrange, .systemPink),
            (.systemPurple, .systemIndigo), (.systemRed, .systemOrange), (.systemMint, .systemCyan),
        ]
        var artwork: [String: Data] = [:]
        for (track, pair) in zip(session.queue, colors) {
            // The third song has no cover found yet: its placeholder must still look right.
            if track.title != "Slow Satellites", let key = track.artworkKey, let image = cover(pair.0, pair.1) {
                artwork[key] = image
            }
        }
        return NowPlayingWidgetData(
            session: session,
            artwork: cover(.systemOrange, .systemPink),
            outputDevice: "MacBook Pro Speakers",
            queueArtwork: artwork
        )
    }

    @Test(arguments: WidgetSize.allCases)
    func nowPlayingWithQueueCovers(size: WidgetSize) {
        var snapshot = WidgetSnapshot(date: sampleNow)
        snapshot.nowPlaying = Self.nowPlaying()
        for (language, code) in Self.languages {
            for dark in [true, false] {
                AppLocalization.$override.withValue(language) {
                    widgetSnapshot(
                        WidgetFace(kind: .nowPlaying, size: size, snapshot: snapshot, now: sampleNow),
                        size: size,
                        dark: dark,
                        named: "\(code)-\(size.rawValue)-\(dark ? "dark" : "light")"
                    )
                }
            }
        }
    }

    @Test func nowPlayingWithTwoSongsComingUp() {
        var snapshot = WidgetSnapshot(date: sampleNow)
        snapshot.nowPlaying = Self.nowPlaying(queue: 2)
        for (language, code) in Self.languages {
            AppLocalization.$override.withValue(language) {
                widgetSnapshot(
                    WidgetFace(kind: .nowPlaying, size: .large, snapshot: snapshot, now: sampleNow),
                    size: .large,
                    dark: true,
                    named: "\(code)-large-two"
                )
            }
        }
    }
}
