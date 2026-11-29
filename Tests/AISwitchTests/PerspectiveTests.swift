@testable import AISwitch
@testable import AISwitchCore
import Foundation
import XCTest

@MainActor
final class PerspectiveTests: XCTestCase {
    func testStandardIsDefaultHidesAdvancedSectionsAndIsRemembered() {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let defaults = scratchDefaults()
        let model = AppModel(journalDirectory: directory, defaults: defaults, automaticMonitoring: false)
        XCTAssertEqual(model.perspective, .standard)
        XCTAssertEqual(model.visibleSections, [.overview, .privacy, .history])

        model.show(.localAI)
        XCTAssertEqual(model.perspective, .advanced, "Navigating to a hidden section switches to Advanced")
        XCTAssertEqual(model.section, .localAI)
        XCTAssertEqual(model.visibleSections, WorkspaceSection.allCases)

        model.perspective = .standard
        XCTAssertEqual(model.section, .overview, "A section hidden by Standard falls back to Overview")
        model.section = .history
        model.perspective = .advanced
        XCTAssertEqual(model.section, .history, "A section visible in both perspectives is kept")

        let relaunched = AppModel(journalDirectory: directory, defaults: defaults, automaticMonitoring: false)
        XCTAssertEqual(relaunched.perspective, .advanced)
    }

