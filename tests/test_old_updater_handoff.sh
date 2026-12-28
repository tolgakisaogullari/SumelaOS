#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# tests/test_old_updater_handoff.sh — running a pre-0.20 updater by mistake is harmless (R1-05b).
#
# Every updater from v0.7.2 to v0.19.0 sources scripts/lib/sumela-gitignore.sh from the NEW
# release's tree (in its reconcile_gitignore) before its version gate and before any CORE write.
# From v0.20.0 that library hands such a run to the release's own updater in --plan mode, which
# exits 2 (only the plan was written). The pull-time notice in .sumela/git-hooks/_lib.sh no longer
# names a bare update.sh [RU-C2].
#
#   t_real_v019_updater_handed_off           the real v0.19.0 update.sh, no terminal, on a v0.19.0
#                                            tree with a forked skill and a forked pre-commit: run
#                                            with --source, through a link of another name, read
#                                            from stdin, under zsh (when installed), against a CRLF
#                                            copy of the library, and
#                                            through the clone it makes (--repo). The forks,
#                                            VERSION and .gitignore are unchanged, git status lists
#                                            only .sumela/.upgrade/, the output is the plan (one
#                                            hand-off, exit 2) that points at the release's
#                                            upgrade procedure, never at --apply-plan in this
#                                            checkout, and the old updater's clone survives,
#                                            named by that pointer. When the base already has
#                                            the release (exit 5) that clone is removed, never a
#                                            --source checkout
#   t_real_v019_updater_with_yes_handed_off  the same with --yes
#   t_real_v019_updater_handed_off_to_a_candidate  the release's tag is only its annotated candidate
#                                            v<target>-rc.1, in a full clone checked out (detached)
#                                            at it: the real v0.19.0 updater, with --source (and
#                                            --yes), is handed off and the plan says it installs a
#                                            release candidate; through --repo, the old updater's
#                                            own depth-1 clone never picks the candidate (it plans
#                                            the newest release, which is the installed one)
#   t_setup_sourcing_unaffected              setup.sh sources the same library, SRC and ROOT set
#                                            included: it still reconciles the .gitignore
#   t_new_updater_not_handed_off             the release's updater (it exports
#                                            SUMELA_UPDATER_SCHEMA=2) plans by itself; stand-in
#                                            callers show each condition of the guard
#   t_notice_says_merge_when_base_has_it     sumela.baseRefs' first ref, else origin/HEAD, is past
#                                            this branch (at, between or above the newest release),
#                                            CRLF, 0.9 vs 0.10, a subdirectory install, a git that
#                                            gets its arguments as Git for Windows' does (MSYS2
#                                            conversion); a partial clone never fetches for it
#   t_notice_names_procedure_otherwise       the migration README, never a bare update.sh, also
#                                            under a caller's set -eo pipefail
#   t_notice_ignores_rc_tags                 a release candidate in the cache, or among the
#                                            upstream's tags (a real probe), shows nothing
#   t_notice_silence_switch                  SUMELA_DISABLE_UPDATE_CHECK, any non-empty value
#
# The release is built from this working tree: a throwaway upstream whose v0.19.0 is the real
# v0.19.0 tree and whose v0.20.0 (or this tree's newer VERSION) is this tree. Without the v0.19.0
# tag in this clone the cases that need it are skipped, and under CI ($CI or $GITHUB_ACTIONS) that
# is a failure. Every run has its own HOME, TMPDIR and an empty global git config (only
# core.autocrlf carries over, for the CRLF lane of tests/run-gitbash-fixtures.sh). Nothing here
# reaches the network, Qdrant or a real install.
#
# Run from anywhere:  bash tests/test_old_updater_handoff.sh
# Exit 0 = all assertions passed, 1 = a failure (printed above).
# -----------------------------------------------------------------------------
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
HOOK_LIB="$REPO_ROOT/.sumela/git-hooks/_lib.sh"
GI_LIB="$REPO_ROOT/scripts/lib/sumela-gitignore.sh"
[ -f "$HOOK_LIB" ] && [ -f "$GI_LIB" ] || { echo "FAIL: $HOOK_LIB or $GI_LIB is missing"; exit 1; }
# shellcheck source=lib/msys-argconv.sh
. "$SCRIPT_DIR/lib/msys-argconv.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/test_old_updater_handoff.XXXXXX")" && [ -n "$WORK" ] && [ -d "$WORK" ] || { echo "FAIL: cannot create a temporary directory (mktemp -d)" >&2; exit 1; }   # a template: macOS mktemp ignores TMPDIR without one
trap 'cd / 2>/dev/null; rm -rf "$WORK"' EXIT
WORK="$(cd "$WORK" && pwd -P)" && [ -n "$WORK" ] || { echo "FAIL: cannot enter the temporary directory" >&2; exit 1; }
# A run that forgot to cd finds no install here, never the checkout this suite started from.
mkdir "$WORK/cwd" && cd "$WORK/cwd" || { echo "FAIL: cannot enter $WORK/cwd"; exit 1; }

is_windows() { case "$(uname -s 2>/dev/null)" in MINGW*|MSYS*|CYGWIN*) return 0 ;; esac; return 1; }
native() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
file_url() { if is_windows; then printf 'file:///%s' "$(native "$1")"; else printf 'file://%s' "$1"; fi; }

# Hermetic: a developer's exported SUMELA_* switches, a hook's git layout, an updater's own
# variables, the caller's HOME and global git config must not change the outcome.
for v in $(env | LC_ALL=C sed -n 's/^\(SUMELA_[A-Za-z0-9_]*\)=.*/\1/p'); do unset "$v"; done
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_PREFIX GIT_ALLOW_PROTOCOL SRC ROOT CLONE_TMP
mkdir -p "$WORK/home" "$WORK/tmp" "$WORK/no-hooks"; : > "$WORK/gitconfig"
autocrlf="$(git config --global --get core.autocrlf 2>/dev/null || true)"
[ -z "$autocrlf" ] || git config --file "$WORK/gitconfig" core.autocrlf "$autocrlf"
export HOME="$WORK/home" GIT_CONFIG_GLOBAL="$WORK/gitconfig" GIT_CONFIG_NOSYSTEM=1
export TMPDIR="$WORK/tmp"   # a run the watchdog stops leaves its temporary files here, removed with $WORK
export QDRANT_HOST=127.0.0.1 QDRANT_PORT=1 XDG_STATE_HOME="$WORK/state"
if is_windows; then mkdir -p "$WORK/localappdata"; LOCALAPPDATA="$(cygpath -w "$WORK/localappdata")"; export LOCALAPPDATA; fi
export SUMELA_SKIP_MEMORY_SETUP=1                    # setup.sh: no pip, no Docker in a fixture
export GIT_AUTHOR_NAME=Fixture GIT_AUTHOR_EMAIL=fixture@example.com GIT_COMMITTER_NAME=Fixture GIT_COMMITTER_EMAIL=fixture@example.com
g() { git -c commit.gpgsign=false -c tag.gpgsign=false -c core.hooksPath="$WORK/no-hooks" -c init.defaultBranch=main "$@"; }

