#!/bin/bash
# Build a native macOS bundle, including SwiftPM resources and MLX Metal libraries.
# Development: ./build.sh --no-install
# Optional Developer ID signing: SIGNING_IDENTITY='Developer ID Application: …' SPARKLE_PUBLIC_ED_KEY=… ./build.sh --no-install
set -euo pipefail
cd "$(dirname "$0")"
usage() { echo "Usage: ./build.sh [--no-install | --print-info-plist]
  Builds, packages, signs, and verifies build/AI Switch.app, then installs it to ~/Applications.
  --no-install        stop after build/AI Switch.app; the installed app is left untouched.
  --print-info-plist  print the Info.plist this build would write, then stop (no build, no signing).
  Set SIGNING_IDENTITY='Developer ID Application: …' for a release signature (ad-hoc by default).
  Set SPARKLE_PUBLIC_ED_KEY to the updater's EdDSA public key (base64). A Developer ID build refuses to
  package without it; an ad-hoc build may omit it, and its updater then says updates are unavailable."; }
if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then usage; exit 0; fi
if [[ $# -gt 1 || ( $# -eq 1 && "$1" != "--no-install" && "$1" != "--print-info-plist" ) ]]; then
  echo "Unknown option: $*" >&2
  usage >&2
  exit 2
fi
# The updater's public key (only the public half; the private key stays in the owner's Keychain).
# Checked before anything is compiled or signed, so a refusal never leaves a partial package.
SPARKLE_KEY="${SPARKLE_PUBLIC_ED_KEY:-}"
if [[ -n "$SPARKLE_KEY" ]]; then
  # An Ed25519 public key is 32 bytes: 44 base64 characters ending in one "=".
  if [[ ! "$SPARKLE_KEY" =~ ^[A-Za-z0-9+/]{43}=$ ]] ||
     [[ "$(printf '%s' "$SPARKLE_KEY" | base64 -D 2>/dev/null | wc -c | tr -d ' ')" != "32" ]]; then
    echo "SPARKLE_PUBLIC_ED_KEY is not a base64 Ed25519 public key (32 bytes). Refusing to package." >&2
    exit 1
  fi
elif [[ -n "${SIGNING_IDENTITY:-}" ]]; then
  echo "A Developer ID build needs SPARKLE_PUBLIC_ED_KEY (the updater's EdDSA public key). Refusing to package." >&2
  exit 1
fi
# Packaged preview artifacts require macOS 27.0 at launch, an intentional split from the
# macOS 14 compilation floor in Package.swift: development and CI still compile for 14.
# Sparkle reads the SU* keys: the published HTTPS feed; no automatic checks until the person allows them in
# Settings (this also suppresses Sparkle's own permission prompt); never an automatic install; no system
# profile; and a signed feed, with each update verified before extraction.
write_info_plist() {
  local public_key_entry=""
  if [[ -n "$SPARKLE_KEY" ]]; then
    public_key_entry="
  <key>SUPublicEDKey</key><string>$SPARKLE_KEY</string>"
  fi
  cat <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>AI Switch</string>
  <key>CFBundleIdentifier</key><string>ch.habitusnet.aiswitch</string>
  <key>CFBundleExecutable</key><string>AISwitch</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleShortVersionString</key><string>0.8.0</string>
  <key>CFBundleVersion</key><string>21</string>
  <key>LSMinimumSystemVersion</key><string>27.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>© 2026 Habitusnet Consulting AG. A toolman tool. Technical Preview.</string>
  <key>SUFeedURL</key><string>https://aiswitch.toolman.ch/appcast.xml</string>
  <key>SUEnableAutomaticChecks</key><false/>
  <key>SUAllowsAutomaticUpdates</key><false/>
  <key>SUAutomaticallyUpdate</key><false/>
  <key>SUEnableSystemProfiling</key><false/>
  <key>SURequireSignedFeed</key><true/>
  <key>SUVerifyUpdateBeforeExtraction</key><true/>$public_key_entry
</dict></plist>
PLIST
}
if [[ "${1:-}" == "--print-info-plist" ]]; then write_info_plist; exit 0; fi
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
  # Test-target resource bundles can linger in the build folder from earlier `swift test` runs; never ship them.
  case "$(basename "$resource")" in *Tests.bundle) continue ;; esac
  cp -R "$resource" "$STAGED/Contents/Resources/"
done
if [[ ! -f "$STAGED/Contents/Resources/mlx-swift_Cmlx.bundle/Contents/Resources/default.metallib" &&
      ! -f "$STAGED/Contents/Resources/mlx-swift_Cmlx.bundle/default.metallib" ]]; then
  echo "MLX Metal library missing from build products; refusing to package an incomplete inference app." >&2
  exit 1
fi
cp Icon/AppIcon.icns "$STAGED/Contents/Resources/AppIcon.icns"
write_info_plist > "$STAGED/Contents/Info.plist"
plutil -lint -s "$STAGED/Contents/Info.plist"
# The updater framework (Sparkle 2, a binary package) goes to Contents/Frameworks; the executable finds it
# through an added @executable_path/../Frameworks rpath. ditto keeps the framework's symlinks.
SPARKLE_SOURCE="$BIN_DIR/Sparkle.framework"
if [[ ! -d "$SPARKLE_SOURCE" ]]; then
  echo "Sparkle.framework missing from build products ($SPARKLE_SOURCE); refusing to package an app that can't launch." >&2
  exit 1
fi
mkdir -p "$STAGED/Contents/Frameworks"
ditto "$SPARKLE_SOURCE" "$STAGED/Contents/Frameworks/Sparkle.framework"
if ! otool -l "$STAGED/Contents/MacOS/AISwitch" | grep -q "path @executable_path/../Frameworks "; then
  install_name_tool -add_rpath "@executable_path/../Frameworks" "$STAGED/Contents/MacOS/AISwitch"
fi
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
# Sparkle's LICENSE (MIT, followed by the licenses of the code it bundles) ships with its framework.
[[ -f .build/checkouts/Sparkle/LICENSE ]] || missing_notices="$missing_notices .build/checkouts/Sparkle/LICENSE"
if [[ -n "$missing_notices" ]]; then
  echo "Third-party license or notice files are missing; refusing to package without them:" >&2
  for item in $missing_notices; do echo "  $item" >&2; done
  echo "Run swift package resolve, then review the license list in build.sh if a dependency changed." >&2
  exit 1
fi
# Sign inside-out with one identity: Sparkle's XPC services, Autoupdate and Updater.app, the framework,
# then the app. Developer ID adds the hardened runtime and a timestamp; ad-hoc matches the app's own signature.
if [[ -n "${SIGNING_IDENTITY:-}" ]]; then
  sign() { codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$@"; }
else
  sign() { codesign --force --sign - "$@"; }
fi
SPARKLE="$STAGED/Contents/Frameworks/Sparkle.framework"
sign "$SPARKLE/Versions/B/XPCServices/Installer.xpc"
sign --preserve-metadata=entitlements "$SPARKLE/Versions/B/XPCServices/Downloader.xpc"
sign "$SPARKLE/Versions/B/Autoupdate"
sign "$SPARKLE/Versions/B/Updater.app"
sign "$SPARKLE"
sign "$STAGED"
codesign --verify --strict --deep "$STAGED"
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
