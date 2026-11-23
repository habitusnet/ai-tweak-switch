@testable import AISwitch
@testable import AISwitchCore
import Foundation
import XCTest

final class HarnessViewTests: XCTestCase {
    private func verdict(_ harness: String, _ place: String, rank: Int?, level: EvidenceLevel = .unverified) -> CopyVerdict {
        CopyVerdict(copy: HarnessCopy(harnessID: harness, originalPath: "/p/\(place)", resolvedPath: "/p/\(place)", placeLabel: place, method: .homebrew,
                                      version: "1", pathRank: rank, oneOffTrace: false),
                    level: level, evidence: [], findings: [], sha256: nil)
    }

    func testLevelLabels() {
        XCTAssertEqual([EvidenceLevel.verifiedByPublisher, .unchangedSinceFirstSeen, .unverified, .failed].map(HarnessEvidence.label),
                       ["Verified by publisher", "Unchanged since first seen", "Unverified", "Failed"])
    }

    func testCopyRowsGroupedByHarnessInPathOrder() throws {
        let catalogue = try HarnessCatalogue.bundled()
        let groups = HarnessPresentation.groups([verdict("codex-cli", "~/c", rank: nil), verdict("claude-code", "~/b", rank: 1),
                                                 verdict("codex-cli", "~/a", rank: 0), verdict("claude-code", "~/a", rank: 0)],
                                                catalogue: catalogue, peer: nil)
        XCTAssertEqual(groups.map(\.label), ["Claude Code", "Codex CLI"], "catalogue order")
        XCTAssertEqual(groups[1].rows.map(\.verdict.copy.placeLabel), ["~/a", "~/c"], "PATH order, known places last")
    }

    private func finding(_ kind: BaselineFindingKind, _ id: String) -> BaselineFinding {
        BaselineFinding(kind: kind, itemIDs: [id], rule: nil, line: nil, detail: id)
    }

    func testBaselineListLeadsWithChangesThenRisksAndFoldsTheRest() {
        let sections = HarnessPresentation.baselineSections([
            finding(.duplicate, "d1"), finding(.looksRisky, "r1"), finding(.sameNameDifferentContent, "s1"),
            finding(.changed, "c1"), finding(.new, "n1"), finding(.looksRisky, "r2"), finding(.removed, "x1"), finding(.duplicate, "d2"),
        ])
        XCTAssertEqual(sections.lead.map(\.detail), ["n1", "c1", "x1", "r1", "r2"])
        XCTAssertEqual(sections.folded.map(\.title), ["Installed in more than one place (2)", "Same name, different content (1)"])
        XCTAssertEqual(sections.folded.map { $0.findings.map(\.detail) }, [["d1", "d2"], ["s1"]])
    }

    func testFoldedGroupsAreOmittedWhenEmpty() {
        XCTAssertTrue(HarnessPresentation.baselineSections([finding(.looksRisky, "r1")]).folded.isEmpty)
    }

    func testCapturedCountIsPluralized() {
        XCTAssertTrue(HarnessPresentation.capturedLine(1).hasPrefix("1 item captured."))
        XCTAssertTrue(HarnessPresentation.capturedLine(437).hasPrefix("437 items captured."))
    }

    func testPeerShownAsAlsoChecked() throws {
        let peer = HarnessReport.make(producer: "SonoYa 0.7", at: Date(), verdicts: [verdict("codex-cli", "~/a", rank: 0, level: .verifiedByPublisher)], items: [], findings: [])
        let groups = HarnessPresentation.groups([verdict("codex-cli", "~/a", rank: 0)], catalogue: try HarnessCatalogue.bundled(), peer: peer)
        XCTAssertEqual(groups[0].rows[0].peerLine, "SonoYa also checked this: Verified by publisher")
        XCTAssertEqual(groups[0].rows[0].verdict.level, .unverified)
    }

    func testDisclosureShownBeforeEnablingOnline() throws {
        let text = HarnessPresentation.onlineConfirmation(catalogue: try HarnessCatalogue.bundled())
        XCTAssertTrue(text.contains("registry.npmjs.org"))
        XCTAssertTrue(text.contains("never a path or file contents"))
    }

    func testHarnessCapabilitiesAreObservations() {
        for id in ["harness.integrity", "harness.baseline"] {
            let capability = Capabilities.all.first { $0.id == id }
            XCTAssertEqual(capability?.kind, .observation, id)
            XCTAssertEqual(capability?.destination, "Harnesses", id)
        }
    }

