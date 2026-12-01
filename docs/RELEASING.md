# Releasing

How official builds are signed, notarized, packaged, and published. Each step that signs, notarizes, uploads, publishes, changes repository visibility, or announces needs explicit owner approval; see the [preview qualification plan](superpowers/plans/2026-10-30-preview-qualification.md). The latest release is **0.8.1 build 22** (2026-12-01); its record is in [VALIDATION.md](VALIDATION.md).

## Where releases live

| What | Where |
| --- | --- |
| DMG | GitHub Release `v<version>` on `habitusnet/ai-tweak-switch`, asset `AI.Switch-<version>.dmg` (GitHub stores the space in `AI Switch-<version>.dmg` as a dot) |
| Release notes | Generated from `CHANGELOG.md` by `scripts/release-notes.sh`; `.github/release.yml` groups the merged pull requests by label underneath |
| Homebrew | Cask `packaging/homebrew/ai-switch.rb`, copied to `Casks/ai-switch.rb` in the public `habitusnet/homebrew-tap` |
| Download page | `site/download.html` on https://aiswitch.toolman.ch (version, date, SHA-256) |
| Updater feed | `site/appcast.xml`, served as https://aiswitch.toolman.ch/appcast.xml (the `SUFeedURL` in `build.sh`); written by `scripts/make-appcast.sh` and signed with the owner's EdDSA key |

## Updater key (once, owner only)

The built-in updater (Sparkle 2, from 0.8.0) checks a signed feed and verifies each DMG with an EdDSA key. The owner generates the key pair on the owner's Mac with Sparkle's `generate_keys` (in `.build/artifacts/sparkle/Sparkle/bin/` after `swift package resolve`); the private key stays in the owner's login Keychain and never enters the repository, CI, logs or notes. Only the public key is used by the build: `SPARKLE_PUBLIC_ED_KEY=<base64 public key>`. The key was generated on 2026-11-29 with `generate_keys --account ch.habitusnet.aiswitch`; its public key is `kXrwiQFk0ApBreqh3grXwkjv/hrjPi74rAeo/Ej7NPM=` (in every build from 0.8.0, so it can't change without breaking updates for installed copies). `make-appcast.sh` signs with that Keychain account by default (`--key-account` overrides it). Back up the private key with `generate_keys --account ch.habitusnet.aiswitch -x <file>` and keep the file offline: losing it means installed copies can't verify any later update. A Developer ID build refuses to package without it; an ad-hoc build may omit it, and its updater then says updates are unavailable in this build.

## Steps

1. **Cut.** Every code or resource change increments `CFBundleVersion` in `build.sh`. Rename the `## Unreleased` heading of `CHANGELOG.md` to `## <version> build <n> — <date> (…)`. Run `swift test` and `git diff --check`, and commit.
2. **Sign.** `SIGNING_IDENTITY='Developer ID Application: Habitusnet Consulting AG (B5A5D69S46)' SPARKLE_PUBLIC_ED_KEY=<public key> ./build.sh --no-install`. `build.sh` embeds `Sparkle.framework` in `Contents/Frameworks` and signs its `Installer.xpc`, `Downloader.xpc`, `Autoupdate` and `Updater.app`, then the framework, then the app, all with the same identity, hardened runtime and timestamp. Check `codesign --verify --strict --deep`, the bundle ID `ch.habitusnet.aiswitch`, the version and build, `LSMinimumSystemVersion` 27.0, and `SUPublicEDKey` and `SUFeedURL` in `Info.plist`. The hardened runtime needs no entitlements.
3. **Smoke.** `./scripts/smoke.sh` and `./scripts/smoke.sh --quality` against the signed resources.
4. **Notarize the app.** `NOTARY_PROFILE=<profile> ./scripts/notarize.sh` submits, staples, and assesses the bundle using the stored App Store Connect API key.
5. **DMG.** `SIGNING_IDENTITY='Developer ID Application: …' NOTARY_PROFILE=<profile> ./scripts/make-dmg.sh` packages the stapled app with an `/Applications` symlink as `build/AI Switch-<CFBundleShortVersionString>.dmg`: UDZO, timestamped signature, waited notarization, stapled and validated ticket, and the final SHA-256. Record the commit, both submission IDs, and the SHA-256.
6. **Draft release.** Push the commit, then:

   ```sh
   scripts/release-notes.sh "build/AI Switch-<version>.dmg" > notes.md
   gh release create v<version> "build/AI Switch-<version>.dmg" --draft --target <commit> \
     --title "AI Switch <version> (Technical Preview)" --notes-file notes.md
   ```

   A draft's page address changes whenever the draft is edited; get the current one with `gh release view v<version> --json url`.
