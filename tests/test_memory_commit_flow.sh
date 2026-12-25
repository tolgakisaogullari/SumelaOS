#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# tests/test_memory_commit_flow.sh - the skills' git sequence from the worktree to the close-out,
# replayed against the review gate (R1-28b) [RQ-01][RT-02][RT-19]: using-git-worktrees Step 3 (the
# attach commit, the spec and plan commit), executing-plans Step 3 (memory commits beside staged
# code), requesting-code-review (review-tree --index), finishing-a-development-branch Steps 2, 4b,
# 5 and 6 with each option. In every case: no memory commit makes the review stale, no R or D line
# is lost, nothing is stashed, and no worktree needs --force.
#
#   t_flow_until_the_code_commit    task decide and docs(memory) commits keep the hash and the
#                                   staged code; the code commit's --head equals the review
#   t_flow_option_1 .. _4           merge; push; keep; discard (also with the memory kept on a
#                                   docs-only branch)
#   t_flow_without_a_record         a branch without a task record
#   t_gate_worktree_review          a --worktree review: the reviewed files staged by path, then the gate
#   t_gate_second_round             fixes restaged, a second report; the newest decides
#   t_gate_moved_base               the merged branch's report on the base, which moved by wiki pages
#                                   or by code; a rebase
#   t_range_of_a_committed_review   the merge-base range holds the code when docs commits are on top
#   t_flow_late_spec_commit         a spec committed after the review makes it stale (what
#                                   finishing Step 2's fallback says), and so does later code
#
# Run from anywhere:  bash tests/test_memory_commit_flow.sh
# Exit 0 = all assertions passed, 1 = a failure (printed above).
# -----------------------------------------------------------------------------
set -uo pipefail
unset CDPATH

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
TOOL="${REVIEW_TREE_TOOL:-$REPO_ROOT/.sumela/skills/using-second-brain/scripts/sumela-wiki.sh}"
# shellcheck source=lib/wiki-fixture.sh
. "$REPO_ROOT/tests/lib/wiki-fixture.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/memory-flow.XXXXXX")" && [ -n "$WORK" ] && [ -d "$WORK" ] || { echo "FAIL: cannot create a temporary directory (mktemp -d)" >&2; exit 1; }
trap 'rm -rf "${WORK:?}"' EXIT
WORK="$(cd "$WORK" && pwd -P)" && [ -n "$WORK" ] || { echo "FAIL: cannot enter the temporary directory" >&2; exit 1; }
mkdir -p "$WORK/tmp"
export TMPDIR="$WORK/tmp"
wf_hermetic_git "$WORK" || { echo "FAIL: wf_hermetic_git"; exit 1; }
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_PREFIX WIKI_PATH SUMELA_SUMMARIES_DIR GIT_LITERAL_PATHSPECS
export XDG_STATE_HOME="$WORK/state"
case "$(uname -s 2>/dev/null)" in MINGW*|MSYS*|CYGWIN*) mkdir -p "$WORK/localappdata"; LOCALAPPDATA="$(cygpath -w "$WORK/localappdata")"; export LOCALAPPDATA ;; esac
SH="${BASH:-bash}"
WK=docs/second-brain/wiki ART=docs/second-brain/artifacts

