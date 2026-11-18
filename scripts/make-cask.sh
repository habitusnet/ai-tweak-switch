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
[[ "$URL" == https://* ]] || refuse "the download URL must use https"
[[ "$URL" == *"$VERSION"* ]] || refuse "the download URL doesn't name version $VERSION"
[[ "$URL" != *'"'* && "$URL" != *'\'* && "$URL" != *'#{'* ]] || refuse "the download URL contains quote, backslash or #{ characters"
SHA="$(shasum -a 256 "$DMG" | cut -d' ' -f1)"
CASK_URL="${URL//$VERSION/#\{version\}}"

mkdir -p "$(dirname "$OUT")"
TMP="$(mktemp "$(dirname "$OUT")/.ai-switch.rb.XXXXXX")"
trap 'rm -f "$TMP"' EXIT
cat > "$TMP" <<CASK
cask "ai-switch" do
  version "$VERSION"
  sha256 "$SHA"

  url "$CASK_URL"
  name "AI Switch"
  desc "Shows what Apple Intelligence, Siri and coding agents can reach"
  homepage "https://aiswitch.toolman.ch"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on arch: :arm64
  depends_on macos: ">= :golden_gate"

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
