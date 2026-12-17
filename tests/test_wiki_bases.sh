#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# tests/test_wiki_bases.sh - sumela-wiki bases (R1-17) and the shared ref helpers of
# lib/wiki-bases.sh. Twin suite: tests/test_wiki_bases.ps1 (the PowerShell twins, byte for byte).
#
#   t_detect_gitflow_two_bases_ordered        develop and main proposed, ordered by containment,
#                                             with and without back-merges; a synced feature is not
#   t_detect_nothing_qualifies                stdout empty, the reason on stderr, exit 0
#   t_fallback_chain                          origin/HEAD, origin/main, origin/master, the local default
#                                             branch (init.defaultBranch, main, master), none; a missing
#                                             configured ref is skipped with a notice
#   t_nearest_base_on_stacked_branch          fewest commits in <base>..HEAD; ties in configured order
#   t_base_checkout_uses_first                a base's branch (by name or upstream), detached HEAD
#   t_write_rejects_unknown_ref               --write validates every name, changes nothing on refusal
#   t_shallow_clone_degrades_with_note        --show and --detect run, with the shallow notice
#   t_ahead_behind_fallback_without_git_241   a git that rejects %(ahead-behind:...): rev-list --count
#   t_detect_at_most_10_on_scale_fixture      ~1,300 refs and 12 extra merge targets: 10 proposed,
#                                             one for-each-ref and one rev-list; timings [RU-I12]
#   t_helpers_load_once_no_side_effects       sourcing prints nothing; wiki_bases_load once; dedupe;
#                                             at most 10; malformed names skipped
#   t_candidate_refs_bases_first_each_once    the bases first, each ref once, merged into no base
#   t_candidate_refs_30_days_and_40           the date cut and the 40-ref cut
#   t_copy_sources_and_all_copies             worktree copies first, then refs; only file text, CRs,
#                                             BOMs, no final newline, NUL, a tree, a missing path;
#                                             an install in a subdirectory
#   t_usage_and_refusals                      exit 2 and 3 cases
#
# Every case builds its own throwaway repositories under one temporary directory; the state base
# is redirected into it. The CI "windows" job also runs this suite under Git Bash
# (tests/run-gitbash-fixtures.sh).
#
# Run from anywhere:  bash tests/test_wiki_bases.sh
# Exit 0 = all assertions passed, 1 = a failure (printed above).
# -----------------------------------------------------------------------------
set -uo pipefail
unset CDPATH

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
TOOL_DIR="$REPO_ROOT/.sumela/skills/using-second-brain/scripts"
TOOL="$TOOL_DIR/sumela-wiki.sh"
for f in "$TOOL" "$TOOL_DIR/lib/wiki-common.sh" "$TOOL_DIR/lib/wiki-bases.sh"; do
  [ -f "$f" ] || { echo "FAIL: $f missing"; exit 1; }
done
# shellcheck source=lib/wiki-scale-fixture.sh
. "$REPO_ROOT/tests/lib/wiki-scale-fixture.sh"       # also sources wiki-fixture.sh
# shellcheck source=lib/wiki-bases-fixture.sh
. "$REPO_ROOT/tests/lib/wiki-bases-fixture.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/wiki-bases.XXXXXX")" && [ -n "$WORK" ] && [ -d "$WORK" ] || { echo "FAIL: cannot create a temporary directory (mktemp -d)" >&2; exit 1; }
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
# gp <path>: a path as git prints it (Git for Windows: C:/..., not /c/...)
gp() { if [ "$ON_WINDOWS" = true ]; then cygpath -m "$1"; else printf '%s' "$1"; fi; }       # the tool runs under the shell running this suite (bash 3.2 on macOS)

