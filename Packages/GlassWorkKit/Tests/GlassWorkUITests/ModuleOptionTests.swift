import AppKit
import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import SnapshotTesting
import SwiftUI
import Testing

/// The table is what Settings and search both show, so it has to agree with the string catalog.
struct OptionTableTests {
    /// Russian text by key, straight from the catalog file.
    private static let catalog: [String: String] = {
        let url = URL(filePath: #filePath)
            .deletingLastPathComponent()
            .appending(path: "../../Sources/GlassWorkUI/Resources/Localizable.xcstrings")
        guard let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let strings = root["strings"] as? [String: Any]
        else { return [:] }
        return strings.compactMapValues { entry in
            let localizations = (entry as? [String: Any])?["localizations"] as? [String: Any]
            let russian = localizations?["ru"] as? [String: Any]
            return (russian?["stringUnit"] as? [String: Any])?["value"] as? String
        }
    }()

    /// Names of products are not translated, so they have no catalog entry.
    private static let productNames = Set(AITool.allCases.map(\.title))

    private func russian(_ key: String) -> String? {
        Self.catalog[key]
    }

    @Test func idsAreUnique() {
        let ids = ModuleOptionSpec.all.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test func topAppsAverageUsesTheSharedChoiceRow() throws {
        let spec = try #require(ModuleOptionSpec.rows(for: .cpu).first { $0.key == ItemOption.topAppsAverage })
        #expect(spec.title == "Average over")
        guard case let .choice(choices) = spec.kind else {
            Issue.record("Averaging needs a choice control")
            return
        }
        #expect(choices.map(\.title) == ["Now", "1 minute", "5 minutes"])
        #expect(choices.map(\.value) == TopAppsAverage.allCases.map(\.rawValue))
        var settings = AppSettings()
        #expect(spec.read(settings) == TopAppsAverage.now.rawValue)
        spec.write(&settings, TopAppsAverage.fiveMinutes.rawValue)
        let options = settings.module(.cpu)?.options ?? [:]
        #expect(TopAppsOptions(options: options).averageOver == .fiveMinutes)
        spec.write(&settings, TopAppsAverage.now.rawValue)
        #expect(settings.module(.cpu)?.options[ItemOption.topAppsAverage] == nil)
    }

    @Test func everyTitleIsInTheCatalogWithTheSameRussian() {
        #expect(!Self.catalog.isEmpty)
        for spec in ModuleOptionSpec.all where !Self.productNames.contains(spec.title) {
            #expect(russian(spec.title) == spec.russian, "\(spec.id)")
        }
    }

    /// What each choice must say in Russian. A key can already exist with another meaning: «Down» is a server
    /// that is down, not a download, so checking that a key exists is not enough.
    private static let choiceRussian: [String: String] = [
        "Average": "Среднее",
        "Each fan": "Каждый вентилятор",
        "15 minutes": "15 минут",
        "Now": "Сейчас",
        "1 minute": "1 минуту",
        "5 minutes": "5 минут",
        "1 MB/s": "1 МБ/с",
        "3 apps": "3 приложения",
        "5 apps": "5 приложений",
        "8 apps": "8 приложений",
        "Automatic": "Автоматически",
        "CPU": "Процессор",
        "Memory": "Память",
        "1 hour": "1 час",
        "1 min": "1 мин",
        "10%": "10%",
        "15 min": "15 мин",
        "5 min": "5 мин",
        "Used": "Занято",
        "Free": "Свободно",
        "Overview panel": "Панель обзора",
        "GlassWork list": "Список GlassWork",
        "2 hours": "2 часа",
        "20%": "20%",
        "30%": "30%",
        "5 hours": "5 часов",
        "Completed items": "Выполненные",
        "Due date": "По сроку",
        "Due today": "На сегодня",
        "Open items": "Открытые",
        "Glass": "Стекло",
        "Hero": "Герой",
        "Hide after 1 day": "Скрывать через день",
        "Hide after 1 week": "Скрывать через неделю",
        "Hide at once": "Скрывать сразу",
        "Manual": "Вручную",
        "No sound": "Без звука",
        "Highest": "Максимум",
        "First found": "Первый найденный",
        "Ping (sound)": "Звон",
        "This week": "Эта неделя",
        "Purr": "Мурлыканье",
        "Submarine": "Субмарина",
        "Title": "По названию",
        "Until turned off": "Пока не выключу",
        "10 s": "10 с",
        "30 s": "30 с",
        "°C": "°C",
        "°F": "°F",
        "1 level": "1 уровень",
        "1 s": "1 с",
        "10 KB/s": "10 КБ/с",
        "100 KB/s": "100 КБ/с",
        "2 levels": "2 уровня",
        "2 s": "2 с",
        "24 hours": "24 часа",
        "3 days": "3 дня",
        "3d 4h": "3д 4ч",
        "4 hours": "4 часа",
        "5 s": "5 с",
        "8 hours": "8 часов",
        "All": "Все",
        "Today": "Сегодня",
        "Overdue": "Просрочено",
        "Flagged": "С флагом",
        "Any time": "Любое время",
        "Bits/s": "Мбит/с",
        "Both": "Оба",
        "By category": "По категориям",
        "Bytes/s": "МБ/с",
        "Charge": "Заряд",
        "Compact": "Компактно",
        "Custom": "Свой",
        "Day, month": "Число, месяц",
        "Down (speed)": "Загрузка",
        "Exact": "Точно",
        "Free space": "Свободное место",
        "Free space %": "Свободно, %",
        "GB": "ГБ",
        "Large": "Большой",
        "Medium (size)": "Средний",
        "Mono": "Моноширинный",
        "Never": "Никогда",
        "Next sunrise or sunset": "Ближайший восход или закат",
        "No grouping": "Без групп",
        "Numbers": "Числа",
        "Pressure": "Давление",
        "Read / write": "Чтение и запись",
        "Running (containers)": "Запущенные",
        "Share": "Проценты",
        "Share + swap": "Проценты + подкачка",
        "Small": "Маленький",
        "Sunrise": "Восход",
        "Sunset": "Закат",
        "System": "Система",
        "regional.system": "Как в macOS",
        "Time left": "Время работы",
        "Up (speed)": "Отдача",
        "Weekday, day, month": "День недели, число, месяц",
    ]

    @Test func everyChoiceSaysWhatItMeans() {
        for spec in ModuleOptionSpec.all {
            guard case let .choice(choices) = spec.kind else { continue }
            for choice in choices where !["ISO 8601", "HEX", "RGB", "HSL", "76:12"].contains(choice.title)
                && !Self.productNames.contains(choice.title)
            {
                #expect(russian(choice.title) == Self.choiceRussian[choice.title], "\(spec.id): \(choice.title)")
            }
        }
    }

    /// Reads the compiled catalog, which hosted test runs do not resolve.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
    func aReusedLabelShowsPlainEnglish() {
        #expect(loc("Down (speed)") == "Download")
        #expect(loc("Up (speed)") == "Upload")
        #expect(loc("Medium (size)") == "Medium")
        #expect(loc("Running (containers)") == "Running")
        #expect(loc("Timeout (ping)") == "Timeout")
        #expect(loc("Ping (sound)") == "Ping")
        #expect(loc("Warn at (share)") == "Warn at")
    }

    @Test func everySystemShortcutNameIsTranslated() {
        for known in SystemShortcut.known where !["Spotlight", "Mission Control"].contains(known.name) {
            #expect(russian(known.name) != nil, "\(known.name)")
        }
    }

    @Test func theDefaultIsNeverStored() {
        for spec in ModuleOptionSpec.all where spec.module != nil && spec.key != ItemOption.lowPercent {
            var settings = AppSettings()
            spec.write(&settings, spec.read(settings))
            #expect(settings == AppSettings(), "\(spec.id)")
        }
    }

    @Test func aChoiceReadsBackAsWritten() {
        for spec in ModuleOptionSpec.all {
            guard case let .choice(choices) = spec.kind else { continue }
            for choice in choices {
                var settings = AppSettings()
                spec.write(&settings, choice.value)
                #expect(spec.read(settings) == choice.value, "\(spec.id)")
            }
        }
    }

    @Test func theBatteryLimitMovesTheItemAndTheNotificationTogether() throws {
        let spec = try #require(ModuleOptionSpec.rows(for: .battery).first { $0.key == ItemOption.lowPercent })
        var settings = AppSettings()
        spec.write(&settings, "25")
        #expect(settings.alerts.lowBatteryPercent == 25)
        #expect(settings.module(.battery)?.options[ItemOption.lowPercent] == "25")
        #expect(spec.read(settings) == "25")
    }

    @Test func advancedRowsAreWhereTheDesignPutsThem() {
        let modules = Set(ModuleOptionSpec.all.filter(\.isAdvanced).compactMap(\.module))
        #expect(modules == [.cpu, .date, .sensors, .wifi])
    }
}

/// What the options do to the menu bar.
@MainActor
struct ItemOptionTests {
    private let memorySample = MemorySample(
        total: 32_000_000_000, app: 10_000_000_000, wired: 2_000_000_000, compressed: 0,
        cached: 0, free: 0, swapUsed: 0, swapTotal: 0, pressure: .warning
    )

    private func battery(charge: Double, charging: Bool = false, onAC: Bool = false) -> BatterySample {
        BatterySample(charge: charge, isCharging: charging, isOnAC: onAC, minutesRemaining: 222)
    }

    @Test func memoryShowsTheChosenFigure() {
        #expect(ItemContent.memory(memorySample, style: .compact, options: [:]).figure == "38%")
        let inGB = [ItemOption.memoryFigure: "gigabytes"]
        #expect(ItemContent.memory(memorySample, style: .compact, options: inGB).figure == "12G")
        let pressure = [ItemOption.memoryFigure: "pressure"]
        #expect(ItemContent.memory(memorySample, style: .compact, options: pressure).figure == loc("Medium"))
    }

    @Test func memoryColoursFollowThePressureUnlessTurnedOff() {
        #expect(ItemContent.memory(memorySample, style: .compact, options: [:]).alert == Palette.orange)
        let off = [ItemOption.colorsByPressure: "false"]
        #expect(ItemContent.memory(memorySample, style: .compact, options: off).alert == nil)
    }

    @Test func networkShowsTheChosenDirection() {
        let sample = NetworkSample(
            download: 2_000_000,
            upload: 500_000,
            interfaces: [.init(name: "en0", download: 2_000_000, upload: 500_000)],
            sessionReceived: 0,
            sessionSent: 0
        )
        let both = ItemContent.network(sample, style: .compact, options: [:])
        #expect(both.figure == "↓ 2M/s")
        #expect(both.secondLine == "↑ 500K/s")
        let upload = ItemContent.network(sample, style: .compact, options: [ItemOption.networkDirection: "upload"])
        #expect(upload.figure == "↑ 500K/s")
        #expect(upload.secondLine == nil)
    }

    @Test func networkCanCountInBits() {
        let sample = NetworkSample(
            download: 1_000_000, upload: 0,
            interfaces: [.init(name: "en0", download: 1_000_000, upload: 0)], sessionReceived: 0, sessionSent: 0
        )
        let item = ItemContent.network(sample, style: .compact, options: [ItemOption.rateUnit: "bits"])
        #expect(item.figure == "↓ 8Mb/s")
    }

    @Test func aSpeedBelowTheLimitReadsAsADash() {
        let sample = NetworkSample(
            download: 5000, upload: 50000,
            interfaces: [.init(name: "en0", download: 5000, upload: 50000)], sessionReceived: 0, sessionSent: 0
        )
        let item = ItemContent.network(sample, style: .compact, options: [ItemOption.hideBelow: "10000"])
        #expect(item.figure == "↓ —")
        #expect(item.secondLine == "↑ 50K/s")
    }

    @Test func batteryCanShowTimeLeft() {
        let item = ItemContent.battery(
            battery(charge: 0.5),
            style: .compact,
            options: [ItemOption.batteryFigure: "timeLeft"]
        )
        #expect(item.figure == "3:42")
    }

    @Test func theBatteryLimitIsTheChosenOne() {
        let limit = [ItemOption.lowPercent: "30"]
        #expect(ItemContent.battery(battery(charge: 0.25), style: .compact, options: limit).alert == Palette.red)
        #expect(ItemContent.battery(battery(charge: 0.25), style: .compact, options: [:]).alert == nil)
    }

    @Test func aFullBatteryOnPowerCanHide() {
        let hide = [ItemOption.hidesWhenFull: "true"]
        #expect(ItemContent.battery(battery(charge: 1, onAC: true), style: .compact, options: hide).isHidden)
        #expect(!ItemContent.battery(battery(charge: 1), style: .compact, options: hide).isHidden)
        #expect(!ItemContent.battery(battery(charge: 1, onAC: true), style: .compact, options: [:]).isHidden)
    }

    @Test func overviewShowsWhatIsTicked() {
        let monitor = SystemMonitor()
        #expect(ItemContent.overview(monitor, options: [:]).figure == "— —")
        let oneOnly = [ItemOption.showsMemory: "false"]
        #expect(ItemContent.overview(monitor, options: oneOnly).figure == "—")
        // The template keeps room for the glyph that says whose number it is.
        #expect(ItemContent.overview(monitor, options: oneOnly).template == "\u{E000}100%")
        let nothing = [ItemOption.showsCPU: "false", ItemOption.showsMemory: "false"]
        #expect(ItemContent.overview(monitor, options: nothing).figure == "—")
    }

    @Test func uptimeFollowsTheFormat() {
        let boot = Date(timeIntervalSince1970: 1_800_000_000)
        let now = boot.addingTimeInterval(76 * 3600 + 12 * 60)
        #expect(ItemContent.uptime(since: boot, now: now, options: [:]).figure == "3d 4h")
        let hours = [ItemOption.uptimeFormat: "hours"]
        #expect(ItemContent.uptime(since: boot, now: now, options: hours).figure == "76:12")
    }

    @Test func timersCanDropTheSeconds() {
        #expect(ItemContent.timers(750, options: [:]).figure == "12:30")
        let item = ItemContent.timers(750, options: [ItemOption.showsSeconds: "false"])
        #expect(item.figure == loc("\(13) min"))
    }

    @Test func endsInCanLeaveTheBarWhenFree() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(ItemContent.endsIn([], at: now, options: [:]).figure == loc("Free"))
        #expect(!ItemContent.endsIn([], at: now, options: [:]).isHidden)
        #expect(ItemContent.endsIn([], at: now, options: [ItemOption.showsFree: "false"]).isHidden)
    }

    @Test func endsInWarnsAtTheChosenTime() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let event = AgendaEvent(
            id: "1",
            title: "Call",
            start: now.addingTimeInterval(-60),
            end: now.addingTimeInterval(500)
        )
        #expect(ItemContent.endsIn([event], at: now, options: [:]).alert == nil)
        let early = [ItemOption.warnMinutes: "10"]
        #expect(ItemContent.endsIn([event], at: now, options: early).alert == Palette.orange)
    }

