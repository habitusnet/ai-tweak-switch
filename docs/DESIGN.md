---
name: AI Switch
description: A native Mac workspace for understandable observations, explicit controls, and recovery.
spacing:
  workspace: "28px"
  section: "28px"
  block: "12px"
  row: "10px"
  map-group: "22px"
  status: "14px"
  menu: "18px"
rounded:
  prompt: "5px"
components:
  workspace-content:
    padding: "{spacing.workspace}"
  status-message:
    padding: "{spacing.status}"
  menu-summary:
    padding: "{spacing.menu}"
    width: "350px"
  prompt-editor:
    rounded: "{rounded.prompt}"
    height: "90px"
---

# Design System: AI Switch

## Overview

**Creative North Star: "Native Mac workbench"**

AI Switch is an Operate surface: a calm, readable place to understand this Mac, inspect evidence, act deliberately, and find recovery. The accepted visual system is the incumbent SwiftUI/AppKit implementation, using macOS system appearance, typography, controls, and navigation. The detailed workspace carries sustained work; the menu-bar companion provides compact status and access.

Plain summaries lead. Technical evidence, storage details, and recovery limits remain inspectable through progressive disclosure. Functional hierarchy comes from typography, spacing, native selection, and restrained separators. A replacement brand palette, decorative dashboard treatment, or image composition has not been approved.

This document records the implementation in `Sources/AISwitch/WorkspaceView.swift` and window configuration in `Sources/AISwitch/AISwitchApp.swift`, interpreted alongside the accepted direction in `PRODUCT.md`, `SHAPE.md`, and `DECISIONS.md`. It establishes visual guidance, not product qualification. The six section captures in `.impeccable/review/` are baseline UI evidence; they do not establish all appearance, accessibility, resizing, or runtime states.

**Key Characteristics:**
- Native system appearance and controls.
- Standard and Advanced perspectives over a six-section sidebar with a readable, scrolling detail area.
- Compact menu companion with status and quick access.
- Plain evidence, explicit outcomes, and reachable recovery.
- Deeper detail disclosed when needed.

The portable frontmatter serializes layout values with `px`; their native source is SwiftUI layout points, not physical display pixels. System font roles and semantic colors remain normative in native APIs and prose below: CSS values would lose their macOS appearance and accessibility behavior. The sidecar contains narrative only; no HTML preview, color ramp, or web breakpoint is claimed to represent these native controls.

## Colors

Use the user's system appearance and semantic SwiftUI styles. There is no fixed custom color palette or measured hex-color source of truth.

### Primary

- **System accent:** native `.borderedProminent` actions, native links, and selected navigation retain the system's accent behavior. Use prominence for the next meaningful action, such as loading a model, generating, or opening the workspace.

### Neutral

- **Primary text:** default foreground for titles, facts, and actions.
- **Secondary text:** `.foregroundStyle(.secondary)` for subtitles, labels, explanations, timestamps, evidence summaries, and captions. Essential information must remain readable.
- **System surfaces:** native window, sidebar, list, table, and `GroupBox` materials retain system appearance. The persistent message area uses `.background(.bar)`.
- **System separator:** native `Divider` and `.separator` on the prompt outline separate regions without a custom border palette.

Warnings use semantic `.orange` with a warning symbol and explicit text. Destructive actions use native `.destructive` roles in confirmations and removal controls. Do not infer a safe, private, enabled, or disabled state from color alone.

**The Honest State Rule.** Text names the observation and its limits; color never supplies evidence that the app does not have.

## Typography

Use the default macOS system font through SwiftUI semantic roles. No custom family, font-size scale, line-height, tracking, or web fallback stack is established. Let macOS determine the actual metrics.

### Hierarchy

- **Workspace heading:** `.largeTitle.weight(.semibold)`; one leading title for the selected section.
- **Block title:** `.title3.weight(.semibold)`; groups related readings or controls.
- **Row and summary title:** `.headline`; capability titles, operation titles, recovery notices, and the menu app title.
- **Body:** default text role and `.body` for prompt entry; explanations, values, and conversation text.
- **Callout:** `.callout`; supporting explanations, operation details, status messages, and menu state. `.callout.weight(.medium)` identifies menu feature names and the sidebar's Mac context; `.callout.weight(.semibold)` identifies conversation roles.
- **Caption:** `.caption`; sources, timestamps, storage/provenance facts, state qualifiers, and supporting limitations.
- **Diagnostic preview title:** `.title2.bold()`; native export sheet heading.
- **Numbers:** `.monospacedDigit()` stabilizes reading values, PIDs, and sampling settings without changing the surrounding font family.
- **Diagnostic JSON:** `.system(.body, design: .monospaced)`; the only explicitly monospaced text design in this surface.

**The Readable Evidence Rule.** Important qualifiers stay adjacent to the observation or action; captions are supporting detail, not a place to conceal a material consequence.

