# AI Switch — Product Requirements Document

Status: product decisions accepted on 2026-10-13 in [DECISIONS.md](DECISIONS.md); implementation in progress. Those decisions supersede earlier proposals. Requirements describe the expanded release contract, not a claim that every release gate has passed.

## 1. Product Definition

AI Switch is a native macOS control, privacy, and optimization tool. It helps users understand system activity, discover overlooked platform capabilities, apply supported changes for a particular purpose, and inspect measured results and recovery options. AI and MLX are major capabilities within this broader platform.

The product answers five questions:

1. What is my Mac doing, and what resources does that activity use?
2. Which privacy and system settings can I inspect or change, and with what consequences?
3. Which useful platform features and advanced options are available on this Mac?
4. How can I prepare for a demanding task, measure the effect, and restore supported settings afterward?
5. How do I prepare, run, monitor, and tune a local inference workload on this Mac?

The current name remains AI Switch. Build code-first with quality native design.

## 2. Audience and User Jobs

| Audience | Primary job | Required experience |
| --- | --- | --- |
| Owner / personal use | Understand and control the Mac when privacy or resources matter | Quick access, reliable readings, practical actions |
| Technical Mac users | Discover platform capabilities and inspect processes, settings, models, and inference behavior | Inspectable evidence, supported tuning, measured results, restoration |
| Everyday Mac users | Understand status and take useful actions | Plain-language explanations, sensible defaults, clear limits |

All three audiences are confirmed. Technical depth must not prevent basic monitoring and control.

## 3. Confirmed Scope and Release Boundary

**Confirmed:** a capability-based platform covering system visibility, privacy control, platform discovery, temporary optimization, and AI/local inference. MLX is included in the first expanded release rather than deferred entirely. Preserve local native operation, honest uncertainty, read-only undocumented Apple Intelligence preferences, and protected system assets.

| Product area | Release intent |
| --- | --- |
| System visibility | Explain measured resource use and distinguish observed services from app-managed work |
| Privacy control | Inspect and manage an explicitly verified set of app and OS settings |
| Platform discovery | A searchable catalog of useful capabilities with evidence, compatibility, and actionable explanations |
| Temporary optimization | Select supported changes, record a baseline, apply and verify, measure, and restore eligible settings |
| AI and local inference | Preserve existing AI controls and deliver an end-to-end MLX workflow |

**Accepted composition:** a compact menu-bar summary and a detailed native window with Overview, Discover, Privacy, Tuning, Local AI, and History.

**Accepted first-release boundary:** complete Swift-native MLX text inference, one active app-managed model/session, bounded generation controls, and repeatable measurements. The first tuning workflow is an app-owned local workload with optional task-scoped idle-sleep prevention. Direct public distribution follows the private alpha, with Developer ID signing and notarization; manual signed updates come first. See `DECISIONS.md` for the complete accepted catalog, recovery, data, and ownership policies.

The platform foundation and all five areas are release requirements. The exact set of broader macOS capabilities is pending an evidence-backed inventory; this approval does not establish that an arbitrary hidden setting is controllable. Further catalog coverage, advanced automated tuning, other inference integrations, and additional modalities remain roadmap areas without committed dates.

### Approved foundation

Existing probes and controls become adapters behind a shared capability registry and action lifecycle. This is a modular boundary inside the native app; a plugin marketplace, distributed services, or remotely supplied executable actions are not required.

Each capability records a stable identifier, purpose, category, observation source, supported environments, permissions, evidence status, known tradeoffs, available actions, verification method, and restoration semantics. Observed values include timestamps and explicit unknown/stale states. Evidence status and action support are separate: an observed undocumented preference may be readable while remaining unwritable.

Capabilities also declare an impact description and typed dependencies. Benefit, affected scope, privilege, persistence, and reversibility are separate attributes; none can be inferred from another. A user-level setting can have lasting consequences, while an administrator action can have a narrow target.

Every proposed action describes its target, current and intended state, prerequisites, impact, and duration. Reversible writes capture the original value and a recovery record before mutation. Verification determines whether the result is confirmed, failed, partial, or unknown. One-shot actions such as helper termination explicitly lack exact state restoration.

