@testable import AISwitch
@testable import AISwitchCore
import AISwitchInference
import Foundation
import XCTest

@MainActor
final class UpdaterModelTests: XCTestCase {
    private let validKey = Data(repeating: 9, count: 32).base64EncodedString()

    func testIdleModelDoesNotBlockAnUpdate() async throws {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false)
        try await wait { model.canWrite }
        XCTAssertNil(model.updateInstallBlocker)
    }

    func testGenerationBlocksAnUpdateUntilItSettles() async throws {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(runtime: HeldRuntime(), journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false)
        try await wait { model.canWrite }
        model.importModel(from: try makeModel(in: directory)); try await wait { !model.busy }
        model.loadModel(); try await wait { !model.busy }
        model.prompt = "Hold"; model.generate()
        try await wait { model.inferencePhase == .generating }
        let blocker = try XCTUnwrap(model.updateInstallBlocker)
        XCTAssertTrue(blocker.contains("generating"), blocker)

        // Sparkle's relaunch is postponed while generation runs, and the kept handler is not released.
        let updater = SoftwareUpdater(defaults: scratchDefaults(), infoDictionary: [:], blocker: { model.updateInstallBlocker })
        var installed = false
        XCTAssertTrue(updater.postponeRelaunch { installed = true })
        XCTAssertTrue(updater.hasPostponedInstall)
        updater.installPostponedUpdate()
        XCTAssertFalse(installed, "Install never resumes while work runs")

        model.stop(); try await wait { !model.busy }
        XCTAssertNil(model.updateInstallBlocker)
        updater.installPostponedUpdate()
        XCTAssertTrue(installed)
        XCTAssertFalse(updater.hasPostponedInstall)
        model.unload(); try await wait { !model.busy }
    }

    func testBuildWithoutKeyNeverStartsTheUpdater() {
        let updater = SoftwareUpdater(defaults: scratchDefaults(), infoDictionary: ["SUFeedURL": UpdateConfiguration.publishedFeedURL.absoluteString],
                                      blocker: { nil })
        updater.setConsent(.allowed)
        XCTAssertFalse(updater.isStarted)
        XCTAssertEqual(updater.checkDisabledReason, UpdateConfiguration.noKeyReason)
        XCTAssertFalse(updater.checkForUpdates(), "No check is attempted")
    }

    func testConsentIsAskedFirstAndKeptInDefaults() {
        let defaults = scratchDefaults()
        let info: [String: Any] = ["SUFeedURL": UpdateConfiguration.publishedFeedURL.absoluteString, "SUPublicEDKey": validKey]
        // The controller factory stands in for Sparkle, so the test never contacts the feed.
        var started = 0
        let updater = SoftwareUpdater(defaults: defaults, infoDictionary: info, blocker: { nil }, startUpdater: { _ in started += 1 })
        XCTAssertEqual(updater.consent, .unanswered)
        XCTAssertFalse(updater.isStarted)
        XCTAssertEqual(updater.checkDisabledReason, UpdatePolicy.consentReason)
        XCTAssertEqual(started, 0, "Nothing starts before the person answers")
        updater.setConsent(.declined)
        XCTAssertEqual(started, 0)
        updater.setConsent(.allowed)
        XCTAssertEqual(started, 1)
        XCTAssertTrue(updater.isStarted)
        XCTAssertNil(updater.checkDisabledReason)
        XCTAssertFalse(updater.automaticChecks, "Automatic checks stay off until turned on")
        updater.setAutomaticChecks(true)
        XCTAssertTrue(SoftwareUpdater(defaults: defaults, infoDictionary: info, blocker: { nil }, startUpdater: { _ in }).automaticChecks)
        updater.setConsent(.declined)
        XCTAssertFalse(updater.automaticChecks)
        XCTAssertEqual(UpdatePreferences(defaults: defaults).consent, .declined)
    }

    /// R16 (eng review 2026-11-29): Sparkle finds the delegate methods by their Objective-C names.
    func testSparkleSeesTheDelegateMethods() {
        let updater = SoftwareUpdater(defaults: scratchDefaults(), infoDictionary: [:], blocker: { nil }, startUpdater: { _ in })
        for name in ["updater:mayPerformUpdateCheck:error:",
                     "updaterShouldPromptForPermissionToCheckForUpdates:",
                     "updater:shouldPostponeRelaunchForUpdate:untilInvokingBlock:"] {
            XCTAssertTrue(updater.responds(to: NSSelectorFromString(name)), name)
        }
    }

    func testAutomaticChecksStayOffWithoutConsent() {
        let defaults = scratchDefaults()
        let info: [String: Any] = ["SUFeedURL": UpdateConfiguration.publishedFeedURL.absoluteString, "SUPublicEDKey": validKey]
        let updater = SoftwareUpdater(defaults: defaults, infoDictionary: info, blocker: { nil }, startUpdater: { _ in })
        updater.setAutomaticChecks(true)
        XCTAssertFalse(updater.automaticChecks, "refused before the person allows update checks")
        XCTAssertFalse(UpdatePreferences(defaults: defaults).automaticChecks)
        updater.setConsent(.declined)
        updater.setAutomaticChecks(true)
        XCTAssertFalse(updater.automaticChecks)
    }

    func testCheckForUpdatesWithoutAControllerStartsNothing() {
        let info: [String: Any] = ["SUFeedURL": UpdateConfiguration.publishedFeedURL.absoluteString, "SUPublicEDKey": validKey]
        // The injected starter never creates Sparkle's controller, as when starting failed.
        let updater = SoftwareUpdater(defaults: scratchDefaults(), infoDictionary: info, blocker: { nil }, startUpdater: { _ in })
        updater.setConsent(.allowed)
        XCTAssertNil(updater.checkDisabledReason)
        XCTAssertFalse(updater.checkForUpdates(), "no controller, so no check is claimed")
    }

    func testCheckRefusalMatchesConsent() throws {
        let info: [String: Any] = ["SUFeedURL": UpdateConfiguration.publishedFeedURL.absoluteString, "SUPublicEDKey": validKey]
        let updater = SoftwareUpdater(defaults: scratchDefaults(), infoDictionary: info, blocker: { nil }, startUpdater: { _ in })
        XCTAssertThrowsError(try updater.permitCheck())
        updater.setConsent(.allowed)
        XCTAssertNoThrow(try updater.permitCheck())
        updater.setConsent(.declined)
        XCTAssertThrowsError(try updater.permitCheck())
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

/// Holds every generation until it is cancelled.
private actor HeldRuntime: InferenceRuntime {
    func load(directory: URL) async throws {}
    func generate(prompt: String, settings: InferenceSettings,
                  onEvent: @Sendable (InferenceEvent) async -> Void) async throws {
        try await Task.sleep(for: .seconds(60))
    }
    func clear() async {}
    func unload() async {}
}