TAB="$(printf '\t')" NL=$'\n'
PASS=0 FAIL=0
ok()   { echo "  PASS  $1"; PASS=$((PASS + 1)); }
bad()  { echo "  FAIL  $1"; FAIL=$((FAIL + 1)); }
skip() { echo "  SKIP  $1"; }
tail_log() { [ -f "$1" ] && tail -n 30 "$1" | sed 's/^/      | /'; }
same() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1"; printf '      expected: %s\n      got:      %s\n' "$2" "$3"; fi; }
has()   { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1 (no '$3' in:)"; printf '%s\n' "$2" | tail -n 15 | sed 's/^/      | /' ;; esac; }
lacks() { case "$2" in *"$3"*) bad "$1 ('$3' in:)"; printf '%s\n' "$2" | tail -n 15 | sed 's/^/      | /' ;; *) ok "$1" ;; esac; }
log_has()   { if LC_ALL=C grep -qF -- "$3" "$2"; then ok "$1"; else bad "$1 (no '$3' in the output)"; tail_log "$2"; fi; }
log_lacks() { if ! LC_ALL=C grep -qF -- "$3" "$2"; then ok "$1"; else bad "$1 ('$3' in the output)"; LC_ALL=C grep -F -- "$3" "$2" | head -3 | sed 's/^/      | /'; fi; }
same_bytes() { if cmp -s "$2" "$3"; then ok "$1"; else bad "$1 ($2 and $3 differ)"; fi; }

HANDOFF_MSG="sumela: this release must be installed by its own updater; running it in plan mode (only .sumela/.upgrade/ is written; nothing is installed)."
PLANNED_MSG="sumela: nothing was installed; only the plan in .sumela/.upgrade/ was written (exit 2)."
handoffs() { local n; n="$(LC_ALL=C grep -cF -- "$HANDOFF_MSG" "$1" 2>/dev/null)"; printf '%s' "${n:-0}"; }   # <log>

# bounded <seconds> <log> <command>...: runs it with stdin from /dev/null in a process group of its
# own; stopped (124) after <seconds>, or as soon as a second hand-off line shows: a guard that
# handed a run to itself would never end.
bounded() {
  local secs="$1" log="$2" pid n=0 h
  shift 2
  set -m
  "$@" < /dev/null > "$log" 2>&1 &
  pid=$!
  set +m
  while kill -0 "$pid" 2>/dev/null; do
    h="$(handoffs "$log")"
    if [ "$n" -ge $((secs * 5)) ] || [ "$h" -ge 2 ]; then
      kill -TERM -- "-$pid" 2>/dev/null || kill -TERM "$pid" 2>/dev/null
      wait "$pid" 2>/dev/null
      echo "(stopped after $((n / 5)) s, $h hand-off lines)" >> "$log"; return 124
    fi
    sleep 0.2; n=$((n + 1))
  done
  wait "$pid"
}
in_dir() { local d="$1"; shift; cd "$d" && exec "$@"; }                         # in_dir <dir> <command>...
in_dir_from() { local d="$1" f="$2"; shift 2; cd "$d" && exec "$@" < "$f"; }    # ... with stdin from <file>

# shims <dir>: a git that ignores GIT_ALLOW_PROTOCOL (so an updater may clone a file:// fixture),
# and a `mktemp -d` that honors TMPDIR (macOS mktemp ignores it without a template), so the clone
# an old updater makes lands in this suite's directory.
shims() {
  mkdir -p "$1"
  printf '#!/bin/sh\nunset GIT_ALLOW_PROTOCOL\nexec "%s" "$@"\n' "$(command -v git)" > "$1/git"
  printf '#!/bin/sh\nif [ "$#" -eq 1 ] && [ "$1" = -d ]; then exec "%s" -d "${TMPDIR:-/tmp}/tmp.XXXXXX"; fi\nexec "%s" "$@"\n' \
    "$(command -v mktemp)" "$(command -v mktemp)" > "$1/mktemp"
  chmod 755 "$1/git" "$1/mktemp"
}
shims "$WORK/bin"
clones_in() { ( cd "$1" && for d in tmp.*; do [ -d "$d/.sumela" ] && printf '%s/%s\n' "$1" "$d"; done ) 2>/dev/null; }   # <tmpdir>
plan_action() { p="$2" LC_ALL=C awk -F '\t' 'BEGIN { p = ENVIRON["p"] } $2 == p { print $1; exit }' "$1" 2>/dev/null; }   # <plan.tsv> <path>
status_outside_upgrade() { g -C "$1" status --porcelain --untracked-files=all | LC_ALL=C grep -v '^?? \.sumela/\.upgrade/'; }

FORK_SKILL=.sumela/skills/brainstorming/SKILL.md
FORK_HOOK=.sumela/git-hooks/pre-commit

# --- The release: v0.19.0 is the real v0.19.0 tree, v<TARGET> this working tree ---------------
HAVE_V019=false
git -C "$REPO_ROOT" cat-file -e v0.19.0:scripts/update.sh 2>/dev/null && HAVE_V019=true
TREE_VER="$(tr -d '[:space:]' < "$REPO_ROOT/.sumela/VERSION")"
TARGET=0.20.0
LC_ALL=C awk -v v="$TREE_VER" 'BEGIN { if (v !~ /^[0-9]+\.[0-9]+\.[0-9]+$/) exit 1; split(v, a, ".")
  exit !(a[1] > 0 || a[2] > 20 || (a[2] == 20 && a[3] > 0)) }' && TARGET="$TREE_VER"
