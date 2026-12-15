# GlassWork

A Liquid Glass companion for macOS: live menu bar modules, desktop widgets and a widget-friendly Dock in one app.

> Status: early development. See the roadmap below.

## Download

Get the [latest release](https://github.com/EvgenyBaulin/GlassWork/releases/latest) for macOS 26.0 or later.
Release builds are signed with Developer ID and notarized by Apple.
Download the DMG and its `.sha256` file into the same folder, then verify the checksum there:

```sh
shasum -a 256 -c GlassWork-*.dmg.sha256
```

Release builds do not include network protection yet.

## What it does

- **Menu bar.** Small live items for the processor, memory, disk, network, battery, GPU, temperatures and fans,
  plus developer modules (coding-assistant usage limits, Git, dev servers, containers, ping, VPN, Wi-Fi, uptime)
  and everyday ones (calendar, world clocks, timers, keep awake, now playing, notes, to-dos, weather, exchange
  rates and more). Each item can show a symbol, a figure, a graph, both, or a label, and keeps a fixed width.
- **Desktop widgets.** Native WidgetKit widgets in small, medium, large and extra large sizes, with sample data
  and a short description in the macOS widget gallery.
- **Dock.** A Dock replacement on any edge of the screen, with live widgets beside your apps, folders, stacks,
  Downloads and presets. It is off until you turn it on.
- **Main window.** What every app uses right now and over the last week, with helpers counted in. Apps can be
  quit from there, the Hub, the CPU and Memory panels, the Dock and a palette on ⌃⌥Q.
- **Window Tiles.** Keyboard shortcuts that send the front window to a half, a third, a quarter or another
  display. Off until you turn it on, and it needs Accessibility.

Everything is read locally from this Mac. Nothing is logged or uploaded; network access is limited to the
modules that need it (ping, endpoints, GitHub through your own `gh`, weather, exchange rates, and song lyrics
from lrclib.net for the Lyrics widget, which you can turn off). The Photo Frame, On This Day and Birthdays widgets
stay off until you turn them on in Settings; only then does the app read that folder, Photos or Contacts.

## Requirements

- macOS 26 or later
- Xcode 26 or later, [XcodeGen](https://github.com/yonaskolb/XcodeGen), SwiftLint and SwiftFormat:
  `brew install xcodegen swiftlint swiftformat`

## Build

```sh
echo 'DEVELOPMENT_TEAM = YOURTEAMID' > Config/Local.xcconfig   # any Apple ID team, free works
make install      # release build into /Applications and launch
make help         # all commands
```

`make build-unsigned` builds without signing; widgets need a signed build to appear in the widget gallery.

Network protection (a system network filter that pauses traffic when your public IP is in a country you did not
allow) needs a paid Apple Developer team, which can sign the Network Extension entitlements. Add
`GW_NETGUARD = YES` to `Config/Local.xcconfig` to build with it; without it the feature is left out.

## Project layout

| Path | What |
|---|---|
| `App/` | The GlassWork app: menu bar items, settings, Dock |
| `Widgets/` | WidgetKit extension (sandboxed, reads shared snapshots) |
| `Helper/` | Optional privileged daemon that changes fan speed |
| `NetGuardFilter/` | Network filter system extension for network protection (needs `GW_NETGUARD = YES`) |
| `Packages/GlassWorkKit/` | `GlassWorkCore` (collectors, models, storage), `GlassWorkUI` (shared views) and `NetGuardCore` (network protection logic shared with the filter) |
| `Config/` | Build settings; `Local.xcconfig` holds your signing team and is not committed |
| `scripts/` | Helper scripts, including the optional background auto-update |

Architecture notes: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Roadmap

1. Foundation and system menu bar modules
2. Developer modules
3. Everyday modules, weather and exchange rates
4. WidgetKit widgets
5. Dock

## License

MIT, see [LICENSE](LICENSE).
