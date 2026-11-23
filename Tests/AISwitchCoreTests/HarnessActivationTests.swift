import XCTest
@testable import AISwitchCore

final class HarnessActivationTests: XCTestCase {
    private let pluginOrigin = ItemOrigin(marketplace: "market", plugin: "tool", version: "1.0.0")

    private func item(_ harness: String, _ kind: ExtensionKind, _ name: String, files: [(String, String)], origin: ItemOrigin? = nil) -> BaselineItem {
        BaselineItem(harnessID: harness, kind: kind, name: name, placeLabel: "~/place/\(name)", linkTargetLabel: nil,
                     files: files.map { BaselineFile(relativePath: $0.0, sha256: BaselineItem.digest($0.1), text: $0.1) }, origin: origin)
    }

    /// A settings item as the capture stores it: the raw file passed through `SettingsExtractor` first.
    private func settings(_ harness: String, _ fileName: String, raw: String, origin: ItemOrigin? = nil) throws -> BaselineItem {
        let text = fileName.hasSuffix(".toml")
            ? SettingsExtractor.extractTOML(raw)
            : SettingsExtractor.extractJSON(Data(raw.utf8), wholeFile: fileName == "hooks.json")
        return item(harness, .settingsHooksAndMCP, fileName, files: [(fileName, try XCTUnwrap(text))], origin: origin)
    }

    private func skill(_ harness: String, _ frontmatter: String, extra: [(String, String)] = []) -> BaselineItem {
        item(harness, .skill, "deploy", files: [("README.md", "---\ndisable-model-invocation: true\n---\n"),
                                                 ("SKILL.md", "---\nname: deploy\n\(frontmatter)description: Deploys\n---\nBody\n")] + extra)
    }

    func testFrontmatterDecidesSkillActivation() {
        XCTAssertEqual(HarnessActivation.entries(for: skill("claude-code", "disable-model-invocation: true\n")).map(\.activation), [.youCall])
        XCTAssertEqual(HarnessActivation.entries(for: skill("claude-code", "user-invocable: false\n")).map(\.activation), [.modelPicks])
        XCTAssertEqual(HarnessActivation.entries(for: skill("claude-code", "")).map(\.activation), [.youOrModelCall])
        // Quoted and capitalised values read the same; a file other than SKILL.md never decides.
        XCTAssertEqual(HarnessActivation.entries(for: skill("claude-code", "disable-model-invocation: \"True\"\n")).map(\.activation), [.youCall])
        let entry = HarnessActivation.entries(for: skill("claude-code", ""))[0]
        XCTAssertEqual(entry.role, .skill)
        XCTAssertEqual(entry.id, entry.itemID)
    }

    func testSkillWithBothFlagsOrWithoutSkillFileIsUnknown() {
        XCTAssertEqual(HarnessActivation.entries(for: skill("claude-code", "disable-model-invocation: true\nuser-invocable: false\n")).map(\.activation), [.unknown])
        let noSkillFile = item("claude-code", .skill, "loose", files: [("notes.md", "text")])
        XCTAssertEqual(HarnessActivation.entries(for: noSkillFile).map(\.activation), [.unknown])
    }

    func testClaudeCommandsUseTheSameFrontmatter() {
        let command = item("claude-code", .command, "ship", files: [("ship.md", "---\ndisable-model-invocation: true\n---\nShip it\n")])
        XCTAssertEqual(HarnessActivation.entries(for: command).map(\.activation), [.youCall])
        let plain = item("claude-code", .command, "about", files: [("about.md", "Summarize the repository\n")])
        XCTAssertEqual(HarnessActivation.entries(for: plain).map(\.activation), [.youOrModelCall])
        XCTAssertEqual(HarnessActivation.entries(for: plain)[0].role, .command)
    }

