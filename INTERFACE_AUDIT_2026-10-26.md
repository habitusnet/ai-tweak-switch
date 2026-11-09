# Native interface audit — 2026-10-26

**Current status:** all four findings below are implemented and, with the later follow-ups in this file, were merged to `main` in PR #6. Mentions of the working tree or uncommitted work below describe the state when each section was written. The original assessment is preserved; implementation and verification are recorded in the follow-up at the end and in VALIDATION.md.

**Latest verification:** the native read-only review now works through a temporary review copy. All five sections, Settings, keyboard navigation/search, and diagnostic preview dismissal were inspected. One remaining contradictory prerequisite instruction was corrected. See the native follow-up below for its scope and remaining gates.

Technical audit of the current source at `0972fb8`, covering all five workspace sections, Standard and Advanced perspectives, Settings, the menu companion, confirmations, diagnostic export, and inference lifecycle views. This is the technical audit requested alongside Impeccable critique. The separate independent design critique is pending the skill's required sub-agent permission choice; it has not been performed or scored.

## Verdict and evidence

The implementation uses a coherent native macOS foundation: NavigationSplitView, native grouped Settings, SF Symbols, system text roles, semantic colors, and standard dialogs. The largest confirmed problems concern truthful disclosure and feedback reaching the window where the user acted.

Provisional source-based audit score: **16/20 — Good, with specific fixes required**. This score describes implementation evidence, not rendered accessibility or release qualification.

| Dimension | Score | Evidence and limits |
| --- | --- | --- |
| Accessibility | 3/4 | Explicit labels, headings, reading representations, status announcements, and keyboard commands. Disabled prerequisites are not consistently explained. Live VoiceOver and keyboard traversal remain unverified. |
| Performance | 3/4 | Detached probes, actor-based journal/runtime work, lazy transcript/history content, 50 ms output buffering, and visibility-aware sampling. No new frame-time, startup, CPU, or energy measurements. |
| Appearance and theming | 3/4 | Predominantly semantic system styles and text roles. Custom memory Canvas labels and accent-dependent reach treatments still require current appearance/contrast inspection. |
| Platform conformance | 4/4 | Source expresses a native Mac utility, with a split workspace, menu companion, native Settings and dialogs, standard shortcuts, and SF Symbols. No verified web-port pattern. |
| Adaptivity | 3/4 | Wrapping action groups, stacked setting rows, flowing reach chips, scrolling content, and an explicit minimum window size. Current packaged minimum-size, long-content, and streaming layouts were not visually verified. |

Confirmed findings: **0 P0, 2 P1, 2 P2, 0 P3**. Evidence gaps below are not counted as confirmed product defects. macOS keyboard/pointer conventions apply; mobile touch-target and phone-layout rules were not imposed.

## Confirmed findings

### A1 — P1: Export disclosure contradicts the saved data

- **Location:** History → Preview Diagnostic Export; `Sources/AISwitch/WorkspaceView.swift:109`, `Sources/AISwitch/AppModel.swift:1030`, `Sources/AISwitchCore/ExposureMap.swift:722`.
- **Category:** Disclosure and error prevention.
- **Evidence:** The sheet says the export excludes setting values. `previewExport()` encodes the entire reviewed `ExposureBaseline`, including row labels and values, reviewed date, UID, OS version/build, and reader identifiers. The baseline is included whenever available. The JSON itself is previewed, and saving remains an explicit action; no automatic upload was found.
- **Impact:** A user can save a diagnostic file under an inaccurate assurance about its contents. This weakens informed review before the user later shares that file.
- **Recommendation:** Make the disclosure match the accepted export policy. If retaining the baseline, explicitly list its setting values and local/OS identifiers; distinguish redacted operation records from the exposure baseline. Preserve preview-before-save. Verify the contract with an export fixture containing a baseline.
- **Suggested command:** `$impeccable clarify`.

### A2 — P1: Settings failures are displayed only in another window

