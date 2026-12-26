import SwiftUI

/// Marks a feature that is still being worked on.
public struct BetaBadge: View {
    public init() {}

    public var body: some View {
        Text(loc("Beta"))
            .font(.caption2.weight(.semibold))
            .foregroundStyle(Palette.orange.asText)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Palette.orange.opacity(0.16), in: .capsule)
            .fixedSize()
    }
}
