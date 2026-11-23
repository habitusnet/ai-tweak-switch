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
        XCTAssertEqual(try impact(edited, [finding(.changed, [edited.id])]).change, [.changedWithoutPluginUpdate, .changedSinceReview],
                       "sorted most pressing first")
        // A version bump in place (one id, no move): the update explains the change, so it is not a quiet change.
        XCTAssertEqual(try impact(edited, [finding(.changed, [edited.id])], updates: [PluginUpdate(key: "tool@market", from: "0.9.0", to: "1.0.0")]).change,
                       [.changedSinceReview, .pluginUpdatedSinceReview])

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

    // MARK: Presentation

    private let labels: (String) -> String = { ["claude-code": "Claude Code", "codex-cli": "Codex"][$0] ?? $0 }

    private static let seen = ItemDates(firstSeen: Date(timeIntervalSince1970: 1_700_000_000), lastChanged: Date(timeIntervalSince1970: 1_700_000_000))

    private func make(_ id: String = "a", harness: String = "claude-code", reach: [String]? = nil, loading: Loading = .unknown,
                      power: Set<PowerSignal>? = [], every: Int? = nil, onUse: Int? = nil, origin: ItemOrigin? = nil,
                      state: PluginState? = nil, change: [ChangeSignal] = [], dates: ItemDates? = HarnessImpactTests.seen,
                      findings: [String] = [], kind: ExtensionKind = .skill, changeKnown: Bool = true, servers: Int = 0) -> ItemImpact {
        ItemImpact(itemID: id, harnessID: harness, reach: reach ?? [harness], loading: loading, power: power,
                   everySessionTokens: every, onUseTokens: onUse, origin: origin, pluginState: state, change: change,
                   dates: dates, findings: findings, kind: kind, changeKnown: changeKnown, mcpServers: servers)
    }

    func testChipsFollowHeadlineOrderWithExactCopy() {
        let first = Date(timeIntervalSince1970: 1_700_000_000)
        let item = make(reach: ["claude-code", "codex-cli"], loading: .everySession, power: [.runsCommands, .reachesNetwork],
                        every: 3_140, onUse: 850, origin: origin("tool"), state: .off, change: [.changedSinceReview, .newSinceReview].sorted(),
                        dates: ItemDates(firstSeen: first, lastChanged: first), findings: ["curl pipe", "other"])
        let chips = item.chips(harnessLabel: labels)
        XCTAssertEqual(chips.map(\.effect), ImpactEffect.allCases)
        XCTAssertEqual(chips.map(\.symbol), ["exclamationmark.triangle", "bolt", "arrow.triangle.2.circlepath",
                                             "gauge.with.dots.needle.33percent", "scope", "shippingbox"])
        XCTAssertEqual(chips.map(\.text), ["2 rules: curl pipe", "Reaches the network", "New since review · Changed since review",
                                           "≈ 3.1k tok every session · ≈ 850 tok on use",
                                           "Claude Code · always loaded + Codex", "tool (market), turned off"])
        XCTAssertEqual(make(findings: ["x"]).chips(harnessLabel: labels).first?.text, "1 rule: x")
        let plain = make(loading: .onUse, power: nil, dates: ItemDates(firstSeen: first, lastChanged: first)).chips(harnessLabel: labels)
        XCTAssertEqual(plain.map(\.effect), Array(ImpactEffect.allCases.dropFirst()))
        XCTAssertEqual(plain.map(\.text), ["Power unknown", "Unchanged since " + first.formatted(date: .abbreviated, time: .omitted),
                                           "Weight unknown", "Claude Code · on use", "Your folder"])
        XCTAssertEqual(make(power: []).chips(harnessLabel: labels)[0].text, "Text only")
        XCTAssertEqual(make(power: [.startsProgram]).chips(harnessLabel: labels)[0].text, "Starts a program")
        XCTAssertEqual(make(power: [.runsCommands]).chips(harnessLabel: labels)[0].text, "Runs commands")
        XCTAssertEqual(make(change: [.pluginUpdatedSinceReview]).chips(harnessLabel: labels)[1].text, "Plugin updated since review")
        XCTAssertEqual(make(loading: .atAgentStart).chips(harnessLabel: labels).first { $0.effect == .reach }?.text, "Claude Code · at start")
        XCTAssertEqual(make(origin: origin(), state: .unknown).chips(harnessLabel: labels).last?.text, "tool (market), on or off unknown")
        XCTAssertEqual(make(kind: .settingsHooksAndMCP).chips(harnessLabel: labels).last, ImpactChip(effect: .origin, symbol: "folder", text: "Settings file"))
        XCTAssertEqual(make(kind: .instructions).chips(harnessLabel: labels).last?.text, "Instruction file")
    }

    func testHeadlineFallsBackToOrigin() {
        XCTAssertEqual(make().headline(harnessLabel: labels), ImpactChip(effect: .origin, symbol: "folder", text: "Your folder"))
        XCTAssertEqual(make(power: [.runsCommands], findings: ["x"]).headline(harnessLabel: labels).effect, .findings)
        XCTAssertEqual(make(power: [.runsCommands], every: 10).headline(harnessLabel: labels).text, "Runs commands")
        XCTAssertEqual(make(every: 10).headline(harnessLabel: labels).effect, .weight)
        XCTAssertEqual(make(reach: ["claude-code", "codex-cli"]).headline(harnessLabel: labels).effect, .reach)
    }

    func testTokenFormatting() {
        XCTAssertEqual(ItemImpact.tokenText(850), "≈ 850 tok")
        XCTAssertEqual(ItemImpact.tokenText(3_140), "≈ 3.1k tok")
    }

    func testSortKeysPutUnknownLast() {
        XCTAssertNil(make(power: nil).sortKey(.power))
        XCTAssertEqual(make(power: []).sortKey(.power), 0)
        XCTAssertEqual(make(power: [.runsCommands, .startsProgram]).sortKey(.power), 2)
        XCTAssertNil(make().sortKey(.weight))
        XCTAssertEqual(make(every: 5, onUse: 7).sortKey(.weight), 12)
        XCTAssertNil(make().sortKey(.origin))
        XCTAssertEqual(make(change: [.newSinceReview, .changedSinceReview]).sortKey(.change), 4, "ranked by the most pressing signal")
        let items = [make("b", power: nil), make("c", power: [.reachesNetwork]), make("a", power: []), make("d", power: [])]
        let name: (String) -> String = { $0 }
        XCTAssertEqual(ImpactSort.order(items, by: .power, ascending: true, name: name).map(\.itemID), ["a", "d", "c", "b"])
        XCTAssertEqual(ImpactSort.order(items, by: .power, ascending: false, name: name).map(\.itemID), ["c", "a", "d", "b"])
        let origins = [make("x", origin: origin("Zed")), make("y", origin: origin("alpha")), make("z")]
        XCTAssertEqual(ImpactSort.order(origins, by: .origin, ascending: true, name: name).map(\.itemID), ["y", "z", "x"])
    }

    func testSummaryTotalsSkipTurnedOffAndSayAtLeast() {
        let on = make("a", every: 1_000), off = make("b", every: 5_000, origin: origin("p"), state: .off)
        XCTAssertEqual(ImpactSummary.make([on, off]).line, "≈ 1.0k tok every session · 1 plugin")
        XCTAssertEqual(ImpactSummary.make([on, make("c")]).line, "at least ≈ 1.0k tok every session")
        XCTAssertEqual(ImpactSummary.make([make("c")]).line, "No pattern matched, nothing changed.")
        XCTAssertNil(ImpactSummary.make([make("c")]).headline)
    }

    func testSummaryLineExactCopy() {
        var items: [ItemImpact] = []
        // Every item has a known (zero) every-session weight so the total is exact, not "at least".
        func make(_ id: String, reach: [String]? = nil, power: Set<PowerSignal>? = [], every: Int? = 0, origin: ItemOrigin? = nil,
                  change: [ChangeSignal] = [], findings: [String] = [], servers: Int = 0) -> ItemImpact {
            self.make(id, reach: reach, power: power, every: every, origin: origin, change: change, findings: findings, servers: servers)
        }
        for i in 0..<2 { items.append(make("w\(i)", findings: ["x"])) }
        for i in 0..<4 { items.append(make("r\(i)", power: [.runsCommands])) }
        items.append(make("m0", power: [.startsProgram], servers: 1)); items.append(make("m1", power: [.reachesNetwork], servers: 1))
        items.append(make("m2", power: [.startsProgram, .reachesNetwork], servers: 2))
        items.append(make("big", every: 9_800))
        for i in 0..<12 { items.append(make("s\(i)", reach: ["claude-code", "codex-cli"])) }
        for i in 0..<4 { items.append(make("c\(i)", change: [.changedWithoutPluginUpdate, .changedSinceReview])) }
        let summary = ImpactSummary.make(items + [make("p1", origin: origin("a")), make("p2", origin: origin("b")), make("p3", origin: origin("c"))])
        XCTAssertEqual(summary.line, "2 worth reading · 7 can run commands · 4 MCP servers · ≈ 9.8k tok every session · 12 shared with other agents · 4 changed without a plugin update · 3 plugins")
        XCTAssertEqual(ImpactSummary.make([make("a", power: [.startsProgram], origin: origin("a"), servers: 1)]).line, "1 can run commands · 1 MCP server · 1 plugin")
        XCTAssertEqual(summary.headline, ImpactChip(effect: .findings, symbol: "exclamationmark.triangle", text: "2 worth reading", notable: true))
        let power = ImpactSummary.make([make("a", power: [.runsCommands]), make("b", power: [.runsCommands])])
        XCTAssertEqual(power.headline, ImpactChip(effect: .power, symbol: "bolt", text: "2 can run commands", notable: true))
    }

    func testNoCopySaysSafeOrHarmful() {
        let first = Date(timeIntervalSince1970: 0)
        let item = make(reach: ["claude-code", "codex-cli"], loading: .everySession, power: [.reachesNetwork], every: 10, onUse: 3,
                        origin: origin(), state: .unknown, change: [.newSinceReview], dates: ItemDates(firstSeen: first, lastChanged: first), findings: ["pattern"])
        let texts = item.chips(harnessLabel: labels).map(\.text) + [ImpactSummary.make([item]).line, ImpactSummary.make([make()]).line]
        for text in texts {
            for word in ["safe", "harmful", "malicious", "looks fine"] { XCTAssertFalse(text.lowercased().contains(word), text) }
        }
    }
    // MARK: Final-review fixes

    func testChangeChipShowsEverySignalWithoutContradiction() {
        func text(_ change: [ChangeSignal]) -> String { make(change: change).chips(harnessLabel: labels)[1].text }
        XCTAssertEqual(text([.changedWithoutPluginUpdate, .changedSinceReview]), "Changed without a plugin update",
                       "the quiet change says what \"Changed since review\" says, and more")
        XCTAssertEqual(text([.newSinceReview, .pluginUpdatedSinceReview]), "New since review · Plugin updated since review")
        XCTAssertEqual(text([.changedSinceReview, .pluginUpdatedSinceReview]), "Changed since review · Plugin updated since review")
        XCTAssertEqual(text([.changedSinceReview]), "Changed since review")
        XCTAssertEqual(make(change: [.changedWithoutPluginUpdate, .changedSinceReview]).headline(harnessLabel: labels).text,
                       "Changed without a plugin update")
        // Most pressing first: new, quiet change, change, plugin update, unchanged, then Unknown last.
        let items = [make("u", change: []), make("p", change: [.pluginUpdatedSinceReview]), make("x", dates: nil),
                     make("c", change: [.changedSinceReview]), make("q", change: [.changedWithoutPluginUpdate, .changedSinceReview]),
                     make("n", change: [.newSinceReview])]
        XCTAssertEqual(ImpactSort.order(items, by: .change, ascending: false, name: { $0 }).map(\.itemID), ["n", "q", "c", "p", "u", "x"])
    }

    func testUnchangedSinceUsesTheLastChangedDate() {
        let first = Date(timeIntervalSince1970: 1_696_118_400), changed = Date(timeIntervalSince1970: 1_699_574_400)
        let item = make(dates: ItemDates(firstSeen: first, lastChanged: changed))
        XCTAssertEqual(item.chips(harnessLabel: labels)[1].text, "Unchanged since " + changed.formatted(date: .abbreviated, time: .omitted))
    }

    func testChangeIsUnknownWithoutDatesOrAReviewedState() throws {
        for item in [make(dates: nil), make(changeKnown: false)] {
            let chip = item.chips(harnessLabel: labels)[1]
            XCTAssertEqual(chip, ImpactChip(effect: .change, symbol: "questionmark.circle", text: "Change unknown"))
            XCTAssertNil(item.sortKey(.change))
            XCTAssertFalse(ImpactSummary.make([item]).line.contains("nothing changed"))
        }
        XCTAssertEqual(make(power: nil).chips(harnessLabel: labels)[0], ImpactChip(effect: .power, symbol: "questionmark.circle", text: "Power unknown"))
        XCTAssertEqual(ImpactSummary.make([make()]).line, "No pattern matched, nothing changed.")
        XCTAssertEqual(ImpactSummary.make([make(dates: nil)]).line, "No pattern matched.")

        let skill = skill("a", "x\n")
        let unread = HarnessCheckResult(verdicts: [], baselineItems: [skill], baselineFindings: [], flags: [], peer: nil, checkedAt: Date(),
                                        problems: [], newlyRisky: 0, itemDates: [skill.id: HarnessImpactTests.seen], changeKnown: false)
        XCTAssertEqual(try XCTUnwrap(unread.impacts[skill.id]).chips(harnessLabel: labels)[1].text, "Change unknown")
    }

    func testSummaryNeverSaysNothingChangedWhenAnItemChanged() {
        for change in [[ChangeSignal.newSinceReview], [.changedSinceReview], [.pluginUpdatedSinceReview]] {
            XCTAssertEqual(ImpactSummary.make([make("a", change: change), make("b")]).line, "No pattern matched.", "\(change)")
        }
    }

    func testOneEntryShowsItsOwnPowerAndReach() throws {
        let toml = "[mcp_servers.db]\ncommand = \"x\"\n[mcp_servers.web]\nurl = \"https://h\"\n[hooks.Stop]\n"
        let item = settings("config.toml", toml, harness: "codex-cli")
        let whole = try impact(item)
        XCTAssertEqual(whole.mcpServers, 2)
        let entries = HarnessActivation.entries(for: item)
        let hook = try XCTUnwrap(entries.first { $0.role == .hook })
        let web = try XCTUnwrap(entries.first { $0.label == "web" })
        let db = try XCTUnwrap(entries.first { $0.label == "db" })
        XCTAssertEqual(whole.narrowed(to: [hook]).power, [.runsCommands])
        XCTAssertEqual(whole.narrowed(to: [hook]).mcpServers, 0)
        XCTAssertEqual(whole.narrowed(to: [web]).power, [.reachesNetwork])
        XCTAssertEqual(whole.narrowed(to: [db]).chips(harnessLabel: labels)[0].text, "Starts a program")
        XCTAssertEqual(whole.narrowed(to: [web, db]).mcpServers, 2)
        XCTAssertEqual(whole.narrowed(to: entries).power, whole.power)

        let claude = settings(".claude.json", #"{"mcpServers": {"db": {"command": "x"}}, "projects": {"/p": {"mcpServers": {"web": {"url": "https://h"}}}}}"#)
        let claudeEntries = HarnessActivation.entries(for: claude)
        let claudeWhole = try impact(claude)
        for entry in claudeEntries {
            let narrowed = claudeWhole.narrowed(to: [entry])
            XCTAssertEqual(narrowed.loading, HarnessImpact.impacts(items: [claude], findings: [], entries: [claude.id: [entry]], enablement: .unread,
                                                                   updates: [], dates: [:])[claude.id]?.loading, "Reach reads the entry's own loading")
        }

        let plain = make()
        XCTAssertEqual(plain.narrowed(to: [FlowEntry(id: "e", itemID: "a", label: "a", role: .skill, activation: .youCall)]), plain,
                       "an item with one entry is its own entry")
    }

    func testMcpServersCountServersNotFiles() throws {
        let item = settings(".claude.json", #"{"mcpServers": {"a": {"command": "x"}, "b": {"url": "https://h"}, "c": {"command": "y"}, "d": {"type": "x"}}}"#)
        let result = try impact(item)
        XCTAssertEqual(result.mcpServers, 3, "a server with neither key can't be told and isn't counted")
        XCTAssertEqual(ImpactSummary.make([result]).line, "1 can run commands · 3 MCP servers")
    }

    func testOnlyNotableValuesAreMarkedNotable() {
        XCTAssertFalse(make(power: []).isNotable(.power))
        XCTAssertFalse(make(power: nil).isNotable(.power))
        XCTAssertTrue(make(power: [.runsCommands]).isNotable(.power))
        XCTAssertFalse(make().isNotable(.change))
        XCTAssertFalse(make(dates: nil).isNotable(.change))
        XCTAssertTrue(make(change: [.pluginUpdatedSinceReview]).isNotable(.change))
        XCTAssertFalse(make(every: 0, onUse: 900).isNotable(.weight), "nothing loaded every session")
        XCTAssertFalse(make().isNotable(.findings))
        XCTAssertTrue(make(findings: ["x"]).isNotable(.findings))
        XCTAssertFalse(make().isNotable(.origin))
        let chips = make(power: [.reachesNetwork], change: [.newSinceReview], findings: ["x"]).chips(harnessLabel: labels)
        XCTAssertEqual(chips.filter(\.notable).map(\.effect), [.findings, .power, .change])
        XCTAssertTrue(make().chips(harnessLabel: labels).allSatisfy { !$0.notable }, "Text only, Unchanged, Your folder are neutral")
    }
}
