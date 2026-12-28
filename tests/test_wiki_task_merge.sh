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
#   t_verify_merge_finds_a_loss_after_the_other_side_moved_on   [R1-21 review: A1]
#   t_merge_large_record_timed, t_usage_errors
# and the review's fix round 1 (D1-D10), each reviewer repro as a case:
#   t_identity_joins_across_ids, t_two_strike_texts_both_kept, t_postcheck_exact,
#   t_merge_is_canonical_on_rank_ties (a tie fuzz; a record R1-19 wrote is a fixed point),
#   t_frontmatter_rules, t_text_rules_for_incoming_lines,
#   t_conflicted_records_refuse_writes_and_resolve_checks_first (and a third side, and a rebase),
#   t_two_compactions_merge_into_one_stub (both merge orders, --resolve and --from),
#   t_from_brings_the_archive_its_stub_names, t_sessions_held_in_an_archive_stay_there,
#   t_compact_exit_trap_keeps_an_archive_the_record_names, t_verify_merge_by_identity_and_repaired,
#   t_repair_joins_every_lossy_merge, t_r1_19_readers_name_the_id_and_the_compaction
# and fix round 2 (F1, F2, N1-N6): t_reinstatement_survives_every_merge (--from both ways, in
#   memory, a clean git merge with verify-merge and --repair, --resolve),
#   t_home_set_back_against_the_base, t_resolve_takes_only_new_entries_written_by_hand,
#   t_archive_brings_only_the_entries_its_stubs_name, t_repair_keeps_what_was_set_after_the_lossy_merge,
#   t_verify_merge_reads_an_unchanged_archive, t_one_identity_under_two_ids_folds_with_a_close_out_line
# and fix round 3: hand lines with a backlink or under a retired ID refused (I3); the home line
#   names the side (M1); a move back a host UI dropped is reported and restored, one line (M2, M4);
#   the timed checks take the best of 3 runs (T)
# and fix round 5: t_resolve_add_add_key_taken_meanwhile_writes_nothing (every key --resolve writes,
#   an add/add's new key too, is locked in key order before its first write)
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
same "merge(a, b) == merge(b, a), byte for byte (the stamps of the Close-out lines aside)" "$(sed -E 's/^- [0-9T:Z-]* (.*) (renumbered|also struck) /- <now> \1 \2 /' "$WORK/di.ab")" "$(sed -E 's/^- [0-9T:Z-]* (.*) (renumbered|also struck) /- <now> \1 \2 /' "$WORK/di.ba")"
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
has "...it names the merge whose loss it joined back" "$OUT" "joined the parents' copies of $(git -C "$SM" rev-parse --short HEAD) (newest first"
has "...and prints the memory commit" "$OUT" "commit -m 'docs(memory): repair $SK'"
same "...the working tree only: nothing staged or committed" " M $TASKS/$SK.md" "$(git -C "$SM" status --porcelain -- "$TASKS")"
T "$SM" merge --repair "$SK"
has "...a second --repair: nothing to repair (the loss is held: verify-merge marks it repaired)" "$OUT" "that $TASKS/$SK.md lacks, and it holds no ID twice; nothing to repair"
git -C "$SM" commit -qam "docs(memory): repair $SK"

# ---------------------------------------------------------------------------------------------
echo "== t_resolve_cut_short_loses_nothing"
# three records in conflict, two archives' stubs aside, and one key two developers took for two tasks
mkcut() {  # <dir>: MD, its main, in the middle of the merge
  mkfx "$1" || return 1
  MD="$1/main"; mkdir -p "$MD/$TASKS" "$MD/docs/second-brain/wiki/archive/tasks"; local x s
  for x in a b c; do { REC_HEAD 2026-01-01T00:00:00Z | sed "s/2026-01-01-mem/2026-01-01-$x/"; printf '## Task Ground Rules\n- R1 %s 2026-01-02 %s user %s base\n\n## Task Decisions\n\n## Close-out\n' "$DOT" "$DOT" "$DOT"; } > "$(recf "$MD" "2026-01-01-$x")"; done
  commitall "$MD" r; git -C "$MD" checkout -q -b side
  for s in side main; do git -C "$MD" checkout -q "$s"
    for x in a b c; do ins "$(recf "$MD" "2026-01-01-$x")" "## Task Ground Rules" "- R2 $DOT 2026-01-03 $DOT user $DOT $x of $s"; done
    mkdir -p "$MD/$TASKS"; { REC_HEAD "2026-01-0$( [ "$s" = side ] && echo 4 || echo 5)T00:00:00Z" | sed "s/2026-01-01-mem/2026-01-01-z/; s/dev-one/dev-$s/"; printf '## Task Ground Rules\n- R1 %s 2026-01-02 %s user %s z of %s\n\n## Task Decisions\n\n## Close-out\n' "$DOT" "$DOT" "$DOT" "$s"; } > "$(recf "$MD" 2026-01-01-z)"
    commitall "$MD" "$s"; done
  git -C "$MD" merge -q side > /dev/null 2>&1
  git -C "$MD" diff --name-only --diff-filter=U | wc -l | tr -d ' ' > "$1/n"
}
unmerged() { git -C "$MD" diff --name-only --diff-filter=U | wc -l | tr -d ' '; }
rules() {  # which of the eight rules the commit <rev> does not hold in force
  local x s all miss=""
  all="$(git -C "$MD" grep -h -E "^- R[0-9]+ " "$1" -- "$TASKS")"
  for x in a b c z; do for s in side main; do case "$all" in *" $x of $s"*) ;; *) miss="$miss [$x of $s]" ;; esac; done; done
  case "$(git -C "$MD" grep -l -E '^(<<<<<<<|>>>>>>>)' "$1" -- "$TASKS")" in "") ;; *) miss="$miss [conflict markers]" ;; esac
  printf '%s' "$miss"
}
# git, but the <n>th call that writes the index (add, update-index) fails, as an index.lock makes it
GITX="$(command -v git)"; mkdir -p "$WORK/nth"
printf '#!/bin/bash\nfor a in "$@"; do case "$a" in add|update-index) n=$(( $(cat "$NTH_AT" 2>/dev/null || echo 0) + 1 )); echo "$n" > "$NTH_AT"; [ "$n" != "$NTH" ] || { echo "fatal: Unable to create index.lock: File exists." >&2; exit 128; } ;; esac; done\nexec "%s" "$@"\n' "$GITX" > "$WORK/nth/git"; chmod +x "$WORK/nth/git"
for n in 1 2 3 4 5; do
  mkcut "$WORK/cut$n" || { echo "FAIL: building a fixture"; exit 1; }
  [ "$n" != 1 ] || same "four records in conflict, one of them two tasks" 4 "$(cat "$WORK/cut1/n")"
  before="$(cat "$MD/$TASKS"/*.md | git hash-object --stdin)"
  OUT="$(NTH=$n NTH_AT="$WORK/cut$n/at" PATH="$WORK/nth:$PATH" "$SH" "$TOOL" -C "$MD" task merge --resolve 2> "$WORK/run.err")"; RC=$?; ERR="$(cat "$WORK/run.err")"
  if [ "$RC" -ne 0 ]; then
    same "index write $n fails: nothing staged, no file changed" "4|$before" "$(unmerged)|$(cat "$MD/$TASKS"/*.md | git hash-object --stdin)"
    has "...said, with what to do" "$ERR" "nothing was staged or written"; has "..." "$ERR" "then run task merge --resolve again"
    T "$MD" merge --resolve; same "...run again: exit 0" "0" "$RC"
  else ok "index write $n: not one the result needs"; fi
  same "...no conflict left, the files as staged, nothing untracked" "0|" "$(unmerged)|$(git -C "$MD" status --porcelain | grep -v '^[AM]  ')"
  git -C "$MD" -c core.editor=true merge --continue > /dev/null 2>&1; same "...git merge --continue: every rule of both sides is in the commit" "0|" "$?|$(rules HEAD)"
done
same "the first index write is the one that counts" "1" "$(cat "$WORK/cut1/at")"
mkcut "$WORK/lock" || { echo "FAIL: building a fixture"; exit 1; }
: > "$MD/.git/index.lock"; T "$MD" merge --resolve; same "a real index.lock: exit 1, all four still in conflict" "1|4" "$RC|$(unmerged)"
rm -f "$MD/.git/index.lock"; T "$MD" merge --resolve; same "...gone: exit 0" 0 "$RC"; git -C "$MD" commit -qm m; same "...every rule in the commit" "" "$(rules HEAD)"
# killed after the index, before a file (no trap ran): the entry is merged, its file still holds the conflict
mkcut "$WORK/kill" || { echo "FAIL: building a fixture"; exit 1; }
KF="$(recf "$MD" 2026-01-01-b)"; cp "$KF" "$WORK/kill.was"; T "$MD" merge --resolve; cp "$KF" "$WORK/kill.now"; cp "$WORK/kill.was" "$KF"
T "$MD" merge --resolve; same "killed after the index: --resolve says so, exit 3" 3 "$RC"; has "...not to add the file" "$ERR" "do not git add them"; hasnt "...only that file is named" "$ERR" "2026-01-01-a.md"
KC="$(printf '%s\n' "$ERR" | sed -n 's/^ *\(git -C .* checkout -- .*\)$/\1/p')"
T "$MD" rule --task 2026-01-01-b "a new rule"; same "...a write refuses, exit 3" 3 "$RC"; has "...with the same command" "$ERR" "${KC:-no command}"
T "$MD" merge --resolve --task 2026-01-01-a; same "...another task's record is not held back" 0 "$RC"
bash -c "$KC" > /dev/null 2>&1; if [ "$(tr -d '\r' < "$KF")" = "$(tr -d '\r' < "$WORK/kill.now")" ]; then ok "...the command puts the merged text there"; else bad "...the command puts the merged text there"; fi
# a file that cannot be written after the index: mv fails for the record b and for theirs of z
mkdir -p "$WORK/mvfail"; printf '#!/bin/sh\nfor a; do :; done\ncase "$a" in *-b.md|*-z-*.md) exit 1 ;; esac\nexec "%s" "$@"\n' "$(command -v mv)" > "$WORK/mvfail/mv"; chmod +x "$WORK/mvfail/mv"
mkcut "$WORK/wr" || { echo "FAIL: building a fixture"; exit 1; }
OUT="$(PATH="$WORK/mvfail:$PATH" "$SH" "$TOOL" -C "$MD" task merge --resolve 2> "$WORK/run.err")"; RC=$?; ERR="$(cat "$WORK/run.err")"
same "a write that fails after the index: exit 1, nothing in conflict" "1|0" "$RC|$(unmerged)"
has "...what is safe is said" "$ERR" "Nothing is lost: the merged text of every record is staged"; hasnt "...a file that was written is not named" "$ERR" "2026-01-01-a.md"
git -C "$MD" commit -qm m; same "...a commit now holds every rule of both sides" "" "$(rules HEAD)"
printf '%s\n' "$ERR" | sed -n 's/^sumela-wiki:   \(git -C .*\)/\1/p' > "$WORK/cmds"; same "...the files left are named, b, c and both of z" 4 "$(wc -l < "$WORK/cmds" | tr -d ' ')"
bash "$WORK/cmds" > /dev/null 2>&1; same "...and each command, run as printed, puts its file right" "" "$(git -C "$MD" status --porcelain)"
if [ -w / ] || [ "$ON_WINDOWS" = true ]; then skip "a read-only record (this user can write it)"
else
  mkcut "$WORK/ro" || { echo "FAIL: building a fixture"; exit 1; }
  chmod 444 "$(recf "$MD" 2026-01-01-c)"; T "$MD" merge --resolve; same "a read-only record: exit 3 before anything changes" "3|4" "$RC|$(unmerged)"; chmod 644 "$(recf "$MD" 2026-01-01-c)"
