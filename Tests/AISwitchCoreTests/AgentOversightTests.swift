import XCTest
@testable import AISwitchCore

/// Apps screen, Core part (docs/superpowers/specs/2026-11-29-apps-integrations-oversight.md).
final class AgentOversightTests: XCTestCase {
    private func catalogue(commands: String) throws -> HarnessCatalogue {
        let json = """
        {"version":1,"oneOffRunnerRoots":[],"harnesses":[{"id":"x","label":"X","executables":["x"],"installPlaces":[],
         "officialSources":[],"teamID":null,"extensionSources":[],"commands":\(commands)}]}
        """
        return try HarnessCatalogue.decode(Data(json.utf8))
    }

    // MARK: Catalogue commands

    func testCommandsParseWithSourceAndKind() throws {
        let entry = try catalogue(commands: """
        [{"id":"launch","label":"Launch with Ollama","command":"ollama launch x","kind":"shell","purpose":"Starts X against Ollama.",
          "requiresServer":"ollama","sourceURL":"https://docs.example.com/quickstart","sourceRead":"2026-11-22"}]
        """).harnesses[0]
        let command = try XCTUnwrap(entry.commands?.first)
        XCTAssertEqual(command.kind, .shell)
        XCTAssertEqual(command.requiresServer, "ollama")
        XCTAssertEqual(entry.sourcedCommands.map(\.id), ["launch"])
    }

    func testEntryWithoutCommandsDecodes() throws {
        let json = #"{"version":1,"oneOffRunnerRoots":[],"harnesses":[{"id":"x","label":"X","executables":["x"],"installPlaces":[],"officialSources":[],"teamID":null,"extensionSources":[]}]}"#
        let entry = try HarnessCatalogue.decode(Data(json.utf8)).harnesses[0]
        XCTAssertNil(entry.commands)
        XCTAssertEqual(entry.sourcedCommands, [])
    }

    func testUnsourcedAndUnsafeCommandsAreHidden() throws {
        let entry = try catalogue(commands: """
        [{"id":"none","label":"A","command":"a","kind":"shell","purpose":"p","requiresServer":null,"sourceURL":null,"sourceRead":null},
         {"id":"http","label":"B","command":"b","kind":"shell","purpose":"p","requiresServer":null,"sourceURL":"http://example.com/b","sourceRead":"2026-11-22"},
         {"id":"nohost","label":"C","command":"c","kind":"shell","purpose":"p","requiresServer":null,"sourceURL":"https:///c","sourceRead":"2026-11-22"},
         {"id":"empty","label":"D","command":"  ","kind":"shell","purpose":"p","requiresServer":null,"sourceURL":"https://example.com/d","sourceRead":"2026-11-22"},
         {"id":"lines","label":"E","command":"e\\nrm -rf ~","kind":"shell","purpose":"p","requiresServer":null,"sourceURL":"https://example.com/e","sourceRead":"2026-11-22"},
         {"id":"blank","label":"F","command":"f","kind":"inAgent","purpose":"p","requiresServer":null,"sourceURL":"","sourceRead":null},
         {"id":"ok","label":"G","command":"/usage","kind":"inAgent","purpose":"p","requiresServer":null,"sourceURL":"https://example.com/g","sourceRead":"2026-11-22"}]
        """).harnesses[0]
        XCTAssertEqual(entry.commands?.count, 7)
        XCTAssertEqual(entry.sourcedCommands.map(\.id), ["ok"])
    }

    func testBundledCatalogueShowsOnlySourcedCommands() throws {
        let catalogue = try HarnessCatalogue.bundled()
        for entry in catalogue.harnesses {
            for command in entry.sourcedCommands {
                XCTAssertTrue(command.sourceURL?.hasPrefix("https://") ?? false, "\(entry.id): \(command.id)")
                XCTAssertNotNil(command.sourceRead, "\(entry.id): \(command.id) needs the date its source was read")
                if let server = command.requiresServer {
                    XCTAssertTrue((catalogue.localServers ?? []).contains { $0.id == server }, "\(entry.id): \(server)")
                }
            }
        }
        let claude = try XCTUnwrap(catalogue.harnesses.first { $0.id == "claude-code" })
        XCTAssertEqual(claude.sourcedCommands.map(\.command), ["ollama launch claude"])
        // Candidates without a checked source stay hidden.
        XCTAssertTrue(claude.commands?.contains { $0.command == "/usage" && !$0.isSourced } ?? false)
    }

