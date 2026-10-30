import AISwitchCore
import SwiftUI

struct GuidedReviewEntry: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let counts = model.confirmedReviewCounts
        let disabledReason = disabledReasonText
        VStack(alignment: .leading, spacing: 12) {
            Text("Review settings AI Switch can't read")
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text(Self.summary(confirmed: counts.confirmed, remaining: counts.remaining))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Text("Check these settings yourself, then save what you find. Answers stay on this Mac, don't change system settings, and need checking again after a macOS update.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let latest = Self.expiryDate(in: model, rows: model.exposure?.rows ?? []) {
                Label(Self.expiryCallout(latest: latest), systemImage: "exclamationmark.circle")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if conflictCount > 0 {
                Text(conflictCount == 1
                    ? "1 saved answer conflicts with an observed reading. The observed reading stays primary."
                    : "\(conflictCount) saved answers conflict with observed readings. The observed readings stay primary.")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let problem = model.confirmedSettingsProblem {
                Text(problem)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let disabledReason {
                Text(disabledReason)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(counts.remaining == 0 ? "Review Saved Answers…" : "Start Guided Review…") {
                model.openGuidedReview()
            }
            .disabled(disabledReason != nil)
            .disabledReason(disabledReason)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    static func summary(confirmed: Int, remaining: Int) -> String {
        "\(confirmed) of \(GuidedReviewSession.steps.count) settings confirmed · \(remaining) still \(remaining == 1 ? "needs" : "need") checking"
    }

    static func expiryCallout(latest: Date) -> String {
        "Saved answers expired after a macOS update. The latest answer was \(latest.formatted(date: .abbreviated, time: .shortened)); review those settings again."
    }

    static func expiryDate(in model: AppModel, rows: [ExposureState.Section.Row]) -> Date? {
        model.reviewableReaders.compactMap { reader -> Date? in
            let row = rows.first { $0.readerID == reader }
            guard case .expired(let answered) = GuidedReviewSheet.confirmation(for: reader, row: row, in: model) else { return nil }
            return answered
        }.max()
    }

    static func conflictCount(in model: AppModel, rows: [ExposureState.Section.Row]) -> Int {
        model.reviewableReaders.count { reader in
            let row = rows.first { $0.readerID == reader }
            if case .conflict = GuidedReviewSheet.confirmation(for: reader, row: row, in: model) { return true }
            return false
        }
    }

    var disabledReasonText: String? { model.guidedReviewDisabledReason }

    private var conflictCount: Int {
        Self.conflictCount(in: model, rows: model.exposure?.rows ?? [])
    }
}

struct GuidedReviewSheet: View {
    @ObservedObject var model: AppModel
    @AccessibilityFocusState(for: .voiceOver) private var headingFocus: ExposureReaderID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if let session = model.guidedReview {
                ScrollView {
                    step(session)
                        .padding(24)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .id(session.current)
                        .transition(.opacity)
                }
                .onAppear { headingFocus = session.current }
                .onChange(of: session.index) { _, _ in headingFocus = session.current }
                .animation(.easeOut(duration: reduceMotion ? 0.15 : 0.25), value: session.index)
            }
        }
        .frame(width: 680, height: 600)
        .accessibilityAction(.escape) { model.closeGuidedReview() }
    }

    private func step(_ session: GuidedReviewSession) -> some View {
        let reader = session.current
        let labels = reader.answerLabels
        return VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text(label(for: reader))
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($headingFocus, equals: reader)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(session.stepNumber) of \(GuidedReviewSession.steps.count)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                if let instruction = reader.reviewInstruction {
                    Text(instruction)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Divider()
            currentState(reader)
            paneControl(reader)
            if let problem = model.confirmedSettingsProblem {
                Text(problem)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 12) {
                Text("After checking, what is the current setting?")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                AdaptiveActions {
                    Button(labels.yes) { model.guidedReviewAnswer(true) }
                        .disabled(model.confirmedSettingsSaving || model.guidedReviewDisabledReason != nil)
                        .disabledReason(savingReason ?? model.guidedReviewDisabledReason)
                    Button(labels.no) { model.guidedReviewAnswer(false) }
                        .disabled(model.confirmedSettingsSaving || model.guidedReviewDisabledReason != nil)
                        .disabledReason(savingReason ?? model.guidedReviewDisabledReason)
                    Button("Not sure") { model.guidedReviewNotSure() }
                        .disabled(model.confirmedSettingsSaving
                            || (model.confirmedSettings?.answer(for: reader) != nil && model.guidedReviewDisabledReason != nil))
                        .disabledReason(savingReason ?? (model.confirmedSettings?.answer(for: reader) != nil
                            ? model.guidedReviewDisabledReason : nil))
                }
            }
            Divider()
            SplitActions {
                Button("Back") { model.guidedReviewBack() }
                    .disabled(session.isFirst || model.confirmedSettingsSaving)
                    .disabledReason(savingReason)
                Button("Skip") { model.guidedReviewSkip() }
                    .disabled(model.confirmedSettingsSaving)
                    .disabledReason(savingReason)
            } trailing: {
                Button("Done for Now") { model.closeGuidedReview() }
                    .keyboardShortcut(.cancelAction)
            }
        }
    }

    @ViewBuilder
    private func currentState(_ reader: ExposureReaderID) -> some View {
        let row = observedRow(reader)
        let resolution = Self.confirmation(for: reader, row: row, in: model)
        VStack(alignment: .leading, spacing: 8) {
            EvidenceValue(label: "Current state", value: Self.stateValue(reader, row: row, resolution: resolution))
            Text(Self.stateDetail(reader, row: row, resolution: resolution,
                                  hasSavedAnswer: model.confirmedSettings?.answer(for: reader) != nil))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func paneControl(_ reader: ExposureReaderID) -> some View {
        if let pane = reader.pane {
            VStack(alignment: .leading, spacing: 8) {
                Text(pane.path)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if pane.inSystemSettings {
                    Button(pane.url == nil ? "Open System Settings…" : "Open \(pane.title) Settings…") {
                        model.openPane(pane)
                    }
                    .buttonStyle(.link)
                    .help(pane.url == nil ? "Opens System Settings. Follow the path above to reach \(pane.title)." : "Opens \(pane.path).")
                }
            }
        }
    }

    static func confirmation(for reader: ExposureReaderID, row: ExposureState.Section.Row?,
                             in model: AppModel) -> ConfirmedResolution {
        model.confirmation(for: reader, observed: observedValue(for: reader, row: row))
    }

    static func stateValue(_ reader: ExposureReaderID, row: ExposureState.Section.Row?,
                           resolution: ConfirmedResolution) -> String {
        switch resolution {
        case .none:
            return row?.value ?? "Needs checking"
        case .confirmed(let value, _):
            return value ? reader.answerLabels.yes : reader.answerLabels.no
        case .conflict:
            return row?.value ?? "Observed value differs from your answer"
        case .expired, .unreadableBuild:
            return "Needs checking"
        }
    }

    static func stateDetail(_ reader: ExposureReaderID, row: ExposureState.Section.Row?,
                            resolution: ConfirmedResolution, hasSavedAnswer: Bool) -> String {
        switch resolution {
        case .none:
            if let row, observedValue(for: reader, row: row) != nil {
                if hasSavedAnswer {
                    return "The observed reading matches your saved answer. Observed readings stay primary."
                }
                return "Observed directly by AI Switch; no saved answer is needed."
            }
            return "AI Switch can't read this setting. Check it yourself; your answer doesn't change it."
        case .confirmed(_, let answered):
            return "You confirmed this answer on \(Self.answerDate(answered)). AI Switch can't read this setting; the answer doesn't change it."
        case .expired(let answered):
            return "Your answer from \(Self.answerDate(answered)) expired after a macOS update. Check and answer again."
        case .unreadableBuild(let answered):
            return "Your answer from \(Self.answerDate(answered)) can't be applied because the macOS build could not be read."
        case .conflict(let answered):
            return "The observed reading differs from the answer you saved on \(Self.answerDate(answered)). The observed reading stays primary."
        }
    }

    private static func observedValue(for reader: ExposureReaderID, row: ExposureState.Section.Row?) -> Bool? {
        switch row?.value {
        case reader.answerLabels.yes: true
        case reader.answerLabels.no: false
        default: nil
        }
    }

    private func label(for reader: ExposureReaderID) -> String {
        observedRow(reader)?.label ?? reader.rawValue
    }

    private func observedRow(_ reader: ExposureReaderID) -> ExposureState.Section.Row? {
        model.exposure?.rows.first { $0.readerID == reader }
    }

    private var savingReason: String? {
        model.confirmedSettingsSaving ? "Wait for the answer to finish saving." : nil
    }

    private static func answerDate(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }
}