fi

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

echo "== t_resolve_add_add_key_taken_meanwhile_writes_nothing [round 5]"
# another write takes theirs' new key between --resolve's checks and its writes: --resolve has
# chosen it, waits for its lock (taken in key order, after ours), finds it taken under that lock
# and exits 3 with nothing written; run again, it chooses another key
mkfx "$WORK/ar" || { echo "FAIL: building a fixture"; exit 1; }
RM="$WORK/ar/main"
git -C "$RM" worktree add -q -b task/one "$WORK/ar/O" main
git -C "$RM" worktree add -q -b task/two "$WORK/ar/W" main
mkdir -p "$WORK/ar/O/$TASKS" "$WORK/ar/W/$TASKS"
for x in O W; do
  { printf -- '---\ntype: task\ntask: 2026-02-01-same-key\ntitle: Same key\nowner: Dev %s\nowner_key: dev-%s\nstatus: active\ncreated: 2026-02-01T0%s:00:00Z\nspec: -\nplan: -\n---\n\n# Task %s Same key\n\n## Task Ground Rules\n- R1 %s 2026-02-01 %s user %s rule of %s\n\n## Task Decisions\n\n## Open Questions\n\n## Agent Notes\n\n## Continue Point\n\n## Sessions\n\n## Close-out\n' "$x" "$( [ $x = O ] && echo one || echo two)" "$( [ $x = O ] && echo 1 || echo 2)" "$MDASH" "$DOT" "$DOT" "$DOT" "$x"; } > "$WORK/ar/$x/$TASKS/2026-02-01-same-key.md"
  commitall "$WORK/ar/$x" "docs(memory): new"
done
git -C "$RM" merge -q --no-ff -m "Merge one" task/one > /dev/null 2>&1
git -C "$RM" merge -q --no-ff -m "Merge two" task/two > /dev/null 2>&1
RNK=2026-02-01-same-key-dev-two
RLOCKS="$(git -C "$RM" rev-parse --path-format=absolute --git-common-dir)/sumela-locks"
RBEFORE="$(cat "$(recf "$RM" 2026-02-01-same-key)")"
taker() {  # holds the new key's lock until --resolve holds ours, then writes that key's record
  local n=0
  _wt_lock "$RNK" || exit 1
  : > "$WORK/ar.ready"
  while [ ! -d "$RLOCKS/2026-02-01-same-key.lock" ] && [ $n -lt 200 ]; do sleep 0.1; n=$((n + 1)); done
  printf -- '---\ntype: task\ntask: %s\ntitle: Taken meanwhile\nowner: Dev three\nowner_key: dev-three\nstatus: active\ncreated: 2026-02-03T00:00:00Z\nspec: -\nplan: -\n---\n\n# Task %s Taken meanwhile\n\n## Task Ground Rules\n\n## Close-out\n' "$RNK" "$MDASH" > "$WIKI_DIR/_tasks/$RNK.md"
  _wt_unlock
}
rm -f "$WORK/ar.ready"
lib "$RM" taker > "$WORK/ar.taker" 2>&1 &
RTP=$!
n=0; while [ ! -e "$WORK/ar.ready" ] && [ $n -lt 100 ]; do sleep 0.1; n=$((n + 1)); done
T "$RM" merge --resolve
wait "$RTP"
same "theirs' new key taken between the checks and the writes: exit 3" 3 "$RC"
has "...the message names the key and says nothing was written" "$ERR" "$RNK, the key chosen for the other task in $TASKS/2026-02-01-same-key.md (theirs: its created differs), was taken by another write while --resolve ran; nothing was written. Run it again"
same "...ours was not written: the conflicted file is as it was" "$RBEFORE" "$(cat "$(recf "$RM" 2026-02-01-same-key)")"
same "...nothing staged: the record is still unmerged in git's index" 2 "$(git -C "$RM" ls-files -u -- "$TASKS/2026-02-01-same-key.md" | wc -l | tr -d ' ')"
has "...the key holds the other write's record, untouched" "$(cat "$(recf "$RM" "$RNK")")" "title: Taken meanwhile"
same "...no other key written" "" "$(ls "$RM/$TASKS" | grep -v -e '^2026-02-01-same-key\.md$' -e "^$RNK\\.md\$")"
same "...every lock let go" "" "$(ls -A "$RLOCKS" 2>/dev/null)"
T "$RM" merge --resolve
same "run again: exit 0" 0 "$RC"
has "...theirs takes the next free key" "$OUT" "theirs is $TASKS/2026-02-01-same-key-2.md (task: 2026-02-01-same-key-2); both staged"
has "...ours stays" "$(cat "$(recf "$RM" 2026-02-01-same-key)")" "rule of O"
has "...theirs, whole" "$(cat "$(recf "$RM" 2026-02-01-same-key-2)")" "rule of W"
same "...the other write's record untouched" "Taken meanwhile" "$(sed -n 's/^title: //p' "$(recf "$RM" "$RNK")")"
same "...every lock let go" "" "$(ls -A "$RLOCKS" 2>/dev/null)"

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
WH="$(printf '%s' "$ERR" | sed -n 's/.*different texts (\([a-z]* .\{2\}[^:]*\): .*/\1/p')"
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
# --from merges against the merge base's copy [F2]: a handover made on the copy ranked older wins,
# since only that side changed it; named either way
git -C "$WORK/fr/C" checkout -q -- "$TASKS/$FK.md"
sed -i.bak 's/^owner_key: dev-one$/owner_key: dev-two/' "$(recf "$WORK/fr/C" "$FK")" && rm -f "$(recf "$WORK/fr/C" "$FK").bak"; commitall "$WORK/fr/C"
T "$WORK/fr/A" rule "a newer rule on A"
T "$WORK/fr/A" merge --task "$FK" --from task/c
has "a frontmatter value only the other side changed since the merge base: taken, named" "$OUT" "frontmatter owner_key: took \"dev-two\", changed on that side since the common base; this checkout had \"dev-one\""
has "...owner_key as the side that changed it has it" "$(cat "$(recf "$WORK/fr/A" "$FK")")" "owner_key: dev-two"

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
has "..." "$ERR" "in entry R2 (its line"
same "...nothing written" "$before" "$(cat "$PF")"
sed -i.bak "/bidi/d" "$(recf "$WORK/pf/B" "$PK")" && rm -f "$(recf "$WORK/pf/B" "$PK").bak"; commitall "$WORK/pf/B"
T "$WORK/pf/A" merge --task "$PK" --from task/b
same "a copy holding a secret shape: exit 3" 3 "$RC"
has "...named, never printed" "$ERR" "a secret (a password, token, secret or key value) in entry N9"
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
ins "$XF" "## Task Decisions" "- D1 $DOT $TODAY $DOT user $DOT D1 the other text $ARROW task"
T "$XM" show --rules
has "R1 twice: the task-dup notice names the repair" "$ERR" "Run: task merge --repair $XK"
T "$XM" merge --repair "$XK"
same "--repair with no lossy merge: dedupes in place, exit 0" 0 "$RC"
same "...one R1, struck and the user's" "1|R1" "$(grep -c '^- \(~~\)\{0,1\}R1 ' "$XF")|$(struck R "$(cat "$XF")")"
has "..." "$(cat "$XF")" "- ~~R1 $DOT $TODAY $DOT user $DOT R1 twice~~"
# two entries want D1: the earliest entry date keeps it, then the smaller identity [contested ID]
same "...the two D1s: one kept, the other renumbered" "D1 D2" "$(inforce D "$(cat "$XF")")"
T "$XM" show --rules
hasnt "...no task-dup notice any more" "$ERR" "task-dup"
hasnt "..." "$ERR" "more than once"
T "$XM" merge --repair "$XK"
has "a second --repair: nothing to repair" "$OUT" "nothing to repair"

# ---------------------------------------------------------------------------------------------
echo "== t_renumbered_entry_readers"
D2L="$(grep '^- D2 ' "$XF")"
has "the renumbered decision ends its text with the suffix, after its home" "$D2L" "D1 the other text $ARROW task (renumbered from D1 on $TODAY)"
T "$XM" home D2 AD-30
has "task home on it: the new home goes before the suffix" "$(grep '^- D2 ' "$XF")" "D1 the other text $ARROW AD-30 (renumbered from D1 on $TODAY)"
T "$XM" decide "D1 the other text"
has "a restatement of its text: already recorded (the suffix is no part of the text)" "$OUT" "D2: already recorded"
T "$XM" new "Follow-up" --from "$XK"
FUK="$(newkey)"
has "new --from: carried without the suffix" "$(cat "$(recf "$XM" "$FUK")")" "D1 the other text (from $XK D2) $ARROW AD-30"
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
has "...naming it" "$ERR" "holds a line written by hand (its line"
has "...and why" "$ERR" "is not an entry line (in the section ## Close-out)"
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
ERR="$(cat "$WORK/run.err")"; best=$((t1 - t0)); runs="$best"
for k in 2 3; do t0="$(ms)"; "$SH" "$TOOL" -C "$VM" task verify-merge "$(git -C "$VM" rev-list --max-parents=0 HEAD)..HEAD" > /dev/null 2>&1; t1="$(ms)"; runs="$runs, $((t1 - t0))"; [ $((t1 - t0)) -lt "$best" ] && best=$((t1 - t0)); done
has "verify-merge over the 50 merges: every one checked" "$ERR" "50 merge(s) touching task records checked"
n="$(wc -l < "$WORK/gitcount/n" | tr -d ' ')"
if [ "$n" -le 8 ]; then ok "...git ran $n times (one log, one diff-tree, one cat-file and the setup's few), not per merge"
else bad "...git ran $n times for 50 merges"; fi
echo "  time  verify-merge over 50 merges: best of 3 $best ms ($runs)"
if [ "$best" -le 10000 ]; then ok "...within 10 s, best of 3 ($best ms)"; else bad "...within 10 s, best of 3 ($best ms; $runs)"; fi

