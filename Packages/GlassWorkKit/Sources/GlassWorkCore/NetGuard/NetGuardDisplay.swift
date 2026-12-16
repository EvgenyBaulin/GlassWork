import Foundation
import NetGuardCore

/// Why the network filter does not protect traffic right now.
public enum NetGuardFilterIssue: Equatable, Sendable {
    case notInstalled, awaitingApproval, failed, notResponding
    /// Installed, but switched off in System Settings.
    case filterOff
}

/// What the UI shows: the guard state, overridden by a filter problem unless protection is off.
public enum NetGuardDisplay: Equatable, Sendable {
    case allowed, checking, off
    case blocked(BlockReason)
    case unprotected(NetGuardFilterIssue)

    public init(state: GuardState, filterIssue: NetGuardFilterIssue?) {
        if state != .off, let filterIssue {
            self = .unprotected(filterIssue)
            return
        }
        switch state {
        case .off: self = .off
        case .allowed: self = .allowed
        case .checking: self = .checking
        case let .blocked(reason): self = .blocked(reason)
        }
    }

    public var isBlocked: Bool {
        if case .blocked = self {
            true
        } else {
            false
        }
    }
}
