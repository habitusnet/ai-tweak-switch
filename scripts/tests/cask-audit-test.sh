#!/bin/bash
# Tests for scripts/tests/cask-audit.sh's own checks: usage errors and the url-line check that
# runs before Homebrew is called. (The Homebrew part is exercised by running the script on a
# generated cask; see docs/superpowers/plans/2026-11-18-homebrew-cask.md, Task 2.)
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
AUDIT="$ROOT/scripts/tests/cask-audit.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAILED=0
refused() { # name, file: must stop at the url-line check, before Homebrew runs
  local out; out="$("$AUDIT" "$2" 2>&1)"
  if [ $? -eq 1 ] && grep -q '^Refused: the url line' <<<"$out"; then echo "ok $1"; else echo "FAIL $1: not refused by the url-line check"; FAILED=1; fi
}
check() { if [ "$2" = "$3" ]; then echo "ok $1"; else echo "FAIL $1: exit $3, want $2"; FAILED=1; fi; }

"$AUDIT" >/dev/null 2>&1; check usage_no_args 2 $?
"$AUDIT" a b >/dev/null 2>&1; check usage_two_args 2 $?
"$AUDIT" --help >/dev/null 2>&1; check help 0 $?
"$AUDIT" "$TMP/none.rb" >/dev/null 2>&1; check missing_file 1 $?

printf 'cask "ai-switch" do\n  url "https://example.invalid/AI%%20Switch-0.7.0.dmg"\nend\n' > "$TMP/literal.rb"
refused refuses_url_without_version "$TMP/literal.rb"
printf 'cask "ai-switch" do\n  url "https://example.invalid/AI%%20Switch-#\\{version\\}.dmg"\nend\n' > "$TMP/escaped.rb"
refused refuses_escaped_interpolation "$TMP/escaped.rb"
printf 'cask "ai-switch" do\n  url "https://example.invalid/AI Switch-#{version}.dmg"\nend\n' > "$TMP/space.rb"
refused refuses_space_in_url "$TMP/space.rb"
exit $FAILED
