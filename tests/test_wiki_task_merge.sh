#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# tests/test_wiki_task_merge.sh - sumela-wiki task merge, verify-merge and compact (R1-19b):
# task records across branches [D-U4]. lib/wiki-task-merge.sh's header is the contract.
#
#   t_entry_core_and_postcheck            entry_core's identities; merge_postcheck passes a union
#                                         and names a lost line, a lost strike, a lost confirmation,
#                                         a lost home; the same bytes under gawk and mawk when they
#                                         are installed (else a SKIP: the GNU run is pending)
#   t_merge_union_renumbers_collisions_and_notices [RQ-27]
#   t_merge_is_direction_independent      merge(a, b) == merge(b, a), in memory and through git
#   t_divergent_lift_no_live_duplicate    [RT-14]
#   t_resolved_question_and_pruned_note_stay_struck_after_merge [RT-14]
#   t_different_sections_and_own_blocks_merge_clean_in_git [RT-06]
#   t_same_section_conflict_resolve_stages_union
#   t_host_ui_resolution_dropping_a_line_reported_and_repaired [RT-06][RQ-12]
#   t_add_add_two_developers_both_kept
#   t_compact_moves_struck_keeps_stubs_and_refs_resolve [RQ-27]
# and the decisions R1-19b made where the plan is silent (the R1-19 review's amendments):
#   t_merge_from_works_as_r1_19_prints_it  the ID-conflict refusal's command, run as printed
#   t_merge_per_field_representative       struck if either, the user's, the most promoted home
#   t_merge_never_writes_a_hostile_line    exit 3 naming copy, line and ID; nothing written
#   t_stub_never_resurrects_and_needs_its_archive
#   t_repair_dedupes_one_copy               task-dup's fixer
#   t_renumbered_entry_readers              home, restatement and new --from after a renumbering
#   t_resolve_refuses_hand_edits, t_verify_merge_reports_duplicates; a restatement of a compacted
#   (archived) rule stays refused
#   t_verify_merge_stays_cheap              ~50 merges: git runs a fixed number of times; timed
#   t_merge_large_record_timed, t_usage_errors
# Every case builds its own throwaway repositories under one temporary directory.
#
# Run from anywhere:  bash tests/test_wiki_task_merge.sh
# Exit 0 = all assertions passed, 1 = a failure (printed above).
# -----------------------------------------------------------------------------
set -uo pipefail
unset CDPATH

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
TOOL_DIR="$REPO_ROOT/.sumela/skills/using-second-brain/scripts"
TOOL="$TOOL_DIR/sumela-wiki.sh"
for f in "$TOOL" "$TOOL_DIR/lib/wiki-task.sh" "$TOOL_DIR/lib/wiki-task-merge.sh"; do
  [ -f "$f" ] || { echo "FAIL: $f missing"; exit 1; }