```text
Menu-bar summary / detailed workspace
                 |
          Capability registry
                 |
   Observation and action coordination
       /            |             \
System adapters  Privacy adapters  MLX runtime adapter
                 |
   Local operation journal + measurements
                 |
       Verification and recovery
```

The journal stores the minimum data needed for change history and recovery. It does not need inference prompts or outputs. Runtime packaging and module/file boundaries are engineering decisions, not settled by this diagram.

## 4. Existing Baseline

Repository implementation already provides:

- Siri preference changes and agent restart.
- Apple Intelligence On/Off/Unknown reads and a System Settings link.
- Catalogued process footprints, feature totals, and a process list.
- SIGTERM reclamation of allowlisted helpers, including an administrator authorization path.
- Keep-off warnings with notification tracking per OS version.
- Optional launch at login.

It does not yet implement a capability registry, persistent change journal, tuning sessions, discovery catalog, MLX runtime, model library, inference sessions, detailed main window, or expanded privacy workspace. The current package compiles with a macOS 14 floor for development and CI, while packaged preview artifacts require macOS 27.0 or later on Apple silicon; new capability requirements must be assessed separately.

## 5. Functional Requirements and Acceptance Criteria

P0 denotes a requirement needed to deliver the approved core scope. Specific controls, UI composition, and runtime choices remain subject to the delivery gates below.

