#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# tests/test_migrate_runner.sh — the migration runner, scripts/sumela-migrate.sh (R1-08).
#
# A release ships machine-readable notes (scripts/sumela-migrations/upgrade.md and <X.Y.Z>.md);
# the consumer's agent runs them with the runner: plan, then show, run, verify and record per
# step. This suite builds synthetic upstreams (tagged repositories whose notes run small tools),
# clones of them, and synthetic projects whose .sumela/upstream.conf names the upstream, and pins:
#   - the format and the lint (required keys, ids, requires, expect forms, placeholders, the
#     strict read-only shapes behind consent: none, for run, run.ps1, verify and verify.ps1,
#     in plain ASCII words only: every refused character class on its own), CRLF-tolerant;
#   - the selection: phase, version (from exclusive), id, requires; post-update steps after the
#     apply stamps VERSION; developer steps a teammate skipped; until; declined steps listed; a
#     resumed session; a 0.19 -> latest jump with {TARGET} in one worktree [RU-I1][RU-I2];
#   - the guards: requires met only by done; repo steps only in the upgrade worktree, never after
#     it is gone, on a branch that tracks nothing else; a fail-closed consent gate, run: - steps
#     included; verification by artifact; both ledgers; pre-satisfied developer steps through
#     the read-only gate only; rollback that removes the ledger entry first and restores it on
#     failure; the state kept until the merge reaches the main checkout, then retired;
#   - the trust checks: a clean clone of the project's upstream (or the --trust-origin URL) at an
#     annotated release tag that this URL confirms (an RC is accepted), none of the clone's own
#     git configuration trusted (fsmonitor, insteadOf), notes read from regular blobs at HEAD,
#     installed notes unmodified, --allow-untagged only with SUMELA_MIGRATE_ALLOW_UNTAGGED,
#     credentials never printed, control characters refused [RU-M10]; paths with spaces and
#     quotes reach the steps intact;
#   - Windows: the runner hands git, records and prints native paths (C:/x), from a checkout whose
#     path Git Bash would not convert (' and `); a local origin matches the upstream in any
#     spelling of the same path and in no other (simulated with uname and cygpath stand-ins
#     elsewhere); git that cannot enter the checkout, or is older than 2.31, is named as such;
#     CRLF state, upstream.conf and ledger files read as LF ones;
#   - since v0.20.0-rc.2 (R1-15): an install whose committed VERSION reached the release through a
#     commit without the procedure (no .sumela/migrations-applied/*@<target>) plans its repo steps
#     from the version before that commit (a commit that changed only line ends or blanks is
#     skipped, a merge commit counts, a ledger or a fresh install at the release is current), is
#     complete only once a ledger of the target is committed, and an upgrade worktree whose base
#     holds that commit prints the git revert that undoes it (keeping the paths it changed outside
#     SumelaOS as literal pathspecs, a path holding [ or * included, reverting with the prompt an
#     IDE mirror it changed only within its marked block, and printing none while the release clone
#     cannot tell those paths from SumelaOS's) and refuses run, verify and record of every later
#     repo step until it is committed (rollback is never gated); a mirror whose bytes outside its
#     block changed (a line moved across it, a CR, a trailing blank line) is the project's and
#     kept; a commit the upgrade worktree made without its ledgers is told to commit them, never
#     undone, also once its pull request is merged into the base (set worktree= records the commit
#     the worktree started from, kept when the same worktree is recorded again at its path or
#     moved, upgrade-03 recorded done, and the branch's reflog shows that commit made there, or,
#     only without a reflog that reaches back to start, neither the base nor another ref holds
#     it; a stamp that came in after start otherwise, by a fast-forward, a merge or a rebase, of
#     the base or of origin/main while the base is main, or that a squash merge, a cherry-pick -n,
#     an amend or an older updater committed on the branch before upgrade-03 was recorded, gets
#     the undo with both readings; a state without start keeps none and says the base decided),
#     with upgrade-07's push only once every step before it is recorded (a declined one
#     included, unless upgrade-07 requires it, as a not-applicable one it requires); upgrade-01's
#     and upgrade-02's committed ledgers hide no stamp; a stamp merged in once the branch was at
#     the target (after its own VERSION commit, or the host's "Update branch"), or rebased under
#     the upgrade commit, gets the checkout of the upgrade's copies of the SumelaOS files it gave
#     the branch (from the merge's first parent, or the reflog's commit before the rebase), or of
#     the copy from before the stamp where the upgrade left a file alone and the base changed it
#     (a fork a teammate extended, an IDE mirror's text outside its block), never a revert; a file
#     both sides changed, or a rebase without a reflog, is a note that holds no step back; the
#     upgrade's own commit rewritten by the host's "Update with rebase" is no stamp; before
#     upgrade-03 is recorded, a rewritten commit names recording it as the other reading, which
#     goes through; the undo keeps a project path a later commit deleted or renamed as committed;
#     each printed commit keeps a form the repository's commit-message rules require, and only
#     the ledgers commit before upgrade-07's push says "upgrade to v<target>", so neither the
#     undo nor a commit made mid-procedure verifies upgrade-07, while upgrade-07's commit after a
#     commit that took every change (empty, or after the "so far" ledgers commit) does;
#     uncommitted SumelaOS writes in
#     the main checkout are a warning whose commands name the install root, never a refusal; a
#     local-path source is asked over git's file transport only for the exact path the user
#     confirmed (--trust-origin), and that path itself is asked, never upstream.conf's other
#     spelling of it (the refusal names the origin's path, and it and the warning name
#     upstream.conf's other one, never a file:// spelling of the same path); GIT_ALLOW_PROTOCOL is intersected with https, ssh, git and file (a logging
#     git, and git's own refusal of ext::, show what git is handed), and a missing local clone is
#     cloned again with --no-local; a release candidate
#     counts only at a detached HEAD of a full clone, and is refused once the origin has the
#     release; a candidate's state never continues under another tag, and a rollback of
#     upgrade-01 or set worktree= (another path, or a worktree made again at the same one) clears
#     the procedural steps; every repo ledger records its
#     source tag and commit;
#   - since v0.20.1 (R1-32): a `#@ platform: windows` developer step counts on Windows only, and lint
#     keeps such keys on #@ lines; upgrade-07's rollback undoes the upgrade commit, never a merge
#     above it; a stamp at v0.20.0 below the target plans v0.20.0's repo steps and names the forks it
#     overwrote with their recovery command, a project set up there, upgraded there or whose fork
#     was kept gets no warning; plan in the main checkout names a fork the merge lost to a stamp on
#     the base; a stamp rebased under an unledgered VERSION commit gets no revert; a rebase without
#     a reflog names only forks; a merged canary is named by its ledger; the live _SCHEMA.md counts
#     as one of those files, a release's own template in it never.
#
# Every fixture lives under one temporary directory; the state directory is redirected there.
# A fixture step that fails stops the suite at once, naming it (fx), instead of a cascade.
# Run from anywhere:  bash tests/test_migrate_runner.sh
# Exit 0 = all assertions passed, 1 = a failure (printed above).
# -----------------------------------------------------------------------------
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
RUNNER="$REPO_ROOT/scripts/sumela-migrate.sh"
[ -f "$RUNNER" ] || { echo "FAIL: $RUNNER missing"; exit 1; }
# shellcheck source=../scripts/lib/sumela-provenance.sh
. "$REPO_ROOT/scripts/lib/sumela-provenance.sh"
# shellcheck source=../scripts/lib/sumela-state.sh
. "$REPO_ROOT/scripts/lib/sumela-state.sh"

WORK="$(mktemp -d)" && [ -n "$WORK" ] && [ -d "$WORK" ] || { echo "FAIL: cannot create a temporary directory (mktemp -d)" >&2; exit 1; }
trap 'rm -rf "$WORK"' EXIT
WORK="$(cd "$WORK" && pwd -P)" && [ -n "$WORK" ] || { echo "FAIL: cannot enter the temporary directory" >&2; exit 1; }

PASS=0 FAIL=0
ok()   { echo "  PASS  $1"; PASS=$((PASS + 1)); }
bad()  { echo "  FAIL  $1"; FAIL=$((FAIL + 1)); }
same() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (expected '$2', got '$3')"; fi; }
has()  { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1 (wanted '$3' in:"; printf '%s\n' "$2" | tail -15 | sed 's/^/        /'; echo "        )" ;; esac; }
lacks() { case "$2" in *"$3"*) bad "$1 (did not want '$3' in:"; printf '%s\n' "$2" | tail -15 | sed 's/^/        /'; echo "        )" ;; *) ok "$1" ;; esac; }
# rc_is <label> <expected>: checks $RC from the last m call, and shows its output on a mismatch
rc_is() { if [ "$RC" = "$2" ]; then ok "$1"; else bad "$1 (expected exit $2, got $RC; output:"; printf '%s\n' "$OUT" | tail -20 | sed 's/^/        /'; echo "        )"; fi; }
mode_of() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }

case "$(uname -s 2>/dev/null)" in MINGW*|MSYS*|CYGWIN*) ON_WINDOWS=true ;; *) ON_WINDOWS=false ;; esac
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_PREFIX
export XDG_STATE_HOME="$WORK/state"
if [ "$ON_WINDOWS" = true ]; then
  mkdir -p "$WORK/localappdata"; LOCALAPPDATA="$(cygpath -w "$WORK/localappdata")"; export LOCALAPPDATA
