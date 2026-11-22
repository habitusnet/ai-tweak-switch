# Local-inference routing: where harness requests go (design, 21 Nov 2026)

Status: **accepted by the owner and built on 22 Nov 2026 (DECISIONS.md amendment of that date; see IMPLEMENTATION_PLAN.md for what remains); previously proposed, amended by the eng review of 21 Nov 2026 (decisions D1 to D16 at the end), by the design review of 21 Nov 2026, its re-run and its 22 Nov re-check (DR3 to DR20), and by the eng re-run of 21 Nov 2026 (D17 to D22).** Post-preview work: the preview's feature freeze (DECISIONS.md, 2026-10-30) stands, and nothing here is built before the preview ships. The harness-integrity decision (DECISIONS.md, 2026-11-09) names "local-inference routing" as later work; adopting any phase below needs a DECISIONS.md amendment (see "Decisions this changes").

## Why

Ollama's desktop app has an Apps screen that connects coding-agent harnesses (Claude Code, Codex, OpenCode, Copilot CLI and others) to models it serves on `localhost`. `ollama launch <integration>` does the same from the command line. LM Studio and `mlx_lm.server` offer similar local endpoints. A harness pointed at one of these looks local, but that does not settle where the prompts go:

- A harness's settings can point it at the publisher, at a local server, or at any other host, and nothing on the Mac says which.
- A local server can listen on loopback only or on every network interface (Ollama's "Expose Ollama to the network" switch).
- A local server can forward to a cloud model. Ollama's `:cloud` models are served through `localhost:11434`, but their manifests name a remote host (`https://ollama.com:443`, observed 2026-11-21). The harness talks to the Mac, and the prompt still leaves it.

AI Switch already answers "what AI is running on this Mac and what can it reach". Where a coding agent's prompts go is the same question for the harnesses it already inventories.

## Phases

| Phase | Kind | Fits current decisions? |
| --- | --- | --- |
| R1. Routing observation | Observation | Needs a narrow amendment (one exception to settings redaction; see below) |
| R2. Routing guidance | Guidance | Needs the same amendment |
| R3. Routing control | Control | Needs a new decision; options compared below, none chosen |

R1 and R2 are this design's scope. R3 is described so the owner can decide whether to pursue it, and is not to be built from this document.

## Goals (R1 and R2)

1. **Where each harness sends requests.** For each catalogued harness with a found copy: the publisher's service, a local server (named when recognized), another host, or Unknown, with the setting that says so.
2. **Local model servers.** Each recognized local model server that is running: what it is, its port, and whether it listens on loopback only or on other interfaces.
3. **Local that isn't local.** Models a local server will forward to a remote host, read from the server's own files.
4. **How to change it.** For each harness, the publisher-documented way to point it at a local server and back, as copyable text. AI Switch runs nothing.

## Non-goals

- Serving models to harnesses from AI Switch (R3, option C).
- Launching a harness, with or without environment variables (R3, option A).
- Editing any harness setting or any server setting (R3, option B).
- Reading quota or usage windows.
- Judging whether a local model is good enough for a harness.

## Anti-goals (a failure even if it works)

- Retaining, logging, storing or showing a token, API key, or any other secret. A settings file is parsed in memory for a moment; only the one catalogued value survives the reader, reduced to scheme, host and port (D14).
- Reading a running process's environment or arguments (`KERN_PROCARGS2`). Environments carry secrets.
- Sending a request to a local server, including `localhost`. Every reading in R1 comes from files and kernel socket state. (A loopback request would also contradict "App network access for models occurs only through explicit downloads", AGENTS.md.)
- Saying "no redirect" means "goes to the publisher". A shell profile, a wrapper script, or a variable set at launch can redirect a harness invisibly; the reading for "no setting found" is "No redirect in settings", never "Publisher".
- Calling a cloud-forwarded model "local".
- Running a program found on disk, including `ollama`.

## Constraints carried over

- Unknown stays Unknown: an unreadable settings file, an unparsable value, or a socket owned by another user reads Unknown.
- No subprocess. Socket state comes from libproc (`proc_pidinfo` / `proc_pidfdinfo`, as `ProcessProbe` already uses libproc), files from the existing harness readers.
- No `OperationRecord`: R1 and R2 change nothing.
- Every new capability is listed in `Capabilities` with its kind.
- Each setting key and each server path is a third-party fact and needs a source in `docs/THIRD_PARTY_FACTS.md` before it ships, the same rule as catalogue team IDs.

## How it works

### Route settings in the harness catalogue

`Resources/Harnesses.json` gains an optional `routeSettings` list per harness. Each entry names one JSON file and the key path of one base-URL setting, for example Claude Code's `env.ANTHROPIC_BASE_URL` in `~/.claude/settings.json`. Entries ship only with a source in `THIRD_PARTY_FACTS.md`. A harness without entries reads "Not catalogued". Route-setting files and server model paths join the paths `HarnessCatalogue.decode` checks with `isSafePattern` (D3).

**R1 catalogues Claude Code only (D5).** Codex is believed to select a provider by name and keep its URL in that provider's TOML table, which one key path can't express, and the repo parses only a line-based TOML subset (`SettingsExtractor.swift:102`). Codex reads "Not catalogued" until its layout is sourced and an entry shape for it is decided. Claude Code's managed settings file is catalogued too once its path is sourced (D6).

The route reader (internal to `RoutingSnapshot`, see "Shape") reads exactly those key paths, with the same bounded-read rules as the model reader (D15). It does not use `SettingsExtractor`, whose job is the opposite (keep hooks and MCP, drop the rest), and nothing but that one value leaves it (the file is parsed in memory; see the anti-goals, D14). From the value it keeps the **scheme, host and port** only: user info, path, query and fragment are dropped before the value leaves the reader, since a URL can carry a key in any of them. A value without `://` (for example `localhost:11434`, which Foundation parses as scheme `localhost` with no host) reads Unknown with "Not a full URL"; the reader never guesses a scheme (D10).

### Classifying a route

A reading reports what a settings file says, not the tool's effective route: each is shown as "Set in *file*: *classification*" (D11). When the user settings and the managed settings file both set a value and they differ, both are shown, managed first, never merged into one route.

| Reading | When |
| --- | --- |
| Local server: *name* | The host is loopback (`localhost`, `127.0.0.0/8`, `::1`) and a recognized server listens on that port in the matching address family (`localhost` matches either) |
| Local server: *name* (not running) | Loopback host, the port is a recognized server's default, and nothing is listening on it (D7) |
| Local, unrecognized | Loopback host and a port no recognized server uses |
| Other host: *host* | Any non-loopback host, including LAN addresses |
| No redirect in settings | Every catalogued route setting was read and none is set |
| Unknown | A catalogued file exists but can't be read or parsed |
| Not catalogued | The harness has no route settings in the catalogue |

"No redirect in settings" and every positive reading carry the caveat that shell profiles, launch-time variables, and project or local settings files (for Claude Code, a project's `.claude/settings.json` and `.claude/settings.local.json`) are not read (D6).

### Local model servers

A small pinned list (in the catalogue file or beside it) of recognized servers: name, process names, default port, and where its model files live. The initial candidates are Ollama (`ollama`, 11434, `~/.ollama/models`), LM Studio (1234), and `mlx_lm.server` (8080); only Ollama was observed on this Mac (version 0.40.16, listening on `127.0.0.1:11434` on 2026-11-21). The others need evidence before they ship.

The reader keeps every listening TCP socket of every name-matched process, except a socket whose process's parent (`pbi_ppid` from `proc_bsdinfo`) is itself a matched process: those are runner children (Ollama is believed to start `ollama runner` on ephemeral loopback ports while a model is loaded; confirm with a loaded model before shipping). IPv4 and IPv6 listeners are matched separately, so `127.0.0.1` never implies `[::1]` (D12, superseding D9). It reports each bound address: **Loopback only** (`127.0.0.1` / `::1`), **All interfaces** (`0.0.0.0` / `::`), or the specific address. A process owned by another user, or a socket libproc won't describe, reads Unknown.

### Cloud-forwarded models

This is a reading of a folder, not of the running server (D13): nothing AI Switch may read links a running Ollama to the folder it uses, so the list is labelled "Cloud-forwarded models found in ~/.ollama/models". A model location moved elsewhere (`OLLAMA_MODELS`) is not detected, and the label says so.

For Ollama, the reader walks `~/.ollama/models/manifests/` and, for each manifest, reads the config blob it names under `~/.ollama/models/blobs/`. A config with a `remote_host` is a cloud-forwarded model; observed on 2026-11-21, `kimi-k2.6:cloud` has `"remote_host": "https://ollama.com:443"`, `"remote_model": "kimi-k2.6"`, and a manifest with `"layers": null`. The reader keeps the model name and the remote host only. Every read opens the file once with `O_NOFOLLOW` and `O_NONBLOCK` (a FIFO would otherwise block the open; added by the accounts review, its D12, through the shared `Harness/BoundedFile.swift`), requires a regular file by `fstat` on that descriptor, and reads at most a fixed number of bytes from it (D15, refining D8; `ExtensionBaseline`'s stat-then-read is not copied). The walk counts directory entries against a budget, stops after 500 manifests with "Model list incomplete", and accept only digests of the form `sha256:` plus 64 hexadecimal characters (D8). It never infers "cloud" from a `:cloud` name suffix alone: the field is the evidence, the suffix is a convention.

An absent or unreadable folder reads "Model folder not found" or Unknown, never "No cloud models".

### Where it appears

- **Harnesses (Advanced):** an "Endpoint in settings" reading in the per-tool summary under each tool's heading (DR3, DR6), described under "Presentation".
- **Local AI (Advanced):** a "Local model servers" block, described under "Presentation" (DR7, DR12). Local AI is where AI Switch's own MLX runtime lives, so both kinds of local inference sit together.
- **Privacy: deferred out of R1 (D1).** An "All interfaces" server is an exposure, but a Privacy row needs its own `ExposureReaderID`, a "Not running" state that is never a change (otherwise quitting Ollama sends a notification), and baseline tests. That is a later decision.

A harness routed to a local server that forwards the harness's model to a remote host can't be resolved in R1: the harness setting names a server, not a model. The UI says so ("Ollama can forward some models to ollama.com") instead of guessing.

### Presentation (design review, 21 Nov 2026)

**Per-tool summary in Harnesses (DR3, DR4).** Routing and account readings come from one settings or state file per tool, not per installed copy, so they sit once under each tool's heading (`Text(group.label).font(.headline)` in `HarnessViews.swift`), above that tool's installed-copy rows, in this order:

1. **Endpoint in settings** (routing spec): the value, a plain sentence, and the visible caption "Actual request destination not verified" (DR6).
2. **One usage line per window** (accounts spec), always visible: "5-hour window: 42% used · resets Sat 15:30 · fetched by Claude Code 2 h ago" (DR9), with the caption "May be from another sign-in" (DR11).
3. **"Plan and account details"** disclosure: plan fields, billing and tier values, subscription date, plan fetch age as a caption, and the technical cache comparison (DR4, DR11).
4. The installed-copy rows, unchanged.

A tool with readings but no installed copy found keeps its group, with the copy list replaced by "No installed copy found" (DR10). Readings show from the snapshot taken when Harnesses appears, before the first full harness check has run; the integrity rows keep their own "not checked yet" state (DR10). Today groups come only from found copies (`HarnessViews.swift:27`) and the Copies block shows only once a check has run (`:103`); `HarnessPresentation.groups` therefore takes the snapshots too, and the per-tool summaries render in the not-checked-yet state (J1). DESIGN.md "Harnesses" gets a paragraph describing the summary when this is built (Copies then holds a per-tool summary plus copy rows).

**Endpoint wording (DR6).** The label is "Endpoint in settings", never "Requests go to". Under the value, one plain sentence: none set gives "*Harness* likely uses *publisher*'s service."; a local server gives "Points at *server* on this Mac."; a remote host gives "Requests may leave this Mac." (DR19, refining D21: nothing identifies a publisher's inference hosts, so the sentence never says whose service a remote host is, and it states what the setting means instead of repeating the host the value already shows). The caption "Actual request destination not verified" stays visible beside the value; "Set in *file*" and the D6 blind spots (project and local settings, shell profiles, launch variables) sit in a caption below. When the endpoint is Ollama, a link-style button "See cloud-forwarded models in Local AI" opens that subsection (DR7).

**Local model servers block (DR12, DR7).** A `.title3` block "Local model servers" after AI Switch's own runtime blocks in `WorkloadViews.swift`, captioned "Other apps · observed by AI Switch", with the "Readings checked" caption and the **Check Again** button (DR5, DR8).
- **Running servers:** one `EvidenceValue` row per listener: server name, port, scope. "All interfaces" adds an orange `exclamationmark.triangle` and "Reachable from other devices on your network"; "This Mac only" carries no symbol.
- **Cloud-forwarding model files:** a separate subsection below, never nested under a server row, titled with the folder-scoped wording from D13 and captioned "Not linked to a running server or current request". Model names as a list beneath the label (DESIGN.md rule 8A).

**Guidance disclosure (DR12).** Titled "Point at a local server…". Setting name and example value as selectable monospaced text with a native Copy button; the source as a caption.

**One time per meaning (DR8).** Each section shows one "Readings checked *relative time*" caption (under the Copies heading in Harnesses; under the Local model servers heading in Local AI) for AI Switch's local read. "Fetched by *harness* *relative time*" appears only on usage lines, and the plan fetch age only as a caption inside the details disclosure. Status keeps its own "Last check" for the integrity run. Check Now's help text adds "Re-reads local information; does not refresh provider usage." 

**States (DR10).**

| State | What shows |
| --- | --- |
| No recognized server listening | "No recognized local model server found" (never "nothing running" or anything implying safety) |
| A listener can't be inspected (other user, permission) | "Some server details could not be read", shown above the readable rows |
| Configured port, server not running | "*Server* (not running)" per the classification table |
| Model folder missing | "Model folder not found" in the model-files subsection |
| Model list partial (cap, unreadable manifest) | "Model list incomplete" above the list, reasons in a disclosure |
| No cloud-forwarded models | "No cloud-forwarding model files in *folder*" |
| Endpoint setting unreadable | "Couldn't read *file*" with the reason in the caption |
| Before the first full harness check | Readings show from the on-appear snapshot |
| Readings but no installed copy | Group kept; "No installed copy found" in place of copy rows |

**Accessibility and long values (DR13).** Each reading's VoiceOver label combines label, value and caveat in one element (for example "Endpoint in settings: none set. Claude Code likely uses Anthropic's service. Actual request destination not verified."). Every warning is a symbol plus words, never color alone. Long hosts, URLs and model names wrap and stay selectable, never truncated. Percentages use `.monospacedDigit()`. The once-a-minute redraw (accounts D13) changes text without VoiceOver announcements. Owner gates add a VoiceOver pass and a largest-text-size pass over both views.

**Screen structure (re-run, restating DR3, DR4, DR7, DR12).**

```
Harnesses (Advanced)
  Copies                                    Readings checked 2 min ago
    Claude Code                             (.headline)
      Endpoint in settings: none set
        Claude Code likely uses Anthropic's service.
        Actual request destination not verified · Set in ~/.claude/settings.json
      5-hour window: 42% used · resets Sat 15:30 · fetched by Claude Code 2 h ago
      7-day window:  18% used · resets Tue 09:00 · fetched by Claude Code 2 h ago
        May be from another sign-in
      > Plan and account details             (DisclosureGroup)
      [installed-copy rows, unchanged]
    Codex
      Endpoint in settings: ...
      Plan: not readable. Codex keeps it in its sign-in file, which AI Switch doesn't open.
      [installed-copy rows]
  Skills & agents
  Status        Last check · Check Now

Local AI (Advanced)
  [AI Switch's own runtime blocks, unchanged]
  Local model servers                       (.title3)
    Other apps · observed by AI Switch · Readings checked 2 min ago   [Check Again]
    Ollama  11434  This Mac only
    Cloud-forwarding model files in ~/.ollama/models
      Not linked to a running server or current request
      - model-a:cloud
```

**Journey storyboard (re-run, restating accepted decisions).**

| Step | Person does | Person feels | Spec supports it with |
| --- | --- | --- | --- |
| 1 | Opens Harnesses wondering "is Claude Code going to the cloud?" | Uncertain | Endpoint reading first under the tool heading, plain sentence (DR3, DR6) |
| 2 | Reads "likely uses Anthropic's service" | Oriented, not falsely reassured | Visible "Actual request destination not verified" (DR6) |
| 3 | Glances at usage | Wants a number quickly | One visible usage line per window with fetch age (DR4, DR9) |
| 4 | Sees a reset or another-account warning | Cautious, not alarmed | Plain reset wording; orange warning only when caches differ (DR9, DR11) |
| 5 | Follows "See cloud-forwarded models in Local AI" | Curious | Focused task with a Back link (DR14) |
| 6 | Presses Check Again or ⌘R | Wants fresh local facts | "Checking…" state, caption updates; help text says provider usage isn't refreshed (DR8, DR15, DR17) |
| 7 | Returns weeks later after a Claude Code update | Expects it still works | "Format not recognized" per group instead of wrong values (accounts D11) |

5-second read: endpoint and usage. 5-minute: details disclosure and Local AI. Long term: honest states survive format changes.

**Cross-section link (DR14).** "See cloud-forwarded models in Local AI" uses DESIGN.md's typed, ephemeral focus target (a new `WorkspaceFocus` case in `WorkspaceNavigation.swift`, section Local AI, Advanced only; the Back origin is captured before the section changes, J8): it selects Local AI and shows the model-files subsection as a task ("Cloud-forwarding model files · one part of Local AI"), with a native "Back to Harnesses" link (⌘[) and **Show all of Local AI**. The heading requests VoiceOver focus on arrival. `WorkspaceView`'s Local AI dispatcher (`WorkspaceView.swift:363-368`) gets a branch for the new case that renders only the model-files subsection (K2).

**In progress and done (DR15).** While a snapshot is being read, the action reads "Checking…", is disabled with its reason as tooltip and VoiceOver hint, and shows a small `ProgressView`; the previous readings stay visible. On completion no message appears: only the "Readings checked" caption updates. A failed read uses the states table, not a message.

**Command-R (DR17).** A user-initiated Refresh (⌘R or the Refresh action) while Harnesses or Local AI is on screen also re-reads the snapshot through its own call; the periodic refresh still never takes it (D4 unchanged, and its test that `refresh()` does not take the snapshot stays). Check Again gets no shortcut of its own.

**Narrow widths (DR18).** At the 840-point minimum window width the usage line wraps as one sentence (concatenated `Text`, not separate views), the endpoint caption wraps under its value, and the Local model servers heading row uses `ViewThatFits`, stacking Check Again below the caption before any label compresses.

### Guidance (R2)

Each harness with route settings gets a disclosure with:
- the publisher-documented way to point it at a local server (setting name and an example value), and how to remove it;
- for Ollama, its own launcher (`ollama launch <integration>`, observed in `ollama launch --help` on 0.40.16), noted as Ollama's feature, not AI Switch's.

Text only, copyable, with its source. What `ollama launch` changes on disk is **not yet verified** (environment for that run only, or settings files) and must be before the guidance describes it.

### Persistence and export

R1 readings are **ephemeral**: taken at each harness check, on Check Now, and when Harnesses or Local AI comes on screen, never in the periodic refresh (5 to 30 s, `AppModel.swift:598`) (D4); also on Check Again (DR5) and on a user-initiated ⌘R while either view is on screen (DR17). The read runs off the main actor, one at a time per snapshot kind: a request made during a read merges into one follow-up read, and a result applies only if newer than the one on screen (D17). DR17's read is requested by one user-refresh entry point that both ⌘R (`AISwitchApp.swift:36`) and the toolbar Refresh (`WorkspaceView.swift:89`) call, before `refresh(userInitiated:)`'s `refreshing` guard (`AppModel.swift:613`), so a refresh that overlaps a periodic one still reads (J6, K3); D20's queued follow-up does not request a second snapshot. "Comes on screen" includes a window becoming visible again: the occlusion observer (`AppModel.swift:384`) requests the snapshot when Harnesses or Local AI is the selected section. Appearance- and visibility-triggered reads honor `automaticMonitoring` like `refreshPermissionsOnAppearance` (`AppModel.swift:983`), so isolated test models never read the home folder (K5). They are not written to `harness-records.json`, `harness-reviewed.json`, or `harness-report.json`. Adding them to the report means a new `HarnessIntegrity` contract version (`docs/contracts/`), deferred until the readings prove stable.

The diagnostic export includes each harness's route **category** (publisher, local server, other host, none, Unknown) and each server's listening scope, but not hosts, ports, or model names.

### Shape

One file, `Sources/AISwitchCore/Harness/Routing.swift`, with one public entry point (D2):

```
RoutingSnapshot.read(catalogue: HarnessCatalogue, home: URL, sockets: SocketSource) -> RoutingSnapshot
        │
        ├── route reader (internal)      catalogue routeSettings ──► scheme/host/port or Unknown
        ├── socket source (protocol)     libproc in the app, injected records in tests
        ├── Ollama model reader (internal)  manifests ──► config blobs ──► remote_host
        └── classify(route, servers)     ──► one reading per harness
RoutingSnapshot { harnessRoutes: [harnessID: RouteReading], servers: [ServerReading], takenAt: Date }
```

Harnesses and Local AI render the same snapshot, so they never disagree. Each shows one "Readings checked *relative time*" caption (D16, DR8): Local AI's from routing's `takenAt`, Harnesses' from the older of the routing and accounts `takenAt` values, since Check Again refreshes routing alone (D18). Local AI's action is a servers-only **Check Again** that re-reads this snapshot alone: no harness integrity check and no network (DR5, supersedes D16's "same Check Now").

### Capabilities

- `harness.routing`, "Harness request routing", Observation, destination Harnesses.
- `local.servers`, "Local model servers", Observation, destination Local AI.
- `harness.routing.guidance`, "Point a harness at a local server", Guidance, destination Harnesses.

### Testing

- Route reader, through `RoutingSnapshot.read`: key-path extraction from JSON fixtures; user info, path, query and fragment stripped; a value without `://`, `[::1]`, and a LAN host; non-disclosure of sibling secrets (fixture with a token beside the base URL, asserting the token string appears nowhere in the snapshot or its description); unreadable and malformed files read Unknown.
- Classification table, each row, including the "not running" row, IPv6 loopback and LAN hosts; the "No redirect" caveat present whenever that reading is.
- `HarnessCatalogue.decode` rejects a route-setting path containing `..`.
- The snapshot is not taken by `refresh()`; the age caption follows `takenAt`.
- User and managed settings that differ produce two readings, managed first.
- Bounded reads: a symlink, a FIFO and an oversize file are refused.
- Socket scope from injected socket records (no live sockets in unit tests), with another-user and unreadable cases, a parent plus runner children where only the parent's sockets are reported (by `pbi_ppid`), two independent instances both reported, and an IPv4-only listener that doesn't satisfy an `[::1]` route.
- Ollama model reader against fixture manifests and blobs: local model, cloud model, missing blob, missing models directory, oversize blob, malformed digest, cap reached.
- Diagnostic export carries route categories and listening scope, and no host, port or model name.
- An opt-in live test like `CoreTests.testSnapshotSeesLiveCataloguedProcesses` that may skip.
- App, with an injected snapshot reader (eng re-run): overlapping requests produce exactly one follow-up read and an older result never replaces a newer one (D17); Harnesses' caption shows the older of the two `takenAt` values after a routing-only read (D18); Check Again reads routing without running a harness check or creating an `OnlineVerifier` (DR5); ⌘R with Harnesses or Local AI on screen reads even while a periodic refresh is running, and `refresh()` alone never reads (DR17, J6); a catalogued tool with readings but no copy, and the not-checked-yet state, both show the per-tool summary (J1, DR10); the new focus case maps to Local AI and requires Advanced (J8, DR14), and renders only the model-files subsection with Back and Show All (K2); the toolbar Refresh reads like ⌘R (K3); a window becoming visible with Harnesses or Local AI selected requests a read, and a model built with `automaticMonitoring: false` never reads (K5); a route naming the publisher's own endpoint reads "Requests may leave this Mac." and never "not *publisher*'s service" (D21, DR19).

## R3: routing control (not proposed for building)

Three options, for the owner's decision:

| Option | What it does | Fit | Recommendation |
| --- | --- | --- | --- |
| A. Launch for one run | Starts a harness with a base-URL variable set for that process only, pointed at a running local server | Contradicts "never runs a program it finds"; needs a verified-copy check first (the launcher in the 2026-11-09 design) | The safer control if any is wanted: nothing on disk changes, so nothing needs restoring |
| B. Edit settings | Writes the base URL into a harness settings file | Contradicts "never edits anything"; needs journaled before/after values and `RestorationDecision`-style restore, like Siri | Not recommended: the settings files hold secrets and other tools rewrite them |
| C. Serve from AI Switch | Exposes `NativeRuntime` on loopback as an Anthropic- or OpenAI-compatible API | Contradicts "no application server"; the runtime has 4096-token KV, 2048 maximum output tokens, and no tool calling (`NativeRuntime.swift:10–16, 93, 104`), while coding harnesses need tool calls and much longer context | Not now. Revisit only after a runtime gate shows tool calling and long context on the pinned models |

If A is chosen later, it should hand off to an existing local server rather than to C, launch only a copy that reads "Verified by publisher", and record each launch as an operation.

## Decisions this changes

A DECISIONS.md amendment, dated when the owner accepts it, covering:
- Harness checks may read **one catalogued base-URL key per settings file**, keeping scheme, host and port only. This is a narrow exception to "every other key is dropped unread" and to `env` being a secret container.
- Local model servers are observed (process, listening scope, cloud-forwarded models from their own files).
- The Privacy map and its baseline are unchanged in R1 (D1).
- R3 stays out of scope until a separate decision.

## Owner gates

1. Accept R1 and R2 as post-preview work (and the amendment above).
2. Settled by the eng review: Claude Code first (D5); Codex after its layout is sourced.
3. Settled for R1 by the eng review: Local AI only (D1). Privacy rows are a later decision.
4. Whether LM Studio and `mlx_lm.server` are recognized in R1, which needs evidence from a Mac running them.
5. R3: none, A, or a later runtime gate for C.
6. Before shipping R1: confirm Ollama's runner processes, their parents and sockets with a model loaded (D12), and source Claude Code's route key and managed settings path in `THIRD_PARTY_FACTS.md`.

## Evidence (21 Nov 2026, owner's Mac)

- `ollama` 0.40.16 at `/usr/local/bin/ollama`; `lsof` shows it listening on `127.0.0.1:11434` only.
- `ollama launch --help` lists 18 integrations, including `claude`, `codex`, `opencode`, `copilot`, `pi`, `qwen`, `cline`, `droid`, `hermes`, `openclaw`, `kimi`, and `vscode`.
- `~/.ollama/models/manifests/registry.ollama.ai/library/kimi-k2.6/cloud` has `"layers": null`; its config blob holds `remote_host` and `remote_model`. The local model `gemma3:4b` has no `remote_host`.
- `~/.claude/settings.json` sets no Anthropic base URL (checked by key name only; no values read).
- The Ollama desktop app's ChatGPT integration listed five models, all with `:cloud` names (owner's screenshot); whether each has a `remote_host` was not checked.

## Eng review, 21 Nov 2026 (/plan-eng-review)

Target: this spec, `docs/superpowers/specs/2026-11-21-local-inference-routing-design.md` (uncommitted draft on `brand-app`). The text above this heading is the plan as written before the review, except where an approved amendment below says otherwise.

### Scope record

Feature answers: D1 = A, defer the Privacy-map rows for local servers out of R1 (answered 21 Nov 2026). Structure: D2 = B, smaller arrangement: one `Harness/Routing.swift` with a public `RoutingSnapshot.read(catalogue:home:sockets:)`; the route reader, socket source and Ollama model reader stay internal, and the socket source is injected for tests (answered 21 Nov 2026). Accepted scope: R1 observation (harness routes, local servers with listening scope, Ollama cloud-forwarded models) shown in Harnesses and Local AI only, and R2 guidance; no Privacy rows, no R3. Pending remedies: F1 to F8.

Scope Challenge result: scope reduced per recommendation (Privacy rows deferred).

### Evidence gathered during the review

- libproc probe (scratch Swift, `PROC_PIDLISTFDS` + `PROC_PIDFDSOCKETINFO`): Ollama pid 2962 returned `fd 4 state 1 vflag 1 port 11434 v4 127.0.0.1` (state 1 = listening). launchd (pid 1, root) returned errno 1 at `PROC_PIDLISTFDS`. Same-user servers are readable; other users' read Unknown, as the spec says.
- `HarnessCatalogue.decode` validates a hand-built list of catalogue paths (`HarnessCatalogue.swift:60`).
- `AppModel.refreshInterval` is 5, 15 or 30 s (`AppModel.swift:598`); harness checks run at launch, every six hours and on Check Now (`AppModel.checkHarnesses`, `:1507`).
- `SettingsExtractor.extractTOML` is "Line-based, for the subset of TOML harness settings use; not a general TOML parser" (`SettingsExtractor.swift:102`).
- `ExtensionBaseline` bounds reads with `maxFileBytes` (`:196`) and follows links only up to `maxLinkDepth` within home (`:42`).

## Decision ledger

### F1: route and server paths join catalogue path validation
Finding: 1, INFORMATIONAL, confidence 9/10, `HarnessCatalogue.swift:60`, reviewer Claude. Quote: `let patterns = catalogue.oneOffRunnerRoots + catalogue.harnesses.flatMap { $0.installPlaces.map(\.pattern) + $0.extensionSources.map(\.path) }`. New `routeSettings` files and server model paths are not in this hand-built list, so an unsafe path (`..`, relative) would decode unchecked.
Plan baseline: spec adds `routeSettings` and a server list with no validation stated.
Runtime evidence: validation covers install places, runner roots and extension sources only (static read).
Comparison grid: | F1 | Current: unvalidated | A: add both path kinds to `patterns`, plus a decode test rejecting `..` | B: leave as is |
State: approved
Actual answer: A) Add to validation (D3, 21 Nov 2026)
Accepted scope: Route-setting files and server model paths join the `isSafePattern` list in `HarnessCatalogue.decode`; decode test rejects `..` in a route path.
History: none

### F2: when the routing snapshot is taken
Finding: 2, INFORMATIONAL, confidence 8/10, spec "Persistence and export" ("recomputed on each harness check and on Refresh") against `AppModel.swift:598` (`!onScreen ? 30 : advanced ? 15 : 5`). Taking it on Refresh walks every Ollama manifest and blob every 5 to 30 s.
Plan baseline: harness check and Refresh.
Runtime evidence: Refresh runs every 5/15/30 s; harness check at launch, 6 h, Check Now.
Comparison grid: | F2 | Current: check + every Refresh | A: harness check + Check Now + when Harnesses or Local AI appears | B: keep spec |
State: approved
Actual answer: A) Check + on view appear (D4, 21 Nov 2026)
Accepted scope: Snapshot at harness check, Check Now, and when Harnesses or Local AI appears; never in periodic refresh; test that refresh() does not take it.
History: none

### F3: Codex provider indirection and TOML
Finding: 3, INFORMATIONAL, confidence 6/10 (medium, verify), spec "Route settings in the harness catalogue" ("the key path of one base-URL setting ... a provider `base_url` in Codex's `~/.codex/config.toml`"). Codex is believed to select a provider by name and keep its URL in that provider's table, which one fixed key path can't express; the repo has only a line-based TOML subset (`SettingsExtractor.swift:102`). Unverified against Codex documentation.
Plan baseline: one key path per file, JSON or TOML.
Runtime evidence: unknown for Codex; TOML support is a line subset (static read).
Comparison grid: | F3 | Current: Claude Code and Codex in R1 | A: R1 ships Claude Code (JSON) only; Codex waits for a sourced key layout | B: add a selector-then-table entry shape and a TOML table reader now |
State: approved
Actual answer: A) Claude Code only in R1 (D5, 21 Nov 2026)
Accepted scope: R1 catalogues Claude Code only; Codex reads Not catalogued until its layout is sourced. Logged as decision 683756ce (ceiling: Codex not catalogued).
History: none

### F4: settings scope behind "No redirect in settings"
Finding: 4, INFORMATIONAL, confidence 6/10 (medium, verify), spec classification row "No redirect in settings | Every catalogued route setting was read and none is set". Claude Code also reads project `.claude/settings.json`, `.claude/settings.local.json` and a managed settings file; project files can't be enumerated, so a redirect there is invisible.
Plan baseline: caveat names shell profiles and launch variables only.
Runtime evidence: unverified on disk; based on Claude Code's documented settings hierarchy.
Comparison grid: | F4 | Current: caveat omits project/managed settings | A: caveat names project and local settings; managed settings file read when catalogued with a source | B: keep caveat |
State: approved
Actual answer: A) Name all blind spots (D6, 21 Nov 2026)
Accepted scope: Caveat names shell profiles, launch variables, project and local settings; managed settings file catalogued once sourced; test caveat presence.
History: none

