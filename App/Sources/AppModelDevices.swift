import GlassWorkCore

extension AppModel {
    /// Keeps the names of accessories that have been seen, so Settings can list them while they are away.
    func rememberDevices() {
        let options = store.settings.module(.deviceBatteries)?.options ?? [:]
        let selection = DeviceSelection(options: options)
        var updated = options
        if let seen = selection.recording(monitor.deviceBatteries) { updated[ItemOption.seenDevices] = seen }
        var ids = (options[ItemOption.seenDeviceIDs] ?? "").split(separator: "\n").map(String.init)
        for device in monitor.deviceBatteries {
            if !ids.contains(device.id) { ids.append(device.id) }
            updated[ItemOption.deviceNamePrefix + device.id] = device.name
        }
        updated[ItemOption.seenDeviceIDs] = ids.joined(separator: "\n")
        guard updated != options else { return }
        store.update { $0.update(.deviceBatteries) { $0.options = updated } }
    }

    /// An empty or missing value means the Mac's own pick.
    func applyHardwareChoices() {
        func chosen(_ module: ModuleID, _ key: String) -> String? {
            store.settings.module(module)?.options[key].flatMap { $0.isEmpty ? nil : $0 }
        }
        monitor.hardwareOptions = Dictionary(uniqueKeysWithValues: HardwareDisplayOptions.modules.map {
            ($0.rawValue, store.settings.module($0)?.options ?? [:])
        })
        monitor.networkInterface = chosen(.network, ItemOption.networkInterface)
        monitor.gpuName = chosen(.gpu, ItemOption.gpuName)
        monitor.volumePath = chosen(.disk, ItemOption.volumePath)
    }

    func configureHardwareWidgetDemand(_ demand: inout MonitorDemand, placed: Set<WidgetKind>, modes: [ModuleID]) {
        demand.gpu = demand.gpu || (modes.contains(.overview)
            && store.settings.module(.overview)?.options[ItemOption.showsGPU] == "true")
        demand.widgetTemperatures = placed.contains(.temperature)
        demand.sensors = demand.sensors || demand.widgetTemperatures
        if demand.widgetTemperatures { demand.sensorDetail = max(demand.sensorDetail, .full) }
    }
}
