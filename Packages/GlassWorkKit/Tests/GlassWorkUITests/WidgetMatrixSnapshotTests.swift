import Foundation
@testable import GlassWorkCore
@testable import GlassWorkUI
import Testing

/// Every widget in every size: with data and without, in both appearances and both languages. Pixel snapshots run
/// locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct WidgetMatrixSnapshotTests {
    @Test(arguments: WidgetMatrix.kinds, WidgetMatrix.variants)
    func everySize(kind: WidgetKind, variant: WidgetMatrix.Variant) {
        let data = variant.hasData ? WidgetFitSamples.snapshot(for: kind) : WidgetSnapshot(date: sampleNow)
        for size in WidgetSize.allCases {
            WidgetMatrix.snapshot(
                kind, size, data,
                language: variant.language,
                dark: variant.dark,
                named: WidgetMatrix.name(kind, size, variant),
                testName: "matrix"
            )
        }
    }
}

/// Runs everywhere, CI included, since it only looks at which reference images are committed.
struct WidgetCoverageGuardTests {
    private static let references = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("__Snapshots__/WidgetMatrixSnapshotTests")

    @Test func theMatrixListsEveryWidgetOnce() {
        let missing = WidgetKind.allCases.filter { !WidgetMatrix.kinds.contains($0) }
        #expect(missing.isEmpty, "Add to WidgetMatrix.kinds: \(missing)")
        #expect(WidgetMatrix.kinds.count == WidgetKind.allCases.count)
    }

    @Test(arguments: WidgetKind.allCases)
    func everySizeHasItsReferenceImages(kind: WidgetKind) {
        for size in WidgetSize.allCases {
            for variant in WidgetMatrix.variants {
                let file = "matrix.\(WidgetMatrix.name(kind, size, variant)).png"
                let path = Self.references.appendingPathComponent(file).path
                #expect(FileManager.default.fileExists(atPath: path), "No snapshot \(file): run make snapshots")
            }
        }
    }
}
