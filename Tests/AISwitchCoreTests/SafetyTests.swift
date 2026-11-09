import AISwitchCore
import CryptoKit
import Darwin
import XCTest

final class SafetyTests: XCTestCase {
    func testSizeParserRejectsNonfiniteNegativeAndOverflow() {
        for value in ["-1M", "+1M", "nanM", "infG", "1e100G", "18446744073709551616B", "", "G"] {
            XCTAssertNil(ProcessProbe.parseSize(value), value)
        }
        XCTAssertEqual(ProcessProbe.parseSize("1.5G-"), 1_610_612_736)
        XCTAssertEqual(ProcessProbe.parseTop("123\t1M\n-1 2M\n0 3M"), [123: 1_048_576])
    }

    func testAdminCommandCannotAddressProcessGroups() {
        XCTAssertNil(ProcessProbe.adminKillCommand([]))
        XCTAssertNil(ProcessProbe.adminKillCommand([0]))
        XCTAssertNil(ProcessProbe.adminKillCommand([-1, 20]))
    }

    func testReclamationRejectsStaleAndUncataloguedTargetsWithoutSignalling() {
        let stale = ProcInfo(pid: getpid(), name: "siriinferenced", feature: .siri, footprint: nil,
                             identity: ProcessIdentity(uid: getuid(), startedSeconds: 0, startedMicroseconds: 0))
        XCTAssertEqual(ProcessProbe.reclaim([stale]).first?.outcome, .stale)
        let other = ProcInfo(pid: getpid(), name: "Finder", feature: .siri, footprint: nil)
        XCTAssertTrue(ProcessProbe.reclaim([other]).isEmpty)
        XCTAssertNotNil(ProcessProbe.identity(getpid()))
    }

    func testMemoryReadingPreservesPartialAndUnavailableStates() {
        let known = ProcInfo(pid: 1, name: "Siri", feature: .siri, footprint: 1_048_576)
        let unknown = ProcInfo(pid: 2, name: "Siri", feature: .siri, footprint: nil)
        XCTAssertEqual(MemoryReading([unknown]).summary, "Unavailable")
        XCTAssertEqual(MemoryReading([known, unknown]).summary, "1 MiB measured · 1 unavailable")
        XCTAssertEqual(MemoryReading([]).summary, "No catalogued processes")
    }

    func testCommandNonzeroExitAndTimeoutAreDistinct() throws {
        let result = try CommandRunner.run("/usr/bin/false", [])
        XCTAssertNotEqual(result.status, 0)
        XCTAssertThrowsError(try CommandRunner.run("/bin/sleep", ["2"], timeout: 0.02))
    }

