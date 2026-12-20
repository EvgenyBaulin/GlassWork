import AppKit
import SwiftUI

public extension EnvironmentValues {
    /// Defaults to visible for previews and surfaces without an AppKit window observer.
    @Entry var windowIsVisible = true
}

public extension View {
    /// Shares effective window visibility without replacing the hosting view's root.
    func tracksWindowVisibility() -> some View {
        modifier(WindowVisibilityModifier())
    }
}

private struct WindowVisibilityModifier: ViewModifier {
    @State private var isVisible = true

    func body(content: Content) -> some View {
        content
            .environment(\.windowIsVisible, isVisible)
            .background {
                WindowVisibilityReader(isVisible: $isVisible).frame(width: 0, height: 0)
            }
    }
}

private struct WindowVisibilityReader: NSViewRepresentable {
    @Binding var isVisible: Bool

    func makeNSView(context _: Context) -> VisibilityView {
        let view = VisibilityView()
        view.changed = { isVisible = $0 }
        return view
    }

    func updateNSView(_: VisibilityView, context _: Context) {}

    static func dismantleNSView(_ view: VisibilityView, coordinator _: ()) {
        view.stop()
    }
}

private final class VisibilityView: NSView {
    var changed: ((Bool) -> Void)?
    private var observers: [NSObjectProtocol] = []

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stop()
        if let window {
            let names: [Notification.Name] = [
                NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification,
                NSWindow.didDeminiaturizeNotification, NSWindow.willCloseNotification,
            ]
            observers = names.map { name in
                NotificationCenter.default
                    .addObserver(forName: name, object: window, queue: .main) { [weak self] note in
                        let isClosing = note.name == NSWindow.willCloseNotification
                        MainActor.assumeIsolated { self?.report(isClosing: isClosing) }
                    }
            }
        }
        // Attaching the probe happens during a SwiftUI update; publish after that update returns.
        DispatchQueue.main.async { [weak self] in self?.report() }
    }

    func stop() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
    }

    private func report(isClosing: Bool = false) {
        changed?(
            !isClosing && window?.isVisible == true && window?.isMiniaturized == false
                && window?.occlusionState.contains(.visible) == true
        )
    }
}

/// Keeps the last displayed values while hidden, so observation no longer subscribes to their source.
@MainActor
final class WindowReadings<Value> {
    private var last: Value?

    func value(isVisible: Bool, read: () -> Value) -> Value {
        if !isVisible, let last { return last }
        let value = read()
        last = value
        return value
    }
}

/// A stopped periodic timeline has its initial entry only, preserving the view's identity.
struct VisibleTimelineSchedule: TimelineSchedule {
    var isVisible: Bool
    var interval: TimeInterval = 1

    func entries(from startDate: Date, mode: Mode) -> AnySequence<Date> {
        isVisible
            ? AnySequence(PeriodicTimelineSchedule(from: startDate, by: interval).entries(from: startDate, mode: mode))
            : AnySequence([startDate])
    }
}
