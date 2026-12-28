#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# tests/test_wiki_task_legacy.sh - sumela-wiki task import-legacy and task list --legacy-pending
# (R1-19b): the bridge for v0.19 tasks in flight [RQ-06][RT-10][RU-I4]. lib/wiki-task-legacy.sh's
# header is the contract.
#
#   t_import_newest_list_in_force_older_only_struck  a rule in summaries 1-3 and absent from 4 is
#                                         struck "retired before import"; a lifted line imports
#                                         struck; the plan block counts as a list [RQ-06][RT-10]
#   t_import_decisions_grouped_by_session_markers_always
#   t_import_writes_into_branch_worktree_and_verifies_visibility [RU-I4]
#   t_import_legacy_idempotent
# and the decisions R1-19b made where the plan is silent:
#   t_consent_two_steps                   the proposal writes nothing; --apply takes the set ID it
#                                         printed and refuses another; --commit commits
#   t_temporary_worktree_needs_commit     a branch with no worktree: --apply needs --commit; the
#                                         temporary worktree is gone afterwards
#   t_imported_text_passes_text_safety    a secret or an invisible character in a summary: exit 3
#                                         naming file and line, never the text; imported text never
#                                         prints as ? or [redacted]
#   t_scan_and_legacy_pending_and_decline, t_a_finished_summary_can_be_declined_or_imported
# and the review's fix round 1 (D9, D11), each reviewer repro as a case: the set in force is the
# newest summary's list and the plan lines committed after it (a [CHECKPOINT] never changes it);
#   t_reimport_after_compaction_holds_everything, t_numbered_under_the_lock,
#   t_decisions_and_paths_print_through_san, t_temporary_worktree_hooks_and_others_worktrees;
#   and fix round 2: a plan commit that only reformats (trailing spaces, "*" bullets, CRLF, a
#   rewritten block) or moves the plan adds no line to the set in force [N2]; a kept worktree lives
#   under the git directory [N7]; and fix round 3: a plan moved with git mv is read at its path now,
#   a deleted one named in a notice [I1]; a plan rewritten as a new file never brings back a rule an
#   older list held and the newest summary dropped [I2]; a later run commits the record a failed
#   --commit left in the kept worktree [I4]
#   t_record_era_summary_is_no_source    a summary that names a task record: no source for the import, --scan
#                                         or list --legacy-pending; an older one without task: stays one [R1-25]
#   t_first_record_never_ends_legacy_rules   new, attach and the first write refuse (exit 3, nothing written)
#                                         while a branch's v0.19 rules are in no record; what is not this
#                                         branch's never blocks [A-H1t]
#   t_usage_errors
#
# Run from anywhere:  bash tests/test_wiki_task_legacy.sh
# Exit 0 = all assertions passed, 1 = a failure (printed above).
# -----------------------------------------------------------------------------
set -uo pipefail
unset CDPATH

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
TOOL_DIR="$REPO_ROOT/.sumela/skills/using-second-brain/scripts"
TOOL="$TOOL_DIR/sumela-wiki.sh"
for f in "$TOOL" "$TOOL_DIR/lib/wiki-task.sh" "$TOOL_DIR/lib/wiki-task-legacy.sh"; do
  [ -f "$f" ] || { echo "FAIL: $f missing"; exit 1; }
done
# shellcheck source=lib/wiki-fixture.sh
. "$REPO_ROOT/tests/lib/wiki-fixture.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/wiki-task-legacy.XXXXXX")" && [ -n "$WORK" ] && [ -d "$WORK" ] || { echo "FAIL: cannot create a temporary directory (mktemp -d)" >&2; exit 1; }
trap 'rm -rf "$WORK"' EXIT
WORK="$(cd "$WORK" && pwd -P)" && [ -n "$WORK" ] || { echo "FAIL: cannot enter the temporary directory" >&2; exit 1; }
mkdir -p "$WORK/tmp"
export TMPDIR="$WORK/tmp"
wf_hermetic_git "$WORK" || { echo "FAIL: wf_hermetic_git"; exit 1; }

PASS=0 FAIL=0
ok()   { echo "  PASS  $1"; PASS=$((PASS + 1)); }
bad()  { echo "  FAIL  $1"; FAIL=$((FAIL + 1)); }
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
T() { local d="$1"; shift; OUT="$("$SH" "$TOOL" -C "$d" task "$@" 2> "$WORK/run.err")"; RC=$?; ERR="$(cat "$WORK/run.err")"; }
setid() { printf '%s\n' "$OUT" | sed -n 's/^  set: //p'; }

# mkfx <dir>: a v0.19-shaped install (summaries and plans directories), origin/HEAD the one base
mkfx() {
  local d="$1" m="$1/main"
  mkdir -p "$d" && git init -q --bare -b main "$d/origin.git" && git init -q -b main "$m" &&
    git -C "$m" config user.name "Fixture Dev" && git -C "$m" config user.email fixture.dev@example.com &&
    git -C "$m" config sumela.devKey dev-one && git -C "$m" config commit.gpgsign false &&
    mkdir -p "$m/.git/fx-no-hooks" && git -C "$m" config core.hooksPath "$m/.git/fx-no-hooks" &&
    git -C "$m" remote add origin "$d/origin.git" &&
    mkdir -p "$m/.sumela" "$m/docs/second-brain/wiki/session-summaries" "$m/docs/second-brain/artifacts/plans" &&
    printf '0.19.0\n' > "$m/.sumela/VERSION" && printf '.sumela/.wiki/\n' > "$m/.gitignore" &&
    printf '# Log\n' > "$m/docs/second-brain/wiki/_LOG.md" && : > "$m/docs/second-brain/wiki/session-summaries/.keep" &&
    : > "$m/docs/second-brain/artifacts/plans/.keep" &&
    git -C "$m" add -A && git -C "$m" commit -qm init && git -C "$m" push -q origin main &&
    git -C "$m" fetch -q origin && git -C "$m" remote set-head origin main > /dev/null
}
S=docs/second-brain/wiki/session-summaries
P=docs/second-brain/artifacts/plans
TASKS=docs/second-brain/wiki/_tasks
# summ <worktree> <name> <session date> <rule>...: a v0.19 summary (DEC: its decision lines)
summ() {
  local d="$1" f="$2" date="$3"; shift 3
  { printf -- '---\ntype: session-summary\nsession_date: %s\ndeveloper: Fixture Dev\nplan_artifact: ../../artifacts/plans/2026-11-01-feature.md\n---\n\n# Session Summary %s %s\n\n## Decisions Made\n' "$date" "$MDASH" "$date"
    printf '%s\n' "${DEC:-- none}"
    printf '\n## Task Ground Rules\n<!-- Constraints that hold for the WHOLE task. -->\n'
    for r in "$@"; do printf -- '- %s\n' "$r"; done
    printf '\n## Notes for the Next Session\n- a note that is not imported\n'; } > "$d/$S/$f"
}
# at <n> <git args>: a commit n minutes after a fixed start, so the adding times are distinct
at() { local n="$1"; shift; GIT_COMMITTER_DATE="2026-11-0${n}T10:00:00Z" GIT_AUTHOR_DATE="2026-11-0${n}T10:00:00Z" git "$@"; }

