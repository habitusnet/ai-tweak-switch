# Accepted Product Decisions

Accepted by the owner on 2026-10-13: “save it as decisions. modify and build.” These decisions supersede conflicting proposals in the planning documents. Acceptance establishes direction; it does not claim implementation or validation is complete.

## Product and Audience

Build a native Mac control workbench: understand activity, make informed changes, and recover safely. Keep all three audiences. Start with the owner's private alpha, then a technical public preview; use plain language and progressive disclosure for everyday users throughout.

## Distribution and Interface

Use direct distribution first. Development builds remain ad-hoc signed; public releases require Developer ID signing, notarization, and downloaded-bundle validation. Start with manual signed updates. Defer App Store distribution and an automatic updater.

**Publisher:** Habitusnet is the preferred company publisher; personal publication is an available fallback. The owner requested [habitusnet/ai-tweak-switch](https://github.com/habitusnet/ai-tweak-switch), now created as a private repository and connected to this checkout as `origin`. Keep the current app name AI Switch. Private visibility is the initial owner-alpha default; public visibility has not been selected. Repository creation did not commit or upload the local implementation.

Confirmed by the owner on 2026-10-15: the publisher is **Habitusnet Consulting AG**, Apple Developer organization team `B5A5D69S46`, signing with its Developer ID Application certificate and notarizing through an App Store Connect team API key. The public bundle identifier is `ch.habitusnet.aiswitch`, on the owned `habitusnet.ch` domain, replacing the development identifier `local.groot.ai-switch` from 0.3.1. App preferences migrate once without overwriting; macOS permissions and login registration are re-granted per identifier. Support and privacy destinations remain to be confirmed. Apple organization enrollment requires a verified legal entity; a GitHub organization name alone does not establish that identity. [Apple enrollment guidance](https://developer.apple.com/help/account/membership/program-enrollment/).

Use a detailed SwiftUI window with Overview, Discover, Privacy, Local AI, and History. The menu bar provides status, active-session context, and quick access. Closing a window does not end work; quitting handles active work explicitly.

Amended by the owner on 2026-10-15, after a scored design critique (25/40): the Tuning section is removed because its only unique content was helper reclamation, while its workload plan and generation settings duplicated Local AI. The workload plan becomes Local AI's preparation state, generation settings and the keep-awake option have one owner in Local AI, and helper reclamation sits under Overview's AI activity. Temporary optimization remains a product area; it regains its own section when a second temporary-change recipe exists. Overview and the menu bar lead with the observed Apple Intelligence and Siri preference states.

Amended by the owner on 2026-10-15 (see `EXPOSURE_MAP.md`): the workspace offers **Standard** (default: Overview, Privacy, History) and **Advanced** (adds Discover, Local AI, process detail, and helper reclamation) perspectives, remembered and switchable from the sidebar and View menu. Overview leads with an exposure map of observed AI features, betas, outside providers, and Siri data reach, and lists **what changed** since the user last chose Mark as Reviewed. AI Switch stores a local baseline of these observed values (settings and identifiers only, no app content) next to the recovery journal. Per-app App Access is shown and deep-linked only. An Advanced opt-in may request Full Disk Access at the point of need after a dedicated spike identifies its store.

## Initial Capability Catalog

- System memory pressure and catalogued AI process activity.
- Read-only Apple Intelligence preference inspection and settings guidance.
- Siri preference control only with original-state recording and verified readback; preference evidence does not prove functional Siri behavior.
- Explicit SIGTERM reclamation of allowlisted helpers, with fresh identity checks and truthful per-target outcomes.
- App-owned inference controls and workload measurements.
- Optional temporary prevention of idle system sleep during a workload.

Label observations, verified controls, and guidance distinctly. No protected model-file deletion, arbitrary shell executor, automatic reclamation, or unsupported privacy claims.

## Complete Local Inference

Choose a Swift-native MLX backend behind an interface. Initial scope is text inference, one active model/session, bounded generation settings, and repeatable comparisons. Include readiness, download/import, artifact validation, load, streaming chat, cancellation, measurements, unloading, and storage management. Additional modalities and concurrent workloads follow later.

Select a small default and a higher-quality alternative only after testing. Pin runtime versions and model revisions. Treat the packaged lifecycle, supported hardware/OS/toolchain, and exact models as validation gates.

## Temporary Tuning and Recovery

The first recipe is “Run a local workload”: preview resources and tradeoffs, choose inference settings, optionally keep the Mac awake, run, measure, and release session-owned resources. Reclamation is a separate irreversible action, never part of automatic restoration.

Default to task-scoped changes. End on task completion or explicit stop; reconcile interrupted work on wake/relaunch. Persist recovery intent before mutation, verify results, and restore only eligible app-owned values without overwriting later external changes. Do not promise precise restoration while the app cannot execute. No always-on helper initially.

## Ownership, Data, and Trust

One mutation owner per logged-in user, coordinated across processes. Request permissions at the point of need; no permanent privileged service. Preserve uncertainty and permission-denied states.

Settings links open a pane only when that pane's link is verified on the running macOS; otherwise they open System Settings and the path is shown as text (2026-10-23, AI-settings map plan, decision 2A). This replaces the earlier promise that every exposure item opens Apple's exact pane.

Keep recovery records separate from conversations. Transcripts are ephemeral by default; saving is explicit. No remote analytics. Preview and redact diagnostic exports. Ordinary history expires after 30 days; unresolved recovery records survive cleanup.

App-managed models use a user-selected library with an Application Support default. Imports remain user-owned and must never be deleted by cleanup. Validate pinned artifact identities and safe paths; do not execute custom model code. Model integrity does not establish publisher trust.

## Delivery and Qualification

Build trustworthy observation, verified actions/recovery, one useful tuning workflow, complete MLX integration, then public packaging. Prototype packaged MLX early.

Provisional targets: under 1% of one CPU core while idle and visible action feedback within 100 ms on named reference hardware. These are targets, not measured guarantees. Numerical storage, cancellation, and other operating budgets need measured qualification.

Exact model versions, supported environments, writable privacy controls, actual optimization gains, and public signing credentials remain evidence or external-resource gates. Track implemented behavior and remaining gates in `IMPLEMENTATION_PLAN.md`; do not reopen the accepted product choices as unanswered preferences.

Amended by the owner on 2026-10-30 (see `docs/superpowers/specs/2026-10-30-evidence-bound-technical-preview-design.md`): the path to public preview is an **Evidence-Bound Technical Preview**. Feature scope freezes after build 13; subsequent changes address release-blocking defects or qualification findings only. The advertised requirement is a Mac with Apple silicon running macOS 27.0 or later: `build.sh` sets the packaged launch floor (`LSMinimumSystemVersion` 27.0), while the macOS 14 floor in `Package.swift` remains a compilation floor for development and CI, not a support claim. Qualification is bound to the one recorded environment; on later macOS versions the unverified-version notice stays authoritative. Distribution is a Developer ID–signed, notarized DMG, and the final artifact must pass a genuine Safari-downloaded installation and upgrade test before announcement. Broader compatibility qualification (older macOS versions or Intel) and a soft macOS 14 support claim are both rejected for this preview: the broader matrix requires hardware and validation this preview does not have, and a launchable-but-unqualified macOS 14 build would create ambiguous expectations for settings readings, Siri writes, recovery, and settings links. General multi-action dependency planning, elevated reclamation, broader OS controls, and older-OS/Intel qualification are post-preview work, not preview blockers.

Amended by the owner on 2026-11-09 (see `docs/superpowers/specs/2026-11-09-harness-integrity-design.md`). AI Switch's scope widens to coding-agent harnesses. It inventories them and judges each copy against its publisher's own proof: a valid Apple signature from the expected team offline, or the publisher's release records when the person turns on online checks. It also keeps a redacted text baseline of their skills, agents, hooks and MCP entries. Findings are reported with fix steps, and AI Switch never installs, updates, removes or edits anything. New app data sits next to the journal: `harness-records.json`, `harness-baseline/` and `harness-report.json`. Online checks are opt-in, off by default, and limited to disclosed hosts. Checks run at launch and every six hours, only while the app is open, so "No always-on helper initially" stands. This work ships after the technical preview. It does not reopen the build-13 feature freeze for the preview itself. A launcher that checks each harness at start, quota reading and local-inference routing are later work.

Decided by the owner on 2026-11-10: the public repository stays under the `habitusnet` organization, matching the bundle identifier and the Developer ID publisher (Habitusnet Consulting AG). The code is licensed under Apache-2.0; the name AI Switch and its icon are reserved in `TRADEMARKS.md`, and forks that are distributed need their own name, icon, and bundle identifier. Published screenshots are captured from a clean demo macOS account with no personal data, and each image is checked by eye before it is committed.

Decided by the owner on 2026-11-10 (may change later): the project website uses the free GitHub Pages address `https://habitusnet.github.io/ai-tweak-switch/`, and the DMG is downloaded from the version's GitHub Release. Because Release assets are public only from a public repository, the repository becomes public before the download link goes live.

Decided by the owner on 2026-11-10: the technical preview is qualified from `main`, so the coding-agent harness checks (amendment of 2026-11-09) ship in the preview instead of after it. The candidate is 0.7.0 build 15. `release/0.6.0` (build 14) remains as a record and is not released.

Decided by the owner on 2026-11-13 (may change later): the app keeps the name AI Switch for now, and its website is published under the owner's domain `toolman.ch` (registered at Infomaniak since 2001, not in use), at `https://aiswitch.toolman.ch/`, which replaces the GitHub Pages address above. A name check on 2026-11-12 found a live USPTO registration for AISWITCH (6831822, class 42, AISWITCH Technologies) and other projects using the name, so a rename stays open; attorney clearance in Switzerland, the EU, and the Madrid system comes before any trademark filing. The bundle identifier `ch.habitusnet.aiswitch` does not change with the name.

Decided by the owner on 2026-11-14: like every `toolman.ch` site, the website is hosted on Cloudflare Pages in the Habitusnet Cloudflare account, Git-connected to this repository (production branch `main`, output `site/`, no build command, preview deployments off), so there is no `site/CNAME` file and no GitHub organization domain verification. Merging to `main` is the approval to publish; there is no separate deploy step. The DMG host is decided later, by Task 18: the version's GitHub Release (which needs the repository public) or Cloudflare R2. Until then the 2026-11-10 GitHub Release choice is not in force.

Decided by the owner on 2026-11-18, replacing the screenshot rule of 2026-11-10: the website's screenshots and recordings may come from the owner's Mac in daily use, because real readings make the demonstration more relevant than a near-empty demo account. Before anything is published, every image and every half-second of every recording is checked for personal data, both with text recognition and by eye. Coding-agent version lines are covered with an opaque bar (not only blurred), the Advanced tour ends at the Skills & agents heading so no individual flagged skill is shown, and captions say "a Mac in daily use", never "a demo Mac". The checks and steps are in `docs/website/CAPTURE.md`.

Decided by the owner on 2026-11-18, amending "Start with manual signed updates. Defer … an automatic updater" (see `docs/superpowers/specs/2026-11-18-updates-roadmap-design.md`): the DMG is downloaded from the version's GitHub Release, which settles the DMG host left open on 2026-11-14; the repository becomes public before the download link goes live, with that visibility change approved separately (qualification Task 18). From the technical preview on, a Homebrew cask in the public `habitusnet/homebrew-tap` repository (`brew install --cask habitusnet/tap/ai-switch`) is a second way to install and update, serving the same signed, notarized DMG; the cask is generated by `scripts/make-cask.sh`, never edited by hand, and its `zap` only moves data to the Trash. A built-in updater (Sparkle 2: signed feed, consent before any check, no install without asking, postponed while a change, download or generation is in progress) comes in the first release after the preview, not in the preview, so the build-13 feature freeze stands. Until then the app does not update itself.

Decided by the owner on 2026-11-22, amending the 2026-11-09 harness decision (see `docs/superpowers/specs/2026-11-21-local-inference-routing-design.md` and `docs/superpowers/specs/2026-11-21-harness-accounts-design.md`; the owner asked for both to be built and shipped): local-inference routing (R1 observation and R2 guidance) and quota reading (A1 cached readings and A2 guidance) move from later work to built features. Harness checks may read **one catalogued base-URL key per settings file**, keeping only its scheme, host and port; this is a narrow exception to "every other key is dropped unread" and to `env` being a secret container. They may also read **listed, non-secret account and usage fields** from a harness state file outside its credential files (for Claude Code, `~/.claude.json`), through the same bounded, transient parse; string values show only from a sourced allowlist, and account identifiers are used only to compare the two caches and are never retained. Recognized local model servers are observed from kernel socket state and their own model files, never by sending them a request. Every reading is ephemeral and none enters the harness report. The Privacy map and its baseline are unchanged. Still out of scope until a separate decision: any routing control (R3: launching a harness, editing a setting, or serving from AI Switch), live usage from a vendor server (A3, which needs the user's credential), and Privacy rows for local servers. The owner gates the specs list that need the owner's own Mac or accounts (the cache lifecycle check, the allowlist meanings, the Codex key-name check, LM Studio and `mlx_lm.server` evidence) stay open; until they close, the readings use the specs' fallback wording ("meaning not confirmed", "Unrecognized value", no refresh guidance).
