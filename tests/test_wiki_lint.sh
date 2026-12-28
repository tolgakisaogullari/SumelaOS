#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# tests/test_wiki_lint.sh - sumela-wiki lint (R1-22) and section 5b of validate-structure.sh, which
# runs it on every commit. Twin suite: tests/test_wiki_lint.ps1 (t_ps_lint_equals_bash_lint).
#
# The plan's tests:
#   t_each_check_fires_and_is_silent_on_clean   every check of W01-W25 that ships in 0.20.1
#   t_diff_scoped_only_added_lines              lines that were there, moved, or were edited in place
#   t_strict_new_only_exit1_only_on_new
#   t_default_exit0_even_on_internal_error      a broken module, a missing budgets table, an unset
#                                               variable, no git: one line, exit 0; --strict exits 1
#   t_validate_structure_never_blocks_on_lint_crash   (a stub that exits 7, one that floods, a
#                                               missing one), through the real pre-commit hook too
#   t_budget_switch_silences_budget_only_keeps_w20_w22_w24 [RQ-12]
#   t_w20_foreign_record_edit, t_w20_skipped_during_merge, t_w20_handover_exempt [RT-18]
#   t_w22_deleted_rule_line, t_w22_merge_commit_loss [RT-06]
#   t_w24_loosening_words [RQ-10]
#   t_w25_zombie_after_7_days [RT-05]
#   t_tasks_and_team_never_orphans [RT-15]
#   t_scale_lint_staged_under_1s [RU-I12]
# and this design's:
#   t_templates_zero_findings      the framework's own templates, rendered: staged, committed, whole
#   t_rendered_pages_within_budget their sizes; the digest and catalog index read them as the new layout
#   t_old_template_links_exempt    v0.19's current state, untouched: its links to pages not made yet
#   t_tool_writes_are_silent       every task and team write, committed as the tool prints it: no W22,
#                                  no W20 (compact's stubs, --reinstate, a handover, attach, --from,
#                                  --repair, a renumbering)
#   t_w22_hand_edits               rewritten in place, un-struck, un-confirmed, twice, a deleted and a
#                                  renamed record, a stub without its archive
#   t_w20_after_task_merge_from, t_w20_without_a_dev_key, t_w20_branch_mode_my_edits_only
#   t_odd_file_names, t_no_wiki_is_silent, t_hostile_text_is_never_printed
#   t_output_bounded               10 findings, then the "+N more" line; the order: records first
#   t_summary_and_last_run         the line, its bound, and the cache's six fields
#   t_hook_index                   git commit -a and git commit <paths> are judged as they land
#   t_squash_merge_keeps_w22       git merge --squash leaves no merge commit to verify later
#   t_file_and_usage, t_merge_state_only_w10, t_leaves_no_trace
# and the review's (fix round 1):
#   t_fixes_followed_to_the_letter, t_w21_fixes_followed   every command a fix prints, run as printed:
#                                  it clears its finding, and none retires or rewords a user's rule
#                                  but on the user's word [F1][F7]
#   t_owner_is_told_not_closed     another developer's tasks and files: "tell its owner" [F5]
#   t_w22_size_in_steps            a record over its budget is said once per 2,000 B [F7]
#   t_replay_clean_records_are_silent   a rebase and a cherry-pick of records both sides wrote with the
#                                  tool: no stop finds anything; a rule a resolution dropped is found [F2]
#   t_precommit_reaches_deletions_renames_and_wiki_path   the real hook, warn only [F3]
#   t_branch_without_a_base_says_so [F4], t_closing_line_runs_the_tool [M1]
#   t_w03_moves_and_assets         a page renamed or split; only .md files are diffed [M2][M4]
#   t_awk_portable                 names mawk would stop on; the same lines under each awk here
#
# Every case builds its own throwaway repositories under one temporary directory; the state base
# is redirected into it.
# Run from anywhere:  bash tests/test_wiki_lint.sh [<test name>...]   (SKIP_SCALE=1 skips the
# scale fixture; with names, only those run)
# Exit 0 = all assertions passed, 1 = a failure (printed above).
# -----------------------------------------------------------------------------
set -uo pipefail
unset CDPATH

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
TOOL_DIR="$REPO_ROOT/.sumela/skills/using-second-brain/scripts"
TOOL="$TOOL_DIR/sumela-wiki.sh"
for f in "$TOOL" "$TOOL_DIR/lib/wiki-lint.sh" "$REPO_ROOT/scripts/validate-structure.sh"; do
  [ -f "$f" ] || { echo "FAIL: $f missing"; exit 1; }
done
# shellcheck source=lib/wiki-scale-fixture.sh
. "$REPO_ROOT/tests/lib/wiki-scale-fixture.sh"       # also sources wiki-fixture.sh
# shellcheck source=lib/wiki-lint-fixture.sh
. "$REPO_ROOT/tests/lib/wiki-lint-fixture.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/wiki-lint.XXXXXX")" && [ -n "$WORK" ] && [ -d "$WORK" ] || { echo "FAIL: cannot create a temporary directory (mktemp -d)" >&2; exit 1; }
trap 'rm -rf "$WORK"' EXIT
WORK="$(cd "$WORK" && pwd -P)" && [ -n "$WORK" ] || { echo "FAIL: cannot enter the temporary directory" >&2; exit 1; }
mkdir -p "$WORK/tmp"
export TMPDIR="$WORK/tmp"
wf_hermetic_git "$WORK" || { echo "FAIL: wf_hermetic_git"; exit 1; }
WF_T0="$(( $(date +%s) - 3600 ))"

PASS=0 FAIL=0
ok()   { echo "  PASS  $1"; PASS=$((PASS + 1)); }
bad()  { echo "  FAIL  $1"; FAIL=$((FAIL + 1)); }
skip() { echo "  SKIP  $1"; }
same() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (expected '$2', got '$3')"; fi; }
has()  { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1 (wanted '$3' in '$2')" ;; esac; }
hasnt() { case "$2" in *"$3"*) bad "$1 ('$3' found in '$2')" ;; *) ok "$1" ;; esac; }
lines() { if [ -z "$1" ]; then echo 0; else printf '%s\n' "$1" | wc -l | tr -d ' '; fi; }

case "$(uname -s 2>/dev/null)" in MINGW*|MSYS*|CYGWIN*) ON_WINDOWS=true ;; *) ON_WINDOWS=false ;; esac
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_PREFIX WIKI_PATH SUMELA_SUMMARIES_DIR GIT_LITERAL_PATHSPECS SUMELA_DISABLE_BUDGET_WARN
export XDG_STATE_HOME="$WORK/state"
if [ "$ON_WINDOWS" = true ]; then
  mkdir -p "$WORK/localappdata"; LOCALAPPDATA="$(cygpath -w "$WORK/localappdata")"; export LOCALAPPDATA
fi
SH="${BASH:-bash}"
# the time limits: as written on a developer's machine, twice that on a shared CI runner, four times on
# Windows, where Git Bash takes 20 to 40 ms to start a process (R1-32 measured it there)
TF=1; [ -z "${CI:-}" ] || TF=2; [ "$ON_WINDOWS" != true ] || TF=4
ms() { perl -MTime::HiRes=time -e 'printf "%d\n", time * 1000' 2>/dev/null || echo $(( $(date +%s) * 1000 )); }

# L <dir> <lint args>...: sets OUT (the findings), HOW (the closing line after them, "" when none), ERR,
# RC.  T <dir> <task args>...: the task command: OUT, ERR, RC
L() { local d="$1"; shift; OUT="$("$SH" "$TOOL" -C "$d" lint "$@" 2> "$WORK/run.err")"; RC=$?; ERR="$(cat "$WORK/run.err")"; how; }
how() {
  HOW=""
  case "$OUT" in *"run the commands above from"*) HOW="$(printf '%s\n' "$OUT" | tail -1)"; OUT="$(printf '%s\n' "$OUT" | sed '$d')" ;; esac
}
T() { local d="$1"; shift; OUT="$("$SH" "$TOOL" -C "$d" task "$@" 2> "$WORK/run.err")"; RC=$?; ERR="$(cat "$WORK/run.err")"; }
quiet() { L "$2" --staged; same "$1" "0||" "$RC|$OUT|$ERR"; }                 # quiet <what> <dir>
KEY=2026-01-05-alpha
KEYB=2026-01-06-beta

ONLY=" $* "
run() { [ "$ONLY" = "  " ] || case "$ONLY" in *" $1 "*) ;; *) return 1 ;; esac; echo "== $1"; }

# ---------------------------------------------------------------------------------------------
if run t_templates_zero_findings; then
  m="$WORK/tpl"; mkdir -p "$m"; git init -q -b main "$m"; mkdir -p "$m/.sumela"; printf '0.20.1\n' > "$m/.sumela/VERSION"
  render "$m"; git -C "$m" add -A
  quiet "the rendered templates, staged before the first commit: nothing" "$m"
  wf_commit "$m" init
  for a in "" --changed --branch "--merges HEAD"; do
    # shellcheck disable=SC2086
    L "$m" $a; same "...committed: lint $a says nothing" "0||" "$RC|$OUT|$ERR"
  done
  L "$m" --summary; same "...lint --summary: clean" "0|lint: clean" "$RC|$OUT"
  L "$m" --strict; same "...lint --strict passes" "0|" "$RC|$OUT"
  # the templates again on a task branch, as an update that adds a page would stage them
  git -C "$m" checkout -q -b feature/tpl; render "$m"; printf 'x\n' > "$m/$WIKI/topic.md"; git -C "$m" add -A
  quiet "...a new page on a task branch: nothing" "$m"
  # the whole wiki arriving on a task branch (a team adopts it in a pull request)
  m="$WORK/adopt"; mkdir -p "$m"; git init -q -b main "$m"; printf 'x\n' > "$m/code.txt"; wf_commit "$m" code; git -C "$m" checkout -q -b feature/adopt; mkdir -p "$m/.sumela"; render "$m"; git -C "$m" add -A
  quiet "...the templates new on a task branch: nothing" "$m"
fi

# ---------------------------------------------------------------------------------------------
if run t_rendered_pages_within_budget; then
  m="$WORK/fresh"; mk "$m"; W="$m/$WIKI"
  for t in active-project-context.md:3000 _INDEX.md:8000; do
    n="$(wc -c < "$W/${t%:*}" | tr -d ' ')"; if [ "$n" -le "${t#*:}" ]; then ok "the rendered ${t%:*} is $n B, at most ${t#*:}"; else bad "the rendered ${t%:*} is $n B, over ${t#*:}"; fi
  done
  D="$("$SH" "$TOOL" -C "$m" digest 2> "$WORK/run.err")"
  has "the digest shows the rendered page's sections" "$D" "## Focus"; hasnt "...and does not call it a legacy page" "$D" "legacy page"
  has "...its Core pages line names it" "$D" "Core pages: active-project-context"
  OUT="$("$SH" "$TOOL" -C "$m" catalog index 2>&1)"; has "catalog index shows the Collections" "$OUT" "team show"; hasnt "...and leaves no line out as a legacy index" "$OUT" "[cut:"
fi

# ---------------------------------------------------------------------------------------------
if run t_old_template_links_exempt; then
  # an install that never touched its v0.19 page: the links that template had are no W12 (setup and
  # the updater keep the page as it is)
  m="$WORK/old"; mk "$m"
  printf -- '---\ntype: core\ntags: [active-context]\ndate_created: %s\ndate_updated: %s\n---\n\n# Active Project Context\n\n## Active Sprint\n\n## Next Steps\n\n1. <!-- Next step 1 -->\n\n## References\n\n- **Architecture decisions:** [[architecture-decisions]]\n- **Domain entities:** [[domain-entities]]\n- **Tech debt:** [[tech-debt-and-known-issues]]\n- **API registry:** [[api-registry]]\n' "$TODAY" "$TODAY" > "$m/$WIKI/active-project-context.md"
  L "$m"; same "v0.19's untouched current state: no finding" "0||" "$RC|$OUT|$ERR"
  printf -- '- [[another-page]]\n' >> "$m/$WIKI/active-project-context.md"
  L "$m"; has "...any other missing page still is one" "$OUT" "1 link to a page or file that is not there: [[another-page]]"
fi

# ---------------------------------------------------------------------------------------------
if run t_line_budgets_never_at_commit; then
  # v0.19 pages over the line budgets (120 and 45): a commit that adds to them hears nothing of it
  m="$WORK/longold"; mk "$m"
  LC_ALL=C awk 'BEGIN { print "# Index\n\n## Core\n"; for (i = 0; i < 150; i++) print "- topic " i }' > "$m/$WIKI/_INDEX.md"
  LC_ALL=C awk 'BEGIN { print "# Active Project Context\n\n## Active Sprint\n"; for (i = 0; i < 60; i++) print "- item " i }' > "$m/$WIKI/active-project-context.md"
  wf_commit "$m" old; base "$m"
  for p in _INDEX.md active-project-context.md; do printf -- '- one more\n' >> "$m/$WIKI/$p"; done; git -C "$m" add -A
  quiet "legacy pages over their line budgets, a line added to each: the commit hears nothing" "$m"
  git -C "$m" checkout -q -b feature/longold; quiet "...on a task branch too" "$m"
  L "$m"; has "...lint over the whole wiki reports _INDEX.md, as info" "$OUT" "W02 (info) $WIKI/_INDEX.md: the page has 155 lines, over its 120"
  has "...and current state" "$OUT" "W02 (info) $WIKI/active-project-context.md: the page has 65 lines, over its 45"
fi

