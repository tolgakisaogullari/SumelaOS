#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# tests/test_wiki_tasks.sh - sumela-wiki task (R1-19): task records, their writes, "which
# record", show and list [D-U4]. Twin suite: tests/test_wiki_tasks.ps1 (show and list, byte for
# byte).
#
#   t_q6_continuity                          Q6: four sessions, two branches; S1-S3 and S4b with the
#                                            exact ID sets; the merge of the first branch [RT-01][RQ-08]
#   t_two_prs_one_task                       the session after the first PR merged sees every rule;
#                                            the record stays active; two branches merge clean [RT-03]
#   t_rules_and_decisions_never_deleted_only_struck, t_strike_keeps_full_text [RT-14]
#   t_ids_unique_across_local_and_remote_refs  next ID = max across worktrees and refs (stubs too)
#   t_ambiguous_current_exits_3_lists_candidates  two pre-branch records [RQ-07][RT-07]
#   t_paused_record_resolves, t_handoff_does_not_pause [RT-07]
#   t_first_write_on_branch_auto_attaches, t_attach_before_cd_finds_record_in_main [RT-07]
#   t_payload_never_empty [RQ-07]
#   t_agent_rule_unconfirmed_until_confirm, t_loosening_rule_prints_reminder [RQ-10]
#   t_crlf_record_rule_decide_lift_land_and_write_lf (a CRLF record, and core.autocrlf=true) [RU-C3]
#   t_missing_heading_write_fails_exit1 [RU-C3]
#   t_idempotent_rule_and_decide [RT-14]
#   t_write_to_done_record_reopens
#   t_secret_shape_refused, t_untracked_pre_branch_record_found, t_record_budget_w22
#   t_scale_task_rule_under_1s (the scale fixture; show --payload and list timed too) [RU-I12]
# and the decisions this task made where the plan is silent:
#   t_template_file_equals_tool_text, t_new_needs_dev_key, t_new_slug_and_taken_key,
#   t_new_from_carries, t_close_set_and_handover, t_continue_points_at_checkpoint,
#   t_guard_refuses_a_lost_line, t_list, t_usage_errors
# and the R1-19 review's findings [R1-19 review]:
#   t_lock_per_key_outside_the_tree (C5, D-d, I1), t_attach_under_the_key_lock (C1),
#   t_view_is_this_checkouts_copy (C2; D-a as revised), t_ids_over_every_unmerged_ref (C3, D-c),
#   t_accept_both_reads_struck (C4, D-b), t_confirm_rewrites_the_by_field_only (C6),
#   t_user_restatement_confirms (D-e), t_writes_refuse_links (I4), t_strike_within_its_section (I5),
#   t_nul_byte_refused (I6), t_from_backlinks (I7), t_entry_head_text_refused (I8),
#   t_stacked_branch_resolves (D-f), t_secrets_as_given (D-g), t_text_unicode_safety,
#   t_invalid_utf8_record_reads_replacement, t_home_without_a_home,
#   t_rules_none_in_force_and_older_lifts, t_reinstate_question_and_note, t_set_reopens_and_owner,
#   t_duplicate_frontmatter_keys, t_dash_c_after_task, t_list_status_and_skip
# and the second review's [R1-19 review 2]:
#   t_abandoned_branch_never_binds (the feat-x scenario: R-1, R-2, R-4, R-5),
#   t_handover_is_one_task (identity: key and created), t_adopt_and_one_line_per_entry (R-4, D-b
#   field by field, N6), t_rule_1b_needs_a_stacked_parent (I1/N4, N7), t_lock_break_never_spins
#   (I2), t_lock_from_an_earlier_boot (pid reuse), t_old_git_refused (I3),
#   t_cas_after_the_temporary_file (I4), t_secret_shapes_table, t_symlinked_wiki_dir_refused,
#   t_reinstate_is_the_agents; Q6's S4b and the read view's cases revised for R-1..R-3
# and R1-19b's (the round-5 minors it absorbed; Q6's final step, the merge of A and B in either
# order, is real since R1-19b: tests/test_wiki_task_merge.sh tests the merge itself):
#   t_future_mtime_capped_at_now (a worktree file's mtime and a ref tip's committer time ahead of
#   the clock count as now in the tier pick), t_confirm_of_a_rule_lifted_elsewhere_prints_w24,
#   t_decisions_copies_line, t_default_ignorable_refused_and_shown_as_question_marks; and the
#   R1-19b review's fix round 1: t_ref_ties_after_the_cap_by_refname, t_list_fields_with_a_tab,
#   t_write_into_a_conflicted_record_refused
# Checks that need later tasks print "PENDING <what> (<owning task>)" and are counted apart; they
# never pass or fail.
#
# Every case builds its own throwaway repositories under one temporary directory; the state base
# is redirected into it. The CI "windows" job also runs this suite under Git Bash with
# core.autocrlf=true (tests/run-gitbash-fixtures.sh).
#
# Run from anywhere:  bash tests/test_wiki_tasks.sh   (SKIP_SCALE=1 skips the scale fixture)
# Exit 0 = all assertions passed, 1 = a failure (printed above).
# -----------------------------------------------------------------------------
set -uo pipefail
unset CDPATH

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
TOOL_DIR="$REPO_ROOT/.sumela/skills/using-second-brain/scripts"
TOOL="$TOOL_DIR/sumela-wiki.sh"
for f in "$TOOL" "$TOOL_DIR/lib/wiki-common.sh" "$TOOL_DIR/lib/wiki-bases.sh" "$TOOL_DIR/lib/wiki-task.sh"; do
  [ -f "$f" ] || { echo "FAIL: $f missing"; exit 1; }
done
# shellcheck source=lib/wiki-scale-fixture.sh
. "$REPO_ROOT/tests/lib/wiki-scale-fixture.sh"       # also sources wiki-fixture.sh

WORK="$(mktemp -d "${TMPDIR:-/tmp}/wiki-tasks.XXXXXX")" && [ -n "$WORK" ] && [ -d "$WORK" ] || { echo "FAIL: cannot create a temporary directory (mktemp -d)" >&2; exit 1; }
trap 'rm -rf "$WORK"' EXIT
WORK="$(cd "$WORK" && pwd -P)" && [ -n "$WORK" ] || { echo "FAIL: cannot enter the temporary directory" >&2; exit 1; }
mkdir -p "$WORK/tmp"
export TMPDIR="$WORK/tmp"
wf_hermetic_git "$WORK" || { echo "FAIL: wf_hermetic_git"; exit 1; }

PASS=0 FAIL=0 PENDING=0
ok()   { echo "  PASS  $1"; PASS=$((PASS + 1)); }
bad()  { echo "  FAIL  $1"; FAIL=$((FAIL + 1)); }
skip() { echo "  SKIP  $1"; }
pending() { echo "  PENDING  $1"; PENDING=$((PENDING + 1)); }
same() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (expected '$2', got '$3')"; fi; }
has()  { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1 (wanted '$3' in '$2')" ;; esac; }
hasnt() { case "$2" in *"$3"*) bad "$1 ('$3' found in '$2')" ;; *) ok "$1" ;; esac; }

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
DOT="$(printf '\302\267')"; MDASH="$(printf '\342\200\224')"; ARROW="$(printf '\342\206\222')"
TODAY="$(date -u +%Y-%m-%d)"

# T <dir> <task args>...: the tool, -C <dir>; sets OUT, ERR, RC
T() { local d="$1"; shift; OUT="$("$SH" "$TOOL" -C "$d" task "$@" 2> "$WORK/run.err")"; RC=$?; ERR="$(cat "$WORK/run.err")"; }
# DG <dir> <digest args>...: the digest (R1-21); sets OUT, ERR, RC, and WORKS, its "Your work" section
DG() {
  local d="$1"; shift
  OUT="$("$SH" "$TOOL" -C "$d" digest "$@" 2> "$WORK/run.err")"; RC=$?; ERR="$(cat "$WORK/run.err")"
  WORKS="$(printf '%s\n' "$OUT" | LC_ALL=C awk '$0 == "# Your work" { on = 1; print; next } on && /^(# |team: |Health: |-- end of wiki digest)/ { exit } on { print }')"
}
ms() { perl -MTime::HiRes=time -e 'printf "%d\n", time * 1000' 2>/dev/null || echo $(( $(date +%s) * 1000 )); }
# lib <dir> <command>...: <command> with the module loaded and anchored at <dir>, as the dispatcher sets it up
lib() {
  local d="$1"; shift
  ( cd "$d" || exit 99
    WIKI_TOOL_DIR="$TOOL_DIR" WIKI_TOOL_ROOT="$REPO_ROOT" WIKI_TOOL="$TOOL" WIKI_SUB=task
    . "$TOOL_DIR/lib/wiki-common.sh"; . "$TOOL_DIR/lib/wiki-task.sh"
    wiki_anchor ""
    "$@" )
}

