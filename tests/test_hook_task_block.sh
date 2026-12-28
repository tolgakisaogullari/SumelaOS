#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# tests/test_hook_task_block.sh - what the git hooks show of task records (R1-22b): the checkout
# task block (sumela_task_block) and the merge check (sumela_record_integrity) of
# .sumela/git-hooks/_lib.sh.
#
# The REAL hooks run, wired as setup wires them (a relative core.hooksPath), in throwaway
# repositories whose install holds the real wiki tool. No memory plugin is installed, so no sync
# has anything to do, and the update check is off: nothing touches Qdrant, Ollama or the
# network. Cases that need another tool put a stub in its place.
#
#   t_switch_to_task_branch_prints_block   the exact rules, whole, the end line last; also when
#                                          the branch is at the same commit
#   t_worktree_add_prints_block            the early exit: the main checkout's tool, no sync
#   t_no_record_prints_nothing             t_opt_out_config
#   t_post_merge_reports_lost_rule         lost from ours, from theirs, and in a merge pulled in
#   t_repair_command_runs_as_printed       from another directory, under a path of shell characters
#   t_post_commit_merge_reports_lost_rule  the merge committed by hand and one it brought in; an
#                                          amend
#   t_each_merge_once                      ORIG_HEAD stale, missing or foreign; squash; no merge
#   t_silent_inside_a_rebase
#   t_install_in_a_subdirectory            two installs in one repository, each its own block
#   t_hook_survives_tool_error             a stub that exits 7; no tool; a refusal; cut output
#   t_hook_never_hangs                     a tool that ignores TERM and starts children; an
#                                          interrupt; a terminal, also from the background
#   t_checkout_time                        the scale fixture (SKIP_SCALE=1 skips it)
#
# Needs bash 3.2+ and git (the terminal and time cases python3). Run from anywhere:
#   bash tests/test_hook_task_block.sh
# Exit 0 = all assertions passed, 1 = a failure (printed above).
# -----------------------------------------------------------------------------
set -uo pipefail
unset CDPATH

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
HOOKS="$REPO_ROOT/.sumela/git-hooks"
TOOL_REL=.sumela/skills/using-second-brain/scripts/sumela-wiki.sh
# shellcheck source=lib/wiki-scale-fixture.sh
. "$REPO_ROOT/tests/lib/wiki-scale-fixture.sh"       # also sources wiki-fixture.sh
# shellcheck source=lib/wiki-digest-fixture.sh
. "$REPO_ROOT/tests/lib/wiki-digest-fixture.sh"

for v in $(env | LC_ALL=C sed -n 's/^\(SUMELA_[A-Za-z0-9_]*\)=.*/\1/p'); do unset "$v"; done
unset WIKI_PATH GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
export SUMELA_DISABLE_UPDATE_CHECK=1

WORK="$(mktemp -d "${TMPDIR:-/tmp}/hook-block.XXXXXX")" && [ -n "$WORK" ] && [ -d "$WORK" ] || { echo "FAIL: cannot create a temporary directory (mktemp -d)" >&2; exit 1; }
trap 'rm -rf -- "${WORK:?}"' EXIT
WORK="$(cd "$WORK" && pwd -P)" && [ -n "$WORK" ] || { echo "FAIL: cannot enter the temporary directory" >&2; exit 1; }
mkdir -p "$WORK/tmp" "$WORK/state"
export TMPDIR="$WORK/tmp" XDG_STATE_HOME="$WORK/state"
wf_hermetic_git "$WORK" || { echo "FAIL: wf_hermetic_git"; exit 1; }

PASS=0 FAIL=0
ok()    { echo "  PASS  $1"; PASS=$((PASS + 1)); }
bad()   { echo "  FAIL  $1"; FAIL=$((FAIL + 1)); }
same()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (expected '$2', got '$3')"; fi; }
has()   { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1 (wanted '$3' in '$2')" ;; esac; }
hasnt() { case "$2" in *"$3"*) bad "$1 ('$3' found in '$2')" ;; *) ok "$1" ;; esac; }
lines() { printf '%s' "$1" | grep -c "$2"; }

K=2026-10-20-retry-cap
TODAY="$(date -u +%Y-%m-%d)"
ZERO=0000000000000000000000000000000000000000