### F5: local port configured but server not running
Finding: 5, INFORMATIONAL, confidence 8/10, spec table rows "Local server: *name* | ... the port matches a recognized local server that is listening" and "Local, unrecognized | ... or the port isn't listening". A harness set to `localhost:11434` while Ollama is quit reads "Local, unrecognized", which hides that it is Ollama's port and that requests will fail.
Plan baseline: two rows as quoted.
Runtime evidence: n/a (proposed behavior).
Comparison grid: | F5 | Current: not running reads unrecognized | A: add "Local server: *name* (not running)" when the port matches a recognized server's default and nothing listens | B: keep |
State: approved
Actual answer: A) Add a 'not running' reading (D7, 21 Nov 2026)
Accepted scope: New classification row and test.
History: none

### F6: bounded Ollama manifest and blob reads
Finding: 6, INFORMATIONAL, confidence 8/10, spec "Cloud-forwarded models" ("walks `~/.ollama/models/manifests/` and ... reads the config blob it names"). No size, count or link bound is stated; `ExtensionBaseline` already has them (`:196` `info.st_size <= Self.maxFileBytes`, `:42` link depth).
Plan baseline: unbounded walk and reads.
Runtime evidence: the owner's manifests are 2 files; blobs for configs are under 1 KB, model layers are GB (static read of `~/.ollama`).
Comparison grid: | F6 | Current: unbounded | A: reuse ExtensionBaseline's size and link limits, cap manifests (e.g. 500) with "list incomplete" past it, reject digests that aren't `sha256:` + 64 hex | B: keep |
State: approved
Actual answer: A) Reuse existing limits (D8, 21 Nov 2026)
Accepted scope: ExtensionBaseline size/link limits, 500-manifest cap with Model list incomplete, strict sha256 digest; tests for oversize, bad digest, cap.
History: none

