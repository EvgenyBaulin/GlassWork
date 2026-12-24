import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct MediaClipboardAwakeSnapshotTests {
    nonisolated static let features = ["media", "clipboard", "awake"]

    private var players: [MediaPlayerChoice] {
        [
            MediaPlayerChoice(id: "com.apple.Music", name: "Music"),
            MediaPlayerChoice(id: "com.google.Chrome", name: "Google Chrome"),
        ]
    }

    @ViewBuilder
    private func content(_ feature: String) -> some View {
        switch feature {
        case "media":
            NowPlayingSettingsContent(
                values: .constant(["npShowAlbum": "false", "npExcluded": "com.google.Chrome", "npTextSize": "large"]),
                players: players, showsAdvanced: true
            )
        case "clipboard":
            ClipboardSettingsContent(
                settings: .constant(clipboard),
                excluded: [KeepAwakeApp(id: "com.apple.Passwords", name: "Passwords")],
                isAccessibilityTrusted: false, showsAdvanced: true
            )
        default:
            VStack(alignment: .leading, spacing: 14) {
                KeepAwakeScheduleSettings(options: .constant(["scheduleTo": "20"]))
                KeepAwakeAdvancedSettings(
                    options: .constant(["ignoredBuildTools": "rust", "downloadFolders": "/Volumes/Media"]),
                    isExpanded: .constant(true)
                )
                SettingsGroup(loc("Options")) {
                    KeepAwakeLengthSettings(options: .constant(["presets": "30,90,180"]))
                }
            }
        }
    }

    private var clipboard: ClipboardSettings {
        var settings = ClipboardSettings()
        settings.pasteOnClick = true
        settings.setSaves(.image, false)
        settings.imageByteLimit = 2_000_000
        settings.kindRules["text"] = ClipboardKindRule(retentionDays: 7, limit: 50)
        return settings
    }

    func settings(_ feature: String, dark: Bool, russian: Bool) {
        AppLocalization.$override.withValue(russian ? .russian : .english) {
            let view = content(feature)
                .padding(24)
                .frame(width: 720, alignment: .top)
                .background {
                    ZStack {
                        SetupWallpaper(angle: 135.80693)
                        MainChrome.windowFill
                    }
                }
                .environment(\.locale, Locale(identifier: russian ? "ru_RU" : "en_US"))
            snapshotPanel(view, name: "\(feature)-\(russian ? "ru" : "en")", dark: dark, testName: "settings")
        }
    }

    private var playing: WidgetSnapshot {
        var session = NowPlayingSession(
            track: NowPlayingTrack(title: "Midnight City", artist: "M83", album: "Hurry Up", duration: 244),
            isPlaying: true, elapsed: 61, elapsedAt: sampleNow
        )
        session.appName = "Music"
        session.canGoNext = true
        session.canGoPrevious = true
        var display = NowPlayingOptions()
        display.showsArtwork = false
        display.showsAlbum = false
        display.showsRemaining = false
        display.textSize = .large
        var snapshot = DataSamples.weather
        snapshot.nowPlaying = NowPlayingWidgetData(session: session, display: display)
        return snapshot
    }

    @Test(arguments: features, [true, false])
    func englishSettings(feature: String, dark: Bool) { settings(feature, dark: dark, russian: false) }

    @Test(arguments: [WidgetSize.medium, .large], [true, false])
    func widgets(size: WidgetSize, dark: Bool) {
        AppLocalization.$override.withValue(.english) {
            widgetSnapshot(
                WidgetFace(kind: .nowPlaying, size: size, snapshot: playing, now: sampleNow, showsSeconds: true)
                    .environment(\.locale, Locale(identifier: "en_US")),
                size: size, dark: dark, named: "media-\(size.rawValue)-\(dark ? "dark" : "light")"
            )
        }
    }
}

@MainActor
@Suite(
    .serialized,
    .enabled(if: AppLocalization.available.contains("ru")),
    .enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil)
)
struct MediaClipboardAwakeRussianSnapshotTests {
    @Test(arguments: MediaClipboardAwakeSnapshotTests.features, [true, false])
    func settings(feature: String, dark: Bool) {
        MediaClipboardAwakeSnapshotTests().settings(feature, dark: dark, russian: true)
    }
}