REL="$WORK/release"
build_release() {
  g init -q "$REL" || return 1
  g -C "$REPO_ROOT" -c core.autocrlf=false archive v0.19.0 | tar -x -f - -C "$REL" || return 1
  g -C "$REL" add -A && g -C "$REL" commit -qm "SumelaOS 0.19.0" && g -C "$REL" tag -a -m v0.19.0 v0.19.0 || return 1
  g -C "$REL" rm -rq . > /dev/null || return 1
  ( cd "$REPO_ROOT" && git -c core.quotePath=false ls-files -z --cached --others --exclude-standard |
      while IFS= read -r -d '' p; do [ -f "$p" ] && printf '%s\0' "$p"; done ) > "$WORK/release.list" || return 1
  ( cd "$REPO_ROOT" && tar -c -f - --null -T "$WORK/release.list" ) | tar -x -f - -C "$REL" || return 1
  printf '%s\n' "$TARGET" > "$REL/.sumela/VERSION"
  g -C "$REL" add -A && g -C "$REL" commit -qm "SumelaOS $TARGET" && g -C "$REL" tag -a -m "v$TARGET" "v$TARGET"
}
# The consumer: git archive v0.19.0 (its update.sh is the real 0.19 updater), a forked skill and
# a forked pre-commit, committed. One snapshot, unpacked per case.
CONSUMER_TAR="$WORK/consumer.tar"
build_consumer() {
  local c="$WORK/consumer-template"
  g init -q "$c" || return 1
  g -C "$REL" -c core.autocrlf=false archive v0.19.0 | tar -x -f - -C "$c" || return 1
  g -C "$c" add -A && g -C "$c" commit -qm "vendor SumelaOS 0.19.0" || return 1
  printf '\n<!-- local fork line: the project changed this skill -->\n' >> "$c/$FORK_SKILL"
  printf '# local fork line: the project changed this hook\n' >> "$c/$FORK_HOOK"
  g -C "$c" add -A && g -C "$c" commit -qm "project: fork a skill and the pre-commit hook" || return 1
  ( cd "$WORK" && tar -c -f "$CONSUMER_TAR" consumer-template ) && rm -rf "$c"
}
consumer() {  # <dir>: a fresh copy of the consumer
  mkdir -p "$1.unpack" && tar -x -f "$CONSUMER_TAR" -C "$1.unpack" && mv "$1.unpack/consumer-template" "$1" && rmdir "$1.unpack"
}

echo "Old-updater hand-off and the upgrade notice (release v$TARGET from this tree)"
READY=false
if [ "$HAVE_V019" = true ]; then
  if build_release && build_consumer; then READY=true; else bad "the release (v0.19.0 and v$TARGET) and the v0.19.0 consumer build"; fi
elif [ -n "${CI:-}${GITHUB_ACTIONS:-}" ]; then
  bad "the v0.19.0 tag is in this clone (CI checks out with its tags: fetch-depth 0)"
fi

snapshot() {  # <consumer> <dir>
  mkdir -p "$2" && cp "$1/$FORK_SKILL" "$2/skill" && cp "$1/$FORK_HOOK" "$2/hook" &&
    cp "$1/.sumela/VERSION" "$2/VERSION" && cp "$1/.gitignore" "$2/gitignore"
}
# expect_untouched <label> <consumer> <snapshot dir>: the old updater wrote nothing.
expect_untouched() {
  local l="$1" c="$2" snap="$3"
  same_bytes "$l: the forked skill is unchanged" "$snap/skill" "$c/$FORK_SKILL"
  same_bytes "$l: the forked pre-commit is unchanged" "$snap/hook" "$c/$FORK_HOOK"
  same_bytes "$l: VERSION is unchanged" "$snap/VERSION" "$c/.sumela/VERSION"
  same_bytes "$l: .gitignore is unchanged" "$snap/gitignore" "$c/.gitignore"
  if [ -e "$c/.sumela/.last-update.json" ]; then bad "$l: no provenance record is written"; else ok "$l: no provenance record is written"; fi
  same "$l: git status lists only .sumela/.upgrade/" "" "$(status_outside_upgrade "$c")"
}
# expect_handed_off <label> <consumer> <log> <exit> <snapshot dir>: ... and the release's updater
# planned, once, and the run says nothing was installed.
expect_handed_off() {
  local l="$1" c="$2" log="$3" rc="$4" snap="$5" a f
  same "$l: exit 2 (only the plan was written)" 2 "$rc"
  [ "$rc" = 2 ] || tail_log "$log"
  same "$l: the library hands the run off, once" 1 "$(handoffs "$log")"
  log_has "$l: the output is the release's plan summary" "$log" "=== SumelaOS core update plan: 0.19.0 → $TARGET ==="
  log_has "$l: ... naming the plan file" "$log" "Plan: .sumela/.upgrade/plan.tsv"
  log_has "$l: ... and that nothing was installed" "$log" "$PLANNED_MSG"
  log_has "$l: ... pointing the agent at the release's upgrade procedure" "$log" "Do not apply it here: ask your agent to upgrade by "
  log_has "$l: ... by its README" "$log" "/scripts/sumela-migrations/README.md, which applies the plan on an upgrade branch in its own worktree."
  log_lacks "$l: ... never at --apply-plan in this checkout" "$log" "Apply it: "
  log_lacks "$l: the old updater never got to its own summary" "$log" "=== SumelaOS core update: "
  log_lacks "$l: ... nor to its .gitignore question" "$log" "Add these to .gitignore?"
  expect_untouched "$l" "$c" "$snap"
  for f in "$FORK_SKILL" "$FORK_HOOK"; do
    a="$(plan_action "$c/.sumela/.upgrade/plan.tsv" "$f")"
    case "$a" in keep|merge|conflict) ok "$l: the plan keeps or merges $f ($a)" ;;
      *) bad "$l: the plan keeps or merges $f (row: '${a:-none}')" ;; esac
  done
}
# old_run <case> [<runner>...] -- <arg>...: a fresh consumer, its snapshot, and the real 0.19
# updater run from it (by default: bash scripts/update.sh). Sets c, d, rc.
old_run() {
  local name="$1"; shift
  d="$WORK/$name"; c="$d/c"; mkdir -p "$d"; consumer "$c"; snapshot "$c" "$d/before"
  bounded 180 "$d/log" "$@"; rc=$?
}

