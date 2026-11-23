import XCTest
@testable import AISwitchCore

final class HarnessImpactTests: XCTestCase {
    private let claude = "claude-code"

    private func file(_ path: String, _ text: String) -> BaselineFile {
        BaselineFile(relativePath: path, sha256: BaselineItem.digest(text), text: text)
    }

    private func origin(_ plugin: String = "tool", version: String? = "1.0.0") -> ItemOrigin {
        ItemOrigin(marketplace: "market", plugin: plugin, version: version)
    }

    private func skill(_ name: String, _ text: String, extra: [BaselineFile] = [], origin: ItemOrigin? = nil,
                       harness: String = "claude-code") -> BaselineItem {
        let place = origin.map { "~/.claude/plugins/cache/\($0.marketplace)/\($0.plugin)/\($0.version ?? "x")/skills/\(name)" } ?? "~/.\(harness)/skills/\(name)"
        return BaselineItem(harnessID: harness, kind: .skill, name: name, placeLabel: place, linkTargetLabel: nil,
                            files: [file("SKILL.md", text)] + extra, origin: origin)
    }

    private func settings(_ name: String, _ text: String, harness: String = "claude-code") -> BaselineItem {
        BaselineItem(harnessID: harness, kind: .settingsHooksAndMCP, name: name, placeLabel: "~/\(name)", linkTargetLabel: nil,
                     files: [file(name, text)])
    }

    private func instructions(_ text: String) -> BaselineItem {
        BaselineItem(harnessID: claude, kind: .instructions, name: "CLAUDE.md", placeLabel: "~/.claude/CLAUDE.md", linkTargetLabel: nil,
                     files: [file("CLAUDE.md", text)])
    }

    private func finding(_ kind: BaselineFindingKind, _ ids: [String], detail: String = "") -> BaselineFinding {
        BaselineFinding(kind: kind, itemIDs: ids, rule: kind == .looksRisky ? "rule" : nil, line: nil, detail: detail)
    }

    private func impacts(_ items: [BaselineItem], _ findings: [BaselineFinding] = [], enablement: PluginEnablement = .unread,
                         updates: [PluginUpdate] = [], dates: [String: ItemDates] = [:]) -> [String: ItemImpact] {
        HarnessImpact.impacts(items: items, findings: findings, entries: HarnessFlow.entriesByItem(items),
                              enablement: enablement, updates: updates, dates: dates)
    }

    private func impact(_ item: BaselineItem, _ findings: [BaselineFinding] = [], updates: [PluginUpdate] = []) throws -> ItemImpact {
        try XCTUnwrap(impacts([item], findings, updates: updates)[item.id])
    }

    // MARK: Weight and loading

    func testInstructionFileWeighsEverySession() throws {
        let result = try impact(instructions(String(repeating: "a", count: 400)))
        XCTAssertEqual(result.loading, .everySession)
        XCTAssertEqual(result.everySessionTokens, 100)
        XCTAssertNil(result.onUseTokens)
        XCTAssertEqual(result.reach, [claude])
        XCTAssertEqual(result.power, [])
        XCTAssertNil(result.origin)
        XCTAssertNil(result.pluginState)
    }

    func testTokensRoundUp() {
        XCTAssertEqual(HarnessImpact.tokens(""), 0)
        XCTAssertEqual(HarnessImpact.tokens("abc"), 1)
        XCTAssertEqual(HarnessImpact.tokens("abcde"), 2)
    }

    func testClaudeSkillSplitsDescriptionAndBody() throws {
        let text = "---\nname: deploy\ndescription: Deploys the app\n---\n" + String(repeating: "Step.\n", count: 50)
        let result = try impact(skill("deploy", text))
        XCTAssertEqual(result.loading, .onUse)
        XCTAssertEqual(result.everySessionTokens, 4, "\"Deploys the app\" is 15 characters")
        XCTAssertEqual(result.onUseTokens, HarnessImpact.tokens(text), "the whole SKILL.md enters on use")
    }

    func testListingAddsWhenToUseAndStopsAtTheCap() throws {
        let both = try impact(skill("a", "---\ndescription: Deploys the app\nwhen_to_use: \"on deploy\"\n---\nBody\n"))
        XCTAssertEqual(both.everySessionTokens, HarnessImpact.tokens("Deploys the app" + "on deploy"))
        let long = try impact(skill("b", "---\ndescription: \(String(repeating: "d", count: 3_000))\n---\nBody\n"))
        XCTAssertEqual(long.everySessionTokens, 1_536 / 4, "the listing keeps at most 1,536 characters per skill")
    }

