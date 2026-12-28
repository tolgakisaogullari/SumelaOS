#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# tests/test_update_merge.sh — scripts/update.sh never overwrites a fork (R1-04, R1-05).
#
# The updater classifies every CORE file three ways (LOCAL, BASE = upstream at the installed
# version, THEIRS = the new release's tag) and keeps local lines through `git merge-file`. This
# suite pins (each case builds its own fixture with tests/lib/upgrade-fixture.sh):
#   t01  an unmodified file takes upstream's copy and is vouched for in "files"
#   t02  a fork that upstream did not change stays byte-identical (kept: fork)
#   t02b a file you deleted is a readd row: it comes back only on your yes in a terminal
#   t03  a clean merge keeps the local line and the upstream line (merged, never "files")
#   t04  a conflict keeps LOCAL, writes .merge with markers, leaves VERSION (exit 3); --dry-run
#        writes nothing at all
#   t04b the re-run after a partial upgrade still merges, and a decision then completes it
#   t04c with no terminal and no --yes, nothing decides a fork (pre-commit included)
#   t04d an edited .merge survives the re-run as .merge.prev
#   t04e an unanswered .gitignore prompt adds nothing
#   t04f a .merge from an earlier run is never offered once its row is no longer a conflict
#   t04g a resolved .merge survives later runs, however many
#   t05  a CRLF copy of an unmodified file is "apply", not a fork
#   t06  a host file at a path upstream newly ships is never overwritten (collision)
#   t07  a base tree of another version, or a v2 record whose vouched files mostly differ,
#        disables merging: every differing row is review, and the files are named
#   t07b a v1 record listing files re-forked inside the upgrade commit never disables merging
#   t07c one forked file among four a v2 record vouches for is a fork, not a wrong base
#   t07d an unfinished run's record vouches for nothing, even for files edited since
#   t07e vouched files that already hold the new release are no evidence of a wrong base
#   t08  after an older updater overwrote forks and stamped VERSION (uncommitted), the forks
#        come back from HEAD and are merged
#   t08b ... also when that updater wrote a non-tag commit's bytes; your own uncommitted change
#        to a file it did not write is yours
#   t08c ... also when the project's .gitattributes export-ignores the CORE paths
#   t08d a release tree git archive cannot reproduce in full is refused
#   t08e ... and a file you deleted and committed is not re-added under --yes
#   t08f ... and what you staged before the run is named
#   t08g a change on top of that updater's write waits for you, with HEAD's copy as .head, in
#        this run and every later one until you decide
#   t08h your uncommitted edit to a file that updater did not write is merged, never dropped
#   t08i a gitignored live file absent from HEAD is never deleted
#   t08j HEAD's copy is back before any question, so [d]iff shows your fork as yours
#   t08k an untracked copy of an upstream file that nothing attributes is never removed
#   t08l a row waiting for your decision still waits after .sumela/.upgrade/ is cleaned away
#   t08m a working copy that is an upstream version older than the base is your revert
#   t09  the removed-files list: remove when LOCAL = BASE, keep-removed otherwise, rows outside
#        (installed, new] ignored
#   t09b a self-heal keeps a retired fork an older updater overwrote
#   t09c ... and your uncommitted edit to a retired file
#   t09d ... and a change on top of that updater's write to a retired file is a carry row
#   t10  a binary file is never merged
#   t11  a monorepo subdirectory install self-heals from HEAD:<prefix>
#   t12  interactive [s]kip all leaves VERSION and the record says partial (pty)
#   t13  interactive [k]eep is a decision: VERSION is stamped (pty)
#   t13b interactive: Enter, then end of input, decides nothing (pty)
#   t13c interactive: [t]heirs without the typed path replaces nothing (pty)
#   t13d interactive: [m]erged refuses a .merge that still has conflict markers (pty)
#   t13e `yes | update.sh` ends (no terminal: a plan); in a terminal, three non-answers to a question
#        (the first, or a row's) are no answer (pty)
#   t14  files that changed between a tag's version bump and the tag merge only when LOCAL is
#        one of the two copies, otherwise review
#   t15  the CORE list is the v0.19 one (both templates included)
#   t16  the record's upstream_commit is preferred over the tag as BASE
#   t16b a new scripts/update.sh defers the stamp to a re-run (exit 6), which still merges the
#        forks and carries the first pass
#   t16c the release's own updater finishes in one pass
#   t16d an updater older than v0.20.0 is never installed (kept: updater-floor)
#   t16e an older --source is refused: no downgrade
#   t16f a --force re-check of an uncommitted upgrade keeps its record and its forks
#   t16g a consumer-patched updater converges: the merged updater's own pass finishes
#   t16h a partial pass that installed a new updater names it, and only that updater finishes
#   t16i a cut during the record write leaves no temporary file
#   t27  a merged pre-commit stays executable, with no mode change in git diff
#   t28  an uncommitted file in --source is refused; --allow-dirty-source never installs it
#   t28b an untagged --source is refused; a shallow one resolves its origin's newest release
#   t29  a clean merge that breaks a merge pin becomes a conflict
#   t30  a retired fork whose successor is named becomes a carry row with its hunks
#   t30b removed-files rows outside the CORE paths are ignored
#   t31  the live _SCHEMA.md is merged against the template, keeping a local edit
#   t32  a release candidate tag is never the release a clone picks
# Agent mode, the stamp rule, undo and rollback (R1-05):
#   t17  no terminal, no --yes: exit 2, only .sumela/.upgrade/ is written (a forked hook included)
#   t18  --plan then --apply-plan leaves the tree and the record an interactive run (and --yes) leaves
#   t19  the --plan summary stays under 2 KB however many rows
#   t20  a plan the tree, HEAD, a preview or a hand edit changed since is refused (exit 4)
#   t21  --resolve: merged refuses markers, theirs needs --confirm-path, the last decision stamps
#   t22  --yes applies add, apply, merge, remove, .gitignore and schema only (exit 3)
#   t23  a partial upgrade resumes: a --resolve decision stands in later runs; the gate admits it
#   t24  --undo-plan puts the tree back as it was before the run, uncommitted edits included
#   t25  --rollback-to installs the older release and keeps the v0.20.0+ updater (updater-floor)
#   t26  a v0.19-shaped consumer (an old updater, 11 forks, a v1 record or none) stamps 0.20.0, 0 overwrites
#   t33  --plan refuses when the base already has the release (exit 5); after an older updater's
#        uncommitted pass it says how to set that pass aside before the merge; a base whose version
#        the fork point already had is no refusal: one the branch holds (and reverted below on
#        purpose), also once it moves on by other commits, and one whose procedure ledger of that
#        version the fork point holds too; one that gets the procedure's upgrade after the fork (a
#        ledger the fork point lacks), or raises its version again, is
#   t34  --recover-forks merges back forks an older updater overwrote and committed
#   t35  --verify-applied checks the result (a tampered kept or merged file fails); --stage stages it
#   t36  .sumela/.upgrade/ ignores itself, without the .gitignore reconcile
#   t37  --plan lists the merged instruction files and the IDE mirrors (and says when Python is absent)
#   t38  a text-mode awk (Git for Windows' gawk without BINMODE) changes no result
# The R1-05 review (data safety, contract, portability):
#   t39  --resolve never stamps a tree that lost the upgrade, nor rows of a replaced plan; verify sees it
#   t40  --undo-plan after --stage puts the index back too, a change you staged before included
#   t41  --undo-plan keeps a file you changed after the run in .sumela/.upgrade/undone/
#   t42  outside git, --undo-plan reaches back to the last finished run only
#   t43  a hand-made plan row with a fresh fingerprint, or applied.tsv row, outside what a run writes: refused
#   t44  --undo-plan refuses, touching nothing, when a copy from before the run is gone
#   t45  a temporary file an interrupted write left in a CORE directory is removed
#   t46  a CORE directory symlinked out of the install is never written through
#   t47  an org-shared rule the sync rewrote comes back with --undo-plan, also when python3 ends its
#        lines in CR LF (as on Windows)
#   t48  --stage leaves a file the registry sync left as it was (your work in progress) unstaged
#   t49  a run cut before its stamp never looks like an older updater's pass
#   t50  --resolve: merged over a file changed since --plan, drop without --confirm-path, a re-tagged release
#   t51  --recover-forks leaves a fork you replaced with upstream's copy on purpose
#   t52  --verify-applied checks a decided file as the decision left it
#   t53  an unrelated commit mid-upgrade strands nothing: --stage and --undo-plan still see every file
#   t54  core.fileMode=false: --stage stages a release script executable
#   t55  --resolve without --source clones the release the rows wait for, not a newer one
#   t56  registry parity per mode: --plan and --apply-plan report its summary, --yes syncs and stages it
#   t57  a rollback through --plan and --apply-plan, and a --rollback-to the plan does not hold
#   t58  --plan on a current install writes a plan with no change, which checks, applies and verifies
#   t19b --plan stays under 2 KB with many self-heal rows and warnings (all in notes.txt)
#   t59  an install path holding a quote (Git Bash: through cygpath -m)
#   t60  core.fileMode=false and a chmod that sets nothing: the bit goes to the index at --stage
#   t61  --stage leaves out a gitignored path with a non-ASCII byte
#   t62  --apply-plan never migrates the Qdrant collections; the plan says no step is needed (the
#        pull hooks migrate them) and names the command
#   t63  --resolve settles a carry row with keep, or drop
#   t64  --apply-plan --without schema,readd declines both, and the result verifies
#   t65  a plain re-run in a terminal resumes a partial upgrade (pty)
# The R1-05 verification:
#   t66  a clean merge that equals your file (it held upstream's change already) is never stale
#   t67  --plan after the stamp keeps the upgrade's plan, so --verify-applied still checks every row
#   t68  a base merged in mid-upgrade that touched a written file never drops it from --stage
#   t69  registry parity runs after the updater rows, whose library the release's parity script sources
#   t70  --undo-plan after a .gitignore reconcile takes the line back, and moves nothing aside
#   t71  a refused --undo-plan changes nothing; once the commit is rolled back (reset --soft), it works
#   t72  an applied.tsv naming an overlay stack rule is refused
#   t73  the --plan summary lists the rows that wait for a decision first
#   t74  --undo-plan refuses an upgrade HEAD holds, a file edited since included (with core.autocrlf too)
#   t75  --resolve refuses while a merged file is back to its base (git checkout, git stash), 0 0 rows too
#   t76  a merged file edited before --resolve needs one re-plan and re-apply, and no more
#   t77  --plan-check and --apply-plan of a complete upgrade's plan say so (exit 0); a newer release's: exit 4
# update.ps1 runs this updater (R1-06):
#   t78  a v0.19 port of update.ps1 is replaced (.bak kept); a patched one kept by --take local, or a
#        release's pre-0.20 one (floor), is named as an updater that overwrites forks
#   t79  --recover-forks never restores a pre-0.20 update.sh or update.ps1 (floor rows)
#   t80  a relative --source is found from where the updater runs, not from the install root
#   t81  a run through update.ps1 prints the commands to run next in its PowerShell form
# Git for Windows:
#   t82  under MSYS2's argument conversion (a git stand-in on PATH), --recover-forks still reads the
#        base release and --plan still sees a base that has the release: no <ref>:<path> argument
#        reaches git in a form MSYS2 rewrites
# Release candidates and the agent-facing texts (R1-15, v0.20.0-rc.2):
#   t83  a full clone checked out (detached) at an annotated v<V>-rc.<n> installs that candidate, for a
#        canary: the plan, plan.tsv and the stamp say so; once v<V> is tagged on the same commit the
#        install is that release; a later build of v<V> is named with --plan --force, an older one
#        with "nothing to do", and a depth-1 source that cannot show which says so and names a full clone
#   t84  a lightweight, malformed or other version's candidate, one elsewhere in the clone, one at a
#        branch tip, a candidate whose v<V> is another commit, and one at the HEAD of a depth-1 clone
#        without an origin are refused (exit 1, nothing written), with the commands to run (quoted
#        for PowerShell through update.ps1; a full clone, and the release's URL where there is no
#        origin) and never --allow-untagged-source
#   t85  a shallow clone never installs a candidate at its HEAD: it installs the newest release
#   t86  the partial-apply text names --resolve, agent-first, before the terminal re-run
#   t87  --verify-applied names and checks the rows you decided (merged, theirs), CRLF aside;
#        decisions.tsv rows carry the CR-stripped blob as a fourth field
#   t88  --help and -h print the usage, anywhere, every option's description in one column; an
#        unknown option names --help and the running file
#   t89  a decision of an earlier build of the same version (theirs, local, drop on rc.1) never fails
#        --verify-applied after a later build (rc.2) wrote, kept or added that file: the file is
#        checked as the later plan's row
# v0.20.1 (R1-32):
#   t90  the plan's Memory line shows only where the Qdrant plugin ran (.sumela/_migration/)
#   t91  a release file the project gitignores and never committed is not called one the user deleted
#   t92  --plan in the main checkout, for a release with a migration procedure, names that procedure
#   t93  a candidate's conflict markers name its tag; an install a merged canary left upgrades from
#        the candidate's commit (its committed ledger), unless it was brought to the release since
#   t94  the runner's command for a stamp below the release: --recover-forks --from <its parent>, from
#        the newer release's clone, brings the fork back, and the next plan merges it
#   t95  --recover-forks brings back a live _SCHEMA.md an older updater's template overwrote, by the
#        same plan, apply and --resolve; one that was a release's own template is no fork
# The pty cases need python3 and a Unix pty: skipped otherwise. t28b's shallow part and t32 are
# skipped on Windows (file:// to an MSYS path), and so is t37's run without Python (a PATH of links).
#
# Run from anywhere:  bash tests/test_update_merge.sh [<case-prefix>...]
# Exit 0 = all assertions passed, 1 = a failure (printed above).
# -----------------------------------------------------------------------------
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
UPDATER="$REPO_ROOT/scripts/update.sh"
PTY="$SCRIPT_DIR/lib/pty_run.py"
[ -f "$UPDATER" ] || { echo "FAIL: $UPDATER missing"; exit 1; }
# shellcheck source=lib/upgrade-fixture.sh
. "$SCRIPT_DIR/lib/upgrade-fixture.sh"
# shellcheck source=lib/msys-argconv.sh
. "$SCRIPT_DIR/lib/msys-argconv.sh"
# shellcheck source=../scripts/lib/sumela-provenance.sh
. "$REPO_ROOT/scripts/lib/sumela-provenance.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/test_update_merge.XXXXXX")" && [ -n "$WORK" ] && [ -d "$WORK" ] || { echo "FAIL: cannot create a temporary directory (mktemp -d)" >&2; exit 1; }   # a template: macOS mktemp ignores TMPDIR without one
trap 'cd / 2>/dev/null; rm -rf "$WORK"' EXIT
WORK="$(cd "$WORK" && pwd -P)" && [ -n "$WORK" ] || { echo "FAIL: cannot enter the temporary directory" >&2; exit 1; }
# Every case runs the updater inside its own fixture. The suite itself stands in an empty scratch
# directory, so a run that forgot to cd finds no install ("No .sumela/ found") instead of updating
# the checkout this suite was started from.
mkdir "$WORK/cwd" && cd "$WORK/cwd" || { echo "FAIL: cannot enter $WORK/cwd"; exit 1; }
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_PREFIX
TAB="$(printf '\t')"

PASS=0 FAIL=0
ok()   { echo "  PASS  $1"; PASS=$((PASS + 1)); }
bad()  { echo "  FAIL  $1"; FAIL=$((FAIL + 1)); }
skip() { echo "  SKIP  $1"; }
tail_log() { [ -f "$1" ] && tail -n 40 "$1" | sed 's/^/      | /'; }
same() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1"; printf '      expected: %s\n      got:      %s\n' "$2" "$3"; fi; }
expect_rc() {  # <label> <want> <got> <log>
  if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (exit $3, wanted $2)"; tail_log "$4"; fi
}
strip_cr() { tr -d '\r' < "$1"; }
has_line()   { if [ -f "$2" ] && strip_cr "$2" | LC_ALL=C grep -qxF -- "$3"; then ok "$1"; else bad "$1 (no line '$3' in $2)"; fi; }
lacks_line() { if [ -f "$2" ] && ! strip_cr "$2" | LC_ALL=C grep -qxF -- "$3"; then ok "$1"; else bad "$1 (line '$3' in $2, or no file)"; fi; }
same_bytes() { if cmp -s "$2" "$3"; then ok "$1"; else bad "$1 ($2 and $3 differ)"; fi; }
same_text()  { if [ -f "$2" ] && [ -f "$3" ] && [ "$(strip_cr "$2")" = "$(strip_cr "$3")" ]; then ok "$1"; else bad "$1 ($2 and $3 differ)"; fi; }
exists()  { if [ -e "$2" ]; then ok "$1"; else bad "$1 ($2 missing)"; fi; }
absent()  { if [ ! -e "$2" ]; then ok "$1"; else bad "$1 ($2 exists)"; fi; }
log_has()   { if LC_ALL=C grep -qF -- "$3" "$2"; then ok "$1"; else bad "$1 (no '$3' in the output)"; tail_log "$2"; fi; }
log_lacks() { if ! LC_ALL=C grep -qF -- "$3" "$2"; then ok "$1"; else bad "$1 ('$3' in the output)"; LC_ALL=C grep -F -- "$3" "$2" | head -3 | sed 's/^/      | /'; fi; }
in_list()     { if printf '%s\n' "$2" | LC_ALL=C grep -qxF -- "$3"; then ok "$1"; else bad "$1 ('$3' not in: $(printf '%s' "$2" | tr '\n' ' '))"; fi; }
not_in_list() { if ! printf '%s\n' "$2" | LC_ALL=C grep -qxF -- "$3"; then ok "$1"; else bad "$1 ('$3' is listed)"; fi; }
rec() { sumela_record_get "$2" "$1/.sumela/.last-update.json" 2>/dev/null; }   # <install> <key>
rec_files() { sumela_record_files "$1/.sumela/.last-update.json"; }
ver_of() { tr -d '[:space:]' < "$1/.sumela/VERSION"; }
upg() { printf '%s/.sumela/.upgrade/%s' "$1" "$2"; }               # <install> <artifact>
is_windows() { case "$(uname -s 2>/dev/null)" in MINGW*|MSYS*|CYGWIN*) return 0 ;; esac; return 1; }
# A path as the updater prints it: on Git Bash it names the install root and --source in the mixed
# form (cygpath -m: C:/Users/...), which this suite's own paths (/c/Users/...) are not.
npath() { if command -v cygpath >/dev/null 2>&1; then cygpath -m -- "$1"; else printf '%s' "$1"; fi; }
pty_available() {
  command -v python3 >/dev/null 2>&1 && ! is_windows || return 1
  python3 -I "$PTY" --timeout 5 -- true >/dev/null 2>&1; [ $? -ne 126 ]
}
rc_in() {  # <label> <got> <log> <want>...: the exit is one of <want>
  local l="$1" got="$2" log="$3" w; shift 3
  for w in "$@"; do [ "$got" = "$w" ] && { ok "$l"; return; }; done
  bad "$l (exit $got, wanted one of: $*)"; tail_log "$log"
}
git_shim() {  # <dir>: a git that ignores GIT_ALLOW_PROTOCOL, so the updater may reach a file:// fixture
  local real; real="$(command -v git)"; mkdir -p "$1"
  printf '#!/bin/sh\nunset GIT_ALLOW_PROTOCOL\nexec "%s" "$@"\n' "$real" > "$1/git"; chmod 755 "$1/git"
}
A=.sumela/skills/alpha/SKILL.md B=.sumela/skills/beta/SKILL.md G=.sumela/skills/gamma/SKILL.md
P=.sumela/sumela-prompt.md H=.sumela/git-hooks/pre-commit

# base_upstream <dir>: fx_upstream, released as v0.19.0
base_upstream() { fx_upstream "$1" && fx_release "$1" 0.19.0; }

# --- t01 ---------------------------------------------------------------------------------
t01_unmodified_applies() {
  local d="$WORK/t01" rc; local up="$d/up" c="$d/c" log="$d/log"
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_update "$c" "$up" "$log" --yes; rc=$?
  expect_rc "t01: exit 0" 0 "$rc" "$log"
  same_text "t01: the unmodified file is upstream's v0.20.0 copy" "$c/$A" "$up/$A"
  in_list "t01: it is vouched for in files" "$(rec_files "$c")" "$A"
  same "t01: VERSION is stamped" 0.20.0 "$(ver_of "$c")"
  same "t01: the record is v2 and complete" "2 0.20.0 false" "$(rec "$c" updater_schema) $(rec "$c" version) $(rec "$c" partial_upgrade)"
  same "t01: upstream_commit is the release's commit" "$(git -C "$up" rev-parse v0.20.0)" "$(rec "$c" upstream_commit)"
  same "t01: git status lists the file and VERSION only" "$(printf ' M .sumela/VERSION\n M %s' "$A")" "$(git -C "$c" status --porcelain)"
}

# --- t02 ---------------------------------------------------------------------------------
t02_fork_kept_when_upstream_unchanged() {
  local d="$WORK/t02" rc; local up="$d/up" c="$d/c" log="$d/log"
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$B" 3 "beta local three"; fx_commit "$c" "fork beta"
  cp "$c/$B" "$d/beta.before"
  fx_update "$c" "$up" "$log" --yes; rc=$?
  expect_rc "t02: exit 0" 0 "$rc" "$log"
  same_bytes "t02: the fork is byte-identical" "$d/beta.before" "$c/$B"
  in_list "t02: kept with why=fork" "$(rec "$c" kept)" "$B${TAB}fork"
  not_in_list "t02: never vouched for in files" "$(rec_files "$c")" "$B"
  same "t02: VERSION is stamped (a fork upstream did not touch needs no decision)" 0.20.0 "$(ver_of "$c")"
}

# --- t03 ---------------------------------------------------------------------------------
t03_clean_merge_keeps_local_lines() {
  local d="$WORK/t03" rc; local up="$d/up" c="$d/c" log="$d/log"
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 3 "alpha local three"; fx_commit "$c" "fork alpha"
  fx_update "$c" "$up" "$log" --yes; rc=$?
  expect_rc "t03: exit 0" 0 "$rc" "$log"
  has_line "t03: the local line survives" "$c/$A" "alpha local three"
  has_line "t03: the upstream line arrives" "$c/$A" "alpha upstream twenty-five"
  in_list "t03: recorded in merged" "$(rec "$c" merged)" "$A"
  not_in_list "t03: never in files (its local hunks are reviewed as authored)" "$(rec_files "$c")" "$A"
  same "t03: VERSION is stamped" 0.20.0 "$(ver_of "$c")"
}

# --- t04 ---------------------------------------------------------------------------------
t04_conflict_keeps_local() {
  local d="$WORK/t04" rc; local up="$d/up" c="$d/c" log="$d/log" m
  base_upstream "$up"
  fx_set_line "$up/$A" 10 "alpha upstream ten"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 10 "alpha local ten"; fx_commit "$c" "fork alpha"
  cp "$c/$A" "$d/alpha.before"
  fx_update "$c" "$up" "$d/dry.log" --dry-run; rc=$?
  expect_rc "t04: --dry-run exits 0" 0 "$rc" "$d/dry.log"
  log_has "t04: --dry-run names the conflict" "$d/dry.log" "conflict     $A"
  same "t04: --dry-run writes nothing (git status is clean)" "" "$(git -C "$c" status --porcelain --ignored)"
  fx_update "$c" "$up" "$log" --yes; rc=$?
  expect_rc "t04: a conflict waits for a decision (exit 3)" 3 "$rc" "$log"
  same_bytes "t04: LOCAL is unchanged" "$d/alpha.before" "$c/$A"
  m="$(upg "$c" "$A.merge")"
  exists "t04: the merge is written to .sumela/.upgrade/<path>.merge" "$m"
  has_line "t04: .merge holds the local marker" "$m" "<<<<<<< local"
  has_line "t04: .merge holds the upstream marker" "$m" ">>>>>>> upstream v0.20.0"
  has_line "t04: .merge holds the local line" "$m" "alpha local ten"
  has_line "t04: .merge holds the upstream line" "$m" "alpha upstream ten"
  same "t04: VERSION is unchanged" 0.19.0 "$(ver_of "$c")"
  same "t04: the record says partial, at the installed version" "true 0.19.0" "$(rec "$c" partial_upgrade) $(rec "$c" version)"
  log_has "t04: the run names the waiting file" "$log" "Partial upgrade: 1 file(s)"
  # The install's own scripts/update.sh may still be a pre-0.20 updater: the hint names this one.
  log_has "t04: the re-run hint names the running updater and its source" "$log" "bash $UPDATER --source $(npath "$up")"
}

# --- t05 ---------------------------------------------------------------------------------
t05_crlf_local_is_unmodified() {
  local d="$WORK/t05" rc; local up="$d/up" c="$d/c" log="$d/log"
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_crlf "$c/$A"; fx_commit "$c" "a CRLF checkout"
  fx_update "$c" "$up" "$log" --yes; rc=$?
  expect_rc "t05: exit 0" 0 "$rc" "$log"
  same_text "t05: the CRLF copy took upstream's file (apply)" "$c/$A" "$up/$A"
  in_list "t05: vouched for in files" "$(rec_files "$c")" "$A"
  not_in_list "t05: not a merge" "$(rec "$c" merged)" "$A"
  log_lacks "t05: no conflict" "$log" "conflict"
}

# --- t06 ---------------------------------------------------------------------------------
t06_collision_host_file_kept() {
  local d="$WORK/t06" rc; local up="$d/up" c="$d/c" log="$d/log" D=.sumela/skills/delta/SKILL.md
  base_upstream "$up"
  mkdir -p "$up/.sumela/skills/delta"; fx_lines delta 30 > "$up/$D"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  mkdir -p "$c/.sumela/skills/delta"; echo "a host file of the project" > "$c/$D"; fx_commit "$c" "host file"
  cp "$c/$D" "$d/delta.before"
  fx_update "$c" "$up" "$log" --yes; rc=$?
  expect_rc "t06: a collision waits for a decision (exit 3)" 3 "$rc" "$log"
  same_bytes "t06: the host file is never overwritten" "$d/delta.before" "$c/$D"
  same_text "t06: upstream's copy is offered as .theirs" "$(upg "$c" "$D.theirs")" "$up/$D"
  log_has "t06: the row is a collision" "$log" "collision    $D"
  same "t06: VERSION is unchanged" 0.19.0 "$(ver_of "$c")"
}

# --- t07 ---------------------------------------------------------------------------------
t07_wrong_base_disables_merge() {
  local d="$WORK/t07" rc; local up="$d/up" c="$d/c" c2="$d/c2" log="$d/log" log2="$d/log2"
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_set_line "$up/$G" 25 "gamma upstream twenty-five"
  fx_release "$up" 0.20.0
  # (a) the record's base commit is the v0.20.0 release: its tree says 0.20.0, the install 0.19.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 3 "alpha local three"; fx_set_line "$c/$B" 3 "beta local three"; fx_commit "$c" forks
  fx_record_v2 "$c" 0.19.0 "$(git -C "$up" rev-parse v0.20.0)" "$P"
  cp "$c/$A" "$d/alpha.before"; cp "$c/$B" "$d/beta.before"
  fx_update "$c" "$up" "$log" --yes; rc=$?
  expect_rc "t07: a base of another version leaves every differing file waiting (exit 3)" 3 "$rc" "$log"
  log_has "t07: the run says why" "$log" "says v0.20.0, the install says v0.19.0: merging disabled"
  log_has "t07: the fork that would merge is review" "$log" "review       $A"
  log_has "t07: the fork that would be kept is review" "$log" "review       $B"
  log_has "t07: even the unmodified file is review (nothing proves it unmodified)" "$log" "review       $G"
  same_bytes "t07: fork one untouched" "$d/alpha.before" "$c/$A"
  same_bytes "t07: fork two untouched" "$d/beta.before" "$c/$B"
  same "t07: VERSION is unchanged" 0.19.0 "$(ver_of "$c")"
  # (b) a valid base, but three of the four files a v2 record vouches for differ from it
  fx_consumer "$c2" "$up" v0.19.0
  fx_set_line "$c2/$A" 3 "alpha local three"; fx_set_line "$c2/$B" 3 "beta local three"; fx_set_line "$c2/$G" 3 "gamma local three"
  fx_commit "$c2" forks
  fx_record_v2 "$c2" 0.19.0 "$(git -C "$up" rev-parse v0.19.0)" "$A" "$B" "$G" "$P"
  fx_update "$c2" "$up" "$log2" --yes; rc=$?
  expect_rc "t07: mostly-differing vouched files disable merging (exit 3)" 3 "$rc" "$log2"
  log_has "t07: the run counts them" "$log2" "3 of 4 vouched files differ from base v0.19.0 (wrong base?)"
  log_has "t07: the run names them" "$log2" " $A $B $G"
  log_has "t07: a fork is review then" "$log2" "review       $A"
}

# --- t07b --------------------------------------------------------------------------------
t07b_vouched_file_reforked_in_upgrade_commit() {
  local d="$WORK/t07b" rc; local up="$d/up" c="$d/c" log="$d/log"
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_set_line "$up/$G" 25 "gamma upstream twenty-five"
  fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  # The flagship's shape: the upgrade commit re-forked files by hand, and the v1 record lists them.
  fx_set_line "$c/$A" 3 "alpha local three"; fx_set_line "$c/$B" 3 "beta local three"; fx_commit "$c" "upgrade, re-forked"
  fx_record_v1 "$c" 0.19.0 "$A" "$B" "$G" "$P"
  cp "$c/$B" "$d/beta.before"
  fx_update "$c" "$up" "$log" --yes; rc=$?
  expect_rc "t07b: exit 0" 0 "$rc" "$log"
  log_lacks "t07b: a v1 record never disables merging" "$log" "merging disabled"
  in_list "t07b: the re-forked file upstream changed is merged" "$(rec "$c" merged)" "$A"
  has_line "t07b: its local line survives" "$c/$A" "alpha local three"
  in_list "t07b: the re-forked file upstream left alone is kept" "$(rec "$c" kept)" "$B${TAB}fork"
  same_bytes "t07b: and untouched" "$d/beta.before" "$c/$B"
  in_list "t07b: the unforked upstream change is applied" "$(rec_files "$c")" "$G"
  same_text "t07b: with upstream's copy" "$c/$G" "$up/$G"
}

# --- t08 ---------------------------------------------------------------------------------
t08_self_heal_restores_fork() {
  local d="$WORK/t08" rc; local up="$d/up" c="$d/c" log="$d/log"
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_set_line "$up/$G" 25 "gamma upstream twenty-five"
  fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 3 "alpha local three"; fx_set_line "$c/$B" 3 "beta local three"; fx_commit "$c" forks
  git -C "$c" show "HEAD:$B" > "$d/beta.head"
  # A v0.19 pass on an empty answer: forks overwritten, VERSION stamped, a v1 record, no commit.
  fx_old_updater_pass "$c" "$up" v0.20.0 "$A" "$B" "$G"
  lacks_line "t08: (setup) the old pass overwrote the fork" "$c/$A" "alpha local three"
  fx_update "$c" "$up" "$log" --yes; rc=$?
  expect_rc "t08: exit 0" 0 "$rc" "$log"
  log_has "t08: the run says an older updater overwrote files" "$log" "an older updater"
  has_line "t08: the overwritten fork is back" "$c/$A" "alpha local three"
  has_line "t08: and merged with upstream's change" "$c/$A" "alpha upstream twenty-five"
  in_list "t08: recorded as merged" "$(rec "$c" merged)" "$A"
  same_text "t08: the fork upstream did not change is HEAD's copy again" "$c/$B" "$d/beta.head"
  same "t08: ... restored once (one line, one write)" 1 "$(LC_ALL=C grep -c "restored $B " "$log")"
  same_text "t08: the bytes that replaced it are kept as .working" "$(upg "$c" "$B.working")" "$up/$B"
  in_list "t08: kept as a fork" "$(rec "$c" kept)" "$B${TAB}fork"
  same_text "t08: the unforked file is upstream's" "$c/$G" "$up/$G"
  same "t08: VERSION is stamped" 0.20.0 "$(ver_of "$c")"
}

# --- t09 ---------------------------------------------------------------------------------
t09_removed_list() {
  local d="$WORK/t09" rc; local up="$d/up" c="$d/c" log="$d/log" E=.sumela/skills/epsilon/SKILL.md
  fx_upstream "$up"; mkdir -p "$up/.sumela/skills/epsilon"; fx_lines epsilon 30 > "$up/$E"; fx_release "$up" 0.19.0
  rm -rf "$up/.sumela/skills/beta" "$up/.sumela/skills/gamma" "$up/.sumela/skills/epsilon"
  mkdir -p "$up/scripts/lib"
  {
    echo "# retired CORE paths"
    printf '0.20.0\t%s\t-\n' "$G"
    printf '0.20.0\t%s\t-\r\n' "$B"          # a CRLF row reads the same
    printf '0.19.0\t%s\t-\n' "$E"            # retired by the installed version itself: not this upgrade's
  } > "$up/scripts/lib/sumela-removed-files.list"
  fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$B" 3 "beta local three"; fx_commit "$c" "fork beta"
  cp "$c/$B" "$d/beta.before"
  fx_update "$c" "$up" "$log" --yes; rc=$?
  expect_rc "t09: exit 0 (both rows settle without a decision)" 0 "$rc" "$log"
  absent "t09: the unmodified retired file is removed" "$c/$G"
  absent "t09: and its emptied directory" "$c/.sumela/skills/gamma"
  in_list "t09: recorded in removed" "$(rec "$c" removed)" "$G"
  same_bytes "t09: the modified retired file is kept" "$d/beta.before" "$c/$B"
  in_list "t09: recorded as kept: removed-upstream" "$(rec "$c" kept)" "$B${TAB}removed-upstream"
  exists "t09: a row outside (installed, new] is ignored" "$c/$E"
  same "t09: VERSION is stamped" 0.20.0 "$(ver_of "$c")"
}

# --- t10 ---------------------------------------------------------------------------------
t10_binary_not_merged() {
  local d="$WORK/t10" rc; local up="$d/up" c="$d/c" log="$d/log" X=.sumela/skills/alpha/asset.bin
  fx_upstream "$up"; printf 'BIN\000one\n' > "$up/$X"; fx_release "$up" 0.19.0
  printf 'BIN\000two\n' > "$up/$X"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  printf 'BIN\000mine\n' > "$c/$X"; fx_commit "$c" "local binary"
  cp "$c/$X" "$d/bin.before"
  fx_update "$c" "$up" "$log" --yes; rc=$?
  expect_rc "t10: a binary fork waits for a decision (exit 3)" 3 "$rc" "$log"
  log_has "t10: it is review, as a binary file" "$log" "review       $X  (binary file)"
  same_bytes "t10: LOCAL is unchanged" "$d/bin.before" "$c/$X"
  same_bytes "t10: upstream's copy is offered as .theirs" "$up/$X" "$(upg "$c" "$X.theirs")"
  absent "t10: no .merge is made" "$(upg "$c" "$X.merge")"
}

# --- t11 ---------------------------------------------------------------------------------
t11_monorepo_subdir_install() {
  local d="$WORK/t11" rc; local up="$d/up" c="$d/c" log="$d/log" i
  i="$c/apps/web"
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_set_line "$up/$G" 25 "gamma upstream twenty-five"
  fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0 apps/web
  fx_set_line "$i/$A" 3 "alpha local three"; fx_set_line "$i/$B" 3 "beta local three"; fx_commit "$c" forks
  git -C "$c" show "HEAD:apps/web/$B" > "$d/beta.head"
  fx_old_updater_pass "$i" "$up" v0.20.0 "$A" "$B" "$G"
  fx_update "$i" "$up" "$log" --yes; rc=$?
  expect_rc "t11: exit 0" 0 "$rc" "$log"
  has_line "t11: the fork is restored from HEAD:apps/web/" "$i/$A" "alpha local three"
  has_line "t11: and merged" "$i/$A" "alpha upstream twenty-five"
  same_text "t11: the other fork is HEAD's copy again" "$i/$B" "$d/beta.head"
  same_text "t11: the unforked file is upstream's" "$i/$G" "$up/$G"
  same "t11: VERSION is stamped" 0.20.0 "$(ver_of "$i")"
  same "t11: nothing outside the install changed" "" "$(git -C "$c" status --porcelain | LC_ALL=C grep -v '^.. apps/web/' || true)"
}

# --- t12 / t13 (pty) ---------------------------------------------------------------------
conflict_fixture() {  # <dir>: an upstream and a consumer with one conflicting fork of alpha
  base_upstream "$1/up"
  fx_set_line "$1/up/$A" 10 "alpha upstream ten"; fx_release "$1/up" 0.20.0
  fx_consumer "$1/c" "$1/up" v0.19.0
  fx_set_line "$1/c/$A" 10 "alpha local ten"; fx_commit "$1/c" "fork alpha"
  cp "$1/c/$A" "$1/alpha.before"
}
t12_interactive_skip_all_does_not_stamp() {
  local d="$WORK/t12" rc
  pty_available || { skip "t12: needs python3 and a Unix pty"; return 0; }
  conflict_fixture "$d"
  fx_env python3 -I "$PTY" --cwd "$d/c" --log "$d/log" --expect 'need your decision' --send s \
    -- "${BASH:-bash}" "$UPDATER" --source "$d/up"; rc=$?
  expect_rc "t12: [s]kip all leaves a partial upgrade (exit 3)" 3 "$rc" "$d/log"
  same "t12: VERSION is not stamped" 0.19.0 "$(ver_of "$d/c")"
  same "t12: the record says partial" true "$(rec "$d/c" partial_upgrade)"
  same_bytes "t12: the fork is unchanged" "$d/alpha.before" "$d/c/$A"
  log_has "t12: the run lists what waits" "$d/log" "Partial upgrade: 1 file(s)"
}
t13_interactive_keep_is_deliberate() {
  local d="$WORK/t13" rc
  pty_available || { skip "t13: needs python3 and a Unix pty"; return 0; }
  conflict_fixture "$d"
  fx_env python3 -I "$PTY" --cwd "$d/c" --log "$d/log" --expect 'need your decision' --send r \
    --expect '\[k\]eep / \[m\]erged' --send k -- "${BASH:-bash}" "$UPDATER" --source "$d/up"; rc=$?
  expect_rc "t13: exit 0" 0 "$rc" "$d/log"
  same "t13: VERSION is stamped: keeping the fork was a decision" 0.20.0 "$(ver_of "$d/c")"
  in_list "t13: kept as conflict:local" "$(rec "$d/c" kept)" "$A${TAB}conflict:local"
  same "t13: the record is complete" false "$(rec "$d/c" partial_upgrade)"
  same_bytes "t13: the fork is unchanged" "$d/alpha.before" "$d/c/$A"
}