# --- t_real_v019_updater_handed_off ------------------------------------------------------------
echo "== t_real_v019_updater_handed_off"
if [ "$READY" = true ]; then
  c="$WORK/t1-check"; consumer "$c"
  same "t1: the consumer runs the real v0.19.0 updater" "$(git -C "$REPO_ROOT" show v0.19.0:scripts/update.sh | git hash-object --stdin)" \
    "$(git hash-object "$c/scripts/update.sh")"
  same "t1: the consumer is clean before the run" "" "$(g -C "$c" status --porcelain --untracked-files=all)"

  old_run t1 in_dir "$WORK/t1/c" bash scripts/update.sh --source "$REL"
  expect_handed_off "t1 --source" "$c" "$d/log" "$rc" "$d/before"

  # Its call site, not its name, identifies the old updater: a link of another name, and the
  # script read from stdin ($0 is "bash"), are handed off too.
  d="$WORK/t1l"; c="$d/c"; mkdir -p "$d"; consumer "$c"; snapshot "$c" "$d/before"
  ln -s "$c/scripts/update.sh" "$d/sumela-up"   # Git Bash without native links copies it: another name all the same
  bounded 180 "$d/log" in_dir "$c" bash "$d/sumela-up" --source "$REL" --yes; rc=$?
  expect_handed_off "t1 link" "$c" "$d/log" "$rc" "$d/before"
  old_run t1s in_dir_from "$WORK/t1s/c" "$WORK/t1s/c/scripts/update.sh" bash -s -- --source "$REL" --yes
  expect_handed_off "t1 stdin" "$c" "$d/log" "$rc" "$d/before"
  if command -v zsh >/dev/null 2>&1; then   # zsh has no FUNCNAME, and $0 there is the library's own path
    old_run t1z in_dir "$WORK/t1z/c" zsh scripts/update.sh --source "$REL" --yes
    expect_handed_off "t1 zsh" "$c" "$d/log" "$rc" "$d/before"
  else skip "t1 zsh: no zsh here"; fi

  # A source whose library has CRLF line endings: its working copy; git holds it with LF (the
  # eol=lf pin normalizes it), so the release's updater sees a clean source.
  RELC="$WORK/release-crlf"; g clone -q "$REL" "$RELC"
  LC_ALL=C awk -v BINMODE=3 '{ sub(/\r$/, ""); printf "%s\r\n", $0 }' "$RELC/scripts/lib/sumela-gitignore.sh" > "$WORK/gi.crlf" &&
    cat "$WORK/gi.crlf" > "$RELC/scripts/lib/sumela-gitignore.sh" && g -C "$RELC" -c core.safecrlf=false add -- scripts/lib/sumela-gitignore.sh
  if [ "$(tr -cd '\r' < "$RELC/scripts/lib/sumela-gitignore.sh" | wc -c | tr -d ' ')" -gt 10 ] &&
     [ -z "$(g -C "$RELC" status --porcelain)" ]; then
    old_run t1c in_dir "$WORK/t1c/c" bash scripts/update.sh --source "$RELC" --yes
    expect_handed_off "t1 crlf" "$c" "$d/log" "$rc" "$d/before"
  else bad "t1 crlf: the fixture library has CRLF line endings, in a clean checkout"; fi

  # Without --source the old updater clones the release and hands that clone over: exec skips
  # its EXIT trap, so the clone survives, and the plan names its upgrade procedure.
  mkdir -p "$WORK/t1r-tmp"
  old_run t1r in_dir "$WORK/t1r/c" env PATH="$WORK/bin:$PATH" TMPDIR="$WORK/t1r-tmp" \
    bash scripts/update.sh --repo "$(file_url "$REL")"
  expect_handed_off "t1 --repo" "$c" "$d/log" "$rc" "$d/before"
  clone="$(clones_in "$WORK/t1r-tmp")"
  if [ -n "$clone" ] && [ "$(printf '%s\n' "$clone" | wc -l | tr -d ' ')" = 1 ]; then
    ok "t1 --repo: the old updater's clone survives the hand-off"
    cb="${clone##*/}"
    log_has "t1 --repo: the plan names that clone's upgrade procedure" "$d/log" "/$cb/scripts/sumela-migrations/README.md, which applies"
  else bad "t1 --repo: the old updater's clone survives the hand-off (found: '$clone')"; fi

  # The base already has the release: the plan refuses (exit 5) and the clone, useless now, goes.
  # A --source checkout is never removed.
  cut_before() {  # <consumer>: main at the release, the consumer on a branch cut before it
    g -C "$1" checkout -q -b feature && g -C "$1" checkout -q main && printf '%s\n' "$TARGET" > "$1/.sumela/VERSION" &&
      g -C "$1" commit -qam "upgrade to $TARGET" && g -C "$1" checkout -q feature && g -C "$1" config sumela.baseRefs main
  }
  for how in source repo; do
    d="$WORK/t1x-$how"; c="$d/c"; mkdir -p "$d/tmp"; consumer "$c"; cut_before "$c"; snapshot "$c" "$d/before"
    if [ "$how" = source ]; then bounded 180 "$d/log" in_dir "$c" bash scripts/update.sh --source "$REL"; rc=$?
    else bounded 180 "$d/log" in_dir "$c" env PATH="$WORK/bin:$PATH" TMPDIR="$d/tmp" bash scripts/update.sh --repo "$(file_url "$REL")"; rc=$?; fi
    same "t1 exit 5 --$how: the base has the release: exit 5" 5 "$rc"
    [ "$rc" = 5 ] || tail_log "$d/log"
    same "t1 exit 5 --$how: handed off once" 1 "$(handoffs "$d/log")"
    log_lacks "t1 exit 5 --$how: ... and no plan claimed" "$d/log" "$PLANNED_MSG"
    expect_untouched "t1 exit 5 --$how" "$c" "$d/before"
  done
  same "t1 exit 5 --repo: the old updater's clone is removed" "" "$(clones_in "$WORK/t1x-repo/tmp")"
  if [ -f "$REL/.sumela/VERSION" ] && [ -d "$REL/.git" ]; then ok "t1 exit 5 --source: the --source checkout stays"
  else bad "t1 exit 5 --source: the --source checkout stays"; fi
