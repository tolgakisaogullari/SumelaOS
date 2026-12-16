# shellcheck shell=bash
# sumela-gitignore.sh — emit the SumelaOS-managed .gitignore patterns.
#
# The patterns themselves live in the language-agnostic single source
# `sumela-gitignore.list` (next to this file); this just reads it (stripping comments
# and blanks). Sourced by scripts/setup.sh (seed on install) and scripts/update.sh
# (reconcile on upgrade); the PowerShell setup/update read the same .list directly.
# The bug this fixes: a new managed entry reaching fresh installs but silently missing
# on the update path, because the list used to live only inside setup.sh.
#
# --- Hand-off guard (v0.20.0+) -------------------------------------------------------------
# A pre-0.20 update.sh sources this file from the NEW release clone in its reconcile_gitignore,
# before its version gate, and that updater overwrites forked files on an empty answer. Hand the
# run to this release's updater in --plan mode before the old one writes anything. The caller is
# known by that function (FUNCNAME in bash, funcstack in zsh), else by its name ($0 differs when
# it runs through a link or from stdin); setup.sh has neither, and the new updater exports
# SUMELA_UPDATER_SCHEMA first. The run exits 2 (only the plan was written), and the old updater's
# own clone goes unless the plan needs it. SUMELA_UPDATER_HANDOFF=1 tells the release's updater that
# this run is a hand-off, so its plan points at the upgrade procedure instead of --apply-plan. No
# backslash continuations and a " #" at every line end: in a CRLF copy the CR falls into a comment,
# so the guard still parses instead of failing open.
if [ -z "${SUMELA_UPDATER_SCHEMA:-}" ] && [ -n "${SRC:-}" ] && [ -n "${ROOT:-}" ] && #
   [ -f "$SRC/scripts/update.sh" ] && #
   { [ "${FUNCNAME[1]:-}" = reconcile_gitignore ] || [ "${funcstack[2]:-}" = reconcile_gitignore ] || #
     [ "${0##*[/\\]}" = update.sh ]; }; then #
  printf '%s\n' "sumela: this release must be installed by its own updater; running it in plan mode (only .sumela/.upgrade/ is written; nothing is installed)." >&2 #
  cd "$ROOT" || exit 1 #
  _sumela_handoff='SUMELA_UPDATER_HANDOFF=1 bash "$1/scripts/update.sh" --source "$1" --plan; rc=$?' #
  _sumela_handoff="$_sumela_handoff"'; if [ "$rc" -eq 0 ]; then echo "sumela: nothing was installed; only the plan in .sumela/.upgrade/ was written (exit 2)." >&2; exit 2; fi' #
  _sumela_handoff="$_sumela_handoff"'; if [ -n "$2" ] && [ "$2" = "$1" ]; then rm -rf -- "$2"; fi; exit "$rc"' #
  exec bash -c "$_sumela_handoff" sumela-handoff "$SRC" "${CLONE_TMP:-}" #
fi #

# Capture this file's directory AT SOURCE TIME — BASH_SOURCE[0] is only reliably this
# file here at the top level (inside the function it may resolve to the caller / $0).
_SUMELA_GI_DIR="$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd)"

sumela_gitignore_lines() {
  local list="${_SUMELA_GI_DIR:-.}/sumela-gitignore.list"
  [ -f "$list" ] || return 0
  # Strip CRLF defensively (a contributor may save the list on Windows) so the
  # emitted pattern matches a LF .gitignore exactly under grep -qxF.
  tr -d '\r' < "$list" | grep -vE '^[[:space:]]*(#|$)'
}
