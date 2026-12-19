import Foundation

public extension SystemMonitor {
    /// Reads the devices' batteries now, unless a read is already running. Opening the panel calls this, as
    /// nothing else reads them when the module is only in the Hub. Whatever happens, the first read ends:
    /// an answer, a failure or the timeout all leave `hasReadDevices` true.
    func readDevices() async {
        guard !isReadingDevices else { return }
        isReadingDevices = true
        defer { isReadingDevices = false }
        lastDevices = Date()
        let reader = deviceReader
        if let read = await AsyncTimeout.run(after: deviceReadTimeout, { await reader() }) {
            deviceBatteries = DeviceBatteryReader.marking(read, previous: deviceBatteries)
        }
        hasReadDevices = true
    }
}
