@testable import AISwitch
@testable import AISwitchCore
import Foundation
import XCTest

@MainActor
final class GuidedReviewTests: XCTestCase {
    /// Whole seconds only: ConfirmedSettings encodes dates as .iso8601, which drops fractions.
    private static let answered = Date(timeIntervalSince1970: 1_800_000_000)

    func testConfirmedSettingsLoadFailureLeavesObservedReadingsIntact() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: ConfirmedSettings.fileURL(in: directory))
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureExposure: { _ in Self.state(providers: []) }, osBuild: { "26A434" })
        try await wait { model.canWrite }
        await model.observeExposure(Self.snapshot)
        XCTAssertTrue(model.confirmedSettingsLoaded, "The load settles even when the file can't be read")
        XCTAssertNil(model.confirmedSettings, "A corrupt file is not treated as no answers")
        XCTAssertNotNil(model.exposure, "Observed readings survive the load failure")
        XCTAssertTrue(model.confirmedSettingsProblem?.contains("Answering again replaces") ?? false,
                      "The problem says answering again replaces the unreadable answers")
        XCTAssertEqual(try Data(contentsOf: ConfirmedSettings.fileURL(in: directory)), Data("not json".utf8),
                       "An unreadable answers file is left untouched")
        XCTAssertEqual(model.confirmedReaderSet, [], "Unreadable answers confirm nothing")
        XCTAssertEqual(model.exposureSummary?.confirmed, 0)
        XCTAssertEqual(model.exposureSummary?.needsChecking, 7)
        XCTAssertEqual(model.confirmedReviewCounts.confirmed, 0)
        XCTAssertEqual(model.confirmedReviewCounts.remaining, 7)
        XCTAssertNil(model.expiredConfirmationDate)
    }

    func testSummaryCountsConfirmedAnswersFromDisk() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var settings = ConfirmedSettings()
        settings.set(.writingTools, value: true, answered: Self.answered, osBuild: "26A434")
        settings.set(.appAccess, value: false, answered: Self.answered, osBuild: "26A434")
        try settings.save(to: directory)
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureExposure: { _ in Self.state(providers: []) }, osBuild: { "26A434" })
        try await wait { model.canWrite }
        await model.observeExposure(Self.snapshot)
        XCTAssertTrue(model.confirmedSettingsLoaded)
        XCTAssertNil(model.confirmedSettingsProblem)
        XCTAssertEqual(model.confirmation(for: .writingTools), .confirmed(value: true, answered: Self.answered))
        XCTAssertEqual(model.confirmation(for: .appAccess), .confirmed(value: false, answered: Self.answered),
                       "A No/Off answer confirms the setting just as a Yes/On answer does")
        XCTAssertEqual(model.confirmation(for: .mailSummaries), .none, "No answer, no observation: nothing to resolve")
        XCTAssertEqual(model.confirmation(for: .writingTools, observed: true), .none,
                       "An observed reading that matches the answer needs no answer")
        XCTAssertEqual(model.confirmation(for: .writingTools, observed: false), .conflict(answered: Self.answered),
                       "An observed reading that differs stays primary")
        XCTAssertEqual(model.confirmedReaderSet, [.writingTools, .appAccess],
                       "A confirmed false value counts as confirmed")
        XCTAssertEqual(model.exposureSummary?.confirmed, 2)
        XCTAssertEqual(model.exposureSummary?.needsChecking, 5)
        XCTAssertEqual(model.exposureSummary?.observedOn, 1, "Siri still counts as observed")
        XCTAssertEqual(model.exposureSummary?.observedOff, 1, "Apple Intelligence still counts as observed")
        XCTAssertEqual(model.reviewableReaders, ExposureReaderID.allCases.filter(\.needsUserCheck))
        XCTAssertEqual(model.confirmedReviewCounts.confirmed, 2)
        XCTAssertEqual(model.confirmedReviewCounts.remaining, 5)
        XCTAssertNil(model.expiredConfirmationDate)

        // Answers saved on another macOS build stay on disk but no longer apply; the callout uses their date.
        let moved = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureExposure: { _ in Self.state(providers: []) }, osBuild: { "26B999" })
        // The first model still owns the writer lock; reading the saved answers does not need it.
        await moved.observeExposure(Self.snapshot)
        XCTAssertTrue(moved.confirmedSettingsLoaded)
        XCTAssertEqual(moved.confirmation(for: .writingTools), .expired(answered: Self.answered))
        XCTAssertEqual(moved.confirmation(for: .appAccess), .expired(answered: Self.answered))
        XCTAssertEqual(moved.expiredConfirmationDate, Self.answered)
        XCTAssertEqual(moved.confirmedReaderSet, [], "Expired answers confirm nothing")
        XCTAssertEqual(moved.exposureSummary?.confirmed, 0)
        XCTAssertEqual(moved.exposureSummary?.needsChecking, 7)
        XCTAssertEqual(moved.confirmedReviewCounts.confirmed, 0)
        XCTAssertEqual(moved.confirmedReviewCounts.remaining, 7)
        XCTAssertEqual(try ConfirmedSettings.load(from: directory)?.answers.count, 2, "Expired answers stay on disk")
    }

    func testUnreadableBuildLeavesAnswersUnapplied() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var settings = ConfirmedSettings()
        settings.set(.writingTools, value: true, answered: Self.answered, osBuild: "26A434")
        try settings.save(to: directory)
        let unreadable: String? = nil
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureExposure: { _ in Self.state(providers: []) }, osBuild: { unreadable })
        try await wait { model.canWrite }
        await model.observeExposure(Self.snapshot)
        XCTAssertTrue(model.confirmedSettingsLoaded)
        XCTAssertEqual(model.confirmation(for: .writingTools), .unreadableBuild(answered: Self.answered))
        XCTAssertEqual(model.confirmedReaderSet, [], "An unreadable build applies no answers")
        XCTAssertEqual(model.exposureSummary?.confirmed, 0)
        XCTAssertEqual(model.exposureSummary?.needsChecking, 7)
        XCTAssertNil(model.expiredConfirmationDate, "Unreadable is not expired; no expiry callout")
    }

    func testConfirmAndWithdrawPublishOnlyAfterSuccessfulSave() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let confirmedURL = ConfirmedSettings.fileURL(in: directory)
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureExposure: { _ in Self.state(providers: []) }, osBuild: { "26A434" })
        try await wait { model.canWrite }
        await model.observeExposure(Self.snapshot)
        XCTAssertTrue(model.confirmedSettingsLoaded)
        XCTAssertTrue(model.records.isEmpty)

        model.confirm(.mailSummaries, value: true)
        XCTAssertTrue(model.confirmedSettingsSaving, "The save is in flight as soon as confirm returns")
        try await wait { model.confirmedSettings?.answer(for: .mailSummaries) != nil && !model.confirmedSettingsSaving }
        XCTAssertEqual(model.confirmedSettings?.answer(for: .mailSummaries)?.value, true)
        XCTAssertEqual(model.confirmedSettings?.answer(for: .mailSummaries)?.osBuild, "26A434")
        XCTAssertEqual(model.confirmedReaderSet, [.mailSummaries])
        XCTAssertEqual(model.exposureSummary?.confirmed, 1)
        XCTAssertEqual(model.exposureSummary?.needsChecking, 6)
        XCTAssertNil(model.confirmedSettingsProblem)
        XCTAssertEqual(model.messageSeverity, .success, "A saved answer announces success")
        XCTAssertFalse(model.busy)
        XCTAssertTrue(model.canRelease)
        XCTAssertTrue(model.records.isEmpty, "Confirming an answer never creates an operation record")
        XCTAssertTrue(FileManager.default.fileExists(atPath: confirmedURL.path))
        var reloaded = try XCTUnwrap(ConfirmedSettings.load(from: directory))
        XCTAssertEqual(reloaded.answers.count, 1)
        XCTAssertEqual(reloaded.answer(for: .mailSummaries)?.value, true)
        XCTAssertEqual(reloaded.answer(for: .mailSummaries)?.osBuild, "26A434")

        model.confirm(.appAccess, value: false)
        try await wait { model.confirmedSettings?.answer(for: .appAccess) != nil && !model.confirmedSettingsSaving }
        XCTAssertEqual(model.confirmedReaderSet, [.mailSummaries, .appAccess], "A No/Off answer counts as confirmed")

        model.withdraw(.appAccess)
        try await wait { model.confirmedSettings != nil && model.confirmedSettings?.answer(for: .appAccess) == nil && !model.confirmedSettingsSaving }
        XCTAssertEqual(model.confirmedReaderSet, [.mailSummaries], "The withdrawn answer stops applying")
        XCTAssertEqual(model.exposureSummary?.confirmed, 1)
        reloaded = try XCTUnwrap(ConfirmedSettings.load(from: directory))
        XCTAssertEqual(reloaded.answers.count, 1, "The withdrawal reached disk")
        XCTAssertNil(reloaded.answer(for: .appAccess))
        XCTAssertEqual(model.messageSeverity, .success)
        XCTAssertFalse(model.busy)
        XCTAssertTrue(model.canRelease)
        XCTAssertTrue(model.records.isEmpty, "Withdrawing an answer never creates an operation record")
    }

    func testConfirmIsBlockedUntilConfirmedSettingsFinishLoading() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let confirmedURL = ConfirmedSettings.fileURL(in: directory)
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureExposure: { _ in Self.state(providers: []) }, osBuild: { "26A434" })
        try await wait { model.canWrite }
        XCTAssertFalse(model.confirmedSettingsLoaded, "The answer load only finishes with the first observation")
        model.confirm(.mailSummaries, value: true)
        model.withdraw(.mailSummaries)
        XCTAssertFalse(model.confirmedSettingsSaving, "A pre-load attempt starts no save")
        await model.observeExposure(Self.snapshot)
        XCTAssertTrue(model.confirmedSettingsLoaded)
        XCTAssertFalse(FileManager.default.fileExists(atPath: confirmedURL.path),
                       "Blocked attempts never reach disk, so the settling load has nothing newer to overwrite")
        XCTAssertNil(model.confirmedSettings?.answer(for: .mailSummaries))
        model.confirm(.mailSummaries, value: true)
        try await wait { model.confirmedSettings?.answer(for: .mailSummaries) != nil && !model.confirmedSettingsSaving }
        XCTAssertTrue(FileManager.default.fileExists(atPath: confirmedURL.path),
                      "The same confirm succeeds once the load has settled")
    }

    func testUnreadableBuildBlocksNewAnswers() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let confirmedURL = ConfirmedSettings.fileURL(in: directory)
        let unreadable: String? = nil
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureExposure: { _ in Self.state(providers: []) }, osBuild: { unreadable })
        try await wait { model.canWrite }
        await model.observeExposure(Self.snapshot)
        XCTAssertTrue(model.confirmedSettingsLoaded)
        model.confirm(.mailSummaries, value: true)
        model.withdraw(.mailSummaries)
        XCTAssertFalse(model.confirmedSettingsSaving, "An unreadable build starts no save")
        XCTAssertFalse(FileManager.default.fileExists(atPath: confirmedURL.path))
        XCTAssertNil(model.confirmedSettings)
        XCTAssertEqual(model.confirmedReaderSet, [])
        XCTAssertFalse(model.busy)
        XCTAssertTrue(model.canRelease)
        XCTAssertTrue(model.records.isEmpty)
    }

    func testFailedConfirmSavePublishesNothing() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let confirmedURL = ConfirmedSettings.fileURL(in: directory)
        // A directory where the answers file belongs makes every save fail.
        try FileManager.default.createDirectory(at: confirmedURL, withIntermediateDirectories: false)
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureExposure: { _ in Self.state(providers: []) }, osBuild: { "26A434" })
        try await wait { model.canWrite }
        await model.observeExposure(Self.snapshot)
        XCTAssertTrue(model.confirmedSettingsLoaded)
        XCTAssertNotNil(model.confirmedSettingsProblem, "The unreadable path is already a load problem")
        model.confirm(.mailSummaries, value: true)
        XCTAssertTrue(model.confirmedSettingsSaving)
        try await wait { !model.confirmedSettingsSaving }
        XCTAssertNil(model.confirmedSettings?.answer(for: .mailSummaries), "A failed save does not publish")
        XCTAssertNil(model.confirmedSettings, "Prior state, here the unreadable-file nil, is unchanged")
        XCTAssertEqual(model.confirmedReaderSet, [])
        XCTAssertEqual(model.exposureSummary?.confirmed, 0)
        XCTAssertEqual(model.messageSeverity, .failure)
        XCTAssertTrue(model.confirmedSettingsProblem?.contains("could not be saved") ?? false)
        XCTAssertFalse(model.busy)
        XCTAssertTrue(model.canRelease)
        XCTAssertTrue(model.records.isEmpty)
        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: confirmedURL.path, isDirectory: &isDirectory) && isDirectory.boolValue,
                      "The failed save leaves the unreadable path untouched")
    }

    func testFailedWithdrawPreservesTheSavedAnswer() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let confirmedURL = ConfirmedSettings.fileURL(in: directory)
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureExposure: { _ in Self.state(providers: []) }, osBuild: { "26A434" })
        try await wait { model.canWrite }
        await model.observeExposure(Self.snapshot)
        model.confirm(.writingTools, value: true)
        try await wait { model.confirmedSettings?.answer(for: .writingTools) != nil && !model.confirmedSettingsSaving }
        XCTAssertEqual(model.confirmedReaderSet, [.writingTools])
        // The next save fails: the answers path is no longer a regular file.
        try FileManager.default.removeItem(at: confirmedURL)
        try FileManager.default.createDirectory(at: confirmedURL, withIntermediateDirectories: false)
        model.withdraw(.writingTools)
        try await wait { !model.confirmedSettingsSaving }
        XCTAssertEqual(model.confirmedReaderSet, [.writingTools], "A failed withdraw preserves the answer")
        XCTAssertEqual(model.confirmedSettings?.answer(for: .writingTools)?.value, true)
        XCTAssertEqual(model.messageSeverity, .failure)
        XCTAssertFalse(model.busy)
        XCTAssertTrue(model.canRelease)
        XCTAssertTrue(model.records.isEmpty)
    }

    func testUnreadableConfirmedSettingsFileIsReplacedByNextSuccessfulAnswer() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let confirmedURL = ConfirmedSettings.fileURL(in: directory)
        try Data("not json".utf8).write(to: confirmedURL)
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureExposure: { _ in Self.state(providers: []) }, osBuild: { "26A434" })
        try await wait { model.canWrite }
        await model.observeExposure(Self.snapshot)
        XCTAssertTrue(model.confirmedSettingsLoaded)
        XCTAssertNil(model.confirmedSettings)
        XCTAssertNotNil(model.confirmedSettingsProblem)
        model.confirm(.writingTools, value: true)
        try await wait { model.confirmedSettings?.answer(for: .writingTools) != nil && !model.confirmedSettingsSaving }
        XCTAssertNil(model.confirmedSettingsProblem, "A successful save clears the unreadable-file problem")
        XCTAssertEqual(model.confirmedReaderSet, [.writingTools])
        let reloaded = try XCTUnwrap(ConfirmedSettings.load(from: directory))
        XCTAssertEqual(reloaded.answers.count, 1,
                       "The replacement holds only this session's answers; nothing was merged from the unreadable file")
        XCTAssertEqual(reloaded.answer(for: .writingTools)?.value, true)
        XCTAssertEqual(reloaded.answer(for: .writingTools)?.osBuild, "26A434")
        XCTAssertEqual(model.messageSeverity, .success)
    }

    func testConfirmRequiresAReviewableReaderAndWritableStorage() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let confirmedURL = ConfirmedSettings.fileURL(in: directory)
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureExposure: { _ in Self.state(providers: []) }, osBuild: { "26A434" })
        try await wait { model.canWrite }
        await model.observeExposure(Self.snapshot)
        model.confirm(.siri, value: true)
        model.withdraw(.siri)
        XCTAssertFalse(model.confirmedSettingsSaving, "An observable reader never starts an answer save")
        XCTAssertFalse(FileManager.default.fileExists(atPath: confirmedURL.path))
        XCTAssertNil(model.confirmedSettings)

        // A second instance owns no writer lock, so it cannot save answers either.
        let locked = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                              captureExposure: { _ in Self.state(providers: []) }, osBuild: { "26A434" })
        await locked.observeExposure(Self.snapshot)
        XCTAssertFalse(locked.canWrite, "The first instance owns the writer lock")
        locked.confirm(.mailSummaries, value: true)
        XCTAssertFalse(locked.confirmedSettingsSaving)
        XCTAssertFalse(FileManager.default.fileExists(atPath: confirmedURL.path))
        XCTAssertNil(locked.confirmedSettings)
    }

    func testOverlappingConfirmIsDroppedWhileASaveRuns() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureExposure: { _ in Self.state(providers: []) }, osBuild: { "26A434" })
        try await wait { model.canWrite }
        await model.observeExposure(Self.snapshot)
        model.confirm(.mailSummaries, value: true)
        XCTAssertTrue(model.confirmedSettingsSaving, "The first save is in flight")
        model.confirm(.writingTools, value: true)
        try await wait { model.confirmedSettings?.answer(for: .mailSummaries) != nil && !model.confirmedSettingsSaving }
        XCTAssertNil(model.confirmedSettings?.answer(for: .writingTools), "The overlapping confirm was dropped, not queued")
        let reloaded = try XCTUnwrap(ConfirmedSettings.load(from: directory))
        XCTAssertEqual(reloaded.answers.count, 1)
        // The flag releases: a later confirm proceeds.
        model.confirm(.writingTools, value: true)
        try await wait { model.confirmedSettings?.answer(for: .writingTools) != nil && !model.confirmedSettingsSaving }
        XCTAssertEqual(model.confirmedReaderSet, [.mailSummaries, .writingTools])
    }

    func testFinalizationFailureLeavesPriorBytesAndPublishedStateUnchanged() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let confirmedURL = ConfirmedSettings.fileURL(in: directory)
        var prior = ConfirmedSettings()
        prior.set(.writingTools, value: true, answered: Self.answered, osBuild: "26A434")
        try prior.save(to: directory)
        let priorBytes = try Data(contentsOf: confirmedURL)
        // The save seam fails inside finalization, after the new content is fully written; the performer's
        // encoding mirrors ConfirmedSettings.save, whose file is outside this fix's scope.
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureExposure: { _ in Self.state(providers: []) }, osBuild: { "26A434" },
                             saveConfirmedSettings: { settings, directory in
                                 let encoder = JSONEncoder()
                                 encoder.dateEncodingStrategy = .iso8601
                                 encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                                 try AppDataFile.save(try encoder.encode(settings), to: ConfirmedSettings.fileURL(in: directory),
                                                      finalize: { _ in throw CocoaError(.fileWriteNoPermission) })
                             })
        try await wait { model.canWrite }
        await model.observeExposure(Self.snapshot)
        XCTAssertEqual(model.confirmedReaderSet, [.writingTools], "The seeded answer loaded")

        model.confirm(.mailSummaries, value: true)
        try await wait { !model.confirmedSettingsSaving }
        XCTAssertEqual(model.confirmedReaderSet, [.writingTools], "A save failing after the write publishes nothing")
        XCTAssertNil(model.confirmedSettings?.answer(for: .mailSummaries))
        XCTAssertEqual(model.messageSeverity, .failure)
        XCTAssertTrue(model.confirmedSettingsProblem?.contains("could not be saved") ?? false)
        XCTAssertEqual(try Data(contentsOf: confirmedURL), priorBytes, "The prior file is byte-identical after the failed save")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted(),
                       ["confirmed-settings.json", "exposure-baseline.json", "writer.lock"], "No temporary file remains")
        XCTAssertFalse(model.busy)
        XCTAssertTrue(model.canRelease)
        XCTAssertTrue(model.records.isEmpty)
    }

    func testPublicationWaitsForTheSaveToFinish() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let confirmedURL = ConfirmedSettings.fileURL(in: directory)
        // The gate holds the write after it starts, so the pending window is observable rather than racy.
        let entered = expectation(description: "The save started")
        let release = DispatchSemaphore(value: 0)
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureExposure: { _ in Self.state(providers: []) }, osBuild: { "26A434" },
                             saveConfirmedSettings: { settings, directory in
                                 entered.fulfill()
                                 release.wait()
                                 try settings.save(to: directory)
                             })
        try await wait { model.canWrite }
        await model.observeExposure(Self.snapshot)

        model.confirm(.mailSummaries, value: true)
        XCTAssertTrue(model.confirmedSettingsSaving)
        await fulfillment(of: [entered], timeout: 3)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertNil(model.confirmedSettings, "Nothing publishes while the write is pending")
        XCTAssertEqual(model.confirmedReaderSet, [])
        XCTAssertEqual(model.exposureSummary?.confirmed, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: confirmedURL.path))
        XCTAssertTrue(model.confirmedSettingsSaving)

        release.signal()
        try await wait { model.confirmedSettings?.answer(for: .mailSummaries) != nil && !model.confirmedSettingsSaving }
        XCTAssertEqual(model.confirmedReaderSet, [.mailSummaries], "Publication follows the completed save")
        XCTAssertEqual(model.exposureSummary?.confirmed, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: confirmedURL.path))
        XCTAssertEqual(model.messageSeverity, .success)
    }

    func testEverySavedAnswerAnnounces() async throws {
        continueAfterFailure = false  // each step's announcements are indexed by the next
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var announcements: [(text: String, severity: MessageSeverity)] = []
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureExposure: { _ in Self.state(providers: []) }, osBuild: { "26A434" },
                             announcementSink: { text, severity in announcements.append((text, severity)) })
        try await wait { model.canWrite }
        await model.observeExposure(Self.snapshot)
        XCTAssertEqual(announcements.map(\.text), [], "Loading announces nothing")

        model.confirm(.mailSummaries, value: true)
        try await wait { model.confirmedSettings?.answer(for: .mailSummaries) != nil && !model.confirmedSettingsSaving }
        try await wait { announcements.count == 1 }
        model.confirm(.mailSummaries, value: true)
        try await wait { !model.confirmedSettingsSaving }
        try await wait { announcements.count == 2 }
        XCTAssertEqual(announcements[1].text, announcements[0].text,
                       "Re-saving the identical answer repeats the text but must still announce")
        model.confirm(.writingTools, value: true)
        try await wait { model.confirmedSettings?.answer(for: .writingTools) != nil && !model.confirmedSettingsSaving }
        try await wait { announcements.count == 3 }
        XCTAssertNotEqual(announcements[2].text, announcements[0].text, "Each saved answer names its setting")
        XCTAssertTrue(announcements[0].text.contains("Mail summaries and smart replies"))
        XCTAssertTrue(announcements[2].text.contains("Writing Tools"))
        model.withdraw(.mailSummaries)
        try await wait { model.confirmedSettings?.answer(for: .mailSummaries) == nil && !model.confirmedSettingsSaving }
        try await wait { announcements.count == 4 }
        XCTAssertEqual(announcements.map(\.severity), [.success, .success, .success, .success],
                       "Every saved change announces exactly once")
    }

    private static let snapshot = SystemSnapshot(date: Date(), processes: [], siri: true, intelligence: false,
                                                 pressure: .normal, physicalMemory: 0, appFootprint: nil)

    nonisolated private static func state(providers: [ExposureState.Provider]?) -> ExposureState {
        ExposureState(appleIntelligence: false, siri: true, siriAIBeta: "notYetQueued", siriAIAppInstalled: true,
                      providers: providers, siriDataReach: ["Messages"], hiddenFromSiriSuggestions: [])
    }

    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    }

    private func wait(_ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(3)
        while !condition(), Date() < deadline { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(condition(), "Async operation did not settle")
    }
}