| ID | Priority | Requirement | Acceptance criterion |
| --- | --- | --- | --- |
| CAP-01 | P0 | Register capabilities consistently | Every shipped capability has a stable identity, evidence source, environment support, permissions, verification, and recovery description |
| CAP-02 | P0 | Evaluate support on this Mac | Unsupported, unverified, stale, and permission-limited capabilities explain their status; unverified writes cannot execute |
| CAP-03 | P0 | Share one action lifecycle | Controls from every surface use the same prerequisite, preparation, execution, verification, and history behavior |
| CAP-04 | P0 | Explain action benefit and impact | Preview identifies the intended benefit, affected features/workloads, tradeoffs, evidence, persistence, and recovery limits; unknown effects remain explicit |
| CAP-05 | P0 | Resolve dependencies and conflicts | Plans validate hard prerequisites, reject dependency cycles and conflicting writes, explain unavailable actions, and recheck volatile prerequisites before mutation |
| DISC-01 | P0 | Discover useful platform capabilities | Users can search by purpose and filter by availability/category; each entry explains usefulness, tradeoffs, and evidence |
| DISC-02 | P0 | Distinguish discovery from supported control | Documented, experimentally verified, and observation-only entries are labeled; an entry offers only validated actions or a guidance path |
| MON-01 | P0 | Show system activity by feature and ownership | Users can distinguish observed OS/services and app-managed workloads; measurement coverage and unknown ownership are labeled |
| MON-02 | P0 | Present accurate measurements | Units, freshness, missing readings, and measurement scope are visible; missing memory is not displayed as measured zero |
| MON-03 | P0 | Show resource context | Mac memory pressure and app/process footprint are separate metrics; history contains only collected readings and marks gaps |
| CTRL-01 | P0 | Preserve current system controls | Siri, Settings links, keep-off warnings, and login preferences remain accessible; failures do not report success |
| CTRL-02 | P0 | Reclaim eligible idle helpers | Only `Catalog.reclaimable` is signalled; partial failures and permission limits are reported; temporary savings are explained |
| PRIV-01 | P0 | Inspect verified Mac and AI privacy settings | Each entry identifies state, source, effect, and available action; unavailable observations remain Unknown |
| PRIV-02 | P0 | Manage only supported settings | Changes use verified interfaces and confirm resulting state where observable; other entries direct users to System Settings |
| PRIV-03 | P0 | Make app data and network behavior understandable | Users can determine what is retained, where model files live, and which operations require network access; app-owned history can be cleared if retained |
| TUNE-01 | P0 | Preview a temporary tuning session | The user sees selected actions, prerequisites, effects, duration/end condition, and per-action restoration limits before applying |
| TUNE-02 | P0 | Preserve and verify original settings | Reversible writes persist their original value and operation intent before mutation; an unknown original state blocks automatic restoration claims |
| TUNE-03 | P0 | Record results per action | Multi-action execution exposes applied, failed, unverified, and skipped outcomes; partial completion is never reported as total success |
| TUNE-04 | P0 | Restore without erasing later changes | Restoration compares current state with the app's applied state; conflicting later changes are surfaced rather than overwritten |
| TUNE-05 | P0 | Recover unfinished work | After interruption/relaunch, pending operations are reconciled against observed state; no non-idempotent action is blindly replayed |
| TUNE-06 | P0 | Manage session ownership and expiry | Active changes show their owning session and end condition; overlapping writes to the same setting are prevented; missed expiry is reconciled on wake/relaunch |
| MEAS-01 | P0 | Evaluate workload effects | Baseline and after measurements retain timestamps, workload context, and method; results may be beneficial, neutral, worse, or inconclusive |
| MEAS-02 | P0 | Evaluate net advantage | Each recipe names its primary outcome, counter-metrics, comparison method, and evidence threshold; a favorable metric alone cannot hide regressions or become a general optimization claim |
| HIST-01 | P0 | Keep local change and recovery history | Users can inspect original/intended/observed values, results, and restoration status; clearing history cannot silently remove the only recovery record for active changes |
| MLX-01 | P0 | Check inference readiness | Supported hardware/runtime can proceed; unsupported or missing prerequisites receive a recovery path; OS monitoring still works |
| MLX-02 | P0 | Select and prepare a compatible model | Users can download a validated supported model or import a compatible directory; provenance, availability, and relevant terms are inspectable |
| MLX-03 | P0 | Handle preparation lifecycle | Progress, cancellation, interrupted downloads, storage failures, and invalid imports have explicit states and recovery actions |
| MLX-04 | P0 | Load and run local inference | A prepared supported model accepts input and produces streamed output locally; active model and session are identifiable |
| MLX-05 | P0 | Control generation | Users can stop generation, copy output, and start a new session; stopped and failed output is distinguishable from completed output |
| MLX-06 | P0 | Tune supported generation settings | Settings explain effects, bounds, defaults, reset, and when changes apply; unsupported settings are not offered as functional controls |
| MLX-07 | P0 | Monitor owned workloads | Available memory, generation timing, and throughput are measured and tied to the active session; unavailable metrics are labeled |
| MLX-08 | P0 | Release owned resources | Stopping generation and unloading a model are separate actions; unloading has observable completion or failure; app-owned file deletion is explicit |
| UX-01 | P0 | Connect summary and detailed work | Users can open the detailed window from the menu bar and directly; selection and active work remain coherent across surfaces |
| UX-02 | P0 | Explain application lifecycle | Closing a window does not silently stop inference; quitting with active work explains and handles termination |
| OPS-01 | P0 | Define a bounded release contract | The release names its initial capability catalog, tuning recipe, supported model workflow and environments; all five areas remain included without implying unlimited coverage |
| OPS-02 | P0 | Validate the chosen distribution model | Personal/public and direct/App Store distribution are explicitly chosen; signing, entitlements, installation and release verification match that choice |
| OPS-03 | P0 | Preserve recovery across upgrades and removal | Updates reconcile active changes and journal migrations; removal guidance explains unresolved changes and manual recovery; deleting the app is not presented as restoring settings |
| OPS-04 | P0 | Enforce process and user ownership | Duplicate app instances cannot independently mutate the same recovery state; records are scoped to the acting user, and system-wide changes declare shared impact |
| OPS-05 | P0 | Define local data and diagnostic handling | Data categories have storage/access, retention, deletion and export rules; diagnostics redact sensitive data and exclude prompts/output by default; recovery-critical records are protected |
| OPS-06 | P0 | Validate models and runtime artifacts | Model/runtime revisions and sources are recorded; download/import validation rejects incomplete or unsupported artifacts; executable custom model code requires a separately defined trust policy |
| OPS-07 | P0 | Request access in context | Each permission request explains the capability needing it; denial preserves unrelated functionality and has a useful recovery path |
| OPS-08 | P0 | Qualify measurable operating budgets | Numeric limits and test environments exist for observation overhead, UI response, storage/history bounds, cancellation and resource release; measured results meet them or expose a release blocker |