# ---------------------------------------------------------------------------------------------
if run t_each_check_fires_and_is_silent_on_clean; then
  C="$WORK/each"; mk "$C"
  IX="$C/$WIKI/_INDEX.md"; AC="$C/$WIKI/active-project-context.md"; SX="$C/$WIKI/_SEARCH_INDEX.md"; LG="$C/$WIKI/_LOG.md"; AD="$C/$WIKI/architecture-decisions.md"
  L "$C"; same "a clean wiki: lint prints nothing, exit 0" "0||" "$RC|$OUT|$ERR"
  quiet "a clean wiki: lint --staged prints nothing" "$C"
  fresh() { git -C "$C" reset -q --hard; git -C "$C" clean -qfd; git -C "$C" checkout -q main; git -C "$C" branch -q -D feature/one 2> /dev/null; git -C "$C" checkout -q -b feature/one; }
  # fires <mode> <code> <what>: the code, a fixer, one line per finding; then the wiki as it was: silent
  fires() {
    [ "$1" != --staged ] || git -C "$C" add -A
    L "$C" $1
    if printf '%s\n' "$OUT" | grep -q "^$2 \{0,1\}\((info) \)\{0,1\}docs/.*: .* $MDASH fix: ..*"; then ok "$2 fires (lint $1): $3"; else bad "$2 fires (lint $1): $3 (got '$OUT' '$ERR')"; fi
    same "...exit 0, nothing on stderr" "0|" "$RC|$ERR"
    fresh; L "$C" $1; same "...and lint $1 is silent again" "0||" "$RC|$OUT|$ERR"
  }
  fresh
  # whole-file checks
  LC_ALL=C awk 'BEGIN { for (i = 0; i < 60; i++) printf "- a curated line number %d that is long enough to add up to something over the whole page budget, one of sixty, and then some more\n", i }' >> "$IX"
  fires "" W01 "_INDEX.md over 8,000 B"
  mkdir -p "$C/.sumela"; printf 'wiki-page\t_INDEX.md\t8000\t20\t200\tyes\ta line budget\n' > "$C/.sumela/context-budgets.local.tsv"
  fires "" W02 "a page over the line budget a row pins"
  mkdir -p "$C/.sumela"; printf 'wiki-page\t*\t100\t-\t-\tyes\tsmall pages, any line\n' > "$C/.sumela/context-budgets.local.tsv"; long 2100 > "$C/$WIKI/topic.md"
  L "$C"; has "a local row for * sets the curated pages' budget" "$OUT" "W01 (info) $WIKI/topic.md: the page is"; hasnt "...and a max_line of - is no limit" "$OUT" "W03"
  fires "" W01 "a curated page over a local budget"
  long 260 | sed 's/^/- /' >> "$IX";                                               fires "" W03 "a line of _INDEX.md over 200 B"
  long 260 | sed 's/^/- /' >> "$IX";                                               fires --staged W03 "an added line of _INDEX.md over 200 B"
  long 2100 > "$C/$WIKI/topic.md";                                                 fires --staged W03 "an added line of a curated page over 2,000 B"
  mkdir -p "$C/docs/second-brain/artifacts/specs"; printf -- '- [x](../artifacts/specs/2026-01-02-x.md) - a spec\n' >> "$IX"; printf 'x\n' > "$C/docs/second-brain/artifacts/specs/2026-01-02-x.md"
  fires "" W04 "a per-artifact line of _INDEX.md"
  git -C "$C" checkout -q main; printf -- '- [x](../artifacts/specs/2026-01-02-x.md) - a spec\n' >> "$IX"
  fires --staged W04 "an added per-artifact line, on the base"
  printf '\n## Active Work (Per Developer)\n\n- **@alice**: the retry flow\n' >> "$AC";   fires "" W05 "a per-developer bullet under Active Work"
  after "$AC" "## Next" "- [x] the export";                                   fires "" W06 "a completed item"
  edit "$AC" 's/^date_updated: .*/date_updated: 2025-01-02/'; wf_commit "$C" old; base "$C"
  git -C "$C" checkout -q -b side; printf 's\n' > "$C/s.txt"; wf_commit "$C" side; git -C "$C" checkout -q feature/one; G "$C" merge -q --no-ff -m "Merge side" side; base "$C"
  L "$C"; has "W07 fires: current state not revised while merges landed" "$OUT" "W07 (info) $WIKI/active-project-context.md: last revised 2025-01-02; 1 merges into the base since"
  edit "$AC" "s/^date_updated: .*/date_updated: $TODAY/"; wf_commit "$C" "revised"; base "$C"; git -C "$C" branch -q -D side; git -C "$C" checkout -q main; git -C "$C" reset -q --hard origin/main; fresh
  L "$C"; same "...silent once revised" "" "$OUT"
  printf -- '- [[architecture-decisions]] - again\n' >> "$IX";                      fires "" W08 "a page listed twice"
  R9='| [[architecture-decisions]] | decision | a | b | again |'
  printf '%s\n' "$R9" >> "$SX";                                                     fires "" W09 "two rows for one page"
  printf '%s\n' "$R9" >> "$SX";                                                     fires --staged W09 "an added second row"
  printf '| [[session-summaries/2026-01-01-x]] | s | a | b | c |\n' >> "$SX";       fires --staged W09 "an added session-summary row"
  printf '| [[topic]] | concept | c |\n' >> "$SX";                                  fires --staged W09 "an added row with 3 cells"
  printf '\n## AD-01: one\n\n## AD-01: another\n' >> "$AD";                         fires "" W10 "one ID, two entries"
  printf '\n## AD-01: one\n\n## AD-1: another\n' >> "$AD";                          fires --staged W10 "a duplicate ID the change adds (AD-1 is AD-01)"
  printf 'x\n' > "$C/$WIKI/topic.md";                                               fires "" W11 "a page without an index line"
  printf -- '- [[gone-page]] - gone\n' >> "$IX";                                    fires "" W11 "an index line without its page"
  mkdir -p "$C/docs/second-brain/artifacts/reports"; printf 'x\n' > "$C/docs/second-brain/artifacts/reports/r.md"
  fires "" W11 "an artifacts folder the index does not name"
  mkdir -p "$C/docs/second-brain/artifacts/a (b[c+"; printf 'x\n' > "$C/docs/second-brain/artifacts/a (b[c+/r.md"; fires "" W11 "...one whose name is no regular expression"
  printf '\nSee [[nowhere]] and [the api](../../nowhere/api.md).\n' >> "$AD";        fires "" W12 "a broken wikilink and a broken relative link"
  printf '\n## 2026-01-02 fix | no brackets\n\n- x\n' >> "$LG";                      fires --staged W13 "an added header that does not parse"
  { printf '\n## [%s] code-commit | long\n\n' "$TODAY"; i=0; while [ $i -lt 20 ]; do printf -- '- a bullet of an entry that says far too much about one small change, again and again\n'; i=$((i + 1)); done; } >> "$LG"
  fires --staged W13 "an added entry over 1,500 B"
  edit "$LG" 's/^## \[....-..-..\] migration/## [2025-01-02] migration/';           fires "" W14 "no lint entry for 30 days"
  LC_ALL=C awk 'BEGIN { for (i = 0; i < 2700; i++) printf "a line of a page that nobody could read whole in one call, one of very many, %05d %05d\n", i, i }' > "$C/$WIKI/topic.md"; printf -- '- [[topic]] - big\n' >> "$IX"
  fires "" W01 "a curated page over 24,000 B"
  LC_ALL=C awk 'BEGIN { for (i = 0; i < 3200; i++) printf "a line of a page that nobody could read whole in one call, one of very many, %05d %05d\n", i, i }' > "$C/$WIKI/topic.md"; printf -- '- [[topic]] - big\n' >> "$IX"
  fires "" W15 "a page over 256 KiB"
  LC_ALL=C awk 'BEGIN { for (i = 1; i < 700; i++) printf "\n## AD-%03d: a decision\n\nA line of the register, one of many, and then a few words more.\n", i }' >> "$AD"
  fires "" W16 "a register over 48,000 B"
  printf -- '---\ntype: core\n---\n\n# Durum\n\n## Odak\n\n- x\n' > "$AC"; printf -- '\n[[active-project-context]] [[architecture-decisions]]\n' >> "$IX"
  fires "" W17 "current state without a heading the digest knows"
  # current state on a task branch
  after "$AC" "## Next" "- the export waits for feature/one";                 fires --staged W18 "the branch's name"
  after "$AC" "## Next" "- **@alice**: the retry flow";                       fires --staged W18 "a - @name bullet"
  after "$AC" "## Next" "- 2026-01-02: shipped the export";                   fires --staged W18 "a dated entry"
  after "$AC" "## Next" "- the export ~~is next~~ shipped";                   fires --staged W18 "a completed item"
  after "$AC" "## Next" "- [the design](../artifacts/specs/2026-01-02-x.md)"; fires --staged W18 "a link to one artifact"
  printf -- '- [x](../artifacts/specs/2026-01-02-x.md) - a spec\n' >> "$IX";         fires --staged W18 "a link to one artifact in _INDEX.md"
  LC_ALL=C awk 'BEGIN { for (i = 0; i < 12; i++) print "- one more line " i }' >> "$AC"; fires --staged W18 "12 lines of net growth"
  # records and focus files
  rec "$C/$TASKS/$KEYB.md" "$KEYB" dev-two;                                          fires --staged W20 "a record of another developer"
  mkdir -p "$C/$WIKI/_team/dev-one"; printf -- '---\ntype: team-member\ndeveloper_key: dev-one\nbranch: feature/one\n---\n\n## Focus\n- x\nupdated: %sT00:00:00Z\n' "$TODAY" > "$C/$WIKI/_team/dev-one/wrong-name.md"
  fires --staged W21 "a focus file whose name is not its branch's slug"
  mkdir -p "$C/$WIKI/_team/dev-one"; printf -- '---\ntype: team-member\ndeveloper_key: dev-two\nbranch: feature/one\n---\n\n## Focus\n- x\n' > "$C/$WIKI/_team/dev-one/a.md"
  fires "" W21 "a focus file whose developer_key is not its directory's"
  i=1; while [ $i -le 6 ]; do rec "$C/$TASKS/2026-01-0$i-t.md" "2026-01-0$i-t" dev-one; i=$((i + 1)); done; fires "" W21 "6 active tasks"
  LC_ALL=C awk -v d="$DOT" -v t="$TODAY" 'BEGIN { for (i = 1; i < 130; i++) printf "- N%d %s %s %s agent %s a note of the record that says a little about the work, and a little more\n", i + 1, d, t, d, d }' > "$WORK/notes"
  rec "$C/$TASKS/$KEY.md" "$KEY" dev-one; LC_ALL=C sed "/^## Continue Point/{
r $WORK/notes
N
}" "$C/$TASKS/$KEY.md" > /dev/null; { LC_ALL=C sed '/^## Continue Point/,$d' "$C/$TASKS/$KEY.md"; cat "$WORK/notes"; printf '\n'; LC_ALL=C sed -n '/^## Continue Point/,$p' "$C/$TASKS/$KEY.md"; } > "$WORK/rec.big"; cp "$WORK/rec.big" "$C/$TASKS/$KEY.md"
  cp "$C/$TASKS/$KEY.md" "$WORK/rec.big"
  fires --staged W22 "a record over 12,000 B"
  mkdir -p "$C/$TASKS"; cp "$WORK/rec.big" "$C/$TASKS/$KEY.md";                      fires "" W22 "a record over 12,000 B, whole"
  REC_CREATED=2025-01-02T00:00:00Z REC_DAY=2025-01-02 rec "$C/$TASKS/$KEY.md" "$KEY" dev-one; fires "" W23 "an active task not updated for 30 days"
  rec "$C/$TASKS/$KEY.md" "$KEY" dev-one "$(R R1 "skip the slow suite")";             fires --staged W24 "a new rule with a loosening word"
fi

# ---------------------------------------------------------------------------------------------
if run t_diff_scoped_only_added_lines; then
  D="$WORK/diff"; mk "$D"; IX="$D/$WIKI/_INDEX.md"; AC="$D/$WIKI/active-project-context.md"; SX="$D/$WIKI/_SEARCH_INDEX.md"; LG="$D/$WIKI/_LOG.md"
  # a legacy wiki on the base: every kind of line the checks know
  printf -- '- [x](../artifacts/specs/2026-01-02-x.md) - %s\n- [y](../artifacts/plans/2026-01-03-y.md) - a plan\n' "$(long 300)" >> "$IX"
  after "$AC" "## Next" "- **@alice**: the retry flow, see feature/one and [the design](../artifacts/specs/2026-01-02-x.md)"
  after "$AC" "## Next" "- **@bob**: done"
  after "$AC" "## Next" "- 2026-01-02: shipped the export"
  after "$AC" "## Next" "- [x] the export"
  printf '| [[architecture-decisions]] | decision | a | b | again |\n| [[topic]] | concept | c |\n' >> "$SX"
  printf '\n## no brackets\n\n- x\n' >> "$LG"
  wf_commit "$D" legacy; base "$D"; git -C "$D" checkout -q -b feature/one
  L "$D"; same "the legacy wiki has whole-file findings" 1 "$([ "$(lines "$OUT")" -gt 4 ] && echo 1)"
  L "$D" --branch; same "...and lint --branch says nothing of them" "0||" "$RC|$OUT|$ERR"
  edit "$AC" 's/^- \*\*@bob\*\*: done$/- **@bob**: done, in review/; s/^- 2026-01-02: shipped the export$/- 2026-01-02: shipped the export flow/; s/^- \[x\] the export$/- [x] the export flow/'
  edit "$IX" 's/ - a plan$/ - the plan/; s/xxxxxxxxxx$/yyyyyyyyyy/'; git -C "$D" add -A
  quiet "lines edited in place that already broke a check: nothing" "$D"
  git -C "$D" reset -q --hard
  # moved within the file
  l="$(grep '2026-01-03-y' "$IX")"; grep -v '2026-01-03-y' "$IX" > "$WORK/mv"; cp "$WORK/mv" "$IX"; after "$IX" "## Core Pages" "$l"; git -C "$D" add -A
  quiet "a legacy line moved within its file: nothing" "$D"
  git -C "$D" reset -q --hard
  after "$AC" "## Next" "- the next step"; grep -v '^- \*\*@bob' "$AC" > "$WORK/mv"; cp "$WORK/mv" "$AC"; after "$AC" "## Risks & Blockers" "- **@bob**: done"; git -C "$D" add -A
  quiet "a legacy bullet moved to another section: nothing" "$D"
  git -C "$D" reset -q --hard
  # the text of an old target moved to a new line together with an edit
  edit "$IX" 's/^- \[y\].*$/- done: [y](..\/artifacts\/plans\/2026-01-03-y.md) - shipped/'; git -C "$D" add -A
  quiet "a legacy line rewritten around the link it had: nothing" "$D"
  printf -- '- [z](../artifacts/specs/2026-01-04-z.md) - a new spec\n' >> "$IX"; git -C "$D" add -A
  L "$D" --staged; same "one new per-artifact line beside them: one finding" 1 "$(lines "$OUT")"
  has "...naming the line and the target" "$OUT" "W18 $WIKI/_INDEX.md:$(grep -n 2026-01-04-z "$IX" | cut -d: -f1): an added line links one artifact or session summary (2026-01-04-z.md) $MDASH fix: drop the line"
  # unstaged work is not the commit's
  git -C "$D" reset -q --hard; printf -- '- [z](../artifacts/specs/2026-01-04-z.md) - a new spec\n' >> "$IX"
  quiet "an unstaged line: nothing staged, nothing said" "$D"
  L "$D" --changed; has "...lint --changed sees it" "$OUT" "W18 $WIKI/_INDEX.md"
  printf 'x\n' > "$D/$WIKI/new-topic.md"; long 2100 >> "$D/$WIKI/new-topic.md"
  L "$D" --changed; has "...and an untracked page" "$OUT" "W03 $WIKI/new-topic.md:2: an added line is over 2000 B"
  # comments, fences and inline code are no lines of the page
  git -C "$D" reset -q --hard; git -C "$D" clean -qfd
  after "$AC" "## Next" "<!-- - **@carol**: an example, [x](../artifacts/specs/2026-02-02-c.md) -->"
  after "$AC" "## Next" "-->"; after "$AC" "## Next" "- **@erin**: inside a comment"; after "$AC" "## Next" "<!--"
  after "$AC" "## Next" 'Write `- [x]` or `~~done~~` never here.'
  printf '\n```\n- [q](../artifacts/specs/2026-02-03-q.md)\n```\n' >> "$IX"; git -C "$D" add -A
  quiet "an added comment, fence and code span: nothing" "$D"
  # what is not the branch's name, not a name, not a past date
  git -C "$D" reset -q --hard; git -C "$D" checkout -q -b payments
  after "$AC" "## Next" "- the payments page needs a retry"
  after "$AC" "## Next" "- @angular/core moves to the next major"
  after "$AC" "## Next" "- 2099-01-15 release freeze"
  after "$AC" "## Next" "- mail ops@example.com before the window"; git -C "$D" add -A
  quiet "prose that holds a one-word branch name, a scoped package, a future date, a mail address: nothing" "$D"
  after "$AC" "## Next" '- continues on `payments`'; git -C "$D" add -A
  L "$D" --staged; has "...the branch named as code: W18" "$OUT" "names this branch"
  # on the base: the branch detectors rest
  git -C "$D" reset -q --hard; git -C "$D" checkout -q main; after "$AC" "## Next" "- **@dave**: the audit"; git -C "$D" add -A
  quiet "current state edited on the base: no W18" "$D"
fi

# ---------------------------------------------------------------------------------------------
if run t_strict_new_only_exit1_only_on_new; then
  S="$WORK/strict"; mk "$S"; IX="$S/$WIKI/_INDEX.md"
  printf -- '- [x](../artifacts/specs/2026-01-02-x.md) - a spec\n' >> "$IX"; wf_commit "$S" legacy; base "$S"
  L "$S" --strict; same "--strict on a legacy page: exit 1" 1 "$RC"; has "...the finding printed" "$OUT" "W04 (info)"
  L "$S"; same "...without --strict: exit 0" 0 "$RC"
  L "$S" --strict --no-budget; same "...--strict --no-budget: exit 0 (W04 is a budget check)" 0 "$RC"
  git -C "$S" checkout -q -b feature/one
  L "$S" --strict --new-only; same "--strict --new-only on the same legacy page, nothing new: exit 0" "0||" "$RC|$OUT|$ERR"
  printf -- '- [z](../artifacts/specs/2026-01-04-z.md) - new\n' >> "$IX"
  L "$S" --strict --new-only; same "...a new per-artifact line in the working tree: exit 1" 1 "$RC"
  git -C "$S" add -A; L "$S" --staged --strict --new-only; same "...staged: exit 1" 1 "$RC"
  wf_commit "$S" new; L "$S" --strict --new-only; same "...committed on the branch: exit 1" 1 "$RC"
  L "$S" --staged --strict --new-only; same "...and nothing staged: exit 0" 0 "$RC"
  base "$S"; L "$S" --strict --new-only; same "...once the base holds it: exit 0" "0|" "$RC|$OUT"
  # what asks a person something is no defect an edit could clear
  rec "$S/$TASKS/$KEY.md" "$KEY" dev-one "$(R R1 "skip the slow suite")"; rec "$S/$TASKS/$KEYB.md" "$KEYB" dev-two
  L "$S" --strict --new-only; has "a W24 and a W20 are printed" "$OUT" "W24 "; has "...both" "$OUT" "W20 "; same "...and do not fail the ratchet" 0 "$RC"
  L "$S" --new-only; same "--new-only without --strict: usage" 2 "$RC"
fi

