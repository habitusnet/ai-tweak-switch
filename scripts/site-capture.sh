#!/bin/bash
# Captures the website screenshots and screen recording of AI Switch.
#
# Run it on the Mac whose readings the site shows (docs/DECISIONS.md, 2026-11-18), following
# docs/website/CAPTURE.md; check every file for personal data before it is published.
# It never changes AI Switch's settings or data: it resizes the AI Switch window, switches the
# system appearance between light and dark (and puts it back), and takes window captures.
# You arrange each scene in the app; the script waits for Enter.
#
# Needs, for the app you run this from (Terminal): Accessibility (to resize the window and
# switch appearance) and Screen & System Audio Recording (to capture the window).
#
# Usage: ./site-capture.sh [output-dir]      (default: ~/Desktop/aiswitch-shots)
#        ./site-capture.sh --only <name>      (retake one shot, e.g. --only history)
set -euo pipefail

OUT="$HOME/Desktop/aiswitch-shots"
ONLY=""
case "${1:-}" in
  -h|--help) sed -n 2,13p "$0"; exit 0 ;;
  --only) ONLY="${2:?--only needs a shot name}" ;;
  "") ;;
  *) OUT="$1" ;;
esac
mkdir -p "$OUT"

APP="AI Switch"
WIDTH=1060; HEIGHT=740; LEFT=80; TOP=80

pgrep -xq "AISwitch" || pgrep -fq "AI Switch.app/Contents/MacOS" || {
  echo "Open AI Switch first, then run this again." >&2; exit 1; }

# Window lookup: CoreGraphics window id and bounds of AI Switch's main window.
HELPER="$(mktemp -t winid).swift"
trap 'rm -f "$HELPER"' EXIT
cat > "$HELPER" <<'SWIFT'
import CoreGraphics
import Foundation
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
let mine = list.filter { ($0[kCGWindowOwnerName as String] as? String) == "AI Switch" && ($0[kCGWindowLayer as String] as? Int) == 0 }
guard let w = mine.max(by: { a, b in
  let ra = a[kCGWindowBounds as String] as? [String: Double] ?? [:], rb = b[kCGWindowBounds as String] as? [String: Double] ?? [:]
  return (ra["Width"] ?? 0) * (ra["Height"] ?? 0) < (rb["Width"] ?? 0) * (rb["Height"] ?? 0)
}), let id = w[kCGWindowNumber as String] as? Int, let b = w[kCGWindowBounds as String] as? [String: Double] else {
  FileHandle.standardError.write("No AI Switch window on screen.\n".data(using: .utf8)!); exit(1)
}
print(id, Int(b["X"]!), Int(b["Y"]!), Int(b["Width"]!), Int(b["Height"]!))
SWIFT

window() { /usr/bin/swift "$HELPER"; }

place_window() {
  osascript -e "tell application \"$APP\" to activate" \
            -e "tell application \"System Events\" to tell process \"$APP\" to set position of window 1 to {$LEFT, $TOP}" \
            -e "tell application \"System Events\" to tell process \"$APP\" to set size of window 1 to {$WIDTH, $HEIGHT}" >/dev/null
  sleep 0.8
}

ORIGINAL_DARK="$(osascript -e 'tell application "System Events" to tell appearance preferences to get dark mode')"
set_dark() { osascript -e "tell application \"System Events\" to tell appearance preferences to set dark mode to $1" >/dev/null; sleep 1.6; }
restore_appearance() { set_dark "$ORIGINAL_DARK" || true; }
trap 'rm -f "$HELPER"; restore_appearance' EXIT

shoot() { # name, instructions
  local name="$1" what="$2"
  [ -n "$ONLY" ] && [ "$ONLY" != "$name" ] && return 0
  echo
  echo "── $name"
  echo "$what"
  place_window   # size it first, so the scene is arranged (and scrolled) at the captured size
  read -r -p "Arrange it, then press Enter (or type s to skip): " answer </dev/tty
  [ "$answer" = "s" ] && { echo "skipped"; return 0; }
  osascript -e "tell application \"$APP\" to activate" >/dev/null; sleep 0.5
  for scheme in light dark; do
    if [ "$scheme" = light ]; then set_dark false; else set_dark true; fi
    read -r id _ < <(window)
    screencapture -o -x -l "$id" "$OUT/$name-$scheme.png"
    echo "  saved $name-$scheme.png"
  done
  set_dark false
}

shoot hero              "Standard perspective, Overview selected. Scroll to the end, so What AI can reach sits right under the toolbar."
shoot standard-privacy  "Standard, Privacy selected. Scroll until Review settings AI Switch can't read is in the lower half of the window."
shoot privacy-review    "Standard, Privacy selected, the settings AI Switch can't read and the guided review visible."
shoot changed           "Standard, Overview with What changed leading (a change since the last review), before Mark as Reviewed."
shoot history           "Standard, History selected, showing the Siri change AI Switch made, with its Restore action."
shoot overview-advanced "Advanced perspective, Overview selected. Scroll until What AI can reach, its count line and the map are all in the window."
shoot harnesses         "Advanced, Harnesses selected, at least one installed tool with its evidence. Online checks off."

if [ -z "$ONLY" ] || [ "$ONLY" = demo ]; then
  echo
  echo "── demo (screen recording, 30 seconds, no sound)"
  echo "Set the scene: light appearance, Standard, Overview with one change pending."
  echo "When recording starts: scroll down to the map, back up to What changed, Mark as Reviewed,"
  echo "then go to History and restore the Siri change. Move the pointer slowly."
  read -r -p "Press Enter to start a 3-second countdown (or s to skip): " answer </dev/tty
  if [ "$answer" != "s" ]; then
    set_dark false; place_window
    read -r _ x y w h < <(window)
    for i in 3 2 1; do echo "  $i"; sleep 1; done
    echo "  recording… (30 s)"
    screencapture -v -V 30 -k -x -R "$x,$y,$w,$h" "$OUT/demo.mov"
    echo "  saved demo.mov"
  fi
fi

echo
echo "Done. Files are in $OUT."
echo "Check every file for personal data before it is published (docs/website/CAPTURE.md, section 3)."
