import AISwitchCore
import Darwin
import XCTest

final class HardeningTests: XCTestCase {
    func testJournalFailureDoesNotRevokeResourceRelease() {
        let idleFailure = ActionAvailability(canWrite: false, busy: false, quitting: false)
        XCTAssertFalse(idleFailure.canMutate)
        XCTAssertTrue(idleFailure.canRelease)
        XCTAssertFalse(ActionAvailability(canWrite: false, busy: true, quitting: false).canRelease)
        XCTAssertFalse(ActionAvailability(canWrite: true, busy: false, quitting: true).canRelease)
    }

    func testPendingLoginApprovalIsDistinctFromOff() {
        XCTAssertTrue(LoginItemState.approvalNeeded.isRegistered)
        XCTAssertEqual(LoginItemState.approvalNeeded.label, "Approval needed")
        XCTAssertFalse(LoginItemState.notRegistered.isRegistered)
        XCTAssertFalse(LoginItemState.unknown.canRequest)
        XCTAssertFalse(NotificationPermission.denied.canDeliver)
        XCTAssertFalse(NotificationPermission.notRequested.canDeliver)
        XCTAssertTrue(NotificationPermission.quiet.canDeliver)
    }

    /// macOS 27.2.1 reported authorized and enabled with Allow notifications turned off in System Settings
    /// (qualification 2026-11-27), so the status names macOS as its source instead of stating it as fact.
    func testNotificationStatusIsAttributedToMacOS() {
        XCTAssertEqual(NotificationPermission.allowed.status(deliveryEnabled: true), "macOS reports: Allowed")
        XCTAssertEqual(NotificationPermission.allowed.status(deliveryEnabled: false), "macOS reports: Allowed; delivery is disabled")
        XCTAssertEqual(NotificationPermission.quiet.status(deliveryEnabled: false), "macOS reports: Quiet delivery; delivery is disabled")
        XCTAssertEqual(NotificationPermission.denied.status(deliveryEnabled: false), "macOS reports: Blocked in System Settings")
        XCTAssertEqual(NotificationPermission.notRequested.status(deliveryEnabled: false), "macOS reports: Not requested")
        // No reading yet, or one AI Switch doesn't recognize: nothing to attribute.
        XCTAssertEqual(NotificationPermission.checking.status(deliveryEnabled: false), "Checking…")
        XCTAssertEqual(NotificationPermission.unknown.status(deliveryEnabled: true), "Unknown")
    }

    func testDownloadErrorsExplainDifferentRecoveryPaths() {
        XCTAssertTrue(ModelLibrary.downloadFailure(401).contains("public models only"))
        XCTAssertTrue(ModelLibrary.downloadFailure(404).contains("pinned model file is unavailable"))
        XCTAssertTrue(ModelLibrary.downloadFailure(429).contains("Wait before retrying"))
        XCTAssertTrue(ModelLibrary.downloadFailure(503).contains("Retry later"))
    }