# run <tool args>...: sets OUT, ERR and RC
run() { OUT="$("$SH" "$TOOL" "$@" 2> "$WORK/run.err")"; RC=$?; ERR="$(cat "$WORK/run.err")"; }
# lib <dir> <command>...: runs <command> in a subshell in <dir> with lib/wiki-common.sh and
# lib/wiki-bases.sh loaded and anchored there, as the dispatcher sets a module up
lib() {
  local d="$1"; shift
  ( cd "$d" || exit 99
    WIKI_TOOL_DIR="$TOOL_DIR" WIKI_TOOL_ROOT="$REPO_ROOT" WIKI_TOOL="$TOOL" WIKI_SUB=test
    # shellcheck source=../.sumela/skills/using-second-brain/scripts/lib/wiki-common.sh
    . "$TOOL_DIR/lib/wiki-common.sh"
    # shellcheck source=../.sumela/skills/using-second-brain/scripts/lib/wiki-bases.sh
    . "$TOOL_DIR/lib/wiki-bases.sh"
    wiki_anchor ""
    "$@" )
}
line() { printf '%s\n' "$2" | sed -n "${1}p"; }
# ms: milliseconds since 1970 (perl ships with macOS, Linux and Git for Windows; else whole seconds)
ms() { perl -MTime::HiRes=time -e 'printf "%d\n", time * 1000' 2>/dev/null || echo $(( $(date +%s) * 1000 )); }
cfg() { git -C "$1" config --local --get sumela.baseRefs; }
refs_snapshot() { git -C "$1" for-each-ref --format='%(refname) %(objectname)'; }
mkrepo() {  # <dir>: a repository holding .sumela/ and a wiki page, one commit on main
  mkdir -p "$1/.sumela" "$1/docs/second-brain/wiki" && git init -q -b main "$1" &&
    git -C "$1" config user.email fixture@example.com && git -C "$1" config user.name Fixture &&
    git -C "$1" config commit.gpgsign false && mkdir -p "$1/.git/fx-no-hooks" &&
    git -C "$1" config core.hooksPath "$1/.git/fx-no-hooks" &&
    printf '0.20.0\n' > "$1/.sumela/VERSION" && printf '# Log\n' > "$1/docs/second-brain/wiki/_LOG.md" &&
    git -C "$1" add -A && git -C "$1" commit -qm init
}
# put_blob <repo> <ref> <path from the top> <printf format>: a commit on <ref> (its parent: <ref>'s
# commit) whose tree adds <path> with exactly those bytes; nothing in a work tree changes
put_blob() {
  local r="$1" ref="$2" p="$3" fmt="$4" blob tree commit idx="$WORK/put-index"
  blob="$(printf "$fmt" | git -C "$r" hash-object -w --stdin)" &&
    rm -f "$idx" && GIT_INDEX_FILE="$idx" git -C "$r" read-tree "$ref" &&
    GIT_INDEX_FILE="$idx" git -C "$r" update-index --add --cacheinfo "100644,$blob,$p" &&
    tree="$(GIT_INDEX_FILE="$idx" git -C "$r" write-tree)" &&
    commit="$(GIT_AUTHOR_NAME=Fixture GIT_AUTHOR_EMAIL=fixture@example.com GIT_COMMITTER_NAME=Fixture GIT_COMMITTER_EMAIL=fixture@example.com \
      git -C "$r" commit-tree "$tree" -p "$ref" -m "put $p")" &&
    git -C "$r" update-ref "$ref" "$commit"
}
# a git wrapper first on PATH: logs each call's arguments to <dir>/git.log; with GITW_NO_AB set,
# a call naming %(ahead-behind:...) fails as git before 2.41 does
REAL_GIT="$(command -v git)"
GITW="$WORK/gitw"; mkdir -p "$GITW"
cat > "$GITW/git" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >> "$GITW/git.log"
if [ -n "\${GITW_NO_AB:-}" ]; then
  for a in "\$@"; do case "\$a" in *ahead-behind*) echo "fatal: unknown field name: ahead-behind:HEAD" >&2; exit 128 ;; esac; done
fi
exec "$REAL_GIT" "\$@"
EOF
chmod +x "$GITW/git"

# ---------------------------------------------------------------------------------------------
echo "== t_detect_gitflow_two_bases_ordered"
if wbf_gitflow "$WORK/gfy" yes > "$WORK/gfy.log" 2>&1; then ok "a git-flow history with back-merges"; else bad "wbf_gitflow yes: $(tail -3 "$WORK/gfy.log")"; fi
G="$WBF_MAIN"
same "develop's first-parent line holds 23 merges, main's 11" "23 11" \
  "$(git -C "$G" rev-list --first-parent --merges --count refs/remotes/origin/develop) $(git -C "$G" rev-list --first-parent --merges --count refs/remotes/origin/main)"
same "the synced feature's first-parent line holds 11 merges, 10 of them develop's (literal counting would propose it)" 11 \
  "$(git -C "$G" rev-list --first-parent --merges --count refs/remotes/origin/feature/open-sync)"
