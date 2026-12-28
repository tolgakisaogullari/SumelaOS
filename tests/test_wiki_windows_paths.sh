#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# tests/test_wiki_windows_paths.sh - what sumela-wiki.sh meets in Git Bash on Windows, made to happen
# here, so a regression shows before the Windows CI jobs run:
#
#   - a path is D:/a/b (`pwd -W`), as git and the PowerShell twin print it, not /d/a/b. Here `pwd -W` is
#     a function that puts C: before the path, and C: in the directory the tool is started from is a link
#     to /, so C:/x names /x while the tool stays in that directory. (On Windows itself nothing is faked:
#     the same checks run on the real thing.)
#   - Git for Windows' awk drops the CR of a CRLF, unless it is given -v BINMODE=3
#     (scripts/lib/sumela-registry.sh). The awk here does so too, on its standard input and on every file
#     it is given, and it fails on an operand such as ./C:/x, a path that is none on Windows.
#   - TMPDIR can hold backslashes, which awk -v reads as escapes.
#   - git takes a backslash in a pathspec for a slash.
#
#   t_every_awk_reads_bytes            each awk of the tool has -v BINMODE=3
#   t_no_operand_guard_breaks_a_drive_path   no "./" is put before C:/x
#   t_the_output_is_the_same           every reading subcommand, and the writes, print and write there what
#                                      they do here, C: before a path aside
#   t_crlf_records                     a record checked out with CRLF reads and keeps its line ends' text
#   t_a_lock_being_removed             mkdir fails for a while where a lock was just released (Windows still
#                                      removes it): waited for by time, not by a number of tries
#   t_messages_name_the_drive          the paths in the refusals and notices
#   t_backslashes_in_tmpdir            lint's record checks with such a TMPDIR
#   t_glob_characters_without_backslash   lint's pathspec for a wiki path with [ ]
#
# Run:  bash tests/test_wiki_windows_paths.sh
# Exit 0 = all assertions passed, 1 = a failure (printed above).
# -----------------------------------------------------------------------------
set -uo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/.." && pwd)"
TOOL_DIR="$REPO_ROOT/.sumela/skills/using-second-brain/scripts"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/wiki-win.XXXXXX")" && [ -n "$WORK" ] && [ -d "$WORK" ] || { echo "FAIL: cannot create a temporary directory (mktemp -d)" >&2; exit 1; }
trap 'rm -rf "$WORK"' EXIT
WORK="$(cd "$WORK" && pwd -P)" && [ -n "$WORK" ] || { echo "FAIL: cannot enter the temporary directory" >&2; exit 1; }
mkdir -p "$WORK/tmp"; export TMPDIR="$WORK/tmp"
# shellcheck source=lib/wiki-fixture.sh
. "$REPO_ROOT/tests/lib/wiki-fixture.sh"
# shellcheck source=lib/wiki-digest-fixture.sh
. "$REPO_ROOT/tests/lib/wiki-digest-fixture.sh"
wf_hermetic_git "$WORK" || { echo "FAIL: wf_hermetic_git"; exit 1; }
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_PREFIX WIKI_PATH SUMELA_SUMMARIES_DIR GIT_LITERAL_PATHSPECS
export XDG_STATE_HOME="$WORK/state"
case "$(uname -s 2>/dev/null)" in MINGW*|MSYS*|CYGWIN*) ON_WINDOWS=true ;; *) ON_WINDOWS=false ;; esac
if [ "$ON_WINDOWS" = true ]; then mkdir -p "$WORK/lad"; LOCALAPPDATA="$(cygpath -w "$WORK/lad")"; export LOCALAPPDATA; fi

