import AppKit
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// Each selection shows the enlarged item and all five tiles at the width of the Settings card.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct MenuBarPreviewSnapshotTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    nonisolated static let modules: [ModuleID] = [
        .battery, .cpu, .memory, .network, .disk, .keepAwake, .aiUsage, .clipboard, .weather, .calendar,
    ]

    private func content(_ module: ModuleID) -> ItemContent {
        switch module {
        case .battery:
            ItemContent.battery(
                BatterySample(charge: 0.95, isCharging: false, isOnAC: false), style: .compact, options: [:]
            )
        case .cpu:
            ItemContent.percent(0.42, metric: .cpu, style: .compact)
        case .memory:
            memory()
        case .network:
            ItemContent.network(
                NetworkSample(
                    download: 12_500_000,
                    upload: 750_000,
                    interfaces: [.init(name: "en0", download: 12_500_000, upload: 750_000)],
                    sessionReceived: 0,
                    sessionSent: 0
                ),
                style: .compact, options: [:]
            )
        case .disk:
            disk()
        case .keepAwake:
            ItemContent(figure: loc("On"), template: "Off")
        case .aiUsage:
            ItemContent.aiUsage(
                AIUsageReading(tools: [AIToolUsage(tool: .codex, windows: [
                    AIWindow(kind: .fiveHour, used: 0.42, resetsAt: now.addingTimeInterval(3600)),
                    AIWindow(kind: .week, used: 0.17, resetsAt: now.addingTimeInterval(86400)),
                ])], readAt: now),
                at: now
            )
        case .clipboard:
            ItemContent(figure: "24", template: "999")
        case .weather:
            weather()
        case .calendar:
            ItemContent.calendar(
                [AgendaEvent(
                    id: "meeting",
                    title: "Design review",
                    start: now.addingTimeInterval(1800),
                    end: now.addingTimeInterval(5400)
                )],
                at: now, options: [:]
            )
        default:
            ItemContent(figure: "—", template: "—")
        }
    }

    private func memory() -> ItemContent {
        ItemContent.memory(
            MemorySample(
                total: 32_000_000_000, app: 14_000_000_000, wired: 2_000_000_000, compressed: 0,
                cached: 0, free: 16_000_000_000, swapUsed: 0, swapTotal: 0, pressure: .normal
            ),
            style: .compact, options: [:]
        )
    }

    private func disk() -> ItemContent {
        ItemContent.disk(
            DiskVolume(
                name: "Macintosh HD",
                path: "/",
                total: 1_000_000_000_000,
                free: 250_000_000_000,
                isInternal: true,
                isEjectable: false
            ),
            activity: nil, style: .compact, options: [:]
        )
    }

    private func weather() -> ItemContent {
        let report = sampleReport()
        var content = ItemContent(figure: Format.degrees(report.current.temperature), template: "-88°")
        content.symbol = report.current.condition.symbol(isDay: report.current.isDay)
        content.values = report.hours.prefix(12).map(\.temperature)
        content.domain = ItemContent.padded(content.values ?? [])
        return content
    }

    @Test(arguments: Self.modules, [true, false])
    func formats(module: ModuleID, dark: Bool) {
        AppLocalization.$override.withValue(.english) {
            for style in DisplayStyle.allCases {
                let view = VStack(alignment: .leading, spacing: 10) {
                    Text(module.title).font(.system(size: 14, weight: .semibold))
                    MenuBarItemStylePicker(
                        module: module, content: content(module), numbers: .compact,
                        monitor: SystemMonitor(), selection: .constant(style)
                    )
                }
                .padding(12)
                .frame(width: 292)
                .setupCard()
                .environment(\.locale, Locale(identifier: "en_US"))
                snapshotPanel(view, name: "\(module.rawValue)-\(style.rawValue)", dark: dark)
            }
        }
    }

    @Test(arguments: [true, false])
    func russianBatteryCard(dark: Bool) {
        AppLocalization.$override.withValue(.russian) {
            let view = VStack(spacing: 12) {
                MenuBarTabs(selection: .constant(.items))
                MenuBarItemStylePicker(
                    module: .battery, content: content(.battery), numbers: .compact,
                    monitor: SystemMonitor(), selection: .constant(.figure)
                )
                .frame(width: 292)
            }
            .padding(12)
            .frame(width: 440)
            .environment(\.locale, Locale(identifier: "ru_RU"))
            snapshotPanel(view, name: "battery-russian-figure", dark: dark)
        }
    }
}
