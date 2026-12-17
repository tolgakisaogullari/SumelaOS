#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# sumela-wiki.sh - the second brain's one tool (SumelaOS 0.20.1+): bounded reads of the wiki that
# parse structure only, and its few writes, each read back. Twin: sumela-wiki.ps1, with the same
# subcommands, output and exit codes; there, a subcommand that changes files runs this file
# through Git Bash.
#
# Usage:  bash <path>/sumela-wiki.sh [-C <dir>] <subcommand> [<argument>...]
#         bash <path>/sumela-wiki.sh --help
#
#   -C <dir>  read the install at or above <dir> (another worktree, another checkout) instead of
#             the one at or above the working directory [RQ-07]. Once a session leaves the main
#             checkout, skills call this file by the absolute path of the main checkout's copy,
#             which the digest header prints: a worktree of a branch cut before the upgrade has
#             no copy of its own [RT-10]. The install read is always the -C one (or the working
#             directory's), never the one this file sits in.
#
# Subcommands (SumelaOS release that ships each):
#   digest, bases, catalog, search, entry, lint, task, team, eol, review-tree   0.20.1
#   compact, resolve-legacy                                                    0.20.2
#   eol --check        prints crlf=<n>: the tracked files under the wiki checked out with CRLF
#                      line ends. Changes nothing.
#   eol --recheckout   checks those files out again from the index, through the eol rules in
#                      force; refuses, changing nothing, unless `git status --porcelain -- <wiki>`
#                      is empty. lib/wiki-eol.sh documents both in full.
#   The others are documented in their modules. A subcommand this version of the tool does not
#   have yet exits 3 and names the release that ships it.
#
# What every subcommand shares (lib/wiki-common.sh documents it in full):
#   - The install read is the nearest directory at or above -C <dir> (or the working directory)
#     that holds .sumela/. The wiki is $WIKI_PATH (default docs/second-brain/wiki) and the
#     session summaries $SUMELA_SUMMARIES_DIR (default <wiki>/session-summaries), both relative
#     to that install.
#   - Runtime state goes to .sumela/.wiki/ of that worktree (gitignored); notices go to the
#     developer's state directory (scripts/lib/sumela-state.sh) and to stderr.
#   - Output caps come from scripts/lib/sumela-context-budgets.tsv beside this tool's install,
#     with the consumer-owned .sumela/context-budgets.local.tsv of the install read. A row marked
#     overridable=no (the digest, current state) refuses an override, with a notice.
#   - Every reader strips a trailing CR; every writer writes LF through a temporary file and a
#     rename, then reads its artifact back [RU-C3]. Nothing touches the network.
#
# Exit: 0 ok; 1 internal error, printed as one line "sumela-wiki: <sub> failed to run (<reason>)";
#       2 usage (no or unknown subcommand, unknown option, bad arguments); 3 precondition refused
#       (no install, not a git work tree, a dirty wiki, a subcommand this version does not have
#       yet), nothing changed. A subcommand may narrow this in its own documentation (lint exits
#       0 on an internal error).
#
# Adding a subcommand (R1-17 onward): create lib/wiki-<module>.sh defining wiki_<module>_main,
# which receives the subcommand's arguments after WIKI_* are set (lib/wiki-common.sh) and
# returns the exit code; and, for a twin, lib/wiki-<module>.ps1 defining Invoke-Wiki<Module>
# (sumela-wiki.ps1 says how). The table below already names every subcommand and its module;
# edit it only when a subcommand moves to another release. Keep this file bash 3.2 compatible.
# -----------------------------------------------------------------------------
set -u

# <subcommand>:<module, lib/wiki-<module>.sh>:<the SumelaOS release that ships it>
WIKI_SUBCOMMANDS="digest:digest:0.20.1 bases:bases:0.20.1 catalog:catalog:0.20.1 search:search:0.20.1 entry:entry:0.20.1 lint:lint:0.20.1 task:task:0.20.1 team:team:0.20.1 eol:eol:0.20.1 review-tree:reviewtree:0.20.1 compact:compact:0.20.2 resolve-legacy:legacy:0.20.2"

wiki_usage() {
  echo "usage: sumela-wiki [-C <dir>] <subcommand> [<argument>...]"
  echo "subcommands: digest bases catalog search entry lint task team eol review-tree compact resolve-legacy"
  echo "the header of sumela-wiki.sh documents them, their exit codes and the environment"
}
wiki_usage_exit() { printf 'sumela-wiki: %s\n' "$1" >&2; wiki_usage >&2; exit 2; }