before="$(refs_snapshot "$G")"
run -C "$G" bases --detect
same "--detect exits 0" 0 "$RC"
same "with back-merges develop holds main's tip: origin/develop first" "origin/develop origin/main" "$OUT"
same "…and prints nothing on stderr" "" "$ERR"
hasnt "a feature that merged develop into itself is not proposed" "$OUT" "open-sync"
same "--detect changes no ref" "$before" "$(refs_snapshot "$G")"
same "…nor the config" "" "$(cfg "$G")"
same "…nor the work tree" "" "$(git -C "$G" status --porcelain)"
if wbf_gitflow "$WORK/gfn" no > "$WORK/gfn.log" 2>&1; then ok "a git-flow history without back-merges"; else bad "wbf_gitflow no: $(tail -3 "$WORK/gfn.log")"; fi
run -C "$WBF_MAIN" bases --detect
same "without back-merges main holds develop's tip: origin/main first" "origin/main origin/develop" "$OUT"
# A local branch named like a proposed remote ref: the full name, so --write cannot mistake it.
git -C "$WBF_MAIN" branch -q --no-track origin/develop refs/remotes/origin/develop
run -C "$WBF_MAIN" bases --detect
same "a ref whose short name is also a local branch prints in full" "origin/main refs/remotes/origin/develop" "$OUT"
run -C "$WBF_MAIN" bases --write "$OUT"
same "…and --write takes the line as printed" "0 sumela.baseRefs: origin/main refs/remotes/origin/develop" "$RC $OUT"

# ---------------------------------------------------------------------------------------------
echo "== t_detect_nothing_qualifies"
if wf_build "$WORK/fx" > "$WORK/fx.log" 2>&1; then ok "the small fixture"; else bad "wf_build: $(tail -3 "$WORK/fx.log")"; fi
F="$WF_MAIN" FB="$WF_WT_BETA" FG="$WF_WT_GAMMA"
run -C "$F" bases --detect
same "exit 0, stdout empty" "0 " "$RC $OUT"
has "stderr says why and what to do" "$ERR" "no remote-tracking ref was the first-parent target of 10 or more merges in the last 90 days"

# ---------------------------------------------------------------------------------------------
echo "== t_fallback_chain"
R="$WORK/fc"; mkrepo "$R" || bad "mkrepo"
c="$(git -C "$R" rev-parse HEAD)"
git -C "$R" update-ref refs/remotes/origin/main "$c" && git -C "$R" update-ref refs/remotes/origin/master "$c" &&
  git -C "$R" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main || bad "the remote refs"
run -C "$R" bases --show
same "--show: four lines, exit 0" "4 0" "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ') $RC"
same "configured: none" "configured: none (sumela.baseRefs is not set; bases --detect proposes a list)" "$(line 1 "$OUT")"
same "the whole chain, in order" "fallback: origin/HEAD (= origin/main), origin/main, origin/master, main (the local default branch)" "$(line 2 "$OUT")"
same "origin/HEAD first" "bases: origin/HEAD (the fallback chain)" "$(line 3 "$OUT")"
same "the globals" "fallback|refs/remotes/origin/main|origin/HEAD|refs/remotes/origin/main" \
  "$(lib "$R" eval 'wiki_bases_load && printf "%s|%s|%s|%s" "$BASE_SOURCE" "$BASE_REFS" "$BASE_NAMES" "$FIRST_BASE"')"
git -C "$R" symbolic-ref -d refs/remotes/origin/HEAD
run -C "$R" bases --show
same "no origin/HEAD: origin/main" "bases: origin/main (the fallback chain)|fallback: origin/HEAD (missing), origin/main, origin/master, main (the local default branch)" "$(line 3 "$OUT")|$(line 2 "$OUT")"
git -C "$R" update-ref -d refs/remotes/origin/main
run -C "$R" bases --show
same "no origin/main: origin/master" "bases: origin/master (the fallback chain)" "$(line 3 "$OUT")"
git -C "$R" update-ref -d refs/remotes/origin/master
run -C "$R" bases --show
same "no remote ref: the local default branch" "bases: main (the fallback chain)|refs/heads/main" \
  "$(line 3 "$OUT")|$(lib "$R" eval 'wiki_bases_load && printf "%s" "$FIRST_BASE"')"