PASS=0 FAIL=0
ok()   { echo "  PASS  $1"; PASS=$((PASS + 1)); }
bad()  { echo "  FAIL  $1"; FAIL=$((FAIL + 1)); }
skip() { echo "  SKIP  $1"; }
same() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (expected '$2', got '$3')"; fi; }
has()  { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1 (wanted '$3' in '$2')" ;; esac; }

# --- The Windows made here --------------------------------------------------------------------------
W="$WORK/win"; mkdir -p "$W/bin"
AWK="$(command -v awk)" && GIT="$(command -v git)" || { echo "FAIL: no awk or git"; exit 1; }
if [ "$ON_WINDOWS" = false ]; then
  ln -s / "$W/C:"
  printf 'pwd() { if [ "${1:-}" = -W ]; then case "$PWD" in //*) echo "C:${PWD#/}" ;; *) echo "C:$PWD" ;; esac; else builtin pwd "$@"; fi; }\n' > "$W/pwd.sh"      # read by every bash started with BASH_ENV
  cat > "$W/bin/awk" <<EOF
#!/bin/bash
# awk as Git for Windows has it (tests/test_wiki_windows_paths.sh)
for a in "\$@"; do case "\$a" in ./[A-Za-z]:/*) echo "awk: cannot open file \\\`\$a' for reading" >&2; exit 2 ;; esac; done
case " \$* " in *" BINMODE=3 "*) exec "$AWK" "\$@" ;; esac
n=0 d="\$(mktemp -d "$WORK/awk.XXXXXX")"; args=()
for a in "\$@"; do
  if [ -f "\$a" ]; then n=\$((n + 1)); LC_ALL=C sed "s/\$(printf '\\r')\\\$//" "\$a" > "\$d/\$n"; a="\$d/\$n"; fi
  args[\${#args[@]}]="\$a"
done
LC_ALL=C sed "s/\$(printf '\\r')\\\$//" | "$AWK" "\${args[@]}"; rc=\$?
rm -rf "\$d"; exit \$rc
EOF
  # a backslash in an argument is a slash, but in a format, a pattern or a message
  cat > "$W/bin/git" <<EOF
#!/bin/bash
args=() p=false
for a in "\$@"; do [ "\$p" = false ] || a="\${a//\\\\//}"; [ "\$a" != -- ] || p=true; args[\${#args[@]}]="\$a"; done
exec "$GIT" "\${args[@]}"
EOF
  chmod +x "$W/bin/awk" "$W/bin/git"
fi
# win <dir> <args>...: the tool as it runs on Windows; here <args>...: as it runs here. OUT, ERR, RC
here() { local d="$1"; shift; OUT="$(cd "$W" && "${BASH:-bash}" "$TOOL_DIR/sumela-wiki.sh" -C "$d" "$@" 2> "$WORK/err")"; RC=$?; ERR="$(cat "$WORK/err")"; }
win() {
  if [ "$ON_WINDOWS" = true ]; then here "$@"; return; fi
  local d="$1"; shift
  OUT="$( cd "$W" && BASH_ENV="$W/pwd.sh" PATH="$W/bin:$PATH" OSTYPE="${WIN_OSTYPE:-msys}" TMPDIR="${WIN_TMPDIR:-C:$TMPDIR}" "${BASH:-bash}" "$TOOL_DIR/sumela-wiki.sh" -C "C:$d" "$@" 2> "$WORK/err")"; RC=$?; ERR="$(cat "$WORK/err")"
}
# (the digest shortens the tool's path to a width and counts its own bytes: those two are compared apart)
undrive() { printf '%s' "$1" | sed -e 's|C:/|/|g' -e 's/^\(tool[ :(]\).*/\1/' -e 's/^\(-- end of wiki digest (\)[0-9]* B/\1/'; }
# both <label> <dir> <args>...: the same output, errors and exit code, C: aside
both() {
  local label="$1" o e r; shift
  if [ "$ON_WINDOWS" = true ]; then here "$@"; same "$label: exit code on Windows" "${WANT_RC:-0}" "$RC"; return; fi
  here "$@"; o="$OUT" e="$ERR" r="$RC"; win "$@"
  if [ "$r" = "$RC" ] && [ "$(undrive "$o")" = "$(undrive "$OUT")" ] && [ "$(undrive "$e")" = "$(undrive "$ERR")" ]; then ok "$label (exit $RC)"
  else bad "$label: here exit $r, there $RC; the first lines that differ:"; diff <(undrive "$o"; echo; undrive "$e"; echo) <(undrive "$OUT"; echo; undrive "$ERR"; echo) | head -6 | sed 's/^/        /'; fi
}

echo "== t_both_names_of_git_bash"
mkdir -p "$WORK/none"; for x in msys cygwin; do WIN_OSTYPE=$x win "$WORK/none" eol --check; if [ "$ON_WINDOWS" = true ]; then d="$(cygpath -m "$WORK/none")"; else d="C:$WORK/none"; fi
  has "OSTYPE $x: a path in the drive form" "$ERR" "at or above $d"; done

echo "== t_every_awk_reads_bytes"
left="$(cd "$REPO_ROOT" && LC_ALL=C grep -nE '(^|[^A-Za-z_./"-])awk( |$)' "$TOOL_DIR/sumela-wiki.sh" "$TOOL_DIR"/lib/*.sh scripts/lib/sumela-state.sh |
  LC_ALL=C grep -vE '^[^:]*:[0-9]+:[ ]*#|awk -v BINMODE=3|awk (failed|exit|operand|assignment)' | sed "s|$TOOL_DIR/||")"
