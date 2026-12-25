import AppKit
import GlassWorkCore
import QuartzCore

/// Showing and hiding: auto-hide and an app in full screen.
extension DockController {
    func fullScreensChanged(_ covered: Set<UInt32>) {
        guard covered != coveredDisplays else { return }
        coveredDisplays = covered
        updateReveal()
    }

    func cancelRevealWakeup() {
        revealWakeup?.cancel()
        revealWakeup = nil
        scheduledReveal = nil
    }

    /// Called by pointer, popup, display and Space events, or the one pending deadline. No idle polling.
    func updateReveal() {
        guard let window else { return }
        let screens = NSScreen.screens
        var input = DockRevealState.Input(pointer: NSEvent.mouseLocation, displays: screens.map {
            DockRevealDisplay(
                id: $0.dockDisplayID,
                frame: $0.frame,
                isFullScreen: coveredDisplays.contains($0.dockDisplayID)
            )
        })
        input.position = state.settings.position
        input.autoHides = state.settings.autoHides
        input.separateSpaces = NSScreen.screensHaveSeparateSpaces
        input.pauseReasons = model.pauseReasons
        // Global mouse monitors run on every move in any app, so only while a move can matter.
        if !model.pauseReasons.isPaused, DockAutoHide.needsPointer(
            autoHides: input.autoHides, displays: input.displays, separateSpaces: input.separateSpaces
        ) {
            pointerWatcher.start()
        } else {
            pointerWatcher.stop()
        }
        if let screen {
            // Launch bounce reserves extra transparent room; it must not become a pointer hold zone.
            input.dockFrame = frame(for: requested, on: screen)
        }
        input.holds = revealHolds(in: window)
        let previousDisplay = reveal.displayID
        let previousFullScreen = isFullScreenFront
        let elapsed = revealClock.duration(to: .now).components
        let now = Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
        reveal.update(input, now: now, timing: revealTiming)
        isFullScreenFront = coveredDisplays.contains(reveal.displayID ?? 0)
        if isFullScreenFront, !previousFullScreen, !reveal.isRevealed {
            state.openCard = nil
            if model.hasCard(from: window) { model.closePanels() }
        }
        let changed = isRevealed != reveal.isRevealed
        isRevealed = reveal.isRevealed
        if changed || previousDisplay != reveal.displayID || previousFullScreen != isFullScreenFront {
            // A display transfer starts behind the destination edge, never across the desktop.
            if previousDisplay != reveal.displayID, let screen {
                window.orderOut(nil)
                window.setFrame(frame(for: space, on: screen, isRevealed: false), display: false)
            }
            place(sliding: changed || previousDisplay != reveal.displayID)
        }
        scheduleRevealWakeup(now: now)
    }

    private func revealHolds(in window: NSPanel) -> DockRevealHolds {
        var holds = DockRevealHolds()
        if pointerWatcher.isMenuOpen { holds.insert(.menu) }
        if pointerWatcher.isDragging || isDraggingOut { holds.insert(.drag) }
        if requested == .folder || state.openCard != nil { holds.insert(.popup) }
        if !state.launching.isEmpty { holds.insert(.launch) }
        if model.hasCard(from: window) { holds.insert(.widget) }
        return holds
    }

    private func scheduleRevealWakeup(now: TimeInterval) {
        if scheduledReveal != reveal.pending {
            cancelRevealWakeup()
            if let pending = reveal.pending {
                scheduledReveal = pending
                revealWakeup = Task { [weak self] in
                    do {
                        try await Task.sleep(for: .seconds(max(pending.deadline - now, 0)))
                    } catch { return }
                    guard let self, !Task.isCancelled else { return }
                    scheduledReveal = nil
                    revealWakeup = nil
                    updateReveal()
                }
            }
        }
    }

    /// Sleep and lock share the model's PauseReasons, so waking a still-locked screen cannot restart work.
    func pauseChanged() {
        guard window != nil else { return }
        let paused = model.pauseReasons.isPaused
        model.shortcuts.setActive(.dockAutoHide, !paused)
        folders.setPaused(paused)
        if paused {
            shrink?.cancel()
            expiry?.cancel()
            fullScreen.stop()
            tiles.stop()
            minimized.stop()
        } else {
            refreshRunning()
            fullScreen.start()
            tiles.start()
            minimized.start()
        }
        updateReveal()
    }

    func animateReveal(in window: NSPanel, to target: CGRect, sliding: Bool) {
        let now = ContinuousClock.now
        let continuing = !sliding && revealAnimationDeadline.map { $0 > now } == true
        let animation = continuing ? revealAnimation
            : revealTiming.animation(reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        revealGeneration += 1
        let generation = revealGeneration
        guard sliding || continuing, animation != .immediate, !model.pauseReasons.isPaused else {
            revealAnimationDeadline = nil
            window.alphaValue = 1
            window.setFrame(target, display: true)
            leaveScreenIfHidden()
            return
        }
        if !continuing {
            revealAnimation = animation
            revealAnimationDeadline = now + .seconds(revealTiming.animationDuration)
            if animation == .fade, isRevealed { window.alphaValue = 0 }
        }
        let remaining = now.duration(to: revealAnimationDeadline ?? now).components
        let duration = Double(remaining.seconds) + Double(remaining.attoseconds) / 1e18
        // Reflow during magnification or a bounce must not snap an in-flight transition to its destination.
        if animation == .fade, isRevealed { window.setFrame(target, display: true) }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = max(duration, 0)
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            if animation == .fade {
                window.animator().alphaValue = isRevealed ? 1 : 0
            } else {
                window.alphaValue = 1
                window.animator().setFrame(target, display: true)
            }
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let controller = self, controller.revealGeneration == generation else { return }
                controller.revealAnimationDeadline = nil
                controller.leaveScreenIfHidden()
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

extension NSScreen {
    var dockDisplayID: UInt32 {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}
