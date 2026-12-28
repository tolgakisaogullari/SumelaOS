#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# tests/test_status_rows.sh — the rows scripts/status.sh gained in v0.20.0 (R1-11).
#
# status is the one read-only health report; every row names its fixer. This suite pins:
#   t_pending_counts_status_line_only        the improvement queue counts only IMP-*.md files
#                                            with a "status: pending" line (5 files, 3 pending
#                                            -> 3; CRLF read as LF; README.md never counted)
#   t_partial_upgrade_attention              partial_upgrade in the provenance record is
#                                            attention naming the release clone's updater with
#                                            --source and --resolve, and pending_rerun (the
#                                            updater's exit 6) is attention naming it with
#                                            --source; neither names a bare bash
#                                            scripts/update.sh (in an agent's shell it only
#                                            plans); a complete record is ok; an unreadable one
#                                            is info
#   t_pending_steps_info                     pending migration steps (sumela-migrate.sh status)
#                                            are info naming bash scripts/sumela-migrate.sh plan,
#                                            and the exit code stays 0; status writes nothing
#   t_parity_attention_names_fixer           description drift is attention naming --sync, with
#                                            the parity rows above it; unparseable-only is
#                                            attention with the hand fix
#   t_exit_code_unchanged_on_clean_fixture   a clean install still exits 0, "Healthy.", the new
#                                            rows ok
#   t_governance_mode_as_setup_writes_it     the governance line setup renders from
#                                            AGENTS.md.template ("**Governance mode:** `team`")
#                                            is read, and so is a plain "governance: solo"; no
#                                            line says "not declared in AGENTS.md §8"
#   t_second_brain_info_rows (R1-29)         each row of "Second brain", all info, exit 0: lint's
#                                            last run (a forged record counts as none), W25 from
#                                            it, baseRefs, devKey, legacy tasks in flight, the
#                                            wiki's LF rule, checkoutDigest; a missing wiki or
#                                            tool is one row; status writes nothing
#   t_agents_overlay_suggestion_exact_lines  the exact old and new AGENTS.md lines, only those the
#                                            file holds; the new ones are AGENTS.md.template's
#   t_decline_remembered                     --decline agents-tier3 writes the state directory
#                                            only, and ends the suggestion; another name is usage
#   t_declined_steps_shown                   a declined developer step is named
#   t_plugins_set_up_on_this_machine         a plugin counts by its artifact, not its directory
# tests/test_status_rows.ps1 runs the same cases against scripts/status.ps1.
#
# Every case builds a throwaway install under $WORK: a git repository holding the scripts status
# runs (copied from this checkout), a registry in parity and an improvement queue.
#
# Run from anywhere:  bash tests/test_status_rows.sh
# Exit 0 = all assertions passed, 1 = a failure (printed above).
# -----------------------------------------------------------------------------
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
for f in status.sh sumela-registry-parity.sh sumela-migrate.sh lib/sumela-provenance.sh; do
  [ -f "$REPO_ROOT/scripts/$f" ] || { echo "FAIL: scripts/$f missing"; exit 1; }
done

WORK="$(mktemp -d)" && [ -n "$WORK" ] && [ -d "$WORK" ] || { echo "FAIL: cannot create a temporary directory (mktemp -d)" >&2; exit 1; }
trap 'rm -rf "$WORK"' EXIT
WORK="$(cd "$WORK" && pwd -P)" && [ -n "$WORK" ] || { echo "FAIL: cannot enter the temporary directory" >&2; exit 1; }
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_PREFIX WIKI_PATH
export GIT_AUTHOR_DATE='2026-10-14T00:00:00 +0000' GIT_COMMITTER_DATE='2026-10-14T00:00:00 +0000'
export XDG_STATE_HOME="$WORK/state"
if [ -n "${LOCALAPPDATA:-}" ] && command -v cygpath >/dev/null 2>&1; then
  mkdir -p "$WORK/localappdata"; LOCALAPPDATA="$(cygpath -w "$WORK/localappdata")"; export LOCALAPPDATA
fi

