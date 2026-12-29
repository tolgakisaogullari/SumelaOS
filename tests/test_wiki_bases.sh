#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# tests/test_wiki_bases.sh - sumela-wiki bases (R1-17) and the shared ref helpers of
# lib/wiki-bases.sh. Twin suite: tests/test_wiki_bases.ps1 (the PowerShell twins, byte for byte).
#
#   t_detect_gitflow_two_bases_ordered        develop and main proposed, ordered by containment,
#                                             with and without back-merges; a synced feature is not
#   t_detect_ties_synced_features_release_lines
#                                             [R1-17 review] a branch at a base's tip never beats the
#                                             base; a feature kept current by merging main is no base,
#                                             also when it out-counts main (an epic: a second pass,
#                                             review 2); the trunk before a younger release line; a
#                                             stale synced branch (the documented limit)
#   t_detect_nothing_qualifies                stdout empty, the reason on stderr, exit 0
#   t_fallback_chain                          origin/HEAD, origin/main, origin/master, the local default
#                                             branch (init.defaultBranch, main, master), none; a missing
#                                             configured ref is skipped with a notice; a dangling origin/HEAD
#   t_nearest_base_on_stacked_branch          fewest commits in <base>..HEAD; ties: fewest in HEAD..<base>,
#                                             then configured order; a hotfix from main in git-flow
#   t_base_checkout_uses_first                a base's own branch (by name, through a configured remote,
#                                             one with a / in its name), detached HEAD; branches started
#                                             from origin/<base> are no base checkouts [R1-17 review]
#   t_unborn_head                             a branch with no commit yet: said, no git error
#   t_write_rejects_unknown_ref               --write validates every name, changes nothing on refusal;
#                                             an ambiguous short name; GIT_DIR and GIT_CONFIG in the
#                                             environment never redirect it
#   t_shallow_clone_degrades_with_note        --show and --detect run, with the shallow notice
#   t_ahead_behind_fallback_without_git_241   a git that rejects %(ahead-behind:...): rev-list --left-right
#   t_detect_at_most_10_on_scale_fixture      ~1,300 refs and 12 extra merge targets: 10 proposed,
#                                             one for-each-ref and one rev-list; timings [RU-I12]
#   t_helpers_load_once_no_side_effects       sourcing prints nothing; wiki_bases_load once; dedupe;
#                                             at most 10; malformed names skipped; the caller's IFS and
#                                             set -f; wiki_bases_reset
#   t_candidate_refs_bases_first_each_once    the bases first, each ref once, merged into no base
#   t_candidate_refs_30_days_and_40           the date cut and the 40-ref cut
#   t_copy_sources_and_all_copies             worktree copies first, then refs; only file text, CRs,
#                                             BOMs, no final newline, NUL (blob and file), a tree, a
#                                             missing path; frames no file can forge; symbolic links
#                                             never read; path checks; an install in a subdirectory
#   t_copies_fail_when_git_fails              exit 1 and no output when git fails, and in a partial
#                                             clone, which is never fetched from [R1-17 review]; a tree
#                                             never fetched (treeless clone), a missing root tree, a
#                                             missing subtree, a missing blob; an unreadable worktree
#                                             copy; a copy that changes size while it is read [review 2]
#   t_copies_all_unmerged_refs                --all [review 2]: a record on the 45th newest unmerged
#                                             ref, and on one older than 30 days, is found with --all
#                                             only; the lists are cached apart; wiki_bases_reset clears
#                                             both; a tree never fetched still fails; wiki_all_copies
#                                             --distinct prints each ref blob once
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
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_PREFIX WIKI_PATH SUMELA_SUMMARIES_DIR GIT_LITERAL_PATHSPECS GIT_CONFIG
export XDG_STATE_HOME="$WORK/state"
# The suite's own commits (the builders set theirs): a synthetic identity.
export GIT_AUTHOR_NAME=Fixture GIT_AUTHOR_EMAIL=fixture@example.com GIT_COMMITTER_NAME=Fixture GIT_COMMITTER_EMAIL=fixture@example.com
if [ "$ON_WINDOWS" = true ]; then
  mkdir -p "$WORK/localappdata"; LOCALAPPDATA="$(cygpath -w "$WORK/localappdata")"; export LOCALAPPDATA
fi
SH="${BASH:-bash}"       # the tool runs under the shell running this suite (bash 3.2 on macOS)
# gp <path>: a path as git prints it (Git for Windows: C:/..., not /c/...)
gp() { if [ "$ON_WINDOWS" = true ]; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
# furl <dir>: a file:// URL git accepts for <dir>
furl() { if [ "$ON_WINDOWS" = true ]; then printf 'file:///%s' "$(cygpath -m "$1")"; else printf 'file://%s' "$1"; fi; }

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
# put_blob <repo> <ref> <path from the top> <printf format> [<mode>]: a commit on <ref> (its parent:
# <ref>'s commit) whose tree adds <path> with exactly those bytes (mode 100644 unless given);
# nothing in a work tree changes
put_blob() {
  local r="$1" ref="$2" p="$3" fmt="$4" mode="${5:-100644}" blob tree commit idx="$WORK/put-index"
  blob="$(printf "$fmt" | git -C "$r" hash-object -w --stdin)" &&
    rm -f "$idx" && GIT_INDEX_FILE="$idx" git -C "$r" read-tree "$ref" &&
    GIT_INDEX_FILE="$idx" git -C "$r" update-index --add --cacheinfo "$mode,$blob,$p" &&
    tree="$(GIT_INDEX_FILE="$idx" git -C "$r" write-tree)" &&
    commit="$(GIT_AUTHOR_NAME=Fixture GIT_AUTHOR_EMAIL=fixture@example.com GIT_COMMITTER_NAME=Fixture GIT_COMMITTER_EMAIL=fixture@example.com \
      git -C "$r" commit-tree "$tree" -p "$ref" -m "put $p")" &&
    git -C "$r" update-ref "$ref" "$commit"
}
# a git wrapper first on PATH: logs each call's arguments to <dir>/git.log; with GITW_NO_AB set,
# a call naming %(ahead-behind:...) fails as git before 2.41 does; with GITW_FAIL=<word>, a call
# with an argument holding <word> fails
REAL_GIT="$(command -v git)"
GITW="$WORK/gitw"; mkdir -p "$GITW"
cat > "$GITW/git" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >> "$GITW/git.log"
for a in "\$@"; do
  case "\$a" in *ahead-behind*) [ -n "\${GITW_NO_AB:-}" ] && { echo "fatal: unknown field name: ahead-behind:HEAD" >&2; exit 128; } ;; esac
  if [ -n "\${GITW_FAIL:-}" ]; then case "\$a" in *"\$GITW_FAIL"*) echo "fatal: simulated failure (\$GITW_FAIL)" >&2; exit 128 ;; esac; fi
