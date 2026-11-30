#!/bin/bash
# Tests for scripts/make-cask.sh. Plain bash: each case prints "ok <name>" or "FAIL <name>",
# and the script exits non-zero if any case failed. Fixtures are dummy files, never real DMGs.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$ROOT/scripts/make-cask.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
FAILED=0
URL='https://example.invalid/releases/AI%20Switch-0.7.0.dmg'

pass() { echo "ok $1"; }
fail() { echo "FAIL $1${2:+: $2}"; FAILED=1; }

printf 'fixture' > "$TMP/AI Switch-0.7.0.dmg"
printf 'fixture 2' > "$TMP/AI Switch-0.7.1.dmg"
printf 'fixture' > "$TMP/AI Switch.dmg"
printf 'fixture 3' > "$TMP/AI Switch-1.0.dmg"
SHA="$(shasum -a 256 "$TMP/AI Switch-0.7.0.dmg" | cut -d' ' -f1)"
SHA2="$(shasum -a 256 "$TMP/AI Switch-0.7.1.dmg" | cut -d' ' -f1)"

# generates_cask
OUT="$TMP/a.rb"
if "$SCRIPT" "$TMP/AI Switch-0.7.0.dmg" "$URL" --out "$OUT" >/dev/null 2>&1 && [ -f "$OUT" ]; then
  missing=""
  for want in 'cask "ai-switch" do' 'version "0.7.0"' "sha256 \"$SHA\"" \
              'url "https://example.invalid/releases/AI%20Switch-#{version}.dmg"' \
              'app "AI Switch.app"' 'depends_on arch: :arm64' \
              'depends_on macos: :golden_gate' 'homepage "https://aiswitch.toolman.ch/"' \
              'zap trash: ['; do
    grep -qF -- "$want" "$OUT" || missing="$missing [$want]"
  done
  # Updating is opt-in in the app, so the cask must not tell Homebrew to skip it in `brew upgrade`.
  grep -q 'auto_updates' "$OUT" && missing="$missing [no auto_updates]"
  grep -q 'delete:' "$OUT" && missing="$missing [no delete:]"
  grep -q '\\' "$OUT" && missing="$missing [no backslash]"
  [ -z "$missing" ] && pass generates_cask || fail generates_cask "missing$missing"
else
  fail generates_cask "script failed or wrote nothing"
fi

# same_input_same_output
OUT2="$TMP/b.rb"
"$SCRIPT" "$TMP/AI Switch-0.7.0.dmg" "$URL" --out "$OUT2" >/dev/null 2>&1
if [ -f "$OUT" ] && [ -f "$OUT2" ] && cmp -s "$OUT" "$OUT2"; then pass same_input_same_output; else fail same_input_same_output; fi

# bump_replaces_version
OUT3="$TMP/c.rb"
if "$SCRIPT" "$TMP/AI Switch-0.7.1.dmg" 'https://example.invalid/releases/AI%20Switch-0.7.1.dmg' --out "$OUT3" >/dev/null 2>&1 \
   && grep -qF 'version "0.7.1"' "$OUT3" && grep -qF "sha256 \"$SHA2\"" "$OUT3" && [ -f "$OUT" ] \
   && [ "$(grep '^  url ' "$OUT")" = "$(grep '^  url ' "$OUT3")" ]; then
  pass bump_replaces_version
else
  fail bump_replaces_version
fi

expect_refusal() { # name, expected exit, args...
  local name="$1" want="$2"; shift 2
  local out="$TMP/$name.rb"
  "$SCRIPT" "$@" --out "$out" >/dev/null 2>&1; local got=$?
  if [ "$got" = "$want" ] && [ ! -e "$out" ]; then pass "$name"; else fail "$name" "exit $got, file $( [ -e "$out" ] && echo written || echo absent)"; fi
}

expect_refusal refuses_http_url 1 "$TMP/AI Switch-0.7.0.dmg" 'http://example.invalid/releases/AI%20Switch-0.7.0.dmg'
expect_refusal refuses_unversioned_name 1 "$TMP/AI Switch.dmg" 'https://example.invalid/releases/AI%20Switch.dmg'
expect_refusal refuses_url_for_other_version 1 "$TMP/AI Switch-0.7.0.dmg" 'https://example.invalid/releases/AI%20Switch-0.6.0.dmg'
expect_refusal refuses_url_for_longer_version 1 "$TMP/AI Switch-0.7.0.dmg" 'https://example.invalid/releases/AI%20Switch-10.7.0.dmg'
expect_refusal refuses_url_for_patch_version 1 "$TMP/AI Switch-1.0.dmg" 'https://example.invalid/releases/AI%20Switch-1.0.1.dmg'
expect_refusal refuses_unencoded_space 1 "$TMP/AI Switch-0.7.0.dmg" 'https://example.invalid/releases/AI Switch-0.7.0.dmg'
expect_refusal refuses_newline_in_url 1 "$TMP/AI Switch-0.7.0.dmg" "$(printf 'https://example.invalid/x\n/AI%%20Switch-0.7.0.dmg')"
expect_refusal refuses_quote_in_url 1 "$TMP/AI Switch-0.7.0.dmg" 'https://example.invalid/"x/AI%20Switch-0.7.0.dmg'
expect_refusal refuses_missing_dmg 1 "$TMP/AI Switch-9.9.9.dmg" 'https://example.invalid/releases/AI%20Switch-9.9.9.dmg'

# github_asset_name: GitHub stores "AI Switch-0.7.0.dmg" as "AI.Switch-0.7.0.dmg", under a v0.7.0 tag
OUT4="$TMP/d.rb"
if "$SCRIPT" "$TMP/AI Switch-0.7.0.dmg" 'https://github.com/habitusnet/ai-tweak-switch/releases/download/v0.7.0/AI.Switch-0.7.0.dmg' --out "$OUT4" >/dev/null 2>&1 \
   && grep -qxF '  url "https://github.com/habitusnet/ai-tweak-switch/releases/download/v#{version}/AI.Switch-#{version}.dmg"' "$OUT4" \
   && ! grep -q 'verified:' "$OUT4"; then
  pass github_asset_name
else
  fail github_asset_name
fi

# no_verified_on_homepage_domain (Homebrew 7 deprecates `verified:` everywhere)
OUT5="$TMP/e.rb"
if "$SCRIPT" "$TMP/AI Switch-0.7.0.dmg" 'https://aiswitch.toolman.ch/releases/AI%20Switch-0.7.0.dmg' --out "$OUT5" >/dev/null 2>&1 \
   && ! grep -q 'verified:' "$OUT5"; then
  pass no_verified_on_homepage_domain
else
  fail no_verified_on_homepage_domain
fi

# help_and_bogus_flag
"$SCRIPT" --help >/dev/null 2>&1; h=$?
"$SCRIPT" --bogus >/dev/null 2>&1; b=$?
[ "$h" = 0 ] && [ "$b" = 2 ] && pass help_and_bogus_flag || fail help_and_bogus_flag "help $h, bogus $b"

exit $FAILED
