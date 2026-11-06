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

## Interface Audit Fixes — 2026-10-26 working tree

The owner authorized all four findings in `INTERFACE_AUDIT_2026-10-26.md`. The current source corrects the export disclosure, presents operation feedback in Settings through the workspace's shared status component, preserves missing/partial memory readings in summaries, and gives disabled actions current prerequisite guidance. It also preserves notification authorization errors instead of immediately replacing them with generic delivery guidance. These changes do not alter the export schema, OS write boundaries, or model lifecycle gates.

`swift test` passed **100 XCTest cases across both bundles**: 38 app cases and 62 core cases, one skipped, zero failures. The audit's initial 62-case count was the core bundle only. New checks cover baseline values/identifiers in exports without draft text or paths, injected login-registration failure retained with Settings alone, constrained native fixture layout, and unavailable/partial/empty/measured-zero memory. Existing lifecycle checks now assert appropriate disabled-action explanations while work runs and after recovery storage fails. The existing sidebar/status layout regression also passed. Test log: `.build/interface-audit-fixes-tests.log`.

`./build.sh --no-install` passed release compilation, resource packaging, default ad-hoc signing, and strict signature verification. Log: `.build/interface-audit-fixes-build.log`. The generated bundle retains the script's version 0.4.0/build 11 identifier; this is a rebuild of the working tree, not a new notarized release. The installed Developer ID copy was not replaced. No new model smoke run was needed for these presentation changes.

Native fixture captures in `.build/interface-audit-fixes/` were reviewed in light and dark appearance. The 580 × 630 Settings fixture shows the injected registration error below the scrolling form; no workspace was created for it. The constrained memory fixture shows the partial count and Unavailable app footprint, with extra image canvas around the component. These are test-host renders, not packaged-window captures. In-process SwiftUI accessibility inspection yielded an empty tree, so those assertions were not treated as valid AX evidence. Automatic appearance-triggered permission refresh now respects `automaticMonitoring: false` in isolated tests; normal app behavior and explicit Refresh Status remain active.

Final packaged native inspection through `cua.getApp` again timed out. The alternative launch API was unavailable in this environment. Packaged-window behavior, keyboard traversal, VoiceOver speech, and menu-panel layout remain unverified for these changes. No live Siri write, helper termination, login registration, permission request, model download, app installation, or notarization was performed by the regression fixtures. No whole-interface critique score or public-release qualification is asserted.

## Native audit follow-up — 2026-10-26

The native tool could inspect a uniquely identified review copy of today's package. Process inspection established that the development app had been running since 23 October, while the installed executable differed from today's build. The original process was left running. An extra installed instance opened during inspection and the temporary review instance were both quit normally; the original development process remained with its original start time.

`.build/native-review/AI Switch Review.app` was copied from the current package, given identifier `ch.habitusnet.aiswitch.review`, ad-hoc signed, and strictly verified. Its native window exposed today's new Privacy map, export disclosure, and disabled-action guidance. Because another instance owned the shared recovery journal, this review stayed in read-only states. Standard/Advanced navigation, all five workspace sections, Settings scrolling, diagnostic preview and Escape dismissal, Discover keyboard focus and empty-search recovery, and the live measured-memory map were inspected. Native AX observations establish labels/headings and the named shortcuts only; they do not certify VoiceOver speech. Screenshots were observed through the native tool, not archived as new fixture PNGs.

One remaining A4 instruction was corrected after that review: the Local AI download/import prerequisite now appears only while `canAct` is true. The final `swift test` run passed 100 cases (38 app, 62 core; one skipped, zero failures); log `.build/interface-audit-native-follow-up-tests.log`. Release packaging/signature results are recorded in `.build/interface-audit-native-follow-up-build.log`. No new test was added for the one-condition copy change. The review copy predates that final condition; the correction has source and regression/build evidence, rather than a fresh live recapture.

Still open: exact minimum packaged size, live dark/high-contrast/accent and menu states, long streaming content, full keyboard traversal, VoiceOver speech, writable-session transitions and live permission/recovery failures. A Tab press in Settings did not leave the window focus in this system configuration; its cause was not established. Original-identity relaunch and public-release qualification remain separate. See the detailed native follow-up in `INTERFACE_AUDIT_2026-10-26.md`.