## Layout

The workspace uses `NavigationSplitView` with Overview, Discover, Privacy, Local AI, Harnesses, and History. The remembered perspective decides which appear: Standard shows Overview, Privacy, and History; Advanced shows all six. `⌘1` onward select the visible sections from the View menu; navigating to a hidden section switches to Advanced. Sidebar width is constrained to a minimum of 175 points, ideal of 195 points, and maximum of 240 points. The workspace minimum is 840 × 610 points; its default opening size is 1060 × 740 points.

The detail area scrolls vertically, aligns content to the leading edge, and caps its content frame at 920 points before outer padding. Use the frontmatter's workspace padding and section rhythm; shared blocks use its inner spacing. The heading separates its title and subtitle by 8 points. Label/value rows align on the first text baseline, keep at least 12 points between columns, and place values at the trailing edge.

The menu summary retains the frontmatter's 350-point width and 18-point inset. Its reading order is feature state and changes → resources/recovery/work → workspace destinations → utilities. Groups are separated by 12 points; feature rows use 10 points and related work/actions use 8 points. A divider separates observations from actions/resources, and another separates workspace destinations from Settings/Quit. Source names lead each compact row; state and reach icons share the supporting line. Long names wrap, and the icon strip reduces to a count before compressing state text. Open AI Switch is a full-width native prominent control; equal-width borderless destination buttons sit below it. Settings and Quit remain at the leading/trailing edges of a quieter utility row. Recovery precedes memory. Catalogs, conversation, generation settings, and long recovery detail belong in the workspace.

Compact menu states, readings, timestamps, and enabled action labels use semantic primary text for readability in both appearances. `MenuActionLabel` retains secondary text for disabled borderless controls. Memory-pressure warning color belongs to the symbol; the explicit pressure word remains primary. Native help describes destinations and the stopping prerequisite without adding custom interaction handlers. Compact and full source accessibility labels preserve Unknown and describe observed configuration rather than current activity. Each spoken source carries its material evidence limitation; installed capabilities do not prove use. These refinements keep the existing dimensions, typography, and native control styles.

General preferences also live in a native grouped `Settings` scene, opened with Command-Comma and the menu companion's Settings link. Its fixed 580 × 630-point content area scrolls vertically; it is intentionally a compact preferences window. Startup, warning delivery, model storage, and recovery information belong here; generation and keep-awake options remain contextual workload controls. Shared permission controls keep wording consistent with Privacy. Related action groups use `ViewThatFits` to switch from horizontal to vertical when their labels need room. Split action rows preserve their leading/trailing groups at wider widths and stack those groups before compressing labels.

Persistent status appears below the detail scroll area, separated by a native divider and using the status inset. Settings presents the same status component below its scrolling form, so action failures remain visible when the workspace is closed. Its message wraps vertically and remains selectable. Announcements originate only in AppModel, so displaying the message in two windows does not announce it twice. The process table uses native columns and scrolling; conversation and diagnostic content remain selectable. Discovery and History use locally denser list rhythms rather than decorative card grids.

Native resizing is the target. No web breakpoints, mobile layout, or completed resize validation is established here. Future resizing changes must preserve primary actions and readable text; verify long names, errors, and large values in the packaged app.

## Elevation & Depth

The app adds no custom shadows. Native window chrome, sidebar selection, control treatment, `GroupBox`, sheets, and confirmation dialogs provide platform depth. The status bar uses a system material; ordinary content stays flat and is grouped by space and separators. Do not introduce a custom shadow vocabulary to simulate native controls.

## Shapes

Use native control and container geometry. Rounded search fields use `.roundedBorder`; buttons use native styles; `GroupBox` and system dialogs retain their macOS shapes. The prompt editor alone has an explicit rounded separator outline using the frontmatter's prompt radius. That local outline is not a global card or button radius.

## Components

### Buttons

Use standard labeled macOS buttons, with `.borderedProminent` for the primary next action and ordinary buttons for supporting actions. Disable controls with `disabled(because:)`, which disables exactly when there is a reason and gives that reason as the tooltip and VoiceOver hint. A state that blocks every change on a surface (quitting, recovery storage, active work, a permission request) is also printed once on that surface; per-control preconditions stay in the tooltip and hint. Native hover, focus, pressed, and disabled treatments remain system-owned. Destructive confirmation text describes effects and actual recovery limits before execution.

### Navigation

