import GlassWorkCore
import SwiftUI

struct DeviceComponents: View {
    let device: DeviceBattery
    private var text: String {
        [
            device.leftCharge.map { loc("Left") + " " + Format.percent($0) },
            device.rightCharge.map { loc("Right") + " " + Format.percent($0) },
            device.caseCharge.map { loc("Case") + " " + Format.percent($0) },
        ].compactMap(\.self).joined(separator: " · ")
    }

    var body: some View {
        if !text.isEmpty { Text(text).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(2) }
    }
}
