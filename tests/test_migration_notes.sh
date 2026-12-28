#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# tests/test_migration_notes.sh — the shipped migration notes, linted and run end to end (R1-08).
#
#   t_shipped_notes_lint                 every file in scripts/sumela-migrations/ passes the notes
#                                        lint, and the lint bites on a planted defect
#   t_notes_name_their_paths             both runners' lint passes, and the shipped texts name what
#                                        an agent needs: upgrade-01 the worktree outside the checkout
#                                        and the remote branch deleted by lease, upgrade-02 the two
#                                        CRLF-neutral diffs and no Qdrant homework, README step 1 the
#                                        confirmed local clone (bash and PowerShell), --recover-forks
#                                        only for a pass below the release (README step 8), never in
#                                        0.20.0.md
#   t_adoption_guide_follows_step_8      docs/second-brain/template/ADOPTION_GUIDE.md says what
#                                        README step 8 does: a pass an older updater committed at
#                                        the release is planned by plan --source and undone by the
#                                        printed git revert, --recover-forks only for a pass at an
#                                        older version, the stash on your yes under the procedure's
#                                        label, and no Qdrant question in "What it asks you"
#   t_upgrade01_rollback_subdirectory    upgrade-01's rollback line removes a worktree whose install
#                                        lives in a subdirectory, and its branch
#   t_e2e_repo_steps_v019_fixture        every repo step of upgrade.md plus the release's own
#                                        notes, run by the release clone's runner on a
#                                        v0.19-shaped project (git archive v0.19.0 + setup.sh)
#                                        with forks and a v1 provenance record: the test performs
#                                        each run: - step's scripted equivalent, passes
#                                        --confirmed-by-user where a step is explicit, and
#                                        asserts every verify [RU-I3]
#   t_e2e_jump_0_19_to_latest            the same from v0.19.0 straight to the newest notes'
#                                        version: every version's repo steps in one worktree, one
#                                        apply and one commit [RU-I2]
#   t_e2e_from_0_20_0                    the same on a project set up by v0.20.0's own setup.sh: only
#                                        the steps after 0.20.0 are selected, with no undo
#   t_e2e_rc_only_release                the same from an origin that has only the release
#                                        candidate v<target>-rc.1, checked out (detached) in a full
#                                        clone: the plan and the ledgers name the candidate, the
#                                        branch is named by the release's VERSION; once v<target>
#                                        is tagged on the same commit the canary is that release,
#                                        and its state is discarded, never continued
#   t_e2e_after_an_older_updater_committed  the same on a project an older updater upgraded to
#                                        the release and committed (forks overwritten, a
#                                        non-release line, a project file changed in that commit):
#                                        plan --source plans from v0.19.0, the worktree undoes that
#                                        commit (the printed git revert) before upgrade-02, which
#                                        waits for it, and upgrade-03's rollback and re-run keep
#                                        the forks; the branch carries the undo and the upgrade
#   t_needs_heuristic                    the <script, flag> check finds a .ps1 flag as a param or as
#                                        a quoted word the script reads from $args
#   t_dev_step_lf_recheckout             0.20.0-03's bash and PowerShell lines, run on a CRLF
#                                        checkout of a v0.19 install once the upgrade's LF pins
#                                        (0.20.0-02, scripted as in the e2e) are in, with a
#                                        non-ASCII and a spaced pinned path: verify fails without
#                                        the pins and on a missing file; run refuses, touching
#                                        nothing, a local change, a change hidden by
#                                        assume-unchanged, a skip-worktree file, a CRLF blob and a
#                                        missing file; a file it cannot rewrite is left as it was
#                                        while the others are done; then every pinned file is LF,
#                                        the hook runs, and a second run is a no-op
#   t_repo_step_lf_pins_verify_and_rollback  0.20.0-02's verify needs every list line; its
#                                        rollback restores HEAD's .gitattributes or removes one the
#                                        step created
#
# The release is built from this working tree: a throwaway upstream whose v0.19.0 and v0.20.0 are the
# real trees of those releases and whose v<target> is this tree (VERSION raised to the newest notes' version
# while it is lower), both annotated tags.
#
# Tools the notes call. Before every task that implements them has landed (update.sh's agent
# mode, R1-04/R1-05; the registry parity script, R1-07), a release tree may lack a script or a
# flag the notes name. The test checks each <script, flag> pair the shipped repo steps call; a
# pair the tree lacks is replaced, in the throwaway release only, by a stub that speaks the
# plan's contract for it, and the run is labelled "stub". Once this tree's .sumela/VERSION
# reaches the newest notes' version (the release task bumps it), a missing pair FAILS instead:
# a release never ships notes its own tools cannot run.
#
# With pwsh on PATH, every e2e also runs through the PowerShell runner: natively (the steps'
# run.ps1 / verify.ps1 lines) once this tree's PowerShell tools take every parameter the notes
# pass, else, outside Windows, routed through bash as under a Restricted execution policy
# (PSExecutionPolicyPreference=Restricted) [RU-I13]. On Windows that policy stops the -File
# runner itself, so before the release the PowerShell pass waits for the tools.
#
# Run from anywhere:  bash tests/test_migration_notes.sh
# Exit 0 = all assertions passed, 1 = a failure (printed above).
# -----------------------------------------------------------------------------
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
NOTES_DIR="$REPO_ROOT/scripts/sumela-migrations"
RUNNER="$REPO_ROOT/scripts/sumela-migrate.sh"
[ -f "$RUNNER" ] || { echo "FAIL: $RUNNER missing"; exit 1; }
# shellcheck source=../scripts/lib/sumela-provenance.sh
. "$REPO_ROOT/scripts/lib/sumela-provenance.sh"

WORK="$(mktemp -d)" && [ -n "$WORK" ] && [ -d "$WORK" ] || { echo "FAIL: cannot create a temporary directory (mktemp -d)" >&2; exit 1; }
trap 'rm -rf "$WORK"' EXIT
WORK="$(cd "$WORK" && pwd -P)" && [ -n "$WORK" ] || { echo "FAIL: cannot enter the temporary directory" >&2; exit 1; }

PASS=0 FAIL=0
ok()   { echo "  PASS  $1"; PASS=$((PASS + 1)); }
bad()  { echo "  FAIL  $1"; FAIL=$((FAIL + 1)); }
same() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (expected '$2', got '$3')"; fi; }
has()  { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1 (wanted '$3' in:"; printf '%s\n' "$2" | tail -15 | sed 's/^/        /'; echo "        )" ;; esac; }

case "$(uname -s 2>/dev/null)" in MINGW*|MSYS*|CYGWIN*) ON_WINDOWS=true ;; *) ON_WINDOWS=false ;; esac
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_PREFIX
export XDG_STATE_HOME="$WORK/state"
if [ "$ON_WINDOWS" = true ]; then
  mkdir -p "$WORK/localappdata"; LOCALAPPDATA="$(cygpath -w "$WORK/localappdata")"; export LOCALAPPDATA
fi
export SUMELA_SKIP_MEMORY_SETUP=1                    # setup.sh: no pip, no Docker in a fixture
export GIT_ALLOW_PROTOCOL="file:https:ssh:git"
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=t@example.com
# Fixture commits skip the hooks: the e2e checks the notes, not the project's pre-commit.
g() { git -c commit.gpgsign=false -c tag.gpgsign=false -c core.hooksPath="$WORK/no-hooks" -c init.defaultBranch=main "$@"; }
PWSH="$(command -v pwsh 2>/dev/null || true)"
# npath <path>: a path for a PowerShell command string, in the host's own form. Git Bash converts
# a whole argument that is a path (/c/x becomes C:/x) but never a path inside a -Command string,
# which pwsh would read as \c\x on the current drive.
npath() { if [ "$ON_WINDOWS" = true ]; then cygpath -m "$1"; else printf '%s\n' "$1"; fi; }
# A step's PowerShell line, as the PowerShell runner runs it (sumela-migrate.ps1 Invoke-StepLine):
# `powershell` is Windows PowerShell where it is on PATH, else this host, named from inside
# PowerShell (no bash path in the string); a line that fails without an exit code exits 1, never 0.
PS_STEP_PRE='try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false } catch { }; if (-not (Get-Command powershell -CommandType Application -ErrorAction SilentlyContinue)) { function global:powershell { & ([Diagnostics.Process]::GetCurrentProcess().MainModule.FileName) @args } }; $global:LASTEXITCODE = 0'
PS_STEP_POST='if (-not $?) { if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }; exit 1 }; exit $LASTEXITCODE'
# ps_step <line>: runs it from the current directory with $PWSH.
ps_step() { "$PWSH" -NoProfile -NonInteractive -Command "$PS_STEP_PRE
$1
$PS_STEP_POST"; }

vkey() { LC_ALL=C awk -v v="$1" 'BEGIN { sub(/-rc\.[0-9]+$/, "", v); split(v, a, "."); printf "%06d.%06d.%06d\n", a[1], a[2], a[3] }'; }
TREE_VERSION="$(tr -d ' \t\r\n' < "$REPO_ROOT/.sumela/VERSION")"
LATEST=""
for f in "$NOTES_DIR"/*.md; do
  v="${f##*/}"; v="${v%.md}"
  printf '%s' "$v" | LC_ALL=C grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || continue
  if [ -z "$LATEST" ] || [ "$(vkey "$v")" \> "$(vkey "$LATEST")" ]; then LATEST="$v"; fi
done
[ -n "$LATEST" ] || { echo "FAIL: no <X.Y.Z>.md notes in $NOTES_DIR"; exit 1; }
RELEASED=false; [ "$(vkey "$TREE_VERSION")" \< "$(vkey "$LATEST")" ] || RELEASED=true
TARGET="$LATEST"; [ "$RELEASED" = true ] && TARGET="$TREE_VERSION"

echo "Shipped migration notes (scripts/sumela-migrations/)"
echo "  tree VERSION $TREE_VERSION, newest notes $LATEST, e2e target v$TARGET ($([ "$RELEASED" = true ] && echo release || echo pre-release))"

echo "== t_shipped_notes_lint"
OUT="$(bash "$RUNNER" lint "$NOTES_DIR"/*.md 2>&1)"; RC=$?
same "the notes lint passes every shipped file" 0 "$RC"
[ "$RC" = 0 ] || printf '%s\n' "$OUT" | sed 's/^/        /'
for f in "$NOTES_DIR"/*; do
  bn="${f##*/}"
  case "$bn" in
    README.md) has "README.md is documentation, not notes" "$OUT" "README.md: documentation" ;;
    upgrade.md|*.md) has "$bn is linted" "$OUT" "$bn: ok (" ;;
    *) bad "$bn: every file in scripts/sumela-migrations/ is README.md, upgrade.md or <X.Y.Z>.md" ;;
  esac