# hook_repo <dir> [<install prefix>]: wdf_repo with the tool and the hooks committed, and wired
hook_repo() {
  local m="$1/main" i
  i="$m${2:+/$2}"
  wdf_repo "$1" "${2:-}" && wf_install_tool "$i" && mkdir -p "$i/.sumela/git-hooks" &&
    cp "$HOOKS/_lib.sh" "$HOOKS/post-checkout" "$HOOKS/post-merge" "$HOOKS/post-commit" "$i/.sumela/git-hooks/" &&
    chmod +x "$i/.sumela/git-hooks/"post-* && wdf_commit "$m" install && git -C "$m" push -q origin main &&
    git -C "$m" config core.hooksPath "${2:+$2/}.sumela/git-hooks"
}
quiet() { git -c core.hooksPath=/dev/null/none "$@"; }      # git without the hooks
save() { quiet -C "$1" add -A && quiet -C "$1" commit -q -m "$2"; }
# hooked <dir> <git args>...: git with the hooks; its output in OUT, its status in RC
hooked() { local d="$1"; shift; OUT="$(git -C "$d" "$@" 2>&1)"; RC=$?; }
# task_branch <checkout> <branch>: the branch with a record of three rules, committed; back on main
task_branch() {
  quiet -C "$1" checkout -q -b "$2" main && wdf_record "$1" "$K" dev-one active "$2" "$TODAY" 3 2 &&
    save "$1" "docs(memory): record" && quiet -C "$1" checkout -q main
}
# two_sides <checkout>: the record on main, then side-a (which adds R2) and side-b (R3), checked out
two_sides() {
  local f x
  wdf_record "$1" "$K" dev-one active feature/x "$TODAY" 1 1 && save "$1" "docs(memory): record" || return 1
  f="$(wdf_file "$1" "$K")"
  for x in "side-a R2" "side-b R3"; do
    quiet -C "$1" checkout -q -b "${x% *}" main && wdf_touch_rule "$f" "${x#* }" "$TODAY" "added on ${x% *}" &&
      save "$1" "docs(memory): ${x#* }" || return 1
  done
}

echo "== t_switch_to_task_branch_prints_block =="
hook_repo "$WORK/a" && task_branch "$WORK/a/main" feature/x || { echo "FAIL: fixture a"; exit 1; }
M="$WORK/a/main"
hooked "$M" switch feature/x
same "git switch exits 0" 0 "$RC"
for n in 1 2 3; do has "rule R$n, verbatim" "$OUT" "- R$n $DOT $TODAY $DOT user $DOT rule number $n"; done
has "the task is named" "$OUT" "Your current task $K"
has "the end line is the last line" "$(printf '%s\n' "$OUT" | tail -n 1)" "-- end of wiki digest ("
same "the block is the tool's output, byte for byte" "$(bash "$M/$TOOL_REL" -C "$M" digest --branch --if-record)" "$(printf '%s\n' "$OUT" | sed '/^Switched to/d')"
quiet -C "$M" checkout -q -b feature/same
wdf_record "$M" 2026-10-21-other dev-one active feature/same "$TODAY" 1 0
quiet -C "$M" checkout -q feature/x
hooked "$M" switch feature/same
has "a branch at the same commit prints its own task" "$OUT" "Your current task 2026-10-21-other"
rm -f -- "${M:?}/${TASKS:?}/2026-10-21-other.md"

echo "== t_worktree_add_prints_block =="
quiet -C "$M" checkout -q main
hooked "$M" worktree add "$WORK/a/wt" feature/x
same "git worktree add exits 0" 0 "$RC"
has "the new worktree's rules print" "$OUT" "- R3 $DOT $TODAY $DOT user $DOT rule number 3"
has "with the end line" "$OUT" "-- end of wiki digest ("
mv "$WORK/a/wt/$TOOL_REL" "$WORK/tool.wt"
OUT="$(cd "$WORK/a/wt" && GIT_DIR="$(git rev-parse --absolute-git-dir)" "$M/.sumela/git-hooks/post-checkout" "$ZERO" "$(git rev-parse HEAD)" 1 2>&1)"
has "a worktree without the tool is read with the main checkout's" "$OUT" "- R1 $DOT $TODAY"
# the early exit is still one: syncs that would say that they ran do not run
cat > "$M/.sumela/git-hooks/_lib.sh" <<EOF
. "$HOOKS/_lib.sh"
SUMELA_INSTALL_ROOT="$M"
for f in collections_migrate memory_sync wiki_sync code_sync graph_sync; do eval "sumela_\$f() { echo ran-\$f; }"; done
EOF
hooked "$M" worktree add "$WORK/a/wt2" -b feature/y feature/x
has "the block prints" "$OUT" "-- end of wiki digest ("
hasnt "and no sync runs" "$OUT" "ran-"
cp "$HOOKS/_lib.sh" "$M/.sumela/git-hooks/_lib.sh"