# --- t14 ---------------------------------------------------------------------------------
t14_ambiguous_tag_files() {
  local d="$WORK/t14" rc bump; local up="$d/up" c="$d/c" log="$d/log" n
  local E1=.sumela/skills/eps/e1.md E2=.sumela/skills/eps/e2.md E3=.sumela/skills/eps/e3.md
  fx_upstream "$up"; mkdir -p "$up/.sumela/skills/eps"
  for n in 1 2 3; do fx_lines "e$n" 30 > "$up/.sumela/skills/eps/e$n.md"; done
  fx_release "$up" 0.19.0 --no-tag; bump="$(git -C "$up" rev-parse HEAD)"   # the VERSION bump
  for n in 1 2 3; do fx_set_line "$up/.sumela/skills/eps/e$n.md" 10 "e$n tag ten"; done
  fx_commit "$up" "a fix after the bump"; git -C "$up" tag v0.19.0              # the tag, one commit later
  for n in 1 2 3; do fx_set_line "$up/.sumela/skills/eps/e$n.md" 25 "e$n upstream twenty-five"; done
  fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  git -C "$up" show "$bump:$E1" > "$c/$E1"                                     # installed at the bump
  git -C "$up" show "$bump:$E3" > "$c/$E3"; fx_set_line "$c/$E3" 3 "e3 local three"   # the bump's copy, forked
  fx_set_line "$c/$B" 3 "beta local three"                                     # an ordinary fork
  fx_commit "$c" "installed between the bump and the tag"
  cp "$c/$E3" "$d/e3.before"
  fx_update "$c" "$up" "$log" --yes; rc=$?
  expect_rc "t14: the ambiguous fork waits (exit 3)" 3 "$rc" "$log"
  same_text "t14: LOCAL = the bump's copy applies" "$c/$E1" "$up/$E1"
  same_text "t14: LOCAL = the tag's copy applies" "$c/$E2" "$up/$E2"
  log_has "t14: LOCAL = neither is review" "$log" "review       $E3  (the v0.19.0 tag sits after its version bump"
  same_bytes "t14: and untouched" "$d/e3.before" "$c/$E3"
  in_list "t14: a file that did not change between bump and tag is classified as usual" "$(rec "$c" kept)" "$B${TAB}fork"
}

# --- t15 ---------------------------------------------------------------------------------
core_list() {  # <update.sh> -> "CORE_FILES:<path>" and "CORE_DIRS:<path>" lines
  LC_ALL=C awk '{ sub(/\r$/, "") } /^CORE_(FILES|DIRS)=\(/ { a = substr($0, 1, index($0, "=") - 1); next }
    a != "" && /^\)/ { a = ""; next }
    a != "" { l = $0; sub(/^[ \t]+/, "", l); if (l ~ /^"/) { sub(/^"/, "", l); sub(/".*$/, "", l); print a ":" l } }' "$1"
}
t15_core_files_list_unchanged() {
  local want got
  want="$(printf 'CORE_FILES:%s\n' .sumela/sumela-prompt.md .sumela/rules/engineering_philosophy.md \
    .sumela/rules/identity_and_behavior.md .sumela/rules/architecture_patterns.md .sumela/rules/audit_and_output.md \
    .sumela/rules/security_protocol.md .sumela/rules/git_workflow_mandatory_review_protocol.md \
    .sumela/rules/self_improvement_protocol.md .sumela/rules/operational_excellence_maintenance.md.template \
    .sumela/RULE_REGISTRY.md.template
    printf 'CORE_DIRS:%s\n' .sumela/skills .sumela/git-hooks .sumela/memory-plugins .sumela/rules/templates \
    docs/second-brain/template scripts)"
  got="$(core_list "$UPDATER")"
  same "t15: CORE_FILES and CORE_DIRS are the v0.19 lists" "$want" "$got"
  if git -C "$REPO_ROOT" cat-file -e v0.19.0:scripts/update.sh 2>/dev/null; then
    git -C "$REPO_ROOT" show v0.19.0:scripts/update.sh > "$WORK/update-0.19.sh"
    same "t15: ... and match the v0.19.0 tag's updater" "$(core_list "$WORK/update-0.19.sh")" "$got"
  else
    skip "t15: the v0.19.0 tag is not in this clone"
  fi
}

# --- t16 ---------------------------------------------------------------------------------
t16_base_from_record_commit_preferred() {
  local d="$WORK/t16" rc side; local up="$d/up" c="$d/c" c2="$d/c2" log="$d/log" log2="$d/log2"
  base_upstream "$up"
  git -C "$up" checkout -q -b maint
  fx_set_line "$up/$A" 10 "alpha maint ten"; fx_commit "$up" "a maintenance build of 0.19.0"
  side="$(git -C "$up" rev-parse HEAD)"
  git -C "$up" checkout -q main
  fx_set_line "$up/$A" 10 "alpha upstream ten"; fx_release "$up" 0.20.0
  # Installed from the maintenance commit, which the v2 record names.
  fx_consumer "$c" "$up" "$side"
  fx_record_v2 "$c" 0.19.0 "$side" "$A"
  fx_update "$c" "$up" "$log" --yes; rc=$?
  expect_rc "t16: exit 0" 0 "$rc" "$log"
  log_has "t16: the base is the recorded commit" "$log" "Base:     the recorded commit ${side:0:12}"
  has_line "t16: LOCAL = that base, so upstream's copy applies" "$c/$A" "alpha upstream ten"
  in_list "t16: vouched for in files" "$(rec_files "$c")" "$A"
  # The same install without the record falls back to the tag, where the file is a conflict.
  fx_consumer "$c2" "$up" "$side"
  fx_update "$c2" "$up" "$log2" --yes; rc=$?
  expect_rc "t16: without the record the tag is the base: a conflict (exit 3)" 3 "$rc" "$log2"
  has_line "t16: and the file is kept" "$c2/$A" "alpha maint ten"
}

# --- t16b --------------------------------------------------------------------------------
# release_updater <upstream> <label>: the release ships a working updater (this one, marked with
# <label>, so each release's copy differs) and the library it sources.
release_updater() {
  # The framework pins its scripts to LF, so the updater it ships runs from a CRLF checkout too.
  printf '*.sh text eol=lf\n' > "$1/.gitattributes"
  mkdir -p "$1/scripts/lib"; cp "$REPO_ROOT/scripts/lib/sumela-provenance.sh" "$1/scripts/lib/"
  { cat "$UPDATER"; echo "# release build: $2"; } > "$1/scripts/update.sh"; chmod 755 "$1/scripts/update.sh"
}
t16b_updater_change_defers_stamp_until_rerun() {
  local d="$WORK/t16b" rc; local up="$d/up" c="$d/c" log="$d/log" log2="$d/log2" U=scripts/update.sh
  fx_upstream "$up"; fx_updater_stub "$up/$U" 0.19; fx_release "$up" 0.19.0
  release_updater "$up" 0.20.0
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_set_line "$up/$G" 25 "gamma upstream twenty-five"
  fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 3 "alpha local three"; fx_set_line "$c/$B" 3 "beta local three"; fx_commit "$c" forks
  fx_update "$c" "$up" "$log" --yes; rc=$?
  expect_rc "t16b: the first pass exits 6 (re-run pending)" 6 "$rc" "$log"
  same_text "t16b: the new updater is installed" "$c/$U" "$up/$U"
  has_line "t16b: the outgoing one is kept as .bak, under .sumela/.upgrade/" "$(upg "$c" "$U.bak")" 'echo "updater stub 0.19"'
  absent "t16b: ... never beside the updater, where only a gitignore line would keep it out of a commit" "$c/$U.bak"
  same "t16b: VERSION waits for the re-run" 0.19.0 "$(ver_of "$c")"
  same "t16b: the record says a re-run is pending" "true 0.19.0" "$(rec "$c" pending_rerun) $(rec "$c" version)"
  log_has "t16b: the run names the new updater, by absolute path" "$log" "bash $(npath "$c")/scripts/update.sh --source $(npath "$up")"
  # An older updater's pass never clears the deferral; the new updater's does. It must keep
  # merging too: the pending record lists files that already hold v0.20.0's bytes.
  fx_update "$c" "$up" "$d/log1b" --yes; rc=$?
  expect_rc "t16b: an older updater's pass still defers (exit 6)" 6 "$rc" "$d/log1b"
  same "t16b: ... and leaves VERSION" 0.19.0 "$(ver_of "$c")"
  (cd "$c" && fx_env "${BASH:-bash}" "$c/$U" --source "$up" --yes) < /dev/null > "$log2" 2>&1; rc=$?
  expect_rc "t16b: the new updater's re-run exits 0" 0 "$rc" "$log2"
  log_lacks "t16b: the pending record never disables merging" "$log2" "merging disabled"
  same "t16b: the re-run stamps VERSION" 0.20.0 "$(ver_of "$c")"
  same "t16b: the record is complete" "false false" "$(rec "$c" pending_rerun) $(rec "$c" partial_upgrade)"
  has_line "t16b: the merged fork keeps its local line" "$c/$A" "alpha local three"
  has_line "t16b: ... and upstream's" "$c/$A" "alpha upstream twenty-five"
  in_list "t16b: it is still recorded as merged" "$(rec "$c" merged)" "$A"
  in_list "t16b: the other fork is kept" "$(rec "$c" kept)" "$B${TAB}fork"
  in_list "t16b: the first pass's updater is still vouched for" "$(rec_files "$c")" "$U"
  in_list "t16b: and its other file" "$(rec_files "$c")" "$G"
}

# --- t16g --------------------------------------------------------------------------------
t16g_patched_updater_converges() {
  local d="$WORK/t16g" rc1 rc2; local up="$d/up" c="$d/c" U=scripts/update.sh
  fx_upstream "$up"; mkdir -p "$up/scripts/lib"; cp "$REPO_ROOT/scripts/lib/sumela-provenance.sh" "$up/scripts/lib/"
  printf '*.sh text eol=lf\n' > "$up/.gitattributes"                            # as the framework ships its scripts
  LC_ALL=C awk 'NR == 4 { print "# an earlier release'"'"'s wording of this line"; next } { print }' "$UPDATER" > "$up/$U"
  chmod 755 "$up/$U"; fx_release "$up" 0.19.0
  cp "$UPDATER" "$up/$U"; fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  echo "# consumer patch: a note for our CI wrapper" >> "$c/$U"                   # far from line 4: a clean merge
  fx_set_line "$c/$B" 3 "beta local three"; fx_commit "$c" "patched updater, a fork"
  (cd "$c" && fx_env "${BASH:-bash}" "$c/$U" --source "$up" --yes) < /dev/null > "$d/log1" 2>&1; rc1=$?
  (cd "$c" && fx_env "${BASH:-bash}" "$c/$U" --source "$up" --yes) < /dev/null > "$d/log2" 2>&1; rc2=$?
  expect_rc "t16g: pass 1 installs the merged updater and defers (exit 6)" 6 "$rc1" "$d/log1"
  expect_rc "t16g: pass 2, by that updater, finishes (exit 0)" 0 "$rc2" "$d/log2"
  same "t16g: VERSION is stamped" 0.20.0 "$(ver_of "$c")"
  has_line "t16g: the consumer's patch survives" "$c/$U" "# consumer patch: a note for our CI wrapper"
  same "t16g: upstream's change arrived" "$(sed -n 4p "$UPDATER")" "$(sed -n 4p "$c/$U")"
}

# --- t16h --------------------------------------------------------------------------------
t16h_partial_pass_names_the_new_updater() {
  local d="$WORK/t16h" rc; local up="$d/up" c="$d/c" U=scripts/update.sh
  fx_upstream "$up"; release_updater "$up" 0.19.0; fx_release "$up" 0.19.0
  release_updater "$up" 0.20.0; fx_set_line "$up/$A" 10 "alpha upstream ten"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 10 "alpha local ten"; fx_commit "$c" fork
  fx_update "$c" "$up" "$d/log1" --yes; rc=$?                                   # this repository's updater: an older one
  expect_rc "t16h: pass 1 is partial (exit 3)" 3 "$rc" "$d/log1"
  log_has "t16h: the hint names the updater this pass installed" "$d/log1" "bash $(npath "$c")/scripts/update.sh --source $(npath "$up")   (the new updater this run installed)"
  same "t16h: the record defers to it" "true true" "$(rec "$c" partial_upgrade) $(rec "$c" pending_rerun)"
  if pty_available; then
    fx_env python3 -I "$PTY" --cwd "$c" --log "$d/log2" --expect 'need your decision' --send r \
      --expect '\[k\]eep / \[m\]erged' --send k -- "${BASH:-bash}" "$UPDATER" --source "$up"; rc=$?
    expect_rc "t16h: deciding with the older updater still defers (exit 6)" 6 "$rc" "$d/log2"
    same "t16h: ... and leaves VERSION" 0.19.0 "$(ver_of "$c")"
    # The [k]eep answered to the older updater is a decision: it stands, and nothing is asked again.
    fx_env python3 -I "$PTY" --cwd "$c" --log "$d/log3" -- "${BASH:-bash}" "$c/$U" --source "$up"; rc=$?
    expect_rc "t16h: the new updater finishes (exit 0)" 0 "$rc" "$d/log3"
    log_lacks "t16h: ... asking nothing again" "$d/log3" "need your decision"
    log_has "t16h: ... the earlier answer stands" "$d/log3" "kept    $A (your decision)"
    same "t16h: VERSION is stamped" 0.20.0 "$(ver_of "$c")"
    same "t16h: the deferral is cleared" false "$(rec "$c" pending_rerun)"
  else
    skip "t16h: the deciding passes need python3 and a Unix pty"
  fi
}

# --- t16c --------------------------------------------------------------------------------
t16c_release_updater_finishes_in_one_pass() {
  local d="$WORK/t16c" rc; local up="$d/up" c="$d/c" log="$d/log" U=scripts/update.sh
  fx_upstream "$up"; fx_updater_stub "$up/$U" 0.19; fx_release "$up" 0.19.0
  # The release ships THIS updater and its library: running it from the release is running THEIRS.
  mkdir -p "$up/scripts/lib"; cp "$UPDATER" "$up/$U"; cp "$REPO_ROOT/scripts/lib/sumela-provenance.sh" "$up/scripts/lib/"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  (cd "$c" && fx_env "${BASH:-bash}" "$up/$U" --source "$up" --yes) < /dev/null > "$log" 2>&1; rc=$?
  expect_rc "t16c: the release's own updater stamps in one pass (exit 0)" 0 "$rc" "$log"
  same "t16c: VERSION is stamped" 0.20.0 "$(ver_of "$c")"
  same_text "t16c: the new updater is installed" "$c/$U" "$up/$U"
  log_lacks "t16c: no re-run is asked for" "$log" "RE-RUN NOW"
  log_lacks "t16c: no claim that an older updater ran" "$log" "This run used"
}

# --- t16d --------------------------------------------------------------------------------
t16d_updater_floor_never_installs_an_old_updater() {
  local d="$WORK/t16d" rc; local up="$d/up" c="$d/c" log="$d/log" U=scripts/update.sh
  fx_upstream "$up"; fx_updater_stub "$up/$U" 0.19; fx_release "$up" 0.19.0
  fx_updater_stub "$up/$U" "0.20 without the v0.20.0 marker"; fx_set_line "$up/$A" 25 "alpha upstream twenty-five"
  fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  cp "$c/$U" "$d/updater.before"
  fx_update "$c" "$up" "$log" --yes; rc=$?
  expect_rc "t16d: exit 0 (the floor is settled, not a question)" 0 "$rc" "$log"
  same_bytes "t16d: the release's pre-0.20 updater is not installed" "$d/updater.before" "$c/$U"
  in_list "t16d: kept as updater-floor" "$(rec "$c" kept)" "$U${TAB}updater-floor"
  not_in_list "t16d: never vouched for" "$(rec_files "$c")" "$U"
  log_has "t16d: the run says why" "$log" "an updater that old is never installed"
}

# --- t16e --------------------------------------------------------------------------------
t16e_older_source_is_refused() {
  local d="$WORK/t16e" rc; local up="$d/up" c="$d/c" old="$d/stale" log="$d/log"
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.20.0
  fx_record_v2 "$c" 0.20.0 "$(git -C "$up" rev-parse v0.20.0)" "$A"
  cp "$c/.sumela/.last-update.json" "$d/record.before"
  git clone -q "$up" "$old" && git -C "$old" checkout -q v0.19.0      # a framework checkout nobody pulled
  fx_update "$c" "$old" "$log" --yes; rc=$?
  expect_rc "t16e: an older source is refused (exit 1)" 1 "$rc" "$log"
  log_has "t16e: the run says why" "$log" "refusing to downgrade"
  same "t16e: VERSION is unchanged" 0.20.0 "$(ver_of "$c")"
  has_line "t16e: the file keeps v0.20.0's line" "$c/$A" "alpha upstream twenty-five"
  same_bytes "t16e: the record is unchanged" "$d/record.before" "$c/.sumela/.last-update.json"
  same "t16e: nothing else changed" "" "$(git -C "$c" status --porcelain)"
}

# --- t16f --------------------------------------------------------------------------------
t16f_force_rerun_of_an_uncommitted_upgrade() {
  local d="$WORK/t16f" rc; local up="$d/up" c="$d/c" log="$d/log" log2="$d/log2"
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_set_line "$up/$B" 25 "beta upstream twenty-five"
  fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$B" 3 "beta local three"; fx_set_line "$c/$G" 3 "gamma local three"; fx_commit "$c" forks
  fx_update "$c" "$up" "$log" --yes; rc=$?
  expect_rc "t16f: the upgrade completes (not committed)" 0 "$rc" "$log"
  cp "$c/$B" "$d/beta.merged"; cp "$c/$G" "$d/gamma.before"
  fx_update "$c" "$up" "$log2" --yes --force; rc=$?
  expect_rc "t16f: the forced re-check exits 0" 0 "$rc" "$log2"
  log_lacks "t16f: the v2 record vouches for the working tree: no self-heal" "$log2" "older updater"
  same_bytes "t16f: the merged fork is untouched" "$d/beta.merged" "$c/$B"
  same_bytes "t16f: the kept fork is untouched" "$d/gamma.before" "$c/$G"
  in_list "t16f: the upgrade's vendored file is still vouched for" "$(rec_files "$c")" "$A"
  same "t16f: VERSION stays" 0.20.0 "$(ver_of "$c")"
}

# --- t27 ---------------------------------------------------------------------------------
t27_merged_hook_keeps_mode() {
  local d="$WORK/t27" rc; local up="$d/up" c="$d/c" log="$d/log" H=.sumela/git-hooks/pre-commit
  base_upstream "$up"
  fx_set_line "$up/$H" 27 "# hook upstream change"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$H" 4 "# hook local secret scan"; chmod 755 "$c/$H"
  # Git for Windows takes no executable bit from a file (core.fileMode=false): the index gets it
  # here, as a checkout of a hook committed on Linux or macOS has it.
  git -C "$c" update-index --chmod=+x -- "$H"; fx_commit "$c" "fork the hook"
  same "t27: (setup) the hook is tracked as 100755" 100755 "$(git -C "$c" ls-files -s -- "$H" | cut -d' ' -f1)"
  # A file already identical to the release's, which lost its executable bit in the checkout.
  is_windows || chmod 644 "$c/scripts/tool.sh"
  fx_update "$c" "$up" "$log" --yes; rc=$?
  expect_rc "t27: exit 0" 0 "$rc" "$log"
  in_list "t27: the hook is merged" "$(rec "$c" merged)" "$H"
  has_line "t27: its local line survives" "$c/$H" "# hook local secret scan"
  if [ -x "$c/$H" ]; then ok "t27: the merged hook is executable"; else bad "t27: the merged hook is executable"; fi
  same "t27: git diff --summary shows no mode change" "" "$(git -C "$c" diff --summary -- "$H" | LC_ALL=C grep 'mode' || true)"
  if is_windows; then
    skip "t27: an unchanged file regains its executable bit (git does not track the bit on Windows)"
  else
    if [ -x "$c/scripts/tool.sh" ]; then ok "t27: an unchanged file regains the release's executable bit"
    else bad "t27: an unchanged file regains the release's executable bit"; fi
    same "t27: ... so git sees no change to it" "" "$(git -C "$c" status --porcelain -- scripts/tool.sh)"
    in_list "t27: ... and it is vouched for" "$(rec_files "$c")" scripts/tool.sh
  fi
}

# --- t28 ---------------------------------------------------------------------------------
t28_dirty_source_refused() {
  local d="$WORK/t28" rc; local up="$d/up" c="$d/c" log="$d/log" log2="$d/log2" X=.sumela/skills/alpha/__cache__.bin
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_release "$up" 0.20.0
  echo "untracked bytecode" > "$up/$X"
  fx_consumer "$c" "$up" v0.19.0
  fx_update "$c" "$up" "$log" --yes; rc=$?
  expect_rc "t28: a dirty source is refused (exit 1)" 1 "$rc" "$log"
  log_has "t28: the run says why" "$log" "uncommitted or untracked changes under the CORE paths"
  log_has "t28: and names the file" "$log" "$X"
  same "t28: nothing is written" "0.19.0 " "$(ver_of "$c") $(git -C "$c" status --porcelain --ignored)"
  fx_update "$c" "$up" "$log2" --yes --allow-dirty-source; rc=$?
  expect_rc "t28: --allow-dirty-source proceeds" 0 "$rc" "$log2"
  absent "t28: the untracked file is never installed" "$c/$X"
  same_text "t28: the tag's files are" "$c/$A" "$up/$A"
  not_in_list "t28: nor recorded" "$(rec_files "$c")" "$X"
}

# --- t29 ---------------------------------------------------------------------------------
t29_merge_pin_violation_becomes_conflict() {
  local d="$WORK/t29" rc; local up="$d/up" c="$d/c" log="$d/log" m
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"
  mkdir -p "$up/scripts/lib/sumela-merge-pins"
  printf '# path: %s\n# since: 0.20.0\nrequire\talpha line 5\nforbid\tskip the review\n' "$A" > "$up/scripts/lib/sumela-merge-pins/alpha.pins"
  fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_del_line "$c/$A" 5; fx_commit "$c" "a fork that drops a pinned line"
  cp "$c/$A" "$d/alpha.before"
  fx_update "$c" "$up" "$log" --yes; rc=$?
  expect_rc "t29: the merge breaks a pin, so it waits (exit 3)" 3 "$rc" "$log"
  log_has "t29: the row names the pin" "$log" "conflict     $A  (pin: missing alpha line 5)"
  same_bytes "t29: LOCAL is unchanged" "$d/alpha.before" "$c/$A"
  m="$(upg "$c" "$A.merge")"
  lacks_line "t29: .merge holds the clean merge, which lacks the pinned line" "$m" "alpha line 5"
  has_line "t29: ... and upstream's change" "$m" "alpha upstream twenty-five"
  has_line "t29: .pin says why" "$(upg "$c" "$A.pin")" "pin: missing alpha line 5"
}

# --- t30 ---------------------------------------------------------------------------------
t30_removed_fork_with_successor_is_carry() {
  local d="$WORK/t30" rc; local up="$d/up" c="$d/c" log="$d/log"
  base_upstream "$up"
  rm -rf "$up/.sumela/skills/beta" "$up/.sumela/skills/gamma"; mkdir -p "$up/scripts/lib"
  printf '0.20.0\t%s\t%s\n0.20.0\t%s\t%s\n' "$G" "$A" "$B" "$A" > "$up/scripts/lib/sumela-removed-files.list"
  fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$G" 3 "gamma local three"; fx_commit "$c" "fork gamma"
  cp "$c/$G" "$d/gamma.before"
  fx_update "$c" "$up" "$log" --yes; rc=$?
  expect_rc "t30: the carry row waits for a decision (exit 3)" 3 "$rc" "$log"
  log_has "t30: the forked retired file is a carry row naming its successor" "$log" "carry        $G  ($A)"
  same_bytes "t30: the fork is kept until you decide" "$d/gamma.before" "$c/$G"
  has_line "t30: .carry holds its local hunk" "$(upg "$c" "$G.carry")" "+gamma local three"
  absent "t30: the unmodified retired file is removed (nothing to carry)" "$c/$B"
}

# --- t31 ---------------------------------------------------------------------------------
t31_schema_three_way_keeps_local_edit() {
  local d="$WORK/t31" rc; local up="$d/up" c="$d/c" log="$d/log"
  local S=docs/second-brain/wiki/_SCHEMA.md T=docs/second-brain/template/wiki/_SCHEMA.md
  base_upstream "$up"
  fx_set_line "$up/$T" 25 "schema upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  mkdir -p "$c/docs/second-brain/wiki"; cp "$c/$T" "$c/$S"; fx_set_line "$c/$S" 3 "schema local three"
  fx_commit "$c" "the live schema, with a project note"
  fx_update "$c" "$up" "$log" --yes; rc=$?
  expect_rc "t31: exit 0" 0 "$rc" "$log"
  has_line "t31: the live schema keeps the local edit" "$c/$S" "schema local three"
  has_line "t31: and takes the template's change" "$c/$S" "schema upstream twenty-five"
  in_list "t31: recorded as merged" "$(rec "$c" merged)" "$S"
  in_list "t31: the template itself is applied" "$(rec_files "$c")" "$T"
}

# --- t32 ---------------------------------------------------------------------------------
t32_rc_tag_never_discovered() {
  local d="$WORK/t32" rc; local up="$d/up" c="$d/c" log="$d/log" shim="$d/bin" real
  if is_windows; then skip "t32: a file:// URL to an MSYS path (the tag filter is platform-independent)"; return 0; fi
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_release "$up" 0.20.0
  fx_set_line "$up/$A" 26 "alpha candidate twenty-six"; fx_release "$up" 0.21.0 --no-tag
  git -C "$up" tag v0.21.0-rc.1
  fx_consumer "$c" "$up" v0.19.0
  # The updater allows https, ssh and git transports only; this fixture serves file://.
  real="$(command -v git)"; mkdir -p "$shim"
  printf '#!/bin/sh\nunset GIT_ALLOW_PROTOCOL\nexec "%s" "$@"\n' "$real" > "$shim/git"; chmod 755 "$shim/git"
  (cd "$c" && PATH="$shim:$PATH" fx_env "${BASH:-bash}" "$UPDATER" --repo "file://$up" --yes) < /dev/null > "$log" 2>&1; rc=$?
  expect_rc "t32: exit 0" 0 "$rc" "$log"
  log_has "t32: the clone is the newest release, v0.20.0" "$log" "Cloning file://$up at v0.20.0"
  same "t32: VERSION is the release's, not the candidate's" 0.20.0 "$(ver_of "$c")"
  lacks_line "t32: no candidate content" "$c/$A" "alpha candidate twenty-six"
  has_line "t32: the release's content, applied over a base fetched into the shallow clone" "$c/$A" "alpha upstream twenty-five"
}

# --- t02b --------------------------------------------------------------------------------
t02b_deleted_file_is_readd_and_yes_never_readds() {
  local d="$WORK/t02b" rc; local up="$d/up" c="$d/c" log="$d/log"
  base_upstream "$up"
  fx_set_line "$up/$B" 25 "beta upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  git -C "$c" rm -q "$B"; fx_commit "$c" "we do not use beta"
  fx_update "$c" "$up" "$log" --yes; rc=$?
  expect_rc "t02b: exit 0 (a declined re-add is settled)" 0 "$rc" "$log"
  log_has "t02b: the deleted file is a readd row, not an add" "$log" "readd        $B"
  absent "t02b: --yes never re-adds it" "$c/$B"
  in_list "t02b: recorded as kept: declined" "$(rec "$c" kept)" "$B${TAB}declined"
  same "t02b: VERSION is stamped" 0.20.0 "$(ver_of "$c")"
  # Without a terminal and without --yes nobody consents either.
  local c2="$d/c2" c3="$d/c3"
  fx_consumer "$c2" "$up" v0.19.0; git -C "$c2" rm -q "$B"; fx_commit "$c2" "we do not use beta"
  fx_update "$c2" "$up" "$d/log2"; rc=$?
  rc_in "t02b: no terminal: exit 0 (from R1-05 on, 2)" "$rc" "$d/log2" 0 2
  absent "t02b: no terminal: the deleted file stays deleted" "$c2/$B"
  if pty_available; then
    fx_consumer "$c3" "$up" v0.19.0; git -C "$c3" rm -q "$B"; fx_commit "$c3" "we do not use beta"
    fx_env python3 -I "$PTY" --cwd "$c3" --log "$d/log3" --expect 'Re-add it\? \[y/N\]: ' --send y \
      -- "${BASH:-bash}" "$UPDATER" --source "$up"; rc=$?
    expect_rc "t02b: your yes in a terminal re-adds it (exit 0)" 0 "$rc" "$d/log3"
    same_text "t02b: ... with upstream's copy" "$c3/$B" "$up/$B"
    in_list "t02b: ... vouched for" "$(rec_files "$c3")" "$B"
  else
    skip "t02b: the interactive yes needs python3 and a Unix pty"
  fi
}

# --- t04b --------------------------------------------------------------------------------
t04b_rerun_after_partial_keeps_merging() {
  local d="$WORK/t04b" rc; local up="$d/up" c="$d/c"
  base_upstream "$up"
  fx_set_line "$up/$A" 10 "alpha upstream ten"; fx_set_line "$up/$B" 25 "beta upstream twenty-five"
  fx_set_line "$up/$G" 25 "gamma upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 10 "alpha local ten"; fx_set_line "$c/$B" 3 "beta local three"; fx_commit "$c" forks
  cp "$c/$A" "$d/alpha.before"
  fx_update "$c" "$up" "$d/log1" --yes; rc=$?
  expect_rc "t04b: pass 1 is partial (exit 3)" 3 "$rc" "$d/log1"
  fx_update "$c" "$up" "$d/log2" --yes; rc=$?
  expect_rc "t04b: pass 2 is still partial (the conflict waits)" 3 "$rc" "$d/log2"
  log_lacks "t04b: the partial record never disables merging" "$d/log2" "merging disabled"
  log_has "t04b: the fork that merged still merges" "$d/log2" "merge        $B"
  log_has "t04b: the conflict still waits" "$d/log2" "conflict     $A"
  if pty_available; then
    fx_env python3 -I "$PTY" --cwd "$c" --log "$d/log3" --expect 'need your decision' --send r \
      --expect '\[k\]eep / \[m\]erged' --send k -- "${BASH:-bash}" "$UPDATER" --source "$up"; rc=$?
    expect_rc "t04b: keeping the conflict completes the upgrade (exit 0)" 0 "$rc" "$d/log3"
    same "t04b: VERSION is stamped" 0.20.0 "$(ver_of "$c")"
    in_list "t04b: the decision is recorded" "$(rec "$c" kept)" "$A${TAB}conflict:local"
    in_list "t04b: the merge is recorded" "$(rec "$c" merged)" "$B"
    in_list "t04b: the first pass's applied file is still vouched for" "$(rec_files "$c")" "$G"
    same_bytes "t04b: the kept fork is unchanged" "$d/alpha.before" "$c/$A"
  else
    skip "t04b: the deciding pass needs python3 and a Unix pty"
  fi
}

# --- t04c --------------------------------------------------------------------------------
t04c_no_terminal_never_overwrites() {
  local d="$WORK/t04c" rc; local up="$d/up" c="$d/c" log="$d/log"
  base_upstream "$up"
  fx_set_line "$up/$A" 10 "alpha upstream ten"; fx_set_line "$up/$H" 11 "# hook upstream ten"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 10 "alpha local ten"; fx_set_line "$c/$H" 11 "# hook local secret scan"; fx_commit "$c" forks
  cp -p "$c/$A" "$d/alpha.before"; cp -p "$c/$H" "$d/hook.before"
  fx_update "$c" "$up" "$log"; rc=$?                                 # no --yes, stdin is /dev/null
  rc_in "t04c: nothing is decided (exit 3; from R1-05 on, 2)" "$rc" "$log" 2 3
  same_bytes "t04c: the forked file is unchanged" "$d/alpha.before" "$c/$A"
  same_bytes "t04c: the forked pre-commit is unchanged" "$d/hook.before" "$c/$H"
  if [ -x "$c/$H" ]; then ok "t04c: the pre-commit is still executable"; else bad "t04c: the pre-commit is still executable"; fi
  same "t04c: VERSION is unchanged" 0.19.0 "$(ver_of "$c")"
}

# --- t04d --------------------------------------------------------------------------------
t04d_edited_merge_survives_a_rerun() {
  local d="$WORK/t04d" rc m; local up="$d/up" c="$d/c"
  conflict_fixture "$d"; up="$d/up"; c="$d/c"
  fx_update "$c" "$up" "$d/log1" --yes; rc=$?
  expect_rc "t04d: pass 1 is partial" 3 "$rc" "$d/log1"
  m="$(upg "$c" "$A.merge")"
  cp "$up/$A" "$m"; fx_set_line "$m" 10 "alpha both ten"                      # the developer resolves it
  fx_update "$c" "$up" "$d/log2" --yes; rc=$?
  expect_rc "t04d: pass 2 is partial" 3 "$rc" "$d/log2"
  has_line "t04d: the fresh .merge has its markers again" "$m" "<<<<<<< local"
  has_line "t04d: the edited one is kept as .merge.prev" "$m.prev" "alpha both ten"
  log_has "t04d: the run says so" "$d/log2" "is now $A.merge.prev"
}

# --- t04f --------------------------------------------------------------------------------
t04f_stale_merge_never_offered() {
  local d="$WORK/t04f" rc m; local up="$d/up" c="$d/c"
  conflict_fixture "$d"
  fx_update "$c" "$up" "$d/log1" --yes; rc=$?
  expect_rc "t04f: pass 1 is partial" 3 "$rc" "$d/log1"
  m="$(upg "$c" "$A.merge")"
  # The record now names the release commit as base: the same row becomes review, not conflict.
  base_to_release() {
    sed "s/\"upstream_commit\": \"[0-9a-f]*\"/\"upstream_commit\": \"$(git -C "$up" rev-parse v0.20.0)\"/" \
      "$c/.sumela/.last-update.json" > "$d/rec" && cp "$d/rec" "$c/.sumela/.last-update.json"
  }
  base_to_release
  fx_update "$c" "$up" "$d/log2" --yes; rc=$?
  expect_rc "t04f: pass 2 is partial" 3 "$rc" "$d/log2"
  log_has "t04f: the row is review now" "$d/log2" "review       $A"
  absent "t04f: an untouched earlier .merge is no longer offered" "$m"
  absent "t04f: ... and, still holding its markers, it is not kept" "$m.prev"
  # A .merge you resolved is kept, never offered as [m]erged for a row that is not a conflict.
  fx_update "$c" "$up" "$d/log3" --yes --force; rc=$?        # back to a conflict, which writes a .merge again
  cp "$up/$A" "$m"; fx_set_line "$m" 10 "alpha resolved by hand ten"
  base_to_release
  fx_update "$c" "$up" "$d/log4" --yes; rc=$?
  absent "t04f: an edited earlier .merge is no longer offered" "$m"
  has_line "t04f: ... it is kept as .merge.prev" "$m.prev" "alpha resolved by hand ten"
}

# --- t04g --------------------------------------------------------------------------------
t04g_resolved_merge_survives_later_runs() {
  local d="$WORK/t04g" rc m; local up="$d/up" c="$d/c"
  conflict_fixture "$d"
  m="$(upg "$c" "$A.merge")"
  fx_update "$c" "$up" "$d/log1" --yes
  cp "$up/$A" "$m"; fx_set_line "$m" 10 "alpha resolved by hand ten"            # you resolve the .merge
  fx_update "$c" "$up" "$d/log2" --yes
  has_line "t04g: run 2 keeps your resolution as .merge.prev" "$m.prev" "alpha resolved by hand ten"
  fx_set_line "$c/$A" 28 "alpha unrelated local edit twenty-eight"             # the fork changes, so does the merge
  fx_update "$c" "$up" "$d/log3" --yes; rc=$?
  expect_rc "t04g: run 3 is partial" 3 "$rc" "$d/log3"
  has_line "t04g: run 3 never moves the untouched .merge over your resolution" "$m.prev" "alpha resolved by hand ten"
  absent "t04g: ... and keeps no copy of that untouched .merge" "$m.prev.2"
  has_line "t04g: run 3's .merge is fresh" "$m" "alpha unrelated local edit twenty-eight"
  cp "$c/$A" "$m"; fx_set_line "$m" 10 "alpha resolved again ten"               # a second resolution
  fx_set_line "$c/$A" 29 "alpha another local edit twenty-nine"
  fx_update "$c" "$up" "$d/log4" --yes
  has_line "t04g: run 4 keeps the first resolution" "$m.prev" "alpha resolved by hand ten"
  has_line "t04g: ... and the second under the next free name" "$m.prev.2" "alpha resolved again ten"
}

# --- t04e --------------------------------------------------------------------------------
t04e_unanswered_gitignore_prompt_adds_nothing() {
  local d="$WORK/t04e" rc; local up="$d/up" c="$d/c"
  fx_upstream "$up"; mkdir -p "$up/scripts/lib"
  # The framework pins its scripts to LF (its .gitattributes): the library the updater sources is
  # read as LF even from a CRLF checkout, as the CI's autocrlf run reads it.
  printf '*.sh text eol=lf\n' > "$up/.gitattributes"
  printf '.sumela/.upgrade/\n.sumela/local.md\n' > "$up/scripts/lib/sumela-gitignore.list"
  cat > "$up/scripts/lib/sumela-gitignore.sh" <<'EOF'
_GI_DIR="$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]:-$0}")" && pwd)"
sumela_gitignore_lines() { tr -d '\r' < "$_GI_DIR/sumela-gitignore.list" | grep -vE '^[[:space:]]*(#|$)'; }
EOF
  fx_release "$up" 0.19.0
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  cp "$c/.gitignore" "$d/gitignore.before"
  fx_update "$c" "$up" "$d/log1"; rc=$?                             # no --yes, stdin is /dev/null
  same_bytes "t04e: an unanswered prompt leaves .gitignore unchanged" "$d/gitignore.before" "$c/.gitignore"
  fx_update "$c" "$up" "$d/log2" --yes --force; rc=$?
  has_line "t04e: --yes adds the missing pattern" "$c/.gitignore" ".sumela/local.md"
}

# --- t07c --------------------------------------------------------------------------------
t07c_one_differing_vouched_file_is_a_fork() {
  local d="$WORK/t07c" rc; local up="$d/up" c="$d/c" log="$d/log"
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_set_line "$up/$G" 25 "gamma upstream twenty-five"
  fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 3 "alpha local three"; fx_commit "$c" "fork alpha"
  fx_record_v2 "$c" 0.19.0 "$(git -C "$up" rev-parse v0.19.0)" "$A" "$B" "$G" "$P"
  fx_update "$c" "$up" "$log" --yes; rc=$?
  expect_rc "t07c: exit 0" 0 "$rc" "$log"
  log_lacks "t07c: one forked file in four never disables merging" "$log" "merging disabled"
  in_list "t07c: the fork is merged" "$(rec "$c" merged)" "$A"
  in_list "t07c: the unforked file is applied" "$(rec_files "$c")" "$G"
}