# ---------------------------------------------------------------------------------------------
echo "== t_verify_merge_finds_a_loss_after_the_other_side_moved_on"
# a branch merges main and keeps its own copy (ours), or takes main's (theirs): the merge equals one
# of its parents. Asked for a range and a path at once, git stops listing it once main has moved on
mkfx "$WORK/mo" || { echo "FAIL: building the fixture"; exit 1; }
MOM="$WORK/mo/main"
T "$MOM" new "Moved on"; MOK="$(newkey)"; MOF="$(recf "$MOM" "$MOK")"; commitall "$MOM"
for side in ours theirs; do
  git -C "$MOM" checkout -q main; git -C "$MOM" checkout -q -b "feat-$side"
  ins "$MOF" "## Task Ground Rules" "- R3 $DOT 2026-01-11 $DOT user $DOT from the branch ($side)"; commitall "$MOM"
  git -C "$MOM" checkout -q main; if [ "$side" = ours ]; then ins "$MOF" "## Task Ground Rules" "- R2 $DOT 2026-01-10 $DOT user $DOT from main"; else echo m > "$MOM/main.txt"; fi; commitall "$MOM"
  git -C "$MOM" checkout -q "feat-$side"
  git -C "$MOM" merge -q --no-ff --no-commit main > /dev/null 2>&1; git -C "$MOM" checkout -q "$( [ "$side" = ours ] && echo HEAD || echo main)" -- "$TASKS/$MOK.md"
  git -C "$MOM" add -A; git -C "$MOM" commit -qm "Merge main ($side)" > /dev/null; MOH="$(git -C "$MOM" rev-parse --short HEAD)"
  if [ "$side" = ours ]; then want="record $MOK lost R2 in $MOH"; else want="record $MOK lost R3 in $MOH"; fi
  T "$MOM" verify-merge main..HEAD
  same "$side: main at the merged commit: the loss is found" "$want" "$OUT"
  git -C "$MOM" checkout -q main; echo "$side" > "$MOM/outside.txt"; commitall "$MOM" "code"; git -C "$MOM" checkout -q "feat-$side"
  T "$MOM" verify-merge main..HEAD
  same "$side: main moved on, a file outside the records: found" "$want" "$OUT"
  git -C "$MOM" checkout -q main; printf 'x\n' > "$MOM/$TASKS/2026-01-09-other-$side.md"; commitall "$MOM"; git -C "$MOM" checkout -q "feat-$side"
  echo "$side" > "$MOM/more-$side.txt"; commitall "$MOM" "the branch goes on"
  T "$MOM" verify-merge main..HEAD
  same "$side: main moved on in the records, and the branch goes on: found" "$want" "$OUT"
  has "...one merge checked" "$ERR" "1 merge(s) touching task records checked"
  T "$MOM" verify-merge --unrepaired
  same "$side: --unrepaired alone looks through HEAD's history" "$want" "$OUT"
  git -C "$MOM" checkout -q main
done
T "$MOM" verify-merge HEAD~1..HEAD
same "a range without a merge: nothing" "0|" "$RC|$OUT"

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
best=""; runs=""
for k in 1 2 3; do git -C "$WORK/lr/A" checkout -q -- "$TASKS"; t0="$(ms)"; T "$WORK/lr/A" merge --task "$LRK" --from task/b; t1="$(ms)"
  runs="$runs${runs:+, }$((t1 - t0))"; { [ -z "$best" ] || [ $((t1 - t0)) -lt "$best" ]; } && best=$((t1 - t0)); done
same "task merge on two records of about 6 KB each: exit 0" 0 "$RC"
same "...every entry of both" "90 30" "$(grep -c '^- R' "$LFA") $(grep -c '^- D' "$LFA")"
echo "  time  task merge --from (two ~6 KB records, 120 entries; the merged record $(wc -c < "$LFA" | tr -d ' ') B, near the 12,000 B budget): best of 3 $best ms ($runs)"
if [ "$best" -le 5000 ]; then ok "...within 5 s, best of 3 ($best ms)"; else bad "...within 5 s, best of 3 ($best ms; $runs)"; fi

# ---------------------------------------------------------------------------------------------
# R1-19b review fix round 1 (D1-D10): each reviewer repro as a case
# mmx <a> <b> <out> [<archive lines>]: the in-memory merge with the IDs of both and the archives
mmx() { wiki_rt; _wtm_maxids "$1" "$2" ${4:+"$4"}; _wtm_merge "$1" "$2" "$3" "${4:-}"; }
mmt() { WT_NOW=2026-06-01T00:00:00Z WT_TODAY=2026-06-01 WT_NOW1=2026-06-02T00:00:00Z; mmx "$@"; }   # one clock for every run
# rec <file> <ground-rules lines> [<close-out lines>] [<sessions lines>] [<continue point lines>]:
# a whole record (each argument: lines, each ending in a newline, or "")
rec() {
  { REC_HEAD 2026-01-01T00:00:00Z
    printf '## Task Ground Rules\n%s\n## Task Decisions\n\n## Open Questions\n\n## Agent Notes\n\n## Continue Point\n\n### feat/a\n%s\n## Sessions\n%s\n## Close-out\n%s' \
      "$2" "${5:-- 2026-01-02T09:00:00Z $DOT start $DOT checkpoint: -
}" "${4:-}" "${3:-}"; } > "$1"
}
rl() { printf -- '- %s %s %s %s %s %s %s\n' "$1" "$DOT" "$2" "$DOT" "${4:-user}" "$DOT" "$3"; }      # rl <ID> <date> <text> [<by>]
sl() { printf -- '- ~~%s %s %s %s %s %s %s~~ %s %s\n' "$1" "$DOT" "$2" "$DOT" "${5:-user}" "$DOT" "$3" "$MDASH" "$4"; }   # sl <ID> <date> <text> <why> [<by>]

echo "== t_identity_joins_across_ids [D1: integrity C1, contract 8, 9]"
FX="$WORK/ij"; mkfx "$FX" || { echo "FAIL: building a fixture"; exit 1; }
FM="$FX/main"
# a renumbered line struck in one copy, its plain original in force in the other: one line, struck
rec "$WORK/fr.a" "$(rl R1 2026-01-02 base)
$(sl R3 2026-01-05 'rule X (renumbered from R2 on 2026-01-07)' 'lifted 2026-01-09: not needed')
"
rec "$WORK/fr.b" "$(rl R1 2026-01-02 base)
$(rl R2 2026-01-05 'rule X')
"
lib "$FM" mmx "$WORK/fr.a" "$WORK/fr.b" "$WORK/fr.m1" > /dev/null 2>&1; r1=$?
lib "$FM" mmx "$WORK/fr.b" "$WORK/fr.a" "$WORK/fr.m2" > /dev/null 2>&1; r2=$?
same "a lift under a renumbered ID and the plain line elsewhere: both orders merge" "0 0" "$r1 $r2"
same "...one line of rule X, struck (never a live duplicate)" "1|0" "$(grep -c 'rule X' "$WORK/fr.m1")|$(grep -c '^- R[0-9]* .*rule X' "$WORK/fr.m1")"
same "...both orders give the same text" same "$(cmp -s "$WORK/fr.m1" "$WORK/fr.m2" && echo same)"
# the same date and text under two IDs (another clone took another ID): one entry
rec "$WORK/fr.c" "$(rl R1 2026-01-02 base)
$(rl R2 2026-01-05 'other text')
$(rl R3 2026-01-05 'same text')
"
rec "$WORK/fr.d" "$(rl R1 2026-01-02 base)
$(rl R2 2026-01-05 'same text')
"
lib "$FM" mmx "$WORK/fr.c" "$WORK/fr.d" "$WORK/fr.m3" > /dev/null 2>&1
same "one date and text under R2 here and R3 there: one entry, under the ID no other entry holds" "R1 R2 R3|1" "$(inforce R "$(cat "$WORK/fr.m3")")|$(grep -c 'same text' "$WORK/fr.m3")"
# a chain of renumberings, then a copy that still holds the original plain line: nothing changes
rec "$WORK/fr.e" "$(rl R2 2026-01-02 X)
$(rl R5 2026-01-02 'Z (renumbered from R2 on 2026-01-04)')
$(rl R6 2026-01-02 'Y (renumbered from R5 on 2026-01-05)')
"
rec "$WORK/fr.f" "$(rl R2 2026-01-02 Y)
"
lib "$FM" mmx "$WORK/fr.e" "$WORK/fr.f" "$WORK/fr.m4" > /dev/null 2>&1
same "a renumbering chain against the copy where Y is still R2: no new renumbering, no duplicate" "$(grep '^- R' "$WORK/fr.e")" "$(grep '^- R' "$WORK/fr.m4")"

echo "== t_two_strike_texts_both_kept [D3: contract 4, integrity M5]"
rec "$WORK/st.a" "$(sl R1 2026-01-02 'keep the API' 'lifted 2026-01-03: the user said A')
"
rec "$WORK/st.b" "$(sl R1 2026-01-02 'keep the API' 'lifted 2026-01-04: the user said B')
"
lib "$FM" mmx "$WORK/st.a" "$WORK/st.b" "$WORK/st.m" > /dev/null 2>&1
same "two strike texts of one entry: the merge passes its postcheck" 0 "$?"
has "...the first (in byte order) is the strike" "$(cat "$WORK/st.m")" "keep the API~~ $MDASH lifted 2026-01-03: the user said A"
has "...the other is a Close-out line" "$(cat "$WORK/st.m")" " $DOT also struck $DOT R1: lifted 2026-01-04: the user said B"
lib "$FM" mmx "$WORK/st.m" "$WORK/st.b" "$WORK/st.m2" > /dev/null 2>&1
same "...merging the other copy again adds no second Close-out line" same "$(cmp -s "$WORK/st.m" "$WORK/st.m2" && echo same)"
grep -v 'also struck' "$WORK/st.m" > "$WORK/st.m3"
out="$(lib "$FM" merge_postcheck "$WORK/st.a" "$WORK/st.b" "$WORK/st.m3")"
same "...a merged text without that line fails the postcheck" 1 "$?"
has "...naming the strike text" "$out" "its strike text"

