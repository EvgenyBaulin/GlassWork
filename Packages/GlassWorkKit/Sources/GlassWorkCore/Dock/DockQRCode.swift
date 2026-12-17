import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A QR code as a grid of modules, without the quiet zone around it.
public struct QRMatrix: Sendable, Equatable {
    public let size: Int
    /// Row by row from the top left. True is a dark module.
    public let modules: [Bool]

    public init(size: Int, modules: [Bool]) {
        self.size = size
        self.modules = modules
    }

    public func isDark(column: Int, row: Int) -> Bool {
        guard (0 ..< size).contains(column), (0 ..< size).contains(row) else { return false }
        return modules[row * size + column]
    }
}

/// QR codes from text. Everything happens on this Mac: nothing is sent anywhere.
public enum QRCode {
    /// What the code can hold at the correction level used, with room to spare. Longer text makes no code.
    public static let maxBytes = 1000
    /// The white border a scanner needs, in modules.
    public static let quietZone = 4

    /// Nil for empty text and for text too long to fit.
    public static func matrix(for text: String) -> QRMatrix? {
        let bytes = Data(text.utf8)
        guard !bytes.isEmpty, bytes.count <= maxBytes,
              let filter = CIFilter(name: "CIQRCodeGenerator")
        else { return nil }
        filter.setValue(bytes, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let image = filter.outputImage else { return nil }
        let extent = image.extent.integral
        let size = Int(extent.width)
        guard size > 0, Int(extent.height) == size else { return nil }
        var pixels = [UInt8](repeating: 255, count: size * size)
        let context = CIContext(options: [.useSoftwareRenderer: true])
        context.render(
            image,
            toBitmap: &pixels,
            rowBytes: size,
            bounds: extent,
            format: .L8,
            colorSpace: CGColorSpaceCreateDeviceGray()
        )
        return cropped(QRMatrix(size: size, modules: pixels.map { $0 < 128 }))
    }

    /// The filter draws its own border. The finder patterns reach the outer edge of the code, so the dark
    /// modules' bounding box is the code itself.
    private static func cropped(_ matrix: QRMatrix) -> QRMatrix? {
        let dark = matrix.modules.indices.filter { matrix.modules[$0] }
        guard let first = dark.first, let last = dark.last else { return nil }
        let columns = dark.map { $0 % matrix.size }
        guard let left = columns.min(), let right = columns.max() else { return nil }
        let top = first / matrix.size
        let bottom = last / matrix.size
        let side = right - left + 1
        guard side == bottom - top + 1 else { return nil }
        let modules = (0 ..< side * side).map { matrix.isDark(column: left + $0 % side, row: top + $0 / side) }
        return QRMatrix(size: side, modules: modules)
    }

    /// A PNG of the code, dark on white with the quiet zone. `scale` is the side of a module in pixels.
    public static func pngData(for matrix: QRMatrix, scale: Int = 8) -> Data? {
        let side = (matrix.size + 2 * quietZone) * max(scale, 1)
        var pixels = [UInt8](repeating: 255, count: side * side)
        let module = max(scale, 1)
        for row in 0 ..< matrix.size {
            for column in 0 ..< matrix.size where matrix.isDark(column: column, row: row) {
                let originX = (column + quietZone) * module
                let originY = (row + quietZone) * module
                for line in 0 ..< module {
                    let start = (originY + line) * side + originX
                    pixels.replaceSubrange(start ..< start + module, with: repeatElement(0, count: module))
                }
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(
                  width: side,
                  height: side,
                  bitsPerComponent: 8,
                  bitsPerPixel: 8,
                  bytesPerRow: side,
                  space: CGColorSpaceCreateDeviceGray(),
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: false,
                  intent: .defaultIntent
              )
        else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
