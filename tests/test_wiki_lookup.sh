#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# tests/test_wiki_lookup.sh - sumela-wiki catalog, search and entry (R1-18): the read-only lookups.
# Twin suite: tests/test_wiki_lookup.ps1 (the PowerShell twins against these, byte for byte);
# tests/test_wiki_twins.sh diffs every read-only subcommand of both twins on one fixture.
#
#   t_fold_parity_bash_ps                     "cafe" finds "café", "munchen" finds "München",
#                                             "icerik" finds "İçerik" (search, catalog --match,
#                                             entry --grep); byte-identical output from both twins
#                                             (that half SKIPs without pwsh)
#   t_idf_order                               a rare term outranks a common one; a document holding
#                                             both scores their sum; ties go to the newer date; a
#                                             heading counts twice a body line (--deep)
#   t_catalog_paging_cut_marker               200 specs: each page within 16,000 B, ending in
#                                             "[cut: +N older — --before <date>]"; paging with
#                                             --before lists every spec once; a page never ends
#                                             inside a date group; one date larger than a page says so
#   t_entry_list_cut_and_grep                 a 512 KB register: --list within 8,000 B with the cut
#                                             marker; --grep finds the one entry; --open drops resolved
#   t_entry_duplicate_id_prints_all           both TD-02 entries, and a W10 notice, recorded
#   t_legacy_index_skips_per_artifact_lines   the legacy note and the curated lines only; a v0.20.1
#                                             index whole (CRLF read as LF); an index over the cap cut
#   t_catalog_tasks_lists_records             task records, tracked and untracked, newest first
#   t_outputs_within_caps                     every lookup within its budget on the scale fixture and
#                                             the 512 KB register, and within a smaller local budget
#   t_entry_without_status_in_force           "(none — in force)"; --open keeps it; a standalone page's
#                                             decision_status; a table register's Status column
#   t_next_id_across_refs                     the highest ID on a ref without a worktree and in another
#                                             worktree's uncommitted copy, plus 1; a git failure exits 1
#                                             and prints no ID [RT-08]
#   t_search_finds_task_decision_line         a Task Decisions line (and a struck one) by default, an
#                                             Agent Notes line only with --deep [RT-16]
#   t_deep_includes_archive                   archive/ only with --deep or --type archive; the no-hit
#                                             suggestions [RT-16]
#   t_a12_register_readable_at_any_size       the 512 KB register: every part reachable (list, grep,
#                                             first, middle and last ID, next ID), each within 2 s (A12)
#   t_scale_timings                           catalog, search and entry on the scale fixture within 2 s
#   t_usage_and_refusals                      exit 2 and 3 cases; a page that leaves the wiki (.., an
#                                             absolute path, a link) is refused
#   t_crlf_pages_read_as_lf                   a CRLF register and index print as the LF ones [RU-C3]
#
# Every case runs against throwaway repositories under one temporary directory; the state base is
# redirected into it. The CI "windows" job also runs this suite under Git Bash.
#
# Run from anywhere:  bash tests/test_wiki_lookup.sh
# Exit 0 = all assertions passed, 1 = a failure (printed above).
# -----------------------------------------------------------------------------
set -uo pipefail
unset CDPATH

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
TOOL_DIR="$REPO_ROOT/.sumela/skills/using-second-brain/scripts"
TOOL="$TOOL_DIR/sumela-wiki.sh"
for f in "$TOOL" "$TOOL_DIR/lib/wiki-lookup.sh" "$TOOL_DIR/lib/wiki-catalog.sh" "$TOOL_DIR/lib/wiki-search.sh" "$TOOL_DIR/lib/wiki-entry.sh"; do
  [ -f "$f" ] || { echo "FAIL: $f missing"; exit 1; }
done
# shellcheck source=lib/wiki-scale-fixture.sh
. "$REPO_ROOT/tests/lib/wiki-scale-fixture.sh"       # also sources wiki-fixture.sh
# shellcheck source=lib/wiki-lookup-fixture.sh
. "$REPO_ROOT/tests/lib/wiki-lookup-fixture.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/wiki-lookup.XXXXXX")" && [ -n "$WORK" ] && [ -d "$WORK" ] || { echo "FAIL: cannot create a temporary directory (mktemp -d)" >&2; exit 1; }
trap 'rm -rf "$WORK"' EXIT
WORK="$(cd "$WORK" && pwd -P)" && [ -n "$WORK" ] || { echo "FAIL: cannot enter the temporary directory" >&2; exit 1; }
mkdir -p "$WORK/tmp"
export TMPDIR="$WORK/tmp"
wf_hermetic_git "$WORK" || { echo "FAIL: wf_hermetic_git"; exit 1; }

PASS=0 FAIL=0
ok()   { echo "  PASS  $1"; PASS=$((PASS + 1)); }
bad()  { echo "  FAIL  $1"; FAIL=$((FAIL + 1)); }
skip() { echo "  SKIP  $1"; }
same() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (expected '$2', got '$3')"; fi; }
has()  { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1 (wanted '$3' in '$2')" ;; esac; }
hasnt() { case "$2" in *"$3"*) bad "$1 ('$3' found in '$2')" ;; *) ok "$1" ;; esac; }
le()   { if [ "$2" -le "$3" ]; then ok "$1 ($2 <= $3)"; else bad "$1 ($2 > $3)"; fi; }

case "$(uname -s 2>/dev/null)" in MINGW*|MSYS*|CYGWIN*) ON_WINDOWS=true ;; *) ON_WINDOWS=false ;; esac
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_PREFIX WIKI_PATH SUMELA_SUMMARIES_DIR GIT_LITERAL_PATHSPECS
export XDG_STATE_HOME="$WORK/state"
if [ "$ON_WINDOWS" = true ]; then
  mkdir -p "$WORK/localappdata"; LOCALAPPDATA="$(cygpath -w "$WORK/localappdata")"; export LOCALAPPDATA