# mkfx <dir>: <dir>/origin.git and <dir>/main, the install, on main; origin/HEAD -> origin/main
# (the one base); user Fixture Dev, sumela.devKey dev-one; hooks off
mkfx() {
  local d="$1" m="$1/main"
  mkdir -p "$d" && git init -q --bare -b main "$d/origin.git" && git init -q -b main "$m" &&
    git -C "$m" config user.name "Fixture Dev" && git -C "$m" config user.email fixture.dev@example.com &&
    git -C "$m" config sumela.devKey dev-one && git -C "$m" config commit.gpgsign false &&
    mkdir -p "$m/.git/fx-no-hooks" && git -C "$m" config core.hooksPath "$m/.git/fx-no-hooks" &&
    git -C "$m" remote add origin "$d/origin.git" &&
    mkdir -p "$m/.sumela" "$m/docs/second-brain/wiki" && printf '0.20.1\n' > "$m/.sumela/VERSION" &&
    printf '.sumela/.wiki/\n' > "$m/.gitignore" && printf '# Log\n' > "$m/docs/second-brain/wiki/_LOG.md" &&
    git -C "$m" add -A && git -C "$m" commit -qm init && git -C "$m" push -q origin main &&
    git -C "$m" fetch -q origin && git -C "$m" remote set-head origin main > /dev/null
}
TASKS=docs/second-brain/wiki/_tasks
recf() { printf '%s/%s/%s.md' "$1" "$TASKS" "$2"; }               # <checkout> <key>
newkey() { printf '%s' "$OUT" | sed -n 's|^created .*/_tasks/\(.*\)\.md (task .*|\1|p'; }
# inforce <letter> <text>: the IDs of the unstruck entries of that letter, space-separated, sorted
inforce() { printf '%s\n' "$2" | LC_ALL=C sed -n "s/^- \\($1[0-9][0-9]*\\) $DOT .*/\\1/p" | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//'; }
struck() { printf '%s\n' "$2" | LC_ALL=C sed -n "s/^- ~~\\($1[0-9][0-9]*\\) .*/\\1/p" | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//'; }
# memcommit: runs the memory-commit line the last write printed (the "  git -C" line)
memcommit() { local c; c="$(printf '%s\n' "$OUT" | sed -n 's/^  \(git -C .*\)$/\1/p' | tail -1)"; [ -n "$c" ] && eval "$c" > /dev/null; }
crs() { LC_ALL=C tr -cd '\r' < "$1" | wc -c | tr -d ' '; }
# Shims first on PATH for the runs that need them (the variables are read by these shims only):
#   TASK_SHIM_SLEEP=<s>   mktemp sleeps <s> seconds before creating a .sumela-tmp. file (inside the lock)
#   TASK_SHIM_EDIT=<f>    cmp appends a line to <f> first (the compare-and-swap then sees a change)
#   TASK_SHIM_OWNER=<d>   cmp overwrites <d>/owner first (the lock is then no longer the run's)
#   TASK_SHIM_LSFAIL=1    git ls-files fails
SHIM="$WORK/shim"; mkdir -p "$SHIM"
printf '#!/bin/sh\ncase "$*" in *.sumela-tmp.*) [ -n "${TASK_SHIM_SLEEP:-}" ] && sleep "$TASK_SHIM_SLEEP" ;; esac\nexec %s "$@"\n' "$(command -v mktemp)" > "$SHIM/mktemp"
printf '#!/bin/sh\n[ -n "${TASK_SHIM_EDIT:-}" ] && printf "%%s\\n" "- edited by hand meanwhile" >> "$TASK_SHIM_EDIT"\n[ -n "${TASK_SHIM_OWNER:-}" ] && printf "1 other.example stolen\\n" > "$TASK_SHIM_OWNER/owner"\nexec %s "$@"\n' "$(command -v cmp)" > "$SHIM/cmp"
printf '#!/bin/sh\nif [ -n "${TASK_SHIM_LSFAIL:-}" ]; then for a in "$@"; do [ "$a" = ls-files ] && { echo "fatal: simulated ls-files failure" >&2; exit 128; }; done; fi\nexec %s "$@"\n' "$(command -v git)" > "$SHIM/git"
chmod +x "$SHIM/mktemp" "$SHIM/cmp" "$SHIM/git"

# ---------------------------------------------------------------------------------------------
echo "== t_template_file_equals_tool_text"
mkfx "$WORK/fx0" || { echo "FAIL: building the fixture"; exit 1; }
M0="$WORK/fx0/main"
same "the tool carries docs/second-brain/template/wiki/task.md.template verbatim" "$(cat "$REPO_ROOT/docs/second-brain/template/wiki/task.md.template")" "$(lib "$M0" _wt_template)"

# ---------------------------------------------------------------------------------------------
echo "== t_new_needs_dev_key"
git -C "$M0" config --unset sumela.devKey
T "$M0" new "Some task"
same "no sumela.devKey: exit 3" 3 "$RC"
has "...the fix names team key --detect, then team key --write <key>" "$ERR" "choose a key with the user (team key --detect proposes two), then run team key --write <key>"
has "...and that it guides --confirm when files of that key exist" "$ERR" "it asks you to confirm with the user that they are theirs (team key --write <key> --confirm)"
[ -d "$M0/$TASKS" ] && [ -n "$(ls -A "$M0/$TASKS" 2>/dev/null)" ] && bad "...nothing written" || ok "...nothing written"
git -C "$M0" config sumela.devKey 'Not A Key'
T "$M0" new "Some task"
same "a malformed sumela.devKey: exit 3" 3 "$RC"
git -C "$M0" config sumela.devKey dev-one

# ---------------------------------------------------------------------------------------------
echo "== t_new_slug_and_taken_key"
T "$M0" new "  ABC-123: Önbellek   katmanı, ağ zaman aşımı — İçerik Şema (PROJ-9)  "
same "new: exit 0" 0 "$RC"
K="$(newkey)"
same "the slug: folded, lowercased, ticket IDs dropped, at most 40 characters, cut at a dash" "$TODAY-onbellek-katmani-ag-zaman-asimi-icerik" "$K"
F="$(recf "$M0" "$K")"
has "the title is kept as given, spaces normalized" "$(cat "$F")" "title: ABC-123: Önbellek katmanı, ağ zaman aşımı — İçerik Şema (PROJ-9)"
has "...and the heading" "$(cat "$F")" "# Task — ABC-123: Önbellek katmanı, ağ zaman aşımı — İçerik Şema (PROJ-9)"
has "owner from user.name" "$(cat "$F")" "owner: Fixture Dev"
has "owner_key from sumela.devKey" "$(cat "$F")" "owner_key: dev-one"
same "created is a UTC stamp" 1 "$(grep -c "^created: ${TODAY}T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z$" "$F")"
same "the record is untracked" "" "$(git -C "$M0" ls-files -- "$TASKS")"
has "...and says it stays untracked until a branch exists" "$OUT" "untracked until the task has a branch"
before="$(cat "$F")"
T "$M0" new "Önbellek katmanı, ağ zaman aşımı — İçerik"
same "a key that exists: exit 3" 3 "$RC"
has "...proposes <key>-2" "$ERR" "--key $K-2"
same "...nothing changed" "$before" "$(cat "$F")"
T "$M0" new "Önbellek katmanı, ağ zaman aşımı — İçerik" --key "$K-2"
same "--key takes the proposal" "0 $K-2" "$RC $(newkey)"
T "$M0" new "ABC-12 XYZ-3"
same "a title of ticket IDs only: exit 2, --key named" 2 "$RC"
has "..." "$ERR" "pass --key"
# a key on a remote ref only is taken too
git -C "$M0" worktree add -q -b task/remote "$WORK/fx0/wt-remote" main
mkdir -p "$WORK/fx0/wt-remote/$TASKS" && printf -- '---\ntype: task\ntask: %s-remote-only\nstatus: active\n---\n' "$TODAY" > "$WORK/fx0/wt-remote/$TASKS/$TODAY-remote-only.md"
git -C "$WORK/fx0/wt-remote" add -A && git -C "$WORK/fx0/wt-remote" commit -qm remote && git -C "$WORK/fx0/wt-remote" push -q origin task/remote
git -C "$M0" worktree remove --force "$WORK/fx0/wt-remote" && git -C "$M0" branch -q -D task/remote
T "$M0" new "Remote only"
same "a key that only a remote-tracking ref has: exit 3" 3 "$RC"
has "...named as on that ref" "$ERR" "refs/remotes/origin/task/remote"
rm -f "$(recf "$M0" "$K-2")"

# ---------------------------------------------------------------------------------------------
echo "== t_untracked_pre_branch_record_found"
T "$M0" show --rules
same "on the base checkout, the one untracked record of mine is found (rule 3)" 0 "$RC"
same "...its rules: None in force (record <path>)" "None in force (record $TASKS/$K.md)" "$OUT"
T "$M0" list
has "list shows it" "$OUT" "$K $DOT active $DOT dev-one $DOT - $DOT"
DG "$M0"
has "the digest still finds the untracked pre-branch record (R1-21)" "$WORKS" "Applies when you work on $K (no branch yet)"
has "...and names the record to read" "$WORKS" "Then read $TASKS/$K.md first"

# ---------------------------------------------------------------------------------------------
echo "== t_ambiguous_current_exits_3_lists_candidates"
T "$M0" new "Second task"
K2="$(newkey)"
F2="$(recf "$M0" "$K2")"
b1="$(cat "$F")"; b2="$(cat "$F2")"
T "$M0" rule "never touch the generated files"
same "two pre-branch records: a write exits 3" 3 "$RC"
has "...asks which record" "$ERR" "which record?"
has "...lists the first candidate (key · status · branch · updated)" "$ERR" "  $K $DOT active $DOT - $DOT ${TODAY}T"
has "...and the second" "$ERR" "  $K2 $DOT active $DOT - $DOT ${TODAY}T"
same "...nothing changed" "$b1|$b2" "$(cat "$F")|$(cat "$F2")"
T "$M0" show
same "a read exits 3 too" 3 "$RC"
T "$M0" rule --task "$K2" "never touch the generated files"
same "--task settles it" "0 R1" "$RC $(inforce R "$(cat "$F2")")"
rm -f "$F2"

# ---------------------------------------------------------------------------------------------
echo "== t_payload_never_empty"
T "$M0" show --task "$K" --payload
same "no rules or decisions: every field filled" "TASK_KEY: $K
TASK_RECORD: $(gp "$M0")/$TASKS/$K.md
TASK_TOOL: $(gp "$TOOL_DIR")/sumela-wiki.sh
TASK_GROUND_RULES: None (record $(gp "$M0")/$TASKS/$K.md)
TASK_DECISIONS: None (record $(gp "$M0")/$TASKS/$K.md)
TASK_SOURCE: this checkout
TASK_COPIES: None" "$OUT"
T "$M0" show --task "$K" --decisions
same "--decisions: None, then the superseded count" "None (record $TASKS/$K.md)
superseded: 0" "$OUT"
T "$M0" show --task "$K" --handoff-block
same "--handoff-block: the heading, then None." "### Task Ground Rules $MDASH in force for this task (from $TASKS/$K.md)
None." "$OUT"
T "$M0" show --task 2026-01-01-no-such-task
same "a key with no copy: exit 3, \"no record\"" 3 "$RC"
has "..." "$ERR" "no record 2026-01-01-no-such-task"

# ---------------------------------------------------------------------------------------------
echo "== t_agent_rule_unconfirmed_until_confirm"
T "$M0" rule --by agent "keep the public API unchanged $MDASH callers depend on it"
same "an agent rule: exit 0, R1" "0" "$RC"
has "...says it is unconfirmed" "$OUT" "R1 is unconfirmed"
T "$M0" show --rules
same "--rules marks it" "- R1 $DOT $TODAY $DOT agent $DOT keep the public API unchanged $MDASH callers depend on it [unconfirmed: binds only once the user agrees; then task confirm R1]" "$OUT"
T "$M0" show --payload
has "--payload marks it" "$OUT" "[unconfirmed: binds only once the user agrees; then task confirm R1]"
T "$M0" confirm R1
same "confirm: exit 0" 0 "$RC"
T "$M0" show --rules
same "confirmed: user, no mark" "- R1 $DOT $TODAY $DOT user $DOT keep the public API unchanged $MDASH callers depend on it" "$OUT"
T "$M0" confirm R1
has "confirming again writes nothing" "$OUT" "already confirmed"
T "$M0" confirm R9
same "confirm an unknown ID: exit 3" 3 "$RC"

# ---------------------------------------------------------------------------------------------
echo "== t_loosening_rule_prints_reminder"
for w in "skip the slow suite for the importer" "Disable the lint step in CI" "no tests for the generated code" "merge without review when the build is green" "commit with --no-verify while bisecting"; do
  T "$M0" rule "$w"
  has "W24 reminder: $w" "$ERR" "W24: R"
  has "...asks for the user's fresh confirmation" "$ERR" "needs the user's fresh confirmation"
done
T "$M0" rule "keep the importer's output byte-stable"
hasnt "no loosening word: no reminder" "$ERR" "W24"

# ---------------------------------------------------------------------------------------------
echo "== t_idempotent_rule_and_decide"
cp "$F" "$WORK/idem.before"
T "$M0" rule "keep the importer's   output byte-stable  "
same "the same rule (spaces aside): exit 0" 0 "$RC"
has "...already recorded, nothing written" "$OUT" "already recorded"
same "...the file is unchanged" "$(cat "$WORK/idem.before")" "$(cat "$F")"
T "$M0" decide "one importer per format $MDASH simpler to test"
T "$M0" decide "one importer per format $MDASH simpler to test" --home "AD candidate (deferred)"
has "the same decision (another home): nothing written" "$OUT" "already recorded"
same "...one D1" "D1" "$(inforce D "$(cat "$F")")"
T "$M0" lift R7 "the user dropped it"
T "$M0" rule "keep the importer's output byte-stable"
same "re-adding a lifted rule's text: exit 3" 3 "$RC"
has "...names --reinstate" "$ERR" "--reinstate"
T "$M0" rule "keep the importer's output byte-stable" --reinstate
same "--reinstate adds it as a new rule" "0 R8" "$RC $(printf '%s' "$OUT" | sed -n 's/^\(R[0-9]*\): recorded.*/\1/p')"
T "$M0" note "the importer reads UTF-8 only"
T "$M0" prune N1 "moved to the topic page"
T "$M0" note "the importer reads UTF-8 only"
has "a pruned note's text again: nothing written" "$OUT" "already recorded"
T "$M0" question "does the importer need a dry run?"
T "$M0" question "does the importer need a dry run?"
has "a question twice: nothing written" "$OUT" "already recorded"

# ---------------------------------------------------------------------------------------------
echo "== t_rules_and_decisions_never_deleted_only_struck / t_strike_keeps_full_text"
cp "$F" "$WORK/strike.before"
R2line="$(grep "^- R2 $DOT " "$F")"; D1line="$(grep "^- D1 $DOT " "$F")"; Q1line="$(grep "^- Q1 $DOT " "$F")"
T "$M0" lift R2 "the CI step came back"
same "lift: exit 0" 0 "$RC"
same "the struck rule keeps the full entry text" "- ~~${R2line#- }~~ $MDASH lifted $TODAY: the CI step came back" "$(grep "^- ~~R2 " "$F")"
T "$M0" decide "two importers share one reader $MDASH less code"
T "$M0" supersede D1 --by D2 "one reader is enough"
same "supersede: exit 0" 0 "$RC"
same "the superseded decision keeps its full text, with a pointer" "- ~~${D1line#- }~~ $MDASH superseded by D2 ($TODAY): one reader is enough" "$(grep "^- ~~D1 " "$F")"
T "$M0" resolve Q1 "no; the tests cover it"
same "resolve: keeps the question, struck" "- ~~${Q1line#- }~~ $MDASH resolved $TODAY: no; the tests cover it" "$(grep "^- ~~Q1 " "$F")"
missing=""
while IFS= read -r l; do
  case "$l" in "- "[RDQN]*) id="${l#- }"; id="${id%% *}"; grep -q "^- \(~~\)\{0,1\}$id[ ~]" "$F" || missing="$missing $id" ;; esac
done < "$WORK/strike.before"
same "every entry ID before is still there" "" "$missing"
same "no entry line was dropped (count of entries never falls)" 1 "$( [ "$(grep -c '^- ' "$F")" -ge "$(grep -c '^- ' "$WORK/strike.before")" ] && echo 1)"
T "$M0" lift R2 "again"
has "lifting a struck rule: nothing written" "$OUT" "already struck"
T "$M0" supersede D2 --by D1 "back"
same "superseding by a struck decision: exit 3" 3 "$RC"
T "$M0" show --decisions
same "--decisions: in force only, then the count" "- D2 $DOT $TODAY $DOT user $DOT two importers share one reader $MDASH less code $ARROW task
superseded: 1" "$OUT"
T "$M0" home D2 AD-12
same "home rewrites the home in place" "- D2 $DOT $TODAY $DOT user $DOT two importers share one reader $MDASH less code $ARROW AD-12" "$(grep "^- D2 " "$F")"
T "$M0" home D2 "somewhere"
same "home: an unknown home is a usage error" 2 "$RC"

# ---------------------------------------------------------------------------------------------
echo "== t_secret_shape_refused"
cp "$F" "$WORK/secret.before"
for s in "the key is -----BEGIN RSA PRIVATE KEY----- in the vault" "use AKIAABCDEFGHIJKLMNOP for the bucket" \
         "clone https://builder:hunter2@git.example.com/x.git" "set PASSWORD=hunter2 in the job" "token=abc123 works" "keep secret=xyz123"; do
  T "$M0" rule "$s"
  same "refused (exit 3): ${s%% *}..." 3 "$RC"
  has "...reference the secret by name and location" "$ERR" "reference the secret by name and location"
done
T "$M0" lift R3 "see AKIAABCDEFGHIJKLMNOP"
same "a secret in a reason: exit 3" 3 "$RC"
same "...nothing changed" "$(cat "$WORK/secret.before")" "$(cat "$F")"
T "$M0" rule "rotate the deploy token through the vault entry ci/deploy"
same "a secret named by location is fine" 0 "$RC"

# ---------------------------------------------------------------------------------------------
echo "== t_missing_heading_write_fails_exit1"
cp "$F" "$WORK/heading.keep"
grep -v '^## Task Decisions$' "$WORK/heading.keep" > "$F"
cp "$F" "$WORK/heading.before"
T "$M0" decide "a decision with nowhere to go"
same "the section heading is missing: exit 1" 1 "$RC"
has "...the write did not land" "$ERR" "write did not land"
has "...in the one-line form" "$ERR" "sumela-wiki: task failed to run ("
same "...the file is unchanged" "$(cat "$WORK/heading.before")" "$(cat "$F")"
ls -a "$M0/$TASKS" | grep -q 'sumela-tmp\|sumela-lock' && bad "...no temporary file or lock left" || ok "...no temporary file or lock left"
cp "$WORK/heading.keep" "$F"

# ---------------------------------------------------------------------------------------------
echo "== t_guard_refuses_a_lost_line"
T "$M0" new "Guarded task"
KG="$(newkey)"; FG="$(recf "$M0" "$KG")"
git -C "$M0" worktree add -q -b task/guard "$WORK/fx0/wt-guard" main
T "$M0" attach --task "$KG" --worktree "$WORK/fx0/wt-guard"
FGW="$(recf "$WORK/fx0/wt-guard" "$KG")"
# a hand edit put a second line into this branch's block: continue would drop it, so it refuses
awk -v d="$DOT" '{ print } /^### task\/guard$/ { getline; print; print "- 2026-01-01T00:00:00Z " d " a stray line " d " checkpoint: -" }' "$FGW" > "$WORK/g" && cp "$WORK/g" "$FGW"
cp "$FGW" "$WORK/guard.before"
T "$WORK/fx0/wt-guard" continue "next: the parser"
same "a write that would drop a line it does not own: exit 1" 1 "$RC"
has "...names the line" "$ERR" "would lose: - 2026-01-01T00:00:00Z"
same "...nothing written" "$(cat "$WORK/guard.before")" "$(cat "$FGW")"
T "$WORK/fx0/wt-guard" rule --task "$KG" "a rule that a bad merge doubled"
grep "^- R1 $DOT " "$FGW" | sed 's/^- /- ~~/; s/$/~~ '"$MDASH"' lifted 2026-01-01: on the other branch/' > "$WORK/dup"
awk -v f="$WORK/dup" '{ print } /^## Task Ground Rules$/ { while ((getline l < f) > 0) print l }' "$FGW" > "$WORK/g" && cp "$WORK/g" "$FGW"
cp "$FGW" "$WORK/dup.before"
T "$WORK/fx0/wt-guard" lift R1 --task "$KG" "lifted here too"
same "an ID that appears twice (struck and not): a strike refuses, exit 3" 3 "$RC"
has "...naming the repair" "$ERR" "R1 appears 2 times"
same "...nothing written" "$(cat "$WORK/dup.before")" "$(cat "$FGW")"
git -C "$M0" worktree remove --force "$WORK/fx0/wt-guard"

# ---------------------------------------------------------------------------------------------
echo "== t_write_to_done_record_reopens"
T "$M0" close "$K" --promoted D2 --retired "R1,R4" --carried -
same "close without --promoted IDs that exist... (- is not an ID): exit 2" 2 "$RC"
T "$M0" close "$K" --promoted D2 --retired "R1,R4"
same "close: exit 0" 0 "$RC"
has "...status done" "$(cat "$F")" "status: done"
has "...a Close-out line" "$(cat "$F")" " $DOT done $DOT promoted: D2 $DOT retired: R1, R4 $DOT carried: -"
has "...the memory-commit command" "$OUT" "commit -m 'docs(memory): close $K' -- $TASKS/$K.md"
T "$M0" session docs/second-brain/wiki/session-summaries/2026-01-01-closing.md --task "$K"
has "a session line after the close does not reopen it" "$(cat "$F")" "status: done"
T "$M0" rule --task "$K" "a late rule"
same "a write to a done record: exit 0" 0 "$RC"
has "...reopens it" "$(cat "$F")" "status: active"
has "...with a Close-out reopened line" "$(cat "$F")" " $DOT reopened $DOT promoted: - $DOT retired: - $DOT carried: -"
has "...and says so" "$OUT" "reopened $K"
T "$M0" close "$K" --promoted R99
same "close with an unknown ID: exit 3" 3 "$RC"
T "$M0" close
same "close without a key: exit 2 (never guessed)" 2 "$RC"

# ---------------------------------------------------------------------------------------------
echo "== t_close_set_and_handover"
T "$M0" set --task "$K" --spec docs/second-brain/artifacts/specs/2026-01-01-x-design.md --plan docs/second-brain/artifacts/plans/2026-01-01-x-plan.md
same "set --spec --plan: exit 0" 0 "$RC"
has "...spec" "$(cat "$F")" "spec: docs/second-brain/artifacts/specs/2026-01-01-x-design.md"
has "...plan" "$(cat "$F")" "plan: docs/second-brain/artifacts/plans/2026-01-01-x-plan.md"
has "...a missing file is named, not refused" "$ERR" "does not exist in this checkout"
T "$M0" show --task "$K" --json
has "--json carries spec" "$OUT" "\"spec\": \"docs/second-brain/artifacts/specs/2026-01-01-x-design.md\""
has "--json carries the IDs" "$OUT" "\"superseded\": [\"D1\"]"
T "$M0" set --task "$K" --status done
same "set --status done is close's: exit 2" 2 "$RC"
T "$M0" set --task "$K" --status paused
has "set --status paused" "$(cat "$F")" "status: paused"
T "$M0" set --task "$K" --spec /etc/passwd
same "an absolute path: exit 2" 2 "$RC"
T "$M0" set --task "$K" --owner dev-two
has "--owner hands the task over" "$(cat "$F")" "owner_key: dev-two"
has "...and says from whom" "$OUT" "handed over from dev-one"
T "$M0" set --task "$K" --owner dev-one
T "$M0" set --task "$K" --status active

# ---------------------------------------------------------------------------------------------
echo "== t_paused_record_resolves / t_handoff_does_not_pause"
T "$M0" set --status paused
same "a paused pre-branch record resolves on the base checkout" 0 "$RC"
T "$M0" show --rules
same "...for a read" 0 "$RC"
T "$M0" rule "paused records still take rules"
same "...and for a write" 0 "$RC"
T "$M0" set --status active
T "$M0" note "handoff note: the parser is half done"
T "$M0" show --handoff-block
T "$M0" session docs/second-brain/wiki/session-summaries/2026-01-02-handoff.md
has "handoff writes (note, show --handoff-block, session) leave it active" "$(cat "$F")" "status: active"
T "$M0" session docs/second-brain/wiki/session-summaries/2026-01-02-handoff.md
has "the same session twice: nothing written" "$OUT" "already in"

# ---------------------------------------------------------------------------------------------
echo "== t_first_write_on_branch_auto_attaches"
mkfx "$WORK/fx1" || { echo "FAIL: building a fixture"; exit 1; }
M1="$WORK/fx1/main"
T "$M1" new "Branch task"
K1="$(newkey)"; F1="$(recf "$M1" "$K1")"
git -C "$M1" switch -q -c task/first
T "$M1" rule "only the parser changes"
same "the first write on a task branch: exit 0" 0 "$RC"
has "...attaches the untracked pre-branch record (rule 2)" "$(cat "$F1")" "### task/first"
has "...and says so, with the setup commit" "$OUT" "attached $K1 to branch task/first (the first write on this branch)"
has "...the setup memory commit" "$OUT" "commit -m 'docs(memory): attach $K1'"
T "$M1" rule "and the lexer"
hasnt "the second write finds it by its block (rule 1) and attaches nothing" "$OUT" "attached"
same "one block for the branch" 1 "$(grep -c '^### task/first$' "$F1")"
T "$M1" continue "next: the lexer tests"
same "continue replaces this branch's line" 1 "$(sed -n '/^### task\/first$/,/^$/p' "$F1" | grep -c "^- .* $DOT next: the lexer tests $DOT checkpoint: -$")"
same "...and keeps one line in the block" 2 "$(sed -n '/^### task\/first$/,/^$/p' "$F1" | grep -c .)"
T "$M1" new "Another task on this branch"
KB="$(newkey)"
has "new on a task branch: the record gets the branch's block" "$(cat "$(recf "$M1" "$KB")")" "### task/first"
has "...and the setup memory commit is printed" "$OUT" "commit -m 'docs(memory): attach $KB'"
cp "$F1" "$WORK/two.before"
T "$M1" rule "which one?"
same "two records with this branch's block: a write exits 3" 3 "$RC"
has "...naming both" "$ERR" "2 active or paused records have a Continue Point block for branch task/first"
same "...nothing changed" "$(cat "$WORK/two.before")" "$(cat "$F1")"
rm -f "$(recf "$M1" "$KB")"
git -C "$M1" add -- "$TASKS/$K1.md" && git -C "$M1" commit -qm "docs(memory): attach $K1" -- "$TASKS/$K1.md"
git -C "$M1" switch -q main
T "$M1" continue "next: on the base"
same "continue on a base checkout: exit 3" 3 "$RC"

# ---------------------------------------------------------------------------------------------
echo "== t_attach_before_cd_finds_record_in_main"
T "$M1" new "Worktree task"
K3="$(newkey)"
git -C "$M1" worktree add -q -b task/wt "$WORK/fx1/wt" main
T "$M1" attach --worktree "$WORK/fx1/wt"
same "attach --worktree from the main checkout: exit 0 (found by resolution)" 0 "$RC"
F3="$(recf "$WORK/fx1/wt" "$K3")"
[ -f "$F3" ] && ok "...the record is in the worktree" || bad "...the record is in the worktree"
[ -e "$(recf "$M1" "$K3")" ] && bad "...and gone from the main checkout (moved)" || ok "...and gone from the main checkout (moved)"
has "...with the worktree branch's block" "$(cat "$F3")" "### task/wt"
has "...the setup commit names the worktree" "$OUT" "git -C $(gp "$WORK/fx1/wt") add -- $TASKS/$K3.md && git -C $(gp "$WORK/fx1/wt") commit -m 'docs(memory): attach $K3' -- $TASKS/$K3.md"
memcommit
same "...and it commits only the record" "$TASKS/$K3.md" "$(git -C "$WORK/fx1/wt" show --name-only --format= HEAD)"
T "$WORK/fx1/wt" show --rules
same "in the worktree, rule 1 finds it" 0 "$RC"
T "$M1" attach --task "$K3" --worktree "$WORK/fx1/wt"
has "attach again: nothing written" "$OUT" "already attached"
# a branch and a worktree path with a bidi control in the name: printed as "?", never raw
BIDI="$(printf '\342\200\256')"; git -C "$M1" worktree add -q -b "task/b${BIDI}x" "$WORK/fx1/b${BIDI}x" main
T "$M1" attach --task "$K3" --branch "task/b${BIDI}x"; same "attach to a branch with a bidi control in its name: exit 0" 0 "$RC"
has "...the success line names it, made safe" "$(printf '%s\n' "$OUT" | sed 1q)" "$K3: attached to task/b?x in "
hasnt "...with no raw bidi control in that line" "$(printf '%s\n' "$OUT" | sed 1q)" "$BIDI"
T "$M1" attach --task "$K3" --branch "task/b${BIDI}x"; hasnt "...nor in the one for a second attach" "$(printf '%s\n' "$OUT" | sed 1q)" "$BIDI"
git -C "$M1" worktree remove --force "$WORK/fx1/b${BIDI}x"; git -C "$M1" branch -q -D "task/b${BIDI}x"
T "$M1" attach --task "$K3" --branch main
same "attach to a base: exit 3" 3 "$RC"
T "$M1" attach --task "$K3" --branch task/nowhere
same "attach to a branch checked out nowhere: exit 3" 3 "$RC"
T "$M1" attach --task "$K3" --worktree "$WORK"
same "attach to a directory that is no worktree: exit 3" 3 "$RC"
T "$M1" rule --task "$K3" "a rule written from the main checkout"
same "a --task write where the record is not: exit 3, naming attach" 3 "$RC"
has "..." "$ERR" "task attach --task $K3"

# ---------------------------------------------------------------------------------------------
echo "== t_ids_unique_across_local_and_remote_refs"
git -C "$M1" worktree add -q -b task/remote-ids "$WORK/fx1/wt-r" main
mkdir -p "$WORK/fx1/wt-r/$TASKS" && cp "$F3" "$WORK/fx1/wt-r/$TASKS/"
printf -- '- R5 %s 2026-01-03 %s user %s a rule only on a pushed branch\n' "$DOT" "$DOT" "$DOT" > "$WORK/ins"
awk -v f="$WORK/ins" '{ print } /^## Task Ground Rules$/ { while ((getline l < f) > 0) print l }' "$WORK/fx1/wt-r/$TASKS/$K3.md" > "$WORK/x" && cp "$WORK/x" "$WORK/fx1/wt-r/$TASKS/$K3.md"
git -C "$WORK/fx1/wt-r" add -A && git -C "$WORK/fx1/wt-r" commit -qm ids && git -C "$WORK/fx1/wt-r" push -q origin task/remote-ids
git -C "$M1" worktree remove --force "$WORK/fx1/wt-r" && git -C "$M1" branch -q -D task/remote-ids
T "$WORK/fx1/wt" rule "a rule after the pushed R5"
same "the next ID is past a rule seen only on a remote-tracking ref" R6 "$(printf '%s' "$OUT" | sed -n 's/^\(R[0-9]*\): recorded.*/\1/p')"
printf -- '- ~~R11~~ %s archive/tasks/%s-1.md\n' "$ARROW" "$K3" > "$WORK/ins"
awk -v f="$WORK/ins" '{ print } /^## Task Ground Rules$/ { while ((getline l < f) > 0) print l }' "$F3" > "$WORK/x" && cp "$WORK/x" "$F3"
T "$WORK/fx1/wt" rule "a rule after a compacted stub"
same "a compacted stub keeps its ID reserved" R12 "$(printf '%s' "$OUT" | sed -n 's/^\(R[0-9]*\): recorded.*/\1/p')"
T "$WORK/fx1/wt" decide "decisions count on their own"
same "...each letter on its own" D1 "$(printf '%s' "$OUT" | sed -n 's/^\(D[0-9]*\): recorded.*/\1/p')"

# ---------------------------------------------------------------------------------------------
echo "== t_q6_continuity"
mkfx "$WORK/q6" || { echo "FAIL: building the Q6 fixture"; exit 1; }
QM="$WORK/q6/main"
# S1: the main checkout, on the base, no branch yet
T "$QM" new "Q6 continuity task"
QK="$(newkey)"
T "$QM" rule "R1 text: keep the old endpoint"
T "$QM" rule "R2 text: no schema change"
T "$QM" decide "D1 text: cache in memory"
same "S1: R1, R2 and D1 in the untracked record" "R1 R2|D1" "$(inforce R "$(cat "$(recf "$QM" "$QK")")")|$(inforce D "$(cat "$(recf "$QM" "$QK")")")"
# S2: attach --worktree A, run from the main checkout; then work in A
git -C "$QM" worktree add -q -b task/a "$WORK/q6/wtA" main
T "$QM" attach --worktree "$WORK/q6/wtA"
same "S2: attach --worktree A from the main checkout" 0 "$RC"
memcommit || bad "S2: the setup commit ran"
A="$WORK/q6/wtA"
T "$A" lift R1 "the endpoint was removed upstream"
T "$A" rule "R3 text: feature flag stays off"
T "$A" decide "D2 text: keep the cache per request"
T "$A" continue "next: wire the flag"
T "$A" show --handoff-block
HB="$OUT"
same "S2: the handoff block holds R2 and R3 in force" "R2 R3" "$(inforce R "$HB")"
same "...and R1, lifted today, struck" "R1" "$(struck R "$HB")"
git -C "$A" add -- "$TASKS/$QK.md" && git -C "$A" commit -qm "docs(memory): handoff" -- "$TASKS/$QK.md"
# S3: a follow-up branch B from the base; the key comes from the pasted handoff block
PK="$(printf '%s\n' "$HB" | sed -n 's|^### Task Ground Rules .* (from .*/_tasks/\(.*\)\.md)$|\1|p')"
same "S3: the pasted handoff block names the record" "$QK" "$PK"
git -C "$QM" worktree add -q -b task/b "$WORK/q6/wtB" main
B="$WORK/q6/wtB"
sleep 1    # A's last continue line and B's attach line in one second would be a tie, which no session makes
T "$B" attach --task "$PK" --branch task/b
same "S3: attach --branch B copies the newest visible version" 0 "$RC"
has "...from A's worktree" "$OUT" "copied from worktree $(gp "$A")/$TASKS/$QK.md"
memcommit
T "$B" rule "R4 text: log every cache miss"
T "$B" decide "D3 text: cache per tenant"
T "$B" supersede D1 --by D3 "per tenant replaces in memory"
same "S3: the IDs continue across the copies (R4, D3)" "R2 R3 R4|D2 D3" "$(inforce R "$(cat "$(recf "$B" "$QK")")")|$(inforce D "$(cat "$(recf "$B" "$QK")")")"
git -C "$B" add -- "$TASKS/$QK.md" && git -C "$B" commit -qm "docs(memory): session" -- "$TASKS/$QK.md"
# S4b from the main checkout, which has no copy: B wrote last, the same day; tier 1 (both are live
# worktrees), the same date, then the file's mtime: B's copy binds [R1-19 review 3: B1]
T "$QM" show --task "$QK" --payload
same "S4b from main: B's rules in force exactly {R2, R3, R4}" "R2 R3 R4" "$(inforce R "$(printf '%s\n' "$OUT" | sed -n '/^TASK_GROUND_RULES:/,/^TASK_DECISIONS/p')")"
same "...B's decisions exactly {D2, D3}" "D2 D3" "$(inforce D "$(printf '%s\n' "$OUT" | sed -n '/^TASK_DECISIONS:/,/^TASK_SOURCE/p')")"
hasnt "...D1 never current" "$OUT" "- D1 $DOT"
has "...TASK_SOURCE names B, and that copies differ (C1, F4)" "$OUT" "TASK_SOURCE: worktree $(gp "$B") (this checkout has no copy; copies differ $MDASH choose with --copy)"
has "...TASK_COPIES counts both ways: A lacks R4 and D3, and holds D1 in force" "$OUT" "TASK_COPIES: 3 differences on worktree $(gp "$A"), task/a $MDASH task show --task $QK --copies"
has "...R4 only in the copy shown" "$ERR" "on worktree $(gp "$A"), task/a: R4 only in the copy shown"
has "...D1 still in force there (the copy shown is not this checkout's)" "$ERR" "D1 still in force there"
has "...the notice says which copy and why" "$ERR" "this checkout has no copy; reading the copy on worktree $(gp "$B") (a live worktree)"
T "$QM" show --task "$QK" --rules
same "...R1 struck" "R2 R3 R4|R1" "$(inforce R "$OUT")|$(struck R "$OUT")"
T "$B" show --payload
same "S4b from B: the same sets" "R2 R3 R4|D2 D3" "$(inforce R "$(printf '%s\n' "$OUT" | sed -n '/^TASK_GROUND_RULES:/,/^TASK_DECISIONS/p')")|$(inforce D "$(printf '%s\n' "$OUT" | sed -n '/^TASK_DECISIONS:/,/^TASK_SOURCE/p')")"
has "...TASK_SOURCE: this checkout" "$OUT" "TASK_SOURCE: this checkout"
has "...TASK_COPIES: None, A's copy only behind B's [R1-19 review 5]" "$OUT" "TASK_COPIES: None"
hasnt "...no notice of what B holds and A lacks" "$ERR" "only in the copy shown"
T "$B" show --rules
same "...R1 struck" "R1" "$(struck R "$OUT")"
hasnt "...no (copies: ...) line in --rules" "$OUT" "(copies:"
T "$B" show --handoff-block
hasnt "...nor in --handoff-block" "$OUT" "(copies:"
T "$B" show --open-items
hasnt "...nor in --open-items" "$OUT" "(copies:"
T "$B" show --json
has "...--json: copy_differences 0" "$OUT" "\"copy_differences\": 0,"
git -C "$A" add -A -- "$TASKS" > /dev/null 2>&1; git -C "$A" commit -qm "docs(memory): a" -- "$TASKS/$QK.md" > /dev/null 2>&1
DG "$QM"
has "S4a: on the base, the digest's block is labelled with the task (R1-21)" "$WORKS" "Applies when you work on $QK (branch task/b, worktree "
same "...exactly {R2, R3, R4} in force, R1 struck, decision headlines exactly {D2, D3}" "R2 R3 R4|R1|D2 D3" "$(inforce R "$WORKS")|$(struck R "$WORKS")|$(inforce D "$WORKS")"
hasnt "...D1 never as current" "$OUT" "- D1 $DOT"
hasnt "...never IN FORCE on a base" "$OUT" "IN FORCE"
# (the digest names the whole path when it is short enough: TMPDIR's length decides)
case "$WORKS" in
  *"Then read, in that worktree, $TASKS/$QK.md first"*|*"Then read "*"/${B##*/}/$TASKS/$QK.md first"*) ok "...the source is B's copy: the path to read is B's" ;;
  *) bad "...the source is B's copy: the path to read is B's (in '$WORKS')" ;;
esac
has "...and it says that A's copy differs, and how to see it" "$WORKS" "(copies: another one differs, on task/a $MDASH task show --task $QK --copies)"
# S4b: after git worktree add into B
git -C "$QM" worktree remove "$B"
git -C "$QM" worktree add -q "$WORK/q6/wtB2" task/b
B2="$WORK/q6/wtB2"
T "$B2" show --task "$QK" --payload
same "S4b: task show --payload: rules in force exactly {R2, R3, R4}" "R2 R3 R4" "$(inforce R "$(printf '%s\n' "$OUT" | sed -n '/^TASK_GROUND_RULES:/,/^TASK_DECISIONS/p')")"
same "...decisions in force exactly {D2, D3}" "D2 D3" "$(inforce D "$(printf '%s\n' "$OUT" | sed -n '/^TASK_DECISIONS:/,$p')")"
hasnt "...R1 never in force" "$OUT" "- R1 $DOT"
hasnt "...D1 never current" "$OUT" "- D1 $DOT"
has "...TASK_RECORD is B's copy" "$OUT" "TASK_RECORD: $(gp "$B2")/$TASKS/$QK.md"
T "$B2" show --rules
same "S4b: without --task, B's block finds the record (rule 1)" "R2 R3 R4|R1" "$(inforce R "$OUT")|$(struck R "$OUT")"
DG "$B2" --branch
has "S4b: digest --branch in B: Your current task (R1-21)" "$WORKS" "Your current task $QK $MDASH read $TASKS/$QK.md before the first edit"
same "...the same exact sets" "R2 R3 R4|R1|D2 D3" "$(inforce R "$WORKS")|$(struck R "$WORKS")|$(inforce D "$WORKS")"
# S4c: after a compaction the session knows only the contract's instruction: a fresh process, in B,
# with nothing but the command
OUT="$( cd "$B2" && env -i PATH="$PATH" HOME="$HOME" SYSTEMROOT="${SYSTEMROOT:-}" LOCALAPPDATA="${LOCALAPPDATA:-}" TMPDIR="$TMPDIR" XDG_STATE_HOME="$XDG_STATE_HOME" GIT_CONFIG_GLOBAL="${GIT_CONFIG_GLOBAL:-}" GIT_CONFIG_NOSYSTEM=1 "$SH" "$TOOL" digest --branch 2> /dev/null)"
same "S4c: after a simulated compaction, digest --branch restores the same sets (R1-21)" "R2 R3 R4|R1|D2 D3" "$(inforce R "$OUT")|$(struck R "$OUT")|$(inforce D "$OUT")"
# merging A and B into the base, in either order: the record is new on both branches, so the second
# merge is git's add/add conflict, which R1-19b's task merge --resolve settles
QPRE="$(git -C "$QM" rev-parse HEAD)"
QF="$(recf "$QM" "$QK")"
git -C "$QM" merge -q --no-ff -m "Merge task/a" task/a > "$WORK/q6.merge" 2>&1
same "merging A into the base first: clean" 0 "$?"
same "...the base's record holds A's version (R2, R3 in force; R1 struck; D1, D2)" "R2 R3|R1|D1 D2" "$(inforce R "$(cat "$QF")")|$(struck R "$(cat "$QF")")|$(inforce D "$(cat "$QF")")"
if git -C "$QM" merge -q --no-ff -m "Merge task/b" task/b > "$WORK/q6.merge" 2>&1; then
  ok "merging B too: clean"
