import AISwitchCore
import Foundation

/// One action the plan sheet offers, with why it can't be chosen now (nil when it can).
struct PlanOption: Identifiable, Equatable {
    let id: PlanStepID
    let title: String
    let undoNote: String
    let unavailableReason: String?
    /// Options in the same group exclude each other (two endpoints for one tool).
    var group: String? = nil
}

/// The plan being built, reviewed or run. Ephemeral: never saved, gone when the sheet closes or the app quits.
struct ActionPlanSession {
    enum Phase: Equatable {
        case choosing, checking, reviewed, running, finished(PlanStopReason), restoring, restoreFinished(PlanStopReason)
    }
    var phase: Phase = .choosing
    var options: [PlanOption]
    /// The Siri value offered when the sheet opened, so a later reading can't flip the step the person chose.
    var siriTarget: Bool? = nil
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
    /// What a plan can include: the Siri change, same-user helper termination, routing control for each observed
    /// target, and administrator quit for each approved system-owned helper (none until `Catalog.adminReclaimable` lists one).
    func planOptions() -> [PlanOption] {
        let siri = snapshot?.siri
        let siriReason = !recoveryRecords.isEmpty ? "Review the existing Siri change in History first."
            : siri == nil ? "Siri reads as Unknown, so no change can be prepared." : nil
        let helpers = processList.contains { Catalog.reclaimable.contains($0.name) }
        let siriTitle = siri.map { "Set Siri preference \($0 ? "Off" : "On")" } ?? "Change Siri preference"
        var options = [
            PlanOption(id: SiriPreferenceStep.stepID, title: siriTitle,
                       undoNote: "Can be restored while the preference still has the value AI Switch set.", unavailableReason: siriReason),
        ]
        for entry in planRouteEntries {
            for target in routeTargets(for: entry) {
                options.append(PlanOption(id: RouteEditStep.stepID(harnessID: entry.id, target: target),
                                          title: "Point \(entry.label) at \(RouteControlPresentation.targetTitle(target))",
                                          undoNote: "Can be restored while the setting still holds what AI Switch wrote.",
                                          unavailableReason: routeControlDisabledReason(for: entry), group: "route.\(entry.id)"))
            }
        }
        options.append(PlanOption(id: HelperReclaimStep.stepID, title: "Request helper termination",
                                  undoNote: "Can't be undone. Helpers may restart.",
                                  unavailableReason: helpers ? nil : "No eligible helpers in the current sample."))
        for target in adminQuitTargets {
            options.append(PlanOption(id: AdminQuitStep.stepID(target), title: "Ask to quit \(target.name) (needs admin)",
                                      undoNote: "Can't be undone. macOS asks for the administrator password; the helper may start again.",
                                      unavailableReason: admin.readingProfiles ? "Wait for the profile read to finish." : nil))
        }
        return options
    }

    /// Harnesses whose endpoint routing control can change in this model.
    private var planRouteEntries: [HarnessEntry] {
        guard let environment = routeControl else { return [] }
        return environment.catalogue.harnesses.filter { Self.editableRouteSetting($0) != nil }
    }

    var planDisabledReason: String? { mutationDisabledReason }

    func openActionPlan() {
        guard canAct, actionPlan == nil else { return }
        actionPlan = ActionPlanSession(options: planOptions(), siriTarget: snapshot?.siri.map { !$0 })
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
        if session.selected.contains(id) {
            session.selected.remove(id)
        } else {
            if let group = session.options.first(where: { $0.id == id })?.group {
                session.selected.subtract(session.options.filter { $0.group == group }.map(\.id))
            }
            session.selected.insert(id)
        }
        session.phase = .choosing; session.plan = nil; session.reviewed = [:]; session.problem = nil
        actionPlan = session
    }

    /// The adapters for the chosen options, in offered order. Order is a sequencing choice, not a claim of effect:
    /// the Siri change first, then endpoint changes, then same-user helper termination, then administrator quits.
    func planActions(for selected: Set<PlanStepID>, siriTarget: Bool?) -> [any PlannableAction] {
        var actions: [any PlannableAction] = []
        if selected.contains(SiriPreferenceStep.stepID), let target = siriTarget {
            actions.append(SiriPreferenceStep(target: target, read: readSiriPreference, write: writeSiriPreference,
                                              hasUnresolvedChange: { [weak self] in await self?.recoveryRecords.isEmpty == false }))
        }
        if let environment = routeControl {
            for entry in planRouteEntries {
                guard let setting = Self.editableRouteSetting(entry) else { continue }
                for target in routeTargets(for: entry) where selected.contains(RouteEditStep.stepID(harnessID: entry.id, target: target)) {
                    actions.append(RouteEditStep(harnessID: entry.id, harnessLabel: entry.label, setting: setting, target: target,
                                                 path: RouteEditor.expandedPath(setting, home: environment.home),
                                                 servers: environment.catalogue.localServers ?? [], sockets: environment.sockets,
                                                 uid: environment.uid,
                                                 blockedReason: { [weak self] in await self?.liveRouteBlockedReason(entry) },
                                                 managedSetsEndpoint: { [settings = entry.routeSettings ?? [], home = environment.home] in
                                                     RouteEditor.managedSetsEndpoint(settings, home: home) }))
                }
            }
        }
        if selected.contains(HelperReclaimStep.stepID) {
            let capture = captureSnapshot
            actions.append(HelperReclaimStep(dependencies: selected.contains(SiriPreferenceStep.stepID) ? [SiriPreferenceStep.stepID] : [],
                                             sample: { capture(false).processes }, signal: planReclaimSignal))
        }
        let earlierHelpers = [SiriPreferenceStep.stepID, HelperReclaimStep.stepID].filter(selected.contains)
        let admin = admin
        for target in adminQuitTargets where selected.contains(AdminQuitStep.stepID(target)) {
            let pid = target.pid
            actions.append(AdminQuitStep(target: target, dependencies: earlierHelpers, allowlist: admin.allowlist,
                                         authorizer: admin.authorizer, lookup: admin.lookup,
                                         report: { @MainActor outcome in admin.quitResults[pid] = outcome }))
        }
        return actions
    }

