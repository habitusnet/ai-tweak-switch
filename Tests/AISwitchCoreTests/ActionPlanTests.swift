@testable import AISwitchCore
import Foundation
import XCTest

/// A scripted step: records what happened in a shared log, never touches the system.
private final class StepLog: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [String] = []
    func add(_ entry: String) { lock.lock(); entries.append(entry); lock.unlock() }
    var all: [String] { lock.lock(); defer { lock.unlock() }; return entries }
}

private final class Box<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value
    init(_ value: Value) { stored = value }
    var value: Value {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); stored = newValue; lock.unlock() }
    }
}

private struct FakeStep: PlannableAction {
    enum Behavior: Sendable { case succeed, throwBeforeBegin, throwAfterBegin, finishFailed }
    enum RestoreBehavior: Sendable { case restore, conflict, uncertain }
    let id: PlanStepID
    var title: String { "Step \(id.rawValue)" }
    var dependencies: [PlanStepID] = []
    var isRestorable = true
    var undoNote: String { isRestorable ? "Can be restored." : "Can't be undone." }
    var behavior: Behavior = .succeed
    var restoreBehavior: RestoreBehavior = .restore
    var fingerprint: Box<String> = Box("ok")
    var blocked: Box<String?> = Box(nil)
    let log: StepLog

    func preflight() async -> PreflightResult {
        log.add("check \(id.rawValue)")
        if let reason = blocked.value { return .blocked(reason) }
        return .ready(PreflightReading(fingerprint: fingerprint.value, summary: "\(id.rawValue) ready"))
    }

    func perform(reviewed: PreflightReading, recorder: StepRecorder) async throws {
        if behavior == .throwBeforeBegin { throw ControlError.message("refused \(id.rawValue)") }
        try await recorder.begin(OperationRecord(capability: "test.\(id.rawValue)", title: title, original: false, intended: true))
        log.add("perform \(id.rawValue)")
        switch behavior {
        case .throwAfterBegin: throw ControlError.message("broke \(id.rawValue)")
        case .finishFailed: await recorder.finish(.failed, detail: "failed \(id.rawValue)")
        default: await recorder.finish(.applied, detail: "applied \(id.rawValue)")
        }
    }

    func restore(record: OperationRecord, recorder: StepRecorder) async -> RestoreOutcome {
        log.add("restore \(id.rawValue)")
        switch restoreBehavior {
        case .restore:
            await recorder.finish(.restored, detail: "restored \(id.rawValue)")
            return .restored("restored \(id.rawValue)")
        case .conflict:
            await recorder.finish(.conflict, detail: "conflict \(id.rawValue)")
            return .conflict("conflict \(id.rawValue)")
        case .uncertain:
            await recorder.finish(.needsReview, detail: "uncertain \(id.rawValue)")
            return .uncertain("uncertain \(id.rawValue)")
        }
    }
}

