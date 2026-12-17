import Foundation

struct MemoryPressureSample: Sendable, Equatable {
    let percentage: Double
    let level: MemoryPressure

    init(availablePercent: Int, level: Int) {
        percentage = Double(100 - min(max(availablePercent, 0), 100))
        self.level = MemoryPressure(level: level)
    }
}

enum MemoryPressureReader {
    static func sample() -> MemoryPressureSample? {
        guard let available = Sysctl.int("kern.memorystatus_level") else { return nil }
        return MemoryPressureSample(
            availablePercent: available,
            level: Sysctl.int("kern.memorystatus_vm_pressure_level") ?? 1
        )
    }
}
