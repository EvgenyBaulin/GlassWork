import NetGuardCore
import SwiftUI

/// The rule lines the filter cannot use: the user's own (first five), then lines of the referenced site
/// lists with the list, the line and why (first `listLimit`, then how many more).
struct RuleIssueList: View {
    static let userLimit = 5
    static let listLimit = 20

    let userIssues: [RuleIssue]
    let listIssues: [ListRuleIssue]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            KeyboardNavigationRows(Array(userIssues.prefix(Self.userLimit).enumerated()), id: \.offset) { _, issue in
                row(NetGuardSettingsSection.issueText(issue))
            }
            KeyboardNavigationRows(Array(listIssues.prefix(Self.listLimit).enumerated()), id: \.offset) { _, issue in
                VStack(alignment: .leading, spacing: 0) {
                    row(
                        issue.list + " · "
                            + NetGuardSettingsSection.issueText(RuleIssue(line: issue.line, kind: issue.kind))
                    )
                    Text(issue.text)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            if listIssues.count > Self.listLimit {
                Text(loc("And \(listIssues.count - Self.listLimit) more"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func row(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(Palette.orange)
    }
}
