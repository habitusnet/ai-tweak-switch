#!/bin/bash
# Imports reviewed captures from scripts/site-capture.sh into site/shots/.
# Run in the owner account, from the repo root, after every image has been checked by eye.
#
# Usage: scripts/site-shots-import.sh <folder-with-captures>
# Needs ffmpeg for the screen recording (brew install ffmpeg).
set -euo pipefail
SRC="${1:?usage: scripts/site-shots-import.sh <folder>}"
DEST="site/shots"
[ -d "$DEST" ] || { echo "Run from the repo root." >&2; exit 1; }

names=(hero standard-privacy privacy-review changed history overview-advanced harnesses)
for n in "${names[@]}"; do
  for s in light dark; do
    f="$SRC/$n-$s.png"
    if [ ! -f "$f" ]; then echo "missing: $n-$s.png (placeholder kept)"; continue; fi
    w=$(sips -g pixelWidth "$f" | awk '/pixelWidth/{print $2}'); h=$(sips -g pixelHeight "$f" | awk '/pixelHeight/{print $2}')
    if [ "$w" != 2120 ] || [ "$h" != 1480 ]; then
      echo "warning: $n-$s.png is ${w}x${h}, expected 2120x1480 (a 1060x740 window on a Retina display)"
    fi
    cp "$f" "$DEST/$n-$s.png"; echo "imported $n-$s.png"
  done
done

if [ -f "$SRC/demo.mov" ]; then
  command -v ffmpeg >/dev/null || { echo "ffmpeg is needed for demo.mov" >&2; exit 1; }
  ffmpeg -loglevel error -y -i "$SRC/demo.mov" -an -vf "scale=1060:-2,fps=30" \
    -c:v libx264 -preset slow -crf 26 -pix_fmt yuv420p -movflags +faststart "$DEST/demo.mp4"
  ffmpeg -loglevel error -y -ss 1 -i "$SRC/demo.mov" -frames:v 1 -vf "scale=2120:-2" "$DEST/demo-poster.png"
  echo "imported demo.mp4 ($(du -h "$DEST/demo.mp4" | cut -f1)) and demo-poster.png"
fi
echo "Now set the marker positions in site/index.html (How to read the map) against overview-advanced."