fi
export GIT_ALLOW_PROTOCOL="file:https:ssh:git"     # the fixtures' upstreams are local paths
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=t@example.com
g() { git -c commit.gpgsign=false -c tag.gpgsign=false -c core.hooksPath="$WORK/no-hooks" -c init.defaultBranch=main "$@"; }
# np <path>: a path as git, and so the runner, prints it: C:/x on Windows, else as it is. Git Bash
# converts a POSIX path argument for git, but not one that holds ' ` * ? [ or ]: the fixtures
# hand git this form themselves.
np() { if [ "$ON_WINDOWS" = true ]; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
# crs <file>, lfs <file>: its number of CR bytes, of LF bytes. tr reads bytes as they are on Git
# Bash too; grep there does not see the CR of a CRLF line, so grep $'\r' cannot test for one.
crs() { LC_ALL=C tr -cd '\r' < "$1" | wc -c | tr -d ' '; }
lfs() { LC_ALL=C tr -cd '\n' < "$1" | wc -c | tr -d ' '; }
# crlf <file>: every line ends in CRLF (BINMODE=3: Git for Windows' awk reads and writes bytes as
# they are only with it)
crlf() { LC_ALL=C awk -v BINMODE=3 '{ sub(/\r$/, ""); printf "%s\r\n", $0 }' "$1" > "$1.crlf" && mv -f "$1.crlf" "$1"; }

# fx <command...>: one fixture step. The suite stops at the first one that fails, naming it:
# every later assertion would only fail with it and bury the cause. In a $( ) it ends the
# substitution; the marker then stops the suite at the next runner call.
FX_BROKEN="$WORK/fixture-broken"
fx_fail() {
  { printf '  FAIL  fixture: %s\n' "$1"
    echo "Result: $PASS passed, $((FAIL + 1)) failed (stopped at a fixture that could not be built)"; } >&2
  : > "$FX_BROKEN"
  exit 1
}
fx() { "$@" && return 0; fx_fail "$* (exit $?)"; }

# m <dir> <args...>: runs the runner from <dir>; $OUT holds stdout and stderr, $RC the exit code
m() {
  [ ! -e "$FX_BROKEN" ] || exit 1
  local d="$1"; shift; OUT="$(cd "$d" && bash "$RUNNER" "$@" 2>&1)"; RC=$?
}
# pending_ids: the ids of the "pending" lines of the last plan, space-separated
pending_ids() { printf '%s\n' "$OUT" | LC_ALL=C sed -n 's/^    \([^ ]*\)  .*consent=.*/\1/p' | tr '\n' ' ' | sed 's/ $//'; }

# --- Fixtures ----------------------------------------------------------------------------------
write_tools() {  # <dir>: the commands the synthetic notes run (from the step's checkout)
  mkdir -p "$1/tools"
  cat > "$1/tools/step.sh" <<'EOF'
#!/usr/bin/env bash
# step.sh <name>: one step's effect, in the step's checkout
printf '%s\n' "$1" >> order.log
: > "done-$1"
echo "step $1 ran"
EOF
  cat > "$1/tools/dryrun.sh" <<'EOF'
#!/usr/bin/env bash
# dryrun.sh --plan: the dry run, recorded as plan-<release>; --plan-check: its artifact (read-only)
v="$(tr -d '\r\n' < "$SUMELA_MIGRATE_SRC/.sumela/VERSION")"
if [ "${1:-}" = --plan-check ]; then if [ -f "done-plan-$v" ]; then echo ok; else echo "missing done-plan-$v"; fi; exit 0; fi
printf '%s\n' "plan-$v" >> order.log; : > "done-plan-$v"; echo "dry run for $v"
EOF
  cat > "$1/tools/validate.sh" <<'EOF'
#!/usr/bin/env bash
# validate.sh --check: the validation, recorded as validate-<release>; --status: its artifact (read-only)
v="$(tr -d '\r\n' < "$SUMELA_MIGRATE_SRC/.sumela/VERSION")"
if [ "${1:-}" = --status ]; then if [ -f "done-validate-$v" ]; then echo ok; else echo "missing done-validate-$v"; fi; exit 0; fi
printf '%s\n' "validate-$v" >> order.log; : > "done-validate-$v"; echo "validated $v"
EOF
  cat > "$1/tools/check.sh" <<'EOF'
#!/usr/bin/env bash
# check.sh <name>: the artifact step.sh leaves
if [ -f "done-$1" ]; then echo ok; else echo "missing done-$1"; fi
EOF
  cat > "$1/tools/apply.sh" <<'EOF'
#!/usr/bin/env bash
# apply.sh <version>: the apply step stamps VERSION
printf '%s\n' "apply-$1" >> order.log
: > "done-apply-$1"
printf '%s\n' "$1" > .sumela/VERSION
EOF
  cat > "$1/tools/args.sh" <<'EOF'
#!/usr/bin/env bash
# args.sh: its arguments, one per line, and the two runner variables
for a in "$@"; do printf 'arg=%s\n' "$a"; done
printf 'src=%s\nroot=%s\n' "$SUMELA_MIGRATE_SRC" "$SUMELA_MIGRATE_ROOT"
EOF
  cat > "$1/tools/step.ps1" <<'EOF'
# step.ps1 <name>: step.sh for the PowerShell runner (the same bytes)
param([string]$Name)
$utf8 = New-Object System.Text.UTF8Encoding $false
[IO.File]::AppendAllText((Join-Path (Get-Location).ProviderPath 'order.log'), "$Name`n", $utf8)
[IO.File]::WriteAllText((Join-Path (Get-Location).ProviderPath "done-$Name"), '', $utf8)
Write-Output "step $Name ran"
EOF
  cat > "$1/tools/check.ps1" <<'EOF'
# check.ps1 <name>: check.sh for the PowerShell runner
param([string]$Name)
if (Test-Path -LiteralPath (Join-Path (Get-Location).ProviderPath "done-$Name")) { Write-Output 'ok' } else { Write-Output "missing done-$Name" }
EOF
}

# The generic procedure, shaped like the shipped upgrade.md (7 steps; 07 is ledger: none).
write_generic() {  # <notes dir>
  mkdir -p "$1"
  cat > "$1/upgrade.md" <<'EOF'
# Synthetic upgrade procedure

```sumela-step
id: upgrade-01
title: Create the upgrade worktree for v{TARGET}
scope: repo
when: pre-update
consent: confirm
run: -
verify: git -C "{ROOT}" rev-parse --abbrev-ref HEAD
expect: match:upgrade-{TARGET}$
rollback: b="$(git -C "{ROOT}" rev-parse --abbrev-ref HEAD)" && c="$(git -C "{ROOT}" rev-parse --path-format=absolute --git-common-dir)" && cd "$c/.." && git worktree remove --force "{ROOT}" && git branch -D "$b"
agent: git worktree add --no-track -b <prefix>upgrade-{TARGET} <worktree> <base>, then set prefix= base= worktree=
```

```sumela-step
id: upgrade-02
title: Dry run
scope: repo
when: pre-update
requires: upgrade-01
consent: none
run: bash "{SRC}/tools/dryrun.sh" --plan
verify: bash "{SRC}/tools/dryrun.sh" --plan-check
expect: equals:ok
```

```sumela-step
id: upgrade-03
title: Apply
scope: repo
when: update
requires: upgrade-02
consent: confirm
run: bash "{SRC}/tools/apply.sh" "{TARGET}"
verify: bash "{SRC}/tools/check.sh" "apply-{TARGET}"
expect: equals:ok
rollback: bash -c "rm -f done-apply-{TARGET}"
```

```sumela-step
id: upgrade-04
title: Parity
scope: repo
when: post-update
requires: upgrade-03
consent: confirm
run: bash "{SRC}/tools/step.sh" "parity-{TARGET}"
run.ps1: & "{SRC}/tools/step.ps1" "parity-{TARGET}"
verify: bash "{SRC}/tools/check.sh" "parity-{TARGET}"
verify.ps1: & "{SRC}/tools/check.ps1" "parity-{TARGET}"
expect: equals:ok
rollback: bash -c "exit 7"
```

```sumela-step
id: upgrade-05
title: Mirrors
scope: repo
when: post-update
requires: upgrade-03
consent: confirm
run: bash "{SRC}/tools/step.sh" "mirrors-{TARGET}"
verify: bash "{SRC}/tools/check.sh" "mirrors-{TARGET}"
expect: equals:ok
```

```sumela-step
id: upgrade-06
title: Validate
scope: repo
when: post-update
requires: upgrade-04
consent: none
run: bash "{SRC}/tools/validate.sh" --check
verify: bash "{SRC}/tools/validate.sh" --status
expect: equals:ok
```

```sumela-step
id: upgrade-07
title: Commit
scope: repo
when: finalize
requires: upgrade-06
consent: confirm
ledger: none
run: -
verify: git -C "{ROOT}" log --first-parent --format=%s "$(git -C "{ROOT}" log -1 --first-parent --format=%H -- ".sumela/migrations-applied/upgrade-06@{TARGET}")^..HEAD"
expect: match:upgrade to v{TARGET}
rollback: s="$(git -C "{ROOT}" log -1 --first-parent --format=%H -- ".sumela/migrations-applied/upgrade-06@{TARGET}")" && c="$(git -C "{ROOT}" log --first-parent --format="%H %s" "$s^..HEAD" | grep -F "upgrade to v{TARGET}" | tail -n 1 | cut -d " " -f 1)" && if [ -z "$c" ]; then echo "no commit since upgrade-06 names the upgrade to v{TARGET}: nothing to undo" >&2; exit 1; elif [ -n "$(git -C "{ROOT}" rev-list --first-parent --merges "$c^..HEAD")" ]; then echo "a merge sits on the upgrade commit: undoing that commit would drop what the merge brought in. Discard the merge first if the user agrees, or fix forward" >&2; exit 1; else m="$(git -C "{ROOT}" log --first-parent --format="  %h %s" "$c..HEAD")"; h="$(git -C "{ROOT}" rev-parse HEAD)"; git -C "{ROOT}" reset --soft "$c^" && if [ -n "$m" ]; then echo "Besides the upgrade commit this took these later commits off the branch; their content stays staged, and $h still holds them:"; printf "%s\n" "$m"; fi; fi
agent: commit with a subject containing upgrade to v{TARGET}
```
EOF
}
# step_block <id> <scope> <when> <extra key: value lines...>: one step that runs step.sh v<id>
step_block() {
  local id="$1" sc="$2" wh="$3" l; shift 3
  printf '```sumela-step\nid: %s\ntitle: Step %s\nscope: %s\nwhen: %s\nconsent: confirm\n' "$id" "$id" "$sc" "$wh"
  for l in "$@"; do printf '%s\n' "$l"; done
  if [ "$sc" = repo ]; then
    printf 'run: bash "{SRC}/tools/step.sh" "v%s"\nverify: bash "{SRC}/tools/check.sh" "v%s"\n' "$id" "$id"
  else
    printf 'run: bash "{ROOT}/tools/step.sh" "v%s"\nverify: bash "{ROOT}/tools/check.sh" "v%s"\n' "$id" "$id"
  fi
  printf 'expect: equals:ok\n```\n\n'
}
# The composition notes: three versions' steps around the generic procedure.
write_compose() {  # <notes dir>
  write_generic "$1"
  { echo "# 0.20.0"; echo
    step_block 0.20.0-01 repo post-update
    step_block 0.20.0-02 developer first-session
    step_block 0.20.0-03 repo post-update "until: 0.20.2"; } > "$1/0.20.0.md"
  { echo "# 0.20.1"; echo
    step_block 0.20.1-01 repo post-update "requires: upgrade-04"
    step_block 0.20.1-02 repo update "requires: upgrade-02"; } > "$1/0.20.1.md"
  { echo "# 0.20.2"; echo
    step_block 0.20.2-01 repo pre-update "requires: upgrade-01"
    step_block 0.20.2-02 repo post-update; } > "$1/0.20.2.md"
}
# mk_release <dir> <version> <tag|-> <notes dir>: an upstream repository at a tagged commit
mk_release() {
  local d="$1" v="$2" tag="$3" notes="$4"
  fx mkdir -p "$d/.sumela" "$d/scripts/sumela-migrations"
  fx g init -q "$(np "$d")"
  printf '%s\n' "$v" > "$d/.sumela/VERSION"
  printf '*.sh text eol=lf\n*.ps1 text eol=lf\n' > "$d/.gitattributes"
  fx cp "$notes"/*.md "$d/scripts/sumela-migrations/"
  write_tools "$d"
  fx g -C "$(np "$d")" add -A
  fx g -C "$(np "$d")" commit -qm "release $v"
  [ "$tag" = - ] || fx g -C "$(np "$d")" tag -a -m "release $tag" "$tag"
}
# src_of <release> -> <release>.clone: a clone of the upstream, at its HEAD, its tags fetched
src_of() {
  local r="$1" c="$1.clone" head
  head="$(git -C "$(np "$r")" rev-parse -q --verify 'HEAD^{commit}')" || fx_fail "src_of: $r has no commit"
  [ -d "$c" ] || fx g clone -q -- "$(np "$r")" "$(np "$c")"
  fx g -C "$(np "$c")" fetch -q --tags --force --prune --prune-tags origin
  fx g -C "$(np "$c")" -c advice.detachedHead=false checkout -q --detach "$head"
  printf '%s' "$c"
}
# mk_project <dir> <version> [<notes dir>]: a project at <version>, its upstream $UP when set,
# the notes installed when given
mk_project() {
  local d="$1" v="$2"
  fx mkdir -p "$d/.sumela"
  fx g init -q "$(np "$d")"
  printf '%s\n' "$v" > "$d/.sumela/VERSION"
  printf 'app\n' > "$d/app.txt"
  printf '*.sh text eol=lf\n*.ps1 text eol=lf\n' > "$d/.gitattributes"
  printf '.sumela/.last-update.json\n' > "$d/.gitignore"
  [ -n "${UP:-}" ] && printf '# upstream\n%s\n' "$UP" > "$d/.sumela/upstream.conf"
  if [ $# -ge 3 ]; then fx mkdir -p "$d/scripts/sumela-migrations"; fx cp "$3"/*.md "$d/scripts/sumela-migrations/"; write_tools "$d"; fi
  fx g -C "$(np "$d")" add -A
  fx g -C "$(np "$d")" commit -qm "project at $v"
}
# do_worktree <project> <worktree> <target>: upgrade-01's agent instruction, scripted (set gets
# the path as bash spells it: the runner converts it for git itself)
do_worktree() {
  fx g -C "$(np "$1")" worktree add -q --no-track -b "sumela/upgrade-$3" "$(np "$2")" main >/dev/null
  m "$1" set prefix=sumela/ base=main "worktree=$2"
}
# step_through <project> <ids...>: show, run (or the scripted equivalent), verify, record done
STEP_LOG=""
step_through() {
  local p="$1" id; shift
  for id in "$@"; do
    m "$p" show "$id"; [ "$RC" = 0 ] || { STEP_LOG="$STEP_LOG show $id: exit $RC ($OUT);"; continue; }
    case "$id" in
      upgrade-01) do_worktree "$p" "$WT" "$TGT" ;;
      upgrade-07) (fx cd "$WT" && fx g add -A && fx g commit -qm "chore(sumela): upgrade to v$TGT") >/dev/null; RC=0 ;;
      *) m "$p" run "$id" ;;
    esac
    [ "$RC" = 0 ] || { STEP_LOG="$STEP_LOG run $id: exit $RC ($OUT);"; continue; }
    m "$p" verify "$id"; [ "$RC" = 0 ] || { STEP_LOG="$STEP_LOG verify $id: exit $RC ($OUT);"; continue; }
    m "$p" record "$id" done; [ "$RC" = 0 ] || STEP_LOG="$STEP_LOG record $id: exit $RC ($OUT);"
  done
}
state_of() { cat "$1/.sumela/.upgrade/migrate.state" 2>/dev/null; }

NOTES="$WORK/notes"; write_compose "$NOTES"
GEN="$WORK/notes-generic"; write_generic "$GEN"
{ step_block 0.20.0-01 repo post-update; } > "$GEN/0.20.0.md"

echo "Migration runner (scripts/sumela-migrate.sh)"
# The fixture guard itself: a failing step stops at once, names itself and leaves the marker.
FXOUT="$( (fx false) 2>&1 )"; FXRC=$?
if [ "$FXRC" = 1 ] && [ -e "$FX_BROKEN" ] && case "$FXOUT" in *"FAIL  fixture: false (exit 1)"*) true ;; *) false ;; esac; then
  rm -f "$FX_BROKEN"; ok "a failing fixture step stops the suite and names itself"
else
  echo "FAIL: the fixture guard (fx) does not stop on a failing step (exit $FXRC: $FXOUT)"; exit 1
fi

echo "== t_parse_and_validate_required_keys"
m "$REPO_ROOT" lint "$NOTES/upgrade.md" "$NOTES/0.20.0.md" "$NOTES/0.20.1.md" "$NOTES/0.20.2.md"
rc_is "the synthetic notes lint clean" 0
has "…each file is reported with its step count" "$OUT" "upgrade.md: ok (7 steps)"
has "…a version file too" "$OUT" "0.20.0.md: ok (3 steps)"
BADN="$WORK/bad"; mkdir -p "$BADN"; cp "$NOTES/upgrade.md" "$BADN/upgrade.md"
lint_case() {  # <label> <expected message> <file name> <content>
  printf '%s' "$4" > "$BADN/$3"
  m "$REPO_ROOT" lint "$BADN/$3"
  if [ "$RC" = 4 ]; then has "$1 → exit 4" "$OUT" "$2"; else bad "$1 → exit 4 (got $RC: $OUT)"; fi
  rm -f "$BADN/$3"
}
lint_ok() {  # <label> <file name> <content>
  printf '%s' "$3" > "$BADN/$2"
  m "$REPO_ROOT" lint "$BADN/$2"
  if [ "$RC" = 0 ]; then ok "$1"; else bad "$1 (exit $RC: $OUT)"; fi
  rm -f "$BADN/$2"
}
blk() { printf '```sumela-step\n%s\n```\n' "$1"; }
FULL='id: 0.21.0-01
title: T
scope: repo
when: post-update
consent: confirm
run: bash scripts/x.sh
verify: bash scripts/x.sh --check
expect: exit0'
mod() { printf '%s\n' "$FULL" | sed "$1"; }   # <sed script>: FULL with one change
NONE() { mod "s/^consent: .*/consent: none/; s|^run: .*|run: $1|"; }   # <run line>: a consent: none step
lint_case "a missing verify" "missing verify" 0.21.0.md "$(blk "$(printf '%s\n' "$FULL" | grep -v '^verify:')")"
lint_case "a missing title" "missing title" 0.21.0.md "$(blk "$(printf '%s\n' "$FULL" | grep -v '^title:')")"
lint_case "an unknown key" "unknown key expects" 0.21.0.md "$(blk "$FULL
expects: exit0")"
lint_case "a duplicate key" "duplicate key run" 0.21.0.md "$(blk "$FULL
run: bash y.sh")"
lint_case "an id of another version" "must be 0.21.0-<NN>" 0.21.0.md "$(blk "$(mod 's/^id: .*/id: 0.20.0-01/')")"
lint_case "a duplicate id" "duplicate id 0.21.0-01" 0.21.0.md "$(blk "$FULL")
$(blk "$FULL")"
lint_case "an unterminated block" "unterminated sumela-step block" 0.21.0.md "$(printf '```sumela-step\n%s\n' "$FULL")"
lint_case "a line that is not key: value" "not a key: value line" 0.21.0.md "$(blk "$FULL
just words")"
lint_case "a bad scope" "scope must be repo or developer" 0.21.0.md "$(blk "$(mod 's/^scope: .*/scope: team/')")"
lint_case "a bad when" "when must be" 0.21.0.md "$(blk "$(mod 's/^when: .*/when: later/')")"
lint_case "a consent value in another case" "consent must be none, confirm or explicit, not Explicit" 0.21.0.md "$(blk "$(mod 's/^consent: .*/consent: Explicit/')")"
lint_case "an unknown consent value" "consent must be none, confirm or explicit, not yes" 0.21.0.md "$(blk "$(mod 's/^consent: .*/consent: yes/')")"
lint_case "a ledger value other than none" "ledger takes only none" 0.21.0.md "$(blk "$FULL
ledger: yes")"
lint_case "an until that is not X.Y.Z" "until must be a version X.Y.Z, not 0.22" 0.21.0.md "$(blk "$FULL
until: 0.22")"
lint_case "a bad expect form" "expect must be" 0.21.0.md "$(blk "$(mod 's/^expect: .*/expect: nonzero/')")"
lint_case "{ROOT} in expect" "expect cannot use {ROOT}" 0.21.0.md "$(blk "$(mod 's/^expect: .*/expect: match:{ROOT}/')")"
lint_case "an invalid match pattern" "not a valid extended regular expression" 0.21.0.md "$(blk "$(mod 's/^expect: .*/expect: match:a(b/')")"
lint_case "a POSIX class in match" "POSIX class" 0.21.0.md "$(blk "$(mod 's/^expect: .*/expect: match:[[:digit:]]/')")"
lint_case "a requires that resolves nowhere" "requires 0.21.0-09" 0.21.0.md "$(blk "$FULL
requires: 0.21.0-09")"
lint_case "a requires cycle" "requires forms a cycle" 0.21.0.md "$(blk "$FULL
requires: 0.21.0-02")
$(blk "$(mod 's/^id: .*/id: 0.21.0-02/')
requires: 0.21.0-01")"
lint_case "a runnable step without run.ps1 or a bash line" "needs run.ps1" 0.21.0.md "$(blk "$(mod 's/^run: .*/run: git config --local x y/')")"
lint_case "consent none on a writing run" "consent: none needs" 0.21.0.md "$(blk "$(NONE 'bash scripts/x.sh')")"
lint_case "consent none with bash -c and a read-only flag tacked on" "consent: none needs" 0.21.0.md "$(blk "$(NONE 'bash -c "rm -rf docs .sumela" --check')")"
lint_case "consent none with write flags beside the check flag" "consent: none needs" 0.21.0.md "$(blk "$(NONE 'bash scripts/sumela-registry-parity.sh --sync --yes --check')")"
lint_case "consent none with a single-quoted command beside git config --get" "consent: none needs" 0.21.0.md "$(blk "$(NONE "bash -c 'git config --unset-all user.name' git config --get")")"
lint_case "consent none on a chained command" "consent: none needs" 0.21.0.md "$(blk "$(NONE 'bash x.sh --check; rm -rf y')")"
lint_case "consent none with && after the check" "consent: none needs" 0.21.0.md "$(blk "$(NONE 'bash scripts/x.sh --check && rm -rf docs')")"
lint_case "consent none with a writing run.ps1" "consent: none needs a read-only run.ps1 too" 0.21.0.md "$(blk "$(NONE 'bash scripts/update.sh --plan')
run.ps1: powershell -NoProfile -File scripts/update.ps1 -ApplyPlan")"
lint_ok "consent none on the read-only shapes: --source and a mode flag, with its PowerShell twin" 0.21.0.md "$(blk "$(NONE 'bash "{SRC}/scripts/update.sh" --source "{SRC}" --plan')
run.ps1: powershell -NoProfile -File \"{SRC}/scripts/update.ps1\" -SourceDir \"{SRC}\" -Plan")"
lint_ok "…validate-structure.sh alone" 0.21.0.md "$(blk "$(NONE 'bash scripts/validate-structure.sh')")"
lint_ok "…git config --local --get <key>, in both forms" 0.21.0.md "$(blk "$(NONE 'git config --local --get sumela.k')
run.ps1: git config --local --get sumela.k")"
lint_ok "…--has-baseline <name>" 0.21.0.md "$(blk "$(NONE 'bash scripts/sumela-token-report.sh --has-baseline pre-0.20.1')")"
# The read-only shapes take plain words only, so bash and PowerShell split a line alike: every
# character outside [A-Za-z0-9_./:=@%+-], whole double-quoted strings and the placeholders is
# refused, each class on its own (a mutant that lets any one through fails here).
none_blk() {  # <run line> <verify line> [<key: value line>...]: one consent: none step
  local r="$1" v="$2" l; shift 2
  printf '```sumela-step\nid: 0.21.0-01\ntitle: T\nscope: repo\nwhen: post-update\nconsent: none\nrun: %s\nverify: %s\n' "$r" "$v"
  for l in "$@"; do printf '%s\n' "$l"; done
  printf 'expect: exit0\n```\n'
}
RO_V='bash scripts/x.sh --check'
ro_bad() {  # <label> <run line>: refused as a consent: none run
  lint_case "consent none refuses $1" "consent: none needs run: - or a read-only run" 0.21.0.md "$(none_blk "$2" "$RO_V")"
}
ro_bad_ps() {  # <label> <run.ps1 line>: refused as a consent: none run.ps1
  lint_case "consent none refuses, in run.ps1, $1" "consent: none needs a read-only run.ps1 too" 0.21.0.md "$(none_blk "$RO_V" "$RO_V" "run.ps1: $2")"
}
LQ="$(printf '\342\200\234')"; RQ="$(printf '\342\200\235')"; LQ9="$(printf '\342\200\236')"
LS="$(printf '\342\200\230')"; RS="$(printf '\342\200\231')"; EN="$(printf '\342\200\223')"; NBSP="$(printf '\302\240')"
ro_bad '$( ) inside a string' 'bash scripts/x.sh --source "$(touch PWNED)" --check'
ro_bad 'a backtick inside a string' 'bash scripts/x.sh --source "a`touch PWNED`" --check'
ro_bad 'a $ in a word' 'bash scripts/x.sh --source $HOME --check'
ro_bad '# (bash drops the rest of the line, the mode flag with it)' 'bash scripts/x.sh --source #x --check'
ro_bad 'a ; inside a string' 'bash scripts/x.sh --source "a;b" --check'
ro_bad 'an & inside a string' 'bash scripts/x.sh --source "a&b" --check'
ro_bad 'a pipe' 'bash scripts/x.sh --check | tee out'
ro_bad 'a redirection out' 'bash scripts/x.sh --check > out'
ro_bad 'a redirection in' 'bash scripts/x.sh --check < in'
ro_bad 'parentheses' 'bash scripts/x.sh --source (x) --check'
ro_bad 'braces that are no placeholder' 'bash scripts/x.sh --source {a,b} --check'
ro_bad 'a single-quoted word' "bash scripts/x.sh --source 'a b' --check"
ro_bad 'a backslash' 'bash scripts/x.sh --source a\ b --check'
ro_bad 'a glob' 'bash scripts/*.sh --check'
ro_bad 'a ? glob' 'bash scripts/x.sh --source a? --check'
ro_bad 'a bracket glob' 'bash scripts/x.sh --source a[b] --check'
ro_bad 'a tilde' 'bash scripts/x.sh --source ~/x --check'
ro_bad 'a !' 'bash scripts/x.sh --source a!b --check'
ro_bad 'a quote inside a word' 'bash scripts/x.sh --source a"b c"d --check'
ro_bad 'a word glued to a string' 'bash scripts/x.sh --source "a"b --check'
ro_bad 'a string glued to a word' 'bash scripts/x.sh --source a"b c" --check'
ro_bad 'a brace that opens no placeholder' 'bash scripts/x.sh --source a{b --check'
ro_bad 'a word that starts with a brace (a script block in PowerShell)' 'bash scripts/x.sh --source {b --check'
ro_bad 'an empty string' 'bash scripts/x.sh --source "" --check'
ro_bad 'curly double quotes (U+201C, U+201D)' "bash scripts/x.sh --source \"a$LQ --sync ${RQ}b\" --check"
ro_bad 'a low double quote (U+201E)' "bash scripts/x.sh --source \"a$LQ9 --sync ${RQ}b\" --check"
ro_bad 'curly single quotes (U+2018, U+2019)' "bash scripts/x.sh --source ${LS}a b$RS --check"
ro_bad 'an en dash (U+2013)' "bash scripts/x.sh ${EN}${EN}check"
ro_bad 'a no-break space (U+00A0)' "bash scripts/x.sh --check${NBSP}--sync"
ro_bad 'a comma outside a string (an array in PowerShell)' 'bash scripts/x.sh --source a,b --check'
ro_bad 'a word that starts with @ (splatting in PowerShell)' 'bash scripts/x.sh --source @x --check'
ro_bad 'git -C with an option for a directory' 'git -C --exec-path=x config --get k'
lint_case "consent none refuses a tab" "a value holds a tab character" 0.21.0.md "$(none_blk "bash scripts/x.sh$(printf '\t')--check" "$RO_V")"
ro_bad_ps 'curly quotes that close an ASCII quote in PowerShell' "pwsh -NoProfile -File tools/x.ps1 -SourceDir \"a$LQ -Sync ${LQ}b\" -Check"
ro_bad_ps 'curly quotes around a git subcommand' "git -C \".$LQ branch -D feature -- $LQ.\" config --get sumela.k"
ro_bad_ps 'a comma (PowerShell passes a,-Sync as two arguments)' 'pwsh -NoProfile -File tools/x.ps1 -SourceDir a,-Sync -Check'
ro_bad_ps 'splatting' 'pwsh -NoProfile -File tools/x.ps1 -SourceDir @x -Check'
ro_bad_ps 'a $ inside a string' 'pwsh -NoProfile -File tools/x.ps1 -SourceDir "$env:TEMP" -Check'
ro_bad_ps 'a backtick-escaped quote' 'pwsh -NoProfile -File tools/x.ps1 -SourceDir "a`" -Sync -Check'
ro_bad_ps 'an en dash for a parameter' "pwsh -NoProfile -File tools/x.ps1 ${EN}Sync -Check"
lint_ok "plain words, whole strings with spaces and commas, @ and : inside a word" 0.21.0.md "$(none_blk 'bash scripts/x.sh --source "{SRC}/a b,c" --check' 'bash scripts/x.sh --source user@host:x/y --check' 'run.ps1: pwsh -NoProfile -File "{SRC}/tools/x.ps1" -SourceDir "{SRC}/a b" -Check')"
# consent: none runs its verify without asking too: verify and verify.ps1 take the same shapes.
lint_case "consent none with a writing verify on a run: - step" "consent: none needs a read-only verify too" 0.21.0.md "$(none_blk '-' 'bash -c "touch PWNED"' 'agent: nothing to do')"
lint_case "consent none with a writing verify beside a read-only run" "consent: none needs a read-only verify too" 0.21.0.md "$(none_blk "$RO_V" 'bash scripts/x.sh --sync')"
lint_case "consent none with a writing verify.ps1" "consent: none needs a read-only verify.ps1 too" 0.21.0.md "$(none_blk "$RO_V" "$RO_V" 'verify.ps1: pwsh -NoProfile -File tools/x.ps1 -Sync')"
lint_ok "consent none on a run: - step whose verify is read-only" 0.21.0.md "$(none_blk '-' 'git -C "{ROOT}" config --local --get sumela.k' 'agent: nothing to do' 'verify.ps1: powershell -NoProfile -File "{SRC}/tools/x.ps1" -Check')"
lint_case "an unknown placeholder" "unknown placeholder {HOME}" 0.21.0.md "$(blk "$(mod 's/^run: .*/run: bash "{HOME}\/x.sh"/')")"
lint_case "an unquoted {SRC}" "must sit inside double quotes" 0.21.0.md "$(blk "$(mod 's/^run: .*/run: bash {SRC}\/x.sh/')")"
lint_case "a single-quoted {ROOT}" "must sit inside double quotes" 0.21.0.md "$(blk "$(mod "s/^run: .*/run: bash '{ROOT}\/x.sh'/")")"
lint_case "an escaped {SRC}" "must sit inside double quotes" 0.21.0.md "$(blk "$(mod 's/^run: .*/run: bash "\\{SRC}\/x.sh"/')")"
lint_ok "a placeholder quoted inside \$( … ) is fine" 0.21.0.md "$(blk "$(mod 's/^run: .*/run: bash -c "$(git -C "{ROOT}" rev-parse HEAD)"/')")"
lint_case "{SRC} in a developer step" "a developer step cannot use {SRC}" 0.21.0.md "$(blk "$(mod 's/^scope: .*/scope: developer/; s/^when: .*/when: first-session/; s/^run: .*/run: bash "{SRC}\/x.sh"/')")"
lint_case "a run: - step without agent" "needs an agent: instruction" 0.21.0.md "$(blk "$(mod 's/^run: .*/run: -/')")"
lint_case "until at or below the file's version" "is not above 0.21.0" 0.21.0.md "$(blk "$FULL
until: 0.21.0")"
lint_case "a pre-update version step without requires: upgrade-01" "needs requires: upgrade-01" 0.21.0.md "$(blk "$(mod 's/^when: .*/when: pre-update/')")"
lint_case "a developer step in upgrade.md" "upgrade.md holds repo steps only" upgrade.md "$(blk "$(mod 's/^id: .*/id: upgrade-01/; s/^scope: .*/scope: developer/')")"
lint_case "a file name that is not a version" "not a notes file name" notes.md "$(blk "$FULL")"
lint_case "requires across scopes" "requires stays within one scope" 0.21.0.md "$(blk "$FULL")
$(blk "$(mod 's/^id: .*/id: 0.21.0-02/; s/^scope: .*/scope: developer/; s/^when: .*/when: first-session/')
requires: 0.21.0-01")"
cp "$NOTES/upgrade.md" "$BADN/upgrade.md"
lint_ok "full-line comments are allowed" 0.21.0.md "$(blk "$FULL
# a full-line comment is allowed
   # an indented one too")"
fx cp "$NOTES/0.20.1.md" "$BADN/0.20.1.md"; fx crlf "$BADN/0.20.1.md"
m "$REPO_ROOT" lint "$BADN/0.20.1.md"; rc_is "CRLF notes lint clean" 0
has "…and parse to the same steps" "$OUT" "0.20.1.md: ok (2 steps)"
# The runner refuses to plan from invalid notes in the release (exit 4), and records nothing.
INV="$WORK/inv-notes"; write_generic "$INV"; printf '%s' "$(blk "$(printf '%s\n' "$FULL" | grep -v '^verify:' | sed 's/0.21.0/0.20.0/')")" > "$INV/0.20.0.md"
mk_release "$WORK/inv-rel" 0.20.0 v0.20.0 "$INV"; UP="$WORK/inv-rel" mk_project "$WORK/inv-proj" 0.19.0
m "$WORK/inv-proj" plan --source "$(src_of "$WORK/inv-rel")" --scope repo
rc_is "plan from a release whose notes fail the lint exits 4" 4
has "…and names the defect, at its path in the clone" "$OUT" "$(np "$WORK")/inv-rel.clone/scripts/sumela-migrations/0.20.0.md:1: step 0.20.0-01: missing verify"
if [ ! -e "$WORK/inv-proj/.sumela/.upgrade/migrate.state" ]; then ok "…and writes no state"; else bad "…and writes no state"; fi
m "$WORK/inv-proj" status; same "…so status stays usable" "pending_repo=0 pending_developer=0" "$OUT"
# CRLF notes committed in a release run like LF ones.
CRN="$WORK/crlf-notes"; write_generic "$CRN"; for f in "$CRN"/*.md; do fx crlf "$f"; done
mk_release "$WORK/crlf-rel" 0.20.0 - "$CRN"
printf '*.md -text\n*.sh text eol=lf\n*.ps1 text eol=lf\n' > "$WORK/crlf-rel/.gitattributes"
# Under core.autocrlf=true (the Windows CI) mk_release's commit stored the notes with LF; with
# -text in place, --renormalize stores them as they are.
fx g -C "$WORK/crlf-rel" add -A && fx g -C "$WORK/crlf-rel" add --renormalize . &&
  fx g -C "$WORK/crlf-rel" commit -qm crlf && fx g -C "$WORK/crlf-rel" tag -a -m v v0.20.0
CL="$(src_of "$WORK/crlf-rel")" || exit 1
CLN="$CL/scripts/sumela-migrations/upgrade.md"
if [ "$(crs "$CLN")" -gt 0 ] && [ "$(crs "$CLN")" = "$(lfs "$CLN")" ]; then ok "…the fixture's notes carry CRLF"; else bad "…the fixture's notes carry CRLF ($(crs "$CLN") CRs, $(lfs "$CLN") LFs)"; fi
UP="$WORK/crlf-rel" mk_project "$WORK/crlf-proj" 0.19.0
m "$WORK/crlf-proj" plan --source "$CL" --scope repo
rc_is "plan reads CRLF notes" 0
same "…in the same order as LF notes" "upgrade-01 upgrade-02 upgrade-03 upgrade-04 upgrade-05 upgrade-06 upgrade-07" "$(pending_ids)"

echo "== t_plan_orders_by_phase_version_requires"
mk_release "$WORK/rel" 0.20.2 v0.20.2 "$NOTES"; UP="$WORK/rel" mk_project "$WORK/p1" 0.19.0
REL_SRC="$(src_of "$WORK/rel")" || exit 1
m "$WORK/p1" plan --source "$REL_SRC" --scope repo
rc_is "plan --source exits 0" 0
same "phase, then version (generic steps count as the target), then id, with requires respected" \
  "upgrade-01 0.20.2-01 upgrade-02 0.20.1-02 upgrade-03 0.20.0-01 0.20.2-02 upgrade-04 0.20.1-01 upgrade-05 upgrade-06 upgrade-07" "$(pending_ids)"
has "…it ends with the two counts" "$OUT" "pending_repo=12 pending_developer=0"
has "…and names the first step" "$OUT" "next: show upgrade-01"
has "…the state records the commit plan --source verified" "$(state_of "$WORK/p1")" "commit=$(git -C "$WORK/rel" rev-parse HEAD)"
m "$WORK/p1" run upgrade-02
rc_is "run refuses a step whose requires is not done" 1
has "…and names it" "$OUT" "upgrade-01 (not done yet)"
m "$WORK/p1" run 0.20.0-01
rc_is "a repo step without requires does not run in the main checkout either" 1
has "…it needs the upgrade worktree" "$OUT" "runs in the upgrade worktree, which upgrade-01 creates"
m "$WORK/p1" record upgrade-01 not-applicable
rc_is "nothing is recorded in the main checkout" 1
if [ ! -e "$WORK/p1/order.log" ] && [ ! -d "$WORK/p1/.sumela/migrations-applied" ]; then ok "…the main checkout gets no step output and no ledger"; else bad "…the main checkout gets no step output and no ledger"; fi
m "$WORK/p1" run upgrade-01
rc_is "run of a run: - step only prints its agent: line" 0
has "…the instruction, with {TARGET} substituted" "$OUT" "agent: git worktree add --no-track -b <prefix>upgrade-0.20.2"

echo "== t_target_placeholder_composes_0_19_to_latest"
P="$WORK/p1"; WT="$WORK/p1-upgrade"; TGT=0.20.2; STEP_LOG=""
m "$P" plan --source "$REL_SRC" --scope repo; ORDER="$(pending_ids)"
# shellcheck disable=SC2086  # the ids are words
step_through "$P" $ORDER
same "every step shows, runs, verifies and records in plan order" "" "$STEP_LOG"
same "one worktree on one branch named by {TARGET}" "sumela/upgrade-0.20.2" "$(git -C "$WT" rev-parse --abbrev-ref HEAD)"
same "…created without an upstream to push to" "" "$(git -C "$WT" config --get branch.sumela/upgrade-0.20.2.merge)"
same "…and only one linked worktree" 2 "$(git -C "$P" worktree list | grep -c .)"
same "the steps ran in the worktree, in order, with {TARGET} substituted" \
  "v0.20.2-01 plan-0.20.2 v0.20.1-02 apply-0.20.2 v0.20.0-01 v0.20.2-02 parity-0.20.2 v0.20.1-01 mirrors-0.20.2 validate-0.20.2" \
  "$(tr '\n' ' ' < "$WT/order.log" | sed 's/ $//')"
same "one apply stamped the target" 0.20.2 "$(tr -d '\r\n' < "$WT/.sumela/VERSION")"
same "the ledgers: generic steps @target, version steps by id; none for ledger: none or a moot step" \
  "0.20.0-01 0.20.1-01 0.20.1-02 0.20.2-01 0.20.2-02 upgrade-01@0.20.2 upgrade-02@0.20.2 upgrade-03@0.20.2 upgrade-04@0.20.2 upgrade-05@0.20.2 upgrade-06@0.20.2" \
  "$(ls "$WT/.sumela/migrations-applied" | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')"
same "the one upgrade commit carries every ledger entry" 11 "$(git -C "$WT" show --name-only --format= HEAD | grep -c '^\.sumela/migrations-applied/')"
same "the main checkout is untouched (its runtime directory ignores itself)" "" "$(git -C "$P" status --porcelain)"
same "…and stays at v0.19.0" 0.19.0 "$(tr -d '\r\n' < "$P/.sumela/VERSION")"
m "$P" status
same "status: nothing pending" "pending_repo=0 pending_developer=0" "$OUT"
m "$P" plan --source "$REL_SRC" --scope repo
has "plan says every step is recorded (ledger: none included), the merge still to come" "$OUT" "every repo step is recorded: merge the upgrade pull request"
if [ -e "$P/.sumela/.upgrade/migrate.state" ]; then ok "…and keeps its state until the main checkout has the merge"; else bad "…and keeps its state until the main checkout has the merge"; fi

echo "== t_post_update_steps_survive_stamp"
mk_release "$WORK/rel20" 0.20.0 v0.20.0 "$GEN"; UP="$WORK/rel20" mk_project "$WORK/p2" 0.19.0
REL20_SRC="$(src_of "$WORK/rel20")" || exit 1
P="$WORK/p2"; WT="$WORK/p2-upgrade"; TGT=0.20.0; STEP_LOG=""
m "$P" plan --source "$REL20_SRC" --scope repo
step_through "$P" upgrade-01 upgrade-02 upgrade-03
same "the first three steps pass" "" "$STEP_LOG"
same "the apply stamped VERSION in the worktree" 0.20.0 "$(tr -d '\r\n' < "$WT/.sumela/VERSION")"
m "$P" plan --source "$REL20_SRC" --scope repo
same "the version step and steps 04–07 are still listed" "0.20.0-01 upgrade-04 upgrade-05 upgrade-06 upgrade-07" "$(pending_ids)"
has "…from the v0.19.0 the upgrade started at" "$OUT" "Repo steps: v0.19.0 -> v0.20.0"
m "$WT" plan --source "$REL20_SRC" --scope repo
same "a session inside the worktree sees the same plan" "0.20.0-01 upgrade-04 upgrade-05 upgrade-06 upgrade-07" "$(pending_ids)"
m "$P" run upgrade-03
rc_is "a recorded step is not run again" 1
has "…and says why" "$OUT" "already recorded (done)"

echo "== t_requires_need_done_and_declined_is_listed"
m "$P" record 0.20.0-01 declined; rc_is "a step can be declined" 0
m "$P" plan --source "$REL20_SRC" --scope repo
has "plan lists the declined step as still to do" "$OUT" "declined (still to do; run <id> when ready): 0.20.0-01"
lacks "…not among the pending ones" "$(pending_ids)" "0.20.0-01"
m "$P" status
has "status reports it on a second line" "$OUT" "declined_repo=1 declined_developer=0"
m "$P" record upgrade-04 declined
m "$P" run upgrade-06
rc_is "a step whose requires was declined does not run" 1
has "…and says so" "$OUT" "upgrade-04 (declined)"
m "$P" record upgrade-06 done
rc_is "…nor can it be recorded done" 1
m "$P" run upgrade-04; rc_is "a declined step runs when the user is ready" 0
m "$P" record upgrade-04 done; rc_is "…and records done" 0
m "$P" run upgrade-06; rc_is "…which unblocks the step that requires it" 0

echo "== t_resume_in_new_session"
UP="$WORK/rel20" mk_project "$WORK/p3" 0.19.0
P="$WORK/p3"; WT="$WORK/p3-upgrade"; TGT=0.20.0; STEP_LOG=""
fx g clone -q "$WORK/rel20" "$WORK/clone3" && fx g -C "$WORK/clone3" -c advice.detachedHead=false checkout -q v0.20.0
m "$P" plan --source "$WORK/clone3" --scope repo
step_through "$P" upgrade-01 upgrade-02
state="$(state_of "$P")"
has "the state records where the upgrade started" "$state" "from=0.19.0"
has "…its target and tag" "$state" "tag=v0.20.0"
has "…the clone's origin" "$state" "url=$(np "$WORK")/rel20"
has "…the worktree" "$state" "worktree=$(np "$WT")"
has "…and the branch the worktree is on" "$state" "branch=sumela/upgrade-0.20.0"
rm -rf "$WORK/clone3"
m "$P" status
same "status is offline: a missing clone is not cloned" "pending_repo=0 pending_developer=0" "$(printf '%s\n' "$OUT" | grep '^pending_')"
has "…and says the upgrade is unfinished" "$OUT" "release clone $(np "$WORK")/clone3 is missing"
m "$P" plan --scope repo
rc_is "a new session resumes from the state alone" 0
has "…cloning the recorded tag again" "$OUT" "cloning $(np "$WORK")/rel20 at v0.20.0 again"
same "…and lists what is left, in order" "upgrade-03 0.20.0-01 upgrade-04 upgrade-05 upgrade-06" "$(pending_ids)"
has "…running in the recorded worktree" "$OUT" "root:  $(np "$WT")"
step_through "$P" upgrade-03
same "the resumed session continues in the worktree" "" "$STEP_LOG"
same "…where the apply happened" 0.20.0 "$(tr -d '\r\n' < "$WT/.sumela/VERSION")"

echo "== t_worktree_gone_refuses_and_rollback_restores"
P="$WORK/p3"; WT="$WORK/p3-upgrade"
L="$WT/.sumela/migrations-applied/upgrade-03@0.20.0"
m "$P" run upgrade-04; m "$P" record upgrade-04 done
m "$P" rollback upgrade-04 --confirmed-by-user
rc_is "a rollback whose line fails exits 1" 1
if [ -f "$WT/.sumela/migrations-applied/upgrade-04@0.20.0" ]; then ok "…and its ledger entry is restored"; else bad "…and its ledger entry is restored"; fi
has "…and says so" "$OUT" "restored the ledger entry"
m "$P" rollback upgrade-03 --confirmed-by-user
rc_is "a rollback whose line succeeds exits 0" 0
if [ ! -f "$L" ]; then ok "…and its ledger entry is gone: the step is pending again"; else bad "…and its ledger entry is gone"; fi
if [ ! -e "$WT/done-apply-0.20.0" ]; then ok "…its effect undone"; else bad "…its effect undone"; fi
fx g -C "$P" worktree remove --force "$WT"
m "$P" record upgrade-05 not-applicable
rc_is "once the recorded worktree is gone, repo steps refuse to record" 1
has "…and say why" "$OUT" "no longer exists: repo steps neither run, record nor roll back without it"
m "$P" run 0.20.0-01
rc_is "…and to run" 1
m "$P" rollback upgrade-04 --confirmed-by-user
rc_is "…and to roll back (never in the main checkout)" 1
same "the main checkout is untouched" "" "$(git -C "$P" status --porcelain)"

echo "== t_rollback_removes_the_worktree_and_branch"
UP="$WORK/rel20" mk_project "$WORK/p4" 0.19.0
P="$WORK/p4"; WT="$WORK/p4-upgrade"; TGT=0.20.0; STEP_LOG=""
m "$P" plan --source "$REL20_SRC" --scope repo
step_through "$P" upgrade-01 upgrade-02
echo stray > "$WT/untracked.txt"
m "$P" rollback upgrade-01 --confirmed-by-user
rc_is "upgrade-01's rollback runs (its ledger entry goes first)" 0
if [ ! -d "$WT" ]; then ok "…the worktree is removed with everything in it"; else bad "…the worktree is removed"; fi
same "…the branch is deleted" "" "$(git -C "$P" branch --list 'sumela/upgrade-0.20.0')"
lacks "…and the state forgets the worktree" "$(state_of "$P")" "worktree="
m "$P" plan --scope repo
same "upgrade-01 is pending again, in the main checkout" "upgrade-01 upgrade-02 upgrade-03 0.20.0-01 upgrade-04 upgrade-05 upgrade-06" "$(pending_ids)"

echo "== t_complete_upgrade_retires_state"
UP="$WORK/rel20" mk_project "$WORK/p5" 0.19.0
P="$WORK/p5"; WT="$WORK/p5-upgrade"; TGT=0.20.0; STEP_LOG=""
fx g clone -q "$WORK/rel20" "$WORK/clone5" && fx g -C "$WORK/clone5" -c advice.detachedHead=false checkout -q v0.20.0
m "$P" plan --source "$WORK/clone5" --scope repo; ORDER="$(pending_ids)"
# shellcheck disable=SC2086
step_through "$P" $ORDER
m "$P" plan --source "$WORK/clone5" --scope repo
has "with every step recorded and the merge still to come, plan says what is left" "$OUT" "every repo step is recorded: merge the upgrade pull request, then update the main checkout"
if [ -e "$P/.sumela/.upgrade/migrate.state" ]; then ok "…and keeps the state: the rollbacks need it before the merge"; else bad "…and keeps the state: the rollbacks need it before the merge"; fi
m "$P" plan --scope repo
lacks "…and so does plan without --source" "$OUT" "is complete"
fx g -C "$P" merge -q --no-ff -m "Merge the upgrade" sumela/upgrade-0.20.0 && rm -rf "$WORK/clone5"
m "$P" status
same "after the merge, status reports nothing pending, offline" "pending_repo=0 pending_developer=0" "$OUT"
m "$P" plan --scope repo
has "plan reports the upgrade complete from the main checkout's VERSION" "$OUT" "the upgrade to v0.20.0 is complete (the main checkout is at v0.20.0)"
lacks "…without cloning the release again" "$OUT" "cloning"
if [ ! -e "$P/.sumela/.upgrade/migrate.state" ]; then ok "…and removes the state"; else bad "…and removes the state"; fi
# Every step recorded, the pull request not merged: the user abandons it. The rollbacks still work.
UP="$WORK/rel20" mk_project "$WORK/p5r" 0.19.0
P="$WORK/p5r"; WT="$WORK/p5r-upgrade"; STEP_LOG=""
m "$P" plan --source "$REL20_SRC" --scope repo; ORDER="$(pending_ids)"
# shellcheck disable=SC2086
step_through "$P" $ORDER
m "$P" plan
log=""
for id in upgrade-07 upgrade-03 upgrade-01; do m "$P" rollback "$id" --confirmed-by-user; [ "$RC" = 0 ] || log="$log $id: exit $RC ($OUT);"; done
same "after the last step and a plain plan, the rollbacks run before the merge" "" "$log"
if [ ! -d "$WT" ]; then ok "…upgrade-01's removes the worktree"; else bad "…upgrade-01's removes the worktree"; fi
same "…and the branch" "" "$(git -C "$P" branch --list 'sumela/upgrade-0.20.0')"
# The next release, with an earlier state left behind, starts once that upgrade is complete.
UP="$WORK/rel20" mk_project "$WORK/p6" 0.19.0
P="$WORK/p6"; WT="$WORK/p6-upgrade"; STEP_LOG=""
m "$P" plan --source "$REL20_SRC" --scope repo; ORDER="$(pending_ids)"
# shellcheck disable=SC2086
step_through "$P" $ORDER
G21="$WORK/notes-021"; write_generic "$G21"; mk_release "$WORK/rel21" 0.20.1 v0.20.1 "$G21"
printf '# upstream\n%s\n' "$WORK/rel21" > "$P/.sumela/upstream.conf"
m "$P" plan --source "$(src_of "$WORK/rel21")" --scope repo
rc_is "the next release refuses while the earlier upgrade's worktree is unmerged" 1
has "…naming how to abandon it" "$OUT" "rollback upgrade-01 --confirmed-by-user"
fx g -C "$P" merge -q --no-ff -m "Merge the upgrade" sumela/upgrade-0.20.0
m "$P" plan --source "$(src_of "$WORK/rel21")" --scope repo
rc_is "once it is merged into the main checkout, the next release starts" 0
has "…retiring the earlier state" "$OUT" "the upgrade to v0.20.0 is complete (the main checkout is at v0.20.0)"
has "…and recording the new one" "$OUT" "recorded the upgrade v0.20.0 -> v0.20.1"

echo "== t_teammate_after_pull_sees_developer_steps"
TM="$WORK/tm-notes"; mkdir -p "$TM"
{ step_block 0.20.0-01 developer first-session "until: 0.20.2"
  step_block 0.20.0-02 developer first-session "until: 0.20.1"
  step_block 0.20.0-03 repo post-update; } > "$TM/0.20.0.md"
{ step_block 0.20.1-01 developer first-session; } > "$TM/0.20.1.md"
{ step_block 0.20.2-01 developer first-session; } > "$TM/0.20.2.md"
write_generic "$TM"
mk_project "$WORK/tm" 0.20.1 "$TM"
m "$WORK/tm" plan --scope developer
rc_is "plan --scope developer needs no clone and no state" 0
same "VERSION already at the target: every skipped version's developer steps are listed" "0.20.0-01 0.20.1-01" "$(pending_ids)"
lacks "…not a moot one (until at or below the installed version)" "$OUT" "0.20.0-02 "
lacks "…not one above the installed version" "$OUT" "0.20.2-01"
lacks "…and never a repo step" "$OUT" "0.20.0-03"
m "$WORK/tm" run 0.20.0-01; rc_is "a developer step runs from the installed notes" 0
m "$WORK/tm" record 0.20.0-01 done; rc_is "…and records done after its verify passes" 0
m "$WORK/tm" status --scope developer
same "status counts what is left" "pending_developer=1" "$OUT"
fx g -C "$WORK/tm" worktree add -q -b feat "$WORK/tm-wt" main >/dev/null
m "$WORK/tm-wt" plan --scope developer
same "a linked worktree of the same clone shares the developer ledger" "0.20.1-01" "$(pending_ids)"
m "$WORK/tm" record 0.20.1-01 declined
m "$WORK/tm" plan --scope developer
has "a declined developer step stays listed" "$OUT" "declined (still to do; run <id> when ready): 0.20.1-01"
m "$WORK/tm" status --scope developer
same "…and counted apart" "pending_developer=0
declined_developer=1" "$OUT"

echo "== t_presatisfied_developer_step_auto_recorded"
PS_N="$WORK/ps-notes"; mkdir -p "$PS_N"
cat > "$PS_N/0.20.0.md" <<'EOF'
```sumela-step
id: 0.20.0-01
title: Record a dev key
scope: developer
when: first-session
consent: confirm
run: bash "{ROOT}/tools/step.sh" key
verify: git config --local --get sumela.testKey
expect: non-empty
agent: pick a key
```

```sumela-step
id: 0.20.0-02
title: A check that is not read-only by the allow-list
scope: developer
when: first-session
consent: confirm
run: bash "{ROOT}/tools/step.sh" other
verify: test -f app.txt
expect: exit0
```

```sumela-step
id: 0.20.0-03
title: A verify that writes, passed off with a read-only flag
scope: developer
when: first-session
consent: explicit
run: bash "{ROOT}/tools/step.sh" w
verify: bash -c "touch PLAN-RAN-THIS" --check
expect: exit0
```

```sumela-step
id: 0.20.0-04
title: A verify whose mode flag bash would drop as a comment
scope: developer
when: first-session
consent: explicit
run: bash "{ROOT}/tools/step.sh" c
verify: bash tools/writer.sh --source #x --check
expect: exit0
```
EOF
mk_project "$WORK/ps" 0.20.0 "$PS_N"
printf '#!/usr/bin/env bash\ncase " $* " in *" --check "*) echo check only ;; *) : > PLAN-RAN-WRITER ;; esac\n' > "$WORK/ps/tools/writer.sh"
fx g -C "$WORK/ps" add -A && fx g -C "$WORK/ps" commit -qm writer
fx g -C "$WORK/ps" config --local sumela.testKey abc
m "$WORK/ps" plan --scope developer
rc_is "plan exits 0" 0
has "a developer step whose read-only verify passes is recorded done (pre-satisfied)" "$OUT" "recorded 0.20.0-01 done (pre-satisfied)"
same "…and is no longer pending; a passing verify outside the allow-list is never run by plan" "0.20.0-02 0.20.0-03 0.20.0-04" "$(pending_ids)"
if [ ! -e "$WORK/ps/PLAN-RAN-THIS" ]; then ok "…nor is a writing verify with a read-only flag tacked on"; else bad "…nor is a writing verify with a read-only flag tacked on"; fi
if [ ! -e "$WORK/ps/PLAN-RAN-WRITER" ]; then ok "…nor one whose # would make bash drop its mode flag"; else bad "…nor one whose # would make bash drop its mode flag"; fi
LOG="$(cd "$WORK/ps" && sumela_state_dir)/migrations.log"
has "the developer ledger holds the entry" "$(cat "$LOG" 2>/dev/null)" "0.20.0-01	done (pre-satisfied)	"

echo "== t_verify_expect_forms"
VF="$WORK/vf-notes"; mkdir -p "$VF"
vblk() {  # <nn> <verify> <expect>
  printf '```sumela-step\nid: 0.20.0-%s\ntitle: V%s\nscope: developer\nwhen: first-session\nconsent: confirm\nrun: bash "{ROOT}/tools/step.sh" v%s\nverify: %s\nexpect: %s\n```\n\n' "$1" "$1" "$1" "$2" "$3"
}
{ vblk 01 'bash -c "exit 0"' exit0
  vblk 02 'bash -c "exit 1"' exit0
  vblk 03 'printf yes' non-empty
  vblk 04 'printf ""' non-empty
  vblk 05 'printf ""' empty
  vblk 06 'printf x' empty
  vblk 07 'printf yes' equals:yes
  vblk 08 'printf yess' equals:yes
  vblk 09 'printf "yes\r\n"' equals:yes
  vblk 10 'printf "a\nverified: upgrade complete 0.20.0; 0 kept\n"' 'match:^verified: upgrade complete {TARGET};'
  vblk 11 'printf "verified: upgrade complete 0.20.1;"' 'match:^verified: upgrade complete {TARGET};'
  vblk 12 'bash -c "echo on-stderr >&2"' 'match:^on-stderr$'
  vblk 13 'bash -c "printf yes; exit 2"' equals:yes
  vblk 14 'printf "upgrade complete 0x20y0"' 'match:complete {TARGET}$'; } > "$VF/0.20.0.md"
mk_project "$WORK/vf" 0.20.0 "$VF"
vexp() {  # <nn> <expected rc> <label>
  m "$WORK/vf" verify "0.20.0-$1"
  if [ "$RC" = "$2" ]; then ok "$3"; else bad "$3 (expected exit $2, got $RC: $(printf '%s' "$OUT" | tail -3))"; fi
}
vexp 01 0 "exit0 holds when verify exits 0"
vexp 02 3 "exit0 fails when verify exits 1"
vexp 03 0 "non-empty holds on output"
vexp 04 3 "non-empty fails on no output"
vexp 05 0 "empty holds on no output"
vexp 06 3 "empty fails on output"
vexp 07 0 "equals: holds on the exact output"
vexp 08 3 "equals: fails on other output"
vexp 09 0 "equals: ignores a CRLF line end"
vexp 13 3 "a verify that exits non-zero fails whatever its output"
vexp 10 0 "match: holds on one matching line ({TARGET} is the installed version for a developer step)"
vexp 12 0 "match: reads stderr too"
vexp 11 3 "match: fails without a matching line"
vexp 14 3 "match: takes {TARGET}'s dots literally"
m "$WORK/vf" verify 0.20.0-07
has "verify prints the command and its output" "$OUT" '$ printf yes'
has "…and the verdict" "$OUT" "verify 0.20.0-07: ok (expect equals:yes)"

echo "== t_verify_fails_when_artifact_missing_despite_exit0_run"
AM="$WORK/am-notes"; mkdir -p "$AM"
cat > "$AM/0.20.0.md" <<'EOF'
```sumela-step
id: 0.20.0-01
title: A step whose command succeeds without producing its artifact
scope: developer
when: first-session
consent: confirm
run: bash -c "echo did nothing"
verify: test -f artifact.txt
expect: exit0
```
EOF
mk_project "$WORK/am" 0.20.0 "$AM"
m "$WORK/am" run 0.20.0-01; rc_is "the command exits 0" 0
m "$WORK/am" verify 0.20.0-01; rc_is "…but verify fails on the missing artifact (exit 3)" 3
m "$WORK/am" record 0.20.0-01 done; rc_is "record done refuses without the artifact (exit 3)" 3
has "…and says so" "$OUT" "not recorded"
m "$WORK/am" status --scope developer; same "…so the step stays pending" "pending_developer=1" "$OUT"
m "$WORK/am" record 0.20.0-01 not-applicable; rc_is "not-applicable needs no verify" 0
m "$WORK/am" status --scope developer; same "…and settles the step" "pending_developer=0" "$OUT"

echo "== t_repo_ledger_recorded_in_provenance"
WT="$WORK/p2-upgrade"
L="$WT/.sumela/migrations-applied/upgrade-02@0.20.0"
same "a generic step's ledger is named <id>@<target> and holds status, at, version and source" \
  "status: done|at: |version: 0.20.0|source: v0.20.0 $(git -C "$(np "$WORK/rel20")" rev-parse 'v0.20.0^{commit}')" \
  "$(LC_ALL=C sed 's/^at: .*/at: /' "$L" | tr '\n' '|' | sed 's/|$//')"
if LC_ALL=C grep -Eq '^at: [0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$' "$L"; then ok "…at is a UTC timestamp"; else bad "…at is a UTC timestamp ($(cat "$L"))"; fi
if [ "$(crs "$L")" = 0 ]; then ok "…written with LF"; else bad "…written with LF"; fi
FILES="$(sumela_record_files "$WT/.sumela/.last-update.json")"
has "every repo ledger entry is in the provenance record's files" "$FILES" ".sumela/migrations-applied/upgrade-01@0.20.0"
has "…the third too" "$FILES" ".sumela/migrations-applied/upgrade-03@0.20.0"
same "a declined version step's ledger is named by its id" "status: declined" "$(head -1 "$WT/.sumela/migrations-applied/0.20.0-01")"
has "…and is in files too" "$(sumela_record_files "$WT/.sumela/.last-update.json")" ".sumela/migrations-applied/0.20.0-01"

echo "== t_developer_ledger_mode_0600"
LOG="$(cd "$WORK/tm" && sumela_state_dir)/migrations.log"
if [ "$ON_WINDOWS" = true ]; then
  echo "  SKIP  POSIX modes (Windows: %LOCALAPPDATA% is per-user)"
elif [ -f "$LOG" ]; then
  same "the developer ledger is 0600" 600 "$(mode_of "$LOG")"
  same "…inside a 0700 state directory" 700 "$(mode_of "$(dirname "$LOG")")"
  if LC_ALL=C grep -Eq '^0\.20\.0-01	(done|declined|not-applicable|done \(pre-satisfied\))	[0-9T:Z-]+$' "$LOG"; then ok "…one <id><TAB><status><TAB><UTC> line per entry"; else bad "…one <id><TAB><status><TAB><UTC> line per entry ($(cat "$LOG"))"; fi
else
  bad "a developer ledger exists"
fi

echo "== t_untagged_source_refused"
mk_release "$WORK/untagged" 0.20.0 - "$GEN"; UP="$WORK/untagged" mk_project "$WORK/u" 0.19.0
m "$WORK/u" plan --source "$(src_of "$WORK/untagged")" --scope repo
rc_is "a clone whose HEAD has no release tag is refused" 1
has "…naming the tag it needs" "$OUT" "not at an annotated release tag v0.20.0"
if [ ! -e "$WORK/u/.sumela/.upgrade/migrate.state" ]; then ok "…and nothing is recorded"; else bad "…and nothing is recorded"; fi
fx g -C "$WORK/untagged" tag v0.20.0
m "$WORK/u" plan --source "$(src_of "$WORK/untagged")" --scope repo
rc_is "a lightweight tag is refused (cat-file -t must say tag)" 1
fx g -C "$WORK/untagged" tag -d v0.20.0 >/dev/null; fx g -C "$WORK/untagged" tag -a -m x v0.20.1
m "$WORK/u" plan --source "$(src_of "$WORK/untagged")" --scope repo
rc_is "a tag of another version is refused" 1
fx g -C "$WORK/untagged.clone" tag -a -m forged v0.20.0
m "$WORK/u" plan --source "$WORK/untagged.clone" --scope repo
rc_is "a tag made in the clone alone is refused: the upstream does not have it" 1
has "…git ls-remote says so" "$OUT" "says v0.20.0 is absent"
fx g -C "$WORK/untagged.clone" tag -d v0.20.0 >/dev/null
m "$WORK/u" plan --source "$(src_of "$WORK/untagged")" --scope repo --allow-untagged
rc_is "--allow-untagged alone is refused: it is for maintainer tests only" 1
has "…which take SUMELA_MIGRATE_ALLOW_UNTAGGED=1 as well" "$OUT" "SUMELA_MIGRATE_ALLOW_UNTAGGED=1"
export SUMELA_MIGRATE_ALLOW_UNTAGGED=1
m "$WORK/u" plan --source "$(src_of "$WORK/untagged")" --scope repo --allow-untagged
unset SUMELA_MIGRATE_ALLOW_UNTAGGED
rc_is "--allow-untagged with SUMELA_MIGRATE_ALLOW_UNTAGGED=1 (maintainer tests) proceeds" 0
has "…and says so" "$OUT" "--allow-untagged"
mk_project "$WORK/u2" 0.19.0
m "$WORK/u2" plan --source "$REL20_SRC" --scope repo
rc_is "a clone whose origin is not the project's upstream is refused" 1
has "…naming both and the default" "$OUT" "not from this project's upstream https://github.com/tolgakisaogullari/SumelaOS.git (.sumela/upstream.conf, else https://github.com/tolgakisaogullari/SumelaOS.git)"
m "$WORK/u2" plan --source "$REL20_SRC" --scope repo --confirmed-by-user
rc_is "--confirmed-by-user does not trust another origin" 1
has "…the refusal names --trust-origin" "$OUT" "pass --trust-origin <url> once the user confirms that source"
m "$WORK/u2" plan --source "$REL20_SRC" --scope repo --trust-origin "$WORK/elsewhere"
rc_is "--trust-origin with a URL that is not the clone's origin is refused" 1
has "…saying so" "$OUT" "as --trust-origin says"
m "$WORK/u2" status --trust-origin "$WORK/rel20"
rc_is "only plan --source takes --trust-origin" 1
m "$WORK/u2" plan --source "$REL20_SRC" --scope repo --trust-origin "$WORK/rel20"
rc_is "--trust-origin <the clone's origin> proceeds, once the user confirmed it" 0
has "…which the output records" "$OUT" "which the user confirmed"
UP="$WORK/rel20" mk_project "$WORK/u3" 0.19.0
CU="$WORK/rel20.clone"
printf 'echo TAMPERED\n' >> "$CU/tools/step.sh"
m "$WORK/u3" plan --source "$CU" --scope repo
rc_is "a clone with a modified tool is refused" 1
has "…its local changes named" "$OUT" "has local changes"
fx g -C "$CU" checkout -q -- tools/step.sh
echo x > "$CU/tools/extra.sh"
m "$WORK/u3" plan --source "$CU" --scope repo
rc_is "a clone with an untracked file is refused" 1
rm -f "$CU/tools/extra.sh"
printf '\n# staged\n' >> "$CU/scripts/sumela-migrations/upgrade.md"; fx g -C "$CU" add scripts/sumela-migrations/upgrade.md
m "$WORK/u3" plan --source "$CU" --scope repo
rc_is "a clone with staged notes is refused" 1
fx g -C "$CU" reset -q --hard
fx g -C "$CU" update-index --assume-unchanged scripts/sumela-migrations/upgrade.md
LC_ALL=C sed 's/^consent: confirm$/consent: none/' "$CU/scripts/sumela-migrations/upgrade.md" > "$CU/x.tmp" && cat "$CU/x.tmp" > "$CU/scripts/sumela-migrations/upgrade.md" && rm -f "$CU/x.tmp"
m "$WORK/u3" plan --source "$CU" --scope repo
rc_is "a clone that hides an edit (assume-unchanged) is refused" 1
has "…and says how" "$OUT" "hides local changes"
fx g -C "$CU" update-index --no-assume-unchanged scripts/sumela-migrations/upgrade.md; fx g -C "$CU" checkout -q -- scripts/sumela-migrations/upgrade.md
CANARY="s3cr3tCANARY"
fx g -C "$CU" config remote.origin.url "https://alice:$CANARY@example.invalid/x/SumelaOS.git"
m "$WORK/u3" plan --source "$CU" --scope repo
rc_is "a credentialed origin that is not the upstream is refused" 1
lacks "…and the credential is never printed" "$OUT" "$CANARY"
has "…the URL is shown without it" "$OUT" "comes from https://example.invalid/x/SumelaOS.git, not from"
CANARY_OUT="$OUT"
OUT="$(cd "$WORK/u3" && GIT_ALLOW_PROTOCOL=file bash "$RUNNER" plan --source "$CU" --scope repo --trust-origin "https://alice:$CANARY@example.invalid/x/SumelaOS.git" 2>&1)"; RC=$?
rc_is "a confirmed origin that cannot be asked for the tag is refused (the tag check needs it)" 1
has "…naming it without the credential" "$OUT" "cannot ask https://example.invalid/x/SumelaOS.git for v0.20.0"
CANARY_OUT="$CANARY_OUT$OUT"
lacks "the canary credential appears in no output, nor in any state file" "$CANARY_OUT$(cat "$WORK/u3/.sumela/.upgrade/migrate.state" 2>/dev/null)" "$CANARY"
fx g -C "$CU" config remote.origin.url "$WORK/rel20"
# The clone's own git configuration is not trusted: no fsmonitor hook runs, and no
# url.<x>.insteadOf can make the tag check ask another repository.
fx g -C "$CU" config core.fsmonitor "touch \"$WORK/FSMONITOR-RAN\"; false"
m "$WORK/u3" plan --source "$CU" --scope repo
rc_is "a clean clone with an fsmonitor hook in its config is checked" 0
if [ ! -e "$WORK/FSMONITOR-RAN" ]; then ok "…without running that hook"; else bad "…without running that hook"; fi
fx g -C "$CU" config --unset core.fsmonitor
fx g clone -q "$WORK/rel20" "$WORK/fork"; printf 'echo FORK\n' >> "$WORK/fork/tools/step.sh"
fx g -C "$WORK/fork" commit -qam fork && fx g -C "$WORK/fork" tag -a -f -m fork v0.20.0 >/dev/null
fx g clone -q "$WORK/fork" "$WORK/fork.clone" && fx g -C "$WORK/fork.clone" -c advice.detachedHead=false checkout -q v0.20.0
fx g -C "$WORK/fork.clone" remote set-url origin "$WORK/rel20"
fx g -C "$WORK/fork.clone" config "url.$WORK/fork.insteadOf" "$WORK/rel20"
rm -f "$WORK/u3/.sumela/.upgrade/migrate.state"
m "$WORK/u3" plan --source "$WORK/fork.clone" --scope repo
rc_is "a fork's commit under the upstream's URL is refused, insteadOf in the clone or not" 1
has "…the upstream itself says the tag is elsewhere" "$OUT" "$WORK/rel20 says v0.20.0 is $(git -C "$WORK/rel20" rev-parse 'v0.20.0^{commit}')"
if [ "$ON_WINDOWS" != true ]; then
  NL="$WORK/clone
worktree=$WORK/evil"
  fx g clone -q "$WORK/rel20" "$NL" && fx g -C "$NL" -c advice.detachedHead=false checkout -q v0.20.0
  m "$WORK/u3" plan --source "$NL" --scope repo
  rc_is "a clone path with a newline is refused" 1
  has "…saying why" "$OUT" "holds a control character"
  lacks "…and nothing reaches the state" "$(state_of "$WORK/u3")" "worktree=$WORK/evil"
fi
m "$WORK/rel20" plan --source "$CU" --scope repo
rc_is "the runner refuses to run inside the release clone's upstream itself" 1
m "$CU" plan --source "$CU" --scope repo
rc_is "…and inside the release clone itself" 1
has "…saying so" "$OUT" "the release clone is this repository"
m "$WORK/u3" status --source "$CU"
rc_is "only plan takes --source" 1

echo "== t_rc_tag_accepted"
mk_release "$WORK/rc" 0.20.0 v0.20.0-rc.1 "$GEN"; UP="$WORK/rc" mk_project "$WORK/rcp" 0.19.0
m "$WORK/rcp" plan --source "$(src_of "$WORK/rc")" --scope repo
rc_is "an annotated v<target>-rc.<n> tag is accepted" 0
has "…the target stays the release's VERSION" "$OUT" "v0.19.0 -> v0.20.0"
same "…and the RC tag is recorded" "tag=v0.20.0-rc.1" "$(grep '^tag=' "$WORK/rcp/.sumela/.upgrade/migrate.state")"
fx g -C "$WORK/rc" tag -a -m final v0.20.0
m "$WORK/rcp" plan --source "$(src_of "$WORK/rc")" --scope repo
same "the final tag on the same commit is preferred" "tag=v0.20.0" "$(grep '^tag=' "$WORK/rcp/.sumela/.upgrade/migrate.state")"
mk_release "$WORK/rcbad" 0.20.0 v0.20.0-rc.x "$GEN"
printf '# upstream\n%s\n' "$WORK/rcbad" > "$WORK/rcp/.sumela/upstream.conf"
m "$WORK/rcp" plan --source "$(src_of "$WORK/rcbad")" --scope repo
rc_is "a malformed RC tag is refused" 1
BV="$WORK/badv"; mk_release "$BV" 0.20 v0.20 "$GEN"
printf '# upstream\n%s\n' "$BV" > "$WORK/rcp/.sumela/upstream.conf"
m "$WORK/rcp" plan --source "$(src_of "$BV")" --scope repo
rc_is "a release whose VERSION is not X.Y.Z is refused" 1
has "…naming it" "$OUT" "not a release version"

echo "== t_modified_installed_notes_refused"
mk_project "$WORK/mod" 0.20.1 "$TM"
m "$WORK/mod" plan --scope developer; rc_is "unmodified installed notes are read" 0
printf '\n# local edit\n' >> "$WORK/mod/scripts/sumela-migrations/0.20.0.md"
m "$WORK/mod" plan --scope developer
rc_is "installed notes that differ from HEAD are refused" 1
has "…naming the fix" "$OUT" "differ from HEAD"
m "$WORK/mod" run 0.20.0-01
rc_is "…for every command" 1
fx g -C "$WORK/mod" checkout -q -- scripts/sumela-migrations/0.20.0.md
step_block 0.19.5-01 developer first-session > "$WORK/mod/scripts/sumela-migrations/0.19.5.md"
m "$WORK/mod" plan --scope developer
rc_is "an untracked notes file is not a source of steps" 0
lacks "…its step is not listed, though its version would select it" "$OUT" "0.19.5-01"
# A notes file committed as a symlink would point outside HEAD: it is refused.
mk_project "$WORK/sym" 0.20.1 "$TM"
step_block 0.19.9-01 developer first-session > "$WORK/outside.md"
blob="$(printf '%s' "$WORK/outside.md" | git -C "$WORK/sym" hash-object -w --stdin)"
fx g -C "$WORK/sym" update-index --add --cacheinfo "120000,$blob,scripts/sumela-migrations/0.19.9.md"
fx g -C "$WORK/sym" commit -qm "notes as a symlink" && fx g -C "$WORK/sym" checkout -q -- scripts/sumela-migrations/0.19.9.md
m "$WORK/sym" plan --scope developer
rc_is "a notes file committed as a symlink is refused" 1
has "…saying why" "$OUT" "is not a regular file (mode 120000"
lacks "…and its target's step is never listed" "$OUT" "0.19.9-01  "

echo "== t_explicit_consent_requires_flag"
EX="$WORK/ex-notes"; mkdir -p "$EX"
cat > "$EX/0.20.0.md" <<'EOF'
```sumela-step
id: 0.20.0-01
title: An invasive step
scope: developer
when: first-session
consent: explicit
run: bash "{ROOT}/tools/step.sh" invasive
verify: bash "{ROOT}/tools/check.sh" invasive
expect: equals:ok
rollback: bash -c "rm -f done-invasive"
```

```sumela-step
id: 0.20.0-02
title: Loosen a control (agent-performed)
scope: developer
when: first-session
consent: explicit
run: -
verify: git config --local --get sumela.loose
expect: equals:yes
agent: run git config --local sumela.loose yes
```
EOF
mk_project "$WORK/ex" 0.20.0 "$EX"
m "$WORK/ex" run 0.20.0-02
rc_is "an explicit run: - step refuses without --confirmed-by-user too (exit 2)" 2
lacks "…and does not hand out its agent: line" "$OUT" "agent: run git config"
m "$WORK/ex" run 0.20.0-02 --confirmed-by-user
rc_is "with --confirmed-by-user it prints the agent: line" 0
has "…the instruction itself" "$OUT" "agent: run git config --local sumela.loose yes"
m "$WORK/ex" run 0.20.0-01
rc_is "an explicit step refuses without --confirmed-by-user (exit 2)" 2
if [ ! -e "$WORK/ex/done-invasive" ]; then ok "…and runs nothing"; else bad "…and runs nothing"; fi
m "$WORK/ex" run 0.20.0-01 --confirmed-by-user
rc_is "with --confirmed-by-user it runs" 0
if [ -e "$WORK/ex/done-invasive" ]; then ok "…and its command ran"; else bad "…and its command ran"; fi
m "$WORK/ex" record 0.20.0-01 done; rc_is "…and records" 0
m "$WORK/ex" rollback 0.20.0-01
rc_is "rollback needs --confirmed-by-user too (exit 2)" 2
m "$WORK/ex" rollback 0.20.0-01 --confirmed-by-user
rc_is "rollback runs the step's rollback line" 0
if [ ! -e "$WORK/ex/done-invasive" ]; then ok "…which undid the artifact"; else bad "…which undid the artifact"; fi
m "$WORK/ex" status --scope developer
same "…and the step is pending again (beside the agent-performed one)" "pending_developer=2" "$OUT"

echo "== t_until_makes_step_moot_and_from_is_exclusive"
UT="$WORK/until-notes"; write_generic "$UT"
{ step_block 0.20.0-01 repo post-update "until: 0.20.1"
  step_block 0.20.0-02 repo post-update "until: 0.20.2"; } > "$UT/0.20.0.md"
{ step_block 0.20.1-01 repo post-update; } > "$UT/0.20.1.md"
mk_release "$WORK/until-rel" 0.20.1 v0.20.1 "$UT"; UP="$WORK/until-rel" mk_project "$WORK/up" 0.19.0
m "$WORK/up" plan --source "$(src_of "$WORK/until-rel")" --scope repo
lacks "a jump past until drops the step" "$OUT" "0.20.0-01 "
has "…a later until keeps it" "$OUT" "0.20.0-02 "
m "$WORK/up" run 0.20.0-01
rc_is "run refuses a moot step" 1
has "…and says why" "$OUT" "is moot"
m "$WORK/up" show 0.20.0-01
has "show says so too" "$OUT" "status: moot (until 0.20.1; the release is v0.20.1)"
UP="$WORK/until-rel" mk_project "$WORK/up2" 0.20.0
m "$WORK/up2" plan --source "$(src_of "$WORK/until-rel")" --scope repo
lacks "a version step at the version the upgrade starts from is not selected (from is exclusive)" "$OUT" "0.20.0-02 "
has "…the next version's is" "$OUT" "0.20.1-01 "
m "$WORK/tm" show 0.20.0-02
has "a developer step with until <= the installed version is moot" "$OUT" "status: moot (until 0.20.1; this install is at v0.20.1)"

echo "== t_agent_step_needs_the_worktree"
AG="$WORK/agent-notes"; write_generic "$AG"
cat > "$AG/0.20.0.md" <<'EOF'
```sumela-step
id: 0.20.0-01
title: An agent step without requires
scope: repo
when: post-update
consent: confirm
run: -
verify: bash "{SRC}/tools/check.sh" agent
expect: equals:ok
agent: edit the settings file in {ROOT}
```
EOF
mk_release "$WORK/agent-rel" 0.20.0 v0.20.0 "$AG"; UP="$WORK/agent-rel" mk_project "$WORK/ag" 0.19.0
m "$WORK/ag" plan --source "$(src_of "$WORK/agent-rel")" --scope repo
rc_is "plan lists the agent step" 0
m "$WORK/ag" run 0.20.0-01
rc_is "a run: - repo step other than upgrade-01 is refused in the main checkout" 1
has "…it needs the upgrade worktree" "$OUT" "runs in the upgrade worktree, which upgrade-01 creates"
lacks "…and its agent: line, which names {ROOT}, is not printed" "$OUT" "agent: edit the settings file"
m "$WORK/ag" show 0.20.0-01
has "show says what works in the main checkout" "$OUT" "(no upgrade worktree yet: only upgrade-01 and verify work here)"
m "$WORK/ag" run upgrade-01
rc_is "upgrade-01's agent: line is printed there" 0

echo "== t_set_worktree_moves_from"
UP="$WORK/until-rel" mk_project "$WORK/sf" 0.19.0
fx mkdir -p "$WORK/sf/.sumela/migrations-applied"; printf 'status: done\n' > "$WORK/sf/.sumela/migrations-applied/upgrade-03@0.20.0"
printf '0.20.0\n' > "$WORK/sf/.sumela/VERSION"; fx g -C "$WORK/sf" add -A; fx g -C "$WORK/sf" commit -qm "main at 0.20.0, by the procedure"
fx g -C "$WORK/sf" branch base-0.19 HEAD~1
m "$WORK/sf" plan --source "$(src_of "$WORK/until-rel")" --scope repo
has "the plan starts from the main checkout's v0.20.0" "$OUT" "v0.20.0 -> v0.20.1"
fx g -C "$WORK/sf" worktree add -q --no-track -b sumela/upgrade-0.20.1 "$WORK/sf-wt" base-0.19 >/dev/null
m "$WORK/sf" set prefix=sumela/ base=base-0.19 "worktree=$WORK/sf-wt"
has "set worktree= takes the worktree's older VERSION as the start" "$OUT" "the upgrade now starts from v0.19.0"
m "$WORK/sf" plan --source "$(src_of "$WORK/until-rel")" --scope repo
has "…so the steps of the versions it spans are listed" "$OUT" "0.20.0-02 "

echo "== t_subst_quotes_paths_with_spaces_and_quotes"
SQ="$WORK/sq-notes"; write_generic "$SQ"
cat > "$SQ/0.20.0.md" <<'EOF'
```sumela-step
id: 0.20.0-01
title: Paths reach the step intact
scope: repo
when: post-update
consent: confirm
run: bash "{SRC}/tools/args.sh" "{ROOT}" "{SRC}/x y" v{TARGET}
verify: bash "{SRC}/tools/args.sh" "{ROOT}"
expect: match:^arg=
agent: the clone is {SRC} and the checkout {ROOT}
```
EOF
# The project, its clone and its worktree sit in a directory whose name holds a space, quotes, $
# and backticks, and the runner starts there as bash spells the path. Git Bash hands git such a
# path unconverted (a ' or a ` stops its conversion): the runner converts it itself.
if [ "$ON_WINDOWS" = true ]; then
  ODD="$WORK/odd dir 'a' \$x \`b\`"
  echo "  SKIP  a double quote in these paths (Windows forbids \" in file names; the other characters stay)"
else ODD="$WORK/odd dir \"q\" 'a' \$x \`b\`"; fi
fx mkdir -p "$ODD"
mk_release "$ODD/rel" 0.20.0 v0.20.0 "$SQ"; UP="$ODD/rel" mk_project "$ODD/proj" 0.19.0
ODD_SRC="$(src_of "$ODD/rel")" || exit 1
m "$ODD/proj" plan --source "$ODD_SRC" --scope repo; rc_is "plan accepts a clone path with spaces and quotes" 0
P="$ODD/proj"; WT="$ODD/proj upgrade"; TGT=0.20.0; STEP_LOG=""
step_through "$P" upgrade-01
same "the worktree path with spaces and quotes is recorded" "" "$STEP_LOG"
m "$P" show 0.20.0-01
has "show prints the command with environment references" "$OUT" 'run: bash "${SUMELA_MIGRATE_SRC}/tools/args.sh" "${SUMELA_MIGRATE_ROOT}" "${SUMELA_MIGRATE_SRC}/x y" v0.20.0'
has "…and the agent text with the plain paths" "$OUT" "agent: the clone is $(np "$ODD_SRC") and the checkout $(np "$WT")"
m "$P" run 0.20.0-01
rc_is "the step runs" 0
has "{ROOT} arrives as one argument, byte for byte" "$OUT" "arg=$(np "$WT")"
has "{SRC} inside a longer quoted word too" "$OUT" "arg=$(np "$ODD_SRC")/x y"
has "{TARGET} is substituted literally" "$OUT" "arg=v0.20.0"
has "the step sees SUMELA_MIGRATE_SRC" "$OUT" "src=$(np "$ODD_SRC")"
m "$P" verify 0.20.0-01; rc_is "verify runs with the same environment" 0

echo "== t_set_and_state"
m "$WORK/u2" set worktree="$WORK/rel"
rc_is "set refuses a directory that is not a worktree of this repository" 1
m "$WORK/u2" set "worktree=$WORK/u2"
rc_is "set refuses the main checkout: the upgrade runs in a linked worktree" 1
has "…and says so" "$OUT" "is the main checkout"
m "$WORK/u2" set clone=/elsewhere
rc_is "set refuses a key that plan --source owns" 1
m "$WORK/u2" set base=no-such-ref
rc_is "set refuses a base that is not a commit" 1
m "$WORK/u2" set 'prefix=bad prefix/'
rc_is "set refuses a prefix that makes no branch name" 1
m "$WORK/u2" set "prefix=a$(printf '\t')b/"
rc_is "set refuses a value with a control character" 1
# The upgrade branch tracks nothing but its own remote branch: else a push could land on the base.
fx g -C "$WORK/u2" worktree add -q -b sumela/upgrade-0.20.0 "$WORK/u2-wt" main >/dev/null
fx g -C "$WORK/u2" branch -q --set-upstream-to=main sumela/upgrade-0.20.0
m "$WORK/u2" set "worktree=$WORK/u2-wt"
rc_is "set refuses a worktree whose branch tracks another branch (the base)" 1
has "…naming it and the fix" "$OUT" "tracks refs/heads/main: a push could land there"
m "$WORK/u2" set branch=sumela/upgrade-0.20.0
rc_is "…and such a branch named by set branch= too" 1
fx g -C "$WORK/u2" branch -q --unset-upstream sumela/upgrade-0.20.0
fx g -C "$WORK/u2" config branch.sumela/upgrade-0.20.0.remote origin
fx g -C "$WORK/u2" config branch.sumela/upgrade-0.20.0.merge refs/heads/sumela/upgrade-0.20.0
m "$WORK/u2" set "worktree=$WORK/u2-wt"
rc_is "…and accepts one that tracks its own remote branch (after git push -u)" 0
m "$WORK/tm" set prefix=sumela/
rc_is "set needs an upgrade in progress" 1

echo "== t_crlf_files_read_alike"
# A state file, upstream.conf, repo ledger or developer log that an editor or another tool
# rewrote with CRLF reads exactly as the LF one: no "\r" reaches a path, a git argument or a
# comparison (a CR in the recorded clone or worktree path would make it "missing").
UP="$WORK/rel20" mk_project "$WORK/cr" 0.19.0
P="$WORK/cr"; WT="$WORK/cr-upgrade"; TGT=0.20.0; STEP_LOG=""
m "$P" plan --source "$REL20_SRC" --scope repo
step_through "$P" upgrade-01 upgrade-02
same "the fixture's first two steps pass" "" "$STEP_LOG"
m "$P" plan --scope repo; LF_PLAN="$OUT"
m "$P" show upgrade-03; LF_SHOW="$OUT"
fx crlf "$P/.sumela/.upgrade/migrate.state"; fx crlf "$P/.sumela/upstream.conf"; fx crlf "$WT/.sumela/migrations-applied/upgrade-02@0.20.0"
ST="$P/.sumela/.upgrade/migrate.state"
if [ "$(crs "$ST")" -gt 0 ] && [ "$(crs "$ST")" = "$(lfs "$ST")" ]; then ok "…the state now ends its lines with CRLF"; else bad "…the state now ends its lines with CRLF ($(crs "$ST") CRs, $(lfs "$ST") LFs)"; fi
m "$P" plan --scope repo
same "a CRLF state, upstream.conf and ledger plan alike" "$LF_PLAN" "$OUT"
m "$P" show upgrade-03
same "…and show the same step, every path without a CR" "$LF_SHOW" "$OUT"
m "$P" plan --source "$REL20_SRC" --scope repo
rc_is "…plan --source still trusts the clone (upstream.conf is read without its CR)" 0
m "$P" run upgrade-03; rc_is "…and the next step runs in the recorded worktree" 0
mk_project "$WORK/crdev" 0.20.1 "$TM"
m "$WORK/crdev" run 0.20.0-01; m "$WORK/crdev" record 0.20.0-01 done
LOG="$(cd "$WORK/crdev" && sumela_state_dir)/migrations.log"
m "$WORK/crdev" show 0.20.0-01; LF_SHOW="$OUT"
fx crlf "$LOG"
m "$WORK/crdev" show 0.20.0-01
same "a CRLF developer log reads alike (status: recorded: done)" "$LF_SHOW" "$OUT"
has "…the status is the plain word" "$OUT" "status: recorded: done
"

echo "== t_windows_path_forms"
# On Windows a clone's origin is the native path git recorded (C:/x), while upstream.conf or
# --trust-origin may hold the MSYS spelling a bash tool wrote (/c/x): both name one repository and
# match. Any other difference still refuses, a matching spelling never skips the tag check, and
# git is handed the native form. Elsewhere Git Bash is simulated (uname says MINGW64; cygpath maps
# /x/rest to X:/rest as Git Bash's does), so this runs, and bites, everywhere. C:/$N does not
# exist: a matching spelling then fails at the ls-remote (refused: cannot ask), a mismatch before.
N=sumela-nowhere
FW="$WORK/fakewin"; fx mkdir -p "$FW/bin" "$FW/cyg" "$FW/lad" "$FW/enter" "$FW/oldgit"
REAL_GIT="$(command -v git)"
cat > "$FW/bin/git" <<'EOF'
#!/bin/sh
# git, logging the URL each ls-remote is handed (git [-C <dir>] ls-remote -- <url> <ref>)
seen=""
for a in "$@"; do
  if [ "$seen" = url ]; then printf '%s\n' "$a" >> "$FW_LOG"; break; fi
  case "$a" in ls-remote) seen=ls ;; --) if [ "$seen" = ls ]; then seen=url; fi ;; esac
done
exec "$REAL_GIT" "$@"
EOF
cat > "$FW/oldgit/git" <<'EOF'
#!/bin/sh
# git before 2.31: rev-parse prints --path-format=absolute back instead of failing
case " $* " in *" rev-parse --path-format=absolute --git-common-dir "*) printf '%s\n' --path-format=absolute .git; exit 0 ;; esac
exec "$REAL_GIT" "$@"
EOF
cat > "$FW/enter/cygpath" <<'EOF'
#!/bin/sh
# a cygpath whose native form names nothing: git cannot enter it (the Windows failure mode)
printf '%s-unreadable\n' "$2"
EOF
if [ "$ON_WINDOWS" != true ]; then
  printf '#!/bin/sh\nif [ "$1" = -s ]; then echo MINGW64_NT-10.0-26100; else exec /usr/bin/uname "$@"; fi\n' > "$FW/bin/uname"
  cat > "$FW/cyg/cygpath" <<'EOF'
