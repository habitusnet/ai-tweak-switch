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