# --- t08b --------------------------------------------------------------------------------
t08b_self_heal_after_a_pass_from_a_non_tag_commit() {
  local d="$WORK/t08b" rc rcc; local up="$d/up" c="$d/c" c2="$d/c2"
  base_upstream "$up"
  fx_set_line "$up/$A" 20 "alpha rc twenty"; fx_release "$up" 0.20.0 --no-tag; rcc="$(git -C "$up" rev-parse HEAD)"
  fx_set_line "$up/$A" 25 "alpha final twenty-five"; fx_commit "$up" "a fix after the candidate"; git -C "$up" tag v0.20.0
  # (a) The older updater cloned the default branch (the candidate), not the tag; its record lists the file.
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 3 "alpha local three"; fx_commit "$c" fork
  fx_old_updater_pass "$c" "$up" "$rcc" "$A"
  cp "$c/$A" "$d/alpha.candidate"
  fx_update "$c" "$up" "$d/log" --yes; rc=$?
  expect_rc "t08b: exit 0" 0 "$rc" "$d/log"
  has_line "t08b: HEAD's fork is the local side (the candidate's bytes are an upstream version)" "$c/$A" "alpha local three"
  has_line "t08b: ... merged with the tag" "$c/$A" "alpha final twenty-five"
  in_list "t08b: recorded as merged" "$(rec "$c" merged)" "$A"
  same_bytes "t08b: the replaced copy (the candidate's) is kept as .working" "$d/alpha.candidate" "$(upg "$c" "$A.working")"
  # (b) Your uncommitted change to a file that older updater's record does not list is yours.
  fx_consumer "$c2" "$up" v0.19.0
  fx_set_line "$c2/$B" 3 "beta local three"; fx_commit "$c2" fork
  fx_old_updater_pass "$c2" "$up" v0.20.0 "$A"
  fx_set_line "$c2/$B" 7 "beta edited after that pass"; cp "$c2/$B" "$d/beta.working"
  fx_update "$c2" "$up" "$d/log2" --yes; rc=$?
  expect_rc "t08b: your change needs no decision (exit 0)" 0 "$rc" "$d/log2"
  same_bytes "t08b: the working copy, with your change and HEAD's fork, is untouched" "$d/beta.working" "$c2/$B"
  in_list "t08b: kept as a fork" "$(rec "$c2" kept)" "$B${TAB}fork"
}

# --- t08g --------------------------------------------------------------------------------
t08g_self_heal_afterpass_waits_across_runs() {
  local d="$WORK/t08g" rc; local up="$d/up" c="$d/c"
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 3 "alpha local three"; fx_commit "$c" fork
  fx_old_updater_pass "$c" "$up" v0.20.0 "$A"                                  # wrote upstream's alpha
  fx_set_line "$c/$A" 15 "alpha hand edit after that pass"; cp "$c/$A" "$d/alpha.working"
  fx_update "$c" "$up" "$d/log1" --yes; rc=$?
  expect_rc "t08g: a change on top of an older updater's write waits (exit 3)" 3 "$rc" "$d/log1"
  log_has "t08g: it is a review row" "$d/log1" "review       $A  (changed after an older updater wrote it"
  same_bytes "t08g: the working copy with your edit stays" "$d/alpha.working" "$c/$A"
  has_line "t08g: HEAD's copy (the fork) is offered as .head" "$(upg "$c" "$A.head")" "alpha local three"
  same "t08g: VERSION is HEAD's again" 0.19.0 "$(ver_of "$c")"
  fx_update "$c" "$up" "$d/log2" --yes; rc=$?                                   # no longer a self-heal
  expect_rc "t08g: the next run still waits (exit 3)" 3 "$rc" "$d/log2"
  log_has "t08g: ... on the same row" "$d/log2" "review       $A"
  same_bytes "t08g: ... and never touches the working copy" "$d/alpha.working" "$c/$A"
  same "t08g: ... nor stamps" 0.19.0 "$(ver_of "$c")"
  if pty_available; then
    fx_env python3 -I "$PTY" --cwd "$c" --log "$d/log3" --expect 'need your decision' --send r \
      --expect '\[k\]eep / \[m\]erged' --send d --expect '\[k\]eep / \[m\]erged' --send k \
      -- "${BASH:-bash}" "$UPDATER" --source "$up"; rc=$?
    expect_rc "t08g: your [k]eep settles it (exit 0)" 0 "$rc" "$d/log3"
    log_has "t08g: [d]iff shows HEAD's fork against yours" "$d/log3" "--- head/$A"
    log_has "t08g: ... with the fork's line" "$d/log3" "-alpha local three"
    absent "t08g: the decided row's .head is gone" "$(upg "$c" "$A.head")"
    same "t08g: VERSION is stamped" 0.20.0 "$(ver_of "$c")"
  else
    skip "t08g: the deciding run needs python3 and a Unix pty"
  fi
}

# --- t08l --------------------------------------------------------------------------------
t08l_waiting_row_survives_a_cleaned_upgrade_dir() {
  local d="$WORK/t08l" rc; local up="$d/up" c="$d/c"
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 3 "alpha local three"; fx_commit "$c" fork
  fx_old_updater_pass "$c" "$up" v0.20.0 "$A"
  fx_set_line "$c/$A" 15 "alpha hand edit after that pass"
  fx_update "$c" "$up" "$d/log1" --yes; rc=$?
  expect_rc "t08l: pass 1 waits (exit 3)" 3 "$rc" "$d/log1"
  in_list "t08l: the record lists the row as pending" "$(rec "$c" kept)" "$A${TAB}pending"
  fx_set_line "$c/$A" 3 "alpha local three"; cp "$c/$A" "$d/alpha.resolved"     # combined by hand
  rm -rf "$c/.sumela/.upgrade"                                                 # as git clean -fdX would
  fx_update "$c" "$up" "$d/log2" --yes; rc=$?
  expect_rc "t08l: the next run still waits (exit 3)" 3 "$rc" "$d/log2"
  log_has "t08l: ... on the same row" "$d/log2" "review       $A"
  same_bytes "t08l: ... never touching the working copy" "$d/alpha.resolved" "$c/$A"
  has_line "t08l: HEAD's copy is offered again as .head" "$(upg "$c" "$A.head")" "alpha local three"
  same "t08l: VERSION waits" 0.19.0 "$(ver_of "$c")"
  if pty_available; then
    fx_env python3 -I "$PTY" --cwd "$c" --log "$d/log3" --expect 'need your decision' --send r \
      --expect '\[k\]eep / \[m\]erged' --send k -- "${BASH:-bash}" "$UPDATER" --source "$up"; rc=$?
    expect_rc "t08l: your [k]eep settles it (exit 0)" 0 "$rc" "$d/log3"
    not_in_list "t08l: the record no longer lists it as pending" "$(rec "$c" kept)" "$A${TAB}pending"
    same_bytes "t08l: your combination is what is kept" "$d/alpha.resolved" "$c/$A"
  else
    skip "t08l: the deciding run needs python3 and a Unix pty"
  fi
}

# --- t08m --------------------------------------------------------------------------------
t08m_older_upstream_version_is_your_revert() {
  local d="$WORK/t08m" rc; local up="$d/up" c="$d/c"
  fx_upstream "$up"; fx_set_line "$up/$A" 5 "alpha v0.17 five"; fx_release "$up" 0.17.0
  git -C "$up" show "HEAD:$A" > "$d/alpha.v017"
  fx_set_line "$up/$A" 5 "alpha line 5"; fx_release "$up" 0.19.0
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_set_line "$up/$G" 25 "gamma upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 3 "alpha local three"; fx_commit "$c" fork
  fx_old_updater_pass "$c" "$up" v0.20.0 "$G"                                  # it did not touch alpha
  cp "$d/alpha.v017" "$c/$A"                                                    # you revert alpha to v0.17's copy
  fx_update "$c" "$up" "$d/log" --yes; rc=$?
  expect_rc "t08m: exit 0" 0 "$rc" "$d/log"
  has_line "t08m: a version older than the base is your revert, kept" "$c/$A" "alpha v0.17 five"
  has_line "t08m: ... and merged with upstream's change" "$c/$A" "alpha upstream twenty-five"
  in_list "t08m: recorded as merged" "$(rec "$c" merged)" "$A"
}

# --- t08k --------------------------------------------------------------------------------
t08k_untracked_upstream_copy_is_never_removed() {
  local d="$WORK/t08k" rc; local up="$d/up" c="$d/c"
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_set_line "$up/$B" 25 "beta upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  # beta was never committed: it sits in the working tree, untracked and not ignored.
  git -C "$c" rm -q --cached -- "$B"; git -C "$c" commit -q --amend -m "install, without beta"
  fx_set_line "$c/$A" 3 "alpha local three"; git -C "$c" commit -q -am fork     # tracked files only: beta stays untracked
  same "t08k: (setup) beta was never committed" "" "$(git -C "$c" log --format=%H -- "$B")"
  fx_old_updater_pass "$c" "$up" v0.20.0 "$A"                                  # its record does not list beta
  fx_update "$c" "$up" "$d/log" --yes; rc=$?
  expect_rc "t08k: exit 0" 0 "$rc" "$d/log"
  exists "t08k: an untracked copy nobody can attribute is never removed" "$c/$B"
  log_lacks "t08k: ... nor treated as a deletion" "$d/log" "readd        $B"
}

# --- t08j --------------------------------------------------------------------------------
t08j_self_heal_restores_before_the_questions() {
  local d="$WORK/t08j" rc; local up="$d/up" c="$d/c"
  pty_available || { skip "t08j: needs python3 and a Unix pty"; return 0; }
  conflict_fixture "$d"
  fx_old_updater_pass "$c" "$up" v0.20.0 "$A"                                 # overwrote the conflicting fork
  fx_env python3 -I "$PTY" --cwd "$c" --log "$d/log" --expect 'need your decision' --send r \
    --expect '\[k\]eep / \[m\]erged' --send d --expect '\[k\]eep / \[m\]erged' --send s \
    -- "${BASH:-bash}" "$UPDATER" --source "$up"; rc=$?
  expect_rc "t08j: skipped (exit 3)" 3 "$rc" "$d/log"
  log_has "t08j: [d]iff shows HEAD's fork as yours, already restored" "$d/log" "-alpha local ten"
  same_text "t08j: the working copy is HEAD's fork" "$d/alpha.before" "$c/$A"
}

# --- t08h --------------------------------------------------------------------------------
t08h_self_heal_keeps_your_uncommitted_change() {
  local d="$WORK/t08h" rc; local up="$d/up" c="$d/c"
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_set_line "$up/$B" 25 "beta upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 3 "alpha local three"; fx_commit "$c" fork
  fx_old_updater_pass "$c" "$up" v0.20.0 "$A"
  fx_set_line "$c/$B" 15 "beta uncommitted edit"                                # the record does not list beta
  fx_update "$c" "$up" "$d/log1" --yes; rc=$?
  expect_rc "t08h: exit 0" 0 "$rc" "$d/log1"
  has_line "t08h: your uncommitted edit stays" "$c/$B" "beta uncommitted edit"
  has_line "t08h: ... merged with upstream's change" "$c/$B" "beta upstream twenty-five"
  in_list "t08h: recorded as merged" "$(rec "$c" merged)" "$B"
  fx_update "$c" "$up" "$d/log2" --yes --force; rc=$?
  expect_rc "t08h: a re-check exits 0" 0 "$rc" "$d/log2"
  has_line "t08h: ... and keeps it" "$c/$B" "beta uncommitted edit"
}

# --- t08i --------------------------------------------------------------------------------
t08i_gitignored_live_file_is_never_deleted() {
  local d="$WORK/t08i" rc; local up="$d/up" c="$d/c"
  local S=docs/second-brain/wiki/_SCHEMA.md T=docs/second-brain/template/wiki/_SCHEMA.md
  base_upstream "$up"
  fx_set_line "$up/$T" 25 "schema upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  echo "docs/second-brain/wiki/" >> "$c/.gitignore"; fx_commit "$c" "the wiki is not tracked here"
  mkdir -p "$c/docs/second-brain/wiki"; cp "$c/$T" "$c/$S"
  # A v0.19 pass refreshed the template and, with consent, the live schema from it.
  fx_old_updater_pass "$c" "$up" v0.20.0 "$T"; cp "$c/$T" "$c/$S"; fx_record_v1 "$c" 0.20.0 "$T" "$S"
  fx_update "$c" "$up" "$d/log" --yes; rc=$?
  expect_rc "t08i: exit 0" 0 "$rc" "$d/log"
  exists "t08i: the gitignored live schema is never deleted" "$c/$S"
  has_line "t08i: ... and keeps its content" "$c/$S" "schema upstream twenty-five"
  log_lacks "t08i: its absence from HEAD decides nothing" "$d/log" "removed $S"
}

# --- t08c --------------------------------------------------------------------------------
t08c_self_heal_with_export_ignore() {
  local d="$WORK/t08c" rc; local up="$d/up" c="$d/c" log="$d/log"
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_set_line "$up/$G" 25 "gamma upstream twenty-five"
  fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  printf '/.sumela export-ignore\n/scripts export-ignore\n/docs export-ignore\n' > "$c/.gitattributes"
  fx_set_line "$c/$A" 3 "alpha local three"; fx_set_line "$c/$B" 3 "beta local three"; fx_commit "$c" "forks, release-tarball attributes"
  git -C "$c" show "HEAD:$B" > "$d/beta.head"
  fx_old_updater_pass "$c" "$up" v0.20.0 "$A" "$B" "$G"
  fx_update "$c" "$up" "$log" --yes; rc=$?
  expect_rc "t08c: exit 0" 0 "$rc" "$log"
  has_line "t08c: the fork is back despite export-ignore" "$c/$A" "alpha local three"
  has_line "t08c: ... and merged" "$c/$A" "alpha upstream twenty-five"
  same_text "t08c: the other fork is HEAD's copy again" "$c/$B" "$d/beta.head"
  not_in_list "t08c: a fork is never vouched for" "$(rec_files "$c")" "$A"
  same "t08c: VERSION is stamped" 0.20.0 "$(ver_of "$c")"
}

# --- t08d --------------------------------------------------------------------------------
t08d_incomplete_upstream_tree_fails_closed() {
  local d="$WORK/t08d" rc; local up="$d/up" c="$d/c" log="$d/log"
  base_upstream "$up"
  printf '.sumela/skills/beta export-ignore\n' > "$up/.gitattributes"; fx_set_line "$up/$A" 25 "alpha upstream twenty-five"
  fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_update "$c" "$up" "$log" --yes; rc=$?
  expect_rc "t08d: a release tree git archive cannot reproduce is refused (exit 1)" 1 "$rc" "$log"
  log_has "t08d: the run names the missing file" "$log" "git archive left $B out of"
  same "t08d: VERSION is unchanged" 0.19.0 "$(ver_of "$c")"
  same "t08d: nothing was written" "" "$(git -C "$c" status --porcelain)"
}

# --- t08e --------------------------------------------------------------------------------
t08e_self_heal_respects_committed_deletion() {
  local d="$WORK/t08e" rc rcc; local up="$d/up" c="$d/c" c2="$d/c2" log="$d/log"
  base_upstream "$up"
  fx_set_line "$up/$G" 20 "gamma rc twenty"; fx_release "$up" 0.20.0 --no-tag; rcc="$(git -C "$up" rev-parse HEAD)"
  fx_set_line "$up/$G" 25 "gamma final twenty-five"; fx_commit "$up" "a fix after the candidate"; git -C "$up" tag v0.20.0
  fx_consumer "$c" "$up" v0.19.0
  git -C "$c" rm -q "$G"; fx_commit "$c" "we do not use gamma"
  mkdir -p "$c/.sumela/skills/gamma"; fx_old_updater_pass "$c" "$up" v0.20.0 "$G"   # it re-added it
  fx_update "$c" "$up" "$log" --yes; rc=$?
  expect_rc "t08e: exit 0" 0 "$rc" "$log"
  log_has "t08e: the re-added file is a readd row" "$log" "readd        $G"
  absent "t08e: --yes removes the older updater's re-add again" "$c/$G"
  in_list "t08e: recorded as kept: declined" "$(rec "$c" kept)" "$G${TAB}declined"
  not_in_list "t08e: never vouched for" "$(rec_files "$c")" "$G"
  # The same when that updater re-added a non-tag commit's copy.
  fx_consumer "$c2" "$up" v0.19.0
  git -C "$c2" rm -q "$G"; fx_commit "$c2" "we do not use gamma"
  mkdir -p "$c2/.sumela/skills/gamma"; fx_old_updater_pass "$c2" "$up" "$rcc" "$G"
  fx_update "$c2" "$up" "$d/log2" --yes; rc=$?
  expect_rc "t08e: exit 0 (a candidate's copy)" 0 "$rc" "$d/log2"
  absent "t08e: ... removed again, never merged and kept" "$c2/$G"
  not_in_list "t08e: ... and never recorded as merged" "$(rec "$c2" merged)" "$G"
}

# --- t08f --------------------------------------------------------------------------------
t08f_self_heal_warns_about_staged_overwrites() {
  local d="$WORK/t08f" rc; local up="$d/up" c="$d/c" log="$d/log"
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 3 "alpha local three"; fx_commit "$c" fork
  fx_old_updater_pass "$c" "$up" v0.20.0 "$A"; git -C "$c" add -- "$A"     # the overwrite got staged
  fx_update "$c" "$up" "$log" --yes; rc=$?
  expect_rc "t08f: exit 0" 0 "$rc" "$log"
  has_line "t08f: the working tree has the fork again" "$c/$A" "alpha local three"
  log_has "t08f: the run warns about the staged copy" "$log" "changes staged before this run"
  log_has "t08f: ... naming it" "$log" "  $A"
}

# --- t09b --------------------------------------------------------------------------------
t09b_self_heal_keeps_retired_fork() {
  local d="$WORK/t09b" rc; local up="$d/up" c="$d/c" log="$d/log"
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_release "$up" 0.19.1      # gamma unchanged in 0.19.1
  rm -rf "$up/.sumela/skills/gamma"; mkdir -p "$up/scripts/lib"
  printf '0.20.0\t%s\t-\n' "$G" > "$up/scripts/lib/sumela-removed-files.list"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$G" 3 "gamma local three"; fx_commit "$c" "fork gamma"
  fx_old_updater_pass "$c" "$up" v0.19.1 "$G" "$A"       # overwrote the fork with 0.19.1's gamma, stamped 0.19.1
  fx_update "$c" "$up" "$log" --yes; rc=$?
  expect_rc "t09b: exit 0" 0 "$rc" "$log"
  has_line "t09b: the retired fork is HEAD's copy again, not removed" "$c/$G" "gamma local three"
  in_list "t09b: kept as removed-upstream" "$(rec "$c" kept)" "$G${TAB}removed-upstream"
  not_in_list "t09b: never recorded as removed" "$(rec "$c" removed)" "$G"
}

# --- t09c --------------------------------------------------------------------------------
t09c_self_heal_keeps_your_edit_to_a_retired_file() {
  local d="$WORK/t09c" rc; local up="$d/up" c="$d/c"
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; rm -rf "$up/.sumela/skills/gamma"; mkdir -p "$up/scripts/lib"
  printf '0.20.0\t%s\t-\n' "$G" > "$up/scripts/lib/sumela-removed-files.list"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 3 "alpha local three"; fx_commit "$c" fork
  fx_old_updater_pass "$c" "$up" v0.20.0 "$A"                                  # it never touched gamma
  fx_set_line "$c/$G" 7 "gamma uncommitted edit"; cp "$c/$G" "$d/gamma.before"
  fx_update "$c" "$up" "$d/log1" --yes; rc=$?
  expect_rc "t09c: exit 0" 0 "$rc" "$d/log1"
  same_bytes "t09c: your edit to the retired file is kept" "$d/gamma.before" "$c/$G"
  in_list "t09c: as kept: removed-upstream" "$(rec "$c" kept)" "$G${TAB}removed-upstream"
  fx_update "$c" "$up" "$d/log2" --yes --force; rc=$?
  expect_rc "t09c: a later run exits 0" 0 "$rc" "$d/log2"
  same_bytes "t09c: ... and never removes it" "$d/gamma.before" "$c/$G"
}

# --- t09d --------------------------------------------------------------------------------
t09d_self_heal_retired_afterpass_is_a_carry_row() {
  local d="$WORK/t09d" rc; local up="$d/up" c="$d/c"
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_release "$up" 0.19.1      # gamma unchanged in 0.19.1
  rm -rf "$up/.sumela/skills/gamma"; mkdir -p "$up/scripts/lib"
  # No successor: without the self-heal's wait, a changed retired file would simply be kept.
  printf '0.20.0\t%s\t-\n' "$G" > "$up/scripts/lib/sumela-removed-files.list"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$G" 3 "gamma local three"; fx_commit "$c" "fork gamma"
  fx_old_updater_pass "$c" "$up" v0.19.1 "$G" "$A"                             # wrote 0.19.1's gamma over the fork
  fx_set_line "$c/$G" 7 "gamma edited after that pass"; cp "$c/$G" "$d/gamma.working"
  fx_update "$c" "$up" "$d/log1" --yes; rc=$?
  expect_rc "t09d: the retired file waits for a decision (exit 3)" 3 "$rc" "$d/log1"
  log_has "t09d: it is a carry row" "$d/log1" "carry        $G"
  same_bytes "t09d: the working copy stays" "$d/gamma.working" "$c/$G"
  has_line "t09d: .carry holds the working copy's change" "$(upg "$c" "$G.carry")" "+gamma edited after that pass"
  has_line "t09d: HEAD's copy (the fork) is .head" "$(upg "$c" "$G.head")" "gamma local three"
  fx_update "$c" "$up" "$d/log2" --yes; rc=$?
  expect_rc "t09d: the next run still waits (exit 3)" 3 "$rc" "$d/log2"
  log_has "t09d: ... on the same carry row" "$d/log2" "carry        $G"
  same_bytes "t09d: ... and never removes the file" "$d/gamma.working" "$c/$G"
}

# --- t07d / t07e ---------------------------------------------------------------------------
t07d_unfinished_record_never_vouches() {
  local d="$WORK/t07d" rc; local up="$d/up" c="$d/c"
  base_upstream "$up"
  fx_set_line "$up/$A" 10 "alpha upstream ten"; fx_set_line "$up/$G" 25 "gamma upstream twenty-five"
  fx_set_line "$up/$P" 25 "prompt upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 10 "alpha local ten"; fx_commit "$c" fork
  fx_update "$c" "$up" "$d/log1" --yes; rc=$?
  expect_rc "t07d: pass 1 is partial (it vouches for the two files it applied)" 3 "$rc" "$d/log1"
  fx_set_line "$c/$G" 3 "gamma edited between passes"; fx_set_line "$c/$P" 3 "prompt edited between passes"
  fx_update "$c" "$up" "$d/log2" --yes; rc=$?
  log_lacks "t07d: the unfinished record vouches for nothing: merging stays on" "$d/log2" "merging disabled"
  log_has "t07d: an edited vouched file is merged as a fork" "$d/log2" "merge        $G"
}
t07e_upgraded_bytes_are_no_evidence_of_a_wrong_base() {
  local d="$WORK/t07e" rc; local up="$d/up" c="$d/c" log="$d/log"
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_set_line "$up/$G" 25 "gamma upstream twenty-five"
  fx_set_line "$up/$P" 25 "prompt upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 3 "alpha local three"; fx_commit "$c" fork
  fx_record_v2 "$c" 0.19.0 "$(git -C "$up" rev-parse v0.19.0)" "$G" "$P" "$B"
  cp "$up/$G" "$c/$G"; cp "$up/$P" "$c/$P"                                      # an interrupted run applied two of them
  fx_update "$c" "$up" "$log" --yes; rc=$?
  expect_rc "t07e: exit 0" 0 "$rc" "$log"
  log_lacks "t07e: files already holding the new release prove no wrong base" "$log" "merging disabled"
  in_list "t07e: the fork is merged" "$(rec "$c" merged)" "$A"
}

# --- t16i --------------------------------------------------------------------------------
t16i_cut_during_the_record_write_leaves_no_temp_file() {
  local d="$WORK/t16i" rc real; local up="$d/up" c="$d/c" shim="$d/shim"
  if is_windows; then skip "t16i: signals to a Git Bash process"; return 0; fi
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  # A mv that, for the record's temporary file only, stops the updater mid-write.
  real="$(command -v mv)"; mkdir -p "$shim"
  printf '#!/bin/sh\nfor a; do case "$a" in *.last-update.json.sumela-tmp.*) kill -TERM "$PPID"; sleep 2; exit 1 ;; esac; done\nexec "%s" "$@"\n' "$real" > "$shim/mv"
  chmod 755 "$shim/mv"
  mkdir -p "$d/tmp"
  (cd "$c" && PATH="$shim:$PATH" TMPDIR="$d/tmp" fx_env "${BASH:-bash}" "$UPDATER" --source "$up" --yes) < /dev/null > "$d/log" 2>&1; rc=$?
  if [ "$rc" -ne 0 ]; then ok "t16i: (setup) the run was cut (exit $rc)"; else bad "t16i: (setup) the run was cut"; fi
  same "t16i: no temporary record file is left" "" "$(cd "$c/.sumela" && ls -a | LC_ALL=C grep -F '.last-update.json.sumela-tmp.' || true)"
  same "t16i: no temporary directory is left (the updater's or the record library's)" "" "$(ls -A "$d/tmp")"
}

# --- t13b / t13c / t13d (pty) --------------------------------------------------------------
t13b_interactive_enter_only_never_overwrites() {
  local d="$WORK/t13b" rc
  pty_available || { skip "t13b: needs python3 and a Unix pty"; return 0; }
  base_upstream "$d/up"
  fx_set_line "$d/up/$A" 10 "alpha upstream ten"; fx_set_line "$d/up/$H" 11 "# hook upstream ten"; fx_release "$d/up" 0.20.0
  fx_consumer "$d/c" "$d/up" v0.19.0
  fx_set_line "$d/c/$A" 10 "alpha local ten"; fx_set_line "$d/c/$H" 11 "# hook local secret scan"; fx_commit "$d/c" forks
  cp -p "$d/c/$A" "$d/alpha.before"; cp -p "$d/c/$H" "$d/hook.before"
  fx_env python3 -I "$PTY" --cwd "$d/c" --log "$d/log" --expect 'need your decision' --send '' \
    --expect '\[k\]eep / \[m\]erged' --send '' --expect 'Answer k, m, t, d or s' --eof \
    -- "${BASH:-bash}" "$UPDATER" --source "$d/up"; rc=$?
  expect_rc "t13b: Enter and end of input decide nothing (exit 3)" 3 "$rc" "$d/log"
  same_bytes "t13b: the forked pre-commit is unchanged" "$d/hook.before" "$d/c/$H"
  same_bytes "t13b: the forked file is unchanged" "$d/alpha.before" "$d/c/$A"
  same "t13b: VERSION is unchanged" 0.19.0 "$(ver_of "$d/c")"
}
t13c_interactive_theirs_needs_the_typed_path() {
  local d="$WORK/t13c" rc
  pty_available || { skip "t13c: needs python3 and a Unix pty"; return 0; }
  conflict_fixture "$d"
  fx_env python3 -I "$PTY" --cwd "$d/c" --log "$d/log" --expect 'need your decision' --send r \
    --expect '\[k\]eep / \[m\]erged' --send t --expect 'Type the path' --send ".sumela/skills/alpha" \
    --expect 'Not confirmed[^\n]*\n[^\n]*\[s\]kip: ' --send s -- "${BASH:-bash}" "$UPDATER" --source "$d/up"; rc=$?
  expect_rc "t13c: a wrong path replaces nothing (exit 3)" 3 "$rc" "$d/log"
  same_bytes "t13c: the fork is unchanged" "$d/alpha.before" "$d/c/$A"
  same "t13c: nothing is recorded as taken over" "" "$(rec "$d/c" theirs_over_fork)"
}
t13d_interactive_merged_refuses_markers() {
  local d="$WORK/t13d" rc
  pty_available || { skip "t13d: needs python3 and a Unix pty"; return 0; }
  conflict_fixture "$d"
  fx_env python3 -I "$PTY" --cwd "$d/c" --log "$d/log" --expect 'need your decision' --send r \
    --expect '\[k\]eep / \[m\]erged' --send m --expect 'still has a conflict marker[^\n]*\n[^\n]*\[s\]kip: ' --send s \
    -- "${BASH:-bash}" "$UPDATER" --source "$d/up"; rc=$?
  expect_rc "t13d: the marker-laden merge is refused (exit 3)" 3 "$rc" "$d/log"
  same_bytes "t13d: the fork is unchanged" "$d/alpha.before" "$d/c/$A"
  same "t13d: nothing is recorded as merged" "" "$(rec "$d/c" merged)"
}

# --- t13e --------------------------------------------------------------------------------
# yes_into_updater <install> <source> <log> [r]: `yes` piped into the updater (after one "r" line
# with r). The stream is finite (20000 lines), so an updater that loops on it ends at its end, having
# asked 20000 times, instead of running on: the count of asks tells the two apart, with no watchdog.
yes_into_updater() {
  ( cd "$1" || exit 99
    if [ "${4:-}" = r ]; then
      { echo r; yes | head -n 20000; } | fx_env "${BASH:-bash}" "$UPDATER" --source "$2"; exit "${PIPESTATUS[1]}"
    fi
    yes | head -n 20000 | fx_env "${BASH:-bash}" "$UPDATER" --source "$2"; exit "${PIPESTATUS[2]}" ) > "$3" 2>&1
}
t13e_piped_yes_never_loops() {
  local d="$WORK/t13e" rc
  conflict_fixture "$d"
  # A pipe is no terminal (R1-05): the run plans, asks nothing and exits 2.
  yes_into_updater "$d/c" "$d/up" "$d/log"; rc=$?
  expect_rc "t13e: yes | update.sh ends: no terminal, so only the plan is written (exit 2)" 2 "$rc" "$d/log"
  same "t13e: it asks nothing" 0 "$(LC_ALL=C grep -c 'Answer r or s' "$d/log")"
  same_bytes "t13e: the fork is unchanged" "$d/alpha.before" "$d/c/$A"
  same "t13e: VERSION is unchanged" 0.19.0 "$(ver_of "$d/c")"
  if ! pty_available; then skip "t13e: three non-answers in a terminal need python3 and a Unix pty"; return 0; fi
  fx_env python3 -I "$PTY" --cwd "$d/c" --log "$d/log2" --expect 'need your decision' --send y --expect 'Answer r or s' --send y \
    --expect 'Answer r or s' --send y -- "${BASH:-bash}" "$UPDATER" --source "$d/up"; rc=$?
  expect_rc "t13e: in a terminal, three non-answers to the first question decide nothing (exit 3)" 3 "$rc" "$d/log2"
  same "t13e: ... after three asks" 2 "$(LC_ALL=C grep -c 'Answer r or s' "$d/log2")"
  fx_env python3 -I "$PTY" --cwd "$d/c" --log "$d/log3" --expect 'need your decision' --send r \
    --expect '\[k\]eep / \[m\]erged' --send y --expect 'Answer k, m, t, d or s' --send y --expect 'Answer k, m, t, d or s' --send y \
    -- "${BASH:-bash}" "$UPDATER" --source "$d/up"; rc=$?
  expect_rc "t13e: [r]eview, then three non-answers to the row's question: the same (exit 3)" 3 "$rc" "$d/log3"
  same "t13e: ... after three asks" 2 "$(LC_ALL=C grep -c 'Answer k, m, t, d or s' "$d/log3")"
  same_bytes "t13e: ... and the fork is unchanged" "$d/alpha.before" "$d/c/$A"
  same "t13e: ... and VERSION too" 0.19.0 "$(ver_of "$d/c")"
}

# --- t28b --------------------------------------------------------------------------------
t28b_untagged_source_refused_shallow_clone_resolves_release() {
  local d="$WORK/t28b" rc; local up="$d/up" c="$d/c" c2="$d/c2" c3="$d/c3" src="$d/shallow" src2="$d/shallow2"
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_release "$up" 0.20.0
  fx_set_line "$up/$A" 26 "alpha development twenty-six"; fx_release "$up" 0.21.0 --no-tag   # an unreleased tip
  fx_consumer "$c" "$up" v0.19.0
  fx_update "$c" "$up" "$d/log1" --yes; rc=$?
  expect_rc "t28b: an untagged HEAD is refused (exit 1)" 1 "$rc" "$d/log1"
  log_has "t28b: the run says why" "$d/log1" "is neither the release tag v0.21.0"
  same "t28b: nothing is written" "0.19.0 " "$(ver_of "$c") $(git -C "$c" status --porcelain)"
  fx_update "$c" "$up" "$d/log2" --yes --allow-untagged-source; rc=$?
  expect_rc "t28b: --allow-untagged-source installs the HEAD commit" 0 "$rc" "$d/log2"
  same "t28b: ... at its version" 0.21.0 "$(ver_of "$c")"
  if is_windows; then skip "t28b: the shallow-clone part (a file:// URL to an MSYS path)"; return 0; fi
  # The depth-1 clone of the default branch a pre-0.20 updater makes: no tag at its tip.
  git clone -q --depth 1 "file://$up" "$src2"
  fx_consumer "$c3" "$up" v0.19.0
  (cd "$c3" && fx_env "${BASH:-bash}" "$UPDATER" --source "$src2" --dry-run) < /dev/null > "$d/log3" 2>&1; rc=$?
  expect_rc "t28b: --dry-run cannot resolve it without fetching (exit 1)" 1 "$rc" "$d/log3"
  same "t28b: ... and fetches nothing into the clone" "" "$(git -C "$src2" tag)"
  git_shim "$d/bin"
  git clone -q --depth 1 "file://$up" "$src"
  fx_consumer "$c2" "$up" v0.19.0
  (cd "$c2" && PATH="$d/bin:$PATH" fx_env "${BASH:-bash}" "$UPDATER" --source "$src" --yes) < /dev/null > "$d/log4" 2>&1; rc=$?
  expect_rc "t28b: the shallow clone installs its origin's newest release" 0 "$rc" "$d/log4"
  log_has "t28b: the run says which" "$d/log4" "installing the newest release, v0.20.0"
  same "t28b: VERSION is the release's, not the tip's" 0.20.0 "$(ver_of "$c2")"
  lacks_line "t28b: no unreleased content" "$c2/$A" "alpha development twenty-six"
  has_line "t28b: the release's content" "$c2/$A" "alpha upstream twenty-five"
}

# --- t30b --------------------------------------------------------------------------------
t30b_removed_list_ignores_non_core_paths() {
  local d="$WORK/t30b" rc; local up="$d/up" c="$d/c" log="$d/log"
  base_upstream "$up"
  rm -rf "$up/.sumela/skills/gamma"; mkdir -p "$up/scripts/lib"
  printf '0.20.0\t../outside.md\t-\n0.20.0\tAGENTS.md\t-\n0.20.0\t%s\t-\n' "$G" > "$up/scripts/lib/sumela-removed-files.list"
  fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  echo "outside the install" > "$d/outside.md"
  fx_update "$c" "$up" "$log" --yes; rc=$?
  expect_rc "t30b: exit 0" 0 "$rc" "$log"
  exists "t30b: a path outside the install is never removed" "$d/outside.md"
  exists "t30b: an OVERLAY path is never removed" "$c/AGENTS.md"
  log_has "t30b: the run names the skipped rows" "$log" "row skipped (not a CORE path, or unreadable): 0.20.0 ../outside.md -"
  absent "t30b: a CORE row still applies" "$c/$G"
}

# =============================================================================================
# R1-05: agent mode, the stamp rule, undo and rollback
# =============================================================================================
D=.sumela/skills/delta/SKILL.md E=.sumela/skills/epsilon/SKILL.md X=.sumela/skills/xi/SKILL.md
R=.sumela/rules/security_protocol.md S_LIVE=docs/second-brain/wiki/_SCHEMA.md S_TPL=docs/second-brain/template/wiki/_SCHEMA.md

ship_gitignore_lib() {  # <upstream> <pattern>...: the release ships the managed .gitignore list and its reader
  local up="$1"; shift
  mkdir -p "$up/scripts/lib"
  LC_ALL=C grep -qxF '*.sh text eol=lf' "$up/.gitattributes" 2>/dev/null || printf '*.sh text eol=lf\n' >> "$up/.gitattributes"
  printf '%s\n' "$@" > "$up/scripts/lib/sumela-gitignore.list"
  cat > "$up/scripts/lib/sumela-gitignore.sh" <<'EOF'
_GI_DIR="$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]:-$0}")" && pwd)"
sumela_gitignore_lines() { tr -d '\r' < "$_GI_DIR/sumela-gitignore.list" | grep -vE '^[[:space:]]*(#|$)'; }
EOF
}
worktree_id() {  # <repo>: the tree git would commit from the working copy, ignored files left out
  local idx="$WORK/worktree.index"
  rm -f "$idx"
  GIT_INDEX_FILE="$idx" git -C "$1" read-tree HEAD && GIT_INDEX_FILE="$idx" git -C "$1" add -A &&
    GIT_INDEX_FILE="$idx" git -C "$1" write-tree
  rm -f "$idx"
}
plan_rows() { LC_ALL=C grep -v '^#' "$(upg "$1" plan.tsv)"; }      # <install>: the rows of plan.tsv
plan_action() { plan_rows "$1" | LC_ALL=C awk -F '\t' -v p="$2" '$2 == p { print $1; exit }'; }   # <install> <path>
count_action() { plan_rows "$1" | LC_ALL=C awk -F '\t' -v a="$2" '$1 == a { n++ } END { print n + 0 }'; }
waiting() { LC_ALL=C grep -v '^#' "$(upg "$1" unresolved.tsv)" 2>/dev/null | cut -f2; }   # <install>: the paths that wait

