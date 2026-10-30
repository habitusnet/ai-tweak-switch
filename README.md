# AI Switch

A local native macOS workbench for understanding AI activity, inspecting privacy preferences, making traceable changes, and running MLX text inference. This is an **owner alpha**, not a qualified public release.

Publisher: **Habitusnet Consulting AG** (Apple team `B5A5D69S46`). The private repository is [habitusnet/ai-tweak-switch](https://github.com/habitusnet/ai-tweak-switch); the app name remains AI Switch. The bundle identifier is `ch.habitusnet.aiswitch`; builds before 0.3.1 used the development identifier `local.groot.ai-switch`.

## What works in this build

- Two remembered perspectives. **Standard** (default) shows Overview, Privacy, and History; **Advanced** adds Discover, Local AI, process detail, and helper reclamation. Switch from the sidebar or the View menu; `⌘1`… select the visible sections. A compact menu-bar companion follows the perspective.
- An **exposure map** in Overview: Apple features (Apple Intelligence, Siri, Siri AI (Beta) enrollment, features blocked by a configuration profile), outside AI providers such as the ChatGPT extension, and what Siri can reach. Readings are observed from read-only, mostly undocumented sources; Unknown stays Unknown. Per-app App Access is not readable without Full Disk Access, so the map links to System Settings instead.
- **What changed** lists differences from your last review until you choose **Mark as Reviewed**; changed rows are tagged in the map, and change notifications follow the warning preference.
- Background AI-process sampling, memory-pressure observations, timestamps, and explicit unavailable readings.
- Read-only Apple Intelligence opt-in inspection. Siri preference changes record the original value, check command results and readback, and expose recovery in History. Readback does not prove functional behavior.
- Explicit SIGTERM requests for allowlisted same-user helpers after fresh PID/name/start-time/UID checks. Administrator termination is disabled pending a safe execution-time identity boundary. Helpers can restart; reclamation may interrupt work and does not guarantee a performance improvement.
- Swift-native MLX text inference: download or import, validate, load, streaming conversation, bounded generation settings, Stop, context reset, unload, and repeated-run metrics. One model/session at a time.
- Optional workload-scoped idle-sleep prevention; release when generation ends or is stopped. It does not override explicit sleep or lid-close sleep.
- Durable local operation records, one mutation owner per user, contextual notifications, and redacted diagnostic export previews.
- Native **Settings…** (`⌘,`) for startup, warning delivery, model storage, and recovery status. Login approval and notification permission remain distinct from requested preferences.
- A connected **Prepare for Demanding Work** journey: contextual Overview actions, a local-workload plan in Local AI, explicit generation presets, captured run conditions, qualified comparisons, and visible unload observations.

## Build and run

The pinned dependency graph requires Swift 6.3 or newer; this implementation is being qualified with **Xcode 27 / Swift 6.4 on Apple silicon**. Development and CI compile with a macOS 14 floor, while packaged preview artifacts require **macOS 27.0 or later on Apple silicon**; older OS versions and Intel monitoring builds are not yet qualified. MLX inference requires Apple silicon and Metal.

```sh
# If the Metal compiler is missing:
xcodebuild -downloadComponent MetalToolchain
swift package resolve
swift test
./build.sh --no-install
open "build/AI Switch.app"
```

The Swift Build engine compiles Metal resources with the current toolchain. `Package.resolved` locks transitive dependencies. `build.sh` copies resource bundles, model manifests, dependency pins, and license notices into the app and checks the signature. Default signing is ad-hoc for local development.

`./build.sh` also installs into `~/Applications`. It refuses installation while AI Switch is running: quit normally first so active work settles. `--no-install` never replaces the installed app.

## Local inference

1. Open **Local AI**. Choose the small SmolLM2 option or Qwen2.5, and review the download size and linked terms.
2. Select **Download / Verify**, or **Import Folder** for an existing compatible data-only MLX model. Network use occurs only when downloading.
3. Select **Load Model**, choose bounded generation settings, enter a prompt, and **Generate**.
4. Use **Stop** to request cancellation and wait for the runtime to settle. The app keeps the loaded model ready for another turn. **Unload** releases model references and the MLX cache.
5. **Repeat Same Conditions** uses the last completed measured run's settings and idle-sleep option with fresh context, while preserving an unrelated draft and earlier output. A continuing-context reference offers **Start Fresh Reference** first. **Repeat Prompt with Current Settings** explores settings changes.
6. **Measured runs** compares the latest two only when model-load identity, prompt, generation parameters, fresh context, idle-sleep option, token counts, valid metrics, and known starting memory pressure match. Differences otherwise remain inconclusive with reasons. Two samples are observations, not optimization guarantees; inspect answer quality separately.

Built-in presets show their exact settings. You can save up to 12 personal presets in local app preferences; these contain generation parameters, without prompts, context, or the idle-sleep option. Settings apply to the next generation. Fresh-context runs keep earlier output visible; **Clear Conversation** resets the context and clears that transcript explicitly.

Supported import layouts in this alpha are flat Llama/SmolLM2 and Qwen2 folders with JSON/tokenizer data and safetensors weights. Symbolic links, executable/custom-code layouts, missing shards, and malformed weight headers are rejected. Models above the conservative half-of-physical-RAM weight limit are refused; runtime memory may exceed file size. The rotating context cache is limited to 4,096 tokens.

Opt-in real-model checks use a separate test library under `.build/smoke-models`; they do not change system settings or use the app's recovery journal:

```sh
./scripts/smoke.sh --download             # approximately 148 MB
./scripts/smoke.sh --quality --download   # approximately 880 MB
./scripts/smoke.sh                       # repeat with prepared files, offline
./scripts/smoke.sh --help                # options
```

Without prepared files, the offline run stops and names the `--download` command to run first.

The smoke runner validates prepare/load/generate/reset/cancel/unload/reload using the release app's resource bundles. Downloads are pinned to immutable revisions; artifact SHA-256 or Git blob hashes are checked. Integrity is not publisher trust.

## Data and recovery

- App-owned recovery data lives in `~/Library/Application Support/AI Switch/`; the directory is user-scoped, with restrictive permissions. Journal version and user identity are checked before writes.
- The reviewed exposure baseline (`exposure-baseline.json`) sits next to the journal. It holds observed setting values and identifiers only, never app content, and appears in the diagnostic preview. An unreadable baseline is reported and left untouched until you review again.
- Resolved history older than 30 days is removed on launch and checked hourly while the app runs with writable recovery storage. Unresolved recovery records survive pruning and **Clear Resolved History**.
- Recovery I/O runs on a serial actor. Durable intent must finish before a recorded mutation starts. Storage failure blocks new changes while keeping Stop, Unload, and ephemeral conversation cleanup available once active work settles.
- Conversations stay in memory unless **Save Conversation** is explicitly used. Quitting loses unsaved conversations. No remote analytics or automatic diagnostic uploads are configured.
- Up to 20 workload summaries stay in memory until quit, including captured settings, outcomes, and timestamped app-footprint readings. Prompt identities are used only in memory for comparison and are excluded from operation history and diagnostic exports. Unload observations describe this app's footprint, without attributing all changes to model release.
- Models default to the `Models` subdirectory; **Choose Library** changes future download storage without moving existing files. Cleanup requires a matching app ownership receipt. Imported originals are never removed by app cleanup.
- A pending Siri change is **not automatically restored on quit**. Open History to restore the recorded original, keep the current value, or inspect System Settings. Unknown state blocks restoration. Equal-value comparisons cannot detect an external change away and back again.
- On relaunch, prior process-scoped workloads are reconciled without replay. Persistent Siri recovery intent remains available. Do not remove recovery files before resolving changes.

Before updating, stop inference, review recovery entries, and quit. Keep the data directory when replacing the app. Incompatible/corrupt journals fail closed and are not overwritten. Before uninstalling, restore desired Siri preferences in History or System Settings; deleting the app does not restore preferences or remove model files. A model unloaded from the app may not disappear immediately from macOS's aggregate memory readings.

Version 0.4.0 adds the perspectives, the exposure map, What changed, and an app icon. On first launch it records a baseline; nothing is listed as changed until a later reading differs. Opening the app in Standard hides Discover and Local AI; choose Advanced to see them. Build 11 draws the map as connections from each AI source to what it reaches, shows Advanced memory as a memory map (the AI helpers' share of this Mac and the helpers that make it up), carries the same symbols into the menu panel, Privacy, and a History timeline, and measures system-owned helpers only while Advanced shows them, every 15 seconds.

Version 0.3.1 changes the bundle identifier to `ch.habitusnet.aiswitch`. On first launch it copies the warning preference, model library location, saved presets, and notification bookkeeping from `local.groot.ai-switch` without overwriting newer values; the old preferences are left in place. macOS treats the new identifier as a new app, so notification permission and Launch at Login must be granted again. Recovery history and model files are unaffected.

Version 0.3.0 adds a distinct Cancelled operation outcome. Older builds may refuse history containing that outcome. Keep the newer build for recovery rather than deleting history to make a downgrade work; downgrade compatibility is not qualified.

## Public release gates

Release builds are signed with `SIGNING_IDENTITY='Developer ID Application: Habitusnet Consulting AG (B5A5D69S46)' ./build.sh --no-install`; the hardened runtime needs no entitlements. `NOTARY_PROFILE=habitusnet-notary ./scripts/notarize.sh` submits, staples, and assesses the signed bundle using the stored App Store Connect API key. The latest notarized build is 0.4.0 build 11 (2026-10-17); its stapled bundle and a quarantined copy passed Gatekeeper assessment. Launching a copy actually downloaded through a browser is still untested.

After app notarization, `SIGNING_IDENTITY='Developer ID Application: …' NOTARY_PROFILE=<profile> ./scripts/make-dmg.sh` packages the exact stapled app with an `/Applications` symlink as `build/AI Switch-<CFBundleShortVersionString>.dmg`. It creates a UDZO image, signs it with a timestamp, waits for notarization, staples and validates the DMG ticket, and prints the final SHA-256 for the download page. The script refuses a missing or unstapled app before checking credentials and before staging, signing, or network activity.

Credential-free checks against the existing ad-hoc package are:

```sh
bash -n scripts/make-dmg.sh
./scripts/make-dmg.sh --help                 # exit 0
./scripts/make-dmg.sh --bogus                # exit 2
env -u SIGNING_IDENTITY -u NOTARY_PROFILE ./scripts/make-dmg.sh  # exit 1: unstapled refusal
SIGNING_IDENTITY=x NOTARY_PROFILE=y ./scripts/make-dmg.sh        # same refusal, no staging/artifact/network
```

Both refusals must leave no `build/dmg-staging` or `build/*.dmg`. Actual signing, notarization, DMG creation, download/install validation, and publication remain subject to the explicit owner-approval gates in the [preview qualification plan](docs/superpowers/plans/2026-10-30-preview-qualification.md), not ordinary development checks.

Remaining qualification includes older-OS/hardware coverage, contextual permission denial/revocation, failure injection around real mutations, accessibility and extended lifecycle checks, numerical overhead/cancellation budgets, and launch of a downloaded notarized copy. No protected Apple model assets are deleted. Additional OS controls require their own evidence and recovery semantics.

See the [changelog](CHANGELOG.md), [accepted decisions](DECISIONS.md), [requirements](PRD.md), [implementation evidence](IMPLEMENTATION_PLAN.md), [validation results](VALIDATION.md), [workload journey](WORKLOAD_JOURNEY.md), [UI hardening results](HARDENING.md), [native polish results](POLISH.md), [interaction brief](SHAPE.md), [exposure map brief](EXPOSURE_MAP.md), and [native design system](DESIGN.md).