git -C "$R" branch trunk && git -C "$R" config --local init.defaultBranch trunk
run -C "$R" bases --show
same "init.defaultBranch names the local default branch" "bases: trunk (the fallback chain)|fallback: origin/HEAD (missing), origin/main (missing), origin/master (missing), trunk (the local default branch)" "$(line 3 "$OUT")|$(line 2 "$OUT")"
git -C "$R" config --local init.defaultBranch nowhere
run -C "$R" bases --show
same "…and when that branch does not exist, main" "bases: main (the fallback chain)" "$(line 3 "$OUT")"
git -C "$R" config --local --unset init.defaultBranch; git -C "$R" branch -q -m main work; git -C "$R" branch -q -D trunk
run -C "$R" bases --show
same "no fallback ref at all" "bases: none (no configured base and no fallback ref)|HEAD: work -> none (no base)|0" "$(line 3 "$OUT")|$(line 4 "$OUT")|$RC"
same "…and no base for HEAD" "1|" "$(lib "$R" wiki_head_base > "$WORK/hb.out"; echo "$?|$(cat "$WORK/hb.out")")"
git -C "$R" branch -q -m work main; git -C "$R" update-ref refs/remotes/origin/main "$c"
git -C "$R" config --local sumela.baseRefs "origin/gone origin/main"
run -C "$R" bases --show
same "a configured ref that is gone is skipped" "bases: origin/main (sumela.baseRefs; skipped: origin/gone)" "$(line 3 "$OUT")"
has "…with a notice" "$ERR" "notice: sumela.baseRefs names origin/gone, which is not a branch here (deleted, pruned, or not fetched yet); it is skipped"
git -C "$R" config --local sumela.baseRefs "origin/gone"
run -C "$R" bases --show
same "every configured ref gone: the fallback chain" "configured: origin/gone|bases: origin/main (the fallback chain; skipped: origin/gone)|0" "$(line 1 "$OUT")|$(line 3 "$OUT")|$RC"
git -C "$R" config --local sumela.baseRefs " "
run -C "$R" bases --show
same "an empty value" "configured: none (sumela.baseRefs is empty)" "$(line 1 "$OUT")"
git -C "$R" config --global sumela.baseRefs "origin/main" 2>/dev/null; git -C "$R" config --local --unset sumela.baseRefs
run -C "$R" bases --show
same "a global sumela.baseRefs is not read (the setting is per clone)" "configured: none (sumela.baseRefs is not set; bases --detect proposes a list)" "$(line 1 "$OUT")"
git config --global --unset sumela.baseRefs

# ---------------------------------------------------------------------------------------------
echo "== t_nearest_base_on_stacked_branch"
git -C "$F" config --local sumela.baseRefs "origin/main origin/develop"
wf_git "$F" worktree add -q -b feature/stack "$WORK/wt-stack" feature/beta-export && wf_write "$WORK/wt-stack/src/stack.txt" stack &&
  wf_commit "$WORK/wt-stack" "feat: stacked on beta" || bad "the stacked branch"
run -C "$WORK/wt-stack" bases --show
same "a branch stacked on a feature of develop: develop is nearest" \
  "HEAD: feature/stack -> origin/develop (the nearest base; commits in <base>..HEAD: origin/main 6, origin/develop 2)" "$(line 4 "$OUT")"
same "wiki_head_base prints the full refname" "refs/remotes/origin/develop" "$(lib "$WORK/wt-stack" wiki_head_base)"
same "…and the globals say how" "nearest false origin/develop refs/heads/feature/stack" \
  "$(lib "$WORK/wt-stack" eval 'wiki_head_base_find && printf "%s %s %s %s" "$HEAD_BASE_HOW" "$HEAD_ON_BASE" "$HEAD_BASE_NAME" "$HEAD_REF"')"
run -C "$FG" bases --show
same "a tie (gamma, cut from main, which develop holds): the first configured" \
  "HEAD: fix/gamma-timeout -> origin/main (the nearest base; commits in <base>..HEAD: origin/main 1, origin/develop 1)" "$(line 4 "$OUT")"
git -C "$F" config --local sumela.baseRefs "origin/develop origin/main"
run -C "$FG" bases --show
same "…reversed configuration, reversed choice" \
  "HEAD: fix/gamma-timeout -> origin/develop (the nearest base; commits in <base>..HEAD: origin/develop 1, origin/main 1)" "$(line 4 "$OUT")"
run -C "$WORK/wt-stack" bases --show
same "the stacked branch still finds develop" "origin/develop" "$(line 4 "$OUT" | sed 's/^HEAD: [^ ]* -> \([^ ]*\) .*/\1/')"

# ---------------------------------------------------------------------------------------------
echo "== t_base_checkout_uses_first"
git -C "$F" config --local sumela.baseRefs "origin/main origin/develop"
wf_git "$F" worktree add -q "$WORK/wt-dev" develop || bad "a worktree on develop"
run -C "$WORK/wt-dev" bases --show
same "develop (a base by name): the first base, not the nearest" "HEAD: develop -> origin/main (a base checkout: the first base)" "$(line 4 "$OUT")"
same "…HEAD_ON_BASE" "true base-checkout" "$(lib "$WORK/wt-dev" eval 'wiki_head_base_find && printf "%s %s" "$HEAD_ON_BASE" "$HEAD_BASE_HOW"')"
git -C "$F" branch -q --track integration refs/remotes/origin/develop && wf_git "$F" worktree add -q "$WORK/wt-int" integration || bad "a branch tracking develop"
run -C "$WORK/wt-int" bases --show
same "a branch whose upstream is a base" "HEAD: integration -> origin/main (a base checkout: the first base)" "$(line 4 "$OUT")"
wf_git "$F" worktree add -q --detach "$WORK/wt-det" feature/beta-export || bad "a detached worktree"
run -C "$WORK/wt-det" bases --show
same "a detached HEAD: the first base" "HEAD: detached -> origin/main (a detached HEAD: the first base)" "$(line 4 "$OUT")"
run -C "$F" bases --show
same "the main checkout on main" "HEAD: main -> origin/main (a base checkout: the first base)" "$(line 4 "$OUT")"