A segmented **Standard | Advanced** picker sits in the sidebar's top safe-area inset and is mirrored in the View menu. The sidebar is a native selectable `List` of text-and-SF-Symbol `Label` rows. The section title and subtitle orient the detail area. The sidebar footer shows macOS context and explicitly identifies a read-only instance. Menu destinations open the same workspace and select the relevant section. Discover uses task-specific action labels and typed, ephemeral focus targets to show the selected task directly, including an already visible process list. Standard review topics reveal their relevant Privacy pane without requiring Advanced. A native “Back to …” link, mirrored by View › Back (⌘[, which macOS shows as ⌘Ö on Swiss German and other layouts without a bare “[” key), returns to where the task was opened from, undoing an automatic switch to Advanced; **Show all of <section>** shows the complete section, as does choosing the selected section in the sidebar. While a task is shown, the subtitle reads “<task> · one part of <section>”. Section changes, perspective changes, ordinary navigation, and a request to review changes clear task focus and the Back origin; a changed location resets the detail scroll identity without asynchronous programmatic scrolling. Perspective is part of that location. On a newly mounted location, the heading requests VoiceOver focus and names the task plus its parent section; ordinary reading samples and message changes do not recreate that heading. This uses SwiftUI accessibility focus for VoiceOver only, leaving keyboard tab order to native controls.

### Inputs and Fields

Discovery uses a rounded native search field. Model selection uses a native picker. Generation settings use steppers, sliders, and toggles with labels, bounds, and visible values. The body-font prompt editor uses the frontmatter's height and outline. Preserve explicit accessibility labels and values on Temperature and Top-p, and the `Prompt` accessibility label.

### Blocks and Evidence

The shared block is a leading-aligned vertical stack with a semibold block title and the frontmatter's block spacing. Label/value rows pair secondary labels with selectable values. `DisclosureGroup` contains evidence/impact and storage/model-trust detail; disclosure supplements the visible purpose and current state rather than hiding essential consequences. Native `ContentUnavailableView` handles empty history and search results; `ProgressView` communicates actual loading or download progress.

`EvidenceValue` owns reading rows in the workspace and Settings: leading secondary label, trailing selectable value, baseline alignment, and a native text accessibility representation containing both label and value. Static text can be coalesced, so meaningful names must stay in that representation. History titles wrap while their short operation-state labels keep intrinsic width. Discovery and History titles are semantic headings. The prompt has a visible label matching its accessibility name; Clear Conversation names its scope explicitly.

### Exposure Map and What Changed

Overview's map, "What AI can reach", draws each AI source joined to what it reaches, so a reading shows its impact instead of sitting in a list. Its heading carries the observation time (spoken as part of the heading) and one trailing link-style **Open Apple Intelligence & Siri Settings…**, because macOS 27 has a single AI settings pane. A `.title3` summary sentence follows, built only from the readings below it (for example "Apple Intelligence is on. Siri is on, with actions for 8 areas. ChatGPT is installed but not enabled."), with a wrapping legend when any reach is Off/not enabled or Unknown. The legend says “On / enabled”, “Off / not enabled”, and “Unknown”, with a visible qualifier that connections show installed capabilities and observed settings, not current requests. Advanced adds a `.callout` count line for a pinned list of On/Off settings in exclusive buckets with empty ones left out ("Observed: 2 On, 1 Off · 7 need checking · 1 Unknown"; VoiceOver hears "2 observed On, …"). Lists, statuses, and profile keys are not counted. Standard instead shows one `.callout` line, "7 settings AI Switch can't read · Check in Privacy", which adds "· 1 Unknown" only when a counted reader fails; the topics themselves are in Privacy, and the count describes the app's limits, not discovered faults. When the running macOS minor version is not in `verifiedVersions`, a caption reads "Readings not checked for macOS 27.1". A link-style **See all AI settings in Privacy** follows, except in Standard when the "Check in Privacy" line is shown, so the map carries one route to Privacy.

Three groups follow: Apple features, Outside AI providers, and What Siri can reach. Each has a `.headline` title and its caption caveat below it. A **source node** is a 34-point circle with an SF Symbol (Apple Intelligence `sparkles`, Siri `waveform`, a provider `bubble.left.and.bubble.right`, a configuration profile `lock.shield`), the source's name in semibold, and its state below; the state text carries the warning too ("On · warning active"), so it never rests on the symbol alone. On fills the circle with a light accent tint, the keep-off warning uses orange and a warning symbol, Off uses a dashed secondary outline, and Unknown a dotted one with a small `questionmark.circle.fill` badge, so Unknown is told apart from Off by shape as well as by its words. A **connector** (a short line and chevron) joins the node to **reach chips**: capsules with a symbol and a name (Messages, Photos, Writing Tools…) that wrap across lines. Reach from a source observed On or enabled is solid: an accent symbol and primary text on a light accent fill. Each chip's tooltip says what the reach means (an installed Siri action extension, or a feature a provider lists) and that it does not prove use. The row's VoiceOver label speaks that caveat once (Siri: "Installed does not mean Siri has used it.") rather than per chip. Reach from a source that is Off or not enabled uses a dashed relationship; reach from an Unknown source uses a dotted relationship and each chip carries the same badge, matching the legend's Unknown chip. Essential chip labels remain primary. This describes configuration, not current activity. Apple Intelligence also states that writing and image settings need separate review. Full and compact spoken source labels carry their source limitation, including undocumented-preference and potentially lagging system-snapshot evidence. A configuration profile's node reads "Restricts these features", with "Effect on macOS 27 isn't verified" as a caption; what it restricts are dashed secondary chips with `nosign`, never struck through. With nothing forced, the row reads "No forced restrictions found" (the stored value stays "None"), never "unrestricted". A forced download server and RemoveMacAI's marker appear as rows only when present. Readings with nothing to draw (Siri AI (Beta), profile blocks when there are none, hidden apps when there are none) are label/value rows aligned under the node's text. Words always state the state, and the tone only reinforces it. A "Changed" tag, an accent dot beside a semibold primary caption, marks a node or chip set that differs from the last review.

