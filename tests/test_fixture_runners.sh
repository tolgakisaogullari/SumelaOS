#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# tests/test_fixture_runners.sh - the two CI fixture runners count, report and refuse correctly.
#
# tests/run-ps-fixtures.ps1 and tests/run-gitbash-fixtures.sh decide whether the CI "windows"
# job is green, and every Windows acceptance in Release 1 rests on them. A runner that stopped
# counting failures, or stopped finding suites, would turn that job green while suites fail.
# This suite copies each runner into a throwaway repository with planted passing and failing
# suites. It checks the exit code, the PASS and FAIL lines and the "N suites, M failed"
# summary, and also the usage errors (exit 2), "0 suites", --require-crlf, and that
# -Culture tr-TR reaches the processes a suite starts. For a failing suite with a long log it
# checks what both runners show, the same way: a FAIL line far from the end with the lines
# after it, git's line-ending warnings counted instead of shown (real ones from git, too), the
# 400-line cap on the excerpt, and the full log saved under SUMELA_FIXTURE_LOG_DIR.
# For --only and --except (-Only and -Except) it checks which suites run, every way a selection
# is refused, and that the CI job's lanes, by the gb_args and ps_args in
# .github/workflows/sumela-validate.yml, run every suite of their set exactly once. A suite that
# fails while the day (UTC) changes under it must run once more, and only once, in both runners.
#
# Needs bash and git. The PowerShell half needs pwsh (SKIP without it) and runs outside Windows,
# where LC_ALL selects the culture. On Windows the CI job relies on the runner's own self-check.
# Run from anywhere:  bash tests/test_fixture_runners.sh
# Exit 0 = all assertions passed, 1 = a failure (printed above).
# -----------------------------------------------------------------------------
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
GB_RUNNER="$SCRIPT_DIR/run-gitbash-fixtures.sh"
PS_RUNNER="$SCRIPT_DIR/run-ps-fixtures.ps1"

WORK="$(mktemp -d)" && [ -n "$WORK" ] && [ -d "$WORK" ] || { echo "FAIL: cannot create a temporary directory (mktemp -d)" >&2; exit 1; }
trap 'rm -rf "$WORK"' EXIT
unset SUMELA_FIXTURE_LOG_DIR        # set only by the runs that check the saved full logs

PASS=0 FAIL=0
ok()   { echo "  PASS  $1"; PASS=$((PASS + 1)); }
bad()  { echo "  FAIL  $1"; FAIL=$((FAIL + 1)); }
skip() { echo "  SKIP  $1"; }

# Every run reads this file as stdin. A suite that inherited it, instead of the empty stdin
# the runner must give it, would read a line.
printf 'planted input\n' >"$WORK/stdin.txt"

# run <log> <command...>: runs the command, writes its output with CRs stripped to <log>, sets RC.
RC=0
run() {
  local log="$1"
  shift
  "$@" <"$WORK/stdin.txt" >"$log.raw" 2>&1
  RC=$?
  tr -d '\r' <"$log.raw" >"$log"
}
# rc_is <label> <expected exit code>: about the last run
rc_is() { if [ "$RC" = "$2" ]; then ok "$1"; else bad "$1 (expected exit $2, got $RC)"; fi; }
# has <label> <log> <text>: the log contains the text (a fixed string)
has() {
  if LC_ALL=C grep -qF -- "$3" "$2"; then ok "$1"; return; fi
  bad "$1 (missing: $3)"
  LC_ALL=C sed -n '1,40p' "$2" | sed 's/^/      | /'
}
# lacks <label> <log> <text>
lacks() { if LC_ALL=C grep -qF -- "$3" "$2"; then bad "$1 (unexpected: $3)"; else ok "$1"; fi; }
# last_is <label> <log> <line>
last_is() {
  local last
  last="$(LC_ALL=C sed -n '$p' "$2")"
  if [ "$last" = "$3" ]; then ok "$1"; else bad "$1 (expected the last line [$3], got [$last])"; fi
}
# section <log> <suite>: what a runner printed below the FAIL line of one suite
section() {
  LC_ALL=C awk -v s="  FAIL  $2 (" 'index($0, s) == 1 { on = 1; next }
    /^  (PASS|FAIL)  [^ ]/ || /^[0-9]+ suites/ { on = 0 } on' "$1"
}

# The planted long and flood suites print the same lines in both runners' fixtures:
#   long:  lines 1-200 "  PASS  early check N.", 201 "  FAIL  the far-away check", 202-203 its
#          details, 204-503 git line-ending warnings, 504-603 "  PASS  late check N.", and
#          604 "300 passed, 1 failed"; it exits 1
#   flood: 1000 lines "  FAIL  flood NNNN.", then 60 lines "  PASS  flood tail N."; it exits 1
# excerpt_checks <log> <long suite> <flood suite>: what both runners show for them.
excerpt_checks() {
  local log="$1" n
  has   "a long failing suite gets a FAIL line" "$log" "  FAIL  $2 (exit 1,"
  has   "...its failure lines before the tail are counted" "$log" "    [failure lines before the last 60 lines: 1, each shown with up to 6 lines after it]"
  has   "...a FAIL line 400 lines before the end is shown, with its place in the log" "$log" "    [line 201]"
  has   "...the FAIL line itself" "$log" "      FAIL  the far-away check"
  has   "...the lines after it" "$log" "        got:      2"
  has   "...6 of them, git's warnings skipped" "$log" "      PASS  late check 4."
  lacks "...and no more" "$log" "PASS  late check 5."
  lacks "a passing line far from any failure is not shown" "$log" "PASS  early check 100."
  has   "git's line-ending warnings are counted on one line" "$log" "    [300 lines of git line-ending warnings (\"LF will be replaced by CRLF\") left out]"
  lacks "...and never shown" "$log" "LF will be replaced by CRLF the next time"
  has   "the tail follows, with its place in the log" "$log" "    [the last 60 lines, from line 545]"
  has   "...up to the suite's last line" "$log" "    300 passed, 1 failed"
  has   "a flood of failure lines gets a FAIL line" "$log" "  FAIL  $3 (exit 1,"
  has   "...its excerpt stops at 400 lines and says what it left out" "$log" "    [the excerpt stops at 400 lines; not shown: 600 more lines, failure lines among them: 600]"
  n="$(LC_ALL=C grep -c 'FAIL  flood ' "$log")"
  if [ "$n" = 400 ]; then ok "...it shows 400 of its failure lines"; else bad "...it shows 400 of its failure lines (got $n)"; fi
  has   "...the first 400" "$log" "      FAIL  flood 0001."
  has   "...through the 400th" "$log" "      FAIL  flood 0400."
  lacks "...and not the 401st" "$log" "FAIL  flood 0401."
  has   "...then its tail" "$log" "      PASS  flood tail 60."
}