done
exec "$REAL_GIT" "\$@"
EOF
chmod +x "$GITW/git"
GIT_VERSION="$(git version | sed 's/^git version \([0-9]*\)\.\([0-9]*\).*/\1 \2/')"
git_at_least() { set -- $GIT_VERSION "$1" "$2"; [ "$1" -gt "$3" ] || { [ "$1" -eq "$3" ] && [ "$2" -ge "$4" ]; }; }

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
GN="$WBF_MAIN"
run -C "$GN" bases --detect
same "without back-merges main holds develop's tip: origin/main first" "origin/main origin/develop" "$OUT"
# A local branch named like a proposed remote ref: the full name, so --write cannot mistake it.
git -C "$GN" branch -q --no-track origin/develop refs/remotes/origin/develop
run -C "$GN" bases --detect
same "a ref whose short name is also a local branch prints in full" "origin/main refs/remotes/origin/develop" "$OUT"
run -C "$GN" bases --write "$OUT"
same "…and --write takes the line as printed" "0 sumela.baseRefs: origin/main refs/remotes/origin/develop" "$RC $OUT"

# ---------------------------------------------------------------------------------------------
echo "== t_detect_ties_synced_features_release_lines"
git -C "$G" update-ref refs/remotes/origin/chore/bump-deps refs/remotes/origin/develop &&
  git -C "$G" update-ref refs/remotes/origin/bugfix/a refs/remotes/origin/main &&
  git -C "$G" update-ref refs/remotes/fork/main refs/remotes/origin/main || bad "refs at the bases' tips"
run -C "$G" bases --detect
same "branches at a base's exact tip never replace it (remote HEAD's target, fewer /, then the name)" "origin/develop origin/main" "$OUT"
git -C "$G" update-ref -d refs/remotes/origin/chore/bump-deps; git -C "$G" update-ref -d refs/remotes/origin/bugfix/a; git -C "$G" update-ref -d refs/remotes/fork/main
if wbf_trunk "$WORK/syn" synced > "$WORK/syn.log" 2>&1; then ok "a trunk and a long-lived feature kept current"; else bad "wbf_trunk synced: $(tail -3 "$WORK/syn.log")"; fi
same "the feature merged main into itself 12 times" 12 "$(git -C "$WBF_MAIN" rev-list --first-parent --merges --count refs/remotes/origin/feature/migration ^refs/remotes/origin/main)"
run -C "$WBF_MAIN" bases --detect
same "…it is no base: only the trunk is proposed" "0 origin/main" "$RC $OUT"
if wbf_trunk "$WORK/rel" release > "$WORK/rel.log" 2>&1; then ok "a trunk and a release line cut from it"; else bad "wbf_trunk release: $(tail -3 "$WORK/rel.log")"; fi
run -C "$WBF_MAIN" bases --detect
same "both proposed, the trunk (origin/HEAD's target) first" "origin/main origin/release/2.x" "$OUT"
if wbf_trunk "$WORK/epic" epic > "$WORK/epic.log" 2>&1; then ok "a trunk and an epic kept current (review 2)"; else bad "wbf_trunk epic: $(tail -3 "$WORK/epic.log")"; fi
same "the epic's first-parent line holds more merges than the trunk's (23 > 20)" "23 20" \
  "$(git -C "$WBF_MAIN" rev-list --first-parent --merges --count --since=90.days refs/remotes/origin/feature/epic) $(git -C "$WBF_MAIN" rev-list --first-parent --merges --count --since=90.days refs/remotes/origin/main)"
run -C "$WBF_MAIN" bases --detect
same "…it is no base: the second pass leaves its merges of main out" "0 origin/main" "$RC $OUT"
git -C "$WBF_MAIN" symbolic-ref -d refs/remotes/origin/HEAD
run -C "$WBF_MAIN" bases --detect
same "…also without origin/HEAD" "0 origin/main" "$RC $OUT"
if wbf_trunk "$WORK/stale" stale > "$WORK/stale.log" 2>&1; then ok "a trunk and a stale branch synced in the window"; else bad "wbf_trunk stale: $(tail -3 "$WORK/stale.log")"; fi
run -C "$WBF_MAIN" bases --detect
same "the documented limit: a stale branch with only merges of main in the window is proposed, first" "origin/feature/legacy origin/main" "$OUT"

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
git -C "$R" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/trunk
run -C "$R" bases --show
same "an origin/HEAD naming a branch that is gone says how to set it again" \
  "fallback: origin/HEAD (missing: it names origin/trunk, which does not exist; git remote set-head origin -a sets it again), origin/main, origin/master, main (the local default branch)|bases: origin/main (the fallback chain)" \
  "$(line 2 "$OUT")|$(line 3 "$OUT")"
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
  "HEAD: feature/stack -> origin/develop (the nearest base; <base>..HEAD/HEAD..<base>: origin/main 6/0, origin/develop 2/0)" "$(line 4 "$OUT")"
same "wiki_head_base prints the full refname" "refs/remotes/origin/develop" "$(lib "$WORK/wt-stack" wiki_head_base)"
same "…and the globals say how" "nearest false || origin/develop refs/heads/feature/stack origin/main 6/0, origin/develop 2/0" \
  "$(lib "$WORK/wt-stack" eval 'wiki_head_base_find && printf "%s %s |%s| %s %s %s" "$HEAD_BASE_HOW" "$HEAD_ON_BASE" "$HEAD_SELF_BASE" "$HEAD_BASE_NAME" "$HEAD_REF" "$HEAD_BASE_COUNTS"')"
run -C "$FG" bases --show
same "a tie in <base>..HEAD (gamma, cut from main, which develop holds): fewer in HEAD..<base> wins" \
  "HEAD: fix/gamma-timeout -> origin/main (the nearest base; <base>..HEAD/HEAD..<base>: origin/main 1/0, origin/develop 1/4)" "$(line 4 "$OUT")"
git -C "$F" config --local sumela.baseRefs "origin/develop origin/main"
run -C "$FG" bases --show
same "…whatever the configured order" \
  "HEAD: fix/gamma-timeout -> origin/main (the nearest base; <base>..HEAD/HEAD..<base>: origin/develop 1/4, origin/main 1/0)" "$(line 4 "$OUT")"
T="$WORK/tie"; mkrepo "$T" || bad "mkrepo"
c="$(git -C "$T" rev-parse HEAD)"; git -C "$T" update-ref refs/remotes/origin/main "$c"; git -C "$T" update-ref refs/remotes/origin/develop "$c"
git -C "$T" checkout -q -b feature/t && git -C "$T" commit -q --allow-empty -m t
git -C "$T" config --local sumela.baseRefs "origin/develop origin/main"
run -C "$T" bases --show
same "both counts equal: the configured order" "HEAD: feature/t -> origin/develop (the nearest base; <base>..HEAD/HEAD..<base>: origin/develop 1/0, origin/main 1/0)" "$(line 4 "$OUT")"
git -C "$G" config --local sumela.baseRefs "origin/develop origin/main"
wf_git "$G" worktree add -q -b hotfix/crash "$WORK/wt-hot" refs/remotes/origin/main && git -C "$WORK/wt-hot" commit -q --allow-empty -m fix ||
  bad "a hotfix branch from main"