- **Location:** Settings Startup/warnings; `Sources/AISwitch/AppSettingsView.swift:4`, `Sources/AISwitch/AppModel.swift:624`, `Sources/AISwitch/AppModel.swift:998`, workspace message presentation at `Sources/AISwitch/WorkspaceView.swift:60`.
- **Category:** Feedback, accessibility, and recovery.
- **Evidence:** Login registration failures and notification authorization errors assign `model.message`. Settings does not render that message. The workspace renders it in its bottom status area. The menu companion also does not render general messages. Native announcements exist, but they do not supply persistent visual feedback to a user with the workspace closed.
- **Impact:** A Settings action can fail while the relevant explanation and next step remain in a closed or obscured workspace. Status rows still show some resulting state, but do not expose the operation-specific failure.
- **Recommendation:** Show relevant action outcomes in Settings beside their control, or through a shared visible status component. Keep persistent storage notices separate. Avoid duplicating VoiceOver announcements when multiple windows display one outcome. Verify the failure path with the workspace closed.
- **Suggested command:** `$impeccable harden`.

### A3 — P2: Memory summaries drop uncertainty preserved by the data layer

- **Location:** Advanced Overview memory legend and menu memory summary; `Sources/AISwitch/MemoryViews.swift:59`, `Sources/AISwitch/MemoryViews.swift:134`, `Sources/AISwitch/MemoryViews.swift:257`.
- **Category:** Status accuracy and accessibility.
- **Evidence:** `MemoryMapView.parts` maps a nil app footprint to zero; the legend formats it as a numeric byte count. Helper group byte totals include only measured copies. The menu's visible and spoken totals use that sum without qualifying unmeasured copies. With helpers present but every footprint unavailable, it can state zero bytes. The detailed helper list and insight lines preserve more uncertainty, so the problem is inconsistent presentation rather than loss in the core model.
- **Impact:** The compact summary can imply no memory use when measurement failed, or present a partial measurement as the total. Screen reader users receive the same unqualified menu claim.
- **Recommendation:** Carry availability into chart parts and summaries. Display Unknown/Unavailable for unreadable app footprint; qualify partial helper totals as measured and state the unmeasured count in both visible and spoken text. Distinguish no catalogued helpers from unmeasurable helpers.
- **Suggested command:** `$impeccable harden`.

### A4 — P2: Disabled-action explanations are incomplete and occasionally inaccurate

- **Location:** Settings toggles/library selection at `Sources/AISwitch/AppSettingsView.swift:13`, `:33`, `:49`; Local AI model selection/import/removal at `Sources/AISwitch/WorkspaceView.swift:284`; Repeat Prompt with Current Settings at `Sources/AISwitch/WorkloadViews.swift:143`.
- **Category:** Accessibility and recovery.
- **Evidence:** The reusable `disabledReason` helper is used for several prominent actions, but other controls are disabled through `canAct`, `permissionsBusy`, or loaded-model state without an equivalent reason. The Repeat Prompt hint reports “Load a model first” whenever `canGenerate` is false, including a loaded model blocked by active work or unavailable recovery storage.
- **Impact:** Users cannot consistently tell whether to wait, unload, load, or repair recovery storage. An inaccurate prerequisite sends them toward an action that cannot resolve the problem.
- **Recommendation:** Derive explanations from the actual blocked condition. Show shared blocking state near each affected group, supplement it with a matching accessibility hint, and retain local explanations for model ownership and runtime prerequisites. Do not rely exclusively on hover help for essential recovery guidance.
- **Suggested command:** `$impeccable clarify`.

## Coverage and retained strengths

| Surface | Inspected evidence | Result / remaining check |
| --- | --- | --- |
| Overview, Standard and Advanced | Workspace, exposure/change map, next-step, memory and process source | Strong distinction between observations and actions. A3 applies to memory summaries. Current visual composition remains unverified. |
| Discover | Capability search, evidence/tradeoff/recovery disclosures, destination validation | Search empty state and explicit destinations exist. No confirmed technical defect from this pass. |
| Privacy | Settings map, provenance and limitations, folder sizing, Siri confirmation, data flows | Unknown states and reader limitations are explicit; unsupported OS warning persists. Current packaged layouts need inspection. |
| Local AI | Readiness-driven actions, settings, presets, conversation, stop/unload, comparisons | Complete lifecycle is represented; Stop and Unload remain distinct. A4 applies. Long streaming conversations and composer reachability require live review. |
| History and exports | Recovery-first grouping, timeline, restore/keep-current actions, clear confirmation, export code | Recovery is prominent and resolved generations are grouped. A1 applies. |
| Settings | Native grouped form, permission state and storage controls | Native organization and permission distinctions are strong. A2 and A4 apply. |
| Menu companion | Reach summary, memory, change link, active work, destinations | Compact access and stop controls exist. A3 applies. Long provider names and all failure states need live inspection. |
| Sheets/dialogs and Quit | Source for Siri/reclamation/removal/clear/export/quit | Material consequences and recovery limits are stated. Focus placement, Escape/default actions, and VoiceOver traversal are not certified. |

