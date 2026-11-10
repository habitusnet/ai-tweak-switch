# Releasing

How official builds are signed, notarized, and packaged. Each step that signs, notarizes, or publishes needs explicit owner approval; see the [preview qualification plan](superpowers/plans/2026-10-30-preview-qualification.md).

Release builds are signed with `SIGNING_IDENTITY='Developer ID Application: Habitusnet Consulting AG (B5A5D69S46)' ./build.sh --no-install`; the hardened runtime needs no entitlements. `NOTARY_PROFILE=<profile> ./scripts/notarize.sh` submits, staples, and assesses the signed bundle using the stored App Store Connect API key. The latest notarized build is 0.4.0 build 11 (2026-10-17); its stapled bundle and a quarantined copy passed Gatekeeper assessment. Launching a copy actually downloaded through a browser is still untested.

After app notarization, `SIGNING_IDENTITY='Developer ID Application: …' NOTARY_PROFILE=<profile> ./scripts/make-dmg.sh` packages the exact stapled app with an `/Applications` symlink as `build/AI Switch-<CFBundleShortVersionString>.dmg`. It creates a UDZO image, signs it with a timestamp, waits for notarization, staples and validates the DMG ticket, and prints the final SHA-256 for the download page. The script refuses a missing or unstapled app before checking credentials and before staging, signing, or network activity.

Credential-free checks against the existing ad-hoc package are:

```sh
bash -n scripts/make-dmg.sh
./scripts/make-dmg.sh --help                 # exit 0
./scripts/make-dmg.sh --bogus                # exit 2
env -u SIGNING_IDENTITY -u NOTARY_PROFILE ./scripts/make-dmg.sh  # exit 1: unstapled refusal
SIGNING_IDENTITY=x NOTARY_PROFILE=y ./scripts/make-dmg.sh        # same refusal, no staging/artifact/network
```

Both refusals must leave no `build/dmg-staging` or `build/*.dmg`. Actual signing, notarization, DMG creation, download/install validation, and publication remain subject to the explicit owner-approval gates in the [preview qualification plan](superpowers/plans/2026-10-30-preview-qualification.md), not ordinary development checks.

Remaining qualification includes older-OS/hardware coverage, contextual permission denial/revocation, failure injection around real mutations, accessibility and extended lifecycle checks, numerical overhead/cancellation budgets, and launch of a downloaded notarized copy. No protected Apple model assets are deleted. Additional OS controls require their own evidence and recovery semantics.