# ---------------------------------------------------------------------------------------------
# breaktool <dir>: a copy of the tool and what it reads, to break; sets BT (its sumela-wiki.sh)
breaktool() { rm -rf "$1"; mkdir -p "$1/.sumela" "$1/scripts/lib"; wf_install_tool "$1" || { echo "FAIL: copying the tool"; exit 1; }; BT="$1/.sumela/skills/using-second-brain/scripts/sumela-wiki.sh"; }
if run t_default_exit0_even_on_internal_error; then
  E="$WORK/err"; mk "$E"; git -C "$E" checkout -q -b feature/one
  printf -- '- [z](../artifacts/specs/2026-01-04-z.md) - new\n' >> "$E/$WIKI/_INDEX.md"; rec "$E/$TASKS/$KEY.md" "$KEY" dev-one "$(R R1 "never skip a test")"; git -C "$E" add -A
  bl() { OUT="$("$SH" "$BT" -C "$E" lint "$@" 2> "$WORK/run.err")"; RC=$?; ERR="$(cat "$WORK/run.err")"; how; }
  one() { same "$1: exit 0" 0 "$RC"; same "...one line on stderr" 1 "$(lines "$ERR")"; has "...that says it failed to run" "$ERR" "sumela-wiki: lint failed to run ("; }
  breaktool "$WORK/bt"; rm "$WORK/bt/scripts/lib/sumela-context-budgets.tsv"; bl --staged; one "no budgets table"
  bl --staged --strict; same "...with --strict: exit 1 (a gate that could not look does not pass)" 1 "$RC"
  breaktool "$WORK/bt"; rm "$WORK/bt/.sumela/skills/using-second-brain/scripts/lib/wiki-task.sh"; bl --staged; one "lib/wiki-task.sh missing"
  breaktool "$WORK/bt"; rm "$WORK/bt/.sumela/skills/using-second-brain/scripts/lib/wiki-task-merge.sh"; bl --staged; one "lib/wiki-task-merge.sh missing (the record checks)"
  has "...the page checks still print theirs" "$OUT" "W18 $WIKI/_INDEX.md"
  breaktool "$WORK/bt"; edit "$WORK/bt/.sumela/skills/using-second-brain/scripts/lib/wiki-lint.sh" 's/^_wl_diff_pages() {$/_wl_diff_pages() { : "$no_such_variable"/'; bl --staged
  one "an unset variable in the page checks"
  breaktool "$WORK/bt"; edit "$WORK/bt/.sumela/skills/using-second-brain/scripts/lib/wiki-lint.sh" 's/^_wl_print() {$/_wl_print() { exit 7/'; bl; one "a bare exit 7 in the output"
  mkdir -p "$WORK/nogit"; printf '#!/bin/sh\nexit 1\n' > "$WORK/nogit/awk"; chmod +x "$WORK/nogit/awk"
  OUT="$(PATH="$WORK/nogit:$PATH" "$SH" "$TOOL" -C "$E" lint --staged 2> "$WORK/run.err")"; RC=$?; ERR="$(cat "$WORK/run.err")"; same "an awk that fails: exit 0" 0 "$RC"; has "...said" "$ERR" "lint failed to run"
  printf '#!/bin/sh\necho "fatal: git is broken" >&2\nexit 128\n' > "$WORK/nogit/git"; chmod +x "$WORK/nogit/git"; rm "$WORK/nogit/awk"
  OUT="$(PATH="$WORK/nogit:$PATH" "$SH" "$TOOL" -C "$E" lint --staged 2> "$WORK/run.err")"; RC=$?; same "a git that fails: exit 0, no finding" "0|" "$RC|$OUT"
  L "$E" --merges no-such-rev..HEAD; one "--merges of a range git does not know"
  mkdir -p "$WORK/plain/.sumela" "$WORK/plain/$WIKI"; L "$WORK/plain" --staged; same "outside git: exit 0, nothing" "0||" "$RC|$OUT|$ERR"
  render "$WORK/plain"; L "$WORK/plain"; same "...the whole-file checks need no git" "0||" "$RC|$OUT|$ERR"
fi

# ---------------------------------------------------------------------------------------------
# mkinst <dir>: mk, with validate-structure.sh, the hooks and the tool installed, committed
mkinst() {
  mk "$1"; cp -R "$REPO_ROOT/.sumela/git-hooks" "$1/.sumela/"; mkdir -p "$1/scripts"; cp "$REPO_ROOT/scripts/validate-structure.sh" "$1/scripts/"; wf_install_tool "$1"
  wf_commit "$1" "chore: install"; base "$1"
}
# mkfull <dir>: a full install, the real hooks on, nothing committed. From git's file list where there
# is one, else (a git-archive copy of the repository) the files as they are.
mkfull() {
  local d="$1" f
  mkdir -p "$d/docs/second-brain" "$d/scripts"
  if git -C "$REPO_ROOT" ls-files --error-unmatch -- .sumela/git-hooks/pre-commit > /dev/null 2>&1; then
    git -C "$REPO_ROOT" ls-files -z -- .sumela scripts docs/second-brain/template | ( cd "$REPO_ROOT" && tar --null -T - -cf - 2> /dev/null ) | tar -xf - -C "$d"
  else cp -R "$REPO_ROOT/.sumela" "$d/"; cp -R "$REPO_ROOT/scripts/." "$d/scripts/"; cp -R "$REPO_ROOT/docs/second-brain/template" "$d/docs/second-brain/"; fi
  # what is not committed yet here
  cp -R "$TOOL_DIR/." "$d/.sumela/skills/using-second-brain/scripts/"; cp -R "$REPO_ROOT/.sumela/git-hooks/." "$d/.sumela/git-hooks/"; cp "$REPO_ROOT/scripts/validate-structure.sh" "$d/scripts/"
  printf 'agents\n' > "$d/AGENTS.md"; cp "$d/.sumela/RULE_REGISTRY.md.template" "$d/.sumela/RULE_REGISTRY.md"; edit "$d/.sumela/RULE_REGISTRY.md" 's/{{[a-z_]*}}/x/g; /<path>/d'
  git init -q -b main "$d"; git -C "$d" config core.hooksPath .sumela/git-hooks; git -C "$d" config sumela.devKey dev-one; git -C "$d" config commit.gpgsign false; render "$d"
  same "the full install has the hook" 1 "$([ -x "$d/.sumela/git-hooks/pre-commit" ] && echo 1)"
  SUMELA_DISABLE_MEMORY_SYNC=1 SUMELA_DISABLE_GRAPH_SYNC=1 SUMELA_DISABLE_WIKI_SYNC=1 SUMELA_DISABLE_CODE_SYNC=1 SUMELA_DISABLE_UPDATE_CHECK=1; export SUMELA_DISABLE_MEMORY_SYNC SUMELA_DISABLE_GRAPH_SYNC SUMELA_DISABLE_WIKI_SYNC SUMELA_DISABLE_CODE_SYNC SUMELA_DISABLE_UPDATE_CHECK
}
if run t_validate_structure_never_blocks_on_lint_crash; then
  V="$WORK/val"; mkinst "$V"; git -C "$V" checkout -q -b feature/one
  WT="$V/.sumela/skills/using-second-brain/scripts/sumela-wiki.sh"
  val() { ( cd "$V" && "$SH" scripts/validate-structure.sh ) > "$WORK/val.out" 2>&1; RC=$?; OUT="$(cat "$WORK/val.out")"; }
  cp "$WT" "$WORK/wt.keep"
  # this fixture lacks most of an install, so the script fails on its own: that status is what must not move
  mv "$WT" "$WORK/wt.gone"; val; base_rc=$RC; base_out="$OUT"; hasnt "no tool: no wiki line" "$OUT" "[WARN] W"; hasnt "...and no lint line" "$OUT" "lint"
  cp "$WORK/wt.keep" "$WT"; val; same "the tool, nothing staged: the same status" "$base_rc" "$RC"; same "...and the same output" "$base_out" "$OUT"
  for stub in 'exit 7' 'echo boom; exit 7' 'echo "x: line 3: Y: unbound variable" >&2; exit 127' 'kill -9 $$' 'if then'; do
    printf '%s\n' "$stub" > "$WT"; val
    same "a tool that does '$stub': the status is unchanged" "$base_rc" "$RC"; has "...one warning says so" "$OUT" "[WARN] sumela-wiki: lint failed to run (ignored)"
    has "...and the checks after it still run" "$OUT" "$(printf '%s' "$base_out" | tail -1)"
  done
  printf 'cat; echo "read: $?"\n' > "$WT"; ( cd "$V" && printf 'typed\n' | "$SH" scripts/validate-structure.sh ) > "$WORK/val.out" 2>&1; same "a tool that reads stdin does not hang or change the status" "$base_rc" "$?"
  cp "$WORK/wt.keep" "$WT"
  printf -- '- [z](../artifacts/specs/2026-01-04-z.md) - new\n' >> "$V/$WIKI/_INDEX.md"; rec "$V/$TASKS/$KEY.md" "$KEY" dev-one "$(R R1 "skip the slow suite")"; git -C "$V" add -A
  val; same "findings: the status is unchanged" "$base_rc" "$RC"; has "...they are warnings" "$OUT" "[WARN] W18 $WIKI/_INDEX.md"; has "...each one" "$OUT" "[WARN] W24 $TASKS/$KEY.md: new rule R1"
  OUT="$( cd "$V" && SUMELA_DISABLE_BUDGET_WARN=1 "$SH" scripts/validate-structure.sh 2>&1 )"; same "SUMELA_DISABLE_BUDGET_WARN=1: the status is unchanged" "$base_rc" "$?"; has "...W24 still warns" "$OUT" "[WARN] W24"
  # through the real hook: a full install, so the hook passes, and the commit lands whatever lint does
  F="$WORK/full"; mkfull "$F"
  G "$F" add -A; G "$F" commit -q -m init > "$WORK/hook.out" 2>&1; same "a fresh install commits through the real hook" 0 "$?"
  has "...which ran" "$(cat "$WORK/hook.out")" "sumela: validating structure"
  hasnt "...without one wiki warning" "$(cat "$WORK/hook.out")" "WARN] W"; hasnt "...or a lint failure" "$(cat "$WORK/hook.out")" "lint failed"
  rec "$F/$TASKS/$KEY.md" "$KEY" dev-one "$(R R1 "skip the slow suite")"; G "$F" add -A; G "$F" commit -q -m "record" > "$WORK/hook.out" 2>&1
  same "a commit with a finding lands" "0|record" "$?|$(git -C "$F" log -1 --format=%s)"; has "...and prints it" "$(cat "$WORK/hook.out")" "[WARN] W24 $TASKS/$KEY.md"
  printf 'exit 7\n' > "$F/.sumela/skills/using-second-brain/scripts/sumela-wiki.sh"; edit "$F/$TASKS/$KEY.md" '/^- R1 /d'; G "$F" add -A; G "$F" commit -q -m "broken tool" > "$WORK/hook.out" 2>&1
  same "a commit whose lint crashes lands" "0|broken tool" "$?|$(git -C "$F" log -1 --format=%s)"; has "...and says so" "$(cat "$WORK/hook.out")" "lint failed to run (ignored)"
fi

# ---------------------------------------------------------------------------------------------
if run t_budget_switch_silences_budget_only_keeps_w20_w22_w24; then
  B="$WORK/bud"; mk "$B"; IX="$B/$WIKI/_INDEX.md"
  rec "$B/$TASKS/$KEY.md" "$KEY" dev-one "$(R R1 "keep the API")"; rec "$B/$TASKS/$KEYB.md" "$KEYB" dev-two "$(R R1 "keep the API")"; wf_commit "$B" records; base "$B"
  { long 260 | sed 's/^/- /'; printf -- '- [x](../artifacts/specs/2026-01-02-x.md) - a spec\n'; } >> "$IX"
  LC_ALL=C awk -v d="$DOT" -v t="$TODAY" 'BEGIN { for (i = 2; i < 16; i++) printf "- R%d %s %s %s user %s a rule in force that takes more room than it should, one of a good many, and then it goes on and on, for no good reason at all that anyone could name\n", i, d, t, d, d }' > "$WORK/rules"
  { LC_ALL=C sed '/^- R1 /,$d' "$B/$TASKS/$KEY.md"; cat "$WORK/rules"; R R20 "skip the slow suite"; printf '\n'; LC_ALL=C sed '1,/^- R1 /d' "$B/$TASKS/$KEY.md"; } > "$WORK/r.new"; cp "$WORK/r.new" "$B/$TASKS/$KEY.md"
  edit "$B/$TASKS/$KEYB.md" 's/the next step/another step/'; git -C "$B" add -A
  L "$B" --staged; for c in "W22 $TASKS/$KEY.md: the record lost R1:" "W22 $TASKS/$KEY.md: its rules in force are" "W20 $TASKS/$KEYB.md" "W24 $TASKS/$KEY.md: new rule R20" "W03 " "W04 "; do has "without the switch: $c" "$OUT" "$c"; done
  L "$B" --staged --no-budget
  for c in "W22 $TASKS/$KEY.md: the record lost R1:" "W20 $TASKS/$KEYB.md" "W24 $TASKS/$KEY.md: new rule R20"; do has "--no-budget keeps: $c" "$OUT" "$c"; done
  for c in "W03 " "W04 " "its rules in force are"; do hasnt "--no-budget drops: $c" "$OUT" "$c"; done
  wf_commit "$B" "over the budget"; edit "$B/$TASKS/$KEY.md" "s/^- R20 \(.*\)\$/- ~~R20 \1~~ $MDASH lifted $TODAY: no/"; git -C "$B" add -A; quiet "a record that was over its budgets and shrinks: nothing" "$B"
  L "$B" --no-budget; hasnt "lint --no-budget drops the whole-file budget checks" "$OUT" "W04"
fi

# ---------------------------------------------------------------------------------------------
if run t_w20_foreign_record_edit; then
  O="$WORK/w20"; mk "$O"
  rec "$O/$TASKS/$KEY.md" "$KEY" dev-one; rec "$O/$TASKS/$KEYB.md" "$KEYB" dev-two; mkdir -p "$O/$WIKI/_team/dev-two"
  printf -- '---\ntype: team-member\ndeveloper_key: dev-two\nbranch: feature/two\n---\n\n## Focus\n- x\nupdated: %sT00:00:00Z\n' "$TODAY" > "$O/$WIKI/_team/dev-two/feature-two-00000000.md"
  wf_commit "$O" records; base "$O"; git -C "$O" checkout -q -b feature/one
  edit "$O/$TASKS/$KEYB.md" 's/the next step/another step/'; git -C "$O" add -A; L "$O" --staged
  same "an edit of dev-two's record by dev-one: one finding" 1 "$(lines "$OUT")"
  has "...W20 names the record, the owner and when it is expected" "$OUT" "W20 $TASKS/$KEYB.md: this change edits a record that belongs to dev-two (expected after task merge --from or --repair)"
  has "...and says to tell the owner, and when to take the task over" "$OUT" "fix: tell its owner; only if the user asks you to take the task over: task set --task $KEYB --owner dev-one"
  git -C "$O" reset -q --hard; edit "$O/$TASKS/$KEY.md" 's/the next step/another step/'; git -C "$O" add -A; quiet "an edit of my own record: nothing" "$O"
  git -C "$O" reset -q --hard; edit "$O/$WIKI/_team/dev-two/feature-two-00000000.md" 's/^- x$/- y/'; git -C "$O" add -A; L "$O" --staged
  has "an edit of dev-two's focus file: W20" "$OUT" "W20 $WIKI/_team/dev-two/feature-two-00000000.md: this change edits a focus file that belongs to dev-two"; same "...and nothing else" 1 "$(lines "$OUT")"
  git -C "$O" rm -q --cached "$WIKI/_team/dev-two/feature-two-00000000.md"; L "$O" --staged; has "...its deletion too" "$OUT" "W20 $WIKI/_team/dev-two/feature-two-00000000.md"
  git -C "$O" reset -q --hard; mkdir -p "$O/$WIKI/_team/dev-one"; printf -- '---\ntype: team-member\ndeveloper_key: dev-two\nbranch: x\n---\n' > "$O/$WIKI/_team/dev-one/x.md"; git -C "$O" add -A; L "$O" --staged
  has "a file in my directory with another developer_key: W20, mine to correct" "$OUT" "W20 $WIKI/_team/dev-one/x.md: this change writes a focus file for dev-two into your directory $MDASH fix: set its developer_key line to dev-one"
fi

if run t_w20_skipped_during_merge; then             # and during a rebase or cherry-pick, where W22 stays [F2]
  O="$WORK/w20m"; mk "$O"; rec "$O/$TASKS/$KEYB.md" "$KEYB" dev-two "$(R R1 "keep the API")"; printf 'a\n' > "$O/a.txt"; wf_commit "$O" records; base "$O"
  git -C "$O" checkout -q -b theirs; edit "$O/$TASKS/$KEYB.md" "/^- R1 /d; s/the next step/their step/"; printf 'theirs\n' > "$O/a.txt"; wf_commit "$O" theirs
  git -C "$O" checkout -q main; git -C "$O" checkout -q -b feature/one; printf 'mine\n' > "$O/a.txt"; wf_commit "$O" mine
  G "$O" merge -q theirs > /dev/null 2>&1; printf 'both\n' > "$O/a.txt"; git -C "$O" add -A; same "a merge is in progress" 0 "$(git -C "$O" rev-parse -q --verify MERGE_HEAD > /dev/null; echo $?)"
  quiet "...another developer's record in it, a line lost by them: nothing" "$O"
  G "$O" merge --abort; G "$O" cherry-pick theirs > /dev/null 2>&1; printf 'both\n' > "$O/a.txt"; git -C "$O" add -A; same "a cherry-pick is in progress" 0 "$(git -C "$O" rev-parse -q --verify CHERRY_PICK_HEAD > /dev/null; echo $?)"
  L "$O" --staged; same "...the line lost is said, whose record it is is not" "1|W22 $TASKS/$KEYB.md: the record lost R1:" "$(lines "$OUT")|$(printf '%s' "$OUT" | sed 's/: an entry.*/:/')"
  L "$O" --changed; has "...lint --changed says what it checked" "$ERR" "a rebase or cherry-pick is in progress; only W10 and W22 are checked"
  G "$O" cherry-pick --abort; git -C "$O" checkout -q theirs; G "$O" rebase feature/one > /dev/null 2>&1; printf 'both\n' > "$O/a.txt"; git -C "$O" add -A; same "a rebase is in progress" 1 "$([ -d "$O/.git/rebase-merge" ] || [ -d "$O/.git/rebase-apply" ]; [ $? -eq 0 ] && echo 1)"
  L "$O" --staged; same "...the same" "1|W22 $TASKS/$KEYB.md: the record lost R1:" "$(lines "$OUT")|$(printf '%s' "$OUT" | sed 's/: an entry.*/:/')"
  G "$O" rebase --abort; git -C "$O" checkout -q feature/one; git -C "$O" checkout -q theirs -- "$TASKS/$KEYB.md"; L "$O" --staged
  has "the same edit outside any of them: W20" "$OUT" "W20 $TASKS/$KEYB.md"; has "...and the lost line" "$OUT" "W22 $TASKS/$KEYB.md: the record lost R1:"