When changes are pending, What changed leads Overview and owns the next step: the comparison context comes first, then the changes grouped under their map section titles with provider detail nested, each as a label with a secondary detail ("New: …", "No longer observed (was …)", or before and after joined by an `arrow.right` symbol). A list change (features, Siri actions, providers, profile blocks, hidden apps) shows only its delta, as reach chips: `plus` chips for what was added and struck `minus` chips for what was removed. Unknown on either side keeps the plain wording. A callout line says that limiting happens in System Settings and that marking as reviewed changes no settings. **Mark as Reviewed** follows, prominent only when reviewing is the next step (a pending recovery keeps the lead), with the settings button beside it. Otherwise the map leads and What changed follows with "No changes since your last review", "Baseline recorded", or "Reviewed just now" (without the repeated date). When a newer AI Switch adds readings, an `info.circle` line replaces the checkmark ("4 new readings aren't compared yet. Marking as reviewed includes them in future comparisons; no settings change."), with a **Show them** disclosure and Mark as Reviewed; with a real diff the line follows the diff. After the review: "Reviewed just now. 4 readings included in future comparisons." A move to or from Unknown reads "Could no longer be read (was …)" or "Can now be read: …", never On or Off. Accessibility labels read "changed from Off to On", count the changes, name each change's group, and add "changed since your last review" to tagged rows.

Once What changed has led during a visit to Overview, it keeps its place until the user leaves, so Mark as Reviewed does not move the confirmation below the map. Motion here is state feedback only. The map's Changed tags and changing values fade over 0.25 s (0.15 s with Reduce Motion, opacity only). The change list grows and settles with a 0.3 s smooth animation and switches instantly under Reduce Motion. The checkmark bounces once when a review has just settled the list, and never on later visits or under Reduce Motion.

### Guided Review

Privacy places the guided-review entry between the settings map and the asset folders, and never inside a focused-pane drill-in. The entry pairs a `.title3` heading ("Review settings AI Switch can't read") with a `.callout` summary ("1 of 7 settings confirmed · 6 still need checking") and a secondary explanation that answers stay on this Mac, change no system settings, and need checking again after a macOS update. An `exclamationmark.circle` callout names expired answers by their latest answer date; a plain callout counts saved answers that conflict with observed readings, which stay primary; storage problems and disabled reasons appear as callouts beside the control. The button reads "Start Guided Review…", or "Review Saved Answers…" when nothing remains to check, and carries the disabled reason as tooltip and VoiceOver hint.

The sheet is a fixed 680 × 600-point scrolling step view over the seven manual-check settings in stable map order. Each step leads with the setting name as a `.title2.bold()` header and "N of 7" in monospaced digits, then the one-line look-for instruction, the current state as an `EvidenceValue` with its provenance detail (observed, confirmed, expired, unreadable build, or conflict; an observed reading always stays primary), and the pane path as a caption; when the setting lives in System Settings, a link-style open button follows that never advances the step or dismisses the sheet, while Mail and Safari settings show their app Settings paths without a link. Answer buttons use the reader's own labels — On/Off, or Yes/No for App Access — beside Not sure; Back and Skip lead the lower action row and Done for Now trails. Long text wraps, and the adaptive action groups stack when the available width runs out before labels compress.

A saved answer publishes only after its write finishes; while a save runs, the answer, Back, and Skip controls disable with "Wait for the answer to finish saving." Session and visited state are ephemeral to the app run: Done for Now retains the session so reopening resumes at the first unvisited step (or the first unresolved step once every step was visited), and quitting discards it. The step heading takes VoiceOver focus when the sheet appears and when the step changes; step changes animate opacity only, 0.25 s easing out and 0.15 s under Reduce Motion. Escape and the accessibility escape action mean Done for Now, and Return never answers. Each saved answer announces exactly once, even when its message text repeats.

### Memory Map (Advanced Overview)