    func testSkillWithoutDescriptionListsItsFirstLine() throws {
        let text = "---\nname: deploy\n---\n\n# Deploy the app\nMore.\n"
        let result = try impact(skill("deploy", text))
        XCTAssertEqual(result.everySessionTokens, HarnessImpact.tokens("# Deploy the app"), "the docs: the first non-empty line stands in")
        XCTAssertEqual(result.onUseTokens, HarnessImpact.tokens(text))
        let noFrontmatter = try impact(skill("plain", "\nFirst line\nSecond\n"))
        XCTAssertEqual(noFrontmatter.everySessionTokens, HarnessImpact.tokens("First line"))
        let empty = try impact(skill("empty", "---\nname: e\n---\n"))
        XCTAssertEqual(empty.everySessionTokens, 0, "nothing to list but the name")
    }

    func testDescriptionNotInContextWhenOnlyYouCanCallIt() throws {
        let result = try impact(skill("a", "---\ndescription: Deploys the app\ndisable-model-invocation: true\n---\nBody\n"))
        XCTAssertEqual(result.loading, .onUse)
        XCTAssertEqual(result.everySessionTokens, 0)
        XCTAssertNotNil(result.onUseTokens)
    }

    func testUnreadableDescriptionOrInvocationIsUnknown() throws {
        for text in ["---\ndescription: >\n  folded\n---\nBody\n", "---\ndescription: one\n  two\n---\nBody\n",
                     "---\ndescription: \"open quote\n---\nBody\n", "---\ndescription: d\n"] {
            let result = try impact(skill("a", text))
            XCTAssertNil(result.everySessionTokens, text)
            XCTAssertEqual(result.loading, .onUse, text)
        }
        let neither = try impact(skill("b", "---\ndisable-model-invocation: true\nuser-invocable: false\n---\nBody\n"))
        XCTAssertEqual(neither.loading, .unknown)
        XCTAssertNil(neither.everySessionTokens)
        XCTAssertNil(neither.onUseTokens)
    }

    func testClaudeCommandFollowsTheSkillRule() throws {
        let text = "---\ndescription: Ships it\n---\nDo the thing.\n"
        let command = BaselineItem(harnessID: claude, kind: .command, name: "ship", placeLabel: "~/.claude/commands/ship.md",
                                   linkTargetLabel: nil, files: [file("ship.md", text)])
        let result = try impact(command)
        XCTAssertEqual(result.loading, .onUse)
        XCTAssertEqual(result.everySessionTokens, 2)
        XCTAssertEqual(result.onUseTokens, HarnessImpact.tokens(text))
    }

    func testOtherKindsHaveUnknownWeight() throws {
        let codex = try impact(skill("a", "---\ndescription: d\n---\nBody\n", harness: "codex-cli"))
        XCTAssertEqual(codex.loading, .unknown)
        XCTAssertNil(codex.everySessionTokens)
        XCTAssertNil(codex.onUseTokens)
        let agent = try impact(BaselineItem(harnessID: claude, kind: .agent, name: "a", placeLabel: "~/.claude/agents/a.md",
                                            linkTargetLabel: nil, files: [file("a.md", "Agent\n")]))
        XCTAssertEqual(agent.loading, .unknown)
        XCTAssertNil(agent.everySessionTokens)
        XCTAssertEqual(agent.power, [])
    }

    func testItemWithoutFilesHasUnknownWeight() throws {
        let item = BaselineItem(harnessID: claude, kind: .skill, name: "x", placeLabel: "~/.claude/skills/x", linkTargetLabel: nil, files: [])
        let result = try impact(item)
        XCTAssertNil(result.everySessionTokens)
        XCTAssertNil(result.onUseTokens)
        XCTAssertEqual(result.power, [])
    }

