import Foundation
@testable import GlassWorkUI
import NetGuardCore
import SwiftUI
import Testing

/// Refused rule lines in Settings: the user's own, then site-list lines with list, line and reason.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["GW_SKIP_SNAPSHOTS"] == nil))
struct RuleIssueListSnapshotTests {
    private var listIssues: [ListRuleIssue] {
        let kinds: [RuleIssue.Kind] = [.invalidRegex, .regexMatchesEverything, .unsafeRegex, .regexBudgetExceeded]
        return (0 ..< 23).map { index in
            ListRuleIssue(
                list: "geosite:category-ads", line: 10 + index, text: "regexp:^(ads?|track)[0-9]*\\.example\\.com$",
                kind: kinds[index % kinds.count]
            )
        }
    }

    @Test(arguments: [true, false])
    func userAndListIssues(dark: Bool) {
        let view = RuleIssueList(
            userIssues: [RuleIssue(line: 3, kind: .nonASCIIRegex)],
            listIssues: listIssues
        )
        snapshotPanel(view.padding(14).frame(width: 420, alignment: .leading), name: "rule-issues", dark: dark)
    }
}

@MainActor
struct RuleIssueListTests {
    @Test func listIssuesAreCapped() {
        #expect(RuleIssueList.listLimit == 20)
        #expect(RuleIssueList.userLimit == 5)
    }
}