Advanced Overview shows memory as relationships rather than lone numbers. A `.title3` sentence leads with the AI helpers' share: how many there are, their combined footprint, and its percentage of this Mac's memory and of the memory in use. A bar labelled "This Mac · <physical memory>" splits memory into Apple Intelligence helpers (teal), Siri helpers (indigo), AI Switch (grey), other apps and macOS (light secondary), and memory not in use (dashed outline). A soft teal wedge widens the AI slice into a full-width bar labelled "AI helpers, enlarged", made of one segment per helper; segments wide enough carry the helper's name (dark text on teal, white on indigo, each at least 5:1; neighbouring teal segments alternate full and 75% opacity), and copies of one helper are merged with a ×N count. A legend with matching dots and values follows. Below it are insight lines, each with a secondary SF Symbol: the largest helper (`chart.bar`), helpers running as several copies (`square.stack.3d.up`), memory held by reclaimable helpers with the restart caveat (`power`), unmeasured helpers (`questionmark.circle`), and the pressure reading in plain words (a `gauge.with.dots.needle` symbol, orange when elevated or critical). "By helper" lists the six largest with their feature symbol, name and count, a "Reclaimable" mark where eligible, a proportional bar, and the size; **Show All** reveals the rest. The full process table sits under the "All AI processes" disclosure. Values are formatted with the system memory byte style. Every value is a sampled footprint: insight wording states what was measured, never a saving or a cause.

### Relations Across Surfaces

The map's source-and-reach vocabulary is shared through `ReachSource`, so every surface draws a source the same way.
- **Menu panel:** one `MiniReachRow` per source. Each row has a 24-point node, the name and state, a short solid or dashed connector, and up to seven reach symbols, falling back to four and then to a count with its unit ("5 features", "8 areas") when the name needs room; inactive symbols use full secondary, never a fainter tint, (`ViewThatFits`; long names truncate), with +N for the rest and the full list in the tooltip and VoiceOver label. In Advanced, a thin memory bar shows this Mac's memory with the AI helpers' share and the pressure.
- **Privacy:** an `info.circle` notice comes first on an unverified macOS version ("macOS 27.1 hasn't been checked with AI Switch; some readings may be incomplete."), and can't be dismissed. Advanced shows the aggregate count line, then every pane expanded: Apple Intelligence & Siri, Screen Time, Keyboard, Notifications, Analytics & Improvements, Privacy & Security, Mail, Safari, and Device Management. Standard shows "7 settings AI Switch can't read" above six review topics (writing and images, notification summaries, Mail summaries, Safari summaries, Siri app learning, the AI activity report). Each topic has an SF Symbol, a plain purpose, and a route to its Privacy guidance, and the block becomes build 13's guided-review entry. Standard then shows the Apple Intelligence & Siri group (source-to-feature relationships, then a Dictation row with its own "System Settings › Keyboard › Dictation" path and link), Device Management when a restriction is forced or unreadable, and **More AI settings on this Mac** for the other panes. Each reading appears once. Pane headings have a familiar symbol, their path as a caption, and one link: the verified Apple Intelligence & Siri pane opens directly; other system panes read "Open System Settings for <pane>…"; Mail and Safari have no link. Rows follow 8A: short label/value pairs on one baseline, longer lists beneath the label, provenance with each reading ("Set by a profile" only for a positive profile reading), and raw sources in **Where these readings come from**. **AI Switch warnings**, an app preference, follows the pane groups. "AI asset folders on disk" follows: "28 folders · at least 9.55 GB measured · 6 can't be measured" (`ByteCountFormatter` file style, as Finder shows), the caption "Presence on disk doesn't show whether a feature is on or in use.", a **Show folders** disclosure, and **Refresh**; sizes from an earlier folder list read "Sizes from 14:02 · folders changed since; Refresh to measure". The Siri block keeps only its control, since its reading is in the map. AI Switch data is a list of flows: the item, an arrow, then where it goes and for how long.
- **History:** History is a timeline. A 28-point marker with a symbol per kind of change (Siri `waveform`, reclamation `power`, download `arrow.down.circle`, load `cpu`, generation `text.bubble`) sits on a rail joining the entries; it turns orange when recovery is pending and red on failure. Siri changes show their original and requested states as chips joined by an arrow.

### Harnesses

The Harnesses section (Advanced) opens with a segmented switch, **Copies | Skills & agents**, each segment carrying a count of what needs attention there ("Copies (n)", "Skills & agents (n)", with no count at zero). On the same line, right-aligned, sit "Last check *time*" and Check Now; they stack when the line is too narrow. The chosen pane is remembered for the session only. Overview's "Review Coding Agents" opens the pane that owns the finding: failed or shadowed copies open Copies, newly worth reading or changed items open Skills & agents. The panes read as follows.

