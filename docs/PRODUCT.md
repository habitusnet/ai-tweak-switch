# Product

<!-- impeccable:product-schema 1 -->

## Platform

macos

Native macOS utility with a menu-bar entry point, built with SwiftUI and AppKit using Swift Package Manager. A detailed six-section workspace is the accepted main interface. The package compiles with a macOS 14 floor for development and CI, while packaged preview artifacts require macOS 27.0 or later on Apple silicon; new capabilities require their own compatibility checks. This platform is recorded explicitly because Impeccable's web/iOS/Android/adaptive categories do not describe this macOS-only app.

## Users

- The owner, using the app for Mac visibility, privacy, and control.
- Technical Mac users who want to discover advanced platform capabilities, inspect activity, and tune their system and local inference workloads.
- Everyday Mac users who need understandable explanations and practical controls without process-management expertise.

All three audiences are in scope. Advanced capabilities should remain understandable and optional rather than becoming prerequisites for basic use.

## Product Purpose

Help users understand what their Mac is doing, discover capabilities and settings that are difficult to find, and make informed changes that improve privacy or support a particular workload, with measured results and a clear path back where restoration is possible.

The approved direction is a capability-based Mac control platform. System visibility, privacy, platform discovery, temporary optimization, and AI/local inference share explanations, compatibility checks, verification, and change history.

Success means users understand an action's effects and limits, observe its result, and can restore supported settings. Optimization is judged against the user's workload and its tradeoffs, rather than free-memory totals alone.

## Positioning

Public line (see `BRAND.md`): "See which AI is switched on." A local, native tool that connects discovery and explanation to verified control. Each capability tells the user what is known, what is supported on this Mac, what can change, and how to recover. Temporary tuning follows an explicit observe → explain → preview → apply → verify → measure → restore workflow.

The original AI utility is expanding into the accepted workbench. `IMPLEMENTATION_PLAN.md` records implemented work and validation gates; product scope alone is not evidence that a feature is qualified for public release.

## Operating Context

Users open the menu-bar panel to inspect status and memory, change Siri settings, open Apple Intelligence settings, or temporarily reclaim helper memory. Optional launch-at-login support keeps the utility available. A keep-off preference enables warnings and notifications when Apple Intelligence reads as on, including after OS updates.

Memory readings represent physical footprint, including resident and compressed memory. Process availability, permissions, and OS changes affect what can be observed or controlled.

The expanded product also serves users preparing for demanding work, reviewing privacy choices, or exploring overlooked macOS features. A tuning session groups selected supported actions, retains their original settings, reports measured outcomes, and tracks restoration. Terminating a process cannot restore its previous execution state; each action must state its actual recovery semantics.

## Capabilities and Constraints

### Original behavior and implementation direction

- Siri enable/disable through its system preference and agent restart.
- Apple Intelligence On/Off/Unknown status, with a link to System Settings.
- Per-feature memory totals and an expandable process list.
- Temporary SIGTERM requests for explicitly catalogued same-user inference helpers, with fresh identity checks. Elevated termination is disabled until safe execution-time validation exists.
- Warning state and notification tracking once per macOS version when the keep-off preference is active.
- Optional launch at login.

### Durable boundaries

- Keep undocumented Apple Intelligence opt-in preferences read-only; preserve Unknown when evidence is insufficient.
- Reclaim only helpers in `Catalog.reclaimable`. Administrator commands contain numeric process IDs only.
- Do not delete SIP-protected model files or imply permanent memory savings from helper termination.
- Preserve the local native menu-bar workflow. Revalidate process names and preference assumptions after OS updates.
- Explain whether an advanced capability is documented, experimentally verified, or observation-only, and identify the tested environment. Discovery alone never authorizes an unsupported write.
- Track original settings before reversible writes, verify outcomes, and avoid overwriting later user changes during restoration.
- Retain local recovery records for unfinished tuning sessions; label partial restoration and changes that cannot be undone.

### Confirmed expansion direction

Build five connected areas: system visibility, privacy control, advanced platform discovery, temporary optimization, and AI/local inference. A shared capability system is the approved foundation; existing probes and controls become its first adapters.

The first expanded release includes complete Swift-native MLX text inference with one active model/session. Exact supported models and packaged-runtime compatibility remain validation gates. Accepted product policies are recorded in `DECISIONS.md`. The exact broader macOS controls require a capability inventory and verification before becoming release commitments. See `PRD.md` for requirements and delivery gates.

## Brand Commitments

The brand brief, `BRAND.md`, sets the line, the line-up, voice rules and vocabulary; it supersedes this section where they differ. The existing product name is AI Switch. Explain system state, actions, limitations, and results in direct, understandable language. The owner requests quality design; no specific palette, typography, or replacement visual identity has been selected.

Habitusnet is the preferred company publisher, with personal publication as a fallback. The requested repository is `habitusnet/ai-tweak-switch`; the repository name does not rename the app. Exact legal publisher and public signing/bundle identities remain release configuration gates.

## Evidence on Hand

- `README.md`: current feature descriptions and operational limitations.
- `Sources/AISwitch/AISwitchApp.swift`: implemented menu-bar workflow and feedback.
- `Sources/AISwitchCore/`: process catalog, preference access, probing, and reclamation logic.
- `Tests/AISwitchCoreTests/CoreTests.swift`: core behavior tests and live-probe checks.

There is no supplied evidence for performance benchmarks, privacy gains, or MLX tuning outcomes. Future claims require validation.

## Product Principles

1. Make system behavior and overlooked capabilities understandable before asking users to act.
2. Connect every control to its effects, compatibility, verification, and recovery limits.
3. Make temporary changes traceable and restore supported settings without erasing later user choices.
4. Support everyday use while keeping technical evidence and deeper controls inspectable.
5. Preserve honest uncertainty and validate workload and privacy benefits before making claims.