# wide_upstream <up> [conflict] [collision] [readd]: v0.20.0 has a row of each kind that needs no
# decision (apply G, merge A, keep B, add D, remove E, the live schema, a .gitignore line) and, on
# request, a conflict on the prompt, a collision at X, a re-add of R. wide_consumer builds the
# matching consumer at v0.19.0, its forks committed.
wide_upstream() {
  local up="$1" opts=" $* "
  fx_upstream "$up"; mkdir -p "$up/.sumela/skills/epsilon"; fx_lines epsilon 30 > "$up/$E"
  ship_gitignore_lib "$up" .sumela/.upgrade/ .sumela/local.md
  fx_release "$up" 0.19.0
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_set_line "$up/$G" 25 "gamma upstream twenty-five"
  fx_set_line "$up/$S_TPL" 25 "schema upstream twenty-five"
  mkdir -p "$up/.sumela/skills/delta"; fx_lines delta 30 > "$up/$D"
  rm -rf "$up/.sumela/skills/epsilon"; printf '0.20.0\t%s\t-\n' "$E" > "$up/scripts/lib/sumela-removed-files.list"
  case "$opts" in *" conflict "*) fx_set_line "$up/$P" 10 "prompt upstream ten" ;; esac
  case "$opts" in *" collision "*) mkdir -p "$up/.sumela/skills/xi"; fx_lines xi 30 > "$up/$X" ;; esac
  case "$opts" in *" readd "*) fx_set_line "$up/$R" 25 "security upstream twenty-five" ;; esac
  fx_release "$up" 0.20.0
}
wide_consumer() {  # <c> <up> [conflict] [collision] [readd]
  local c="$1" up="$2" opts=" $* "
  fx_consumer "$c" "$up" v0.19.0
  mkdir -p "$c/docs/second-brain/wiki"; cp "$c/$S_TPL" "$c/$S_LIVE"
  fx_set_line "$c/$A" 3 "alpha local three"; fx_set_line "$c/$B" 3 "beta local three"
  case "$opts" in *" conflict "*) fx_set_line "$c/$P" 10 "prompt local ten" ;; esac
  case "$opts" in *" collision "*) mkdir -p "$c/.sumela/skills/xi"; echo "a host file" > "$c/$X" ;; esac
  case "$opts" in *" readd "*) rm -f "$c/$R" ;; esac
  fx_commit "$c" "forks, and the live schema"
}

# --- t17 ---------------------------------------------------------------------------------
t17_no_tty_refuses_exit2_changes_nothing() {
  local d="$WORK/t17" rc; local up="$d/up" c="$d/c" log="$d/log"
  fx_upstream "$up"; ship_gitignore_lib "$up" .sumela/.upgrade/ .sumela/local.md; fx_release "$up" 0.19.0
  fx_set_line "$up/$A" 10 "alpha upstream ten"; fx_set_line "$up/$H" 27 "# hook upstream twenty-seven"
  fx_set_line "$up/$G" 25 "gamma upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 10 "alpha local ten"; fx_set_line "$c/$H" 4 "# hook local secret scan"; chmod 755 "$c/$H"
  git -C "$c" update-index --chmod=+x -- "$H"; fx_commit "$c" "forks, the pre-commit hook among them"
  cp -p "$c/$A" "$d/alpha.before"; cp -p "$c/$H" "$d/hook.before"; cp -p "$c/$G" "$d/gamma.before"; cp "$c/.gitignore" "$d/gi.before"
  fx_update "$c" "$up" "$log"; rc=$?                                 # stdin is /dev/null: no terminal
  expect_rc "t17: no terminal and no --yes: exit 2" 2 "$rc" "$log"
  log_has "t17: it says what to do" "$log" "No terminal: review the plan, then run --apply-plan"
  log_has "t17: ... and that the previews are read-only" "$log" "previews are read-only; edit only a .merge"
  log_has "t17: the plan names the conflict" "$log" "conflict     $A"
  same_bytes "t17: the forked file is unchanged" "$d/alpha.before" "$c/$A"
  same_bytes "t17: the forked pre-commit is unchanged" "$d/hook.before" "$c/$H"
  if [ -x "$c/$H" ]; then ok "t17: ... and still executable"; else bad "t17: ... and still executable"; fi
  same_bytes "t17: an unmodified file is not applied either" "$d/gamma.before" "$c/$G"
  same_bytes "t17: .gitignore is not reconciled" "$d/gi.before" "$c/.gitignore"
  same "t17: VERSION is unchanged" 0.19.0 "$(ver_of "$c")"
  absent "t17: no record is written" "$c/.sumela/.last-update.json"
  same "t17: git status lists nothing" "" "$(git -C "$c" status --porcelain --untracked-files=all)"
  exists "t17: the plan is written" "$(upg "$c" plan.tsv)"
  absent "t17: no file was written, so nothing to undo" "$(upg "$c" applied.tsv)"
  fx_update "$c" "$up" "$d/log2" --plan-check; rc=$?
  expect_rc "t17: the plan checks (exit 0)" 0 "$rc" "$d/log2"
  log_has "t17: ... with its counts" "$d/log2" "plan ok: 1 gitignore, "
}

# --- t18 ---------------------------------------------------------------------------------
t18_plan_then_apply_equals_interactive() {
  local d="$WORK/t18" rc c k; local up="$d/up"
  wide_upstream "$up"
  for c in c1 c2 c3; do wide_consumer "$d/$c" "$up"; done
  fx_update "$d/c1" "$up" "$d/plan.log" --plan; rc=$?
  expect_rc "t18: --plan exits 0" 0 "$rc" "$d/plan.log"
  fx_update "$d/c1" "$up" "$d/apply.log" --apply-plan; rc=$?
  expect_rc "t18: --apply-plan exits 0" 0 "$rc" "$d/apply.log"
  # apply: G and the template; add: D and the release's new removed-files list
  same "t18: (setup) every kind of row is in the plan" "1 2 1 1 2 1 1" \
    "$(for k in gitignore apply merge keep add remove schema; do printf '%s ' "$(count_action "$d/c1" "$k")"; done | sed 's/ $//')"
  fx_update "$d/c2" "$up" "$d/yes.log" --yes; rc=$?
  expect_rc "t18: --yes exits 0" 0 "$rc" "$d/yes.log"
  same "t18: the plan leaves the tree a --yes run leaves" "$(worktree_id "$d/c2")" "$(worktree_id "$d/c1")"
  for k in version base_version files merged kept removed theirs_over_fork; do
    same "t18: ... and the same record $k" "$(rec "$d/c2" "$k")" "$(rec "$d/c1" "$k")"
  done
  has_line "t18: the merge kept the local line" "$d/c1/$A" "alpha local three"
  same "t18: VERSION is stamped" 0.20.0 "$(ver_of "$d/c1")"
  if pty_available; then
    fx_env python3 -I "$PTY" --cwd "$d/c3" --log "$d/tty.log" --expect 'Add these to .gitignore\? \[Y/n\]: ' --send y \
      -- "${BASH:-bash}" "$UPDATER" --source "$up"; rc=$?
    expect_rc "t18: the interactive run exits 0" 0 "$rc" "$d/tty.log"
    same "t18: the plan leaves the tree the interactive run leaves" "$(worktree_id "$d/c3")" "$(worktree_id "$d/c1")"
    for k in version files merged kept removed; do
      same "t18: ... and the same record $k" "$(rec "$d/c3" "$k")" "$(rec "$d/c1" "$k")"
    done
  else
    skip "t18: the interactive run needs python3 and a Unix pty"
  fi
}

# --- t19 ---------------------------------------------------------------------------------
t19_plan_summary_under_2k() {
  local d="$WORK/t19" rc i n s; local up="$d/up" c="$d/c" log="$d/log"
  fx_upstream "$up"
  i=1; while [ "$i" -le 90 ]; do
    mkdir -p "$up/.sumela/skills/a-skill-with-a-rather-long-name-$i"; fx_lines "s$i" 30 > "$up/.sumela/skills/a-skill-with-a-rather-long-name-$i/SKILL.md"
    i=$((i + 1))
  done
  # shellcheck disable=SC2046
  ship_gitignore_lib "$up" $(i=1; while [ "$i" -le 30 ]; do printf '.sumela/a-runtime-artifact-pattern-%s/\n' "$i"; i=$((i + 1)); done)
  fx_release "$up" 0.19.0
  i=1; while [ "$i" -le 90 ]; do
    s="$up/.sumela/skills/a-skill-with-a-rather-long-name-$i/SKILL.md"
    if [ "$i" -le 30 ]; then fx_set_line "$s" 25 "s$i upstream twenty-five"; elif [ "$i" -gt 60 ]; then fx_set_line "$s" 10 "s$i upstream ten"; fi
    i=$((i + 1))
  done
  fx_set_line "$up/$P" 25 "prompt upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  i=1; while [ "$i" -le 90 ]; do
    s="$c/.sumela/skills/a-skill-with-a-rather-long-name-$i/SKILL.md"
    if [ "$i" -le 60 ]; then fx_set_line "$s" 3 "s$i local three"; else fx_set_line "$s" 10 "s$i local ten"; fi
    i=$((i + 1))
  done
  { echo "# IDE mirrors"; i=1; while [ "$i" -le 20 ]; do echo ".ide/a-mirror-of-the-prompt-$i/instructions.md"; i=$((i + 1)); done; } > "$c/.sumela/mirrors.conf"
  fx_commit "$c" "ninety forks, twenty mirrors"
  fx_update "$c" "$up" "$log" --plan; rc=$?
  expect_rc "t19: --plan exits 0" 0 "$rc" "$log"
  n="$(wc -c < "$log" | tr -d ' ')"
  if [ "$n" -le 2048 ]; then ok "t19: the whole output is $n bytes, at most 2048"; else bad "t19: the whole output is $n bytes, over 2048"; tail_log "$log"; fi
  log_has "t19: the rows left out are in plan.tsv" "$log" "more row(s) in .sumela/.upgrade/plan.tsv"
  log_has "t19: the counts name every class" "$log" "Files:    30 gitignore, 30 merge, 30 keep, 30 conflict, 1 apply"
  same "t19: plan.tsv holds every keep row" 30 "$(count_action "$c" keep)"
  same "t19: ... and every conflict" 30 "$(count_action "$c" conflict)"
  fx_update "$c" "$up" "$d/log2"; rc=$?
  expect_rc "t19: without a terminal: exit 2" 2 "$rc" "$d/log2"
  n="$(wc -c < "$d/log2" | tr -d ' ')"
  if [ "$n" -le 2048 ]; then ok "t19: ... still at most 2048 bytes ($n)"; else bad "t19: ... $n bytes, over 2048"; tail_log "$d/log2"; fi
}

# --- t20 ---------------------------------------------------------------------------------
t20_stale_plan_exit4() {
  local d="$WORK/t20" rc; local up="$d/up" c="$d/c"
  base_upstream "$up"
  fx_set_line "$up/$A" 10 "alpha upstream ten"; fx_set_line "$up/$B" 25 "beta upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 10 "alpha local ten"; fx_set_line "$c/$B" 3 "beta local three"; fx_commit "$c" forks
  cp "$c/$B" "$d/beta.before"
  fx_update "$c" "$up" "$d/l0" --apply-plan; rc=$?
  expect_rc "t20: --apply-plan without a plan: exit 4" 4 "$rc" "$d/l0"
  log_has "t20: ... it says so" "$d/l0" "No plan: run --plan first"
  fx_update "$c" "$up" "$d/l1" --plan-check; rc=$?
  expect_rc "t20: --plan-check without a plan: exit 4" 4 "$rc" "$d/l1"
  fx_update "$c" "$up" "$d/l2" --plan; fx_update "$c" "$up" "$d/l3" --plan-check; rc=$?
  expect_rc "t20: a fresh plan checks (exit 0)" 0 "$rc" "$d/l3"
  log_has "t20: ... with its counts" "$d/l3" "plan ok: 1 conflict, 1 merge"
  fx_set_line "$c/$G" 7 "gamma edited after the plan"; cp "$c/$G" "$d/gamma.edited"
  fx_update "$c" "$up" "$d/l4" --plan-check; rc=$?
  expect_rc "t20: a file edited since --plan: --plan-check exits 4" 4 "$rc" "$d/l4"
  log_has "t20: ... and says why" "$d/l4" "changed since --plan"
  fx_update "$c" "$up" "$d/l5" --apply-plan; rc=$?
  expect_rc "t20: ... --apply-plan exits 4" 4 "$rc" "$d/l5"
  same_bytes "t20: ... and writes nothing: the merge is not installed" "$d/beta.before" "$c/$B"
  same_bytes "t20: ... your edit stays" "$d/gamma.edited" "$c/$G"
  same "t20: ... VERSION unchanged, no record" "0.19.0 no" "$(ver_of "$c") $([ -f "$c/.sumela/.last-update.json" ] && echo yes || echo no)"
  absent "t20: ... nothing to undo" "$(upg "$c" applied.tsv)"
  fx_update "$c" "$up" "$d/l6" --plan; echo "a hand edit of the preview" >> "$(upg "$c" "$B.merged")"
  fx_update "$c" "$up" "$d/l7" --apply-plan; rc=$?
  expect_rc "t20: an edited .merged preview: exit 4" 4 "$rc" "$d/l7"
  same_bytes "t20: ... the merge is not installed" "$d/beta.before" "$c/$B"
  fx_update "$c" "$up" "$d/l8" --plan; echo "a note" > "$c/NOTES.md"; fx_commit "$c" "an unrelated commit"
  fx_update "$c" "$up" "$d/l9" --plan-check; rc=$?
  expect_rc "t20: HEAD moved since --plan: exit 4" 4 "$rc" "$d/l9"
  fx_update "$c" "$up" "$d/l10" --plan
  LC_ALL=C awk -F '\t' -v OFS='\t' '$1 == "merge" { $1 = "keep" } { print }' "$(upg "$c" plan.tsv)" > "$d/plan.edited" &&
    cp "$d/plan.edited" "$(upg "$c" plan.tsv)"
  fx_update "$c" "$up" "$d/l11" --plan-check; rc=$?
  expect_rc "t20: a hand-edited plan row: exit 4" 4 "$rc" "$d/l11"
  fx_update "$c" "$up" "$d/l12" --plan; fx_update "$c" "$up" "$d/l13" --plan-check; rc=$?
  expect_rc "t20: a new plan checks again (exit 0)" 0 "$rc" "$d/l13"
}

# --- t21 ---------------------------------------------------------------------------------
t21_resolve_three_modes() {
  local d="$WORK/t21" rc m; local up="$d/up" c="$d/c"
  base_upstream "$up"
  fx_set_line "$up/$A" 10 "alpha upstream ten"; fx_set_line "$up/$B" 10 "beta upstream ten"; fx_set_line "$up/$G" 10 "gamma upstream ten"
  mkdir -p "$up/.sumela/skills/delta"; fx_lines delta 30 > "$up/$D"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 10 "alpha local ten"; fx_set_line "$c/$B" 10 "beta local ten"; fx_set_line "$c/$G" 10 "gamma local ten"
  mkdir -p "$c/.sumela/skills/delta"; echo "a host file" > "$c/$D"; fx_commit "$c" "forks, and a host file"
  cp "$c/$A" "$d/alpha.before"; cp "$c/$B" "$d/beta.before"; cp "$c/$D" "$d/delta.before"
  fx_update "$c" "$up" "$d/l1" --plan; fx_update "$c" "$up" "$d/l2" --apply-plan; rc=$?
  expect_rc "t21: four rows wait (exit 3)" 3 "$rc" "$d/l2"
  same "t21: (setup) unresolved.tsv lists them" 4 "$(waiting "$c" | wc -l | tr -d ' ')"
  fx_update "$c" "$up" "$d/l3" --resolve "$P" --take local; rc=$?
  expect_rc "t21: a row that does not wait is refused (exit 2)" 2 "$rc" "$d/l3"
  m="$(upg "$c" "$A.merge")"
  fx_update "$c" "$up" "$d/l4" --resolve "$A" --take merged; rc=$?
  expect_rc "t21: merged refuses a .merge with conflict markers (exit 2)" 2 "$rc" "$d/l4"
  log_has "t21: ... and says where" "$d/l4" "still has a conflict marker at line"
  same_bytes "t21: ... A is unchanged" "$d/alpha.before" "$c/$A"
  fx_update "$c" "$up" "$d/l5" --resolve "$A" --take keep; rc=$?
  expect_rc "t21: keep settles a carry row only (exit 2)" 2 "$rc" "$d/l5"
  cp "$up/$A" "$m"; fx_set_line "$m" 10 "alpha both ten"                         # you resolve the conflict
  fx_update "$c" "$up" "$d/l6" --resolve "$A" --take merged; rc=$?
  expect_rc "t21: merged installs the resolved .merge; three rows still wait (exit 3)" 3 "$rc" "$d/l6"
  has_line "t21: ... A holds the resolution" "$c/$A" "alpha both ten"
  in_list "t21: ... recorded as merged" "$(rec "$c" merged)" "$A"
  same "t21: ... the record stays partial, and VERSION" "true 0.19.0" "$(rec "$c" partial_upgrade) $(ver_of "$c")"
  fx_update "$c" "$up" "$d/l7" --resolve "$B" --take theirs; rc=$?
  expect_rc "t21: theirs without --confirm-path is refused (exit 2)" 2 "$rc" "$d/l7"
  fx_update "$c" "$up" "$d/l8" --resolve "$B" --take theirs --confirm-path .sumela/skills/beta; rc=$?
  expect_rc "t21: ... and with another path (exit 2)" 2 "$rc" "$d/l8"
  same_bytes "t21: ... B is unchanged" "$d/beta.before" "$c/$B"
  fx_update "$c" "$up" "$d/l9" --resolve "$B" --take theirs --confirm-path "$B"; rc=$?
  expect_rc "t21: theirs with the path typed back (exit 3)" 3 "$rc" "$d/l9"
  same_text "t21: ... B is upstream's" "$c/$B" "$up/$B"
  in_list "t21: ... recorded in theirs_over_fork" "$(rec "$c" theirs_over_fork)" "$B"
  fx_update "$c" "$up" "$d/l10" --resolve "$D" --take local; rc=$?
  expect_rc "t21: local keeps the host file (exit 3)" 3 "$rc" "$d/l10"
  same_bytes "t21: ... unchanged" "$d/delta.before" "$c/$D"
  fx_update "$c" "$up" "$d/l11" --resolve "$G" --take local; rc=$?
  expect_rc "t21: the last decision stamps (exit 0)" 0 "$rc" "$d/l11"
  same "t21: VERSION is 0.20.0, the record complete" "0.20.0 false 0.20.0" "$(ver_of "$c") $(rec "$c" partial_upgrade) $(rec "$c" version)"
  in_list "t21: ... A merged" "$(rec "$c" merged)" "$A"
  in_list "t21: ... B taken from upstream" "$(rec "$c" theirs_over_fork)" "$B"
  in_list "t21: ... D kept" "$(rec "$c" kept)" "$D${TAB}conflict:local"
  in_list "t21: ... G kept" "$(rec "$c" kept)" "$G${TAB}conflict:local"
  absent "t21: nothing waits any more" "$(upg "$c" unresolved.tsv)"
  fx_update "$c" "$up" "$d/l12" --status
  same "t21: --status says so" "upgrade complete 0.20.0" "$(cat "$d/l12")"
}

# --- t22 ---------------------------------------------------------------------------------
t22_yes_applies_only_safe_rows_exit3() {
  local d="$WORK/t22" rc; local up="$d/up" c="$d/c"
  wide_upstream "$up" conflict collision readd; wide_consumer "$c" "$up" conflict collision readd
  cp "$c/$P" "$d/prompt.before"; cp "$c/$X" "$d/xi.before"
  fx_update "$c" "$up" "$d/log" --yes; rc=$?
  expect_rc "t22: --yes leaves the decisions waiting (exit 3)" 3 "$rc" "$d/log"
  exists "t22: add: the new file is there" "$c/$D"
  same_text "t22: apply: upstream's copy" "$c/$G" "$up/$G"
  has_line "t22: merge: the local line" "$c/$A" "alpha local three"
  has_line "t22: merge: and upstream's" "$c/$A" "alpha upstream twenty-five"
  absent "t22: remove: the retired file is gone" "$c/$E"
  has_line "t22: schema: the live schema takes the new template" "$c/$S_LIVE" "schema upstream twenty-five"
  has_line "t22: .gitignore: the missing line is added" "$c/.gitignore" ".sumela/local.md"
  same_bytes "t22: a conflict keeps yours" "$d/prompt.before" "$c/$P"
  same_bytes "t22: a collision keeps yours" "$d/xi.before" "$c/$X"
  absent "t22: a file you deleted is not re-added" "$c/$R"
  in_list "t22: ... kept: declined" "$(rec "$c" kept)" "$R${TAB}declined"
  same "t22: theirs is never taken" "" "$(rec "$c" theirs_over_fork)"
  same "t22: the record is partial, VERSION unchanged" "true 0.19.0" "$(rec "$c" partial_upgrade) $(ver_of "$c")"
  in_list "t22: the conflict waits" "$(waiting "$c")" "$P"
  in_list "t22: the collision waits" "$(waiting "$c")" "$X"
}

# --- t23 ---------------------------------------------------------------------------------
t23_partial_then_rerun_resumes() {
  local d="$WORK/t23" rc m; local up="$d/up" c="$d/c" c2="$d/c2"
  base_upstream "$up"
  fx_set_line "$up/$A" 10 "alpha upstream ten"; fx_set_line "$up/$B" 10 "beta upstream ten"; fx_set_line "$up/$G" 25 "gamma upstream twenty-five"
  fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 10 "alpha local ten"; fx_set_line "$c/$B" 10 "beta local ten"; fx_commit "$c" forks
  cp "$c/$A" "$d/alpha.before"
  fx_update "$c" "$up" "$d/l1" --plan; fx_update "$c" "$up" "$d/l2" --apply-plan; rc=$?
  expect_rc "t23: two conflicts wait (exit 3)" 3 "$rc" "$d/l2"
  fx_update "$c" "$up" "$d/l3" --resolve "$A" --take local; rc=$?
  expect_rc "t23: one decided, one waits (exit 3)" 3 "$rc" "$d/l3"
  fx_update "$c" "$up" "$d/l4" --status
  same "t23: --status counts what waits" "partial upgrade 0.20.0: 1 unresolved" "$(cat "$d/l4")"
  # A plain re-run resumes: your decision on A stands, B still waits.
  fx_update "$c" "$up" "$d/l5" --yes; rc=$?
  expect_rc "t23: the re-run is partial again (exit 3)" 3 "$rc" "$d/l5"
  not_in_list "t23: ... A no longer waits" "$(waiting "$c")" "$A"
  in_list "t23: ... B does" "$(waiting "$c")" "$B"
  in_list "t23: ... A stays kept by your decision" "$(rec "$c" kept)" "$A${TAB}conflict:local"
  same_bytes "t23: ... and unchanged" "$d/alpha.before" "$c/$A"
  fx_update "$c" "$up" "$d/l6" --plan
  log_has "t23: a new plan shows the decision" "$d/l6" "conflict     $A  (decided: keep)"
  fx_update "$c" "$up" "$d/l7" --apply-plan; rc=$?
  expect_rc "t23: ... and applies it: B still waits (exit 3)" 3 "$rc" "$d/l7"
  m="$(upg "$c" "$B.merge")"; cp "$up/$B" "$m"; fx_set_line "$m" 10 "beta both ten"
  fx_update "$c" "$up" "$d/l8" --resolve "$B" --take merged; rc=$?
  expect_rc "t23: the last decision stamps (exit 0)" 0 "$rc" "$d/l8"
  same "t23: VERSION is 0.20.0" 0.20.0 "$(ver_of "$c")"
  in_list "t23: A kept" "$(rec "$c" kept)" "$A${TAB}conflict:local"
  in_list "t23: B merged" "$(rec "$c" merged)" "$B"
  in_list "t23: the first pass's applied file is still vouched for" "$(rec_files "$c")" "$G"
  # A partial record at the release's own version: the version gate lets the re-run in.
  fx_consumer "$c2" "$up" v0.20.0
  fx_record_v2 "$c2" 0.20.0 "$(git -C "$up" rev-parse v0.20.0)" "$G"
  sed 's/"partial_upgrade": false/"partial_upgrade": true/' "$c2/.sumela/.last-update.json" > "$d/rec" && cp "$d/rec" "$c2/.sumela/.last-update.json"
  fx_update "$c2" "$up" "$d/l9" --yes; rc=$?
  expect_rc "t23: a partial record at v0.20.0 resumes (exit 0)" 0 "$rc" "$d/l9"
  log_lacks "t23: ... past the version gate" "$d/l9" "Already on core version"
  same "t23: ... and completes" false "$(rec "$c2" partial_upgrade)"
}

# --- t24 ---------------------------------------------------------------------------------
t24_undo_plan_restores_tree() {
  local d="$WORK/t24" rc; local up="$d/up" c="$d/c"
  wide_upstream "$up" conflict; wide_consumer "$c" "$up" conflict
  fx_set_line "$c/$G" 7 "gamma uncommitted edit"            # the run merges this file: undo keeps your edit
  echo "an untracked note" > "$c/NOTES.txt"
  git -C "$c" status --porcelain --untracked-files=all > "$d/status.before"
  cp -pR "$c" "$d/before"; rm -rf "$d/before/.git" "$d/before/.sumela/.upgrade"
  fx_update "$c" "$up" "$d/l1" --plan; fx_update "$c" "$up" "$d/l2" --apply-plan; rc=$?
  expect_rc "t24: the conflict waits (exit 3)" 3 "$rc" "$d/l2"
  fx_update "$c" "$up" "$d/l3" --resolve "$P" --take theirs --confirm-path "$P"; rc=$?
  expect_rc "t24: the upgrade completes (exit 0)" 0 "$rc" "$d/l3"
  has_line "t24: (setup) the merge kept the uncommitted edit" "$c/$G" "gamma uncommitted edit"
  fx_update "$c" "$up" "$d/l4" --undo-plan; rc=$?
  expect_rc "t24: --undo-plan exits 0" 0 "$rc" "$d/l4"
  git -C "$c" status --porcelain --untracked-files=all > "$d/status.after"
  same_bytes "t24: git status is what it was before the run" "$d/status.before" "$d/status.after"
  cp -pR "$c" "$d/after"; rm -rf "$d/after/.git" "$d/after/.sumela/.upgrade"
  if diff -r "$d/before" "$d/after" > "$d/diff" 2>&1; then ok "t24: every file is as it was, the uncommitted edit included"
  else bad "t24: every file is as it was, the uncommitted edit included"; sed 's/^/      | /' "$d/diff" | head -20; fi
  absent "t24: the record the run wrote is gone too" "$c/.sumela/.last-update.json"
  fx_update "$c" "$up" "$d/l5" --undo-plan; rc=$?
  expect_rc "t24: a second --undo-plan has nothing to undo (exit 0)" 0 "$rc" "$d/l5"
  log_has "t24: ... and says so" "$d/l5" "Nothing to undo"
  fx_update "$c" "$up" "$d/l6" --plan-check; rc=$?
  expect_rc "t24: the plan holds again for the restored tree (exit 0)" 0 "$rc" "$d/l6"
  fx_update "$c" "$up" "$d/l7" --apply-plan; fx_commit "$c" "the upgrade, committed"
  fx_update "$c" "$up" "$d/l8" --undo-plan; rc=$?
  expect_rc "t24: after a commit --undo-plan refuses (exit 1)" 1 "$rc" "$d/l8"
  log_has "t24: ... and names the way back" "$d/l8" "revert the commit"
}

# --- t25 ---------------------------------------------------------------------------------
t25_rollback_to_keeps_updater_floor() {
  local d="$WORK/t25" rc; local up="$d/up" c="$d/c" U=scripts/update.sh L=scripts/lib/sumela-provenance.sh
  fx_upstream "$up"; fx_updater_stub "$up/$U" 0.19; ps1_port "$up/$W" 0.19; fx_release "$up" 0.19.0
  release_updater "$up" 0.20.0; cp "$REPO_ROOT/$W" "$up/$W"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; mkdir -p "$up/.sumela/skills/delta"; fx_lines delta 30 > "$up/$D"
  fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.20.0
  fx_set_line "$c/$A" 3 "alpha local three"; fx_set_line "$c/$B" 3 "beta local three"; fx_commit "$c" forks
  fx_record_v2 "$c" 0.20.0 "$(git -C "$up" rev-parse v0.20.0)" "$D" "$G"
  cp "$c/$U" "$d/updater.before"; cp "$c/$L" "$d/lib.before"; cp "$c/$B" "$d/beta.before"; cp "$c/$W" "$d/ps1.before"
  fx_update "$c" "$up" "$d/l0" --rollback-to 0.20.0 --yes; rc=$?
  expect_rc "t25: the installed version is no rollback (exit 1)" 1 "$rc" "$d/l0"
  fx_update "$c" "$up" "$d/l1" --rollback-to 0.18.0 --yes; rc=$?
  expect_rc "t25: a release the source has no tag for (exit 1)" 1 "$rc" "$d/l1"
  log_has "t25: ... it says so" "$d/l1" "The source has no tag v0.18.0"
  fx_update "$c" "$up" "$d/log" --rollback-to 0.19.0 --yes; rc=$?
  expect_rc "t25: the rollback exits 0" 0 "$rc" "$d/log"
  same "t25: VERSION is 0.19.0" 0.19.0 "$(ver_of "$c")"
  has_line "t25: the fork keeps its local line" "$c/$A" "alpha local three"
  lacks_line "t25: ... and drops v0.20.0's" "$c/$A" "alpha upstream twenty-five"
  in_list "t25: ... recorded as merged" "$(rec "$c" merged)" "$A"
  same_bytes "t25: a fork v0.19.0 left alone stays" "$d/beta.before" "$c/$B"
  absent "t25: a file only v0.20.0 ships goes (it was still v0.20.0's copy)" "$c/$D"
  in_list "t25: ... recorded as removed" "$(rec "$c" removed)" "$D"
  same_bytes "t25: the v0.20.0 updater stays" "$d/updater.before" "$c/$U"
  in_list "t25: ... kept: updater-floor" "$(rec "$c" kept)" "$U${TAB}updater-floor"
  same_bytes "t25: ... and the library it sources" "$d/lib.before" "$c/$L"
  in_list "t25: ... kept: updater-floor too" "$(rec "$c" kept)" "$L${TAB}updater-floor"
  same_bytes "t25: the v0.20.0 update.ps1 stays (v0.19.0's predates v0.20.0)" "$d/ps1.before" "$c/$W"
  in_list "t25: ... kept: updater-floor" "$(rec "$c" kept)" "$W${TAB}updater-floor"
  same "t25: the record: v0.19.0 over base 0.20.0" "0.19.0 0.20.0" "$(rec "$c" version) $(rec "$c" base_version)"
  same "t25: upstream_commit is v0.19.0's" "$(git -C "$up" rev-parse v0.19.0)" "$(rec "$c" upstream_commit)"
}

# --- t26 ---------------------------------------------------------------------------------
t26_transition_from_v019_shaped_consumer() {
  local d="$WORK/t26" rc c f i n; local up="$d/up" U=scripts/update.sh
  local forks=".sumela/sumela-prompt.md $R $A $B $G $H scripts/tool.sh"
  fx_upstream "$up"; fx_updater_stub "$up/$U" 0.19                                   # the old updater
  i=1; while [ "$i" -le 4 ]; do
    mkdir -p "$up/.sumela/skills/s$i"; fx_lines "s$i" 30 > "$up/.sumela/skills/s$i/SKILL.md"; forks="$forks .sumela/skills/s$i/SKILL.md"; i=$((i + 1))
  done
  fx_release "$up" 0.19.0
  release_updater "$up" 0.20.0                                                       # the merge-capable one
  fx_set_line "$up/$S_TPL" 25 "schema upstream twenty-five"; mkdir -p "$up/.sumela/skills/delta"; fx_lines delta 30 > "$up/$D"
  fx_release "$up" 0.20.0
  for c in "$d/c" "$d/c2"; do
    fx_consumer "$c" "$up" v0.19.0
    for f in $forks; do fx_set_line "$c/$f" 3 "a fork of line three"; done
    fx_commit "$c" "upgrade to v0.19.0, every fork re-applied by hand"
    for f in $forks; do mkdir -p "$(dirname "$c.before/$f")"; cp -p "$c/$f" "$c.before/$f"; done
  done
  # shellcheck disable=SC2086
  fx_record_v1 "$d/c" 0.19.0 $forks                                                   # the v1 record lists all 11; c2 has none
  for c in "$d/c" "$d/c2"; do
    n="$(basename "$c")"
    (cd "$c" && fx_env "${BASH:-bash}" "$up/$U" --source "$up" --plan) < /dev/null > "$c.plan.log" 2>&1; rc=$?
    expect_rc "t26 ($n): --plan exits 0" 0 "$rc" "$c.plan.log"
    log_lacks "t26 ($n): ... merging stays on" "$c.plan.log" "merging disabled"
    same "t26 ($n): ... all 11 forks are keep rows" 11 "$(for f in $forks; do plan_action "$c" "$f"; done | LC_ALL=C grep -cx keep)"
    (cd "$c" && fx_env "${BASH:-bash}" "$up/$U" --source "$up" --apply-plan) < /dev/null > "$c.apply.log" 2>&1; rc=$?
    expect_rc "t26 ($n): --apply-plan exits 0" 0 "$rc" "$c.apply.log"
    same "t26 ($n): ... VERSION is 0.20.0" 0.20.0 "$(ver_of "$c")"
    i=0; for f in $forks; do cmp -s "$c.before/$f" "$c/$f" || i=$((i + 1)); done
    same "t26 ($n): ... zero forks overwritten" 0 "$i"
    same "t26 ($n): ... 11 kept as forks" 11 "$(rec "$c" kept | LC_ALL=C grep -c "${TAB}fork\$")"
    same_text "t26 ($n): ... the old updater is now the release's" "$c/$U" "$up/$U"
  done
}

# --- t33 ---------------------------------------------------------------------------------
t33_plan_refuses_when_base_has_release_exit5() {
  local d="$WORK/t33" rc; local up="$d/up" c="$d/c" r="$d/remote"
  base_upstream "$up"; fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  git clone -q "$c" "$r" && git -C "$r" config user.email fixture@example.com && git -C "$r" config user.name Fixture
  git -C "$r" branch old
  echo 0.20.0 > "$r/.sumela/VERSION"; git -C "$r" commit -qam "upgrade to v0.20.0, merged"
  git -C "$c" remote add origin "$r" && git -C "$c" fetch -q origin && git -C "$c" remote set-head origin main >/dev/null
  fx_update "$c" "$up" "$d/l1" --plan; rc=$?
  expect_rc "t33: origin/HEAD already has v0.20.0: --plan refuses (exit 5)" 5 "$rc" "$d/l1"
  log_has "t33: ... and says what to do" "$d/l1" "merge the base instead"
  absent "t33: ... writing nothing" "$c/.sumela/.upgrade"
  same "t33: ... VERSION unchanged, git status clean" "0.19.0 " "$(ver_of "$c") $(git -C "$c" status --porcelain)"
  fx_update "$c" "$up" "$d/l2"; rc=$?
  expect_rc "t33: a run without a terminal refuses the same way (exit 5)" 5 "$rc" "$d/l2"
  git -C "$c" config sumela.baseRefs "origin/old origin/main"
  fx_update "$c" "$up" "$d/l3" --plan; rc=$?
  expect_rc "t33: the first configured base, still at v0.19.0, wins: --plan proceeds (exit 0)" 0 "$rc" "$d/l3"
  git -C "$c" config sumela.baseRefs "origin/main"
  fx_update "$c" "$up" "$d/l4" --plan; rc=$?
  expect_rc "t33: a configured base that has the release: exit 5" 5 "$rc" "$d/l4"
  # A base above this branch but below the release would diverge just the same.
  git -C "$r" checkout -q -b mid old && echo 0.19.9 > "$r/.sumela/VERSION" && git -C "$r" commit -qam "upgrade to v0.19.9" &&
    git -C "$r" checkout -q main && git -C "$c" fetch -q origin
  git -C "$c" config sumela.baseRefs "origin/mid"
  fx_update "$c" "$up" "$d/l5" --plan; rc=$?
  expect_rc "t33: a base between this branch (v0.19.0) and the release (v0.20.0): exit 5" 5 "$rc" "$d/l5"
  log_has "t33: ... naming both versions" "$d/l5" "already has SumelaOS v0.19.9 and this branch is on v0.19.0"
  # After an older updater's uncommitted pass the merge would refuse: the advice sets that pass aside first.
  git -C "$c" config sumela.baseRefs origin/main; fx_old_updater_pass "$c" "$up" v0.20.0 "$A"
  fx_update "$c" "$up" "$d/l6" --plan; rc=$?
  expect_rc "t33: an older updater's uncommitted pass, a base with the release: exit 5" 5 "$rc" "$d/l6"
  log_has "t33: ... saying to set that pass aside first" "$d/l6" "First set aside the older updater's uncommitted writes (VERSION v0.20.0 over HEAD's v0.19.0):"
  if git -C "$c" merge -q --ff-only origin/main >/dev/null 2>&1; then bad "t33: ... (without it, git merge refuses)"; else ok "t33: ... (without it, git merge refuses)"; fi
  if git -C "$c" stash push -q --include-untracked -m "older SumelaOS updater" -- .sumela scripts docs/second-brain/template &&
     git -C "$c" merge -q --ff-only origin/main >/dev/null 2>&1; then ok "t33: ... and with the printed stash command, git merge goes through"
  else bad "t33: ... and with the printed stash command, git merge goes through"; fi
  log_has "t33: ... (that command is printed)" "$d/l6" "stash push --include-untracked -m \"older SumelaOS updater\" -- .sumela scripts docs/second-brain/template"
  # A branch that already holds its base and went below it on purpose (the migration procedure's
  # revert of a VERSION commit made outside it): merging the base would change nothing, so --plan
  # upgrades from where the branch is.
  local c2="$d/c2" r2="$d/remote2.git"
  fx_consumer "$c2" "$up" v0.19.0
  echo 0.20.0 > "$c2/.sumela/VERSION"; fx_commit "$c2" "an older updater's commit: 0.20.0"
  git clone -q --bare "$c2" "$r2" && git -C "$c2" remote add origin "$r2" && git -C "$c2" fetch -q origin &&
    git -C "$c2" remote set-head origin main >/dev/null && git -C "$c2" revert --no-edit HEAD >/dev/null || bad "t33: (setup) a base this branch holds, reverted"
  fx_update "$c2" "$up" "$d/l7" --plan; rc=$?
  expect_rc "t33: origin/HEAD has v0.20.0 but this branch holds it and reverted it: --plan proceeds (exit 0)" 0 "$rc" "$d/l7"
  log_lacks "t33: ... no merge-the-base refusal" "$d/l7" "merge the base instead"
  # The base moving on by other commits (fetched later, an IDE's auto-fetch included) changes nothing
  # about the version the fork point already had: still no refusal. A base that raises its version
  # after the fork is merged first (exit 5).
  local w2="$d/remote2-work"
  git clone -q "$r2" "$w2" && git -C "$w2" config user.email fixture@example.com && git -C "$w2" config user.name Fixture &&
    echo other > "$w2/other.txt" && git -C "$w2" add other.txt && git -C "$w2" commit -qm "an unrelated commit" &&
    git -C "$w2" push -q origin HEAD:main && git -C "$c2" fetch -q origin || bad "t33: (setup) the base moves on by an unrelated commit"
  fx_update "$c2" "$up" "$d/l8" --plan; rc=$?
  expect_rc "t33: ... that base moved on by an unrelated commit after the fork: --plan still proceeds (exit 0)" 0 "$rc" "$d/l8"
  log_lacks "t33: ... no merge-the-base refusal" "$d/l8" "merge the base instead"
  # The procedure's real upgrade then lands on that base (the older updater's commit undone, an
  # upgrade commit with its ledger): its VERSION is still the fork point's, but it holds a ledger of
  # v0.20.0 the fork point lacks, and a second upgrade here would diverge from it (exit 5).
  git -C "$w2" revert --no-edit HEAD~1 >/dev/null && echo 0.20.0 > "$w2/.sumela/VERSION" &&
    mkdir -p "$w2/.sumela/migrations-applied" && printf 'status: done\n' > "$w2/.sumela/migrations-applied/upgrade-03@0.20.0" &&
    git -C "$w2" add -A && git -C "$w2" commit -qm "chore(sumela): upgrade to v0.20.0" &&
    git -C "$w2" push -q origin HEAD:main && git -C "$c2" fetch -q origin || bad "t33: (setup) the procedure's upgrade lands on the base"
  fx_update "$c2" "$up" "$d/l8b" --plan; rc=$?
  expect_rc "t33: ... that base then got the procedure's upgrade (a ledger of v0.20.0 the fork point lacks): exit 5" 5 "$rc" "$d/l8b"
  log_has "t33: ... merge it first" "$d/l8b" "already has SumelaOS v0.20.0 and this branch is on v0.19.0"
  log_has "t33: ... (the same refusal)" "$d/l8b" "merge the base instead"
  echo 0.20.1 > "$w2/.sumela/VERSION" && git -C "$w2" commit -qam "upgrade to v0.20.1" &&
    git -C "$w2" push -q origin HEAD:main && git -C "$c2" fetch -q origin || bad "t33: (setup) the base raises its version"
  fx_update "$c2" "$up" "$d/l9" --plan; rc=$?
  expect_rc "t33: ... that base then raised its version after the fork: exit 5" 5 "$rc" "$d/l9"
  log_has "t33: ... merge it first" "$d/l9" "already has SumelaOS v0.20.1 and this branch is on v0.19.0"
  # A ledger the fork point holds too is no refusal: this branch holds the base's procedure upgrade
  # and went below it on purpose, so a merge changes nothing about it.
  local c3="$d/c3" r3="$d/remote3.git"
  fx_consumer "$c3" "$up" v0.19.0
  echo 0.20.0 > "$c3/.sumela/VERSION"; mkdir -p "$c3/.sumela/migrations-applied"
  printf 'status: done\n' > "$c3/.sumela/migrations-applied/upgrade-03@0.20.0"; fx_commit "$c3" "chore(sumela): upgrade to v0.20.0"
  git clone -q --bare "$c3" "$r3" && git -C "$c3" remote add origin "$r3" && git -C "$c3" fetch -q origin &&
    git -C "$c3" remote set-head origin main >/dev/null && git -C "$c3" revert --no-edit HEAD >/dev/null || bad "t33: (setup) a base with the procedure's upgrade, held and reverted"
  fx_update "$c3" "$up" "$d/l10" --plan; rc=$?
  expect_rc "t33: origin/HEAD's ledger of v0.20.0 is the fork point's too: --plan proceeds (exit 0)" 0 "$rc" "$d/l10"
  log_lacks "t33: ... no merge-the-base refusal" "$d/l10" "merge the base instead"
}