done
OUT="$(bash "$RUNNER" lint 2>&1)"; RC=$?
same "lint without arguments checks the same shipped files" 0 "$RC"
mkdir -p "$WORK/planted"; cp "$NOTES_DIR"/*.md "$WORK/planted/"
LC_ALL=C awk '/^id: upgrade-03$/ { f = 1 } f && /^consent: / { print "consent: none"; f = 0; next } { print }' "$NOTES_DIR/upgrade.md" > "$WORK/planted/upgrade.md"
OUT="$(bash "$RUNNER" lint "$WORK/planted/upgrade.md" 2>&1)"; RC=$?
same "the lint bites on the shipped text: consent: none on the apply step" 4 "$RC"
has "…naming the step" "$OUT" "step upgrade-03: consent: none needs"
LC_ALL=C sed 's/"{SRC}\/scripts\/update.sh"/{SRC}\/scripts\/update.sh/' "$NOTES_DIR/upgrade.md" > "$WORK/planted/upgrade.md"
OUT="$(bash "$RUNNER" lint "$WORK/planted/upgrade.md" 2>&1)"; RC=$?
same "…and on an unquoted {SRC}" 4 "$RC"

echo "== t_v0200_runner_reads_the_shipped_notes"
# The runner of an installed v0.20.0 may be the one that reads these notes (plan --source from the
# project's own copy): a key added since must not make it refuse them (exit 4), so it is a #@ line.
if git -C "$REPO_ROOT" cat-file -e 'v0.20.0^{commit}' 2>/dev/null; then
  mkdir -p "$WORK/v0200" && git -C "$REPO_ROOT" archive v0.20.0 scripts/sumela-migrate.sh scripts/sumela-migrate.ps1 scripts/lib | tar -xf - -C "$WORK/v0200"
  OUT="$(bash "$WORK/v0200/scripts/sumela-migrate.sh" lint "$NOTES_DIR"/*.md 2>&1)"; RC=$?
  same "v0.20.0's runner accepts every shipped notes file" 0 "$RC"
  [ "$RC" = 0 ] || printf '%s\n' "$OUT" | sed 's/^/        /'
  if [ -n "$PWSH" ]; then
    OUT="$("$PWSH" -NoProfile -File "$WORK/v0200/scripts/sumela-migrate.ps1" lint "$NOTES_DIR"/*.md 2>&1)"; RC=$?
    same "...and so does its PowerShell one" 0 "$RC"
  fi
else echo "  SKIP  v0.20.0's runner (no tag v0.20.0 in this clone)"; fi

echo "== t_v0200_developer_steps_that_do_not_apply"
# 0.20.0.md's developer steps on an install at v0.20.0 and at v0.20.1: 0.20.0-01 is moot from
# v0.20.1 on (until), 0.20.0-03 is for Windows only.
DS="$WORK/devsteps"; mkdir -p "$DS/.sumela" "$DS/scripts/sumela-migrations"
cp "$NOTES_DIR/0.20.0.md" "$NOTES_DIR/upgrade.md" "$DS/scripts/sumela-migrations/"; g init -q "$(npath "$DS")"
WINSTEP=0; [ "$ON_WINDOWS" != true ] || WINSTEP=1
for v in 0.20.0 0.20.1; do
  echo "$v" > "$DS/.sumela/VERSION"; g -C "$(npath "$DS")" add -A; g -C "$(npath "$DS")" commit -qm "$v"
  n=$WINSTEP; [ "$v" != 0.20.0 ] || n=$((n + 1))
  same "($v) the pending developer steps of 0.20.0.md" "pending_developer=$n" "$(cd "$DS" && XDG_STATE_HOME="$WORK/ds-state" bash "$RUNNER" status --scope developer 2>&1)"
  [ -z "$PWSH" ] || same "($v) ...the PowerShell runner counts the same" "pending_developer=$n" "$(cd "$DS" && XDG_STATE_HOME="$WORK/ds-state" "$PWSH" -NoProfile -File "$REPO_ROOT/scripts/sumela-migrate.ps1" status -Scope developer 2>&1 | tr -d '\r')"
done

# note_line <notes file> <id> <key>: that line of a step, as the runner reads it
note_line() {
  LC_ALL=C awk -v id="$2" -v k="$3" '
    { sub(/\r$/, "") }
    /^```sumela-step/ { inb = 1; m = 0; next }
    inb && /^```/ { inb = 0; next }
    inb && $0 == "id: " id { m = 1 }
    inb && m && index($0, k ":") == 1 { v = substr($0, length(k) + 2); sub(/^[ \t]+/, "", v); sub(/[ \t]+$/, "", v); print v }' "$1"
}
lacks() { case "$2" in *"$3"*) bad "$1 (did not want '$3')" ;; *) ok "$1" ;; esac; }

echo "== t_notes_name_their_paths"
if [ -n "${PWSH:-}" ] && [ -f "$REPO_ROOT/scripts/sumela-migrate.ps1" ]; then
  OUT="$("$PWSH" -NoProfile -File "$( [ "$ON_WINDOWS" = true ] && cygpath -m "$REPO_ROOT/scripts/sumela-migrate.ps1" || printf '%s' "$REPO_ROOT/scripts/sumela-migrate.ps1")" lint 2>&1)"; RC=$?
  same "the PowerShell runner's lint passes the shipped notes" 0 "$RC"
  [ "$RC" = 0 ] || printf '%s\n' "$OUT" | sed 's/^/        /'
else echo "  SKIP  the PowerShell runner's lint (pwsh unavailable)"; fi
A1="$(note_line "$NOTES_DIR/upgrade.md" upgrade-01 agent)"; R1="$(note_line "$NOTES_DIR/upgrade.md" upgrade-01 rollback)"
A2="$(note_line "$NOTES_DIR/upgrade.md" upgrade-02 agent)"
has "upgrade-01's agent line names the base detection of v0.20.1 by its path" "$A1" '.sumela/skills/using-second-brain/scripts/sumela-wiki.sh'
has "...a worktree directory outside this checkout" "$A1" 'outside this checkout'
has "...its default next to the checkout" "$A1" 'rev-parse --show-toplevel'
has "...and a pushed branch deleted only by lease" "$A1" '--force-with-lease='
has "upgrade-01's rollback removes the worktree's top, not {ROOT}" "$R1" '--show-toplevel'
has "upgrade-02's agent line names the CRLF-neutral diff" "$A2" 'diff --no-index --ignore-cr-at-eol'
has "...against THEIRS, the release clone's copy" "$A2" '"{SRC}/<path>"'
has "...the Notes: line" "$A2" 'Notes:'
has "...no step for the Memory: line" "$A2" 'needs no step'
has "...and that a diff's exit 1 is not an error" "$A2" 'not an error'
lacks "...no Qdrant step to offer" "$A2" 'offer it as its own step'
lacks "...and no --recover-forks" "$A2" '--recover-forks'
README_TEXT="$(tr -d '\r' < "$NOTES_DIR/README.md")"
STEP1="$(printf '%s\n' "$README_TEXT" | LC_ALL=C awk '/^1\. \*\*Clone\.\*\*/ { on = 1 } /^2\. \*\*Plan\.\*\*/ { on = 0 } on')"
has "README step 1 clones a confirmed local path over git's file transport (bash)" "$STEP1" 'GIT_ALLOW_PROTOCOL=file git clone --no-local'
has "...and in PowerShell" "$STEP1" "\$env:GIT_ALLOW_PROTOCOL='file'"
N20_TEXT="$(tr -d '\r' < "$NOTES_DIR/0.20.0.md")"
lacks "0.20.0.md no longer sends a committed pass to --recover-forks" "$N20_TEXT" '--recover-forks'
has "...plan --source handles it" "$N20_TEXT" 'plan --source'
STEP8="$(printf '%s\n' "$README_TEXT" | LC_ALL=C awk '/^8\. \*\*Never\*\*/ { on = 1 } /^9\. \*\*Rollback/ { on = 0 } on')"
has "README step 8 names --recover-forks" "$STEP8" '--recover-forks'
has "...for a pass that installed an older version" "$STEP8" 'older version'
same "...and no other part of README names it" 0 "$(printf '%s\n' "$README_TEXT" | LC_ALL=C awk '/^8\. \*\*Never\*\*/ { on = 1 } /^9\. \*\*Rollback/ { on = 0 } !on && /[Rr]ecover-?[Ff]orks/ { n++ } END { print n + 0 }')"

echo "== t_adoption_guide_follows_step_8"
# The consumer's guide says what README step 8 and the runner do. Its older-updater part runs from
# "**Never run an older `update.sh`" to the next heading; a part of it is a paragraph or a bullet
# with its indented lines. Phrases are matched with the line breaks and indents folded to a space.
GUIDE_FILE="$REPO_ROOT/docs/second-brain/template/ADOPTION_GUIDE.md"
GUIDE_TEXT="$(tr -d '\r' < "$GUIDE_FILE" 2>/dev/null)"
flat() { printf '%s\n' "$1" | tr '\n' ' ' | tr -s ' '; }
GUIDE_OLDER="$(printf '%s\n' "$GUIDE_TEXT" | LC_ALL=C awk '/^\*\*Never run an older `update\.sh`/ { on = 1 } on && /^#/ { on = 0 } on')"
has "the guide's older-updater part: a pass committed at the release is planned by plan --source" "$(flat "$GUIDE_OLDER")" 'plan --source'
has "...and undone in the upgrade worktree by the printed git revert" "$(flat "$GUIDE_OLDER")" 'git revert'
has "...uncommitted writes are set aside on your yes, under the procedure's stash label" "$(flat "$GUIDE_OLDER")" '-m "SumelaOS writes before the upgrade to vX.Y.Z (may hold your own changes)"'
has "...--recover-forks is still named" "$GUIDE_OLDER" '--recover-forks'
same "...only for a pass at an older version: no part names it without 'older version'" 0 "$(printf '%s\n' "$GUIDE_OLDER" | LC_ALL=C awk '
  function done_part() { gsub(/[ \t]+/, " ", p); if (p ~ /[Rr]ecover-?[Ff]orks/ && p !~ /older version/) n++; p = "" }
  /^$/ || /^- / { done_part() } { p = p " " $0 } END { done_part(); print n + 0 }')"
same "...and no other part of the guide names it" 0 "$(printf '%s\n' "$GUIDE_TEXT" | LC_ALL=C awk '/^\*\*Never run an older `update\.sh`/ { on = 1 } on && /^#/ { on = 0 } !on && /[Rr]ecover-?[Ff]orks/ { n++ } END { print n + 0 }')"
GUIDE_ASKS="$(printf '%s\n' "$GUIDE_TEXT" | LC_ALL=C awk '/^\*\*What it asks you\.\*\*/ { on = 1; next } /^\*\*How you know it worked\.\*\*/ { on = 0 } on')"
lacks "the guide's 'What it asks you' list asks nothing about Qdrant" "$(printf '%s\n' "$GUIDE_ASKS" | LC_ALL=C grep -E '^(- |  )')" 'Qdrant'
has "...and says each developer's next pull or checkout migrates the collections" "$(flat "$GUIDE_ASKS")" 'next pull or checkout'

echo "== t_upgrade01_rollback_subdirectory"
# A repository whose install lives in sub/, its upgrade worktree on sumela/upgrade-<target>:
# upgrade-01's rollback line, run as the runner runs it ({ROOT} = <worktree>/sub, from there).
SR="$WORK/subinst"; mkdir -p "$SR/sub/.sumela"; printf '0.19.0\n' > "$SR/sub/.sumela/VERSION"
if g init -q "$SR" && g -C "$SR" add -A && g -C "$SR" commit -qm base &&
   g -C "$SR" worktree add -q --no-track -b "sumela/upgrade-$TARGET" "$WORK/subinst-wt" main > /dev/null 2>&1; then
  RB="$(note_line "$NOTES_DIR/upgrade.md" upgrade-01 rollback | LC_ALL=C sed 's/{ROOT}/${SUMELA_MIGRATE_ROOT}/g')"
  OUT="$(cd "$WORK/subinst-wt/sub" && SUMELA_MIGRATE_ROOT="$WORK/subinst-wt/sub" bash -c 'cd "$SUMELA_MIGRATE_ROOT" || exit 1
'"$RB" 2>&1)"; RC=$?
  same "upgrade-01's rollback, for an install in a subdirectory, exits 0" 0 "$RC"
  [ "$RC" = 0 ] || printf '%s\n' "$OUT" | sed 's/^/        /'
  if [ ! -d "$WORK/subinst-wt" ]; then ok "...the worktree is removed"; else bad "...the worktree is removed"; fi
  same "...and its branch" "" "$(git -C "$SR" branch --list "sumela/upgrade-$TARGET")"
else bad "the subdirectory fixture and its worktree"; fi

# --- The LF pins (0.20.0-02, repo) and the LF re-checkout (0.20.0-03, developer) -----------------
# add_lf_pins <dir>: 0.20.0-02's agent line, scripted: every line of the installed
# scripts/lib/sumela-gitattributes.list that .gitattributes lacks, in the list's order, below the
# comment line the agent line names (added once, after a blank line).
LF_MARKER="$(LC_ALL=C sed -n 's/^agent: .*below the comment line `\([^`]*\)`.*/\1/p' "$NOTES_DIR"/[0-9]*.md | tr -d '\r' | head -1)"
add_lf_pins() {
  local d="$1" l miss=""
  [ -n "$LF_MARKER" ] && [ -f "$d/scripts/lib/sumela-gitattributes.list" ] || return 1
  while IFS= read -r l; do
    [ -n "$l" ] || continue
    [ -f "$d/.gitattributes" ] && tr -d '\r' < "$d/.gitattributes" | LC_ALL=C grep -qxF -- "$l" && continue
    miss="$miss$l"$'\n'
  done <<EOF
$(tr -d '\r' < "$d/scripts/lib/sumela-gitattributes.list" | LC_ALL=C grep -vE '^[[:space:]]*(#|$)')
EOF
  [ -n "$miss" ] || return 0
  {
    if ! { [ -f "$d/.gitattributes" ] && tr -d '\r' < "$d/.gitattributes" | LC_ALL=C grep -qxF -- "$LF_MARKER"; }; then
      [ -s "$d/.gitattributes" ] && echo ""
      printf '%s\n' "$LF_MARKER"
    fi
    printf '%s' "$miss"
  } >> "$d/.gitattributes"
}
# step_line <id> <key>: that line of a step in the shipped notes, as the runner reads it
step_line() {
  LC_ALL=C awk -v id="$1" -v k="$2" '
    { sub(/\r$/, "") }
    /^```sumela-step/ { inb = 1; m = 0; next }
    inb && /^```/ { inb = 0; next }
    inb && $0 == "id: " id { m = 1 }
    inb && m && index($0, k ":") == 1 { v = substr($0, length(k) + 2); sub(/^[ \t]+/, "", v); sub(/[ \t]+$/, "", v); print v }' "$NOTES_DIR"/[0-9]*.md
}
crs() { tr -cd '\r' < "$1" | wc -c | tr -d ' '; }

echo "== t_dev_step_lf_recheckout"
# A v0.19 install checked out on Windows (core.autocrlf=true: every text file with CRLF), then the
# merged upgrade's pins arrive; 0.20.0-03's own lines, bash and PowerShell, run from the notes on
# it. Pinned paths include a non-ASCII one and one with a space; the helper the lines run is itself
# checked out with CRLF.
PINNED_LIST="scripts/update.sh
scripts/status.sh
scripts/lib/sumela-state.sh
scripts/lib/sumela-eol.sh
.sumela/skills/x/scripts/run.sh
.sumela/skills/$(printf '\303\266')deme/run.sh
.sumela/skills/my skill/run.sh
.sumela/git-hooks/pre-commit"
same "the marker of 0.20.0-02's agent line is the one setup writes" 1 \
  "$(LC_ALL=C grep -cxF "MARKER=\"$LF_MARKER\"" "$REPO_ROOT/scripts/lib/sumela-eol.sh")"