    @Test func deviceBatteriesShowTheLowest() {
        let devices = [
            DeviceBattery(name: "Mouse", kind: .mouse, charge: 0.8),
            DeviceBattery(name: "Keyboard", kind: .keyboard, charge: 0.15),
        ]
        let item = ItemContent.deviceBatteries(devices, options: [:])
        #expect(item.figure == "15%")
        #expect(item.alert == Palette.red)
        #expect(ItemContent.deviceBatteries(devices, options: [ItemOption.warnBelow: "10"]).alert == nil)
    }

    @Test func dockerCanCountEverything() {
        let containers = [
            DockerContainer(id: "1", name: "web", image: "nginx", status: "Up", isRunning: true, ports: []),
            DockerContainer(id: "2", name: "db", image: "pg", status: "Exited", isRunning: false, ports: []),
        ]
        let reading = DockerReading.containers(containers, context: nil)
        #expect(ItemContent.docker(reading).figure == "1")
        #expect(ItemContent.docker(reading, options: [ItemOption.dockerCount: "all"]).figure == "2")
    }

    @Test func vpnCanHideWhileDisconnected() {
        let reading = VPNReading(services: [], tunnels: [])
        #expect(!ItemContent.vpn(reading).isHidden)
        #expect(ItemContent.vpn(reading, options: [ItemOption.onlyWhenConnected: "true"]).isHidden)
    }