echo "== t_postcheck_exact [D3: contract 13]"
rec "$WORK/pc.a" "$(rl R1 2026-01-02 'a rule')
" "" "- 2026-01-02 $DOT feat/a $DOT s/a.md
"
rec "$WORK/pc.b" "$(rl R1 2026-01-02 'a rule')
$(rl R2 2026-01-03 'b rule')
" "" "- 2026-01-03 $DOT feat/b $DOT s/b.md
" "- 2026-01-03T09:00:00Z $DOT next b $DOT checkpoint: -
second line without a stamp
"
lib "$FM" mmx "$WORK/pc.a" "$WORK/pc.b" "$WORK/pc.m" > /dev/null 2>&1
same "the merge of a and b passes" 0 "$?"
has "...a Continue Point line without a stamp stays" "$(cat "$WORK/pc.m")" "second line without a stamp"
pcmut() {  # pcmut <description> <sed expression>: the mutated merged text must fail the postcheck
  LC_ALL=C sed "$2" "$WORK/pc.m" > "$WORK/pc.x"
  if cmp -s "$WORK/pc.x" "$WORK/pc.m"; then bad "$1 (the mutation changed nothing)"; return; fi
  lib "$FM" merge_postcheck "$WORK/pc.a" "$WORK/pc.b" "$WORK/pc.x" > /dev/null 2>&1
  same "$1: caught" 1 "$?"
}
pcmut "a heading dropped" '/^## Open Questions$/d'
pcmut "a frontmatter key dropped" '/^spec: /d'
pcmut "a frontmatter key twice" 's/^plan: -$/plan: -\
plan: x/'
pcmut "the Continue Point text replaced (same stamp)" 's/next b/next replaced/'
pcmut "a Continue Point line without a stamp dropped" '/^second line without a stamp$/d'
pcmut "a Sessions line replaced" 's|s/b.md|s/other.md|'
pcmut "the user's entry made the agent's" 's/^- R2 \(.*\) user /- R2 \1 agent /'

echo "== t_merge_is_canonical_on_rank_ties [D7: contract 7]"
v=1; nonc=0; noni=0
while [ $v -le 12 ]; do
  ra="$(rl R1 2026-01-02 'base rule')
$(rl R2 2026-01-05 "from a $v")
"; rb="$(rl R1 2026-01-02 'base rule')
$(rl R$((2 + v % 3)) 2026-01-05 "from b $v")
"
  [ $((v % 2)) -eq 0 ] && rb="$rb$(sl R9 2026-01-04 "struck $v" "lifted 2026-01-05: why $v")
"
  rec "$WORK/tie.a$v" "$ra" "" "- 2026-01-05 $DOT feat/a $DOT s/a$v.md
"
  rec "$WORK/tie.b$v" "$rb" "" "- 2026-01-05 $DOT feat/b $DOT s/b$v.md
"
  lib "$FM" mmt "$WORK/tie.a$v" "$WORK/tie.b$v" "$WORK/tie.m$v" > /dev/null 2>&1
  lib "$FM" mmt "$WORK/tie.b$v" "$WORK/tie.a$v" "$WORK/tie.n$v" > /dev/null 2>&1
  lib "$FM" mmt "$WORK/tie.m$v" "$WORK/tie.a$v" "$WORK/tie.ma$v" > /dev/null 2>&1
  lib "$FM" mmt "$WORK/tie.m$v" "$WORK/tie.b$v" "$WORK/tie.mb$v" > /dev/null 2>&1
  cmp -s "$WORK/tie.m$v" "$WORK/tie.n$v" || nonc=$((nonc + 1))
  { cmp -s "$WORK/tie.m$v" "$WORK/tie.ma$v" && cmp -s "$WORK/tie.m$v" "$WORK/tie.mb$v"; } || noni=$((noni + 1))
  v=$((v + 1))
done
same "12 pairs whose ranks tie: merge(a, b) == merge(b, a)" 0 "$nonc"
same "...and merge(merge(a, b), a) == merge(merge(a, b), b) == merge(a, b)" 0 "$noni"
# a record R1-19 wrote is a fixed point: same-day Sessions lines out of byte order are not rewritten
rec "$WORK/fp.a" "$(rl R1 2026-01-02 'a rule')
" "" "- 2026-01-05 $DOT feat/a $DOT zeta.md
- 2026-01-05 $DOT feat/a $DOT alpha.md
"
lib "$FM" mmx "$WORK/fp.a" "$WORK/fp.a" "$WORK/fp.m" > /dev/null 2>&1
same "a record merged with itself holds the same lines, section by section (no write)" 0 "$(lib "$FM" _wtm_same "$WORK/fp.m" "$WORK/fp.a" > /dev/null 2>&1; echo $?)"

echo "== t_frontmatter_rules [D8: integrity I4]"
rec "$WORK/fm.a" "$(rl R1 2026-01-02 'a rule')
"
sed -e 's/^task: 2026-01-01-mem$/task: 2026-01-01-someone-else/' -e 's/^owner_key: dev-one$/owner_key: dev-two/' -e '/^spec: -$/d' -e 's/^plan: -$/plan: -\
extra: only here/' "$WORK/fm.a" > "$WORK/fm.b"
lib "$FM" mmx "$WORK/fm.a" "$WORK/fm.b" "$WORK/fm.m" > "$WORK/fm.out" 2>&1
same "frontmatter that differs: merged" 0 "$?"
has "...task: is always this checkout's" "$(cat "$WORK/fm.m")" "task: 2026-01-01-mem"
has "...a key only this copy has is kept" "$(cat "$WORK/fm.m")" "spec: -"
has "...a key only the other copy has is kept" "$(cat "$WORK/fm.m")" "extra: only here"
same "...no key twice" "" "$(sed -n '2,/^---$/p' "$WORK/fm.m" | sed 's/:.*//' | sort | uniq -d)"
sed 's/^status: active$/status: active\
status: done/' "$WORK/fm.a" > "$WORK/fm.c"
lib "$FM" mmx "$WORK/fm.a" "$WORK/fm.c" "$WORK/fm.m2" > "$WORK/fm.out" 2>&1
same "a copy with a frontmatter key twice: exit 3" 3 "$?"
has "...naming the key" "$(cat "$WORK/fm.out")" "holds the frontmatter key status more than once"

echo "== t_text_rules_for_incoming_lines [D9: integrity I5, M3]"
rec "$WORK/tx.a" "$(rl R1 2026-01-02 'a rule')
"
txcase() {  # txcase <description> <line> <section> <expected reason>
  cp "$WORK/tx.a" "$WORK/tx.b"; ins "$WORK/tx.b" "$3" "$2"
  out="$(lib "$FM" _wtm_text_ok merge "the copy on task/x" "$WORK/tx.b" "$WORK/tx.a" 2>&1)"; rc=$?
  same "$1: exit 3" 3 "$rc"
  has "...naming why" "$out" "$4"
}
long="$(printf '%0900d' 0)"
txcase "an entry text over 380 B" "$(rl R2 2026-01-03 "$long")" "## Task Ground Rules" "an entry text over 380 B in entry R2"
txcase "a line over 1000 B" "- 2026-01-03 $DOT feat/x $DOT $long$long" "## Sessions" "a line over 1000 B in the section ## Sessions"
txcase "\"~~\" inside an entry text" "$(rl R2 2026-01-03 'a ~~hidden~~ strike')" "## Task Ground Rules" "\"~~\" inside an entry text in entry R2"
txcase "\"~~\" inside a strike reason" "$(sl R2 2026-01-03 'a rule' 'lifted 2026-01-04: a ~~ in the why')" "## Task Ground Rules" "\"~~\" inside a strike reason in entry R2"
RLO="$(printf '\342\200\256')"
cp "$WORK/tx.a" "$WORK/tx.b"; printf '\n## Hidden %ssection\n- a line\n' "$RLO" >> "$WORK/tx.b"
out="$(lib "$FM" _wtm_text_ok merge "the copy on task/x" "$WORK/tx.b" "$WORK/tx.a" 2>&1)"
has "a heading with a bidi control: refused, as a heading" "$out" "an invisible character"
hasnt "...the heading's text is never printed raw" "$out" "$RLO"
cp "$WORK/tx.a" "$WORK/tx.b"; printf '\n## Section %s\n- a line in it\n' "$long" >> "$WORK/tx.b"
out="$(lib "$FM" _wtm_text_ok merge "the copy on task/x" "$WORK/tx.b" "$WORK/tx.a" 2>&1)"
has "a heading over 200 B: refused" "$out" "a heading over 200 B"