## MenuSummary layout — 2026-10-27

Scoped to the menu companion and its `MiniReachRow`, using the owner's 09:58 menu screenshot as the incumbent reference. The native 350-point width and 18-point inset remain. Observations and changes form one group; resources, recovery, and work form another. Open AI Switch fills the panel's content width, with equal-width borderless destinations below it and Settings/Quit separated as utilities. Related rows use 8–10 points and groups use 12 points. Source names wrap and their state text shares a baseline with the adaptive reach strip; the strip reduces to a count before forcing the state to wrap. Existing navigation, recovery/work labels, Stop behavior, and keep-awake visibility remain represented.

`swift test` passed **101 cases across both bundles** (39 app, 62 core; one skipped, zero failures). `MenuLayoutTests` uses isolated defaults/journals and injected readings, including one pending change, partial memory measurement, a long provider name, and a retained Siri recovery record. No live Siri change or permission request is performed. Fixture sizes were **350 × 316 pt Standard**, **350 × 394 pt Advanced**, **350 × 409 pt long provider**, and **350 × 417 pt recovery**. Test log: `.build/menu-layout-tests.log`.

One batched light/dark fixture inspection and one confirmation round covered all four cases. The confirmation sets the fixture's control-active state to key so the native prominent button renders with its active accent; the product still follows system control state. Captures: `.build/menu-layout/{standard,advanced,long-provider,recovery}-{light,dark}.png`. They use the native window background in a test host, not the live menu's translucent material, hover, or VoiceOver speech. The HTML/CSS layout detector returned `[]` before and after editing; it does not validate SwiftUI, so the mechanical evidence is source constraints plus the native fixture checks. No custom colors, shadows, fonts, or motion were added.

The release package is built with `./build.sh --no-install`; final compilation/signature output is in `.build/menu-layout-build.log`. The installed app and existing running session are not replaced by this pass. Live menu-material contrast, pointer/focus behavior, and all runtime states remain checks for the next native polish pass. DESIGN.md records the implemented grouping; no broader interface redesign or release qualification is claimed.

## MenuSummary polish — 2026-10-27

Kept the layout pass's native dimensions, grouping, and controls. Compact states, readings, timestamps, loading copy, and enabled destination/utility labels now use semantic primary text; disabled borderless labels retain secondary text. Memory-pressure warning hue is limited to its symbol. Added destination help and the Stop Work stopping explanation. Corrected compact accessibility copy so Unknown and warning activity are not announced as “not active”; dormant activity retains that qualifier.

`swift test` passed **102 cases across both bundles** (40 app, 62 core; one opt-in case skipped, zero failures). The isolated native fixtures now cover Standard, Advanced, long provider/partial memory, recovery, Unknown, warning, and loading in light/dark appearances. Width remains 350 points; fitted heights are respectively 316/394/409/417/393/394/263 points. The new spoken-label regression test checks Unknown, dormant, and warning qualifiers. Test log: `.build/menu-polish-tests.log`. Release packaging and signature verification passed with `./build.sh --no-install`; log: `.build/menu-polish-build.log`.

One fixture batch and a loading-label confirmation were inspected. Captures are in `.build/menu-polish/`. A loading-light confirmation capture transiently omitted the prominent button's label while the dark capture retained it; fixture capture alone does not establish that live rendering state. Interior text samples for the Advanced fixture's destinations, utilities, and states changed from approximately 3.1:1 to 12.45:1 in light appearance and from 6.35:1 to 11.60:1 in dark appearance against the solid test-host background. These samples exclude antialiased edges and are not live translucent-menu contrast certification. Sample logs: `.build/menu-polish-contrast-before.log` and `.build/menu-polish-contrast.log`.