    /// Orders the chosen steps and runs each one's read-only check. Writes nothing.
    func reviewActionPlan() {
        guard canAct, var session = actionPlan, session.phase == .choosing else { return }
        let actions = planActions(for: session.selected, siriTarget: session.siriTarget)
        // A chosen option whose target disappeared (a server stopped, a helper exited) is never dropped silently.
        let missing = session.selected.subtracting(actions.map(\.id))
        if !missing.isEmpty {
            let titles = session.options.filter { missing.contains($0.id) }.map(\.title)
            session.problem = "No longer available: \(titles.joined(separator: ", ")). Close the plan and open it again to see what can be done now."
            actionPlan = session; return
        }
        do {
            session.plan = try ActionPlan(actions)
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
        guard canAct, !admin.readingProfiles, var session = actionPlan, session.readyToRun, let plan = session.plan else { return }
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
            if plan.steps.contains(where: { $0 is RouteEditStep }) { requestRoutingSnapshot() }
        }
    }

    func stopActionPlan() { cancelPlanWork() }

    /// Restores completed restorable steps in reverse order, each by updating its own record.
    func restoreActionPlan() {
        guard canAct, !admin.readingProfiles, let session = actionPlan, session.canRestore, let plan = session.plan else { return }
        actionPlan?.phase = .restoring
        message = "Restoring completed changes, newest first…"
        let recorder = planRecorder(), completed = session.completed
        let update: PlanRunner.Update = { [weak self] id, state in await self?.planStepChanged(id, state) }
        runPlanWork { [self] in
            let result = await PlanRunner.restore(plan, completed: completed, recorder: recorder, update: update)
            actionPlan?.phase = .restoreFinished(result.stop)
            (pendingSeverity, message) = Self.restoreMessage(result, title: { plan.step($0)?.title })
            if plan.steps.contains(where: { $0 is RouteEditStep }) { requestRoutingSnapshot() }
        }
    }

    private func planStepChanged(_ id: PlanStepID, _ state: PlanStepState) { actionPlan?.states[id] = state }

    static func restoreMessage(_ result: PlanRunResult, title: (PlanStepID) -> String? = { _ in nil }) -> (MessageSeverity, String) {
        if result.stop == .completed {
            return (.success, "Completed changes were restored where AI Switch could verify them. Steps that can't be undone were left as they are.")
        }
        if result.stop == .recordingUnavailable {
            return (.failure, "Recovery history can't record changes, so restoring stopped. Steps marked Restored were changed; the last one may not be recorded in History.")
        }
        var stopped: String?
        if case .failed(let id) = result.stop, let name = title(id) { stopped = "“\(name)”" }
        if result.stoppedMayHaveWritten {
            return (.failure, "Restoring stopped at \(stopped ?? "a step"), which may have changed its setting; the result isn't confirmed. Review that step in History.")
        }
        return (.warning, "Restoring stopped at \(stopped ?? "a step"). Review History; no write was made for that step.")
    }

    static func planMessage(_ stop: PlanStopReason, completed: Int, total: Int) -> (MessageSeverity, String) {
        switch stop {
        case .completed: return (.success, "All \(total) plan steps finished. Each is recorded in History.")
        case .cancelled: return (.warning, "The plan was stopped after \(completed) of \(total) steps. Completed steps are recorded in History.")
        case .blocked: return (.warning, "The plan stopped before a step whose check didn't pass. \(completed) of \(total) steps ran.")
        case .failed: return (.failure, "The plan stopped at a failed step. \(completed) of \(total) steps finished; review History.")
        case .recordingUnavailable: return (.failure, "Recovery history can't record new changes, so the plan stopped. \(completed) of \(total) steps finished.")
        case .cancelledByPerson: return (.warning, "You cancelled step \(completed + 1). Nothing after it ran.")
        case .skipped: return (.warning, "Step \(completed + 1) was skipped: the helper changed or isn't eligible.")
        }
    }

    /// The model's own begin/finish, so availability, status and journal failure handling stay in one place.
    private func planRecorder() -> PlanRecorder {
        PlanRecorder(begin: { [weak self] record in
            guard let self else { throw ControlError.message("AI Switch is closing.") }
            try await self.begin(record)
        }, finish: { [weak self] record, state, detail in
            guard let self else { return false }
            return await self.finish(record, state: state, detail: detail)
        }, current: { [weak self] id in
            await self?.records.first { $0.id == id }
        }, canStart: { [weak self] in
            await self?.planCanStartStep == true
        })
    }

    /// `busy` is held by the plan itself, so a step may start while history is writable and AI Switch isn't quitting.
    private var planCanStartStep: Bool { canWrite && !availability.quitting }
}
