@testable import AISwitch
@testable import AISwitchCore
import AppKit
import SwiftUI
import XCTest

final class MemoryPresentationTests: XCTestCase {
    func testUnavailablePartialEmptyAndMeasuredZeroStayDistinct() throws {
        let unknown = ProcInfo(pid: 1, name: "modelmanagerd", feature: .intelligence, footprint: nil)
        let measured = ProcInfo(pid: 2, name: "modelmanagerd", feature: .intelligence, footprint: 1024)
        let groups = MemoryComposition.groups([unknown, measured])
        let partial = HelperMemorySummary(groups)
        XCTAssertEqual(partial.bytes, 1024)
        XCTAssertTrue(partial.reading.contains("measured · 1 unmeasured"))
        XCTAssertTrue(partial.chartCaption.contains("measured portion"))

        let missing = HelperMemorySummary(MemoryComposition.groups([unknown]))
        XCTAssertNil(missing.bytes)
        XCTAssertTrue(missing.caption.contains("Unavailable"))
        XCTAssertFalse(missing.caption.contains(memoryText(0)))
        XCTAssertTrue(HelperMemorySummary([]).caption.contains("No catalogued"))

        let zero = ProcInfo(pid: 3, name: "Siri", feature: .siri, footprint: 0)
        let measuredZero = HelperMemorySummary(MemoryComposition.groups([zero]))
        XCTAssertEqual(measuredZero.bytes, 0)
        XCTAssertEqual(measuredZero.reading, memoryText(0))

        let snapshot = SystemSnapshot(date: Date(), processes: [unknown, measured], siri: nil, intelligence: nil,
                                      pressure: .unknown, physicalMemory: 16_384, appFootprint: nil,
                                      memoryInUse: 8192)
        let parts = MemoryMapView.parts(snapshot, groups: groups)
        let app = try XCTUnwrap(parts.first { $0.label == "AI Switch" })
        XCTAssertNil(app.bytes)
        XCTAssertEqual(app.reading, "Unavailable")
        XCTAssertTrue(parts.contains { $0.label == "Other or unmeasured" })
        XCTAssertEqual(parts.first { $0.label == "Apple Intelligence helpers" }?.reading, partial.reading)
        XCTAssertTrue(MemoryMapView.insights(snapshot: snapshot, groups: groups).first?.text.contains("unmeasured") == true)
    }
}