The current package was copied to the separately identified, ad-hoc signed native review app and opened successfully. Control-F8 did not reach the menu extras; the subsequent SystemUIServer inspection timed out. Live popup material, hover, full keyboard traversal, and VoiceOver speech remain unverified. No new critique snapshot was available, and none was closed. The temporary review app was quit normally; a subsequent process check found no AI Switch process. The installed app was not replaced, and the owner's earlier session was not intentionally restarted. These changes remain uncommitted and do not establish public-release qualification.

Retry at the owner's request: the review package reopened successfully, and its executable UUID matches the packaged app (`6DC3B3B9-5583-3712-9D17-AAFC41AE1599`). Selecting Overview before Control-F8 still left the native observation on the workspace; the app screenshot excludes the menu-bar icon. SystemUIServer was not retried. Requested that the owner open the review app's brain popup so it can be inspected, and left the review app open for that handoff. No additional interface changes or new live-menu verification resulted from this retry.

After the owner opened the popup, native screenshot and AX inspection at 18:55 reached the actual MenuBarExtra panel. The Advanced panel displayed complete source/state labels, adaptive reach icons, the change link, measured memory, primary pressure wording with an orange symbol, No model loaded, the full-width Open AI Switch label, three destinations, and utilities without clipping. AX exposed the destination help and full source/reach descriptions. Clicking Open AI Switch dismissed the popup and activated the Overview workspace, confirmed by the resulting AX tree and screenshot. This verifies the observed light-appearance layout and primary mouse path; it does not resolve the earlier loading-fixture capture anomaly or establish translucent-background contrast across wallpapers. Tab, then Tab after clicking the panel heading, and Option-Tab after the exposed Raise action all retained focus on the system dialog with no visible control focus. The cause remains unestablished in this macOS configuration; Full Keyboard Access settings were not changed. Complete keyboard traversal, pointer hover presentation, and VoiceOver speech remain open. The review app is left on Overview. No additional code changes were made, and tests/build were not repeated for this inspection-only follow-up.

## Main workspace and Privacy refinement — 2026-10-27

The owner requested audit, review, repair, and polish of the main window, then emphasized relatable visual explanations for Standard and readily available technical depth for Advanced. The source/native audit found six issues recorded in `INTERFACE_AUDIT_2026-10-26.md`: misleading full-map Unknown speech, identical Privacy density in both perspectives, overly stretched list readings, repeated/muted limitations, late pane actions and mixed app/OS settings, and a startup baseline/storage race.

Standard Privacy now uses the shared source-to-reach diagram, plain pane purposes, and native disclosures for detailed readings and additional panes. Advanced retains the full reading list. Familiar SF Symbols, explicit state words, and visible evidence limits accompany the relationships; they do not claim usage, permissions, or privacy guarantees. Both perspectives retain the same readings and controls. Pane actions moved beside their headings, long lists stack beneath labels, material caveats use primary callout text, repeated provider caveats remain in every spoken description, and AI Switch warning preferences have a separate heading. Unknown and warning reach are no longer called inactive. Initial baseline creation waits for the journal's ownership decision instead of reporting startup as storage failure.

Final `swift test` passed **106 cases** (44 app, 62 core; one opt-in case skipped, zero failures). New regression coverage checks first-observation ordering, full-map Unknown/warning/dormant announcements, preserved spoken limitations, and eight native workspace configurations: five sections in Advanced, wide Advanced Privacy, Standard Privacy, and Standard Unknown readings. The minimum fixture's usable workspace is 840 × 610 points plus the native toolbar (52 points on this host); the wide fixture uses 1260 × 820 usable points plus toolbar. The first size assertion incorrectly counted the toolbar as usable content; the host was corrected rather than reducing product layout requirements. Log: `.build/workspace-polish-tests.log`. Swiftbuild emitted a missing-creator warning for the generated Cmlx resource bundle; compilation and both test bundles completed successfully.

Light/dark fixtures are under `.build/workspace-polish/`. The first transparent host produced unusable captures; the host now draws a native window background. Sidebar/AppKit list rendering remains absent from these cached captures, so they establish detail content rather than full-window appearance. The batch covered every fixture; confirmation of Overview after the startup fix no longer shows the spurious storage warning. No pixel-perfect or contrast certification is inferred from test-host images.

