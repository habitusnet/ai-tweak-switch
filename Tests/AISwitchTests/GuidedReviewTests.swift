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

    func testDiagnosticExportIncludesConfirmedSettingsWithoutPrivateContent() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = try await makeModel(directory: directory, currentBuild: "26A434",
                                        answers: [(.writingTools, true, "26A434"), (.appAccess, false, "26A434")])
        model.prompt = "Private draft \(UUID().uuidString)"
        model.previewExport()
        try await wait { model.exportPreview != nil }
        let text = try XCTUnwrap(model.exportPreview)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        let confirmed = try XCTUnwrap(json["confirmedSettings"] as? [String: Any],
                                      "Saved answers join the diagnostic preview")
        XCTAssertEqual(Set(confirmed.keys), ["answers"],
                       "Only the answers export: no version or storage-UID envelope")
        let answers = try XCTUnwrap(confirmed["answers"] as? [String: [String: Any]])
        XCTAssertEqual(Set(answers.keys), [ExposureReaderID.writingTools.rawValue, ExposureReaderID.appAccess.rawValue],
                       "Answers are keyed by their reader IDs")
        let answer = try XCTUnwrap(answers[ExposureReaderID.writingTools.rawValue])
        XCTAssertEqual(answer["value"] as? Bool, true)
        XCTAssertEqual(answer["osBuild"] as? String, "26A434")
        XCTAssertEqual(answer["answered"] as? String, "2027-01-15T08:00:00Z",
                       "The whole-second saved date encodes as this exact ISO-8601 string")
        XCTAssertEqual(Set(answer.keys), ["value", "answered", "osBuild"],
                       "Only the approved answer data exports")
        XCTAssertEqual(answers[ExposureReaderID.appAccess.rawValue]?["value"] as? Bool, false,
                       "A No/Off answer exports too")
        XCTAssertEqual(answers[ExposureReaderID.appAccess.rawValue]?["answered"] as? String, "2027-01-15T08:00:00Z")
        XCTAssertFalse(text.contains(model.prompt))
        XCTAssertFalse(text.contains(directory.path))

        // Without saved answers the export carries no confirmed-settings block at all.
        let emptyDirectory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: emptyDirectory) }
        let unanswered = try await makeModel(directory: emptyDirectory, currentBuild: "26A434")
        unanswered.previewExport()
        try await wait { unanswered.exportPreview != nil }
        let emptyText = try XCTUnwrap(unanswered.exportPreview)
        let emptyJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(emptyText.utf8)) as? [String: Any])
        XCTAssertNil(emptyJSON["confirmedSettings"], "No saved answers, no confirmed-settings block")
    }

    func testReviewStepsMatchTheSevenManualCheckReadersInMapOrder() {
        XCTAssertEqual(GuidedReviewSession.steps, ExposureReaderID.allCases.filter(\.needsUserCheck))
        XCTAssertEqual(GuidedReviewSession.steps,
                       [.notificationSummaries, .mailSummaries, .safariSummaries, .writingTools,
                        .imageCreation, .intelligenceReport, .appAccess],
                       "The seven manual-check readers in stable map order; adding or reordering one must be deliberate")
    }

    func testSessionResumeSkipBackAndAdvanceRules() {
        var session = GuidedReviewSession(answered: [])
        XCTAssertEqual(session.current, .notificationSummaries)
        XCTAssertEqual(session.stepNumber, 1)
        XCTAssertTrue(session.isFirst)
        XCTAssertTrue(session.visited.isEmpty)
        XCTAssertEqual(session.index, 0)

        // A fresh session starts at the first step without a live saved answer.
        XCTAssertEqual(GuidedReviewSession(answered: [.notificationSummaries]).current, .mailSummaries)
        XCTAssertEqual(GuidedReviewSession(answered: [.notificationSummaries, .mailSummaries]).index, 2)
        XCTAssertEqual(GuidedReviewSession(answered: Set(GuidedReviewSession.steps)).current, .notificationSummaries,
                       "With every step answered, a fresh session starts over so the answers can be reviewed")

        // Advancing records the visit and stops at the last step.
        session.markVisitedAndAdvance()
        XCTAssertEqual(session.visited, [.notificationSummaries])
        XCTAssertEqual(session.current, .mailSummaries)
        XCTAssertEqual(session.stepNumber, 2)
        XCTAssertFalse(session.isFirst)
        var last = GuidedReviewSession(answered: [])
        for _ in 0..<6 { last.markVisitedAndAdvance() }
        XCTAssertEqual(last.current, .appAccess)
        last.markVisitedAndAdvance()
        XCTAssertEqual(last.current, .appAccess, "Advance stays on the last step")
        XCTAssertEqual(last.stepNumber, 7)
        XCTAssertEqual(last.visited, Set(GuidedReviewSession.steps))

        // Back moves one step, never revokes a visit, and stops at the first step.
        session.back()
        XCTAssertEqual(session.current, .notificationSummaries)
        XCTAssertEqual(session.visited, [.notificationSummaries], "Back keeps the visited set")
        session.back()
        XCTAssertEqual(session.current, .notificationSummaries, "Back stops at the first step")
        XCTAssertTrue(session.isFirst)

        // A reopened sheet resumes at the first unvisited step.
        var resumed = GuidedReviewSession(answered: [])
        resumed.markVisitedAndAdvance()
        resumed.markVisitedAndAdvance()
        resumed.back()
        resumed.resume(resolved: [])
        XCTAssertEqual(resumed.current, .safariSummaries, "Resume lands on the first unvisited step, not the backed-to step")

        // With every step visited, it resumes at the first unresolved step.
        var allVisited = GuidedReviewSession(answered: [])
        for _ in 0..<7 { allVisited.markVisitedAndAdvance() }
        allVisited.resume(resolved: [.notificationSummaries, .mailSummaries])
        XCTAssertEqual(allVisited.current, .safariSummaries, "All steps visited: resume lands on the first unresolved step")

        // With nothing left to resolve, it starts over.
        allVisited.resume(resolved: Set(GuidedReviewSession.steps))
        XCTAssertEqual(allVisited.current, .notificationSummaries)
        XCTAssertTrue(allVisited.isFirst)
    }

    func testGuidedReviewResumesAtFirstUnansweredRow() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var settings = ConfirmedSettings()
        settings.set(.notificationSummaries, value: true, answered: Self.answered, osBuild: "26A434")
        settings.set(.mailSummaries, value: false, answered: Self.answered, osBuild: "26A434")
        try settings.save(to: directory)
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureExposure: { _ in Self.state(providers: []) }, osBuild: { "26A434" })
        try await wait { model.canWrite }
        await model.observeExposure(Self.snapshot)
        XCTAssertEqual(model.confirmedReaderSet, [.notificationSummaries, .mailSummaries])
        XCTAssertNil(model.guidedReview, "No review sheet is open before the review starts")

        model.openGuidedReview()
        XCTAssertEqual(model.guidedReview?.current, .safariSummaries) // two saved answers
        XCTAssertEqual(model.guidedReview?.stepNumber, 3)
        XCTAssertTrue(model.guidedReview?.visited.isEmpty ?? false, "Visited state is session-only and never restored from disk")
        model.closeGuidedReview()
        XCTAssertNil(model.guidedReview)

        // An answer saved on another macOS build is expired, not live, so its row is not skipped.
        let olderDirectory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: olderDirectory) }
        try FileManager.default.createDirectory(at: olderDirectory, withIntermediateDirectories: true)
        var expired = ConfirmedSettings()
        expired.set(.notificationSummaries, value: true, answered: Self.answered, osBuild: "26B999")
        try expired.save(to: olderDirectory)
        let moved = AppModel(journalDirectory: olderDirectory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureExposure: { _ in Self.state(providers: []) }, osBuild: { "26A434" })
        try await wait { moved.canWrite }
        await moved.observeExposure(Self.snapshot)
        XCTAssertEqual(moved.confirmedReaderSet, [])
        moved.openGuidedReview()
        XCTAssertEqual(moved.guidedReview?.current, .notificationSummaries,
                       "An expired answer is not a live saved answer; its row is reviewed again")
        moved.closeGuidedReview()
    }

    func testGuidedReviewAnswerSkipBackAndReopenResume() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let confirmedURL = ConfirmedSettings.fileURL(in: directory)
        // The gate holds the first answer's write after it starts, so the save-then-advance order is
        // observable rather than racy.
        let gate = SaveGate()
        let entered = expectation(description: "The answer save started")
        let release = DispatchSemaphore(value: 0)
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureExposure: { _ in Self.state(providers: []) }, osBuild: { "26A434" },
                             saveConfirmedSettings: { settings, directory in
                                 if gate.holdsWrites { entered.fulfill(); release.wait() }
                                 try settings.save(to: directory)
                             })
        try await wait { model.canWrite }
        await model.observeExposure(Self.snapshot)
        model.openGuidedReview()
        XCTAssertEqual(model.guidedReview?.current, .notificationSummaries)

        // Skip records the visit without writing anything.
        model.guidedReviewSkip()
        XCTAssertEqual(model.guidedReview?.current, .mailSummaries)
        XCTAssertFalse(model.confirmedSettingsSaving, "Skip starts no save")
        XCTAssertFalse(FileManager.default.fileExists(atPath: confirmedURL.path), "Skip wrote nothing")

        // The answer saves first; the position advances only once the save publishes.
        model.guidedReviewAnswer(true)
        await fulfillment(of: [entered], timeout: 3)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(model.guidedReview?.current, .mailSummaries, "The position waits for the save to finish")
        XCTAssertTrue(model.confirmedSettingsSaving)
        XCTAssertNil(model.confirmedSettings?.answer(for: .mailSummaries))
        model.guidedReviewSkip()
        model.guidedReviewBack()
        XCTAssertEqual(model.guidedReview?.current, .mailSummaries, "Navigation is inert while a save runs")
        gate.holdsWrites = false
        release.signal()
        try await wait { model.guidedReview?.current == .safariSummaries && !model.confirmedSettingsSaving }
        XCTAssertEqual(model.confirmedSettings?.answer(for: .mailSummaries)?.value, true)
        XCTAssertEqual(model.confirmedReaderSet, [.mailSummaries])

        // Done for Now closes the sheet but keeps the session; reopening resumes at the first
        // unvisited step. A fresh session would start over at the unanswered Notification summaries.
        model.closeGuidedReview()
        XCTAssertNil(model.guidedReview)
        model.openGuidedReview()
        XCTAssertEqual(model.guidedReview?.current, .safariSummaries,
                       "The retained session resumes at the first unvisited step")
        XCTAssertEqual(model.guidedReview?.visited, [.notificationSummaries, .mailSummaries])

        // Back preserves the saved answer, and opening an already-open sheet leaves the position alone.
        model.guidedReviewBack()
        XCTAssertEqual(model.guidedReview?.current, .mailSummaries)
        XCTAssertEqual(model.confirmedSettings?.answer(for: .mailSummaries)?.value, true, "Back never discards a saved answer")
        model.openGuidedReview()
        XCTAssertEqual(model.guidedReview?.current, .mailSummaries, "Opening an already-open sheet does not move the position")
        model.closeGuidedReview()
    }

    func testGuidedReviewNotSureWithdrawsOnlyAfterASuccessfulSave() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let confirmedURL = ConfirmedSettings.fileURL(in: directory)
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureExposure: { _ in Self.state(providers: []) }, osBuild: { "26A434" })
        try await wait { model.canWrite }
        await model.observeExposure(Self.snapshot)
        model.openGuidedReview()
        XCTAssertEqual(model.guidedReview?.current, .notificationSummaries)

        // Not sure on an unanswered step advances without any I/O.
        model.guidedReviewNotSure()
        XCTAssertEqual(model.guidedReview?.current, .mailSummaries)
        XCTAssertFalse(model.confirmedSettingsSaving, "No saved answer to withdraw: no save runs")
        XCTAssertFalse(FileManager.default.fileExists(atPath: confirmedURL.path))
        XCTAssertNil(model.confirmedSettings?.answer(for: .notificationSummaries))

        // Answer the first step, then withdraw it through Not sure: the position advances after the save.
        model.guidedReviewBack()
        model.guidedReviewAnswer(true)
        try await wait { model.guidedReview?.current == .mailSummaries && !model.confirmedSettingsSaving }
        XCTAssertEqual(model.confirmedSettings?.answer(for: .notificationSummaries)?.value, true)
        model.guidedReviewBack()
        XCTAssertEqual(model.guidedReview?.current, .notificationSummaries)
        model.guidedReviewNotSure()
        XCTAssertTrue(model.confirmedSettingsSaving, "Not sure on an answered step withdraws it first")
        try await wait { model.guidedReview?.current == .mailSummaries && !model.confirmedSettingsSaving }
        XCTAssertNil(model.confirmedSettings?.answer(for: .notificationSummaries), "The withdrawn answer is gone")
        XCTAssertEqual(model.confirmedReaderSet, [])
        let reloaded = try XCTUnwrap(ConfirmedSettings.load(from: directory))
        XCTAssertTrue(reloaded.answers.isEmpty, "The withdrawal reached disk")

        // Answer again, then break storage: a failed withdrawal leaves the answer and the position alone.
        model.guidedReviewBack()
        model.guidedReviewAnswer(false)
        try await wait { model.guidedReview?.current == .mailSummaries && !model.confirmedSettingsSaving }
        XCTAssertEqual(model.confirmedSettings?.answer(for: .notificationSummaries)?.value, false)
        try FileManager.default.removeItem(at: confirmedURL)
        try FileManager.default.createDirectory(at: confirmedURL, withIntermediateDirectories: false)
        model.guidedReviewBack()
        model.guidedReviewNotSure()
        try await wait { !model.confirmedSettingsSaving }
        XCTAssertEqual(model.guidedReview?.current, .notificationSummaries) // failed withdrawal stays put
        XCTAssertEqual(model.confirmedSettings?.answer(for: .notificationSummaries)?.value, false,
                       "A failed withdrawal preserves the saved answer")
        XCTAssertEqual(model.messageSeverity, .failure)
        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: confirmedURL.path, isDirectory: &isDirectory) && isDirectory.boolValue,
                      "The failed save leaves the unreadable path untouched")

        // A failed answer save keeps the position too.
        model.guidedReviewAnswer(true)
        try await wait { !model.confirmedSettingsSaving }
        XCTAssertEqual(model.guidedReview?.current, .notificationSummaries, "A failed answer save stays put")
        XCTAssertEqual(model.confirmedSettings?.answer(for: .notificationSummaries)?.value, false)
        model.closeGuidedReview()
    }

    func testGuidedReviewDisabledReasons() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureExposure: { _ in Self.state(providers: []) }, osBuild: { "26A434" })
        try await wait { model.canWrite }
        XCTAssertTrue(model.guidedReviewDisabledReason?.contains("loading") ?? false,
                      "The review cannot open before the answer load settles")
        model.openGuidedReview()
        XCTAssertNil(model.guidedReview)
        await model.observeExposure(Self.snapshot)
        XCTAssertNil(model.guidedReviewDisabledReason)
        model.openGuidedReview()
        XCTAssertNotNil(model.guidedReview)
        model.closeGuidedReview()
        XCTAssertNil(model.guidedReview)

        // An unreadable macOS build blocks the review: no answer could be saved.
        let noBuildDirectory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: noBuildDirectory) }
        try FileManager.default.createDirectory(at: noBuildDirectory, withIntermediateDirectories: true)
        let unreadable: String? = nil
        let noBuild = AppModel(journalDirectory: noBuildDirectory, defaults: scratchDefaults(), automaticMonitoring: false,
                               captureExposure: { _ in Self.state(providers: []) }, osBuild: { unreadable })
        try await wait { noBuild.canWrite }
        await noBuild.observeExposure(Self.snapshot)
        XCTAssertTrue(noBuild.guidedReviewDisabledReason?.contains("macOS build") ?? false)
        noBuild.openGuidedReview()
        XCTAssertNil(noBuild.guidedReview) // unreadable build blocks opening

        // Storage another instance owns blocks the review.
        let locked = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                              captureExposure: { _ in Self.state(providers: []) }, osBuild: { "26A434" })
        await locked.observeExposure(Self.snapshot)
        XCTAssertFalse(locked.canWrite, "The first instance owns the writer lock")
        XCTAssertTrue(locked.guidedReviewDisabledReason?.contains("Recovery storage") ?? false)
        locked.openGuidedReview()
        XCTAssertNil(locked.guidedReview)
    }

    func testGuidedReviewEntryCopyAndAvailability() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureExposure: { _ in Self.state(providers: []) }, osBuild: { "26A434" })
        try await wait { model.canWrite }
        await model.observeExposure(Self.snapshot)

        XCTAssertEqual(GuidedReviewEntry.summary(confirmed: 1, remaining: 6),
                       "1 of 7 settings confirmed · 6 still need checking")
        XCTAssertTrue(GuidedReviewEntry.expiryCallout(latest: Self.answered).contains("expired"))
        XCTAssertNil(model.guidedReviewDisabledReason)
    }

    func testSettingRowShowsConfirmedProvenanceAndKeepsObservedPrimaryOnConflict() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = try await makeModel(directory: directory, currentBuild: "26A434",
                                        answers: [(.writingTools, true, "26A434"), (.appAccess, false, "26A434")])

        let confirmedRow = SettingsMapView.settingRow(for: observedRow("Needs checking"), in: model, changed: false)
        XCTAssertEqual(confirmedRow.value, "On")
        XCTAssertEqual(confirmedRow.provenance, .confirmed)
        XCTAssertEqual(confirmedRow.confirmationDate, Self.answered)
        XCTAssertTrue(confirmedRow.spoken.contains("you confirmed"))
        XCTAssertTrue(confirmedRow.spoken.contains(Self.answered.formatted(date: .abbreviated, time: .shortened)))

        let appAccess = ExposureState.Section.Row(readerID: .appAccess, label: "Siri app learning",
                                                  value: "Needs checking", nested: false)
        let falseAnswerRow = SettingsMapView.settingRow(for: appAccess, in: model, changed: false)
        XCTAssertEqual(falseAnswerRow.value, "No", "A false answer uses the reader's No label, not On/Off or a missing value")
        XCTAssertEqual(falseAnswerRow.provenance, .confirmed)
        XCTAssertTrue(falseAnswerRow.spoken.hasPrefix("Siri app learning: No"))
        XCTAssertTrue(falseAnswerRow.spoken.contains("you confirmed"))

        let conflictRow = SettingsMapView.settingRow(for: observedRow("Off"), in: model, changed: false)
        XCTAssertEqual(conflictRow.value, "Off")
        XCTAssertEqual(conflictRow.provenance, .observed)
        XCTAssertEqual(conflictRow.conflictDate, Self.answered)
        XCTAssertNil(conflictRow.confirmationDate)
        XCTAssertTrue(conflictRow.spoken.hasPrefix("Writing Tools: Off"))
        XCTAssertTrue(conflictRow.spoken.contains("differs from your answer"))
        XCTAssertFalse(conflictRow.spoken.contains("can't read"))

        let equalRow = SettingsMapView.settingRow(for: observedRow("On"), in: model, changed: false)
        XCTAssertEqual(equalRow.value, "On")
        XCTAssertEqual(equalRow.provenance, .observed)
        XCTAssertNil(equalRow.confirmationDate)
        XCTAssertNil(equalRow.conflictDate)
        XCTAssertFalse(equalRow.spoken.contains("Needs checking"))
        XCTAssertFalse(equalRow.spoken.contains("can't read"))

        let expiredDirectory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: expiredDirectory) }
        let expired = try await makeModel(directory: expiredDirectory, currentBuild: "26A434",
                                          answers: [(.writingTools, true, "26B999")])
        let expiredRow = SettingsMapView.settingRow(for: observedRow("On"), in: expired, changed: false)
        XCTAssertEqual(expiredRow.value, "On", "An observation supersedes answer expiry")
        XCTAssertEqual(expiredRow.provenance, .observed)
        XCTAssertNil(expiredRow.confirmationDate)
        XCTAssertNil(expiredRow.conflictDate)

        let unreadableDirectory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: unreadableDirectory) }
        let unreadable = try await makeModel(directory: unreadableDirectory, currentBuild: nil,
                                             answers: [(.writingTools, true, "26A434")])
        let unreadableRow = SettingsMapView.settingRow(for: observedRow("On"), in: unreadable, changed: false)
        XCTAssertEqual(unreadableRow.value, "On", "An observation supersedes an unreadable answer build")
        XCTAssertEqual(unreadableRow.provenance, .observed)
        XCTAssertNil(unreadableRow.confirmationDate)
        XCTAssertNil(unreadableRow.conflictDate)
    }

    func testReviewTopicsExcludeConfirmedReaders() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = try await makeModel(directory: directory, currentBuild: "26A434",
                                        answers: [(.writingTools, false, "26A434"), (.appAccess, false, "26A434")])
        let exposure = try XCTUnwrap(model.exposure)
        let allSeven: Set<ExposureReaderID> = [.notificationSummaries, .mailSummaries, .safariSummaries,
                                               .writingTools, .imageCreation, .intelligenceReport, .appAccess]

        XCTAssertEqual(model.confirmedReaderSet, [.writingTools, .appAccess], "False answers still exclude resolved checks")
        let topics = PrivacyReviewTopic.pending(in: exposure, excluding: model.confirmedReaderSet)
        XCTAssertEqual(topics.map(\.id), [.screenTime, .notifications, .mail, .safari, .privacy])
        XCTAssertEqual(topics.map { $0.count(in: exposure, excluding: model.confirmedReaderSet) }, [1, 1, 1, 1, 1])
        XCTAssertTrue(PrivacyReviewTopic.pending(in: exposure, excluding: allSeven).isEmpty)
        XCTAssertTrue(PrivacyReviewTopic.pending(in: exposure).allSatisfy { $0.count(in: exposure, excluding: allSeven) == 0 })
    }

    func testGuidedReviewObservedConflictKeepsObservedValuePrimary() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = try await makeModel(directory: directory, currentBuild: "26A434",
                                        answers: [(.writingTools, true, "26A434")])
        let row = observedRow("Off")

        let resolution = GuidedReviewSheet.confirmation(for: .writingTools, row: row, in: model)
        XCTAssertEqual(resolution, .conflict(answered: Self.answered))
        XCTAssertEqual(GuidedReviewEntry.conflictCount(in: model, rows: [row]), 1)
        XCTAssertEqual(GuidedReviewSheet.stateValue(.writingTools, row: row, resolution: resolution), "Off")
        XCTAssertTrue(GuidedReviewSheet.stateDetail(.writingTools, row: row, resolution: resolution,
                                                    hasSavedAnswer: true).contains("observed reading stays primary"))
    }

    func testGuidedReviewObservedEqualShowsObservedNormally() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = try await makeModel(directory: directory, currentBuild: "26A434",
                                        answers: [(.writingTools, true, "26A434")])
        let row = observedRow("On")

        let resolution = GuidedReviewSheet.confirmation(for: .writingTools, row: row, in: model)
        XCTAssertEqual(resolution, .none)
        XCTAssertEqual(GuidedReviewSheet.stateValue(.writingTools, row: row, resolution: resolution), "On")
        let detail = GuidedReviewSheet.stateDetail(.writingTools, row: row, resolution: resolution, hasSavedAnswer: true)
        XCTAssertTrue(detail.contains("matches your saved answer"))
        XCTAssertFalse(detail.contains("Needs checking"))
    }

    func testGuidedReviewObservedWithoutAnswerNeverSaysSettingCannotBeRead() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = try await makeModel(directory: directory, currentBuild: "26A434")
        let row = observedRow("On")

        let resolution = GuidedReviewSheet.confirmation(for: .writingTools, row: row, in: model)
        XCTAssertEqual(resolution, .none)
        XCTAssertEqual(GuidedReviewSheet.stateValue(.writingTools, row: row, resolution: resolution), "On")
        let detail = GuidedReviewSheet.stateDetail(.writingTools, row: row, resolution: resolution, hasSavedAnswer: false)
        XCTAssertFalse(detail.contains("can't read"))
        XCTAssertTrue(detail.contains("Observed directly"))
    }

    func testGuidedReviewNilObservationRetainsNeedsChecking() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = try await makeModel(directory: directory, currentBuild: "26A434")
        let row = observedRow("Needs checking")

        let resolution = GuidedReviewSheet.confirmation(for: .writingTools, row: row, in: model)
        XCTAssertEqual(resolution, .none)
        XCTAssertEqual(GuidedReviewSheet.stateValue(.writingTools, row: row, resolution: resolution), "Needs checking")
        XCTAssertTrue(GuidedReviewSheet.stateDetail(.writingTools, row: row, resolution: resolution,
                                                    hasSavedAnswer: false).contains("can't read"))
    }

    func testGuidedReviewObservationSupersedesExpiryAndUnreadableBuild() async throws {
        let expiredDirectory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: expiredDirectory) }
        let expired = try await makeModel(directory: expiredDirectory, currentBuild: "26A434",
                                          answers: [(.writingTools, true, "26B999")])
        let row = observedRow("On")
        let expiredResolution = GuidedReviewSheet.confirmation(for: .writingTools, row: row, in: expired)
        XCTAssertEqual(expiredResolution, .none)
        XCTAssertEqual(GuidedReviewSheet.stateValue(.writingTools, row: row, resolution: expiredResolution), "On")
        XCTAssertNil(GuidedReviewEntry.expiryDate(in: expired, rows: [row]))
        XCTAssertEqual(GuidedReviewEntry.expiryDate(in: expired, rows: [observedRow("Needs checking")]), Self.answered)

        let unreadableDirectory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: unreadableDirectory) }
        let unreadable = try await makeModel(directory: unreadableDirectory, currentBuild: nil,
                                             answers: [(.writingTools, true, "26A434")])
        let unreadableResolution = GuidedReviewSheet.confirmation(for: .writingTools, row: row, in: unreadable)
        XCTAssertEqual(unreadableResolution, .none)
        XCTAssertEqual(GuidedReviewSheet.stateValue(.writingTools, row: row, resolution: unreadableResolution), "On")
    }

    func testGuidedReviewEntryPresentsDisabledReason() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = try await makeModel(directory: directory, currentBuild: nil)
        let entry = GuidedReviewEntry(model: model)

        XCTAssertEqual(entry.disabledReasonText, "The macOS build could not be read, so answers cannot be saved.")
    }

    private func makeModel(directory: URL, currentBuild: String?,
                           answers: [(reader: ExposureReaderID, value: Bool, build: String)] = []) async throws -> AppModel {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if !answers.isEmpty {
            var settings = ConfirmedSettings()
            for answer in answers {
                settings.set(answer.reader, value: answer.value, answered: Self.answered, osBuild: answer.build)
            }
            try settings.save(to: directory)
        }
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureExposure: { _ in Self.state(providers: []) }, osBuild: { currentBuild })
        try await wait { model.canWrite }
        await model.observeExposure(Self.snapshot)
        return model
    }

    private func observedRow(_ value: String) -> ExposureState.Section.Row {
        ExposureState.Section.Row(readerID: .writingTools, label: "Writing Tools", value: value, nested: false)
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

/// A mutable flag the @Sendable save seam can read; tests flip it only between settled saves, so the
/// test flow itself orders every read and write.
private final class SaveGate: @unchecked Sendable {
    var holdsWrites = true
}