# --- t34 ---------------------------------------------------------------------------------
t34_recover_forks_after_committed_overwrite() {
  local d="$WORK/t34" rc; local up="$d/up" c="$d/c"
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_set_line "$up/$G" 10 "gamma upstream ten"
  fx_set_line "$up/$P" 25 "prompt upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 3 "alpha local three"; fx_set_line "$c/$B" 3 "beta local three"; fx_set_line "$c/$G" 10 "gamma local ten"
  fx_commit "$c" forks
  fx_old_updater_pass "$c" "$up" v0.20.0 "$A" "$B" "$G" "$P"; fx_commit "$c" "upgrade to v0.20.0 (an older updater)"
  lacks_line "t34: (setup) the fork was overwritten and committed" "$c/$A" "alpha local three"
  fx_update "$c" "$up" "$d/l1" --recover-forks; rc=$?
  expect_rc "t34: one recovered fork waits for a decision (exit 3)" 3 "$rc" "$d/l1"
  same "t34: A is merged back" merge "$(plan_action "$c" "$A")"
  same "t34: B comes back whole (keep)" keep "$(plan_action "$c" "$B")"
  same "t34: G conflicts" conflict "$(plan_action "$c" "$G")"
  same "t34: the unforked P stays (apply)" apply "$(plan_action "$c" "$P")"
  same "t34: --recover-forks writes nothing but its plan" "" "$(git -C "$c" status --porcelain)"
  fx_update "$c" "$up" "$d/l2" --plan-check; rc=$?
  expect_rc "t34: the plan checks (exit 0)" 0 "$rc" "$d/l2"
  fx_update "$c" "$up" "$d/l3" --apply-plan; rc=$?
  expect_rc "t34: --apply-plan restores and merges; G waits (exit 3)" 3 "$rc" "$d/l3"
  has_line "t34: A has its local line back" "$c/$A" "alpha local three"
  has_line "t34: ... and keeps upstream's" "$c/$A" "alpha upstream twenty-five"
  has_line "t34: B is the fork again" "$c/$B" "beta local three"
  same_text "t34: P is as committed" "$c/$P" "$up/$P"
  has_line "t34: G waits, as committed" "$c/$G" "gamma upstream ten"
  same "t34: VERSION stays" 0.20.0 "$(ver_of "$c")"
  fx_update "$c" "$up" "$d/l4" --resolve "$G" --take local; rc=$?
  expect_rc "t34: --resolve local brings G's fork back (exit 0)" 0 "$rc" "$d/l4"
  has_line "t34: ... G" "$c/$G" "gamma local ten"
  fx_update "$c" "$up" "$d/l5" --recover-forks --from HEAD; rc=$?
  expect_rc "t34: from a commit that holds no overwritten fork: nothing to recover (exit 0)" 0 "$rc" "$d/l5"
  log_has "t34: ... it says so" "$d/l5" "Nothing to recover"
}

# --- t35 ---------------------------------------------------------------------------------
t35_verify_applied_and_stage() {
  local d="$WORK/t35" rc; local up="$d/up" c="$d/c"
  wide_upstream "$up"; wide_consumer "$c" "$up"
  fx_update "$c" "$up" "$d/l0" --verify-applied; rc=$?
  expect_rc "t35: before any upgrade: not verified (exit 3)" 3 "$rc" "$d/l0"
  fx_update "$c" "$up" "$d/l1" --plan; fx_update "$c" "$up" "$d/l2" --apply-plan; rc=$?
  expect_rc "t35: (setup) the upgrade completes" 0 "$rc" "$d/l2"
  fx_update "$c" "$up" "$d/l3" --verify-applied; rc=$?
  expect_rc "t35: --verify-applied exits 0" 0 "$rc" "$d/l3"
  log_has "t35: ... with the counts" "$d/l3" "verified: upgrade complete 0.20.0; 1 kept unchanged; 1 merged keep their local lines"
  fx_update "$c" "$up" "$d/l4" --stage; rc=$?
  expect_rc "t35: --stage exits 0" 0 "$rc" "$d/l4"
  git -C "$c" diff --cached --name-status > "$d/staged"
  has_line "t35: the retired file's deletion is staged" "$d/staged" "D${TAB}$E"
  has_line "t35: the merge" "$d/staged" "M${TAB}$A"
  has_line "t35: the applied file" "$d/staged" "M${TAB}$G"
  has_line "t35: the added file" "$d/staged" "A${TAB}$D"
  has_line "t35: the live schema" "$d/staged" "M${TAB}$S_LIVE"
  has_line "t35: VERSION" "$d/staged" "M${TAB}.sumela/VERSION"
  has_line "t35: .gitignore" "$d/staged" "M${TAB}.gitignore"
  has_line "t35: the release's new removed-files list" "$d/staged" "A${TAB}scripts/lib/sumela-removed-files.list"
  same "t35: nothing else (not the kept fork, the record or .sumela/.upgrade/)" 9 "$(wc -l < "$d/staged" | tr -d ' ')"
  same "t35: nothing it wrote is left unstaged" "" "$(git -C "$c" diff --name-only)"
  echo "a line nobody reviewed" >> "$c/$B"
  fx_update "$c" "$up" "$d/l5" --verify-applied; rc=$?
  expect_rc "t35: a kept file changed since: exit 3" 3 "$rc" "$d/l5"
  log_has "t35: ... named" "$d/l5" "changed since the upgrade: $B (kept: fork)"
  git -C "$c" checkout -q -- "$B"
  fx_set_line "$c/$A" 3 "alpha line 3"                                              # the merge loses your line
  fx_update "$c" "$up" "$d/l6" --verify-applied; rc=$?
  expect_rc "t35: a merged file without your line: exit 3" 3 "$rc" "$d/l6"
  log_has "t35: ... named" "$d/l6" "merged without your lines: $A (1 line(s) gone, the first: alpha local three)"
}

# --- t36 ---------------------------------------------------------------------------------
t36_runtime_dirs_self_ignored_without_gitignore_reconcile() {
  local d="$WORK/t36" rc; local up="$d/up" c="$d/c"
  fx_upstream "$up"; ship_gitignore_lib "$up" .sumela/.upgrade/ .sumela/.last-update.json; fx_release "$up" 0.19.0
  fx_set_line "$up/$A" 10 "alpha upstream ten"; fx_set_line "$up/$G" 25 "gamma upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  printf '.sumela/.last-update.json\n' > "$c/.gitignore"                            # no .sumela/.upgrade/ line
  fx_set_line "$c/$A" 10 "alpha local ten"; fx_commit "$c" "a fork; a .gitignore without the runtime dirs"
  cp "$c/.gitignore" "$d/gi.before"
  fx_update "$c" "$up" "$d/l1" --plan; rc=$?
  expect_rc "t36: --plan exits 0" 0 "$rc" "$d/l1"
  same "t36: .sumela/.upgrade/.gitignore holds *" "*" "$(cat "$(upg "$c" .gitignore)")"
  same_bytes "t36: the install's .gitignore is untouched" "$d/gi.before" "$c/.gitignore"
  same "t36: git status shows nothing of .sumela/.upgrade/" "" "$(git -C "$c" status --porcelain --untracked-files=all)"
  fx_update "$c" "$up" "$d/l2" --apply-plan --without gitignore; rc=$?
  expect_rc "t36: --apply-plan --without gitignore: the conflict waits (exit 3)" 3 "$rc" "$d/l2"
  same_bytes "t36: ... the .gitignore line is declined" "$d/gi.before" "$c/.gitignore"
  same "t36: ... git status shows only what the run changed" " M $G" "$(git -C "$c" status --porcelain --untracked-files=all)"
  same "t36: ... git add -A would not add .sumela/.upgrade/" "" "$(git -C "$c" add -A --dry-run | LC_ALL=C grep -F '.sumela/.upgrade' || true)"
  rm -f "$(upg "$c" .gitignore)"                                                    # as an R1-04 run left it
  fx_update "$c" "$up" "$d/l3" --plan
  same "t36: the next run puts it back" "*" "$(cat "$(upg "$c" .gitignore)")"
}

# --- t37 ---------------------------------------------------------------------------------
nopython_path() {  # <dir>: links to the commands the updater runs, python left out
  local cmd p
  mkdir -p "$1"
  for cmd in bash sh env git awk sed tr cmp cat mkdir rm mv cp chmod tar sort head tail cut wc dirname basename \
             date mktemp tput grep ls rmdir uname ln od diff readlink; do
    p="$(command -v "$cmd")" && ln -s "$p" "$1/$cmd"
  done
}
t37_plan_lists_merged_instruction_files_and_mirrors() {
  local d="$WORK/t37" rc; local up="$d/up" c="$d/c" up2="$d/up2" c2="$d/c2" T=scripts/tool.sh
  base_upstream "$up"
  fx_set_line "$up/$P" 25 "prompt upstream twenty-five"; fx_set_line "$up/$B" 25 "beta upstream twenty-five"
  fx_set_line "$up/$T" 27 "# tool upstream twenty-seven"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$B" 3 "beta local three"; fx_set_line "$c/$T" 4 "# tool local four"
  printf '# IDE mirrors of the prompt\r\n.github/copilot-instructions.md\r\n\r\nCLAUDE.md   # the entry file\r\n' > "$c/.sumela/mirrors.conf"
  fx_commit "$c" "forks, and two IDE mirrors"
  fx_update "$c" "$up" "$d/log" --plan; rc=$?
  expect_rc "t37: --plan exits 0" 0 "$rc" "$d/log"
  log_has "t37: the merged instruction file is listed for a per-file review" "$d/log" "one by one: $B"
  exists "t37: ... its merge is there to show" "$(upg "$c" "$B.merged")"
  log_has "t37: a merged script is an ordinary merge row" "$d/log" "merge        $T"
  log_has "t37: the IDE mirrors to re-sync are listed, comments and CRs dropped" "$d/log" \
    "(bash scripts/sync-mirrors.sh): .github/copilot-instructions.md, CLAUDE.md"
  if command -v python3 >/dev/null 2>&1; then log_lacks "t37: with python3 there is no warning" "$d/log" "python3 is not installed"; fi
  # The Windows Store alias: a python3 that command -v finds and that runs nothing.
  mkdir -p "$d/badpy"; printf '#!/bin/sh
echo "Python was not found" >&2
exit 49
' > "$d/badpy/python3"; chmod 755 "$d/badpy/python3"
  (cd "$c" && PATH="$d/badpy:$PATH" fx_env "${BASH:-bash}" "$UPDATER" --source "$up" --plan) < /dev/null > "$d/log4" 2>&1
  log_has "t37: a python3 that runs nothing gets the warning too" "$d/log4" "python3 is not installed"
  if is_windows; then
    skip "t37: a PATH without python3 (links to the commands)"
  else
    nopython_path "$d/bin"
    (cd "$c" && PATH="$d/bin" fx_env "${BASH:-bash}" "$UPDATER" --source "$up" --plan) < /dev/null > "$d/log2" 2>&1; rc=$?
    expect_rc "t37: without python3: exit 0" 0 "$rc" "$d/log2"
    log_has "t37: ... the plan warns that the mirrors cannot be re-synced" "$d/log2" "python3 is not installed: sync-mirrors.sh cannot re-sync them"
  fi
  base_upstream "$up2"; fx_set_line "$up2/$B" 25 "beta upstream twenty-five"; fx_release "$up2" 0.20.0
  fx_consumer "$c2" "$up2" v0.19.0; cp "$c/.sumela/mirrors.conf" "$c2/.sumela/mirrors.conf"; fx_commit "$c2" mirrors
  fx_update "$c2" "$up2" "$d/log3" --plan
  log_lacks "t37: a prompt the release leaves alone needs no re-sync" "$d/log3" "IDE mirrors"
}

# --- t38 ---------------------------------------------------------------------------------
# Git for Windows' awk (MSYS2 gawk) reads files and stdin in text mode unless a call passes
# -v BINMODE=3, so a CR before a line end never reaches the program [R1 follow-up 7b]. No awk in
# update.sh writes a tracked file; mk_text_awk (tests/test_registry_parity.sh's "text" awk) holds
# every awk of a whole agent-mode upgrade to that: the result must not change.
mk_text_awk() {  # <dir>
  mkdir -p "$1"
  { printf '#!/usr/bin/env bash\nREAL=%s\n' "$(printf '%q' "$(command -v awk)")"
    cat <<'EOF'
tmp="$(mktemp -d)" || exit 2
trap 'rm -rf "$tmp"' EXIT
text() {  # stdin -> stdout, the CR before each LF dropped (a lone CR, and a last line without LF, kept)
  local l
  while IFS= read -r l; do printf '%s\n' "${l%$'\r'}"; done
  printf '%s' "$l"
}
bin=false prog=false files=0 n=0
set -- "$@" --end-of-arguments--
while [ "$1" != --end-of-arguments-- ]; do
  a="$1"; shift
  if [ "$prog" = false ]; then
    case "$a" in
      -v|-F|-f) v="$1"; shift; set -- "$@" "$a" "$v"
                if [ "$a" = -v ]; then case "$v" in BINMODE=1|BINMODE=3|BINMODE=*r*) bin=true ;; esac; fi
                if [ "$a" = -f ]; then prog=true; fi
                continue ;;
      -*) set -- "$@" "$a"; continue ;;
      *) prog=true; set -- "$@" "$a"; continue ;;
    esac
  fi
  case "$a" in *=*) set -- "$@" "$a"; continue ;; esac
  files=$((files + 1))
  if [ -f "$a" ] && [ "$bin" = false ]; then n=$((n + 1)); text < "$a" > "$tmp/$n"; set -- "$@" "$tmp/$n"
  else set -- "$@" "$a"; fi
done
shift
if [ "$files" -eq 0 ] && [ "$bin" = false ]; then text | "$REAL" "$@"; else "$REAL" "$@"; fi
EOF
  } > "$1/awk"
  chmod +x "$1/awk"
}
t38_text_mode_awk_changes_nothing() {
  local d="$WORK/t38" rc c k probe crs; local up="$d/up" log
  mk_text_awk "$d/awk"
  probe="$(printf 'a\r\nb\n' | PATH="$d/awk:$PATH" awk '{ printf "%s|", $0 }')"
  same "t38: (setup) the stub reads text mode, as Git for Windows' awk does" "a|b|" "$probe"
  fx_upstream "$up"; mkdir -p "$up/.sumela/skills/epsilon"; fx_lines epsilon 30 > "$up/$E"
  ship_gitignore_lib "$up" .sumela/.upgrade/ .sumela/local.md; fx_crlf "$up/scripts/lib/sumela-gitignore.list"
  mkdir -p "$up/scripts/lib/sumela-merge-pins"
  printf '# path: %s\r\n# since: 0.20.0\r\nrequire\talpha line 5\r\n' "$A" > "$up/scripts/lib/sumela-merge-pins/alpha.pins"
  fx_release "$up" 0.19.0
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_set_line "$up/$G" 25 "gamma upstream twenty-five"
  fx_set_line "$up/$P" 10 "prompt upstream ten"
  rm -rf "$up/.sumela/skills/epsilon"; printf '# retired\r\n0.20.0\t%s\t-\r\n' "$E" > "$up/scripts/lib/sumela-removed-files.list"
  fx_release "$up" 0.20.0
  for c in c1 c2; do
    fx_consumer "$d/$c" "$up" v0.19.0
    fx_set_line "$d/$c/$A" 3 "alpha local three"; fx_crlf "$d/$c/$A"                 # a CRLF fork that merges
    fx_set_line "$d/$c/$B" 3 "beta local three"; fx_crlf "$d/$c/$B"                 # a CRLF fork that stays
    fx_set_line "$d/$c/$P" 10 "prompt local ten"                                     # a conflict
    fx_crlf "$d/$c/.gitignore"
    printf '# mirrors\r\nCLAUDE.md\r\n' > "$d/$c/.sumela/mirrors.conf"
    fx_commit "$d/$c" "CRLF forks, a CRLF .gitignore"
  done
  crs="$(tr -cd '\r' < "$d/c2/.gitignore" | wc -c | tr -d ' ')"
  for c in c1 c2; do
    log="$d/$c.log"
    if [ "$c" = c2 ]; then
      (cd "$d/$c" && PATH="$d/awk:$PATH" fx_env "${BASH:-bash}" "$UPDATER" --source "$up" --plan &&
       PATH="$d/awk:$PATH" fx_env "${BASH:-bash}" "$UPDATER" --source "$up" --apply-plan) < /dev/null > "$log" 2>&1; rc=$?
    else
      (cd "$d/$c" && fx_env "${BASH:-bash}" "$UPDATER" --source "$up" --plan &&
       fx_env "${BASH:-bash}" "$UPDATER" --source "$up" --apply-plan) < /dev/null > "$log" 2>&1; rc=$?
    fi
    expect_rc "t38 ($c): the conflict waits (exit 3)" 3 "$rc" "$log"
  done
  same "t38: under a text-mode awk the tree is the same" "$(worktree_id "$d/c1")" "$(worktree_id "$d/c2")"
  plan_rows "$d/c1" > "$d/c1.rows"; plan_rows "$d/c2" > "$d/c2.rows"
  same_bytes "t38: ... the plan's rows" "$d/c1.rows" "$d/c2.rows"
  same_bytes "t38: ... the .gitignore, CRLF lines and the added ones" "$d/c1/.gitignore" "$d/c2/.gitignore"
  same_bytes "t38: ... the CRLF fork it kept" "$d/c1/$B" "$d/c2/$B"
  same_bytes "t38: ... local-lines.tsv" "$(upg "$d/c1" local-lines.tsv)" "$(upg "$d/c2" local-lines.tsv)"
  # Its "# plan" line is each consumer's own fingerprint (their commits differ).
  for c in c1 c2; do LC_ALL=C grep -v '^# plan ' "$(upg "$d/$c" unresolved.tsv)" > "$d/$c.unresolved"; done
  same_bytes "t38: ... unresolved.tsv" "$d/c1.unresolved" "$d/c2.unresolved"
  for k in files merged kept removed partial_upgrade; do
    same "t38: ... the record's $k" "$(rec "$d/c1" "$k")" "$(rec "$d/c2" "$k")"
  done
  same "t38: the .gitignore keeps every CR it had" "$crs" "$(tr -cd '\r' < "$d/c2/.gitignore" | wc -c | tr -d ' ')"
  has_line "t38: ... and gains the missing line" "$d/c2/.gitignore" ".sumela/local.md"
}

# =============================================================================================
# R1-05 review: data safety, contract and portability
# =============================================================================================

# --- t39 ---------------------------------------------------------------------------------
t39_resolve_refuses_a_tree_without_the_upgrade() {
  local d="$WORK/t39" rc; local up="$d/up" c="$d/c"
  base_upstream "$up"
  fx_set_line "$up/$A" 10 "alpha upstream ten"; fx_set_line "$up/$G" 25 "gamma upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 10 "alpha local ten"; fx_commit "$c" fork
  fx_update "$c" "$up" "$d/l1" --plan; fx_update "$c" "$up" "$d/l2" --apply-plan; rc=$?
  expect_rc "t39: (setup) the conflict waits (exit 3)" 3 "$rc" "$d/l2"
  has_line "t39: (setup) the unforked file took the release's line" "$c/$G" "gamma upstream twenty-five"
  git -C "$c" checkout -q -- .                                                         # abandoned by hand
  fx_update "$c" "$up" "$d/l3" --resolve "$A" --take local; rc=$?
  expect_rc "t39: --resolve over a tree that lost the upgrade is refused (exit 2)" 2 "$rc" "$d/l3"
  log_has "t39: ... it names the file" "$d/l3" "apply      $G"
  log_has "t39: ... and the way on" "$d/l3" "Re-run --plan, then --apply-plan"
  same "t39: ... VERSION and the record stay partial" "0.19.0 true" "$(ver_of "$c") $(rec "$c" partial_upgrade)"
  in_list "t39: ... A still waits" "$(waiting "$c")" "$A"
  fx_update "$c" "$up" "$d/l4" --verify-applied; rc=$?
  expect_rc "t39: --verify-applied does not verify it (exit 3)" 3 "$rc" "$d/l4"
  fx_update "$c" "$up" "$d/l5" --plan
  fx_update "$c" "$up" "$d/l6" --resolve "$A" --take local; rc=$?
  expect_rc "t39: rows from a run of another plan are refused (exit 2)" 2 "$rc" "$d/l6"
  log_has "t39: ... it says which plan to apply" "$d/l6" "followed another plan"
  fx_update "$c" "$up" "$d/l7" --apply-plan; rc=$?
  expect_rc "t39: that plan applied: A waits (exit 3)" 3 "$rc" "$d/l7"
  fx_update "$c" "$up" "$d/l8" --resolve "$A" --take local; rc=$?
  expect_rc "t39: ... and the decision stamps (exit 0)" 0 "$rc" "$d/l8"
  fx_update "$c" "$up" "$d/l9" --verify-applied; rc=$?
  expect_rc "t39: verified (exit 0)" 0 "$rc" "$d/l9"
  git -C "$c" checkout -q -- "$G"
  fx_update "$c" "$up" "$d/l10" --verify-applied; rc=$?
  expect_rc "t39: an applied file reverted after the stamp fails the verify (exit 3)" 3 "$rc" "$d/l10"
  log_has "t39: ... named" "$d/l10" "no longer as the upgrade left it: $G (apply)"
}

# --- t40 ---------------------------------------------------------------------------------
t40_undo_after_stage_restores_the_index() {
  local d="$WORK/t40" rc; local up="$d/up" c="$d/c"
  base_upstream "$up"
  fx_set_line "$up/$G" 25 "gamma upstream twenty-five"; fx_set_line "$up/$B" 25 "beta upstream twenty-five"
  mkdir -p "$up/.sumela/skills/delta"; fx_lines delta 30 > "$up/$D"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$B" 3 "beta staged before the run"; git -C "$c" add -- "$B"            # yours, staged
  git -C "$c" status --porcelain > "$d/status.before"; git -C "$c" ls-files -s > "$d/index.before"
  fx_update "$c" "$up" "$d/l1" --plan; fx_update "$c" "$up" "$d/l2" --apply-plan; rc=$?
  expect_rc "t40: (setup) the upgrade completes" 0 "$rc" "$d/l2"
  fx_update "$c" "$up" "$d/l3" --stage; rc=$?
  expect_rc "t40: (setup) --stage" 0 "$rc" "$d/l3"
  fx_update "$c" "$up" "$d/l4" --undo-plan; rc=$?
  expect_rc "t40: --undo-plan after --stage exits 0" 0 "$rc" "$d/l4"
  git -C "$c" status --porcelain > "$d/status.after"; git -C "$c" ls-files -s > "$d/index.after"
  same_bytes "t40: git status is what it was before the run" "$d/status.before" "$d/status.after"
  same_bytes "t40: ... and so is the index, your staged change included" "$d/index.before" "$d/index.after"
  has_line "t40: your staged line is in the working copy too" "$c/$B" "beta staged before the run"
}

# --- t41 ---------------------------------------------------------------------------------
t41_undo_keeps_edits_made_after_the_run() {
  local d="$WORK/t41" rc; local up="$d/up" c="$d/c"
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; mkdir -p "$up/.sumela/skills/delta"; fx_lines delta 30 > "$up/$D"
  fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 3 "alpha local three"; fx_commit "$c" fork
  fx_update "$c" "$up" "$d/l1" --plan; fx_update "$c" "$up" "$d/l2" --apply-plan
  fx_set_line "$c/$A" 15 "alpha edited after the upgrade"; fx_set_line "$c/$D" 2 "delta notes of yours"
  cp "$c/$A" "$d/alpha.after"; cp "$c/$D" "$d/delta.after"
  fx_update "$c" "$up" "$d/l3" --undo-plan; rc=$?
  expect_rc "t41: --undo-plan exits 0" 0 "$rc" "$d/l3"
  lacks_line "t41: the merged file is as before the run" "$c/$A" "alpha upstream twenty-five"
  has_line "t41: ... its fork line included" "$c/$A" "alpha local three"
  absent "t41: the file the run added is gone" "$c/$D"
  same_bytes "t41: your later edit of the merged file is in .sumela/.upgrade/undone/" "$d/alpha.after" "$(upg "$c" "undone/$A")"
  same_bytes "t41: ... and your notes in the added file" "$d/delta.after" "$(upg "$c" "undone/$D")"
  log_has "t41: the run says where they are" "$d/l3" "moved to .sumela/.upgrade/undone/"
}

# --- t42 ---------------------------------------------------------------------------------
t42_undo_outside_git_stops_at_the_last_finished_run() {
  local d="$WORK/t42" rc; local up="$d/up" c="$d/c"
  base_upstream "$up"
  fx_set_line "$up/$G" 25 "gamma upstream twenty-five"; mkdir -p "$up/.sumela/skills/delta"; fx_lines delta 30 > "$up/$D"
  fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0; rm -rf "$c/.git"                                        # an install outside git
  fx_update "$c" "$up" "$d/l1" --plan; fx_update "$c" "$up" "$d/l2" --apply-plan; rc=$?
  expect_rc "t42: (setup) v0.20.0 is installed" 0 "$rc" "$d/l2"
  fx_set_line "$c/$D" 2 "delta notes of yours"; cp "$c/$D" "$d/delta.notes"
  fx_set_line "$up/$B" 25 "beta upstream twenty-five"; fx_release "$up" 0.21.0
  fx_update "$c" "$up" "$d/l3" --plan; fx_update "$c" "$up" "$d/l4" --apply-plan; rc=$?
  expect_rc "t42: (setup) v0.21.0 is installed" 0 "$rc" "$d/l4"
  fx_update "$c" "$up" "$d/l5" --undo-plan; rc=$?
  expect_rc "t42: --undo-plan exits 0" 0 "$rc" "$d/l5"
  same "t42: it undoes the last run only: VERSION is 0.20.0" 0.20.0 "$(ver_of "$c")"
  same_bytes "t42: the file v0.20.0 added stays, with your notes" "$d/delta.notes" "$c/$D"
  lacks_line "t42: v0.21.0's change is gone" "$c/$B" "beta upstream twenty-five"
  has_line "t42: v0.20.0's stays" "$c/$G" "gamma upstream twenty-five"
}

# --- t43 ---------------------------------------------------------------------------------
# fp_of <install> <body> <source commit> <base commit>: the plan fingerprint as update.sh computes it
# for an install with no record: a hand-made plan can carry a fresh one.
fp_of() {
  local c="$1" body="$2" h
  h="$(git -C "$c" rev-parse -q --verify HEAD 2>/dev/null || echo -)"
  { printf '%s\n' .sumela/VERSION .gitignore .sumela/.upgrade/decisions.tsv
    LC_ALL=C awk -F '\t' '/^#/ || $1 == "gitignore" { next } { print $2 } $1 == "merge" { print ".sumela/.upgrade/" $2 ".merged" }' "$body"
  } > "$body.paths"
  mkdir -p "$body.hb"
  { printf 'src %s\nbase %s\nhead %s\nrecord    false\n' "$3" "$4" "$h"
    (cd "$c" && _sumela_rec_blobs "$c" "$body.hb" "$body.paths"); cat "$body"; } | git -C "$c" hash-object --stdin
}
t43_forged_plan_rows_are_refused() {
  local d="$WORK/t43" rc pt row src base i=0; local up="$d/up" c="$d/c" M=.sumela/skills/mine/SKILL.md
  base_upstream "$up"; fx_set_line "$up/$G" 25 "gamma upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  mkdir -p "$c/.sumela/skills/mine"; echo "a skill of yours" > "$c/$M"; fx_commit "$c" "a skill of yours"
  echo "outside the install" > "$d/outside.txt"
  src="$(git -C "$up" rev-parse 'v0.20.0^{commit}')"; base="$(git -C "$up" rev-parse 'v0.19.0^{commit}')"
  fx_update "$c" "$up" "$d/l0" --plan
  pt="$(upg "$c" plan.tsv)"
  LC_ALL=C grep -v '^# fingerprint ' "$pt" > "$d/body"
  { cat "$d/body"; printf '# fingerprint %s\n' "$(fp_of "$c" "$d/body" "$src" "$base")"; } > "$pt"
  fx_update "$c" "$up" "$d/l1" --plan-check; rc=$?
  expect_rc "t43: (setup) a plan fingerprinted again by hand checks (exit 0)" 0 "$rc" "$d/l1"
  for row in "remove${TAB}AGENTS.md" "remove${TAB}../outside.txt" "remove${TAB}$M" "apply${TAB}AGENTS.md" \
             "gitignore${TAB}*"; do
    i=$((i + 1))
    { cat "$d/body"; printf '%s\t-\t-\t0\t1\n' "$row"; } > "$d/body.$i"
    { cat "$d/body.$i"; printf '# fingerprint %s\n' "$(fp_of "$c" "$d/body.$i" "$src" "$base")"; } > "$pt"
    fx_update "$c" "$up" "$d/l2.$i" --plan-check; rc=$?
    expect_rc "t43: a hand-made row '$(printf '%s' "$row" | tr '\t' ' ')' fails --plan-check (exit 4)" 4 "$rc" "$d/l2.$i"
    log_has "t43: ... named" "$d/l2.$i" "holds a row no plan of this updater holds"
    fx_update "$c" "$up" "$d/l3.$i" --apply-plan; rc=$?
    expect_rc "t43: ... and --apply-plan (exit 4)" 4 "$rc" "$d/l3.$i"
  done
  exists "t43: the overlay file is there" "$c/AGENTS.md"
  exists "t43: ... the file outside the install" "$d/outside.txt"
  exists "t43: ... your skill" "$c/$M"
  same "t43: nothing was written: VERSION, git status" "0.19.0" "$(ver_of "$c")$(git -C "$c" status --porcelain)"
  printf '# head %s\ncreated\t../outside.txt\t-\n' "$(git -C "$c" rev-parse HEAD)" > "$(upg "$c" applied.tsv)"
  fx_update "$c" "$up" "$d/l4" --undo-plan; rc=$?
  expect_rc "t43: an applied.tsv naming a path no run writes: --undo-plan refuses (exit 1)" 1 "$rc" "$d/l4"
  exists "t43: ... the file outside the install is untouched" "$d/outside.txt"
  fx_update "$c" "$up" "$d/l5" --stage; rc=$?
  expect_rc "t43: ... and --stage refuses (exit 1)" 1 "$rc" "$d/l5"
}

# --- t44 ---------------------------------------------------------------------------------
t44_undo_refuses_without_its_copies() {
  local d="$WORK/t44" rc; local up="$d/up" c="$d/c"
  base_upstream "$up"; fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 3 "alpha uncommitted local three"                                   # an uncommitted fork
  fx_update "$c" "$up" "$d/l1" --plan; fx_update "$c" "$up" "$d/l2" --apply-plan; rc=$?
  expect_rc "t44: (setup) the upgrade completes" 0 "$rc" "$d/l2"
  cp "$c/$A" "$d/alpha.after"
  rm -rf "$(upg "$c" undo)"
  fx_update "$c" "$up" "$d/l3" --undo-plan; rc=$?
  expect_rc "t44: copies from before the run are gone: --undo-plan refuses (exit 1)" 1 "$rc" "$d/l3"
  log_has "t44: ... and says so" "$d/l3" "is gone: nothing was undone"
  same_bytes "t44: ... the fork, with its uncommitted line, is untouched" "$d/alpha.after" "$c/$A"
  same "t44: ... VERSION too" 0.20.0 "$(ver_of "$c")"
}

# --- t45 ---------------------------------------------------------------------------------
t45_stale_temp_files_are_swept() {
  local d="$WORK/t45" rc; local up="$d/up" c="$d/c"
  base_upstream "$up"; fx_set_line "$up/$G" 25 "gamma upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  echo cut > "$c/$B.sumela-tmp.999999"; echo cut > "$c/scripts/tool.sh.sumela-tmp.999999"   # a process long gone
  fx_update "$c" "$up" "$d/log" --yes; rc=$?
  expect_rc "t45: exit 0" 0 "$rc" "$d/log"
  absent "t45: a temporary file an interrupted write left under .sumela/ is removed" "$c/$B.sumela-tmp.999999"
  absent "t45: ... and under scripts/" "$c/scripts/tool.sh.sumela-tmp.999999"
  log_has "t45: ... named" "$d/log" "an interrupted write left it"
}

# --- t46 ---------------------------------------------------------------------------------
t46_symlinked_core_dir_is_never_written() {
  local d="$WORK/t46" rc; local up="$d/up" c="$d/c"
  if is_windows; then skip "t46: symbolic links on Windows"; return 0; fi
  base_upstream "$up"; fx_set_line "$up/$G" 25 "gamma upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  mkdir -p "$d/shared"; mv "$c/.sumela/skills/gamma" "$d/shared/gamma"; ln -s "$d/shared/gamma" "$c/.sumela/skills/gamma"
  fx_commit "$c" "gamma shared with other checkouts"
  cp "$d/shared/gamma/SKILL.md" "$d/shared.before"
  fx_update "$c" "$up" "$d/l1" --plan
  same "t46: a row under a directory linked out of the install is review" review "$(plan_action "$c" "$G")"
  fx_update "$c" "$up" "$d/l2" --apply-plan; rc=$?
  expect_rc "t46: it waits (exit 3)" 3 "$rc" "$d/l2"
  same_bytes "t46: the shared file is untouched" "$d/shared.before" "$d/shared/gamma/SKILL.md"
  fx_update "$c" "$up" "$d/l3" --resolve "$G" --take theirs --confirm-path "$G"; rc=$?
  expect_rc "t46: even --take theirs never writes through the link (exit 1)" 1 "$rc" "$d/l3"
  same_bytes "t46: ... the shared file is still untouched" "$d/shared.before" "$d/shared/gamma/SKILL.md"
}

# --- t47 ---------------------------------------------------------------------------------
crlf_python_shim() {  # <dir>: a python3 whose output lines end in CR LF, as Python's do on Windows
  local real; real="$(command -v python3)" || return 1
  mkdir -p "$1" || return 1
  { printf '#!/usr/bin/env bash\nreal=%q\n' "$real"
    cat <<'EOF'
"$real" "$@" 2>&1 | LC_ALL=C awk -v BINMODE=3 '{ sub(/\r$/, ""); printf "%s\r\n", $0 }'
exit "${PIPESTATUS[0]}"
EOF
  } > "$1/python3" && chmod 755 "$1/python3"
}
t47_shared_rules_sync_is_undone() {
  if ! command -v python3 >/dev/null 2>&1; then skip "t47: sync-shared-rules.py needs python3"; return 0; fi
  shared_rule_sync_is_undone "$WORK/t47" t47
  # Python on Windows ends each line in CR LF: the rule its --check names is still recorded.
  crlf_python_shim "$WORK/t47crlf/bin" || { bad "t47: (setup) a python3 that ends its lines in CR LF"; return 0; }
  PATH="$WORK/t47crlf/bin:$PATH" shared_rule_sync_is_undone "$WORK/t47crlf" "t47 (python3 output in CR LF)"
}
shared_rule_sync_is_undone() {  # <dir> <label>
  local d="$1" t="$2" rc; local up="$1/up" c="$1/c" O=.sumela/rules/org.md
  fx_upstream "$up"; cp "$REPO_ROOT/scripts/sync-shared-rules.py" "$up/scripts/"; fx_release "$up" 0.19.0
  fx_set_line "$up/$G" 25 "gamma upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  mkdir -p "$c/.sumela-shared/rules"; printf '# Org rule\nthe org line\n' > "$c/.sumela-shared/rules/org.md"
  printf '# Org rule\nthe org line\na line this install added\n' > "$c/$O"                 # a synced rule, edited here
  fx_commit "$c" "an org-shared rule, edited here"; cp "$c/$O" "$d/org.before"
  fx_update "$c" "$up" "$d/l1" --yes; rc=$?
  expect_rc "$t: exit 0" 0 "$rc" "$d/l1"
  lacks_line "$t: (setup) --yes synced the shared rule over the local edit" "$c/$O" "a line this install added"
  if LC_ALL=C grep -q "^tracked${TAB}$O${TAB}" "$(upg "$c" applied.tsv)"; then ok "$t: the synced rule is in the manifest"
  else bad "$t: the synced rule is in the manifest"; fi
  fx_update "$c" "$up" "$d/l2" --undo-plan; rc=$?
  expect_rc "$t: --undo-plan exits 0" 0 "$rc" "$d/l2"
  same_bytes "$t: the local edit of the synced rule is back" "$d/org.before" "$c/$O"
}

