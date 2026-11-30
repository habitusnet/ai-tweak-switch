#!/bin/bash
# Adds a release to the Sparkle appcast that the built-in updater reads (https://aiswitch.toolman.ch/appcast.xml).
#
# Run it after make-dmg.sh, once the DMG's public download URL is known. It reads the version from the
# DMG's name (AI Switch-<version>.dmg), its length from the file, and the build number from --build (or
# from build/AI Switch.app when its version matches). The DMG's EdDSA signature is either passed with
# --ed-signature, or made by Sparkle's sign_update when the owner passes its path with --sign-update;
# sign_update then also signs the feed, which the app requires (SURequireSignedFeed). With --ed-signature
# the feed is left unsigned, so that mode refuses to write site/appcast.xml, the file the website
# publishes: pass --out with a copy of it, sign and verify the copy, then move it into place. This script
# never generates a key, never reads one itself, downloads nothing, and changes nothing but the output file.
#
# Usage: scripts/make-appcast.sh <dmg-path> <download-url> (--ed-signature <sig> | --sign-update <path>)
#          [--key-account <name>] [--build <n>] [--notes-url <https-url>] [--date <RFC 822 date>] [--out <file>]
#        (default out: site/appcast.xml, with --sign-update only; default notes: the version's GitHub Release page)
# Exit:  0 written, 1 input refused (nothing written), 2 usage error.
set -euo pipefail

usage() { sed -n 2,16p "$0" | sed 's/^# \{0,1\}//'; }

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/site/appcast.xml"
APP_PLIST="$ROOT/build/AI Switch.app/Contents/Info.plist"
SIGNATURE=""; SIGN_UPDATE=""; KEY_ACCOUNT="ch.habitusnet.aiswitch"; BUILD=""; NOTES=""; DATE=""
ARGS=()
need() { [ "$2" -ge 2 ] || { echo "$1 needs a value" >&2; exit 2; }; }
while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    --out) need "$1" $#; OUT="$2"; shift 2 ;;
    --ed-signature) need "$1" $#; SIGNATURE="$2"; shift 2 ;;
    --sign-update) need "$1" $#; SIGN_UPDATE="$2"; shift 2 ;;
    --key-account) need "$1" $#; KEY_ACCOUNT="$2"; shift 2 ;;
    --build) need "$1" $#; BUILD="$2"; shift 2 ;;
    --notes-url) need "$1" $#; NOTES="$2"; shift 2 ;;
    --date) need "$1" $#; DATE="$2"; shift 2 ;;
    -*) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
    *) ARGS+=("$1"); shift ;;
  esac