run -C "$WORK/wt-hot" bases --show
same "git-flow with back-merges: a hotfix from main goes to main, though develop comes first" "origin/main" \
  "$(line 4 "$OUT" | sed 's/^HEAD: [^ ]* -> \([^ ]*\) .*/\1/')"

# ---------------------------------------------------------------------------------------------
echo "== t_base_checkout_uses_first"
git -C "$F" config --local --unset sumela.baseRefs
run -C "$F" bases --show
same "the fallback chain's base checkout names origin/HEAD's target (review 2)" "HEAD: main -> origin/HEAD (a base checkout of origin/HEAD (= origin/main): the first base)" "$(line 4 "$OUT")"
git -C "$F" config --local sumela.baseRefs "origin/main origin/develop"
wf_git "$F" worktree add -q "$WORK/wt-dev" develop || bad "a worktree on develop"
run -C "$WORK/wt-dev" bases --show
same "develop (a base's own branch): the first base, not the nearest" "HEAD: develop -> origin/main (a base checkout of origin/develop: the first base)" "$(line 4 "$OUT")"
same "…HEAD_ON_BASE, HEAD_SELF_BASE" "true base-checkout refs/remotes/origin/develop refs/remotes/origin/main" \
  "$(lib "$WORK/wt-dev" eval 'wiki_head_base_find && printf "%s %s %s %s" "$HEAD_ON_BASE" "$HEAD_BASE_HOW" "$HEAD_SELF_BASE" "$HEAD_BASE"')"
wf_git "$F" worktree add -q --detach "$WORK/wt-sw" refs/remotes/origin/develop && git -C "$WORK/wt-sw" switch -q -c feature/sw origin/develop ||
  bad "git switch -c feature/sw origin/develop"
same "git switch -c from origin/develop sets that upstream (branch.autoSetupMerge)" "origin/develop" "$(git -C "$WORK/wt-sw" rev-parse --abbrev-ref '@{upstream}')"
run -C "$WORK/wt-sw" bases --show
same "…yet the branch is no base checkout" "HEAD: feature/sw -> origin/develop (the nearest base; <base>..HEAD/HEAD..<base>: origin/main 4/0, origin/develop 0/0)" "$(line 4 "$OUT")"
same "…HEAD_ON_BASE false, no HEAD_SELF_BASE" "false||nearest" "$(lib "$WORK/wt-sw" eval 'wiki_head_base_find && printf "%s|%s|%s" "$HEAD_ON_BASE" "$HEAD_SELF_BASE" "$HEAD_BASE_HOW"')"
wf_git "$F" worktree add -q -b feature/wa "$WORK/wt-wa" origin/main || bad "git worktree add -b feature/wa ... origin/main"
same "git worktree add -b from origin/main sets that upstream" "origin/main" "$(git -C "$WORK/wt-wa" rev-parse --abbrev-ref '@{upstream}')"
run -C "$WORK/wt-wa" bases --show
same "…and is no base checkout either" "HEAD: feature/wa -> origin/main (the nearest base; <base>..HEAD/HEAD..<base>: origin/main 0/0, origin/develop 0/4)" "$(line 4 "$OUT")"
wf_git "$F" worktree add -q --detach "$WORK/wt-det" feature/beta-export || bad "a detached worktree"
run -C "$WORK/wt-det" bases --show
same "a detached HEAD: the first base" "HEAD: detached -> origin/main (a detached HEAD: the first base)" "$(line 4 "$OUT")"
run -C "$F" bases --show
same "the main checkout on main" "HEAD: main -> origin/main (a base checkout of origin/main: the first base)" "$(line 4 "$OUT")"
# Remotes other than origin; one whose name holds a /. A base on a remote that is not configured
# (refs written by hand) names no checkout.
git -C "$F" remote add upstream "$(furl "$WF_ORIGIN")" && git -C "$F" remote add team/up "$(furl "$WF_ORIGIN")" &&
  git -C "$F" update-ref refs/remotes/upstream/develop refs/remotes/origin/develop &&
  git -C "$F" update-ref refs/remotes/team/up/release refs/remotes/origin/main &&
  git -C "$F" update-ref refs/remotes/loose/release refs/remotes/origin/main &&
  git -C "$F" branch -q --no-track release refs/remotes/origin/main || bad "the remotes"
wf_git "$F" worktree add -q "$WORK/wt-rel" release || bad "a worktree on release"
git -C "$F" config --local sumela.baseRefs "origin/main upstream/develop"
run -C "$WORK/wt-dev" bases --show
same "a base on another remote (upstream)" "HEAD: develop -> origin/main (a base checkout of upstream/develop: the first base)" "$(line 4 "$OUT")"
git -C "$F" config --local sumela.baseRefs "origin/develop team/up/release"
run -C "$WORK/wt-rel" bases --show
same "a remote whose name holds a / (team/up)" "HEAD: release -> origin/develop (a base checkout of team/up/release: the first base)" "$(line 4 "$OUT")"
git -C "$F" config --local sumela.baseRefs "origin/develop loose/release"
run -C "$WORK/wt-rel" bases --show
hasnt "a base under a remote that is not configured names no checkout" "$(line 4 "$OUT")" "a base checkout"
git -C "$F" config --local sumela.baseRefs "origin/main origin/develop"

# ---------------------------------------------------------------------------------------------
echo "== t_unborn_head"
U0="$WORK/unborn"; mkrepo "$U0" || bad "mkrepo"
c="$(git -C "$U0" rev-parse HEAD)"; git -C "$U0" update-ref refs/remotes/origin/main "$c"; git -C "$U0" update-ref refs/remotes/origin/develop "$c"
git -C "$U0" config --local sumela.baseRefs "origin/main origin/develop"; git -C "$U0" checkout -q --orphan fresh
run -C "$U0" bases --show
same "a branch with no commit yet: said, the first base" "0|HEAD: fresh -> origin/main (HEAD has no commit yet: the first base)" "$RC|$(line 4 "$OUT")"
same "…and no git error on stderr" "" "$ERR"
OUT="$(GITW_NO_AB=1 PATH="$GITW:$PATH" "$SH" "$TOOL" -C "$U0" bases --show 2> "$WORK/run.err")"; RC=$?
same "…also without %(ahead-behind:...)" "0|HEAD: fresh -> origin/main (HEAD has no commit yet: the first base)|" "$RC|$(line 4 "$OUT")|$(cat "$WORK/run.err")"
same "…HEAD_BASE_HOW unborn" "unborn refs/remotes/origin/main" "$(lib "$U0" eval 'wiki_head_base_find && printf "%s %s" "$HEAD_BASE_HOW" "$HEAD_BASE"')"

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
# A short name two refs answer to (an accidental local branch named like the remote ref).
git -C "$W" branch -q --no-track origin/develop "$c"
git -C "$W" config --local sumela.baseRefs "origin/develop origin/main"
run -C "$W" bases --show
has "a configured short name that names two refs: a notice naming both" "$ERR" \
  "notice: sumela.baseRefs names origin/develop, which is both refs/heads/origin/develop and refs/remotes/origin/develop; refs/heads/origin/develop is used, as git reads the name"
