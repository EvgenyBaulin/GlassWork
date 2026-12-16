import Foundation
import os

// @unchecked: the sequence is inside `lock`, and `write` is only called with the lock held.
/// Writes what `FilterEngine.apply` asks to persist, outside the engine's lock, in adoption order: a
/// write whose sequence is not newer than the last one done is skipped, so an older snapshot never
/// replaces a newer one when two applies finish in the other order.
public final class SnapshotWriter: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock<UInt64>(initialState: 0)
    private let write: (FilterCore.Persist) -> Void

    public init(write: @escaping (FilterCore.Persist) -> Void) {
        self.write = write
    }

    /// Returns whether it was written.
    @discardableResult
    public func persist(_ persist: FilterCore.Persist?, sequence: UInt64) -> Bool {
        guard let persist else { return false }
        let write = write
        return lock.withLockUnchecked { last in
            guard sequence > last else { return false }
            last = sequence
            write(persist)
            return true
        }
    }
}