done
# shellcheck source=lib/wiki-fixture.sh
. "$REPO_ROOT/tests/lib/wiki-fixture.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/wiki-task-merge.XXXXXX")" && [ -n "$WORK" ] && [ -d "$WORK" ] || { echo "FAIL: cannot create a temporary directory (mktemp -d)" >&2; exit 1; }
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
# the in-memory merge (lib's subshell has the modules): mmerge <a> <b> <out>; mcat prints <out> too
mmerge() { wiki_rt; WTM_MAX_R="${WTM_MAX_R:-0}" _wtm_merge "$1" "$2" "$3"; }
mcat() { mmerge "$@" && cat "$3"; }
ms() { perl -MTime::HiRes=time -e 'printf "%d\n", time * 1000' 2>/dev/null || echo $(( $(date +%s) * 1000 )); }
# lib <dir> <command>...: <command> with the task modules loaded and anchored at <dir>
lib() {
  local d="$1"; shift
  ( cd "$d" || exit 99
    WIKI_TOOL_DIR="$TOOL_DIR" WIKI_TOOL_ROOT="$REPO_ROOT" WIKI_TOOL="$TOOL" WIKI_SUB=task
    . "$TOOL_DIR/lib/wiki-common.sh"; . "$TOOL_DIR/lib/wiki-task.sh"; . "$TOOL_DIR/lib/wiki-task-merge.sh"
    wiki_anchor ""
    "$@" )
}
# mkfx <dir>: <dir>/origin.git and <dir>/main (the install, on main; origin/HEAD the one base)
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
recf() { printf '%s/%s/%s.md' "$1" "$TASKS" "$2"; }
newkey() { printf '%s' "$OUT" | sed -n 's|^created .*/_tasks/\(.*\)\.md (task .*|\1|p'; }
inforce() { printf '%s\n' "$2" | LC_ALL=C sed -n "s/^- \\($1[0-9][0-9]*\\) $DOT .*/\\1/p" | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//'; }
struck() { printf '%s\n' "$2" | LC_ALL=C sed -n "s/^- ~~\\($1[0-9][0-9]*\\)[ ~].*/\\1/p" | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//'; }
# ins <file> <heading> <line>: <line> as the last line of that section, by hand (a hand edit)
ins() { WIKI_H="$2" WIKI_L="$3" LC_ALL=C awk 'BEGIN { h = ENVIRON["WIKI_H"]; l = ENVIRON["WIKI_L"] }
    $0 == h { print; f = 1; next } f && /^## / { print l; print ""; f = 0 } f && /^[ \t]*$/ { next } { print } END { if (f) print l }' "$1" > "$WORK/ins.x" && cp "$WORK/ins.x" "$1"; }
commitall() { git -C "$1" add -A && git -C "$1" commit -qm "${2:-docs(memory): session}"; }
# a record text, for the in-memory merges: rec <file> <created> <lines of ## Task Ground Rules>...
REC_HEAD() { printf -- '---\ntype: task\ntask: 2026-01-01-mem\ntitle: Mem\nowner: Fixture Dev\nowner_key: dev-one\nstatus: active\ncreated: %s\nspec: -\nplan: -\n---\n\n# Task %s Mem\n\n' "$1" "$MDASH"; }

# ---------------------------------------------------------------------------------------------
echo "== t_entry_core_and_postcheck"
mkfx "$WORK/ec" || { echo "FAIL: building the fixture"; exit 1; }
EM="$WORK/ec/main"
{ REC_HEAD 2026-01-01T00:00:00Z
  printf '## Task Ground Rules\n- R1 %s 2026-01-02 %s agent %s keep the API\n- ~~R2 %s 2026-01-02 %s user %s no new dependency~~ %s lifted 2026-01-03: allowed\n- ~~R3~~ %s archive/tasks/2026-01-01-mem-1.md\n- R7 %s 2026-01-04 %s user %s a moved rule (renumbered from R4 on 2026-01-05)\n\n' "$DOT" "$DOT" "$DOT" "$DOT" "$DOT" "$DOT" "$MDASH" "$ARROW" "$DOT" "$DOT" "$DOT"
  printf '## Task Decisions\n- D1 %s 2026-01-02 %s user %s one parser %s AD-12\n\n## Open Questions\n\n## Agent Notes\n\n## Continue Point\n\n## Sessions\n\n## Close-out\n' "$DOT" "$DOT" "$DOT" "$ARROW"; } > "$WORK/ec.a"
EXP="R	2026-01-02 $DOT keep the API	R1
R	2026-01-02 $DOT no new dependency	R2
R	~~R3~~	R3
R	2026-01-04 $DOT a moved rule	R7
D	2026-01-02 $DOT one parser	D1"
same "entry_core: date and text; strike, by, home, renumbering and ID aside; a stub as itself" "$EXP" "$(lib "$EM" entry_core < "$WORK/ec.a")"
# b: R1 confirmed and struck, D1 homed as task (an older home), a note
sed -e "s/^- R1 $DOT 2026-01-02 $DOT agent $DOT keep the API\$/- ~~R1 $DOT 2026-01-02 $DOT user $DOT keep the API~~ $MDASH lifted 2026-01-06: done/" \
    -e "s/ $ARROW AD-12\$/ $ARROW task/" "$WORK/ec.a" > "$WORK/ec.b"
ins "$WORK/ec.b" "## Agent Notes" "- N1 $DOT 2026-01-06 $DOT agent $DOT a note"
lib "$EM" mmerge "$WORK/ec.a" "$WORK/ec.b" "$WORK/ec.m" > /dev/null 2>&1
same "the merge of a and b passes merge_postcheck" 0 "$(lib "$EM" merge_postcheck "$WORK/ec.a" "$WORK/ec.b" "$WORK/ec.m" > /dev/null 2>&1; echo $?)"
has "...R1 struck and the user's (a strike only ever adds; the confirmation kept)" "$(cat "$WORK/ec.m")" "- ~~R1 $DOT 2026-01-02 $DOT user $DOT keep the API~~ $MDASH lifted 2026-01-06: done"
has "...D1 keeps its promoted home" "$(cat "$WORK/ec.m")" "one parser $ARROW AD-12"
has "...the note came in" "$(cat "$WORK/ec.m")" "- N1 $DOT 2026-01-06 $DOT agent $DOT a note"
grep -v '^- N1 ' "$WORK/ec.m" > "$WORK/ec.m1"
out="$(lib "$EM" merge_postcheck "$WORK/ec.a" "$WORK/ec.b" "$WORK/ec.m1")"; rc=$?
same "a merged text that dropped N1: merge_postcheck exits 1" 1 "$rc"
has "...naming the line" "$out" "lost: $WORK/ec.b: - N1 $DOT 2026-01-06 $DOT agent $DOT a note"
sed "s/^- ~~R1 $DOT 2026-01-02 $DOT user $DOT keep the API~~ .*/- R1 $DOT 2026-01-02 $DOT agent $DOT keep the API/" "$WORK/ec.m" > "$WORK/ec.m2"
out="$(lib "$EM" merge_postcheck "$WORK/ec.a" "$WORK/ec.b" "$WORK/ec.m2")"
has "a merged text that un-struck R1: its strike is named lost" "$out" "its strike: - ~~R1"
has "...and its confirmation" "$out" "its confirmation (by user)"
sed "s/ $ARROW AD-12\$/ $ARROW task/" "$WORK/ec.m" > "$WORK/ec.m3"
has "a merged text that demoted D1's home: named" "$(lib "$EM" merge_postcheck "$WORK/ec.a" "$WORK/ec.b" "$WORK/ec.m3")" "its home AD-12"
grep -v '^- ~~R3~~' "$WORK/ec.m" > "$WORK/ec.m4"
has "a merged text without the stub: named" "$(lib "$EM" merge_postcheck "$WORK/ec.a" "$WORK/ec.b" "$WORK/ec.m4")" "lost: $WORK/ec.a: - ~~R3~~"
# the same bytes under each awk this machine has (POSIX awk only in the code under test)
mkdir -p "$WORK/awkout"
lib "$EM" entry_core < "$WORK/ec.a" > "$WORK/awkout/core.def"
lib "$EM" merge_postcheck "$WORK/ec.a" "$WORK/ec.b" "$WORK/ec.m1" > "$WORK/awkout/post.def" 2>&1
lib "$EM" mcat "$WORK/ec.a" "$WORK/ec.b" "$WORK/awkout/m.def.txt" > "$WORK/awkout/merge.def" 2>&1
echo "  note  awk on PATH: $(command -v awk) ($(awk --version 2>/dev/null | head -1 || awk -W version 2>/dev/null | head -1 || echo 'version unknown'))"
alts=0
for alt in gawk mawk busybox; do
  ap="$(command -v "$alt" 2>/dev/null)" || continue
  [ "$alt" = busybox ] && { "$ap" awk 'BEGIN { exit 0 }' 2>/dev/null || continue; }
  alts=$((alts + 1))
  mkdir -p "$WORK/shim-$alt"
  if [ "$alt" = busybox ]; then printf '#!/bin/sh\nexec %s awk "$@"\n' "$ap" > "$WORK/shim-$alt/awk"; else printf '#!/bin/sh\nexec %s "$@"\n' "$ap" > "$WORK/shim-$alt/awk"; fi
  chmod +x "$WORK/shim-$alt/awk"
  PATH="$WORK/shim-$alt:$PATH" lib "$EM" entry_core < "$WORK/ec.a" > "$WORK/awkout/core.$alt"
  PATH="$WORK/shim-$alt:$PATH" lib "$EM" merge_postcheck "$WORK/ec.a" "$WORK/ec.b" "$WORK/ec.m1" > "$WORK/awkout/post.$alt" 2>&1
  PATH="$WORK/shim-$alt:$PATH" lib "$EM" mcat "$WORK/ec.a" "$WORK/ec.b" "$WORK/awkout/m.$alt.txt" > "$WORK/awkout/merge.$alt" 2>&1
  same "entry_core: the same bytes under $alt as under the default awk" "$(cat "$WORK/awkout/core.def")" "$(cat "$WORK/awkout/core.$alt")"
  same "merge_postcheck: the same bytes under $alt" "$(cat "$WORK/awkout/post.def")" "$(cat "$WORK/awkout/post.$alt")"
  same "the merge: the same bytes under $alt" "$(cat "$WORK/awkout/merge.def")" "$(cat "$WORK/awkout/merge.$alt")"
done
[ "$alts" -gt 0 ] || skip "no gawk or mawk on this machine: entry_core, merge_postcheck and the merge were run under $(command -v awk) only; the BSD/GNU comparison is pending (the first Linux CI run, where gawk is the default awk)"

# ---------------------------------------------------------------------------------------------
echo "== t_merge_union_renumbers_collisions_and_notices"
mkfx "$WORK/rn" || { echo "FAIL: building a fixture"; exit 1; }
RM="$WORK/rn/main"
T "$RM" new "Renumber task"; RK="$(newkey)"
T "$RM" rule "R1 the shared rule"
git -C "$RM" worktree add -q -b task/a "$WORK/rn/A" main
T "$RM" attach --worktree "$WORK/rn/A"; commitall "$WORK/rn/A" "docs(memory): attach"
git -C "$RM" worktree add -q -b task/b "$WORK/rn/B" task/a
# two clones that could not see each other allocated R2 each (by hand: the offline case)
ins "$(recf "$WORK/rn/A" "$RK")" "## Task Ground Rules" "- R2 $DOT 2026-01-10 $DOT user $DOT R2 on A"
ins "$(recf "$WORK/rn/B" "$RK")" "## Task Ground Rules" "- R2 $DOT 2026-01-11 $DOT user $DOT R2 on B"
commitall "$WORK/rn/A"; commitall "$WORK/rn/B"
git -C "$RM" merge -q --no-ff -m "Merge task/a" task/a > /dev/null 2>&1
git -C "$RM" merge -q --no-ff -m "Merge task/b" task/b > "$WORK/rn.merge" 2>&1
same "the same ID appended on both branches: git conflicts" 1 "$(grep -c CONFLICT "$WORK/rn.merge")"
T "$RM" merge --resolve
same "task merge --resolve: exit 0" 0 "$RC"
F="$(recf "$RM" "$RK")"
same "...R1, R2 and R3 in force (one R2 renumbered)" "R1 R2 R3" "$(inforce R "$(cat "$F")")"
has "...the renumbered one says from where, at the end of its text" "$(cat "$F")" " (renumbered from R2 on $TODAY)"
same "...one renumbering line in Close-out (the digest's notice, R1-21)" 1 "$(grep -c "^- ${TODAY}T[0-9:]*Z $DOT renumbered $DOT R2${ARROW}R3\$" "$F")"
has "...the output names it" "$OUT" "renumbered (another entry held the ID; a Close-out line records each): R2${ARROW}R3"
same "...staged, nothing left in conflict" "" "$(git -C "$RM" ls-files -u)"
git -C "$RM" commit -qm "Merge task/b" > /dev/null 2>&1
T "$RM" verify-merge HEAD
same "verify-merge after it: nothing on stdout" "" "$OUT"
has "...and a summary on stderr" "$ERR" "1 merge(s) touching task records checked; nothing lost"
T "$RM" rule --task "$RK" "a rule after the merge"
same "the next ID is past the renumbered one" "R4" "$(printf '%s' "$OUT" | sed -n 's/^\(R[0-9]*\): recorded.*/\1/p')"
# a second merge with the older copy (task/b still holds R2 = "R2 on B") never renumbers again
T "$RM" merge --task "$RK" --from task/b
case "$OUT" in *"nothing to merge"*) ok "a later merge with the copy a renumbering came from: nothing to merge (no second renumbering)" ;;
  *) bad "a later merge with the copy a renumbering came from renumbered again: $OUT" ;; esac
same "...still one line with that text" 1 "$(grep -c 'R2 on B' "$F")"

# ---------------------------------------------------------------------------------------------
echo "== t_merge_is_direction_independent"
mkfx "$WORK/di" || { echo "FAIL: building a fixture"; exit 1; }
DM="$WORK/di/main"
{ REC_HEAD 2026-01-01T00:00:00Z
  printf '%s\n' "## Task Ground Rules" "- R1 $DOT 2026-01-02 $DOT user $DOT shared" "- R2 $DOT 2026-01-03 $DOT user $DOT only in a" "" "## Task Decisions" "" "## Open Questions" "" "## Agent Notes" "" \
    "## Continue Point" "" "### task/a" "- 2026-01-03T10:00:00Z $DOT a next $DOT checkpoint: -" "" "## Sessions" "- 2026-01-03 $DOT task/a $DOT s-a.md" "" "## Close-out"; } > "$WORK/di.a"
{ REC_HEAD 2026-01-01T00:00:00Z
  printf '%s\n' "## Task Ground Rules" "- ~~R1 $DOT 2026-01-02 $DOT user $DOT shared~~ $MDASH lifted 2026-01-04: done" "- R2 $DOT 2026-01-04 $DOT user $DOT only in b" "" "## Task Decisions" "" "## Open Questions" "" "## Agent Notes" "" \
    "## Continue Point" "" "### task/b" "- 2026-01-04T10:00:00Z $DOT b next $DOT checkpoint: -" "" "## Sessions" "- 2026-01-04 $DOT task/b $DOT s-b.md" "" "## Close-out"; } > "$WORK/di.b"
lib "$DM" mmerge "$WORK/di.a" "$WORK/di.b" "$WORK/di.ab" > /dev/null 2>&1
lib "$DM" mmerge "$WORK/di.b" "$WORK/di.a" "$WORK/di.ba" > /dev/null 2>&1
same "merge(a, b) == merge(b, a), byte for byte (the renumbering stamp aside)" "$(sed 's/^- [0-9T:Z-]* \(.\) renumbered/- <now> \1 renumbered/' "$WORK/di.ab")" "$(sed 's/^- [0-9T:Z-]* \(.\) renumbered/- <now> \1 renumbered/' "$WORK/di.ba")"
has "...R1 struck" "$(cat "$WORK/di.ab")" "- ~~R1 $DOT 2026-01-02 $DOT user $DOT shared~~"
same "...both R2s kept, one renumbered" "R2 R3" "$(inforce R "$(cat "$WORK/di.ab")")"
same "...both Continue Point blocks" "2" "$(grep -c '^### task/' "$WORK/di.ab")"
has "...both Sessions lines" "$(cat "$WORK/di.ab")" "s-a.md"
has "..." "$(cat "$WORK/di.ab")" "s-b.md"
same "merge(a, a) is a" "$(cat "$WORK/di.a")" "$(lib "$DM" mcat "$WORK/di.a" "$WORK/di.a" "$WORK/di.aa" 2>/dev/null)"

# ---------------------------------------------------------------------------------------------
echo "== t_divergent_lift_no_live_duplicate"
mkfx "$WORK/dl" || { echo "FAIL: building a fixture"; exit 1; }
LM="$WORK/dl/main"
T "$LM" new "Divergent lift"; LK="$(newkey)"
T "$LM" rule "R1 rule to lift on A"; T "$LM" rule "R2 kept"
git -C "$LM" worktree add -q -b task/a "$WORK/dl/A" main
T "$LM" attach --worktree "$WORK/dl/A"; commitall "$WORK/dl/A" "docs(memory): attach"
git -C "$LM" worktree add -q -b task/b "$WORK/dl/B" task/a
T "$WORK/dl/A" lift R1 "lifted on A"; commitall "$WORK/dl/A"
T "$WORK/dl/B" rule --task "$LK" "R3 on B"; commitall "$WORK/dl/B"
cp "$(recf "$WORK/dl/A" "$LK")" "$WORK/dl.A0"; cp "$(recf "$WORK/dl/B" "$LK")" "$WORK/dl.B0"
T "$WORK/dl/B" merge --task "$LK" --from task/a
same "B merges A's copy: exit 0" 0 "$RC"
FB="$(recf "$WORK/dl/B" "$LK")"
same "...exactly one R1, struck" "1|R1|R2 R3" "$(grep -c '^- \(~~\)\{0,1\}R1 ' "$FB")|$(struck R "$(cat "$FB")")|$(inforce R "$(cat "$FB")")"
T "$WORK/dl/A" merge --task "$LK" --from task/b
FA="$(recf "$WORK/dl/A" "$LK")"
same "A merges B's copy (the other order): one R1, struck; R2 and R3" "1|R1|R2 R3" "$(grep -c '^- \(~~\)\{0,1\}R1 ' "$FA")|$(struck R "$(cat "$FA")")|$(inforce R "$(cat "$FA")")"
same "...and the same entry lines both ways" "$(grep '^- \(~~\)\{0,1\}R' "$FA" | LC_ALL=C sort)" "$(grep '^- \(~~\)\{0,1\}R' "$FB" | LC_ALL=C sort)"

# ---------------------------------------------------------------------------------------------
echo "== t_resolved_question_and_pruned_note_stay_struck_after_merge"
T "$WORK/dl/A" question "Q1 does it stream?"; T "$WORK/dl/A" note "N1 the lexer is slow"
commitall "$WORK/dl/A"
T "$WORK/dl/B" merge --task "$LK" --from task/a
T "$WORK/dl/A" resolve Q1 "yes, it streams"; T "$WORK/dl/A" prune N1 "fixed"; commitall "$WORK/dl/A"
T "$WORK/dl/B" note --task "$LK" "N2 only on B"; commitall "$WORK/dl/B"
T "$WORK/dl/B" merge --task "$LK" --from task/a
same "Q1 resolved on A, open on B: struck after the merge" "Q1" "$(struck Q "$(cat "$FB")")"
same "...N1 pruned on A: struck; N2 in force" "N1|N2" "$(struck N "$(cat "$FB")")|$(inforce N "$(cat "$FB")")"
has "...with A's answer" "$(cat "$FB")" "resolved $TODAY: yes, it streams"

# ---------------------------------------------------------------------------------------------
echo "== t_different_sections_and_own_blocks_merge_clean_in_git"
mkfx "$WORK/cl" || { echo "FAIL: building a fixture"; exit 1; }
CM="$WORK/cl/main"
T "$CM" new "Clean merge"; CK="$(newkey)"
T "$CM" rule "R1 base rule"
git -C "$CM" worktree add -q -b task/p1 "$WORK/cl/P1" main
T "$CM" attach --worktree "$WORK/cl/P1"; commitall "$WORK/cl/P1" "docs(memory): attach"
git -C "$CM" merge -q --no-ff -m "Merge PR 1" task/p1
git -C "$CM" worktree add -q -b task/p2 "$WORK/cl/P2" main
T "$WORK/cl/P2" attach --task "$CK"; commitall "$WORK/cl/P2" "docs(memory): attach"
T "$WORK/cl/P1" decide "D1 on p1"; T "$WORK/cl/P1" continue "p1 next"; commitall "$WORK/cl/P1"
T "$WORK/cl/P2" question "Q1 on p2"; T "$WORK/cl/P2" continue "p2 next"; commitall "$WORK/cl/P2"
git -C "$CM" merge -q --no-ff -m "Merge PR 2" task/p2 > /dev/null 2>&1; r2=$?
git -C "$CM" merge -q --no-ff -m "Merge PR 3" task/p1 > /dev/null 2>&1; r3=$?
same "different sections and their own blocks: git merges clean, both orders' first" "0 0" "$r2 $r3"
T "$CM" verify-merge HEAD~2..HEAD
same "...verify-merge over both merges: nothing on stdout" "" "$OUT"
has "...three merges checked" "$ERR" "merge(s) touching task records checked; nothing lost"

# ---------------------------------------------------------------------------------------------
echo "== t_same_section_conflict_resolve_stages_union"
mkfx "$WORK/ss" || { echo "FAIL: building a fixture"; exit 1; }
SM="$WORK/ss/main"
T "$SM" new "Same section"; SK="$(newkey)"
T "$SM" rule "R1 base"
git -C "$SM" worktree add -q -b task/a "$WORK/ss/A" main
T "$SM" attach --worktree "$WORK/ss/A"; commitall "$WORK/ss/A" "docs(memory): attach"
git -C "$SM" merge -q --no-ff -m "Merge attach" task/a
git -C "$SM" worktree add -q -b task/b "$WORK/ss/B" main
T "$WORK/ss/B" attach --task "$SK"; commitall "$WORK/ss/B" "docs(memory): attach"
T "$WORK/ss/A" rule "R2 on A"; T "$WORK/ss/A" set --spec docs/second-brain/artifacts/specs/2026-01-01-x.md; commitall "$WORK/ss/A"
T "$WORK/ss/B" rule "R3 on B"; commitall "$WORK/ss/B"
git -C "$SM" merge -q --no-ff -m "Merge A" task/a > /dev/null 2>&1
git -C "$SM" merge -q --no-ff -m "Merge B" task/b > "$WORK/ss.merge" 2>&1
same "two branches appending rules: git conflicts" 1 "$(grep -c CONFLICT "$WORK/ss.merge")"
T "$SM" merge --resolve --task "$SK"
same "--resolve --task: exit 0" 0 "$RC"
SF="$(recf "$SM" "$SK")"
same "...the union: R1, R2, R3, no renumbering (R1-19 numbered them apart)" "R1 R2 R3" "$(inforce R "$(cat "$SF")")"
grep -q '^<<<<<<<\|^>>>>>>>\|^=======$' "$SF" && bad "...no conflict markers" || ok "...no conflict markers"
has "...a frontmatter value one side changed since the common base (stage :1:) is kept, whichever copy is newer" "$(cat "$SF")" "spec: docs/second-brain/artifacts/specs/2026-01-01-x.md"
same "...staged: nothing unmerged, the index holds the file" "|$(git -C "$SM" hash-object "$SF")" "$(git -C "$SM" ls-files -u)|$(git -C "$SM" ls-files -s -- "$TASKS/$SK.md" | cut -d' ' -f2)"
has "...it says what to run next" "$OUT" "next: git merge --continue"
git -C "$SM" commit -qm "Merge B" > /dev/null 2>&1
same "...the user commits the merge" 0 "$?"
T "$SM" merge --resolve
has "--resolve with no conflict: says so, exit 0" "$RC $OUT" "0 task merge --resolve: no task record is in conflict here; nothing to resolve"

# ---------------------------------------------------------------------------------------------
echo "== t_host_ui_resolution_dropping_a_line_reported_and_repaired"
git -C "$SM" reset -q --hard HEAD~1
git -C "$SM" merge -q --no-ff -m "Merge B" task/b > /dev/null 2>&1
# a host UI "resolution": theirs taken whole, ours' R2 dropped
git -C "$SM" show "task/b:$TASKS/$SK.md" > "$SF"
git -C "$SM" add -A && git -C "$SM" commit -qm "Merge B (resolved in a host UI)" > /dev/null 2>&1
T "$SM" verify-merge HEAD
same "verify-merge names the loss" "record $SK lost R2 in $(git -C "$SM" rev-parse --short HEAD)" "$OUT"
same "...and exits 0 (it reports)" 0 "$RC"
has "...the hint names the repair" "$ERR" "task merge --repair <key>"
T "$SM" verify-merge "HEAD~1..HEAD"
same "the range form finds it too" "record $SK lost R2 in $(git -C "$SM" rev-parse --short HEAD)" "$OUT"
T "$SM" merge --repair "$SK"
same "--repair: exit 0" 0 "$RC"
same "...R2 is back, R1 and R3 kept" "R1 R2 R3" "$(inforce R "$(cat "$SF")")"
has "...it names the merge and what it lost" "$OUT" "merged the two parents of $(git -C "$SM" rev-parse --short HEAD) again (it lost R2)"
has "...and prints the memory commit" "$OUT" "commit -m 'docs(memory): repair $SK'"
same "...the working tree only: nothing staged or committed" " M $TASKS/$SK.md" "$(git -C "$SM" status --porcelain -- "$TASKS")"
T "$SM" merge --repair "$SK"
has "...a second --repair: nothing to repair" "$OUT" "holds everything $(git -C "$SM" rev-parse --short HEAD) lost already; nothing to repair"
git -C "$SM" commit -qam "docs(memory): repair $SK"

# ---------------------------------------------------------------------------------------------
echo "== t_add_add_two_developers_both_kept"
mkfx "$WORK/aa" || { echo "FAIL: building a fixture"; exit 1; }
AM="$WORK/aa/main"
git -C "$AM" worktree add -q -b task/one "$WORK/aa/O" main
git -C "$AM" worktree add -q -b task/two "$WORK/aa/W" main
mkdir -p "$WORK/aa/O/$TASKS" "$WORK/aa/W/$TASKS"
for x in O W; do
  { printf -- '---\ntype: task\ntask: 2026-02-01-same-key\ntitle: Same key\nowner: Dev %s\nowner_key: dev-%s\nstatus: active\ncreated: 2026-02-01T0%s:00:00Z\nspec: -\nplan: -\n---\n\n# Task %s Same key\n\n## Task Ground Rules\n- R1 %s 2026-02-01 %s user %s rule of %s\n\n## Task Decisions\n\n## Open Questions\n\n## Agent Notes\n\n## Continue Point\n\n## Sessions\n\n## Close-out\n' "$x" "$( [ $x = O ] && echo one || echo two)" "$( [ $x = O ] && echo 1 || echo 2)" "$MDASH" "$DOT" "$DOT" "$DOT" "$x"; } > "$WORK/aa/$x/$TASKS/2026-02-01-same-key.md"
  commitall "$WORK/aa/$x" "docs(memory): new"
done
git -C "$AM" merge -q --no-ff -m "Merge one" task/one > /dev/null 2>&1
git -C "$AM" merge -q --no-ff -m "Merge two" task/two > "$WORK/aa.merge" 2>&1
same "two developers, one key, two tasks: add/add conflict" 1 "$(grep -c 'CONFLICT (add/add)' "$WORK/aa.merge")"
T "$AM" merge --resolve
same "--resolve: exit 0" 0 "$RC"
has "...ours stays, theirs is saved under its owner_key" "$OUT" "theirs is $TASKS/2026-02-01-same-key-dev-two.md (task: 2026-02-01-same-key-dev-two); both staged"
has "...ours: its own rule" "$(cat "$(recf "$AM" 2026-02-01-same-key)")" "rule of O"
hasnt "...not theirs" "$(cat "$(recf "$AM" 2026-02-01-same-key)")" "rule of W"
has "...theirs, whole, with its own key" "$(cat "$(recf "$AM" 2026-02-01-same-key-dev-two)")" "task: 2026-02-01-same-key-dev-two"
has "..." "$(cat "$(recf "$AM" 2026-02-01-same-key-dev-two)")" "rule of W"
same "...both staged" "" "$(git -C "$AM" ls-files -u)"
git -C "$AM" commit -qm "Merge two" > /dev/null 2>&1
T "$AM" verify-merge HEAD
same "verify-merge follows the add/add to the saved record: nothing lost" "" "$OUT"

# ---------------------------------------------------------------------------------------------
echo "== t_merge_from_works_as_r1_19_prints_it"
mkfx "$WORK/fr" || { echo "FAIL: building a fixture"; exit 1; }
FM="$WORK/fr/main"
T "$FM" new "From task"; FK="$(newkey)"
T "$FM" rule "R1 base"
git -C "$FM" worktree add -q -b task/a "$WORK/fr/A" main
T "$FM" attach --worktree "$WORK/fr/A"; commitall "$WORK/fr/A" "docs(memory): attach"
git -C "$FM" worktree add -q -b task/b "$WORK/fr/B" task/a
git -C "$FM" worktree add -q -b task/c "$WORK/fr/C" task/a
ins "$(recf "$WORK/fr/B" "$FK")" "## Task Ground Rules" "- R5 $DOT 2026-01-10 $DOT user $DOT R5 means one thing on B"
ins "$(recf "$WORK/fr/C" "$FK")" "## Task Ground Rules" "- R5 $DOT 2026-01-11 $DOT user $DOT R5 means another on C"
commitall "$WORK/fr/B"; commitall "$WORK/fr/C"
T "$WORK/fr/A" lift R5 "not needed"
same "R1-19: an ID two copies give different texts: lift refuses (exit 3)" 3 "$RC"
CMD="$(printf '%s' "$ERR" | sed -n 's/.*bring the one you mean here with \(task merge --task [^ ]* --from <where>\).*/\1/p')"
same "...naming task merge --task <key> --from <where>" "task merge --task $FK --from <where>" "$CMD"
WH="$(printf '%s' "$ERR" | sed -n 's/.*different texts (\([^:]*\): .*/\1/p')"
same "...and the copies it means (the first)" "worktree $(gp "$WORK/fr/B")" "$WH"
T "$WORK/fr/A" merge --task "$FK" --from "$WH"
same "task merge --task <key> --from <that where>, as printed: exit 0" 0 "$RC"
has "...R5 came in" "$OUT" "came in: R5"
T "$WORK/fr/A" merge --task "$FK" --from task/c
same "...then the other copy: exit 0" 0 "$RC"
has "...its R5 renumbered" "$OUT" "R5${ARROW}R6"
T "$WORK/fr/A" lift R5 "not needed"
same "...and the lift that was refused now writes" 0 "$RC"
T "$WORK/fr/A" merge --task "$FK" --from "no such copy"
same "--from a name no copy prints: exit 3" 3 "$RC"
has "...listing the names" "$ERR" "task/b"
T "$WORK/fr/A" merge --task "$FK" --from "worktree $(gp "$WORK/fr/A")"
has "--from this checkout's own copy: nothing to merge" "$RC $OUT" "0 task merge: worktree $(gp "$WORK/fr/A") is this checkout's copy; nothing to merge"
T "$FM" merge --task "$FK" --from task/b
same "--from where this checkout has no copy: exit 3, naming attach" 3 "$RC"
has "..." "$ERR" "task attach --task $FK"

# ---------------------------------------------------------------------------------------------
echo "== t_frontmatter_differences_are_named"
# no common base (--from): a handover made on the copy ranked older is named, never dropped silently
git -C "$WORK/fr/C" checkout -q -- "$TASKS/$FK.md"
sed -i.bak 's/^owner_key: dev-one$/owner_key: dev-two/' "$(recf "$WORK/fr/C" "$FK")" && rm -f "$(recf "$WORK/fr/C" "$FK").bak"; commitall "$WORK/fr/C"
T "$WORK/fr/A" rule "a newer rule on A"
T "$WORK/fr/A" merge --task "$FK" --from task/c
has "a frontmatter value that differs without a base: the newer copy's is kept, the other named" "$OUT" "frontmatter owner_key differs: \"dev-one\" is kept (the newer copy: this checkout); the other copy had \"dev-two\""
has "...owner_key stays as the newer copy has it" "$(cat "$(recf "$WORK/fr/A" "$FK")")" "owner_key: dev-one"

# ---------------------------------------------------------------------------------------------
echo "== t_merge_per_field_representative"
mkfx "$WORK/pf" || { echo "FAIL: building a fixture"; exit 1; }
PM="$WORK/pf/main"
T "$PM" new "Per field"; PK="$(newkey)"
T "$PM" rule --by agent "R1 an agent rule"; T "$PM" decide "D1 a decision"; T "$PM" question "Q1 open?"
git -C "$PM" worktree add -q -b task/a "$WORK/pf/A" main
T "$PM" attach --worktree "$WORK/pf/A"; commitall "$WORK/pf/A" "docs(memory): attach"
git -C "$PM" worktree add -q -b task/b "$WORK/pf/B" task/a
T "$WORK/pf/B" confirm R1; T "$WORK/pf/B" home D1 AD-12; T "$WORK/pf/B" resolve Q1 "no"; commitall "$WORK/pf/B"
T "$WORK/pf/A" note "N1 on A"; commitall "$WORK/pf/A"
T "$WORK/pf/A" merge --task "$PK" --from task/b
PF="$(recf "$WORK/pf/A" "$PK")"
has "the user's over the agent's" "$(cat "$PF")" "- R1 $DOT $TODAY $DOT user $DOT R1 an agent rule"
has "the most promoted home" "$(cat "$PF")" "D1 a decision $ARROW AD-12"
same "struck when either side is" "Q1" "$(struck Q "$(cat "$PF")")"
same "one line each" "1 1 1" "$(grep -c '^- R1 ' "$PF") $(grep -c '^- D1 ' "$PF") $(grep -c 'Q1 open' "$PF")"
has "the output says what came" "$OUT" "struck there, so struck here now: Q1"

# ---------------------------------------------------------------------------------------------
echo "== t_merge_never_writes_a_hostile_line"
RLO="$(printf '\342\200\256')"
ins "$(recf "$WORK/pf/B" "$PK")" "## Task Ground Rules" "- R2 $DOT 2026-01-10 $DOT user $DOT a rule with a bidi${RLO}control"
ins "$(recf "$WORK/pf/B" "$PK")" "## Agent Notes" "- N9 $DOT 2026-01-10 $DOT agent $DOT token=ghp_abcdef123456 by hand"
commitall "$WORK/pf/B"
before="$(cat "$PF")"
T "$WORK/pf/A" merge --task "$PK" --from task/b
same "a copy holding a bidi control: exit 3" 3 "$RC"
has "...naming the copy, the entry and its line" "$ERR" "the copy on task/b holds an invisible character"
has "..." "$ERR" "in R2 (its line"
same "...nothing written" "$before" "$(cat "$PF")"
sed -i.bak "/bidi/d" "$(recf "$WORK/pf/B" "$PK")" && rm -f "$(recf "$WORK/pf/B" "$PK").bak"; commitall "$WORK/pf/B"
T "$WORK/pf/A" merge --task "$PK" --from task/b
same "a copy holding a secret shape: exit 3" 3 "$RC"
has "...named, never printed" "$ERR" "a secret (a password, token, secret or key value) in N9"
hasnt "..." "$ERR" "ghp_abcdef"
same "...nothing written" "$before" "$(cat "$PF")"

# ---------------------------------------------------------------------------------------------
echo "== t_compact_moves_struck_keeps_stubs_and_refs_resolve"
mkfx "$WORK/cp" || { echo "FAIL: building a fixture"; exit 1; }
KM="$WORK/cp/main"
T "$KM" new "Compact task"; KK="$(newkey)"
git -C "$KM" worktree add -q -b task/c "$WORK/cp/C" main
T "$KM" attach --worktree "$WORK/cp/C"; commitall "$WORK/cp/C" "docs(memory): attach"
KF="$(recf "$WORK/cp/C" "$KK")"
ins "$KF" "## Task Ground Rules" "- ~~R1 $DOT 2026-01-02 $DOT user $DOT an old rule with zebrafinch~~ $MDASH lifted 2026-01-05: long ago"
ins "$KF" "## Task Ground Rules" "- R2 $DOT 2026-01-02 $DOT user $DOT a rule in force"
ins "$KF" "## Task Decisions" "- ~~D1 $DOT 2026-01-02 $DOT user $DOT an old decision $ARROW task~~ $MDASH superseded by D2 (2026-01-06): replaced"
ins "$KF" "## Task Decisions" "- D2 $DOT 2026-01-06 $DOT user $DOT the new decision $ARROW task"
for i in 01 02 03 04 05 06 07 08 09 10 11 12; do ins "$KF" "## Sessions" "- 2026-01-$i $DOT task/c $DOT docs/second-brain/wiki/session-summaries/2026-01-$i-s.md"; done
commitall "$WORK/cp/C"
T "$WORK/cp/C" lift R2 "lifted today"
T "$WORK/cp/C" rule "R3 in force"
cp "$KF" "$WORK/cp.before"
T "$WORK/cp/C" compact "$KK"
same "compact: exit 0" 0 "$RC"
AF="$WORK/cp/C/docs/second-brain/wiki/archive/tasks/$KK-1.md"
[ -f "$AF" ] && ok "...the archive is archive/tasks/<key>-1.md in the same wiki" || bad "...the archive is archive/tasks/<key>-1.md in the same wiki"
has "...R1 moved verbatim" "$(cat "$AF")" "- ~~R1 $DOT 2026-01-02 $DOT user $DOT an old rule with zebrafinch~~ $MDASH lifted 2026-01-05: long ago"
has "...D1 too" "$(cat "$AF")" "- ~~D1 $DOT 2026-01-02 $DOT user $DOT an old decision"
same "...the two oldest Sessions lines moved, the newest 10 stay" "2 10" "$(grep -c '^- 2026-01-0[12] ' "$AF") $(sed -n '/^## Sessions/,/^## /p' "$KF" | grep -c '^- 2026-')"
has "...a stub in R1's place" "$(cat "$KF")" "- ~~R1~~ $ARROW archive/tasks/$KK-1.md"
has "...and in D1's" "$(cat "$KF")" "- ~~D1~~ $ARROW archive/tasks/$KK-1.md"
has "...R2, lifted today, stays whole (show --rules prints the last 7 days' lifts)" "$(cat "$KF")" "- ~~R2 $DOT 2026-01-02 $DOT user $DOT a rule in force~~ $MDASH lifted $TODAY: lifted today"
same "...every line of the record is in the record or the archive" "" "$(grep -vxF -f "$KF" "$WORK/cp.before" | grep -vxF -f "$AF" | grep -v '^$')"
has "...the archive is no record" "$(sed -n 2p "$AF")" "type: task-archive"
has "...the memory commit names both files" "$OUT" "-- $TASKS/$KK.md docs/second-brain/wiki/archive/tasks/$KK-1.md"
T "$WORK/cp/C" show --rules
has "show --rules: the stub counts as lifted earlier" "$OUT" "+1 lifted earlier"
T "$WORK/cp/C" rule "R4 after compaction"
same "the next ID is past the stubs" R4 "$(printf '%s' "$OUT" | sed -n 's/^\(R[0-9]*\): recorded.*/\1/p')"
T "$WORK/cp/C" lift R1 "again"
has "a lift of a stubbed ID: already struck" "$OUT" "R1: already struck"
T "$WORK/cp/C" show --task "$KK" --json
has "show --json: R1 reads as lifted (its reference resolves to the stub)" "$OUT" '"lifted": ["R1", "R2"]'
T "$WORK/cp/C" show --task "$KK" --decisions
has "show --decisions: D1 counts as superseded" "$OUT" "superseded: 1"
OUT="$("$SH" "$TOOL" -C "$WORK/cp/C" search zebrafinch 2>&1)"
hasnt "search without --deep does not read the archive" "$OUT" "archive/tasks/$KK-1.md"
OUT="$("$SH" "$TOOL" -C "$WORK/cp/C" search zebrafinch --deep 2>&1)"
has "search --deep finds the archived line (R1-18's archive/)" "$OUT" "archive/tasks/$KK-1.md"
OUT="$("$SH" "$TOOL" -C "$WORK/cp/C" catalog tasks 2>&1)"
hasnt "catalog tasks does not list the archive" "$OUT" "$KK-1"
T "$WORK/cp/C" list
hasnt "task list does not list it either" "$OUT" "$KK-1"
T "$WORK/cp/C" compact "$KK"
has "compact again: nothing to move" "$RC $OUT" "0 task compact: nothing to move"
T "$WORK/cp/C" rule "an old rule with zebrafinch"
same "restating a rule compacted into the archive: still struck, refused (exit 3)" 3 "$RC"
has "...R1-19's refusal, from the archive" "$ERR" "R1 holds this text and is struck (lifted)"
commitall "$WORK/cp/C" "docs(memory): compact"

# ---------------------------------------------------------------------------------------------
echo "== t_stub_never_resurrects_and_needs_its_archive"
# a branch cut before the compaction still holds R1 and D1 in full (D1 in force there)
git -C "$KM" worktree add -q -b task/old "$WORK/cp/O" "task/c~1"
OF="$(recf "$WORK/cp/O" "$KK")"
sed -i.bak "s/^- ~~D1 $DOT 2026-01-02 $DOT user $DOT an old decision $ARROW task~~ .*/- D1 $DOT 2026-01-02 $DOT user $DOT an old decision $ARROW task/" "$OF" && rm -f "$OF.bak"
commitall "$WORK/cp/O"
T "$WORK/cp/C" merge --task "$KK" --from task/old
same "merging a copy that holds the compacted entries in full: exit 0" 0 "$RC"
same "...one R1 line: the stub (no resurrection, no duplicate)" "1|- ~~R1~~ $ARROW archive/tasks/$KK-1.md" "$(grep -c '^- \(~~\)\{0,1\}R1[ ~]' "$KF")|$(grep '^- \(~~\)\{0,1\}R1[ ~]' "$KF")"
same "...one D1 line: the stub, though D1 is in force there" "1" "$(grep -c '^- \(~~\)\{0,1\}D1[ ~]' "$KF")"
T "$WORK/cp/O" merge --task "$KK" --from task/c
same "the other way: the old copy takes the stubs" "- ~~R1~~ $ARROW archive/tasks/$KK-1.md|1" "$(grep '^- \(~~\)\{0,1\}R1[ ~]' "$OF")|$(grep -c '^- \(~~\)\{0,1\}D1[ ~]' "$OF")"
# the archive is not readable here: a stub whose identity cannot be told, against a full R1
git -C "$WORK/cp/O" checkout -q -- "$TASKS/$KK.md"
git -C "$WORK/cp/C" checkout -q -- "$TASKS/$KK.md"
mv "$AF" "$WORK/cp.arch"
before="$(cat "$KF")"
T "$WORK/cp/C" merge --task "$KK" --from task/old
same "without the archive, a full R1 on the other side: exit 3" 3 "$RC"
has "...it says why and how to bring the archive back" "$ERR" "its archive is not readable here"
same "...nothing written" "$before" "$(cat "$KF")"
mv "$WORK/cp.arch" "$AF"
# another text under R1 on the old branch: another entry, so it is renumbered and the stub keeps R1
sed -i.bak "s/^- ~~R1 $DOT 2026-01-02 $DOT user $DOT an old rule with zebrafinch~~ .*/- R1 $DOT 2026-01-02 $DOT user $DOT another text under R1/" "$OF" && rm -f "$OF.bak"; commitall "$WORK/cp/O"
T "$WORK/cp/C" merge --task "$KK" --from task/old
same "another text under a stubbed ID: exit 0" 0 "$RC"
has "...it is renumbered" "$OUT" "R1${ARROW}R"
same "...the stub keeps R1" "- ~~R1~~ $ARROW archive/tasks/$KK-1.md" "$(grep '^- \(~~\)\{0,1\}R1[ ~]' "$KF")"

# ---------------------------------------------------------------------------------------------
echo "== t_repair_dedupes_one_copy"
mkfx "$WORK/dd" || { echo "FAIL: building a fixture"; exit 1; }
XM="$WORK/dd/main"
T "$XM" new "Dedupe"; XK="$(newkey)"
T "$XM" rule --by agent "R1 twice"; T "$XM" decide "D1 one text"
XF="$(recf "$XM" "$XK")"
ins "$XF" "## Task Ground Rules" "- ~~R1 $DOT $TODAY $DOT user $DOT R1 twice~~ $MDASH lifted $TODAY: by hand"
ins "$XF" "## Task Decisions" "- D1 $DOT $TODAY $DOT user $DOT D1 another text $ARROW task"
T "$XM" show --rules
has "R1 twice: the task-dup notice names the repair" "$ERR" "Run: task merge --repair $XK"
T "$XM" merge --repair "$XK"
same "--repair with no lossy merge: dedupes in place, exit 0" 0 "$RC"
same "...one R1, struck and the user's" "1|R1" "$(grep -c '^- \(~~\)\{0,1\}R1 ' "$XF")|$(struck R "$(cat "$XF")")"
has "..." "$(cat "$XF")" "- ~~R1 $DOT $TODAY $DOT user $DOT R1 twice~~"
same "...the two D1s: one kept, the other renumbered" "D1 D2" "$(inforce D "$(cat "$XF")")"
T "$XM" show --rules
hasnt "...no task-dup notice any more" "$ERR" "task-dup"
hasnt "..." "$ERR" "more than once"
T "$XM" merge --repair "$XK"
has "a second --repair: nothing to repair" "$OUT" "nothing to repair"

# ---------------------------------------------------------------------------------------------
echo "== t_renumbered_entry_readers"
D2L="$(grep '^- D2 ' "$XF")"
has "the renumbered decision ends its text with the suffix, after its home" "$D2L" "D1 another text $ARROW task (renumbered from D1 on $TODAY)"
T "$XM" home D2 AD-30
has "task home on it: the new home goes before the suffix" "$(grep '^- D2 ' "$XF")" "D1 another text $ARROW AD-30 (renumbered from D1 on $TODAY)"
T "$XM" decide "D1 another text"
has "a restatement of its text: already recorded (the suffix is no part of the text)" "$OUT" "D2: already recorded"
T "$XM" new "Follow-up" --from "$XK"
FUK="$(newkey)"
has "new --from: carried without the suffix" "$(cat "$(recf "$XM" "$FUK")")" "D1 another text (from $XK D2) $ARROW AD-30"
hasnt "..." "$(cat "$(recf "$XM" "$FUK")")" "renumbered from"

# ---------------------------------------------------------------------------------------------
echo "== t_resolve_refuses_hand_edits"
mkfx "$WORK/he" || { echo "FAIL: building a fixture"; exit 1; }
HM="$WORK/he/main"
T "$HM" new "Hand edits"; HK="$(newkey)"
git -C "$HM" worktree add -q -b task/a "$WORK/he/A" main
T "$HM" attach --worktree "$WORK/he/A"; commitall "$WORK/he/A" "docs(memory): attach"
git -C "$HM" merge -q --no-ff -m "attach" task/a
git -C "$HM" worktree add -q -b task/b "$WORK/he/B" main
T "$WORK/he/B" attach --task "$HK"; commitall "$WORK/he/B" "docs(memory): attach"
T "$WORK/he/A" rule "R1 on A"; commitall "$WORK/he/A"; T "$WORK/he/B" rule "R2 on B"; commitall "$WORK/he/B"
git -C "$HM" merge -q --no-ff -m "A" task/a > /dev/null 2>&1; git -C "$HM" merge -q --no-ff -m "B" task/b > /dev/null 2>&1
HF="$(recf "$HM" "$HK")"
printf '%s\n' "- a line typed by hand during the conflict" >> "$HF"
cp "$HF" "$WORK/he.before"
T "$HM" merge --resolve
same "a conflicted record with a line in neither side: exit 3" 3 "$RC"
has "...naming it" "$ERR" "holds a line that is in neither side"
same "...the file untouched, still unmerged" "same|U" "$(cmp -s "$HF" "$WORK/he.before" && echo same)|$(git -C "$HM" status --porcelain -- "$TASKS" | cut -c2)"
git -C "$HM" merge --abort

# ---------------------------------------------------------------------------------------------
echo "== t_verify_merge_reports_duplicates"
git -C "$HM" merge -q --no-ff -m "A" task/a > /dev/null 2>&1; git -C "$HM" merge -q --no-ff -m "B" task/b > /dev/null 2>&1
# a host UI that kept both sides: two R1 lines with different texts
{ git -C "$HM" show "task/a:$TASKS/$HK.md"; } > "$HF"
ins "$HF" "## Task Ground Rules" "- R1 $DOT $TODAY $DOT user $DOT R1 typed again"
git -C "$HM" add -A && git -C "$HM" commit -qm "B (accept both)" > /dev/null 2>&1
T "$HM" verify-merge HEAD
has "verify-merge: an ID twice that no parent had twice" "$OUT" "record $HK holds R1 more than once after $(git -C "$HM" rev-parse --short HEAD)"
has "...and the loss of R2" "$OUT" "record $HK lost R2 in"
T "$HM" merge --repair "$HK"
same "--repair: R2 back, R1 once, the other text renumbered" "R1 R2 R3" "$(inforce R "$(cat "$HF")")"

# ---------------------------------------------------------------------------------------------
echo "== t_verify_merge_stays_cheap"
mkfx "$WORK/vc" || { echo "FAIL: building a fixture"; exit 1; }
VM="$WORK/vc/main"
T "$VM" new "Many merges"; VK="$(newkey)"
git -C "$VM" add -A && git -C "$VM" commit -qm "docs(memory): record" > /dev/null
START="$(git -C "$VM" rev-parse HEAD)"
i=1
while [ $i -le 50 ]; do
  git -C "$VM" checkout -q -b "m$i" "$START~0" 2>/dev/null || git -C "$VM" checkout -q -b "m$i"
  printf -- '- R%s %s 2026-03-01 %s user %s rule %s\n' "$((i + 100))" "$DOT" "$DOT" "$DOT" "$i" > "$WORK/vc.l"
  ins "$(recf "$VM" "$VK")" "## Task Ground Rules" "$(cat "$WORK/vc.l")"
  git -C "$VM" commit -qam "m$i"
  git -C "$VM" checkout -q main
  git -C "$VM" merge -q --no-ff -m "merge m$i" "m$i" > /dev/null 2>&1 || { git -C "$VM" checkout -q --theirs -- "$TASKS" 2>/dev/null; git -C "$VM" add -A; git -C "$VM" commit -qm "merge m$i" > /dev/null; }
  START="$(git -C "$VM" rev-parse HEAD)"
  i=$((i + 1))
done
same "the fixture: 50 merges touching the record" 50 "$(git -C "$VM" log --merges --full-history --oneline -- "$TASKS" | wc -l | tr -d ' ')"
mkdir -p "$WORK/gitcount"
printf '#!/bin/sh\necho x >> "%s"\nexec %s "$@"\n' "$WORK/gitcount/n" "$(command -v git)" > "$WORK/gitcount/git"; chmod +x "$WORK/gitcount/git"
t0="$(ms)"; OUT="$(PATH="$WORK/gitcount:$PATH" "$SH" "$TOOL" -C "$VM" task verify-merge "$(git -C "$VM" rev-list --max-parents=0 HEAD)..HEAD" 2> "$WORK/run.err")"; RC=$?; t1="$(ms)"
ERR="$(cat "$WORK/run.err")"
has "verify-merge over the 50 merges: every one checked" "$ERR" "50 merge(s) touching task records checked"
n="$(wc -l < "$WORK/gitcount/n" | tr -d ' ')"
if [ "$n" -le 8 ]; then ok "...git ran $n times (one log, one diff-tree, one cat-file and the setup's few), not per merge"
else bad "...git ran $n times for 50 merges"; fi
echo "  time  verify-merge over 50 merges: $((t1 - t0)) ms"
if [ $((t1 - t0)) -le 10000 ]; then ok "...within 10 s ($((t1 - t0)) ms)"; else bad "...within 10 s ($((t1 - t0)) ms)"; fi

# ---------------------------------------------------------------------------------------------
echo "== t_merge_large_record_timed"
mkfx "$WORK/lr" || { echo "FAIL: building a fixture"; exit 1; }
LRM="$WORK/lr/main"
T "$LRM" new "Large record"; LRK="$(newkey)"
git -C "$LRM" worktree add -q -b task/a "$WORK/lr/A" main
T "$LRM" attach --worktree "$WORK/lr/A"; commitall "$WORK/lr/A" "docs(memory): attach"
git -C "$LRM" worktree add -q -b task/b "$WORK/lr/B" task/a
LFA="$(recf "$WORK/lr/A" "$LRK")"; LFB="$(recf "$WORK/lr/B" "$LRK")"
for side in A B; do
  f="$(recf "$WORK/lr/$side" "$LRK")"
  LC_ALL=C awk -v s="$side" -v d="$DOT" -v a="$ARROW" '{ print }
    /^## Task Ground Rules$/ { for (i = 1; i <= 45; i++) printf "- R%d %s 2026-01-%02d %s user %s %s rule number %d, a constraint with a reason that takes some room\n", (s == "A" ? i : i + 45), d, (i % 28) + 1, d, d, s, i }
    /^## Task Decisions$/ { for (i = 1; i <= 15; i++) printf "- D%d %s 2026-01-%02d %s user %s %s decision %d with its rationale %s task\n", (s == "A" ? i : i + 15), d, (i % 28) + 1, d, d, s, i, a }' "$f" > "$WORK/lr.x" && cp "$WORK/lr.x" "$f"
  commitall "$WORK/lr/$side"
done
echo "  note  record sizes: A $(wc -c < "$LFA" | tr -d ' ') B, B $(wc -c < "$LFB" | tr -d ' ') B"
t0="$(ms)"; T "$WORK/lr/A" merge --task "$LRK" --from task/b; t1="$(ms)"
same "task merge on two records of about 6 KB each: exit 0" 0 "$RC"
same "...every entry of both" "90 30" "$(grep -c '^- R' "$LFA") $(grep -c '^- D' "$LFA")"
echo "  time  task merge --from (two ~6 KB records, 120 entries; the merged record $(wc -c < "$LFA" | tr -d ' ') B, near the 12,000 B budget): $((t1 - t0)) ms"
if [ $((t1 - t0)) -le 5000 ]; then ok "...within 5 s ($((t1 - t0)) ms)"; else bad "...within 5 s ($((t1 - t0)) ms)"; fi

# ---------------------------------------------------------------------------------------------
echo "== t_usage_errors"
T "$RM" merge
same "task merge alone: exit 2" 2 "$RC"
T "$RM" merge --from task/a
same "--from without --task: exit 2" 2 "$RC"
T "$RM" merge --task "$RK" --from task/a --resolve
same "--from and --resolve: exit 2" 2 "$RC"
T "$RM" verify-merge
same "verify-merge without a revision: exit 2" 2 "$RC"
T "$RM" verify-merge --all
same "verify-merge with an option: exit 2" 2 "$RC"
T "$RM" verify-merge no-such-rev
same "verify-merge on a revision git does not know: exit 1" 1 "$RC"
T "$RM" compact
same "compact without a key: exit 2" 2 "$RC"
T "$RM" compact not-a-key
same "compact with a malformed key: exit 2" 2 "$RC"
T "$RM" merge --repair ../x
same "--repair with a malformed key: exit 2" 2 "$RC"
T "$RM" merge -C x
same "-C after task: exit 2" 2 "$RC"

echo ""
echo "test_wiki_task_merge.sh: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