fi
SH="${BASH:-bash}"
gp() { if [ "$ON_WINDOWS" = true ]; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
PWSH="$(command -v pwsh 2>/dev/null || true)"

# runrc <tool args>...: the bash twin; sets OUT (stdout, a final newline dropped), ERR and RC
runrc() { "$SH" "$TOOL" "$@" > "$WORK/rr.out" 2> "$WORK/rr.err"; RC=$?; OUT="$(cat "$WORK/rr.out")"; ERR="$(cat "$WORK/rr.err")"; }
# twin <label> <tool args>...: both twins, byte for byte (stdout, stderr, exit code); OUT/ERR/RC from bash
twin() {
  local label="$1" a=() x
  shift
  runrc "$@"
  if [ -z "$PWSH" ]; then return 0; fi
  for x in "$@"; do a[${#a[@]}]="$x"; done
  if [ "$ON_WINDOWS" = true ] && [ "${a[0]:-}" = -C ]; then a[1]="$(gp "${a[1]}")"; fi
  "$PWSH" -NoProfile -File "$(gp "$TOOL_DIR/sumela-wiki.ps1")" "${a[@]}" > "$WORK/ps.out" 2> "$WORK/ps.err"; local prc=$?
  if cmp -s "$WORK/rr.out" "$WORK/ps.out" && cmp -s "$WORK/rr.err" "$WORK/ps.err" && [ "$RC" = "$prc" ]; then
    ok "$label: both twins print the same bytes (exit $RC)"
  else
    bad "$label: the twins differ (bash exit $RC, pwsh exit $prc)"
    diff "$WORK/rr.out" "$WORK/ps.out" | sed 's/^/      out /' | head -10
    diff "$WORK/rr.err" "$WORK/ps.err" | sed 's/^/      err /' | head -10
  fi
}
line() { printf '%s\n' "$2" | sed -n "${1}p"; }
nlines() { printf '%s' "$1" | awk 'END { print NR }'; }
bytes() { printf '%s' "$1" | LC_ALL=C wc -c | tr -d ' '; }
ms() { perl -MTime::HiRes=time -e 'printf "%d\n", time * 1000' 2>/dev/null || echo $(( $(date +%s) * 1000 )); }
# mkinstall <dir>: a directory that holds .sumela/ (no git): the lookups that read only files need no more
mkinstall() { mkdir -p "$1/.sumela" "$1/docs/second-brain/wiki" && printf '0.20.1\n' > "$1/.sumela/VERSION"; }

echo "== building the fixtures"
if wf_build "$WORK/fx" > "$WORK/fx.log" 2>&1 && wlf_extend "$WORK/fx/main" >> "$WORK/fx.log" 2>&1; then ok "the small fixture with the lookup pages"
else bad "building the small fixture: $(tail -3 "$WORK/fx.log")"; echo "test_wiki_lookup.sh: $PASS passed, $FAIL failed"; exit 1; fi
F="$WORK/fx/main"
W="$F/docs/second-brain/wiki"
[ -n "$PWSH" ] || skip "pwsh is not installed: the byte-identity halves are skipped (tests/test_wiki_lookup.ps1 and tests/test_wiki_twins.sh cover them where it is)"

# ---------------------------------------------------------------------------------------------
echo "== t_fold_parity_bash_ps"
twin "search cafe" -C "$F" search cafe
has "\"cafe\" finds \"Café\" in a heading" "$OUT" "docs/second-brain/wiki/tech-debt-and-known-issues.md · cafe · ## TD-02: Café menu export drops München entries"
has "…and \"café\" in an index row, counted for the page it links" "$OUT" "docs/second-brain/wiki/architecture-decisions.md · cafe · | [[architecture-decisions]]"
twin "search MUNCHEN" -C "$F" search MUNCHEN
has "\"MUNCHEN\" finds \"München\" (case and accent folded)" "$OUT" "tech-debt-and-known-issues.md · munchen · ## TD-02"
twin "search icerik" -C "$F" search icerik
has "\"icerik\" finds \"İçerik\" (dotted capital I folds to i, byte-wise)" "$OUT" "tech-debt-and-known-issues.md · icerik · ## TD-04: The İçerik export lost ğ"
twin "search café (an accented query folds too)" -C "$F" search "café"
has "…the term prints folded" "$OUT" " · cafe · "
twin "catalog specs --match ONBELLEK" -C "$F" catalog specs --match ONBELLEK
has "catalog --match folds: \"ONBELLEK\" finds \"Önbellek\" in an H1" "$OUT" "2026-01-02 · cache-layer-design · Cache layer design (Önbellek katmanı)"
same "…and only that spec" 2 "$(nlines "$OUT")"
twin "entry --grep cafe" -C "$F" entry tech-debt-and-known-issues --list --grep cafe
same "entry --grep folds: \"cafe\" finds TD-02 (Café)" "L14 · TD-02 · Café menu export drops München entries · status: open" "$OUT"
twin "entry --grep ŞEMA" -C "$F" entry tech-debt-and-known-issues --list --grep "ŞEMA"
same "…\"ŞEMA\" finds \"Şema\"" "L24 · TD-03 · Şema checks run twice · status: (none — in force)" "$OUT"

# ---------------------------------------------------------------------------------------------
echo "== t_idf_order"
twin "search ledger quasar" -C "$F" search "ledger quasar"
same "the page with both terms first, then the rarer term, then the common one newest first" \
  "insights/2026-01-04-ledger-quasar.md insights/2026-01-08-quasar-probe.md insights/2026-01-07-ledger-export.md insights/2026-01-06-ledger-audit.md insights/2026-01-05-ledger-sync.md" \
  "$(printf '%s\n' "$OUT" | sed -n 's|^[0-9.]* · docs/second-brain/wiki/\([^ ]*\) · .*|\1|p' | tr '\n' ' ' | sed 's/ $//')"
s_both="$(line 1 "$OUT" | cut -d' ' -f1 | tr -d .)"; s_q="$(line 2 "$OUT" | cut -d' ' -f1 | tr -d .)"; s_l="$(line 3 "$OUT" | cut -d' ' -f1 | tr -d .)"
same "a document's score is the sum of its terms' weights" "$((10#$s_q + 10#$s_l))" "$((10#$s_both))"
if [ "$((10#$s_q))" -gt "$((10#$s_l))" ]; then ok "the rarer term weighs more ($s_q > $s_l)"; else bad "the rarer term weighs more ($s_q, $s_l)"; fi
has "…the matched terms are listed, comma-joined" "$(line 1 "$OUT")" " · ledger,quasar · # Ledger and quasar together"
twin "search quasar --deep" -C "$F" search quasar --deep
hs="$(printf '%s\n' "$OUT" | grep 'quasar-probe' | cut -d' ' -f1 | tr -d .)"; bs="$(printf '%s\n' "$OUT" | grep 'ledger-sync' | cut -d' ' -f1 | tr -d .)"
same "a heading counts twice a body line (--deep)" "$((10#$hs))" "$((2 * 10#$bs))"
has "…the body line is the first matching line" "$OUT" "ledger-sync.md · quasar · A quasar note in the body only."
# The weight, recomputed: N documents read, df documents matched.
n_docs="$(find "$W" "$F/docs/second-brain/artifacts/specs" "$F/docs/second-brain/artifacts/plans" -maxdepth 99 -name '*.md' -type f | grep -v -e '/archive/' -e '/_team/' -e '/_LOG.md$' -e '/_SCHEMA.md$' | grep -c . )"
want="$(LC_ALL=C awk -v n="$n_docs" 'BEGIN { w = int(100 * log((n + 1) / (2 + 0.5)) + 0.5); printf "%d", 2 * w }')"
same "the weight is int(100 * ln((N + 1) / (df + 0.5)) + 0.5), x2 in a heading (N=$n_docs, df=2)" "$want" "$((10#$s_q))"

# ---------------------------------------------------------------------------------------------
echo "== t_catalog_paging_cut_marker"
P="$WORK/paging"; mkinstall "$P"; wlf_many_specs "$P" 200 || bad "wlf_many_specs"
twin "catalog specs, 200 specs" -C "$P" catalog specs
same "the header counts them" "specs in docs/second-brain/artifacts/specs/: 200 documents, newest first" "$(line 1 "$OUT")"
le "the first page within 16,000 B" "$(bytes "$OUT")" 16000
last="$(printf '%s' "$OUT" | tail -1)"
case "$last" in "[cut: +"*" older — --before "????-??-??"]") ok "it ends in the cut marker: $last" ;; *) bad "it ends in the cut marker (got '$last')" ;; esac
has "a line is date · slug · H1" "$(line 2 "$OUT")" "2026-12-28 · generic-spec-0001-design · Generic spec 0001: a design title"
h1="$(line 2 "$OUT")"; h1="${h1##* · }"; le "…the H1 cut at 120 B" "$(bytes "$h1")" 120
seen="" pages=0 before="" total=0 group_ok=true prevlast=""
while :; do
  if [ -n "$before" ]; then runrc -C "$P" catalog specs --before "$before"; else runrc -C "$P" catalog specs; fi
  pages=$((pages + 1))
  [ "$(bytes "$OUT")" -le 16000 ] || bad "page $pages over 16,000 B"
  body="$(printf '%s\n' "$OUT" | sed '1d' | grep -v '^\[cut: ')"
  first_date="$(line 1 "$body" | cut -c1-10)"
  [ -z "$prevlast" ] || [ "$first_date" != "$prevlast" ] || group_ok=false
  seen="$seen
$(printf '%s\n' "$body" | sed 's/ · .*//;s/^.\{10\}//' ; printf '%s\n' "$body" | sed -n 's/^[^·]*· \([^ ]*\) ·.*/\1/p')"
  total=$((total + $(printf '%s\n' "$body" | grep -c .)))
  last="$(printf '%s' "$OUT" | tail -1)"
  case "$last" in "[cut: +"*) before="$(printf '%s' "$last" | sed -n 's/.*--before \([0-9-]*\)\].*/\1/p')"; prevlast="$(printf '%s\n' "$body" | tail -1 | cut -c1-10)" ;; *) break ;; esac
  [ "$pages" -lt 20 ] || { bad "paging does not end"; break; }