    func testFirstObservationRecordsBaselineAndLaterChangesStayUntilReviewed() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let provider = Locked<[ExposureState.Provider]?>([])
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(),
                             automaticMonitoring: false, captureExposure: { _ in Self.state(providers: provider.value) })
        try await wait { model.canWrite }

        await model.observeExposure(Self.snapshot)
        XCTAssertTrue(model.baselineRecordedThisSession)
        XCTAssertNotNil(try ExposureBaseline.load(from: directory))
        XCTAssertEqual(model.exposureChanges, [])

        provider.value = [.init(name: "ChatGPT", appBundleID: "com.openai.chat", features: ["writingTools"], enabled: true)]
        await model.observeExposure(Self.snapshot)
        XCTAssertEqual(model.exposureChanges.map(\.label), ["Outside AI providers", "ChatGPT extension", "ChatGPT can be used in"])
        XCTAssertEqual(model.exposureChanges.map(\.kind), [.changed, .added, .added])
        XCTAssertEqual(model.exposureChanges.first?.after, "ChatGPT")
        XCTAssertEqual(model.nextStep, .reviewChanges, "Pending changes become the next step")
        XCTAssertEqual(model.exposureChangeGroups.map(\.title), ["Outside AI providers"])
        XCTAssertEqual(model.exposureChangeGroups.first?.items.map(\.nested), [false, true, true], "Provider detail nests under the provider")
        await model.observeExposure(Self.snapshot)
        XCTAssertEqual(model.exposureChanges.count, 3, "Changes stay listed until the user reviews them")

        model.markExposureReviewed()
        try await wait { model.exposureChanges.isEmpty }
        XCTAssertTrue(model.reviewedThisSession)
        XCTAssertEqual(model.nextStep, .nothingPending)
        let relaunched = AppModel(journalDirectory: directory, defaults: scratchDefaults(),
                                  automaticMonitoring: false, captureExposure: { _ in Self.state(providers: provider.value) })
        // The first model still owns the writer lock; reading the saved review does not need it.
        await relaunched.observeExposure(Self.snapshot)
        XCTAssertFalse(relaunched.baselineRecordedThisSession)
        XCTAssertEqual(relaunched.exposureChanges, [])
    }

    func testReviewIsPendingForChangesABaselineProblemOrNewReadings() async throws {
        // Changes.
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let provider = Locked<[ExposureState.Provider]?>([])
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(),
                             automaticMonitoring: false, captureExposure: { _ in Self.state(providers: provider.value) })
        try await wait { model.canWrite }
        await model.observeExposure(Self.snapshot)
        XCTAssertFalse(model.exposureReviewPending)
        provider.value = nil
        await model.observeExposure(Self.snapshot)
        XCTAssertTrue(model.exposureReviewPending)
        XCTAssertEqual(model.nextStep, .reviewChanges)

        // A baseline that can't be read.
        let corrupt = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: corrupt) }
        try FileManager.default.createDirectory(at: corrupt, withIntermediateDirectories: true)
        try Data("{".utf8).write(to: ExposureBaseline.fileURL(in: corrupt))
        let problem = AppModel(journalDirectory: corrupt, defaults: scratchDefaults(),
                               automaticMonitoring: false, captureExposure: { _ in Self.state(providers: []) })
        try await wait { problem.canWrite }
        await problem.observeExposure(Self.snapshot)
        XCTAssertTrue(problem.exposureChanges.isEmpty)
        XCTAssertTrue(problem.exposureReviewPending)

        // New readings only: a build 11 review, with nothing else changed.
        let upgraded = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: upgraded) }
        try FileManager.default.createDirectory(at: upgraded, withIntermediateDirectories: true)
        let rows = Self.state(providers: []).rows.filter { ExposureReaderID.v1(label: $0.label) != nil }
            .map { ["label": $0.label, "value": $0.value] }
        let v1: [String: Any] = ["version": 1, "reviewed": "2026-10-16T00:30:37Z", "osVersion": "27.0.1", "rows": rows]
        try JSONSerialization.data(withJSONObject: v1).write(to: ExposureBaseline.fileURL(in: upgraded))
        let enrolling = AppModel(journalDirectory: upgraded, defaults: scratchDefaults(),
                                 automaticMonitoring: false, captureExposure: { _ in Self.state(providers: []) })
        try await wait { enrolling.canWrite }
        await enrolling.observeExposure(Self.snapshot)
        XCTAssertEqual(enrolling.exposureChanges, [], "The upgrade reports no changes")
        XCTAssertEqual(enrolling.uncomparedLabels, ["Download server set by a profile", "RemoveMacAI marker", "Privacy restrictions set by a profile", "Dictation",
                                                    "Improve Siri & Dictation"], "Named in map order, unreadable rows excluded")
        XCTAssertTrue(enrolling.exposureReviewPending)
        XCTAssertEqual(enrolling.nextStep, .reviewChanges)
        enrolling.markExposureReviewed()
        try await wait { enrolling.exposureBaseline?.version == 2 }
        XCTAssertTrue(enrolling.uncomparedReaders.isEmpty)
        XCTAssertFalse(enrolling.exposureReviewPending)
        XCTAssertEqual(enrolling.enrolledThisSession, 5)
    }

    func testSettingRowsNameWhereEachReadingComesFrom() {
        var state = Self.state(providers: nil)
        state.downloadOverrides = ["FM_GenerativeModels"]
        let provenance = Dictionary(state.rows.map { ($0.label, Provenance.of($0)) }, uniquingKeysWith: { first, _ in first })
        XCTAssertEqual(provenance["Siri"], .observed)
        XCTAssertEqual(provenance["Outside AI providers"], .unknown)
        XCTAssertEqual(provenance["Writing Tools"], .needsChecking)
        XCTAssertEqual(provenance["Download server set by a profile"], .profile)
        XCTAssertEqual(provenance["Restricted by a configuration profile"], .observed, "No restriction found is observed, not set by a profile")
        XCTAssertNotNil(SettingsMapView.limitation(.writingTools))
        XCTAssertEqual(Provenance.needsChecking.symbol, "magnifyingglass")

        // Profile readings say "Set by a profile" only when something was found (design D16).
        func profileProvenance(_ change: (inout ExposureState) -> Void) -> [String: Provenance] {
            var state = Self.state(providers: [])
            change(&state)
            return Dictionary(state.rows.map { ($0.label, Provenance.of($0)) }, uniquingKeysWith: { first, _ in first })
        }
        XCTAssertEqual(profileProvenance { $0.downloadOverrides = nil }["Download server set by a profile"], .unknown)
        XCTAssertEqual(profileProvenance { $0.downloadOverrides = [] }["Download server set by a profile"], .observed)
        XCTAssertEqual(profileProvenance { $0.blockedByProfile = nil }["Restricted by a configuration profile"], .unknown)
        XCTAssertEqual(profileProvenance { $0.blockedByProfile = ["Genmoji"] }["Restricted by a configuration profile"], .profile)
        XCTAssertEqual(profileProvenance { $0.removeMacAIMarker = true }["RemoveMacAI marker"], .profile)
        XCTAssertEqual(profileProvenance { $0.removeMacAIMarker = false }["RemoveMacAI marker"], .observed)
        XCTAssertEqual(profileProvenance { $0.removeMacAIMarker = nil }["RemoveMacAI marker"], .unknown)
        let privacy = "Privacy restrictions set by a profile"
        XCTAssertEqual(profileProvenance { $0.privacyRestrictions = ["Dictation"] }[privacy], .profile)
        XCTAssertEqual(profileProvenance { $0.privacyRestrictions = [] }[privacy], .observed)
        XCTAssertEqual(profileProvenance { $0.privacyRestrictions = nil }[privacy], .unknown)
    }

    func testNotificationClickBeforeTheWindowExistsLeadsWithChangesAndReviewsNothing() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(),
                             automaticMonitoring: false, captureExposure: { _ in Self.state(providers: []) })
        try await wait { model.canWrite }
        await model.observeExposure(Self.snapshot)
        let saved = try Data(contentsOf: ExposureBaseline.fileURL(in: directory))
        model.section = .privacy
        XCTAssertNil(model.openWorkspace, "No window has appeared yet")
        model.requestChangesOnOverview()
        XCTAssertEqual(model.section, .overview)
        XCTAssertTrue(model.changesRequested)
        XCTAssertTrue(model.takeChangesRequest(), "The workspace takes the request when it appears")
        XCTAssertFalse(model.takeChangesRequest(), "Once")
        XCTAssertFalse(model.reviewedThisSession)
        XCTAssertEqual(try Data(contentsOf: ExposureBaseline.fileURL(in: directory)), saved, "Taking the request reviews nothing")
    }

    func testUnreadableSourceIsReportedAsUnknownChangeNotOff() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let provider = Locked<[ExposureState.Provider]?>([])
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(),
                             automaticMonitoring: false, captureExposure: { _ in Self.state(providers: provider.value) })
        try await wait { model.canWrite }
        await model.observeExposure(Self.snapshot)
        provider.value = nil
        await model.observeExposure(Self.snapshot)
        XCTAssertEqual(model.exposureChanges, [.init(kind: .changed, label: "Outside AI providers", before: "None", after: "Unknown")])
    }

    func testListChangesShowOnlyWhatWasAddedOrRemoved() {
        let features = ExposureChange(kind: .changed, label: "ChatGPT can be used in", before: "Siri, Writing Tools", after: "Siri, Shortcuts")
        XCTAssertEqual(WhatChangedView.listDelta(features)?.added, ["Shortcuts"])
        XCTAssertEqual(WhatChangedView.listDelta(features)?.removed, ["Writing Tools"])
        let fromNone = ExposureChange(kind: .changed, label: "Outside AI providers", before: "None", after: "ChatGPT")
        XCTAssertEqual(WhatChangedView.listDelta(fromNone)?.added, ["ChatGPT"])
        XCTAssertNil(WhatChangedView.listDelta(.init(kind: .changed, label: "Outside AI providers", before: "None", after: "Unknown")),
                     "Unknown keeps its wording rather than reading as a removal")
        XCTAssertNil(WhatChangedView.listDelta(.init(kind: .changed, label: "ChatGPT extension", before: "Enabled", after: "Installed, not enabled")),
                     "A single reading with a comma is not a list")
    }

    func testWarningIsInTheStateTextNotOnlyTheSymbol() {
        let state = Self.state(providers: [])
        XCTAssertEqual(ReachSource.appleIntelligence(state, warning: true).state, "Off · warning active")
        XCTAssertEqual(ReachSource.appleIntelligence(state, warning: false).state, "Off")
        XCTAssertEqual(ExposureMapView.state(nil, warning: false), "Unknown", "Unknown is never coerced to Off")
    }

    func testReachCaveatIsSpokenAndCountsCarryAUnit() {
        let siri = ReachSource.siri(Self.state(providers: []))
        XCTAssertTrue(ReachConnection(siri).spoken.contains("Installed does not mean Siri has used it."),
                      "The caveat the chips show on hover reaches VoiceOver")
        XCTAssertEqual(siri.reachCount(1), "1 area")
        let provider = ReachSource.providers(Self.state(providers: [.init(name: "P", appBundleID: nil, features: [], enabled: true)]))[0]
        XCTAssertNil(provider.reachNote)
        XCTAssertEqual(provider.reachCount(5), "5 features")
    }

    func testCorruptBaselineIsNotTreatedAsNoChanges() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: ExposureBaseline.fileURL(in: directory))
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(),
                             automaticMonitoring: false, captureExposure: { _ in Self.state(providers: []) })
        try await wait { model.canWrite }
        await model.observeExposure(Self.snapshot)
        XCTAssertNotNil(model.exposureBaselineProblem)
        XCTAssertNil(model.exposureBaseline)
        XCTAssertEqual(try Data(contentsOf: ExposureBaseline.fileURL(in: directory)), Data("not json".utf8), "Corrupt file is not overwritten automatically")

        model.markExposureReviewed()
        try await wait { model.exposureBaseline != nil }
        XCTAssertNil(model.exposureBaselineProblem)
    }

    /// Apple Intelligence reads Off here, so the AI-On warning never reaches the real notification center.
    func testUndeliveredChangeSetIsAttemptedOnce() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let defaults = scratchDefaults()
        let provider = Locked<[ExposureState.Provider]?>([])
        let model = AppModel(journalDirectory: directory, defaults: defaults,
                             automaticMonitoring: false, captureExposure: { _ in Self.state(providers: provider.value) })
        try await wait { model.canWrite }
        model.keepOff = true
        await model.observeExposure(Self.snapshot)
        provider.value = [.init(name: "ChatGPT", appBundleID: "com.openai.chat", features: ["writingTools"], enabled: true)]
        for _ in 0..<2 {
            await model.observeExposure(Self.snapshot)
            await model.runAlerts()
        }
        // Test mode never delivers; the held change set must still be recorded as tried, so it isn't retried.
        var gate = try JSONDecoder().decode(ExposureAlertGate.self, from: try XCTUnwrap(defaults.data(forKey: "exposureAlertGate")))
        _ = gate.step(aiOn: false, changes: model.exposureChanges)
        XCTAssertEqual(gate.step(aiOn: false, changes: model.exposureChanges).changes, [])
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

private final class Locked<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value
    init(_ value: Value) { stored = value }
    var value: Value {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
