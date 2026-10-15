import AISwitchCore
import SwiftUI

/// Overview's answer to "what can AI on this Mac reach", grouped so each caveat sits beside what it
/// qualifies and each group says where to change it.
struct ExposureMapView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .firstTextBaseline) {
                Text("What AI can reach").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 12)
                if let date = model.snapshot?.date, model.exposure != nil {
                    Text("Observed \(date.formatted(date: .omitted, time: .shortened))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if let exposure = model.exposure {
                let changed = Set(model.exposureChanges.map(\.label))
                ForEach(exposure.sections) { section in
                    group(section, changed: changed)
                }
            } else {
                ProgressView("Reading observed AI settings…").controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private func group(_ section: ExposureState.Section, changed: Set<String>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(section.title).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 12)
                Button("Open Settings…") { model.openSettings() }
                    .buttonStyle(.link)
                    .help("Opens Apple Intelligence & Siri in System Settings.")
                    .accessibilityLabel("Open Apple Intelligence & Siri settings for \(section.title)")
            }
            if section.id == .apple {
                // The two preference states keep their larger, shared presentation.
                PreferenceStatusRows(model: model, changed: changed)
            }
            ForEach(section.rows.filter { section.id != .apple || !PreferenceStatusRows.labels.contains($0.label) }, id: \.label) { row in
                // A group's summary row repeats the group title, so it reads as "Providers" inside it.
                ExposureRow(row: row, title: row.label == section.title ? "Providers" : row.label, changed: changed.contains(row.label))
            }
            Text(section.note).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .contain)
    }
}

/// One observed reading. Long values sit under their label so they stay next to what they describe.
private struct ExposureRow: View {
    let row: ExposureState.Section.Row
    let title: String
    let changed: Bool
    private var stacked: Bool { row.value.count > 28 }

    var body: some View {
        Group {
            if stacked {
                VStack(alignment: .leading, spacing: 3) {
                    label
                    Text(row.value).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 20) {
                    label
                    Spacer(minLength: 12)
                    Text(row.value).multilineTextAlignment(.trailing).monospacedDigit().textSelection(.enabled)
                }
            }
        }
        .padding(.leading, row.nested ? 18 : 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.label): observed \(row.value)\(changed ? ", changed since your last review" : "")")
    }

    private var label: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if changed {
                Text("Changed").font(.caption.weight(.semibold)).foregroundStyle(.tint)
            }
        }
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
                    Label(status, systemImage: "checkmark.circle")
                    Text(caption(baseline)).font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(caption(baseline)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(changes, id: \.label) { change in row(change) }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(changes.count == 1 ? "1 change" : "\(changes.count) changes")
                    reviewButton(prominent: true)
                }
            } else {
                ProgressView("Reading your last review…").controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private var status: String {
        if model.reviewedThisSession { return "Reviewed just now. Later changes will be listed here." }
        if model.baselineRecordedThisSession { return "Baseline recorded. Later changes will be listed here." }
        return "No changes since your last review."
    }

    private func caption(_ baseline: ExposureBaseline) -> String {
        let reference = model.baselineRecordedThisSession && !model.reviewedThisSession ? "the baseline recorded" : "your review on"
        var text = "Compared with \(reference) \(baseline.reviewed.formatted(date: .abbreviated, time: .shortened)), macOS \(baseline.osVersion)."
        if baseline.osVersion != model.os { text += " macOS has been updated since then." }
        return text
    }

    private func row(_ change: ExposureChange) -> some View {
        let symbol = switch change.kind { case .added: "plus.circle"; case .removed: "minus.circle"; case .changed: "arrow.triangle.2.circlepath" }
        let before = change.before ?? "", after = change.after ?? ""
        let detail: Text = switch change.kind {
        case .added: Text("New: \(after)")
        case .removed: Text("No longer observed (was \(before))")
        case .changed: Text("\(before) \(Image(systemName: "arrow.right")) \(after)")
        }
        let spoken = switch change.kind {
        case .added: "new, \(after)"
        case .removed: "no longer observed, was \(before)"
        case .changed: "changed from \(before) to \(after)"
        }
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(.secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(change.label).fontWeight(.medium)
                detail.foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(change.label): \(spoken)")
    }

    private var disabledReason: String? {
        if model.exposure == nil { return "AI settings have not been read yet." }
        if !model.canWrite { return "Recovery storage is not writable, so the review cannot be saved." }
        return nil
    }

    @ViewBuilder private func reviewButton(prominent: Bool) -> some View {
        let button = Button("Mark as Reviewed") { model.markExposureReviewed() }
            .disabled(disabledReason != nil)
            .disabledReason(disabledReason)
            .help("Saves what AI Switch observes now as the state later changes are compared with.")
        if prominent { button.buttonStyle(.borderedProminent) } else { button }
    }
}