# ---------------------------------------------------------------------------------------------
echo "== t_write_rejects_unknown_ref"
W="$WORK/wr"; mkrepo "$W" || bad "mkrepo"
c="$(git -C "$W" rev-parse HEAD)"
for b in main develop release/one; do git -C "$W" update-ref "refs/remotes/origin/$b" "$c"; done
git -C "$W" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
run -C "$W" bases --write "origin/main origin/nope"
same "an unknown ref: exit 3" 3 "$RC"
has "…naming it" "$ERR" "no branch here is named origin/nope"
same "…nothing written" "" "$(cfg "$W")"
run -C "$W" bases --write "origin/HEAD origin/main"
same "two names for one branch: exit 3, nothing written" "3 " "$RC $(cfg "$W")"
for a in "" "a*b" "origin/main origin/main" "refs/tags/v1" "origin/x..y" "-x"; do
  run -C "$W" bases --write "$a"
  same "--write '$a': exit 2, nothing written" "2 " "$RC $(cfg "$W")"
done
run -C "$W" bases --write
same "--write with no name: exit 2" 2 "$RC"
run -C "$W" bases --write "r1 r2 r3 r4 r5 r6 r7 r8 r9 r10 r11"
same "more than 10: exit 2" 2 "$RC"
run -C "$W" bases --write "origin/release/one   origin/main"
same "valid names: written as given, in order, one space apart" "0|sumela.baseRefs: origin/release/one origin/main|origin/release/one origin/main" "$RC|$OUT|$(cfg "$W")"
git -C "$W" config --local --add sumela.baseRefs "origin/develop"
run -C "$W" bases --write refs/remotes/origin/develop main
same "several arguments, full names, local branches; an earlier value with two lines replaced" \
  "0|refs/remotes/origin/develop main" "$RC|$(git -C "$W" config --local --get-all sumela.baseRefs | tr '\n' '|' | sed 's/|$//')"
run -C "$W" bases --show
same "--show reads what --write wrote" "bases: refs/remotes/origin/develop main (sumela.baseRefs)" "$(line 3 "$OUT")"

# ---------------------------------------------------------------------------------------------
echo "== t_shallow_clone_degrades_with_note"
S="$WORK/shallow"
url="file://$WF_ORIGIN"; [ "$ON_WINDOWS" = true ] && url="file:///$(cygpath -m "$WF_ORIGIN")"
if git clone -q --depth 1 "$url" "$S" 2> "$WORK/clone.err"; then ok "a depth-1 clone"; else bad "git clone --depth 1: $(cat "$WORK/clone.err")"; fi
same "it is shallow" true "$(git -C "$S" rev-parse --is-shallow-repository)"
run -C "$S" bases --show
same "--show runs (exit 0, four lines)" "0 4" "$RC $(printf '%s\n' "$OUT" | wc -l | tr -d ' ')"
has "…with the shallow note" "$ERR" "notice: this clone is shallow: its history stops at the shallow boundary"
same "…and the base it can see" "bases: origin/HEAD (the fallback chain)" "$(line 3 "$OUT")"
run -C "$S" bases --detect
same "--detect runs (exit 0, nothing proposed)" "0 " "$RC $OUT"
has "…with the shallow note" "$ERR" "git fetch --unshallow fetches the rest"
run -C "$F" bases --show
hasnt "a full clone has no shallow note" "$ERR" "shallow"

# ---------------------------------------------------------------------------------------------
echo "== t_ahead_behind_fallback_without_git_241"
git -C "$F" config --local sumela.baseRefs "origin/main origin/develop"
run -C "$WORK/wt-stack" bases --show; plain="$OUT"
: > "$GITW/git.log"
OUT="$(PATH="$GITW:$PATH" "$SH" "$TOOL" -C "$WORK/wt-stack" bases --show 2> "$WORK/run.err")"; RC=$?
if git -C "$F" for-each-ref --count=1 --format='%(ahead-behind:HEAD)' > /dev/null 2>&1; then
  same "with %(ahead-behind:...) (git 2.41+) the counts take one for-each-ref and no rev-list --count" "1 0" \
    "$(LC_ALL=C grep -c 'ahead-behind:HEAD' "$GITW/git.log") $(LC_ALL=C grep -c 'rev-list --count' "$GITW/git.log")"