### F7: Ollama runner subprocesses share the process name
Finding: 7, INFORMATIONAL, confidence 6/10 (medium, verify), spec "Local model servers" ("For each running process from the list, the reader asks libproc for its listening TCP sockets"). Ollama is believed to start `ollama runner` child processes listening on ephemeral loopback ports while a model is loaded; matching by process name would list them as extra servers. Not reproduced (no model loaded during the probe).
Plan baseline: every listening socket of every matching process.
Runtime evidence: one `ollama` process, one listening socket at probe time.
Comparison grid: | F7 | Current: all sockets of name-matched processes | A: report the socket on the catalogued default port per server, plus any other socket only from the oldest matching process; verify runner behavior with a loaded model before shipping | B: keep |
State: approved
Actual answer: A) Filter runners, verify first (D9, 21 Nov 2026)
Accepted scope: superseded by O2 (D12); the pre-ship loaded-model probe carries over.
History: D9 answered A (default-port socket else oldest process); reopened by outside voice O2 because oldest is not parenthood and the rule could drop an exposed second instance.

### F8: base URLs without a scheme
Finding: 8, INFORMATIONAL, confidence 8/10, spec "keeps the **scheme, host and port** only". Foundation parses `localhost:11434` as scheme `localhost` with no host, so a common hand-written value would classify as Unknown or wrong.
Plan baseline: parse as URL, keep scheme/host/port.
Runtime evidence: live `swift -e`: `URL(string: "localhost:11434")` gives scheme `localhost`, host nil. Confidence raised to 9/10.
Comparison grid: | F8 | Current: unhandled | A: a value without `://` reads Unknown with "Not a full URL"; tests cover it, IPv6 `[::1]`, user info, query | B: assume `http://` when missing |
State: approved
Actual answer: A) Read Unknown, say why (D10, 21 Nov 2026)
Accepted scope: Schemeless value reads Unknown (Not a full URL); tests for no scheme, [::1], user info, query, fragment.
History: none