Preserve the system typography/materials, the distinction between unknown and off, explicit readback limits, persistent recovery-storage notice, privacy-preserving transcript handling, and the separation of Stop, Unload, and model-file removal.

The recurring gap is **presentation parity**: information exists in the model or detailed view but is weakened or absent in a compact summary, helper hint, export disclosure, or separate window. Fix that shared contract before broad visual changes.

## Verification and limitations

- `./build.sh --no-install`: passed after rerunning with normal compiler-cache access. The initial sandboxed attempt failed because it could not write the Clang module cache. Packaging and strict signature verification passed with the script's default ad-hoc signing. The installed app was not replaced. The source was rebuilt, but the generated Info.plist still identifies version 0.4.0/build 11, as hardcoded in the current script.
- `swift test`: 62 tests executed, one skipped, zero failures. Existing suite only; no tests or product code were added or changed. This includes the existing window-layout regression. It does not prove rendered-native acceptance.
- `git diff --check`: passed before report creation. Initial working tree had only untracked `.claude/` and `.gstack/`; they were left untouched.
- Native `cua.getApp` for the exact packaged path repeatedly returned `timeoutReached`, including after rebuilding. Bundle-ID selection separately reported ambiguity with the installed copy. No reliable current app screenshot or accessibility tree was obtained. These are tooling observations, not evidence that the app itself cannot launch.
- Inspected the historical Settings capture at `.impeccable/review/polish/settings.png`. It agrees with the native grouped Settings structure, but predates the current source. Other archived October 13–14 captures predate later navigation and map work and were not treated as current evidence.
- The old navigation-displacement report is not carried forward as a current defect: current source and validation records contain a fix plus a regression test. Fresh packaged visual acceptance remains a separate check.
- Current light/dark/high-contrast, accent variations, minimum-size/long-value behavior, full keyboard traversal, VoiceOver speech, focus transitions, sustained streaming, performance/energy budgets, and permission-service failure behavior remain unverified. No contrast failure or performance regression is asserted without measurement.
- Native technical audit used source and existing tests. No HTML detector, browser overlay, or local web server applies to these SwiftUI surfaces. No system preference writes, helper termination, model downloads/generation, installation, or publication were performed for the audit.

## Recommended sequence

1. `$impeccable clarify`: align export disclosure with actual data and replace inaccurate disabled prerequisites.
2. `$impeccable harden`: surface Settings failures where they occur and preserve missing/partial memory state in every summary.
3. `$impeccable adapt`: verify the current packaged app at 840 × 610 and its default size, including a long conversation, long names, and relevant permission/storage failures; fix only reproduced layout defects.
4. `$impeccable polish`: verify the resulting native hierarchy, keyboard/focus behavior, appearances, and accessible feedback in one bounded pass.

These are recommendations, not implemented fixes. They can be requested separately or together. Re-run `$impeccable audit` after fixes. The independent design critique and its heuristic score remain pending the explicit permission choice required by the critique playbook.

## Implementation follow-up — 2026-10-26

The owner authorized addressing all four findings. The working tree now implements:

- **A1:** the preview explicitly names reviewed setting values, provider/app identifiers, local user ID, and macOS version/build alongside redacted operation metadata. Export contents and preview-before-save behavior remain unchanged.
- **A2:** Settings and the workspace use one selectable, dismissible status component. Announcements remain in AppModel only. Notification authorization failures are no longer replaced immediately by a generic delivery message. Login registration is injectable for a failure test that performs no actual registration.
- **A3:** helper summaries preserve complete, partial, unavailable, and empty states. Chart parts retain nil app footprint; the unassigned remainder says Other or unmeasured when attribution is incomplete. Canvas, legend, menu, and spoken compact summaries retain the measurement qualifiers.
- **A4:** shared prerequisite explanations distinguish active work, permission requests, missing recovery storage, a loaded model, imported ownership, and inference readiness. Settings and affected workspace groups also show blocking guidance in text. Repeat controls no longer tell a user with a loaded model to load it when work or storage is the blocker.