    func testFrontmatterReadsOnlyTheLeadingBlock() {
        XCTAssertEqual(HarnessActivation.frontmatter("---\na: 1\nb: \"two\"\n  nested: x\nlist:\n---\nc: 3\n"), ["a": "1", "b": "two", "list": ""])
        XCTAssertEqual(HarnessActivation.frontmatter("text\n---\na: 1\n---\n"), [:])
        XCTAssertEqual(HarnessActivation.frontmatter("---\r\na: 1\r\n---\r\n"), ["a": "1"])
        XCTAssertEqual(HarnessActivation.frontmatter("---\na: 1\n"), [:], "an unterminated block is not frontmatter")
    }

    func testAgentsAndCommandsPerHarness() {
        let claudeAgent = item("claude-code", .agent, "reviewer", files: [("reviewer.md", "---\nname: reviewer\n---\n")])
        XCTAssertEqual(HarnessActivation.entries(for: claudeAgent).map(\.activation), [.modelStarts])
        XCTAssertEqual(HarnessActivation.entries(for: claudeAgent)[0].role, .agent)
        let subagent = item("opencode", .agent, "review", files: [("review.md", "---\nmode: subagent\n---\n")])
        XCTAssertEqual(HarnessActivation.entries(for: subagent).map(\.activation), [.modelStarts])
        let primary = item("opencode", .agent, "build", files: [("build.md", "---\ndescription: x\n---\n")])
        XCTAssertEqual(HarnessActivation.entries(for: primary).map(\.activation), [.unknown], "a primary agent is one the person picks")
        // Codex 0.117.0 removed custom prompts, so a leftover prompt file is listed but not claimed callable.
        XCTAssertEqual(HarnessActivation.entries(for: item("codex-cli", .command, "draftpr", files: [("draftpr.md", "x")])).map(\.activation), [.unknown])
        XCTAssertEqual(HarnessActivation.entries(for: item("opencode", .command, "review", files: [("review.md", "x")])).map(\.activation), [.youCall])
    }

    func testCodexSkillsFollowTheirPolicyFile() {
        let plain = item("codex-cli", .skill, "deploy", files: [("SKILL.md", "---\nname: deploy\ndescription: x\n---\n")])
        XCTAssertEqual(HarnessActivation.entries(for: plain).map(\.activation), [.youOrModelCall])
        let explicitOnly = item("codex-cli", .skill, "deploy", files: [("SKILL.md", "---\nname: deploy\n---\n"),
                                                                       ("agents/openai.yaml", "policy:\n  allow_implicit_invocation: false\n")])
        XCTAssertEqual(HarnessActivation.entries(for: explicitOnly).map(\.activation), [.youCall])
    }

    func testYamlCommentsAndQuotesAreNotPartOfTheValue() {
        XCTAssertEqual(HarnessActivation.entries(for: skill("claude-code", "disable-model-invocation: true # manual only\n")).map(\.activation), [.youCall])
        XCTAssertEqual(HarnessActivation.entries(for: skill("claude-code", "user-invocable: 'false' # hidden\n")).map(\.activation), [.modelPicks])
        XCTAssertEqual(HarnessActivation.scalar("\"a # b\" # c"), "a # b")
        XCTAssertEqual(HarnessActivation.scalar("value#notacomment"), "value#notacomment")
        XCTAssertEqual(HarnessActivation.scalar("# all comment"), "")
    }

    func testAnInvocationSettingThatIsNotABooleanIsUnknown() {
        XCTAssertEqual(HarnessActivation.entries(for: skill("claude-code", "disable-model-invocation: sometimes\n")).map(\.activation), [.unknown])
        let codex = item("codex-cli", .skill, "deploy", files: [("SKILL.md", "---\nname: deploy\n---\n"),
                                                                ("agents/openai.yaml", "policy:\n  allow_implicit_invocation: maybe\n")])
        XCTAssertEqual(HarnessActivation.entries(for: codex).map(\.activation), [.unknown])
    }

