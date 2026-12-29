#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# tests/run-gitbash-fixtures.sh - runs the bash suites that touch tracked text, one process each.
#
# The CI "windows" job runs it under Git Bash after `git config --global core.autocrlf true`,
# Git for Windows' installer default: every repository a suite creates then checks text out
# with CRLF, and a reader that forgets to strip "\r" fails here [RU-C3]. The job runs it once
# more after `Set-Culture tr-TR`, so the PowerShell twins a suite starts run under tr-TR
# [RU-M2]. tests/smoke.sh runs the same suites on Linux and macOS; tests/test_fixture_runners.sh
# tests this file.
#
# Suites, each that exists: tests/test_wiki_*.sh, tests/test_memory_commit_flow.sh, tests/test_update_merge.sh,
# tests/test_migrate_runner.sh, tests/test_migration_notes.sh, tests/test_registry_parity.sh,
# tests/test_status_rows.sh, tests/test_old_updater_handoff.sh, tests/test_setup_gitattributes.sh,
# tests/test_refresh_lines.sh, tests/test_hook_task_block.sh (the SUITES list below). Each runs under this bash, with the repository root as working
# directory and stdin from /dev/null, and passes when it exits 0.
#
# --only NAME[,NAME...] runs only the named suites; --except NAME[,NAME...] runs every other
# suite. A NAME is a suite's file name that the list covers (test_migrate_runner.sh, or
# test_wiki_task_merge.sh for test_wiki_*.sh). A name the list does not cover, an empty name or
# list, a name given twice, both options, or one option given twice is a usage error, and so is
# an --only name with no such file in tests/: a typo never runs zero suites. The header says
# which selection ran. The CI job splits each culture's suites across lanes this way (--only for
# the slow ones, --except all of those for the rest), so no lane reaches the time limit and a suite
# added to the list runs in the --except lane.
#
# Before any suite, a self-check sends two throwaway suites down the same path. One runs
# "exit 3" and must fail with 3. The other must pass, and it reports how a repository it
# creates checks text out. With --require-crlf, that must be CRLF, the condition the CI job
# exists for. A failed self-check stops the run with exit 2 instead of passing.
#
# What a failing suite printed is shown in two parts, so a failure far from the end of a long
# log is never lost. First every failure line before the last 60 lines, each with the 6 lines
# after it, as one excerpt of at most 400 lines (a cut says how many lines it left out). Then
# the last 60 lines. A failure line starts with FAIL or FAILED, or holds Exception, Traceback,
# fatal:, error:, [stderr] or a bash "line N:" error; a line that starts with PASS or SKIP never
# is one. "[line N]" gives a block's place in the full log. git's line-ending warnings ("LF will
# be replaced by CRLF"), which crowd a log under core.autocrlf=true, are left out of what is
# shown and counted on one line. The suite itself sees its output unchanged.
#
# A suite reads today's date once, at its start, and the tool it tests reads the clock at every
# call. A suite that fails while the day (UTC) changed under it is therefore run once more from the
# start, and that second run decides; the output says so. One ended at the time limit is not.
#
# SUMELA_FIXTURE_LOG_DIR=<dir> saves the full log of each failing suite as <dir>/<suite>.log
# (the CI job uploads that directory). Under Git Bash a Windows path is accepted.
#
# The CI condition on another machine, without touching your own git config (git 2.32+; like
# the CI runner, this global config holds no user identity, so a suite sets its own):
#   cfg="$(mktemp)"; git config --file "$cfg" core.autocrlf true
#   GIT_CONFIG_GLOBAL="$cfg" bash tests/run-gitbash-fixtures.sh --require-crlf
#
# Usage: bash tests/run-gitbash-fixtures.sh [--require-crlf] [--only NAME[,NAME...] | --except NAME[,NAME...]]
# Exit 0 = every suite run passed, or none ran ("0 suites"); 1 = a suite failed (its failure
# lines and the tail of its output are printed); 2 = usage error, or the self-check failed.
# -----------------------------------------------------------------------------
if [ -z "${BASH_VERSION:-}" ]; then
  echo "run-gitbash-fixtures: run it with bash: bash tests/run-gitbash-fixtures.sh" >&2
  exit 2
fi
set -uo pipefail

