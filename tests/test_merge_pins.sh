#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# tests/test_merge_pins.sh - the shipped merge pins (scripts/lib/sumela-merge-pins/*.pins) are
# readable by the updater and hold for the release's own files: a pin the release itself breaks
# would turn every project's clean merge of that file into a conflict [RQ-21].
# (grep reads to the end, without -q: under pipefail an early exit would fail the tr before it.)
# Run from anywhere:  bash tests/test_merge_pins.sh
# Exit 0 = all assertions passed, 1 = a failure (printed above).
# -----------------------------------------------------------------------------
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]:-$0}")/.." || exit 1
PASS=0 FAIL=0
ok()  { PASS=$((PASS + 1)); }
bad() { echo "  FAIL  $1"; FAIL=$((FAIL + 1)); }
TAB="$(printf '\t')"; seen=""; files=0
for f in scripts/lib/sumela-merge-pins/*.pins; do
  [ -f "$f" ] || continue
  files=$((files + 1))
  p="$(tr -d '\r' < "$f" | sed -n 's/^# path: //p')"
  if [ -n "$p" ] && [ "$(printf '%s\n' "$p" | wc -l | tr -d ' ')" = 1 ] && [ -f "$p" ]; then ok; else bad "$f: one '# path:' line naming a file of this tree ('$p')"; continue; fi
  case "$seen" in *"|$p|"*) bad "$f: $p has a second pins file" ;; *) ok ;; esac
  seen="$seen|$p|"
  while IFS= read -r l || [ -n "$l" ]; do
    l="${l%$'\r'}"
    case "$l" in
      ''|'#'*) ;;
      "require$TAB"?*) if tr -d '\r' < "$p" | LC_ALL=C grep -F -- "${l#*"$TAB"}" > /dev/null; then ok; else bad "$f: the release's $p lacks a required text: ${l#*"$TAB"}"; fi ;;
      "forbid$TAB"?*)  if tr -d '\r' < "$p" | LC_ALL=C grep -F -- "${l#*"$TAB"}" > /dev/null; then bad "$f: the release's $p holds a forbidden text: ${l#*"$TAB"}"; else ok; fi ;;
      *) bad "$f: a row the updater cannot read: $l" ;;
    esac
  done < "$f"
done
[ "$files" -gt 0 ] || bad "no pins file found"
echo "merge pins: $files files, $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
