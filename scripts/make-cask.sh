#!/bin/bash
# Writes the Homebrew cask for a published AI Switch release.
#
# Run it after make-dmg.sh, once the DMG's public download URL is known. It reads the version from
# the DMG's name (AI Switch-<version>.dmg) and its SHA-256 from the file, and writes the cask that
# the release step copies to Casks/ai-switch.rb in habitusnet/homebrew-tap. Never edit the cask
# by hand; run this again. It downloads nothing and changes nothing but the output file.
#
# Usage: scripts/make-cask.sh <dmg-path> <download-url> [--out <file>]
#        (default out: packaging/homebrew/ai-switch.rb)
# Exit:  0 written, 1 input refused (nothing written), 2 usage error.
set -euo pipefail

usage() { sed -n 2,11p "$0" | sed 's/^# \{0,1\}//'; }

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/packaging/homebrew/ai-switch.rb"
ARGS=()
while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    --out) [ $# -ge 2 ] || { echo "--out needs a file" >&2; exit 2; }; OUT="$2"; shift 2 ;;
    -*) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
    *) ARGS+=("$1"); shift ;;
  esac
done
[ ${#ARGS[@]} -eq 2 ] || { usage >&2; exit 2; }
DMG="${ARGS[0]}"; URL="${ARGS[1]}"

refuse() { echo "Refused: $1" >&2; exit 1; }

[ -f "$DMG" ] || refuse "no file at $DMG"
NAME="$(basename "$DMG")"
[[ "$NAME" =~ ^AI\ Switch-([0-9]+(\.[0-9]+)+)\.dmg$ ]] || refuse "$NAME is not named AI Switch-<version>.dmg"
VERSION="${BASH_REMATCH[1]}"
# Only plain, percent-encoded URL characters: no spaces, quotes, backslashes, # or control characters.
URL_CHARS='^https://[A-Za-z0-9._~:/?@!$&()*+,;=%-]+$'
[[ "$URL" =~ $URL_CHARS ]] || refuse "the download URL must be https and percent-encoded (no spaces, quotes, # or backslashes)"
# The file name at the end must be this version's DMG. GitHub stores "AI Switch-1.2.dmg" as
# "AI.Switch-1.2.dmg"; a percent-encoded space or a hyphen are accepted too.
LAST="${URL##*/}"
EXPECTED="AI(%20|\.|-)Switch-${VERSION//./\\.}\.dmg"
[[ "$LAST" =~ ^${EXPECTED}$ ]] || refuse "the download URL must end in AI%20Switch-$VERSION.dmg (or AI.Switch-$VERSION.dmg), not $LAST"
SHA="$(shasum -a 256 "$DMG" | cut -d' ' -f1)"
# Replace each whole occurrence of the version (not part of a longer number) with #{version}.
# perl, not ${URL//…}: bash 3.2 (/bin/bash on macOS) keeps the backslashes that bash 5 drops.
CASK_URL="$(V="$VERSION" U="$URL" perl -e '$u = $ENV{U}; $v = quotemeta $ENV{V}; $u =~ s/(?<![0-9])(?<![0-9]\.)$v(?![0-9])(?!\.[0-9])/#{version}/g; print $u')"

# Homebrew asks casks to name the download's source when it isn't the homepage's domain.
HOST="$(printf '%s' "$URL" | sed -E 's|^https://([^/:]+).*|\1|')"
VERIFIED=""
if [ "$HOST" != "aiswitch.toolman.ch" ]; then
  if [ "$HOST" = "github.com" ]; then
    VERIFIED="$(printf '%s' "$URL" | sed -E 's|^https://(github\.com/[^/]+/[^/]+/).*|\1|')"
  else
    VERIFIED="$HOST/"
  fi
fi
if [ -n "$VERIFIED" ]; then
  URL_STANZA="  url \"$CASK_URL\",
      verified: \"$VERIFIED\""
else
  URL_STANZA="  url \"$CASK_URL\""
fi

mkdir -p "$(dirname "$OUT")"
TMP="$(mktemp "$(dirname "$OUT")/.ai-switch.rb.XXXXXX")"
trap 'rm -f "$TMP"' EXIT
cat > "$TMP" <<CASK
cask "ai-switch" do
  version "$VERSION"
  sha256 "$SHA"

$URL_STANZA
  name "AI Switch"
  desc "Shows what Apple Intelligence, Siri and coding agents can reach"
  homepage "https://aiswitch.toolman.ch/"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on arch: :arm64
  depends_on macos: :golden_gate

  app "AI Switch.app"

  zap trash: [
    "~/Library/Application Support/AI Switch",
    "~/Library/Caches/ch.habitusnet.aiswitch",
    "~/Library/HTTPStorages/ch.habitusnet.aiswitch",
    "~/Library/Preferences/ch.habitusnet.aiswitch.plist",
    "~/Library/Saved Application State/ch.habitusnet.aiswitch.savedState",
  ]
end
CASK
chmod 644 "$TMP"
mv "$TMP" "$OUT"
trap - EXIT
echo "Wrote $OUT: version $VERSION, sha256 $SHA"
