import CoreGraphics
import GlassWorkCore
import ScreenCaptureKit

/// Pictures of minimised windows. Only with Screen Recording already granted, and never asking for it; a window
/// macOS gives no picture of keeps the app's icon and its title.
enum DockWindowPictures {
    /// Enough for the largest tile on a Retina screen.
    private static let side = 256.0

    static func capture(_ windows: [DockMinimizedWindow]) async -> [Int: CGImage] {
        guard !windows.isEmpty, CGPreflightScreenCaptureAccess(),
              let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        else { return [:] }
        var result: [Int: CGImage] = [:]
        for window in windows {
            var matches = content.windows.filter {
                $0.owningApplication?.processID == window.pid && $0.windowLayer == 0 && alike($0.frame, window.frame)
            }
            if matches.count > 1 {
                matches = matches.filter { $0.title == window.title }
            }
            // Two windows that cannot be told apart get no picture: a wrong one is worse.
            guard matches.count == 1, let match = matches.first else { continue }
            let scale = side / max(match.frame.width, match.frame.height, 1)
            let configuration = SCStreamConfiguration()
            configuration.width = max(Int(match.frame.width * scale), 1)
            configuration.height = max(Int(match.frame.height * scale), 1)
            configuration.showsCursor = false
            let image = try? await SCScreenshotManager.captureImage(
                contentFilter: SCContentFilter(desktopIndependentWindow: match),
                configuration: configuration
            )
            if let image, !isBlank(image) {
                result[window.id] = image
            }
        }
        return result
    }

    private static func alike(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        abs(lhs.minX - rhs.minX) <= 2 && abs(lhs.minY - rhs.minY) <= 2
            && abs(lhs.width - rhs.width) <= 2 && abs(lhs.height - rhs.height) <= 2
    }

    /// Nothing but transparency, which is what a window that is not drawn comes back as.
    private static func isBlank(_ image: CGImage) -> Bool {
        var pixels = [UInt8](repeating: 0, count: 8 * 8 * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 32,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: 8, height: 8))
            return true
        }
        return !drawn || stride(from: 3, to: pixels.count, by: 4).allSatisfy { pixels[$0] == 0 }
    }
}