lf_fixture() {  # <dir>: the CRLF checkout, without the pins
  local d="$1" f
  while IFS= read -r f; do
    mkdir -p "$d/$(dirname "$f")"
    [ "$f" = scripts/lib/sumela-eol.sh ] || printf '#!/usr/bin/env bash\necho "%s"\n' "$f" > "$d/$f"
  done <<EOF
$PINNED_LIST
scripts/deploy.sh
EOF
  cp "$REPO_ROOT/scripts/lib/sumela-eol.sh" "$REPO_ROOT/scripts/lib/sumela-eol.ps1" "$REPO_ROOT/scripts/lib/sumela-gitattributes.list" "$d/scripts/lib/"
  chmod +x "$d/.sumela/git-hooks/pre-commit" "$d/scripts/update.sh"
  printf 'docs/second-brain/wiki/_LOG.md merge=union\n' > "$d/.gitattributes"
  printf '0.19.0\n' > "$d/.sumela/VERSION"
  g init -q "$d" && g -C "$d" config core.autocrlf false && g -C "$d" add -A && g -C "$d" commit -qm "a v0.19 install" &&
    g -C "$d" config core.autocrlf true && (cd "$d" && git ls-files -z | xargs -0 rm -f && g checkout -q -- .)
}
pinned_crs() {  # <dir>: how many pinned files hold a CR
  local d="$1" f n=0
  while IFS= read -r f; do [ -f "$d/$f" ] && [ "$(crs "$d/$f")" -gt 0 ] && n=$((n + 1)); done <<EOF
$PINNED_LIST
EOF
  echo "$n"
}
last_line() { printf '%s\n' "$1" | tail -1; }
lf_case() {  # <label> <shell: bash|pwsh>
  local label="$1" sh="$2" d="$WORK/lf-$1" run verify out rc f sha
  local wt="$WORK/lf-$1-wt" old="$WORK/lf-$1-old" gone="$WORK/lf-$1-gone" unix=false
  [ "$ON_WINDOWS" != true ] && [ "$(id -u)" != 0 ] && unix=true
  if [ "$sh" = pwsh ]; then run="$(step_line 0.20.0-03 run.ps1)"; verify="$(step_line 0.20.0-03 verify.ps1)"
  else run="$(step_line 0.20.0-03 run)"; verify="$(step_line 0.20.0-03 verify)"; fi
  if [ -z "$run" ] || [ -z "$verify" ]; then bad "[$label] 0.20.0-03 has its $sh run and verify lines"; return; fi
  # step <line> [dir]: as the runner runs it (ps_step: the PowerShell runner's way)
  step() {
    local at="${2:-$d}"
    if [ "$sh" = pwsh ]; then (cd "$at" && ps_step "$1" 2>&1)
    else (cd "$at" && bash -c "$1" 2>&1); fi
  }
  lf_fixture "$d" || { bad "[$label] the fixture"; return; }
  # More worktrees, all checked out with CRLF before the pins: one that will merge the upgrade,
  # one on a branch that predates it, and one whose directory is gone.
  g -C "$d" branch old && g -C "$d" worktree add -q -b wt "$wt" >/dev/null 2>&1 && g -C "$d" worktree add -q "$old" old >/dev/null 2>&1 &&
    g -C "$d" worktree add -q -b gone "$gone" >/dev/null 2>&1 && rm -rf "$gone" || bad "[$label] the worktrees"
  # A detached worktree on a commit that never had SumelaOS (only packages/app/readme): skipped, not pending.
  local none="$WORK/lf-$1-none" nb nt
  nb="$(printf 'readme\n' | git -C "$d" hash-object -w --stdin)"
  nt="$(printf '100644 blob %s\treadme\n' "$nb" | git -C "$d" mktree)"; nt="$(printf '040000 tree %s\tapp\n' "$nt" | git -C "$d" mktree)"
  nt="$(printf '040000 tree %s\tpackages\n' "$nt" | git -C "$d" mktree)"
  g -C "$d" worktree add -q --detach "$none" "$(git -C "$d" commit-tree -m "no install" "$nt")" >/dev/null 2>&1 || bad "[$label] the worktree without SumelaOS"
  same "[$label] the fixture checks every pinned file out with CRLF, in every worktree" "8 8 8" "$(pinned_crs "$d") $(pinned_crs "$wt") $(pinned_crs "$old")"
  if [ "$ON_WINDOWS" = true ]; then
    # Not checkable here: Git for Windows' bash runs a CRLF script (its runtime ends a #! line at the
    # CR, and its parser drops every CR). The pins are for a bash on the same working tree that does
    # not: WSL, a container, a Linux host. Every check below still holds here.
    echo "  NOTE  [$label] Git Bash runs a hook checked out with CRLF (MSYS2 drops the CRs): that precondition is checked off Windows"
  else
    ( cd "$d" && .sumela/git-hooks/pre-commit ) > /dev/null 2>&1 && bad "[$label] …so the CRLF hook cannot run" || ok "[$label] …so the CRLF hook cannot run"
  fi
  out="$(step "$verify")"; rc=$?
  case "$rc $out" in "1 "*"this checkout lacks the LF pins of repo step 0.20.0-02"*) ok "[$label] verify fails while the checkout lacks the pins, saying so" ;; *) bad "[$label] verify fails while the checkout lacks the pins, saying so ($rc: $out)" ;; esac
  add_lf_pins "$d" && g -C "$d" add .gitattributes && g -C "$d" commit -qm "the upgrade's pins" || bad "[$label] the pins commit"
  g -C "$wt" merge -q --ff-only main || bad "[$label] the worktree merges the upgrade"
  out="$(step "$verify")"
  same "[$label] verify counts the pinned CRLF files of every worktree (not the project's own deploy.sh), and the one that lacks the pins as pending" "crlf=16 missing=0 unreadable=0 pending=1" "$(last_line "$out")"
  case "$out" in *"lf-$label-old:"*"pending: this worktree lacks the LF pins"*"Merge the upgrade into its branch, or remove the worktree"*"run it directly: "*"eol"*"orktrees"*) ok "[$label] …naming it, the way out, and the direct command" ;; *) bad "[$label] …naming it, the way out, and the direct command ($out)" ;; esac
  case "$out" in *"lf-$label-gone:"*"skipped: its directory is gone"*) ok "[$label] …and the one whose directory is gone" ;; *) bad "[$label] …and the one whose directory is gone ($out)" ;; esac
  case "$out" in *"lf-$label-none:"*"skipped: no SumelaOS install at the top in it"*) ok "[$label] …and the one on a commit without SumelaOS, which is not pending" ;; *) bad "[$label] …and the one on a commit without SumelaOS, which is not pending ($out)" ;; esac

  # A local change: this worktree is refused and untouched; the other one is still done.
  printf 'echo local\r\n' >> "$d/scripts/status.sh"; cp "$d/scripts/status.sh" "$WORK/lf-$label.snap"
  out="$(step "$run")"; rc=$?
  case "$rc $out" in "1 "*"refused, nothing was changed"*) ok "[$label] run refuses while a pinned file has a local change" ;; *) bad "[$label] run refuses while a pinned file has a local change ($rc: $out)" ;; esac
  case "$out" in *"refused, nothing was changed"*"has local changes: scripts/status.sh"*) ok "[$label] …naming the file" ;; *) bad "[$label] …naming the file ($out)" ;; esac
  if cmp -s "$d/scripts/status.sh" "$WORK/lf-$label.snap" && [ "$(pinned_crs "$d")" = 8 ]; then ok "[$label] …and touches nothing in that worktree"; else bad "[$label] …and touches nothing in that worktree"; fi
  same "[$label] …while the other worktree that has the pins is done, and the old one is left" "0 8" "$(pinned_crs "$wt") $(pinned_crs "$old")"
  g -C "$d" checkout -q -- scripts/status.sh

  # A change git status cannot see (assume-unchanged): refused, the change kept.
  g -C "$d" update-index --assume-unchanged scripts/update.sh
  printf 'echo mine\r\n' >> "$d/scripts/update.sh"; cp "$d/scripts/update.sh" "$WORK/lf-$label.snap"
  out="$(step "$run")"; rc=$?
  case "$rc $out" in "1 "*"refused, nothing was changed"*) ok "[$label] run refuses a pinned file hidden by assume-unchanged" ;; *) bad "[$label] run refuses a pinned file hidden by assume-unchanged ($rc: $out)" ;; esac
  case "$out" in *"hidden from git status (flag h"*"scripts/update.sh"*) ok "[$label] …naming it" ;; *) bad "[$label] …naming it ($out)" ;; esac
  cmp -s "$d/scripts/update.sh" "$WORK/lf-$label.snap" && ok "[$label] …and the hidden change is kept" || bad "[$label] …and the hidden change is kept"
  g -C "$d" update-index --no-assume-unchanged scripts/update.sh; g -C "$d" checkout -q -- scripts/update.sh

  # skip-worktree: refused, the file stays.
  g -C "$d" update-index --skip-worktree .sumela/skills/x/scripts/run.sh; cp "$d/.sumela/skills/x/scripts/run.sh" "$WORK/lf-$label.snap"
  out="$(step "$run")"; rc=$?
  case "$rc $out" in "1 "*"hidden from git status (flag S"*".sumela/skills/x/scripts/run.sh"*) ok "[$label] run refuses a pinned file under skip-worktree" ;; *) bad "[$label] run refuses a pinned file under skip-worktree ($rc: $out)" ;; esac
  cmp -s "$d/.sumela/skills/x/scripts/run.sh" "$WORK/lf-$label.snap" && ok "[$label] …and leaves it as it was" || bad "[$label] …and leaves it as it was"
  g -C "$d" update-index --no-skip-worktree .sumela/skills/x/scripts/run.sh

  # A pinned file committed with CRLF: a checkout keeps the CRLF, so it is named, not claimed done.
  mkdir -p "$d/.sumela/skills/c"; printf '#!/usr/bin/env bash\r\necho c\r\n' > "$d/.sumela/skills/c/run.sh"
  sha="$(git -C "$d" hash-object -w --no-filters -- .sumela/skills/c/run.sh)"
  g -C "$d" update-index --add --cacheinfo "100644,$sha,.sumela/skills/c/run.sh" && g -C "$d" commit -qm "a CRLF blob"
  out="$(step "$run")"; rc=$?
  case "$rc $out" in "1 "*"committed with CRLF line ends"*".sumela/skills/c/run.sh"*) ok "[$label] run names a pinned file committed with CRLF and refuses" ;; *) bad "[$label] run names a pinned file committed with CRLF and refuses ($rc: $out)" ;; esac
  g -C "$d" add --renormalize -- .sumela/skills/c/run.sh && g -C "$d" commit -qm "renormalized"

  # A pinned file missing from the working tree: verify fails, run refuses.
  rm -f "$d/scripts/lib/sumela-state.sh"
  out="$(step "$verify")"
  case "$(last_line "$out")" in *" missing=1 "*) ok "[$label] verify counts a missing pinned file" ;; *) bad "[$label] verify counts a missing pinned file ($out)" ;; esac
  out="$(step "$run")"; rc=$?
  case "$rc $out" in "1 "*"missing from the working tree"*"scripts/lib/sumela-state.sh"*) ok "[$label] …and run refuses it" ;; *) bad "[$label] …and run refuses it ($rc: $out)" ;; esac
  g -C "$d" checkout -q -- scripts/lib/sumela-state.sh

  # A lone CR (an LF file edited, git says w/-text): counted, and refused as a local change.
  printf 'x\ry\n' >> "$d/scripts/status.sh"
  out="$(step "$verify")"
  same "[$label] verify counts a pinned file with a lone CR" "crlf=7 missing=0 unreadable=0 pending=1" "$(last_line "$out")"
  out="$(step "$run")"; rc=$?
  case "$rc $out" in "1 "*"has local changes: scripts/status.sh"*) ok "[$label] …and run refuses it as a local change" ;; *) bad "[$label] …and run refuses it as a local change ($rc: $out)" ;; esac
  g -C "$d" checkout -q -- scripts/status.sh

  # An unreadable pinned file (git shows an empty w/): counted, and refused.
  if [ "$unix" = true ]; then
    chmod 000 "$d/.sumela/skills/x/scripts/run.sh"
    out="$(step "$verify")"
    same "[$label] verify counts an unreadable pinned file" "crlf=5 missing=0 unreadable=1 pending=1" "$(last_line "$out")"
    out="$(step "$run")"; rc=$?
    case "$rc $out" in "1 "*"cannot be read: .sumela/skills/x/scripts/run.sh"*) ok "[$label] …and run refuses it" ;; *) bad "[$label] …and run refuses it ($rc: $out)" ;; esac
    chmod 644 "$d/.sumela/skills/x/scripts/run.sh"
  fi

  # Only some of the pins (no hooks line): verify and run need every line of the list.
  cp "$d/.gitattributes" "$WORK/lf-$label.ga"
  LC_ALL=C grep -v '^\.sumela/git-hooks/\* text eol=lf' "$WORK/lf-$label.ga" > "$d/.gitattributes"
  out="$(step "$verify")"; rc=$?
  case "$rc $out" in "1 "*"missing from .gitattributes: .sumela/git-hooks/* text eol=lf"*) ok "[$label] verify fails while a pin line is missing, naming it" ;; *) bad "[$label] verify fails while a pin line is missing, naming it ($rc: $out)" ;; esac
  out="$(step "$run")"; rc=$?
  case "$rc $out" in "1 "*"missing from .gitattributes: .sumela/git-hooks/* text eol=lf"*) ok "[$label] …and run refuses to start, naming it" ;; *) bad "[$label] …and run refuses to start, naming it ($rc: $out)" ;; esac
  cp "$WORK/lf-$label.ga" "$d/.gitattributes"

  # A file that cannot be rewritten (its directory is read-only) is left as it was; the others are
  # done. One of them has an unstaged mode change: the run never stages it.
  f=".sumela/skills/my skill/run.sh"
  if [ "$unix" = true ]; then
    chmod -x "$d/.sumela/git-hooks/pre-commit"
    cp "$d/$f" "$WORK/lf-$label.snap"; chmod a-w "$d/.sumela/skills/my skill" "$d/.sumela/skills/c/run.sh"
    out="$(step "$run")"; rc=$?
    chmod u+w "$d/.sumela/skills/my skill" "$d/.sumela/skills/c/run.sh"
    case "$rc $out" in "1 "*"not rewritten, left as it was"*) ok "[$label] files that cannot be rewritten: run exits 1" ;; *) bad "[$label] files that cannot be rewritten: run exits 1 ($rc: $out)" ;; esac
    case "$out" in *"checked out again with LF: 4 files"*"not rewritten, left as it was (read-only): .sumela/skills/c/run.sh"*) ok "[$label] …names a read-only file as such and rewrites the 4 others" ;; *) bad "[$label] …names a read-only file as such and rewrites the 4 others ($out)" ;; esac
    case "$out" in *"not rewritten, left as it was: $f"*) ok "[$label] …and names the one in a read-only directory" ;; *) bad "[$label] …and names the one in a read-only directory ($out)" ;; esac
    case "$out" in *"ermission denied"*) bad "[$label] …with no stray shell error ($out)" ;; *) ok "[$label] …with no stray shell error" ;; esac
    cmp -s "$d/$f" "$WORK/lf-$label.snap" && ok "[$label] …which is left byte for byte" || bad "[$label] …which is left byte for byte"
    same "[$label] …and verify still counts them" "crlf=2 missing=0 unreadable=0 pending=1" "$(last_line "$(step "$verify")")"
    g -C "$d" diff --cached --quiet && ok "[$label] the unstaged mode change of a rewritten file stays unstaged" || bad "[$label] the unstaged mode change of a rewritten file stays unstaged"
    chmod +x "$d/.sumela/git-hooks/pre-commit"
  fi

  # An empty pinned file added with git add -N stays an intent to add.
  mkdir -p "$d/.sumela/skills/ita"; : > "$d/.sumela/skills/ita/run.sh"; g -C "$d" add -N .sumela/skills/ita/run.sh

  # A failed index refresh (another git holds index.lock) is named; the next run repairs it.
  : > "$d/.git/index.lock"
  out="$(step "$run")"; rc=$?
  rm -f "$d/.git/index.lock"
  case "$rc $out" in "1 "*"the index could not be refreshed"*) ok "[$label] a failed index refresh is named, exit 1" ;; *) bad "[$label] a failed index refresh is named, exit 1 ($rc: $out)" ;; esac
  out="$(step "$run")"; rc=$?
  same "[$label] the next run exits 0" 0 "$rc"
  same "[$label] …and the checkout is clean again, no temporary file left (the intent-to-add entry still one)" " A .sumela/skills/ita/run.sh" "$(git -C "$d" status --porcelain --untracked-files=all)"
  same "[$label] verify still fails while the worktree that predates the upgrade is there" "crlf=0 missing=0 unreadable=0 pending=1" "$(last_line "$(step "$verify")")"
  g -C "$d" worktree remove --force "$old" || bad "[$label] removing the old worktree"
  same "[$label] verify then says crlf=0 missing=0 unreadable=0 pending=0" "crlf=0 missing=0 unreadable=0 pending=0" "$(last_line "$(step "$verify")")"
  same "[$label] no pinned file holds a CR, in either worktree with the pins (non-ASCII and spaced paths included)" "0 0" "$(pinned_crs "$d") $(pinned_crs "$wt")"
  same "[$label] …and the other worktree is clean too" "" "$(git -C "$wt" status --porcelain --untracked-files=all)"
  [ "$(crs "$d/scripts/deploy.sh")" -gt 0 ] && ok "[$label] the project's own scripts/deploy.sh is left as it was" || bad "[$label] the project's own scripts/deploy.sh is left as it was"
  if [ "$ON_WINDOWS" != true ]; then [ -x "$d/.sumela/git-hooks/pre-commit" ] && [ -x "$d/scripts/update.sh" ] && ok "[$label] the hook and update.sh keep their exec bit" || bad "[$label] the hook and update.sh keep their exec bit"; fi
  ( cd "$d" && .sumela/git-hooks/pre-commit ) > /dev/null 2>&1 && ok "[$label] …and the hook runs" || bad "[$label] …and the hook runs"
  out="$(step "$run" "$wt")"; rc=$?
  case "$rc $out" in "0 "*"crlf=0: nothing to check out again"*) ok "[$label] a second run, from the other worktree, finds nothing to do" ;; *) bad "[$label] a second run, from the other worktree, finds nothing to do ($rc: $out)" ;; esac
}
if [ -n "$PWSH" ]; then
  # The harness itself: a PowerShell line's `powershell` runs, and its exit code (or a line that
  # cannot run at all) reaches the caller, so no check below passes on a line that never ran.
  same "the PowerShell step harness runs powershell and passes its exit code on" 3 "$(ps_step 'powershell -NoProfile -NonInteractive -Command exit 3' > /dev/null 2>&1; echo $?)"
  same "…and a line that cannot run exits 1, not 0" 1 "$(ps_step 'sumela-no-such-command --check' > /dev/null 2>&1; echo $?)"