    func testSettingsLoadingFollowsItsEntries() throws {
        let both = try impact(settings(".claude.json", #"{"mcpServers": {"db": {"command": "x"}}}"#))
        XCTAssertEqual(both.loading, .atAgentStart)
        XCTAssertNil(both.everySessionTokens)
        let project = try impact(settings(".claude.json", #"{"projects": {"/p": {"mcpServers": {"db": {"command": "x"}}}}}"#))
        XCTAssertEqual(project.loading, .atAgentStart)
        let hooks = try impact(settings("settings.json", #"{"hooks": {"Stop": []}}"#))
        XCTAssertEqual(hooks.loading, .onUse)
        let undocumented = try impact(settings("settings.json", #"{"mcpServers": {"db": {"command": "x"}}}"#))
        XCTAssertEqual(undocumented.loading, .unknown)
    }

    // MARK: Power

    func testPowerFromHooksMcpAndScripts() throws {
        XCTAssertEqual(try impact(settings("settings.json", #"{"hooks": {"PreToolUse": [{"hooks": [{"type": "command", "command": "x"}]}]}}"#)).power,
                       [.runsCommands])
        XCTAssertEqual(try impact(settings(".claude.json", #"{"mcpServers": {"db": {"command": "x"}}}"#)).power, [.startsProgram])
        XCTAssertEqual(try impact(settings(".claude.json", #"{"mcpServers": {"web": {"url": "https://h"}}}"#)).power, [.reachesNetwork])
        XCTAssertEqual(try impact(skill("run", "Body\n", extra: [file("run.sh", "echo\n")])).power, [.runsCommands])
        XCTAssertEqual(try impact(skill("plain", "Body\n", extra: [file("notes.md", "x\n")])).power, [])
    }

    func testPowerFromEveryServerShape() throws {
        let toml = "[mcp_servers.db]\ncommand = \"x\"\n[mcp_servers.web]\n\"url\" = \"https://h\"\n[hooks.Stop]\n"
        XCTAssertEqual(try impact(settings("config.toml", toml, harness: "codex-cli")).power, [.runsCommands, .startsProgram, .reachesNetwork])
        let opencode = #"{"mcp": {"servers": {"db": {"command": ["x"]}}}}"#
        XCTAssertEqual(try impact(settings("opencode.json", opencode, harness: "opencode")).power, [.startsProgram])
        let older = #"{"mcp": {"web": {"url": "https://h"}}}"#
        XCTAssertEqual(try impact(settings("opencode.json", older, harness: "opencode")).power, [.reachesNetwork])
        let project = #"{"projects": {"/p": {"mcpServers": {"db": {"command": "x"}}}}}"#
        XCTAssertEqual(try impact(settings(".claude.json", project)).power, [.startsProgram])
    }

    func testPowerReadsTheServerKeysOnFlowEntries() throws {
        let item = settings(".claude.json", #"{"mcpServers": {"db": {"command": "x", "args": []}}}"#)
        let entries = HarnessActivation.entries(for: item)
        XCTAssertEqual(entries.map(\.serverKeys), [["command", "args"]])
        let toml = settings("config.toml", "[mcp_servers.db]\n\"url\" = \"https://h\"\nenabled = false\n[mcp_servers.db.env]\nA = \"1\"\n", harness: "codex-cli")
        XCTAssertEqual(HarnessActivation.entries(for: toml).map(\.serverKeys), [["url", "enabled"]])
        let shared = [item.id: entries.map { FlowEntry(id: $0.id, itemID: $0.itemID, label: $0.label, role: $0.role, activation: $0.activation, serverKeys: ["url"]) }]
        let result = HarnessImpact.impacts(items: [item], findings: [], entries: shared, enablement: .unread, updates: [], dates: [:])
        XCTAssertEqual(result[item.id]?.power, [.reachesNetwork], "power comes from the shared entries, not a second parse")
    }

    func testServerWithNeitherKeyCantBeTold() throws {
        XCTAssertNil(try impact(settings(".claude.json", #"{"mcpServers": {"db": {"type": "x"}}}"#)).power)
        XCTAssertNil(try impact(settings("config.toml", "[mcp_servers.db]\nenabled = true\n", harness: "codex-cli")).power)
        XCTAssertEqual(try impact(settings(".claude.json", #"{"mcpServers": {"a": {}, "b": {"command": "x"}}}"#)).power, [.startsProgram])
        XCTAssertNil(try impact(settings("settings.json", "not json")).power, "unparsed settings can't be told")
    }

    func testRedactedCaptureKeepsCommandAndURL() throws {
        let raw = #"{"mcpServers": {"db": {"command": "npx", "env": {"API_KEY": "sk-1234567890abcdef"}}, "web": {"url": "https://u:p@h/x?key=1", "headers": {"Authorization": "Bearer abc"}}}, "apiKey": "x"}"#
        let captured = try XCTUnwrap(SettingsExtractor.extractJSON(Data(raw.utf8)))
        XCTAssertFalse(captured.contains("sk-1234567890abcdef"))
        XCTAssertEqual(try impact(settings(".claude.json", captured)).power, [.startsProgram, .reachesNetwork])
        let toml = try XCTUnwrap(SettingsExtractor.extractTOML("[mcp_servers.db]\ncommand = \"npx\"\n[mcp_servers.web]\nurl = \"https://h/x?token=1\"\n"))
        XCTAssertEqual(try impact(settings("config.toml", toml, harness: "codex-cli")).power, [.startsProgram, .reachesNetwork])
    }

    // MARK: Change, reach, findings, origin, dates

    func testChangeSignals() throws {
        let fresh = skill("fresh", "A\n")
        XCTAssertEqual(try impact(fresh, [finding(.new, [fresh.id])]).change, [.newSinceReview])

        let edited = skill("edited", "B\n", origin: origin())
        XCTAssertEqual(try impact(edited, [finding(.changed, [edited.id])]).change, [.changedSinceReview, .changedWithoutPluginUpdate])

        let mine = skill("mine", "C\n")
        XCTAssertEqual(try impact(mine, [finding(.changed, [mine.id])]).change, [.changedSinceReview], "no plugin, no plugin-update claim")

        let moved = skill("moved", "D\n", origin: origin(version: "2.0.0"))
        let oldID = "claude-code|skill|~/.claude/plugins/cache/market/tool/1.0.0/skills/moved"
        let update = PluginUpdate(key: "tool@market", from: "1.0.0", to: "2.0.0")
        XCTAssertEqual(try impact(moved, [finding(.changed, [moved.id, oldID])]).change, [.changedSinceReview])
        XCTAssertEqual(try impact(moved, [finding(.changed, [moved.id, oldID])], updates: [update]).change,
                       [.changedSinceReview, .pluginUpdatedSinceReview])
        XCTAssertEqual(try impact(moved, updates: [update]).change, [.pluginUpdatedSinceReview])
        XCTAssertEqual(try impact(moved).change, [])
    }

    func testReachIncludesHarnessesWithIdenticalContent() throws {
        let mine = skill("a", "Same\n")
        let codex = skill("a", "Same\n", harness: "codex-cli")
        let other = skill("b", "Same\n")
        let unrelated = skill("c", "Other\n")
        let result = impacts([codex, mine, other, unrelated], [finding(.duplicate, [mine.id, codex.id, other.id].sorted())])
        XCTAssertEqual(result[mine.id]?.reach, ["claude-code", "codex-cli"])
        XCTAssertEqual(result[codex.id]?.reach, ["codex-cli", "claude-code"])
        XCTAssertEqual(result[unrelated.id]?.reach, ["claude-code"])
    }

    func testFindingsCarryRuleDetails() throws {
        let item = skill("a", "x\n")
        let other = skill("b", "y\n")
        let findings = [finding(.looksRisky, [item.id], detail: "First (SKILL.md, line 1)."), finding(.looksRisky, [other.id], detail: "Other"),
                        finding(.new, [item.id], detail: "a is new"), finding(.looksRisky, [item.id], detail: "Second (SKILL.md, line 4).")]
        XCTAssertEqual(impacts([item, other], findings)[item.id]?.findings, ["First (SKILL.md, line 1).", "Second (SKILL.md, line 4)."])
    }

    func testOriginPluginStateAndDates() throws {
        let item = skill("a", "x\n", origin: origin())
        let dates = ItemDates(firstSeen: Date(timeIntervalSince1970: 1), lastChanged: Date(timeIntervalSince1970: 2))
        let result = impacts([item], enablement: PluginEnablement(readable: true, values: ["tool@market": false]), dates: [item.id: dates])[item.id]
        XCTAssertEqual(result?.origin, origin())
        XCTAssertEqual(result?.pluginState, .off)
        XCTAssertEqual(result?.dates, dates)
        XCTAssertEqual(impacts([item])[item.id]?.pluginState, .unknown)
    }

    func testCheckResultBuildsImpactsFromItsOwnFields() throws {
        let item = skill("a", "x\n", origin: origin())
        let result = HarnessCheckResult(verdicts: [], baselineItems: [item], baselineFindings: [finding(.new, [item.id])], flags: [], peer: nil,
                                        checkedAt: Date(), problems: [], newlyRisky: 0,
                                        pluginUpdates: [PluginUpdate(key: "tool@market", from: nil, to: nil)],
                                        enablement: PluginEnablement(readable: true, values: ["tool@market": true]))
        let impact = try XCTUnwrap(result.impacts[item.id])
        XCTAssertEqual(impact.change, [.newSinceReview, .pluginUpdatedSinceReview])
        XCTAssertEqual(impact.pluginState, .on)
    }

    func testImpactsBuiltOnceForFiveHundredItems() {
        let items = HarnessFlowTests.realisticItems()
        let findings = items.prefix(40).map { finding(.changed, [$0.id]) }
        let start = Date()
        let result = HarnessCheckResult(verdicts: [], baselineItems: items, baselineFindings: findings, flags: [], peer: nil,
                                        checkedAt: Date(), problems: [], newlyRisky: 0,
                                        enablement: PluginEnablement(readable: true, values: [:]))
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.25)
        XCTAssertEqual(result.impacts.count, items.count)
        XCTAssertEqual(result.impacts[items[0].id]?.everySessionTokens, HarnessImpact.tokens("Reads and plans step 0."))
    }
}