PASS=0 FAIL=0
ok()   { echo "  PASS  $1"; PASS=$((PASS + 1)); }
bad()  { echo "  FAIL  $1"; FAIL=$((FAIL + 1)); }
same() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (expected '$2', got '$3')"; fi; }
must() { local what="$1"; shift; if "$@" > "$WORK/cmd.log" 2>&1; then ok "$what"; else bad "$what: $(tail -3 "$WORK/cmd.log")"; fi; }
wiki() { local d="$1"; shift; "$SH" "$TOOL" -C "$d" "$@"; }
gate() { wiki "$1" review-tree "$2" 2> "$WORK/gate.err" || cat "$WORK/gate.err"; }
reviewed() { case "$H" in tree:?*) same "$1" "$H" "$2" ;; *) bad "$1 (the review has no hash: $H)" ;; esac; }
# memory <dir> <message> <path>...: the skills' pathspec commit
memory() { local d="$1" m="$2"; shift 2; wf_git "$d" add -- "$@" && WF_TICK=$((WF_TICK + 1)) && wf_git "$d" commit -q -m "docs(memory): $m" -- "$@"; }
# entries <record text>: its R and D lines without markup or what a strike adds
entries() { LC_ALL=C grep -E '^- (~~)?[RD][0-9]+ ' | LC_ALL=C sed -e 's/^- ~~/- /' -e 's/~~.*$//' -e 's/ → .*$//' | LC_ALL=C sort; }
kept() { same "$1" "$ENT" "$(git -C "$2" show "$3:$REC" 2>/dev/null | entries)"; }
status_of() { git -C "$1" show "$2:$REC" 2>/dev/null | sed -n 's/^status: //p' | head -1; }
clean() { same "$1: nothing uncommitted" "" "$(git -C "$2" status --porcelain)"; same "$1: nothing stashed" "" "$(git -C "$2" stash list)"; }