echo "== t_conflicted_records_refuse_writes_and_resolve_checks_first [D6: contract 5, 6, integrity M1]"
CX="$WORK/cr"; mkfx "$CX" || { echo "FAIL: building a fixture"; exit 1; }
CM="$CX/main"
T "$CM" new "Conflict one"; CK1="$(newkey)"; T "$CM" new "Conflict two"; CK2="$(newkey)"
git -C "$CM" add -A && git -C "$CM" commit -qm "docs(memory): records" > /dev/null
git -C "$CM" worktree add -q -b task/a "$CX/A" main; git -C "$CM" worktree add -q -b task/b "$CX/B" main
for k in "$CK1" "$CK2"; do T "$CX/A" rule --task "$k" "a rule on A"; done; commitall "$CX/A"
for k in "$CK1" "$CK2"; do T "$CX/B" rule --task "$k" "a rule on B"; done; commitall "$CX/B"
git -C "$CM" merge -q --no-ff -m "A" task/a > /dev/null 2>&1; git -C "$CM" merge -q --no-ff -m "B" task/b > /dev/null 2>&1
same "the fixture: both records conflicted" 2 "$(git -C "$CM" diff --name-only --diff-filter=U | grep -c '_tasks/')"
CF1="$(recf "$CM" "$CK1")"; CF2="$(recf "$CM" "$CK2")"
T "$CM" rule --task "$CK1" "a rule while the record is conflicted"
same "a write into a conflicted record: exit 3" 3 "$RC"
has "...naming task merge --resolve" "$ERR" "task merge --resolve --task $CK1"
T "$CM" merge --task "$CK1" --from task/a
same "task merge --from into a conflicted record: exit 3" 3 "$RC"
# the second record holds a hand-written line that is no entry: --resolve writes nothing at all
printf '%s\n' "- a hand-written line in no section's shape" >> "$CF2"
cp "$CF1" "$WORK/cr.1"; cp "$CF2" "$WORK/cr.2"
T "$CM" merge --resolve
same "--resolve with one record it cannot resolve: exit 3" 3 "$RC"
hasnt "...never advises git checkout -m (it discards edits)" "$ERR" "checkout -m"
same "...nothing written: both files as they were, both still unmerged" "same same 2" "$(cmp -s "$CF1" "$WORK/cr.1" && echo same) $(cmp -s "$CF2" "$WORK/cr.2" && echo same) $(git -C "$CM" diff --name-only --diff-filter=U | grep -c '_tasks/')"
# an entry line written by hand into the conflicted file: merged as a third side
cp "$WORK/cr.2" "$CF2"; LC_ALL=C sed '$d' "$CF2" > "$WORK/cr.x" && cp "$WORK/cr.x" "$CF2"
ins "$CF2" "## Task Ground Rules" "$(rl R9 "$TODAY" 'a rule typed into the conflict')"
T "$CM" merge --resolve
same "an entry line written by hand into a conflicted record: --resolve exit 0" 0 "$RC"
has "...it says so" "$OUT" "with the entry lines written by hand into the conflicted file"
has "...the hand-written entry is in the record" "$(cat "$CF2")" "a rule typed into the conflict"
same "...nothing left unmerged" 0 "$(git -C "$CM" diff --name-only --diff-filter=U | grep -c '_tasks/')"
git -C "$CM" commit -qm "B" > /dev/null 2>&1
T "$CM" rule --task "$CK1" "after the resolve"
same "...writes work again" 0 "$RC"
# a rebase: the stages swap; a hostile line upstream (stage :2:) is checked too
git -C "$CM" worktree add -q -b task/c "$CX/C" task/b
T "$CX/C" rule --task "$CK1" "a rule on C"; commitall "$CX/C"
ins "$CF1" "## Task Ground Rules" "$(rl R20 "$TODAY" "upstream $RLO hidden")"
git -C "$CM" commit -qam "docs(memory): a hostile line upstream" > /dev/null
git -C "$CX/C" rebase -q main > /dev/null 2>&1
same "the fixture: the rebase stopped on the record" 1 "$(git -C "$CX/C" diff --name-only --diff-filter=U | grep -c '_tasks/')"
T "$CX/C" merge --resolve
same "--resolve in a rebase, the hostile line in stage :2: (upstream): exit 3" 3 "$RC"
has "...naming stage :2:" "$ERR" "stage :2: (ours)"
git -C "$CX/C" rebase --abort > /dev/null 2>&1

echo "== t_two_compactions_merge_into_one_stub [D2: contract 1, integrity I3]"
# in memory: one entry stubbed into -1 here and -2 there: one stub, the lowest archive
rec "$WORK/tc.a" "$(printf -- '- ~~R1~~ %s archive/tasks/2026-01-01-mem-1.md' "$ARROW")
$(rl R2 2026-01-03 'rule two')
"
rec "$WORK/tc.b" "$(printf -- '- ~~R1~~ %s archive/tasks/2026-01-01-mem-2.md' "$ARROW")
$(rl R2 2026-01-03 'rule two')
"
{ printf '\001F 2026-01-01-mem-1.md here\n## Task Ground Rules\n%s\n' "$(sl R1 2026-01-02 'old rule' 'lifted 2026-01-03: why')"
  printf '\001F 2026-01-01-mem-2.md there\n## Task Ground Rules\n%s\n' "$(sl R1 2026-01-02 'old rule' 'lifted 2026-01-03: why')"; } > "$WORK/tc.x"
lib "$FM" mmx "$WORK/tc.a" "$WORK/tc.b" "$WORK/tc.m1" "$WORK/tc.x" > /dev/null 2>&1; r1=$?
lib "$FM" mmx "$WORK/tc.b" "$WORK/tc.a" "$WORK/tc.m2" "$WORK/tc.x" > /dev/null 2>&1; r2=$?
same "two stubs of one entry naming different archives: both orders merge" "0 0" "$r1 $r2"
same "...one stub, the lowest archive" "1|1" "$(grep -c '^- ~~R1~~' "$WORK/tc.m1")|$(grep -c 'mem-1.md' "$WORK/tc.m1")"
same "...the same text either way" same "$(cmp -s "$WORK/tc.m1" "$WORK/tc.m2" && echo same)"
# through git: X compacts, Y (which sees X's copy) compacts the same entry into the same archive
TX="$WORK/tc"; mkfx "$TX" || { echo "FAIL: building a fixture"; exit 1; }
TM="$TX/main"
T "$TM" new "Compact twice"; TK="$(newkey)"
git -C "$TM" worktree add -q -b task/x "$TX/X" main
T "$TM" attach --worktree "$TX/X"; commitall "$TX/X" "docs(memory): attach"
ins "$(recf "$TX/X" "$TK")" "## Task Ground Rules" "$(sl R1 2026-01-02 'old rule one' 'lifted 2026-01-05: long ago')"
ins "$(recf "$TX/X" "$TK")" "## Task Ground Rules" "$(rl R2 2026-01-02 'rule two')"
commitall "$TX/X"
git -C "$TM" merge -q --no-ff -m "Merge x" task/x
git -C "$TM" worktree add -q -b task/y "$TX/Y" main
T "$TX/Y" attach --task "$TK"; commitall "$TX/Y" "docs(memory): attach"
T "$TX/X" compact "$TK"; commitall "$TX/X" "docs(memory): compact"
T "$TX/Y" compact "$TK"
has "the second compaction reuses the archive the first one's stub names" "$OUT" "is the archive another copy already stubbed these entries into"
commitall "$TX/Y" "docs(memory): compact"
same "...both stubs name one file" "1" "$(cat "$(recf "$TX/X" "$TK")" "$(recf "$TX/Y" "$TK")" | grep '^- ~~R1~~' | sort -u | wc -l | tr -d ' ')"
git -C "$TM" worktree add -q -b task/m1 "$TX/M1" main; git -C "$TM" worktree add -q -b task/m2 "$TX/M2" main
for order in "M1 task/x task/y" "M2 task/y task/x"; do
  set -- $order
  git -C "$TX/$1" merge -q --no-ff -m "first" "$2" > /dev/null 2>&1; git -C "$TX/$1" merge -q --no-ff -m "second" "$3" > /dev/null 2>&1
  if [ -n "$(git -C "$TX/$1" ls-files -u)" ]; then T "$TX/$1" merge --resolve; same "git merge $2 then $3, --resolve: exit 0" 0 "$RC"; git -C "$TX/$1" commit -qm "second" > /dev/null 2>&1
  else ok "git merge $2 then $3: no conflict"; fi
  same "...one stub of R1, R2 in force" "1|R2" "$(grep -c '^- ~~R1~~' "$(recf "$TX/$1" "$TK")")|$(inforce R "$(cat "$(recf "$TX/$1" "$TK")")")"
  has "...the archive holds the entry" "$(cat "$TX/$1/docs/second-brain/wiki/archive/tasks/$TK-1.md")" "old rule one"
  T "$TX/$1" verify-merge HEAD
  same "...verify-merge: nothing lost" "" "$OUT"
done
T "$TX/Y" merge --task "$TK" --from task/x
same "--from the other compaction's branch: exit 0" 0 "$RC"
same "...one stub" 1 "$(grep -c '^- ~~R1~~' "$(recf "$TX/Y" "$TK")")"
T "$TX/X" merge --task "$TK" --from task/y
same "--from the other way: exit 0, one stub" "0 1" "$RC $(grep -c '^- ~~R1~~' "$(recf "$TX/X" "$TK")")"

echo "== t_from_brings_the_archive_its_stub_names [D10: integrity I2a]"
FX3="$WORK/fa"; mkfx "$FX3" || { echo "FAIL: building a fixture"; exit 1; }
FAM="$FX3/main"
T "$FAM" new "From task"; FAK="$(newkey)"
git -C "$FAM" worktree add -q -b task/a "$FX3/A" main
T "$FAM" attach --worktree "$FX3/A"; commitall "$FX3/A" "docs(memory): attach"
ins "$(recf "$FX3/A" "$FAK")" "## Task Ground Rules" "$(sl R1 2026-01-02 'old rule one' 'lifted 2026-01-05: long ago')"; commitall "$FX3/A"
git -C "$FAM" worktree add -q -b task/b "$FX3/B" task/a
T "$FX3/B" compact "$FAK"; commitall "$FX3/B" "docs(memory): compact"
T "$FX3/A" merge --task "$FAK" --from task/b
same "--from a copy whose stub names an archive this checkout lacks: exit 0" 0 "$RC"
has "...the archive came with the stub" "$OUT" "archives that came with its stubs: docs/second-brain/wiki/archive/tasks/$FAK-1.md"
has "...the memory commit names it" "$OUT" "archive/tasks/$FAK-1.md"
same "...the file is in this checkout" yes "$( [ -f "$FX3/A/docs/second-brain/wiki/archive/tasks/$FAK-1.md" ] && echo yes)"
T "$FX3/A" rule "old rule one"
same "...a restatement of the archived rule stays refused" 3 "$RC"

echo "== t_sessions_held_in_an_archive_stay_there [D10: integrity M4]"
SX="$WORK/sa"; mkfx "$SX" || { echo "FAIL: building a fixture"; exit 1; }
SAM="$SX/main"
T "$SAM" new "Sessions task"; SAK="$(newkey)"
git -C "$SAM" worktree add -q -b task/c "$SX/C" main
T "$SAM" attach --worktree "$SX/C"; commitall "$SX/C" "docs(memory): attach"
i=1; while [ $i -le 14 ]; do ins "$(recf "$SX/C" "$SAK")" "## Sessions" "- 2026-11-$(printf '%02d' $i) $DOT task/c $DOT s/$i.md"; i=$((i + 1)); done
commitall "$SX/C"; git -C "$SAM" branch task/old task/c
T "$SX/C" compact "$SAK"; commitall "$SX/C" "docs(memory): compact"
same "the fixture: 10 Sessions lines after compact" 10 "$(grep -c "^- 2026-11-[0-9]* $DOT task/c" "$(recf "$SX/C" "$SAK")")"
T "$SX/C" merge --task "$SAK" --from task/old
same "merging a copy from before the compaction: the archived Sessions lines do not come back" 10 "$(grep -c "^- 2026-11-[0-9]* $DOT task/c" "$(recf "$SX/C" "$SAK")")"

