#!/usr/bin/env bash
# Tests the release version validator used in announce.yml (resolve and announce jobs).
# The regex is read from announce.yml so the test cannot drift from the workflow.
set -euo pipefail

wf="${1:-.github/workflows/announce.yml}"
re=$(grep -oE '\^\[0-9\]\+\(\\\.\[0-9\]\+\)\{0,3\}\$' "$wf" | sort -u)
[[ $(printf '%s\n' "$re" | wc -l) -eq 1 && -n "$re" ]] || { echo "::error::version regex missing or inconsistent in $wf"; exit 1; }
[[ $(grep -cF "=~ $re" "$wf") -eq 2 ]] || { echo "::error::expected the check in both resolve and announce jobs"; exit 1; }

valid() { [[ "$1" =~ $re ]]; }
fail=0
for v in 2.2.1 2 10.0 1.2.3.4; do
  valid "$v" || { echo "FAIL: should accept: $v"; fail=1; }
done
for v in "" "1.2.3.4.5" "2.2.1'" "1';id;'" '$(id)' '2.2.$(id)' '@/etc/passwd' '@2.2.1' $'2.2.1\nx' $'2.2.1\n' $'\n2.2.1' '2.2.1 ' '2..1' '.1' 'v2.2.1' '1.2-beta'; do
  ! valid "$v" || { printf 'FAIL: should reject: %q\n' "$v"; fail=1; }
done
[[ $fail -eq 0 ]] && echo "release version validator tests passed"
exit $fail
