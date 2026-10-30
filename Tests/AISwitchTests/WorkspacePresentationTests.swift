@testable import AISwitch
@testable import AISwitchCore
import AppKit
import SwiftUI
import XCTest

@MainActor
final class WorkspacePresentationTests: XCTestCase {
    func testFirstObservationWaitsForRecoveryStartupBeforeSavingBaseline() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureExposure: { _ in Self.exposure })
        await model.observeExposure(Self.snapshot)
        XCTAssertTrue(model.canWrite)
        XCTAssertNotNil(model.exposureBaseline)
        XCTAssertNil(model.exposureBaselineProblem, "Recovery initialization must not appear as a storage failure")
    }

    func testFullReachPreservesUnknownWarningAndDormantActivity() {
        var state = Self.exposure
        state.siri = nil
        state.providers = [.init(name: "Provider", appBundleID: nil, features: ["writingTools"], enabled: nil)]
        for source in [ReachSource.siri(state)] + ReachSource.providers(state) {
            let spoken = ReachConnection(source).spoken
            XCTAssertTrue(spoken.contains("Unknown"))
            XCTAssertFalse(spoken.contains("activity Unknown"))
            XCTAssertFalse(spoken.contains("not active"))
        }
        state.siri = false
        XCTAssertTrue(ReachConnection(.siri(state)).spoken.contains("Siri: Off"))
        XCTAssertFalse(ReachConnection(.siri(state)).spoken.contains("not active"))
        let warning = ReachSource(name: "Source", symbol: "sparkles", state: "On · warning active", tone: .warning,
                                  reachLabel: "Reaches", reach: [.init(label: "Writing Tools", symbol: "pencil", tone: .active)])
        XCTAssertFalse(ReachConnection(warning).spoken.contains("not active"))
    }

    func testSourceLimitsTravelWithFullAndCompactAccessibleReadings() {
        for source in ReachSource.all(Self.exposure, warning: false) {
            let limit = source.evidenceNote!
            XCTAssertTrue(ReachConnection(source).spoken.contains(limit))
            XCTAssertTrue(MiniReachRow(source: source).spoken.contains(limit))
            XCTAssertFalse(ReachConnection(source).spoken.contains("not active"))
        }
    }

    func testFullAndCompactSpeechRetainScopeAndCleanSentenceBoundaries() {
        let apple = ReachSource.appleIntelligence(Self.exposure, warning: false)
        let expected = "Apple Intelligence: On. Writing and image settings need separate review. "
            + "Read from an undocumented preference; it doesn't verify feature behavior."
        XCTAssertEqual(ReachConnection(apple).spoken, expected)
        XCTAssertEqual(MiniReachRow(source: apple).spoken, expected, "Compact speech must retain the same material scope")

        for source in ReachSource.all(Self.exposure, warning: false) {
            for spoken in [ReachConnection(source).spoken, MiniReachRow(source: source).spoken] {
                XCTAssertFalse(spoken.contains(".."), spoken)
                XCTAssertFalse(spoken.contains(". ."), spoken)
                XCTAssertTrue(spoken.contains(source.evidenceNote!))
            }
        }
        let unknown = ReachSource(name: "Unbekannt 🌐", symbol: "questionmark", state: "Unknown", tone: .unknown,
                                  reachLabel: nil, reach: [], scope: "What can be checked?")
        XCTAssertEqual(ReachConnection(unknown).spoken, "Unbekannt 🌐: Unknown. What can be checked?")
    }

    func testStandardNamesEveryCountedPreferenceAndEveryManualCheck() {
        var exposure = Self.exposure
        exposure.appleIntelligence = nil
        exposure.siri = nil
        let readings = SettingsMapView.observedPreferences(exposure)
        XCTAssertTrue(readings.contains("Apple Intelligence: Unknown"))
        XCTAssertTrue(readings.contains("Siri: Unknown"))
        XCTAssertTrue(readings.contains("Dictation: On"))
        let topics = PrivacyReviewTopic.pending(in: exposure)
        XCTAssertEqual(topics.reduce(0) { $0 + $1.count(in: exposure) }, 7)
        let actual = Set(topics.flatMap(\.readers))
        let expected = Set(exposure.rows.filter { $0.readerID.needsUserCheck }.map(\.readerID))
        XCTAssertEqual(actual, expected)
        XCTAssertEqual(Set(topics.map(\.id)).count, topics.count)
    }

    func testCapabilityNavigationRevealsItsTaskAndReturnsToFullSection() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false)
        let targets: [String: WorkspaceFocus] = ["system.memory": .memory, "ai.activity": .processes, "ai.preferences": .aiSettings,
                                               "siri.preference": .siri, "helpers.reclaim": .reclamation,
                                               "workload.awake": .keepAwake, "privacy.settings": .permissions]
        for capability in Capabilities.all {
            model.perspective = .standard
            model.openCapability(capability)
            XCTAssertEqual(model.focusedTarget, targets[capability.id])
            XCTAssertEqual(model.section.rawValue, capability.destination)
            if targets[capability.id]?.requiresAdvanced == true { XCTAssertEqual(model.perspective, .advanced) }
            model.showFullSection()
            XCTAssertNil(model.focusedTarget)
            XCTAssertEqual(model.section.rawValue, capability.destination)
        }
        model.perspective = .standard
        model.reveal(.settingsPane(.mail))
        XCTAssertEqual(model.perspective, .standard)
        XCTAssertEqual(model.focusedTarget, .settingsPane(.mail))
        model.show(.overview)
        XCTAssertNil(model.focusedTarget)
        model.reveal(.memory)
        model.requestChangesOnOverview()
        XCTAssertNil(model.focusedTarget, "Reviewing changes must exit a focused Overview task")
    }

    func testReadingDescriptionsRetainLimitsWithoutDuplicatingUnknown() {
        let limitation = SettingsMapView.limitation(.providers)!
        let provider = SettingRow(label: "Provider extension", value: "Installed, not enabled", provenance: .observed,
                                  changed: true, limitation: limitation, showsLimitation: false)
        XCTAssertTrue(provider.spoken.contains(limitation), "A visually shared caveat must qualify every spoken reading")
        XCTAssertTrue(provider.spoken.contains("changed since your last review"))
        let unknown = SettingRow(label: "Dictation", value: "Unknown", provenance: .unknown, changed: false)
        XCTAssertEqual(unknown.spoken, "Dictation: Unknown")
        let check = SettingRow(label: "Writing Tools", value: "Needs checking", provenance: .needsChecking, changed: false,
                               limitation: SettingsMapView.limitation(.writingTools))
        XCTAssertEqual(check.spoken.components(separatedBy: "checking").count - 1, 1)
    }

    func testWorkspaceFitsMinimumWideAndMissingReadingStates() async throws {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureSnapshot: { _ in Self.snapshot }, captureExposure: { _ in Self.exposure })
        model.perspective = .advanced
        model.refresh()
        try await wait { model.canWrite && !model.refreshing }

        for section in WorkspaceSection.allCases {
            model.section = section
            try await inspect(WorkspaceView(model: model), name: section.rawValue.lowercased(), size: .init(width: 840, height: 610))
        }
        model.section = .privacy
        try await inspect(WorkspaceView(model: model), name: "privacy-wide", size: .init(width: 1260, height: 820))
        model.perspective = .standard
        try await inspect(WorkspaceView(model: model), name: "privacy-standard", size: .init(width: 840, height: 610))

        var unknown = Self.exposure
        unknown.appleIntelligence = nil
        unknown.siri = nil
        unknown.providers = nil
        unknown.blockedByProfile = nil
        let unreadable = unknown
        let missingModel = AppModel(journalDirectory: directory.appendingPathComponent("unknown"), defaults: scratchDefaults(), automaticMonitoring: false,
                                    captureSnapshot: { _ in Self.snapshot }, captureExposure: { _ in unreadable })
        missingModel.section = .privacy
        missingModel.refresh()
        try await wait { missingModel.canWrite && !missingModel.refreshing }
        try await inspect(WorkspaceView(model: missingModel), name: "privacy-unknown", size: .init(width: 840, height: 610))
        for target in [WorkspaceFocus.memory, .processes, .settingsPane(.mail), .settingsPane(.intelligenceAndSiri), .keepAwake] {
            model.perspective = .standard
            model.reveal(target)
            try await inspect(WorkspaceView(model: model), name: "focus-\(target.title)", size: .init(width: 840, height: 610))
        }
        let recoveryDirectory = directory.appendingPathComponent("recovery")
        do {
            let journal = try OperationJournal(directory: recoveryDirectory)
            var record = OperationRecord(capability: "siri.preference", title: "Siri preference Off", original: true, intended: false)
            record.state = .applied
            try journal.append(record)
        }
        let recoveryModel = AppModel(journalDirectory: recoveryDirectory, defaults: scratchDefaults(), automaticMonitoring: false,
                                     captureSnapshot: { _ in Self.snapshot }, captureExposure: { _ in Self.exposure })
        recoveryModel.refresh()
        try await wait { recoveryModel.canWrite && !recoveryModel.refreshing }
        XCTAssertTrue(recoveryModel.nextStepLeads)
        try await inspect(WorkspaceView(model: recoveryModel), name: "overview-recovery", size: .init(width: 840, height: 610))
    }

    private func inspect<Content: View>(_ root: Content, name: String, size: NSSize) async throws {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: root
            .environment(\.controlActiveState, .key)
            .background(Color(nsColor: .windowBackgroundColor)))
        window.setContentSize(size)
        window.orderFront(nil)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(150))
        let content = try XCTUnwrap(window.contentView)
        // The minimum is usable workspace content; the native toolbar occupies additional height.
        let chrome = content.bounds.height - window.contentLayoutRect.height
        window.setContentSize(.init(width: size.width, height: size.height + chrome))
        try await Task.sleep(for: .milliseconds(100))
        content.layoutSubtreeIfNeeded()
        XCTAssertLessThanOrEqual(content.fittingSize.width, size.width + 1, "\(name) exceeds the supported width")
        XCTAssertLessThanOrEqual(content.fittingSize.height, size.height + chrome + 1, "\(name) raises the minimum height")
        XCTAssertGreaterThanOrEqual(window.contentLayoutRect.height, size.height - 1)
        guard let path = ProcessInfo.processInfo.environment["AISWITCH_WORKSPACE_CAPTURE_DIR"] else { return }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            content.appearance = NSAppearance(named: appearance)
            try await Task.sleep(for: .milliseconds(100))
            content.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: content.bounds))
            content.cacheDisplay(in: content.bounds, to: bitmap)
            let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try data.write(to: directory.appendingPathComponent("\(name)-\(suffix).png"))
        }
    }

    private func wait(_ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(3)
        while !condition(), Date() < deadline { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(condition())
    }

    nonisolated private static var exposure: ExposureState {
        .init(appleIntelligence: true, siri: false, siriAIBeta: nil, siriAIAppInstalled: false,
              providers: [.init(name: "ChatGPT", appBundleID: "test.provider",
                                features: ["imagePlayground", "shortcuts", "systemAssistant", "visualIntelligence", "writingTools"], enabled: false)],
              siriDataReach: ["Messages", "Phone", "Photos", "Notifications", "Notebook", "Video", "Location", "Media playback"],
              hiddenFromSiriSuggestions: [], dictation: true, siriDataSharing: 2, assetFolders: [])
    }

    nonisolated private static var snapshot: SystemSnapshot {
        .init(date: Date(timeIntervalSince1970: 1_000), processes: [], siri: false, intelligence: true, pressure: .normal,
              physicalMemory: 24 * 1024 * 1024 * 1024, appFootprint: 64 * 1024 * 1024, memoryInUse: 12 * 1024 * 1024 * 1024)
    }
}
