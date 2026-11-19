# Homebrew Cask Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let people install and update AI Switch with `brew install --cask habitusnet/tap/ai-switch` and `brew upgrade`, from the same signed, notarized DMG as the direct download.

**Architecture:** The cask is generated, never hand-edited: `scripts/make-cask.sh` reads a release DMG and its public URL and writes `packaging/homebrew/ai-switch.rb` in this repository. At release, the owner copies that file to `Casks/ai-switch.rb` in the public `habitusnet/homebrew-tap` repository. The site and the release checklist learn the new channel. The app itself does not change.

**Tech Stack:** bash (same style as `scripts/make-dmg.sh`: `set -euo pipefail`, `--help` exit 0, unknown flag exit 2), Homebrew cask DSL, `brew style` / `brew audit` for validation, static HTML in `site/`.

**Spec:** `docs/superpowers/specs/2026-11-18-updates-roadmap-design.md`, Phase 0 and Phase 1.

## Global Constraints

- Phase 0 comes first: the owner amends `docs/DECISIONS.md` (Homebrew cask as a second channel) and decides the DMG host (Task 18). Tasks 1–2 can be built before that; Tasks 3–4 need both.
- Bundle identifier `ch.habitusnet.aiswitch`; app `AI Switch.app`; DMG name `AI Switch-<CFBundleShortVersionString>.dmg` (from `make-dmg.sh`).
- Requirements: Apple silicon, macOS 27.0 or later (`LSMinimumSystemVersion` 27.0).
- `homepage "https://aiswitch.toolman.ch"`. The download URL must be HTTPS on the host Task 18 chooses.
- App data lives in `~/Library/Application Support/AI Switch/`; the default model library is its `Models` folder. Model imports are user-owned, so `zap` uses only `trash:` (recoverable), never `delete:`.
- Merging to `main` publishes the site. The site may mention Homebrew only once the tap repository is public and holds a working cask.
- Creating the tap repository, publishing a cask, and every signed release are owner actions. Never store credentials or tokens.
- `docs/VALIDATION.md` gets an entry only for what was actually run.

## Review Focus

1. A DMG path with a space (the real name has one): the script must quote it everywhere and the URL must percent-encode it (`AI%20Switch-0.7.0.dmg`). Test in Task 1.
2. A DMG name without a parsable version, or a non-HTTPS URL: refuse with exit 1 and write nothing. Test in Task 1.
3. Re-running the script for a newer release must replace version and sha256 only, giving the same file for the same inputs. Test in Task 1 (run twice, compare).
4. `brew uninstall --zap` on a Mac with imported models: everything goes to the Trash, nothing is deleted outright. Checked in Task 2 (audit of the stanzas) and stated on the Support page in Task 3.
5. `brew upgrade` while AI Switch is running: Homebrew replaces the app bundle; the journal folder is untouched. Checked in the acceptance run in Task 4.

---

### Task 1: Cask generator

**Files:**
- Create: `scripts/make-cask.sh`
- Create: `scripts/tests/make-cask-test.sh`
- Create: `packaging/homebrew/README.md` (two paragraphs: the file is generated; how it reaches the tap)

**Interfaces:**
- Produces: `scripts/make-cask.sh <dmg-path> <download-url> [--out <file>]`, default out `packaging/homebrew/ai-switch.rb`. Exit 0 on success, 1 on refused input, 2 on usage error. Prints the version and sha256 it wrote.

