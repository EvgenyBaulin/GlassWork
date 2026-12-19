import AppKit
import SwiftUI

enum KeyboardNavigationKey {
    case upward, downward, left, right, activate, escape

    init?(keyCode: UInt16) {
        switch keyCode {
        case 126: self = .upward
        case 125: self = .downward
        case 123: self = .left
        case 124: self = .right
        case 36, 76: self = .activate
        case 53: self = .escape
        default: return nil
        }
    }

    init?(key: KeyEquivalent) {
        switch key {
        case .upArrow: self = .upward
        case .downArrow: self = .downward
        case .leftArrow: self = .left
        case .rightArrow: self = .right
        case .return: self = .activate
        case .escape: self = .escape
        default: return nil
        }
    }
}

/// Shared routing for SwiftUI focus and the AppKit field editor.
@MainActor
struct KeyboardNavigationInput {
    let navigation: KeyboardNavigationState
    var columns = 1
    var horizontal = false
    var searchField = false
    var onEscape: (() -> Void)?

    func handle(_ key: KeyboardNavigationKey, editing: Bool, option: Bool = false) -> Bool {
        // Modified arrows belong to text editing and system navigation. Option-Return keeps row semantics.
        guard !option || key == .activate else { return false }
        if key == .escape {
            guard let onEscape else { return false }
            onEscape()
            return true
        }
        guard !editing || searchField else { return false }
        switch key {
        case .upward: return navigation.moveVertically(-1, columns: columns)
        case .downward: return navigation.moveVertically(1, columns: columns)
        case .left, .right:
            guard horizontal, !editing else { return false }
            return navigation.move(key == .left ? -1 : 1)
        case .activate: return navigation.activate()
        case .escape: return false
        }
    }
}
