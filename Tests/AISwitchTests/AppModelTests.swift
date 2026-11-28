@testable import AISwitch
@testable import AISwitchCore
import AISwitchInference
import Foundation
import XCTest

@MainActor
final class AppModelTests: XCTestCase {
    func testBuild11ChangeSignatureMovesIntoTheAlertGate() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let defaults = scratchDefaults()
        defaults.set("Siri=On", forKey: "notifiedExposureChanges")
        _ = AppModel(journalDirectory: directory, defaults: defaults, automaticMonitoring: false)
        XCTAssertNil(defaults.string(forKey: "notifiedExposureChanges"))
        // The migrated gate is saved at once, so quitting before the next announcement can't lose it.
        let saved = try? JSONDecoder().decode(ExposureAlertGate.self, from: defaults.data(forKey: "exposureAlertGate") ?? Data())
        XCTAssertEqual(saved, ExposureAlertGate(announced: ["Siri=On"]))
        var gate = ExposureAlertGate(announced: ["Siri=On"])
        let siri = [ExposureChange(kind: .changed, label: "Siri", before: "Off", after: "On")]
        _ = gate.step(aiOn: false, changes: siri)
        XCTAssertEqual(gate.step(aiOn: false, changes: siri).changes, [], "A change build 11 announced is not announced again")
    }

    func testModelCleanupStillWorksAfterResultJournalFailure() async throws {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixture = try makeModel(in: directory)
        let runtime = TestRuntime(failingJournal: directory)
        let defaults = scratchDefaults()
        let model = AppModel(runtime: runtime, journalDirectory: directory, defaults: defaults, automaticMonitoring: false)
        try await wait { model.canWrite }
        model.importModel(from: fixture)
        try await wait { !model.busy }
        XCTAssertEqual(model.importedName, "model")
        model.loadModel()
        try await wait { !model.busy }
        XCTAssertEqual(model.loadedName, "model")
        XCTAssertNil(model.generationDisabledReason)
        XCTAssertTrue(model.libraryDisabledReason?.contains("Unload") == true)
        XCTAssertTrue(model.modelSelectionDisabledReason?.contains("Unload") == true)
        // A loaded model is a precondition for some controls, not a blocking state: no blocking line (design D10).
        XCTAssertNil(model.mutationDisabledReason)
        XCTAssertNil(model.permissionDisabledReason)
        model.prompt = "Hello 世界 👋 مرحبا"
        model.generate()
        // A second submission while preparation is awaiting disk must not be admitted.
        XCTAssertTrue(model.repeatPromptDisabledReason?.contains("Wait for active work") == true)
        XCTAssertTrue(model.repeatConditionsDisabledReason?.contains("Wait for active work") == true)
        model.generate()
        try await wait { !model.busy }
        XCTAssertFalse(model.canWrite)
        XCTAssertFalse(model.canAct)
        XCTAssertTrue(model.repeatPromptDisabledReason?.contains("Recovery storage") == true)
        XCTAssertTrue(model.repeatConditionsDisabledReason?.contains("Recovery storage") == true)
        XCTAssertTrue(model.permissionDisabledReason?.contains("Recovery storage") == true)
        // Settings points below to its own Data and recovery section; the workspace points to Settings (design D11).
        XCTAssertTrue(model.permissionDisabledReason?.hasSuffix("See Data and recovery below.") == true)
        XCTAssertTrue(model.libraryDisabledReason?.hasSuffix("See Data and recovery below.") == true)
        XCTAssertTrue(model.mutationDisabledReason?.hasSuffix("Review Data and recovery in Settings.") == true)
        XCTAssertTrue(model.canRelease)
        let count = await runtime.generatedCount
        let sawIntent = await runtime.sawPreparedIntent
        XCTAssertEqual(count, 1)
        XCTAssertTrue(sawIntent)
        XCTAssertEqual(model.transcript.count, 2)
        XCTAssertEqual(model.transcript.last?.text, "A local test response")
        XCTAssertTrue(model.recoveryStatus.contains("New changes are disabled"))
        model.clearConversation()
        try await wait { !model.busy }
        XCTAssertTrue(model.transcript.isEmpty)
        model.unload()
        try await wait { !model.busy }
        XCTAssertNil(model.loadedName)
        let unloaded = await runtime.unloadedCount
        let cleared = await runtime.clearedCount
        XCTAssertEqual(unloaded, 1)
        XCTAssertEqual(cleared, 2) // Fresh generation preparation plus explicit cleanup.
    }

    func testPreparationFailurePreservesOversizedDraftAndDoesNotGenerate() async throws {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixture = try makeModel(in: directory)
        let runtime = TestRuntime(failingJournal: nil)
        let model = AppModel(runtime: runtime, journalDirectory: directory,
                             defaults: scratchDefaults(), automaticMonitoring: false)
        try await wait { model.canWrite }
        model.importModel(from: fixture); try await wait { !model.busy }
        model.loadModel(); try await wait { !model.busy }
        let draft = String(repeating: "👋", count: 5000)
        model.prompt = draft; model.generate()
        XCTAssertEqual(model.prompt, draft)
        XCTAssertTrue(model.transcript.isEmpty)
        let initialCount = await runtime.generatedCount
        XCTAssertEqual(initialCount, 0)
        let file = directory.appendingPathComponent("operations.json")
        try FileManager.default.moveItem(at: file, to: directory.appendingPathComponent("preserved.json"))
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        model.prompt = "A short draft that must survive disk failure"
        model.generate(); try await wait { !model.busy }
        XCTAssertEqual(model.prompt, "A short draft that must survive disk failure")
        XCTAssertTrue(model.transcript.isEmpty)
        XCTAssertFalse(model.canWrite)
        let count = await runtime.generatedCount
        XCTAssertEqual(count, 0)
        model.unload(); try await wait { !model.busy }
    }

    func testStoppingPreparationKeepsDraftAndNeverStartsRuntime() async throws {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixture = try makeModel(in: directory)
        let runtime = TestRuntime(failingJournal: nil)
        let model = AppModel(runtime: runtime, journalDirectory: directory,
                             defaults: scratchDefaults(), automaticMonitoring: false)
        try await wait { model.canWrite }
        model.importModel(from: fixture); try await wait { !model.busy }
        model.loadModel(); try await wait { !model.busy }
        model.prompt = "Keep this draft if preparation is stopped"
        model.generate()
        XCTAssertTrue(model.nextStepLeads, "Active preparation must surface its action before the Overview map")
        model.stop()
        try await wait { !model.busy }
        XCTAssertEqual(model.prompt, "Keep this draft if preparation is stopped")
        XCTAssertTrue(model.transcript.isEmpty)
        XCTAssertEqual(model.inferenceState, "Ready")
        let count = await runtime.generatedCount
        XCTAssertEqual(count, 0)
        XCTAssertTrue(model.message.contains("preparation stopped"))
        model.unload(); try await wait { !model.busy }
    }

    func testRepeatCapturesActualConditionsAndPreservesUnrelatedDraft() async throws {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let runtime = TestRuntime(failingJournal: nil)
        let model = AppModel(runtime: runtime, journalDirectory: directory,
            defaults: scratchDefaults(), automaticMonitoring: false,
            captureResources: { ResourceObservation(pressure: .normal, appFootprint: 1024) })
        try await wait { model.canWrite }
        model.importModel(from: try makeModel(in: directory)); try await wait { !model.busy }
        model.loadModel(); try await wait { !model.busy }
        model.prompt = "Compare this workload"
        let originalSettings = model.settings
        model.generate()
        try await wait { model.inferencePhase == .generating }
        model.settings.maxTokens = 512 // In-flight execution must retain its captured parameters.
        try await wait { !model.busy }
        XCTAssertEqual(model.runs.first?.settings, originalSettings)
        XCTAssertTrue(model.runs.first?.freshContext == true)
        XCTAssertTrue(model.canRepeatConditions)
        model.prompt = "An unrelated draft must remain"
        model.repeatSameConditions(); try await wait { !model.busy }
        XCTAssertEqual(model.prompt, "An unrelated draft must remain")
        XCTAssertEqual(model.runs.count, 2)
        XCTAssertEqual(model.runs.last?.settings, originalSettings)
        XCTAssertTrue(model.latestComparison?.isComparable == true)
        XCTAssertEqual(model.transcript.count, 4)
        XCTAssertTrue(model.transcript[2].startsFreshContext)
        model.unload(); try await wait { !model.busy }
        XCTAssertFalse(model.canRepeatConditions)
        XCTAssertNotNil(model.releaseReadings)
    }

    func testActiveCancellationIsDistinctFromFailureAndNextTurnStartsFresh() async throws {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(runtime: TestRuntime(failingJournal: nil, holdsFirstGeneration: true), journalDirectory: directory,
            defaults: scratchDefaults(), automaticMonitoring: false)
        try await wait { model.canWrite }
        model.importModel(from: try makeModel(in: directory)); try await wait { !model.busy }
        model.loadModel(); try await wait { !model.busy }
        model.prompt = "Stop this run"; model.generate()
        try await wait { model.inferencePhase == .generating }; model.stop()
        try await wait { !model.busy }
        XCTAssertEqual(model.runs.last?.outcome, .cancelled)
        XCTAssertEqual(model.records.last?.state, .cancelled)
        XCTAssertFalse(model.canRepeatConditions)
        model.prompt = "A fresh turn"; model.generate(); try await wait { !model.busy }
        XCTAssertTrue(model.runs.last?.freshContext == true)
        model.unload(); try await wait { !model.busy }
    }

    func testSavedPresetsRoundTripWithoutConversationData() async throws {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let defaults = scratchDefaults()
        let model = AppModel(journalDirectory: directory, defaults: defaults, automaticMonitoring: false)
        try await wait { model.canWrite }
        model.prompt = "Private text stays outside presets"
        XCTAssertTrue(model.savePreset(named: "My setting"))
        let data = try XCTUnwrap(defaults.data(forKey: "generationPresets.v1"))
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains(model.prompt))
        let second = AppModel(journalDirectory: directory, defaults: defaults, automaticMonitoring: false)
        XCTAssertEqual(second.savedPresets, model.savedPresets)
        model.removePreset(model.savedPresets[0])
        XCTAssertTrue(model.savedPresets.isEmpty)
        XCTAssertEqual(model.prompt, "Private text stays outside presets")
    }

    func testRunSummariesAreBoundedWithoutDiscardingDurableOperationHistory() async throws {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(runtime: TestRuntime(failingJournal: nil), journalDirectory: directory,
            defaults: scratchDefaults(), automaticMonitoring: false,
            captureResources: { ResourceObservation(pressure: .normal, appFootprint: nil) })
        try await wait { model.canWrite }
        model.importModel(from: try makeModel(in: directory)); try await wait { !model.busy }
        model.loadModel(); try await wait { !model.busy }
        for index in 0..<22 {
            model.prompt = "Run \(index)"; model.generate(); try await wait { !model.busy }
        }
        XCTAssertEqual(model.runs.count, 20)
        XCTAssertEqual(model.records.filter { $0.capability == "mlx.generation" }.count, 22)
        XCTAssertTrue(model.canRepeatConditions)
        model.clearConversation(); try await wait { !model.busy }
        XCTAssertEqual(model.runs.count, 20)
        XCTAssertFalse(model.canRepeatConditions)
        model.unload(); try await wait { !model.busy }
    }

    func testRuntimeErrorCannotPersistEchoedPromptInOperationHistory() async throws {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(runtime: PromptEchoFailureRuntime(), journalDirectory: directory,
            defaults: scratchDefaults(), automaticMonitoring: false)
        try await wait { model.canWrite }
        model.importModel(from: try makeModel(in: directory)); try await wait { !model.busy }
        model.loadModel(); try await wait { !model.busy }
        let privatePrompt = "Private prompt that must not become durable history"
        model.prompt = privatePrompt; model.generate(); try await wait { !model.busy }
        XCTAssertEqual(model.runs.last?.outcome, .failed)
        XCTAssertTrue(model.message.contains(privatePrompt))
        XCTAssertFalse(model.records.last!.detail.contains(privatePrompt))
        let persisted = try String(contentsOf: directory.appendingPathComponent("operations.json"), encoding: .utf8)
        XCTAssertFalse(persisted.contains(privatePrompt))
        model.unload(); try await wait { !model.busy }
    }

    func testSiriWriteFailureAfterDurableIntentLeavesNeedsReviewRecord() async throws {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let spy = SiriMutationSpy(value: true, writeBehavior: .refuse)
        let model = makeSiriModel(directory: directory, spy: spy)
        try await wait { model.canWrite }

        model.setSiri(false)
        try await wait { !model.busy && !model.refreshing }

        XCTAssertEqual(model.records.count, 1)
        XCTAssertEqual(model.records.last?.state, .needsReview)
        XCTAssertEqual(spy.writeAttempts, 1)
        XCTAssertEqual(spy.value, true)
        let persisted = try OperationJournal(directory: directory)
        XCTAssertEqual(persisted.records.last?.state, .needsReview)
    }

    func testSiriMutationWithoutVerificationKeepsNeedsReviewAndRestoresAfterRetry() async throws {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let spy = SiriMutationSpy(value: true, writeBehavior: .applyThenThrow)
        let model = makeSiriModel(directory: directory, spy: spy)
        try await wait { model.canWrite }

        model.setSiri(false)
        try await wait { !model.busy && !model.refreshing }

        XCTAssertEqual(model.records.count, 1)
        XCTAssertEqual(model.records.last?.state, .needsReview)
        XCTAssertEqual(spy.writeAttempts, 1)
        XCTAssertEqual(spy.value, false)
        let record = try XCTUnwrap(model.records.last)

        spy.setWriteBehavior(.succeed)
        model.restore(record)
        try await wait { !model.busy && !model.refreshing }

        XCTAssertEqual(model.records.count, 1)
        XCTAssertEqual(model.records.last?.id, record.id)
        XCTAssertEqual(model.records.last?.state, .restored)
        XCTAssertEqual(spy.writeAttempts, 2)
        XCTAssertEqual(spy.value, true)
    }

    func testRestoreWriteFailureKeepsRecordNeedsReview() async throws {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        var record = OperationRecord(capability: "siri.preference", title: "Siri preference Off", original: true, intended: false)
        record.state = .applied
        do {
            let journal = try OperationJournal(directory: directory)
            try journal.append(record)
        }
        let spy = SiriMutationSpy(value: false, writeBehavior: .refuse)
        let model = makeSiriModel(directory: directory, spy: spy)
        try await wait { model.canWrite && model.records.count == 1 }

        model.restore(record)
        try await wait { !model.busy && !model.refreshing }

        XCTAssertEqual(model.records.count, 1)
        XCTAssertEqual(model.records.last?.id, record.id)
        XCTAssertEqual(model.records.last?.state, .needsReview)
        XCTAssertEqual(spy.writeAttempts, 1)
        XCTAssertEqual(spy.value, false)
    }

    func testPreferenceMigrationWithUnresolvedRecoveryPreservesJournalAndDoesNotReplay() async throws {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        var record = OperationRecord(capability: "siri.preference", title: "Siri preference Off", original: true, intended: false)
        record.state = .needsReview
        do {
            let journal = try OperationJournal(directory: directory)
            try journal.append(record)
        }
        let legacy = scratchDefaults(), current = scratchDefaults()
        legacy.set(true, forKey: "keepIntelligenceOff")
        let spy = SiriMutationSpy(value: false, writeBehavior: .applyThenThrow)
        let model = makeSiriModel(directory: directory, spy: spy, defaults: current, legacyDefaults: legacy)
        try await wait { model.canWrite && model.records.count == 1 }

        XCTAssertTrue(model.keepOff)
        XCTAssertEqual(model.recoveryRecords.count, 1)
        XCTAssertEqual(model.records.last?.id, record.id)
        XCTAssertEqual(model.records.last?.state, .needsReview)
        XCTAssertEqual(spy.writeAttempts, 0)
        model.setSiri(true)
        XCTAssertEqual(spy.writeAttempts, 0)
        let persisted = try OperationJournal(directory: directory)
        XCTAssertEqual(persisted.records.map(\.id), [record.id])
        XCTAssertEqual(persisted.records.last?.state, .needsReview)
    }

    func testSiriIntentIsDurableBeforeTheWrite() async throws {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let spy = SiriMutationSpy(value: true, writeBehavior: .succeed)
        let onDisk = SiriTestBox<[String]?>(nil)
        let file = directory.appendingPathComponent("operations.json")
        let model = makeSiriModel(directory: directory, spy: spy, write: { value in
            // What a crash at this instant would leave behind: the journal file as written so far.
            let json = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
            let records = json?["records"] as? [[String: Any]] ?? []
            onDisk.value = records.map { "\($0["capability"] as? String ?? "?"):\($0["state"] as? String ?? "?")" }
            try spy.write(value)
        })
        try await wait { model.canWrite }

        model.setSiri(false)
        try await wait { !model.busy && !model.refreshing }

        XCTAssertEqual(onDisk.value, ["siri.preference:prepared"], "The prepared intent is on disk before the write starts")
        XCTAssertEqual(spy.writeAttempts, 1)
        XCTAssertEqual(spy.value, false)
        XCTAssertEqual(model.records.count, 1)
        XCTAssertEqual(model.records.last?.state, .applied)
        XCTAssertEqual(model.records.last?.original, true)
        XCTAssertEqual(model.records.last?.intended, false)
        XCTAssertEqual(try OperationJournal(directory: directory).records.last?.state, .applied)
    }

    func testSiriChangedSinceThePreviewIsNotWritten() async throws {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let spy = SiriMutationSpy(value: true, writeBehavior: .succeed)
        // The first read is the preview's original; every later read sees another change to Off.
        let reads = SiriTestBox(0)
        let model = makeSiriModel(directory: directory, spy: spy, read: {
            reads.value += 1
            return reads.value == 1 ? true : false
        })
        try await wait { model.canWrite }

        model.setSiri(false)
        try await wait { !model.busy && !model.refreshing }

        XCTAssertEqual(spy.writeAttempts, 0, "A stale preview never reaches the write")
        XCTAssertEqual(spy.value, true)
        XCTAssertEqual(model.records.count, 1, "The recorded intent stays for review")
        XCTAssertEqual(model.records.last?.state, .needsReview)
        XCTAssertTrue(model.message.contains("changed since the preview"), model.message)
        XCTAssertEqual(try OperationJournal(directory: directory).records.last?.state, .needsReview)
    }

    func testSiriReadbackThatDisagreesEndsNeedsReview() async throws {
        for readback in [Optional(true), nil] {
            let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: directory) }
            let spy = SiriMutationSpy(value: true, writeBehavior: .succeed)
            let stored = SiriTestBox<Bool?>(true)
            let writes = SiriTestBox(0)
            // The production write path's readback rule over a store that accepts the write but reads back
            // the old value (or Unknown) afterwards.
            let model = makeSiriModel(directory: directory, spy: spy, read: { stored.value }, write: { value in
                try SystemSettings.setSiri(value, write: { _ in writes.value += 1; stored.value = readback },
                                           restartAgent: {}, read: { stored.value })
            })
            try await wait { model.canWrite }

            model.setSiri(false)
            try await wait { !model.busy && !model.refreshing }

            XCTAssertEqual(writes.value, 1)
            XCTAssertEqual(model.records.count, 1)
            XCTAssertEqual(model.records.last?.state, .needsReview, "Readback \(String(describing: readback)) is not success")
            XCTAssertTrue(model.message.contains("readback did not match"), model.message)
            XCTAssertEqual(try OperationJournal(directory: directory).records.last?.state, .needsReview)
        }
    }

    func testSiriJournalBeginFailureMeansNoWrite() async throws {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let spy = SiriMutationSpy(value: true, writeBehavior: .succeed)
        let model = makeSiriModel(directory: directory, spy: spy)
        try await wait { model.canWrite }
        // The journal can no longer replace its file, so recording the intent fails.
        let file = directory.appendingPathComponent("operations.json")
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)

        model.setSiri(false)
        try await wait { !model.busy }

        XCTAssertEqual(spy.writeAttempts, 0)
        XCTAssertEqual(spy.value, true)
        XCTAssertTrue(model.records.isEmpty)
        XCTAssertFalse(model.canWrite, "A failed intent write blocks further changes")
    }

    func testSiriRestoreWithoutTheAppliedValueDoesNotWrite() async throws {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        // The app turned Siri Off; something else has already turned it back On.
        var changedBack = OperationRecord(capability: "siri.preference", title: "Siri preference Off", original: true, intended: false)
        changedBack.state = .applied
        // A record whose applied value can't be the current one either way (a hand-made, inconsistent record).
        var inconsistent = OperationRecord(capability: "siri.preference", title: "Siri preference On", original: true, intended: true)
        inconsistent.state = .applied
        do {
            let journal = try OperationJournal(directory: directory)
            try journal.append(changedBack); try journal.append(inconsistent)
        }
        let spy = SiriMutationSpy(value: true, writeBehavior: .succeed)
        let model = makeSiriModel(directory: directory, spy: spy)
        try await wait { model.canWrite && model.records.count == 2 }

        model.restore(changedBack)
        try await wait { !model.busy && !model.refreshing }
        XCTAssertEqual(spy.writeAttempts, 0)
        XCTAssertEqual(model.records.first { $0.id == changedBack.id }?.state, .restored, "Already the original value; nothing to write")

        spy.setValue(false)
        model.restore(inconsistent)
        try await wait { !model.busy && !model.refreshing }
        XCTAssertEqual(spy.writeAttempts, 0)
        XCTAssertEqual(spy.value, false)
        XCTAssertEqual(model.records.first { $0.id == inconsistent.id }?.state, .conflict)
        XCTAssertEqual(model.records.count, 2, "Restoration updates existing records and appends none")
    }

    func testSiriRestoreWithUnknownCurrentValueDoesNotWrite() async throws {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        var record = OperationRecord(capability: "siri.preference", title: "Siri preference Off", original: true, intended: false)
        record.state = .applied
        do { try OperationJournal(directory: directory).append(record) }
        let spy = SiriMutationSpy(value: false, writeBehavior: .succeed)
        let model = makeSiriModel(directory: directory, spy: spy, read: { nil })
        try await wait { model.canWrite && model.records.count == 1 }

        model.restore(record)
        try await wait { !model.busy && !model.refreshing }

        XCTAssertEqual(spy.writeAttempts, 0, "Unknown is never treated as the applied value")
        XCTAssertEqual(model.records.count, 1)
        XCTAssertEqual(model.records.last?.id, record.id)
        XCTAssertEqual(model.records.last?.state, .conflict)
        XCTAssertEqual(try OperationJournal(directory: directory).records.last?.state, .conflict)
    }

    func testSiriRestoreWritesTheOriginalAndUpdatesTheSameRecord() async throws {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        var record = OperationRecord(capability: "siri.preference", title: "Siri preference Off", original: true, intended: false)
        record.state = .applied
        do { try OperationJournal(directory: directory).append(record) }
        let spy = SiriMutationSpy(value: false, writeBehavior: .succeed)
        let model = makeSiriModel(directory: directory, spy: spy)
        try await wait { model.canWrite && model.records.count == 1 }

        model.restore(record)
        try await wait { !model.busy && !model.refreshing }

        XCTAssertEqual(spy.writeAttempts, 1)
        XCTAssertEqual(spy.value, true, "The original value is written back")
        XCTAssertEqual(model.records.map(\.id), [record.id])
        XCTAssertEqual(model.records.last?.state, .restored)
        let persisted = try OperationJournal(directory: directory)
        XCTAssertEqual(persisted.records.map(\.id), [record.id])
        XCTAssertEqual(persisted.records.last?.state, .restored)
    }

    func testKeepCurrentDismissesOnlyASiriRecordAwaitingRecovery() async throws {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        var pending = OperationRecord(capability: "siri.preference", title: "Siri preference Off", original: true, intended: false)
        pending.state = .needsReview
        var resolved = OperationRecord(capability: "siri.preference", title: "Siri preference On", original: false, intended: true)
        resolved.state = .restored
        do {
            let journal = try OperationJournal(directory: directory)
            try journal.append(pending); try journal.append(resolved)
        }
        let spy = SiriMutationSpy(value: false, writeBehavior: .succeed)
        let model = makeSiriModel(directory: directory, spy: spy)
        try await wait { model.canWrite && model.records.count == 2 }

        // A resolved record, a stale caller copy of it that still claims recovery, and a record of another
        // capability are all ignored.
        model.keepCurrent(resolved)
        var staleCopy = resolved; staleCopy.state = .needsReview
        model.keepCurrent(staleCopy)
        model.keepCurrent(OperationRecord(capability: "helpers.reclaim", title: "Request helper termination"))
        XCTAssertFalse(model.busy)
        XCTAssertEqual(model.records.first { $0.id == resolved.id }?.state, .restored)
        XCTAssertEqual(model.records.count, 2)

        model.keepCurrent(pending)
        try await wait { !model.busy }
        XCTAssertEqual(model.records.first { $0.id == pending.id }?.state, .completed)
        XCTAssertEqual(model.message, "Kept the current Siri preference. No setting was changed.",
                       "The message bar replaces earlier readback text")
        XCTAssertEqual(spy.writeAttempts, 0, "Keeping the current value writes no preference")
        XCTAssertTrue(model.recoveryRecords.isEmpty)
        let persisted = try OperationJournal(directory: directory)
        XCTAssertEqual(persisted.records.first { $0.id == resolved.id }?.state, .restored)
        XCTAssertEqual(persisted.records.first { $0.id == pending.id }?.state, .completed)
    }

    func testRestoreIgnoresAStaleCopyOfAResolvedRecord() async throws {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        var resolved = OperationRecord(capability: "siri.preference", title: "Siri preference On", original: false, intended: true)
        resolved.state = .restored
        do { try OperationJournal(directory: directory).append(resolved) }
        // Siri still reads the applied value, so a restore from the stale copy would write.
        let spy = SiriMutationSpy(value: true, writeBehavior: .succeed)
        let model = makeSiriModel(directory: directory, spy: spy)
        try await wait { model.canWrite && model.records.count == 1 }
        var staleCopy = resolved; staleCopy.state = .needsReview
        model.restore(staleCopy)
        XCTAssertFalse(model.busy)
        XCTAssertEqual(spy.writeAttempts, 0, "A resolved record is never restored from a stale view copy")
        XCTAssertEqual(try OperationJournal(directory: directory).records.first?.state, .restored)
    }

    private func makeSiriModel(directory: URL, spy: SiriMutationSpy,
                               defaults: UserDefaults? = nil, legacyDefaults: UserDefaults? = nil,
                               read: (@Sendable () -> Bool?)? = nil,
                               write: (@Sendable (Bool) throws -> Void)? = nil) -> AppModel {
        AppModel(journalDirectory: directory, defaults: defaults ?? scratchDefaults(),
                 legacyDefaults: legacyDefaults, automaticMonitoring: false,
                 captureSnapshot: { _ in Self.siriSnapshot(spy.value) },
                 captureExposure: { _ in Self.siriExposure(spy.value) },
                 readSiriPreference: read ?? { spy.read() },
                 writeSiriPreference: write ?? { try spy.write($0) })
    }

    nonisolated private static func siriSnapshot(_ value: Bool?) -> SystemSnapshot {
        SystemSnapshot(date: Date(), processes: [], siri: value, intelligence: false,
                       pressure: .normal, physicalMemory: 0, appFootprint: nil)
    }

    nonisolated private static func siriExposure(_ value: Bool?) -> ExposureState {
        ExposureState(appleIntelligence: false, siri: value, siriAIBeta: nil, siriAIAppInstalled: false,
                      providers: [], siriDataReach: [], hiddenFromSiriSuggestions: [])
    }

    private func wait(_ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(3)
        while !condition(), Date() < deadline { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(condition(), "Async operation did not settle")
    }

    private func makeModel(in root: URL) throws -> URL {
        let folder = root.appendingPathComponent("model")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("{\"model_type\":\"llama\"}".utf8).write(to: folder.appendingPathComponent("config.json"))
        for name in ["tokenizer.json", "tokenizer_config.json"] {
            try Data("{}".utf8).write(to: folder.appendingPathComponent(name))
        }
        let header = Data("{\"weight\":{\"dtype\":\"F32\",\"shape\":[1],\"data_offsets\":[0,4]}}".utf8)
        var length = UInt64(header.count).littleEndian
        var weights = Data(bytes: &length, count: 8)
        weights.append(header); weights.append(Data(repeating: 0, count: 4))
        try weights.write(to: folder.appendingPathComponent("model.safetensors"))
        return folder
    }
}

