import SwiftUI

/// Joins complete spoken clauses without introducing doubled sentence punctuation.
enum AccessibilityText {
    static func sentences(_ parts: [String?]) -> String {
        parts.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .reduce("") { text, part in
                guard !text.isEmpty else { return part }
                return text + (text.last.map { ".!?…".contains($0) } == true ? " " : ". ") + part
            }
    }
}

/// Shared visual feedback. Announcements belong to AppModel so multiple windows don't repeat them.
struct StatusMessageView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: model.messageSeverity.symbol)
                .foregroundStyle(model.messageSeverity == .warning ? AnyShapeStyle(.orange) : model.messageSeverity == .failure ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                .padding(.top, 2)
                .accessibilityLabel(model.messageSeverity == .failure ? "Failed" : model.messageSeverity == .warning ? "Warning" : model.messageSeverity == .success ? "Done" : "Status")
            // Don't force vertical fixedSize here: it once inflated the workspace's minimum height.
            Text(model.message).font(.callout).textSelection(.enabled)
            Spacer(minLength: 0)
            Button { model.message = "" } label: { Image(systemName: "xmark") }
                .buttonStyle(.plain).accessibilityLabel("Dismiss message")
                .keyboardShortcut(.cancelAction).help("Dismiss message (Esc)")
        }.padding(14).background(.bar)
    }
}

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
    /// Disables a control exactly when there is a reason, and gives that reason as a tooltip and a VoiceOver
    /// hint. One value drives both, so a control can't be disabled without saying why. No branch: an
    /// enabled control keeps the same view identity, and an empty help or hint string shows nothing.
    func disabled(because reason: String?) -> some View {
        disabled(reason != nil).help(reason ?? "").accessibilityHint(reason ?? "")
    }
}
