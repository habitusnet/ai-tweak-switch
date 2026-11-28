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
# Packaged previews are Apple silicon only; refuse a missing, x86_64, or universal executable.
ARCHS="$(lipo -archs "$STAGED/Contents/MacOS/AISwitch" 2>/dev/null || true)"
if [[ "$ARCHS" != "arm64" ]]; then
  echo "Expected an arm64-only AISwitch executable, found: ${ARCHS:-unknown}. Refusing to package." >&2
  exit 1
fi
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
  <key>CFBundleShortVersionString</key><string>0.7.0</string>
  <key>CFBundleVersion</key><string>20</string>
  <key>LSMinimumSystemVersion</key><string>27.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>© 2026 Habitusnet Consulting AG. A toolman tool. Technical Preview.</string>
</dict></plist>
PLIST
cp Package.resolved "$STAGED/Contents/Resources/Dependencies.resolved.json"
LICENSES="$STAGED/Contents/Resources/DependencyLicenses"
mkdir -p "$LICENSES"
missing_notices=""
for package in .build/checkouts/*; do
  [[ -d "$package" ]] || continue
  # Only packages pinned in Package.resolved ship; a stale checkout left behind by an old resolution is skipped.
  grep -qiE "\"location\" : \"[^\"]*/$(basename "$package")(\.git)?\"" Package.resolved || continue
  found_license=""
  for license in "$package"/LICENSE "$package"/LICENSE.txt "$package"/LICENSE.md; do
    [[ -f "$license" ]] || continue
    cp "$license" "$LICENSES/$(basename "$package")-$(basename "$license")"
    found_license=1
  done
  [[ -n "$found_license" ]] || missing_notices="$missing_notices $package/LICENSE"
  # Apache-2.0 packages carry a NOTICE that must travel with the binary.
  for notice in "$package"/NOTICE "$package"/NOTICE.txt "$package"/NOTICE.md; do
    [[ -f "$notice" ]] || continue
    cp "$notice" "$LICENSES/$(basename "$package")-$(basename "$notice")"
  done
done
# Reviewed list of native code vendored inside mlx-swift and compiled into the app (Source/Cmlx).
# Each entry is "source path|packaged name". Review this list whenever mlx-swift is updated.
# Not listed: mlx-swift-lm's vendored xgrammar and picojson. They belong to its MLXGuidedGeneration target,
# which AI Switch doesn't import (and Package.swift also disables the FoundationModelsIntegration trait), so
# neither is linked into the app. Add them here if that target is ever used.
VENDORED_LICENSES="
.build/checkouts/mlx-swift/Source/Cmlx/mlx/LICENSE|mlx-swift-vendored-mlx-LICENSE
.build/checkouts/mlx-swift/Source/Cmlx/mlx-c/LICENSE|mlx-swift-vendored-mlx-c-LICENSE
.build/checkouts/mlx-swift/Source/Cmlx/metal-cpp/LICENSE.txt|mlx-swift-vendored-metal-cpp-LICENSE.txt
.build/checkouts/mlx-swift/Source/Cmlx/fmt/LICENSE|mlx-swift-vendored-fmt-LICENSE
.build/checkouts/mlx-swift/Source/Cmlx/json/LICENSE.MIT|mlx-swift-vendored-nlohmann-json-LICENSE.MIT
"
for entry in $VENDORED_LICENSES; do
  vendored="${entry%%|*}"
  if [[ -f "$vendored" ]]; then
    cp "$vendored" "$LICENSES/${entry#*|}"
  else
    missing_notices="$missing_notices $vendored"
  fi
done
# Known Apache-2.0 NOTICE files; a dependency update must not silently drop one.
for notice in .build/checkouts/swift-crypto/NOTICE.txt .build/checkouts/swift-asn1/NOTICE.txt; do
  [[ -f "$notice" ]] || missing_notices="$missing_notices $notice"
done
if [[ -n "$missing_notices" ]]; then
  echo "Third-party license or notice files are missing; refusing to package without them:" >&2
  for item in $missing_notices; do echo "  $item" >&2; done
  echo "Run swift package resolve, then review the license list in build.sh if a dependency changed." >&2
  exit 1
fi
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
