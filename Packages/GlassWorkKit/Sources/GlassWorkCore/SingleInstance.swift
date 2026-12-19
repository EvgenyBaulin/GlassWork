import Foundation

/// Decides whether another copy of the app is already running, so a second launch can hand over and quit.
public enum SingleInstance {
    public struct Candidate: Sendable, Equatable {
        public let processID: Int32
        public let isTerminated: Bool

        public init(processID: Int32, isTerminated: Bool) {
            self.processID = processID
            self.isTerminated = isTerminated
        }
    }

    /// The live process of the same app other than this one, if any. A process that is already shutting down
    /// does not count: a relaunch starts the new copy right after the old one is gone.
    public static func other(currentPID: Int32, among candidates: [Candidate]) -> Int32? {
        candidates.first { $0.processID != currentPID && !$0.isTerminated }?.processID
    }
}
