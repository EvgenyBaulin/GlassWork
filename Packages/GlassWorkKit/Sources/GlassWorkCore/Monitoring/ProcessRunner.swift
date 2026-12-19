import Foundation

/// Runs external tools. Tests substitute their own implementation.
public protocol ProcessRunning: Sendable {
    func run(_ executable: String, arguments: [String], timeout: TimeInterval) async throws -> ProcessOutput
    /// Reports bounded output snapshots while the command is running.
    func run(
        _ executable: String,
        arguments: [String],
        timeout: TimeInterval,
        onOutput: @escaping @Sendable (String) -> Void
    ) async throws -> ProcessOutput
    /// Same, and tells the caller the process ID as soon as the process exists, so it can be stopped early.
    func run(
        _ executable: String,
        arguments: [String],
        timeout: TimeInterval,
        onStart: @escaping @Sendable (Int32) -> Void
    ) async throws -> ProcessOutput
}

public extension ProcessRunning {
    func run(
        _ executable: String,
        arguments: [String],
        timeout: TimeInterval,
        onOutput _: @escaping @Sendable (String) -> Void
    ) async throws -> ProcessOutput {
        try await run(executable, arguments: arguments, timeout: timeout)
    }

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
///
/// Both pipes are drained as data arrives, so a chatty stderr cannot stall the process. At the timeout the process
/// gets SIGTERM, then SIGKILL after `killGrace`. Output past `outputLimit` bytes per stream is dropped (the
/// process is still drained), and pipes held open by a surviving child are abandoned shortly after the exit.
public struct ProcessRunner: ProcessRunning {
    public static let defaultOutputLimit = 16 * 1024 * 1024

    private let outputLimit: Int
    private let killGrace: TimeInterval
    private let pipeGrace: TimeInterval
    private let environment: [String: String]?

    public init(environment: [String: String]? = nil) {
        self.init(outputLimit: Self.defaultOutputLimit, environment: environment)
    }

    init(
        outputLimit: Int,
        killGrace: TimeInterval = 2,
        pipeGrace: TimeInterval = 0.5,
        environment: [String: String]? = nil
    ) {
        self.outputLimit = outputLimit
        self.killGrace = killGrace
        self.pipeGrace = pipeGrace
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
        try await run(executable, arguments: arguments, timeout: timeout, onStart: onStart, onOutput: { _ in })
    }

    public func run(
        _ executable: String,
        arguments: [String],
        timeout: TimeInterval,
        onOutput: @escaping @Sendable (String) -> Void
    ) async throws -> ProcessOutput {
        try await run(executable, arguments: arguments, timeout: timeout, onStart: { _ in }, onOutput: onOutput)
    }

    private func run(
        _ executable: String, arguments: [String], timeout: TimeInterval,
        onStart: @escaping @Sendable (Int32) -> Void,
        onOutput: @escaping @Sendable (String) -> Void
    ) async throws -> ProcessOutput {
        try Task.checkCancellation()
        guard FileManager.default.isExecutableFile(atPath: executable) else {
            throw ProcessRunnerError.notFound(executable)
        }
        let limits = Limits(
            output: outputLimit, killGrace: killGrace, pipeGrace: pipeGrace, environment: environment
        )
        let cancellation = Cancellation()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    continuation.resume(with: Result {
                        try autoreleasepool {
                            try Self.execute(
                                executable, arguments: arguments, timeout: timeout,
                                limits: limits, callbacks: Callbacks(
                                    cancellation: cancellation, onStart: onStart, onOutput: onOutput
                                )
                            )
                        }
                    })
                }
            }
        } onCancel: {
            cancellation.cancel()
        }
    }

    /// Cancellation is written by the task and read by the process worker; every access is locked.
    private final class Cancellation: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false

        func cancel() {
            lock.lock()
            defer { lock.unlock() }
            value = true
        }

        var isCancelled: Bool {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
    }

    private struct Limits {
        let output: Int
        let killGrace: TimeInterval
        let pipeGrace: TimeInterval
        let environment: [String: String]?
    }

    private struct Callbacks {
        let cancellation: Cancellation
        let onStart: @Sendable (Int32) -> Void
        let onOutput: @Sendable (String) -> Void
    }

    /// Bytes of one stream, capped. Written by the pipe's dispatch queue, read once the stream has ended.
    private final class Capture: @unchecked Sendable { // every access goes through `lock`
        private let lock = NSLock()
        private var data = Data()
        private let limit: Int

        init(limit: Int) {
            self.limit = limit
        }

        func append(_ chunk: Data) {
            lock.lock()
            defer { lock.unlock() }
            let room = limit - data.count
            if room > 0 { data.append(chunk.prefix(room)) }
        }

        var text: String {
            lock.lock()
            defer { lock.unlock() }
            let end = data.isEmpty ? data.startIndex : ProcessRunner.completeUTF8End(in: data)
            return String(decoding: data[..<end], as: UTF8.self)
        }

        var tail: String {
            lock.lock()
            defer { lock.unlock() }
            return String(decoding: data.suffix(1000), as: UTF8.self)
        }
    }

    private static func drain(
        _ pipe: Pipe, into capture: Capture, group: DispatchGroup,
        onOutput: @escaping @Sendable (String) -> Void
    ) {
        group.enter()
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                group.leave()
            } else {
                capture.append(chunk)
                onOutput(capture.tail)
            }
        }
    }

    private static func execute(
        _ path: String,
        arguments: [String],
        timeout: TimeInterval,
        limits: Limits,
        callbacks: Callbacks
    ) throws -> ProcessOutput {
        let cancellation = callbacks.cancellation
        if cancellation.isCancelled { throw CancellationError() }
        let process = Process()
        let out = Pipe()
        let err = Pipe()
        process.executableURL = URL(filePath: path)
        process.arguments = arguments
        process.environment = limits.environment
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        let outCapture = Capture(limit: limits.output)
        let errCapture = Capture(limit: limits.output)
        let streams = DispatchGroup()
        drain(out, into: outCapture, group: streams, onOutput: callbacks.onOutput)
        drain(err, into: errCapture, group: streams, onOutput: callbacks.onOutput)
        do {
            try process.run()
        } catch {
            out.fileHandleForReading.readabilityHandler = nil
            err.fileHandleForReading.readabilityHandler = nil
            throw error
        }
        let pid = process.processIdentifier
        callbacks.onStart(pid)

        let deadline = DispatchTime.now() + timeout
        var timedOut = false
        while exited.wait(timeout: min(deadline, .now() + 0.1)) == .timedOut {
            timedOut = DispatchTime.now() >= deadline
            guard timedOut || cancellation.isCancelled else { continue }
            process.terminate()
            if exited.wait(timeout: .now() + limits.killGrace) == .timedOut {
                kill(pid, SIGKILL)
                exited.wait()
            }
            break
        }
        // A child that inherited the pipes can keep them open after the process is gone.
        if streams.wait(timeout: .now() + limits.pipeGrace) == .timedOut {
            out.fileHandleForReading.readabilityHandler = nil
            err.fileHandleForReading.readabilityHandler = nil
        }
        try? out.fileHandleForReading.close()
        try? err.fileHandleForReading.close()
        let output = ProcessOutput(status: process.terminationStatus, stdout: outCapture.text, stderr: errCapture.text)
        if cancellation.isCancelled { throw CancellationError() }
        if timedOut { throw ProcessRunnerError.timedOut(path, output: output) }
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

    static func completeUTF8End(in bytes: Data) -> Data.Index {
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