private actor TestRuntime: InferenceRuntime {
    let failingJournal: URL?
    /// Holds the first generation until it is cancelled, so a test can stop it without racing its completion.
    let holdsFirstGeneration: Bool
    var generatedCount = 0
    var unloadedCount = 0
    var clearedCount = 0
    var sawPreparedIntent = false
    init(failingJournal: URL?, holdsFirstGeneration: Bool = false) {
        self.failingJournal = failingJournal; self.holdsFirstGeneration = holdsFirstGeneration
    }
    func load(directory: URL) async throws {}
    func generate(prompt: String, settings: InferenceSettings,
                  onEvent: @Sendable (InferenceEvent) async -> Void) async throws {
        generatedCount += 1
        if let root = failingJournal {
            let file = root.appendingPathComponent("operations.json")
            let json = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
            let records = json?["records"] as? [[String: Any]]
            sawPreparedIntent = records?.last?["state"] as? String == "prepared"
            try FileManager.default.moveItem(at: file, to: root.appendingPathComponent("preserved.json"))
            try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        }
        try await Task.sleep(for: holdsFirstGeneration && generatedCount == 1 ? .seconds(60) : .milliseconds(30))
        await onEvent(.text("A local test response"))
        await onEvent(.metrics(InferenceMetrics(tokens: 10, tokensPerSecond: 100, seconds: 0.1, activeBytes: 10, cacheBytes: 5)))
    }
    func clear() async { clearedCount += 1 }
    func unload() async { unloadedCount += 1 }
}