else skip "t_real_v019_updater_handed_off (no v0.19.0 tag in this clone)"; fi

# --- t_real_v019_updater_with_yes_handed_off ----------------------------------------------------
echo "== t_real_v019_updater_with_yes_handed_off"
if [ "$READY" = true ]; then
  old_run t2 in_dir "$WORK/t2/c" bash scripts/update.sh --source "$REL" --yes
  expect_handed_off "t2 --yes" "$c" "$d/log" "$rc" "$d/before"
else skip "t_real_v019_updater_with_yes_handed_off (no v0.19.0 tag in this clone)"; fi

# --- t_real_v019_updater_handed_off_to_a_candidate ---------------------------------------------
echo "== t_real_v019_updater_handed_off_to_a_candidate"
if [ "$READY" = true ]; then
  # Before the release is tagged: its commit carries only the annotated candidate, checked out on
  # purpose in a full clone (README step 1).
  RELRC="$WORK/release-rc"
  if g clone -q "$REL" "$RELRC" && g -C "$RELRC" tag -d "v$TARGET" > /dev/null && g -C "$RELRC" tag -a -m "v$TARGET-rc.1" "v$TARGET-rc.1" &&
     g -C "$RELRC" -c advice.detachedHead=false checkout -q "v$TARGET-rc.1"; then
    old_run t5 in_dir "$WORK/t5/c" bash scripts/update.sh --source "$RELRC"
    expect_handed_off "t5 candidate" "$c" "$d/log" "$rc" "$d/before"
    log_has "t5 candidate: the plan says it installs a release candidate" "$d/log" "Source:   v$TARGET-rc.1, a release candidate"
    old_run t5y in_dir "$WORK/t5y/c" bash scripts/update.sh --source "$RELRC" --yes
    expect_handed_off "t5 candidate --yes" "$c" "$d/log" "$rc" "$d/before"
    log_has "t5 candidate --yes: the plan says it installs a release candidate" "$d/log" "Source:   v$TARGET-rc.1, a release candidate"
    # Without --source the old updater clones the default branch, depth 1: a candidate at its tip
    # never counts there; the newest release of that origin is v0.19.0, the installed one.
    mkdir -p "$WORK/t5r-tmp"
    old_run t5r in_dir "$WORK/t5r/c" env PATH="$WORK/bin:$PATH" TMPDIR="$WORK/t5r-tmp" \
      bash scripts/update.sh --repo "$(file_url "$RELRC")"
    same "t5 candidate --repo: exit 2 (only the plan was written)" 2 "$rc"
    [ "$rc" = 2 ] || tail_log "$d/log"
    same "t5 candidate --repo: handed off once" 1 "$(handoffs "$d/log")"
    expect_untouched "t5 candidate --repo" "$c" "$d/before"
    log_has "t5 candidate --repo: the old updater's clone installs the newest release" "$d/log" "installing the newest release, v0.19.0"
    log_has "t5 candidate --repo: ... which is the installed one" "$d/log" "Already on core version 0.19.0"
    log_lacks "t5 candidate --repo: ... and nothing is installed" "$d/log" "Core updated"
  else bad "t5: the candidate-only release clone (v$TARGET deleted, v$TARGET-rc.1 annotated, checked out detached)"; fi
else skip "t_real_v019_updater_handed_off_to_a_candidate (no v0.19.0 tag in this clone)"; fi

# --- t_setup_sourcing_unaffected ------------------------------------------------------------------
echo "== t_setup_sourcing_unaffected"
if [ "$READY" = true ]; then
  p="$WORK/t3/p"; mkdir -p "$p"
  g -C "$REL" -c core.autocrlf=false archive "v$TARGET" | tar -x -f - -C "$p"
  # A project .gitignore that predates the managed list: the marker, one managed line, a line of its own.
  printf '%s\n' "build-output/" "# SumelaOS — per-developer / runtime artifacts (never commit)" ".sumela/local.md" > "$p/.gitignore"
  g init -q "$p" && g -C "$p" add -A && g -C "$p" commit -qm "vendor SumelaOS $TARGET"
  # Every other condition of the guard holds: SRC and ROOT set, $SRC/scripts/update.sh present.
  bounded 180 "$WORK/t3/log" in_dir "$p" env SRC="$REL" ROOT="$p" bash scripts/setup.sh --non-interactive \
    --project-name Demo --project-purpose "a demo fixture" --stacks backend --ides claude --governance solo; rc=$?
  same "t3: setup.sh exits 0" 0 "$rc"
  [ "$rc" = 0 ] || tail_log "$WORK/t3/log"
  same "t3: setup.sh is never handed off" 0 "$(handoffs "$WORK/t3/log")"
  log_has "t3: setup.sh backfills the .gitignore" "$WORK/t3/log" ".gitignore backfilled"
  want="$( . "$REL/scripts/lib/sumela-gitignore.sh" && sumela_gitignore_lines )"
  missing="$(printf '%s\n' "$want" | while IFS= read -r ln; do [ -n "$ln" ] || continue
    tr -d '\r' < "$p/.gitignore" | LC_ALL=C grep -qxF -- "$ln" || printf '%s ' "$ln"; done)"
  same "t3: every managed pattern is in the .gitignore ($(printf '%s\n' "$want" | grep -c .) patterns)" "" "$missing"
  same "t3: the project's own line stays" 1 "$(tr -d '\r' < "$p/.gitignore" | LC_ALL=C grep -cxF 'build-output/')"
  if [ -e "$p/.sumela/.upgrade" ]; then bad "t3: no plan is written"; else ok "t3: no plan is written"; fi
else skip "t_setup_sourcing_unaffected (no v0.19.0 tag in this clone)"; fi

# --- t_new_updater_not_handed_off -----------------------------------------------------------------
echo "== t_new_updater_not_handed_off"
if [ "$READY" = true ]; then
  c="$WORK/t4/c"; mkdir -p "$WORK/t4"; consumer "$c"
  bounded 180 "$WORK/t4/log" in_dir "$c" bash "$REL/scripts/update.sh" --source "$REL" --plan; rc=$?
  same "t4: the release's updater plans (exit 0)" 0 "$rc"
  [ "$rc" = 0 ] || tail_log "$WORK/t4/log"
  same "t4: ... by itself, never handed off" 0 "$(handoffs "$WORK/t4/log")"
  log_has "t4: ... and prints its plan" "$WORK/t4/log" "=== SumelaOS core update plan: 0.19.0 → $TARGET ==="