### O1: positive readings carry the same blind spots
Finding: outside voice 1, High (Codex), reviewer Codex (gpt-6-astra). A found endpoint can still be overridden by project settings, and user plus managed settings have no stated precedence or conflict handling. Plan line: classification table, "Local server: *name*".
Plan baseline: the amended spec above (D1 to D10).
Runtime evidence: static read of the spec and cited code; not probed.
Comparison grid: | O1 | Current: as amended | A: label positive readings "Set in <file>" with the same caveat; when user and managed settings disagree show both, managed first, never one merged route | B: keep | C: investigate first | D: defer |
State: approved
Actual answer: A) Apply this change (D11, 21 Nov 2026)
Accepted scope: Set in <file> readings with caveat; user/managed disagreement shows both, managed first; tests for conflict and caveat.
History: none

### O2: D9 filter can hide an exposed listener; parenthood unproven
Finding: outside voice 2, High (Codex), reviewer Codex (gpt-6-astra). "Oldest matching process" is not parenthood, a second instance on another address would be dropped, and 127.0.0.1 does not imply [::1]. Supersedes the D9 rule if applied.
Plan baseline: the amended spec above (D1 to D10).
Runtime evidence: static read of the spec and cited code; not probed.
Comparison grid: | O2 | Current: as amended | A: report every listening socket of name-matched processes; collapse a socket only when its process's parent (`pbi_ppid` from `proc_bsdinfo`) is another matched process; match IPv4 and IPv6 separately | B: keep | C: investigate first | D: defer |
State: approved
Actual answer: A) Apply this change (D12, 21 Nov 2026)
Accepted scope: Supersedes D9: keep all listening sockets of matched processes; collapse only when pbi_ppid is a matched process; IPv4/IPv6 matched separately; tests for runners, two instances, address family.
History: none

### O3: model folder is not proven to belong to the running server
Finding: outside voice 3, High (Codex), reviewer Codex (gpt-6-astra). With no environment reads or server requests, `~/.ollama/models` may be stale after `OLLAMA_MODELS` changed.
Plan baseline: the amended spec above (D1 to D10).
Runtime evidence: static read of the spec and cited code; not probed.
Comparison grid: | O3 | Current: as amended | A: present "Cloud-forwarded models found in ~/.ollama/models", scoped to the folder, never as the running server's inventory | B: keep | C: investigate first | D: defer |
State: approved
Actual answer: A) Apply this change (D13, 21 Nov 2026)
Accepted scope: Folder-scoped label; custom-location Unknown rule removed; moved location noted as undetected.
History: none

### O4: "never read" overclaims for whole-object JSON parsing
Finding: outside voice 4, Medium (Codex), reviewer Codex (gpt-6-astra). `JSONSerialization` parses the whole object (SettingsExtractor.swift:14 pattern); the anti-goal says other keys are never touched.
Plan baseline: the amended spec above (D1 to D10).
Runtime evidence: static read of the spec and cited code; not probed.
Comparison grid: | O4 | Current: as amended | A: reword to bounded transient parsing, nothing but the one value retained, logged or shown; keep the sibling-token test as a non-disclosure test | B: keep | C: investigate first | D: defer |
State: approved
Actual answer: A) Apply this change (D14, 21 Nov 2026)
Accepted scope: Anti-goal and reader text reworded to transient parse with only the one value retained; test relabelled non-disclosure.
History: none

### O5: stat-then-read is not a byte ceiling
Finding: outside voice 5, Medium (Codex), reviewer Codex (gpt-6-astra). ExtensionBaseline checks size with stat then reads separately (:193-196).
Plan baseline: the amended spec above (D1 to D10).
Runtime evidence: static read of the spec and cited code; not probed.
Comparison grid: | O5 | Current: as amended | A: new reads open with `O_NOFOLLOW`, require a regular file by `fstat`, and read at most N bytes from that descriptor; walk budget counts directory entries, not only manifests | B: keep | C: investigate first | D: defer |
State: approved
Actual answer: A) Apply this change (D15, 21 Nov 2026)
Accepted scope: New reads: O_NOFOLLOW, fstat regular file, capped read from the descriptor, directory-entry walk budget; tests for symlink, FIFO, oversize. ExtensionBaseline unchanged.
History: none

### O6: stale readings are not visibly dated
Finding: outside voice 6, Medium (Codex), reviewer Codex (gpt-6-astra). D4 can leave a stopped server shown as listening while the view stays open.
Plan baseline: the amended spec above (D1 to D10).
Runtime evidence: static read of the spec and cited code; not probed.
Comparison grid: | O6 | Current: as amended | A: show "Checked <relative time>" with each snapshot and a Check Now in Local AI; D4 timing unchanged | B: keep | C: investigate first | D: defer |
State: approved
Actual answer: A) Apply this change (D16, 21 Nov 2026)
Accepted scope: Checked <relative time> captions in Harnesses and Local AI; Check Now in Local AI; D4 timing unchanged.
History: none