    // MARK: Watch plan

    func testWatchPathsAreOnlyCataloguedStateFiles() throws {
        let catalogue = try HarnessCatalogue.bundled()
        let home = URL(fileURLWithPath: "/Users/someone")
        let claude = try XCTUnwrap(catalogue.harnesses.first { $0.id == "claude-code" })
        let paths = OversightWatchPlan.paths(for: claude, home: home)
        XCTAssertEqual(paths, ["/Users/someone/.claude.json",
                               "/Library/Application Support/ClaudeCode/managed-settings.json",
                               "/Users/someone/.claude/settings.json"])
        XCTAssertTrue(OversightWatchPlan.affectsIntegrity(path: "/Users/someone/.claude/settings.json", entry: claude, home: home))
        XCTAssertFalse(OversightWatchPlan.affectsIntegrity(
            path: "/Library/Application Support/ClaudeCode/managed-settings.json", entry: claude, home: home))
        // Nothing else: no credential file, no extension folder.
        for entry in catalogue.harnesses {
            for path in OversightWatchPlan.paths(for: entry, home: home) {
                XCTAssertFalse(path.contains("auth") || path.contains("credential") || path.contains(".credentials"), path)
            }
        }
        let codex = try XCTUnwrap(catalogue.harnesses.first { $0.id == "codex-cli" })
        XCTAssertEqual(OversightWatchPlan.paths(for: codex, home: home), [])
    }

    // MARK: Debounce

    func testDebouncerWaitsForQuiet() {
        var debouncer = ChangeDebouncer(quiet: 2, maxDelay: 10, minInterval: 0)
        let t0 = Date(timeIntervalSince1970: 1_000)
        XCTAssertNil(debouncer.dueDate)
        debouncer.note(t0)
        XCTAssertEqual(debouncer.dueDate, t0.addingTimeInterval(2))
        debouncer.note(t0.addingTimeInterval(1))
        XCTAssertEqual(debouncer.dueDate, t0.addingTimeInterval(3))
        XCTAssertFalse(debouncer.fireIfDue(t0.addingTimeInterval(2.5)))
        XCTAssertTrue(debouncer.fireIfDue(t0.addingTimeInterval(3)))
        XCTAssertNil(debouncer.dueDate)
        XCTAssertFalse(debouncer.fireIfDue(t0.addingTimeInterval(100)), "nothing pending")
    }

    func testDebouncerFiresUnderConstantChurnAtTheCap() {
        var debouncer = ChangeDebouncer(quiet: 2, maxDelay: 10, minInterval: 0)
        let t0 = Date(timeIntervalSince1970: 1_000)
        for second in stride(from: 0.0, through: 9.5, by: 0.5) { debouncer.note(t0.addingTimeInterval(second)) }
        XCTAssertEqual(debouncer.dueDate, t0.addingTimeInterval(10))
        XCTAssertTrue(debouncer.fireIfDue(t0.addingTimeInterval(10)))
    }

    func testDebouncerRespectsMinimumInterval() {
        var debouncer = ChangeDebouncer(quiet: 1, maxDelay: 5, minInterval: 60)
        let t0 = Date(timeIntervalSince1970: 1_000)
        debouncer.note(t0)
        XCTAssertTrue(debouncer.fireIfDue(t0.addingTimeInterval(1)))
        debouncer.note(t0.addingTimeInterval(2))
        XCTAssertEqual(debouncer.dueDate, t0.addingTimeInterval(61))
        XCTAssertFalse(debouncer.fireIfDue(t0.addingTimeInterval(10)))
        XCTAssertTrue(debouncer.fireIfDue(t0.addingTimeInterval(61)))
    }

    func testDebouncerResetDropsPending() {
        var debouncer = ChangeDebouncer(quiet: 1, maxDelay: 5, minInterval: 0)
        debouncer.note(Date(timeIntervalSince1970: 1))
        debouncer.reset()
        XCTAssertNil(debouncer.dueDate)
    }

