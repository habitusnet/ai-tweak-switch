# Owner Alpha Validation

Validated on 2026-10-13. This records evidence for the implemented owner alpha, not qualification of every requirement in the expanded PRD.

## Environment and Build

- Apple silicon (`arm64`), macOS 27.0.1, 24 GiB physical memory.
- Xcode 27.0 (27A266a), Swift 6.4. Apple's Metal Toolchain component was installed to compile MLX shaders.
- Package minimum: Swift tools 6.3, declared macOS deployment target 14. Older macOS versions and Intel builds remain unqualified.
- Direct pins: MLX Swift LM 3.32.3, MLX Swift 0.32.3, Swift Transformers 1.3.0. Transitive versions are in `Package.resolved`.
- `./build.sh --no-install` succeeded, producing `build/AI Switch.app` version 0.2.0. The bundle includes core/model resources, `default.metallib`, tokenizer resources, dependency pins, and license notices.
- `codesign --verify --strict "build/AI Switch.app"` passed. Signing is ad-hoc; Developer ID signing and notarization were not performed. The installed app was not replaced.
- `git diff --check`, shell syntax checks, and design-sidecar JSON parsing passed. Existing `AGENTS.md` was preserved (SHA-256 `9da5e1d43931c6eaedb0c5dbd15d603e483a066e1ed4264e7512f41b3958d677`).

## Core Tests

`swift test`: **16 XCTest cases, zero failures**. Coverage includes catalog boundaries, numeric preference keys, warning logic, memory parsing, live probes, invalid numeric PIDs, stale target rejection without signaling, partial memory readings, subprocess nonzero exits/timeouts, journal locking/persistence/retention, corrupt journals, failed-write ownership shutdown, restoration preconditions, and unsafe model imports.

These tests do not mutate live Siri settings or terminate live helpers. Real setting effects, termination outcomes, and every crash boundary remain separate integration checks.

## Bundled Real-Model Checks

The opt-in smoke runner used a separate bundle containing the release app's resources and downloaded only into `.build/smoke-models`.

| Model | Immutable revision | Evidence |
| --- | --- | --- |
| SmolLM2-135M-Instruct-8bit | `0f0d9b8218915bc34d401e1a340b8c049d300d5e` | Download, artifact hashes, structure validation, load, text generation and metrics, context reset, observed cancellation, unload, reload, final unload passed |
| Qwen2.5-1.5B-Instruct-4bit | `8b403126fc14f14cfc99bb4cfa72ecbc129ea677` | Download, artifact hashes, structure validation, load, text generation and metrics, context reset, unload, reload, final unload passed; test response finished before cancellation arrived |

The small run produced 32 tokens at about 439.8 tokens/s; Qwen produced 9 tokens at about 125.0 tokens/s. These short smoke observations demonstrate execution, not a benchmark, quality rating, cancellation deadline, or optimization gain. Memory release is not certified by dropping references alone; broader measurements remain required.

## Native Interface Check

The packaged app opened with real system readings. All six destinations were inspected and baseline screenshots saved under `.impeccable/review/`. The final app was exercised through **Import → Load → Generate → Stop → Unload**, using the prepared small model without another download. Cancellation settled to Ready and visibly marked the response as stopped with a context-reset boundary. The disposable test conversation was cleared; the model was unloaded.

Native accessibility observations confirmed Temperature and Top-p labels/values and the disabled Load prerequisite explanation. Source review corrected a changing Siri confirmation target, interrupted-output presentation, slider labels, and opening recovery from Quit. The 16 KB prompt limit is checked before journal, draft, or transcript changes.

The independent finish reviewer returned **ship for the listed fixes** after inspecting corrected 1060 × 740 captures and source/AX evidence. All four fixes and the prompt guard were resolved at that scope. This is not whole-product, all-window-size, or VoiceOver certification.

The screenshot service initially rejected capture because its approval reviewer reported exhausted credits; a later retry succeeded. Some final captures included an extra white canvas, so exact crops of the app portion were saved as `*-final-window.png`. They are evidence of the pictured viewport/state only. No web detector was run on native SwiftUI code.