The inventory must name the exact supported privacy, discovery, and tuning capabilities before implementation. Research candidates include background activity, startup behavior, power/workload settings, OS privacy options, and advanced platform preferences. These are investigation categories, not promises that all are observable or writable.

### Benefit, impact, and dependency model

The user selects an outcome. The app offers compatible actions with an explanation of their advantages and costs. These outcome groups organize both discovery and task planning; they do not automatically become executable presets.

| Outcome group | Intended advantage | Evidence and counter-metrics |
| --- | --- | --- |
| Understand this Mac | Make behavior, feature availability, and control limits legible | Observation accuracy, coverage, freshness, and monitoring overhead |
| Improve privacy control | Make specific data handling/settings understandable and controllable | Verified setting or behavior change, features affected, and remaining observability limits |
| Prepare for demanding work | Improve the selected workload's available resources or responsiveness | Workload timing, memory pressure, resource contention, and disruption to other work |
| Run local inference | Complete inference with suitable quality, latency, and resource use | Time to output, throughput, memory, model/settings context, and output-quality checks where tuning changes behavior |
| Discover advanced features | Help users find and use supported platform capabilities | Correct applicability, clear explanation, successful verified action or useful guidance |
| Return to the previous setup | Restore eligible changes with understandable exceptions | Verified restoration, conflicts preserved, unresolved actions, and recovery after interruption |

For each action, record:

- **Benefit:** intended outcome, conditions under which it helps, evidence strength, expected duration, and how benefit will be measured. A hypothesis is not a measured advantage.
- **Affected scope:** app-owned session, user setting, or shared/system resource; identify dependent features and active work that could be interrupted.
- **Tradeoffs:** functionality lost or delayed, resource/energy/storage/network costs, and uncertainty. Do not collapse these into one opaque risk score.
- **Persistence and recovery:** one-shot effect, session-scoped setting, or persistent setting; automatic, manual, partial, or unavailable restoration; any restart, sign-out, or relaunch needed to take effect.
- **Execution prerequisites:** installed OS/hardware/runtime support, current permission and management restrictions, target identity, resource availability, and compatibility with active sessions.

| Relationship | Meaning | Required behavior |
| --- | --- | --- |
| Requires | An action needs a capability or state, such as a prepared model before loading | Resolve before execution; explain unmet requirements and block only affected actions |
| Conflicts with | Actions or sessions demand incompatible states or the same setting ownership | Do not combine them silently; show which choice must change |
| May affect | A change can alter another feature, workload, or resource | Surface the consequence in preview; track it as a counter-metric where observable |
| Invalidates | A change makes an observation, benchmark, or compatibility result stale | Refresh or mark stale; do not reuse obsolete results as evidence |
| Restore after/before | Recovery has a dependency different from ordinary execution | Use an explicit recovery order; reverse execution order only when validated |

Runtime dependencies and engineering task dependencies are distinct graphs. The runtime planner resolves transitive prerequisites and rejects cycles. Recheck permission, target identity, and relevant state immediately before execution: passing preflight does not guarantee they remain valid. A read-only observation may still have resource cost or expose sensitive metadata.

### Change-impact caveats

- **Restored configuration is not restored history.** Restarting a helper or restoring a preference cannot recreate a terminated process's internal state, undo an external side effect, or recover an unsaved workload.
- **Settings may be externally controlled.** Other apps, the user, management policy, or the OS can alter or reject a value. Observe actual outcomes; never retry indefinitely against a governing restriction.
- **Conflict detection has limits.** Comparing a current value with the app's applied value catches visible differences, but identical values do not prove no intervening writer existed. Use version/change evidence where available and state limits where unavailable.
- **Timing matters.** A read-back can confirm a stored preference while its functional effect still needs a restart or remains unobservable. Report stored state separately from effective behavior.
- **Bundles are not atomic.** Action B can fail after action A succeeds; restoration can also fail. Report each result, and do not compensate by undoing changes the user explicitly chose to retain.
- **Benefits are conditional and non-additive.** Two helpful actions may compete or provide overlapping gains. Measure a complete recipe, including the utility's own overhead; do not sum estimated savings or assume that more aggressive tuning is better.
- **Comparisons need context.** Use equivalent workloads and record model/settings, warm/cold state, background activity, power/thermal context where observable, and measurement windows. A single before/after reading cannot establish causation.
- **Privacy and convenience can trade off.** Explain the specific feature consequence of a privacy choice, and do not infer privacy from a quieter process list or an unavailable measurement.
- **Compatibility changes propagate.** OS/runtime/model updates can invalidate actions, dependent recipes, and old benchmarks. Revalidate affected capabilities without unnecessarily disabling unrelated monitoring.

