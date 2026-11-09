# Release Support and DMG Tooling Implementation Plan

**Status:** Approved by the owner on 2026-11-08.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Bind packaged artifacts to the approved macOS 27.0+ Apple-silicon support contract, reconcile preview scope, add safe DMG tooling, and cut the build-12/build-13 version checkpoints.

**Architecture:** `build.sh` owns packaged version/build and the 27.0 launch floor; `Package.swift` retains the macOS 14 development/CI compilation floor. A new credential-gated DMG script consumes only a stapled app. This plan stops before final qualification, signing/notarization, upload, installation, or publication.

**Tech Stack:** Bash 3.2, SwiftPM, `codesign`, `xcrun notarytool`, `xcrun stapler`, `hdiutil`, `shasum`, PlistBuddy, Markdown. No new dependencies or CI release pipeline.

**Spec:** `docs/superpowers/specs/2026-10-30-evidence-bound-technical-preview-design.md`, sections 3–5 and 9.1.

## Global Constraints

- Packaged launch floor: `LSMinimumSystemVersion` `27.0`. Compilation floor: `.macOS(.v14)` in `Package.swift`. Do not silently align or widen them.
- Support claim: Apple silicon running macOS 27.0 or later; exact qualification evidence is macOS 27.0.1 (`26A434`), arm64 Mac17,4, 24 GB RAM, Xcode 27 / Swift 6.4.
- Versions: 0.5.0 build 12, then 0.6.0 build 13; qualification fixes increment the build. Never reuse build 11.
- DMG script: `--help`; refuse an unstapled app; stage app plus `/Applications` symlink; UDZO DMG named from the app version; sign/notarize/staple/validate; print SHA-256.
- At every task start run `git status --short`; if a target file was already dirty, stop and coordinate. Stage only listed files and never include another effort's hunks.
- Credential-free local checks only in this plan. Final signing/notarization and all external actions belong to `2026-10-30-preview-qualification.md` with explicit owner approval.

## Review Focus

1. Missing credentials or an unstapled app must exit before staging, `hdiutil`, signing, or network activity; pinned by Task 3 refusal tests.
2. DMG/version drift: derive the filename from the app's Info.plist and copy the printed checksum verbatim; pinned by Task 3 interface and final qualification.
3. Floor erosion: Task 1 verifies `.macOS(.v14)` remains while packaged metadata reports `27.0`.
4. Overclaiming support: current docs distinguish the target environment; only final qualification may state the artifact is qualified.
5. Internal version cuts must not be mistaken for public releases: Tasks 4–5 perform ad-hoc packaging only and gate on their companion implementation evidence.

---

### Task 1: Set the packaged launch floor and document the two floors

**Files:**
- Modify: `build.sh`
- Modify: `AGENTS.md`, `CLAUDE.md`, `README.md`, `PRODUCT.md`, `PRD.md`, `CHANGELOG.md`
- Verify unchanged: `Package.swift`

**Interfaces:**
- Produces packaged `LSMinimumSystemVersion` `27.0` with no manifest dependency/platform change.

- [ ] **Step 1: Add a failing metadata assertion**

Run:

```bash
test "$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' 'build/AI Switch.app/Contents/Info.plist')" = "27.0"
```

Expected for the existing package: FAIL because it reports `14.0`. If no package exists, run `./build.sh --no-install` first and repeat.

- [ ] **Step 2: Change only the packaged floor**

Change `build.sh` from `14.0` to `27.0` and add a short comment explaining the intentional split from the macOS 14 compilation floor. Do not edit `Package.swift`.

- [ ] **Step 3: Verify build and both floors**

Run `bash -n build.sh && ./build.sh --no-install && swift test`; expect PASS. Then assert:

```bash
/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "build/AI Switch.app/Contents/Info.plist" # 27.0
grep -n '\.macOS(\.v14)' Package.swift
```

- [ ] **Step 4: Update shared documentation and commit**

State consistently that development/CI compiles with a macOS 14 floor while packaged preview artifacts require macOS 27.0+ on Apple silicon. Do not yet claim final qualification. Add the user-facing requirement under CHANGELOG Unreleased.

```bash
git add build.sh AGENTS.md CLAUDE.md README.md PRODUCT.md PRD.md CHANGELOG.md
git commit -m "Require macOS 27.0 for packaged preview artifacts"
```

### Task 2: Record the preview scope decision

**Files:**
- Modify: `DECISIONS.md`, `IMPLEMENTATION_PLAN.md`, `VALIDATION.md`

**Interfaces:**
- Produces an explicit post-preview classification for general dependency planning, elevated reclamation, broader controls, and older-OS/Intel qualification.

- [ ] **Step 1: Record the accepted decision**

Add a 2026-10-30 amendment referencing the approved spec: Evidence-Bound Technical Preview, feature freeze after build 13, macOS 27.0+ Apple-silicon support, DMG distribution, and Safari-download validation. Record that broader compatibility and a soft macOS 14 support claim were rejected for this preview.

- [ ] **Step 2: Reconcile current plans without rewriting history**

In `IMPLEMENTATION_PLAN.md`, separate preview gates from post-preview work and explain the compile-floor/launch-floor distinction. Add a current-scope note at the top of `VALIDATION.md`; leave dated historical entries intact.

- [ ] **Step 3: Verify and commit**

