# Guided Review Implementation Plan

**Status:** Approved by the owner on 2026-11-08.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Complete build 13 with persistent confirmed answers for the seven unreadable settings and an accessible guided-review sheet.

**Architecture:** Store a versioned `ConfirmedSettings` value beside the exposure baseline through `AppDataFile`. Resolve answers in Core against the current OS build and observed readings, keep review-session state ephemeral in the app target, and publish answer changes only after successful saves. Observed values always remain primary.

**Tech Stack:** Swift 5 language mode, Swift tools 6.3, SwiftUI/AppKit, Foundation, XCTest. No new dependencies.

**Spec:** `docs/superpowers/specs/2026-10-30-evidence-bound-technical-preview-design.md`, especially sections 5–7.

## Global Constraints

- `confirmed-settings.json` is app data, not an operation record; confirm/withdraw never creates an `OperationRecord` or sets `AppModel.busy`.
- Preserve exposure sources as read-only, `nil` as Unknown, and observed readings as primary over answers.
- Storage uses `AppDataFile`: atomic writes, 0700 directory, 0600 file, symlink/non-regular-file/UID/version rejection, and fail-closed decoding.
- Session/visited state is never persisted. Export may contain reader IDs, values, dates, and OS build, never prompts, responses, transcripts, paths, or detailed private errors.
- Test conventions: temporary directories, `scratchDefaults()`, `automaticMonitoring: false`, and existing async `wait` helpers. Use whole-second dates with `.iso8601` encoding.
- **Execution precondition:** the existing build-12 working-tree changes must be reviewed and committed by their owning effort before tasks stage shared files. At every task start, run `git status --short`; if a target file was already dirty, stop and coordinate. Never use `git add -A` or `git commit -a`.
- This plan permits local builds, isolated tests, and read-only packaged inspection only. Live accessibility/OS changes belong to `2026-10-30-preview-qualification.md`; versions and DMG tooling belong to `2026-10-30-release-support-and-dmg.md`.

## Review Focus

1. Reader-set drift: steps, instructions, and summary must share the seven `needsUserCheck` readers; pinned by Tasks 3 and 6 completeness tests.
2. Confirm before initial load: a late load must not overwrite a newer answer; pinned by `testConfirmIsBlockedUntilConfirmedSettingsFinishLoading` in Task 5.
3. App Access Yes/No inversion: Yes stores `true`, No stores `false`; pinned by Task 3.
4. ISO-8601 fractional-date loss: round-trip tests use whole-second dates in Task 2.
5. Unreadable-file merge: the next save starts only from answers known to the new session; pinned by Task 5.

---

### Task 1: Establish build-12 baseline evidence

**Files:**
- Modify: `VALIDATION.md`

**Interfaces:**
- Consumes: current build-12 UI, `ExposureMapTests.testRealBaselineLoads`, `build.sh`.
- Produces: read-only baseline evidence; live accessibility remains a qualification dependency.

- [ ] **Step 1: Run baseline checks**

Run `swift test` and `./build.sh --no-install`. Expected: zero test failures; package and strict ad-hoc signature verification pass. Stop on failure.

- [ ] **Step 2: Inspect without changing OS state**

Open `build/AI Switch.app`; inspect Overview and Privacy in both perspectives at default and minimum sizes. Follow every settings control without changing settings: only a verified URL may deep-link; all others open System Settings and show accurate path text. Quit the app.

- [ ] **Step 3: Load the real baseline read-only**

Run `AISWITCH_BASELINE_DIR="$HOME/Library/Application Support/AI Switch" swift test --filter testRealBaselineLoads`. Expected: PASS with no false change flood. Record version and change count without private paths in committed evidence.

- [ ] **Step 4: Record and commit evidence**

Append test/package/layout/link/baseline results to `VALIDATION.md`. State that VoiceOver/FKA/appearance checks remain for final qualification and that no unvalidated Siri AI reader ships.

```bash
git add VALIDATION.md
git commit -m "Record build-12 packaged-app prerequisite evidence"
```

### Task 2: Add ConfirmedSettings storage

**Files:**
- Create: `Sources/AISwitchCore/ConfirmedSettings.swift`
- Create: `Tests/AISwitchCoreTests/ConfirmedSettingsTests.swift`