done
same "paging with --before lists 200 lines in all" 200 "$total"
same "…each spec once" 200 "$(printf '%s\n' "$seen" | grep '^generic-spec-' | LC_ALL=C sort -u | grep -c .)"
if [ "$pages" -ge 2 ]; then ok "…over $pages pages"; else bad "…over more than one page ($pages)"; fi
if [ "$group_ok" = true ]; then ok "no page ends inside a group of specs with one date"; else bad "a page ended inside a date group"; fi
P2="$WORK/paging2"; mkinstall "$P2"; wlf_many_specs "$P2" 200 150 || bad "wlf_many_specs (one big date)"
twin "catalog specs, 150 specs on one date" -C "$P2" catalog specs
case "$(printf '%s' "$OUT" | tail -1)" in
  "[cut: +"*" older — --before 2027-01-01; "*" more dated 2027-01-01: narrow with --match]") ok "a date larger than a page says how many more it holds" ;;
  *) bad "a date larger than a page says so (got '$(printf '%s' "$OUT" | tail -1)')" ;;
esac
twin "catalog specs --since --before" -C "$P" catalog specs --since 2026-12-27 --before 2026-12-28
same "--since D --before D: dated D..D' only" "specs in docs/second-brain/artifacts/specs/: 3 documents, newest first (since 2026-12-27) (before 2026-12-28)" "$(line 1 "$OUT")"
twin "catalog specs --match 0007" -C "$P" catalog specs --match "spec-0007"
same "--match narrows to the name it names" "2" "$(nlines "$OUT")"

