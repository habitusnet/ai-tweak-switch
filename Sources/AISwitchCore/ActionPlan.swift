import Foundation

/// A step's stable name within one plan. Adapters use their operation capability ID.
public struct PlanStepID: Hashable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
    public let rawValue: String
    public init(_ rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public var description: String { rawValue }
}

/// What a fresh, read-only check found. The fingerprint is compared with the reviewed one before the step runs;
/// the summary is what the review sheet shows.
public struct PreflightReading: Equatable, Sendable {
    public let fingerprint: String
    public let summary: String
    public init(fingerprint: String, summary: String) { self.fingerprint = fingerprint; self.summary = summary }
}

public enum PreflightResult: Equatable, Sendable {
    case ready(PreflightReading)
    /// The step can't run now; the reason is shown as is.
    case blocked(String)
}

public enum RestoreOutcome: Equatable, Sendable {
    case restored(String), alreadyRestored(String), conflict(String), unavailable(String), failed(String), notRestorable
    /// The file was replaced but the readback didn't confirm it: a write may have happened (eng review R20).
    case uncertain(String)
    var succeeded: Bool {
        switch self { case .restored, .alreadyRestored: return true; default: return false }
    }
    var detail: String {
        switch self {
        case .restored(let text), .alreadyRestored(let text), .conflict(let text), .unavailable(let text), .failed(let text),
             .uncertain(let text): return text
        case .notRestorable: return "This step can't be undone."
        }
    }
}

/// One action a plan can run. A conformer must begin its own record through `recorder` before any write and finish it
/// with the outcome; if it throws after beginning, the runner leaves the record for review. Adapters wrap the existing
/// single-action paths rather than adding new write logic (see docs/superpowers/specs/2026-11-29-multi-action-plan.md).
public protocol PlannableAction: Sendable {
    var id: PlanStepID { get }
    var title: String { get }
    var dependencies: [PlanStepID] { get }
    var isRestorable: Bool { get }
    /// One sentence on what can and can't be undone, shown in review.
    var undoNote: String { get }
    func preflight() async -> PreflightResult
    func perform(reviewed: PreflightReading, recorder: StepRecorder) async throws
    /// Restores a completed step by updating its existing `record`; only called when `isRestorable`.
    func restore(record: OperationRecord, recorder: StepRecorder) async -> RestoreOutcome
}

public extension PlannableAction {
    func restore(record: OperationRecord, recorder: StepRecorder) async -> RestoreOutcome { .notRestorable }
}

public enum PlanError: Error, Equatable, LocalizedError {
    case empty
    case duplicateStep(PlanStepID)
    case unknownDependency(step: PlanStepID, dependency: PlanStepID)
    case cycle([PlanStepID])
    public var errorDescription: String? {
        switch self {
        case .empty: return "Choose at least one action."
        case .duplicateStep(let id): return "The plan lists \(id) twice."
        case .unknownDependency(let step, let dependency): return "\(step) waits for \(dependency), which isn't in the plan."
        case .cycle(let ids): return "These steps wait for each other, so no order is possible: \(ids.map(\.rawValue).joined(separator: ", "))."
        }
    }
}

/// A validated plan: its steps in run order. Ephemeral; never persisted.
public struct ActionPlan: Sendable {
    public let steps: [any PlannableAction]

    public init(_ actions: [any PlannableAction]) throws {
        guard !actions.isEmpty else { throw PlanError.empty }
        var seen = Set<PlanStepID>()
        for action in actions {
            guard seen.insert(action.id).inserted else { throw PlanError.duplicateStep(action.id) }
        }
        for action in actions {
            if let missing = action.dependencies.first(where: { !seen.contains($0) }) {
                throw PlanError.unknownDependency(step: action.id, dependency: missing)
            }
        }
        // Kahn's algorithm; among ready steps, the one offered first runs first.
        var remaining = actions
        var placed = Set<PlanStepID>()
        var ordered: [any PlannableAction] = []
        while let index = remaining.firstIndex(where: { $0.dependencies.allSatisfy(placed.contains) }) {
            let next = remaining.remove(at: index)
            placed.insert(next.id); ordered.append(next)
        }
        guard remaining.isEmpty else { throw PlanError.cycle(remaining.map(\.id).sorted { $0.rawValue < $1.rawValue }) }
        steps = ordered
    }

