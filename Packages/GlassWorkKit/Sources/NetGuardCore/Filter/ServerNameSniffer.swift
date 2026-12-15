import Foundation

/// Reads the server name from the first outbound bytes of a TCP flow: the SNI of a TLS ClientHello
/// (possibly split over several TLS records), or the `Host` header of an HTTP/1.x request. With
/// Encrypted Client Hello only the outer (public) name is visible. Never allocates for non-matching input
/// beyond the result string.
public enum ServerNameSniffer {
    public enum Result: Equatable, Sendable {
        case name(String)
        /// The answer needs at least this many bytes from the start of the flow.
        case needMore(Int)
        /// No name can be read (not TLS/HTTP, no SNI, malformed, or too long to wait for).
        case none
    }

    /// The most the filter holds back while waiting for a complete ClientHello or request head.
    public static let maxBytes = 16 * 1024

    public static func sniff(_ data: Data) -> Result {
        data.withUnsafeBytes { sniff(bytes: $0) }
    }

    public static func sniff(bytes: UnsafeRawBufferPointer) -> Result {
        guard let first = bytes.first else { return .needMore(1) }
        let result: Result = if first == 0x16 {
            tls(bytes)
        } else if first >= 0x41, first <= 0x5A {
            http(bytes)
        } else {
            .none
        }
        if case let .needMore(count) = result, count > maxBytes {
            return .none
        }
        return result
    }

    // MARK: TLS

    private static func tls(_ bytes: UnsafeRawBufferPointer) -> Result {
        // Handshake bytes are gathered from consecutive handshake records into a fixed buffer.
        var handshake = [UInt8]()
        var offset = 0
        var needed = 0 // full handshake message length, once known
        while true {
            guard bytes.count >= offset + 5 else { return .needMore(offset + 5) }
            guard bytes[offset] == 0x16, bytes[offset + 1] == 0x03 else { return .none }
            let length = Int(bytes[offset + 3]) << 8 | Int(bytes[offset + 4])
            guard length > 0, length <= 16384 + 2048 else { return .none }
            guard bytes.count >= offset + 5 + length else {
                return incompleteRecord(bytes, offset: offset, length: length, first: handshake.isEmpty)
            }
            if handshake.isEmpty, needed == 0 {
                // Fast path: the whole ClientHello in the first record.
                let record = UnsafeRawBufferPointer(rebasing: bytes[(offset + 5) ..< (offset + 5 + length)])
                guard record.count >= 4, record[0] == 0x01 else { return .none }
                let message = Int(record[1]) << 16 | Int(record[2]) << 8 | Int(record[3])
                if message + 4 <= record.count {
                    return clientHello(record, complete: true)
                }
                needed = message + 4
                guard needed <= maxBytes else { return .none }
                handshake.reserveCapacity(needed)
            }
            handshake.append(contentsOf: bytes[(offset + 5) ..< (offset + 5 + length)])
            offset += 5 + length
            if handshake.count >= needed {
                return handshake.withUnsafeBytes { clientHello($0, complete: true) }
            }
        }
    }

    /// A record that has not fully arrived. The first one may already hold the SNI.
    private static func incompleteRecord(_ bytes: UnsafeRawBufferPointer, offset: Int, length: Int, first: Bool)
        -> Result
    {
        if first, case let .name(name) = clientHello(
            UnsafeRawBufferPointer(rebasing: bytes[(offset + 5)...]),
            complete: false
        ) {
            return .name(name)
        }
        return .needMore(offset + 5 + length)
    }

    /// `message` starts at the handshake header. When `complete` is false, running out of bytes is not
    /// an error, it just means no name yet.
    private static func clientHello(_ message: UnsafeRawBufferPointer, complete: Bool) -> Result {
        var reader = Reader(bytes: message)
        let incomplete: Result = complete ? .none : .needMore(0)
        guard let type = reader.u8(), type == 0x01, reader.skip(3), // handshake type, length
              reader.skip(2 + 32), // legacy version, random
              let sessionLength = reader.u8(), reader.skip(Int(sessionLength)),
              let suitesLength = reader.u16(), reader.skip(Int(suitesLength)),
              let compressionLength = reader.u8(), reader.skip(Int(compressionLength))
        else { return incomplete }
        guard let extensionsLength = reader.u16() else { return complete ? .none : incomplete }
        let end = reader.offset + Int(extensionsLength)
        while reader.offset + 4 <= min(end, message.count) {
            guard let extensionType = reader.u16(), let length = reader.u16() else { return incomplete }
            if extensionType == 0x0000 {
                return serverName(&reader, length: Int(length), complete: complete)
            }
            guard reader.skip(Int(length)) else { return incomplete }
        }
        return complete || reader.offset >= end ? .none : incomplete
    }

