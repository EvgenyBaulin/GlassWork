import CryptoKit
import Foundation
import ImageIO
import NaturalLanguage
import Synchronization
import Vision

/// Reads text out of an image, on this Mac.
///
/// A quick pass comes first and its answer is returned at once when it is good; the slow, careful pass only runs
/// when the quick one found little or was unsure. Pictures are shrunk before reading, and a picture read once is
/// remembered, so reading it again costs nothing.
public enum TextRecognizer {
    public static let languages = ["ru-RU", "en-US"]
    /// Text is still legible at this size, and Vision's time grows with the pixel count.
    static let longSide = 2000
    /// A quick answer shorter than this is checked with the careful pass.
    static let shortText = 8
    /// The quick pass reads Latin scripts only. Given Cyrillic it answers with look-alike Latin letters and always
    /// reports the same middling confidence, so its answer is trusted only when it reads as a real language.
    static let quickLanguages: Set<NLLanguage> = [.english, .french, .italian, .german, .spanish, .portuguese]
    static let minimumLanguageConfidence = 0.8

    private static let cache = RecognitionCache(limit: 32)

    enum Level {
        case fast
        case accurate

        var vision: VNRequestTextRecognitionLevel {
            self == .fast ? .fast : .accurate
        }
    }

    struct Reading {
        var text: String

        /// Long enough, and words of a language the quick pass knows rather than look-alike letters.
        var isTrustworthy: Bool {
            guard text.count >= TextRecognizer.shortText else { return false }
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(text)
            // Not constrained to the quick languages: that would make look-alike letters look sure of themselves.
            guard let best = recognizer.languageHypotheses(withMaximum: 1).first else { return false }
            return TextRecognizer.quickLanguages.contains(best.key)
                && best.value >= TextRecognizer.minimumLanguageConfidence
        }
    }

    /// The text in an image, one line per line found. Empty when there is none.
    /// Run it off the main actor; it stops early when the calling task is cancelled.
    public static func recognize(_ image: Data) throws -> String {
        let key = fingerprint(image)
        if let known = cache.value(for: key) { return known }
        guard let picture = downscaled(image) else { throw CocoaError(.fileReadCorruptFile) }
        let quick = try read(picture, level: .fast)
        var text = quick.text
        if !quick.isTrustworthy {
            try Task.checkCancellation()
            let careful = try read(picture, level: .accurate)
            // The careful pass wins whenever it found anything.
            if !careful.text.isEmpty { text = careful.text }
        }
        try Task.checkCancellation()
        cache.set(text, for: key)
        return text
    }

    /// Whether a picture was read before, so asking again is instant.
    public static func isRemembered(_ image: Data) -> Bool {
        cache.value(for: fingerprint(image)) != nil
    }

    /// Reads a tiny picture so Vision loads its model now, not on the first real selection.
    /// Blocks for as long as the model takes to load, so call it off the main actor.
    public static func warmUp() {
        guard let image = warmUpImage() else { return }
        // The careful model is the larger one, and the one Russian text needs.
        _ = try? read(image, level: .fast)
        _ = try? read(image, level: .accurate)
    }

    static func read(_ image: CGImage, level: Level) throws -> Reading {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = level.vision
        // Only the user's languages: guessing the language among all of them costs time and gets it wrong.
        let supported = Set((try? request.supportedRecognitionLanguages()) ?? [])
        let wanted = languages.filter(supported.contains)
        if !wanted.isEmpty { request.recognitionLanguages = wanted }
        // Correction checks words against a dictionary: worth it for the careful pass only.
        request.usesLanguageCorrection = level == .accurate
        try VNImageRequestHandler(cgImage: image).perform([request])
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first }
        return Reading(text: lines.map(\.string).joined(separator: "\n"))
    }

    /// The picture decoded no larger than `longSide`, with its orientation applied.
    static func downscaled(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(
            data as CFData,
            [kCGImageSourceShouldCache: false] as CFDictionary
        )
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: longSide,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    static func fingerprint(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func warmUpImage() -> CGImage? {
        let width = 160
        let height = 48
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        // Bars of about the height of text: enough for the model to run, nothing to read.
        for index in 0 ..< 6 {
            context.fill(CGRect(x: 12 + index * 24, y: 14, width: 10, height: 20))
        }
        return context.makeImage()
    }
}

/// The most recent results, by picture fingerprint. Small texts only, so a short list is enough.
private final class RecognitionCache: Sendable {
    private struct State {
        var values: [String: String] = [:]
        var order: [String] = []
    }

    private let limit: Int
    private let state = Mutex(State())

    init(limit: Int) {
        self.limit = limit
    }

    func value(for key: String) -> String? {
        state.withLock { $0.values[key] }
    }

    func set(_ text: String, for key: String) {
        state.withLock { state in
            if state.values.updateValue(text, forKey: key) == nil { state.order.append(key) }
            while state.order.count > limit { state.values[state.order.removeFirst()] = nil }
        }
    }
}