# The suites, in the order they run: file names in tests/, or a pattern of them. One line, as
# tests/test_fixture_runners.sh reads it from here.
SUITES=('test_wiki_*.sh' test_memory_commit_flow.sh test_update_merge.sh test_migrate_runner.sh test_migration_notes.sh test_registry_parity.sh test_status_rows.sh test_old_updater_handoff.sh test_setup_gitattributes.sh test_refresh_lines.sh test_hook_task_block.sh)

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$TESTS_DIR/.." && pwd)"

usage() { echo "usage: bash tests/run-gitbash-fixtures.sh [--require-crlf] [--only NAME[,NAME...] | --except NAME[,NAME...]]"; }
usage_error() { echo "run-gitbash-fixtures: $1" >&2; usage >&2; exit 2; }
require_crlf=0 select_mode="" select_list=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --require-crlf) require_crlf=1 ;;
    --only|--except)
      if [ "$select_mode" = "${1#--}" ]; then usage_error "$1 is given twice"; fi
      if [ -n "$select_mode" ]; then usage_error "--only and --except do not go together"; fi
      [ "$#" -ge 2 ] || usage_error "$1 needs a suite name"
      select_mode="${1#--}" select_list="$2"
      shift ;;
    -h|--help) usage; echo "Runs the bash suites that touch tracked text; see the header of this file."; exit 0 ;;
    *) usage_error "unknown argument '$1'" ;;
  esac
  shift
done

# in_list <name>: the name is a suite's file name that SUITES covers.
in_list() {
  local p
  case "$1" in '' | *[![:alnum:]._-]*) return 1 ;; esac   # a file name: no path, no pattern
  for p in "${SUITES[@]}"; do
    case "$1" in $p) return 0 ;; esac                       # $p unquoted: it may be a pattern
  done
  return 1
}

# selected: the names given, as ",name,name,"; every one checked before anything runs.
selected=","
selection="all suites in the list"
if [ -n "$select_mode" ]; then
  [ -n "$select_list" ] || usage_error "--$select_mode needs a suite name, not an empty list"
  rest="$select_list,"
  while [ -n "$rest" ]; do
    name="${rest%%,*}" rest="${rest#*,}"
    [ -n "$name" ] || usage_error "--$select_mode '$select_list': an empty suite name"
    in_list "$name" || usage_error "--$select_mode: '$name' is not a suite this runner lists (${SUITES[*]})"
    case "$selected" in *",$name,"*) usage_error "--$select_mode: '$name' is given twice" ;; esac
    if [ "$select_mode" = only ] && [ ! -f "$TESTS_DIR/$name" ]; then
      usage_error "--only: there is no suite tests/$name"
    fi
    selected="$selected$name,"
  done
  if [ "$select_mode" = only ]; then selection="only ${select_list//,/, }"
  else selection="every suite except ${select_list//,/, }"; fi
fi

# runs <name>: the selection includes this suite.
runs() {
  case "$select_mode,$selected" in
    only,*",$1,"*) return 0 ;;
    only,*) return 1 ;;
    except,*",$1,"*) return 1 ;;
  esac
  return 0
}

TAIL_LINES=60
CONTEXT_LINES=6      # lines shown after each failure line
EXCERPT_CAP=400      # lines of failure excerpt shown per suite, before its tail

LOG_DIR="${SUMELA_FIXTURE_LOG_DIR:-}"
if [ -n "$LOG_DIR" ] && command -v cygpath >/dev/null 2>&1; then
  # Git Bash: D:\a\_temp\logs becomes /d/a/_temp/logs; if that fails, the path is used as given.
  LOG_DIR="$(cygpath -u "$LOG_DIR")" && [ -n "$LOG_DIR" ] || LOG_DIR="$SUMELA_FIXTURE_LOG_DIR"
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/sumela-gitbash-fixtures.XXXXXX")" || {
  echo "run-gitbash-fixtures: cannot create a temporary directory" >&2
  exit 2
}
trap 'rm -rf "$WORK"' EXIT

# run_suite <script> <log>: runs the script the way every suite runs; returns its exit status.
# SUMELA_FIXTURE_SUITE_LIMIT=<seconds>: a suite that runs longer is ended (exit 124) and its log shown,
# so the log says where it hung; without it a lane cut at the job's limit leaves no log at all.
SUITE_LIMIT="${SUMELA_FIXTURE_SUITE_LIMIT:-}"
case "$SUITE_LIMIT" in *[!0-9]*) SUITE_LIMIT="" ;; esac
command -v timeout >/dev/null 2>&1 || SUITE_LIMIT=""
run_suite() {
  local rc
  (cd "$REPO_ROOT" && exec ${SUITE_LIMIT:+timeout -k 30 "$SUITE_LIMIT"} "$BASH" "$1") </dev/null >"$2" 2>&1
  rc=$?
  [ -z "$SUITE_LIMIT" ] || [ "$rc" -ne 124 ] || printf '\n  FAIL  ended after %s s: the suite hung or is too slow; its last lines are above\n' "$SUITE_LIMIT" >>"$2"
  return "$rc"
}

