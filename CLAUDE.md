# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

AI Switch is a native macOS (SwiftUI, Apple silicon) workbench for observing Siri / Apple Intelligence background activity, making recorded and recoverable preference changes, and running local MLX text inference. It is an owner alpha (version in `build.sh` Info.plist). `AGENTS.md` is intentionally kept unchanged (its SHA-256 is recorded in `VALIDATION.md`; don't edit it). It predates the MLX/workload work, so its "Swift tools 5.10", single-test-file, `build.sh` stops-the-app, and administrator-command notes are stale; this file is current. Its style and system-boundary rules still apply.

## Commands

Requires Swift 6.3+ (being qualified on Xcode 27 / Swift 6.4) and the Metal toolchain (`xcodebuild -downloadComponent MetalToolchain` if `xcrun metal` is missing).

- `swift build` / `swift test` — development build and full XCTest run (both test targets).
- `swift test --filter SafetyTests.testReclamationRejectsStaleAndUncataloguedTargetsWithoutSignalling` — single test. Suites: `CoreTests`, `SafetyTests`, `HardeningTests` (AISwitchCoreTests); `AppModelTests`, `WorkloadTests` (AISwitchTests).
- `./build.sh --no-install` — release build via `--build-system swiftbuild` (needed so MLX Metal resources compile), packages `build/AI Switch.app`, copies resource bundles/licenses, ad-hoc signs, verifies. Refuses to package if `default.metallib` is missing.
- `./build.sh` — same, then installs to `~/Applications`; refuses while AISwitch is running (quit it first rather than killing it).
- `./scripts/smoke.sh [--quality] [--download]` — opt-in real-model lifecycle check (prepare/load/generate/clear/cancel/unload/reload) using the `AISwitchSmoke` executable and models under `.build/smoke-models`. Needs `./build.sh --no-install` first. `--download` fetches ~148 MB (~880 MB with `--quality`).
- `SIGNING_IDENTITY=… ./build.sh --no-install` and `NOTARY_PROFILE=… ./scripts/notarize.sh` — Developer ID signing / notarization (release gates only).

No linter, formatter, or CI is configured. `CoreTests.testSnapshotSeesLiveCataloguedProcesses` probes live processes and may skip.

## Architecture

Targets (see `Package.swift`):

- **AISwitchCore** — platform logic with no UI: `Catalog` (process-name sets and the `reclaimable` allowlist), `ProcessProbe` (libproc enumeration, footprint via `proc_pid_rusage` with `top` fallback for system-owned processes, `ProcessIdentity` = UID + start time, SIGTERM reclaim), `SystemSettings`/`Guard` (CFPreferences reads; Siri write via `/usr/bin/defaults` + readback), `CommandRunner` (the only subprocess path: bounded output, timeout, never call on the main actor), `OperationJournal`/`JournalService` (durable recovery records), `ModelLibrary` (pinned catalog in `Resources/Models.json`, download with hash verification, import validation, ownership receipts), `WorkloadAssertion` (IOKit idle-sleep assertion), `Capabilities` (the user-facing capability catalog, each labeled Observation / Control / Guidance).
- **AISwitchInference** — `InferenceRuntime` actor protocol and `NativeRuntime` (mlx-swift-lm). One model/session at a time; streams `InferenceEvent.text` / `.metrics`. Tests inject a fake runtime through this protocol.
- **AISwitch** — SwiftUI app. `AISwitchApp` declares a `Window` (six `WorkspaceSection`s), `Settings`, and a `MenuBarExtra`, all sharing one `@MainActor AppModel`. `AppModel` owns all UI state and orchestrates every action; `WorkloadSession.swift` holds run/comparison/preset value types. `AppModel.init` takes injectable runtime, journal directory, `UserDefaults`, and `automaticMonitoring: false` for tests.
- **AISwitchSmoke** — CLI used only by `scripts/smoke.sh`; never touches system preferences or the user's journal.

### Mutation and recovery flow

Every system-changing action in `AppModel` follows the same shape: guard on `canAct` → build an `OperationRecord` → `begin(record)` persists durable intent through `JournalService` (a serial actor) **before** the mutation → do the work in `Task.detached` with fresh re-checks (e.g. Siri value unchanged since preview, PID identity/name unchanged) → `finish(record, state:)` with a truthful outcome. Restoration uses `RestorationDecision.evaluate` and only restores when the current value still equals what the app applied.

Journal invariants: stored under `~/Library/Application Support/AI Switch/` (0700, symlinks rejected); `writer.lock` `flock` makes one process per user the mutation owner; version/UID mismatches and corrupt files fail closed without overwriting; a failed write sets `canWrite = false`, blocking new changes while still allowing Stop, Unload, and Clear Conversation (`canRelease`). Resolved records prune after 30 days; unresolved recovery records never prune. Prompts/transcripts must never reach the journal or diagnostic export.

## Rules that are easy to violate

- Apple Intelligence opt-in (`com.apple.CloudSubscriptionFeatures.optIn`) is read-only and undocumented; keep `nil` as "Unknown", never coerce to Off. Siri is the only writable preference.
- Reclamation is limited to `Catalog.reclaimable`, same-UID, SIGTERM, with fresh identity checks. No elevated/admin execution path exists (`adminKillCommand` is test-only). Never delete SIP-protected model assets or add a general shell executor.
- Preserve uncertainty everywhere: unavailable readings, Unknown permission states, "requested" vs. proven outcomes. UI copy deliberately avoids claiming functional or performance effects.
- Process names were catalogued on macOS 27.0.1; recheck after OS updates.
- Model imports are user-owned and never removed by app cleanup; only app-downloaded models with an ownership receipt are.

## Project documents

`DECISIONS.md` holds the accepted product decisions (they override `PRD.md` and other planning docs). `IMPLEMENTATION_PLAN.md` tracks implemented behavior and remaining gates; `VALIDATION.md`, `HARDENING.md`, `POLISH.md` record verification evidence; `DESIGN.md` is the native design system. Per `DECISIONS.md`, track implemented behavior and remaining gates in `IMPLEMENTATION_PLAN.md` rather than reopening accepted choices.