    public func step(_ id: PlanStepID) -> (any PlannableAction)? { steps.first { $0.id == id } }
    public func waitsFor(_ id: PlanStepID) -> [PlanStepID] { step(id)?.dependencies ?? [] }
}

/// The journal operations a plan needs. The app adapts its own begin/finish so availability and status stay in one place.
public struct PlanRecorder: Sendable {
    public var begin: @Sendable (OperationRecord) async throws -> Void
    /// Returns whether the outcome reached recovery history.
    public var finish: @Sendable (OperationRecord, OperationRecord.State, String) async -> Bool
    /// The journal's current copy of a record, so restore never acts on a stale one.
    public var current: @Sendable (UUID) async -> OperationRecord?
    /// Whether a new step may start (history writable, not quitting).
    public var canStart: @Sendable () async -> Bool

    public init(begin: @escaping @Sendable (OperationRecord) async throws -> Void,
                finish: @escaping @Sendable (OperationRecord, OperationRecord.State, String) async -> Bool,
                current: @escaping @Sendable (UUID) async -> OperationRecord?,
                canStart: @escaping @Sendable () async -> Bool) {
        self.begin = begin; self.finish = finish; self.current = current; self.canStart = canStart
    }

    /// Records straight into a journal service (Core tests and tools without an app model).
    public static func journal(_ service: JournalService) -> PlanRecorder {
        PlanRecorder(begin: { record in
            guard await service.snapshot().canWrite else { throw ControlError.message("Recovery history is not writable.") }
            _ = try await service.append(record)
        }, finish: { record, state, detail in
            do { _ = try await service.update(record.id, state: state, detail: detail); return true } catch { return false }
        }, current: { id in
            await service.snapshot().records.first { $0.id == id }
        }, canStart: { await service.snapshot().canWrite })
    }
}

/// The one record a step may create (or, when restoring, the existing record it updates).
/// How a step that didn't succeed ended, when that wasn't a failure.
public enum StepEnding: Equatable, Sendable {
    /// The person cancelled it (for example at the password prompt). Nothing ran.
    case cancelledByPerson
    /// Its fresh check found the target changed or no longer eligible. Nothing ran.
    case skipped
}

public actor StepRecorder {
    private let base: PlanRecorder
    private let prefix: String
    public private(set) var record: OperationRecord?
    public private(set) var finishedState: OperationRecord.State?
    public private(set) var finishRecorded = true

    init(base: PlanRecorder, prefix: String, existing: OperationRecord? = nil) {
        self.base = base; self.prefix = prefix; record = existing
    }

    public func begin(_ next: OperationRecord) async throws {
        guard record == nil else { throw ControlError.message("A plan step can create only one record.") }
        try await base.begin(next)
        record = next
    }

    public private(set) var ending: StepEnding?

    /// Set by a step that ends without succeeding but without failing, before it finishes its record.
    public func end(_ ending: StepEnding) { self.ending = ending }

    public func finish(_ state: OperationRecord.State, detail: String) async {
        guard let record, finishedState == nil else { return }
        finishedState = state
        finishRecorded = await base.finish(record, state, prefix + detail)
    }
}

public enum PlanStepState: Equatable, Sendable {
    case waiting, checking, running
    /// The step finished with its record in this state; the text is the recorded detail.
    case done(OperationRecord.State, String)
    /// The step ran nothing because its target changed or isn't eligible (R9). History records it as cancelled; the
    /// plan shows it as skipped, matching the plan's message.
    case skipped(String)
    case blocked(String)
    case failed(String)
    case notRun(String)
    case restoring
    case restored(String)
    case notRestorable(String)
    case alreadyResolved(String)
    case restoreStopped(String)
}