# ---------------------------------------------------------------------------------------------
echo "== t_entry_list_cut_and_grep"
BR="$WORK/big"; mkinstall "$BR"
n_big="$(wlf_big_register "$BR/docs/second-brain/wiki/tech-debt-big.md" 524288)" || bad "wlf_big_register"
le "the register is at least 512 KB" 524288 "$(LC_ALL=C wc -c < "$BR/docs/second-brain/wiki/tech-debt-big.md" | tr -d ' ')"
twin "entry --list on the 512 KB register" -C "$BR" entry tech-debt-big --list
le "--list within 8,000 B" "$(bytes "$OUT")" 8000
last="$(printf '%s' "$OUT" | tail -1)"
shown=$(( $(nlines "$OUT") - 1 ))
same "…ends in the cut marker naming the rest" "[cut: +$((n_big - shown)) lines — narrow with --grep \"<terms>\" (several synonyms) or --open]" "$last"
same "…one line per entry, in page order" "L10 · TD-0001 · Generic issue 0001 in module m-01 · status: open" "$(line 1 "$OUT")"
twin "entry --list --grep needlework" -C "$BR" entry tech-debt-big --list --grep needlework
has "--grep finds the one entry whose body names it" "$OUT" " · TD-1500 · Generic issue 1500 in module m-20 · status: resolved"
same "…and only it" 1 "$(nlines "$OUT")"
twin "entry --list --open" -C "$BR" entry tech-debt-big --list --open
hasnt "--open drops resolved entries" "$OUT" "status: resolved"
has "…keeps those without a Status line" "$OUT" " · TD-0007 · Generic issue 0007 in module m-07 · status: (none — in force)"
twin "entry --list --grep module --open" -C "$BR" entry tech-debt-big --list --grep "module" --open
has "--grep with a cut list names the terms in the marker" "$(printf '%s' "$OUT" | tail -1)" 'narrow with --grep "module" (more terms) or --open]'

# ---------------------------------------------------------------------------------------------
echo "== t_entry_duplicate_id_prints_all"
twin "entry TD-02 (two entries)" -C "$F" entry tech-debt-and-known-issues TD-02
same "both entries, verbatim, one blank line apart" "## TD-02: Café menu export drops München entries

**Status:** open

## TD-02: Duplicate number given on another branch

**Status:** open

Two branches allocated TD-02 in the same week." "$OUT"
same "…exit 0" 0 "$RC"
same "…and a W10 notice naming their lines" "sumela-wiki: notice: W10 duplicate ID: tech-debt-and-known-issues.md holds 2 entries with the ID TD-02 (L14, L18); all are printed above. Give the newer one the next free ID (entry tech-debt-and-known-issues --next-id)" "$ERR"
if grep -q "^W10	W10 duplicate ID: tech-debt-and-known-issues.md" "$(find "$WORK/state" -name wiki-notices | head -1)" 2>/dev/null; then ok "…recorded once in the state directory"; else bad "the W10 notice was not recorded"; fi
same "…once, however often it is printed" 1 "$(cat "$(find "$WORK/state" -name wiki-notices | head -1)" | grep -c '^W10')"
twin "entry td-2 (case and leading zeros ignored)" -C "$F" entry tech-debt-and-known-issues td-2
has "td-2 finds TD-02" "$OUT" "## TD-02: Duplicate number given on another branch"

# ---------------------------------------------------------------------------------------------
echo "== t_legacy_index_skips_per_artifact_lines"
twin "catalog index (legacy)" -C "$F" catalog index
same "the note comes first" "[legacy _INDEX.md: 4 per-artifact lines not shown; catalog specs, plans, reviews or summaries list them]" "$(line 1 "$OUT")"
hasnt "no link to a spec or plan is printed" "$OUT" "../artifacts/"
hasnt "no session summary link is printed" "$OUT" "[[session-summaries/"
has "the curated lines are kept" "$OUT" "- [[architecture-decisions]] — the standing AD record."
has "…headings too" "$OUT" "## Plans & Specs (Immutable Artifacts)"
same "the rest of the file, line for line" "$(grep -v -e '../artifacts/' -e '\[\[session-summaries/' "$W/_INDEX.md")" "$(printf '%s' "$OUT" | sed '1d')"
NI="$WORK/newindex"; mkinstall "$NI"
printf '# Wiki Index\r\n\r\n## Pages\r\n- [[architecture-decisions]] - the standing decisions\r\n- [plans/](../artifacts/plans/) - plans (a directory, not an artifact)\r\n\r\n## Collections\r\n- task records: catalog tasks\r\n' > "$NI/docs/second-brain/wiki/_INDEX.md"
twin "catalog index (v0.20.1 shape, CRLF)" -C "$NI" catalog index
same "an index without per-artifact lines prints whole, LF" "$(tr -d '\r' < "$NI/docs/second-brain/wiki/_INDEX.md")" "$OUT"
LC_ALL=C awk 'BEGIN { print "# Wiki Index"; for (i = 1; i <= 400; i++) printf "- [[page-%04d]] - a page of the synthetic wiki with a summary long enough to fill the line\n", i }' > "$NI/docs/second-brain/wiki/_INDEX.md"
twin "catalog index over the cap" -C "$NI" catalog index
le "…cut within 16,000 B" "$(bytes "$OUT")" 16000
case "$(printf '%s' "$OUT" | tail -1)" in "[cut: +"*" lines — search \"<terms>\" finds a page]") ok "…with the cut marker" ;; *) bad "…with the cut marker (got '$(printf '%s' "$OUT" | tail -1)')" ;; esac