PASS=0 FAIL=0
ok()   { echo "  PASS  $1"; PASS=$((PASS + 1)); }
bad()  { echo "  FAIL  $1"; FAIL=$((FAIL + 1)); }
same() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1"; printf '      expected: %s\n      got:      %s\n' "$2" "$3"; fi; }
has()  { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1"; printf '      wanted: %s\n      in:\n%s\n' "$3" "$2" | head -40 ;; esac; }
hasnt() { case "$2" in *"$3"*) bad "$1"; printf '      unwanted: %s\n' "$3" ;; *) ok "$1" ;; esac; }
# row <output> <section> : the rows of one section (up to the next blank line)
row() { printf '%s\n' "$1" | awk -v s="$2" '$0 == s { on = 1; next } on && /^$/ { exit } on'; }
n_attention() { printf '%s\n' "$1" | grep -c '^  attention ' || true; }

skill() {  # <file> <name> <description>
  mkdir -p "$(dirname "$1")"
  printf -- '---\nname: %s\ndescription: %s\n---\n\n# %s\n\nBody text.\n' "$2" "$3" "$2" > "$1"
}
# mkinstall <dir>: a clean install at v0.20.0. status's scripts, the parity and migration twins
# and their libraries; two skills whose registry entries are in parity; an improvement queue with
# no pending signal; no .sumela/git-hooks, no validate-structure.sh and no python helpers, so
# every other section is info. A git repository with one commit; the record is gitignored.
mkinstall() {
  local d="$1" f
  mkdir -p "$d/.sumela" "$d/scripts" "$d/docs/second-brain/wiki/_improvement-queue"
  printf '0.20.0\n' > "$d/.sumela/VERSION"
  for f in status.sh status.ps1 sumela-registry-parity.sh sumela-registry-parity.ps1 sumela-migrate.sh sumela-migrate.ps1; do
    cp "$REPO_ROOT/scripts/$f" "$d/scripts/$f"
  done
  cp -R "$REPO_ROOT/scripts/lib" "$d/scripts/lib"
  skill "$d/.sumela/skills/alpha/SKILL.md" alpha '"Use when alpha work starts."'
  skill "$d/.sumela/skills/beta/SKILL.md" beta '"Use when beta work starts."'
  cat > "$d/.sumela/SKILL_REGISTRY.md" <<'EOF'
<skills_system priority="1">
<available_skills>

<skill activation="eager">
<name>alpha</name>
<description>Use when alpha work starts.</description>
<path>.sumela/skills/alpha/SKILL.md</path>
</skill>

<skill activation="lazy">
<name>beta</name>
<description>Use when beta work starts.</description>
<path>.sumela/skills/beta/SKILL.md</path>
</skill>

</available_skills>
</skills_system>
EOF
  printf '# Queue\n\nExample entry:\n\nstatus: pending\n' > "$d/docs/second-brain/wiki/_improvement-queue/README.md"
  printf '.sumela/.last-update.json\n' > "$d/.gitignore"
  git -C "$d" init -q -b main
  git -C "$d" config user.email t@example.com
  git -C "$d" config user.name Test
  git -C "$d" config core.autocrlf false
  git -C "$d" add -A && git -C "$d" -c commit.gpgsign=false commit -qm init
}
# run_status <dir> -> OUT, RC
run_status() { OUT="$(cd "$1" && bash scripts/status.sh 2>&1)"; RC=$?; }
imp() {  # <dir> <file> <status line>
  printf -- '---\nid: %s\nsignal_type: correction\n%s\n---\n\n## Proposed Change\n\nText.\n' "${2%.md}" "$3" \
    > "$1/docs/second-brain/wiki/_improvement-queue/$2"
}

echo "t_pending_counts_status_line_only"
I="$WORK/queue"; mkinstall "$I"
Q="$I/docs/second-brain/wiki/_improvement-queue"
imp "$I" IMP-20261001-aaaa.md 'status: pending'
imp "$I" IMP-20261002-bbbb.md 'status: pending'
imp "$I" IMP-20261003-cccc.md 'status: pending'
imp "$I" IMP-20261004-dddd.md 'status: applied'
imp "$I" IMP-20261005-eeee.md 'status: rejected'
# CRLF, as a Windows checkout may hold it: still pending.
awk -v BINMODE=3 '{ printf "%s\r\n", $0 }' "$Q/IMP-20261003-cccc.md" > "$Q/crlf.tmp" && mv "$Q/crlf.tmp" "$Q/IMP-20261003-cccc.md"
same "the CRLF fixture holds CRs" 9 "$(tr -cd '\r' < "$Q/IMP-20261003-cccc.md" | wc -c | tr -d ' ')"
printf 'status: pending\n' > "$Q/notes.md"            # not an IMP-*.md entry
run_status "$I"
QROWS="$(row "$OUT" "Improvement queue")"
has "5 entries, 3 pending -> 3" "$QROWS" "attention 3 pending signal(s)"
same "the queue is one attention" 1 "$(n_attention "$OUT")"
same "exit 1" 1 "$RC"
for f in IMP-20261001-aaaa.md IMP-20261002-bbbb.md IMP-20261003-cccc.md; do imp "$I" "$f" 'status: superseded'; done
run_status "$I"
has "no entry pending -> ok" "$(row "$OUT" "Improvement queue")" "ok        no pending signals"
same "no entry pending -> exit 0" 0 "$RC"