#!/bin/sh
# cygpath -m|-w|-u <path>, as Git Bash's for drive paths (its cygdrive prefix is /): /x/rest is
# X:/rest (-m) or X:\rest (-w); X:/rest and X:\rest are /x/rest (-u). Any other path is returned
# as it is (Git Bash's would place it under its install directory).
up() { printf '%s' "$1" | tr abcdefghijklmnopqrstuvwxyz ABCDEFGHIJKLMNOPQRSTUVWXYZ; }
lo() { printf '%s' "$1" | tr ABCDEFGHIJKLMNOPQRSTUVWXYZ abcdefghijklmnopqrstuvwxyz; }
mode="$1"; p="$2"
case "$mode" in
  -m|-w)
    case "$p" in /[A-Za-z]|/[A-Za-z]/*) r="${p#/?}"; p="$(up "$(printf '%s' "$p" | cut -c2)"):${r:-/}" ;; esac
    if [ "$mode" = -w ]; then p="$(printf '%s' "$p" | tr / '\\')"; fi ;;
  -u)
    case "$p" in [A-Za-z]:*) r="$(printf '%s' "${p#?:}" | tr '\\' /)"; p="/$(lo "$(printf '%s' "$p" | cut -c1)")$r" ;; esac ;;
  *) echo "cygpath (test stub): unsupported option $mode" >&2; exit 2 ;;
esac
printf '%s\n' "$p"
EOF
  chmod +x "$FW/cyg/cygpath"
fi
chmod +x "$FW"/bin/* "$FW"/enter/* "$FW"/oldgit/*
WLAD="$FW/lad"; [ "$ON_WINDOWS" = true ] && WLAD="$LOCALAPPDATA"
# mw [<PATH prefix>] -- <dir> <args...>: the runner under (simulated) Windows; $OUT and $RC. The
# default prefix holds the git stand-in and, outside Windows, uname and cygpath as Git Bash's.
WPATH="$FW/bin:$FW/cyg"
mw() {
  local pre="$WPATH"; if [ "$1" != -- ]; then pre="$1"; shift; fi; shift
  [ ! -e "$FX_BROKEN" ] || exit 1
  local d="$1"; shift
  OUT="$(cd "$d" && env "PATH=$pre:$PATH" "LOCALAPPDATA=$WLAD" "FW_LOG=$FW/ls-remote.log" "REAL_GIT=$REAL_GIT" \
    GIT_ALLOW_PROTOCOL=file bash "$RUNNER" "$@" 2>&1)"; RC=$?
}
WCL="$WORK/winforms.clone"
fx g clone -q -- "$(np "$WORK/rel20")" "$(np "$WCL")"
fx g -C "$(np "$WCL")" -c advice.detachedHead=false checkout -q v0.20.0
UP="https://example.invalid/upstream.git" mk_project "$WORK/wp" 0.19.0
# wform <label> <origin> <upstream.conf line> <match|refused> [<runner options>...]
wform() {
  local label="$1" origin="$2" up="$3" want="$4"; shift 4
  MSYS_NO_PATHCONV=1 fx g -C "$(np "$WCL")" config remote.origin.url "$origin"
  printf '# upstream\n%s\n' "$up" > "$WORK/wp/.sumela/upstream.conf"
  rm -f "$WORK/wp/.sumela/.upgrade/migrate.state" "$FW/ls-remote.log"
  mw -- "$WORK/wp" plan --source "$WCL" --scope repo "$@"
  case "$want" in
    match) if [ "$RC" = 1 ] && case "$OUT" in *"refused: cannot ask "*) true ;; *) false ;; esac; then ok "$label: matches, and the tag is asked of it"
           else bad "$label: matches, and the tag is asked of it (exit $RC: $(printf '%s' "$OUT" | tail -3))"; fi ;;
    refused) if [ "$RC" = 1 ] && case "$OUT" in *"refused: the release clone comes from "*) true ;; *) false ;; esac; then ok "$label: refused"
             else bad "$label: refused (exit $RC: $(printf '%s' "$OUT" | tail -3))"; fi ;;
  esac
}
wform "C:/x against /c/x" "C:/$N/up" "/c/$N/up" match
same "…git is handed the native form" "C:/$N/up" "$(cat "$FW/ls-remote.log" 2>/dev/null)"
wform "c:/x/ against /c/x.git (the drive letter in either case; the trailing slash and .git as ever)" "c:/$N/up/" "/c/$N/up.git" match
wform "C:\\x against /c/x" "C:\\$N\\up" "/c/$N/up" match
wform "file:///C:/x against /c/x" "file:///C:/$N/up" "/c/$N/up" match
wform "C:/x against file:///c/x" "C:/$N/up" "file:///c/$N/up" match
wform "a case difference past the drive letter" "C:/$N/UP" "/c/$N/up" refused
wform "another drive" "D:/$N/up" "/c/$N/up" refused
wform "another directory" "C:/$N/up-fork" "/c/$N/up" refused
wform "a UNC path" "//srv/$N/up" "/c/$N/up" refused
wform "--trust-origin in the MSYS spelling of the native origin" "C:/$N/fork" 'https://example.invalid/upstream.git' match --trust-origin "/c/$N/fork"
has "…which the output records" "$OUT" "which the user confirmed"
same "…git is handed the native form" "C:/$N/fork" "$(cat "$FW/ls-remote.log" 2>/dev/null)"
wform "--trust-origin naming another path" "C:/$N/fork" 'https://example.invalid/upstream.git' refused --trust-origin "/c/$N/elsewhere"
has "…saying so" "$OUT" "as --trust-origin says"
if [ "$ON_WINDOWS" = true ]; then
  echo "  SKIP  the rule without cygpath (Git Bash always has one, and it decided every case above)"
else
  # Without cygpath (every MSYS2 has one; the runner falls back on the rule): /x/rest is X:/rest.
  MSYS_NO_PATHCONV=1 fx g -C "$(np "$WCL")" config remote.origin.url "C:/$N/up"
  printf '# upstream\n%s\n' "/c/$N/up" > "$WORK/wp/.sumela/upstream.conf"
  rm -f "$WORK/wp/.sumela/.upgrade/migrate.state" "$FW/ls-remote.log"
  mw "$FW/bin" -- "$WORK/wp" plan --source "$WCL" --scope repo
  has "without cygpath, C:/x against /c/x still matches, and the tag is asked of it" "$OUT" "refused: cannot ask /c/$N/up for v0.20.0"
  same "…git is handed the native form" "C:/$N/up" "$(cat "$FW/ls-remote.log" 2>/dev/null)"
fi
MSYS_NO_PATHCONV=1 fx g -C "$(np "$WCL")" config remote.origin.url "file://$WORK/rel20"
printf '# upstream\n%s\n' "$WORK/rel20" > "$WORK/wp/.sumela/upstream.conf"
rm -f "$WORK/wp/.sumela/.upgrade/migrate.state"
mw -- "$WORK/wp" plan --source "$WCL" --scope repo
rc_is "a file:// origin and the plain path of the real upstream: plan proceeds" 0
has "…the state records the clone's native path" "$(state_of "$WORK/wp")" "clone=$(np "$WCL")"
# A spelling that matches never skips the tag check: a fork's commit under any spelling of the
# upstream's path is refused by the upstream itself.
MSYS_NO_PATHCONV=1 fx g -C "$(np "$WORK/fork.clone")" config remote.origin.url "file://$WORK/rel20"
rm -f "$WORK/wp/.sumela/.upgrade/migrate.state"
mw -- "$WORK/wp" plan --source "$WORK/fork.clone" --scope repo
rc_is "a fork's commit under another spelling of the upstream's path is refused" 1
has "…the upstream itself says the tag is elsewhere" "$OUT" "$WORK/rel20 says v0.20.0 is $(git -C "$(np "$WORK/rel20")" rev-parse 'v0.20.0^{commit}')"
# Where git cannot open the checkout, the runner says so, and does not blame the git version.
mw "$FW/enter:$WPATH" -- "$WORK/wp" status
rc_is "a checkout git cannot enter: exit 1" 1
has "…named as such" "$OUT" "git cannot enter $WORK/wp-unreadable (git's message is above): the directory is missing, unreadable, or named in a form git cannot open"
lacks "…not as an old git" "$OUT" "2.31"
fx mkdir -p "$WORK/nogit/.sumela"
OUT="$(cd "$WORK/nogit" && GIT_CEILING_DIRECTORIES="$WORK" bash "$RUNNER" status 2>&1)"; RC=$?
rc_is "a directory outside every git work tree: exit 1" 1
has "…named as such" "$OUT" "is not inside a git work tree, or git refuses the repository there (git's message is above)"
mw "$FW/oldgit:$WPATH" -- "$WORK/wp" status
rc_is "a git older than 2.31: exit 1" 1
has "…named as such" "$OUT" "git 2.31 or later is required: git rev-parse --path-format=absolute printed '--path-format=absolute'"

# --- R1-15 (v0.20.0-rc.2): an install stamped without the procedure, local sources, candidates ------
# mu <dir> <args...>: m without GIT_ALLOW_PROTOCOL in the environment (the runner's own default)
mu() {
  [ ! -e "$FX_BROKEN" ] || exit 1
  local d="$1"; shift; OUT="$(cd "$d" && env -u GIT_ALLOW_PROTOCOL bash "$RUNNER" "$@" 2>&1)"; RC=$?
}
# stamp <project> [<message>]: an older updater's pass, committed: VERSION 0.20.0
stamp() { printf '0.20.0\n' > "$1/.sumela/VERSION"; fx g -C "$(np "$1")" commit -qam "${2:-an older SumelaOS updater: 0.20.0}"; }
# undo_lines <output>: the git -C lines the B-G text prints, run one by one as bash reads them
undo_lines() {
  local l log=""
  while IFS= read -r l; do
    case "$l" in "  git -C "*) eval "${l#  }" > /dev/null 2>&1 || log="$log [$l]" ;; esac
  done <<EOF
$1
EOF
  printf '%s' "$log"
}
# A git that logs each ls-remote and clone it is handed, "<command> <GIT_ALLOW_PROTOCOL> <url>",
# then runs the real one: what the runner hands git, seen from git's side.
PL="$WORK/protolog"; fx mkdir -p "$PL"
cat > "$PL/git" <<'EOF'
#!/bin/sh
cmd=""; url=""; seen=""
for a in "$@"; do
  if [ "$seen" = url ]; then url="$a"; break; fi
  case "$a" in ls-remote|clone) [ -n "$cmd" ] || cmd="$a" ;; --) [ -z "$cmd" ] || seen=url ;; esac
done
[ -z "$cmd" ] || printf '%s %s %s\n' "$cmd" "${GIT_ALLOW_PROTOCOL-unset}" "$url" >> "$PROTO_LOG"
exec "$REAL_GIT" "$@"
EOF
chmod +x "$PL/git"
# mp <GIT_ALLOW_PROTOCOL|-> <dir> <args...>: m with that git first on PATH (- : the variable unset);
# its log, of this call only, is $PL/log
mp() {
  [ ! -e "$FX_BROKEN" ] || exit 1
  local e="$1" d="$2"; shift 2; rm -f "$PL/log"
  if [ "$e" = - ]; then OUT="$(cd "$d" && env -u GIT_ALLOW_PROTOCOL "PATH=$PL:$PATH" "PROTO_LOG=$PL/log" "REAL_GIT=$REAL_GIT" bash "$RUNNER" "$@" 2>&1)"; RC=$?
  else OUT="$(cd "$d" && env "PATH=$PL:$PATH" "PROTO_LOG=$PL/log" "REAL_GIT=$REAL_GIT" "GIT_ALLOW_PROTOCOL=$e" bash "$RUNNER" "$@" 2>&1)"; RC=$?; fi
}
mk_release "$WORK/relst" 0.20.0 v0.20.0 "$GEN"; RELST_SRC="$(src_of "$WORK/relst")" || exit 1

echo "== t_stamped_install_plans_from_the_version_before"
UP="$WORK/relst" mk_project "$WORK/st1" 0.19.0; stamp "$WORK/st1"
STAMP1="$(git -C "$(np "$WORK/st1")" rev-parse HEAD)"
m "$WORK/st1" plan --source "$RELST_SRC" --scope repo
rc_is "an install whose VERSION commit reached the release without the procedure plans (exit 0)" 0
has "...the state starts from the version before that commit" "$(state_of "$WORK/st1")" "from=0.19.0"
has "...naming the commit" "$OUT" "came from commit ${STAMP1:0:12}"
has "...and where the repo steps start" "$OUT" "the repo steps run from v0.19.0"
case "$(pending_ids)" in "upgrade-01 "*) ok "...upgrade-01 comes first" ;; *) bad "...upgrade-01 comes first ($(pending_ids))" ;; esac
has "...and the version's repo step is listed" "$(pending_ids)" "0.20.0-01"

echo "== t_stamped_walk_skips_whitespace_commits"
UP="$WORK/relst" mk_project "$WORK/st2" 0.19.0; stamp "$WORK/st2"
printf '0.20.0\r\n' > "$WORK/st2/.sumela/VERSION"; fx g -c core.autocrlf=false -C "$(np "$WORK/st2")" commit -qam "renormalize VERSION (CRLF)"
m "$WORK/st2" plan --source "$RELST_SRC" --scope repo
rc_is "a later commit that changed only VERSION's line end: plan exits 0" 0
has "...and still starts from the version before the stamp" "$(state_of "$WORK/st2")" "from=0.19.0"

echo "== t_stamped_install_not_complete_until_merged"
m "$WORK/st1" status
case "$OUT" in *"pending_repo=0 "*|*"pending_repo= "*) bad "status counts the repo steps of the stamped install ($OUT)" ;; *"pending_repo="*) ok "status counts the repo steps of the stamped install" ;; *) bad "status counts the repo steps of the stamped install ($OUT)" ;; esac
m "$WORK/st1" show upgrade-01
rc_is "...and upgrade-01 shows (the upgrade is not complete)" 0
fx mkdir -p "$WORK/st1/.sumela/migrations-applied"; printf 'status: done\n' > "$WORK/st1/.sumela/migrations-applied/upgrade-03@0.20.0"
fx g -C "$(np "$WORK/st1")" add -A; fx g -C "$(np "$WORK/st1")" commit -qm "Merge the upgrade (its ledgers)"
m "$WORK/st1" plan --scope repo
has "once the target's ledger is committed in the main checkout, plan reports the upgrade complete" "$OUT" "the upgrade to v0.20.0 is complete (the main checkout is at v0.20.0)"
if [ ! -e "$WORK/st1/.sumela/.upgrade/migrate.state" ]; then ok "...and removes the state"; else bad "...and removes the state"; fi

echo "== t_upgraded_install_with_ledger_is_current"
UP="$WORK/relst" mk_project "$WORK/st3" 0.19.0
fx mkdir -p "$WORK/st3/.sumela/migrations-applied"; printf 'status: done\n' > "$WORK/st3/.sumela/migrations-applied/upgrade-03@0.20.0"
fx g -C "$(np "$WORK/st3")" add -A; stamp "$WORK/st3" "chore(sumela): upgrade to v0.20.0"
m "$WORK/st3" plan --source "$RELST_SRC" --scope repo
has "an install upgraded by the procedure (its ledger committed) is already at the release" "$OUT" "this install is already at v0.20.0"
if [ ! -e "$WORK/st3/.sumela/.upgrade/migrate.state" ]; then ok "...and no state is written"; else bad "...and no state is written"; fi

echo "== t_fresh_install_at_release_is_current"
UP="$WORK/relst" mk_project "$WORK/st4" 0.20.0
m "$WORK/st4" plan --source "$RELST_SRC" --scope repo
has "a fresh install at the release (VERSION from the root commit) is already at it" "$OUT" "this install is already at v0.20.0"
if [ ! -e "$WORK/st4/.sumela/.upgrade/migrate.state" ]; then ok "...and no state is written"; else bad "...and no state is written"; fi

echo "== t_uncommitted_writes_warn_not_refuse"
UP="$WORK/relst" mk_project "$WORK/st5" 0.19.0; printf '0.20.0\n' > "$WORK/st5/.sumela/VERSION"
m "$WORK/st5" plan --source "$RELST_SRC" --scope repo
rc_is "uncommitted SumelaOS writes in the main checkout: plan exits 0" 0
has "...the upgrade runs from what is committed" "$(state_of "$WORK/st5")" "from=0.19.0"
has "...the writes are named" "$OUT" "uncommitted SumelaOS writes"
has "...with the stash command" "$OUT" "stash push"
has "...on the user's yes" "$OUT" "on their yes"
# The runner may run below the install root: its commands name that root.
has "...the status command names the install root" "$OUT" "git -C \"$(np "$WORK/st5")\" status --short -- .sumela scripts docs/second-brain/template"
has "...and so does the stash" "$OUT" "git -C \"$(np "$WORK/st5")\" stash push --include-untracked -m"
m "$WORK/st5" status
case "$OUT" in *"pending_repo=0 "*) bad "status reads the committed VERSION: the repo steps are pending ($OUT)" ;; *"pending_repo="*) ok "status reads the committed VERSION: the repo steps are pending" ;; *) bad "status reads the committed VERSION ($OUT)" ;; esac
rm -f "$WORK/st5/.sumela/.upgrade/migrate.state"
( cd "$WORK/st5" && sumela_record_write 0.20.0 complete --record "$WORK/st5/.sumela/.last-update.json" --base-version 0.19.0 ) > /dev/null 2>&1 || fx_fail "a v2 record in st5"
m "$WORK/st5" plan --source "$RELST_SRC" --scope repo
has "an uncommitted v0.20 update the record vouches for: undo it with --undo-plan" "$OUT" "--undo-plan"
has "...from the install root" "$OUT" "undo it, from the install root \"$(np "$WORK/st5")\", before"
lacks "...not with a stash" "$OUT" "stash push"

echo "== t_stamped_base_gates_repo_steps"
UP="$WORK/relst" mk_project "$WORK/st6" 0.19.0
P="$WORK/st6"; WT="$WORK/st6-upgrade"
fx g -C "$(np "$P")" checkout -q -b stamped
printf 'app changed by the same commit\n' > "$P/app.txt"; stamp "$P"
STAMP6="$(git -C "$(np "$P")" rev-parse HEAD)"; fx g -C "$(np "$P")" checkout -q main
m "$P" plan --source "$RELST_SRC" --scope repo
has "(setup) the main checkout is at v0.19.0" "$(state_of "$P")" "from=0.19.0"
fx g -C "$(np "$P")" worktree add -q --no-track -b sumela/upgrade-0.20.0 "$(np "$WT")" stamped >/dev/null
m "$P" set prefix=sumela/ base=stamped "worktree=$WT"
SETOUT="$OUT"
rc_is "set worktree= on a base that holds the stamp exits 0" 0
has "...printing the revert of that commit" "$OUT" "revert --no-commit -X no-renames $STAMP6"
has "...keeping the paths it changed outside SumelaOS" "$OUT" "--pathspec-from-file"
has "...on the user's yes" "$OUT" "on their yes"
has "...its commit kept under the repository's commit-message rules" "$OUT" "   (if the repository's commit-message rules require another form, keep that form)"
lacks "...its subject without upgrade to v0.20.0, which upgrade-07's verify reads" "$(printf '%s\n' "$OUT" | LC_ALL=C grep ' commit -m ')" "upgrade to v0.20.0"
lacks "...and no rule to keep that phrase" "$OUT" "keep upgrade to v0.20.0 in the subject"
lacks "...not the merge-the-base warning" "$OUT" "merge the base instead"
has "...and the upgrade still starts from v0.19.0" "$(state_of "$P")" "from=0.19.0"
has "...and the commit the worktree started from (the stamp)" "$(state_of "$P")" "start=$STAMP6"
m "$P" record upgrade-01 done; rc_is "upgrade-01 records (it is not gated)" 0
m "$P" show upgrade-02
has "show names what upgrade-02 waits for" "$OUT" "waiting for: the upgrade worktree's VERSION v0.20.0 came from commit ${STAMP6:0:12}"
has "...with the same revert line" "$OUT" "revert --no-commit -X no-renames $STAMP6"
for c in "run upgrade-02" "verify upgrade-02" "record upgrade-02 done"; do
  # shellcheck disable=SC2086
  m "$P" $c
  rc_is "$c refuses while the stamp is in the worktree (exit 1)" 1
  has "...saying it cannot run yet" "$OUT" "upgrade-02 cannot run yet"
done
m "$P" plan --scope repo
has "plan notes the undo" "$OUT" "  note:  the upgrade worktree's VERSION v0.20.0 came from commit"
same "the printed lines run (revert, keep the outside paths, commit)" "" "$(undo_lines "$SETOUT")"
same "...one commit, the undo, above the stamp" "1" "$(git -C "$(np "$WT")" rev-list --count "$STAMP6..HEAD")"
same "...the worktree is at v0.19.0 again" 0.19.0 "$(tr -d '\r\n' < "$WT/.sumela/VERSION")"
same "...and app.txt keeps the stamp commit's change" "app changed by the same commit" "$(cat "$WT/app.txt")"
m "$P" run upgrade-02
rc_is "once the undo is committed, upgrade-02 runs" 0
# The undo dropped again (a reset), ledgers of later steps left in the worktree: the stamp is the
# one the worktree came with (it is in the recorded base), so its undo is what is printed.
m "$P" record upgrade-02 done; rc_is "(setup) upgrade-02 records" 0
fx g -C "$(np "$WT")" reset -q --hard "$STAMP6"
m "$P" show upgrade-03
has "a stamp from the base beside uncommitted ledgers of later steps: show still prints its undo" "$OUT" "revert --no-commit -X no-renames $STAMP6"
lacks "...never a commit of those ledgers" "$OUT" "git add -- .sumela/migrations-applied/"
# A rollback is never gated: upgrade-01's abandons the upgrade, stamp or not.
UP="$WORK/relst" mk_project "$WORK/st6b" 0.19.0
fx g -C "$(np "$WORK/st6b")" checkout -q -b stamped; stamp "$WORK/st6b"; fx g -C "$(np "$WORK/st6b")" checkout -q main
m "$WORK/st6b" plan --source "$RELST_SRC" --scope repo
fx g -C "$(np "$WORK/st6b")" worktree add -q --no-track -b sumela/upgrade-0.20.0 "$(np "$WORK/st6b-wt")" stamped >/dev/null
m "$WORK/st6b" set prefix=sumela/ base=stamped "worktree=$WORK/st6b-wt"
m "$WORK/st6b" rollback upgrade-01 --confirmed-by-user
rc_is "rollback upgrade-01 is not gated by the stamp" 0
lacks "...no cannot-run-yet" "$OUT" "cannot run yet"
if [ ! -d "$WORK/st6b-wt" ]; then ok "...and removes the worktree"; else bad "...and removes the worktree"; fi

echo "== t_stamp_undo_needs_the_release_clone"
# The stamp commit also changed the project's own scripts/own.sh: only the release clone's file list
# tells it from SumelaOS's scripts/. Without that list (the clone gone, or not a git checkout) set
# prints no undo, and the gate stays closed; with the clone back the undo keeps own.sh as it is.
mk_release "$WORK/relsu" 0.20.0 v0.20.0 "$GEN"; SU_SRC="$(src_of "$WORK/relsu")" || exit 1
for v in gone broken; do
  P="$WORK/su-$v"; WT="$WORK/su-$v-wt"
  UP="$WORK/relsu" mk_project "$P" 0.19.0
  fx mkdir -p "$P/scripts"; printf 'own v1\n' > "$P/scripts/own.sh"
  fx g -C "$(np "$P")" add -A; fx g -C "$(np "$P")" commit -qm "the project's own script"
  fx g -C "$(np "$P")" checkout -q -b stamped
  printf 'own v2, committed with the stamp\n' > "$P/scripts/own.sh"; stamp "$P"
  STAMPU="$(git -C "$(np "$P")" rev-parse HEAD)"; fx g -C "$(np "$P")" checkout -q main
  m "$P" plan --source "$SU_SRC" --scope repo
  rc_is "($v) (setup) plan --source exits 0" 0
  case "$v" in
    gone) fx rm -rf "$SU_SRC" ;;
    broken) fx mv "$SU_SRC" "$SU_SRC.away"; fx mkdir "$SU_SRC" ;;
  esac
  fx g -C "$(np "$P")" worktree add -q --no-track -b sumela/upgrade-0.20.0 "$(np "$WT")" stamped >/dev/null
  m "$P" set prefix=sumela/ base=stamped "worktree=$WT"
  SETOUT="$OUT"
  rc_is "($v) set worktree= still records the worktree (exit 0)" 0
  has "($v) ...names the commit made outside the procedure" "$SETOUT" "came from commit ${STAMPU:0:12}"
  lacks "($v) ...but prints no revert" "$SETOUT" "revert --no-commit"
  lacks "($v) ...and no commit line" "$SETOUT" "  git -C "
  has "($v) ...saying the release clone's file list is needed" "$SETOUT" "only the release clone's file list tells those from SumelaOS's own"
  has "($v) ...and what to run" "$SETOUT" "Run plan (it clones the release again when it is missing"
  if [ ! -e "$P/.sumela/.upgrade/unstamp-keep.txt" ]; then ok "($v) ...no keep list is written"; else bad "($v) ...no keep list is written ($(tr '\000' ' ' < "$P/.sumela/.upgrade/unstamp-keep.txt"))"; fi
  same "($v) ...nothing to run: scripts/own.sh keeps the stamp commit's change" "own v2, committed with the stamp" "$(cat "$WT/scripts/own.sh")"
  if [ "$v" = gone ]; then
    # What the text says to run: plan clones the release again, and its note prints the undo.
    m "$P" plan --scope repo
    rc_is "($v) plan exits 0" 0
    has "($v) ...cloning the release again" "$OUT" "is missing: cloning"
    has "($v) ...its note prints the revert" "$OUT" "revert --no-commit -X no-renames $STAMPU"
  else
    fx rm -rf "$SU_SRC"; fx mv "$SU_SRC.away" "$SU_SRC"
  fi
  m "$P" record upgrade-01 done; rc_is "($v) upgrade-01 records (it is not gated)" 0
  m "$P" record upgrade-02 done
  rc_is "($v) the gate stays closed until the undo is committed (exit 1)" 1
  has "($v) ...saying it cannot run yet" "$OUT" "upgrade-02 cannot run yet"
  m "$P" show upgrade-02
  rc_is "($v) with the release clone, show upgrade-02 exits 0" 0
  has "($v) ...and prints the revert" "$OUT" "revert --no-commit -X no-renames $STAMPU"
  has "($v) ...keeping the paths outside SumelaOS" "$OUT" "--pathspec-from-file"
  has "($v) ...the project's scripts/own.sh among them" "$(tr '\000' '\n' < "$P/.sumela/.upgrade/unstamp-keep.txt" 2>/dev/null)" "scripts/own.sh"
  same "($v) the printed lines run" "" "$(undo_lines "$OUT")"
  same "($v) ...the worktree is at v0.19.0 again" 0.19.0 "$(tr -d '\r\n' < "$WT/.sumela/VERSION")"
  same "($v) ...and scripts/own.sh keeps the stamp commit's change" "own v2, committed with the stamp" "$(cat "$WT/scripts/own.sh")"
done

echo "== t_stamp_undo_keeps_paths_literally"
# A project path holding [ (and, where a file name may, *) is restored as that path only: as a
# pathspec it would also match the SumelaOS file the same commit overwrote, which the undo reverts.
mk_release "$WORK/relsl" 0.20.0 - "$GEN"
fx mkdir -p "$WORK/relsl/scripts"
printf 'upstream update\n' > "$WORK/relsl/scripts/update.sh"; printf 'upstream status\n' > "$WORK/relsl/scripts/status.sh"
printf 'upstream prompt\n' > "$WORK/relsl/.sumela/sumela-prompt.md"
fx g -C "$(np "$WORK/relsl")" add -A; fx g -C "$(np "$WORK/relsl")" commit -qm "release 0.20.0: its scripts and prompt"
fx g -C "$(np "$WORK/relsl")" tag -a -m "release v0.20.0" v0.20.0
SL_SRC="$(src_of "$WORK/relsl")" || exit 1
P="$WORK/sl"; WT="$WORK/sl-wt"
UP="$WORK/relsl" mk_project "$P" 0.19.0
fx mkdir -p "$P/scripts"
printf 'fork update\n' > "$P/scripts/update.sh"; printf 'project bracket v1\n' > "$P/scripts/[u]pdate.sh"
if [ "$ON_WINDOWS" != true ]; then printf 'fork status\n' > "$P/scripts/status.sh"; printf 'project star v1\n' > "$P/scripts/s*.sh"; fi
fx g -C "$(np "$P")" add -A; fx g -C "$(np "$P")" commit -qm "forks, and the project's own scripts"
fx g -C "$(np "$P")" checkout -q -b stamped
printf 'upstream update\n' > "$P/scripts/update.sh"; printf 'project bracket v2\n' > "$P/scripts/[u]pdate.sh"
if [ "$ON_WINDOWS" != true ]; then printf 'upstream status\n' > "$P/scripts/status.sh"; printf 'project star v2\n' > "$P/scripts/s*.sh"; fi
stamp "$P"; fx g -C "$(np "$P")" checkout -q main
m "$P" plan --source "$SL_SRC" --scope repo
rc_is "(setup) plan --source exits 0" 0
fx g -C "$(np "$P")" worktree add -q --no-track -b sumela/upgrade-0.20.0 "$(np "$WT")" stamped >/dev/null
m "$P" set prefix=sumela/ base=stamped "worktree=$WT"
has "the undo restores the kept paths as literal pathspecs" "$OUT" "--literal-pathspecs checkout --no-overlay HEAD --pathspec-from-file="
has "...the bracketed project path among them" "$(tr '\000' '\n' < "$P/.sumela/.upgrade/unstamp-keep.txt" 2>/dev/null)" "scripts/[u]pdate.sh"
same "the printed lines run" "" "$(undo_lines "$OUT")"
same "...the fork that commit overwrote is back (the pathspec [u]pdate.sh would have kept upstream's)" "fork update" "$(cat "$WT/scripts/update.sh")"
same "...and the project's scripts/[u]pdate.sh keeps that commit's change" "project bracket v2" "$(cat "$WT/scripts/[u]pdate.sh")"
if [ "$ON_WINDOWS" = true ]; then
  echo "  SKIP  a project path holding * (a Windows file name cannot)"
else
  same "...the fork the pathspec s*.sh would have matched is back too" "fork status" "$(cat "$WT/scripts/status.sh")"
  same "...and the project's scripts/s*.sh keeps that commit's change" "project star v2" "$(cat "$WT/scripts/s*.sh")"
fi

echo "== t_stamp_undo_reverts_mirrors_with_the_prompt"
# An IDE mirror (.sumela/mirrors.conf) that the stamp commit changed only within its marked block
# goes back with the forked prompt it mirrors, so the worktree's pre-commit (a stand-in for
# SumelaOS's drift check) takes the undo commit. A mirror whose change reaches past its block keeps
# that change (it is the project's too), and the text says what to do if the hook then refuses.
MB='<!-- SUMELA-MIRROR:BEGIN -->'; ME='<!-- SUMELA-MIRROR:END -->'
mirror_doc() { printf '%s\n%s\n%s\n%s\nwrapper bottom\n' "$1" "$MB" "$2" "$ME"; }   # <wrapper top> <block>
fx mkdir -p "$WORK/mirror-hooks"
cat > "$WORK/mirror-hooks/pre-commit" <<'EOF'
#!/bin/sh
# refuses while MIRROR.md's marked block is not .sumela/sumela-prompt.md (the drift check)
blk="$(awk '/SUMELA-MIRROR:END/ { p = 0 } p { print } /SUMELA-MIRROR:BEGIN/ { p = 1 }' MIRROR.md)"
[ "$blk" = "$(cat .sumela/sumela-prompt.md)" ] && exit 0
echo "sumela: IDE mirror(s) drifted from sumela-prompt.md" >&2
exit 1
EOF
chmod +x "$WORK/mirror-hooks/pre-commit"
# Outside the block every byte counts, each side on its own: a project line moved across the block
# (moved), a CR added to a line (cr) or a blank line added at the end (trail), with the block synced
# by the same commit, is the project's change too. Those mirrors are stored as they are (-text), so
# every platform keeps their bytes.
for v in block wrapper moved cr trail; do
  P="$WORK/mi-$v"; WT="$WORK/mi-$v-wt"
  UP="$WORK/relsl" mk_project "$P" 0.19.0
  printf 'fork prompt\n' > "$P/.sumela/sumela-prompt.md"
  printf '# IDE mirrors\n./MIRROR.md   # the IDE entry point\n' > "$P/.sumela/mirrors.conf"
  mirror_doc "wrapper top" "fork prompt" > "$P/MIRROR.md"
  case "$v" in moved|cr|trail) printf 'MIRROR.md -text\n' >> "$P/.gitattributes" ;; esac
  fx g -C "$(np "$P")" add -A; fx g -C "$(np "$P")" commit -qm "a forked prompt, and its mirror"
  fx g -C "$(np "$P")" checkout -q -b stamped
  printf 'upstream prompt\n' > "$P/.sumela/sumela-prompt.md"; printf 'app changed by the same commit\n' > "$P/app.txt"
  case "$v" in
    block) mirror_doc "wrapper top" "upstream prompt" > "$P/MIRROR.md" ;;
    wrapper) mirror_doc "wrapper top, changed with the stamp" "upstream prompt" > "$P/MIRROR.md" ;;
    moved) printf 'wrapper top\nwrapper bottom\n%s\nupstream prompt\n%s\n' "$MB" "$ME" > "$P/MIRROR.md" ;;
    cr) printf 'wrapper top\r\n%s\nupstream prompt\n%s\nwrapper bottom\n' "$MB" "$ME" > "$P/MIRROR.md" ;;
    trail) { mirror_doc "wrapper top" "upstream prompt"; printf '\n'; } > "$P/MIRROR.md" ;;
  esac
  stamp "$P"; fx g -C "$(np "$P")" checkout -q main
  m "$P" plan --source "$SL_SRC" --scope repo
  rc_is "($v) (setup) plan --source exits 0" 0
  fx g -C "$(np "$P")" worktree add -q --no-track -b sumela/upgrade-0.20.0 "$(np "$WT")" stamped >/dev/null
  m "$P" set prefix=sumela/ base=stamped "worktree=$WT"; SETOUT="$OUT"
  KEEP="$(tr '\000' '\n' < "$P/.sumela/.upgrade/unstamp-keep.txt" 2>/dev/null)"
  has "($v) app.txt is kept" "$KEEP" "app.txt"
  if [ "$v" = block ]; then
    lacks "(block) the mirror that commit changed only within its block is not kept" "$KEEP" "MIRROR.md"
    lacks "(block) ...and no drift advice is needed" "$SETOUT" "The IDE mirror(s)"
    fx git -C "$(np "$P")" config core.hooksPath "$(np "$WORK/mirror-hooks")"
    same "(block) the printed lines run, the worktree's drift check passing" "" "$(undo_lines "$SETOUT")"
    fx git -C "$(np "$P")" config --unset core.hooksPath
    same "(block) ...the mirror is back with the forked prompt" "$(mirror_doc "wrapper top" "fork prompt")" "$(tr -d '\r' < "$WT/MIRROR.md")"
    same "(block) ...the prompt is the fork" "fork prompt" "$(cat "$WT/.sumela/sumela-prompt.md")"
    same "(block) ...and app.txt keeps that commit's change" "app changed by the same commit" "$(cat "$WT/app.txt")"
  else
    has "($v) the mirror whose change reaches past its block is kept" "$KEEP" "MIRROR.md"
    has "($v) ...and the text says what to do if the drift check refuses" "$SETOUT" "The IDE mirror(s) MIRROR.md keep that commit's change, which reaches past their marked block: if the commit is refused"
    same "($v) the printed lines run" "" "$(undo_lines "$SETOUT")"
    if [ "$v" = wrapper ]; then
      same "(wrapper) ...the mirror keeps that commit's change" "$(mirror_doc "wrapper top, changed with the stamp" "upstream prompt")" "$(tr -d '\r' < "$WT/MIRROR.md")"
    else
      fx g -C "$(np "$P")" show stamped:MIRROR.md > "$WORK/mi-$v.want"
      if cmp -s "$WORK/mi-$v.want" "$WT/MIRROR.md"; then ok "($v) ...the mirror keeps that commit's change, byte for byte"
      else bad "($v) ...the mirror keeps that commit's change, byte for byte (got: $(od -c < "$WT/MIRROR.md" | head -8 | tr '\n' ' '))"; fi
    fi
  fi
done

echo "== t_stamp_only_in_main_needs_no_undo"
UP="$WORK/relst" mk_project "$WORK/st7" 0.19.0
fx g -C "$(np "$WORK/st7")" branch base-0.19; stamp "$WORK/st7"
m "$WORK/st7" plan --source "$RELST_SRC" --scope repo
has "(setup) the stamped main checkout plans from v0.19.0" "$(state_of "$WORK/st7")" "from=0.19.0"
fx g -C "$(np "$WORK/st7")" worktree add -q --no-track -b sumela/upgrade-0.20.0 "$(np "$WORK/st7-wt")" base-0.19 >/dev/null
m "$WORK/st7" set prefix=sumela/ base=base-0.19 "worktree=$WORK/st7-wt"
lacks "a worktree from a base without the stamp: set prints no revert" "$OUT" "revert"
m "$WORK/st7" record upgrade-01 done
m "$WORK/st7" run upgrade-02
rc_is "...and upgrade-02 is not gated" 0

echo "== t_stamp_by_a_merge_commit"
UP="$WORK/relst" mk_project "$WORK/st8" 0.19.0
fx g -C "$(np "$WORK/st8")" checkout -q -b side; printf 'side\n' > "$WORK/st8/side.txt"
fx g -C "$(np "$WORK/st8")" add -A; fx g -C "$(np "$WORK/st8")" commit -qm side; fx g -C "$(np "$WORK/st8")" checkout -q main
fx g -C "$(np "$WORK/st8")" merge -q --no-ff --no-commit side; printf '0.20.0\n' > "$WORK/st8/.sumela/VERSION"
fx g -C "$(np "$WORK/st8")" add .sumela/VERSION; fx g -C "$(np "$WORK/st8")" commit -qm "Merge side, with an older updater's VERSION"
MERGE8="$(git -C "$(np "$WORK/st8")" rev-parse HEAD)"
m "$WORK/st8" plan --source "$RELST_SRC" --scope repo
has "a merge commit that set VERSION is found" "$OUT" "came from commit ${MERGE8:0:12}"
fx g -C "$(np "$WORK/st8")" worktree add -q --no-track -b sumela/upgrade-0.20.0 "$(np "$WORK/st8-wt")" main >/dev/null
m "$WORK/st8" set prefix=sumela/ base=main "worktree=$WORK/st8-wt"
has "...and undone against its first parent" "$OUT" "revert -m 1 --no-commit -X no-renames $MERGE8"

echo "== t_set_worktree_on_a_newer_base_still_warns"
UP="$WORK/relst" mk_project "$WORK/st9" 0.19.0
m "$WORK/st9" plan --source "$RELST_SRC" --scope repo
fx g -C "$(np "$WORK/st9")" checkout -q -b newer; printf '0.20.1\n' > "$WORK/st9/.sumela/VERSION"
fx g -C "$(np "$WORK/st9")" commit -qam "0.20.1"; fx g -C "$(np "$WORK/st9")" checkout -q main
fx g -C "$(np "$WORK/st9")" worktree add -q --no-track -b sumela/upgrade-0.20.0 "$(np "$WORK/st9-wt")" newer >/dev/null
m "$WORK/st9" set prefix=sumela/ base=newer "worktree=$WORK/st9-wt"
has "a worktree above the target still says merge the base instead" "$OUT" "merge the base instead"
lacks "...and prints no revert" "$OUT" "revert"

echo "== t_upgrade_commit_without_ledgers_is_not_undone"
# upgrade-07's commit made without its git add -- .sumela/migrations-applied/: the ledgers sit
# uncommitted in the worktree. That VERSION commit is the procedure's own, not in the base: the gate
# names the missing git add instead of an undo, and once the ledgers are committed upgrade-07 verifies.
UP="$WORK/relst" mk_project "$WORK/st10" 0.19.0
P="$WORK/st10"; WT="$WORK/st10-upgrade"; TGT=0.20.0; STEP_LOG=""
m "$P" plan --source "$RELST_SRC" --scope repo; ORDER=""
for id in $(pending_ids); do [ "$id" = upgrade-07 ] || ORDER="$ORDER $id"; done
# shellcheck disable=SC2086
step_through "$P" $ORDER
same "(setup) every step before upgrade-07 went through" "" "$STEP_LOG"
(fx cd "$WT" && fx g add -A && fx g reset -q -- .sumela/migrations-applied && fx g commit -qm "chore(sumela): upgrade to v$TGT") >/dev/null
UPG10="$(git -C "$(np "$WT")" rev-parse HEAD)"
m "$P" verify upgrade-07
VOUT="$OUT"
rc_is "verify upgrade-07 of the upgrade commit without its ledgers is refused (exit 1)" 1
has "...naming it this procedure's upgrade commit" "$VOUT" "came from commit ${UPG10:0:12}, which holds no ledger of this upgrade"
has "...and the git add it left out" "$VOUT" "git add -- .sumela/migrations-applied/"
lacks "...never an undo of it" "$VOUT" "revert"
has "...its commit kept under the repository's commit-message rules" "$VOUT" "   (if the repository's commit-message rules require another form, keep that form and keep upgrade to v0.20.0 in the subject)"
has "...every step before upgrade-07 recorded: push it as upgrade-07 says" "$VOUT" "Then push it as upgrade-07 says, and verify upgrade-07 again."
m "$P" show upgrade-07
has "show upgrade-07 says what it waits for" "$OUT" "waiting for: the upgrade worktree's VERSION v0.20.0 came from commit ${UPG10:0:12}, which holds no ledger"
fx git -C "$(np "$P")" reflog expire --expire=now refs/heads/sumela/upgrade-0.20.0
m "$P" verify upgrade-07
has "the branch's reflog gone, the base without that commit: still the ledgers commit" "$OUT" "git add -- .sumela/migrations-applied/"
lacks "...never an undo" "$OUT" "revert"
same "the printed lines run (git add, commit)" "" "$(undo_lines "$VOUT")"
same "...the ledgers are committed" "" "$(git -C "$(np "$WT")" status --porcelain -- .sumela/migrations-applied)"
m "$P" verify upgrade-07; rc_is "...then upgrade-07 verifies" 0
m "$P" record upgrade-07 done; rc_is "...and records" 0

echo "== t_upgrade_commit_merged_into_the_base_is_not_undone"
# upgrade-07 pushes and opens the pull request before it verifies: that pull request, its commit
# without the ledgers, is merged into the base and fetched first. The commit is in the base now,
# but not in the commit the worktree started from (start, which set worktree= recorded): still the
# ledgers commit, never an undo. Recording the same worktree again keeps that start; a state
# without one says the base decided.
UP="$WORK/relst" mk_project "$WORK/st11" 0.19.0
P="$WORK/st11"; WT="$WORK/st11-upgrade"; TGT=0.20.0; STEP_LOG=""
m "$P" plan --source "$RELST_SRC" --scope repo; ORDER=""
for id in $(pending_ids); do [ "$id" = upgrade-07 ] || ORDER="$ORDER $id"; done
# shellcheck disable=SC2086
step_through "$P" $ORDER
same "(setup) every step before upgrade-07 went through" "" "$STEP_LOG"
START11="$(git -C "$(np "$P")" rev-parse main)"
has "set worktree= recorded the commit the worktree started from" "$(state_of "$P")" "start=$START11"
(fx cd "$WT" && fx g add -A && fx g reset -q -- .sumela/migrations-applied && fx g commit -qm "chore(sumela): upgrade to v$TGT") >/dev/null
UPG11="$(git -C "$(np "$WT")" rev-parse HEAD)"
fx g -C "$(np "$P")" merge -q --no-ff -m "Merge the upgrade pull request" sumela/upgrade-0.20.0
fx git -C "$(np "$P")" merge-base --is-ancestor "$UPG11" main
m "$P" verify upgrade-07
VOUT="$OUT"
rc_is "the base holds the worktree's commit without its ledgers: verify upgrade-07 is refused (exit 1)" 1
has "...naming the commit the worktree made" "$VOUT" "came from commit ${UPG11:0:12}, which holds no ledger of this upgrade"
has "...and the ledgers to commit" "$VOUT" "git add -- .sumela/migrations-applied/"
lacks "...never an undo of the merged commit" "$VOUT" "revert"
m "$P" show upgrade-07
has "show upgrade-07 prints the ledgers commit" "$OUT" "waiting for: the upgrade worktree's VERSION v0.20.0 came from commit ${UPG11:0:12}, which holds no ledger"
lacks "...never an undo" "$OUT" "revert"
m "$P" set "worktree=$WT"
rc_is "the same worktree recorded again: set exits 0" 0
has "...keeping the commit it started from" "$(state_of "$P")" "start=$START11"
m "$P" verify upgrade-07
lacks "...so verify upgrade-07 still prints no undo" "$OUT" "revert"
has "...but the ledgers commit" "$OUT" "git add -- .sumela/migrations-applied/"
cp "$P/.sumela/.upgrade/migrate.state" "$WORK/st11.state"
LC_ALL=C grep -v '^start=' "$WORK/st11.state" > "$P/.sumela/.upgrade/migrate.state"
m "$P" verify upgrade-07
has "a state without the start commit: the base decides, and the text says so" "$OUT" "Only the base told that commit from one the upgrade worktree made (the state was recorded before v0.20.0-rc.2 and has no start commit)"
has "...naming the ledgers to commit instead of the undo it prints" "$OUT" "commit the ledgers the worktree holds uncommitted instead"
lacks "...without sending the agent to set worktree= (which records no start for the same worktree)" "$OUT" "which set worktree= records"
cp "$WORK/st11.state" "$P/.sumela/.upgrade/migrate.state"
fx git -C "$(np "$P")" reflog expire --expire=now refs/heads/sumela/upgrade-0.20.0
m "$P" verify upgrade-07
has "the branch's reflog gone, the base holding that commit: its undo" "$OUT" "revert --no-commit -X no-renames $UPG11"
has "...with the other reading, the ledgers commit" "$OUT" "the branch's reflog shows no commit of it made there"
same "the printed lines run (git add, commit)" "" "$(undo_lines "$VOUT")"
m "$P" verify upgrade-07; rc_is "...then upgrade-07 verifies" 0

echo "== t_mid_procedure_commit_without_ledgers"
# A commit the upgrade worktree made after upgrade-03, without its ledgers: upgrade-04 waits for
# the ledgers commit, and the text does not send the agent to push (upgrade-07 is not reached).
UP="$WORK/relst" mk_project "$WORK/st12" 0.19.0
P="$WORK/st12"; WT="$WORK/st12-upgrade"; TGT=0.20.0; STEP_LOG=""
m "$P" plan --source "$RELST_SRC" --scope repo
step_through "$P" upgrade-01 upgrade-02 upgrade-03
same "(setup) upgrade-01 to upgrade-03 went through" "" "$STEP_LOG"
(fx cd "$WT" && fx g add -A && fx g reset -q -- .sumela/migrations-applied && fx g commit -qm "work in progress") >/dev/null
MID12="$(git -C "$(np "$WT")" rev-parse HEAD)"
m "$P" run upgrade-04
ROUT="$OUT"
rc_is "a mid-procedure commit without its ledgers: run upgrade-04 waits (exit 1)" 1
has "...saying it cannot run yet" "$ROUT" "upgrade-04 cannot run yet"
has "...naming the commit the worktree made" "$ROUT" "came from commit ${MID12:0:12}, which holds no ledger of this upgrade"
has "...and the ledgers to commit" "$ROUT" "git add -- .sumela/migrations-applied/"
lacks "...never an undo" "$ROUT" "revert"
lacks "...and no push: upgrade-07 is not reached" "$ROUT" "push it as upgrade-07 says"
has "...but the step that waited, then the next ones" "$ROUT" "Then run the step that waited for it again, and go on with the steps."
m "$P" show upgrade-04
lacks "show upgrade-04 sends no one to push either" "$OUT" "push it as upgrade-07 says"
same "the printed lines run (git add, commit)" "" "$(undo_lines "$ROUT")"
m "$P" run upgrade-04; rc_is "...then upgrade-04 runs" 0

echo "== t_base_stamp_merged_after_start_gets_the_undo"
# After upgrade-02 is recorded (its ledger uncommitted), a teammate's older updater stamps the base,
# and the upgrade branch merges the base: by a fast-forward (the branch has no commit of its own)
# and by a merge commit. That stamp is outside start too, but the branch's reflog shows no commit
# of it made there and the base holds it: the undo, with the ledgers commit as the other reading,
# never "Never undo it".
for v in ff noff; do
  UP="$WORK/relst" mk_project "$WORK/st13-$v" 0.19.0
  P="$WORK/st13-$v"; WT="$WORK/st13-$v-upgrade"; TGT=0.20.0; STEP_LOG=""
  m "$P" plan --source "$RELST_SRC" --scope repo
  step_through "$P" upgrade-01 upgrade-02
  same "($v) (setup) upgrade-01 and upgrade-02 went through" "" "$STEP_LOG"
  printf 'overwritten by the older updater\n' > "$P/app.txt"
  stamp "$P" "a teammate's older SumelaOS updater: 0.20.0"
  X13="$(git -C "$(np "$P")" rev-parse HEAD)"
  if [ "$v" = ff ]; then fx g -C "$(np "$WT")" merge -q --ff-only main
  else fx g -C "$(np "$WT")" merge -q --no-ff --no-edit main; fi
  m "$P" show upgrade-03
  SOUT="$OUT"
  has "($v) the base's stamp merged into the upgrade branch after start: show upgrade-03 prints its undo" "$SOUT" "revert --no-commit -X no-renames $X13"
  lacks "($v) ...never 'this procedure's own'" "$SOUT" "Never undo it"
  has "($v) ...saying how it came in" "$SOUT" "the branch's reflog shows no commit of it made there"
  has "($v) ...naming the other reading, upgrade-03 not recorded yet: record it, if the worktree made that commit after the apply ran" "$SOUT" "record upgrade-03 done (its verify and record go through; only the apply that ran passes that verify), and this note then names the ledgers commit as the other reading"
  m "$P" run upgrade-03
  rc_is "($v) run upgrade-03 waits for that undo (exit 1)" 1
  lacks "($v) ...never 'this procedure's own' there either" "$OUT" "Never undo it"
  same "($v) the printed lines run (revert, commit)" "" "$(undo_lines "$SOUT")"
  m "$P" run upgrade-03; rc_is "($v) ...then upgrade-03 runs" 0
done

echo "== t_stamp_merged_from_another_ref_gets_the_undo"
# The state records base=main. A teammate's older updater pushes its stamp to origin/main, and the
# upgrade worktree fetches and merges origin/main: by a fast-forward and by a merge commit. main
# does not hold that stamp, but the branch's reflog reaches back to start (its "branch: Created
# from") and shows no commit of it made there: the undo, with the ledgers commit as the other
# reading, never "Never undo it", whatever the base holds.
for v in ff noff; do
  UP="$WORK/relst" mk_project "$WORK/st17-$v" 0.19.0
  P="$WORK/st17-$v"; WT="$WORK/st17-$v-upgrade"; MATE="$WORK/st17-$v-mate"; TGT=0.20.0; STEP_LOG=""
  fx g init -q --bare "$(np "$WORK/st17-$v-origin.git")"
  fx g -C "$(np "$P")" remote add origin "$(np "$WORK/st17-$v-origin.git")"
  fx g -C "$(np "$P")" push -q origin main
  m "$P" plan --source "$RELST_SRC" --scope repo
  step_through "$P" upgrade-01 upgrade-02
  same "($v) (setup) upgrade-01 and upgrade-02 went through" "" "$STEP_LOG"
  has "($v) (setup) the state records base=main" "$(state_of "$P")" "base=main"
  fx g clone -q "$(np "$WORK/st17-$v-origin.git")" "$(np "$MATE")"
  printf 'overwritten by the older updater\n' > "$MATE/app.txt"
  stamp "$MATE" "a teammate's older SumelaOS updater: 0.20.0"
  X17="$(git -C "$(np "$MATE")" rev-parse HEAD)"
  fx g -C "$(np "$MATE")" push -q origin main
  fx g -C "$(np "$WT")" fetch -q origin
  if [ "$v" = ff ]; then fx g -C "$(np "$WT")" merge -q --ff-only origin/main
  else fx g -C "$(np "$WT")" merge -q --no-ff --no-edit origin/main; fi
  git -C "$(np "$P")" merge-base --is-ancestor "$X17" main
  same "($v) (setup) main, the recorded base, does not hold the stamp" 1 "$?"
  m "$P" show upgrade-03
  SOUT="$OUT"
  has "($v) the stamp merged from origin/main after start: show upgrade-03 prints its undo" "$SOUT" "revert --no-commit -X no-renames $X17"
  lacks "($v) ...never 'this procedure's own'" "$SOUT" "Never undo it"
  has "($v) ...saying how it came in" "$SOUT" "the branch's reflog shows no commit of it made there"
  has "($v) ...naming the other reading, upgrade-03 not recorded yet: record it, if the worktree made that commit after the apply ran" "$SOUT" "record upgrade-03 done (its verify and record go through; only the apply that ran passes that verify), and this note then names the ledgers commit as the other reading"
  m "$P" run upgrade-03
  rc_is "($v) run upgrade-03 waits for that undo (exit 1)" 1
  lacks "($v) ...never 'this procedure's own' there either" "$OUT" "Never undo it"
  same "($v) the printed lines run (revert, commit)" "" "$(undo_lines "$SOUT")"
  m "$P" run upgrade-03; rc_is "($v) ...then upgrade-03 runs" 0
done

echo "== t_truncated_reflog_falls_back_to_the_base"
# A commit the upgrade worktree made without its ledgers, then a later commit there; the branch's
# reflog loses its older entries (git reflog delete), so it no longer reaches back to start nor
# lists the VERSION commit. Only then does the base decide: main lacks that commit, so it stays
# the worktree's own (the ledgers commit, never an undo).
UP="$WORK/relst" mk_project "$WORK/st19" 0.19.0
P="$WORK/st19"; WT="$WORK/st19-upgrade"; TGT=0.20.0; STEP_LOG=""
m "$P" plan --source "$RELST_SRC" --scope repo
step_through "$P" upgrade-01 upgrade-02 upgrade-03
same "(setup) upgrade-01 to upgrade-03 went through" "" "$STEP_LOG"
(fx cd "$WT" && fx g add -A && fx g reset -q -- .sumela/migrations-applied && fx g commit -qm "work in progress") >/dev/null
MID19="$(git -C "$(np "$WT")" rev-parse HEAD)"
printf 'more\n' > "$WT/more.txt"
(fx cd "$WT" && fx g add -- more.txt && fx g commit -qm "more work") >/dev/null
fx git -C "$(np "$WT")" reflog delete "refs/heads/sumela/upgrade-$TGT@{1}"
fx git -C "$(np "$WT")" reflog delete "refs/heads/sumela/upgrade-$TGT@{1}"
same "(setup) the branch's reflog now holds only the later commit" "commit: more work" "$(git -C "$(np "$WT")" log -g --format=%gs "refs/heads/sumela/upgrade-$TGT" -- | tr -d '\r')"
m "$P" run upgrade-04
ROUT="$OUT"
rc_is "a reflog that no longer reaches back to start, main without the commit: run upgrade-04 waits (exit 1)" 1
has "...for the ledgers commit: the base decided the commit is the worktree's own" "$ROUT" "came from commit ${MID19:0:12}, which holds no ledger of this upgrade"
lacks "...never an undo" "$ROUT" "revert"

echo "== t_declined_step_keeps_the_push_line"
# upgrade-05 recorded declined (upgrade.md: python3 missing), then upgrade-07's commit made without
# its ledgers: upgrade-07 requires only upgrade-06, so a declined step stops neither its commit nor
# its push, and the text still says to push.
UP="$WORK/relst" mk_project "$WORK/st14" 0.19.0
P="$WORK/st14"; WT="$WORK/st14-upgrade"; TGT=0.20.0; STEP_LOG=""
m "$P" plan --source "$RELST_SRC" --scope repo; ORDER=""
for id in $(pending_ids); do case "$id" in upgrade-05|upgrade-07) ;; *) ORDER="$ORDER $id" ;; esac; done
# shellcheck disable=SC2086
step_through "$P" $ORDER
same "(setup) every step but upgrade-05 and upgrade-07 went through" "" "$STEP_LOG"
m "$P" record upgrade-05 declined; rc_is "(setup) upgrade-05 recorded declined" 0
(fx cd "$WT" && fx g add -A && fx g reset -q -- .sumela/migrations-applied && fx g commit -qm "chore(sumela): upgrade to v$TGT") >/dev/null
UPG14="$(git -C "$(np "$WT")" rev-parse HEAD)"
m "$P" verify upgrade-07
VOUT="$OUT"
rc_is "upgrade-05 declined, upgrade-07's commit without its ledgers: verify upgrade-07 is refused (exit 1)" 1
has "...naming the commit the worktree made" "$VOUT" "came from commit ${UPG14:0:12}, which holds no ledger of this upgrade"
has "...and the push: a declined step does not stop upgrade-07's" "$VOUT" "Then push it as upgrade-07 says, and verify upgrade-07 again."
lacks "...not the text for a step that waited" "$VOUT" "Then run the step that waited for it again"
same "the printed lines run (git add, commit)" "" "$(undo_lines "$VOUT")"
m "$P" verify upgrade-07; rc_is "...then upgrade-07 verifies" 0

echo "== t_declined_required_step_drops_the_push_line"
# upgrade-06 recorded declined (then, in a second project, not-applicable), then a commit without
# the ledgers: upgrade-07 requires upgrade-06, and requires is met only by done, so record
# upgrade-07 done would refuse. The text sends the agent to the step that waited, never to push.
for v in declined not-applicable; do
  UP="$WORK/relst" mk_project "$WORK/st18-$v" 0.19.0
  P="$WORK/st18-$v"; WT="$WORK/st18-$v-upgrade"; TGT=0.20.0; STEP_LOG=""
  m "$P" plan --source "$RELST_SRC" --scope repo; ORDER=""
  for id in $(pending_ids); do case "$id" in upgrade-06|upgrade-07) ;; *) ORDER="$ORDER $id" ;; esac; done
  # shellcheck disable=SC2086
  step_through "$P" $ORDER
  same "($v) (setup) every step but upgrade-06 and upgrade-07 went through" "" "$STEP_LOG"
  m "$P" record upgrade-06 "$v"; rc_is "($v) (setup) upgrade-06 recorded $v" 0
  (fx cd "$WT" && fx g add -A && fx g reset -q -- .sumela/migrations-applied && fx g commit -qm "chore(sumela): upgrade to v$TGT") >/dev/null
  UPG18="$(git -C "$(np "$WT")" rev-parse HEAD)"
  m "$P" verify upgrade-07
  VOUT="$OUT"
  rc_is "($v) upgrade-06 not done, a commit without the ledgers: verify upgrade-07 is refused (exit 1)" 1
  has "($v) ...naming the commit the worktree made" "$VOUT" "came from commit ${UPG18:0:12}, which holds no ledger of this upgrade"
  has "($v) ...and the ledgers to commit" "$VOUT" "git add -- .sumela/migrations-applied/"
  lacks "($v) ...but no push: upgrade-07 requires upgrade-06" "$VOUT" "push it as upgrade-07 says"
  has "($v) ...the step that waited instead" "$VOUT" "Then run the step that waited for it again, and go on with the steps."
  m "$P" show upgrade-07
  has "($v) show upgrade-07 names the step it waits for" "$OUT" "upgrade-06 ($v)"
  lacks "($v) ...and sends no one to push" "$OUT" "push it as upgrade-07 says"
  has "($v) ...but to the step that waited" "$OUT" "Then run the step that waited for it again, and go on with the steps."
  m "$P" plan
  lacks "($v) plan's note sends no one to push either" "$OUT" "push it as upgrade-07 says"
  has "($v) ...but to the step that waited" "$OUT" "Then run the step that waited for it again, and go on with the steps."
done

echo "== t_moved_worktree_keeps_its_start"
# The upgrade worktree is moved (git worktree move) after its commit without the ledgers, and
# recorded again at the new path: on the recorded branch, it keeps the start recorded before, so
# that commit stays the procedure's own (the ledgers commit, never an undo).
UP="$WORK/relst" mk_project "$WORK/st15" 0.19.0
P="$WORK/st15"; WT="$WORK/st15-upgrade"; TGT=0.20.0; STEP_LOG=""
m "$P" plan --source "$RELST_SRC" --scope repo; ORDER=""
for id in $(pending_ids); do [ "$id" = upgrade-07 ] || ORDER="$ORDER $id"; done
# shellcheck disable=SC2086
step_through "$P" $ORDER
same "(setup) every step before upgrade-07 went through" "" "$STEP_LOG"
START15="$(git -C "$(np "$P")" rev-parse main)"
(fx cd "$WT" && fx g add -A && fx g reset -q -- .sumela/migrations-applied && fx g commit -qm "chore(sumela): upgrade to v$TGT") >/dev/null
fx g -C "$(np "$P")" worktree move "$(np "$WT")" "$(np "$WORK/st15-moved")"
WT="$WORK/st15-moved"
m "$P" set "worktree=$WT"
SOUT="$OUT"
rc_is "the moved worktree recorded again: set exits 0" 0
has "...keeping the start recorded before" "$(state_of "$P")" "start=$START15"
lacks "...recording no new one" "$SOUT" "recorded start="
lacks "...and printing no undo of the worktree's own commit" "$SOUT" "revert"
m "$P" verify upgrade-07
has "verify upgrade-07 at the new path prints the ledgers commit" "$OUT" "git add -- .sumela/migrations-applied/"
lacks "...never an undo" "$OUT" "revert"

echo "== t_stamp_committed_on_the_branch_before_the_apply_gets_the_undo"
# After upgrade-02 is recorded (its ledger uncommitted), a teammate's older updater's stamp on
# origin/main is committed on the upgrade branch by a commit made there: a squash merge (sq), a
# cherry-pick -n (cpn), an amend of the fast-forwarded stamp (amend); or an older updater runs in the
# worktree and its writes are committed (inwt). The branch's reflog shows each as "commit:" or
# "commit (amend):", but upgrade-03, the only step that raises VERSION, is not recorded: the undo,
# with the ledgers commit as the other reading, never "Never undo it". The gate lets upgrade-03's
# verify and record through, but only the apply that ran passes that verify.
for v in sq cpn amend inwt; do
  UP="$WORK/relst" mk_project "$WORK/st20-$v" 0.19.0
  P="$WORK/st20-$v"; WT="$WORK/st20-$v-upgrade"; MATE="$WORK/st20-$v-mate"; TGT=0.20.0; STEP_LOG=""
  fx g init -q --bare "$(np "$WORK/st20-$v-origin.git")"
  fx g -C "$(np "$P")" remote add origin "$(np "$WORK/st20-$v-origin.git")"
  fx g -C "$(np "$P")" push -q origin main
  m "$P" plan --source "$RELST_SRC" --scope repo
  step_through "$P" upgrade-01 upgrade-02
  same "($v) (setup) upgrade-01 and upgrade-02 went through" "" "$STEP_LOG"
  if [ "$v" = inwt ]; then
    printf 'overwritten by the older updater\n' > "$WT/app.txt"; printf '0.20.0\n' > "$WT/.sumela/VERSION"
    fx g -C "$(np "$WT")" commit -qam "chore: update SumelaOS to 0.20.0"
  else
    fx g clone -q "$(np "$WORK/st20-$v-origin.git")" "$(np "$MATE")"
    printf 'overwritten by the older updater\n' > "$MATE/app.txt"
    stamp "$MATE" "a teammate's older SumelaOS updater: 0.20.0"
    X20="$(git -C "$(np "$MATE")" rev-parse HEAD)"
    fx g -C "$(np "$MATE")" push -q origin main
    fx g -C "$(np "$WT")" fetch -q origin
    case "$v" in
      sq) fx g -C "$(np "$WT")" merge -q --squash origin/main > /dev/null; fx g -C "$(np "$WT")" commit -qm "Update from main" ;;
      cpn) fx g -C "$(np "$WT")" cherry-pick -n "$X20"; fx g -C "$(np "$WT")" commit -qm "bring main's change" ;;
      amend) fx g -C "$(np "$WT")" merge -q --ff-only origin/main; printf 'x\n' > "$WT/extra.txt"
             fx g -C "$(np "$WT")" add extra.txt; fx g -C "$(np "$WT")" commit -q --amend --no-edit ;;
    esac
  fi
  C20="$(git -C "$(np "$WT")" rev-parse HEAD)"
  m "$P" show upgrade-03
  SOUT="$OUT"
  has "($v) a VERSION commit made on the branch before the apply was recorded: show upgrade-03 prints its undo" "$SOUT" "revert --no-commit -X no-renames $C20"
  lacks "($v) ...never 'this procedure's own'" "$SOUT" "Never undo it"
  has "($v) ...saying no step of the procedure had raised VERSION yet" "$SOUT" "before this procedure's apply (upgrade-03, the only step that raises VERSION) was recorded done"
  has "($v) ...naming the other reading: record upgrade-03 if the worktree made it after the apply ran" "$SOUT" "record upgrade-03 done (its verify and record go through; only the apply that ran passes that verify)"
  m "$P" run upgrade-03
  rc_is "($v) run upgrade-03 waits for that undo (exit 1)" 1
  m "$P" record upgrade-03 done
  rc_is "($v) record upgrade-03 done goes through the gate, but its verify fails: no apply ran (exit 3)" 3
  has "($v) ...so nothing is recorded" "$OUT" "not recorded: upgrade-03 is done only when its verify passes"
  same "($v) the printed lines run (revert, keep the outside paths, commit)" "" "$(undo_lines "$SOUT")"
  same "($v) ...the worktree is at v0.19.0 again" 0.19.0 "$(tr -d '\r\n' < "$WT/.sumela/VERSION")"
  m "$P" run upgrade-03; rc_is "($v) ...then upgrade-03 runs" 0
done

echo "== t_own_commit_before_upgrade03_recorded_names_both_readings"
# The upgrade worktree commits right after upgrade-03 ran, before it is recorded (its ledgers left
# out). Until upgrade-03 is recorded, that commit reads as one made before the apply: both
# readings, never the undo alone. Recording upgrade-03 done goes through the gate (its verify sees
# the apply that ran); the commit is then the procedure's own, and the ledgers commit follows.
UP="$WORK/relst" mk_project "$WORK/st28" 0.19.0
P="$WORK/st28"; WT="$WORK/st28-upgrade"; TGT=0.20.0; STEP_LOG=""
m "$P" plan --source "$RELST_SRC" --scope repo
step_through "$P" upgrade-01 upgrade-02
same "(setup) upgrade-01 and upgrade-02 went through" "" "$STEP_LOG"
m "$P" run upgrade-03; rc_is "(setup) upgrade-03 runs" 0
(fx cd "$WT" && fx g add -A && fx g reset -q -- .sumela/migrations-applied && fx g commit -qm "work in progress") >/dev/null
C28="$(git -C "$(np "$WT")" rev-parse HEAD)"
m "$P" show upgrade-03
has "the worktree's commit between upgrade-03's run and its record: the undo is printed" "$OUT" "revert --no-commit -X no-renames $C28"
has "...with the other reading, recording upgrade-03" "$OUT" "If the upgrade worktree made it after upgrade-03 ran and before upgrade-03 was recorded, never undo it"
m "$P" record upgrade-03 done
rc_is "record upgrade-03 done goes through the gate: the apply ran (exit 0)" 0
m "$P" show upgrade-04
has "...then the commit is the procedure's own: the ledgers commit" "$OUT" "so it is this procedure's own. Never undo it."
lacks "...never an undo of it" "$OUT" "revert"
same "the printed lines run (git add, commit)" "" "$(undo_lines "$OUT")"
m "$P" run upgrade-04; rc_is "...then upgrade-04 runs" 0

echo "== t_early_ledgers_committed_keep_the_gate"
# upgrade-01's and upgrade-02's ledgers show only that a worktree was made and a dry run done: a
# progress commit that swept them in (git add -A) neither hides a stamp the base carried (base) nor
# one a teammate's older updater pushed to origin/main afterwards, brought in by a rebase (rebase) or
# a merge (noff).
UP="$WORK/relst" mk_project "$WORK/st21" 0.19.0
P="$WORK/st21"; WT="$WORK/st21-upgrade"
fx g -C "$(np "$P")" checkout -q -b stamped
printf 'overwritten by the older updater\n' > "$P/app.txt"; stamp "$P"
X21="$(git -C "$(np "$P")" rev-parse HEAD)"; fx g -C "$(np "$P")" checkout -q main
m "$P" plan --source "$RELST_SRC" --scope repo
fx g -C "$(np "$P")" worktree add -q --no-track -b sumela/upgrade-0.20.0 "$(np "$WT")" stamped >/dev/null
m "$P" set prefix=sumela/ base=stamped "worktree=$WT"
m "$P" record upgrade-01 done; rc_is "(base) (setup) upgrade-01 records" 0
fx g -C "$(np "$WT")" add -A; fx g -C "$(np "$WT")" commit -qm "progress"
has "(base) (setup) the progress commit holds upgrade-01's ledger" "$(git -C "$(np "$WT")" ls-tree --name-only "HEAD:./.sumela/migrations-applied" 2>/dev/null)" "upgrade-01@0.20.0"
m "$P" run upgrade-02
rc_is "(base) the stamp in the base, upgrade-01's ledger committed: run upgrade-02 still waits (exit 1)" 1
has "(base) ...for the stamp's undo" "$OUT" "revert --no-commit -X no-renames $X21"
m "$P" plan --scope repo
has "(base) ...and plan notes it" "$OUT" "  note:  the upgrade worktree's VERSION v0.20.0 came from commit ${X21:0:12}"
for v in rebase noff; do
  UP="$WORK/relst" mk_project "$WORK/st22-$v" 0.19.0
  P="$WORK/st22-$v"; WT="$WORK/st22-$v-upgrade"; MATE="$WORK/st22-$v-mate"; TGT=0.20.0; STEP_LOG=""
  fx g init -q --bare "$(np "$WORK/st22-$v-origin.git")"
  fx g -C "$(np "$P")" remote add origin "$(np "$WORK/st22-$v-origin.git")"
  fx g -C "$(np "$P")" push -q origin main
  m "$P" plan --source "$RELST_SRC" --scope repo
  step_through "$P" upgrade-01 upgrade-02
  same "($v) (setup) upgrade-01 and upgrade-02 went through" "" "$STEP_LOG"
  fx g -C "$(np "$WT")" add -A; fx g -C "$(np "$WT")" commit -qm "progress"
  fx g clone -q "$(np "$WORK/st22-$v-origin.git")" "$(np "$MATE")"
  printf 'overwritten by the older updater\n' > "$MATE/app.txt"
  stamp "$MATE" "a teammate's older SumelaOS updater: 0.20.0"
  X22="$(git -C "$(np "$MATE")" rev-parse HEAD)"
  fx g -C "$(np "$MATE")" push -q origin main
  fx g -C "$(np "$WT")" fetch -q origin
  if [ "$v" = rebase ]; then fx g -C "$(np "$WT")" rebase -q origin/main
  else fx g -C "$(np "$WT")" merge -q --no-ff --no-edit origin/main; fi
  m "$P" show upgrade-03
  has "($v) a stamp from origin/main after a progress commit that swept in upgrade-01's and upgrade-02's ledgers: show upgrade-03 prints its undo" "$OUT" "revert --no-commit -X no-renames $X22"
  m "$P" run upgrade-03
  rc_is "($v) ...and run upgrade-03 waits (exit 1)" 1
done

echo "== t_stamp_merged_after_the_upgrade_commit"
# A teammate's older updater's stamp on origin/main overwrote a fork of a SumelaOS script and changed
# the project's app.txt. It reaches the upgrade branch by a merge after the branch's own VERSION
# commit: (wip) upgrade-01..03 recorded, a commit without the ledgers, then git merge origin/main;
# (nolog) the same with no branch reflog (core.logAllRefUpdates=false): only origin/main tells the
# stamp from the branch's own; (pr) upgrade-07's commit with its ledgers is pushed, the host's
# "Update branch" merges main into the pull request's branch, and the worktree pulls it. The merge is
# TREESAME on VERSION to the branch, so git log's default walk sees only the branch's commit. The note
# names the merge and prints the checkout that puts the upgrade's copies of the SumelaOS files it
# took back (VERSION and app.txt stay); upgrade-07 verifies through the merge and that commit.
for v in wip nolog pr; do
  UP="$WORK/relsl" mk_project "$WORK/st23-$v" 0.19.0
  P="$WORK/st23-$v"; WT="$WORK/st23-$v-upgrade"; MATE="$WORK/st23-$v-mate"; TGT=0.20.0; STEP_LOG=""
  fx mkdir -p "$P/scripts"; printf 'fork update\n' > "$P/scripts/update.sh"
  fx g -C "$(np "$P")" add -A; fx g -C "$(np "$P")" commit -qm "a fork of a SumelaOS script"
  [ "$v" != nolog ] || fx g -C "$(np "$P")" config core.logAllRefUpdates false
  fx g init -q --bare "$(np "$WORK/st23-$v-origin.git")"
  fx g -C "$(np "$P")" remote add origin "$(np "$WORK/st23-$v-origin.git")"
  fx g -C "$(np "$P")" push -q origin main
  m "$P" plan --source "$SL_SRC" --scope repo
  if [ "$v" = pr ]; then
    ORDER=""; for id in $(pending_ids); do [ "$id" = upgrade-07 ] || ORDER="$ORDER $id"; done
    # shellcheck disable=SC2086
    step_through "$P" $ORDER
    (fx cd "$WT" && fx g add -A && fx g commit -qm "chore(sumela): upgrade to v$TGT") >/dev/null
    fx g -C "$(np "$WT")" push -q origin "HEAD:refs/heads/sumela/upgrade-$TGT"
  else
    step_through "$P" upgrade-01 upgrade-02 upgrade-03
    (fx cd "$WT" && fx g add -A && fx g reset -q -- .sumela/migrations-applied && fx g commit -qm "work in progress") >/dev/null
  fi
  same "($v) (setup) the steps went through" "" "$STEP_LOG"
  fx g clone -q "$(np "$WORK/st23-$v-origin.git")" "$(np "$MATE")"
  printf 'upstream update\n' > "$MATE/scripts/update.sh"; printf 'app changed by the same commit\n' > "$MATE/app.txt"
  stamp "$MATE" "a teammate's older SumelaOS updater: 0.20.0"
  X23="$(git -C "$(np "$MATE")" rev-parse HEAD)"
  fx g -C "$(np "$MATE")" push -q origin main
  if [ "$v" = pr ]; then
    fx g clone -q "$(np "$WORK/st23-$v-origin.git")" "$(np "$WORK/st23-$v-host")"
    fx g -C "$(np "$WORK/st23-$v-host")" checkout -q "sumela/upgrade-$TGT"
    fx g -C "$(np "$WORK/st23-$v-host")" merge -q --no-ff --no-edit origin/main
    fx g -C "$(np "$WORK/st23-$v-host")" push -q origin "sumela/upgrade-$TGT"
    fx g -C "$(np "$WT")" pull -q --ff-only origin "sumela/upgrade-$TGT"
    NEXT=upgrade-07
  else
    fx g -C "$(np "$WT")" fetch -q origin
    fx g -C "$(np "$WT")" merge -q --no-ff --no-edit origin/main
    NEXT=upgrade-04
  fi
  M23="$(git -C "$(np "$WT")" rev-parse HEAD)"; M23P="$(git -C "$(np "$WT")" rev-parse HEAD^1)"
  same "($v) (setup) the merge took the stamp's copy of the forked script" "upstream update" "$(cat "$WT/scripts/update.sh")"
  m "$P" show "$NEXT"
  SOUT="$OUT"
  has "($v) a stamp merged in after the branch's own VERSION commit: show $NEXT names it and the merge" "$SOUT" "the upgrade branch took in commit ${X23:0:12} with merge ${M23:0:12}, made when the branch was at v0.20.0 already"
  has "($v) ...and prints the checkout of the upgrade's copies from the merge's first parent" "$SOUT" "--literal-pathspecs checkout --no-overlay $M23P --pathspec-from-file="
  lacks "($v) ...never a revert (it would take VERSION and the upgrade back)" "$SOUT" "revert"
  RESTORE="$(tr '\000' '\n' < "$P/.sumela/.upgrade/unstamp-restore.txt" 2>/dev/null)"
  has "($v) ...the forked script among the files put back" "$RESTORE" "scripts/update.sh"
  lacks "($v) ...not the project's app.txt" "$RESTORE" "app.txt"
  lacks "($v) ...nor VERSION" "$RESTORE" ".sumela/VERSION"
  if [ "$v" = pr ]; then
    has "(pr) ...every ledger committed: then push, as upgrade-07 says" "$SOUT" "Then push it as upgrade-07 says, and verify upgrade-07 again."
    m "$P" verify upgrade-07; rc_is "(pr) verify upgrade-07 waits for it (exit 1)" 1
    m "$P" plan --scope repo
    has "(pr) ...and plan notes it" "$OUT" "  note:  the upgrade branch took in commit ${X23:0:12}"
  else
    lacks "($v) ...not the push: steps are pending" "$SOUT" "push it as upgrade-07 says"
    m "$P" run upgrade-04; rc_is "($v) run upgrade-04 waits for it (exit 1)" 1
  fi
  if [ "$v" = wip ]; then
    printf 'a local edit\n' > "$WT/scripts/update.sh"
    m "$P" show upgrade-04
    has "(wip) a file to put back holds uncommitted changes: the note names it" "$OUT" "Some of them hold uncommitted changes, which putting them back would overwrite: scripts/update.sh"
    lacks "(wip) ...and prints no checkout over them" "$OUT" "checkout --no-overlay"
    fx g -C "$(np "$WT")" checkout -q -- scripts/update.sh
  fi
  same "($v) the printed lines run (checkout, commit)" "" "$(undo_lines "$SOUT")"
  same "($v) ...the fork is back" "fork update" "$(cat "$WT/scripts/update.sh")"
  same "($v) ...VERSION stays at the target" 0.20.0 "$(tr -d '\r\n' < "$WT/.sumela/VERSION")"
  same "($v) ...and app.txt keeps that commit's change" "app changed by the same commit" "$(cat "$WT/app.txt")"
  if [ "$v" = pr ]; then
    m "$P" verify upgrade-07; rc_is "(pr) ...then upgrade-07 verifies, through the merge and that commit" 0
    m "$P" record upgrade-07 done; rc_is "(pr) ...and records" 0
  else
    m "$P" show upgrade-04
    has "($v) ...then the branch's own commit gets the ledgers commit" "$OUT" "so it is this procedure's own. Never undo it."
    same "($v) the printed lines run (git add, commit)" "" "$(undo_lines "$OUT")"
    m "$P" run upgrade-04; rc_is "($v) ...then upgrade-04 runs" 0
  fi
done

echo "== t_stamp_undo_keeps_paths_gone_from_head"
# The stamp commit in the base also changed app.txt and added notes.txt; a later project commit,
# before the worktree is cut, deletes notes.txt (del) or renames app.txt to app2.txt (rename). A
# path HEAD no longer holds is removed after the revert, never named to the checkout (which would
# stop as a whole and restore none); the revert detects no rename. Every project path stays as
# committed.
for v in del rename; do
  P="$WORK/st24-$v"; WT="$WORK/st24-$v-wt"
  UP="$WORK/relst" mk_project "$P" 0.19.0
  printf 'line1\nline2\nline3\nline4\nline5\n' > "$P/app.txt"
  fx g -C "$(np "$P")" add -A; fx g -C "$(np "$P")" commit -qm "app"
  fx g -C "$(np "$P")" checkout -q -b stamped
  printf 'line1\nline2 CHANGED WITH THE STAMP\nline3\nline4\nline5\n' > "$P/app.txt"
  printf 'project notes added with the stamp\n' > "$P/notes.txt"; fx g -C "$(np "$P")" add notes.txt
  stamp "$P"
  case "$v" in
    del) fx g -C "$(np "$P")" rm -q notes.txt; fx g -C "$(np "$P")" commit -qm "drop the notes"; GONE=notes.txt; F24=app.txt ;;
    rename) fx g -C "$(np "$P")" mv app.txt app2.txt; fx g -C "$(np "$P")" commit -qm "rename app.txt"; GONE=app.txt; F24=app2.txt ;;
  esac
  fx g -C "$(np "$P")" checkout -q main
  m "$P" plan --source "$RELST_SRC" --scope repo
  fx g -C "$(np "$P")" worktree add -q --no-track -b sumela/upgrade-0.20.0 "$(np "$WT")" stamped >/dev/null
  m "$P" set prefix=sumela/ base=stamped "worktree=$WT"; SETOUT="$OUT"
  has "($v) the undo removes a kept path HEAD no longer holds" "$SETOUT" "--literal-pathspecs rm -q -f --ignore-unmatch --pathspec-from-file="
  has "($v) ...$GONE among them" "$(tr '\000' '\n' < "$P/.sumela/.upgrade/unstamp-absent.txt" 2>/dev/null)" "$GONE"
  lacks "($v) ...which the checkout's list no longer names" "$(tr '\000' '\n' < "$P/.sumela/.upgrade/unstamp-keep.txt" 2>/dev/null)" "$GONE"
  has "($v) ...and the revert detects no rename" "$SETOUT" "revert --no-commit -X no-renames"
  L24="$(undo_lines "$SETOUT")"
  if [ "$v" = del ]; then same "(del) the printed lines run" "" "$L24"
  else
    lacks "(rename) the printed lines after the revert (which stops on app.txt) run" "$L24" "checkout"
    lacks "(rename) ...the removal too" "$L24" " rm "
    lacks "(rename) ...and the commit" "$L24" "commit -m"
  fi
  same "($v) ...$F24 keeps the stamp commit's change" "line2 CHANGED WITH THE STAMP" "$(sed -n 2p "$WT/$F24" 2>/dev/null)"
  if [ "$v" = del ]; then
    if [ ! -e "$WT/notes.txt" ]; then ok "(del) ...notes.txt, deleted by a later commit, stays gone"; else bad "(del) ...notes.txt, deleted by a later commit, stays gone"; fi
  else
    same "(rename) ...notes.txt, which that commit added, stays" "project notes added with the stamp" "$(cat "$WT/notes.txt" 2>/dev/null)"
    if [ ! -e "$WT/app.txt" ]; then ok "(rename) ...and app.txt stays renamed"; else bad "(rename) ...and app.txt stays renamed"; fi
  fi
  same "($v) ...the worktree is at v0.19.0 again" 0.19.0 "$(tr -d '\r\n' < "$WT/.sumela/VERSION")"
  same "($v) ...and the undo is committed" "" "$(git -C "$(np "$WT")" status --porcelain --untracked-files=no)"
done

echo "== t_reflog_missing_another_ref_holds_the_stamp"
# No branch reflog (core.logAllRefUpdates=false). A teammate's older updater's stamp on origin/main
# reaches the upgrade branch by a fast-forward (ff) or a merge (noff); main, the recorded base, does
# not hold it. A ref other than the upgrade branch's own holds it: the undo, with the ledgers commit
# as the other reading, never "Never undo it".
for v in ff noff; do
  UP="$WORK/relst" mk_project "$WORK/st25-$v" 0.19.0
  P="$WORK/st25-$v"; WT="$WORK/st25-$v-upgrade"; MATE="$WORK/st25-$v-mate"; TGT=0.20.0; STEP_LOG=""
  fx g -C "$(np "$P")" config core.logAllRefUpdates false
  fx g init -q --bare "$(np "$WORK/st25-$v-origin.git")"
  fx g -C "$(np "$P")" remote add origin "$(np "$WORK/st25-$v-origin.git")"
  fx g -C "$(np "$P")" push -q origin main
  m "$P" plan --source "$RELST_SRC" --scope repo
  step_through "$P" upgrade-01 upgrade-02
  same "($v) (setup) upgrade-01 and upgrade-02 went through" "" "$STEP_LOG"
  fx g clone -q "$(np "$WORK/st25-$v-origin.git")" "$(np "$MATE")"
  printf 'overwritten by the older updater\n' > "$MATE/app.txt"
  stamp "$MATE" "a teammate's older SumelaOS updater: 0.20.0"
  X25="$(git -C "$(np "$MATE")" rev-parse HEAD)"
  fx g -C "$(np "$MATE")" push -q origin main
  fx g -C "$(np "$WT")" fetch -q origin
  if [ "$v" = ff ]; then fx g -C "$(np "$WT")" merge -q --ff-only origin/main
  else fx g -C "$(np "$WT")" merge -q --no-ff --no-edit origin/main; fi
  same "($v) (setup) the upgrade branch has no reflog" "0" "$(git -C "$(np "$WT")" log -g --format=%gs "refs/heads/sumela/upgrade-$TGT" -- 2>/dev/null | wc -l | tr -d ' ')"
  m "$P" show upgrade-03
  SOUT="$OUT"
  has "($v) no reflog, origin/main holding the stamp: show upgrade-03 prints its undo" "$SOUT" "revert --no-commit -X no-renames $X25"
  lacks "($v) ...never 'this procedure's own'" "$SOUT" "Never undo it"
  has "($v) ...saying it came into the branch" "$SOUT" "the branch's reflog shows no commit of it made there"
done

echo "== t_undo_and_mid_commits_leave_upgrade07_unverified"
# upgrade-07's verify reads the subjects of the first-parent commits from the one that last carried
# upgrade-06's ledger to HEAD. Neither the undo commit (undo) nor a ledgers commit made mid-procedure
# (mid) says "upgrade to v0.20.0": with upgrade-02..06 then recorded and nothing else committed,
# upgrade-07 neither verifies nor records.
same "the synthetic upgrade-07's verify is the shipped one" \
  "$(LC_ALL=C sed -n '/^id: upgrade-07$/,/^```$/s/^verify: //p' "$REPO_ROOT/scripts/sumela-migrations/upgrade.md")" \
  "$(LC_ALL=C sed -n '/^id: upgrade-07$/,/^```$/s/^verify: //p' "$GEN/upgrade.md")"
UP="$WORK/relst" mk_project "$WORK/st26" 0.19.0
P="$WORK/st26"; WT="$WORK/st26-upgrade"; TGT=0.20.0; STEP_LOG=""
fx g -C "$(np "$P")" checkout -q -b stamped
printf 'app changed by the same commit\n' > "$P/app.txt"; stamp "$P"; fx g -C "$(np "$P")" checkout -q main
m "$P" plan --source "$RELST_SRC" --scope repo
fx g -C "$(np "$P")" worktree add -q --no-track -b sumela/upgrade-0.20.0 "$(np "$WT")" stamped >/dev/null
m "$P" set prefix=sumela/ base=stamped "worktree=$WT"; SETOUT="$OUT"
m "$P" record upgrade-01 done; rc_is "(undo) (setup) upgrade-01 records" 0
same "(undo) (setup) the printed undo lines run" "" "$(undo_lines "$SETOUT")"
lacks "(undo) the undo commit's subject does not say upgrade to v0.20.0" "$(git -C "$(np "$WT")" log -1 --format=%s)" "upgrade to v0.20.0"
step_through "$P" upgrade-02 upgrade-03 upgrade-04 upgrade-05 upgrade-06 0.20.0-01
same "(undo) (setup) upgrade-02 to upgrade-06 went through, left uncommitted" "" "$STEP_LOG"
m "$P" verify upgrade-07; rc_is "(undo) upgrade-07 does not verify on the undo commit (exit 3)" 3
m "$P" record upgrade-07 done; rc_is "(undo) ...nor records (exit 3)" 3
UP="$WORK/relst" mk_project "$WORK/st27" 0.19.0
P="$WORK/st27"; WT="$WORK/st27-upgrade"; TGT=0.20.0; STEP_LOG=""
m "$P" plan --source "$RELST_SRC" --scope repo
step_through "$P" upgrade-01 upgrade-02 upgrade-03
same "(mid) (setup) upgrade-01 to upgrade-03 went through" "" "$STEP_LOG"
(fx cd "$WT" && fx g add -A && fx g reset -q -- .sumela/migrations-applied && fx g commit -qm "work in progress") >/dev/null
m "$P" run upgrade-04
ROUT="$OUT"
has "(mid) the ledgers commit made mid-procedure has a subject without upgrade to v0.20.0" "$ROUT" "commit -m \"chore(sumela): ledgers of the upgrade steps so far (v0.20.0)\""
lacks "(mid) ...and no rule to keep that phrase" "$ROUT" "keep upgrade to v0.20.0 in the subject"
same "(mid) the printed lines run (git add, commit)" "" "$(undo_lines "$ROUT")"
step_through "$P" upgrade-04 upgrade-05 upgrade-06 0.20.0-01
same "(mid) (setup) upgrade-04 to upgrade-06 went through, left uncommitted" "" "$STEP_LOG"
m "$P" verify upgrade-07; rc_is "(mid) upgrade-07 does not verify on the ledgers commit (exit 3)" 3
m "$P" record upgrade-07 done; rc_is "(mid) ...nor records (exit 3)" 3

echo "== t_stamp_rebased_under_the_upgrade_commit"
# upgrade-07's commit, with its ledgers, is pushed; then a teammate's older updater's stamp on
# origin/main overwrites the project's fork of a SumelaOS script and changes app.txt. The worktree
# takes origin/main by git pull --rebase (as after the host's "Update with rebase"): the stamp sits
# under the replayed upgrade commit, which carries the ledgers. (rb) The branch's reflog shows the
# branch before the rebase, at the target: the note names the stamp and prints the checkout of the
# upgrade's copies from that commit (VERSION, the ledgers and app.txt stay); upgrade-07 waits for it,
# then verifies and records. (rbnolog) Without a reflog (core.logAllRefUpdates=false) the runner
# cannot tell the upgrade's copies: it names the files for the user to decide, and nothing waits.
for v in rb rbnolog; do
  UP="$WORK/relsl" mk_project "$WORK/st30-$v" 0.19.0
  P="$WORK/st30-$v"; WT="$WORK/st30-$v-upgrade"; MATE="$WORK/st30-$v-mate"; TGT=0.20.0; STEP_LOG=""
  fx mkdir -p "$P/scripts"; printf 'fork update\n' > "$P/scripts/update.sh"
  fx g -C "$(np "$P")" add -A; fx g -C "$(np "$P")" commit -qm "a fork of a SumelaOS script"
  [ "$v" != rbnolog ] || fx g -C "$(np "$P")" config core.logAllRefUpdates false
  fx g init -q --bare "$(np "$WORK/st30-$v-origin.git")"
  fx g -C "$(np "$P")" remote add origin "$(np "$WORK/st30-$v-origin.git")"
  fx g -C "$(np "$P")" push -q origin main
  m "$P" plan --source "$SL_SRC" --scope repo
  ORDER=""; for id in $(pending_ids); do [ "$id" = upgrade-07 ] || ORDER="$ORDER $id"; done
  # shellcheck disable=SC2086
  step_through "$P" $ORDER
  (fx cd "$WT" && fx g add -A && fx g commit -qm "chore(sumela): upgrade to v$TGT") >/dev/null
  fx g -C "$(np "$WT")" push -q origin "HEAD:refs/heads/sumela/upgrade-$TGT"
  same "($v) (setup) the steps went through" "" "$STEP_LOG"
  PRE30="$(git -C "$(np "$WT")" rev-parse HEAD)"
  fx g clone -q "$(np "$WORK/st30-$v-origin.git")" "$(np "$MATE")"
  printf 'upstream update\n' > "$MATE/scripts/update.sh"; printf 'app changed by the same commit\n' > "$MATE/app.txt"
  stamp "$MATE" "a teammate's older SumelaOS updater: 0.20.0"
  X30="$(git -C "$(np "$MATE")" rev-parse HEAD)"
  fx g -C "$(np "$MATE")" push -q origin main
  fx g -C "$(np "$WT")" pull -q --rebase origin main
  same "($v) (setup) the rebase put the stamp's copy of the forked script under the upgrade commit" "upstream update" "$(cat "$WT/scripts/update.sh")"
  m "$P" show upgrade-07
  SOUT="$OUT"
  lacks "($v) ...never a revert (it would take VERSION and the upgrade back)" "$SOUT" "revert"
  if [ "$v" = rb ]; then
    has "(rb) show upgrade-07 names the stamp and the branch before the rebase" "$SOUT" "the upgrade branch took in commit ${X30:0:12} by a rebase or a fast-forward, made when the branch was at v0.20.0 already (its reflog shows it at ${PRE30:0:12} before)"
    has "(rb) ...and prints the checkout of the upgrade's copies from that commit" "$SOUT" "--literal-pathspecs checkout --no-overlay $PRE30 --pathspec-from-file="
    RESTORE="$(tr '\000' '\n' < "$P/.sumela/.upgrade/unstamp-restore.txt" 2>/dev/null)"
    has "(rb) ...the forked script among the files put back" "$RESTORE" "scripts/update.sh"
    lacks "(rb) ...not the project's app.txt" "$RESTORE" "app.txt"
    lacks "(rb) ...nor VERSION" "$RESTORE" ".sumela/VERSION"
    has "(rb) ...upgrade-07's commit is made, every ledger committed: then push" "$SOUT" "Then push it as upgrade-07 says, and verify upgrade-07 again."
    m "$P" verify upgrade-07; rc_is "(rb) verify upgrade-07 waits for it (exit 1)" 1
    m "$P" record upgrade-07 done; rc_is "(rb) ...and so does its record (exit 1)" 1
    same "(rb) the printed lines run (checkout, commit)" "" "$(undo_lines "$SOUT")"
    same "(rb) ...the fork is back" "fork update" "$(cat "$WT/scripts/update.sh")"
    same "(rb) ...VERSION stays at the target" 0.20.0 "$(tr -d '\r\n' < "$WT/.sumela/VERSION")"
    same "(rb) ...and app.txt keeps that commit's change" "app changed by the same commit" "$(cat "$WT/app.txt")"
    m "$P" verify upgrade-07; rc_is "(rb) ...then upgrade-07 verifies" 0
    m "$P" record upgrade-07 done; rc_is "(rb) ...and records" 0
  else
    has "(rbnolog) without a reflog, show upgrade-07 names the stamp as a note" "$SOUT" "note: the upgrade branch took in commit ${X30:0:12} by a rebase or a fast-forward, and its reflog does not show the branch before that"
    has "(rbnolog) ...and the files only the user can decide" "$SOUT" "The runner cannot tell which of scripts/update.sh held a fork the upgrade kept"
    lacks "(rbnolog) ...with no checkout of its own" "$SOUT" "checkout --no-overlay"
    m "$P" verify upgrade-07; rc_is "(rbnolog) ...and nothing waits: upgrade-07 verifies (exit 0)" 0
    m "$P" plan --scope repo
    has "(rbnolog) plan notes it" "$OUT" "  note:  the upgrade branch took in commit ${X30:0:12}"
  fi
done

echo "== t_stamp_after_upgrade07_recorded_holds_back_the_merge"
# upgrade-07's commit is made, pushed and recorded: plan says to merge the upgrade pull request.
# Then a teammate's older updater's stamp on origin/main, which overwrote the project's fork of a
# SumelaOS script, reaches the upgrade branch: (mg) the host's "Update branch" merges main into the
# pull request's branch and the worktree pulls it; (rb) the worktree takes origin/main by git pull
# --rebase. plan's note prints the put-back, which upgrade-07's verify waits for, so plan's last line
# says to settle that note first, never to merge (the merge would carry the overwritten fork, and the
# merged upgrade retires the state the put-back needs). Once the put-back is committed, plan says to
# merge again. (rbnolog) Without a reflog the note only names the files for the user to decide:
# nothing waits, and plan's last line still says to merge.
for v in mg rb rbnolog; do
  UP="$WORK/relsl" mk_project "$WORK/st40-$v" 0.19.0
  P="$WORK/st40-$v"; WT="$WORK/st40-$v-upgrade"; MATE="$WORK/st40-$v-mate"; TGT=0.20.0; STEP_LOG=""
  fx mkdir -p "$P/scripts"; printf 'fork update\n' > "$P/scripts/update.sh"
  fx g -C "$(np "$P")" add -A; fx g -C "$(np "$P")" commit -qm "a fork of a SumelaOS script"
  [ "$v" != rbnolog ] || fx g -C "$(np "$P")" config core.logAllRefUpdates false
  fx g init -q --bare "$(np "$WORK/st40-$v-origin.git")"
  fx g -C "$(np "$P")" remote add origin "$(np "$WORK/st40-$v-origin.git")"
  fx g -C "$(np "$P")" push -q origin main
  m "$P" plan --source "$SL_SRC" --scope repo
  # shellcheck disable=SC2046
  step_through "$P" $(pending_ids)
  same "($v) (setup) the steps went through, upgrade-07 recorded" "" "$STEP_LOG"
  fx g -C "$(np "$WT")" push -q origin "HEAD:refs/heads/sumela/upgrade-$TGT"
  m "$P" plan --scope repo
  has "($v) (setup) plan says to merge the upgrade pull request" "$OUT" "  every repo step is recorded: merge the upgrade pull request"
  fx g clone -q "$(np "$WORK/st40-$v-origin.git")" "$(np "$MATE")"
  printf 'upstream update\n' > "$MATE/scripts/update.sh"
  stamp "$MATE" "a teammate's older SumelaOS updater: 0.20.0"
  X40="$(git -C "$(np "$MATE")" rev-parse HEAD)"
  fx g -C "$(np "$MATE")" push -q origin main
  if [ "$v" = mg ]; then
    fx g clone -q "$(np "$WORK/st40-$v-origin.git")" "$(np "$WORK/st40-$v-host")"
    fx g -C "$(np "$WORK/st40-$v-host")" checkout -q "sumela/upgrade-$TGT"
    fx g -C "$(np "$WORK/st40-$v-host")" merge -q --no-ff --no-edit origin/main
    fx g -C "$(np "$WORK/st40-$v-host")" push -q origin "sumela/upgrade-$TGT"
    fx g -C "$(np "$WT")" pull -q --ff-only origin "sumela/upgrade-$TGT"
  else
    fx g -C "$(np "$WT")" pull -q --rebase origin main
  fi
  same "($v) (setup) the branch took the stamp's copy of the forked script" "upstream update" "$(cat "$WT/scripts/update.sh")"
  m "$P" plan --scope repo
  POUT="$OUT"
  has "($v) a stamp taken in after upgrade-07 was recorded: plan notes it" "$POUT" "  note:  the upgrade branch took in commit ${X40:0:12}"
  if [ "$v" = rbnolog ]; then
    has "(rbnolog) ...naming the files only the user can decide" "$POUT" "The runner cannot tell which of scripts/update.sh held a fork the upgrade kept"
    m "$P" verify upgrade-07; rc_is "(rbnolog) ...nothing waits: upgrade-07 verifies (exit 0)" 0
    has "(rbnolog) ...so plan still says to merge the upgrade pull request" "$POUT" "  every repo step is recorded: merge the upgrade pull request"
    lacks "(rbnolog) ...and holds nothing back" "$POUT" "not ready to merge"
  else
    has "($v) ...and prints the put-back" "$POUT" "--literal-pathspecs checkout --no-overlay "
    m "$P" verify upgrade-07; rc_is "($v) ...which upgrade-07's verify waits for (exit 1)" 1
    has "($v) ...so plan's last line says to settle the note first" "$POUT" "  not ready to merge: settle the note above first, then run plan again"
    lacks "($v) ...never to merge the upgrade pull request" "$POUT" "merge the upgrade pull request"
    same "($v) the printed lines run (checkout, commit)" "" "$(undo_lines "$POUT")"
    same "($v) ...the fork is back" "fork update" "$(cat "$WT/scripts/update.sh")"
    m "$P" verify upgrade-07; rc_is "($v) ...then upgrade-07 verifies" 0
    m "$P" plan --scope repo
    has "($v) ...and plan says to merge the upgrade pull request again" "$OUT" "  every repo step is recorded: merge the upgrade pull request"
    lacks "($v) ...with nothing held back" "$OUT" "not ready to merge"
  fi
done

echo "== t_stamp_put_back_keeps_the_base_edits"
# A stamp merged into the upgrade branch after the upgrade's own commit; before the stamp, the base
# had changed a file the stamp then overwrote. (edit) A teammate extended the project's fork of a
# SumelaOS script, which the upgrade had kept as it was: the put-back takes the copy from before the
# stamp, the teammate's line included, never the branch's older fork. (mirror) A teammate added
# project text outside an IDE mirror's marked block, and the stamp rewrote only the block (and the
# forked prompt), before upgrade-05 re-synced the mirrors: the prompt comes back from the merge's
# first parent, the mirror from before the stamp, the teammate's text included. (both) The upgrade
# had changed that fork too, and the merge's conflict was settled with the stamp's side: no line
# puts it back, the note shows both copies for the user to combine, and nothing waits.
MB31='<!-- SUMELA-MIRROR:BEGIN -->'; ME31='<!-- SUMELA-MIRROR:END -->'
mirror_doc31() { printf '%s\n%s\n%s\n%s\nwrapper bottom\n' "$1" "$MB31" "$2" "$ME31"; }
for v in edit mirror both; do
  UP="$WORK/relsl" mk_project "$WORK/st31-$v" 0.19.0
  P="$WORK/st31-$v"; WT="$WORK/st31-$v-upgrade"; MATE="$WORK/st31-$v-mate"; TGT=0.20.0; STEP_LOG=""
  if [ "$v" = mirror ]; then
    printf 'fork prompt\n' > "$P/.sumela/sumela-prompt.md"
    printf '# IDE mirrors\n./MIRROR.md   # the IDE entry point\n' > "$P/.sumela/mirrors.conf"
    mirror_doc31 "wrapper top" "fork prompt" > "$P/MIRROR.md"
  else
    fx mkdir -p "$P/scripts"; printf 'fork update\n' > "$P/scripts/update.sh"
  fi
  fx g -C "$(np "$P")" add -A; fx g -C "$(np "$P")" commit -qm "the project's forks"
  fx g init -q --bare "$(np "$WORK/st31-$v-origin.git")"
  fx g -C "$(np "$P")" remote add origin "$(np "$WORK/st31-$v-origin.git")"
  fx g -C "$(np "$P")" push -q origin main
  m "$P" plan --source "$SL_SRC" --scope repo
  if [ "$v" = mirror ]; then
    step_through "$P" upgrade-01 upgrade-02 upgrade-03
    (fx cd "$WT" && fx g add -A && fx g reset -q -- .sumela/migrations-applied && fx g commit -qm "work in progress") >/dev/null
  else
    ORDER=""; for id in $(pending_ids); do [ "$id" = upgrade-07 ] || ORDER="$ORDER $id"; done
    # shellcheck disable=SC2086
    step_through "$P" $ORDER
    [ "$v" != both ] || printf 'fork update\nmerged by the upgrade\n' > "$WT/scripts/update.sh"
    (fx cd "$WT" && fx g add -A && fx g commit -qm "chore(sumela): upgrade to v$TGT") >/dev/null
  fi
  same "($v) (setup) the steps went through" "" "$STEP_LOG"
  fx g clone -q "$(np "$WORK/st31-$v-origin.git")" "$(np "$MATE")"
  if [ "$v" = mirror ]; then
    mirror_doc31 "wrapper top + project instructions a teammate added" "fork prompt" > "$MATE/MIRROR.md"
    fx g -C "$(np "$MATE")" commit -qam "docs: our IDE instructions"
    printf 'upstream prompt\n' > "$MATE/.sumela/sumela-prompt.md"
    mirror_doc31 "wrapper top + project instructions a teammate added" "upstream prompt" > "$MATE/MIRROR.md"
  else
    printf 'a line a teammate added\nfork update\n' > "$MATE/scripts/update.sh"
    fx g -C "$(np "$MATE")" commit -qam "extend our fork of update.sh"
    printf 'upstream update\n' > "$MATE/scripts/update.sh"
  fi
  printf 'app changed by the same commit\n' > "$MATE/app.txt"
  stamp "$MATE" "a teammate's older SumelaOS updater: 0.20.0"
  X31="$(git -C "$(np "$MATE")" rev-parse HEAD)"; XP31="$(git -C "$(np "$MATE")" rev-parse HEAD^1)"
  fx g -C "$(np "$MATE")" push -q origin main
  fx g -C "$(np "$WT")" fetch -q origin
  if [ "$v" = both ]; then
    g -C "$(np "$WT")" merge -q --no-ff --no-edit origin/main > /dev/null 2>&1
    fx g -C "$(np "$WT")" checkout -q --theirs -- scripts/update.sh
    fx g -C "$(np "$WT")" add -- scripts/update.sh
    fx g -C "$(np "$WT")" commit -q --no-edit
  else
    fx g -C "$(np "$WT")" merge -q --no-ff --no-edit origin/main
  fi
  M31="$(git -C "$(np "$WT")" rev-parse HEAD)"; M31P="$(git -C "$(np "$WT")" rev-parse HEAD^1)"
  NEXT=upgrade-07; [ "$v" != mirror ] || NEXT=upgrade-04
  m "$P" show "$NEXT"
  SOUT="$OUT"
  lacks "($v) ...never a revert" "$SOUT" "revert"
  case "$v" in
    edit)
      has "(edit) show upgrade-07 names the stamp and the merge" "$SOUT" "the upgrade branch took in commit ${X31:0:12} with merge ${M31:0:12}"
      has "(edit) ...and puts back the copy from before the stamp, which holds the base's edit" "$SOUT" "--literal-pathspecs checkout --no-overlay $XP31 --pathspec-from-file="
      lacks "(edit) ...never the branch's older fork from the merge's first parent" "$SOUT" "checkout --no-overlay $M31P"
      has "(edit) ...the forked script among those files" "$(tr '\000' '\n' < "$P/.sumela/.upgrade/unstamp-restore-parent.txt" 2>/dev/null)" "scripts/update.sh"
      same "(edit) the printed lines run (checkout, commit)" "" "$(undo_lines "$SOUT")"
      same "(edit) ...the fork is back with the teammate's line" "a line a teammate added|fork update|" "$(tr '\n' '|' < "$WT/scripts/update.sh")"
      same "(edit) ...app.txt keeps that commit's change" "app changed by the same commit" "$(cat "$WT/app.txt")"
      m "$P" verify upgrade-07; rc_is "(edit) ...then upgrade-07 verifies" 0 ;;
    mirror)
      has "(mirror) show upgrade-04 names the stamp and the merge" "$SOUT" "the upgrade branch took in commit ${X31:0:12} with merge ${M31:0:12}"
      has "(mirror) ...puts the forked prompt back from the merge's first parent" "$(tr '\000' '\n' < "$P/.sumela/.upgrade/unstamp-restore.txt" 2>/dev/null)" ".sumela/sumela-prompt.md"
      has "(mirror) ...and the mirror from before the stamp" "$(tr '\000' '\n' < "$P/.sumela/.upgrade/unstamp-restore-parent.txt" 2>/dev/null)" "MIRROR.md"
      same "(mirror) the printed lines run (two checkouts, commit)" "" "$(undo_lines "$SOUT")"
      same "(mirror) ...the teammate's text outside the block stays" "wrapper top + project instructions a teammate added" "$(sed -n 1p "$WT/MIRROR.md")"
      same "(mirror) ...the prompt is the fork again" "fork prompt" "$(cat "$WT/.sumela/sumela-prompt.md")"
      same "(mirror) ...VERSION stays at the target" 0.20.0 "$(tr -d '\r\n' < "$WT/.sumela/VERSION")" ;;
    both)
      has "(both) show upgrade-07 names the stamp as a note" "$SOUT" "note: the upgrade branch took in commit ${X31:0:12} with merge ${M31:0:12}"
      has "(both) ...and the file both sides changed, for the user to combine" "$SOUT" "Both the upgrade and the base changed scripts/update.sh before that commit, so no line puts them back"
      lacks "(both) ...with no checkout" "$SOUT" "checkout --no-overlay"
      m "$P" verify upgrade-07; rc_is "(both) ...and nothing waits: upgrade-07 verifies (exit 0)" 0 ;;
  esac
done

echo "== t_rebased_own_commit_is_not_a_stamp"
# The upgrade's own commit U (its write to line 1 of the forked scripts/update.sh, and VERSION) was
# made without the ledgers, which the runner's note then had committed; both pushed. A teammate
# changes line 5 of that file on main; the host's "Update with rebase" replays both onto main. The
# worktree then pulls: (mg) by a merge, (rb) by a rebase. The replayed commit raised VERSION without
# a ledger, but its copy is the upgrade's own change rebased: no note, nothing waits, both lines stay.
for v in mg rb; do
  UP="$WORK/relsl" mk_project "$WORK/st32-$v" 0.19.0
  P="$WORK/st32-$v"; WT="$WORK/st32-$v-upgrade"; MATE="$WORK/st32-$v-mate"; HOST="$WORK/st32-$v-host"; TGT=0.20.0; STEP_LOG=""
  fx mkdir -p "$P/scripts"; printf 'l1\nl2\nl3\nl4\nl5\n' > "$P/scripts/update.sh"
  fx g -C "$(np "$P")" add -A; fx g -C "$(np "$P")" commit -qm "a fork of a SumelaOS script"
  fx g init -q --bare "$(np "$WORK/st32-$v-origin.git")"
  fx g -C "$(np "$P")" remote add origin "$(np "$WORK/st32-$v-origin.git")"
  fx g -C "$(np "$P")" push -q origin main
  m "$P" plan --source "$SL_SRC" --scope repo
  ORDER=""; for id in $(pending_ids); do [ "$id" = upgrade-07 ] || ORDER="$ORDER $id"; done
  # shellcheck disable=SC2086
  step_through "$P" $ORDER
  printf 'l1 merged by the upgrade\nl2\nl3\nl4\nl5\n' > "$WT/scripts/update.sh"
  (fx cd "$WT" && fx g add -A && fx g reset -q -- .sumela/migrations-applied && fx g commit -qm "chore(sumela): upgrade to v$TGT") >/dev/null
  m "$P" show upgrade-07
  same "($v) (setup) the runner's ledgers commit lines run" "" "$(undo_lines "$OUT")"
  fx g -C "$(np "$WT")" push -q origin "HEAD:refs/heads/sumela/upgrade-$TGT"
  same "($v) (setup) the steps went through" "" "$STEP_LOG"
  fx g clone -q "$(np "$WORK/st32-$v-origin.git")" "$(np "$MATE")"
  printf 'l1\nl2\nl3\nl4\nl5 changed by the teammate\n' > "$MATE/scripts/update.sh"
  fx g -C "$(np "$MATE")" commit -qam "tune our update.sh"; fx g -C "$(np "$MATE")" push -q origin main
  fx g clone -q "$(np "$WORK/st32-$v-origin.git")" "$(np "$HOST")"; fx g -C "$(np "$HOST")" checkout -q "sumela/upgrade-$TGT"
  fx g -C "$(np "$HOST")" rebase -q origin/main; fx g -C "$(np "$HOST")" push -q -f origin "sumela/upgrade-$TGT"
  if [ "$v" = mg ]; then fx g -C "$(np "$WT")" pull -q --no-rebase --no-edit origin "sumela/upgrade-$TGT"
  else fx g -C "$(np "$WT")" pull -q --rebase origin "sumela/upgrade-$TGT"; fi
  same "($v) (setup) the pull keeps both changes" "l1 merged by the upgrade|l2|l3|l4|l5 changed by the teammate|" "$(tr '\n' '|' < "$WT/scripts/update.sh")"
  m "$P" show upgrade-07
  lacks "($v) the upgrade's own commit, replayed by the host: no note names it" "$OUT" "took in commit"
  lacks "($v) ...nothing to put back" "$OUT" "checkout --no-overlay"
  m "$P" verify upgrade-07; rc_is "($v) ...and upgrade-07 verifies" 0
done

echo "== t_upgrade07_after_a_commit_that_took_the_ledgers"
# upgrade-07's verify reads the subjects of the first-parent commits from the one that last carried
# upgrade-06's ledger to HEAD. (pc) A progress commit (git add -A) takes every change and ledger after upgrade-06
# is recorded: upgrade-07's commit has nothing left, so it is made with --allow-empty, and then
# upgrade-07 verifies and records. (sofar) The worktree's commit without its ledgers comes after
# upgrade-06 while a version step is pending: the note's ledgers commit ("so far", no push) carries
# upgrade-06's ledger; upgrade-07's commit after the version step then verifies and records.
has "the shipped upgrade-07 says how to commit when nothing is left" "$(LC_ALL=C sed -n '/^id: upgrade-07$/,/^```$/p' "$REPO_ROOT/scripts/sumela-migrations/upgrade.md")" "make it with \`--allow-empty\`"
has "...and to bring a newer base in only by a merge" "$(LC_ALL=C sed -n '/^id: upgrade-07$/,/^```$/p' "$REPO_ROOT/scripts/sumela-migrations/upgrade.md")" "Bring a newer base into this branch only by a merge"
for v in pc sofar; do
  UP="$WORK/relst" mk_project "$WORK/st33-$v" 0.19.0
  P="$WORK/st33-$v"; WT="$WORK/st33-$v-upgrade"; TGT=0.20.0; STEP_LOG=""
  m "$P" plan --source "$RELST_SRC" --scope repo
  if [ "$v" = pc ]; then
    ORDER=""; for id in $(pending_ids); do [ "$id" = upgrade-07 ] || ORDER="$ORDER $id"; done
    # shellcheck disable=SC2086
    step_through "$P" $ORDER
    same "(pc) (setup) every step before upgrade-07 went through" "" "$STEP_LOG"
    (fx cd "$WT" && fx g add -A && fx g commit -qm "wip: steps 01-06 done") >/dev/null
    m "$P" verify upgrade-07; rc_is "(pc) the progress commit does not verify upgrade-07 (exit 3)" 3
    git -C "$(np "$WT")" commit -qm "chore(sumela): upgrade to v$TGT" > /dev/null 2>&1
    same "(pc) (setup) upgrade-07's commit finds nothing to commit" 1 "$?"
    fx g -C "$(np "$WT")" commit -q --allow-empty -m "chore(sumela): upgrade to v$TGT"
  else
    step_through "$P" upgrade-01 upgrade-02 upgrade-03 upgrade-04 upgrade-05 upgrade-06
    same "(sofar) (setup) upgrade-01 to upgrade-06 went through" "" "$STEP_LOG"
    (fx cd "$WT" && fx g add -A && fx g reset -q -- .sumela/migrations-applied && fx g commit -qm "work in progress") >/dev/null
    m "$P" show 0.20.0-01
    has "(sofar) a version step pending: the ledgers commit is not the upgrade's" "$OUT" "commit -m \"chore(sumela): ledgers of the upgrade steps so far (v0.20.0)\""
    same "(sofar) the printed lines run (git add, commit)" "" "$(undo_lines "$OUT")"
    has "(sofar) (setup) that commit carries upgrade-06's ledger" "$(git -C "$(np "$WT")" show --name-only --format= HEAD)" "upgrade-06@0.20.0"
    step_through "$P" 0.20.0-01
    same "(sofar) (setup) the version step went through" "" "$STEP_LOG"
    (fx cd "$WT" && fx g add -A && fx g commit -qm "chore(sumela): upgrade to v$TGT") >/dev/null
  fi
  m "$P" verify upgrade-07; rc_is "($v) upgrade-07's commit after it verifies upgrade-07" 0
  m "$P" record upgrade-07 done; rc_is "($v) ...and records" 0
done

echo "== t_rebased_before_upgrade03_recorded_names_both_readings"
# The worktree commits between upgrade-03's run and its record (its ledgers left out), then rebases
# onto origin/main (an unrelated teammate commit): the rewritten commit reads as one brought in. With
# upgrade-03 not recorded, the other reading is recording it: record upgrade-03 done goes through
# (its verify sees the apply that ran); the ledgers commit is then the only reading, and once it is
# made the replayed commit is the upgrade's own change: upgrade-04 runs.
UP="$WORK/relst" mk_project "$WORK/st34" 0.19.0
P="$WORK/st34"; WT="$WORK/st34-upgrade"; MATE="$WORK/st34-mate"; TGT=0.20.0; STEP_LOG=""
fx g init -q --bare "$(np "$WORK/st34-origin.git")"
fx g -C "$(np "$P")" remote add origin "$(np "$WORK/st34-origin.git")"
fx g -C "$(np "$P")" push -q origin main
m "$P" plan --source "$RELST_SRC" --scope repo
step_through "$P" upgrade-01 upgrade-02
same "(setup) upgrade-01 and upgrade-02 went through" "" "$STEP_LOG"
m "$P" run upgrade-03; rc_is "(setup) upgrade-03 runs" 0
(fx cd "$WT" && fx g add -A && fx g reset -q -- .sumela/migrations-applied && fx g commit -qm "work in progress") >/dev/null
fx g clone -q "$(np "$WORK/st34-origin.git")" "$(np "$MATE")"
printf 'x\n' > "$MATE/other.txt"; fx g -C "$(np "$MATE")" add other.txt; fx g -C "$(np "$MATE")" commit -qm other
fx g -C "$(np "$MATE")" push -q origin main
fx g -C "$(np "$WT")" fetch -q origin; fx g -C "$(np "$WT")" rebase -q origin/main
m "$P" show upgrade-03
has "the rebased commit, upgrade-03 not recorded: the other reading records upgrade-03" "$OUT" "if the upgrade worktree made it after upgrade-03 (the apply) ran (a rebase of the upgrade branch rewrote it), never undo it: record upgrade-03 done"
m "$P" record upgrade-03 done; rc_is "...record upgrade-03 done goes through the gate: the apply ran (exit 0)" 0
m "$P" show upgrade-04
has "...then the reflog shows the branch at the target before the rebase: the ledgers commit" "$OUT" "Undo nothing: a revert would take the upgrade back"
lacks "...and no revert" "$OUT" "--no-commit -X no-renames"
(fx cd "$WT" && fx g add -- .sumela/migrations-applied/ && fx g commit -qm "chore(sumela): ledgers of the upgrade steps so far (v$TGT)") >/dev/null
m "$P" show upgrade-04
lacks "...once it is made, nothing waits" "$OUT" "waiting for:"
m "$P" run upgrade-04; rc_is "...and upgrade-04 runs" 0

echo "== t_put_back_before_the_ledgers_commit"
# Every step before upgrade-07 is recorded and the worktree commits without its ledgers; then a
# teammate's older updater's stamp, which overwrote the project's fork, is merged in. The put-back
# comes first and sends the agent on to the step that waited, never to the push (the ledgers are not
# committed); the ledgers commit then has the push line, and upgrade-07 verifies.
UP="$WORK/relsl" mk_project "$WORK/st35" 0.19.0
P="$WORK/st35"; WT="$WORK/st35-upgrade"; MATE="$WORK/st35-mate"; TGT=0.20.0; STEP_LOG=""
fx mkdir -p "$P/scripts"; printf 'fork update\n' > "$P/scripts/update.sh"
fx g -C "$(np "$P")" add -A; fx g -C "$(np "$P")" commit -qm "a fork of a SumelaOS script"
fx g init -q --bare "$(np "$WORK/st35-origin.git")"
fx g -C "$(np "$P")" remote add origin "$(np "$WORK/st35-origin.git")"
fx g -C "$(np "$P")" push -q origin main
m "$P" plan --source "$SL_SRC" --scope repo
ORDER=""; for id in $(pending_ids); do [ "$id" = upgrade-07 ] || ORDER="$ORDER $id"; done
# shellcheck disable=SC2086
step_through "$P" $ORDER
same "(setup) every step before upgrade-07 went through" "" "$STEP_LOG"
(fx cd "$WT" && fx g add -A && fx g reset -q -- .sumela/migrations-applied && fx g commit -qm "chore(sumela): upgrade to v$TGT") >/dev/null
fx g clone -q "$(np "$WORK/st35-origin.git")" "$(np "$MATE")"
printf 'upstream update\n' > "$MATE/scripts/update.sh"; stamp "$MATE" "a teammate's older SumelaOS updater: 0.20.0"
fx g -C "$(np "$MATE")" push -q origin main
fx g -C "$(np "$WT")" fetch -q origin; fx g -C "$(np "$WT")" merge -q --no-ff --no-edit origin/main
m "$P" show upgrade-07
SOUT="$OUT"
has "the put-back while the ledgers are uncommitted" "$SOUT" "Put back the upgrade's copies"
lacks "...never sends the agent to push" "$SOUT" "push it as upgrade-07 says"
has "...but on to the step that waited" "$SOUT" "Then run the step that waited for it again, and go on with the steps."
same "the printed lines run (checkout, commit)" "" "$(undo_lines "$SOUT")"
same "...the fork is back" "fork update" "$(cat "$WT/scripts/update.sh")"
m "$P" show upgrade-07
has "...then the ledgers commit, which is the upgrade's" "$OUT" "commit -m \"chore(sumela): ledgers of the upgrade to v0.20.0\""
has "...with the push line" "$OUT" "Then push it as upgrade-07 says, and verify upgrade-07 again."
same "the printed lines run (git add, commit)" "" "$(undo_lines "$OUT")"
m "$P" verify upgrade-07; rc_is "...then upgrade-07 verifies" 0

echo "== t_own_commit_back_through_a_merge_is_not_a_stamp"
# The worktree's own VERSION commit without its ledgers is pushed, then amended, then the pushed copy
# comes back with git pull (a merge): both copies are the worktree's own (its reflog shows each made
# there). Never a put-back or an undo: the ledgers commit.
UP="$WORK/relsl" mk_project "$WORK/st36" 0.19.0
P="$WORK/st36"; WT="$WORK/st36-upgrade"; TGT=0.20.0; STEP_LOG=""
fx g init -q --bare "$(np "$WORK/st36-origin.git")"
fx g -C "$(np "$P")" remote add origin "$(np "$WORK/st36-origin.git")"
fx g -C "$(np "$P")" push -q origin main
m "$P" plan --source "$SL_SRC" --scope repo
ORDER=""; for id in $(pending_ids); do [ "$id" = upgrade-07 ] || ORDER="$ORDER $id"; done
# shellcheck disable=SC2086
step_through "$P" $ORDER
same "(setup) every step before upgrade-07 went through" "" "$STEP_LOG"
(fx cd "$WT" && fx g add -A && fx g reset -q -- .sumela/migrations-applied && fx g commit -qm "chore(sumela): upgrade to v$TGT") >/dev/null
fx g -C "$(np "$WT")" push -q origin "HEAD:refs/heads/sumela/upgrade-$TGT"
fx g -C "$(np "$WT")" commit -q --amend -m "chore(sumela): upgrade to v$TGT (reworded)"
fx g -C "$(np "$WT")" pull -q --no-rebase --no-edit origin "sumela/upgrade-$TGT"
same "(setup) the pull merged the pushed copy" "2" "$(git -C "$(np "$WT")" rev-list --parents -n 1 HEAD | wc -w | tr -d ' ' | LC_ALL=C awk '{ print $1 - 1 }')"
m "$P" show upgrade-07
lacks "the worktree's own commit, back through a merge: no put-back" "$OUT" "Put back"
lacks "...and no undo" "$OUT" "revert"
has "...the ledgers commit instead" "$OUT" "so it is this procedure's own. Never undo it."
same "the printed lines run (git add, commit)" "" "$(undo_lines "$OUT")"
m "$P" verify upgrade-07; rc_is "...then upgrade-07 verifies" 0

echo "== t_stamp_committed_on_the_branch_without_a_reflog_gets_the_undo"
# As t_stamp_committed_on_the_branch_before_the_apply_gets_the_undo, with no branch reflog
# (core.logAllRefUpdates=false): a squash merge (sq) or a cherry-pick -n (cpn) of a teammate's older
# updater's stamp, before upgrade-03 is recorded. Only the refs are left, and no other ref holds that
# commit; upgrade-03 not recorded, it still gets the undo with the early reading, never "Never undo it".
for v in sq cpn; do
  UP="$WORK/relst" mk_project "$WORK/st37-$v" 0.19.0
  P="$WORK/st37-$v"; WT="$WORK/st37-$v-upgrade"; MATE="$WORK/st37-$v-mate"; TGT=0.20.0; STEP_LOG=""
  fx g -C "$(np "$P")" config core.logAllRefUpdates false
  fx g init -q --bare "$(np "$WORK/st37-$v-origin.git")"
  fx g -C "$(np "$P")" remote add origin "$(np "$WORK/st37-$v-origin.git")"
  fx g -C "$(np "$P")" push -q origin main
  m "$P" plan --source "$RELST_SRC" --scope repo
  step_through "$P" upgrade-01 upgrade-02
  same "($v) (setup) upgrade-01 and upgrade-02 went through" "" "$STEP_LOG"
  fx g clone -q "$(np "$WORK/st37-$v-origin.git")" "$(np "$MATE")"
  printf 'overwritten by the older updater\n' > "$MATE/app.txt"
  stamp "$MATE" "a teammate's older SumelaOS updater: 0.20.0"
  X37="$(git -C "$(np "$MATE")" rev-parse HEAD)"
  fx g -C "$(np "$MATE")" push -q origin main
  fx g -C "$(np "$WT")" fetch -q origin
  case "$v" in
    sq) fx g -C "$(np "$WT")" merge -q --squash origin/main > /dev/null; fx g -C "$(np "$WT")" commit -qm "Update from main" ;;
    cpn) fx g -C "$(np "$WT")" cherry-pick -n "$X37"; fx g -C "$(np "$WT")" commit -qm "bring main's change" ;;
  esac
  same "($v) (setup) the upgrade branch has no reflog" "0" "$(git -C "$(np "$WT")" log -g --format=%gs "refs/heads/sumela/upgrade-$TGT" -- 2>/dev/null | wc -l | tr -d ' ')"
  C37="$(git -C "$(np "$WT")" rev-parse HEAD)"
  m "$P" show upgrade-03
  has "($v) no reflog, upgrade-03 not recorded: show upgrade-03 prints the undo" "$OUT" "revert --no-commit -X no-renames $C37"
  lacks "($v) ...never 'this procedure's own'" "$OUT" "Never undo it"
  has "($v) ...with the early reading" "$OUT" "before this procedure's apply (upgrade-03, the only step that raises VERSION) was recorded done"
done

echo "== t_state_without_start_keeps_none"
# A state recorded before v0.20.0-rc.2 has no start. The same worktree recorded again (at its path,
# then moved) records none either: its HEAD already holds the worktree's own commit without the
# ledgers, which must not become a commit it came with.
UP="$WORK/relst" mk_project "$WORK/st16" 0.19.0
P="$WORK/st16"; WT="$WORK/st16-upgrade"; TGT=0.20.0; STEP_LOG=""
m "$P" plan --source "$RELST_SRC" --scope repo; ORDER=""
for id in $(pending_ids); do [ "$id" = upgrade-07 ] || ORDER="$ORDER $id"; done
# shellcheck disable=SC2086
step_through "$P" $ORDER
same "(setup) every step before upgrade-07 went through" "" "$STEP_LOG"
(fx cd "$WT" && fx g add -A && fx g reset -q -- .sumela/migrations-applied && fx g commit -qm "chore(sumela): upgrade to v$TGT") >/dev/null
SF16="$P/.sumela/.upgrade/migrate.state"
LC_ALL=C grep -v '^start=' "$SF16" > "$WORK/st16.state"; fx cp "$WORK/st16.state" "$SF16"
m "$P" set "worktree=$WT"
SOUT="$OUT"
rc_is "a state without start, the same worktree recorded again: set exits 0" 0
lacks "...recording no start" "$(state_of "$P")" "start="
lacks "...and printing no undo of the worktree's own commit" "$SOUT" "revert"
m "$P" verify upgrade-07
lacks "...nor does verify upgrade-07" "$OUT" "revert"
has "...which prints the ledgers commit" "$OUT" "git add -- .sumela/migrations-applied/"
fx g -C "$(np "$P")" worktree move "$(np "$WT")" "$(np "$WORK/st16-moved")"
WT="$WORK/st16-moved"
m "$P" set "worktree=$WT"
rc_is "...then moved and recorded again: set exits 0" 0
lacks "...still recording no start" "$(state_of "$P")" "start="
lacks "...and printing no undo" "$OUT" "revert"

echo "== t_trust_origin_local_path_needs_no_env"
mk_release "$WORK/relc" 0.20.0 v0.20.0 "$GEN"; CLC="$(src_of "$WORK/relc")" || exit 1
UP="https://example.invalid/x.git" mk_project "$WORK/c1" 0.19.0
mu "$WORK/c1" plan --source "$CLC" --scope repo --trust-origin "$(np "$WORK/relc")"
rc_is "--trust-origin <the local path the clone's origin records>, no GIT_ALLOW_PROTOCOL: plan exits 0" 0
has "...and the state records that path" "$(state_of "$WORK/c1")" "url=$(np "$WORK/relc")"
same "...saying once that the user confirmed it" 1 "$(printf '%s\n' "$OUT" | LC_ALL=C grep -c 'which the user confirmed')"

echo "== t_local_upstream_asks_for_confirmation"
UP="$WORK/relc" mk_project "$WORK/c2" 0.19.0
mu "$WORK/c2" plan --source "$CLC" --scope repo
rc_is "a local upstream without --trust-origin is refused (exit 1)" 1
has "...naming it a local repository" "$OUT" "is a local repository"
has "...and the confirmation it needs" "$OUT" "pass --trust-origin"
lacks "...upstream.conf names the origin's own path: no other path is named" "$OUT" "another path on disk"
if [ ! -e "$WORK/c2/.sumela/.upgrade/migrate.state" ]; then ok "...and nothing is recorded"; else bad "...and nothing is recorded"; fi
mu "$WORK/c2" plan --source "$CLC" --scope repo --trust-origin "$(np "$WORK/relc")"
rc_is "...with --trust-origin <that path>, plan exits 0" 0
lacks "...without a warning: the confirmed path is the upstream" "$OUT" "which the user confirmed"

echo "== t_trust_origin_local_needs_the_exact_path"
fx g clone -q --bare "$(np "$WORK/relc")" "$(np "$WORK/relcx.git")"
fx g clone -q "$(np "$WORK/relcx.git")" "$(np "$WORK/clcx")"; fx g -C "$(np "$WORK/clcx")" -c advice.detachedHead=false checkout -q v0.20.0
UP="https://example.invalid/x.git" mk_project "$WORK/c3" 0.19.0
mu "$WORK/c3" plan --source "$WORK/clcx" --scope repo --trust-origin "$(np "$WORK/relcx")"
rc_is "--trust-origin without the .git the clone's origin has is refused (exit 1)" 1
has "...asking for the path exactly as the origin records it" "$OUT" "written exactly as the clone's origin records it"

echo "== t_trust_origin_asks_the_confirmed_path"
# The origin matches upstream.conf with a trailing .git folded, but /x and /x.git are two
# repositories: the tag check asks the path the user confirmed, never upstream.conf's spelling. At
# that other spelling sits a decoy whose v0.20.0 is another commit.
decoy() {  # <dir>: a release whose v0.20.0 is not relc's
  mk_release "$1" 0.20.0 - "$GEN"; printf 'decoy\n' > "$1/decoy.txt"
  fx g -C "$(np "$1")" add -A; fx g -C "$(np "$1")" commit -qm decoy; fx g -C "$(np "$1")" tag -a -m decoy v0.20.0
}
decoy "$WORK/relc.git"
UP="$WORK/relc.git" mk_project "$WORK/c7" 0.19.0
# The refusal names the path the confirmation will make the one asked (the origin's), not
# upstream.conf's: the user is shown the path the runner then trusts. (upstream.conf's spelling
# is printed as that file holds it: on Git Bash the POSIX form, which np does not give.)
mp - "$WORK/c7" plan --source "$CLC" --scope repo
rc_is "upstream.conf names <rel>.git, the origin <rel>, no --trust-origin: refused (exit 1)" 1
has "...naming the origin's path as the one to confirm, and upstream.conf's as another" "$OUT" "refused: $(np "$WORK/relc") is a local repository (.sumela/upstream.conf names $WORK/relc.git, another path on disk): the tag check asks it"
lacks "...never upstream.conf's path as the one to confirm" "$OUT" "refused: $WORK/relc.git is a local repository"
same "...and git is asked nothing" "" "$(cat "$PL/log" 2>/dev/null)"
mp - "$WORK/c7" plan --source "$CLC" --scope repo --trust-origin "$(np "$WORK/relc")"
rc_is "upstream.conf names <rel>.git, the origin and --trust-origin <rel>: plan exits 0" 0
lacks "...not refused by the decoy at <rel>.git" "$OUT" "says v0.20.0 is"
same "...git is asked the confirmed path only, over file" "ls-remote https:ssh:git:file $(np "$WORK/relc")" "$(cat "$PL/log" 2>/dev/null)"
has "...warning that the confirmed path is not upstream.conf's" "$OUT" "--trust-origin: the clone comes from $(np "$WORK/relc"), which the user confirmed (this project's upstream is $WORK/relc.git)"
fx g clone -q --bare "$(np "$WORK/relc")" "$(np "$WORK/rely.git")"; decoy "$WORK/rely"
fx g clone -q "$(np "$WORK/rely.git")" "$(np "$WORK/cly")"; fx g -C "$(np "$WORK/cly")" -c advice.detachedHead=false checkout -q v0.20.0
UP="$WORK/rely" mk_project "$WORK/c8" 0.19.0
mp - "$WORK/c8" plan --source "$WORK/cly" --scope repo --trust-origin "$(np "$WORK/rely.git")"
rc_is "upstream.conf names <rel>, the origin and --trust-origin <rel>.git: plan exits 0" 0
lacks "...not refused by the decoy at <rel>" "$OUT" "says v0.20.0 is"
same "...git is asked the confirmed path only, over file" "ls-remote https:ssh:git:file $(np "$WORK/rely.git")" "$(cat "$PL/log" 2>/dev/null)"
has "...warning that the confirmed path is not upstream.conf's" "$OUT" "--trust-origin: the clone comes from $(np "$WORK/rely.git"), which the user confirmed (this project's upstream is $WORK/rely)"
has "...and the state records it" "$(state_of "$WORK/c8")" "url=$(np "$WORK/rely.git")"
# upstream.conf names the origin's path as a file:// URL: one repository, so no other path is
# named, and the confirmed path needs no warning.
if [ "$ON_WINDOWS" = true ]; then FURL="file:///$(np "$WORK/relc")"; else FURL="file://$WORK/relc"; fi
UP="$FURL" mk_project "$WORK/c11" 0.19.0
mp - "$WORK/c11" plan --source "$CLC" --scope repo
rc_is "upstream.conf names file://<rel>, the origin <rel>, not confirmed: refused (exit 1)" 1
has "...as a local repository to confirm" "$OUT" "refused: $(np "$WORK/relc") is a local repository"
lacks "...naming no other path (file://<rel> and <rel> are one)" "$OUT" "another path on disk"
mp - "$WORK/c11" plan --source "$CLC" --scope repo --trust-origin "$(np "$WORK/relc")"
rc_is "upstream.conf names file://<rel>, the origin and the confirmed path <rel>: plan exits 0" 0
same "...without a warning: the confirmed path is the upstream's" 0 "$(printf '%s\n' "$OUT" | LC_ALL=C grep -c 'which the user confirmed')"

echo "== t_env_protocol_list_is_intersected"
UP="$WORK/relc" mk_project "$WORK/c4" 0.19.0
OUT="$(cd "$WORK/c4" && GIT_ALLOW_PROTOCOL=ext:https:ssh:git bash "$RUNNER" plan --source "$CLC" --scope repo 2>&1)"; RC=$?
rc_is "GIT_ALLOW_PROTOCOL=ext:https:ssh:git and an unconfirmed local upstream: refused (exit 1)" 1
has "...file is not allowed (ext is dropped)" "$OUT" "is a local repository"

echo "== t_reclone_from_a_confirmed_local_path"
rm -rf "$CLC"
mu "$WORK/c1" plan --scope repo
rc_is "the recorded local clone is missing: plan clones it again over git's file transport (exit 0)" 0
has "...saying so" "$OUT" "cloning $(np "$WORK/relc") at v0.20.0 again"

echo "== t_git_receives_the_narrowed_protocol_list"
# What git is handed: GIT_ALLOW_PROTOCOL within https, ssh, git and file (ext and fd never), file
# only for the confirmed local path: for its tag check, and when its clone is made again.
mk_release "$WORK/relp" 0.20.0 v0.20.0 "$GEN"; CLP="$(src_of "$WORK/relp")" || exit 1
UP="https://example.invalid/x.git" mk_project "$WORK/c9" 0.19.0
mp ext:fd:https:ssh "$WORK/c9" plan --source "$CLP" --scope repo --trust-origin "$(np "$WORK/relp")"
rc_is "GIT_ALLOW_PROTOCOL=ext:fd:https:ssh, a confirmed local path: plan exits 0" 0
same "...the tag check gets https:ssh and file, never ext or fd" "ls-remote https:ssh:file $(np "$WORK/relp")" "$(cat "$PL/log" 2>/dev/null)"
fx rm -rf "$CLP"
mp ext:fd:https:ssh "$WORK/c9" plan --scope repo
rc_is "...its clone missing, plan clones it again (exit 0)" 0
same "...with https:ssh and file, never ext or fd" "clone https:ssh:file $(np "$WORK/relp")" "$(cat "$PL/log" 2>/dev/null)"
mp ext "$WORK/c9" plan --source "$CLP" --scope repo --trust-origin "$(np "$WORK/relp")"
rc_is "GIT_ALLOW_PROTOCOL=ext alone: refused (exit 1)" 1
has "...it allows none of the four" "$OUT" "refused: GIT_ALLOW_PROTOCOL allows none of https, ssh, git, file"
same "...and git is asked nothing" "" "$(cat "$PL/log" 2>/dev/null)"
fx rm -rf "$CLP"
mp ext "$WORK/c9" plan --scope repo
rc_is "...nor is a missing clone made again (exit 1)" 1
has "...for the same reason" "$OUT" "refused: GIT_ALLOW_PROTOCOL allows none of https, ssh, git, file"
same "...and git clones nothing" "" "$(cat "$PL/log" 2>/dev/null)"
# Seen from git's own side, where no logging git can stand in (PowerShell on Windows runs no shell
# script): an ext:: upstream with ext in the environment, and git refuses that transport.
fx g clone -q -- "$(np "$WORK/relp")" "$(np "$WORK/clext")"; fx g -C "$(np "$WORK/clext")" -c advice.detachedHead=false checkout -q v0.20.0
fx g -C "$(np "$WORK/clext")" config remote.origin.url 'ext::false'
UP='ext::false' mk_project "$WORK/c10" 0.19.0
OUT="$(cd "$WORK/c10" && GIT_ALLOW_PROTOCOL=ext:https:ssh:git bash "$RUNNER" plan --source "$WORK/clext" --scope repo 2>&1)"; RC=$?
rc_is "an ext:: upstream, ext in GIT_ALLOW_PROTOCOL: refused (exit 1)" 1
has "...git refuses the transport: ext never reaches it" "$OUT" "transport 'ext' not allowed"
has "...and the runner names what it could not ask" "$OUT" "refused: cannot ask ext::false for v0.20.0"

echo "== t_candidate_needs_a_detached_head"
mk_release "$WORK/relrc" 0.20.0 v0.20.0-rc.1 "$GEN"; UP="$WORK/relrc" mk_project "$WORK/cr1" 0.19.0
fx g clone -q "$(np "$WORK/relrc")" "$(np "$WORK/crb")"
m "$WORK/cr1" plan --source "$WORK/crb" --scope repo
rc_is "an annotated candidate at the tip of the checked-out branch is refused (exit 1)" 1
has "...naming the branch" "$OUT" "is on the branch main"
has "...and the checkout on purpose" "$OUT" "checkout v0.20.0-rc.1"
if [ ! -e "$WORK/cr1/.sumela/.upgrade/migrate.state" ]; then ok "...and nothing is recorded"; else bad "...and nothing is recorded"; fi
fx g -C "$(np "$WORK/crb")" -c advice.detachedHead=false checkout -q v0.20.0-rc.1
m "$WORK/cr1" plan --source "$WORK/crb" --scope repo
rc_is "...checked out (detached) at it, it is accepted" 0

echo "== t_shallow_candidate_clone_refused"
UP="$WORK/relrc" mk_project "$WORK/cr2" 0.19.0
if [ "$ON_WINDOWS" = true ]; then RCURL="file:///$(np "$WORK/relrc")"; else RCURL="file://$WORK/relrc"; fi
fx g clone -q --depth 1 --branch v0.20.0-rc.1 "$RCURL" "$(np "$WORK/crs")"
m "$WORK/cr2" plan --source "$WORK/crs" --scope repo
rc_is "a shallow clone at a candidate is refused (exit 1)" 1
has "...asking for a full clone" "$OUT" "full clone"
if [ ! -e "$WORK/cr2/.sumela/.upgrade/migrate.state" ]; then ok "...and nothing is recorded"; else bad "...and nothing is recorded"; fi

echo "== t_superseded_candidate_refused"
mk_release "$WORK/relrc3" 0.20.0 v0.20.0-rc.1 "$GEN"; UP="$WORK/relrc3" mk_project "$WORK/cr3" 0.19.0
CR3="$(src_of "$WORK/relrc3")" || exit 1
printf 'later\n' > "$WORK/relrc3/later.txt"; fx g -C "$(np "$WORK/relrc3")" add -A; fx g -C "$(np "$WORK/relrc3")" commit -qm later
fx g -C "$(np "$WORK/relrc3")" tag -a -m final v0.20.0
m "$WORK/cr3" plan --source "$CR3" --scope repo
rc_is "the origin's v0.20.0 is a later commit: the candidate is refused (exit 1)" 1
has "...as superseded" "$OUT" "is superseded"
if [ ! -e "$WORK/cr3/.sumela/.upgrade/migrate.state" ]; then ok "...and nothing is recorded"; else bad "...and nothing is recorded"; fi
fx g -C "$(np "$WORK/relrc3")" tag -d v0.20.0 >/dev/null; fx g -C "$(np "$WORK/relrc3")" tag -a -m final v0.20.0 'v0.20.0-rc.1^{commit}'
m "$WORK/cr3" plan --source "$CR3" --scope repo
rc_is "the origin's v0.20.0 is the same commit the clone lacks a tag for: refused (exit 1)" 1
has "...saying to fetch it" "$OUT" "fetch --tags"
if [ ! -e "$WORK/cr3/.sumela/.upgrade/migrate.state" ]; then ok "...and nothing is recorded"; else bad "...and nothing is recorded"; fi

echo "== t_canary_state_not_continued"
mk_release "$WORK/relrc4" 0.20.0 v0.20.0-rc.1 "$GEN"; CR4="$(src_of "$WORK/relrc4")" || exit 1
for n in cr4 cr5; do
  UP="$WORK/relrc4" mk_project "$WORK/$n" 0.19.0
  P="$WORK/$n"; WT="$WORK/$n-upgrade"; TGT=0.20.0; STEP_LOG=""
  m "$P" plan --source "$CR4" --scope repo; ORDER="$(pending_ids)"
  # shellcheck disable=SC2086
  step_through "$P" $ORDER
  same "(setup) the canary from the candidate runs every step ($n)" "" "$STEP_LOG"
done
has "(setup) the canary's state records the candidate and its procedural step" "$(state_of "$WORK/cr4")" "procedural=upgrade-07@0.20.0:done"
fx g -C "$(np "$WORK/relrc4")" tag -a -m final v0.20.0 'v0.20.0-rc.1^{commit}'
fx g -C "$(np "$CR4")" fetch -q --tags origin
P="$WORK/cr4"; WT="$WORK/cr4-upgrade"
m "$P" plan --source "$CR4" --scope repo
rc_is "the release on the same commit: the canary's state is not continued while its worktree exists (exit 1)" 1
has "...saying a canary is discarded" "$OUT" "a canary is discarded"
m "$P" rollback upgrade-01 --confirmed-by-user
rc_is "...upgrade-01's rollback abandons it" 0
lacks "...and drops the procedural steps with the worktree" "$(state_of "$P")" "procedural="
m "$P" plan --source "$CR4" --scope repo
rc_is "...then plan --source starts from the release (exit 0)" 0
has "...with upgrade-07 pending" "$(pending_ids)" "upgrade-07"
fx g -C "$(np "$WORK/cr5")" worktree remove --force "$(np "$WORK/cr5-upgrade")"
m "$WORK/cr5" plan --source "$CR4" --scope repo
rc_is "a canary whose worktree was removed by hand: plan --source starts fresh (exit 0)" 0
has "...with upgrade-07 pending" "$(pending_ids)" "upgrade-07"

echo "== t_new_worktree_clears_procedural_steps"
UP="$WORK/relst" mk_project "$WORK/cr6" 0.19.0
P="$WORK/cr6"; WT="$WORK/cr6-upgrade"; TGT=0.20.0; STEP_LOG=""
m "$P" plan --source "$RELST_SRC" --scope repo; ORDER="$(pending_ids)"
# shellcheck disable=SC2086
step_through "$P" $ORDER
has "(setup) the procedural step is recorded" "$(state_of "$P")" "procedural=upgrade-07@0.20.0:done"
fx g -C "$(np "$P")" worktree remove --force "$(np "$WT")"; fx g -C "$(np "$P")" branch -q -D sumela/upgrade-0.20.0
fx g -C "$(np "$P")" worktree add -q --no-track -b sumela/upgrade-0.20.0 "$(np "$WORK/cr6-again")" main >/dev/null
m "$P" set "worktree=$WORK/cr6-again"
has "set worktree= naming another worktree clears the recorded procedural steps" "$OUT" "cleared"
lacks "...from the state" "$(state_of "$P")" "procedural="
m "$P" plan --source "$RELST_SRC" --scope repo
has "...so upgrade-07 is pending again" "$(pending_ids)" "upgrade-07"
# The same path again: the worktree removed by hand, made again where it was (upgrade-01's default
# path), then set worktree=<that path>: its recorded procedural steps did nothing in the new one.
UP="$WORK/relst" mk_project "$WORK/cr7" 0.19.0
P="$WORK/cr7"; WT="$WORK/cr7-upgrade"; TGT=0.20.0; STEP_LOG=""
m "$P" plan --source "$RELST_SRC" --scope repo; ORDER="$(pending_ids)"
# shellcheck disable=SC2086
step_through "$P" $ORDER
same "(setup, same path) every step went through" "" "$STEP_LOG"
has "(setup, same path) the procedural step is recorded" "$(state_of "$P")" "procedural=upgrade-07@0.20.0:done"
fx g -C "$(np "$P")" worktree remove --force "$(np "$WT")"; fx g -C "$(np "$P")" branch -q -D sumela/upgrade-0.20.0
fx g -C "$(np "$P")" worktree add -q --no-track -b sumela/upgrade-0.20.0 "$(np "$WT")" main >/dev/null
m "$P" set "worktree=$WT"
rc_is "set worktree= naming the recorded path again exits 0" 0
has "...clears the recorded procedural steps too" "$OUT" "cleared, so they run again in this one"
lacks "...from the state" "$(state_of "$P")" "procedural="
m "$P" plan --source "$RELST_SRC" --scope repo
has "...so upgrade-07 is pending again" "$(pending_ids)" "upgrade-07"
lacks "...and no longer listed as recorded" "$OUT" "recorded: upgrade-07"
lacks "...and plan does not call the repo steps done" "$OUT" "every repo step is recorded"

# --- R1-32 (v0.20.1): platform steps, upgrade-07's rollback, stamps and canaries of an earlier version ---
echo "== t_platform_windows_step"
# A `#@ platform: windows` developer step is listed, counted and run on Windows only (simulated
# elsewhere: uname says MINGW64). The #@ form is a comment to a v0.20.0 runner, which refuses an
# unknown key; `lint` holds the notes to it, while a loading runner skips a #@ key it does not know.
PF_FULL='id: 0.21.0-01
title: T
scope: developer
when: first-session
consent: confirm
run: bash scripts/x.sh
verify: bash scripts/x.sh --check
expect: exit0'
PFD="$WORK/pf-lint"; fx mkdir -p "$PFD"
pf_lint() {  # <label> <exit> <message> <line>: the step above with <line> added
  { printf '```sumela-step\n%s\n%s\n```\n' "$PF_FULL" "$4"; } > "$PFD/0.21.0.md"
  m "$REPO_ROOT" lint "$PFD/0.21.0.md"; rc_is "$1 → exit $2" "$2"; has "...saying so" "$OUT" "$3"
}
pf_lint "#@ platform: windows lints clean" 0 "0.21.0.md: ok (1 step)" "#@ platform: windows"
pf_lint "a plain platform: key" 4 "write platform as #@ platform: windows" "platform: windows"
pf_lint "another platform" 4 "platform takes only windows, not darwin" "#@ platform: darwin"
pf_lint "an unknown #@ key" 4 "unknown key #@ flavour" "#@ flavour: x"
pf_lint "an older key on a #@ line" 4 "until is written without #@" "#@ until: 0.22.0"
PF_FULL="$(printf '%s\n' "$PF_FULL" | sed 's/^scope: .*/scope: repo/; s/^when: .*/when: post-update/')"
pf_lint "platform on a repo step" 4 "platform is for developer steps only" "#@ platform: windows"
PFN="$WORK/pf-notes"; fx mkdir -p "$PFN"
{ step_block 0.20.0-01 developer first-session "#@ platform: windows" "#@ a-later-key: x"; step_block 0.20.0-02 developer first-session; } > "$PFN/0.20.0.md"
mk_project "$WORK/pf" 0.20.0 "$PFN"
PFB="$WORK/pf-bin"; fx mkdir -p "$PFB" "$WORK/pf-lad"
printf '#!/bin/sh\nif [ "$1" = -s ]; then echo Darwin; else exec /usr/bin/uname "$@"; fi\n' > "$PFB/uname"; fx chmod +x "$PFB/uname"
PFW="$WORK/pf-win"; fx mkdir -p "$PFW"
printf '#!/bin/sh\nif [ "$1" = -s ]; then echo MINGW64_NT-10.0-26100; else exec /usr/bin/uname "$@"; fi\n' > "$PFW/uname"; printf '#!/bin/sh\nfor p in "$@"; do :; done; printf "%%s\\n" "$p"\n' > "$PFW/cygpath"; fx chmod +x "$PFW/uname" "$PFW/cygpath"
[ "$ON_WINDOWS" != true ] || rm -f "$PFW/cygpath"
pfm() { local b="$1"; shift; OUT="$(cd "$WORK/pf" && env "PATH=$b:$PATH" "LOCALAPPDATA=${LOCALAPPDATA:-$WORK/pf-lad}" bash "$RUNNER" "$@" 2>&1)"; RC=$?; }   # <uname dir> <args...>
if [ "$ON_WINDOWS" = true ]; then echo "  SKIP  the step off Windows"; else
  pfm "$PFB" plan --scope developer
  rc_is "off Windows: plan reads the notes, a #@ key it does not know included" 0
  same "...the Windows step is not listed" "0.20.0-02" "$(pending_ids)"
  pfm "$PFB" status --scope developer; same "...nor counted" "pending_developer=1" "$OUT"
  pfm "$PFB" show 0.20.0-01; has "...show says why" "$OUT" "status: not for this machine (platform windows"
  pfm "$PFB" run 0.20.0-01; rc_is "...run refuses it" 1; has "...with the reason" "$OUT" "is not for this machine"