same "every awk of the tool is given -v BINMODE=3" "" "$left"
same "no \\302-\\337 range: gawk 4.2.1 (RHEL 8) stops at it" "" "$(LC_ALL=C grep -nF '\302-\337' "$TOOL_DIR"/lib/*.sh | LC_ALL=C grep -v ':[0-9]*:#' | sed "s|$TOOL_DIR/||")"
echo "== t_no_operand_guard_breaks_a_drive_path"
same "no guard takes an absolute path to start with / alone" "" "$(LC_ALL=C grep -nE 'in /\*\) (;;|[a-z]+=)' "$TOOL_DIR"/lib/*.sh | LC_ALL=C grep -F './$' | sed "s|$TOOL_DIR/||")"

wdf_repo "$WORK/r" || { echo "FAIL: building the fixture"; exit 1; }
M="$WORK/r/main"; TODAY="$(date -u +%Y-%m-%d)"; K=2026-10-01-alpha; OLD="$(wdf_ago 45)"; OLD="${OLD%%T*}"
git -C "$M" config sumela.baseRefs origin/main; git -C "$M" config sumela.devKeyClaimed dev-one
mkdir -p "$M/docs/second-brain/wiki"; printf '# Decisions\n\n## AD-01: one\n\n- Status: accepted\n' > "$M/docs/second-brain/wiki/architecture-decisions.md"
wdf_record "$M" 2026-08-01-old dev-one active "" "$OLD" 1 0
wdf_commit "$M" r && git -C "$M" push -q origin main
git -C "$M" worktree add -q -b task/a "$WORK/r/wt" main; wdf_record "$WORK/r/wt" "$K" dev-one active task/a "$TODAY" 3 2
printf 'x\n' > "$WORK/r/wt/x"

echo "== t_the_output_is_the_same"
for d in "$M" "$WORK/r/wt"; do
  n="${d##*/}"
  for a in "digest" "digest --branch" "digest --wip" "digest --team" "digest --fallback" "bases --show" "catalog plans" "search decision" \
           "entry architecture-decisions --list" "entry architecture-decisions AD-01" "entry architecture-decisions --next-id" "task list" "team show" "lint" "lint --changed" "eol --check"; do
    # shellcheck disable=SC2086
    WANT_RC=0 both "$a @ $n" "$d" $a
  done
done
WANT_RC=0 both "task show @ wt" "$WORK/r/wt" task show; WANT_RC=0 both "task show --copies" "$WORK/r/wt" task show --copies
if [ "$ON_WINDOWS" = false ]; then
  win "$WORK/r/wt" digest; same "digest: exit 0, nothing on stderr" "0|" "$RC|$ERR"; has "the digest names the tool with its drive" "$OUT" "tool (runs the commands below): C:/"
  win "$M" digest --fallback; has "...and so does the fallback" "$OUT" "tool: C:/"
fi
# the writes: a rule, an attach to a worktree, a focus file, a merge of two copies
win "$WORK/r/wt" task rule "written from there"; same "task rule: exit 0" "0|" "$RC|$ERR"; has "...the record holds it" "$(cat "$(wdf_file "$WORK/r/wt" "$K")")" "written from there"
git -C "$M" worktree add -q -b task/b "$WORK/r/wb" main; D="$WORK/r/wb"; [ "$ON_WINDOWS" = true ] || D="C:$D"
win "$M" task new "Beta" --key 2026-10-02-beta; same "task new: exit 0" "0|" "$RC|$ERR"
win "$M" task attach --task 2026-10-02-beta --worktree "$D"; same "task attach --worktree: exit 0" "0|" "$RC|$ERR"
[ -f "$(wdf_file "$WORK/r/wb" 2026-10-02-beta)" ] && ok "...the record is in the worktree" || bad "...the record is in the worktree"
win "$WORK/r/wb" team focus "the export"; same "team focus: exit 0" "0|" "$RC|$ERR"

echo "== t_crlf_records"
F="$(wdf_file "$WORK/r/wt" "$K")"; "$AWK" -v BINMODE=3 '{ printf "%s\r\n", $0 }' "$F" > "$WORK/x" && cat "$WORK/x" > "$F"
for a in "digest" "digest --branch" "task show" "task show --rules" "task list" "team show" "lint" "bases --show"; do
  # shellcheck disable=SC2086
  WANT_RC=0 both "a CRLF record: $a" "$WORK/r/wt" $a
done
win "$WORK/r/wt" task rule "after the CRLF checkout"; same "a CRLF record takes a rule: exit 0" "0|" "$RC|$ERR"

