# Built-in updater (Sparkle 2)

Status: built on `feat/0.8-updater` for 0.8.0 under the owner's decisions of 2026-11-18 and 2026-11-29 (`docs/DECISIONS.md`) and the roadmap in `2026-11-18-updates-roadmap-design.md`. Older macOS versions and Intel Macs stay out of scope.

## Behavior

- **Consent first.** Settings has an Updates section that asks once: "Check for updates from aiswitch.toolman.ch?" with Allow and Don't Allow. Until the person answers Allow, nothing contacts the feed: the Sparkle updater is not even started, and its delegate (`updater(_:mayPerform:)`) refuses every check while the answer is not Allow. The answer can be changed at any time.
- **Check for Updates…** appears in the app menu (after About), in the menu-bar panel, and in Settings. It is disabled, with the reason as its tooltip, when the build carries no update key or the person has not allowed checks.
- **Automatic checks** are a separate toggle, off by default, available only after Allow. When on, Sparkle checks on its own schedule (its default interval; daily is Sparkle's default and is not changed here).
- **Never installs without asking.** `Info.plist` sets `SUAllowsAutomaticUpdates` and `SUAutomaticallyUpdate` to false, so Sparkle never downloads and installs silently; every install goes through Sparkle's own dialog. `SUEnableAutomaticChecks` is false in `Info.plist`, which also suppresses Sparkle's own permission prompt (Sparkle header `SPUUpdaterDelegate.h`), so AI Switch's question is the only one. `SUEnableSystemProfiling` is false: no system profile is sent.
- **Postponed while work is in progress.** When the person chooses Install and Relaunch, Sparkle asks the delegate `updater(_:shouldPostponeRelaunchForUpdate:untilInvokingBlock:)`. If `AppModel` is busy (a Siri change or restore, reclamation, model download, validation, load, generation, unload, clear, login registration) or quitting, the delegate keeps the install handler, returns true, and says why. Settings and the menu-bar panel then show "Update ready" with Install and Relaunch, enabled only once nothing is busy. Install never resumes by itself.
- **Quit path.** Sparkle quits the app through `NSApp.terminate`, which reaches `AppDelegate.applicationShouldTerminate` and so the app's normal quit confirmation; unresolved recovery records stay on disk and show after relaunch.
- **Unavailable builds.** A build without a valid `SUPublicEDKey` (every ad-hoc development build unless the key is supplied) never starts Sparkle; the Updates section says "Updates are unavailable in this build" and points to the website.

## Safety boundaries

- Feed: `SUFeedURL` `https://aiswitch.toolman.ch/appcast.xml`, HTTPS only. The app treats any other feed URL as unavailable.
- Signatures: the DMG enclosure carries `sparkle:edSignature` (EdDSA). `SURequireSignedFeed` and `SUVerifyUpdateBeforeExtraction` are true (Sparkle 2.9 signed feeds), so an unsigned or altered appcast is refused by the client. Release notes are carried as an HTML `<description>` inside the signed feed plus `sparkle:fullReleaseNotesLink` (opened in the browser only), because a signed feed also requires signed external release notes (`SPUUIBasedUpdateDriver.m`).
- Apple's code signature still applies; `build.sh` re-signs `Sparkle.framework` and its `Downloader.xpc`, `Installer.xpc`, `Autoupdate` and `Updater.app` inside-out with the same identity (hardened runtime and timestamp for Developer ID, ad-hoc otherwise), following Sparkle's documented order, then the app.
- A Developer ID build (`SIGNING_IDENTITY` set) refuses to package without a valid `SPARKLE_PUBLIC_ED_KEY` (base64 of 32 bytes); the check runs before compiling or signing. Only the public key ever enters the repository's build output; the private key stays in the owner's Keychain.
- No key generation, signing or upload is done by any script in this change. `scripts/make-appcast.sh` takes a signature as an argument, or runs Sparkle's `sign_update` only when the owner passes its path.

## Data kept

Two `UserDefaults` keys: `updateConsent` (`unanswered` / `allowed` / `declined`) and `updateAutomaticChecks` (Bool). Sparkle keeps its own `SU*` keys in the same domain (last check time, skipped version). Nothing is written to the journal; an update check is not an operation record. The diagnostic export is unchanged.

## Evidence-gated (open)

- The real feed, key and first signed appcast; an N to N+1 update on a clean account, downloaded through Safari; that the quit confirmation and Sparkle's installer cooperate when the person picks Keep Open (Sparkle then waits; not observed).
- Whether `SUEnableAutomaticChecks` false in `Info.plist` and the delegate fully stop Sparkle's second-launch prompt on macOS 27 (from Sparkle's header, not observed).
- The Privacy page and `site/download.html` text about update checks (integrator).
- Whether the menu-bar-only app (`LSUIElement`) shows the app-menu item; the panel and Settings carry it regardless.
- `Sparkle.framework` is universal (arm64 and x86_64) as shipped by Sparkle; it is not thinned. This is not an Intel support claim.

## Tests

- Core `UpdatePolicyTests`: consent defaults, check gating, configuration validation (key length, feed URL), postponement reasons, the install gate keeping and releasing the handler only when idle, preference persistence.
- App `UpdaterModelTests`: `AppModel.updateInstallBlocker` is nil when idle and names the work during a held generation; `SoftwareUpdater` never starts without a key and keeps consent in the injected defaults.
- `scripts/tests/make-appcast-test.sh`: item contents, newest first, duplicate build refused, signature validation, a fake `sign_update`, no network, existing signature block removed.
- `scripts/tests/build-updater-test.sh`: the Developer ID refusal without a key and the `Info.plist` keys with and without one, through `build.sh --print-info-plist` (no build, no signing).
