# Changelog

User-facing changes by version. Evidence for each build is in [VALIDATION.md](docs/VALIDATION.md); accepted product decisions are in [DECISIONS.md](docs/DECISIONS.md).

## Unreleased

### Coding agents

- Use Local Server and a plan's endpoint step check again, right before replacing `~/.claude/settings.json`, that the server still listens and that no managed settings set the endpoint. Before, both were checked only before the change was recorded in History, so a server that stopped or managed settings that appeared while History saved were missed.
- Use Local Server and Restore Original refuse the change when the settings file's permissions or group changed while the new copy was being written. Before, the new copy took the permissions read at the start, so a `chmod` made meanwhile was undone.
- When the settings folder can't be flushed to disk after the file is replaced, the change is marked for review instead of done, since it might not survive a crash.
- The routing reading matches a saved endpoint by the address it names. A route to `127.0.0.2` read as running when the server listened only on `127.0.0.3`; and on macOS a 127 address other than 127.0.0.1 is reached only while it's assigned to an interface, so a route to `127.8.9.10` no longer reads as running because something listens on 127.0.0.1.
- Oversight keeps watching a file whose folder was moved aside and replaced; before, it kept showing Watching while edits in the new folder went unseen. Turning Oversee on or off no longer cancels a harness check that's already running.

### Plans and helpers

