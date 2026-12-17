import Foundation

public enum CommandOutput {
    public static let byteLimit = 1_000_000

    /// The marker counts toward the file limit; cutting at a scalar boundary keeps the saved text valid UTF-8.
    public static func capped(
        _ output: String,
        marker: String,
        limit: Int = byteLimit
    ) -> String {
        let prefix = marker + "\n"
        precondition(limit >= prefix.utf8.count)
        guard output.utf8.count > limit else { return output }
        let bytes = output.utf8
        var start = bytes.index(bytes.endIndex, offsetBy: -(limit - prefix.utf8.count))
        while start < bytes.endIndex, bytes[start] & 0xC0 == 0x80 {
            start = bytes.index(after: start)
        }
        return prefix + String(decoding: bytes[start...], as: UTF8.self)
    }
}