final class ActionPlanTests: XCTestCase {
    private var directory: URL!

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: directory) }

    private func journal() async throws -> (JournalService, PlanRecorder) {
        let service = JournalService(directory: directory)
        _ = try await service.open()
        return (service, PlanRecorder.journal(service))
    }

    private func review(_ plan: ActionPlan) async -> [PlanStepID: PreflightReading] {
        var readings: [PlanStepID: PreflightReading] = [:]
        for step in plan.steps { if case .ready(let reading) = await step.preflight() { readings[step.id] = reading } }
        return readings
    }

    private func run(_ plan: ActionPlan, recorder: PlanRecorder) async -> PlanRunResult {
        let reviewed = await review(plan)
        return await PlanRunner.run(plan, reviewed: reviewed, recorder: recorder)
    }

    // MARK: Ordering

    func testOrderFollowsDependenciesAndKeepsOfferedOrderForTies() throws {
        let log = StepLog()
        let plan = try ActionPlan([
            FakeStep(id: "c", dependencies: ["a"], log: log),
            FakeStep(id: "b", log: log),
            FakeStep(id: "a", log: log),
            FakeStep(id: "d", dependencies: ["c", "b"], log: log),
        ])
        XCTAssertEqual(plan.steps.map(\.id), ["b", "a", "c", "d"])
        XCTAssertEqual(plan.waitsFor("d"), ["c", "b"])
    }

    func testCycleIsRejectedNamingItsSteps() {
        let log = StepLog()
        XCTAssertThrowsError(try ActionPlan([
            FakeStep(id: "a", dependencies: ["c"], log: log),
            FakeStep(id: "b", log: log),
            FakeStep(id: "c", dependencies: ["a"], log: log),
        ])) { error in
            XCTAssertEqual(error as? PlanError, .cycle(["a", "c"]))
        }
        XCTAssertThrowsError(try ActionPlan([FakeStep(id: "a", dependencies: ["a"], log: log)])) {
            XCTAssertEqual($0 as? PlanError, .cycle(["a"]))
        }
    }

    func testDuplicateAndUnknownDependenciesAreRejected() {
        let log = StepLog()
        XCTAssertThrowsError(try ActionPlan([FakeStep(id: "a", log: log), FakeStep(id: "a", log: log)])) {
            XCTAssertEqual($0 as? PlanError, .duplicateStep("a"))
        }
        XCTAssertThrowsError(try ActionPlan([FakeStep(id: "a", dependencies: ["missing"], log: log)])) {
            XCTAssertEqual($0 as? PlanError, .unknownDependency(step: "a", dependency: "missing"))
        }
        XCTAssertThrowsError(try ActionPlan([])) { XCTAssertEqual($0 as? PlanError, .empty) }
    }

    // MARK: Running

    func testStepsRunInOrderEachWithItsOwnRecord() async throws {
        let (service, recorder) = try await journal()
        let log = StepLog()
        let plan = try ActionPlan([FakeStep(id: "b", dependencies: ["a"], log: log), FakeStep(id: "a", log: log)])
        let result = await run(plan, recorder: recorder)
        XCTAssertEqual(result.stop, .completed)
        XCTAssertEqual(result.completed.map(\.id), ["a", "b"])
        XCTAssertEqual(log.all.filter { $0.hasPrefix("perform") }, ["perform a", "perform b"])
        let records = await service.snapshot().records
        XCTAssertEqual(records.map(\.capability), ["test.a", "test.b"])
        XCTAssertEqual(records.map(\.state), [.applied, .applied])
        XCTAssertEqual(records.first?.detail, "Plan step 1 of 2. applied a")
        XCTAssertEqual(result.states["b"], .done(.applied, "Plan step 2 of 2. applied b"))
        // Each step's preflight ran again right before it.
        XCTAssertEqual(log.all, ["check a", "check b", "check a", "perform a", "check b", "perform b"])
    }

    func testStopsAtFirstFailureAndLeavesLaterStepsNotRun() async throws {
        let (service, recorder) = try await journal()
        let log = StepLog()
        let plan = try ActionPlan([
            FakeStep(id: "a", log: log),
            FakeStep(id: "b", behavior: .finishFailed, log: log),
            FakeStep(id: "c", log: log),
        ])
        let result = await run(plan, recorder: recorder)
        XCTAssertEqual(result.stop, .failed("b"))
        XCTAssertEqual(result.completed.map(\.id), ["a"])
        XCTAssertFalse(log.all.contains("perform c"))
        guard case .notRun = result.states["c"] else { return XCTFail("c should not run: \(String(describing: result.states["c"]))") }
        let records = await service.snapshot().records
        XCTAssertEqual(records.map(\.state), [.applied, .failed])
    }

    func testThrowAfterBeginLeavesRecordForReviewAndThrowBeforeBeginLeavesNone() async throws {
        let (service, recorder) = try await journal()
        let log = StepLog()
        let thrown = try ActionPlan([FakeStep(id: "a", behavior: .throwAfterBegin, log: log), FakeStep(id: "b", log: log)])
        let first = await run(thrown, recorder: recorder)
        XCTAssertEqual(first.stop, .failed("a"))
        var records = await service.snapshot().records
        XCTAssertEqual(records.map(\.state), [.needsReview])
        XCTAssertTrue(records[0].detail.contains("broke a"))

        let refused = try ActionPlan([FakeStep(id: "x", behavior: .throwBeforeBegin, log: log)])
        let second = await run(refused, recorder: recorder)
        XCTAssertEqual(second.stop, .failed("x"))
        records = await service.snapshot().records
        XCTAssertEqual(records.count, 1, "A step that fails before beginning leaves no record")
    }

    func testPreflightChangeSinceReviewAbortsBeforeAnyRecord() async throws {
        let (service, recorder) = try await journal()
        let log = StepLog()
        let fingerprint = Box("reviewed")
        let plan = try ActionPlan([FakeStep(id: "a", log: log), FakeStep(id: "b", dependencies: ["a"], fingerprint: fingerprint, log: log)])
        let reviewed = await review(plan)
        fingerprint.value = "changed"
        let result = await PlanRunner.run(plan, reviewed: reviewed, recorder: recorder)
        XCTAssertEqual(result.stop, .blocked("b"))
        XCTAssertEqual(result.completed.map(\.id), ["a"])
        XCTAssertFalse(log.all.contains("perform b"))
        guard case .blocked(let reason) = result.states["b"] else { return XCTFail() }
        XCTAssertTrue(reason.hasPrefix("Changed since review"))
        let records = await service.snapshot().records
        XCTAssertEqual(records.map(\.capability), ["test.a"])
    }

    func testBlockedPreflightAndMissingReviewStopThePlan() async throws {
        let (_, recorder) = try await journal()
        let log = StepLog()
        let blocked = Box<String?>(nil)
        let plan = try ActionPlan([FakeStep(id: "a", blocked: blocked, log: log)])
        let reviewed = await review(plan)
        blocked.value = "Nothing to change."
        let result = await PlanRunner.run(plan, reviewed: reviewed, recorder: recorder)
        XCTAssertEqual(result.stop, .blocked("a"))
        XCTAssertEqual(result.states["a"], .blocked("Nothing to change."))

        blocked.value = nil
        let unreviewed = await PlanRunner.run(plan, reviewed: [:], recorder: recorder)
        XCTAssertEqual(unreviewed.stop, .blocked("a"))
        XCTAssertFalse(log.all.contains("perform a"))
    }

    func testCancellationStopsBetweenSteps() async throws {
        let (service, recorder) = try await journal()
        let log = StepLog()
        let plan = try ActionPlan([FakeStep(id: "a", log: log), FakeStep(id: "b", log: log)])
        let reviewed = await review(plan)
        let task = Task { () -> PlanRunResult in
            await PlanRunner.run(plan, reviewed: reviewed, recorder: recorder) { id, state in
                if id == "a", case .done = state { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        let result = await task.value
        XCTAssertEqual(result.stop, .cancelled)
        XCTAssertEqual(result.completed.map(\.id), ["a"])
        XCTAssertFalse(log.all.contains("perform b"))
        let count = await service.snapshot().records.count
        XCTAssertEqual(count, 1)
    }

    func testUnwritableHistoryStopsBeforeTheNextStep() async throws {
        let (_, base) = try await journal()
        let log = StepLog()
        let writable = Box(true)
        let recorder = PlanRecorder(begin: base.begin, finish: { record, state, detail in
            _ = await base.finish(record, state, detail); writable.value = false; return false
        }, current: base.current, canStart: { writable.value })
        let plan = try ActionPlan([FakeStep(id: "a", log: log), FakeStep(id: "b", log: log)])
        let result = await run(plan, recorder: recorder)
        XCTAssertEqual(result.stop, .recordingUnavailable)
        XCTAssertEqual(result.completed.map(\.id), ["a"])
        XCTAssertFalse(log.all.contains("perform b"))
    }

    // MARK: Restoring

    func testRestoreRunsInReverseOrderAndSkipsStepsThatCantBeUndone() async throws {
        let (service, recorder) = try await journal()
        let log = StepLog()
        let plan = try ActionPlan([
            FakeStep(id: "a", log: log),
            FakeStep(id: "b", dependencies: ["a"], isRestorable: false, log: log),
            FakeStep(id: "c", dependencies: ["b"], log: log),
        ])
        let result = await run(plan, recorder: recorder)
        XCTAssertEqual(result.stop, .completed)
        XCTAssertTrue(PlanRunner.hasRestorable(plan, result.completed))
        let restored = await PlanRunner.restore(plan, completed: result.completed, recorder: recorder)
        XCTAssertEqual(log.all.filter { $0.hasPrefix("restore") }, ["restore c", "restore a"])
        XCTAssertEqual(restored.stop, .completed)
        XCTAssertEqual(restored.states["b"], .notRestorable("Can't be undone."))
        let records = await service.snapshot().records
        XCTAssertEqual(records.map(\.state), [.restored, .applied, .restored], "Restore updates each existing record")
        XCTAssertEqual(records.count, 3)
    }

    func testRestoreStopsAtAConflictAndLeavesEarlierStepsAlone() async throws {
        let (service, recorder) = try await journal()
        let log = StepLog()
        let plan = try ActionPlan([FakeStep(id: "a", log: log), FakeStep(id: "b", restoreBehavior: .conflict, log: log)])
        let result = await run(plan, recorder: recorder)
        let restored = await PlanRunner.restore(plan, completed: result.completed, recorder: recorder)
        XCTAssertEqual(restored.stop, .failed("b"))
        XCTAssertEqual(log.all.filter { $0.hasPrefix("restore") }, ["restore b"])
        guard case .notRun = restored.states["a"] else { return XCTFail() }
        let records = await service.snapshot().records
        XCTAssertEqual(records.map(\.state), [.applied, .conflict])
    }

    /// R20 (eng review 2026-11-29): a restore whose readback wasn't confirmed may have written, and the result says so.
    func testRestoreThatMayHaveWrittenIsMarked() async throws {
        let (_, recorder) = try await journal()
        let log = StepLog()
        let plan = try ActionPlan([FakeStep(id: "a", log: log), FakeStep(id: "b", restoreBehavior: .uncertain, log: log)])
        let result = await run(plan, recorder: recorder)
        let restored = await PlanRunner.restore(plan, completed: result.completed, recorder: recorder)
        XCTAssertEqual(restored.stop, .failed("b"))
        XCTAssertTrue(restored.stoppedMayHaveWritten)

        let (_, other) = try await journal()
        let conflict = try ActionPlan([FakeStep(id: "c", restoreBehavior: .conflict, log: log)])
        let conflictRun = await run(conflict, recorder: other)
        let conflictRestore = await PlanRunner.restore(conflict, completed: conflictRun.completed, recorder: other)
        XCTAssertFalse(conflictRestore.stoppedMayHaveWritten, "a conflict writes nothing")
    }

    func testRestoreLeavesARecordResolvedElsewhereAlone() async throws {
        let (service, recorder) = try await journal()
        let log = StepLog()
        let plan = try ActionPlan([FakeStep(id: "a", log: log)])
        let result = await run(plan, recorder: recorder)
        let id = try XCTUnwrap(result.completed.first?.recordID)
        _ = try await service.update(id, state: .completed, detail: "Kept in History")
        let restored = await PlanRunner.restore(plan, completed: result.completed, recorder: recorder)
        XCTAssertEqual(restored.stop, .completed)
        XCTAssertFalse(log.all.contains("restore a"))
        guard case .alreadyResolved = restored.states["a"] else { return XCTFail() }
        let state = await service.snapshot().records.first?.state
        XCTAssertEqual(state, .completed)
    }

    // MARK: Adapters (spies only; never a real preference or signal)

    func testSiriStepMatchesTheSingleChangeAndRestoresWithRestorationDecision() async throws {
        let (service, recorder) = try await journal()
        let value = Box<Bool?>(true)
        let writes = Box(0)
        let step = SiriPreferenceStep(target: false, read: { value.value }, write: { writes.value += 1; value.value = $0 },
                                      hasUnresolvedChange: { false })
        guard case .ready(let reading) = await step.preflight() else { return XCTFail() }
        XCTAssertEqual(reading.summary, "Siri is On now; it will be set Off.")
        let plan = try ActionPlan([step])
        let result = await PlanRunner.run(plan, reviewed: [step.id: reading], recorder: recorder)
        XCTAssertEqual(result.stop, .completed)
        XCTAssertEqual(value.value, false)
        var records = await service.snapshot().records
        var record = try XCTUnwrap(records.first)
        XCTAssertEqual(record.capability, "siri.preference")
        XCTAssertEqual(record.title, "Siri preference Off")
        XCTAssertEqual(record.original, true); XCTAssertEqual(record.intended, false)
        XCTAssertEqual(record.state, .applied)

        _ = await PlanRunner.restore(plan, completed: result.completed, recorder: recorder)
        XCTAssertEqual(value.value, true)
        XCTAssertEqual(writes.value, 2)
        records = await service.snapshot().records
        record = try XCTUnwrap(records.first)
        XCTAssertEqual(record.state, .restored)
    }

    func testSiriStepRefusesUnknownMatchingOrUnresolvedAndConflictsWithoutWriting() async throws {
        let value = Box<Bool?>(nil)
        let unresolved = Box(false)
        let writes = Box(0)
        let step = SiriPreferenceStep(target: false, read: { value.value }, write: { writes.value += 1; value.value = $0 },
                                      hasUnresolvedChange: { unresolved.value })
        guard case .blocked = await step.preflight() else { return XCTFail("Unknown must block") }
        value.value = false
        guard case .blocked = await step.preflight() else { return XCTFail("Already matching must block") }
        value.value = true; unresolved.value = true
        guard case .blocked = await step.preflight() else { return XCTFail("An unresolved Siri change must block") }

        unresolved.value = false
        let (service, recorder) = try await journal()
        let plan = try ActionPlan([step])
        let result = await run(plan, recorder: recorder)
        XCTAssertEqual(result.stop, .completed)
        value.value = nil  // Changed elsewhere to something AI Switch can't read.
        let restored = await PlanRunner.restore(plan, completed: result.completed, recorder: recorder)
        XCTAssertEqual(restored.stop, .failed(step.id))
        XCTAssertEqual(writes.value, 1, "No write when restoration can't be decided")
        let state = await service.snapshot().records.first?.state
        XCTAssertEqual(state, .conflict)
    }

    /// Codex review of 0.8.1: a restore whose write changed the preference and then failed its readback is uncertain,
    /// so the plan never reports that no write was made.
    func testSiriRestoreThatFailsAfterWritingIsUncertain() async throws {
        let (service, recorder) = try await journal()
        let value = Box<Bool?>(true)
        let failNext = Box(false)
        struct ReadbackFailed: LocalizedError { var errorDescription: String? { "Readback didn't match." } }
        let step = SiriPreferenceStep(target: false, read: { value.value }, write: {
            value.value = $0
            if failNext.value { throw ReadbackFailed() }
        }, hasUnresolvedChange: { false })
        let plan = try ActionPlan([step])
        let result = await run(plan, recorder: recorder)
        XCTAssertEqual(result.stop, .completed)

        failNext.value = true
        let restored = await PlanRunner.restore(plan, completed: result.completed, recorder: recorder)
        XCTAssertEqual(restored.stop, .failed(step.id))
        XCTAssertTrue(restored.stoppedMayHaveWritten, "the write happened before it failed")
        XCTAssertEqual(value.value, true)
        let record = await service.snapshot().records.first
        XCTAssertEqual(record?.state, .needsReview)
        XCTAssertTrue(record?.detail.contains("may have been written") == true, record?.detail ?? "")
    }

    func testSiriStepChangedBetweenCheckAndWriteLeavesRecordForReview() async throws {
        let (service, recorder) = try await journal()
        let value = Box<Bool?>(true)
        let reads = Box(0)
        let step = SiriPreferenceStep(target: false, read: {
            reads.value += 1
            return reads.value >= 3 ? false : value.value  // The third read (inside the write guard) sees a change.
        }, write: { _ in XCTFail("No write after a change") }, hasUnresolvedChange: { false })
        let plan = try ActionPlan([step])
        let result = await run(plan, recorder: recorder)
        XCTAssertEqual(result.stop, .failed(step.id))
        let state = await service.snapshot().records.first?.state
        XCTAssertEqual(state, .needsReview)
    }

    func testReclaimStepSignalsOnlyThroughTheInjectedPathAndCantBeUndone() async throws {
        let (service, recorder) = try await journal()
        let identity = ProcessIdentity(uid: getuid(), startedSeconds: 1, startedMicroseconds: 2)
        let helper = ProcInfo(pid: 999_999, name: try XCTUnwrap(Catalog.reclaimable.sorted().first), feature: .siri,
                              footprint: nil, identity: identity)
        let other = ProcInfo(pid: 999_998, name: "not-catalogued", feature: .siri, footprint: nil, identity: identity)
        let signalled = Box<[pid_t]>([])
        let step = HelperReclaimStep(dependencies: [], sample: { [helper, other] }, signal: { targets in
            signalled.value = targets.map(\.pid)
            return targets.map { ReclaimResult(target: $0, outcome: .requested) }
        })
        XCTAssertFalse(step.isRestorable)
        guard case .ready(let reading) = await step.preflight() else { return XCTFail() }
        XCTAssertEqual(reading.summary, "1 catalogued helper: \(helper.name)")
        let result = await PlanRunner.run(try ActionPlan([step]), reviewed: [step.id: reading], recorder: recorder)
        XCTAssertEqual(result.stop, .completed)
        XCTAssertEqual(signalled.value, [999_999])
        let records = await service.snapshot().records
        let record = try XCTUnwrap(records.first)
        XCTAssertEqual(record.capability, "helpers.reclaim")
        XCTAssertEqual(record.state, .completed)

        let none = HelperReclaimStep(dependencies: [], sample: { [other] }, signal: { _ in XCTFail(); return [] })
        guard case .blocked = await none.preflight() else { return XCTFail() }
    }
}
