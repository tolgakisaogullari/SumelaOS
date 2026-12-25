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
reviewed "the gate" "$(gate "$T" --head)"; clean "the worktree" "$T"

# ---------------------------------------------------------------------------------------------
echo "== t_flow_late_spec_commit"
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
