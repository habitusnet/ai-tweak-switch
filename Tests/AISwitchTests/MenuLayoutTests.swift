@testable import AISwitch
@testable import AISwitchCore
import AppKit
import SwiftUI
import XCTest

@MainActor
final class MenuLayoutTests: XCTestCase {
    func testCompactPanelFitsStandardAdvancedAndLongProviderStates() async throws {
        _ = NSApplication.shared
        for variant in ["standard", "advanced", "long-provider", "recovery", "unknown", "warning", "loading"] {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: directory) }
            var exposure = Self.exposure(longName: variant == "long-provider")
            if variant == "unknown" {
                exposure.appleIntelligence = nil
                exposure.siri = nil
                exposure.providers = [.init(name: "ChatGPT", appBundleID: "test.provider", features: ["writingTools"], enabled: nil)]
            }
            do {
                let journal = try OperationJournal(directory: directory)
                if variant == "recovery" {
                    var record = OperationRecord(capability: "siri.preference", title: "Siri preference Off", original: true, intended: false)
                    record.state = .applied
                    try journal.append(record)
                }
                var earlier = exposure
                earlier.appleIntelligence = false
                try ExposureBaseline(reviewed: Date(timeIntervalSince1970: 1_000), osVersion: "27.0.1", state: earlier).save(to: directory)
            }
            let partial = variant == "long-provider"
            let captured = exposure
            let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                                 captureSnapshot: { _ in Self.snapshot(partial: partial) }, captureExposure: { _ in captured })
            model.perspective = variant == "standard" ? .standard : .advanced
            if variant == "warning" { model.keepOff = true }
            if variant != "loading" { model.refresh() }
            let deadline = Date().addingTimeInterval(3)
            while (!model.canWrite || model.refreshing), Date() < deadline { try await Task.sleep(for: .milliseconds(5)) }
            XCTAssertTrue(model.canWrite)
            XCTAssertEqual(model.exposureChanges.count, variant == "loading" ? 0 : 1)
            if variant == "recovery" { XCTAssertEqual(model.recoveryRecords.count, 1) }

            let view = NSHostingView(rootView: MenuSummary(model: model)
                .environment(\.controlActiveState, .key)
                .background(Color(nsColor: .windowBackgroundColor)))
            view.frame = NSRect(x: 0, y: 0, width: 350, height: 800)
            view.layoutSubtreeIfNeeded()
            let size = view.fittingSize
            XCTAssertEqual(size.width, 350, accuracy: 1)
            XCTAssertLessThan(size.height, 600, "\(variant) should remain a compact menu, including untruncated state text")
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = view
            window.setContentSize(size)
            window.orderFront(nil)
            try await Task.sleep(for: .milliseconds(100))
            try capture(view, variant: variant)
            window.close()
            print("MENU \(variant): \(Int(size.width)) × \(Int(size.height)) pt")
        }
    }

    func testCompactSpokenReachPreservesUnknownAndWarningStates() {
        var state = Self.exposure(longName: false)
        state.siri = nil
        state.providers = [.init(name: "Provider", appBundleID: nil, features: ["writingTools"], enabled: nil)]
        for source in [ReachSource.siri(state)] + ReachSource.providers(state) {
            let spoken = MiniReachRow(source: source).spoken
            XCTAssertTrue(spoken.contains("Unknown"))
            XCTAssertFalse(spoken.contains("not active"), "Missing evidence must not be spoken as inactive")
        }
        state.siri = false
        XCTAssertTrue(MiniReachRow(source: ReachSource.siri(state)).spoken.contains("Siri: Off"))
        XCTAssertFalse(MiniReachRow(source: ReachSource.siri(state)).spoken.contains("not active"))
        let warning = ReachSource(name: "Source", symbol: "sparkles", state: "On · warning active", tone: .warning,
                                  reachLabel: "Reaches", reach: [.init(label: "Writing Tools", symbol: "pencil", tone: .active)])
        XCTAssertFalse(MiniReachRow(source: warning).spoken.contains("not active"))
    }

    private func capture(_ view: NSView, variant: String) throws {
        guard let path = ProcessInfo.processInfo.environment["AISWITCH_MENU_CAPTURE_DIR"] else { return }
        let root = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            view.appearance = NSAppearance(named: appearance)
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            view.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try data.write(to: root.appendingPathComponent("\(variant)-\(suffix).png"))
        }
    }

    func testSaveHarnessReportNeedsACheck() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false)
        XCTAssertEqual(model.saveHarnessReportDisabledReason, "No check has run yet.")
        model.applyHarnessResult(Self.harnessResult(items: []))
        XCTAssertNil(model.saveHarnessReportDisabledReason)
    }

    func testHarnessReportTextExcludesInstructions() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false)
        XCTAssertNil(try model.harnessReportText())
        let note = BaselineItem(harnessID: "claude-code", kind: .instructions, name: "CLAUDE.md", placeLabel: "~/.claude/CLAUDE.md", linkTargetLabel: nil,
                                files: [BaselineFile(relativePath: "CLAUDE.md", sha256: "ee", text: "PERSONAL PROSE")])
        let skill = BaselineItem(harnessID: "claude-code", kind: .skill, name: "deploy", placeLabel: "~/.claude/skills/deploy", linkTargetLabel: nil,
                                 files: [BaselineFile(relativePath: "SKILL.md", sha256: "cd", text: "x")])
        model.applyHarnessResult(Self.harnessResult(items: [note, skill]))
        let text = try XCTUnwrap(try model.harnessReportText())
        XCTAssertTrue(text.contains("deploy"))
        XCTAssertFalse(text.contains("CLAUDE.md"))
        XCTAssertFalse(text.contains("PERSONAL PROSE"))
        XCTAssertFalse(text.contains("|instructions|"))
    }

    func testAboutCreditsCopy() throws {
        XCTAssertEqual(AboutPanel.credits(licencesURL: nil).string, AboutPanel.summary)
        let url = URL(fileURLWithPath: "/tmp/DependencyLicenses")
        let credits = AboutPanel.credits(licencesURL: url)
        let range = (credits.string as NSString).range(of: "Licences")
        XCTAssertNotEqual(range.location, NSNotFound)
        XCTAssertEqual(credits.attribute(.link, at: range.location, effectiveRange: nil) as? URL, url)
        XCTAssertTrue(credits.string.hasPrefix(AboutPanel.summary + "\n\n"))
    }

    private static func harnessResult(items: [BaselineItem]) -> HarnessCheckResult {
        HarnessCheckResult(verdicts: [], baselineItems: items, baselineFindings: [], flags: [], peer: nil,
                           checkedAt: Date(timeIntervalSince1970: 0), problems: [], newlyRisky: 0)
    }

    nonisolated private static func exposure(longName: Bool) -> ExposureState {
        ExposureState(appleIntelligence: true, siri: false, siriAIBeta: nil, siriAIAppInstalled: false,
                      providers: [.init(name: longName ? "An unusually long provider name for interface review" : "ChatGPT",
                                        appBundleID: "test.provider", features: ["imagePlayground", "shortcuts", "systemAssistant", "visualIntelligence", "writingTools"], enabled: false)],
                      siriDataReach: ["Messages", "Phone", "Photos", "Notifications", "Notebook", "Video", "Location", "Media playback"],
                      hiddenFromSiriSuggestions: [])
    }

    nonisolated private static func snapshot(partial: Bool) -> SystemSnapshot {
        SystemSnapshot(date: Date(timeIntervalSince1970: 1_000), processes: [
            ProcInfo(pid: 1, name: "TGOnDeviceInferenceProviderService", feature: .intelligence, footprint: 400 * 1024 * 1024),
            ProcInfo(pid: 2, name: "Siri", feature: .siri, footprint: partial ? nil : 20 * 1024 * 1024)
        ], siri: false, intelligence: true, pressure: .warning, physicalMemory: 24 * 1024 * 1024 * 1024,
        appFootprint: 64 * 1024 * 1024, memoryInUse: 19 * 1024 * 1024 * 1024)
    }
}
