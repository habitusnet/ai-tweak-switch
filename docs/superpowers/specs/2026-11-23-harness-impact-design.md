# Harness impact: what each item does to an agent, at a glance

Status: approved 23 Nov 2026. Phase 1 built 2026-11-23; packaged-app checks pending. Builds on the Skills & agents flow map (`2026-11-23-harness-flow-map-design.md`, branch `feature/harness-flow-map`).

## Intent

The Harnesses section (Advanced) lists hundreds of instruction files, skills, agents, commands, plugins, hooks and MCP servers. Today it says what is there, what changed and what a pattern matched. It does not say what each item *does* to a coding agent and the models behind it: how far it reaches, what power it has, how much context it costs, where it came from, and how it has changed over time.

The owner wants that impact visible at a glance, wherever the item or its agent appears, so a person in Advanced mode understands what is installed, why, and how it affects every harness. AI Switch is the outside judge: it reads each harness from outside, no agent controls or hides its own result, and the judgement runs on this Mac. Security matters and change is the constant, so the scanner rules must be able to change faster than the app.

## Goals

- Six effects per item, each a symbol plus a word, with colour only as a third signal: **Reach**, **Power**, **Weight**, **Origin**, **Change**, **Findings** (definitions below).
- The same effects in every place the item appears, and a one-line summary per agent in the Harnesses agent header, on that agent's group in the copies inventory, and on Overview.
- On-device scanning with rules that can be updated by an opt-in, signed rule pack (phase 2).
- A change history that outlives the last five copies (phase 3).

## Non-goals

- No item is edited, disabled, removed or run. AI Switch still never executes what it finds and never sends a request to an MCP server.
- No captured text leaves this Mac, and no content is sent to an outside scanner or model. A later "submit a cleaned report" tool (like a virus submission) is a separate project.
- No verdict. "Worth reading" stays a pattern match, not "harmful"; "No pattern matched" stays the neutral state; nothing is called safe.

## Anti-goals (a failure even if it works)

- Colour that carries meaning on its own.
- A number that looks exact but is a guess. Token counts are labelled estimates; anything that cannot be read is Unknown.
- A wall of chips that makes 400 items harder to read than before.

## Constraints (carried from the project)