`swift test` passed **100 tests across the two XCTest bundles: 38 app tests and 62 core tests, one skipped, zero failures**. The earlier 62-test audit count above referred only to the core bundle. Regression checks cover export baseline contents without draft text/paths, registration error retention with Settings alone, native layout constraints, memory availability distinctions, and blocked repeat actions during generation and after journal failure. Automatic view-lifecycle permission refresh respects the existing isolated test mode; normal app refresh and explicit Refresh Status retain their behavior.

Light/dark fixture captures were inspected in `.build/interface-audit-fixes/`. The Settings failure is visible below the form in both appearances. The memory fixtures show measured/unmeasured qualifiers and Unavailable app footprint; their image canvas includes extra space and is not a packaged-window capture. Attempts to inspect the in-process SwiftUI accessibility tree returned no content, so no VoiceOver certification is claimed. This follow-up records implementation and focused verification; it does not assign a new whole-interface score or complete the independent design critique. See VALIDATION.md for the final packaging result and remaining checks.

## Native follow-up — 2026-10-26

### Correct build and session isolation

Process inspection found a development instance running since 23 October from `build/AI Switch.app`; it predates today's binary replacement on disk. Opening by display name also launched the distinct installed binary. A window from either old instance is not proof of today's source. The extra installed instance opened during review was quit normally.

To inspect current code without stopping the existing session, the packaged app was copied to `.build/native-review/AI Switch Review.app`, assigned the temporary identifier `ch.habitusnet.aiswitch.review`, and ad-hoc signed and strictly verified. This was a copy of the current package, not an installed replacement. The review app correctly reported that another instance owned recovery storage, so recorded mutations stayed unavailable. All checks below were read-only. The review instance was quit normally afterwards; process inspection confirmed that only the original development instance remained, with its original start time.

### Live checks completed

| Surface | Observed result |
| --- | --- |
| Standard Overview | Current exposure summary, new-reading enrollment, recovery-storage notice, and the three-section sidebar rendered at the default opening size. |
| Privacy | Command-2 selected Privacy in Standard. Current settings/provenance rows and their limitations appeared in the native AX tree and screenshot. |
| Settings | Command-Comma opened Settings. Disabled login, warning, and library controls exposed the recovery-storage prerequisite in AX help and visible text. Scrolling reached Data and recovery. |
| History/export | Command-3 selected History in Standard. The corrected disclosure appeared above the actual baseline and redacted operation JSON. Escape dismissed the preview back to History. No file was saved. |
| Advanced navigation | Switching the temporary review app to Advanced exposed all five destinations. Command-4 selected Local AI; its model/import/download controls exposed the storage prerequisite. |
| Discover | Command-2 selected Discover in Advanced. Tab focused search with a visible focus ring. A typed nonmatching query showed No Results with recovery guidance; Command-A/Backspace cleared the query. |
| Advanced memory | Native screenshots and AX readings showed the current measured-memory chart, legend, helper list, and measured-total wording. Missing/partial values remain covered by the earlier fixtures and regression tests, rather than being inferred from this fully measured live sample. |

The review found one additional A4 case: Local AI still said “Download or import a model to enable loading” while recovery storage blocked those actions. That instruction now requires `model.canAct`, so it appears only when preparation is actually available. The existing action gates remain unchanged. The final regression suite passed 100 tests across both bundles (one skipped, zero failures); log: `.build/interface-audit-native-follow-up-tests.log`. This small correction was made after the live review copy was created, so its final evidence is source plus regression/build verification rather than a fresh live capture.

### Remaining qualification

