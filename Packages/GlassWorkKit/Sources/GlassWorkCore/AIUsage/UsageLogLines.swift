import Foundation

/// Holds one chunk and an unfinished line. UTF-8 is decoded only after a complete line is available.
enum UsageLogLines {
    enum ReadError: Error {
        case tooLarge
    }

    static func read(
        _ url: URL,
        chunkSize: Int = 256 * 1024,
        maximumBytes: Int = 16 * 1024 * 1024,
        consume: (Substring) -> Void
    ) throws {
        precondition(chunkSize > 0)
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var pending = Data()
        var scanned = 0
        var total = 0
        while try autoreleasepool(invoking: {
            guard let chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty else { return false }
            total += chunk.count
            guard total <= maximumBytes else { throw ReadError.tooLarge }
            pending.append(chunk)
            var start = pending.startIndex
            var index = start + scanned
            while index < pending.endIndex {
                let (width, isIncomplete) = newline(in: pending, at: index)
                // Leave a possible Unicode newline prefix for the next chunk.
                if isIncomplete { break }
                if width > 0 {
                    emit(pending[start ..< index], consume: consume)
                    index += width
                    start = index
                } else {
                    index += 1
                }
            }
            scanned = index - start
            if start > pending.startIndex {
                pending.removeSubrange(pending.startIndex ..< start)
            }
            return true
        }) {}
        emit(pending[...], consume: consume)
    }

    /// Width of the line break at `index` (0 when none) and whether a break could still start there
    /// once the next chunk arrives.
    private static func newline(in data: Data, at index: Int) -> (width: Int, isIncomplete: Bool) {
        switch data[index] {
        case 0x0A, 0x0B, 0x0C, 0x0D:
            return (1, false)
        case 0xC2:
            guard index + 1 < data.endIndex else { return (0, true) }
            return (data[index + 1] == 0x85 ? 2 : 0, false)
        case 0xE2:
            guard index + 2 < data.endIndex else { return (0, true) }
            let isSeparator = data[index + 1] == 0x80 && [0xA8, 0xA9].contains(data[index + 2])
            return (isSeparator ? 3 : 0, false)
        default:
            return (0, false)
        }
    }

    private static func emit(_ bytes: Data, consume: (Substring) -> Void) {
        // Match String.split(whereSeparator: \.isNewline), including repairing invalid UTF-8.
        for line in String(decoding: bytes, as: UTF8.self).split(whereSeparator: \.isNewline) {
            consume(line)
        }
    }
}