# ---------------------------------------------------------------------------------------------
echo "== t_import_newest_list_in_force_older_only_struck"
mkfx "$WORK/a" || { echo "FAIL: building the fixture"; exit 1; }
M="$WORK/a/main"
git -C "$M" worktree add -q -b feature/one "$WORK/a/X" main
X="$WORK/a/X"
printf '# Feature one\n\n## Task Ground Rules\n- Do not touch the billing module %s out of scope\n\n> **[CHECKPOINT 2026-11-02]:** step 1 done.\n' "$MDASH" > "$X/$P/2026-11-01-feature.md"
git -C "$X" add -A && at 1 -C "$X" commit -qm "plan"
DEC="- **Use one parser** $MDASH simpler. $ARROW \`AD candidate (deferred)\`
- Keep the old API $MDASH callers. $ARROW session-scoped
- Cache per tenant $MDASH load." summ "$X" 2026-11-02-s1.md 2026-11-02 "Do not touch the billing module $MDASH out of scope" "No new dependency $MDASH policy" "Old rule A $MDASH gone in s4"
git -C "$X" add -A && at 2 -C "$X" commit -qm s1
DEC="- Retry three times $MDASH flaky upstream" summ "$X" 2026-11-03-s2.md 2026-11-03 "Do not touch the billing module $MDASH out of scope" "No new dependency $MDASH policy" "Old rule A $MDASH gone in s4"
git -C "$X" add -A && at 3 -C "$X" commit -qm s2
DEC="- none" summ "$X" 2026-11-04-s3.md 2026-11-04 "Do not touch the billing module $MDASH out of scope" "No new dependency $MDASH policy" "Old rule A $MDASH gone in s4"
git -C "$X" add -A && at 4 -C "$X" commit -qm s3
DEC="- Use the queue $MDASH decouple. $ARROW AD declined (2026-11-05)
- Log misses $MDASH ops asked" summ "$X" 2026-11-05-s4.md 2026-11-05 "Do not touch the billing module $MDASH out of scope" "~~No new dependency~~ $MDASH lifted 2026-11-05: the user allowed one" "A rule added in s4 $MDASH why"
git -C "$X" add -A && at 5 -C "$X" commit -qm s4
T "$M" import-legacy --branch feature/one
same "the proposal: exit 0" 0 "$RC"
has "...the newest list is the newest summary's" "$OUT" "the set in force: the newest ground-rules list, $S/2026-11-05-s4.md"
has "...a rule in every list: in force, dated where it first appeared (the plan)" "$OUT" "- R1 $DOT 2026-11-01 $DOT user $DOT Do not touch the billing module $MDASH out of scope"
has "...a rule in summaries 1-3 and absent from 4: struck, retired before import" "$OUT" "- ~~R3 $DOT 2026-11-02 $DOT user $DOT Old rule A $MDASH gone in s4~~ $MDASH retired before import $TODAY: absent from the newest list"
has "...a line the newest list lifts: struck, with its lift" "$OUT" "~~ $MDASH lifted 2026-11-05: the user allowed one"
has "...a rule only in the newest list: in force" "$OUT" "$DOT user $DOT A rule added in s4 $MDASH why"
hasnt "...the older wording of the lifted rule is never in force" "$(printf '%s\n' "$OUT" | grep '^    - R')" "No new dependency"
hasnt "...HTML comments are no rules" "$OUT" "Constraints that hold"
hasnt "...nor the notes" "$OUT" "a note that is not imported"
same "...nothing written" "" "$(ls "$X/$TASKS" 2>/dev/null)"
# a line the plan's block gained in a commit after the newest summary is in force too; the newest
# summary's list stays in force [R1-19b D11]
printf '# Feature one\n\n## Task Ground Rules\n- Do not touch the billing module %s out of scope\n- A rule the plan added last %s why\n' "$MDASH" "$MDASH" > "$X/$P/2026-11-01-feature.md"
git -C "$X" add -A && at 6 -C "$X" commit -qm "plan again"
T "$M" import-legacy --branch feature/one
has "a plan line committed after the newest summary: counted in the set in force" "$OUT" "the set in force: the newest ground-rules list, $S/2026-11-05-s4.md, and 1 line(s) of the plan's block added after it"
has "...that line in force" "$(printf '%s\n' "$OUT" | grep '^    - R')" "$DOT user $DOT A rule the plan added last $MDASH why"
hasnt "...the newest summary's own rule is not retired by the plan" "$OUT" "A rule added in s4 $MDASH why~~"
has "...it stays in force" "$(printf '%s\n' "$OUT" | grep '^    - R')" "$DOT user $DOT A rule added in s4 $MDASH why"
git -C "$X" reset -q --hard HEAD~1
# a [CHECKPOINT] appended to the plan (a newer commit) never makes the plan's old block the set
# in force (the plan's file time is no rule's time: each line's adding commit is) [rb-p12]
printf '\n> **[CHECKPOINT 2026-11-06]:** step 2 done.\n' >> "$X/$P/2026-11-01-feature.md"
git -C "$X" add -A && at 6 -C "$X" commit -qm "plan checkpoint"
T "$M" import-legacy --branch feature/one
has "a checkpoint appended to the plan: the newest summary's list is still the set in force" "$OUT" "the set in force: the newest ground-rules list, $S/2026-11-05-s4.md"
hasnt "...no plan line counts as newer" "$OUT" "line(s) of the plan's block added after it"
has "...the summary's rule in force" "$(printf '%s\n' "$OUT" | grep '^    - R')" "$DOT user $DOT A rule added in s4 $MDASH why"
has "...the rule s4 dropped is retired" "$OUT" "Old rule A $MDASH gone in s4~~ $MDASH retired before import"
git -C "$X" reset -q --hard HEAD~1
# an uncommitted line of the plan's block counts as newest
printf '# Feature one\n\n## Task Ground Rules\n- Do not touch the billing module %s out of scope\n- An uncommitted plan rule %s why\n\n> **[CHECKPOINT 2026-11-02]:** step 1 done.\n' "$MDASH" "$MDASH" > "$X/$P/2026-11-01-feature.md"
T "$M" import-legacy --branch feature/one
has "an uncommitted plan line: in force" "$(printf '%s\n' "$OUT" | grep '^    - R')" "$DOT user $DOT An uncommitted plan rule $MDASH why"
git -C "$X" checkout -q -- "$P/2026-11-01-feature.md"
# a plan commit that only reformats its block never brings back what the newest summary dropped:
# a line counts as added only when its text was not in the block at that summary's commit [N2]
fmtcase() {  # fmtcase <description> <the plan's new text, printf format and its arguments...>
  local d="$1"; shift
  printf "$@" > "$X/$P/2026-11-01-feature.md"
  # autocrlf off: with it (a Git for Windows default) a CRLF file is no change, and the reset below would drop another commit
  git -C "$X" -c core.autocrlf=false add -A && at 6 -C "$X" -c core.autocrlf=false commit -qm "plan reformatted" || { bad "$d: no commit"; return; }
  T "$M" import-legacy --branch feature/one
  hasnt "$d: no plan line counts as added" "$OUT" "line(s) of the plan's block added after it"
  has "...the rule s4 dropped stays retired" "$OUT" "Old rule A $MDASH gone in s4~~ $MDASH retired before import"
  has "...the billing rule dated where it first appeared" "$OUT" "- R1 $DOT 2026-11-01 $DOT user $DOT Do not touch the billing module $MDASH out of scope"
  git -C "$X" reset -q --hard HEAD~1
}
fmtcase "trailing spaces" '# Feature one\n\n## Task Ground Rules\n- Do not touch the billing module %s out of scope   \n\n> **[CHECKPOINT 2026-11-02]:** step 1 done.\n' "$MDASH"
fmtcase "\"*\" bullets" '# Feature one\n\n## Task Ground Rules\n* Do not touch the billing module %s out of scope\n\n> **[CHECKPOINT 2026-11-02]:** step 1 done.\n' "$MDASH"
fmtcase "CRLF line ends" '# Feature one\r\n\r\n## Task Ground Rules\r\n- Do not touch the billing module %s out of scope\r\n\r\n> **[CHECKPOINT 2026-11-02]:** step 1 done.\r\n' "$MDASH"
fmtcase "the block rewritten (another heading level, blank lines, extra spaces)" '# Feature one\n\n### Task Ground Rules\n\n-   Do not touch the   billing module %s out of scope\n\n> **[CHECKPOINT 2026-11-02]:** step 1 done.\n' "$MDASH"
# a plan moved with git mv, a rule added to it after the newest summary: found at its path now [I1]
git -C "$X" mv "$P/2026-11-01-feature.md" "$P/2026-11-01-moved.md" && at 6 -C "$X" commit -qm "plan moved"
printf -- '- Never edit the generated client %s regenerated nightly\n' "$MDASH" >> "$X/$P/2026-11-01-moved.md"; at 7 -C "$X" commit -qam "plan: a new rule"
T "$M" import-legacy --branch feature/one
has "a plan moved with git mv, no --plan: read at its path now, the sources line says so" "$OUT" "plan $P/2026-11-01-moved.md (2026-11-01), moved from $P/2026-11-01-feature.md (git mv): read at its path now"
has "...the rule added after the newest summary is proposed" "$(printf '%s\n' "$OUT" | grep '^    - R')" "Never edit the generated client $MDASH regenerated nightly"
git -C "$X" reset -q --hard HEAD~2
# a plan deleted since: a notice names it and --plan, never a silent drop [I1]
git -C "$X" rm -q "$P/2026-11-01-feature.md" && at 6 -C "$X" commit -qm "plan removed"
T "$M" import-legacy --branch feature/one
has "a plan deleted since: a notice names the missing plan and --plan" "$ERR" "$P/2026-11-01-feature.md"
has "..." "$ERR" "--plan <path>"
# a plan rewritten as a new file after the newest summary: a rule an older list held and the newest
# summary dropped stays pruned [I2]
printf '# Feature one, v2\n\nA rewritten plan.\n\n## Task Ground Rules\n- Do not touch the billing module %s out of scope\n- Old rule A %s gone in s4\n' "$MDASH" "$MDASH" > "$X/$P/2026-11-06-feature-v2.md"
git -C "$X" add -A && at 7 -C "$X" commit -qm "plan v2"
T "$M" import-legacy --branch feature/one
has "a plan v2 added after the newest summary: it is the plan read" "$OUT" "plan $P/2026-11-06-feature-v2.md"
hasnt "...a rule an earlier summary held and the newest dropped is not in force (pruned)" "$(printf '%s\n' "$OUT" | grep '^    - R')" "Old rule A"
has "...it stays retired" "$OUT" "Old rule A $MDASH gone in s4~~ $MDASH retired before import"
git -C "$X" reset -q --hard HEAD~2
git -C "$X" mv "$P/2026-11-01-feature.md" "$P/2026-11-01-renamed.md" && at 6 -C "$X" commit -qm "plan moved"
T "$M" import-legacy --branch feature/one --plan "$P/2026-11-01-renamed.md"
hasnt "a git mv of the plan (named with --plan): no plan line counts as added" "$OUT" "line(s) of the plan's block added after it"
has "...the billing rule still dated where it first appeared (the plan's adding commit, through the rename)" "$OUT" "- R1 $DOT 2026-11-01 $DOT user $DOT Do not touch the billing module $MDASH out of scope"
git -C "$X" reset -q --hard HEAD~1

