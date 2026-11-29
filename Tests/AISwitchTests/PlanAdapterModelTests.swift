@testable import AISwitch
@testable import AISwitchCore
import Darwin
import Foundation
import XCTest

private final class PlanAuthorizer: AdminAuthorizing, @unchecked Sendable {
    private let lock = NSLock()
    private var _commands: [AdminCommand] = []
    func run(_ command: AdminCommand) -> AdminRunResult {
        lock.withLock { _commands.append(command) }
        return .completed(output: "")
    }
    var commands: [AdminCommand] { lock.withLock { _commands } }
}

private struct PlanSockets: SocketSource {
    let sockets: [ListeningSocket]
    func listeners(processNames: Set<String>) -> SocketListing {
        SocketListing(sockets: sockets.filter { processNames.contains($0.processName) }, someUnreadable: false)
    }
}

/// Administrator quit and routing control offered and run inside a plan, with injected authorizer, sockets and home.
@MainActor
final class PlanAdapterModelTests: XCTestCase {
    private let system = ProcessIdentity(uid: 262, startedSeconds: 10, startedMicroseconds: 1)
    private var helper: ProcInfo {
        ProcInfo(pid: 777, name: "TGOnDeviceInferenceProviderService", feature: .intelligence, footprint: nil, identity: system)
    }

    private func tempDirectory() -> URL {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }

