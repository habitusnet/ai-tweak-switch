@testable import AISwitch
@testable import AISwitchCore
import Foundation
import XCTest

/// Records commands and answers with a scripted result; never prompts.
private final class FakeAuthorizer: AdminAuthorizing, @unchecked Sendable {
    private let lock = NSLock()
    private var _commands: [AdminCommand] = []
    let result: AdminRunResult
    init(_ result: AdminRunResult) { self.result = result }
    var commands: [AdminCommand] { lock.lock(); defer { lock.unlock() }; return _commands }
    func run(_ command: AdminCommand) -> AdminRunResult {
        lock.lock(); _commands.append(command); lock.unlock()
        return result
    }
}

@MainActor
final class AdminActionsTests: XCTestCase {
    private let identity = ProcessIdentity(uid: 262, startedSeconds: 10, startedMicroseconds: 1)
    private var target: ProcInfo {
        ProcInfo(pid: 777, name: "TGOnDeviceInferenceProviderService", feature: .intelligence, footprint: nil, identity: identity)
    }

    private func makeModel(_ authorizer: any AdminAuthorizing, directory: URL) -> AppModel {
        let saved = identity, name = target.name
        let admin = AdminActions(authorizer: authorizer, allowlist: [name],
                                 lookup: ProcessLookup(identity: { _ in saved }, name: { _ in name }))
        return AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                        captureSnapshot: { _ in SystemSnapshot(date: Date(), processes: [], siri: nil, intelligence: nil,
                                                                pressure: .unknown, physicalMemory: 0, appFootprint: nil) },
                        captureExposure: { _ in ExposureState(appleIntelligence: nil, siri: nil, siriAIBeta: nil, siriAIAppInstalled: false,
                                                              providers: [], siriDataReach: [], hiddenFromSiriSuggestions: []) },
                        adminActions: admin)
    }

    private func tempDirectory() -> URL {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }

    func testIsolatedModelNeverPrompts() async throws {
        let model = AppModel(journalDirectory: tempDirectory(), defaults: scratchDefaults(), automaticMonitoring: false)
        XCTAssertTrue(model.admin.authorizer is RefusingAdminAuthorizer)
        XCTAssertEqual(model.admin.allowlist, Catalog.adminReclaimable)
    }

    func testQuitIsRecordedBeforeAndAfter() async throws {
        let auth = FakeAuthorizer(.completed(output: ""))
        let model = makeModel(auth, directory: tempDirectory())
        try await wait { model.canWrite }
        model.askToQuitAsAdmin(target)
        try await wait { !model.busy }
        XCTAssertEqual(auth.commands, [.terminatePID(777)])
        let record = try XCTUnwrap(model.records.first { $0.capability == "helpers.adminQuit" })
        XCTAssertEqual(record.state, .completed)
        XCTAssertTrue(record.detail.contains("Termination requested"))
        XCTAssertEqual(model.admin.quitResults[777], .requested)
    }

    func testCancelledPromptChangesNothingAndSaysSo() async throws {
        let auth = FakeAuthorizer(.cancelled)
        let model = makeModel(auth, directory: tempDirectory())
        try await wait { model.canWrite }
        model.askToQuitAsAdmin(target)
        try await wait { !model.busy }
        let record = try XCTUnwrap(model.records.first { $0.capability == "helpers.adminQuit" })
        XCTAssertEqual(record.state, .cancelled)
        XCTAssertTrue(model.message.contains("Cancelled. Nothing changed."))
    }

    func testQuitNeedsWritableRecoveryHistory() async throws {
        let auth = FakeAuthorizer(.completed(output: ""))
        let model = makeModel(auth, directory: tempDirectory())
        // Before the journal opens, canAct is false: nothing is asked.
        model.askToQuitAsAdmin(target)
        XCTAssertTrue(auth.commands.isEmpty)
    }

    func testProfileNamesStayInMemoryOnly() async throws {
        let xml = ConfigurationProfilesFixture.xml
        let auth = FakeAuthorizer(.completed(output: xml))
        let directory = tempDirectory()
        let model = makeModel(auth, directory: directory)
        try await wait { model.canWrite }
        await model.admin.readProfileNames(allowed: model.canRelease)
        XCTAssertEqual(auth.commands, [.readConfigurationProfiles])
        guard case .shown(let profiles, _) = model.admin.profileNames else { return XCTFail("\(model.admin.profileNames)") }
        XCTAssertEqual(profiles.map(\.displayName), ["Corp AI Policy"])
        XCTAssertEqual(model.admin.profiles(restricting: "Writing Tools").map(\.displayName), ["Corp AI Policy"])
        XCTAssertTrue(model.records.isEmpty, "Reading changes nothing and creates no operation record")
        model.previewExport()
        try await wait { model.exportPreview != nil }
        XCTAssertFalse(model.exportPreview?.contains("Corp") == true)
        for file in (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [] {
            let text = (try? String(contentsOf: directory.appendingPathComponent(file), encoding: .utf8)) ?? ""
            XCTAssertFalse(text.contains("Corp"), file)
        }
        model.admin.hideProfileNames()
        XCTAssertEqual(model.admin.profileNames, .hidden)
    }

    func testProfileReadOutcomes() async throws {
        for (result, expected) in [(AdminRunResult.cancelled, AdminActions.ProfileNames.cancelled),
                                   (.completed(output: "garbage"), .unreadable),
                                   (.failed(.timedOut), .failed("The password request timed out. Nothing was read."))] {
            let model = makeModel(FakeAuthorizer(result), directory: tempDirectory())
            await model.admin.readProfileNames(allowed: true)
            XCTAssertEqual(model.admin.profileNames, expected)
        }
        let blocked = FakeAuthorizer(.completed(output: ""))
        let model = makeModel(blocked, directory: tempDirectory())
        await model.admin.readProfileNames(allowed: false)
        XCTAssertTrue(blocked.commands.isEmpty)
        XCTAssertEqual(AdminActions.ProfileNames.cancelled.message, "Cancelled. Nothing was read.")
    }

    private func wait(_ condition: @escaping () -> Bool, timeout: TimeInterval = 5) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < deadline else { return XCTFail("Timed out") }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
    }
}

enum ConfigurationProfilesFixture {
    static let xml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <plist version="1.0"><dict><key>_computerLevel</key><array><dict>
    <key>ProfileDisplayName</key><string>Corp AI Policy</string>
    <key>ProfileIdentifier</key><string>com.example.policy</string>
    <key>ProfileItems</key><array><dict>
    <key>PayloadType</key><string>com.apple.applicationaccess</string>
    <key>PayloadContent</key><dict><key>allowWritingTools</key><false/></dict>
    </dict></array></dict></array></dict></plist>
    """
}