# report <dir> <mode> <round> <verdict>: Step 6c's file in the main checkout; H is the hash taken with the diff
RN=0
report() {
  H="$(gate "$1" "$2")"; RN=$((RN + 1))
  wf_write "$M/.sumela/reviews/2026-01-30T10-$(printf '%02d' "$RN")-00Z-x.md" "---
reviewed_state: $H
branch: $(git -C "$1" rev-parse --abbrev-ref HEAD)
round: $3
verdict: $4
---"
}
# checks <dir> <mode>: review-report.md's checks 1, 2 and 4: MATCH <round>, STALE, NO REPORT or VERDICT <v>.
# On the base: the reports of the branch the newest first-parent merge commit names, and the base's own
# written since (numbered above MG, the reports there were at the merge).
MG=0
checks() {
  local b f="" r now own=""
  b="$(git -C "$1" rev-parse --abbrev-ref HEAD)"
  [ "$b" != main ] || own=main b="$(git -C "$1" log -1 --merges --first-parent --format=%s | sed -n "s/^Merge branch '\\([^']*\\)'.*/\\1/p")"
  for r in "$M/.sumela/reviews"/*.md; do
    if grep -qxF "branch: $b" "$r" 2> /dev/null; then f="$r"
    elif [ -n "$own" ] && grep -qxF "branch: $own" "$r" 2> /dev/null; then now="${r##*T10-}"; [ "$((10#${now%%-*}))" -le "$MG" ] || f="$r"; fi
  done
  [ -n "$b" ] && [ -n "$f" ] || { echo "NO REPORT"; return; }
  now="$(gate "$1" "$2")"
  case "$now" in tree:?*) ;; *) echo STALE; return ;; esac
  grep -qxF "reviewed_state: $now" "$f" || { echo STALE; return; }
  r="$(sed -n 's/^verdict: //p' "$f")"; [ "$r" = Yes ] || { echo "VERDICT $r"; return; }
  echo "MATCH $(sed -n 's/^round: //p' "$f")"
}
# plain <name>: a fixture without a task, its worktree on feat/flow
plain() {
  wf_build "$WORK/$1" > "$WORK/fx.log" 2>&1 || { bad "the fixture: $(tail -3 "$WORK/fx.log")"; exit 1; }
  M="$WF_MAIN" T="$WORK/$1/wt-flow"; printf '.sumela/reviews/\n' >> "$M/.git/info/exclude"
  must "$1: git worktree add" wf_git "$M" worktree add -q "$T" -b feat/flow
}
code() { WF_TICK=$((WF_TICK + 1)); wf_git "$1" commit -q -m "$2" || bad "commit: $2"; }

# start <name>: a fixture, a task made on main with an untracked spec and plan, its worktree, the
# setup commits, staged code and the review's hash H
start() {
  local f="$ART/specs/2026-01-20-flow-design.md" p="$ART/plans/2026-01-21-flow-plan.md"
  wf_build "$WORK/$1" > "$WORK/fx.log" 2>&1 || { bad "the fixture: $(tail -3 "$WORK/fx.log")"; exit 1; }
  M="$WF_MAIN" T="$WORK/$1/wt-flow"
  git -C "$M" config sumela.devKey dev-one; git -C "$M" config user.name Fixture; git -C "$M" config user.email fixture@example.com
  wf_write "$M/$f" '# Flow design'; wf_write "$M/$p" '# Flow plan'
  must "$1: task new on the base" wiki "$M" task new "Flow task" --spec "$f" --plan "$p"
  REC="$(git -C "$M" ls-files -o -- "$WK/_tasks")"; K="${REC##*/}"; K="${K%.md}"
  must "$1: git worktree add" wf_git "$M" worktree add -q "$T" -b feat/flow
  must "$1: task attach --worktree" wiki "$M" task attach --task "$K" --worktree "$T"
  must "$1: ...committed by path" memory "$T" "attach $K" "$REC"
  # The user's yes: the spec and plan are committed at the start, not after the review.
  mkdir -p "$T/$ART/specs" "$T/$ART/plans" && mv "$M/$f" "$T/$f" && mv "$M/$p" "$T/$p"
  must "$1: the spec and plan, before any code" eval 'wf_git "$T" add -- "'"$f"'" "'"$p"'" && wf_git "$T" commit -q -m "docs: spec and plan of $K" -- "'"$f"'" "'"$p"'"'
  must "$1: a rule" wiki "$T" task rule --task "$K" "keep the export format"
  must "$1: a decision" wiki "$T" task decide --task "$K" "write the export in one pass" --by user
  must "$1: another rule" wiki "$T" task rule --task "$K" "no new dependency"
  must "$1: ...lifted" wiki "$T" task lift --task "$K" R2 "the user allowed one"
  must "$1: the memory commit" memory "$T" "$K" "$REC"
  wf_write "$T/src/flow.txt" 'flow'; printf 'flow\n' >> "$T/src/alpha.txt" 2>/dev/null
  wf_git "$T" add -- src; H="$(gate "$T" --index)"
}
# ship: the reviewed code is committed
ship() { WF_TICK=$((WF_TICK + 1)); must "the code commit" wf_git "$T" commit -q -m "feat: flow"; reviewed "...the gate after it: --head equals the review" "$(gate "$T" --head)"; }
# close_out <dir> <what>: the summary, the wiki pages, the index: finishing Step 4b parts B and C
close_out() {
  local s="$WK/session-summaries/2026-01-22-flow.md"
  wf_write "$1/$s" "# Summary of $2"; printf '\n## [2026-01-22] code-commit | feat/flow\n' >> "$1/$WK/_LOG.md"; printf '\n- row\n' >> "$1/$WK/_SEARCH_INDEX.md"
  mkdir -p "$1/$WK/_improvement-queue"; printf 'status: pending\n' > "$1/$WK/_improvement-queue/IMP-2026-01-22-a.md"
  PATHS=("$s" "$WK/_LOG.md" "$WK/_SEARCH_INDEX.md" "$WK/_improvement-queue/IMP-2026-01-22-a.md")
}
snapshot() { ENT="$(entries < "$T/$REC")"; [ "$(printf '%s\n' "$ENT" | grep -c .)" -ge 3 ] || bad "the record holds fewer than three entries"; }