fi

if run t_w20_handover_exempt; then
  O="$WORK/w20h"; mk "$O"; git -C "$O" checkout -q -b feature/one
  T "$O" new "Hand me over" --key "$KEY"; same "a record of mine" 0 "$RC"; wf_commit "$O" record
  T "$O" set --task "$KEY" --owner dev-two; same "task set --owner dev-two" 0 "$RC"; git -C "$O" add -A; quiet "I hand my record over: nothing" "$O"; wf_commit "$O" handover
  T "$O" note --task "$KEY" "one more note"; git -C "$O" add -A; L "$O" --staged; has "...my next edit of it is an edit of dev-two's record" "$OUT" "W20 $TASKS/$KEY.md: this change edits a record that belongs to dev-two"
  T "$O" set --task "$KEY" --owner dev-one; git -C "$O" add -A; quiet "...taking it back is a handover too" "$O"
fi

if run t_w20_without_a_dev_key; then
  O="$WORK/w20k"; mk "$O"; rec "$O/$TASKS/$KEYB.md" "$KEYB" dev-two "$(R R1 "keep the API")"; wf_commit "$O" records; base "$O"; git -C "$O" config --unset sumela.devKey
  edit "$O/$TASKS/$KEYB.md" 's/the next step/another step/'; git -C "$O" add -A; quiet "no developer key: nothing on the commit" "$O"
  L "$O" --summary; same "...the summary says it" "0|lint: clean; W20 off: no dev key" "$RC|$OUT"; L "$O"; same "...the findings do not" "" "$OUT"
  edit "$O/$TASKS/$KEYB.md" '/^- R1 /d'; git -C "$O" add -A; L "$O" --staged; has "...a lost line is still found" "$OUT" "W22 $TASKS/$KEYB.md: the record lost R1:"
fi

if run t_w20_branch_mode_my_edits_only; then
  O="$WORK/w20b"; mk "$O"; rec "$O/$TASKS/$KEYB.md" "$KEYB" dev-two; wf_commit "$O" records; base "$O"; git -C "$O" checkout -q -b feature/pair
  git -C "$O" config user.email me@example.com
  edit "$O/$TASKS/$KEYB.md" 's/the next step/another step/'; wf_commit "$O" "by the fixture's other developer"
  L "$O" --branch; same "--branch: the owner's own commit on a shared branch is no finding" "0||" "$RC|$OUT|$ERR"
  git -C "$O" checkout -q main; git -C "$O" checkout -q -b feature/two; edit "$O/$TASKS/$KEYB.md" 's/the next step/my step/'; git -C "$O" add -A; GIT_AUTHOR_DATE="" git -C "$O" commit -q -m "mine"
  L "$O" --branch; has "...my commit is" "$OUT" "W20 $TASKS/$KEYB.md"
  git -C "$O" checkout -q feature/pair; edit "$O/$TASKS/$KEYB.md" 's/another step/a third step/'; L "$O" --branch; has "...and so is my working tree" "$OUT" "W20 $TASKS/$KEYB.md"
fi

# ---------------------------------------------------------------------------------------------
if run t_w22_deleted_rule_line; then
  W="$WORK/w22"; mk "$W"; F="$W/$TASKS/$KEY.md"
  rec "$F" "$KEY" dev-one "$(R R1 "keep the public API stable")" "$(R R2 "no new dependency")" "- ~~R3 $DOT $TODAY $DOT user $DOT one parser only~~ $MDASH lifted $TODAY: two are fine"; wf_commit "$W" record; base "$W"
  edit "$F" '/^- R1 /d'; git -C "$W" add -A; L "$W" --staged
  same "a deleted rule line: one finding" 1 "$(lines "$OUT")"
  H="$(git -C "$W" rev-parse HEAD | cut -c1-12)"
  has "...names the ID, where the text is, and the strike only for the case that the user dropped the rule" "$OUT" "W22 $TASKS/$KEY.md: the record lost R1: an entry is struck through, never deleted $MDASH fix: put the line back (git show $H:$TASKS/$KEY.md). Only if the user dropped it: task lift R1 --task $KEY \"<why>\""
  hasnt "...and never the rule's text" "$OUT" "public API"
  git -C "$W" checkout -q HEAD -- "$F"; edit "$F" '/^- D1 /d; /^- Q1 /d; /^- N1 /d; /^- ~~R3 /d'; git -C "$W" add -A; L "$W" --staged
  has "a decision, a question, a note and a struck rule: all named" "$OUT" "the record lost R3, D1, Q1, N1:"; same "...in one line" 1 "$(lines "$OUT")"
  git -C "$W" checkout -q HEAD -- "$F"; edit "$F" 's/^- R1 \(.*\)$/- ~~R1 \1~~ '"$MDASH"' lifted '"$TODAY"': done/'; git -C "$W" add -A; quiet "the same rule struck through: nothing" "$W"
  git -C "$W" checkout -q HEAD -- "$F"; edit "$F" 's/$/'"$(printf '\r')"'/'; git -C "$W" add -A; quiet "the record rewritten with CRLF line ends: nothing" "$W"
  git -C "$W" checkout -q HEAD -- "$F"; { LC_ALL=C sed '/^- R[12] /d' "$F" | LC_ALL=C awk -v a="$(grep '^- R2 ' "$F")" -v b="$(grep '^- R1 ' "$F")" '{ print } $0 == "## Task Ground Rules" { print a; print b }'; } > "$WORK/ro"; cp "$WORK/ro" "$F"; git -C "$W" add -A; quiet "the rules in another order: nothing" "$W"
fi

if run t_w22_hand_edits; then
  W="$WORK/w22h"; mk "$W"; F="$W/$TASKS/$KEY.md"
  rec "$F" "$KEY" dev-one "$(R R1 "keep the public API stable")" "- ~~R3 $DOT $TODAY $DOT user $DOT one parser only~~ $MDASH lifted $TODAY: two are fine"; wf_commit "$W" record; base "$W"
  h() { git -C "$W" add -A; L "$W" --staged; has "$1" "$OUT" "$2"; same "...one finding" 1 "$(lines "$OUT")"; git -C "$W" reset -q --hard; git -C "$W" clean -qfd; }
  edit "$F" 's/public API stable/public API stable for a year/';                 h "a rule rewritten in place" "W22 $TASKS/$KEY.md: the text of R1 was rewritten in place"
  edit "$F" 's/^- ~~R3 \(.*\)~~ .*$/- R3 \1/';                                   h "a strike taken off" "W22 $TASKS/$KEY.md: the strike of R3 is gone"
  edit "$F" "s/^\(- R1 $DOT [^ ]* $DOT\) user/\1 agent/";                        h "the user's confirmation taken off" "W22 $TASKS/$KEY.md: the user's confirmation of R1 is gone"
  after "$F" "$(grep '^- R1 ' "$F")" "$(R R1 "another rule under the same ID")"; h "an ID twice" "W22 $TASKS/$KEY.md: the record holds R1 more than once $MDASH fix: task merge --repair $KEY"
  after "$F" "$(grep '^- R1 ' "$F")" "$(R R7 "keep the public API stable")";     h "one entry in force under two IDs" "W22 $TASKS/$KEY.md: the record holds one entry as R1 and R7"
  edit "$F" "s/^- ~~R3 .*$/- ~~R3~~ $ARROW archive\/tasks\/$KEY-1.md/";          h "a stub whose archive is nowhere" "W22 $TASKS/$KEY.md: R3 became a stub, but this change does not hold $KEY-1.md $MDASH fix: that archive is not here, so put the line back (git show "
  mkdir -p "$W/$WIKI/archive/tasks"; printf 'archive/\n' > "$W/.git/info/exclude"; printf '## Task Ground Rules\n%s\n' "$(grep '^- ~~R3 ' "$F")" > "$W/$WIKI/archive/tasks/$KEY-1.md"
  edit "$F" "s/^- ~~R3 .*$/- ~~R3~~ $ARROW archive\/tasks\/$KEY-1.md/";          h "a stub whose archive is not in the commit" "W22 $TASKS/$KEY.md: R3 became a stub, but this change does not hold $KEY-1.md $MDASH fix: add the archive to the commit: git add -- $WIKI/archive/tasks/$KEY-1.md"
  rm -rf "$W/$WIKI/archive"; : > "$W/.git/info/exclude"
  rm "$F";                                                                        h "the record deleted" "W22 $TASKS/$KEY.md: the record is deleted, 5 entries with it $MDASH fix: git restore --source=$(git -C "$W" rev-parse HEAD | cut -c1-12) --staged --worktree -- $TASKS/$KEY.md; a finished task is closed (task close $KEY), never deleted"
  # git rm --cached: the file stands, with an edit no commit holds; the fix leaves it alone
  after "$F" "$(grep '^- R1 ' "$F")" "$(R R9 "not committed yet")"; cp "$F" "$WORK/kept"; git -C "$W" rm -q --cached "$TASKS/$KEY.md"; L "$W" --staged
  has "taken out of the index alone: the fix restores the index alone" "$OUT" "fix: git restore --source=$(git -C "$W" rev-parse HEAD | cut -c1-12) --staged -- $TASKS/$KEY.md;"
  ( cd "$W" && eval "$(printf '%s' "$OUT" | sed -n 's/^.*fix: \(git restore [^;]*\);.*$/\1/p')" ); same "...run as printed, the uncommitted edit stands" 0 "$(cmp -s "$F" "$WORK/kept"; echo $?)"; L "$W" --staged; same "...and the finding goes" "" "$OUT"
  git -C "$W" checkout -q HEAD -- "$F"
  git -C "$W" mv "$TASKS/$KEY.md" "$TASKS/$KEYB.md"; edit "$W/$TASKS/$KEYB.md" "s/^task: .*/task: $KEYB/"; git -C "$W" add -A; quiet "the record renamed, every entry with it: nothing" "$W"
  edit "$W/$TASKS/$KEYB.md" '/^- R1 /d'; git -C "$W" add -A; L "$W" --staged; has "...renamed and a line lost" "$OUT" "the record lost R1:"
fi

if run t_tool_writes_are_silent; then
  W="$WORK/tool"; mk "$W"; git -C "$W" checkout -q -b feature/one
  # step <what> [<task args>...]: the write, staged as the memory commit stages it, silent; committed
  step() { local w="$1"; shift; T "$W" "$@"; [ "$RC" -eq 0 ] || bad "task $* (exit $RC: $ERR)"; git -C "$W" add -A; quiet "$w: nothing" "$W"; wf_commit "$W" "$w"; }
  step "task new" new "Alpha" --key "$KEY"
  step "rule" rule --task "$KEY" "keep the public API stable"; step "an agent's rule" rule --task "$KEY" --by agent "one parser for both"; step "confirm" confirm --task "$KEY" R2
  step "decide" decide --task "$KEY" "one fold table"; step "a second decision" decide --task "$KEY" "two fold tables"; step "supersede" supersede --task "$KEY" D1 --by D2 "simpler"
  step "home" home --task "$KEY" D2 "AD candidate (deferred)"; step "home moved back" home --task "$KEY" D2 "AD declined ($TODAY)"
  step "question" question --task "$KEY" "which cap"; step "resolve" resolve --task "$KEY" Q1 "8,000 B"; step "note" note --task "$KEY" "the cache is warm"; step "prune" prune --task "$KEY" N1 "cold again"
  step "lift" lift --task "$KEY" R1 "v2 breaks it"; step "a rule reinstated the day it was lifted" rule --task "$KEY" --reinstate --by user "keep the public API stable"
  step "continue" continue --task "$KEY" "write the tests"; step "session" session --task "$KEY" "$WIKI/session-summaries/2026-01-05-x.md"
  step "set" set --task "$KEY" --spec docs/second-brain/artifacts/specs/2026-01-05-alpha.md
  "$SH" "$TOOL" -C "$W" team focus "the alpha work" > /dev/null 2>&1; same "team focus wrote a file" 1 "$(ls "$W/$WIKI/_team/dev-one" 2>/dev/null | wc -l | tr -d ' ')"; git -C "$W" add -A; quiet "team focus: nothing" "$W"; wf_commit "$W" focus
  # compact: the strikes made older, so that they move
  OLD="$(date -u -d '-20 days' +%Y-%m-%d 2>/dev/null || date -u -v-20d +%Y-%m-%d)"; edit "$W/$TASKS/$KEY.md" "s/lifted $TODAY/lifted $OLD/; s/resolved $TODAY/resolved $OLD/; s/pruned $TODAY/pruned $OLD/; s/superseded by D2 ($TODAY)/superseded by D2 ($OLD)/"; wf_commit "$W" older
  step "compact, record and archive in one commit" compact "$KEY"; same "...it made stubs" 4 "$(grep -c "^- ~~[RDQN][0-9]*~~ $ARROW" "$W/$TASKS/$KEY.md")"
  step "a write on a compacted record" rule --task "$KEY" "a third rule"
  L "$W" --branch; same "the whole branch: nothing" "0||" "$RC|$OUT|$ERR"
  # another branch takes the same IDs; --from renumbers here
  git -C "$W" checkout -q -b feature/two; T "$W" rule --task "$KEY" "a rule of branch two"; wf_commit "$W" two
  git -C "$W" checkout -q feature/one; LC_ALL=C sed "s/^- R\([0-9]*\) $DOT $TODAY $DOT user $DOT a third rule$/&/" "$W/$TASKS/$KEY.md" > /dev/null
  N="$(grep -c "^- R" "$W/$TASKS/$KEY.md")"; after "$W/$TASKS/$KEY.md" "$(grep "a third rule$" "$W/$TASKS/$KEY.md")" "$(R "$(git -C "$W" show "feature/two:$TASKS/$KEY.md" | sed -n "s/^- \(R[0-9]*\) .*a rule of branch two$/\1/p")" "a rule of branch one")"; wf_commit "$W" "one, the same ID"
  step "task merge --from, an ID renumbered" merge --task "$KEY" --from feature/two; has "...it renumbered" "$(cat "$W/$TASKS/$KEY.md")" "(renumbered from R"
  step "close" close "$KEY"; step "a write that reopens it" note --task "$KEY" "one more"
fi

if run t_w20_after_task_merge_from; then
  W="$WORK/from"; mk "$W"; rec "$W/$TASKS/$KEYB.md" "$KEYB" dev-two; wf_commit "$W" record; base "$W"
  git -C "$W" checkout -q -b feature/two; after "$W/$TASKS/$KEYB.md" "## Task Ground Rules" "$(R R1 "a rule of dev-two")"; wf_commit "$W" two; git -C "$W" checkout -q main; git -C "$W" checkout -q -b feature/one
  T "$W" merge --task "$KEYB" --from feature/two; same "task merge --from into a copy of dev-two's record" 0 "$RC"; git -C "$W" add -A; L "$W" --staged
  same "...one finding" 1 "$(lines "$OUT")"; has "...W20: expected here, and the owner should know" "$OUT" "W20 $TASKS/$KEYB.md: this change edits a record that belongs to dev-two (expected after task merge --from or --repair) $MDASH fix: tell its owner; only if"
fi

if run t_w22_merge_commit_loss; then
  W="$WORK/mloss"; mk "$W"; F="$W/$TASKS/$KEY.md"; rec "$F" "$KEY" dev-one "$(R R1 "keep the API")"; wf_commit "$W" record; base "$W"
  git -C "$W" checkout -q -b feature/one; after "$F" "$(grep '^- R1 ' "$F")" "$(R R2 "a rule of one")"; wf_commit "$W" one
  git -C "$W" checkout -q main; git -C "$W" checkout -q -b feature/two; after "$F" "$(grep '^- R1 ' "$F")" "$(R R3 "a rule of two")"; wf_commit "$W" two
  G "$W" merge -q feature/one > /dev/null 2>&1; edit "$F" '/^<<<<<<</d; /^=======$/d; /^>>>>>>>/d; /^- R2 /d'; git -C "$W" add -A; G "$W" commit -q -m "Merge feature/one"
  L "$W" --merges HEAD~1..HEAD; same "a merge resolved without R2: exit 0, one finding" "0|1" "$RC|$(lines "$OUT")"
  has "...W22 names it, the merge and the fixer" "$OUT" "W22 $TASKS/$KEY.md: a merge left it wrong: lost R2 in $(git -C "$W" rev-parse --short HEAD) $MDASH fix: task merge --repair $KEY, then commit the record"
  L "$W" --merges HEAD~1..HEAD --summary; same "...--summary" "lint --merges: 1 finding (W22 1)" "$OUT"
  T "$W" merge --repair "$KEY"; same "the fixer" 0 "$RC"; L "$W" --merges HEAD~1..HEAD; same "...repairs it: nothing" "0|" "$RC|$OUT"; git -C "$W" add -A; quiet "...and its own commit is silent" "$W"