else skip "t4: the release's updater on a consumer (no v0.19.0 tag in this clone)"; fi
# The guard's conditions, on this tree's library. Stand-in callers source it as an old updater
# does: by name (update.sh, setup.sh), or from a function named reconcile_gitignore (any name).
# A stand-in release updater reports how it was started and exits with $STUB_RC.
s="$WORK/t4s"; mkdir -p "$s/old" "$s/src/scripts/lib" "$s/root"
lib="$s/src/scripts/lib/sumela-gitignore.sh"; cp "$GI_LIB" "$lib"
printf '#!/usr/bin/env bash\necho "handed off: $*; from $(pwd -P)"\nexit "${STUB_RC:-0}"\n' > "$s/src/scripts/update.sh"
printf '#!/usr/bin/env bash\nSRC="$1" ROOT="$2" CLONE_TMP="${3:-}"\n. "%s"\necho continued\n' "$lib" > "$s/old/update.sh"
cp "$s/old/update.sh" "$s/old/setup.sh"
printf '#!/usr/bin/env bash\nSRC="$1" ROOT="$2" CLONE_TMP="${3:-}"\nreconcile_gitignore() { . "%s"; }\nreconcile_gitignore\necho continued\n' "$lib" > "$s/old/sumela-up"
s_root="$(cd "$s/root" && pwd -P)"
caller() { local name="$1"; shift; out="$(cd "$WORK/cwd" && bash "$s/old/$name" "$@" 2>&1)"; rc=$?; }   # <name> <SRC> <ROOT> [<CLONE_TMP>]
SUMELA_UPDATER_SCHEMA=2 caller update.sh "$s/src" "$s/root"
same "t4: SUMELA_UPDATER_SCHEMA=2: a caller named update.sh goes on" "continued" "$out"
SUMELA_UPDATER_SCHEMA=2 caller sumela-up "$s/src" "$s/root"
same "t4: SUMELA_UPDATER_SCHEMA=2: a reconcile_gitignore caller goes on" "continued" "$out"
for name in update.sh sumela-up; do
  caller "$name" "$s/src" "$s/root"
  same "t4: unset, $name: handed off, as --source <SRC> --plan from ROOT, exit 2" \
    "$HANDOFF_MSG|handed off: --source $s/src --plan; from $s_root|$PLANNED_MSG|2" "$(printf '%s' "$out" | tr '\n' '|')|$rc"
done
caller setup.sh "$s/src" "$s/root"
same "t4: a caller named setup.sh goes on" "continued" "$out"
caller update.sh "$s/root" "$s/root"
same "t4: a source without scripts/update.sh: the caller goes on" "continued" "$out"
caller update.sh "$s/src" "$s/no-such-root"
same "t4: a ROOT it cannot enter: the run stops (exit 1), never goes on" "1" "$rc"
lacks "t4: ... and is never handed off either" "$out" "handed off:"
mkdir -p "$s/clone/scripts"; cp "$s/src/scripts/update.sh" "$s/clone/scripts/update.sh"; cp -R "$s/src/scripts/lib" "$s/clone/scripts/lib"
STUB_RC=5 caller update.sh "$s/clone" "$s/root" "$s/root"
same "t4: exit 5 passes through" 5 "$rc"
if [ -d "$s/clone" ] && [ -d "$s/root" ]; then ok "t4: ... and a SRC that is not the old updater's own clone stays"
else bad "t4: ... and a SRC that is not the old updater's own clone stays"; fi
STUB_RC=5 caller update.sh "$s/clone" "$s/root" "$s/clone"
if [ -e "$s/clone" ]; then bad "t4: exit 5: the old updater's own clone (CLONE_TMP = SRC) is removed"
else ok "t4: exit 5: the old updater's own clone (CLONE_TMP = SRC) is removed"; fi

# --- The notice ---------------------------------------------------------------------------------
# notice_repo <repo> <version> [<install-subdir>]: a repository whose install holds this tree's
# _lib.sh at <version> on main. Its upstream.conf names a missing local path, so a probe that
# fires by mistake never reaches the network.
notice_repo() {
  local d="$1" v="$2" sub="${3:-}" inst
  inst="$d${sub:+/$sub}"
  g init -q "$d" && mkdir -p "$inst/.sumela/git-hooks" || return 1
  cp "$HOOK_LIB" "$inst/.sumela/git-hooks/_lib.sh"
  printf '%s\n' "$v" > "$inst/.sumela/VERSION"
  printf '%s\n' "$WORK/no-such-upstream" > "$inst/.sumela/upstream.conf"
  printf '%s\n' .sumela/.update-check "${sub:+$sub/}.sumela/.update-check" > "$d/.gitignore"
  g -C "$d" add -A && g -C "$d" commit -qm "install SumelaOS $v"
}
on_main() {  # <repo> <install-subdir or ""> <version>: commits that VERSION on main, back on feature
  g -C "$1" checkout -q main && printf '%s\n' "$3" > "$1${2:+/$2}/.sumela/VERSION" &&
    g -C "$1" -c core.autocrlf=false commit -qam "SumelaOS $3" && g -C "$1" checkout -q feature
}
cache() { printf '%s\t%s\n' "$(date +%s)" "$3" > "$1${2:+/$2}/.sumela/.update-check"; }   # <repo> <subdir> <remote>: a fresh cache
# notice <repo> <install-subdir or ""> [<VAR=value>...]: what sumela_update_check prints, run from
# the repository's top as a hook runs. The interval is longer than the epoch: no probe starts,
# even without a cache.
notice() {
  local r="$1" sub="$2"; shift 2
  ( cd "$r" && env SUMELA_UPDATE_CHECK_INTERVAL=99999999999 "$@" bash -c \
      '. "$1.sumela/git-hooks/_lib.sh" && sumela_update_check' notice "${sub:+$sub/}" ) 2>&1
}
SILENCE="  (silence: export SUMELA_DISABLE_UPDATE_CHECK=1)"
merge_line() { printf 'sumela: SumelaOS %s is already on %s — merge %s into this branch (you are on %s).%s' "$1" "$2" "$2" "$3" "$SILENCE"; }   # <base ver> <base> <local>
proc_line() { printf "sumela: SumelaOS %s is available (you are on %s). Ask your agent to upgrade by the release's scripts/sumela-migrations/README.md — never run an older update.sh or update.ps1.%s" "$1" "$2" "$SILENCE"; }   # <remote> <local>
git_at_least() { git version | LC_ALL=C awk -v M="$1" -v m="$2" '{ split($3, v, "."); exit !(v[1] > M || (v[1] == M && v[2] >= m)) }'; }