## 6. Core Journeys

**Recover resources:** open summary → inspect resource context → identify eligible helpers or an owned session → reclaim helpers or stop/unload the session → observe refreshed readings and per-action results. No promise of permanent savings or automatic model-fit guarantees.

**Inspect privacy:** open privacy workspace → inspect observed state and explanation → use a verified change or open System Settings → refresh → see confirmed state or an explicit verification limit.

**Run local inference:** readiness check → choose/import model → download or validate → load → enter prompt → inspect streamed output and measured resources → adjust supported settings → run again → stop/unload. Network preparation and local generation are distinct steps.

**Discover a capability:** search by desired outcome → inspect explanation, source, compatibility, and tradeoffs → observe current state → use a validated action or follow guidance → see verified result. Entries without a supported write remain useful explanations.

**Temporarily tune for a workload:** choose a goal → inspect baseline → select compatible actions → preview duration and restoration limits → apply and verify each action → run the workload → compare measurements → end the session → restore eligible settings → inspect any unresolved changes. A goal such as preparing for inference is a proposed recipe until its constituent actions are verified.

### Failure and recovery behavior

| Event | Required behavior |
| --- | --- |
| Permission denied or prerequisite changes | Stop the affected action, explain it, and preserve other action outcomes |
| Target exits or changes identity | Revalidate the target before mutation; report that the action no longer applies |
| Apply succeeds but verification is unavailable | Mark unverified and retain recovery evidence; do not show success |
| Only some actions apply | Show per-action results and offer eligible restoration; a session is not falsely presented as atomic |
| User or OS changes a setting after apply | Detect the restoration conflict and preserve the later value pending a user choice |
| App crashes, sleeps, or misses an expiry | Reconcile recorded intent and actual state at the next opportunity; explain that restoration was delayed |
| macOS update invalidates support evidence | Require revalidation before further writes; retain existing recovery history |
| Restoration fails or is impossible | Keep the session visibly unresolved with manual recovery guidance or an explicit non-restorable result |

Automatic restoration requires an active app or an explicitly designed execution mechanism. Do not promise restoration at an exact time while the Mac is asleep or the app is not running.

## 7. UX, Accessibility, and State Requirements

Use the existing native macOS control language, system appearance, keyboard conventions, and readable hierarchy. Advanced details are progressive rather than mandatory. Preserve long process names, model identifiers, errors, and output through inspectable views.

Every asynchronous operation needs pending, success, failure, and cancellation behavior where applicable. Handle permission denial, process exit during an action, empty lists, stale measurements, invalid models, offline preparation, runtime failure, and resource exhaustion. Tuning also needs partial, unverified, restoration-conflict, and recovery-pending states.

Active temporary changes and their remaining duration/end condition must be visible from the menu bar. The detailed workspace includes capability discovery, privacy, tuning sessions, change history, and local inference. Layout selection follows these broader jobs; the previous AI-focused sketches are exploratory references, not an approved composition.

Lists preserve selection during refresh and support large inventories without obscuring primary controls. Resizing keeps work areas usable. VoiceOver labels, predictable focus, keyboard-only completion, non-color status cues, and restrained streaming announcements are acceptance requirements.

## 8. System and Privacy Boundaries

