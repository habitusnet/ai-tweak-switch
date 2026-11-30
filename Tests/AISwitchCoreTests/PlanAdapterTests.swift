@testable import AISwitchCore
import Darwin
import Foundation
import XCTest

private struct FixedSockets: SocketSource {
    var sockets: [ListeningSocket] = []
    func listeners(processNames: Set<String>) -> SocketListing {
        SocketListing(sockets: sockets.filter { processNames.contains($0.processName) }, someUnreadable: false)
    }
}

private final class EventLog: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [String] = []
    func add(_ entry: String) { lock.withLock { entries.append(entry) } }
    var all: [String] { lock.withLock { entries } }
}

/// The administrator-quit and routing-control plan adapters, against scripted authorizers, fake sockets and
/// temporary files only. Nothing prompts, signals, or touches the home folder.
final class PlanAdapterTests: XCTestCase {
    private var directory: URL!
    private var folder: URL!
    private var path: String { folder.appendingPathComponent("settings.json").path }

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("plan-route-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.removeItem(at: folder)
    }

    private func journal(log: EventLog? = nil) async throws -> (JournalService, PlanRecorder) {
        let service = JournalService(directory: directory)
        _ = try await service.open()
        var recorder = PlanRecorder.journal(service)
        if let log {
            let begin = recorder.begin
            recorder.begin = { record in log.add("begin \(record.capability)"); try await begin(record) }
        }
        return (service, recorder)
    }

    private func reviewed(_ plan: ActionPlan) async -> [PlanStepID: PreflightReading] {
        var result: [PlanStepID: PreflightReading] = [:]
        for step in plan.steps { if case .ready(let reading) = await step.preflight() { result[step.id] = reading } }
        return result
    }

    // MARK: Administrator quit

    private let system = ProcessIdentity(uid: 262, startedSeconds: 100, startedMicroseconds: 5)
    private var helper: ProcInfo {
        ProcInfo(pid: 4242, name: "TGOnDeviceInferenceProviderService", feature: .intelligence, footprint: nil, identity: system)
    }
    private let allow: Set<String> = ["TGOnDeviceInferenceProviderService"]

    private func adminStep(_ authorizer: any AdminAuthorizing, allowlist: Set<String>? = nil, identity: ProcessIdentity? = nil,
                           report: @escaping @Sendable (AdminQuitOutcome) async -> Void = { _ in }) -> AdminQuitStep {
        let current = identity ?? system, name = helper.name
        return AdminQuitStep(target: helper, dependencies: [], allowlist: allowlist ?? allow, currentUID: 501, authorizer: authorizer,
                             lookup: ProcessLookup(identity: { _ in current }, name: { _ in name }), report: report)
    }

    func testAdminQuitRecordsBeforeThePromptAndCannotBeUndone() async throws {
        let log = EventLog()
        let auth = ScriptedAuthorizer(.completed(output: ""))
        auth.onRun = { log.add("prompt") }
        let outcomes = EventLog()
        let plan = try ActionPlan([adminStep(auth, report: { outcomes.add($0.description) })])
        let (service, recorder) = try await journal(log: log)

        let result = await PlanRunner.run(plan, reviewed: await reviewed(plan), recorder: recorder)
        XCTAssertEqual(result.stop, .completed)
        XCTAssertEqual(log.all, ["begin helpers.adminQuit", "prompt"], "the record is saved before macOS asks for the password")
        XCTAssertEqual(auth.commands, [.terminatePID(4242)])
        XCTAssertEqual(outcomes.all, [AdminQuitOutcome.requested.description])
        let firstRecord = await service.snapshot().records.first
        let record = try XCTUnwrap(firstRecord)
        XCTAssertEqual(record.capability, "helpers.adminQuit")
        XCTAssertEqual(record.state, .completed)
        XCTAssertTrue(record.detail.hasPrefix("Plan step 1 of 1."))
        XCTAssertFalse(PlanRunner.hasRestorable(plan, result.completed))
    }

    func testAdminQuitIsBlockedWithoutApprovalOrWhenTheProcessChanged() async throws {
        let auth = ScriptedAuthorizer(.completed(output: ""))
        guard case .blocked = await adminStep(auth, allowlist: []).preflight() else { return XCTFail("unapproved helper must be blocked") }
        let other = ProcessIdentity(uid: 262, startedSeconds: 200, startedMicroseconds: 0)
        guard case .blocked = await adminStep(auth, identity: other).preflight() else { return XCTFail("a reused PID must be blocked") }
        let mine = ProcInfo(pid: 9, name: helper.name, feature: .intelligence, footprint: nil,
                            identity: ProcessIdentity(uid: 501, startedSeconds: 1, startedMicroseconds: 0))
        let ownStep = AdminQuitStep(target: mine, dependencies: [], allowlist: allow, currentUID: 501, authorizer: auth,
                                    lookup: ProcessLookup(identity: { _ in mine.identity }, name: { _ in mine.name }))
        guard case .blocked = await ownStep.preflight() else { return XCTFail("a same-user helper isn't an administrator target") }
        XCTAssertTrue(auth.commands.isEmpty)
    }

