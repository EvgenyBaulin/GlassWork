import GlassWorkCore
import SwiftUI

/// Shared wording for the wired link in widgets, panels and menu bar details.
enum EthernetText {
    static func speedParts(_ link: EthernetLink) -> (value: String, unit: String) {
        guard link.isActive, let speed = link.speed else { return ("—", "") }
        let gigabit = speed >= 1_000_000_000
        let scaled = speed / (gigabit ? 1_000_000_000 : 1_000_000)
        let value = scaled.formatted(.number.grouping(.never).precision(.fractionLength(0 ... 2)))
        return (value, gigabit ? loc("Gbit/s") : loc("Mbit/s"))
    }

    static func speed(_ link: EthernetLink) -> String {
        let parts = speedParts(link)
        return parts.unit.isEmpty ? parts.value : "\(parts.value) \(parts.unit)"
    }

    static func duplex(_ link: EthernetLink) -> String {
        guard link.isActive else { return loc("Not connected") }
        switch link.duplex {
        case .full: return loc("Full duplex")
        case .half: return loc("Half duplex")
        case nil: return "—"
        }
    }

    static func ping(_ milliseconds: Double?, loss: Double?) -> String {
        let latency = milliseconds.map { loc("\(Int($0.rounded())) ms") } ?? "—"
        let lost = loss.map { Format.percent($0) } ?? "—"
        return "\(latency) · \(loc("Loss")) \(lost)"
    }

    static func summary(_ reading: EthernetReading, ping milliseconds: Double?, loss: Double?) -> String {
        "\(speed(reading.link)) · \(duplex(reading.link)) · \(ping(milliseconds, loss: loss))"
    }
}