WIKI_C="" have_c=false
while [ $# -gt 0 ]; do
  case "$1" in
    -C)
      [ "$have_c" = false ] || wiki_usage_exit "-C is given twice"
      [ $# -ge 2 ] && [ -n "$2" ] || wiki_usage_exit "-C needs a directory"
      WIKI_C="$2"; have_c=true; shift 2 ;;
    -h|--help|help) wiki_usage; exit 0 ;;
    -*) wiki_usage_exit "unknown option '$1'" ;;
    *) break ;;
  esac
done
[ $# -gt 0 ] || wiki_usage_exit "no subcommand"
WIKI_SUB="$1"; shift

WIKI_SPEC=""
for spec in $WIKI_SUBCOMMANDS; do
  [ "${spec%%:*}" = "$WIKI_SUB" ] && { WIKI_SPEC="$spec"; break; }
done
[ -n "$WIKI_SPEC" ] || wiki_usage_exit "unknown subcommand '$WIKI_SUB'"
WIKI_MODULE="${WIKI_SPEC#*:}"; WIKI_MODULE="${WIKI_MODULE%%:*}"
WIKI_SHIPS="${WIKI_SPEC##*:}"

WIKI_TOOL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)" ||
  { printf 'sumela-wiki: %s failed to run (cannot find the directory of %s)\n' "$WIKI_SUB" "${BASH_SOURCE[0]}" >&2; exit 1; }
WIKI_TOOL="$WIKI_TOOL_DIR/sumela-wiki.sh"
WIKI_TOOL_ROOT="$(cd "$WIKI_TOOL_DIR/../../../.." && pwd -P)" ||
  { printf 'sumela-wiki: %s failed to run (cannot find the install of %s)\n' "$WIKI_SUB" "$WIKI_TOOL" >&2; exit 1; }
if [ ! -f "$WIKI_TOOL_DIR/lib/wiki-common.sh" ]; then
  printf 'sumela-wiki: %s failed to run (lib/wiki-common.sh is missing beside %s)\n' "$WIKI_SUB" "$WIKI_TOOL" >&2; exit 1
fi
# shellcheck source=lib/wiki-common.sh
. "$WIKI_TOOL_DIR/lib/wiki-common.sh" ||
  { printf 'sumela-wiki: %s failed to run (lib/wiki-common.sh cannot be read)\n' "$WIKI_SUB" >&2; exit 1; }
trap '[ -n "$RT" ] && [ -d "$RT" ] && rm -rf -- "$RT"' EXIT

WIKI_MODULE_FILE="$WIKI_TOOL_DIR/lib/wiki-$WIKI_MODULE.sh"
if [ ! -f "$WIKI_MODULE_FILE" ]; then
  # Not built yet in this version, or missing from an install whose version has it.
  have=""
  if [ -f "$WIKI_TOOL_ROOT/.sumela/VERSION" ]; then have="$(LC_ALL=C tr -d '\r\n' < "$WIKI_TOOL_ROOT/.sumela/VERSION")" || have=""; fi
  if [ -n "$have" ] && LC_ALL=C awk -v a="$have" -v b="$WIKI_SHIPS" 'BEGIN {
       if (a !~ /^[0-9]+\.[0-9]+\.[0-9]+/) exit 1
       split(a, x, "."); split(b, y, ".")
       for (k = 1; k <= 3; k++) { if (x[k] + 0 > y[k] + 0) exit 0; if (x[k] + 0 < y[k] + 0) exit 1 }
       exit 0 }'; then
    internal_error "lib/wiki-$WIKI_MODULE.sh is missing from this install of SumelaOS $have"
  fi
  wiki_err "$WIKI_SUB is not in this version of the tool (SumelaOS ${have:-of unknown version}); it ships with SumelaOS $WIKI_SHIPS. Nothing was done."
  exit 3
fi
# shellcheck source=/dev/null
. "$WIKI_MODULE_FILE" || internal_error "lib/wiki-$WIKI_MODULE.sh cannot be read"
command -v "wiki_${WIKI_MODULE}_main" >/dev/null 2>&1 || internal_error "lib/wiki-$WIKI_MODULE.sh defines no wiki_${WIKI_MODULE}_main"
wiki_anchor "$WIKI_C"
"wiki_${WIKI_MODULE}_main" "$@"
exit $?