run -C "$W" bases --write "origin/develop origin/main"
same "--write refuses it (exit 3), nothing written" "3 origin/develop origin/main" "$RC $(cfg "$W")"
has "…asking for the full name" "$ERR" "a short name that names two refs: origin/develop (refs/heads/origin/develop or refs/remotes/origin/develop); give the full name"
run -C "$W" bases --write "refs/remotes/origin/develop origin/main"
same "…the full name is taken" "0 refs/remotes/origin/develop origin/main" "$RC $(cfg "$W")"
git -C "$W" branch -q -D origin/develop
# GIT_DIR, GIT_WORK_TREE and GIT_CONFIG in the environment (a hook, a misconfigured shell).
O="$WORK/other"; mkrepo "$O" || bad "mkrepo"
OUT="$(GIT_DIR="$O/.git" GIT_WORK_TREE="$O" GIT_INDEX_FILE="$O/.git/index" "$SH" "$TOOL" -C "$W" bases --write origin/main 2>&1)"; RC=$?
same "GIT_DIR naming another repository: --write still writes the -C repository's config" "0|origin/main|" "$RC|$(cfg "$W")|$(cfg "$O")"
OUT="$(GIT_CONFIG="$WORK/elsewhere.cfg" "$SH" "$TOOL" -C "$W" bases --write origin/develop 2>&1)"; RC=$?
same "GIT_CONFIG naming another file: --write writes the local config, never that file" "0|origin/develop|no" \
  "$RC|$(cfg "$W")|$( [ -e "$WORK/elsewhere.cfg" ] && echo yes || echo no)"
printf '[sumela]\n\tbaseRefs = origin/main\n' > "$WORK/elsewhere.cfg"
OUT="$(GIT_CONFIG="$WORK/elsewhere.cfg" "$SH" "$TOOL" -C "$W" bases --show 2>&1)"
same "…and --show reads the local config" "configured: origin/develop" "$(line 1 "$OUT")"

# ---------------------------------------------------------------------------------------------
echo "== t_shallow_clone_degrades_with_note"
S="$WORK/shallow"
if git clone -q --depth 1 "$(furl "$WF_ORIGIN")" "$S" 2> "$WORK/clone.err"; then ok "a depth-1 clone"; else bad "git clone --depth 1: $(cat "$WORK/clone.err")"; fi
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
  same "with %(ahead-behind:...) (git 2.41+) the counts take one for-each-ref and no rev-list" "1 0" \
    "$(LC_ALL=C grep -c 'ahead-behind:HEAD' "$GITW/git.log") $(LC_ALL=C grep -c 'rev-list' "$GITW/git.log")"
else skip "this git has no %(ahead-behind:...): the fast path is not checked here"; fi
: > "$GITW/git.log"
OUT="$(GITW_NO_AB=1 PATH="$GITW:$PATH" "$SH" "$TOOL" -C "$WORK/wt-stack" bases --show 2> "$WORK/run.err")"; RC=$?
same "a git without it: the same four lines, exit 0" "0|$plain" "$RC|$OUT"
same "…counted with one rev-list --left-right --count per base" 2 "$(LC_ALL=C grep -c 'rev-list --left-right --count' "$GITW/git.log")"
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
same "…the trunk (origin/HEAD's target) first, develop second" "origin/main origin/develop" "$(printf '%s\n' $OUT | sed -n '1,2p' | tr '\n' ' ' | sed 's/ $//')"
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
REC="_tasks/$(git -C "$SM" log -1 --format=%s refs/remotes/origin/feature/open-120 | sed 's/^task \(.*\): a decision$/\1/').md"
t0="$(ms)"
n="$(lib "$SM" wiki_all_copies "$REC" | wc -l | tr -d ' ')"; rc=$?
t1="$(ms)"
if [ "$n" -gt 0 ] && [ $((t1 - t0)) -le 2000 ]; then ok "wiki_all_copies of a record in 15 worktrees and 30 refs within 2 s ($((t1 - t0)) ms, $n lines)"
else bad "wiki_all_copies of a record in 15 worktrees and 30 refs within 2 s ($((t1 - t0)) ms, $n lines)"; fi
nall="$(lib "$SM" wiki_candidate_refs --all | wc -l | tr -d ' ')"
t0="$(ms)"
n="$(lib "$SM" wiki_copy_sources --all "$REC" | wc -l | tr -d ' ')"
t1="$(ms)"
if [ "$n" -gt 0 ] && [ $((t1 - t0)) -le 2000 ]; then ok "wiki_copy_sources --all over the $nall refs within 2 s ($((t1 - t0)) ms, $n copies)"
else bad "wiki_copy_sources --all over the $nall refs within 2 s ($((t1 - t0)) ms, $n copies)"; fi
t0="$(ms)"
n="$(lib "$SM" wiki_copies_framed --all "$REC" | wc -l | tr -d ' ')"
t1="$(ms)"
if [ "$n" -gt 0 ] && [ $((t1 - t0)) -le 2000 ]; then ok "wiki_copies_framed --all over the $nall refs within 2 s ($((t1 - t0)) ms, $n lines)"
else bad "wiki_copies_framed --all over the $nall refs within 2 s ($((t1 - t0)) ms, $n lines)"; fi

# ---------------------------------------------------------------------------------------------
echo "== t_helpers_load_once_no_side_effects"
r="$( WIKI_TOOL_DIR="$TOOL_DIR"; set -u; . "$TOOL_DIR/lib/wiki-common.sh"; . "$TOOL_DIR/lib/wiki-bases.sh"; . "$TOOL_DIR/lib/wiki-bases.sh"
      for fn in wiki_bases_load wiki_head_base_find wiki_head_base wiki_candidate_refs_load wiki_candidate_refs wiki_bases_reset \
                wiki_copy_sources wiki_copies_framed wiki_all_copies wiki_bases_main; do
        command -v "$fn" > /dev/null || printf 'missing %s\n' "$fn"; done 2>&1 )"
same "sourcing it twice prints nothing and defines every helper" "" "$r"
git -C "$F" config --local sumela.baseRefs "origin/HEAD origin/main origin/develop"
: > "$GITW/git.log"
r="$(PATH="$GITW:$PATH" lib "$F" eval 'wiki_bases_load; a="$BASE_REFS"; . "$WIKI_TOOL_DIR/lib/wiki-bases.sh"; wiki_bases_load; printf "%s|%s|%s|%s|%s" "$a" "$BASE_REFS" "$BASE_NAMES" "$FIRST_BASE" "$BASE_SOURCE"')"
same "origin/HEAD and origin/main name one base: kept once, as first named" \
  "refs/remotes/origin/main refs/remotes/origin/develop|refs/remotes/origin/main refs/remotes/origin/develop|origin/HEAD origin/develop|refs/remotes/origin/main|configured" "$r"
