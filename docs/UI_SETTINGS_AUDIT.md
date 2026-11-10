# App UI and Settings Audit

Date: 2026-10-13 · Target: AI Switch owner alpha 0.2.0 · Method: Impeccable native technical audit, adapted to macOS.

## Platform Conformance Verdict

**Pass for native construction; settings integration needs work.** The app uses a SwiftUI split view, sidebar, native tables, pickers, checkboxes, steppers, sliders, sheets, and AppKit dialogs. The system typography and semantic appearance fit the accepted workbench. Its primary platform gap is the absence of a standard application Settings command/window.

This is a report-only audit. Application source, settings, permissions, and recovery data were not modified. A Siri confirmation was opened and cancelled. No live settings writes, helper termination, model download, or inference was performed during this audit.

## Evidence and Limits

- Reviewed `Sources/AISwitch/`, the relevant settings/journal/probe code, accepted decisions, and native design guidance.
- Inspected the live Overview, Privacy, and Local AI interfaces and their accessibility trees on macOS 27.0.1, Apple silicon. Confirmed the application menu has no Settings item, Siri confirmation names its target and consequences, and sampling controls have accessible names/values.
- Current light-appearance captures showed readable hierarchy and no visible overflow at the default 1060 × 740-point window. Prior captures and `VALIDATION.md` provide additional context, but are not new verification of every state.
- Resize attempts did not produce a confirmed size change. Minimum-window layout, long localized strings, dark appearance, increased contrast, VoiceOver speech, full keyboard traversal, menu-panel interaction, and failure-state layouts remain unverified.
- No claim of measured contrast ratios, frame times, startup latency, idle CPU compliance, or cancellation deadlines. The packaged app is approximately 45 MiB on disk; observed live footprint readings around 33–50 MiB are samples, not a memory budget guarantee.
- The native audit playbook has iOS/Android-specific checks. Its relevant semantic/native-control principles were applied alongside Apple's macOS guidance; iPhone touch targets, mobile gestures, browser ARIA, and HTML/CSS detector rules were not imposed on this Mac app.

## Audit Health Score

Scores are provisional assessments of the available source and live evidence, not certification of untested states.

| Dimension | Score / 4 | Key finding |
| --- | --- | --- |
| Accessibility | 3 | Controls have names/roles; headings and async outcomes lack explicit accessibility semantics |
| Performance | 2 | Background probes are good; durable history I/O and growing eager content remain on UI paths |
| Appearance & Theming | 3 | Semantic system styles; light appearance inspected, dark/contrast variants unverified |
| Platform Conformance | 3 | Native construction; standard Settings entry is missing |
| Adaptivity | 2 | Scrolling/default layout works; minimum size and long-content layouts not verified |
| **Total** | **13 / 20** | **Acceptable — significant settings and resilience work remains** |

## Executive Summary

**9 findings: 0 P0, 2 P1, 7 P2, 0 P3.** No healthy-state task blocker was observed. The two P1 findings are definite source-level failure/permission paths, not reproduced by changing the owner's system.

Fix resource-release gating and login approval visibility first. Then add standard Settings access, persistent notification permission status, accurate retention behavior, and a scalable history/streaming implementation. Preserve honest observation labels and existing recovery boundaries.

## P1 — Major

### UI-01: Journal failure also disables resource release

- **Location:** Local AI; `Sources/AISwitch/AppModel.swift:111`, `:168`, `:380`, `:390`; `WorkspaceView.swift:293`, `:366`.
- **Category:** Platform Conformance / recovery behavior.
- **Evidence:** `finish()` sets `canWrite = false` on journal failure. `canAct` requires writable ownership; both `unload()` and `clearConversation()` require `canAct`, and their buttons use the same gate. A failure recording an operation after a model has loaded therefore disables in-app unloading/clearing. Quit remains a workaround. This follows directly from the guards; no destructive journal failure was injected into the live app.
- **Impact:** A storage problem prevents the user from releasing app-owned resources through the control intended for that purpose.
- **Recommendation:** Separate permission to start recorded mutations from permission to stop/release already-owned resources. Keep stop/unload available once active work settles, report missing history separately, and retain uncertain recovery records. Clearing ephemeral data should have its own appropriate gate.
- **Suggested command:** `$impeccable harden`.

