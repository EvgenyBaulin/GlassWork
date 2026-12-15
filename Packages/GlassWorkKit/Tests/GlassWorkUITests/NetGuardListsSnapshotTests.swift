import GlassWorkCore
@testable import GlassWorkUI
import NetGuardCore
import SwiftUI
import Testing

/// Quick add, the interval row and the list picker of network protection. Pixel snapshots run locally only.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct NetGuardListsSnapshotTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let known: Set<String> = ["google", "telegram", "category-ads-all"]

    private var rows: [SiteListRowModel] {
        [
            SiteListRowModel(
                name: "category-ads-all",
                isOn: true,
                entryCount: 3412,
                checkedAt: now.addingTimeInterval(-300)
            ),
            SiteListRowModel(name: "google", isOn: true, entryCount: 1208, checkedAt: now.addingTimeInterval(-7200)),
            SiteListRowModel(name: "telegram", isOn: true, entryCount: nil, checkedAt: nil),
            SiteListRowModel(name: "apple", isOn: false, entryCount: 902, checkedAt: now.addingTimeInterval(-86400)),
            SiteListRowModel(name: "netflix", isOn: false, entryCount: nil, checkedAt: nil),
            SiteListRowModel(name: "openai", isOn: false, entryCount: nil, checkedAt: nil, failed: true),
            SiteListRowModel(name: "youtube", isOn: false, entryCount: nil, checkedAt: nil),
        ]
    }

    private func editorTop(message: String? = nil, text: String = "", footer: SiteListsFooter) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            QuickAddRow(
                knownLists: known, existingRules: "geosite:google", initialText: text, initialMessage: message,
                add: { _ in }
            )
            footer
        }
        .padding(14)
        .frame(width: 480)
    }

    @Test(arguments: [true, false])
    func quickAddWithMessage(dark: Bool) {
        snapshotPanel(
            editorTop(
                message: loc("Enter a site address or the name of a list"),
                text: "not a site",
                footer: SiteListsFooter(minutes: 60, lastUpdate: now.addingTimeInterval(-300), now: now)
            ),
            name: "netguard-quick-add-invalid", dark: dark
        )
    }

    @Test(arguments: [true, false])
    func footerWithMissingLists(dark: Bool) {
        snapshotPanel(
            editorTop(footer: SiteListsFooter(minutes: 5, lastUpdate: nil, missing: 2, now: now)),
            name: "netguard-lists-footer-missing", dark: dark
        )
    }

    @Test(arguments: [true, false])
    func footerUpdated(dark: Bool) {
        snapshotPanel(
            editorTop(
                text: "https://www.example.com/path",
                footer: SiteListsFooter(minutes: 720, lastUpdate: now.addingTimeInterval(-3 * 3600), now: now)
            ),
            name: "netguard-lists-footer-updated", dark: dark
        )
    }

    @Test(arguments: [true, false])
    func picker(dark: Bool) {
        snapshotPanel(
            SiteListPicker(rows: rows, now: now, toggle: { _ in }, done: {}),
            name: "netguard-list-picker", dark: dark
        )
    }

    @Test(arguments: [true, false])
    func pickerSearching(dark: Bool) {
        snapshotPanel(
            SiteListPicker(rows: rows, now: now, initialSearch: "o", toggle: { _ in }, done: {}),
            name: "netguard-list-picker-search", dark: dark
        )
    }

    @Test func intervalNamesCoverEveryChoice() {
        let names = GuardSettings.listRefreshChoices.map(NetGuardText.interval)
        #expect(Set(names).count == 6)
        #expect(names.allSatisfy { !$0.contains("%") })
    }

    @Test func updatedTextSaysJustNowThenRelative() {
        #expect(NetGuardText.updated(now.addingTimeInterval(-10), now: now) == loc("Updated just now"))
        #expect(NetGuardText.updated(now.addingTimeInterval(-3600), now: now).hasPrefix(loc("Updated ").prefix(3)))
    }
}