# ---------------------------------------------------------------------------------------------
echo "== t_import_decisions_grouped_by_session_markers_always"
T "$M" import-legacy --branch feature/one --decisions
same "--decisions: exit 0" 0 "$RC"
has "...grouped by session, oldest first" "$OUT" "## session 2026-11-02 ($S/2026-11-02-s1.md)"
has "...an AD candidate (deferred): always imported" "$OUT" "always d1 **Use one parser** $MDASH simpler. $ARROW AD candidate (deferred)"
has "...a session-scoped line stays in its summary" "$OUT" "stays  d2 Keep the old API $MDASH callers. $ARROW session"
has "...an older session's line: not picked" "$OUT" "[ ]    d3 Cache per tenant $MDASH load. $ARROW task"
has "...an AD declined line: always" "$OUT" "always d5 Use the queue $MDASH decouple. $ARROW AD declined (2026-11-05)"
has "...the newest session's: picked" "$OUT" "[x]    d6 Log misses $MDASH ops asked $ARROW task"
T "$M" import-legacy --branch feature/one
has "the proposal's decisions: the always ones and the newest session's" "$(printf '%s\n' "$OUT" | grep '^    - D' | tr '\n' '|')" "**Use one parser** $MDASH simpler. $ARROW AD candidate (deferred)|"
has "..." "$OUT" "Use the queue $MDASH decouple. $ARROW AD declined (2026-11-05)"
has "..." "$OUT" "Log misses $MDASH ops asked $ARROW task"
hasnt "...not the session-scoped one" "$OUT" "Keep the old API"
hasnt "...nor an older session's unpicked one" "$OUT" "Cache per tenant"
T "$M" import-legacy --branch feature/one --pick d3
has "--pick d3: the user's pick, with the always ones" "$OUT" "Cache per tenant $MDASH load. $ARROW task"
hasnt "...and not the newest session's" "$OUT" "Log misses"
T "$M" import-legacy --branch feature/one --pick d9
same "--pick of a decision that is not there: exit 2" 2 "$RC"

# ---------------------------------------------------------------------------------------------
echo "== t_consent_two_steps"
T "$M" import-legacy --branch feature/one
SET="$(setid)"
case "$SET" in [0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]) ok "the proposal prints a set ID ($SET)" ;; *) bad "the proposal prints a set ID ($SET)" ;; esac
has "...and the command that applies exactly that set" "$OUT" "task import-legacy --branch feature/one --apply $SET"
T "$M" import-legacy --branch feature/one --apply 0123456789ab
same "--apply with another set ID: exit 3" 3 "$RC"
has "...it says the set changed and to show it again" "$ERR" "the set changed since it was shown"
same "...nothing written" "" "$(ls "$X/$TASKS" 2>/dev/null)"
T "$M" import-legacy --branch feature/one --pick d3 --apply "$SET"
same "--apply of the shown set with another pick: exit 3 (the set differs)" 3 "$RC"
T "$M" import-legacy --branch feature/one --commit
same "--commit without --apply: exit 2" 2 "$RC"

# ---------------------------------------------------------------------------------------------
echo "== t_import_writes_into_branch_worktree_and_verifies_visibility"
T "$M" import-legacy --branch feature/one --apply "$SET"
same "--apply <the set ID>: exit 0" 0 "$RC"
K="$(ls "$X/$TASKS" | sed 's/\.md$//')"
F="$X/$TASKS/$K.md"
[ -f "$F" ] && ok "...the record is in the branch's worktree ($K)" || bad "...the record is in the branch's worktree"
has "...it verified that task show -C <that worktree> --task <key> finds it" "$OUT" "verified: sumela-wiki.sh -C $(gp "$X") task show --task $K finds it"
has "...and printed the memory commit, not run" "$OUT" "commit -m 'docs(memory): import legacy task ground rules into $K'"
same "...the record is untracked: nothing committed" "?? $TASKS/" "$(git -C "$X" status --porcelain -- "$TASKS")"
has "...a Continue Point block for the branch, at the plan's checkpoint" "$(cat "$F")" "### feature/one"
has "..." "$(cat "$F")" "checkpoint: $P/2026-11-01-feature.md [CHECKPOINT 2026-11-02]"
has "...plan: names the plan" "$(cat "$F")" "plan: $P/2026-11-01-feature.md"
same "...a Sessions line per summary" 4 "$(grep -c "^- 2026-11-0[2-5] $DOT feature/one $DOT $S/" "$F")"
T "$X" show --rules
same "from the worktree, show --rules finds it by its block (rule 1)" 0 "$RC"
has "...R1 in force" "$OUT" "Do not touch the billing module"
has "...the retired rule counts among the lifted" "$OUT" "lifted earlier"
T "$X" show --decisions
has "...the decisions with their homes" "$OUT" "$ARROW AD candidate (deferred)"

