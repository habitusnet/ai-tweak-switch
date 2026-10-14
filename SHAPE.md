# AI Switch — Mac Control Workspace Brief

Status: capability-based Mac control direction approved; the owner accepted the six-section native workspace and menu summary in `DECISIONS.md`. The previous AI-focused comparison sketches do not cover the broader discovery and temporary-tuning workflows and are retained only as exploratory references. This is a planning artifact, not an implementation contract.

## Job and Audience

Help the owner, technical Mac users, and everyday Mac users understand their Mac, discover overlooked capabilities, manage privacy, prepare for demanding tasks, and run local inference. Surface mode: **Operate**. Plain-language summaries lead; technical evidence and advanced settings remain available.

## Outcome and Proof

Users can explain what a capability does, determine whether it is supported on their Mac, preview a change, inspect its result, and restore eligible settings. They can distinguish observed OS activity from app-managed inference and complete a local inference session from model preparation through unloading. Success is an observable action with accurate feedback, measured workload effects, and explicit recovery status.

Use current process probes and preference reads as the starting evidence. Show source, freshness, units, and unavailable readings. Do not treat process footprint as total Mac memory use or model file size as runtime memory. Memory pressure requires its own verified measurement.

## Direction and Surfaces

Preserve the incumbent native macOS language: system typography, standard controls, semantic state colors, keyboard navigation, and system appearance. Build code-first. No replacement branding or ornamental dashboard treatment is proposed.

**Menu-bar summary:** compact resource context, active temporary changes, session end condition, relevant warnings, app-managed inference state, supported quick actions, and an Open AI Switch action. Existing Siri control and the System Settings link remain readily accessible. Large catalogs, transcripts, and tuning forms belong in the detailed window.

**Detailed window:** system overview, capability discovery, privacy, temporary tuning, change history, and local inference with its model library. Use a native sidebar with Overview, Discover, Privacy, Tuning, Local AI, and History. It can open directly without making the menu-bar panel a required intermediate step. Closing the window must not silently terminate an active session; quitting explains pending inference and restoration consequences.

Earlier composition studies:

1. **Activity-led workspace:** service/session list with an adjacent inspector; select a workload to inspect readings and available actions.
2. **Resource-led workspace:** measured resource history leads, with OS AI and local inference work areas beneath it.
3. **Guided inference workspace:** model → preparation → session workflow leads, with persistent Mac status and separate monitoring/privacy destinations.

These studies explore useful list/inspector, resource-summary, and inference-flow structures, but none establishes the new workspace composition. The accepted workspace supersedes these sketches and includes discovery, active changes, and recovery. Native system appearance and code-first construction remain settled.

## Capability Discovery and Detail

Search by desired outcome as well as feature name. Filter by category and availability on this Mac. An unavailable feature remains understandable, with the reason and any useful guidance, instead of appearing as a broken control.

Every capability detail answers: What does it do? When is it useful? What is currently known? What evidence supports it? What can change? What are the tradeoffs? Can the change be restored? Keep technical sources and tested environments inspectable without making them prerequisites to ordinary use.

Organize discovery by outcomes as well as technical categories: understand this Mac, improve privacy control, prepare for demanding work, run local inference, and discover advanced features. Recovery remains reachable from active changes and history. These groups are navigation aids, not automatically applied optimization presets.

Evidence labels distinguish documented, experimentally verified, and observation-only entries. The same detail and action preview is reachable from discovery, monitoring, privacy, or a tuning session. A catalog entry does not imply permission or support for a write.

Action preview leads with the intended benefit, the features or work it may affect, and its duration. Show missing prerequisites and conflicts in plain language, alongside the reason an action is unavailable. Separate "setting saved" from "effect verified" when they differ. Expandable detail holds sources and recovery limits; the user does not need to interpret a dependency graph.

## Temporary Tuning Flow

The focal interaction is a visible change lifecycle: **observe → explain → preview → apply → verify → measure → restore**.

1. Choose a workload goal or select individual supported actions; recipes must be built from verified capabilities.
2. Inspect baseline readings and the proposed changes, including original and intended settings, permissions, tradeoffs, duration, and recovery limits.
3. Apply through the shared action system. Show per-action progress and outcomes; partial completion is visible.
4. Keep active changes and their end condition accessible in both the summary and detailed workspace. Prevent overlapping sessions from independently owning the same setting.
5. Compare measurements with the baseline and state when a result is inconclusive. More free memory alone does not establish a workload benefit.
6. End the session and restore eligible values. If another actor changed a setting, show the conflict and preserve the later value until the user resolves it.
7. Show restored, unresolved, unverified, and non-restorable actions separately. Helper termination cannot recreate prior process state.

After interruption, sleep, or relaunch, reconcile pending operations with current observations and explain delayed restoration. Exact-time expiry while the app is stopped or the Mac sleeps is not promised. Recovery history remains available until the active change is resolved or explicitly relinquished.

## Complete MLX Inference Workflow

The first expanded release includes an end-to-end local inference workflow. Text inference is the accepted initial modality; image, audio, and fine-tuning are not implied by “complete.”