    func testCancelledPasswordPromptStopsThePlan() async throws {
        let auth = ScriptedAuthorizer(.cancelled)
        let first = adminStep(auth)
        let later = HelperReclaimStep(dependencies: [first.id], sample: { [] }, signal: { _ in XCTFail("must not signal"); return [] })
        let plan = try ActionPlan([first, later])
        let (service, recorder) = try await journal()
        var review = await reviewed(plan)
        review[later.id] = PreflightReading(fingerprint: "", summary: "")
        let result = await PlanRunner.run(plan, reviewed: review, recorder: recorder)
        XCTAssertEqual(result.stop, .cancelledByPerson(first.id), "a cancelled prompt reads as cancelled, not failed (R9)")
        XCTAssertEqual(result.states[later.id], .notRun("Not run: an earlier step was cancelled."))
        let states = await service.snapshot().records.map(\.state)
        XCTAssertEqual(states, [.cancelled])
    }

    /// A cancelled step whose outcome History couldn't save stops the plan as a recording failure.
    func testCancelledStepThatCantBeRecordedStopsAsRecordingUnavailable() async throws {
        let auth = ScriptedAuthorizer(.cancelled)
        let first = adminStep(auth)
        let later = HelperReclaimStep(dependencies: [first.id], sample: { [] }, signal: { _ in XCTFail("must not signal"); return [] })
        let plan = try ActionPlan([first, later])
        var (_, recorder) = try await journal()
        recorder.finish = { [finish = recorder.finish] record, state, detail in _ = await finish(record, state, detail); return false }
        var review = await reviewed(plan)
        review[later.id] = PreflightReading(fingerprint: "", summary: "")
        let result = await PlanRunner.run(plan, reviewed: review, recorder: recorder)
        XCTAssertEqual(result.stop, .recordingUnavailable)
        XCTAssertEqual(result.states[later.id], .notRun("Not run: recovery history can't record new changes."))
    }

    /// R9: the helper changed between the plan's check and its run, so the step is skipped, not failed.
    func testHelperChangedAtRunTimeReadsAsSkipped() async throws {
        let auth = ScriptedAuthorizer(.completed(output: ""))
        let box = IdentityBox(system)
        let name = helper.name
        let step = AdminQuitStep(target: helper, dependencies: [], allowlist: allow, currentUID: 501, authorizer: auth,
                                 lookup: ProcessLookup(identity: { _ in box.value }, name: { _ in name }))
        let later = HelperReclaimStep(dependencies: [step.id], sample: { [] }, signal: { _ in XCTFail("must not signal"); return [] })
        let plan = try ActionPlan([step, later])
        var (_, recorder) = try await journal()
        var review = await reviewed(plan)
        review[later.id] = PreflightReading(fingerprint: "", summary: "")
        // Changes after the runner's own preflight, right before the step's fresh check.
        recorder.begin = { [begin = recorder.begin] record in box.value = ProcessIdentity(uid: 262, startedSeconds: 999, startedMicroseconds: 0); try await begin(record) }
        let result = await PlanRunner.run(plan, reviewed: review, recorder: recorder)
        XCTAssertEqual(result.stop, .skipped(step.id))
        guard case .skipped = result.states[step.id] else { return XCTFail("the row reads as skipped, not cancelled: \(String(describing: result.states[step.id]))") }
        XCTAssertEqual(result.states[later.id], .notRun("Not run: an earlier step was skipped."))
        XCTAssertTrue(auth.commands.isEmpty, "nothing was run")
    }

    func testAdminOutcomesThatEndAPlanWithoutFailing() {
        XCTAssertEqual(AdminQuitStep.ending(for: .cancelled), .cancelledByPerson)
        XCTAssertEqual(AdminQuitStep.ending(for: .stale), .skipped)
        XCTAssertEqual(AdminQuitStep.ending(for: .notEligible), .skipped)
        XCTAssertNil(AdminQuitStep.ending(for: .failed("x")))
        XCTAssertNil(AdminQuitStep.ending(for: .requested))
    }

    // MARK: Routing control

    private let local = "http://127.0.0.1:11434"
    private let ollama = ListeningSocket(pid: 40, parentPID: 1, processName: "ollama", address: "127.0.0.1", port: 11434, family: .ipv4)

