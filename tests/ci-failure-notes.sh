#!/usr/bin/env bash
# tests/ci-failure-notes.sh <log or directory>... - prints the failure lines of test logs as GitHub
# "::error::" lines, one per log, so the run's page names what failed without opening the job's log.
# A directory stands for every file under it. Prints nothing for a log without a failure line, and
# always exits 0: the step before it has failed the job already.
#
# GitHub shows ten notes a step and cuts a long one: ten logs, 30 lines each, 240 bytes a line.
export LC_ALL=C
[ $# -gt 0 ] || { echo "usage: tests/ci-failure-notes.sh <log or directory>..." >&2; exit 2; }
notes=0
while IFS= read -r f; do
  [ -f "$f" ] || continue
  text="$(tr -d '\000\r' < "$f" | awk -v name="${f##*/}" '
    /^[ \t]*(FAIL|not ok)/ { n++; if (n <= 30) { s = substr($0, 1, 240); sub(/^[ \t]+/, "", s); gsub(/%/, "%25", s); t = t "%0A" s } }
    END { if (n) print name ": " n " failure line" (n > 1 ? "s" : "") (n > 30 ? ", the first 30" : "") t }')"
  [ -n "$text" ] || continue
  notes=$((notes + 1)); [ "$notes" -le 10 ] || break
  printf '::error::%s\n' "$text"
done <<EOF
$(for p in "$@"; do if [ -d "$p" ]; then find "$p" -type f | sort; else printf '%s\n' "$p"; fi; done)
EOF
exit 0