# --- t48 ---------------------------------------------------------------------------------
t48_stage_never_stages_what_the_run_left_alone() {
  local d="$WORK/t48" rc; local up="$d/up" c="$d/c" R2=.sumela/SKILL_REGISTRY.md
  fx_upstream "$up"
  printf '#!/usr/bin/env bash\necho "sumela-registry-parity: 1 checked, 0 out of parity (0 drift, 0 attention, 0 unparseable), 0 skipped"\n' \
    > "$up/scripts/sumela-registry-parity.sh"
  fx_release "$up" 0.19.0; fx_set_line "$up/$G" 25 "gamma upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  echo "a registry entry in progress" >> "$c/$R2"                                          # uncommitted, not for this commit
  fx_update "$c" "$up" "$d/l1" --yes; rc=$?
  expect_rc "t48: (setup) the upgrade completes" 0 "$rc" "$d/l1"
  fx_update "$c" "$up" "$d/l2" --stage; rc=$?
  expect_rc "t48: --stage exits 0" 0 "$rc" "$d/l2"
  not_in_list "t48: the registry the parity sync left alone is not staged" "$(git -C "$c" diff --cached --name-only)" "$R2"
  in_list "t48: ... your edit stays unstaged" "$(git -C "$c" diff --name-only)" "$R2"
  in_list "t48: the upgrade's own file is staged" "$(git -C "$c" diff --cached --name-only)" "$G"
}

# --- t49 ---------------------------------------------------------------------------------
t49_cut_before_the_stamp_is_no_older_updater_pass() {
  local d="$WORK/t49" rc; local up="$d/up" c="$d/c" shim="$d/shim"
  if is_windows; then skip "t49: signals to a Git Bash process"; return 0; fi
  base_upstream "$up"; fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  # A date that stops the updater: the record write is the only caller.
  mkdir -p "$shim" "$d/tmp"; printf '#!/bin/sh\nkill -9 "$PPID"\nexit 1\n' > "$shim/date"; chmod 755 "$shim/date"
  (cd "$c" && PATH="$shim:$PATH" TMPDIR="$d/tmp" fx_env "${BASH:-bash}" "$UPDATER" --source "$up" --yes) < /dev/null > "$d/l1" 2>&1; rc=$?
  if [ "$rc" -ne 0 ]; then ok "t49: (setup) the run was cut (exit $rc)"; else bad "t49: (setup) the run was cut"; fi
  same "t49: VERSION is never ahead of a record that vouches for it" 0.19.0 "$(ver_of "$c")"
  fx_update "$c" "$up" "$d/l2" --plan; rc=$?
  expect_rc "t49: the next --plan exits 0" 0 "$rc" "$d/l2"
  log_lacks "t49: ... with no alarm about an older updater's pass" "$d/l2" "older updater"
}

# --- t50 ---------------------------------------------------------------------------------
t50_resolve_guards_merged_drop_and_retag() {
  local d="$WORK/t50" rc tag; local up="$d/up" c="$d/c" m
  base_upstream "$up"
  fx_set_line "$up/$A" 10 "alpha upstream ten"; rm -rf "$up/.sumela/skills/gamma"; mkdir -p "$up/scripts/lib"
  printf '0.20.0\t%s\t%s\n' "$G" "$B" > "$up/scripts/lib/sumela-removed-files.list"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 10 "alpha local ten"; fx_set_line "$c/$G" 3 "gamma local three"; fx_commit "$c" forks
  fx_update "$c" "$up" "$d/l1" --plan; fx_update "$c" "$up" "$d/l2" --apply-plan; rc=$?
  expect_rc "t50: (setup) a conflict and a carry row wait (exit 3)" 3 "$rc" "$d/l2"
  m="$(upg "$c" "$A.merge")"; cp "$up/$A" "$m"; fx_set_line "$m" 10 "alpha both ten"           # the merge, resolved
  fx_set_line "$c/$A" 20 "alpha edited after the plan"
  fx_update "$c" "$up" "$d/l3" --resolve "$A" --take merged; rc=$?
  expect_rc "t50: merged over a file changed since --plan is refused (exit 2)" 2 "$rc" "$d/l3"
  has_line "t50: ... the change stays" "$c/$A" "alpha edited after the plan"
  fx_update "$c" "$up" "$d/l4" --resolve "$G" --take drop; rc=$?
  expect_rc "t50: drop without --confirm-path is refused (exit 2)" 2 "$rc" "$d/l4"
  exists "t50: ... the file stays" "$c/$G"
  tag="$(git -C "$up" rev-parse v0.20.0)"
  git -C "$up" commit -q --allow-empty -m "a rebuild" && git -C "$up" tag -f v0.20.0 >/dev/null
  fx_update "$c" "$up" "$d/l5" --resolve "$G" --take keep; rc=$?
  expect_rc "t50: a release re-tagged since --plan is refused (exit 2)" 2 "$rc" "$d/l5"
  log_has "t50: ... and says so" "$d/l5" "not the one the plan was made from"
  git -C "$up" tag -f v0.20.0 "$tag" >/dev/null
  fx_set_line "$c/$A" 20 "alpha line 20"
  fx_update "$c" "$up" "$d/l6" --resolve "$A" --take merged; rc=$?
  expect_rc "t50: merged over the file as the plan saw it (exit 3)" 3 "$rc" "$d/l6"
  fx_update "$c" "$up" "$d/l7" --resolve "$G" --take drop --confirm-path "$G"; rc=$?
  expect_rc "t50: drop with the path typed back stamps (exit 0)" 0 "$rc" "$d/l7"
  absent "t50: ... the orphan is gone" "$c/$G"
}

# --- t51 ---------------------------------------------------------------------------------
t51_recover_forks_leaves_a_fork_you_replaced() {
  local d="$WORK/t51" rc; local up="$d/up" c="$d/c" r
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_set_line "$up/$B" 25 "beta upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 3 "alpha local three"; fx_set_line "$c/$B" 3 "beta local three"; fx_commit "$c" forks
  fx_old_updater_pass "$c" "$up" v0.20.0 "$A" "$B"; fx_commit "$c" "upgrade to v0.20.0"
  r="$c/.sumela/.last-update.json"
  fx_record_v2 "$c" 0.20.0 "$(git -C "$up" rev-parse v0.20.0)"
  sed "s#\"theirs_over_fork\": \[\]#\"theirs_over_fork\": [\"$B\"]#" "$r" > "$d/rec" && cp "$d/rec" "$r"
  same "t51: (setup) the record says you took upstream's copy of B" "$B" "$(rec "$c" theirs_over_fork)"
  fx_update "$c" "$up" "$d/l1" --recover-forks; rc=$?
  expect_rc "t51: --recover-forks plans (exit 0)" 0 "$rc" "$d/l1"
  same "t51: A's fork is merged back" merge "$(plan_action "$c" "$A")"
  same "t51: B, replaced on purpose, is left out" "" "$(plan_action "$c" "$B")"
  log_has "t51: ... and the run says so" "$d/l1" "Left out, as you took upstream's copy on purpose"
}

# --- t52 ---------------------------------------------------------------------------------
t52_verify_after_a_decision_on_an_edited_file() {
  local d="$WORK/t52" rc; local up="$d/up" c="$d/c"
  base_upstream "$up"; fx_set_line "$up/$A" 10 "alpha upstream ten"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 10 "alpha local ten"; fx_commit "$c" fork
  fx_update "$c" "$up" "$d/l1" --plan; fx_update "$c" "$up" "$d/l2" --apply-plan
  fx_set_line "$c/$A" 10 "alpha local ten and upstream ten, combined by hand"
  fx_update "$c" "$up" "$d/l3" --resolve "$A" --take local; rc=$?
  expect_rc "t52: (setup) the decision stamps" 0 "$rc" "$d/l3"
  fx_update "$c" "$up" "$d/l4" --verify-applied; rc=$?
  expect_rc "t52: a file combined by hand, then kept, verifies (exit 0)" 0 "$rc" "$d/l4"
  log_has "t52: ... with the counts" "$d/l4" "verified: upgrade complete 0.20.0; 1 kept unchanged"
  echo "a line after the decision" >> "$c/$A"
  fx_update "$c" "$up" "$d/l5" --verify-applied; rc=$?
  expect_rc "t52: a change after the decision fails it (exit 3)" 3 "$rc" "$d/l5"
  log_has "t52: ... named" "$d/l5" "changed since the upgrade: $A (kept: conflict:local)"
}

# --- t53 ---------------------------------------------------------------------------------
t53_head_moves_mid_upgrade() {
  local d="$WORK/t53" rc c; local up="$d/up"
  base_upstream "$up"; fx_set_line "$up/$A" 10 "alpha upstream ten"; fx_set_line "$up/$G" 25 "gamma upstream twenty-five"
  fx_release "$up" 0.20.0
  for c in "$d/c1" "$d/c2"; do
    fx_consumer "$c" "$up" v0.19.0
    fx_set_line "$c/$A" 10 "alpha local ten"; fx_commit "$c" fork
    fx_set_line "$c/$G" 3 "gamma uncommitted edit"                                       # merged by the run
    fx_update "$c" "$up" "$c.l1" --plan; fx_update "$c" "$up" "$c.l2" --apply-plan
    echo "a note" > "$c/NOTES.md"; git -C "$c" add NOTES.md; git -C "$c" commit -qm "unrelated work, committed meanwhile"
    fx_update "$c" "$up" "$c.l3" --resolve "$A" --take local; rc=$?
    expect_rc "t53 ($(basename "$c")): the decision after an unrelated commit stamps (exit 0)" 0 "$rc" "$c.l3"
  done
  fx_update "$d/c1" "$up" "$d/l4" --stage; rc=$?
  expect_rc "t53: --stage exits 0" 0 "$rc" "$d/l4"
  in_list "t53: the merge written before the commit is staged" "$(git -C "$d/c1" diff --cached --name-only)" "$G"
  in_list "t53: ... and VERSION" "$(git -C "$d/c1" diff --cached --name-only)" .sumela/VERSION
  fx_update "$d/c2" "$up" "$d/l5" --undo-plan; rc=$?
  expect_rc "t53: --undo-plan exits 0" 0 "$rc" "$d/l5"
  has_line "t53: the merged file is back, your uncommitted edit included" "$d/c2/$G" "gamma uncommitted edit"
  lacks_line "t53: ... without the release's line" "$d/c2/$G" "gamma upstream twenty-five"
  same "t53: VERSION is back" 0.19.0 "$(ver_of "$d/c2")"
  exists "t53: the unrelated commit is untouched" "$d/c2/NOTES.md"
}

# --- t54 ---------------------------------------------------------------------------------
t54_stage_sets_the_executable_bit_without_filemode() {
  local d="$WORK/t54" rc; local up="$d/up" c="$d/c" N=scripts/new-tool.sh
  base_upstream "$up"; { echo '#!/usr/bin/env bash'; echo 'echo new'; } > "$up/$N"; fx_exec "$up" "$N"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0; git -C "$c" config core.fileMode false                 # as Git for Windows sets it
  fx_update "$c" "$up" "$d/l1" --plan; fx_update "$c" "$up" "$d/l2" --apply-plan; rc=$?
  expect_rc "t54: (setup) the upgrade completes" 0 "$rc" "$d/l2"
  chmod 644 "$c/$N"                                                                         # no bit in a Windows working tree
  fx_update "$c" "$up" "$d/l3" --stage; rc=$?
  expect_rc "t54: --stage exits 0" 0 "$rc" "$d/l3"
  same "t54: the new script is staged executable, as the release ships it" 100755 "$(git -C "$c" ls-files -s -- "$N" | cut -d' ' -f1)"
}

# --- t55 ---------------------------------------------------------------------------------
t55_resolve_without_source_takes_the_target_release() {
  local d="$WORK/t55" rc; local up="$d/up" c="$d/c" src="$d/src" shim="$d/bin"
  if is_windows; then skip "t55: a file:// URL to an MSYS path"; return 0; fi
  base_upstream "$up"; fx_set_line "$up/$A" 10 "alpha upstream ten"; fx_release "$up" 0.20.0
  fx_set_line "$up/$B" 25 "beta upstream twenty-five"; fx_release "$up" 0.21.0
  git clone -q "$up" "$src" && git -C "$src" checkout -q v0.20.0                         # a checkout of v0.20.0
  fx_consumer "$c" "$up" v0.19.0; fx_set_line "$c/$A" 10 "alpha local ten"; fx_commit "$c" fork
  fx_update "$c" "$src" "$d/l1" --plan; fx_update "$c" "$src" "$d/l2" --apply-plan; rc=$?
  expect_rc "t55: (setup) the conflict waits for v0.20.0 (exit 3)" 3 "$rc" "$d/l2"
  git_shim "$shim"
  (cd "$c" && PATH="$shim:$PATH" fx_env "${BASH:-bash}" "$UPDATER" --repo "file://$up" --resolve "$A" --take local) \
    < /dev/null > "$d/l3" 2>&1; rc=$?
  expect_rc "t55: --resolve without --source, while v0.21.0 is out, finishes v0.20.0 (exit 0)" 0 "$rc" "$d/l3"
  log_has "t55: ... from a clone of the release the rows wait for" "$d/l3" "Cloning file://$up at v0.20.0"
  same "t55: VERSION is 0.20.0" 0.20.0 "$(ver_of "$c")"
}

# --- t56 ---------------------------------------------------------------------------------
parity_stub() {  # <file>: --check reports one drifted entry, then its fixer; --sync appends to the registry
  cat > "$1" <<'EOF'
#!/usr/bin/env bash
case "${1:-}" in
  --check) echo "  drift: alpha"
           echo "sumela-registry-parity: 3 checked, 1 out of parity (1 drift, 0 attention, 0 unparseable), 0 skipped"
           echo "fix: bash scripts/sumela-registry-parity.sh --sync"; exit 1 ;;
  --sync)  echo "synced alpha" >> .sumela/SKILL_REGISTRY.md
           echo "sumela-registry-parity: 3 checked, 1 synced, 0 out of parity (0 drift, 0 attention, 0 unparseable), 0 skipped" ;;
esac
EOF
  chmod 755 "$1"
}
t56_registry_parity_per_mode() {
  local d="$WORK/t56" rc; local up="$d/up" R2=.sumela/SKILL_REGISTRY.md
  fx_upstream "$up"; parity_stub "$up/scripts/sumela-registry-parity.sh"
  printf '*.sh text eol=lf\n' > "$up/.gitattributes"                                     # as the framework pins its scripts
  fx_release "$up" 0.19.0
  fx_set_line "$up/$G" 25 "gamma upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$d/c1" "$up" v0.19.0; fx_consumer "$d/c2" "$up" v0.19.0
  fx_update "$d/c1" "$up" "$d/l1" --plan
  log_has "t56: --plan shows the parity summary, not the fixer line" "$d/l1" \
    "Registry parity now: 3 checked, 1 out of parity (1 drift, 0 attention, 0 unparseable), 0 skipped."
  fx_update "$d/c1" "$up" "$d/l2" --apply-plan; rc=$?
  expect_rc "t56: --apply-plan exits 0" 0 "$rc" "$d/l2"
  log_has "t56: ... reports the summary" "$d/l2" "Registry parity: 3 checked, 1 out of parity"
  lacks_line "t56: ... and never syncs" "$d/c1/$R2" "synced alpha"
  fx_update "$d/c2" "$up" "$d/l3" --yes; rc=$?
  expect_rc "t56: --yes exits 0" 0 "$rc" "$d/l3"
  has_line "t56: ... and syncs" "$d/c2/$R2" "synced alpha"
  fx_update "$d/c2" "$up" "$d/l4" --stage
  in_list "t56: ... the synced registry is staged with the upgrade" "$(git -C "$d/c2" diff --cached --name-only)" "$R2"
}

# --- t57 ---------------------------------------------------------------------------------
t57_rollback_through_the_plan() {
  local d="$WORK/t57" rc; local up="$d/up" c="$d/c"
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; mkdir -p "$up/.sumela/skills/delta"; fx_lines delta 30 > "$up/$D"
  fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.20.0; fx_set_line "$c/$A" 3 "alpha local three"; fx_commit "$c" fork
  fx_record_v2 "$c" 0.20.0 "$(git -C "$up" rev-parse v0.20.0)" "$D"
  fx_update "$c" "$up" "$d/l1" --rollback-to 0.19.0 --plan; rc=$?
  expect_rc "t57: --rollback-to --plan exits 0" 0 "$rc" "$d/l1"
  same "t57: the plan says so" "0.19.0" "$(sed -n 's/^# rollback //p' "$(upg "$c" plan.tsv)")"
  fx_update "$c" "$up" "$d/l2" --plan-check; rc=$?
  expect_rc "t57: ... and checks (exit 0)" 0 "$rc" "$d/l2"
  fx_update "$c" "$up" "$d/l3" --rollback-to 0.18.0 --apply-plan; rc=$?
  expect_rc "t57: another --rollback-to is refused (exit 4)" 4 "$rc" "$d/l3"
  log_has "t57: ... naming both" "$d/l3" "The plan is a rollback to v0.19.0, not --rollback-to 0.18.0"
  fx_update "$c" "$up" "$d/l4" --apply-plan; rc=$?
  expect_rc "t57: --apply-plan rolls back (exit 0)" 0 "$rc" "$d/l4"
  same "t57: VERSION is 0.19.0" 0.19.0 "$(ver_of "$c")"
  absent "t57: the file only v0.20.0 ships is gone" "$c/$D"
  has_line "t57: the fork keeps its line" "$c/$A" "alpha local three"
  lacks_line "t57: ... without v0.20.0's" "$c/$A" "alpha upstream twenty-five"
  fx_update "$c" "$up" "$d/l5" --verify-applied; rc=$?
  expect_rc "t57: the rollback verifies (exit 0)" 0 "$rc" "$d/l5"
}

# --- t58 ---------------------------------------------------------------------------------
t58_plan_on_a_current_install() {
  local d="$WORK/t58" rc; local up="$d/up" c="$d/c"
  base_upstream "$up"; fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.20.0                                # a worktree of a base that has the release: no record
  fx_update "$c" "$up" "$d/l1" --plan; rc=$?
  expect_rc "t58: --plan on a current install exits 0" 0 "$rc" "$d/l1"
  log_has "t58: ... says so" "$d/l1" "Already on core version 0.20.0"
  fx_update "$c" "$up" "$d/l2" --plan-check; rc=$?
  expect_rc "t58: --plan-check holds (exit 0)" 0 "$rc" "$d/l2"
  log_has "t58: ... with no change" "$d/l2" "plan ok: no change"
  fx_update "$c" "$up" "$d/l3" --apply-plan; rc=$?
  expect_rc "t58: --apply-plan exits 0" 0 "$rc" "$d/l3"
  fx_update "$c" "$up" "$d/l4" --verify-applied; rc=$?
  expect_rc "t58: --verify-applied exits 0" 0 "$rc" "$d/l4"
  same "t58: no file of the install changed" "" "$(git -C "$c" status --porcelain)"
}

# --- t19b --------------------------------------------------------------------------------
t19b_plan_output_stays_small_with_many_warnings() {
  local d="$WORK/t19b" rc i n s; local up="$d/up" c="$d/c"
  fx_upstream "$up"
  i=1; while [ "$i" -le 25 ]; do
    s=".sumela/skills/a-skill-with-a-rather-long-name-$i/SKILL.md"; mkdir -p "$(dirname "$up/$s")"; fx_lines "s$i" 30 > "$up/$s"; i=$((i + 1))
  done
  fx_release "$up" 0.19.0
  mkdir -p "$up/scripts/lib"; : > "$up/scripts/lib/sumela-removed-files.list"
  i=1; while [ "$i" -le 25 ]; do
    fx_set_line "$up/.sumela/skills/a-skill-with-a-rather-long-name-$i/SKILL.md" 25 "s$i upstream twenty-five"
    printf '0.20.0\tsomewhere/outside/the/core/paths/a-file-with-a-long-name-%s.md\t-\n' "$i" >> "$up/scripts/lib/sumela-removed-files.list"
    i=$((i + 1))
  done
  fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  set --; i=1; while [ "$i" -le 25 ]; do set -- "$@" ".sumela/skills/a-skill-with-a-rather-long-name-$i/SKILL.md"; i=$((i + 1)); done
  fx_old_updater_pass "$c" "$up" v0.20.0 "$@"                             # an older updater's pass, uncommitted ...
  for s in "$@"; do fx_set_line "$c/$s" 15 "an edit on top of that pass"; done       # ... and your edits on top
  fx_update "$c" "$up" "$d/log" --plan; rc=$?
  expect_rc "t19b: --plan exits 0" 0 "$rc" "$d/log"
  n="$(wc -c < "$d/log" | tr -d ' ')"
  if [ "$n" -le 2048 ]; then ok "t19b: the whole output is $n bytes, at most 2048"; else bad "t19b: the whole output is $n bytes, over 2048"; tail_log "$d/log"; fi
  same "t19b: every afterpass row is in plan.tsv" 25 "$(count_action "$c" review)"
  same "t19b: every warning is in notes.txt" 25 "$(LC_ALL=C grep -c 'row skipped' "$(upg "$c" notes.txt)")"
  log_has "t19b: the summary points to them" "$d/log" "25 warning(s), all in .sumela/.upgrade/notes.txt"
}

# --- t59 ---------------------------------------------------------------------------------
t59_install_path_with_a_quote() {
  local d="$WORK/t59" rc; local q="$WORK/t59/O'Neil's projects" shim="$WORK/t59/bin"
  base_upstream "$q/up"; fx_set_line "$q/up/$A" 25 "alpha upstream twenty-five"; fx_release "$q/up" 0.20.0
  fx_consumer "$q/c" "$q/up" v0.19.0
  if is_windows; then
    (cd "$q/c" && fx_env "${BASH:-bash}" "$UPDATER" --source "$q/up" --plan) < /dev/null > "$d/l1" 2>&1; rc=$?
  else
    # Git Bash hands native git a /c/... path only through MSYS's conversion, which skips an argument
    # holding a quote: the updater asks cygpath for the C:/ form. Here a cygpath that logs.
    mkdir -p "$shim"
    printf '#!/bin/sh\necho "$*" >> "%s/cygpath.log"\nfor a; do p="$a"; done\nprintf "%%s\\n" "$p"\n' "$d" > "$shim/cygpath"; chmod 755 "$shim/cygpath"
    (cd "$q/c" && PATH="$shim:$PATH" fx_env "${BASH:-bash}" "$UPDATER" --source "$q/up" --plan) < /dev/null > "$d/l1" 2>&1; rc=$?
    has_line "t59: the install's path goes through cygpath -m" "$d/cygpath.log" "-m -- $q/c"
    has_line "t59: ... and the source's" "$d/cygpath.log" "-m -- $q/up"
  fi
  expect_rc "t59: --plan in a path holding a quote exits 0" 0 "$rc" "$d/l1"
  log_lacks "t59: ... with merging on (git reads the install)" "$d/l1" "merging disabled"
  fx_update "$q/c" "$q/up" "$d/l2" --apply-plan; rc=$?
  expect_rc "t59: --apply-plan exits 0" 0 "$rc" "$d/l2"
  same "t59: VERSION is 0.20.0" 0.20.0 "$(ver_of "$q/c")"
}

# --- t60 ---------------------------------------------------------------------------------
t60_executable_bit_without_filemode() {
  local d="$WORK/t60" rc; local up="$d/up" c="$d/c" T=scripts/tool.sh shim="$d/bin"
  fx_upstream "$up"; fx_exec "$up" "$T"; fx_release "$up" 0.19.0; fx_set_line "$up/$G" 25 "gamma upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0; git -C "$c" config core.fileMode false
  chmod 644 "$c/$T"; git -C "$c" update-index --chmod=-x -- "$T"; fx_commit "$c" "tool.sh lost its bit"
  # As on Git for Windows: chmod sets nothing, and the working tree keeps no executable bit.
  mkdir -p "$shim"; printf '#!/bin/sh\nexit 0\n' > "$shim/chmod"; chmod 755 "$shim/chmod"
  (cd "$c" && PATH="$shim:$PATH" fx_env "${BASH:-bash}" "$UPDATER" --source "$up" --yes) < /dev/null > "$d/l1" 2>&1; rc=$?
  expect_rc "t60: a release script whose bit only the index can hold: exit 0" 0 "$rc" "$d/l1"
  log_lacks "t60: ... no failed chmod" "$d/l1" "could not make"
  fx_update "$c" "$up" "$d/l2" --stage; rc=$?
  expect_rc "t60: --stage exits 0" 0 "$rc" "$d/l2"
  same "t60: --stage sets the bit in the index" 100755 "$(git -C "$c" ls-files -s -- "$T" | cut -d' ' -f1)"
}

# --- t61 ---------------------------------------------------------------------------------
t61_stage_leaves_out_an_ignored_non_ascii_path() {
  local d="$WORK/t61" rc; local up="$d/up" c="$d/c" N=".sumela/skills/çay/SKILL.md"
  base_upstream "$up"; fx_set_line "$up/$G" 25 "gamma upstream twenty-five"
  mkdir -p "$up/.sumela/skills/çay"; fx_lines cay 30 > "$up/$N"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0; printf '.sumela/skills/çay/\n' >> "$c/.gitignore"; fx_commit "$c" "ignore a skill dir"
  fx_update "$c" "$up" "$d/l1" --plan; fx_update "$c" "$up" "$d/l2" --apply-plan; rc=$?
  expect_rc "t61: (setup) the upgrade completes" 0 "$rc" "$d/l2"
  fx_update "$c" "$up" "$d/l3" --stage; rc=$?
  expect_rc "t61: --stage exits 0" 0 "$rc" "$d/l3"
  log_has "t61: ... it names the ignored path, unquoted" "$d/l3" "Not staged, as gitignored here: $N"
  in_list "t61: the rest is staged" "$(git -C "$c" diff --cached --name-only)" "$G"
}

# --- t62 ---------------------------------------------------------------------------------
t62_apply_plan_never_migrates_qdrant() {
  local d="$WORK/t62" rc c; local up="$d/up" shim="$d/bin" Q=.sumela/memory-plugins/qdrant-session-memory/scripts/migrate-collections.py
  if ! command -v python3 >/dev/null 2>&1; then skip "t62: the migration is a python3 script"; return 0; fi
  base_upstream "$up"; fx_set_line "$up/$G" 25 "gamma upstream twenty-five"; fx_release "$up" 0.20.0
  for c in "$d/c1" "$d/c2"; do
    fx_consumer "$c" "$up" v0.19.0; mkdir -p "$(dirname "$c/$Q")"
    printf 'open("QDRANT-MIGRATED", "w").write("x")\n' > "$c/$Q"; fx_commit "$c" "the qdrant plugin"
  done
  mkdir -p "$shim"; printf '#!/bin/sh\nexit 0\n' > "$shim/curl"; chmod 755 "$shim/curl"   # a Qdrant that answers
  mkdir -p "$d/c1/.sumela/_migration"   # the plugin ran on this machine
  (cd "$d/c1" && PATH="$shim:$PATH" fx_env "${BASH:-bash}" "$UPDATER" --source "$up" --plan) < /dev/null > "$d/l1" 2>&1
  log_has "t62: --plan says no step is needed" "$d/l1" "no step: each developer's next pull or checkout"
  log_has "t62: ... and names the command for this machine" "$d/l1" "python3 $Q (--dry-run first)"
  (cd "$d/c1" && PATH="$shim:$PATH" fx_env "${BASH:-bash}" "$UPDATER" --source "$up" --apply-plan) < /dev/null > "$d/l2" 2>&1; rc=$?
  expect_rc "t62: --apply-plan exits 0" 0 "$rc" "$d/l2"
  absent "t62: ... and never runs it" "$d/c1/QDRANT-MIGRATED"
  (cd "$d/c2" && PATH="$shim:$PATH" fx_env "${BASH:-bash}" "$UPDATER" --source "$up" --yes) < /dev/null > "$d/l3" 2>&1
  exists "t62: a --yes run still does" "$d/c2/QDRANT-MIGRATED"
}

# --- t63 ---------------------------------------------------------------------------------
t63_resolve_a_carry_row_keep_or_drop() {
  local d="$WORK/t63" rc c; local up="$d/up"
  base_upstream "$up"
  rm -rf "$up/.sumela/skills/gamma"; mkdir -p "$up/scripts/lib"
  printf '0.20.0\t%s\t%s\n' "$G" "$A" > "$up/scripts/lib/sumela-removed-files.list"; fx_release "$up" 0.20.0
  for c in "$d/c1" "$d/c2"; do
    fx_consumer "$c" "$up" v0.19.0; fx_set_line "$c/$G" 3 "gamma local three"; fx_commit "$c" "fork gamma"
    fx_update "$c" "$up" "$c.l1" --plan; fx_update "$c" "$up" "$c.l2" --apply-plan; rc=$?
    expect_rc "t63 ($(basename "$c")): (setup) the carry row waits (exit 3)" 3 "$rc" "$c.l2"
  done
  fx_update "$d/c1" "$up" "$d/l3" --resolve "$G" --take keep; rc=$?
  expect_rc "t63: keep settles it (exit 0)" 0 "$rc" "$d/l3"
  has_line "t63: ... the orphan stays" "$d/c1/$G" "gamma local three"
  in_list "t63: ... kept: removed-upstream" "$(rec "$d/c1" kept)" "$G${TAB}removed-upstream"
  fx_update "$d/c1" "$up" "$d/l4" --verify-applied; rc=$?
  expect_rc "t63: ... and verifies (exit 0)" 0 "$rc" "$d/l4"
  fx_update "$d/c2" "$up" "$d/l5" --resolve "$G" --take drop --confirm-path "$G"; rc=$?
  expect_rc "t63: drop settles it (exit 0)" 0 "$rc" "$d/l5"
  absent "t63: ... the orphan is gone" "$d/c2/$G"
  in_list "t63: ... recorded as removed" "$(rec "$d/c2" removed)" "$G"
  has_line "t63: ... its hunks stay in .carry" "$(upg "$d/c2" "$G.carry")" "+gamma local three"
}

# --- t64 ---------------------------------------------------------------------------------
t64_apply_plan_without_schema_and_readd() {
  local d="$WORK/t64" rc; local up="$d/up" c="$d/c"
  wide_upstream "$up" readd; wide_consumer "$c" "$up" readd
  cp "$c/$S_LIVE" "$d/schema.before"
  fx_update "$c" "$up" "$d/l1" --plan; fx_update "$c" "$up" "$d/l2" --apply-plan --without schema,readd; rc=$?
  expect_rc "t64: --apply-plan --without schema,readd exits 0" 0 "$rc" "$d/l2"
  same_bytes "t64: the live schema stays" "$d/schema.before" "$c/$S_LIVE"
  in_list "t64: ... kept: declined" "$(rec "$c" kept)" "$S_LIVE${TAB}declined"
  absent "t64: the file you deleted stays deleted" "$c/$R"
  in_list "t64: ... kept: declined" "$(rec "$c" kept)" "$R${TAB}declined"
  same "t64: VERSION is stamped" 0.20.0 "$(ver_of "$c")"
  fx_update "$c" "$up" "$d/l3" --verify-applied; rc=$?
  expect_rc "t64: the declines verify (exit 0)" 0 "$rc" "$d/l3"
}

# --- t65 ---------------------------------------------------------------------------------
t65_plain_rerun_in_a_terminal_resumes() {
  local d="$WORK/t65" rc; local up="$d/up" c="$d/c"
  if ! pty_available; then skip "t65: a plain re-run needs python3 and a Unix pty"; return 0; fi
  base_upstream "$up"; fx_set_line "$up/$A" 10 "alpha upstream ten"; fx_set_line "$up/$B" 10 "beta upstream ten"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 10 "alpha local ten"; fx_set_line "$c/$B" 10 "beta local ten"; fx_commit "$c" forks
  fx_update "$c" "$up" "$d/l1" --plan; fx_update "$c" "$up" "$d/l2" --apply-plan
  fx_update "$c" "$up" "$d/l3" --resolve "$A" --take local; rc=$?
  expect_rc "t65: (setup) one decided, one waits (exit 3)" 3 "$rc" "$d/l3"
  fx_env python3 -I "$PTY" --cwd "$c" --log "$d/tty.log" --expect '1 file\(s\) need your decision' --send s \
    -- "${BASH:-bash}" "$UPDATER" --source "$up"; rc=$?
  expect_rc "t65: a plain re-run in a terminal resumes: B still waits (exit 3)" 3 "$rc" "$d/tty.log"
  in_list "t65: ... B waits" "$(waiting "$c")" "$B"
  not_in_list "t65: ... A, decided, does not" "$(waiting "$c")" "$A"
  in_list "t65: ... A stays kept" "$(rec "$c" kept)" "$A${TAB}conflict:local"
}

# =============================================================================================
# R1-05 verification: the second pass
# =============================================================================================

# --- t66 ---------------------------------------------------------------------------------
t66_merge_that_equals_local_holds() {
  local d="$WORK/t66" rc c; local up="$d/up"
  base_upstream "$up"; fx_set_line "$up/$A" 10 "alpha upstream ten"; fx_set_line "$up/$B" 10 "beta upstream ten"; fx_release "$up" 0.20.0
  for c in "$d/c1" "$d/c2"; do
    fx_consumer "$c" "$up" v0.19.0
    # alpha already holds upstream's change, and a line of its own: the clean merge is your file
    fx_set_line "$c/$A" 10 "alpha upstream ten"; fx_set_line "$c/$A" 25 "alpha local twenty-five"
  done
  fx_set_line "$d/c1/$B" 10 "beta local ten"; fx_commit "$d/c1" forks; fx_commit "$d/c2" fork
  fx_update "$d/c1" "$up" "$d/l1" --plan
  same "t66: (setup) the merge equals your file" "merge 0 0" "$(plan_rows "$d/c1" | LC_ALL=C awk -F '\t' -v p="$A" '$2 == p { print $1, $5, $6 }')"
  fx_update "$d/c1" "$up" "$d/l2" --apply-plan; rc=$?
  expect_rc "t66: (setup) the conflict waits (exit 3)" 3 "$rc" "$d/l2"
  fx_update "$d/c1" "$up" "$d/l3" --resolve "$B" --take local; rc=$?
  expect_rc "t66: --resolve is not refused for it (exit 0)" 0 "$rc" "$d/l3"
  fx_update "$d/c2" "$up" "$d/l4" --plan; fx_update "$d/c2" "$up" "$d/l5" --apply-plan
  fx_update "$d/c2" "$up" "$d/l6" --verify-applied; rc=$?
  expect_rc "t66: --verify-applied passes (exit 0)" 0 "$rc" "$d/l6"
  log_has "t66: ... counting it as a merge" "$d/l6" "1 merged keep their local lines"
}

# --- t67 ---------------------------------------------------------------------------------
t67_plan_after_the_stamp_keeps_the_upgrade_plan() {
  local d="$WORK/t67" rc; local up="$d/up" c="$d/c"
  wide_upstream "$up"; wide_consumer "$c" "$up"
  fx_update "$c" "$up" "$d/l1" --plan; fx_update "$c" "$up" "$d/l2" --apply-plan; rc=$?
  expect_rc "t67: (setup) the upgrade completes" 0 "$rc" "$d/l2"
  cp "$(upg "$c" plan.tsv)" "$d/plan.before"
  fx_update "$c" "$up" "$d/l3" --plan; rc=$?
  expect_rc "t67: --plan on the upgraded install exits 0" 0 "$rc" "$d/l3"
  same_bytes "t67: ... and leaves the upgrade's plan as it was" "$d/plan.before" "$(upg "$c" plan.tsv)"
  fx_update "$c" "$up" "$d/l4" --verify-applied; rc=$?
  expect_rc "t67: --verify-applied still checks against it (exit 0)" 0 "$rc" "$d/l4"
  log_has "t67: ... every row" "$d/l4" "1 kept unchanged; 1 merged keep their local lines"
  git -C "$c" checkout -q -- "$G"
  fx_update "$c" "$up" "$d/l5" --verify-applied; rc=$?
  expect_rc "t67: an applied file reverted after the re-plan fails it (exit 3)" 3 "$rc" "$d/l5"
}

# --- t68 ---------------------------------------------------------------------------------
t68_base_merge_touching_a_written_file() {
  local d="$WORK/t68" rc; local up="$d/up" c="$d/c"
  base_upstream "$up"; fx_set_line "$up/$G" 25 "gamma upstream twenty-five"; fx_set_line "$up/$A" 25 "alpha upstream twenty-five"
  fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  git -C "$c" checkout -q -b base; fx_set_line "$c/$G" 3 "gamma teammate three"; fx_commit "$c" teammate; git -C "$c" checkout -q main
  fx_update "$c" "$up" "$d/l1" --plan; fx_update "$c" "$up" "$d/l2" --apply-plan
  git -C "$c" stash -q && git -C "$c" merge -q --no-edit base && git -C "$c" stash pop -q           # the base, mid-upgrade
  has_line "t68: (setup) gamma holds the teammate's line and the release's" "$c/$G" "gamma upstream twenty-five"
  fx_update "$c" "$up" "$d/l3" --stage; rc=$?
  expect_rc "t68: --stage exits 0" 0 "$rc" "$d/l3"
  in_list "t68: the file the base commit touched is staged with the upgrade" "$(git -C "$c" diff --cached --name-only)" "$G"
  same "t68: ... nothing the run wrote is left unstaged" "" "$(git -C "$c" diff --name-only)"
}