7. **Validate the download.** Download the draft's asset in a browser, check the quarantine attribute and that the SHA-256 equals the recorded one, install from Finder, and open it (Gatekeeper first-open, non-translocated path). Then the upgrade over the installed copy.
8. **Appcast.** On the owner's Mac, after the draft's download URL is final:

   ```sh
   scripts/make-appcast.sh "build/AI Switch-<version>.dmg" \
     https://github.com/habitusnet/ai-tweak-switch/releases/download/v<version>/AI.Switch-<version>.dmg \
     --sign-update .build/artifacts/sparkle/Sparkle/bin/sign_update
   ```

   This adds the release to `site/appcast.xml` (newest first: version, build from `build/AI Switch.app`, length, `sparkle:edSignature`, minimum macOS 27.0, Apple silicon, and a link to the GitHub Release notes), then has `sign_update` sign the feed, both with the Keychain key (account `ch.habitusnet.aiswitch`, the script's `--key-account` default). Check that `sign_update --account ch.habitusnet.aiswitch --verify site/appcast.xml` succeeds, and commit the feed with the website changes.

   To sign the DMG separately, work on a copy. `--ed-signature` leaves the feed unsigned and the app refuses an unsigned feed (`SURequireSignedFeed`), so in that mode the script refuses to write `site/appcast.xml`, by default or by name:

   ```sh
   SIGN=.build/artifacts/sparkle/Sparkle/bin/sign_update
   cp site/appcast.xml build/appcast.xml        # start from the published feed, or the earlier releases are lost
   scripts/make-appcast.sh "build/AI Switch-<version>.dmg" <download-url> \
     --ed-signature "$("$SIGN" --account ch.habitusnet.aiswitch -p "build/AI Switch-<version>.dmg")" --out build/appcast.xml
   "$SIGN" --account ch.habitusnet.aiswitch build/appcast.xml
   "$SIGN" --account ch.habitusnet.aiswitch --verify build/appcast.xml && mv build/appcast.xml site/appcast.xml
   ```

   The copy must be named `.xml`, because `sign_update` treats only `.xml` files as feeds. It goes live with the merge in step 11, after the release is published (the feed points at its download) and the tap is updated.
9. **Publish the release.** With owner approval, publish the draft (this creates the tag). The DMG's download URL is now final; the website and the appcast are not live yet.
10. **Homebrew.** `scripts/make-cask.sh "build/AI Switch-<version>.dmg" https://github.com/habitusnet/ai-tweak-switch/releases/download/v<version>/AI.Switch-<version>.dmg`, then `scripts/tests/cask-audit.sh packaging/homebrew/ai-switch.rb`. Commit the cask; with owner approval copy it to the tap. `brew fetch --cask habitusnet/tap/ai-switch` must download the file and pass its checksum. The cask's download needs the repository to be public.
11. **Website and feed.** Update `site/download.html` and `README.md`, and merge to `main`; merging publishes the website and the appcast. This comes after the tap on purpose: the cask isn't marked `auto_updates`, so `brew upgrade` compares only its receipt with the tap, and a tap behind the feed could replace a copy Sparkle already updated with the older version.

## Recovering an interrupted notarization

Inspect `xcrun notarytool history --keychain-profile <profile>` and `xcrun notarytool log <id> --keychain-profile <profile>`, and resume the existing submission rather than resubmitting blindly. Any later code or resource change needs a new build number.

## Credential-free checks

Against the existing ad-hoc package:

```sh
bash -n scripts/make-dmg.sh
./scripts/make-dmg.sh --help                 # exit 0
./scripts/make-dmg.sh --bogus                # exit 2
env -u SIGNING_IDENTITY -u NOTARY_PROFILE ./scripts/make-dmg.sh  # exit 1: unstapled refusal
SIGNING_IDENTITY=x NOTARY_PROFILE=y ./scripts/make-dmg.sh        # same refusal, no staging/artifact/network
scripts/release-notes.sh --help              # exit 0
scripts/tests/make-cask-test.sh
scripts/tests/cask-audit-test.sh
scripts/tests/make-appcast-test.sh           # fake sign_update; no key, no signing, no network
scripts/tests/build-updater-test.sh          # build.sh key refusal and Info.plist, with compiler and codesign stubbed
```

Both `make-dmg.sh` refusals must leave no `build/dmg-staging` or `build/*.dmg`. Never sign a fixture for these checks.

## Not in CI

`.github/workflows/test.yml` runs `swift test` only. Signing and notarization stay on the owner's Mac: putting the Developer ID certificate and notary key into GitHub secrets would be a separate owner decision. No protected Apple model assets are deleted by any release step.