- **Copies.** One group per catalogued harness, in catalogue order, with the copies in search-path order. Each row shows:
  - the place label (monospaced);
  - the evidence level, as label plus symbol;
  - the version, the inferred install method, and whether it comes first on the search path;
  - the evidence sentences, any finding, and a "How to fix" disclosure.

  The level labels are exactly "Verified by publisher", "Unchanged since first seen", "Unverified" and "Failed". Only Failed uses red. A peer tool's result appears as "SonoYa also checked this: …" and never changes the row's level.
  Under each tool's heading and above its copy rows sits a per-tool summary read from one settings or state file per tool, never per copy (routing and accounts specs, DR3, DR4): "Endpoint in settings" with its value, one plain sentence ("*Tool* likely uses *publisher*'s service.", "Points at *server* on this Mac.", or "Requests may leave this Mac."), and a visible caption "Actual request destination not verified · Set in *file*", then a caption naming what isn't read (project and local settings, shell profiles, launch variables), and a "Point at a local server…" disclosure with copyable, sourced text. Then one usage line per cached window ("5-hour window: 42% (meaning not confirmed) · resets Sat 15:30 · fetched by Claude Code 2 h ago"; "used" replaces "(meaning not confirmed)" only after the owner's cache lifecycle check), a "May be from another sign-in" caption or, when the two caches differ, one orange `exclamationmark.triangle` line in its place, and a "Plan and account details" disclosure. A passed reset reads "Window reset since *tool* fetched this (was *N*%)"; a missing fetch time reads "*N*% · fetch time unknown". A tool with readings but no copy keeps its group with "No installed copy found"; before the first check the summaries show with "Copies not checked yet". The Copies heading carries one "Readings checked *relative time*" caption (the older of the two snapshots), and the block redraws once a minute without announcements. An endpoint naming Ollama adds "See cloud-forwarded models in Local AI", a focused task with Back.
- **Skills & agents.** A map under one summary sentence (described below). New, changed and "worth reading" items are not listed separately: they are the map's own nodes, and the detail panel shows each one's findings and, for a changed item, a "Show changes" diff against its reviewed text. Beneath the map, for the selected agent only, sit collapsed disclosures: "Removed since your last review (*n*)", then duplicates and same-name conflicts, which plugin caches produce in bulk, one line each titled with its count ("Installed in more than one place (*n*)", "Same name, different content (*n*)"), then "Not read (*n*)" for places that weren't read. "Worth reading" flags say a pattern matched, never that an item is harmful. When anything is new, changed or removed, Mark as Reviewed sits on the summary line.
- **Status** (the foot of Copies). Whether online checks are on, the schedule sentence, and any problems, then Clear Records… (confirmed). The last check and Check Now moved to the switch line.