# saved_log_checks <log> <full-log dir> <long suite> <passing suite> <header label>
saved_log_checks() {
  local log="$1" dir="$2" saved="$2/$3.log" n
  has   "the header names the directory of the full logs" "$log" "$5$dir (each failing suite's)"
  has   "a failing suite names its full log" "$log" "    [full log: $saved]"
  if [ ! -f "$saved" ]; then
    bad "...which is saved ($saved is missing)"
  else
    n="$(LC_ALL=C grep -c 'LF will be replaced by CRLF the next time' "$saved")"
    if [ "$(wc -l <"$saved" | tr -d ' ')" = 604 ] && [ "$n" = 300 ] &&
       LC_ALL=C grep -qx '  FAIL  the far-away check' "$saved" &&
       [ "$(LC_ALL=C sed -n '$p' "$saved")" = "300 passed, 1 failed" ]; then
      ok "...and holds every line the suite printed, the warnings too"
    else
      bad "...and holds every line the suite printed, the warnings too ($(wc -l <"$saved" | tr -d ' ') lines, $n warnings)"
    fi
  fi
  if [ -e "$dir/$4.log" ]; then bad "a passing suite's log is not saved"; else ok "a passing suite's log is not saved"; fi
}

# =============================================================================================
echo "Git Bash runner (tests/run-gitbash-fixtures.sh)"
GB="$WORK/gb repo"                         # a space in the path, as in many Windows profiles
t="$GB/tests"
mkdir -p "$t"
cp "$GB_RUNNER" "$t/"
printf 'echo "wiki a passes"\n' >"$t/test_wiki_a.sh"
printf 'echo "wiki b fails on purpose" >&2\nexit 3\n' >"$t/test_wiki_b.sh"
cat >"$t/test_update_merge.sh" <<'EOF'
# Passes only when stdin is empty: the runner gives every suite /dev/null.
if IFS= read -r line; then echo "stdin had: $line"; exit 4; fi
EOF
cat >"$t/test_migration_notes.sh" <<'EOF'
# Passes only when the working directory is the repository root.
root="$(cd "$(dirname "$0")/.." && pwd -P)"
[ "$(pwd -P)" = "$root" ] || { echo "cwd is $(pwd -P), not $root"; exit 5; }
EOF
cat >"$t/test_migrate_runner.sh" <<'EOF'
# Passes only when a repository it creates checks text out with CRLF line endings.
d="$(dirname "$0")/../crlf-probe-$$"
mkdir "$d" && cd "$d" && git init -q . && printf 'a\n' >f && git add f &&
  git checkout-index --prefix=co/ -- f || exit 6
[ -n "$(LC_ALL=C tr -cd '\r' <co/f)" ] || { echo "checked out with LF"; exit 7; }
EOF
printf 'exit 1\n' >"$t/test_other.sh"           # not in the runner's list
printf 'exit 1\n' >"$t/test_wiki_c.sh.bak"     # does not end in .sh
mkdir "$t/test_wiki_dir.sh"                    # a directory

# Only the given global config and no system config, on any git version: GIT_CONFIG_GLOBAL
# needs git 2.32, and HOME covers older ones.
mkdir -p "$WORK/home-crlf" "$WORK/home-lf"
git config --file "$WORK/home-crlf/.gitconfig" core.autocrlf true
git config --file "$WORK/home-lf/.gitconfig" core.autocrlf false
# gitenv <crlf|lf> <command...>
gitenv() {
  local home="$WORK/home-$1"
  shift
  env -u XDG_CONFIG_HOME HOME="$home" GIT_CONFIG_GLOBAL="$home/.gitconfig" GIT_CONFIG_NOSYSTEM=1 "$@"
}

log="$WORK/gb-crlf.log"
run "$log" gitenv crlf "$BASH" "$t/run-gitbash-fixtures.sh" --require-crlf
rc_is "one failing suite: exit 1" 1
has   "the summary counts the suites in its list and the failure" "$log" "5 suites, 1 failed"
has   "a passing suite gets a PASS line" "$log" "  PASS  test_wiki_a.sh ("
has   "a failing suite gets a FAIL line with its exit code" "$log" "  FAIL  test_wiki_b.sh (exit 3,"
has   "...and the tail of its output, stderr included" "$log" "    wiki b fails on purpose"
has   "a suite reads an empty stdin" "$log" "  PASS  test_update_merge.sh ("
has   "a suite runs from the repository root" "$log" "  PASS  test_migration_notes.sh ("
has   "a suite's repository checks text out with CRLF" "$log" "  PASS  test_migrate_runner.sh ("
has   "the self-check passes" "$log" "  self-check:    ok"
has   "the header reports CRLF checkouts" "$log" "  checkouts:     crlf line endings"
lacks "a suite outside its list does not run" "$log" "test_other.sh"
lacks "a file that does not end in .sh does not run" "$log" "test_wiki_c.sh.bak"
lacks "a directory does not run" "$log" "test_wiki_dir.sh"
lacks "without SUMELA_FIXTURE_LOG_DIR no full log is saved" "$log" "[full log:"

log="$WORK/gb-lf-required.log"
run "$log" gitenv lf "$BASH" "$t/run-gitbash-fixtures.sh" --require-crlf
rc_is "--require-crlf without CRLF checkouts: exit 2" 2
has   "...naming the reason" "$log" "self-check FAILED: --require-crlf"
lacks "...before any suite runs" "$log" "PASS  test_wiki_a.sh"

log="$WORK/gb-lf.log"
run "$log" gitenv lf "$BASH" "$t/run-gitbash-fixtures.sh"
rc_is "LF checkouts without --require-crlf: the suites run (exit 1)" 1
has   "...and the CRLF suite fails" "$log" "  FAIL  test_migrate_runner.sh (exit 7,"
has   "...counted in the summary" "$log" "5 suites, 2 failed"