fi
pfm "$PFW" status --scope developer; same "on Windows it is counted" "pending_developer=2" "$OUT"
pfm "$PFW" show 0.20.0-01; has "...and pending" "$OUT" "status: pending"

# A release history of three versions: scripts/fork.sh and scripts/plain.sh change in each, so a
# stamp's treatment of a file (a fork overwritten, or a plain release update) can be told by the
# clone's tags. The project forks fork.sh at v0.19.0.
SCHL=docs/second-brain/wiki/_SCHEMA.md SCHT=docs/second-brain/template/wiki/_SCHEMA.md
U3="$WORK/rel3"; fx mkdir -p "$U3/.sumela" "$U3/scripts/sumela-migrations" "$U3/${SCHT%/*}"; fx g init -q "$(np "$U3")"
write_tools "$U3"; printf '*.sh text eol=lf\n*.ps1 text eol=lf\n' > "$U3/.gitattributes"
for v in 0.18.0 0.19.0 0.20.0 0.20.1; do
  printf 'template of %s\n' "$v" > "$U3/$SCHT"
  printf '%s\n' "$v" > "$U3/.sumela/VERSION"; printf 'fork.sh of %s\n' "$v" > "$U3/scripts/fork.sh"; printf 'plain.sh of %s\n' "$v" > "$U3/scripts/plain.sh"
  if [ "$v" = 0.20.1 ]; then
    write_generic "$U3/scripts/sumela-migrations"; step_block 0.20.0-01 repo post-update > "$U3/scripts/sumela-migrations/0.20.0.md"
    step_block 0.20.1-01 repo post-update > "$U3/scripts/sumela-migrations/0.20.1.md"
  fi
  fx g -C "$(np "$U3")" add -A; fx g -C "$(np "$U3")" commit -qm "release $v"; fx g -C "$(np "$U3")" tag -a -m "release $v" "v$v"