## Remaining Qualification

- Broader hardware and macOS coverage, dark appearance, resizing, full keyboard/VoiceOver flows, and menu-panel behavior beyond source inspection.
- Live Siri effects and recovery under external changes; failure injection around real mutations and migrations. Boolean value comparison cannot detect an external change away and back.
- Elevated helper termination remains disabled. Same-user PID/start-time/name checks narrow stale-target risk but are not an atomic kernel identity-and-signal operation.
- Measured idle CPU, UI response, energy, storage growth, cancellation deadlines, and resource-release windows. Provisional targets remain targets.
- Power-assertion behavior under actual sleep/wake, denial/revocation, and extended workloads.
- Public Developer ID signing, notarization, downloaded/quarantined-bundle checks, and supported update/removal recovery.
- General multi-action dependency planning and additional system/privacy controls beyond the initial bounded catalog.

No public release, commit, push, or app installation was performed. See `DECISIONS.md` for accepted scope and `IMPLEMENTATION_PLAN.md` for work remaining.

## Hardening Follow-up — 0.2.1

On 2026-10-13, `swift test` passed **24 XCTest cases** (21 core, three app-model tests), zero failures. New tests cover permission-state distinctions, HTTP recovery messages, recovery-preserving retention, journal revisions/write failure, and independent cleanup gates. App-model regressions inject preparation/result persistence failures, assert durable intent before runtime execution, prevent duplicate generation, preserve oversized emoji drafts, verify output flushing and Clear/Unload after journal failure, and cancel preparation without consuming the draft.

`./build.sh --no-install` succeeded for **0.2.1**, build 3. `codesign --verify --strict "build/AI Switch.app"` passed. `./scripts/smoke.sh` reused prepared SmolLM2 files without downloading and passed prepare/validate/load/generate/clear/cancel/unload/reload. The short run observed 32 tokens at about 475.9 tokens/s; this remains execution evidence, not a benchmark. The earlier Qwen evidence above applies to 0.2.0; Qwen was not rerun for this UI/persistence batch.

The final packaged app opened Settings using `⌘,`. A live permission refresh preserved the truthful **Unavailable** login-service and **Not requested** notification labels without requesting permission. Settings and workspace headings were exposed in AX; locale-formatted MiB was visible. Light-appearance Settings was inspected visually. The development login-service eligibility remains unresolved for installed/signed distribution.

Journal I/O now runs on a serial actor, retention checks run hourly while writable, and lazy content plus 50 ms streaming buffers reduce eager work. These structural changes have not been certified against performance budgets. VoiceOver speech, dark/high-contrast/minimum-size layouts, real OS permission transitions, and actual hourly expiry remain qualification work. No live system preferences, helper termination, public signing, installation, commit, or push was performed in this batch. `AGENTS.md` retains the hash recorded above. See [HARDENING.md](HARDENING.md) and the [audit follow-up](UI_SETTINGS_AUDIT.md).

## Native Polish Follow-up — 0.2.2

On 2026-10-14, **24 XCTest cases passed**, zero failures. `./build.sh --no-install` packaged 0.2.2, build 4; strict ad-hoc signature verification passed. Subsequent accessibility-only corrections compiled successfully in the final release build. No model/runtime behavior changed and no new real-model smoke run was performed.

Live inspection covered all six sections, Settings, and the menu companion. Confirmation verified the compact 580 × 630-point Settings content area and scrolling to recovery information, aligned permission values, wrapped long History identifiers, heading semantics, visible Prompt/Clear Conversation labels, and disabled inference prerequisites. Final Overview and Settings AX trees retain every reading's label and value in native static text. Raw evidence is under `.impeccable/review/polish/`; some screenshots contain extra white canvas.

Drag-based resize attempts did not establish a minimum-size viewport. Dark/high-contrast appearance, adaptive fallback layouts, VoiceOver speech/full keyboard traversal, and real permission transitions remain unqualified. No system preferences, authorization, login registration, helper termination, recovery-history deletion, installation, commit, or push occurred. `AGENTS.md` remains unchanged. See [POLISH.md](POLISH.md) for scope and limits.