# ---------------------------------------------------------------------------------------------
echo "== t_import_legacy_idempotent"
before="$(cat "$F")"
T "$M" import-legacy --branch feature/one
has "the proposal again: the record holds everything; nothing to import, no set ID [contract #14]" "$RC $OUT" "0 task import-legacy: $TASKS/$K.md holds everything the legacy sources hold"
hasnt "...no set" "$OUT" "set:"
T "$M" import-legacy --branch feature/one --apply "$SET"
has "--apply of the old set again: nothing to import" "$RC $OUT" "0 task import-legacy: $TASKS/$K.md holds everything the legacy sources hold"
same "...the record unchanged" "$before" "$(cat "$F")"
# a new summary later adds one rule: only that is imported, under the next ID
DEC="- none" summ "$X" 2026-11-07-s5.md 2026-11-07 "Do not touch the billing module $MDASH out of scope" "A rule added in s4 $MDASH why" "A rule added in s5 $MDASH why"
git -C "$X" add -- "$S" && at 7 -C "$X" commit -qm s5 -- "$S"
T "$M" import-legacy --branch feature/one
same "a later summary: only its new rule is proposed" "- R6 $DOT 2026-11-07 $DOT user $DOT A rule added in s5 $MDASH why" "$(printf '%s\n' "$OUT" | sed -n 's/^    \(- R.*\)/\1/p')"
T "$M" import-legacy --branch feature/one --apply "$(setid)" --commit
same "...applied and committed: exit 0" 0 "$RC"
has "...the record holds it" "$(cat "$F")" "A rule added in s5"
same "...the docs(memory) commit holds the record only" "$TASKS/$K.md" "$(git -C "$X" show --name-only --format= HEAD)"
same "...its message" "docs(memory): import legacy task ground rules into $K" "$(git -C "$X" log -1 --format=%s)"

# ---------------------------------------------------------------------------------------------
echo "== t_temporary_worktree_needs_commit"
git -C "$M" branch feature/two main
git -C "$M" worktree add -q "$WORK/a/Y" feature/two
summ "$WORK/a/Y" 2026-11-06-y1.md 2026-11-06 "A rule of feature two $MDASH why"
git -C "$WORK/a/Y" add -A && at 6 -C "$WORK/a/Y" commit -qm y1
git -C "$M" worktree remove "$WORK/a/Y"
T "$M" import-legacy --branch feature/two
has "a branch with no worktree: the proposal says a temporary worktree and --commit" "$OUT" "in a temporary worktree of feature/two (removed after the commit)"
has "..." "$OUT" "--apply $(setid) --commit"
has "...the summaries' plan is not on that branch: a notice, not a refusal" "$ERR" "it is not read"
T "$M" import-legacy --branch feature/two --apply "$(setid)"
same "--apply without --commit there: exit 3" 3 "$RC"
has "..." "$ERR" "--apply needs --commit"
TIP="$(git -C "$M" rev-parse feature/two)"
NWT="$(git -C "$M" worktree list | wc -l | tr -d ' ')"
T "$M" import-legacy --branch feature/two
T "$M" import-legacy --branch feature/two --apply "$(setid)" --commit
same "--apply --commit: exit 0" 0 "$RC"
has "...verified in the temporary worktree" "$OUT" "verified: sumela-wiki.sh -C"
same "...one docs(memory) commit on the branch" "$TIP" "$(git -C "$M" rev-parse feature/two~1)"
same "...the temporary worktree is gone (git worktree list as before)" "$NWT" "$(git -C "$M" worktree list | wc -l | tr -d ' ')"
K2="$(git -C "$M" ls-tree --name-only feature/two -- "$TASKS/" | sed 's|.*/||; s|\.md$||')"
T "$M" show --task "$K2" --rules
has "...from the main checkout, show --task finds it on the branch" "$OUT" "A rule of feature two"
same "...the temporary directory holds nothing" "" "$(ls -A "$TMPDIR" | grep -v '^wiki-\|^sh-' || true)"

# ---------------------------------------------------------------------------------------------
echo "== t_imported_text_passes_text_safety"
git -C "$M" worktree add -q -b feature/three "$WORK/a/Z" main
Z="$WORK/a/Z"
summ "$Z" 2026-11-08-z1.md 2026-11-08 "use password=hunter2abc for the test database" "a fine rule $MDASH why"
git -C "$Z" add -A && at 8 -C "$Z" commit -qm z1
T "$M" import-legacy --branch feature/three
same "a summary holding a secret shape: exit 3" 3 "$RC"
has "...naming the file and its line" "$ERR" "$S/2026-11-08-z1.md:"
has "...and what it is" "$ERR" "a secret (a password, token, secret or key value)"
hasnt "...never the text" "$ERR" "hunter2abc"
ZWS="$(printf '\342\200\213')"
summ "$Z" 2026-11-08-z1.md 2026-11-08 "a rule with a zero${ZWS}width space" "a fine rule $MDASH why"
git -C "$Z" add -A && at 9 -C "$Z" commit -qm z2
T "$M" import-legacy --branch feature/three
same "a summary holding an invisible character: exit 3" 3 "$RC"
has "..." "$ERR" "an invisible character"
summ "$Z" 2026-11-08-z1.md 2026-11-08 "a rule with Ünicode ü and İ $MDASH why" "a fine rule $MDASH why"
git -C "$Z" add -A && GIT_COMMITTER_DATE="2026-11-10T10:00:00Z" git -C "$Z" commit -qm z3
T "$M" import-legacy --branch feature/three
T "$M" import-legacy --branch feature/three --apply "$(setid)"
same "plain non-ASCII text imports" 0 "$RC"
T "$Z" show --rules
has "...and prints as it is, never ? or [redacted]" "$OUT" "a rule with Ünicode ü and İ $MDASH why"
hasnt "..." "$OUT" "[redacted]"