Approval readiness: PASS. Checked F1 (D3), F2 (D4), F3 (D5), F4 (D6), F5 (D7), F6 (D8, refined by D15), F7 (D9, superseded by D12), F8 (D10), O1 (D11), O2 (D12), O3 (D13), O4 (D14), O5 (D15), O6 (D16); scope D1, D2. Every accepted remedy cites its own answer.

### Design review, 21 Nov 2026 (/plan-design-review)

Outside voices: Codex (gpt-6-astra) and an independent Claude subagent; both flagged per-copy placement, Check Now scope, overclaiming labels, missing states and competing times. Decisions shared with the accounts spec carry the same numbers there.

| # | Decision | Answer |
| --- | --- | --- |
| DR3 | Placement | Per-tool summary under each tool heading, above copy rows |
| DR4 | Hierarchy | Endpoint, usage lines, details disclosure (accounts spec) |
| DR5 | Local AI check scope | Servers-only "Check Again"; no integrity check, no network (supersedes D16's "same Check Now") |
| DR6 | Endpoint label | "Endpoint in settings", plain sentence, visible "Actual request destination not verified" |
| DR7 | Model files placement | Separate "Cloud-forwarding model files" subsection, not under a server row; link from Harnesses |
| DR8 | Times | One "Readings checked" caption per section; Check Now help text |
| DR9 | Usage wording | Accounts spec only |
| DR10 | States | States table with set wording |
| DR11 | Account match | Accounts spec only |
| DR12 | Local AI components | `.title3` block after own runtime, EvidenceValue rows, network warning, named guidance disclosure |
| DR13 | Accessibility | Combined VoiceOver labels, symbol plus words, wrapping; VoiceOver and text-size owner pass |
| DR14 | Cross-section link | DESIGN.md focus target with Back link and VoiceOver heading focus (re-run, recommended option per owner instruction) |
| DR15 | In progress and done | "Checking…" disabled with ProgressView; readings stay; no success message (re-run) |
| DR16 | Unknown fetch time | "N% · fetch time unknown", never "used" or current (accounts; re-run) |
| DR17 | Command-R | User-initiated Refresh re-reads the snapshot when either view is on screen; periodic refresh never does (re-run) |
| DR18 | Narrow widths | Usage line wraps as one sentence; ViewThatFits on the Check Again row (re-run) |
| DR19 | Remote-host sentence | "Requests may leave this Mac." under a remote-host value, refining D21 (design re-check after the eng re-run) |
| DR20 | Differing-caches warning placement | Accounts spec only |

## Review body

### NOT in scope
- Privacy-map rows for local servers (D1): need reader IDs and a "not running is not a change" rule.
- Codex and other harnesses' route settings (D5): wait for sourced key layouts.
- LM Studio and `mlx_lm.server` recognition: need evidence from a Mac running them.
- Fixing `ExtensionBaseline`'s stat-then-read (O5 side note): separate change.
- R3 control (launch, settings edit, built-in server).

### What already exists
- `HarnessCatalogue.decode` / `isSafePattern`: reused for new paths (D3).
- libproc access in `ProcessProbe`: same API family for sockets; probe verified.
- `ExtensionBaseline` limits: the size and link limits carry over in spirit; the read itself is rebuilt with a descriptor-bounded read (D15) rather than copied.
- `SettingsExtractor`: deliberately not reused (opposite purpose).
- `AppModel.checkHarnesses`: the snapshot rides on it (D4).

### Failure modes
| Path | Realistic failure | Handling | Test | Visible? |
| --- | --- | --- | --- | --- |
| Route reader | settings file unreadable or malformed | Unknown | yes | yes |
| Route reader | value without scheme | Unknown, "Not a full URL" | yes | yes |
| Socket source | server owned by root | Unknown | yes (injected) | yes |
| Socket source | Ollama runners on random ports | collapsed by `pbi_ppid` | yes (injected) + live gate | n/a |
| Model reader | folder moved by `OLLAMA_MODELS` | folder-scoped label says so | label test | yes (caveat) |
| Model reader | symlink, FIFO, huge file | refused | yes | list marked incomplete |
| Snapshot | server state changes while view open | age caption + Check Again (DR5) | yes | yes |
| Snapshot | two reads overlap, older finishes last | one read at a time, newer-only apply (D17) | yes | n/a |
| Snapshot | ⌘R lands during a periodic refresh | read started before the refresh guard (J6) | yes | n/a |
No critical gaps.

### Worktree parallelization
| Step | Modules touched | Depends on |
| --- | --- | --- |
| T1 sources and amendment | docs/ | — |
| T2 core snapshot | Sources/AISwitchCore/Harness, Resources | T1 (keys) |
| T3 tests | Tests/AISwitchCoreTests | T2 interface |
| T4 app wiring | Sources/AISwitch | T2 interface |
| T5 live runner probe | none (scratch) | — |
Lane A: T1 → T2 → T3. Lane B: T5 (independent). After T2's interface lands: T4 beside T3. Conflict flag: none across lanes.

## Implementation Tasks
Synthesized from this review's findings. Each task derives from a specific finding above. Run with Claude Code or Codex; checkbox as you ship.

- [x] **T1 (P1, human: ~2h / CC: ~15min)** — docs — Source Claude Code's route key and managed settings path in THIRD_PARTY_FACTS.md; draft the DECISIONS amendment
  - Surfaced by: Scope — F3/F4, outside voice O1; owner gates 1 and 6
  - Files: docs/THIRD_PARTY_FACTS.md, docs/DECISIONS.md
  - Verify: each catalogued key cites a source
- [x] **T2 (P1, human: ~1d / CC: ~45min)** — core — Build `RoutingSnapshot` (route reader, socket source, Ollama model reader, classifier) with bounded reads and catalogue validation
  - Surfaced by: D2, F1, F5, F6, F8, O1 to O5
  - Files: Sources/AISwitchCore/Harness/Routing.swift, Sources/AISwitchCore/Resources/Harnesses.json, Sources/AISwitchCore/Harness/HarnessCatalogue.swift
  - Verify: `swift test --filter RoutingTests`
- [x] **T3 (P1, human: ~1d / CC: ~30min)** — tests — Routing tests per the test plan
  - Surfaced by: Test review gaps
  - Files: Tests/AISwitchCoreTests
  - Verify: `swift test`
- [x] **T4 (P2, human: ~1d / CC: ~40min)** — app — Snapshot timing, per-tool endpoint reading, Local model servers block and Check Again, states table, accessibility, "Readings checked" caption, export categories, capabilities
  - Surfaced by: F2 (D4), O6 (D16), export assertion, design review DR3, DR5 to DR8, DR10, DR12 to DR15, DR17, DR18; eng re-run J1, J6, J8, D17, D18, D21, K2, K3, K5; design re-check DR19
  - Files: Sources/AISwitch/AppModel.swift, Sources/AISwitch/HarnessViews.swift, Sources/AISwitch/WorkloadViews.swift, Sources/AISwitch/WorkspaceNavigation.swift, Sources/AISwitch/WorkspaceView.swift, Sources/AISwitch/AISwitchApp.swift, Sources/AISwitchCore/Capabilities.swift, Tests/AISwitchTests
  - Verify: `swift test`; packaged-app check of both views; VoiceOver and largest-text pass
- [x] **T5 (P1, human: ~1h / CC: ~10min)** — verification — Live probe with a loaded Ollama model: runner processes, parents, sockets
  - Surfaced by: F7 / O2 (D12)
  - Files: none
  - Verify: recorded in docs/VALIDATION.md
- [x] **T6 (P3, human: ~2h / CC: ~15min)** — core — Separate change: bounded read for ExtensionBaseline
  - Surfaced by: O5 side note
  - Files: Sources/AISwitchCore/Harness/ExtensionBaseline.swift
  - Verify: existing baseline tests plus FIFO/oversize cases
- [x] **T7 (P2, human: ~1h / CC: ~10min)** — app — Separate change, not post-preview: a ⌘R that arrives during a running refresh is remembered and its follow-up runs as user-initiated, skipping the 4 s staleness check
  - Surfaced by: eng re-run J9 (D20)
  - Files: Sources/AISwitch/AppModel.swift, Tests/AISwitchTests/AppModelTests.swift, CHANGELOG.md
  - Verify: `swift test --filter AppModelTests`

### Unresolved decisions
None in this review.

### Completion summary
- Step 0: Scope Challenge — scope reduced per recommendation (D1)
- Reality rows: 7/7 applicable rows emitted, 3 unverified premises (labelled in the spec)
- Architecture Review: 3 issues found (F1, F5, F7)
- Code Quality Review: 4 issues found (F3, F4, F6, F8)
- Test Review: diagram produced, 1 gap beyond the findings (export assertion)
- Performance Review: 1 issue found (F2)
- NOT in scope: written
- What already exists: written
- TODOS.md updates: 0 items proposed (no TODOS.md; deferrals tracked in IMPLEMENTATION_PLAN.md per project rules)
- Failure modes: 0 critical gaps flagged
- Unresolved decisions: 0 in this review
- Outside voice: Codex (gpt-6-astra), completed, 6 findings, all applied (D11 to D16)
- Parallelization: 2 lanes, 1 parallel / 1 sequential
- Lake Score: 3/8 (D3, D7, D8 picked a 10/10 option; D5 accepted a 7/10 scope cut, logged)

Suppressed findings: none.

## Eng review re-run, 21 Nov 2026 (/plan-eng-review)

Target: this spec and its sibling `2026-11-21-harness-accounts-design.md` as amended through DR18, plus their `docs/IMPLEMENTATION_PLAN.md` entries (uncommitted on `brand-app`; the committed PR #28 brand work is not in scope, per the owner's answer). Question numbers continue at D17 so they never collide with the D1 to D16 already cited in both specs. Records J1 onward belong to this re-run; shared records are kept here and the accounts spec points to them.

### Scope record (re-run)

Feature answers: none proposed. Structure: unchanged, resolved by the first review's answers (this spec's D2, the accounts spec's D1); the re-run adds `Sources/AISwitch/WorkspaceNavigation.swift` to the app task and no new type. Accepted scope: R1, R2, A1 and A2 as amended through DR18. Pending remedies at the start: J2, J3, J7, J9, all since resolved (D17 to D20); the outside voice added K1 and K4 (D21, D22). Scope Challenge result: scope accepted as-is.

### Findings (re-run)

1. J1, INFORMATIONAL, 9/10, `HarnessViews.swift:27` `guard let copies = byHarness[entry.id] else { return nil }` and `:103` `if let result = model.harness { copies(result) … } else { ContentUnavailableView …`. Groups exist only for harnesses with found copies, and nothing but "Not checked yet" shows before the first check. DR10 (approved) needs groups from the catalogue plus snapshots, shown before the first check. Required work for an approved decision: carried into T4 and accounts T6, no question.
2. J2, INFORMATIONAL, 8/10, this spec "Persistence and export" and DR5, DR17: five triggers start snapshot reads (harness check, Check Now, view appearance, ⌘R, Check Again) and nothing says what happens when they overlap. Accepted (D17).
3. J3, INFORMATIONAL, 8/10, "One time per meaning (DR8)" and "Shape" ("Local AI's action is a servers-only **Check Again** that re-reads this snapshot alone"): Harnesses shows one "Readings checked" caption over two snapshots (routing and accounts), and Check Again refreshes only routing, so the caption can't name one time. Accepted (D18).
4. J6, INFORMATIONAL, 9/10, `AppModel.swift:613` `guard !refreshing else { refreshQueued = true; return }` and `:642` `if stale || … { refresh() }`. A ⌘R pressed during a periodic refresh is queued without `userInitiated`, then dropped when the snapshot is under 4 s old. DR17's snapshot call must therefore run before that guard (for example from the ⌘R action, `AISwitchApp.swift:36`). Required work for DR17: carried into T4, no question. The same drop already loses ⌘R's helper-memory sample today (pre-existing; J9, accepted as a separate fix, D20).
5. J5, INFORMATIONAL, 9/10, factual corrections, no behavior change: accounts "Testing" still names the pre-DR11 caption "Active sign-in not verified"; this spec's failure-modes table still says "age caption + Check Now" after DR5 replaced it with Check Again.
6. J7, INFORMATIONAL, 7/10, accounts "Capabilities" lists `harness.accounts.refresh` (Guidance) while accounts "Guidance (A2)" says A2 shows nothing until owner gate 7. Accepted (D19, accounts spec).
7. J8, INFORMATIONAL, 9/10, `WorkspaceNavigation.swift:15` `case memory, processes, reclamation, aiSettings, settingsPane(SettingsPane), siri, permissions, keepAwake`. DR14 needs a new case (section Local AI, Advanced only) and the file is missing from T4. Prior learning applied: reveal-clears-own-origin (confidence 9/10, from 2026-11-03): capture the Back origin before the section change. Required work for DR14: carried into T4, no question.

### Reality rows (re-run)

- REALITY: premise-table pass 7 premises checked by static read (J1, J6, J8 quotes, `AISwitchApp.swift:36`, `DESIGN.md:89`, `AppModel.swift:1455` export shape); unverified=2 carried (Ollama runners, cache lifecycle) `docs/superpowers/specs/2026-11-21-local-inference-routing-design.md:271`
- REALITY: already-done pass no `Routing`, `Accounts` or `BoundedFile` on `origin/main` (`git log origin/main --since=2026-11-20`, origin/main at 17f2095) 17f2095
- REALITY: surface-check pass `ollama launch --help` verified in the first review; new `--filter` suites are proposals `docs/superpowers/specs/2026-11-21-local-inference-routing-design.md:199`
- REALITY: binding-decisions pass three active branch decisions honored; DR5 supersedes D16 by the owner's answer `docs/superpowers/specs/2026-11-21-local-inference-routing-design.md:452`
- REALITY: numbers pass 840 pt [measured: `DESIGN.md:89`], 5/15/30 s [measured: `AppModel.swift:598`], 4 s staleness [measured: `AppModel.swift:641`]; effort figures [estimated] `Sources/AISwitch/AppModel.swift:598`
- REALITY: deferred-asks pass no linked issue; the plan's own gate row is the record `docs/IMPLEMENTATION_PLAN.md:171`
- REALITY: pr-count pass default one PR per feature; `BoundedFile` lands with whichever feature builds first (stated in both parallelization tables) `docs/superpowers/specs/2026-11-21-harness-accounts-design.md:453`

## Decision ledger (re-run)

### J2: overlapping snapshot reads
Finding: 2, INFORMATIONAL, confidence 8/10, this spec "Persistence and export" (`never in the periodic refresh`), "Shape" (Check Again) and DR17; reviewer Claude.
Plan baseline: snapshot taken at harness check, Check Now and view appearance (D4), plus Check Again (DR5) and user-initiated ⌘R (DR17); overlap behavior unspecified.
Runtime evidence: `AppModel` already runs every blocking read in `Task.detached` (`AppModel.swift:621`, `:765`) and coalesces refreshes with `refreshQueued` (`:613`); no snapshot code exists yet. Off-main reading follows that project convention and is common work, not part of this choice.
Comparison grid:
| Choice | Current | A | B |
| --- | --- | --- | --- |
| J2 overlap rule | unspecified | one read at a time per snapshot kind; requests during a read merge into one follow-up read; a result applies only if newer than the shown one; tests | unspecified (builder decides) |
| Off-main reading | project convention | `Task.detached` (common work) | `Task.detached` (common work) |
| D4, DR5, DR17 timing | approved | unchanged | unchanged |
| J3 caption, J7 capability, J9 | pending | pending | pending |
Question D17:
D17 — Snapshot reads that overlap
Project/branch/task: brand-app, eng re-run of the routing and accounts specs after design decisions DR3 to DR18.
ELI10: After the design review, five things can start a fresh read of the routing and account files: the harness check, Check Now, opening Harnesses or Local AI, ⌘R, and Check Again. The specs never say what happens when two reads overlap. If the older one finishes last, the screen goes back to older facts: a server you just quit can show as listening again, and the "Readings checked" time jumps backwards.
Stakes if we pick wrong: the screen shows older readings than the newest check, with no sign that it does.
Recommendation: A because one read at a time per kind costs about 20 lines, matches the refresh queue AppModel already has, and gets a test.
Completeness: A=10/10, B=6/10
Pros / cons:
A) One read at a time (recommended)
  ✅ Readings never go backwards, whichever trigger fired last; a test with an injected reader pins it
  ✅ Reuses the queue-one-follow-up pattern `refresh()` already uses, so nothing new to learn
  ❌ A request made mid-read waits for the current read before its own starts (human ~3h / CC ~15min)
B) Leave it to the builder
  ✅ No spec change now; the builder fits it to whatever code they write
  ❌ No test pins ordering, so a later edit can bring back stale overwrites
  ❌ The failure is silent: the caption looks fresh while the reading is old
