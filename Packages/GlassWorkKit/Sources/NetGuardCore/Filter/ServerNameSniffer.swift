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
        /// An HTTP request whose destination cannot be pinned down: these are the names it shows (empty
        /// when one of them is not a valid name). It must be treated as possibly going to any of them.
        case ambiguous([String])
    }

    /// The most the filter holds back while waiting for a complete ClientHello or request head.
    public static let maxBytes = 16 * 1024

    public static func sniff(_ data: Data) -> Result {
        data.withUnsafeBytes { sniff(bytes: $0) }
    }

    public static func sniff(bytes: UnsafeRawBufferPointer) -> Result {
        guard let first = bytes.first else { return .needMore(1) }
        let result: Result = if recordTypes.contains(first) {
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

    /// TLS record types: change cipher spec, alert, handshake, application data.
    private static let recordTypes: ClosedRange<UInt8> = 0x14 ... 0x17

    /// Gathers the handshake from the handshake records, skipping records of other types and empty ones
    /// (a record may carry as little as one byte of the handshake header: TLS allows any fragmentation).
    /// The name is looked for in whatever part of the ClientHello has arrived, so a hello larger than
    /// `maxBytes` still gives its name when the name comes early enough.
    private static func tls(_ bytes: UnsafeRawBufferPointer) -> Result {
        var handshake = [UInt8]()
        var offset = 0
        while true {
            guard bytes.count >= offset + 5 else { return partial(handshake, bytes: bytes, need: offset + 5) }
            guard recordTypes.contains(bytes[offset]), bytes[offset + 1] == 0x03 else { return .none }
            let length = Int(bytes[offset + 3]) << 8 | Int(bytes[offset + 4])
            guard length <= 16384 + 2048 else { return .none }
            let available = min(length, bytes.count - offset - 5)
            if bytes[offset] == 0x16 {
                if handshake.isEmpty, available == length, let whole = wholeHello(
                    bytes,
                    offset: offset,
                    length: length
                ) {
                    return whole
                }
                handshake.append(contentsOf: bytes[(offset + 5) ..< (offset + 5 + available)])
            }
            guard available == length else { return partial(handshake, bytes: bytes, need: offset + 5 + length) }
            offset += 5 + length
            guard handshake.count >= 4 else { continue }
            guard handshake[0] == 0x01 else { return .none }
            if handshake.count >= handshake.withUnsafeBytes(messageLength) + 4 {
                return handshake.withUnsafeBytes { clientHello($0, complete: true) }
            }
        }
    }

    /// Fast path: the answer when the first handshake record holds the whole ClientHello (or is not one).
    private static func wholeHello(_ bytes: UnsafeRawBufferPointer, offset: Int, length: Int) -> Result? {
        let record = UnsafeRawBufferPointer(rebasing: bytes[(offset + 5) ..< (offset + 5 + length)])
        guard record.count >= 4 else { return nil }
        guard record[0] == 0x01 else { return Result.none }
        return messageLength(record) + 4 <= record.count ? clientHello(record, complete: true) : nil
    }

    /// The 24-bit length in a handshake header (bytes 1…3).
    private static func messageLength(_ header: UnsafeRawBufferPointer) -> Int {
        Int(header[1]) << 16 | Int(header[2]) << 8 | Int(header[3])
    }

    /// More bytes are needed: the name may already be in the part of the hello that arrived. Waiting is
    /// capped at `maxBytes`; a hello whose name is not within them has no readable name.
    private static func partial(_ handshake: [UInt8], bytes: UnsafeRawBufferPointer, need: Int) -> Result {
        if handshake.count >= 4, handshake[0] != 0x01 {
            return .none
        }
        if case let .name(name) = handshake.withUnsafeBytes({ clientHello($0, complete: false) }) {
            return .name(name)
        }
        let capped = min(need, maxBytes)
        return bytes.count >= capped ? .none : .needMore(capped)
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

    /// The authority an HTTP/1.x request goes to. Accepted only once the whole head has arrived, and only
    /// when it is unambiguous: an origin-form request with one valid `Host`, or a CONNECT whose target and
    /// `Host` (if any) agree. A request whose destination cannot be pinned down gives `.ambiguous`:
    /// - with the names it shows when `Host` headers or a CONNECT target disagree;
    /// - with no names for any other target (absolute-form through a forward proxy, which can also carry
    ///   later requests for other hosts on the same connection; another scheme; a lenient form such as
    ///   `http:/host/`), and for an unusable authority.
    private static func http(_ bytes: UnsafeRawBufferPointer) -> Result {
        let isRequest = methods.contains { method in
            let count = min(method.count, bytes.count)
            return zip(method.prefix(count), bytes.prefix(count)).allSatisfy { $0 == $1 }
        }
        guard isRequest else { return .none }
        let lines = headLines(bytes)
        guard let first = lines.first else { return .needMore(bytes.count + 1) }
        // A line protocol that merely starts like HTTP ("GET key" to a cache server) waits for a reply
        // after its first line; holding its data for more would stall it.
        let target = requestTarget(first)
        if case .notRequest = target {
            return .none
        }
        guard lines.count > 1, lines.last?.isEmpty == true else { return .needMore(bytes.count + 1) }
        var hosts: [String?] = []
        for line in lines.dropFirst() where line.lowercased().hasPrefix("host:") {
            hosts.append(hostPart(String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)))
        }
        switch target {
        case .notRequest:
            return .none
        case .origin:
            // Two Host headers are ambiguous even when equal: servers disagree on which one counts.
            guard hosts.count <= 1
            else { return hosts.contains(nil) ? .ambiguous([]) : ambiguous(hosts.compactMap(\.self)) }
            return hosts.isEmpty ? .none : named(hosts)
        case let .connect(authority):
            let names = [hostPart(authority)] + hosts
            guard hosts.count <= 1
            else { return names.contains(nil) ? .ambiguous([]) : ambiguous(names.compactMap(\.self)) }
            return named(names)
        case .forwarded:
            return .ambiguous([])
        }
    }

    /// One name when every value names the same valid host; otherwise `.ambiguous`.
    private static func named(_ names: [String?]) -> Result {
        let usable = names.compactMap(\.self)
        guard usable.count == names.count else { return .ambiguous([]) }
        guard let name = usable.first, Set(usable.map { $0.lowercased() }).count == 1,
              let valid = validName(Array(name.utf8))
        else { return ambiguous(usable) }
        return .name(valid)
    }

    /// The names a request shows when they cannot be told apart from its destination; empty when one of
    /// them is not a valid name (then nothing can be proven about the destination).
    private static func ambiguous(_ names: [String]) -> Result {
        var valid: [String] = []
        for name in names {
            guard let checked = validName(Array(name.utf8)) else { return .ambiguous([]) }
            valid.append(checked)
        }
        return .ambiguous(valid)
    }

    /// Complete lines of the head, ended by CRLF or a bare LF (which recipients may accept, RFC 9112
    /// section 2.2); the last one is empty once the head is complete.
    private static func headLines(_ bytes: UnsafeRawBufferPointer) -> [String] {
        var lines: [String] = []
        var start = 0
        for index in 0 ..< bytes.count where bytes[index] == 0x0A {
            let end = index > start && bytes[index - 1] == 0x0D ? index - 1 : index
            lines.append(String(decoding: UnsafeRawBufferPointer(rebasing: bytes[start ..< end]), as: UTF8.self))
            if end == start {
                break // empty line: end of the head
            }
            start = index + 1
        }
        return lines
    }

    private enum Target {
        /// Not an HTTP/1.0 or 1.1 request line.
        case notRequest
        /// Origin-form ("/path") or asterisk-form ("*"): the `Host` header names the destination.
        case origin
        /// The authority of a CONNECT target.
        case connect(String)
        /// Any other target: it routes by itself, not by `Host`.
        case forwarded
    }

    private static func requestTarget(_ line: String) -> Target {
        let parts = line.split(separator: " ", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[2] == "HTTP/1.1" || parts[2] == "HTTP/1.0" else { return .notRequest }
        let target = String(parts[1])
        if parts[0] == "CONNECT" {
            return target.isEmpty || target.contains("@") ? .forwarded : .connect(target)
        }
        return target.hasPrefix("/") || target == "*" ? .origin : .forwarded
    }

    /// "host:port" → "host", "[v6]:port" → "v6"; nil for an unbracketed host with more than one `:`
    /// (no rule could match what such a value names) or a malformed bracket.
    private static func hostPart(_ authority: String) -> String? {
        if authority.hasPrefix("[") {
            guard let close = authority.firstIndex(of: "]") else { return nil }
            let rest = authority[authority.index(after: close)...]
            guard rest.isEmpty || (rest.first == ":" && rest.dropFirst().allSatisfy(\.isNumber)) else { return nil }
            return String(authority[authority.index(after: authority.startIndex) ..< close])
        }
        let colons = authority.count { $0 == ":" }
        guard colons <= 1 else { return nil }
        if let colon = authority.firstIndex(of: ":") {
            return String(authority[..<colon])
        }
        return authority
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