    func testAsyncJournalFailurePreservesPreparedRecoveryAndDisablesWriter() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let service = JournalService(directory: directory)
        let initial = try await service.open()
        XCTAssertTrue(initial.canWrite)
        let prepared = OperationRecord(capability: "siri.preference", title: "Original retained", original: true, intended: false)
        let saved = try await service.append(prepared)
        XCTAssertGreaterThan(saved.revision, initial.revision)
        let file = directory.appendingPathComponent("operations.json")
        try FileManager.default.moveItem(at: file, to: directory.appendingPathComponent("preserved.json"))
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        do {
            _ = try await service.update(prepared.id, state: .applied, detail: "must fail")
            XCTFail("Expected storage failure")
        } catch {}
        let failed = await service.snapshot()
        XCTAssertFalse(failed.canWrite)
        XCTAssertEqual(failed.records.first?.state, .prepared)
        XCTAssertEqual(failed.records.first?.original, true)
        XCTAssertGreaterThan(failed.revision, saved.revision)
    }

    func testMaintenanceExpiresResolvedRecordsAndRetainsPendingRecovery() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let service = JournalService(directory: directory)
        _ = try await service.open()
        let recovery = OperationRecord(capability: "siri.preference", title: "Restore later", original: true, intended: false)
        let completed = OperationRecord(capability: "mlx.generation", title: "Resolved")
        _ = try await service.append(recovery)
        _ = try await service.append(completed)
        _ = try await service.update(completed.id, state: .completed, detail: "done")
        let cleaned = try await service.prune(now: Date().addingTimeInterval(31 * 86_400))
        XCTAssertEqual(cleaned.records.map(\.id), [recovery.id])
        XCTAssertTrue(cleaned.canWrite)
    }

    // Durability against power loss can't be tested here; these check what the durable write must keep.

    func testDurableReplaceRoundTripsOwnerOnlyWithoutTemporaryFiles() throws {
        let directory = scratchDirectory()
        let url = directory.appendingPathComponent("data.json")
        try Data("old".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)

        try DurableFile.replace(url, with: Data("new".utf8))

        XCTAssertEqual(try Data(contentsOf: url), Data("new".utf8))
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int, 0o600)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["data.json"])
    }

    func testDurableReplaceFailureKeepsPriorBytesAndRemovesTemporaryFile() throws {
        struct Failed: Error {}
        let directory = scratchDirectory()
        let url = directory.appendingPathComponent("data.json")
        try DurableFile.replace(url, with: Data("first".utf8))

        XCTAssertThrowsError(try DurableFile.replace(url, with: Data("second".utf8), beforeReplace: { _ in throw Failed() })) {
            XCTAssertTrue($0 is Failed)
        }
        XCTAssertEqual(try Data(contentsOf: url), Data("first".utf8))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["data.json"])

        // A directory where the file belongs is refused before anything is created.
        let blocked = directory.appendingPathComponent("blocked.json")
        try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: false)
        XCTAssertThrowsError(try DurableFile.replace(blocked, with: Data("x".utf8))) {
            XCTAssertEqual($0 as? DurableFile.Failure, .notRegularFile)
        }
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: directory.path)), ["data.json", "blocked.json"])
    }

    func testDurableReplaceRejectsSymlinkedTarget() throws {
        let directory = scratchDirectory()
        let target = directory.appendingPathComponent("target.json")
        let link = directory.appendingPathComponent("data.json")
        try Data("target".utf8).write(to: target)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

        XCTAssertThrowsError(try DurableFile.replace(link, with: Data("new".utf8))) {
            XCTAssertEqual($0 as? DurableFile.Failure, .notRegularFile)
        }
        XCTAssertEqual(try Data(contentsOf: target), Data("target".utf8), "The link target is untouched")
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: link.path), target.path, "The link itself is not replaced")
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: directory.path)), ["data.json", "target.json"])
    }

    func testJournalWritesStayOwnerOnlyAndLeaveNoTemporaryFiles() throws {
        let directory = scratchDirectory()
        let record = OperationRecord(capability: "siri.preference", title: "Siri preference Off", original: true, intended: false)
        do {
            let journal = try OperationJournal(directory: directory)
            try journal.append(record)
            try journal.update(record.id, state: .applied, detail: "Applied")
        }
        let reopened = try OperationJournal(directory: directory)
        XCTAssertEqual(reopened.records.map(\.id), [record.id])
        XCTAssertEqual(reopened.records.first?.state, .applied)
        let file = directory.appendingPathComponent("operations.json")
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int, 0o600)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: directory.path)[.posixPermissions] as? Int, 0o700)
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: directory.path)), ["operations.json", "writer.lock"])

        // A failed write leaves no temporary file and fails closed.
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        XCTAssertThrowsError(try reopened.update(record.id, state: .restored, detail: "Restored"))
        XCTAssertFalse(reopened.canWrite)
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: directory.path)), ["operations.json", "writer.lock"])
    }

    func testJournalRefusesSymlinkedHistoryFile() throws {
        let directory = scratchDirectory()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let elsewhere = directory.appendingPathComponent("elsewhere.json")
        try Data("keep".utf8).write(to: elsewhere)
        try FileManager.default.createSymbolicLink(at: directory.appendingPathComponent("operations.json"), withDestinationURL: elsewhere)
        XCTAssertThrowsError(try OperationJournal(directory: directory))
        XCTAssertEqual(try Data(contentsOf: elsewhere), Data("keep".utf8))
    }

    func testPruningCountsFromTheLastRecordedOutcome() throws {
        let directory = scratchDirectory()
        let day: TimeInterval = 86_400
        // A history file from before `updated` existed: one change made 35 days ago and still awaiting recovery,
        // and one resolved 35 days ago.
        let pending = OperationRecord(capability: "siri.preference", title: "Siri preference Off", original: true, intended: false)
        var resolved = OperationRecord(capability: "helpers.reclaim", title: "Request helper termination")
        resolved.state = .completed
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .deferredToDate
        var records = try [pending, resolved].map { try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode($0)) as? [String: Any]) }
        for index in records.indices {
            XCTAssertNil(records[index]["updated"], "A never-updated record stores no update date")
            records[index]["created"] = Date().addingTimeInterval(-35 * day).timeIntervalSinceReferenceDate
        }
        let envelope: [String: Any] = ["version": 1, "uid": Int(getuid()), "records": records]
        try JSONSerialization.data(withJSONObject: envelope).write(to: directory.appendingPathComponent("operations.json"))

        let journal = try OperationJournal(directory: directory)
        XCTAssertEqual(journal.records.count, 2, "Older history without update dates still loads")
        XCTAssertNil(journal.records[0].updated)
        try journal.update(pending.id, state: .restored, detail: "Restored")
        try journal.prune()
        XCTAssertEqual(journal.records.map(\.id), [pending.id], "Resolved today, so kept; the old resolved record expires by its creation date")
        XCTAssertNotNil(journal.records[0].updated)

        try journal.prune(now: Date().addingTimeInterval(29 * day))
        XCTAssertEqual(journal.records.map(\.id), [pending.id])
        try journal.prune(now: Date().addingTimeInterval(31 * day))
        XCTAssertTrue(journal.records.isEmpty)
    }

    private func scratchDirectory() -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }
}