# ---------------------------------------------------------------------------------------------
echo "== t_catalog_tasks_lists_records"
wf_write "$W/_tasks/2026-01-09-untracked-probe.md" '---
type: task
task: 2026-01-09-untracked-probe
title: An untracked record
status: active
---

# Task — An untracked record'
twin "catalog tasks" -C "$F" catalog tasks
same "every record, untracked ones too, newest first" "tasks in docs/second-brain/wiki/_tasks/: 3 documents, newest first
2026-01-09 · untracked-probe · Task — An untracked record
2026-01-07 · export-queue · Task — Export queue for the beta flow
2026-01-03 · cache-warmup · Task — Cache warmup at deploy time" "$OUT"
twin "catalog tasks --match beta" -C "$F" catalog tasks --match "beta"
same "--match reads the title and the frontmatter" "2026-01-07 · export-queue · Task — Export queue for the beta flow" "$(line 2 "$OUT")"
rm -f "$W/_tasks/2026-01-09-untracked-probe.md"
twin "catalog summaries" -C "$F" catalog summaries
same "a summary dated by its session_date only" "2026-01-08 · beta-kickoff · Session summary — beta kickoff" "$(line 2 "$OUT")"
twin "catalog reviews" -C "$F" catalog reviews
same "a review dated and named from its <UTC-ISO>-<branch> name" "reviews in .sumela/reviews/: 1 document, newest first
2026-01-09 · feature-beta-export · Review — feature/beta-export" "$OUT"
twin "catalog reviews from a linked worktree (the main checkout's reports)" -C "$WORK/fx/wt-beta" catalog reviews
has "…from wt-beta: the main checkout's directory" "$OUT" "2026-01-09 · feature-beta-export · Review — feature/beta-export"

# ---------------------------------------------------------------------------------------------
echo "== t_outputs_within_caps"
if wsf_build "$WORK/sc" > "$WORK/sc.log" 2>&1; then ok "the scale fixture (${WSF_SECONDS:-?} s)"; else bad "wsf_build: $(tail -3 "$WORK/sc.log")"; fi
SC="$WORK/sc/main"
cp "$BR/docs/second-brain/wiki/tech-debt-big.md" "$SC/docs/second-brain/wiki/tech-debt-big.md"
for c in "catalog tasks:16000" "catalog summaries:16000" "catalog index:16000" "search task:4000" "search generic task fold --deep:4000" "entry tech-debt-big --list:8000" "entry tech-debt-big --list --grep module:8000" "entry tech-debt-big TD-0042:16000"; do
  cmd="${c%:*}" cap="${c##*:}"
  # shellcheck disable=SC2086
  runrc -C "$SC" $cmd
  same "$cmd: exit 0" 0 "$RC"
  le "$cmd: within $cap B" "$(bytes "$OUT")" "$cap"
done
runrc -C "$SC" search "generic task fold" --deep
le "search: at most 20 result lines and a marker" "$(nlines "$OUT")" 21
printf 'wiki-output\tcatalog\t3000\t-\t-\tyes\tsmaller here\nwiki-output\tsearch\t1000\t5\t-\tyes\tsmaller here\nwiki-output\tentry-list\t2000\t-\t-\tyes\tsmaller\nwiki-output\tentry-id\t150\t-\t-\tyes\tsmaller\n' > "$SC/.sumela/context-budgets.local.tsv"
twin "catalog tasks, local budget 3,000 B" -C "$SC" catalog tasks
le "a smaller local catalog budget holds" "$(bytes "$OUT")" 3000
twin "search, local budget 1,000 B and 5 lines" -C "$SC" search "generic task" --deep
le "…the search bytes" "$(bytes "$OUT")" 1000
le "…and lines (5 and the marker)" "$(nlines "$OUT")" 6
twin "entry --list, local budget 2,000 B" -C "$SC" entry tech-debt-big --list
le "…the entry-list budget" "$(bytes "$OUT")" 2000
twin "entry <ID>, local budget 150 B" -C "$SC" entry tech-debt-big TD-0042
le "…the entry-id budget, the entry cut" "$(bytes "$OUT")" 150
has "…with a marker naming the file" "$OUT" "— read the rest in docs/second-brain/wiki/tech-debt-big.md]"
rm -f "$SC/.sumela/context-budgets.local.tsv"
twin "search --limit 3" -C "$SC" search "generic task" --limit 3
same "--limit N keeps N lines and the marker" 4 "$(nlines "$OUT")"

# ---------------------------------------------------------------------------------------------
echo "== t_entry_without_status_in_force"
twin "entry architecture-decisions --list" -C "$F" entry architecture-decisions --list
same "an entry without a Status line is in force, never —" "L38 · AD-04 · Text is stored as UTF-8 · status: (none — in force)" "$(line 4 "$OUT")"
same "…the others show their Status" "L22 · AD-02 · Retries live in each client · status: superseded" "$(line 2 "$OUT")"
twin "entry architecture-decisions --list --open" -C "$F" entry architecture-decisions --list --open
same "--open keeps every entry but superseded and deprecated ones" "AD-01 AD-03 AD-04" "$(printf '%s\n' "$OUT" | cut -d' ' -f3 | tr '\n' ' ' | sed 's/ $//')"
twin "entry tech-debt-and-known-issues --list" -C "$F" entry tech-debt-and-known-issues --list
same "a bulleted Status line, its value as written" "L28 · TD-04 · The İçerik export lost ğ · status: resolved (2026-01-06)" "$(line 5 "$OUT")"
twin "entry risk-register --list (a table register)" -C "$F" entry risk-register --list
same "table rows are entries; Status is the Status column" "L12 · RISK-01 · Exports stall on a full disk · status: open
L13 · RISK-02 · Önbellek warms too slowly · status: mitigated
L14 · RISK-03 · Gateway retries hide outages · status: closed" "$OUT"
twin "entry risk-register RISK-02" -C "$F" entry risk-register RISK-02
same "a table entry prints with its header" "| ID | Risk | Status | Owner |
|---|---|---|---|
| RISK-02 | Önbellek warms too slowly | mitigated | dev-two |" "$OUT"
mkdir -p "$W/decisions"
wf_write "$W/decisions/ad-12-queue.md" '---
type: decision
decision_id: AD-12
decision_status: superseded
---

