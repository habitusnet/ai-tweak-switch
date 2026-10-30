#!/bin/bash
# Requires a stapled Developer ID bundle and an existing notarytool Keychain profile.
set -euo pipefail
cd "$(dirname "$0")/.."
usage() { echo "Usage: SIGNING_IDENTITY='Developer ID Application: …' NOTARY_PROFILE=<keychain profile> ./scripts/make-dmg.sh
  Packages the stapled build/AI Switch.app as a signed, notarized, stapled, validated UDZO DMG.
  Notarize the app first with NOTARY_PROFILE=<keychain profile> ./scripts/notarize.sh."; }
if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then usage; exit 0; fi
if [[ $# -gt 0 ]]; then echo "Unknown option: $*" >&2; usage >&2; exit 2; fi
APP="build/AI Switch.app"
if [[ ! -d "$APP" ]]; then
  echo "No $APP to package. Build and notarize it first." >&2
  exit 1
fi
if ! xcrun stapler validate "$APP"; then
  echo 'The app is not stapled. Run scripts/notarize.sh first.' >&2
  exit 1
fi
if [[ -z "${SIGNING_IDENTITY:-}" ]]; then echo "SIGNING_IDENTITY is not set." >&2; usage >&2; exit 1; fi
if [[ -z "${NOTARY_PROFILE:-}" ]]; then echo "NOTARY_PROFILE is not set." >&2; usage >&2; exit 1; fi
VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")
STAGING="build/dmg-staging"
DMG="build/AI Switch-$VERSION.dmg"
rm -rf "$STAGING"
mkdir -p "$STAGING"
ditto "$APP" "$STAGING/AI Switch.app"
ln -s /Applications "$STAGING/Applications"
hdiutil create -volname 'AI Switch' -srcfolder "$STAGING" -ov -format UDZO "$DMG"
codesign --sign "$SIGNING_IDENTITY" --timestamp "$DMG"
xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$DMG"
xcrun stapler validate "$DMG"
shasum -a 256 "$DMG"
