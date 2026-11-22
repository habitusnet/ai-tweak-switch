# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

AI Switch is a native SwiftUI macOS workbench for observing Siri / Apple Intelligence background activity, making recorded and recoverable Siri preference changes, and running local MLX text inference. It is an owner alpha (version in `build.sh` Info.plist). Development and CI compile with a macOS 14 floor; packaged preview artifacts require macOS 27.0 or later on Apple silicon. Local inference requires Apple silicon and Metal; the runtime keeps monitoring available on other architectures, but broader hardware/OS support remains unqualified.

Read `AGENTS.md` for repository guidelines, coding style, testing, and system boundaries. Both files describe the current working-tree implementation; check `git status` before assuming it is all committed, and keep shared facts consistent. The AGENTS hash in earlier `docs/VALIDATION.md` entries identifies the version preserved during those runs, not a permanent prohibition on updating it.

## Commands

Requires Swift 6.3+ with Swift 5 language mode and the Metal toolchain (`xcodebuild -downloadComponent MetalToolchain` if `xcrun metal` is missing). `docs/VALIDATION.md` records qualification runs on Xcode 27 / Swift 6.4; this is not a claim of complete platform qualification.

- `swift build` / `swift test` — development targets and full XCTest run (both test targets).
- `swift test --filter SafetyTests.testReclamationRejectsStaleAndUncataloguedTargetsWithoutSignalling` — single test. Suites: `CoreTests`, `SafetyTests`, `HardeningTests`, `ExposureMapTests`, `ConfirmedSettingsTests` (AISwitchCoreTests); `AppModelTests`, `WorkloadTests`, `PerspectiveTests`, `PreferenceMigrationTests`, `GuidedReviewTests`, and the workspace suites in `WorkspaceLayoutTests.swift` (AISwitchTests).
- `./build.sh --no-install` — release build via `--build-system swiftbuild` (needed so MLX Metal resources compile), packages `build/AI Switch.app`, copies resource bundles/licenses, ad-hoc signs by default, verifies. Refuses to package if `default.metallib` is missing, the executable isn't arm64-only, or an expected third-party license/NOTICE file (including the reviewed vendored-license list for mlx-swift's `Source/Cmlx`) is missing. Copies `Icon/AppIcon.icns` as the app icon.
- `swift scripts/make-icon.swift` — regenerates `Icon/AppIcon.icns` from `Icon/AppIcon.svg` (commit both).
- `./build.sh` — same, then installs to `~/Applications`; refuses installation while AISwitch is running. Quit it before installing.
- `./scripts/smoke.sh [--quality] [--download]` — opt-in real-model lifecycle check (prepare/load/generate/clear/cancel/unload/reload) using the `AISwitchSmoke` executable and models under `.build/smoke-models`. Needs `./build.sh --no-install` first. `--download` fetches ~148 MB (~880 MB with `--quality`).
- `SIGNING_IDENTITY=… ./build.sh --no-install` and `NOTARY_PROFILE=… ./scripts/notarize.sh` — Developer ID signing / notarization (release gates only).
- `SIGNING_IDENTITY='Developer ID Application: …' NOTARY_PROFILE=… ./scripts/make-dmg.sh` — package the already stapled app as `build/AI Switch-<CFBundleShortVersionString>.dmg`, with an `/Applications` symlink, UDZO compression, timestamped signing, waited notarization, ticket stapling/validation, and a final SHA-256 (release gates only).

`make-dmg.sh` checks that the app exists, runs `xcrun stapler validate`, and checks both credentials in that order before any staging, `hdiutil`, signing, or network operation. Credential-free checks are:

```sh
bash -n scripts/make-dmg.sh
./scripts/make-dmg.sh --help                 # exit 0
./scripts/make-dmg.sh --bogus                # exit 2
env -u SIGNING_IDENTITY -u NOTARY_PROFILE ./scripts/make-dmg.sh  # exit 1: unstapled refusal
SIGNING_IDENTITY=x NOTARY_PROFILE=y ./scripts/make-dmg.sh        # same refusal, no staging/artifact/network
```

Use the existing ad-hoc package for both refusals and never sign a fixture for these checks. Credentialed execution remains behind the explicit owner-approval gates in `docs/superpowers/plans/2026-10-30-preview-qualification.md`.

