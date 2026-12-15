import Foundation

/// Normalizes host names: lowercase, no trailing dot, IDN labels as punycode.
public enum HostNormalizer {
    public static func normalize(_ host: String) -> String? {
        // Plain ASCII needs no canonical mapping, IDNA separators or punycode: the common case, and the
        // one that matters when a list adds tens of thousands of rules.
        if host.utf8.allSatisfy({ $0 < 0x80 }) {
            var plain = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            while plain.hasSuffix(".") {
                plain.removeLast()
            }
            return plain.isEmpty ? nil : plain
        }
        var normalizedHost = host
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{00A0}\u{FEFF}")))
        normalizedHost = normalizedHost.precomposedStringWithCanonicalMapping.lowercased()
        // Ideographic and fullwidth full stops are IDNA label separators.
        for dot in ["\u{3002}", "\u{FF0E}", "\u{FF61}"] {
            normalizedHost = normalizedHost.replacingOccurrences(of: dot, with: ".")
        }
        while normalizedHost.hasSuffix(".") {
            normalizedHost.removeLast()
        }
        guard !normalizedHost.isEmpty else { return nil }
        let labels = normalizedHost.split(separator: ".", omittingEmptySubsequences: false).map { label -> String in
            let labelText = String(label)
            if labelText.unicodeScalars.allSatisfy(\.isASCII) {
                return labelText
            }
            return "xn--" + Punycode.encode(labelText)
        }
        return labels.joined(separator: ".")
    }
}

/// RFC 3492 punycode encoder (Foundation has no public IDNA API).
enum Punycode {
    private static let base = 36, tMin = 1, tMax = 26, skew = 38, damp = 700
    private static let initialBias = 72, initialN = 128

    private static func adapt(_ delta: Int, _ numPoints: Int, _ first: Bool) -> Int {
        var adjustedDelta = first ? delta / damp : delta / 2
        adjustedDelta += adjustedDelta / numPoints
        var weight = 0
        while adjustedDelta > ((base - tMin) * tMax) / 2 {
            adjustedDelta /= base - tMin
            weight += base
        }
        return weight + (base - tMin + 1) * adjustedDelta / (adjustedDelta + skew)
    }

    private static func digit(_ value: Int) -> Character {
        Character(UnicodeScalar(UInt8(value < 26 ? value + 97 : value - 26 + 48)))
    }

    static func encode(_ label: String) -> String {
        let input = label.unicodeScalars.map { Int($0.value) }
        var output = String(String.UnicodeScalarView(label.unicodeScalars.filter(\.isASCII)))
        let basicCount = output.unicodeScalars.count
        var handledCount = basicCount
        if basicCount > 0 {
            output.append("-")
        }
        var codePoint = initialN, delta = 0, bias = initialBias
        while handledCount < input.count {
            let nextCodePoint = input.filter { $0 >= codePoint }.min()!
            delta += (nextCodePoint - codePoint) * (handledCount + 1)
            codePoint = nextCodePoint
            for scalar in input {
                if scalar < codePoint {
                    delta += 1
                }
                if scalar == codePoint {
                    var quotient = delta
                    var weight = base
                    while true {
                        let threshold = weight <= bias ? tMin : (weight >= bias + tMax ? tMax : weight - bias)
                        if quotient < threshold {
                            break
                        }
                        output.append(digit(threshold + (quotient - threshold) % (base - threshold)))
                        quotient = (quotient - threshold) / (base - threshold)
                        weight += base
                    }
                    output.append(digit(quotient))
                    bias = adapt(delta, handledCount + 1, handledCount == basicCount)
                    delta = 0
                    handledCount += 1
                }
            }
            delta += 1
            codePoint += 1
        }
        return output
    }
}