`./build.sh --no-install` passed release compilation, resource packaging, ad-hoc signing, and strict signature verification; log `.build/workspace-polish-build.log`. The separately identified review copy was refreshed and verified. Its executable UUID matches the package (`9FEDD1DA-3540-37F9-8BD8-5C0EB9D16AD3`). Native screenshot/AX inspection covered all five sections, Standard/Advanced Privacy, revealing the full primary evidence and additional panes, and returning the Advanced detail to the top. Command-1/2/4/5 selected the expected destinations; Tab gave Discover search a visible focus ring and the expected focused AX element. Source/reach labels, the single visible provider caveat, heading-level pane actions, and stacked lists appeared in the running app. These screenshots were observed through the native tool, not archived as fixture PNGs. No Siri control, reclamation, model download/load/generation, history clearing, or export save was performed.

Still open: full keyboard traversal and VoiceOver speech, live dark/high-contrast/accent variants, every permission/recovery failure, long streaming sessions, and broader OS/hardware qualification. The independent scored critique remains pending the unanswered sub-agent permission choice required by the Impeccable critique playbook; no independent critique score, detector validation of SwiftUI, or critique snapshot is claimed. The review app is left open on Standard Privacy with its evidence disclosures collapsed. The installed app is unchanged and all changes remain uncommitted.


### Independent workspace critique repairs — 2026-10-27

The authorized independent critique scored the preceding workspace **26/40 (Acceptable)** and recorded five priorities in `.impeccable/critique/2026-10-27T19-01-52Z__sources-aiswitch-workspaceview-swift.md`. That is a pre-repair score; this pass does not assign a replacement score. It supersedes the earlier note that independent review was awaiting permission.

All five priorities now have source repairs: configuration language and evidence-qualified accessible source labels; named Standard review topics and explicit membership of observed preferences; recovery/active work before the map; an evidence-bounded Apple Intelligence scope explanation; and task-specific Discover destinations. Typed ephemeral focus reveals requested content directly and provides a native Back link. Normal navigation, perspective changes, and change-review requests clear focus. Existing change confirmations and OS/inference safety gates remain.

Final `swift test` completed **109 tests across both bundles** (47 app, 62 core; one opt-in case skipped, zero failures). The final log is `.build/workspace-repair-tests.log`. An earlier navigation assertion exposed a test setup error: the capability loop intentionally switched to Advanced, but a later Standard assertion did not reset the perspective. The test now explicitly establishes Standard and the final suite passed. New regressions cover configuration/evidence speech parity, every counted preference and manual-check topic, all capability destinations and focus resets, and recovery/active-work priority. `git diff --check` passed.

Fourteen light/dark fixture configurations (28 PNGs) are in `.build/workspace-repair/`: five Advanced sections, wide Privacy, Standard Privacy, Unknown Privacy, five focused tasks, and recovery-first Overview. One batched inspection and one focused confirmation followed removal of a redundant task heading. Cached test-host captures still omit sidebar material and can transiently omit or shift title text; paired variants and source support the content findings, but these captures do not certify full native rendering, contrast, or focus behavior. The recovery fixture uses an isolated operation journal and does not change Siri.

`./build.sh --no-install` passed release compilation, resource packaging, ad-hoc signing, and strict signature verification; log `.build/workspace-repair-build.log`. A separate signed review copy was prepared at `.build/native-review/AI Switch Interface Review.app`. The first native inspector attempt returned **aborted** without a UI state. After server recovery, the separate review app opened successfully, although launch/inspection stalled for about 17 minutes despite the requested short timeout. Subsequent native actions returned promptly. Screenshot/AX inspection confirmed named Standard topics and preference membership, evidence-qualified source labels, Mail topic → focused guidance → Back to full Privacy, Siri app learning → its manual-check row while retaining Standard, and Advanced Discover → visible AI process table → Back to full Overview. Perspective switching and Command-2 navigation returned to full Standard Privacy at the top, where the review app is left open. The source scope and native process disclaimer preserve configuration/capability versus actual-use limits. These screenshots were inspected through the native tool, not archived as PNGs. The older review process was preserved after its main window became unavailable. The installed application was not replaced. No Siri write, reclamation, download, load, generation, history clearing, or export save was exercised.