else skip "this git has no %(ahead-behind:...): the fast path is not checked here"; fi
: > "$GITW/git.log"
OUT="$(GITW_NO_AB=1 PATH="$GITW:$PATH" "$SH" "$TOOL" -C "$WORK/wt-stack" bases --show 2> "$WORK/run.err")"; RC=$?
same "a git without it: the same four lines, exit 0" "0|$plain" "$RC|$OUT"
same "…counted with one rev-list --count per base" 2 "$(LC_ALL=C grep -c 'rev-list --count' "$GITW/git.log")"
same "…and git's refusal of the field is not shown" "" "$(cat "$WORK/run.err")"
same "the helper gives the same base" "refs/remotes/origin/develop" "$(GITW_NO_AB=1 PATH="$GITW:$PATH" lib "$WORK/wt-stack" wiki_head_base)"

# ---------------------------------------------------------------------------------------------
echo "== t_detect_at_most_10_on_scale_fixture"
if wsf_build "$WORK/sc" > "$WORK/sc.log" 2>&1 && wbf_lines "$WSF_MAIN" 12 11 60 >> "$WORK/sc.log" 2>&1; then ok "the scale fixture and 12 more merge targets (${WSF_SECONDS} s)"
else bad "building the scale fixture: $(tail -3 "$WORK/sc.log")"; fi
SM="$WSF_MAIN"
same "≈1,300 refs" 1312 "$(git -C "$SM" for-each-ref | wc -l | tr -d ' ')"
: > "$GITW/git.log"
t0="$(ms)"
OUT="$(PATH="$GITW:$PATH" "$SH" "$TOOL" -C "$SM" bases --detect 2> "$WORK/run.err")"; RC=$?
t1="$(ms)"
same "--detect exits 0" 0 "$RC"
same "at most 10 refs proposed" 10 "$(printf '%s\n' $OUT | wc -l | tr -d ' ')"
has "…origin/develop among them" " $OUT " " origin/develop "
has "…origin/main among them" " $OUT " " origin/main "
hasnt "…no unmerged feature" "$OUT" "feature/"
same "one for-each-ref and one rev-list walk [RU-I12]" "1 1" \
  "$(LC_ALL=C grep -c 'for-each-ref' "$GITW/git.log") $(LC_ALL=C grep -c 'rev-list' "$GITW/git.log")"
if [ $((t1 - t0)) -le 5000 ]; then ok "--detect within 5 s on the scale fixture ($((t1 - t0)) ms, the git wrapper included)"; else bad "--detect within 5 s on the scale fixture ($((t1 - t0)) ms)"; fi
git -C "$SM" config --local sumela.baseRefs "origin/develop origin/main"
t0="$(ms)"
n="$(lib "$SM" wiki_candidate_refs | wc -l | tr -d ' ')"
t1="$(ms)"
same "the candidate refs: 2 bases and the 28 refs merged into neither within 30 days" 30 "$n"
if [ $((t1 - t0)) -le 2000 ]; then ok "wiki_candidate_refs within 2 s, bases loaded first ($((t1 - t0)) ms)"; else bad "wiki_candidate_refs within 2 s ($((t1 - t0)) ms)"; fi

# ---------------------------------------------------------------------------------------------
echo "== t_helpers_load_once_no_side_effects"
r="$( WIKI_TOOL_DIR="$TOOL_DIR"; set -u; . "$TOOL_DIR/lib/wiki-common.sh"; . "$TOOL_DIR/lib/wiki-bases.sh"; . "$TOOL_DIR/lib/wiki-bases.sh"
      for fn in wiki_bases_load wiki_head_base_find wiki_head_base wiki_candidate_refs_load wiki_candidate_refs wiki_copy_sources wiki_all_copies wiki_bases_main; do
        command -v "$fn" > /dev/null || printf 'missing %s\n' "$fn"; done 2>&1 )"
same "sourcing it twice prints nothing and defines every helper" "" "$r"
git -C "$F" config --local sumela.baseRefs "origin/HEAD origin/main origin/develop"
: > "$GITW/git.log"
r="$(PATH="$GITW:$PATH" lib "$F" eval 'wiki_bases_load; a="$BASE_REFS"; . "$WIKI_TOOL_DIR/lib/wiki-bases.sh"; wiki_bases_load; printf "%s|%s|%s|%s|%s" "$a" "$BASE_REFS" "$BASE_NAMES" "$FIRST_BASE" "$BASE_SOURCE"')"
same "origin/HEAD and origin/main name one base: kept once, as first named" \
  "refs/remotes/origin/main refs/remotes/origin/develop|refs/remotes/origin/main refs/remotes/origin/develop|origin/HEAD origin/develop|refs/remotes/origin/main|configured" "$r"