### UI-02: Login-item approval and revocation are represented as Off

- **Location:** Privacy; `Sources/AISwitch/AppModel.swift:56`, `:417`, `:422`; `WorkspaceView.swift:235`.
- **Category:** Platform Conformance / settings.
- **Evidence:** The model stores only `SMAppService.mainApp.status == .enabled`, initially and after a register/unregister attempt. It has no representation of `.requiresApproval`, no dedicated approval guidance, and no refresh when returning from System Settings. Apple documents that this state can follow successful registration or revoked consent. [SMAppService approval state](https://developer.apple.com/documentation/servicemanagement/smappservice/status-swift.enum/requiresapproval).
- **Impact:** Users can request launch at login, see the checkbox return to Off, and receive no explanation of the system approval needed. External changes can also leave the displayed value stale.
- **Recommendation:** Keep the full service status, show “Approval needed” distinctly, offer the system Login Items interface, and refresh on activation/return. [Apple's Login Items opener](https://developer.apple.com/documentation/servicemanagement/smappservice/opensystemsettingsloginitems()).
- **Suggested command:** `$impeccable harden`.

## P2 — Minor

### UI-03: Application preferences have no standard Settings entry

- **Location:** Application menu; `Sources/AISwitch/AISwitchApp.swift:8`; preference controls in `WorkspaceView.swift:209`, `:235`, `:302`.
- **Category:** Platform Conformance.
- **Evidence:** Live application-menu inspection found About, Services, Hide, and Quit, but no Settings item. Source defines only Window and MenuBarExtra scenes. Warning/login preferences are under Privacy; storage configuration is under Local AI.
- **Impact:** Mac users looking for Settings or Command-Comma must discover preferences in several work areas. App preferences and workload options are harder to distinguish.
- **Recommendation:** Add a native Settings scene for general behavior, notification status, and storage preferences. Keep contextual controls reachable from the relevant work areas and keep generation/session options in Local AI. [Apple Settings guidance](https://developer.apple.com/design/human-interface-guidelines/settings), [SwiftUI Settings scene guidance](https://developer.apple.com/documentation/foundation/adding-a-settings-interface-to-your-app).
- **Suggested command:** `$impeccable shape`.

### UI-04: Notification permission is only explained in a dismissible message

- **Location:** Privacy; `Sources/AISwitch/AppModel.swift:133`, `:147`; `WorkspaceView.swift:209`.
- **Category:** Accessibility / settings feedback.
- **Evidence:** Denial writes a transient message. Later checks silently return unless authorization is `.authorized`. There is no published permission status, persistent label, or notification-settings recovery action beside the warning preference.
- **Impact:** A checked warning preference does not explain whether notifications can be delivered after denial, revocation, or relaunch. Visible in-app warnings still work, but that distinction disappears with the message.
- **Recommendation:** Show warning preference and notification delivery permission separately. Refresh permission on activation, explain denial persistently, and offer a system-settings route without repeatedly requesting permission.
- **Suggested command:** `$impeccable harden`.

### UI-05: The 30-day retention label omits its launch-only cleanup condition

- **Location:** Privacy; `WorkspaceView.swift:231`; `AppModel.swift:88`, `:427`; `Sources/AISwitchCore/OperationJournal.swift:81`.
- **Category:** Platform Conformance / settings truth.
- **Evidence:** The UI says ordinary history is retained for “30 days.” Automatic pruning is called only in `init()`. The other call is explicit Clear Resolved History. A continuously running menu-bar app can retain resolved records past 30 days.
- **Impact:** The privacy surface implies an expiry policy stronger than its execution schedule.
- **Recommendation:** Either run safe periodic pruning while preserving unresolved records, or state “Older resolved entries are removed on launch.” Keep actual retention and UI wording aligned.
- **Suggested command:** `$impeccable clarify` for the wording choice, or `$impeccable harden` for continuous expiry.

### UI-06: Durable journal work runs synchronously on the UI actor

- **Location:** `Sources/AISwitch/AppModel.swift:33`, `:76`, `:163`, `:168`; `OperationJournal.swift:98`.
- **Category:** Performance.
- **Evidence:** AppModel is `@MainActor`; startup reads/reconciles/prunes the journal synchronously. Begin/finish calls encode and rewrite the full journal, change file permissions, and synchronize file and directory to disk. These calls are not moved to a worker.
- **Impact:** Slow storage or larger histories can delay first presentation and action feedback. The architecture places potentially blocking I/O on the UI path; this audit did not measure an actual latency-budget breach.
- **Recommendation:** Put ordered journal operations behind an actor/worker. Await durable preparation before mutation, publish progress immediately, and preserve sole-writer ownership and failure shutdown.
- **Suggested command:** `$impeccable optimize`.

### UI-07: Conversation and history rendering grow without virtualization

- **Location:** `WorkspaceView.swift:33`, `:344`, `:398`; `AppModel.swift:372`.
- **Category:** Performance.
- **Evidence:** The scrolling detail uses a regular VStack and eager ForEach for both transcripts and history. Every received output chunk changes the published transcript. Transcript rows have no app-side retention bound; ordinary records accumulate between pruning opportunities.
- **Impact:** Long sessions/history increase view construction and layout work during streaming and periodic refresh. This is a scalability finding from source, not a measured dropped-frame result.
- **Recommendation:** Use a native List or LazyVStack where appropriate, isolate frequently changing response content from the rest of the workspace, batch rendering updates, and qualify with realistic long sessions. Preserve text selection and stable identities.
- **Suggested command:** `$impeccable optimize`.

### UI-08: Heading navigation and async status announcements need explicit semantics

- **Location:** `WorkspaceView.swift:52`, `:104`, `:421`; AppModel async completion/failure message updates.
- **Category:** Accessibility.
- **Evidence:** The live AX tree combines several headings, facts, and explanations into large text elements. Titles are styled by font only; source has no explicit heading traits, accessibility focus handling, or completion/error announcements. Slider labels and normal button roles are present.
- **Impact:** Screen-reader users have fewer semantic navigation points and may need to revisit the status area to discover completed/failed work. Actual VoiceOver speech behavior was not tested; no claim of complete screen-reader failure is made.
- **Recommendation:** Expose section/block headings independently with native heading semantics. Announce significant completion/error transitions concisely, without announcing each streamed token, and verify focus/order with VoiceOver before release.
- **Suggested command:** `$impeccable harden`. [Apple accessibility guidance](https://developer.apple.com/design/human-interface-guidelines/accessibility).

### UI-09: Memory readings label binary units as MB

- **Location:** Overview, menu summary, and inference allocation readings; `Sources/AISwitchCore/ProcessProbe.swift:158`; `WorkspaceView.swift:282`.
- **Category:** Platform Conformance / measurement clarity.
- **Evidence:** The footprint formatter divides by 1,048,576 and labels the result “MB.” Download sizes use ByteCountFormatter with `.file`, which presents decimal file sizes. The live physical-memory value was 24,576 MB for 24 GiB.
- **Impact:** Technical users comparing download sizes, allocations, and capacity encounter two different scales under similar labels.
- **Recommendation:** Label binary readings MiB/GiB, or consistently format byte counts with an explicit unit convention. Do not conflate on-disk model size with runtime memory.
- **Suggested command:** `$impeccable clarify`.

## Patterns and Systemic Issues

1. **One broad action gate serves several different purposes.** Storage ownership, permission to mutate, active work, and permission to clean up should have distinct predicates and explanations.
2. **Requested preferences and OS permission states are flattened together.** Keep user intent, authorization, observed status, pending approval, and external changes separate.
3. **A small-data implementation remains on the critical UI path.** Eager content and whole-history disk work need qualification against long-lived use, rather than only empty/short sessions.

## Positive Findings

- Strong native construction and semantic system styles; no custom decorative dashboard or fixed brand palette was introduced.
- Apple Intelligence inspection is read-only and distinguishes preference evidence from functional/network privacy conclusions.
- Unknown and missing footprint readings remain explicit; empty process samples do not claim features are disabled.
- Siri preview names the fixed target, restart effect, verification limit, and recovery behavior. Cancelling the preview leaves the setting untouched.
- The absent-model state explains the disabled Load action. Model provenance, sizes, ownership limits, and explicit saving are visible.
- Temperature, Top-p, Prompt, refresh, and message dismissal have useful accessible names. Native controls expose roles and values.
- Probes run off the UI actor. Quiet/hidden sampling is reduced, and the bundle is reasonably compact for the included native runtime.
- Existing recovery journaling, import protection, stopped-output context boundaries, and explicit quit handling should be preserved.

## Recommended Actions

1. **P1 — `$impeccable harden app UI and settings`:** Separate cleanup from mutation gating; expose login approval and persistent notification states. Include failure/permission-state checks and semantic accessibility feedback.
2. **P2 — `$impeccable shape settings`:** Introduce a native Settings scene and distinguish durable app preferences from per-workload options.
3. **P2 — `$impeccable optimize history and inference UI`:** Move durable I/O off the UI actor, virtualize growing content, and measure long-session responsiveness.
4. **P2 — `$impeccable clarify privacy and resource readings`:** Align retention wording/execution and make units explicit.
5. **Finish — `$impeccable polish`:** Verify the corrected native surfaces in light/dark appearance, at default/minimum supported sizes, and with keyboard/VoiceOver access.

These can be run individually, together, or in another chosen order. Re-run `$impeccable audit` after fixes to reassess the score. No fixes, rebuild, commit, or push were performed by this audit.

## Hardening Follow-up — 0.2.1

The sections above preserve the 0.2.0 baseline. A subsequent authorized hardening batch implemented the following changes; it is not a new scored audit.

| Finding | Change and evidence | Qualification remaining |
| --- | --- | --- |
| UI-01 | Separate mutation/release gates; injected app-model result-write failure verified Clear and Unload still execute | Failure during real system mutations |
| UI-02 | Full login states, activation/periodic refresh, system-settings route; live Unavailable label and core state tests | Actual approval/revocation and installed-app registration |
| UI-03 | Native Settings scene; `⌘,` verified in the packaged app | Complete keyboard traversal |
| UI-04 | Persistent delivery state beside preference; live Not requested label, state tests, explicit refresh | Actual denied/quiet/revoked delivery |
| UI-05 | Hourly pruning and launch cleanup with accurate writable-storage condition; future-clock retention tests | Real hourly wall-clock run |
| UI-06 | Ordered journal actor off UI actor, durable preparation awaited, revision guard | Measured latency with slow storage and large histories |
| UI-07 | Lazy transcript/history stacks and 50 ms streaming buffer; completion flush verified | Long-session responsiveness and memory budgets |
| UI-08 | Native heading traits confirmed in AX; coalesced announcement API added | VoiceOver speech, order, and focus |
| UI-09 | Locale-formatted MiB in formatter/tests and live readings | Broader locale layouts |

All 24 XCTest cases passed, packaging/signature verification succeeded, and the prepared small model passed the bundled lifecycle smoke check. No OS setting or permission was changed during verification. See [HARDENING.md](HARDENING.md) for behavior and limits. The original **13/20** score remains a historical baseline.

The subsequent [0.2.2 polish pass](POLISH.md) aligned shared permission/readings, added adaptive action groups and long-title handling, refined Settings dimensions, and preserved labels in native accessibility text. It does not replace a fresh scored audit or certify untested appearance, minimum-size, and VoiceOver states.
