@testable import AISwitch
@testable import AISwitchCore
import Foundation
import XCTest

@MainActor
final class HarnessModelTests: XCTestCase {
    private func verdict(_ level: EvidenceLevel, path: String = "/x/codex", findings: [CopyFindingKind] = []) -> CopyVerdict {
        CopyVerdict(copy: HarnessCopy(harnessID: "codex-cli", originalPath: path, resolvedPath: path, placeLabel: "~/x/codex", method: .homebrew,
                                      version: "1", pathRank: 0, oneOffTrace: false),
                    level: level, evidence: [], findings: findings.map { CopyFinding(kind: $0, detail: "") }, sha256: "aa")
    }
    private func result(_ verdicts: [CopyVerdict], changed: Int = 0, risky: Int = 0) -> HarnessCheckResult {
        HarnessCheckResult(verdicts: verdicts, baselineItems: [],
                           baselineFindings: (0..<changed).map { _ in BaselineFinding(kind: .changed, itemIDs: ["i"], rule: nil, line: nil, detail: "") },
                           flags: [], peer: nil, checkedAt: Date(), problems: [], newlyRisky: risky)
    }

    func testStandardShowsNoHarnessSection() {
        XCTAssertFalse(Perspective.standard.sections.contains(.harnesses))
    }

    func testAdvancedSectionsIncludeHarnesses() {
        XCTAssertTrue(Perspective.advanced.sections.contains(.harnesses))
    }

    func testAttentionOrderAndOverviewLine() {
        XCTAssertNil(AppModel.harnessAttention(nil))
        XCTAssertNil(AppModel.harnessAttention(result([verdict(.verifiedByPublisher)])))
        XCTAssertEqual(AppModel.harnessAttention(result([verdict(.failed), verdict(.unverified, findings: [.shadowing])], changed: 2, risky: 1)), .failed(count: 1))
        XCTAssertEqual(AppModel.harnessAttention(result([verdict(.unverified, findings: [.shadowing])], changed: 2)), .shadowed(count: 1))
        XCTAssertEqual(AppModel.harnessAttention(result([], changed: 2, risky: 3)), .looksRisky(count: 3))
        XCTAssertEqual(AppModel.harnessAttention(result([], changed: 2)), .baselineChanged(count: 2))
        XCTAssertEqual(AppModel.harnessOverviewLine(.failed(count: 1)), "1 coding-agent copy failed its publisher check.")
        XCTAssertEqual(AppModel.harnessOverviewLine(.baselineChanged(count: 2)), "2 skills or agents changed since your last review.")
        XCTAssertEqual(AppModel.harnessOverviewLine(.baselineChanged(count: 1)), "1 skill or agent changed since your last review.")
    }

