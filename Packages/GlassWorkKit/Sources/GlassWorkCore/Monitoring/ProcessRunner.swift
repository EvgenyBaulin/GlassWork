import Foundation

/// Runs external tools. Tests substitute their own implementation.
public protocol ProcessRunning: Sendable {
    func run(_ executable: String, arguments: [String], timeout: TimeInterval) async throws -> ProcessOutput
    /// Same, and tells the caller the process ID as soon as the process exists, so it can be stopped early.
    func run(
        _ executable: String,
        arguments: [String],
        timeout: TimeInterval,
        onStart: @escaping @Sendable (Int32) -> Void
    ) async throws -> ProcessOutput
}

public extension ProcessRunning {
    /// Runners that cannot report the process ID simply never call `onStart`.
    func run(
        _ executable: String,
        arguments: [String],
        timeout: TimeInterval,
        onStart _: @escaping @Sendable (Int32) -> Void
    ) async throws -> ProcessOutput {
        try await run(executable, arguments: arguments, timeout: timeout)
    }
}

public struct ProcessOutput: Sendable, Equatable {
    public let status: Int32
    public let stdout: String
    public let stderr: String

    public init(status: Int32, stdout: String, stderr: String) {
        self.status = status
        self.stdout = stdout
        self.stderr = stderr
    }
}

public enum ProcessRunnerError: Error, Equatable {
    case notFound(String)
    case timedOut(String, output: ProcessOutput? = nil)
    /// A session ended before the line it waited for.
    case endedWithoutAnswer(String)
}

/// `Foundation.Process` wrapper with a hard timeout.
public struct ProcessRunner: ProcessRunning {
    private let environment: [String: String]?

    public init(environment: [String: String]? = nil) {
        self.environment = environment
    }

    public func run(_ executable: String, arguments: [String], timeout: TimeInterval) async throws -> ProcessOutput {
        try await run(executable, arguments: arguments, timeout: timeout, onStart: { _ in })
    }

    public func run(
        _ executable: String,
        arguments: [String],
        timeout: TimeInterval,
        onStart: @escaping @Sendable (Int32) -> Void
    ) async throws -> ProcessOutput {
        guard FileManager.default.isExecutableFile(atPath: executable) else {
            throw ProcessRunnerError.notFound(executable)
        }
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(with: Result {
                    try autoreleasepool {
                        try Self.execute(
                            executable, arguments: arguments, timeout: timeout, environment: environment,
                            onStart: onStart
                        )
                    }
                })
            }
        }
    }

    private static func execute(
        _ path: String,
        arguments: [String],
        timeout: TimeInterval,
        environment: [String: String]?,
        onStart: @Sendable (Int32) -> Void
    ) throws -> ProcessOutput {
        let process = Process()
        let out = Pipe()
        let err = Pipe()
        process.executableURL = URL(filePath: path)
        process.arguments = arguments
        process.environment = environment
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice
        try process.run()
        onStart(process.processIdentifier)

        let killer = DispatchWorkItem {
            if process.isRunning {
                process.terminate()
            }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
        let stdout = try readText(from: out.fileHandleForReading)
        let stderr = try readText(from: err.fileHandleForReading)
        process.waitUntilExit()
        let timedOut = killer.isCancelled == false && process.terminationReason == .uncaughtSignal
        killer.cancel()
        let output = ProcessOutput(status: process.terminationStatus, stdout: stdout, stderr: stderr)
        if timedOut {
            throw ProcessRunnerError.timedOut(path, output: output)
        }
        return output
    }

    /// Keep the returned text without also retaining a whole output-sized Data buffer.
    static func readText(from handle: FileHandle, chunkSize: Int = 256 * 1024) throws -> String {
        precondition(chunkSize > 0)
        var text = ""
        var carry = Data()
        while try autoreleasepool(invoking: {
            guard var bytes = try handle.read(upToCount: chunkSize), !bytes.isEmpty else { return false }
            if !carry.isEmpty {
                carry.append(bytes)
                bytes = carry
            }
            let end = completeUTF8End(in: bytes)
            text.append(String(decoding: bytes[..<end], as: UTF8.self))
            carry = Data(bytes[end...])
            return true
        }) {}
        text.append(String(decoding: carry, as: UTF8.self))
        return text
    }

    private static func completeUTF8End(in bytes: Data) -> Data.Index {
        var index = bytes.endIndex - 1
        var continuations = 0
        while index > bytes.startIndex, bytes[index] & 0xC0 == 0x80, continuations < 3 {
            index -= 1
            continuations += 1
        }
        let length = switch bytes[index] {
        case 0xC2 ... 0xDF: 2
        case 0xE0 ... 0xEF: 3
        case 0xF0 ... 0xF4: 4
        default: 1
        }
        return bytes.endIndex - index < length ? index : bytes.endIndex
    }
}