fi
lf_case bash bash
if [ -n "$PWSH" ]; then lf_case pwsh pwsh; else echo "  SKIP  0.20.0-03's PowerShell lines (pwsh unavailable)"; fi

echo "== t_eol_subdirectory_installs"
# An install in packages/app of a repository whose top holds a file of the same relative path with
# a staged change (mono), and a repository with an install at the top and one in packages/app
# (multi). 0.20.0-03, run in packages/app, rewrites only that install's CRLF files: every index
# entry of the repository stays as it was (blob, mode, stage), and every other file byte for byte.
snap_tree() {  # <repo>: "<raw hash> <path>" per file outside .git, and the index
  ( cd "$1" && find . -type f -not -path './.git/*' | LC_ALL=C sort | while IFS= read -r f; do
      printf '%s %s\n' "$(git hash-object --no-filters -- "$f")" "$f"; done
    echo "--- index"; git ls-files -s -v; echo "--- staged"; git diff --cached --name-status )
}
eol_files() {  # <dir>: the framework files an install holds
  local d="$1"
  mkdir -p "$d/scripts/lib" "$d/.sumela/git-hooks"
  printf '#!/usr/bin/env bash\necho fw update\n' > "$d/scripts/update.sh"
  printf '#!/usr/bin/env bash\necho fw status\n' > "$d/scripts/status.sh"
  printf '#!/usr/bin/env bash\necho hook\n' > "$d/.sumela/git-hooks/pre-commit"; chmod +x "$d/.sumela/git-hooks/pre-commit"
  cp "$REPO_ROOT/scripts/lib/sumela-eol.sh" "$REPO_ROOT/scripts/lib/sumela-eol.ps1" "$REPO_ROOT/scripts/lib/sumela-gitattributes.list" "$d/scripts/lib/"
}
prefix_case() {  # <label> <shell: bash|pwsh> <kind: mono|multi>
  local label="$1" sh="$2" kind="$3" d="$WORK/px-$1" run out rc before after changed want
  if [ "$sh" = pwsh ]; then run="$(step_line 0.20.0-03 run.ps1)"; else run="$(step_line 0.20.0-03 run)"; fi
  mkdir -p "$d/packages/app"
  if [ "$kind" = mono ]; then mkdir -p "$d/scripts"; printf '#!/bin/sh\necho the project own\n' > "$d/scripts/update.sh"
  else eol_files "$d"; fi
  eol_files "$d/packages/app"
  g init -q "$d" && g -C "$d" config core.autocrlf false && g -C "$d" add -A && g -C "$d" commit -qm base &&
    g -C "$d" config core.autocrlf true && (cd "$d" && git ls-files -z | xargs -0 rm -f && g checkout -q -- .) || { bad "[$label] the fixture"; return; }
  add_lf_pins "$d/packages/app"; [ "$kind" = multi ] && add_lf_pins "$d"
  g -C "$d" add -A && g -C "$d" commit -qm pins
  if [ "$kind" = mono ]; then printf '#!/bin/sh\necho staged by the user\r\n' > "$d/scripts/update.sh"; g -C "$d" add scripts/update.sh; fi
  before="$(snap_tree "$d")"; local st_before; st_before="$(git -C "$d" status --porcelain)"
  if [ "$sh" = pwsh ]; then out="$(cd "$d/packages/app" && ps_step "$run" 2>&1)"; rc=$?
  else out="$(cd "$d/packages/app" && bash -c "$run" 2>&1)"; rc=$?; fi
  same "[$label] run in packages/app exits 0" 0 "$rc"
  case "$out" in *"checked out again with LF: 4 files"*) ok "[$label] …rewriting its 4 CRLF files" ;; *) bad "[$label] …rewriting its 4 CRLF files ($out)" ;; esac
  after="$(snap_tree "$d")"
  same "[$label] every index entry of the repository stays as it was, a staged change included" \
    "$(printf '%s\n' "$before" | sed -n '/^--- index$/,$p')" "$(printf '%s\n' "$after" | sed -n '/^--- index$/,$p')"
  changed="$(diff <(printf '%s\n' "$before" | sed '/^--- index$/,$d') <(printf '%s\n' "$after" | sed '/^--- index$/,$d') | sed -n 's/^> [0-9a-f]* //p' | LC_ALL=C sort | tr '\n' ' ')"
  same "[$label] …and only that install's CRLF files changed in the working tree" \
    "./packages/app/.sumela/git-hooks/pre-commit ./packages/app/scripts/lib/sumela-eol.sh ./packages/app/scripts/status.sh ./packages/app/scripts/update.sh " "$changed"
  same "[$label] …so git status shows what it showed before" "$st_before" "$(git -C "$d" status --porcelain)"
  [ "$kind" = mono ] && same "[$label] …the user's staged change at the top included" "M  scripts/update.sh" "$st_before"
}
prefix_case mono-bash bash mono
prefix_case multi-bash bash multi
if [ -n "$PWSH" ]; then prefix_case mono-pwsh pwsh mono; prefix_case multi-pwsh pwsh multi; fi

echo "== t_eol_ps_bracketed_path"
# Windows PowerShell 5.1 started in a directory whose path holds [ or ] starts in its own program
# directory, while the process directory still names the right one: sumela-eol.ps1 goes back there
# before any git call. Under Git Bash on Windows the step's own lines run 5.1 so; the first check
# starts as 5.1 does there, emulated with this host: a shim started with -File (its command line
# names sumela-eol.ps1, as a -File start of it does) moves to the host's program directory and
# runs the script. Its paths go over in the host's form (npath): Git Bash leaves an argument with
# [ ] in it unconverted.
if [ -z "$PWSH" ]; then echo "  SKIP  pwsh unavailable"; else
  BR="$WORK/br[1]/proj"; mkdir -p "$BR"; eol_files "$BR"
  # git runs inside the directory, never given it as an argument: Git Bash does not convert a /c/
  # path that holds [ ], and git.exe would read it as C:\c\...
  if (cd "$BR" && g init -q && g config core.autocrlf false && g add -A && g commit -qm base &&
      g config core.autocrlf true && git ls-files -z | xargs -0 rm -f && g checkout -q -- .) &&
    add_lf_pins "$BR" && (cd "$BR" && g add -A && g commit -qm pins); then
    printf '%s\n' 'param([string]$Script, [string]$Location)' \
      'if (-not $Location) { $Location = [IO.Path]::GetDirectoryName([Diagnostics.Process]::GetCurrentProcess().MainModule.FileName) }' \
      'Set-Location -LiteralPath $Location' '& $Script @args' 'exit $LASTEXITCODE' > "$WORK/start-elsewhere.ps1"
    out="$(cd "$BR" && "$PWSH" -NoProfile -NonInteractive -File "$(npath "$WORK/start-elsewhere.ps1")" "$(npath "$BR/scripts/lib/sumela-eol.ps1")" "" -Check -AllWorktrees 2>&1)"; rc=$?
    same "a path with [ ], from where Windows PowerShell 5.1 starts there (its program directory): -Check counts the checkout's CRLF files" "0 crlf=4 missing=0 unreadable=0 pending=0" "$rc $(last_line "$out")"
    out="$(cd "$BR" && ps_step "$(step_line 0.20.0-03 run.ps1)" 2>&1)"; rc=$?
    case "$rc $out" in "0 "*"checked out again with LF: 4 files"*) ok "…the step's PowerShell run line rewrites them there" ;; *) bad "…the step's PowerShell run line rewrites them there ($rc: $out)" ;; esac
    out="$(cd "$BR" && ps_step "$(step_line 0.20.0-03 verify.ps1)" 2>&1)"; rc=$?
    same "…and its verify line then passes" "0 crlf=0 missing=0 unreadable=0 pending=0" "$rc $(last_line "$out")"
  else bad "a path with [ ]: the fixture"; fi
