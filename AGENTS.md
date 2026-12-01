# AI Switch — Agent Guide

## Project Overview

AI Switch is a native SwiftUI/AppKit macOS workbench for observing Siri and Apple Intelligence activity, inspecting AI-related exposure settings, making recorded and recoverable Siri preference changes, and running local MLX text inference. It is a Technical Preview: 0.8.1 build 22 was released on 2026-12-01 (0.8.0 build 21, the 2026-11-29 scope decision, on 2026-11-29), qualified only on macOS 27.2.1 on Apple silicon (see `docs/VALIDATION.md`); its per-feature gates are in `docs/IMPLEMENTATION_PLAN.md`, section 10. There is no application server or always-on privileged helper. Older macOS versions and Intel Macs stay out of scope.

The package compiles with a macOS 14 floor for development and CI; packaged preview artifacts require macOS 27.0 or later on Apple silicon, set by `LSMinimumSystemVersion` in `build.sh`. The package uses Swift tools 6.3 with Swift 5 language mode. Current qualification evidence is for Xcode 27 / Swift 6.4 on Apple silicon; older macOS versions and Intel monitoring builds remain unqualified. Local MLX inference requires Apple silicon and a Metal device. The app bundle identifier is `ch.habitusnet.aiswitch`; `build.sh` is the source of truth for the generated version and build number.

This guide describes the current working tree, which can contain uncommitted behavior. Check `git status` before assuming a fact is committed or reproducible from a branch. Keep facts shared with `CLAUDE.md` consistent when updating either file.

## Key Configuration and Dependencies

- `Package.swift` is the build and dependency manifest. It declares the source and test targets, the macOS 14 compilation floor, Swift 5 language mode, and exact direct dependency versions: `mlx-swift-lm` 3.32.3, `mlx-swift` 0.32.3, `swift-transformers` 1.3.0, and Sparkle 2.9.3 (linked only by the `AISwitch` app target).
- `Package.resolved` locks the complete transitive dependency graph. Preserve immutable dependency and model revisions unless an intentional update is being made.
- `Sources/AISwitchCore/Resources/Models.json` is the SwiftPM-processed model catalog. Each model has a pinned revision, file sizes, and SHA-256 or Git blob hashes.
- `build.sh` creates the release app bundle and its `Info.plist`, including version, bundle identifier, the macOS 27.0 packaged launch floor, icon, and agent-app settings.
- `.github/workflows/test.yml` is the only CI workflow. It runs tests; it is not a release pipeline.
- `scripts/smoke.sh` and `scripts/notarize.sh` handle opt-in real-model lifecycle checks and release notarization respectively. `scripts/make-appcast.sh` adds one signed item to `site/appcast.xml` for the updater, and with `--ed-signature`, which leaves the feed unsigned, refuses to write that file; `scripts/make-cask.sh` writes the Homebrew cask (no `auto_updates`, because updating in the app is opt-in).
- `Icon/AppIcon.svg` is the icon source and `Icon/AppIcon.icns` is generated output. Regenerate with `swift scripts/make-icon.swift` and keep both in sync.

## Code Organization and Runtime Architecture

SwiftPM defines two libraries, two executables, and two test targets:

- `Sources/AISwitchCore/` contains reusable, UI-free platform logic:
  - `Catalog`, `ProcessProbe`, `SystemSnapshot`, `MemoryComposition`, and `ResourceObservation` implement catalogued process observation, memory readings, identity checks, and allowlisted SIGTERM reclamation.
  - `Settings` reads CFPreferences and exposes the only writable OS preference, Siri. `PermissionState` represents login-item and notification states without collapsing approval or denial into Off.
  - `CommandRunner` is the app runtime's bounded subprocess path, with output limits and timeouts. Never invoke it on the main actor.
  - `OperationJournal` and the serial `JournalService` actor provide durable operation intent, outcomes, single-writer coordination, pruning, restoration decisions, and redacted exports.
  - `ModelLibrary` validates pinned downloads and flat data-only imports, verifies artifact integrity, and enforces app-ownership receipts for cleanup.
  - `ExposureMap` contains read-only exposure readers, stable reader IDs, configuration-profile readings, settings-pane metadata, change detection, notification gating, and the reviewed baseline.
  - `ConfirmedSettings` stores the user's answers for the settings AI Switch can't read, resolved against observations and the current macOS build; `AppDataFile` gives both it and the baseline atomic writes, owner-only permissions, symlink/UID/version rejection, and fail-closed loading.
  - `Capabilities` describes Observation / Control / Guidance entries; `WorkloadAssertion` owns the process-scoped IOKit idle-sleep assertion.
  - `PrivacyRestrictions` reads five more `com.apple.applicationaccess` keys (forced values only) for the `privacyRestrictions` map reader. `ExposureReport` renders the settings map into blocks for Markdown, and `ExposureReportPDF` renders the same blocks with Core Text.
  - `AdminAuthorization` holds the one elevated path (`AdminCommand`, `AdminAuthorizing`, `OsascriptAdminAuthorizer`, `AdminReclaimer`); `ConfigurationProfiles` parses the `profiles` XML into listed fields only.
  - `ActionPlan` (`PlannableAction`, `ActionPlan`, `PlanRecorder`, `StepRecorder`, `PlanRunner`) runs a reviewed plan; `PlanAdapters` wraps the Siri change, same-user reclaim, administrator quit and routing edit as plan steps.
  - `UpdatePolicy` decides when the updater may start, check and install (consent, automatic checks, feed URL, key format, postponement).
  - `Harness/RouteEdit` (routing control R3) and `Harness/AgentOversight` (`AgentCommand`, `OversightChoices`, `OversightWatchPlan`, `ChangeDebouncer`, `StateFileWatcher`) sit with the other harness readers.
- `Sources/AISwitchInference/` contains the actor protocol `InferenceRuntime` and `NativeRuntime`. The native implementation uses MLXLLM/MLXLMCommon, MLX, Metal, and Tokenizers. It owns one model and one chat session at a time, streams `InferenceEvent.text` and `.metrics`, validates bounded generation settings, resets cancelled context, and releases model/cache state on unload.
- `Sources/AISwitch/` is the executable SwiftUI app. `AISwitchApp` declares a `Window`, native `Settings`, and a window-style `MenuBarExtra`, all sharing one `@MainActor AppModel`. The six sections are Overview, Discover, Privacy, Local AI, Harnesses, and History. Standard shows Overview, Privacy, and History; Advanced shows all six plus process and workload detail. `WorkspaceNavigation.swift` handles ephemeral task focus. `GuidedReviewSession.swift` holds the ephemeral guided-review state machine and `GuidedReviewView.swift` the review entry and sheet. `WorkloadSession.swift` contains inference phases, run/comparison values, and presets; views remain in the other workspace files. 0.8.0 adds `SoftwareUpdater.swift`, `AppModel+Updates.swift` and `UpdateViews.swift` (Sparkle behind consent), `AdminActions.swift` and `AdminViews.swift`, `AppModel+ActionPlan.swift` and `ActionPlanView.swift`, `AppModel+ExposureReport.swift` and `ExposureReportViews.swift`, `AppModel+RouteControl.swift` and `RouteControlViews.swift`, and `AgentAppsModel.swift`, `AgentAppsView.swift` and `AppModel+Oversight.swift` (the Harnesses Apps pane).
- `Sources/AISwitchSmoke/` is a separate executable for explicit real-model checks. It uses an isolated model library and does not access system preferences or the user's recovery journal.

`AppModel` orchestrates shared state and injects the runtime, journal directory, defaults, snapshot/exposure capture, resource capture, and login registration for tests. Blocking system calls run off the main actor, commonly with `Task.detached`; journal and runtime operations use actors/asynchronous APIs. UI state belongs on `@MainActor`; reusable system behavior belongs in Core, and inference-specific behavior belongs in Inference.

Monitoring refreshes every 5 seconds while visible (15 seconds in Advanced, whose window lays out more per refresh) and every 30 seconds while hidden, for warnings. The relatively expensive `top` fallback (about 0.8 s of CPU per run) runs only when Advanced helper memory comes on screen, when no helper sample exists, and on Refresh. Periodic refreshes keep the last helper sample for the same PID and identity, labelled with its own time. Each refresh publishes once; an unchanged reading is not republished, because every publish re-lays out the window. Missing, partial, unmeasured, and unavailable readings must remain distinct.

## Build and Run

Run from the repository root on macOS with Swift 6.3 or newer and Apple's Metal toolchain. If `xcrun metal --version` fails, install the component with `xcodebuild -downloadComponent MetalToolchain`.

