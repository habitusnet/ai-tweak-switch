#!/bin/bash
# Credential-free tests for the updater parts of build.sh. Nothing is compiled or signed: swift, xcrun,
# codesign and install_name_tool are replaced on PATH by stubs that record being called, and every case
# must stop before them. Prints "ok <name>" or "FAIL <name>"; exits non-zero if any case failed.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
BUILD="$ROOT/build.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
FAILED=0
KEY="$(head -c 32 /dev/zero | tr '\0' 'k' | base64)"

pass() { echo "ok $1"; }
fail() { echo "FAIL $1${2:+: $2}"; FAILED=1; }

mkdir -p "$TMP/stubs"
for tool in swift xcrun codesign install_name_tool ditto; do
  printf '#!/bin/bash\necho "%s $*" >> "%s/called"\nexit 97\n' "$tool" "$TMP" > "$TMP/stubs/$tool"
  chmod +x "$TMP/stubs/$tool"
done
run() { env -u SIGNING_IDENTITY -u SPARKLE_PUBLIC_ED_KEY PATH="$TMP/stubs:/usr/bin:/bin" "$@"; }
nothing_called() { [ ! -e "$TMP/called" ]; }

# developer_id_without_key_refuses (before compiling or signing)
rm -f "$TMP/called"
run SIGNING_IDENTITY='Developer ID Application: Test' "$BUILD" --no-install >/dev/null 2>"$TMP/err"; got=$?
if [ "$got" = 1 ] && nothing_called && grep -q SPARKLE_PUBLIC_ED_KEY "$TMP/err"; then
  pass developer_id_without_key_refuses
else
  fail developer_id_without_key_refuses "exit $got, called: $(cat "$TMP/called" 2>/dev/null)"
fi

# malformed_key_refuses
for bad in 'abc' "$(head -c 31 /dev/zero | base64)" "$(head -c 64 /dev/zero | base64)"; do
  rm -f "$TMP/called"
  run SPARKLE_PUBLIC_ED_KEY="$bad" "$BUILD" --no-install >/dev/null 2>&1; got=$?
  if [ "$got" = 1 ] && nothing_called; then pass "malformed_key_refuses[$bad]"; else fail "malformed_key_refuses[$bad]" "exit $got"; fi
done

# plist_with_key
rm -f "$TMP/called"
if run SIGNING_IDENTITY='Developer ID Application: Test' SPARKLE_PUBLIC_ED_KEY="$KEY" "$BUILD" --print-info-plist > "$TMP/with.plist" 2>/dev/null \
   && nothing_called && plutil -lint -s "$TMP/with.plist" \
   && [ "$(plutil -extract SUPublicEDKey raw "$TMP/with.plist")" = "$KEY" ] \
   && [ "$(plutil -extract SUFeedURL raw "$TMP/with.plist")" = "https://aiswitch.toolman.ch/appcast.xml" ] \
   && [ "$(plutil -extract SUEnableAutomaticChecks raw "$TMP/with.plist")" = false ] \
   && [ "$(plutil -extract SUAllowsAutomaticUpdates raw "$TMP/with.plist")" = false ] \
   && [ "$(plutil -extract SUAutomaticallyUpdate raw "$TMP/with.plist")" = false ] \
   && [ "$(plutil -extract SUEnableSystemProfiling raw "$TMP/with.plist")" = false ] \
   && [ "$(plutil -extract SURequireSignedFeed raw "$TMP/with.plist")" = true ] \
   && [ "$(plutil -extract SUVerifyUpdateBeforeExtraction raw "$TMP/with.plist")" = true ] \
   && [ "$(plutil -extract LSMinimumSystemVersion raw "$TMP/with.plist")" = 27.0 ]; then
  pass plist_with_key
else
  fail plist_with_key
fi

# adhoc_plist_without_key: allowed, and carries no SUPublicEDKey (the app then says updates are unavailable)
rm -f "$TMP/called"
if run "$BUILD" --print-info-plist > "$TMP/without.plist" 2>/dev/null && nothing_called \
   && plutil -lint -s "$TMP/without.plist" && ! plutil -extract SUPublicEDKey raw "$TMP/without.plist" >/dev/null 2>&1 \
   && [ "$(plutil -extract SUFeedURL raw "$TMP/without.plist")" = "https://aiswitch.toolman.ch/appcast.xml" ]; then
  pass adhoc_plist_without_key
else
  fail adhoc_plist_without_key
fi

# license_and_signing_order: Sparkle's license is a required notice, and nested code is signed before the framework and app
if grep -q '.build/checkouts/Sparkle/LICENSE' "$BUILD" \
   && awk '/^sign "\$SPARKLE\/Versions\/B\/XPCServices\/Installer.xpc"/{a=NR} /^sign "\$SPARKLE"$/{b=NR} /^sign "\$STAGED"$/{c=NR} END{exit !(a && b && c && a<b && b<c)}' "$BUILD"; then
  pass license_and_signing_order
else
  fail license_and_signing_order
fi

# unknown_option
run "$BUILD" --bogus >/dev/null 2>&1; got=$?
if [ "$got" = 2 ]; then pass unknown_option; else fail unknown_option "exit $got"; fi

exit $FAILED
