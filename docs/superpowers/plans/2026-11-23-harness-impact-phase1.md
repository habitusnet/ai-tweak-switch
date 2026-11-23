# Harness Impact, Phase 1 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Show what each captured harness item does to its coding agent (Reach, Power, Weight, Origin, Change, Findings) as a headline on rows, chips in the detail panel, sortable columns in the List, and a one-line summary per agent in Harnesses and on Advanced Overview.

**Architecture:** A pure Core value `ItemImpact` is computed once per check for every baseline item, inside `HarnessCheckResult.init` next to `flowEntries`, from data the check already holds plus a new `itemDates` map. A pure presenter (`HarnessImpact`) turns impacts into chips, a headline, sort keys and an agent summary; the SwiftUI views only display them.

**Tech Stack:** Swift 6.3+ (Swift 5 language mode), SwiftUI macOS, XCTest. Build and test with `swift test --build-system swiftbuild`.

**Spec:** `docs/superpowers/specs/2026-11-23-harness-impact-design.md` (approved 23 Nov 2026). Phase 1 only; phases 2 and 3 are not in this plan.

## Global Constraints

- Every effect shows a symbol plus a word; colour is never the only signal. Light and dark.
- Nothing is run, nothing is sent, no request is made to an MCP server. Captured text never leaves the app's memory and `harness-baseline/`.
- `ItemImpact` never enters `harness-report.json`; `docs/contracts/` and `HarnessReport.schemaHashes` are unchanged.
- No persisted file changes format in phase 1 (`StoredBaseline`, `ReviewedBaseline` untouched).
- Unknown is shown as Unknown, never as 0. Token figures are estimates: characters ÷ 4, rounded, always shown with "≈".
- "Worth reading" stays a pattern match; no copy says safe, harmful, malicious or "looks fine".
- Headline order: Findings, Power, Change, Weight, Reach, Origin.
- Overview's summary lines show in Advanced only; Standard is unchanged.
- Each new claim about when a harness loads text goes into `docs/THIRD_PARTY_FACTS.md` with its source and date before it is used; without a source it reads Unknown.
- Verified-publisher signatures are out of phase 1: the capture reads text files only, so a `skill.oms.sig` file is never seen. Do not show a signature chip.

## Review Focus

1. An item kept from an unreadable folder, or with no files → Weight Unknown, not "≈ 0 tok"; it still gets every other effect. (Task 2 test `testItemWithoutFilesHasUnknownWeight`.)
2. A turned-off plugin's items keep their own Weight but are left out of the agent's every-session total, and the total says "at least" when any counted item is Unknown. (Task 3 test `testSummaryTotalsSkipTurnedOffAndSayAtLeast`.)
3. A Claude Code skill with no `description` in its frontmatter → every-session weight 0, on-use weight the whole text. (Task 2 test `testSkillWithoutDescriptionLoadsNothingAtStart`.)
4. Sorting by an effect puts Unknown values last in either direction, and ties keep name order. (Task 3 test `testSortKeysPutUnknownLast`.)
5. 500 items: impacts are built once per check, never per redraw. (Task 2 test `testImpactsBuiltOnceForFiveHundredItems`, same budget as `HarnessFlowTests.testBuildsFiveHundredItemsQuickly`.)

---

### Task 1: Item dates in the check result

**Files:**
- Modify: `Sources/AISwitchCore/Harness/HarnessService.swift` (`HarnessCheckResult`, `HarnessService.check`)
- Test: `Tests/AISwitchCoreTests/HarnessServiceTests.swift`

**Interfaces:**
- Produces: `public struct ItemDates: Sendable, Hashable { public let firstSeen: Date; public let lastChanged: Date }` and `HarnessCheckResult.itemDates: [String: ItemDates]` (init parameter `itemDates: [String: ItemDates] = [:]`, placed after `enablement`).

- [ ] **Step 1: Write the failing test**

