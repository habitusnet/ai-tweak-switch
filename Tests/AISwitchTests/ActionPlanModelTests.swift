@testable import AISwitch
@testable import AISwitchCore
import Foundation
import XCTest

/// A Siri preference and a signal recorder in memory; no real preference or process is touched.
private final class PlanSpy: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Bool?
    private var writeCount = 0
    private var signalledPIDs: [pid_t] = []
    init(_ value: Bool?) { stored = value }
    var value: Bool? {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); stored = newValue; lock.unlock() }
    }
    var writes: Int { lock.lock(); defer { lock.unlock() }; return writeCount }
    var signalled: [pid_t] { lock.lock(); defer { lock.unlock() }; return signalledPIDs }
    private var holding = false
    var hold: Bool {
        get { lock.lock(); defer { lock.unlock() }; return holding }
        set { lock.lock(); holding = newValue; lock.unlock() }
    }
    private var inWrite = false
    var writing: Bool { lock.lock(); defer { lock.unlock() }; return inWrite }
    /// Runs off the main actor (inside the step's detached write); waits while `hold` is set.
    func write(_ value: Bool) {
        lock.lock(); inWrite = true; lock.unlock()
        while hold { usleep(1_000) }
        lock.lock(); stored = value; writeCount += 1; inWrite = false; lock.unlock()
    }
    func signal(_ targets: [ProcInfo]) -> [ReclaimResult] {
        lock.lock(); signalledPIDs += targets.map(\.pid); lock.unlock()
        return targets.map { ReclaimResult(target: $0, outcome: .requested) }
    }
}

