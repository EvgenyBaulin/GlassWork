import Foundation

/// Minimal HTTP/1.1 response parser for the country check over a raw connection: status line, headers,
/// and a body framed by `Content-Length`, chunked encoding, or the end of the connection.
public enum HTTPResponseParser {
    public enum Result: Equatable, Sendable {
        case complete(status: Int, body: Data)
        case incomplete
        case invalid
    }

    static let maxSize = 64 * 1024

    public static func parse(_ data: Data, closed: Bool) -> Result {
        let bytes = [UInt8](data.prefix(maxSize + 1))
        guard bytes.count <= maxSize else { return .invalid }
        guard let headerEnd = find([13, 10, 13, 10], in: bytes, from: 0) else {
            return closed || bytes.count >= maxSize ? .invalid : .incomplete
        }
        let head = String(decoding: bytes[..<headerEnd], as: UTF8.self)
        var lines = head.components(separatedBy: "\r\n")
        let statusLine = lines.removeFirst().split(separator: " ", maxSplits: 2)
        guard statusLine.count >= 2, statusLine[0].hasPrefix("HTTP/1."), let status = Int(statusLine[1]),
              (100 ... 599).contains(status)
        else { return .invalid }
        guard let (length, chunked) = framing(lines) else { return .invalid }
        let bodyStart = headerEnd + 4
        if chunked {
            return dechunk(bytes, from: bodyStart, status: status, closed: closed)
        }
        if let length {
            guard bytes.count - bodyStart >= length else { return closed ? .invalid : .incomplete }
            return .complete(status: status, body: Data(bytes[bodyStart ..< bodyStart + length]))
        }
        return closed ? .complete(status: status, body: Data(bytes[bodyStart...])) : .incomplete
    }

    /// `Content-Length` and whether the body is chunked; nil for an invalid length.
    private static func framing(_ lines: [String]) -> (length: Int?, chunked: Bool)? {
        var length: Int?
        var chunked = false
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if name == "content-length" {
                guard let parsed = Int(value), parsed >= 0 else { return nil }
                length = parsed
            } else if name == "transfer-encoding", value.lowercased().contains("chunked") {
                chunked = true
            }
        }
        return (length, chunked)
    }

    private static func dechunk(_ bytes: [UInt8], from start: Int, status: Int, closed: Bool) -> Result {
        var body: [UInt8] = []
        var index = start
        while true {
            guard let lineEnd = find([13, 10], in: bytes, from: index) else { return closed ? .invalid : .incomplete }
            let sizeText = String(decoding: bytes[index ..< lineEnd], as: UTF8.self)
                .split(separator: ";").first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
            guard let size = Int(sizeText, radix: 16), size >= 0 else { return .invalid }
            index = lineEnd + 2
            if size == 0 {
                return .complete(status: status, body: Data(body))
            }
            // Compared by subtraction: a huge size must not overflow.
            guard size <= maxSize, bytes.count - index >= size + 2 else { return closed ? .invalid : .incomplete }
            body.append(contentsOf: bytes[index ..< index + size])
            index += size + 2
        }
    }

    private static func find(_ needle: [UInt8], in bytes: [UInt8], from start: Int) -> Int? {
        guard bytes.count >= needle.count, start <= bytes.count - needle.count else { return nil }
        for index in start ... bytes.count - needle.count where bytes[index] == needle[0] {
            if bytes[index ..< index + needle.count].elementsEqual(needle) {
                return index
            }
        }
        return nil
    }
}