fi

echo "== t_eol_ps_replace_recovery"
# sumela-eol.ps1 after a replace attempt (simulated: Windows' ReplaceFile can fail with 1176 or
# 1177 after it removed the original): the checked copy is moved into place, or the temporary copy
# (read-only too, as File.Copy carries the attribute on Windows) is removed while the file is
# still there, and a copy that cannot be removed is reported.
if [ -z "$PWSH" ]; then echo "  SKIP  pwsh unavailable"; else
  R2="$WORK/replace"; mkdir -p "$R2/ro"
  EOL_PS="$(npath "$REPO_ROOT/scripts/lib/sumela-eol.ps1")"; R2N="$(npath "$R2")"
  out="$("$PWSH" -NoProfile -NonInteractive -Command "& {
    . '$EOL_PS'
    \$d = '$R2N'
    [IO.File]::WriteAllText(\"\$d/a\", 'old'); [IO.File]::WriteAllText(\"\$d/a.tmp\", 'new')
    [IO.File]::SetAttributes(\"\$d/a.tmp\", [IO.FileAttributes]::ReadOnly)
    \$s1 = Complete-Replace \"\$d/a\" \"\$d/a.tmp\"
    [IO.File]::WriteAllText(\"\$d/b.tmp\", 'new')
    \$s2 = Complete-Replace \"\$d/b\" \"\$d/b.tmp\"
    \$b = if ([IO.File]::Exists(\"\$d/b\")) { [IO.File]::ReadAllText(\"\$d/b\") } else { '-' }
    [IO.File]::WriteAllText(\"\$d/ro/c\", 'old'); [IO.File]::WriteAllText(\"\$d/ro/c.tmp\", 'new')
    \"\$s1 \$([IO.File]::Exists(\"\$d/a.tmp\")) \$s2 \$b\"
  }" 2>&1)"
  same "file still there: the read-only temporary copy is removed; file gone: the checked copy is moved into place" "kept False moved new" "$out"
  if [ "$ON_WINDOWS" != true ] && [ "$(id -u)" != 0 ]; then
    chmod a-w "$R2/ro"
    out="$("$PWSH" -NoProfile -NonInteractive -Command ". '$EOL_PS'; Complete-Replace '$R2N/ro/c' '$R2N/ro/c.tmp'" 2>&1)"
    chmod u+w "$R2/ro"
    same "a temporary copy that cannot be removed is reported as stranded" stranded "$out"
  fi
  has "the run reports a stranded copy by its path" "$(cat "$REPO_ROOT/scripts/lib/sumela-eol.ps1")" 'a temporary copy is left beside it: $tmp'
  has "…and, after an interrupted replace, that the original may remain under another name" "$(cat "$REPO_ROOT/scripts/lib/sumela-eol.ps1")" 'the original may remain in the same folder under another name'
fi

echo "== t_repo_step_lf_pins_verify_and_rollback"
# 0.20.0-02's own verify and rollback lines, on a project without .gitattributes at HEAD and on one
# with it: verify passes only with every line of the list; the rollback restores HEAD's file, or
# removes the one the step created.
pins_case() {  # <label> <has .gitattributes at HEAD: yes|no>
  local d="$WORK/pins-$1" out rc verify rollback l
  verify="$(step_line 0.20.0-02 verify)"; rollback="$(step_line 0.20.0-02 rollback)"
  mkdir -p "$d/scripts/lib"; cp "$REPO_ROOT/scripts/lib/sumela-gitattributes.list" "$REPO_ROOT/scripts/lib/sumela-eol.sh" "$d/scripts/lib/"
  [ "$2" = yes ] && printf '*.png binary\n' > "$d/.gitattributes"
  g init -q "$d" && g -C "$d" add -A && g -C "$d" commit -qm base
  # Only two of the lines, the ones the old verify asked git about.
  printf '%s\n.sumela/git-hooks/* text eol=lf\nscripts/update.sh text eol=lf\n' "$LF_MARKER" >> "$d/.gitattributes"
  out="$(cd "$d" && bash -c "$verify" 2>&1)"; rc=$?
  case "$rc $out" in "0 pins ok") bad "[$1] verify fails with only some of the lines ($out)" ;; *"missing from .gitattributes: scripts/sumela-*.sh text eol=lf"*) ok "[$1] verify fails with only some of the lines, naming a missing one" ;; *) bad "[$1] verify fails with only some of the lines, naming a missing one ($rc: $out)" ;; esac
  printf '' > "$d/.gitattributes.tmp"; [ "$2" = yes ] && printf '*.png binary\r\n' > "$d/.gitattributes.tmp"
  mv "$d/.gitattributes.tmp" "$d/.gitattributes"; add_lf_pins "$d"
  # CRLF line ends, as a Windows checkout writes them.
  LC_ALL=C awk -v BINMODE=3 '{ sub(/\r$/, ""); printf "%s\r\n", $0 }' "$d/.gitattributes" > "$d/.ga" && mv "$d/.ga" "$d/.gitattributes"
  out="$(cd "$d" && bash -c "$verify" 2>&1)"; rc=$?
  same "[$1] verify passes with every line (CRLF line ends)" "0 pins ok" "$rc $out"
  out="$(cd "$d" && bash -c "$rollback" 2>&1)"; rc=$?
  same "[$1] the rollback line exits 0" 0 "$rc"
  if [ "$2" = yes ]; then same "[$1] …and puts HEAD's .gitattributes back" "*.png binary" "$(cat "$d/.gitattributes" 2>/dev/null)"
  else [ ! -e "$d/.gitattributes" ] && ok "[$1] …and removes the .gitattributes the step created" || bad "[$1] …and removes the .gitattributes the step created"; fi
  same "[$1] …leaving the checkout clean" "" "$(git -C "$d" status --porcelain)"
}
pins_case with-head yes
pins_case without-head no

# --- The release and the project ----------------------------------------------------------------
# repo_needs <notes...>: "<script>\t<flag>" for every flag the repo steps' bash lines (run, verify,
# rollback) pass a scripts/*.sh, and "<script>\t-<Name>" for the PowerShell lines' scripts/*.ps1.
repo_needs() {
  LC_ALL=C awk '
    function scan(cmd,   n, t, i, tok, script) {
      gsub(/"/, "", cmd); n = split(cmd, t, /[ \t]+/); script = ""
      for (i = 1; i <= n; i++) {
        tok = t[i]; sub(/^\{SRC\}\//, "", tok)
        if (tok ~ /^scripts\/[A-Za-z0-9_.-]+\.(sh|ps1)$/) { script = tok; print script "\t"; continue }
        if (script != "" && tok ~ /^--?[A-Za-z][A-Za-z-]*$/) print script "\t" tok
      }
    }
    { sub(/\r$/, "") }
    /^```sumela-step/ { inb = 1; n = 0; repo = 0; next }
    inb && /^```/ { if (repo) for (i = 1; i <= n; i++) scan(c[i]); inb = 0; next }
    inb && /^scope: repo$/ { repo = 1 }
    inb && /^(run|verify|rollback)(\.ps1)?: / { c[++n] = substr($0, index($0, ":") + 2) }' "$@" | LC_ALL=C sort -u
}
# missing_in <tree>: the needed pairs the tree's scripts lack. A .ps1 flag -Name is found as a
# param variable $Name, or as the quoted word '-Name' a script that reads its own $args compares
# (scripts/sumela-registry-parity.ps1), in any letter case.
missing_in() {
  local tree="$1" s fl
  while IFS="$(printf '\t')" read -r s fl; do
    [ -f "$tree/$s" ] || { printf '%s\t(missing script)\n' "$s"; continue; }
    [ -n "$fl" ] || continue
    case "$s" in
      *.ps1) LC_ALL=C grep -qiE -- "[\$]${fl#-}([^A-Za-z0-9_]|\$)|['\"]-${fl#-}['\"]" "$tree/$s" || printf '%s\t%s\n' "$s" "$fl" ;;
      *) LC_ALL=C grep -qF -- "$fl" "$tree/$s" || printf '%s\t%s\n' "$s" "$fl" ;;
    esac
  done
}
echo "== t_needs_heuristic"
mkdir -p "$WORK/needs/scripts"
printf 'param([switch]$Check)\n' > "$WORK/needs/scripts/a.ps1"
printf "foreach (\$a in \$args) { if (\$a -eq '-Sync') { } }\n" > "$WORK/needs/scripts/b.ps1"
printf '# nothing\n' > "$WORK/needs/scripts/c.ps1"
same "a .ps1 flag is found as a param or as a quoted word read from \$args; a missing one is named" \
  "scripts/c.ps1	-Yes" "$(printf 'scripts/a.ps1\t-check\nscripts/b.ps1\t-Sync\nscripts/c.ps1\t-Yes\n' | missing_in "$WORK/needs")"
same "…and this tree's registry parity script takes every flag the notes pass it" "" \
  "$(printf 'scripts/sumela-registry-parity.ps1\t-Check\nscripts/sumela-registry-parity.ps1\t-Sync\nscripts/sumela-registry-parity.ps1\t-Yes\n' | missing_in "$REPO_ROOT")"

write_stub_update() {  # <file>: update.sh's agent mode as the notes use it (R1-04/R1-05 contract)
  cat > "$1" <<'STUB'
#!/usr/bin/env bash
# STUB written by tests/test_migration_notes.sh into a throwaway release ONLY, while this tree's
# updater lacks the agent mode the notes call (R1-04/R1-05). It speaks that contract: --plan,
# --plan-check, --apply-plan, --verify-applied, --stage, --undo-plan. Forks (LOCAL != BASE) are kept.
set -uo pipefail
SRC="" MODE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --source) SRC="$2"; shift ;;
    --plan|--plan-check|--apply-plan|--verify-applied|--stage|--undo-plan) MODE="$1" ;;
    *) echo "stub update.sh: unsupported argument $1" >&2; exit 1 ;;
  esac
  shift
done
ROOT="$PWD"; UPG="$ROOT/.sumela/.upgrade"; mkdir -p "$UPG"; [ -f "$UPG/.gitignore" ] || printf '*\n' > "$UPG/.gitignore"
CORE=".sumela/sumela-prompt.md .sumela/skills .sumela/git-hooks .sumela/rules/templates docs/second-brain/template scripts"
same_text() { cmp -s "$1" "$2" && return 0; [ -f "$1" ] && [ -f "$2" ] && [ "$(tr -d '\r' < "$1" | git hash-object --stdin)" = "$(tr -d '\r' < "$2" | git hash-object --stdin)" ]; }
tree() { mkdir -p "$3"; git -C "$1" archive --format=tar -o "$3.tar" "$2" -- $CORE && tar -xf "$3.tar" -C "$3"; }
fingerprint() { { git -C "$1" rev-parse HEAD; LC_ALL=C sed -n 's/^[a-z]*\t\([^\t]*\)\t.*/\1/p' "$UPG/plan.tsv" | while IFS= read -r p; do if [ -f "$ROOT/$p" ]; then git hash-object -- "$ROOT/$p"; else echo -; fi; done; } | git hash-object --stdin; }
counts() { LC_ALL=C awk -F'\t' '!/^#/ { c[$1]++ } END { printf "%d add, %d apply, %d keep", c["add"], c["apply"], c["keep"] }' "$UPG/plan.tsv"; }
case "$MODE" in
  --plan)
    W="$(mktemp -d)" && [ -n "$W" ] || { echo "stub update.sh: mktemp -d failed" >&2; exit 1; }; base="v$(tr -d '[:space:]' < .sumela/VERSION)"
    tree "$SRC" "$base" "$W/base" && tree "$SRC" HEAD "$W/theirs" || { echo "stub update.sh: cannot read $SRC" >&2; exit 1; }
    { printf '# source %s\n' "$SRC"
      (cd "$W/theirs" && find . -type f | sed 's#^\./##' | LC_ALL=C sort) | while IFS= read -r p; do
        if [ ! -e "$ROOT/$p" ]; then a=add
        elif same_text "$ROOT/$p" "$W/theirs/$p"; then continue
        elif [ -f "$W/base/$p" ] && same_text "$ROOT/$p" "$W/base/$p"; then a=apply
        else a=keep; fi
        if [ -f "$ROOT/$p" ]; then b="$(git hash-object -- "$ROOT/$p")"; else b=-; fi
        printf '%s\t%s\t%s\n' "$a" "$p" "$b"
      done; } > "$UPG/plan.tsv"
    printf '# fingerprint %s\n' "$(fingerprint "$SRC")" >> "$UPG/plan.tsv"
    rm -rf "$W"
    echo "plan: $(counts) (stub; forks are kept)"; LC_ALL=C awk -F'\t' '$1 == "keep" { print "  keep  " $2 }' "$UPG/plan.tsv" ;;
  --plan-check)
    [ -f "$UPG/plan.tsv" ] || { echo "no plan"; exit 4; }
    [ "$(sed -n 's/^# fingerprint //p' "$UPG/plan.tsv")" = "$(fingerprint "$SRC")" ] || { echo "stale plan"; exit 4; }
    echo "plan ok: $(counts)" ;;
  --apply-plan)
    [ -f "$UPG/plan.tsv" ] && [ "$(sed -n 's/^# fingerprint //p' "$UPG/plan.tsv")" = "$(fingerprint "$SRC")" ] || { echo "stale plan" >&2; exit 4; }
    W="$(mktemp -d)" && [ -n "$W" ] || { echo "stub update.sh: mktemp -d failed" >&2; exit 1; }; tree "$SRC" HEAD "$W/theirs"; : > "$UPG/applied.tsv"
    while IFS="$(printf '\t')" read -r a p _; do
      case "$a" in add|apply) mkdir -p "$(dirname "$ROOT/$p")"; cp "$W/theirs/$p" "$ROOT/$p.tmp.$$" && mv -f "$ROOT/$p.tmp.$$" "$ROOT/$p"; printf '%s\n' "$p" >> "$UPG/applied.tsv" ;; esac
    done < "$UPG/plan.tsv"
    v="$(git -C "$SRC" show HEAD:.sumela/VERSION | tr -d '[:space:]')"; old="$(tr -d '[:space:]' < .sumela/VERSION)"
    printf '%s\n' "$v" > .sumela/VERSION; printf '.sumela/VERSION\n' >> "$UPG/applied.tsv"
    . "$SRC/scripts/lib/sumela-provenance.sh"
    sumela_record_write "$v" complete --base-version "$old" --files "$(cat "$UPG/applied.tsv")" || exit 1
    rm -rf "$W"; echo "applied the plan: v$v (stub)" ;;
  --verify-applied)
    src="$(sed -n 's/^# source //p' "$UPG/plan.tsv")"; v="$(tr -d '[:space:]' < .sumela/VERSION)"; k=0
    while IFS="$(printf '\t')" read -r a p b; do
      [ "$a" = keep ] || continue
      [ "$(git hash-object -- "$ROOT/$p")" = "$b" ] || { echo "kept file changed: $p"; exit 3; }; k=$((k + 1))
    done < "$UPG/plan.tsv"
    [ "$v" = "$(git -C "$src" show HEAD:.sumela/VERSION | tr -d '[:space:]')" ] || { echo "VERSION is $v"; exit 3; }
    echo "verified: upgrade complete $v; $k kept unchanged; 0 merged keep their local lines" ;;
  --stage)
    while IFS= read -r p; do git add -A -- "$p"; done < "$UPG/applied.tsv"; echo "staged $(wc -l < "$UPG/applied.tsv" | tr -d ' ') paths" ;;
  --undo-plan)
    [ -f "$UPG/applied.tsv" ] || { echo "nothing to undo"; exit 0; }
    while IFS= read -r p; do
      if git cat-file -e "HEAD:./$p" 2>/dev/null; then git checkout -q HEAD -- "$p"
      else git rm -q --cached --ignore-unmatch -- "$p"; rm -f -- "$p"; fi
    done < "$UPG/applied.tsv"
    rm -f "$UPG/applied.tsv" "$UPG/plan.tsv"; echo "undone: every applied path is back at HEAD (stub)" ;;
  *) echo "stub update.sh: no mode" >&2; exit 1 ;;
