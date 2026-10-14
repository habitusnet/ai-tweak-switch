import AISwitchCore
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
}
