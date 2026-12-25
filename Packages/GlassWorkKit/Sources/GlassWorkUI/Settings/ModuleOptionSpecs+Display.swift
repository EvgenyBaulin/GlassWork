import GlassWorkCore

extension ModuleOptionSpec {
    static var hardwareDisplay: [ModuleOptionSpec] {
        let charts: [ModuleID] = [.cpu, .memory, .disk, .network, .gpu, .sensors, .fans]
        return charts.map { toggle($0, ItemOption.showsHistory, "Show history", "Показывать график", fallback: true) }
            + [.memory, .disk, .network, .sensors, .fans].map { graphSpan($0) }
            + [
                option(.fans, ModuleOption.fanFigure, "Fan speeds", "Скорость вентиляторов", .choice([
                    OptionChoice("average", "Average"), OptionChoice(ModuleOption.eachFan, "Each fan"),
                ]), fallback: "average"),
                toggle(.overview, ItemOption.showsGPU, "Show GPU", "Показывать видеокарту", fallback: true),
                toggle(
                    .battery,
                    ItemOption.showsBatteryState,
                    "Show battery state",
                    "Показывать, идёт ли зарядка",
                    fallback: true
                ),
                toggle(
                    .battery,
                    ItemOption.showsBatteryTime,
                    "Show remaining time",
                    "Показывать оставшееся время",
                    fallback: true
                ),
                toggle(
                    .battery,
                    ItemOption.showsBatteryHealth,
                    "Show battery health",
                    "Показывать износ аккумулятора",
                    fallback: true
                ),
                toggle(
                    .deviceBatteries,
                    ItemOption.showsBatteryState,
                    "Show battery state",
                    "Показывать, идёт ли зарядка",
                    fallback: true
                ),
                toggle(
                    .deviceBatteries,
                    ItemOption.showsDeviceComponents,
                    "Show left, right and case",
                    "Показывать левый, правый и кейс",
                    fallback: false
                ),
                toggle(
                    .deviceBatteries,
                    ItemOption.hidesDisconnectedDevices,
                    "Hide disconnected accessories",
                    "Скрывать отключённые аксессуары",
                    fallback: true
                ),
                toggle(
                    .cpu,
                    ItemOption.topAppsProcesses,
                    "Show individual processes",
                    "Показывать отдельные процессы",
                    fallback: false,
                    isAdvanced: true
                ),
                toggle(
                    .cpu,
                    ItemOption.normalizesCPU,
                    "Normalize CPU to all cores",
                    "Считать загрузку от всех ядер",
                    fallback: false,
                    isAdvanced: true
                ),
                toggle(
                    .cpu,
                    ItemOption.appsShowsCPU,
                    "Apps: CPU column",
                    "Приложения: показывать нагрузку на процессор",
                    fallback: true,
                    isAdvanced: true
                ),
                toggle(
                    .cpu,
                    ItemOption.appsShowsMemory,
                    "Apps: memory column",
                    "Приложения: показывать занятую память",
                    fallback: true,
                    isAdvanced: true
                ),
                toggle(
                    .cpu,
                    ItemOption.appsShowsHistory,
                    "Apps: history column",
                    "Приложения: показывать график нагрузки",
                    fallback: true,
                    isAdvanced: true
                ),
                option(
                    .cpu,
                    ItemOption.appsHistoryMinutes,
                    "Apps history period",
                    "За какое время график приложений",
                    .choice([
                        OptionChoice("15", "15 minutes"), OptionChoice("60", "1 hour"), OptionChoice("240", "4 hours"),
                    ]),
                    fallback: "60",
                    isAdvanced: true
                ),
                option(.cpu, ItemOption.appsSort, "Apps page sorting", "Сортировка на странице приложений", .choice([
                    OptionChoice("cpu", "CPU"), OptionChoice("memory", "Memory"),
                ]), fallback: "memory", isAdvanced: true),
            ]
    }
}
