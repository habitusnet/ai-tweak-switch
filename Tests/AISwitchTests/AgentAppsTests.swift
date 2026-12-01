@testable import AISwitch
@testable import AISwitchCore
import AppKit
import Foundation
import XCTest

/// Apps pane in Harnesses: found/not-found cards, oversight and copied commands
/// (docs/superpowers/specs/2026-11-29-apps-integrations-oversight.md).
@MainActor
final class AgentAppsTests: XCTestCase {
    private func verdict(_ id: String, _ level: EvidenceLevel, path: String? = nil, oneOff: Bool = false) -> CopyVerdict {
        let path = path ?? "/x/\(id)"
        return CopyVerdict(copy: HarnessCopy(harnessID: id, originalPath: path, resolvedPath: path, placeLabel: path, method: .homebrew,
                                             version: "1", pathRank: 0, oneOffTrace: oneOff),
                           level: level, evidence: [], findings: [], sha256: "aa")
    }

    private func result(_ verdicts: [CopyVerdict]) -> HarnessCheckResult {
        HarnessCheckResult(verdicts: verdicts, baselineItems: [], baselineFindings: [], flags: [], peer: nil,
                           checkedAt: Date(), problems: [], newlyRisky: 0)
    }

    private func directory() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private let fast = ChangeDebouncer(quiet: 0.05, maxDelay: 0.2, minInterval: 0)

    // MARK: Cards

    func testCardsSplitFoundAndNotFoundInCatalogueOrder() {
        let catalogue = HarnessPresentation.catalogue
        let cards = AgentAppsPresentation.cards(result([verdict("opencode", .unverified), verdict("claude-code", .verifiedByPublisher),
                                                        verdict("gemini-cli", .unverified, oneOff: true)]), catalogue: catalogue)
        XCTAssertEqual(cards.found.map(\.id), ["claude-code", "opencode"])
        XCTAssertEqual(cards.notFound.count, catalogue.harnesses.count - 2)
        XCTAssertEqual(cards.notFound.first { $0.id == "gemini-cli" }?.note, "Only a one-off run trace was found")
        XCTAssertEqual(cards.notFound.first { $0.id == "kiro" }?.note, "Not found in the places AI Switch looks")
        XCTAssertTrue(AgentAppsPresentation.cards(nil, catalogue: catalogue).found.isEmpty)
    }

    func testIntegrityShowsWeakestLevelWithFailedFirst() {
        let a = verdict("codex-cli", .verifiedByPublisher, path: "/a")
        let b = verdict("codex-cli", .unverified, path: "/b")
        let c = verdict("codex-cli", .failed, path: "/c")
        XCTAssertEqual(AgentAppsPresentation.integrity([a])?.text, "Verified by publisher")
        XCTAssertEqual(AgentAppsPresentation.integrity([a, b])?.text, "Unverified · 2 copies")
        let failed = AgentAppsPresentation.integrity([a, b, c])
        XCTAssertEqual(failed?.text, "Failed · 3 copies")
        XCTAssertEqual(failed?.failed, true)
        XCTAssertNil(AgentAppsPresentation.integrity([]))
    }

    func testCommandNotesNameServerAndSource() throws {
        let claude = try XCTUnwrap(HarnessPresentation.catalogue.harnesses.first { $0.id == "claude-code" })
        let command = try XCTUnwrap(claude.sourcedCommands.first)
        XCTAssertEqual(AgentAppsPresentation.serverNote(command, catalogue: HarnessPresentation.catalogue), "Needs Ollama")
        XCTAssertEqual(AgentAppsPresentation.sourceCaption(command), "Source: docs.ollama.com, read 2026-11-22. AI Switch doesn't run it.")
    }

    func testCopyWritesOnlyThePasteboard() throws {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("AISwitchTests-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        let command = AgentCommand(id: "x", label: "X", command: "ollama launch claude", kind: .shell, purpose: "p",
                                   requiresServer: nil, sourceURL: "https://docs.ollama.com/quickstart", sourceRead: "2026-11-22")
        XCTAssertTrue(AgentAppsPresentation.copy(command, to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), "ollama launch claude")
        let hidden = AgentCommand(id: "y", label: "Y", command: "y", kind: .shell, purpose: "p", requiresServer: nil, sourceURL: nil, sourceRead: nil)
        XCTAssertFalse(AgentAppsPresentation.copy(hidden, to: pasteboard), "an unsourced command is never copied")
        XCTAssertEqual(pasteboard.string(forType: .string), "ollama launch claude")
    }

