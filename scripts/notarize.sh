#!/bin/bash
# Requires a Developer ID signed bundle and an existing notarytool Keychain profile.
set -euo pipefail
cd "$(dirname "$0")/.."
usage() { echo "Usage: NOTARY_PROFILE=<keychain profile> ./scripts/notarize.sh
  Submits build/AI Switch.app to Apple's notary service, waits, staples the ticket, and assesses it.
  Build it first with SIGNING_IDENTITY='Developer ID Application: …' ./build.sh --no-install.
  Create the profile once with: xcrun notarytool store-credentials <profile>"; }
if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then usage; exit 0; fi
if [[ $# -gt 0 ]]; then echo "Unknown option: $*" >&2; usage >&2; exit 2; fi
if [[ -z "${NOTARY_PROFILE:-}" ]]; then echo "NOTARY_PROFILE is not set." >&2; usage >&2; exit 1; fi
APP="build/AI Switch.app"
if [[ ! -d "$APP" ]]; then
  echo "No $APP to notarize. Build it first with SIGNING_IDENTITY='Developer ID Application: …' ./build.sh --no-install" >&2
  exit 1
fi
codesign --verify --strict "$APP"
# Authority lines need --verbose=2; capture first so grep -q cannot SIGPIPE codesign under pipefail.
SIGNATURE=$(codesign -dv --verbose=2 "$APP" 2>&1)
if ! /usr/bin/grep -q 'Authority=Developer ID Application:' <<<"$SIGNATURE"; then
  echo 'Build with SIGNING_IDENTITY set to a Developer ID Application identity first.' >&2
  exit 1
fi
ditto -c -k --keepParent "$APP" "build/AI Switch-notarization.zip"
xcrun notarytool submit "build/AI Switch-notarization.zip" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
spctl --assess --type execute --verbose "$APP"
echo 'Notarized locally. Validate a downloaded/quarantined copy before public distribution.'