# day: today, UTC. SUMELA_FIXTURE_DAY_FILE=<file>: read from there; for tests/test_fixture_runners.sh.
day() { if [ -n "${SUMELA_FIXTURE_DAY_FILE:-}" ]; then cat "$SUMELA_FIXTURE_DAY_FILE"; else date -u +%Y-%m-%d; fi; }

# The excerpt of a log, as the header describes; tests/run-ps-fixtures.ps1 prints the same.
# POSIX awk (BWK awk, mawk, gawk), run under LC_ALL=C so any bytes pass through unchanged.
EXCERPT_AWK='
function noun(k)        { return k == 1 ? "line" : "lines" }
function fail_line(s)   { return s ~ /^[ \t]*FAIL(ED)?$/ || s ~ /^[ \t]*FAIL(ED)?[^A-Za-z0-9_]/ }
function verdict_ok(s)  { return s ~ /^[ \t]*(PASS|SKIP)$/ || s ~ /^[ \t]*(PASS|SKIP)[^A-Za-z0-9_]/ }
function eol_warning(s) {
  return s ~ /warning: .*(LF will be replaced by CRLF|CRLF will be replaced by LF)/ ||
         s ~ /^[ \t]*The file will have its original line endings in your working directory[ \t]*$/
}
function failure_line(s) {
  if (fail_line(s)) return 1
  if (verdict_ok(s)) return 0
  return s ~ /Exception|Traceback|\[stderr\]|[Ff][Aa][Tt][Aa][Ll]:|[Ee][Rr][Rr][Oo][Rr]:|: line [0-9]+: /
}
BEGIN { tailn += 0; ctx += 0; cap += 0 }
{ sub(/\r$/, "") }
$0 != "" { lastraw = NR }
!fail_line($0) && eol_warning($0) { warnings++; next }
{ n++; text[n] = $0; at[n] = NR }
END {
  if (lastraw == 0) { print "    (no output)"; exit }
  while (n > 0 && at[n] > lastraw) n--         # trailing empty lines, as the PowerShell runner drops them
  if (warnings > 0) printf "    [%d %s of git line-ending warnings (\"LF will be replaced by CRLF\") left out]\n", warnings, noun(warnings)
  if (n == 0) { print "    (no other output)"; exit }
  t = n - tailn; if (t < 0) t = 0              # lines 1..t come before the tail
  found = 0
  for (i = 1; i <= t; i++) {
    if (!failure_line(text[i])) continue
    found++; failure[i] = 1
    for (j = i; j <= i + ctx && j <= t; j++) keep[j] = 1
  }
  if (found > 0) {
    printf "    [failure lines before the last %d lines: %d, each shown with up to %d lines after it]\n", tailn, found, ctx
    shown = 0; prev = -1; cut = 0; cutfail = 0
    for (i = 1; i <= t; i++) {
      if (!(i in keep)) continue
      if (shown >= cap) { cut++; if (i in failure) cutfail++; continue }
      if (i != prev + 1) printf "    [line %d]\n", at[i]
      print "    " text[i]; shown++; prev = i
    }
    if (cut > 0) printf "    [the excerpt stops at %d lines; not shown: %d more %s, failure lines among them: %d]\n", cap, cut, noun(cut), cutfail
    printf "    [the last %d lines, from line %d]\n", n - t, at[t + 1]
  } else if (t > 0) {
    printf "    [%d earlier %s omitted]\n", t, noun(t)
  }
  for (i = t + 1; i <= n; i++) print "    " text[i]
}'

# print_log <log>: what a failing suite printed, indented: its failure excerpt, then its tail.
print_log() {
  if [ ! -s "$1" ]; then echo "    (no output)"; return; fi
  LC_ALL=C awk -v tailn="$TAIL_LINES" -v ctx="$CONTEXT_LINES" -v cap="$EXCERPT_CAP" "$EXCERPT_AWK" "$1"
}

