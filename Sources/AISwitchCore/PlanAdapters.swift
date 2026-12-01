import Darwin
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
            // The write may have changed the preference before its readback failed, so never report that nothing was written.
            let detail = "The Siri preference may have been written, but it couldn't be confirmed: \(error.localizedDescription) Review System Settings."
            await recorder.finish(.needsReview, detail: detail)
            return .uncertain(detail)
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

/// Administrator quit of one approved system-owned helper as a plan step, through `AdminReclaimer.quit` (both allowlists,
/// system account, fresh identity/name re-check, one fixed SIGTERM behind one password prompt). It can't be undone.
public struct AdminQuitStep: PlannableAction {
    public static let capability = "helpers.adminQuit"
    public static func stepID(_ target: ProcInfo) -> PlanStepID { PlanStepID("\(capability).\(target.pid)") }
    public let target: ProcInfo
    public let dependencies: [PlanStepID]
    private let allowlist: Set<String>
    private let currentUID: uid_t
    private let authorizer: any AdminAuthorizing
    private let lookup: ProcessLookup
    private let report: @Sendable (AdminQuitOutcome) async -> Void

    /// `report` receives the outcome just before the record is finished, so the app can show it on the helper row.
    public init(target: ProcInfo, dependencies: [PlanStepID], allowlist: Set<String>, currentUID: uid_t = getuid(),
                authorizer: any AdminAuthorizing, lookup: ProcessLookup = .live,
                report: @escaping @Sendable (AdminQuitOutcome) async -> Void = { _ in }) {
        self.target = target; self.dependencies = dependencies; self.allowlist = allowlist; self.currentUID = currentUID
        self.authorizer = authorizer; self.lookup = lookup; self.report = report
    }

    public var id: PlanStepID { Self.stepID(target) }
    /// Same title as the single action, so History reads the same either way.
    public var title: String { "Ask to quit \(target.name) (administrator)" }
    public var isRestorable: Bool { false }
    public var undoNote: String { "Can't be undone. macOS asks for the administrator password when this step runs, and may start the helper again." }

    private var fingerprint: String {
        "\(target.name):\(target.pid):" + (target.identity.map { "\($0.uid).\($0.startedSeconds).\($0.startedMicroseconds)" } ?? "?")
    }

    public func preflight() async -> PreflightResult {
        guard AdminReclaimer.isEligible(target, allowlist: allowlist, currentUID: currentUID) else {
            return .blocked("\(target.name) isn't approved for administrator quit.")
        }
        let lookup = self.lookup, pid = target.pid
        let (identity, name) = await Task.detached { (lookup.identity(pid), lookup.name(pid)) }.value
        guard identity == target.identity, name == target.name else {
            return .blocked("\(target.name) (PID \(pid)) is no longer the sampled process. Refresh and plan again.")
        }
        return .ready(PreflightReading(fingerprint: fingerprint,
                                       summary: "\(target.name) (PID \(pid)) runs under a system account; macOS will ask for the administrator password."))
    }

    public func perform(reviewed: PreflightReading, recorder: StepRecorder) async throws {
        guard reviewed.fingerprint == fingerprint else {
            throw ControlError.message("The helper changed since the check. Review the plan again.")
        }
        try await recorder.begin(OperationRecord(capability: Self.capability, title: title))
        let target = self.target, allowlist = self.allowlist, uid = currentUID, authorizer = self.authorizer, lookup = self.lookup
        let outcome = await Task.detached {
            AdminReclaimer.quit(target, allowlist: allowlist, currentUID: uid, authorizer: authorizer, lookup: lookup)
        }.value
        await report(outcome)
        if let ending = Self.ending(for: outcome) { await recorder.end(ending) }
        await recorder.finish(outcome.state, detail: "\(target.name): \(outcome.description)")
    }

