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
#   t_entry_grep_cut_keeps_the_best_matches   over the budget, --grep lists the best matches first
#                                             (a rare term, the entry line), so the cut drops the
#                                             weakest [R1-33]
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
#   The R1-18 review, round 1 (pages from tests/lib/wiki-lookup-fixture.sh wlf_review_pages):
#   t_comment_marker_hides_nothing            a "<!--" mid-line opens nothing; an unclosed comment
#                                             is read as text (C1)
#   t_entry_markup_indent_setext              **ID**, ~~ID~~, an indented and a setext heading, a
#                                             bullet register (C2, M12)
#   t_status_anywhere_in_entry                Status after **Date:**, a paragraph, a sub-heading;
#                                             CRLF and a BOM (I1)
#   t_open_keeps_partly_in_force              "Superseded in part", "Done: partially" kept (I2)
#   t_unicode_punctuation_separates_words     curly quotes, an em dash, NBSP, guillemets (I3)
#   t_summary_table_is_no_duplicate           a summary row above its heading entry (I4)
#   t_escaped_pipes_and_id_column             \| inside a cell; the ID under an "ID" header (I5)
#   t_unclosed_frontmatter_recall             frontmatter never closed (I6)
#   t_sub_entry_is_no_duplicate               AD-12.1 inside AD-12 (M6)
#   t_nfd_folds                               a decomposed u-umlaut (M2)
#   t_next_id_counts_every_token              markup, bullets, a lowercase ID on a ref, a ref older
#                                             than 30 days (--all) (C2)
#   t_next_id_git_unreadable                  git refused inside a repository: exit 1 (C3)
#   t_links_out_of_the_wiki                   a linked _tasks or specs is not read; a linked
#                                             WIKI_PATH is (C4)
#   t_fifo_never_read                         a FIFO named *.md, behind a timeout guard (I7)
#   t_template_index_is_not_legacy            the shipped _INDEX.md.template prints whole (M1)
#   t_struck_ranks_below_live                 "(struck)", half the score (M3)
#   t_echo_bounded                            a 3,000 B term, a 17 KB --match (M5)
#   t_control_bytes                           C0, C1, a TAB in a file name, NUL (M7)
#   t_long_non_ascii_line_linear              a 500 KB non-ASCII line within 2 s (M8)
#   t_absolute_page_path                      an absolute page path inside the wiki (M10)
#   t_prefix_validation_whole_string          "AD\nX" is no prefix, "AD-1\nX" no ID (M11)
#   (M4, at most 20 search lines with the marker, and I8, git cat-file failing, are asserted in
#   t_outputs_within_caps and t_next_id_across_refs.)
#   The R1-18 review, round 2:
#   t_next_id_prefix_never_from_prose         "UTF-8", "ISO-8601", "RFC-2119" give no prefix: exit 3 (N1)
#   t_rule_under_a_line_is_no_heading         a Status line or a last paragraph right above "---" (N2)
#   t_list_items_as_entries                   nested, "*", ordered, linked and task-list ID items (N6)
#   t_link_above_a_root_is_read               docs/ a link: specs read; plans/ itself a link: not (N3)
#   t_grep_hint_bounded                       a 9,000 B --grep term: entries and a whole marker (N4)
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
# the time limits: as written on a developer's machine, twice that on a shared CI runner, four times on
# Windows, where Git Bash takes 20 to 40 ms to start a process (R1-32 measured it there)
TF=1; [ -z "${CI:-}" ] || TF=2; [ "$ON_WINDOWS" != true ] || TF=4
gp() { if [ "$ON_WINDOWS" = true ]; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
PWSH="$(command -v pwsh 2>/dev/null || true)"
# Git Bash would hand pwsh C:/Program Files/Git/etc/hosts for the page name /etc/hosts
export MSYS2_ARG_CONV_EXCL=/etc/hosts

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
# notices: the file of the recorded notices, in the state directory (LOCALAPPDATA on Windows)
notices() { find "$WORK" -name wiki-notices | head -1; }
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
echo "== t_entry_grep_cut_keeps_the_best_matches"
# 150 entries that share one common term, then the two that matter at the end of the page.
RK="$WORK/ranked"; mkinstall "$RK"; rk="$RK/docs/second-brain/wiki/tech-debt-ranked.md"
{ printf '# Debt\n\n'
  i=0; while [ $((i += 1)) -le 150 ]; do printf '## TD-%03d: Generic gateway issue with a title long enough to fill the budget\n\n**Status:** open\n\nText.\n\n' "$i"; done
  printf '## TD-151: Another gateway issue\n\n**Status:** open\n\nThe settlement of a ledger entry.\n\n'
  printf '## TD-152: Settlement ledger drift\n\n**Status:** resolved\n\nA gateway.\n'; } > "$rk"
twin "entry --list --grep, over the budget" -C "$RK" entry tech-debt-ranked --list --grep "gateway settlement ledger"
le "within 8,000 B" "$(bytes "$OUT")" 8000
has "the best match, last on the page, comes first" "$(line 1 "$OUT")" " · TD-152 · "
has "…then the one whose body holds the rare terms" "$(line 2 "$OUT")" " · TD-151 · "
has "…then equal matches in page order" "$(line 3 "$OUT")" " · TD-001 · "
rk_shown=$(( $(nlines "$OUT") - 1 ))
same "…the marker counts the rest and says how the list is ordered" "[cut: +$((152 - rk_shown)) lines — best matches first; narrow with --grep \"gateway settlement ledger\" (more terms) or --open]" "$(printf '%s' "$OUT" | tail -1)"
twin "…with --open" -C "$RK" entry tech-debt-ranked --list --open --grep "gateway settlement ledger"
has "--open drops the closed entry before the ranking" "$(line 1 "$OUT")" " · TD-151 · "
twin "entry --list --grep, within the budget" -C "$RK" entry tech-debt-ranked --list --grep "settlement ledger"
has "a list that fits stays in page order" "$(line 1 "$OUT")" " · TD-151 · "
hasnt "…without a marker" "$OUT" "[cut:"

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
if grep -q "^W10	W10 duplicate ID: tech-debt-and-known-issues.md" "$(notices)" 2>/dev/null; then ok "…recorded once in the state directory"; else bad "the W10 notice was not recorded"; fi
same "…once, however often it is printed" 1 "$(cat "$(notices)" | grep -c '^W10')"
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
le "search: at most 20 lines, the marker included [R1-18 review]" "$(nlines "$OUT")" 20
printf 'wiki-output\tcatalog\t3000\t-\t-\tyes\tsmaller here\nwiki-output\tsearch\t1000\t5\t-\tyes\tsmaller here\nwiki-output\tentry-list\t2000\t-\t-\tyes\tsmaller\nwiki-output\tentry-id\t150\t-\t-\tyes\tsmaller\n' > "$SC/.sumela/context-budgets.local.tsv"
twin "catalog tasks, local budget 3,000 B" -C "$SC" catalog tasks
le "a smaller local catalog budget holds" "$(bytes "$OUT")" 3000
twin "search, local budget 1,000 B and 5 lines" -C "$SC" search "generic task" --deep
le "…the search bytes" "$(bytes "$OUT")" 1000
le "…and lines (5, the marker included)" "$(nlines "$OUT")" 5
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
# git cat-file failing too: wiki_all_copies returns non-zero on any git failure (R1-17 review), so
# --next-id never prints an ID from a partial read [R1-18 review: a hard assertion now].
# twin_gitw <subcommand that fails> <label> <tool args>...: twin with that git. Bash alone on Windows: a program
# there has an .exe or .cmd name; PowerShell does not run a script named git, and the CI job hung there.
twin_gitw() {
  local g="$1" PWSH="$PWSH"; shift
  [ "$ON_WINDOWS" != true ] || PWSH=""
  GITW_FAIL="$g" PATH="$GITW:$PATH" twin "$@"
}
for g in for-each-ref worktree cat-file; do
  twin_gitw "$g" "git $g fails" -C "$F" entry architecture-decisions --next-id
  same "git $g fails: exit 1" 1 "$RC"
  same "…no ID printed" "" "$OUT"
  same "…the one-line error ends stderr" "sumela-wiki: entry failed to run (cannot read the copies of architecture-decisions.md on the visible refs)" "$(printf '%s\n' "$ERR" | tail -1)"
done
cp "$WORK/ad.keep" "$WORK/fx/wt-beta/docs/second-brain/wiki/architecture-decisions.md" 2>/dev/null
git -C "$WORK/fx/wt-beta" checkout -q -- docs/second-brain/wiki/architecture-decisions.md
NG="$WORK/nogit"; mkinstall "$NG"; cp "$W/architecture-decisions.md" "$NG/docs/second-brain/wiki/"
twin "--next-id outside git" -C "$NG" entry architecture-decisions --next-id
same "outside git: this checkout's file" "AD-05" "$OUT"
same "…and a notice says only that file was read [R1-18 review]" "sumela-wiki: notice: $(gp "$NG") is in no git repository: only this checkout's architecture-decisions.md was read" "$ERR"

# ---------------------------------------------------------------------------------------------
echo "== t_search_finds_task_decision_line"
twin "search idempotently" -C "$F" search idempotently
same "a Task Decisions line is found by default" "docs/second-brain/wiki/_tasks/2026-01-07-export-queue.md · idempotently · - D2 · 2026-01-08 · user · the exporter acks each message idempotently — retries stay safe → AD candidate (deferred)" \
  "$(line 1 "$OUT" | sed 's/^[0-9.]* · //')"
twin "search chatty (a struck decision)" -C "$F" search chatty
has "…a struck one too, marked [R1-18 review]" "$OUT" "_tasks/2026-01-07-export-queue.md · chatty · (struck) - ~~D1 · 2026-01-07"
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
  le "…within $((2 * TF)) s (ms)" "$((t1 - t0))" $((2000 * TF))
done
t0="$(ms)"; runrc -C "$BR" entry tech-debt-big --list --grep needlework; t1="$(ms)"
has "--grep reaches an entry deep in the register" "$OUT" "TD-1500"
le "…within $((2 * TF)) s (ms)" "$((t1 - t0))" $((2000 * TF))
t0="$(ms)"; runrc -C "$BR" entry tech-debt-big --list; t1="$(ms)"
le "--list within $((2 * TF)) s (ms)" "$((t1 - t0))" $((2000 * TF))
echo "  note: A12, bash: entry --list on the 512 KB register: $((t1 - t0)) ms"
t0="$(ms)"; runrc -C "$BR" entry tech-debt-big --next-id; t1="$(ms)"
same "--next-id on the register" "TD-$(printf '%04d' $((n_big + 1)))" "$OUT"
le "…within $((2 * TF)) s (ms)" "$((t1 - t0))" $((2000 * TF))

# ---------------------------------------------------------------------------------------------
echo "== t_scale_timings"
for c in "catalog tasks" "catalog summaries" "catalog index" "search fold text" "search generic decision --deep" "entry tech-debt-big --list --grep needlework" "entry tech-debt-big --next-id"; do
  t0="$(ms)"
  # shellcheck disable=SC2086
  runrc -C "$SC" $c
  t1="$(ms)"
  same "$c on the scale fixture: exit 0" 0 "$RC"
  le "…within $((2 * TF)) s (ms)" "$((t1 - t0))" $((2000 * TF))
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

# ---------------------------------------------------------------------------------------------
# The R1-18 review, round 1: one case per finding (C1-C4, I1-I7, M1-M12).
echo "== t_review_pages_built"
RV="$WORK/rv"; mkinstall "$RV"; RW="$RV/docs/second-brain/wiki"
if wlf_review_pages "$RW"; then ok "the review pages"; else bad "wlf_review_pages"; fi

echo "== t_comment_marker_hides_nothing [C1]"
twin "entry review-ad --list" -C "$RV" entry review-ad --list
has "a line holding \"<!--\" mid-line opens no comment: AD-08 still listed" "$OUT" " · AD-08 · Done partially · "
has "…AD-12 too" "$OUT" " · AD-12 · Parent · status: accepted"
same "…every entry of the page (AD-01..AD-09, AD-12)" 10 "$(nlines "$OUT")"
twin "entry review-uncom --list (a comment never closed)" -C "$RV" entry review-uncom --list
same "a comment never closed is read as text: both entries" "L3 · AD-71 · Before the comment · status: (none — in force)
L7 · AD-72 · After the comment · status: accepted" "$OUT"

echo "== t_entry_markup_indent_setext [C2][M12]"
twin "entry review-ad --list (markup)" -C "$RV" entry review-ad --list
has "a bold ID: \"## **AD-02**: ...\"" "$OUT" "L9 · AD-02 · Bold ID in the heading · status: accepted"
has "a struck heading, its title without the ~~" "$OUT" "L13 · AD-03 · Struck heading · status: superseded by AD-05"
has "an indented heading (two spaces)" "$OUT" "L17 · AD-04 · Indented heading · status: superseded"
has "a setext heading, its own title (the underline is no part of it)" "$OUT" "L22 · AD-05 · Setext heading · status: accepted"
twin "entry review-ad AD-05 (setext)" -C "$RV" entry review-ad AD-05
same "the setext entry runs from its text line" "AD-05: Setext heading
---------------------

A paragraph first.

**Status:** accepted" "$OUT"
twin "entry review-bullets --list" -C "$RV" entry review-bullets --list
same "a bullet register: each ID bullet an entry, its indented Status read" "L3 · TD-01 · First bullet issue · status: resolved
L5 · TD-02 · Second bullet issue · status: (none — in force)" "$OUT"
twin "entry review-bullets TD-01" -C "$RV" entry review-bullets TD-01
same "a bullet entry prints with its indented lines" "- **TD-01** — First bullet issue
  - **Status:** resolved" "$OUT"

echo "== t_status_anywhere_in_entry [I1]"
runrc -C "$RV" entry review-ad --list
has "Status after **Date:**" "$OUT" "AD-04 · Indented heading · status: superseded"
has "Status after a paragraph" "$OUT" "AD-05 · Setext heading · status: accepted"
has "Status after a sub-heading" "$OUT" "AD-06 · Status after a sub-heading · status: deprecated"
printf '\357\273\277' > "$RW/review-crlf.md" && LC_ALL=C sed 's/$/\r/' "$RW/review-ad.md" >> "$RW/review-crlf.md"
twin "entry review-crlf --list (CRLF and a BOM)" -C "$RV" entry review-crlf --list
same "a CRLF page with a BOM lists as the LF one" "$(runrc -C "$RV" entry review-ad --list; printf '%s' "$OUT")" "$(runrc -C "$RV" entry review-crlf --list; printf '%s' "$OUT")"
rm -f "$RW/review-crlf.md"

echo "== t_open_keeps_partly_in_force [I2]"
twin "entry review-ad --list --open" -C "$RV" entry review-ad --list --open
same "--open keeps partly superseded or done entries, drops closed ones" "AD-01 AD-02 AD-05 AD-07 AD-08 AD-12" "$(printf '%s\n' "$OUT" | cut -d' ' -f3 | tr '\n' ' ' | sed 's/ $//')"

echo "== t_unicode_punctuation_separates_words [I3]"
for q in gateway queue cache ledger vault; do
  twin "search $q" -C "$RV" search "$q"
  has "\"$q\" next to non-ASCII punctuation is at a word start" "$OUT" "review-punct.md · $q · "
done
twin "search \"zebra — giraffe\"" -C "$RV" search "zebra — giraffe"
has "an em dash in a query is no term" "$OUT" 'no match for "zebra giraffe"'

echo "== t_summary_table_is_no_duplicate [I4]"
twin "entry review-table AD-31" -C "$RV" entry review-table AD-31
same "the heading entry only, no W10" "0|## AD-31: Summarised

**Status:** accepted|" "$RC|$OUT|$ERR"

echo "== t_escaped_pipes_and_id_column [I5]"
twin "entry review-table --list" -C "$RV" entry review-table --list
same "\\| stays in its cell; the ID under an \"ID\" header" "L9 · AD-31 · Summarised · status: accepted
L17 · TD-41 · Remove the | flag · status: open
L18 · TD-42 · Pipe a|b in code · status: resolved
L24 · TD-51 · Under the ID header · status: open" "$OUT"

echo "== t_unclosed_frontmatter_recall [I6]"
twin "entry review-unfm --list" -C "$RV" entry review-unfm --list
same "frontmatter never closed is read as text" "L7 · AD-61 · Still listed · status: accepted" "$OUT"

echo "== t_sub_entry_is_no_duplicate [M6]"
twin "entry review-ad AD-12" -C "$RV" entry review-ad AD-12
same "AD-12.1 is part of AD-12: one entry, no W10" "0|1|" "$RC|$(printf '%s\n' "$OUT" | grep -c '^## AD-12:')|$ERR"
has "…the part printed inside it" "$OUT" "### AD-12.1 A part of AD-12"

echo "== t_nfd_folds [M2]"
twin "search munchen (NFD page)" -C "$RV" search munchen
has "a decomposed u-umlaut folds as the composed one" "$OUT" "review-nfd.md · munchen · "

echo "== t_next_id_counts_every_token [C2]"
twin "--next-id on review-ad" -C "$RV" entry review-ad --next-id
same "AD-12.1 counts as 12: AD-13" "AD-13" "$OUT"
twin "--next-id on review-bullets" -C "$RV" entry review-bullets --next-id
same "a bullet register: TD-03" "TD-03" "$OUT"
twin "--next-id on review-table" -C "$RV" entry review-table --next-id TD
same "every TD token: TD-52" "TD-52" "$OUT"
now="$(date +%s)"
mkref() {  # <ref> <committer epoch> <text to append>
  local blob tree commit
  blob="$( { cat "$W/architecture-decisions.md"; printf '%s\n' "$3"; } | git -C "$F" hash-object -w --stdin)" &&
    rm -f "$WORK/idx" && GIT_INDEX_FILE="$WORK/idx" git -C "$F" read-tree main &&
    GIT_INDEX_FILE="$WORK/idx" git -C "$F" update-index --add --cacheinfo "100644,$blob,docs/second-brain/wiki/architecture-decisions.md" &&
    tree="$(GIT_INDEX_FILE="$WORK/idx" git -C "$F" write-tree)" &&
    commit="$(GIT_AUTHOR_NAME=Fixture GIT_AUTHOR_EMAIL=fixture@example.com GIT_COMMITTER_NAME=Fixture GIT_COMMITTER_EMAIL=fixture@example.com \
      GIT_AUTHOR_DATE="@$2 +0000" GIT_COMMITTER_DATE="@$2 +0000" git -C "$F" commit-tree "$tree" -p main -m "ref $1")" &&
    git -C "$F" update-ref "$1" "$commit"
}
mkref refs/heads/feature/lower "$now" '## ad-14: lowercase on another branch' || bad "making feature/lower"
twin "--next-id with a lowercase ad-14 on a ref" -C "$F" entry architecture-decisions --next-id
same "a lowercase ID on another branch counts: AD-15" "AD-15" "$OUT"
mkref refs/heads/feature/old "$((now - 60 * 86400))" '## AD-20: on a branch quiet for 60 days' || bad "making feature/old"
twin "--next-id with AD-20 on a ref older than 30 days" -C "$F" entry architecture-decisions --next-id
same "every ref merged into no base counts, however old (--all): AD-21" "AD-21" "$OUT"
git -C "$F" update-ref -d refs/heads/feature/lower; git -C "$F" update-ref -d refs/heads/feature/old

echo "== t_next_id_git_unreadable [C3]"
twin_gitw rev-parse "git rev-parse refused inside a repository" -C "$F" entry architecture-decisions --next-id
same "exit 1, no ID" "1|" "$RC|$OUT"
same "git's message, then the tool's line" "fatal: simulated failure (rev-parse)
sumela-wiki: entry failed to run (git cannot read the repository of $(gp "$F") (its message is above): --next-id reads every copy of architecture-decisions.md)" "$ERR"

echo "== t_links_out_of_the_wiki [C4]"
LK="$WORK/lk"; mkinstall "$LK"; OUTS="$WORK/outside"
mkdir -p "$OUTS/tasks" "$OUTS/specs" "$OUTS/wiki" "$LK/docs/second-brain/artifacts"
printf -- '---\ntitle: Outside task\n---\n\n# Task — Outside secret\n' > "$OUTS/tasks/2026-01-01-out.md"
printf '# Outside spec secret\n' > "$OUTS/specs/2026-01-01-out.md"
printf '# Outside wiki secret\n' > "$OUTS/wiki/page.md"
printf '# Inside page\n' > "$LK/docs/second-brain/wiki/inside.md"
if ln -s "$OUTS/tasks" "$LK/docs/second-brain/wiki/_tasks" && ln -s "$OUTS/specs" "$LK/docs/second-brain/artifacts/specs" && ln -s "$OUTS/wiki" "$LK/docs/second-brain/wikilink" && [ -L "$LK/docs/second-brain/wikilink" ]; then
  twin "catalog tasks (a linked _tasks)" -C "$LK" catalog tasks
  same "a linked collection is not read" "tasks in docs/second-brain/wiki/_tasks/: 0 documents, newest first" "$OUT"
  same "…one notice says so" "sumela-wiki: notice: the tasks directory docs/second-brain/wiki/_tasks/ is a symbolic link or lies under one; it is not read" "$ERR"
  twin "catalog specs (a linked specs)" -C "$LK" catalog specs
  same "…specs too" "specs in docs/second-brain/artifacts/specs/: 0 documents, newest first" "$OUT"
  twin "search secret --deep" -C "$LK" search secret --deep
  hasnt "search reads nothing through them" "$OUT" "secret ·"
  WIKI_PATH=docs/second-brain/wikilink twin "search secret with WIKI_PATH naming a linked wiki" -C "$LK" search secret
  has "the configured wiki is read wherever it points" "$OUT" "docs/second-brain/wikilink/page.md · secret · # Outside wiki secret"
else
  skip "no symbolic links here: the linked-collection cases are not tried"
fi

echo "== t_fifo_never_read [I7]"
FI="$WORK/fifo"; mkinstall "$FI"; printf '# Page\n\n## AD-1: One\n' > "$FI/docs/second-brain/wiki/page.md"
if [ "$ON_WINDOWS" != true ] && mkfifo "$FI/docs/second-brain/wiki/fifo.md" 2>/dev/null; then
  for c in "entry fifo --list" "search one --deep" "catalog index"; do
    # A timeout guard: a reader that opens the FIFO would block for ever.
    # shellcheck disable=SC2086
    perl -e 'alarm 60; exec @ARGV' "$SH" "$TOOL" -C "$FI" $c > "$WORK/f.out" 2> "$WORK/f.err"; brc=$?
    [ "$c" != "entry fifo --list" ] || fifo_rc="$brc"
    if [ -n "$PWSH" ]; then
      # shellcheck disable=SC2086
      perl -e 'alarm 120; exec @ARGV' "$PWSH" -NoProfile -File "$(gp "$TOOL_DIR/sumela-wiki.ps1")" -C "$FI" $c > "$WORK/fp.out" 2> "$WORK/fp.err"; prc=$?
      if [ "$prc" -ge 128 ]; then bad "pwsh $c: blocked on the FIFO (killed, exit $prc)"; else ok "pwsh $c: did not block (exit $prc)"; fi
      if cmp -s "$WORK/f.out" "$WORK/fp.out" && cmp -s "$WORK/f.err" "$WORK/fp.err" && [ "$brc" = "$prc" ]; then ok "$c: both twins print the same bytes"; else bad "$c: the twins differ"; fi
    fi
    [ "$brc" -lt 128 ] && ok "bash $c: did not block (exit $brc)" || bad "bash $c: blocked (exit $brc)"
  done
  same "entry on a FIFO: refused, exit 3" 3 "$fifo_rc"
else
  skip "no FIFO here (Windows): the FIFO cases are not tried"
fi

echo "== t_template_index_is_not_legacy [M1]"
TI="$WORK/tindex"; mkinstall "$TI"
sed 's/{{project_name}}/fixture/g' "$REPO_ROOT/docs/second-brain/template/wiki/_INDEX.md.template" > "$TI/docs/second-brain/wiki/_INDEX.md"
twin "catalog index (the shipped template)" -C "$TI" catalog index
same "the template's index prints whole: a link in a comment is no per-artifact line" "$(tr -d '\r' < "$TI/docs/second-brain/wiki/_INDEX.md")" "$OUT"

echo "== t_struck_ranks_below_live [M3]"
twin "search poll" -C "$F" search poll
has "a match in a struck decision only: marked (struck)" "$OUT" "_tasks/2026-01-07-export-queue.md · poll · (struck) - ~~D1 · 2026-01-07 · agent · poll the queue"
printf -- '---\ntype: task\ntitle: Live poller\n---\n\n# Task — Live poller\n\n## Task Decisions\n\n- D1 · 2026-01-01 · user · poll the queue on start → task\n' > "$W/_tasks/2025-12-01-live-poller.md"
twin "search poll (a live and a struck match)" -C "$F" search poll
same "the live match ranks above the struck one, though older" "_tasks/2025-12-01-live-poller.md _tasks/2026-01-07-export-queue.md" \
  "$(printf '%s\n' "$OUT" | sed -n 's|^[0-9.]* · docs/second-brain/wiki/\([^ ]*\) · .*|\1|p' | tr '\n' ' ' | sed 's/ $//')"
rm -f "$W/_tasks/2025-12-01-live-poller.md"

echo "== t_echo_bounded [M5]"
long="$(LC_ALL=C awk 'BEGIN { while (n++ < 3000) printf "q" }')"
twin "search a 3,000 B term" -C "$F" search "$long"
le "the no-hit text stays within the search budget" "$(bytes "$OUT")" 4000
has "…the term shown cut" "$OUT" '..." in '
huge="$(LC_ALL=C awk 'BEGIN { while (n++ < 1700) printf "abcdefghi " }')"
twin "catalog specs --match 17 KB" -C "$F" catalog specs --match "$huge"
le "the catalog header stays within the catalog budget" "$(bytes "$OUT")" 16000

echo "== t_control_bytes [M7]"
CB="$WORK/ctl"; mkinstall "$CB"; mkdir -p "$CB/docs/second-brain/artifacts/specs"
printf '# C1 \302\233 31m and \033[31m title\n' > "$CB/docs/second-brain/artifacts/specs/2026-01-02-ctl.md"
printf '## AD-1: zeta\000junk\n\n**Status:** accepted\n' > "$CB/docs/second-brain/wiki/nul.md"
if [ "$ON_WINDOWS" != true ]; then printf '# Tab name\n' > "$CB/docs/second-brain/artifacts/specs/2026-01-01-a	b.md"; fi
twin "catalog specs (control bytes)" -C "$CB" catalog specs
has "C0 and C1 controls print as ?" "$OUT" "2026-01-02 · ctl · C1 ? 31m and ?[31m title"
if [ "$ON_WINDOWS" != true ]; then has "a TAB in a file name prints as a space, the row whole" "$OUT" "2026-01-01 · a b · Tab name"; fi
twin "entry nul --list (a NUL byte)" -C "$CB" entry nul --list
same "a line's text ends at its NUL" "L1 · AD-1 · zeta · status: accepted" "$OUT"

echo "== t_long_non_ascii_line_linear [M8]"
LL="$WORK/long"; mkinstall "$LL"
LC_ALL=C awk 'BEGIN { printf "# Long line\n\n"; while (n++ < 100000) printf "\320\264\320\260 "; printf "\303\266needle\n" }' > "$LL/docs/second-brain/wiki/long.md"
t0="$(ms)"; runrc -C "$LL" search oneedle --deep; t1="$(ms)"
has "a 500 KB non-ASCII line is searched (o-umlaut folded)" "$OUT" "long.md · oneedle · "
le "…within $((2 * TF)) s, folding linear (ms)" "$((t1 - t0))" $((2000 * TF))

echo "== t_absolute_page_path [M10]"
twin "entry <absolute path inside the wiki>" -C "$F" entry "$(gp "$W")/architecture-decisions.md" --list
same "an absolute path inside the wiki is the page" "$(runrc -C "$F" entry architecture-decisions --list; printf '%s' "$OUT")" "$(runrc -C "$F" entry "$W/architecture-decisions.md" --list; printf '%s' "$OUT")"
twin "entry <absolute path outside the wiki>" -C "$F" entry "$(gp "$WORK")/outside/specs/2026-01-01-out.md" --list
same "…outside it: refused" 3 "$RC"

echo "== t_prefix_validation_whole_string [M11]"
twin "--next-id with a prefix holding a newline" -C "$F" entry architecture-decisions --next-id "$(printf 'AD\nX')"
same "a prefix is checked as one string: exit 2" 2 "$RC"
twin "an ID holding a newline" -C "$F" entry architecture-decisions "$(printf 'AD-1\nX')"
same "…an ID too" 2 "$RC"

# ---------------------------------------------------------------------------------------------
# The R1-18 review, round 2 (N1-N6).
echo "== t_next_id_prefix_never_from_prose [N1]"
for p in review-prose review-rfc; do
  twin "--next-id on $p" -C "$RV" entry "$p" --next-id
  same "$p: no prefix from prose (UTF-8, ISO-8601, RFC-2119): exit 3, no ID" "3|" "$RC|$OUT"
  has "…it names the prefix to give" "$ERR" "holds no entry ID to number from; name the prefix: entry $p --next-id AD"
done
twin "--next-id TD on review-prose" -C "$RV" entry review-prose --next-id TD
same "…with a prefix given: TD-01" "TD-01" "$OUT"

echo "== t_rule_under_a_line_is_no_heading [N2]"
twin "entry review-rule --list" -C "$RV" entry review-rule --list
same "a Status line right above --- is still the Status; nothing ends early" "L3 · AD-1 · One · status: superseded
L8 · AD-2 · Two · status: accepted
L12 · AD-3 · Three · status: (none — in force)
L17 · AD-4 · Four · status: (none — in force)" "$OUT"
twin "entry review-rule AD-1" -C "$RV" entry review-rule AD-1
same "the entry keeps its Status line and the rule" "## AD-1: One

**Status:** superseded
---" "$OUT"
twin "entry review-rule AD-3" -C "$RV" entry review-rule AD-3
same "a last paragraph above a separator stays in the entry" "## AD-3: Three

The last paragraph of AD-3.
---" "$OUT"

echo "== t_list_items_as_entries [N6]"
twin "entry review-list --list" -C "$RV" entry review-list --list
same "nested, starred, ordered, linked and task-list ID items are entries" "L3 · TD-01 · retries are not configurable · status: resolved
L6 · TD-02 · export lost characters · status: open
L7 · TD-03 · nested follow-up item · status: (none — in force)
L9 · TD-04 · plain one · status: (none — in force)
L10 · TD-05 · star bullet · status: (none — in force)
L11 · TD-06 · ordered list item · status: (none — in force)
L12 · TD-07 · linked bullet · status: (none — in force)
L13 · TD-08 · task-list bullet · status: (none — in force)
L14 · TD-09 · done task-list bullet · status: (none — in force)" "$OUT"
twin "entry review-list TD-02" -C "$RV" entry review-list TD-02
same "a Status line at the nested item's depth belongs to the outer item, which spans it" "- TD-02: export lost characters
  - TD-03 nested follow-up item
  - **Status:** open" "$OUT"
twin "--next-id on review-list" -C "$RV" entry review-list --next-id
same "…TD-10" "TD-10" "$OUT"

echo "== t_link_above_a_root_is_read [N3]"
LA="$WORK/linkabove"; RD="$WORK/realdocs"
mkdir -p "$LA/.sumela" "$RD/second-brain/wiki" "$RD/second-brain/artifacts/specs" "$WORK/elsewhere-plans" && printf '0.20.1\n' > "$LA/.sumela/VERSION"
printf '# Spec alpha\n' > "$RD/second-brain/artifacts/specs/2026-01-01-s.md"
printf '# Plan beta\n' > "$WORK/elsewhere-plans/2026-01-02-p.md"
if ln -s "$RD" "$LA/docs" && ln -s "$WORK/elsewhere-plans" "$RD/second-brain/artifacts/plans" && [ -L "$LA/docs" ]; then
  twin "catalog specs (docs/ is a link)" -C "$LA" catalog specs
  same "a link above the artifacts root: the specs are read, no notice" "0|specs in docs/second-brain/artifacts/specs/: 1 document, newest first
2026-01-01 · s · Spec alpha|" "$RC|$OUT|$ERR"
  twin "search spec --type specs (docs/ is a link)" -C "$LA" search spec --type specs
  has "…search reads them too" "$OUT" "docs/second-brain/artifacts/specs/2026-01-01-s.md · spec · # Spec alpha"
  twin "catalog plans (plans/ itself a link)" -C "$LA" catalog plans
  same "a collection that is itself a link below its root: not read" "plans in docs/second-brain/artifacts/plans/: 0 documents, newest first" "$OUT"
  has "…said once" "$ERR" "notice: the plans directory docs/second-brain/artifacts/plans/ is a symbolic link or lies under one; it is not read"
else
  skip "no symbolic links here: the link-above-a-root cases are not tried"
fi

echo "== t_grep_hint_bounded [N4]"
long9k="$(LC_ALL=C awk 'BEGIN { while (n++ < 9000) printf "z" }')"
twin "entry --list --grep with a 9,000 B term" -C "$BR" entry tech-debt-big --list --grep "module $long9k"
le "within the entry-list budget" "$(bytes "$OUT")" 8000
has "…entries listed" "$(line 1 "$OUT")" "L10 · TD-0001 · "
case "$(printf '%s' "$OUT" | tail -1)" in
  "[cut: +"*'..." (more terms) or --open]') ok "…the marker whole, the echoed terms cut at 200 B" ;;
  *) bad "…the marker whole (got '$(printf '%s' "$OUT" | tail -1 | cut -c1-120)')" ;;
esac

echo ""
echo "test_wiki_lookup.sh: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
