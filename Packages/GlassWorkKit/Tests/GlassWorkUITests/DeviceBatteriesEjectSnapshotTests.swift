import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import SwiftUI
import Testing

/// Pixel snapshots depend on the exact macOS and Xcode version, so they run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct DeviceBatteriesEjectSnapshotTests {
    /// Lowest first, coloured by level, a bolt on the one that is charging.
    @Test(arguments: [true, false])
    func deviceBatteries(dark: Bool) {
        let devices = [
            DeviceBattery(name: "Magic Keyboard", kind: .keyboard, charge: 0.9),
            DeviceBattery(name: "AirPods Pro", kind: .headphones, charge: 0.18),
            DeviceBattery(name: "Magic Trackpad", kind: .trackpad, charge: 1, isCharging: true),
            DeviceBattery(name: "Magic Mouse", kind: .mouse, charge: 0.64),
        ]
        let panel = DeviceBatteriesPanelContent(devices: devices, hasRead: true, alertBelow: 0.1)
        snapshotPanel(panel, name: "device-batteries", dark: dark)
    }

    /// A drive with its free space, a disk image, and a volume that would not go.
    @Test(arguments: [true, false])
    func eject(dark: Bool) {
        let gigabyte: UInt64 = 1_000_000_000
        var image = DiskVolume(
            name: "Installer.dmg", path: "/Volumes/Installer", total: 1_200_000_000, free: 0,
            isInternal: false, isEjectable: true
        )
        image.isDiskImage = true
        let volumes = [
            DiskVolume(
                name: "Backup SSD", path: "/Volumes/Backup SSD", total: 466 * gigabyte, free: 182 * gigabyte,
                isInternal: false, isEjectable: true
            ),
            image,
            DiskVolume(
                name: "SD Card", path: "/Volumes/SD Card", total: 64 * gigabyte, free: 20 * gigabyte,
                isInternal: false, isEjectable: true
            ),
        ]
        let panel = EjectPanelContent(
            volumes: volumes,
            asksFirst: true,
            failures: ["/Volumes/SD Card": "In use by Photos — quit it to eject"]
        ) { _ in }
        snapshotPanel(panel, name: "eject", dark: dark)
    }
}
