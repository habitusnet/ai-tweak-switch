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
}
