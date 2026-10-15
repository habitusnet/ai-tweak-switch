#!/bin/bash
# Run real-model checks in a separate bundle with the release app's exact resources.
# Explicit --download can fetch ~148 MB (small) or ~880 MB (--quality).
set -euo pipefail
cd "$(dirname "$0")/.."
APP="build/AI Switch.app"
SMOKE="build/AI Switch Smoke.app"
[[ -d "$APP/Contents/Resources" ]] || { echo 'Run ./build.sh --no-install first.' >&2; exit 1; }
BIN_DIR="$(swift build -c release --build-system swiftbuild --show-bin-path)"
mkdir -p "$SMOKE/Contents/MacOS"
cp "$BIN_DIR/AISwitchSmoke" "$SMOKE/Contents/MacOS/AISwitchSmoke"
rm -rf "$SMOKE/Contents/Resources"
cp -R "$APP/Contents/Resources" "$SMOKE/Contents/Resources"
cat > "$SMOKE/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>ch.habitusnet.aiswitch.smoke</string>
<key>CFBundleExecutable</key><string>AISwitchSmoke</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST
codesign --force --sign - "$SMOKE"
exec "$SMOKE/Contents/MacOS/AISwitchSmoke" --run --library "$PWD/.build/smoke-models" "$@"
