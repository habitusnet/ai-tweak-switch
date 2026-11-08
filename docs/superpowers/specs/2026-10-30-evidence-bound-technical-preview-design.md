# AI Switch Evidence-Bound Technical Preview

Date: 2026-10-30
Status: Approved by the owner on 2026-11-08 (design approved in conversation on 2026-10-30)

## 1. Purpose and success criteria

AI Switch will move from owner alpha to a technical public preview by finishing the already planned build-13 guided-review work, freezing feature scope, and qualifying the exact downloadable artifact on one explicitly supported environment.

The preview is ready only when:

- Build 12's remaining packaged-app checks are complete.
- Build 13's guided review and confirmed-settings behavior are implemented and tested.
- No features beyond the frozen scope are added; subsequent changes address release-blocking defects or qualification findings.
- The public requirements match the environment actually qualified.
- Live accessibility, mutation/recovery, inference-lifecycle, and numerical-budget evidence is recorded.
- The final Developer ID-signed, notarized, stapled DMG passes a genuine Safari-downloaded installation and upgrade test.
- Support, privacy, and download destinations are available.
- Public documentation states the verified behavior and remaining limitations without claiming broad release qualification.

A green unit suite or successful notarization alone is not release evidence.

## 2. Chosen approach and tradeoff

Use an **Evidence-Bound Technical Preview**.

The alternative of qualifying macOS 14+ and Intel monitoring before release is rejected for this preview because it requires additional hardware and a substantially larger validation matrix. Keeping macOS 14+ launchable while qualifying only macOS 27 is also rejected because it creates ambiguous expectations for settings readings, Siri writes, recovery, and settings links.

The chosen approach intentionally excludes older Apple-silicon Macs, including machines where monitoring might partially work, in exchange for a narrow and defensible public contract.

## 3. Scope and non-goals

### Included

- Remaining build-12 acceptance work.
- Build-13 guided review and `confirmed-settings.json`.
- Signed/notarized DMG tooling.
- Packaged-app accessibility and appearance qualification.
- Supervised Siri mutation, failure, conflict, and recovery qualification.
- Notification and Launch at Login permission qualification.
- Final-model smoke and sustained inference checks.
- Numerical operating-budget measurements.
- Browser-downloaded artifact, upgrade, and removal-documentation checks.
- Public support, privacy, download, and release documentation.

### Excluded

- New exposure readers, OS controls, tuning recipes, modalities, or concurrent inference sessions after build 13.
- General multi-action dependency planning for this preview.
- Administrator helper termination.
- Automatic reclamation, arbitrary shell execution, or a privileged daemon.
- Full Disk Access requests, profile modification, private asset-reset APIs, or protected model deletion.
- Exposure-report export and additional configuration-profile metadata.
- Automatic updates and App Store distribution.
- Intel or pre-macOS-27 public support.

`IMPLEMENTATION_PLAN.md` must be reconciled with this scope so the general dependency planner is not left ambiguously classified as a preview blocker.

## 4. Support contract

### Qualified environment

- macOS 27.0.1 (`26A434`)
- Apple silicon, arm64
- Mac17,4 with 24 GB RAM
- Xcode 27 / Swift 6.4

### Advertised requirement

AI Switch requires a Mac with Apple silicon running macOS 27.0 or later. It does not launch on earlier macOS versions or Intel Macs. It is developed and qualified on the exact environment above. On later macOS versions, the existing unverified-version notice remains authoritative; readings are not represented as reviewed merely because the app launches.

Local AI inference additionally uses the Metal GPU built into Apple silicon. Other features do not require a model installation.

### Build metadata

- Set `LSMinimumSystemVersion` in `build.sh` to `27.0` for public artifacts.
- Keep `Package.swift` at the macOS 14 compilation floor for development and CI.
- Document the distinction between the compilation floor and the packaged app's launch floor so a later cleanup does not silently widen support.
- Proposed version sequence: 0.5.0 build 12 for the settings map and 0.6.0 build 13 for guided review. Increment the build number for qualification fixes; never reuse build 11 for new content.

## 5. Build-12 prerequisites

Before build-13 work is considered release-ready:

- Inspect the new Privacy and Overview layouts in the packaged app.
- Verify every settings-pane path and every enabled direct link on screen. Unverified links must continue to open System Settings with path text rather than pretending to deep-link.
- Load the owner's real v1 exposure baseline and confirm no false change flood.
- Record keyboard, VoiceOver, minimum-width, and appearance acceptance in `VALIDATION.md`.
- Ship the conditional Siri AI enabled reader only if the owner's real toggle changes the candidate value as designed. Otherwise omit it without blocking the preview.

The DMG script may be implemented and locally tested in parallel, but its credentialed path remains a release-gate action after build 13.