done
[ ${#ARGS[@]} -eq 2 ] || { usage >&2; exit 2; }
if [ -n "$SIGNATURE" ] && [ -n "$SIGN_UPDATE" ]; then echo "Pass --ed-signature or --sign-update, not both." >&2; exit 2; fi
if [ -z "$SIGNATURE" ] && [ -z "$SIGN_UPDATE" ]; then echo "Pass --ed-signature <sig> or --sign-update <path>." >&2; usage >&2; exit 2; fi
DMG="${ARGS[0]}"; URL="${ARGS[1]}"

refuse() { echo "Refused: $1" >&2; exit 1; }

# True when the two paths name the same file, whether or not it exists yet.
same_file() {
  [ "$1" = "$2" ] && return 0
  [ "$1" -ef "$2" ] && return 0
  local a b
  a="$(cd "$(dirname "$1")" 2>/dev/null && pwd -P)" || return 1
  b="$(cd "$(dirname "$2")" 2>/dev/null && pwd -P)" || return 1
  [ "$a/$(basename "$1")" = "$b/$(basename "$2")" ]
}
LIVE="$ROOT/site/appcast.xml"
refuse_unsigned_live_feed() {
  if [ -z "$SIGN_UPDATE" ] && same_file "$OUT" "$LIVE"; then
    refuse "--ed-signature leaves the feed unsigned, and the app refuses an unsigned feed, so it never writes $LIVE. Use --sign-update, or copy the feed, pass the copy with --out, sign and verify it, then move it into place."
  fi
}
# mv into a folder would keep the staged file's name, appcast.xml, so a folder could stand in for the live feed.
case "$OUT" in */|.|..|*/.|*/..) refuse "--out must name a file, not a folder: $OUT" ;; esac
[ ! -d "$OUT" ] || refuse "--out must name a file, not a folder: $OUT"
refuse_unsigned_live_feed

[ -f "$DMG" ] || refuse "no file at $DMG"
NAME="$(basename "$DMG")"
[[ "$NAME" =~ ^AI\ Switch-([0-9]+(\.[0-9]+)+)\.dmg$ ]] || refuse "$NAME is not named AI Switch-<version>.dmg"
VERSION="${BASH_REMATCH[1]}"
# Plain, percent-encoded URL characters only: no spaces, quotes, ampersands, angle brackets, # or backslashes,
# so every value can go into the XML unescaped.
URL_CHARS='^https://[A-Za-z0-9._~:/?@!$()*+,;=%-]+$'
[[ "$URL" =~ $URL_CHARS ]] || refuse "the download URL must be https and percent-encoded (no spaces, quotes, &, # or backslashes)"
LAST="${URL##*/}"
EXPECTED="AI(%20|\.|-)Switch-${VERSION//./\\.}\.dmg"
[[ "$LAST" =~ ^${EXPECTED}$ ]] || refuse "the download URL must end in AI%20Switch-$VERSION.dmg (or AI.Switch-$VERSION.dmg), not $LAST"
NOTES="${NOTES:-https://github.com/habitusnet/ai-tweak-switch/releases/tag/v$VERSION}"
[[ "$NOTES" =~ $URL_CHARS ]] || refuse "the release notes URL must be https and percent-encoded"

if [ -z "$BUILD" ]; then
  [ -f "$APP_PLIST" ] || refuse "pass --build <n>; there is no $APP_PLIST to read it from"
  APP_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_PLIST" 2>/dev/null || true)"
  [ "$APP_VERSION" = "$VERSION" ] || refuse "build/AI Switch.app is version ${APP_VERSION:-unknown}, not $VERSION; pass --build <n>"
  BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP_PLIST" 2>/dev/null || true)"
fi
[[ "$BUILD" =~ ^[0-9]+$ ]] || refuse "the build number must be a whole number, not '$BUILD'"
DATE="${DATE:-$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')}"
[[ "$DATE" =~ ^[A-Z][a-z]{2},\ [0-9]{2}\ [A-Z][a-z]{2}\ [0-9]{4}\ [0-9]{2}:[0-9]{2}:[0-9]{2}\ [+-][0-9]{4}$ ]] \
  || refuse "the date must look like 'Sun, 29 Nov 2026 12:00:00 +0000'"
LENGTH="$(stat -f %z "$DMG")"

if [ -n "$SIGN_UPDATE" ]; then
  [ -x "$SIGN_UPDATE" ] || refuse "no executable sign_update at $SIGN_UPDATE"
  # -p prints only the signature. sign_update reads the private key from the owner's Keychain.
  SIGNATURE="$("$SIGN_UPDATE" --account "$KEY_ACCOUNT" -p "$DMG" | tr -d '[:space:]')" || refuse "sign_update failed"
fi
# An Ed25519 signature is 64 bytes: 88 base64 characters ending in "==".
[[ "$SIGNATURE" =~ ^[A-Za-z0-9+/]{86}==$ ]] && [ "$(printf '%s' "$SIGNATURE" | base64 -D 2>/dev/null | wc -c | tr -d ' ')" = 64 ] \
  || refuse "the EdDSA signature must be base64 of 64 bytes"

mkdir -p "$(dirname "$OUT")"
# From here on OUT is the folder's physical path plus a file name, so a path through a folder that didn't
# exist before mkdir (missing/../site/appcast.xml) is checked as what it now names.
OUT="$(cd "$(dirname "$OUT")" && pwd -P)/$(basename "$OUT")" || refuse "cannot resolve --out"
[ ! -d "$OUT" ] || refuse "--out must name a file, not a folder: $OUT"
refuse_unsigned_live_feed
# Staged next to the output as appcast.xml (sign_update treats only .xml files as feeds), then moved into place.
STAGE="$(mktemp -d "$(dirname "$OUT")/.appcast.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
TMP="$STAGE/appcast.xml"
ITEM="$STAGE/item.xml"
if [ -f "$OUT" ]; then
  # A previous feed signature no longer matches once an item is added, so it is removed; sign again afterwards.
  perl -0pe 's/<!-- sparkle-signatures:\n.*?-->\n?//s' "$OUT" > "$TMP"
else
  cat > "$TMP" <<'FEED'
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>AI Switch</title>
    <link>https://aiswitch.toolman.ch/</link>
    <description>Signed updates for AI Switch.</description>
    <language>en</language>
  </channel>
</rss>
FEED
fi
grep -q '</channel>' "$TMP" || refuse "$OUT has no </channel>; it isn't an appcast this script wrote"
if grep -qF "<sparkle:version>$BUILD</sparkle:version>" "$TMP"; then
  refuse "$OUT already has build $BUILD; every release needs a new build number"
fi

cat > "$ITEM" <<ITEM
    <item>
      <title>AI Switch $VERSION</title>
      <pubDate>$DATE</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>27.0</sparkle:minimumSystemVersion>
      <sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>
      <sparkle:fullReleaseNotesLink>$NOTES</sparkle:fullReleaseNotesLink>
      <description><![CDATA[<p>Release notes: <a href="$NOTES">$NOTES</a></p>]]></description>
      <enclosure url="$URL" length="$LENGTH" type="application/octet-stream" sparkle:edSignature="$SIGNATURE"/>
    </item>
ITEM
# Newest first: the new item goes before the first existing item (or the end of the channel).
awk -v itemfile="$ITEM" '
  BEGIN { while ((getline line < itemfile) > 0) item = item line "\n" }
  !done && (/<item>/ || /<\/channel>/) { printf "%s", item; done = 1 }
  { print }
' "$TMP" > "$TMP.new"
mv "$TMP.new" "$TMP"
if [ -n "$SIGN_UPDATE" ]; then
  # Signs the staged feed in place (the signature block is appended at its end).
  "$SIGN_UPDATE" --account "$KEY_ACCOUNT" "$TMP" >/dev/null || refuse "sign_update could not sign the feed; nothing was written"
fi
chmod 644 "$TMP"
mv "$TMP" "$OUT"
echo "Wrote $OUT: $VERSION build $BUILD, $LENGTH bytes"
if [ -n "$SIGN_UPDATE" ]; then
  echo "The feed is signed with sign_update."
else
  echo "The feed is unsigned. On the owner's Mac, sign it (sign_update \"$OUT\"), check it (sign_update --verify \"$OUT\"), then move it to $LIVE; the app refuses an unsigned feed."
fi
