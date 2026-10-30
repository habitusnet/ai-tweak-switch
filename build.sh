#!/bin/bash
# Build a native macOS bundle, including SwiftPM resources and MLX Metal libraries.
# Development: ./build.sh --no-install
# Optional Developer ID signing: SIGNING_IDENTITY='Developer ID Application: …' ./build.sh --no-install
set -euo pipefail
cd "$(dirname "$0")"
usage() { echo "Usage: ./build.sh [--no-install]
  Builds, packages, signs, and verifies build/AI Switch.app, then installs it to ~/Applications.
  --no-install  stop after build/AI Switch.app; the installed app is left untouched.
  Set SIGNING_IDENTITY='Developer ID Application: …' for a release signature (ad-hoc by default)."; }
if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then usage; exit 0; fi
if [[ $# -gt 1 || ( $# -eq 1 && "$1" != "--no-install" ) ]]; then
  echo "Unknown option: $*" >&2
  usage >&2
  exit 2
fi
if ! xcrun metal --version >/dev/null 2>&1; then
  echo "Missing Metal compiler. Install Apple's component: xcodebuild -downloadComponent MetalToolchain" >&2
  exit 1
fi
swift build -c release --build-system swiftbuild
BIN_DIR="$(swift build -c release --build-system swiftbuild --show-bin-path)"
APP="build/AI Switch.app"
STAGED="build/AI Switch.staging.app"
# Only generated staging output is replaced while compiling/signing.
rm -rf "$STAGED"
mkdir -p "$STAGED/Contents/MacOS" "$STAGED/Contents/Resources"
cp "$BIN_DIR/AISwitch" "$STAGED/Contents/MacOS/AISwitch"
for resource in "$BIN_DIR"/*.bundle; do
  [[ -d "$resource" ]] || continue
  cp -R "$resource" "$STAGED/Contents/Resources/"
done
if [[ ! -f "$STAGED/Contents/Resources/mlx-swift_Cmlx.bundle/Contents/Resources/default.metallib" &&
      ! -f "$STAGED/Contents/Resources/mlx-swift_Cmlx.bundle/default.metallib" ]]; then
  echo "MLX Metal library missing from build products; refusing to package an incomplete inference app." >&2
  exit 1
fi
cp Icon/AppIcon.icns "$STAGED/Contents/Resources/AppIcon.icns"
# Packaged preview artifacts require macOS 27.0 at launch, an intentional split from the
# macOS 14 compilation floor in Package.swift: development and CI still compile for 14.
cat > "$STAGED/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>AI Switch</string>
  <key>CFBundleIdentifier</key><string>ch.habitusnet.aiswitch</string>
  <key>CFBundleExecutable</key><string>AISwitch</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleShortVersionString</key><string>0.5.0</string>
  <key>CFBundleVersion</key><string>12</string>
  <key>LSMinimumSystemVersion</key><string>27.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
cp Package.resolved "$STAGED/Contents/Resources/Dependencies.resolved.json"
mkdir -p "$STAGED/Contents/Resources/DependencyLicenses"
for package in .build/checkouts/*; do
  [[ -d "$package" ]] || continue
  for license in "$package"/LICENSE "$package"/LICENSE.txt "$package"/LICENSE.md; do
    [[ -f "$license" ]] || continue
    cp "$license" "$STAGED/Contents/Resources/DependencyLicenses/$(basename "$package")-$(basename "$license")"
  done
done
if [[ -n "${SIGNING_IDENTITY:-}" ]]; then
  codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$STAGED"
else
  codesign --force --sign - "$STAGED"
fi
codesign --verify --strict "$STAGED"
rm -rf "$APP"
mv "$STAGED" "$APP"
echo "Built: $APP"
if [[ "${1:-}" != "--no-install" ]]; then
  if pgrep -x AISwitch >/dev/null; then
    echo "Quit AI Switch first so active work settles and recovery history remains consistent. Then rerun the installer." >&2
    exit 1
  fi
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/AI Switch.app"
  cp -R "$APP" "$HOME/Applications/"
  echo "Installed: $HOME/Applications/AI Switch.app"
fi
