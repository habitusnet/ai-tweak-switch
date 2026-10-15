#!/bin/bash
# Requires a Developer ID signed bundle and an existing notarytool Keychain profile.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${NOTARY_PROFILE:?Set NOTARY_PROFILE to your existing notarytool Keychain profile}"
APP="build/AI Switch.app"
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
