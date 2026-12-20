import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import ImageIO
import SnapshotTesting
import SwiftUI
import Testing
import UniformTypeIdentifiers

/// Pixel snapshots depend on the exact macOS and Xcode version, so they run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct ClipboardThumbnailSnapshotTests {
    private let now = sampleNow

    /// Coloured bands with a ring in the middle, so a cut or a stretch shows.
    private func picture(width: Int, height: Int) throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let colors: [CGColor] = [
            CGColor(red: 0.95, green: 0.35, blue: 0.3, alpha: 1), CGColor(red: 0.95, green: 0.75, blue: 0.2, alpha: 1),
            CGColor(red: 0.3, green: 0.75, blue: 0.4, alpha: 1), CGColor(red: 0.25, green: 0.5, blue: 0.95, alpha: 1),
        ]
        let vertical = height > width
        for (index, color) in colors.enumerated() {
            context.setFillColor(color)
            let share = 1.0 / Double(colors.count)
            context.fill(
                vertical
                    ? CGRect(
                        x: 0,
                        y: Double(height) * share * Double(index),
                        width: Double(width),
                        height: Double(height) * share + 1
                    )
                    : CGRect(
                        x: Double(width) * share * Double(index),
                        y: 0,
                        width: Double(width) * share + 1,
                        height: Double(height)
                    )
            )
        }
        let ring = Double(min(width, height)) * 0.4
        context.setStrokeColor(CGColor(gray: 1, alpha: 1))
        context.setLineWidth(ring * 0.25)
        context.strokeEllipse(in: CGRect(
            x: Double(width) / 2 - ring,
            y: Double(height) / 2 - ring,
            width: ring * 2,
            height: ring * 2
        ))
        let data = NSMutableData()
        let target = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        try CGImageDestinationAddImage(target, #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(target))
        return data as Data
    }

    private func store() async throws -> ClipboardStore {
        let folder = FileManager.default.temporaryDirectory.appending(path: "GlassWorkThumbs-\(UUID().uuidString)")
        let sizes = [(1624, 290), (186, 760), (1320, 2868), (1440, 900)]
        var entries: [ClipboardEntry] = []
        var images: [String: Data] = [:]
        for (index, size) in sizes.enumerated() {
            var entry = ClipboardEntry(
                kind: .image, text: "", byteCount: 1_200_000, appName: "Screenshot",
                date: now.addingTimeInterval(-Double(index + 1) * 120), fingerprint: "thumb-\(index)"
            )
            entry.imageName = "thumb-\(index).png"
            entry.pixelWidth = size.0
            entry.pixelHeight = size.1
            images["thumb-\(index).png"] = try picture(width: size.0, height: size.1)
            entries.append(entry)
        }
        try await ClipboardDisk(folder: folder).save(ClipboardHistory(entries: entries), images: images)
        let store = ClipboardStore(folder: folder)
        var settings = ClipboardSettings()
        settings.isRecording = true
        store.apply(settings)
        await store.load(at: now)
        return store
    }

    @Test(arguments: [true, false])
    func extremeAspectRatiosStayInsideTheirSquare(dark: Bool) async throws {
        let store = try await store()
        defer { try? FileManager.default.removeItem(at: store.folder) }
        let scheme: ColorScheme = dark ? .dark : .light
        let view = ClipboardPanel(store: store, now: now)
            .environment(\.locale, Locale(identifier: "en_US"))
            .environment(\.colorScheme, scheme)
            .scrollIndicators(.never)
            .background(dark ? Color(red: 0.16, green: 0.15, blue: 0.24) : Color(white: 0.93))
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        host.frame = CGRect(x: 0, y: 0, width: 340, height: 100)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.appearance = host.appearance
        window.contentView = host
        // The thumbnails load on a task after the rows appear.
        for _ in 0 ..< 30 {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(50))
        }
        window.setContentSize(CGSize(width: 340, height: host.fittingSize.height))
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(200))
        let record = ProcessInfo.processInfo.environment["GW_RECORD_SNAPSHOTS"] != nil
        withSnapshotTesting(record: record ? .all : .missing) {
            assertSnapshot(
                of: host, as: .image(precision: 0.98), named: dark ? "dark" : "light", testName: "extremeAspectRatios"
            )
        }
    }
}