echo "t_partial_upgrade_attention"
I="$WORK/partial"; mkinstall "$I"
# The record is written by the provenance library itself, as the updater writes it.
( cd "$I" && . scripts/lib/sumela-provenance.sh && sumela_record_write 0.20.0 complete >/dev/null 2>&1 )
run_status "$I"
UROWS="$(row "$OUT" "Upgrade")"
has "a complete record is ok" "$UROWS" "ok        no partial upgrade (.sumela/.last-update.json)"
same "a complete record: exit 0" 0 "$RC"
( cd "$I" && . scripts/lib/sumela-provenance.sh && sumela_record_write 0.19.0 partial >/dev/null 2>&1 )
same "the fixture record says partial" true "$(cd "$I" && . scripts/lib/sumela-provenance.sh && sumela_record_get partial_upgrade)"
run_status "$I"
UROWS="$(row "$OUT" "Upgrade")"
has "partial_upgrade is attention" "$UROWS" "attention partial upgrade: files wait for your decision"
has "the attention names the resume command" "$UROWS" "resume: bash <release clone>/scripts/update.sh --source <release clone> --resolve <path> --take <choice>, for each file in .sumela/.upgrade/unresolved.tsv"
hasnt "partial upgrade: no bare update.sh" "$UROWS" "bash scripts/update.sh"
same "partial upgrade: one attention" 1 "$(n_attention "$OUT")"
same "partial upgrade: exit 1" 1 "$RC"
# The updater's exit 6: it installed a new updater, which must finish the upgrade.
( cd "$I" && . scripts/lib/sumela-provenance.sh && sumela_record_write 0.19.0 complete --pending-rerun >/dev/null 2>&1 )
same "the fixture record says pending_rerun, not partial" "true false" \
  "$(cd "$I" && . scripts/lib/sumela-provenance.sh && printf '%s %s' "$(sumela_record_get pending_rerun)" "$(sumela_record_get partial_upgrade)")"
run_status "$I"
UROWS="$(row "$OUT" "Upgrade")"
has "pending_rerun is attention" "$UROWS" "attention unfinished upgrade: a new updater was installed and must run once more"
has "the rerun attention names the resume command" "$UROWS" "(.sumela/.last-update.json) — resume: bash <release clone>/scripts/update.sh --source <release clone> (without a terminal it plans; then --apply-plan)"
hasnt "pending rerun: no bare update.sh" "$UROWS" "bash scripts/update.sh"
hasnt "pending_rerun is not called partial" "$UROWS" "partial upgrade"
same "pending rerun: one attention" 1 "$(n_attention "$OUT")"
same "pending rerun: exit 1" 1 "$RC"
printf '{\n  "partial_upgrade": tr\n' > "$I/.sumela/.last-update.json"
run_status "$I"
UROWS="$(row "$OUT" "Upgrade")"
has "an unreadable record is info" "$UROWS" "info      cannot read .sumela/.last-update.json"
same "an unreadable record: exit 0" 0 "$RC"

echo "t_pending_steps_info"
I="$WORK/steps"; mkinstall "$I"
mkdir -p "$I/scripts/sumela-migrations"
cat > "$I/scripts/sumela-migrations/0.20.0.md" <<'EOF'
# Fixture notes: two developer steps for the installed version.