# ---------------------------------------------------------------------------------------------
echo "== t_scan_and_legacy_pending_and_decline"
mkfx "$WORK/s" || { echo "FAIL: building a fixture"; exit 1; }
SM="$WORK/s/main"
git -C "$SM" worktree add -q -b feature/scan "$WORK/s/X" main
summ "$WORK/s/X" "$TODAY-s1.md" "$TODAY" "A scanned rule $MDASH why"
git -C "$WORK/s/X" add -A && git -C "$WORK/s/X" commit -qm s1
git -C "$SM" worktree add -q -b feature/quiet "$WORK/s/Q" main
T "$SM" import-legacy --scan
has "--scan: an unmerged branch with a legacy block and no record" "$OUT" "branch feature/scan $DOT 1 legacy source(s) with 1 rule line(s)"
has "...with the command" "$OUT" "task import-legacy --branch feature/scan"
hasnt "...not a branch without one" "$OUT" "feature/quiet"
T "$SM" list --legacy-pending
has "task list --legacy-pending: the same list" "$OUT" "branch feature/scan"
# an untracked summary in a worktree of a branch with no commits of its own
summ "$WORK/s/Q" "$TODAY-q1.md" "$TODAY" "An untracked rule $MDASH why"
T "$SM" import-legacy --scan
has "...an untracked summary in a worktree" "$OUT" "worktree summary $S/$TODAY-q1.md (worktree $(gp "$WORK/s/Q"))"
# a plan on the base, dated today, that no record names
printf '# Base plan\n\n## Task Ground Rules\n- A base rule %s why\n' "$MDASH" > "$SM/$P/$TODAY-base.md"
git -C "$SM" add -A && git -C "$SM" commit -qm "base plan" && git -C "$SM" push -q origin main && git -C "$SM" fetch -q origin
T "$SM" import-legacy --scan
has "...an open plan on the base" "$OUT" "plan $P/$TODAY-base.md $DOT 1 rule line(s) $DOT task import-legacy --plan $P/$TODAY-base.md"
T "$SM" import-legacy --scan --mine
hasnt "--scan --mine leaves plans out (no owner)" "$OUT" "plan $P/"
T "$SM" import-legacy --branch feature/scan --decline
same "--decline: exit 0" 0 "$RC"
T "$SM" import-legacy --scan
hasnt "...a declined branch is no longer listed" "$OUT" "branch feature/scan"
# the plan on the base: imported into this checkout as an untracked record, with the summaries of
# this checkout that name it (plan_artifact:)
printf -- '---\ntype: session-summary\nsession_date: %s\nplan_artifact: ../../artifacts/plans/%s-base.md\n---\n\n## Task Ground Rules\n- A base rule %s why\n- A rule from the base session %s why\n' "$TODAY" "$TODAY" "$MDASH" "$MDASH" > "$SM/$S/$TODAY-base-s.md"
T "$SM" import-legacy --plan "$P/$TODAY-base.md"
has "--plan alone: into this checkout, untracked" "$OUT" "in this checkout (untracked until the task has a branch)"
has "...with the summary that names the plan" "$OUT" "summary $S/$TODAY-base-s.md"
has "...its rule" "$OUT" "A rule from the base session"
T "$SM" import-legacy --plan "$P/$TODAY-base.md" --apply "$(setid)"
same "...applied: exit 0" 0 "$RC"
T "$SM" import-legacy --scan
hasnt "...a plan a record names is no longer listed" "$OUT" "plan $P/$TODAY-base.md"

echo "== t_a_finished_summary_can_be_declined_or_imported"
# finished work left summaries on the base: rules, this developer, no record and no plan
mkfx "$WORK/fs" || { echo "FAIL: building a fixture"; exit 1; }
FM="$WORK/fs/main"
for x in one two three; do summ "$FM" "$TODAY-$x.md" "$TODAY" "Rule of $x $MDASH why"; done
git -C "$FM" add -A && git -C "$FM" commit -qm sums && git -C "$FM" push -q origin main && git -C "$FM" fetch -q origin
T "$FM" import-legacy --scan --mine
for x in one two three; do has "the scan lists the summary $x, and how to decline it" "$OUT" "summary $S/$TODAY-$x.md $DOT 1 rule line(s) $DOT task import-legacy --summary $S/$TODAY-$x.md (declined: the same with --decline)"; done
T "$FM" import-legacy --summary "$S/$TODAY-one.md"; has "its proposal names the decline" "$OUT" "If the user declines: task import-legacy --summary $S/$TODAY-one.md --decline"
T "$FM" import-legacy --summary "$S/$TODAY-one.md" --decline
same "--summary --decline: exit 0" "0|" "$RC|$ERR"; has "...said" "$OUT" "$S/$TODAY-one.md is recorded as declined"
same "...no record written" "" "$(git -C "$FM" status --porcelain)"
T "$FM" import-legacy --scan --mine; hasnt "...no longer listed" "$OUT" "$TODAY-one.md"; has "...the others are" "$OUT" "$TODAY-two.md"
T "$FM" import-legacy --summary "$S/$TODAY-two.md"; T "$FM" import-legacy --summary "$S/$TODAY-two.md" --apply "$(setid)"; same "the second one imported: exit 0" 0 "$RC"
T "$FM" import-legacy --scan --mine; hasnt "...an imported one is not listed either" "$OUT" "$TODAY-two.md"
git -C "$FM" worktree add -q -b other "$WORK/fs/W" main; T "$WORK/fs/W" import-legacy --summary "$S/$TODAY-three.md" --decline; same "declined from another worktree: exit 0" 0 "$RC"
echo more > "$FM/x"; git -C "$FM" add x; git -C "$FM" commit -qm x; git -C "$FM" push -q origin main; git -C "$FM" fetch -q origin
T "$FM" list --mine --legacy-pending; same "everything imported or declined: exactly (none), after new commits too" "0|(none)" "$RC|$OUT"
T "$FM" import-legacy --summary "$S/no-such.md" --decline; same "a summary that is nowhere: exit 3" 3 "$RC"
T "$FM" import-legacy --summary "$P/x.md" --decline; same "a path that is no summary: exit 3" 3 "$RC"
T "$FM" import-legacy --plan "$P/x.md" --decline; same "--decline with a plan: usage, exit 2" 2 "$RC"; has "...naming both forms" "$ERR" "--decline goes with --branch <b> or --summary <path>"
T "$FM" import-legacy --decline; same "--decline alone: exit 2" 2 "$RC"
# an untracked summary in another worktree, declined by its path
summ "$WORK/fs/W" "$TODAY-loose.md" "$TODAY" "A loose rule $MDASH why"; T "$FM" import-legacy --scan
has "an untracked one in another worktree is listed" "$OUT" "worktree summary $S/$TODAY-loose.md"; T "$FM" import-legacy --summary "$S/$TODAY-loose.md" --decline; same "...declined by its path: exit 0" 0 "$RC"
T "$FM" import-legacy --scan; same "...(none) again" "(none)" "$OUT"
# two in a task's worktree: the command the scan prints declines that one, not the branch
git -C "$FM" worktree add -q -b feat/pair "$WORK/fs/P" main; FP="$WORK/fs/P"; rm -f "$WORK/fs/W/$S/$TODAY-loose.md"
summ "$FP" "$TODAY-p1.md" "$TODAY" "Pair one $MDASH why"; summ "$FP" "$TODAY-p2.md" "$TODAY" "Pair two $MDASH why"
declinecmd() { printf '%s\n' "$OUT" | sed -n "/$1/s/.* $DOT task \\(import-legacy .*\\) (declined: the same with --decline)\$/\\1/p"; }
T "$FM" import-legacy --scan; c="$(declinecmd "$TODAY-p1")"; has "the scan names the branch and the path" "$c" "--branch feat/pair --summary $S/$TODAY-p1.md"
eval "T \"\$FM\" $c --decline"; same "declined by the printed command: exit 0" 0 "$RC"; hasnt "...only the summary is recorded" "$OUT" "feat/pair is recorded"
T "$FM" import-legacy --scan; has "...the other summary is still listed" "$OUT" "$TODAY-p2.md"; hasnt "...the declined one is not" "$OUT" "$TODAY-p1.md"
T "$FP" new "Pair"; same "...and task new still asks about its rules" 3 "$RC"; has "...by the other summary" "$ERR" "$TODAY-p2.md"
T "$FM" import-legacy --scan; eval "T \"\$FM\" $(declinecmd "$TODAY-p2") --decline"; T "$FP" new "Pair"; same "both declined: task new goes on" 0 "$RC"