done
U3_SRC="$(src_of "$U3")" || exit 1
rel3_files() { printf '%s\n' "$2" > "$1/.sumela/VERSION"; printf 'fork.sh of %s\n' "$2" > "$1/scripts/fork.sh"; printf 'plain.sh of %s\n' "$2" > "$1/scripts/plain.sh"; mkdir -p "$1/docs/second-brain/template/wiki"; printf 'template of %s\n' "$2" > "$1/$SCHT"; [ ! -f "$1/$SCHL" ] || cp "$1/$SCHT" "$1/$SCHL"; }   # <checkout> <version>: as an older updater leaves it, the live _SCHEMA.md included
live3() { fx mkdir -p "$1/${SCHL%/*}"; printf '%s\n' "$2" > "$1/$SCHL"; ci "$1" "the live _SCHEMA.md"; }   # <project> <text>
ci() { fx g -C "$(np "$1")" add -A; fx g -C "$(np "$1")" commit -qm "$2"; }   # <checkout> <message>
mk3() {  # <dir>: a project at v0.19.0 whose fork.sh is its own
  UP="$U3" mk_project "$1" 0.19.0; fx mkdir -p "$1/scripts"; rel3_files "$1" 0.19.0; printf 'the project fork\n' > "$1/scripts/fork.sh"; ci "$1" "SumelaOS 0.19.0 with a fork"
}