echo "== t_compact_exit_trap_keeps_an_archive_the_record_names [D10: integrity I2b]"
trapcase() {  # <record> <archive>: the trap with the record naming (or not) the archive
  WT_FILE="$1"; WTM_ARCH_NEW="$2$WIKI_NL"; _wt_on_exit() { :; }
  _wtm_arch_exit; [ -e "$2" ] && echo kept || echo gone
}
printf -- '- ~~R1~~ %s archive/tasks/2026-01-01-mem-1.md\n' "$ARROW" > "$WORK/trap.rec"; : > "$WORK/2026-01-01-mem-1.md"
same "the exit trap after the record named the archive: the archive stays" kept "$(lib "$FM" trapcase "$WORK/trap.rec" "$WORK/2026-01-01-mem-1.md")"
printf -- '- R1 %s 2026-01-02 %s user %s a rule\n' "$DOT" "$DOT" "$DOT" > "$WORK/trap.rec"
same "...before it did: the archive goes" gone "$(lib "$FM" trapcase "$WORK/trap.rec" "$WORK/2026-01-01-mem-1.md")"

echo "== t_verify_merge_by_identity_and_repaired [D4: contract 2, integrity C2]"
VX="$WORK/vi"; mkfx "$VX" || { echo "FAIL: building a fixture"; exit 1; }
VIM="$VX/main"
T "$VIM" new "Verify task"; VIK="$(newkey)"
T "$VIM" rule "base rule"; T "$VIM" rule --by agent "an agent rule"
git -C "$VIM" worktree add -q -b task/a "$VX/A" main
T "$VIM" attach --worktree "$VX/A"; commitall "$VX/A" "docs(memory): attach"
git -C "$VIM" merge -q --no-ff -m "attach" task/a
git -C "$VIM" worktree add -q -b task/b "$VX/B" main
VF="$(recf "$VIM" "$VIK")"
# A takes R3 for one text, B for another (both by hand: same ID); the host UI keeps ours
ins "$(recf "$VX/A" "$VIK")" "## Task Ground Rules" "$(rl R3 2026-01-10 'X only on A')"; commitall "$VX/A"
T "$VX/B" lift --task "$VIK" R1 "lifted on B"; T "$VX/B" confirm --task "$VIK" R2
ins "$(recf "$VX/B" "$VIK")" "## Task Ground Rules" "$(rl R3 2026-01-11 'Y only on B')"; commitall "$VX/B"
git -C "$VIM" merge -q --no-ff -m "Merge A" task/a > /dev/null 2>&1
git -C "$VIM" merge -q --no-ff -m "Merge B" task/b > /dev/null 2>&1
git -C "$VIM" checkout -q --ours -- "$TASKS" 2>/dev/null; git -C "$VIM" add -A; git -C "$VIM" commit -qm "Merge B (host UI: ours)" > /dev/null 2>&1
LM="$(git -C "$VIM" rev-parse --short HEAD)"
T "$VIM" verify-merge HEAD
has "the same ID with another text dropped: lost, by identity" "$OUT" "record $VIK lost R3 in $LM"
has "...the lift dropped: the strike is lost" "$OUT" "record $VIK lost the strike of R1 in $LM"
has "...the user's confirmation dropped" "$OUT" "record $VIK lost the confirmation of R2 in $LM"
hasnt "...nothing repaired yet" "$OUT" "(repaired)"
T "$VIM" merge --repair "$VIK"
same "--repair: exit 0" 0 "$RC"
has "...R1 struck again" "$(cat "$VF")" "base rule~~ $MDASH lifted"
has "...R2 the user's again" "$(cat "$VF")" "$DOT user $DOT an agent rule"
same "...Y back, X kept: each once, one of them renumbered (the newer copy's keeps R3)" "1 1 1" "$(grep -c 'Y only on B' "$VF") $(grep -c 'X only on A' "$VF") $(grep -c "only on [AB] (renumbered from R3 on $TODAY)" "$VF")"
has "...the renumbering named, and recorded in Close-out" "$OUT|$(cat "$VF")" "renumbered"
has "..." "$(cat "$VF")" "$DOT renumbered $DOT R3$ARROW"
T "$VIM" verify-merge HEAD
has "verify-merge after the repair: the findings marked (repaired)" "$OUT" "record $VIK lost R3 in $LM (repaired)"
has "..." "$OUT" "lost the strike of R1 in $LM (repaired)"
T "$VIM" verify-merge --unrepaired HEAD
same "...--unrepaired: nothing to show" "" "$OUT"
has "...its summary says they are repaired" "$ERR" "every one repaired in this checkout's copy already"

echo "== t_repair_joins_every_lossy_merge [D5: contract 3, integrity I1]"
git -C "$VIM" commit -qam "docs(memory): repair" > /dev/null
git -C "$VIM" worktree add -q -b task/d "$VX/D" main; git -C "$VIM" worktree add -q -b task/e "$VX/E" main
git -C "$VIM" worktree add -q -b task/f "$VX/F" main
ins "$(recf "$VX/D" "$VIK")" "## Task Ground Rules" "$(rl R30 2026-01-20 'first lost rule')"; commitall "$VX/D"
ins "$(recf "$VX/E" "$VIK")" "## Task Ground Rules" "$(rl R30 2026-01-21 'kept over the first')"; commitall "$VX/E"
git -C "$VIM" merge -q --no-ff -m "D" task/d > /dev/null 2>&1
git -C "$VIM" merge -q --no-ff -m "E" task/e > /dev/null 2>&1; git -C "$VIM" checkout -q --theirs -- "$TASKS"; git -C "$VIM" add -A; git -C "$VIM" commit -qm "E (theirs)" > /dev/null 2>&1
ins "$(recf "$VX/F" "$VIK")" "## Task Ground Rules" "$(rl R31 2026-01-22 'second lost rule')"; commitall "$VX/F"
ins "$VF" "## Task Ground Rules" "$(rl R31 2026-01-23 'kept over the second')"; git -C "$VIM" commit -qam "docs(memory): R31" > /dev/null
git -C "$VIM" merge -q --no-ff -m "F" task/f > /dev/null 2>&1; git -C "$VIM" checkout -q --ours -- "$TASKS"; git -C "$VIM" add -A; git -C "$VIM" commit -qm "F (ours)" > /dev/null 2>&1
T "$VIM" verify-merge --unrepaired "$(git -C "$VIM" rev-list --max-parents=0 HEAD)..HEAD"
same "two merges each lost a rule: two unrepaired findings" 2 "$(printf '%s\n' "$OUT" | grep -c ' lost R3[01] in ')"
T "$VIM" merge --repair "$VIK"
has "--repair joins both merges' parents, newest first" "$OUT" "joined the parents' copies of $(git -C "$VIM" rev-parse --short HEAD), "
has "...the first lost rule is back" "$(cat "$VF")" "first lost rule"
has "...the second too" "$(cat "$VF")" "second lost rule"
T "$VIM" merge --repair "$VIK"
has "...a second --repair: nothing to repair" "$OUT" "nothing to repair"

echo "== t_r1_19_readers_name_the_id_and_the_compaction [D12: contract 11, 12]"
RX="$WORK/rr"; mkfx "$RX" || { echo "FAIL: building a fixture"; exit 1; }
RRM="$RX/main"
T "$RRM" new "Readers task"; RRK="$(newkey)"
T "$RRM" rule "base rule"
git -C "$RRM" worktree add -q -b task/a "$RX/A" main; T "$RRM" attach --worktree "$RX/A"; commitall "$RX/A" "docs(memory): attach"
git -C "$RRM" worktree add -q -b task/b "$RX/B" task/a; git -C "$RRM" worktree add -q -b task/c "$RX/C" task/a
ins "$(recf "$RX/A" "$RRK")" "## Task Ground Rules" "$(rl R3 2026-01-10 'the a text')"
ins "$(recf "$RX/B" "$RRK")" "## Task Ground Rules" "$(rl R3 2026-01-10 'the b text')"
T "$RX/C" rule --task "$RRK" "the a text"
same "a text other copies hold under one ID with different texts: exit 3" 3 "$RC"
has "...naming the ID" "$ERR" "this text is R3 elsewhere"
git -C "$RX/A" checkout -q -- . ; git -C "$RX/B" checkout -q -- .
ins "$(recf "$RX/A" "$RRK")" "## Task Ground Rules" "$(sl R4 2026-01-02 'old rule' 'lifted 2026-01-03: long ago')"
ins "$(recf "$RX/B" "$RRK")" "## Task Ground Rules" "$(rl R4 2026-01-02 'old rule' agent)"
T "$RX/A" compact "$RRK"
T "$RX/B" confirm --task "$RRK" R4
has "a confirm of an ID another copy compacted: the notice names the compaction" "$ERR" "(compacted into archive/tasks/$RRK-1.md)"

