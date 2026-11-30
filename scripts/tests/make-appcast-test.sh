#!/bin/bash
# Tests for scripts/make-appcast.sh. Plain bash: each case prints "ok <name>" or "FAIL <name>", and the
# script exits non-zero if any case failed. Fixtures are dummy files and a fake sign_update; no key is
# generated or read, nothing is signed, and nothing touches the network.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$ROOT/scripts/make-appcast.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
FAILED=0
URL='https://github.com/habitusnet/ai-tweak-switch/releases/download/v0.8.0/AI.Switch-0.8.0.dmg'
URL2='https://github.com/habitusnet/ai-tweak-switch/releases/download/v0.8.1/AI.Switch-0.8.1.dmg'
DATE='Sun, 29 Nov 2026 12:00:00 +0000'
# A syntactically valid signature: base64 of 64 bytes. Not a real signature of anything.
SIG="$(head -c 64 /dev/zero | tr '\0' 'a' | base64)"
SIG2="$(head -c 64 /dev/zero | tr '\0' 'b' | base64)"

pass() { echo "ok $1"; }
fail() { echo "FAIL $1${2:+: $2}"; FAILED=1; }

printf 'fixture dmg' > "$TMP/AI Switch-0.8.0.dmg"
printf 'fixture dmg 2' > "$TMP/AI Switch-0.8.1.dmg"
printf 'fixture' > "$TMP/AI Switch.dmg"
LEN="$(stat -f %z "$TMP/AI Switch-0.8.0.dmg")"

# creates_feed_with_item
OUT="$TMP/a/appcast.xml"
if "$SCRIPT" "$TMP/AI Switch-0.8.0.dmg" "$URL" --build 21 --ed-signature "$SIG" --date "$DATE" --out "$OUT" >/dev/null 2>&1 && [ -f "$OUT" ]; then
  missing=""
  for want in '<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">' \
              '<title>AI Switch 0.8.0</title>' "<pubDate>$DATE</pubDate>" \
              '<sparkle:version>21</sparkle:version>' '<sparkle:shortVersionString>0.8.0</sparkle:shortVersionString>' \
              '<sparkle:minimumSystemVersion>27.0</sparkle:minimumSystemVersion>' \
              '<sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>' \
              '<sparkle:fullReleaseNotesLink>https://github.com/habitusnet/ai-tweak-switch/releases/tag/v0.8.0</sparkle:fullReleaseNotesLink>' \
              "<enclosure url=\"$URL\" length=\"$LEN\" type=\"application/octet-stream\" sparkle:edSignature=\"$SIG\"/>"; do
    grep -qF -- "$want" "$OUT" || missing="$missing [$want]"
  done
  xmllint --noout "$OUT" 2>/dev/null || missing="$missing [well-formed]"
  [ -z "$missing" ] && pass creates_feed_with_item || fail creates_feed_with_item "missing$missing"
else
  fail creates_feed_with_item "script failed or wrote nothing"
fi

# same_input_same_output
OUT_B="$TMP/b/appcast.xml"
"$SCRIPT" "$TMP/AI Switch-0.8.0.dmg" "$URL" --build 21 --ed-signature "$SIG" --date "$DATE" --out "$OUT_B" >/dev/null 2>&1
if [ -f "$OUT" ] && cmp -s "$OUT" "$OUT_B"; then pass same_input_same_output; else fail same_input_same_output; fi

# newer_item_first
cp "$OUT" "$TMP/before.xml"
if "$SCRIPT" "$TMP/AI Switch-0.8.1.dmg" "$URL2" --build 22 --ed-signature "$SIG2" --date "$DATE" --out "$OUT" >/dev/null 2>&1 \
   && [ "$(grep -c '<item>' "$OUT")" = 2 ] \
   && [ "$(grep -n 'sparkle:version>22<' "$OUT" | cut -d: -f1)" -lt "$(grep -n 'sparkle:version>21<' "$OUT" | cut -d: -f1)" ] \
   && xmllint --noout "$OUT" 2>/dev/null; then
  pass newer_item_first
else
  fail newer_item_first
fi

# refuses_duplicate_build (and leaves the feed unchanged)
cp "$OUT" "$TMP/two.xml"
"$SCRIPT" "$TMP/AI Switch-0.8.1.dmg" "$URL2" --build 22 --ed-signature "$SIG2" --date "$DATE" --out "$OUT" >/dev/null 2>&1; got=$?
if [ "$got" = 1 ] && cmp -s "$OUT" "$TMP/two.xml"; then pass refuses_duplicate_build; else fail refuses_duplicate_build "exit $got"; fi

expect_refusal() { # name, expected exit, args...
  local name="$1" want="$2"; shift 2
  local out="$TMP/$name/appcast.xml"
  "$SCRIPT" "$@" --date "$DATE" --out "$out" >/dev/null 2>&1; local got=$?
  if [ "$got" = "$want" ] && [ ! -e "$out" ]; then pass "$name"; else fail "$name" "exit $got, file $( [ -e "$out" ] && echo written || echo absent)"; fi
}

