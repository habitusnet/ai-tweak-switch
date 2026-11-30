#!/bin/bash
# Prints the GitHub Release notes for one version: requirements, the DMG's SHA-256, how to install,
# and that version's CHANGELOG.md section.
#
# Usage: scripts/release-notes.sh <dmg-path>
#   The version comes from the DMG's name (AI Switch-<version>.dmg); the CHANGELOG heading must start
#   with "## <version> ". Nothing is uploaded; pipe the output to `gh release edit <tag> --notes-file -`.
# Exit:  0 printed, 1 input refused, 2 usage error.
set -euo pipefail

usage() { sed -n 2,8p "$0" | sed 's/^# \{0,1\}//'; }
[[ "${1:-}" == "-h" || "${1:-}" == "--help" ]] && { usage; exit 0; }
[[ $# -eq 1 ]] || { usage >&2; exit 2; }

DMG=$1
[[ -f "$DMG" ]] || { echo "No such DMG: $DMG" >&2; exit 1; }
NAME=$(basename "$DMG")
[[ "$NAME" =~ ^AI\ Switch-([0-9]+(\.[0-9]+)+)\.dmg$ ]] || { echo "$NAME is not named AI Switch-<version>.dmg" >&2; exit 1; }
VERSION=${BASH_REMATCH[1]}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SECTION=$(awk -v v="$VERSION" '
  index($0, "## " v " ") == 1 { on = 1; next }
  on && /^## / { exit }
  on { print }' "$ROOT/CHANGELOG.md" | sed 's#](docs/#](https://github.com/habitusnet/ai-tweak-switch/blob/main/docs/#g')   # release pages do not resolve repo-relative links
grep -q "[^[:space:]]" <<<"$SECTION" || { echo "CHANGELOG.md has no \"## $VERSION \" section" >&2; exit 1; }
SHA=$(shasum -a 256 "$DMG" | cut -d' ' -f1)
ASSET="AI.Switch-$VERSION.dmg"   # GitHub stores the space in the file name as a dot.

cat <<NOTES
**Technical Preview.** Requires a Mac with Apple silicon and macOS 27.0 or later. Tested environments are listed in [VALIDATION.md](https://github.com/habitusnet/ai-tweak-switch/blob/main/docs/VALIDATION.md).

**Download:** \`$ASSET\` below, signed with Developer ID (Habitusnet Consulting AG, B5A5D69S46) and notarized by Apple.
**SHA-256:** \`$SHA\`

Check the file before opening it:

\`\`\`sh
shasum -a 256 ~/Downloads/$ASSET
\`\`\`

Or install with Homebrew (Homebrew 7 and later ask you to trust the cask first):

\`\`\`sh
brew trust --cask habitusnet/tap/ai-switch
brew install --cask habitusnet/tap/ai-switch
\`\`\`

From 0.8.0, AI Switch can update itself once you allow update checks in Settings › Updates; it asks before every install. With Homebrew, \`brew upgrade --cask ai-switch\` updates it too. To move up from 0.7.0 or earlier, quit it and replace the app in Applications; your history, answers and models are kept. See the [website](https://aiswitch.toolman.ch/support) for recovery and removal.

## What's new
$SECTION
NOTES
