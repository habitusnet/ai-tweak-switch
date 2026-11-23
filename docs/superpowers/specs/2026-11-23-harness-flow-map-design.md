# Harness flow map, File menu and About (design, 23 Nov 2026)

Status: **built on 2026-11-23; packaged-app checks pending.** The owner picked the left-to-right map, asked for the full version, and handed the remaining decisions to the author ("make all the recommended decisions"). Each such decision is marked **(author's call)**. Departures from this text are listed in `docs/IMPLEMENTATION_PLAN.md` and `CHANGELOG.md`.

## Why

Harnesses › Skills & agents is a flat list of findings. On the owner's Mac it covers 52 plugins, about 290 plugin skills, 84 of the owner's own skills and 40 MCP configuration files. The list says *what* changed or matched a pattern but not *how that item reaches a coding agent*: which marketplace it came from, which plugin carried it, what it gives the agent, and when it can act. The owner asked for "a focus on visual understanding on the dependencies of skills", clarified as "the flow", with results shown "through the way the harness works".

The same request adds a File menu, a better About window, and visual polish.

## Goals

1. **A flow map** in Skills & agents: Source → Plugin → Gives the agent → When it acts, per coding agent, with each check result shown on the node where the agent would use the item.
2. **True at real size**: usable with hundreds of items, at the default window (1060 wide) and the minimum (840 wide).
3. **A File menu** that gathers the app's file actions.
4. **An About window** that states version, build and licences.
5. **Consistent status symbols** in Harnesses, readable without colour.

## Non-goals

- Running, loading or calling any scanner, skill, hook, MCP server or plugin. Ingesting third-party scanner output (SkillSpector, Cisco, Snyk) is a separate later design.
- Blocking or gating what a coding agent loads. AI Switch observes; it does not sit in the load path.
- Editing, disabling or removing any item.
- Project-scope items (a repository's `.claude/`, `.codex/`), managed policy files, and per-plugin "Mark as Reviewed". Review stays global.
- Drawn connector lines between nodes.
- App-wide visual redesign or a new app icon.

## Anti-goals

- A green "safe" or "looks fine" state. The app only knows that no pattern rule matched.
- Showing a disabled plugin as if it were active.
- Stating when an item acts without having read it from the item's own files.
- Any new secret reaching the baseline, journal, export or report.

## Constraints

- CLAUDE.md rules stand: harness checks never run a program they find, never read a credential, never store a secret value; baseline text never leaves `harness-baseline/`.
- `docs/DESIGN.md`: native controls, semantic fonts, no fixed palette, no ornamental cards, state readable beyond colour, disabled controls explain why.
- `HarnessIntegrity/v1` and `ExtensionBaseline/v1` are schema-hash locked (`HarnessReport.schemaHashes`). **Neither contract changes.**
- Stored baseline files (`StoredBaseline` version 1) written by build 16 must still load.
- The periodic refresh must not get slower in any way a person notices; the map is built from the check result already in memory.
- Three new reads need a `docs/DECISIONS.md` amendment before building: the `enabledPlugins` key, the installed-plugin list, and instruction files.
- Any code change makes the candidate build 17 and re-opens the interface checks in the preview-qualification plan.

## Approaches

**A. View-only map from today's data.** Parse plugin and marketplace out of `placeLabel` in the view layer. Cheapest, no stored-data change. Rejected: hook and MCP items carry no plugin name, version moves still read as new-plus-gone pairs, disabled plugins show as active, and the "when it acts" column would be guessed. It fails three anti-goals.

**B. Record provenance at capture, derive the graph in Core (chosen).** `BaselineCapture.plugins(in:)` already knows marketplace, plugin and version; record them on the item. A pure `HarnessFlow` type in `AISwitchCore/Harness` turns items, findings, enablement and activation into nodes. The view only draws. Costs a compatible stored-data addition and two new reads. Chosen because every column is backed by a fact the capture actually read, and the graph is unit-testable without UI.

**C. A separate graph store.** Persist the graph as its own file beside the baseline. Rejected: a second source of truth that can disagree with the baseline, for no gain; the graph is cheap to derive.

## Design

### 1. Data (AISwitchCore)

**Origin.** `BaselineItem` gains `origin: ItemOrigin?` with `marketplace`, `plugin`, `version` (all `String`). Set for everything captured under the plugin cache, including a plugin's `hooks/hooks.json` and `.mcp.json`; nil elsewhere. Optional, so version-1 files load with nil. `id` and `sha256` are computed exactly as today.

**Legacy items.** An item stored without `origin` whose `placeLabel` lies under the plugin cache gets its origin from the next capture; no migration pass. Until then it reads as origin unknown.

**Installed version.** Today `plugins(in:)` reads the most recently modified version folder, which is a guess (one plugin on the owner's Mac has six cached folders named by commit hash). A new reading takes, from `~/.claude/plugins/installed_plugins.json`, only each plugin's installed version and install path; every other field is dropped unread and nothing is stored. The capture reads that version's folder. When the file or the entry is missing, or the path isn't under the plugin cache, the capture falls back to the newest folder and the origin's version reads "unknown". **(author's call: the map must describe what the agent actually loads.)**

**Version pairing.** Because the version is in the path, an update yields a `new` and a `removed` finding for every item today. `BaselineFindings` gains a pairing step: a `new` item and a `removed` reference with the same harness, kind, marketplace, plugin and item name are one item that moved.

- Same content hash: **no finding**. The move shows only as "updated *a* → *b*" on the plugin node, which `HarnessFlow` derives by comparing the current origin's version with the reviewed one.
- Different hash: one `changed` finding. Both ids go in `itemIDs` and both versions in `detail`; `BaselineFinding`'s shape and the contract schema are unchanged. The report's findings may therefore differ from build 16's for the same disk state (fewer new/gone pairs); that is intended.
- Unpaired leftovers stay `new` / `removed`.

For pairing, `ReviewedEntry` gains optional `origin`; old reviewed files load with nil and don't pair until the next Mark as Reviewed.

**Keeping the earlier copy for the diff.** `BaselineStore.save` rewrites each harness file from the current items, so the old-version id and its text vanish at the first check after an update. Fix: when saving, an item paired with a stored item under a different id inherits that item's `StoredItem` (first-seen date and history), with the old copy pushed onto `history` under the existing limit of five. "Show changes" for a moved item then reads its earlier copy the same way a plain changed item does, and keeps working until Mark as Reviewed and beyond, within the history limit. Baseline text still never leaves `harness-baseline/`. **(author's call)**

**Enablement.** A new reading, `PluginEnablement`, from Claude Code's `~/.claude/settings.json`: only the `enabledPlugins` object, as `[String: Bool]` (keys are `plugin@marketplace`). Read through `BoundedFile`, parsed in memory, every other key dropped unread, nothing stored. States: on, off, **unknown** (key absent, file unreadable, or entry not a boolean). Absent entry for a cached plugin reads unknown, never off.

**Activation.** A pure function gives each item one `Activation`:

| Item | Source of the answer | Activation |
| --- | --- | --- |
| Instruction file | its kind | always in context |
| Hook entry | event names in the captured, redacted hook text | on events, without asking (events listed) |
| MCP server, user scope | its kind | when the agent starts |
| MCP server under `projects.*` | its place in the captured text | when the agent starts in that project |
| Skill, command | YAML frontmatter of `SKILL.md` / the command file: `disable-model-invocation`, `user-invocable` | when the model picks it / when you call it / either |
| Agent | its kind | when the model starts it |
| Anything unparsed | — | unknown |

**Hooks and MCP servers are entries, not items.** The capture keeps one `BaselineItem` per settings file (`settingsHooksAndMCP`); ids, findings, review and the report stay per file. `HarnessFlow` derives display entries from that file's captured, redacted text at build time: one per hook event group and one per MCP server, each with its own activation, each pointing back to its file item for status, findings and diff. A file that can't be parsed into entries shows as one node with activation unknown. The capture is not split. **(author's call: splitting would change ids, the reviewed baseline and the locked report.)**

Frontmatter is read from the text already captured; no new file read. Rules are per harness in code, keyed by harness id; a harness with no rule for a kind yields unknown. Codex and opencode start with: prompts/commands "when you call it", skills "when the model picks it", settings as above. **(author's call; the builder verifies each against the publisher's documentation and records the source in `docs/THIRD_PARTY_FACTS.md`, downgrading to unknown where it can't be confirmed.)**

**Instruction files.** New `ExtensionKind.instructions`, new catalogue sources: `~/.claude/CLAUDE.md` (Claude Code), `~/.codex/AGENTS.md` (Codex), `~/.config/opencode/AGENTS.md` (opencode). Captured as a single-file item through the existing bounded text read; the existing risk rules run on it. Because `ExtensionBaseline/v1` enumerates kinds, **instruction items are left out of `harness-report.json`** rather than changing the contract. **(author's call)**

**HarnessFlow.** `HarnessFlow.build(items:findings:enablement:harnessID:)` returns four ordered columns of nodes and, per node, the set of node ids on its path. Node granularity: one node per source; one per plugin; in "Gives", one node per (plugin, kind) group, except that any single item with a finding gets its own node; one per activation. A node's status is the most pressing among its items: worth reading, then new or changed, then removed, then turned off, then unknown, then no pattern matched. Everything not needing attention folds into one count node per column ("46 unchanged").

**What "needs attention" means.** An item needs attention when it is new, changed or removed since the last review, including any pattern match on such an item. This is the rule Overview's `newlyRisky` already uses, so the two agree, and Mark as Reviewed empties it. **(author's call)**

- A pattern match on an item already reviewed does not need attention. It keeps its "worth reading" symbol and is reachable through a third filter, **Worth reading · n**, and in All.
- Duplicate and same-name findings never give an item its own node; they stay in the folded groups.
- Turned off and unknown are states, not attention. A plugin with no `enabledPlugins` entry reads unknown for as long as that is true.
- A plugin update whose items all kept their content is not attention; it shows "updated *a* → *b*, content unchanged" in All.

### 2. Skills & agents view (AISwitch)

A new file, `HarnessFlowView.swift`; `HarnessViews.swift` keeps Copies and Status.

**Top of Harnesses.** A segmented switch, **Copies | Skills & agents**, each segment with a count of what needs attention there. On the same line, right-aligned: "Last check *time*" and **Check Now**, moved up from the bottom Status block. The remaining Status content (online checks, schedule sentence, problems, **Clear Records…**) stays at the bottom of Copies. The chosen segment is remembered for the session only. Overview's next-step link lands on the segment that owns the finding. **(author's call; the alternative, one long page, puts the map below the first screen.)**

**Under the switch, Skills & agents shows, in order:**

1. One summary sentence with counts ("412 items in 3 coding agents. 7 need a look: …") and **Mark as Reviewed**, behaving as today.
2. Controls: coding-agent picker (only agents with captured items); **Needs attention · n | Worth reading · n | All · n**; a search field filtering by item, plugin or source name; **Map | List**.
3. The map: four columns as a `Grid`, native text, hairline-bordered nodes on the standard block background, a plain "→" glyph between columns. No drawn edges.
4. The detail panel for the selected node.
5. Folded groups as today: duplicates, same name with different content, not read.
6. The existing caption that a "worth reading" flag is not a verdict and that AI Switch never edits, disables or removes an item.

**Selection.** Clicking or pressing Space on a node selects it. Nodes on its path get the accent border; others drop to secondary text style (not opacity), so contrast holds. The panel lists what the node gives and, for each part, when it acts, what was found and why it's worth reading, in plain sentences. A changed item or updated plugin gets "Show changes" using the existing diff view. Count nodes expand in place to their members, capped at 50 with "Show all in List".

**List.** The same graph as an outline (source › plugin › item) using `OutlineGroup`, with status symbol, activation and finding per row. It is the keyboard and VoiceOver path and the layout below the narrow threshold.

**Widths.** Measured with `ViewThatFits` or a width reading: four columns from about 760 points of content; three (Source dropped, named in the panel) from about 560; List below that. Default window gives 809; minimum gives about 609.

**Status symbols.** Symbol and word, never colour alone: new or changed, worth reading (`exclamationmark.triangle`, kept), no pattern matched, turned off, unknown, removed. Exact SF Symbols are the builder's choice within DESIGN.md; the same set replaces `doc.text.magnifyingglass` in the folded finding rows. Kind symbols for skill, agent, command, hook, MCP server, instruction file likewise.

**Empty and failure states.** No check yet: today's "Not checked yet" view. Nothing needs attention: the map shows the count nodes only, with "Nothing changed, nothing is duplicated, and no pattern rule matched." Enablement unreadable: plugins read unknown and one line says the setting couldn't be read.

**Accessibility.** Each node is one element labelled "*name*, *status*, *activation*"; column titles are headings; selection posts one coalesced announcement naming the path length. Live VoiceOver behaviour stays an acceptance check, as elsewhere in DESIGN.md.

### 3. File menu

Items, in order: **Save Harness Report…** (the current `harness-report.json` content through `saveText`; disabled with "No check has run yet."), **Preview Diagnostic Export…**, divider, **Save Conversation…**, **Import Model Folder…**. Each uses the model's existing disabled reason. Page buttons stay. No new shortcuts. **(author's call)**

Risk: a single-`Window` SwiftUI app shows no File menu by default. The first build task is a short spike to find a placement that puts File between the app menu and Edit (`CommandGroup(replacing: .newItem)` or siblings). If none does, fall back to an AppKit menu inserted at launch. A `CommandMenu` landing after View is not acceptable.

### 4. About

"About AI Switch" already exists in the app menu. It becomes the standard About panel with options: version and build from the bundle, a credits text with one sentence on what the app does and doesn't do, and a link that reveals the bundled licences folder in Finder. No custom window. **(author's call)**