    /// A cancelled prompt and a target that changed or isn't eligible end the plan without counting as failures (R9).
    public static func ending(for outcome: AdminQuitOutcome) -> StepEnding? {
        switch outcome {
        case .cancelled: .cancelledByPerson
        case .stale, .notEligible: .skipped
        case .requested, .gone, .replaced, .failed: nil
        }
    }
}

/// Routing control (R3) as a plan step: one catalogued user-scope base-URL key set to an observed local server,
/// through the same `RouteEditor` inspect/write and `RouteRestoration` decision as the single action. Restorable.
public struct RouteEditStep: PlannableAction {
    public static func stepID(harnessID: String, target: RouteTarget) -> PlanStepID {
        PlanStepID("\(RouteEditRecord.capability).\(harnessID).\(target.serverID).\(target.port)")
    }
    public let harnessID: String
    public let harnessLabel: String
    public let setting: RouteSetting
    public let target: RouteTarget
    public let dependencies: [PlanStepID]
    private let path: String
    private let servers: [LocalServerSpec]
    private let sockets: any SocketSource
    private let uid: uid_t
    private let blockedReason: @Sendable () async -> String?
    private let managedSetsEndpoint: @Sendable () -> Bool

    /// `path` is the setting's expanded path; `blockedReason` carries the app's own refusals (a pending change for this
    /// tool, a managed reading) and is asked again at every check. `managedSetsEndpoint` is asked once more right
    /// before the file is replaced, after the record is begun.
    public init(harnessID: String, harnessLabel: String, setting: RouteSetting, target: RouteTarget, dependencies: [PlanStepID] = [],
                path: String, servers: [LocalServerSpec], sockets: any SocketSource, uid: uid_t = getuid(),
                blockedReason: @escaping @Sendable () async -> String? = { nil },
                managedSetsEndpoint: @escaping @Sendable () -> Bool = { false }) {
        self.harnessID = harnessID; self.harnessLabel = harnessLabel; self.setting = setting; self.target = target
        self.dependencies = dependencies; self.path = path; self.servers = servers; self.sockets = sockets; self.uid = uid
        self.blockedReason = blockedReason; self.managedSetsEndpoint = managedSetsEndpoint
    }

    public var id: PlanStepID { Self.stepID(harnessID: harnessID, target: target) }
    public var title: String { "\(harnessLabel) endpoint: \(target.serverName)" }
    public var isRestorable: Bool { true }
    public var undoNote: String { "Can be restored: the original value is recorded first, and restored only while the setting still holds what AI Switch wrote." }

    private func inspect() async -> Result<RouteInspection, RouteEditError> {
        let target = self.target, servers = self.servers, sockets = self.sockets, path = self.path, key = setting.keyPath, uid = self.uid
        return await Task.detached { () -> Result<RouteInspection, RouteEditError> in
            guard target.stillListening(servers: servers, sockets: sockets) else { return .failure(.targetNotListening) }
            return RouteEditor.inspect(path: path, keyPath: key, uid: uid)
        }.value
    }

    private func fingerprint(_ inspection: RouteInspection) -> String {
        "route=\(inspection.current ?? "<absent>")|created=\(inspection.createdDepth.map(String.init) ?? "-")|target=\(target.url)"
    }

    public func preflight() async -> PreflightResult {
        if let reason = await blockedReason() { return .blocked(reason) }
        switch await inspect() {
        case .failure(let error): return .blocked("\(harnessLabel)'s endpoint can't be changed. \(error.message)")
        case .success(let inspection):
            guard inspection.current != target.url else { return .blocked("\(harnessLabel)'s endpoint already points at \(target.serverName).") }
            return .ready(PreflightReading(fingerprint: fingerprint(inspection),
                                           summary: "\(setting.keyPath) reads \(inspection.current ?? "not set") now; it will be set to \(target.url)."))
        }
    }