echo "== t_a_lock_being_removed"
# Windows keeps a removed directory's name until the last program that holds it open lets go: mkdir fails and
# test -d says no. Here mkdir does so on a lock for three seconds
mkdir -p "$W/mk"; MKDIR="$(command -v mkdir)"
printf '#!/bin/bash\nfor a; do :; done\ncase "$a" in *.lock) [ ! -e "$MK_HELD" ] || { echo "mkdir: $a: Permission denied" >&2; exit 1; } ;; esac\nexec "%s" "$@"\n' "$MKDIR" > "$W/mk/mkdir"; chmod +x "$W/mk/mkdir"
export MK_HELD="$WORK/held"; : > "$MK_HELD"; ( sleep 3; rm -f "$MK_HELD" ) & OUT="$(PATH="$W/mk:$PATH" "${BASH:-bash}" "$TOOL_DIR/sumela-wiki.sh" -C "$WORK/r/wt" task rule "while the lock's name is still taken" 2> "$WORK/err")"; RC=$?; ERR="$(cat "$WORK/err")"
same "task rule waits for it and lands" "0|" "$RC|$ERR"
wait; : > "$MK_HELD"; ( sleep 3; rm -f "$MK_HELD" ) & OUT="$(PATH="$W/mk:$PATH" "${BASH:-bash}" "$TOOL_DIR/sumela-wiki.sh" -C "$WORK/r/wb" team focus "while its name is still taken" 2> "$WORK/err")"; RC=$?; ERR="$(cat "$WORK/err")"
same "...and so does team focus" "0|" "$RC|$ERR"
wait; : > "$MK_HELD"; OUT="$(PATH="$W/mk:$PATH" "${BASH:-bash}" "$TOOL_DIR/sumela-wiki.sh" -C "$WORK/r/wt" task rule "never free" 2> "$WORK/err")"; RC=$?; ERR="$(cat "$WORK/err")"
same "...one that never goes: exit 1" 1 "$RC"; has "...with mkdir's own reason" "$ERR" "Permission denied"; rm -f "$MK_HELD"; unset MK_HELD

# ...and where every pass is slow (a process takes 20 to 40 ms there, three times that here), a live holder is
# still waited for 5 s, not for 50 passes
printf '#!/bin/sh\nsleep 0.3\nexec "%s" "$@"\n' "$MKDIR" > "$W/mk/mkdir"
LKD="$(git -C "$M" rev-parse --path-format=absolute --git-common-dir)/sumela-locks/$K.lock"; mkdir -p "$LKD"; printf '%s %s held -\n' "$$" "$(uname -n)" > "$LKD/owner"
t0=$(date +%s); OUT="$(PATH="$W/mk:$PATH" "${BASH:-bash}" "$TOOL_DIR/sumela-wiki.sh" -C "$WORK/r/wt" task rule "while it is held" 2> "$WORK/err")"; RC=$?; n=$(( $(date +%s) - t0 )); rm -rf "$LKD"
same "a held lock where a pass is slow: exit 3" 3 "$RC"; if [ "$n" -ge 5 ] && [ "$n" -le 12 ]; then ok "...after about 5 s ($n s)"; else bad "...after about 5 s ($n s)"; fi

echo "== t_messages_name_the_drive"
if [ "$ON_WINDOWS" = true ]; then skip "the drive form of the messages (tests/test_wiki_common.ps1 compares the twins there)"
else
  mkdir -p "$WORK/plain/.sumela" "$WORK/plain/docs/second-brain/wiki" "$WORK/none"
  win "$WORK/plain" lint --changed; has "not in a git work tree" "$ERR" "C:$WORK/plain is not in a git work tree"
  win "$WORK/none" digest; has "no install at or above" "$ERR" "at or above C:$WORK/none"
  WANT_RC=3 both "...the same refusal otherwise" "$WORK/none" digest
fi

echo "== t_backslashes_in_tmpdir"
here "$M" lint; o="$OUT"; has "lint finds the record not updated for 30 days" "$o" "W23 "
if [ "$ON_WINDOWS" = true ]; then t="$(cygpath -w "$TMPDIR")"; OUT="$(TMPDIR="$t" "${BASH:-bash}" "$TOOL_DIR/sumela-wiki.sh" -C "$M" lint 2>/dev/null)"
else t="C:$TMPDIR"; WIN_TMPDIR="${t//\//\\}" win "$M" lint; fi
same "...with backslashes in TMPDIR too" "$(undrive "$o")" "$(undrive "$OUT")"

echo "== t_glob_characters_without_backslash"
mkdir -p "$M/kb [a] b/sub"; "$AWK" 'BEGIN { for (i = 0; i < 300; i++) printf "a long line "; print "" }' > "$M/kb [a] b/sub/p.md"; git -C "$M" add -A
WIKI_PATH='kb [a] b' win "$M" lint --staged; has "lint --staged finds a page of a wiki path with brackets" "$OUT" "W03 kb [a] b/sub/p.md:1:"

echo ""
echo "test_wiki_windows_paths.sh: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