private actor PromptEchoFailureRuntime: InferenceRuntime {
    func load(directory: URL) async throws {}
    func generate(prompt: String, settings: InferenceSettings,
                  onEvent: @Sendable (InferenceEvent) async -> Void) async throws {
        throw ControlError.message("Fixture failure echo: \(prompt)")
    }
    func clear() async {}
    func unload() async {}
}

private final class SiriMutationSpy: @unchecked Sendable {
    enum WriteBehavior: Sendable {
        case succeed, refuse, applyThenThrow
    }

    private let lock = NSLock()
    private var storedValue: Bool
    private var writeBehavior: WriteBehavior
    private var attempts = 0

    init(value: Bool, writeBehavior: WriteBehavior) {
        storedValue = value
        self.writeBehavior = writeBehavior
    }

    var value: Bool {
        lock.lock()
        defer { lock.unlock() }
        return storedValue
    }

    var writeAttempts: Int {
        lock.lock()
        defer { lock.unlock() }
        return attempts
    }

    func setValue(_ value: Bool) {
        lock.lock()
        storedValue = value
        lock.unlock()
    }

    func setWriteBehavior(_ behavior: WriteBehavior) {
        lock.lock()
        writeBehavior = behavior
        lock.unlock()
    }

    func read() -> Bool? { value }

    func write(_ value: Bool) throws {
        lock.lock()
        defer { lock.unlock() }
        attempts += 1
        switch writeBehavior {
        case .succeed:
            storedValue = value
        case .refuse:
            throw ControlError.message("Injected Siri write refusal.")
        case .applyThenThrow:
            storedValue = value
            throw ControlError.message("Injected Siri verification failure.")
        }
    }
}

private final class SiriTestBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value
    init(_ value: Value) { stored = value }
    var value: Value {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