```swift
func testCheckReportsFirstSeenAndLastChanged() async throws {
    try installPlugin(version: "1.0", skill: "one\n")
    let first = await try service().check(online: nil, persist: true, now: Date(timeIntervalSince1970: 1_000))
    let id = pluginSkillID("1.0")
    XCTAssertEqual(first.itemDates[id], ItemDates(firstSeen: Date(timeIntervalSince1970: 1_000), lastChanged: Date(timeIntervalSince1970: 1_000)))
    try installPlugin(version: "1.0", skill: "two\n")
    let second = await try service().check(online: nil, persist: true, now: Date(timeIntervalSince1970: 2_000))
    XCTAssertEqual(second.itemDates[id]?.firstSeen, Date(timeIntervalSince1970: 1_000))
    XCTAssertEqual(second.itemDates[id]?.lastChanged, Date(timeIntervalSince1970: 2_000))
    // A check that doesn't persist still reports dates, from the stored baseline plus this check.
    let dry = await try service().check(online: nil, persist: false, now: Date(timeIntervalSince1970: 3_000))
    XCTAssertEqual(dry.itemDates[id]?.firstSeen, Date(timeIntervalSince1970: 1_000))
}
```

- [ ] **Step 2: Run it and see it fail**

Run: `swift test --build-system swiftbuild --filter HarnessServiceTests.testCheckReportsFirstSeenAndLastChanged`
Expected: compile error, `itemDates` / `ItemDates` not found.

- [ ] **Step 3: Implement**

In `check`, when the save succeeds, take dates from the saved store (`store.load()`); otherwise derive them: an item whose id or move key matches a stored item keeps its `firstSeen`, and its `lastChanged` is `now` when its sha256 differs from the stored one, else the stored value; anything else is `now` for both. Moves follow the same one-to-one, sorted-id pairing as `BaselineStore.save`.

- [ ] **Step 4: Run it and see it pass**, then the whole `HarnessServiceTests` suite.

- [ ] **Step 5: Commit** — `git commit -m "Report each baseline item's first-seen and last-changed dates"`

---

### Task 2: `ItemImpact`, computed once per check

**Files:**
- Create: `Sources/AISwitchCore/Harness/HarnessImpact.swift`
- Modify: `Sources/AISwitchCore/Harness/HarnessService.swift` (`HarnessCheckResult.impacts`, built in `init`)
- Modify: `docs/THIRD_PARTY_FACTS.md` ("When harness items act": a "Loaded into context" note per row this task relies on)
- Test: `Tests/AISwitchCoreTests/HarnessImpactTests.swift` (new suite; add `HarnessImpactTests` to the suite list in `CLAUDE.md` and `AGENTS.md`)

**Interfaces:**
- Consumes: `HarnessActivation.entries(for:)` / `HarnessCheckResult.flowEntries`, `Activation`, `PluginEnablement.state(_:)`, `PluginUpdate`, `BaselineFindings`, `ItemDates` (Task 1).
- Produces:

```swift
public enum PowerSignal: Int, Comparable, Sendable { case runsCommands, startsProgram, reachesNetwork }   // ascending strength
public enum ChangeSignal: Int, Comparable, Sendable { case newSinceReview, changedSinceReview, changedWithoutPluginUpdate, pluginUpdatedSinceReview }
public enum Loading: Sendable, Hashable { case everySession, atAgentStart, onUse, unknown }

public struct ItemImpact: Sendable, Hashable {
    public let itemID: String
    public let harnessID: String
    /// This harness first, then other harnesses holding identical content (duplicate findings), catalogue order.
    public let reach: [String]
    public let loading: Loading
    /// Empty means text only; nil means it couldn't be told.
    public let power: Set<PowerSignal>?
    /// Estimated tokens; nil = Unknown.
    public let everySessionTokens: Int?
    public let onUseTokens: Int?
    public let origin: ItemOrigin?
    public let pluginState: PluginState?   // nil when the item has no plugin
    public let change: [ChangeSignal]                  // sorted
    public let dates: ItemDates?
    /// The `detail` of each looksRisky finding on the item, in finding order.
    public let findings: [String]
}

public enum HarnessImpact {
    public static func impacts(items: [BaselineItem], findings: [BaselineFinding], entries: [String: [FlowEntry]],
                               enablement: PluginEnablement, updates: [PluginUpdate], dates: [String: ItemDates]) -> [String: ItemImpact]
    static func tokens(_ text: String) -> Int   // (text.count + 3) / 4
}
```

  `HarnessCheckResult.impacts: [String: ItemImpact]`, computed in `init` from its own fields (no new init parameter).