Net: a small tested ordering rule now versus a silent stale-screen bug later.
Header: Overlap rule
Options:
A) One read at a time (recommended)
Each snapshot kind (routing, accounts) reads off the main actor, one read at a time. A request made during a read merges into one follow-up read, and a result is applied only if it is newer than the one on screen. Tests: overlapping requests produce exactly one follow-up; an older result never replaces a newer one. Human ~3h / CC ~15min. Low risk; mirrors `refreshQueued`.
B) Leave to builder
The specs stay silent on overlap; the builder chooses. No effort now. Risk: an unpinned ordering that a later edit can break without any test failing.

State: approved
Actual answer: A) One read at a time (D17, 21 Nov 2026)
Accepted scope: Routing and accounts snapshots each read off the main actor, one read at a time per kind; a request during a read merges into one follow-up read; a result applies only if newer than the one on screen. Tests: overlapping requests produce exactly one follow-up; an older result never replaces a newer one.
History: none

### J3: one caption over two snapshots in Harnesses
Finding: 3, INFORMATIONAL, confidence 8/10, "One time per meaning (DR8)" ("Each section shows one "Readings checked *relative time*" caption") and "Shape" ("Local AI's action is a servers-only **Check Again** that re-reads this snapshot alone"); reviewer Claude.
Plan baseline: DR8 one caption per section; DR5 Check Again re-reads routing only; accounts snapshot taken with harness checks, Check Now, Harnesses appearing and ⌘R.
Runtime evidence: n/a (proposed behavior). After Check Again, routing's `takenAt` is newer than accounts' `takenAt`, and Harnesses shows readings from both under one caption.
Comparison grid:
| Choice | Current | A | B |
| --- | --- | --- | --- |
| J3 Harnesses caption time | undefined across two snapshots | the older of the two `takenAt` values; test | Check Again also re-reads accounts, so both share one time |
| DR8 one caption per section | approved | unchanged | unchanged |
| DR5 Check Again scope | approved: routing only, no integrity check, no network | unchanged | widened to accounts too (still no integrity check, no network) |
| DR17 ⌘R | approved | unchanged: reads the snapshots the visible section shows (Harnesses both, Local AI routing) | unchanged |
| J2 overlap rule | approved D17 | unchanged | unchanged |
| J7, J9 | pending | pending | pending |
Question D18:
D18 — Which time Harnesses' "Readings checked" caption shows
Project/branch/task: brand-app, eng re-run of the routing and accounts specs after design decisions DR3 to DR18.
ELI10: Harnesses shows two kinds of reading under one "Readings checked" time: where Claude Code points (routing) and its plan and usage (accounts). The Check Again button in Local AI refreshes only routing, so afterwards the two readings come from different moments, and one caption can't be true for both. If the caption shows the newer time, the usage figures look more recently read than they were.
Stakes if we pick wrong: Harnesses claims it read the account file more recently than it did.
Recommendation: A because showing the older time is never wrong, keeps DR5 and DR8 as the owner chose them, and is a one-line `min`.
Completeness: A=10/10, B=9/10
Pros / cons:
A) Show the older time (recommended)
  ✅ The caption never overstates freshness for either reading, after any mix of buttons
  ✅ DR5 stays servers-only and DR8 stays one caption, both as the owner chose them
  ❌ After Check Again, Harnesses' caption can read older than Local AI's for the same endpoint (human ~30min / CC ~5min)
B) Check Again reads accounts too
  ✅ Both readings always share one time, so the caption is exact
  ❌ Widens DR5: a Local AI button re-reads Claude Code's account file, which Local AI never shows
  ❌ Every Check Again also parses `~/.claude.json` (258 KB today, 8 MB cap) for nothing on screen