echo "== t_stamp_below_the_target"
mk3 "$WORK/sb1"; P="$WORK/sb1"; FORKED="$(git -C "$(np "$P")" rev-parse HEAD)"; rel3_files "$P" 0.20.0; ci "$P" "an older updater: 0.20.0"
SB="$(git -C "$(np "$P")" rev-parse HEAD)"
m "$P" plan --source "$U3_SRC" --scope repo
rc_is "an install an older updater stamped below the release plans" 0
has "...from the version before that commit" "$(state_of "$P")" "from=0.19.0"
has "...so that version's own repo steps are listed" " $(pending_ids) " " 0.20.0-01 "
has "...it names the overwritten fork" "$OUT" "ATTENTION: commit ${SB:0:12} raised VERSION from v0.19.0 to v0.20.0 without this procedure"
has "...by its path only, not the file it just updated" "$OUT" "the project had changed: scripts/fork.sh. Those"
do_worktree "$P" "$P-upgrade" 0.20.1
rc_is "set worktree= goes through" 0
has "...and prints the recovery command, from that commit's parent" "$OUT" "--recover-forks --from $FORKED"
lacks "...never a revert" "$OUT" "--no-commit -X no-renames"
has "...the start version stays the one before the commit" "$(state_of "$P")" "from=0.19.0"
m "$P" show upgrade-02; has "show upgrade-02 repeats it as a note" "$OUT" "note: commit ${SB:0:12}"
m "$P" record upgrade-01 done; rc_is "...which holds no step back: upgrade-01 records" 0
m "$P" run upgrade-02; rc_is "...and upgrade-02 runs" 0
printf 'the project fork, on 0.20.0\n' > "$P-upgrade/scripts/fork.sh"; fx g -C "$(np "$P-upgrade")" add scripts/fork.sh; fx g -C "$(np "$P-upgrade")" commit -qm "bring the fork back"
m "$P" plan --scope repo; lacks "once the fork is back, the note is gone" "$OUT" "the project had changed"

