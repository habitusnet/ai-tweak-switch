@testable import AISwitch
@testable import AISwitchCore
import AppKit
import SwiftUI
import XCTest

@MainActor
final class WorkspaceLayoutTests: XCTestCase {
    /// A status message once raised the window's minimum height above the window, so the split view
    /// overflowed: sidebar rows moved under the toolbar and the footer and message bar left the window.
    func testStatusMessageKeepsSidebarInsideWindow() throws {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false)
        model.section = .localAI
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 740),
                              styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: WorkspaceView(model: model))
        window.setContentSize(NSSize(width: 1000, height: 740))
        window.orderFront(nil)
        defer { window.close() }
        func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.5)) }
        settle()
        let content = try XCTUnwrap(window.contentView)
        let minimumHeight = content.fittingSize.height

        model.message = "Requested termination of 3 helper(s); 1 skipped or failed. Helpers can restart. No memory saving is guaranteed. "
            + String(repeating: "Additional detail that wraps across several lines. ", count: 4)
        settle()

        XCTAssertEqual(content.fittingSize.height, minimumHeight, accuracy: 1, "A message must not raise the minimum window height")
        let sidebar = try XCTUnwrap(tables(in: content).first)
        let firstRow = sidebar.convert(sidebar.rect(ofRow: 0), to: nil)
        XCTAssertLessThanOrEqual(firstRow.maxY, window.contentLayoutRect.maxY + 1, "First sidebar row must stay below the toolbar")
        XCTAssertGreaterThanOrEqual(firstRow.minY, 0)
    }

    private func tables(in view: NSView) -> [NSTableView] {
        (view as? NSTableView).map { [$0] } ?? view.subviews.flatMap(tables)
    }
}

final class WorkspaceNavigationTests: XCTestCase {
    func testEveryCapabilityOpensAnExistingSection() {
        for capability in Capabilities.all {
            XCTAssertNotNil(WorkspaceSection(rawValue: capability.destination), "\(capability.id) points to \(capability.destination)")
        }
    }

    func testSectionsFitSingleDigitShortcuts() {
        XCTAssertEqual(WorkspaceSection.allCases.map(\.rawValue), ["Overview", "Discover", "Privacy", "Local AI", "Harnesses", "History"])
    }
}

@MainActor
final class OverviewNextStepTests: XCTestCase {
    func testOverviewLinesAdvancedOnly() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(journalDirectory: directory, defaults: UserDefaults(suiteName: UUID().uuidString)!, automaticMonitoring: false)
        func item(_ id: String) -> BaselineItem {
            BaselineItem(harnessID: id, kind: .skill, name: "a", placeLabel: "~/x/a", linkTargetLabel: nil,
                         files: [BaselineFile(relativePath: "SKILL.md", sha256: BaselineItem.digest("b"), text: "b")])
        }
        XCTAssertTrue(model.overviewHarnessSummaryLines.isEmpty, "no check yet")
        model.applyHarnessResult(HarnessCheckResult(verdicts: [], baselineItems: [item("codex-cli"), item("claude-code")], baselineFindings: [],
                                                    flags: [], peer: nil, checkedAt: Date(), problems: [], newlyRisky: 0))
        model.perspective = .standard
        XCTAssertTrue(model.overviewHarnessSummaryLines.isEmpty)
        model.perspective = .advanced
        let lines = model.overviewHarnessSummaryLines
        XCTAssertEqual(lines.map(\.label), HarnessFlow.harnesses(in: [item("codex-cli"), item("claude-code")]).map(HarnessPresentation.harnessLabel))
        XCTAssertEqual(lines.count, 2)
        XCTAssertEqual(lines.first?.line, model.harnessImpactSummaries[HarnessFlow.harnesses(in: [item("claude-code")])[0]]?.line)
    }

    /// The Coding agents block stays on Advanced Overview whatever the next step is, including pending exposure changes.
    func testCodingAgentsBlockShowsWhateverTheNextStep() {
        let steps: [NextStep] = [.reviewRecovery, .activeWork, .reviewChanges, .reviewHarnesses, .continueLocal, .nothingPending]
        for step in steps {
            let leads = step == .reviewRecovery || step == .activeWork
            XCTAssertEqual(WorkspaceView.codingAgentsPlacement(nextStep: step, hasLines: true), leads ? .withLeadingNextStep : .belowMap, "\(step)")
            XCTAssertNil(WorkspaceView.codingAgentsPlacement(nextStep: step, hasLines: false), "\(step)")
        }
    }

    func testIdleOverviewHasNothingPending() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false)
        XCTAssertEqual(model.nextStep, .nothingPending)
    }
}

final class HistoryEntryTests: XCTestCase {
    private func record(_ capability: String, _ title: String, _ state: OperationRecord.State) -> OperationRecord {
        var record = OperationRecord(capability: capability, title: title); record.state = state; return record
    }

    func testConsecutiveResolvedGenerationsGroupAndOthersStaySeparate() {
        let records = [
            record("mlx.generation", "Local generation · A", .completed),
            record("mlx.generation", "Local generation · A", .cancelled),
            record("mlx.generation", "Local generation · A", .failed),
            record("mlx.generation", "Local generation · A", .completed),
            record("mlx.load", "Load A", .completed),
            record("mlx.generation", "Local generation · B", .completed),
            record("mlx.generation", "Local generation · A", .completed),
        ]
        let shape = HistoryEntry.entries(records).map { entry -> String in
            switch entry {
            case .record(let record): return "\(record.capability):\(record.state.rawValue)"
            case .generations(let group): return "group×\(group.count)"
            }
        }
        XCTAssertEqual(shape, ["group×2", "mlx.generation:failed", "mlx.generation:completed", "mlx.load:completed",
                               "mlx.generation:completed", "mlx.generation:completed"])
    }

    func testReviewMatchesWhatClearingKeeps() {
        XCTAssertTrue(HistoryEntry.needsReview(record("siri.preference", "Siri", .applied)))
        XCTAssertFalse(HistoryEntry.needsReview(record("mlx.generation", "G", .failed)))
    }
}

@MainActor
final class MessageSeverityTests: XCTestCase {
    func testSeverityFollowsEachMessageAndDefaultsToInfo() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false)
        for _ in 0..<200 where !model.canAct { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(model.canAct)

        XCTAssertTrue(model.savePreset(named: "Mine"))
        XCTAssertEqual(model.messageSeverity, .success)
        XCTAssertFalse(model.savePreset(named: "Mine"))
        XCTAssertEqual(model.messageSeverity, .failure)
        model.message = "Plain status"
        XCTAssertEqual(model.messageSeverity, .info)
    }
}
