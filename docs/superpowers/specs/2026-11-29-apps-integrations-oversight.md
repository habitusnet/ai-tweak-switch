# Apps: integrations and oversight

Date: 2026-11-29. Status: built on `feat/0.8-apps-oversight` for 0.8.0, item (6) of the owner's 2026-11-29 decision in `docs/DECISIONS.md`. Owner review pending.

## Behavior

Harnesses gets a third pane, **Apps**, next to Copies and Skills & agents (a segmented-control entry, not a new workspace section). It is modeled on Ollama's Apps page: cards with an icon and a name.

- **On this Mac**: each catalogued coding agent (`Resources/Harnesses.json`) with at least one installed copy in the last harness check (`HarnessCopyFinder`; a copy that is only a one-off runner trace does not count). Each card shows the agent's name, its publisher when catalogued, its integrity status (the weakest evidence level of its copies, using the existing labels, "Failed" first), an **Oversee** toggle, and **Copy command** actions.
- **Not found**: every other catalogued agent, dimmed, with "Not found in the places AI Switch looks" (or "Only a one-off run trace was found"). No toggle and no commands.
- Before the first check, the pane says "Not checked yet" and lists nothing as found or missing.

**Oversee** is per agent, off by default, and remembered in app preferences (`harnessOversight`, a list of catalogue ids; ids no longer in the catalogue are dropped when read). While it is on and the agent is found, AI Switch watches that agent's catalogued state files and, when one changes, re-reads the routing and account snapshots, so the card's endpoint and cached usage stay current while AI Switch is open. When a watched file is also a hooks/MCP baseline source, a harness check (integrity and baseline) also runs, at most once per 15 minutes. Turning oversight on takes one reading at once. When it is off, nothing is watched and readings come from the existing triggers only (each check, Check Now, Harnesses on screen, Refresh), exactly as before.

Usage on a card is the existing `ToolSummaryView`: the listed, non-secret cached fields with their existing fallback wording ("meaning not confirmed", "Unrecognized value", "May be from another sign-in", and so on). Nothing new is read for it.

**Copy command** copies one catalogued shell command (or text to type inside the agent) to the pasteboard and confirms with "Copied" (also announced to VoiceOver). AI Switch never runs it. A command that needs a local server says so ("Needs Ollama").

## Catalogue schema

`HarnessEntry.commands` (optional) lists `AgentCommand`: `id`, `label`, `command`, `kind` (`shell` or `inAgent`), `purpose`, `requiresServer` (a `localServers` id, optional), `sourceURL` and `sourceRead`. A command is shown only when `sourceURL` is an `https` URL with a host, and the command is one non-empty line without control characters. Commands without a source stay in the catalogue as candidates and are never shown.

Sourced today: `ollama launch claude` for Claude Code, from Ollama's quickstart (`https://docs.ollama.com/quickstart`, read 2026-11-22, already recorded in `docs/THIRD_PARTY_FACTS.md`). Candidates kept unsourced (hidden) because no source could be checked in this build without network access: Claude Code's in-agent `/usage`, and `ollama launch codex` / `ollama launch opencode`.

## Safety boundaries

- Never runs a harness or a copied command; the only action is a pasteboard write the person starts.
- Never reads a credential file: watched paths are exactly the catalogued `accountState.path` and `routeSettings` paths, which the catalogue already restricts to non-credential files with one fixed place (`~/…` or `/…`, never `*/…`).
- Watching opens each file with `O_EVTONLY | O_NOFOLLOW` (event notification only, no content read, symlinks refused); a missing file is waited for by watching its parent folder, non-recursively. At most 16 watched files. Readings still go through `RoutingSnapshot.read` / `AccountSnapshot.read` and `BoundedFile`.
- Never sends a request: no network, no request to a local server.
- Readings stay ephemeral; oversight adds no app data file, no operation record, no report or export field. The export is unchanged.

## Timing (debounce)

`ChangeDebouncer` (pure, injectable clock): a change fires after 2 s of quiet, no later than 10 s after the first pending change, and at most once per 15 s. The integrity re-check uses 5 s quiet, 60 s cap, and at most once per 15 minutes. These values are conservative choices, not measured against the idle-CPU target.

Claude Code rewrites `~/.claude.json` while it runs (account state, history), and the same file holds its user-scope MCP servers, so it stays an integrity source behind a digest gate (`IntegrityDigestGate`, eng review R17/D28). A change to it counts only when a digest of its redacted `hooks`, `mcpServers` and `projects.*.mcpServers` entries differs from the last counted one. The digest is read through `BoundedFile` off the main actor, and the content isn't kept. The first change after launch counts and sets that digest; a file that can't be read, parsed or is over 1 MiB always counts. A change to a secret value alone (one the baseline redacts) doesn't count, matching what the baseline itself can see. `settings.json` and instruction files still count on any change.

A change to an integrity source goes through three steps in this order (eng review 2026-11-29): the digest gate above decides whether it counts (R17); a counted change joins the agent's pending set, which turning Oversee off or the agent no longer being found clears, and an empty set cancels the wait (R4); when the wait is over, the drain asks for a harness check and keeps the change pending if none started because one was already running or AI Switch is quitting, retrying every 2 s; the 15-minute minimum doesn't count that attempt (R13). Quitting stops every watcher and drops every pending change.

## Evidence-gated

- Which in-agent and launch commands exist for each agent beyond `ollama launch claude` (owner gate: add `sourceURL` and a THIRD_PARTY_FACTS entry for each).
- What `ollama launch claude` changes on disk (still not verified; the card says it is Ollama's feature).
- How often Claude Code rewrites `~/.claude.json` while running, and the CPU cost of oversight against the under-1% idle target (needs a measurement on the owner's Mac).
- The meaning of cached utilization (accounts owner gate 7) is unchanged and keeps its fallback wording.

## Tests

Core (`AgentOversightTests`): catalogue parsing of `commands`, unsourced, non-https and multi-line commands hidden, bundled catalogue shows only sourced commands, watch paths are only catalogued state files, `ChangeDebouncer` quiet/cap/minimum-interval behavior, and the live watcher reporting a write and an atomic replace in a temporary folder. App (`AgentAppsTests`): found/not-found split (one-off traces excluded), integrity status wording, oversight off by default and persisted per agent, unknown ids dropped, a watched change triggering exactly one coalesced reading through an injected watcher, no watcher when oversight is off or the agent isn't found, and copy writing only the pasteboard.
