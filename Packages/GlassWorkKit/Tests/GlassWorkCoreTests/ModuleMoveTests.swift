import Foundation
@testable import GlassWorkCore
import Testing

struct ModuleMoveTests {
    /// Overview, CPU and Memory in the bar; Disk and Network in the list; GPU off.
    private func settings() -> AppSettings {
        AppSettings(modules: [
            ModuleSettings(id: .overview, mode: .menuBar, style: .figure),
            ModuleSettings(id: .cpu, mode: .menuBar, style: .graph),
            ModuleSettings(id: .memory, mode: .menuBar, style: .figure),
            ModuleSettings(id: .disk, mode: .hubOnly, style: .figure),
            ModuleSettings(id: .network, mode: .hubOnly, style: .figure),
            ModuleSettings(id: .gpu, mode: .off, style: .figure),
        ])
    }

    private func ids(_ settings: AppSettings, _ mode: ModuleMode) -> [ModuleID] {
        settings.modules.filter { $0.mode == mode }.map(\.id)
    }

    @Test func movesWithinAGroupBeforeATarget() {
        var settings = settings()
        settings.move([.memory], to: .menuBar, before: .overview)
        #expect(ids(settings, .menuBar) == [.memory, .overview, .cpu])
    }

    @Test func movesToTheEndOfItsGroup() {
        var settings = settings()
        settings.move([.overview], to: .menuBar)
        #expect(ids(settings, .menuBar) == [.cpu, .memory, .overview])
    }

    @Test func movesBetweenGroupsBeforeATarget() {
        var settings = settings()
        settings.move([.gpu], to: .hubOnly, before: .network)
        #expect(ids(settings, .hubOnly) == [.disk, .gpu, .network])
        #expect(ids(settings, .off).isEmpty)
    }

    @Test func movesToTheEndOfAnotherGroup() {
        var settings = settings()
        settings.move([.cpu], to: .hubOnly)
        #expect(ids(settings, .hubOnly) == [.disk, .network, .cpu])
        #expect(ids(settings, .menuBar) == [.overview, .memory])
    }

    @Test func keepsStyleAndOptionsOfAMovedModule() {
        var settings = settings()
        settings.update(.cpu) { $0.options["graphMinutes"] = "5" }
        settings.move([.cpu], to: .off)
        #expect(settings.module(.cpu)?.style == .graph)
        #expect(settings.module(.cpu)?.options == ["graphMinutes": "5"])
        #expect(settings.module(.cpu)?.mode == .off)
    }

    @Test func fillsAnEmptyGroup() {
        var settings = AppSettings(modules: [
            ModuleSettings(id: .cpu, mode: .menuBar, style: .figure),
            ModuleSettings(id: .disk, mode: .menuBar, style: .figure),
        ])
        settings.move([.disk], to: .off)
        #expect(ids(settings, .off) == [.disk])
    }

    @Test func movingSeveralKeepsTheirOrder() {
        var settings = settings()
        settings.move([.memory, .overview], to: .off, before: .gpu)
        #expect(ids(settings, .off) == [.overview, .memory, .gpu])
    }

    @Test func droppingARowOnItsOwnPlaceChangesNothing() {
        var settings = settings()
        let before = settings.modules
        settings.move([.cpu], to: .menuBar, before: .cpu)
        #expect(settings.modules == before)
    }

    @Test func movingToTheSameGroupEndAgainChangesNothing() {
        var settings = settings()
        let before = settings.modules
        settings.move([.memory], to: .menuBar)
        #expect(settings.modules == before)
    }

    @Test func anUnknownTargetMeansTheEnd() {
        var settings = settings()
        settings.move([.overview], to: .hubOnly, before: .battery)
        #expect(ids(settings, .hubOnly) == [.disk, .network, .overview])
    }

    @Test func noModulesMeansNothing() {
        var settings = settings()
        let before = settings.modules
        settings.move([], to: .off)
        settings.move([.battery], to: .off)
        #expect(settings.modules == before)
    }
}