```sumela-step
id: 0.20.0-01
title: First fixture step
scope: developer
when: first-session
until: 0.20.1
consent: confirm
run: bash scripts/fixture-step.sh one
run.ps1: powershell -NoProfile -File scripts/fixture-step.ps1 one
verify: bash scripts/fixture-step.sh --check one
expect: equals:yes
```

```sumela-step
id: 0.20.0-02
title: Second fixture step
scope: developer
when: first-session
requires: 0.20.0-01
until: 0.20.1
consent: confirm
run: bash scripts/fixture-step.sh two
run.ps1: powershell -NoProfile -File scripts/fixture-step.ps1 two
verify: bash scripts/fixture-step.sh --check two
expect: equals:yes
```
EOF
git -C "$I" add -A && git -C "$I" -c commit.gpgsign=false commit -qm notes
same "the fixture notes lint clean" 0 "$(cd "$I" && bash scripts/sumela-migrate.sh lint scripts/sumela-migrations/0.20.0.md >/dev/null 2>&1; echo $?)"
same "the runner counts them" "pending_repo=0 pending_developer=2" "$(cd "$I" && bash scripts/sumela-migrate.sh status 2>/dev/null | head -1)"
run_status "$I"
UROWS="$(row "$OUT" "Upgrade")"
has "pending steps are info" "$UROWS" "info      2 migration step(s) pending (0 repo, 2 developer)"
has "the info names the runner's plan" "$UROWS" "see: bash scripts/sumela-migrate.sh plan"
same "pending steps: no attention" 0 "$(n_attention "$OUT")"
same "pending steps: exit 0" 0 "$RC"
has "pending steps: Healthy" "$OUT" "Healthy. Nothing needs attention."
same "status wrote nothing (git status clean)" "" "$(git -C "$I" status --porcelain --untracked-files=all)"
same "status created no state directory" no "$([ -e "$XDG_STATE_HOME/sumela" ] || [ -e "$WORK/localappdata/sumela" ] && echo yes || echo no)"
# Outside a git work tree the runner cannot read the steps: info, never attention.
N="$WORK/nogit"; mkinstall "$N"; rm -rf "$N/.git"
run_status "$N"
UROWS="$(row "$OUT" "Upgrade")"
has "no git: the steps are not read (info)" "$UROWS" "info      migration steps not read (bash scripts/sumela-migrate.sh status: exit 1)"
same "no git: exit 0" 0 "$RC"

echo "t_parity_attention_names_fixer"
I="$WORK/parity"; mkinstall "$I"
skill "$I/.sumela/skills/beta/SKILL.md" beta '"Use when beta work starts (new text)."'
cp "$I/.sumela/SKILL_REGISTRY.md" "$WORK/registry.before"
run_status "$I"
RROWS="$(row "$OUT" "Skill registry")"
has "the drifted entry's row is shown" "$RROWS" "  DRIFT       beta  .sumela/skills/beta/SKILL.md"
has "drift is attention" "$RROWS" "attention 1 skill description(s) drifted from their frontmatter"
has "the attention names --sync" "$RROWS" "fix: bash scripts/sumela-registry-parity.sh --sync"
same "drift: one attention" 1 "$(n_attention "$OUT")"
same "drift: exit 1" 1 "$RC"
if cmp -s "$WORK/registry.before" "$I/.sumela/SKILL_REGISTRY.md"; then ok "status never syncs the registry"; else bad "status never syncs the registry"; fi
# An entry the check cannot read: attention with the hand fix, never a claim that --sync fixes it.
skill "$I/.sumela/skills/beta/SKILL.md" beta '"Use when beta work starts."'
awk -v BINMODE=3 '$0 != "<description>Use when alpha work starts.</description>"' "$WORK/registry.before" > "$I/.sumela/SKILL_REGISTRY.md"
run_status "$I"
RROWS="$(row "$OUT" "Skill registry")"
has "unparseable: its row is shown" "$RROWS" "  UNPARSEABLE alpha"
has "unparseable: attention with the hand fix" "$RROWS" "attention 1 registry entry(ies) unparseable — fix them by hand"
hasnt "unparseable: no fix: line" "$RROWS" "fix: bash scripts/sumela-registry-parity.sh --sync"
same "unparseable: exit 1" 1 "$RC"