public enum PlanStopReason: Equatable, Sendable {
    case completed
    case failed(PlanStepID)
    case blocked(PlanStepID)
    case cancelled
    case recordingUnavailable
    /// The person cancelled this step; nothing after it ran.
    case cancelledByPerson(PlanStepID)
    /// This step's target changed or isn't eligible, so it was skipped; nothing after it ran.
    case skipped(PlanStepID)
}

public struct CompletedStep: Equatable, Sendable {
    public let id: PlanStepID
    public let recordID: UUID
}

public struct PlanRunResult: Equatable, Sendable {
    public let stop: PlanStopReason
    /// In run order.
    public let completed: [CompletedStep]
    public let states: [PlanStepID: PlanStepState]
    /// Restore only: the step that stopped may have written (its readback wasn't confirmed).
    public var stoppedMayHaveWritten = false

    public init(stop: PlanStopReason, completed: [CompletedStep], states: [PlanStepID: PlanStepState], stoppedMayHaveWritten: Bool = false) {
        self.stop = stop; self.completed = completed; self.states = states; self.stoppedMayHaveWritten = stoppedMayHaveWritten
    }
}

public enum PlanRunner {
    public typealias Update = @Sendable (PlanStepID, PlanStepState) async -> Void

    /// Runs steps one at a time in plan order. Each step's preflight runs again first and must match `reviewed`.
    /// Stops at the first block, failure, cancellation, or failed history write.
    public static func run(_ plan: ActionPlan, reviewed: [PlanStepID: PreflightReading], recorder: PlanRecorder,
                           update: Update = { _, _ in }) async -> PlanRunResult {
        var states: [PlanStepID: PlanStepState] = [:]
        var completed: [CompletedStep] = []
        func set(_ id: PlanStepID, _ state: PlanStepState) async { states[id] = state; await update(id, state) }
        func stop(_ reason: PlanStopReason, from index: Int, note: String) async -> PlanRunResult {
            for step in plan.steps[index...] where states[step.id] == nil || states[step.id] == .waiting {
                await set(step.id, .notRun(note))
            }
            return PlanRunResult(stop: reason, completed: completed, states: states)
        }
        let total = plan.steps.count
        for (index, step) in plan.steps.enumerated() {
            if Task.isCancelled { return await stop(.cancelled, from: index, note: "Not run: the plan was stopped.") }
            guard await recorder.canStart() else {
                return await stop(.recordingUnavailable, from: index, note: "Not run: recovery history can't record new changes.")
            }
            await set(step.id, .checking)
            switch await step.preflight() {
            case .blocked(let reason):
                await set(step.id, .blocked(reason))
                return await stop(.blocked(step.id), from: index + 1, note: "Not run: an earlier step couldn't run.")
            case .ready(let reading):
                guard let expected = reviewed[step.id], expected == reading else {
                    let reason = "Changed since review: \(reading.summary) Review the plan again."
                    await set(step.id, .blocked(reason))
                    return await stop(.blocked(step.id), from: index + 1, note: "Not run: an earlier step couldn't run.")
                }
                if Task.isCancelled { return await stop(.cancelled, from: index, note: "Not run: the plan was stopped.") }
                await set(step.id, .running)
                let stepRecorder = StepRecorder(base: recorder, prefix: "Plan step \(index + 1) of \(total). ")
                do {
                    try await step.perform(reviewed: reading, recorder: stepRecorder)
                } catch {
                    let detail = error.localizedDescription
                    if await stepRecorder.record != nil { await stepRecorder.finish(.needsReview, detail: detail) }
                    await set(step.id, .failed(detail))
                    return await stop(.failed(step.id), from: index + 1, note: "Not run: an earlier step failed.")
                }
                guard let record = await stepRecorder.record else {
                    await set(step.id, .failed("The step finished without recording its outcome."))
                    return await stop(.failed(step.id), from: index + 1, note: "Not run: an earlier step failed.")
                }
                if await stepRecorder.finishedState == nil {
                    await stepRecorder.finish(.needsReview, detail: "The step ended without recording its outcome.")
                }
                let state = await stepRecorder.finishedState ?? .needsReview
                let shown = await recorder.current(record.id)?.detail ?? "The outcome could not be read back from History."
                guard state == .applied || state == .completed else {
                    // An outcome History couldn't save stops the plan as a recording failure, whatever the ending.
                    guard await stepRecorder.finishRecorded else {
                        await set(step.id, .done(state, shown))
                        return await stop(.recordingUnavailable, from: index + 1, note: "Not run: recovery history can't record new changes.")
                    }
                    switch await stepRecorder.ending {
                    case .cancelledByPerson?:
                        await set(step.id, .done(state, shown))
                        return await stop(.cancelledByPerson(step.id), from: index + 1, note: "Not run: an earlier step was cancelled.")
                    case .skipped?:
                        await set(step.id, .skipped(shown))
                        return await stop(.skipped(step.id), from: index + 1, note: "Not run: an earlier step was skipped.")
                    case nil:
                        await set(step.id, .failed(shown))
                        return await stop(.failed(step.id), from: index + 1, note: "Not run: an earlier step failed.")
                    }
                }
                completed.append(CompletedStep(id: step.id, recordID: record.id))
                await set(step.id, .done(state, shown))
                guard await stepRecorder.finishRecorded else {
                    return await stop(.recordingUnavailable, from: index + 1, note: "Not run: recovery history can't record new changes.")
                }
            }
        }
        return PlanRunResult(stop: .completed, completed: completed, states: states)
    }