same "a second load (and a second source) runs no git" 2 "$(LC_ALL=C grep -vc 'rev-parse --show-toplevel' "$GITW/git.log")"
c="$(git -C "$F" rev-parse main)"; names=""
for i in 01 02 03 04 05 06 07 08 09 10 11; do git -C "$F" update-ref "refs/remotes/origin/rel/$i" "$c"; names="$names origin/rel/$i"; done
git -C "$F" config --local sumela.baseRefs "a*b$names"
r="$(lib "$F" eval 'wiki_bases_load; printf "%s|%s" "$(printf "%s\n" $BASE_REFS | wc -l | tr -d " ")" "${BASE_NAMES##* }"' 2> "$WORK/n.err")"
same "eleven configured: the first ten" "10|origin/rel/10" "$r"
has "…with a notice" "$(cat "$WORK/n.err")" "names more than 10 bases; the first 10 are used and origin/rel/11 is skipped"
has "a malformed name is skipped with a notice" "$(cat "$WORK/n.err")" "sumela.baseRefs holds 'a*b', which cannot name a branch"
for i in 01 02 03 04 05 06 07 08 09 10 11; do git -C "$F" update-ref -d "refs/remotes/origin/rel/$i"; done

# ---------------------------------------------------------------------------------------------
echo "== t_candidate_refs_bases_first_each_once"
git -C "$F" config --local sumela.baseRefs "origin/HEAD origin/develop"
wf_write "$F/src/main-ahead.txt" ahead && wf_commit "$F" "chore: main ahead of origin/main" || bad "a commit on main"
r="$(lib "$F" wiki_candidate_refs)"
same "the bases first, symbolic refs resolved" "refs/remotes/origin/main refs/remotes/origin/develop" "$(line 1 "$r") $(line 2 "$r")"
same "each ref once" "" "$(printf '%s\n' "$r" | LC_ALL=C sort | uniq -d)"
has "local main, ahead of origin/main, is a ref of its own" "$r" "refs/heads/main"
hasnt "origin/HEAD (a symbolic ref) is never listed" "$r" "refs/remotes/origin/HEAD"
hasnt "alpha, merged into develop only (not the first base), is merged into a base: left out" "$r" "alpha-search"
has "beta, merged into neither, is in" "$r" "refs/remotes/origin/feature/beta-export"
same "newest first after the bases" "$(git -C "$F" for-each-ref --sort=-committerdate --no-merged=refs/remotes/origin/main --no-merged=refs/remotes/origin/develop --format='%(refname)' refs/heads refs/remotes | LC_ALL=C grep -v HEAD | tr '\n' ' ')" \
  "$(printf '%s\n' "$r" | sed 1,2d | tr '\n' ' ')"
git -C "$F" reset -q --hard HEAD~1

# ---------------------------------------------------------------------------------------------
echo "== t_candidate_refs_30_days_and_40"
C="$WORK/cut"; mkrepo "$C" || bad "mkrepo"
now="$(date +%s)" base="$(git -C "$C" rev-parse HEAD)"
LC_ALL=C awk -v base="$base" -v now="$now" 'BEGIN {
  for (i = 1; i <= 50; i++) {
    t = (i <= 45) ? now - i * 43200 : now - (31 + i) * 86400
    printf "commit refs/remotes/origin/topic/%02d\ncommitter Fixture <fixture@example.com> %d +0000\ndata 5\ntopic\nfrom %s\nM 100644 inline src/t%02d.txt\ndata 2\nt\n\n", i, t, base, i
  } }' | git -C "$C" fast-import --quiet || bad "fast-import"
git -C "$C" update-ref refs/remotes/origin/main "$base"
r="$(lib "$C" wiki_candidate_refs)"
same "the base, then the 40 newest of 45 recent refs" "41|refs/remotes/origin/main|refs/remotes/origin/topic/01|refs/remotes/origin/topic/40" \
  "$(printf '%s\n' "$r" | wc -l | tr -d ' ')|$(line 1 "$r")|$(line 2 "$r")|$(line 41 "$r")"
hasnt "refs older than 30 days are left out" "$r" "topic/46"
for i in 01 02 03 04 05 06 07 08 09 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40; do
  git -C "$C" update-ref -d "refs/remotes/origin/topic/$i"
done
r="$(lib "$C" wiki_candidate_refs)"
same "with fewer recent refs, the date cut alone" "6|refs/remotes/origin/topic/45" "$(printf '%s\n' "$r" | wc -l | tr -d ' ')|$(line 6 "$r")"