All five implementation repairs are complete, supported by source, regression tests, fixtures, and the bounded native checks above. Every priority from the exact processed critique snapshot is addressed; its historical 26/40 score remains unchanged. The storage close helper returned exit 2 without output for both relative and absolute resolved targets, so successful storage closure is not claimed and the historical snapshot is retained. Recovery-first rendering was verified with the isolated fixture/source and active-work priority with lifecycle tests; those mutation states were not created in the live read-only review app. Full keyboard/VoiceOver, appearance variants, runtime failure paths, and broader release qualification remain separate gates. Changes remain uncommitted.


### Keyboard, VoiceOver, and navigation hardening — 2026-10-28

Scoped Impeccable harden pass over workspace navigation, the diagnostic export sheet, and full/compact source speech. The current working tree and repository guidance were checked before edits. Native computer-use inspection failed: direct access to the existing review binding reported `Sky Computer Use native pipe startup failed`; surface inventory returned no apps/browsers with the same native-pipe error. Resetting the computer-use client and repeating inventory returned the same error. No app launch, system keyboard setting change, VoiceOver toggle, or live interaction is claimed for this pass. Previous-day native checks remain historical evidence.

Source-confirmed gaps and repairs:

- The focused Back link had no key equivalent. It now supports Command-[ while present, with the same return behavior and native control styling. No additional keyboard tab stop or global key-event handler was added.
- Replacing the detail location removed the originating control without an explicit screen-reader focus destination. The heading now requests VoiceOver focus when a new location mounts and speaks the focused task plus its parent section. Perspective joins section/task in the location identity. Sampling and status updates leave this identity stable. This uses SwiftUI's documented `AccessibilityFocusState`/`accessibilityFocused` contract; actual focus transfer remains unverified.
- The diagnostic preview declared neither Cancel nor Save keyboard roles. Escape now invokes Cancel; Return invokes Save JSON and opens the existing native save panel. The preview heading is semantic, and the accessibility escape action cancels the sheet. No export was saved during validation.
- Full source speech could concatenate a period-terminated scope/caveat with another period; compact speech omitted Apple Intelligence's separate-review scope. Shared sentence joining now preserves scope/evidence, Unknown, Unicode names, and existing punctuation without doubled boundaries. A regression checks actual full and compact source descriptions.

Verification: `swift test --filter WorkspacePresentationTests` passed eight tests. After the final location-identity correction, `swift test` completed **110 tests** (48 app, 62 core; one opt-in case skipped, zero failures), including isolated native layout fixtures and the existing capability/return/reset regressions. Logs: `.build/keyboard-hardening-focused.log` and `.build/keyboard-hardening-tests.log`. The first sandboxed test attempt stopped before compilation because the compiler cache was inaccessible; the cache-enabled runs above passed. `git diff --check` passed. No additional pixel review or native accessibility-tree capture was possible. `./build.sh --no-install` then passed release compilation, resource packaging, ad-hoc signing, and strict signature verification (58.96 seconds); log `.build/keyboard-hardening-build.log`. The current package is `build/AI Switch.app`; the installed copy and earlier review app copies were not replaced.

Apple API reference: https://developer.apple.com/documentation/swiftui/accessibilityfocusstate . These API semantics support the implementation; they do not establish observed VoiceOver behavior.

Remaining interactive acceptance checks: traverse Standard and Advanced with Tab/Shift-Tab and Full Keyboard Access; verify focus rings and ⌘[ while a focused task is open; confirm VoiceOver announces the new task heading and can read its controls/caveats; confirm sampling does not steal reading focus; exercise export Escape/accessibility escape and Return/save-panel cancellation, including return focus; and retest the actual menu popup's unresolved keyboard traversal. Native controls and the existing command mappings were preserved. No live-keyboard or VoiceOver qualification is claimed. Work is uncommitted; the installed copy and existing review processes are unchanged.

## PR #7 built-app checks — notification click and What changed placement — 2026-11-06

Checks of two PR #7 fixes in a packaged app: opening the workspace from a notification click, and What changed keeping its place for the rest of an Overview visit. PR #7 had already merged (`c5de241`, 2026-11-04) when these checks ran, so they did not gate the merge.

**Build tested.** `4be73e3`, the PR #7 branch before merge. `./build.sh --no-install` passed (log `.build/pr7-review-build.log`). The merged `main` also contains `bc2e23b`, a one-line Copilot Autofix change in `MenuBarIcon` that opens the workspace if a click request is already waiting when the icon wires workspace opening. That line was reviewed in source but was not in the tested build.

**Setup.**
- **Isolated copy.** The package was copied as "AI Switch PR7 Review" with the bundle identifier `ch.habitusnet.aiswitch.pr7-review` and re-signed ad hoc. It was launched with `CFFIXED_USER_HOME` pointing to a scratch home, so its journal, writer lock, and `exposure-baseline.json` stayed in that folder. Its app preferences went to the separate `ch.habitusnet.aiswitch.pr7-review` domain, because cfprefsd ignores `CFFIXED_USER_HOME`.
- **Real readings.** The copy read this Mac's real settings: Apple Intelligence On, Siri Off, ChatGPT installed but not enabled.
- **Owner data untouched.** The owner's running development instance (from the `technical-preview` worktree) and their `exposure-baseline.json`, dated 2026-10-16, were not touched.
- **How the copy was driven.** Only Accessibility actions (AXPress and menu items) through a small AXUIElement walker. There were no keystrokes and no mouse events. The order of What changed and the map was read from the vertical positions of the "What changed" and "What AI can reach" headings.

**What changed placement: passed.**
- **Pending change.** One pending change was made by editing only the copy's baseline (Dictation On → Off). After relaunch, What changed (y 402) appeared above the map (y 612) and listed "Dictation: changed from Off to On".
- **Mark as Reviewed** wrote only the copy's baseline. What changed stayed above the map (402 vs 477).
- **Perspective switch.** View › Perspective › Advanced changed the subtitle to the Advanced wording, and What changed stayed above the map (402 vs 477). Switching back to Standard gave the same result. Before the fix, these switches remounted Overview and moved What changed below the map.
- **Leaving Overview.** Opening Privacy and then Overview put the map first again (402 vs 1097), which is correct with nothing pending.

**Notification click with the window closed: passed.**
- **Permission.** The copy's first permission request was declined or dismissed. The owner then allowed notifications for it in System Settings, and the copy's Settings read "Notification delivery: Allowed".
- **Setup.** `notifiedOS` was cleared in the copy's domain only, the copy was relaunched, and its window was closed through Accessibility. The Apple Intelligence warning banner appeared about 25 seconds later.
- **First press missed.** The banner had timed out before the press, and usernoted logged no response.
- **Second press.** Finding the banner and pressing it in one step worked at 08:25:54. usernoted logged "Notifying UserNotifications client … about response" and "Bringing app ch.habitusnet.aiswitch.pr7-review front for response". The workspace window opened on Overview with What changed (y 402) above the map (y 502). Nothing was pending, so only the click request put it first. A screenshot showed the window in front of the other apps.

**Not verified.**
- **Click before any window appears.** The app opens its workspace window on every launch, including after the window was closed before quitting. In the test above, the window's own `onAppear` had already wired opening, so the new `MenuBarIcon` wiring and `bc2e23b` were not exercised. No launch path that skips the window was found.
- **Other PR #7 fixes** were not checked in the built app: the RemoveMacAI Unknown reading, the Changed tags on Privacy's "None" rows, the alert-gate migration save, and the cached comparison. Automated tests cover the reader, migration, and comparison behavior; the two Privacy "None" row tags remain unverified.

**Cleanup.** The copy, its scratch home, and its preferences domain were deleted. Its entry in System Settings › Notifications remains; the owner can remove it there. No Siri write, reclamation, model work, history clearing, or export was performed.
