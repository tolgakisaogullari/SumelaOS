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
#   t_new_from_carries, t_lock_timeout_and_stale, t_close_set_and_handover,
#   t_continue_points_at_checkpoint, t_guard_refuses_a_lost_line, t_list,
#   t_usage_errors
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
gp() { if [ "$ON_WINDOWS" = true ]; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
DOT="$(printf '\302\267')"; MDASH="$(printf '\342\200\224')"; ARROW="$(printf '\342\206\222')"
TODAY="$(date -u +%Y-%m-%d)"

# T <dir> <task args>...: the tool, -C <dir>; sets OUT, ERR, RC
T() { local d="$1"; shift; OUT="$("$SH" "$TOOL" -C "$d" task "$@" 2> "$WORK/run.err")"; RC=$?; ERR="$(cat "$WORK/run.err")"; }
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
has "...the one-line fix names git config --local sumela.devKey" "$ERR" "git config --local sumela.devKey <key>"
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
same "...its rules: None (record <path>)" "None (record $TASKS/$K.md)" "$OUT"
T "$M0" list
has "list shows it" "$OUT" "$K $DOT active $DOT dev-one $DOT - $DOT"
pending "the digest still finds the untracked pre-branch record (R1-21: digest)"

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
TASK_TOOL: $TOOL_DIR/sumela-wiki.sh
TASK_GROUND_RULES: None (record $(gp "$M0")/$TASKS/$K.md)
TASK_DECISIONS: None (record $(gp "$M0")/$TASKS/$K.md)" "$OUT"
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
same "--rules marks it" "- R1 $DOT $TODAY $DOT agent $DOT keep the public API unchanged $MDASH callers depend on it [unconfirmed: binds only after task confirm R1]" "$OUT"
T "$M0" show --payload
has "--payload marks it" "$OUT" "[unconfirmed: binds only after task confirm R1]"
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
         "clone https://builder:hunter2@git.example.com/x.git" "set PASSWORD=hunter2 in the job" "token=abc123 works" "keep secret=xyz"; do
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
T "$B" attach --task "$PK" --branch task/b
same "S3: attach --branch B copies the newest visible version" 0 "$RC"
has "...from A's worktree" "$OUT" "copied from worktree $(gp "$A")/$TASKS/$QK.md"
memcommit
T "$B" rule "R4 text: log every cache miss"
T "$B" decide "D3 text: cache per tenant"
T "$B" supersede D1 --by D3 "per tenant replaces in memory"
same "S3: the IDs continue across the copies (R4, D3)" "R2 R3 R4|D2 D3" "$(inforce R "$(cat "$(recf "$B" "$QK")")")|$(inforce D "$(cat "$(recf "$B" "$QK")")")"
git -C "$B" add -- "$TASKS/$QK.md" && git -C "$B" commit -qm "docs(memory): session" -- "$TASKS/$QK.md"
pending "S4a: on the base, digest's labelled block holds exactly {R2, R3, R4} in force, R1 struck, decision headlines exactly {D2, D3} (R1-21: digest)"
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
pending "S4b: digest --branch in B holds the same exact sets (R1-21: digest)"
pending "S4c: after a simulated compaction, digest --branch restores the same sets (R1-21: digest)"
# merging A and B into the base, in either order
git -C "$QM" merge -q --no-ff -m "Merge task/a" task/a > "$WORK/q6.merge" 2>&1
same "merging A into the base first: clean" 0 "$?"
same "...the base's record holds A's version (R2, R3 in force; R1 struck; D1, D2)" "R2 R3|R1|D1 D2" "$(inforce R "$(cat "$(recf "$QM" "$QK")")")|$(struck R "$(cat "$(recf "$QM" "$QK")")")|$(inforce D "$(cat "$(recf "$QM" "$QK")")")"
if git -C "$QM" merge -q --no-ff -m "Merge task/b" task/b > "$WORK/q6.merge" 2>&1; then
  ok "merging B too: clean"
  same "...R1-R4 and D1-D3 in their final states" "R2 R3 R4|R1|D2 D3|D1" "$(inforce R "$(cat "$(recf "$QM" "$QK")")")|$(struck R "$(cat "$(recf "$QM" "$QK")")")|$(inforce D "$(cat "$(recf "$QM" "$QK")")")|$(struck D "$(cat "$(recf "$QM" "$QK")")")"
else
  same "merging B then conflicts (add/add: the record is new on both branches), as the plan expects" 1 "$(grep -c 'CONFLICT (add/add)' "$WORK/q6.merge")"
  git -C "$QM" merge --abort
  pending "merging A and B in either order: task merge --resolve gives R1-R4 and D1-D3 in their final states and both Continue Point blocks (R1-19b)"
fi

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
git -C "$PM" merge -q --no-ff -m "Merge PR 2" task/p2 > "$WORK/pr.merge" 2>&1; r2=$?
git -C "$PM" merge -q --no-ff -m "Merge PR 3" task/p1 >> "$WORK/pr.merge" 2>&1; r3=$?
same "two branches that changed different sections and their own blocks merge clean in git" "0 0" "$r2 $r3"
PF="$(recf "$PM" "$PRK")"
same "...the record holds R1-R3 and D1-D2" "R1 R2 R3|D1 D2" "$(inforce R "$(cat "$PF")")|$(inforce D "$(cat "$PF")")"
same "...and both Continue Point blocks" 2 "$(grep -c '^### task/p[12]$' "$PF")"
has "...p1's newest line" "$(cat "$PF")" "next: the third PR"
grep -q '^<<<<<<<\|^>>>>>>>' "$PF" && bad "...no conflict markers" || ok "...no conflict markers"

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
echo "== t_lock_timeout_and_stale"
LK="$PM/$TASKS/.$FK.md.sumela-lock"
mkdir "$LK" && printf '%s %s %s\n' "$$" "$(uname -n)" "$(date +%s)" > "$LK/owner"
cp "$FF" "$WORK/lock.before"
t0="$(ms)"; T "$PM" rule --task "$FK" "a rule while locked"; t1="$(ms)"
same "a live lock: exit 3 after the timeout" 3 "$RC"
has "...naming the lock" "$ERR" "is locked by another task write"
same "...nothing written" "$(cat "$WORK/lock.before")" "$(cat "$FF")"
[ $((t1 - t0)) -ge 4500 ] && ok "...it waited about 5 s ($((t1 - t0)) ms)" || bad "...it waited about 5 s ($((t1 - t0)) ms)"
rm -rf "$LK"; mkdir "$LK" && printf '99999999 %s %s\n' "$(uname -n)" "$(date +%s)" > "$LK/owner"
T "$PM" rule --task "$FK" "a rule after a dead holder"
same "a lock whose pid is gone: removed with a notice, the write lands" 0 "$RC"
has "..." "$ERR" "removed a stale lock"
[ -d "$LK" ] && bad "...and the lock is released after the write" || ok "...and the lock is released after the write"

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
if [ -f "$TOOL_DIR/lib/wiki-task-merge.sh" ]; then skip "task merge ships (R1-19b): its own suite tests it"
else same "task merge without lib/wiki-task-merge.sh: exit 3" 3 "$RC"; has "..." "$ERR" "lib/wiki-task-merge.sh is missing"; fi
T "$M0" list --legacy-pending
if [ -f "$TOOL_DIR/lib/wiki-task-legacy.sh" ]; then skip "list --legacy-pending ships with R1-19b"
else same "list --legacy-pending without lib/wiki-task-legacy.sh: exit 3" 3 "$RC"; fi
N="$WORK/nogit"; mkdir -p "$N/.sumela"
T "$N" show
same "not a git work tree: exit 3" 3 "$RC"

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
  t0="$(ms)"; T "$SW" rule --task "$SKEY" "a timed rule on the scale fixture"; t1="$(ms)"
  same "...exit 0" 0 "$RC"
  if [ $((t1 - t0)) -le 1000 ]; then ok "task rule under 1 s on the scale fixture ($((t1 - t0)) ms)"
  else bad "task rule under 1 s on the scale fixture ($((t1 - t0)) ms)"; fi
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
