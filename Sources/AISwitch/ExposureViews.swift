import AISwitchCore
import SwiftUI

/// Overview's answer to "what can AI on this Mac reach": the two preference states, then the wider map.
struct ExposureMapView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("What AI can reach").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            PreferenceStatusRows(model: model)
            if let exposure = model.exposure {
                VStack(alignment: .leading, spacing: 10) {
                    // The first two observations repeat the preference rows above.
                    ForEach(Array(exposure.observations.dropFirst(2).enumerated()), id: \.offset) { _, row in
                        EvidenceValue(label: row.label, value: row.value)
                    }
                }.padding(.top, 4)
            } else {
                ProgressView("Reading observed AI settings…").controlSize(.small)
            }
            Text("Observed from undocumented, read-only sources. Unknown means a source could not be read. Stored preferences do not verify feature behavior or network privacy. Profile blocks come from restriction profiles; settings applied through device management may not appear. Which apps Siri learns from is not readable here; review it under Siri → App Access.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button("Open Apple Intelligence & Siri…") { model.openSettings() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}

/// Differences from the last reviewed observation; they stay listed until Mark as Reviewed.
struct WhatChangedView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("What changed").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            if let problem = model.exposureBaselineProblem {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                reviewButton(prominent: false)
            } else if let baseline = model.exposureBaseline {
                let changes = model.exposureChanges
                if changes.isEmpty {
                    Label(model.baselineRecordedThisSession ? "Baseline recorded. Later changes will be listed here." : "No changes since your last review.",
                          systemImage: "checkmark.circle")
                } else {
                    ForEach(Array(changes.enumerated()), id: \.offset) { _, change in row(change) }
                    reviewButton(prominent: true)
                }
                Text(caption(baseline)).font(.caption).foregroundStyle(.secondary)
            } else {
                ProgressView("Reading your last review…").controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private func caption(_ baseline: ExposureBaseline) -> String {
        var text = "Compared with \(model.baselineRecordedThisSession ? "the baseline recorded" : "your review on") \(baseline.reviewed.formatted(date: .abbreviated, time: .shortened)), macOS \(baseline.osVersion)."
        if baseline.osVersion != model.os { text += " macOS has been updated since then." }
        return text
    }

    private func row(_ change: ExposureChange) -> some View {
        let symbol = switch change.kind { case .added: "plus.circle"; case .removed: "minus.circle"; case .changed: "arrow.triangle.2.circlepath" }
        let detail = switch change.kind {
        case .added: "New: \(change.after ?? "")"
        case .removed: "No longer observed (was \(change.before ?? ""))"
        case .changed: "\(change.before ?? "") → \(change.after ?? "")"
        }
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(.secondary).accessibilityHidden(true)
            Text(change.label)
            Spacer(minLength: 12)
            Text(detail).multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(change.label): \(detail)")
    }

    @ViewBuilder private func reviewButton(prominent: Bool) -> some View {
        let button = Button("Mark as Reviewed") { model.markExposureReviewed() }
            .disabled(model.exposure == nil || !model.canWrite)
            .disabledReason(model.canWrite ? nil : "Recovery storage is not writable, so the review cannot be saved.")
        if prominent { button.buttonStyle(.borderedProminent) } else { button }
    }
}
