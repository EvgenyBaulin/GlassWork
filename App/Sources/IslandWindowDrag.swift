import AppKit
import GlassWorkCore
import GlassWorkUI

/// Places a window by dragging it to the island. It is fed by the island's own pointer monitors and does nothing
/// until a button is held and the pointer has come to the top middle of the screen; only then is the front
/// window read through Accessibility, to see whether it travels with the pointer. It never asks for access.
@MainActor
final class IslandWindowDrag {
    /// The front window is not read more often than this while it is being watched.
    private static let readInterval = Duration.milliseconds(40)
    /// The card stays while the pointer strays this far from it.
    private static let slack = 12.0

    private let store: IslandStore
    private let tiles: WindowTilesController
    private var first: TileDragSample?
    private var verdict = TileDragRule.Verdict.undecided
    private var isCancelled = false
    private var probe: Task<Void, Never>?
    private var lastRead: ContinuousClock.Instant?
    /// Moves on with every press, so that a late answer about an earlier drag is dropped.
    private var generation = 0
    private var geometry: IslandGeometry?
    private var escapeMonitors: [Any] = []

    init(store: IslandStore, tiles: WindowTilesController) {
        self.store = store
        self.tiles = tiles
    }

    func handle(_ type: NSEvent.EventType, geometry: IslandGeometry?, pressChangeCount: Int) {
        switch type {
        case .leftMouseDown:
            reset()
        case .leftMouseUp:
            release()
        case .leftMouseDragged:
            self.geometry = geometry
            dragged(pressChangeCount: pressChangeCount)
        default:
            break
        }
    }

    func reset() {
        generation &+= 1
        probe?.cancel()
        probe = nil
        lastRead = nil
        first = nil
        verdict = .undecided
        isCancelled = false
        close()
    }

    private func dragged(pressChangeCount: Int) {
        guard !isCancelled, let geometry, tiles.offersDragToIsland else { return }
        let location = NSEvent.mouseLocation
        if store.windowDrop != nil {
            track(location)
            return
        }
        guard verdict != .other, TileDropGrid.watchZone(notch: geometry.notch).contains(location) else { return }
        // A drag session means files or text; the Shelf card has those.
        guard NSPasteboard(name: .drag).changeCount == pressChangeCount else {
            verdict = .other
            return
        }
        if verdict == .window {
            openIfNear(location)
        } else {
            readWindow(pressChangeCount: pressChangeCount)
        }
    }

    private func readWindow(pressChangeCount: Int) {
        let now = ContinuousClock.now
        guard probe == nil, lastRead.map({ $0.duration(to: now) >= Self.readInterval }) ?? true,
              Accessibility.isTrusted,
              let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        else { return }
        lastRead = now
        let generation = generation
        let height = tiles.primaryHeight
        probe = Task { [weak self] in
            let frame = await WindowAccessibility.shared.frame(pid: pid, primaryHeight: height)
            guard let self, self.generation == generation, !Task.isCancelled else { return }
            probe = nil
            judge(frame, isDragSession: NSPasteboard(name: .drag).changeCount != pressChangeCount)
        }
    }

    private func judge(_ frame: CGRect?, isDragSession: Bool) {
        guard let frame else {
            verdict = .other
            return
        }
        let location = NSEvent.mouseLocation
        let sample = TileDragSample(pointer: location, window: frame)
        guard let first else {
            first = sample
            return
        }
        verdict = TileDragRule.verdict(first: first, now: sample, isDragSession: isDragSession)
        if verdict == .window, NSEvent.pressedMouseButtons & 1 != 0 {
            openIfNear(location)
        }
    }

    private func openIfNear(_ location: CGPoint) {
        guard let geometry, TileDropGrid.openZone(notch: geometry.notch).contains(location) else { return }
        store.showWindowDrop(highlighting: nil)
        watchEscape()
    }

    private func track(_ location: CGPoint) {
        guard let geometry, let current = store.windowDrop else { return }
        let height = geometry.notch.height
        let card = geometry.expandedFrame(size: TileDropGrid.cardSize(notchHeight: height))
        // The top edge of the screen is the card's own, so the slack above it covers a pointer pushed there.
        guard card.insetBy(dx: -Self.slack, dy: -Self.slack).contains(location) else {
            close()
            return
        }
        let layout = TileDropGrid.layout(at: location, card: card, notchHeight: height)
        guard layout != current.highlighted else { return }
        store.showWindowDrop(highlighting: layout)
        if let layout {
            tiles.previewDrop(layout, at: screenPoint(geometry))
        } else {
            tiles.endDropPreview()
        }
    }

    private func release() {
        if let geometry, store.windowDrop != nil {
            track(NSEvent.mouseLocation)
            if let layout = store.windowDrop?.highlighted {
                tiles.drop(layout, at: screenPoint(geometry))
            }
        }
        reset()
    }

    /// A point inside the screen the island is on.
    private func screenPoint(_ geometry: IslandGeometry) -> CGPoint {
        CGPoint(x: geometry.notch.midX, y: geometry.notch.maxY - 1)
    }

    private func close() {
        for monitor in escapeMonitors {
            NSEvent.removeMonitor(monitor)
        }
        escapeMonitors = []
        guard store.windowDrop != nil else { return }
        store.endWindowDrop()
        tiles.endDropPreview()
    }

    /// Only while the card is open. Accessibility, which the card requires, also lets keys of other apps be seen.
    private func watchEscape() {
        guard escapeMonitors.isEmpty else { return }
        let global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return }
            MainActor.assumeIsolated { self?.cancel() }
        }
        let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return event }
            MainActor.assumeIsolated { self?.cancel() }
            return nil
        }
        escapeMonitors = [global, local].compactMap(\.self)
    }

    /// Stays closed until the button is released.
    private func cancel() {
        isCancelled = true
        close()
    }
}
