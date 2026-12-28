#!/usr/bin/env bash
# tests/ci-failure-notes.sh <log or directory>... - prints the failure lines of test logs as GitHub
# "::error::" lines, one per log, so the run's page names what failed without opening the job's log.
# A directory stands for every file under it. Prints nothing for a log without a failure line, and
# always exits 0: the step before it has failed the job already.
#
# GitHub shows ten notes a step and cuts a long one: ten logs, 30 failures each with up to 4 lines after
# it, 400 bytes a line; for a suite ended at its time limit, its last lines before the failure.
export LC_ALL=C
[ $# -gt 0 ] || { echo "usage: tests/ci-failure-notes.sh <log or directory>..." >&2; exit 2; }
notes=0
while IFS= read -r f; do
  [ -f "$f" ] || continue
  text="$(tr -d '\000\r' < "$f" | awk -v name="${f##*/}" '
    function add(s) { s = substr(s, 1, 400); gsub(/%/, "%25", s); t = t "%0A" s }
    { last[NR % 20] = $0 }
    /^[ \t]*(FAIL|not ok)/ { n++; k = 0; if (n <= 30) { s = $0; sub(/^[ \t]+/, "", s)
        if (s ~ /ended after/) for (i = (NR > 19 ? NR - 19 : 1); i < NR; i++) add("  " last[i % 20]); add(s); k = 4 }; next }
    /^[ \t]*(PASS|SKIP|==)/ { k = 0 }
    k > 0 && NF { k--; add("    " $0) }
    END { if (n) print name ": " n " failure line" (n > 1 ? "s" : "") (n > 30 ? ", the first 30" : "") t }')"
  [ -n "$text" ] || continue
  notes=$((notes + 1)); [ "$notes" -le 10 ] || break
  printf '::error::%s\n' "$text"
done <<EOF
$(for p in "$@"; do if [ -d "$p" ]; then find "$p" -type f | sort; else printf '%s\n' "$p"; fi; done)
EOF
exit 0