- Full Keyboard Access traversal and VoiceOver speech: native AX labels/headings and selected shortcuts were checked, but a Tab press in Settings left focus at the window in the current system configuration. This does not establish the cause or a product defect.
- Exact 840 × 610 packaged-window behavior, long-value/streaming conversation layouts, live dark/high-contrast/accent variants, and menu-panel layout.
- Writable-session behavior, live permission failures, generation, Stop/Unload transitions, and recovery actions: intentionally excluded while another session owned the journal. Earlier isolated tests remain separate evidence.
- The original package identity's launch/relaunch path and release signing/notarization. The uniquely identified ad-hoc review copy proves only the inspected current-code states.

No new whole-interface score or independent design-critique score is assigned. No broader redesign was performed. The useful next step is an owner-controlled restart of the stale development session after saving any unsaved conversation, followed by the remaining writable-session and accessibility checks.

## Main workspace follow-up — 2026-10-27

Technical source audit and native walkthrough, centered on the supplied Privacy screenshot and the five-section main window. The owner emphasized that visual relationships should make topics and affected apps understandable, with relevance leading in Standard and technical depth available in Advanced. The independent design critique has not run: its explicit sub-agent permission question remains unanswered. No heuristic score or critique snapshot is claimed.

### Native technical assessment

Native conformance passes for the inspected path: SwiftUI navigation, segmented perspectives, SF Symbols, native controls/disclosures, semantic appearance, and AppKit windows remain the system. No web-style controls, replacement branding, or decorative dashboard was introduced.

| Dimension | Scoped score | Evidence and remaining limit |
|---|---:|---|
| Accessibility | 3/4 | Heading/action semantics and corrected spoken states; Discover search has visible keyboard focus. Full traversal and VoiceOver speech remain open. |
| Performance | 3/4 | Finite pane rows, asynchronous readers, and no new animation or image decoding. No numerical startup/idle/frame-time qualification. |
| Appearance | 3/4 | Semantic text, warning symbols, and readable light/dark fixture detail. Live high-contrast/accent variants remain open. |
| Native conformance | 4/4 | Native navigation, controls, disclosure, symbols, and pointer route in the inspected macOS window. |
| Adaptivity | 3/4 | Eight constrained/wide workspace fixtures fit; long lists stack. Long streaming and broader OS configurations remain open. |
| **Total** | **16/20** | **Good, with specific qualification gaps; a technical audit score, not an independent design critique.** |

The initial scan found no P0, one P1, and five P2 issues. The working tree repairs all six:

| ID | Priority and impact | Repair |
|---|---|---|
| M1 | **P1:** the full reach map announced Unknown/warning sources as inactive, supplying certainty the reader did not have. `ReachConnection.spoken`. | Reserve inactive for dormant state and explicitly preserve Unknown activity. Regression covers Unknown, warning, and dormant sources. |
| M2 | **P2:** Standard Privacy exposed the same dense technical reading table as Advanced. This offered little help to someone who recognizes apps but not system terminology. `SettingsMapView`. | Standard leads with source-to-feature/data relationships, visible limits, familiar symbols, plain pane purposes, and two native disclosures. Advanced retains every pane/readout expanded. |
| M3 | **P2:** lists crossed the page as trailing values; compressed text could keep ViewThatFits in its first candidate. `SettingRow`. | Put longer list values beneath their label and test intrinsic widths before choosing a horizontal pair. Preserve selectable values and narrow-width fallback. |
| M4 | **P2:** the same provider limitation appeared three times; essential caveats shared faint caption styling, while Unknown/Needs checking could be repeated aloud. `SettingRow` and reach views. | Share the visible provider caveat, retain it in each spoken description, use primary callout text for material limitations, keep essential reach labels primary, and remove exact duplicate provenance words. Warning hue stays on symbols. |
| M5 | **P2:** pane actions followed the long reading block, and app warning preferences looked like further OS readings. `SettingsMapView.group`. | Place actions at pane headings and distinguish AI Switch warnings with a native heading/separator. Pane titles and paths remain exact; uncertain links still open only the documented fallback. |
| M6 | **P2:** a fast initial observation could attempt baseline creation before journal ownership resolved, showing a false storage warning. `AppModel.observeExposure`. | Await journal startup before first-baseline work. A new first-observation test verifies writable startup creates a baseline without the spurious warning. Real storage failure still blocks saving. |