- When restoring Siri in a plan fails after the preference was written (its readback didn't match), the plan says the step may have changed its setting and names the step, instead of saying no write was made.

### Release tooling

- `docs/RELEASING.md` pushes the Homebrew tap before the merge that publishes the update feed, so `brew upgrade` can't replace a copy Sparkle already updated with an older version.

## 0.8.1 build 22 — 2026-12-01 (Technical Preview, notarized)

### Updates

- The Homebrew cask is no longer marked `auto_updates`. AI Switch updates itself only after you allow update checks, so with the mark `brew upgrade` skipped a copy that never updated itself unless you added `--greedy`. Now `brew upgrade --cask ai-switch` always offers the new version. If the app has already updated itself, Homebrew may install that same version once more, which changes nothing.

### Coding agents

- Use Local Server points Claude Code at the loopback address the server actually listens on. A server bound only to another 127.x address (such as `127.0.0.2`) was offered as `127.0.0.1`, where nothing listens; an IPv6-only server now gets `http://[::1]:<port>` instead of `localhost`. The check right before writing also looks for that address, not just the port.
- Use Local Server and Restore Original keep `~/.claude/settings.json`'s group, as they already kept its permissions. Before, the new copy took its folder's group, so a group that could read the file might lose access. When the group can't be kept, the change is refused and the file is left as it was.
- Use Local Server and a plan's endpoint step read the managed settings file again right before acting, so managed settings that appeared after the last reading still stop the change before anything is recorded.
- Restore Original says why when it can't read the setting (for example, the settings file became a symbolic link). It gives back the same value, not always the same bytes: escapes inside the edited setting may come back in plain form.
- Turning Oversee off for an agent also drops a re-read or harness check its last change had queued. Rewrites of `~/.claude.json` start a harness check only when its hooks or MCP servers changed, not for account state or history. A check that comes due while another check runs now runs after it instead of being dropped. A watched file's folder can be removed and made again, and the card's caption follows what is being watched.
- Use Local Server and Restore Original now make their last check that `~/.claude/settings.json` is unchanged after the new file has been written to disk, right before it replaces the old one. Before, the check came before that write finished, so if Claude Code saved the file during it, Claude Code's save could be overwritten. A much smaller window remains: the check's own read and the replacement.

### Plans and helpers

- A plan stops when History can't record a step's outcome, instead of reporting the step, and the plan, as finished.
- In a plan, a cancelled password prompt reads "You cancelled step n. Nothing after it ran." and a helper that changed reads as skipped, neither as a failure. After a restore whose result isn't confirmed, the sheet says the settings file was replaced and to review that step in History.
- While Show Profile Names… waits for the administrator password, plans don't run, an update doesn't install, and quitting waits for it.
- A report value with a line break stays on one line in the Markdown and PDF report.
- When an update is postponed because AI Switch is quitting, the message says it will be offered again at the next update check after AI Switch reopens.

### Release tooling

- `scripts/make-appcast.sh` no longer writes the published feed, `site/appcast.xml`, unsigned. With `--ed-signature` it refuses that file, by default or by name, and leaves it untouched; the release runbook signs and verifies a copy first.

## 0.8.0 build 21 — 2026-11-29 (Technical Preview, notarized)

Open evidence gates for these features are listed in [IMPLEMENTATION_PLAN.md](docs/IMPLEMENTATION_PLAN.md).

### Updates

- AI Switch can update itself. It checks for updates only after you allow it in Settings › Updates, and automatic checks are a separate choice, off by default. Every update asks before it installs, and an update waits while a Siri change, a model download or a generation is in progress. Check for Updates… is in the menu bar panel and in Settings. A build made without the update key says that updates are unavailable.
- The Homebrew cask is marked `auto_updates`, so `brew upgrade` leaves a copy that updated itself alone unless you add `--greedy`.

### Privacy

- The settings map now shows when a configuration profile restricts Dictation, on-device-only dictation, diagnostics sharing or Siri Suggestions in Spotlight. Only restrictions a profile forces are counted, and a value that can't be read shows as Unknown.
- Export Report… in Privacy (and Export AI Settings Report… in the File menu) saves the settings map as a Markdown or PDF file for an IT admin or a client. The report keeps every caveat and every Unknown reading, your confirmed answers with the macOS build they were given on, and what changed since your last review. It leaves out process details, prompts, account data and paths in your home folder. A preview shows exactly what will be saved, and nothing is uploaded.
- In Privacy › Device management, Show Profile Names… reads the installed configuration profiles' names, organizations and install dates once, with the administrator password, and shows which restrictions each one sets. The names stay in memory and are never saved or exported.

### Helpers and changes

- Advanced can ask macOS for the administrator password to quit an approved AI helper that macOS owns, one helper per request. Nothing is installed or kept, and the request is recorded in History. No helper is approved yet, so the button doesn't appear until each one has been checked.
- Plan Several Changes… (Overview and History) lets you choose a Siri preference change, endpoint changes and helper termination together, review them in the order they will run, and run them one at a time. Each step is checked again right before it runs and recorded in History on its own. The plan stops at the first step that fails or whose check changed, and afterwards offers to restore the changes that can be undone, newest first. The plan itself is not saved.

### Coding agents

- Harnesses can point Claude Code at a local model server that AI Switch sees running (Use Local Server…), and put the original setting back later (Restore Original). Only that one setting in `~/.claude/settings.json` changes; its old value is recorded first and the file is read back afterwards. Restore puts the original back only while the setting still holds what AI Switch wrote. AI Switch never starts Claude Code or a server.
- LM Studio and `mlx_lm.server` are recognized from their published documentation, labelled "from documentation, not yet checked on this Mac".

### Packaging

- The app no longer carries a leftover test resource (an 8 KB sample file that 0.7.0 included by mistake).
- Harnesses has a new Apps pane listing the coding agents found on this Mac and those that weren't. Turn on Oversee for an agent and AI Switch keeps its endpoint, cached usage and check status current while it's open, re-reading them when the agent's own settings files change. A card can also copy a documented command, such as Ollama's `ollama launch claude`, for you to run yourself. AI Switch never runs an agent or a command.

## 0.7.0 build 20 — 2026-11-28 (Technical Preview, notarized)

### Installing and updating

- AI Switch can also be installed with Homebrew, `brew install --cask habitusnet/tap/ai-switch`, and updated with `brew upgrade --cask ai-switch`. It's the same signed, notarized DMG as the download. `brew uninstall --zap --cask ai-switch` moves AI Switch's data folder to the Trash; it never deletes it outright.

### Name and publisher

- Finder's Get Info now shows who publishes AI Switch: "© 2026 Habitusnet Consulting AG. A toolman tool. Technical Preview."
- The Standard/Advanced tooltip now lists Harnesses among what Advanced adds.

### Coding-agent harnesses

- New Harnesses section (Advanced). It lists each coding agent found on this Mac (Claude Code, Codex, Gemini CLI, OpenCode, GitHub Copilot and eight more), with its place, version and likely install method. Each copy gets one level: Verified by publisher, Unchanged since first seen, Unverified, or Failed. Each finding comes with steps to fix it, and AI Switch never changes a harness itself.
- Copies that come first on the search path but have weaker evidence than another copy, versions that changed without a visible update, copies in unexpected places, and traces of one-off `npx`/`bunx` runs are each called out.
- A redacted baseline of skills, agents, commands, hooks and MCP entries shows what changed, what is installed twice, what shares a name with different content, and what a pattern rule found worth reading. Settings files keep only their hook and MCP entries, with secret values removed.
- Optional online checks (Settings › Coding agents, off by default) compare copies with npm and GitHub release records, and ask Apple about notarization. Every host is named before they turn on.
- New, changed and removed skills and agents stay listed until you choose Mark as Reviewed. The first check becomes the reviewed starting point, so it raises nothing on Overview.
- Overview shows one line when a harness needs attention, and the menu shows it when a check failed. A newly failed copy can post one notification.
- Each coding agent's group now starts with where its settings point it: "Endpoint in settings" says whether Claude Code's settings name no endpoint, a local model server, or another host ("Requests may leave this Mac."), with a reminder that the actual destination isn't verified and which settings AI Switch doesn't read. Only the scheme, host and port of that one setting are kept. A disclosure shows the documented setting for pointing Claude Code at a local server, and how to undo it.
- Claude Code's cached usage windows show as "5-hour window: 42% (meaning not confirmed) · resets Sat 15:30 · fetched by Claude Code 2 h ago", with a plan-details disclosure. The numbers come from Claude Code's own cache in `~/.claude.json`, never from a credential or the network; a window that has reset since reads "Window reset since Claude Code fetched this (was 87%)", and a usage cache from a different account than the cached profile carries an orange warning. Plan names read "Unrecognized value" until their meanings are sourced. Codex's plan reads "not readable" because Codex keeps it in its sign-in file.
- Local AI lists the local model servers that are listening (Ollama today), whether other devices on the network can reach them, and which of Ollama's model files forward to ollama.com. Check Again re-reads them; nothing is sent to the servers.
- ⌘R and the toolbar Refresh also re-read these readings when Harnesses or Local AI is shown. The diagnostic export includes their categories and states only, never hosts, ports, model names, plans or percentages.
- AI processes now also lists eight Apple Intelligence and Siri helpers seen on macOS 27.2.1, such as `modelcatalogd`, `privatecloudcomputed` and `siriappintentsd`. They are shown only; Reclaim never stops them.
- View › Back (⌘[) returns from a focused task. The shortcut used to sit on the in-page “Back to …” link, where it didn't fire on a Swiss German keyboard (US layouts weren't tested); as a menu item it also follows your keyboard layout (⌘Ö on Swiss German).
- The skills baseline now reads each file with one bounded read: a file swapped for a link or a named pipe after the folder walk checked it is refused instead of followed or waited on, and a settings file over 2 MiB is flagged and not copied, as before.
- AI Switch writes a `HarnessIntegrity/v1` report that SonoYa can read, and shows SonoYa's report as "SonoYa also checked this" when present. Each tool's own verdict stays its own.
- Harnesses now opens with a Copies | Skills & agents switch, with Last check and Check Now on the same line. Skills & agents is a map: Source → Plugin → Gives → When it acts, with a detail panel, filters (Needs attention, Worth reading, All), search, and a List that is the keyboard and VoiceOver path. Each node reads as a symbol plus a word (Worth reading, New or changed, Removed, Turned off, Unknown, or "No pattern matched"), never colour alone. Overview's Review Coding Agents opens the pane that owns the finding.
- "When it acts" says only what a documented source says. Codex skills read "When you or the model call it", or "When you call it" when implicit use is off; places the documentation doesn't cover read Unknown.
- The map shows which Claude Code plugins are turned on, read from the `enabledPlugins` booleans in `~/.claude/settings.json` and nothing else from that file. A plugin update reads as one change ("1.0 → 2.0", "content unchanged" when nothing differs) and Show changes keeps working across it. A reviewed baseline written by build 16 pairs updates only after you next choose Mark as Reviewed.
- Instruction files (`~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, `~/.config/opencode/AGENTS.md`) are now listed as items, are always read as in context, are left out of the same-name rule, and are not written to `harness-report.json`.
- Skills & agents opens on the first coding agent with something to look at. An agent whose items were all removed stays in the picker, so its removals can be read before Mark as Reviewed. The menu's failed-check line opens the Copies pane.
- When-it-acts reads more carefully: an item of a turned-off plugin reads "If turned on: …" even when it has a finding; Codex hooks read "On events, once you trust it"; leftover Codex custom prompts (removed in Codex 0.117.0) read Unknown; a YAML comment after a skill setting (`disable-model-invocation: true # manual only`) no longer hides it, and a setting that isn't `true` or `false` reads Unknown.
- The List offers Show changes for a changed item, as the map's detail panel does. Search also matches the hook, MCP server and source names shown on screen. A plugin update that only removed items no longer says "content unchanged". When nothing could be read, the Not read list still shows and the summary says so.
- The shared `harness-report.json` no longer mentions an instruction file that was removed, and a duplicate that included one is listed without it.
- The segment count for Skills & agents counts new, changed and removed items; Overview's line is unchanged and still counts changed items only.
- Skills & agents now says what each item does to a coding agent, as a row of chips with a symbol and a word: Findings ("1 rule: …" or "2 rules: …" for what a pattern matched), Power (runs commands, starts a program, or reaches the network), Change, Weight, Reach and Origin. The first notable one is the item's headline on the map and in the List. Power is read from the shape of the item (a hook, an MCP server's `command` or `url`, a script file) and says what it could do, not what it did; a turned-off server or a hook in a place that doesn't run still counts. A row for one hook or MCP server shows that entry's own Power and Reach.
- Change lists every signal that applies, such as "New since review · Plugin updated since review". "Changed without a plugin update" is not shown when the plugin was updated. "Unchanged since" gives the date the item last changed. With no reviewed state, or when the stored baseline can't be read, Change reads "Change unknown", never "Unchanged".
- Only values worth attention are coloured (a rule match, power, a change); Text only, Unchanged, Unknown and Your folder stay grey.
- Weight is an estimate of how much text an item adds, shown as "≈ 850 tok every session" or "≈ 3.1k tok on use" (characters ÷ 4). For Claude Code skills it follows the skills documentation: the description every session, the whole text when used, nothing every session when the model may not call it. A description spanning several lines, hooks, MCP servers and other agents' items read Unknown rather than 0.
- Each List row shows its effects as cells, and a Sort menu ranks the rows by one effect, flattening the outline (Unknown last; Origin starts A to Z). Choosing the same effect again reverses the order; Sort: Grouped returns to the outline.
- Harnesses shows one line per coding agent ("2 worth reading · 3 MCP servers · at least ≈ 4.2k tok every session"), with a "Skills & agents" link that opens that agent's map. In Advanced, Overview adds a "Coding agents" block with the same lines. The total says "at least" when any counted item is Unknown and leaves out turned-off plugins. The MCP server count counts servers, not files, and the line says "nothing changed" only when every item is known to be unchanged. The block stays on Overview while exposure changes are pending. Standard is unchanged.
- Nothing new is run, sent or stored: the figures come from text the baseline already captured, and they are not written to `harness-report.json`. Publisher signature files are not read or shown, because the capture reads text files only.
- New File menu: Save Harness Report…, Preview Diagnostic Export…, Save Conversation…, Import Model Folder…, each with its reason when unavailable. New About AI Switch panel with the version, build, a short summary and a link to the licences. Their position in the packaged app's menu bar has not been verified yet.

- In Advanced, memory for system-owned helpers is now measured when Advanced comes on screen and when you choose Refresh, instead of every 15 seconds. Each measurement runs `top`, which takes about 0.8 seconds of CPU. Between measurements the last value is kept for the same process, and the Memory heading says when helpers were last sampled. Refresh (⌘R or the toolbar button) pressed while an automatic refresh is running now runs as soon as that one finishes, including its helper-memory sample; before, it was dropped because the readings looked recent. Readings still refresh every 5 seconds in Standard, every 15 seconds in Advanced, and every 30 seconds with the window closed.
- With the window open, an automatic refresh whose readings haven't changed now redraws the window once instead of four times. Measured idle CPU with the window open in Standard fell from 2.1% to 0.9% of one core, and in Advanced from 1.2% to 0.5% (not counting the separate memory helper).
- When nothing is pending, Overview now says "Nothing needs your attention" instead of showing "Your next step" with a Review Privacy button. The map keeps a single link to Privacy.
- History now starts with what needs your review, then the records (or the empty state). The note on how restoring works follows the records, behind a disclosure in Standard, and Preview Diagnostic Export and Clear Resolved History move to the end.
- Stop, Clear Conversation, Save Conversation, Clear Resolved History, Unload Model, the preset controls, and the asset-folder Refresh now say why they are unavailable, in their tooltip and VoiceOver hint.
- Refresh (toolbar and ⌘R) no longer dims itself during every automatic refresh; a request made meanwhile is answered by that refresh.
- The menu's recovery line ("1 Siri change can be restored") opens History, and recovery counts no longer read "change(s)".
- Importing a model folder no longer fails because Finder or git added a `.DS_Store`, `.gitattributes`, or `.localized` file. Only those exact names are ignored, and only as ordinary files; any other unexpected file, including hidden ones, is still refused, and weights whose extension differs only in letter case (such as `.SafeTensors`) are refused instead of passing unchecked.
- Loading a downloaded model does less work before it starts: each file is checked with only the integrity hash it is pinned to, instead of computing two hashes over every byte. Stop now works while the files are being checked; before, it waited for the whole check (several hundred megabytes) to finish.
- The app now also includes the Apache-2.0 NOTICE files from swift-crypto and swift-asn1 and the licenses of the native code built into it from mlx-swift (MLX, MLX C, metal-cpp, fmt, and nlohmann/json). Packaging now stops if any of these is missing, or if the app executable is not Apple silicon (arm64) only.
- The permission check that runs every 30 seconds no longer redraws the window when nothing changed. Measured idle CPU with the window open in Standard fell from 1.12% to 0.88% of one core.
- Settings now says where its notification status comes from: "macOS reports: Allowed", with a note that System Settings can differ. On macOS 27.2.1, macOS told AI Switch notifications were allowed while Allow notifications was turned off in System Settings.
- The quit confirmation mentions Siri changes kept for recovery only when there are some; it used to say "0 Siri changes remain recorded".
- Keep Current now confirms in the message bar that the current Siri preference was kept, replacing the earlier readback message.
- Checking the coding agents no longer holds every file it hashes in memory until the check ends. At launch this peaked at about 2.3 GB on the qualification Mac. Verifying a downloaded model's files had the same pattern and is fixed too.
- Recovery history, the reviewed exposure baseline, and your confirmed answers are now written to a new file that is flushed all the way to the disk before it replaces the old one, so a sudden power loss is less likely to lose a just-recorded change. Nothing about what is stored changes.
- History now keeps a resolved entry for 30 days after its outcome was recorded, instead of 30 days after the change began, so a long-pending Siri change resolved today no longer disappears within the hour.
- On the reach map, a source AI Switch can't read is drawn with a dotted outline and a small question mark, and so is what it reaches. Before, Unknown reach looked exactly like Off.
- The Siri button reads "Change Siri Preference…" when the current value can't be read, instead of "Set Siri Preference On…", which implied Siri was Off. Its explanation is in plain language.

## 0.6.0 build 13 — 2026-10-31 (ad-hoc internal checkpoint)

- **Guided review** in Privacy walks you through the seven AI settings AI Switch can't read — notification, Mail and Safari summaries, Writing Tools, Image Playground and Genmoji, the Apple Intelligence Report, and the apps Siri can learn from — one setting per step, with where to look and, where the setting lives in System Settings, a button that opens it (Mail and Safari show their paths without a link). Answering records what you saw on this Mac; it changes no system setting. Done for Now is always available; Back and Skip wait only while an answer is being saved, and Back is unavailable on the first step. Return never answers for you, and Not sure removes a saved answer for that setting. Reopening the sheet during the same app run continues at the first step not yet visited this run — or the first step still without an answer once every step has been visited — which can differ from the step you closed on; nothing about the session is kept after you quit.
- A confirmed setting shows "You confirmed" with the date beside its reading, counts as confirmed in the Overview summary ("Observed: 2 On, 1 Off · 2 you confirmed · 5 need checking"), and leaves the review topics. An answer applies only on the macOS build where you gave it: after a macOS update the answers stay saved, those settings read Needs checking again, and Privacy says the answers expired. If an observed reading ever disagrees with a saved answer, the observed reading stays primary and the row says it differs from your answer.
- Your answers live in `confirmed-settings.json` next to the recovery journal, with the same owner-only protections. A file AI Switch can't read is reported and left untouched; answering again replaces only what couldn't be read. The diagnostic export preview now includes saved answers — the setting, your answer, when you answered, and the macOS build you answered on — never prompts, responses, paths, or the storage's user ID.

## 0.5.0 build 12 — 2026-10-30 (ad-hoc internal checkpoint)

- Packaged builds now require macOS 27.0 or later on Apple silicon to launch. Development and CI still compile with a macOS 14 floor; this is the launch requirement for preview artifacts, not a final qualification claim.
- `./scripts/smoke.sh`, `./build.sh`, and `./scripts/notarize.sh` answer `-h`/`--help` and reject unknown options. Before, `smoke.sh --help` started a full model run.
- An offline smoke run without prepared models names the `--download` command to run first instead of crashing.
- GitHub Actions runs `swift test` for pull requests on the `xcode-27` runner image.
- Readings that contain a malformed entry now show Unknown instead of quietly leaving the entry out. This covers the Apple Intelligence opt-in, Siri AI (Beta) enrollment, outside providers, apps hidden from Siri suggestions, and profile restrictions. A provider record that lists no features shows its features as Unknown.
- **Privacy** now lists every AI setting grouped by the System Settings pane where it changes, with the path as text and one link per pane. Each row says where its reading comes from (Observed, Set by a profile, Needs checking, or Unknown), and a disclosure names the preference or file behind it. Only the Apple Intelligence & Siri link is verified to open its pane; the others open System Settings, and the path names the pane. The Siri block keeps only its control, since its reading is in the map.
- **AI asset folders on disk** in Privacy: "28 folders · at least 9.55 GB measured · 6 can't be measured" (Finder-style decimal units), a folder list, and Refresh. Sizes are measured once per launch, the first time Privacy is shown; if the folders change afterwards, the sizes are marked as out of date.
- **Overview** adds a count line under the map summary, such as "Observed: 2 On, 1 Off · 7 need checking", and a link to the full list in Privacy. On a macOS version AI Switch hasn't been checked on, Overview and Privacy say so.
- When a newer AI Switch adds readings, What changed says how many aren't compared yet and names them; Mark as Reviewed includes them. Profile rows read "Restricts these features" with dashed chips and "Effect on macOS 27 isn't verified"; with nothing forced, the row reads "No forced restrictions found".
- Clicking a change or warning notification opens Overview with What changed first, even when the window was closed. It marks nothing as reviewed.
- The exposure map adds Dictation and the "Improve Siri & Dictation" status (shown as the raw number macOS stores, since its meaning isn't documented). It also lists seven AI settings that AI Switch can't read as **Needs checking**: notification, Mail and Safari summaries, Writing Tools, Image Playground and Genmoji, the Apple Intelligence Report, and the apps Siri can learn from. These rows are never compared or reported as changes.
- "Blocked by a configuration profile" is now "Restricted by a configuration profile"; a saved review with the old label is not reported as changed. The map also shows when a profile forces the AI asset download server elsewhere, and when RemoveMacAI's profile marker is present. AI Switch only reads these; it never installs, changes, or removes a profile.
- The map counts the AI asset folders on disk (`/System/Library/AssetsV2/com_apple_MobileAsset_UAF_*`) on every refresh, and a change in the count appears in What changed. Sizes come from ordinary file metadata, never from a private API. A folder that can't be walked has no size, so no total ever looks complete. Nothing on disk is changed.
- What changed and change notifications describe a move to or from Unknown as "could no longer be read" or "can now be read", never as On or Off. When a reading such as outside providers turns Unknown, its detail rows are not also listed as removed; when it can be read again, they are not listed as added. Notifications name up to two readings, then "and N more".
- Notifications wait until a reading has held for two refreshes (roughly 10 seconds to a minute), so a one-refresh blip never alerts, and a set of changes is announced at most once until you review. The Apple Intelligence warning follows the same rule; when it fires, the change notification leaves Apple Intelligence out.
- Each set of changes, and the Apple Intelligence warning for each macOS version, is tried once. If notifications are off or macOS refuses the post, the error shows once instead of on every refresh, and a change that held meanwhile isn't notified later; What changed still lists it until you review.
- In Standard, Overview keeps the reach map first: one line reads "7 settings AI Switch can't read · Check in Privacy" and adds "· 1 Unknown" when a reading fails. Privacy shows each reading once, gives Dictation its own Keyboard path and link, keeps Device Management in view when a profile restriction is forced or unreadable, and lists AI Switch's warning preference after the macOS settings. Pane links that can't open their pane directly read "Open System Settings for <pane>…". Rows from a profile say "Set by a profile" only when something was found.
- **Back** (⌘[) returns to where a task was opened from and undoes an automatic switch to Advanced; **Show all of <section>**, or choosing the selected section in the sidebar, shows the whole section. A shown task names itself under the section title.
- A disabled control always explains why in its tooltip and VoiceOver hint. Settings and Local AI print a blocking reason, such as active work, once instead of under each control; "Unload the current model first" is no longer printed while a model is loaded. History's **Open Settings…** stays available during recovery.
- "Download server set by a profile" reads Unknown, not None, when the AI asset folders can't be listed. A stored Boolean preference that holds a fraction such as 0.5 reads Unknown instead of On.
- Fixes from the build 12 code review: a forced RemoveMacAI marker whose value isn't a Boolean reads Unknown instead of None; Privacy's "None" rows for the download server and RemoveMacAI marker now show Changed like every other row; What changed keeps its place for the rest of an Overview visit when you switch perspective or use Back; clicking a notification opens the workspace even if no window or menu panel has appeared since launch; and a change set that build 11 already notified about is not notified again after quitting right after an upgrade.
- The review baseline moves to version 2: it records your user, the macOS build, and which readings it compared, so readings added by a newer AI Switch are not reported as changes on your Mac. Version 1 baselines still load and are rewritten only when you choose Mark as Reviewed. **Upgrade note:** build 11 can't read a version 2 baseline. If you return to build 11 after reviewing in a newer build, it reports a baseline problem until you choose Mark as Reviewed again.

## 0.4.0 build 11 — 2026-10-17 (notarized)

- The exposure map draws each AI source connected to what it reaches: solid for active reach, dashed for installed but inactive. The Apple Intelligence state reads "On · warning active" when the keep-off warning applies.
- Advanced Overview shows memory as a memory map: the AI helpers' share of this Mac, zoomed into the helpers that make it up, with merged copies and plain-language insights. The full process table moves under "All AI processes".
- The menu panel, Privacy, and History use the same symbols and connections; History is a timeline.
- System-owned helpers are measured (with `top`, about 0.45 s of CPU per sample) only while Advanced shows their memory, every 15 seconds; Standard and hidden windows never sample them.
- What changed stays in place after Mark as Reviewed for the rest of the visit.

## 0.4.0 builds 9–10 — 2026-10-15 (build 10 notarized)

- **Standard / Advanced perspectives.** Standard (default) shows Overview, Privacy, and History; Advanced adds Discover, Local AI, process detail, and helper reclamation.
- **What AI can reach:** a read-only exposure map of Apple Intelligence, Siri, Siri AI (Beta) enrollment, outside AI providers, Siri's installed reach, apps hidden from Siri suggestions, and features blocked by a configuration profile. Unknown stays Unknown.
- **What changed** compares readings with your last review until **Mark as Reviewed**.
- App icon.

Upgrading: the first launch records a baseline (`exposure-baseline.json`, next to the recovery journal); nothing is listed as changed until a later reading differs. Opening in Standard hides Discover and Local AI; choose Advanced to see them.

## 0.3.2 build 8 — 2026-10-15

- Workspace reorganised into five sections with an observed-state headline, readiness-driven Local AI actions, readable History, and message severity.

## 0.3.1 builds 6–7 — 2026-10-15 (build 6 notarized)

- Published as Habitusnet Consulting AG with the bundle identifier `ch.habitusnet.aiswitch`; Developer ID signing with the hardened runtime and no entitlements.
- Build 7 fixes the sidebar shifting under the window controls when a message appeared.

Upgrading: the first launch copies the warning preference, model library location, saved presets, and notification bookkeeping from `local.groot.ai-switch` without overwriting newer values. macOS treats the new identifier as a new app, so grant notification permission and Launch at Login again. Recovery history and model files are unaffected.

## 0.3.0 — 2026-10-14

- Owner alpha: durable recovery journal for Siri changes, helper reclamation, and model work; native workspace; Swift-native MLX text inference with download or import, validation, streaming, Stop, unload, and measured runs; the Prepare for Demanding Work journey with presets and qualified comparisons.
- Adds a distinct Cancelled operation outcome.

Upgrading: older builds may refuse history containing Cancelled. Keep the newer build for recovery rather than deleting history to make a downgrade work.

## Before 0.3.0

The original menu-bar utility (2026-10-13) and the 0.2.x hardening and polish passes; see [HARDENING.md](docs/HARDENING.md) and [POLISH.md](docs/POLISH.md).
