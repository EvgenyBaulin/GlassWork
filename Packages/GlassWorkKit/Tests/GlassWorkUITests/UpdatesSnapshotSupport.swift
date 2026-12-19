import AppKit
import SnapshotTesting
import SwiftUI
import Testing

/// Keep Retina references consistent even when the test process has no Retina screen.
@MainActor
func snapshotUpdatesPanel(
    _ view: some View,
    name: String,
    dark: Bool,
    fileID: StaticString = #fileID,
    file: StaticString = #filePath,
    testName: String = #function,
    line: UInt = #line,
    column: UInt = #column
) {
    let root = view
        .environment(\.colorScheme, dark ? .dark : .light)
        .background(dark ? Color(white: 0.12) : Color(white: 0.96))
    let size = NSHostingView(rootView: root).fittingSize
    let scaledSize = CGSize(width: ceil(size.width * 2), height: ceil(size.height * 2))
    let host = NSHostingView(
        rootView: root
            .frame(width: size.width, height: size.height)
            .scaleEffect(2)
            .frame(width: scaledSize.width, height: scaledSize.height)
    )
    host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    host.frame = CGRect(origin: .zero, size: scaledSize)
    host.layoutSubtreeIfNeeded()
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(scaledSize.width), pixelsHigh: Int(scaledSize.height),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ) else {
        Issue.record("Could not allocate the panel snapshot")
        return
    }
    bitmap.size = scaledSize
    host.cacheDisplay(in: host.bounds, to: bitmap)
    let image = NSImage(size: size)
    bitmap.size = size
    image.addRepresentation(bitmap)
    let record = ProcessInfo.processInfo.environment["GW_RECORD_SNAPSHOTS"] != nil
    withSnapshotTesting(record: record ? .all : .missing) {
        assertSnapshot(
            of: image, as: .image(precision: 0.98), named: name + (dark ? "-dark" : "-light"),
            fileID: fileID, file: file, testName: testName, line: line, column: column
        )
    }
}