@MainActor
final class InterfaceFeedbackTests: XCTestCase {
    func testDiagnosticPreviewIncludesReviewedValuesAndIdentifiersButNotDraft() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureExposure: { _ in Self.exposure })
        try await wait { model.canWrite }
        model.prompt = "Private draft \(UUID().uuidString)"
        await model.observeExposure(Self.snapshot)
        model.previewExport()
        try await wait { model.exportPreview != nil }
        let text = try XCTUnwrap(model.exportPreview)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        let baseline = try XCTUnwrap(json["exposureBaseline"] as? [String: Any])
        let rows = try XCTUnwrap(baseline["rows"] as? [[String: String]])
        XCTAssertTrue(rows.contains { $0["label"] == "Siri" && $0["value"] == "Off" })
        XCTAssertNotNil(baseline["uid"])
        XCTAssertNotNil(baseline["osVersion"])
        XCTAssertNotNil(json["operations"])
        XCTAssertFalse(text.contains(model.prompt))
        XCTAssertFalse(text.contains(directory.path))
    }

    func testSettingsPreservesRegistrationFailureWithoutWorkspace() async throws {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             registerLoginItem: { _ in throw ControlError.message("Registration service fixture unavailable") })
        try await wait { model.canWrite }
        model.setLaunchAtLogin(true)
        try await wait { !model.busy }
        XCTAssertEqual(model.messageSeverity, .failure)
        XCTAssertTrue(model.message.contains("Registration service fixture unavailable"))

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 580, height: 630),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: AppSettingsView(model: model))
        window.orderFront(nil)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(150))
        let view = try XCTUnwrap(window.contentView)
        view.layoutSubtreeIfNeeded()
        try capture(view, name: "settings-failure")
        XCTAssertEqual(window.contentLayoutRect.height, 630, accuracy: 1)
        XCTAssertLessThanOrEqual(view.fittingSize.height, 630)
        XCTAssertTrue(model.message.contains("Could not change launch at login"), "Opening Settings must retain the operation-specific error")

        model.message = ""
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(window.contentLayoutRect.height, 630, accuracy: 1)
    }

    func testPartialMemoryLayoutAtConstrainedWidth() async throws {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             captureSnapshot: { _ in Self.snapshot }, captureExposure: { _ in Self.exposure })
        model.refresh()
        try await wait { !model.refreshing }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 600),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: MemoryMapView(model: model).padding(28)
            .background(Color(nsColor: .windowBackgroundColor)))
        window.setContentSize(NSSize(width: 680, height: 600))
        window.orderFront(nil)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(150))
        let view = try XCTUnwrap(window.contentView)
        XCTAssertLessThanOrEqual(view.fittingSize.height, 600, "Partial-reading qualifiers must fit the constrained native layout")
        try capture(view, name: "partial-memory")
    }

    /// Opt-in fixture captures, never screenshots of the owner's running app or actual preferences.
    private func capture(_ view: NSView, name: String) throws {
        guard let path = ProcessInfo.processInfo.environment["AISWITCH_CAPTURE_DIR"] else { return }
        let root = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            view.appearance = NSAppearance(named: appearance)
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            view.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: root.appendingPathComponent("\(name)-\(suffix).png"))
        }
    }

    private func wait(_ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(3)
        while !condition(), Date() < deadline { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(condition(), "Async operation did not settle")
    }

    nonisolated private static var exposure: ExposureState {
        ExposureState(appleIntelligence: nil, siri: false, siriAIBeta: nil, siriAIAppInstalled: false,
                      providers: [], siriDataReach: [], hiddenFromSiriSuggestions: [])
    }
    nonisolated private static var snapshot: SystemSnapshot {
        SystemSnapshot(date: Date(timeIntervalSince1970: 1_000), processes: [
            ProcInfo(pid: 1, name: "modelmanagerd", feature: .intelligence, footprint: 1024 * 1024),
            ProcInfo(pid: 2, name: "modelmanagerd", feature: .intelligence, footprint: nil),
            ProcInfo(pid: 3, name: "Siri", feature: .siri, footprint: nil)
        ], siri: false, intelligence: nil, pressure: .normal, physicalMemory: 16 * 1024 * 1024 * 1024,
        appFootprint: nil, memoryInUse: 8 * 1024 * 1024 * 1024)
    }
}

@MainActor
final class DisabledReasonTests: XCTestCase {
    func testRecoveryCountsArePluralisedNotParenthesised() {
        XCTAssertEqual(AppModel.recoveryLine(1), "1 Siri change can be restored")
        XCTAssertEqual(AppModel.recoveryLine(2), "2 Siri changes can be restored")
        XCTAssertEqual(AppModel.siriChanges(1), "1 Siri change")
        XCTAssertFalse(AppModel.recoveryLine(3).contains("(s)"))
    }

    func testQuitAlertMentionsRecoveryOnlyWhenRecordsRemain() {
        XCTAssertFalse(AppModel.quitAlertText(recoveryCount: 0).contains("Siri"))
        XCTAssertTrue(AppModel.quitAlertText(recoveryCount: 1).hasSuffix("1 Siri change remains recorded for recovery; quitting does not restore them."))
        XCTAssertTrue(AppModel.quitAlertText(recoveryCount: 2).contains("2 Siri changes remain recorded"))
        XCTAssertTrue(AppModel.quitAlertText(recoveryCount: 0, routeCount: 1).hasSuffix("1 endpoint change remains recorded for recovery; quitting does not restore them."))
        XCTAssertTrue(AppModel.quitAlertText(recoveryCount: 1, routeCount: 1).contains("1 Siri change and 1 endpoint change remain recorded"))
        XCTAssertEqual(AppModel.recoveryLine(siri: 0, routes: 2), "2 endpoint changes can be restored")
    }

    func testIdleControlsSayWhyTheyAreUnavailable() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false)
        let deadline = Date().addingTimeInterval(3)
        while !model.canWrite, Date() < deadline { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(model.stopDisabledReason, "Nothing is running.")
        XCTAssertNil(model.releaseDisabledReason)
        XCTAssertEqual(model.clearConversationDisabledReason, "The conversation is empty.")
        XCTAssertEqual(model.saveConversationDisabledReason, "The conversation is empty.")

    }
}