# ---------------------------------------------------------------------------------------------
# R1-19b review fix round 1 (D9, D11): each reviewer repro as a case
echo "== t_reimport_after_compaction_holds_everything [D11: integrity I7]"
T "$X" compact "$K"
has "the fixture: compact moved the old lift out of the record" "$OUT" "task compact: moved"
T "$M" import-legacy --branch feature/one
has "an entry the archive holds is not proposed again: the record holds everything" "$RC $OUT" "0 task import-legacy: $TASKS/$K.md holds everything the legacy sources hold"

echo "== t_numbered_under_the_lock [D11: integrity M2]"
DEC="- none" summ "$X" 2026-11-11-s6.md 2026-11-11 "Do not touch the billing module $MDASH out of scope" "A rule added in s4 $MDASH why" "A rule added in s5 $MDASH why" "A rule added in s6 $MDASH why"
git -C "$X" add -- "$S" && at 9 -C "$X" commit -qm s6 -- "$S"
T "$M" import-legacy --branch feature/one; SET6="$(setid)"
T "$X" rule "a rule another agent added meanwhile"
T "$M" import-legacy --branch feature/one --apply "$SET6"
same "a rule written between the proposal and --apply: the same set applies (exit 0)" 0 "$RC"
same "...no ID twice" "" "$(LC_ALL=C sed -n 's/^- \(~~\)*\(R[0-9]*\)[ ~].*/\2/p' "$F" | sort | uniq -d)"
has "...both rules in the record" "$(cat "$F")" "a rule another agent added meanwhile"
has "..." "$(cat "$F")" "A rule added in s6 $MDASH why"

echo "== t_decisions_and_paths_print_through_san [D9: integrity M6]"
RLO="$(printf '\342\200\256')"
git -C "$M" worktree add -q -b feature/four "$WORK/a/F4" main
DEC="- Use the staging key password=hunter22 for now $ARROW session-scoped
- Rename ${RLO}exe.txt file $ARROW session-scoped" summ "$WORK/a/F4" 2026-11-09-f1.md 2026-11-09 "a rule of four $MDASH why"
git -C "$WORK/a/F4" add -A && at 9 -C "$WORK/a/F4" commit -qm f1
T "$M" import-legacy --branch feature/four --decisions
same "--decisions: exit 0" 0 "$RC"
has "...a secret in a decision prints redacted" "$OUT" "password=[redacted]"
hasnt "...never its value" "$OUT" "hunter22"
hasnt "...a bidi control never prints raw" "$OUT" "$RLO"
has "...it prints as ?" "$OUT" "Rename ?exe.txt file"
ESC="$(printf '\033')"
summ "$WORK/a/F4" "2026-11-10-${RLO}x.md" 2026-11-10 "a rule with an ${ESC}escape"
git -C "$WORK/a/F4" add -A && at 9 -C "$WORK/a/F4" commit -qm f2
T "$M" import-legacy --branch feature/four
same "a refused line in a source whose name holds a bidi control: exit 3" 3 "$RC"
hasnt "...the path never prints raw" "$ERR" "$RLO"
has "...it names the file through san()" "$ERR" "2026-11-10-?x.md:"

echo "== t_temporary_worktree_hooks_and_others_worktrees [D11: integrity I6]"
git -C "$M" branch feature/five main
git -C "$M" worktree add -q "$WORK/a/F5" feature/five
summ "$WORK/a/F5" 2026-11-12-v1.md 2026-11-12 "A rule of feature five $MDASH why"
git -C "$WORK/a/F5" add -A && at 9 -C "$WORK/a/F5" commit -qm v1
git -C "$M" worktree remove "$WORK/a/F5"
# another worktree whose directory is gone (an unmounted disk): prunable, never pruned by the tool
git -C "$M" worktree add -q -b user/ext "$WORK/a/ext" main; rm -rf "$WORK/a/ext"
EXTADM="$(git -C "$M" rev-parse --path-format=absolute --git-common-dir)/worktrees/ext"
same "the fixture: the other worktree is prunable" yes "$( [ -d "$EXTADM" ] && git -C "$M" worktree list --porcelain | grep -q '^prunable' && echo yes)"
HOOKS="$M/.git/fx-no-hooks"
printf '#!/bin/sh\ntouch "%s"\n' "$WORK/post-checkout.ran" > "$HOOKS/post-checkout"
printf '#!/bin/sh\ntouch "%s"\nexit 1\n' "$WORK/pre-commit.ran" > "$HOOKS/pre-commit"
chmod +x "$HOOKS/post-checkout" "$HOOKS/pre-commit"
TIP5="$(git -C "$M" rev-parse feature/five)"
T "$M" import-legacy --branch feature/five; SET5="$(setid)"
T "$M" import-legacy --branch feature/five --apply "$SET5" --commit
same "--commit whose pre-commit hook fails: exit 1" 1 "$RC"
has "...the repository's commit hook ran" "$( [ -e "$WORK/pre-commit.ran" ] && echo ran)" "ran"
same "...the temporary worktree's checkout ran no hook (no post-checkout: no re-index)" no "$( [ -e "$WORK/post-checkout.ran" ] && echo yes || echo no)"
has "...it says the record is written and uncommitted" "$ERR" "the record stays written and uncommitted"
has "...and prints the commit command" "$ERR" "commit -m 'docs(memory): import legacy task ground rules into"
KEPT="$(printf '%s\n' "$ERR" | sed -n 's/^sumela-wiki:   the worktree of feature\/five that holds it is kept at \(.*\); commit there:$/\1/p')"
same "...the temporary worktree is kept, with the record" yes "$( [ -n "$KEPT" ] && ls "$KEPT/$TASKS/"*.md > /dev/null 2>&1 && echo yes)"
same "...kept under the git directory, where no temporary-file cleanup reaches it [N7]" "$(git -C "$M" rev-parse --path-format=absolute --git-common-dir)/sumela-import/" "${KEPT%/*}/"
same "...the branch did not move" "$TIP5" "$(git -C "$M" rev-parse feature/five)"
same "...the other worktree's administrative directory is still there (no prune)" yes "$( [ -d "$EXTADM" ] && echo yes)"
rm -f "$HOOKS/pre-commit"
printf '#!/bin/sh\nprintf "\\nHook-Ran: yes\\n" >> "$1"\n' > "$HOOKS/commit-msg"; chmod +x "$HOOKS/commit-msg"
# a later run sees the record the failed --commit left there [I4]
T "$M" import-legacy --branch feature/five
has "the proposal again: it names the uncommitted record in the kept worktree" "$OUT" "the record a failed --commit left is in $(gp "$KEPT")"
has "...and the command that commits it there" "$OUT" "git -C $(gp "$KEPT") add --"
# another uncommitted file in the kept worktree: the commit lands, the worktree stays, named (never
# git worktree remove --force), and the file survives [final micro-fix]
printf 'notes of mine\n' > "$KEPT/my-notes.txt"
T "$M" import-legacy --branch feature/five --apply "$SET5" --commit
same "--commit again, the hook fixed: exit 0" 0 "$RC"
has "...it commits the record the failed --commit left" "$OUT" "committed on feature/five"
has "...the kept worktree holding another uncommitted file stays, named" "$ERR" "the kept worktree $(gp "$KEPT") stays where it is: it holds other uncommitted files"
same "...the file survives, the worktree is still there" "notes of mine yes" "$(cat "$KEPT/my-notes.txt" 2>/dev/null) $( [ -d "$KEPT" ] && git -C "$M" worktree list | grep -q sumela-import && echo yes)"
rm -f "$KEPT/my-notes.txt"; git -C "$M" worktree remove "$KEPT"
same "...removed as the notice says, once the file is gone" no "$( [ -e "$KEPT" ] && echo yes || echo no)"
has "...the commit-msg hook ran on the docs(memory) commit" "$(git -C "$M" log -1 --format=%B feature/five)" "Hook-Ran: yes"
same "...no hook ran on the temporary worktree's checkout" no "$( [ -e "$WORK/post-checkout.ran" ] && echo yes || echo no)"
rm -f "$HOOKS/post-checkout" "$HOOKS/commit-msg"
same "...the other worktree's administrative directory is still there" yes "$( [ -d "$EXTADM" ] && echo yes)"
same "...no temporary worktree is left" "" "$(ls -A "$TMPDIR" | grep '^sumela-import' || true)"