No linter or formatter is configured. `.github/workflows/test.yml` runs `swift test` on pull requests (and manually) on GitHub's `xcode-27` runner; it does not package, sign, or run the model smoke check. Record user-facing changes in `CHANGELOG.md`. `CoreTests.testSnapshotSeesLiveCataloguedProcesses` probes live processes and may skip.

## Architecture

Targets (see `Package.swift`):

- **AISwitchCore** — platform logic with no UI: `Catalog` (process-name sets and the `reclaimable` allowlist), `ProcessProbe` (libproc enumeration, footprint via `proc_pid_rusage` with `top` fallback for system-owned processes (about 0.8 s of CPU per sample on macOS 27, so `AppModel` samples it only on demand: when Advanced comes on screen, when no sample exists, and on Refresh; periodic refreshes keep the last sample for the same PID and identity, with its own time), `ProcessIdentity` = UID + start time, SIGTERM reclaim), `SystemSettings`/`Guard` (CFPreferences reads; Siri write via `/usr/bin/defaults` + readback), `CommandRunner` (the only subprocess path: bounded output, timeout, never call on the main actor), `OperationJournal`/`JournalService` (durable recovery records), `ModelLibrary` (pinned catalog in `Resources/Models.json`, download with hash verification, import validation, ownership receipts), `WorkloadAssertion` (IOKit idle-sleep assertion), `Capabilities` (the user-facing capability catalog, each labeled Observation / Control / Guidance), `MemoryComposition` (helpers grouped by name with copy counts, and memory in use from `host_statistics64`), `ExposureMap` (read-only exposure readers grouped into map sections, configuration-profile restriction reads, the reviewed `ExposureBaseline`, and `ExposureChange` diffs), `ConfirmedSettings` (the user's answers for the settings AI Switch can't read, resolved against observations and the running macOS build), and `AppDataFile` (atomic, owner-only, fail-closed persistence shared by the baseline and the answers). `Harness/` holds the coding-agent checks: `HarnessCatalogue` (`Resources/Harnesses.json`), `HarnessCopyFinder`, `HarnessEvidence` (levels, fix steps), `HarnessRecords`, `BaselineCapture`/`BaselineStore`/`SettingsExtractor` (the redacted skills baseline), `BaselineFindings`, `HarnessReport` (the `docs/contracts/` formats), `OnlineVerifier` (opt-in), the `HarnessService` actor that runs one check, and the ephemeral readings: `BoundedFile` (the one bounded read for files AI Switch doesn't own), `Routing` (`RoutingSnapshot`: where each harness's settings point, local model servers from libproc socket state, Ollama cloud-forwarded models) and `Accounts` (`AccountSnapshot`: cached plan and usage from listed non-secret fields).
- **AISwitchInference** — `InferenceRuntime` actor protocol and `NativeRuntime` (mlx-swift-lm). One model/session at a time; streams `InferenceEvent.text` / `.metrics`. Tests inject a fake runtime through this protocol.
- **AISwitch** — SwiftUI app. `AISwitchApp` declares a `Window` (six `WorkspaceSection`s; the remembered `Perspective` shows Overview, Privacy, and History in Standard and all six in Advanced), `Settings`, and a `MenuBarExtra`, all sharing one `@MainActor AppModel`. `AppModel` owns shared application state and orchestrates system and inference actions; views also hold local UI state. `WorkloadSession.swift` holds run/comparison/preset value types. `AppModel.init` takes injectable runtime, journal directory, `UserDefaults`, and `automaticMonitoring: false` for tests.
- **AISwitchSmoke** — CLI packaged by `scripts/smoke.sh` for opt-in real-model lifecycle checks; never touches system preferences or the user's journal.

### Mutation and recovery flow

Siri changes, reclamation, model downloads/loads, and generation create an `OperationRecord` and await `begin(record)` through the serial `JournalService` actor **before** starting work, then record the outcome with `finish(record, state:)`. Availability guards block new work when busy or recovery storage is not writable. Blocking system calls run in `Task.detached` with fresh checks (e.g. Siri value unchanged since preview, PID identity/name unchanged); model work also uses asynchronous library/runtime APIs.

Restoration uses `RestorationDecision.evaluate`, writes only when the current value still equals what the app applied, and updates the existing record. Login registration, model removal, and app preference changes currently do not create operation records. Unload and Clear Conversation are resource-release paths without new operation records; do not describe every mutation as journaled.