# ---------------------------------------------------------------------------------------------
echo "== t_flow_until_the_code_commit"
start opt1
staged="$(git -C "$T" diff --cached)"
must "a decision recorded after the review" wiki "$T" task decide --task "$K" "retry the export twice" --by user
reviewed "...in the working tree: --index still equals the review" "$(gate "$T" --index)"
must "...its docs(memory) commit" memory "$T" "$K" "$REC"
reviewed "...committed: still equal" "$(gate "$T" --index)"
same "...and the staged code is still staged, unchanged" "$staged" "$(git -C "$T" diff --cached)"
same "...the memory commit holds the record only" "$REC" "$(git -C "$T" show --name-only --format= HEAD)"
must "a focus line" wiki "$T" team focus "finishing the flow"
memory "$T" focus "$WK/_team" || bad "the focus commit"
reviewed "...a focus file: still equal" "$(gate "$T" --index)"
ship; snapshot

echo "== t_flow_option_1"
must "task close" wiki "$T" task close "$K"; close_out "$T" option1
must "...task session" wiki "$T" task session --task "$K" "${PATHS[0]}"
must "...team focus --clear" wiki "$T" team focus --clear
must "one memory commit: the record, the wiki pages, the focus file" memory "$T" "close-out $K" "$REC" "$WK/_team" "${PATHS[@]}"
clean "after the close-out" "$T"
reviewed "the close-out leaves the review current" "$(gate "$T" --head)"
must "merge into the base" wf_git "$M" merge -q --no-edit feat/flow
must "git worktree remove, without --force" git -C "$M" worktree remove "$T"
must "git branch -d" git -C "$M" branch -d feat/flow
kept "every R and D line is on the base" "$M" main; same "...the record is done" "done" "$(status_of "$M" main)"
reviewed "the shipping gate on the base" "$(gate "$M" --head)"; clean "the base" "$M"

echo "== t_flow_option_2"
start opt2; ship; snapshot
must "task close" wiki "$T" task close "$K"; close_out "$T" option2
must "the close-out commit" memory "$T" "close-out $K" "$REC" "${PATHS[@]}"; c="$(git -C "$T" rev-parse HEAD)"
must "git push" wf_git "$T" push -q -u origin feat/flow
must "the close-out is in what was pushed" git -C "$WF_ORIGIN" merge-base --is-ancestor "$c" feat/flow
kept "every R and D line was pushed" "$WF_ORIGIN" feat/flow; reviewed "the gate" "$(gate "$T" --head)"; clean "the worktree" "$T"

echo "== t_flow_option_3"
start opt3; ship; snapshot
must "task set --status paused" wiki "$T" task set --task "$K" --status paused
must "its memory commit" memory "$T" "close-out $K" "$REC"
same "the record is paused" paused "$(status_of "$T" feat/flow)"; kept "every R and D line is there" "$T" feat/flow
same "...and nothing else changed" "$REC" "$(git -C "$T" show --name-only --format= HEAD)"
reviewed "the gate" "$(gate "$T" --head)"; clean "the worktree" "$T"

echo "== t_flow_option_4"
start opt4; ship; snapshot
must "task close --abandoned" wiki "$T" task close "$K" --abandoned
must "its memory commit, before the branch goes" memory "$T" "close-out $K" "$REC"
same "the record is abandoned" abandoned "$(status_of "$T" feat/flow)"; kept "every R and D line is there" "$T" feat/flow; clean "the worktree" "$T"
must "git worktree remove, without --force" git -C "$M" worktree remove "$T"
must "git branch -D" git -C "$M" branch -D feat/flow

echo "== t_flow_option_4 with the memory kept on a docs-only branch"
start opt4k; ship; snapshot
must "git switch -c docs/memory-flow main" wf_git "$T" switch -q -c docs/memory-flow main
must "task attach --copy" wiki "$T" task attach --task "$K" --copy feat/flow
must "task merge --from" wiki "$T" task merge --task "$K" --from feat/flow
must "task close --abandoned" wiki "$T" task close "$K" --abandoned
must "its memory commit" memory "$T" "close-out $K" "$REC"
same "the branch holds the record only" "$REC" "$(git -C "$T" diff --name-only main docs/memory-flow)"
clean "the worktree" "$T"
must "git worktree remove, without --force" git -C "$M" worktree remove "$T"
must "git branch -D" git -C "$M" branch -D feat/flow
kept "every R and D line survives the branch" "$M" docs/memory-flow; same "...abandoned" abandoned "$(status_of "$M" docs/memory-flow)"