- `CLAUDE.md` "Rules that are easy to violate": harness checks never run a found program, read a credential or store a secret; baseline text never leaves `harness-baseline/`; online checks are opt-in and limited to disclosed hosts; "When it acts" says only what a documented source says.
- `docs/DESIGN.md`: symbol plus word for every status; light and dark; keyboard and VoiceOver through the List.
- Each new documented claim (for example, when a skill's description is loaded) goes into `docs/THIRD_PARTY_FACTS.md` with its source before it ships.

## Approaches considered

- **A. Impact layer on existing data (chosen).** One pure Core value per item, computed from captured text, plugin origin, enablement, the stored history and an on-device Swift rule engine. Rules from NVIDIA SkillSpector and Cisco skill-scanner (both Apache-2.0) are converted to this engine's format before release. Views show badges. No new dependency; a converted rule may not behave exactly like its YARA original.
- **B. A with the real YARA library.** Faithful rule reuse, but adds a C dependency and compiles outside rules inside the app.
- **C. A separate Impact pane.** A whole-system grid and timeline; duplicates the inventory and still needs badges elsewhere.

The owner chose A, shipped in three phases: impact badges first, then the rule engine and rule updates, then the change history.

## The six effects

| Effect | What it says | Read from | Phase |
| --- | --- | --- | --- |
| Reach | Which agents the item reaches and when it enters context: always loaded, at agent start, or on use. A copy shared with another agent counts that agent. | Harness id, `HarnessActivation`, duplicate findings across harnesses | 1 |
| Power | Text only, runs commands (hooks, scripts in the item), or starts a program / reaches the network (MCP server with a command or URL). | Item kind, captured settings entries, file extensions in the item | 1 |
| Weight | Estimated tokens: what is loaded every session, and what is added on use. | Captured text length, with a documented per-kind rule of what loads when | 1 |
| Origin | Your folder, a settings file, or plugin and marketplace; turned on or off. A publisher signature file (such as NVIDIA's `skill.oms.sig`) is noted as present, not verified, until a verifier exists. | `ItemOrigin`, `PluginEnablement`, item files | 1 |
| Change | First seen, last changed, changed without a plugin update, updated since review. Phase 3 adds counts over time ("changed 3× in 30 days") and spread or partial installs. | `StoredItem` (`firstSeen`, `lastChanged`), findings, plugin updates; phase 3 history file | 1 and 3 |
| Findings | Rule matches, with the rule's own description. | Today's `looksRisky` rules; phase 2 rule engine | 1 and 2 |

Per-effect states use the existing `FlowStatus` vocabulary where they overlap (Unknown, Turned off) and add only what is needed. Weight is shown as "≈ 1.2k tok on use" or "≈ 3.1k tok every session", never as a bare number.

## How it looks (owner's picks, mockups in `.superpowers/brainstorm/75761-1795453275/content/impact-badges.html`)

- **Map nodes and inventory rows: one headline effect** (mockup C). Each row leads with its most pressing effect in the order Findings, Power, Change, Weight, Reach, Origin, followed by a short grey line ("runs commands · 2 agents · changed 3× · +2 more").
- **Detail panel: every effect as a labelled chip** (mockup A), most pressing first.
- **List: one sortable column per effect** (mockup B), so the keyboard and VoiceOver path can sort, for example, by Weight.
- **Agent summary line** (all mockups): worth reading, can run commands and MCP servers, tokens loaded every session, items shared with other agents, quiet changes, plugins and verified publishers. Shown in the Harnesses agent header, on the agent's group in the copies inventory, and as one line on Overview.

Every chip and column cell is a symbol plus a word; colour follows the existing status colours and is never the only signal. Light and dark both checked.

## Phase 2: rule engine and rule updates (outline; its own spec)

- A Swift engine over a small, declarative rule format: id, description, category, file globs, and patterns. No code in rules. A rule pack is data only.
- A bundled pack converted from SkillSpector and Cisco rules, with their licences and NOTICE carried into the app like the other third-party licences. Rules that cannot be converted are listed, not silently dropped.
- An opt-in download of a signed rule pack from a named host, turned on in Settings like online checks, disclosed before it turns on. Downloading known-exploit data is allowed; nothing about the Mac is sent. The pack's signature is checked before use; a bad pack is refused and the last good one stays.

## Phase 3: change history (outline; its own spec)

- An append-only history file next to the baseline: item id, sha256, date, plugin version, and the kind of change. Dates and hashes only, never text, same `AppDataFile` protections, a size cap with pruning of the oldest records.
- Change badges gain counts over time, spread (the same content appearing in another agent), partial installs (a plugin's items in one agent but not where it usually installs), and a per-item timeline in the detail panel.

## Phase 1 rules (settled after the builder check; marked as Claude's calls)

- **Change, phase 1 (Claude's call).** Only what today's data proves: "New since review" and "Changed since review" (existing findings, against `harness-reviewed.json`); "Changed without a plugin update" = a changed finding on a plugin item that is not a move (one id, same version folder); "Plugin updated since review" = the item's plugin is in `pluginUpdates`; first seen and last changed from `StoredItem`. Counts over time, spread and partial installs wait for phase 3. No persisted schema changes in phase 1.
- **Weight (Claude's call).** Instruction files: whole text, every session. Claude Code skills and commands: frontmatter `description` every session, the rest on use (to be sourced in `THIRD_PARTY_FACTS.md` before shipping; if the source doesn't say so, Unknown). Codex and opencode skills follow the same rule only where their docs say so; otherwise Unknown. Hooks and MCP servers: Unknown (their tool lists are never read). The agent's "every session" total sums known values of items whose plugin is on or that have no plugin, and says "at least" when any item is Unknown. Estimate = characters ÷ 4, always shown with "≈".
- **Reach, shared (Claude's call).** "Shared with another agent" means identical content hash in another harness (the existing duplicate findings across harness ids). Same name with different content is not shared. Each agent counts the item in its own total.
- **Power (Claude's call).** Structural only: hook entries and MCP server entries (a `command` key = starts a program, a `url` key = reaches the network, from the redacted capture, which keeps those keys); script files in the item by extension (`sh`, `bash`, `zsh`, `py`, `js`, `mjs`, `cjs`, `ts`). Text that mentions a script does not raise Power; that is a Findings rule's job.
- **Where it lives (Claude's call).** `ItemImpact` is a pure Core value computed once per check from `HarnessCheckResult`, cached with the flow entries. It never enters `harness-report.json`; the `docs/contracts/` formats and schema hashes are unchanged.
- **Findings, phase 1 (Claude's call).** Today's rules already have a description; the chip shows it with the rule id.

## Owner's answers after the builder check

- **List sorting:** the List stays grouped by source and plugin by default. Choosing a sort (Weight, Findings, Power, Change, Reach, Origin) shows one flat list of all the agent's items ranked by that effect, with the plugin as a column.
- **Overview:** Advanced only, one summary line per agent under the existing Harnesses line. Standard mode is unchanged.

## Left to the builder

- Exact symbols (SF Symbols) per effect, consistent with `HarnessPresentation.iconForRole`.
- The token estimate method (characters ÷ 4 is acceptable if labelled an estimate).
- How the summary line truncates at 840 points.
