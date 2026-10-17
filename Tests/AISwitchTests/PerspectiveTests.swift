@testable import AISwitch
@testable import AISwitchCore
import Foundation
import XCTest

@MainActor
final class PerspectiveTests: XCTestCase {
    func testStandardIsDefaultHidesAdvancedSectionsAndIsRemembered() {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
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
        let model = AppModel(journalDirectory: directory, defaults: UserDefaults(suiteName: UUID().uuidString)!,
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
        XCTAssertEqual(model.nextStep, .reviewPrivacy)
        let relaunched = AppModel(journalDirectory: directory, defaults: UserDefaults(suiteName: UUID().uuidString)!,
                                  automaticMonitoring: false, captureExposure: { _ in Self.state(providers: provider.value) })
        // The first model still owns the writer lock; reading the saved review does not need it.
        await relaunched.observeExposure(Self.snapshot)
        XCTAssertFalse(relaunched.baselineRecordedThisSession)
        XCTAssertEqual(relaunched.exposureChanges, [])
    }

    func testUnreadableSourceIsReportedAsUnknownChangeNotOff() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let provider = Locked<[ExposureState.Provider]?>([])
        let model = AppModel(journalDirectory: directory, defaults: UserDefaults(suiteName: UUID().uuidString)!,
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
        XCTAssertTrue(ReachConnection(siri).spoken.hasSuffix("Installed does not mean Siri has used it."),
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
        let model = AppModel(journalDirectory: directory, defaults: UserDefaults(suiteName: UUID().uuidString)!,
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