# ---------------------------------------------------------------------------------------------
echo "== t_flow_without_a_record"
wf_build "$WORK/norec" > "$WORK/fx.log" 2>&1 || { bad "the fixture"; exit 1; }
M="$WF_MAIN" T="$WORK/norec/wt-flow"
must "git worktree add" wf_git "$M" worktree add -q "$T" -b feat/flow
wf_write "$T/src/flow.txt" flow; wf_git "$T" add -- src; H="$(gate "$T" --index)"; ship
close_out "$T" norecord; must "the memory commit" memory "$T" "close-out feat/flow" "${PATHS[@]}"
reviewed "the gate" "$(gate "$T" --head)"; clean "the worktree" "$T"; HN="$H"

# ---------------------------------------------------------------------------------------------
echo "== t_gate_worktree_review"
plain wtrev; wf_write "$T/src/flow.txt" flow; printf 'x\n' >> "$T/.gitignore"
report "$T" --worktree 1 Yes
same "nothing staged: the gate is stale" STALE "$(checks "$T" --index)"
wf_git "$T" add -- .gitignore; same "...a part of the reviewed files: stale" STALE "$(checks "$T" --index)"
wf_git "$T" add -- src/flow.txt; same "...exactly the reviewed files: current" "MATCH 1" "$(checks "$T" --index)"
printf 'evil\n' >> "$T/src/flow.txt"; wf_git "$T" add -- src/flow.txt; printf 'flow\n' > "$T/src/flow.txt"
reviewed "other content staged behind the reviewed file: --worktree cannot tell" "$(gate "$T" --worktree)"
same "...--index can" STALE "$(checks "$T" --index)"
wf_git "$T" add -- src/flow.txt; code "$T" "feat: flow"; same "...and after the commit: --head" "MATCH 1" "$(checks "$T" --head)"
wf_write "$T/notes.txt" scratch; wf_write "$T/src/two.txt" two; wf_git "$T" add -- src/two.txt; report "$T" --index 2 Yes
code "$T" "feat: two"; same "a file that is not committed: staged by path and reviewed with --index" "MATCH 2" "$(checks "$T" --head)"

echo "== t_gate_second_round"
plain rounds; wf_write "$T/src/flow.txt" flow; wf_git "$T" add -- src; report "$T" --index 1 Yes; H1="$H"
printf 'fix\n' >> "$T/src/flow.txt"; wf_git "$T" add -- src/flow.txt; same "a fix restaged: round 1 is stale" STALE "$(checks "$T" --index)"
report "$T" --index 2 Yes; same "...round 2 is the newest" "MATCH 2" "$(checks "$T" --index)"
report "$T" --index 3 "With fixes"; same "...a later round that lowers the verdict decides" "VERDICT With fixes" "$(checks "$T" --index)"
printf 'flow\n' > "$T/src/flow.txt"; wf_git "$T" add -- src/flow.txt; H="$H1"
reviewed "the tree goes back to round 1" "$(gate "$T" --index)"; same "...an older report that matches is not used" STALE "$(checks "$T" --index)"