## 6. Build-13 architecture

### 6.1 Core storage

Add `Sources/AISwitchCore/ConfirmedSettings.swift` with a versioned, Codable, Sendable value type.

Each answer contains:

- Stable `ExposureReaderID`; never a display label.
- Boolean value. The per-app App Access row maps Yes/No to true/false for storage only.
- Answer date.
- Non-nil macOS build captured when the answer is saved.

The file is named `confirmed-settings.json` and resides beside the exposure baseline in the app-owned recovery-data directory.

Use the existing `AppDataFile` behavior for:

- Atomic writes.
- Directory mode 0700 and file mode 0600.
- Symlink and non-regular-file rejection.
- Owner UID and schema-version validation.
- Fail-closed decoding.

Unknown reader IDs are ignored rather than failing the entire file. Version 1 is the initial schema; unsupported versions fail closed.

Confirmed answers are app data, not operation records. Saving or withdrawing an answer does not create an `OperationRecord`.

### 6.2 Answer resolution

Answer resolution occurs at read time against the current macOS build:

- Matching build and no observed value: use the confirmed answer.
- Build mismatch: retain the answer on disk but treat it as expired and unusable.
- Unreadable current build: every answer is unusable and new saves are blocked.
- Observed value equal to an answer: display the observed reading normally.
- Observed value different from an answer: display the observed reading with a conflict caption containing the confirmation date.
- No answer and no observation: preserve Needs checking / Unknown semantics.

An expiry callout uses the latest answer date. Observed readings always win over confirmed answers.

Add stable review instructions to the existing reader metadata for each of the seven `needsUserCheck` readers. Instruction wording must be checked against the actual panes during packaged-app acceptance.

### 6.3 AppModel state and actions

`AppModel` owns:

- An injectable current-OS-build reader.
- Published confirmed settings or an unavailable state.
- A user-visible confirmed-settings problem message.
- The resolved confirmed-reader set used by `ExposureSummary`.
- The current guided-review session and its session-only visited set.

Loading confirmed settings shares the exposure/baseline startup path and occurs off the main actor. A load failure leaves observed readings intact and all answer-dependent rows unresolved.

Confirm and withdraw actions:

- Require writable app state and a readable OS build.
- Mutate a copy and save it off the main actor.
- Publish the new state only after a successful save.
- Return failure without advancing the review when saving fails.
- Never block Stop, Unload, or Clear Conversation resource-release behavior.

After an unreadable file, the next successful answer writes a fresh file containing the answers known to the new session. The app does not merge with or attempt to reinterpret unreadable content. The UI states that answering again replaces the unreadable saved answers.

### 6.4 Guided-review session semantics

The review steps are the existing seven manual-check readers in stable map order.

- Closing and reopening the sheet during one app run resumes at the first unvisited step.
- If every step was visited but some remain unresolved, resume at the first unresolved step.
- After app relaunch, visited state is empty; resume at the first step without a live saved answer.
- Back navigates without discarding an already saved answer.
- Skip marks the current step visited without saving an answer.
- Not sure on an unanswered step marks it visited and advances without writing.
- Not sure on a previously answered step withdraws the answer, saves successfully, and only then advances.
- Done for Now closes the sheet without pretending review is complete.

The session state lives in the app target, not in Core, and is never persisted.

### 6.5 Interface

Add `Sources/AISwitch/GuidedReviewView.swift` containing the Privacy entry and native review sheet. Insert the entry after the settings-map groups and before AI asset folders on disk. The focused-pane drill-in does not acquire a second review entry.

The entry shows remaining and confirmed counts plus expiry, conflict, unreadable-build, or storage-problem messaging when applicable. It is disabled with a concrete reason when answers cannot be saved.

Each sheet step provides:

- Setting name and plain-language instruction.
- Current observation/confirmation state and limitations.
- A verified Settings link when available; otherwise readable path text.
- On/Off or Yes/No answer controls.
- Not sure, Back, Skip, and Done for Now.

Accessibility behavior:

- Move accessibility focus to the step heading when the sheet or a new step appears.
- Provide logical Tab order and visible focus.
- Escape means Done for Now; Return never submits an answer.
- Announce a saved answer once through the existing status-announcement path.
- Keep the sheet mounted when opening System Settings so returning preserves the step.
- Wrap long content and stack actions at the 840-point minimum content width.
- Use the existing reduced-motion-aware transition idiom.

`ExposureViews` gains confirmed provenance and conflict presentation without changing the observed value's primary position.

`previewExport()` may include reader IDs, answer values, dates, and OS build. It must continue to exclude prompts, responses, transcript text, filesystem paths, and detailed private errors.

## 7. Build-13 failure and acceptance tests