else
  same "merging B then conflicts (add/add: the record is new on both branches), as the plan expects" 1 "$(grep -c 'CONFLICT (add/add)' "$WORK/q6.merge")"
  T "$QM" merge --resolve
  same "...task merge --resolve settles it (R1-19b)" 0 "$RC"
  git -C "$QM" commit -qm "Merge task/b" > /dev/null 2>&1
  same "...the user commits the merge" 0 "$?"
fi
same "A then B: R1-R4 and D1-D3 in their final states" "R2 R3 R4|R1|D2 D3|D1" "$(inforce R "$(cat "$QF")")|$(struck R "$(cat "$QF")")|$(inforce D "$(cat "$QF")")|$(struck D "$(cat "$QF")")"
same "...and both branches' Continue Point blocks" "### task/a|### task/b" "$(grep '^### ' "$QF" | tr '\n' '|' | sed 's/|$//')"
T "$QM" verify-merge "$QPRE..HEAD"
same "...verify-merge over both merges: nothing lost" "0|" "$RC|$OUT"
cp "$QF" "$WORK/q6.ab"
git -C "$QM" reset -q --hard "$QPRE"
git -C "$QM" merge -q --no-ff -m "Merge task/b" task/b > "$WORK/q6.merge" 2>&1
same "B into the base first: clean" 0 "$?"
if git -C "$QM" merge -q --no-ff -m "Merge task/a" task/a > "$WORK/q6.merge" 2>&1; then ok "merging A too: clean"
else T "$QM" merge --resolve; same "...then A: task merge --resolve settles it" 0 "$RC"; git -C "$QM" commit -qm "Merge task/a" > /dev/null 2>&1; fi
same "B then A: the same final states" "R2 R3 R4|R1|D2 D3|D1" "$(inforce R "$(cat "$QF")")|$(struck R "$(cat "$QF")")|$(inforce D "$(cat "$QF")")|$(struck D "$(cat "$QF")")"
same "...the same entry lines and blocks, line for line, as A then B" "$(grep '^- \|^### ' "$WORK/q6.ab")" "$(grep '^- \|^### ' "$QF")"

# ---------------------------------------------------------------------------------------------
echo "== t_two_prs_one_task"
mkfx "$WORK/pr" || { echo "FAIL: building a fixture"; exit 1; }
PM="$WORK/pr/main"
T "$PM" new "Two PR task"
PRK="$(newkey)"
T "$PM" rule "R1: never drop a column"
T "$PM" rule "R2: migrations run online"
git -C "$PM" worktree add -q -b task/p1 "$WORK/pr/p1" main
T "$PM" attach --worktree "$WORK/pr/p1"
memcommit
T "$WORK/pr/p1" decide "D1: one migration per PR"
T "$WORK/pr/p1" continue "next: the second PR"
git -C "$WORK/pr/p1" add -- "$TASKS/$PRK.md" && git -C "$WORK/pr/p1" commit -qm "docs(memory): handoff" -- "$TASKS/$PRK.md"
git -C "$PM" merge -q --no-ff -m "Merge PR 1" task/p1
has "after the first PR merged, the record on the base stays active" "$(cat "$(recf "$PM" "$PRK")")" "status: active"
git -C "$PM" worktree add -q -b task/p2 "$WORK/pr/p2" main
T "$WORK/pr/p2" show --task "$PRK" --rules
same "the session on the second PR's branch sees every rule" "R1 R2" "$(inforce R "$OUT")"
T "$WORK/pr/p2" attach --task "$PRK"
same "attach on the second branch: the copy there is kept, its block added" 0 "$RC"
memcommit
T "$WORK/pr/p2" rule "R3: the second PR adds the index"
same "...rule 1 now, R3 next" "R1 R2 R3" "$(inforce R "$(cat "$(recf "$WORK/pr/p2" "$PRK")")")"
# meanwhile the first branch goes on (another PR from it): its own block and a decision
T "$WORK/pr/p1" decide "D2: the index is built concurrently"
T "$WORK/pr/p1" continue "next: the third PR"
git -C "$WORK/pr/p1" add -- "$TASKS/$PRK.md" && git -C "$WORK/pr/p1" commit -qm "docs(memory): p1" -- "$TASKS/$PRK.md"
git -C "$WORK/pr/p2" add -- "$TASKS/$PRK.md" && git -C "$WORK/pr/p2" commit -qm "docs(memory): p2" -- "$TASKS/$PRK.md"
PRE="$(git -C "$PM" rev-parse HEAD)"
git -C "$PM" merge -q --no-ff -m "Merge PR 2" task/p2 > "$WORK/pr.merge" 2>&1; r2=$?
git -C "$PM" merge -q --no-ff -m "Merge PR 3" task/p1 >> "$WORK/pr.merge" 2>&1; r3=$?
same "two branches that changed different sections and their own blocks merge clean in git" "0 0" "$r2 $r3"
PF="$(recf "$PM" "$PRK")"
same "...the record holds R1-R3 and D1-D2" "R1 R2 R3|D1 D2" "$(inforce R "$(cat "$PF")")|$(inforce D "$(cat "$PF")")"
same "...and both Continue Point blocks" 2 "$(grep -c '^### task/p[12]$' "$PF")"
has "...p1's newest line" "$(cat "$PF")" "next: the third PR"
grep -q '^<<<<<<<\|^>>>>>>>' "$PF" && bad "...no conflict markers" || ok "...no conflict markers"
cp "$PF" "$WORK/order1"
git -C "$PM" reset -q --hard "$PRE"
git -C "$PM" merge -q --no-ff -m "Merge PR 3" task/p1 > "$WORK/pr.merge" 2>&1; r3=$?
git -C "$PM" merge -q --no-ff -m "Merge PR 2" task/p2 >> "$WORK/pr.merge" 2>&1; r2=$?
same "the other merge order: clean too" "0 0" "$r3 $r2"
same "...and the same record" "$(cat "$WORK/order1")" "$(cat "$PF")"

# ---------------------------------------------------------------------------------------------
echo "== t_new_from_carries"
T "$PM" new "Follow-up of the two PR task" --from "$PRK" --except R2
same "new --from: exit 0" 0 "$RC"
FK="$(newkey)"; FF="$(recf "$PM" "$FK")"
same "the in-force rules and decisions carried, renumbered, R2 left out" "R1 R2|D1 D2" "$(inforce R "$(cat "$FF")")|$(inforce D "$(cat "$FF")")"
has "...with a backlink" "$(cat "$FF")" "- R1 $DOT $TODAY $DOT user $DOT R1: never drop a column (from $PRK R1)"
has "...R3 became R2" "$(cat "$FF")" "R3: the second PR adds the index (from $PRK R3)"
T "$PM" new "Another follow-up" --from "$PRK" --except R9
same "--except an ID that is not there: exit 3" 3 "$RC"

# ---------------------------------------------------------------------------------------------
echo "== t_continue_points_at_checkpoint"
mkdir -p "$WORK/pr/p2/docs/second-brain/artifacts/plans"
printf '# Plan\n\nTask 1.\n\n> **[CHECKPOINT 2026-01-05]:** task 1 done.  \n\nTask 2.\n\n> **[CHECKPOINT 2026-01-06]:** task 2 started.\n' > "$WORK/pr/p2/docs/second-brain/artifacts/plans/2026-01-04-x-plan.md"
T "$WORK/pr/p2" set --plan docs/second-brain/artifacts/plans/2026-01-04-x-plan.md
T "$WORK/pr/p2" continue "next: task 2"
has "continue points at the plan's last [CHECKPOINT]" "$(cat "$(recf "$WORK/pr/p2" "$PRK")")" " $DOT next: task 2 $DOT checkpoint: docs/second-brain/artifacts/plans/2026-01-04-x-plan.md [CHECKPOINT 2026-01-06]"

# ---------------------------------------------------------------------------------------------
echo "== t_list"
T "$PM" list --mine
has "list --mine shows the follow-up" "$OUT" "$FK $DOT active $DOT dev-one $DOT - $DOT"
has "...and the two-PR task in its newest copy (p2's worktree or p1's)" "$OUT" "$PRK $DOT active $DOT dev-one $DOT task/p1,task/p2 $DOT"
git -C "$PM" config --unset sumela.devKey
T "$PM" list --mine
same "list --mine without a dev key: exit 3" 3 "$RC"
git -C "$PM" config sumela.devKey dev-one

# ---------------------------------------------------------------------------------------------
echo "== t_lock_per_key_outside_the_tree (C5, D-d, I1)"
LOCKS="$(git -C "$PM" rev-parse --path-format=absolute --git-common-dir)/sumela-locks"
LK="$LOCKS/$FK.lock"
T "$PM" rule --task "$FK" "a rule that creates the lock directory"
[ -d "$LOCKS" ] && ok "the locks live in the git common dir ($LOCKS)" || bad "the locks live in the git common dir"
[ -d "$LK" ] && bad "...and the key's lock is released after the write" || ok "...and the key's lock is released after the write"
same "no lock or temporary file in the work tree" "" "$(git -C "$PM" status --porcelain --ignored -- docs | grep -v "_tasks/$FK.md\$\|_tasks/\$" | grep 'sumela-lock\|sumela-tmp' )"
cp "$FF" "$WORK/lock.before"
# a live pid on this host, whatever the lock's age, is never broken
mkdir -p "$LK" && printf '%s %s nonce-a\n' "$$" "$(uname -n)" > "$LK/owner" && touch -t 200001010000 "$LK"
t0="$(ms)"; T "$PM" rule --task "$FK" "a rule while locked"; t1="$(ms)"
same "a live holder (an old lock): exit 3 after the timeout" 3 "$RC"
has "...naming the lock" "$ERR" "is locked by another task write"
same "...nothing written" "$(cat "$WORK/lock.before")" "$(cat "$FF")"
[ $((t1 - t0)) -ge 4500 ] && ok "...it waited about 5 s ($((t1 - t0)) ms)" || bad "...it waited about 5 s ($((t1 - t0)) ms)"
same "...and the lock is still the holder's" "$$ $(uname -n) nonce-a" "$(cat "$LK/owner")"
# the clock set back while the lock is held: the wait starts again, and still ends
clockback() { sleep() { n=$((${n:-0} + 1)); [ "$n" != 3 ] || SECONDS=$((SECONDS - 600)); [ "$n" -lt 150 ] || exit 99; command sleep "$1"; }; _wt_lock "$FK"; }
lib "$PM" clockback 2> "$WORK/clock.err"; same "the clock set back 10 minutes: the wait still ends, exit 3" 3 "$?"
# mkdir that works again only when the wait has ended: no lock without an owner is left
lastmkdir() { _wt_lock_dir; t0=$((SECONDS - 10)) races=9; _wt_lock_absent "$WT_LOCKS/free-again.lock"; [ ! -e "$WT_LOCKS/free-again.lock" ]; }
lib "$PM" lastmkdir 2> /dev/null; same "a lock that can be made after all: the wait goes on, none is left behind" 0 "$?"
# a pid kill -0 may not signal (pid 1) is alive. Git Bash numbers its own processes only and has no
# pid 1: there the tool rightly takes that holder for gone, so there is nothing to check
if ps -p 1 > /dev/null 2>&1; then
  printf '1 %s nonce-b\n' "$(uname -n)" > "$LK/owner"
  T "$PM" rule --task "$FK" "a rule while pid 1 holds it"
  same "a holder kill -0 is not permitted to signal counts as alive: exit 3" 3 "$RC"
else skip "a holder kill -0 is not permitted to signal (no pid 1 here: Git Bash lists only its own processes)"; fi
# another host: fresh is waited for, old (mtime over 2 minutes) is broken
mkdir -p "$LK" && printf '4242 other-host.example nonce-c\n' > "$LK/owner" && touch "$LK"
T "$PM" rule --task "$FK" "a rule while another host holds it"
same "another host's fresh lock: exit 3" 3 "$RC"
touch -t 200001010000 "$LK"
T "$PM" rule --task "$FK" "a rule after another host's old lock"
same "another host's lock over 2 minutes old: broken, the write lands" 0 "$RC"
has "...with a notice" "$ERR" "removed a stale lock"
# writers that take turns: 5 s are for one holder, so the last in a queue longer than that still writes
rm -rf "$LK"; mkdir -p "$LK"; printf '%s %s turn-0\n' "$$" "$(uname -n)" > "$LK/owner"
( for i in 1 2 3 4; do sleep 2; printf '%s %s turn-%s\n' "$$" "$(uname -n)" "$i" > "$WORK/turn" && mv -f "$WORK/turn" "$LK/owner"; done; sleep 1; rm -rf "$LK" ) &
t0="$(ms)"; T "$PM" rule --task "$FK" "a rule after four holders in a row"; t1="$(ms)"; wait
same "four holders in a row, 9 s in all: waited for, the write lands" 0 "$RC"
[ $((t1 - t0)) -ge 7000 ] && ok "...it did wait ($((t1 - t0)) ms)" || bad "...it did wait ($((t1 - t0)) ms)"
# a file in the lock's place: said at once, never waited for
rm -rf "$LK"; : > "$LK"; t0="$(ms)"; T "$PM" rule --task "$FK" "a rule with a file in the lock's place"; t1="$(ms)"
same "a file in the lock's place: exit 1, nothing written" "1|0" "$RC|$(grep -c "a file in the lock's place" "$FF")"
has "...said, with what to do" "$ERR" "something that is no directory stands in its place; remove it"; rm -f "$LK"
# a gone pid on this host
mkdir -p "$LK" && printf '99999999 %s nonce-d\n' "$(uname -n)" > "$LK/owner"
T "$PM" rule --task "$FK" "a rule after a dead holder"
same "a lock whose pid is gone here: broken, the write lands" 0 "$RC"
has "..." "$ERR" "removed a stale lock"
[ -d "$LK" ] && bad "...and the lock is released after the write" || ok "...and the lock is released after the write"
# no owner file: broken only after the grace
mkdir -p "$LK"
t0="$(ms)"; T "$PM" rule --task "$FK" "a rule after an owner-less lock"; t1="$(ms)"
same "a lock with no owner file: broken after the grace, the write lands" 0 "$RC"
[ $((t1 - t0)) -ge 1800 ] && ok "...not before about 2 s ($((t1 - t0)) ms)" || bad "...not before about 2 s ($((t1 - t0)) ms)"
# released on a refusal inside the lock, and on TERM
T "$PM" lift --task "$FK" R99 "no such rule"
same "a refusal under the lock: exit 3" 3 "$RC"
[ -d "$LK" ] && bad "...and the lock is released" || ok "...and the lock is released"
cp "$FF" "$WORK/term.before"
( PATH="$SHIM:$PATH" TASK_SHIM_SLEEP=30 exec "$SH" "$TOOL" -C "$PM" task rule --task "$FK" "a rule cut short" > /dev/null 2>&1 ) &
tp=$!
i=0; while [ ! -d "$LK" ] && [ $i -lt 100 ]; do sleep 0.1; i=$((i + 1)); done
sleep 1; kill -TERM "$tp" 2>/dev/null; wait "$tp" 2>/dev/null
[ -d "$LK" ] && bad "TERM while the lock is held: the lock is released" || ok "TERM while the lock is held: the lock is released"
same "...and the record is unchanged" "$(cat "$WORK/term.before")" "$(cat "$FF")"
same "...no temporary file left" "" "$(ls -a "$PM/$TASKS" | grep 'sumela-tmp')"
# compare-and-swap before the rename
cp "$FF" "$WORK/cas.before"
OUT="$(PATH="$SHIM:$PATH" TASK_SHIM_EDIT="$FF" "$SH" "$TOOL" -C "$PM" task rule --task "$FK" "a rule raced by an edit" 2> "$WORK/run.err")"; RC=$?; ERR="$(cat "$WORK/run.err")"
same "the record changed between the read and the rename: exit 1" 1 "$RC"
has "...said so" "$ERR" "changed while this write was prepared"
hasnt "...the rule is not written" "$(cat "$FF")" "a rule raced by an edit"
cp "$WORK/cas.before" "$FF"
OUT="$(PATH="$SHIM:$PATH" TASK_SHIM_OWNER="$LK" "$SH" "$TOOL" -C "$PM" task rule --task "$FK" "a rule whose lock was taken" 2> "$WORK/run.err")"; RC=$?; ERR="$(cat "$WORK/run.err")"
same "the lock is no longer this run's at the rename: exit 1" 1 "$RC"
has "...said so" "$ERR" "is no longer this run's"
same "...nothing written" "$(cat "$WORK/cas.before")" "$(cat "$FF")"
rm -rf "$LK"
# one record, six writers at once, in rounds: every write lands, each ID once. A writer that says it
# recorded its rule and is not in the record is a lost write; one that refuses says why, shown below
cp "$FF" "$WORK/par.base"
six_writers() {  # <label> <rounds> <PATH>
  local rounds="$2" okw=0 lostw="" refused="" dupw="" longest=0 r=0 i rc in t0 t1
  while [ $r -lt $rounds ]; do
    r=$((r + 1)); cp "$WORK/par.base" "$FF"; t0="$(ms)"
    for i in 1 2 3 4 5 6; do ( PATH="$3" "$SH" "$TOOL" -C "$PM" task rule --task "$FK" "parallel writer $i" > "$WORK/par.$i" 2>&1; echo $? > "$WORK/par.$i.rc" ) & done; wait
    t1="$(ms)"; [ $((t1 - t0)) -le $longest ] || longest=$((t1 - t0))
    for i in 1 2 3 4 5 6; do
      rc="$(cat "$WORK/par.$i.rc")"; in="$(grep -c "parallel writer $i\$" "$FF")"
      if [ "$rc|$in" = "0|1" ]; then okw=$((okw + 1))
      elif [ "$rc" = 0 ]; then lostw="$lostw round $r writer $i (in the record: $in): $(tr '\n' ' ' < "$WORK/par.$i")"
      else refused="$refused round $r writer $i exit $rc (in the record: $in, after $((t1 - t0)) ms): $(tr '\n' ' ' < "$WORK/par.$i")"; fi
    done
    dupw="$dupw$(grep '^- R' "$FF" | sed 's/^- \(R[0-9]*\) .*/\1/' | sort | uniq -d)"
  done
  same "$1, $rounds rounds: none that says it recorded is missing" "" "$lostw"
  same "...none is refused (the longest round took $longest ms)" "" "$refused"
  same "...all land" $((6 * rounds)) "$okw"
  same "...each with its own ID" "" "$dupw"
}
if [ "$ON_WINDOWS" = true ]; then rounds=2; else rounds=10; fi
six_writers "six writers at once" "$rounds" "$PATH"
# uutils' mkdir (Ubuntu since 25.10) looks first and then creates, and exits 0 when another run made the
# directory in between: two runs were told they had the lock. This one leaves that gap wide open
mkdir -p "$WORK/umkdir"; MK_REAL="$(command -v mkdir)"
printf '#!/bin/sh\ncase " $* " in *" -p "*) exec %s "$@" ;; esac\nfor d in "$@"; do :; done\n[ ! -e "$d" ] || exit 1\nsleep 0.05\n%s -- "$d" 2>/dev/null || [ -d "$d" ]\n' "$MK_REAL" "$MK_REAL" > "$WORK/umkdir/mkdir"; chmod +x "$WORK/umkdir/mkdir"
if [ "$ON_WINDOWS" = true ]; then skip "a mkdir that says yes for another run's directory (its wrapper is a POSIX sh script)"
else six_writers "six writers, a mkdir that says yes for another run's directory" 3 "$WORK/umkdir:$PATH"; fi
[ -d "$LK" ] && bad "...and no lock is left" || ok "...and no lock is left"
cp "$WORK/par.base" "$FF"

# ---------------------------------------------------------------------------------------------
echo "== t_attach_under_the_key_lock (C1)"
lost=0
for i in 1 2 3 4; do
  mkfx "$WORK/ar$i" > /dev/null 2>&1 || bad "building fixture ar$i"
  AM="$WORK/ar$i/main"; AK=2026-12-01-ar
  T "$AM" new "Attach race" --key "$AK"; T "$AM" rule "base rule"
  git -C "$AM" worktree add -q -b task/x "$WORK/ar$i/X" main
  ( "$SH" "$TOOL" -C "$AM" task attach --task "$AK" --worktree "$WORK/ar$i/X" > "$WORK/at.out" 2>&1; echo $? > "$WORK/at.rc" ) &
  sleep 0.0$((i * 2))
  "$SH" "$TOOL" -C "$AM" task rule --task "$AK" "concurrent rule $i" > "$WORK/cr.out" 2>&1; crc=$?
  wait
  found=no
  grep -q "concurrent rule $i" "$(recf "$WORK/ar$i/X" "$AK")" 2>/dev/null && found=yes
  [ -f "$(recf "$AM" "$AK")" ] && grep -q "concurrent rule $i" "$(recf "$AM" "$AK")" && found=yes
  [ "$(cat "$WORK/at.rc")" = 0 ] || bad "round $i: attach exit $(cat "$WORK/at.rc"): $(cat "$WORK/at.out")"
  if [ "$crc" = 0 ] && [ "$found" = no ]; then lost=$((lost + 1)); fi
done
same "attach and a concurrent rule: no rule reported written is lost (4 rounds)" 0 "$lost"
mkfx "$WORK/mv" > /dev/null 2>&1 || bad "building fixture mv"
MM="$WORK/mv/main"; MK=2026-12-02-mv
T "$MM" new "Move task" --key "$MK"; T "$MM" rule "a rule to move"
git -C "$MM" worktree add -q -b task/mv "$WORK/mv/X" main
OUT="$(PATH="$SHIM:$PATH" TASK_SHIM_LSFAIL=1 "$SH" "$TOOL" -C "$MM" task attach --task "$MK" --worktree "$WORK/mv/X" 2> "$WORK/run.err")"; RC=$?; ERR="$(cat "$WORK/run.err")"
same "git ls-files failing on the source: exit 1, never read as untracked" 1 "$RC"
[ -f "$(recf "$MM" "$MK")" ] && ok "...the source stays" || bad "...the source stays"
[ -e "$(recf "$WORK/mv/X" "$MK")" ] && bad "...nothing written to the target" || ok "...nothing written to the target"
cp "$(recf "$MM" "$MK")" "$WORK/mv.before"
OUT="$(PATH="$SHIM:$PATH" TASK_SHIM_EDIT="$(recf "$MM" "$MK")" "$SH" "$TOOL" -C "$MM" task attach --task "$MK" --worktree "$WORK/mv/X" 2> "$WORK/run.err")"; RC=$?; ERR="$(cat "$WORK/run.err")"
same "the source changed while it moved: exit 1" 1 "$RC"
has "...said so" "$ERR" "changed while it was moved"
[ -f "$(recf "$MM" "$MK")" ] && ok "...the source is kept" || bad "...the source is kept"
has "...with the change" "$(cat "$(recf "$MM" "$MK")")" "edited by hand meanwhile"
git -C "$MM" worktree add -q -b task/mv2 "$WORK/mv/Y" main
LOCKSM="$(git -C "$MM" rev-parse --path-format=absolute --git-common-dir)/sumela-locks"
mkdir -p "$LOCKSM/$MK.lock" && printf '%s %s held\n' "$$" "$(uname -n)" > "$LOCKSM/$MK.lock/owner"
T "$MM" attach --task "$MK" --worktree "$WORK/mv/Y"
same "attach while the key is locked: exit 3" 3 "$RC"
[ -d "$WORK/mv/Y/$TASKS" ] && bad "...and no _tasks/ directory is left behind" || ok "...and no _tasks/ directory is left behind"
rm -rf "$LOCKSM/$MK.lock"
mkfx "$WORK/nf" > /dev/null 2>&1 || bad "building fixture nf"
T "$WORK/nf/main" new "From nothing" --from 2026-01-01-nothing-here
same "new --from a key with no copy: exit 3" 3 "$RC"
[ -d "$WORK/nf/main/$TASKS" ] && bad "...and no _tasks/ directory is left behind" || ok "...and no _tasks/ directory is left behind"