- Undocumented Apple Intelligence opt-in preferences remain read-only. Unknown is a valid state.
- OS reclamation remains limited to the existing allowlist and SIGTERM. Owned inference uses its runtime lifecycle.
- Administrator commands contain numeric process IDs only.
- Do not delete SIP-protected model assets or expand into arbitrary process termination.
- Validate ownership before deleting app-managed model files; imported files are not silently treated as app-owned.
- Do not claim monitoring proves absence of AI activity or that a setting guarantees privacy.
- Do not silently upload prompts, outputs, or local files. Any future remote functionality requires explicit product scope and clear user control.
- Keep network requirements, storage policy, and local execution behavior inspectable; do not describe model preparation as offline when a download is required.
- Version-gate advanced controls using evidence for the installed environment. Keep observation-only features available without granting them write privileges.
- Restoration uses recorded prior values, not presumed factory defaults, and preserves later conflicting changes.
- Do not automatically apply a tuning recipe because a graph crosses a threshold; unattended optimization rules require separate product decisions.

## 9. Release Validation and Success

Release readiness requires demonstrated completion of all five core journeys on the declared supported environment, including failure and cancellation paths. At least one validated model must complete preparation, streamed generation, supported tuning, and unloading end to end. At least one evidence-backed temporary setting change must complete capture, apply, verification, and restoration, including conflict and interruption tests. Helper termination alone does not satisfy reversible-tuning acceptance.

Retain core XCTest coverage and add meaningful validation of capability gating, inference lifecycle, parsing, ownership boundaries, and recovery. Test failures between journal persistence and mutation, between mutation and verification, and during restoration. Verify that stale compatibility, unknown originals, and conflicting later changes never lead to blind writes. Manually verify native UI, accessibility, resource release, and supported OS controls. Validate both inference-supported and inference-unsupported environments.

Optimization claims require before/after measurements with workload, model, settings, device, and sampling method recorded. No speed, memory, or privacy benefit is promised by this PRD. Sampling overhead and UI responsiveness budgets must be established before release; provisional targets are recorded in `DECISIONS.md` and require measurement.

Track validation results for verified action completion, eligible restoration, unresolved conflicts, workload timing, memory pressure, and the utility's own CPU/memory/energy overhead. A changed reading is an observation, not proof of causation; controlled comparisons are required for stronger claims. Validation records can stay local and do not imply production analytics collection.

## 10. Open Decisions and Delivery Gates

| Decision / gate | Accepted direction or remaining evidence | Needed before |
| --- | --- | --- |
| Foundation and UI | Capability registry; shared action history; six-section window plus menu summary | Accepted; implement and verify |
| Initial catalog | Memory/activity, AI preference inspection, verified Siri preference, explicit helper reclamation, local inference, task-scoped keep-awake | Validate each adapter on supported OS |
| Runtime and workflow | Swift-native MLX; text-only; one active model/session; complete preparation-to-unload lifecycle | Pinned package and real-model bundle checks |
| Temporary tuning | Optional idle-sleep assertion during local generation; release at end/stop; no always-on helper | Lifecycle, interruption, and benefit tests |
| Distribution | Private alpha → public direct distribution; manual signed updates; App Store deferred | Signing credentials, notarization, quarantine checks |
| Publisher and repository | Habitusnet preferred; personal fallback; requested `habitusnet/ai-tweak-switch`, private for owner alpha | Confirm legal publisher, Apple organization signing team, public bundle identifier and support/privacy destinations |
| Data and models | Ephemeral transcripts; explicit save; 30-day ordinary history; unresolved recovery retained; user-owned imports never deleted | Storage, export, cleanup, artifact verification tests |
| Ownership and permissions | One writer per user; contextual permission requests; no permanent privileged service | Process-lock and denied-access checks |
| Exact support matrix and models | Hardware, OS, runtime versions, and two model options require actual validation | Compatibility commitment |
| Additional privacy/system controls | Beyond accepted catalog: evidence, permission, verification, recovery | Each new control |
| Elevated reclamation | Bare-PID authorization path disabled until execution-time identity validation is available | Elevated control acceptance |
| Performance budgets | Targets: <1% of one CPU core idle; <100 ms visible feedback; other budgets require measurements | Release qualification |
| Update/removal recovery | Manual update workflow must preserve unresolved records; deletion of app does not restore settings | Public release |