echo "== t_no_record_prints_nothing =="
quiet -C "$M" branch plain main
hooked "$M" switch plain
same "a branch without a record: git's own line alone" "Switched to branch 'plain'" "$OUT"
quiet -C "$M" checkout -q main; mkdir -p "$M/$TASKS"
hooked "$M" switch plain
same "the same when a records directory is there" "Switched to branch 'plain'" "$OUT"
hooked "$M" checkout -q main
same "the base branch prints nothing" "0:" "$RC:$OUT"
hooked "$M" checkout -q --detach feature/x
same "a detached HEAD prints nothing" "0:" "$RC:$OUT"
hooked "$M" checkout feature/x -- "$TASKS/$K.md"
hasnt "a file checkout prints no block" "$OUT" "digest"
quiet -C "$M" checkout -q main

echo "== t_opt_out_config =="
quiet -C "$M" worktree remove --force "$WORK/a/wt"
for v in false off; do
  git -C "$M" config sumela.checkoutDigest $v
  hooked "$M" checkout -q feature/x; same "sumela.checkoutDigest $v: nothing" "0:" "$RC:$OUT"
  quiet -C "$M" checkout -q main
done
git -C "$M" config sumela.checkoutDigest true
hooked "$M" checkout -q feature/x; has "true: the block" "$OUT" "Your current task"
git -C "$M" config --unset sumela.checkoutDigest

echo "== t_post_merge_reports_lost_rule =="
hook_repo "$WORK/b" && two_sides "$WORK/b/main" || { echo "FAIL: fixture b"; exit 1; }
M="$WORK/b/main"
repair="bash $M/$TOOL_REL -C $M task merge --repair $K"
quiet -C "$M" branch keep-b side-b
hooked "$M" merge -q --no-ff -m "Merge a" -X ours side-a          # on side-b (R3): R2 is theirs
h="$(git -C "$M" rev-parse --short HEAD)"
same "a rule lost from the merged branch (theirs)" "0:sumela: record $K lost R2 in $h — run: $repair" "$RC:$(printf '%s\n' "$OUT" | grep '^sumela:')"
quiet -C "$M" reset -q --hard keep-b
hooked "$M" merge -q --no-ff -m "Merge a" -X theirs side-a
h="$(git -C "$M" rev-parse --short HEAD)"
has "a rule lost from the branch checked out (ours)" "$OUT" "sumela: record $K lost R3 in $h — run: $repair"
quiet -C "$M" branch hosted                                     # the lossy merge, as a host made it
quiet -C "$M" checkout -q main
hooked "$M" merge -q --ff-only hosted
has "a merge made elsewhere, arriving in a fast-forward" "$OUT" "lost R3 in $h"
quiet -C "$M" checkout -q -b later; printf y > "$M/y.txt"; save "$M" y
quiet -C "$M" checkout -q main; printf x > "$M/x.txt"; save "$M" x
hooked "$M" merge -q -m "Merge later" later
same "the next merge does not name it again" "0:" "$RC:$(printf '%s\n' "$OUT" | grep '^sumela:')"
quiet -C "$M" checkout -q -b fixed keep-b; printf f > "$M/f.txt"; save "$M" f
hooked "$M" merge -q --no-ff -m "Merge hosted" -X theirs hosted
has "another branch it arrives in does" "$OUT" "lost R3 in $h"

