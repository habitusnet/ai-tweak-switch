@testable import AISwitch
@testable import AISwitchCore
import AppKit
import Combine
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

    /// Every published change re-lays out the window; an idle refresh with unchanged readings must publish
    /// only the new snapshot (qualification B12.2: visible idle CPU).
    func testIdleRefreshWithUnchangedReadingsPublishesOnce() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureSnapshot: { _ in Self.snapshot }, captureExposure: { _ in Self.exposure })
        model.refresh()
        try await wait { model.canWrite && !model.refreshing && model.exposure != nil }
        try await Task.sleep(for: .milliseconds(100))
        var published = 0
        let observation = model.objectWillChange.sink { published += 1 }
        defer { observation.cancel() }
        model.refresh()
        try await wait { !model.refreshing }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(published, 1, "only the new snapshot should publish")
    }

    /// The 30-second permission check reassigned three published values even when unchanged, adding six
    /// window layouts a minute (qualification 2026-11-27: Standard idle 1.12% against <1%).
    func testUnchangedPermissionReadingDoesNotPublish() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false)
        model.applyPermissionReading(login: .notRegistered, notification: .allowed, deliveryEnabled: true)
        var published = 0
        let observation = model.objectWillChange.sink { published += 1 }
        defer { observation.cancel() }
        model.applyPermissionReading(login: .notRegistered, notification: .allowed, deliveryEnabled: true)
        XCTAssertEqual(published, 0, "an unchanged reading must not re-lay out the window")
        model.applyPermissionReading(login: .notRegistered, notification: .denied, deliveryEnabled: true)
        XCTAssertEqual(published, 1, "a changed reading still publishes")
        XCTAssertEqual(model.notificationPermission, .denied)
    }

    /// top(1) costs ~0.8 s of CPU per run, so helper memory is sampled on demand (qualification B12.2b).
    func testHelperMemoryIsSampledOnlyOnDemand() {
        XCTAssertFalse(AppModel.samplesHelperMemory(measuring: false, wasMeasuring: false, userInitiated: true, hasHelperSample: false))
        XCTAssertTrue(AppModel.samplesHelperMemory(measuring: true, wasMeasuring: true, userInitiated: false, hasHelperSample: false), "no sample yet")
        XCTAssertTrue(AppModel.samplesHelperMemory(measuring: true, wasMeasuring: false, userInitiated: false, hasHelperSample: true), "Advanced came on screen")
        XCTAssertTrue(AppModel.samplesHelperMemory(measuring: true, wasMeasuring: true, userInitiated: true, hasHelperSample: true), "Refresh")
        XCTAssertFalse(AppModel.samplesHelperMemory(measuring: true, wasMeasuring: true, userInitiated: false, hasHelperSample: true), "periodic tick")
        XCTAssertEqual(AppModel.refreshInterval(onScreen: true, advanced: false), 5)
        XCTAssertEqual(AppModel.refreshInterval(onScreen: true, advanced: true), 15, "Advanced redraws more per refresh")
        XCTAssertEqual(AppModel.refreshInterval(onScreen: false, advanced: true), 30)
    }

    /// ⌘R pressed while an automatic refresh runs used to be queued without its user intent, then dropped
    /// because the fresh snapshot was under 4 s old. Two presses during one refresh still make one follow-up.
    func testRefreshRequestedDuringAutomaticRefreshRunsAsUserInitiated() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let gate = CaptureGate()
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureSnapshot: { _ in gate.capture(Self.snapshot) }, captureExposure: { _ in Self.exposure })
        model.refresh()
        try await wait { gate.calls == 1 }
        model.refresh(userInitiated: true)
        model.refresh(userInitiated: true)
        gate.open()
        try await wait { gate.calls == 2 && !model.refreshing }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(gate.calls, 2, "presses during one refresh coalesce into one user-initiated follow-up")
    }

    func testHelperSampleTimeIsShownWhenOlderThanTheSnapshot() {
        var value = Self.snapshot
        XCTAssertNil(AppModel.helperSampleCaption(value), "no helper sample")
        value.helperFootprintsDate = value.date
        XCTAssertNil(AppModel.helperSampleCaption(value), "sampled with this snapshot")
        value.helperFootprintsDate = value.date.addingTimeInterval(-60)
        let caption = AppModel.helperSampleCaption(value)
        XCTAssertTrue(caption?.hasPrefix("Helpers sampled ") ?? false)
        XCTAssertTrue(caption?.hasSuffix("; Refresh samples again") ?? false)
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

    func testUnknownReachIsDrawnApartFromOff() {
        var state = Self.exposure
        state.siriDataReach = ["Messages"]
        state.siri = nil
        state.providers = [.init(name: "Provider", appBundleID: nil, features: ["writingTools"], enabled: nil)]
        for source in [ReachSource.siri(state)] + ReachSource.providers(state) {
            XCTAssertEqual(source.tone, .unknown)
            XCTAssertFalse(source.reach.isEmpty)
            XCTAssertTrue(source.reach.allSatisfy { $0.tone == .unknown }, "Unknown reach must not be drawn as Off")
        }
        state.siri = false
        state.providers = [.init(name: "Provider", appBundleID: nil, features: ["writingTools"], enabled: false)]
        for source in [ReachSource.siri(state)] + ReachSource.providers(state) {
            XCTAssertTrue(source.reach.allSatisfy { $0.tone == .dormant })
        }
        state.siri = true
        XCTAssertTrue(ReachSource.siri(state).reach.allSatisfy { $0.tone == .active })
        // The stroke patterns differ, so the shape tells Unknown, Off, and On apart, not only the words.
        XCTAssertNotEqual(ReachTone.unknown.dash(3), ReachTone.dormant.dash(3))
        XCTAssertFalse(ReachTone.unknown.dash(3).isEmpty)
        XCTAssertTrue(ReachTone.active.dash(3).isEmpty)
        XCTAssertEqual(ReachTone.warning.reach, .dormant)
    }

    func testSiriActionNeverImpliesAValueItCouldNotRead() {
        XCTAssertEqual(WorkspaceView.siriActionTitle(true), "Set Siri Preference Off…")
        XCTAssertEqual(WorkspaceView.siriActionTitle(false), "Set Siri Preference On…")
        XCTAssertEqual(WorkspaceView.siriActionTitle(nil), "Change Siri Preference…")
        XCTAssertFalse(WorkspaceView.siriExplanation.contains("readback"), "Plain language, no jargon")
        XCTAssertTrue(WorkspaceView.siriExplanation.contains("can't confirm how Siri behaves"))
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

    func testStandardOverviewCountsWhatCantBeReadAndWhatFailed() {
        XCTAssertNil(ExposureMapView.unreadableLine(ExposureSummary(observedOn: 2)), "Nothing to check: no line")
        XCTAssertEqual(ExposureMapView.unreadableLine(ExposureSummary(needsChecking: 1)), "1 setting AI Switch can't read")
        XCTAssertEqual(ExposureMapView.unreadableLine(ExposureSummary(needsChecking: 7)), "7 settings AI Switch can't read")
        XCTAssertEqual(ExposureMapView.unreadableLine(ExposureSummary(needsChecking: 7, unknown: 1)),
                       "7 settings AI Switch can't read · 1 Unknown", "A failed reader is shown in Standard too")
        XCTAssertEqual(ExposureMapView.unreadableLine(ExposureSummary(unknown: 2)), "2 Unknown")
        // The line counts the same settings as Privacy's topics.
        let summary = ExposureSummary.buckets(rows: Self.exposure.rows)
        let topics = PrivacyReviewTopic.pending(in: Self.exposure)
        XCTAssertEqual(summary.needsChecking, topics.reduce(0) { $0 + $1.count(in: Self.exposure) })
    }

    func testStandardPrivacyShowsEachReadingOnceAndKeepsRestrictionsVisible() {
        var exposure = Self.exposure
        // Dictation is in the primary group, so Keyboard (which holds only Dictation) isn't folded under More.
        XCTAssertEqual(exposure.rows.filter { $0.readerID.pane == .keyboard }.map(\.readerID), [.dictation])
        XCTAssertFalse(SettingsMapView.morePanes(exposure).contains(.keyboard))
        XCTAssertFalse(SettingsMapView.morePanes(exposure).contains(.intelligenceAndSiri))
        // Device Management leaves the disclosure when a restriction is forced or can't be read.
        exposure.blockedByProfile = []
        XCTAssertFalse(SettingsMapView.promotesDeviceManagement(exposure))
        XCTAssertTrue(SettingsMapView.morePanes(exposure).contains(.deviceManagement))
        exposure.blockedByProfile = ["Genmoji"]
        XCTAssertTrue(SettingsMapView.promotesDeviceManagement(exposure))
        XCTAssertFalse(SettingsMapView.morePanes(exposure).contains(.deviceManagement))
        exposure.blockedByProfile = nil
        XCTAssertTrue(SettingsMapView.promotesDeviceManagement(exposure), "Unknown is not folded away as if nothing were set")
    }

    func testPaneLinksNameTheirDestinationAndChangesTagBothScreens() {
        XCTAssertEqual(SettingsMapView.linkTitle(.intelligenceAndSiri), "Open Apple Intelligence & Siri Settings…")
        XCTAssertEqual(SettingsMapView.linkTitle(.keyboard), "Open System Settings for Keyboard…")
        let titles = SettingsPane.allCases.filter(\.inSystemSettings).map(SettingsMapView.linkTitle)
        XCTAssertEqual(Set(titles).count, titles.count, "Every pane link is distinct for VoiceOver")

        let changed: Set<String> = ["Siri actions installed for", "ChatGPT can be used in", "Apple Intelligence"]
        XCTAssertTrue(ReachSource.changeFlags("Siri", in: changed) == (false, true))
        XCTAssertTrue(ReachSource.changeFlags("ChatGPT", in: changed) == (false, true))
        XCTAssertTrue(ReachSource.changeFlags("Apple Intelligence", in: changed) == (true, false))
        XCTAssertTrue(ReachSource.changeFlags("ChatGPT", in: ["ChatGPT extension"]) == (true, false))
    }

    func testStandardNamesEveryManualCheck() {
        let exposure = Self.exposure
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
        XCTAssertNil(model.origin)
    }

    func testBackReturnsToWhereTheTaskWasOpenedFrom() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false)

        // Across sections: the origin survives reveal()'s own section change.
        model.perspective = .advanced
        model.show(.discover)
        model.reveal(.siri)
        XCTAssertEqual(model.origin, WorkspaceLocation(section: .discover, focus: nil, perspective: .advanced))
        model.goBack()
        XCTAssertEqual(model.section, .discover)
        XCTAssertNil(model.focusedTarget)
        XCTAssertNil(model.origin)

        // An automatic switch to Advanced is undone by Back.
        model.perspective = .standard
        model.reveal(.memory)
        XCTAssertEqual(model.perspective, .advanced)
        XCTAssertEqual(model.origin?.perspective, .standard, "The origin survives reveal()'s perspective change")
        model.goBack()
        XCTAssertEqual(model.perspective, .standard)
        XCTAssertEqual(model.section, .overview)

        // Any other navigation drops the origin.
        model.reveal(.settingsPane(.mail))
        model.show(.history)
        XCTAssertNil(model.origin)
        model.reveal(.settingsPane(.mail))
        model.perspective = .advanced
        XCTAssertNil(model.origin)

        // Show all of the section keeps the old behaviour: same section, no task.
        model.reveal(.settingsPane(.mail))
        model.showFullSection()
        XCTAssertEqual(model.section, .privacy)
        XCTAssertNil(model.focusedTarget)
        XCTAssertNil(model.origin)

        // Choosing the current section in the sidebar shows the whole section.
        model.reveal(.settingsPane(.mail))
        model.selectSection(.privacy)
        XCTAssertEqual(model.section, .privacy)
        XCTAssertNil(model.focusedTarget)
        XCTAssertNil(model.origin)
        model.selectSection(.history)
        XCTAssertEqual(model.section, .history)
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
        // A small display (such as a CI runner's virtual screen) clamps the window, so the requested
        // size can't be measured there. Skip only this size; the other sizes in the test still run.
        let needed = window.frameRect(forContentRect: NSRect(x: 0, y: 0, width: size.width, height: size.height + chrome)).size
        if let screen = window.screen?.visibleFrame.size ?? NSScreen.main?.visibleFrame.size,
           needed.width > screen.width || needed.height > screen.height {
            print("Skipping \(name): needs \(Int(needed.width))×\(Int(needed.height)), screen offers \(Int(screen.width))×\(Int(screen.height))")
            return
        }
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

/// Holds the first snapshot capture until opened, so a test can act while a refresh is running.
private final class CaptureGate: @unchecked Sendable {
    private let lock = NSLock()
    private let released = DispatchSemaphore(value: 0)
    private var count = 0
    var calls: Int { lock.withLock { count } }

    func capture(_ snapshot: SystemSnapshot) -> SystemSnapshot {
        let first = lock.withLock { count += 1; return count == 1 }
        if first { released.wait() }
        return snapshot
    }

    func open() { released.signal() }
}