echo "t_exit_code_unchanged_on_clean_fixture"
I="$WORK/clean"; mkinstall "$I"
run_status "$I"
same "a clean install exits 0" 0 "$RC"
has "a clean install is Healthy" "$OUT" "Healthy. Nothing needs attention."
same "no attention row" 0 "$(n_attention "$OUT")"
UROWS="$(row "$OUT" "Upgrade")"
has "no record yet is info" "$UROWS" "info      no upgrade recorded (.sumela/.last-update.json is written by the updater)"
has "the version row names the agent procedure" "$(row "$OUT" "Framework")" "(to upgrade: ask your agent to follow the release's scripts/sumela-migrations/README.md)"
hasnt "a clean install names no bare update.sh" "$OUT" "bash scripts/update.sh"
has "no pending steps is ok" "$UROWS" "ok        no pending migration steps"
has "parity is ok" "$(row "$OUT" "Skill registry")" "ok        skill descriptions match their frontmatter (2 checked)"
has "the queue is ok" "$(row "$OUT" "Improvement queue")" "ok        no pending signals"
same "the sections, in order" "Framework Upgrade Structure Skill registry Shared rules IDE mirrors Improvement queue Second brain Git hooks Secret scanning Memory plugins" \
  "$(printf '%s\n' "$OUT" | awk 'prev == "" && NR > 1 && /^[A-Z]/ && !/^Healthy/ { printf "%s%s", sep, $0; sep = " " } { prev = $0 }')"

echo "t_governance_mode_as_setup_writes_it"
# hasline <label> <rows> <line>: <line> is one whole line of <rows>
hasline() { if printf '%s\n' "$2" | grep -qxF -- "$3"; then ok "$1"; else bad "$1"; printf '      wanted the line: %s\n      in:\n%s\n' "$3" "$2" | head -20; fi; }
I="$WORK/governance"; mkinstall "$I"
# The line as setup renders it from the template: a template change breaks this case.
GLINE="$(sed -n 's/{{governance_mode}}/team/p' "$REPO_ROOT/AGENTS.md.template" | grep -i 'governance mode')"
same "the template renders one governance mode line" 1 "$(printf '%s\n' "$GLINE" | grep -c .)"
printf '# Agents\n\n## 8. Governance\n\n%s\n' "$GLINE" > "$I/AGENTS.md"
run_status "$I"
FROWS="$(row "$OUT" "Framework")"
hasline "setup's governance line is read" "$FROWS" "  info      governance: team  (AGENTS.md §8)"
hasnt "...and not reported as not declared" "$FROWS" "not declared"
printf '# Agents\n\ngovernance: solo\n' > "$I/AGENTS.md"
run_status "$I"
hasline "a plain governance: line is still read" "$(row "$OUT" "Framework")" "  info      governance: solo  (AGENTS.md §8)"
printf '# Agents\n\nNo mode here.\n' > "$I/AGENTS.md"
run_status "$I"
hasline "no line: not declared, naming the section" "$(row "$OUT" "Framework")" "  info      governance mode not declared in AGENTS.md §8"

TOOL=.sumela/skills/using-second-brain
SRUN="bash $TOOL/scripts/sumela-wiki.sh"
# mksb <dir>: mkinstall plus the wiki tool, a wiki log and one more commit
mksb() {
  mkinstall "$1"
  cp -R "$REPO_ROOT/$TOOL" "$1/.sumela/skills/"
  printf '# Log\n' > "$1/docs/second-brain/wiki/_LOG.md"
  git -C "$1" add -A && git -C "$1" -c commit.gpgsign=false commit -qm wiki
}
lintrec() { mkdir -p "$1/.git/sumela-wiki"; printf "$2" > "$1/.git/sumela-wiki/lint-last.tsv"; }