echo "== t_repair_command_runs_as_printed =="
cmd="$(printf '%s\n' "$OUT" | sed -n 's/^sumela: .* — run: //p' | head -n 1)"
( cd / && bash -c "$cmd" ) > "$WORK/repair.log" 2>&1
same "the printed command exits 0 from another directory" 0 "$?"
has "and the rule is back" "$(cat "$M/$TASKS/$K.md")" "added on side-b"
save "$M" "docs(memory): repair"
quiet -C "$M" checkout -q -b after keep-b
hooked "$M" merge -q --ff-only fixed
same "a loss that arrives with its repair is not reported" "0:" "$RC:$(printf '%s\n' "$OUT" | grep '^sumela:')"
D="$WORK/b/it is \$(touch pwned) \`id\` & co; x"
# as git needs it: Git Bash gives git /c/... unconverted when the path holds a ' ` or ;
native() { if command -v cygpath > /dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
D="$(native "$D")"
hook_repo "$D" && two_sides "$D/main" || { echo "FAIL: fixture of odd names"; exit 1; }
hooked "$D/main" merge -q --no-ff -m "Merge a" -X ours side-a
cmd="$(printf '%s\n' "$OUT" | sed -n 's/^sumela: .* — run: //p')"
has "a path with blanks and shell characters: the loss is reported" "$cmd" "task merge --repair $K"
mkdir -p "$WORK/elsewhere"
( cd "$WORK/elsewhere" && bash -c "$cmd" ) > "$WORK/repair.log" 2>&1
same "a path with blanks and shell characters: the command runs" 0 "$?"
has "it repairs that checkout" "$(cat "$D/main/$TASKS/$K.md")" "added on side-a"
same "and nothing in the path ran" "" "$(ls -A "$WORK/elsewhere")"
D="$(native "$WORK/b/it's")"
hook_repo "$D" && two_sides "$D/main" || { echo "FAIL: fixture of a quote"; exit 1; }
hooked "$D/main" merge -q --no-ff -m "Merge a" -X ours side-a
has "a path with a quote: the loss, and the repair in words" "$OUT" "lost R2 in $(git -C "$D/main" rev-parse --short HEAD) — run: the wiki tool (sumela-wiki.sh) in this checkout: task merge --repair $K"

echo "== t_post_commit_merge_reports_lost_rule =="
hook_repo "$WORK/c" && two_sides "$WORK/c/main" || { echo "FAIL: fixture c"; exit 1; }
M="$WORK/c/main"                                              # on side-b
hooked "$M" merge side-a
has "the two copies conflict" "$OUT" "CONFLICT"
quiet -C "$M" checkout -q --ours -- "$TASKS/$K.md"; quiet -C "$M" add -A
hooked "$M" commit -q -m "Merge a"
h="$(git -C "$M" rev-parse --short HEAD)"
same "the commit that resolves it by keeping one copy" "0:sumela: record $K lost R2 in $h — run: bash $M/$TOOL_REL -C $M task merge --repair $K" "$RC:$OUT"
quiet -C "$M" branch hosted; quiet -C "$M" branch lossy
quiet -C "$M" checkout -q -b mine main; printf 'mine\n' > "$M/both.txt"; save "$M" mine
quiet -C "$M" checkout -q hosted; printf 'theirs\n' > "$M/both.txt"; save "$M" theirs
quiet -C "$M" checkout -q mine
hooked "$M" merge hosted; printf 'both\n' > "$M/both.txt"; quiet -C "$M" add -A
hooked "$M" commit -q -m "Merge hosted"
has "a lossy merge that a conflicted pull brings in" "$OUT" "lost R2 in $h"
hooked "$M" commit -q --amend -m "Merge hosted, reworded"
same "an amend does not name it again" "0:" "$RC:$OUT"
# signed commits with log.showSignature: git log prints the check first; the amend is still seen as one
if ssh-keygen -q -t ed25519 -N '' -f "$WORK/sign" > /dev/null 2>&1; then
  printf 'fixture@example.invalid %s\n' "$(cat "$WORK/sign.pub")" > "$WORK/signers"
  for kv in "gpg.format ssh" "user.signingkey $WORK/sign" "gpg.ssh.allowedSignersFile $WORK/signers" "log.showSignature true" "commit.gpgsign true"; do git -C "$M" config "${kv%% *}" "${kv#* }"; done
  hooked "$M" commit -q --amend -m "Merge hosted, signed"; quiet -C "$M" commit -q --amend -m "again"
  hooked "$M" commit -q --amend -m "Merge hosted, signed twice"
  same "...nor with signed commits and log.showSignature" "0:" "$RC:$OUT"
  for k in gpg.format user.signingkey gpg.ssh.allowedSignersFile log.showSignature commit.gpgsign; do git -C "$M" config --unset "$k"; done
else echo "  SKIP  no ssh-keygen: signed amends"; fi
printf z > "$M/z.txt"; quiet -C "$M" add -A
hooked "$M" commit -q -m plain
same "an ordinary commit prints nothing" "0:" "$RC:$OUT"

echo "== t_each_merge_once =="
post_merge() { OUT="$(cd "$M" && .sumela/git-hooks/post-merge 0 2>&1)"; RC=$?; }
start="$(git -C "$M" rev-parse main)"
quiet -C "$M" checkout -q -b at main; quiet -C "$M" merge -q --ff-only lossy
post_merge; has "ORIG_HEAD as git writes it" "$OUT" "lost R2 in $h"
git -C "$M" update-ref -d ORIG_HEAD
post_merge; has "no ORIG_HEAD: HEAD's reflog gives the range" "$OUT" "lost R2 in $h"
git -C "$M" update-ref ORIG_HEAD "$(git -C "$M" rev-parse mine)"
post_merge; has "an ORIG_HEAD outside HEAD's history: the reflog again" "$OUT" "lost R2 in $h"
quiet -C "$M" merge -q --ff-only hosted
git -C "$M" update-ref ORIG_HEAD "$start"
post_merge; same "an older ORIG_HEAD does not bring back what an earlier merge brought" "0:" "$RC:$OUT"
quiet -C "$M" checkout -q -b sq main
hooked "$M" merge --squash lossy
same "a squash merge moves no HEAD: nothing" 0 "$(lines "$OUT" '^sumela:')"
quiet -C "$M" reset -q --hard
hooked "$M" merge -q lossy; hooked "$M" merge lossy
same "a merge with nothing to do" "Already up to date." "$OUT"

echo "== t_silent_inside_a_rebase =="
quiet -C "$M" checkout -q -b re main; printf r > "$M/r.txt"; save "$M" r
hooked "$M" rebase hosted
same "git rebase exits 0" 0 "$RC"; hasnt "and shows nothing" "$OUT" "sumela"; hasnt "no block either" "$OUT" "digest"
quiet -C "$M" checkout -q at
mkdir "$M/.git/rebase-merge"
quiet -C "$M" checkout -q -B mid main 2> /dev/null; quiet -C "$M" merge -q --ff-only lossy; post_merge
same "a merge made in the middle of one: nothing" "0:" "$RC:$OUT"
rmdir "$M/.git/rebase-merge"; post_merge
has "the same merge outside one is reported" "$OUT" "lost R2 in $h"

echo "== t_install_in_a_subdirectory =="
hook_repo "$WORK/d" pkg || { echo "FAIL: fixture d"; exit 1; }
M="$WORK/d/main"
quiet -C "$M" checkout -q -b feature/x
wdf_record "$M/pkg" "$K" dev-one active feature/x "$TODAY" 2 0
save "$M" record; quiet -C "$M" checkout -q main
hooked "$M" checkout -q feature/x
has "its block prints" "$OUT" "- R2 $DOT $TODAY"
quiet -C "$M" checkout -q main
hooked "$M" worktree add -q "$WORK/d/wt" feature/x
has "in a new worktree too" "$OUT" "- R2 $DOT $TODAY"
mkdir -p "$M/two"; cp -R "$M/pkg/.sumela" "$M/pkg/scripts" "$M/two/"
OUT="$(cd "$WORK/d/wt" && "$M/two/.sumela/git-hooks/post-checkout" "$ZERO" "$(git rev-parse HEAD)" 1 2>&1)"
same "an install that branch does not have prints nothing" "" "$OUT"

echo "== t_hook_survives_tool_error =="
M="$WORK/a/main"
stub() { printf '#!/usr/bin/env bash\n%s\n' "$1" > "$M/$TOOL_REL"; }
quiet -C "$M" checkout -q feature/x
cp "$M/$TOOL_REL" "$WORK/tool.away"
try() { OUT="$(cd "$M" && TMPDIR="${1:-$TMPDIR}" .sumela/git-hooks/post-checkout "$(git rev-parse main)" "$(git rev-parse HEAD)" 1 2>&1)"; RC=$?; }
stub 'echo partial; echo broken >&2; exit 7'
try; same "exit 7: the hook exits 0, one line names the exit and the command" "0:sumela: the task rules of this branch are not shown (the wiki tool failed, exit 7). Before the first edit, run: bash $M/$TOOL_REL -C $M digest --branch" "$RC:$OUT"
try "$WORK/none"; same "no temporary directory: one line" "0:1" "$RC:$(lines "$OUT" .)"
stub 'echo "Your current task"; exit 0'
try; same "output without its end line is not shown as the rules" "0:1:1" "$RC:$(lines "$OUT" '^sumela: the task rules'):$(lines "$OUT" .)"
stub 'echo no >&2; exit 3'; try; same "a refusal (an older tool): nothing" "0:" "$RC:$OUT"
mv "$M/$TOOL_REL" "$WORK/tool.stub"; try; same "no tool: nothing" "0:" "$RC:$OUT"
M="$WORK/c/main"; quiet -C "$M" checkout -q -b err main; stub 'echo "record x lost R1 in abc"; exit 7'
hooked "$M" merge -q --ff-only lossy
same "after a merge: one line, git's exit unchanged" "0:1:1" "$RC:$(lines "$OUT" '^sumela: the task records of this merge are not checked (the wiki tool failed, exit 7)'):$(lines "$OUT" .)"
i=0; body=""; while [ $i -lt 25 ]; do body="$body echo 'record 2026-10-20-k$i lost R1 in abc1234';"; i=$((i + 1)); done
stub "$body echo 'record \$(id) lost R1 in abc'; echo '  noise'"
post_merge
same "many losses: 20 lines and the count of the rest" "20:1:21" "$(lines "$OUT" ' lost R1 in '):$(lines "$OUT" '^sumela: +5 more — run: bash '):$(lines "$OUT" .)"

echo "== t_hook_never_hangs =="
M="$WORK/a/main"
printf '_sumela_tool_secs=1\n' >> "$M/.sumela/git-hooks/_lib.sh"
stub 'trap "" TERM; echo $$ >> "$HANG_PIDS"; sleep 301 & echo $! >> "$HANG_PIDS"; read -r x; sleep 301; sleep 301'
export HANG_PIDS="$WORK/hang.pids"; : > "$HANG_PIDS"
alive() { local p n=0; while read -r p; do kill -0 "$p" 2> /dev/null && n=$((n + 1)); done < "$HANG_PIDS"; echo $n; }
hang() { echo "$(wc -l < "$HANG_PIDS" | tr -d ' ') started, $(alive) left"; }
SECONDS=0; try; took=$SECONDS
if [ "$took" -le 5 ]; then ok "a tool that ignores TERM is ended ($took s, limit 1 s)"; else bad "a tool that ignores TERM is ended (took $took s)"; fi
same "one line, exit 0" "0:1:1" "$RC:$(lines "$OUT" '^sumela: the task rules of this branch are not shown (stopped after 1 s)'):$(lines "$OUT" .)"
same "it and its child are gone" "2 started, 0 left" "$(hang)"
same "no process of theirs is left" "" "$(ps -A -o args= | grep '^sleep 301$')"
same "no temporary file is left" "" "$(ls -A "$TMPDIR" | grep '^sumela-')"
: > "$HANG_PIDS"
( cd "$M" && . .sumela/git-hooks/_lib.sh && _sumela_tool_secs=97 && _sumela_task_block ) > "$WORK/int.out" 2> /dev/null < /dev/null & p=$!
i=0; while [ "$(wc -l < "$HANG_PIDS")" -lt 2 ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
kill -TERM "$p"; wait "$p" 2> /dev/null
same "interrupted, it takes the tool with it" "2 started, 0 left" "$(hang)"
same "and its timer" "" "$(ps -A -o args= | grep '^sleep 97$')"
same "and its temporary files" "" "$(ls -A "$TMPDIR" | grep '^sumela-')"
cp "$WORK/tool.away" "$M/$TOOL_REL"; cp "$HOOKS/_lib.sh" "$M/.sumela/git-hooks/_lib.sh"; quiet -C "$M" checkout -q main
if command -v python3 > /dev/null 2>&1; then
  python3 -I "$REPO_ROOT/tests/lib/pty_run.py" --cwd "$M" --timeout 30 --log "$WORK/pty.log" -- git switch feature/x; rc=$?
  if [ "$rc" = 126 ]; then echo "  SKIP  no pseudo-terminal here"; else
    same "in a terminal: exit 0" 0 "$rc"; has "the block" "$(cat "$WORK/pty.log")" "-- end of wiki digest ("
    quiet -C "$M" checkout -q main
    python3 -I "$REPO_ROOT/tests/lib/pty_run.py" --cwd "$M" --timeout 30 --log "$WORK/pty.log" -- bash -c 'set -m; git switch feature/x & wait $!; echo "rc=$?"'
    has "as a background job of a terminal it does not stop" "$(cat "$WORK/pty.log")" "rc=0"
    has "and prints the block" "$(cat "$WORK/pty.log")" "-- end of wiki digest ("
  fi
else echo "  SKIP  the terminal cases need python3"; fi

echo "== t_checkout_time =="
ms() { python3 -I -c 'import time; print(int(time.time() * 1000))'; }
# the time the block may add: as written on a developer's machine, twice that on a shared CI runner, four times
# on Windows, where starting a process costs more (R1-32 measured 2.0 and 2.9 s for the block there)
TF=1; [ -z "${CI:-}" ] || TF=2
case "$(uname -s 2>/dev/null)" in MINGW*|MSYS*|CYGWIN*) TF=4 ;; esac
if [ -n "${SKIP_SCALE:-}" ] || ! command -v python3 > /dev/null 2>&1; then echo "  SKIP  the scale fixture"
elif ! wsf_build "$WORK/wsf" > "$WORK/wsf.log" 2>&1 || ! wdf_scale "$WSF_MAIN" "$WSF_DIR" || ! wf_install_tool "$WSF_MAIN"; then bad "the scale fixture"; tail -5 "$WORK/wsf.log"
else
  # the hooks of the main checkout, called as git calls them, with and without the block
  mkdir -p "$WSF_MAIN/.sumela/git-hooks"; cp "$HOOKS/_lib.sh" "$HOOKS/post-checkout" "$HOOKS/post-merge" "$WSF_MAIN/.sumela/git-hooks/"
  T="$WSF_DIR/wt-01"
  timed() {  # <what> <dir> <limit ms | 0> <hook> <arg>...: best of 3, in BEST
    local what="$1" d="$2" lim="$3" h="$WSF_MAIN/.sumela/git-hooks/$4" t0 t1 i
    shift 4; BEST=999999
    for i in 1 2 3; do t0="$(ms)"; ( cd "$d" && "$h" "$@" ) > "$WORK/timed.out" 2>&1; t1="$(ms)"; [ $((t1 - t0)) -lt $BEST ] && BEST=$((t1 - t0)); done
    echo "  time  $what: $BEST ms, $(wc -c < "$WORK/timed.out" | tr -d ' ') B"
    if [ "$lim" != 0 ]; then if [ "$BEST" -le "$lim" ]; then ok "$what: within $lim ms"; else bad "$what: within $lim ms ($BEST)"; fi; fi
  }
  H="$(git -C "$T" rev-parse HEAD)"; P="$(git -C "$T" rev-parse HEAD~1)"
  git -C "$WSF_MAIN" config sumela.checkoutDigest false
  timed "post-checkout, the block off" "$T" 0 post-checkout "$P" "$H" 1; base=$BEST
  git -C "$WSF_MAIN" config --unset sumela.checkoutDigest
  timed "post-checkout, a branch with a record" "$T" $((base + 1000 * TF)) post-checkout "$P" "$H" 1
  has "the block was printed" "$(cat "$WORK/timed.out")" "-- end of wiki digest ("
  H="$(git -C "$WSF_MAIN" rev-parse HEAD)"; P="$(git -C "$WSF_MAIN" rev-parse HEAD~1)"
  timed "post-checkout, the base branch" "$WSF_MAIN" $((base + 1000 * TF)) post-checkout "$P" "$H" 1
  git -C "$WSF_MAIN" update-ref ORIG_HEAD "$P"
  timed "post-merge, $(git -C "$WSF_MAIN" rev-list --merges --count "$P..$H") merges" "$WSF_MAIN" 0 post-merge 0
  cat "$WORK/timed.out"
fi

echo
echo "  $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ] || exit 1