### Operational trust and release policies

The following policies complete the release contract. Recording them as requirements does not choose a distribution channel, grant permissions, or authorize new OS controls.

**Bound the first release.** All five product areas remain committed, including complete MLX inference. Name the initial catalog and tested environments, one useful temporary-tuning recipe, and an end-to-end supported model workflow. P0 describes completion obligations, not unlimited feature breadth. New entries need their own compatibility and acceptance evidence.

**Choose distribution before promising control coverage.** The current script uses ad-hoc signing for local development. Public direct distribution needs a Developer ID/signing and notarization workflow; App Store distribution requires sandbox/entitlement assessment, which can affect the available capabilities. Plan release verification on a downloaded/quarantined bundle, not only a locally built copy. An update mechanism, if introduced, must authenticate its artifacts and reconcile active changes before replacing executable code. [Apple distribution guidance](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution), [App Sandbox guidance](https://developer.apple.com/documentation/xcode/configuring-the-macos-app-sandbox).

**Define upgrade and removal behavior.** Journal records retain the adapter/schema information needed to interpret an unfinished change. Migrations cannot discard unresolved recovery intent or substitute new defaults for the original value. An incompatible upgrade must provide a supported recovery/hold path rather than applying old operations blindly. Offer pre-removal checks and readable manual restoration guidance. The app cannot guarantee interception of a user deleting its bundle; removal does not automatically undo settings, restore terminated processes, or remove app-managed data.

**Specify ownership beyond one in-memory session.** Use an explicit process-level coordination mechanism for journal writes and mutation ownership. A second app instance may activate the existing UI or operate read-only, but cannot become an independent writer without ownership transfer. Define crash-lock recovery without treating a persisted file as proof of a live owner. Track the acting user and setting scope; cross-user recovery must not apply another user's preferences. Do not promise machine-wide serialization across other users without a validated coordination mechanism.

**Make the privacy tool's own data policy explicit.** Inventory process names/paths, observations, original settings, journals, model metadata/files, conversations, logs, crash reports and exports. For each, specify location, access, retention, deletion and whether it can leave the Mac. Scope local access appropriately and minimize recovery data. Diagnose without collecting prompts or generated output by default. Exports preview their contents and redact sensitive identifiers and settings where possible; raw output requires an explicit user choice. Separate ordinary history cleanup from recovery-critical records and imported model files. Analytics or remote crash reporting remain separate product choices.

**Treat model preparation as a trust boundary.** Record provider, immutable revision when available, expected artifact identity/size and validation method. Reject partial files, incompatible model layouts and unsafe paths before loading; define how imported directories and symlinks are handled without claiming ownership of them. Integrity relative to a supplied hash does not establish publisher trust. Do not silently enable executable custom model code or run an arbitrary setup script supplied by a model. Supported runtime packages follow the same provenance/version policy.

**Ask for permissions at the point of need.** Explain the specific capability, requested access and useful behavior after denial. Admin authorization, notifications and any future protected-resource access have distinct states; do not request a blanket set during first launch. Recheck revoked access and avoid repeatedly prompting after a refusal. Existing observation/guidance remains available wherever its own permissions allow it.

**Set operating budgets before qualification.** Define numeric sampling CPU/memory cost, UI-response expectations under probing and inference, history/storage limits, cancellation deadlines, resource-release observation windows and idle/battery behavior. State the hardware, OS, workload and measurement method for each. Provisional accepted targets are under 1% of one CPU core while idle and visible feedback within 100 ms; these remain unqualified until measured. Other numeric budgets are still validation gates. A timeout must produce a truthful pending/failed outcome rather than a false claim that a workload or resource has stopped.

**Give “temporary” an explicit meaning.** Every recipe declares whether it ends by user action, task completion, timer, or another verified event. Preview what happens on close, quit, crash, sleep and restart, including the next opportunity to restore. Restore only changes owned by that session and supported by current evidence. Never imply exact-time restoration when the execution mechanism cannot provide it.

**Separate privacy observations from privacy conclusions.** A stored preference, functional feature state, process activity, and network/data behavior are separate evidence types. Each privacy entry states what it verifies and what it cannot observe. Reduced activity or unavailable readings do not prove a privacy improvement. User-facing claims match the strongest evidence actually collected.

### Task packages and dependency order

P0 means required for the expanded release, not equal urgency or permission to skip prerequisites. Organize implementation into outcome-bearing packages with explicit completion evidence:

| Package | User advantage / work | Depends on | Completion evidence |
| --- | --- | --- | --- |
| F0: Evidence and support | Know what is supported; inventory sources, verify candidate controls and MLX integrations, define measurement methods and release policies | Existing code and declared test environments | Initial compatibility matrix, identified reversible action, viable runtime/model path, bounded catalog and operational policies |
| F1: Read and explain | Reliable monitoring and discovery; registry, impact descriptions, observation adapters, capability detail | F0 for each included capability | CAP-01/02/04, DISC-01/02, MON-01/02/03; existing observations retain explicit gaps |
| F2: Act and recover | Predictable verified control; planner, dependencies, local journal, process/user ownership, conflicts, recovery | F1 capability contracts and operational storage/ownership policies | CAP-03/05, TUNE-02/03/04/05/06, HIST-01, OPS-04/05; interruption and partial-failure evidence |
| F3: Control with a purpose | Verified privacy and system controls; one complete temporary tuning recipe and measured results | F2, relevant F0 evidence, F1 measurements | CTRL-01/02, PRIV-01/02/03, TUNE-01, MEAS-01/02; complete apply/verify/measure/restore journey |
| F4: Complete local inference | Readiness, validated model preparation, session lifecycle, supported tuning, measurement, unloading | F0 MLX feasibility/trust policy, F1 support/measurement contracts, F2 operation lifecycle | MLX-01 through MLX-08, OPS-06; success, cancellation, failure, and resource-release evidence |
| F5: Integrated experience | Coherent summary/workspace, active changes, permissions, recovery, accessibility, update/removal support and overhead qualification | F3 and F4 for final acceptance | UX-01/02 and OPS-01/02/03/07/08 plus all five journeys and supported environments |

```text
F0 → F1 → F2 → F3 ─┐
            └→ F4 ─┴→ F5
```

F0 capability research and MLX feasibility can proceed independently. UI prototypes, measurement work, and runtime exploration can start before all prerequisites are implemented, using explicit contracts or test doubles; they do not establish integrated readiness. F4 does not depend on finishing the entire privacy catalog. F3 and F4 join at release qualification, preserving the complete MLX commitment.

Each implementation task identifies its package, requirement IDs, beneficiary/outcome, hard blockers, affected capabilities, acceptance evidence, and any recovery implications. A prerequisite or recovery task has enabling value even when it adds no visible control.

Within the ready queue, prioritize demonstrated user need and foundational reuse, then evidence confidence and implementation/maintenance cost. Unknown benefit or compatibility creates a bounded validation task before a write feature. Defer optional catalog breadth before cutting verification or recovery from an accepted action. Do not use an invented numerical advantage score as product evidence.

These packages are implementation milestones within the first expanded release, not separate commitments to ship incomplete user journeys.

## 11. Document Relationships

`DECISIONS.md` records accepted product policies. `PRODUCT.md` records durable product truth; this PRD records release requirements and remaining evidence gates. `SHAPE.md` records interaction behavior, `DESIGN.md` the native visual system, and `VALIDATION.md` actual build/runtime evidence. Earlier sketches remain exploratory. These documents do not authorize an unverified OS control. `AGENTS.md` remains contributor guidance and is unchanged.

`IMPLEMENTATION_PLAN.md` compares the current source with these requirements and defines concrete file changes, task dependencies, baseline findings, and validation gates. It is the execution companion to this PRD.

Sources: the user's confirmed planning answers, `README.md`, `Package.swift`, `Sources/AISwitch/`, `Sources/AISwitchCore/`, `PRODUCT.md`, and `SHAPE.md`. Reconcile these documents when open decisions are resolved; do not interpret a proposal as confirmed merely because it appears in more than one file.