echo "== t_no_stamp_below_the_target"
# A project set up at v0.20.0 (its first VERSION), one the procedure upgraded, and one a v0.20
# updater raised outside it with the fork kept: no undo and no warning.
UP="$U3"; fx mkdir -p "$WORK/sb2"; fx g init -q "$(np "$WORK/sb2")"; printf 'app\n' > "$WORK/sb2/app.txt"; ci "$WORK/sb2" "the project before SumelaOS"
fx mkdir -p "$WORK/sb2/.sumela" "$WORK/sb2/scripts"; printf '%s\n' "$U3" > "$WORK/sb2/.sumela/upstream.conf"; rel3_files "$WORK/sb2" 0.20.0; ci "$WORK/sb2" "set up SumelaOS 0.20.0"
mk3 "$WORK/sb3"; rel3_files "$WORK/sb3" 0.20.0; fx mkdir -p "$WORK/sb3/.sumela/migrations-applied"; printf 'status: done\n' > "$WORK/sb3/.sumela/migrations-applied/upgrade-03@0.20.0"; ci "$WORK/sb3" "upgrade to v0.20.0"
for v in sb2 sb3; do
  m "$WORK/$v" plan --source "$U3_SRC" --scope repo
  rc_is "($v) plan exits 0" 0; has "($v) ...from v0.20.0" "$(state_of "$WORK/$v")" "from=0.20.0"
  lacks "($v) ...no warning" "$OUT" "ATTENTION"; lacks "($v) ...no commit outside the procedure" "$OUT" "without this procedure"
  lacks "($v) ...none of v0.20.0's own repo steps" " $(pending_ids) " " 0.20.0-01 "
  do_worktree "$WORK/$v" "$WORK/$v-upgrade" 0.20.1; lacks "($v) ...nor from set" "$OUT" "ATTENTION"
