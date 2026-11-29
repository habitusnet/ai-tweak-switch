import AISwitchCore
import Foundation

/// One action the plan sheet offers, with why it can't be chosen now (nil when it can).
struct PlanOption: Identifiable, Equatable {
    let id: PlanStepID
    let title: String
    let undoNote: String
    let unavailableReason: String?
}

/// The plan being built, reviewed or run. Ephemeral: never saved, gone when the sheet closes or the app quits.
struct ActionPlanSession {
    enum Phase: Equatable {
        case choosing, checking, reviewed, running, finished(PlanStopReason), restoring, restoreFinished(PlanStopReason)
    }
    var phase: Phase = .choosing
    var options: [PlanOption]
    var selected: Set<PlanStepID> = []
    var plan: ActionPlan?
    var reviewed: [PlanStepID: PreflightResult] = [:]
    var states: [PlanStepID: PlanStepState] = [:]
    var completed: [CompletedStep] = []
    var problem: String?

    var isWorking: Bool { [.checking, .running, .restoring].contains(phase) }
    /// Run stays disabled until every step's check is ready.
    var readyToRun: Bool {
        guard phase == .reviewed, let plan else { return false }
        return plan.steps.allSatisfy { if case .ready = reviewed[$0.id] { return true } else { return false } }
    }
    var canRestore: Bool {
        guard case .finished = phase, let plan else { return false }
        return PlanRunner.hasRestorable(plan, completed)
    }
}

extension AppModel {
    /// What a plan can include today. Admin quit and routing edits add one option and one adapter each.
    func planOptions() -> [PlanOption] {
        let siri = snapshot?.siri
        let siriReason = !recoveryRecords.isEmpty ? "Review the existing Siri change in History first."
            : siri == nil ? "Siri reads as Unknown, so no change can be prepared." : nil
        let helpers = processList.contains { Catalog.reclaimable.contains($0.name) }
        let siriTitle = siri.map { "Set Siri preference \($0 ? "Off" : "On")" } ?? "Change Siri preference"
        return [
            PlanOption(id: SiriPreferenceStep.stepID, title: siriTitle,
                       undoNote: "Can be restored while the preference still has the value AI Switch set.", unavailableReason: siriReason),
            PlanOption(id: HelperReclaimStep.stepID, title: "Request helper termination",
                       undoNote: "Can't be undone. Helpers may restart.",
                       unavailableReason: helpers ? nil : "No eligible helpers in the current sample."),
        ]
    }

    var planDisabledReason: String? { mutationDisabledReason }

    func openActionPlan() {
        guard canAct, actionPlan == nil else { return }
        actionPlan = ActionPlanSession(options: planOptions())
    }

    func closeActionPlan() {
        guard actionPlan?.isWorking != true else { return }
        actionPlan = nil
    }

    /// Back from review to the choices; nothing has run.
    func editActionPlan() {
        guard actionPlan?.phase == .reviewed else { return }
        actionPlan?.phase = .choosing; actionPlan?.plan = nil; actionPlan?.reviewed = [:]
    }

    func togglePlanStep(_ id: PlanStepID) {
        guard var session = actionPlan, session.phase == .choosing,
              session.options.first(where: { $0.id == id })?.unavailableReason == nil else { return }
        if session.selected.contains(id) { session.selected.remove(id) } else { session.selected.insert(id) }
        session.phase = .choosing; session.plan = nil; session.reviewed = [:]; session.problem = nil
        actionPlan = session
    }

    /// The adapters for the chosen options, in offered order. Order is a sequencing choice, not a claim of effect:
    /// helper termination runs after a Siri change in the same plan.
    func planActions(for selected: Set<PlanStepID>) -> [any PlannableAction] {
        var actions: [any PlannableAction] = []
        if selected.contains(SiriPreferenceStep.stepID), let current = snapshot?.siri {
            actions.append(SiriPreferenceStep(target: !current, read: readSiriPreference, write: writeSiriPreference,
                                              hasUnresolvedChange: { [weak self] in await self?.recoveryRecords.isEmpty == false }))
        }
        if selected.contains(HelperReclaimStep.stepID) {
            let capture = captureSnapshot
            actions.append(HelperReclaimStep(dependencies: selected.contains(SiriPreferenceStep.stepID) ? [SiriPreferenceStep.stepID] : [],
                                             sample: { capture(false).processes }, signal: planReclaimSignal))
        }
        return actions
    }

