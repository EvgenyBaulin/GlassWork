import AppKit
import GlassWorkCore
import SwiftUI

/// A player the settings can name.
struct MediaPlayerChoice: Identifiable, Equatable {
    var id: String
    var name: String

    /// The common players, the one playing now and whatever was chosen before.
    @MainActor
    static func offered(current: String?, chosen: [String]) -> [MediaPlayerChoice] {
        let common = [
            "com.apple.Music", "com.spotify.client", "com.apple.podcasts", "com.apple.Safari",
            "com.google.Chrome", "org.videolan.vlc",
        ]
        var seen = Set<String>()
        return (common + [current].compactMap(\.self) + chosen)
            .filter { !$0.isEmpty && seen.insert($0).inserted }
            .compactMap { id in
                // A common player that is not installed is left out, unless the user chose it before.
                let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
                guard url != nil || id == current || chosen.contains(id) else { return nil }
                return MediaPlayerChoice(id: id, name: KeepAwakeApp(bundleID: id).name)
            }
    }
}

public struct NowPlayingSettingsSection: View {
    private let store: SettingsStore
    private let player: NowPlayingStore?

    public init(store: SettingsStore, player: NowPlayingStore? = nil) {
        self.store = store
        self.player = player
    }

    public var body: some View {
        let values = store.settings.module(.nowPlaying)?.options ?? [:]
        let chosen = NowPlayingOptions(options: values)
        NowPlayingSettingsContent(
            values: Binding(
                get: { store.settings.module(.nowPlaying)?.options ?? [:] },
                set: { value in store.update { $0.update(.nowPlaying) { $0.options = value } } }
            ),
            players: MediaPlayerChoice.offered(
                current: player?.reported?.bundleID,
                chosen: chosen.excludedPlayers + [chosen.onlyPlayer]
            )
        )
    }
}

/// What the menu bar, the panel, the Island and the media widgets show.
struct NowPlayingSettingsContent: View {
    @Binding var values: [String: String]
    var players: [MediaPlayerChoice] = []
    @State var showsAdvanced = false

    private var options: NowPlayingOptions { NowPlayingOptions(options: values) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsGroup(loc("What to show")) {
                toggle(loc("Cover"), \.showsArtwork)
                SettingsDivider()
                toggle(loc("Player name"), \.showsSource)
                SettingsDivider()
                toggle(loc("Album"), \.showsAlbum)
                SettingsDivider()
                toggle(loc("Progress"), \.showsProgress)
                SettingsDivider()
                SettingsRow(loc("Time on the right")) {
                    SettingsPopUp(
                        [(true, loc("Remaining time")), (false, loc("Track length"))],
                        selection: binding(\.showsRemaining)
                    )
                }
            }
            SettingsGroup(loc("Data")) {
                SettingsRow(loc("Show music from"), caption: loc("macOS reports one player at a time")) {
                    SettingsPopUp(
                        [("", loc("Any player"))] + players.map { ($0.id, $0.name) },
                        selection: binding(\.onlyPlayer)
                    )
                }
                if options.onlyPlayer.isEmpty {
                    ForEach(players) { player in
                        SettingsDivider()
                        SettingsToggleRow(player.name, isOn: Binding(
                            get: { !options.excludedPlayers.contains(player.id) },
                            set: { isOn in
                                change {
                                    $0.excludedPlayers.removeAll { $0 == player.id }
                                    if !isOn { $0.excludedPlayers.append(player.id) }
                                }
                            }
                        ))
                    }
                }
                SettingsDivider()
                SettingsToggleRow(
                    loc("Find lyrics online"),
                    caption: loc("For the Lyrics widget. Sends the song, artist and album to lrclib.net."),
                    isOn: flag(ModuleOption.onlineLyrics)
                )
            }
            SettingsGroup(loc("Appearance")) {
                SettingsRow(loc("Text size")) {
                    SettingsPopUp([
                        (NowPlayingTextSize.small, loc("Small")), (.standard, loc("Standard")), (.large, loc("Large")),
                    ], selection: binding(\.textSize))
                }
                SettingsDivider()
                SettingsRow(loc("Max width"), caption: loc("Menu bar only")) {
                    Slider(value: maxWidth, in: 80 ... 400, step: 10).frame(width: 180)
                    Text(loc("\(Int(maxWidth.wrappedValue)) pt")).monospacedDigit().foregroundStyle(.secondary)
                }
                SettingsDivider()
                SettingsToggleRow(
                    loc("Hide when nothing is playing"), caption: loc("Menu bar only"),
                    isOn: flag(ModuleOption.hideWhenIdle)
                )
                SettingsDivider()
                SettingsToggleRow(
                    loc("Hide while paused"), caption: loc("Menu bar only"), isOn: binding(\.hidesPausedItem)
                )
            }
            SettingsGroup(loc("Advanced")) {
                DisclosureGroup(loc("Advanced"), isExpanded: $showsAdvanced) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(loc("A filtered-out player is treated as if nothing were playing."))
                            .font(.caption).foregroundStyle(.secondary)
                        Button(loc("Restore player defaults")) {
                            var result = NowPlayingOptions.resetting(values)
                            result[ModuleOption.maxWidth] = String(Int(ModuleOption.defaultMaxWidth))
                            result[ModuleOption.hideWhenIdle] = "true"
                            result[ModuleOption.onlineLyrics] = "true"
                            values = result
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
                }.padding(.vertical, 8)
            }
        }
    }

    private var maxWidth: Binding<Double> {
        Binding(
            get: { values[ModuleOption.maxWidth].flatMap(Double.init) ?? ModuleOption.defaultMaxWidth },
            set: { values[ModuleOption.maxWidth] = String(Int($0)) }
        )
    }

    /// The module's older switches are on unless stored as off.
    private func flag(_ key: String) -> Binding<Bool> {
        Binding(get: { values[key] != "false" }, set: { values[key] = String($0) })
    }

    private func change(_ edit: (inout NowPlayingOptions) -> Void) {
        var result = options
        edit(&result)
        values.merge(result.values) { _, new in new }
    }

    private func binding<Value>(_ path: WritableKeyPath<NowPlayingOptions, Value>) -> Binding<Value> {
        Binding(get: { options[keyPath: path] }, set: { value in change { $0[keyPath: path] = value } })
    }

    private func toggle(_ title: String, _ path: WritableKeyPath<NowPlayingOptions, Bool>) -> some View {
        SettingsToggleRow(title, isOn: binding(path))
    }
}
