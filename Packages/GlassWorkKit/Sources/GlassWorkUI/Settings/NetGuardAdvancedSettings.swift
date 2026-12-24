import GlassWorkCore
import NetGuardCore
import SwiftUI

struct NetGuardAdvancedSettings: View {
    @Binding var settings: GuardSettings

    var body: some View {
        // No heading of its own: the disclosure above it is already called "Advanced".
        SettingsCard {
            VStack(alignment: .leading, spacing: 12) {
                Text(
                    loc(
                        """
                        Shorter intervals use more network requests. Traffic pauses on the first bad \
                        check; confirmations only delay resuming.
                        """
                    )
                )
                .font(.caption).foregroundStyle(.secondary)
                seconds(loc("Check while allowed"), value: $settings.intervalAllowed, range: 5 ... 300)
                seconds(loc("Check while paused"), value: $settings.intervalBlocked, range: 1 ... 60)
                seconds(loc("Confirmation delay"), value: $settings.quickConfirmDelay, range: 1 ... 10)
                LabeledContent(loc("Good checks before resuming")) {
                    Stepper(value: $settings.goodChecksToUnblock, in: 1 ... 5) {
                        Text("\(settings.goodChecksToUnblock)").monospacedDigit()
                    }.fixedSize()
                }
                Toggle(loc("Pause when country checks become stale"), isOn: Binding(
                    get: { settings.freshnessSeconds != nil },
                    set: { settings.freshnessSeconds = $0 ? 60 : nil }
                ))
                if settings.freshnessSeconds != nil {
                    seconds(loc("Country check freshness"), value: Binding(
                        get: { settings.freshnessSeconds ?? 60 }, set: { settings.freshnessSeconds = $0 }
                    ), range: 15 ... 600)
                }
                Text(
                    loc(
                        """
                        If GlassWork stops responding, the filter pauses traffic when this time \
                        expires. Turning this off removes that safeguard.
                        """
                    )
                )
                .font(.caption).foregroundStyle(.secondary)
                if let freshness = settings.freshnessSeconds, freshness <= settings.intervalAllowed {
                    Text(loc("Freshness is shorter than the check interval. Traffic may pause between checks."))
                        .font(.caption).foregroundStyle(Palette.orange)
                }
                Text(loc("Country check sources")).font(.headline)
                ForEach(settings.sources.indices, id: \.self) { index in
                    Toggle(
                        settings.sources[index].url.host() ?? settings.sources[index].url.absoluteString,
                        isOn: $settings.sources[index].enabled
                    )
                }
                if !NetGuardText.hasEnoughSources(settings) {
                    Text(NetGuardText.tooFewSources).font(.caption).foregroundStyle(Palette.orange)
                }
            }.padding(.vertical, 8)
        }
    }

    private func seconds(_ title: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        LabeledContent(title) {
            Stepper(value: value, in: range) {
                Text(loc("\(value.wrappedValue) s")).monospacedDigit()
            }.fixedSize()
        }
    }
}

struct NetGuardRuleCheckView: View {
    let result: RuleCheck

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if result.host == nil {
                Text(loc("Enter a domain without a URL, path or port."))
            } else {
                Text(result.matchedRule.map { loc("Matched rule") + ": " + $0 } ?? loc("No matching rule"))
                    .textSelection(.enabled)
                Text(
                    result.pausesWhenCountryIsWrong
                        ? loc("When the country is not allowed, this domain pauses.")
                        : loc("When the country is not allowed, this domain remains allowed.")
                )
            }
            Text(
                loc(
                    """
                    Domain rules include subdomains; full rules match only the exact domain. \
                    Keywords match any part; regular expressions use pattern matching.
                    """
                )
            )
            if result.hasIncompleteRules {
                Text(
                    loc(
                        """
                        Some rules are invalid or lists are incomplete, so the filter may act \
                        differently from this preview.
                        """
                    )
                )
                .foregroundStyle(Palette.orange)
            }
            Text(
                loc(
                    """
                    Local rule preview only. Protection state, IP rules and safety pauses can \
                    change the actual result.
                    """
                )
            )
        }.font(.caption).foregroundStyle(.secondary)
    }
}
