import AppKit
import GlassWorkCore
import SwiftUI

extension ItemContent {
    /// Keep live values and semantic glyphs; illustrate a history only until enough points arrive.
    func forPreview(module: ModuleID, monitor: SystemMonitor) -> ItemContent {
        var content = self
        // A hidden status item still needs a visible style picker.
        content.isHidden = false
        // A dash teaches nothing: before the first reading the preview shows an example figure.
        // Sensors write which reading it is before the dash.
        if content.figure.hasSuffix("—"), let sample = Self.sampleFigure(module) {
            content.figure = content.figure.replacing("—", with: sample)
        }
        guard content.glyph == nil else { return content }
        let history = graphValues(monitor) ?? []
        if history.count > 1 {
            content.values = history
        } else if metric != nil || values != nil || module == .weather || module == .rates {
            let range = domain ?? 0 ... 1
            let samples = [0.25, 0.32, 0.28, 0.46, 0.41, 0.64, 0.52, 0.72, 0.58, 0.67, 0.49, 0.61]
            content.values = samples.map { range.lowerBound + $0 * (range.upperBound - range.lowerBound) }
        }
        return content
    }

    private static func sampleFigure(_ module: ModuleID) -> String? {
        switch module {
        case .cpu, .memory, .gpu, .disk: "42%"
        case .battery: "82%"
        case .sensors: "54°"
        case .weather: "12°"
        default: nil
        }
    }
}

/// A bounded bitmap with the same geometry, glyphs and drawing origin as the real status item.
struct MenuBarItemPreview: View {
    let module: ModuleID
    let style: DisplayStyle
    let content: ItemContent
    let numbers: NumberStyle
    let monitor: SystemMonitor
    var scale: CGFloat = 1
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let content = content.forPreview(module: module, monitor: monitor)
        let size = CGSize(width: MenuBarItemView.width(content, style: style), height: 24)
        let renderer = MenuBarItemRenderer(module: module, style: style, numbers: numbers, monitor: monitor)
        let image = render(renderer, content: content, size: size)
        if let image {
            Image(nsImage: image)
                .renderingMode(image.isTemplate ? .template : .original)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(
                    idealWidth: size.width * scale, maxWidth: size.width * scale,
                    idealHeight: size.height * scale, maxHeight: size.height * scale
                )
                .foregroundStyle(.primary)
                .allowsHitTesting(false)
        }
    }

    private func render(_ renderer: MenuBarItemRenderer, content: ItemContent, size: CGSize) -> NSImage? {
        renderer.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        // Draw at the enlarged size instead of stretching a menu bar bitmap afterwards.
        return renderer.image(content: content, size: size, scale: scale)
    }
}