    func testCodexImplicitInvocationCountsOnlyUnderPolicy() {
        XCTAssertEqual(HarnessActivation.implicitInvocationOff("allow_implicit_invocation: false\n"), false, "outside policy it is not the setting")
        XCTAssertEqual(HarnessActivation.implicitInvocationOff("other:\n  allow_implicit_invocation: false\n"), false)
        XCTAssertEqual(HarnessActivation.implicitInvocationOff("policy:\n  # note\n  allow_implicit_invocation: false # explicit only\n"), true)
        XCTAssertEqual(HarnessActivation.implicitInvocationOff("policy:\n  allow_implicit_invocation: true\n"), false)
        XCTAssertEqual(HarnessActivation.implicitInvocationOff("policy:\n  allow_implicit_invocation: false\ninterface:\n  allow_implicit_invocation: true\n"), true)
    }

    func testInstructionsAreAlwaysInContext() {
        for harness in ["claude-code", "codex-cli", "opencode"] {
            let file = item(harness, .instructions, "AGENTS.md", files: [("AGENTS.md", "Be brief.")])
            XCTAssertEqual(HarnessActivation.entries(for: file).map(\.activation), [.alwaysInContext])
            XCTAssertEqual(HarnessActivation.entries(for: file).map(\.role), [.instructions])
        }
    }

    func testHookEventsBecomeOneEntryPerEvent() throws {
        let raw = #"{"hooks":{"SessionStart":[{"hooks":[{"type":"command","command":"echo hi"}]}],"PreToolUse":[{"matcher":"Bash","hooks":[]}]},"env":{"API_KEY":"sk-x"}}"#
        let settingsItem = try settings("claude-code", "settings.json", raw: raw)
        let entries = HarnessActivation.entries(for: settingsItem)
        XCTAssertEqual(entries.map(\.role), [.hook, .hook])
        XCTAssertEqual(entries.map(\.activation), [.onEvents(["PreToolUse"]), .onEvents(["SessionStart"])])
        XCTAssertEqual(entries.map(\.label), ["PreToolUse", "SessionStart"])
        XCTAssertEqual(entries.map(\.id), ["\(settingsItem.id)#hook:PreToolUse", "\(settingsItem.id)#hook:SessionStart"])
        XCTAssertEqual(Set(entries.map(\.itemID)), [settingsItem.id])
    }