Net: an always-true conservative caption versus an exact one bought by widening a button the owner scoped.
Header: Caption time
Options:
A) Show the older time (recommended)
Harnesses' one "Readings checked" caption uses the older of the routing and accounts `takenAt` values; Local AI's caption uses routing's. DR5 and DR8 unchanged. Test: after a routing-only read, Harnesses' caption shows the accounts time. Human ~30min / CC ~5min. No new risk.
B) Check Again reads accounts too
Check Again re-reads both snapshots, so they share one `takenAt` and the caption is exact. Still no integrity check and no network. Widens DR5's scope. Human ~30min / CC ~5min. Cost: an account-file parse on every Check Again for readings Local AI doesn't show.

State: approved
Actual answer: A) Show the older time (D18, 21 Nov 2026)
Accepted scope: Harnesses' one "Readings checked" caption uses the older of the routing and accounts `takenAt` values; Local AI's caption uses routing's. DR5 and DR8 unchanged; ⌘R reads the snapshots the visible section shows (Harnesses both, Local AI routing). Test: after a routing-only read, Harnesses' caption shows the accounts time.
History: none

### J9: ⌘R during a periodic refresh is dropped (pre-existing)
Finding: 4 (second half), INFORMATIONAL, confidence 9/10, `AppModel.swift:613` `guard !refreshing else { refreshQueued = true; return }`, `:626` `if refreshQueued { refreshQueued = false; refreshIfNeeded() }` and `:641-642` `let stale = Date().timeIntervalSince(snapshot?.date ?? .distantPast) >= 4` / `if stale || (measuresHelperMemory && !helperMemoryShown) { refresh() }`; reviewer Claude. Shipped code, not part of either spec.
Plan baseline: neither spec covers it; DR17's own snapshot call is placed before the guard (J6, carried into T4), so the specs don't depend on this fix.
Runtime evidence: static read. A ⌘R that lands while a refresh is running sets only `refreshQueued`; the follow-up calls `refreshIfNeeded()`, which refreshes only if the snapshot is 4 s old or helper memory just came on screen. The ⌘R is usually dropped, and its helper-memory sample (`samplesHelperMemory(… userInitiated:)`) never happens, though the caption at `:603` says "Refresh samples again".
Comparison grid:
| Choice | Current | A | B |
| --- | --- | --- | --- |
| J9 queued ⌘R | dropped when the snapshot is under 4 s old; user intent lost | remembered: the follow-up runs as user-initiated, skipping the staleness check; AppModel test; separate small change, not tied to the post-preview specs | unchanged |
| J6 DR17 snapshot call before the guard | approved work for DR17 | unchanged | unchanged |
| D17, D18, D19 | approved | unchanged | unchanged |
Question D20:
D20 — ⌘R pressed during an automatic refresh is lost today
Project/branch/task: brand-app, eng re-run of the routing and accounts specs; this one is a bug in shipped code found while checking DR17.
ELI10: AI Switch refreshes on its own every 5 to 30 seconds. If you press ⌘R while one of those automatic refreshes is running, the app notes "do another" but forgets you asked. When the running one finishes, it checks whether its readings are at least 4 seconds old; they aren't, so your ⌘R does nothing. That also skips the helper-memory sample that only a manual refresh takes, even though the screen tells you "Refresh samples again".
Stakes if we pick wrong: a manual refresh silently does nothing about one time in several, and helper memory stays stale after you asked for it.
Recommendation: A because it's a real, current bug with a one-flag fix and a test, and keeping it separate means it can ship before the preview.
Completeness: A=10/10, B=3/10
Pros / cons:
A) Fix as a separate change (recommended)
  ✅ ⌘R always does what it says, including the helper-memory sample its caption promises
  ✅ Ships on its own, before the preview, without waiting for the post-preview routing work
  ❌ One more small change to review and record in CHANGELOG.md (human ~1h / CC ~10min)
B) Leave it
  ✅ No change to shipped refresh code, so nothing new to test or review now
  ❌ Manual refresh keeps silently doing nothing when it overlaps an automatic one
  ❌ The "Refresh samples again" caption stays untrue in that case
Net: a one-flag fix with a test versus a quiet, intermittent broken ⌘R.
Header: ⌘R bug
Options:
A) Fix as a separate change (recommended)
A user-initiated refresh that arrives during a running one is remembered; the follow-up runs as user-initiated and skips the 4 s staleness check. AppModel test: ⌘R during a refresh yields one user-initiated follow-up. Separate small change (not part of the post-preview specs), recorded in IMPLEMENTATION_PLAN.md and CHANGELOG.md when built. Human ~1h / CC ~10min. Low risk.
B) Leave it
No change. Manual refresh keeps being dropped when it overlaps an automatic refresh, and its helper-memory sample with it.

State: approved
Actual answer: A) Fix as a separate change (D20, 21 Nov 2026)
Accepted scope: A user-initiated refresh that arrives during a running one is remembered; the follow-up runs as user-initiated and skips the 4 s staleness check. AppModel test: ⌘R during a refresh yields one user-initiated follow-up. Separate small change, not part of the post-preview specs; recorded in IMPLEMENTATION_PLAN.md and CHANGELOG.md when built.
History: none

### Outside voice (re-run): Codex gpt-6-astra, completed, 5 findings

- K1, High: DR6's remote-host sentence says "not *publisher*'s service" for every non-loopback host, including an explicitly configured publisher endpoint; nothing in the catalogue identifies inference hosts (`HarnessCatalogue.swift:32` holds release sources). Verified by static read. Pending (D21).
- K2, Medium, carried forward as required work for DR14: `WorkspaceView.swift:363-368` renders a focused Local AI only for `.keepAwake` (`if model.focusedTarget == .keepAwake { … } else { fullInference }`); the new focus case needs its own branch showing only the model-files subsection, with Back and Show All. `WorkspaceView.swift` joins T4; tests cover subsection-only content, Back and Show All.
- K3, Medium, carried forward as required work for DR17 ("⌘R or the Refresh action"): the toolbar button calls `model.refresh(userInitiated: true)` on its own (`WorkspaceView.swift:89`). Both controls go through one user-refresh entry point that requests the snapshot before the `refreshing` guard; D20's queued follow-up does not request a second snapshot. Tests cover both controls.
- K4, Medium: accounts D11 (a missing field fails its group) and DR16 (a missing fetch time keeps the percentage with "fetch time unknown") conflict over the shared `fetchedAtMs`, and no precedence is set when unknown fetch time, a passed reset and differing caches coincide. Recorded in the accounts spec. Pending (D22).
- K5, Medium, carried forward as required work for D4 ("comes on screen") and for test isolation: the occlusion observer (`AppModel.swift:384-387`) refreshes only system readings, so a Harnesses or Local AI window coming back on screen also requests the snapshot through it; appearance-triggered reads follow `refreshPermissionsOnAppearance`'s `guard automaticMonitoring` (`AppModel.swift:983-985`), so `WorkspaceLayoutTests` (`:15`, `automaticMonitoring: false`) never read the real home folder. Tests: a visibility transition requests a read; an isolated model never reads.

Cross-model: Claude's re-run found state and ordering gaps (overlap, caption, dropped ⌘R, capability with no content); Codex found wiring gaps in code Claude had not opened (`WorkspaceView` focus dispatch and toolbar Refresh), a copy overclaim, and a rule conflict between two approved decisions. No overlap.

### K1: "not the publisher's service" for any remote host
Finding: outside voice K1, High, confidence 9/10, this spec "Endpoint wording (DR6)" ("a remote host gives "Points at *host*, not *publisher*'s service.""); classification row "Other host: *host* | Any non-loopback host"; reviewer Codex (gpt-6-astra), verified by Claude.
Plan baseline: DR6 approved sentence as quoted.
Runtime evidence: static read; no inference-host list exists in the catalogue (`HarnessCatalogue.swift:32`), so the classifier can't tell a publisher endpoint from any other host.
Comparison grid:
| Choice | Current | A | B | C | D |
| --- | --- | --- | --- | --- | --- |
| K1 remote-host sentence | "Points at *host*, not *publisher*'s service." | "Points at *host*." with no claim about whose service it is; test with an explicit publisher endpoint | unchanged | unchanged until a bounded check (one hour) of whether a sourced publisher-host list is worth adding; then ask again | unchanged; proposal left open |
| DR6 label, caption, other sentences | approved | unchanged | unchanged | unchanged | unchanged |
| K4 | pending | pending | pending | pending | pending |
Question D21:
D21 — "Not the publisher's service" for any remote host
Project/branch/task: brand-app, eng re-run outside voice on the routing spec's endpoint wording (DR6).
ELI10: When Claude Code's settings point at a host that isn't this Mac, the spec has AI Switch say "Points at that host, not Anthropic's service." But AI Switch has no list of Anthropic's own hosts, so if someone writes Anthropic's real address into the setting, the app would tell them it isn't Anthropic. That is a false statement in an app whose whole posture is "only say what you can prove."
Stakes if we pick wrong: AI Switch tells a person their tool isn't using the publisher when it is.
Recommendation: A because dropping the unprovable half keeps the reading true in every case, for one string and one test.
Note: options differ in kind, not coverage — no completeness score.
Pros / cons:
A) Apply this change (recommended)
  ✅ The sentence stays true for every host, including the publisher's own address typed by hand
  ✅ One string and one test; the label, caption and other sentences stay as DR6 set them
  ❌ A person loses the hint that a remote host is probably a third party (human ~15min / CC ~5min)
B) Keep this row's current value
  ✅ Keeps the stronger hint that a remote host usually means a third-party proxy
  ❌ False whenever the setting names the publisher's own endpoint, with nothing to catch it
C) Investigate before choosing
  ✅ Checks whether a sourced publisher-host list could make the stronger sentence true
  ❌ Adds a third-party fact to maintain in THIRD_PARTY_FACTS.md; one hour bounded, then asks again
D) Defer this proposed change only
  ✅ Leaves DR6 as approved and the proposal open for the build
  ❌ The overclaim stays in the spec the builder works from
Net: a slightly weaker hint that is always true versus a stronger one that can be false.
Header: Remote host copy
Options:
A) Apply this change (recommended)
The remote-host sentence becomes "Points at *host*." with no claim about whose service it is. Test: a setting naming the publisher's own endpoint never reads "not *publisher*'s service". DR6's label, visible caption and other sentences unchanged. Human ~15min / CC ~5min.
B) Keep this row's current value
Keep "Points at *host*, not *publisher*'s service." as DR6 set it. No effort. Risk: a false statement when the setting names the publisher.
C) Investigate before choosing
Spend at most one hour checking whether a sourced list of publisher inference hosts is worth adding; the sentence stays unchanged until a second answer. Approves no change.
D) Defer this proposed change only
Leave DR6 unchanged and this proposal open; no other choice changes.

