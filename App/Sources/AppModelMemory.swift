import GlassWorkCore
import GlassWorkUI

extension AppModel {
    /// One reaction to low memory for the whole app: every cache that can be rebuilt is emptied, then freed
    /// pages go back to the system. Runs off the main thread; the main-actor caches hop back by themselves.
    func registerMemoryPressureHandling() {
        UIMemoryCaches.registerForMemoryPressure()
        MemoryReliefCenter.register { [clipboard = monitor.clipboard] in clipboard.releaseCaches() }
        MemoryReliefCenter.start()
    }
}
