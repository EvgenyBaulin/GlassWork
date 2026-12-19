import Foundation

public enum SecondTickDemand {
    public static func modules(shown: Set<ModuleID>, data: EverydayData, paused: Bool) -> Set<ModuleID> {
        guard !paused else { return [] }
        var needed: Set<ModuleID> = [.endsIn]
        if data.stopwatch.isRunning { needed.insert(.stopwatch) }
        if data.timers.contains(where: { !$0.isPaused }) { needed.insert(.timers) }
        return shown.intersection(needed)
    }
}