expect_refusal refuses_short_signature 1 "$TMP/AI Switch-0.8.0.dmg" "$URL" --build 21 --ed-signature "$(head -c 32 /dev/zero | base64)"
expect_refusal refuses_garbage_signature 1 "$TMP/AI Switch-0.8.0.dmg" "$URL" --build 21 --ed-signature 'not a signature'
expect_refusal refuses_http_url 1 "$TMP/AI Switch-0.8.0.dmg" "${URL/https/http}" --build 21 --ed-signature "$SIG"
expect_refusal refuses_ampersand_url 1 "$TMP/AI Switch-0.8.0.dmg" 'https://example.invalid/x?a=1&b=2/AI.Switch-0.8.0.dmg' --build 21 --ed-signature "$SIG"
expect_refusal refuses_url_for_other_version 1 "$TMP/AI Switch-0.8.0.dmg" "$URL2" --build 21 --ed-signature "$SIG"
expect_refusal refuses_unversioned_name 1 "$TMP/AI Switch.dmg" 'https://example.invalid/AI.Switch.dmg' --build 21 --ed-signature "$SIG"
expect_refusal refuses_missing_dmg 1 "$TMP/AI Switch-9.9.9.dmg" 'https://example.invalid/AI.Switch-9.9.9.dmg' --build 21 --ed-signature "$SIG"
expect_refusal refuses_non_numeric_build 1 "$TMP/AI Switch-0.8.0.dmg" "$URL" --build 21a --ed-signature "$SIG"
expect_refusal refuses_http_notes 1 "$TMP/AI Switch-0.8.0.dmg" "$URL" --build 21 --ed-signature "$SIG" --notes-url 'http://example.invalid/notes'
expect_refusal usage_without_signature 2 "$TMP/AI Switch-0.8.0.dmg" "$URL" --build 21
expect_refusal usage_with_both_signature_sources 2 "$TMP/AI Switch-0.8.0.dmg" "$URL" --build 21 --ed-signature "$SIG" --sign-update /usr/bin/true
expect_refusal usage_unknown_option 2 "$TMP/AI Switch-0.8.0.dmg" "$URL" --bogus

# fake_sign_update: signs the DMG (-p prints the signature) and then the feed, before it is moved into place
FAKE="$TMP/bin/sign_update"; LOG="$TMP/sign.log"
mkdir -p "$TMP/bin"
cat > "$FAKE" <<FAKE
#!/bin/bash
echo "\$*" >> "$LOG"
[ "\$1" = "--account" ] && [ "\$2" = "ch.habitusnet.aiswitch" ] || exit 8
shift 2
if [ "\$1" = "-p" ]; then echo "$SIG"; exit 0; fi
case "\$1" in *.xml) printf '<!-- sparkle-signatures:\nedSignature: FAKE\nlength: 1\n-->\n' >> "\$1" ;; *) exit 9 ;; esac
FAKE
chmod +x "$FAKE"
OUT_C="$TMP/c/appcast.xml"
if "$SCRIPT" "$TMP/AI Switch-0.8.0.dmg" "$URL" --build 21 --sign-update "$FAKE" --date "$DATE" --out "$OUT_C" >/dev/null 2>&1 \
   && grep -qF "sparkle:edSignature=\"$SIG\"" "$OUT_C" && grep -qF 'edSignature: FAKE' "$OUT_C" \
   && grep -q '^--account ch.habitusnet.aiswitch -p .*AI Switch-0.8.0.dmg$' "$LOG" && grep -q 'appcast.xml$' "$LOG"; then
  pass fake_sign_update
else
  fail fake_sign_update
fi

# old_feed_signature_removed: adding an item strips the stale signature block (it must be signed again)
if "$SCRIPT" "$TMP/AI Switch-0.8.1.dmg" "$URL2" --build 22 --ed-signature "$SIG2" --date "$DATE" --out "$OUT_C" >/dev/null 2>&1 \
   && ! grep -q 'sparkle-signatures' "$OUT_C" && [ "$(grep -c '<item>' "$OUT_C")" = 2 ] && xmllint --noout "$OUT_C" 2>/dev/null; then
  pass old_feed_signature_removed
else
  fail old_feed_signature_removed
fi

# failed_feed_signing_writes_nothing
FAILING="$TMP/bin/failing_sign_update"
printf '#!/bin/bash\nif [ "$1" = "-p" ]; then echo "%s"; exit 0; fi\nexit 3\n' "$SIG" > "$FAILING"; chmod +x "$FAILING"
expect_refusal failed_feed_signing_writes_nothing 1 "$TMP/AI Switch-0.8.0.dmg" "$URL" --build 21 --sign-update "$FAILING"