    @Test func onlyTheItemsThatHideGetMeasuredAgain() {
        #expect(ModuleID.battery.canHideItself)
        #expect(ModuleID.vpn.canHideItself)
        #expect(!ModuleID.cpu.canHideItself)
    }
}

struct RareOptionCountTests {
    /// CI's SwiftPM build does not compile the String Catalog, so plural forms exist only locally.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
    func oneRareOptionIsSingular() {
        AppLocalization.$override.withValue(.english) {
            #expect(loc("\(1) rarely needed options") == "1 rarely needed option")
            #expect(loc("\(2) rarely needed options") == "2 rarely needed options")
        }
    }
}

/// Pixel snapshots depend on the exact macOS and Xcode version, so they run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct ModuleOptionSnapshotTests {
    private func store() -> SettingsStore {
        let folder = FileManager.default.temporaryDirectory.appending(path: "GlassWorkRows-\(UUID().uuidString)")
        return SettingsStore(file: SettingsFile(url: folder.appending(path: "settings.json")))
    }

    private func snapshot(_ module: ModuleID, height: CGFloat, name: String, dark: Bool) {
        let store = store()
        // As the module's page puts them together: modules with a section of their own have no table rows.
        let view = Form {
            if module == .aiUsage {
                AIUsageSettingsSection(store: store)
            } else if DeveloperSettingsSection.modules.contains(module) {
                DeveloperSettingsSection(module: module, store: store)
            }
            ModuleOptionRows(module: module, store: store, showsAdvanced: true)
        }
        .formStyle(.grouped)
        .frame(width: 620, height: height)
        snapshotPanel(view, name: name, dark: dark)
    }

    @Test(arguments: [true, false])
    func memoryShareAndSwap(dark: Bool) {
        let store = store()
        store.update { $0.update(.memory) { $0.options[ItemOption.memoryFigure] = MemoryFigure.shareAndSwap.rawValue } }
        let view = Form {
            ModuleOptionRows(module: .memory, store: store, showsAdvanced: true)
        }
        .formStyle(.grouped)
        .frame(width: 620, height: 900)
        snapshotPanel(view, name: "memory-share-swap", dark: dark)
    }

    @Test(arguments: [true, false])
    func diskFreePercent(dark: Bool) {
        let store = store()
        store.update { $0.update(.disk) { $0.options[ItemOption.diskFigure] = DiskFigure.freePercent.rawValue } }
        let view = Form {
            ModuleOptionRows(module: .disk, store: store, showsAdvanced: true)
        }
        .formStyle(.grouped)
        .frame(width: 620, height: 1000)
        snapshotPanel(view, name: "disk-free-percent", dark: dark)
    }

    @Test(arguments: [true, false])
    func cpuWithAdvancedOpen(dark: Bool) {
        snapshot(.cpu, height: 1500, name: "cpu", dark: dark)
    }

    @Test(arguments: [true, false])
    func sensorsWithAdvancedOpen(dark: Bool) {
        snapshot(.sensors, height: 1350, name: "sensors", dark: dark)
    }

    @Test(arguments: [true, false])
    func date(dark: Bool) {
        snapshot(.date, height: 300, name: "date", dark: dark)
    }

    /// Choosing the custom format opens the pattern field with what it writes today.
    @Test(arguments: [true, false])
    func dateCustomFormat(dark: Bool) {
        let store = store()
        store.update { $0.update(.date) { $0.options[ItemOption.dateFigure] = DateFigure.custom.rawValue } }
        let view = Form {
            ModuleOptionRows(
                module: .date, store: store, showsAdvanced: false,
                exampleDate: Date(timeIntervalSince1970: 1_790_596_800)
            )
        }
        .formStyle(.grouped)
        .frame(width: 620, height: 340)
        snapshotPanel(view, name: "date-custom", dark: dark)
    }

    @Test(arguments: [true, false])
    func timers(dark: Bool) {
        snapshot(.timers, height: 260, name: "timers", dark: dark)
    }

    @Test(arguments: [true, false])
    func keepAwake(dark: Bool) {
        snapshot(.keepAwake, height: 540, name: "keep-awake", dark: dark)
    }

    @Test(arguments: [true, false])
    func eject(dark: Bool) {
        snapshot(.eject, height: 260, name: "eject", dark: dark)
    }

    @Test(arguments: [true, false])
    func devServers(dark: Bool) {
        snapshot(.devServers, height: 620, name: "dev-servers", dark: dark)
    }

    @Test(arguments: [true, false])
    func usage(dark: Bool) {
        snapshot(.aiUsage, height: 1100, name: "usage", dark: dark)
    }

    private func ejectList(startsConfirming: Bool) -> some View {
        let volumes = ["Backup", "Photos"].map {
            DiskVolume(name: $0, path: "/Volumes/\($0)", total: 100, free: 50, isInternal: false, isEjectable: true)
        }
        return VStack(alignment: .leading, spacing: 10) {
            EjectList(volumes: volumes, asksFirst: true, startsConfirming: startsConfirming) { _ in }
        }
        .padding(12)
        .frame(width: 320)
    }

    @Test(arguments: [true, false])
    func ejectAllSitsUnderTheList(dark: Bool) {
        snapshotPanel(ejectList(startsConfirming: false), name: "eject-list", dark: dark)
    }

    @Test(arguments: [true, false])
    func ejectAllAsksInsideThePanel(dark: Bool) {
        snapshotPanel(ejectList(startsConfirming: true), name: "eject-confirm", dark: dark)
    }

    @Test(arguments: [true, false])
    func aTickedTodoStaysOnTheList(dark: Bool) {
        let rows = VStack(alignment: .leading, spacing: 8) {
            TodoRow(item: TodoItem(id: "1", title: "Call the bank", listName: "Home")) {}
            TodoRow(item: TodoItem(id: "2", title: "Pay rent", listName: "Home", isCompleted: true)) {}
        }
        .padding(12)
        .frame(width: 300)
        snapshotPanel(rows, name: "todo-rows", dark: dark)
    }

    @Test(arguments: [true, false])
    func ping(dark: Bool) {
        snapshot(.ping, height: 220, name: "ping", dark: dark)
    }

    /// The list comes from the Mac, but only the chosen value shows while the picker is closed.
    @Test(arguments: [true, false])
    func aPickerOfThisMacsDisks(dark: Bool) {
        snapshot(.disk, height: 1000, name: "disk", dark: dark)
    }
}
