import Foundation

/// The Siri preference change as a plan step. Same read/write closures, guard, record shape, outcome and restore
/// decision as `AppModel.setSiri` / `restore`; it adds no write path of its own.
public struct SiriPreferenceStep: PlannableAction {
    public static let stepID: PlanStepID = "siri.preference"
    public let target: Bool
    private let read: @Sendable () -> Bool?
    private let write: @Sendable (Bool) throws -> Void
    private let hasUnresolvedChange: @Sendable () async -> Bool

    public init(target: Bool, read: @escaping @Sendable () -> Bool?, write: @escaping @Sendable (Bool) throws -> Void,
                hasUnresolvedChange: @escaping @Sendable () async -> Bool) {
        self.target = target; self.read = read; self.write = write; self.hasUnresolvedChange = hasUnresolvedChange
    }

    public var id: PlanStepID { Self.stepID }
    public var title: String { "Siri preference \(target ? "On" : "Off")" }
    public var dependencies: [PlanStepID] { [] }
    public var isRestorable: Bool { true }
    public var undoNote: String { "Can be restored: the original value is recorded first, and restored only while the preference still has the value AI Switch set." }

    public func preflight() async -> PreflightResult {
        if await hasUnresolvedChange() { return .blocked("Review the existing Siri change in History first.") }
        let read = self.read
        guard let current = await Task.detached(operation: { read() }).value else {
            return .blocked("Siri reads as Unknown, so no change can be prepared.")
        }
        guard current != target else { return .blocked("Siri is already \(target ? "On" : "Off"); nothing to change.") }
        return .ready(PreflightReading(fingerprint: "siri=\(current)",
                                       summary: "Siri is \(current ? "On" : "Off") now; it will be set \(target ? "On" : "Off")."))
    }

    public func perform(reviewed: PreflightReading, recorder: StepRecorder) async throws {
        let original = !target, value = target
        let read = self.read, write = self.write
        try await recorder.begin(OperationRecord(capability: "siri.preference", title: title, original: original, intended: value))
        try await Task.detached {
            guard read() == original else { throw ControlError.message("Siri changed since the preview. Refresh before trying again.") }
            try write(value)
        }.value
        await recorder.finish(.applied, detail: "Siri preference readback verified. Functional behavior is not independently verified. Restore is available in History.")
    }

    public func restore(record: OperationRecord, recorder: StepRecorder) async -> RestoreOutcome {
        let read = self.read, write = self.write
        do {
            let decision = try await Task.detached {
                let decision = RestorationDecision.evaluate(original: record.original, applied: record.intended, current: read())
                if case .restore(let value) = decision { try write(value) }
                return decision
            }.value
            switch decision {
            case .restore, .alreadyRestored:
                let detail = "Original Siri preference verified."
                await recorder.finish(.restored, detail: detail)
                return decision == .alreadyRestored ? .alreadyRestored(detail) : .restored(detail)
            case .conflict, .unavailable:
                let detail = "Cannot safely restore the current preference. Review System Settings; no write was made."
                await recorder.finish(.conflict, detail: detail)
                return decision == .conflict ? .conflict(detail) : .unavailable(detail)
            }
        } catch {
            await recorder.finish(.needsReview, detail: error.localizedDescription)
            return .failed(error.localizedDescription)
        }
    }
}

/// Same-user helper termination as a plan step, through `ProcessProbe.reclaim` (allowlist, same UID, SIGTERM,
/// fresh PID/name/start-time/UID checks). It can't be undone.
public struct HelperReclaimStep: PlannableAction {
    public static let stepID: PlanStepID = "helpers.reclaim"
    public let dependencies: [PlanStepID]
    private let sample: @Sendable () -> [ProcInfo]
    private let signal: @Sendable ([ProcInfo]) -> [ReclaimResult]

    /// `sample` reads the running catalogued processes; `signal` defaults to the one reclamation path.
    public init(dependencies: [PlanStepID], sample: @escaping @Sendable () -> [ProcInfo],
                signal: @escaping @Sendable ([ProcInfo]) -> [ReclaimResult] = { ProcessProbe.reclaim($0) }) {
        self.dependencies = dependencies; self.sample = sample; self.signal = signal
    }

    public var id: PlanStepID { Self.stepID }
    public var title: String { "Request helper termination" }
    public var isRestorable: Bool { false }
    public var undoNote: String { "Can't be undone: a helper's prior state can't be restored. Helpers may restart." }

    private static func targets(_ processes: [ProcInfo]) -> [ProcInfo] {
        processes.filter { Catalog.reclaimable.contains($0.name) }.sorted { ($0.name, $0.pid) < ($1.name, $1.pid) }
    }

    private static func fingerprint(_ targets: [ProcInfo]) -> String {
        targets.map { "\($0.name):\($0.pid):\($0.identity.map { "\($0.uid).\($0.startedSeconds).\($0.startedMicroseconds)" } ?? "?")" }
            .joined(separator: ",")
    }

    public func preflight() async -> PreflightResult {
        let sample = self.sample
        let targets = Self.targets(await Task.detached(operation: { sample() }).value)
        guard !targets.isEmpty else { return .blocked("No catalogued reclaimable helpers are running.") }
        let names = targets.map(\.name).joined(separator: ", ")
        return .ready(PreflightReading(fingerprint: Self.fingerprint(targets),
                                       summary: "\(targets.count) catalogued helper\(targets.count == 1 ? "" : "s"): \(names)"))
    }

    public func perform(reviewed: PreflightReading, recorder: StepRecorder) async throws {
        let sample = self.sample, signal = self.signal
        let targets = Self.targets(await Task.detached(operation: { sample() }).value)
        guard Self.fingerprint(targets) == reviewed.fingerprint else {
            throw ControlError.message("The running helpers changed since the check. Review the plan again.")
        }
        try await recorder.begin(OperationRecord(capability: "helpers.reclaim", title: title))
        let results = await Task.detached { signal(targets) }.value
        await recorder.finish(.completed, detail: results.map { "\($0.target.name): \($0.outcome.description)" }.joined(separator: "\n"))
    }
}