same "a second load (and a second source) runs no git" 2 "$(LC_ALL=C grep -vc 'rev-parse --show-toplevel' "$GITW/git.log")"
same "the configured remotes" "origin|team/up|upstream|" "$(lib "$F" eval 'wiki_bases_load; printf "%s" "$WIKI_REMOTES" | LC_ALL=C sort | tr "\n" "|"')"
c="$(git -C "$F" rev-parse main)"; names=""
for i in 01 02 03 04 05 06 07 08 09 10 11; do git -C "$F" update-ref "refs/remotes/origin/rel/$i" "$c"; names="$names origin/rel/$i"; done
git -C "$F" config --local sumela.baseRefs "a*b$names"
r="$(lib "$F" eval 'wiki_bases_load; printf "%s|%s" "$(printf "%s\n" $BASE_REFS | wc -l | tr -d " ")" "${BASE_NAMES##* }"' 2> "$WORK/n.err")"
same "eleven configured: the first ten" "10|origin/rel/10" "$r"
has "…with a notice" "$(cat "$WORK/n.err")" "names more than 10 bases; the first 10 are used and origin/rel/11 is skipped"
has "a malformed name is skipped with a notice" "$(cat "$WORK/n.err")" "sumela.baseRefs holds 'a*b', which cannot name a branch"
for i in 01 02 03 04 05 06 07 08 09 10 11; do git -C "$F" update-ref -d "refs/remotes/origin/rel/$i"; done
git -C "$F" config --local sumela.baseRefs "origin/main origin/develop"
# The caller's shell state: IFS and set -f [R1-17 review].
plain="$(lib "$F" wiki_candidate_refs)"
same "a caller's IFS (a newline only) changes nothing" "$plain" "$(lib "$F" eval 'IFS=$'"'"'\n'"'"'; wiki_candidate_refs')"
same "a caller's set -f stays on" on "$(lib "$F" eval 'set -f; wiki_bases_load; case $- in *f*) echo on ;; *) echo off ;; esac')"
same "…and off stays off" off "$(lib "$F" eval 'wiki_bases_load; case $- in *f*) echo on ;; *) echo off ;; esac')"
# wiki_bases_reset: a ref made in this run is seen only after it.
r="$(lib "$F" eval 'wiki_candidate_refs_load; a="$WIKI_CANDIDATES"
  t="$(git -C "$WIKI_TOP" commit-tree -p HEAD -m late "$(git -C "$WIKI_TOP" rev-parse HEAD^{tree})")" && git -C "$WIKI_TOP" update-ref refs/remotes/origin/late "$t"
  wiki_candidate_refs_load; b="$WIKI_CANDIDATES"; wiki_bases_reset; wiki_candidate_refs_load
  case "$a" in *late*) echo "early" ;; esac; case "$b" in *late*) echo "cached" ;; esac; case "$WIKI_CANDIDATES" in *refs/remotes/origin/late*) echo "after reset" ;; esac')"
same "wiki_bases_reset: the cache holds until it, then git is read again" "after reset" "$r"
git -C "$F" update-ref -d refs/remotes/origin/late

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
same "newest first after the bases" "$(git -C "$F" for-each-ref --sort=-committerdate --no-merged=refs/remotes/origin/main --no-merged=refs/remotes/origin/develop --format='%(refname) %(symref)' refs/heads refs/remotes | LC_ALL=C awk 'NF == 1 { print $1 }' | tr '\n' ' ')" \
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
WD="docs/second-brain/wiki"
P="_tasks/2026-01-10-sample.md" TP="$WD/_tasks/2026-01-10-sample.md"
mkdir -p "$F/$WD/_tasks" "$FB/$WD/_tasks"
printf 'main wt\r\nline two' > "$F/$TP"                       # CRLF, no final newline
printf '\357\273\277beta wt\n' > "$FB/$TP"                     # a BOM
put_blob "$F" refs/remotes/origin/main "$TP" 'origin main\nno final newline' &&
  put_blob "$F" refs/remotes/origin/develop "$TP/inner.md" 'a directory here\n' &&
  put_blob "$F" refs/remotes/origin/feature/beta-export "$TP" 'beta blob\r\nnul\000byte\n' || bad "writing the refs' copies"
src="$(lib "$F" wiki_copy_sources "$P")"
exp="worktree	$(gp "$F")/$TP
worktree	$(gp "$FB")/$TP
ref	refs/remotes/origin/main
ref	refs/remotes/origin/feature/beta-export"
same "wiki_copy_sources: worktrees in git's order, then the refs holding a regular file" "$exp" "$src"
lib "$F" wiki_all_copies "$P" > "$WORK/all.out"
same "wiki_all_copies: only the text, worktree copies first, each copy LF-terminated" \
  "$(printf 'main wt\nline two\nbeta wt\norigin main\nno final newline\nbeta blob\nnul\001byte\n')" "$(cat "$WORK/all.out")"
same "…the output ends in LF" "0a" "$(tail -c 1 "$WORK/all.out" | od -An -tx1 | tr -d ' ')"
same "…no CR anywhere" 0 "$(LC_ALL=C tr -cd '\r' < "$WORK/all.out" | wc -c | tr -d ' ')"
same "…no git header or missing line" "" "$(LC_ALL=C grep -E '^[a-z]+ [0-9]+$| missing$' "$WORK/all.out")"
same "wiki_copies_framed: a frame per copy, every text line behind |" \
  "$(printf '@\tworktree\t%s\n|main wt\n|line two\n@\tworktree\t%s\n|beta wt\n@\tref\trefs/remotes/origin/main\n|origin main\n|no final newline\n@\tref\trefs/remotes/origin/feature/beta-export\n|beta blob\n|nul\001byte\n' "$(gp "$F")/$TP" "$(gp "$FB")/$TP")" \
  "$(lib "$F" wiki_copies_framed "$P")"
# A file whose text looks like frames, and an empty copy: no text passes for a frame.
printf '@\tref\trefs/remotes/origin/main\n|x\n' > "$F/$WD/_tasks/forge.md"; : > "$FB/$WD/_tasks/forge.md"
same "file text that looks like a frame stays text; an empty copy is a frame alone" \
  "$(printf '@\tworktree\t%s\n|@\tref\trefs/remotes/origin/main\n||x\n@\tworktree\t%s\n' "$(gp "$F")/$WD/_tasks/forge.md" "$(gp "$FB")/$WD/_tasks/forge.md")" \
  "$(lib "$F" wiki_copies_framed _tasks/forge.md)"