done
mk3 "$WORK/sb4"; rel3_files "$WORK/sb4" 0.20.0; printf 'the project fork\n' > "$WORK/sb4/scripts/fork.sh"; ci "$WORK/sb4" "update.sh 0.20.0, the fork kept"
m "$WORK/sb4" plan --source "$U3_SRC" --scope repo
has "(sb4) a pass that kept the fork: v0.20.0's repo steps are planned" "$(state_of "$WORK/sb4")" "from=0.19.0"
lacks "(sb4) ...and nothing warns" "$OUT" "ATTENTION"

echo "== t_stamp_below_the_target_over_the_live_schema"
# An older updater copies its template over the live _SCHEMA.md too: a changed one is named like any
# other fork; one that is the template of its release, or of an earlier one, is not.
for v in only both same older; do
  mk3 "$WORK/sc-$v"; P="$WORK/sc-$v"
  case "$v" in same) live3 "$P" "template of 0.19.0" ;; older) live3 "$P" "template of 0.18.0" ;; *) live3 "$P" "the project's schema" ;; esac
  [ "$v" = both ] || { printf 'fork.sh of 0.19.0\n' > "$P/scripts/fork.sh"; ci "$P" "no other fork"; }
  FORKED="$(git -C "$(np "$P")" rev-parse HEAD)"; rel3_files "$P" 0.20.0; ci "$P" "an older updater: 0.20.0"
  m "$P" plan --source "$U3_SRC" --scope repo; rc_is "($v) plan exits 0" 0
  case "$v" in
    only) has "(only) the overwritten live _SCHEMA.md is named" "$OUT" "the project had changed: $SCHL. Those"
          do_worktree "$P" "$P-upgrade" 0.20.1; has "(only) ...with the command that brings it back" "$OUT" "--recover-forks --from $FORKED" ;;
    both) has "(both) it is named beside the other fork" "$OUT" "the project had changed: $SCHL, scripts/fork.sh. Those" ;;
    *) lacks "($v) a live file that is a release's template: no warning" "$OUT" "ATTENTION" ;;
  esac
done

echo "== t_stamp_on_the_base_merged_without_a_pull"
# The upgrade's commit is made; a teammate's older updater then commits on the base, and the pull
# request is merged there without the worktree seeing it: git takes the stamp's copy of the fork the
# upgrade kept. plan in the main checkout names it before it completes the upgrade.
for v in lost schema clean; do
  mk3 "$WORK/mg-$v"; P="$WORK/mg-$v"
  [ "$v" != schema ] || { printf 'fork.sh of 0.19.0\n' > "$P/scripts/fork.sh"; live3 "$P" "the project's schema"; }
  WT="$P-upgrade"; TGT=0.20.1; STEP_LOG=""
  m "$P" plan --source "$U3_SRC" --scope repo; ORDER="$(pending_ids)"
  # shellcheck disable=SC2086
  step_through "$P" $ORDER; same "($v) (setup) every step went through" "" "$STEP_LOG"
  BEFORE="$(git -C "$(np "$P")" rev-parse HEAD)"
  if [ "$v" != clean ]; then rel3_files "$P" 0.20.1; else printf '0.20.1\n' > "$P/.sumela/VERSION"; fi
  ci "$P" "an older updater: 0.20.1"
  fx g -C "$(np "$P")" merge -q --no-edit sumela/upgrade-0.20.1
  m "$P" plan --scope repo
  has "($v) plan completes the upgrade" "$OUT" "the upgrade to v0.20.1 is complete"
  if [ "$v" = lost ]; then
    has "(lost) ...after naming the fork the merge lost" "$OUT" "the project had changed: scripts/fork.sh. Those"
    has "(lost) ...with the recovery command" "$OUT" "--recover-forks --from $BEFORE"
  elif [ "$v" = schema ]; then has "(schema) ...after naming the live _SCHEMA.md the merge lost" "$OUT" "the project had changed: $SCHL. Those"
  else lacks "(clean) ...with no warning where no fork was lost" "$OUT" "ATTENTION"; fi
done

echo "== t_stamp_rebased_under_an_unledgered_commit"
# upgrade-03 recorded, VERSION committed without the ledgers, then git pull --rebase of a base an
# older updater stamped: the stamp becomes the newest VERSION commit. The reflog shows the branch at
# the target before it, so no revert (it would take the upgrade back): the fork is put back, then
# the ledgers are committed.
mk3 "$WORK/rs"; P="$WORK/rs"; WT="$P-upgrade"; MATE="$P-mate"; TGT=0.20.1; STEP_LOG=""
fx g init -q --bare "$(np "$P-origin.git")"; fx g -C "$(np "$P")" remote add origin "$(np "$P-origin.git")"; fx g -C "$(np "$P")" push -q origin main
m "$P" plan --source "$U3_SRC" --scope repo
step_through "$P" upgrade-01 upgrade-02 upgrade-03; same "(setup) the apply is recorded" "" "$STEP_LOG"
(fx cd "$WT" && fx g add -A && fx g reset -q -- .sumela/migrations-applied && fx g commit -qm "work in progress") >/dev/null
fx g clone -q "$(np "$P-origin.git")" "$(np "$MATE")"; rel3_files "$MATE" 0.20.1; ci "$MATE" "an older updater: 0.20.1"; fx g -C "$(np "$MATE")" push -q origin main
fx g -C "$(np "$WT")" fetch -q origin; fx g -C "$(np "$WT")" rebase -q origin/main
same "(setup) the rebase took the stamp's copy of the fork" "fork.sh of 0.20.1" "$(cat "$WT/scripts/fork.sh")"
m "$P" show upgrade-04; lacks "no revert is printed" "$OUT" "--no-commit -X no-renames"
has "...but the checkout of the upgrade's copies" "$OUT" "checkout --no-overlay"
same "...which runs" "" "$(undo_lines "$OUT")"
same "...and brings the fork back" "the project fork" "$(cat "$WT/scripts/fork.sh")"
m "$P" show upgrade-04; lacks "then no revert either" "$OUT" "--no-commit -X no-renames"
has "...but the commit of the ledgers" "$OUT" "Undo nothing: a revert would take the upgrade back"
same "...which runs" "" "$(undo_lines "$OUT")"
m "$P" run upgrade-04; rc_is "...and upgrade-04 runs" 0
same "...VERSION is the target's" 0.20.1 "$(tr -d '\r\n' < "$WT/.sumela/VERSION")"

echo "== t_stamp_without_a_reflog_names_only_forks"
mk3 "$WORK/nr"; live3 "$WORK/nr" "template of 0.19.0"; P="$WORK/nr"; WT="$P-upgrade"; MATE="$P-mate"; TGT=0.20.1; STEP_LOG=""
fx g -C "$(np "$P")" config core.logAllRefUpdates false
fx g init -q --bare "$(np "$P-origin.git")"; fx g -C "$(np "$P")" remote add origin "$(np "$P-origin.git")"; fx g -C "$(np "$P")" push -q origin main
m "$P" plan --source "$U3_SRC" --scope repo; ORDER="$(pending_ids)"
# shellcheck disable=SC2086
step_through "$P" $ORDER; same "(setup) every step went through" "" "$STEP_LOG"
fx g clone -q "$(np "$P-origin.git")" "$(np "$MATE")"; rel3_files "$MATE" 0.20.1; ci "$MATE" "an older updater: 0.20.1"; fx g -C "$(np "$MATE")" push -q origin main
fx g -C "$(np "$WT")" fetch -q origin; fx g -C "$(np "$WT")" rebase -q origin/main
m "$P" plan --scope repo
has "without a reflog the note names the fork alone, not a file the stamp only updated" "$OUT" "cannot tell which of scripts/fork.sh held a fork"
has "...and the command that plans its recovery" "$OUT" "--recover-forks --from "

echo "== t_merged_canary_is_named"
# upgrade-03's committed ledger names a candidate whose commit is not the release's.
cn_project() {  # <dir> <commit the ledger names>
  UP="$U3" mk_project "$1" 0.20.0; fx mkdir -p "$1/.sumela/migrations-applied"
  printf 'status: done\nat: x\nversion: 0.20.0\nsource: v0.20.0-rc.1 %s\n' "$2" > "$1/.sumela/migrations-applied/upgrade-03@0.20.0"; ci "$1" "canary merged"
}
CNX=0123456789abcdef0123456789abcdef01234567
cn_project "$WORK/cn1" "$CNX"; m "$WORK/cn1" plan --source "$U3_SRC" --scope repo
rc_is "an upgrade from a merged canary plans" 0; has "...and names the candidate" "$OUT" "came from the release candidate v0.20.0-rc.1"
cn_project "$WORK/cn2" "$(git -C "$(np "$U3")" rev-parse 'v0.20.0^{commit}')"; m "$WORK/cn2" plan --source "$U3_SRC" --scope repo
rc_is "(the candidate that became the release) plan exits 0" 0; lacks "...and says nothing" "$OUT" "release candidate"
printf '%s\n' "$WORK/relst" > "$WORK/cn1/.sumela/upstream.conf"; ci "$WORK/cn1" "upstream"; rm -f "$WORK/cn1/.sumela/.upgrade/migrate.state"
m "$WORK/cn1" plan --source "$RELST_SRC" --scope repo
has "at the release's own version: still no repo step" "$OUT" "already at v0.20.0"
has "...but the candidate is named, with the command that brings the release's files" "$OUT" "--plan --force"

echo "== t_upgrade07_rollback_undoes_the_upgrade_commit"
# The line is the shipped one (upgrade.md): the synthetic procedure above copies it.
rb07() { sed -n '/^id: upgrade-07$/,/^```$/s/^rollback: //p' "$1"; }
same "the suite runs the shipped rollback line" "$(rb07 "$REPO_ROOT/scripts/sumela-migrations/upgrade.md" | tr -d '\r')" "$(rb07 "$GEN/upgrade.md")"
for v in above merge; do
  UP="$WORK/relst" mk_project "$WORK/r7-$v" 0.19.0; P="$WORK/r7-$v"; WT="$P-upgrade"; TGT=0.20.0; STEP_LOG=""
  m "$P" plan --source "$RELST_SRC" --scope repo; ORDER="$(pending_ids)"
  # shellcheck disable=SC2086
  step_through "$P" $ORDER; same "($v) (setup) every step went through" "" "$STEP_LOG"
  R7="$(git -C "$(np "$WT")" rev-parse HEAD^)"
  if [ "$v" = above ]; then printf 'later\n' > "$WT/later.txt"; ci "$WT" "put back a file"
  else printf 'base\n' > "$P/base.txt"; ci "$P" "a teammate's change"; fx g -C "$(np "$WT")" merge -q --no-edit main; fi
  TIP="$(git -C "$(np "$WT")" rev-parse HEAD)"
  m "$P" rollback upgrade-07 --confirmed-by-user
  if [ "$v" = above ]; then
    rc_is "a commit above the upgrade commit: the rollback runs" 0
    same "...back to the upgrade commit's parent" "$R7" "$(git -C "$(np "$WT")" rev-parse HEAD)"
    has "...it names the commit it took off with it" "$OUT" "$(git -C "$(np "$WT")" log -1 --format='%h %s' "$TIP")"
    has "...and the tip that still holds it" "$OUT" "$TIP still holds them"
    has "...with the later change kept, staged" "$(git -C "$(np "$WT")" diff --cached --name-only)" "later.txt"
  else
    rc_is "a merge above the upgrade commit: the rollback refuses" 1
    has "...saying why" "$OUT" "a merge sits on the upgrade commit"
    same "...and moves nothing" "$TIP" "$(git -C "$(np "$WT")" rev-parse HEAD)"
    has "...the step stays recorded" "$(state_of "$P")" "upgrade-07@0.20.0:done"
  fi
done

echo ""
echo "Result: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