    /// Orders the chosen steps and runs each one's read-only check. Writes nothing.
    func reviewActionPlan() {
        guard canAct, var session = actionPlan, session.phase == .choosing else { return }
        do {
            session.plan = try ActionPlan(planActions(for: session.selected))
        } catch {
            session.problem = error.localizedDescription; actionPlan = session; return
        }
        session.phase = .checking; session.problem = nil; session.states = [:]
        actionPlan = session
        let steps = session.plan?.steps ?? []
        Task {
            var results: [PlanStepID: PreflightResult] = [:]
            for step in steps { results[step.id] = await step.preflight() }
            guard actionPlan?.phase == .checking else { return }
            actionPlan?.reviewed = results
            actionPlan?.phase = .reviewed
        }
    }

    func runActionPlan() {
        guard canAct, var session = actionPlan, session.readyToRun, let plan = session.plan else { return }
        var reviewed: [PlanStepID: PreflightReading] = [:]
        for (id, result) in session.reviewed { if case .ready(let reading) = result { reviewed[id] = reading } }
        session.phase = .running
        session.states = Dictionary(uniqueKeysWithValues: plan.steps.map { ($0.id, PlanStepState.waiting) })
        actionPlan = session
        message = "Running the reviewed plan one step at a time…"
        let recorder = planRecorder()
        let update: PlanRunner.Update = { [weak self] id, state in await self?.planStepChanged(id, state) }
        runPlanWork { [self] in
            let result = await PlanRunner.run(plan, reviewed: reviewed, recorder: recorder, update: update)
            actionPlan?.completed = result.completed
            actionPlan?.phase = .finished(result.stop)
            (pendingSeverity, message) = Self.planMessage(result.stop, completed: result.completed.count, total: plan.steps.count)
        }
    }

    func stopActionPlan() { cancelPlanWork() }

    /// Restores completed restorable steps in reverse order, each by updating its own record.
    func restoreActionPlan() {
        guard canAct, let session = actionPlan, session.canRestore, let plan = session.plan else { return }
        actionPlan?.phase = .restoring
        message = "Restoring completed changes, newest first…"
        let recorder = planRecorder(), completed = session.completed
        let update: PlanRunner.Update = { [weak self] id, state in await self?.planStepChanged(id, state) }
        runPlanWork { [self] in
            let result = await PlanRunner.restore(plan, completed: completed, recorder: recorder, update: update)
            actionPlan?.phase = .restoreFinished(result.stop)
            if result.stop == .completed {
                pendingSeverity = .success; message = "Completed changes were restored where AI Switch could verify them. Steps that can't be undone were left as they are."
            } else {
                pendingSeverity = .warning; message = "Restoring stopped. Review History; no write was made for the step that stopped."
            }
        }
    }

    private func planStepChanged(_ id: PlanStepID, _ state: PlanStepState) { actionPlan?.states[id] = state }

    static func planMessage(_ stop: PlanStopReason, completed: Int, total: Int) -> (MessageSeverity, String) {
        switch stop {
        case .completed: return (.success, "All \(total) plan steps finished. Each is recorded in History.")
        case .cancelled: return (.warning, "The plan was stopped after \(completed) of \(total) steps. Completed steps are recorded in History.")
        case .blocked: return (.warning, "The plan stopped before a step whose check didn't pass. \(completed) of \(total) steps ran.")
        case .failed: return (.failure, "The plan stopped at a failed step. \(completed) of \(total) steps finished; review History.")
        case .recordingUnavailable: return (.failure, "Recovery history can't record new changes, so the plan stopped. \(completed) of \(total) steps finished.")
        }
    }

    /// The model's own begin/finish, so availability, status and journal failure handling stay in one place.
    private func planRecorder() -> PlanRecorder {
        PlanRecorder(begin: { [weak self] record in
            guard let self else { throw ControlError.message("AI Switch is closing.") }
            try await self.begin(record)
        }, finish: { [weak self] record, state, detail in
            guard let self else { return false }
            await self.finish(record, state: state, detail: detail)
            return await self.records.contains { $0.id == record.id && $0.state == state }
        }, current: { [weak self] id in
            await self?.records.first { $0.id == id }
        }, canStart: { [weak self] in
            await self?.planCanStartStep == true
        })
    }

    /// `busy` is held by the plan itself, so a step may start while history is writable and AI Switch isn't quitting.
    private var planCanStartStep: Bool { canWrite && !availability.quitting }
}