# ---------------------------------------------------------------------------------------------
echo "== t_copy_sources_and_all_copies"
git -C "$F" config --local sumela.baseRefs "origin/main origin/develop"
P="_tasks/2026-01-10-sample.md" TP="docs/second-brain/wiki/_tasks/2026-01-10-sample.md"
mkdir -p "$F/docs/second-brain/wiki/_tasks" "$FB/docs/second-brain/wiki/_tasks"
printf 'main wt\r\nline two' > "$F/$TP"                       # CRLF, no final newline
printf '\357\273\277beta wt\n' > "$FB/$TP"                     # a BOM
put_blob "$F" refs/remotes/origin/main "$TP" 'origin main\nno final newline' &&
  put_blob "$F" refs/remotes/origin/develop "docs/second-brain/wiki/_tasks/2026-01-10-sample.md/inner.md" 'a directory here\n' &&
  put_blob "$F" refs/remotes/origin/feature/beta-export "$TP" 'beta blob\r\nnul\000byte\n' || bad "writing the refs' copies"
src="$(lib "$F" wiki_copy_sources "$P")"
exp="worktree	$(gp "$F")/$TP
worktree	$(gp "$FB")/$TP
ref	refs/remotes/origin/main
ref	refs/remotes/origin/feature/beta-export"
same "wiki_copy_sources: worktrees in git's order, then the refs holding a blob" "$exp" "$src"
lib "$F" wiki_all_copies "$P" > "$WORK/all.out"
same "wiki_all_copies: only the text, worktree copies first, each copy LF-terminated" \
  "$(printf 'main wt\nline two\nbeta wt\norigin main\nno final newline\nbeta blob\nnul\001byte\n')" "$(cat "$WORK/all.out")"
same "…the output ends in LF" "0a" "$(tail -c 1 "$WORK/all.out" | od -An -tx1 | tr -d ' ')"
same "…no CR anywhere" 0 "$(LC_ALL=C tr -cd '\r' < "$WORK/all.out" | wc -c | tr -d ' ')"
same "…no git header or missing line" "" "$(LC_ALL=C grep -E '^[a-z]+ [0-9]+$| missing$' "$WORK/all.out")"
same "…a path outside the wiki: exit 1" 1 "$(lib "$F" wiki_copy_sources "../x" > /dev/null 2>&1; echo $?)"
same "a path no copy holds: nothing" "" "$(lib "$F" wiki_all_copies "_tasks/none.md")"
# An install in a subdirectory of the repository: its wiki's path from the top holds the prefix.
U="$WORK/sub"; mkdir -p "$U" && git init -q -b main "$U" && mkdir -p "$U/.git/fx-no-hooks" && git -C "$U" config core.hooksPath "$U/.git/fx-no-hooks"
mkdir -p "$U/app/.sumela" "$U/app/docs/second-brain/wiki/_tasks" && printf '0.20.0\n' > "$U/app/.sumela/VERSION" &&
  printf 'sub copy\n' > "$U/app/docs/second-brain/wiki/$P" && git -C "$U" add -A &&
  GIT_AUTHOR_NAME=F GIT_AUTHOR_EMAIL=f@example.com GIT_COMMITTER_NAME=F GIT_COMMITTER_EMAIL=f@example.com git -C "$U" commit -qm init &&
  git -C "$U" update-ref refs/remotes/origin/main main || bad "a repository with the install in app/"
same "an install in a subdirectory reads <worktree>/app/... and <ref>:app/..." \
  "worktree	$(gp "$U")/app/docs/second-brain/wiki/$P|ref	refs/remotes/origin/main|sub copy|sub copy" \
  "$(lib "$U/app" wiki_copy_sources "$P" | tr '\n' '|')$(lib "$U/app" wiki_all_copies "$P" | tr '\n' '|' | sed 's/|$//')"
rm -f "$F/$TP" "$FB/$TP"

# ---------------------------------------------------------------------------------------------
echo "== t_usage_and_refusals"
run -C "$F" bases
same "no argument: exit 2, nothing on stdout" "2 " "$RC $OUT"
run -C "$F" bases --bogus
same "an unknown argument: exit 2" 2 "$RC"
run -C "$F" bases --show extra
same "--show with an argument: exit 2" 2 "$RC"
run -C "$F" bases --detect extra
same "--detect with an argument: exit 2" 2 "$RC"
N="$WORK/nogit"; mkdir -p "$N/.sumela"
run -C "$N" bases --show
same "not a git work tree: exit 3" 3 "$RC"
has "…saying so" "$ERR" "is not in a git work tree"
run -C "$N" bases --write origin/main
same "--write outside a git work tree: exit 3" 3 "$RC"

echo ""
echo "test_wiki_bases.sh: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