esac
STUB
}
write_stub_parity() {  # <file>: the registry parity contract as the notes use it (R1-07)
  cat > "$1" <<'STUB'
#!/usr/bin/env bash
# STUB written by tests/test_migration_notes.sh into a throwaway release ONLY, while this tree
# lacks scripts/sumela-registry-parity.sh (R1-07): --plan, --check, --sync --yes, no drift.
for a in "$@"; do case "$a" in --plan|--check|--sync|--yes) ;; *) echo "stub parity: unsupported $a" >&2; exit 1 ;; esac; done
echo "registry parity: 0 drifted (stub)"
STUB
}

# The throwaway upstream: v0.19.0 is the real v0.19.0 tree; v<TARGET> is this working tree.
REL="$WORK/upstream"; mkdir -p "$REL"
g init -q "$REL"
g -C "$REPO_ROOT" -c core.autocrlf=false archive v0.19.0 | tar -x -C "$REL"
g -C "$REL" add -A && g -C "$REL" commit -qm "SumelaOS 0.19.0" && g -C "$REL" tag -a -m v0.19.0 v0.19.0
g -C "$REL" rm -rq . >/dev/null
if [ "$TARGET" != 0.20.0 ]; then
  g -C "$REPO_ROOT" -c core.autocrlf=false archive v0.20.0 | tar -x -C "$REL"
  g -C "$REL" add -A && g -C "$REL" commit -qm "SumelaOS 0.20.0" && g -C "$REL" tag -a -m v0.20.0 v0.20.0
  g -C "$REL" rm -rq . >/dev/null
fi
( cd "$REPO_ROOT" && git -c core.quotePath=false ls-files -z --cached --others --exclude-standard |
    while IFS= read -r -d '' p; do [ -f "$p" ] && printf '%s\0' "$p"; done ) > "$WORK/release.list"
( cd "$REPO_ROOT" && tar -c -f - --null -T "$WORK/release.list" ) | tar -x -f - -C "$REL"
[ "$RELEASED" = true ] || printf '%s\n' "$TARGET" > "$REL/.sumela/VERSION"
NEEDS="$(repo_needs "$NOTES_DIR/upgrade.md" "$NOTES_DIR"/[0-9]*.md)"
MISSING="$(printf '%s\n' "$NEEDS" | LC_ALL=C grep -v '\.ps1	' | missing_in "$REL")"
MISSING_PS="$(printf '%s\n' "$NEEDS" | LC_ALL=C grep '\.ps1	' | missing_in "$REL")"
MODE=real
if [ -n "$MISSING" ]; then
  if [ "$RELEASED" = true ]; then
    bad "the release tree implements every script and flag its notes call (missing: $(printf '%s\n' "$MISSING" | tr '\t\n' ' ;'))"
  else
    MODE=stub
    echo "  NOTE  pre-release stub mode: this tree lacks $(printf '%s\n' "$MISSING" | tr '\t\n' ' ;')"
    printf '%s\n' "$MISSING" | cut -f1 | LC_ALL=C sort -u | while IFS= read -r s; do
      case "$s" in
        scripts/update.sh) write_stub_update "$REL/$s" ;;
        scripts/sumela-registry-parity.sh) write_stub_parity "$REL/$s" ;;
        *) echo "  FAIL  no stub for $s: implement it or extend this test"; exit 1 ;;
      esac
    done || bad "every missing script has a stub"
  fi
fi
g -C "$REL" add -A && g -C "$REL" commit -qm "SumelaOS $TARGET" && g -C "$REL" tag -a -m "v$TARGET" "v$TARGET"
# Its release candidate, on the same commit: clone_tag and update.sh prefer v$TARGET there. An
# origin that has only the candidate (before the release is tagged) is a bare copy without it.
g -C "$REL" tag -a -m "v$TARGET-rc.1" "v$TARGET-rc.1"
REL_RC="$WORK/upstream-rc.git"
g clone -q --bare "$REL" "$REL_RC" && g -C "$REL_RC" tag -d "v$TARGET" > /dev/null || bad "the candidate-only origin (v$TARGET deleted)"

# The v0.19-shaped project: git archive v0.19.0, its own setup.sh, three forked CORE files and
# a v1 provenance record that lists them (the shape of a project an old updater upgraded). The
# archive is taken with core.autocrlf=false: v0.19.0 predates the *.sh eol=lf pin, and bash in
# WSL, Linux or macOS would not run a CRLF setup.sh (the e2e still checks out every worktree and
# clone with CRLF under the CI's core.autocrlf=true).
FORKS=".sumela/skills/brainstorming/SKILL.md .sumela/rules/security_protocol.md scripts/status.sh"
# make_template <version> <dir>: the v1 record is a v0.19 project's only (v0.20.0 writes its own).
make_template() {
local V="$1" TEMPLATE="$2" f
mkdir -p "$TEMPLATE"
g init -q "$TEMPLATE"
g -C "$REPO_ROOT" -c core.autocrlf=false archive "v$V" | tar -x -C "$TEMPLATE"
# These two are the framework repository's own, and no install gets them: its .gitignore keeps a
# generated AGENTS.md out of git, and its CI workflow is not the one setup writes (--ci).
rm -rf "$TEMPLATE/.gitignore" "$TEMPLATE/.github"
g -C "$TEMPLATE" add -A && g -C "$TEMPLATE" commit -qm "vendor SumelaOS $V"
if ( cd "$TEMPLATE" && bash scripts/setup.sh --non-interactive --project-name Demo --project-purpose "a demo fixture" \
      --stacks backend --ides claude --governance solo --ci ) > "$WORK/setup-$V.log" 2>&1; then :; else
  bad "the v$V setup.sh builds the fixture"; tail -20 "$WORK/setup-$V.log" | sed 's/^/        /'
fi
for f in $FORKS; do printf '\n<!-- local fork line: %s -->\n' "$f" >> "$TEMPLATE/$f"; done
# The project's upstream is the throwaway one: the runner trusts a clone of it only.
printf '# SumelaOS upstream for this fixture\n%s\n' "$REL" > "$TEMPLATE/.sumela/upstream.conf"
# The project's hooks are not under test (fixture commits skip them), but a step line that runs
# git in the upgrade worktree (upgrade-04's rollback: git checkout) runs that worktree's copies.
# A v0.19 checkout has no eol pin, so with core.autocrlf=true they would be written with CRLF:
# Git Bash runs a CRLF hook, but bash in WSL, Linux or macOS would fail the line ("env: bash\r",
# exit 127). They are pinned to LF in .git/info/attributes, which every worktree shares; every
# other file still checks out with CRLF.
printf '.sumela/git-hooks/* text eol=lf\n' > "$TEMPLATE/.git/info/attributes"
g -C "$TEMPLATE" add -A && g -C "$TEMPLATE" commit -qm "project: configure SumelaOS and fork three files"
[ "$V" = 0.19.0 ] && { printf '{\n  "version": "0.19.0",\n  "updated_at": "2026-09-19T10:00:00Z",\n  "pending_rerun": false,\n  "files": [\n'
  printf '    "%s",\n' $FORKS | sed '$ s/,$//'
  printf '  ]\n}\n'; } > "$TEMPLATE/.sumela/.last-update.json"
if [ "$V" != 0.19.0 ]; then :; elif git -C "$TEMPLATE" check-ignore -q .sumela/.last-update.json; then ok "the fixture's v1 record is gitignored, as setup makes it"; else bad "the fixture's v1 record is gitignored"; fi
same "the v$V fixture is clean after setup" "" "$(git -C "$TEMPLATE" status --porcelain)"
}
TEMPLATE="$WORK/template"; make_template 0.19.0 "$TEMPLATE"

# stamp_project <dir> <target>: what an older updater (an update.ps1 before v0.20.0) leaves once it ran
# against the release and its result was committed: the release's framework tree over the project
# (its forks overwritten; the project's own config kept), a line no release has in a file never
# forked, a project file changed in the same commit, VERSION <target> and a v1 record.
NONFORK=".sumela/rules/engineering_philosophy.md"
stamp_project() {
  local d="$1" T="$2" x="$WORK/stamp-tree" f
  mkdir -p "$d/app" && printf 'notes of the project\n' > "$d/app/notes.txt" && g -C "$d" add -A && g -C "$d" commit -qm "project notes" || return 1
  rm -rf "$x"; mkdir -p "$x"
  g -C "$REL" -c core.autocrlf=false archive "v$T" -- .sumela scripts docs/second-brain/template | tar -x -f - -C "$x" || return 1
  for f in .sumela/upstream.conf .sumela/SKILL_REGISTRY.md .sumela/RULE_REGISTRY.md .sumela/local.md .sumela/mirrors.conf; do rm -f "$x/$f"; done
  ( cd "$x" && tar -c -f - . ) | tar -x -f - -C "$d" || return 1
  printf "older updater's non-release line\n" >> "$d/$NONFORK"
  printf 'notes of the project, changed in the same commit\n' >> "$d/app/notes.txt"
  printf '%s\n' "$T" > "$d/.sumela/VERSION"
  { printf '{\n  "version": "%s",\n  "updated_at": "2026-11-01T10:00:00Z",\n  "pending_rerun": false,\n  "files": [\n' "$T"
    printf '    "%s",\n' $FORKS "$NONFORK" | sed '$ s/,$//'
    printf '  ]\n}\n'; } > "$d/.sumela/.last-update.json"
  g -C "$d" add -A && g -C "$d" commit -qm "upgrade SumelaOS to v$T (an older updater)"
}