    private func wait(_ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(5)
        while !condition(), Date() < deadline { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(condition(), "Async operation did not settle")
    }

    private func runPlan(_ model: AppModel, selecting ids: [PlanStepID]) async throws {
        model.openActionPlan()
        for id in ids { model.togglePlanStep(id) }
        model.reviewActionPlan()
        try await wait { model.actionPlan?.phase == .reviewed }
        XCTAssertTrue(model.actionPlan?.readyToRun == true, "\(String(describing: model.actionPlan?.reviewed))")
        model.runActionPlan()
        try await wait { if case .finished = model.actionPlan?.phase { return !model.busy } else { return false } }
    }

    func testApprovedAdministratorQuitJoinsAPlanAfterSameUserTermination() async throws {
        let auth = PlanAuthorizer()
        let helper = helper, saved = system
        let admin = AdminActions(authorizer: auth, allowlist: [helper.name],
                                 lookup: ProcessLookup(identity: { _ in saved }, name: { _ in helper.name }))
        let model = AppModel(journalDirectory: tempDirectory(), defaults: scratchDefaults(), automaticMonitoring: false,
                             captureSnapshot: { _ in SystemSnapshot(date: Date(), processes: [helper], siri: nil, intelligence: nil,
                                                                     pressure: .unknown, physicalMemory: 0, appFootprint: nil) },
                             captureExposure: { _ in ExposureState(appleIntelligence: nil, siri: nil, siriAIBeta: nil, siriAIAppInstalled: false,
                                                                   providers: [], siriDataReach: [], hiddenFromSiriSuggestions: []) },
                             adminActions: admin)
        model.planReclaimSignal = { targets in targets.map { ReclaimResult(target: $0, outcome: .requested) } }
        try await wait { model.canWrite }
        model.refresh()
        try await wait { model.snapshot != nil && !model.refreshing }

        let adminID = AdminQuitStep.stepID(helper)
        XCTAssertTrue(model.planOptions().contains { $0.id == adminID && $0.unavailableReason == nil })
        try await runPlan(model, selecting: [HelperReclaimStep.stepID, adminID])
        XCTAssertEqual(model.actionPlan?.plan?.steps.map(\.id), [HelperReclaimStep.stepID, adminID])
        XCTAssertEqual(model.actionPlan?.phase, .finished(.completed))
        XCTAssertEqual(auth.commands, [.terminatePID(777)])
        XCTAssertEqual(model.admin.quitResults[777], .requested)
        XCTAssertEqual(model.records.first { $0.capability == AdminQuitStep.capability }?.state, .completed)
        XCTAssertFalse(model.actionPlan?.canRestore == true, "neither helper step can be undone")
    }

    func testIsolatedModelOffersNoAdministratorOrRouteSteps() async throws {
        let model = AppModel(journalDirectory: tempDirectory(), defaults: scratchDefaults(), automaticMonitoring: false)
        try await wait { model.canWrite }
        let ids = model.planOptions().map(\.id.rawValue)
        XCTAssertFalse(ids.contains { $0.hasPrefix(AdminQuitStep.capability) || $0.hasPrefix(RouteEditRecord.capability) })
    }

    func testRouteStepRunsInAPlanAndRestores() async throws {
        let home = tempDirectory()
        let settings = home.appendingPathComponent(".claude/settings.json")
        try FileManager.default.createDirectory(at: settings.deletingLastPathComponent(), withIntermediateDirectories: true)
        let original = "{\n  \"model\": \"opus\"\n}\n"
        try Data(original.utf8).write(to: settings)
        let catalogue = try HarnessCatalogue.decode(Data("""
            {"version":1,"oneOffRunnerRoots":[],
             "localServers":[{"id":"ollama","label":"Ollama","processNames":["ollama"],"defaultPort":11434,"apis":["anthropic"]},
                             {"id":"lmstudio","label":"LM Studio","processNames":["LM Studio"],"defaultPort":1234,"apis":["anthropic"],"documentationOnly":true}],
             "harnesses":[{"id":"claude-code","label":"Claude Code","executables":["claude"],"installPlaces":[],"officialSources":[],
               "teamID":null,"extensionSources":[],"routeSettings":[
                 {"scope":"user","path":"~/.claude/settings.json","keyPath":"env.ANTHROPIC_BASE_URL","api":"anthropic"}]}]}
            """.utf8))
        let sockets = PlanSockets(sockets: [
            ListeningSocket(pid: 40, parentPID: 1, processName: "ollama", address: "127.0.0.1", port: 11434, family: .ipv4),
            ListeningSocket(pid: 41, parentPID: 1, processName: "LM Studio", address: "127.0.0.1", port: 1234, family: .ipv4),
        ])
        let model = AppModel(journalDirectory: tempDirectory(), defaults: scratchDefaults(), automaticMonitoring: false,
                             readRouting: { RoutingSnapshot.read(catalogue: catalogue, home: home, sockets: sockets) })
        model.routeControl = RouteControlEnvironment(home: home, catalogue: catalogue, sockets: sockets, uid: getuid())
        model.requestRoutingSnapshot()
        try await wait { model.routing.takenAt != .distantPast && !model.routingReading && model.canWrite }

        let routeOptions = model.planOptions().filter { $0.group == "route.claude-code" }
        XCTAssertEqual(routeOptions.count, 2)
        model.openActionPlan()
        model.togglePlanStep(routeOptions[0].id)
        model.togglePlanStep(routeOptions[1].id)
        XCTAssertEqual(model.actionPlan?.selected, [routeOptions[1].id], "one endpoint per tool")
        model.closeActionPlan()

        try await runPlan(model, selecting: [routeOptions[0].id])
        XCTAssertEqual(model.actionPlan?.phase, .finished(.completed))
        let record = try XCTUnwrap(model.pendingRouteRecord(for: "claude-code"))
        XCTAssertEqual(record.state, .applied)
        XCTAssertTrue(record.detail.hasPrefix("Plan step 1 of 1."))
        XCTAssertNotEqual(String(decoding: try Data(contentsOf: settings), as: UTF8.self), original)
        XCTAssertTrue(model.actionPlan?.canRestore == true)

        model.restoreActionPlan()
        try await wait { if case .restoreFinished = model.actionPlan?.phase { return !model.busy } else { return false } }
        XCTAssertEqual(model.actionPlan?.phase, .restoreFinished(.completed))
        XCTAssertEqual(String(decoding: try Data(contentsOf: settings), as: UTF8.self), original)
        XCTAssertNil(model.pendingRouteRecord(for: "claude-code"))
    }
}