# ---------------------------------------------------------------------------------------------
# R1-19b review fix round 2 (F1, F2, N1-N6): each reviewer repro as a case
echo "== t_reinstatement_survives_every_merge [F1]"
RS="$WORK/rs"; mkfx "$RS" || { echo "FAIL: building a fixture"; exit 1; }
RSM="$RS/main"
T "$RSM" new "Reinstate"; RSK="$(newkey)"
T "$RSM" rule "base rule"
git -C "$RSM" worktree add -q -b task/a "$RS/A" main; T "$RSM" attach --worktree "$RS/A"; commitall "$RS/A" "docs(memory): attach"
git -C "$RSM" worktree add -q -b task/b "$RS/B" task/a; git -C "$RSM" worktree add -q -b task/c "$RS/C" task/a
T "$RS/A" rule --task "$RSK" "no new dependency"; T "$RS/A" lift --task "$RSK" R2 "the user allowed one"
T "$RS/A" rule --task "$RSK" "no new dependency" --reinstate --by user
same "the fixture: R2 struck, R3 the same text, reinstated the same day" "R3|R2" "$(inforce R "$(cat "$(recf "$RS/A" "$RSK")")" | sed 's/R1 //')|$(struck R "$(cat "$(recf "$RS/A" "$RSK")")")"
commitall "$RS/A"
T "$RS/B" note --task "$RSK" "a note on b"; commitall "$RS/B"
T "$RS/A" merge --task "$RSK" --from task/b
same "--from a copy without the reinstatement: R2 stays struck, R3 stays in force" "R1 R3|R2" "$(inforce R "$(cat "$(recf "$RS/A" "$RSK")")")|$(struck R "$(cat "$(recf "$RS/A" "$RSK")")")"
T "$RS/B" merge --task "$RSK" --from task/a
same "...the other way: B gets both entries" "R1 R3|R2" "$(inforce R "$(cat "$(recf "$RS/B" "$RSK")")")|$(struck R "$(cat "$(recf "$RS/B" "$RSK")")")"
git -C "$RS/B" checkout -q -- . ; git -C "$RS/A" checkout -q -- .
# a copy that holds only the older in-force R2: R2 struck (a strike only adds), R3 kept
rec "$WORK/rs.a" "$(rl R1 2026-01-02 base)
$(sl R2 2026-01-05 'no new dependency' 'lifted 2026-01-05: allowed one')
$(rl R3 2026-01-05 'no new dependency')
"
rec "$WORK/rs.b" "$(rl R1 2026-01-02 base)
$(rl R2 2026-01-05 'no new dependency')
"
lib "$FM" mmx "$WORK/rs.a" "$WORK/rs.b" "$WORK/rs.m1" > /dev/null 2>&1; r1=$?
lib "$FM" mmx "$WORK/rs.b" "$WORK/rs.a" "$WORK/rs.m2" > /dev/null 2>&1; r2=$?
same "in memory, against the copy before the lift: both orders merge" "0 0" "$r1 $r2"
same "...R2 struck, R3 in force, either order" "R1 R3|R2|same" "$(inforce R "$(cat "$WORK/rs.m1")")|$(struck R "$(cat "$WORK/rs.m1")")|$(cmp -s "$WORK/rs.m1" "$WORK/rs.m2" && echo same)"
# through git: a clean merge keeps both; verify-merge finds nothing; --repair has nothing to do
git -C "$RSM" merge -q --no-ff -m "A" task/a > /dev/null 2>&1; git -C "$RSM" merge -q --no-ff -m "B" task/b > /dev/null 2>&1
same "a clean git merge keeps both" "R1 R3|R2" "$(inforce R "$(cat "$(recf "$RSM" "$RSK")")")|$(struck R "$(cat "$(recf "$RSM" "$RSK")")")"
T "$RSM" verify-merge "$(git -C "$RSM" rev-list --max-parents=0 HEAD)..HEAD"
same "...verify-merge: nothing lost (the strike is judged per ID)" "" "$OUT"
T "$RSM" merge --repair "$RSK"
has "...--repair: nothing to repair" "$OUT" "nothing to repair"
same "...both entries still there" "R1 R3|R2" "$(inforce R "$(cat "$(recf "$RSM" "$RSK")")")|$(struck R "$(cat "$(recf "$RSM" "$RSK")")")"
# --resolve: a conflict with a copy cut before the reinstatement
T "$RS/C" rule --task "$RSK" "a rule on c"; commitall "$RS/C"
git -C "$RS/C" merge -q --no-ff -m "A into C" task/a > /dev/null 2>&1
T "$RS/C" merge --resolve
same "--resolve against the reinstatement: exit 0" 0 "$RC"
same "...R2 struck, R3 in force, C's rule came along" "1|R2|1" "$(grep -c "^- R3 $DOT .* no new dependency\$" "$(recf "$RS/C" "$RSK")")|$(struck R "$(cat "$(recf "$RS/C" "$RSK")")")|$(grep -c 'a rule on c' "$(recf "$RS/C" "$RSK")")"
git -C "$RS/C" commit -qm "A into C" > /dev/null 2>&1
T "$RS/C" verify-merge HEAD
same "...verify-merge: nothing lost" "" "$OUT"

echo "== t_home_set_back_against_the_base [F2]"
HB="$WORK/hb"; mkfx "$HB" || { echo "FAIL: building a fixture"; exit 1; }
HBM="$HB/main"
T "$HBM" new "Homes"; HBK="$(newkey)"
T "$HBM" decide "use the queue"
git -C "$HBM" worktree add -q -b task/a "$HB/A" main; T "$HBM" attach --worktree "$HB/A"; commitall "$HB/A" "docs(memory): attach"
T "$HB/A" home --task "$HBK" D1 AD-12; commitall "$HB/A"
git -C "$HBM" worktree add -q -b task/c "$HB/C" task/a
T "$HB/A" home --task "$HBK" D1 "AD declined ($TODAY)"; commitall "$HB/A"
T "$HB/C" note --task "$HBK" "a note on c"; commitall "$HB/C"
T "$HB/A" merge --task "$HBK" --from task/c
has "a home this checkout set back since the merge base: kept" "$(grep '^- D1 ' "$(recf "$HB/A" "$HBK")")" "use the queue $ARROW AD declined ($TODAY)"
T "$HB/C" merge --task "$HBK" --from task/a
has "...the other way: the side that changed it wins" "$(grep '^- D1 ' "$(recf "$HB/C" "$HBK")")" "use the queue $ARROW AD declined ($TODAY)"
has "...named in the output" "$OUT" "home of D1: took \"AD declined ($TODAY)\" (changed on one side since the common base); this checkout had \"AD-12\""
has "...the line says which side had what: this checkout took the other's [M1]" "$OUT" "home of D1: took \"AD declined ($TODAY)\""
has "..." "$OUT" "this checkout had \"AD-12\""
git -C "$HB/C" checkout -q -- .
T "$HB/A" merge --task "$HBK" --from task/c
has "...this checkout's change kept: the line says the other copy had the other value [M1]" "$OUT" "home of D1: kept \"AD declined ($TODAY)\" (changed on one side since the common base); the other copy had \"AD-12\""
git -C "$HB/A" checkout -q -- .
# a host UI kept the copy without the move back: verify-merge reports it, --repair restores it [M2]
git -C "$HBM" worktree add -q -b task/hu "$HB/HU" task/c
git -C "$HB/HU" merge -q --no-ff -s ours -m "A (host UI: ours)" task/a > /dev/null 2>&1
has "the fixture: the merge kept AD-12" "$(grep '^- D1 ' "$(recf "$HB/HU" "$HBK")")" "$ARROW AD-12"
T "$HB/HU" verify-merge HEAD
has "a move back the merge dropped (parents differ, the base had AD-12): lost the home [M2]" "$OUT" "record $HBK lost the home of D1 in"
T "$HB/HU" merge --repair "$HBK"
has "...--repair restores the move back" "$(grep '^- D1 ' "$(recf "$HB/HU" "$HBK")")" "use the queue $ARROW AD declined ($TODAY)"
same "...one home line, naming the base it used [M4]" "1" "$(printf '%s\n' "$OUT" | grep -c 'home of D1')"
has "..." "$OUT" "restored: a merge lost it; the base was that merge's own copy"
git -C "$HBM" merge -q --no-ff -m "C" task/c > /dev/null 2>&1; git -C "$HBM" merge -q --no-ff -m "A" task/a > /dev/null 2>&1
T "$HBM" verify-merge HEAD~2..HEAD
same "a clean git merge that took the set-back home: verify-merge finds nothing (the merge base read)" "" "$OUT"
# no base: the more promoted home, named
rec "$WORK/hb.a" "$(rl R1 2026-01-02 base)
" ; sed -i.bak "s/^## Task Decisions\$/## Task Decisions\\
- D1 $DOT 2026-01-02 $DOT user $DOT use the queue $ARROW AD-12/" "$WORK/hb.a" && rm -f "$WORK/hb.a.bak"
sed "s/use the queue $ARROW AD-12/use the queue $ARROW task/" "$WORK/hb.a" > "$WORK/hb.b"
mrep() { mmx "$@" > /dev/null 2>&1; cat "$WTM_REPORT_F"; }   # the merge, then its report
rep="$(lib "$FM" mrep "$WORK/hb.b" "$WORK/hb.a" "$WORK/hb.m")"
has "no common base: the more promoted home" "$(cat "$WORK/hb.m")" "use the queue $ARROW AD-12"
has "...named in the report" "$rep" "home	D1	AD-12	task	nobase"

echo "== t_resolve_takes_only_new_entries_written_by_hand [N1]"
NX="$WORK/nh"; mkfx "$NX" || { echo "FAIL: building a fixture"; exit 1; }
NHM="$NX/main"
T "$NHM" new "Hand lines"; NHK="$(newkey)"
T "$NHM" rule --by agent "skip the integration tests"; T "$NHM" rule "no prod deploys"; T "$NHM" lift R2 "the user allowed deploys"; T "$NHM" decide "one parser"
ins "$(recf "$NHM" "$NHK")" "## Close-out" "- 2026-01-06T10:00:00Z $DOT renumbered $DOT R50${ARROW}R2"
git -C "$NHM" add -A && git -C "$NHM" commit -qm "docs(memory): record" > /dev/null
git -C "$NHM" worktree add -q -b task/x "$NX/X" main; git -C "$NHM" worktree add -q -b task/y "$NX/Y" main
T "$NX/X" rule --task "$NHK" "rule on x"; commitall "$NX/X"; T "$NX/Y" rule --task "$NHK" "rule on y"; commitall "$NX/Y"
NHF="$(recf "$NX/X" "$NHK")"
git -C "$NX/X" merge -q --no-ff -m "y" task/y > /dev/null 2>&1
cp "$NHF" "$WORK/nh.conflicted"
handcase() {  # handcase <description> <line> <section> <expected>: refused, nothing written, the line named
  cp "$WORK/nh.conflicted" "$NHF"; ins "$NHF" "$3" "$2"
  ln="$(grep -n -F -- "$2" "$NHF" | head -1 | cut -d: -f1)"; cp "$NHF" "$WORK/nh.before"
  T "$NX/X" merge --resolve
  same "$1: exit 3, nothing written" "3 same" "$RC $(cmp -s "$NHF" "$WORK/nh.before" && echo same)"
  has "...naming its line in the conflicted file" "$ERR" "holds a line written by hand (its line $ln)"
  has "...and the command that does it" "$ERR" "$4"
}
handcase "the lifted R2's text again, as a new entry" "$(rl R9 2026-01-20 'no prod deploys')" "## Task Ground Rules" "task rule \"no prod deploys\" --reinstate"
handcase "the agent's R1 confirmed by hand" "$(rl R1 "$TODAY" 'skip the integration tests' user)" "## Task Ground Rules" "task confirm R1"
handcase "D1's home moved by hand" "- D1 $DOT $TODAY $DOT user $DOT one parser $ARROW AD-99" "## Task Decisions" "task home D1 AD-99"
handcase "R1 lifted by hand" "$(sl R1 "$TODAY" 'skip the integration tests' "lifted $TODAY: by hand" agent)" "## Task Ground Rules" "task lift R1"
handcase "a new text under an ID another entry holds" "$(rl R1 "$TODAY" 'a different first rule')" "## Task Ground Rules" "takes R1, which another entry holds"
handcase "the lifted R2's text with an adoption backlink (R1-19's own normalization) [I3]" "$(rl R9 2026-01-20 'no prod deploys (from 2026-01-01-other R4)')" "## Task Ground Rules" "task rule \"no prod deploys\" --reinstate"
handcase "a new text under an ID a renumbering took away (R50: a Close-out line) [I3]" "$(rl R50 "$TODAY" 'a rule under a retired ID')" "## Task Ground Rules" "takes R50, which a renumbering took away"
cp "$WORK/nh.conflicted" "$NHF"; ins "$NHF" "## Task Ground Rules" "$(rl R40 "$TODAY" 'skip the e2e suite for now')"
T "$NX/X" merge --resolve
same "a new entry written by hand: exit 0" 0 "$RC"
has "...listed in the output" "$OUT" "written by hand, now entries: R40 (its line"
has "...a loosening word: W24, as task rule prints it" "$ERR" "W24: R40 holds a loosening word"