**Skills & agents map.** Under the switch: one summary sentence ("*n* items in *m* coding agents. *k* need a look: …", with Mark as Reviewed, global and with the same disabled reasons), then a controls row (coding-agent picker, **Needs attention · n | Worth reading · n | All · n**, "Search items", **Map | List**), then the map, the detail panel, and the folded groups (duplicates, same name with different content, not read) narrowed to the selected agent.
- The map is a `Grid` of four columns, Source → Plugin → Gives → When it acts, with column titles as headings and a plain "→" between columns. Nodes are plain `Button`s: a status symbol and the title, then the status word and a detail caption. No edges are drawn. Selecting a node gives its path a 2-pt accent border; other nodes use the secondary text style, never opacity. A fold node ("*n* unchanged", "*n* more") expands in place to at most 50 members, then offers "Show all in List".
- Width: four columns from 760 points of content, three (Source dropped and named in the panel) from 560, the List below. Map | List is disabled with a reason below the List threshold.
- Status is a symbol plus a word, never colour alone: Worth reading (`exclamationmark.triangle`), New or changed (`plus.circle`), Removed (`minus.circle`), Turned off (`nosign`), Unknown (`questionmark.circle`), and the neutral "No pattern matched" (`circle`). Nothing reads "fine" or "safe". Folded finding rows pair their sentence with a symbol for the finding's kind: the status symbols above for worth reading, new, changed and removed, and neutral ones for duplicates (`doc.on.doc`) and same-name conflicts (`tag`), which are not changes.
- "When it acts" is read from each item's own captured text and says only what a source documents: "Always in context", "On events, without asking" (merged into one node listing the events), "When the agent starts", "When the agent starts in that project", "When the model picks it", "When you call it", "When you or the model call it", "When the model starts it", or "Unknown". Codex skills read "When you or the model call it", or "When you call it" when implicit use is off; places the documentation doesn't cover (for example hooks or MCP servers in `~/.claude.json` or `~/.claude/settings.json`, and opencode agents not set to subagent mode) read Unknown. Hooks and MCP servers are derived entries of their settings file's item; the capture is not split.
- The panel lists, per item, "label: activation. status sentence", its findings, and "Show changes" for a changed item. The List is an `OutlineGroup` (source › plugin › entry) with symbol, word, activation and findings on each row, and is the keyboard and VoiceOver path.
- Each node is one accessibility element labelled with its title, status word and detail caption (for example the events of an "On events" node or a plugin's version change). Selecting a node posts one coalesced announcement ("*n* linked") through the shared announcement helper; a status or failure message still waiting to be read takes priority, and the selection is then not announced.
- The coding-agent picker lists every agent with captured items, plus any agent whose items were all removed since the review, so its removals stay reachable. Until an agent is chosen, the map opens on the first agent in catalogue order with something needing attention, else the first.
- A plugin update reads "*from* → *to*" with ", content unchanged" when no item of that plugin was touched. Instruction files (`~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, `~/.config/opencode/AGENTS.md`) appear as items, are excluded from the same-name rule, and never enter `harness-report.json`.

The online-checks toggle lives in Settings, and it names every host before it turns on. Check Now's help adds "Re-reads local information; does not refresh provider usage."

**Local model servers (Local AI).** After AI Switch's own runtime blocks, a `.title3` block "Local model servers" captioned "Other apps · observed by AI Switch · Readings checked *time*", with a servers-only **Check Again** ("Checking…" with a small `ProgressView` while it runs; `ViewThatFits` stacks it under the caption at narrow widths). One `EvidenceValue` row per listener (name, port, "This Mac only" or "All interfaces" with an orange warning "Reachable from other devices on your network"), "No recognized local model server found" when none listens, then a separate "Cloud-forwarding model files in *folder*" subsection, captioned as not linked to a running server, listing model names and their remote hosts.

**Impact chips and the List sort.** Each item can be worded as up to six effects, in this headline order, each a symbol plus a word (colour is never the only signal): Findings (`exclamationmark.triangle`, "1 rule: *detail*" or "*n* rules: *detail*"; "Worth reading" is the filter and summary wording, not the chip's), Power (`bolt`: "Reaches the network", "Starts a program", "Runs commands", "Text only", or "Power unknown"), Change (`arrow.triangle.2.circlepath`: "New since review", "Changed since review", "Changed without a plugin update", "Plugin updated since review", "Unchanged since *date*", or "Unchanged since review" when no date is known), Weight (`gauge.with.dots.needle.33percent`: "≈ 850 tok every session · ≈ 3.1k tok on use", or "Weight unknown"), Reach (`scope`: the agent, "· always loaded", "· at start" or "· on use", plus "+ *other agent*" when the same content sits in several), and Origin (`shippingbox` for a plugin and its marketplace, with ", turned off" or ", on or off unknown"; `folder` for "Your folder", "Settings file" or "Instruction file"). The headline is the first effect that is notable (any finding, any power, any change, an every-session weight above zero, shared reach); Origin when none is. For Claude Code skills the every-session figure is the description plus `when_to_use` (at most 1,536 characters; the body's first non-empty line when there is no description) and the on-use figure is the whole text. Token figures are characters ÷ 4 and always carry "≈"; Unknown is never shown as 0. Power is structural: it says what an item could do, not that it did.

Each List row shows its effects as symbol-plus-word cells (a wrapping row, no column headers). A Sort menu, shown while the List is showing, ranks the rows by one effect and flattens the outline into one list (ties by name, Unknown last in both directions); Origin sorts A to Z. Choosing the same effect again reverses the order; a newly chosen effect starts highest first. Grouped returns to the outline, and the menu label names the state ("Sort: Weight, highest first"). Cells use the same symbols as the chips; List cells have help text, and each List row has one accessibility label listing its effects.

**Per-agent summary.** One line per coding agent joins the non-zero parts in this order: worth reading, can run commands, MCP servers, tokens every session, shared with other agents, changed without a plugin update, plugins ("No pattern matched, nothing changed." when none). The token part says "at least" when any counted item is Unknown, and leaves out items of turned-off plugins. Harnesses shows the line under each agent's name with a "Skills & agents" link that opens that agent's map; Overview shows the same lines in a "Coding agents" block in Advanced only. Standard Overview is unchanged.

**Elsewhere.** Overview's next step shows one line for the most pressing harness finding (failed, then shadowed, then newly worth reading, then changed) and links to Harnesses. That line is unchanged and counts changed items only; the Skills & agents segment count also counts new and removed items. The menu shows that line only for a failed check.

### Recovery and Feedback

Memory legends and the menu summary preserve availability: missing app footprint reads Unavailable, missing helper readings retain an unmeasured count, and partial totals say measured. Empty helper catalogs and measured zero remain distinct. The lower chart draws only measured memory; the remainder is labeled Other or unmeasured when attribution is incomplete. Visible and spoken compact summaries share the same wording.

The diagnostic export preview explains that redacted operation metadata can be accompanied by the reviewed exposure baseline, including setting values, provider/app identifiers, local user ID, and macOS version/build, and by saved guided-review answers with their answer dates and answer macOS builds (never the storage user ID). Prompts, responses, file paths, and detailed operation errors remain excluded; the JSON is shown before the user saves it.

Overview's next step names a pending recovery first, then active work, then pending exposure changes (owned by What changed), then a loaded model. Recovery and active-work next steps render before the full map, including in focused Overview tasks, so their actions remain prominent. When none applies, Overview shows no "Your next step" heading and no prominent button: a `checkmark.circle` headline, "Nothing needs your attention", and one secondary line stating only what was checked ("No Siri change is waiting to be restored, and no local AI work is running."). It never claims the settings are safe. History reads top to bottom as records awaiting recovery under "Needs your review", then recent records or the empty state, then the restoration caveat (behind a "How restoring works" disclosure in Standard, in full in Advanced, and only when there are records), then a divider and the housekeeping actions, **Preview Diagnostic Export…** and **Clear Resolved History…**; consecutive resolved local generations collapse into one disclosure row. Recovery and failed states carry an SF Symbol beside their text; library folder names display as catalog model names. Messages carry a severity: information (`info.circle`) and success (`checkmark.circle`) use a secondary symbol, warnings `exclamationmark.triangle` in `.orange`, failures `xmark.octagon` in `.red`; text stays primary and the words state the outcome. Each message is selectable and has an explicitly labeled dismiss control (Esc). Unknown, Unavailable, no matching processes, read-only, failure, conflict, and non-restorable outcomes need distinct wording. An empty process sample must not imply that an OS feature is disabled.

Recovery-storage failure has a persistent notice independent of dismissible messages. Block new recorded work while retaining app-owned resource cleanup after active work settles. Requested preferences and observed OS permission states use separate labels and recovery guidance. Failed or cancelled generation preparation preserves the draft and conversation. Transcript/history stacks are lazy; streaming updates are buffered for 50 ms and flushed before final status.

### Keyboard and Accessibility

Unavailable app actions derive their explanations from current prerequisites: recovery storage, active work, permission requests, model ownership, and inference readiness. Settings and the affected model/conversation groups show blocking guidance in text as well as control hints. A loaded model blocked by active work or storage failure must not be described as needing a model load.

Retain native keyboard access and focus treatment for navigation, controls, sheets, and dialogs. A File menu holds Save Harness Report… (disabled until a check has run), Preview Diagnostic Export…, then Save Conversation… and Import Model Folder…, each with its existing disabled reason and no new shortcut; the About AI Switch panel shows the version and build, a one-paragraph summary and a Licences link. The File and About menu positions have not been verified on the packaged app. The View menu chooses the perspective and selects the visible sections with Command-1 onward, refreshes readings with Command-R, and stops work with Command-period. Generate uses Command-Return; a focused workspace task returns to where it was opened from with Command-[. The diagnostic export sheet explicitly binds Escape to Cancel, Return to Save JSON (which opens the native save panel), and the accessibility escape action to cancellation. Its title is a semantic heading. Outside modal contexts, Esc dismisses the status message; Quit uses Command-Q and routes through the explicit quit workflow. Disabled controls explain their reason as a tooltip and VoiceOver hint. The refresh action has a text label and help description; the icon-only message close action has `Dismiss message` as its accessibility label. State combines words and, where useful, SF Symbols rather than relying on hue.

Expose workspace and block titles with native heading traits and preserve child accessibility elements. Significant messages request a coalesced native announcement; streamed tokens are not announced individually. Format binary memory values as locale-aware MiB. These semantics are implemented; live AX heading checks do not certify VoiceOver speech or full traversal.

Keyboard traversal, VoiceOver behavior, meaningful focus transitions after actions, and non-disruptive streaming announcements remain acceptance checks to verify in the packaged app. Source labels and baseline screenshots do not establish that those checks have passed.

## Do's and Don'ts

### Do:

- **Do** inherit macOS system appearance, semantic fonts, native controls, and focus treatment.
- **Do** use the established workspace, block, status, and menu spacing for comparable regions.
- **Do** lead with plain purpose and state, keeping technical evidence inspectable through disclosure.
- **Do** keep unknown, unavailable, partial, and recovery outcomes explicit and readable beyond color.
- **Do** preserve units, freshness, selectable evidence, and the difference between an observation and a verified effect.
- **Do** explain disabled prerequisites and destructive consequences close to their controls.

### Don't:

- **Don't** replace the accepted native system with custom branding, ornamental dashboard cards, or a fixed color palette.
- **Don't** encode system semantic colors as invented hex values or replace semantic font roles with guessed sizes.
- **Don't** turn a local prompt radius into a universal container shape.
- **Don't** hide essential limitations or recovery actions inside disclosure, truncation, or color-only status.
- **Don't** present memory reductions, preference readings, model integrity, or empty observations as proven performance or privacy benefits.
- **Don't** claim appearance, accessibility, resize, or product validation from the existence of a design document or baseline captures.