    func testOverviewCalmWithoutAttention() {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false)
        XCTAssertEqual(model.nextStep, .nothingPending)
        model.applyHarnessResult(result([verdict(.failed)]))
        XCTAssertEqual(model.nextStep, .reviewHarnesses)
        model.applyHarnessResult(result([verdict(.verifiedByPublisher)]))
        XCTAssertEqual(model.nextStep, .nothingPending)
    }

    func testOnlineVerifierOnlyWhenTurnedOn() {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false)
        XCTAssertFalse(model.harnessOnlineChecks)
        XCTAssertNil(model.harnessOnlineVerifier())
        model.harnessOnlineChecks = true
        XCTAssertNotNil(model.harnessOnlineVerifier())
    }

    func testNotificationOncePerNewFailedCopy() {
        var notified = Set<String>()
        let failed = verdict(.failed)
        XCTAssertEqual(AppModel.newFailures([failed, verdict(.unverified, path: "/y")], notified: &notified).count, 1)
        XCTAssertEqual(AppModel.newFailures([failed], notified: &notified).count, 0)
        XCTAssertEqual(AppModel.newFailures([verdict(.failed, path: "/z")], notified: &notified).count, 1)
    }

    func testCheckCreatesNoOperationRecordAndExportHasCountsNotText() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let home = directory.appendingPathComponent("home")
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".claude/agents"), withIntermediateDirectories: true)
        try Data("AGENTBODY\n".utf8).write(to: home.appendingPathComponent(".claude/agents/a.md"))
        let service = HarnessService(catalogue: try HarnessCatalogue.bundled(), home: home, path: "", dataDirectory: directory,
                                     signatures: SecStaticCodeReader(), systemRoot: home.path, peerURL: home.appendingPathComponent("none"), producer: "test")
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false, harnessService: service)
        try await wait { model.canWrite }
        let before = model.records.count
        await model.checkHarnesses()
        XCTAssertNotNil(model.harness)
        XCTAssertEqual(model.records.count, before)
        model.previewExport()
        try await wait { model.exportPreview != nil }
        let export = try XCTUnwrap(model.exportPreview)
        XCTAssertTrue(export.contains("\"harnesses\""))
        XCTAssertFalse(export.contains("AGENTBODY"))
        XCTAssertFalse(export.contains("a.md"))
    }

    func testMarkReviewedClearsChangedAttention() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let home = directory.appendingPathComponent("home")
        let agent = home.appendingPathComponent(".claude/agents/a.md")
        try FileManager.default.createDirectory(at: agent.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("AGENTBODY\n".utf8).write(to: agent)
        let service = HarnessService(catalogue: try HarnessCatalogue.bundled(), home: home, path: "", dataDirectory: directory,
                                     signatures: SecStaticCodeReader(), systemRoot: home.path, peerURL: home.appendingPathComponent("none"), producer: "test")
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false, harnessService: service)
        try await wait { model.canWrite }
        await model.checkHarnesses()
        try Data("CHANGED\n".utf8).write(to: agent)
        await model.checkHarnesses()
        XCTAssertEqual(AppModel.harnessAttention(model.harness), .baselineChanged(count: 1))
        await model.markHarnessesReviewed()
        XCTAssertNil(AppModel.harnessAttention(model.harness))
    }

    func testReviewCodingAgentsLandsOnOwningPane() {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false)
        XCTAssertEqual(model.harnessPane, .copies)
        model.showHarnesses(for: .baselineChanged(count: 1))
        XCTAssertEqual(model.harnessPane, .skills)
        XCTAssertEqual(model.section, .harnesses)
        XCTAssertEqual(model.perspective, .advanced)
        model.showHarnesses(for: .failed(count: 1))
        XCTAssertEqual(model.harnessPane, .copies)
        model.showHarnesses(for: .looksRisky(count: 1))
        XCTAssertEqual(model.harnessPane, .skills)
        model.showHarnesses(for: .shadowed(count: 1))
        XCTAssertEqual(model.harnessPane, .copies)
        model.harnessPane = .skills
        model.showHarnesses(for: nil)
        XCTAssertEqual(model.harnessPane, .skills, "nothing pending keeps the chosen pane")
    }

    func testSkillsSegmentCountIsCachedPerResult() {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false)
        XCTAssertEqual(model.harnessSkillsAttention, 0)
        let item = BaselineItem(harnessID: "claude-code", kind: .skill, name: "a", placeLabel: "~/.claude/skills/a", linkTargetLabel: nil,
                                files: [BaselineFile(relativePath: "SKILL.md", sha256: BaselineItem.digest("b"), text: "b")])
        let changed = HarnessCheckResult(verdicts: [], baselineItems: [item],
                                         baselineFindings: [BaselineFinding(kind: .changed, itemIDs: [item.id], rule: nil, line: nil, detail: "")],
                                         flags: [], peer: nil, checkedAt: Date(), problems: [], newlyRisky: 0)
        model.applyHarnessResult(changed)
        XCTAssertEqual(model.harnessSkillsAttention, HarnessPresentation.skillsAttention(changed))
        XCTAssertEqual(model.harnessSkillsAttention, 1)
        model.applyHarnessResult(result([]))
        XCTAssertEqual(model.harnessSkillsAttention, 0)
    }

    private func itemResult(_ harnesses: [String]) -> HarnessCheckResult {
        let items = harnesses.map { id in
            BaselineItem(harnessID: id, kind: .skill, name: "a", placeLabel: "~/x/\(id)/a", linkTargetLabel: nil,
                         files: [BaselineFile(relativePath: "SKILL.md", sha256: BaselineItem.digest("b"), text: "b")])
        }
        return HarnessCheckResult(verdicts: [], baselineItems: items, baselineFindings: [], flags: [], peer: nil,
                                  checkedAt: Date(), problems: [], newlyRisky: 0)
    }

    func testSummariesComputedOncePerResult() {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false)
        XCTAssertTrue(model.harnessImpactSummaries.isEmpty)
        let checked = itemResult(["claude-code", "codex-cli"])
        model.applyHarnessResult(checked)
        XCTAssertEqual(Set(model.harnessImpactSummaries.keys), ["claude-code", "codex-cli"])
        for (id, summary) in model.harnessImpactSummaries {
            XCTAssertEqual(summary, ImpactSummary.make(checked.impacts.values.filter { $0.harnessID == id }))
        }
        model.applyHarnessResult(result([]))
        XCTAssertTrue(model.harnessImpactSummaries.isEmpty)
    }

    func testCopiesGroupShowsSummaryOnlyWithItems() {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false)
        model.applyHarnessResult(itemResult(["claude-code"]))
        XCTAssertNotNil(model.harnessImpactSummaries["claude-code"])
        XCTAssertNil(model.harnessImpactSummaries["codex-cli"], "no captured items, no summary")
    }

    func testShowSkillsFocusesThatAgent() {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false)
        model.showSkills(for: "codex-cli")
        XCTAssertEqual(model.harnessPane, .skills)
        XCTAssertEqual(model.harnessFocus, "codex-cli")
        XCTAssertEqual(model.section, .harnesses)
    }

    func testSelectionAnnouncementIsCoalescedThroughTheSharedHelper() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        var announcements: [String] = []
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             announcementSink: { text, _ in announcements.append(text) })
        model.announce("2 linked")
        model.announce("5 linked")
        try await wait { !announcements.isEmpty }
        try await Task.sleep(for: .milliseconds(450))
        XCTAssertEqual(announcements, ["5 linked"], "quick selections are read once, the last one")
    }

    func testSelectionDoesNotDropAPendingStatusMessage() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        var announcements: [String] = []
        let model = AppModel(journalDirectory: directory, defaults: scratchDefaults(), automaticMonitoring: false,
                             announcementSink: { text, _ in announcements.append(text) })
        model.message = "Check failed."
        model.announce("3 linked")
        try await wait { !announcements.isEmpty }
        try await Task.sleep(for: .milliseconds(450))
        XCTAssertEqual(announcements.first, "Check failed.", "a status message is read even when a node is chosen right after it")
    }

    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    }

    private func wait(_ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(5)
        while !condition(), Date() < deadline { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(condition(), "Async operation did not settle")
    }
}