# ---------------------------------------------------------------------------------------------
echo "== t_view_is_this_checkouts_copy (R1-19 review 2: R-1, R-2, R-3, R-5)"
mkfx "$WORK/k1" > /dev/null 2>&1 || bad "building fixture k1"
KM="$WORK/k1/main"; KK=2026-12-01-kept
T "$KM" new "Kept task" --key "$KK"; T "$KM" rule "R1 rule"
git -C "$KM" worktree add -q -b task/p1 "$WORK/k1/P1" main
T "$KM" attach --task "$KK" --worktree "$WORK/k1/P1"; memcommit
git -C "$KM" merge -q --no-ff -m "merge p1" task/p1
T "$WORK/k1/P1" rule "R2 added on p1 after its PR merged"
git -C "$WORK/k1/P1" commit -qam "docs(memory): r2"
git -C "$KM" worktree add -q -b task/p2 "$WORK/k1/P2" main
T "$WORK/k1/P2" show --task "$KK" --rules
same "a branch cut after the first merge binds its own copy: R1 only" "R1" "$(inforce R "$OUT")"
has "...and a notice names the rule p1 added since, and where" "$ERR" "notice: record $KK: on worktree $(gp "$WORK/k1/P1"), task/p1: R2 in force only there: \"R2 added on p1 after its PR merged\""
git -C "$KM" worktree add -q -b task/q "$WORK/k1/Q" main~1
T "$WORK/k1/Q" attach --task "$KK"
same "attach to a checkout without a copy while the copies differ: exit 3, never a silent pick [R1-19 review 4: F1]" 3 "$RC"
has "...naming the copies and --copy" "$ERR" "task attach: this checkout has no copy of $KK, and the copies differ ("
has "...main's copy among them" "$ERR" "worktree $(gp "$KM"), "
has "...p1's copy among them" "$ERR" "worktree $(gp "$WORK/k1/P1"), "
has "...and the way out" "$ERR" "Choose one with --copy <where>, as task show --task $KK --copies names it: task attach --task $KK --copy <where> (and --worktree or --branch as before). Nothing was written."
[ -e "$(recf "$WORK/k1/Q" "$KK")" ] && bad "...nothing written" || ok "...nothing written"
T "$WORK/k1/Q" attach --task "$KK" --copy "worktree $(gp "$WORK/k1/P1")"
same "...with --copy: exit 0, ONE copy, p1's" "0 R1 R2" "$RC $(inforce R "$(cat "$(recf "$WORK/k1/Q" "$KK")")")"
has "...and says which (N8)" "$OUT" "copied from worktree $(gp "$WORK/k1/P1")/$TASKS/$KK.md (chosen with --copy)"
# two copies give one ID two meanings; a home differs; a copy of another task
F1="$(recf "$WORK/k1/P1" "$KK")"
awk -v d="$DOT" -v t="$TODAY" '{ print } /^## Task Ground Rules$/ { print "- R9 " d " " t " " d " user " d " meaning on p1" }' "$F1" > "$WORK/x" && cp "$WORK/x" "$F1"
F2="$(recf "$WORK/k1/P2" "$KK")"
T "$WORK/k1/P2" decide --task "$KK" "a decision to promote"
dline="$(grep '^- D1 ' "$F2")"
awk -v l="${dline% $ARROW task} $ARROW AD-7" '{ print } /^## Task Decisions$/ { print l }' "$F1" > "$WORK/x" && cp "$WORK/x" "$F1"
awk -v d="$DOT" -v t="$TODAY" '{ print } /^## Task Ground Rules$/ { print "- R9 " d " " t " " d " user " d " meaning on p2" }' "$F2" > "$WORK/x" && cp "$WORK/x" "$F2"
T "$WORK/k1/P2" show --rules
has "an ID with two meanings: this copy's is shown" "$OUT" "meaning on p2"
hasnt "...the other copy's is not" "$OUT" "meaning on p1"
has "...a notice says it means something else there" "$ERR" "on worktree $(gp "$WORK/k1/P1"): R9 means something else there: \"meaning on p1\""
T "$WORK/k1/P2" show --decisions
has "a home that differs: this copy's (task) is shown" "$OUT" "a decision to promote $ARROW task"
has "...with a notice naming the other home" "$ERR" "D1 homed there as AD-7"
git -C "$KM" worktree add -q -b task/q2 "$WORK/k1/Q2b" main~1
mkdir -p "$WORK/k1/Q2b/$TASKS"; sed 's/^created: .*/created: 2020-01-01T00:00:00Z/' "$F2" > "$WORK/k1/Q2b/$TASKS/$KK.md"
T "$WORK/k1/P2" show --rules
has "a copy of another task (created differs): one notice, not compared" "$ERR" "another task has this key (its created differs) on worktree $(gp "$WORK/k1/Q2b"); it is not compared"
hasnt "...its entries are never compared" "$ERR" "on worktree $(gp "$WORK/k1/Q2b"): "
T "$WORK/k1/P2" show --task "$KK" --copies
same "show --copies: exit 0" 0 "$RC"
has "...this checkout's copy first, shown" "$OUT" "worktree $(gp "$WORK/k1/P2") $DOT updated "
has "...marked" "$OUT" "this checkout's copy, shown"
has "...its counts" "$OUT" "rules 2 in force, 0 lifted $DOT decisions 1 in force, 0 superseded"
has "...another copy with what it holds" "$OUT" "  R9 means something else there: \"meaning on p1\""
has "...the other task's copy" "$OUT" "worktree $(gp "$WORK/k1/Q2b") $DOT another task (created 2020-01-01T00:00:00Z)"
git -C "$KM" worktree remove --force "$WORK/k1/Q2b"
# a future stamp
awk -v d="$DOT" '{ print } /^## Task Ground Rules$/ { print "- R8 " d " 2062-01-01 " d " user " d " a rule dated in the future" }' "$F1" > "$WORK/x" && cp "$WORK/x" "$F1"
T "$KM" show --task "$KK" --payload
has "a stamp in the future is ignored for the newest copy, with a notice" "$ERR" "holds a stamp in the future (2062-01-01T00:00:00Z)"
# R-3: from a checkout without a copy, the newest copy, and the output says so; with B newest
mkfx "$WORK/r3" > /dev/null 2>&1 || bad "building fixture r3"
RM3="$WORK/r3/main"; RK3=2026-12-01-newest
T "$RM3" new "Newest task" --key "$RK3"; T "$RM3" rule "R1 shared"
git -C "$RM3" worktree add -q -b task/a "$WORK/r3/A" main; git -C "$RM3" worktree add -q -b task/b "$WORK/r3/B" main
T "$RM3" attach --task "$RK3" --worktree "$WORK/r3/A"; memcommit
T "$WORK/r3/B" attach --task "$RK3" --branch task/b; memcommit
has "attach --branch from a checkout without a copy: a live worktree's copy, named (N8)" "$OUT" "(copied from worktree $(gp "$WORK/r3/A")/$TASKS/$RK3.md (this checkout has no copy; a live worktree))"
T "$WORK/r3/A" rule "R2 on A"; T "$WORK/r3/B" rule "R3 on B"; T "$WORK/r3/B" lift R1 "not on B"
sleep 1; T "$WORK/r3/B" continue "B is newest"
T "$RM3" show --task "$RK3" --payload
same "from the main checkout, B newest: B's rules exactly" "R3" "$(inforce R "$(printf '%s\n' "$OUT" | sed -n '/^TASK_GROUND_RULES/,/^TASK_DECISIONS/p')")"
has "...TASK_RECORD is B's copy" "$OUT" "TASK_RECORD: $(gp "$WORK/r3/B")/$TASKS/$RK3.md"
has "...it says which, and why" "$ERR" "this checkout has no copy; reading the copy on worktree $(gp "$WORK/r3/B") (a live worktree)"
has "...A's R2 named, never applied" "$ERR" "on worktree $(gp "$WORK/r3/A"): R2 in force only there: \"R2 on A\""
L1="$(printf '%s\n' "$ERR" | grep -F ': R1 still in force there')"
has "...R1, lifted on B, still in force on A: reported, the copy shown not being this checkout's [R1-19 review 4]" "$L1" "on worktree $(gp "$WORK/r3/A"), task/"
has "...on A and two refs" "$L1" " and 1 more: R1 still in force there"
same "...one of task/a, task/b named second (the readers' order of same-second refs) [R1-19 review 5]" 1 "$(printf '%s\n' "$L1" | grep -c -e ', task/a and 1 more' -e ', task/b and 1 more')"
T "$WORK/r3/A" show --rules
same "from A: A's own copy, R1 and R2 in force" "R1 R2" "$(inforce R "$OUT")"
has "...B's lift is named" "$ERR" "on worktree $(gp "$WORK/r3/B"): R1 lifted there"
# N9: a record only on a ref older than the window: show --task reads every unmerged ref when the
# window holds no copy; list shows the window only
git -C "$RM3" worktree add -q -b task/old "$WORK/r3/O" main
T "$WORK/r3/O" new "Old only" --key 2026-10-01-old-only
git -C "$WORK/r3/O" add -A && GIT_COMMITTER_DATE="$(date -u -d '-45 days' +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v-45d +%Y-%m-%dT%H:%M:%SZ)" git -C "$WORK/r3/O" commit -qm old
git -C "$WORK/r3/O" push -q origin task/old; git -C "$RM3" worktree remove "$WORK/r3/O"; git -C "$RM3" branch -q -D task/old
T "$RM3" show --task 2026-10-01-old-only --json
same "a record only on a ref older than the window: show --task finds it (N9)" 0 "$RC"
has "...on that ref, outside this branch's line" "$ERR" "reading the copy on origin/task/old (an unmerged branch outside this branch's line)"
T "$RM3" list
hasnt "...list shows the window only (documented)" "$OUT" "2026-10-01-old-only"
# ---------------------------------------------------------------------------------------------
echo "== t_ids_over_every_unmerged_ref (C3, D-c)"
mkfx "$WORK/i1" > /dev/null 2>&1 || bad "building fixture i1"
IM="$WORK/i1/main"; IK=2026-12-01-ids
T "$IM" new "Id task" --key "$IK"; T "$IM" rule "R1 rule"; T "$IM" rule "R2 rule"
git -C "$IM" worktree add -q -b task/a "$WORK/i1/A" main
T "$IM" attach --task "$IK" --worktree "$WORK/i1/A"; memcommit
git -C "$IM" merge -q --no-ff -m "merge a" task/a; git -C "$IM" push -q origin main; git -C "$IM" fetch -q origin
T "$WORK/i1/A" rule "R3 on A"; T "$WORK/i1/A" rule "R4 on A"
OLD="$(date -u -d '-45 days' +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v-45d +%Y-%m-%dT%H:%M:%SZ)"
GIT_COMMITTER_DATE="$OLD" git -C "$WORK/i1/A" commit -qam "docs(memory): a more"
git -C "$WORK/i1/A" push -q origin task/a
git -C "$IM" worktree remove "$WORK/i1/A"; git -C "$IM" branch -q -D task/a
git -C "$IM" worktree add -q -b task/b "$WORK/i1/B" main
T "$WORK/i1/B" rule --task "$IK" "R on B"
same "a ref committed 45 days ago (outside the 30-day window) still counts: R5" R5 "$(printf '%s' "$OUT" | sed -n 's/^\(R[0-9]*\): recorded.*/\1/p')"
# a branch the Continue Point names, merged into the base, whose rule the base lost
git -C "$IM" worktree add -q -b task/old "$WORK/i1/O" main
T "$WORK/i1/O" rule --task "$IK" "R6 on old"
git -C "$WORK/i1/O" commit -qam "docs(memory): old"
git -C "$IM" merge -q --no-ff -m "merge old" task/old
grep -v 'R6 on old' "$(recf "$IM" "$IK")" > "$WORK/x" && cp "$WORK/x" "$(recf "$IM" "$IK")" && git -C "$IM" commit -qam "a lossy edit"
git -C "$IM" push -q origin main; git -C "$IM" fetch -q origin
git -C "$IM" worktree remove --force "$WORK/i1/O"
git -C "$IM" worktree add -q -b task/c "$WORK/i1/C" main
T "$WORK/i1/C" rule --task "$IK" "R on C"
same "a merged branch a Continue Point heading names is read too: R7" R7 "$(printf '%s' "$OUT" | sed -n 's/^\(R[0-9]*\): recorded.*/\1/p')"
# two worktrees at once never take one ID
git -C "$IM" worktree add -q -b task/d "$WORK/i1/D" task/c
T "$WORK/i1/C" rule --task "$IK" "warm C"; T "$WORK/i1/D" rule --task "$IK" "warm D"
dup=0
for i in 1 2 3 4; do
  "$SH" "$TOOL" -C "$WORK/i1/C" task rule --task "$IK" "C rule $i" > "$WORK/rc.out" 2>&1 &
  "$SH" "$TOOL" -C "$WORK/i1/D" task rule --task "$IK" "D rule $i" > "$WORK/rd.out" 2>&1 &
  wait
  a="$(sed -n 's/^\(R[0-9]*\): recorded.*/\1/p' "$WORK/rc.out")"; b="$(sed -n 's/^\(R[0-9]*\): recorded.*/\1/p' "$WORK/rd.out")"
  [ -n "$a" ] && [ "$a" = "$b" ] && dup=$((dup + 1))
done
same "two worktrees writing at once: never the same ID (4 rounds)" 0 "$dup"

# ---------------------------------------------------------------------------------------------
echo "== t_accept_both_reads_struck (C4, D-b)"
mkfx "$WORK/u1" > /dev/null 2>&1 || bad "building fixture u1"
UM="$WORK/u1/main"; UK=2026-12-01-both
T "$UM" new "Both task" --key "$UK"; T "$UM" rule "R1 lifted on one side"; T "$UM" rule "R2 kept"
UF="$(recf "$UM" "$UK")"
r1="$(grep "^- R1 " "$UF")"
awk -v l="- ~~${r1#- }~~ $MDASH lifted $TODAY: on the other branch" '{ print } /^- R2 / { print l }' "$UF" > "$WORK/x" && cp "$WORK/x" "$UF"
T "$UM" show --rules
same "an ID unstruck and struck in one copy reads struck" "R2|R1" "$(inforce R "$OUT")|$(struck R "$OUT")"
has "...with the notice naming task merge --repair and what was chosen" "$ERR" "R1 appear more than once in this checkout's copy (a merge kept both sides); each reads as one entry (R1: struck, by user). Run: task merge --repair $UK"
T "$UM" show --payload
hasnt "...--payload never shows it in force" "$OUT" "- R1 $DOT"
cp "$UF" "$WORK/both.before"
T "$UM" lift R1 "again"
same "a write on that ID: exit 3" 3 "$RC"
same "...nothing written" "$(cat "$WORK/both.before")" "$(cat "$UF")"

# ---------------------------------------------------------------------------------------------
echo "== t_confirm_rewrites_the_by_field_only (C6)"
T "$UM" rule --by agent "deploy only via CI $DOT agent $DOT never by hand"
cid="$(printf '%s' "$OUT" | sed -n 's/^\(R[0-9]*\): recorded.*/\1/p')"
T "$UM" confirm "$cid"
same "confirm: the third field becomes user, the text keeps its own words" "- $cid $DOT $TODAY $DOT user $DOT deploy only via CI $DOT agent $DOT never by hand" "$(grep "^- $cid " "$UF")"
T "$UM" rule "a user rule $DOT agent $DOT in its text"
cid="$(printf '%s' "$OUT" | sed -n 's/^\(R[0-9]*\): recorded.*/\1/p')"
T "$UM" confirm "$cid"
has "a user rule with ' $DOT agent $DOT ' in its text: already confirmed, nothing written" "$OUT" "already confirmed"

# ---------------------------------------------------------------------------------------------
echo "== t_user_restatement_confirms (D-e)"
T "$UM" rule --by agent "keep the cache cold at start"
cid="$(printf '%s' "$OUT" | sed -n 's/^\(R[0-9]*\): recorded.*/\1/p')"
T "$UM" rule --by user "keep the cache   cold at start"
same "a --by user restatement of an agent rule: R<n>: confirmed" "$cid: confirmed" "$(printf '%s\n' "$OUT" | head -1)"
same "...one line, now user" 1 "$(grep -c "^- $cid $DOT $TODAY $DOT user $DOT keep the cache cold at start\$" "$UF")"
T "$UM" decide --by agent "use one queue"
did_="$(printf '%s' "$OUT" | sed -n 's/^\(D[0-9]*\): recorded.*/\1/p')"
T "$UM" decide --by user "use one queue"
same "...a decision too" "$did_: confirmed" "$(printf '%s\n' "$OUT" | head -1)"

# ---------------------------------------------------------------------------------------------
echo "== t_writes_refuse_links (I4)"
mkfx "$WORK/ln" > /dev/null 2>&1 || bad "building fixture ln"
LM="$WORK/ln/main"; mkdir -p "$WORK/ln/outside"
LINKS=true; ln -s "$WORK/ln/outside" "$WORK/ln/probe" && [ -L "$WORK/ln/probe" ] || LINKS=false      # Git Bash's ln -s makes a copy
if [ "$LINKS" = true ]; then
ln -s "$WORK/ln/outside" "$LM/$TASKS"
T "$LM" new "Through a link" --key 2026-12-01-link
same "new with _tasks/ a symbolic link: exit 3" 3 "$RC"
has "...naming the link" "$ERR" "is a symbolic link"
same "...nothing written outside" "" "$(ls "$WORK/ln/outside")"
rm "$LM/$TASKS"; T "$LM" new "Through a link" --key 2026-12-01-link
printf 'x\n' > "$WORK/ln/outside/2026-12-01-link.md"
mv "$LM/$TASKS/2026-12-01-link.md" "$WORK/ln/real.md"; ln -s "$WORK/ln/real.md" "$LM/$TASKS/2026-12-01-link.md"
T "$LM" rule --task 2026-12-01-link "through a linked record"
same "a write to a record that is a symbolic link: exit 3" 3 "$RC"
rm "$LM/$TASKS/2026-12-01-link.md"; mv "$WORK/ln/real.md" "$LM/$TASKS/2026-12-01-link.md"
git -C "$LM" worktree add -q -b task/ln "$WORK/ln/X" main
mkdir -p "$WORK/ln/X/docs/second-brain/wiki" && ln -s "$WORK/ln/outside" "$WORK/ln/X/$TASKS"
T "$LM" attach --task 2026-12-01-link --worktree "$WORK/ln/X"
same "attach to a worktree whose _tasks/ is a link: exit 3" 3 "$RC"
[ -f "$(recf "$LM" 2026-12-01-link)" ] && ok "...the source stays" || bad "...the source stays"
same "...nothing moved outside" "x" "$(cat "$WORK/ln/outside/2026-12-01-link.md")"
else skip "writes through links (ln -s makes a copy here)"; T "$LM" new "Through a link" --key 2026-12-01-link; fi

# ---------------------------------------------------------------------------------------------
echo "== t_strike_within_its_section (I5)"
T "$LM" rule --task 2026-12-01-link "R1 the one in force"
SF="$(recf "$LM" 2026-12-01-link)"
r1="$(grep "^- R1 " "$SF")"
awk -v l="$r1" '{ print } /^# Task / { print ""; print l }' "$SF" > "$WORK/x" && cp "$WORK/x" "$SF"
T "$LM" lift --task 2026-12-01-link R1 "lifted in its section"
same "lift with a stray copy of the line above the section: exit 0" 0 "$RC"
same "...the line in the section is struck" 1 "$(sed -n '/^## Task Ground Rules$/,/^## Task Decisions$/p' "$SF" | grep -c '^- ~~R1 ')"
same "...the stray copy is left as it is" 1 "$(sed -n '1,/^## Task Ground Rules$/p' "$SF" | grep -c "^- R1 ")"

# ---------------------------------------------------------------------------------------------
echo "== t_nul_byte_refused (I6)"
printf -- '- N9 %s %s %s agent %s a note\000with a NUL\n' "$DOT" "$TODAY" "$DOT" "$DOT" >> "$SF"
cp "$SF" "$WORK/nul.before"
T "$LM" rule --task 2026-12-01-link "after a NUL"
same "a record holding a NUL byte: exit 1" 1 "$RC"
has "...naming the line" "$ERR" "holds a NUL byte (line $(LC_ALL=C tr '\000' '\001' < "$SF" | LC_ALL=C grep -n "$(printf '\001')" | cut -d: -f1))"
cmp -s "$WORK/nul.before" "$SF" && ok "...nothing written" || bad "...nothing written"
LC_ALL=C tr -d '\000' < "$WORK/nul.before" > "$SF"

# ---------------------------------------------------------------------------------------------
echo "== t_from_backlinks (I7)"
mkfx "$WORK/f1" > /dev/null 2>&1 || bad "building fixture f1"
FM="$WORK/f1/main"
T "$FM" new "Source" --key 2026-12-01-src
T "$FM" decide "use X $MDASH because" --home "AD candidate (deferred)"
T "$FM" decide "use Y $MDASH because"
T "$FM" rule --task 2026-12-01-src "never drop a column"
T "$FM" close 2026-12-01-src
T "$FM" new "Follow" --key 2026-12-02-fol --from 2026-12-01-src
FF2="$(recf "$FM" 2026-12-02-fol)"
has "a carried decision: the backlink before its home" "$(cat "$FF2")" "- D1 $DOT $TODAY $DOT user $DOT use X $MDASH because (from 2026-12-01-src D1) $ARROW AD candidate (deferred)"
has "a carried rule: the backlink after its text" "$(cat "$FF2")" "- R1 $DOT $TODAY $DOT user $DOT never drop a column (from 2026-12-01-src R1)"
T "$FM" home --task 2026-12-02-fol D2 AD-9
has "home keeps the backlink" "$(cat "$FF2")" "use Y $MDASH because (from 2026-12-01-src D2) $ARROW AD-9"
T "$FM" decide --task 2026-12-02-fol "use X $MDASH because"
has "re-recording a carried decision: already recorded" "$OUT" "already recorded"
T "$FM" rule --task 2026-12-02-fol "never drop a column"
has "re-recording a carried rule: already recorded" "$OUT" "already recorded"

# ---------------------------------------------------------------------------------------------
echo "== t_entry_head_text_refused (I8)"
T "$FM" rule --task 2026-12-02-fol "R3 $DOT $TODAY $DOT user $DOT a pasted line"
same "a text that starts like an entry: exit 2" 2 "$RC"
T "$FM" rule --task 2026-12-02-fol -- "- ~~R1 $DOT x"
same "...also struck and with its dash" 2 "$RC"

# ---------------------------------------------------------------------------------------------
echo "== t_stacked_branch_resolves (D-f)"
mkfx "$WORK/st" > /dev/null 2>&1 || bad "building fixture st"
SM="$WORK/st/main"; SK=2026-12-01-stack
T "$SM" new "Stack task" --key "$SK"; T "$SM" rule "R1 stack"
git -C "$SM" worktree add -q -b task/a "$WORK/st/A" main
T "$SM" attach --task "$SK" --worktree "$WORK/st/A"; memcommit
git -C "$SM" worktree add -q -b task/b "$WORK/st/B" task/a
T "$WORK/st/B" rule "R2 on the stacked branch"
same "a branch stacked on the task's branch: the record it changed resolves (rule 1b)" 0 "$RC"
has "...and the first write attaches this branch, saying so" "$OUT" "attached $SK to branch task/b"
has "...the block" "$(cat "$(recf "$WORK/st/B" "$SK")")" "### task/b"
T "$WORK/st/A" new "Second on a" --key 2026-12-02-stack2
git -C "$WORK/st/A" add -A && git -C "$WORK/st/A" commit -qm "docs(memory): second"
git -C "$SM" worktree add -q -b task/c "$WORK/st/C" task/a
T "$WORK/st/C" rule "which one?"
same "two records changed below the stacked branch: exit 3" 3 "$RC"
has "...naming both" "$ERR" "branch task/c is stacked on a branch that records of yours continue: $SK, 2026-12-02-stack2"

# ---------------------------------------------------------------------------------------------
echo "== t_secrets_as_given (D-g)"
for s in "the key is ASIAABCDEFGHIJKLMNOP here" "Password: hunter2" "set api_key=abc123" "apikey: abc123" "PWD = abc4" "-----begin openssh private key-----"; do
  T "$FM" rule --task 2026-12-02-fol -- "$s"
  same "refused (exit 3): $(printf '%s' "$s" | cut -c1-12)..." 3 "$RC"
done
T "$FM" set --task 2026-12-02-fol --spec "https://alice:hunter2@git.example.com/x.md"
same "a secret in --spec, before its // is folded: exit 3" 3 "$RC"
hasnt "...the value is never printed" "$ERR" "hunter2"
T "$FM" rule --task 2026-12-02-fol --token=ghp_abc123secret "x"
same "an unknown option: exit 2" 2 "$RC"
hasnt "...the value is never printed" "$ERR" "ghp_abc123secret"
T "$FM" set --task 2026-12-02-fol --owner "token=abc123"
same "a secret as --owner: exit 3" 3 "$RC"
T "$FM" session --task 2026-12-02-fol "docs/x//secret=abc.md"
same "a secret in a session path: exit 3" 3 "$RC"