echo "== t_gate_moved_base"
plain moved; wf_write "$T/src/flow.txt" flow; wf_git "$T" add -- src; report "$T" --index 1 Yes; code "$T" "feat: flow"
same "the base before the merge has no report of its own" "NO REPORT" "$(checks "$M" --head)"
printf '\n- a row\n' >> "$M/$WK/_LOG.md"; memory "$M" "log" "$WK/_LOG.md" || bad "the base's memory commit"
must "merge into a base that moved by wiki pages" wf_git "$M" merge -q --no-ff --no-edit feat/flow
MG=$RN; same "...the merged branch's report holds" "MATCH 1" "$(checks "$M" --head)"
report "$M" --head 2 No; same "...a newer No on the base goes before its Yes" "VERDICT No" "$(checks "$M" --head)"
printf 'other\n' > "$M/src.txt"; wf_git "$M" add -- src.txt; code "$M" "feat: other"; same "code on the base after it: stale" STALE "$(checks "$M" --head)"
report "$M" --head 3 Yes; same "...and the new review on the base ends it" "MATCH 3" "$(checks "$M" --head)"
plain moved2; wf_write "$T/src/flow.txt" flow; wf_git "$T" add -- src; report "$T" --index 1 Yes; code "$T" "feat: flow"
printf 'other\n' > "$M/src.txt"; wf_git "$M" add -- src.txt; code "$M" "feat: other"
must "merge into a base that moved by code" wf_git "$M" merge -q --no-ff --no-edit feat/flow; same "...stale" STALE "$(checks "$M" --head)"
must "rebase onto it" wf_git "$T" rebase -q main~1; same "...stale too" STALE "$(checks "$T" --head)"

echo "== t_range_of_a_committed_review"
plain range; wf_write "$T/src/flow.txt" flow; wf_git "$T" add -- src; code "$T" "feat: flow"; close_out "$T" range; memory "$T" "close-out" "${PATHS[@]}" || bad "the memory commit"
same "HEAD~1..HEAD holds no code" "" "$(git -C "$T" diff --name-only HEAD~1 HEAD -- . ":!$WK")"
same "the merge-base range holds it" src/flow.txt "$(git -C "$T" diff --name-only "$(git -C "$T" merge-base HEAD main)" HEAD -- . ":!$WK")"
same "...and its numstat, for changed_lines" "1 0 src/flow.txt" "$(git -C "$T" diff --numstat "$(git -C "$T" merge-base HEAD main)" HEAD -- src | tr '\t' ' ')"
report "$T" --head 1 Yes; same "...a review of commits: --head" "MATCH 1" "$(checks "$T" --head)"
# A hook that rewrites files on commit: the comparison right after the commit finds it.
printf 'more\n' >> "$T/src/flow.txt"; wf_git "$T" add -- src; report "$T" --index 2 Yes
mkdir -p "$WORK/hooks"; printf '#!/bin/sh\nprintf "hook\\n" >> src/flow.txt; git add src/flow.txt\n' > "$WORK/hooks/pre-commit"; chmod +x "$WORK/hooks/pre-commit"
same "the gate before the commit" "MATCH 2" "$(checks "$T" --index)"; must "a commit whose hook rewrites a file" wf_git "$T" -c core.hooksPath="$WORK/hooks" commit -q -m "feat: more"
same "...--head right after it: stale" STALE "$(checks "$T" --head)"

# ---------------------------------------------------------------------------------------------
echo "== t_flow_late_spec_commit"
T="$WORK/norec/wt-flow"; H="$HN"
wf_write "$T/$ART/specs/2026-01-23-late.md" '# Late'
reviewed "an untracked spec leaves --head as it is" "$(gate "$T" --head)"
wf_git "$T" add -- "$ART" && wf_git "$T" commit -q -m "docs: spec" -- "$ART" || bad "the late commit"
L="$(gate "$T" --head)"; case "$L" in "$H") bad "a spec committed after the review left it current" ;; tree:?*) ok "a spec committed after the review makes it stale" ;; *) bad "no hash: $L" ;; esac
printf 'more\n' >> "$T/src/flow.txt"; wf_git "$T" commit -qam "fix: more"
L2="$(gate "$T" --head)"; case "$L2" in "$H"|"$L") bad "code committed after the review left it current" ;; tree:?*) ok "code committed after the review makes it stale" ;; *) bad "no hash: $L2" ;; esac
same "no temporary file is left" "" "$(ls -A "$TMPDIR")"

echo ""
echo "test_memory_commit_flow.sh: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