    public static func hasRestorable(_ plan: ActionPlan, _ completed: [CompletedStep]) -> Bool {
        completed.contains { plan.step($0.id)?.isRestorable == true }
    }

    /// Restores completed restorable steps in reverse run order. A record already resolved elsewhere is left alone;
    /// the first restore that doesn't end in the original value stops the rest.
    public static func restore(_ plan: ActionPlan, completed: [CompletedStep], recorder: PlanRecorder,
                               update: Update = { _, _ in }) async -> PlanRunResult {
        var states: [PlanStepID: PlanStepState] = [:]
        func set(_ id: PlanStepID, _ state: PlanStepState) async { states[id] = state; await update(id, state) }
        let reversed = Array(completed.reversed())
        func stop(_ reason: PlanStopReason, from index: Int, note: String) async -> PlanRunResult {
            for item in reversed[index...] where states[item.id] == nil {
                if plan.step(item.id)?.isRestorable == true { await set(item.id, .notRun(note)) }
            }
            return PlanRunResult(stop: reason, completed: completed, states: states)
        }
        for (index, item) in reversed.enumerated() {
            guard let step = plan.step(item.id) else { continue }
            guard step.isRestorable else { await set(item.id, .notRestorable(step.undoNote)); continue }
            if Task.isCancelled { return await stop(.cancelled, from: index, note: "Not restored: restoring was stopped.") }
            guard await recorder.canStart() else {
                return await stop(.recordingUnavailable, from: index, note: "Not restored: recovery history can't record changes.")
            }
            guard let record = await recorder.current(item.recordID), record.state.needsRecovery else {
                await set(item.id, .alreadyResolved("Already resolved in History; nothing was changed."))
                continue
            }
            await set(item.id, .restoring)
            let stepRecorder = StepRecorder(base: recorder, prefix: "", existing: record)
            let outcome = await step.restore(record: record, recorder: stepRecorder)
            guard outcome.succeeded else {
                await set(item.id, .restoreStopped(outcome.detail))
                var result = await stop(.failed(item.id), from: index + 1, note: "Not restored: a later step couldn't be restored.")
                if case .uncertain = outcome { result.stoppedMayHaveWritten = true }
                return result
            }
            await set(item.id, .restored(outcome.detail))
            guard await stepRecorder.finishRecorded else {
                return await stop(.recordingUnavailable, from: index + 1, note: "Not restored: recovery history can't record changes.")
            }
        }
        return PlanRunResult(stop: .completed, completed: completed, states: states)
    }
}