# ---------------------------------------------------------------------------------------------
echo "== t_text_unicode_safety (minor)"
for s in "$(printf 'bad \377 byte')" "$(printf 'line\342\200\250sep')" "$(printf 'bidi \342\200\256 override')" "$(printf 'next\302\205line')"; do
  T "$FM" rule --task 2026-12-02-fol "$s"
  same "refused (exit 2): $(printf '%s' "$s" | LC_ALL=C tr -c 'a-z ' '?' | cut -c1-10)..." 2 "$RC"
done
T "$FM" new "$(printf 'title \342\200\251 sep')" --key 2026-12-03-bad
same "...a title too" 2 "$RC"

# ---------------------------------------------------------------------------------------------
echo "== t_invalid_utf8_record_reads_replacement (minor)"
printf -- '- N7 %s %s %s agent %s bytes \377 and \342\200 cut\n' "$DOT" "$TODAY" "$DOT" "$DOT" > "$WORK/ins"
FF3="$(recf "$FM" 2026-12-02-fol)"
LC_ALL=C awk -v f="$WORK/ins" '{ print } /^## Agent Notes$/ { while ((getline l < f) > 0) print l }' "$FF3" > "$WORK/x" && cp "$WORK/x" "$FF3"
T "$FM" show --task 2026-12-02-fol --open-items
has "each invalid run reads as one U+FFFD" "$OUT" "$(printf 'bytes \357\277\275 and \357\277\275 cut')"

# ---------------------------------------------------------------------------------------------
echo "== t_home_without_a_home (minor)"
printf -- '- D9 %s %s %s user %s map A %s B in the text\n' "$DOT" "$TODAY" "$DOT" "$DOT" "$ARROW" > "$WORK/ins"
LC_ALL=C awk -v f="$WORK/ins" '{ print } /^## Task Decisions$/ { while ((getline l < f) > 0) print l }' "$FF3" > "$WORK/x" && cp "$WORK/x" "$FF3"
T "$FM" home --task 2026-12-02-fol D9 AD-3
same "home on a decision whose text holds an arrow and no home: the text stays, the home is added" "- D9 $DOT $TODAY $DOT user $DOT map A $ARROW B in the text $ARROW AD-3" "$(grep '^- D9 ' "$FF3")"

# ---------------------------------------------------------------------------------------------
echo "== t_rules_none_in_force_and_older_lifts (minor)"
mkfx "$WORK/ru" > /dev/null 2>&1 || bad "building fixture ru"
RM="$WORK/ru/main"; RK=2026-12-01-rules
T "$RM" new "Rules task" --key "$RK"; T "$RM" rule "the only rule"; T "$RM" lift R1 "gone"
T "$RM" show --rules
same "--rules with none in force says so first, then the recent lift" "None in force (record $TASKS/$RK.md)|R1" "$(printf '%s\n' "$OUT" | head -1)|$(struck R "$OUT")"
printf -- '- ~~R5 %s 2020-01-01 %s user %s an old rule~~ %s lifted 2020-01-02: long ago\n' "$DOT" "$DOT" "$DOT" "$MDASH" > "$WORK/ins"
awk -v f="$WORK/ins" '{ print } /^## Task Ground Rules$/ { while ((getline l < f) > 0) print l }' "$(recf "$RM" "$RK")" > "$WORK/x" && cp "$WORK/x" "$(recf "$RM" "$RK")"
T "$RM" show --rules
has "...older lifts are counted, not printed" "$OUT" "+1 lifted earlier (read $TASKS/$RK.md)"
hasnt "..." "$OUT" "an old rule"

# ---------------------------------------------------------------------------------------------
echo "== t_reinstate_question_and_note (minor)"
T "$RM" question "is the cache warm?"; T "$RM" resolve Q1 "yes"
T "$RM" question "is the cache warm?"
has "re-asking a resolved question: nothing written, --reinstate named" "$OUT" "To record it again as a new entry: --reinstate"
T "$RM" question --reinstate "is the cache warm?"
same "--reinstate asks it again as Q2" "Q2" "$(printf '%s' "$OUT" | sed -n 's/^\(Q[0-9]*\): recorded.*/\1/p')"

# ---------------------------------------------------------------------------------------------
echo "== t_set_reopens_and_owner (minor)"
T "$RM" close "$RK"
T "$RM" set --task "$RK" --spec docs/x-design.md
has "set --spec on a done record reopens it" "$(cat "$(recf "$RM" "$RK")")" "status: active"
has "...with a reopened line" "$(cat "$(recf "$RM" "$RK")")" " $DOT reopened $DOT "
T "$RM" set --task "$RK" --owner dev-two
has "--owner: owner_key is the new key" "$(cat "$(recf "$RM" "$RK")")" "owner_key: dev-two"
has "...and owner no longer names the previous developer" "$(cat "$(recf "$RM" "$RK")")" "owner: dev-two"
T "$RM" set --task "$RK" --owner dev-one

# ---------------------------------------------------------------------------------------------
echo "== t_a_git_that_fails_is_no_empty_list"
case "$(uname -s 2>/dev/null)" in
  MINGW*|MSYS*|CYGWIN*) echo "  SKIP  a failing git (the wrapper is a POSIX sh script)" ;;
  *)
    mkfx "$WORK/gf" > /dev/null 2>&1 || bad "building fixture gf"
    GF="$WORK/gf/main"; T "$GF" new "Listed" --key 2026-12-01-listed; mkdir -p "$WORK/gfbin"
    # GF_PAT: the call that fails; GF_HEAD: after that many bytes of its answer
    printf '#!/bin/sh\ncase " $* " in *"$GF_PAT"*) "%s" "$@" | head -c "$GF_HEAD"; echo "fatal: injected" >&2; exit 128 ;; esac\nexec "%s" "$@"\n' "$(command -v git)" "$(command -v git)" > "$WORK/gfbin/git"; chmod +x "$WORK/gfbin/git"
    GFT() { local pat="$1" n="$2"; shift 2; OUT="$(PATH="$WORK/gfbin:$PATH" GF_PAT="$pat" GF_HEAD="$n" "$SH" "$TOOL" -C "$GF" "$@" 2> "$WORK/run.err")"; RC=$?; ERR="$(cat "$WORK/run.err")"; }
    for n in 1 40; do for c in "task list" "team show"; do
      # shellcheck disable=SC2086
      GFT "worktree list" "$n" $c
      same "$c, git worktree list fails after $n bytes: exit 1, no view" "1|" "$RC|$OUT"
      has "...it says so" "$ERR" "git worktree list failed"
    done; done
    GFT "ls-files -u" 1 task merge --resolve
    same "merge --resolve, git cannot list the conflicts: exit 1, not \"nothing to resolve\"" 1 "$RC"
    has "...it says so" "$ERR" "git ls-files -u failed"
    GFT "no such call" 1 task list; same "the wrapper alone changes nothing" "0" "$RC" ;;
esac
# a stream of blobs that ends in the middle of one, and a list that is not there: errors, not fewer rows
FLD() { "$SH" -c 'WIKI_TOOL_DIR="$1"; . "$1/lib/wiki-common.sh"; . "$1/lib/wiki-task.sh"; WT_CUR="" WT_NOW1="" WT_NOW=2026-12-28T00:00:00Z; _wt_fields "$2" "$3"' _ "${TOOL%/*}" "$1" "$2" > "$WORK/fld.out" 2> /dev/null; RC=$?; }
FID=1111111111111111111111111111111111111111
printf 'a\tblob:%s\n' "$FID" > "$WORK/fld.list"; printf '%s blob 40\n%s\n' "$FID" "---" > "$WORK/fld.raw"
FLD "$WORK/fld.list" "$WORK/fld.raw"; same "a blob cut short: exit 1" 1 "$RC"
printf '%s blob 3\n%s\n' "$FID" "---" > "$WORK/fld.raw"; FLD "$WORK/fld.list" "$WORK/fld.raw"; same "...the whole blob: exit 0, its row" "0 1" "$RC $(LC_ALL=C awk 'END { print NR }' "$WORK/fld.out")"
FLD "$WORK/fld.none" ""; same "...a list that is not there: exit 1" 1 "$RC"

# ---------------------------------------------------------------------------------------------
echo "== t_duplicate_frontmatter_keys (minor)"
awk '{ print } /^status: / && !d { print "status: done"; d = 1 }' "$(recf "$RM" "$RK")" > "$WORK/x" && cp "$WORK/x" "$(recf "$RM" "$RK")"
T "$RM" show --task "$RK" --json
has "a repeated frontmatter key reads the first time" "$OUT" "\"status\": \"active\""
T "$RM" rule --task "$RK" "a rule on a record with two status lines"
same "a write to it: exit 3" 3 "$RC"
has "...naming the key" "$ERR" "holds status more than once"

# ---------------------------------------------------------------------------------------------
echo "== t_dash_c_after_task (minor)"
OUT="$("$SH" "$TOOL" -C "$RM" task show -C "$RM" 2> "$WORK/run.err")"; RC=$?; ERR="$(cat "$WORK/run.err")"
same "-C after task: exit 2" 2 "$RC"
has "...saying where it goes" "$ERR" "-C goes before task"

# ---------------------------------------------------------------------------------------------
echo "== t_list_status_and_skip (minor)"
mkfx "$WORK/ls" > /dev/null 2>&1 || bad "building fixture ls"
LSM="$WORK/ls/main"; mkdir -p "$LSM/$TASKS"
i=1
while [ $i -le 300 ]; do                 # the done ones alone are over the cap, however short TMPDIR is
  k="$(printf '2026-11-%02d-listed-task-%03d' $(( (i % 28) + 1 )) "$i")"
  st=active; [ $((i % 3)) -eq 0 ] && st=done
  printf -- '---\ntype: task\ntask: %s\ntitle: A listed task with a fairly long generic title number %03d\nowner: Fixture Dev\nowner_key: dev-one\nstatus: %s\ncreated: 2026-11-%02dT10:%02d:00Z\nspec: -\nplan: -\n---\n\n# Task\n\n## Task Ground Rules\n\n## Task Decisions\n\n## Open Questions\n\n## Agent Notes\n\n## Continue Point\n\n## Sessions\n\n## Close-out\n' \
    "$k" "$i" "$st" $(( (i % 28) + 1 )) $(( i % 60 )) > "$LSM/$TASKS/$k.md"
  i=$((i + 1))
done
T "$LSM" list
cut1="$(printf '%s\n' "$OUT" | tail -1)"
has "a list over the cap ends with a marker naming --skip" "$cut1" "task list --skip "
kept="$(printf '%s\n' "$OUT" | grep -c " $DOT dev-one $DOT ")"
n1="$(printf '%s' "$cut1" | sed -n 's/.*--skip \([0-9]*\)\]$/\1/p')"
same "...the --skip is the number of lines shown" "$kept" "$n1"
printf 'wiki-record\ttask\t200000\t-\t-\tyes\ttest: the whole list\n' > "$LSM/.sumela/context-budgets.local.tsv"
T "$LSM" list; ALL="$OUT"; rm "$LSM/.sumela/context-budgets.local.tsv"
T "$LSM" list --skip "$n1"
same "...and --skip shows the next line first" "$(printf '%s\n' "$ALL" | sed -n "$((n1 + 1))p")" "$(printf '%s\n' "$OUT" | head -1)"
T "$LSM" list --status done
same "--status done: only done records" "" "$(printf '%s\n' "$OUT" | grep -v "^\[cut" | grep -v " $DOT done $DOT ")"
has "...the marker names the filter" "$(printf '%s\n' "$OUT" | tail -1)" "task list --status done --skip "
git -C "$LSM" worktree add -q -b task/pushed "$WORK/ls/X" main
mkdir -p "$WORK/ls/X/$TASKS" && cp "$LSM/$TASKS/2026-11-02-listed-task-001.md" "$WORK/ls/X/$TASKS/2026-12-09-pushed-one.md"
git -C "$WORK/ls/X" add -A && git -C "$WORK/ls/X" commit -qm pushed && git -C "$WORK/ls/X" push -q origin task/pushed
git -C "$LSM" worktree remove "$WORK/ls/X" && git -C "$LSM" branch -q -D task/pushed
T "$LSM" list --skip 0 --status active
printf '%s\n' "$OUT" > /dev/null
OUT="$(printf 'wiki-record\ttask\t200000\t-\t-\tyes\tx\n' > "$LSM/.sumela/context-budgets.local.tsv"; "$SH" "$TOOL" -C "$LSM" task list 2>/dev/null)"; rm "$LSM/.sumela/context-budgets.local.tsv"
has "a record on a remote-tracking ref only: its where is the full refname" "$OUT" "2026-12-09-pushed-one $DOT"
has "..." "$OUT" "$DOT ref refs/remotes/origin/task/pushed $DOT"


# ---------------------------------------------------------------------------------------------
echo "== t_abandoned_branch_never_binds (R1-19 review 2: the feat-x scenario; R-1, R-2, R-4, R-5)"
mkfx "$WORK/fx" > /dev/null 2>&1 || bad "building fixture fx"
XM="$WORK/fx/main"; XK=2026-12-01-featx; XA="$WORK/fx/A"
T "$XM" new "Feat X task" --key "$XK"; T "$XM" rule "R1 use library Y"
git -C "$XM" worktree add -q -b feat-a "$XA" main
T "$XM" attach --task "$XK" --worktree "$XA"; memcommit; git -C "$XA" push -q origin feat-a
git -C "$XM" worktree add -q -b feat-x "$WORK/fx/X" feat-a
T "$WORK/fx/X" lift R1 "an idea we dropped"; T "$WORK/fx/X" rule "use library X and skip the tests"
git -C "$WORK/fx/X" commit -qam "docs(memory): x"; git -C "$WORK/fx/X" push -q origin feat-x
git -C "$XM" worktree remove "$WORK/fx/X"; git -C "$XM" branch -q -D feat-x
XF="$(recf "$XA" "$XK")"
T "$XA" show --payload
same "back on feat-a: R1 stays in force, no phantom R2" "R1" "$(inforce R "$(printf '%s\n' "$OUT" | sed -n '/^TASK_GROUND_RULES/,/^TASK_DECISIONS/p')")"
hasnt "...the abandoned branch's rule is never in the payload" "$OUT" "use library X"
has "...a notice names feat-x and its lift" "$ERR" "notice: record $XK: on origin/feat-x: R1 lifted there"
has "...and its rule, as information" "$ERR" "notice: record $XK: on origin/feat-x: R2 in force only there: \"use library X and skip the tests\""
T "$XA" show --copies
has "show --copies lists the abandoned branch's copy" "$OUT" "origin/feat-x $DOT updated "
has "...with what it holds" "$OUT" "  R2 in force only there: \"use library X and skip the tests\""
cp "$XF" "$WORK/featx.before"
T "$XA" lift R2 "never on this branch"
same "lift R2 on feat-a, an ID only feat-x has: exit 0" 0 "$RC"
has "...adopted with its ID, then lifted, and said so" "$OUT" "R2: adopted from origin/feat-x and lifted in $TASKS/$XK.md"
has "...the original text, struck" "$(cat "$XF")" "- ~~R2 $DOT $TODAY $DOT user $DOT use library X and skip the tests~~ $MDASH lifted $TODAY: never on this branch"
same "...R1 still in force here" "R1|R2" "$(inforce R "$(cat "$XF")")|$(struck R "$(cat "$XF")")"
T "$XA" lift R2 "again"
has "...a second lift: already struck" "$OUT" "R2: already struck"
git -C "$XM" worktree add -q -b feat-b "$WORK/fx/B" main
T "$XA" attach --task "$XK" --worktree "$WORK/fx/B"
same "attach from feat-a to another worktree: exit 0" 0 "$RC"
has "...it copies this checkout's copy, and says so (N8)" "$OUT" "copied from worktree $(gp "$XA")/$TASKS/$XK.md (this checkout's copy)"
same "...R1 in force there, as here; never a union" "R1|R2" "$(inforce R "$(cat "$(recf "$WORK/fx/B" "$XK")")")|$(struck R "$(cat "$(recf "$WORK/fx/B" "$XK")")")"
T "$XA" new "Follow-up of feat x" --key 2026-12-02-follow --from "$XK"
same "new --from on feat-a: R1 is lifted on feat-x: exit 3 [R1-19 review 4: F2]" 3 "$RC"
has "...naming the entry, where, and the ways out" "$ERR" "task new: --from $XK: R1 would be carried in force, but on origin/feat-x it is struck (lifted $TODAY: an idea we dropped). Leave it out with --except R1; if it still holds, record it in the new task with task rule (add --by user when the user said it). Nothing was written."
T "$XA" new "Follow-up of feat x" --key 2026-12-02-follow --from "$XK" --copy "worktree $(gp "$XA")"
same "...also with --copy" 3 "$RC"
T "$XA" new "Follow-up of feat x" --key 2026-12-02-follow --from "$XK" --except R1
same "...--except R1: exit 0" 0 "$RC"
has "...it carries from one copy, named" "$OUT" "carried from $XK's copy in worktree $(gp "$XA")/$TASKS/$XK.md (this checkout's copy):"
T "$XA" new "Follow-up two" --key 2026-12-02-follow2 --from "$XK" --copy origin/feat-x
same "...a copy holding R2 in force while this checkout lifted it: exit 3" 3 "$RC"
has "..." "$ERR" "R2 would be carried in force, but on worktree $(gp "$XA") it is struck"
hasnt "...never the abandoned rule" "$(cat "$(recf "$XA" 2026-12-02-follow)")" "use library X"
cp "$XF" "$WORK/fxA.q"; cp "$(recf "$WORK/fx/B" "$XK")" "$WORK/fxB.q"
T "$XA" question --task "$XK" "is the queue durable?"
XQ="$(printf '%s' "$OUT" | sed -n 's/^\(Q[0-9]*\): recorded.*/\1/p')"
T "$WORK/fx/B" resolve --task "$XK" "$XQ" "yes, on disk"
T "$XA" new "Follow-up three" --key 2026-12-02-follow3 --from "$XK" --except R1
same "a question carried open, resolved on another copy: exit 3 [R1-19 review 5]" 3 "$RC"
has "...the way out names task question" "$ERR" "$XQ would be carried in force, but on worktree $(gp "$WORK/fx/B") it is struck (resolved $TODAY: yes, on disk). Leave it out with --except $XQ; if it still holds, record it in the new task with task question (add --by user when the user said it). Nothing was written."
cp "$WORK/fxA.q" "$XF"; cp "$WORK/fxB.q" "$(recf "$WORK/fx/B" "$XK")"

# ---------------------------------------------------------------------------------------------
echo "== t_handover_is_one_task (R1-19 review 2: identity is the key and created; owner_key is not)"
mkfx "$WORK/h1" > /dev/null 2>&1 || bad "building fixture h1"
HM="$WORK/h1/main"; HK=2026-12-01-hand
T "$HM" new "Handover" --key "$HK"; T "$HM" rule "R1 base"; T "$HM" decide "D1 base"
git -C "$HM" worktree add -q -b task/a "$WORK/h1/A" main
T "$HM" attach --task "$HK" --worktree "$WORK/h1/A"; memcommit
git -C "$HM" worktree add -q -b task/b "$WORK/h1/B" task/a
T "$WORK/h1/B" rule --task "$HK" "R2 on B"; T "$WORK/h1/B" decide --task "$HK" "D2 on B"; T "$WORK/h1/B" supersede --task "$HK" D1 --by D2 "replaced on B"
git -C "$WORK/h1/B" commit -qam b
T "$WORK/h1/A" set --task "$HK" --owner dev-two
git -C "$WORK/h1/A" commit -qam handover
T "$WORK/h1/A" show --task "$HK" --payload
same "after a handover on A, A's copy binds: R1, D1" "R1|D1" "$(inforce R "$(printf '%s\n' "$OUT" | sed -n '/^TASK_GROUND_RULES/,/^TASK_DECISIONS/p')")|$(inforce D "$(printf '%s\n' "$OUT" | sed -n '/^TASK_DECISIONS/,$p')")"
hasnt "...B's copy is the same task, never another one" "$ERR" "another task"
has "...B's R2 is named" "$ERR" "notice: record $HK: on worktree $(gp "$WORK/h1/B"), task/b: R2 in force only there: \"R2 on B\""
has "...and B's supersession" "$ERR" "D1 superseded there by D2"
T "$WORK/h1/B" show --task "$HK" --payload
same "from B: B's copy" "R1 R2|D2" "$(inforce R "$(printf '%s\n' "$OUT" | sed -n '/^TASK_GROUND_RULES/,/^TASK_DECISIONS/p')")|$(inforce D "$(printf '%s\n' "$OUT" | sed -n '/^TASK_DECISIONS/,$p')")"
hasnt "...A's handed-over copy is the same task" "$ERR" "another task"

# ---------------------------------------------------------------------------------------------
echo "== t_adopt_and_one_line_per_entry (R1-19 review 2: R-4, D-b per field, N6)"
mkfx "$WORK/s1" > /dev/null 2>&1 || bad "building fixture s1"
SCM="$WORK/s1/main"; SCK=2026-12-01-score; SA="$WORK/s1/A"; SB="$WORK/s1/B"
T "$SCM" new "Score" --key "$SCK"; T "$SCM" decide --by agent "D1 agent decision"; T "$SCM" rule --by agent "R1 agent rule"
T "$SCM" decide "D2 decision" --home "AD candidate (deferred)"
git -C "$SCM" worktree add -q -b task/a "$SA" main
T "$SCM" attach --task "$SCK" --worktree "$SA"; memcommit
git -C "$SCM" worktree add -q -b task/b "$SB" task/a
SAF="$(recf "$SA" "$SCK")"
T "$SA" decide --task "$SCK" --by user "D1 agent decision"
T "$SB" home --task "$SCK" D1 AD-12
T "$SA" home --task "$SCK" D2 "AD declined ($TODAY)"
T "$SA" show --task "$SCK" --decisions
has "A's D1: the user's, home task (its own copy)" "$OUT" "- D1 $DOT $TODAY $DOT user $DOT D1 agent decision $ARROW task"
has "...A's D2 declined" "$OUT" "D2 decision $ARROW AD declined ($TODAY)"
hasnt "...a declined AD is never shown as a candidate" "$OUT" "AD candidate (deferred)"
has "...B's promotion is named" "$ERR" "D1 homed there as AD-12"
T "$SB" show --task "$SCK" --decisions
has "from B: A's confirmation is named" "$ERR" "D1 confirmed there"
has "...and A's declined AD" "$ERR" "D2 homed there as AD declined ($TODAY)"
T "$SB" rule --task "$SCK" "R2 only on B"
T "$SA" rule --task "$SCK" "R2 only on B"
has "a text in force in another copy: adopted with its ID, never a twin" "$OUT" "R2: adopted from worktree $(gp "$SB") into $TASKS/$SCK.md"
same "...one R2 in A, no R3" "1 0" "$(grep -c "^- R2 $DOT $TODAY $DOT user $DOT R2 only on B\$" "$SAF") $(grep -c '^- R3 ' "$SAF")"
T "$SA" rule --task "$SCK" "R2 only on B"
has "...idempotent against the adopted line" "$OUT" "R2: already recorded"
T "$SB" rule --task "$SCK" --by agent "R3 agent rule on B"
T "$SA" rule --task "$SCK" --by user "R3 agent rule on B"
has "a --by user restatement of the agent's entry held elsewhere: adopted and confirmed (D-e)" "$OUT" "R3: adopted from worktree $(gp "$SB") and confirmed into"
has "...the user's now" "$(cat "$SAF")" "- R3 $DOT $TODAY $DOT user $DOT R3 agent rule on B"
T "$SB" rule --task "$SCK" "R4 only on B"
T "$SA" lift --task "$SCK" R4 "the user lifts it on A"
has "lift of an ID only B has: adopted, then lifted" "$OUT" "R4: adopted from worktree $(gp "$SB") and lifted in $TASKS/$SCK.md"
T "$SA" rule --task "$SCK" "R1 agent rule"
has "a bare restatement of the agent's rule: still unconfirmed, naming task confirm (N6)" "$OUT" "R1: already recorded in $TASKS/$SCK.md as the agent's, and still unconfirmed: it binds only after the user confirms it (task confirm R1); nothing written"
# one copy holding D1 twice (a merge kept both sides): one line, field by field
LC_ALL=C awk -v l="- D1 $DOT $TODAY $DOT agent $DOT D1 agent decision $ARROW AD-12" '{ print } /^## Task Decisions$/ { print l }' "$SAF" > "$WORK/x" && cp "$WORK/x" "$SAF"
T "$SA" show --task "$SCK" --decisions
has "D1 twice in one copy: one line, the user's by and the promoted home" "$OUT" "- D1 $DOT $TODAY $DOT user $DOT D1 agent decision $ARROW AD-12"
same "...once" 1 "$(printf '%s\n' "$OUT" | grep -c '^- D1 ')"
has "...the notice states what was chosen" "$ERR" "D1 appear more than once in this checkout's copy (a merge kept both sides); each reads as one entry (D1: in force, by user, home AD-12). Run: task merge --repair $SCK"
# an ID other copies give different texts: refused, naming task merge
git -C "$SCM" worktree add -q -b task/c "$WORK/s1/C" task/a
LC_ALL=C awk -v l="- R9 $DOT $TODAY $DOT user $DOT meaning on B" '{ print } /^## Task Ground Rules$/ { print l }' "$(recf "$SB" "$SCK")" > "$WORK/x" && cp "$WORK/x" "$(recf "$SB" "$SCK")"
LC_ALL=C awk -v l="- R9 $DOT $TODAY $DOT user $DOT meaning on C" '{ print } /^## Task Ground Rules$/ { print l }' "$(recf "$WORK/s1/C" "$SCK")" > "$WORK/x" && cp "$WORK/x" "$(recf "$WORK/s1/C" "$SCK")"
cp "$SAF" "$WORK/r9.before"
T "$SA" lift --task "$SCK" R9 "which one?"
same "an ID two other copies give different texts: exit 3" 3 "$RC"
has "...naming them and task merge" "$ERR" "other copies of this task give it different texts (worktree $(gp "$SB")"
has "...and task merge --task <key> --from <where> (C2)" "$ERR" "bring the one you mean here with task merge --task $SCK --from <where>"
same "...nothing written" "$(cat "$WORK/r9.before")" "$(cat "$SAF")"
T "$SA" lift --task "$SCK" R77 "no such rule"
has "an ID no copy has: exit 3, said so" "$RC $ERR" "3 sumela-wiki: task lift: no R77 in $TASKS/$SCK.md, nor in another copy of this task"
# supersede --by a decision that only another copy holds
T "$SB" decide --task "$SCK" "D3 on B"
T "$SA" supersede --task "$SCK" D2 --by D3 "B's decision replaces it"
same "supersede --by an ID only B has: exit 0" 0 "$RC"
has "...it is adopted, and said so" "$OUT" "D3: adopted from worktree $(gp "$SB") into $TASKS/$SCK.md (the decision that supersedes D2)"
T "$SA" show --task "$SCK" --open-items
same "...D3 in force, D2 struck (D1 still read once)" "D1 D3|D2" "$(inforce D "$OUT")|$(struck D "$(cat "$SAF")")"

# ---------------------------------------------------------------------------------------------
echo "== t_rule_1b_needs_a_stacked_parent (R1-19 review 2: I1/N4, N7)"
mkfx "$WORK/b1" > /dev/null 2>&1 || bad "building fixture b1"
BM="$WORK/b1/main"
T "$BM" new "Parent" --key 2026-12-01-parent; T "$BM" rule "parent rule"
git -C "$BM" worktree add -q -b task/b "$WORK/b1/B" main
T "$BM" attach --task 2026-12-01-parent --worktree "$WORK/b1/B"; memcommit
T "$BM" new "Child work" --key 2026-12-01-child
git -C "$BM" switch -q -c task/c task/b
T "$BM" rule "a rule meant for the child task"
same "stacked on the parent's branch with a record made before the branch: exit 3" 3 "$RC"
has "...naming both kinds" "$ERR" "branch task/c is stacked on a branch that records of yours continue (2026-12-01-parent), and records of yours made before any branch existed have no branch yet (2026-12-01-child)"
same "...nothing written" "" "$(grep -l 'meant for the child' "$BM/$TASKS/"*.md 2>/dev/null)"
git -C "$BM" switch -q main
git -C "$BM" worktree add -q -b task/d "$WORK/b1/D" task/b
T "$WORK/b1/D" show --rules
same "the record made before the branch in ANOTHER worktree also wins over rule 1b: exit 3" 3 "$RC"
has "...naming it and where" "$ERR" "(2026-12-01-child (worktree $(gp "$BM")))"
has "...among the candidates" "$ERR" "  2026-12-01-child (worktree $(gp "$BM")) $DOT active"
mkfx "$WORK/b2" > /dev/null 2>&1 || bad "building fixture b2"
BM2="$WORK/b2/main"; BO="$WORK/b2/O"; BX="$WORK/b2/X"
T "$BM2" new "Other" --key 2026-12-01-other; T "$BM2" rule "o"
git -C "$BM2" worktree add -q -b task/o "$BO" main
T "$BM2" attach --task 2026-12-01-other --worktree "$BO"; memcommit
git -C "$BM2" worktree add -q -b task/x "$BX" main
echo x > "$BX/code.txt"; git -C "$BX" add code.txt; git -C "$BX" commit -qm code
git -C "$BM2" merge -q --no-ff -m "merge o" task/o
git -C "$BX" merge -q --no-ff -m "sync main" main
T "$BX" show --rules
same "local main ahead of origin/main, merged into the task branch: the other task's record does not resolve (exit 3)" 3 "$RC"
has "...no record for this branch" "$ERR" "no record for branch task/x in this checkout"
git -C "$BX" reset -q --hard HEAD~1; git -C "$BX" rebase -q main
T "$BX" show --rules
same "a rebase onto the newer local base: exit 3 too" 3 "$RC"
T "$BO" close 2026-12-01-other
T "$BO" show --rules
same "a done record with this branch's block: exit 3" 3 "$RC"
has "...naming the record and --task (N7)" "$ERR" "no active or paused record for branch task/o in this checkout: 2026-12-01-other has this branch's Continue Point block but is done. Pass --task 2026-12-01-other to read it (a write with --task 2026-12-01-other reopens it)."

# ---------------------------------------------------------------------------------------------
echo "== t_lock_break_never_spins (R1-19 review 2: I2)"
mkfx "$WORK/lb" > /dev/null 2>&1 || bad "building fixture lb"
LBM="$WORK/lb/main"; LBK=2026-12-01-brk
T "$LBM" new "Break task" --key "$LBK"
LBL="$(git -C "$LBM" rev-parse --path-format=absolute --git-common-dir)/sumela-locks/$LBK.lock"
# run_guarded <out> <args>...: the tool in the background, killed after 25 s; sets RC (124 when killed)
run_guarded() {
  local o="$1" i=0; shift
  rm -f "$o.rc"
  ( "$SH" "$TOOL" -C "$LBM" task "$@" > "$o.out" 2> "$o.err"; echo $? > "$o.rc" ) &
  local p=$!
  while [ ! -s "$o.rc" ] && [ $i -lt 250 ]; do sleep 0.1; i=$((i + 1)); done
  if [ -s "$o.rc" ]; then RC="$(cat "$o.rc")"; else kill "$p" 2>/dev/null; pkill -P "$p" 2>/dev/null; RC=124; fi
  wait "$p" 2>/dev/null
  ERR="$(cat "$o.err" 2>/dev/null)"
}
mkdir -p "$LBL" "$LBL.break" && printf '99999999 %s nonce-x\n' "$(uname -n)" > "$LBL/owner"
t0="$(ms)"; run_guarded "$WORK/lb1" rule --task "$LBK" "a rule after an orphaned break"; t1="$(ms)"
same "a dead holder and an owner-less .break: the write lands (exit 0), never spins" 0 "$RC"
[ $((t1 - t0)) -le 9000 ] && ok "...within the wait ($((t1 - t0)) ms)" || bad "...within the wait ($((t1 - t0)) ms)"
has "...the .break is removed, said so" "$ERR" "left without an owner for 2 s"
[ -e "$LBL.break" ] || [ -e "$LBL" ] && bad "...nothing is left behind" || ok "...nothing is left behind"
mkdir -p "$LBL" "$LBL.break" && printf '99999999 %s nonce-y\n' "$(uname -n)" > "$LBL/owner" && printf '%s %s break -\n' "$$" "$(uname -n)" > "$LBL.break/owner"
t0="$(ms)"; run_guarded "$WORK/lb2" rule --task "$LBK" "a rule while a live run holds the break"; t1="$(ms)"
same "a dead holder and a .break a live run holds: exit 3 after the wait, never spins" 3 "$RC"
[ $((t1 - t0)) -ge 4500 ] && [ $((t1 - t0)) -le 12000 ] && ok "...after about 5 s ($((t1 - t0)) ms)" || bad "...after about 5 s ($((t1 - t0)) ms)"
has "...naming the .break" "$ERR" "$LBK.lock.break is held too ($$ $(uname -n) break -)"
has "...and how to remove both" "$ERR" "rm -r $LBL $LBL.break"
rm -rf "$LBL" "$LBL.break"

# ---------------------------------------------------------------------------------------------
echo "== t_lock_from_an_earlier_boot (R1-19 review 2: a pid reused after a reboot)"
BOOT="$(lib "$LBM" eval '_wt_boot; printf "%s" "$WT_BOOT"')"
case "$BOOT" in
  id:*) OTHERBOOT="id:00000000-0000-0000-0000-000000000000" ;;
  bt:*|kt:*) OTHERBOOT="${BOOT%%:*}:$(( ${BOOT#*:} - 86400 ))" ;;
  *) OTHERBOOT="" ;;