    func testAppsIsAHarnessesPaneWithoutAttentionCount() {
        XCTAssertEqual(HarnessPane.allCases, [.copies, .skills, .apps])
        XCTAssertEqual(HarnessPane.apps.rawValue, "Apps")
    }

    // MARK: Oversight

    func testOversightIsOffByDefaultAndPersistsPerAgent() {
        let defaults = scratchDefaults()
        let journal = directory()
        let model = AppModel(journalDirectory: journal, defaults: defaults, automaticMonitoring: false)
        XCTAssertTrue(model.oversight.choices.overseen.isEmpty)
        model.oversight.set("claude-code", on: true)
        model.oversight.set("not-in-catalogue", on: true)
        XCTAssertEqual(defaults.stringArray(forKey: OversightController.defaultsKey), ["claude-code"])
        let again = AppModel(journalDirectory: journal, defaults: defaults, automaticMonitoring: false)
        XCTAssertTrue(again.oversight.isOverseen("claude-code"))
        XCTAssertFalse(again.oversight.isOverseen("codex-cli"))
        again.oversight.set("claude-code", on: false)
        XCTAssertEqual(defaults.stringArray(forKey: OversightController.defaultsKey), [])
    }

    func testWatchesOnlyOverseenFoundAgents() async {
        let factory = FakeWatchers()
        let model = AppModel(journalDirectory: directory(), defaults: scratchDefaults(), automaticMonitoring: false,
                             makeOversightWatcher: factory.make)
        model.oversight.set("claude-code", on: true)
        XCTAssertTrue(factory.made.isEmpty, "not found yet: nothing watched")
        XCTAssertFalse(model.oversight.isActive("claude-code"))

        model.applyHarnessResult(result([verdict("claude-code", .verifiedByPublisher), verdict("opencode", .unverified)]))
        await settle()
        XCTAssertEqual(factory.made.count, 1)
        XCTAssertTrue(model.oversight.isActive("claude-code"))
        let home = FileManager.default.homeDirectoryForCurrentUser
        XCTAssertEqual(factory.made.first?.paths, [home.appendingPathComponent(".claude.json").path,
                                                   "/Library/Application Support/ClaudeCode/managed-settings.json",
                                                   home.appendingPathComponent(".claude/settings.json").path])
        XCTAssertEqual(factory.made.first?.started, true)

        model.oversight.set("claude-code", on: false)
        XCTAssertEqual(factory.made.first?.stopped, true, "off: behaves as before, nothing watched")

        model.oversight.set("claude-code", on: true)
        XCTAssertEqual(factory.made.count, 2)
        model.applyHarnessResult(result([]))
        await settle()
        XCTAssertEqual(factory.made.last?.stopped, true, "no longer found: watcher stops")
    }

    func testWatchedChangeTriggersOneCoalescedReading() async throws {
        let factory = FakeWatchers()
        let reads = ReadCounter()
        let model = AppModel(journalDirectory: directory(), defaults: scratchDefaults(), automaticMonitoring: false,
                             readRouting: { reads.routing(); return RoutingSnapshot(harnessRoutes: [:], servers: ServerScan(listeners: [], someUnreadable: false), modelFolders: [], takenAt: Date()) },
                             readAccounts: { reads.accounts(); return AccountSnapshot(harnesses: [:], takenAt: Date()) },
                             makeOversightWatcher: factory.make)
        model.oversight.readingsDebouncer = fast
        model.oversight.integrityDebouncer = ChangeDebouncer(quiet: 60, maxDelay: 60, minInterval: 60)
        model.applyHarnessResult(result([verdict("claude-code", .verifiedByPublisher)]))
        await settle()
        model.oversight.set("claude-code", on: true)
        try await waitUntil { reads.accountReads == 1 }
        XCTAssertEqual(reads.accountReads, 1, "turning oversight on takes one reading at once")

        let watcher = try XCTUnwrap(factory.made.last)
        let path = try XCTUnwrap(watcher.paths.first)
        for _ in 0..<5 { watcher.fire(path) }
        try await waitUntil { reads.accountReads == 2 }
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(reads.accountReads, 2, "a burst of changes makes one reading")
        XCTAssertEqual(reads.routingReads, 2)
        XCTAssertNotNil(model.oversight.lastChange["claude-code"])
    }