    private static func serverName(_ reader: inout Reader, length: Int, complete: Bool) -> Result {
        let incomplete: Result = complete ? .none : .needMore(0)
        guard let listLength = reader.u16(), Int(listLength) + 2 <= length else { return incomplete }
        var remaining = Int(listLength)
        while remaining >= 3 {
            guard let nameType = reader.u8(), let nameLength = reader.u16() else { return incomplete }
            remaining -= 3
            guard Int(nameLength) <= remaining else { return .none }
            if nameType == 0 {
                guard let name = reader.bytes(Int(nameLength)) else { return incomplete }
                return validName(name).map(Result.name) ?? .none
            }
            guard reader.skip(Int(nameLength)) else { return incomplete }
            remaining -= Int(nameLength)
        }
        return .none
    }

    // MARK: HTTP

    private static let methods: [[UInt8]] = ["GET", "POST", "HEAD", "PUT", "DELETE", "OPTIONS", "PATCH", "CONNECT"]
        .map { Array("\($0) ".utf8) }

    private static func http(_ bytes: UnsafeRawBufferPointer) -> Result {
        let isRequest = methods.contains { method in
            let count = min(method.count, bytes.count)
            return zip(method.prefix(count), bytes.prefix(count)).allSatisfy { $0 == $1 }
        }
        guard isRequest else { return .none }
        // Walk header lines (the request line first) looking for Host.
        var lineStart = 0
        var index = 0
        var firstLine = true
        while index + 1 < bytes.count {
            guard bytes[index] == 0x0D, bytes[index + 1] == 0x0A else {
                index += 1
                continue
            }
            if index == lineStart {
                return .none // end of headers without Host
            }
            if !firstLine, let host = hostHeader(UnsafeRawBufferPointer(rebasing: bytes[lineStart ..< index])) {
                return host
            }
            // A line protocol that merely starts like HTTP ("GET key" to a cache server) waits for a reply
            // after its first line; holding its data for more would stall it.
            if firstLine, !isHTTPVersion(UnsafeRawBufferPointer(rebasing: bytes[lineStart ..< index])) {
                return .none
            }
            firstLine = false
            index += 2
            lineStart = index
        }
        return .needMore(bytes.count + 1)
    }

    /// The request line ends with " HTTP/1.0" or " HTTP/1.1".
    private static func isHTTPVersion(_ line: UnsafeRawBufferPointer) -> Bool {
        let suffix = Array(" HTTP/1.".utf8)
        guard line.count >= suffix.count + 1 else { return false }
        let start = line.count - suffix.count - 1
        let last = line[line.count - 1]
        return zip(suffix, line[start ..< line.count - 1]).allSatisfy { $0 == $1 } && (last == 0x30 || last == 0x31)
    }

    private static func hostHeader(_ line: UnsafeRawBufferPointer) -> Result? {
        let name = Array("host:".utf8)
        guard line.count > name.count else { return nil }
        for (offset, expected) in name.enumerated() {
            let byte = line[offset]
            let lower = byte >= 0x41 && byte <= 0x5A ? byte + 0x20 : byte
            guard lower == expected else { return nil }
        }
        var value = Array(line[name.count...])
        while value.first == 0x20 || value.first == 0x09 {
            value.removeFirst()
        }
        while value.last == 0x20 || value.last == 0x09 {
            value.removeLast()
        }
        // Strip a port: "host:8080", "[v6]:8080".
        if value.first == 0x5B, let close = value.firstIndex(of: 0x5D) {
            value = Array(value[1 ..< close])
        } else if let colon = value.lastIndex(of: 0x3A), value.firstIndex(of: 0x3A) == colon {
            value = Array(value[..<colon])
        }
        return validName(value).map(Result.name) ?? Result.none
    }

    /// Letters, digits, `-`, `_`, `.` and `:` (IPv6 literals), 1…253 bytes.
    static func validName(_ bytes: some Collection<UInt8>) -> String? {
        guard !bytes.isEmpty, bytes.count <= 253 else { return nil }
        for byte in bytes {
            switch byte {
            case 0x30 ... 0x39, 0x41 ... 0x5A, 0x61 ... 0x7A, 0x2D, 0x2E, 0x5F, 0x3A: continue
            default: return nil
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    private struct Reader {
        let bytes: UnsafeRawBufferPointer
        var offset = 0

        mutating func u8() -> UInt8? {
            guard offset < bytes.count else { return nil }
            defer { offset += 1 }
            return bytes[offset]
        }

        mutating func u16() -> UInt16? {
            guard offset + 2 <= bytes.count else { return nil }
            defer { offset += 2 }
            return UInt16(bytes[offset]) << 8 | UInt16(bytes[offset + 1])
        }

        mutating func skip(_ count: Int) -> Bool {
            guard count >= 0, offset + count <= bytes.count else { return false }
            offset += count
            return true
        }

        mutating func bytes(_ count: Int) -> UnsafeRawBufferPointer? {
            guard offset + count <= bytes.count else { return nil }
            defer { offset += count }
            return UnsafeRawBufferPointer(rebasing: bytes[offset ..< offset + count])
        }
    }
}
