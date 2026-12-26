import Foundation
@testable import GlassWorkCore
import Testing

/// Main actor: the decimal separator follows the process's regional settings, which widget snapshots change there.
@MainActor
struct FormatEdgeTests {
    @Test func decimalUnitBoundariesAndNegativeSizes() {
        #expect(Format.bytes(-1) == "0B")
        #expect(Format.bytes(999) == "999B")
        #expect(Format.bytes(1000) == "1K")
        #expect(Format.bytes(1_000_000) == "1M")
        #expect(Format.bytes(1e18) == "1000P")
        #expect(Format.bytes(1000, style: .precise) == "1.00 KB")
        #expect(Format.size(99000) == "99.0 KB")
        #expect(Format.size(100_000) == "100 KB")
        #expect(Format.rate(-100) == "0B/s")
    }

    @Test func bitConversionCrossesTheUnitBoundary() {
        let below = Format.rateParts(124.875, bits: true)
        let boundary = Format.rateParts(125, bits: true)
        #expect(below.value == "999" && below.unit == "bit/s")
        #expect(boundary.value == "1.0" && boundary.unit == "Kbit/s")
        #expect(Format.bitRate(125) == "1Kb/s")
        #expect(Format.bitRate(125, style: .precise) == "1.0 Kbit/s")
        #expect(Format.rate(1e18, style: .precise) == "1000.0 PB/s")
    }

    @Test func percentRoundingAndCoreThreshold() {
        #expect(Format.percent(0) == "0%")
        #expect(Format.percent(-0.005) == "-1%")
        #expect(Format.percent(1.005, style: .precise) == "100.5%")
        #expect(Format.corePercent(0) == "0%")
        #expect(Format.corePercent(0.94) == "0.9%")
        #expect(Format.corePercent(0.95) == "1%")
        #expect(Format.corePercent(1600) == "1600%")
        #expect(Format.rpm(999.5) == "1000")
    }
}