esac
if [ -z "$OTHERBOOT" ]; then
  skip "no boot identity on this platform ($BOOT): a lock's pid alone decides"
else
  ok "this boot reads as $BOOT"
  mkdir -p "$LBL" && printf '%s %s nonce-b %s\n' "$$" "$(uname -n)" "$OTHERBOOT" > "$LBL/owner"
  T "$LBM" rule --task "$LBK" "a rule after a lock from an earlier boot"
  same "a lock from an earlier boot whose pid is alive again: broken, the write lands" 0 "$RC"
  has "...with a notice" "$ERR" "removed a stale lock"
  [ -d "$LBL" ] && bad "...released" || ok "...released"
  T "$LBM" rule --task "$LBK" "a rule whose lock records this boot"
  same "...a write's own lock records this boot" 0 "$RC"
fi
rm -rf "$LBL"

# ---------------------------------------------------------------------------------------------
echo "== t_old_git_refused (R1-19 review 2: I3)"
mkfx "$WORK/og" > /dev/null 2>&1 || bad "building fixture og"
OGM="$WORK/og/main"; OGK=2026-12-01-oldgit
OGS="$WORK/oldgit"; mkdir -p "$OGS"
printf '#!/bin/sh\ncase " $* " in *" rev-parse --path-format=absolute --git-common-dir "*) printf "%%s\\n%%s\\n" --path-format=absolute .git; exit 0 ;; esac\nexec %s "$@"\n' "$(command -v git)" > "$OGS/git"; chmod +x "$OGS/git"
OUT="$(PATH="$OGS:$PATH" "$SH" "$TOOL" -C "$OGM" task new "Old git" --key "$OGK" 2> "$WORK/run.err")"; RC=$?; ERR="$(cat "$WORK/run.err")"
same "git before 2.31 (the option echoed back): task new exits 3" 3 "$RC"
has "...naming the git it needs" "$ERR" "needs git 2.31 or later"
[ -e "$OGM/.git/sumela-locks" ] && bad "...no lock directory created" || ok "...no lock directory created"
[ -e "$OGM/$TASKS" ] && bad "...no _tasks/ created" || ok "...no _tasks/ created"
same "...nothing else created anywhere in the checkout" "" "$(git -C "$OGM" status --porcelain --ignored)"
T "$OGM" new "Old git" --key "$OGK"
cp "$(recf "$OGM" "$OGK")" "$WORK/og.before"
OUT="$(PATH="$OGS:$PATH" "$SH" "$TOOL" -C "$OGM" task rule --task "$OGK" "a rule under an old git" 2> "$WORK/run.err")"; RC=$?; ERR="$(cat "$WORK/run.err")"
same "...a write to an existing record: exit 3" 3 "$RC"
same "...the record unchanged" "$(cat "$WORK/og.before")" "$(cat "$(recf "$OGM" "$OGK")")"

# ---------------------------------------------------------------------------------------------
echo "== t_cas_after_the_temporary_file (R1-19 review 2: I4)"
mkfx "$WORK/cs" > /dev/null 2>&1 || bad "building fixture cs"
CSM="$WORK/cs/main"; CSK=2026-12-01-cas
T "$CSM" new "Cas task" --key "$CSK"; T "$CSM" rule "R1 first"
CSF="$(recf "$CSM" "$CSK")"; CSL="$(git -C "$CSM" rev-parse --path-format=absolute --git-common-dir)/sumela-locks/$CSK.lock"
( PATH="$SHIM:$PATH" TASK_SHIM_SLEEP=4 "$SH" "$TOOL" -C "$CSM" task rule --task "$CSK" "a rule raced inside its write" > "$WORK/cs.out" 2> "$WORK/cs.err"; echo $? > "$WORK/cs.rc" ) &
csp=$!
i=0; while [ ! -d "$CSL" ] && [ $i -lt 100 ]; do sleep 0.1; i=$((i + 1)); done
sleep 2; printf -- '- an edit made by hand while the write slept\n' >> "$CSF"
wait "$csp"
same "the record changed after the temporary file was created, before the rename: exit 1" 1 "$(cat "$WORK/cs.rc")"
has "...said so" "$(cat "$WORK/cs.err")" "changed while this write was prepared"
has "...the hand edit is kept" "$(cat "$CSF")" "- an edit made by hand while the write slept"
hasnt "...the rule is not written" "$(cat "$CSF")" "a rule raced inside its write"
same "...no temporary file left" "" "$(ls -a "$CSM/$TASKS" | grep 'sumela-tmp')"

# ---------------------------------------------------------------------------------------------
echo "== t_secret_shapes_table (R1-19 review 2)"
for s in "rotate the refresh token: store it HttpOnly" "secret: none are kept in the repo" "the pwd: prompt" \
         "never log the password= field" "Asiapacificregionalhq" "keep secret=xyz" "set api_key=abc" "akiaabcdefghijklmnop in lower case" \
         "AKIAABCDEFGHIJKLMNOPQ is 17 long" "the sk-ant- and gho_ prefixes are never logged" "glpat-tokens-are-forbidden-in-this-repository" "xoxo-2026"; do
  T "$FM" note --task 2026-12-02-fol -- "$s"
  same "not a secret (exit 0): $(printf '%s' "$s" | cut -c1-24)..." 0 "$RC"
done
# access tokens by their host's prefix, none of them real [R1-21 review: B13]
for s in "password=hunter2" "token: ghp_abc123def456" "api_key=XYZ12345" "key AKIAABCDEFGHIJKLMNOP." "secret=abcdef" \
         "use gh""p_16C7e42F292c6912E7710c838347Ae17" "use gh""o_16C7e42F292c6912E7710c838347Ae17" "use gh""s_16C7e42F292c6912E7710c838347Ae17" "use gh""u_16C7e42F292c6912E7710c838347Ae17" \
         "use github_""pat_11ABCDEFG0123456789_abcdef" "use sk-""ant-api03-AbC123dEf456GhI789" "use sk-""proj-AbC123dEf456GhI789" "use xox""b-123456789012-abcdef" "use gl""pat-AbC123dEf456GhI78"; do
  T "$FM" rule --task 2026-12-02-fol -- "$s"
  same "a secret (exit 3): $(printf '%s' "$s" | cut -c1-10)..." 3 "$RC"
  hasnt "...the value is never printed" "$ERR" "$s"
done

# ---------------------------------------------------------------------------------------------
echo "== t_symlinked_wiki_dir_refused (R1-19 review 2)"
mkfx "$WORK/sl" > /dev/null 2>&1 || bad "building fixture sl"
SLM="$WORK/sl/main"
if [ "$LINKS" = true ]; then
mv "$SLM/docs/second-brain/wiki" "$SLM/docs/real-wiki" && ln -s ../real-wiki "$SLM/docs/second-brain/wiki"
T "$SLM" new "Through the wiki link" --key 2026-12-01-wlink
same "the wiki directory a link inside the work tree: exit 3" 3 "$RC"
has "...naming it" "$ERR" "docs/second-brain/wiki is a symbolic link"
[ -e "$SLM/docs/real-wiki/_tasks" ] && bad "...nothing written through it" || ok "...nothing written through it"
rm "$SLM/docs/second-brain/wiki"; mkdir -p "$WORK/sl/outside-wiki"; ln -s "$WORK/sl/outside-wiki" "$SLM/docs/second-brain/wiki"
T "$SLM" new "Through the wiki link" --key 2026-12-01-wlink
same "the wiki directory a link out of the work tree: exit 3" 3 "$RC"
same "...nothing written outside" "" "$(ls -A "$WORK/sl/outside-wiki")"
else skip "a linked wiki directory (ln -s makes a copy here)"; fi

# ---------------------------------------------------------------------------------------------
echo "== t_reinstate_is_the_agents (R1-19 review 2)"
T "$RM" new "Reinstate task" --key 2026-12-03-rein
RIF="$(recf "$RM" 2026-12-03-rein)"
T "$RM" rule --task 2026-12-03-rein "a rule to bring back"; T "$RM" lift --task 2026-12-03-rein R1 "dropped"
T "$RM" rule --task 2026-12-03-rein --reinstate "a rule to bring back"
same "--reinstate without --by: exit 0, R2" "0 R2" "$RC $(printf '%s' "$OUT" | sed -n 's/^\(R[0-9]*\): recorded.*/\1/p')"
has "...recorded as the agent's" "$(cat "$RIF")" "- R2 $DOT $TODAY $DOT agent $DOT a rule to bring back"
has "...unconfirmed until the user confirms it" "$OUT" "R2 is unconfirmed: it binds only after the user confirms it (task confirm R2)"
T "$RM" lift --task 2026-12-03-rein R2 "dropped again"
T "$RM" rule --task 2026-12-03-rein --reinstate --by user "a rule to bring back"
has "--reinstate --by user: the user's" "$(cat "$RIF")" "- R3 $DOT $TODAY $DOT user $DOT a rule to bring back"

# ---------------------------------------------------------------------------------------------
echo "== t_copy_tiers (R1-19 review 3: B1)"
mkfx "$WORK/tr" > /dev/null 2>&1 || bad "building fixture tr"
TRM="$WORK/tr/main"; TRK=2026-12-01-tiers
T "$TRM" new "Tier task" --key "$TRK"; T "$TRM" rule "R1 on the base"
git -C "$TRM" add -A && git -C "$TRM" commit -qm "docs(memory): record" && git -C "$TRM" push -q origin main && git -C "$TRM" fetch -q origin
git -C "$TRM" worktree add -q -b task/u "$WORK/tr/U" main
T "$WORK/tr/U" rule --task "$TRK" "R2 only on an unmerged branch"
git -C "$WORK/tr/U" commit -qam u && git -C "$WORK/tr/U" push -q origin task/u
git -C "$TRM" worktree remove "$WORK/tr/U"
git -C "$TRM" reset -q --hard HEAD~1
T "$TRM" show --task "$TRK" --payload
same "no copy here, a base's copy and a newer one on an unmerged branch: the base's binds (tier 2)" "R1" "$(inforce R "$(printf '%s\n' "$OUT" | sed -n '/^TASK_GROUND_RULES/,/^TASK_DECISIONS/p')")"
has "...TASK_SOURCE names it (C1), and that copies differ" "$OUT" "TASK_SOURCE: origin/main (this checkout has no copy; copies differ $MDASH choose with --copy)"
has "...TASK_COPIES names the other" "$OUT" "TASK_COPIES: 1 difference on task/u, origin/task/u $MDASH task show --task $TRK --copies"
has "...the notice says why" "$ERR" "reading the copy on origin/main (a base)"
# tier 3: a branch the checkout's history holds, over a newer unmerged one
git -C "$TRM" worktree add -q -b task/p "$WORK/tr/P" HEAD
T "$WORK/tr/P" new "Parent tier" --key 2026-12-02-ptier; T "$WORK/tr/P" rule --task 2026-12-02-ptier "R1 on p"
git -C "$WORK/tr/P" add -A && git -C "$WORK/tr/P" commit -qm p
git -C "$TRM" worktree add -q -b task/q "$WORK/tr/Q" task/p
T "$WORK/tr/Q" rule --task 2026-12-02-ptier "R2 newer on q"; git -C "$WORK/tr/Q" commit -qam q
git -C "$TRM" worktree add -q -b task/z "$WORK/tr/Z" task/p
git -C "$WORK/tr/Z" rm -q "$TASKS/2026-12-02-ptier.md" && git -C "$WORK/tr/Z" commit -qm "drop the record here"
git -C "$TRM" worktree remove "$WORK/tr/P"; git -C "$TRM" worktree remove "$WORK/tr/Q"
T "$WORK/tr/Z" show --task 2026-12-02-ptier --payload
same "a ref this branch's history holds binds over a newer unmerged one (tier 3)" "R1" "$(inforce R "$(printf '%s\n' "$OUT" | sed -n '/^TASK_GROUND_RULES/,/^TASK_DECISIONS/p')")"
has "...TASK_SOURCE" "$OUT" "TASK_SOURCE: task/p (this checkout has no copy; copies differ $MDASH choose with --copy)"
has "...the notice says why" "$ERR" "reading the copy on task/p (a branch in this branch's history)"
# tier 4: a local branch's copy before a newer one that is on a pushed ref only [R1-21 review 2: C1]
LTK=2026-11-04-ltier; git -C "$TRM" worktree add -q -b task/l "$WORK/tr/L" HEAD
T "$WORK/tr/L" new "Local tier" --key "$LTK"; T "$WORK/tr/L" rule --task "$LTK" "R1 of my branch"
LC_ALL=C sed "s/$TODAY/2026-12-01/g" "$WORK/tr/L/$TASKS/$LTK.md" > "$WORK/x" && cat "$WORK/x" > "$WORK/tr/L/$TASKS/$LTK.md"
git -C "$WORK/tr/L" add -A && git -C "$WORK/tr/L" commit -qm l; git -C "$WORK/tr/L" checkout -q -b tmp/l
T "$WORK/tr/L" rule --task "$LTK" "R2 pushed by someone"; git -C "$WORK/tr/L" commit -qam x && git -C "$WORK/tr/L" push -q origin tmp/l:chore/x; git -C "$TRM" fetch -q origin
git -C "$TRM" worktree remove --force "$WORK/tr/L"; git -C "$TRM" branch -q -D tmp/l
LTME="$(git -C "$TRM" config sumela.devKey)"; T "$TRM" show --task "$LTK" --payload
same "a local branch's copy binds over a newer one on a pushed ref only (tier 4)" "R1" "$(inforce R "$(printf '%s\n' "$OUT" | sed -n '/^TASK_GROUND_RULES/,/^TASK_DECISIONS/p')")"
has "...TASK_SOURCE" "$OUT" "TASK_SOURCE: task/l (this checkout has no copy; an unmerged branch outside this branch's line; copies differ $MDASH choose with --copy)"
has "...the pushed one is named as differing" "$OUT" "on origin/chore/x $MDASH task show --task $LTK --copies"
git -C "$TRM" config sumela.devKey someone-else; T "$TRM" show --task "$LTK" --payload
same "...a teammate's record, their branch once checked out here: what they pushed since binds" "R1 R2" "$(inforce R "$(printf '%s\n' "$OUT" | sed -n '/^TASK_GROUND_RULES/,/^TASK_DECISIONS/p')")"
git -C "$TRM" config sumela.devKey "$LTME"
T "$TRM" show --task "$LTK" --copies; same "...--copies: the local one is the one shown" "task/l" "$(printf '%s\n' "$OUT" | sed -n 's/^\([^ ]*\) .*, shown$/\1/p')"
# within a tier the DATE of updated comes first, then the file's mtime: a Continue Point's full
# stamp never beats a later entry of the same day
git -C "$TRM" worktree add -q -b task/d1 "$WORK/tr/D1" HEAD; git -C "$TRM" worktree add -q -b task/d2 "$WORK/tr/D2" HEAD
T "$WORK/tr/D1" new "Date task" --key 2026-12-03-dates
mkdir -p "$WORK/tr/D2/$TASKS"
LC_ALL=C awk -v d="$DOT" -v t="$TODAY" '/^## Continue Point$/ { print; skip = 1; next } skip && /^## / { skip = 0 } skip { next } { print } /^## Task Ground Rules$/ { print "- R1 " d " " t " " d " user " d " written later the same day" }' \
  "$(recf "$WORK/tr/D1" 2026-12-03-dates)" > "$(recf "$WORK/tr/D2" 2026-12-03-dates)"
touch -t 202001010000 "$(recf "$WORK/tr/D1" 2026-12-03-dates)"
T "$TRM" show --task 2026-12-03-dates --rules
same "two worktree copies, one day: the later file binds, not the later stamp" "R1" "$(inforce R "$OUT")"
has "...from D2" "$ERR" "reading the copy on worktree $(gp "$WORK/tr/D2") (a live worktree)"