    func testIntegrityRecheckOnlyForBaselineSourcesAndRateLimited() async throws {
        let factory = FakeWatchers()
        let controller = OversightController(defaults: scratchDefaults(), catalogue: HarnessPresentation.catalogue,
                                             home: URL(fileURLWithPath: "/Users/someone"), makeWatcher: factory.make)
        controller.readingsDebouncer = fast
        controller.integrityDebouncer = ChangeDebouncer(quiet: 0.05, maxDelay: 0.2, minInterval: 600)
        var integrity = 0
        controller.onIntegrityDue = { integrity += 1; return true }
        controller.updateFound(["claude-code"])
        controller.set("claude-code", on: true)
        let watcher = try XCTUnwrap(factory.made.last)

        watcher.fire("/Library/Application Support/ClaudeCode/managed-settings.json")
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(integrity, 0, "a route-only file doesn't trigger a harness check")

        watcher.fire("/Users/someone/.claude/settings.json")
        try await waitUntil { integrity == 1 }
        watcher.fire("/Users/someone/.claude.json")
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(integrity, 1, "at most once per minimum interval")
        controller.stopAll()
    }

    /// After `stopAll` (quitting), a late change callback, a new check result or a toggle starts nothing until `resume`.
    func testStopAllHoldsUntilResume() async throws {
        let factory = FakeWatchers()
        let controller = OversightController(defaults: scratchDefaults(), catalogue: HarnessPresentation.catalogue,
                                             home: URL(fileURLWithPath: "/Users/someone"), makeWatcher: factory.make)
        controller.readingsDebouncer = fast
        var readings = 0
        controller.onReadingsDue = { readings += 1 }
        controller.updateFound(["claude-code"])
        controller.set("claude-code", on: true)
        XCTAssertEqual(factory.made.count, 1)
        let watcher = try XCTUnwrap(factory.made.last)
        try await waitUntil { readings == 1 }

        controller.stopAll()
        XCTAssertTrue(watcher.stopped)
        watcher.fire("/Users/someone/.claude/settings.json")
        controller.updateFound([])
        controller.updateFound(["claude-code"])
        controller.set("claude-code", on: true)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(factory.made.count, 1, "no watcher is made while stopped")
        XCTAssertEqual(readings, 1, "no reading is queued while stopped")
        XCTAssertFalse(controller.isDraining)

        controller.resume()
        XCTAssertEqual(factory.made.count, 2, "resuming watches again")
        controller.stopAll()
    }