    func testJournalOwnershipPersistenceAndRecoveryRetention() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        var first: OperationJournal? = try OperationJournal(directory: directory)
        XCTAssertTrue(first!.canWrite)
        let second = try OperationJournal(directory: directory)
        XCTAssertFalse(second.canWrite)
        let pending = OperationRecord(capability: "siri.preference", title: "Pending", original: true, intended: false)
        try first!.append(pending)
        XCTAssertThrowsError(try second.append(pending))
        let resolved = OperationRecord(capability: "mlx.generation", title: "Completed")
        try first!.append(resolved)
        try first!.update(resolved.id, state: .completed, detail: "Must not appear in redacted export: /Users/private")
        let export = String(decoding: try first!.redactedExport(), as: UTF8.self)
        XCTAssertFalse(export.contains("/Users/private"))
        XCTAssertFalse(export.contains("original"))
        try first!.prune(now: Date().addingTimeInterval(40 * 86_400))
        XCTAssertEqual(first!.records.map(\.id), [pending.id])
        first = nil
        let reopened = try OperationJournal(directory: directory)
        XCTAssertTrue(reopened.canWrite)
        XCTAssertEqual(reopened.records.first?.original, true)
        XCTAssertEqual(reopened.records.first?.state, .prepared)
        let permissions = try FileManager.default.attributesOfItem(atPath: directory.appendingPathComponent("operations.json").path)[.posixPermissions] as? Int
        XCTAssertEqual(permissions, 0o600)
    }

    func testCorruptJournalFailsClosedWithoutOverwriting() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("operations.json")
        let corrupt = Data("corrupt".utf8)
        try corrupt.write(to: file)
        XCTAssertThrowsError(try OperationJournal(directory: directory))
        XCTAssertEqual(try Data(contentsOf: file), corrupt)
    }

    func testFailedJournalWriteDisablesFurtherWrites() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let journal = try OperationJournal(directory: directory)
        // A directory at the destination prevents the atomic file replacement.
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("operations.json"), withIntermediateDirectories: false)
        let record = OperationRecord(capability: "siri.preference", title: "Must not be applied", original: true, intended: false)
        XCTAssertThrowsError(try journal.append(record))
        XCTAssertFalse(journal.canWrite)
        XCTAssertThrowsError(try journal.append(record))
        XCTAssertTrue(journal.records.isEmpty)
    }

    func testRestorationRequiresKnownOriginalAndAppliedValue() {
        XCTAssertEqual(RestorationDecision.evaluate(original: true, applied: false, current: false), .restore(true))
        XCTAssertEqual(RestorationDecision.evaluate(original: true, applied: false, current: true), .alreadyRestored)
        XCTAssertEqual(RestorationDecision.evaluate(original: nil, applied: false, current: false), .unavailable)
        XCTAssertEqual(RestorationDecision.evaluate(original: true, applied: false, current: nil), .unavailable)
    }

    func testModelCatalogPinsAndUnsafeImports() throws {
        XCTAssertEqual(ModelDescriptor.catalog.count, 2)
        for model in ModelDescriptor.catalog {
            XCTAssertEqual(model.revision.count, 40)
            XCTAssertTrue(model.files.allSatisfy { ModelValidation.safeFilename($0.name) && !$0.digest.isEmpty })
        }
        for name in ["../config.json", "/tmp/file", "..", "a/b", "a\\b"] {
            XCTAssertFalse(ModelValidation.safeFilename(name))
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        XCTAssertThrowsError(try ModelValidation.inspect(directory))
        try FileManager.default.createSymbolicLink(at: directory.appendingPathComponent("config.json"), withDestinationURL: URL(fileURLWithPath: "/etc/hosts"))
        XCTAssertThrowsError(try ModelValidation.inspect(directory))
    }

    // MARK: Model import metadata (B1)

    private func makeImportFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("{\"model_type\":\"llama\"}".utf8).write(to: folder.appendingPathComponent("config.json"))
        for name in ["tokenizer.json", "tokenizer_config.json"] {
            try Data("{}".utf8).write(to: folder.appendingPathComponent(name))
        }
        try weightsFixture().write(to: folder.appendingPathComponent("model.safetensors"))
        return folder
    }

    private func weightsFixture(offsets: String = "[0,4]") -> Data {
        let header = Data("{\"weight\":{\"dtype\":\"F32\",\"shape\":[1],\"data_offsets\":\(offsets)}}".utf8)
        var length = UInt64(header.count).littleEndian
        var weights = Data(bytes: &length, count: 8)
        weights.append(header); weights.append(Data(repeating: 0, count: 4))
        return weights
    }

    private func assertRejected(_ folder: URL, mentioning name: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try ModelValidation.inspect(folder), file: file, line: line) { error in
            XCTAssertTrue(error.localizedDescription.contains(name), "\(error.localizedDescription)", file: file, line: line)
        }
    }

    func testImportIgnoresFinderAndGitMetadataFiles() throws {
        let folder = try makeImportFolder(); defer { try? FileManager.default.removeItem(at: folder) }
        for name in [".DS_Store", ".gitattributes", ".localized"] {
            try Data(repeating: 1, count: 64).write(to: folder.appendingPathComponent(name))
        }
        let validated = try ModelValidation.inspect(folder)
        XCTAssertEqual(validated.architecture, "llama")
    }

    func testImportRejectsMetadataNamesThatAreNotRegularFiles() throws {
        let folder = try makeImportFolder(); defer { try? FileManager.default.removeItem(at: folder) }
        let store = folder.appendingPathComponent(".DS_Store")
        try FileManager.default.createDirectory(at: store, withIntermediateDirectories: false)
        assertRejected(folder, mentioning: ".DS_Store")
        try FileManager.default.removeItem(at: store)
        try FileManager.default.createSymbolicLink(at: store, withDestinationURL: URL(fileURLWithPath: "/etc/hosts"))
        assertRejected(folder, mentioning: ".DS_Store")
        try FileManager.default.removeItem(at: store)
        try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent(".gitattributes"),
                                                   withDestinationURL: URL(fileURLWithPath: "/etc/hosts"))
        assertRejected(folder, mentioning: ".gitattributes")
    }

    func testImportStillRejectsUnknownHiddenFiles() throws {
        let folder = try makeImportFolder(); defer { try? FileManager.default.removeItem(at: folder) }
        // (Foundation's directory listing omits AppleDouble `._*` files for the loader as well as for this check.)
        for name in [".hidden", ".ds_store", ".DS_Store.py", ".gitattributes.sh", ".localized.json.bak"] {
            let path = folder.appendingPathComponent(name)
            try Data("x".utf8).write(to: path)
            assertRejected(folder, mentioning: name)
            try FileManager.default.removeItem(at: path)
        }
    }

    func testImportInspectsHiddenWeightsTheNativeLoaderWouldRead() throws {
        let folder = try makeImportFolder(); defer { try? FileManager.default.removeItem(at: folder) }
        let hidden = folder.appendingPathComponent(".hidden.safetensors")
        // Hidden weights are not skipped: an invalid header is caught before native loading.
        try weightsFixture(offsets: "[0,4096]").write(to: hidden)
        XCTAssertThrowsError(try ModelValidation.inspect(folder)) { error in
            XCTAssertTrue(error.localizedDescription.contains("weight data"), error.localizedDescription)
        }
        try weightsFixture().write(to: hidden)
        XCTAssertNoThrow(try ModelValidation.inspect(folder))
    }

    func testImportRejectsWeightExtensionsThatDifferOnlyInCase() throws {
        let folder = try makeImportFolder(); defer { try? FileManager.default.removeItem(at: folder) }
        // The native loader matches `safetensors` exactly, so a case variant would bypass inspection
        // without being loaded; it is rejected outright instead.
        for name in ["extra.SafeTensors", "extra.SAFETENSORS"] {
            let path = folder.appendingPathComponent(name)
            try weightsFixture().write(to: path)
            assertRejected(folder, mentioning: name)
            try FileManager.default.removeItem(at: path)
        }
        // Other allowlisted extensions keep their case-insensitive acceptance.
        try Data("notes".utf8).write(to: folder.appendingPathComponent("README.MD"))
        XCTAssertNoThrow(try ModelValidation.inspect(folder))
    }

    // MARK: Artifact verification (B2)

    private func verificationFixture(_ contents: String) throws -> (folder: URL, data: Data) {
        let folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let data = Data(contents.utf8)
        try data.write(to: folder.appendingPathComponent("file.bin"))
        return (folder, data)
    }

    private func artifact(name: String, size: Int64, digest: String, algorithm: String) -> ModelArtifact {
        let json = #"{"name":"\#(name)","size":\#(size),"digest":"\#(digest)","algorithm":"\#(algorithm)"}"#
        return try! JSONDecoder().decode(ModelArtifact.self, from: Data(json.utf8))
    }

    func testVerifyUsesTheNamedDigestAlgorithm() async throws {
        let (folder, data) = try verificationFixture("hello\n"); defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("file.bin")
        let sha256 = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(sha256, "5891b5b522d5df086d0ff0b110fbd9d21bb4fc7163af34d08286a2e846f6be03")
        // `git hash-object` of "hello\n".
        let gitBlob = "ce013625030ba8dba906f756967f9e9ca394464a"
        let size = Int64(data.count)
        XCTAssertNoThrow(try ModelValidation.verify(file, artifact: artifact(name: "file.bin", size: size, digest: sha256, algorithm: "sha256")))
        XCTAssertNoThrow(try ModelValidation.verify(file, artifact: artifact(name: "file.bin", size: size, digest: gitBlob, algorithm: "git-sha1")))
        try await ModelValidation.verify([artifact(name: "file.bin", size: size, digest: gitBlob, algorithm: "git-sha1")], in: folder)
        // Each digest is accepted only under its own algorithm, and an unknown algorithm is never a fallback.
        XCTAssertThrowsError(try ModelValidation.verify(file, artifact: artifact(name: "file.bin", size: size, digest: gitBlob, algorithm: "sha256")))
        XCTAssertThrowsError(try ModelValidation.verify(file, artifact: artifact(name: "file.bin", size: size, digest: sha256, algorithm: "git-sha1")))
        XCTAssertThrowsError(try ModelValidation.verify(file, artifact: artifact(name: "file.bin", size: size, digest: gitBlob, algorithm: "sha1")))
        XCTAssertThrowsError(try ModelValidation.verify(file, artifact: artifact(name: "file.bin", size: size + 1, digest: sha256, algorithm: "sha256")))
    }

    func testCancelledVerificationThrowsCancellationAndNeverSucceeds() async throws {
        let (folder, data) = try verificationFixture("hello\n"); defer { try? FileManager.default.removeItem(at: folder) }
        let pinned = artifact(name: "file.bin", size: Int64(data.count),
                                     digest: "ce013625030ba8dba906f756967f9e9ca394464a", algorithm: "git-sha1")
        // Cancelling the caller's task reaches the hashing loop (a detached task would not inherit it).
        let task = Task { () async throws -> Bool in
            withUnsafeCurrentTask { $0?.cancel() }
            try await ModelValidation.verify([pinned], in: folder)
            return true
        }
        let result = await task.result
        switch result {
        case .success: XCTFail("A cancelled verification must not report success")
        case .failure(let error): XCTAssertTrue(error is CancellationError, "\(error)")
        }
    }
}