**Interfaces:**
- Consumes: `AppDataFile.load(_:from:versions:decoder:)`, `AppDataFile.save(_:to:)`, `ExposureReaderID`.
- Produces:

```swift
public struct ConfirmedSettings: Codable, Equatable, Sendable {
    public struct Answer: Codable, Equatable, Sendable {
        public let value: Bool
        public let answered: Date
        public let osBuild: String
        public init(value: Bool, answered: Date, osBuild: String)
    }
    public static let version = 1
    public static let acceptedVersions: Set<Int> = [1]
    public let version: Int
    public let uid: UInt32?
    public private(set) var answers: [ExposureReaderID: Answer]
    public init()
    public mutating func set(_ reader: ExposureReaderID, value: Bool, answered: Date, osBuild: String)
    public mutating func withdraw(_ reader: ExposureReaderID)
    public func answer(for reader: ExposureReaderID) -> Answer?
    public static func fileURL(in directory: URL) -> URL
    public static func load(from directory: URL) throws -> ConfirmedSettings?
    public func save(to directory: URL) throws
}
```

- [ ] **Step 1: Write failing storage tests**

Add `testConfirmedSettingsRoundTrip`, `testConfirmedSettingsIgnoresUnknownReaderIDs`, and `testConfirmedSettingsFailClosedOnCorruptUnsupportedSymlinkAndForeignFiles`. Core assertions:

```swift
XCTAssertNil(try ConfirmedSettings.load(from: emptyDirectory))
XCTAssertEqual(try ConfirmedSettings.load(from: directory), settings)
XCTAssertEqual(loaded.answers, settings.answers) // unknown raw ID omitted
XCTAssertThrowsError(try ConfirmedSettings.load(from: corruptDirectory))
XCTAssertThrowsError(try ConfirmedSettings.load(from: unsupportedVersionDirectory))
XCTAssertThrowsError(try ConfirmedSettings.load(from: foreignUIDDirectory))
XCTAssertEqual(try Data(contentsOf: symlinkTarget), originalTargetData)
```

Also assert file mode `0o600`, directory mode `0o700`, and withdrawal removes only the requested reader.

- [ ] **Step 2: Verify failure**

Run `swift test --filter ConfirmedSettingsTests`. Expected: compile failure because `ConfirmedSettings` does not exist.

- [ ] **Step 3: Implement storage**

Mirror `ExposureBaseline`: encode answers by raw reader ID, ignore unknown IDs while decoding, use `.iso8601` dates and `[.prettyPrinted, .sortedKeys]`, and delegate protected persistence to `AppDataFile`. Missing file returns `nil`; malformed existing data throws.

- [ ] **Step 4: Verify and commit**

Run `swift test --filter ConfirmedSettingsTests`; expect 3 passing tests.

```bash
git add Sources/AISwitchCore/ConfirmedSettings.swift Tests/AISwitchCoreTests/ConfirmedSettingsTests.swift
git commit -m "Add protected confirmed-settings storage"
```

### Task 3: Resolve answers and add review metadata

**Files:**
- Modify: `Sources/AISwitchCore/ConfirmedSettings.swift`
- Modify: `Sources/AISwitchCore/ExposureMap.swift`
- Test: `Tests/AISwitchCoreTests/ConfirmedSettingsTests.swift`

**Interfaces:**
- Produces:

```swift
public enum ConfirmedResolution: Equatable, Sendable {
    case none
    case confirmed(value: Bool, answered: Date)
    case expired(answered: Date)
    case unreadableBuild(answered: Date)
    case conflict(answered: Date)
    public var confirmedValue: Bool? { get }
    public var answeredDate: Date? { get }
}
extension ConfirmedSettings {
    public func resolve(_ reader: ExposureReaderID, observed: Bool?, currentBuild: String?) -> ConfirmedResolution
}
extension ExposureReaderID {
    public var reviewInstruction: String? { get }
    public var answerLabels: (yes: String, no: String) { get }
}
```

Resolution order: no answer → `.none`; observed equal → `.none`; observed different → `.conflict`; nil current build → `.unreadableBuild`; different answer build → `.expired`; otherwise `.confirmed`.

- [ ] **Step 1: Write failing resolution/metadata tests**

Add the required `testConfirmedAnswersExpireOnBuildChangeAndLoseToObserved`, `testEveryManualCheckReaderHasAReviewInstruction`, and `testAppAccessAnswersMapYesNoToTrueFalseForStorageOnly`:

```swift
XCTAssertEqual(settings.resolve(.writingTools, observed: nil, currentBuild: "26A434"), .confirmed(value: true, answered: answered))
XCTAssertEqual(settings.resolve(.writingTools, observed: nil, currentBuild: "26B999"), .expired(answered: answered))
XCTAssertEqual(settings.resolve(.writingTools, observed: nil, currentBuild: nil), .unreadableBuild(answered: answered))
XCTAssertEqual(settings.resolve(.writingTools, observed: false, currentBuild: "26B999"), .conflict(answered: answered))
XCTAssertEqual(ExposureReaderID.allCases.filter(\.needsUserCheck).count, 7)
XCTAssertEqual(ExposureReaderID.appAccess.answerLabels.yes, "Yes")
XCTAssertEqual(ExposureReaderID.writingTools.answerLabels.yes, "On")
```

Assert every reader has a non-empty instruction exactly when `needsUserCheck` is true.

- [ ] **Step 2: Verify failure and implement**

Run `swift test --filter ConfirmedSettingsTests`; expect missing-member compile failures. Implement the resolution order and metadata. Use these instructions:

- Notification Summaries: System Settings › Notifications › Summarize Notifications.
- Mail Summaries: Mail › Settings, message summaries and smart replies.
- Safari Summaries: Safari › Settings, webpage summaries.
- Writing Tools and Image Creation: Screen Time › Content & Privacy › Intelligence & Siri, respective allowed controls.
- Apple Intelligence Report: Privacy & Security › Apple Intelligence Report.
- App Access: Apple Intelligence & Siri, apps Siri can learn from.

Only `.appAccess` uses Yes/No; all others use On/Off.

- [ ] **Step 3: Verify and commit**

Run `swift test --filter ConfirmedSettingsTests`; expect 6 passing tests.

```bash
git add Sources/AISwitchCore/ConfirmedSettings.swift Sources/AISwitchCore/ExposureMap.swift Tests/AISwitchCoreTests/ConfirmedSettingsTests.swift
git commit -m "Resolve confirmed answers and add review instructions"
```

### Task 4: Load answers and wire summaries in AppModel

**Files:**
- Modify: `Sources/AISwitch/AppModel.swift`
- Create: `Tests/AISwitchTests/GuidedReviewTests.swift`

**Interfaces:**
- Produces:

```swift
init(..., osBuild: @escaping @Sendable () -> String? = { SystemSettings.osBuild() })
@Published private(set) var confirmedSettings: ConfirmedSettings?
@Published private(set) var confirmedSettingsProblem: String?
@Published private(set) var confirmedSettingsLoaded: Bool
func confirmation(for reader: ExposureReaderID, observed: Bool? = nil) -> ConfirmedResolution
var confirmedReaderSet: Set<ExposureReaderID> { get }
var expiredConfirmationDate: Date? { get }
var reviewableReaders: [ExposureReaderID] { get }
var confirmedReviewCounts: (confirmed: Int, remaining: Int) { get }
```

- [ ] **Step 1: Write failing load/summary tests**

Add `testConfirmedSettingsLoadFailureLeavesObservedReadingsIntact` and `testSummaryCountsConfirmedAnswersFromDisk`:

```swift
XCTAssertTrue(model.confirmedSettingsLoaded)
XCTAssertNil(model.confirmedSettings) // corrupt file
XCTAssertNotNil(model.exposure)       // observations survive
XCTAssertEqual(model.confirmedReaderSet, [.writingTools, .appAccess])
XCTAssertEqual(model.exposureSummary?.confirmed, 2)
XCTAssertEqual(model.exposureSummary?.needsChecking, 5)
XCTAssertEqual(model.confirmedReviewCounts.confirmed, 2)
XCTAssertEqual(model.confirmedReviewCounts.remaining, 5)
XCTAssertEqual(moved.expiredConfirmationDate, answered)
```

- [ ] **Step 2: Verify failure and implement**

Run `swift test --filter GuidedReviewTests`; expect missing-member/argument failures. Add the injected build reader and state. Load once with the existing exposure/baseline startup block in detached utility work; always settle `confirmedSettingsLoaded`. On failure, leave settings nil and report that answering again replaces unreadable answers. Pass `confirmedReaderSet` to `ExposureSummary.buckets(rows:confirmed:)`.