Journal invariants: stored by default under `~/Library/Application Support/AI Switch/` (0700; journal-directory/file symlinks rejected); `writer.lock` uses `flock` to allow one writer per journal directory, coordinating app instances using the same user's default location. Version/UID mismatches and corrupt files fail closed without overwriting. A failed write sets `canWrite = false`, blocking new changes while keeping Stop available and allowing Unload and Clear Conversation through `canRelease` once active work settles and the app is not quitting. Resolved records older than 30 days are eligible for pruning; unresolved recovery records never prune. Prompts/transcripts must never reach the journal or diagnostic export.

The exposure baseline (`exposure-baseline.json`, 0600) sits next to the journal. It is app data, not an operation record: version 2 holds the reviewed labels and values, the reader IDs it compared, the owner UID, and the OS build (version 1, labels and values only, still loads), is written on first launch and on Mark as Reviewed only while `canWrite`, is never overwritten when unreadable until the user reviews again, and appears in the diagnostic preview. Renaming a map label needs an entry in `ExposureBaseline.renamedLabels`.

Confirmed answers (`confirmed-settings.json`, same `AppDataFile` protections) record value, answered date, and answer macOS build per reader ID. Confirm/withdraw creates no operation record and publishes only after a successful save; a failed save changes nothing, and an unreadable file is replaced by the next successful answer, never merged. An observed reading stays primary over any answer (a differing one is a conflict); answers apply only on the macOS build where they were given and stay on disk expired after an update. Guided-review session state is ephemeral and never persisted. The diagnostic preview includes saved answers without the storage UID; prompts, responses, paths, and detailed errors stay excluded.

## Rules that are easy to violate

- Exposure-map sources are read-only and mostly undocumented; an unreadable source stays Unknown. Profile blocks count only when a restriction key is forced to `false`. Do not adopt write or deletion paths from comparable tools (see `docs/EXPOSURE_MAP.md`).
- Apple Intelligence opt-in (`com.apple.CloudSubscriptionFeatures.optIn`) is read-only and undocumented; keep `nil` as "Unknown", never coerce to Off. Siri is the only writable OS preference exposed by `SystemSettings`; app preferences and login registration are separate controls.
- Reclamation is limited to `Catalog.reclaimable`, same-UID, SIGTERM, with fresh PID/name/start-time/UID checks. No elevated/admin execution path exists. `adminKillCommand` is compiled into the core module but called only by tests; it accepts only positive numeric PIDs and must not be treated as an authorized administrator execution path. Never delete SIP-protected model assets or add an arbitrary shell executor.
- Preserve uncertainty everywhere: unavailable readings, Unknown permission states, "requested" vs. proven outcomes. UI copy deliberately avoids claiming functional or performance effects.
- `Catalog.swift` records process names from macOS 27.0.1 plus eight seen on 27.2.1; recheck after OS updates.
- Harness checks never run a program they find, read a credential, or store a secret value. Routing and account readings parse a settings or state file in memory for a moment (it may hold a token, as the baseline's settings reads already do) and keep only catalogued values (a route's scheme, host and port; allowlisted plan strings), never opening a credential file; they send no request to a local server, and are never taken by the periodic refresh. Baseline text never leaves `harness-baseline/`. "Verified by publisher" requires the catalogue's expected team or the publisher's own records, and team IDs come only from evidence (`docs/THIRD_PARTY_FACTS.md`). Online checks are opt-in and limited to the disclosed hosts. See AGENTS.md, "Harness integrity and the skills baseline".
- Model imports are user-owned and never removed by app cleanup; only app-downloaded models with an ownership receipt are.

## Project documents

`docs/DECISIONS.md` holds the accepted product decisions (they override `docs/PRD.md` and other planning docs). `docs/IMPLEMENTATION_PLAN.md` tracks implemented behavior and remaining gates; `docs/VALIDATION.md`, `docs/HARDENING.md`, `docs/POLISH.md` record verification evidence; `docs/DESIGN.md` is the native design system; `docs/EXPOSURE_MAP.md` is the brief and evidence for the exposure map. Per `docs/DECISIONS.md`, track implemented behavior and remaining gates in `docs/IMPLEMENTATION_PLAN.md` rather than reopening accepted choices.
