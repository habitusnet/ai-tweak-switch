# Repository Guidelines

## Project Structure & Module Organization

AI Switch is a native SwiftUI macOS workbench for observing Siri / Apple Intelligence activity, making recorded Siri preference changes, and running local MLX text inference. It is an owner alpha, targeting macOS 14 or later with Swift tools 6.3 and Swift 5 language mode. Local inference requires Apple silicon and Metal; the runtime keeps monitoring available on other architectures, but broader hardware/OS support remains unqualified.

This file and `CLAUDE.md` describe the current working-tree implementation. Check `git status` when assessing committed or reproducible behavior: documentation can describe local changes that have not yet been committed. Keep shared facts consistent between both files.

- `Sources/AISwitch/`: five-section SwiftUI workspace with Standard and Advanced perspectives, the exposure map and What changed, Settings, menu-bar companion, `@MainActor AppModel`, workload value types, notifications, and login-item integration.
- `Sources/AISwitchCore/`: process catalog, memory probes, system preferences, permissions, recovery journal, model library, workload assertions, and read-only exposure readers with the reviewed baseline. `Resources/Models.json` is the pinned model catalog processed by SwiftPM.
- `Sources/AISwitchInference/`: actor-based MLX runtime behind the injectable `InferenceRuntime` protocol; one model/session at a time.
- `Sources/AISwitchSmoke/`: opt-in real-model lifecycle executable; does not access system preferences or the user's journal.
- `Tests/AISwitchCoreTests/`: `CoreTests`, `SafetyTests`, `HardeningTests`, and `ExposureMapTests`.
- `Tests/AISwitchTests/`: `AppModelTests`, `WorkloadTests`, `PerspectiveTests`, `PreferenceMigrationTests`, and workspace suites in `WorkspaceLayoutTests.swift`, including injected runtime tests.
- `build.sh`: release build, bundle resources/licenses and `Icon/AppIcon.icns`, generated `Info.plist` version, signing, and signature verification.
- `Icon/`: `AppIcon.svg` source and the generated `AppIcon.icns`; regenerate with `swift scripts/make-icon.swift`.
- `scripts/smoke.sh` and `scripts/notarize.sh`: packaged inference checks and optional release notarization.
- `.build/` and `build/`: generated outputs; keep these out of commits.

## Build, Test, and Development Commands

Run commands from the repository root on macOS with Swift 6.3+ and the Metal toolchain. `VALIDATION.md` records qualification runs on Xcode 27 / Swift 6.4; this is not a claim of complete platform qualification. If `xcrun metal` is missing, install the component with `xcodebuild -downloadComponent MetalToolchain`.

- `swift build`: compile the development targets.
- `swift test`: run both XCTest targets, including live process probes.
- `swift test --filter CoreTests.testTopOutputParses`: run a focused test.
- `./build.sh --no-install`: release build with `--build-system swiftbuild`, package `build/AI Switch.app`, copy resource bundles/licenses, ad-hoc sign by default, and verify. Refuses to package without `default.metallib`.
- `./build.sh`: build and package, then replace the app in `~/Applications`; refuses installation while AISwitch is running. Quit it before installing.
- `open "build/AI Switch.app"`: launch the packaged app for manual checks.
- `./scripts/smoke.sh [--quality] [--download]`: opt-in real-model lifecycle check using `.build/smoke-models`; requires the packaged build first. Explicit `--download` fetches about 148 MB, or 880 MB with `--quality`.
- `SIGNING_IDENTITY=… ./build.sh --no-install`: sign with a configured Developer ID identity.
- `NOTARY_PROFILE=… ./scripts/notarize.sh`: submit and staple a Developer ID-signed build using an existing notary profile; public release qualification remains a separate gate.

## Coding Style & Naming Conventions

Match existing Swift style: four-space indentation, same-line opening braces, `UpperCamelCase` types, and `lowerCamelCase` functions and properties. Use descriptive Swift filenames such as `ProcessProbe.swift`. Keep reusable system logic in `AISwitchCore`, inference in `AISwitchInference`, and shared UI state in `@MainActor AppModel`. Document platform assumptions and non-obvious behavior with `///` comments. No formatter, linter, or CI is configured.

## Testing Guidelines

Add XCTest methods named `test<Behavior>` for changed behavior, especially catalog boundaries, preference parsing, memory parsing, journal recovery, model validation, and workload lifecycle. Inject runtimes and isolated journal directories for app-model tests. No numeric coverage threshold is configured. `CoreTests.testSnapshotSeesLiveCataloguedProcesses` may skip when no catalogued processes run. Run `swift test` before submitting; manually verify UI changes in the packaged app. Keep unit-test results distinct from opt-in real-model smoke checks and public release qualification.

## Commit & Pull Request Guidelines

Use concise, descriptive commit subjects; no stricter convention is established. PRs should explain the change, include validation commands and results, link related issues when available, and provide screenshots for UI changes. Review tracked and untracked files so implementation and documentation are included together when committing a feature.

## System Integration Boundaries

Keep undocumented Apple Intelligence opt-in preferences and every exposure-map source read-only, and preserve `nil` as Unknown. Profile blocks count only when a restriction key is forced to `false`. The exposure baseline is app data next to the journal, not an operation record; rename map labels through `ExposureBaseline.renamedLabels`. Siri is the only writable OS preference exposed by `SystemSettings`; app preferences and login registration are separate controls.

Limit reclamation to `Catalog.reclaimable`, same-user processes, and SIGTERM after fresh PID/name/start-time/UID checks. No elevated execution path exists. `adminKillCommand` remains compiled into the core module but is called only by tests; it accepts only positive numeric PIDs and must not be treated as an authorized administrator execution path. Do not delete SIP-protected model assets or add an arbitrary shell executor. `Catalog.swift` records process names from macOS 27.0.1; recheck after OS updates.

Siri changes, reclamation, model downloads/loads, and generation persist operation intent before starting work. Restoration checks the current value against the recorded applied value and updates the existing record. Login registration, model removal, and app preference changes currently do not create operation records; do not claim every mutation is journaled. Journal failure blocks new changes while Stop and, once active work settles, Unload and Clear Conversation remain available. Keep prompts/transcripts out of operation history and diagnostic exports. Imported model originals remain user-owned; cleanup requires an app ownership receipt.

## Project Documents

`DECISIONS.md` records accepted product decisions and supersedes conflicting planning proposals. Track implemented behavior and remaining gates in `IMPLEMENTATION_PLAN.md`. `VALIDATION.md`, `HARDENING.md`, and `POLISH.md` contain historical verification evidence; `DESIGN.md` describes the native design system; `EXPOSURE_MAP.md` is the exposure-map brief and evidence. The AGENTS hash in earlier validation entries identifies the version preserved during those runs, not a permanent prohibition on updating this guidance.