    func testPluginHooksAndMcpFiles() throws {
        let hooks = try settings("claude-code", "hooks.json", raw: #"{"hooks":{"PostToolUse":[{"matcher":"Write","hooks":[]}]}}"#, origin: pluginOrigin)
        XCTAssertEqual(HarnessActivation.entries(for: hooks).map(\.activation), [.onEvents(["PostToolUse"])])
        let mcp = try settings("claude-code", ".mcp.json", raw: #"{"mcpServers":{"db":{"command":"node"}}}"#, origin: pluginOrigin)
        XCTAssertEqual(HarnessActivation.entries(for: mcp).map(\.activation), [.atAgentStart])
        XCTAssertEqual(HarnessActivation.entries(for: mcp).map(\.role), [.mcpServer])
        // A hooks file without the "hooks" wrapper does not load, so it gives no entries.
        let unwrapped = try settings("claude-code", "hooks.json", raw: #"{"PostToolUse":[]}"#, origin: pluginOrigin)
        XCTAssertEqual(HarnessActivation.entries(for: unwrapped).map(\.activation), [.unknown])
    }

    func testMcpServersBecomeEntries() throws {
        let raw = #"{"mcpServers":{"ctx":{"command":"npx"}},"projects":{"/p":{"mcpServers":{"db":{"command":"x"}},"allowedTools":[]}},"oauthAccount":{"x":1}}"#
        let claudeJSON = try settings("claude-code", ".claude.json", raw: raw)
        let entries = HarnessActivation.entries(for: claudeJSON)
        XCTAssertEqual(entries.map(\.label), ["ctx", "db"])
        XCTAssertEqual(entries.map(\.activation), [.atAgentStart, .atAgentStartInProject])
        XCTAssertEqual(entries.map(\.role), [.mcpServer, .mcpServer])
        XCTAssertEqual(entries.map(\.id), ["\(claudeJSON.id)#mcp:ctx", "\(claudeJSON.id)#mcp:/p:db"])
    }

    func testUndocumentedClaudePlacesAreUnknown() throws {
        // Claude Code reads MCP servers from ~/.claude.json, not settings.json; hooks from settings files, not ~/.claude.json.
        let settingsMcp = try settings("claude-code", "settings.json", raw: #"{"mcpServers":{"ctx":{}}}"#)
        XCTAssertEqual(HarnessActivation.entries(for: settingsMcp).map(\.activation), [.unknown])
        XCTAssertEqual(HarnessActivation.entries(for: settingsMcp).map(\.role), [.mcpServer])
        let claudeHooks = try settings("claude-code", ".claude.json", raw: #"{"hooks":{"Stop":[]}}"#)
        XCTAssertEqual(HarnessActivation.entries(for: claudeHooks).map(\.activation), [.unknown])
    }

    func testCodexTomlEntries() throws {
        let raw = """
        model = "gpt"
        [mcp_servers.ctx]
        command = "x"
        [mcp_servers.ctx.env]
        API_KEY = "sk-abcdefghijklmnop"
        [mcp_servers.off]
        command = "y"
        enabled = false
        [hooks.SessionStart]
        command = "echo"
        [[hooks.PreToolUse]]
        matcher = "Bash"
        [[hooks.PreToolUse.hooks]]
        type = "command"
        """
        let config = try settings("codex-cli", "config.toml", raw: raw)
        let entries = HarnessActivation.entries(for: config)
        XCTAssertEqual(entries.map(\.label), ["PreToolUse", "SessionStart", "ctx", "off"])
        XCTAssertEqual(entries.map(\.role), [.hook, .hook, .mcpServer, .mcpServer])
        // Codex runs a non-managed hook only once the person trusts it, which the captured text can't show.
        XCTAssertEqual(entries.map(\.activation), [.onEventsOnceTrusted(["PreToolUse"]), .onEventsOnceTrusted(["SessionStart"]), .atAgentStart, .unknown])
        let hooks = try settings("codex-cli", "hooks.json", raw: #"{"description":"d","hooks":{"Stop":[]}}"#)
        XCTAssertEqual(HarnessActivation.entries(for: hooks).map(\.activation), [.onEventsOnceTrusted(["Stop"])])
        XCTAssertEqual(Activation.onEventsOnceTrusted(["Stop"]).title, "On events, once you trust it")
        XCTAssertEqual(Activation.onEventsOnceTrusted(["Stop"]).events, ["Stop"])
    }

    func testOpencodeMcpServers() throws {
        let raw = #"{"mcp":{"servers":{"a":{"type":"local"},"b":{"disabled":true}}}}"#
        let entries = HarnessActivation.entries(for: try settings("opencode", "opencode.json", raw: raw))
        XCTAssertEqual(entries.map(\.label), ["a", "b"])
        XCTAssertEqual(entries.map(\.activation), [.atAgentStart, .unknown])
        // Server names directly under "mcp" are an older shape the current documentation doesn't describe.
        let older = HarnessActivation.entries(for: try settings("opencode", "opencode.json", raw: #"{"mcp":{"c":{"type":"local"}}}"#))
        XCTAssertEqual(older.map(\.label), ["c"])
        XCTAssertEqual(older.map(\.activation), [.unknown])
    }

    func testEntryIdsAreUniqueWithinAFile() throws {
        // The same name under two keys is one entry; the documented listing wins.
        let both = try settings("opencode", "opencode.json", raw: #"{"mcpServers":{"a":{}},"mcp":{"servers":{"a":{}}}}"#)
        let entries = HarnessActivation.entries(for: both)
        XCTAssertEqual(entries.map(\.id), ["\(both.id)#mcp:a"])
        XCTAssertEqual(entries.map(\.activation), [.atAgentStart])
        // A ":" in a project path or a server name can't make two ids meet.
        let raw = #"{"mcpServers":{"/a:b":{}},"projects":{"/a:b":{"mcpServers":{"c":{}}},"/a":{"mcpServers":{"b:c":{}}}}}"#
        let claudeJSON = try settings("claude-code", ".claude.json", raw: raw)
        let ids = HarnessActivation.entries(for: claudeJSON).map(\.id)
        XCTAssertEqual(ids.count, 3)
        XCTAssertEqual(Set(ids).count, 3)
        XCTAssertEqual(ids, ["\(claudeJSON.id)#mcp:/a%3Ab", "\(claudeJSON.id)#mcp:/a:b%3Ac", "\(claudeJSON.id)#mcp:/a%3Ab:c"])
    }

    func testServerKeysCountOnlyForTheHarnessThatDocumentsThem() throws {
        let opencodeClaudeKey = try settings("opencode", "opencode.json", raw: #"{"mcpServers":{"x":{}}}"#)
        XCTAssertEqual(HarnessActivation.entries(for: opencodeClaudeKey).map(\.activation), [.unknown])
        let claudeOpencodeKey = try settings("claude-code", ".claude.json", raw: #"{"mcp":{"servers":{"y":{}}}}"#)
        XCTAssertEqual(HarnessActivation.entries(for: claudeOpencodeKey).map(\.activation), [.unknown])
        let pluginOpencodeKey = try settings("claude-code", ".mcp.json", raw: #"{"mcp":{"servers":{"z":{}}}}"#, origin: pluginOrigin)
        XCTAssertEqual(HarnessActivation.entries(for: pluginOpencodeKey).map(\.activation), [.unknown])
        let codexJSON = try settings("codex-cli", "hooks.json", raw: #"{"hooks":{},"mcpServers":{"w":{}}}"#)
        XCTAssertEqual(HarnessActivation.entries(for: codexJSON).map(\.activation), [.unknown])
    }

    func testUnparsableSettingsIsOneUnknownEntry() {
        let broken = item("claude-code", .settingsHooksAndMCP, "settings.json", files: [("settings.json", "not json")])
        XCTAssertEqual(HarnessActivation.entries(for: broken),
                       [FlowEntry(id: broken.id, itemID: broken.id, label: "settings.json", role: .settings, activation: .unknown)])
        let empty = item("claude-code", .settingsHooksAndMCP, "settings.json", files: [("settings.json", #"{"hooks":{}}"#)])
        XCTAssertEqual(HarnessActivation.entries(for: empty).map(\.role), [.settings])
        let noFiles = item("claude-code", .settingsHooksAndMCP, "settings.json", files: [])
        XCTAssertEqual(HarnessActivation.entries(for: noFiles).map(\.activation), [.unknown])
    }

    func testUnknownHarnessKindIsUnknown() {
        XCTAssertEqual(HarnessActivation.entries(for: item("opencode", .skill, "x", files: [("SKILL.md", "---\nname: x\n---\n")])).map(\.activation), [.unknown])
        XCTAssertEqual(HarnessActivation.entries(for: item("gemini-cli", .instructions, "GEMINI.md", files: [("GEMINI.md", "x")])).map(\.activation), [.unknown])
        XCTAssertEqual(HarnessActivation.entries(for: item("codex-cli", .agent, "a", files: [("a.md", "x")])).map(\.activation), [.unknown])
    }

    func testTitles() {
        XCTAssertEqual(Activation.alwaysInContext.title, "Always in context")
        XCTAssertEqual(Activation.onEvents(["Stop"]).title, "On events, without asking")
        XCTAssertEqual(Activation.atAgentStart.title, "When the agent starts")
        XCTAssertEqual(Activation.atAgentStartInProject.title, "When the agent starts in that project")
        XCTAssertEqual(Activation.modelPicks.title, "When the model picks it")
        XCTAssertEqual(Activation.youCall.title, "When you call it")
        XCTAssertEqual(Activation.youOrModelCall.title, "When you or the model call it")
        XCTAssertEqual(Activation.modelStarts.title, "When the model starts it")
        XCTAssertEqual(Activation.unknown.title, "Unknown")
    }
}
