import SwiftUI

/// A reading keeps its label/value pairing in both the visual and accessibility trees.
struct EvidenceValue: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 20) {
            Text(label).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            Text(value).multilineTextAlignment(.trailing).monospacedDigit()
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityRepresentation { Text("\(label): \(value)") }
    }
}

/// Keep related action groups together; wrap groups before compressing their labels.
struct SplitActions<Leading: View, Trailing: View>: View {
    let leading: Leading
    let trailing: Trailing

    init(@ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing) {
        self.leading = leading()
        self.trailing = trailing()
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                HStack(spacing: 12) { leading }.fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 12)
                HStack(spacing: 12) { trailing }.fixedSize(horizontal: true, vertical: false)
            }
            VStack(alignment: .leading, spacing: 12) {
                AdaptiveActions { leading }
                AdaptiveActions { trailing }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension View {
    /// Explains why a control is unavailable, as a tooltip and a VoiceOver hint. Pass nil when it is available.
    @ViewBuilder func disabledReason(_ reason: String?) -> some View {
        if let reason { help(reason).accessibilityHint(reason) } else { self }
    }
}
