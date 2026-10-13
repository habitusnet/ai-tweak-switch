#!/bin/bash
# Build AI Switch.app (release), ad-hoc sign it, and install to ~/Applications.
#   ./build.sh            build + install
#   ./build.sh --no-install
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/AISwitch"
APP="build/AI Switch.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/AISwitch"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>AI Switch</string>
  <key>CFBundleIdentifier</key><string>local.groot.ai-switch</string>
  <key>CFBundleExecutable</key><string>AISwitch</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
echo "built: $APP"

if [[ "${1:-}" != "--no-install" ]]; then
  mkdir -p ~/Applications
  pkill -x AISwitch 2>/dev/null || true
  rm -rf ~/Applications/"AI Switch.app"
  cp -R "$APP" ~/Applications/
  echo "installed: ~/Applications/AI Switch.app  (open it: open ~/Applications/'AI Switch.app')"
fi