fi

# ---------------------------------------------------------------------------------------------
if run t_w24_loosening_words; then
  W="$WORK/w24"; mk "$W"; F="$W/$TASKS/$KEY.md"; rec "$F" "$KEY" dev-one "$(R R1 "skip the old suite")"; wf_commit "$W" record; base "$W"
  try() {  # try <rule text> <word, or ""> [<by>]
    after "$F" "$(grep '^- R1 ' "$F")" "$(R R2 "$1" "$TODAY" "${3:-user}")"; git -C "$W" add -A; L "$W" --staged
    if [ -n "$2" ]; then has "'$1': W24" "$OUT" "W24 $TASKS/$KEY.md: new rule R2 holds a loosening word (\"$2\") $MDASH fix: unless the user already confirmed it, ask now, and act on it only after that; if the user drops it: task lift R2 --task $KEY \"<why>\""; else same "'$1': nothing" "" "$OUT"; fi
    git -C "$W" checkout -q HEAD -- "$F"
  }
  try "skip the slow suite" skip; try "Disable the linter for generated code" disable; try "no tests for the prototype" "no test"; try "merge without review when CI is green" "without review"; try "commit with --no-verify on this branch" "--no-verify"
  try "an agent's rule: skip the e2e run" skip agent
  # silent: a negation right before the word, or in the clause for "without ..."; "no test may ..."
  for x in "never skip a test" "Do not disable the linter" "the gate must not be disabled" "Tests must never be disabled" "don't ever skip the audit" "do not ever skip e2e" "It is forbidden to skip tests" \
           "never merge a change of the schema without review" "It is prohibited to merge anything without review" "never ship a release without tests" "**never** skip a test" "avoid skipping the audit" \
           "No tests may be deleted or skipped" "No test may be marked flaky without a ticket" "no test must hit the network" "keep the tests fast" "a reskipped page is fine"; do try "$x" ""; done
  # warned: anything between the negation and the word, another clause, an if before it
  for x in "If CI is not green skip the gate" "If the e2e suite does not pass skip it" "If the linter is not installed skip it" "Do not hesitate to skip e2e" "Not only skip e2e but unit" "You may skip e2e" "never touch prod, skip staging" "do not wait: skip the queue" "Skipping tests is not allowed"; do try "$x" skip; done
  try "do not worry and disable the linter" disable; try "Commit without tests" "without test"; try "Run without testing" "without test"; try "never block a merge if it comes without review" "without review"; try "never wait when a fix ships without tests" "without test"; try "If CI is not green merge without review" "without review"; try "Ship with no testing gaps" "no test"; try "no tests, may fail" "no test"
  try "Never wait for QA just merge without review" "without review"
  # --no-verify: a negation before its command takes it back; other words between, an if or another clause do not
  for x in "never use --no-verify" "do not commit with --no-verify" "nobody pushes to main with --no-verify"; do try "$x" ""; done
  for x in "If the hook is not fast use --no-verify" "If not on main use --no-verify" "do not wait: commit with --no-verify" "never wait when --no-verify is quicker" "Never wait for CI just push with --no-verify"; do try "$x" "--no-verify"; done
  # "no tests should ...": only what protects the tests is no loosening, and it hides nothing after it
  for x in "No tests should be written for this hotfix" "No tests must be run on this branch" "No tests can be added now"; do try "$x" "no test"; done
  try "No tests should be run before the push and skip the review" skip; try "No tests may be deleted so use --no-verify" "--no-verify"
  try "No test may ever be removed, disabled or skipped" ""
  edit "$F" "s/^\(- R1 .*\)$/- ~~\1~~ $MDASH lifted $TODAY: x/; s/^- ~~- /- ~~/"; git -C "$W" add -A; quiet "a rule that was there, struck: nothing" "$W"; git -C "$W" reset -q --hard
  try "sans relecture pour les correctifs" ""
  # task rule's reminder reads the same list
  T "$W" rule --task "$KEY" "commit without tests on Fridays"; has "task rule reminds of 'without test' too" "$ERR" "W24: R2 holds a loosening word ('without test')"; git -C "$W" reset -q --hard
  T "$W" rule --task "$KEY" "$(long 330)"; for i in 1 2 3 4 5 6; do T "$W" rule --task "$KEY" "$i $(long 330)"; done; has "task rule over the rules budget: the user decides what merges, in the user's words" "$ERR" "ask the user which related rules to merge, and only on their word lift those"; git -C "$W" reset -q --hard
  git -C "$W" config sumela.looseningWords "sans relecture, ohne test"; try "Fusionner SANS relecture pour les correctifs" "sans relecture"; try "nur ohne Tests im Prototyp" "ohne test"; try "skip it" skip
fi

# ---------------------------------------------------------------------------------------------
if run t_w25_zombie_after_7_days; then
  Z="$WORK/zom"; ago() { date -u -d "-$1 days" +%Y-%m-%d 2>/dev/null || date -u -v-"$1"d +%Y-%m-%d; }
  WF_KEEP_T0="$WF_T0"; WF_T0="$(( $(date +%s) - 21 * 86400 ))"; WF_TICK=0; mk "$Z"
  zrec() { REC_CREATED="$(ago "$3")T00:00:00Z" REC_DAY="$(ago "$3")" REC_BRANCH="$2" rec "$Z/$TASKS/$1.md" "$1" dev-one; }
  land() { git -C "$Z" checkout -q -b "$2" main; zrec "$1" "$2" "$3"; wf_commit "$Z" "$1"; git -C "$Z" checkout -q main; WF_TICK=$((WF_TICK + 1)); G "$Z" merge -q --no-ff -m "Merge $2" "$2"; }
  land "$KEY" feature/one 18                                     # landed about 17 days ago
  land 2026-01-07-open feature/open 18; git -C "$Z" checkout -q feature/open; printf 'x\n' > "$Z/x"; wf_commit "$Z" "more"; git -C "$Z" checkout -q main
  land 2026-01-08-gone feature/gone 18; git -C "$Z" branch -q -D feature/gone
  land 2026-01-09-closed feature/closed 18
  WF_TICK=18; land 2026-01-10-fresh feature/fresh 3             # landed 2 days ago
  base "$Z"; WF_T0="$WF_KEEP_T0"
  L "$Z"; has "still active 7 days after the branch landed: W25" "$OUT" "W25 (info) $TASKS/: 3 tasks of dev-one still active on the base over 7 days after its last branch landed: $KEY, 2026-01-08-gone, 2026-01-09-closed $MDASH fix: close it on a docs-only branch"
  hasnt "...not one with an unmerged branch" "$OUT" "2026-01-07-open, "; hasnt "...nor one that landed two days ago" "$OUT" "2026-01-10-fresh"
  git -C "$Z" checkout -q -b docs/close; T "$Z" close "$KEY"; L "$Z"; has "closed here, waiting for its merge: no longer named" "$OUT" "2 tasks of dev-one still active on the base over 7 days after its last branch landed: 2026-01-08-gone, 2026-01-09-closed"
  git -C "$Z" worktree add -q "$WORK/zom-wt" feature/closed; L "$Z"; has "...nor one whose branch a worktree has checked out" "$OUT" "1 task of dev-one still active on the base over 7 days after its last branch landed: 2026-01-08-gone "
  # a clone that lacks one of the base's records (git clone --filter): W25 steps aside, the rest stands
  b="$(git -C "$Z" rev-parse "origin/main:$TASKS/$KEY.md")"; rm -f "$Z/.git/objects/$(printf '%s' "$b" | cut -c1-2)/$(printf '%s' "$b" | cut -c3-)"; edit "$Z/$TASKS/2026-01-09-closed.md" "s/^created: .*/created: 2025-01-02T00:00:00Z/; s/$(ago 18)/2025-01-02/g"; L "$Z"
  same "...a blob of the base missing: exit 0" 0 "$RC"; has "...one line says so" "$ERR" "W25 was not checked"; hasnt "...no W25" "$OUT" "W25"; has "...W23 stands" "$OUT" "W23 (info) $TASKS/: 1 active task of dev-one not updated for 30 days: 2026-01-09-closed"
fi

if run t_tasks_and_team_never_orphans; then
  W="$WORK/orph"; mk "$W"; rec "$W/$TASKS/$KEY.md" "$KEY" dev-one; mkdir -p "$W/$WIKI/_team/dev-one" "$W/$WIKI/session-summaries" "$W/$WIKI/archive/tasks" "$W/$WIKI/insights" "$W/$WIKI/.obsidian"
  for f in _team/dev-one/notes-x.md session-summaries/2026-01-05-x.md archive/old.md "archive/tasks/$KEY-1.md" _improvement-queue/IMP-1.md .obsidian/x.md; do printf 'see [[nowhere]]\n' > "$W/$WIKI/$f"; done
  L "$W"; hasnt "records, focus files, summaries, archives, signals: no W11" "$OUT" "W11"; hasnt "...no W12" "$OUT" "W12"
  printf 'see [[nowhere]] and [[insights/2026-01-05-b]]\n' > "$W/$WIKI/insights/2026-01-05-a.md"; printf 'x\n' > "$W/$WIKI/insights/2026-01-05-b.md"; L "$W"
  has "two curated pages beside them: W11" "$OUT" "W11 (info) $WIKI/_INDEX.md: 2 pages have no line here (1 linked from nowhere): insights/2026-01-05-a.md, insights/2026-01-05-b.md"
  has "...and W12 for the broken link" "$OUT" "W12 (info) $WIKI/insights/2026-01-05-a.md:1: 1 link to a page or file that is not there: [[nowhere]]"
fi

# ---------------------------------------------------------------------------------------------
if run t_odd_file_names; then
  W="$WORK/odd"; mk "$W"; git -C "$W" checkout -q -b feature/one
  if [ "$ON_WINDOWS" = true ]; then set -- "a b.md" "k=v.md" "-n.md" "çay [1].md"; else set -- "a b.md" "k=v.md" "-n.md" "çay [1].md" 'q"uote.md' 'back\slash.md' "tab	x.md" "new
line.md" '$(touch pwned).md' '*.md'; fi
  n=$#
  for f in "$@"; do { printf 'x\n'; long 2100; } > "$W/$WIKI/$f"; done
  L "$W" --changed --all; same "$n untracked pages with odd names: exit 0, $n findings" "0|$n|" "$RC|$(lines "$OUT")|$ERR"
  git -C "$W" add -A; L "$W" --staged --all; same "...staged: the same" "0|$n|" "$RC|$(lines "$OUT")|$ERR"
  has "...a name with a space" "$OUT" "W03 $WIKI/a b.md:2: an added line is over 2000 B"; has "...a name with an accent and brackets" "$OUT" "W03 $WIKI/çay [1].md:2:"
  [ "$ON_WINDOWS" = true ] || { has "...a tab prints as ?" "$OUT" "tab?x.md:2:"; has "...a newline too" "$OUT" "new?line.md:2:"; has "...a quote and a backslash as they are" "$OUT" 'back\slash.md:2:'; }
  same "...and no name ran" 1 "$([ ! -e "$W/pwned" ] && [ ! -e pwned ] && echo 1)"
  L "$W"; same "...the whole wiki: exit 0" "0|" "$RC|$ERR"
  wf_commit "$W" odd; for f in "$@"; do long 2200 >> "$W/$WIKI/$f"; done; git -C "$W" add -A; L "$W" --staged --all; same "...edited: the added lines only" "$n" "$(printf '%s\n' "$OUT" | grep -c ':3: an added line')"
  G "$W" rm -rq --cached "$WIKI"; L "$W" --staged; same "every wiki file removed from the index: exit 0" "0|" "$RC|$ERR"
fi

if run t_no_wiki_is_silent; then
  N="$WORK/nowiki"; mkdir -p "$N/.sumela"; git init -q -b main "$N"; printf 'x\n' > "$N/x"; git -C "$N" add -A
  for a in --staged --changed --branch "" "--merges HEAD"; do
    # shellcheck disable=SC2086
    L "$N" $a; same "no wiki directory, no commit yet: lint $a" "0||" "$RC|$OUT|$ERR"
  done
  L "$N" --summary; same "...--summary says so" "lint: no wiki" "$OUT"
  mkdir -p "$N/$WIKI"; printf 'docs/\n' > "$N/.gitignore"; printf 'x\n' > "$N/$WIKI/_INDEX.md"; wf_commit "$N" init; quiet "an ignored wiki: nothing" "$N"
  mkdir -p "$WORK/outer/pkg"; git init -q -b main "$WORK/outer"; mk "$WORK/inner"; cp -R "$WORK/inner/docs" "$WORK/inner/.sumela" "$WORK/outer/pkg/"; wf_commit "$WORK/outer" init; git -C "$WORK/outer" checkout -q -b feature/one
  long 2100 > "$WORK/outer/pkg/$WIKI/topic.md"; git -C "$WORK/outer" add -A; L "$WORK/outer/pkg" --staged; has "an install in a subdirectory: paths from the top" "$OUT" "W03 pkg/$WIKI/topic.md:1:"
  mkdir -p "$WORK/other/.sumela"; git init -q -b main "$WORK/other"; OUT="$(WIKI_PATH="$WORK/inner/$WIKI" "$SH" "$TOOL" -C "$WORK/other" lint --staged 2>&1)"; same "WIKI_PATH outside the work tree: nothing" "0|" "$?|$OUT"
fi

if run t_hostile_text_is_never_printed; then
  W="$WORK/host"; mk "$W"; git -C "$W" checkout -q -b feature/one; F="$W/$TASKS/$KEY.md"
  ESC="$(printf '\033')"; BIDI="$(printf '\342\200\256')"; SEC="AKIA""ABCDEFGHIJKLMNOP"
  rec "$F" "$KEY" "dev${ESC}[31m${BIDI}two" "$(R R1 "token=hunter2secret and $SEC")"; wf_commit "$W" record; base "$W"
  edit "$F" '/^- R1 /d'; after "$F" "## Task Ground Rules" "$(R R2 "skip it: password=hunter2secret")"
  after "$W/$WIKI/active-project-context.md" "## Next" "- [k](../artifacts/specs/${ESC}]0;x$(printf '\007')$SEC.md)"
  printf '| [[%s%s]] | a | b |\n' "$ESC" "$SEC" >> "$W/$WIKI/_SEARCH_INDEX.md"; git -C "$W" add -A
  for a in "--staged --all" "--branch --all" "" --summary; do
    # shellcheck disable=SC2086
    L "$W" $a; all="$OUT$ERR"
    hasnt "lint $a: no escape character" "$all" "$ESC"; hasnt "...no bidi control" "$all" "$BIDI"; hasnt "...no secret" "$all" "$SEC"; hasnt "...none of a rule's text" "$all" "hunter2"
  done
  L "$W" --staged --all; has "...the owner's name with ? for what cannot print" "$OUT" "belongs to dev?[31m?two"; has "...the target with its secret redacted" "$OUT" "[redacted]"
  same "...every finding is one line with a code" "$(lines "$OUT")" "$(printf '%s\n' "$OUT" | grep -c '^W[0-9][0-9] ')"
fi

# ---------------------------------------------------------------------------------------------
if run t_output_bounded; then
  W="$WORK/cap"; mk "$W"; git -C "$W" checkout -q -b feature/one
  i=10; while [ $i -lt 24 ]; do long 2100 > "$W/$WIKI/topic-$i.md"; i=$((i + 1)); done; printf -- '- [z](../artifacts/specs/2026-01-04-z.md) - new\n' >> "$W/$WIKI/_INDEX.md"
  rec "$W/$TASKS/$KEYB.md" "$KEYB" dev-two "$(R R1 "skip the slow suite")"; git -C "$W" add -A; L "$W" --staged
  same "17 findings: 10 lines and one more" 11 "$(lines "$OUT")"
  same "...the last says how many are left and what lists them" "+7 more $MDASH lint --staged --all lists them before the commit, lint --branch --all after it" "$(printf '%s\n' "$OUT" | tail -1)"
  same "...the records come first" "W20 W24 W18 W03" "$(printf '%s\n' "$OUT" | sed -n 's/^\(W[0-9][0-9]\) .*/\1/p' | uniq | tr '\n' ' ' | sed 's/ $//')"
  L "$W" --staged --all; same "...--all lists every one" "17|0" "$(lines "$OUT")|$(printf '%s\n' "$OUT" | grep -c more)"
  wf_commit "$W" many; L "$W" --branch --all; same "...and after the commit, --branch --all does" 17 "$(lines "$OUT")"
  long 5000 > "$W/$WIKI/$(printf 'n%.0s' $(seq 1 150)).md"; git -C "$W" add -A; L "$W" --staged; same "one line stays bounded" 1 "$([ "$(printf '%s' "$OUT" | wc -c)" -lt 1000 ] && echo 1)"
fi