    private func routeStep(sockets: [ListeningSocket], blocked: String? = nil) throws -> RouteEditStep {
        let servers = try JSONDecoder().decode([LocalServerSpec].self, from: Data(
            #"[{"id":"ollama","label":"Ollama","processNames":["ollama"],"defaultPort":11434,"apis":["anthropic"]}]"#.utf8))
        let setting = try JSONDecoder().decode(RouteSetting.self, from: Data(
            #"{"scope":"user","path":"~/.claude/settings.json","keyPath":"env.ANTHROPIC_BASE_URL","api":"anthropic"}"#.utf8))
        let target = RouteTarget(serverID: "ollama", serverName: "Ollama", port: 11434, url: local, documentationOnly: false)
        return RouteEditStep(harnessID: "claude-code", harnessLabel: "Claude Code", setting: setting, target: target, path: path,
                             servers: servers, sockets: FixedSockets(sockets: sockets), blockedReason: { blocked })
    }

    private func put(_ text: String) throws { try Data(text.utf8).write(to: URL(fileURLWithPath: path)) }
    private func text() throws -> String { String(decoding: try Data(contentsOf: URL(fileURLWithPath: path)), as: UTF8.self) }

    func testRouteEditAppliesThenRestoresTheExactBytes() async throws {
        let original = "{\n  \"model\": \"opus\",\n  \"env\": {\n    \"API_TOKEN\": \"secret\"\n  }\n}\n"
        try put(original)
        let step = try routeStep(sockets: [ollama])
        let plan = try ActionPlan([step])
        let (service, recorder) = try await journal()
        let result = await PlanRunner.run(plan, reviewed: await reviewed(plan), recorder: recorder)
        XCTAssertEqual(result.stop, .completed)
        let firstRecord = await service.snapshot().records.first
        let record = try XCTUnwrap(firstRecord)
        XCTAssertEqual(record.state, .applied)
        XCTAssertEqual(record.routeEdit, RouteEditRecord(harnessID: "claude-code", file: "~/.claude/settings.json",
                                                         keyPath: "env.ANTHROPIC_BASE_URL", original: nil, applied: local, createdDepth: 1))
        XCTAssertEqual(try RouteEditor.readCurrent(path: path, keyPath: "env.ANTHROPIC_BASE_URL").get(), local)
        XCTAssertTrue(PlanRunner.hasRestorable(plan, result.completed))

        let restored = await PlanRunner.restore(plan, completed: result.completed, recorder: recorder)
        XCTAssertEqual(restored.stop, .completed)
        XCTAssertEqual(try text(), original)
        let restoredState = await service.snapshot().records.first?.state
        XCTAssertEqual(restoredState, .restored)
    }

    func testRouteEditIsBlockedWithoutAListenerOrWithTheAppsOwnRefusal() async throws {
        try put("{}\n")
        guard case .blocked = await (try routeStep(sockets: [])).preflight() else { return XCTFail("no listener must block") }
        guard case .blocked(let reason) = await (try routeStep(sockets: [ollama], blocked: "Pending.")).preflight() else {
            return XCTFail("the app's refusal must block")
        }
        XCTAssertEqual(reason, "Pending.")
        XCTAssertEqual(try text(), "{}\n")
    }

    func testRouteEditChangedSinceReviewWritesNothing() async throws {
        try put("{}\n")
        let step = try routeStep(sockets: [ollama])
        let plan = try ActionPlan([step])
        let review = await reviewed(plan)
        try put(#"{"env":{"ANTHROPIC_BASE_URL":"https://api.example.com"}}"#)
        let (service, recorder) = try await journal()
        let result = await PlanRunner.run(plan, reviewed: review, recorder: recorder)
        XCTAssertEqual(result.stop, .blocked(step.id))
        let none = await service.snapshot().records.isEmpty
        XCTAssertTrue(none)
        XCTAssertEqual(try text(), #"{"env":{"ANTHROPIC_BASE_URL":"https://api.example.com"}}"#)
    }

    func testRouteRestoreStopsAtAConflictAndChangesNothing() async throws {
        try put("{}\n")
        let step = try routeStep(sockets: [ollama])
        let plan = try ActionPlan([step])
        let (service, recorder) = try await journal()
        let result = await PlanRunner.run(plan, reviewed: await reviewed(plan), recorder: recorder)
        XCTAssertEqual(result.stop, .completed)
        let edited = #"{"env":{"ANTHROPIC_BASE_URL":"http://127.0.0.1:9999"}}"#
        try put(edited)
        let restored = await PlanRunner.restore(plan, completed: result.completed, recorder: recorder)
        XCTAssertEqual(restored.stop, .failed(step.id))
        XCTAssertEqual(try text(), edited)
        let conflictState = await service.snapshot().records.first?.state
        XCTAssertEqual(conflictState, .conflict)
    }
}

private final class IdentityBox: @unchecked Sendable {
    private let lock = NSLock()
    private var current: ProcessIdentity
    init(_ value: ProcessIdentity) { current = value }
    var value: ProcessIdentity {
        get { lock.lock(); defer { lock.unlock() }; return current }
        set { lock.lock(); current = newValue; lock.unlock() }
    }
}