Add XCTest coverage for:

- Confirmed-settings round trip.
- Expiry on OS-build change.
- Fail-closed behavior on an unreadable build.
- Unknown reader IDs.
- Observed-value precedence and conflict state.
- Corrupt, unsupported-version, symlink, and foreign-owned files using existing storage-test patterns.
- Failed answer and withdrawal saves without in-memory publication or review advancement.
- Replacement after an unreadable file through a successful new answer.
- Guided-review resume, Skip, Back, Not sure, and withdrawal.
- Summary bucket wiring.
- Diagnostic-export inclusion and existing privacy exclusions.
- Entry disabled reasons and accessibility strings.

Required named regressions include:

- `testConfirmedAnswersExpireOnBuildChangeAndLoseToObserved`
- `testGuidedReviewResumesAtFirstUnansweredRow`

Packaged-app acceptance covers VoiceOver speech, full keyboard traversal, pane instructions and links, appearance variants, minimum width, expiry presentation, and conflict presentation. Fixture renders alone do not close these checks.

## 8. Live qualification design

Qualification applies only to the environment in section 4. Exploratory runs may identify defects, but final evidence must be recaptured against the exact release candidate after the last code change.

### 8.1 Preparation and state protection

Before OS-changing checks:

- Record Siri preference, notification/login-item states, relevant accessibility and appearance settings, running app instances, artifact versions, and free disk space.
- Back up `~/Library/Application Support/AI Switch/` to a timestamped mode-0700 location and create a SHA-256 manifest.
- Ensure no second AI Switch instance unexpectedly owns the journal.
- Maintain a change log with every OS-visible modification, before/after values, timestamp, and restoration step.

No accessibility setting, Siri preference, permission, sleep state, or installed-app change occurs without the owner present and approving that qualification session.

### 8.2 Accessibility and interface

Human-verified checks include:

- VoiceOver over all five sections in both perspectives, Settings, guided review, diagnostic export, and menu-bar companion.
- Full Keyboard Access and Tab/Shift-Tab traversal, focus rings, command equivalents, focused Back, sheet Escape/Return behavior, and return focus.
- Retest the unresolved Settings/menu keyboard-focus behavior. A failure means the keyboard gate remains open until fixed or explicitly accepted as a documented preview limitation by the owner.
- Task-heading announcements, row order, caveats, streaming announcements, and sampling that does not steal reading focus.
- Minimum window size, long content, dark mode, Increase Contrast, Reduce Motion, accent variants, and menu material contrast.

### 8.3 Siri mutation and recovery

Supervised live checks include:

- Apply, stored-value readback, and eligible restoration.
- External-change conflict and Keep Current behavior.
- Second-instance write exclusion with resource-release actions still available.
- Crash/relaunch after an applied change and recovery without blind replay.
- Recovery-preserving Clear Resolved History.
- Truthful distinction between stored readback and functional Siri behavior.

Add deterministic integration failure injection at these boundaries:

- After durable journal intent and before mutation.
- After mutation and before verification.
- During restoration.
- During migration with unresolved recovery present.

Corrupting the owner's real journal is not required. Fail-closed corruption behavior is tested in isolated storage. Any optional live corruption rehearsal requires a verified backup and separate explicit owner approval.

### 8.4 Permissions

Exercise notification and Launch at Login approval, denial, revocation, and re-approval from the installed final copy. Verify that observation and guidance remain useful after denial and that permission states are not collapsed into Off.

Do not request Full Disk Access, modify profiles, or invoke administrator termination.

### 8.5 Inference and lifecycle

Against the final packaged resources:

- Run SmolLM2 and Qwen real-model prepare/validate/load/generate/reset/cancel/unload/reload smoke lifecycles.
- Run a sustained Qwen session of at least 30 minutes and 20 generations, recording throughput, memory, UI responsiveness, failures, and answer-quality review separately from performance observations.
- Measure Stop to settled Ready state and Unload resource-release observations without promising that aggregate macOS memory immediately drops.
- Verify the process-scoped idle-sleep assertion appears only during eligible work and disappears after completion or cancellation.
- Exercise actual sleep/wake with a model loaded, quit-with-active-work behavior, and interrupted-work reconciliation.

### 8.6 Numerical budgets

Measure on the named machine with method and workload recorded:

- Idle CPU and helper-sampling cadence in visible, Advanced-helper, and hidden states.
- Visible action-feedback latency.
- Snapshot/probe cost.
- App memory and energy/battery behavior during idle and inference.
- Cancellation and resource-release windows.
- Journal, baseline, confirmed-settings, and history growth/pruning.
- Sustained-run memory/throughput drift.

