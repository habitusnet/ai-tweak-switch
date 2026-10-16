import AISwitchCore
import SwiftUI

/// Overview's answer to "what can AI on this Mac reach", grouped so each caveat sits beside what it
/// qualifies. macOS 27 has one AI settings pane, so the map has one link to it.
struct ExposureMapView: View {
    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("What AI can reach").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    .accessibilityLabel(observed.map { "What AI can reach, observed \($0)" } ?? "What AI can reach")
                if let observed {
                    Text("Observed \(observed)").font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
                }
                Spacer(minLength: 12)
                SettingsPaneLink(model: model)
            }
            if let exposure = model.exposure {
                let changed = Set(model.exposureChanges.map(\.label))
                ForEach(exposure.sections) { section in
                    group(section, changed: changed)
                }
                // A reading that changes, and its tag, fade rather than jump; opacity only, so Reduce Motion keeps it.
                .animation(.easeOut(duration: reduceMotion ? 0.15 : 0.25), value: changed)
            } else {
                ProgressView("Reading observed AI settings…").controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private var observed: String? {
        guard model.exposure != nil, let date = model.snapshot?.date else { return nil }
        return date.formatted(date: .omitted, time: .shortened)
    }

    private func group(_ section: ExposureState.Section, changed: Set<String>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(section.title).font(.headline).accessibilityAddTraits(.isHeader)
            if section.id == .apple {
                PreferenceStatusRows(model: model, inMap: true, changed: changed)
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
                    .transition(.opacity)
            }
        }
    }
}

/// Differences from the last reviewed observation; they stay listed until Mark as Reviewed.
struct WhatChangedView: View {
    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var acknowledged = 0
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
                    Label {
                        Text(status)
                    } icon: {
                        // One acknowledgement when a review settles the list, not on later visits.
                        Image(systemName: "checkmark.circle").symbolEffect(.bounce, options: .nonRepeating, value: acknowledged)
                    }
                    .transition(.opacity)
                    .onAppear {
                        guard !reduceMotion, model.reviewedThisSession,
                              let reviewed = model.exposureBaseline?.reviewed, Date().timeIntervalSince(reviewed) < 2 else { return }
                        acknowledged += 1
                    }
                    // "Reviewed just now" already says when; the date line would repeat it.
                    if !model.reviewedThisSession {
                        Text(caption(baseline)).font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Text(caption(baseline)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(model.exposureChangeGroups, id: \.title) { group in
                            VStack(alignment: .leading, spacing: 10) {
                                Text(group.title).font(.headline).accessibilityAddTraits(.isHeader)
                                ForEach(group.items, id: \.change.label) { item in
                                    row(item.change, group: group.title).padding(.leading, item.nested ? 18 : 0)
                                        .transition(.opacity)
                                }
                            }
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(changes.count == 1 ? "1 change" : "\(changes.count) changes")
                    Text("To limit what changed, use System Settings. Marking as reviewed changes no settings; it only updates what AI Switch compares with.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    AdaptiveActions {
                        // Prominent only when reviewing is the next step, so recovery keeps the lead when both are pending.
                        reviewButton(prominent: model.nextStep == .reviewChanges)
                        SettingsPaneLink(model: model, asButton: true)
                    }
                }
            } else {
                ProgressView("Reading your last review…").controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // The list grows and settles in place; Reduce Motion swaps it without movement.
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: model.exposureChanges)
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

    private func row(_ change: ExposureChange, group: String) -> some View {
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
        .accessibilityLabel("\(group), \(change.label): \(spoken)")
    }

    private var disabledReason: String? {
        if model.exposure == nil { return "AI settings have not been read yet." }
        if !model.canWrite { return "Recovery storage is not writable, so the review cannot be saved." }
        return nil
    }

    @ViewBuilder private func reviewButton(prominent: Bool) -> some View {
        let button = Button("Mark as Reviewed") { model.markExposureReviewed() }
            .disabled(disabledReason != nil)
            // One tooltip: the reason when disabled, otherwise what the button does.
            .help(disabledReason ?? "Saves what AI Switch observes now as the state later changes are compared with.")
            .accessibilityHint(disabledReason ?? "")
        if prominent { button.buttonStyle(.borderedProminent) } else { button }
    }
}

/// The one Apple Intelligence & Siri pane that exists on macOS 27; deeper panes are unverified.
struct SettingsPaneLink: View {
    @ObservedObject var model: AppModel
    var asButton = false
    var body: some View {
        let button = Button("Open Apple Intelligence & Siri Settings…") { model.openSettings() }
            .help("Opens Apple Intelligence & Siri in System Settings, where these features, extensions, and App Access are managed.")
        if asButton { button } else { button.buttonStyle(.link) }
    }
}