# ---------------------------------------------------------------------------------------------
echo "== t_record_era_summary_is_no_source [R1-25]"
mkfx "$WORK/e" || { echo "FAIL: building a fixture"; exit 1; }
EM="$WORK/e/main"; EX="$WORK/e/X"; git -C "$EM" worktree add -q -b feature/era "$EX" main
# era <worktree> <name> <the task: line>: a summary whose rules were copied with task show --rules
era() { { printf -- '---\ntype: session-summary\nsession_date: %s\ndeveloper: Fixture Dev\n%s\nplan_artifact: ../../artifacts/plans/2026-11-01-feature.md\n---\n\n## Decisions Made\n- An era decision %s why\n\n## Task Ground Rules\n- R1 %s 2026-11-02 %s user %s A copied rule %s why\n' "$TODAY" "$3" "$MDASH" "$DOT" "$DOT" "$DOT" "$MDASH"; } > "$1/$S/$2"; }
era "$EX" "$TODAY-e2.md" "task: 2026-11-02-era"
T "$EM" import-legacy --scan
hasnt "--scan: an untracked summary that names a record is not listed" "$OUT" "$TODAY-e2.md"
git -C "$EX" add -A && git -C "$EX" commit -qm e2
T "$EM" list --legacy-pending
same "list --legacy-pending: nor is a branch that holds nothing else" "(none)" "$OUT"
T "$EM" import-legacy --branch feature/era
same "the import of that branch: exit 3" 3 "$RC"; has "...no source, and says why" "$ERR" "no legacy source on feature/era (no plan or summary added there (a summary that names a task record is none)"
T "$EX" import-legacy --summary "$S/$TODAY-e2.md"
same "--summary naming one: exit 3" 3 "$RC"; has "...points to the record" "$ERR" "names a task record (task:), so its rules were copied from that record"
# an older summary of the branch, without task:, is a source still, and the newest list
summ "$EX" 2026-11-02-e1.md 2026-11-02 "An old rule $MDASH why"; printf '# Feature\n\n## Task Ground Rules\n- An old rule %s why\n' "$MDASH" > "$EX/$P/2026-11-01-feature.md"
git -C "$EX" add -A && git -C "$EX" commit -qm e1
for x in "--branch feature/era" "--plan $P/2026-11-01-feature.md"; do
  # shellcheck disable=SC2086  # an option and its value, no blanks in either
  T "$EX" import-legacy $x
  same "with an older summary ($x): exit 0" 0 "$RC"; has "...its rule is in force" "$OUT" "- R1 $DOT 2026-11-0"; has "..." "$OUT" "An old rule $MDASH why"
  hasnt "...the copied rule is not proposed" "$OUT" "A copied rule"; hasnt "...nor the decision" "$OUT" "An era decision"; hasnt "...nor the summary as a source" "$OUT" "$TODAY-e2.md"
done
T "$EX" import-legacy --plan "$P/2026-11-01-feature.md"
eval "set -- $(printf '%s\n' "$OUT" | sed -n 's/^  task \(import-legacy .* --apply [0-9a-f]*\)$/\1/p')"; T "$EX" "$@"
same "...the command the proposal printed runs: exit 0" 0 "$RC"; aside_rec="$(ls "$EX/$TASKS")"; rm -f "$EX/$TASKS/$aside_rec"
T "$EM" import-legacy --scan
has "--scan: the branch, with its two legacy sources" "$OUT" "branch feature/era $DOT 2 legacy source(s) with 2 rule line(s)"
# the same from the branch's tree, with no worktree
git -C "$EM" worktree remove --force "$EX"; T "$EM" import-legacy --branch feature/era
same "a branch with no worktree: exit 0" 0 "$RC"; hasnt "...the copied rule is not proposed" "$OUT" "A copied rule"
# on the base; and a task: line that holds no key, or stands in the body, makes no record-era summary
era "$EM" "$TODAY-b1.md" 'task: "2026-11-02-era"'; era "$EM" "$TODAY-b2.md" "task: <key>"; era "$EM" "$TODAY-b3.md" "tags: x"; printf '\ntask: 2026-11-02-era\n' >> "$EM/$S/$TODAY-b3.md"
git -C "$EM" add -A && git -C "$EM" commit -qm b && git -C "$EM" push -q origin main && git -C "$EM" fetch -q origin
T "$EM" import-legacy --scan
hasnt "--scan: a base summary that names a record (quoted) is not listed" "$OUT" "$TODAY-b1.md"
has "...one whose task: is no key is" "$OUT" "summary $S/$TODAY-b2.md"; has "...one with task: in its body only is" "$OUT" "summary $S/$TODAY-b3.md"

# ---------------------------------------------------------------------------------------------
echo "== t_first_record_never_ends_legacy_rules [A-H1t]"
mkfx "$WORK/g" || { echo "FAIL: building a fixture"; exit 1; }
GM="$WORK/g/main"
gw() { git -C "$GM" worktree add -q -b "$1" "$WORK/g/$2" "${3:-main}"; }     # <branch> <dir> [<from>]
gc() { git -C "$1" add -A && git -C "$1" commit -qm "$2"; }
gs() { printf -- '---\ntype: session-summary\nsession_date: 2026-11-02\n%s\n---\n\n## Task Ground Rules\n<!-- a comment -->\n- %s\n' "$3" "$4" > "$1/$S/$2.md"; }     # <tree> <name> <a line> <rule>
recs() { ls "$1/$TASKS" 2>/dev/null | wc -l | tr -d ' '; }
refused() {  # <description> <tree> <source>
  same "$1: exit 3, nothing written" "3 ${4:-0}" "$RC $(recs "$2")"; has "...names the source" "$ERR" "($3) that no record holds"
  has "...and the import, which asks the user" "$ERR" "shows a proposal, and writes it only when the user confirms it"; }