## Workload Journey — 0.3.0

On 2026-10-14, **34 XCTest cases passed** (21 core, 13 app), zero failures. The new cases exercise signed comparison regressions; changed, unknown, invalid, interrupted, or unequal-token conditions; captured settings and draft-preserving repeats; cancellation/context reset; preset validation and persistence; the 20-run memory bound; and exclusion of prompt-echoing runtime errors from durable history. Swift's build system reported one debug MLX bundle-node warning; the final release build has no compiler warnings.

`./build.sh --no-install` packaged **0.3.0, build 5** and strict ad-hoc signature verification passed. The prepared small-model smoke workflow passed generation, context reset, cancellation, unload, and reload. No download was required. Short timings are execution evidence, not a performance benchmark.

Native checks exercised the connected Overview → Tuning → Local AI path, imported and loaded the prepared SmolLM2 folder, generated, repeated recorded conditions while retaining an unrelated draft and prior output, and unloaded. Before the final input/layout experiments, two 51-token runs observed 423.5 and 418.4 tokens/s; the UI correctly showed **-1.2%**, without claiming optimization. Unload observations included 242 → 87 MiB of app footprint, explicitly qualified by sampling times and no guaranteed recovered-memory claim. These observations include the app/runtime and do not isolate causation. Test transcripts were cleared and models unloaded.

The finish review requested release-feedback prominence and stable scrolling/navigation. Release feedback now appears beside current model-session controls and ahead of older measured results. Section changes reset the detail scroll view. **Navigation remains an open finding:** native captures after prompt focus/scroll show sidebar/title-bar displacement and sometimes disagree with AX scroll position. Window zoom redraws correctly; restoration can reproduce the displacement. Disabling sidebar scrolling, replacing its container, and changing the input did not establish a fix; those experiments were removed. Root cause is unproved. *(Superseded 2026-10-15: see Navigation Displacement Root Cause.)*

Evidence under `.impeccable/review/workload/` includes experimental states; the original comparison/release filenames remain superseded. After the owner explicitly approved disposal, the final bundle reopened with an empty draft/transcript and retained native controls. New `*-current` and `*-visible-controls` captures record final-package generation/repeat/unload checks. The receipt visibly showed 245 → 88 MiB with its sampling caveat; history expansion was also exercised. Navigation displacement persisted, including during the attempted visible-control flow; root cause remains unproved. The verification model was unloaded, transcript cleared, and the app quit normally; no AISwitch process remained. Approval is resolved. The updated finish reviewer scored release-feedback content/ordering resolved; navigation remains unresolved and the scoped disposition is fix and recapture for navigation. Build, tests, and smoke checks remain independently valid. See [WORKLOAD_FINISH_REVIEW.md](WORKLOAD_FINISH_REVIEW.md) for the scoped disposition and [WORKLOAD_DESIGN_REVIEW.md](WORKLOAD_DESIGN_REVIEW.md) for conformity.

Run summaries and prompt fingerprints stay in memory; personal presets persist only generation parameters. Durable generation history uses fixed outcome descriptions, excluding echoed errors. New `cancelled` journal records are not qualified for older-build downgrade; retain a newer build for recovery. Dark/high-contrast/minimum-size, full keyboard/VoiceOver, actual sleep/permission transitions, broader hardware/OS support, resource/performance budgets, and public distribution remain gates. No live OS writes, helper termination, protected asset deletion, installation, commit, or push occurred; `AGENTS.md` retains its recorded hash.

## Publisher Identity and Signing — 0.3.1

On 2026-10-15, the build was signed as **Habitusnet Consulting AG** (team `B5A5D69S46`) with the bundle identifier `ch.habitusnet.aiswitch`.