    // MARK: Oversight choices

    func testChoicesDropUnknownIDsAndEncodeSorted() {
        var choices = OversightChoices(stored: ["b", "zzz", "a"], known: ["a", "b", "c"])
        XCTAssertEqual(choices.overseen, ["a", "b"])
        choices.set("c", on: true)
        choices.set("a", on: false)
        choices.set("nope", on: true)
        XCTAssertEqual(choices.encoded, ["b", "c"])
        XCTAssertEqual(OversightChoices(stored: nil, known: ["a"]).overseen, [], "off by default")
    }

    // MARK: ~/.claude.json digest gate (eng review R17/D28)

    func testClaudeJSONCountsOnlyWhenItsHooksOrMCPEntriesChange() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("gate-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent(".claude.json").path
        func put(_ text: String) throws { try Data(text.utf8).write(to: URL(fileURLWithPath: path)) }
        var gate = IntegrityDigestGate()
        func counts() -> Bool { gate.counts(path: path, digest: IntegrityDigestGate.digest(path: path)) }

        try put(#"{"numStartups": 1, "mcpServers": {"a": {"command": "a"}}}"#)
        XCTAssertTrue(counts(), "the first change after launch counts and sets the comparison point")
        try put(#"{"numStartups": 2, "history": ["x"], "mcpServers": {"a": {"command": "a"}}}"#)
        XCTAssertFalse(counts(), "account state and history alone don't count")
        try put(#"{"numStartups": 2, "mcpServers": {"a": {"command": "b"}}}"#)
        XCTAssertTrue(counts(), "a user-scope MCP server changed")
        try put(#"{"numStartups": 3, "mcpServers": {"a": {"command": "b"}}, "projects": {"/p": {"mcpServers": {"p": {"url": "u"}}}}}"#)
        XCTAssertTrue(counts(), "a project's MCP servers changed")
        try put(#"{"numStartups": 4, "mcpServers": {"a": {"command": "b"}}, "projects": {"/p": {"lastCost": 1, "mcpServers": {"p": {"url": "u"}}}}}"#)
        XCTAssertFalse(counts(), "other project keys don't count")
        try put(#"{"numStartups": 4, "hooks": {"Stop": []}, "mcpServers": {"a": {"command": "b"}}, "projects": {"/p": {"mcpServers": {"p": {"url": "u"}}}}}"#)
        XCTAssertTrue(counts(), "hooks changed")
        try put("{ not json")
        XCTAssertTrue(counts(), "a file that can't be parsed counts")
        try FileManager.default.removeItem(atPath: path)
        XCTAssertTrue(counts(), "a file that can't be read counts")
        try put(#"{"numStartups": 4, "hooks": {"Stop": []}, "mcpServers": {"a": {"command": "b"}}, "projects": {"/p": {"mcpServers": {"p": {"url": "u"}}}}}"#)
        XCTAssertTrue(counts(), "content restored after an unreadable read counts, though it matches the last counted digest")
        XCTAssertTrue(IntegrityDigestGate.isGated(path: path, home: folder))
        XCTAssertFalse(IntegrityDigestGate.isGated(path: folder.appendingPathComponent(".claude/settings.json").path, home: folder))
    }

    // MARK: Live watcher

    func testLiveWatcherReportsWriteAndAtomicReplace() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("oversight-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("state.json")
        try Data("{}".utf8).write(to: file)

        let seen = EventCounter()
        let watcher = StateFileWatcher(paths: [file.path]) { _ in seen.increment() }
        watcher.start()
        defer { watcher.stop() }
        XCTAssertEqual(watcher.states[file.path], .watching)

        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd(); try handle.write(contentsOf: Data(" ".utf8)); try handle.close()
        XCTAssertTrue(seen.wait(atLeast: 1, timeout: 5), "in-place write")

        let before = seen.value
        try Data(#"{"a":1}"#.utf8).write(to: file, options: .atomic)
        XCTAssertTrue(seen.wait(atLeast: before + 1, timeout: 5), "atomic replace")

        // After an atomic replace the watcher re-arms on the new file.
        let rearmed = Date().addingTimeInterval(5)
        while watcher.states[file.path] != .watching, Date() < rearmed { Thread.sleep(forTimeInterval: 0.05) }
        let afterReplace = seen.value
        let again = try FileHandle(forWritingTo: file)
        try again.seekToEnd(); try again.write(contentsOf: Data(" ".utf8)); try again.close()
        XCTAssertTrue(seen.wait(atLeast: afterReplace + 1, timeout: 5), "write after re-arm")
    }

    func testLiveWatcherWaitsForMissingFileAndRefusesSymlinks() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("oversight-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let missing = folder.appendingPathComponent("later.json")
        let target = folder.appendingPathComponent("target.json")
        try Data("{}".utf8).write(to: target)
        let link = folder.appendingPathComponent("link.json")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

        let seen = EventCounter()
        let watcher = StateFileWatcher(paths: [missing.path, link.path]) { _ in seen.increment() }
        watcher.start()
        defer { watcher.stop() }
        XCTAssertEqual(watcher.states[missing.path], .waitingForFile)
        XCTAssertEqual(watcher.states[link.path], .notWatchable)

        try Data("{}".utf8).write(to: missing)
        XCTAssertTrue(seen.wait(atLeast: 1, timeout: 5), "file appeared")
    }

    func testWatcherNeverBlocksOnAFIFO() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("oversight-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let fifo = folder.appendingPathComponent("state.json").path
        XCTAssertEqual(mkfifo(fifo, 0o600), 0)

        let watcher = StateFileWatcher(paths: [fifo]) { _ in }
        let started = expectation(description: "start returns")
        DispatchQueue.global().async { watcher.start(); started.fulfill() }
        if XCTWaiter().wait(for: [started], timeout: 2) != .completed {
            // Release a blocked open so the test run can finish, then fail.
            let writer = open(fifo, O_WRONLY | O_NONBLOCK)
            if writer >= 0 { close(writer) }
            XCTFail("Opening a FIFO with no writer blocked the watcher")
            return
        }
        defer { watcher.stop() }
        XCTAssertEqual(watcher.states[fifo], .notWatchable, "A FIFO is not a regular file")
    }

    /// R10 (eng review 2026-11-29): the folder fallback survives the folder being removed and made again, and a
    /// missing folder is watched through its nearest existing ancestor, never above the ceiling (the home folder).
    func testWatcherSurvivesItsFolderBeingRemovedAndRecreated() throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("oversight-\(UUID().uuidString)")
        let folder = root.appendingPathComponent(".tool")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = folder.appendingPathComponent("state.json")
        let seen = EventCounter()
        let watcher = StateFileWatcher(paths: [file.path], ceiling: root.path) { _ in seen.increment() }
        watcher.start()
        defer { watcher.stop() }
        XCTAssertEqual(watcher.states[file.path], .waitingForFile)

        try FileManager.default.removeItem(at: folder)
        Thread.sleep(forTimeInterval: 0.6)  // past the first re-arm, while the folder is missing
        XCTAssertEqual(watcher.states[file.path], .waitingForFile, "the ancestor is watched while the folder is gone")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        Thread.sleep(forTimeInterval: 0.3)
        try Data("{}".utf8).write(to: file)
        let end = Date().addingTimeInterval(5)
        while watcher.states[file.path] != .watching, Date() < end { Thread.sleep(forTimeInterval: 0.05) }
        XCTAssertEqual(watcher.states[file.path], .watching)
        XCTAssertGreaterThanOrEqual(seen.value, 1, "the file appearing counts as a change")
    }

    /// A folder removed and made again with the file already inside, within the re-arm pause, still reports a change.
    func testFolderRecreatedWithItsFileDuringTheRearmPauseCounts() throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("oversight-\(UUID().uuidString)")
        let folder = root.appendingPathComponent(".tool")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = folder.appendingPathComponent("state.json")
        let seen = EventCounter()
        let watcher = StateFileWatcher(paths: [file.path], ceiling: root.path) { _ in seen.increment() }
        watcher.start()
        defer { watcher.stop() }
        XCTAssertEqual(watcher.states[file.path], .waitingForFile)

        // Swapped in one step: the folder-watch sees its folder go away and re-arms after a pause, by which time the
        // replacement, file included, is already there.
        let staged = root.appendingPathComponent(".tool-new")
        try FileManager.default.createDirectory(at: staged, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: staged.appendingPathComponent("state.json"))
        try FileManager.default.removeItem(at: folder)
        try FileManager.default.moveItem(at: staged, to: folder)
        let end = Date().addingTimeInterval(5)
        while (watcher.states[file.path] != .watching || seen.value == 0), Date() < end { Thread.sleep(forTimeInterval: 0.05) }
        XCTAssertEqual(watcher.states[file.path], .watching)
        XCTAssertGreaterThanOrEqual(seen.value, 1, "the file found by the re-arm counts as a change")
    }

    /// Codex review of 0.8.1: moving a watched file's folder aside sends the file no event, so the folder is watched
    /// too; edits in the replacement folder are seen.
    func testFolderMovedAsideAndReplacedKeepsBeingWatched() throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("oversight-\(UUID().uuidString)")
        let folder = root.appendingPathComponent(".tool")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = folder.appendingPathComponent("state.json")
        try Data("{}".utf8).write(to: file)
        let seen = EventCounter()
        let watcher = StateFileWatcher(paths: [file.path], ceiling: root.path) { _ in seen.increment() }
        watcher.start()
        defer { watcher.stop() }
        XCTAssertEqual(watcher.states[file.path], .watching)

        try FileManager.default.moveItem(at: folder, to: root.appendingPathComponent(".tool-old"))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: file)
        var end = Date().addingTimeInterval(5)
        while seen.value == 0, Date() < end { Thread.sleep(forTimeInterval: 0.05) }
        XCTAssertGreaterThanOrEqual(seen.value, 1, "the move is noticed and the new file found")

        let before = seen.value
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd(); try handle.write(contentsOf: Data(" ".utf8)); try handle.close()
        end = Date().addingTimeInterval(5)
        while seen.value == before, Date() < end { Thread.sleep(forTimeInterval: 0.05) }
        XCTAssertGreaterThan(seen.value, before, "an edit in the replacement folder is seen")
        XCTAssertEqual(watcher.states[file.path], .watching)
    }

    /// PR #49 review: moving the folder aside with nothing in its place is reported as a change too.
    func testFolderMovedAsideWithoutAReplacementIsAChange() throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("oversight-\(UUID().uuidString)")
        let folder = root.appendingPathComponent(".tool")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = folder.appendingPathComponent("state.json")
        try Data("{}".utf8).write(to: file)
        let seen = EventCounter()
        let watcher = StateFileWatcher(paths: [file.path], ceiling: root.path) { _ in seen.increment() }
        watcher.start()
        defer { watcher.stop() }

        try FileManager.default.moveItem(at: folder, to: root.appendingPathComponent(".tool-old"))
        let end = Date().addingTimeInterval(5)
        while (seen.value == 0 || watcher.states[file.path] != .waitingForFile), Date() < end { Thread.sleep(forTimeInterval: 0.05) }
        XCTAssertGreaterThanOrEqual(seen.value, 1, "the file's disappearance is reported")
        XCTAssertEqual(watcher.states[file.path], .waitingForFile)
    }

    func testMissingFolderOutsideTheCeilingIsNotWatched() throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("oversight-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let ceiling = root.appendingPathComponent("home").path
        let watcher = StateFileWatcher(paths: [root.appendingPathComponent("elsewhere/missing/x.json").path], ceiling: ceiling) { _ in }
        watcher.start()
        defer { watcher.stop() }
        XCTAssertEqual(watcher.states.values.first, .notWatchable, "never climbs above the ceiling")
    }

    func testWatcherIsBounded() {
        let paths = (0..<40).map { "/nonexistent-\($0)/x.json" }
        let watcher = StateFileWatcher(paths: paths) { _ in }
        XCTAssertEqual(watcher.paths.count, StateFileWatcher.maxPaths)
    }
}

/// A thread-safe event count with a polling wait.
private final class EventCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.lock(); defer { lock.unlock() }; return count }
    func increment() { lock.lock(); count += 1; lock.unlock() }
    func wait(atLeast n: Int, timeout: TimeInterval) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if value >= n { return true }
            Thread.sleep(forTimeInterval: 0.02)
        }
        return value >= n
    }
}
