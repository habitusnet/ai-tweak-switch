import AISwitchCore
import SwiftUI

/// Choose several actions, review them in run order, run them one at a time, then optionally restore what can be.
struct ActionPlanSheet: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Group {
            if let session = model.actionPlan {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Plan several changes").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text(Self.intro).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            if session.plan == nil {
                                choices(session)
                            } else {
                                steps(session)
                            }
                            if let problem = session.problem {
                                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if let reason = model.planDisabledReason, !session.isWorking {
                        Text(reason).font(.callout).foregroundStyle(.secondary)
                    }
                    actions(session)
                }
                .padding(24)
            }
        }
        .frame(width: 640, height: 520)
        .accessibilityAction(.escape) { model.closeActionPlan() }
    }

    static let intro = "Steps run one at a time, in the order shown. Each is checked again just before it runs and recorded in History on its own. The plan stops at the first step that fails or whose check changed. The plan itself is not saved."

    private func choices(_ session: ActionPlanSession) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(session.options) { option in
                Toggle(isOn: Binding(get: { session.selected.contains(option.id) }, set: { _ in model.togglePlanStep(option.id) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(option.title)
                        Text(option.unavailableReason ?? option.undoNote).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.checkbox)
                .disabled(because: option.unavailableReason)
            }
        }
    }

    private func steps(_ session: ActionPlanSession) -> some View {
        let ordered = session.plan?.steps ?? []
        return VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(ordered.enumerated()), id: \.element.id) { index, step in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(index + 1). \(step.title)").font(.headline)
                        Spacer()
                        if let state = session.states[step.id] { Text(Self.label(state)).font(.callout).foregroundStyle(.secondary) }
                    }
                    if !step.dependencies.isEmpty {
                        let names = step.dependencies.compactMap { id in ordered.first { $0.id == id }?.title }
                        Text("Runs after: \(names.joined(separator: ", "))").font(.callout)
                    }
                    switch session.reviewed[step.id] {
                    case .ready(let reading)?: Text(reading.summary).font(.callout)
                    case .blocked(let reason)?: Label(reason, systemImage: "xmark.octagon").font(.callout).foregroundStyle(.orange)
                    case nil: Text("Checking…").font(.callout).foregroundStyle(.secondary)
                    }
                    Text(step.undoNote).font(.caption).foregroundStyle(.secondary)
                    if let detail = session.states[step.id].flatMap(Self.detail) {
                        Text(ModelDescriptor.readableTitle(detail)).font(.caption).textSelection(.enabled)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder private func actions(_ session: ActionPlanSession) -> some View {
        HStack {
            switch session.phase {
            case .running, .restoring:
                Spacer()
                Button("Stop") { model.stopActionPlan() }.keyboardShortcut(.cancelAction)
            case .finished, .restoreFinished:
                if session.canRestore {
                    Button("Restore Completed Changes") { model.restoreActionPlan() }
                        .disabled(because: model.planDisabledReason)
                }
                Spacer()
                Button("Done") { model.closeActionPlan() }.keyboardShortcut(.defaultAction)
            case .choosing, .checking, .reviewed:
                Button("Cancel") { model.closeActionPlan() }.keyboardShortcut(.cancelAction)
                Spacer()
                if session.phase == .choosing {
                    Button("Review Plan") { model.reviewActionPlan() }.buttonStyle(.borderedProminent)
                        .disabled(because: model.planDisabledReason ?? (session.selected.isEmpty ? "Choose at least one action." : nil))
                } else {
                    Button("Change Plan") { model.editActionPlan() }.disabled(because: session.phase == .checking ? "Checks are still running." : nil)
                    Button("Run Plan") { model.runActionPlan() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                        .disabled(because: model.planDisabledReason ?? (session.readyToRun ? nil
                            : session.phase == .checking ? "Checks are still running." : "A step can't run now. Change the plan or cancel."))
                }
            }
        }
    }

    static func label(_ state: PlanStepState) -> String {
        switch state {
        case .waiting: "Waiting"
        case .checking: "Checking"
        case .running: "Running"
        case .done(let state, _): state.label
        case .skipped: "Skipped"
        case .blocked: "Didn't run"
        case .failed: "Failed"
        case .notRun: "Not run"
        case .restoring: "Restoring"
        case .restored: "Restored"
        case .notRestorable: "Can't be undone"
        case .alreadyResolved: "Already resolved"
        case .restoreStopped: "Not restored"
        }
    }

    static func detail(_ state: PlanStepState) -> String? {
        switch state {
        case .done(_, let text), .skipped(let text), .blocked(let text), .failed(let text), .notRun(let text), .restored(let text),
             .notRestorable(let text), .alreadyResolved(let text), .restoreStopped(let text): text
        case .waiting, .checking, .running, .restoring: nil
        }
    }
}