# --- t69 ---------------------------------------------------------------------------------
t69_parity_runs_after_the_updater_library() {
  local d="$WORK/t69" rc; local up="$d/up" R2=.sumela/SKILL_REGISTRY.md
  base_upstream "$up"
  # The release's parity script sources the library the updater rows install last.
  parity_stub "$up/scripts/sumela-registry-parity.sh"
  sed '1a\
. "$(dirname "$0")/lib/sumela-provenance.sh" || exit 2' "$up/scripts/sumela-registry-parity.sh" > "$d.stub" && cat "$d.stub" > "$up/scripts/sumela-registry-parity.sh"
  mkdir -p "$up/scripts/lib"; cp "$REPO_ROOT/scripts/lib/sumela-provenance.sh" "$up/scripts/lib/"
  printf '*.sh text eol=lf\n' > "$up/.gitattributes"; fx_release "$up" 0.20.0
  fx_consumer "$d/c1" "$up" v0.19.0; fx_consumer "$d/c2" "$up" v0.19.0
  fx_update "$d/c1" "$up" "$d/l1" --yes; rc=$?
  expect_rc "t69: --yes exits 0" 0 "$rc" "$d/l1"
  has_line "t69: ... and the release's parity script syncs" "$d/c1/$R2" "synced alpha"
  fx_update "$d/c2" "$up" "$d/l2" --plan; fx_update "$d/c2" "$up" "$d/l3" --apply-plan; rc=$?
  expect_rc "t69: --apply-plan exits 0" 0 "$rc" "$d/l3"
  log_has "t69: ... and reports the parity summary" "$d/l3" "Registry parity: 3 checked, 1 out of parity"
}

# --- t70 ---------------------------------------------------------------------------------
t70_undo_after_a_gitignore_reconcile() {
  local d="$WORK/t70" rc; local up="$d/up" c="$d/c"
  wide_upstream "$up"; wide_consumer "$c" "$up"
  cp "$c/.gitignore" "$d/gi.before"
  fx_update "$c" "$up" "$d/l1" --plan; fx_update "$c" "$up" "$d/l2" --apply-plan
  lacks_line "t70: (setup) the run added a .gitignore line" "$d/gi.before" ".sumela/local.md"
  fx_update "$c" "$up" "$d/l3" --undo-plan; rc=$?
  expect_rc "t70: --undo-plan exits 0" 0 "$rc" "$d/l3"
  same_bytes "t70: .gitignore is back" "$d/gi.before" "$c/.gitignore"
  absent "t70: ... and not taken for a change of yours" "$(upg "$c" undone/.gitignore)"
  log_lacks "t70: ... nothing moved aside" "$d/l3" "moved to .sumela/.upgrade/undone/"
}

# --- t71 ---------------------------------------------------------------------------------
t71_refused_undo_changes_nothing() {
  local d="$WORK/t71" rc; local up="$d/up" c="$d/c"
  base_upstream "$up"; fx_set_line "$up/$G" 25 "gamma upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$G" 3 "gamma uncommitted edit"; git -C "$c" status --porcelain > "$d/status.before"
  fx_update "$c" "$up" "$d/l1" --plan; fx_update "$c" "$up" "$d/l2" --apply-plan; fx_update "$c" "$up" "$d/l3" --stage
  git -C "$c" commit -qm "upgrade to v0.20.0"
  cp "$(upg "$c" applied.tsv)" "$d/applied.before"
  fx_update "$c" "$up" "$d/l4" --undo-plan; rc=$?
  expect_rc "t71: after the commit --undo-plan refuses (exit 1)" 1 "$rc" "$d/l4"
  same_bytes "t71: ... and changes nothing: applied.tsv" "$d/applied.before" "$(upg "$c" applied.tsv)"
  exists "t71: ... the copies from before the run" "$(upg "$c" "undo/$G")"
  git -C "$c" reset -q --soft HEAD~1                                                          # upgrade-07's rollback
  fx_update "$c" "$up" "$d/l5" --undo-plan; rc=$?
  expect_rc "t71: after the commit is rolled back --undo-plan works (exit 0)" 0 "$rc" "$d/l5"
  has_line "t71: ... your uncommitted edit is back" "$c/$G" "gamma uncommitted edit"
  lacks_line "t71: ... without the release's line" "$c/$G" "gamma upstream twenty-five"
  git -C "$c" status --porcelain > "$d/status.after"
  same_bytes "t71: ... git status is what it was before the run" "$d/status.before" "$d/status.after"
}

# --- t72 ---------------------------------------------------------------------------------
t72_forged_manifest_never_touches_an_overlay_rule() {
  local d="$WORK/t72" rc; local up="$d/up" c="$d/c" O=.sumela/rules/backend_standards.md
  base_upstream "$up"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  echo "a stack rule of this project" > "$c/$O"; mkdir -p "$c/.sumela-shared/rules"; echo "# org" > "$c/.sumela-shared/rules/org.md"
  fx_commit "$c" "a stack rule; an org-shared rule source"
  mkdir -p "$(upg "$c" .)"
  printf '# head %s\ncreated\t%s\t-\nwrote\t%s\t100644 %s\n' "$(git -C "$c" rev-parse HEAD)" "$O" "$O" "$(git -C "$c" hash-object --no-filters -- "$O")" \
    > "$(upg "$c" applied.tsv)"
  fx_update "$c" "$up" "$d/l1" --undo-plan; rc=$?
  expect_rc "t72: an applied.tsv naming an overlay rule: --undo-plan refuses (exit 1)" 1 "$rc" "$d/l1"
  exists "t72: ... the rule stays" "$c/$O"
}

# --- t73 ---------------------------------------------------------------------------------
t73_plan_summary_lists_waiting_rows_first() {
  local d="$WORK/t73" rc i s; local up="$d/up" c="$d/c" Z=.sumela/skills/zz-a-skill-whose-name-is-longer-than-every-kept-one/SKILL.md
  fx_upstream "$up"
  i=1; while [ "$i" -le 40 ]; do
    s=".sumela/skills/a-skill-with-a-rather-long-name-$i/SKILL.md"; mkdir -p "$(dirname "$up/$s")"; fx_lines "s$i" 30 > "$up/$s"; i=$((i + 1))
  done
  mkdir -p "$(dirname "$up/$Z")"; fx_lines z 30 > "$up/$Z"; fx_release "$up" 0.19.0
  fx_set_line "$up/$Z" 10 "z upstream ten"; fx_set_line "$up/$G" 25 "gamma upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  i=1; while [ "$i" -le 40 ]; do fx_set_line "$c/.sumela/skills/a-skill-with-a-rather-long-name-$i/SKILL.md" 3 "local three"; i=$((i + 1)); done
  fx_set_line "$c/$Z" 10 "z local ten"; fx_commit "$c" "forty forks, and a conflict listed after them"
  fx_update "$c" "$up" "$d/log" --plan; rc=$?
  expect_rc "t73: --plan exits 0" 0 "$rc" "$d/log"
  log_has "t73: (setup) the summary cuts rows" "$d/log" "more row(s) in .sumela/.upgrade/plan.tsv"
  log_has "t73: ... never the one that waits for a decision" "$d/log" "conflict     $Z"
}

# --- t74 ---------------------------------------------------------------------------------
t74_undo_after_the_commit_and_a_later_edit_refuses() {
  local d="$WORK/t74" rc; local up="$d/up" c="$d/c"
  base_upstream "$up"; fx_set_line "$up/$G" 25 "gamma upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_update "$c" "$up" "$d/l1" --plan; fx_update "$c" "$up" "$d/l2" --apply-plan; fx_update "$c" "$up" "$d/l3" --stage
  git -C "$c" commit -qm "upgrade to v0.20.0"
  fx_set_line "$c/$G" 3 "gamma edited after the commit"; cp "$c/$G" "$d/gamma.edited"
  # HEAD holds what the run wrote (core.autocrlf=true: as git stores it, not as written)
  fx_update "$c" "$up" "$d/l4" --undo-plan; rc=$?
  expect_rc "t74: --undo-plan refuses an upgrade HEAD holds, a file edited since included (exit 1)" 1 "$rc" "$d/l4"
  same_bytes "t74: ... the edited file is untouched" "$d/gamma.edited" "$c/$G"
  same "t74: ... and so is VERSION" 0.20.0 "$(ver_of "$c")"
}

# --- t75 ---------------------------------------------------------------------------------
t75_resolve_refuses_a_merged_file_back_to_its_base() {
  local d="$WORK/t75" rc c; local up="$d/up" up2="$d/up2"
  base_upstream "$up"; fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_set_line "$up/$B" 10 "beta upstream ten"; fx_release "$up" 0.20.0
  base_upstream "$up2"; fx_set_line "$up2/$A" 10 "alpha upstream ten"; fx_set_line "$up2/$B" 10 "beta upstream ten"; fx_release "$up2" 0.20.0
  fx_consumer "$d/c1" "$up" v0.19.0; fx_consumer "$d/c2" "$up2" v0.19.0
  for c in "$d/c1" "$d/c2"; do fx_set_line "$c/$B" 10 "beta local ten"; fx_commit "$c" "a conflicting fork"; done
  fx_set_line "$d/c1/$A" 3 "alpha local three"                                             # uncommitted: a merge row
  fx_set_line "$d/c2/$A" 10 "alpha upstream ten"; fx_set_line "$d/c2/$A" 25 "alpha local twenty-five"   # uncommitted: a 0 0 merge row
  fx_update "$d/c1" "$up" "$d/l1" --plan; fx_update "$d/c1" "$up" "$d/l2" --apply-plan
  fx_update "$d/c2" "$up2" "$d/l3" --plan; fx_update "$d/c2" "$up2" "$d/l4" --apply-plan
  same "t75: (setup) c2's merge equals its file" "merge 0 0" "$(plan_rows "$d/c2" | LC_ALL=C awk -F '\t' -v p="$A" '$2 == p { print $1, $5, $6 }')"
  git -C "$d/c1" checkout -q -- .; git -C "$d/c2" stash -q                                  # abandoned by hand
  fx_update "$d/c1" "$up" "$d/l5" --resolve "$B" --take local; rc=$?
  expect_rc "t75: a merged file back to its base (git checkout): --resolve refuses (exit 2)" 2 "$rc" "$d/l5"
  log_has "t75: ... naming it" "$d/l5" "merge      $A"
  same "t75: ... VERSION stays" 0.19.0 "$(ver_of "$d/c1")"
  fx_update "$d/c2" "$up2" "$d/l6" --resolve "$B" --take local; rc=$?
  expect_rc "t75: a 0 0 merge row whose file was stashed: --resolve refuses (exit 2)" 2 "$rc" "$d/l6"
  same "t75: ... VERSION stays" 0.19.0 "$(ver_of "$d/c2")"
  git -C "$d/c2" stash pop -q
  fx_update "$d/c2" "$up2" "$d/l7" --resolve "$B" --take local; rc=$?
  expect_rc "t75: ... once the stash is back, the decision stamps (exit 0)" 0 "$rc" "$d/l7"
}

# --- t76 ---------------------------------------------------------------------------------
t76_merged_file_edited_before_resolve_needs_one_replan() {
  local d="$WORK/t76" rc; local up="$d/up" c="$d/c"
  base_upstream "$up"; fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_set_line "$up/$B" 10 "beta upstream ten"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 3 "alpha local three"; fx_set_line "$c/$B" 10 "beta local ten"; fx_commit "$c" forks
  fx_update "$c" "$up" "$d/l1" --plan; fx_update "$c" "$up" "$d/l2" --apply-plan
  fx_set_line "$c/$A" 15 "alpha reviewed after the merge"                                  # an edit of the merged file
  fx_update "$c" "$up" "$d/l3" --resolve "$B" --take local; rc=$?
  expect_rc "t76: --resolve after an edit of a merged file refuses (exit 2)" 2 "$rc" "$d/l3"
  log_has "t76: ... it names the re-plan" "$d/l3" "--source $(npath "$up") --plan"
  log_has "t76: ... and the re-apply" "$d/l3" "--source $(npath "$up") --apply-plan"
  fx_update "$c" "$up" "$d/l4" --plan; fx_update "$c" "$up" "$d/l5" --apply-plan; rc=$?
  expect_rc "t76: re-planned and re-applied, the conflict waits again (exit 3)" 3 "$rc" "$d/l5"
  fx_update "$c" "$up" "$d/l6" --resolve "$B" --take local; rc=$?
  expect_rc "t76: ... and the decision stamps: no loop (exit 0)" 0 "$rc" "$d/l6"
  has_line "t76: the edit stays" "$c/$A" "alpha reviewed after the merge"
  has_line "t76: ... with your line" "$c/$A" "alpha local three"
  has_line "t76: ... and upstream's" "$c/$A" "alpha upstream twenty-five"
}

# --- t77 ---------------------------------------------------------------------------------
t77_plan_check_after_the_stamp_says_complete() {
  local d="$WORK/t77" rc; local up="$d/up" c="$d/c"
  base_upstream "$up"; fx_set_line "$up/$G" 25 "gamma upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_update "$c" "$up" "$d/l1" --plan; fx_update "$c" "$up" "$d/l2" --apply-plan
  fx_update "$c" "$up" "$d/l3" --plan
  fx_update "$c" "$up" "$d/l4" --plan-check; rc=$?
  expect_rc "t77: --plan-check of the plan of a complete upgrade exits 0" 0 "$rc" "$d/l4"
  log_has "t77: ... and says it is applied" "$d/l4" "plan ok: applied: the upgrade to v0.20.0 this plan describes is complete"
  fx_update "$c" "$up" "$d/l5" --apply-plan; rc=$?
  expect_rc "t77: --apply-plan has nothing to apply (exit 0)" 0 "$rc" "$d/l5"
  log_has "t77: ... and says so" "$d/l5" "Nothing to apply"
  fx_set_line "$up/$B" 25 "beta upstream twenty-five"; fx_release "$up" 0.21.0
  fx_update "$c" "$up" "$d/l6" --plan-check; rc=$?
  expect_rc "t77: against a newer release that plan is stale (exit 4)" 4 "$rc" "$d/l6"
}

# --- R1-06: update.ps1 and the PowerShell entry point --------------------------------------------
W=scripts/update.ps1
ps1_port() {  # <file> <label>: a stand-in for a pre-0.20 update.ps1, a full updater of its own (no v0.20.0 marker)
  { echo '# update.ps1 before v0.20.0: it copies the CORE files itself'; fx_lines "port $2" 30 | sed 's/^/# /'; } > "$1"
}
release_own_updater() {  # <up>: the release ships this very updater (a run of it finishes in one pass), its library and update.ps1
  printf '*.sh text eol=lf\n' > "$1/.gitattributes"
  mkdir -p "$1/scripts/lib"; cp "$REPO_ROOT/scripts/lib/sumela-provenance.sh" "$1/scripts/lib/"
  cp "$UPDATER" "$1/scripts/update.sh"; chmod 755 "$1/scripts/update.sh"; cp "$REPO_ROOT/$W" "$1/$W"
}
RQ=$'\xe2\x80\x99'   # U+2019, which PowerShell also takes as a single quote
psq_text() { printf '%s' "$1" | LC_ALL=C sed -e "s/'/''/g" -e "s/$RQ/$RQ$RQ/g"; }   # the inside of a PowerShell '...' string
ps_host_name() { if command -v cygpath >/dev/null 2>&1; then printf powershell; else printf pwsh; fi; }

# --- t78 ---------------------------------------------------------------------------------
t78_old_update_ps1_is_replaced_floored_or_kept_with_a_warning() {
  local d="$WORK/t78" rc; local up="$d/up" fup="$d/fup"
  fx_upstream "$up"; ps1_port "$up/$W" 0.19; fx_release "$up" 0.19.0
  release_own_updater "$up"; fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_release "$up" 0.20.0
  # The v0.19 port, unmodified: the release's update.ps1 replaces it; the old one is kept aside.
  fx_consumer "$d/c1" "$up" v0.19.0; cp "$d/c1/$W" "$d/port.before"
  fx_update "$d/c1" "$up" "$d/l1" --plan; rc=$?
  expect_rc "t78: (setup) --plan exits 0" 0 "$rc" "$d/l1"
  same "t78: the v0.19 port of update.ps1 is an apply row" apply "$(plan_action "$d/c1" "$W")"
  fx_update "$d/c1" "$up" "$d/l2" --apply-plan; rc=$?
  expect_rc "t78: --apply-plan exits 0" 0 "$rc" "$d/l2"
  same_bytes "t78: ... update.ps1 is the release's" "$REPO_ROOT/$W" "$d/c1/$W"
  same_bytes "t78: ... the outgoing one is kept as .sumela/.upgrade/scripts/update.ps1.bak" "$d/port.before" "$(upg "$d/c1" scripts/update.ps1.bak)"
  log_lacks "t78: ... and no warning about an old updater" "$d/l2" "predates v0.20.0"
  # A patched port: a conflict, and keeping it is your decision, with the warning.
  fx_consumer "$d/c2" "$up" v0.19.0; fx_set_line "$d/c2/$W" 3 "# port line 3, patched here"; fx_commit "$d/c2" "patched updater"
  fx_update "$d/c2" "$up" "$d/l3" --plan; fx_update "$d/c2" "$up" "$d/l4" --apply-plan; rc=$?
  expect_rc "t78: a patched port waits (exit 3)" 3 "$rc" "$d/l4"
  same "t78: ... as a conflict" conflict "$(plan_action "$d/c2" "$W")"
  fx_update "$d/c2" "$up" "$d/l5" --resolve "$W" --take local; rc=$?
  expect_rc "t78: --resolve --take local keeps it (exit 0)" 0 "$rc" "$d/l5"
  log_has "t78: ... and warns that it predates v0.20.0" "$d/l5" "Your $W predates v0.20.0: run with no terminal, it overwrites forks."
  log_has "t78: ... naming the remedy in PowerShell form" "$d/l5" \
    "Install a v0.20.0 or later updater: $(ps_host_name) -NoProfile -File '<release clone>/scripts/update.ps1' -SourceDir '<release clone>'"
  # A release whose update.ps1 predates v0.20.0: floored, and the old copy you keep is named.
  fx_upstream "$fup"; ps1_port "$fup/$W" 0.19; fx_release "$fup" 0.19.0
  release_own_updater "$fup"; ps1_port "$fup/$W" 0.20; fx_release "$fup" 0.20.0
  fx_consumer "$d/c3" "$fup" v0.19.0
  fx_update "$d/c3" "$fup" "$d/l6" --plan; rc=$?
  same "t78: a release's pre-0.20 update.ps1 is a floor row" floor "$(plan_action "$d/c3" "$W")"
  fx_update "$d/c3" "$fup" "$d/l7" --apply-plan; rc=$?
  expect_rc "t78: ... --apply-plan exits 0" 0 "$rc" "$d/l7"
  in_list "t78: ... kept: updater-floor" "$(rec "$d/c3" kept)" "$W${TAB}updater-floor"
  log_has "t78: ... and the kept copy is named as one that predates v0.20.0" "$d/l7" "Your $W predates v0.20.0"
}

# --- t79 ---------------------------------------------------------------------------------
t79_recover_forks_never_restores_an_old_updater() {
  local d="$WORK/t79" rc; local up="$d/up" c="$d/c" U=scripts/update.sh
  fx_upstream "$up"; fx_updater_stub "$up/$U" 0.19; ps1_port "$up/$W" 0.19; fx_release "$up" 0.19.0
  release_own_updater "$up"; fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 3 "alpha local three"; echo "echo patched here" >> "$c/$U"; fx_set_line "$c/$W" 3 "# port line 3, patched here"
  fx_commit "$c" forks
  fx_old_updater_pass "$c" "$up" v0.20.0 "$A" "$U" "$W"; fx_commit "$c" "upgrade to v0.20.0 (an older updater)"
  cp "$c/$U" "$d/sh.before"; cp "$c/$W" "$d/ps1.before"
  fx_update "$c" "$up" "$d/l1" --recover-forks; rc=$?
  expect_rc "t79: --recover-forks exits 0 (nothing waits)" 0 "$rc" "$d/l1"
  same "t79: the fork of a pre-0.20 update.sh is a floor row" floor "$(plan_action "$c" "$U")"
  same "t79: ... and of a pre-0.20 update.ps1" floor "$(plan_action "$c" "$W")"
  same "t79: the content fork is still merged back" merge "$(plan_action "$c" "$A")"
  log_has "t79: ... the plan says why" "$d/l1" "your copy predates v0.20.0: the current one stays"
  fx_update "$c" "$up" "$d/l2" --plan-check; rc=$?
  expect_rc "t79: the plan checks (exit 0)" 0 "$rc" "$d/l2"
  fx_update "$c" "$up" "$d/l3" --apply-plan; rc=$?
  expect_rc "t79: --apply-plan exits 0" 0 "$rc" "$d/l3"
  same_bytes "t79: update.sh stays the v0.20.0 one" "$d/sh.before" "$c/$U"
  same_bytes "t79: update.ps1 stays the v0.20.0 one" "$d/ps1.before" "$c/$W"
  has_line "t79: A has its local line back" "$c/$A" "alpha local three"
}

# --- t80 ---------------------------------------------------------------------------------
t80_relative_source_from_a_subdirectory() {
  local d="$WORK/t80" rc; local up="$d/up" c="$d/c"
  base_upstream "$up"; fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  (cd "$c/.sumela/skills" && fx_env "${BASH:-bash}" "$UPDATER" --source ../../../up --plan) < /dev/null > "$d/l1" 2>&1; rc=$?
  expect_rc "t80: a relative --source from a subdirectory of the install is found from there (exit 0)" 0 "$rc" "$d/l1"
  exists "t80: ... the plan is written" "$(upg "$c" plan.tsv)"
  has_line "t80: ... from that source" "$(upg "$c" plan.tsv)" "# source $(npath "$up")"
}

# --- t81 ---------------------------------------------------------------------------------
t81_commands_in_powershell_form_through_update_ps1() {
  local d="$WORK/t81" rc; local up="$d/up" c="$d/O'Neil c" c2="$d/O${RQ}Neil c" ps1 root cmd
  wide_upstream "$up" conflict; wide_consumer "$c" "$up" conflict; wide_consumer "$c2" "$up"
  ps1="$(npath "$REPO_ROOT/$W")"; root="$(npath "$c")"
  cmd="& { Set-Location -LiteralPath '$(psq_text "$root")' -ErrorAction Stop; $(ps_host_name) -NoProfile -File '$ps1' -SourceDir '$(npath "$up")'"
  (cd "$c" && SUMELA_UPDATER_PS1="$REPO_ROOT/$W" fx_env "${BASH:-bash}" "$UPDATER" --source "$up" --plan) < /dev/null > "$d/l1" 2>&1; rc=$?
  expect_rc "t81: (setup) --plan exits 0" 0 "$rc" "$d/l1"
  log_has "t81: through update.ps1 the plan's command is update.ps1's, quoted for PowerShell" "$d/l1" "Apply it: $cmd -ApplyPlan }"
  log_lacks "t81: ... with no bash form" "$d/l1" "&& bash"
  if "${BASH:-bash}" -n -c "$cmd -ApplyPlan }" 2>/dev/null; then bad "t81: ... and bash refuses it as a syntax error"; else ok "t81: ... and bash refuses it as a syntax error"; fi
  (cd "$c2" && SUMELA_UPDATER_PS1="$REPO_ROOT/$W" fx_env "${BASH:-bash}" "$UPDATER" --source "$up" --plan) < /dev/null > "$d/l4" 2>&1
  log_has "t81: a typographic quote in the path is doubled too" "$d/l4" "Apply it: & { Set-Location -LiteralPath '$(psq_text "$(npath "$c2")")' -ErrorAction Stop;"
  (cd "$c" && SUMELA_UPDATER_PS1="$REPO_ROOT/$W" fx_env "${BASH:-bash}" "$UPDATER" --source "$up" --apply-plan) < /dev/null > "$d/l2" 2>&1; rc=$?
  expect_rc "t81: (setup) the conflict waits (exit 3)" 3 "$rc" "$d/l2"
  log_has "t81: ... the re-run is update.ps1's" "$d/l2" "in a terminal, re-run and answer each question: $cmd }"
  log_has "t81: ... and so is each decision, with -Resolve, -Take and -ConfirmPath" "$d/l2" \
    "    $cmd -Resolve <path> -Take merged|local|theirs } (a carry row: keep|drop; theirs and drop only with the path the user typed back: -ConfirmPath <path>)"
  fx_update "$c" "$up" "$d/l3" --plan
  log_has "t81: without update.ps1 the command is bash's" "$d/l3" "Apply it: cd "
}

# --- t82 ---------------------------------------------------------------------------------
t82_msys_argument_conversion_changes_nothing() {
  local d="$WORK/t82" rc; local up="$d/up" c="$d/c" c2="$d/c2" r="$d/remote" shim="$d/bin" conv="$d/converted"
  base_upstream "$up"; fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  fx_set_line "$c/$A" 3 "alpha local three"; fx_commit "$c" fork
  fx_old_updater_pass "$c" "$up" v0.20.0 "$A"; fx_commit "$c" "upgrade to v0.20.0 (an older updater)"
  fx_consumer "$c2" "$up" v0.19.0
  git clone -q "$c2" "$r" && git -C "$r" config user.email fixture@example.com && git -C "$r" config user.name Fixture
  echo 0.20.0 > "$r/.sumela/VERSION"; git -C "$r" commit -qam "upgrade to v0.20.0, merged"
  git -C "$c2" remote add origin "$r" && git -C "$c2" fetch -q origin && git -C "$c2" remote set-head origin main >/dev/null
  msys_git_shim "$shim" "$conv" || { bad "t82: (setup) a git that converts its arguments as MSYS2 does"; return 0; }
  if ! "$shim/git" -C "$up" cat-file -e refs/tags/v0.19.0:.sumela 2>/dev/null && [ -s "$conv" ]; then
    ok "t82: (setup) the stand-in rewrites refs/tags/v0.19.0:.sumela, and git no longer finds it"
  else bad "t82: (setup) the stand-in rewrites refs/tags/v0.19.0:.sumela, and git no longer finds it"; fi
  : > "$conv"
  # --recover-forks reads the base release by its tag (refs/tags/v0.19.0).
  PATH="$shim:$PATH" fx_update "$c" "$up" "$d/l1" --recover-forks; rc=$?
  expect_rc "t82: --recover-forks plans (exit 0)" 0 "$rc" "$d/l1"
  log_lacks "t82: ... it reads the base release" "$d/l1" "has no full v0.19.0 tree"
  same "t82: ... and A's fork is merged back" merge "$(plan_action "$c" "$A")"
  # --plan reads the base's VERSION: origin/HEAD's, then a configured base's.
  PATH="$shim:$PATH" fx_update "$c2" "$up" "$d/l2" --plan; rc=$?
  expect_rc "t82: origin/HEAD already has v0.20.0: --plan refuses (exit 5)" 5 "$rc" "$d/l2"
  log_has "t82: ... and says what to do" "$d/l2" "merge the base instead"
  git -C "$c2" config sumela.baseRefs origin/main
  PATH="$shim:$PATH" fx_update "$c2" "$up" "$d/l3" --plan; rc=$?
  expect_rc "t82: a configured base that has the release: exit 5" 5 "$rc" "$d/l3"
  same "t82: no argument reached git in a form MSYS2 rewrites" "" "$(cat "$conv" 2>/dev/null)"
}

# --- R1-15: release candidates and the agent-facing texts -----------------------------------------
# rc_fixture <up> <clone>: an upstream released as v0.19.0, then a VERSION 0.20.0 commit tagged only
# as the annotated candidate v0.20.0-rc.1, and a full clone of it checked out (detached) at that tag
rc_fixture() {
  base_upstream "$1" && fx_set_line "$1/$A" 25 "alpha upstream twenty-five" && fx_release "$1" 0.20.0 --no-tag &&
    git -C "$1" tag -a -m rc v0.20.0-rc.1 && git clone -q "$1" "$2" && git -C "$2" -c advice.detachedHead=false checkout -q v0.20.0-rc.1
}
# --- t83 ---------------------------------------------------------------------------------
t83_rc_tag_at_head_is_a_canary_source() {
  local d="$WORK/t83" rc sha sha2; local up="$d/up" src="$d/src" c="$d/c" up2="$d/up2" src2="$d/src2" c2="$d/c2"
  rc_fixture "$up" "$src" || { bad "t83: (setup) the candidate fixture"; return 0; }
  sha="$(git -C "$up" rev-parse 'v0.20.0-rc.1^{commit}')"
  fx_consumer "$c" "$up" v0.19.0
  fx_update "$c" "$src" "$d/l1" --plan; rc=$?
  expect_rc "t83: --plan from a full clone checked out at the candidate exits 0" 0 "$rc" "$d/l1"
  same "t83: ... its whole output stays within 2 KB" yes "$([ "$(wc -c < "$d/l1" | tr -d ' ')" -le 2048 ] && echo yes || echo "no: $(wc -c < "$d/l1" | tr -d ' ') bytes")"
  log_has "t83: ... the summary says it is a candidate, for a canary only" "$d/l1" "Source:   v0.20.0-rc.1, a release candidate"
  has_line "t83: plan.tsv names the candidate" "$(upg "$c" plan.tsv)" "# candidate v0.20.0-rc.1"
  has_line "t83: ... and the commit it installs" "$(upg "$c" plan.tsv)" "# version 0.20.0 $sha"
  same "t83: --plan leaves git status clean" "" "$(git -C "$c" status --porcelain)"
  fx_update "$c" "$src" "$d/l2" --plan-check; rc=$?
  expect_rc "t83: --plan-check exits 0" 0 "$rc" "$d/l2"
  log_has "t83: ... plan ok" "$d/l2" "plan ok"
  fx_update "$c" "$src" "$d/l3" --apply-plan; rc=$?
  expect_rc "t83: --apply-plan exits 0" 0 "$rc" "$d/l3"
  log_has "t83: ... the stamp names the candidate" "$d/l3" "Core updated to 0.20.0 from the release candidate v0.20.0-rc.1"
  same "t83: VERSION is the candidate's" 0.20.0 "$(ver_of "$c")"
  same "t83: the record's upstream_commit is the candidate's commit" "$sha" "$(rec "$c" upstream_commit)"
  fx_update "$c" "$src" "$d/l4" --verify-applied; rc=$?
  expect_rc "t83: --verify-applied exits 0" 0 "$rc" "$d/l4"
  # The release, tagged later on the same commit: this install is that release.
  git -C "$up" tag v0.20.0 "$sha" && git -C "$src" fetch -q --tags origin
  fx_update "$c" "$src" "$d/l5" --plan; rc=$?
  expect_rc "t83: v0.20.0 on the same commit: --plan exits 0" 0 "$rc" "$d/l5"
  log_has "t83: ... already on that version" "$d/l5" "Already on core version 0.20.0"
  log_has "t83: ... and the upgrade's plan stays" "$d/l5" "The plan of that upgrade stays"
  log_lacks "t83: ... no other build is named" "$d/l5" "build"
  fx_update "$c" "$src" "$d/l6" --plan-check
  log_has "t83: ... --plan-check says applied" "$d/l6" "plan ok: applied"
  fx_update "$c" "$src" "$d/l7" --verify-applied; rc=$?
  expect_rc "t83: ... --verify-applied still exits 0" 0 "$rc" "$d/l7"
  # Another build of the same version: a later candidate on a later commit.
  rc_fixture "$up2" "$src2" || { bad "t83: (setup) the second candidate fixture"; return 0; }
  fx_consumer "$c2" "$up2" v0.19.0
  fx_update "$c2" "$src2" "$d/m1" --plan; fx_update "$c2" "$src2" "$d/m2" --apply-plan; rc=$?
  expect_rc "t83: (setup) a second install applied from rc.1" 0 "$rc" "$d/m2"
  fx_set_line "$up2/$G" 25 "gamma rc2 twenty-five"; fx_release "$up2" 0.20.0 --no-tag
  git -C "$up2" tag -a -m rc2 v0.20.0-rc.2; sha2="$(git -C "$up2" rev-parse 'v0.20.0-rc.2^{commit}')"
  git -C "$src2" fetch -q --tags origin && git -C "$src2" -c advice.detachedHead=false checkout -q v0.20.0-rc.2
  fx_update "$c2" "$src2" "$d/m3" --plan; rc=$?
  expect_rc "t83: a later build of the installed version: --plan exits 0" 0 "$rc" "$d/m3"
  log_has "t83: ... it says so" "$d/m3" "a later build of v0.20.0"
  log_has "t83: ... and how to take it" "$d/m3" "--plan --force"
  fx_update "$c2" "$src2" "$d/m4" --plan --force; rc=$?
  expect_rc "t83: --plan --force exits 0" 0 "$rc" "$d/m4"
  same "t83: ... the later build's change is an apply row" apply "$(plan_action "$c2" "$G")"
  # An older build than the installed one: nothing to do with it.
  fx_update "$c2" "$src2" "$d/m5" --apply-plan; rc=$?
  expect_rc "t83: (setup) the later build applied" 0 "$rc" "$d/m5"
  same "t83: (setup) ... and recorded" "$sha2" "$(rec "$c2" upstream_commit)"
  git -C "$src2" -c advice.detachedHead=false checkout -q v0.20.0-rc.1
  fx_update "$c2" "$src2" "$d/m6" --plan; rc=$?
  expect_rc "t83: an older build of the installed version: --plan exits 0" 0 "$rc" "$d/m6"
  log_has "t83: ... it says there is nothing to do with it" "$d/m6" "older than, or unrelated to, the installed one"
  log_lacks "t83: ... and gives no --plan --force advice" "$d/m6" "--plan --force"
  # The release, tagged on a later commit, from a depth-1 clone (the default run without --source
  # makes one): the recorded build is not in it, so it cannot say whether the release is a later
  # build, and names a full clone; a full clone of the same release says.
  local url
  fx_set_line "$up2/$A" 26 "alpha release twenty-six"; fx_release "$up2" 0.20.0 --no-tag; git -C "$up2" tag -a -m release v0.20.0
  url="file://$up2"; is_windows && url="file:///$(npath "$up2")"
  if git clone -q --depth 1 --branch v0.20.0 "$url" "$d/src3" 2>/dev/null; then
    fx_update "$c2" "$d/src3" "$d/m7" --plan; rc=$?
    expect_rc "t83: the release from a depth-1 clone: --plan exits 0" 0 "$rc" "$d/m7"
    log_has "t83: ... it says this source cannot tell whether it is a later build" "$d/m7" "This source cannot tell whether that is a later build"
    log_has "t83: ... and names a full clone of the release" "$d/m7" "clone the release in full (git clone <url> <dir>, no --depth, then git -C <dir> checkout v0.20.0)"
    log_lacks "t83: ... never older or unrelated" "$d/m7" "older than, or unrelated to"
    log_lacks "t83: ... nor --plan --force" "$d/m7" "--plan --force"
  elif is_windows; then skip "t83: the depth-1 clone (a file:// URL to an MSYS path)"
  else bad "t83: (setup) a depth-1 clone of the release"; fi
  git -C "$src2" fetch -q --tags origin && git -C "$src2" -c advice.detachedHead=false checkout -q v0.20.0
  fx_update "$c2" "$src2" "$d/m8" --plan; rc=$?
  expect_rc "t83: the same release from a full clone: --plan exits 0" 0 "$rc" "$d/m8"
  log_has "t83: ... a later build of v0.20.0" "$d/m8" "a later build of v0.20.0: --plan --force"
}

# --- t84 ---------------------------------------------------------------------------------
# t84_refused <label> <install> <log> <exit>: refused, nothing written, no maintainer flag named
t84_refused() {
  expect_rc "t84 ($1): refused (exit 1)" 1 "$4" "$3"
  same "t84 ($1): ... nothing is written" "0.19.0 no plan" "$(ver_of "$2") $([ -e "$(upg "$2" plan.tsv)" ] && echo plan.tsv || echo no plan)"
  log_lacks "t84 ($1): ... and --allow-untagged-source is not named" "$3" "--allow-untagged-source"
}
t84_tag_a() { git -c user.email=fixture@example.com -c user.name=Fixture -c tag.gpgsign=false -C "$1" tag -a -m rc "${@:2}"; }   # <clone> <tag> [<commit>]: an annotated tag made in a clone
t84_rc_tag_refusals() {
  local d="$WORK/t84" rc; local up="$d/up" c="$d/c"
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_release "$up" 0.20.0 --no-tag
  fx_set_line "$up/$G" 25 "gamma upstream twenty-five"; fx_release "$up" 0.20.0 --no-tag
  fx_consumer "$c" "$up" v0.19.0
  # a lightweight candidate tag at a detached HEAD
  git clone -q "$up" "$d/sa" && git -C "$d/sa" tag v0.20.0-rc.1 && git -C "$d/sa" checkout -q --detach || bad "t84 (lightweight): (setup) the clone"
  fx_update "$c" "$d/sa" "$d/la" --plan; rc=$?
  t84_refused "lightweight" "$c" "$d/la" "$rc"
  log_has "t84 (lightweight): ... it says the candidate is a lightweight tag" "$d/la" "v0.20.0-rc.1 at HEAD is a lightweight tag"
  log_has "t84 (lightweight): ... and how to check the clone out at the release" "$d/la" "git -C $(npath "$d/sa") checkout v0.20.0"
  # an annotated candidate of another version
  git clone -q "$up" "$d/sb" && t84_tag_a "$d/sb" v0.21.0-rc.1 && git -C "$d/sb" checkout -q --detach || bad "t84 (another version): (setup) the clone"
  fx_update "$c" "$d/sb" "$d/lb" --plan; rc=$?
  t84_refused "another version" "$c" "$d/lb" "$rc"
  log_has "t84 (another version): ... naming what it installs" "$d/lb" "is neither the release tag v0.20.0 nor an annotated release candidate v0.20.0-rc.<n>"
  # a malformed candidate suffix
  git clone -q "$up" "$d/sc" && t84_tag_a "$d/sc" v0.20.0-rc.x && git -C "$d/sc" checkout -q --detach || bad "t84 (rc.x): (setup) the clone"
  fx_update "$c" "$d/sc" "$d/lc" --plan; rc=$?
  t84_refused "rc.x" "$c" "$d/lc" "$rc"
  # an annotated candidate on an earlier commit, HEAD a later VERSION 0.20.0 commit
  git clone -q "$up" "$d/sd" && t84_tag_a "$d/sd" v0.20.0-rc.1 HEAD~1 && git -C "$d/sd" checkout -q --detach || bad "t84 (candidate elsewhere): (setup) the clone"
  fx_update "$c" "$d/sd" "$d/ld" --plan; rc=$?
  t84_refused "candidate elsewhere" "$c" "$d/ld" "$rc"
  log_has "t84 (candidate elsewhere): ... naming the candidate's checkout" "$d/ld" "checkout v0.20.0-rc.1"
  log_has "t84 (candidate elsewhere): ... only if the user chose one" "$d/ld" "only if the user chose one"
  # HEAD at the candidate while v0.20.0 is another commit (a lightweight tag made locally)
  git clone -q "$up" "$d/se" && t84_tag_a "$d/se" v0.20.0-rc.1 HEAD~1 && git -C "$d/se" tag v0.20.0 HEAD &&
    git -C "$d/se" -c advice.detachedHead=false checkout -q v0.20.0-rc.1 || bad "t84 (release on another commit): (setup) the clone"
  fx_update "$c" "$d/se" "$d/le" --plan; rc=$?
  t84_refused "release on another commit" "$c" "$d/le" "$rc"
  log_has "t84 (release on another commit): ... naming both" "$d/le" "but v0.20.0 is commit"
  log_has "t84 (release on another commit): ... and how to drop a tag made locally" "$d/le" "tag -d v0.20.0"
  # an annotated candidate at the tip of the checked-out branch (a plain full clone)
  git clone -q "$up" "$d/sf" && t84_tag_a "$d/sf" v0.20.0-rc.1 || bad "t84 (branch tip): (setup) the clone"
  fx_update "$c" "$d/sf" "$d/lf" --plan; rc=$?
  t84_refused "branch tip" "$c" "$d/lf" "$rc"
  log_has "t84 (branch tip): ... it says HEAD is a branch" "$d/lf" "HEAD is the branch main"
  log_has "t84 (branch tip): ... and how to check the candidate out on purpose" "$d/lf" "checkout v0.20.0-rc.1"
  # an annotated candidate at the detached HEAD of a depth-1 clone without an origin
  local url
  git clone -q "$up" "$d/sg0" && t84_tag_a "$d/sg0" v0.20.0-rc.1 || bad "t84 (shallow, no origin): (setup) the tagged clone"
  url="file://$d/sg0"; is_windows && url="file:///$(npath "$d/sg0")"
  if git clone -q --depth 1 --branch v0.20.0-rc.1 "$url" "$d/sg" 2>/dev/null && git -C "$d/sg" remote remove origin; then
    fx_update "$c" "$d/sg" "$d/lg" --plan; rc=$?
    t84_refused "shallow, no origin" "$c" "$d/lg" "$rc"
    log_has "t84 (shallow, no origin): ... it says a candidate installs only from a full clone" "$d/lg" "v0.20.0-rc.1 at HEAD is a release candidate, but this clone is shallow (or git cannot tell): a candidate installs only from a full clone"
    log_lacks "t84 (shallow, no origin): ... never that the candidate is not at HEAD" "$d/lg" "not at HEAD"
    log_has "t84 (shallow, no origin): ... and fetches from the release's URL" "$d/lg" "fetch --tags <url>"
    log_lacks "t84 (shallow, no origin): ... not from an origin it lacks" "$d/lg" "fetch --tags origin"
  elif is_windows; then skip "t84 (shallow, no origin): the depth-1 clone (a file:// URL to an MSYS path)"
  else bad "t84 (shallow, no origin): (setup) a depth-1 clone at the candidate"; fi
  # through update.ps1: the commands quote the source for PowerShell
  (cd "$c" && SUMELA_UPDATER_PS1="$REPO_ROOT/$W" fx_env "${BASH:-bash}" "$UPDATER" --source "$d/sa" --plan) < /dev/null > "$d/lh" 2>&1; rc=$?
  t84_refused "through update.ps1" "$c" "$d/lh" "$rc"
  log_has "t84 (through update.ps1): ... the source in PowerShell quotes" "$d/lh" "git -C '$(psq_text "$(npath "$d/sa")")' checkout v0.20.0"
}