- **Hardened runtime without entitlements:** a hardened-runtime build passed the prepared SmolLM2 smoke lifecycle (prepare / validate / load / generate / clear / cancel / unload / reload). It was signed first with the Apple Development identity and then with Developer ID. MLX/Metal, process observation, preference reads, subprocesses, and the idle-sleep assertion need no runtime exceptions.
- **Developer ID signature:** `./build.sh --no-install` with the Developer ID Application identity produced 0.3.1 build 6. `codesign --verify --strict --deep` passed. The signature carries team `B5A5D69S46`, the runtime flag, and a secure timestamp. The bundle contains one Mach-O executable. Before notarization, `spctl` reports `rejected, source=Unnotarized Developer ID`, as expected.
- **Notarization credentials:** the App Store Connect team API key is stored as the `notarytool` keychain profile `habitusnet-notary`. A read-only history query succeeded.
- **Preference migration:** `swift test` passed **37 XCTest cases** (21 core, 16 app). New tests cover a one-time copy of the four app preference keys from `local.groot.ai-switch`, no overwriting of existing values, an untouched legacy domain, and an `AppModel` that starts with migrated values. The packaged-app migration on a real legacy domain, plus notification and Launch at Login re-approval under the new identifier, were not exercised.
- The offline smoke check passed again with the 0.3.1 release resources.

- **Notarization:** `NOTARY_PROFILE=habitusnet-notary ./scripts/notarize.sh` submitted 0.3.1 build 6 (submission `8832d50d-f822-45ba-b556-d404127f86a5`). Apple returned `Accepted` / "Ready for distribution", and the notary log lists no issues. The ticket was stapled, `stapler validate` passed, and `spctl --assess --type execute` reported `accepted, source=Notarized Developer ID`. The first run exposed two faults in the script's Developer ID check, both fixed: plain `codesign -dv` does not print `Authority=` lines, and under `pipefail` `grep -q` made `codesign` exit with SIGPIPE (141).
- **Downloaded copy:** the stapled app was zipped, given a Safari `com.apple.quarantine` attribute, extracted, and the extracted app quarantined as well. On that copy `spctl` reported `accepted, source=Notarized Developer ID`, `stapler validate` passed, and `codesign --verify --deep --strict` passed. This was an assessment only; the copy was not launched, so the first-open dialog and runtime behaviour of a quarantined copy were not exercised.

- **Downloaded-copy launch:** the owner opened the quarantined copy; it ran from an App Translocation path. In that state Launch at Login reports Unavailable, as expected for a translocated app. The packaged migration ran: the `ch.habitusnet.aiswitch` domain holds the migration marker and no copied keys, because the legacy domain contained only window state.

Notification and Launch at Login re-approval from an installed copy remain open release checks.

## Navigation Displacement Root Cause — 0.3.1 build 7

The owner reproduced the sidebar displacement on 2026-10-15 by choosing a Generation preset; the sidebar emptied and later reappeared shifted under the traffic lights. A real `NSWindow` probe hosting `WorkspaceView` at 1000 × 740 reproduced it. Showing the preset message raised the hosting view's minimum height from 662 to 1408 pt (4198 pt with a long message). The split view was laid out 1356 pt tall and centered in the window, so the first sidebar row sat above the window and the sidebar footer and message bar fell below it.

Cause: `.fixedSize(horizontal: false, vertical: true)` on the message-bar text made its wrapped height at the narrowest measured width part of the window's minimum size. Removing that modifier kept the minimum at 662 with short and long messages, and the sidebar stayed in place. An offscreen snapshot showed a three-line message rendered in full. `WorkspaceLayoutTests.testStatusMessageKeepsSidebarInsideWindow` fails on the previous code and passes with the fix. `swift test` passed **38 XCTest cases** (21 core, 17 app).

The owner's preferences saved the overflowed split-view height (1356 pt in a 1142 pt window), which plausibly explains the earlier restoration reproduction. Build 7 is Developer ID signed and strict-verified but not notarized. Native visual confirmation in build 7, including relaunch with that saved state, remains open.

## Workspace Structure and Hierarchy — 0.3.2 build 8

