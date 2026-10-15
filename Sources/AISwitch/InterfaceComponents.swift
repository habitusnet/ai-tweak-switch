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

/// Observed preference states lead Overview and the menu bar. Unknown stays Unknown.
struct PreferenceStatusRows: View {
    /// Exposure-map labels these rows present, so the map does not repeat them.
    static let labels: Set<String> = ["Apple Intelligence", "Siri"]
    @ObservedObject var model: AppModel
    var compact = false
    /// Body-sized rows for the exposure map, so they sit below its group headings.
    var inMap = false
    /// Labels changed since the last review; tagged beside the name.
    var changed: Set<String> = []
    private var font: Font { compact ? .callout.weight(.medium) : inMap ? .body.weight(.medium) : .title3.weight(.semibold) }
    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 12) {
            row("Apple Intelligence", model.snapshot?.intelligence, warning: model.warning)
            row("Siri", model.snapshot?.siri, warning: false)
        }
    }
    private func row(_ name: String, _ value: Bool?, warning: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: warning ? "exclamationmark.triangle.fill" : value == nil ? "questionmark.circle" : value! ? "power.circle.fill" : "power.circle")
                // On reads at full strength; Off and Unknown stay secondary, so state does not rest on fill alone.
                .foregroundStyle(warning ? AnyShapeStyle(.orange) : value == true ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                .imageScale(compact || inMap ? .medium : .large)
                .accessibilityHidden(true)
            Text(name).font(font)
            if changed.contains(name) {
                Text("Changed").font(.caption.weight(.semibold)).foregroundStyle(.tint)
            }
            Spacer(minLength: 12)
            Text(model.status(value)).font(font)
                .monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name): observed \(model.status(value))\(warning ? ", warning active" : "")\(changed.contains(name) ? ", changed since your last review" : "")")
    }
}

extension View {
    /// Explains why a control is unavailable, as a tooltip and a VoiceOver hint. Pass nil when it is available.
    @ViewBuilder func disabledReason(_ reason: String?) -> some View {
        if let reason { help(reason).accessibilityHint(reason) } else { self }
    }
}