echo "t_second_brain_info_rows"
I="$WORK/sb"; mksb "$I"
run_status "$I"; S="$(row "$OUT" "Second brain")"
has "lint never run" "$S" "info      lint not run in this checkout yet — run: $SRUN lint --summary"
has "baseRefs unset" "$S" "info      sumela.baseRefs unset — I can detect it: $SRUN bases --detect"
has "devKey unset" "$S" "info      sumela.devKey unset, so no task counts as yours — I can propose one: $SRUN team key --detect"
has "no LF rule for the wiki" "$S" 'info      no LF rule for the wiki in .gitattributes — add "docs/second-brain/wiki/** text=auto eol=lf" (migration step 0.20.1-02)'
hasnt "no legacy task: no row" "$S" "old format"
hasnt "checkoutDigest not set: no row" "$S" "checkoutDigest"
same "all of it is info: exit 0" "0 0" "$RC $(n_attention "$OUT")"
same "status wrote nothing" "" "$(git -C "$I" status --porcelain --untracked-files=all)"
same "...and ran no lint" no "$([ -e "$I/.git/sumela-wiki/lint-last.tsv" ] && echo yes || echo no)"
( cd "$I" && $SRUN lint --summary > "$WORK/lint.out" 2>&1 )
run_status "$I"; S="$(row "$OUT" "Second brain")"
has "the real tool's last run is read" "$S" "$(cat "$WORK/lint.out") (last run $(date -u +%Y-%m-%d))"
lintrec "$I" 'sumela-lint\t1\t2026-12-01T10:00:00Z\t4\tW01=1 W25=3\tlint: 4 findings (W25 3, W01 1)\n'
printf 'docs/second-brain/wiki/** text=auto eol=lf\n' > "$I/.gitattributes"
git -C "$I" config sumela.baseRefs main; git -C "$I" config sumela.devKey dev-01; git -C "$I" config sumela.checkoutDigest off
git -C "$I" checkout -q -b feature/legacy
mkdir -p "$I/docs/second-brain/wiki/session-summaries"
printf -- '---\ndeveloper: Test\n---\n\n## Task Ground Rules\n- Keep the old endpoint\n' > "$I/docs/second-brain/wiki/session-summaries/$(date -u +%Y-%m-%d)-session-001.md"
git -C "$I" add -A
GIT_AUTHOR_DATE="$(date -u +%Y-%m-%dT%H:%M:%SZ)" GIT_COMMITTER_DATE="$(date -u +%Y-%m-%dT%H:%M:%SZ)" git -C "$I" -c commit.gpgsign=false commit -qm legacy
run_status "$I"; S="$(row "$OUT" "Second brain")"
has "lint's summary and day" "$S" "info      lint: 4 findings (W25 3, W01 1) (last run 2026-12-01) — list them: $SRUN lint"
has "zombies from that run" "$S" "info      tasks still marked active after their branches landed or went (W25) in that run"
has "a legacy task in flight" "$S" "info      1 branch(es) in flight with ground rules of the old format and no task record — see: $SRUN task list --legacy-pending --mine"
has "checkoutDigest off" "$S" "info      sumela.checkoutDigest is off"
hasnt "baseRefs set: no row" "$S" "baseRefs"
hasnt "devKey set: no row" "$S" "devKey"
hasnt "the LF rule is there: no row" "$S" "LF rule"
same "still exit 0, no attention" "0 0" "$RC $(n_attention "$OUT")"
# The scope the value comes from, and an undo that works there: each printed command is run.
dg() { run_status "$I"; DG="$(row "$OUT" "Second brain" | sed -n 's/^  info      sumela.checkoutDigest is off (\(.*\) git configuration): .* — \(.*\)$/\1|\2/p')"; }
dg; same "checkoutDigest: local" "local|on again: git config --local --unset-all sumela.checkoutDigest" "$DG"
( cd "$I" && eval "${DG#*on again: }" ); dg; same "...and its command turns it on" "" "$DG"
export GIT_CONFIG_GLOBAL="$WORK/global.cfg"; printf '[sumela]\n\tcheckoutDigest = no\n' > "$GIT_CONFIG_GLOBAL"
dg; same "checkoutDigest: global" "global|on again: git config --global --unset-all sumela.checkoutDigest" "$DG"
( cd "$I" && eval "${DG#*on again: }" ); dg; same "...and its command turns it on" "" "$DG"
printf '[sumela]\n\tcheckoutDigest = no\n' > "$WORK/inc.cfg"; INC="$WORK/inc.cfg"
if command -v cygpath > /dev/null 2>&1; then INC="$(cygpath -m "$INC")"; fi   # Git for Windows reads no /c/... in an include
printf '[include]\n\tpath = %s\n' "$INC" > "$GIT_CONFIG_GLOBAL"
dg; has "checkoutDigest: an included file" "$DG" "global|set in a file it includes"
has "...its command names the file" "$(cd "$I" && eval "${DG#*line there: }")" "$INC"
: > "$GIT_CONFIG_GLOBAL"; git -C "$I" config extensions.worktreeConfig true; git -C "$I" config --worktree sumela.checkoutDigest false
dg; same "checkoutDigest: worktree" "worktree|on again: git config --worktree --unset-all sumela.checkoutDigest" "$DG"
( cd "$I" && eval "${DG#*on again: }" ); dg; same "...and its command turns it on" "" "$DG"
printf '[sumela]\n\tcheckoutDigest = false\n' > "$WORK/sys.cfg"
ns="${GIT_CONFIG_NOSYSTEM-unset}"; export GIT_CONFIG_NOSYSTEM=0 GIT_CONFIG_SYSTEM="$WORK/sys.cfg"
dg
if [ -n "$DG" ]; then      # git 2.32 or later reads GIT_CONFIG_SYSTEM
  same "checkoutDigest: system" "system|on again in this clone: git config --local sumela.checkoutDigest true" "$DG"
  ( cd "$I" && eval "${DG#*this clone: }" ); dg; same "...and its command turns it on here" "" "$DG"
else echo "  SKIP  checkoutDigest: system"; fi
unset GIT_CONFIG_SYSTEM; if [ "$ns" = unset ]; then unset GIT_CONFIG_NOSYSTEM; else export GIT_CONFIG_NOSYSTEM="$ns"; fi
git -C "$I" config sumela.devKey 'Not A Key'
for bad in 'sumela-lint\t1\t2026-12-01T10:00:00Z\t4\tW01=4\tlint: \033[31mred\n' 'sumela-lint\t2\t2026-12-01T10:00:00Z\t0\t-\tlint: clean\n' ''; do
  lintrec "$I" "$bad"; run_status "$I"
  has "a record that is not lint's counts as none" "$(row "$OUT" "Second brain")" "lint not run in this checkout yet"
done
has "a malformed devKey" "$OUT" "sumela.devKey is not a valid key"
N="$WORK/sbnogit"; mksb "$N"; rm -rf "$N/.git"; run_status "$N"
has "no git: one row" "$(row "$OUT" "Second brain")" "info      not a git work tree — lint, bases, developer key and tasks skipped"
same "no git: exit 0" 0 "$RC"
printf 'exit 9\n' > "$I/$TOOL/scripts/sumela-wiki.sh"; run_status "$I"
same "a broken tool never fails the report" "0 0" "$RC $(n_attention "$OUT")"
rm -r "${I:?}/$TOOL"; run_status "$I"
same "no tool: one row" "  info      the wiki tool ($TOOL/scripts/sumela-wiki.sh) is not in this install — skipped" "$(row "$OUT" "Second brain")"
rm -r "${I:?}/docs"; run_status "$I"
same "no wiki: one row, exit 0" "  info      no wiki at docs/second-brain/wiki — skipped 0" "$(row "$OUT" "Second brain") $RC"

echo "t_agents_overlay_suggestion_exact_lines"
O1='| `wiki/_INDEX.md` | Human-readable catalog |'
O2='| `wiki/_SEARCH_INDEX.md` | Agent-optimized keyword search table |'
O3='| 3 | Obsidian wiki (`_SEARCH_INDEX.md` + pages) | Curated knowledge — ADRs, sprint plans, entity definitions | Architectural rationale, sprint state, domain entities |'
I="$WORK/agents"; mksb "$I"
printf '# Agents\r\n%s\r\n%s\r\n%s\r\n' "$O1" "$O2" "$O3" > "$I/AGENTS.md"
cp "$I/AGENTS.md" "$WORK/agents.before"
run_status "$I"; S="$(row "$OUT" "Second brain")"
same "the three old lines, exactly" "$(printf '%s\n' "$O1" "$O2" "$O3")" "$(printf '%s\n' "$S" | sed -n 's/^            old: //p')"
NEW="$(printf '%s\n' "$S" | sed -n 's/^            new: //p')"
same "three new lines" 3 "$(printf '%s\n' "$NEW" | grep -c '^| .* |$')"
has "the row asks for the user's consent and names the decline" "$S" "If the user agrees, replace each old line with its new one; if not: bash scripts/status.sh --decline agents-tier3"
if cmp -s "$I/AGENTS.md" "$WORK/agents.before"; then ok "AGENTS.md is untouched"; else bad "AGENTS.md is untouched"; fi
T="$REPO_ROOT/AGENTS.md.template"
if grep -qxF -- "$O3" "$T"; then
  same "the template (before R1-28) holds the three old lines" 3 "$(grep -cxF -e "$O1" -e "$O2" -e "$O3" "$T")"
else
  while IFS= read -r l; do if grep -qxF -- "$l" "$T"; then ok "the template holds the new line"; else bad "the template holds the new line: $l"; fi; done <<< "$NEW"
fi
printf '# Agents\n%s\n' "$O2" > "$I/AGENTS.md"; run_status "$I"
same "only a line the file holds" "$O2" "$(printf '%s\n' "$OUT" | sed -n 's/^            old: //p')"
printf '# Agents\n%s\n' "$NEW" > "$I/AGENTS.md"; run_status "$I"
hasnt "applied: no suggestion" "$OUT" "names whole index files"
has "...and migration step 01's check passes" "$(grep -c 'catalog index' "$I/AGENTS.md")" 2

echo "t_decline_remembered"
printf '# Agents\n%s\n' "$O3" > "$I/AGENTS.md"
B="$(git -C "$I" status --porcelain)"
for i in 1 2; do D="$(cd "$I" && bash scripts/status.sh --decline agents-tier3 2>&1)"; same "decline $i: exit 0" 0 $?; done
has "it names the file" "$D" "/status-declined"
same "recorded once" agents-tier3 "$(cat "${D##*from }")"
run_status "$I"; hasnt "declined: no suggestion" "$OUT" "names whole index files"
same "nothing written in the project" "$B" "$(git -C "$I" status --porcelain)"
( cd "$I" && bash scripts/status.sh --decline other >/dev/null 2>&1 ); same "another name: usage" 2 $?
( cd "$I" && bash scripts/status.sh --declin >/dev/null 2>&1 ); same "another option: usage" 2 $?

echo "t_declined_steps_shown"
I="$WORK/steps"
( cd "$I" && bash scripts/sumela-migrate.sh record 0.20.0-01 declined && bash scripts/sumela-migrate.sh record 0.20.0-02 declined ) > "$WORK/rec.out" 2>&1
run_status "$I"; U="$(row "$OUT" "Upgrade")"
has "nothing pending" "$U" "ok        no pending migration steps"
has "the declined steps are named" "$U" "info      2 migration step(s) declined (0 repo, 2 developer); they can still be run — see: bash scripts/sumela-migrate.sh plan"
same "declined steps: exit 0" 0 "$RC"

echo "t_plugins_set_up_on_this_machine"
I="$WORK/plug"; mkinstall "$I"
mkdir -p "$I/.sumela/memory-plugins/graphify-code-graph" "$I/.sumela/memory-plugins/qdrant-session-memory"
printf 'x\n' | tee "$I/.sumela/memory-plugins/graphify-code-graph/README.md" > "$I/.sumela/memory-plugins/qdrant-session-memory/README.md"
git -C "$I" add -A && git -C "$I" -c commit.gpgsign=false commit -qm plugins
run_status "$I"
same "vendored only: not set up" "  info      files only, not set up on this machine (optional): graphify-code-graph qdrant-session-memory — to set one up: bash scripts/setup-memory.sh --plugins <name>" "$(row "$OUT" "Memory plugins")"
mkdir -p "$I/.sumela/_migration"; printf 'localhost:6333\tslug\n' > "$I/.sumela/_migration/.migrated"
git -C "$I" worktree add -q "$WORK/plug-wt" -b other
for d in "$I" "$WORK/plug-wt"; do
  run_status "$d"; P="$(row "$OUT" "Memory plugins")"
  has "qdrant reached (${d##*/}): set up" "$P" "info      set up on this machine: qdrant-session-memory"
  has "graphify without a graph (${d##*/}): not" "$P" "(optional): graphify-code-graph — "
done
if mkdir "$I/.sumela/memory-plugins/$(printf 'x\033[31m\ny')" 2>/dev/null; then
  run_status "$I"; P="$(row "$OUT" "Memory plugins")"
  same "a plugin directory's name is sanitized" "  info      present: x?31m?y" "$(printf '%s\n' "$P" | tail -1)"
else echo "  SKIP  no control characters in file names here"; fi

echo ""
echo "test_status_rows: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
