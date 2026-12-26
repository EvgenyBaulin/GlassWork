import GlassWorkCore
import NetGuardCore
import SwiftUI

struct NetGuardAdvancedSettings: View {
    @Binding var settings: GuardSettings

    var body: some View {
        // No heading of its own: the disclosure above it is already called "Advanced".
        VStack(alignment: .leading, spacing: 14) {
            checks
            sources
        }
    }

    private var checks: some View {
        SettingsCard {
            SettingsRow(
                loc("Check interval"),
                caption: loc(
                    """
                    Shorter intervals use more network requests. Traffic pauses on the first bad \
                    check; confirmations only delay resuming.
                    """
                )
            )
            SettingsDivider()
            seconds(loc("Check while allowed"), value: $settings.intervalAllowed, range: 5 ... 300)
            SettingsDivider()
            seconds(loc("Check while paused"), value: $settings.intervalBlocked, range: 1 ... 60)
            SettingsDivider()
            seconds(loc("Confirmation delay"), value: $settings.quickConfirmDelay, range: 1 ... 10)
            SettingsDivider()
            stepper(
                loc("Good checks before resuming"), value: $settings.goodChecksToUnblock, range: 1 ... 5,
                text: "\(settings.goodChecksToUnblock)"
            )
            SettingsDivider()
            SettingsToggleRow(
                loc("Pause when country checks become stale"),
                caption: loc(
                    """
                    If GlassWork stops responding, the filter pauses traffic when this time \
                    expires. Turning this off removes that safeguard.
                    """
                ),
                isOn: Binding(
                    get: { settings.freshnessSeconds != nil },
                    set: { settings.freshnessSeconds = $0 ? 60 : nil }
                )
            )
            if let freshness = settings.freshnessSeconds {
                SettingsDivider()
                seconds(loc("Country check freshness"), value: Binding(
                    get: { freshness }, set: { settings.freshnessSeconds = $0 }
                ), range: 15 ... 600)
                if freshness <= settings.intervalAllowed {
                    warning(loc("Freshness is shorter than the check interval. Traffic may pause between checks."))
                }
            }
        }
    }

    private var sources: some View {
        SettingsGroup(loc("Country check sources")) {
            ForEach(settings.sources.indices, id: \.self) { index in
                SettingsToggleRow(
                    settings.sources[index].url.host() ?? settings.sources[index].url.absoluteString,
                    isOn: $settings.sources[index].enabled
                )
            }
            if !NetGuardText.hasEnoughSources(settings) {
                warning(NetGuardText.tooFewSources)
            }
        }
    }

    private func warning(_ text: String) -> some View {
        SettingsRow(text, systemImage: "exclamationmark.triangle.fill", imageTint: Palette.orange)
    }

    private func seconds(_ title: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        stepper(title, value: value, range: range, text: loc("\(value.wrappedValue) s"))
    }

    private func stepper(_ title: String, value: Binding<Int>, range: ClosedRange<Int>, text: String) -> some View {
        SettingsRow(title) {
            Stepper(value: value, in: range) {
                Text(text).monospacedDigit()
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
