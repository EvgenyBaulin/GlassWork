import Foundation
@testable import GlassWorkCore
import Testing

@MainActor
struct WelcomeFlowTests {
    /// Stands in for the login item: every call the welcome makes to it.
    private final class LoginItem {
        var calls: [Bool] = []
    }

    private func store(welcomeCompleted: Bool = false) -> SettingsStore {
        let folder = FileManager.default.temporaryDirectory.appending(path: "GlassWorkFlow-\(UUID().uuidString)")
        let store = SettingsStore(file: SettingsFile(url: folder.appending(path: "settings.json")))
        if welcomeCompleted {
            store.update { $0.welcomeCompleted = true }
        }
        return store
    }

    private func flow(_ store: SettingsStore, _ item: LoginItem, isOn: Bool = false) -> WelcomeFlow {
        WelcomeFlow(store: store, isLaunchAtLoginOn: isOn) { item.calls.append($0) }
    }

    @Test func aFirstRunStartsWithMyMacAndLaunchAtLogin() {
        let flow = flow(store(), LoginItem())
        #expect(flow.step == .welcome)
        #expect(flow.sets == [.mac])
        #expect(flow.launchAtLogin)
    }

    @Test(arguments: WelcomeFlow.Step.allCases.filter { $0 != .done })
    func skipNeverTouchesLaunchAtLogin(step: WelcomeFlow.Step) {
        let store = store()
        let item = LoginItem()
        let flow = flow(store, item)
        flow.sets = [.mac, .day]
        while flow.step != step {
            flow.next()
        }
        flow.skip()
        #expect(item.calls.isEmpty)
        #expect(store.settings.welcomeCompleted)
    }

    @Test func leavingEarlyByFinishIsASkip() {
        let item = LoginItem()
        flow(store(), item).finish()
        #expect(item.calls.isEmpty)
    }

    @Test(arguments: [true, false])
    func theLastStepAppliesTheCheckbox(isTicked: Bool) {
        let store = store()
        let item = LoginItem()
        let flow = flow(store, item)
        flow.next()
        flow.next()
        #expect(flow.step == .done)
        flow.launchAtLogin = isTicked
        flow.finish()
        #expect(item.calls == [isTicked])
        #expect(store.settings.welcomeCompleted)
    }

    @Test func theAccessStepIsLeftOutWhenNothingNeedsAccess() {
        let flow = flow(store(), LoginItem())
        flow.next()
        #expect(!flow.needsAccess)
        flow.next()
        #expect(flow.step == .done)
        flow.back()
        #expect(flow.step == .sets)
    }

    @Test func theAccessStepFollowsWhatWasTicked() {
        let flow = flow(store(), LoginItem())
        flow.next()
        flow.sets.insert(.day)
        flow.next()
        #expect(flow.step == .access)
        flow.next()
        #expect(flow.step == .done)
        flow.back()
        #expect(flow.step == .access)
        flow.back()
        #expect(flow.step == .sets)
        flow.back()
        flow.back()
        #expect(flow.step == .welcome)
    }

    @Test func theMacSetPutsBatteryInTheMenuBarAndLeavesUpdatesOff() {
        let store = store()
        let flow = flow(store, LoginItem())
        flow.next()
        flow.next()
        for id in [ModuleID.overview, .cpu, .memory, .battery] {
            #expect(store.settings.module(id)?.mode == .menuBar)
        }
        #expect(store.settings.module(.updates)?.mode == .off)
        #expect(!store.settings.dock.isEnabled)
    }

    @Test func untickingAfterGoingBackTakesTheCardAway() {
        let store = store()
        let before = store.settings.module(.git)
        let flow = flow(store, LoginItem())
        flow.next()
        flow.sets = [.mac, .developer]
        flow.next()
        #expect(store.settings.module(.git)?.mode == .menuBar)
        #expect(flow.step == .access)
        flow.back()
        #expect(flow.step == .sets)
        flow.sets = [.mac]
        flow.next()
        #expect(store.settings.module(.git) == before)
    }

    @Test(arguments: [true, false])
    func shownAgainItChangesNothing(isLaunchAtLoginOn: Bool) {
        let store = store(welcomeCompleted: true)
        let before = store.settings
        let item = LoginItem()
        let flow = flow(store, item, isOn: isLaunchAtLoginOn)
        #expect(flow.sets.isEmpty)
        #expect(flow.launchAtLogin == isLaunchAtLoginOn)
        flow.next()
        flow.next()
        flow.finish()
        #expect(store.settings == before)
        #expect(item.calls == [isLaunchAtLoginOn])
    }
}