# --- One end-to-end run ------------------------------------------------------------------------------
# mig: the release clone's runner, run from the project (the README's procedure). The PowerShell
# runner ends its lines with CRLF on Windows: they are read without that CR, as an agent reads
# them, so no "\r" reaches a parsed value (the run: or consent: of a step) or a comparison. A CR
# inside a line (a real leak) stays.
MIG=()
mig() {
  local d="$1"; shift; OUT="$(cd "$d" && "${MIG[@]}" "$@" 2>&1)"; RC=$?
  OUT="${OUT//$'\r\n'/$'\n'}"; OUT="${OUT%$'\r'}"
}
expected_ids() {  # <target>: the repo step ids the shipped notes select for $FROM -> <target>, as a set
  LC_ALL=C awk -v t="$(vkey "$1")" -v from="$(vkey "$FROM")" '
    function vk(v, a) { split(v, a, "."); return sprintf("%06d.%06d.%06d", a[1], a[2], a[3]) }
    FNR == 1 { fv = FILENAME; sub(/.*\//, "", fv); sub(/\.md$/, "", fv) }
    { sub(/\r$/, "") }
    /^```sumela-step/ { inb = 1; id = ""; sc = ""; u = ""; next }
    inb && /^```/ { inb = 0
      if (sc != "repo") next
      if (fv != "upgrade" && !(vk(fv) > from && vk(fv) <= t)) next
      if (u != "" && vk(u) <= t) next
      print id; next }
    inb && /^id: / { id = substr($0, 5) } inb && /^scope: / { sc = substr($0, 8) } inb && /^until: / { u = substr($0, 8) }' "$NOTES_DIR/upgrade.md" "$NOTES_DIR"/[0-9]*.md | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//'
}
# e2e <label> <target> <runner: bash|ps-native|ps-gitbash> [rollback|rc|stamped]
# The project gets its own bare origin, with push.default=upstream: a branch that tracked the
# base would push into it. With "rollback", every shipped repo rollback runs after the commit, in
# reverse order, instead of the completion check. With "rc", the project's upstream has only the
# release candidate (a canary), and the release is tagged on the same commit afterwards. With
# "stamped", an older updater's committed pass (stamp_project) is on the base. The project is
# $TEMPLATE, at version $FROM.
FROM=0.19.0
e2e() {
  local label="$1" T="$2" how="$3" mode="${4:-}" P WT CL O id order log="" n runl consent mainsha b staged="" up="$REL" tag rcsha above=1
  P="$WORK/$label/project"; WT="$WORK/$label/upgrade wt"; CL="$WORK/$label/release clone"; O="$WORK/$label/origin.git"
  mkdir -p "$WORK/$label"; cp -R "$TEMPLATE" "$P"
  tag="v$T"
  if [ "$mode" = rc ]; then
    up="$REL_RC"; tag="v$T-rc.1"
    printf '# SumelaOS upstream for this fixture: the candidate-only origin\n%s\n' "$REL_RC" > "$P/.sumela/upstream.conf"
    g -C "$P" commit -qam "project: upstream at the candidate-only origin" || { bad "[$label] the candidate's upstream.conf"; return; }
  fi
  if [ "$mode" = stamped ]; then
    stamp_project "$P" "$T" || { bad "[$label] an older updater's committed pass (the fixture)"; return; }
    above=2
  fi
  g clone -q --bare "$P" "$O" && g -C "$P" remote add origin "$O" && g -C "$P" fetch -q origin && g -C "$P" config push.default upstream
  mainsha="$(git -C "$O" rev-parse main)"
  g clone -q "$up" "$CL" && g -C "$CL" -c advice.detachedHead=false checkout -q "$tag"
  if [ "$how" = ps-gitbash ]; then
    MIG=(env PSExecutionPolicyPreference=Restricted "$PWSH" -NoProfile -File "$CL/scripts/sumela-migrate.ps1")
  elif [ "$how" = ps-native ]; then
    MIG=("$PWSH" -NoProfile -File "$CL/scripts/sumela-migrate.ps1")
  else
    MIG=(bash "$CL/scripts/sumela-migrate.sh")
  fi
  mig "$P" plan --source "$CL" --scope repo
  if [ "$RC" != 0 ]; then bad "[$label] plan --source exits 0 (exit $RC: $(printf '%s' "$OUT" | tail -5))"; return; fi
  [ "$mode" != stamped ] || has "[$label] plan --source names the VERSION commit that came without the procedure" "$OUT" "came from commit"
  order="$(printf '%s\n' "$OUT" | LC_ALL=C sed -n 's/^    \([^ ]*\)  .*consent=.*/\1/p' | tr '\n' ' ' | sed 's/ $//')"
  same "[$label] the plan selects upgrade.md and every version's repo steps for v$FROM -> v$T" \
    "$(expected_ids "$T")" "$(printf '%s\n' $order | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')"
  case "$order" in "upgrade-01 "*) ok "[$label] the worktree step comes first" ;; *) bad "[$label] the worktree step comes first ($order)" ;; esac
  for id in $order; do
    mig "$P" show "$id"; [ "$RC" = 0 ] || { log="$log show $id ($RC);"; continue; }
    runl="$(printf '%s\n' "$OUT" | sed -n 's/^run: //p')"; consent="$(printf '%s\n' "$OUT" | sed -n 's/^consent: //p')"
    case "$id" in
      upgrade-01)      # the agent line, scripted: a branch that tracks nothing, from the remote base, then set
        g -C "$P" worktree add -q --no-track -b "sumela/upgrade-$T" "$WT" origin/main >/dev/null 2>&1 || { log="$log worktree add;"; continue; }
        mig "$P" set prefix=sumela/ base=origin/main "worktree=$WT"; [ "$RC" = 0 ] || { log="$log set ($RC: $OUT);"; continue; }
        if [ "$mode" = stamped ]; then
          # The base holds the older updater's commit: upgrade-02 waits until the worktree undoes it.
          local setout="$OUT"
          mig "$P" run upgrade-02
          case "$RC $OUT" in "1 "*"upgrade-02 cannot run yet"*) ok "[$label] upgrade-02 waits for the undo (exit 1)" ;; *) bad "[$label] upgrade-02 waits for the undo (exit $RC)" ;; esac
          # Run as printed; the project's own hooks stay out of it, as in every fixture commit here.
          n=""
          while IFS= read -r b; do
            case "$b" in "  git -C "*)
              ( export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0="$WORK/no-hooks"; eval "${b#  }" ) > "$WORK/$label/undo.log" 2>&1 ||
                n="$n [$b: $(tail -2 "$WORK/$label/undo.log")]" ;;
            esac
          done <<EOF