mkdir -p "$WORK/gb-green/tests"
cp "$GB_RUNNER" "$WORK/gb-green/tests/"
printf 'exit 0\n' >"$WORK/gb-green/tests/test_wiki_ok.sh"
log="$WORK/gb-green.log"
run "$log" gitenv crlf "$BASH" "$WORK/gb-green/tests/run-gitbash-fixtures.sh"
rc_is "every suite passes: exit 0" 0
last_is "...and the summary says so" "$log" "1 suites, 0 failed"

mkdir -p "$WORK/gb-empty/tests"
cp "$GB_RUNNER" "$WORK/gb-empty/tests/"
log="$WORK/gb-empty.log"
run "$log" gitenv crlf "$BASH" "$WORK/gb-empty/tests/run-gitbash-fixtures.sh"
rc_is "no suite yet: exit 0" 0
last_is "...and the last line is \"0 suites\"" "$log" "0 suites"

# What a failing suite's log shows; the CI job's conditions (CRLF checkouts, the full logs saved).
L="$WORK/gb-long/tests"
mkdir -p "$L"
cp "$GB_RUNNER" "$L/"
cat >"$L/test_wiki_long.sh" <<'EOF'
i=0; while [ $i -lt 200 ]; do i=$((i + 1)); echo "  PASS  early check $i."; done
echo "  FAIL  the far-away check"
echo "    expected: 1"
echo "    got:      2"
i=0; while [ $i -lt 300 ]; do i=$((i + 1)); echo "warning: in the working copy of 'f$i', LF will be replaced by CRLF the next time Git touches it"; done
i=0; while [ $i -lt 100 ]; do i=$((i + 1)); echo "  PASS  late check $i."; done
echo "300 passed, 1 failed"
exit 1
EOF
cat >"$L/test_wiki_flood.sh" <<'EOF'
i=0; while [ $i -lt 1000 ]; do i=$((i + 1)); printf '  FAIL  flood %04d.\n' "$i"; done
i=0; while [ $i -lt 60 ]; do i=$((i + 1)); echo "  PASS  flood tail $i."; done
exit 1
EOF
cat >"$L/test_wiki_warnings.sh" <<'EOF'
# Fails, and prints nothing but the warnings git itself gives when it adds LF files under
# core.autocrlf=true (one line each since git 2.37, two lines before).
d="$(mktemp -d)" && cd "$d" && git -c init.defaultBranch=main init -q . || exit 9
i=0; while [ $i -lt 30 ]; do i=$((i + 1)); printf 'text\n' >"f$i.txt"; done
LC_ALL=C git -c core.autocrlf=true add .
cd / && rm -rf "$d"
exit 1
EOF
printf 'echo "  FAIL  printed by a suite that exits 0"\nexit 0\n' >"$L/test_registry_parity.sh"

log="$WORK/gb-long.log"
run "$log" gitenv crlf env SUMELA_FIXTURE_LOG_DIR="$WORK/gb logs" "$BASH" "$L/run-gitbash-fixtures.sh" --require-crlf
rc_is "long failing suites: exit 1" 1
has   "...and the summary counts them" "$log" "4 suites, 3 failed"
has   "a suite that exits 0 passes, whatever it prints" "$log" "  PASS  test_registry_parity.sh ("
excerpt_checks "$log" test_wiki_long.sh test_wiki_flood.sh
section "$log" test_wiki_warnings.sh >"$WORK/gb-warnings.txt"
has   "a suite that prints only git's real warnings still fails" "$log" "  FAIL  test_wiki_warnings.sh (exit 1,"
has   "...its warnings are counted" "$WORK/gb-warnings.txt" " of git line-ending warnings (\"LF will be replaced by CRLF\") left out]"
has   "...and nothing else is shown" "$WORK/gb-warnings.txt" "    (no other output)"
saved_log_checks "$log" "$WORK/gb logs" test_wiki_long.sh test_registry_parity.sh "  full logs:     "

run "$WORK/gb-u1.log" "$BASH" "$t/run-gitbash-fixtures.sh" --bogus
rc_is "an unknown argument: exit 2" 2
run "$WORK/gb-u2.log" "$BASH" "$t/run-gitbash-fixtures.sh" ""
rc_is "an empty argument: exit 2" 2
run "$WORK/gb-u3.log" "$BASH" "$t/run-gitbash-fixtures.sh" --require-crlf extra
rc_is "an extra argument after a valid one: exit 2" 2
GB_USAGE="usage: bash tests/run-gitbash-fixtures.sh [--require-crlf] [--only NAME[,NAME...] | --except NAME[,NAME...]]"
run "$WORK/gb-u4.log" "$BASH" "$t/run-gitbash-fixtures.sh" -h
rc_is "-h: exit 0" 0
has   "...with the usage line" "$WORK/gb-u4.log" "$GB_USAGE"

# --- --only and --except: the CI job splits each culture's suites across lanes with them ---
# ran <log>: the suites a runner ran (its PASS and FAIL lines), sorted, on one line
ran() {
  LC_ALL=C awk '/^  (PASS|FAIL)  [^ ]+ \(/ { print $2 }' "$1" | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//'
}
# ran_is <label> <log> <suites, sorted, on one line>
ran_is() {
  local got
  got="$(ran "$2")"
  if [ "$got" = "$3" ]; then ok "$1"; else bad "$1 (expected [$3], got [$got])"; fi
}

log="$WORK/gb-only.log"
run "$log" gitenv crlf "$BASH" "$t/run-gitbash-fixtures.sh" --require-crlf --only test_migrate_runner.sh
rc_is "--only one suite, which passes: exit 0" 0
has   "...the header names the selection" "$log" "  selection:     only test_migrate_runner.sh"
has   "...the self-check still runs first" "$log" "  self-check:    ok"
ran_is "...only that suite runs" "$log" "test_migrate_runner.sh"
last_is "...and the summary counts it alone" "$log" "1 suites, 0 failed"