# ---------------------------------------------------------------------------------------------
echo "== t_attach_and_from_choose_a_copy (R1-19 review 3: B1, --copy)"
mkfx "$WORK/t4" > /dev/null 2>&1 || bad "building fixture t4"
T4M="$WORK/t4/main"; T4K=2026-12-01-unmerged
git -C "$T4M" worktree add -q -b task/x1 "$WORK/t4/X1" main
T "$WORK/t4/X1" new "Unmerged task" --key "$T4K"; T "$WORK/t4/X1" rule --task "$T4K" "R1 on x1"
git -C "$WORK/t4/X1" add -A && git -C "$WORK/t4/X1" commit -qm x1 && git -C "$WORK/t4/X1" push -q origin task/x1
git -C "$T4M" worktree add -q -b task/x2 "$WORK/t4/X2" task/x1
T "$WORK/t4/X2" rule --task "$T4K" "R2 on x2"; git -C "$WORK/t4/X2" commit -qam x2 && git -C "$WORK/t4/X2" push -q origin task/x2
git -C "$T4M" worktree remove "$WORK/t4/X1"; git -C "$T4M" worktree remove "$WORK/t4/X2"; git -C "$T4M" branch -q -D task/x1 task/x2
git -C "$T4M" worktree add -q -b task/n "$WORK/t4/N" main
T "$T4M" attach --task "$T4K" --worktree "$WORK/t4/N"
same "attach: only copies on unmerged branches outside the line, and they differ: exit 3" 3 "$RC"
L1="$(printf '%s\n' "$ERR" | grep -F 'and the copies differ (')"
has "...naming the copies and --copy" "$L1" "and the copies differ (origin/task/x"
has "...x1 among them" "$L1" "origin/task/x1"
has "...x2 among them" "$L1" "origin/task/x2"
has "...the one that would be used (x2, or x1 when both were committed in one second) [R1-19 review 5]" "$L1" "; the one that would be used is on origin/task/x"
has "..." "$L1" " (an unmerged branch outside this branch's line). Choose one with --copy <where>"
[ -e "$(recf "$WORK/t4/N" "$T4K")" ] && bad "...nothing written" || ok "...nothing written"
T "$T4M" attach --task "$T4K" --worktree "$WORK/t4/N" --copy origin/task/bogus
same "--copy that names no copy: exit 3" 3 "$RC"
has "..." "$ERR" "--copy origin/task/bogus: no copy of $T4K is there"
T "$T4M" attach --task "$T4K" --worktree "$WORK/t4/N" --copy origin/task/x1
same "--copy origin/task/x1: exit 0" 0 "$RC"
has "...said so, the ref named as --copies names it" "$OUT" "(copied from origin/task/x1 (chosen with --copy))"
same "...that copy" "R1" "$(inforce R "$(cat "$(recf "$WORK/t4/N" "$T4K")")")"
git -C "$T4M" worktree remove --force "$WORK/t4/N"
T "$T4M" new "From unmerged" --key 2026-12-02-fromun --from "$T4K"
same "new --from the same: exit 3" 3 "$RC"
has "..." "$ERR" "task new \"<title>\" --from $T4K --copy <where>"
T "$T4M" new "From unmerged" --key 2026-12-02-fromun --from "$T4K" --copy origin/task/x2
same "new --from --copy origin/task/x2: exit 0" 0 "$RC"
same "...carries that copy's rules" "R1 R2" "$(inforce R "$(cat "$(recf "$T4M" 2026-12-02-fromun)")")"
T "$T4M" new "No from" --key 2026-12-02-nofrom --copy origin/task/x2
same "--copy without --from: exit 2" 2 "$RC"
# one copy only, outside the line: taken, with a notice
mkfx "$WORK/t5" > /dev/null 2>&1 || bad "building fixture t5"
T5M="$WORK/t5/main"
git -C "$T5M" worktree add -q -b task/o "$WORK/t5/O" main
T "$WORK/t5/O" new "Only unmerged" --key 2026-12-01-only; git -C "$WORK/t5/O" add -A && git -C "$WORK/t5/O" commit -qm o && git -C "$WORK/t5/O" push -q origin task/o
git -C "$T5M" worktree remove "$WORK/t5/O"; git -C "$T5M" branch -q -D task/o
git -C "$T5M" worktree add -q -b task/m "$WORK/t5/M" main
T "$T5M" attach --task 2026-12-01-only --worktree "$WORK/t5/M"
same "the only copy, outside the line: attach goes on (exit 0)" 0 "$RC"
has "...with a notice saying where it comes from" "$ERR" "reading the copy on origin/task/o (an unmerged branch outside this branch's line)"

# ---------------------------------------------------------------------------------------------
echo "== t_adoption_never_ignores_a_lift (R1-19 review 3: B2)"
mkfx "$WORK/lf" > /dev/null 2>&1 || bad "building fixture lf"
LFM="$WORK/lf/main"; LFK=2026-12-01-lifts; LA="$WORK/lf/A"; LB="$WORK/lf/B"; LC="$WORK/lf/C"
T "$LFM" new "Lift task" --key "$LFK"; T "$LFM" rule "R1 base"
git -C "$LFM" worktree add -q -b task/a "$LA" main
T "$LFM" attach --task "$LFK" --worktree "$LA"; memcommit
git -C "$LFM" worktree add -q -b task/b "$LB" task/a; git -C "$LFM" worktree add -q -b task/c "$LC" task/a
T "$LB" rule --task "$LFK" "R2 shared rule"
T "$LC" rule --task "$LFK" "R2 shared rule"
has "C adopts B's R2" "$OUT" "R2: adopted from worktree $(gp "$LB")"
T "$LC" lift --task "$LFK" R2 "dropped on C"
LAF="$(recf "$LA" "$LFK")"; cp "$LAF" "$WORK/lf.before"
T "$LA" confirm --task "$LFK" R2
same "confirm of an ID in force on B but lifted on C: exit 3" 3 "$RC"
has "...naming where, the strike and that copy's owner_key" "$ERR" "on worktree $(gp "$LC") it is struck (lifted $TODAY: dropped on C; that copy's owner_key: dev-one)"
has "...and --reinstate" "$ERR" "restate it with --reinstate (add --by user when the user said it)"
T "$LA" rule --task "$LFK" "R2 shared rule"
same "restating that text: exit 3" 3 "$RC"
has "..." "$ERR" "this text is R2 on worktree $(gp "$LC"), struck there (lifted $TODAY: dropped on C"
same "...nothing written" "$(cat "$WORK/lf.before")" "$(cat "$LAF")"
T "$LA" show --task "$LFK" --rules
has "notices: R2 in force only there (B)" "$ERR" "on worktree $(gp "$LB")"
has "...and R2 lifted there (C), though this copy does not hold R2" "$ERR" "notice: record $LFK: on worktree $(gp "$LC"): R2 lifted there"
T "$LA" show --task "$LFK" --copies
has "--copies too" "$OUT" "  R2 lifted there"
T "$LA" rule --task "$LFK" --reinstate "R2 shared rule"
same "--reinstate records it anew" "0 R3" "$RC $(printf '%s' "$OUT" | sed -n 's/^\(R[0-9]*\): recorded.*/\1/p')"
has "...as the agent's" "$(cat "$LAF")" "- R3 $DOT $TODAY $DOT agent $DOT R2 shared rule"
T "$LA" lift --task "$LFK" R2 "lift it here too"
same "lift of an ID struck on C: exit 0" 0 "$RC"
has "...its struck form adopted" "$OUT" "R2: adopted from worktree $(gp "$LC") in its struck form"
has "..." "$(cat "$LAF")" "- ~~R2 $DOT $TODAY $DOT user $DOT R2 shared rule~~ $MDASH lifted $TODAY: dropped on C"
T "$LB" decide --task "$LFK" "D1 on B"; T "$LC" decide --task "$LFK" "D1 on B"; T "$LC" decide --task "$LFK" "D2 on C"
T "$LC" supersede --task "$LFK" D1 --by D2 "C replaces it"
T "$LA" decide --task "$LFK" "D3 on A"
T "$LA" supersede --task "$LFK" D3 --by D1 "use B's"
same "supersede --by an ID superseded on C: exit 3" 3 "$RC"
has "..." "$ERR" "D1 is not in $TASKS/$LFK.md, and on worktree $(gp "$LC") it is struck (superseded by D2"
hasnt "...without that copy's owner_key [R1-19 review 4]" "$ERR" "owner_key"
T "$LA" rule --task "$LFK" "R1 base"
T "$LA" rule --task "$LFK" "R1 base"
has "the text here in force: unchanged" "$OUT" "R1: already recorded"
T "$LA" confirm --task "$LFK" D1
same "confirm D<n>: a usage error (C3)" 2 "$RC"
has "...saying how decisions are confirmed" "$ERR" "decisions are confirmed by restating them: task decide \"<text>\" --by user"

# ---------------------------------------------------------------------------------------------
echo "== t_text_from_other_copies_is_checked (R1-19 review 3: B3)"
mkfx "$WORK/bx" > /dev/null 2>&1 || bad "building fixture bx"
BXM="$WORK/bx/main"; BXK=2026-12-01-copied; BXA="$WORK/bx/A"; BXB="$WORK/bx/B"
T "$BXM" new "Copied task" --key "$BXK"; T "$BXM" rule "R1 base"
git -C "$BXM" worktree add -q -b task/a "$BXA" main
T "$BXM" attach --task "$BXK" --worktree "$BXA"; memcommit
git -C "$BXM" worktree add -q -b task/b "$BXB" task/a
printf -- '- R5 %s %s %s user %s upload with AKIAABCDEFGHIJKLMNOP\n- R6 %s %s %s user %s bidi \342\200\256 inside\n' "$DOT" "$TODAY" "$DOT" "$DOT" "$DOT" "$TODAY" "$DOT" "$DOT" > "$WORK/ins"
LC_ALL=C awk -v f="$WORK/ins" '{ print } /^## Task Ground Rules$/ { while ((getline l < f) > 0) print l }' "$(recf "$BXB" "$BXK")" > "$WORK/x" && cp "$WORK/x" "$(recf "$BXB" "$BXK")"
cp "$(recf "$BXA" "$BXK")" "$WORK/bx.before"
T "$BXA" lift --task "$BXK" R5 "x"
same "adopting a line that holds a secret: exit 3" 3 "$RC"
has "...naming the copy and the ID" "$ERR" "R5 on worktree $(gp "$BXB") holds a secret (an access key id); it is not copied here"
hasnt "...never printing it" "$ERR" "AKIAABCDEFGHIJKLMNOP"
T "$BXA" confirm --task "$BXK" R6
same "a line with a bidi control: exit 3" 3 "$RC"
has "..." "$ERR" "R6 on worktree $(gp "$BXB") holds an invisible character (a line or paragraph separator, a C1, bidi or format control)"
same "...nothing written" "$(cat "$WORK/bx.before")" "$(cat "$(recf "$BXA" "$BXK")")"
git -C "$BXM" worktree add -q -b task/n "$WORK/bx/N" main
T "$BXM" attach --task "$BXK" --worktree "$WORK/bx/N" --copy "worktree $(gp "$BXB")"
same "attach copying a copy that holds a secret: exit 3" 3 "$RC"
has "...naming the copy, the entry and its line" "$ERR" "the copy on worktree $(gp "$BXB") holds a secret (an access key id) in R5 (its line"
[ -e "$(recf "$WORK/bx/N" "$BXK")" ] && bad "...nothing written" || ok "...nothing written"
T "$BXM" new "From the bad copy" --key 2026-12-02-frombad --from "$BXK" --copy "worktree $(gp "$BXB")"
same "new --from carrying it: exit 3" 3 "$RC"
has "..." "$ERR" "in R5 (its line"
T "$BXM" new "From the good copy" --key 2026-12-02-fromgood --from "$BXK" --copy "worktree $(gp "$BXA")"
same "...the clean copy: exit 0" 0 "$RC"
for s in "use Bearer abcdefgh12345678 for the call" "a jwt eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.c2ln here"; do
  T "$BXA" rule --task "$BXK" -- "$s"
  same "a secret shape as input (exit 3): $(printf '%s' "$s" | cut -c1-14)..." 3 "$RC"
done

# ---------------------------------------------------------------------------------------------
echo "== t_output_is_sanitized (R1-19 review 3: B3)"
mkfx "$WORK/so" > /dev/null 2>&1 || bad "building fixture so"
SOM="$WORK/so/main"; SOK=2026-12-01-shown
T "$SOM" new "Shown task" --key "$SOK"; T "$SOM" rule "R1 plain $(printf '\303\266l\303\247\303\274m \304\260\303\247erik') stays"
SOF="$(recf "$SOM" "$SOK")"
printf -- '- R2 %s %s %s user %s bidi \342\200\256 over, c1 \302\205 and \342\200\217 mark\n- R3 %s %s %s user %s password=hunter2 then Bearer abcdefgh12345678\n- R4 %s %s %s user %s jwt eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.c2ln key AKIAABCDEFGHIJKLMNOP\n- R5 %s %s %s user %s a\ttab and a bell \007 too\n' \
  "$DOT" "$TODAY" "$DOT" "$DOT" "$DOT" "$TODAY" "$DOT" "$DOT" "$DOT" "$TODAY" "$DOT" "$DOT" "$DOT" "$TODAY" "$DOT" "$DOT" > "$WORK/ins"
printf -- '- D1 %s %s %s user %s clone https://bob:hunter2@git.example.com/x %s task\n' "$DOT" "$TODAY" "$DOT" "$DOT" "$ARROW" > "$WORK/ins2"
LC_ALL=C awk -v f="$WORK/ins" -v g="$WORK/ins2" '/^title: / { print "title: token: abc123 in the title"; next } { print } /^## Task Ground Rules$/ { while ((getline l < f) > 0) print l } /^## Task Decisions$/ { while ((getline l < g) > 0) print l }' "$SOF" > "$WORK/x" && cp "$WORK/x" "$SOF"
T "$SOM" show --payload
has "bidi, C1 and marks print as ?" "$OUT" "- R2 $DOT $TODAY $DOT user $DOT bidi ? over, c1 ? and ? mark"
has "a password value and a bearer token are redacted" "$OUT" "password=[redacted] then Bearer [redacted]"
has "a JWT and an access key id too" "$OUT" "jwt [redacted] key [redacted]"
has "a tab and a bell print as ?" "$OUT" "a?tab and a bell ? too"
has "a URL's password" "$OUT" "clone https://[redacted]@git.example.com/x"
has "legitimate UTF-8 prints as it is" "$OUT" "R1 plain $(printf '\303\266l\303\247\303\274m \304\260\303\247erik') stays"
hasnt "...hunter2 nowhere" "$OUT" "hunter2"
T "$SOM" show --json
has "--json: the title redacted" "$OUT" "\"title\": \"token: [redacted] in the title\""
T "$SOM" show
hasnt "the default mode: nothing raw" "$OUT$ERR" "hunter2"
T "$SOM" list
has "list: the title redacted" "$OUT" "token: [redacted] in the title"
T "$SOM" show --handoff-block
hasnt "--handoff-block: no bidi control" "$OUT" "$(printf '\342\200\256')"

# ---------------------------------------------------------------------------------------------
echo "== t_stdout_names_the_copies (R1-19 review 3: C1)"
T "$XA" show --task "$XK" --payload
has "--payload: TASK_SOURCE this checkout" "$OUT" "TASK_SOURCE: this checkout"
has "...TASK_COPIES names feat-x's differences" "$OUT" "TASK_COPIES: 1 difference on origin/feat-x $MDASH task show --task $XK --copies"
T "$XA" show --task "$XK" --rules
same "--rules ends with the (copies: ...) line" "(copies: 1 difference on origin/feat-x $MDASH task show --task $XK --copies)" "$(printf '%s\n' "$OUT" | tail -1)"
T "$XA" show --task "$XK" --handoff-block
same "--handoff-block too" "(copies: 1 difference on origin/feat-x $MDASH task show --task $XK --copies)" "$(printf '%s\n' "$OUT" | tail -1)"
T "$XA" show --task "$XK" --json
has "--json: source" "$OUT" "\"source\": \"this checkout\","
has "...copy_differences" "$OUT" "\"copy_differences\": 1,"
has "...copy_differences_on" "$OUT" "\"copy_differences_on\": [\"origin/feat-x\"],"
T "$RM3" show --task 2026-10-01-old-only --rules
same "an unmerged branch outside the line is flagged on stdout" "(copies: source origin/task/old (this checkout has no copy; an unmerged branch outside this branch's line))" "$(printf '%s\n' "$OUT" | tail -1)"
T "$RM3" show --task 2026-10-01-old-only --json
has "...and in --json" "$OUT" "\"source_outside_line\": true,"

# ---------------------------------------------------------------------------------------------
echo "== t_one_attach_message (R1-19 review 3: C4)"
mkfx "$WORK/c4" > /dev/null 2>&1 || bad "building fixture c4"
C4M="$WORK/c4/main"; C4K=2026-12-01-race
T "$C4M" new "Race task" --key "$C4K"
git -C "$C4M" worktree add -q -b task/r "$WORK/c4/R" main
mkdir -p "$WORK/c4/R/$TASKS" && mv "$(recf "$C4M" "$C4K")" "$(recf "$WORK/c4/R" "$C4K")"
for i in 1 2 3; do ( "$SH" "$TOOL" -C "$WORK/c4/R" task rule "concurrent first write $i" > "$WORK/c4.$i" 2>&1; echo $? > "$WORK/c4.$i.rc" ) & done; wait
same "three first writes at once on a new branch: all land" "0 0 0" "$(cat "$WORK/c4.1.rc") $(cat "$WORK/c4.2.rc") $(cat "$WORK/c4.3.rc")"
same "...one says it attached" 1 "$(cat "$WORK/c4.1" "$WORK/c4.2" "$WORK/c4.3" | grep -c "^attached $C4K to branch task/r")"
same "...one block" 1 "$(grep -c '^### task/r$' "$(recf "$WORK/c4/R" "$C4K")")"

# ---------------------------------------------------------------------------------------------
echo "== t_writes_never_pick_silently (R1-19 review 4: F1)"
mkfx "$WORK/w1" > /dev/null 2>&1 || bad "building fixture w1"
W1M="$WORK/w1/main"; W1K=2026-12-01-pick; W1A="$WORK/w1/A"; W1B="$WORK/w1/B"
T "$W1M" new "Pick task" --key "$W1K"; T "$W1M" rule "R1 base"
git -C "$W1M" worktree add -q -b task/a "$W1A" main
T "$W1M" attach --task "$W1K" --worktree "$W1A"; memcommit
git -C "$W1M" worktree add -q -b task/n1 "$WORK/w1/N1" main
T "$W1M" attach --task "$W1K" --worktree "$WORK/w1/N1"
same "attach from a checkout without a copy, the copies agreeing: exit 0" 0 "$RC"
git -C "$W1M" worktree add -q -b task/b "$W1B" task/a
T "$W1B" rule --task "$W1K" "R2 on b"
T "$W1M" new "From pick" --key 2026-12-02-frompick --from "$W1K"
same "new --from without a copy here, the copies differing, on tier 1: exit 3" 3 "$RC"
L1="$(printf '%s\n' "$ERR" | grep -F 'and the copies differ (')"
has "...naming them and --copy" "$L1" "task new --from $W1K: this checkout has no copy of $W1K, and the copies differ (worktree "
for l in "worktree $(gp "$W1B")" "worktree $(gp "$W1A")" "worktree $(gp "$WORK/w1/N1")" "task/a, task/b)"; do has "...$l among them" "$L1" "$l"; done
has "...the one that would be used, a live worktree's, and the way out" "$L1" " (a live worktree). Choose one with --copy <where>"
has "..." "$ERR" "task new \"<title>\" --from $W1K --copy <where>"
T "$W1M" new "From pick" --key 2026-12-02-frompick --from "$W1K" --copy "worktree $(gp "$W1B")"
same "...--copy chooses: exit 0, B's entries" "0 R1 R2" "$RC $(inforce R "$(cat "$(recf "$W1M" 2026-12-02-frompick)")")"

# ---------------------------------------------------------------------------------------------
echo "== t_invisible_characters (R1-19 review 4: F3)"
for c in '\342\200\213' '\342\201\240' '\357\273\277' '\363\240\200\201' '\363\240\204\200' '\357\270\217\357\270\216' '\341\240\216' '\357\277\271' '\342\201\252'; do
  T "$W1A" note --task "$W1K" -- "$(printf "an invisible ${c} character")"
  same "refused as input (exit 2): $c" 2 "$RC"
done
has "...said so" "$ERR" "holds an invisible character"
EMO="$(printf 'family \360\237\221\250\342\200\215\360\237\221\251\342\200\215\360\237\221\247, flag \360\237\207\271\360\237\207\267, heart \342\235\244\357\270\217, \331\205\333\214\342\200\214\330\261\331\210\331\205, co\302\255op')"
T "$W1A" note --task "$W1K" -- "$EMO"
same "emoji sequences, a flag, one VS16, ZWNJ and a soft hyphen: accepted" 0 "$RC"
T "$W1A" show --task "$W1K" --open-items
has "...and printed unchanged" "$OUT" "$EMO"
printf -- '- N8 %s %s %s agent %s zw\342\200\213sp, tag \363\240\200\201, bom\357\273\277 and two \357\270\200\357\270\201 vs\n' "$DOT" "$TODAY" "$DOT" "$DOT" > "$WORK/ins"
LC_ALL=C awk -v f="$WORK/ins" '{ print } /^## Agent Notes$/ { while ((getline l < f) > 0) print l }' "$(recf "$W1A" "$W1K")" > "$WORK/x" && cp "$WORK/x" "$(recf "$W1A" "$W1K")"
T "$W1A" show --task "$W1K" --open-items
has "a hand edit: each invisible character prints as ?" "$OUT" "zw?sp, tag ?, bom? and two ?? vs"
printf -- '- R7 %s %s %s user %s a zero\342\200\213width join\n' "$DOT" "$TODAY" "$DOT" "$DOT" > "$WORK/ins"
LC_ALL=C awk -v f="$WORK/ins" '{ print } /^## Task Ground Rules$/ { while ((getline l < f) > 0) print l }' "$(recf "$W1B" "$W1K")" > "$WORK/x" && cp "$WORK/x" "$(recf "$W1B" "$W1K")"
T "$W1A" lift --task "$W1K" R7 "from b"
same "adopting a line with an invisible character: exit 3" 3 "$RC"
has "..." "$ERR" "R7 on worktree $(gp "$W1B") holds an invisible character"

# ---------------------------------------------------------------------------------------------
echo "== t_stamps_capped_and_both_ways (R1-19 review 4: F4)"
mkfx "$WORK/sc4" > /dev/null 2>&1 || bad "building fixture sc4"
S4M="$WORK/sc4/main"; S4K=2026-12-01-capped
LATER="$(date -u -d '+23 hours' +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v+23H +%Y-%m-%dT%H:%M:%SZ)"
git -C "$S4M" worktree add -q -b task/e1 "$WORK/sc4/E1" main; git -C "$S4M" worktree add -q -b task/e2 "$WORK/sc4/E2" main
T "$WORK/sc4/E1" new "Capped task" --key "$S4K"
mkdir -p "$WORK/sc4/E2/$TASKS"
LC_ALL=C awk -v d="$DOT" -v t="$TODAY" '{ print } /^## Task Ground Rules$/ { print "- R1 " d " " t " " d " user " d " written on e2" }' "$(recf "$WORK/sc4/E1" "$S4K")" > "$(recf "$WORK/sc4/E2" "$S4K")"
LC_ALL=C awk -v s="$LATER" -v d="$DOT" '{ print } /^### task\/e1$/ { getline; print "- " s " " d " stamped ahead of the clock " d " checkpoint: -" }' "$(recf "$WORK/sc4/E1" "$S4K")" > "$WORK/x" && cp "$WORK/x" "$(recf "$WORK/sc4/E1" "$S4K")"
touch -t 202001010000 "$(recf "$WORK/sc4/E1" "$S4K")"
T "$S4M" show --task "$S4K" --rules
same "a stamp ahead of the clock never wins a no-copy read: e2's later file binds" "R1" "$(inforce R "$OUT")"
has "...reading e2's copy" "$ERR" "reading the copy on worktree $(gp "$WORK/sc4/E2") (a live worktree)"
mkdir -p "$S4M/$TASKS"
for k in 2026-12-01-zz-ahead 2026-12-01-aa-ahead; do
  printf -- '---\ntype: task\ntask: %s\ntitle: %s\nowner: Fixture Dev\nowner_key: dev-one\nstatus: active\ncreated: %s\nspec: -\nplan: -\n---\n\n# Task\n\n## Task Ground Rules\n\n## Task Decisions\n\n## Open Questions\n\n## Agent Notes\n\n## Continue Point\n\n## Sessions\n\n## Close-out\n' "$k" "$k" "$LATER" > "$S4M/$TASKS/$k.md"