@MainActor
final class ActionPlanModelTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: directory) }

    private func makeModel(_ spy: PlanSpy, helpers: Bool = true, in folder: URL? = nil) -> AppModel {
        let helper = ProcInfo(pid: 999_999, name: Catalog.reclaimable.sorted().first!, feature: .siri, footprint: nil,
                              identity: ProcessIdentity(uid: getuid(), startedSeconds: 1, startedMicroseconds: 2))
        let model = AppModel(journalDirectory: folder ?? directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureSnapshot: { _ in
                                 SystemSnapshot(date: Date(), processes: helpers ? [helper] : [], siri: spy.value, intelligence: false,
                                                pressure: .normal, physicalMemory: 0, appFootprint: nil)
                             },
                             captureExposure: { _ in
                                 ExposureState(appleIntelligence: false, siri: spy.value, siriAIBeta: nil, siriAIAppInstalled: false,
                                               providers: [], siriDataReach: [], hiddenFromSiriSuggestions: [])
                             },
                             readSiriPreference: { spy.value },
                             writeSiriPreference: { spy.write($0) })
        model.planReclaimSignal = { spy.signal($0) }
        return model
    }

    private func wait(_ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(3)
        while !condition(), Date() < deadline { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(condition(), "Async operation did not settle")
    }

    private func ready(_ model: AppModel) async throws {
        try await wait { model.canWrite }
        model.refresh()
        try await wait { model.snapshot != nil && !model.refreshing }
    }

    func testNoPlanOpensWhileHistoryIsUnwritableOrWorkIsActive() async throws {
        let spy = PlanSpy(true)
        let model = makeModel(spy)
        XCTAssertFalse(model.canWrite)
        model.openActionPlan()
        XCTAssertNil(model.actionPlan, "No plan before recovery history is writable")

        try await ready(model)
        model.setSiri(false)  // Holds busy while it records and writes.
        model.openActionPlan()
        XCTAssertNil(model.actionPlan, "No plan while other work is active")
        try await wait { !model.busy && !model.refreshing }
    }

    func testSiriAndReclaimRunInOrderAndRestoreUndoesOnlySiri() async throws {
        let spy = PlanSpy(true)
        let model = makeModel(spy)
        try await ready(model)
        model.openActionPlan()
        XCTAssertEqual(model.actionPlan?.options.map(\.unavailableReason), [nil, nil])
        model.togglePlanStep(HelperReclaimStep.stepID)
        model.togglePlanStep(SiriPreferenceStep.stepID)
        model.reviewActionPlan()
        try await wait { model.actionPlan?.phase == .reviewed }
        XCTAssertEqual(model.actionPlan?.plan?.steps.map(\.id), [SiriPreferenceStep.stepID, HelperReclaimStep.stepID])
        XCTAssertEqual(model.actionPlan?.readyToRun, true)
        XCTAssertEqual(spy.writes, 0, "Review writes nothing")

        model.runActionPlan()
        XCTAssertTrue(model.busy)
        model.openActionPlan(); model.closeActionPlan()
        XCTAssertNotNil(model.actionPlan, "A running plan can't be closed")
        try await wait { !model.busy && !model.refreshing }
        XCTAssertEqual(model.actionPlan?.phase, .finished(.completed))
        XCTAssertEqual(spy.value, false)
        XCTAssertEqual(spy.signalled, [999_999])
        XCTAssertEqual(model.records.map(\.capability), ["siri.preference", "helpers.reclaim"])
        XCTAssertEqual(model.records.map(\.state), [.applied, .completed])
        XCTAssertTrue(model.records[0].detail.hasPrefix("Plan step 1 of 2."))
        XCTAssertEqual(model.actionPlan?.canRestore, true)

        model.restoreActionPlan()
        try await wait { !model.busy && !model.refreshing }
        XCTAssertEqual(model.actionPlan?.phase, .restoreFinished(.completed))
        XCTAssertEqual(spy.value, true)
        XCTAssertEqual(spy.signalled, [999_999], "Termination is never repeated or undone")
        XCTAssertEqual(model.records.map(\.state), [.restored, .completed])
        XCTAssertEqual(model.records.count, 2, "Restore updates the existing record")
        model.closeActionPlan()
        XCTAssertNil(model.actionPlan)
    }

    /// Replaces the history file for real, then reports a failed folder flush on chosen writes: the file and the
    /// in-memory records hold the new state, but the write is not durable (OperationJournal.persist).
    private final class FlakyFolderFlush: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        private let failing: Set<Int>
        init(failing: Set<Int>) { self.failing = failing }
        var writes: Int { lock.lock(); defer { lock.unlock() }; return count }
        func replace(_ url: URL, _ data: Data) throws {
            try DurableFile.replace(url, with: data)
            lock.lock(); count += 1; let fail = failing.contains(count); lock.unlock()
            if fail { throw DurableFile.Failure.directorySync(EIO) }
        }
    }

    private func makeInjectedModel(_ spy: PlanSpy, flaky: FlakyFolderFlush? = nil, admin: AdminActions? = nil) -> AppModel {
        let helper = ProcInfo(pid: 999_999, name: Catalog.reclaimable.sorted().first!, feature: .siri, footprint: nil,
                              identity: ProcessIdentity(uid: getuid(), startedSeconds: 1, startedMicroseconds: 2))
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureSnapshot: { _ in
                                 SystemSnapshot(date: Date(), processes: [helper], siri: spy.value, intelligence: false,
                                                pressure: .normal, physicalMemory: 0, appFootprint: nil)
                             },
                             captureExposure: { _ in
                                 ExposureState(appleIntelligence: false, siri: spy.value, siriAIBeta: nil, siriAIAppInstalled: false,
                                               providers: [], siriDataReach: [], hiddenFromSiriSuggestions: [])
                             },
                             readSiriPreference: { spy.value },
                             writeSiriPreference: { spy.write($0) },
                             adminActions: admin,
                             journal: flaky.map { flaky in JournalService(directory: directory, replaceFile: { try flaky.replace($0, $1) }) })
        model.planReclaimSignal = { spy.signal($0) }
        return model
    }

    /// R18: write 1 begins the Siri step's record, write 2 finishes it.
    func testFailedHistoryWriteAfterAMiddleStepStopsThePlan() async throws {
        let spy = PlanSpy(true)
        let flaky = FlakyFolderFlush(failing: [2])
        let model = makeInjectedModel(spy, flaky: flaky)
        try await ready(model)
        model.openActionPlan()
        model.togglePlanStep(SiriPreferenceStep.stepID)
        model.togglePlanStep(HelperReclaimStep.stepID)
        model.reviewActionPlan()
        try await wait { model.actionPlan?.phase == .reviewed }
        model.runActionPlan()
        try await wait { !model.busy && !model.refreshing }

        XCTAssertEqual(spy.value, false, "the Siri step itself ran")
        XCTAssertEqual(model.records.first?.state, .applied, "memory already holds the new state")
        XCTAssertEqual(model.actionPlan?.phase, .finished(.recordingUnavailable), "but the write wasn't durable, so the plan stops")
        XCTAssertEqual(spy.signalled, [], "the next step never ran")
        XCTAssertEqual(model.records.map(\.capability), ["siri.preference"])
        XCTAssertFalse(model.canWrite)
        XCTAssertEqual(flaky.writes, 2)
    }

    func testFailedHistoryWriteAfterTheFinalStepIsNotReportedAsSuccess() async throws {
        let spy = PlanSpy(true)
        let model = makeInjectedModel(spy, flaky: FlakyFolderFlush(failing: [2]))
        try await ready(model)
        model.openActionPlan()
        model.togglePlanStep(SiriPreferenceStep.stepID)
        model.reviewActionPlan()
        try await wait { model.actionPlan?.phase == .reviewed }
        model.runActionPlan()
        try await wait { !model.busy && !model.refreshing }

        XCTAssertEqual(model.actionPlan?.phase, .finished(.recordingUnavailable))
        XCTAssertNotEqual(model.pendingSeverity, .success)
        XCTAssertFalse(model.message.hasPrefix("All "), "no success line: \(model.message)")
        XCTAssertFalse(model.recoveryStatus.isEmpty, "the storage warning stays")
        XCTAssertFalse(model.canWrite)
    }

    /// R6 (eng review 2026-11-29): while the profile names are being read (a password prompt is open), a plan
    /// doesn't run and an update doesn't install.
    func testAProfileReadHoldsPlansAndUpdateInstall() async throws {
        let spy = PlanSpy(true)
        let prompt = HeldPrompt()
        let model = makeInjectedModel(spy, admin: AdminActions(authorizer: prompt))
        try await ready(model)
        model.openActionPlan()
        model.togglePlanStep(SiriPreferenceStep.stepID)
        model.reviewActionPlan()
        try await wait { model.actionPlan?.phase == .reviewed }
        XCTAssertNil(model.updateInstallBlocker)

        model.readProfileNames()
        try await wait { model.admin.readingProfiles }
        model.runActionPlan()
        XCTAssertEqual(model.actionPlan?.phase, .reviewed, "the plan waits for the profile read")
        XCTAssertEqual(spy.writes, 0)
        XCTAssertEqual(model.updateInstallBlocker, "The update waits until the profile read finishes. AI Switch doesn't quit for an update while a change, download or generation is in progress.")

        prompt.release()
        try await wait { !model.admin.readingProfiles && model.profileReadTask == nil }
        XCTAssertNil(model.updateInstallBlocker)
        model.runActionPlan()
        try await wait { !model.busy && !model.refreshing }
        XCTAssertEqual(model.actionPlan?.phase, .finished(.completed))
    }

    /// R9: a cancelled prompt and a skipped step are warnings with their own words, never failures.
    func testCancelledAndSkippedStepMessages() {
        let id = SiriPreferenceStep.stepID
        XCTAssertEqual(AppModel.planMessage(.cancelledByPerson(id), completed: 1, total: 3).0, .warning)
        XCTAssertEqual(AppModel.planMessage(.cancelledByPerson(id), completed: 1, total: 3).1, "You cancelled step 2. Nothing after it ran.")
        XCTAssertEqual(AppModel.planMessage(.skipped(id), completed: 0, total: 2).0, .warning)
        XCTAssertEqual(AppModel.planMessage(.skipped(id), completed: 0, total: 2).1, "Step 1 was skipped: the helper changed or isn't eligible.")
    }

    /// A skipped step's row reads Skipped, matching the plan's message, though History records it as cancelled.
    func testSkippedStepRowReadsSkipped() {
        XCTAssertEqual(ActionPlanSheet.label(.skipped("Helper: Skipped: identity changed or unavailable. Nothing was run.")), "Skipped")
        XCTAssertEqual(ActionPlanSheet.detail(.skipped("d")), "d")
    }

    /// R20: after an uncertain restore the sheet doesn't claim nothing was written.
    func testRestoreMessageAfterAWriteThatMayHaveHappened() {
        let id = SiriPreferenceStep.stepID
        let uncertain = PlanRunResult(stop: .failed(id), completed: [], states: [:], stoppedMayHaveWritten: true)
        let (severity, text) = AppModel.restoreMessage(uncertain, title: { $0 == id ? "Siri preference Off" : nil })
        XCTAssertEqual(severity, .failure)
        XCTAssertEqual(text, "Restoring stopped at “Siri preference Off”, which may have changed its setting; the result isn't confirmed. Review that step in History.")
        XCTAssertEqual(AppModel.restoreMessage(uncertain).1,
                       "Restoring stopped at a step, which may have changed its setting; the result isn't confirmed. Review that step in History.")
        XCTAssertEqual(AppModel.restoreMessage(PlanRunResult(stop: .failed(id), completed: [], states: [:])).1,
                       "Restoring stopped at a step. Review History; no write was made for that step.")
        XCTAssertEqual(AppModel.restoreMessage(PlanRunResult(stop: .completed, completed: [], states: [:])).0, .success)
        // A restore that was applied but couldn't be recorded doesn't claim that nothing was written.
        let unrecorded = AppModel.restoreMessage(PlanRunResult(stop: .recordingUnavailable, completed: [], states: [:]))
        XCTAssertEqual(unrecorded.0, .failure)
        XCTAssertEqual(unrecorded.1, "Recovery history can't record changes, so restoring stopped. Steps marked Restored were changed; the last one may not be recorded in History.")
    }

    func testValueChangedAfterReviewStopsThePlanWithoutWriting() async throws {
        let spy = PlanSpy(true)
        let model = makeModel(spy)
        try await ready(model)
        model.openActionPlan()
        model.togglePlanStep(SiriPreferenceStep.stepID)
        model.togglePlanStep(HelperReclaimStep.stepID)
        model.reviewActionPlan()
        try await wait { model.actionPlan?.phase == .reviewed }
        spy.value = false  // Changed in System Settings after the review.
        model.runActionPlan()
        try await wait { !model.busy && !model.refreshing }
        XCTAssertEqual(model.actionPlan?.phase, .finished(.blocked(SiriPreferenceStep.stepID)))
        XCTAssertEqual(spy.writes, 0)
        XCTAssertEqual(spy.signalled, [], "A later step never runs after a stop")
        XCTAssertTrue(model.records.isEmpty)
        XCTAssertEqual(model.actionPlan?.canRestore, false)
    }

    func testStopDuringAStepFinishesItThenRunsNoMore() async throws {
        let spy = PlanSpy(true)
        let model = makeModel(spy)
        try await ready(model)
        model.openActionPlan()
        model.togglePlanStep(SiriPreferenceStep.stepID)
        model.togglePlanStep(HelperReclaimStep.stepID)
        model.reviewActionPlan()
        try await wait { model.actionPlan?.phase == .reviewed }
        spy.hold = true
        model.runActionPlan()
        try await wait { spy.writing }
        model.stopActionPlan()
        spy.hold = false
        try await wait { !model.busy && !model.refreshing }
        XCTAssertEqual(model.actionPlan?.phase, .finished(.cancelled))
        XCTAssertEqual(model.records.map(\.state), [.applied], "The step in progress records its outcome")
        XCTAssertEqual(spy.signalled, [])
        XCTAssertEqual(model.actionPlan?.canRestore, true)
    }

    func testSiriTargetStaysWhatTheSheetOfferedAfterALaterReading() async throws {
        let spy = PlanSpy(true)
        let model = makeModel(spy)
        try await ready(model)
        model.openActionPlan()
        XCTAssertEqual(model.actionPlan?.siriTarget, false, "The sheet offers Off while Siri reads On")
        model.togglePlanStep(SiriPreferenceStep.stepID)

        spy.value = false  // Changed in System Settings while the sheet is open.
        model.refresh()
        try await wait { model.snapshot?.siri == false && !model.refreshing }
        model.reviewActionPlan()
        try await wait { model.actionPlan?.phase == .reviewed }
        let step = try XCTUnwrap(model.actionPlan?.plan?.steps.first as? SiriPreferenceStep)
        XCTAssertEqual(step.target, false, "A later reading never flips the step the person chose")
        XCTAssertEqual(spy.writes, 0)
    }

    func testNothingIsRecordedOrWrittenAfterQuitStarts() async throws {
        let spy = PlanSpy(true)
        let model = makeModel(spy)
        try await ready(model)
        model.quitting = true  // What Stop Work and Quit sets before it waits for active work.
        let record = OperationRecord(capability: "siri.preference", title: "Siri preference Off", original: true, intended: false)
        do {
            try await model.begin(record)
            XCTFail("begin must refuse while quitting")
        } catch {
            XCTAssertEqual(error.localizedDescription, "AI Switch is quitting, so nothing was changed.")
        }
        XCTAssertTrue(model.records.isEmpty, "No record is begun after quitting starts")
        XCTAssertEqual(spy.writes, 0)
    }

    func testUnavailableOptionsCantBeChosenAndBlockedChecksKeepRunDisabled() async throws {
        let spy = PlanSpy(nil)
        let model = makeModel(spy, helpers: false)
        try await ready(model)
        model.openActionPlan()
        XCTAssertNotNil(model.actionPlan?.options.first?.unavailableReason)
        model.togglePlanStep(SiriPreferenceStep.stepID)
        model.togglePlanStep(HelperReclaimStep.stepID)
        XCTAssertEqual(model.actionPlan?.selected, [])

        // An option chosen while available whose check then fails keeps Run disabled.
        // A second journal directory: the first model holds this one's writer lock.
        let otherDirectory = directory.appendingPathComponent("other", isDirectory: true)
        let other = makeModel(PlanSpy(true), helpers: true, in: otherDirectory)
        try await ready(other)
        other.openActionPlan()
        other.togglePlanStep(HelperReclaimStep.stepID)
        other.actionPlan?.plan = nil
        let blocked = HelperReclaimStep(dependencies: [], sample: { [] }, signal: { _ in XCTFail(); return [] })
        other.actionPlan?.plan = try ActionPlan([blocked])
        other.actionPlan?.reviewed = [blocked.id: await blocked.preflight()]
        other.actionPlan?.phase = .reviewed
        XCTAssertEqual(other.actionPlan?.readyToRun, false)
        other.runActionPlan()
        XCTAssertFalse(other.busy)
    }
}

/// A password prompt that stays open until the test releases it.
private final class HeldPrompt: AdminAuthorizing, @unchecked Sendable {
    private let gate = DispatchSemaphore(value: 0)
    func release() { gate.signal() }
    func run(_ command: AdminCommand) -> AdminRunResult {
        gate.wait()
        return .cancelled
    }
}