log="$WORK/gb-only2.log"
run "$log" gitenv crlf "$BASH" "$t/run-gitbash-fixtures.sh" --only test_wiki_b.sh,test_update_merge.sh --require-crlf
rc_is "--only two suites, one a name test_wiki_*.sh covers and failing: exit 1" 1
has   "...the header names both" "$log" "  selection:     only test_wiki_b.sh, test_update_merge.sh"
ran_is "...exactly those two run" "$log" "test_update_merge.sh test_wiki_b.sh"
has   "...the failing one with its exit code" "$log" "  FAIL  test_wiki_b.sh (exit 3,"
last_is "...counted in the summary" "$log" "2 suites, 1 failed"

log="$WORK/gb-except.log"
run "$log" gitenv crlf "$BASH" "$t/run-gitbash-fixtures.sh" --except test_wiki_b.sh --require-crlf
rc_is "--except the failing suite: exit 0" 0
has   "...the header names the selection" "$log" "  selection:     every suite except test_wiki_b.sh"
has   "...the self-check still runs first" "$log" "  self-check:    ok"
ran_is "...every other suite in the list runs" "$log" "test_migrate_runner.sh test_migration_notes.sh test_update_merge.sh test_wiki_a.sh"
last_is "...and the summary counts them" "$log" "4 suites, 0 failed"

log="$WORK/gb-except-absent.log"
run "$log" gitenv crlf "$BASH" "$t/run-gitbash-fixtures.sh" --require-crlf --except test_status_rows.sh
rc_is "--except a listed suite that is not on disk: every suite runs (exit 1)" 1
ran_is "...all five" "$log" "test_migrate_runner.sh test_migration_notes.sh test_update_merge.sh test_wiki_a.sh test_wiki_b.sh"

has   "without --only or --except the header says every suite runs" "$WORK/gb-crlf.log" "  selection:     all suites in the list"

# gb_usage_error <label> <arguments...>: exit 2 with the usage line, before anything runs.
n_usage=0
gb_usage_error() {
  local label="$1"
  shift
  n_usage=$((n_usage + 1))
  GB_LOG="$WORK/gb-sel-u$n_usage.log"
  run "$GB_LOG" gitenv crlf "$BASH" "$t/run-gitbash-fixtures.sh" "$@"
  rc_is "$label: exit 2" 2
  has   "...with the usage line" "$GB_LOG" "$GB_USAGE"
  lacks "...before the self-check or any suite" "$GB_LOG" "Bash fixtures ("
}
gb_usage_error "--only a name the list does not cover" --require-crlf --only test_nope.sh
has   "...naming it" "$GB_LOG" "--only: 'test_nope.sh' is not a suite this runner lists"
gb_usage_error "--only a suite on disk that the list does not cover" --only test_other.sh
gb_usage_error "--only a pattern instead of a name" --only 'test_wiki_*.sh'
gb_usage_error "--only a path instead of a name" --only tests/test_wiki_a.sh
gb_usage_error "--only an empty list" --only ""
gb_usage_error "--only without a value" --require-crlf --only
gb_usage_error "--only with an empty name after a comma" --only test_wiki_a.sh,
gb_usage_error "--only with an empty name between commas" --only test_wiki_a.sh,,test_update_merge.sh
gb_usage_error "--only a name twice" --only test_wiki_a.sh,test_wiki_a.sh
gb_usage_error "--only and --except together" --only test_wiki_a.sh --except test_wiki_b.sh
gb_usage_error "--except and --only together" --except test_wiki_b.sh --only test_wiki_a.sh
gb_usage_error "--only given twice" --only test_wiki_a.sh --only test_update_merge.sh
gb_usage_error "--except given twice" --except test_wiki_b.sh --except test_wiki_a.sh
gb_usage_error "--except a name the list does not cover" --except test_nope.sh
gb_usage_error "--except an empty list" --except ""
gb_usage_error "--except with a space after a comma" --except "test_wiki_b.sh, test_wiki_a.sh"
gb_usage_error "--only a listed suite that is not on disk" --require-crlf --only test_status_rows.sh
has   "...naming the missing file" "$GB_LOG" "--only: there is no suite tests/test_status_rows.sh"
gb_usage_error "--only a listed name that is a directory" --only test_wiki_dir.sh

# The CI lanes. Each culture's Git Bash lanes, by their gb_args in the workflow, run every suite
# in the runner's list exactly once: one planted suite per entry of the list (the runner's own
# SUITES line), so a suite added to the list must land in some lane (the --except one). For a
# pattern, that is one suite no lane can name and every suite tests/ holds now.
WF="$SCRIPT_DIR/../.github/workflows/sumela-validate.yml"
S="$WORK/gb-lanes/tests"
mkdir -p "$S"
cp "$GB_RUNNER" "$S/"
listed="$(LC_ALL=C sed -n "s/^SUITES=(\(.*\))\$/\1/p" "$GB_RUNNER" | tr -d "'")"
planted="" n_listed=0
set -f                                     # the entries may be patterns: keep them as words
for p in $listed; do
  n_listed=$((n_listed + 1))
  n="${p//\*/lane}"                        # test_wiki_*.sh plants test_wiki_lane.sh
  case "$n" in
    $p) printf 'exit 0\n' >"$S/$n"; planted="$planted $n" ;;
    *)  bad "a suite can be planted for the list entry $p" ;;
  esac
  [ "$n" != "$p" ] || continue
  for n in $(ls "$SCRIPT_DIR"); do
    case "$n" in $p) printf 'exit 0\n' >"$S/$n"; planted="$planted $n" ;; esac
  done
done
expected="$(printf '%s\n' $planted | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')"
joined="$(set -- $listed; IFS=,; printf '%s' "$*" | sed 's/,/, /g')"
set +f
log="$WORK/gb-lanes-all.log"
run "$log" gitenv crlf "$BASH" "$S/run-gitbash-fixtures.sh" --require-crlf
if [ "$n_listed" -gt 0 ] && LC_ALL=C grep -qxF "Bash fixtures (tests/$joined)" "$log"; then
  ok "the SUITES line read here is the list the runner prints ($n_listed entries)"
else
  bad "the SUITES line read here is the list the runner prints (read [$listed])"
fi
ran_is "a suite is planted for every entry of the list, and all run" "$log" "$expected"

if [ ! -f "$WF" ]; then
  bad "the workflow is there ($WF)"
