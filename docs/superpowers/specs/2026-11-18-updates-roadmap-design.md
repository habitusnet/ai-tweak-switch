# Updates roadmap: Homebrew cask and built-in updater

Status: accepted by the owner on 2026-11-18 (`docs/DECISIONS.md`): DMG host the version's GitHub Release; Homebrew cask from the preview on; Sparkle 2 after the preview. Phase 1 plan: `docs/superpowers/plans/2026-11-18-homebrew-cask.md`.

## Why

People who install AI Switch should get fixes without having to watch the website. Today `docs/DECISIONS.md` (Distribution and Interface) says "Start with manual signed updates. Defer App Store distribution and an automatic updater," and `site/download.html` says "AI Switch doesn't update itself."

## Goals

- Install and update with `brew install --cask` / `brew upgrade`.
- Later, an in-app "Check for Updates…" that downloads, verifies and installs a new signed version after the person agrees.
- Both channels serve the same Developer ID–signed, notarized build, so they never disagree.

## Non-goals

- No App Store build.
- No updates installed without the person's consent, and no update check before they agree to one.
- No change to the technical preview's feature freeze (build 13 onward): the built-in updater ships after the preview.

## Anti-goals (failure even if it works)

- An update that quits AI Switch while a Siri change, reclamation, model download or generation is in progress, or that hides an unresolved recovery record.
- An updater that sends anything beyond what the Privacy page states.
- The signing key for updates ending up in the repository, CI logs or memory files.
- Homebrew and the built-in updater fighting over the same copy.

## Constraints

- The DMG host is undecided (Task 18: GitHub Release or Cloudflare R2). Both channels need a stable public URL per version, so Task 18 comes first.
- Releases are signed, notarized and stapled by `build.sh` and `scripts/make-dmg.sh` behind owner approval; that stays the only release path.
- `build.sh` packages the bundle by hand (swiftbuild, manual resource and license copying). Any embedded framework must be copied, signed inside-out and covered by its license check.
- The app requires Apple silicon and macOS 27.0 or later (`LSMinimumSystemVersion` 27.0).
- The journal and app data under `~/Library/Application Support/AI Switch/` must survive every update.

## Approaches considered

1. **Homebrew cask only.** No app change; updates only for people who use Homebrew, and only when they run `brew upgrade`.
2. **In-app check that only notifies.** The app reads a small version feed and opens the download page. Small code change, but people still install by hand, and it is a network feature that has to be built and maintained anyway.
3. **Sparkle 2 built in, plus the cask.** Sparkle checks a signed feed, verifies the download with an EdDSA signature as well as Apple's code signature, and installs and relaunches after consent. Widely used for direct-distribution Mac apps. Costs: bundling a framework with XPC services into the hand-made package, a new signing key to keep, and a Privacy page change.

**Chosen (Claude's call, owner to confirm): 1 now, then 3.** The cask needs no app change, so it can ship with the preview. Approach 2 costs nearly as much as 3 while still leaving installation to the person, so it is skipped.

## Phase 0: before anything ships

- Decide the DMG host (Task 18). Recommendation: the version's GitHub Release once the repository is public. Homebrew's `livecheck` and the cask URL work with it directly.
- Owner amends `docs/DECISIONS.md`: Homebrew cask as a second channel now; built-in updater after the preview.

## Phase 1: Homebrew cask (with the preview release)

- New public repository `habitusnet/homebrew-tap` with `Casks/ai-switch.rb`; install with `brew install --cask habitusnet/tap/ai-switch`. Creating the repository is an owner-approved, public step.
- The cask states: `version`, `sha256` of the DMG, `url`, `name "AI Switch"`, `desc`, `homepage "https://aiswitch.toolman.ch"`, `depends_on arch: :arm64`, the macOS 27 minimum, `app "AI Switch.app"`, and `livecheck` against the release source.
- `zap` lists `~/Library/Application Support/AI Switch` and the app's preferences. It runs only on `brew uninstall --zap`, which the person asks for; the Support page says that this deletes the recovery journal.
- `make-dmg.sh` already prints the final SHA-256. A new step (script or documented command) updates the cask's `version` and `sha256` after the release is published, as part of the release checklist.
- Site: `download.html` adds the brew command next to the DMG; the "doesn't update itself" text changes to "Update with `brew upgrade` or by downloading the new version."
- Later: submit to `homebrew/cask` once the project meets Homebrew's notability rules; the tap stays until then.

Acceptance: on a clean account, `brew install --cask habitusnet/tap/ai-switch` installs the notarized app, it opens without a Gatekeeper warning, and `brew upgrade` from version N to N+1 keeps the journal and app data.

## Phase 2: Sparkle 2 built in (first release after the preview)

- Add Sparkle 2 as a Swift package dependency. `build.sh` copies `Sparkle.framework` into `Contents/Frameworks`, signs its XPC services, `Autoupdate` and `Updater.app` inside-out with the release identity, and adds Sparkle's license to the checked list. The ad-hoc development build keeps working (updates simply fail signature checks there).
- Feed: `appcast.xml` served from the website (`https://aiswitch.toolman.ch/appcast.xml`), HTTPS only, each item signed with the EdDSA key. The download itself stays on the DMG host.
- Key: the EdDSA private key is generated by the owner, kept in the owner's Keychain, and used only during the owner-approved release step. Only the public key goes into `Info.plist` (`SUPublicEDKey`).
- Consent: Sparkle's standard permission prompt on second launch; automatic checks once a day if allowed; automatic installs off (`SUAutomaticallyUpdate` false), so every install asks. No system profile is sent. A "Check for Updates…" item in the app menu and the menu-bar extra, and a toggle in Settings.
- Safety with the journal: the updater delegate postpones install and relaunch while `AppModel` reports busy work (an operation between `begin` and `finish`, a model download or load, or generation), and tells the person why. Unresolved recovery records stay as they are and still show after relaunch. Quitting for the update uses the app's normal quit path.
- Homebrew: the cask gains `auto_updates true`, so `brew upgrade` leaves a Sparkle-updated copy alone unless `--greedy` is used.
- Privacy page and `docs/` updated in the same change: what the check sends (the app version in the request and the usual HTTP data), where it goes, and how to turn it off.
- Tests: postponement while busy, the relaunch path keeping the journal, the Settings toggle, and the feed URL and public key in the packaged `Info.plist`. Release qualification adds a real update from version N to N+1 on a clean account, downloaded through Safari, matching the existing upgrade test.

## Left to the builder

- The exact Sparkle version (latest 2.x release at build time) and how the delegate reads `AppModel`'s busy state.
- Whether the cask bump is a script or a checklist step.
- The macOS 27 symbol for `depends_on macos:` in the cask.

## Owner gates

DECISIONS amendment, DMG host (Task 18), creating the public tap repository, generating the EdDSA key, and every signed release stay owner actions.