$setout
EOF
          same "[$label] the printed undo lines run (revert, keep the project's paths, commit)" "" "$n"
        fi ;;
      upgrade-05)      # the agent line: not-applicable without .sumela/mirrors.conf
        if [ ! -f "$WT/.sumela/mirrors.conf" ]; then
          mig "$P" record "$id" not-applicable; [ "$RC" = 0 ] || log="$log record $id ($RC);"; continue
        fi
        mig "$P" run "$id"; [ "$RC" = 0 ] || { log="$log run $id ($RC: $(printf '%s' "$OUT" | tail -3));"; continue; } ;;
      0.20.0-02)       # the agent line, scripted: the release's LF pins into the worktree's .gitattributes
        add_lf_pins "$WT" || { log="$log $id: the worktree has no scripts/lib/sumela-gitattributes.list, or the agent line names no marker;"; continue; }
        staged="$staged .gitattributes" ;;
      upgrade-07)      # the agent line, scripted: stage the applied rows and the ledgers, one commit, a push by explicit refspec
        # shellcheck disable=SC2086  # $staged: the files the version steps changed, plain paths
        ( cd "$WT" && bash scripts/update.sh --stage && g add -- .sumela/migrations-applied/ $staged &&
          g commit -qm "chore(sumela): upgrade to v$T" && g push -q -u origin "HEAD:refs/heads/sumela/upgrade-$T" ) > "$WORK/$label/commit.log" 2>&1 ||
          { log="$log commit ($(tail -3 "$WORK/$label/commit.log"));"; continue; } ;;
      *)
        if [ "$runl" = "-" ]; then log="$log $id is run: - and this test has no scripted equivalent (add one);"; continue; fi
        if [ "$consent" = explicit ]; then mig "$P" run "$id" --confirmed-by-user; else mig "$P" run "$id"; fi
        [ "$id" != upgrade-02 ] || printf '%s\n' "$OUT" > "$WORK/$label/up02.log"
        [ "$RC" = 0 ] || { log="$log run $id ($RC: $(printf '%s' "$OUT" | tail -3));"; continue; }
        case "$id" in  # what the agent lines have staged in the upgrade commit
          0.20.1-01|0.20.1-08) staged="$staged AGENTS.md" ;;
          0.20.1-02|0.20.1-10) staged="$staged .gitattributes" ;;
          0.20.1-11) [ ! -f "$WT/.sumela/rules/operational_excellence_maintenance.md" ] || staged="$staged .sumela/rules/operational_excellence_maintenance.md" ;;
          0.20.1-09) staged="$staged .github/workflows/sumela-validate.yml" ;;
        esac ;;
    esac
    mig "$P" verify "$id"; [ "$RC" = 0 ] || { log="$log verify $id ($RC: $(printf '%s' "$OUT" | tail -4));"; continue; }
    mig "$P" record "$id" done; [ "$RC" = 0 ] || log="$log record $id ($RC);"
    [ "$mode" = rc ] && [ "$id" = upgrade-02 ] && has "[$label] upgrade-02's plan says it installs a release candidate" "$(cat "$WORK/$label/up02.log" 2>/dev/null)" "Source:   v$T-rc.1, a release candidate"
    if [ "$mode" = stamped ] && [ "$id" = upgrade-03 ]; then
      # The apply's rollback (--undo-plan) reaches the apply only: the undo commit stays, and a
      # second run plans from the forks again.
      mig "$P" rollback upgrade-03 --confirmed-by-user; [ "$RC" = 0 ] || { log="$log rollback upgrade-03 ($RC: $(printf '%s' "$OUT" | tail -3));"; continue; }
      mig "$P" run upgrade-03; [ "$RC" = 0 ] || { log="$log run upgrade-03 again ($RC: $(printf '%s' "$OUT" | tail -3));"; continue; }
      mig "$P" verify upgrade-03; [ "$RC" = 0 ] || { log="$log verify upgrade-03 again ($RC: $(printf '%s' "$OUT" | tail -4));"; continue; }
      mig "$P" record upgrade-03 done; [ "$RC" = 0 ] || log="$log record upgrade-03 again ($RC);"
    fi
  done
  same "[$label] every step runs and every verify passes, in plan order" "" "$log"
  same "[$label] the upgrade lives on one branch named by {TARGET}" "sumela/upgrade-$T" "$(git -C "$WT" rev-parse --abbrev-ref HEAD 2>/dev/null)"
  if [ "$above" = 1 ]; then same "[$label] …one commit above the base" 1 "$(git -C "$WT" rev-list --count origin/main..HEAD 2>/dev/null)"
  else same "[$label] …two commits above the base: the undo of the older updater's commit, then the upgrade" 2 "$(git -C "$WT" rev-list --count origin/main..HEAD 2>/dev/null)"; fi
  same "[$label] the push went to the upgrade branch on the remote" "$(git -C "$WT" rev-parse HEAD)" "$(git -C "$O" rev-parse "refs/heads/sumela/upgrade-$T" 2>/dev/null)"
  same "[$label] …never to the base (push.default=upstream)" "$mainsha" "$(git -C "$O" rev-parse main)"
  same "[$label] …and the branch now tracks its own remote branch" "origin/sumela/upgrade-$T" "$(git -C "$WT" rev-parse --abbrev-ref '@{upstream}' 2>/dev/null)"
  same "[$label] …whose subject names the release" "chore(sumela): upgrade to v$T" "$(git -C "$WT" log -1 --format=%s 2>/dev/null)"
  same "[$label] the worktree is at v$T" "$T" "$(tr -d '\r\n' < "$WT/.sumela/VERSION")"
  n=0; for f in $FORKS; do LC_ALL=C grep -qF "local fork line: $f" "$WT/$f" || { bad "[$label] fork $f keeps its local line"; n=1; }; done
  [ "$n" = 0 ] && ok "[$label] every fork keeps its local line"
  if [ "$mode" = stamped ]; then
    if [ "$(tr -d '\r' < "$WT/$NONFORK")" = "$(git -C "$REL" show "v$T:$NONFORK" | tr -d '\r')" ]; then ok "[$label] the never-forked file is the release's copy (the older updater's line is gone)"
    else bad "[$label] the never-forked file is the release's copy (the older updater's line is gone)"; fi
    has "[$label] the project file that commit changed keeps the change" "$(cat "$WT/app/notes.txt" 2>/dev/null)" "changed in the same commit"
  fi
  if [ "$mode" = rc ]; then
    has "[$label] upgrade-03's ledger names the candidate it came from" "$(cat "$WT/.sumela/migrations-applied/upgrade-03@$T" 2>/dev/null)" "source: v$T-rc.1 "
  fi
  same "[$label] the upgrade commit carries a ledger entry for every recorded step but the procedural one" \
    "$(printf '%s\n' $order | LC_ALL=C grep -vxc upgrade-07)" \
    "$(git -C "$WT" show --name-only --format= HEAD | LC_ALL=C grep -c '^\.sumela/migrations-applied/')"
  case " $order " in
    *" 0.20.0-02 "*)
      same "[$label] the upgrade commit carries the LF pins (0.20.0-02)" .gitattributes "$(git -C "$WT" show --name-only --format= HEAD | LC_ALL=C grep -x '\.gitattributes')"
      same "[$label] …which pin a framework script and a hook to LF" "lf lf" \
        "$(git -C "$WT" check-attr eol -- scripts/update.sh .sumela/git-hooks/pre-commit | sed 's/.*: eol: //' | tr '\n' ' ' | sed 's/ $//')" ;;
  esac
  case " $order " in
    *" 0.20.1-01 "*)
      n="$(git -C "$WT" diff --numstat origin/main HEAD -- AGENTS.md .github | LC_ALL=C sort -k3 | tr '\t\n' ' ;')"
      same "[$label] AGENTS.md changed in its four lines, the CI workflow in its two steps" "9 9 .github/workflows/sumela-validate.yml;4 4 AGENTS.md;" "$n"
      same "[$label] …the wiki is pinned to LF, an image in it as text=auto" "lf auto" \
        "$(git -C "$WT" check-attr eol text -- docs/second-brain/wiki/x.png | sed 's/.*: //' | tr '\n' ' ' | sed 's/ $//')"
      same "[$label] …and nothing the steps changed is left uncommitted" "" "$(git -C "$WT" status --porcelain -- AGENTS.md .github .gitattributes)" ;;
  esac
  has "[$label] the ledgers are in the provenance record's files" \
    "$(sumela_record_files "$WT/.sumela/.last-update.json" 2>&1)" ".sumela/migrations-applied/upgrade-02@$T"
  same "[$label] the main checkout is untouched" "" "$(git -C "$P" status --porcelain)"
  if [ "$mode" = stamped ]; then same "[$label] …and stays at the older updater's v$T" "$T" "$(tr -d '\r\n' < "$P/.sumela/VERSION")"
  else same "[$label] …and stays at v$FROM" "$FROM" "$(tr -d '\r\n' < "$P/.sumela/VERSION")"; fi
  mig "$WT" plan --scope developer
  if [ "$RC" = 0 ]; then ok "[$label] the upgraded worktree reads its committed notes for developer steps"
  else bad "[$label] the upgraded worktree reads its committed notes for developer steps (exit $RC: $(printf '%s' "$OUT" | tail -3))"; fi
  if [ "$mode" = stamped ]; then
    # The main checkout holds the release's notes since the older updater's commit: its developer
    # steps are that release's, and pending there; no repo step is.
    mig "$P" status --scope repo
    same "[$label] status: no repo step is left" "pending_repo=0" "$OUT"
  else
    mig "$P" status
    # v0.20.0's own notes hold two developer steps, pending in a project that is still at v0.20.0.
    n=0; [ "$FROM" != 0.20.0 ] || n=2
    same "[$label] status: nothing of this upgrade is left" "pending_repo=0 pending_developer=$n" "$OUT"
  fi
  if [ "$mode" = rollback ]; then
    # Every shipped repo rollback, in reverse order, before the merge (README step 9).
    log=""
    for id in $(printf '%s\n' $order | LC_ALL=C sed '1!G;h;$!d'); do
      mig "$P" show "$id"
      printf '%s\n' "$OUT" | grep -q '^rollback: ' || continue
      mig "$P" rollback "$id" --confirmed-by-user; [ "$RC" = 0 ] || log="$log rollback $id ($RC: $(printf '%s' "$OUT" | tail -3));"
      case "$id" in
        upgrade-07) same "[$label] upgrade-07's rollback undoes the upgrade commit" "$(git -C "$P" rev-parse origin/main)" "$(git -C "$WT" rev-parse HEAD 2>/dev/null)" ;;
        upgrade-03) same "[$label] upgrade-03's rollback (--undo-plan) restores VERSION in the worktree" "$FROM" "$(tr -d '\r\n' < "$WT/.sumela/VERSION" 2>/dev/null)" ;;
      esac
    done
    same "[$label] every shipped rollback line runs" "" "$log"
    if [ ! -d "$WT" ]; then ok "[$label] upgrade-01's rollback removes the worktree"; else bad "[$label] upgrade-01's rollback removes the worktree"; fi
    same "[$label] …and the local upgrade branch" "" "$(git -C "$P" branch --list "sumela/upgrade-$T")"
    same "[$label] the main checkout is untouched" "" "$(git -C "$P" status --porcelain)"
    mig "$P" plan --source "$CL" --scope repo
    has "[$label] after the rollbacks the upgrade starts over at upgrade-01" "$OUT" "    upgrade-01  "
    return
  fi
  if [ "$mode" = rc ]; then
    # The release is tagged on the candidate's commit: the canary's install is that release, and
    # its state is never continued under the release (the team upgrades from it afresh).
    rcsha="$(git -C "$REL_RC" rev-parse "v$T-rc.1^{commit}")"
    g -C "$REL_RC" tag -a -m "v$T" "v$T" "$rcsha" && g -C "$CL" fetch -q --tags origin || bad "[$label] the release tagged on the candidate's commit"
    has "[$label] the canary's apply is the release's: --plan-check says applied" "$( cd "$WT" && bash "$CL/scripts/update.sh" --source "$CL" --plan-check 2>&1)" "plan ok: applied"
    has "[$label] …and --verify-applied still verifies" "$( cd "$WT" && bash scripts/update.sh --verify-applied 2>&1)" "verified: upgrade complete $T;"
    mig "$P" plan --source "$CL" --scope repo
    case "$RC $OUT" in "1 "*"a canary is discarded"*) ok "[$label] plan --source from the release refuses to continue the canary (exit 1)" ;; *) bad "[$label] plan --source from the release refuses to continue the canary (exit $RC: $(printf '%s' "$OUT" | tail -3))" ;; esac
    mig "$P" rollback upgrade-01 --confirmed-by-user
    same "[$label] upgrade-01's rollback discards the canary" 0 "$RC"
    mig "$P" plan --source "$CL" --scope repo
    same "[$label] then plan --source starts afresh (exit 0)" 0 "$RC"
    has "[$label] …with upgrade-01 pending" "$OUT" "    upgrade-01  "
    has "[$label] …and upgrade-07 pending" "$OUT" "    upgrade-07  "
    return
  fi
  mig "$P" plan --source "$CL" --scope repo
  has "[$label] plan says every repo step is recorded (the procedural one included) and the merge is left" "$OUT" "every repo step is recorded: merge the upgrade pull request"
  if [ -e "$P/.sumela/.upgrade/migrate.state" ]; then ok "[$label] …and keeps its state until the merge (the rollbacks need it)"; else bad "[$label] …and keeps its state until the merge (the rollbacks need it)"; fi
  # The pull request is merged and the main checkout updated: the upgrade is complete.
  g -C "$P" merge -q --no-ff -m "Merge the upgrade to v$T" "sumela/upgrade-$T" > "$WORK/$label/merge.log" 2>&1 || bad "[$label] the upgrade branch merges into the main checkout ($(tail -3 "$WORK/$label/merge.log"))"
  mig "$P" plan --scope repo
  has "[$label] once the main checkout has the merge, plan reports the upgrade complete" "$OUT" "the upgrade to v$T is complete (the main checkout is at v$T)"
  if [ ! -e "$P/.sumela/.upgrade/migrate.state" ]; then ok "[$label] …and removes its state"; else bad "[$label] …and removes its state"; fi
  [ "$(vkey "$T")" \< "$(vkey 0.20.1)" ] || dev_steps_0_20_1
}
# dev_steps_0_20_1: 0.20.1's developer steps in e2e's merged project. The run: - ones are the agent's:
# their verify fails before, and passes after, the command the agent line names.
dev_steps_0_20_1() {
  local w=.sumela/skills/using-second-brain/scripts/sumela-wiki.sh id
  mig "$P" plan --scope developer
  for id in 03 04 06; do has "[$label] developer step 0.20.1-$id is listed" "$OUT" "0.20.1-$id "; done
  if [ "$ON_WINDOWS" = true ]; then has "[$label] 0.20.1-07 is listed on Windows" "$OUT" "0.20.1-07 "
  else lacks "[$label] 0.20.1-07 is not listed outside Windows" "$OUT" "0.20.1-07 "; fi
  for id in 03 04; do mig "$P" verify "0.20.1-$id"; [ "$RC" != 0 ] && ok "[$label] 0.20.1-$id's verify fails before it" || bad "[$label] 0.20.1-$id's verify fails before it"; done
  ( cd "$P" && bash "$w" bases --write "origin/main" && bash "$w" team key --write dev-a ) > "$WORK/$label/dev.log" 2>&1 || bad "[$label] the commands 03 and 04 name ($(tail -2 "$WORK/$label/dev.log"))"
  for id in 03 04 05; do mig "$P" verify "0.20.1-$id"; same "[$label] 0.20.1-$id's verify passes after it" 0 "$RC"; done
  mig "$P" run 0.20.1-06; same "[$label] 0.20.1-06 waits for the typed yes" 2 "$RC"
  same "[$label] …and wrote no settings file" no "$([ -e "$P/.claude/settings.local.json" ] && echo yes || echo no)"
}

PS_HOW=none
if [ -n "$PWSH" ] && [ -f "$REPO_ROOT/scripts/sumela-migrate.ps1" ]; then
  if [ -z "$MISSING_PS" ]; then PS_HOW=ps-native
  elif [ "$ON_WINDOWS" != true ]; then PS_HOW=ps-gitbash
  fi
fi
# The runs share nothing they write (each has its own $WORK/<label>; the candidate's origin is the rc
# run's alone), so $PAR of them run at a time; each one's output is printed whole, in this order.
PAR="${SUMELA_NOTES_PAR:-4}"; QUEUE=""; NQ=0
bg() {  # <heading, or ""> <label> <e2e arguments...>
  local h="$1" l="$2"; shift
  ( PASS=0 FAIL=0; [ -z "$h" ] || echo "$h"; e2e "$@"; echo "$PASS $FAIL" > "$WORK/count.$l" ) > "$WORK/out.$l" 2>&1 < /dev/null &
  QUEUE="$QUEUE $l"; NQ=$((NQ + 1)); [ "$NQ" -lt "$PAR" ] || flush
}
flush() {
  local l p f
  wait
  for l in $QUEUE; do
    cat "$WORK/out.$l"
    if read -r p f < "$WORK/count.$l"; then PASS=$((PASS + p)); FAIL=$((FAIL + f)); else bad "[$l] the run ended early"; fi
  done
  QUEUE=""; NQ=0
}
ps_pass() {  # <label> <target>
  case "$PS_HOW" in
    ps-native) bg "  -- the PowerShell runner, running the steps' PowerShell forms" "$1" "$2" ps-native ;;
    ps-gitbash) bg "  -- the PowerShell runner, routed through bash (Restricted execution policy)" "$1" "$2" ps-gitbash ;;
    *) if [ -z "$PWSH" ] || [ ! -f "$REPO_ROOT/scripts/sumela-migrate.ps1" ]; then echo "  SKIP  the PowerShell runner (pwsh or scripts/sumela-migrate.ps1 unavailable)"
       else echo "  SKIP  the PowerShell runner on Windows before its tools take every parameter (see the NOTE)"; fi ;;
  esac
}
bg "== t_e2e_repo_steps_v019_fixture ($MODE)" e2e-bash "$TARGET" bash
bg "  -- every shipped repo rollback, in reverse order, before the merge" rollback-bash "$TARGET" bash rollback
ps_pass e2e-ps "$TARGET"
if [ -n "$MISSING_PS" ]; then
  if [ "$RELEASED" = true ]; then
    bad "the release tree implements every PowerShell script and parameter its notes call (missing: $(printf '%s\n' "$MISSING_PS" | tr '\t\n' ' ;'))"
  else
    echo "  NOTE  run.ps1 lines not run natively before the release (missing: $(printf '%s\n' "$MISSING_PS" | tr '\t\n' ' ;'))"
  fi
fi

JUMP="$LATEST"; [ "$(vkey "$TARGET")" \> "$(vkey "$JUMP")" ] && JUMP="$TARGET"
if [ "$JUMP" = "$TARGET" ]; then
  echo "  NOTE  t_e2e_jump_0_19_to_latest: the newest notes are v$JUMP, the release itself: the jump is the runs above, with every version's notes in (0.19.0, $JUMP]"
else
  bg "== t_e2e_jump_0_19_to_latest ($MODE)" jump-bash "$JUMP" bash
  ps_pass jump-ps "$JUMP"
fi
bg "== t_e2e_rc_only_release ($MODE)" rc-bash "$TARGET" bash rc
bg "== t_e2e_after_an_older_updater_committed ($MODE)" stamped-bash "$TARGET" bash stamped
if [ "$TARGET" != 0.20.0 ]; then
  FROM=0.20.0; TEMPLATE="$WORK/template-20"; make_template 0.20.0 "$TEMPLATE"
  bg "== t_e2e_from_0_20_0 ($MODE)" from20-bash "$TARGET" bash
  bg "  -- its rollbacks" from20-rollback "$TARGET" bash rollback
  ps_pass from20-ps "$TARGET"
fi
flush

echo ""
echo "Result: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