On 2026-10-15 a dual-assessment Impeccable critique of `WorkspaceView.swift` scored 25/40 (two P1, three P2). The owner chose all five issues and five sections, and kept caveat copy unchanged. Implemented on `workspace-ia-refinement`:

- **Structure:** Tuning removed (DECISIONS.md amended). Helper reclamation now sits under Overview's AI activity; Discover capabilities resolve to existing sections; View menu ⌘1–⌘5, ⌘R Refresh, ⌘. Stop.
- **Status headline:** Overview and the menu bar lead with Apple Intelligence and Siri as observed On/Off/Unknown with symbols. Overview's one prominent next step follows state: recovery → active work → loaded model → Privacy. Helper rows read "… helpers"; physical memory and app footprint are disclosed.
- **Local AI:** the prominent model action follows readiness (Download with size → Load Model → Unload). Until a session exists, the former Tuning plan replaces the disabled conversation and run controls. Pickers are width-capped.
- **One owner per control:** Settings owns startup, warnings, and storage; Privacy and Local AI link to it. Settings no longer repeats the status bar.
- **History:** catalog names replace library folder hashes (including existing records); records awaiting recovery appear first; consecutive resolved generations group; Restore is prominent; Clear Resolved History confirms and states what it keeps, matching the journal's pruning rule.
- **Feedback:** messages carry info/success/warning/failure severity with distinct symbols, orange/red only for warning/failure, and higher announcement priority for problems. Esc dismisses the message. Disabled Siri, Download, Generate, and Repeat controls explain why via tooltip and VoiceOver hint.

Evidence: `swift test` passed **45 XCTest cases** (22 core, 23 app), including new tests for section destinations, the next-step choice, model display names, History grouping and review rules, and message severity; the window layout regression test still passes. The Developer ID–signed 0.3.2 build 8 passed strict deep verification, and the offline smoke lifecycle passed. Offscreen captures at 1060 × 740 and 840 × 610 in light appearance confirmed every section, the menu panel, Settings, the failure message bar, and History grouping on a copy of the owner's journal.

Not established: offscreen capture renders window content in dark appearance on a white background and shows prominent buttons without accent in an inactive window, so dark mode and accent prominence need checking in the running app. The sidebar does not render in offscreen captures. macOS 14 has no app-level Dynamic Type to exercise. The Impeccable detector does not analyse Swift. VoiceOver speech, Full Keyboard Access traversal, and the packaged menu-bar panel were not exercised. Build 8 is not notarized.

## Exposure Map and Perspectives — 0.4.0 build 9

