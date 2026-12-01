import Darwin
import XCTest
@testable import AISwitchCore

private struct Sockets: SocketSource {
    var sockets: [ListeningSocket] = []
    func listeners(processNames: Set<String>) -> SocketListing {
        SocketListing(sockets: sockets.filter { processNames.contains($0.processName) }, someUnreadable: false)
    }
}

/// Routing control R3 (docs/superpowers/specs/2026-11-29-routing-control-and-servers.md): one recorded,
/// restorable edit of one key, on temporary directories only.
final class RouteEditTests: XCTestCase {
    private var folder: URL!
    private var path: String { folder.appendingPathComponent("settings.json").path }
    private let key = "env.ANTHROPIC_BASE_URL"
    private let local = "http://127.0.0.1:1234"

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("route-edit-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    private func put(_ text: String, at target: String? = nil) throws {
        try Data(text.utf8).write(to: URL(fileURLWithPath: target ?? path))
    }

    /// The exact bytes as text (keeps a byte-order mark, which `String(contentsOfFile:)` drops).
    private func text() throws -> String { String(decoding: try Data(contentsOf: URL(fileURLWithPath: path)), as: UTF8.self) }

    private func object() throws -> NSDictionary {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: path))) as? NSDictionary)
    }

    /// The use-then-restore round trip the app performs.
    private func useThenRestore(_ original: String) throws -> (after: String, restored: String) {
        try put(original)
        let inspection = try RouteEditor.inspect(path: path, keyPath: key).get()
        XCTAssertEqual(RouteEditor.write(path: path, keyPath: key, expected: inspection.current, value: local,
                                         expectedCreatedDepth: .some(inspection.createdDepth)),
                       .written(createdDepth: inspection.createdDepth))
        let after = try text()
        XCTAssertEqual(RouteEditor.write(path: path, keyPath: key, expected: local, value: inspection.current,
                                         removeCreatedFrom: inspection.createdDepth).isWritten, true)
        return (after, try text())
    }

    // MARK: Edits

    func testReplacesOnlyTheValueBytes() throws {
        let original = "{\n  \"model\": \"opus\",\n  \"env\": {\n    \"ANTHROPIC_BASE_URL\": \"https://gateway.example:8443\",\n    \"TOKEN\": \"sk-secret\"\n  },\n  \"hooks\": {\"PreToolUse\": [1, 2.50, true, null]}\n}\n"
        let (after, restored) = try useThenRestore(original)
        XCTAssertEqual(after, original.replacingOccurrences(of: "https://gateway.example:8443", with: local))
        XCTAssertEqual(restored, original, "with a plainly written original value, restore gives back the same bytes")
    }

    /// R11 (eng review 2026-11-29): restore gives back the same value, not always the same bytes. The journal keeps
    /// only origins, so a value written with JSON escapes comes back in plain form; every other byte is unchanged.
    func testRestoreGivesBackTheSameValueWithEscapesNormalised() throws {
        let original = "{\"env\": {\"ANTHROPIC_BASE_URL\": \"https:\\/\\/gateway.example:8443\", \"TOKEN\": \"a\\/b\"}}"
        let (_, restored) = try useThenRestore(original)
        XCTAssertEqual(try RouteEditor.readCurrent(path: path, keyPath: key).get(), "https://gateway.example:8443", "same value")
        XCTAssertEqual(restored, "{\"env\": {\"ANTHROPIC_BASE_URL\": \"https://gateway.example:8443\", \"TOKEN\": \"a\\/b\"}}",
                       "only the edited member is normalised; the other escaped value keeps its bytes")
    }

    func testInsertsIntoExistingEnvWithItsIndentationAndRemovesExactly() throws {
        let original = "{\n  \"env\": {\n    \"TOKEN\": \"x\"\n  }\n}\n"
        let (after, restored) = try useThenRestore(original)
        XCTAssertEqual(after, "{\n  \"env\": {\n    \"ANTHROPIC_BASE_URL\": \"http://127.0.0.1:1234\",\n    \"TOKEN\": \"x\"\n  }\n}\n")
        XCTAssertEqual(restored, original)
    }

    func testCreatesEnvAndRemovesItOnRestore() throws {
        let original = "{\n  \"model\": \"opus\",\n  \"permissions\": {\"allow\": [\"Bash(ls)\"]}\n}"
        let (after, restored) = try useThenRestore(original)
        XCTAssertEqual(after, "{\n  \"env\": {\"ANTHROPIC_BASE_URL\": \"http://127.0.0.1:1234\"},\n  \"model\": \"opus\",\n  \"permissions\": {\"allow\": [\"Bash(ls)\"]}\n}")
        XCTAssertEqual(restored, original)
    }

    func testCreatedEnvIsKeptWhenSomethingElseWasAddedToIt() throws {
        try put("{\"model\": \"opus\"}")
        XCTAssertEqual(RouteEditor.write(path: path, keyPath: key, expected: nil, value: local), .written(createdDepth: 0))
        let added = try text().replacingOccurrences(of: "{\"ANTHROPIC_BASE_URL\"", with: "{\"OTHER\": \"1\", \"ANTHROPIC_BASE_URL\"")
        try put(added)
        XCTAssertTrue(RouteEditor.write(path: path, keyPath: key, expected: local, value: nil, removeCreatedFrom: 0).isWritten)
        XCTAssertEqual(try object(), ["env": ["OTHER": "1"], "model": "opus"] as NSDictionary)
    }

    func testEmptyObjectsAndCompactLayout() throws {
        try put("{}")
        XCTAssertTrue(RouteEditor.write(path: path, keyPath: key, expected: nil, value: local).isWritten)
        XCTAssertEqual(try text(), "{\"env\": {\"ANTHROPIC_BASE_URL\": \"http://127.0.0.1:1234\"}}")
        try put("{\"env\":{},\"a\":1}")
        XCTAssertTrue(RouteEditor.write(path: path, keyPath: key, expected: nil, value: local).isWritten)
        XCTAssertEqual(try text(), "{\"env\":{\"ANTHROPIC_BASE_URL\": \"http://127.0.0.1:1234\"},\"a\":1}")
        XCTAssertTrue(RouteEditor.write(path: path, keyPath: key, expected: local, value: nil, removeCreatedFrom: 1).isWritten)
        XCTAssertEqual(try text(), "{\"env\":{},\"a\":1}")
    }

    func testLastMemberRemovalTakesItsLeadingComma() throws {
        try put("{\"env\": {\"A\": \"1\", \"ANTHROPIC_BASE_URL\": \"http://localhost:11434\"}}")
        XCTAssertTrue(RouteEditor.write(path: path, keyPath: key, expected: "http://localhost:11434", value: nil).isWritten)
        XCTAssertEqual(try text(), "{\"env\": {\"A\": \"1\"}}")
    }

    func testEscapedAndUnicodeContentIsPreserved() throws {
        let original = "\u{FEFF}{\"note\": \"quote \\\" brace } bracket ] comma , \\u00e9 ✓\", \"env\": {\"K\": \"a\\\\b\"}, \"n\": -1.5e3}"
        let (after, restored) = try useThenRestore(original)
        XCTAssertTrue(after.contains("\"note\": \"quote \\\" brace } bracket ] comma , \\u00e9 ✓\""))
        XCTAssertEqual(restored, original)
    }

    func testPreservesFileMode() throws {
        try put("{}")
        chmod(path, 0o644)
        XCTAssertTrue(RouteEditor.write(path: path, keyPath: key, expected: nil, value: local).isWritten)
        var info = stat()
        XCTAssertEqual(lstat(path, &info), 0)
        XCTAssertEqual(info.st_mode & 0o777, 0o644)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["settings.json"], "no temporary file left behind")
    }

    /// Issue #45: the replaced file keeps the original's group, through the edit and the restore.
    func testKeepsTheFileGroup() throws {
        try put("{}")
        var folderInfo = stat()
        XCTAssertEqual(stat(folder.path, &folderInfo), 0)
        var groups = [gid_t](repeating: 0, count: 64)
        let count = Int(getgroups(Int32(groups.count), &groups))
        guard let other = groups.prefix(max(count, 0)).first(where: { $0 != folderInfo.st_gid }) else {
            throw XCTSkip("this account belongs to no group other than the folder's")
        }
        XCTAssertEqual(chown(path, uid_t.max, other), 0)
        chmod(path, 0o640)
        XCTAssertTrue(RouteEditor.write(path: path, keyPath: key, expected: nil, value: local).isWritten)
        var info = stat()
        XCTAssertEqual(lstat(path, &info), 0)
        XCTAssertEqual(info.st_gid, other, "the group is kept, not the folder's")
        XCTAssertEqual(info.st_mode & 0o777, 0o640)
        XCTAssertTrue(RouteEditor.write(path: path, keyPath: key, expected: local, value: nil).isWritten)
        XCTAssertEqual(lstat(path, &info), 0)
        XCTAssertEqual(info.st_gid, other, "and kept by the restore")
    }

    /// Issue #45: a group this account can't set (not a member) refuses the edit and leaves the file as it was.
    func testRefusesWhenTheGroupCantBeKept() throws {
        // A file made in /tmp takes its group (wheel) and keeps it when moved into the test folder.
        let outside = "/private/tmp/route-edit-group-\(UUID().uuidString).json"
        try put("{}", at: outside)
        defer { unlink(outside) }
        var info = stat()
        XCTAssertEqual(stat(outside, &info), 0)
        var groups = [gid_t](repeating: 0, count: 64)
        let count = Int(getgroups(Int32(groups.count), &groups))
        guard !groups.prefix(max(count, 0)).contains(info.st_gid) else { throw XCTSkip("this account belongs to /tmp's group") }
        guard rename(outside, path) == 0 else { throw XCTSkip("/tmp is on another volume, so the group can't be carried over") }
        let before = try text()
        XCTAssertEqual(RouteEditor.write(path: path, keyPath: key, expected: nil, value: local), .refused(.groupNotKept))
        XCTAssertEqual(try text(), before)
        XCTAssertEqual(lstat(path, &info), 0)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["settings.json"], "no temporary file left behind")
    }

    // MARK: Refusals (nothing written)

    func testRefusesUnsafeFiles() throws {
        XCTAssertEqual(RouteEditor.readCurrent(path: path, keyPath: key), .failure(.missing))
        XCTAssertEqual(RouteEditor.write(path: path, keyPath: key, expected: nil, value: local), .refused(.missing))
        XCTAssertFalse(FileManager.default.fileExists(atPath: path), "a missing file is never created")

        let real = folder.appendingPathComponent("real.json").path
        try put("{}", at: real)
        symlink(real, path)
        XCTAssertEqual(RouteEditor.write(path: path, keyPath: key, expected: nil, value: local), .refused(.symbolicLink))
        unlink(path)

        try put("{}")
        link(path, folder.appendingPathComponent("other.json").path)
        XCTAssertEqual(RouteEditor.write(path: path, keyPath: key, expected: nil, value: local), .refused(.hardLinked))
        unlink(folder.appendingPathComponent("other.json").path)

        XCTAssertEqual(RouteEditor.write(path: path, keyPath: key, expected: nil, value: local, uid: getuid() + 1), .refused(.folderNotPlain))

        try put("{\"pad\": \"" + String(repeating: "x", count: RouteEditor.cap) + "\"}")
        XCTAssertEqual(RouteEditor.readCurrent(path: path, keyPath: key), .failure(.tooLarge))
    }

    func testRefusesASymlinkedFolder() throws {
        let realFolder = folder.appendingPathComponent("real", isDirectory: true)
        try FileManager.default.createDirectory(at: realFolder, withIntermediateDirectories: true)
        try put("{}", at: realFolder.appendingPathComponent("settings.json").path)
        let linked = folder.appendingPathComponent("linked").path
        symlink(realFolder.path, linked)
        XCTAssertEqual(RouteEditor.readCurrent(path: linked + "/settings.json", keyPath: key), .failure(.folderNotPlain))
    }

    func testRefusesUnexpectedContentWithoutWriting() throws {
        let cases: [(String, RouteEditError)] = [
            ("{not json", .notJSON),
            ("[1, 2]", .unexpectedLayout),
            ("{\"env\": \"string\"}", .unexpectedLayout),
            ("{\"env\": {\"ANTHROPIC_BASE_URL\": 5}}", .unsupportedValue),
            ("{\"env\": {\"ANTHROPIC_BASE_URL\": null}}", .unsupportedValue),
            ("{\"env\": {\"ANTHROPIC_BASE_URL\": \"\"}}", .unsupportedValue),
            ("{\"env\": {\"ANTHROPIC_BASE_URL\": \"https://proxy.example/v1?key=abc\"}}", .unsupportedValue),
            ("{\"env\": {\"ANTHROPIC_BASE_URL\": \"https://user:pw@proxy.example\"}}", .unsupportedValue),
            ("{\"env\": {\"ANTHROPIC_BASE_URL\": \"HTTPS://Proxy.example\"}}", .unsupportedValue),
            ("{\"env\": {}, \"env\": {}}", .duplicateKey),
            ("{\"env\": {\"ANTHROPIC_BASE_URL\": \"http://a:1\", \"ANTHROPIC_BASE_URL\": \"http://b:2\"}}", .duplicateKey),
        ]
        for (content, error) in cases {
            try put(content)
            XCTAssertEqual(RouteEditor.readCurrent(path: path, keyPath: key), .failure(error), content)
            XCTAssertEqual(RouteEditor.write(path: path, keyPath: key, expected: nil, value: local), .refused(error), content)
            XCTAssertEqual(try text(), content, "nothing written for \(content)")
        }
    }

    func testRefusesWhenTheValueOrLayoutChangedSinceTheCheck() throws {
        try put("{\"env\": {\"ANTHROPIC_BASE_URL\": \"http://localhost:11434\"}}")
        XCTAssertEqual(RouteEditor.write(path: path, keyPath: key, expected: nil, value: local), .refused(.changedSinceCheck))
        try put("{\"env\": {}}")
        XCTAssertEqual(RouteEditor.write(path: path, keyPath: key, expected: nil, value: local, expectedCreatedDepth: .some(0)),
                       .refused(.changedSinceCheck), "env appeared since the check, so the recorded layout no longer holds")
        XCTAssertEqual(try text(), "{\"env\": {}}")
    }

    /// R1 (eng review 2026-11-29, D19): the last same-file, same-bytes check runs after the temporary file is
    /// written, given its mode, flushed and closed, so a save that lands during the slow flush is caught.
    func testFinalCheckRunsAfterTheTemporaryFileIsComplete() throws {
        try put("{\"model\": \"opus\"}")
        chmod(path, 0o644)
        var seen: (bytes: Data, mode: mode_t, open: Bool)?
        let outcome = RouteEditor.write(path: path, keyPath: key, expected: nil, value: local, beforeFinalCheck: { temporary in
            var info = stat()
            if lstat(temporary.path, &info) == 0, let bytes = try? Data(contentsOf: temporary) {
                seen = (bytes, info.st_mode & 0o777, Self.openFiles().contains(temporary.resolvingSymlinksInPath().path))
            }
        })
        XCTAssertTrue(outcome.isWritten)
        let final = try Data(contentsOf: URL(fileURLWithPath: path))
        XCTAssertEqual(seen?.bytes, final, "the temporary file already held the whole new document")
        XCTAssertEqual(seen?.mode, 0o644, "and already had the original file's permissions")
        XCTAssertEqual(seen?.open, false, "and was already flushed and closed")
    }

    /// The paths of the regular files this process has open (libproc).
    private static func openFiles() -> Set<String> {
        let pid = getpid()
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard size > 0 else { return [] }
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / MemoryLayout<proc_fdinfo>.stride)
        let used = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, size)
        var paths = Set<String>()
        for fd in fds.prefix(Int(used) / MemoryLayout<proc_fdinfo>.stride) where fd.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) {
            var info = vnode_fdinfowithpath()
            let got = proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDVNODEPATHINFO, &info, Int32(MemoryLayout<vnode_fdinfowithpath>.size))
            guard got == Int32(MemoryLayout<vnode_fdinfowithpath>.size) else { continue }
            let path = withUnsafeBytes(of: info.pvip.vip_path) { String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self) }
            paths.insert(URL(fileURLWithPath: path).resolvingSymlinksInPath().path)
        }
        return paths
    }

    func testASaveInPlaceDuringTheFlushIsKept() throws {
        try put("{\"model\": \"opus\"}")
        let theirs = "{\"model\": \"sonnet\"}"
        let outcome = RouteEditor.write(path: path, keyPath: key, expected: nil, value: local,
                                        beforeFinalCheck: { _ in try? self.put(theirs) })
        XCTAssertEqual(outcome, .refused(.changedSinceCheck))
        XCTAssertEqual(try text(), theirs, "the other program's save is what remains")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["settings.json"], "no temporary file left behind")
    }

    func testAnAtomicSaveDuringTheFlushIsKeptEvenWithTheSameBytes() throws {
        let original = "{\"model\": \"opus\"}"
        try put(original)
        let outcome = RouteEditor.write(path: path, keyPath: key, expected: nil, value: local, beforeFinalCheck: { _ in
            // Another program replaces the file by rename with identical bytes: a new inode.
            let other = self.folder.appendingPathComponent("other.json")
            try? Data(original.utf8).write(to: other)
            _ = rename(other.path, self.path)
        })
        XCTAssertEqual(outcome, .refused(.changedSinceCheck))
        XCTAssertEqual(try text(), original)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["settings.json"], "no temporary file left behind")
    }

    /// Codex review of 0.8.1: the new copy takes the mode read at the start, so a chmod during the flush must refuse
    /// the edit rather than be undone by it.
    func testAPermissionChangeDuringTheFlushIsKept() throws {
        try put("{\"model\": \"opus\"}")
        chmod(path, 0o644)
        let outcome = RouteEditor.write(path: path, keyPath: key, expected: nil, value: local,
                                        beforeFinalCheck: { _ in chmod(self.path, 0o600) })
        XCTAssertEqual(outcome, .refused(.changedSinceCheck))
        var info = stat()
        XCTAssertEqual(lstat(path, &info), 0)
        XCTAssertEqual(info.st_mode & 0o777, 0o600, "the tightened permissions stay")
        XCTAssertEqual(try text(), "{\"model\": \"opus\"}")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["settings.json"], "no temporary file left behind")
    }

    /// A condition the caller checked before its journal write is asked again right before the rename.
    func testStillAllowedRefusesBeforeTheRename() throws {
        try put("{}")
        var asked = 0
        let outcome = RouteEditor.write(path: path, keyPath: key, expected: nil, value: local,
                                        stillAllowed: { asked += 1; return .targetNotListening })
        XCTAssertEqual(outcome, .refused(.targetNotListening))
        XCTAssertEqual(asked, 1)
        XCTAssertEqual(try text(), "{}")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["settings.json"], "no temporary file left behind")
    }

    /// Codex review of 0.8.1: when the folder can't be flushed after the rename, the change may not be on disk, so a
    /// readback that matches is still uncertain, never written (a restore would otherwise be marked done).
    func testAFailedFolderFlushIsUncertain() throws {
        try put("{}")
        // Without read permission the folder can't be opened to flush it; the rename (write and search) still works.
        let outcome = RouteEditor.write(path: path, keyPath: key, expected: nil, value: local,
                                        beforeFinalCheck: { _ in chmod(self.folder.path, 0o300) })
        chmod(folder.path, 0o700)
        XCTAssertEqual(outcome, .uncertain(.notDurable))
        XCTAssertEqual(RouteEditor.readCurrent(path: path, keyPath: key), .success(local), "the file was replaced")
    }

    // R16 (eng review 2026-11-29): remaining edit and refusal gaps.

    func testCRLFLineEndingsArePreservedOnInsert() throws {
        try put("{\r\n  \"env\": {\r\n    \"X\": \"1\"\r\n  }\r\n}\r\n")
        XCTAssertTrue(RouteEditor.write(path: path, keyPath: key, expected: nil, value: local).isWritten)
        XCTAssertEqual(try text(), "{\r\n  \"env\": {\r\n    \"ANTHROPIC_BASE_URL\": \"\(local)\",\r\n    \"X\": \"1\"\r\n  }\r\n}\r\n")
    }

    func testAKeyWrittenWithUnicodeEscapesIsTheSameKey() throws {
        let original = "{\"env\": {\"ANTHROPIC_\\u0042ASE_URL\": \"https://a.example\"}}"
        try put(original)
        XCTAssertEqual(try RouteEditor.inspect(path: path, keyPath: key).get().current, "https://a.example")
        XCTAssertEqual(RouteEditor.write(path: path, keyPath: key, expected: nil, value: local), .refused(.changedSinceCheck),
                       "never adds a second spelling of the key")
        XCTAssertEqual(try text(), original)
        let (_, restored) = try useThenRestore(original)
        XCTAssertEqual(try RouteEditor.readCurrent(path: path, keyPath: key).get(), "https://a.example")
        XCTAssertEqual(try object(), ["env": ["ANTHROPIC_BASE_URL": "https://a.example"]] as NSDictionary, restored)
    }

    func testAFIFOIsRefusedWithoutBlocking() throws {
        XCTAssertEqual(mkfifo(path, 0o600), 0)
        XCTAssertEqual(RouteEditor.inspect(path: path, keyPath: key).map(\.current), .failure(.notRegularFile))
        XCTAssertEqual(RouteEditor.write(path: path, keyPath: key, expected: nil, value: local), .refused(.notRegularFile))
    }

    func testRecordableValuesAreExactOrigins() {
        XCTAssertTrue(RouteEditor.isRecordable("http://127.0.0.1:1234"))
        XCTAssertTrue(RouteEditor.isRecordable("https://api.example.com"))
        XCTAssertTrue(RouteEditor.isRecordable("http://[::1]:8080"))
        XCTAssertFalse(RouteEditor.isRecordable("https://api.example.com/"))
        XCTAssertFalse(RouteEditor.isRecordable("localhost:11434"))
        XCTAssertFalse(RouteEditor.isRecordable(" http://localhost:1"))
    }

    // MARK: Restoration decision

    func testRestorationDecision() {
        XCTAssertEqual(RouteRestoration.evaluate(original: nil, applied: local, current: .success(local)), .restore)
        XCTAssertEqual(RouteRestoration.evaluate(original: nil, applied: local, current: .success(nil)), .alreadyRestored)
        XCTAssertEqual(RouteRestoration.evaluate(original: "https://a.example", applied: local, current: .success("https://a.example")), .alreadyRestored)
        XCTAssertEqual(RouteRestoration.evaluate(original: nil, applied: local, current: .success("http://localhost:11434")), .conflict)
        XCTAssertEqual(RouteRestoration.evaluate(original: nil, applied: local, current: .failure(.unsupportedValue)), .unavailable(.unsupportedValue))
    }

    // MARK: Targets and catalogue

    private func spec(_ json: String) throws -> [LocalServerSpec] {
        try JSONDecoder().decode([LocalServerSpec].self, from: Data(json.utf8))
    }

    func testTargetsAreListeningServersWithAMatchingAPI() throws {
        let servers = try spec("""
            [{"id":"ollama","label":"Ollama","processNames":["ollama"],"defaultPort":11434,"apis":["anthropic"]},
             {"id":"lmstudio","label":"LM Studio","processNames":["LM Studio"],"defaultPort":1234,"apis":["openai","anthropic"],"documentationOnly":true},
             {"id":"other","label":"Other","processNames":["other"],"defaultPort":9000,"apis":["openai"]}]
            """)
        let scan = ServerScan(listeners: [
            ServerListener(serverID: "ollama", name: "Ollama", port: 11434, scope: .loopbackOnly, family: .ipv6),
            ServerListener(serverID: "lmstudio", name: "LM Studio", port: 1234, scope: .allInterfaces, family: .ipv4),
            ServerListener(serverID: "lmstudio", name: "LM Studio", port: 1234, scope: .allInterfaces, family: .ipv6),
            ServerListener(serverID: "lmstudio", name: "LM Studio", port: 5555, scope: .specific("192.168.1.5"), family: .ipv4),
            ServerListener(serverID: "other", name: "Other", port: 9000, scope: .loopbackOnly, family: .ipv4),
        ], someUnreadable: false)
        let setting = try JSONDecoder().decode(RouteSetting.self, from: Data(#"{"scope":"user","path":"~/.claude/settings.json","keyPath":"env.ANTHROPIC_BASE_URL","api":"anthropic"}"#.utf8))
        let targets = RouteTarget.targets(for: setting, servers: servers, scan: scan)
        XCTAssertEqual(targets.map(\.url), ["http://[::1]:11434", "http://127.0.0.1:1234"])
        XCTAssertEqual(targets.map(\.documentationOnly), [false, true])

        let managed = try JSONDecoder().decode(RouteSetting.self, from: Data(#"{"scope":"managed","path":"/x.json","keyPath":"env.A","api":"anthropic"}"#.utf8))
        XCTAssertTrue(RouteTarget.targets(for: managed, servers: servers, scan: scan).isEmpty, "managed settings are never edited")
        let noAPI = try JSONDecoder().decode(RouteSetting.self, from: Data(#"{"scope":"user","path":"~/a.json","keyPath":"env.A"}"#.utf8))
        XCTAssertTrue(RouteTarget.targets(for: noAPI, servers: servers, scan: scan).isEmpty)
    }

    /// Issue #44: the URL names the loopback address the server is bound to, and the check before writing looks for
    /// that address, not just the port.
    func testTargetsUseTheBoundLoopbackAddress() throws {
        let servers = try spec(#"[{"id":"ollama","label":"Ollama","processNames":["ollama"],"defaultPort":11434,"apis":["anthropic"]}]"#)
        let setting = try JSONDecoder().decode(RouteSetting.self, from: Data(#"{"scope":"user","path":"~/.claude/settings.json","keyPath":"env.ANTHROPIC_BASE_URL","api":"anthropic"}"#.utf8))
        func url(_ sockets: [(String, AddressFamily)]) -> [String] {
            let scan = ServerScanner.scan(servers: servers, source: Sockets(sockets: sockets.enumerated().map {
                ListeningSocket(pid: Int32(10 + $0.offset), parentPID: 1, processName: "ollama", address: $0.element.0, port: 11434, family: $0.element.1)
            }))
            return RouteTarget.targets(for: setting, servers: servers, scan: scan).map(\.url)
        }
        XCTAssertEqual(url([("127.0.0.2", .ipv4)]), ["http://127.0.0.2:11434"])
        XCTAssertEqual(url([("127.0.0.10", .ipv4), ("127.0.0.9", .ipv4)]), ["http://127.0.0.9:11434"], "the lowest 127.x address, numerically")
        XCTAssertEqual(url([("127.0.0.2", .ipv4), ("127.0.0.1", .ipv4)]), ["http://127.0.0.1:11434"])
        XCTAssertEqual(url([("0.0.0.0", .ipv4)]), ["http://127.0.0.1:11434"])
        XCTAssertEqual(url([("::1", .ipv6)]), ["http://[::1]:11434"])
        XCTAssertEqual(url([("::", .ipv6)]), ["http://[::1]:11434"])
        XCTAssertEqual(url([("::1", .ipv6), ("127.0.0.3", .ipv4)]), ["http://127.0.0.3:11434"])
        XCTAssertEqual(url([("192.168.1.5", .ipv4)]), [])

        let target = RouteTarget(serverID: "ollama", serverName: "Ollama", port: 11434, url: "http://127.0.0.2:11434", documentationOnly: false)
        let moved = Sockets(sockets: [ListeningSocket(pid: 10, parentPID: 1, processName: "ollama", address: "127.0.0.3", port: 11434, family: .ipv4)])
        XCTAssertFalse(target.stillListening(servers: servers, sockets: moved), "the same port on another address isn't the target")
        let wildcard = Sockets(sockets: [ListeningSocket(pid: 10, parentPID: 1, processName: "ollama", address: "0.0.0.0", port: 11434, family: .ipv4)])
        XCTAssertEqual(target.stillListening(servers: servers, sockets: wildcard), RouteTarget.isAssigned("127.0.0.2"),
                       "all interfaces takes 127.0.0.2 only while that address is assigned (macOS routes nothing else)")
        XCTAssertTrue(RouteTarget.isAssigned("127.0.0.1"))
        let v6 = RouteTarget(serverID: "ollama", serverName: "Ollama", port: 11434, url: "http://[::1]:11434", documentationOnly: false)
        XCTAssertTrue(v6.stillListening(servers: servers, sockets: Sockets(sockets: [ListeningSocket(pid: 10, parentPID: 1, processName: "ollama", address: "::1", port: 11434, family: .ipv6)])))
        XCTAssertFalse(v6.stillListening(servers: servers, sockets: moved))
    }

    func testStillListeningUsesAFreshScan() throws {
        let servers = try spec(#"[{"id":"ollama","label":"Ollama","processNames":["ollama"],"defaultPort":11434}]"#)
        let target = RouteTarget(serverID: "ollama", serverName: "Ollama", port: 11434, url: "http://127.0.0.1:11434", documentationOnly: false)
        let up = Sockets(sockets: [ListeningSocket(pid: 10, parentPID: 1, processName: "ollama", address: "127.0.0.1", port: 11434, family: .ipv4)])
        XCTAssertTrue(target.stillListening(servers: servers, sockets: up))
        XCTAssertFalse(target.stillListening(servers: servers, sockets: Sockets()))
    }

    func testBundledCatalogueLabelsTheNewServersAsDocumentationOnly() throws {
        let catalogue = try HarnessCatalogue.bundled()
        let servers = Dictionary(uniqueKeysWithValues: (catalogue.localServers ?? []).map { ($0.id, $0) })
        XCTAssertEqual(servers["lmstudio"]?.defaultPort, 1234)
        XCTAssertEqual(servers["lmstudio"]?.documentationOnly, true)
        XCTAssertNil(servers["lmstudio"]?.modelFolder, "LM Studio's folder is shown, not read")
        XCTAssertEqual(servers["mlx-lm-server"]?.defaultPort, 8080)
        XCTAssertEqual(servers["mlx-lm-server"]?.processNames, [], "a Python program can't be matched by executable name")
        XCTAssertNil(servers["ollama"]?.documentationOnly)
        let claude = try XCTUnwrap(catalogue.harnesses.first { $0.id == "claude-code" })
        XCTAssertEqual(claude.routeSettings?.filter { $0.api != nil }.map(\.scope), [.user, ])
    }

    func testMLXDefaultPortNeverReadsNotRunning() throws {
        let servers = try spec("""
            [{"id":"mlx-lm-server","label":"mlx_lm.server","processNames":[],"defaultPort":8080},
             {"id":"lmstudio","label":"LM Studio","processNames":["LM Studio"],"defaultPort":1234}]
            """)
        let empty = ServerScan(listeners: [], someUnreadable: false)
        XCTAssertEqual(RouteReader.classify(Endpoint(scheme: "http", host: "localhost", port: 8080), servers: servers, scan: empty),
                       .localUnrecognized(port: 8080))
        XCTAssertEqual(RouteReader.classify(Endpoint(scheme: "http", host: "127.0.0.1", port: 1234), servers: servers, scan: empty),
                       .localServer(serverID: "lmstudio", name: "LM Studio", port: 1234, running: false))
    }

    func testRecordRoundTripsThroughTheJournalAndOlderRecordsStillDecode() throws {
        var record = OperationRecord(capability: RouteEditRecord.capability, title: "Claude Code endpoint")
        record.routeEdit = RouteEditRecord(harnessID: "claude-code", file: "~/.claude/settings.json", keyPath: key,
                                           original: nil, applied: local, createdDepth: 0)
        let decoded = try JSONDecoder().decode(OperationRecord.self, from: JSONEncoder().encode(record))
        XCTAssertEqual(decoded.routeEdit, record.routeEdit)
        let legacy = #"{"id":"\#(UUID().uuidString)","created":0,"capability":"siri.preference","title":"t","state":"applied","detail":"d"}"#
        XCTAssertNil(try JSONDecoder().decode(OperationRecord.self, from: Data(legacy.utf8)).routeEdit)
    }

    func testJournalOpenKeepsRouteRecordsRestorable() async throws {
        let directory = folder.appendingPathComponent("journal", isDirectory: true)
        var record = OperationRecord(capability: RouteEditRecord.capability, title: "Claude Code endpoint")
        record.routeEdit = RouteEditRecord(harnessID: "claude-code", file: "~/.claude/settings.json", keyPath: key,
                                           original: nil, applied: local, createdDepth: 0)
        do {
            let service = JournalService(directory: directory)
            _ = try await service.open()
            _ = try await service.append(record)
            _ = try await service.update(record.id, state: .applied, detail: "applied")
        }
        let reopened = JournalService(directory: directory)
        let snapshot = try await reopened.open()
        XCTAssertTrue(snapshot.canWrite, "the reopened journal owns the lock, so open's interrupted-record cleanup ran")
        XCTAssertEqual(snapshot.records.first { $0.id == record.id }?.state, .applied)
    }
}

extension RouteWriteOutcome {
    var isWritten: Bool { if case .written = self { true } else { false } }
}