# The live feed, site/appcast.xml, is never left unsigned. The cases run a copy of the script in a scratch
# tree, so "site/appcast.xml" is that tree's file and the repository's own feed is never the target.
LIVE_ROOT="$TMP/tree"; LIVE="$LIVE_ROOT/site/appcast.xml"
mkdir -p "$LIVE_ROOT/scripts" "$LIVE_ROOT/site" "$TMP/elsewhere"
cp "$SCRIPT" "$LIVE_ROOT/scripts/make-appcast.sh"
LIVE_SCRIPT="$LIVE_ROOT/scripts/make-appcast.sh"
cp "$OUT_C" "$TMP/signed-two.xml"   # two items, unsigned after the case above
"$LIVE_SCRIPT" "$TMP/AI Switch-0.8.0.dmg" "$URL" --build 21 --sign-update "$FAKE" --date "$DATE" >/dev/null 2>&1
if grep -qF 'edSignature: FAKE' "$LIVE" 2>/dev/null; then pass sign_update_writes_live_feed; else fail sign_update_writes_live_feed; fi
cp "$LIVE" "$TMP/live-before.xml" 2>/dev/null
ln -s "$LIVE" "$TMP/elsewhere/link.xml"

expect_live_refusal() { # name, then the --out arguments (none for the default)
  local name="$1"; shift
  local err; err="$("$LIVE_SCRIPT" "$TMP/AI Switch-0.8.1.dmg" "$URL2" --build 22 --ed-signature "$SIG2" --date "$DATE" "$@" 2>&1 >/dev/null)"; local got=$?
  if [ "$got" = 1 ] && cmp -s "$LIVE" "$TMP/live-before.xml" && printf '%s' "$err" | grep -qE 'unsigned|not a folder'; then
    pass "$name"
  else
    fail "$name" "exit $got, feed $(cmp -s "$LIVE" "$TMP/live-before.xml" && echo unchanged || echo changed)"
  fi
}
expect_live_refusal unsigned_refuses_default_live_feed
expect_live_refusal unsigned_refuses_explicit_live_feed --out "$LIVE"
expect_live_refusal unsigned_refuses_live_feed_by_other_path --out "$LIVE_ROOT/scripts/../site/appcast.xml"
expect_live_refusal unsigned_refuses_live_feed_by_symlink --out "$TMP/elsewhere/link.xml"
# Not in a subshell, so a failure here reaches FAILED.
cd "$LIVE_ROOT/site"; expect_live_refusal unsigned_refuses_live_feed_by_relative_path --out appcast.xml; cd "$ROOT"
# A path through a folder that doesn't exist yet only names the live feed once the script creates that folder.
expect_live_refusal unsigned_refuses_live_feed_through_missing_folder --out "$LIVE_ROOT/missing/../site/appcast.xml"

# A folder as --out would receive the staged appcast.xml by its own name.
expect_live_refusal unsigned_refuses_live_feed_folder --out "$LIVE_ROOT/site"
expect_live_refusal unsigned_refuses_live_feed_folder_with_slash --out "$LIVE_ROOT/site/"
expect_live_refusal unsigned_refuses_live_feed_folder_as_dot --out "$LIVE_ROOT/site/."
# Becomes the site folder only once the script creates "missing".
expect_live_refusal unsigned_refuses_live_feed_folder_through_missing_folder --out "$LIVE_ROOT/site/missing/.."

# unsigned_refuses_absent_live_feed: the refusal doesn't depend on the feed existing, and creates nothing
rm -f "$TMP/elsewhere/link.xml"; mv "$LIVE" "$TMP/live-moved.xml"
"$LIVE_SCRIPT" "$TMP/AI Switch-0.8.1.dmg" "$URL2" --build 22 --ed-signature "$SIG2" --date "$DATE" >/dev/null 2>&1; got=$?
if [ "$got" = 1 ] && [ ! -e "$LIVE" ] && [ -z "$(ls -A "$LIVE_ROOT/site")" ]; then pass unsigned_refuses_absent_live_feed; else fail unsigned_refuses_absent_live_feed "exit $got"; fi
mv "$TMP/live-moved.xml" "$LIVE"

# unsigned_scratch_copy_then_sign: the documented separate-signing path keeps the earlier items
SCRATCH="$TMP/scratch/appcast.xml"; mkdir -p "$TMP/scratch"; cp "$LIVE" "$SCRATCH"
if "$LIVE_SCRIPT" "$TMP/AI Switch-0.8.1.dmg" "$URL2" --build 22 --ed-signature "$SIG2" --date "$DATE" --out "$SCRATCH" >/dev/null 2>&1 \
   && [ "$(grep -c '<item>' "$SCRATCH")" = 2 ] && ! grep -q 'sparkle-signatures' "$SCRATCH" && cmp -s "$LIVE" "$TMP/live-before.xml"; then
  pass unsigned_scratch_copy_then_sign
else
  fail unsigned_scratch_copy_then_sign
fi

# no_network_or_key_generation: the script never fetches, uploads, or generates keys
if ! grep -Eq '\b(curl|wget|generate_keys|nc|scp|gh)\b' "$SCRIPT"; then pass no_network_or_key_generation; else fail no_network_or_key_generation; fi

# help_exits_zero
if "$SCRIPT" --help >/dev/null 2>&1; then pass help_exits_zero; else fail help_exits_zero; fi

exit $FAILED