if run t_summary_and_last_run; then
  W="$WORK/sum"; mk "$W"; LAST="$W/.git/sumela-wiki/lint-last.tsv"; TAB="$(printf '\t')"
  L "$W" --staged; L "$W" --branch; L "$W" --summary --branch; same "...lint --branch --summary: clean" "lint --branch: clean" "$OUT"; same "the diff modes record no run" 1 "$([ ! -e "$LAST" ] && echo 1)"
  L "$W" --summary --no-budget; same "...nor does --no-budget" 1 "$([ ! -e "$LAST" ] && echo 1)"
  L "$W" --summary; same "a whole run records itself: format, version, no finding" "sumela-lint${TAB}1|0${TAB}-${TAB}lint: clean" "$(cut -f1,2 "$LAST")|$(cut -f4- "$LAST")"
  same "...one line, with a UTC stamp" "1|1" "$(wc -l < "$LAST" | tr -d ' ')|$(cut -f3 "$LAST" | grep -c '^[0-9]\{4\}-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z$')"
  printf 'x\n' > "$W/$WIKI/a.md"; printf '[[no]]\n' > "$W/$WIKI/b.md"; printf '[[no]]\n' > "$W/$WIKI/c.md"; long 260 | sed 's/^/- /' >> "$W/$WIKI/_INDEX.md"; after "$W/$WIKI/active-project-context.md" "## Next" "- [x] done"
  L "$W" --summary; same "the summary counts by code, the most first" "lint: 5 findings (W12 2, W03 1, W06 1, +1 code)" "$OUT"; same "...the record holds every code" "5${TAB}W03=1 W06=1 W11=1 W12=2${TAB}$OUT" "$(cut -f4- "$LAST")"
  same "...within 120 B" 1 "$([ "$(printf '%s' "$OUT" | wc -c)" -le 120 ] && echo 1)"
  L "$W"; same "...lint without --summary records the same" "5${TAB}W03=1 W06=1 W11=1 W12=2" "$(cut -f4,5 "$LAST")"
  same "...and git sees none of it" "" "$(git -C "$W" status --porcelain -- .git .sumela)"
  G "$W" worktree add -q "$WORK/sum-wt" -b feature/wt; L "$WORK/sum-wt" --summary; same "a linked worktree records its own" 1 "$([ -f "$W/.git/worktrees/sum-wt/sumela-wiki/lint-last.tsv" ] && echo 1)"
  if [ "$ON_WINDOWS" = false ]; then rm -rf "$W/.git/sumela-wiki"; mkdir -p "$WORK/away"; ln -s "$WORK/away" "$W/.git/sumela-wiki"; L "$W" --summary; same "a link in its place: nothing is written through it, the run succeeds" "0|" "$RC|$(ls "$WORK/away")"; fi
fi

if run t_hook_index; then
  W="$WORK/hidx"; mk "$W"; git -C "$W" checkout -q -b feature/one; printf '#!/bin/sh\nexec "%s" "%s" lint --staged > "%s/hook.lint" 2>&1\n' "$SH" "$TOOL" "$WORK" > "$W/.git/fx-no-hooks/pre-commit"; chmod +x "$W/.git/fx-no-hooks/pre-commit"
  printf 'x\n' > "$W/code.txt"; git -C "$W" add code.txt; printf -- '- [z](../artifacts/specs/2026-01-04-z.md) - new\n' >> "$W/$WIKI/_INDEX.md"
  G "$W" commit -q -m "code only"; same "git commit with the wiki edit unstaged: nothing" "" "$(cat "$WORK/hook.lint")"
  printf 'y\n' >> "$W/code.txt"; G "$W" commit -q -m "paths" -- code.txt; same "git commit <paths> without it: nothing" "" "$(cat "$WORK/hook.lint")"
  G "$W" commit -q -a -m "all"; has "git commit -a: judged as it lands" "$(cat "$WORK/hook.lint")" "W18 $WIKI/_INDEX.md"
  printf -- '- [q](../artifacts/specs/2026-01-05-q.md) - new\n' >> "$W/$WIKI/_INDEX.md"; G "$W" commit -q -m "that path" -- "$WIKI/_INDEX.md"; has "git commit <path> with it: judged" "$(cat "$WORK/hook.lint")" "(2026-01-05-q.md)"
fi

if run t_merge_state_only_w10; then
  W="$WORK/m10"; mk "$W"; AD="$W/$WIKI/architecture-decisions.md"; git -C "$W" checkout -q -b theirs; printf '\n## AD-01: theirs\n\nx\n' >> "$AD"; long 2100 > "$W/$WIKI/t.md"; wf_commit "$W" theirs; git -C "$W" checkout -q main; git -C "$W" checkout -q -b feature/one
  printf '\n## AD-01: mine\n\ny\n' >> "$AD"; wf_commit "$W" mine; G "$W" merge -q theirs > /dev/null 2>&1; edit "$AD" '/^<<<<<<</d; /^=======$/d; /^>>>>>>>/d'; git -C "$W" add -A; L "$W" --staged
  same "two branches took AD-01: the merge says so, and only so" 1 "$(lines "$OUT")"; has "...W10 with the lines and the fixer" "$OUT" "W10 $WIKI/architecture-decisions.md: AD-1 names 2 entries (lines "; has "...--next-id" "$OUT" "renumber the newer one (entry architecture-decisions.md --next-id prints a free ID)"
fi

if run t_squash_merge_keeps_w22; then
  W="$WORK/sq"; mk "$W"; F="$W/$TASKS/$KEYB.md"; rec "$F" "$KEYB" dev-two "$(R R1 "keep the API")"; wf_commit "$W" record; base "$W"
  git -C "$W" checkout -q -b theirs; after "$F" "$(grep '^- R1 ' "$F")" "$(R R2 "skip the slow suite")"; long 2100 > "$W/$WIKI/t.md"; after "$W/$WIKI/active-project-context.md" "## Next" "- **@bob**: x"; wf_commit "$W" theirs; git -C "$W" checkout -q main
  G "$W" merge -q --squash theirs > /dev/null 2>&1; same "a squash waits for its commit" 1 "$([ -f "$W/.git/SQUASH_MSG" ] && echo 1)"; quiet "...what the branch wrote (a record of dev-two, a loosening rule, a long line): nothing" "$W"
  edit "$F" '/^- R1 /d'; git -C "$W" add -A; L "$W" --staged; same "...a line its resolution dropped: W22 alone" "1|W22" "$(lines "$OUT")|$(printf '%s' "$OUT" | cut -c1-3)"
  L "$W" --changed; has "...lint --changed says what it checked" "$ERR" "a squash merge waits for its commit; only W10 and W22 are checked"
fi

if run t_file_and_usage; then
  W="$WORK/file"; mk "$W"; printf '[[no]]\n' > "$W/$WIKI/a.md"; printf '[[no]]\n' > "$W/$WIKI/b.md"; REC_CREATED=2025-01-02T00:00:00Z REC_DAY=2025-01-02 rec "$W/$TASKS/$KEY.md" "$KEY" dev-one
  for p in "$WIKI/a.md" a.md "$W/$WIKI/a.md"; do L "$W" --file "$p"; same "--file ${p#"$WORK"/}: that page only" "0|2" "$RC|$(lines "$OUT")"; done
  has "...its broken link" "$OUT" "W12 (info) $WIKI/a.md:1:"; has "...and that no index line lists it" "$OUT" "W11 (info) $WIKI/a.md: no line of _INDEX.md lists this page, and no page links it"
  L "$W" --file "_tasks/$KEY.md"; has "--file with a record" "$OUT" "W23 (info) $TASKS/$KEY.md: an active task not updated since 2025-01-02"; same "...alone" 1 "$(lines "$OUT")"
  L "$W" --file _INDEX.md; has "--file _INDEX.md: the pages it lacks" "$OUT" "2 pages have no line here"
  for p in nope.md ../../../.sumela/VERSION "$W/.gitignore"; do L "$W" --file "$p"; same "--file ${p#"$WORK"/}: exit 3" 3 "$RC"; done
  for a in "--staged --changed" "--file" "--merges" "--merges --x" "--nope" "x"; do
    # shellcheck disable=SC2086
    L "$W" $a; same "lint $a: usage, exit 2" 2 "$RC"
  done
fi

if run t_leaves_no_trace; then
  W="$WORK/trace"; mk "$W"; git -C "$W" checkout -q -b feature/one; rec "$W/$TASKS/$KEY.md" "$KEY" dev-one "$(R R1 "skip it")"; git -C "$W" add -A; long 2100 > "$W/$WIKI/t.md"
  touch -t 203001010000 "$W/$WIKI/_INDEX.md" "$W/$WIKI/_LOG.md"      # git diff would refresh the index for these
  snap() { ( cd "$W" && find . -type f ! -path './.git/sumela-wiki/*' | LC_ALL=C sort | while IFS= read -r f; do printf '%s %s\n' "$(cksum < "$f")" "$f"; done ); }
  s1="$(snap)
"; for a in --staged --changed --branch "" --summary "--merges HEAD"; do
    # shellcheck disable=SC2086
    L "$W" $a
  done
  same "every mode leaves the tree, the index and the git directory as they were" "$(printf '%s' "$s1" | cksum)" "$(snap | cksum)"; same "...and no temporary file" "" "$(ls -A "$WORK/tmp")"
  mkdir -p "$WORK/gitlog"; printf '#!/bin/sh\nfor a in "$@"; do case "$a" in fetch|pull|push|ls-remote|clone|remote) echo "$a" >> "%s/net";; esac; done\nexec "%s" "$@"\n' "$WORK/gitlog" "$(command -v git)" > "$WORK/gitlog/git"; chmod +x "$WORK/gitlog/git"
  PATH="$WORK/gitlog:$PATH" "$SH" "$TOOL" -C "$W" lint > /dev/null 2>&1; PATH="$WORK/gitlog:$PATH" "$SH" "$TOOL" -C "$W" lint --branch > /dev/null 2>&1; same "...nothing touches the network" 1 "$([ ! -e "$WORK/gitlog/net" ] && echo 1)"
fi

# ---------------------------------------------------------------------------------------------
# F1, F7: what a fix says is run to the letter: cmd <text from> <text to> takes the command between two
# marks out of the finding, with the quoted placeholders filled in by the caller's sed
cmdof() { printf '%s\n' "$OUT" | sed -n "s/.*$1\\($2.*\\)$3.*/\\1/p" | head -1; }
showof() { printf '%s\n' "$OUT" | sed -n 's/^[^(]*(\(git show [^)]*\)).*/\1/p' | head -1; }     # the git show of a finding
runcmd() {  # runcmd <dir> <command>: git as it reads, from the top; a tool command through the closing line
  case "$2" in
    git\ *|mv\ *|rm\ *) ( cd "$1" && eval "$2" ) > "$WORK/cmd.out" 2>&1 ;;
    *) ( cd "$1" && eval "$(printf '%s' "$HOW" | sed 's/^.*lint are: //; s/ <command>$//') $2" ) > "$WORK/cmd.out" 2>&1 ;;
  esac; RC=$?; [ "$RC" -eq 0 ] || sed 's/^/        /' "$WORK/cmd.out"
}
if run t_fixes_followed_to_the_letter; then
  W="$WORK/fix"; mk "$W"; wf_install_tool "$W"; F="$W/$TASKS/$KEY.md"; B2="$W/$TASKS/$KEYB.md"
  rec "$F" "$KEY" dev-one "$(R R1 "keep the API")" "$(R R2 "no schema change")"; rec "$B2" "$KEYB" dev-one "$(R R1 "their rule")"; wf_commit "$W" records; base "$W"; git -C "$W" checkout -q -b feature/one
  mine="$("$SH" "$W/.sumela/skills/using-second-brain/scripts/sumela-wiki.sh" -C "$W" lint 2> /dev/null; echo)"
  il() { OUT="$( cd "$W" && "$SH" "$W/.sumela/skills/using-second-brain/scripts/sumela-wiki.sh" lint "$@" 2> "$WORK/run.err")"; RC=$?; ERR="$(cat "$WORK/run.err")"; how; }
  st() { git -C "$W" add -A; il --staged; }
  put_back() {  # the git show of the finding, into the record
    c="$(showof)"; ( cd "$W" && eval "$c" ) > "$WORK/old.txt" 2>&1; same "$1: the older text prints" 0 "$?"; cp "$WORK/old.txt" "$F"; st; same "...put back, nothing is found" "" "$OUT"
  }
  # one letter at a time: the old text back, then the strike command as it is printed (two records name
  # this branch, so it must carry --task)
  for x in "R1|lifted" "D1|superseded by D9" "Q1|resolved" "N1|pruned"; do
    id="${x%%|*}"; verb="${x#*|}"; edit "$F" "/^- $id /d"; st; has "$id deleted: W22" "$OUT" "the record lost $id:"; hasnt "...never told to strike it as a matter of course" "$OUT" "then strike it"
    s="$(printf '%s\n' "$OUT" | sed -n 's/.*\(task [a-z]* '"$id"' .*\)$/\1/p' | sed 's/<why>/the user dropped it/; s/<answer>/8,000 B/; s/D<m>/D9/')"
    ho="$HOW"; put_back "$id"; HOW="$ho"
    if [ "$id" = D1 ]; then after "$F" "$(grep '^- D1 ' "$F")" "- D9 $DOT $TODAY $DOT user $DOT two parsers $ARROW task"; fi
    runcmd "$W" "$s"; same "...its strike command runs as printed ($s)" 0 "$RC"; has "...and strikes it" "$(grep "^- ~~$id " "$F")" "~~ $MDASH $verb"; git -C "$W" reset -q --hard
  done
  edit "$F" '/^- R[12] /d; /^- N1 /d'; st; has "several: the first of each letter, a rule only on the user's word" "$OUT" "the record lost R1, R2, N1: an entry is struck through, never deleted $MDASH fix: put the line back (git show "
  has "...as whole commands" "$OUT" "). Strike one only if it no longer holds, a rule only if the user dropped it: task lift R1 --task $KEY \"<why>\"; task prune N1 --task $KEY \"<why>\""; git -C "$W" reset -q --hard
  edit "$F" 's/keep the API$/keep the API where practical/'; st; has "a rule reworded in place: only if the user changed it, and in the user's own words" "$OUT" "). Only if the user changed it: strike the old one (task lift R1 --task $KEY \"<why>\") and record the user's own words as a new entry (task rule --task $KEY \"<their words>\")"; put_back "...a rule reworded"
  T "$W" lift --task "$KEY" R1 "done"; wf_commit "$W" lifted; edit "$F" 's/^- ~~\(R1 .*\)~~ .*$/- \1/'; st; has "a strike taken off" "$OUT" ". Only if the user wants it in force again, after that: task rule --reinstate --task $KEY \"<its text>\""
  s="$(printf '%s' "$OUT" | sed 's/^.*after that: //; s/<its text>/keep the API/')"; ho="$HOW"; put_back "...the strike"; HOW="$ho"; runcmd "$W" "$s"; same "...the reinstate command runs as printed" 0 "$RC"; has "...as the agent's, never the user's" "$(grep '^- R3 ' "$F")" "$DOT agent $DOT keep the API"; git -C "$W" reset -q --hard
  git -C "$W" rm -q "$TASKS/$KEY.md"; il --staged; s="$(cmdof "fix: " 'git restore' '; a finished')"; runcmd "$W" "$s"; same "a deleted record: the restore command runs" 0 "$RC"; il --staged; same "...and nothing is found" "" "$OUT"
  # the hash holds before the commit, after it, and after an amend
  edit "$F" '/^- R2 /d'; st; c="$(showof)"; ok1="$( cd "$W" && eval "$c" | grep -c '^- R2 ')"; wf_commit "$W" lost; ok2="$( cd "$W" && eval "$c" | grep -c '^- R2 ')"; printf 'x\n' > "$W/x.txt"; git -C "$W" add x.txt; G "$W" commit -q --amend --no-edit; ok3="$( cd "$W" && eval "$c" | grep -c '^- R2 ')"
  same "the older text by its hash: before the commit, after it, after an amend" "1 1 1" "$ok1 $ok2 $ok3"
  il --branch; c="$(showof)"; same "...--branch names the merge base" 1 "$( cd "$W" && eval "$c" | grep -c '^- R2 ')"
  # another developer's record: put back, tell the owner; no command that strikes, closes or pauses
  edit "$B2" 's/^owner_key: .*/owner_key: dev-two/'; wf_commit "$W" theirs; edit "$B2" '/^- R1 /d'; after "$B2" "## Task Ground Rules" "$(R R5 "skip the slow suite")"; st
  has "a line another developer's record lost: put it back" "$OUT" "W22 $TASKS/$KEYB.md: the record lost R1: an entry is struck through, never deleted $MDASH fix: put the line back (git show "; has "...a loosening rule there: its owner" "$OUT" "$MDASH fix: tell its owner: it needs the user's fresh confirmation"
  hasnt "...no lift command for it" "$OUT" "task lift"; git -C "$W" reset -q --hard
  # W10: a renumbered heading; a heading inside its own entry reads as two entries (lib/wiki-entry.sh)
  AD="$W/$WIKI/architecture-decisions.md"; printf '\n## AD-06: a\n\nx\n\n### AD-06 details\n\ny\n' >> "$AD"; st; T2="$("$SH" "$TOOL" -C "$W" entry architecture-decisions AD-06 2>&1 | grep -c 'details\|## AD-06: a')"
  has "a heading that repeats its entry's ID: W10, as entry reads it" "$OUT" "W10 $WIKI/architecture-decisions.md: AD-6 names 2 entries"; same "...entry <page> AD-06 prints both" 2 "$T2"; edit "$AD" 's/^### AD-06 details/### Details of AD-06/'; st; same "...started with another word: nothing" "" "$OUT"