# save_log <log> <suite name>: with SUMELA_FIXTURE_LOG_DIR set, keeps the full log there.
save_log() {
  [ -n "$LOG_DIR" ] || return 0
  if mkdir -p "$LOG_DIR" && cp "$1" "$LOG_DIR/$2.log"; then
    echo "    [full log: $LOG_DIR/$2.log]"
  else
    echo "    [could not save the full log in $LOG_DIR: see the error above]"
  fi
}

autocrlf="$(git -C "$REPO_ROOT" config --get core.autocrlf || echo unset)"
listed="${SUITES[*]}"
echo "Bash fixtures (tests/${listed// /, })"
echo "  selection:     $selection"
echo "  bash:          $BASH_VERSION ($(uname -s))"
echo "  core.autocrlf: $autocrlf"
[ -z "$LOG_DIR" ] || echo "  full logs:     $LOG_DIR (each failing suite's)"

# --- Self-check: the path every suite takes must tell a failure from a pass ----------------
check="$WORK/self-check"
mkdir "$check"
cat >"$check/pass.sh" <<'EOF'
echo "probe ok"
# How a repository this suite creates checks text out: core.autocrlf and the rest of git's config.
eol=unknown
if mkdir "${0%/*}/eol-probe" && cd "${0%/*}/eol-probe" && git init -q . && printf 'a\nb\n' >f &&
   git add f && git checkout-index --prefix=co/ -- f; then
  if [ -n "$(LC_ALL=C tr -cd '\r' <co/f)" ]; then eol=crlf; else eol=lf; fi   # tr: a Windows grep may drop CRs
fi
echo "eol $eol"
EOF
printf 'echo "failing on purpose"\nexit 3\n' >"$check/fail.sh"
run_suite "$check/pass.sh" "$check/pass.log"; pass_rc=$?
run_suite "$check/fail.sh" "$check/fail.log"; fail_rc=$?
eol="$(LC_ALL=C sed -n 's/^eol \([a-z]*\)$/\1/p' "$check/pass.log")"
problem=""
if [ "$fail_rc" -ne 3 ]; then
  problem="a suite that runs \"exit 3\" gave exit $fail_rc"
elif [ "$pass_rc" -ne 0 ]; then
  problem="a suite that passes gave exit $pass_rc"
elif ! LC_ALL=C grep -q '^probe ok$' "$check/pass.log"; then
  problem="the output of the passing suite was not captured"
elif [ "$require_crlf" -eq 1 ] && [ "$eol" != crlf ]; then
  problem="--require-crlf: a repository a suite creates checks text out with ${eol:-unknown} line endings, not CRLF (core.autocrlf: $autocrlf)"
fi
if [ -n "$problem" ]; then
  echo "  self-check FAILED: $problem"
  echo "  passing suite output:"; print_log "$check/pass.log"
  echo "  failing suite output:"; print_log "$check/fail.log"
  exit 2
fi
echo "  checkouts:     ${eol:-unknown} line endings in a repository a suite creates"
echo "  self-check:    ok (a failing suite gives exit 3, a passing one exit 0)"

# --- The suites ------------------------------------------------------------------------------
total=0 failed=0
for pattern in "${SUITES[@]}"; do
  for suite in "$TESTS_DIR"/$pattern; do          # $pattern unquoted: it is a glob
    [ -f "$suite" ] || continue                   # a pattern that matched nothing stays literal
    name="${suite##*/}"
    runs "$name" || continue                      # --only or --except leaves it out
    log="$WORK/$name.log"
    total=$((total + 1))
    started=$SECONDS day0="$(day)"
    run_suite "$suite" "$log"; rc=$?
    if [ "$rc" -ne 0 ] && [ "$rc" -ne 124 ] && [ "$(day)" != "$day0" ]; then
      echo "  AGAIN $name (exit $rc, $((SECONDS - started)) s): the day changed while it ran, so it runs once more"
      save_log "$log" "$name.first-run"
      started=$SECONDS
      run_suite "$suite" "$log"; rc=$?
    fi
    if [ "$rc" -eq 0 ]; then
      echo "  PASS  $name ($((SECONDS - started)) s)"
    else
      failed=$((failed + 1))
      echo "  FAIL  $name (exit $rc, $((SECONDS - started)) s)"
      save_log "$log" "$name"
      print_log "$log"
    fi
  done
done

if [ "$total" -eq 0 ]; then echo "0 suites"; else echo "$total suites, $failed failed"; fi
[ "$failed" -eq 0 ] || exit 1
exit 0