```sh
swift package resolve       # fetch the locked dependency graph when needed
swift build                 # development compilation
./build.sh --no-install     # release compile, package, ad-hoc sign, and verify
./build.sh --print-info-plist  # print the Info.plist a build would write; no compile or signing
open "build/AI Switch.app"  # launch the packaged app
```

`./build.sh --no-install` uses `swift build -c release --build-system swiftbuild`, which is required for the current MLX Metal resource packaging. It stages `build/AI Switch.app`, copies SwiftPM resource bundles, the model catalog, dependency lockfile, license notices, and `Icon/AppIcon.icns`, and refuses to package without `default.metallib`, without an arm64-only `AISwitch` executable, or when any expected third-party license or NOTICE file is missing (top-level files from each checkout plus a reviewed list of licenses for native code vendored in mlx-swift's `Source/Cmlx`). It embeds `Sparkle.framework` in `Contents/Frameworks` with the `@executable_path/../Frameworks` rpath and signs its nested code inside out with the app's identity. `SPARKLE_PUBLIC_ED_KEY` (base64 of 32 bytes) is checked before compiling: a malformed key is refused, a Developer ID build without one is refused, and a build without one never starts the updater. It ad-hoc signs by default and runs `codesign --verify --strict --deep`. It leaves any installed app untouched.

`./build.sh` performs the same build and then replaces `~/Applications/AI Switch.app`. It refuses installation while AISwitch is running. Quit the app and allow active work to settle before using this installing form.

`.build/` and `build/` are generated, ignored output directories. Do not commit their binaries, logs, smoke models, or review copies.

## Tests and CI

Run the complete suite before submitting code changes:

```sh
swift test
swift test --filter CoreTests.testTopOutputParses  # example focused test
```

- `Tests/AISwitchCoreTests/` contains `CoreTests`, `SafetyTests`, `HardeningTests`, `ExposureMapTests`, `ConfirmedSettingsTests`, `PluginEnablementTests`, `HarnessActivationTests`, `HarnessFlowTests`, and `HarnessImpactTests`, plus the 0.8.0 suites `PrivacyRestrictionsTests`, `ExposureReportTests`, `AdminQuitTests`, `ConfigurationProfilesTests`, `ActionPlanTests`, `PlanAdapterTests`, `RouteEditTests`, `AgentOversightTests`, and `UpdatePolicyTests`, with a baseline fixture under `Fixtures/`.
- `Tests/AISwitchTests/` covers app-model lifecycle, workloads, perspectives, preference migration, guided review, menu/workspace layout and presentation, interface feedback, and accessibility text. Its files include `AppModelTests.swift`, `WorkloadTests.swift`, `PerspectiveTests.swift`, `PreferenceMigrationTests.swift`, `GuidedReviewTests.swift`, `WorkspaceLayoutTests.swift`, `WorkspacePresentationTests.swift`, `MenuLayoutTests.swift`, and `InterfaceFeedbackTests.swift`, plus the 0.8.0 suites `AdminActionsTests`, `ActionPlanModelTests`, `PlanAdapterModelTests`, `ExposureReportExportTests`, `RouteControlTests`, `AgentAppsTests`, and `UpdaterModelTests`.
- Add XCTest methods named `test<Behavior>` for changed behavior, particularly parsing, fail-closed boundaries, journal recovery, model validation, exposure changes, and workload lifecycle. There is no numeric coverage threshold.
- Use temporary journal/model directories, `scratchDefaults()`, injected capture functions and runtimes, and `automaticMonitoring: false`. An isolated model gets `RefusingAdminAuthorizer`, no route-control environment and no oversight watcher; tests inject `adminActions:`, `routeControl` and `makeOversightWatcher:` with fakes, never a real password prompt, home folder or updater. Do not turn ordinary tests into live Siri writes, helper termination, permission changes, or real model downloads.
- The normal suite includes read-only live process, memory, exposure, and asset-folder probes. `CoreTests.testSnapshotSeesLiveCataloguedProcesses` skips when no catalogued process is running. `ExposureMapTests.testRealBaselineLoads` skips unless `AISWITCH_BASELINE_DIR` is explicitly set; run that release check with `AISWITCH_BASELINE_DIR=<dir> swift test --filter testRealBaselineLoads`.
- Native SwiftUI fixtures and accessibility-string assertions are useful regression evidence, but they do not replace packaged-app checks of keyboard traversal, VoiceOver speech, menu behavior, appearance variants, or long-running inference. Manually verify UI changes in the packaged app.

GitHub Actions runs `swift test` on pull requests and manual dispatches using the Apple-silicon `xcode-27` runner. The workflow checks the Swift version, installs/waits for Metal if needed, resolves dependencies, and tests. It does not package, sign, notarize, or run real-model smoke checks. No formatter or linter is configured.

### Opt-in real-model smoke check

Build the release package first, then use:

```sh
./scripts/smoke.sh --download             # small model, approximately 148 MB
./scripts/smoke.sh --quality --download   # larger model, approximately 880 MB
./scripts/smoke.sh                       # repeat with prepared files, offline
```

The runner packages `AISwitchSmoke` with the release app's exact resources and checks prepare/validate/load/generate/clear/cancel/unload/reload under `.build/smoke-models`. Downloads are explicit and verified against pinned hashes; integrity does not establish publisher trust. Keep smoke evidence separate from unit-test and public-release qualification claims.

## Coding and Contribution Conventions

- Match existing Swift style: four-space indentation, same-line opening braces, `UpperCamelCase` types, `lowerCamelCase` members, and descriptive filenames such as `ProcessProbe.swift`.
- Preserve actor isolation and `Sendable` boundaries. Keep shared UI state in `AppModel`; do not move blocking file, process, or preference work onto the UI actor.
- Use `///` documentation for platform assumptions and non-obvious behavior. Avoid comments that merely restate code.
- Follow the existing native SwiftUI controls, semantic state text, and accessibility patterns in `docs/DESIGN.md`. Do not replace Unknown with Off, a requested signal with a proven exit, or a preference readback with a functional/performance guarantee.
- Record user-facing changes in `CHANGELOG.md`. Update implementation status and remaining evidence gates in `docs/IMPLEMENTATION_PLAN.md`; do not reopen choices already accepted in `docs/DECISIONS.md`.
- Use concise, descriptive commit subjects. Pull requests should explain the change, list validation commands and results, link relevant issues, and include screenshots for UI changes. Review tracked and untracked files so source, tests, and documentation land together.

## System Integration, Security, and Data Boundaries

### Read-only observation and OS changes

- Keep every exposure-map source and the undocumented Apple Intelligence opt-in domain read-only. Preserve `nil` as Unknown; malformed reader input also becomes Unknown rather than a silently incomplete result. Settings marked Needs checking are guidance, not observed values, and never enter the comparison baseline.
- A configuration-profile block counts only when its restriction key is forced to `false`. Download-server overrides and the RemoveMacAI marker are observations only. Never install/change/remove profiles, invoke private asset-reset APIs, or delete SIP-protected model assets.
- Open a direct settings-pane link only when `SettingsPane.url` marks it verified; otherwise open System Settings and show the path as text.
- Siri is the only writable OS preference exposed by `SystemSettings`. Its write uses `/usr/bin/defaults`, restarts the Siri agent, and verifies stored-value readback. Readback does not prove Siri behavior. App preferences and login registration are separate controls.

### Processes and recovery

- Limit reclamation to `Catalog.reclaimable`, same-UID processes, and SIGTERM after fresh PID/name/start-time/UID checks. Helpers can restart and termination can interrupt work; success means requested, not proven memory reclamation.
- The only elevated path is `AdminAuthorization.swift` (decision of 2026-11-29): two fixed `AdminCommand` templates (one SIGTERM to one validated positive PID; the `profiles` read), run through `osascript … with administrator privileges` behind `AdminAuthorizing`, one prompt per user-started action, nothing installed and no right kept. Admin quit is limited to `Catalog.adminReclaimable` (a subset of `reclaimable`, empty until each helper is checked) owned by a system account, with a journal record begun first and a fresh identity/name re-check. Profile names stay in memory only. `adminKillCommand` remains for validation tests only. Do not add an arbitrary shell executor or any new `AdminCommand` case without a decision.
- `Catalog.swift` records process names from macOS 27.0.1 plus eight seen on 27.2.1, and `ExposureReader.verifiedVersions` currently identifies macOS 27.0 as reviewed. Recheck both after OS updates.
- Siri changes, reclamation (`helpers.reclaim`) and administrator quit (`helpers.adminQuit`), routing edits (`harness.route`), model downloads/loads, and generation must persist an `OperationRecord` through `JournalService` before starting work, then update that record with the outcome. A plan step records exactly one such record through the same path (detail prefixed "Plan step n of m."); the plan itself is never saved. Restoration writes only when the current value still equals the recorded applied value and updates the existing record.
- Login registration, model import/removal, app preference changes (including update consent and oversight choices), profile-name reads, report export, Unload, and Clear Conversation do not create new operation records. Do not claim every mutation is journaled.
- Recovery data defaults to `~/Library/Application Support/AI Switch/`: directory mode 0700, journal/baseline mode 0600, symlink rejection, version/UID checks, and an `flock`-based single writer per journal directory. Corrupt or incompatible data fails closed and is not overwritten as empty history.
- Automatic pruning expires resolved records after 30 days; unresolved recovery records survive pruning and Clear Resolved History. Journal failure blocks new changes while Stop and, after active work settles, Unload and Clear Conversation remain available through the resource-release path.

### Exposure baseline, models, and private content

- `exposure-baseline.json` is separate app data next to the journal, not an operation record. Version 2 stores reviewed values, reader IDs, owner, and OS build; version 1 remains readable. It is written on initial observation and Mark as Reviewed only when storage is writable. An unreadable baseline is reported and left untouched until the user reviews again. When renaming a persisted map label, add an `ExposureBaseline.renamedLabels` mapping.
- `confirmed-settings.json` holds the user's answers for the seven unreadable settings (value, answered date, and answer macOS build per reader ID) under the same `AppDataFile` protections. Confirming or withdrawing an answer creates no operation record, never sets `busy`, and publishes only after a successful atomic save; a failed save leaves prior state and file bytes untouched, and an unreadable file is replaced by the next successful answer, never merged. An answer applies only when nothing was observed and its build matches the running macOS build; an observed reading always stays primary, a differing observation is a conflict, and answers from another build stay on disk but are expired. Guided-review session and visited state are ephemeral to the app run and never persisted.
- Accept only safe, flat, data-only Llama/SmolLM2 and Qwen2 model layouts. Reject symlinks, missing/unsafe shards, malformed weights, executables, and custom-code layouts. The runtime also applies a conservative half-of-physical-RAM weight check.
- Imported originals remain user-owned and are never removed by app cleanup. Delete only exact catalog-owned download/staging paths with a matching app ownership receipt.
- Prompts, responses, transcript text, and in-memory prompt fingerprints must never enter operation history or diagnostic exports. Conversations and up to 20 workload summaries are ephemeral unless the user explicitly saves a conversation. Diagnostic export is previewed and redacted; it can include operation outcomes, reviewed exposure values/identifiers, and confirmed answers (reader IDs, values, answered dates, and answer macOS builds, never the storage UID), but not prompts, responses, paths, or detailed errors.
- No remote analytics or automatic diagnostic upload is configured. App network access for models occurs only through explicit downloads. The updater contacts only `https://aiswitch.toolman.ch/appcast.xml` (and the update it names) and only after the person answers Allow in Settings › Updates (`updateConsent`); automatic checks are a separate preference (`updateAutomaticChecks`), off by default; system profiling is off. Nothing installs without asking, and install is postponed while `AppModel.updateInstallBlocker` is set.
- The settings report (Markdown or PDF) is written only to the file the person chooses, from a preview fixed when it opens. It leaves out process details, PIDs, asset folder names and sizes, the UID, the journal, prompts, model, harness, routing and account readings, host and user names, home paths and error text. Idle-sleep prevention uses a process-scoped assertion and never writes persistent `pmset` settings.

### Harness integrity and the skills baseline

- `Sources/AISwitchCore/Harness/` checks coding-agent harnesses. It never runs a program it finds: versions come from `package.json`, `Info.plist`, or the install folder name. Signatures are read with `SecStaticCode`, and the only subprocess is `/usr/bin/tar`, in the opt-in npm comparison.
- **Evidence levels.** A copy reads "Verified by publisher" only with a valid signature from the catalogue's expected team (`Resources/Harnesses.json`; each team ID has a source in `docs/THIRD_PARTY_FACTS.md`), or with a match against the publisher's own records when online checks are on. Never fill in a team ID from memory. No copy says "safe". Where the publisher always signs (its own installer, a Homebrew cask, an app bundle), a copy of a harness with an expected team but no team signature (unsigned or ad-hoc) reads Failed. Elsewhere, such as Homebrew formula bottles, which are ad-hoc, it reads as no publisher signature.
- **App data next to the journal.** The data is `harness-records.json`, the `harness-baseline/` folder (0700, one `AppDataFile` per harness), `harness-reviewed.json` and `harness-report.json` (`HarnessIntegrity/v1`). New, changed and removed items are listed against `harness-reviewed.json`. That file is written on the first check and again on Mark as Reviewed, like the exposure baseline, so a change stays listed until reviewed. A folder that exists but can't be read keeps its earlier items. It is never read as removed. It is written only while recovery storage is writable. Unreadable files are reported and never overwritten. A check creates no operation record.
- **Baseline text stays local.** Captured skill and agent text never enters the journal, logs, the report or the diagnostic export, which carries counts only. Settings files keep only hook and MCP entries, with env values, header values, URL userinfo and queries, and credential-shaped strings replaced by `<redacted>`.
- **Network.** Online checks are off by default (`harnessOnlineChecks`). When on, they contact only the hosts `OnlineVerifier.disclosure` lists. A redirect to any other host stops the check.
- **Routing and account readings.** `Routing.swift` (`RoutingSnapshot.read`) and `Accounts.swift` (`AccountSnapshot.read`) read only what `Harnesses.json` catalogues (`routeSettings`, `localServers`, `accountState`), every file through `BoundedFile` (`O_NOFOLLOW | O_NONBLOCK`, `fstat` regular file, byte cap). A route keeps only scheme, host and port of its one key; account strings show only from a sourced `displayNames` allowlist, and account identifiers are compared and dropped. Server listeners come from libproc socket state for exact process names, never a request to the server or a process's arguments or environment. Both snapshots are ephemeral, read off the main actor one at a time per kind (newer result only), taken at a harness check, Check Now, when Harnesses or Local AI comes on screen, Check Again, and a user Refresh while either is shown, never by the periodic refresh, and never in a model built with `automaticMonitoring: false` unless a test injects a reader. They never enter the harness report; the export carries categories and states only. Each catalogued key, path and display name needs a source in `docs/THIRD_PARTY_FACTS.md`.
- **Oversight.** Per agent, off by default (`harnessOversight`, a sorted list of catalogue IDs). While on, `StateFileWatcher` watches only that agent's catalogued `accountState.path` and `routeSettings` paths with `O_EVTONLY | O_NOFOLLOW` kqueue (change events only, never contents; at most 16 files; a missing file is awaited through its parent folder, not recursively). A change re-reads the existing routing and account snapshots (debounced: 2 s quiet, 10 s at most, once per 15 s) and, for a baseline source, the harness check at most once per 15 minutes. Copied commands show only with an https `sourceURL` and a one-line command; AI Switch never runs them.
- **Routing control (R3).** The one harness edit. `RouteEdit.swift` (`RouteEditor`, `RouteTarget`, `RouteRestoration`) and `AppModel+RouteControl.swift` set one catalogued user-scope base-URL key that has an `api` to a recognized local server seen listening on loopback with a matching documented API. The user starts it, and it is a `harness.route` operation record (`routeEdit` keeps the display path, key path and the two origins only), begun before the write and kept restorable across launches. The file is opened with `O_NOFOLLOW`, must be a regular file owned by the user with one link, in a real folder owned by the user, at most 1 MiB, and valid JSON with a recordable current value (absent or exactly `scheme://host[:port]`). Only that member's bytes change; the edited document must parse equal to the original with that key changed, the original must be unchanged (inode and bytes) just before the rename, and the readback must match. Restore writes back only while the key still holds what AI Switch wrote, and otherwise records a conflict and changes nothing. Managed settings, other keys, harness launch and serving are out of scope. `documentationOnly` servers (LM Studio, `mlx_lm.server`) are labelled "from documentation, not yet checked on this Mac" wherever they are named.
- **Skills & agents map.** `InstalledPlugins`, `PluginEnablement`, `HarnessActivation`, `HarnessFlow` and `HarnessImpact` (each item's `ItemImpact`, computed once per check, in memory only) live in `Sources/AISwitchCore/Harness/`; the views are `HarnessFlowView.swift` and `HarnessFlowDetail.swift`, with the File menu and About panel in `AISwitchApp.swift` and `AboutPanel.swift`. The Skills & agents map adds three reads, all through `BoundedFile` and kept only as listed: the `enabledPlugins` booleans of `~/.claude/settings.json` (`PluginEnablement`; no other key is retained), `version` and `installPath` of the user-scope entries of `~/.claude/plugins/installed_plugins.json` (`InstalledPlugins`; `scope` only selects user entries and is not kept, and the first user entry per plugin wins), and the instruction files `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md` and `~/.config/opencode/AGENTS.md` as baseline items (`.instructions`; they are excluded from the same-name rule and never enter `harness-report.json`). `HarnessActivation` and `HarnessFlow` read only already-captured text; "When it acts" says only what a documented source says, and an undocumented place reads Unknown.
- **Contracts.** The shared report contracts live in `docs/contracts/`. Changing a schema means a new contract version, and `HarnessReport.schemaHashes` pins the current files.

## Release and Deployment

Development packaging is ad-hoc signed. A Developer ID release requires an existing signing identity:

```sh
SIGNING_IDENTITY='Developer ID Application: …' ./build.sh --no-install
NOTARY_PROFILE=<existing-keychain-profile> ./scripts/notarize.sh
SIGNING_IDENTITY='Developer ID Application: …' NOTARY_PROFILE=<existing-keychain-profile> ./scripts/make-dmg.sh
```

The signing path enables the hardened runtime and needs no entitlements. The notarization script requires a Developer ID-signed bundle, creates a zip, submits it to Apple's notary service, staples and validates the ticket, and runs Gatekeeper assessment. The DMG script accepts only that stapled app, validates it before checking credentials, derives the output name from its `CFBundleShortVersionString`, stages the app and an `/Applications` symlink, creates a UDZO image, signs it with a timestamp, waits for notarization, staples and validates the DMG, and prints its SHA-256 last.

Credential-free DMG checks are `bash -n scripts/make-dmg.sh`, `./scripts/make-dmg.sh --help` (exit 0), `./scripts/make-dmg.sh --bogus` (exit 2), and these two ad-hoc-package refusals (both exit 1 at stapler validation):

```sh
env -u SIGNING_IDENTITY -u NOTARY_PROFILE ./scripts/make-dmg.sh
SIGNING_IDENTITY=x NOTARY_PROFILE=y ./scripts/make-dmg.sh
```

Neither refusal may leave `build/dmg-staging` or `build/*.dmg`, and neither may reach signing or network activity. The credentialed release flow remains subject to the explicit owner-approval gates in `docs/superpowers/plans/2026-10-30-preview-qualification.md`; signing, notarization, and DMG creation are not ordinary validation commands.

Distribution is direct, through the DMG, Homebrew, and from 0.8.0 the built-in Sparkle updater with a signed feed; `docs/RELEASING.md` has the appcast step and the owner's one-time EdDSA key step. Credential-free updater checks are `scripts/tests/make-appcast-test.sh` and `scripts/tests/build-updater-test.sh` (they stub signing tools and never generate or read a key). Notarized local output still requires downloaded/quarantined-copy launch validation before public distribution. Broader OS/hardware, permission failure, accessibility, lifecycle, and performance qualification remain explicit release gates. Consult `README.md`, `docs/IMPLEMENTATION_PLAN.md`, and `docs/VALIDATION.md` rather than treating a successful build or smoke run as public-release approval.

## Project Documents

- `README.md`: product behavior, setup, data/recovery semantics, and release status.
- `docs/DECISIONS.md`: accepted product decisions; supersedes conflicting proposals in `docs/PRD.md` and other planning documents.
- `docs/IMPLEMENTATION_PLAN.md`: implemented behavior, current work, and remaining evidence gates.
- `CHANGELOG.md`: user-facing changes by version.
- `docs/VALIDATION.md`: chronological verification evidence and unverified areas. `docs/HARDENING.md` and `docs/POLISH.md` contain earlier hardening evidence.
- `docs/DESIGN.md`: native interface system; `docs/EXPOSURE_MAP.md` and `docs/designs/` contain exposure/settings-map direction and evidence.

Historical validation entries may name an AGENTS hash to identify the guidance preserved during that run; it is not a prohibition on updating this file.