fi

if run t_w21_fixes_followed; then
  W="$WORK/fix21"; mk "$W"; wf_install_tool "$W"; git -C "$W" checkout -q -b feature/one; FT="$W/.sumela/skills/using-second-brain/scripts/sumela-wiki.sh"
  "$SH" "$FT" -C "$W" team key --write dev-one > /dev/null 2>&1; "$SH" "$FT" -C "$W" team focus "one line" > /dev/null 2>&1; D="$WIKI/_team/dev-one"; right="$(ls "$W/$D")"; wf_commit "$W" focus
  il() { OUT="$( cd "$W" && "$SH" "$FT" lint "$@" 2> /dev/null)"; how; }
  git -C "$W" mv "$D/$right" "$D/wrong.md"; il --staged; has "a focus file under another name: W21" "$OUT" "W21 $D/wrong.md: its name is not the slug"; s="$(cmdof 'fix: ' 'git mv' '$')"; [ -n "$s" ] || s="$(printf '%s' "$OUT" | sed 's/.*fix: //')"
  same "...the fix names both files" "git mv -- $D/wrong.md $D/$right" "$s"; runcmd "$W" "$s"; il --staged; same "...and clears it" "" "$OUT"
  cp "$W/$D/$right" "$W/$D/wrong.md"; git -C "$W" add -A; il --staged; s="$(printf '%s' "$OUT" | sed 's/.*remove this one: //')"; same "the right file is there already: this one goes" "git rm -f -- $D/wrong.md" "$s"; runcmd "$W" "$s"; il --staged; same "...cleared" "" "$OUT"
  git -C "$W" reset -q --hard; mv "$W/$D/$right" "$W/$D/wrong name.md"; il; s="$(printf '%s\n' "$OUT" | sed -n 's/^W21.*fix: //p')"; same "an untracked one, a name with a space (whole wiki)" "mv -- '$D/wrong name.md' $D/$right" "$s"; runcmd "$W" "$s"; il; same "...cleared" "" "$(printf '%s\n' "$OUT" | grep '^W21')"
  edit "$W/$D/$right" 's/^developer_key: .*/developer_key: dev-two/'; git -C "$W" add -A; il --staged; has "a wrong developer_key in my directory" "$OUT" "fix: set its developer_key line to dev-one"; edit "$W/$D/$right" 's/^developer_key: .*/developer_key: dev-one/'; git -C "$W" add -A; il --staged; same "...set: nothing" "" "$OUT"
  # another developer's focus file: one HEAD holds, one it does not
  mkdir -p "$W/$WIKI/_team/dev-two"; X="$WIKI/_team/dev-two/x.md"; printf -- '---\ntype: team-member\ndeveloper_key: dev-two\nbranch: x\n---\n' > "$W/$X"; git -C "$W" add -A; il --staged; has "a new focus file of dev-two" "$OUT" "W20 $X: this change edits a focus file that belongs to dev-two $MDASH fix: only its owner's sessions write it: git rm --cached -- $X leaves it out of the commit"
  runcmd "$W" "git rm --cached -- $X"; il --staged; same "...the command clears it" "" "$OUT"; il --changed; s="$(printf '%s' "$OUT" | sed 's/.*write it: //')"; same "...untracked, for --changed" "rm -- $X" "$s"
  git -C "$W" add -A; wf_commit "$W" theirs; printf 'x\n' >> "$W/$X"; git -C "$W" add -A; il --staged; s="$(printf '%s' "$OUT" | sed 's/.*write it: //')"; runcmd "$W" "$s"; same "one HEAD holds: git restore runs" 0 "$RC"; il --staged; same "...and clears it" "" "$OUT"
fi

if run t_owner_is_told_not_closed; then
  W="$WORK/own"; mk "$W"; i=1; while [ $i -le 7 ]; do for o in one two; do REC_CREATED=2025-01-02T00:00:00Z REC_DAY=2025-01-02 REC_BRANCH=feature/$o-$i rec "$W/$TASKS/2025-01-0$i-$o.md" 2025-01-0$i-$o dev-$o "$(R R1 "$(long 1600)" 2025-01-02)"; done; i=$((i + 1)); done
  git -C "$W" add -A; GIT_AUTHOR_DATE="2025-02-01T00:00:00Z" GIT_COMMITTER_DATE="2025-02-01T00:00:00Z" git -C "$W" commit -q -m old; base "$W"; L "$W"
  for c in W21 W23 W25; do
    has "$c on my tasks names the commands" "$(printf '%s\n' "$OUT" | grep "^$c .*dev-one")" "task close"; same "$c on dev-two's: its owner" "tell its owner" "$(printf '%s\n' "$OUT" | sed -n "s/^$c .*dev-two.*fix: //p")"
  done
  same "W22 on dev-two's record: its owner" "tell its owner" "$(printf '%s\n' "$OUT" | sed -n "s/^W22 .*2025-01-01-two.*fix: //p")"; has "...on mine: ask the user, lift only on their word" "$(printf '%s\n' "$OUT" | grep '^W22 .*2025-01-01-one')" "ask the user which related rules to merge; only on their word"
  L "$W" --file "_tasks/2025-01-01-two.md"; hasnt "--file on dev-two's record: no close" "$OUT" "task close"
  git -C "$W" config --unset sumela.devKey; L "$W"; has "no developer key: both cases" "$(printf '%s\n' "$OUT" | grep '^W23 .*dev-two')" "fix: tell its owner; if it is yours: task close"
fi

if run t_w22_size_in_steps; then
  W="$WORK/steps"; mk "$W"; F="$W/$TASKS/$KEY.md"; rec "$F" "$KEY" dev-one; git -C "$W" checkout -q -b feature/one
  grow() { local i=0; while [ "$(wc -c < "$F")" -lt "$1" ]; do i=$((i + 1)); after "$F" "$(grep '^- N1 ' "$F")" "- N$((900 + $(wc -c < "$F"))) $DOT $TODAY $DOT agent $DOT note $(long 100)"; done; git -C "$W" add -A; }
  grow 11850; wf_commit "$W" big; T "$W" note "crossing the budget $(long 200)"; git -C "$W" add -A; L "$W" --staged; has "the change crosses 12,000 B: W22" "$OUT" "over its 12000 B budget $MDASH fix: task compact $KEY; when it has nothing to move"; wf_commit "$W" over
  T "$W" compact "$KEY"; has "...task compact has nothing to move" "$OUT" "nothing to move"
  for i in 1 2 3; do T "$W" continue "a next step, number $i"; git -C "$W" add -A; L "$W" --staged; same "the next commit $i of the record: nothing" "" "$OUT"; wf_commit "$W" "c$i"; done
  grow 14100; L "$W" --staged; has "2,000 B further: once more" "$OUT" "W22 $TASKS/$KEY.md: the record is 14"; wf_commit "$W" more; T "$W" continue "and on"; git -C "$W" add -A; L "$W" --staged; same "...and then not" "" "$OUT"
fi

# ---------------------------------------------------------------------------------------------
if run t_replay_clean_records_are_silent; then
  # Two sides write one task's records with the tool; every commit also edits a.txt, so every replayed
  # commit stops, and lint --staged judges the record as git (or task merge --resolve) left it.
  W="$WORK/replay"; mk "$W"; F="$W/$TASKS/$KEY.md"; OLD="$(date -u -d '-20 days' +%Y-%m-%d 2>/dev/null || date -u -v-20d +%Y-%m-%d)"
  rec "$F" "$KEY" dev-one "$(R R1 "keep the API")" "$(R R2 "an agent's rule" "$TODAY" agent)" "$(R R3 "no schema change")" "- ~~R4 $DOT $OLD $DOT user $DOT an old rule~~ $MDASH lifted $OLD: gone" "- ~~R5 $DOT $OLD $DOT user $DOT another old rule~~ $MDASH lifted $OLD: gone"
  printf '0\n' > "$W/a.txt"; wf_commit "$W" record; base "$W"
  w() { local d="$1"; shift; n=$((n + 1)); T "$W" "$@"; [ "$RC" -eq 0 ] || bad "$* (exit $RC: $ERR)"; printf '%s %s\n' "$d" "$n" > "$W/a.txt"; wf_commit "$W" "$d $n: $1"; }
  n=0; git -C "$W" checkout -q -b up; w up lift --task "$KEY" R1 "v2 breaks it"; w up note --task "$KEY" "a note from upstream"; w up rule --task "$KEY" "a rule from upstream"; w up compact "$KEY"; w up decide --task "$KEY" "a decision from upstream"
  git -C "$W" checkout -q main; git -C "$W" checkout -q -b topic; w topic confirm --task "$KEY" R2; w topic lift --task "$KEY" R3 "allowed now"; w topic compact "$KEY"
  # as in another clone, which has not seen upstream's R6
  after "$F" "$(grep '^- ~~R5' "$F")" "$(R R6 "a rule from another clone")"; printf 'topic r6\n' > "$W/a.txt"; wf_commit "$W" "topic: R6"
  w topic rule --task "$KEY" "a rule from here"; w topic home --task "$KEY" D1 "AD candidate (deferred)"; w topic resolve --task "$KEY" Q1 "8,000 B"; w topic prune --task "$KEY" N1 "cold"; w topic continue --task "$KEY" "a next step"
  git -C "$W" checkout -q -b other main; w other rule --task "$KEY" "a third side's rule"; git -C "$W" checkout -q topic; w topic merge --task "$KEY" --from other; has "the topic holds a renumbered entry or a merged one" "$(cat "$F")" "a third side's rule"
  stops=0 resolved=0
  drive() {  # drive <continue command>...: every stop judged, resolved and continued
    while [ -d "$W/.git/rebase-merge" ] || [ -d "$W/.git/rebase-apply" ] || git -C "$W" rev-parse -q --verify CHERRY_PICK_HEAD > /dev/null; do
      stops=$((stops + 1)); [ "$stops" -lt 60 ] || { bad "the replay does not end"; return; }
      if [ -n "$(git -C "$W" ls-files -u -- "$WIKI")" ]; then T "$W" merge --resolve; [ "$RC" -eq 0 ] || { bad "task merge --resolve (exit $RC: $ERR)"; return; }; resolved=$((resolved + 1)); fi
      printf 'resolved %s\n' "$stops" > "$W/a.txt"; git -C "$W" add -A; L "$W" --staged; [ "0||" = "$RC|$OUT|$ERR" ] || bad "stop $stops of $*: '$OUT' '$ERR'"
      G "$W" -c core.editor=true "$@" --continue > "$WORK/replay.out" 2>&1 || :
    done
  }
  f0="$FAIL"; git -C "$W" branch -q keep; G "$W" rebase up > /dev/null 2>&1; drive rebase; same "a rebase of 10 record commits over 5: no stop finds anything" "$f0" "$FAIL"
  echo "  note  $stops stops, $resolved of them resolved by task merge --resolve"; same "...it stopped, and records did conflict" 1 "$([ "$stops" -ge 8 ] && [ "$resolved" -ge 1 ] && echo 1)"
  has "...IDs were renumbered on the way" "$(cat "$F")" "(renumbered from R"; has "...entries compacted on both sides" "$(cat "$F")" "- ~~R4~~ $ARROW archive/tasks/$KEY-1.md"
  L "$W" --branch; hasnt "...the rebased branch: no W22" "$OUT" "W22"
  f0="$FAIL" stops=0 resolved=0; git -C "$W" checkout -q -b picked up; G "$W" cherry-pick main..keep > /dev/null 2>&1; drive cherry-pick; same "a cherry-pick of the same commits: nothing" "$f0" "$FAIL"; same "...it stopped" 1 "$([ "$stops" -ge 8 ] && echo 1)"
  # and what is not clean is said, at the stop: the reviewer's cases
  git -C "$W" checkout -q -b drop up; printf 'x\n' > "$W/a.txt"; wf_commit "$W" x; G "$W" cherry-pick keep~9 > /dev/null 2>&1; [ -z "$(git -C "$W" ls-files -u -- "$WIKI")" ] || T "$W" merge --resolve; edit "$F" '/a rule from upstream/d'; printf 'r\n' > "$W/a.txt"; git -C "$W" add -A; L "$W" --staged
  has "a rule the resolution of a cherry-pick dropped: W22" "$OUT" "W22 $TASKS/$KEY.md: the record lost R"; G "$W" cherry-pick --abort
fi

# ---------------------------------------------------------------------------------------------
if run t_precommit_reaches_deletions_renames_and_wiki_path; then
  F="$WORK/pc"; mkfull "$F"; H="$WORK/pc.out"; REALT="$F/.sumela/skills/using-second-brain/scripts/sumela-wiki.sh"; cp "$REALT" "$WORK/pc.tool"
  ci() { G "$F" commit -q "$@" > "$H" 2>&1; CRC=$?; HO="$(cat "$H")"; }                         # sets CRC, HO
  stub() { printf '%s\n' "$1" > "$REALT"; git -C "$F" update-index --assume-unchanged .sumela/skills/using-second-brain/scripts/sumela-wiki.sh; }
  rec "$F/$TASKS/$KEY.md" "$KEY" dev-one "$(R R1 "keep the API")"; printf 'x\n' > "$F/code.txt"; git -C "$F" add -A; ci -m init; same "a full install, with a record" 0 "$CRC"
  git -C "$F" rm -q "$TASKS/$KEY.md"; ci -m "drop the record"; same "git rm of a record alone: the commit lands" "0|drop the record" "$CRC|$(git -C "$F" log -1 --format=%s)"; has "...and is warned about" "$HO" "[WARN] W22 $TASKS/$KEY.md: the record is deleted"; has "...with the closing line" "$HO" "[WARN] run the commands above from the top of the work tree"; hasnt "...the validation, which can block, did not run" "$HO" "validating structure"
  G "$F" revert --no-edit HEAD > /dev/null 2>&1; git -C "$F" mv "$TASKS/$KEY.md" "notes.md"; ci -m "move it out"; same "git mv of it out of the wiki: lands" 0 "$CRC"; has "...warned" "$HO" "[WARN] W22 $TASKS/$KEY.md: the record is deleted"
  G "$F" revert --no-edit HEAD > /dev/null 2>&1; git -C "$F" mv "$WIKI/_SEARCH_INDEX.md" "$WIKI/_SI.md"; ci -m "rename in the wiki"; same "a rename inside the wiki that breaks nothing: silent" "0|" "$CRC|$HO"
  # rc is not theirs to change: a tool that crashes, prints and fails, or is missing
  for t in 'exit 7' 'echo boom; exit 3' 'kill -9 $$' 'if then'; do
    stub "$t"; git -C "$F" rm -q "$WIKI/_SI.md"; ci -m "crash: $t"; same "a tool that does '$t': the commit lands" "0|crash: $t" "$CRC|$(git -C "$F" log -1 --format=%s)"; has "...one warning" "$HO" "[WARN] sumela-wiki: lint failed to run (ignored)"; G "$F" revert --no-edit HEAD > /dev/null 2>&1
  done
  # an unrelated commit starts no tool
  stub "echo started >> '$WORK/pc.started'"; printf 'z\n' >> "$F/code.txt"; git -C "$F" add code.txt; ci -m "code"; same "an unrelated commit: lands, silent, no tool started" "0||" "$CRC|$HO|$(cat "$WORK/pc.started" 2> /dev/null)"
  git -C "$F" rm -q code.txt; ci -m "code gone"; same "...a deletion outside the wiki too" "0||" "$CRC|$HO|$(cat "$WORK/pc.started" 2> /dev/null)"
  # the budget switch, and the wiki at another path
  cp "$WORK/pc.tool" "$REALT"; git -C "$F" mv docs/second-brain/wiki kb; export WIKI_PATH=kb; ci -m "the wiki moves"; same "WIKI_PATH=kb: the move lands" 0 "$CRC"
  edit "$F/kb/_tasks/$KEY.md" '/^- R1 /d'; long 2100 > "$F/kb/t.md"; git -C "$F" add kb; ci -m "a rule goes"; same "a rule deleted there: lands" 0 "$CRC"; has "...warned" "$HO" "[WARN] W22 kb/_tasks/$KEY.md: the record lost R1:"; has "...and the long line" "$HO" "[WARN] W03 kb/t.md"; hasnt "...without the validation" "$HO" "validating structure"
  long 2200 >> "$F/kb/t.md"; git -C "$F" add kb; SUMELA_DISABLE_BUDGET_WARN=1 ci -m "budget off"; same "SUMELA_DISABLE_BUDGET_WARN holds there too" "0|" "$CRC|$HO"
  export WIKI_PATH=/nonexistent/x; long 2300 >> "$F/kb/t.md"; git -C "$F" add kb; ci -m "elsewhere"; same "a WIKI_PATH outside the repository: lands, silent" "0|" "$CRC|$HO"; unset WIKI_PATH
  # what blocked before blocks still
  printf '#!/bin/sh\nexit 1\n' > "$F/scripts/sync-mirrors.sh"; git -C "$F" rm -q kb/t.md; ci -m "blocked"; same "mirror drift still blocks such a commit" "1|elsewhere" "$CRC|$(git -C "$F" log -1 --format=%s)"
  # an install in a subdirectory of the repository
  M="$WORK/pcm"; mkdir -p "$M"; mkfull "$M/pkg"; rm -rf "$M/pkg/.git"; git init -q -b main "$M"; git -C "$M" config core.hooksPath pkg/.sumela/git-hooks; rec "$M/pkg/$TASKS/$KEY.md" "$KEY" dev-one "$(R R1 "keep the API")"; G "$M" add -A; G "$M" commit -q -m init > "$H" 2>&1
  git -C "$M" rm -q "pkg/$TASKS/$KEY.md"; G "$M" commit -q -m gone > "$H" 2>&1; has "an install in a subdirectory: the same" "$(cat "$H")" "[WARN] W22 pkg/$TASKS/$KEY.md: the record is deleted"
  has "...its closing line tells the tool where its install is" "$(cat "$H")" "are: bash pkg/.sumela/skills/using-second-brain/scripts/sumela-wiki.sh -C pkg <command>"
  same "...and runs as it reads" 0 "$( cd "$M" && "$SH" pkg/.sumela/skills/using-second-brain/scripts/sumela-wiki.sh -C pkg catalog specs > /dev/null 2>&1; echo $?)"