else
  has "the en-US Git Bash step runs the git-bash-* lanes" "$WF" "if: \${{ startsWith(matrix.lane, 'git-bash-') && "
  has "the culture step runs for the tr-TR-git-bash-* lanes" "$WF" "if: \${{ startsWith(matrix.lane, 'tr-TR') && "
  has "the tr-TR Git Bash step runs the tr-TR-git-bash-* lanes" "$WF" "if: \${{ startsWith(matrix.lane, 'tr-TR-git-bash-') && "
  n="$(LC_ALL=C grep -c 'bash tests/run-gitbash-fixtures.sh --require-crlf \$GB_ARGS$' "$WF")"
  if [ "$n" = 2 ]; then ok "both Git Bash steps pass a lane's gb_args"; else bad "both Git Bash steps pass a lane's gb_args (found $n)"; fi
  # ...and GB_ARGS is the lane's gb_args: without that env line, GB_ARGS is empty and a lane
  # runs every suite. A step starts at a "      - " line (the steps: list of the job).
  n="$(LC_ALL=C grep -c '^ *GB_ARGS: [$][{][{] matrix[.]gb_args [}][}]$' "$WF")"
  k="$(LC_ALL=C awk '
    /^      - / { if (r && g) k++; r = 0; g = 0 }
    /^ *GB_ARGS: [$][{][{] matrix[.]gb_args [}][}]$/ { g = 1 }
    /bash tests\/run-gitbash-fixtures[.]sh --require-crlf [$]GB_ARGS$/ { r = 1 }
    END { if (r && g) k++; print k + 0 }' "$WF")"
  if [ "$n" = 2 ] && [ "$k" = 2 ]; then
    ok "both Git Bash steps set GB_ARGS to the lane's gb_args"
  else
    bad "both Git Bash steps set GB_ARGS to the lane's gb_args ($n GB_ARGS env lines, $k steps with both)"
  fi
  lanes="$(LC_ALL=C sed -n 's/^ *- { lane: \([A-Za-z0-9.-]*\), gb_args: "\([^"]*\)" }$/\1|\2/p' "$WF")"
  n="$(LC_ALL=C grep -cE '^ *- [{] lane: (tr-TR-)?git-bash-' "$WF")"
  k="$(printf '%s\n' "$lanes" | LC_ALL=C grep -c .)"
  if [ "$n" = "$k" ]; then ok "every Git Bash lane has its gb_args on its line ($k lanes)"; else bad "every Git Bash lane has its gb_args on its line ($n lanes, $k with gb_args read)"; fi
  en_ran="" tr_ran="" en_lanes=0 tr_lanes=0
  while IFS='|' read -r lane args; do
    [ -n "$lane" ] || continue
    log="$WORK/gb-lane-$lane.log"
    set -f
    run "$log" gitenv crlf "$BASH" "$S/run-gitbash-fixtures.sh" --require-crlf $args   # split like the step
    set +f
    rc_is "lane $lane ($args) passes" 0
    got="$(ran "$log")"
    if [ -n "$got" ]; then ok "...and runs a suite"; else bad "...and runs a suite (none ran)"; fi
    case "$lane" in
      tr-TR-git-bash-*) tr_ran="$tr_ran $got" tr_lanes=$((tr_lanes + 1)) ;;
      git-bash-*)       en_ran="$en_ran $got" en_lanes=$((en_lanes + 1)) ;;
      *) bad "lane $lane has gb_args, but no Git Bash step runs it" ;;
    esac
  done <<EOF
$lanes
EOF
  for culture in en-US tr-TR; do
    if [ "$culture" = en-US ]; then all="$en_ran" k="$en_lanes"; else all="$tr_ran" k="$tr_lanes"; fi
    got="$(printf '%s\n' $all | sed '/^$/d' | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')"
    if [ "$k" -ge 2 ] && [ "$got" = "$expected" ]; then
      ok "the $k $culture Git Bash lanes run every suite in the list exactly once"
    else
      bad "the $culture Git Bash lanes run every suite in the list exactly once ($k lanes; expected [$expected], got [$got])"
    fi
  done
fi

# =============================================================================================
echo ""
echo "PowerShell runner (tests/run-ps-fixtures.ps1)"
PWSH="$(command -v pwsh 2>/dev/null || true)"
case "$(uname -s)" in MINGW* | MSYS* | CYGWIN*) on_windows=1 ;; *) on_windows=0 ;; esac
if [ -z "$PWSH" ]; then
  skip "the PowerShell runner (pwsh unavailable)"
elif [ "$on_windows" -eq 1 ]; then
  skip "the PowerShell runner on Windows (the OS sets the culture; the CI job relies on the runner's self-check)"
else
  p="$WORK/ps repo's/tests"                # a space and a single quote in the path
  mkdir -p "$p"
  cp "$PS_RUNNER" "$p/"
  printf "Write-Output 'a passes'\nexit 0\n" >"$p/test_a_pass.ps1"
  printf "Write-Output 'b fails on purpose'\nexit 3\n" >"$p/test_b_fail.ps1"
  printf "Write-Output 'c throws'\nthrow 'boom'\n" >"$p/test_c_throw.ps1"
  cat >"$p/test_d_culture.ps1" <<'EOF'
# Fails under a Turkic culture, where "I".ToLower() is a dotless i.
if ('I'.ToLower() -cne 'i') { Write-Output 'lowercasing depends on the culture'; exit 5 }
EOF
  cat >"$p/test_e_child.ps1" <<'EOF'