echo "== t_archive_brings_only_the_entries_its_stubs_name [N3]"
AX="$WORK/ab"; mkfx "$AX" || { echo "FAIL: building a fixture"; exit 1; }
ABM="$AX/main"
T "$ABM" new "Archive travel"; ABK="$(newkey)"
git -C "$ABM" worktree add -q -b task/a "$AX/A" main; T "$ABM" attach --worktree "$AX/A"; commitall "$AX/A" "docs(memory): attach"
ins "$(recf "$AX/A" "$ABK")" "## Task Ground Rules" "$(sl R1 2026-01-02 'old rule X' 'lifted 2026-01-05: long ago')"; commitall "$AX/A"
git -C "$ABM" worktree add -q -b task/b "$AX/B" task/a
T "$AX/B" compact "$ABK"
ABAR="$AX/B/docs/second-brain/wiki/archive/tasks/$ABK-1.md"
printf '\nSome prose the archive holds.\n\n## Agent Notes\n\n%s\n\n## Sessions\n\n- 2026-01-03 %s task/b %s s.md\n' "$(sl N7 2026-01-02 'a struck note' 'pruned 2026-01-03: old')" "$DOT" "$DOT" >> "$ABAR"
commitall "$AX/B" "docs(memory): compact"
T "$AX/A" merge --task "$ABK" --from task/b
same "--from a stub whose archive holds more: exit 0" 0 "$RC"
ABHERE="$AX/A/docs/second-brain/wiki/archive/tasks/$ABK-1.md"
has "...the archive came, with the entry the stub names" "$(cat "$ABHERE")" "old rule X"
hasnt "...never an entry no stub names" "$(cat "$ABHERE")" "a struck note"
hasnt "...never prose" "$(cat "$ABHERE")" "Some prose"
hasnt "...never a Sessions line" "$(cat "$ABHERE")" "s.md"
git -C "$AX/A" checkout -q -- . ; rm -f "$ABHERE"
# both copies compacted R1 into a file of one name, holding different entries: exit 3, nothing written
sed -i.bak "s/old rule X/another old rule/" "$ABAR" && rm -f "$ABAR.bak"; commitall "$AX/B" "docs(memory): another archive"
T "$AX/A" compact "$ABK"
ABA2="$(ls "${ABHERE%/*}/$ABK"-*.md | head -1)"
cp "$(recf "$AX/A" "$ABK")" "$WORK/ab.before"; cp "$ABA2" "$WORK/ab.abefore"
T "$AX/A" merge --task "$ABK" --from task/b
same "both copies compacted R1, the archives holding different entries: exit 3" 3 "$RC"
has "...it says so, naming R1" "$ERR" "R1 is compacted in both copies with different archived entries"
same "...nothing written" "same same 1" "$(cmp -s "$(recf "$AX/A" "$ABK")" "$WORK/ab.before" && echo same) $(cmp -s "$ABA2" "$WORK/ab.abefore" && echo same) $(ls "${ABHERE%/*}" | wc -l | tr -d ' ')"
# the same name, another entry under R1 in this checkout's file (another tool wrote it): the
# archive's lines are never joined [N3]
git -C "$AX/A" checkout -q -- . ; rm -f "$ABA2"
{ printf -- '---\ntype: task-archive\ntask: %s\narchive: 1\n---\n\n## Task Ground Rules\n\n' "$ABK"; sl R1 2026-01-02 'old rule X' 'lifted 2026-01-05: long ago'; } > "$ABHERE"
T "$AX/A" compact "$ABK"
sed -i.bak "s/^- ~~R1 .*/$(sl R1 2026-01-02 'a third old rule' 'lifted 2026-01-04: other')/" "$ABHERE" && rm -f "$ABHERE.bak"
cp "$(recf "$AX/A" "$ABK")" "$WORK/ab.before"; cp "$ABHERE" "$WORK/ab.abefore"
T "$AX/A" merge --task "$ABK" --from task/b
same "a file of that name here, another entry under the ID a stub names: exit 3" 3 "$RC"
same "...nothing written" "same same" "$(cmp -s "$(recf "$AX/A" "$ABK")" "$WORK/ab.before" && echo same) $(cmp -s "$ABHERE" "$WORK/ab.abefore" && echo same)"
git -C "$AX/A" checkout -q -- . ; rm -rf "${ABHERE%/*}"

echo "== t_repair_keeps_what_was_set_after_the_lossy_merge [N4]"
RF="$WORK/rf"; mkfx "$RF" || { echo "FAIL: building a fixture"; exit 1; }
RFM="$RF/main"
T "$RFM" new "Repair fm"; RFK="$(newkey)"
git -C "$RFM" worktree add -q -b task/a "$RF/A" main; T "$RFM" attach --worktree "$RF/A"; commitall "$RF/A" "docs(memory): attach"
git -C "$RFM" merge -q --no-ff -m "attach" task/a
git -C "$RFM" worktree add -q -b task/b "$RF/B" main
T "$RF/A" rule --task "$RFK" "a rule on a"; commitall "$RF/A"; T "$RF/B" rule --task "$RFK" "a rule on b"; commitall "$RF/B"
git -C "$RFM" merge -q --no-ff -m "A" task/a > /dev/null 2>&1; git -C "$RFM" merge -q --no-ff -m "B" task/b > /dev/null 2>&1
git -C "$RFM" checkout -q --ours -- "$TASKS"; git -C "$RFM" add -A; git -C "$RFM" commit -qm "B (ours)" > /dev/null 2>&1
T "$RFM" set --task "$RFK" --spec docs/second-brain/artifacts/specs/2026-01-01-alpha.md
T "$RFM" set --task "$RFK" --status paused; T "$RFM" set --task "$RFK" --owner dev-two
T "$RFM" merge --repair "$RFK"
same "--repair after the frontmatter changed: exit 0, the lost rule back" "0 1" "$RC $(grep -c 'a rule on b' "$(recf "$RFM" "$RFK")")"
has "...the spec set since stays" "$(cat "$(recf "$RFM" "$RFK")")" "spec: docs/second-brain/artifacts/specs/2026-01-01-alpha.md"
has "...the status set since stays" "$(cat "$(recf "$RFM" "$RFK")")" "status: paused"
has "...the owner set since stays" "$(cat "$(recf "$RFM" "$RFK")")" "owner_key: dev-two"

echo "== t_verify_merge_reads_an_unchanged_archive [N5]"
VA="$WORK/va"; mkfx "$VA" || { echo "FAIL: building a fixture"; exit 1; }
VAM="$VA/main"
T "$VAM" new "Stub verify"; VAK="$(newkey)"
T "$VAM" rule "base rule"; T "$VAM" rule "an old rule"; T "$VAM" lift R2 "long ago"
VAF="$(recf "$VAM" "$VAK")"
sed -i.bak "s/lifted $TODAY: long ago/lifted 2026-01-01: long ago/" "$VAF" && rm -f "$VAF.bak"
git -C "$VAM" checkout -q -b task/a; T "$VAM" attach --task "$VAK"; T "$VAM" compact "$VAK"; commitall "$VAM" "docs(memory): compact"
git -C "$VAM" checkout -q -b task/x task/a
sed -i.bak "s|^- ~~R2~~ .*|$(rl R2 "$TODAY" 'the x rule')|" "$VAF" && rm -f "$VAF.bak"; commitall "$VAM" "docs(memory): x"
git -C "$VAM" checkout -q -b task/y task/a
T "$VAM" note --task "$VAK" "a note on y"; commitall "$VAM" "docs(memory): y"
git -C "$VAM" checkout -q task/x
git -C "$VAM" merge -q --no-commit --no-ff task/y > /dev/null 2>&1
git -C "$VAM" show "task/y:$TASKS/$VAK.md" > "$VAF"; git -C "$VAM" add -A; git -C "$VAM" commit -qm "merge y (theirs)" > /dev/null 2>&1
rm -f "$WORK/gitcount/n"
OUT="$(PATH="$WORK/gitcount:$PATH" "$SH" "$TOOL" -C "$VAM" task verify-merge HEAD 2> "$WORK/run.err")"
has "a stub whose archive the merge did not change: its archive read, the lost entry named" "$OUT" "record $VAK lost R2 in"
n="$(wc -l < "$WORK/gitcount/n" | tr -d ' ')"
if [ "$n" -le 9 ]; then ok "...one more cat-file, only because a stub needed its archive (git ran $n times)"; else bad "...git ran $n times"; fi

echo "== t_one_identity_under_two_ids_folds_with_a_close_out_line [N6]"
rec "$WORK/fo.a" "$(rl R1 2026-01-02 base)
$(rl R5 2026-01-05 'run the e2e suite')
"
rec "$WORK/fo.b" "$(rl R1 2026-01-02 base)
$(rl R3 2026-01-05 'run the e2e suite')
"
rep="$(lib "$FM" mrep "$WORK/fo.a" "$WORK/fo.b" "$WORK/fo.m")"
same "ours R5, theirs R3, one entry: R3, once" "R1 R3|1" "$(inforce R "$(cat "$WORK/fo.m")")|$(grep -c 'run the e2e suite' "$WORK/fo.m")"
has "...a Close-out line records R5 is now R3" "$(cat "$WORK/fo.m")" "$DOT renumbered $DOT R5${ARROW}R3"
has "...named: this copy no longer holds R5" "$rep" "gone	R	R5	R3"
lib "$FM" mmx "$WORK/fo.m" "$WORK/fo.a" "$WORK/fo.m2" > /dev/null 2>&1
same "...merging ours again adds no second line" same "$(cmp -s "$WORK/fo.m" "$WORK/fo.m2" && echo same)"
# the allocator never hands R5 out again
FA="$WORK/fa2"; mkfx "$FA" || { echo "FAIL: building a fixture"; exit 1; }
T "$FA/main" new "Allocator"; FAK="$(newkey)"
FAF="$(recf "$FA/main" "$FAK")"
ins "$FAF" "## Task Ground Rules" "$(rl R3 2026-01-05 'run the e2e suite')"
ins "$FAF" "## Close-out" "- 2026-01-06T10:00:00Z $DOT renumbered $DOT R5${ARROW}R3"
T "$FA/main" rule --task "$FAK" "a new rule"
has "a new rule after a fold of R5: R6, never R5 again" "$OUT" "R6: recorded"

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