- [ ] **Step 1: Write the failing test** `scripts/tests/make-cask-test.sh` (plain bash, no framework; each case prints `ok`/`FAIL <name>` and the script exits non-zero on any failure). Fixtures go in a `mktemp -d` folder: a dummy file named `AI Switch-0.7.0.dmg` containing `fixture`. Cases:
  - `generates_cask`: run with the fixture and `https://example.invalid/releases/AI%20Switch-0.7.0.dmg`; the output contains `cask "ai-switch" do`, `version "0.7.0"`, `sha256 "<shasum -a 256 of the fixture>"`, `url "https://example.invalid/releases/AI%20Switch-#{version}.dmg"`, `app "AI Switch.app"`, `depends_on arch: :arm64`, `homepage "https://aiswitch.toolman.ch"`, and no `delete:` inside `zap`.
  - `same_input_same_output`: two runs give byte-identical files.
  - `bump_replaces_version`: a second fixture `AI Switch-0.7.1.dmg` gives `version "0.7.1"` and its own sha256, and the url line is unchanged.
  - `refuses_http_url`: `http://…` → exit 1, out file not created.
  - `refuses_unversioned_name`: fixture `AI Switch.dmg` → exit 1, out file not created.
  - `refuses_url_for_other_version`: URL naming `0.6.0` for the 0.7.0 DMG → exit 1.
  - `help_and_bogus_flag`: `--help` exit 0; `--bogus` exit 2.

- [ ] **Step 2: Run it to verify it fails**
  Run: `bash scripts/tests/make-cask-test.sh`
  Expected: FAIL on every case (script missing).

- [ ] **Step 3: Implement `scripts/make-cask.sh`.** Version from the file name (`AI Switch-<x.y.z>.dmg`); sha256 via `shasum -a 256`; the URL must start with `https://` and contain the version, which the script replaces with `#{version}`. The cask body, in this order:
  ```ruby
  cask "ai-switch" do
    version "<version>"
    sha256 "<sha256>"

    url "<url with #{version}>"
    name "AI Switch"
    desc "Shows what Apple Intelligence, Siri and coding agents can reach"
    homepage "https://aiswitch.toolman.ch"

    livecheck do
      url :url
      strategy :<chosen in Task 2>
    end

    depends_on arch: :arm64
    depends_on macos: ">= :<macOS 27 symbol>"

    app "AI Switch.app"

    zap trash: [
      "~/Library/Application Support/AI Switch",
      "~/Library/Caches/ch.habitusnet.aiswitch",
      "~/Library/HTTPStorages/ch.habitusnet.aiswitch",
      "~/Library/Preferences/ch.habitusnet.aiswitch.plist",
      "~/Library/Saved Application State/ch.habitusnet.aiswitch.savedState",
    ]
  end
  ```
  The macOS symbol comes from `brew ruby -e 'puts MacOSVersion::SYMBOLS.key("27")'`. If it prints nothing, the installed Homebrew doesn't know macOS 27 yet: stop and report it; don't guess a symbol. The livecheck strategy is a placeholder until Task 2.

- [ ] **Step 4: Run the test to verify it passes**
  Run: `bash scripts/tests/make-cask-test.sh && bash -n scripts/make-cask.sh`
  Expected: every case `ok`, exit 0.

- [ ] **Step 5: Commit**
  ```bash
  git add scripts/make-cask.sh scripts/tests/make-cask-test.sh packaging/homebrew/README.md
  git commit -m "Add a generator for the Homebrew cask"
  ```

### Task 2: Validate the cask with Homebrew's own checks

**Files:**
- Modify: `scripts/make-cask.sh` (livecheck strategy)
- Create: `scripts/tests/cask-audit.sh`

**Interfaces:**
- Consumes: `scripts/make-cask.sh` from Task 1.
- Produces: `scripts/tests/cask-audit.sh <cask-file>`: creates a throwaway local tap with `brew tap-new --no-git habitusnet-local/test`, copies the cask in, runs `brew style --cask` and `brew audit --cask --strict` on it (no `--online`, no `--new`, so nothing is downloaded), then `brew untap`s it. Exit status is the audit's.

- [ ] **Step 1: Run the audit on Task 1's output** using the fixture DMG and an `https://example.invalid/…` URL.
  Expected: it fails only on the livecheck placeholder.