State: approved
Actual answer: A) Apply this change (D21, 21 Nov 2026)
Accepted scope: The remote-host sentence becomes "Points at *host*." with no claim about whose service it is. Test: a setting naming the publisher's own endpoint never reads "not *publisher*'s service". DR6's label, visible caption and other sentences unchanged.
History: none

Approval readiness (re-run): PASS. Checked J2 (D17), J3 (D18), J7 (D19, accounts spec), J9 (D20), K1 (D21), K4 (D22, accounts spec); J1, J5, J6, J8, K2, K3 and K5 are required work or factual corrections under approved DR5, DR10, DR11, DR14, DR17 and D4, citing those answers. Every accepted remedy cites its own answer.

### Review body (re-run)

**Section 1, Architecture.**
- [INFORMATIONAL] (confidence: 9/10) `Sources/AISwitch/HarnessViews.swift:27` — J1, groups only from found copies; summaries hidden before the first check. Disposition: carried forward (DR10).
- [INFORMATIONAL] (confidence: 8/10) this spec "Persistence and export" — J2, overlapping snapshot reads. Disposition: accepted, D17.
- [INFORMATIONAL] (confidence: 8/10) this spec "Shape" — J3, one caption over two snapshots. Disposition: accepted, D18.
- [INFORMATIONAL] (confidence: 9/10) `Sources/AISwitch/AppModel.swift:613` — J6, DR17's read must start before the refresh guard. Disposition: carried forward (DR17); the pre-existing drop, J9, accepted as a separate fix, D20.

**Section 2, Code quality.**
- [INFORMATIONAL] (confidence: 9/10) `Sources/AISwitch/WorkspaceNavigation.swift:15` — J8, DR14 needs a new focus case. Disposition: carried forward (DR14).
- [INFORMATIONAL] (confidence: 7/10) accounts "Capabilities" — J7, Guidance capability with no content until gate 7. Disposition: accepted, D19.
- [INFORMATIONAL] (confidence: 9/10) accounts "Testing", this spec's failure-modes table — J5, stale caption and button names. Disposition: corrected (factual).

**Section 3, Tests.** Two gaps, both proof of approved behavior and carried forward: the app layer had no tests for DR5, DR10, DR14 and DR17 (now listed in this spec's "Testing"), and the accounts presentation states DR9, DR11 and DR16 had none (now in the accounts spec's "Testing"). Test plan artifact: `~/.gstack/projects/habitusnet-ai-tweak-switch/groot-brand-app-eng-review-test-plan-20261121-145500.md`.

```
App-layer paths added by the design review            Test (AISwitchTests, injected reader)
---------------------------------------------         -------------------------------------
view appears (Harnesses / Local AI) ─┐
window visible again (occlusion) ────┤                 K5: visibility requests a read; isolated model never reads
⌘R / toolbar Refresh (one entry) ────┼─► request ─►    K3, J6: both controls read, even mid periodic refresh
Check Again (Local AI) ──────────────┤   (D17 queue)   DR5: routing only, no harness check, no OnlineVerifier
harness check / Check Now ───────────┘       │         D17: one follow-up; older result never applied
                                             ▼
                            RoutingSnapshot / AccountSnapshot (off main)
                                             │
              ┌──────────────────────────────┼─────────────────────────┐
              ▼                              ▼                         ▼
   Harnesses per-tool summary       "Readings checked"         Local AI servers block
   J1: groups w/o copies, before    D18: older of two times    K2, J8: focus case renders
   first check                      (Harnesses), routing's     model files only, Back,
   DR19: "Requests may leave…"      (Local AI)                 Show All
periodic refresh() ── never reads ── test (D4, unchanged)
```

**Section 4, Performance.** No issues found. On-appear and visibility reads parse `~/.claude.json` (258 KB measured, 8 MB cap) and walk at most 500 manifests; D17's one-read-at-a-time rule bounds repeats from fast section switching [estimated: small, no measurement].

**Outside voice.** Codex gpt-6-astra completed with 5 findings: K1 accepted (D21), K4 accepted (D22, accounts spec), K2, K3 and K5 carried forward as required work.

**NOT in scope (re-run).** Unchanged from the first review, plus: a sourced list of publisher inference hosts (D21 drops the claim instead of adding the fact).

**What already exists (re-run).** `refreshQueued` coalescing (`AppModel.swift:613`) is the model for D17's queue; `refreshPermissionsOnAppearance`'s `automaticMonitoring` guard (`AppModel.swift:983`) is reused for appearance reads (K5); the occlusion observer (`AppModel.swift:384`) is extended, not duplicated (K5); `WorkspaceFocus` and the Local AI focus branch (`WorkspaceView.swift:363`) are extended (J8, K2).

**Failure modes (re-run).** The rows added to this spec's failure-modes table (overlap, ⌘R during refresh) are tested; no critical gaps.

**Worktree parallelization (re-run).** Lanes A and B as before; Lane C: T7 (`Sources/AISwitch/AppModel.swift`, independent and pre-preview). Conflict flag: T7 and T4 both touch `AppModel.refresh`; land T7 first, and T4's user-refresh entry point builds on it.

**Implementation tasks (re-run).** T4 is amended (files and sources above); T7 is new (D20); accounts T6 is amended. _No new tasks from Performance._

**Unresolved decisions (re-run).** None.

**Completion summary (re-run).**
- Step 0: Scope Challenge — scope accepted as-is (structure from the first review's D2 / accounts D1)
- Reality rows: 7/7 applicable rows emitted (PLAN_REALITY complete), 2 unverified premises
- Architecture Review: 4 issues found (J1, J2, J3, J6)
- Code Quality Review: 3 issues found (J5, J7, J8)
- Test Review: diagram produced, 2 gaps identified
- Performance Review: 0 issues found
- NOT in scope: written
- What already exists: written
- TODOS.md updates: 0 items proposed (no TODOS.md; J9 tracked as T7 and in IMPLEMENTATION_PLAN.md)
- Failure modes: 0 critical gaps flagged
- Unresolved decisions: 0 in this review
- Outside voice: Codex (gpt-6-astra), completed, 5 findings (K1 to K5)
- Parallelization: 3 lanes, 2 parallel / 1 sequential
- Lake Score: 4/4 (D17, D18, D19, D20 picked the 10/10 option; D21 and D22 differ in kind)

Suppressed findings: none.

## Design Review Completion Summary

Design re-check, 22 Nov 2026 (`/plan-design-review`), after the eng re-run's D21 and D22. Focus agreed with the owner: the endpoint wording and the coinciding usage states, with quick confirmation of the other passes. Mockups: none (the designer still has no OpenAI key; 0 of 3 saved). Outside voices: declined by the owner. One question per issue: DR19 and DR20.

```
  +====================================================================+
  |         DESIGN PLAN REVIEW — COMPLETION SUMMARY                    |
  +====================================================================+
  | System Audit         | DESIGN.md present (Operate surface); UI     |
  |                      | scope: Harnesses per-tool summary, Local AI |
  | Step 0               | 8/10; focus D21 wording, D22 coinciding     |
  |                      | states, missing state rows                  |
  | Pass 1  (Info Arch)  | 8/10 → 10/10 after fixes (DR19)             |
  | Pass 2  (States)     | 8/10 → 10/10 (DR16/D22 rows recorded)       |
  | Pass 3  (Journey)    | 9/10 → 9/10 (no mockups)                    |
  | Pass 4  (AI Slop)    | 9/10 → 9/10 (no hard rejections)            |
  | Pass 5  (Design Sys) | 10/10 → 10/10 (no new components)           |
  | Pass 6  (Responsive) | 8/10 → 9/10 after fixes (DR20; VoiceOver    |
  |                      | pass happens on the built app)              |
  | Pass 7  (Decisions)  | 2 resolved, 0 deferred                      |
  +--------------------------------------------------------------------+
  | NOT in scope         | written (3 items)                           |
  | What already exists  | written                                     |
  | TODOS.md updates     | 0 items proposed                            |
  | Approved Mockups     | 0 generated, 0 approved                     |
  | Decisions made       | 2 added to plan (DR19, DR20)                |
  | Decisions deferred   | 0                                           |
  | Overall design score | 8/10 → 9/10                                 |
  +====================================================================+
```

**NOT in scope (design):** a usage summary on Overview or in the menu bar (later, once readings prove stable); a Privacy row for "All interfaces" servers (routing D1); visual mockups (designer unavailable; the owner can run `design setup` and `/design-shotgun`).

**What already exists:** `EvidenceValue` rows, caption lines, semantic `.orange` with `exclamationmark.triangle`, combined VoiceOver labels (DR13), `DisclosureGroup`, `ViewThatFits` action rows (DESIGN.md).

**Implementation tasks:** routing T4 carries DR19; accounts T6 carries DR20. No new tasks.

**Earlier design runs:** first run 4/10 → 8/10 (DR3 to DR13); re-run 7/10 → 9/10 (DR14 to DR18).

### Unresolved Decisions
None.

## GSTACK REVIEW REPORT

| Review | Trigger | Why | Runs | Status | Findings |
|--------|---------|-----|------|--------|----------|
| CEO Review | `/plan-ceo-review` | Scope & strategy | 0 | — | — |
| Outside Review | Codex, default-on step of `/plan-eng-review` | Independent 2nd opinion | 2 | completed | re-run: 5 findings, D21 and D22 decided, 3 carried as required work; first run: 6 findings, all applied |
| Eng Review | `/plan-eng-review` | Architecture & tests (required) | 2 | issues_open | 9 issues, 0 critical gaps (eng re-run; all resolved, D17 to D22) |
| Design Review | `/plan-design-review` | UI/UX gaps | 3 | clean | score: 8/10 → 9/10, 2 decisions (re-check after the eng re-run; earlier runs 4 → 8 and 7 → 9) |
| DX Review | `/plan-devex-review` | Developer experience gaps | 0 | — | — |

- **OUTSIDE COVERAGE:** eng phase: codex (gpt-6-astra), completed on both eng runs. Design phase: this re-check skipped outside voices at the owner's choice; the first design run had Codex and a Claude subagent.
- **VERDICT:** Design Review CLEAR (PLAN). Eng Review ISSUES OPEN by its status rule (findings resolved, 0 unresolved, 0 critical gaps); eng review required.

NO UNRESOLVED DECISIONS