Rules (from the spec's "Phase 1 rules"):
- **loading:** `.instructions` → `.everySession`; Claude Code skill/command → `.onUse` (the description part is counted every session, below); MCP server entries `atAgentStart`/`atAgentStartInProject` → `.atAgentStart`; hooks → `.onUse`; anything else → `.unknown`.
- **weight:** instructions: every session = whole text, on use = nil. Claude Code skill/command: every session = tokens of the frontmatter `description` value (0 when absent), on use = whole text — **only after** Step 0 confirms the source; otherwise both nil. Every other kind: both nil. An item with no files: both nil.
- **power:** a hook entry → `.runsCommands`; an MCP server whose captured block has a `command` key → `.startsProgram`, a `url` key → `.reachesNetwork` (read from the captured, redacted text; a server with neither key adds no signal, and an item whose only entries are such servers has power nil); a file in the item with extension `sh`, `bash`, `zsh`, `py`, `js`, `mjs`, `cjs`, `ts` → `.runsCommands`. Otherwise an empty set (text only).
- **change:** `.newSinceReview` / `.changedSinceReview` from new/changed findings naming the item; `.changedWithoutPluginUpdate` for a changed finding with a single id on an item with an origin; `.pluginUpdatedSinceReview` when the item's `origin.key` is in `updates`.
- **reach:** other harness ids that appear in a `.duplicate` finding together with the item.

- [ ] **Step 0: Source the load rule.** Read code.claude.com/docs/en/skills (and the commands section). If it says a skill's description is loaded at session start and the body when used, add that quote, URL and date to `THIRD_PARTY_FACTS.md`. If it does not, record "Not established" there and make Claude Code skill/command weight nil (Unknown). Note which in the commit message.

- [ ] **Step 1: Write the failing tests**

```swift
func testInstructionFileWeighsEverySession()        // 400 chars → everySessionTokens == 100, onUseTokens == nil, loading == .everySession
func testClaudeSkillSplitsDescriptionAndBody()      // description "Deploys the app" (15 chars) → every session 4; whole SKILL.md text → onUse (Step 0 confirmed); else both nil
func testSkillWithoutDescriptionLoadsNothingAtStart() // every session 0, onUse = whole text
func testItemWithoutFilesHasUnknownWeight()         // files: [] → both nil, power == [] still computed
func testPowerFromHooksMcpAndScripts()              // settings.json hooks → [.runsCommands]; .claude.json mcpServers {db:{command:"x"}} → [.startsProgram]; {web:{url:"https://h"}} → [.reachesNetwork]; skill with run.sh → [.runsCommands]; plain skill → []
func testChangeSignals()                            // new → [.newSinceReview]; changed single id + origin → [.changedSinceReview, .changedWithoutPluginUpdate]; moved pair → [.changedSinceReview]; plugin in updates → contains .pluginUpdatedSinceReview
func testReachIncludesHarnessesWithIdenticalContent() // claude + codex items in one duplicate finding → reach == ["claude-code", "codex-cli"] for the claude item
func testFindingsCarryRuleDetails()                 // looksRisky detail strings appear in order
func testImpactsBuiltOnceForFiveHundredItems()      // HarnessCheckResult with 500 items: impacts.count == 500, under the same time budget as HarnessFlowTests.testBuildsFiveHundredItemsQuickly
```

- [ ] **Step 2: Run them and see them fail** (`--filter HarnessImpactTests`).
- [ ] **Step 3: Implement** `HarnessImpact.impacts` and `HarnessCheckResult.impacts`.
- [ ] **Step 4: Run them and see them pass**, then the full Core suite.
- [ ] **Step 5: Commit** — `git commit -m "Compute each harness item's impact once per check"`

---

### Task 3: Chips, headline, sort keys and agent summary

**Files:**
- Modify: `Sources/AISwitchCore/Harness/HarnessImpact.swift`
- Test: `Tests/AISwitchCoreTests/HarnessImpactTests.swift`

**Interfaces:**
- Consumes: `ItemImpact` (Task 2).
- Produces:

```swift
public enum ImpactEffect: Int, CaseIterable, Sendable { case findings, power, change, weight, reach, origin }  // headline order
public struct ImpactChip: Hashable, Sendable { public let effect: ImpactEffect; public let symbol: String; public let text: String }
extension ItemImpact {
    public func chips(harnessLabel: (String) -> String) -> [ImpactChip]      // every applicable effect, headline order
    public func headline(harnessLabel: (String) -> String) -> ImpactChip     // the first notable chip; Origin when nothing else is notable
    public func sortKey(_ effect: ImpactEffect) -> Int?                      // nil = Unknown
}
public struct ImpactSummary: Hashable, Sendable {
    public static func make(_ impacts: [ItemImpact]) -> ImpactSummary
    public var line: String
    public var headline: ImpactChip?   // for a group of items on the map; nil when nothing is notable
}
```

Exact copy and symbols (SF Symbols):

| Effect | Symbol | Text |
| --- | --- | --- |
| findings | `exclamationmark.triangle` | `"1 rule: <first finding detail>"`, `"N rules: <first finding detail>"` |
| power | `bolt` | `"Reaches the network"` / `"Starts a program"` / `"Runs commands"` (strongest signal); `"Text only"`; `"Power unknown"` |
| change | `arrow.triangle.2.circlepath` | `"New since review"`, `"Changed without a plugin update"`, `"Changed since review"`, `"Plugin updated since review"` (first of the item's signals in that order); otherwise `"Unchanged since <first seen, abbreviated date>"` |
| weight | `gauge.with.dots.needle.33percent` | `"≈ 3.1k tok every session"`, `"≈ 850 tok on use"`, both joined with `" · "`; `"Weight unknown"` |
| reach | `scope` | `"<harness label>"` + `" · always loaded"` / `" · at start"` / `" · on use"`; other harnesses as `" + Codex"`; unknown loading adds nothing |
| origin | `shippingbox` (plugin) / `folder` (other) | `"<plugin> (<marketplace>)"` + `", turned off"` / `", on or off unknown"`; `"Your folder"`; `"Settings file"`; `"Instruction file"` |

Tokens: under 1,000 → `"≈ 850 tok"`; otherwise one decimal in thousands → `"≈ 3.1k tok"`.

Notable (for the headline): findings non-empty; power non-empty; change non-empty; every-session tokens > 0; reach count > 1. Origin is the fallback.

Sort keys: findings → count; power → strongest raw value + 1 (0 for text only, nil unknown); change → number of signals; weight → every session + on use (nil when both nil); reach → count; origin → nil (origin sorts by label in the view).

`ImpactSummary.line` parts, zero parts omitted, joined with `" · "`: `"N worth reading"`, `"N can run commands"` (items with any power signal), `"N MCP servers"` (items with `.startsProgram` or `.reachesNetwork`), `"≈ 9.8k tok every session"` (`"at least ≈ …"` when any counted item's every-session weight is Unknown; items whose plugin is turned off are not counted), `"N shared with other agents"`, `"N changed without a plugin update"`, `"N plugins"`. With no parts: `"No pattern matched, nothing changed."`. `headline` = the summary's first notable effect as a chip, e.g. `"2 can run commands"`.

- [ ] **Step 1: Write the failing tests**

```swift
func testChipsFollowHeadlineOrderWithExactCopy()
func testHeadlineFallsBackToOrigin()
func testTokenFormatting()                          // 850 → "≈ 850 tok", 3_140 → "≈ 3.1k tok"
func testSortKeysPutUnknownLast()                   // nil keys exist for unknown weight/power; helper `ImpactSort.order(_:by:ascending:)` puts nil last both ways, ties by name
func testSummaryTotalsSkipTurnedOffAndSayAtLeast()  // off plugin item excluded from the total; one Unknown item → "at least ≈ …"
func testSummaryLineExactCopy()                     // a fixture with every part → "2 worth reading · 7 can run commands · 3 MCP servers · ≈ 9.8k tok every session · 12 shared with other agents · 4 changed without a plugin update · 3 plugins"
func testNoCopySaysSafeOrHarmful()                  // no chip or line contains "safe", "harmful", "malicious", "looks fine" (case-insensitive)
```

  `ImpactSort.order(_ impacts: [ItemImpact], by effect: ImpactEffect, ascending: Bool, name: (String) -> String) -> [ItemImpact]` lives in this file too.

- [ ] **Step 2: Run them and see them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run them and see them pass**, then the full Core suite.
- [ ] **Step 5: Commit** — `git commit -m "Word each item's impact as chips, a headline, sort keys and an agent summary"`

---

### Task 4: Headline on map nodes, chips in the detail panel

**Files:**
- Modify: `Sources/AISwitch/HarnessFlowView.swift` (`nodeButton`), `Sources/AISwitch/HarnessFlowDetail.swift` (`FlowContext`, `HarnessFlowDetail`)
- Test: `Tests/AISwitchTests/HarnessViewTests.swift`

**Interfaces:**
- Consumes: `HarnessCheckResult.impacts`, `ItemImpact.chips/headline`, `ImpactSummary` (Tasks 2–3).
- Produces: `HarnessPresentation.FlowContext.headline(forNode: FlowNode) -> ImpactChip?` (an item node uses its item's headline; a group node uses `ImpactSummary.make` over the node's items' `headline`; a fold node returns nil) and `HarnessPresentation.harnessLabel(_ id: String) -> String` (the catalogue label lookup now private in `HarnessFlowView.label(of:)`, moved here and reused).

- [ ] **Step 1: Write the failing tests** — `testNodeHeadlineForItemAndGroupNodes` (an item node with a finding → findings chip; a group of three plain skills where one has a script → `"1 can run commands"`; a fold → nil) and `testDetailChipsPerItem` (the context returns the item's chips in headline order).
- [ ] **Step 2: Run them and see them fail.**
- [ ] **Step 3: Implement.** Node label gains one line under the status line: the headline as `Label(text, systemImage: symbol)`, caption font, secondary style, included in `accessibilityLabel`. In `HarnessFlowDetail`, each item's block starts with its chips in a wrapping layout (each chip a `Label` with a rounded background); the existing sentence and findings stay. Colours per effect come from one table in `HarnessPresentation` and are paired with the symbol and word; verify contrast in light and dark.
- [ ] **Step 4: Run them and see them pass**, then the full app suite.
- [ ] **Step 5: Commit** — `git commit -m "Show each node's headline effect and each item's impact chips"`

---

### Task 5: List columns and a sort that flattens the outline

**Files:**
- Modify: `Sources/AISwitch/HarnessFlowDetail.swift` (`OutlineRow`, `outline`, `HarnessFlowList`), `Sources/AISwitch/HarnessFlowView.swift` (sort control, cache key)
- Test: `Tests/AISwitchTests/HarnessViewTests.swift`

**Interfaces:**
- Consumes: `ImpactSort.order`, `ItemImpact.chips` (Task 3).
- Produces: `enum ListSort: Hashable { case grouped; case by(ImpactEffect, ascending: Bool) }`; `HarnessPresentation.outline(..., sort: ListSort = .grouped, ...)`; `OutlineRow.impact: [ImpactEffect: String]` (cell text per effect).

- [ ] **Step 1: Write the failing tests** — `testGroupedListIsUnchangedByDefault` (same rows as before for `.grouped`); `testSortingFlattensAndRanks` (`.by(.weight, ascending: false)` → one level of entry rows, heaviest first, Unknown last, each row's caption includes its plugin or source); `testRowsCarryImpactCells` (every entry row has six cells).
- [ ] **Step 2: Run them and see them fail.**
- [ ] **Step 3: Implement.** A "Sort" menu next to the Map/List picker, shown only in List: "Grouped" (default), then each effect, choosing it again flips the direction; the menu label names the current sort and direction (e.g. "Sort: Weight, highest first"). Each row shows the six cells as a trailing compact row (symbol + short text); in grouped mode they sit under the caption. The cache key in `HarnessFlowView` includes the sort. Selection and expansion reset when the sort changes, like filter and search.
- [ ] **Step 4: Run them and see them pass**, then the full app suite.
- [ ] **Step 5: Commit** — `git commit -m "Add impact columns and a flattening sort to the Skills & agents List"`

---

### Task 6: Agent summary in Harnesses, the copies inventory and Advanced Overview

**Files:**
- Modify: `Sources/AISwitch/HarnessFlowView.swift` (agent header under `controls`), `Sources/AISwitch/HarnessViews.swift` (`copies`: each group under its label), `Sources/AISwitch/WorkloadViews.swift` and/or `Sources/AISwitch/WorkspaceView.swift` (Overview), `Sources/AISwitch/AppModel.swift` (cached summaries)
- Test: `Tests/AISwitchTests/HarnessModelTests.swift`, `Tests/AISwitchTests/WorkspaceLayoutTests.swift`

**Interfaces:**
- Consumes: `ImpactSummary` (Task 3).
- Produces: `AppModel.harnessImpactSummaries: [String: ImpactSummary]` (harness id → summary over that harness's impacts), recomputed in the same `didSet` as `harnessSkillsAttention`; `AppModel.overviewHarnessSummaryLines: [(label: String, line: String)]` (empty unless `perspective == .advanced` and a check exists; catalogue order).

- [ ] **Step 1: Write the failing tests** — `testSummariesComputedOncePerResult` (setting `harness` fills `harnessImpactSummaries` for each harness with items); `testOverviewLinesAdvancedOnly` (Standard → empty; Advanced → one entry per agent with items, catalogue order); `testCopiesGroupShowsSummaryOnlyWithItems` (a group whose harness has no captured items shows no summary).
- [ ] **Step 2: Run them and see them fail.**
- [ ] **Step 3: Implement.** Harnesses › Skills & agents: the chosen agent's `line` under the controls, callout, secondary. Copies: under each group label when that harness has items, caption, with a "Skills & agents" link button that calls `model.showHarnesses(for:)` for that agent's skills pane. Overview (Advanced only): a "Coding agents" block after the next-step card, one `"<label>: <line>"` row per agent, plus one "Open Harnesses" button; it sits under the existing Harnesses line when that line shows.
- [ ] **Step 4: Run them and see them pass**, then the full app suite.
- [ ] **Step 5: Commit** — `git commit -m "Show each coding agent's impact summary in Harnesses and on Advanced Overview"`

---

### Task 7: Docs and verification

**Files:**
- Modify: `docs/DESIGN.md` (the six effects, their symbols, headline order, chips, List sort), `CHANGELOG.md` (Unreleased › Coding-agent harnesses), `CLAUDE.md` and `AGENTS.md` (`HarnessImpact` in the Harness/ list; suites), `docs/IMPLEMENTATION_PLAN.md` (phase 1 done; phases 2–3 open; signatures not seen by the text-only capture), `docs/VALIDATION.md` (dated entry: test totals; packaged-app checks "Not yet done" for the owner: light/dark, 840 and 1060 widths, keyboard and VoiceOver on the List sort and chips)
- Modify: `docs/superpowers/specs/2026-11-23-harness-impact-design.md` status line → "Phase 1 built <date>; packaged-app checks pending."

- [ ] **Step 1: Write the docs** — facts only from the code and the test run; label anything inferred.
- [ ] **Step 2: Run** `swift test --build-system swiftbuild` and `./build.sh --no-install`. Expected: 0 failures; the build packages `build/AI Switch.app`. Do not launch the app.
- [ ] **Step 3: Commit** — `git commit -m "Document the harness impact view"`