# Fails when a process this suite starts runs under another culture than the suite itself.
$exe = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
$child = @(& $exe -NoProfile -NonInteractive -Command '[System.Globalization.CultureInfo]::CurrentCulture.Name') -join ' '
$own = [System.Globalization.CultureInfo]::CurrentCulture.Name
if ($child -cne $own) { Write-Output ('the child runs under [' + $child + '], the suite under [' + $own + ']'); exit 6 }
EOF
  printf 'exit 1\n' >"$p/helper.ps1"          # not test_*
  printf 'exit 1\n' >"$p/Test_Upper.ps1"      # the prefix is case-sensitive
  printf 'x\n' >"$p/test_x.ps1xml"            # does not end in .ps1
  mkdir "$p/test_dir.ps1"                     # a directory

  # LC_ALL=en_US.UTF-8: the plain runs get en-US whatever this machine's locale (on macOS an
  # unset or C locale falls back to the system language). CI is unset unless a case sets it.
  log="$WORK/ps-plain.log"
  run "$log" env -u CI LC_ALL=en_US.UTF-8 "$PWSH" -NoProfile -File "$p/run-ps-fixtures.ps1"
  rc_is "failing suites: exit 1" 1
  has   "the summary counts every test_*.ps1 and the failures" "$log" "5 suites, 2 failed"
  has   "a passing suite gets a PASS line" "$log" "  PASS  test_a_pass.ps1 ("
  has   "a failing suite gets a FAIL line with its exit code" "$log" "  FAIL  test_b_fail.ps1 (exit 3,"
  has   "...and the tail of its output" "$log" "    b fails on purpose"
  has   "an uncaught error fails with exit 1" "$log" "  FAIL  test_c_throw.ps1 (exit 1,"
  has   "a culture-sensitive suite passes under en-US" "$log" "  PASS  test_d_culture.ps1 ("
  has   "a process a suite starts shares its culture" "$log" "  PASS  test_e_child.ps1 ("
  has   "the self-check passes" "$log" "  self-check: ok"
  has   "the header reports the host default culture" "$log" "  culture:    en-US, the host default"
  lacks "a file without the test_ prefix does not run" "$log" "helper.ps1"
  lacks "a Test_ prefix does not run" "$log" "Test_Upper.ps1"
  lacks "a .ps1xml file does not run" "$log" "test_x.ps1xml"
  lacks "a directory does not run" "$log" "test_dir.ps1"
  lacks "without SUMELA_FIXTURE_LOG_DIR no full log is saved" "$log" "[full log:"

  # CI=true: the runner stops with exit 2 if a process a suite starts misses the culture.
  log="$WORK/ps-tr.log"
  run "$log" env CI=true LC_ALL=en_US.UTF-8 "$PWSH" -NoProfile -File "$p/run-ps-fixtures.ps1" -Culture tr-TR
  rc_is "-Culture tr-TR in CI: exit 1 for the failing suites, not 2" 1
  has   "the culture-sensitive suite fails too" "$log" "  FAIL  test_d_culture.ps1 (exit 5,"
  has   "...counted in the summary" "$log" "5 suites, 3 failed"
  has   "a process a suite starts runs under tr-TR as well" "$log" "  PASS  test_e_child.ps1 ("
  has   "the header reports both" "$log" "  culture:    tr-TR in each suite process and in the processes it starts"
  has   "...and the LC_ALL each suite gets" "$log" "  LC_ALL:     tr_TR.UTF-8, set for each suite"
  has   "\"exit 3\" keeps its code under -Culture" "$log" "  FAIL  test_b_fail.ps1 (exit 3,"
  has   "an uncaught error still gives exit 1" "$log" "  FAIL  test_c_throw.ps1 (exit 1,"
  lacks "no warning" "$log" "WARNING"

  # -Only and -Except: which suites run, and every way a selection is refused.
  log="$WORK/ps-only.log"
  run "$log" env -u CI LC_ALL=en_US.UTF-8 "$PWSH" -NoProfile -File "$p/run-ps-fixtures.ps1" -Only test_d_culture.ps1,test_b_fail.ps1
  rc_is "-Only two suites, one failing: exit 1" 1
  has   "...the header names both" "$log" "  selection:  only test_d_culture.ps1, test_b_fail.ps1"
  ran_is "...exactly those two run" "$log" "test_b_fail.ps1 test_d_culture.ps1"
  last_is "...and the summary counts them" "$log" "2 suites, 1 failed"
  log="$WORK/ps-except.log"
  run "$log" env -u CI LC_ALL=en_US.UTF-8 "$PWSH" -NoProfile -File "$p/run-ps-fixtures.ps1" -Except test_b_fail.ps1,test_c_throw.ps1 -Culture en-US
  rc_is "-Except the failing suites, with -Culture: exit 0" 0
  ran_is "...every other suite runs" "$log" "test_a_pass.ps1 test_d_culture.ps1 test_e_child.ps1"
  n=0
  while IFS='|' read -r label args; do
    n=$((n + 1)); log="$WORK/ps-sel-$n.log"
    run "$log" "$PWSH" -NoProfile -File "$p/run-ps-fixtures.ps1" $args
    rc_is "$label: exit 2" 2
    has   "...with the usage line" "$log" "usage: run-ps-fixtures.ps1 [-Culture <name>] [-Only"
    lacks "...before any suite" "$log" "PowerShell fixtures ("
  done <<'EOF'
-Only a suite that is not there|-Only test_nope.ps1
-Except a suite that is not there|-Except test_nope.ps1
-Only a file that is no suite|-Only helper.ps1
-Only without a value|-Only
-Only with an empty name|-Only test_a_pass.ps1,
-Only a name twice|-Only test_a_pass.ps1,test_a_pass.ps1
-Only and -Except together|-Only test_a_pass.ps1 -Except test_b_fail.ps1
-Except given twice|-Except test_a_pass.ps1 -Except test_b_fail.ps1
EOF

  # The CI lanes: each host's and culture's PowerShell lanes run every suite tests/ holds, and one
  # no lane can name, exactly once.
  if [ -f "$WF" ]; then
    Q="$WORK/ps-lanes/tests"; mkdir -p "$Q"; cp "$PS_RUNNER" "$Q/"
    for n in test_new_lane.ps1 $(cd "$SCRIPT_DIR" && ls test_*.ps1); do printf 'exit 0\n' >"$Q/$n"; done
    expected="$(cd "$Q" && ls test_*.ps1 | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')"
    lanes="$(LC_ALL=C sed -n 's/^ *- { lane: \([A-Za-z0-9.-]*\), ps_args: "\([^"]*\)" }$/\1|\2/p' "$WF")"
    n="$(LC_ALL=C grep -E '^ *- [{] lane: ' "$WF" | LC_ALL=C grep -vcE 'lane: (tr-TR-)?git-bash-')"
    k="$(printf '%s\n' "$lanes" | LC_ALL=C grep -c .)"
    if [ "$n" = "$k" ] && [ "$k" -gt 0 ]; then ok "every PowerShell lane has its ps_args on its line ($k lanes)"; else bad "every PowerShell lane has its ps_args on its line ($n lanes, $k read)"; fi
    for set in powershell-5.1 pwsh-7 tr-TR; do
      got="" k=0
      while IFS='|' read -r lane args; do
        case "$lane" in "$set" | "$set-wiki") ;; *) continue ;; esac
        k=$((k + 1)); log="$WORK/ps-lane-$lane.log"
        run "$log" env -u CI LC_ALL=en_US.UTF-8 "$PWSH" -NoProfile -File "$Q/run-ps-fixtures.ps1" $args
        rc_is "lane $lane passes" 0
        got="$got $(ran "$log")"
      done <<EOF