    func testNoCopyContainsSafe() throws {
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/AISwitch/HarnessViews.swift")
        let text = try String(contentsOf: source, encoding: .utf8)
        let literals = try NSRegularExpression(pattern: #""([^"\\]|\\.)*""#).matches(in: text, range: NSRange(text.startIndex..., in: text))
            .compactMap { Range($0.range, in: text).map { String(text[$0]) } }
        XCTAssertGreaterThan(literals.count, 10)
        let banned = try NSRegularExpression(pattern: #"\b(safe|Safe|OK)\b"#)
        for literal in literals { XCTAssertNil(banned.firstMatch(in: literal, range: NSRange(literal.startIndex..., in: literal)), literal) }
    }

    // MARK: Copies | Skills & agents

    private func skillItem(_ name: String, harness: String = "claude-code") -> BaselineItem {
        BaselineItem(harnessID: harness, kind: .skill, name: name, placeLabel: "~/.claude/skills/\(name)", linkTargetLabel: nil,
                     files: [BaselineFile(relativePath: "SKILL.md", sha256: BaselineItem.digest("b"), text: "b")])
    }

    private func checkResult(_ verdicts: [CopyVerdict], items: [BaselineItem], findings: [BaselineFinding]) -> HarnessCheckResult {
        HarnessCheckResult(verdicts: verdicts, baselineItems: items, baselineFindings: findings, flags: [], peer: nil,
                           checkedAt: Date(), problems: [], newlyRisky: 0)
    }

    func testSegmentCounts() {
        let a = skillItem("a"), b = skillItem("b"), c = skillItem("c")
        let result = checkResult([verdict("codex-cli", "~/x", rank: 0, level: .failed), verdict("codex-cli", "~/y", rank: 1)],
                                 items: [a, b, c],
                                 findings: [finding(.changed, a.id), finding(.changed, b.id), finding(.duplicate, c.id)])
        XCTAssertEqual(HarnessPresentation.copiesAttention(result), 1)
        XCTAssertEqual(HarnessPresentation.skillsAttention(result), 2)
        XCTAssertEqual(HarnessPresentation.copiesAttention(nil), 0)
        XCTAssertEqual(HarnessPresentation.skillsAttention(nil), 0)
    }

    func testSummaryLineCopy() {
        XCTAssertEqual(HarnessPresentation.summaryLine(items: 412, harnesses: 3, new: 2, changed: 4, removed: 1),
                       "412 items in 3 coding agents. 7 need a look: 2 new, 4 changed, 1 removed.")
        XCTAssertEqual(HarnessPresentation.summaryLine(items: 412, harnesses: 3, new: 0, changed: 0, removed: 0),
                       "412 items in 3 coding agents. Nothing needs a look.")
        XCTAssertEqual(HarnessPresentation.summaryLine(items: 9, harnesses: 1, new: 0, changed: 2, removed: 0),
                       "9 items in 1 coding agent. 2 need a look: 2 changed.")
        let a = skillItem("a"), b = skillItem("b"), c = skillItem("c", harness: "codex-cli")
        let result = checkResult([], items: [a, b, c],
                                 findings: [finding(.new, a.id), BaselineFinding(kind: .changed, itemIDs: [b.id, "claude-code|skill|old"], rule: nil, line: nil, detail: ""),
                                            finding(.removed, "codex-cli|skill|gone"), finding(.looksRisky, a.id)])
        XCTAssertEqual(HarnessPresentation.summaryLine(result), "3 items in 2 coding agents. 3 need a look: 1 new, 1 changed, 1 removed.")
        XCTAssertEqual(HarnessPresentation.skillsAttention(result), 3, "the summary and the segment agree")
    }

    func testLayoutThresholds() {
        XCTAssertEqual(HarnessPresentation.layout(forContentWidth: 809), .fourColumns)
        XCTAssertEqual(HarnessPresentation.layout(forContentWidth: 760), .fourColumns)
        XCTAssertEqual(HarnessPresentation.layout(forContentWidth: 609), .threeColumns)
        XCTAssertEqual(HarnessPresentation.layout(forContentWidth: 560), .threeColumns)
        XCTAssertEqual(HarnessPresentation.layout(forContentWidth: 500), .list)
    }

    func testRoleIcons() {
        XCTAssertEqual(HarnessPresentation.iconForRole[.instructions], "doc.text")
        XCTAssertEqual(HarnessPresentation.iconForRole[.mcpServer], "server.rack")
        XCTAssertEqual(HarnessPresentation.iconForRole.count, 7)
    }

    func testNoFlowCopySaysLooksFine() throws {
        let banned = try NSRegularExpression(pattern: #"\b(fine|Fine|safe|Safe)\b"#)
        func check(_ text: String) { XCTAssertNil(banned.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), text) }
        let words = (0..<10).compactMap(FlowStatus.init(rawValue:)).map(\.word)
        XCTAssertEqual(words.count, 6)
        words.forEach(check)
        check(HarnessPresentation.summaryLine(items: 1, harnesses: 1, new: 0, changed: 0, removed: 0))
        check(HarnessPresentation.summaryLine(items: 1, harnesses: 1, new: 1, changed: 0, removed: 0))
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/AISwitch")
        let files = try FileManager.default.contentsOfDirectory(atPath: sources.path).filter { $0.hasPrefix("HarnessFlow") }
        XCTAssertFalse(files.isEmpty)
        for file in files {
            let text = try String(contentsOf: sources.appendingPathComponent(file), encoding: .utf8)
            let literals = try NSRegularExpression(pattern: #""([^"\\]|\\.)*""#).matches(in: text, range: NSRange(text.startIndex..., in: text))
                .compactMap { Range($0.range, in: text).map { String(text[$0]) } }
            literals.forEach(check)
        }
    }

    // MARK: Flow map helpers

    private func pluginSkill(_ name: String, plugin: String = "tool") -> BaselineItem {
        BaselineItem(harnessID: "claude-code", kind: .skill, name: name, placeLabel: "~/.claude/plugins/cache/market/\(plugin)/1/skills/\(name)",
                     linkTargetLabel: nil, files: [BaselineFile(relativePath: "SKILL.md", sha256: BaselineItem.digest("b"), text: "b")],
                     origin: ItemOrigin(marketplace: "market", plugin: plugin, version: "1"))
    }

    func testFoldDrawnOnPathWhenAMemberIsLinked() throws {
        let plan = pluginSkill("plan"), mine = skillItem("mine")
        let flow = HarnessFlow.build(harnessID: "claude-code", items: [plan, mine], findings: [finding(.changed, plan.id)],
                                     enablement: .unread, updates: [], filter: .needsAttention, search: "")
        let when = try XCTUnwrap(flow.columns[.when]?.first { $0.foldedNodes.isEmpty })
        let path = HarnessPresentation.flowPath(in: flow, selected: when.id)
        XCTAssertTrue(path.nodes.contains("fold:source"), "a fold holding a linked member reads as on the path")
        XCTAssertTrue(path.nodes.contains("source:market"))
        XCTAssertFalse(flow.path(of: when.id).contains("fold:source"), "the core path leaves folds out")
        XCTAssertEqual(path.linked, path.nodes.filter { !$0.hasPrefix("fold:") }.count - 1)
        let narrow = HarnessPresentation.flowPath(in: flow, selected: "gives:item:\(plan.id)")
        XCTAssertFalse(narrow.nodes.contains("fold:source"), "the user folder isn't linked to the plugin skill")
        XCTAssertEqual(narrow.linked, 3, "source, plugin, when")
        let member = HarnessPresentation.flowPath(in: flow, selected: "source:Your folders")
        XCTAssertTrue(member.nodes.contains("fold:source"), "a selected folded member keeps its fold on the path")
        XCTAssertTrue(HarnessPresentation.flowPath(in: flow, selected: "fold:source").nodes.isEmpty, "a fold expands; it isn't selected")
    }

    func testOutlineGroupsSourcePluginEntryAndHonoursFilter() {
        let plan = pluginSkill("plan"), mine = skillItem("mine")
        let result = checkResult([], items: [plan, mine], findings: [finding(.changed, plan.id)])
        let all = HarnessPresentation.outline(result, harnessID: "claude-code", filter: .all, search: "")
        XCTAssertEqual(all.map(\.title), ["market", "Your folders"])
        XCTAssertEqual(all[0].children?.map(\.title), ["tool"])
        XCTAssertEqual(all[0].children?[0].children?.map(\.title), ["plan"])
        XCTAssertEqual(all[0].status, .newOrChanged)
        XCTAssertEqual(all[1].children?[0].title, "No plugin")
        let attention = HarnessPresentation.outline(result, harnessID: "claude-code", filter: .needsAttention, search: "")
        XCTAssertEqual(attention.map(\.title), ["market"])
        XCTAssertTrue(HarnessPresentation.outline(result, harnessID: "claude-code", filter: .all, search: "zzz").isEmpty)
        XCTAssertEqual(HarnessPresentation.outline(result, harnessID: "claude-code", filter: .all, search: "TOOL").map(\.title), ["market"])
    }

    func testEntrySentences() {
        let plan = pluginSkill("plan"), off = pluginSkill("x", plugin: "quiet"), mine = skillItem("mine")
        let enablement = PluginEnablement(readable: true, values: ["quiet@market": false])
        let result = HarnessCheckResult(verdicts: [], baselineItems: [plan, off, mine],
                                        baselineFindings: [finding(.changed, plan.id), finding(.looksRisky, plan.id)], flags: [], peer: nil,
                                        checkedAt: Date(), problems: [], newlyRisky: 1, enablement: enablement)
        let context = HarnessPresentation.FlowContext(result, harnessID: "claude-code")
        XCTAssertEqual(context.sentence(for: plan.id), "Changed since your last review. A pattern matched, so it's worth reading.")
        XCTAssertEqual(context.sentence(for: off.id), "Its plugin is turned off. No pattern matched.")
        XCTAssertEqual(context.sentence(for: mine.id), "No pattern matched.")
        XCTAssertEqual(context.status(of: plan.id), .worthReading)
        XCTAssertEqual(context.status(of: off.id), .turnedOff)
    }
}
