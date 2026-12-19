import AppKit
import SwiftUI

/// Intercepts list keys before the field editor consumes them. The monitor belongs to this window only.
struct KeyboardPanelKeys: NSViewRepresentable {
    let enabled: Bool
    let searchField: Bool
    let navigation: KeyboardNavigationState
    let columns: Int
    let horizontal: Bool
    var onEscape: (() -> Void)?
    var onFocus: () -> Void = {}

    func makeNSView(context _: Context) -> KeyView { KeyView() }

    func updateNSView(_ view: KeyView, context _: Context) {
        view.focusSearch = enabled && searchField
        view.focusContent = enabled ? onFocus : nil
        view.handle = enabled ? { [weak view] event in
            let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
            guard modifiers.isEmpty || modifiers == .option,
                  let key = KeyboardNavigationKey(keyCode: event.keyCode) else { return false }
            return KeyboardNavigationInput(
                navigation: navigation, columns: columns, horizontal: horizontal,
                searchField: searchField, onEscape: onEscape
            ).handle(key, editing: view?.window?.firstResponder is NSTextView, option: modifiers == .option)
        } : nil
    }

    static func dismantleNSView(_ view: KeyView, coordinator _: ()) { view.stop() }

    final class KeyView: NSView {
        var handle: ((NSEvent) -> Bool)?
        var focusSearch = false
        var focusContent: (() -> Void)?
        private var monitor: Any?
        private var keyObserver: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard let window else { return }
            keyObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.takeFocus() }
            }
            DispatchQueue.main.async { [weak self] in self?.takeFocus() }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                let handled = MainActor.assumeIsolated {
                    guard let self, let window = self.window, window.isKeyWindow, event.window === window,
                          window.attachedSheet == nil, !self.isHiddenOrHasHiddenAncestor
                    else { return false }
                    return self.handle?(event) == true
                }
                return handled ? nil : event
            }
        }

        private func takeFocus() {
            guard let window, window.isKeyWindow else { return }
            if focusSearch, window.firstResponder is NSTextView { return }
            if focusSearch, let content = window.contentView, let field = searchField(in: content) {
                window.makeFirstResponder(field)
            } else {
                focusContent?()
            }
        }

        private func searchField(in view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.isEditable, field.isEnabled,
               !field.isHiddenOrHasHiddenAncestor { return field }
            return view.subviews.lazy.compactMap { self.searchField(in: $0) }.first
        }

        func stop() {
            if let keyObserver { NotificationCenter.default.removeObserver(keyObserver) }
            keyObserver = nil
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}