echo "== t_notice_says_merge_when_base_has_it"
r="$WORK/n1"; notice_repo "$r" 0.19.0; g -C "$r" checkout -q -b feature; on_main "$r" "" 0.20.0
g -C "$r" config sumela.baseRefs "main origin/main"; cache "$r" "" 0.20.0
same "n1: the first configured base has the release: merge it" "$(merge_line 0.20.0 main 0.19.0)" "$(notice "$r" "")"
cache "$r" "" 0.21.0
same "n1: a base between this branch and the newest release: merge it first, naming its version" \
  "$(merge_line 0.20.0 main 0.19.0)" "$(notice "$r" "")"
on_main "$r" "" 0.22.0
same "n1: a base above the newest release: merge it" "$(merge_line 0.22.0 main 0.19.0)" "$(notice "$r" "")"
g -C "$r" checkout -q main; printf '0.20.0\r\n' > "$r/.sumela/VERSION"
g -C "$r" -c core.autocrlf=false commit -qam "a CRLF VERSION"; g -C "$r" checkout -q feature
g -C "$r" config sumela.baseRefs "$(printf 'main\r')"; cache "$r" "" 0.20.0
same "n1: a CRLF VERSION on the base, a CR in sumela.baseRefs" "$(merge_line 0.20.0 main 0.19.0)" "$(notice "$r" "")"
g -C "$r" config --unset sumela.baseRefs; g -C "$r" checkout -q main   # the clone's origin/HEAD is main
g clone -q "$r" "$WORK/n1c" && g -C "$WORK/n1c" checkout -q -b topic origin/feature; g -C "$r" checkout -q feature
cache "$WORK/n1c" "" 0.20.0
same "n1: no sumela.baseRefs: origin/HEAD" "$(merge_line 0.20.0 origin/HEAD 0.19.0)" "$(notice "$WORK/n1c" "")"
# Git for Windows' MSYS2 hands git.exe origin/HEAD:.sumela/VERSION as a path list: the base is read by its id.
msys_git_shim "$WORK/msys-bin" "$WORK/msys.converted"
same "n1: ... also when git gets its arguments as on Git for Windows (MSYS2)" "$(merge_line 0.20.0 origin/HEAD 0.19.0)" \
  "$(notice "$WORK/n1c" "" "PATH=$WORK/msys-bin:$PATH")"
same "n1: ... no argument reached git in a form MSYS2 rewrites" "" "$(cat "$WORK/msys.converted" 2>/dev/null)"
r="$WORK/n1m"; notice_repo "$r" 0.19.0 apps/web; g -C "$r" checkout -q -b feature; on_main "$r" apps/web 0.20.0
g -C "$r" config sumela.baseRefs main; cache "$r" apps/web 0.20.0
same "n1: an install in a subdirectory reads the base's <prefix>.sumela/VERSION" "$(merge_line 0.20.0 main 0.19.0)" "$(notice "$r" apps/web)"
r="$WORK/n1n"; notice_repo "$r" 0.9.0; g -C "$r" checkout -q -b feature; on_main "$r" "" 0.9.9
g -C "$r" config sumela.baseRefs main; cache "$r" "" 0.10.0
same "n1: versions compare as numbers (0.9.0 < base 0.9.9 < 0.10.0)" "$(merge_line 0.9.9 main 0.9.0)" "$(notice "$r" "")"
# A partial clone lacks the base's VERSION blob: the notice never fetches it (a pull must not touch
# the network or prompt), and says the procedure, whose --plan refuses on such a base anyway.
if git_at_least 2 44; then
  o="$WORK/n1p-origin"; notice_repo "$o" 0.19.0; g -C "$o" checkout -q -b feature; on_main "$o" "" 0.20.0
  g -C "$o" config uploadpack.allowFilter true
  p="$WORK/n1p"; g clone -q --filter=blob:none "$(file_url "$o")" "$p" 2>/dev/null
  g -C "$p" config sumela.baseRefs origin/main; cache "$p" "" 0.20.0
  # Through the commit id, as the product reads it: MSYS2 hands git.exe origin/main:.sumela/VERSION as a
  # path list. A base that does not resolve counts as present, so the fixture check below fails loudly.
  missing_blob() {
    _id=$(GIT_NO_LAZY_FETCH=1 git -C "$p" rev-parse -q --verify 'origin/main^{commit}') || return 1
    ! GIT_NO_LAZY_FETCH=1 git -C "$p" cat-file -e "$_id:.sumela/VERSION" 2>/dev/null
  }
  if [ -f "$p/.sumela/git-hooks/_lib.sh" ] && missing_blob; then
    same "n1: a partial clone without the base's VERSION blob: the procedure" "$(proc_line 0.20.0 0.19.0)" "$(notice "$p" "")"
    if missing_blob; then ok "n1: ... and nothing was fetched"; else bad "n1: ... and nothing was fetched"; fi
  else bad "n1: the fixture is a partial clone without the base's VERSION blob"; fi
else skip "n1: a partial clone (git older than 2.44 has no GIT_NO_LAZY_FETCH)"; fi

echo "== t_notice_names_procedure_otherwise"
r="$WORK/n2"; notice_repo "$r" 0.19.0; g -C "$r" checkout -q -b feature; g -C "$r" config sumela.baseRefs main; cache "$r" "" 0.20.0
same "n2: the base is where this branch is: the agent procedure" "$(proc_line 0.20.0 0.19.0)" "$(notice "$r" "")"
on_main "$r" "" 0.18.0
same "n2: a base behind this branch: the agent procedure" "$(proc_line 0.20.0 0.19.0)" "$(notice "$r" "")"
on_main "$r" "" 0.20.0; g -C "$r" config sumela.baseRefs "no-such-branch main"
same "n2: a first base that does not resolve: the procedure (the second, which has the release, is not read)" \
  "$(proc_line 0.20.0 0.19.0)" "$(notice "$r" "")"
