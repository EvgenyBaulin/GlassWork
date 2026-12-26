import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// Pixel snapshots depend on the exact macOS and Xcode version, so they run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct HiddenBarSnapshotTests {
    private struct Sample {
        var name: String
        var app: String
        var bundle: String
        var symbol: String
        var x: Double
        var identifier: String?
    }

    private static let samples: [Sample] = [
        Sample(name: "Zoom", app: "zoom.us", bundle: "us.zoom.xos", symbol: "video", x: 640),
        Sample(name: "Dropbox", app: "Dropbox", bundle: "com.getdropbox.dropbox", symbol: "shippingbox", x: 670),
        Sample(name: "Wi-Fi", app: "Control Center", bundle: "com.apple.controlcenter", symbol: "wifi", x: 900),
        Sample(
            name: "Bluetooth",
            app: "Control Center",
            bundle: "com.apple.controlcenter",
            symbol: "wave.3.right",
            x: 930
        ),
        Sample(
            name: "Sound",
            app: "Control Center",
            bundle: "com.apple.controlcenter",
            symbol: "speaker.wave.2",
            x: 960
        ),
        Sample(name: "Notes", app: "Notes", bundle: "com.apple.Notes", symbol: "note.text", x: 990),
        Sample(name: "Slack", app: "Slack", bundle: "com.tinyspeck.slackmacgap", symbol: "number", x: 1020),
        Sample(name: "CPU", app: "GlassWork", bundle: "io.github.evgenybaulin.GlassWork", symbol: "cpu", x: 1200),
        Sample(
            name: "Battery",
            app: "Control Center",
            bundle: "com.apple.controlcenter",
            symbol: "battery.75",
            x: 1240
        ),
        Sample(
            name: "Clock",
            app: "Control Center",
            bundle: "com.apple.controlcenter",
            symbol: "clock",
            x: 1400,
            identifier: "com.apple.menuextra.clock"
        ),
        Sample(
            name: "Control Center",
            app: "Control Center",
            bundle: "com.apple.controlcenter",
            symbol: "switch.2",
            x: 1370,
            identifier: "com.apple.menuextra.controlcenter"
        ),
    ]

    private static func items() -> [HiddenBarItem] {
        let entries = samples.enumerated().map { index, sample in
            var entry = MenuBarEntry(
                pid: sample.bundle.hasPrefix("io.github") ? 1 : Int32(10 + index),
                index: 0,
                appName: sample.app,
                title: sample.name,
                minX: sample.x,
                width: 26
            )
            entry.height = 24
            entry.bundleID = sample.bundle
            entry.identifier = sample.identifier
            return entry
        }
        return HiddenBarItems.items(entries, separatorMaxX: 1180, alwaysHiddenMaxX: 700, ownPID: 1)
    }

    private static func symbol(for item: HiddenBarItem) -> String {
        samples.first { $0.name == item.name }?.symbol ?? "questionmark"
    }

    /// Stands in for a capture of the item: its glyph, as the menu bar draws it, at the bar's height.
    private static func picture(_ symbol: String, dark: Bool) -> NSImage {
        let size = NSSize(width: 30, height: 22)
        return NSImage(size: size, flipped: false) { rect in
            let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
                .applying(.init(paletteColors: [dark ? .white : .black]))
            guard let glyph = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(config) else { return false }
            let origin = NSPoint(x: (rect.width - glyph.size.width) / 2, y: (rect.height - glyph.size.height) / 2)
            glyph.draw(in: NSRect(origin: origin, size: glyph.size))
            return true
        }
    }

    /// Stands in for the app's icon: a rounded tile with the item's glyph.
    private static func icon(_ symbol: String) -> NSImage {
        NSImage(size: NSSize(width: 32, height: 32), flipped: false) { rect in
            NSColor.systemBlue.setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: 2, dy: 2), xRadius: 7, yRadius: 7).fill()
            let config = NSImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
                .applying(.init(paletteColors: [.white]))
            guard let glyph = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(config) else { return false }
            let origin = NSPoint(x: (rect.width - glyph.size.width) / 2, y: (rect.height - glyph.size.height) / 2)
            glyph.draw(in: NSRect(origin: origin, size: glyph.size))
            return true
        }
    }

    private func model(
        dark: Bool,
        pictures: Bool = true,
        accessibility: Bool = true,
        showsAlwaysHidden: Bool = false
    ) -> HiddenBarModel {
        let items = Self.items()
        let shots = Dictionary(uniqueKeysWithValues: items.map {
            ($0.pictureKey, Self.picture(Self.symbol(for: $0), dark: dark))
        })
        let model = HiddenBarModel(
            items: accessibility ? items : [],
            hasAccessibility: accessibility,
            hasScreenRecording: pictures,
            hasAlwaysHidden: true,
            pictures: shots,
            icon: { Self.icon(Self.symbol(for: $0)) }
        )
        model.showsAlwaysHidden = showsAlwaysHidden
        return model
    }

    /// The bar over a wallpaper-like backdrop, as it floats under the menu bar.
    private func bar(_ model: HiddenBarModel, dark: Bool) -> some View {
        HiddenBarView(model: model)
            .fixedSize()
            // Stands in for the glass, which does not draw off screen.
            .background(
                dark ? Color(white: 0.16).opacity(0.85) : Color(white: 0.98).opacity(0.85),
                in: .rect(cornerRadius: HiddenBarView.cornerRadius)
            )
            .padding(24)
            .background(
                LinearGradient(
                    colors: dark
                        ? [Color(red: 0.18, green: 0.23, blue: 0.55), Color(red: 0.42, green: 0.36, blue: 0.71)]
                        : [Color(red: 0.73, green: 0.75, blue: 0.94), Color(red: 0.95, green: 0.89, blue: 0.95)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
    }

    @Test(arguments: [true, false])
    func open(dark: Bool) {
        snapshotPanel(bar(model(dark: dark), dark: dark), name: "hidden-bar", dark: dark)
    }

    @Test func withoutScreenRecording() {
        snapshotPanel(bar(model(dark: true, pictures: false), dark: true), name: "hidden-bar-names", dark: true)
    }

    @Test func alwaysHiddenRow() {
        snapshotPanel(
            bar(model(dark: true, showsAlwaysHidden: true), dark: true),
            name: "hidden-bar-always",
            dark: true
        )
    }

    @Test func needsAccessibility() {
        snapshotPanel(bar(model(dark: true, accessibility: false), dark: true), name: "hidden-bar-access", dark: true)
    }

    private func lists(_ model: HiddenBarModel) -> some View {
        HiddenBarListsView(model: model, isHidingOn: .constant(true))
            .frame(width: 632, height: 568, alignment: .top)
            .padding(20)
    }

    @Test(arguments: [true, false])
    func settingsLists(dark: Bool) {
        snapshotPanel(lists(model(dark: dark)), name: "hidden-bar-lists", dark: dark)
    }

    @Test func settingsListsNeedPermissions() {
        snapshotPanel(
            lists(model(dark: true, pictures: false, accessibility: false)),
            name: "hidden-bar-lists-permissions",
            dark: true
        )
    }
}