The strongest existing elements are worth retaining: visible sidebar selection, consistent source/reach diagrams, explicit observation limits, recoverable-operation history, separate app-data flow explanations, and native action confirmations. Symbols reinforce words; a dashed connector never establishes that data was accessed, and an Unknown reading never implies Off or safe.

### Additional recommendations, in priority order

1. **Complete keyboard and VoiceOver qualification** before spending another pass on decoration. Exercise perspective switching, disclosures, primary actions, sheets, and return focus with Full Keyboard Access; the earlier menu focus issue still has no established cause. Use `$impeccable harden` for a reproduced defect.
2. **Extend the Standard reading order to History:** what changed → what it affects → what can be restored → optional technical receipt. Keep identifiers and model revisions readily inspectable in Advanced. The current timeline already supplies useful before/after visuals. Use `$impeccable clarify` and `$impeccable distill` on that bounded surface.
3. **Give Privacy's two tasks a direct local route:** reviewing Mac AI settings and understanding AI Switch's own stored data. The new Standard disclosures reduce scrolling, but a native local selector could make app-data facts easier to find. Validate that information architecture with the owner before changing navigation. Use `$impeccable shape`, then `$impeccable polish` after implementation.

Validation: 106 cases (one skipped, zero failures), release packaging/signature verification, eight light/dark fixture configurations, and native inspection of all five sections plus both Privacy perspectives. Exact commands, fixture limitations, executable identity, and remaining checks are recorded in the main-workspace entry in `VALIDATION.md`. The installed copy is unchanged and the work is uncommitted. The technical review and repair are complete for this scope; independent critique remains pending the explicit reviewer choice.


### Independent critique and repairs — 2026-10-27

The owner authorized two independent reviewers. Their completed critique scored the pre-repair workspace **26/40 (Acceptable)**. This supersedes the earlier pending-reviewer status; it is not a post-repair score. The exact processed snapshot is `.impeccable/critique/2026-10-27T19-01-52Z__sources-aiswitch-workspaceview-swift.md`.

| Priority | Implemented repair |
|---|---|
| P1: configuration presented as activity | On/enabled, Off/not enabled, and Unknown wording; current-request qualifier; material evidence limits carried by full and compact accessible source descriptions. |
| P2: unnamed Standard checks and count members | Six familiar topics name seven unreadable settings, with symbols, plain purposes, and focused guidance links. Standard Privacy names Apple Intelligence, Siri, and Dictation with their observed values. |
| P2: urgent actions below the map | Recovery and active-work next steps render before general observations. |
| P2: enabled Apple Intelligence lacks context | Visible writing/image review scope and associated evidence limitations, without inventing access or verified feature behavior. |
| P2: generic Discover destinations | Task-specific actions reveal memory, processes, reclamation, settings, Siri, permissions, or keep-awake content. Native Back links and focus resets preserve full-section navigation. |

The final 109-test suite completed with one skip and zero failures; release packaging and signature checks passed. Fourteen light/dark configurations were reviewed with one confirmation after the batched corrections. Test-host captures have known sidebar/title limitations. The initial native attempt aborted; a recovered launch then succeeded. Native screenshot/AX checks confirmed Standard topic guidance and return, Siri app-learning focus, Discover process-list focus and return, and perspective reset. All five snapshot priorities are addressed without assigning a new score. The storage close helper returned exit 2 without output; successful storage closure is unconfirmed. VALIDATION.md records evidence and limits. The installed app is unchanged and changes remain uncommitted.

Next priority: complete keyboard/VoiceOver qualification, including these focused routes and return focus. A later bounded History pass can make the empty state and restoration relevance clearer for Standard.


### Keyboard and VoiceOver hardening — 2026-10-28

Implemented the next bounded hardening pass: focused Back has Command-[; newly mounted section/task/perspective locations request VoiceOver focus on a task-named heading; export preview declares Escape/Return roles and an accessibility escape action; and full/compact source speech retains scope/evidence without doubled punctuation. All 110 tests completed with one skip and zero failures; release packaging and signature verification passed. The native computer-use service failed to start, so no new live keyboard or VoiceOver checks were possible. Actual traversal, focus transfer/return, menu keyboard behavior, and speech remain acceptance gates rather than observed defects or passes. VALIDATION.md contains the check matrix and logs. No new design score is assigned.