## Testing

- Core unit tests: installed-version read (present, missing, path outside the cache, no other field retained); history carried across a version move and surviving a second save; identical-content moves produce no finding; hook and MCP entries derived from one settings file; the attention rule against `newlyRisky`; origin capture for plugin skills, agents, commands, hooks and MCP; version-1 baseline and reviewed files load; version pairing including unpaired leftovers; enablement on / off / unknown / unreadable and that no other key is retained; activation table per kind and frontmatter combination, unknown on unparsable input; instruction files captured and excluded from the v1 report; schema hashes unchanged; `HarnessFlow` granularity, status precedence, path sets and folding.
- App tests: segment counts, attention filter, search, width thresholds choose the right layout, File menu disabled reasons.
- A performance test building the flow for 500 items.
- Manual, packaged app: File menu position, About panel, map at 1060 and 840, dark mode, keyboard traversal, VoiceOver reading of a node and of the List.

## Documentation

`docs/DECISIONS.md` amendment (three new reads, instruction-file kind, report exclusion), `docs/DESIGN.md` Harnesses section, `CLAUDE.md` / `AGENTS.md` shared facts, `docs/IMPLEMENTATION_PLAN.md`, `CHANGELOG.md`, and `docs/THIRD_PARTY_FACTS.md` for each activation rule.

## Left to the builder

Type and file names beyond those given; exact symbols and spacing within DESIGN.md; the pairing key's handling of renamed items inside a plugin (treat as new plus removed); search matching details; whether the flow is cached on the check result or rebuilt on demand.

## Release note

This is build 17 or later. It should land after the preview qualification of build 16 finishes, or the qualification restarts its interface tasks on the new build. That sequencing is the owner's decision.