    /// R17 (eng review 2026-11-29, D28): ~/.claude.json, which Claude Code rewrites for account state and history,
    /// triggers a harness check only when its hooks or MCP entries change; settings.json still does on any change.
    func testClaudeJSONRewritesWithoutHookOrMCPChangesRunNoCheck() async throws {
        let home = directory()
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".claude"), withIntermediateDirectories: true)
        let claudeJSON = home.appendingPathComponent(".claude.json").path
        let settings = home.appendingPathComponent(".claude/settings.json").path
        func put(_ text: String) throws { try Data(text.utf8).write(to: URL(fileURLWithPath: claudeJSON)) }
        let factory = FakeWatchers()
        let controller = OversightController(defaults: scratchDefaults(), catalogue: HarnessPresentation.catalogue, home: home,
                                             makeWatcher: factory.make)
        controller.readingsDebouncer = fast
        controller.integrityDebouncer = ChangeDebouncer(quiet: 0.05, maxDelay: 0.2, minInterval: 0)
        var integrity = 0
        controller.onIntegrityDue = { integrity += 1; return true }
        controller.updateFound(["claude-code"])
        controller.set("claude-code", on: true)
        let watcher = try XCTUnwrap(factory.made.last)

        try put(#"{"numStartups": 1, "mcpServers": {"a": {"command": "a"}}}"#)
        watcher.fire(claudeJSON)
        try await waitUntil { integrity == 1 }
        try put(#"{"numStartups": 2, "mcpServers": {"a": {"command": "a"}}}"#)
        watcher.fire(claudeJSON)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(integrity, 1, "a rewrite with the same hooks and MCP entries runs no check")
        try put(#"{"numStartups": 2, "mcpServers": {"a": {"command": "b"}}}"#)
        watcher.fire(claudeJSON)
        try await waitUntil { integrity == 2 }
        watcher.fire(settings)
        try await waitUntil { integrity == 3 }
        controller.stopAll()
    }

    /// Two reads of ~/.claude.json finishing in reverse order: the older one is dropped, so the gate keeps the newer
    /// content and a later edit back to the older content still runs a check.
    func testAnOlderDigestReadFinishingLastIsDropped() async throws {
        let home = URL(fileURLWithPath: "/Users/someone")
        let claudeJSON = home.appendingPathComponent(".claude.json").path
        let factory = FakeWatchers()
        let controller = OversightController(defaults: scratchDefaults(), catalogue: HarnessPresentation.catalogue, home: home,
                                             makeWatcher: factory.make)
        controller.readingsDebouncer = fast
        controller.integrityDebouncer = ChangeDebouncer(quiet: 0.05, maxDelay: 0.2, minInterval: 0)
        let reads = EventTally()
        controller.readDigest = { _ in
            switch reads.next() {
            case 1: try? await Task.sleep(for: .milliseconds(400)); return "A"  // the first read is slow
            case 2: return "B"
            default: return "A"
            }
        }
        var integrity = 0
        controller.onIntegrityDue = { integrity += 1; return true }
        controller.updateFound(["claude-code"])
        controller.set("claude-code", on: true)
        let watcher = try XCTUnwrap(factory.made.last)

        watcher.fire(claudeJSON)
        try await waitUntil { reads.count == 1 }
        watcher.fire(claudeJSON)
        try await waitUntil { integrity == 1 }
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(integrity, 1, "the superseded read doesn't count")
        watcher.fire(claudeJSON)
        try await waitUntil { integrity == 2 }
        controller.stopAll()
    }

    /// Turning Oversee off drops a queued ~/.claude.json check; turned on again, the same content still runs one.
    func testReenablingCountsTheSameClaudeJSONContentAgain() async throws {
        let home = URL(fileURLWithPath: "/Users/someone")
        let claudeJSON = home.appendingPathComponent(".claude.json").path
        let factory = FakeWatchers()
        let controller = OversightController(defaults: scratchDefaults(), catalogue: HarnessPresentation.catalogue, home: home,
                                             makeWatcher: factory.make)
        controller.readingsDebouncer = fast
        controller.integrityDebouncer = ChangeDebouncer(quiet: 0.3, maxDelay: 1, minInterval: 0)
        controller.readDigest = { _ in "A" }
        var integrity = 0
        controller.onIntegrityDue = { integrity += 1; return true }
        controller.updateFound(["claude-code"])
        controller.set("claude-code", on: true)
        try XCTUnwrap(factory.made.last).fire(claudeJSON)
        try await Task.sleep(for: .milliseconds(100))
        controller.set("claude-code", on: false)  // before the check comes due: it is dropped
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(integrity, 0)
        controller.set("claude-code", on: true)
        try XCTUnwrap(factory.made.last).fire(claudeJSON)
        try await waitUntil { integrity == 1 }
        controller.stopAll()
    }

    /// R13 (eng review 2026-11-29, D27): a re-check that comes due while a check is running stays pending and runs
    /// once after that check ends.
    func testAChangeDuringARunningCheckRunsOneCheckAfterIt() async throws {
        let factory = FakeWatchers()
        let controller = OversightController(defaults: scratchDefaults(), catalogue: HarnessPresentation.catalogue,
                                             home: URL(fileURLWithPath: "/Users/someone"), makeWatcher: factory.make)
        controller.readingsDebouncer = fast
        controller.integrityDebouncer = ChangeDebouncer(quiet: 0.05, maxDelay: 0.2, minInterval: 0)
        controller.integrityRetryDelay = .milliseconds(20)
        var checking = true, attempts = 0, started = 0
        controller.onIntegrityDue = {
            attempts += 1
            guard !checking else { return false }  // checkHarnesses returns early while a check runs
            started += 1
            return true
        }
        controller.updateFound(["claude-code"])
        controller.set("claude-code", on: true)
        let watcher = try XCTUnwrap(factory.made.last)

        watcher.fire("/Users/someone/.claude/settings.json")
        try await waitUntil { attempts >= 2 }
        XCTAssertEqual(started, 0)
        XCTAssertTrue(controller.isDraining, "still pending while the other check runs")
        checking = false
        try await waitUntil { started == 1 }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(started, 1, "exactly one check after the running one ends")
        XCTAssertFalse(controller.isDraining)
    }

    /// Two agents, each with one watched file that is also a hooks/MCP source.
    private func twoAgentCatalogue() throws -> HarnessCatalogue {
        func agent(_ id: String) -> String {
            """
            {"id":"\(id)","label":"\(id.uppercased())","executables":["\(id)"],"installPlaces":[],"officialSources":[],"teamID":null,
             "extensionSources":[{"kind":"settingsHooksAndMCP","path":"~/\(id).json"}],
             "routeSettings":[{"scope":"user","path":"~/\(id).json","keyPath":"env.URL"}]}
            """
        }
        return try HarnessCatalogue.decode(Data("""
            {"version":1,"oneOffRunnerRoots":[],"harnesses":[\(agent("a")),\(agent("b"))]}
            """.utf8))
    }

    private func twoAgentController(_ factory: FakeWatchers) throws -> OversightController {
        let controller = OversightController(defaults: scratchDefaults(), catalogue: try twoAgentCatalogue(),
                                             home: URL(fileURLWithPath: "/Users/someone"), makeWatcher: factory.make)
        controller.readingsDebouncer = fast
        controller.integrityDebouncer = ChangeDebouncer(quiet: 0.05, maxDelay: 0.2, minInterval: 0)
        controller.updateFound(["a", "b"])
        controller.set("a", on: true); controller.set("b", on: true)
        return controller
    }

    /// R4 (eng review 2026-11-29, D22): turning an agent off drops its queued re-checks.
    func testTurningAnAgentOffDropsItsQueuedChanges() async throws {
        let factory = FakeWatchers()
        let controller = try twoAgentController(factory)
        var readings = 0, integrity = 0
        controller.onReadingsDue = { readings += 1 }
        controller.onIntegrityDue = { integrity += 1; return true }
        let a = try XCTUnwrap(factory.made.first { $0.paths == ["/Users/someone/a.json"] })

        a.fire("/Users/someone/a.json")
        try await waitUntil { controller.isDraining }
        controller.set("a", on: false)
        XCTAssertFalse(controller.isDraining, "nothing else is pending, so both drains end at once")
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(readings, 0, "no reading for an agent turned off")
        XCTAssertEqual(integrity, 0, "and no harness check")
    }

    func testAnotherAgentsQueuedChangeStillFires() async throws {
        let factory = FakeWatchers()
        let controller = try twoAgentController(factory)
        var readings = 0
        controller.onReadingsDue = { readings += 1 }
        controller.onIntegrityDue = { true }
        let a = try XCTUnwrap(factory.made.first { $0.paths == ["/Users/someone/a.json"] })
        let b = try XCTUnwrap(factory.made.first { $0.paths == ["/Users/someone/b.json"] })

        a.fire("/Users/someone/a.json"); b.fire("/Users/someone/b.json")
        try await waitUntil { controller.isDraining }
        controller.set("a", on: false)
        try await waitUntil { readings == 1 }
        controller.stopAll()
        XCTAssertFalse(controller.isDraining)
    }

    /// Codex review of 0.8.1: a harness check already running isn't cancelled when Oversee is turned on or off for an
    /// agent (the drain's pending set is empty while its check runs). Quitting still cancels it.
    func testTogglingOversightDoesNotCancelACheckAlreadyRunning() async throws {
        let factory = FakeWatchers()
        let controller = try twoAgentController(factory)
        var started = 0, cancelled: [Bool] = []
        controller.onIntegrityDue = {
            started += 1
            do { try await Task.sleep(for: .milliseconds(300)); cancelled.append(false) } catch { cancelled.append(true) }
            return true
        }
        let a = try XCTUnwrap(factory.made.first { $0.paths == ["/Users/someone/a.json"] })
        a.fire("/Users/someone/a.json")
        try await waitUntil { started == 1 }
        controller.set("b", on: false)
        try await waitUntil { cancelled.count == 1 }
        XCTAssertEqual(cancelled, [false], "the running check finishes")
        try await waitUntil { !controller.isDraining }

        a.fire("/Users/someone/a.json")
        try await waitUntil { started == 2 }
        controller.stopAll()
        try await waitUntil { cancelled.count == 2 }
        XCTAssertEqual(cancelled.last, true, "quitting cancels it")
    }

    func testTurningEveryAgentOffCancelsBothDrains() async throws {
        let factory = FakeWatchers()
        let controller = try twoAgentController(factory)
        var fired = 0
        controller.onReadingsDue = { fired += 1 }
        controller.onIntegrityDue = { fired += 1; return true }
        // Long enough that a slow runner can't fire the drains between noting the changes and turning both agents off.
        controller.readingsDebouncer = ChangeDebouncer(quiet: 2, maxDelay: 4, minInterval: 0)
        controller.integrityDebouncer = ChangeDebouncer(quiet: 2, maxDelay: 4, minInterval: 0)
        for watcher in factory.made { watcher.fire(watcher.paths[0]) }
        try await waitUntil { controller.isDraining }
        controller.set("a", on: false); controller.set("b", on: false)
        XCTAssertFalse(controller.isDraining)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(fired, 0)
    }

    /// R14 (eng review 2026-11-29): the caption follows the watcher's state, for example right after an atomic
    /// replace leaves the path briefly without a file.
    func testCaptionFollowsTheWatchersState() async throws {
        let factory = FakeWatchers()
        let controller = OversightController(defaults: scratchDefaults(), catalogue: HarnessPresentation.catalogue,
                                             home: URL(fileURLWithPath: "/Users/someone"), makeWatcher: factory.make)
        controller.updateFound(["claude-code"])
        controller.set("claude-code", on: true)
        let watcher = try XCTUnwrap(factory.made.last)
        XCTAssertEqual(AgentAppsPresentation.watchCaption(controller.watchStates("claude-code")), "Watching 3 files for changes")

        let revision = controller.watchRevision
        watcher.setState("/Users/someone/.claude.json", .waitingForFile)
        try await waitUntil { controller.watchRevision > revision }
        XCTAssertEqual(AgentAppsPresentation.watchCaption(controller.watchStates("claude-code")),
                       "Watching 2 files for changes · 1 not there yet")
        controller.stopAll()
    }

    func testNoLiveWatcherInAnIsolatedModel() {
        let model = AppModel(journalDirectory: directory(), defaults: scratchDefaults(), automaticMonitoring: false)
        XCTAssertFalse(model.oversight.watchesFiles)
    }

    // MARK: Helpers

    private func settle() async { for _ in 0..<5 { await Task.yield() } }

    private func waitUntil(timeout: TimeInterval = 3, _ condition: @MainActor () -> Bool) async throws {
        let end = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < end else { XCTFail("timed out"); return }
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}

/// Records each watcher the controller asks for and lets a test fire a change.
final class FakeWatcher: StateWatching, @unchecked Sendable {
    let paths: [String]
    private let onChange: @Sendable (String) -> Void
    private let onStates: @Sendable () -> Void
    private(set) var started = false
    private(set) var stopped = false
    private var current: [String: WatchState]
    init(paths: [String], onChange: @escaping @Sendable (String) -> Void, onStates: @escaping @Sendable () -> Void) {
        self.paths = paths; self.onChange = onChange; self.onStates = onStates
        current = Dictionary(uniqueKeysWithValues: paths.map { ($0, .watching) })
    }
    func start() { started = true }
    func stop() { stopped = true }
    var states: [String: WatchState] { current }
    func fire(_ path: String) { onChange(path) }
    func setState(_ path: String, _ state: WatchState) { current[path] = state; onStates() }
}

final class FakeWatchers: @unchecked Sendable {
    private(set) var made: [FakeWatcher] = []
    var make: OversightController.MakeWatcher {
        { [self] paths, onChange, onStates in
            let watcher = FakeWatcher(paths: paths, onChange: onChange, onStates: onStates)
            made.append(watcher)
            return watcher
        }
    }
}

private final class EventTally: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    func next() -> Int { lock.lock(); defer { lock.unlock() }; n += 1; return n }
    var count: Int { lock.lock(); defer { lock.unlock() }; return n }
}

private final class ReadCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var r = 0, a = 0
    func routing() { lock.lock(); r += 1; lock.unlock() }
    func accounts() { lock.lock(); a += 1; lock.unlock() }
    var routingReads: Int { lock.lock(); defer { lock.unlock() }; return r }
    var accountReads: Int { lock.lock(); defer { lock.unlock() }; return a }
}
