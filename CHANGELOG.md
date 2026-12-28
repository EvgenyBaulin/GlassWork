# Changelog

All notable changes to GlassWork are documented here.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.0.0] - 2026-12-29

### Added

- Network protection: an optional network filter with domain rules, checked patterns and country lanes.
- Dock widgets for QR codes, passwords, text tools, shortcuts, a calculator, emoji, a dictionary, unit conversion, GitHub, endpoints, simulators and timestamps.
- A watchdog that gives the system Dock back right after an unexpected quit.
- Mac Health runs real checks and draws memory pressure; Screen Time splits its bars by app; Network shows a mirrored graph and today's totals.
- Temperature history in the Temperature widget, seven days of reviews in Reviews, images and volumes in Containers, averaging in Top Apps.
- Commands keep the full output of each last run; endpoint checks pause while the Mac is offline.
- New app folders from Dock setup; the background rebuild can be switched on and started from Settings.
- A banner and a Permissions row when macOS hides the app's menu bar items.
- The extra large Network widget lists the apps using the network now, with their speed and share.
- A Photo Frame widget for the Dock, showing the desktop widget's photos.
- A Mirror widget for the Dock: the camera runs only while its card is open.
- Hidden Bar: hidden menu bar items open in a second bar under the menu bar, can be clicked there and moved between the menu bar, the Hidden Bar and Always hidden.
- Battery charge management: a charge limit with sailing, heat protection, Top Up and Discharge, and the reason a plugged-in Mac is not charging, including macOS holding the charge to finish later.
- An Island page in Settings: which events the island reacts to, how long they stay and what it keeps.
- A Show in Dock switch: GlassWork keeps running from the menu bar without its Dock icon.
- A Keep Awake panel in the menu bar: a switch, quick and custom lengths (or until a time), and turning on by itself while charging, while AI agents work, during builds, downloads, chosen apps or a schedule.
- Drag a window by its title bar to the island and drop it on a layout to place it; a Windows section on the Island settings page.
- Overview lists every app that is using the processor, busiest first, with a period picker from 1 minute to 24 hours.
- Network protection and update settings in detail: allowed countries, sites and lists, pausing, and update sources.
- A first-run guide, a Permissions page in plain words and honest loading and empty states everywhere.
- Updates from GitHub releases inside the app, checked daily and installed when you agree.

### Changed

- Widgets, panels, the Dock, the island and the main window size themselves from the screen and the room they are given.
- Hidden menu bar items use one arrow: the menu bar's own mark shows them, the separator's double chevron hides them.
- Settings: one Updates section, Fans laid out like the other tabs; Window Tiles and Clipboard fill a wide window.
- The unfinished Unlock section is hidden.
- Menu bar panels follow the design more closely; memory is shown in binary units.
- The Permissions page updates by itself and can ask macOS again when a grant made for an earlier build no longer applies.
- Hiding menu bar icons is marked beta while it is being improved; it is off for everyone (also after updating) until it leaves beta, and can be turned on by hand.
- Plain wording across the app: one name for each thing, no jargon in everyday screens, expert options moved under Advanced.
- The compact island keeps a build's icon and time visible and shows how long a meeting has left.
- Network protection stays off until the first allowed country is added.

### Fixed

- Hiding menu bar items works on macOS 27: the separator takes exactly the room left of it.
- Up Next and other widgets no longer overflow at the sizes macOS gives them.
- Plural word and line counts in Clipboard; the magnified size slider is off while magnification is off.
- Show All Windows in the Dock's app menu opens App Exposé, as the system Dock does.
- Timestamps reject impossible dates and offsets.
- The Battery panel reads health on macOS 27 and says "Not charging" instead of "Calculating…" on the adapter.
- The island costs less CPU on every pointer move.

## [0.1.0] - 2026-12-15

### Added

- Live menu bar modules for CPU, memory, disk, network, battery, GPU, temperatures and fans, with interactive graphs and alerts.
- Everyday tools including calendars, reminders, world clocks, timers, Keep Awake, notes, to-dos, weather and exchange rates.
- Developer modules for Git repositories, GitHub activity, containers, development servers, endpoints and AI Usage limits.
- Desktop widgets in four sizes, with live data and controls for music, timers and other modules.
- A customizable Dock with app folders, file stacks, Downloads, Trash, live widgets and scheduled presets.
- A notch island for downloads, music, timers, volume, brightness and other events, plus a Shelf for dropped files.
- An Overview and Apps window for current resource use and history, quick app quitting, and settings in the main window.
- Window Tiles shortcuts, text capture from a selected screen area, fan curves, permission controls and settings backup with undo and redo.

### Fixed

- Panels close reliably when switching apps or pressing Escape, and Dock magnification stays smooth.
- Timers and Keep Awake continue while monitoring is paused.
- Running two copies of an app no longer causes a crash.
- Album artwork and module icons remain visible on tinted and transparent desktops.
- AI Usage keeps its last known values when an update has no data.
- Counter changes no longer appear in settings undo and redo.

### Changed

- Release downloads use less disk space.