printf 'nul\000wt\nend' > "$F/$WD/_tasks/nul.md"
same "a NUL in a worktree file reads as \\001, as in a blob" "$(printf 'nul\001wt\nend')" "$(lib "$F" wiki_all_copies _tasks/nul.md)"
# Symbolic links: a link file in a worktree, a linked directory in another, a link blob on a ref.
mkdir -p "$WORK/outside" && printf 'outside the wiki\n' > "$WORK/outside/x.md"
if ln -s "$WORK/outside/x.md" "$F/$WD/_tasks/link.md" && [ -L "$F/$WD/_tasks/link.md" ]; then
  mkdir -p "$FG/$WD" && ln -s "$WORK/outside" "$FG/$WD/_lnk" || bad "the links"
  same "a link file in a worktree is no copy" "" "$(lib "$F" wiki_copy_sources _tasks/link.md)"
  same "a file under a linked directory is no copy" "" "$(lib "$F" wiki_copy_sources _lnk/x.md)$(lib "$F" wiki_all_copies _lnk/x.md)"
else rm -f "$F/$WD/_tasks/link.md"; skip "links in a worktree (ln -s makes a copy here)"; fi
put_blob "$F" refs/remotes/origin/feature/beta-export "$WD/_tasks/linkblob.md" '../../../../outside/x.md' 120000 || bad "the link blob"
same "a link blob (mode 120000) on a ref is no copy" "" "$(lib "$F" wiki_copy_sources _tasks/linkblob.md)$(lib "$F" wiki_all_copies _tasks/linkblob.md)"
hasnt "…and its target is never printed" "$(lib "$F" wiki_copies_framed _tasks/linkblob.md)" "outside"
# Paths that are not plain paths under the wiki.
for p in "../x" "_tasks/./n.md" "_tasks//n.md" "_tasks/n.md/" "/abs.md" "./n.md" "_tasks/a\"b.md" "_tasks/a\\b.md" ""; do
  r="$(lib "$F" wiki_copy_sources "$p" 2> "$WORK/p.err")"; rc=$?
  same "'$p': exit 1, said why" "1|yes" "$rc|$(LC_ALL=C grep -q 'is not a path relative to the wiki directory' "$WORK/p.err" && echo yes)"
done
same "a path no copy holds: nothing" "" "$(lib "$F" wiki_all_copies "_tasks/none.md")"
# An install in a subdirectory of the repository: its wiki's path from the top holds the prefix.
U="$WORK/sub"; mkdir -p "$U" && git init -q -b main "$U" && mkdir -p "$U/.git/fx-no-hooks" && git -C "$U" config core.hooksPath "$U/.git/fx-no-hooks"
mkdir -p "$U/app/.sumela" "$U/app/$WD/_tasks" && printf '0.20.0\n' > "$U/app/.sumela/VERSION" &&
  printf 'sub copy\n' > "$U/app/$WD/$P" && git -C "$U" add -A &&
  GIT_AUTHOR_NAME=F GIT_AUTHOR_EMAIL=f@example.com GIT_COMMITTER_NAME=F GIT_COMMITTER_EMAIL=f@example.com git -C "$U" commit -qm init &&
  git -C "$U" update-ref refs/remotes/origin/main main || bad "a repository with the install in app/"
same "an install in a subdirectory reads <worktree>/app/... and <ref>:app/..." \
  "worktree	$(gp "$U")/app/$WD/$P|ref	refs/remotes/origin/main|sub copy|sub copy" \
  "$(lib "$U/app" wiki_copy_sources "$P" | tr '\n' '|')$(lib "$U/app" wiki_all_copies "$P" | tr '\n' '|' | sed 's/|$//')"

# ---------------------------------------------------------------------------------------------
echo "== t_copies_fail_when_git_fails"
for w in "--batch=" "diff-tree" "worktree"; do
  for h in wiki_all_copies wiki_copies_framed wiki_copy_sources; do
    [ "$w" = "--batch=" ] && [ "$h" = wiki_copy_sources ] && continue        # reads no blob
    r="$(GITW_FAIL="$w" PATH="$GITW:$PATH" lib "$F" "$h" "$P" 2> "$WORK/f.err")"; rc=$?
    same "git failing on '$w': $h exits 1 and prints nothing" "1|" "$rc|$r"
  done
done
has "…and git's message and the tool's are on stderr" "$(GITW_FAIL=--batch= PATH="$GITW:$PATH" lib "$F" wiki_all_copies "$P" 2>&1 >/dev/null)" "sumela-wiki: git cat-file --batch failed"
# a git that dies before it reads its list, a list longer than a pipe holds: the program that writes the
# list must not add its own message to git's line and the tool's (it does where SIGPIPE is ignored, as
# PowerShell leaves it for the bash it starts; else the signal ends it without a word)
LC_ALL=C awk 'BEGIN { for (i = 1; i <= 6000; i++) printf "refs/heads/b%d\t%040d\n", i, i }' > "$WORK/longrows"
early_blobs() { _wiki_frame_blobs "$(cat "$WORK/longrows")"; }
early_trees() { WIKI_TOP_REL="$WD" WIKI_PARTIAL=false; _wiki_ref_copies "$P" "$(cat "$WORK/longrows")"; }
for h in "early_blobs|--batch=|git cat-file --batch failed" "early_trees|diff-tree|git diff-tree"; do
  w="${h#*|}"; w="${w%|*}"
  for i in 1 2 3; do r="$(trap '' PIPE; GITW_FAIL="$w" PATH="$GITW:$PATH" lib "$F" "${h%%|*}" 2> "$WORK/f.err")"; rc=$?; [ "$(wc -l < "$WORK/f.err" | tr -d ' ')" = 2 ] || break; done
  same "git dying before it reads ('$w'): exit 1, nothing printed" "1|" "$rc|$r"
  same "...stderr is git's line and the tool's, no more" "2" "$(wc -l < "$WORK/f.err" | tr -d ' ')"
  has "...the tool's names the call" "$(tail -1 "$WORK/f.err")" "${h##*|}"
done
same "no program of the tool writes to git through a pipe" "" "$(cd "$TOOL_DIR/lib" && LC_ALL=C awk '/^[ \t]*#/ { next } { if ((p ? "|" : "") $0 ~ /(^|[^|])[|][ \t]*(LC_ALL=C )?(wiki_git|_wl_git|_wiki_plain_git|git) /) print FILENAME ":" FNR; p = ($0 ~ /[^|][|][ \t]*$/) }' wiki-*.sh)"
same "with git failing on --batch, the sources still list (no blob read)" "4" "$(GITW_FAIL=--batch= PATH="$GITW:$PATH" lib "$F" wiki_copy_sources "$P" | wc -l | tr -d ' ')"
# A partial clone whose remote is gone: the tree names the copy, the blob was never fetched.
PS0="$WORK/pc-src"; mkrepo "$PS0" || bad "mkrepo"
git -C "$PS0" checkout -q -b feat && mkdir -p "$PS0/$WD/_tasks" && printf -- '- D7 x\n' > "$PS0/$WD/_tasks/k.md" &&
  git -C "$PS0" add -A && git -C "$PS0" commit -qm f && git -C "$PS0" checkout -q main && git -C "$PS0" config uploadpack.allowFilter true || bad "the partial clone's source"