- [ ] **Step 3: Verify and commit**

Run `swift test --filter GuidedReviewTests && swift test --filter PerspectiveTests`; expect PASS.

```bash
git add Sources/AISwitch/AppModel.swift Tests/AISwitchTests/GuidedReviewTests.swift
git commit -m "Load confirmed answers and include them in exposure summaries"
```

### Task 5: Save and withdraw answers fail closed

**Files:**
- Modify: `Sources/AISwitch/AppModel.swift`
- Test: `Tests/AISwitchTests/GuidedReviewTests.swift`

**Interfaces:**
- Produces:

```swift
func confirm(_ reader: ExposureReaderID, value: Bool)
func withdraw(_ reader: ExposureReaderID)
@Published private(set) var confirmedSettingsSaving: Bool
```

- [ ] **Step 1: Write failing save/failure tests**

Add tests for successful confirm/withdraw, failed save, nil build, pre-load confirm, and unreadable-file replacement:

```swift
XCTAssertFalse(model.busy)
XCTAssertTrue(model.canRelease)
XCTAssertTrue(model.records.isEmpty)
XCTAssertNil(model.confirmedSettings?.answer(for: .mailSummaries)) // failed save does not publish
XCTAssertEqual(model.confirmedReaderSet, [.writingTools])         // failed withdraw preserves answer
XCTAssertFalse(FileManager.default.fileExists(atPath: confirmedURL.path)) // nil build/pre-load
XCTAssertEqual(reloaded.answers.count, 1)                         // no merge with corrupt file
```

Use a directory at `confirmed-settings.json` to force save failure. The required race test is `testConfirmIsBlockedUntilConfirmedSettingsFinishLoading`; replacement test is `testUnreadableConfirmedSettingsFileIsReplacedByNextSuccessfulAnswer`.

- [ ] **Step 2: Verify failure and implement**

Run `swift test --filter GuidedReviewTests`; expect missing-member failures. Guard initial-load completion, no concurrent save, `reader.needsUserCheck`, non-nil build, and `canWrite`. Mutate a copy, save through detached utility work, publish only on success, and expose private save-completion plumbing for Task 6. Failure leaves prior state/review position unchanged. Success uses the existing message announcement once and never creates a journal record.

- [ ] **Step 3: Verify and commit**

Run `swift test --filter GuidedReviewTests`; expect PASS.

```bash
git add Sources/AISwitch/AppModel.swift Tests/AISwitchTests/GuidedReviewTests.swift
git commit -m "Save confirmed answers with fail-closed publication"
```

### Task 6: Implement review-session state and AppModel actions

**Files:**
- Create: `Sources/AISwitch/GuidedReviewSession.swift`
- Modify: `Sources/AISwitch/AppModel.swift`
- Test: `Tests/AISwitchTests/GuidedReviewTests.swift`

**Interfaces:**
- Produces:

```swift
struct GuidedReviewSession: Equatable, Sendable {
    static let steps: [ExposureReaderID]
    private(set) var visited: Set<ExposureReaderID>
    private(set) var index: Int
    init(answered: Set<ExposureReaderID>)
    var current: ExposureReaderID { get }
    var stepNumber: Int { get }
    var isFirst: Bool { get }
    mutating func resume(resolved: Set<ExposureReaderID>)
    mutating func markVisitedAndAdvance()
    mutating func back()
}

@Published private(set) var guidedReview: GuidedReviewSession?
var guidedReviewDisabledReason: String? { get }
func openGuidedReview()
func closeGuidedReview()
func guidedReviewAnswer(_ value: Bool)
func guidedReviewNotSure()
func guidedReviewSkip()
func guidedReviewBack()
```

- [ ] **Step 1: Write failing state/action tests**

Add `testReviewStepsMatchTheSevenManualCheckReadersInMapOrder`, `testSessionResumeSkipBackAndAdvanceRules`, required `testGuidedReviewResumesAtFirstUnansweredRow`, `testGuidedReviewAnswerSkipBackAndReopenResume`, `testGuidedReviewNotSureWithdrawsOnlyAfterASuccessfulSave`, and `testGuidedReviewDisabledReasons`:

```swift
XCTAssertEqual(GuidedReviewSession.steps, ExposureReaderID.allCases.filter(\.needsUserCheck))
XCTAssertEqual(GuidedReviewSession(answered: [.notificationSummaries]).current, .mailSummaries)
XCTAssertEqual(model.guidedReview?.current, .safariSummaries) // two saved answers
XCTAssertEqual(model.guidedReview?.current, .notificationSummaries) // failed withdrawal stays put
XCTAssertNil(model.confirmedSettings?.answer(for: .mailSummaries)) // Skip/Not sure writes nothing
XCTAssertNil(model.guidedReview) // unreadable build blocks opening
```

Cover first-unvisited resume, first-unresolved fallback, relaunch from saved answers, Back preserving answers, and save-then-advance ordering.

- [ ] **Step 2: Verify failure and implement**

Run `swift test --filter GuidedReviewTests`; expect missing-type/member failures. Implement the pure session value, retain one private session for the app run, and publish it only while the sheet is open. `Not sure` withdraws an existing answer through Task 5 before advancing; otherwise it advances without I/O. Done for Now closes but retains the session.

- [ ] **Step 3: Verify and commit**

Run `swift test --filter GuidedReviewTests`; expect PASS.

```bash
git add Sources/AISwitch/GuidedReviewSession.swift Sources/AISwitch/AppModel.swift Tests/AISwitchTests/GuidedReviewTests.swift
git commit -m "Drive guided review with an ephemeral session state machine"
```

### Task 7: Add the Privacy entry and guided-review sheet

**Files:**
- Create: `Sources/AISwitch/GuidedReviewView.swift`
- Modify: `Sources/AISwitch/WorkspaceView.swift`
- Test: `Tests/AISwitchTests/GuidedReviewTests.swift`

**Interfaces:**
- Produces `GuidedReviewEntry` and `GuidedReviewSheet`, plus static `summary(confirmed:remaining:)` and `expiryCallout(latest:)` text builders for tests.

- [ ] **Step 1: Write failing entry-copy tests**

```swift
XCTAssertEqual(GuidedReviewEntry.summary(confirmed: 1, remaining: 6), "1 of 7 settings confirmed · 6 still need checking")
XCTAssertTrue(GuidedReviewEntry.expiryCallout(latest: answered).contains("expired"))
XCTAssertNil(model.guidedReviewDisabledReason)
```

Run `swift test --filter GuidedReviewTests`; expect missing-type failure.

- [ ] **Step 2: Implement entry and sheet**

Insert the entry between settings-map groups and asset folders, not in focused-pane drill-in. Show counts and applicable expiry/conflict/build/storage messages. Each step shows label, N of 7, instruction, current state/limitation, pane control, answer buttons, Not sure, Back, Skip, and Done for Now.

Use the existing sheet, disabled-reason, adaptive-action, and heading-focus idioms. Focus the step heading on appear/index change; Escape closes; Return has no answer default; System Settings does not dismiss the sheet; saved answers announce once; long text wraps; actions stack at 840 points; only opacity animates when Reduce Motion is off.

- [ ] **Step 3: Verify and commit**

Run `swift test --filter GuidedReviewTests && swift build`; expect PASS and successful compilation.

```bash
git add Sources/AISwitch/GuidedReviewView.swift Sources/AISwitch/WorkspaceView.swift Tests/AISwitchTests/GuidedReviewTests.swift
git commit -m "Add the accessible guided-review sheet"
```

### Task 8: Show confirmed provenance and observed conflicts

**Files:**
- Modify: `Sources/AISwitch/ExposureViews.swift`
- Modify: `Sources/AISwitch/WorkspaceNavigation.swift`
- Test: `Tests/AISwitchTests/GuidedReviewTests.swift`

**Interfaces:**
- Add `Provenance.confirmed`, optional `confirmationDate`/`conflictDate` on `SettingRow`, and default-empty `excluding: Set<ExposureReaderID>` parameters on `PrivacyReviewTopic.pending/count` and `PrivacyReviewTopics`.

- [ ] **Step 1: Write failing presentation tests**

Add `testSettingRowShowsConfirmedProvenanceAndKeepsObservedPrimaryOnConflict` and `testReviewTopicsExcludeConfirmedReaders`:

```swift
XCTAssertTrue(confirmedRow.spoken.contains("you confirmed"))
XCTAssertTrue(conflictRow.spoken.hasPrefix("Writing Tools: Off"))
XCTAssertTrue(conflictRow.spoken.contains("differs from your answer"))
XCTAssertEqual(PrivacyReviewTopic.pending(in: exposure, excluding: allSeven), [])
```