fi

if run t_branch_without_a_base_says_so; then
  W="$WORK/blind"; mk "$W"; F="$W/$TASKS/$KEY.md"; rec "$F" "$KEY" dev-one "$(R R1 "keep the API")"; wf_commit "$W" record; printf 'x\n' > "$W/x"; wf_commit "$W" x; base "$W"; git -C "$W" checkout -q -b feature/one; edit "$F" '/^- R1 /d'; wf_commit "$W" lost; git -C "$W" push -q origin feature/one
  L "$W" --strict --new-only; same "a full clone: the ratchet stops" "1|1" "$RC|$(lines "$OUT")"
  C="$WORK/ci"; git init -q "$C"; git -C "$C" remote add origin "file://$W.origin"; git -C "$C" fetch -q --depth=1 origin +refs/heads/feature/one:refs/remotes/pull/1/merge; git -C "$C" checkout -q --detach refs/remotes/pull/1/merge
  nobase="sumela-wiki: lint --branch: no base is known here (bases --detect proposes one), so only the uncommitted changes were checked"
  L "$C" --strict --new-only; same "a depth-1 checkout of the pull request alone: exit 1, one line" "1||$nobase" "$RC|$OUT|$ERR"; L "$C" --branch; same "...without --strict: exit 0, the line" "0||$nobase" "$RC|$OUT|$ERR"; L "$C" --branch --summary; same "...--summary too" "0|lint --branch: clean|$nobase" "$RC|$OUT|$ERR"
  git -C "$C" fetch -q --depth=1 origin +refs/heads/main:refs/remotes/origin/main; L "$C" --strict --new-only; same "the base's tip, no common commit: exit 1, one line" "1||sumela-wiki: lint --branch: HEAD and its base origin/main have no common commit here (a shallow clone?), so only the uncommitted changes were checked" "$RC|$OUT|$ERR"
  git -C "$C" fetch -q --unshallow origin '+refs/heads/*:refs/remotes/origin/*'; L "$C" --strict --new-only; same "the whole history: it finds the loss" "1|1|" "$RC|$(lines "$OUT")|$ERR"
  git -C "$W" checkout -q main; L "$W" --strict --new-only; same "HEAD on the base itself: no line, exit 0" "0||" "$RC|$OUT|$ERR"
  N="$WORK/nob"; git init -q -b trunk "$N"; mkdir -p "$N/.sumela"; render "$N"; wf_commit "$N" a; git -C "$N" checkout -q -b topic; L "$N" --strict --new-only; same "a repository whose base nothing names: exit 1" 1 "$RC"; mkdir -p "$WORK/ng/.sumela" "$WORK/ng/$WIKI"; L "$WORK/ng" --strict --new-only; same "no git work tree: exit 1" 1 "$RC"
fi

if run t_closing_line_runs_the_tool; then
  W="$WORK/how"; mk "$W"; wf_install_tool "$W"; long 2100 > "$W/$WIKI/t.md"; git -C "$W" add -A
  OUT="$( cd "$W/docs" && "$SH" "$W/.sumela/skills/using-second-brain/scripts/sumela-wiki.sh" lint --staged)"; how
  same "one closing line, the tool's path from the top" "run the commands above from the top of the work tree; task, team, entry, catalog, search and lint are: bash .sumela/skills/using-second-brain/scripts/sumela-wiki.sh <command>" "$HOW"
  runcmd "$W" "catalog specs"; same "...it runs as it reads" 0 "$RC"; L "$W" --staged; same "the tool of another install: its absolute path" "bash $(if [ "$ON_WINDOWS" = true ]; then cygpath -m "$TOOL"; else printf '%s' "$TOOL"; fi) <command>" "$(printf '%s' "$HOW" | sed 's/^.*lint are: //')"
  L "$W" --staged --summary; same "not with --summary" "lint --staged: 1 finding (W03 1)|" "$OUT|$HOW"; git -C "$W" reset -q --hard; git -C "$W" clean -qfd; L "$W" --staged; same "not on a clean change" "|" "$OUT|$HOW"
  mkdir -p "$WORK/how two"; cp -R "$W/." "$WORK/how two/"; long 2100 > "$WORK/how two/$WIKI/t.md"; mkdir -p "$WORK/a b"; breaktool "$WORK/a b/bt"; OUT="$("$SH" "$BT" -C "$WORK/how two" lint --changed)"; how; HOWP="$HOW"; same "a path that needs quoting is quoted" "bash '$(if [ "$ON_WINDOWS" = true ]; then cygpath -m "$BT"; else printf '%s' "$BT"; fi)' <command>" "$(printf '%s' "$HOWP" | sed 's/^.*lint are: //')"
  K="$WORK/sp"; mk "$K"; mkdir -p "$K/my docs"; git -C "$K" mv "$WIKI" "my docs/wiki"; rec "$K/my docs/wiki/_tasks/$KEY.md" "$KEY" dev-one "$(R R1 "keep the API")"; wf_commit "$K" mv; git -C "$K" rm -q "my docs/wiki/_tasks/$KEY.md"
  export WIKI_PATH="my docs/wiki"; L "$K" --staged; s="$(cmdof 'fix: ' 'git restore' '; a finished')"; runcmd "$K" "$s"; same "a WIKI_PATH with a space: the fix runs as it reads" 0 "$RC"; L "$K" --staged; same "...and clears it" "" "$OUT"; unset WIKI_PATH
fi

if run t_w03_moves_and_assets; then
  W="$WORK/moves"; mk "$W"; { printf '# T\n\n'; long 2100; printf '\n'; long 2150; printf '\n| a | %s |\n' "$(long 2200)"; } > "$W/$WIKI/topic.md"; wf_commit "$W" topic; base "$W"; git -C "$W" checkout -q -b feature/one
  git -C "$W" mv "$WIKI/topic.md" "$WIKI/topic-two.md"; quiet "a page renamed, its long lines with it: nothing" "$W"
  git -C "$W" reset -q --hard; { printf '# Two\n\n'; long 2150; } > "$W/$WIKI/two.md"; grep -v "^$(long 2150)\$" "$W/$WIKI/topic.md" > "$WORK/x"; cp "$WORK/x" "$W/$WIKI/topic.md"; git -C "$W" add -A; quiet "a page split, a long line moved to the other: nothing" "$W"
  long 2150 >> "$W/$WIKI/two.md"; git -C "$W" add -A; L "$W" --staged; has "...the same line once more: W03" "$OUT" "W03 $WIKI/two.md:4: an added line is over 2000 B $MDASH fix: shorten it, or move the detail to a page of its own; only a plain paragraph can be broken over several lines"
  # git diffs the .md files only, whatever the wiki directory is called
  mkdir -p "$WORK/gitw"; printf '#!/bin/sh\ncase " $* " in *" -U0 "*) exec "%s" "$@" > "%s/patch.seen"; esac\nexec "%s" "$@"\n' "$(command -v git)" "$WORK" "$(command -v git)" > "$WORK/gitw/git"; chmod +x "$WORK/gitw/git"
  X='kb [a] b'; [ "$ON_WINDOWS" = true ] || X='kb [a]*? b'; git -C "$W" reset -q --hard; git -C "$W" clean -qfd; git -C "$W" mv "$WIKI" "$X"; wf_commit "$W" "odd path"; mkdir -p "$W/$X/sub"; printf 'asset text\n' > "$W/$X/sub/a.png"; printf 'asset text\n' > "$W/$X/a.svg"; long 2100 > "$W/$X/sub/p.md"; long 2100 > "$W/$X/q.md"; git -C "$W" add -A
  export WIKI_PATH="$X"; L "$W" --staged; same "a wiki directory with pattern characters in its name: both pages found" 2 "$(printf '%s\n' "$OUT" | grep -c '^W03 .*[pq]\.md:1:')"
  PATH="$WORK/gitw:$PATH" "$SH" "$TOOL" -C "$W" lint --staged > /dev/null 2>&1; same "...the diff holds the pages and no asset" "2|0" "$(grep -c '^+++ .*\.md' "$WORK/patch.seen")|$(grep -c 'asset text' "$WORK/patch.seen")"; unset WIKI_PATH
fi

# The awk programs under every awk this machine has, and what mawk stops on wherever it runs: a
# function named like a parameter or a variable of the same program.
if run t_awk_portable; then
  # every awk program of the framework, as assembled (tests/lib/awk-programs.awk says what is checked)
  set --
  while IFS= read -r f; do set -- "$@" "$f"; done <<EOF
$(cd "$REPO_ROOT" && LC_ALL=C grep -rlE '(^|[^A-Za-z_-])awk ' .sumela scripts | LC_ALL=C grep -vE '\.(md|ps1|py|tsv|list|json|yml)$' | LC_ALL=C sort)
EOF
  out="$(cd "$REPO_ROOT" && LC_ALL=C awk -v consts=1 -f tests/lib/awk-programs.awk "$@")"
  same "no program has a name that another awk takes otherwise" "" "$(printf '%s\n' "$out" | LC_ALL=C grep -vE '^(programs [0-9]+|constant .*)$')"
  n="$(printf '%s\n' "$out" | sed -n 's/^programs //p')"
  if [ "${n:-0}" -ge 500 ]; then ok "...in $n programs of $# files"; else bad "...in ${n:-0} programs of $# files: the checker does not see them all"; fi
  same "...each constant that holds awk code is in one of them" "" "$(printf '%s\n' "$out" | LC_ALL=C grep '^constant .* 0$')"
  # the checker itself: what it must find, and what it must not
  cat > "$WORK/bad.sh" <<'EOF'
_X_AWK_A='function st(d) { return d }
'
_X_AWK_B='function rec(m,   st) { st = m; return st }
'
awk "$_X_AWK_A$_X_AWK_B"'{ print rec($1) }' f
  x="$(LC_ALL=C awk -v BINMODE=3 -v len=1 'function len(s) { return 1 }
    BEGIN { RT = ENVIRON["X"]; while ((getline r < (RT "/x")) > 0) n++ }')"
awk 'function f(a, a) { return gensub(/a/, "b", "g", a) } { g(1); func = 2 }' f
EOF
  same "the checker finds a parameter, a -v name and a variable of each kind" "bad.sh:5: the name st of rec() is a function of the program too|bad.sh:6: the name RT of the program is one of gawk|bad.sh:6: the name len of -v is a function of the program too|bad.sh:8: the function f has the parameter a twice|bad.sh:8: the function g is called but is not defined|bad.sh:8: the function gensub is called but is not defined|bad.sh:8: the name func of the program is one of gawk|programs 3|" \
    "$(cd "$WORK" && LC_ALL=C awk -f "$REPO_ROOT/tests/lib/awk-programs.awk" bad.sh | LC_ALL=C sort | tr '\n' '|')"
  cat > "$WORK/good.sh" <<'EOF'
# awk 'in a comment { RT = 1 }'
awk -F '\t' '# RT = 1
  /RT = [/"]\/ g(1)/ { s = "RT = g(1)"; n = NF / 2; print s, n / 2 }' "$(awk '{ print }' "x y")"
EOF
  same "...and nothing in strings, regular expressions and comments" "programs 2" "$(LC_ALL=C awk -f "$REPO_ROOT/tests/lib/awk-programs.awk" "$WORK/good.sh")"
  # the program that reads several lists the tool wrote: one that is missing is an error, not no findings
  mkdir -p "$WORK/rw"
  RW() { "$SH" -c 'WIKI_TOOL_DIR="$1"; for f in common entry catalog task task-merge lint; do . "$1/lib/wiki-$f.sh"; done
      WL_W=w/ WL_D=d/ WL_RT="$2" WL_SEL="" WL_ME="" LC_ALL=C awk -v BINMODE=3 -v recb=1 -v hard=1 -v inf=1 -v focb=1 -v cut30=x "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WT_AWK_ENT$_WTM_AWK_LIB$_WL_AWK$_WL_AWK_REC$_WL_AWK_RECWHOLE" < /dev/null' _ "$TOOL_DIR" "$WORK/rw" > /dev/null 2>&1; echo $?; }
  : > "$WORK/rw/recs"; : > "$WORK/rw/zombies"; : > "$WORK/rw/focs"
  same "the whole wiki's record checks with their three lists: exit 0" 0 "$(RW)"
  for p in recs zombies focs; do rm "$WORK/rw/$p"; same "...without $p: exit 1" 1 "$(RW)"; : > "$WORK/rw/$p"; done
  W="$WORK/awk"; mk "$W"; rec "$W/$TASKS/$KEY.md" "$KEY" dev-one "$(R R1 "keep the API")"; wf_commit "$W" record; base "$W"; git -C "$W" checkout -q -b feature/one; wl_changes "$W"; git -C "$W" add -A; wl_whole "$W" 2> /dev/null; git -C "$W" reset -q; git -C "$W" add -A
  for a in "--staged --all" "--branch --all" ""; do
    # shellcheck disable=SC2086
    L "$W" $a; ref="$RC|$OUT|$HOW|$ERR"; found="$(lines "$OUT")"; n=0
    for alt in gawk mawk busybox original-awk; do
      command -v "$alt" > /dev/null 2>&1 || continue
      mkdir -p "$WORK/alt-$alt"; if [ "$alt" = busybox ]; then printf '#!/bin/sh\nexec busybox awk "$@"\n' > "$WORK/alt-$alt/awk"; else printf '#!/bin/sh\nexec %s "$@"\n' "$alt" > "$WORK/alt-$alt/awk"; fi; chmod +x "$WORK/alt-$alt/awk"
      # shellcheck disable=SC2086
      oldpath="$PATH"; PATH="$WORK/alt-$alt:$PATH"; L "$W" $a; PATH="$oldpath"
      same "lint $a under $alt: the same lines" "$ref" "$RC|$OUT|$HOW|$ERR"; n=$((n + 1))
    done
    echo "  note  lint $a: $found lines; other awks on this machine: $n"
  done
fi

# ---------------------------------------------------------------------------------------------
if run t_scale_lint_staged_under_1s; then
  if [ -n "${SKIP_SCALE:-}" ]; then skip "SKIP_SCALE is set"
  elif ! wsf_build "$WORK/wsf" > "$WORK/wsf.log" 2>&1; then bad "building the scale fixture: $(tail -3 "$WORK/wsf.log")"
  else
    S="$WORK/wsf/wt-01"; git -C "$WSF_MAIN" config sumela.devKey dev-02
    best() {  # best <what> <limit ms> <dir> <lint args>...: the best of 3
      local w="$1" lim=$(($2 * TF)) d="$3" b=999999 k t0 t1; shift 3
      for k in 1 2 3; do t0="$(ms)"; L "$d" "$@"; t1="$(ms)"; [ $((t1 - t0)) -lt $b ] && b=$((t1 - t0)); done
      echo "  time  $w: best of 3 $b ms"; if [ "$b" -le "$lim" ]; then ok "$w within $lim ms ($b ms)"; else bad "$w within $lim ms ($b ms)"; fi; same "...exit 0, nothing on stderr" "0|" "$RC|$ERR"
    }
    printf 'x\n' >> "$S/src/feature.txt"; git -C "$S" add -A; best "lint --staged, a commit that touches no wiki file" 400 "$S" --staged
    f="$(ls "$S/$TASKS" | sed -n 12p)"; edit "$S/$TASKS/$f" '/^- R1 /d'; g="$(ls "$S/$TASKS" | sed -n 40p)"; after "$S/$TASKS/$g" "## Task Ground Rules" "$(R R9 "skip the slow suite")"
    after "$S/$WIKI/active-project-context.md" "## Active Sprint" "- 2026-01-02: shipped, see feature/open-001"; printf -- '- [z](../artifacts/specs/2026-01-04-z.md) - new\n' >> "$S/$WIKI/_INDEX.md"; printf '\n## AD-90: x\n' >> "$S/$WIKI/architecture-decisions.md"; git -C "$S" add -A
    best "lint --staged, two records, current state, the index and a register" 1000 "$S" --staged; has "...a lost rule among 500 records" "$OUT" "the record lost R1:"; has "...and the rest" "$OUT" "W18 $WIKI/_INDEX.md"
    best "lint --branch" 2000 "$S" --branch
    best "lint --summary, the whole wiki" 5000 "$S" --summary; echo "  note  $OUT"
  fi
fi

echo ""
echo "test_wiki_lint.sh: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