1. **Check readiness:** identify hardware and runtime compatibility; explain missing prerequisites and offer a recoverable setup path. Existing OS monitoring remains usable when inference is unsupported.
2. **Choose a model:** inspect supported models or import a compatible local directory. Show provenance, compatibility, download size when known, local availability, and applicable model terms. Model recommendations require compatibility validation.
3. **Prepare:** explicit download or import; progress, cancellation, failure recovery, storage checks, and readiness verification. Distinguish network preparation from local execution.
4. **Load:** show loading state and measured footprint once available. Insufficient resources produce a concrete explanation and alternatives, without promising that OS helper reclamation will make any model fit.
5. **Run:** prompt or conversation input, streamed output, stop generation, copy output, and a new-session action. Clearly identify the active model and app-managed session.
6. **Tune:** basic generation settings with explanations, defaults, bounds, and reset. Expose advanced context/cache controls only when the selected runtime supports them. Indicate whether a change applies on the next generation or requires a reload.
7. **Observe:** collect measured throughput, generation timing, and memory where available. Comparisons use recorded settings and equivalent workloads; illustrative values never appear as live readings.
8. **Finish:** stop generation separately from unloading the model. Show completion, cancellation, or failure; release owned resources and reflect the observed result. Deleting downloaded files is a separate explicit action limited to app-managed storage.

Proposed scope: one active app-managed model/session at a time, with retained session records only if the user enables or confirms persistence. Treat this concurrency and persistence policy as open until brief confirmation.

## Privacy and System Controls

List each setting with observed state, explanation, source, available action, and limitations. Coverage extends beyond AI to a verified set of Mac privacy capabilities. Separate app privacy choices from OS privacy settings. Verified app controls may cover transcript persistence, clearing app-owned history, and when downloads or update checks contact the network. Inference content and operation recovery records have separate retention needs.

Read undocumented Apple Intelligence opt-in preferences without writing them. Open System Settings when a verified writable interface is unavailable. Preserve On/Off/Unknown. “Not observable” must not become “private” or “disabled.” Exact additional OS privacy controls require an engineering capability inventory before implementation.

Retain SIGTERM reclamation only for `Catalog.reclaimable`; stateful services stay excluded. An app-managed inference session stops through its runtime lifecycle, not by expanding the OS helper kill list. Administrator actions pass numeric process IDs only. Never delete SIP-protected assets.

## States, Ranges, and Interaction

- Monitoring: loading, current, stale, unavailable, permission-limited, no matching processes, and process exit during an action.
- Settings: On, Off, Unknown, unsupported, pending, failed, and a verified post-action state.
- Discovery: no matches, available, incompatible, unverified, observation-only, and stale evidence.
- Tuning: preview, applying, partial, active, expired-awaiting-reconciliation, restoring, conflict, recovery-pending, restored, and non-restorable.
- Models: empty library, invalid import, unsupported format, downloading, interrupted, unavailable offline, ready, and insufficient storage.
- Sessions: loading, ready, generating, stopping, completed, cancelled, runtime failure, and resource exhaustion.
- Present large process/model lists with native scrolling and filtering. Use stable row identities and avoid selection jumps during refresh.
- Keep long executable names, model identifiers, paths, and output inspectable. Do not hide errors or essential controls behind truncation.
- Distinguish zero from unknown. Use suitable units across small and large memory readings. Charts show only collected history with gaps marked.
- Native window resizing should preserve primary actions and readable work areas. At narrow widths, secondary inspectors may collapse; do not force conversation text into a squeezed column.
- Keyboard access, VoiceOver labels, meaningful focus transitions, and status conveyed beyond color are acceptance criteria. Streaming output must not repeatedly interrupt assistive technology users.

## Delivery and Open Decisions

Named implementation targets: existing `Sources/AISwitch/` interface and `Sources/AISwitchCore/` probes/controls, adapted to the approved capability registry, shared action lifecycle, measurements, and local recovery journal. MLX has a runtime integration boundary. Exact module/file organization remains an engineering decision. Keep `AGENTS.md` unchanged. Shape does not modify app code, dependencies, or `DESIGN.md`.

Accepted policies now live in `DECISIONS.md`: native Swift MLX, text-only and one active model/session, ephemeral transcripts, explicit saves, managed downloads and user-owned imports, task-scoped assertions, 30-day ordinary history, per-user writer ownership, and direct distribution.

Remaining gates concern tested runtime/model versions, supported environments, control evidence, real cancellation/resource release, performance budgets, and public signing. Do not reopen accepted product choices as pending preferences.

MLX LM's official documentation establishes local text generation/chat on Apple silicon as a real capability; it does not establish this app's tested compatibility matrix. Swift integration is selected; validate the packaged lifecycle: [MLX LM documentation](https://github.com/ml-explore/mlx-lm/blob/main/README.md).

The first expanded release includes the shared foundation, monitoring, verified privacy controls, discovery, a complete temporary-tuning workflow, and complete MLX inference. Text-only scope and one active model/session are accepted. Further capability coverage, advanced automatic tuning, integrations, and modalities remain future decisions; none should appear as working controls until implemented and validated.
