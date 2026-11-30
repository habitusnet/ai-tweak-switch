# Mac Control Platform — Implementation Plan

Release 2026-11-28: 0.7.0 build 20 is published as the Technical Preview (signed, notarized DMG; record in `VALIDATION.md`). Upgrade from builds 11 and 18, energy impact and accent variants remain Not established.

Current release: 0.8.0 build 21, released 2026-11-29 (signed, notarized, GitHub Release v0.8.0, signed update feed, Homebrew cask); see `docs/VALIDATION.md`, "Release 0.8.0 build 21". Status and open gates per feature are in [section 10](#10-release-080--integrated-2026-11-29).

Status: implementation in progress against the accepted decisions in `DECISIONS.md` (2026-10-13). The source comparison below describes the original baseline; the implementation evidence section records new behavior and remaining gates. Scope update 2026-10-30: the owner accepted the Evidence-Bound Technical Preview (`DECISIONS.md` amendment of the same date); section 7 classifies the remaining gates as preview or post-preview.

Baseline: source at `fbec305`, inspected on 2026-10-13. `swift test` built the app and passed all six XCTest cases, including the live snapshot check, with no skips. The first sandboxed attempt failed on compiler-cache permissions; the permitted rerun passed. These tests establish the existing baseline, not expanded-platform readiness.

## 1. Current Code Compared with Requirements

| Area | Current implementation | Reuse | Required change |
| --- | --- | --- | --- |
| Process catalog | `Catalog.swift`: two feature groups and an explicit reclaimable-name set | Keep names and termination allowlist as initial evidence | Add evidence/version metadata through adapters; avoid turning the AI feature enum into the universal capability registry |
| Process observation | `ProcessProbe.swift`: catalogued PIDs, executable names, physical footprints, `top` fallback | Retain the low-level readers and parsing fixtures | Add observation source/status/time, ownership and target identity, partial coverage, asynchronous scheduling, bounded subprocess work |
| System controls | `Settings.swift`: Siri read/write, AI opt-in read, Settings link | Wrap as the first control/observation adapters | Checked command results, support evidence, original-state capture, and verification; AI preferences stay read-only |
| Action execution | Direct `kill`, `defaults`, `killall`, and `osascript` calls | Preserve explicit executable paths and argument separation | Shared prepare/execute/verify lifecycle, per-target results, dependencies, revalidation, and recovery |
| Persistent state | `UserDefaults` for warning/login-related app behavior | Preserve existing user preference keys | Add a separate versioned local operation journal; defaults are not recovery storage |
| Tuning and history | Two-second before/after catalog-total comparison | Retain refresh-after-action intent | Baselines, contextual measurements, session ownership, expiry, partial completion, and supported restoration |
| UI | `AISwitchApp.swift`: one 340-point menu-bar panel and a combined `Model` | Keep native menu-bar entry, current controls, and system appearance | Shared app state, separate services, detailed window, capability detail, active changes, discovery/privacy/tuning/inference/history surfaces |
| Local inference | No runtime, models, downloads, or sessions | Reuse common observation/action contracts | Entire MLX integration and model/session lifecycle are new work |
| Build | Swift tools 5.10 manifest; no external packages; script copies one executable and generates a plist | Keep reproducible build entry and `--no-install` | Validate MLX toolchain/resources, package resource bundles and Metal assets as required, select dependency pins, verify packaged execution |
| Tests | Six core XCTest cases, including two live checks | Keep pure catalog/parsing/guard coverage | Add injected failures, deterministic observations, action/recovery state tests, runtime doubles, packaging and device integration checks |

## 2. Existing Gaps to Correct Before Expansion

These findings describe the original baseline. Several are addressed by the implementation below; retain them as acceptance checks.

| Finding and location | User impact | Planned correction |
| --- | --- | --- |
| `Settings.swift:18`: `setSiri` ignores the returned exit code; `AISwitchApp.swift:72` announces success unless process launch throws | A failed write can appear successful | Preserve nonzero exit results, refresh the preference, distinguish stored state from verified effect |
| `AISwitchApp.swift:49`: refresh performs synchronous probing/preferences on `@MainActor`; `ProcessProbe.swift:28` waits for `top` without a deadline | Slow probes can stall the interface | Run bounded I/O outside the UI executor, coalesce refreshes, publish snapshots on the main actor |
| `AISwitchApp.swift:45`: missing footprints become zero in totals | A partial reading looks complete | Show known subtotal plus missing-count/coverage; retain unknown as unknown |
| `ProcessProbe.swift:100`: allowlist membership is the only reclamation filter | Labels saying “idle” imply a check that does not exist | Use honest eligible-helper wording until an idle criterion is validated; explain disruption and revalidate every target |
| `AISwitchApp.swift:89`: every failed kill becomes an admin candidate | Exited targets and other errors appear to need privilege | Capture error category per target; offer elevation only for eligible permission failures |
| `AISwitchApp.swift:97` and `ProcessProbe.swift:111`: later elevation uses stored PIDs with no identity check | A stale PID can refer to another process | Record and recheck identity/ownership/eligibility; assess revalidation at the authorization/execution boundary before retaining privileged reclamation |
| `ProcessProbe.swift:106`: public admin command accepts arbitrary signed PIDs and the admin executor does not itself enforce the allowlist | Positive numeric text alone does not establish an eligible single-process target | Reject nonpositive IDs, accept typed validated targets internally, and keep allowlist enforcement at execution boundaries |
| `AISwitchApp.swift:108`: a catalog-total decrease is called “freed”; increases are clamped to zero | Unrelated changes can be attributed to the action; regressions disappear | Show observed signed delta and coverage; reserve benefit claims for appropriate workload comparisons |
| `ProcessProbe.swift:54`: numeric conversion does not reject nonfinite, negative, or out-of-range values | Malformed probe data can cause conversion failures | Bounds/finite-value validation and parser edge-case tests |
| `AISwitchApp.swift:60`: notification bookkeeping is written before authorization/scheduling result; copy attributes state to an OS update | Missed notifications can be suppressed; causal wording exceeds observation | Separate attempt/delivery policy, handle scheduling results, and report observed On state without asserting cause |
| `CoreTests.swift:53`: live snapshot demands every footprint be available | Environment-dependent permissions can fail a test even when honest partial reporting is correct | Keep a separate live integration check; test partial coverage deterministically |

PID/path/owner rechecks reduce stale-target risk but are not an atomic guarantee with a later `kill(pid, ...)`. If the supported mechanism cannot meet the intended privileged-target contract, retain observation/guidance and block that execution path until the boundary is validated.

## 3. Proposed Code Organization

Extend the existing package incrementally. Keep platform-neutral contracts and recovery logic in `AISwitchCore`; use directories before adding more package targets. Add one inference target only when the runtime spike proves it useful. Existing names and bundle identity remain unless a separate product decision changes them.

```text
Sources/AISwitchCore/
  Catalog.swift, ProcessProbe.swift, Settings.swift   # retained, narrowed
  Capabilities/   # definitions, registry, support, typed observations/impact
  Actions/        # adapter protocol, plans, execution and target validation
  Recovery/       # operation records, journal, reconciliation and conflicts
  Monitoring/     # sampling, partial snapshots, bounded measurement history
  Tuning/         # recipes and session lifecycle
Sources/AISwitchInference/                           # added after F0 gate
  InferenceRuntime.swift, ModelStore.swift, InferenceSession.swift
  MLXRuntime.swift                                  # selected backend only
Sources/AISwitch/
  AISwitchApp.swift, AppModel.swift
  Services/       # notifications, login item, app lifecycle
  Views/          # summary, workspace, capability detail, actions/history
Tests/AISwitchCoreTests/
Tests/AISwitchInferenceTests/                        # fake-runtime and integration
docs/capabilities/                                 # source/tested-environment records
```

File names are proposed implementation targets, not existing files. Do not create empty scaffolding for all of them at once. `Package.swift` gains the inference/test targets and pinned packages after validation; avoid linking MLX through multiple framework paths.

UI state stays on `@MainActor`. The monitoring service schedules non-overlapping reads. The action coordinator serializes ownership and mutations of the same resource while allowing unrelated observations to continue. Blocking process I/O runs through an asynchronous, cancellable runner with concurrently drained bounded output, timeouts, and typed launch/exit/permission results; placing a blocking call inside an actor does not by itself make it nonblocking.

The journal records prepared intent and prior values durably before a reversible write. If persistence fails, do not execute that write. Reconcile pending records after interruption rather than blindly replaying actions. Separate operation recovery records from optional inference conversation storage; define corruption/version-migration handling and retained-history limits.

### MLX feasibility and packaging gate

The owner selected Swift-native MLX. Validate pinned versions against loading, streaming, cancellation, unloading, packaged execution, and observability. A Python comparison is no longer a decision gate; do not ship or install a second runtime.

Upstream's current `mlx-swift-lm` main manifest requires Swift tools 6.2, while this repository declares 5.10; the library's macOS deployment minimum is a separate concern. The upstream README also describes breaking downloader/tokenizer integration changes. Validate a matched release/tag set and transitive requirements instead of taking moving `main` branches. [MLX Swift LM manifest](https://raw.githubusercontent.com/ml-explore/mlx-swift-lm/main/Package.swift), [integration documentation](https://github.com/ml-explore/mlx-swift-lm#usage).

The current `build.sh` only copies the executable. Upstream warns that command-line SwiftPM does not build its Metal shaders and describes Xcode-based builds. The spike must prove the selected version's resource/Metal build path, and run inference from the packaged `.app` outside the checkout before accepting the packaging approach. Preserve a convenient build entry even if its internals need `xcodebuild`. [MLX Swift build guidance](https://github.com/ml-explore/mlx-swift#swiftpm).

Do not raise the `Package.swift` macOS 14 compilation floor or assume Intel support solely because a development machine succeeds, and do not conflate that compilation floor with the packaged launch floor (`LSMinimumSystemVersion` in `build.sh`, 27.0 for the technical preview). Record the tested OS/architecture/toolchain matrix. General monitoring remains available wherever its own adapters are supported; compile-time dependencies and runtime availability are tested separately.

## 4. Dependency-Ordered Work Items

Each item is an implementation/review unit. “Depends on” denotes integrated acceptance blockers; research and contract-based UI work may start earlier. Requirement IDs refer to `PRD.md`.

| Task | Package | Concrete changes and outcome | Depends on | Requirements |
| --- | --- | --- | --- | --- |
| T01 | F0 | Create `docs/capabilities/` inventory for current reads/writes, support evidence, permission behavior, and first reversible candidate; define evidence expiry and resource baselines | — | CAP-01, CAP-02, CAP-04, DISC-02, PRIV-01 |
| T02 | F0 | Validate the selected Swift-native runtime and supported models; prove prepare/load/stream/stop/unload and packaged resources; record selected versions/toolchain and comparison | — | MLX-01, MLX-02, MLX-04, MLX-05, MLX-08 |
| T03 | F1 | Add injectable async process runner; migrate Settings/probe subprocesses to checked, timed results; validate parsing; make Siri feedback reflect read-back | — | CAP-03, MON-02, CTRL-01 |
| T04 | F1 | Add typed capability/impact/support/observation models and registry; wrap existing catalog, Siri, AI read, and login behavior as initial adapters | T01, T03 | CAP-01, CAP-02, CAP-04, DISC-02, PRIV-01 |
| T05 | F1 | Add coalesced background sampling, timestamps/source/coverage, target ownership/identity, bounded history, and validated system-resource observations; remove zero coercion in `Model.total` | T03, T04 | MON-01, MON-02, MON-03 |
| T06 | F2 | Implement dependency/impact plans, cycle/conflict rejection, just-before-execution checks, typed results, and per-resource ownership | T04 | CAP-03, CAP-04, CAP-05, TUNE-03, TUNE-06 |
| T07 | F2 | Add versioned durable journal and minimum recovery schema; atomic persistence, migration/corruption handling, history protection, and injected failure tests | T04, T22, T23 | TUNE-02, HIST-01, OPS-05 |
| T08 | F2 | Integrate execution with journal and read-back verification; preserve unknown originals and separate effect/state confirmation | T03, T06, T07 | CAP-03, TUNE-02, TUNE-03 |
| T09 | F2 | Implement explicit restoration order, applied-value comparison, conflicts, expiry, wake/relaunch reconciliation, and unresolved recovery | T08 | TUNE-04, TUNE-05, TUNE-06, HIST-01 |
| T10 | F3 | Harden existing reclaim adapter: eligibility/identity rechecks, positive IDs, per-target errors, honest idle semantics and privileged-boundary evaluation | T05, T08 | CTRL-02, MON-01, CAP-02 |
| T11 | F3 | Build evidence-backed discovery/privacy entries with search/outcome grouping and only verified read/write/guidance paths; document app/network/retention policies and evidence limits | T01, T04, T08, T24 | DISC-01, DISC-02, PRIV-01, PRIV-02, PRIV-03, OPS-07 |
| T12 | F3 | Add measurement comparisons with workload context, signed deltas, counter-metrics, and neutral/worse/inconclusive results; replace `settle` benefit claims | T05, T08 | MEAS-01, MEAS-02 |
| T13 | F3 | Implement one useful tuning recipe/session with preview, apply, active state, measurement, and eligible restoration | T09, T11, T12 | TUNE-01, TUNE-02, TUNE-03, TUNE-04, TUNE-05, TUNE-06, MEAS-01, MEAS-02 |
| T14 | F4 | Add inference target/interface and fake runtime; hardware/readiness checks and support results; avoid forcing external-runtime setup for unsupported monitoring-only use | T02, T04, T06 | MLX-01 |
| T15 | F4 | Implement model inventory/import/download, provenance/terms, resource checks, cancellation/recovery, and app-owned versus imported-file boundaries | T14, T07, T08, T25 | MLX-02, MLX-03, PRIV-03, OPS-06 |
| T16 | F4 | Implement actor-owned session lifecycle, streamed generation, stop/new session/unload, typed failures and resource observations; integrate selected MLX backend | T14, T15, T08, T05 | MLX-04, MLX-05, MLX-07, MLX-08 |
| T17 | F4 | Add supported tuning controls/defaults/bounds/reset and application timing; benchmark equivalent workloads with settings recorded | T16, T12 | MLX-06, MLX-07, MEAS-01, MEAS-02 |
| T18 | F5 | Extract `AppModel`, notification/login/lifecycle services and menu-bar view; add shared native window scene and capability detail; implement the accepted six-section workspace | T04, T05; final integration T13, T17 | UX-01, CAP-04, DISC-01, MON-02 |
| T19 | F5 | Connect active changes/history/conflict recovery and inference views; handle close/quit, unsaved work and pending restoration; correct notification state/copy/results | T09, T13, T17, T18 | UX-01, UX-02, HIST-01, TUNE-06, CTRL-01 |
| T20 | F5 | Update `Package.swift`/`build.sh` for selected runtime and resource bundles, pin dependencies, package attribution, validate optional unsupported state; preserve `--no-install` | T02, T16, T19, T22 | MLX-01, MLX-04, MLX-08, UX-02, OPS-02 |
| T21 | F5 | Run integrated accessibility, crash/conflict/cancellation/permission, compatibility, inference and overhead qualification; update README to shipped behavior | T10, T11, T13, T17, T19, T20, T26 | All 42 release requirements, including OPS-01 through OPS-08 |
| T22 | F0 | Write bounded release/operations decisions: initial catalog/recipe/model, distribution path, data categories/retention/export, temporary end conditions and numeric budget method/targets; leave unanswered choices explicit | — | OPS-01, OPS-02, OPS-05, OPS-08 |
| T23 | F2 | Add process-level writer ownership and crash-lock recovery, acting-user/scope validation, storage access rules and duplicate-instance behavior; define cross-user limits | T04, T22 | OPS-04, OPS-05 |
| T24 | F3 | Add contextual permission coordination and explanation, denied/revoked behavior and manual recovery; wire prompts only to validated capability needs | T04, T06, T22 | OPS-07, CAP-02 |
| T25 | F4 | Implement revision/provenance/integrity checks and safe model-import path handling; enforce selected custom-code/runtime trust policy before production loading | T02, T14, T22 | OPS-06, MLX-02, MLX-03 |
| T26 | F5 | Validate chosen release signing/entitlements/install path; implement active-session upgrade/migration handling and removal/manual-recovery guidance; authenticate update artifacts if an updater is selected | T07, T09, T20, T22 | OPS-02, OPS-03 |

T01 and T02 can proceed independently. T03 starts without either research task completing. F3 control/tuning and F4 inference can proceed independently once their foundation contracts work. A test-double inference UI may be explored early, but final readiness requires actual packaged inference.

Task numbers are stable identifiers, not execution order: T22 is an early policy/decision task, T23 precedes persistent mutation ownership, and T25 precedes production model preparation. Policy drafts and storage/runtime prototypes can proceed while choices are pending; final acceptance depends on resolved policies. Public distribution work applies when that path is selected; no updater, App Store submission, or extra permission is implied by adding these tasks.

## 5. First Implementation Slice

Start with T01–T05 and T22, taking small integrated steps:

1. Add failure-focused tests and the checked async runner; preserve the current panel while fixing misleading success/zero reporting and synchronous waits.
2. Introduce capability contracts around the existing adapters, with actual evidence and support states rather than a speculative catalog.
3. Publish timestamped, partial snapshots to the current UI and measure sampling overhead.
4. Run the MLX feasibility/packaging spike and reversible-control research alongside these changes; record gates before importing production dependencies.
5. Fix the release catalog and operational policy decisions before persistent mutation and production model loading. Define the actual supported scope without cutting the complete MLX workflow or other approved product areas.

This establishes a reliable base without claiming full platform delivery. Next complete T06–T09 before making new reversible writes. T10 may need an earlier conservative patch if the existing privileged path cannot satisfy target checks; do not expand its authority while the boundary is unresolved.

For a first reversible tuning candidate, evaluate an existing Siri setting or app-owned inference setting before searching for an undocumented system knob. A saved preference can be reversible while its agent restart remains a non-restorable side effect. The candidate must pass the exact restoration/benefit gates; it is not automatically approved as a useful recipe.

## 6. Validation Plan

Keep tests near the code they validate. Core tests use injected clocks, subprocess results, process identities, observers, and journal storage. They must not toggle real Siri settings, terminate OS helpers, prompt for administrator access, or download models as part of ordinary unit testing.

- **Runner/observations:** nonzero exit, launch failure, timeout, cancellation, bounded output, partial permissions, stale snapshot, changing target, and malformed memory values.
- **Capability/planner:** incompatible environments, permission limits, transitive prerequisites, cycles, conflicting writes, changed preconditions, and observation-only write rejection.
- **Execution/journal:** failure before durable intent, crash after intent/before write, crash after write/before verification, duplicate execution requests, partial batches, corrupt/old records, and history cleanup with active recovery.
- **Restoration:** correct original values, unknown originals, external modifications, ownership conflicts, dependency ordering, failed rollback, missed expiry, wake/relaunch reconciliation, and no blind replay of one-shot actions.
- **Measurement:** unknown versus zero, missing coverage, signed changes, sampling windows, history bounds, model/workload context, and honest inconclusive results.
- **Inference:** fake-runtime preparation/loading/streaming/stop/unload state transitions, download interruption, invalid import, insufficient resources, model-switch conflicts, settings timing, and record retention. Run real-model checks separately against the selected backend.
- **Native UX/package:** keyboard/VoiceOver, long identifiers, resize, appearance, active-change visibility, window close/quit, login launch, notification denial, and a signed packaged launch outside the source checkout. Confirm actual Metal resources and unload behavior.
- **Operational trust:** duplicate instances, stale writer ownership, different user identities, data-access permissions, redacted diagnostic export, model revision/integrity failure, unsafe import paths, denied/revoked access, and preserved functionality after denial.
- **Upgrade/removal:** migration with active changes, incompatible adapter versions, interrupted upgrade, recovery from an older app version, and manual restoration when the app is unavailable. Test the selected public distribution path on a downloaded/quarantined bundle when applicable; a local ad-hoc build is not public-release evidence.
- **Numeric budgets:** measure observation overhead, UI latency, storage/history bounds, cancellation/resource-release windows and idle/battery behavior on the declared environments; record thresholds and regressions without fabricating gains.

During core work use `swift test` and focused `swift test --filter <Suite>`. Test the release bundle with `./build.sh --no-install`; after MLX selection, the script may call a validated Xcode build internally. Add an explicit opt-in real-model integration command with declared model/device requirements. Select the CI host/toolchain only after T02; no CI currently exists in this repository.

Six passing baseline tests do not exercise nonzero process exits, real restoration, target races, model inference, packaging resources, or UI responsiveness. Those checks are necessary before declaring the respective tasks complete.

## 7. Remaining Evidence Gates

| Gate | Evidence needed | Blocks |
| --- | --- | --- |
| Additional macOS/privacy controls | Source, tested environment, permissions, affected features, effect verification and recovery semantics. 0.8.0 adds one read-only reader (five `com.apple.applicationaccess` keys, section 10); no second writable control had a documented preference with readback | Specific T11 entries and T13 recipes |
| First reversible tuning workflow | Useful workload, known original state, functional verification, controlled comparison and conflict recovery | T13 acceptance |
| MLX backend/version/build | Actual matched-tag prototype and packaged model lifecycle; toolchain, architecture, tokenizer/downloader and resources | Production T14–T17 and T20 |
| Elevated execution boundary | Exact target validation at execution, typed outcomes, retained numeric-PID restrictions and residual race analysis. Built for 0.8.0 (section 10): two fixed `AdminCommand` templates through a one-shot `osascript` authorization, typed `AdminQuitOutcome`, residual PID-reuse race documented. Remaining: `Catalog.adminReclaimable` is empty until each helper is quit once on the owner's Mac; prompt text and -128 cancel detection on macOS 27 | Privileged T10 acceptance |
| Initial modality/concurrency | Accepted: text-only and one active model/session; verify enforcement | Model/session acceptance |
| Storage and retention | App-owned paths, import ownership, retention defaults, download recovery, journal integrity and user-visible cleanup | T07/T15 release acceptance |
| Workspace composition | Accepted six-section native window and menu summary; verify real UI states | Final T18/T19 UI |
| Overhead/support budgets | Representative supported environments and sampling/inference measurements | T21 release qualification |
| Bounded release catalog | Initial capability list, recipe, supported model workflow and acceptance matrix | T11/T13/T15 release scope |
| Distribution/permissions | Direct distribution accepted; 0.3.1 Developer ID signed, notarized, stapled, and Gatekeeper-accepted as a quarantined copy. Downloaded-copy launch and denied-access validation remain | T20/T24/T26 release acceptance |
| Publisher identity | Confirmed: Habitusnet Consulting AG, team `B5A5D69S46`, Developer ID certificate, notarization API key, bundle ID `ch.habitusnet.aiswitch` with one-time preference migration. Support/privacy destinations unconfirmed | Public publisher metadata |
| Operational data policy | Per-category local storage/access, retention, diagnostic redaction/export and recovery-record protection | T07/T23 and any export feature |
| Process/user ownership | Single-writer coordination, crash recovery and setting scope/acting identity | T23 and persistent mutation |
| Model/runtime trust | Pinned sources/revisions, validation method, import boundaries and custom-code policy | T25/T15 production preparation |
| Update/removal recovery | Active-session reconciliation, compatible migrations, manual recovery and selected update mechanism. Sparkle 2.9.3 built for 0.8.0 (section 10), behind consent, with a signed feed and install postponed while work is active. Remaining: the owner's EdDSA key, the first signed appcast, and an observed N → N+1 update of a notarized build | T26 and public/update delivery |
| Local-inference routing | Built 2026-11-22 on branch `harness-accounts-routing` (R1, R2; [spec](superpowers/specs/2026-11-21-local-inference-routing-design.md)), accepted in DECISIONS.md 2026-11-22. Remaining: LM Studio and `mlx_lm.server` evidence before they are recognized; what `ollama launch` changes on disk; Codex once its provider layout is sourced; packaged VoiceOver and largest-text passes; a separate decision before any routing control (R3) or Privacy rows. Decided 2026-11-29 and built for 0.8.0 (section 10): R3 for Claude Code's user-scope key, and LM Studio and `mlx_lm.server` recognized from documentation. Remaining: re-read and date their documentation, confirm LM Studio's listening process and Anthropic API, and the owner's end-to-end edit/restore check | Clearing `documentationOnly`; R3 for other harnesses |
| Harness accounts | Built 2026-11-22 on branch `harness-accounts-routing` (A1; [spec](superpowers/specs/2026-11-21-harness-accounts-design.md)), accepted in DECISIONS.md 2026-11-22. Remaining owner gates: the cache lifecycle check (gate 7; until then "meaning not confirmed" and no refresh guidance, so A2 and `harness.accounts.refresh` stay absent), sourced display names for plan strings (gate 4; until then "Unrecognized value"), the Codex key-name check (gate 2); packaged VoiceOver and largest-text passes; a separate decision before any live usage (A3) | Live usage (A3); usage on Overview or the menu bar |
| Project website | Added 2026-11-10: a static site serving the download, privacy, and support destinations; Cloudflare Pages at `aiswitch.toolman.ch`, Git-connected to `main`, merge = publish (owner, 2026-11-13/14); DMG host the version's GitHub Release, with the repository made public first (owner, 2026-11-18); screenshots and recordings from the owner's Mac in daily use, checked for personal data (owner, 2026-11-18); no analytics. The download page lists 0.7.0 build 20, released 2026-11-28, from the version's GitHub Release, with a "Watch for new releases" link to the repository's `releases.atom` feed beside the version (added 2026-11-29; the design review's 2026-11-18 note about a "Not published yet" status is done). From 0.8.0 the site also serves `appcast.xml` for the updater, written by `scripts/make-appcast.sh` at release (not created yet). Homebrew: a second way to install and update, `brew install --cask habitusnet/tap/ai-switch`, from the same DMG (owner, 2026-11-18); `scripts/make-cask.sh` writes the cask and `scripts/tests/cask-audit.sh` checks it; the tap repository's cask, this site copy and the acceptance run follow the first public release (plan `docs/superpowers/plans/2026-11-18-homebrew-cask.md`, Task 4). Plan: qualification Task 17A | Public download and announcement |

### Preview scope classification — 2026-10-30

The owner accepted the Evidence-Bound Technical Preview on 2026-10-30 (`DECISIONS.md` amendment of the same date; [specification](superpowers/specs/2026-10-30-evidence-bound-technical-preview-design.md)). Feature scope freezes after build 13; subsequent changes address release-blocking defects or qualification findings. For this preview, the open gates are the ones in [docs/superpowers/plans/2026-10-30-preview-qualification.md](superpowers/plans/2026-10-30-preview-qualification.md): packaged-app accessibility, keyboard, and appearance acceptance; supervised Siri mutation/recovery and permission qualification; final-model smoke and sustained inference checks; numerical operating budgets; the Developer ID–signed, notarized DMG and its genuine Safari-downloaded installation and upgrade validation; and the owner's support, privacy, and download destinations.

The following are **post-preview** work, not preview blockers: general multi-action dependency planning (T06), elevated or privileged reclamation (the T10 privileged-execution boundary), broader OS capability coverage and additional privacy controls beyond the bounded catalog (further T11/T13 entries), and older-OS/Intel qualification. Where dated entries in section 9 or in `VALIDATION.md` list these among remaining gates, they record their date's state and stay historical.

The two floors are intentional and distinct: `Package.swift` keeps the macOS 14 **compilation floor** so development and CI keep building there, while packaged preview artifacts carry the **launch floor** `LSMinimumSystemVersion` 27.0 from `build.sh` and advertise macOS 27.0 or later on Apple silicon. Compiling at the macOS 14 floor does not qualify launching on macOS 14, and the 27.0 launch floor does not raise the compilation floor; a later cleanup must not silently align or widen either.

These gates do not block unrelated core contracts, parser fixes, observation work, or runtime research. Core observation, restoration, and inference stay independently testable.

The first release must state precisely what “temporary” promises and which privacy outcomes are actually observable. A stored setting, enabled feature, process reading and network behavior are different evidence; the UI and release claims cannot substitute one for another. See the operational policies in `PRD.md` for the full contract.

## 8. Scope and Handoff

Retain the local native app, existing contributor guidance, system asset protections, AI read-only boundary, termination allowlist, and the complete MLX commitment. This plan adds no arbitrary shell executor, remote action catalog, plugin marketplace, unattended optimization rules, or always-on privileged daemon. A helper is considered only if the validated execution contract requires it.

`PRD.md` owns outcomes and acceptance requirements; this file owns the source comparison and work dependencies; `SHAPE.md` owns proposed interaction behavior. Update task status and evidence as work lands. No implementation task is marked done solely because the proposed type or view exists.

## 9. Implementation Evidence — 2026-10-13

Accepted policy source: `DECISIONS.md`. Implementation is an owner alpha, not a qualified public release. `AGENTS.md` remains unchanged.

- Core: bounded checked subprocesses, robust parsing, fresh PID/name/start-time/UID checks, partial memory readings, timestamped background snapshots, and capability descriptions.
- Operations: versioned local journal, per-user process lock, durable intent before Siri writes, verified preference readback, explicit eligible restoration, recovery-preserving cleanup, and redacted export preview. Bare-PID administrator execution removed.
- Workload: optional process-scoped idle-sleep assertion during inference, release after completion/cancellation, crash/relaunch reconciliation, explicit quit handling.
- Native UI: Overview, Discover, Privacy, Local AI, History, and menu-bar summary (Tuning removed 2026-10-15; see DECISIONS.md). Contextual notifications; no unsupported causation claim.
- Inference: pinned native MLX backend, two revision-pinned model manifests, explicit network downloads with hash checks and file-level retry, data-only imports, streaming text, bounded settings, cancellation, context reset, unload/reload, manual transcript saving, and comparative run measurements.
- Packaging: resource/Metal bundle inclusion and opt-in real-model smoke executable. Dependency lockfile is part of the reproducible source.

Validation results are recorded in [VALIDATION.md](VALIDATION.md): 16 passing XCTest cases, successful ad-hoc release packaging/signature verification, both pinned models running in the bundled smoke workflow, and a real native import/load/generate/stop/unload check. No task is considered fully qualified solely because its UI exists. Typed general multi-action dependency planning, broader OS capability coverage, elevated target execution, full failure injection across mutation boundaries, exact performance budgets, older-OS/Intel qualification, and launch of a downloaded notarized copy remain release gates.

### UI and Settings Hardening — 0.2.1

Follow-up evidence: 24 passing XCTest cases, strict ad-hoc bundle verification, prepared small-model bundled lifecycle smoke, and live Settings/permission/AX checks. A serial journal actor preserves durable preparation ordering and offloads storage work; hourly maintenance retains unresolved recovery. Separate cleanup gates allow release after journal failure. Native Settings, full permission states, draft-preserving preparation, duplicate-submission guards, lazy transcript/history, buffered streaming, semantic headings, announcement requests, and MiB labels address the baseline audit findings. See [HARDENING.md](HARDENING.md).

These changes advance T07/T18/T19/T23 evidence without completing their public-release gates. Actual OS approval/revocation, VoiceOver speech, expanded appearance/size coverage, long-session performance, real mutation failure injection, and installed/signed login eligibility still need qualification. The original audit score has not been reassessed.

The 2026-10-14 [0.2.2 native polish pass](POLISH.md) adds shared reading/accessibility representations, wrapping action groups, long History title handling, visible prompt/action labels, and compact Settings with verified scroll access. The 24-case behavior suite and release packaging/signature checks passed. This advances T18/T19 evidence while retaining the appearance, minimum-size, VoiceOver, performance, and public-distribution qualification gates.

### Connected Workload Journey — 0.3.0

[WORKLOAD_JOURNEY.md](WORKLOAD_JOURNEY.md) connects observed conditions to preparation, generation, comparison, and release. Implemented: contextual Overview actions; a three-step Tuning plan; typed inference phases; three built-in and up to 12 validated personal presets; 20 ephemeral run records with actual conditions; qualified signed comparisons; draft-preserving repeats; distinct cancellation; and timestamped unload feedback. Detailed runtime errors cannot enter durable generation history. The general multi-action dependency planner and broader OS recipes remain separate work.

Evidence: 34 passing tests, successful local packaging/strict signature verification, prepared small-model smoke lifecycle, and native generation/repeat/unload observations. This advances workload, inference, data-policy, and interface acceptance evidence without completing public-release gates. The finish review's scrolling/navigation finding remains open; unsuccessful layout/input experiments were removed. Owner-approved disposal and final-bundle recapture are complete; the navigation displacement persisted. On 2026-10-15 its cause was identified as the message bar's vertical `fixedSize` raising the window's minimum height; it is fixed in 0.3.1 build 7 and covered by a window layout test. Native visual acceptance remains open. See [VALIDATION.md](VALIDATION.md) and the workload finish/design reports. This remains an owner alpha.

0.3.2 (2026-10-15): critique-driven workspace refinement — five sections, observed-state headline, readiness-driven Local AI actions, single control owners, readable History, and message severity. 45 tests, signed build, and smoke lifecycle passed; dark-mode and native visual acceptance remain open. See VALIDATION.md.

### Exposure Map — 0.4.0 build 10

[EXPOSURE_MAP.md](EXPOSURE_MAP.md) sets direction. Implemented on `exposure-map`: Standard and Advanced perspectives; the exposure map of observed AI reach; What changed against a reviewed baseline with Mark as Reviewed; features blocked by a configuration profile, from documented restriction keys counted only when forced; the half-lit brain app icon; and the critique-driven polish (grouped map, Changed tags, one next step, safer labels). 60 tests, the signed build, and the smoke lifecycle passed; see VALIDATION.md. A re-critique (27/40) led to build 10: grouped changes linked to Settings, one settings link, map-sized preference rows, and recovery-first prominence. Build 10 is notarized and stapled. Remaining: native visual acceptance (dark mode, accent, sidebar) and launching a browser-downloaded copy.

Build 11 (Developer ID–signed, notarized, and stapled) carries everything after build 10: `top` sampling only while Advanced is on screen, occlusion-based on-screen checks, What changed staying in place after review, and state-feedback motion; see VALIDATION.md. The open-window and menu-panel sampling paths were checked on build 11 (15 s while shown, none when hidden). The map now draws each AI source connected to what it reaches, with active reach solid and inactive reach dashed, and list changes show added or removed chips. It was checked in offscreen light captures at 1060 and 840 points; dark mode was later checked on screen (see VALIDATION.md). Advanced Overview's memory is now a memory map: the AI helpers' share of this Mac as a bar zoomed into the helpers that make it up, merged copies (three `TGOnDeviceInferenceProviderService` copies held 283 MB of 541 MB on the owner's Mac on 2026-10-17), and insight lines. Memory in use comes from `host_statistics64` (app, wired, and compressed pages). That approximates Activity Monitor's Memory Used by inference from the formula, not by comparison with Activity Monitor; `top` reported a higher figure (22 GB against 18.6 GB) because it counts cached pages.

### AI-settings map — build 12 (merged in PR #6; not yet released)

[docs/designs/ai-settings-map.md](designs/ai-settings-map.md) is the reviewed plan; [docs/designs/ai-settings-coverage.md](designs/ai-settings-coverage.md) is the owner-approved coverage table (2026-10-23). Implemented so far, with unit tests:
- **Core:** reader IDs, fail-closed readers, `AppDataFile`, baseline v2 with v1 loading, new readers (Dictation, Improve Siri & Dictation, asset-folder count, download-server override, RemoveMacAI marker), seven Needs checking rows kept out of the baseline, summary buckets, Unknown transition wording, the notification body, `ExposureAlertGate`, asset-folder sizes with staleness, panes and sources per reader, and `verifiedVersions`.
- **App:** one review-pending predicate; notification clicks routed through a pending request; the Privacy settings map, asset-folder block, Overview count line, version notices, enrollment state, and profile wording.

Remaining before build 12 ships:
- Packaged-app checks of the new Privacy and Overview layouts (VoiceOver, keyboard, the running app's window), recorded in VALIDATION.md (T12). On-screen harness captures of both views on 2026-10-23 (light at 840 and 1060 points, dark at 1060) found one misaligned profile row, since fixed; the packaged app itself hasn't been checked.
- Checking each pane path on screen, and each link that could be verified (T4).
- The Siri AI enabled candidate (`com.apple.siri.generativeassistantsettings` `isEnabled`), which ships only after the owner flips the toggle and the value follows it.
- Loading the owner's real baseline by hand before notarizing; a copy loaded cleanly on 2026-10-23 with no false changes.
- `make-dmg.sh` (E7, release gate).

Follow-ups from the [RemoveMacAI](https://github.com/omlahore/RemoveMacAI) comparison (read-only). Both are implemented in build 12 (above):

- **AI models on disk.** An approximate reading from `/System/Library/AssetsV2/com_apple_MobileAsset_UAF_*` folders (28 present on the owner's Mac). Needs a spike on how to size them without the private UnifiedAssetFramework, whose reset call deletes models and must not be used.
- **Third-party AI-blocking profiles.** Say when RemoveMacAI or pared has a profile in force (forced marker `io.github.omlahore.removemacai`, forced `com.apple.MobileAsset` download-server overrides), so the map and those tools do not silently contradict each other. Both signals are undocumented.

The comparison itself: RemoveMacAI changes settings broadly through an unsigned configuration profile, `defaults`-style writes, and admin shell commands, and deletes models through a private framework. AI Switch observes, explains, and makes one recorded, restorable change (Siri), restoring only when the current value still equals what it applied.

Deferred by the 2026-10-18 CEO review (not scheduled):

- **Exposure report export.** A one-click Markdown or PDF export of the settings map for an IT admin or a client. Build it from `previewExport()` without process details. Every caveat and every Unknown must carry over. It depends on the row model in builds 12–13. *Built for 0.8.0 (section 10).*
- **Profile metadata (name, organization, install date).** This would show which profile set each restriction. It is blocked because, as a normal user, `/var/db/ConfigurationProfiles/Store` returns "Operation not permitted" and `profiles list` shows only user profiles. Recheck at each minor macOS release. Never read it with elevation. *Superseded by the 2026-11-29 decision, item 2: a one-shot, user-started administrator read, kept in memory only; built for 0.8.0 (section 10).*

### Interface audit follow-up — 2026-10-26

All four technical audit findings are implemented (now on `main`): truthful diagnostic export disclosure, shared workspace/Settings action feedback, availability-aware memory summaries, and state-specific disabled prerequisites. The two XCTest bundles passed 100 cases (one skipped, zero failures); release packaging and ad-hoc signature verification passed. Light/dark fixture renders were inspected, but packaged native inspection timed out and keyboard/VoiceOver/menu checks remain open. See `INTERFACE_AUDIT_2026-10-26.md` and the current entry in `VALIDATION.md`. No broader design critique or release-gate completion is claimed.

The subsequent native pass used a separately identified review copy after finding that the existing development process predated today's rebuild. All five sections, Settings, export/Escape, Discover search focus/empty recovery, and the measured-memory map were inspected in read-only states. A residual download/import instruction now respects `canAct`. The original session was preserved. Full keyboard/VoiceOver, minimum-size/appearance/menu, and writable-session checks remain open; the native pass does not close those gates or add a whole-interface score.

### Main workspace refinement — 2026-10-27

Standard Privacy now explains source-to-feature/data relationships visually, with plain pane purposes and native disclosures for full evidence and additional settings. Advanced keeps all panes/readings open. Pane actions lead, list values stack, repeated caveats remain accessible, app warnings are distinguished from OS readings, and Unknown reach stays Unknown in speech. Initial baseline creation also waits for recovery startup to avoid a false storage warning. The final 106-case suite passed (one skipped, zero failures); packaging/signature verification and a current native walkthrough of all five sections passed for the inspected states. Full keyboard/VoiceOver and broader appearance/runtime qualification remain open. See the main-workspace entries in `VALIDATION.md` and `INTERFACE_AUDIT_2026-10-26.md`; independent scored critique is pending its explicit reviewer choice. The installed app was left unchanged. This work was later committed and merged in PR #6.


### Independent critique repair follow-up — 2026-10-27

The independent workspace critique is complete at a historical pre-repair score of 26/40. Its five priorities are implemented: precise configuration/evidence labels, named Standard checks, urgent next actions before the map, Apple Intelligence scope guidance, and focused capability navigation with return/reset behavior. The final 109-test suite completed with one skip and no failures; release packaging/signature verification passed. Fourteen light/dark fixture configurations support the repair review. After an initial aborted inspector attempt and a slow recovered launch, native screenshot/AX checks confirmed Standard topic guidance and return, Siri app-learning focus, Discover process-list focus and return, and perspective reset. All five priorities are addressed; the storage close helper returned exit 2, so snapshot closure is unconfirmed. Full keyboard/VoiceOver and broader qualification remain open. See the current repair entry in VALIDATION.md. This supersedes the preceding pending-reviewer note. The installed copy was left unchanged. This work was later committed and merged in PR #6.


### Keyboard and accessibility hardening — 2026-10-28

Implemented Command-[ for focused Back navigation, a VoiceOver heading-focus request keyed to section/task/perspective, explicit export-sheet Escape/Return/accessibility-escape actions, and scope-complete source speech without doubled sentence boundaries. The final 110-test suite passed with one skip and zero failures; release packaging and signature verification also passed. Native computer use is currently unavailable (`native pipe startup failed`), so actual traversal, focus rings, spoken output, modal return focus, and the earlier menu keyboard issue remain open. See VALIDATION.md for the exact source/test evidence and interactive checklist. This is a source-level hardening result, not completed accessibility qualification.

### Second design review and eng re-review — 2026-11-03

Implemented on `build-12-settings-map` and merged in PR #6:
- **From the 2026-11-01 eng review:**
  - Change sets and the Apple Intelligence warning are tried once per set or macOS version, and the warning's overlap is filtered by reader (`ExposureAlertGate.changesToPost`).
  - The download-server reading is Unknown when folders can't be listed.
  - Boolean preferences accept only exact 0 or 1.
  - Every disabled control uses `disabled(because:)`.
- **From the second design review (D3–D17) and the eng re-review (D18, D19):** the Standard Overview count line, one reading per row in Privacy, Device Management promotion, pane-link labels, profile provenance, shared change tags, blocking reasons printed once per surface, the History recovery reasons, Back to origin, the focused subtitle, and sidebar re-selection. See the "Second design review" section of `docs/designs/ai-settings-map.md`.
- **Tests:** 53 + 63 XCTest cases passed (one skip, zero failures), and `./build.sh --no-install` packaged and verified the app. Isolated test mode no longer reads notification permission before posting a change notification.

Open gates:
- Packaged-app check that an enabled `disabled(because:)` control shows no tooltip and VoiceOver reads no hint (eng T4, VALIDATION.md).
- VoiceOver and keyboard pass at 840 × 610: ⌘[ Back, sidebar arrow keys with the new tap gesture, Open Settings… while recovery storage can't be written, and the profile provenance caption (design T9).

### Build 12 code review follow-up — 2026-11-04

A high-effort code review of PR #6 (diff `8ea7481...a340803`) reported 10 unverified findings. Each was checked against the code before any change:
- **Fixed:**
  - The build 11 notification signature is saved into the alert gate before the legacy key is removed.
  - The menu bar icon wires workspace opening at launch, so a notification click opens a window even if none has appeared yet.
  - A forced RemoveMacAI marker that isn't a Boolean reads Unknown.
  - Privacy's "None" profile rows carry Changed tags.
  - What changed keeps its lead for the whole Overview visit.
  - Changes and uncompared readers are computed once per reading or review, and the MobileAsset domain is synchronized once per refresh.
  - CLAUDE.md now describes the version 2 baseline fields.
- **Not changed:**
  - Download-override keys. The finding was a false positive: RemoveMacAI's `Catalog.swift` uses dotted asset types such as `com.apple.MobileAsset.UAF.FM.GenerativeModels`, which is what the underscore-to-dot mapping produces.
  - Carrying reader IDs on `ExposureChange`. Removed rows exist only as baseline labels, so the label mapping stays until a baseline format change.
  - Pane deep links for Notifications and Privacy & Security. Decision 2A requires verifying each pane on the running macOS first; that remains a manual gate.
- **Checked in the packaged app (2026-11-06, PR #8):** the notification-click and What changed placement fixes passed. A click before any window has appeared since launch, including `bc2e23b`, wasn't reached, and Privacy's "None" row Changed tags remain unverified. See the PR #7 entry in VALIDATION.md.

### Guided review — build 13 (implemented on `evidence-bound-technical-preview`, merged with `main` on 2026-11-09)

[docs/superpowers/specs/2026-10-30-evidence-bound-technical-preview-design.md](superpowers/specs/2026-10-30-evidence-bound-technical-preview-design.md) is the accepted design; [docs/superpowers/plans/2026-10-30-guided-review.md](superpowers/plans/2026-10-30-guided-review.md) is the task plan. Implemented with unit tests:

- **Core:** `ConfirmedSettings` (versioned answers per reader ID: value, answered date, and answer macOS build, bound to the owner UID) persisted through `AppDataFile` — atomic saves through a finalized temporary sibling, 0600 inside the 0700 journal directory, symlink/non-regular-file/UID/version rejection, and fail-closed decoding that never overwrites an untrusted file. `ConfirmedResolution` keeps an observed reading primary: observed equal needs no answer, observed different is a conflict, an unreadable current build applies nothing, and another build's answers are expired but stay on disk. Each manual-check reader carries a review instruction and answer labels (On/Off; Yes/No for App Access).
- **App:** answers load once with the first observation and settle even when the file fails. Confirm/withdraw mutate a copy, save off the main actor, and publish only after a successful save — never an operation record, never `busy`, so Stop, Unload, and Clear Conversation stay available. A failed save leaves published state and prior file bytes untouched; an unreadable file is replaced by the next successful answer and never merged. The ephemeral `GuidedReviewSession` is never persisted; Done for Now retains it for the app run and reopening resumes at the first unvisited, then first unresolved, step. The Privacy entry sits between the settings map and the asset folders; the sheet advances only after the answer's save publishes, focuses its step heading for VoiceOver, closes on Escape, never answers on Return, and keeps its step when a settings pane opens. Confirmed provenance and conflict captions join the settings-map rows, the summary buckets, and the review-topic counts, with observed readings primary throughout. The diagnostic export preview includes saved answers (reader ID, value, answered date, answer build) without the storage UID, prompts, paths, or detailed errors, and its disclosure says so.

Evidence: the two XCTest bundles pass 146 cases (one opt-in skip, zero failures). Remaining before build 13 ships: packaged-app checks of the guided review — VoiceOver speech and focus order, full keyboard traversal, minimum size, appearance variants, Reduce Motion, and real pane wording — supervised by [docs/superpowers/plans/2026-10-30-preview-qualification.md](superpowers/plans/2026-10-30-preview-qualification.md); the build-12 gates above (pane paths on screen, the Siri AI enabled candidate, `make-dmg.sh`) also remain. Version/build and launch-floor metadata belong to [docs/superpowers/plans/2026-10-30-release-support-and-dmg.md](superpowers/plans/2026-10-30-release-support-and-dmg.md), not this effort.

### Queued Refresh fix — 2026-11-22

Found by the 2026-11-21 eng review of the routing and harness-accounts specs (their D20). A ⌘R or toolbar Refresh pressed while an automatic refresh was running set only `refreshQueued`; the follow-up went through `refreshIfNeeded()`, which skips when the snapshot is under 4 s old, so the request and its helper-memory sample were dropped. `AppModel.refresh(userInitiated:)` now keeps such a request as `userRefreshQueued` and runs the follow-up as user-initiated; automatic follow-ups are unchanged. Test: `WorkspacePresentationTests.testRefreshRequestedDuringAutomaticRefreshRunsAsUserInitiated` (two presses during one refresh make exactly one follow-up; it failed before the fix). Not yet checked in the running app.

### Local-inference routing — built 2026-11-22

[docs/superpowers/specs/2026-11-21-local-inference-routing-design.md](superpowers/specs/2026-11-21-local-inference-routing-design.md) is the design. It picks up the "local-inference routing" item that the 2026-11-09 harness decision left for later; the owner accepted it and asked for it to be built on 2026-11-22 (DECISIONS.md).

- **Built (2026-11-22):** `Harness/BoundedFile.swift`, `Harness/Routing.swift` (`RoutingSnapshot.read` with the route reader, `LibprocSocketSource`, server scan with the parent-PID rule and separate address families, Ollama model reader with the 500-manifest cap and strict digests), catalogue `publisher`, `routeSettings` (Claude Code's managed and user settings, `env.ANTHROPIC_BASE_URL`) and `localServers` (Ollama) with path validation; in the app, the per-tool endpoint reading with its sentence, visible "not verified" caption, blind-spot caption and "Point at a local server…" guidance, the Local model servers block with Check Again, the cloud-models focus task, "Readings checked" captions, ⌘R/toolbar `userRefresh()`, occlusion-triggered reads, D17 single-flight reads, D18 caption, export categories and three capabilities. Sources in `THIRD_PARTY_FACTS.md`; the loaded-model runner probe (T5) in `VALIDATION.md` (runner is a `llama-server` child, not name-matched). Tests: `RoutingTests` (26) and `HarnessReadingsTests`. Checked in the packaged app on the owner's Mac: Claude Code "none set", Ollama 11434 "This Mac only", `kimi-k2.6:cloud` listed. Uncatalogued tools show no endpoint line (a line under each repeated "not read" for 12 tools). T6 (2026-11-22, for build 15): the skills baseline now reads each text and settings file through `BoundedFile` (one `O_NOFOLLOW` open, `fstat` regular-file check, capped read) instead of a stat followed by a separate read; tests for FIFOs and an oversize settings file. Not done: VoiceOver and largest-text passes.

- **R1, observation (amended by the 2026-11-21 eng review, D1 to D16 in the spec):** one `RoutingSnapshot.read` in `Harness/Routing.swift`; Claude Code's route setting only (Codex waits for a sourced layout); readings shown as "Set in *file*" with blind-spot caveats; a "not running" row; every listening socket kept except runner children by `pbi_ppid`; Ollama cloud-forwarded models labelled as a folder reading; descriptor-bounded reads; snapshot at harness check, Check Now and view appearance, with a visible age. Shown in Harnesses and Local AI only; Privacy rows deferred. Readings stay ephemeral; the export carries categories only.
- **R2, guidance:** per-harness copyable text for pointing at a local server and back, with sources; Ollama's own `ollama launch` noted as Ollama's feature.
- **R3, control:** not proposed. The spec compares a one-run launch, settings edits, and serving from `NativeRuntime` (4096-token KV, no tool calling today) for a later decision.

- **Design review (2026-11-21, DR3 to DR13 in the spec):** "Endpoint in settings" replaces "Requests go to", with a plain sentence and a visible "Actual request destination not verified"; the reading sits once per tool above the copy rows; Local AI gets a "Local model servers" block with a servers-only Check Again (no integrity check, no network), and cloud-forwarding model files in their own subsection not linked to a server; one "Readings checked" caption per section; a states table; VoiceOver and long-value rules. The re-run (DR14 to DR18) added the Back-link route to the model files, a "Checking…" state, ⌘R re-reading the snapshot when either view is on screen, and narrow-width wrapping.

- **Eng re-run (2026-11-21, D17 to D20 in the spec):** snapshot reads run off the main actor, one at a time per kind, applying only newer results (D17); Harnesses' "Readings checked" shows the older of the routing and accounts times (D18); ⌘R starts its snapshot read before the refresh guard; per-tool summaries render before the first check and for tools with no copy found; the model-files link gets its own focus case and render branch; ⌘R and the toolbar Refresh share one entry point; a window coming back on screen requests a read, never in isolated test models; a remote host reads "Points at *host*." with no claim about whose service it is (D21, from the outside voice). The design re-check (2026-11-22) refined that sentence to "Requests may leave this Mac." (DR19).
- **Separate fix found by the re-run (D20, not post-preview):** a ⌘R pressed during an automatic refresh is dropped today (`AppModel.swift:613`, `:641`), and with it the helper-memory sample its caption promises. Fix: remember the user-initiated request and run the follow-up as user-initiated. Task T7 in the routing spec. **Merged 2026-11-22 in [PR #29](https://github.com/habitusnet/ai-tweak-switch/pull/29)**; see "Queued Refresh fix" above.

Open gates: the owner gates in the spec (acceptance, R3, the loaded-model runner probe, sourced keys), and the "Local-inference routing" row in section 7. Eng review tasks T1 to T7 are listed in the spec.

### Harness accounts — built 2026-11-22

[docs/superpowers/specs/2026-11-21-harness-accounts-design.md](superpowers/specs/2026-11-21-harness-accounts-design.md) is the design. It picks up the "quota reading" item the 2026-11-09 harness decision left for later, limited to what each harness caches outside its credential files; accepted and built 2026-11-22.

- **Built (2026-11-22):** `Harness/Accounts.swift` (`AccountSnapshot.read`: three independently shape-checked groups, two-format dates, millisecond units with the 2000-2100 check, allowlisted strings, cache comparison without retaining identifiers, one retry after 200 ms, 8 MB cap), Claude Code's `accountState` and Codex's `planInCredentialFile` in the catalogue; in the app, usage lines with "(meaning not confirmed)", reset and unknown-fetch wording in the D22 order, the differing-caches warning, "Plan and account details", the minute redraw, export states and the `harness.accounts` capability (`harness.accounts.refresh` absent per D19). Tests: `AccountTests` (27) and `HarnessReadingsTests`. Checked in the packaged app: both windows read "Window reset since Claude Code fetched this (was N%)". Owner gates 2, 4 and 7 stay open. Eng-reviewed 2026-11-21 (decisions D1 to D13 in the spec): shared `Harness/BoundedFile.swift` with a nonblocking open; two-format date parsing and stated millisecond units; per-group shape checks instead of a version gate; allowlisted plan strings only; a cache-match reading that never claims the active account; clock-derived Stale; an owner-run cache lifecycle check before implementation.

- **A1, observation:** an `accountState` catalogue entry per harness and one `AccountSnapshot.read`; for Claude Code, plan, billing, rate-limit tiers, subscription date and extra-usage flag from `oauthAccount`, and five-hour and seven-day usage with reset times from `cachedUsageUtilization` in `~/.claude.json`; an account-match check so a cache from a previous account never reads as current; freshness (fetched, Stale, Unknown) shown beside AI Switch's own check time. Codex reads Unknown (its plan is believed to sit in its credential file). Shown in Harnesses only; ephemeral; the export carries presence and freshness states only.
- **A2, guidance:** how to make each harness refresh its own cache.
- **A3, live usage:** not proposed; it needs the user's credential.

- **Design review (2026-11-21, DR3 to DR13 in the spec):** a per-tool summary above the copy rows with one visible usage line per window ("42% used · resets Sat 15:30 · fetched by Claude Code 2 h ago"; "used" only after the cache lifecycle check) and a "Plan and account details" disclosure; "Window reset since… (was N%)" in place of Stale; "May be from another sign-in" with an orange warning only when the caches differ; a states table; VoiceOver and long-value rules. The re-run (DR14 to DR18) added "N% · fetch time unknown", a "Checking…" state, ⌘R re-reading the snapshot, and narrow-width wrapping.
- **Eng re-run (2026-11-21):** the shared answers D17 and D18 apply (see the routing entry); "Refresh a harness's usage" is listed only once A2 has sourced text, and left out with A2 if the cache lifecycle check finds no refreshing action (D19); the shared fetch time is not part of a usage window's shape, and a passed reset outranks "fetch time unknown", with the differing-caches warning alongside either (D22). The design re-check (2026-11-22) puts that warning on one line per tool under the usage lines, replacing the "May be from another sign-in" caption (DR20).

Open gates: the owner gates in the spec, and the "Harness accounts" row in section 7.

### Harness impact, phase 1 — built 2026-11-23

[docs/superpowers/specs/2026-11-23-harness-impact-design.md](superpowers/specs/2026-11-23-harness-impact-design.md) is the design.

- **Built:** `Harness/HarnessImpact.swift` (`ItemImpact`: reach, loading, power, estimated weight, origin, change, findings; computed once per check by `HarnessService` and kept in memory only), `Harness/HarnessImpactPresentation.swift` (`ImpactChip`, headline, sort keys, `ImpactSort`, `ImpactSummary`), per-item first-seen and last-changed dates (`BaselineStore.pairMoves` shared with baseline save and `changedFrom`), MCP server keys on `FlowEntry`. App: chips and a headline in the map and detail panel, impact columns and a flattening sort in the List, a summary line per agent in Harnesses with a "Skills & agents" link, and a "Coding agents" block on Advanced Overview.
- **Decisions:** weight follows the Claude Code skills documentation (sources in `docs/THIRD_PARTY_FACTS.md`, "Loaded into context"); multi-line descriptions, hooks, MCP servers and other agents' items read Unknown. Power is structural and counts a turned-off server or a hook in a place that doesn't run. `ItemImpact` never enters `harness-report.json`; no persisted format changed.
- **Not seen:** publisher signature files, because the baseline capture reads text files only. No signature chip exists.
- **Open:** phases 2 and 3 of the impact design; the packaged-app checks listed in `docs/VALIDATION.md` (light and dark, 840 and 1060 points wide, keyboard and VoiceOver on the List sort and chips, the copies "Skills & agents" link, Overview in Advanced against Standard).

### Harness flow map, File menu and About — built 2026-11-23 (build 17)

[docs/superpowers/specs/2026-11-23-harness-flow-map-design.md](superpowers/specs/2026-11-23-harness-flow-map-design.md) is the design.

- **Built (2026-11-23):** `Harness/InstalledPlugins.swift` (marketplace, plugin and installed version per plugin item), `Harness/PluginEnablement.swift` (`enabledPlugins` booleans only), `Harness/HarnessActivation.swift` (when each item or hook/MCP entry acts, from captured text only), `Harness/HarnessFlow.swift` (the pure graph, filters, folds, paths), instruction files as `.instructions` baseline items kept out of `harness-report.json`, version moves paired as one change with their earlier copy kept for Show changes, `HarnessFlowView.swift` and `HarnessFlowDetail.swift` (Copies | Skills & agents switch, map, panel, List), a File menu, and `AboutPanel.swift`. Build number 17; the version stays 0.7.0.
- **Departures from the spec, as built:**
  - Codex skills read "When you or the model call it", or "When you call it" when implicit use is off (`agents/openai.yaml`), not "When the model picks it". Sources and the full rule table are in `docs/THIRD_PARTY_FACTS.md`, "When harness items act".
  - Places the documentation doesn't cover read Unknown (hooks or MCP servers in `~/.claude.json` or `~/.claude/settings.json`; opencode agents not set to `mode: subagent`).
  - `.instructions` items are excluded from the same-name rule; the duplicate rule is unchanged.
  - Overview's line is unchanged and counts changed items only. The Skills & agents segment count also counts new and removed items (a moved item counts once).
  - The spec's single `HarnessFlowView.swift` became two files, `HarnessFlowView.swift` and `HarnessFlowDetail.swift`.
- **Known limits:**
  - A symlinked `~/.claude/settings.json` or `~/.claude/plugins/installed_plugins.json` is not followed (the new reads go through `BoundedFile`, which opens with `O_NOFOLLOW`): plugin enablement then reads Unknown, and plugin items fall back to the most recently modified cached version folder with their version unknown.
  - A reviewed baseline written by build 16 has no plugin origins. Plugin updates ("*from* → *to*") are paired only after the next Mark as Reviewed writes origins into it.
- **Open gates:** packaged-app checks (menu bar order with File between the app menu and Edit, File item states and disabled reasons, About panel and Licences link, both Harnesses panes at 1060 and 840 in light and dark, keyboard traversal of nodes and List, VoiceOver). Until they run, the File and About menu placement is unverified; the fallbacks named in the spec (`.saveItem`, then AppKit menu insertion) are not implemented.

## 10. Release 0.8.0 — integrated 2026-11-29

Scope: `DECISIONS.md`, 2026-11-29 (everything post-preview and deferred except older-macOS and Intel support, which stays out). Seven feature branches were built in parallel from `bccd5f9` and merged into `next/0.8`, with the version set to 0.8.0 build 21 in `build.sh`. Evidence at integration: `swift test` passed both bundles (AISwitchTests 221 tests, 2 skipped; AISwitchCoreTests 459 tests, 3 skipped; no failures), the credential-free script tests (`make-appcast-test.sh`, `build-updater-test.sh`, `make-cask-test.sh`, `cask-audit-test.sh`) passed, and `./build.sh --no-install` packaged and verified an ad-hoc app without an update key. Nothing below has been checked in the packaged app on screen. Release evidence (signing, notarization, smoke, feed signatures) is in `docs/VALIDATION.md`. "Built" means implemented with unit tests, not qualified.

| Decision item | Status | Open gates |
| --- | --- | --- |
| (1) Built-in updater, Sparkle 2.9.3 ([spec](superpowers/specs/2026-11-29-sparkle-updater.md)) | Built. Consent in Settings › Updates before Sparkle starts; automatic checks off by default; `SUAllowsAutomaticUpdates`, `SUAutomaticallyUpdate`, `SUEnableAutomaticChecks`, `SUEnableSystemProfiling` false; signed feed (`SURequireSignedFeed`, `SUVerifyUpdateBeforeExtraction`); install postponed by `AppModel.updateInstallBlocker` and resumed only by Install and Relaunch. `build.sh` embeds and signs `Sparkle.framework` inside out and refuses a Developer ID build without `SPARKLE_PUBLIC_ED_KEY`; `scripts/make-appcast.sh` writes `site/appcast.xml` (never unsigned: `--ed-signature` refuses that file); the cask was `auto_updates true` at release and has had no `auto_updates` since 2026-11-30, because consent starts unanswered (tap updated 2026-11-30) | Owner: generate the EdDSA key pair (`generate_keys`, private key in the Keychain) and supply `SPARKLE_PUBLIC_ED_KEY`; first signed appcast (`make-appcast.sh --sign-update`, then `sign_update --verify`). Not observed: Developer ID signing order of Sparkle's nested code against sparkle-project.org and notarization of it; the packaged app loading the framework; an N → N+1 update of a notarized, Safari-downloaded build on a clean account, including Keep Open in the quit confirmation; that Info.plist plus the delegate suppress Sparkle's second-launch prompt on macOS 27; whether Check for Updates… shows in the app menu of this menu-bar app; `minimumSystemVersion` 27.0 against a real feed. Privacy page and download page text about update checks (what is sent rests on Sparkle's defaults, not an observed request). `Sparkle.framework` ships universal as distributed; this is not an Intel claim |
| (2) Admin quit and profile names ([spec](superpowers/specs/2026-11-29-admin-quit-and-profile-names.md)) | Built, admin quit switched off. `AdminCommand` has two fixed templates run through `OsascriptAdminAuthorizer` (60 s timeout; a PID that isn't positive is refused before `osascript` launches); `AdminReclaimer.quit` needs both allowlists, a system account and a fresh identity/name check, with a `helpers.adminQuit` record begun first. `ConfigurationProfiles.parse` keeps listed fields only; profile data never reaches the journal, baseline or export | Gate 1: `Catalog.adminReclaimable` is empty; candidates TGOnDeviceInferenceProviderService and GenerativeExperiencesSafetyInferenceProvider (owned by `_modelmanagerd` on 27.2.1) each need one `sudo kill -TERM` on the owner's Mac, a restart check and a Writing Tools check, recorded in `VALIDATION.md`, before being added (with the test that expects an empty list). Gate 2: the `profiles` XML field names and install-date format come from administrator scripts; check against real output with a test profile. Gate 3: whether macOS 27's dialog shows AI Switch's prompt text. Gate 4: cancel detection via AppleScript -128. Known limits: a PID reused during the prompt would receive the signal (recorded as needs review afterwards); quitting AI Switch during a prompt (an action or a profile-name read) waits up to 60 s; `-all` also reads other accounts' user profiles (names dropped) — owner to confirm that scope |
| (3) More macOS settings ([spec](superpowers/specs/2026-11-29-more-macos-settings.md)) | Built: one read-only reader, `privacyRestrictions` (`allowDictation`, `forceOnDeviceOnlyDictation`, `allowSiriServerLogging`, `allowDiagnosticSubmission`, `allowSpotlightInternetResults`), forced values only, Unknown on a non-Boolean. Older baselines leave it uncompared until the next review. No new writable control | Cite each key in Apple's published device-management schema (supported on macOS, not deprecated) and drop any that isn't; the only evidence so far is the key strings in macOS 27.2.1's RestrictionsPlugin. Owner test-profile check of each key; effect of each restriction on macOS 27; `verifiedVersions` coverage. Still not built for lack of evidence: Siri AI enabled (owner toggle check), Siri Suggestions in Spotlight, Share Mac Analytics, declarative Intelligence settings, further pane deep links |
| (4) Several actions together ([spec](superpowers/specs/2026-11-29-multi-action-plan.md)) | Built: `ActionPlan`/`PlanRunner` (dependency order, preflight re-run and compared with the review, stop at first block/failure/Stop/unwritable history, reverse-order restore). Adapters: Siri, same-user reclaim, and, added at integration, `AdminQuitStep` and `RouteEditStep` (one endpoint per tool). Entry points: Overview's reclamation block and History | Order (Siri → endpoints → same-user termination → administrator quit) is a sequencing choice for the owner to confirm. No entry in Standard Overview or the menu bar. Packaged sheet check in light/dark, VoiceOver and keyboard |
| (5) Exposure report export ([spec](superpowers/specs/2026-11-29-exposure-report-export.md)) | Built: `ExposureReport` blocks rendered to Markdown and, with Core Text, to PDF; preview sheet, save panel with a Format pop-up (PDF default), File menu item. No operation record; nothing uploaded | Owner visual check of saved PDF and Markdown (long lists, page breaks); paper-size rule (Letter for US and a few regions, A4 elsewhere) is a convention; `.md` type recognition in Finder; VoiceOver/keyboard over the sheet, menu item and save panel; save panel and format switch untested by automation |
| (6) Apps: integrations and oversight ([spec](superpowers/specs/2026-11-29-apps-integrations-oversight.md)) | Built as a third Harnesses pane (Copies, Skills & agents, Apps). Oversight per agent, off by default (`harnessOversight` preference), watches only catalogued `accountState`/`routeSettings` paths with `O_EVTONLY` kqueue, at most 16 files, debounced; a baseline-source change also runs the harness check at most once per 15 minutes. Copied commands only with an https source; only `ollama launch claude` is shown | Sources for `/usage`, `ollama launch codex`, `ollama launch opencode` (hidden until recorded in `THIRD_PARTY_FACTS.md`); what `ollama launch claude` changes on disk; idle-CPU cost against the under-1% target; re-arming after real Claude Code atomic writes and how often it rewrites `~/.claude.json`; packaged layout, VoiceOver ("Copied" announcement), keyboard, light/dark; no agent icons by choice |
| (7) Routing control R3 ([spec](superpowers/specs/2026-11-29-routing-control-and-servers.md)) | Built for Claude Code's `env.ANTHROPIC_BASE_URL` in `~/.claude/settings.json`: `harness.route` record before the write, byte-level edit of that key, whole-document comparison, inode/bytes check before rename, readback; Restore Original only while the key holds what AI Switch wrote; records stay restorable across launches | Owner end-to-end check on a backed-up `settings.json` (use, restore, byte compare, and the conflict path). Not verified: Claude Code against Ollama or LM Studio, and whether a running session re-reads the file. Overview's next step and the quit confirmation count only Siri recovery records; decide whether route edits count. Extended attributes and ACLs are not carried over by the rename. Tracked (eng review 2026-11-29, D32): route targets collapse 127.x loopback addresses and write `127.0.0.1` or `localhost`; carry the bound address and family and re-check them before writing (start at `Routing.swift` around the loopback classification and `RouteEdit.swift` `RouteTarget.targets`). Tracked (D34): a route edit copies the permission bits but not the file's group; copy the group or refuse when it differs (start at `RouteEditor.replace`) |
| (8) LM Studio and `mlx_lm.server` | Built as `documentationOnly` servers (LM Studio port 1234, OpenAI and Anthropic APIs; `mlx_lm.server` port 8080, OpenAI, no process names) | Re-read and date the cited pages in `THIRD_PARTY_FACTS.md` (cited from memory, offline); confirm which LM Studio process holds the socket and its Anthropic endpoint before clearing `documentationOnly` or keeping it as a Claude Code target |

Release gates for 0.8.0 beyond the table: `CHANGELOG.md` and `VALIDATION.md` entries for build 21, the Privacy and download page text about update checks, Developer ID signing and notarization, and the DMG/appcast/cask release run in `docs/RELEASING.md`.