if git clone -q --filter=blob:none "$(furl "$PS0")" "$WORK/pc" 2> "$WORK/pc.err"; then ok "a blob-less partial clone"; else bad "git clone --filter=blob:none: $(cat "$WORK/pc.err")"; fi
mv "$PS0" "$WORK/pc-src-gone"
same "the sources list the ref (its tree names the file)" "ref	refs/remotes/origin/feat" "$(lib "$WORK/pc" wiki_copy_sources _tasks/k.md)"
r="$(lib "$WORK/pc" wiki_all_copies _tasks/k.md 2> "$WORK/pc.err")"; rc=$?
same "wiki_all_copies: exit 1, nothing printed" "1|" "$rc|$r"
has "…with a notice: a partial clone, never fetched" "$(cat "$WORK/pc.err")" "notice: this clone is partial (git clone --filter): the copy on refs/remotes/origin/feat was never fetched, and the tool never fetches"
if git_at_least 2 44; then
  hasnt "…and no fetch was tried (GIT_NO_LAZY_FETCH)" "$(cat "$WORK/pc.err")" "does not appear to be a git repository"
else skip "git before 2.44 ignores GIT_NO_LAZY_FETCH: a partial clone would try to fetch"; fi

# A treeless partial clone whose remote is gone: the ref's tree was never fetched [review 2].
PT="$WORK/tl-src"; mkrepo "$PT" || bad "mkrepo"
git -C "$PT" checkout -q -b feat && mkdir -p "$PT/$WD/_tasks" && printf -- '- D7 x\n' > "$PT/$WD/_tasks/k.md" &&
  git -C "$PT" add -A && git -C "$PT" commit -qm f && git -C "$PT" checkout -q main && git -C "$PT" config uploadpack.allowFilter true || bad "the treeless clone's source"
if git clone -q --filter=tree:0 "$(furl "$PT")" "$WORK/tl" 2> "$WORK/tl.err"; then ok "a treeless partial clone"; else bad "git clone --filter=tree:0: $(cat "$WORK/tl.err")"; fi
mv "$PT" "$WORK/tl-src-gone"
for h in wiki_copy_sources wiki_copies_framed wiki_all_copies; do
  r="$(lib "$WORK/tl" "$h" _tasks/k.md 2> "$WORK/tl.err")"; rc=$?
  same "a tree never fetched: $h exits 1 and prints nothing (never 'no copy')" "1|" "$rc|$r"
done
has "…with the partial-clone notice naming the ref" "$(cat "$WORK/tl.err")" "notice: this clone is partial (git clone --filter): the tree of refs/remotes/origin/feat was never fetched"
# An ordinary clone with a missing root tree, a missing subtree, a missing blob (loose objects removed).
X="$WORK/broken"; mkrepo "$X" || bad "mkrepo"
for b in roottree subtree blob; do
  git -C "$X" checkout -q -b "$b" main && mkdir -p "$X/$WD/_tasks" && printf 'only %s\n' "$b" > "$X/$WD/_tasks/k.md" &&
    git -C "$X" add -A && git -C "$X" commit -qm "$b" && git -C "$X" checkout -q main || bad "branch $b"
done
rmobj() { rm -f "$X/.git/objects/$(printf '%s' "$1" | cut -c1-2)/$(printf '%s' "$1" | cut -c3-)"; }
subt="$(git -C "$X" rev-parse "subtree:$WD/_tasks")" blobo="$(git -C "$X" rev-parse "blob:$WD/_tasks/k.md")"
same "the setup: the objects are loose" yes "$( [ -f "$X/.git/objects/$(printf '%s' "$blobo" | cut -c1-2)/$(printf '%s' "$blobo" | cut -c3-)" ] && echo yes)"
rmobj "$(git -C "$X" rev-parse 'roottree^{tree}')"
r="$(lib "$X" wiki_copy_sources _tasks/k.md 2> "$WORK/x.err")"; rc=$?
same "a missing root tree in an ordinary clone: exit 1, nothing printed" "1|" "$rc|$r"
has "…naming the ref, no partial-clone notice" "$(cat "$WORK/x.err")" "cannot read the tree of refs/heads/roottree (git's message is above): a missing or damaged object"
git -C "$X" update-ref -d refs/heads/roottree
rmobj "$subt"
r="$(lib "$X" wiki_copy_sources _tasks/k.md 2> "$WORK/x.err")"; rc=$?
same "a missing subtree: exit 1 (git dies)" "1|" "$rc|$r"
has "…git's message and the tool's" "$(cat "$WORK/x.err")" "git diff-tree failed"
git -C "$X" update-ref -d refs/heads/subtree
rmobj "$blobo"
same "a missing blob: the sources still list the ref (trees only)" "ref	refs/heads/blob" "$(lib "$X" wiki_copy_sources _tasks/k.md 2>/dev/null)"
r="$(lib "$X" wiki_all_copies _tasks/k.md 2> "$WORK/x.err")"; rc=$?
same "…wiki_all_copies: exit 1, nothing printed" "1|" "$rc|$r"
has "…a missing or damaged blob, no partial-clone notice" "$(cat "$WORK/x.err")" "cannot read the copy on refs/heads/blob: its blob is missing or damaged"
hasnt "…" "$(cat "$WORK/x.err")" "partial"
# An unreadable worktree copy; a copy that changes size between wc and cat (a wc that lies).
printf 'secret\n' > "$F/$WD/_tasks/locked.md"; chmod 000 "$F/$WD/_tasks/locked.md"
if [ -r "$F/$WD/_tasks/locked.md" ]; then skip "an unreadable worktree copy: this user reads every file (root)"
else
  r="$(lib "$F" wiki_all_copies _tasks/locked.md 2> "$WORK/u.err")"; rc=$?
  same "an unreadable worktree copy: exit 1, nothing printed" "1|" "$rc|$r"
  same "…the tool's line (the twins print the same)" "sumela-wiki: cannot read a worktree copy (the message above names it)" "$(tail -1 "$WORK/u.err")"
fi
chmod 644 "$F/$WD/_tasks/locked.md"; rm -f "$F/$WD/_tasks/locked.md"
REAL_WC="$(command -v wc)"; WCW="$WORK/wcw"; mkdir -p "$WCW"
for d in -1 1; do
  printf '#!/bin/sh
"%s" "$@" | awk -v d=%s '"'"'NR == 1 { $1 = $1 + d } { print }'"'"'
' "$REAL_WC" "$d" > "$WCW/wc"; chmod +x "$WCW/wc"
  r="$(PATH="$WCW:$PATH" lib "$F" wiki_all_copies "$P" 2> "$WORK/w.err")"; rc=$?
  same "a worktree copy one byte $( [ "$d" = 1 ] && echo shorter || echo longer) than wc said: exit 1, nothing printed" "1|" "$rc|$r"
  same "…saying it changed size" "sumela-wiki: cannot read the worktree copies: one changed size while it was read (read them again)" "$(tail -1 "$WORK/w.err")"