g -C "$r" config --unset sumela.baseRefs
same "n2: no base at all (no sumela.baseRefs, no origin): the agent procedure" "$(proc_line 0.20.0 0.19.0)" "$(notice "$r" "")"
on_main "$r" "" 0.20.0-rc.1; g -C "$r" config sumela.baseRefs main
same "n2: a release candidate on the base is not a release" "$(proc_line 0.20.0 0.19.0)" "$(notice "$r" "")"
r="$WORK/n2n"; notice_repo "$r" 0.9.0; g -C "$r" checkout -q -b feature; g -C "$r" config sumela.baseRefs main; cache "$r" "" 0.10.0
same "n2: 0.10.0 is newer than 0.9.0" "$(proc_line 0.10.0 0.9.0)" "$(notice "$r" "")"
# A caller under set -eo pipefail: an unset sumela.baseRefs, or a base without the install, must
# not end the caller's shell.
r="$WORK/n2e"; notice_repo "$r" 0.19.0; g -C "$r" checkout -q -b feature; cache "$r" "" 0.20.0
strict() { ( cd "$1" && env SUMELA_UPDATE_CHECK_INTERVAL=99999999999 bash -c \
  'set -eo pipefail; . .sumela/git-hooks/_lib.sh; sumela_update_check; echo after' ) 2>&1; }
same "n2: set -eo pipefail, no sumela.baseRefs: the notice, and the caller goes on" "$(proc_line 0.20.0 0.19.0)${NL}after" "$(strict "$r")"
g -C "$r" checkout -q --orphan empty && g -C "$r" rm -rqf . && g -C "$r" commit -q --allow-empty -m empty && g -C "$r" checkout -q feature
g -C "$r" config sumela.baseRefs empty
same "n2: set -eo pipefail, a base without .sumela/VERSION: the notice, and the caller goes on" "$(proc_line 0.20.0 0.19.0)${NL}after" "$(strict "$r")"

echo "== t_notice_on_a_branch_that_holds_its_base"
# The two-part test of update.sh's base_has_release: a base this branch forked from after the release
# got there is held already (the upgrade worktree after the undo of an older updater's commit);
# the procedure's own upgrade that landed on it after the fork (a new ledger) is not.
r="$WORK/n5"; notice_repo "$r" 0.19.0; printf '0.20.0\n' > "$r/.sumela/VERSION"; g -C "$r" commit -qam "an older updater: 0.20.0"
g -C "$r" checkout -q -b feature; printf '0.19.0\n' > "$r/.sumela/VERSION"; g -C "$r" commit -qam "undo it"
g -C "$r" config sumela.baseRefs main; cache "$r" "" 0.20.0
same "n5: the fork point has the base's version: the procedure, not a merge that changes nothing" "$(proc_line 0.20.0 0.19.0)" "$(notice "$r" "")"
g -C "$r" checkout -q main; echo x > "$r/other.txt"; g -C "$r" add other.txt; g -C "$r" commit -qm other; g -C "$r" checkout -q feature
same "n5: ... also once the base moved on by other commits" "$(proc_line 0.20.0 0.19.0)" "$(notice "$r" "")"
g -C "$r" checkout -q main; mkdir -p "$r/.sumela/migrations-applied"; echo done > "$r/.sumela/migrations-applied/upgrade-03@0.20.0"
g -C "$r" add -A; g -C "$r" commit -qm "the upgrade, by the procedure"; g -C "$r" checkout -q feature
same "n5: a ledger of that version the fork point lacks: merge the base" "$(merge_line 0.20.0 main 0.19.0)" "$(notice "$r" "")"

echo "== t_notice_ignores_rc_tags"
r="$WORK/n3"; notice_repo "$r" 0.19.0; cache "$r" "" 0.20.0-rc.1
same "n3: a release candidate in the cache shows nothing" "" "$(notice "$r" "")"
# The real probe, against a local upstream (through a git that allows the file transport): its
# tags hold release candidates above the newest release.
up="$WORK/n3up"; g init -q "$up" && g -C "$up" commit -q --allow-empty -m one &&
  g -C "$up" tag v0.19.0 && g -C "$up" tag v0.20.0-rc.1 && g -C "$up" tag v0.21.0-rc.2
native "$up" > "$r/.sumela/upstream.conf"; printf '\n' >> "$r/.sumela/upstream.conf"
rm -f "$r/.sumela/.update-check"
out="$( cd "$r" && env PATH="$WORK/bin:$PATH" bash -c '. .sumela/git-hooks/_lib.sh && sumela_update_check' 2>&1 )"
n=0; got=""
while [ "$n" -lt 100 ]; do   # the probe runs in the background: up to 20 s
  got="$(awk 'NR == 1 { print $2 }' "$r/.sumela/.update-check" 2>/dev/null)"
  [ -n "$got" ] && break
  sleep 0.2; n=$((n + 1))
done
same "n3: the probe caches the newest release, never a release candidate" "0.19.0" "$got"
same "n3: ... and nothing shows (an expired cache shows nothing on that pull)" "" "$out"
same "n3: the next pull shows nothing either" "" "$(notice "$r" "")"

echo "== t_notice_silence_switch"
r="$WORK/n4"; notice_repo "$r" 0.19.0; cache "$r" "" 0.20.0
same "n4: without the switch the notice shows, naming the switch" "$(proc_line 0.20.0 0.19.0)" "$(notice "$r" "")"
same "n4: SUMELA_DISABLE_UPDATE_CHECK=1 silences it" "" "$(notice "$r" "" SUMELA_DISABLE_UPDATE_CHECK=1)"
same "n4: ... and so does any non-empty value (0)" "" "$(notice "$r" "" SUMELA_DISABLE_UPDATE_CHECK=0)"
printf '1\t0.20.0\n' > "$r/.sumela/.update-check"
same "n4: an expired cache under the switch: nothing shows" "" "$(notice "$r" "" SUMELA_DISABLE_UPDATE_CHECK=1 SUMELA_UPDATE_CHECK_INTERVAL=1)"
same "n4: ... and no probe claims the cache" "1${TAB}0.20.0" "$(cat "$r/.sumela/.update-check")"

echo ""
echo "  $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ] || exit 1