    public func perform(reviewed: PreflightReading, recorder: StepRecorder) async throws {
        let inspection: RouteInspection
        switch await inspect() {
        case .failure(let error): throw ControlError.message("\(harnessLabel)'s endpoint wasn't changed. \(error.message)")
        case .success(let value): inspection = value
        }
        guard fingerprint(inspection) == reviewed.fingerprint else {
            throw ControlError.message("\(harnessLabel)'s endpoint changed since the check. Review the plan again.")
        }
        var record = OperationRecord(capability: RouteEditRecord.capability, title: title)
        record.routeEdit = RouteEditRecord(harnessID: harnessID, file: setting.path, keyPath: setting.keyPath,
                                           original: inspection.current, applied: target.url, createdDepth: inspection.createdDepth)
        try await recorder.begin(record)
        let path = self.path, key = setting.keyPath, url = target.url, uid = self.uid
        let target = self.target, servers = self.servers, sockets = self.sockets, managed = managedSetsEndpoint
        let outcome = await Task.detached {
            RouteEditor.write(path: path, keyPath: key, expected: inspection.current, value: url,
                              expectedCreatedDepth: .some(inspection.createdDepth), uid: uid,
                              stillAllowed: { target.stillAllowed(servers: servers, sockets: sockets, managedSetsEndpoint: managed) })
        }.value
        switch outcome {
        case .written:
            await recorder.finish(.applied, detail: "\(harnessLabel)'s endpoint now reads \(url) (readback verified). Whether \(harnessLabel) works with \(target.serverName), and when running sessions pick this up, isn't verified. Restore Original is available in History.")
        case .refused(let error):
            await recorder.finish(.failed, detail: "No change was made. \(error.message)")
        case .uncertain(let error):
            await recorder.finish(.needsReview, detail: "The settings file was replaced, but the result isn't confirmed: \(error.message) Review \(setting.path).")
        }
    }

    public func restore(record: OperationRecord, recorder: StepRecorder) async -> RestoreOutcome {
        guard let edit = record.routeEdit, edit.harnessID == harnessID, edit.file == setting.path, edit.keyPath == setting.keyPath else {
            return .unavailable("The recorded change doesn't match this setting. Nothing was changed; review it in History.")
        }
        let path = self.path, uid = self.uid
        let (decision, outcome) = await Task.detached { () -> (RouteRestoration, RouteWriteOutcome?) in
            let decision = RouteRestoration.evaluate(original: edit.original, applied: edit.applied,
                                                     current: RouteEditor.readCurrent(path: path, keyPath: edit.keyPath, uid: uid))
            guard decision == .restore else { return (decision, nil) }
            return (decision, RouteEditor.write(path: path, keyPath: edit.keyPath, expected: edit.applied, value: edit.original,
                                                removeCreatedFrom: edit.createdDepth, uid: uid))
        }.value
        switch (decision, outcome) {
        case (.alreadyRestored, _):
            let detail = "The endpoint already reads its original value. Nothing was written."
            await recorder.finish(.restored, detail: detail)
            return .alreadyRestored(detail)
        case (.restore, .written?):
            let detail = "Original endpoint restored and read back."
            await recorder.finish(.restored, detail: detail)
            return .restored(detail)
        case (.restore, .uncertain(let error)?):
            let detail = "The settings file was replaced, but the result isn't confirmed: \(error.message) Review \(edit.file)."
            await recorder.finish(.needsReview, detail: detail)
            return .uncertain(detail)
        case (.restore, .refused(let error)?):
            let detail = "Cannot safely restore the endpoint. Nothing was changed. \(error.message)"
            await recorder.finish(.conflict, detail: detail)
            return .conflict(detail)
        case (.unavailable(let error), _):
            let detail = "Cannot read the endpoint to restore it. Nothing was changed. \(error.message) Review \(edit.file)."
            await recorder.finish(.conflict, detail: detail)
            return .unavailable(detail)
        default:
            let detail = "The endpoint no longer reads what AI Switch wrote. Nothing was changed. Review \(edit.file)."
            await recorder.finish(.conflict, detail: detail)
            return .conflict(detail)
        }
    }
}