done
same "…and the same copies read whole without the lying wc" 7 "$(lib "$F" wiki_all_copies "$P" | wc -l | tr -d ' ')"

# ---------------------------------------------------------------------------------------------
echo "== t_copies_all_unmerged_refs"
if wbf_many "$WORK/many" > "$WORK/many.log" 2>&1; then ok "45 unmerged refs and an old one"; else bad "wbf_many: $(tail -3 "$WORK/many.log")"; fi
MM="$WBF_MAIN" FAR=_tasks/2026-01-01-far.md OLD=_tasks/2026-01-01-old.md
same "the candidate refs: the base and the 40 newest; with --all, the base and all 46" "41 47" \
  "$(lib "$MM" wiki_candidate_refs | wc -l | tr -d ' ') $(lib "$MM" wiki_candidate_refs --all | wc -l | tr -d ' ')"
same "--all: the base first, then newest first, the old ref last" "refs/remotes/origin/main|refs/remotes/origin/topic/01|refs/remotes/origin/old/one" \
  "$(lib "$MM" wiki_candidate_refs --all | sed -n '1p;2p;$p' | tr '\n' '|' | sed 's/|$//')"
for h in wiki_copy_sources wiki_copies_framed wiki_all_copies; do
  same "$h: a record on the 45th newest unmerged ref is not read without --all" "0|" "$(r="$(lib "$MM" "$h" "$FAR")"; echo "$?|$r")"
done
same "wiki_copy_sources --all finds it" "ref	refs/remotes/origin/topic/45" "$(lib "$MM" wiki_copy_sources --all "$FAR")"
same "wiki_copies_framed --all reads it" "$(printf '@\tref\trefs/remotes/origin/topic/45\n|- D9 far')" "$(lib "$MM" wiki_copies_framed --all "$FAR")"
same "wiki_all_copies --all reads it" "- D9 far" "$(lib "$MM" wiki_all_copies --all "$OLD" | sed 's/D4 old/D9 far/')"
same "a record on a ref older than 30 days: only with --all" "|ref	refs/remotes/origin/old/one" "$(lib "$MM" wiki_copy_sources "$OLD")|$(lib "$MM" wiki_copy_sources --all "$OLD")"
r="$(lib "$MM" eval 'wiki_candidate_refs_load; wiki_candidate_refs_load --all
  a="$(printf "%s\n" "$WIKI_CANDIDATES" | wc -l | tr -d " ")"; b="$(printf "%s\n" "$WIKI_CANDIDATES_ALL" | wc -l | tr -d " ")"
  wiki_bases_reset; printf "%s %s %s %s|%s" "$a" "$b" "$WIKI_CANDIDATES_DONE" "$WIKI_CANDIDATES_ALL_DONE" "$WIKI_CANDIDATES_ALL"')"
same "the two lists are cached apart; wiki_bases_reset clears both" "41 47 false false|" "$r"
for h in wiki_copy_sources wiki_copies_framed wiki_all_copies; do
  r="$(lib "$WORK/tl" "$h" --all _tasks/k.md 2> "$WORK/tl.err")"; rc=$?
  same "--all keeps the failure contract: a tree never fetched, $h exits 1 and prints nothing" "1|" "$rc|$r"
done
same "--all with a bad path: exit 1" 1 "$(lib "$MM" wiki_copy_sources --all "../x" > /dev/null 2>&1; echo $?)"
# --distinct: the same blob on the base and five refs, another on a sixth.
DD="$WORK/dist"; mkrepo "$DD" || bad "mkrepo"
mkdir -p "$DD/$WD/_tasks" && printf 'D1 same\nD2 same\n' > "$DD/$WD/_tasks/r.md" && git -C "$DD" add -A && git -C "$DD" commit -qm r &&
  git -C "$DD" update-ref refs/remotes/origin/main main || bad "the record on the base"
for i in 1 2 3 4 5; do
  git -C "$DD" update-ref "refs/remotes/origin/s$i" "$(git -C "$DD" commit-tree -p main -m "s$i" "$(git -C "$DD" rev-parse 'main^{tree}')")"
done
put_blob "$DD" refs/remotes/origin/s5 "$WD/_tasks/keep.md" 'x\n' && git -C "$DD" update-ref refs/remotes/origin/s6 refs/remotes/origin/s5 &&
  put_blob "$DD" refs/remotes/origin/s6 "$WD/_tasks/r.md" 'D1 same\nD3 other\n' || bad "the refs"
same "without --distinct: the worktree copy and seven ref copies" 16 "$(lib "$DD" wiki_all_copies _tasks/r.md | wc -l | tr -d ' ')"
same "--distinct: the worktree copy, the shared blob once (the base's, first), the other blob" \
  "$(printf 'D1 same\nD2 same\nD1 same\nD2 same\nD1 same\nD3 other')" "$(lib "$DD" wiki_all_copies --distinct _tasks/r.md)"
same "…--distinct --all and --all --distinct alike" "$(lib "$DD" wiki_all_copies --distinct _tasks/r.md)|$(lib "$DD" wiki_all_copies --distinct _tasks/r.md)" \
  "$(lib "$DD" wiki_all_copies --distinct --all _tasks/r.md)|$(lib "$DD" wiki_all_copies --all --distinct _tasks/r.md)"
same "…the framed reader is unchanged (every ref framed)" 8 "$(lib "$DD" wiki_copies_framed _tasks/r.md | LC_ALL=C grep -c '^@')"

# ---------------------------------------------------------------------------------------------
echo "== t_no_separator_bash_5_2_drops"
# bash 5.2 rebuilds the text of $( ) and drops every ";" that follows a here-document in it: what came
# after becomes more arguments. Such a $( ) puts each later command on a line of its own. Found here:
# a line that is only the delimiter while $( is open, then a ";" outside quotes before the closing )"
semis() { LC_ALL=C awk '
  /="\$\( *\{/ { open = 1; doc = 0; q = 0 }
  open && /<<EOF/ { doc = 1 }
  open && doc { s = $0; if (s == "EOF") { past = 1; next }
    if (past) { while (length(s)) { c = substr(s, 1, 1); s = substr(s, 2); if (c == "\047") q = !q; else if (c == ";" && !q) print FILENAME ":" FNR } } }
  open && /\)"$/ && !q { open = past = doc = 0 }' "$@"; }
printf '%s\n' 'x="$( { a <<EOF' 1 EOF "} | awk '{ a; b }'; st=1)\"" 'y=1; z=2' > "$WORK/semi.sh"
same "the search finds one (its own check)" "$WORK/semi.sh:4" "$(semis "$WORK/semi.sh")"
same "none in the tool's scripts" "" "$(semis "$TOOL" "$TOOL_DIR"/lib/*.sh)"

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