$lanes
EOF
      got="$(printf '%s\n' $got | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')"
      if [ "$k" = 2 ] && [ "$got" = "$expected" ]; then ok "the 2 $set lanes run every PowerShell suite exactly once"
      else bad "the $set lanes run every PowerShell suite exactly once ($k lanes; expected [$expected], got [$got])"; fi
    done
    has "the 5.1 step runs the powershell-5.1* lanes" "$WF" "if: \${{ startsWith(matrix.lane, 'powershell-5.1') && "
    has "the pwsh 7 step runs the pwsh-7* lanes" "$WF" "if: \${{ startsWith(matrix.lane, 'pwsh-7') && "
    has "the tr-TR step runs both tr-TR lanes" "$WF" "if: \${{ (matrix.lane == 'tr-TR' || matrix.lane == 'tr-TR-wiki') && "
    n="$(LC_ALL=C awk '
      /^      - / { if (e && a && r) k++; e = 0; a = 0; r = 0 }
      /^ *PS_ARGS: [$][{][{] matrix[.]ps_args [}][}]$/ { e = 1 }
      /[$]select = [$]env:PS_ARGS -split / { a = 1 }
      /-File tests\/run-ps-fixtures[.]ps1( -Culture tr-TR)? @select$/ { r = 1 }
      END { if (e && a && r) k++; print k + 0 }' "$WF")"
    if [ "$n" = 3 ]; then ok "the three PowerShell steps pass a lane's ps_args"; else bad "the three PowerShell steps pass a lane's ps_args (found $n)"; fi
  fi

  mkdir -p "$WORK/ps-empty/tests"
  cp "$PS_RUNNER" "$WORK/ps-empty/tests/"
  log="$WORK/ps-empty.log"
  run "$log" env -u CI LC_ALL=en_US.UTF-8 "$PWSH" -NoProfile -File "$WORK/ps-empty/tests/run-ps-fixtures.ps1"
  rc_is "no suite yet: exit 0" 0
  last_is "...and the last line is \"0 suites\"" "$log" "0 suites"

  # What a failing suite's log shows: the same planted lines as in the Git Bash fixture.
  L="$WORK/ps-long/tests"
  mkdir -p "$L"
  cp "$PS_RUNNER" "$L/"
  cat >"$L/test_long.ps1" <<'EOF'
for ($i = 1; $i -le 200; $i++) { Write-Output "  PASS  early check $i." }
Write-Output '  FAIL  the far-away check'
Write-Output '    expected: 1'
Write-Output '    got:      2'
for ($i = 1; $i -le 300; $i++) { Write-Output "warning: in the working copy of 'f$i', LF will be replaced by CRLF the next time Git touches it" }
for ($i = 1; $i -le 100; $i++) { Write-Output "  PASS  late check $i." }
Write-Output '300 passed, 1 failed'
exit 1
EOF
  cat >"$L/test_flood.ps1" <<'EOF'
for ($i = 1; $i -le 1000; $i++) { Write-Output ('  FAIL  flood ' + $i.ToString('0000') + '.') }
for ($i = 1; $i -le 60; $i++) { Write-Output "  PASS  flood tail $i." }
exit 1
EOF
  cat >"$L/test_warnings.ps1" <<'EOF'
# Fails, and prints nothing but git's warnings, on standard error as git does.
for ($i = 1; $i -le 30; $i++) { [Console]::Error.WriteLine("warning: in the working copy of 'f$i.txt', LF will be replaced by CRLF the next time Git touches it") }
exit 1
EOF
  printf "Write-Output '  FAIL  printed by a suite that exits 0'\nexit 0\n" >"$L/test_passes.ps1"

  log="$WORK/ps-long.log"
  run "$log" env -u CI LC_ALL=en_US.UTF-8 SUMELA_FIXTURE_LOG_DIR="$WORK/ps logs" "$PWSH" -NoProfile -File "$L/run-ps-fixtures.ps1"
  rc_is "long failing suites: exit 1" 1
  has   "...and the summary counts them" "$log" "4 suites, 3 failed"
  has   "a suite that exits 0 passes, whatever it prints" "$log" "  PASS  test_passes.ps1 ("
  excerpt_checks "$log" test_long.ps1 test_flood.ps1
  section "$log" test_warnings.ps1 >"$WORK/ps-warnings.txt"
  has   "a suite that prints only git's warnings still fails" "$log" "  FAIL  test_warnings.ps1 (exit 1,"
  has   "...its warnings are counted" "$WORK/ps-warnings.txt" "    [30 lines of git line-ending warnings (\"LF will be replaced by CRLF\") left out]"
  has   "...and the rest of its output is shown" "$WORK/ps-warnings.txt" "    [stderr]"
  saved_log_checks "$log" "$WORK/ps logs" test_long.ps1 test_passes.ps1 "  full logs:  "

  run "$WORK/ps-u1.log" "$PWSH" -NoProfile -File "$p/run-ps-fixtures.ps1" -Bogus
  rc_is "an unknown argument: exit 2" 2
  run "$WORK/ps-u2.log" "$PWSH" -NoProfile -File "$p/run-ps-fixtures.ps1" -Culture
  rc_is "-Culture without a value: exit 2" 2
  has   "...naming what is missing" "$WORK/ps-u2.log" "-Culture needs a culture name"
  run "$WORK/ps-u3.log" "$PWSH" -NoProfile -File "$p/run-ps-fixtures.ps1" -Culture ""
  rc_is "an empty -Culture: exit 2" 2
  run "$WORK/ps-u4.log" "$PWSH" -NoProfile -File "$p/run-ps-fixtures.ps1" -Culture xx-NOPE-zz
  rc_is "an unknown culture: exit 2" 2
  run "$WORK/ps-u5.log" "$PWSH" -NoProfile -File "$p/run-ps-fixtures.ps1" -h
  rc_is "-h: exit 0" 0
  has   "...with the usage line" "$WORK/ps-u5.log" "usage: run-ps-fixtures.ps1 [-Culture <name>] [-Only <name>[,<name>...] | -Except <name>[,<name>...]]"
