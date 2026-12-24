import Foundation
@testable import GlassWorkCore
import Testing

struct IslandOpeningTests {
    private let now = IslandFixtures.now

    @Test(arguments: [IslandOpenMode.hover, .hoverOrClick], [0.0, 0.3, 1.5])
    func hoverRespectsDelay(mode: IslandOpenMode, delay: Double) {
        var state = IslandLifecycle(openMode: mode, hoverDelay: delay)
        state.opensWidgets = true
        state.eventsChanged(hasEvents: true)
        state.pointerEntered(at: now)
        #expect(state.nextDeadline == now.addingTimeInterval(delay))
        state.tick(at: now.addingTimeInterval(delay - 0.001))
        #expect(state.phase == .compact)
        state.tick(at: now.addingTimeInterval(delay))
        #expect(state.phase == .expanded)
    }

    @Test(arguments: [IslandOpenMode.hover, .hoverOrClick])
    func hoverOpensMiniWidgetsAndLeavingCancelsPendingOpen(mode: IslandOpenMode) {
        var state = IslandLifecycle(openMode: mode)
        state.opensWidgets = true
        state.pointerEntered(at: now)
        state.tick(at: now.addingTimeInterval(0.15))
        #expect(state.phase == .peek)
        state.pointerExited(at: now.addingTimeInterval(0.2))
        state.tick(at: now.addingTimeInterval(1))
        #expect(state.phase == .idle)
        state.pointerEntered(at: now.addingTimeInterval(1))
        state.tick(at: now.addingTimeInterval(1.3))
        #expect(state.phase == .expanded)
    }

    @Test(arguments: IslandOpenMode.allCases)
    func clicksRespectTheOpeningMode(mode: IslandOpenMode) {
        var state = IslandLifecycle(openMode: mode)
        state.opensWidgets = true
        state.clicked()
        #expect(state.phase == (mode == .hover ? .idle : .expanded))
        state.escape()
        state.eventsChanged(hasEvents: true)
        state.clicked()
        #expect(state.phase == (mode == .hover ? .compact : .expanded))
    }

    @Test(arguments: [IslandOpenMode.click, .hoverOrClick], ["outside", "escape"])
    func explicitDismissal(mode: IslandOpenMode, action: String) {
        var state = IslandLifecycle(openMode: mode)
        state.eventsChanged(hasEvents: true)
        state.clicked()
        if action == "outside" { state.clickedOutside() } else { state.escape() }
        #expect(state.phase == .compact)
        state.tick(at: now.addingTimeInterval(100))
        #expect(state.phase == .compact)
    }

    @Test func clickModeIgnoresHoverAndStaysOpenAfterPointerLeaves() {
        var state = IslandLifecycle(openMode: .click)
        state.eventsChanged(hasEvents: true)
        state.pointerEntered(at: now)
        state.tick(at: now.addingTimeInterval(100))
        #expect(state.phase == .compact)
        state.clicked()
        state.pointerExited(at: now)
        #expect(state.nextDeadline == nil)
        state.tick(at: now.addingTimeInterval(100))
        #expect(state.phase == .expanded)
    }

    @Test(arguments: [IslandOpenMode.hover, .hoverOrClick])
    func leavingHasGraceAndReentryCancelsIt(mode: IslandOpenMode) {
        var state = IslandLifecycle(openMode: mode)
        state.eventsChanged(hasEvents: true)
        state.pointerEntered(at: now)
        state.tick(at: now.addingTimeInterval(0.3))
        state.pointerExited(at: now.addingTimeInterval(1))
        state.pointerExited(at: now.addingTimeInterval(1.5))
        #expect(state.nextDeadline == now.addingTimeInterval(2))
        state.tick(at: now.addingTimeInterval(1.999))
        #expect(state.phase == .expanded)
        state.pointerEntered(at: now.addingTimeInterval(1.999))
        #expect(state.nextDeadline == nil)
        state.pointerExited(at: now.addingTimeInterval(3))
        state.tick(at: now.addingTimeInterval(4))
        #expect(state.phase == .compact)
    }

    @Test(arguments: IslandOpenMode.allCases, [true, false])
    func automaticExpansionTimesOut(mode: IslandOpenMode, enabled: Bool) {
        var state = IslandLifecycle(openMode: mode)
        state.automaticallyExpands = enabled
        state.expandedDuration = 8
        state.eventsChanged(hasEvents: true)
        state.eventArrived(at: now)
        #expect(state.phase == (enabled ? .expanded : .compact))
        if enabled {
            state.eventArrived(at: now.addingTimeInterval(7))
            #expect(state.nextDeadline == now.addingTimeInterval(8))
            state.tick(at: now.addingTimeInterval(7.999))
            #expect(state.phase == .expanded)
            state.tick(at: now.addingTimeInterval(8))
            #expect(state.phase == .compact)
        }
    }

    @Test func disablingAutoExpansionDismissesOnlyAnAutomaticCard() {
        var state = IslandLifecycle(openMode: .click)
        state.eventsChanged(hasEvents: true)
        state.automaticallyExpands = true
        state.eventArrived(at: now)
        state.setAutomaticExpansion(false)
        #expect(state.phase == .compact)
        state.clicked()
        state.setAutomaticExpansion(false)
        #expect(state.phase == .expanded)
    }

    @Test func applyingAModeCancelsThePreviousHoverDeadline() {
        var settings = IslandSettings()
        settings.openMode = .hover
        var state = IslandLifecycle(openMode: .click)
        state.apply(settings)
        state.pointerEntered(at: now)
        settings.openMode = .click
        state.apply(settings)
        state.tick(at: now.addingTimeInterval(10))
        #expect(state.phase == .idle)
        #expect(state.nextDeadline == nil)
    }
}