Brief: [EXPOSURE_MAP.md](EXPOSURE_MAP.md); decisions amended 2026-10-15. Implemented on `exposure-map` (PR #4):

- **Perspectives:** Standard (default: Overview, Privacy, History) and Advanced (all five sections, plus resource conditions, AI activity, reclamation, and the local workload in Overview), remembered under the `perspective` default and switchable from the sidebar and View menu. The menu bar follows the perspective.
- **Exposure map:** read-only readers for the Apple Intelligence opt-in, Siri, Siri AI (Beta) waitlist status (feature `ai.enhanced-siri`; account fields are not read out), outside providers from `com.apple.generativepartnerservicesettings`, installed Siri App Intents extensions, apps hidden from Siri suggestions, and twelve documented `com.apple.applicationaccess` restriction keys counted only when forced to `false`. Rows are grouped with per-group caveats and links to the one Apple Intelligence & Siri pane that exists on macOS 27.0.1.
- **What changed:** a reviewed baseline next to the journal; first launch records one; changes stay until Mark as Reviewed; rows first or last seen as "None" are not changes; relabelled rows are mapped in saved baselines; an unreadable baseline is reported and not overwritten. Notifications follow the warning preference, once per set of changes. The diagnostic preview includes the baseline.
- **Polish:** a dual-assessment critique of `ExposureViews.swift` scored 26/40 (three P1, two P2). The owner chose all five fixes and approved the safer labels "Siri actions installed for" and "Installed; enabled state Unknown". One inspection round followed the fixes and one confirming round checked the two issues it found.
- **App icon:** a half-lit brain drawn from scratch to match the menu bar's `brain` symbol, warm half on the left (`Icon/AppIcon.svg`, generated `Icon/AppIcon.icns`).

Evidence (2026-10-15, macOS 27.0.1, Xcode 27 / Swift 6.4):

- `swift test` passed **60 XCTest cases** (33 core, 27 app), including the reader layer, profile restriction counting, grouping, baseline save/load/rename/corruption, change rules, perspective navigation and persistence, the review lifecycle, and the review-changes next step.
- The Developer ID–signed 0.4.0 build 9 passed strict deep verification (Habitusnet Consulting AG, `B5A5D69S46`, hardened runtime); its Info.plist reports 0.4.0 (9) with `CFBundleIconFile` `AppIcon`, and the bundled icon matches `Icon/AppIcon.icns`.
- The offline smoke lifecycle passed: prepare / validate / load / generate / clear / cancel / unload / reload with SmolLM2-135M.
- Live reads on the owner's Mac: Siri On; Siri AI (Beta) "Available, not joined"; ChatGPT extension installed, not enabled, with five features; eight Siri system action extensions; no apps hidden from suggestions; no restriction key forced. Apple Intelligence read On in the app captures.
- Offscreen captures at 1060 × 1100 and 840 × 610 checked Standard with pending changes, after review, Advanced, and the menu panel in light appearance, plus one dark capture.

Not established: dark appearance, accent prominence, and the sidebar list need checking in the running app (offscreen limits as in 0.3.2). That the deprecated restriction keys still take effect on macOS 27 is inferred from third-party documentation, not tested; declarative device-management settings may not be observable. The ChatGPT enabled state comes from a metrics snapshot that may lag System Settings. Per-app App Access stays unreadable without Full Disk Access. The Impeccable detector does not analyse Swift. VoiceOver speech and Full Keyboard Access traversal were not exercised. Build 9 is not notarized.

### Re-critique follow-up — 0.4.0 build 10

A second dual-assessment critique of the polished Overview scored 27/40 (one P1, four P2; previous run 26/40 with three P1). The owner chose all five fixes, one header settings link, and linking changes to Settings:

- Changes group under their map section with provider detail nested, and VoiceOver names each change's group. A callout says limiting happens in System Settings and that marking as reviewed changes no settings; the settings button sits beside Mark as Reviewed.
- One **Open Apple Intelligence & Siri Settings…** link in the map heading replaces the three identical group links, whose VoiceOver labels implied three panes. The observation time is spoken with the heading.
- Apple Intelligence and Siri rows in the map use body size, so they sit below their group heading; On uses a primary symbol.
- Mark as Reviewed is prominent only when it is the next step; the recovery next step's button reads **Review Recovery**. Mark as Reviewed has one tooltip (its disabled reason, otherwise its purpose); Review and Reclaim… now explains why it is disabled.

Evidence: `swift test` passed 60 XCTest cases (33 core, 27 app), including change grouping and nesting. The Developer ID–signed 0.4.0 build 10 passed strict deep verification with the hardened runtime, and the offline smoke lifecycle passed. One confirming offscreen capture round (light; pending changes at 1060 × 1250 and 840 × 610; after review) showed each fix. The limits listed for build 9 still apply, except notarization.

Notarization (2026-10-15): build 10 was submitted with `NOTARY_PROFILE=habitusnet-notary ./scripts/notarize.sh` (submission `eab65563-41c9-41e2-bbba-a3ca0e08d69e`, **Accepted**); the ticket is stapled and validated, and `spctl` reports `accepted, source=Notarized Developer ID`. A copy with a quarantine attribute was also accepted by Gatekeeper assessment. Launching a copy actually downloaded through a browser remains untested.

### Reading cost and review continuity — after build 10 (unreleased)

Measured on the owner's Mac (macOS 27, 2026-10-16) with temporary timing tests, now removed: a snapshot took about 450 ms, almost all of it one `top -l 1` sample for six helpers owned by `_modelmanagerd`, which refuse `proc_pid_rusage` (0.44 s of CPU per sample, mostly system time). Enumerating 716 PIDs with `rusage` took about 4 ms, the exposure capture under 1 ms warm, and the change diff about 9 µs. The installed build 10 ran `top` every 5 seconds with its window closed (10 runs in 25 s), because the hidden-window check counted the menu bar item's window, and a SwiftUI placeholder window AppKit reports as visible, as on screen.

Changes: system-owned helpers are measured with `top` only while Advanced is on screen, the only place their memory appears. Until a measured sample arrives, those values read "Measuring…" instead of "Unavailable". The on-screen check uses window occlusion (normal windows and the menu panel's window), and a change in occlusion brings stale readings up to date. Hidden readings keep the 30-second cadence for warnings and notifications. Overview keeps What changed in place for the rest of a visit after Mark as Reviewed. The map's Changed tags and changing values fade, the change list settles with a short animation (none under Reduce Motion), and the checkmark acknowledges a review once.

Evidence: a snapshot without helper sampling took about 4.7 ms (with sampling, 450–490 ms). `swift test` passed 60 XCTest cases. Packaged local builds were counted by polling for `top`:
- 0 runs in Standard with the window open or closed.
- 0 runs in Advanced with the window closed.
- 0 runs in Advanced with the screen locked.

Not established: the screen was locked during the later runs, so the final build's open-window and menu-panel paths were not exercised. That includes sampling in Advanced while shown, stopping when the panel closes, the "Measuring…" interval, and the motion and acknowledgement.

Follow-up (2026-10-17, from the design audit): while Advanced is on screen, readings now refresh every 15 s instead of 5 s, so `top` runs at most once per 15 s. Computed from the 0.44 s per sample above, that is about 3% of one core rather than about 9%; the new cadence has not been measured on a packaged build. Standard keeps 5 s; the menu panel follows the perspective, because it shows helper memory in Advanced.

Dark appearance (2026-10-17): the exposure map, memory map, and menu summary were rendered with live readings in an on-screen borderless window forced to Dark Aqua (temporary test harness, now removed) and captured with `screencapture -l`. Segment labels stay readable on both teal shades, dashed inactive chips and full-secondary inactive menu symbols are legible, and the pressure orange holds. VoiceOver has still not been exercised on screen.

### 0.4.0 build 11

Build 11 carries the reading-cost changes, the reach and memory maps, relations in the menu, Privacy, and History, and both design-audit rounds above. Evidence (2026-10-17, macOS 27, Xcode 27 / Swift 6.4): `swift test` passed 65 XCTest cases (30 core, 35 app). The Developer ID–signed build (team B5A5D69S46) passed strict deep verification with the hardened runtime, and the offline smoke lifecycle passed (prepare / validate / load / generate / clear / cancel / unload / reload, SmolLM2-135M, 454 tokens/s).

Packaged sampling check (2026-10-17, unlocked screen, build 11 launched from `build/` in Advanced): distinct `top` children of the app were counted by polling every 0.1 s.
- Overview window open: 2 runs in 30 s, 15 s apart.
- Window closed: 0 runs in 35 s.
- Menu panel open (opened with a real pointer click; an Accessibility press on the status item does not open it): 2 runs in 32 s, 15 s apart, with the panel's measured memory bar visible.
- Panel closed again: 0 runs in 35 s.

Standard was not re-measured for build 11; its sampling path is unchanged since the 0 runs recorded above. Build 11 is installed in `~/Applications`.

Notarization (2026-10-17): build 11 was submitted with `NOTARY_PROFILE=habitusnet-notary ./scripts/notarize.sh` (submission `2bd6bff9-7900-4c36-a69b-3f8726cbf617`, **Accepted**); the ticket is stapled and validated, and `spctl` reports `accepted, source=Notarized Developer ID`. The stapled bundle replaced the installed copy in `~/Applications`, which also validates and is accepted. A copy with a quarantine attribute was also accepted by Gatekeeper assessment.

Not established: VoiceOver speech and Full Keyboard Access traversal; launching a copy actually downloaded through a browser.
