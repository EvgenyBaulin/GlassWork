import Foundation

public enum AutoUpdateOperation: Sendable, Equatable {
    case enable, disable, rebuild
}

public enum AutoUpdateResult: Sendable, Equatable {
    case succeeded, failed, timedOut
}

public struct AutoUpdateControlState: Sendable, Equatable {
    public private(set) var operation: AutoUpdateOperation?
    public private(set) var result: AutoUpdateResult?

    public init() {}

    public var isBusy: Bool { operation != nil }
    public var isBuilding: Bool { operation == .rebuild }

    public mutating func begin(_ operation: AutoUpdateOperation, hasCheckout: Bool) -> Bool {
        guard hasCheckout, !isBusy else { return false }
        self.operation = operation
        result = nil
        return true
    }

    public mutating func finish(_ result: AutoUpdateResult) {
        guard isBusy else { return }
        operation = nil
        self.result = result
    }
}

public struct AutoUpdateCommand: Sendable, Equatable {
    public let arguments: [String]
    public let timeout: TimeInterval

    public init(checkout: URL, operation: AutoUpdateOperation) {
        let script = checkout.appending(path: "scripts/auto-update.sh").path(percentEncoded: false)
        switch operation {
        case .enable: arguments = [script, "enable"]
        case .disable: arguments = [script, "disable"]
        case .rebuild: arguments = [script, "run", "--force"]
        }
        timeout = operation == .rebuild ? 3600 : 30
    }

    public func run(using runner: any ProcessRunning) async -> AutoUpdateResult {
        do {
            let output = try await runner.run("/bin/bash", arguments: arguments, timeout: timeout)
            return output.status == 0 ? .succeeded : .failed
        } catch ProcessRunnerError.timedOut {
            return .timedOut
        } catch {
            return .failed
        }
    }
}

public extension AutoUpdate {
    static func sourceCheckout(candidates: [String], exists: (String) -> Bool) -> URL? {
        for path in candidates where path.hasPrefix("/") {
            let root = URL(filePath: path).standardizedFileURL
            let required = ["scripts/auto-update.sh", "Makefile", ".git"]
            if required.allSatisfy({ exists(root.appending(path: $0).path(percentEncoded: false)) }) {
                return root
            }
        }
        return nil
    }
}
