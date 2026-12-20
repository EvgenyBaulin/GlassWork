import AppKit
import GlassWorkCore

/// Showing and hiding: auto-hide and an app in full screen.
extension DockController {
    func fullScreenChanged(_ covered: Bool) {
        guard covered != isFullScreenFront else { return }
        isFullScreenFront = covered
        watchPointer(state.settings.autoHides || covered)
        if covered {
            hiding?.cancel()
            hiding = nil
            state.openCard = nil
            if let window, model.hasCard(from: window) { model.closePanels() }
            isRevealed = false
            place()
        } else {
            updateReveal()
            place()
        }
    }

    func watchPointer(_ wanted: Bool) {
        guard wanted != pointerWatcher.isWatching else { return }
        guard wanted else {
            pointerWatcher.stop()
            hiding?.cancel()
            hiding = nil
            isRevealed = true
            return
        }
        pointerWatcher.start()
    }

    /// Slides in at once. Slides out late, so a pointer crossing the gap does not chase the bar.
    func updateReveal() {
        guard let window, let screen else { return }
        let settings = state.settings
        let point = NSEvent.mouseLocation
        let wanted = DockAutoHide.isRevealed(
            autoHides: settings.autoHides || isFullScreenFront,
            wasRevealed: isRevealed,
            // Transparent room reserved for a bouncing icon must not keep auto-hide held after launch.
            isOverDock: DockAutoHide.isOver(point, frame: frame(for: requested, on: screen)),
            touchesEdge: DockAutoHide.touchesEdge(
                point,
                barFrame: frame(for: .rest, on: screen),
                position: settings.position,
                screen: screen.frame
            ),
            isHeld: pointerWatcher.isMenuOpen || requested == .folder || !state.launching.isEmpty
                || model.hasCard(from: window),
            isFullScreen: isFullScreenFront
        )
        if wanted {
            hiding?.cancel()
            hiding = nil
            if !isRevealed {
                isRevealed = true
                place(sliding: true)
            }
        } else if isRevealed, hiding == nil {
            hiding = Task { [weak self] in
                try? await Task.sleep(for: DockAutoHide.hideDelay)
                guard let self, !Task.isCancelled else { return }
                hiding = nil
                isRevealed = false
                place(sliding: true)
            }
        }
    }
}

extension DockController {
    /// How large a card may be above (or beside) the bar on this screen.
    func cardRoom(settings: DockSettings, bar: CGRect, visible: CGRect) -> CGSize {
        let reach = DockBarLayout.growth(settings) + DockBarLayout.folderCardGap
        let isVertical = settings.position.isVertical
        let barEdge: Double? = switch settings.position {
        case .bottom: bar.maxY + reach
        case .left: bar.maxX + reach
        case .right: bar.minX - reach
        }
        return CGSize(
            width: ScreenFit.maxCardWidth(
                visible: visible, barEdge: barEdge, isVertical: isVertical, atRight: settings.position == .right
            ),
            height: ScreenFit.maxCardHeight(visible: visible, barEdge: barEdge, isVertical: isVertical)
        )
    }
}