Search current statements for `dependency plan`, `Intel`, and `older-OS`; every occurrence must be classified as post-preview or historical, not an unresolved preview blocker.

```bash
git add DECISIONS.md IMPLEMENTATION_PLAN.md VALIDATION.md
git commit -m "Record the evidence-bound technical preview scope"
```

### Task 3: Add scripts/make-dmg.sh

**Files:**
- Create: `scripts/make-dmg.sh`
- Modify: `AGENTS.md`, `CLAUDE.md`, `README.md`

**Interfaces:**
- Consumes stapled `build/AI Switch.app` from `scripts/notarize.sh`.
- Produces `build/AI Switch-<CFBundleShortVersionString>.dmg`.

```text
SIGNING_IDENTITY='Developer ID Application: …' NOTARY_PROFILE=<profile> ./scripts/make-dmg.sh
-h/--help: stdout usage, exit 0
unknown option: stderr usage, exit 2
missing app / unstapled app / missing env: stderr, exit 1, no artifact
success: signed, notarized, stapled, validated DMG; final stdout line is shasum -a 256 output
```

- [ ] **Step 1: Confirm the script is absent**

Run `./scripts/make-dmg.sh --help`; expected initial failure: no such file.

- [ ] **Step 2: Implement the script**

Match `scripts/notarize.sh`: strict Bash, repo-root resolution, usage and option handling. Preconditions in this exact order: app exists; `xcrun stapler validate` succeeds; both environment variables exist. Read the version through PlistBuddy. Stage under ignored `build/dmg-staging` using `ditto` and `ln -s /Applications`, create UDZO with `hdiutil`, sign with timestamp, submit with `notarytool --wait`, staple and validate the DMG, then print SHA-256. Include `--help` and `chmod +x scripts/make-dmg.sh`.

- [ ] **Step 3: Run credential-free checks**

```bash
bash -n scripts/make-dmg.sh
./scripts/make-dmg.sh --help                 # exit 0
./scripts/make-dmg.sh --bogus                # exit 2
env -u SIGNING_IDENTITY -u NOTARY_PROFILE ./scripts/make-dmg.sh  # exit 1: unstapled refusal
SIGNING_IDENTITY=x NOTARY_PROFILE=y ./scripts/make-dmg.sh        # same refusal, before staging/network
```

Use the existing ad-hoc package, building with `./build.sh --no-install` only if absent. Expected: no `build/*.dmg` and no staging directory after refusal. Never sign a fixture for this test.

- [ ] **Step 4: Document and commit**

Document the script and its credential-free checks in all three files. The public release flow still points to the qualification plan's explicit approval gates.

```bash
git add scripts/make-dmg.sh AGENTS.md CLAUDE.md README.md
git commit -m "Add stapled-DMG release packaging"
```

### Task 4: Cut internal version 0.5.0 build 12

**Files:**
- Modify: `build.sh`, `CHANGELOG.md`

**Interfaces:**
- Consumes Task 1 and guided-review plan Task 1's read-only build-12 evidence.
- Produces an ad-hoc internal checkpoint, not a notarized/public release.

- [ ] **Step 1: Gate on build-12 evidence**

Confirm `VALIDATION.md` records full tests, package checks, Privacy/Overview inspection, pane-path/link results, and real-baseline loading. If absent, stop. Final VoiceOver/FKA/appearance acceptance remains a public-release gate, not a precondition for this internal checkpoint.

- [ ] **Step 2: Bump and retitle**

Set `CFBundleShortVersionString` to `0.5.0` and `CFBundleVersion` to `12`. Retitle the existing Unreleased settings-map entry with version/date and add a fresh Unreleased heading.

- [ ] **Step 3: Verify and commit**

Run `swift test && ./build.sh --no-install`; expect PASS. PlistBuddy must report `27.0`, `0.5.0`, `12`.

```bash
git add build.sh CHANGELOG.md
git commit -m "Cut 0.5.0 build 12 settings-map checkpoint"
```

### Task 5: Cut version 0.6.0 build 13

**Files:**
- Modify: `build.sh`, `CHANGELOG.md`

**Interfaces:**
- Consumes Task 4 and completed guided-review plan Tasks 1–10.
- Produces the initial build-13 candidate identity; later qualification fixes increment the build.

- [ ] **Step 1: Gate on build-13 evidence**

Run:

```bash
swift test --filter testConfirmedAnswersExpireOnBuildChangeAndLoseToObserved
swift test --filter testGuidedReviewResumesAtFirstUnansweredRow
```

Expected: both PASS; guided-review local verification is recorded. Otherwise stop.

- [ ] **Step 2: Bump and retitle**

Set version `0.6.0`, build `13`; retitle the guided-review Unreleased entry with version/date and add a fresh Unreleased heading.

- [ ] **Step 3: Verify and commit**

Run `swift test && ./build.sh --no-install`; expect PASS. PlistBuddy reports `27.0`, `0.6.0`, `13`.

```bash
git add build.sh CHANGELOG.md
git commit -m "Cut 0.6.0 build 13 guided-review candidate"
```

## Dependencies

- `2026-10-30-guided-review.md` supplies build-12 evidence and build-13 implementation/tests.
- `2026-10-30-preview-qualification.md` owns final public documentation values, sustained/live qualification, final build-number increments, signing/notarization, DMG creation, Safari-download and upgrade validation, and publication.
