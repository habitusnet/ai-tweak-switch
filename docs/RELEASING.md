# Releasing

How official builds are signed, notarized, packaged, and published. Each step that signs, notarizes, uploads, publishes, changes repository visibility, or announces needs explicit owner approval; see the [preview qualification plan](superpowers/plans/2026-10-30-preview-qualification.md). The latest release is **0.7.0 build 20** (2026-11-28); its record is in [VALIDATION.md](VALIDATION.md).

## Where releases live

| What | Where |
| --- | --- |
| DMG | GitHub Release `v<version>` on `habitusnet/ai-tweak-switch`, asset `AI.Switch-<version>.dmg` (GitHub stores the space in `AI Switch-<version>.dmg` as a dot) |
| Release notes | Generated from `CHANGELOG.md` by `scripts/release-notes.sh`; `.github/release.yml` groups the merged pull requests by label underneath |
| Homebrew | Cask `packaging/homebrew/ai-switch.rb`, copied to `Casks/ai-switch.rb` in the public `habitusnet/homebrew-tap` |
| Download page | `site/download.html` on https://aiswitch.toolman.ch (version, date, SHA-256) |

## Steps

1. **Cut.** Every code or resource change increments `CFBundleVersion` in `build.sh`. Rename the `## Unreleased` heading of `CHANGELOG.md` to `## <version> build <n> — <date> (…)`. Run `swift test` and `git diff --check`, and commit.
2. **Sign.** `SIGNING_IDENTITY='Developer ID Application: Habitusnet Consulting AG (B5A5D69S46)' ./build.sh --no-install`. Check `codesign --verify --strict --deep`, the bundle ID `ch.habitusnet.aiswitch`, the version and build, and `LSMinimumSystemVersion` 27.0. The hardened runtime needs no entitlements.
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
8. **Publish.** With owner approval: publish the release (this creates the tag), update `site/download.html` and `README.md`, and merge to `main` (merging publishes the website).
9. **Homebrew.** `scripts/make-cask.sh "build/AI Switch-<version>.dmg" https://github.com/habitusnet/ai-tweak-switch/releases/download/v<version>/AI.Switch-<version>.dmg`, then `scripts/tests/cask-audit.sh packaging/homebrew/ai-switch.rb`. Commit the cask; with owner approval copy it to the tap. `brew fetch --cask habitusnet/tap/ai-switch` must download the file and pass its checksum. The cask's download needs the repository to be public.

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
```

Both `make-dmg.sh` refusals must leave no `build/dmg-staging` or `build/*.dmg`. Never sign a fixture for these checks.

## Not in CI

`.github/workflows/test.yml` runs `swift test` only. Signing and notarization stay on the owner's Mac: putting the Developer ID certificate and notary key into GitHub secrets would be a separate owner decision. No protected Apple model assets are deleted by any release step.