fi

# --- SUMELA_FIXTURE_SUITE_LIMIT: a suite that hangs is ended, and its log says so ---
if command -v timeout >/dev/null 2>&1; then
  H="$WORK/hang/tests"; mkdir -p "$H"; cp "$SCRIPT_DIR/run-gitbash-fixtures.sh" "$H/"
  printf 'echo "== t_before"\nsleep 60\n' >"$H/test_wiki_hang.sh"
  log="$WORK/hang.log"; run "$log" env SUMELA_FIXTURE_SUITE_LIMIT=2 bash "$H/run-gitbash-fixtures.sh"
  rc_is "a suite that hangs fails the run" 1
  has "...ended at the limit, said after its last lines" "$log" "FAIL  ended after 2 s"
  has "...which the log shows" "$log" "== t_before"
else echo "  SKIP  no timeout command here: the suite limit is not tried"; fi

# --- A suite that fails while the day changes under it runs once more; the second run decides ---
# "turn" fails its first run, the day changing under it; "both" fails so every time; "same" fails within a day.
D="$WORK/day/tests"; mkdir -p "$D"; cp "$GB_RUNNER" "$PS_RUNNER" "$D/"
cat >"$D/test_wiki_a_turn.sh" <<'EOF'
printf x >>"$DAYS/turn"
if [ "$(cat "$DAYS/turn")" = x ]; then echo 2026-01-02 >"$SUMELA_FIXTURE_DAY_FILE"; exit 1; fi
EOF
cat >"$D/test_wiki_b_both.sh" <<'EOF'
printf x >>"$DAYS/both"; echo "2026-02 $(cat "$DAYS/both")" >"$SUMELA_FIXTURE_DAY_FILE"; exit 1
EOF
cat >"$D/test_wiki_c_same.sh" <<'EOF'
printf x >>"$DAYS/same"; exit 1
EOF
cat >"$D/test_a_turn.ps1" <<'EOF'
[System.IO.File]::AppendAllText("$env:DAYS/turn", 'x')
if ([System.IO.File]::ReadAllText("$env:DAYS/turn") -ceq 'x') { [System.IO.File]::WriteAllText($env:SUMELA_FIXTURE_DAY_FILE, '2026-01-02'); exit 1 }
EOF
cat >"$D/test_b_both.ps1" <<'EOF'
[System.IO.File]::AppendAllText("$env:DAYS/both", 'x')
[System.IO.File]::WriteAllText($env:SUMELA_FIXTURE_DAY_FILE, '2026-02 ' + [System.IO.File]::ReadAllText("$env:DAYS/both")); exit 1
EOF
cat >"$D/test_c_same.ps1" <<'EOF'
[System.IO.File]::AppendAllText("$env:DAYS/same", 'x'); exit 1
EOF
# day_checks <label> <suite prefix> <suffix> <command...>
day_checks() {
  local l="$1" a="$2" z="$3" log="$WORK/day-$1.log" d="$WORK/day-$1" runs
  shift 3
  mkdir -p "$d"; echo 2026-01-01 >"$d/day"
  run "$log" env DAYS="$d" SUMELA_FIXTURE_DAY_FILE="$d/day" SUMELA_FIXTURE_LOG_DIR="$d/logs" "$@"
  rc_is "$l, the day changes: a suite that fails again fails the run" 1
  has   "$l: ...the suite that failed as the day changed is named" "$log" "  AGAIN ${a}a_turn$z (exit 1,"
  has   "$l: ...and passes on its second run" "$log" "  PASS  ${a}a_turn$z ("
  has   "$l: ...the log of its first run is kept" "$log" "${a}a_turn$z.first-run.log]"
  has   "$l: ...one that fails both times is a failure" "$log" "  FAIL  ${a}b_both$z (exit 1,"
  lacks "$l: ...one that fails within a day does not run again" "$log" "  AGAIN ${a}c_same$z"
  last_is "$l: ...each counted once" "$log" "3 suites, 2 failed"
  runs="$(cat "$d/turn") $(cat "$d/both") $(cat "$d/same")"
  if [ "$runs" = "xx xx x" ]; then ok "$l: ...at most two runs each"; else bad "$l: ...at most two runs each ($runs)"; fi
}
day_checks bash test_wiki_ .sh bash "$D/run-gitbash-fixtures.sh"
if [ -n "$PWSH" ] && [ "$on_windows" -eq 0 ]; then
  day_checks pwsh test_ .ps1 env -u CI LC_ALL=en_US.UTF-8 "$PWSH" -NoProfile -File "$D/run-ps-fixtures.ps1"
else skip "a day that changes, in the PowerShell runner"; fi

# --- tests/ci-failure-notes.sh: the failure lines of the logs, as notes on the run's page ---
N="$WORK/notes logs"; mkdir -p "$N/lane"
printf '  PASS  one\n  FAIL  50%% of it\r\n    FAIL: two\n' > "$N/lane/a.log"; printf '  PASS  all\n' > "$N/lane/b.log"
i=0; while [ $i -lt 35 ]; do i=$((i + 1)); echo "not ok $i"; done > "$N/c.log"
log="$WORK/notes.log"; run "$log" bash "$SCRIPT_DIR/ci-failure-notes.sh" "$N/lane" "$N/c.log" "$N/none.log"
rc_is "the failure notes exit 0" 0
has "...one note per log with failures, % escaped and no CR" "$log" "::error::a.log: 2 failure lines%0AFAIL  50%25 of it%0AFAIL: two"
has "...a long list is cut at 30" "$log" "::error::c.log: 35 failure lines, the first 30%0Anot ok 1%0A"
if [ "$(LC_ALL=C grep -c '^::error::' "$log")" = 2 ] && ! LC_ALL=C grep -q 'not ok 31' "$log"; then ok "...and nothing else"; else bad "...and nothing else ($(LC_ALL=C grep -c . "$log") lines)"; fi

echo
echo "  $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ] || exit 1