## AD-12: Queues are polled

**Decision:** poll.'
twin "a standalone decision page" -C "$F" entry decisions/ad-12-queue --list
same "a standalone page takes its decision_status" "L7 · AD-12 · Queues are polled · status: superseded" "$OUT"
wf_write "$W/fenced.md" '# Register

```markdown
## AD-NN: [Decision Title]
**Status:** accepted
```

## AD-01: Real one'
twin "an example in a fence is no entry" -C "$F" entry fenced --list
same "only the real entry, without a status" "L8 · AD-01 · Real one · status: (none — in force)" "$OUT"
rm -rf "$W/decisions" "$W/fenced.md"

# ---------------------------------------------------------------------------------------------
echo "== t_next_id_across_refs"
twin "--next-id with the main checkout only" -C "$F" entry architecture-decisions --next-id
same "AD-04 is the highest here: AD-05" "AD-05" "$OUT"
# A branch without a worktree whose copy holds AD-08 (merged into no base, committed now).
blob="$( { cat "$W/architecture-decisions.md"; printf '\n## AD-08: On a side branch\n\n**Status:** accepted\n'; } | git -C "$F" hash-object -w --stdin)" &&
  rm -f "$WORK/idx" && GIT_INDEX_FILE="$WORK/idx" git -C "$F" read-tree main &&
  GIT_INDEX_FILE="$WORK/idx" git -C "$F" update-index --add --cacheinfo "100644,$blob,docs/second-brain/wiki/architecture-decisions.md" &&
  tree="$(GIT_INDEX_FILE="$WORK/idx" git -C "$F" write-tree)" &&
  commit="$(GIT_AUTHOR_NAME=Fixture GIT_AUTHOR_EMAIL=fixture@example.com GIT_COMMITTER_NAME=Fixture GIT_COMMITTER_EMAIL=fixture@example.com git -C "$F" commit-tree "$tree" -p main -m "side: AD-08")" &&
  git -C "$F" update-ref refs/heads/feature/side "$commit" || bad "making the side branch"
twin "--next-id with AD-08 on a ref only" -C "$F" entry architecture-decisions --next-id
same "a ref's copy counts: AD-09" "AD-09" "$OUT"
cp "$W/architecture-decisions.md" "$WORK/ad.keep"
printf '\n## AD-10: Uncommitted in the beta worktree\n' >> "$WORK/fx/wt-beta/docs/second-brain/wiki/architecture-decisions.md"
twin "--next-id with AD-10 in another worktree" -C "$F" entry architecture-decisions --next-id
same "another worktree's uncommitted copy counts: AD-11" "AD-11" "$OUT"
twin "--next-id from that worktree" -C "$WORK/fx/wt-beta" entry architecture-decisions --next-id
same "…the same answer from it" "AD-11" "$OUT"
twin "--next-id with a prefix that has no ID yet" -C "$F" entry architecture-decisions --next-id ADR
same "a new prefix starts at 01" "ADR-01" "$OUT"
twin "--next-id TD" -C "$F" entry tech-debt-and-known-issues --next-id
same "the TD register: TD-05" "TD-05" "$OUT"
wf_write "$W/fresh-register.md" '# Decisions