# --- t85 ---------------------------------------------------------------------------------
t85_shallow_source_never_installs_a_candidate() {
  local d="$WORK/t85" rc url; local up="$d/up" c="$d/c" src="$d/shallow"
  base_upstream "$up"
  fx_set_line "$up/$A" 25 "alpha upstream twenty-five"; fx_release "$up" 0.20.0
  fx_set_line "$up/$A" 26 "alpha candidate twenty-six"; fx_release "$up" 0.21.0 --no-tag
  git -C "$up" tag -a -m rc v0.21.0-rc.1
  url="file://$up"; is_windows && url="file:///$(npath "$up")"
  if ! git clone -q --depth 1 "$url" "$src" 2>/dev/null; then
    if is_windows; then skip "t85: the shallow clone (a file:// URL to an MSYS path)"; return 0; fi
    bad "t85: (setup) a depth-1 clone of the upstream"; return 0
  fi
  # git auto-follows a tag at the tip; fetch it where a git version does not, so the case is exercised.
  [ "$(git -C "$src" cat-file -t refs/tags/v0.21.0-rc.1 2>/dev/null)" = tag ] ||
    git -C "$src" fetch -q --depth 1 origin "refs/tags/v0.21.0-rc.1:refs/tags/v0.21.0-rc.1"
  same "t85: (setup) the shallow clone holds the annotated candidate at its HEAD" "tag true" \
    "$(git -C "$src" cat-file -t refs/tags/v0.21.0-rc.1 2>/dev/null) $(git -C "$src" rev-parse --is-shallow-repository)"
  git_shim "$d/bin"
  fx_consumer "$c" "$up" v0.19.0
  (cd "$c" && PATH="$d/bin:$PATH" fx_env "${BASH:-bash}" "$UPDATER" --source "$src" --yes) < /dev/null > "$d/log" 2>&1; rc=$?
  expect_rc "t85: exit 0" 0 "$rc" "$d/log"
  same "t85: VERSION is the newest release's" 0.20.0 "$(ver_of "$c")"
  log_has "t85: it installs the newest release" "$d/log" "installing the newest release, v0.20.0"
  log_has "t85: ... and says a candidate never installs from a shallow clone" "$d/log" "never installs from a shallow clone"
  lacks_line "t85: no candidate content" "$c/$A" "alpha candidate twenty-six"
}

# --- t86 ---------------------------------------------------------------------------------
t86_partial_apply_names_resolve_first() {
  local d="$WORK/t86" rc lr lt; local up="$d/up" c="$d/c"
  wide_upstream "$up" conflict; wide_consumer "$c" "$up" conflict
  fx_update "$c" "$up" "$d/l1" --plan; fx_update "$c" "$up" "$d/l2" --apply-plan; rc=$?
  expect_rc "t86: (setup) the conflict waits (exit 3)" 3 "$rc" "$d/l2"
  lr="$(LC_ALL=C grep -n -- '--resolve' "$d/l2" | head -1 | cut -d: -f1)"
  lt="$(LC_ALL=C grep -n 'in a terminal' "$d/l2" | head -1 | cut -d: -f1)"
  if [ -n "$lr" ] && [ -n "$lt" ] && [ "$lr" -lt "$lt" ]; then ok "t86: the --resolve command comes before the terminal re-run"
  else bad "t86: the --resolve command comes before the terminal re-run (--resolve at line ${lr:-none}, the terminal at ${lt:-none})"; tail_log "$d/l2"; fi
  log_has "t86: ... the agent shows each one to the user" "$d/l2" "Show each one to the user"
  log_has "t86: ... and takes theirs or drop only with the path the user typed back" "$d/l2" "the path the user typed back"
}

# --- t87 ---------------------------------------------------------------------------------
t87_resolve_merge() {  # <install> <line>: the .merge of $A with its conflict block replaced by <line>
  local m; m="$(upg "$1" "$A.merge")"
  LC_ALL=C awk -v l="$2" '/^<<<<<<< / { skip = 1; print l; next } skip && /^>>>>>>> / { skip = 0; next } !skip { print }' "$m" > "$1.merge-resolved" &&
    cat "$1.merge-resolved" > "$m"
}
t87_verify_applied_names_and_checks_decided_rows() {
  local d="$WORK/t87" rc c n; local up="$d/up"
  base_upstream "$up"; fx_set_line "$up/$A" 10 "alpha upstream ten"; fx_release "$up" 0.20.0
  for c in "$d/m" "$d/t" "$d/r"; do
    fx_consumer "$c" "$up" v0.19.0
    fx_set_line "$c/$A" 10 "alpha local ten"; fx_commit "$c" fork
    fx_update "$c" "$up" "$c.l1" --plan; fx_update "$c" "$up" "$c.l2" --apply-plan
  done
  # merged: the .merge resolved by hand
  c="$d/m"; t87_resolve_merge "$c" "alpha local ten and upstream ten"
  fx_update "$c" "$up" "$d/m3" --resolve "$A" --take merged; rc=$?
  expect_rc "t87: (setup) --take merged stamps" 0 "$rc" "$d/m3"
  n="$(LC_ALL=C awk -F '\t' '!/^#/ { print NF }' "$(upg "$c" decisions.tsv)" | LC_ALL=C sort -u | tr '\n' ' ')"
  same "t87: decisions.tsv rows have four tab-separated fields" "4 " "$n"
  fx_update "$c" "$up" "$d/m4" --verify-applied; rc=$?
  expect_rc "t87: a decided merge verifies (exit 0)" 0 "$rc" "$d/m4"
  log_has "t87: ... and is named" "$d/m4" "1 decided by you (merged $A)"
  echo "a line after the decision" >> "$c/$A"
  fx_update "$c" "$up" "$d/m5" --verify-applied; rc=$?
  expect_rc "t87: a change after the decision fails it (exit 3)" 3 "$rc" "$d/m5"
  log_has "t87: ... named" "$d/m5" "changed since your decision: $A (merged)"
  # theirs
  c="$d/t"
  fx_update "$c" "$up" "$d/t3" --resolve "$A" --take theirs --confirm-path "$A"; rc=$?
  expect_rc "t87: (setup) --take theirs stamps" 0 "$rc" "$d/t3"
  fx_update "$c" "$up" "$d/t4" --verify-applied; rc=$?
  expect_rc "t87: a file taken from upstream by decision verifies (exit 0)" 0 "$rc" "$d/t4"
  log_has "t87: ... and is named" "$d/t4" "1 decided by you (theirs $A)"
  echo "a line after the decision" >> "$c/$A"
  fx_update "$c" "$up" "$d/t5" --verify-applied; rc=$?
  expect_rc "t87: ... a change after it fails (exit 3)" 3 "$rc" "$d/t5"
  log_has "t87: ... named" "$d/t5" "changed since your decision: $A (theirs)"
  # A .merge resolved with CRLF line ends, the decided file then rewritten with LF: the same text.
  c="$d/r"; t87_resolve_merge "$c" "alpha local ten and upstream ten"; fx_crlf "$(upg "$c" "$A.merge")"
  fx_update "$c" "$up" "$d/r3" --resolve "$A" --take merged; rc=$?
  expect_rc "t87: (setup) a CRLF merge stamps" 0 "$rc" "$d/r3"
  tr -d '\r' < "$c/$A" > "$d/r.lf" && cat "$d/r.lf" > "$c/$A"
  fx_update "$c" "$up" "$d/r4" --verify-applied; rc=$?
  expect_rc "t87: the decided file with its line ends changed still verifies (exit 0)" 0 "$rc" "$d/r4"
  log_has "t87: ... and is named" "$d/r4" "1 decided by you (merged $A)"
}

# --- t88 ---------------------------------------------------------------------------------
t88_help_lists_the_options() {
  local d="$WORK/t88" rc a; mkdir -p "$d"
  for a in --help -h; do
    (cd "$WORK/cwd" && "${BASH:-bash}" "$UPDATER" "$a") < /dev/null > "$d/l$a" 2>&1; rc=$?
    expect_rc "t88: $a exits 0 outside any install" 0 "$rc" "$d/l$a"
    log_has "t88: $a prints the usage" "$d/l$a" "Usage:"
    log_has "t88: ... --plan" "$d/l$a" "--plan"
    log_has "t88: ... --recover-forks" "$d/l$a" "--recover-forks"
    log_has "t88: ... and the exit codes" "$d/l$a" "Exit: 0"
    # every one-word option of the agent-mode block starts its description in --plan's column
    same "t88: ... each option's description in one column" 1 \
      "$(LC_ALL=C awk '/^Agent mode/ { p = 1 } p && /^  --[a-z-]+  +[^ ]/ { match($0, /^  --[a-z-]+  +/); print RLENGTH }' "$d/l$a" | sort -u | wc -l | tr -d ' ')"
  done
  (cd "$WORK/cwd" && "${BASH:-bash}" "$UPDATER" --plan --help) < /dev/null > "$d/l3" 2>&1; rc=$?
  expect_rc "t88: --help wins wherever it stands (--plan --help exits 0)" 0 "$rc" "$d/l3"
  (cd "$WORK/cwd" && "${BASH:-bash}" "$UPDATER" --bogus) < /dev/null > "$d/l4" 2>&1; rc=$?
  expect_rc "t88: an unknown option exits 1" 1 "$rc" "$d/l4"
  log_has "t88: ... naming --help" "$d/l4" "--help lists the options"
  log_has "t88: ... of the running update.sh" "$d/l4" "bash $(printf '%q' "$UPDATER") --help"
}

# --- t89 ---------------------------------------------------------------------------------
# A decision settles a row that waits in the plan it was taken under. A later build of the same
# version (rc.1, then rc.2) that writes the decided file (apply, add) or keeps it as a plain fork
# checks it as its own row, never as the earlier decision left it.
t89_decisions_of_an_earlier_build_never_fail_verify() {
  local d="$WORK/t89" rc c; local up="$d/up" src="$d/src"
  base_upstream "$up"
  fx_set_line "$up/$A" 10 "alpha upstream ten"; fx_set_line "$up/$B" 10 "beta upstream ten"
  rm -rf "$up/.sumela/skills/gamma"; mkdir -p "$up/scripts/lib"
  printf '0.20.0\t%s\t%s\n' "$G" "$A" > "$up/scripts/lib/sumela-removed-files.list"
  fx_release "$up" 0.20.0 --no-tag && git -C "$up" tag -a -m rc1 v0.20.0-rc.1 && git clone -q "$up" "$src" &&
    git -C "$src" -c advice.detachedHead=false checkout -q v0.20.0-rc.1 || { bad "t89: (setup) the rc.1 fixture"; return 0; }
  # t: A conflicts, taken from upstream; l: B conflicts, kept, then edited and committed;
  # p: the retired G, forked here, is a carry row, dropped.
  fx_consumer "$d/t" "$up" v0.19.0; fx_set_line "$d/t/$A" 10 "alpha local ten"; fx_commit "$d/t" fork
  fx_consumer "$d/l" "$up" v0.19.0; fx_set_line "$d/l/$B" 10 "beta local ten"; fx_commit "$d/l" fork
  fx_consumer "$d/p" "$up" v0.19.0; fx_set_line "$d/p/$G" 3 "gamma local three"; fx_commit "$d/p" fork
  for c in t l p; do
    fx_update "$d/$c" "$src" "$d/$c.l1" --plan; fx_update "$d/$c" "$src" "$d/$c.l2" --apply-plan; rc=$?
    expect_rc "t89 ($c): (setup) rc.1's row waits (exit 3)" 3 "$rc" "$d/$c.l2"
  done
  fx_update "$d/t" "$src" "$d/t.l3" --resolve "$A" --take theirs --confirm-path "$A"; rc=$?
  expect_rc "t89 (t): (setup) --take theirs stamps rc.1" 0 "$rc" "$d/t.l3"
  fx_update "$d/l" "$src" "$d/l.l3" --resolve "$B" --take local; rc=$?
  expect_rc "t89 (l): (setup) --take local stamps rc.1" 0 "$rc" "$d/l.l3"
  fx_update "$d/p" "$src" "$d/p.l3" --resolve "$G" --take drop --confirm-path "$G"; rc=$?
  expect_rc "t89 (p): (setup) --take drop stamps rc.1" 0 "$rc" "$d/p.l3"
  for c in t l p; do
    fx_commit "$d/$c" "upgrade to v0.20.0 (rc.1)"
    fx_update "$d/$c" "$src" "$d/$c.l4" --verify-applied; rc=$?
    expect_rc "t89 ($c): (setup) rc.1's decision verifies" 0 "$rc" "$d/$c.l4"
  done
  fx_set_line "$d/l/$B" 3 "beta local three, after the decision"; fx_commit "$d/l" "edit the kept fork"
  # rc.2: A changes elsewhere, G is back; B is as rc.1 had it.
  fx_set_line "$up/$A" 30 "alpha rc2 thirty"; git -C "$up" checkout -q v0.19.0 -- .sumela/skills/gamma
  fx_release "$up" 0.20.0 --no-tag && git -C "$up" tag -a -m rc2 v0.20.0-rc.2 && git -C "$src" fetch -q --tags origin &&
    git -C "$src" -c advice.detachedHead=false checkout -q v0.20.0-rc.2 || { bad "t89: (setup) the rc.2 fixture"; return 0; }
  for c in t l p; do
    fx_update "$d/$c" "$src" "$d/$c.l5" --plan --force; rc=$?
    expect_rc "t89 ($c): --plan --force from rc.2 exits 0" 0 "$rc" "$d/$c.l5"
    fx_update "$d/$c" "$src" "$d/$c.l6" --apply-plan; rc=$?
    expect_rc "t89 ($c): ... --apply-plan exits 0" 0 "$rc" "$d/$c.l6"
  done
  same "t89 (t): rc.2 writes A (an apply row: A is rc.1's copy)" apply "$(plan_action "$d/t" "$A")"
  has_line "t89 (t): ... A is rc.2's copy" "$d/t/$A" "alpha rc2 thirty"
  same "t89 (l): rc.2 keeps B (a fork upstream did not change)" keep "$(plan_action "$d/l" "$B")"
  has_line "t89 (l): ... B keeps the edit made after the decision" "$d/l/$B" "beta local three, after the decision"
  same "t89 (p): rc.2 adds G back" add "$(plan_action "$d/p" "$G")"
  exists "t89 (p): ... G is there" "$d/p/$G"
  for c in t l p; do
    fx_update "$d/$c" "$src" "$d/$c.l7" --verify-applied; rc=$?
    expect_rc "t89 ($c): --verify-applied after rc.2 exits 0" 0 "$rc" "$d/$c.l7"
    log_has "t89 ($c): ... upgrade complete" "$d/$c.l7" "verified: upgrade complete 0.20.0"
    log_lacks "t89 ($c): ... and names no decision of rc.1's plan as rc.2's" "$d/$c.l7" "decided by you"
  done
  # rc.2's own rows are still checked.
  echo "a line after rc.2" >> "$d/t/$A"
  fx_update "$d/t" "$src" "$d/t.l8" --verify-applied; rc=$?
  expect_rc "t89 (t): A changed after rc.2 fails (exit 3)" 3 "$rc" "$d/t.l8"
  log_has "t89 (t): ... as rc.2's apply row" "$d/t.l8" "no longer as the upgrade left it: $A (apply)"
  echo "a line after rc.2" >> "$d/l/$B"
  fx_update "$d/l" "$src" "$d/l.l8" --verify-applied; rc=$?
  expect_rc "t89 (l): B changed after rc.2 fails (exit 3)" 3 "$rc" "$d/l.l8"
  log_has "t89 (l): ... as rc.2's kept fork" "$d/l.l8" "changed since the upgrade: $B (kept: fork)"
}

# --- t90 ---------------------------------------------------------------------------------
t90_memory_line_only_where_the_plugin_ran() {
  local d="$WORK/t90" m=.sumela/memory-plugins/qdrant-session-memory/scripts/migrate-collections.py; local up="$d/up" c="$d/c"
  fx_upstream "$up"; mkdir -p "$up/${m%/*}"; echo 'print("stub")' > "$up/$m"; fx_release "$up" 0.19.0
  fx_set_line "$up/$A" 25 "alpha upstream"; fx_release "$up" 0.20.0; fx_consumer "$c" "$up" v0.19.0
  fx_update "$c" "$up" "$d/l1" --plan; log_lacks "t90: vendored, never set up here: no Memory line" "$d/l1" "Memory:"
  git -C "$c" worktree add -q -b topic "$c-wt" HEAD
  echo ".sumela/_migration/" >> "$c/.git/info/exclude"; mkdir -p "$c/.sumela/_migration"
  fx_update "$c" "$up" "$d/l2" --plan; log_has "t90: once it ran on this machine: the line" "$d/l2" "Memory:   no step"
  fx_update "$c-wt" "$up" "$d/l3" --plan; log_has "t90: ... in a linked worktree too (the main checkout holds the sign)" "$d/l3" "Memory:   no step"
}

# --- t91 ---------------------------------------------------------------------------------
t91_ignored_file_is_not_called_deleted() {
  local d="$WORK/t91" rc K=docs/second-brain/template/artifacts/.gitkeep; local up="$d/up" c="$d/c"
  fx_upstream "$up"; mkdir -p "$up/${K%/*}"; : > "$up/$K"; fx_release "$up" 0.19.0
  fx_set_line "$up/$A" 25 "alpha upstream"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0
  # The project never committed it: it ignores artifacts/. Its history is rewritten without the file.
  echo "artifacts/" >> "$c/.gitignore"; git -C "$c" rm -q -f "$K"; git -C "$c" rm -q -f "$B"; git -C "$c" add -A
  git -C "$c" commit -q --amend -m "install, artifacts/ ignored"; cp "$up/$B" "$c/$B" 2>/dev/null || { mkdir -p "$(dirname "$c/$B")"; cp "$up/$B" "$c/$B"; }
  fx_commit "$c" "beta back"; git -C "$c" rm -q "$B"; fx_commit "$c" "beta deleted"
  fx_update "$c" "$up" "$d/l1" --plan; rc=$?
  expect_rc "t91: --plan exits 0" 0 "$rc" "$d/l1"
  log_has "t91: only the file the project deleted is called deleted" "$d/l1" "1 file(s) you deleted come back"
  log_has "t91: ... the ignored one is named as such" "$d/l1" "1 file(s) your .gitignore ignores, never committed here"
  log_has "t91: ... on its row" "$d/l1" "$K  (gitignored in this project, never committed)"
  fx_update "$c" "$up" "$d/l2" --apply-plan --without readd; rc=$?
  expect_rc "t91: --without readd leaves it out" 0 "$rc" "$d/l2"; absent "t91: ... it is not written" "$c/$K"
}

# --- t92 ---------------------------------------------------------------------------------
t92_plan_in_the_main_checkout_names_the_procedure() {
  local d="$WORK/t92" rc; local up="$d/up" c="$d/c"
  base_upstream "$up"; mkdir -p "$up/scripts/sumela-migrations"; printf '```sumela-step\nid: upgrade-01\n```\n' > "$up/scripts/sumela-migrations/upgrade.md"
  fx_set_line "$up/$A" 25 "alpha upstream"; fx_release "$up" 0.20.0; fx_consumer "$c" "$up" v0.19.0
  git -C "$c" worktree add -q -b topic "$c-wt" HEAD
  fx_update "$c" "$up" "$d/l1" --plan; rc=$?
  expect_rc "t92: --plan in the main checkout exits 0" 0 "$rc" "$d/l1"
  log_has "t92: ... names the release's procedure" "$d/l1" "upgrade by $(npath "$up")/scripts/sumela-migrations/README.md"
  log_lacks "t92: ... never --apply-plan here" "$d/l1" "Apply it:"
  fx_update "$c-wt" "$up" "$d/l2" --plan; log_has "t92: in a linked worktree, where the procedure applies: the command" "$d/l2" "Apply it:"
}

# --- t94 ---------------------------------------------------------------------------------
t94_recover_forks_of_a_stamp_below_the_release() {
  local d="$WORK/t94" rc from f; local up="$d/up" c="$d/c"
  base_upstream "$up"; fx_set_line "$up/$A" 25 "alpha 0.20.0"; fx_release "$up" 0.20.0
  fx_consumer "$c" "$up" v0.19.0; fx_set_line "$c/$A" 5 "alpha local five"; fx_commit "$c" "fork alpha"
  from="$(git -C "$c" rev-parse HEAD)"
  for f in "$A" .sumela/VERSION; do git -C "$up" show "v0.20.0:$f" > "$c/$f"; done; fx_commit "$c" "an older updater: 0.20.0"
  fx_set_line "$up/$A" 15 "alpha 0.20.1"; fx_release "$up" 0.20.1
  fx_update "$c" "$up" "$d/l1" --recover-forks --from "$from"; rc=$?
  expect_rc "t94: --recover-forks plans (exit 0)" 0 "$rc" "$d/l1"
  fx_update "$c" "$up" "$d/l2" --apply-plan; rc=$?; expect_rc "t94: ... and applies" 0 "$rc" "$d/l2"
  has_line "t94: the fork's line is back" "$c/$A" "alpha local five"
  has_line "t94: ... beside v0.20.0's" "$c/$A" "alpha 0.20.0"
  fx_commit "$c" "the fork is back"
  fx_update "$c" "$up" "$d/l3" --plan; rc=$?; expect_rc "t94: the upgrade then plans" 0 "$rc" "$d/l3"
  same "t94: ... and merges the fork" merge "$(plan_action "$c" "$A")"
}

# --- t95 ---------------------------------------------------------------------------------
t95_recover_forks_takes_the_live_schema() {
  local d="$WORK/t95" rc v c from; local up="$d/up" L=docs/second-brain/wiki/_SCHEMA.md T=docs/second-brain/template/wiki/_SCHEMA.md
  fx_upstream "$up"; fx_release "$up" 0.18.0; fx_set_line "$up/$T" 20 "schema 0.19.0"; fx_release "$up" 0.19.0
  fx_set_line "$up/$T" 25 "schema 0.20.0"; fx_release "$up" 0.20.0; fx_set_line "$up/$A" 15 "alpha 0.20.1"; fx_release "$up" 0.20.1
  for v in merge conflict older; do
    c="$d/$v"; fx_consumer "$c" "$up" v0.19.0; mkdir -p "$c/${L%/*}"; cp "$c/$T" "$c/$L"
    case "$v" in merge) fx_set_line "$c/$L" 5 "schema local five" ;; conflict) fx_set_line "$c/$L" 25 "schema local" ;; older) git -C "$up" show "v0.18.0:$T" > "$c/$L" ;; esac
    fx_commit "$c" "the live schema"; from="$(git -C "$c" rev-parse HEAD)"
    git -C "$up" show "v0.20.0:$T" > "$c/$T"; cp "$c/$T" "$c/$L"; echo 0.20.0 > "$c/.sumela/VERSION"; fx_commit "$c" "an older updater: 0.20.0"
    fx_update "$c" "$up" "$d/$v.l1" --recover-forks --from "$from"; rc=$?
    case "$v" in
      merge)
        expect_rc "t95: a forked live schema plans (exit 0)" 0 "$rc" "$d/$v.l1"; same "t95: ... as a merge" merge "$(plan_action "$c" "$L")"
        same "t95: ... nothing is written before the apply" "" "$(git -C "$c" status --porcelain)"
        fx_update "$c" "$up" "$d/$v.l2" --apply-plan; rc=$?; expect_rc "t95: --apply-plan exits 0" 0 "$rc" "$d/$v.l2"
        has_line "t95: the project's line is back" "$c/$L" "schema local five"; has_line "t95: ... beside the release's" "$c/$L" "schema 0.20.0"
        same "t95: ... and no other file changed" " M $L" "$(git -C "$c" status --porcelain)" ;;
      conflict)
        expect_rc "t95: a conflict waits (exit 3)" 3 "$rc" "$d/$v.l1"; fx_update "$c" "$up" "$d/$v.l2" --apply-plan
        has_line "t95: ... the committed file stays" "$c/$L" "schema 0.20.0"
        fx_update "$c" "$up" "$d/$v.l3" --resolve "$L" --take local; rc=$?; expect_rc "t95: --resolve local settles it" 0 "$rc" "$d/$v.l3"
        has_line "t95: ... with the project's copy" "$c/$L" "schema local" ;;
      older) expect_rc "t95: a live file that was an earlier template: exit 0" 0 "$rc" "$d/$v.l1"; log_has "t95: ... nothing to recover" "$d/$v.l1" "Nothing to recover" ;;
    esac
  done
}

t95_a_record_that_does_not_list_the_schema() {  # v0.16 to v0.18 copied the template and did not record it
  local d="$WORK/t95r" rc; local up="$d/up" c="$d/c" L=docs/second-brain/wiki/_SCHEMA.md T=docs/second-brain/template/wiki/_SCHEMA.md
  fx_upstream "$up"; fx_release "$up" 0.17.0; fx_set_line "$up/$T" 20 "schema 0.18.0"; fx_set_line "$up/$A" 25 "alpha 0.18"; fx_release "$up" 0.18.0
  fx_set_line "$up/$A" 15 "alpha 0.20.1"; fx_release "$up" 0.20.1
  fx_consumer "$c" "$up" v0.17.0; mkdir -p "$c/${L%/*}"; cp "$c/$T" "$c/$L"; fx_set_line "$c/$L" 5 "schema local five"; fx_commit "$c" "the live schema"
  fx_old_updater_pass "$c" "$up" v0.18.0 "$A" "$T"; cp "$c/$T" "$c/$L"; fx_commit "$c" "an older updater: 0.18.0"
  fx_update "$c" "$up" "$d/l1" --recover-forks; rc=$?; expect_rc "t95: a record that does not list the live schema: a plan (exit 0)" 0 "$rc" "$d/l1"
  same "t95: ... with the schema in it" merge "$(plan_action "$c" "$L")"
}

# --- t93 ---------------------------------------------------------------------------------
t93_candidate_labels_its_markers_and_stays_the_base() {
  local d="$WORK/t93" rc sha rel; local up="$d/up" src="$d/src" c="$d/c" m="$d/merged" clean="$d/clean"
  rc_fixture "$up" "$src" || { bad "t93: (setup) the candidate fixture"; return 0; }
  sha="$(git -C "$up" rev-parse 'v0.20.0-rc.1^{commit}')"
  fx_consumer "$c" "$up" v0.19.0; fx_set_line "$c/$A" 25 "alpha local"; fx_commit "$c" "fork"
  fx_update "$c" "$src" "$d/l1" --plan
  has_line "t93: a canary's conflict markers name the candidate" "$(upg "$c" "$A.merge")" ">>>>>>> upstream v0.20.0-rc.1"
  # A canary merged by mistake: v0.20.0 in name, the candidate's files, its ledger, no record. The
  # release then changed A again, and 0.20.1 more.
  fx_consumer "$m" "$up" "$sha"; mkdir -p "$m/.sumela/migrations-applied"
  printf 'status: done\nat: x\nversion: 0.20.0\nsource: v0.20.0-rc.1 %s\n' "$sha" > "$m/.sumela/migrations-applied/upgrade-03@0.20.0"; fx_commit "$m" "the canary, merged"
  fx_set_line "$up/$A" 25 "alpha release twenty-five"; fx_release "$up" 0.20.0; rel="$(git -C "$up" rev-parse HEAD)"
  fx_consumer "$clean" "$up" v0.20.0; mkdir -p "$clean/.sumela/migrations-applied"
  cp "$m/.sumela/migrations-applied/upgrade-03@0.20.0" "$clean/.sumela/migrations-applied/"; fx_commit "$clean" "brought to the release since"
  fx_update "$m" "$up" "$d/l2" --plan; log_has "t93: the release over a merged canary: a later build, with the command" "$d/l2" "a later build of v0.20.0: --plan --force"
  fx_set_line "$up/$A" 25 "alpha 0.20.1 twenty-five"; fx_release "$up" 0.20.1
  fx_update "$m" "$up" "$d/l3" --plan; rc=$?
  expect_rc "t93: the next release over a merged canary plans" 0 "$rc" "$d/l3"
  log_has "t93: ... from the candidate's commit" "$d/l3" "Base:     a release candidate of v0.20.0, as the committed ledger says (${sha:0:12})"
  same "t93: ... so its file is an update, no conflict" apply "$(plan_action "$m" "$A")"
  fx_update "$m" "$up" "$d/l4" --plan-check; rc=$?; expect_rc "t93: ... and the plan checks" 0 "$rc" "$d/l4"
  fx_update "$clean" "$up" "$d/l5" --plan
  log_has "t93: an install brought to the release since keeps the release as its base" "$d/l5" "Base:     v0.20.0 (${rel:0:12})"
  same "t93: ... its file is an update" apply "$(plan_action "$clean" "$A")"
}

CASES="t01_unmodified_applies t02_fork_kept_when_upstream_unchanged t02b_deleted_file_is_readd_and_yes_never_readds
t03_clean_merge_keeps_local_lines t04_conflict_keeps_local t04b_rerun_after_partial_keeps_merging
t04c_no_terminal_never_overwrites t04d_edited_merge_survives_a_rerun t04e_unanswered_gitignore_prompt_adds_nothing
t04f_stale_merge_never_offered t04g_resolved_merge_survives_later_runs t05_crlf_local_is_unmodified t06_collision_host_file_kept t07_wrong_base_disables_merge
t07b_vouched_file_reforked_in_upgrade_commit t07c_one_differing_vouched_file_is_a_fork t07d_unfinished_record_never_vouches
t07e_upgraded_bytes_are_no_evidence_of_a_wrong_base t08_self_heal_restores_fork
t08b_self_heal_after_a_pass_from_a_non_tag_commit t08c_self_heal_with_export_ignore t08d_incomplete_upstream_tree_fails_closed
t08e_self_heal_respects_committed_deletion t08f_self_heal_warns_about_staged_overwrites t08g_self_heal_afterpass_waits_across_runs
t08h_self_heal_keeps_your_uncommitted_change t08i_gitignored_live_file_is_never_deleted
t08j_self_heal_restores_before_the_questions t08k_untracked_upstream_copy_is_never_removed
t08l_waiting_row_survives_a_cleaned_upgrade_dir t08m_older_upstream_version_is_your_revert t09_removed_list
t09b_self_heal_keeps_retired_fork t09c_self_heal_keeps_your_edit_to_a_retired_file
t09d_self_heal_retired_afterpass_is_a_carry_row t10_binary_not_merged t11_monorepo_subdir_install
t12_interactive_skip_all_does_not_stamp t13_interactive_keep_is_deliberate t13b_interactive_enter_only_never_overwrites
t13c_interactive_theirs_needs_the_typed_path t13d_interactive_merged_refuses_markers t13e_piped_yes_never_loops t14_ambiguous_tag_files
t15_core_files_list_unchanged t16_base_from_record_commit_preferred t16b_updater_change_defers_stamp_until_rerun
t16c_release_updater_finishes_in_one_pass t16d_updater_floor_never_installs_an_old_updater t16e_older_source_is_refused
t16f_force_rerun_of_an_uncommitted_upgrade t16g_patched_updater_converges t16h_partial_pass_names_the_new_updater
t16i_cut_during_the_record_write_leaves_no_temp_file t27_merged_hook_keeps_mode t28_dirty_source_refused
t28b_untagged_source_refused_shallow_clone_resolves_release t29_merge_pin_violation_becomes_conflict
t30_removed_fork_with_successor_is_carry t30b_removed_list_ignores_non_core_paths t31_schema_three_way_keeps_local_edit
t32_rc_tag_never_discovered t17_no_tty_refuses_exit2_changes_nothing t18_plan_then_apply_equals_interactive
t19_plan_summary_under_2k t20_stale_plan_exit4 t21_resolve_three_modes t22_yes_applies_only_safe_rows_exit3
t23_partial_then_rerun_resumes t24_undo_plan_restores_tree t25_rollback_to_keeps_updater_floor
t26_transition_from_v019_shaped_consumer t33_plan_refuses_when_base_has_release_exit5
t34_recover_forks_after_committed_overwrite t35_verify_applied_and_stage
t36_runtime_dirs_self_ignored_without_gitignore_reconcile t37_plan_lists_merged_instruction_files_and_mirrors
t38_text_mode_awk_changes_nothing t39_resolve_refuses_a_tree_without_the_upgrade t40_undo_after_stage_restores_the_index
t41_undo_keeps_edits_made_after_the_run t42_undo_outside_git_stops_at_the_last_finished_run t43_forged_plan_rows_are_refused
t44_undo_refuses_without_its_copies t45_stale_temp_files_are_swept t46_symlinked_core_dir_is_never_written
t47_shared_rules_sync_is_undone t48_stage_never_stages_what_the_run_left_alone t49_cut_before_the_stamp_is_no_older_updater_pass
t50_resolve_guards_merged_drop_and_retag t51_recover_forks_leaves_a_fork_you_replaced t52_verify_after_a_decision_on_an_edited_file
t53_head_moves_mid_upgrade t54_stage_sets_the_executable_bit_without_filemode t55_resolve_without_source_takes_the_target_release
t56_registry_parity_per_mode t57_rollback_through_the_plan t58_plan_on_a_current_install t19b_plan_output_stays_small_with_many_warnings
t59_install_path_with_a_quote t60_executable_bit_without_filemode t61_stage_leaves_out_an_ignored_non_ascii_path
t62_apply_plan_never_migrates_qdrant t63_resolve_a_carry_row_keep_or_drop t64_apply_plan_without_schema_and_readd
t65_plain_rerun_in_a_terminal_resumes t66_merge_that_equals_local_holds t67_plan_after_the_stamp_keeps_the_upgrade_plan
t68_base_merge_touching_a_written_file t69_parity_runs_after_the_updater_library t70_undo_after_a_gitignore_reconcile
t71_refused_undo_changes_nothing t72_forged_manifest_never_touches_an_overlay_rule t73_plan_summary_lists_waiting_rows_first
t74_undo_after_the_commit_and_a_later_edit_refuses t75_resolve_refuses_a_merged_file_back_to_its_base
t76_merged_file_edited_before_resolve_needs_one_replan t77_plan_check_after_the_stamp_says_complete
t78_old_update_ps1_is_replaced_floored_or_kept_with_a_warning t79_recover_forks_never_restores_an_old_updater
t80_relative_source_from_a_subdirectory t81_commands_in_powershell_form_through_update_ps1
t82_msys_argument_conversion_changes_nothing t83_rc_tag_at_head_is_a_canary_source t84_rc_tag_refusals
t85_shallow_source_never_installs_a_candidate t86_partial_apply_names_resolve_first
t87_verify_applied_names_and_checks_decided_rows t88_help_lists_the_options
t89_decisions_of_an_earlier_build_never_fail_verify t90_memory_line_only_where_the_plugin_ran
t91_ignored_file_is_not_called_deleted t92_plan_in_the_main_checkout_names_the_procedure
t93_candidate_labels_its_markers_and_stays_the_base t94_recover_forks_of_a_stamp_below_the_release
t95_recover_forks_takes_the_live_schema
t95_a_record_that_does_not_list_the_schema"

echo "scripts/update.sh three-way merge (R1-04), agent mode, undo and rollback (R1-05)"
for t in $CASES; do
  if [ $# -gt 0 ]; then
    want=false
    for pre in "$@"; do case "$t" in "$pre"*) want=true ;; esac; done
    [ "$want" = true ] || continue
  fi
  echo "== $t"
  "$t"
done
echo ""
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