- [ ] **Step 2: Verify failure and implement**

Run `swift test --filter GuidedReviewTests`; expect missing-case/argument failures. Confirmed rows use `answerLabels` and confirmation provenance. Conflict captions never replace observed values. Pass `confirmedReaderSet` at both review-topic call sites so counts agree with the summary.

- [ ] **Step 3: Verify and commit**

Run `swift test --filter GuidedReviewTests && swift test --filter WorkspacePresentationTests && swift test --filter PerspectiveTests`; expect PASS.

```bash
git add Sources/AISwitch/ExposureViews.swift Sources/AISwitch/WorkspaceNavigation.swift Tests/AISwitchTests/GuidedReviewTests.swift
git commit -m "Show confirmed provenance without displacing observed readings"
```

### Task 9: Include answers in diagnostic preview and update documentation

**Files:**
- Modify: `Sources/AISwitch/AppModel.swift`
- Modify: `Sources/AISwitch/WorkspaceView.swift`
- Modify: `CHANGELOG.md`, `DESIGN.md`, `IMPLEMENTATION_PLAN.md`, `AGENTS.md`, `CLAUDE.md`, `docs/designs/ai-settings-map.md`
- Test: `Tests/AISwitchTests/GuidedReviewTests.swift`

**Interfaces:**
- Adds top-level `confirmedSettings` to `previewExport()` when answers exist.

- [ ] **Step 1: Write the failing privacy/export test**

Add `testDiagnosticExportIncludesConfirmedSettingsWithoutPrivateContent`:

```swift
XCTAssertEqual(answer["value"] as? Bool, true)
XCTAssertEqual(answer["osBuild"] as? String, "26A434")
XCTAssertNotNil(answer["answered"])
XCTAssertFalse(text.contains(model.prompt))
XCTAssertFalse(text.contains(directory.path))
```

Run the focused test; expect `confirmedSettings` to be absent.

- [ ] **Step 2: Implement export and documentation**

Encode answers with `.iso8601`; update the export sheet's inclusion disclosure. Record guided review, expiry, conflict, storage protections, ephemeral session behavior, and remaining live-qualification gates in the listed docs. Add feature notes under `CHANGELOG.md` Unreleased; do not change version/build or launch-floor metadata here.

- [ ] **Step 3: Verify and commit**

Run the new test and `swift test --filter InterfaceFeedbackTests.testDiagnosticPreviewIncludesReviewedValuesAndIdentifiersButNotDraft`; expect PASS.

```bash
git add Sources/AISwitch/AppModel.swift Sources/AISwitch/WorkspaceView.swift Tests/AISwitchTests/GuidedReviewTests.swift CHANGELOG.md DESIGN.md IMPLEMENTATION_PLAN.md AGENTS.md CLAUDE.md docs/designs/ai-settings-map.md
git commit -m "Document guided review and disclose confirmed answers in exports"
```

### Task 10: Verify the complete build-13 implementation

**Files:**
- Modify: `VALIDATION.md`

**Interfaces:**
- Consumes Tasks 1–9; produces local verification evidence for version cutting and final qualification.

- [ ] **Step 1: Run all local gates**

Run `swift test` and `./build.sh --no-install`. Expected: zero failures and successful package/signature verification. Run `git diff --check`; expect no whitespace errors.

- [ ] **Step 2: Perform read-only packaged inspection**

Without answering settings or changing OS/accessibility state, verify entry placement, all seven step instructions, initial disabled reasons, and the absence of a duplicate focused-pane entry. Defer answer interaction, VoiceOver/FKA, appearance, and real-pane wording acceptance to the supervised qualification plan.

- [ ] **Step 3: Record and commit evidence**

```bash
git add VALIDATION.md
git commit -m "Record build-13 local verification evidence"
```

## Dependencies

- `2026-10-30-release-support-and-dmg.md` owns launch-floor metadata, scope reconciliation, versions 0.5.0/12 and 0.6.0/13, and `scripts/make-dmg.sh`.
- `2026-10-30-preview-qualification.md` owns live accessibility, real mutation/failure recovery, sustained inference, final signing/notarization, Safari-download validation, and publication.