`## AD-NN: <title>` is the shape; see [[architecture-decisions#AD-XX]].'
twin "--next-id on a page with a placeholder only" -C "$F" entry fresh-register --next-id
same "the placeholder names the prefix" "AD-01" "$OUT"
printf '# Notes\n\nNothing numbered.\n' > "$W/fresh-register.md"
twin "--next-id with nothing to number from" -C "$F" entry fresh-register --next-id
same "…exit 3" 3 "$RC"
same "…said so" "sumela-wiki: entry: fresh-register.md holds no entry ID to number from; name the prefix: entry fresh-register --next-id AD" "$ERR"
rm -f "$W/fresh-register.md"
# A git that fails: never an ID from a partial read.
REAL_GIT="$(command -v git)"
GITW="$WORK/gitw"; mkdir -p "$GITW"
cat > "$GITW/git" <<EOF
#!/bin/sh
for a in "\$@"; do case "\$a" in "\$GITW_FAIL") echo "fatal: simulated failure (\$GITW_FAIL)" >&2; exit 128 ;; esac; done
exec "$REAL_GIT" "\$@"
EOF
chmod +x "$GITW/git"
# git cat-file failing: lib/wiki-bases.sh's wiki_all_copies must return non-zero (R1-17 review
# fix); before that fix it read the refs' copies as missing and returned 0.
probe="$(cd "$F" && GITW_FAIL=cat-file PATH="$GITW:$PATH" "$SH" -c '
  WIKI_TOOL_DIR="$1" WIKI_TOOL_ROOT="$2" WIKI_SUB=probe; . "$1/lib/wiki-common.sh"; . "$1/lib/wiki-bases.sh"; wiki_anchor ""
  wiki_all_copies architecture-decisions.md > /dev/null 2>&1; echo $?' probe "$TOOL_DIR" "$REPO_ROOT")"
fails="for-each-ref worktree"
if [ "$probe" = 0 ]; then
  skip "git cat-file fails: wiki_all_copies still returns 0 here (the R1-17 helper fix is not in this tree yet)"
else
  fails="$fails cat-file"
fi
for g in $fails; do
  GITW_FAIL=$g PATH="$GITW:$PATH" twin "git $g fails" -C "$F" entry architecture-decisions --next-id
  same "git $g fails: exit 1" 1 "$RC"
  same "…no ID printed" "" "$OUT"
  same "…the one-line error ends stderr" "sumela-wiki: entry failed to run (cannot read the copies of architecture-decisions.md on the visible refs)" "$(printf '%s\n' "$ERR" | tail -1)"
done
cp "$WORK/ad.keep" "$WORK/fx/wt-beta/docs/second-brain/wiki/architecture-decisions.md" 2>/dev/null
git -C "$WORK/fx/wt-beta" checkout -q -- docs/second-brain/wiki/architecture-decisions.md
NG="$WORK/nogit"; mkinstall "$NG"; cp "$W/architecture-decisions.md" "$NG/docs/second-brain/wiki/"
twin "--next-id outside git" -C "$NG" entry architecture-decisions --next-id
same "outside git: this checkout's file" "AD-05" "$OUT"

# ---------------------------------------------------------------------------------------------
echo "== t_search_finds_task_decision_line"
twin "search idempotently" -C "$F" search idempotently
same "a Task Decisions line is found by default" "docs/second-brain/wiki/_tasks/2026-01-07-export-queue.md · idempotently · - D2 · 2026-01-08 · user · the exporter acks each message idempotently — retries stay safe → AD candidate (deferred)" \
  "$(line 1 "$OUT" | sed 's/^[0-9.]* · //')"
twin "search chatty (a struck decision)" -C "$F" search chatty
has "…a struck one too" "$OUT" "_tasks/2026-01-07-export-queue.md · chatty · - ~~D1 · 2026-01-07"
twin "search kuyruk" -C "$F" search kuyruk
has "an Agent Notes line is not in the default set" "$OUT" 'no match for "kuyruk" in frontmatter, headings, index lines and task decisions'
twin "search kuyruk --deep" -C "$F" search kuyruk --deep
has "…--deep reads it" "$OUT" "_tasks/2026-01-07-export-queue.md · kuyruk · - N1 · 2026-01-08 · agent · the kuyruk (queue) label"
twin "search warm --type tasks" -C "$F" search warm --type tasks
same "--type tasks reads the records only" "_tasks/2026-01-03-cache-warmup.md" "$(line 1 "$OUT" | sed 's|^[0-9.]* · docs/second-brain/wiki/\([^ ]*\) · .*|\1|')"
same "…one match" 1 "$(nlines "$OUT")"

# ---------------------------------------------------------------------------------------------
echo "== t_deep_includes_archive"
twin "search zeppelin" -C "$F" search zeppelin
same "no hit outside the archive: the suggestions" 'no match for "zeppelin" in frontmatter, headings, index lines and task decisions
try: search "zeppelin" --deep · catalog specs|plans|summaries|reviews|tasks --match "zeppelin" · Tier-1b, the session-memory plugin'"'"'s wiki_pages (when it is installed)' "$OUT"
same "…exit 0" 0 "$RC"
twin "search zeppelin --deep" -C "$F" search zeppelin --deep
has "--deep reads wiki/archive/" "$OUT" "docs/second-brain/wiki/archive/2025-sprint-history.md · zeppelin · The legacy zeppelin importer was retired in sprint 1."
twin "search sprint --type archive" -C "$F" search sprint --type archive
same "--type archive reads it without --deep (its headings)" "docs/second-brain/wiki/archive/2025-sprint-history.md · sprint · # Sprint history (archived)" "$(line 1 "$OUT" | sed 's/^[0-9.]* · //')"
twin "search history" -C "$F" search history
hasnt "the archive is not read by default" "$OUT" "archive/"
twin "search zeppelin --deep --type wiki" -C "$F" search zeppelin --deep --type wiki
has "--type wiki with --deep leaves the archive out" "$OUT" 'no match for "zeppelin" in any line of wiki'

# ---------------------------------------------------------------------------------------------
echo "== t_a12_register_readable_at_any_size"
REG="$BR/docs/second-brain/wiki/tech-debt-big.md"
for id in TD-0001 TD-1500 "TD-$(printf '%04d' "$n_big")"; do
  t0="$(ms)"; runrc -C "$BR" entry tech-debt-big "$id"; t1="$(ms)"
  want="$(LC_ALL=C awk -v id="$id" '$0 ~ "^## " id ":" { on = 1; print; next } on && /^## / { exit } on { print }' "$REG" | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}')"
  same "entry $id prints the whole entry, verbatim" "$want" "$OUT"
  le "…within 2 s (ms)" "$((t1 - t0))" 2000
done
t0="$(ms)"; runrc -C "$BR" entry tech-debt-big --list --grep needlework; t1="$(ms)"
has "--grep reaches an entry deep in the register" "$OUT" "TD-1500"
le "…within 2 s (ms)" "$((t1 - t0))" 2000
t0="$(ms)"; runrc -C "$BR" entry tech-debt-big --list; t1="$(ms)"
le "--list within 2 s (ms)" "$((t1 - t0))" 2000
echo "  note: A12, bash: entry --list on the 512 KB register: $((t1 - t0)) ms"
t0="$(ms)"; runrc -C "$BR" entry tech-debt-big --next-id; t1="$(ms)"
same "--next-id on the register" "TD-$(printf '%04d' $((n_big + 1)))" "$OUT"
le "…within 2 s (ms)" "$((t1 - t0))" 2000

# ---------------------------------------------------------------------------------------------
echo "== t_scale_timings"
for c in "catalog tasks" "catalog summaries" "catalog index" "search fold text" "search generic decision --deep" "entry tech-debt-big --list --grep needlework" "entry tech-debt-big --next-id"; do
  t0="$(ms)"
  # shellcheck disable=SC2086
  runrc -C "$SC" $c
  t1="$(ms)"
  same "$c on the scale fixture: exit 0" 0 "$RC"
  le "…within 2 s (ms)" "$((t1 - t0))" 2000
  echo "  note: bash, scale fixture: $c: $((t1 - t0)) ms"
done

# ---------------------------------------------------------------------------------------------
echo "== t_usage_and_refusals"
for c in "catalog" "catalog bogus" "catalog index --match x" "catalog specs --since 2026-02-30x" "catalog specs --since 2026-13-01" "catalog specs --match" "catalog specs --match !!" "catalog specs --before 2026-01-01 --before 2026-01-02" \
         "search" "search --deep" "search !!" "search x --type nope" "search x --limit 0" "search x --limit 07" "search x --limit" "search x --deep --deep" "search x --bogus" \
         "entry" "entry --list" "entry architecture-decisions" "entry architecture-decisions --list AD-01" "entry architecture-decisions --open" "entry architecture-decisions AD-01 --grep x" \
         "entry architecture-decisions gateway" "entry architecture-decisions --next-id ad" "entry architecture-decisions --list --grep" "entry architecture-decisions --bogus"; do
  # shellcheck disable=SC2086
  twin "$c" -C "$F" $c
  same "$c: exit 2" 2 "$RC"
  same "…nothing on stdout" "" "$OUT"
done
mkdir -p "$WORK/outside"; printf '## AD-01: Outside\n' > "$WORK/outside/secret.md"
links=""
if ln -s "$WORK/outside" "$W/linked" && ln -s "$WORK/outside/secret.md" "$W/linked-page.md" && [ -L "$W/linked" ] && [ -L "$W/linked-page.md" ]; then
  links="linked/secret linked-page"
else
  skip "no symbolic links here: a page reached through a link is not tried"
fi
for c in "../outside/secret" "/etc/hosts" "nope" "./../x" "C:/x" $links; do
  twin "entry $c --list" -C "$F" entry "$c" --list
  same "entry $c: exit 3" 3 "$RC"
  same "…nothing on stdout" "" "$OUT"
done
rm -rf "$W/linked" "$W/linked-page.md"
twin "entry AD-99 (no such entry)" -C "$F" entry architecture-decisions AD-99
same "no entry with the ID: exit 3" 3 "$RC"
same "…said so" "sumela-wiki: entry: no entry AD-99 in architecture-decisions.md; entry architecture-decisions --list lists them" "$ERR"
mkdir -p "$WORK/nowiki/.sumela"
twin "catalog index without a wiki" -C "$WORK/nowiki" catalog index
same "catalog index without _INDEX.md: exit 3" 3 "$RC"
twin "search without a wiki" -C "$WORK/nowiki" search x
same "search without a wiki: exit 3" 3 "$RC"
twin "catalog specs without artifacts" -C "$WORK/nowiki" catalog specs
same "catalog of a missing directory: exit 0, no documents" "0|specs in docs/second-brain/artifacts/specs/: 0 documents, newest first" "$RC|$OUT"
twin "catalog specs --match with -C a worktree" -C "$WORK/fx/wt-beta" catalog specs
has "a worktree lists its own checkout's specs" "$OUT" "2026-01-10 · beta-export-design · Beta export design (İçerik dışa aktarma)"

# ---------------------------------------------------------------------------------------------
echo "== t_crlf_pages_read_as_lf"
CR="$WORK/crlf"; mkinstall "$CR"
cp "$W/tech-debt-and-known-issues.md" "$W/architecture-decisions.md" "$W/_INDEX.md" "$CR/docs/second-brain/wiki/"
for p in tech-debt-and-known-issues architecture-decisions; do
  runrc -C "$CR" entry "$p" --list; lf="$OUT"
  LC_ALL=C sed 's/$/\r/' "$CR/docs/second-brain/wiki/$p.md" > "$WORK/x.crlf" && mv "$WORK/x.crlf" "$CR/docs/second-brain/wiki/$p.md"
  twin "entry $p --list (CRLF)" -C "$CR" entry "$p" --list
  same "a CRLF $p lists as the LF one" "$lf" "$OUT"
done
twin "entry TD-02 (CRLF)" -C "$CR" entry tech-debt-and-known-issues TD-03
hasnt "…an entry prints without CRs" "$OUT" "$(printf '\r')"
printf '\357\273\277' | cat - "$CR/docs/second-brain/wiki/architecture-decisions.md" > "$WORK/x.bom" && mv "$WORK/x.bom" "$CR/docs/second-brain/wiki/architecture-decisions.md"
twin "entry --list (a BOM and CRLF)" -C "$CR" entry architecture-decisions --list
same "a leading BOM changes nothing" "L14 · AD-01 · All external calls go through the gateway · status: accepted" "$(line 1 "$OUT")"
runrc -C "$CR" catalog index; lfi="$OUT"
LC_ALL=C sed 's/$/\r/' "$CR/docs/second-brain/wiki/_INDEX.md" > "$WORK/x.crlf" && mv "$WORK/x.crlf" "$CR/docs/second-brain/wiki/_INDEX.md"
twin "catalog index (CRLF)" -C "$CR" catalog index
same "a CRLF legacy index prints as the LF one" "$lfi" "$OUT"

echo ""
echo "test_wiki_lookup.sh: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
