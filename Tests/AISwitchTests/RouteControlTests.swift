@testable import AISwitch
@testable import AISwitchCore
import Darwin
import Foundation
import XCTest

/// Sockets a test can change between the snapshot and the fresh check before writing.
private final class Sockets: SocketSource, @unchecked Sendable {
    private let lock = NSLock()
    private var current: [ListeningSocket]
    init(_ sockets: [ListeningSocket]) { current = sockets }
    func set(_ sockets: [ListeningSocket]) { lock.withLock { current = sockets } }
    func listeners(processNames: Set<String>) -> SocketListing {
        SocketListing(sockets: lock.withLock { current }.filter { processNames.contains($0.processName) }, someUnreadable: false)
    }
}

/// Routing control R3 in the app: journaled before writing, restorable, and never touching the owner's real files.
@MainActor
final class RouteControlTests: XCTestCase {
    private var home: URL!
    private var settingsPath: String { home.appendingPathComponent(".claude/settings.json").path }
    private var managedPath: String { home.appendingPathComponent("managed/managed-settings.json").path }
    private let ollama = ListeningSocket(pid: 40, parentPID: 1, processName: "ollama", address: "127.0.0.1", port: 11434, family: .ipv4)

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("route-control-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".claude"), withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: home) }

    private func catalogue() throws -> HarnessCatalogue {
        let json = """
            {"version":1,"oneOffRunnerRoots":[],
             "localServers":[{"id":"ollama","label":"Ollama","processNames":["ollama"],"defaultPort":11434,"apis":["anthropic","openai"]},
                             {"id":"lmstudio","label":"LM Studio","processNames":["LM Studio"],"defaultPort":1234,"apis":["openai","anthropic"],"documentationOnly":true}],
             "harnesses":[
              {"id":"claude-code","label":"Claude Code","executables":["claude"],"installPlaces":[],"officialSources":[],
               "teamID":null,"extensionSources":[],"publisher":"Anthropic","routeSettings":[
                 {"scope":"managed","path":"\(managedPath)","keyPath":"env.ANTHROPIC_BASE_URL","api":"anthropic"},
                 {"scope":"user","path":"~/.claude/settings.json","keyPath":"env.ANTHROPIC_BASE_URL","api":"anthropic"}]},
              {"id":"codex-cli","label":"Codex CLI","executables":["codex"],"installPlaces":[],"officialSources":[],
               "teamID":null,"extensionSources":[]}]}
            """
        return try HarnessCatalogue.decode(Data(json.utf8))
    }

    private func put(_ text: String, _ path: String? = nil) throws {
        let target = path ?? settingsPath
        try FileManager.default.createDirectory(atPath: (target as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: URL(fileURLWithPath: target))
    }

    private func text() throws -> String { String(decoding: try Data(contentsOf: URL(fileURLWithPath: settingsPath)), as: UTF8.self) }

    /// A model whose routing reads and edits go only to the temporary home.
    private func model(sockets: Sockets, journal: URL? = nil) async throws -> (AppModel, URL, HarnessEntry) {
        let catalogue = try catalogue()
        let directory = journal ?? FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let home = home!
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             readRouting: { RoutingSnapshot.read(catalogue: catalogue, home: home, sockets: sockets) })
        model.routeControl = RouteControlEnvironment(home: home, catalogue: catalogue, sockets: sockets, uid: getuid())
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        model.requestRoutingSnapshot()
        try await wait { model.routing.takenAt != .distantPast && !model.routingReading }
        return (model, directory, catalogue.harnesses[0])
    }

    private func ready(_ model: AppModel) async throws {
        try await wait { model.canWrite }
    }

    // MARK: Use, then restore

    func testUseLocalServerRecordsOnlyOriginsAndRestoresTheExactBytes() async throws {
        let original = "{\n  \"model\": \"opus\",\n  \"env\": {\n    \"API_TOKEN\": \"sk-very-secret\"\n  }\n}\n"
        try put(original)
        let (model, directory, claude) = try await model(sockets: Sockets([ollama]))
        try await ready(model)
        XCTAssertNil(model.routeControlDisabledReason(for: claude))
        let target = try XCTUnwrap(model.routeTargets(for: claude).first)
        XCTAssertEqual(target.url, "http://127.0.0.1:11434")

        model.useLocalServer(target, for: claude)
        try await wait { !model.busy && model.pendingRouteRecord(for: "claude-code")?.state == .applied }
        let record = try XCTUnwrap(model.pendingRouteRecord(for: "claude-code"))
        XCTAssertEqual(record.routeEdit, RouteEditRecord(harnessID: "claude-code", file: "~/.claude/settings.json",
                                                         keyPath: "env.ANTHROPIC_BASE_URL", original: nil,
                                                         applied: "http://127.0.0.1:11434", createdDepth: 1))
        let after = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text().utf8)) as? NSDictionary)
        XCTAssertEqual(after, ["model": "opus", "env": ["API_TOKEN": "sk-very-secret", "ANTHROPIC_BASE_URL": "http://127.0.0.1:11434"]] as NSDictionary)

        let journalText = String(decoding: try Data(contentsOf: directory.appendingPathComponent("operations.json")), as: UTF8.self)
        XCTAssertFalse(journalText.contains("sk-very-secret"), "the journal never holds other file content")
        XCTAssertFalse(journalText.contains("opus"))
        XCTAssertNotNil(model.routeControlDisabledReason(for: claude), "a second change waits until this one is restored or dismissed")

        model.restoreRoute(record)
        try await wait { !model.busy && model.records.first { $0.id == record.id }?.state == .restored }
        XCTAssertEqual(try text(), original)
        XCTAssertNil(model.pendingRouteRecord(for: "claude-code"))
    }

    func testRestoreChangesNothingWhenTheValueWasChangedElsewhere() async throws {
        try put("{\"env\": {\"ANTHROPIC_BASE_URL\": \"https://gateway.example\"}}")
        let (model, _, claude) = try await model(sockets: Sockets([ollama]))
        try await ready(model)
        model.useLocalServer(try XCTUnwrap(model.routeTargets(for: claude).first), for: claude)
        try await wait { !model.busy && model.pendingRouteRecord(for: "claude-code")?.state == .applied }
        let record = try XCTUnwrap(model.pendingRouteRecord(for: "claude-code"))
        XCTAssertEqual(record.routeEdit?.original, "https://gateway.example")

        let edited = "{\"env\": {\"ANTHROPIC_BASE_URL\": \"http://localhost:9999\"}}"
        try put(edited)
        model.restoreRoute(record)
        try await wait { !model.busy && model.records.first { $0.id == record.id }?.state == .conflict }
        XCTAssertEqual(try text(), edited, "restore writes only while the value is still what AI Switch wrote")
        XCTAssertNotNil(model.pendingRouteRecord(for: "claude-code"), "a conflict stays for review")

        model.keepCurrentRoute(record)
        try await wait { !model.busy && model.records.first { $0.id == record.id }?.state == .completed }
        XCTAssertEqual(try text(), edited)
    }

    /// R12 (eng review 2026-11-29): a restore that can't read the setting says why.
    func testRestoreThatCantReadTheFileSaysWhy() async throws {
        try put("{}")
        let (model, _, claude) = try await model(sockets: Sockets([ollama]))
        try await ready(model)
        model.useLocalServer(try XCTUnwrap(model.routeTargets(for: claude).first), for: claude)
        try await wait { !model.busy && model.pendingRouteRecord(for: "claude-code")?.state == .applied }
        let record = try XCTUnwrap(model.pendingRouteRecord(for: "claude-code"))

        let real = home.appendingPathComponent("real-settings.json").path
        try FileManager.default.moveItem(atPath: settingsPath, toPath: real)
        try FileManager.default.createSymbolicLink(atPath: settingsPath, withDestinationPath: real)
        model.restoreRoute(record)
        try await wait { !model.busy && model.records.first { $0.id == record.id }?.state == .conflict }
        XCTAssertTrue(model.message.contains("The settings file is a symbolic link. AI Switch doesn't follow it."), model.message)
        XCTAssertNotNil(model.pendingRouteRecord(for: "claude-code"), "still recoverable")
    }

    func testRestoreWhenTheOriginalIsAlreadyBack() async throws {
        let original = "{\"env\": {\"ANTHROPIC_BASE_URL\": \"https://gateway.example\"}}"
        try put(original)
        let (model, _, claude) = try await model(sockets: Sockets([ollama]))
        try await ready(model)
        model.useLocalServer(try XCTUnwrap(model.routeTargets(for: claude).first), for: claude)
        try await wait { !model.busy && model.pendingRouteRecord(for: "claude-code")?.state == .applied }
        let record = try XCTUnwrap(model.pendingRouteRecord(for: "claude-code"))
        try put(original)
        model.restoreRoute(record)
        try await wait { !model.busy && model.records.first { $0.id == record.id }?.state == .restored }
        XCTAssertEqual(try text(), original)
    }

    func testPendingEndpointChangeLeadsTheOverview() async throws {
        try put("{}")
        let (model, _, claude) = try await model(sockets: Sockets([ollama]))
        try await ready(model)
        model.useLocalServer(try XCTUnwrap(model.routeTargets(for: claude).first), for: claude)
        try await wait { !model.busy && model.pendingRouteRecord(for: "claude-code")?.state == .applied }
        XCTAssertTrue(model.recoveryRecords.isEmpty, "No Siri change is recorded")
        XCTAssertEqual(model.nextStep, .reviewRecovery, "A recorded endpoint change is the next step on its own")
    }

    func testRestoreExplainsWhenTheSettingIsNoLongerRecognized() async throws {
        try put("{}")
        let (model, _, claude) = try await model(sockets: Sockets([ollama]))
        try await ready(model)
        model.useLocalServer(try XCTUnwrap(model.routeTargets(for: claude).first), for: claude)
        try await wait { !model.busy && model.pendingRouteRecord(for: "claude-code")?.state == .applied }
        let record = try XCTUnwrap(model.pendingRouteRecord(for: "claude-code"))
        let written = try text()

        // A later catalogue no longer lists the setting the record names.
        let json = #"{"version":1,"oneOffRunnerRoots":[],"harnesses":[{"id":"claude-code","label":"Claude Code","executables":["claude"],"installPlaces":[],"officialSources":[],"teamID":null,"extensionSources":[]}]}"#
        let current = try XCTUnwrap(model.routeControl)
        model.routeControl = RouteControlEnvironment(home: current.home, catalogue: try HarnessCatalogue.decode(Data(json.utf8)),
                                                     sockets: current.sockets, uid: current.uid)
        model.restoreRoute(record)
        XCTAssertFalse(model.busy, "Nothing runs")
        XCTAssertTrue(model.message.contains("can no longer be restored automatically"), model.message)
        XCTAssertTrue(model.message.contains("~/.claude/settings.json"), "The message names the file to review")
        XCTAssertEqual(try text(), written, "Nothing was changed")
        XCTAssertEqual(model.records.first { $0.id == record.id }?.state, .applied, "The record stays for review")

        model.routeControl = nil  // The same explanation when routing control isn't available at all.
        model.message = ""
        model.restoreRoute(record)
        XCTAssertTrue(model.message.contains("can no longer be restored automatically"), model.message)
    }

    func testPlanReviewRefusesWhenAChosenServerStopped() async throws {
        try put("{}")
        let sockets = Sockets([ollama])
        let (model, _, claude) = try await model(sockets: sockets)
        try await ready(model)
        model.openActionPlan()
        let target = try XCTUnwrap(model.routeTargets(for: claude).first)
        let stepID = RouteEditStep.stepID(harnessID: claude.id, target: target)
        model.togglePlanStep(stepID)
        XCTAssertEqual(model.actionPlan?.selected, [stepID])

        sockets.set([])  // The server stops while the sheet is open.
        let before = model.routing.takenAt
        model.requestRoutingSnapshot()
        try await wait { model.routing.takenAt != before && !model.routingReading }
        model.reviewActionPlan()
        XCTAssertEqual(model.actionPlan?.phase, .choosing, "Review doesn't start without the chosen step")
        XCTAssertNil(model.actionPlan?.plan, "The chosen step is never dropped silently")
        let problem = try XCTUnwrap(model.actionPlan?.problem)
        XCTAssertTrue(problem.hasPrefix("No longer available: Point Claude Code at Ollama"), problem)
        XCTAssertEqual(try text(), "{}")
        XCTAssertTrue(model.records.isEmpty)
    }

    // MARK: Refusals

    func testNoRecordAndNoWriteWhenTheServerStoppedBeforeWriting() async throws {
        let original = "{\"env\": {}}"
        try put(original)
        let sockets = Sockets([ollama])
        let (model, _, claude) = try await model(sockets: sockets)
        try await ready(model)
        let target = try XCTUnwrap(model.routeTargets(for: claude).first)
        sockets.set([])
        model.useLocalServer(target, for: claude)
        try await wait { !model.busy && model.message.contains("no longer listening") }
        XCTAssertTrue(model.records.isEmpty, "the fresh check runs before any record or write")
        XCTAssertEqual(try text(), original)
    }

    func testUnsupportedCurrentValueIsRefusedBeforeRecording() async throws {
        let original = "{\"env\": {\"ANTHROPIC_BASE_URL\": \"https://proxy.example/v1?key=abc\"}}"
        try put(original)
        let (model, _, claude) = try await model(sockets: Sockets([ollama]))
        try await ready(model)
        // The existing value reads as another host, so the control is offered; the edit itself refuses.
        model.useLocalServer(try XCTUnwrap(model.routeTargets(for: claude).first), for: claude)
        try await wait { !model.busy && model.message.contains("wasn't changed") }
        XCTAssertTrue(model.records.isEmpty)
        XCTAssertEqual(try text(), original)
    }

    func testRefusedWhileManagedSettingsSetTheEndpoint() async throws {
        try put("{}")
        try put("{\"env\": {\"ANTHROPIC_BASE_URL\": \"https://gateway.corp.example\"}}", managedPath)
        let (model, _, claude) = try await model(sockets: Sockets([ollama]))
        try await ready(model)
        XCTAssertEqual(model.routeControlDisabledReason(for: claude), "Managed settings set the endpoint, so a change to your settings wouldn't apply.")
        model.useLocalServer(try XCTUnwrap(model.routeTargets(for: claude).first), for: claude)
        XCTAssertFalse(model.busy)
        XCTAssertEqual(try text(), "{}")
    }

    /// R16 (eng review 2026-11-29): the key changes after the record is begun, so the write is refused and the record
    /// finishes Failed with nothing written. (A change elsewhere in the file is kept and doesn't refuse the edit.)
    func testWriteRefusedAfterTheRecordIsBegunFinishesFailed() async throws {
        try put("{}")
        let catalogue = try catalogue()
        let home = home!, settings = settingsPath
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let theirs = "{\"env\": {\"ANTHROPIC_BASE_URL\": \"https://other.example\"}}"
        let writes = WriteCount()
        let journal = JournalService(directory: directory, replaceFile: { url, data in
            try DurableFile.replace(url, with: data)
            // During the begin: the first history write that holds the route record.
            if String(decoding: data, as: UTF8.self).contains(RouteEditRecord.capability), writes.next() == 1 {
                try Data(theirs.utf8).write(to: URL(fileURLWithPath: settings))
            }
        })
        let sockets = Sockets([ollama])
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             readRouting: { RoutingSnapshot.read(catalogue: catalogue, home: home, sockets: sockets) }, journal: journal)
        model.routeControl = RouteControlEnvironment(home: home, catalogue: catalogue, sockets: sockets, uid: getuid())
        model.requestRoutingSnapshot()
        try await wait { model.routing.takenAt != .distantPast && !model.routingReading && model.canWrite }
        let claude = catalogue.harnesses[0]
        model.useLocalServer(try XCTUnwrap(model.routeTargets(for: claude).first), for: claude)
        try await wait { !model.busy && model.records.first?.state == .failed }
        XCTAssertEqual(try text(), theirs, "nothing was written over the other change")
        XCTAssertTrue(model.message.hasPrefix("No change was made."), model.message)
        XCTAssertNil(model.pendingRouteRecord(for: "claude-code"))
    }

    /// A model whose history runs `during` once, while it writes the first entry holding a route record.
    private func modelChangingWhileTheRecordIsWritten(sockets: Sockets, during: @escaping @Sendable () -> Void) async throws -> (AppModel, HarnessEntry) {
        let catalogue = try catalogue()
        let home = home!
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let writes = WriteCount()
        let journal = JournalService(directory: directory, replaceFile: { url, data in
            try DurableFile.replace(url, with: data)
            if String(decoding: data, as: UTF8.self).contains(RouteEditRecord.capability), writes.next() == 1 { during() }
        })
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             readRouting: { RoutingSnapshot.read(catalogue: catalogue, home: home, sockets: sockets) }, journal: journal)
        model.routeControl = RouteControlEnvironment(home: home, catalogue: catalogue, sockets: sockets, uid: getuid())
        model.requestRoutingSnapshot()
        try await wait { model.routing.takenAt != .distantPast && !model.routingReading && model.canWrite }
        return (model, catalogue.harnesses[0])
    }

    /// Codex review of 0.8.1: the listener and managed checks are asked again right before the file is replaced, so a
    /// change while the record is being written still stops the edit (the record finishes Failed, nothing written).
    func testServerStoppingWhileTheRecordIsWrittenStopsTheEdit() async throws {
        try put("{}")
        let sockets = Sockets([ollama])
        let (model, claude) = try await modelChangingWhileTheRecordIsWritten(sockets: sockets) { sockets.set([]) }
        model.useLocalServer(try XCTUnwrap(model.routeTargets(for: claude).first), for: claude)
        try await wait { !model.busy && model.records.first?.state == .failed }
        XCTAssertEqual(try text(), "{}")
        XCTAssertTrue(model.message.contains(RouteEditError.targetNotListening.message), model.message)
    }

    func testManagedSettingsAppearingWhileTheRecordIsWrittenStopTheEdit() async throws {
        try put("{}")
        let managed = managedPath
        let (model, claude) = try await modelChangingWhileTheRecordIsWritten(sockets: Sockets([ollama])) {
            try? FileManager.default.createDirectory(atPath: (managed as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try? Data("{\"env\": {\"ANTHROPIC_BASE_URL\": \"https://gateway.corp.example\"}}".utf8).write(to: URL(fileURLWithPath: managed))
        }
        model.useLocalServer(try XCTUnwrap(model.routeTargets(for: claude).first), for: claude)
        try await wait { !model.busy && model.records.first?.state == .failed }
        XCTAssertEqual(try text(), "{}")
        XCTAssertTrue(model.message.contains("Managed settings"), model.message)
    }

    func testManagedSettingsAppearingWhileThePlanStepIsRecordedStopTheStep() async throws {
        try put("{}")
        let managed = managedPath
        let (model, claude) = try await modelChangingWhileTheRecordIsWritten(sockets: Sockets([ollama])) {
            try? FileManager.default.createDirectory(atPath: (managed as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try? Data("{\"env\": {\"ANTHROPIC_BASE_URL\": \"https://gateway.corp.example\"}}".utf8).write(to: URL(fileURLWithPath: managed))
        }
        model.openActionPlan()
        model.togglePlanStep(RouteEditStep.stepID(harnessID: claude.id, target: try XCTUnwrap(model.routeTargets(for: claude).first)))
        model.reviewActionPlan()
        try await wait { model.actionPlan?.phase == .reviewed }
        model.runActionPlan()
        try await wait { !model.busy && model.records.first?.state == .failed }
        XCTAssertEqual(try text(), "{}")
        XCTAssertTrue(model.records.first?.detail.contains("Managed settings") == true, model.records.first?.detail ?? "")
    }

    /// R16: a record still Prepared when AI Switch quit (the write may have happened) is offered again after a relaunch.
    func testPreparedRecordIsStillRestorableAfterARelaunch() async throws {
        try put("{\"env\": {\"ANTHROPIC_BASE_URL\": \"http://127.0.0.1:11434\"}}")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        var record = OperationRecord(capability: RouteEditRecord.capability, title: "Claude Code endpoint: Ollama")
        record.routeEdit = RouteEditRecord(harnessID: "claude-code", file: "~/.claude/settings.json", keyPath: "env.ANTHROPIC_BASE_URL",
                                           original: "https://gateway.example", applied: "http://127.0.0.1:11434", createdDepth: nil)
        do {
            let earlier = JournalService(directory: directory)
            _ = try await earlier.open()
            _ = try await earlier.append(record)  // begun, never finished
        }
        let (model, _, _) = try await model(sockets: Sockets([ollama]), journal: directory)
        try await ready(model)
        let pending = try XCTUnwrap(model.pendingRouteRecord(for: "claude-code"))
        XCTAssertEqual(pending.state, .prepared)
        model.restoreRoute(pending)
        try await wait { !model.busy && model.records.first { $0.id == record.id }?.state == .restored }
        XCTAssertEqual(try object(), ["env": ["ANTHROPIC_BASE_URL": "https://gateway.example"]] as NSDictionary)
    }

    private func object() throws -> NSDictionary {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: settingsPath))) as? NSDictionary)
    }

    /// R3 (eng review 2026-11-29, D21): the managed file is read again at the action, not taken from the routing
    /// reading, which the periodic refresh never retakes.
    func testManagedSettingsAppearingAfterTheReadingStillRefuseBeforeAnyRecord() async throws {
        try put("{}")
        let (model, _, claude) = try await model(sockets: Sockets([ollama]))
        try await ready(model)
        XCTAssertNil(model.routeControlDisabledReason(for: claude), "nothing managed when the reading was taken")
        let target = try XCTUnwrap(model.routeTargets(for: claude).first)

        try put("{\"env\": {\"ANTHROPIC_BASE_URL\": \"https://gateway.corp.example\"}}", managedPath)
        model.useLocalServer(target, for: claude)
        try await wait { !model.busy && model.message.contains("Managed settings") }
        XCTAssertTrue(model.records.isEmpty, "refused before any record")
        XCTAssertEqual(try text(), "{}")
    }

    func testManagedSettingsAppearingBetweenReviewAndRunStopThePlanStep() async throws {
        try put("{}")
        let (model, _, claude) = try await model(sockets: Sockets([ollama]))
        try await ready(model)
        model.openActionPlan()
        let target = try XCTUnwrap(model.routeTargets(for: claude).first)
        model.togglePlanStep(RouteEditStep.stepID(harnessID: claude.id, target: target))
        model.reviewActionPlan()
        try await wait { model.actionPlan?.phase == .reviewed }
        XCTAssertEqual(model.actionPlan?.readyToRun, true)

        try put("{\"env\": {\"ANTHROPIC_BASE_URL\": \"https://gateway.corp.example\"}}", managedPath)
        model.runActionPlan()
        try await wait { !model.busy && !model.refreshing }
        XCTAssertNotEqual(model.actionPlan?.phase, .finished(.completed))
        XCTAssertTrue(model.records.isEmpty, "the step's preflight refuses before its record")
        XCTAssertEqual(try text(), "{}")
    }

    func testRefusedWithoutWritableRecoveryHistoryOrAListeningServer() async throws {
        try put("{}")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let holder = try OperationJournal(directory: directory) // holds the writer lock
        let (model, _, claude) = try await model(sockets: Sockets([ollama]), journal: directory)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertFalse(model.canWrite)
        XCTAssertNotNil(model.routeControlDisabledReason(for: claude))
        model.useLocalServer(try XCTUnwrap(model.routeTargets(for: claude).first), for: claude)
        XCTAssertFalse(model.busy)
        XCTAssertEqual(try text(), "{}")
        withExtendedLifetime(holder) {}

        let (idle, _, _) = try await self.model(sockets: Sockets([]))
        try await ready(idle)
        XCTAssertEqual(idle.routeControlDisabledReason(for: claude), "No recognized local server with a compatible API is listening.")
    }

    func testAnIsolatedModelHasNoRouteControl() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false)
        XCTAssertNil(model.routeControl, "a model built for tests never reaches the real home folder")
    }

    // MARK: Presentation

    func testWording() throws {
        let doc = RouteTarget(serverID: "lmstudio", serverName: "LM Studio", port: 1234, url: "http://127.0.0.1:1234", documentationOnly: true)
        XCTAssertEqual(RouteControlPresentation.targetTitle(doc), "LM Studio · http://127.0.0.1:1234 (from documentation, not yet checked on this Mac)")
        XCTAssertEqual(RouteControlPresentation.change(RouteEditRecord(harnessID: "claude-code", file: "~/.claude/settings.json",
            keyPath: "env.ANTHROPIC_BASE_URL", original: nil, applied: "http://127.0.0.1:1234", createdDepth: 0)),
            "~/.claude/settings.json · env.ANTHROPIC_BASE_URL: not set → http://127.0.0.1:1234")
        let setting = try XCTUnwrap(catalogue().harnesses[0].routeSettings?.last)
        let confirmation = RouteControlPresentation.confirmation(doc, setting: setting, harness: "Claude Code")
        XCTAssertTrue(confirmation.contains("No other setting changes."))
        XCTAssertTrue(confirmation.contains("from documentation, not yet checked on this Mac"))

        let servers = try catalogue().localServers ?? []
        let stopped = ReadingPresentation.endpointLine(RouteReading(scope: .user, file: "~/.claude/settings.json",
            classification: .localServer(serverID: "lmstudio", name: "LM Studio", port: 1234, running: false)), servers: servers)
        XCTAssertEqual(stopped.value, "LM Studio's documented port, not seen listening")
        let mlx = try JSONDecoder().decode([LocalServerSpec].self, from: Data(#"[{"id":"mlx-lm-server","label":"mlx_lm.server","processNames":[],"defaultPort":8080}]"#.utf8))
        let unrecognized = ReadingPresentation.endpointLine(RouteReading(scope: .user, file: "~/.claude/settings.json",
            classification: .localUnrecognized(port: 8080)), servers: mlx)
        XCTAssertTrue(unrecognized.sentence?.contains("8080 is mlx_lm.server's documented default") == true)
        let rows = ReadingPresentation.serverRows(ServerScan(listeners: [ServerListener(serverID: "lmstudio", name: "LM Studio", port: 1234,
            scope: .loopbackOnly, family: .ipv4)], someUnreadable: false), servers: servers)
        XCTAssertEqual(rows.first?.value, "1234 · This Mac only · from documentation, not yet checked on this Mac")
    }

    private func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition())
    }
}

private final class WriteCount: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func next() -> Int { lock.lock(); defer { lock.unlock() }; value += 1; return value }
}
