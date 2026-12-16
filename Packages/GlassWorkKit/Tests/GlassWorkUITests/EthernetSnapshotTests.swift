import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct EthernetSnapshotTests {
    private func snapshot(active: Bool = true, wifi: Bool = false, primary: Bool = true) -> WidgetSnapshot {
        var snapshot = wifi ? DataSamples.wifi : WidgetSnapshot(date: sampleNow)
        snapshot.ethernet = EthernetReading(
            link: EthernetLink(interfaceName: "en42", isActive: active, speed: 1_000_000_000, duplex: .full),
            isPrimary: primary
        )
        snapshot.ethernetPing = active ? 3 : nil
        snapshot.ethernetLoss = active ? 0.05 : nil
        snapshot.ethernetHistory = active ? samplePoints(count: 20, step: 30, base: 3, swing: 1) : []
        return snapshot
    }

    @Test(arguments: WidgetSize.allCases, [true, false])
    func ethernet(size: WidgetSize, dark: Bool) {
        widgetSnapshot(
            WidgetFace(kind: .wifiSignal, size: size, snapshot: snapshot(), now: sampleNow),
            size: size,
            dark: dark,
            named: "ethernet-\(size.rawValue)-\(dark ? "dark" : "light")"
        )
    }

    @Test(arguments: [true, false])
    func ethernetAndWiFi(dark: Bool) {
        widgetSnapshot(
            WidgetFace(kind: .wifiSignal, size: .medium, snapshot: snapshot(wifi: true), now: sampleNow),
            size: .medium,
            dark: dark,
            named: "ethernet-wifi-medium-\(dark ? "dark" : "light")"
        )
    }

    @Test(arguments: WidgetSize.allCases, [true, false])
    func linkDown(size: WidgetSize, dark: Bool) {
        widgetSnapshot(
            WidgetFace(kind: .wifiSignal, size: size, snapshot: snapshot(active: false), now: sampleNow),
            size: size,
            dark: dark,
            named: "ethernet-down-\(size.rawValue)-\(dark ? "dark" : "light")"
        )
    }

    @Test(arguments: [true, false])
    func latencyHover(dark: Bool) {
        let context = TimeContext(size: .large, snapshot: snapshot(), now: sampleNow, showsSeconds: true)
        widgetSnapshot(
            WiFiSignalWidget(context: context, chartHover: sampleNow.addingTimeInterval(-120)),
            size: .large,
            dark: dark,
            named: "ethernet-hover-\(dark ? "dark" : "light")"
        )
    }

    /// When wired service has lower priority, the existing Wi-Fi image remains the reference.
    @Test(arguments: WidgetSize.allCases, [true, false])
    func secondaryEthernetKeepsWiFiLayout(size: WidgetSize, dark: Bool) {
        let wired = snapshot(wifi: true, primary: false)
        #expect(wired.wifi == DataSamples.wifi.wifi)
        widgetSnapshot(
            WidgetFace(kind: .wifiSignal, size: size, snapshot: wired, now: sampleNow),
            size: size,
            dark: dark,
            named: "wifi-secondary-ethernet-\(size.rawValue)-\(dark ? "dark" : "light")"
        )
    }

    @Test(arguments: [true, false], [true, false])
    func networkPanel(dark: Bool, primary: Bool) {
        let snapshot = snapshot(wifi: true, primary: primary)
        let before = [InterfaceCounters(name: "en42", received: 10000, sent: 1000)]
        let after = [InterfaceCounters(name: "en42", received: 2_010_000, sent: 201_000)]
        let network = NetworkSample.between(before, after, seconds: 2)
        snapshotPanel(
            NetworkPanelContent(
                network: network,
                points: { metric, _ in
                    samplePoints(count: 30, step: 2, base: metric == .download ? 1_000_000 : 100_000, swing: 20000)
                },
                localIP: "192.0.2.2",
                ethernet: snapshot.ethernet,
                ethernetPing: snapshot.ethernetPing,
                ethernetLoss: snapshot.ethernetLoss,
                wifi: snapshot.wifi
            ),
            name: "network-ethernet-\(primary ? "primary" : "secondary")",
            dark: dark
        )
    }

    @Test(arguments: [true, false])
    func wifiPanelWithPrimaryEthernet(dark: Bool) {
        let snapshot = snapshot(wifi: true)
        snapshotPanel(
            WiFiPanel(
                reading: snapshot.wifi,
                signal: snapshot.wifiHistory ?? [],
                ethernet: snapshot.ethernet,
                ethernetPing: snapshot.ethernetPing,
                ethernetLoss: snapshot.ethernetLoss
            ),
            name: "wifi-panel-primary-ethernet",
            dark: dark
        )
    }
}
