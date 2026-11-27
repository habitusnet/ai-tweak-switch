# Technical Preview Qualification Implementation Plan

**Status:** Approved by the owner on 2026-11-08.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Produce reproducible failure-injection and measurement tooling, complete supervised live qualification, and validate the exact signed/notarized DMG through Safari download, real upgrade, and removal checks before publication.

**Architecture:** Build credential-free tooling and deterministic tests first. Run exploratory qualification against an ad-hoc packaged candidate while preserving the installed build 11 for the later real upgrade test. After defects and budgets are resolved, cut one final artifact and recapture decisive evidence against it. Raw evidence stays under ignored `.build/qualification/<timestamp>/`.

**Tech Stack:** Swift/XCTest, Bash 3.2, SwiftPM, existing build/smoke/notary scripts, `ditto`, `shasum`, `ps`, `pmset` read-only inspection, `hdiutil`, `codesign`, `spctl`, `xcrun notarytool`, `xcrun stapler`.

**Spec:** `docs/superpowers/specs/2026-10-30-evidence-bound-technical-preview-design.md`, sections 8–12.

## Global Constraints

- Environment: macOS 27.2.1 (`26B131`), arm64 Mac17,4, 24 GB RAM, Xcode 27.2 / Swift 6.4.2 (updated 2026-11-22 from 27.0.1 `26A434`, Xcode 27 / Swift 6.4, after the first qualification pass). No broader qualification claim.
- Packaged launch floor `27.0`; Package.swift compilation floor macOS 14. Version started at 0.6.0 build 13 and increments for qualification fixes. On 2026-11-10 the owner chose to qualify `main`, including the Harnesses section: the candidate is 0.7.0 build 15. Build 14 measurements (`release/0.6.0`) are superseded wherever `main` differs, and the idle-CPU and smoke checks are repeated on build 15. The first qualification pass (2026-11-22) found the ⌘[ Back defect; its fix makes the candidate 0.7.0 build 16, and the session restarts from Task 7 on it. Builds 17 and 18 (harness flow map, impact, File menu and About; 2026-11-23/24) were added before that restart; on 2026-11-27 the owner froze features at build 18, which becomes the candidate, and the session restarts from Task 7 on it. Build 18 already replaced `~/Applications/AI Switch.app` (owner-approved, 2026-11-24); the build-11 copy for Task 16 is `build/backup-build-11/AI Switch.app`, and Task 7 Step 1's "do not replace" now applies to that backup and the installed build 18. Tasks 8, 10 and 12 include the Harnesses section; its online checks are exercised only with separate owner approval, because they contact outside hosts.
- Evidence templates: `change-log.md` columns `Time | Change | Before | After | Restoration | Restored at`; `results.md` columns `ID | Check | Method | Pass/Fail/Not established | Evidence | Notes`.
- Raw logs remain under `.build/qualification/`; sanitized evidence excludes prompts, responses, private paths, and detailed sensitive errors.
- Every OS-visible change requires the owner present, explicit session approval, a change-log row, and restoration or an owner-approved retained state.
- Signing, notarization, upload, installed-app replacement, repository visibility, and announcement each require separate explicit owner approval.
- No Full Disk Access request, profile changes, private asset reset, protected-asset deletion, administrator termination, or persistent `pmset` writes.
- Existing dirty files must be committed by their owning effort before qualification commits. Never stage unrelated hunks. Final evidence must map to one commit and artifact checksum.
- Accepted targets: idle CPU under 1% of one core; visible feedback within 100 ms. Other categories require a recorded proposed threshold, measurement, and owner acceptance.
- Real journal corruption is not required; isolated fail-closed tests are authoritative unless the owner separately approves a backup-protected rehearsal.

## Review Focus

1. Incomplete backup: session tooling verifies its SHA-256 manifest before printing success; Tasks 7 and 9 recheck before mutations.
2. Siri away-and-back race: every live mutation re-reads immediately before writing and logs timestamps; boolean comparison limitations remain documented.
3. Interrupted notarization: recover through `notarytool history/log`, never blind resubmission.
4. Stale cached DMG: downloaded SHA-256 must equal the release-cut value before installation.
5. Unexpected journal owner: require zero stray AISwitch processes before launching the candidate; never kill an unexplained instance.

---

### Task 1: Add qualification session tooling

**Files:**
- Create: `scripts/qualification/start-session.sh`

**Interfaces:**
- Optional `AISWITCH_DATA_DIR`, default `~/Library/Application Support/AI Switch`.
- Prints `$SESSION`; creates environment/initial-state files, change/results templates, and a mode-0700 `backup/` with self-verified `SHA256SUMS`.

- [x] **Step 1: Confirm initial failure**

Run `AISWITCH_DATA_DIR="$(mktemp -d)" ./scripts/qualification/start-session.sh`; expected: no such file.

- [x] **Step 2: Implement capture and backup**

Use strict Bash, `umask 077`, `--help`, and repo-root resolution. Record `sw_vers`, architecture, hardware/memory, toolchain, commit, packaged metadata when present, Siri domain read (absence tolerated), AISwitch processes, disk space, and available global accessibility/appearance defaults (missing keys remain Unknown, never guessed). Copy data with `ditto`, hash every copied file, then run `shasum -a 256 -c SHA256SUMS`; refuse success on verification failure.

- [x] **Step 3: Verify on scratch data and commit**

Create scratch `operations.json`, run the script with the override, and assert all templates exist and the manifest verifies. Run `--help` and `bash -n`; expect success.

```bash
git add scripts/qualification/start-session.sh
git commit -m "Add qualification state capture and verified backup"
```

### Task 2: Add runtime sampling

**Files:**
- Create: `scripts/qualification/sample-runtime.sh`

**Interfaces:**
- `sample-runtime.sh <session-dir> <label> <seconds>` samples AISwitch; optional `AISWITCH_PID` supplies a deterministic test PID.
- Writes `runtime-<label>.csv` (`timestamp,cpu_percent,rss_kb,top_children_seen`) and a summary with mean/max CPU, max RSS, distinct top runs, and duration.

- [x] **Step 1: Confirm initial failure**

Run the command with a scratch session; expected: no such file.

- [x] **Step 2: Implement sampling**

Resolve the PID from `AISWITCH_PID` or `pgrep -x AISwitch`; fail clearly when absent. Sample `ps` once per second and poll direct children at 0.1 seconds to count distinct `top` invocations. Write summaries on normal exit, early process exit, and Ctrl-C via `trap`.

- [x] **Step 3: Verify against a stand-in and commit**

```bash
tmp=$(mktemp -d)
sleep 60 & pid=$!
AISWITCH_PID="$pid" ./scripts/qualification/sample-runtime.sh "$tmp" idle-test 3
kill "$pid" 2>/dev/null || true
bash -n scripts/qualification/sample-runtime.sh
```

Expected: at least two CSV rows, a 3-second summary, zero top runs, and a clear failure for an invalid PID.

```bash
git add scripts/qualification/sample-runtime.sh
git commit -m "Add qualification runtime and top-cadence sampling"
```

### Task 3: Add storage-growth measurement

**Files:**
- Create: `scripts/qualification/measure-storage.sh`

**Interfaces:**
- `AISWITCH_DATA_DIR=<override> ./scripts/qualification/measure-storage.sh <session-dir> <label>` appends timestamped sizes for `operations.json`, `exposure-baseline.json`, `confirmed-settings.json`, `Models/`, and the whole data directory to `storage.csv`; missing items read `absent`.

- [x] **Step 1: Confirm initial failure, then implement**

Run against scratch data and observe no-such-file failure. Implement strict Bash, `--help`, CSV-header initialization, `stat -f %z`, and `du -sk`; absence is data, not an error.

- [x] **Step 2: Verify append/absence behavior and commit**

Run twice against scratch data containing only `operations.json`; expect two rows and `absent` for confirmed settings. Run `bash -n`.

```bash
git add scripts/qualification/measure-storage.sh
git commit -m "Add qualification storage-growth measurements"
```

### Task 4: Inject Siri mutation failures deterministically

**Files:**
- Modify: `Sources/AISwitch/AppModel.swift`
- Modify: `Tests/AISwitchTests/AppModelTests.swift`

**Interfaces:**
- Add trailing init parameters with production-preserving defaults:

```swift
readSiriPreference: @escaping @Sendable () -> Bool? = { SystemSettings.siriEnabled() }
writeSiriPreference: @escaping @Sendable (Bool) throws -> Void = { try SystemSettings.setSiri($0) }
```

- [x] **Step 1: Write failing boundary tests**

Use a Sendable test spy that can refuse a write or apply then throw. Add:

- `testSiriWriteFailureAfterDurableIntentLeavesNeedsReviewRecord`
- `testSiriMutationWithoutVerificationKeepsNeedsReviewAndRestoresAfterRetry`
- `testRestoreWriteFailureKeepsRecordNeedsReview`
- `testPreferenceMigrationWithUnresolvedRecoveryPreservesJournalAndDoesNotReplay`

Core assertions:

```swift
XCTAssertEqual(model.records.last?.state, .needsReview)
XCTAssertEqual(spy.writeAttempts, 1)
XCTAssertEqual(spy.value, false) // apply-then-throw preserves uncertain applied state
XCTAssertEqual(model.records.last?.state, .restored) // healthy retry
XCTAssertEqual(model.recoveryRecords.count, 1)       // migration never replays/discards
```

The migration characterization test may pass immediately; if it fails, stop and fix that interaction before continuing.

- [x] **Step 2: Verify missing-seam failure and implement**

Run the first focused test; expect an extra-argument compile failure. Route Siri reads/writes in `setSiri` and `restore` through the closures inside existing detached work. No behavior change for default callers.

- [x] **Step 3: Verify and commit**

Run `swift test --filter AppModelTests && swift test`; expect zero failures.

```bash
git add Sources/AISwitch/AppModel.swift Tests/AISwitchTests/AppModelTests.swift
git commit -m "Add deterministic Siri mutation failure-injection coverage"
```

### Task 5: Add opt-in measurement tests

**Files:**
- Create: `Tests/AISwitchCoreTests/MeasurementTests.swift`
- Create: `Tests/AISwitchTests/MeasurementTests.swift`

**Interfaces:**
- Both skip unless `AISWITCH_MEASURE=1`; append `test,timestamp,sample,seconds` to `AISWITCH_MEASURE_OUT` when set.
- Core: 20 snapshot captures without system footprints and 5 with them. App: 50 scratch-default preset publish/remove cycles and 10 refresh round trips.

- [x] **Step 1: Add sanity-only measurements**

Record positive durations but do not make performance targets CI assertions. Use scratch state and existing opt-in skip conventions.

- [x] **Step 2: Verify skip and opt-in paths**

```bash
swift test --filter MeasurementTests
mkdir -p .build/qualification
AISWITCH_MEASURE=1 AISWITCH_MEASURE_OUT="$PWD/.build/qualification/measure-smoke.csv" swift test --filter MeasurementTests
```

Expected: default skips; opt-in passes and writes positive samples from both suites.

- [x] **Step 3: Commit**

```bash
git add Tests/AISwitchCoreTests/MeasurementTests.swift Tests/AISwitchTests/MeasurementTests.swift
git commit -m "Add opt-in observation and action-latency measurements"
```

### Task 6: Verify the pre-qualification gate

**Files:** none.

- [x] **Step 1: Verify one clean candidate source state**

Run `git status --porcelain` and `git rev-parse HEAD`; stop on unrelated changes. Confirm build metadata `27.0`, `0.6.0`, build `13` or later, scope reconciliation, and build-12 read-only evidence.

- [x] **Step 2: Verify implementation gates**

Run both required guided-review regressions and `swift test`; expect PASS. Confirm `scripts/make-dmg.sh` exists from the release-support plan; do not run its credentialed path.

### Task 7: Open the protected qualification session

**Files:** ignored `$SESSION` evidence only.

- [ ] **Step 1: Build the exploratory candidate**

Run `./build.sh --no-install`; expect package/signature success. Do not replace `~/Applications/AI Switch.app`; installed build 11 is required for Task 16.

- [ ] **Step 2: Obtain session approval and capture state**

Owner approves the enumerated accessibility, Siri, permission, model, and sleep/wake checks. Run `./scripts/qualification/start-session.sh`, verify `SHA256SUMS`, and record `./scripts/qualification/measure-storage.sh "$SESSION" session-start`. Before any change, complete `initial-state.txt` with the app's notification/Launch at Login states and the owner's VoiceOver, Full Keyboard Access, dark mode, Increase Contrast, Reduce Motion, and accent settings; use read-only inspection and preserve Unknown when a value cannot be read.

- [ ] **Step 3: Exclude stray writers and launch**

Require zero existing AISwitch processes; the owner quits any known instance. Launch `build/AI Switch.app`, confirm one instance and writable recovery state. Do not kill an unexpected process.

### Task 8: Run accessibility and interface acceptance

**Files:** ignored screenshots/results/change log.

- [ ] **Step 1: VoiceOver**

Owner enables VoiceOver and traverses all five sections, both perspectives, Settings, guided review, export, and menu companion. Verify heading focus, row order, caveats, streaming/sampling focus stability, and restore focus. Record each result.

- [ ] **Step 2: Full Keyboard Access**

Owner enables FKA. Test Tab/Shift-Tab, focus rings, all command equivalents, focused Back, Escape/Return behavior, export save-panel return focus, and the previously failing Settings/menu traversal. Failures remain release defects unless the owner explicitly accepts a documented limitation.

- [ ] **Step 3: Guided review and appearance**

Verify all seven instructions against actual panes, verified links/path text, one announcement per save, sheet persistence over System Settings, expiry/conflict speech, minimum geometry, long content, dark mode, Increase Contrast, Reduce Motion, accents, and menu contrast.

- [ ] **Step 4: Restore settings**

Restore every accessibility/appearance setting to `initial-state.txt` and reconcile every change-log row.

### Task 9: Run supervised Siri mutation and recovery

**Files:** ignored results/change log; Task 4 is the automated anchor.

- [ ] **Step 1: Apply/readback/restore**

Record the initial value; re-read immediately before each mutation. Toggle through the app, verify stored readback and truthful functional caveat, then restore from History. Re-apply for subsequent checks.

- [ ] **Step 2: Conflict and ownership**

Change Siri externally, Refresh, and confirm Restore refuses to overwrite; exercise Keep Current. Open a second copy and verify read-only mutation gating while resource-release actions remain available; quit it.

- [ ] **Step 3: Crash rehearsal with separate approval**

With the backup verified and explicit owner approval, apply a change and terminate only the candidate app process. Relaunch and verify recovery survives without replay; restore manually. If declined, record Not established.

- [ ] **Step 4: Cleanup and restoration**

Verify Clear Resolved History preserves unresolved recovery, restore Siri to its initial value, and reconcile all rows. Do not corrupt the real journal by default.

### Task 10: Run permission acceptance

**Files:** ignored results/change log.

- [ ] **Step 1: Notifications**

Allow, deny, revoke, and re-approve through real UI. Verify truthful permission state, warning degradation, useful guidance, and no collapse into Off.

- [ ] **Step 2: Launch at Login**

Exercise registration/approval/revocation available from the exploratory package; record any installed-copy eligibility check as deferred to Task 15 rather than claiming it here.

- [ ] **Step 3: Restore and check boundaries**

Restore initial permission states. Confirm no Full Disk Access, profile, or administrator-termination path was requested.

### Task 11: Run inference and lifecycle acceptance

**Files:** ignored smoke/runtime/storage/results logs.

- [ ] **Step 1: Smoke both models**

Run `./scripts/smoke.sh --download` and `./scripts/smoke.sh --quality --download`, teeing logs into `$SESSION`. Expected: complete lifecycle PASS for both. Downloads are explicit and recorded.

- [ ] **Step 2: Sustained Qwen run**

Run at least 30 minutes and 20 packaged-app generations with `sample-runtime.sh "$SESSION" sustained 1800`. Record throughput/memory/UI behavior and review answer quality separately.

- [ ] **Step 3: Cancellation, unload, and assertions**

Measure Stop to settled Ready and Unload observations without guaranteed-reclamation claims. With Keep Awake enabled, read `pmset -g assertions` during work and after completion/cancellation; the process assertion must appear only during eligible work.

- [ ] **Step 4: Owner sleep/wake and quit checks**

Owner puts the Mac to sleep through the Apple menu with a model loaded, then wakes it; verify coherent state and no replay. Exercise quit-with-active-work and relaunch reconciliation. Never use persistent `pmset` settings.

### Task 12: Evaluate numerical operating budgets

**Files:** ignored `budgets.md`, measurement CSVs, results.

- [ ] **Step 1: In-process measurements**

Run `AISWITCH_MEASURE=1 AISWITCH_MEASURE_OUT="$SESSION/measure.csv" swift test --filter MeasurementTests`; record snapshot costs and action-feedback p50/p95 against 100 ms.

- [ ] **Step 2: Runtime measurements**

Capture 300-second visible Standard, visible Advanced-helper, and hidden samples. Evaluate idle CPU against under 1% of one core and cadence against 5/15/30-second behavior.

- [ ] **Step 3: Growth and energy**

Record memory/energy during idle and sustained inference, storage before/after, cancellation/release windows, and first-five versus last-five generation drift.

- [ ] **Step 4: Owner threshold gate**

For every category without an accepted target, record a proposed threshold and actual result; owner accepts or revises it before publication. Missing values remain Not established.

### Task 13: Resolve defects and authorize the final cut

**Files:** ignored decision record; fix tasks may modify code under a new reviewed plan amendment.

- [ ] **Step 1: Triage every failure**

Each failure gets a reviewed fix and focused rerun or an explicit owner-accepted preview limitation. No silent waiver.

- [ ] **Step 2: Recapture after changes**

Any code/resource change increments the build and reruns affected matrices. Final evidence must refer to the last candidate.

- [ ] **Step 3: Owner go/no-go**

Record approval for the final cut and exact commit SHA.

### Task 14: Produce the signed/notarized final artifact

**Files:**
- Modify: `build.sh`, `CHANGELOG.md`, `README.md` for final build/date/requirements/limitations/update/removal text
- Ignored `$SESSION/release-cut.txt` and signature/notary logs

- [ ] **Step 1: Finalize and commit the cut**

Finalize build number, changelog, Technical Preview requirements, qualified environment, manual update/recovery/uninstall behavior, and known limitations. Run `swift test` and `git diff --check`; commit only these intended files.

- [ ] **Step 2: Signing approval and build**

After explicit approval, run `SIGNING_IDENTITY='Developer ID Application: Habitusnet Consulting AG (B5A5D69S46)' ./build.sh --no-install`. Verify strict signature, bundle ID `ch.habitusnet.aiswitch`, expected version/build, and launch floor `27.0`.

- [ ] **Step 3: Final offline smoke**

Run `./scripts/smoke.sh` and `./scripts/smoke.sh --quality` with prepared files; both must pass against the signed resources.

- [ ] **Step 4: Notarization approval and submissions**

After explicit approval, run `NOTARY_PROFILE=habitusnet-notary ./scripts/notarize.sh`, then the release-support plan's `make-dmg.sh` with the same identity/profile. Record submission IDs, ticket/Gatekeeper results, DMG filename, and SHA-256.

- [ ] **Step 5: Recover interruptions safely**

If submission is interrupted, inspect `xcrun notarytool history` and `xcrun notarytool log <id>` with the profile; resume the existing submission rather than blindly resubmitting. Any later code/resource change requires a new candidate.

### Task 15: Validate the genuine Safari-downloaded artifact

**Files:** ignored `$SESSION/download-validation.md`.

- [ ] **Step 1: Staging-upload approval**

Owner uploads the exact DMG to the intended URL as an unannounced staging release.

- [ ] **Step 2: Download and verify identity**

Download through Safari to scratch. Assert `xattr -p com.apple.quarantine` exists and `shasum -a 256` equals the release-cut value; stop on mismatch.

- [ ] **Step 3: Mount, install to scratch, and open**

Use Finder to mount and drag-install to a scratch folder. Verify Gatekeeper first-open, clean launch, non-translocated running path, truthful Launch at Login eligibility, and notification/login-item states.

- [ ] **Step 4: Walk the workspace**

Inspect all five sections with live readings. This is the downloaded-artifact sanity pass; it does not replace earlier matrices.

### Task 16: Validate the real build-11 upgrade and removal documentation

**Files:** ignored `$SESSION/upgrade-validation.md`, archived previous app, storage rows.

- [ ] **Step 1: Capture build 11 before replacement**

Confirm the original installed build 11 is still present. Launch it and record journal/recovery counts, baseline presence, preferences, and models. Archive the app into `$SESSION/archive/` and run `./scripts/qualification/measure-storage.sh "$SESSION" pre-upgrade`.

- [ ] **Step 2: Owner-approved replacement**

Install the Task 15 DMG over `~/Applications/AI Switch.app` through Finder after explicit approval.

- [ ] **Step 3: Verify preservation and permissions**

Assert journal/unresolved recovery, baseline without false changes, perspective/warnings/presets/library location, and models survive. Confirmed settings start empty because build 11 had none. Prove legacy preference migration does not rerun by preserving a deliberately divergent current-domain value. Recheck notification and Launch at Login approval/denial states.

- [ ] **Step 4: Owner-approved removal walkthrough**

Restore desired Siri state first, quit, remove the app, and verify app data/models remain as documented. Reinstall the final copy or restore the owner's chosen state and reconcile the change log.

### Task 17: Close the session and publish sanitized evidence

**Files:**
- Modify: `docs/VALIDATION.md`, `README.md`, `docs/IMPLEMENTATION_PLAN.md`
- Verify consistency: `CHANGELOG.md`, `docs/DECISIONS.md`, `docs/DESIGN.md`, `docs/PRODUCT.md`, `docs/PRD.md`, `AGENTS.md`, `CLAUDE.md`, `docs/designs/ai-settings-map.md`

- [ ] **Step 1: Reconcile and obtain sign-off**

Every change-log row has a restoration or owner-approved retained state. Reverify backup integrity. Count Pass/Fail/Not established; no unresolved failure without an owner-accepted limitation. Owner signs off.

- [ ] **Step 2: Record public evidence**

Write exact environment, commit, version/build, app/DMG checksums, notarization IDs, methods, numerical results, failures/dispositions, and Not established list into `docs/VALIDATION.md`. Fill README version/build/date/SHA-256 and verify all spec-10 statements. No private content.

- [ ] **Step 3: Consistency sweep and commit**

Check all listed docs for stale support/readiness claims; update only files with actual inconsistencies and stage exactly those files. If the sweep changes additional listed docs, add those explicit paths to the commit and review the cached diff.

```bash
git add docs/VALIDATION.md README.md docs/IMPLEMENTATION_PLAN.md
git diff --cached --stat
git commit -m "Record technical preview qualification evidence"
```

### Task 17A: Build the project website

Added by the owner on 2026-11-10: the project website is part of the release plan. It serves as the spec-10 download, privacy, and support destinations.

**Files:**
- Create: `site/` (static pages and assets). No deploy workflow and no `CNAME` file: Cloudflare Pages builds from the repository itself.
- Modify: `README.md` (link to the site), `docs/DECISIONS.md` (record the domain and hosting choices)

**Owner decisions (may change later):**
- Domain: `https://aiswitch.toolman.ch/` (owner, 2026-11-13). It replaces the earlier default `https://habitusnet.github.io/ai-tweak-switch/`.
- Hosting (owner, 2026-11-14): Cloudflare Pages, like every `toolman.ch` site. A Git-connected Pages project (planned name `aiswitch-toolman`) on this repository, in the Habitusnet Cloudflare account: production branch `main`, output directory `site`, no build command, preview deployments off. The Cloudflare Workers & Pages GitHub app is already installed on the habitusnet organization. Pages builds from a private repository, so the site does not require the repository to be public.
- Deploy gate (owner, 2026-11-14): merging to `main` is the approval. Every merge that touches `site/` publishes the site; there is no separate deploy step. Anything not yet true for the published build stays out of `site/` until it is.
- DNS: `toolman.ch` is on Cloudflare DNS since 2026-11-14. The `aiswitch` record is created by Cloudflare when the custom domain is attached to the Pages project; nothing points at the name before that, so it cannot be claimed by anyone else. No GitHub organization domain verification is needed. The toolman-ch work (`/Users/groot/github/toolman-ch`) creates the project and attaches the domain once `site/` is on `main`.
- DMG download (owner, 2026-11-14): decided later, by Task 18. The options are the GitHub Release for the version (public only once the repository is public) or Cloudflare R2 on a `toolman.ch` subdomain such as `downloads.toolman.ch`.

**Defaults (Claude's calls, to confirm in Step 1):**
- Static HTML and CSS built by hand, readable without JavaScript, following the app's design language in `docs/DESIGN.md`, with light and dark appearance.
- No analytics, cookies, external fonts, or CDNs, consistent with the app's no-analytics promise. Everything is served from the site itself.
- The pages live in `site/` rather than `docs/`, because `docs/` holds the internal documents. Cloudflare Pages publishes `site/` as it is.
- The name and icon are used as `TRADEMARKS.md` describes.

- [ ] **Step 1: Agree content and structure**

Brainstorm with the owner (superpowers:brainstorming), then write a short design: page list, copy outline, and screenshot list. Expected pages are Home, Download, Privacy, and Support. Owner approves before anything is built.

- [ ] **Step 2: Capture screenshots**

Capture from a clean demo macOS account with no personal tools, models, history, or paths. The owner checks every image by eye before it is committed. Images go in `site/` and are reused by `README.md`.

- [ ] **Step 3: Build the site**

- **Home:** what AI Switch does in Standard and Advanced, what it won't do, screenshots, and Technical Preview status.
- **Download:** requirements and the qualified environment, version, build, release date, SHA-256, manual update steps, and Gatekeeper first-launch notes, all copied from the Task 17 record.
- **Privacy:** what the app stores and where, what leaves the Mac (model downloads and opt-in harness checks only), and that the site itself collects nothing.
- **Support:** GitHub issues, `SECURITY.md` for vulnerabilities, recovery and uninstall guidance, and known limitations.

Keyboard and VoiceOver navigation work. The pages read correctly at phone width. Every link resolves. Nothing the site says goes beyond `docs/VALIDATION.md`.

- [ ] **Step 4: First publish**

The merge that first adds `site/` to `main` publishes it (owner: merge = approval). Then the Pages project is created and the custom domain attached. Verify that `aiswitch.toolman.ch` resolves to the Pages project, that the certificate is valid and HTTP redirects to HTTPS, that preview deployments are off, and that every spec-10 statement is present. The download link stays disabled until Task 18 Step 2.

### Task 18: Complete external publication gates

**Files:** none; the website is built in Task 17A.

- [ ] **Step 1: Destinations**

The Task 17A website provides the support, privacy, and download destinations. Verify they are reachable and show the approved requirements, version/date, checksum, limitations, manual update, and recovery/uninstall guidance.

- [ ] **Step 2: Publish the staged download**

Archive the previous destination artifact and make the validated DMG public only with explicit owner approval.

- [ ] **Step 2a: Publish the Homebrew cask** (plan: `docs/superpowers/plans/2026-11-18-homebrew-cask.md`)

Once the DMG's public URL works: check that the DMG's name matches the app's `CFBundleShortVersionString`, run `scripts/make-cask.sh "build/AI Switch-<version>.dmg" <public URL>` and `scripts/tests/cask-audit.sh packaging/homebrew/ai-switch.rb`, and confirm the cask's `sha256` equals the release-cut value on `download.html`. Commit `packaging/homebrew/ai-switch.rb`, then, with owner approval, copy it to `Casks/ai-switch.rb` in the public `habitusnet/homebrew-tap` repository. `brew fetch --cask habitusnet/tap/ai-switch` must then download the file and pass its checksum.

- [ ] **Step 3: Repository visibility**

Required if the DMG is downloaded from the GitHub Release, which is public only once the repository is; optional if it is served from Cloudflare R2 (the DMG host is decided by this task). Change visibility only with separate owner approval, then turn on private vulnerability reporting and secret scanning (dismiss the `ghp_abcd…` test fixture as used in tests).

- [ ] **Step 4: Announce**

Only after the previous steps, with explicit owner approval. Announce as Technical Preview with the exact qualified environment and limitations; do not claim broad release qualification.