gw feature/p p; PT="$WORK/g/p"
printf '# P\n\n## Task Ground Rules\n- A plan rule %s why\n' "$MDASH" > "$PT/$P/2026-11-01-p.md"; gc "$PT" plan
T "$PT" new "Pay"; refused "a plan's rules" "$PT" "plan $P/2026-11-01-p.md"
gs "$PT" 2026-11-02-p "branch: feature/p" "A summary rule $MDASH why"
T "$PT" new "Pay"; refused "an untracked summary's" "$PT" "summary $S/2026-11-02-p.md"
has "...the exact import" "$ERR" "task import-legacy --branch feature/p shows"
has "...the decline and the option, for the user's word" "$ERR" 'Only when the user says that they do not hold for this task: task import-legacy --branch feature/p --decline, or task new "<title>" --without-legacy-rules.'
gc "$PT" s
# a record made on the base: neither attach nor the write that attaches by itself ends them
T "$GM" new "Made on main"; GK="$TODAY-made-on-main"
T "$GM" attach --task "$GK" --worktree "$PT"; refused "attach" "$PT" "summary $S/2026-11-02-p.md"; has "...its option" "$ERR" "or task attach --task $GK --without-legacy-rules"
has "...and how to add them to this very record" "$ERR" "To add them to $GK itself: task attach --task $GK --without-legacy-rules (with the same --worktree or --branch), then AT ONCE task import-legacy --branch feature/p --key $GK."
same "...the record stays where it was" 1 "$(recs "$GM")"
mkdir -p "$PT/$TASKS"; cp "$GM/$TASKS/$GK.md" "$PT/$TASKS/"; B4="$(cat "$PT/$TASKS/$GK.md")"
T "$PT" rule "x $MDASH y"; refused "the first write" "$PT" "summary $S/2026-11-02-p.md" 1
has "...and the way into the record chosen" "$ERR" "To add them to $GK itself: task import-legacy --branch feature/p --key $GK "
T "$PT" import-legacy --branch feature/p --key "$GK"; same "...which runs: exit 0" 0 "$RC"; has "...and proposes them for that record" "$OUT" "key $GK, existing"
T "$PT" continue "next"; has "...task continue names it too" "$ERR" "--key $GK "; refused "task continue" "$PT" "summary $S/2026-11-02-p.md" 1
same "...the record is as it was" "$B4" "$(cat "$PT/$TASKS/$GK.md")"
T "$PT" close "$GK" --abandoned; same "closing it starts nothing: exit 0" 0 "$RC"; rm -f "$PT/$TASKS/$GK.md"
T "$PT" import-legacy --branch feature/p --key "$GK"; has "import into a record that is elsewhere: bring it here first" "$ERR" "bring it here first: task attach --task $GK --without-legacy-rules"
T "$GM" attach --task "$GK" --worktree "$PT" --without-legacy-rules; same "attach --without-legacy-rules: exit 0" "0 1" "$RC $(recs "$PT")"
T "$PT" import-legacy --branch feature/p; has "...the import can still put them into that record" "$OUT" "key $GK, existing"
rm -f "$PT/$TASKS/$GK.md"
T "$PT" new "Pay" --without-legacy-rules; same "new --without-legacy-rules: exit 0" "0 1" "$RC $(recs "$PT")"; rm -f "$PT/$TASKS/"*.md
# imported: the branch has its record, and a second task starts freely
T "$PT" import-legacy --branch feature/p; T "$PT" import-legacy --branch feature/p --apply "$(setid)"; same "the import itself is no first record that refuses: exit 0" 0 "$RC"
T "$PT" new "Another"; same "with a record of the branch: exit 0" 0 "$RC"; rm -f "$PT/$TASKS/$TODAY-another.md"; gc "$PT" record; PK="$(ls "$PT/$TASKS" | sed 's/\.md$//')"
# what is not this branch's own never blocks
gw feature/child c feature/p~1
T "$WORK/g/c" new "Child"; same "rules another record holds: exit 0" 0 "$RC"; has "...with a notice" "$ERR" "are in another task's record already"; rm -f "$WORK/g/c/$TASKS/"*.md
T "$WORK/g/c" attach --task "$PK" --copy feature/p; same "attaching the record that holds them: exit 0" 0 "$RC"; hasnt "...no notice" "$ERR" "another task's record already"
gw feature/sib s; gs "$WORK/g/s" 2026-11-03-s "tags: x" "A sibling's rule"; gc "$WORK/g/s" s; gw feature/m m; printf 'x\n' > "$WORK/g/m/x"; gc "$WORK/g/m" x; git -C "$WORK/g/m" merge -q --no-ff -m m feature/sib
T "$WORK/g/m" new "Merged"; same "a merged sibling's: exit 0" "0 " "$RC $ERR"
gw feature/o o; gs "$WORK/g/o" 2026-11-03-a "branch: feature/zzz" "Of another branch"; gs "$WORK/g/o" 2026-11-03-b "branch: feature/o" "None."; gs "$WORK/g/o" 2026-11-04-c "task: 2026-11-02-era" "Copied from a record"
T "$WORK/g/o" new "O"; same "another branch's, a None list, a record-era summary: exit 0" "0 " "$RC $ERR"
gw feature/l l; gs "$WORK/g/l" 2026-11-03-l "branch: feature/l" "~~Gone~~ $MDASH lifted 2026-11-03: why"
T "$WORK/g/l" new "L"; same "only lifted rules: exit 0" "0 " "$RC $ERR"
gw feature/f f; gs "$WORK/g/f" 2026-11-03-f "branch: feature/f" "An old rule"
T "$WORK/g/f" new "Follow-up" --from "$PK" --copy feature/p; same "new --from: as before, exit 0" 0 "$RC"; rm -f "$WORK/g/f/$TASKS/"*.md
T "$WORK/g/f" import-legacy --branch feature/f --decline; T "$WORK/g/f" new "F"; same "declined by the user: exit 0" 0 "$RC"
gs "$GM" 2026-11-03-main "tags: x" "On the base checkout"; T "$GM" new "On main"; same "a base checkout: exit 0" 0 "$RC"
# a plan's rule beside a newer summary whose list is None: in force only when it was added after it
gw feature/n n; NT="$WORK/g/n"; printf '# N\n\n## Task Ground Rules\n- Dropped since\n' > "$NT/$P/2026-11-01-n.md"; at 1 -C "$NT" add -A; at 1 -C "$NT" commit -qm p; gs "$NT" 2026-11-02-n "branch: feature/n" "None"; at 2 -C "$NT" add -A; at 2 -C "$NT" commit -qm s
T "$NT" new "N"; same "a plan rule the newest summary dropped: exit 0" 0 "$RC"; rm -f "$NT/$TASKS/"*.md
printf -- '- Added later\n' >> "$NT/$P/2026-11-01-n.md"; at 3 -C "$NT" add -A; at 3 -C "$NT" commit -qm later
T "$NT" new "N"; refused "one added to the plan after it" "$NT" "plan $P/2026-11-01-n.md"
gw 'fix/a;b' ab; gs "$WORK/g/ab" 2026-11-03-ab "tags: x" "An odd rule"
T "$WORK/g/ab" new "Ab"; has "a branch name the import does not take: by the file" "$ERR" "task import-legacy --summary $S/2026-11-03-ab.md shows"; hasnt "...no decline offered" "$ERR" "--decline"

# ---------------------------------------------------------------------------------------------
echo "== t_usage_errors"
T "$SM" import-legacy
same "no source named: exit 2" 2 "$RC"
T "$SM" import-legacy --branch "../x"
same "--branch with a bad name: exit 2" 2 "$RC"
T "$SM" import-legacy --branch no-such-branch
same "--branch that is no local branch: exit 3" 3 "$RC"
T "$SM" import-legacy --branch main
same "--branch on a base: exit 3" 3 "$RC"
T "$SM" import-legacy --plan /etc/passwd
same "--plan with an absolute path: exit 2" 2 "$RC"
T "$SM" import-legacy --branch feature/scan --apply nothex
same "--apply that is no set ID: exit 2" 2 "$RC"
T "$SM" import-legacy --mine
same "--mine without --scan: exit 2" 2 "$RC"
T "$SM" import-legacy --plan "$P/$TODAY-base.md" --apply 0123456789ab --commit
same "--commit without --branch: exit 2" 2 "$RC"

echo ""
echo "test_wiki_task_legacy.sh: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
