import GlassWorkCore
import SwiftUI

/// The GitHub card of the Dock: the reviews waiting for the user, and how their own checks stand.
struct GitHubPanel: View {
    let monitor: SystemMonitor
    @Environment(\.panelActions) private var actions
    @State private var flash = CopiedFlash()

    var body: some View {
        let activity = monitor.activity
        TimelineView(.everyMinute) { context in
            GitHubCard(
                model: DockGitHubModel(github: activity.github, access: activity.githubAccess),
                now: context.date,
                copied: flash.isShowing,
                onOpen: { review in
                    if let url = URL(string: review.url) { actions.openURL(url) }
                },
                onCopy: { command in
                    DockPasteboard.copy(command)
                    flash.show()
                }
            )
        }
    }
}

struct GitHubCard: View {
    static let installCommand = "brew install gh && gh auth login"
    static let signInCommand = "gh auth login"

    let model: DockGitHubModel
    var now = Date()
    var copied = false
    var onOpen: (PullRequestSummary) -> Void = { _ in }
    var onCopy: (String) -> Void = { _ in }

    var body: some View {
        switch model.state {
        case .notInstalled:
            problem(
                title: loc("GitHub CLI is not on this Mac"),
                message: loc("For programmers. You can remove this tile from the Dock."),
                command: Self.installCommand
            )
        case .notSignedIn:
            problem(
                title: loc("Not signed in to GitHub"),
                message: loc("Sign in with gh; GlassWork never stores tokens."),
                command: Self.signInCommand
            )
        case .loading, .ready: list
        }
    }

    private func problem(title: String, message: String, command: String) -> some View {
        DockUtilityCard(module: .github, height: 190) {
            DevNotice(glyph: .warn, title: title, message: message, tint: Palette.red)
            DevCommandBox(command: command).placed(15, 109)
            DockUtilityButton(
                title: copied ? loc("Copied") : loc("Copy command"),
                width: 288,
                isPrimary: true,
                action: { onCopy(command) }
            )
            .placed(15, 145)
        }
    }

    private var list: some View {
        let rows = max(model.reviews.count, 1)
        let checksY = Double(55 + 44 * rows + 8)
        return DockUtilityCard(module: .github, height: Double(148 + 44 * rows)) {
            if model.reviewCount > 0 {
                DevHeaderNote(text: loc("\(model.reviewCount) to review"), tint: Palette.orange)
            }
            if model.reviews.isEmpty {
                Text(model.state == .loading ? loc("Looking for pull requests…") : loc("No reviews waiting for you"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DockUtilityInk.secondary)
                    .placed(15, 55)
            }
            ForEach(Array(model.reviews.enumerated()), id: \.element.id) { index, review in
                let y = Double(55 + 44 * index)
                Button { onOpen(review) } label: {
                    DevRowText(
                        title: "#\(review.number) \(review.title)",
                        detail: "\(Self.repositoryName(review.repository)) · \(DevAge.label(review.updatedAt, now: now))"
                    )
                    .frame(width: 272, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .keyboardNavigationItem(review.id, activate: { onOpen(review) })
                .placed(31, y)
                DevDot(tint: Palette.orange).placed(15, y + 5)
            }
            checks(at: checksY)
        }
    }

    static func repositoryName(_ repository: String) -> String {
        repository.split(separator: "/").last.map(String.init) ?? repository
    }

    @ViewBuilder
    private func checks(at y: Double) -> some View {
        Text(loc("Your checks"))
            .font(.system(size: 12))
            .foregroundStyle(DockUtilityInk.secondary)
            .placed(15, y)
        HStack(spacing: 5) {
            ForEach(Array(model.dots.enumerated()), id: \.offset) { _, dot in
                Circle().fill(Self.tint(dot)).frame(width: 8, height: 8)
            }
        }
        .placed(109, y + 4)
        Text(verdict.text)
            .font(.system(size: 12))
            .foregroundStyle(verdict.tint.asText)
            .frame(width: 288, alignment: .trailing)
            .placed(15, y)
    }

    private var verdict: (text: String, tint: Color) {
        switch model.checks {
        case let .failing(count): (loc("\(count) failing"), Palette.red)
        case let .running(count): (loc("\(count) running"), Palette.orange)
        case .passing: (loc("all passing"), Palette.green)
        case .none: (loc("no checks"), DockUtilityInk.tertiary)
        }
    }

    static func tint(_ dot: DockGitHubModel.Dot) -> Color {
        switch dot {
        case .passed: Palette.green
        case .failed: Palette.red
        case .running: Palette.orange
        case .none: DockUtilityInk.track
        }
    }
}