Evaluate the accepted provisional targets of under 1% of one CPU core while idle and visible feedback within 100 ms. For categories without an accepted target, record an explicit proposed threshold and measured result; the owner must accept or revise that threshold before publication. Missing measurements cannot become implied guarantees.

### 8.7 Evidence handling

Scripts cover tests, signatures, smoke runs, process/cadence sampling, and numerical measurements. Humans cover VoiceOver, keyboard traversal, appearance, permission dialogs, System Settings changes, sleep/wake, and visual acceptance.

Raw evidence belongs under ignored `.build/qualification/`. Sanitized results go into `VALIDATION.md`, including environment, exact artifact, method, numbers, failures, and a Not established list. Published evidence excludes prompts, responses, private paths, and detailed sensitive errors.

## 9. Release tooling and artifact validation

### 9.1 DMG script

Add `scripts/make-dmg.sh` to:

- Support `--help`.
- Refuse an app whose notarization ticket is not stapled.
- Stage the stapled app and an `/Applications` symlink.
- Create a compressed DMG named with the release version.
- Sign it with `SIGNING_IDENTITY` and notarize with `NOTARY_PROFILE`.
- Staple and validate the DMG ticket.
- Print the DMG SHA-256 for the download page.

Test help and unstapled-app refusal without credentials. Signing and notarization require separate release approval.

### 9.2 Final release cut

After qualification fixes:

- Finalize version/build, changelog, requirements, release notes, and documentation together.
- Run the full test suite, release build, strict signature verification, and final-model smoke checks.
- Developer ID-sign and notarize the app.
- Build and notarize the DMG from the exact stapled app.
- Record both notarization submissions, ticket validation, Gatekeeper results, artifact identity, and checksum.

Any later code or resource change invalidates the final artifact evidence and requires a new candidate.

### 9.3 Genuine browser-download validation

Upload the final DMG to its intended download URL as an unannounced staging release. Before public announcement:

- Download it through Safari to a scratch location.
- Verify the browser-applied quarantine attribute and checksum.
- Mount the DMG, install through Finder, and confirm first-open/Gatekeeper behavior.
- Verify the installed copy is not translocated and Launch at Login reports its truthful installed eligibility.
- Walk all five sections with live readings.
- Exercise the actual upgrade from installed build 11, preserving journal, exposure baseline, confirmed settings where applicable, preferences, models, and unresolved recovery.
- Verify notification and Launch at Login re-approval and confirm legacy preference migration does not rerun.
- Archive the previous release before replacing it.
- Verify removal documentation: restore desired Siri settings first, quit, remove the app, and understand that app data/models remain unless separately removed.

A locally attached quarantine attribute is not a substitute for this Safari-downloaded test.

## 10. Publication requirements

Before announcement, the owner must provide support, privacy, and download destinations. These are external release gates; the design does not invent URLs.

The download page and README must state:

- Technical Preview status.
- Exact requirements and qualified environment.
- Version, build, release date, and SHA-256.
- Manual signed-update process; no automatic updater.
- Data/recovery and uninstall behavior.
- Known limitations and unverified environments.

Repository publication is optional if an appropriate public download page exists. Uploading artifacts, changing repository visibility, and announcing the preview are separate externally visible owner approvals.

## 11. Documentation updates

Keep the following consistent with implemented and verified behavior:

- `README.md`
- `CHANGELOG.md`
- `DECISIONS.md`
- `IMPLEMENTATION_PLAN.md`
- `VALIDATION.md`
- `DESIGN.md`
- `PRODUCT.md`
- `PRD.md`
- `AGENTS.md`
- `CLAUDE.md`
- `docs/designs/ai-settings-map.md`

Historical validation entries remain historical. Current support and readiness statements must not contradict them by selectively quoting superseded open or completed items.

## 12. External approval gates

The following are not implicitly authorized by implementing this specification:

- Enabling or changing VoiceOver, Full Keyboard Access, appearance, Siri, notification, login-item, or sleep state during live qualification.
- Crash/failure rehearsals affecting the owner's real app data.
- Developer ID signing and Apple notarization submissions.
- Replacing the installed app.
- Uploading artifacts or changing repository visibility.
- Publishing support/privacy destinations or announcing the preview.

Local implementation, isolated tests, read-only measurements, and credential-free script checks may proceed under the implementation plan once this specification and plan are approved.

## 13. Assumptions

- One qualification machine is available; no broader hardware matrix is implied.
- Build 13 is the last planned feature build before the preview.
- The general dependency planner and elevated reclamation are formally outside preview scope.
- The owner will be present for interactive qualification and will choose the external publication destinations.
- The existing Developer ID identity and notary profile remain valid, but their use requires the approval gates above.
- The exact final build number may exceed 13 if qualification requires fixes; artifact identity, not the proposed number alone, controls the evidence chain.