- [ ] **Step 2: Set the livecheck strategy for the Task 18 host:** `:github_latest` for a GitHub Release; for Cloudflare R2, `:page_match` against the website's `download.html` with a regex for `AI%20Switch-(\d+(?:\.\d+)+)\.dmg`. If Task 18 is still open, use `:github_latest` and record it as a ruling to revisit.
- [ ] **Step 3: Run the audit again.**
  Expected: `brew style` and `brew audit` report no offenses; Task 1's tests still pass.
- [ ] **Step 4: Commit**
  ```bash
  git add scripts/make-cask.sh scripts/tests/cask-audit.sh
  git commit -m "Check the generated cask with brew style and brew audit"
  ```

### Task 3: Site and release checklist

Lands on its own branch; merge only after Task 4's acceptance run passes, because merging publishes.

**Files:**
- Modify: `site/download.html` ("Updating" section and the download block)
- Modify: `site/support.html` ("Remove AI Switch")
- Modify: `docs/superpowers/plans/2026-10-30-release-support-and-dmg.md` (release steps)
- Modify: `docs/IMPLEMENTATION_PLAN.md` (Project website row: second channel), `CHANGELOG.md`

- [ ] **Step 1: Download page.** Next to the DMG, add a "With Homebrew" line with the command `brew install --cask habitusnet/tap/ai-switch` in a `<code>` block. In "Updating", replace "AI Switch doesn't update itself." with "AI Switch doesn't update itself. If you installed it with Homebrew, run `brew upgrade --cask ai-switch`; otherwise replace the app as below." Steps 1–2 (stop generation, decide pending Siri changes) apply to both and stay first.
- [ ] **Step 2: Support page.** Under "Remove AI Switch": "`brew uninstall --cask ai-switch` removes the app and keeps its data. `brew uninstall --zap --cask ai-switch` also moves its data folder, including the recovery history and any models in its Models folder, to the Trash."
- [ ] **Step 3: Release checklist.** After the `make-dmg.sh` step: run `scripts/make-cask.sh "build/AI Switch-<version>.dmg" <public URL>`, run `scripts/tests/cask-audit.sh packaging/homebrew/ai-switch.rb`, commit the file here, then copy it to `Casks/ai-switch.rb` in `habitusnet/homebrew-tap` once the release asset is public. The cask's sha256 must equal the sha256 listed on `download.html`.
- [ ] **Step 4: Check the pages locally** at 1440 and 390 points wide, light and dark. The `<code>` command line must wrap or scroll inside its box without making the page scroll sideways at 390.
- [ ] **Step 5: Commit**
  ```bash
  git add site/download.html site/support.html docs/superpowers/plans/2026-10-30-release-support-and-dmg.md docs/IMPLEMENTATION_PLAN.md CHANGELOG.md
  git commit -m "Offer Homebrew as a second way to install and update"
  ```

### Task 4: Tap repository and acceptance (owner)

Owner actions; an agent prepares the commands and records the results.

- [ ] **Step 1: Create** the public repository `habitusnet/homebrew-tap` with `README.md` (the install command and a link to `https://aiswitch.toolman.ch`) and `Casks/ai-switch.rb` from Task 3's release step.
- [ ] **Step 2: Acceptance on a clean macOS account** (Apple silicon, macOS 27), with release N published:
  - `brew install --cask habitusnet/tap/ai-switch` installs it, and the app opens with no Gatekeeper warning; `spctl -a -vv "/Applications/AI Switch.app"` says `accepted` and `source=Notarized Developer ID`.
  - Make one Siri change in AI Switch so the journal has a record.
  - Publish N+1, update the tap, then `brew upgrade --cask ai-switch`, once with the app quit and once with it running. Both times the History record is still there and nothing in `~/Library/Application Support/AI Switch/` is missing.
  - `brew uninstall --zap --cask ai-switch` puts the data folder in the Trash.
- [ ] **Step 3: Record the run** in `docs/VALIDATION.md` (date, versions, commands, results), then merge Task 3's branch.