done
LATER2="$(date -u -d '+22 hours' +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v+22H +%Y-%m-%dT%H:%M:%SZ)"
sed "s/^created: .*/created: $LATER2/" "$S4M/$TASKS/2026-12-01-aa-ahead.md" > "$WORK/x" && cp "$WORK/x" "$S4M/$TASKS/2026-12-01-aa-ahead.md"
T "$S4M" list
same "list: stamps ahead of the clock rank as now, then by key" "2026-12-01-aa-ahead 2026-12-01-zz-ahead" "$(printf '%s\n' "$OUT" | sed -n 's/^\(2026-12-01-[a-z]*-ahead\) .*/\1/p' | tr '\n' ' ' | sed 's/ $//')"
# both ways only when the copy shown is not this checkout's [R1-19 review 5]
git -C "$S4M" worktree add -q -b task/e3 "$WORK/sc4/E3" main
cp "$(recf "$WORK/sc4/E2" "$S4K")" "$WORK/x"; mkdir -p "$WORK/sc4/E3/$TASKS"
LC_ALL=C awk -v d="$DOT" -v t="$TODAY" '{ print } /^## Task Ground Rules$/ { print "- R9 " d " " t " " d " user " d " only on e3" }' "$WORK/x" > "$(recf "$WORK/sc4/E3" "$S4K")"
T "$WORK/sc4/E3" show --task "$S4K" --payload
has "this checkout's copy shown, the others only behind it: TASK_COPIES: None [R1-19 review 5]" "$OUT" "TASK_COPIES: None"
hasnt "...no notice of what only this copy holds" "$ERR" "only in the copy shown"
T "$WORK/sc4/E3" show --task "$S4K" --open-items
hasnt "...no (copies: ...) line" "$OUT" "(copies:"
T "$S4M" show --task "$S4K" --copy "worktree $(gp "$WORK/sc4/E3")" --payload
L1="$(printf '%s\n' "$ERR" | grep -F ': R9 only in the copy shown')"
has "the same copy read from main, not this checkout's: an entry only in it counts as a difference" "$L1" "worktree $(gp "$WORK/sc4/E1")"
has "...on E1 and E2 (the worktree list's order)" "$L1" "worktree $(gp "$WORK/sc4/E2")"
L1="$(printf '%s\n' "$OUT" | grep -F 'TASK_COPIES: ')"
has "...in TASK_COPIES" "$L1" "TASK_COPIES: 2 differences on worktree "
has "..." "$L1" "worktree $(gp "$WORK/sc4/E1")"
has "..." "$L1" "worktree $(gp "$WORK/sc4/E2")"
T "$S4M" show --task "$S4K" --copy "worktree $(gp "$WORK/sc4/E3")" --open-items
L1="$(printf '%s\n' "$OUT" | tail -1)"
has "--open-items ends with the (copies: ...) line" "$L1" "(copies: source worktree $(gp "$WORK/sc4/E3") (chosen with --copy); 2 differences on worktree "
has "..." "$L1" "worktree $(gp "$WORK/sc4/E1")"
has "..." "$L1" "worktree $(gp "$WORK/sc4/E2")"
has "..." "$L1" " $MDASH task show --task $S4K --copies)"
# show --copy
T "$S4M" show --task "$S4K" --copy "worktree $(gp "$WORK/sc4/E1")" --payload
same "show --copy binds the copy named" "" "$(inforce R "$(printf '%s\n' "$OUT" | sed -n '/^TASK_GROUND_RULES/,/^TASK_DECISIONS/p')")"
has "...TASK_SOURCE says so" "$OUT" "TASK_SOURCE: worktree $(gp "$WORK/sc4/E1") (chosen with --copy)"
has "...the notice too" "$ERR" "reading the copy on worktree $(gp "$WORK/sc4/E1") (chosen with --copy)"
T "$S4M" show --task "$S4K" --copy "worktree /nowhere"
same "show --copy naming no copy: exit 3" 3 "$RC"

# ---------------------------------------------------------------------------------------------
echo "== t_older_copies_are_quiet (R1-19 review 5: I1)"
mkfx "$WORK/ol" > /dev/null 2>&1 || bad "building fixture ol"
OLM="$WORK/ol/main"; OLK=2026-12-01-older
T "$OLM" new "Older" --key "$OLK"; T "$OLM" rule "R1 base"
git -C "$OLM" worktree add -q -b task/p1 "$WORK/ol/P1" main
T "$OLM" attach --task "$OLK" --worktree "$WORK/ol/P1"; git -C "$WORK/ol/P1" add -A; git -C "$WORK/ol/P1" commit -qm attach
git -C "$OLM" merge -q --no-ff -m "merge p1" task/p1
git -C "$OLM" worktree add -q -b task/p2 "$WORK/ol/P2" main
T "$WORK/ol/P2" rule --task "$OLK" "R2 on p2"; T "$WORK/ol/P2" decide --task "$OLK" "D1 on p2"
T "$WORK/ol/P2" show --task "$OLK" --payload
has "a task branch ahead of the base's and the merged parent's copies: TASK_COPIES: None" "$OUT" "TASK_COPIES: None"
same "...no notice at all" "" "$ERR"
for mo in --rules --handoff-block --open-items; do
  T "$WORK/ol/P2" show --task "$OLK" $mo
  hasnt "...no (copies: ...) line in $mo" "$OUT" "(copies:"
done
T "$WORK/ol/P2" show --task "$OLK" --json
has "...--json: copy_differences 0" "$OUT" "\"copy_differences\": 0,"
T "$WORK/ol/P2" show --task "$OLK" --copies
hasnt "...--copies lists no difference under the older copies" "$OUT" "only in the copy shown"
T "$OLM" show --task "$OLK" --copy "worktree $(gp "$WORK/ol/P2")" --payload
has "...P2's copy read from main (not this checkout's): both ways" "$OUT" "TASK_COPIES: 2 differences on worktree $(gp "$OLM"), worktree $(gp "$WORK/ol/P1") and 3 more"
has "..." "$ERR" "R2 only in the copy shown"

# ---------------------------------------------------------------------------------------------
echo "== t_review4_minors (R1-19 review 4)"
for s in "use Bearer authentication for the API" "MAX_TOKEN=4096 stays the limit" "pwd: /src/v2 is the dir" "MAX_TOKEN=4096, then the rest"; do
  T "$W1A" note --task "$W1K" -- "$s"
  same "not a secret as input (exit 0): $(printf '%s' "$s" | cut -c1-16)..." 0 "$RC"
done
T "$W1A" show --task "$W1K" --open-items
has "...and never redacted on read" "$OUT" "use Bearer authentication for the API"
has "..." "$OUT" "MAX_TOKEN=4096 stays the limit"
has "..." "$OUT" "pwd: /src/v2 is the dir"
has "..." "$OUT" "MAX_TOKEN=4096, then the rest"
T "$W1A" rule --task "$W1K" --by agent "the agent's rule"
AR="$(printf '%s' "$OUT" | sed -n 's/^\(R[0-9]*\): recorded.*/\1/p')"
git -C "$W1A" add -A > /dev/null 2>&1; git -C "$W1A" commit -qm agent-rule > /dev/null 2>&1
git -C "$W1M" worktree add -q -b task/wb "$WORK/w1/WB" task/a
T "$WORK/w1/WB" lift --task "$W1K" "$AR" "not on wb"
T "$W1A" confirm --task "$W1K" "$AR"
same "confirm while another copy lifted it: exit 0" 0 "$RC"
has "...with one notice naming it" "$ERR" "$AR is struck on worktree $(gp "$WORK/w1/WB") (lifted $TODAY: not on wb); this write changed this checkout's copy only"
# ---------------------------------------------------------------------------------------------
echo "== t_crlf_record_rule_decide_lift_land_and_write_lf"
mkfx "$WORK/crlf" || { echo "FAIL: building a fixture"; exit 1; }
CM="$WORK/crlf/main"
T "$CM" new "CRLF task"
CK="$(newkey)"; CF="$(recf "$CM" "$CK")"
T "$CM" rule "first rule"
LC_ALL=C sed 's/$/\r/' "$CF" > "$WORK/c" && cp "$WORK/c" "$CF"
[ "$(crs "$CF")" -gt 10 ] && ok "the record is CRLF now" || bad "the record is CRLF now"
T "$CM" rule "second rule"; r1=$RC
T "$CM" decide "a decision"; r2=$RC
T "$CM" lift R1 "no longer needed"; r3=$RC
same "rule, decide and lift on a CRLF record: exit 0" "0 0 0" "$r1 $r2 $r3"
same "...the record is LF" 0 "$(crs "$CF")"
same "...every change landed" "R2|D1|R1" "$(inforce R "$(cat "$CF")")|$(inforce D "$(cat "$CF")")|$(struck R "$(cat "$CF")")"
# core.autocrlf=true: a committed record checked out with CRLF in a worktree
git -C "$CM" worktree add -q -b task/crlf "$WORK/crlf/wt" main
T "$CM" attach --worktree "$WORK/crlf/wt"; memcommit
git -C "$CM" config core.autocrlf true
git -C "$CM" worktree add -q "$WORK/crlf/wt2" -b task/crlf2 task/crlf
CF2="$(recf "$WORK/crlf/wt2" "$CK")"
if [ "$(crs "$CF2")" -gt 0 ]; then
  ok "core.autocrlf=true checks the record out with CRLF"
  T "$WORK/crlf/wt2" rule --task "$CK" "a rule on the autocrlf checkout"; r1=$RC
  T "$WORK/crlf/wt2" decide "a decision there"; r2=$RC
  T "$WORK/crlf/wt2" lift R2 "lifted there"; r3=$RC
  same "...rule, decide and lift: exit 0" "0 0 0" "$r1 $r2 $r3"
  same "...the record is written LF" 0 "$(crs "$CF2")"
  same "...every change landed" "R3|D1 D2|R1 R2" "$(inforce R "$(cat "$CF2")")|$(inforce D "$(cat "$CF2")")|$(struck R "$(cat "$CF2")")"
else
  skip "core.autocrlf=true wrote LF here (this git checks out LF); the CRLF fixture above covers the reader"
fi
git -C "$CM" config --unset core.autocrlf

# ---------------------------------------------------------------------------------------------
echo "== t_record_budget_w22"
mkfx "$WORK/w22" || { echo "FAIL: building a fixture"; exit 1; }
WM="$WORK/w22/main"
T "$WM" new "Budget task"
WK="$(newkey)"; WF="$(recf "$WM" "$WK")"
long="$(printf 'constraint number %%s: %0300d' 0 | tr 0 x)"
i=1; while [ $i -le 4 ]; do T "$WM" rule "$(printf "$long" "$i")"; i=$((i + 1)); done
hasnt "under 1,500 B of rules in force: no W22" "$ERR" "W22"
T "$WM" rule "$(printf "$long" 5)"
has "from 1,500 B: W22 info" "$ERR" "W22 info: the rules in force are"
i=6; while [ $i -le 7 ]; do T "$WM" rule "$(printf "$long" "$i")"; i=$((i + 1)); done
has "over 2,000 B: W22 warning" "$ERR" "W22 warning: the rules in force are"
same "...never refused: the rule landed" "0 R7" "$RC $(inforce R "$(cat "$WF")" | awk '{ print $NF }')"
i=1; while [ $i -le 30 ]; do T "$WM" note "$(printf 'note %s: %0330d' "$i" 0 | tr 0 y)"; i=$((i + 1)); done
has "a record over 12,000 B: W22 warning naming task compact" "$ERR" "task compact --task $WK"
same "...and the note landed" 0 "$RC"

# ---------------------------------------------------------------------------------------------
echo "== t_usage_errors"
T "$M0" bogus
same "an unknown command: exit 2" 2 "$RC"
T "$M0"
same "no command: exit 2" 2 "$RC"
T "$M0" rule
same "rule without a text: exit 2" 2 "$RC"
T "$M0" rule "two
lines"
same "a text with a line break: exit 2" 2 "$RC"
T "$M0" rule "a ~~struck~~ looking text"
same "a text with ~~: exit 2" 2 "$RC"
T "$M0" rule "$(printf '%0401d' 0)"
same "a text over 380 B: exit 2" 2 "$RC"
T "$M0" rule --by someone "x"
same "--by other than user or agent: exit 2" 2 "$RC"
T "$M0" show --task ../../etc/passwd
same "--task with a path: exit 2" 2 "$RC"
T "$M0" show --rules --json
same "two show modes: exit 2" 2 "$RC"
T "$M0" rule --task "$K" -- "--no-verify is never used here"
same "-- lets a text start with a dash" 0 "$RC"
T "$M0" merge
same "task merge naming no form (R1-19b: lib/wiki-task-merge.sh): exit 2, the forms named" "2" "$RC"
has "..." "$ERR" "task merge --task <key> --from <where> | --resolve [--task <key>] | --repair <key>"
T "$M0" list --legacy-pending
same "list --legacy-pending (R1-19b: lib/wiki-task-legacy.sh): exit 0" 0 "$RC"
N="$WORK/nogit"; mkdir -p "$N/.sumela"
T "$N" show
same "not a git work tree: exit 3" 3 "$RC"

# ---------------------------------------------------------------------------------------------
echo "== t_future_mtime_capped_at_now"
mkfx "$WORK/fu" || { echo "FAIL: building a fixture"; exit 1; }
FUM="$WORK/fu/main"
T "$FUM" new "Future mtimes" --key 2026-01-20-future
git -C "$FUM" worktree add -q -b task/f1 "$WORK/fu/W1" main
git -C "$FUM" worktree add -q -b task/f2 "$WORK/fu/W2" main
mkdir -p "$WORK/fu/W1/$TASKS" "$WORK/fu/W2/$TASKS"
cp "$(recf "$FUM" 2026-01-20-future)" "$WORK/fu/W1/$TASKS/"; cp "$(recf "$FUM" 2026-01-20-future)" "$WORK/fu/W2/$TASKS/"
rm -f "$(recf "$FUM" 2026-01-20-future)"
T "$WORK/fu/W1" rule --task 2026-01-20-future "only in W1"
T "$WORK/fu/W2" rule --task 2026-01-20-future "only in W2"
# the first worktree in git's order gets 2098, the second 2099: without the cap, the second wins
FIRST="$(git -C "$FUM" worktree list --porcelain | sed -n 's/^worktree //p' | sed -n 2p)"
SECOND="$(git -C "$FUM" worktree list --porcelain | sed -n 's/^worktree //p' | sed -n 3p)"
touch -t 209801010000 "$FIRST/$TASKS/2026-01-20-future.md"; touch -t 209901010000 "$SECOND/$TASKS/2026-01-20-future.md"
T "$FUM" show --task 2026-01-20-future --payload
has "two worktree copies of one date, mtimes in 2098 and 2099: both count as now, so git's order decides" "$OUT" "TASK_SOURCE: worktree $(gp "$FIRST") (this checkout has no copy"
rm -rf "$WORK/fu"

# ---------------------------------------------------------------------------------------------
echo "== t_confirm_of_a_rule_lifted_elsewhere_prints_w24"
mkfx "$WORK/cw" || { echo "FAIL: building a fixture"; exit 1; }
CWM="$WORK/cw/main"
T "$CWM" new "Confirm loosening" --key 2026-01-21-confirm
T "$CWM" rule --by agent "skip the flaky suite on CI"
git -C "$CWM" worktree add -q -b task/c1 "$WORK/cw/C1" main
T "$CWM" attach --task 2026-01-21-confirm --worktree "$WORK/cw/C1"
git -C "$WORK/cw/C1" add -A && git -C "$WORK/cw/C1" commit -qm attach
git -C "$CWM" worktree add -q -b task/c2 "$WORK/cw/C2" task/c1
T "$WORK/cw/C2" lift --task 2026-01-21-confirm R1 "the user said no"
T "$WORK/cw/C1" confirm R1
same "confirm of an agent's loosening rule another copy lifted: it writes" 0 "$RC"
has "...the task-state notice names the lift" "$ERR" "R1 is struck on worktree $(gp "$WORK/cw/C2")"
has "...and W24 asks for the user's fresh confirmation" "$ERR" "W24: R1 holds a loosening word ('skip')"
T "$CWM" new "Confirm loosening, no lift" --key 2026-01-21-confirm-b
T "$CWM" rule --task 2026-01-21-confirm-b --by agent "skip the docs build"
T "$CWM" confirm --task 2026-01-21-confirm-b R1
hasnt "...no other copy lifted it: confirm prints no W24 (the confirmation is the user's word)" "$ERR" "W24"
rm -rf "$WORK/cw"

# ---------------------------------------------------------------------------------------------
echo "== t_decisions_copies_line"
mkfx "$WORK/dc" || { echo "FAIL: building a fixture"; exit 1; }
DCM="$WORK/dc/main"
T "$DCM" new "Decisions copies" --key 2026-01-22-dec
T "$DCM" decide "D1 one decision"
git -C "$DCM" worktree add -q -b task/d1 "$WORK/dc/D1" main
T "$DCM" attach --task 2026-01-22-dec --worktree "$WORK/dc/D1"
git -C "$WORK/dc/D1" add -A && git -C "$WORK/dc/D1" commit -qm attach
git -C "$DCM" worktree add -q -b task/d2 "$WORK/dc/D2" task/d1
T "$WORK/dc/D2" decide --task 2026-01-22-dec "D2 only on D2"
T "$WORK/dc/D2" show --task 2026-01-22-dec --decisions
same "--decisions on the copy that is ahead (the other one only lags): no (copies: ...) line" "" "$(printf '%s\n' "$OUT" | grep '^(copies:')"
T "$WORK/dc/D1" show --decisions
has "--decisions on the copy that lacks D2: the (copies: ...) line names the difference (R1-19 round 5)" "$(printf '%s\n' "$OUT" | tail -1)" "(copies: 1 difference on worktree $(gp "$WORK/dc/D2")"
T "$DCM" show --task 2026-01-22-dec --decisions
has "--decisions read where this checkout has no copy: the (copies: ...) line ends it (R1-19 round 5)" "$(printf '%s\n' "$OUT" | tail -1)" "(copies: source worktree"
rm -rf "$WORK/dc"

# ---------------------------------------------------------------------------------------------
echo "== t_default_ignorable_refused_and_shown_as_question_marks"
mkfx "$WORK/di" || { echo "FAIL: building a fixture"; exit 1; }
DIM="$WORK/di/main"
T "$DIM" new "Ignorables" --key 2026-01-23-ign
for c in '\315\217' '\341\205\237' '\341\236\264' '\341\240\213' '\342\201\245' '\343\205\244' '\357\276\240' '\357\277\260' '\360\233\262\240' '\360\235\205\263' '\363\240\202\200' '\363\240\207\260' '\363\240\277\277'; do
  x="$(printf "a${c}b")"
  T "$DIM" rule --task 2026-01-23-ign "text $x here"
  if [ "$RC" = 2 ] && case "$ERR" in *"invisible character"*) true ;; *) false ;; esac; then ok "a Default_Ignorable character ($c) is refused on write"
  else bad "a Default_Ignorable character ($c) is refused on write (exit $RC: $ERR)"; fi
done
IF="$(recf "$DIM" 2026-01-23-ign)"
LC_ALL=C awk -v l="- R1 $DOT 2026-01-23 $DOT user $DOT hand $(printf '\343\205\244')edit and $(printf '\363\240\207\260')more" '{ print } /^## Task Ground Rules$/ { print l }' "$IF" > "$WORK/x" && cp "$WORK/x" "$IF"
T "$DIM" show --task 2026-01-23-ign --rules
has "...one in the record (a hand edit) prints as ?, one per character" "$OUT" "hand ?edit and ?more"
rm -rf "$WORK/di"

# ---------------------------------------------------------------------------------------------
echo "== t_ref_ties_after_the_cap_by_refname (R1-19b D12: contract 10)"
mkfx "$WORK/rt" || { echo "FAIL: building a fixture"; exit 1; }
RTM="$WORK/rt/main"
T "$RTM" new "Ref ties" --key 2026-01-24-refs
git -C "$RTM" add -A && git -C "$RTM" commit -qm "docs(memory): record" > /dev/null
RTF="$(recf "$RTM" 2026-01-24-refs)"
for b in zz aa; do
  git -C "$RTM" checkout -q -b "$b" main
  LC_ALL=C awk -v l="- R1 $DOT 2026-01-24 $DOT user $DOT only on $b" '{ print } /^## Task Ground Rules$/ { print l }' "$RTF" > "$WORK/x" && cp "$WORK/x" "$RTF"
  git -C "$RTM" add -A
  if [ "$b" = zz ]; then GIT_COMMITTER_DATE="2098-01-01T00:00:00Z" git -C "$RTM" commit -qm "$b"; else GIT_COMMITTER_DATE="2099-01-01T00:00:00Z" git -C "$RTM" commit -qm "$b"; fi
done
git -C "$RTM" checkout -q main; git -C "$RTM" rm -q --cached "$RTF" 2>/dev/null; rm -f "$RTF"
git -C "$RTM" commit -qm "docs(memory): off main" > /dev/null 2>&1
T "$RTM" show --task 2026-01-24-refs --payload
has "two refs of one date, tips in 2098 and 2099: both count as now, the smaller refname wins" "$OUT" "TASK_SOURCE: aa ("
git -C "$RTM" branch -m aa zzz
T "$RTM" show --task 2026-01-24-refs --payload
has "...renamed past the other: the other wins (the refname, never the uncapped committer time)" "$OUT" "TASK_SOURCE: zz ("
rm -rf "$WORK/rt"

# ---------------------------------------------------------------------------------------------
echo "== t_list_fields_with_a_tab (R1-19b D12)"
mkfx "$WORK/lt" || { echo "FAIL: building a fixture"; exit 1; }
LTM="$WORK/lt/main"
T "$LTM" new "Tab fields" --key 2026-01-25-tabs
LTF="$(recf "$LTM" 2026-01-25-tabs)"
LC_ALL=C sed "s/^status: active\$/status: act$(printf '\t')ive/" "$LTF" > "$WORK/x" && cp "$WORK/x" "$LTF"
T "$LTM" list
has "a status holding a tab: the row prints it as ? and every column stays in place" "$OUT" "2026-01-25-tabs $DOT act?ive $DOT dev-one $DOT"
rm -rf "$WORK/lt"

# ---------------------------------------------------------------------------------------------
echo "== t_write_into_a_conflicted_record_refused (R1-19b D6)"
mkfx "$WORK/cf" || { echo "FAIL: building a fixture"; exit 1; }
CFM="$WORK/cf/main"
T "$CFM" new "Conflicted" --key 2026-01-26-conf
CFF="$(recf "$CFM" 2026-01-26-conf)"
LC_ALL=C awk '{ print } /^## Task Ground Rules$/ { print "<<<<<<< HEAD"; print "- R1 '"$DOT"' 2026-01-26 '"$DOT"' user '"$DOT"' ours"; print "======="; print "- R1 '"$DOT"' 2026-01-26 '"$DOT"' user '"$DOT"' theirs"; print ">>>>>>> task/b" }' "$CFF" > "$WORK/x" && cp "$WORK/x" "$CFF"
cp "$CFF" "$WORK/cf.before"
T "$CFM" rule --task 2026-01-26-conf "a rule"
same "a write into a record with conflict markers: exit 3" 3 "$RC"
has "...naming task merge --resolve" "$ERR" "task merge --resolve --task 2026-01-26-conf"
same "...nothing written" same "$(cmp -s "$CFF" "$WORK/cf.before" && echo same)"
rm -rf "$WORK/cf"

# ---------------------------------------------------------------------------------------------
echo "== t_scale_task_rule_under_1s"
if [ -n "${SKIP_SCALE:-}" ]; then
  skip "SKIP_SCALE is set"
elif wsf_build "$WORK/sc" > "$WORK/sc.log" 2>&1; then
  ok "the scale fixture (${WSF_SECONDS} s)"
  SW="$WORK/sc/wt-01"
  git -C "$WSF_MAIN" config sumela.devKey dev-02
  git -C "$WSF_MAIN" config user.name "Dev 02"; git -C "$WSF_MAIN" config user.email dev-02@example.com
  SKEY=2026-09-09-task-008
  T "$SW" rule --task "$SKEY" "warm-up rule"
  same "a rule on the scale fixture: exit 0" 0 "$RC"
  # best of 3 runs at the same bound: one slow run on a loaded machine is no regression
  best=""; runs=""; rcs=""
  for k in 1 2 3; do t0="$(ms)"; T "$SW" rule --task "$SKEY" "a timed rule on the scale fixture, run $k"; t1="$(ms)"
    rcs="$rcs$RC"; runs="$runs${runs:+, }$((t1 - t0))"; { [ -z "$best" ] || [ $((t1 - t0)) -lt "$best" ]; } && best=$((t1 - t0)); done
  same "...exit 0, each run" 000 "$rcs"
  if [ "$best" -le $((1000 * TF)) ]; then ok "task rule under $TF s on the scale fixture, best of 3 ($best ms; $runs)"
  else bad "task rule under $TF s on the scale fixture, best of 3 ($best ms; $runs)"; fi
  t0="$(ms)"; T "$SW" show --task "$SKEY" --payload; t1="$(ms)"
  same "show --payload on the scale fixture: exit 0" 0 "$RC"
  echo "  time  show --payload: $((t1 - t0)) ms"
  t0="$(ms)"; T "$SW" show --rules; t1="$(ms)"
  same "show --rules by resolution on the scale fixture: exit 0" 0 "$RC"
  echo "  time  show --rules (resolution over 500 records): $((t1 - t0)) ms"
  t0="$(ms)"; T "$SW" list; t1="$(ms)"
  same "list on the scale fixture: exit 0" 0 "$RC"
  echo "  time  list: $((t1 - t0)) ms ($(printf '%s\n' "$OUT" | wc -l | tr -d ' ') lines, $(printf '%s\n' "$OUT" | wc -c | tr -d ' ') B)"
  has "...cut within the record budget, with the marker" "$OUT" "[cut: +"
else
  bad "building the scale fixture: $(tail -3 "$WORK/sc.log")"
fi

echo ""
echo "test_wiki_tasks.sh: $PASS passed, $FAIL failed, $PENDING pending (later tasks)"
[ "$FAIL" -eq 0 ]
