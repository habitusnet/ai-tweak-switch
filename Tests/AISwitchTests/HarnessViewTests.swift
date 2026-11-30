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

    func testRemovedOnlyAgentIsReachable() {
        let a = skillItem("a")
        let gone = BaselineFinding(kind: .removed, itemIDs: ["codex-cli|skill|~/.codex/skills/gone"], rule: nil, line: nil, detail: "gone is gone")
        let result = checkResult([], items: [a], findings: [finding(.changed, a.id), gone])
        XCTAssertEqual(HarnessPresentation.summaryLine(result), "1 item in 1 coding agent. 2 need a look: 1 changed, 1 removed.")
        XCTAssertEqual(HarnessPresentation.skillsAttention(result), 2, "the segment count equals the summary total")
        XCTAssertTrue(HarnessPresentation.flowHarnesses(result).contains("codex-cli"), "the agent is pickable")
        let flow = HarnessFlow.build(harnessID: "codex-cli", items: result.baselineItems, findings: result.baselineFindings,
                                     enablement: result.enablement, updates: [], filter: .needsAttention, search: "", entries: result.flowEntries)
        XCTAssertEqual(flow.removed.map(\.detail), ["gone is gone"], "its Removed disclosure has the finding")
    }

    func testLandingAgentIsTheFirstNeedingAttention() throws {
        let claude = skillItem("a"), codex = skillItem("b", harness: "codex-cli")
        let ids = HarnessPresentation.flowHarnesses(checkResult([], items: [claude, codex], findings: []))
        XCTAssertEqual(ids.count, 2)
        let quiet = checkResult([], items: [claude, codex], findings: [])
        XCTAssertEqual(HarnessPresentation.landingHarness(quiet), ids.first, "nothing pending: the first agent")
        let second = try XCTUnwrap(ids.last)
        let changed = second == "codex-cli" ? codex : claude
        let busy = checkResult([], items: [claude, codex], findings: [finding(.changed, changed.id)])
        XCTAssertEqual(HarnessPresentation.landingHarness(busy), second, "the first agent with something to look at")
        XCTAssertNil(HarnessPresentation.landingHarness(checkResult([], items: [], findings: [])))
    }

    func testFindingSymbolsAreNeutralForDuplicatesAndSameName() {
        XCTAssertEqual(HarnessPresentation.findingSymbol(.looksRisky), FlowStatus.worthReading.symbol)
        XCTAssertEqual(HarnessPresentation.findingSymbol(.changed), FlowStatus.newOrChanged.symbol)
        XCTAssertEqual(HarnessPresentation.findingSymbol(.new), FlowStatus.newOrChanged.symbol)
        XCTAssertEqual(HarnessPresentation.findingSymbol(.removed), FlowStatus.removed.symbol)
        XCTAssertEqual(HarnessPresentation.findingSymbol(.duplicate), "doc.on.doc")
        XCTAssertEqual(HarnessPresentation.findingSymbol(.sameNameDifferentContent), "tag")
    }

    func testMenuFailureLinkOpensThePaneThatOwnsIt() throws {
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/AISwitch/WorkspaceView.swift")
        let text = try String(contentsOf: source, encoding: .utf8)
        XCTAssertFalse(text.contains("model.show(.harnesses)"), "Harnesses opens through showHarnesses(for:) so the pane follows the finding")
        XCTAssertTrue(text.contains("model.showHarnesses(for: model.harnessAttention); openWorkspace()"))
    }

    /// Each redraw builds the flow, the context and the List from entries read once per check.
    func testFlowContextAndOutlineAtRealisticSize() {
        var items: [BaselineItem] = []
        for index in 0..<400 {
            let body = "---\nname: s\(index)\ndescription: d\n---\n" + String(repeating: "Guidance line for the agent, step by step, kept short.\n", count: 280)
            items.append(BaselineItem(harnessID: "claude-code", kind: .skill, name: "s\(index)", placeLabel: "~/.claude/plugins/cache/m/p\(index % 30)/1/skills/s\(index)",
                                      linkTargetLabel: nil, files: [BaselineFile(relativePath: "SKILL.md", sha256: BaselineItem.digest(body), text: body)],
                                      origin: ItemOrigin(marketplace: "m", plugin: "p\(index % 30)", version: "1")))
        }
        let result = checkResult([], items: items, findings: items.prefix(20).map { finding(.changed, $0.id) })
        // The budget applies to the fastest of three runs, so a pause from other work on the machine (parallel test
        // bundles, a CI runner) can't fail it, while a real slowdown makes every run slow.
        var fastest = Duration.seconds(60)
        for _ in 0..<3 {
            let elapsed = ContinuousClock().measure {
                for _ in 0..<5 {
                    _ = HarnessPresentation.skillsAttention(result)
                    _ = HarnessPresentation.landingHarness(result)
                    _ = HarnessPresentation.FlowContext(result, harnessID: "claude-code")
                    _ = HarnessPresentation.outline(result, harnessID: "claude-code", filter: .all, search: "")
                }
            }
            fastest = min(fastest, elapsed)
        }
        XCTAssertLessThan(fastest, .milliseconds(250), "no pass re-reads the captured text (fastest of three runs)")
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

    private func sizedSkill(_ name: String, plugin: String?, lines: Int) -> BaselineItem {
        let body = "---\nname: \(name)\ndescription: d\n---\n" + String(repeating: "Guidance line.\n", count: lines)
        return BaselineItem(harnessID: "claude-code", kind: .skill, name: name,
                            placeLabel: plugin.map { "~/.claude/plugins/cache/market/\($0)/1/skills/\(name)" } ?? "~/.claude/skills/\(name)",
                            linkTargetLabel: nil, files: [BaselineFile(relativePath: "SKILL.md", sha256: BaselineItem.digest(body), text: body)],
                            origin: plugin.map { ItemOrigin(marketplace: "market", plugin: $0, version: "1") })
    }

    func testGroupedListIsUnchangedByDefault() {
        let result = checkResult([], items: [pluginSkill("plan"), skillItem("mine")], findings: [])
        let plain = HarnessPresentation.outline(result, harnessID: "claude-code", filter: .all, search: "")
        let grouped = HarnessPresentation.outline(result, harnessID: "claude-code", filter: .all, search: "", sort: .grouped)
        XCTAssertEqual(plain.map(\.id), grouped.map(\.id))
        XCTAssertEqual(grouped.map(\.title), ["market", "Your folders"])
        XCTAssertFalse(grouped[0].children?[0].children?[0].caption?.contains("tool ·") ?? false, "grouped captions stay the when-it-acts text")
    }

    func testSortingFlattensAndRanks() {
        let light = sizedSkill("light", plugin: "tool", lines: 2), heavy = sizedSkill("heavy", plugin: "big", lines: 400), mine = sizedSkill("mine", plugin: nil, lines: 40)
        let result = checkResult([], items: [light, heavy, mine], findings: [])
        let rows = HarnessPresentation.outline(result, harnessID: "claude-code", filter: .all, search: "", sort: .by(.weight, ascending: false))
        XCTAssertEqual(rows.count, 3)
        XCTAssertTrue(rows.allSatisfy { $0.children == nil && $0.id.hasPrefix("entry:") })
        XCTAssertEqual(rows.map(\.title).first, "heavy")
        XCTAssertEqual(rows.map(\.title).last, "light")
        XCTAssertTrue(rows[0].caption?.hasPrefix("big · ") ?? false, "plugin name leads the caption")
        XCTAssertTrue(rows.first { $0.title == "mine" }?.caption?.hasPrefix("Your folders · ") ?? false, "source for an item with no plugin")
        let up = HarnessPresentation.outline(result, harnessID: "claude-code", filter: .all, search: "", sort: .by(.weight, ascending: true))
        XCTAssertEqual(up.map(\.title).first, "light")
        let filtered = HarnessPresentation.outline(result, harnessID: "claude-code", filter: .all, search: "heavy", sort: .by(.weight, ascending: false))
        XCTAssertEqual(filtered.map(\.title), ["heavy"], "search applies before sorting")
    }

    func testRowsCarryImpactCells() {
        let result = checkResult([], items: [pluginSkill("plan"), skillItem("mine")], findings: [])
        for sort in [ListSort.grouped, .by(.power, ascending: false)] {
            let rows = HarnessPresentation.outline(result, harnessID: "claude-code", filter: .all, search: "", sort: sort)
            let entries = rows.flatMap { $0.children ?? [] }.flatMap { $0.children ?? [] } + rows.filter { $0.children == nil }
            XCTAssertEqual(entries.count, 2)
            for row in entries {
                XCTAssertEqual(Set(row.impact.keys), Set(HarnessPresentation.effectOrder))
                XCTAssertTrue(row.accessibilityLabel.contains("Weight: "))
            }
        }
    }

    func testRowCellsMatchCoreChips() {
        let plan = sizedSkill("plan", plugin: "tool", lines: 5), mine = sizedSkill("mine", plugin: nil, lines: 5)
        let result = checkResult([], items: [plan, mine], findings: [finding(.looksRisky, plan.id)])
        let context = HarnessPresentation.FlowContext(result, harnessID: "claude-code")
        let rows = HarnessPresentation.outline(result, harnessID: "claude-code", filter: .all, search: "", sort: .by(.weight, ascending: false), context: context)
        XCTAssertEqual(rows.count, 2)
        for entry in context.entries {
            let row = rows.first { $0.id == "entry:\(entry.id)" }!
            let chips = context.chips(forItem: entry.itemID)
            for effect in ImpactEffect.allCases {
                let cell = row.impact[effect]
                if let chip = chips.first(where: { $0.effect == effect }) {
                    XCTAssertEqual(cell, chip, "\(effect) cell is the Core chip")
                } else {
                    XCTAssertEqual(cell, ImpactChip(effect: effect, symbol: ImpactChip.symbol(for: effect), text: "—"))
                }
            }
        }
        XCTAssertTrue(rows.contains { $0.impact[.findings]?.text == "—" }, "an item with no findings uses the placeholder")
    }

    func testSortLabelsAndFlip() {
        XCTAssertEqual(HarnessPresentation.sortLabel(.grouped), "Sort: Grouped")
        let first = HarnessPresentation.sortAfterPicking(.weight, from: .grouped)
        XCTAssertEqual(HarnessPresentation.sortLabel(first), "Sort: Weight, highest first")
        XCTAssertEqual(HarnessPresentation.sortLabel(HarnessPresentation.sortAfterPicking(.weight, from: first)), "Sort: Weight, lowest first")
    }

    func testListOffersChangesOncePerChangedItem() throws {
        let before = BaselineItem(harnessID: "claude-code", kind: .settingsHooksAndMCP, name: "settings.json", placeLabel: "~/.claude/settings.json",
                                  linkTargetLabel: nil, files: [BaselineFile(relativePath: "settings.json", sha256: "a", text: #"{"hooks":{"Stop":[]}}"#)])
        let text = #"{"hooks":{"Stop":[],"PreToolUse":[]}}"#
        let after = BaselineItem(harnessID: "claude-code", kind: .settingsHooksAndMCP, name: "settings.json", placeLabel: "~/.claude/settings.json",
                                 linkTargetLabel: nil, files: [BaselineFile(relativePath: "settings.json", sha256: BaselineItem.digest(text), text: text)])
        let result = HarnessCheckResult(verdicts: [], baselineItems: [after, skillItem("mine")], baselineFindings: [finding(.changed, after.id)],
                                        flags: [], peer: nil, checkedAt: Date(), problems: [], newlyRisky: 0, changedFrom: [after.id: before])
        let rows = HarnessPresentation.outline(result, harnessID: "claude-code", filter: .all, search: "")
        let entries = rows.flatMap { $0.children ?? [] }.flatMap { $0.children ?? [] }
        XCTAssertEqual(entries.filter { $0.changesItemID == after.id }.count, 1, "two hook rows, one Show changes")
        XCTAssertEqual(entries.filter { $0.title == "mine" }.first?.changesItemID, nil)
    }

    func testTurnedOffPluginEntriesKeepTheirCondition() {
        let hooks = BaselineItem(harnessID: "claude-code", kind: .settingsHooksAndMCP, name: "hooks.json",
                                 placeLabel: "~/.claude/plugins/cache/market/quiet/1/hooks/hooks.json", linkTargetLabel: nil,
                                 files: [BaselineFile(relativePath: "hooks.json", sha256: "h", text: #"{"hooks":{"Stop":[]}}"#)],
                                 origin: ItemOrigin(marketplace: "market", plugin: "quiet", version: "1"))
        let result = HarnessCheckResult(verdicts: [], baselineItems: [hooks], baselineFindings: [finding(.changed, hooks.id)], flags: [], peer: nil,
                                        checkedAt: Date(), problems: [], newlyRisky: 0,
                                        enablement: PluginEnablement(readable: true, values: ["quiet@market": false]))
        let context = HarnessPresentation.FlowContext(result, harnessID: "claude-code")
        XCTAssertEqual(context.entries.map { context.whenText($0) }, ["If turned on: on events, without asking (Stop)"])
        XCTAssertEqual(context.sentence(for: hooks.id), "Changed since your last review. Its plugin is turned off.")
    }

    func testSummarySaysWhenNothingCouldBeRead() {
        let result = HarnessCheckResult(verdicts: [], baselineItems: [], baselineFindings: [],
                                        flags: [BaselineFlag(placeLabel: "~/.claude/CLAUDE.md", reason: "a link that leads nowhere")],
                                        peer: nil, checkedAt: Date(), problems: [], newlyRisky: 0)
        XCTAssertEqual(HarnessPresentation.summaryLine(result),
                       "0 items in 0 coding agents. Some places couldn't be read; they're listed under Not read.")
        XCTAssertEqual(HarnessPresentation.summaryLine(checkResult([], items: [], findings: [])), "0 items in 0 coding agents. Nothing needs a look.")
    }

    func testEntrySentences() {
        let plan = pluginSkill("plan"), off = pluginSkill("x", plugin: "quiet"), mine = skillItem("mine")
        let enablement = PluginEnablement(readable: true, values: ["quiet@market": false])
        let result = HarnessCheckResult(verdicts: [], baselineItems: [plan, off, mine],
                                        baselineFindings: [finding(.changed, plan.id), finding(.looksRisky, plan.id)], flags: [], peer: nil,
                                        checkedAt: Date(), problems: [], newlyRisky: 1, enablement: enablement)
        let context = HarnessPresentation.FlowContext(result, harnessID: "claude-code")
        // The plugin's state is said even when something was found.
        XCTAssertEqual(context.sentence(for: plan.id),
                       "Changed since your last review. A pattern matched, so it's worth reading. Whether its plugin is turned on is unknown.")
        XCTAssertEqual(context.sentence(for: off.id), "No pattern matched. Its plugin is turned off.")
        XCTAssertEqual(context.sentence(for: mine.id), "No pattern matched.")
        XCTAssertEqual(context.status(of: plan.id), .worthReading)
        XCTAssertEqual(context.status(of: off.id), .turnedOff)
    }

    private func scriptedSkill(_ name: String) -> BaselineItem {
        BaselineItem(harnessID: "claude-code", kind: .skill, name: name, placeLabel: "~/.claude/skills/\(name)", linkTargetLabel: nil,
                     files: [BaselineFile(relativePath: "SKILL.md", sha256: BaselineItem.digest("b"), text: "b"),
                             BaselineFile(relativePath: "run.sh", sha256: BaselineItem.digest("echo"), text: "echo")])
    }

    func testNodeHeadlineForItemAndGroupNodes() {
        let a = skillItem("a"), b = skillItem("b"), c = scriptedSkill("c")
        let result = checkResult([], items: [a, b, c], findings: [finding(.looksRisky, a.id)])
        let context = HarnessPresentation.FlowContext(result, harnessID: "claude-code")
        let node: (String, [String]) -> FlowNode = { id, items in
            FlowNode(id: id, column: .gives, title: "t", detail: nil, status: .noPatternMatched,
                     entryIDs: Set(context.entries.filter { items.contains($0.itemID) }.map(\.id)))
        }
        XCTAssertEqual(context.headline(forNode: node("gives:item:\(a.id)", [a.id]))?.effect, .findings)
        XCTAssertEqual(context.headline(forNode: node("group", [b.id, c.id, skillItem("d").id]))?.text, "1 can run commands")
        let fold = FlowNode(id: "fold", column: .gives, title: "1 unchanged", detail: nil, status: .noPatternMatched, entryIDs: [],
                            foldedNodes: [node("gives:item:\(b.id)", [b.id])])
        XCTAssertNil(context.headline(forNode: fold))
    }

    func testDetailChipsPerItem() {
        let c = scriptedSkill("c")
        let result = checkResult([], items: [c], findings: [finding(.looksRisky, c.id)])
        let context = HarnessPresentation.FlowContext(result, harnessID: "claude-code")
        let chips = context.chips(forItem: c.id)
        XCTAssertEqual(chips.map(\.effect), result.impacts[c.id]!.chips(harnessLabel: HarnessPresentation.harnessLabel).map(\.effect))
        XCTAssertEqual(chips.first?.effect, .findings)
        XCTAssertTrue(chips.allSatisfy { !$0.symbol.isEmpty && !$0.text.isEmpty })
        XCTAssertEqual(HarnessPresentation.harnessLabel("claude-code"), "Claude Code")
        XCTAssertEqual(HarnessPresentation.harnessLabel("nope"), "nope")
        XCTAssertTrue(context.chips(forItem: "missing").isEmpty)
    }
    // MARK: Final-review fixes

    private func flatten(_ rows: [HarnessPresentation.OutlineRow]) -> [HarnessPresentation.OutlineRow] {
        rows.flatMap { [$0] + flatten($0.children ?? []) }
    }

    func testEntryRowsShowTheirOwnPowerAndReach() throws {
        let text = "[mcp_servers.web]\nurl = \"https://h\"\n[mcp_servers.db]\ncommand = \"x\"\n[hooks.Stop]\n"
        let config = BaselineItem(harnessID: "codex-cli", kind: .settingsHooksAndMCP, name: "config.toml", placeLabel: "~/.codex/config.toml",
                                  linkTargetLabel: nil, files: [BaselineFile(relativePath: "config.toml", sha256: BaselineItem.digest(text), text: text)])
        let result = checkResult([], items: [config], findings: [])
        let context = HarnessPresentation.FlowContext(result, harnessID: "codex-cli")
        let hook = try XCTUnwrap(context.entries.first { $0.role == .hook })
        let web = try XCTUnwrap(context.entries.first { $0.label == "web" })
        let db = try XCTUnwrap(context.entries.first { $0.label == "db" })
        for sort in [ListSort.grouped, .by(.power, ascending: false)] {
            let rows = flatten(HarnessPresentation.outline(result, harnessID: "codex-cli", filter: .all, search: "", sort: sort, context: context))
            func power(_ entry: FlowEntry) -> String? { rows.first { $0.id == "entry:\(entry.id)" }?.impact[.power]?.text }
            XCTAssertEqual(power(hook), "Runs commands", "\(sort)")
            XCTAssertEqual(power(web), "Reaches the network", "\(sort)")
            XCTAssertEqual(power(db), "Starts a program", "\(sort)")
        }
        let node = FlowNode(id: "gives:Settings files|hook", column: .gives, title: "Hooks", detail: nil, status: .noPatternMatched, entryIDs: [hook.id])
        XCTAssertEqual(context.headline(forNode: node)?.text, "Runs commands")
        XCTAssertEqual(context.chips(forItem: config.id, entries: [web]).first { $0.effect == .power }?.text, "Reaches the network")
        XCTAssertEqual(context.chips(forItem: config.id).first { $0.effect == .power }?.text, "Reaches the network", "the whole file")
    }

    func testOnlyNotableValuesAreTinted() {
        let plain = skillItem("plain"), c = scriptedSkill("c")
        let result = checkResult([], items: [plain, c], findings: [finding(.looksRisky, c.id)])
        let context = HarnessPresentation.FlowContext(result, harnessID: "claude-code")
        for chip in context.chips(forItem: plain.id) {
            XCTAssertEqual(HarnessPresentation.impactColor(chip), .secondary, chip.text)
        }
        let chips = context.chips(forItem: c.id)
        XCTAssertEqual(chips.first { $0.effect == .findings }.map(HarnessPresentation.impactColor), .red)
        XCTAssertEqual(chips.first { $0.effect == .power }.map(HarnessPresentation.impactColor), .orange)
        XCTAssertEqual(chips.first { $0.effect == .origin }.map(HarnessPresentation.impactColor), .secondary)
    }

    func testOriginFirstPickStartsAToZ() {
        let first = HarnessPresentation.sortAfterPicking(.origin, from: .grouped)
        XCTAssertEqual(HarnessPresentation.sortLabel(first), "Sort: Origin, A to Z")
        XCTAssertEqual(HarnessPresentation.sortLabel(HarnessPresentation.sortAfterPicking(.origin, from: first)), "Sort: Origin, Z to A")
        XCTAssertEqual(HarnessPresentation.sortLabel(HarnessPresentation.sortAfterPicking(.origin, from: .by(.weight, ascending: false))),
                       "Sort: Origin, A to Z")
    }
}
