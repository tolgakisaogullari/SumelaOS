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
#                      force; refuses, changing nothing, while the wiki has staged changes or
#                      unmerged entries, or a file it would rewrite differs from its index entry.
#                      lib/wiki-eol.sh documents both in full.
#   The others are documented in their modules. A subcommand this version of the tool does not
#   have yet exits 3 and names the release that ships it.
#
# What every subcommand shares (lib/wiki-common.sh documents it in full):
#   - The install read is the nearest directory at or above -C <dir> (or the working directory)
#     that holds .sumela/, within the git work tree that directory is in: a linked worktree
#     nested in the main checkout never reads the main checkout's install. Paths are physical
#     (symbolic links resolved) in both twins. The wiki is $WIKI_PATH (default
#     docs/second-brain/wiki) and the session summaries $SUMELA_SUMMARIES_DIR (default
#     <wiki>/session-summaries), both relative to that install; a \ in them reads as /.
#   - Runtime state goes to .sumela/.wiki/ of that worktree (gitignored); notices go to the
#     developer's state directory (scripts/lib/sumela-state.sh) and to stderr.
#   - Output caps come from scripts/lib/sumela-context-budgets.tsv beside this tool's install,
#     with the consumer-owned .sumela/context-budgets.local.tsv of the install read. A row marked
#     overridable=no (the digest, current state) refuses an override, with a notice.
#   - Every reader strips a trailing CR; every writer writes LF through a temporary file created
#     exclusively beside its target and a rename, then reads its artifact back [RU-C3]. The
#     tool's own git calls run no hook. Nothing touches the network.
#
# Exit: 0 ok; 1 internal error, printed as one line "sumela-wiki: <sub> failed to run (<reason>)";
#       2 usage (no or unknown subcommand, unknown option, bad arguments); 3 precondition refused
#       (no install, not a git work tree, a dirty wiki, a subcommand this version does not have
#       yet), nothing changed. A subcommand may narrow this in its own documentation (lint exits
#       0 on an internal error). When bash itself stops the run (an unset variable under set -u,
#       for example), its own message comes first and the exit trap still ends the output with the
#       one-line form, best effort [R1-16 review]. An error bash only reports and survives (an
#       arithmetic error such as a division by zero in a module ends the module with status 1)
#       leaves bash's message alone. Cut short by INT, TERM or HUP: 130, 143 or 129, after the
#       temporary files are removed.
#
# Internal option (sumela-wiki.ps1 uses it; not for people):
#   --argv-file <file>  the rest of the command line, [-C <dir>] <subcommand> <argument>...,
#                       read from <file> as NUL-terminated UTF-8 strings instead. A Windows
#                       command line cannot carry every argument to Git Bash intact (quotes,
#                       backslashes, empty arguments); a file can. The caller creates and removes it.
#
# Adding a subcommand (R1-17 onward): create lib/wiki-<module>.sh defining wiki_<module>_main,
# which receives the subcommand's arguments after WIKI_* are set (lib/wiki-common.sh) and
# returns the exit code; and, for a twin, lib/wiki-<module>.ps1 defining Invoke-Wiki<Module>
# (sumela-wiki.ps1 says how). A module leaves through return or the exits of lib/wiki-common.sh
# (usage_error, refuse, internal_error), never a bare exit: the exit trap would take that for
# bash stopping. The table below already names every subcommand and its module; edit it only
# when a subcommand moves to another release. Keep this file bash 3.2 compatible.
# -----------------------------------------------------------------------------
set -u
unset CDPATH    # a CDPATH entry would redirect a relative -C (and make cd print the directory)

# <subcommand>:<module, lib/wiki-<module>.sh>:<the SumelaOS release that ships it>
WIKI_SUBCOMMANDS="digest:digest:0.20.1 bases:bases:0.20.1 catalog:catalog:0.20.1 search:search:0.20.1 entry:entry:0.20.1 lint:lint:0.20.1 task:task:0.20.1 team:team:0.20.1 eol:eol:0.20.1 review-tree:reviewtree:0.20.1 compact:compact:0.20.2 resolve-legacy:legacy:0.20.2"

WIKI_EXITING=false WIKI_SUB="" RT="" WIKI_TMP=""
# The exit trap: the temporary files go; an exit nothing announced gets the one-line error.
wiki_on_exit() {
  local rc=$?
  [ -n "$WIKI_TMP" ] && rm -f -- "$WIKI_TMP"
  if [ -n "$RT" ] && [ -d "$RT" ]; then
    # a job in the background ignores INT and can still write there while it is removed: once it ended, again
    rm -rf -- "$RT" 2>/dev/null
    [ ! -d "$RT" ] || { wait; rm -rf -- "$RT"; }
  fi
  if [ "$rc" -ne 0 ] && [ "$WIKI_EXITING" != true ]; then
    printf 'sumela-wiki: %s failed to run (bash stopped with exit %s; its message, if any, is above)\n' "${WIKI_SUB:-sumela-wiki}" "$rc" >&2
  fi
}
trap wiki_on_exit EXIT
trap 'WIKI_EXITING=true; exit 129' HUP
trap 'WIKI_EXITING=true; exit 130' INT
trap 'WIKI_EXITING=true; exit 143' TERM

wiki_usage() {
  echo "usage: sumela-wiki [-C <dir>] <subcommand> [<argument>...]"
  echo "subcommands: digest bases catalog search entry lint task team eol review-tree compact resolve-legacy"
  echo "the header of sumela-wiki.sh documents them, their exit codes and the environment"
}
wiki_usage_exit() {
  printf 'sumela-wiki: %s\n' "$(printf '%s' "$1" | LC_ALL=C tr '\000-\037\177' '?')" >&2
  wiki_usage >&2; WIKI_EXITING=true; exit 2
}

if [ "${1:-}" = --argv-file ]; then
  [ $# -eq 2 ] && [ -f "$2" ] || wiki_usage_exit "--argv-file needs one existing file (an internal option)"
  argv=() a=""
  while IFS= read -r -d '' a || [ -n "$a" ]; do argv[${#argv[@]}]="$a"; a=""; done < "$2"
  set -- ${argv[@]+"${argv[@]}"}
fi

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

wiki_start_fail() { printf 'sumela-wiki: %s failed to run (%s)\n' "$WIKI_SUB" "$1" >&2; WIKI_EXITING=true; exit 1; }
# On Windows a path is spelled as the PowerShell twin and git spell it, D:/a/b: Git Bash's own `pwd -W`
# prints that form (no process), it works in both shells, and the twins' output stays the same. TMPDIR can
# arrive with backslashes there, which awk -v would read as escapes. Git Bash's OSTYPE is msys, or cygwin
# in newer releases; Cygwin's own bash has no -W and keeps its form.
WIKI_PWD=-P
case "${OSTYPE:-}" in msys*|cygwin*)
  pwd -W > /dev/null 2>&1 && WIKI_PWD=-W
  case "${TMPDIR:-}" in *\\*) TMPDIR="${TMPDIR//\\//}"; export TMPDIR ;; esac ;;
esac
case "${BASH_SOURCE[0]}" in */*) WIKI_TOOL_DIR="${BASH_SOURCE[0]%/*}" ;; *) WIKI_TOOL_DIR=. ;; esac
WIKI_TOOL_DIR="$(cd -P -- "${WIKI_TOOL_DIR:-/}" && pwd "$WIKI_PWD")" && [ -n "$WIKI_TOOL_DIR" ] ||
  wiki_start_fail "cannot find the directory of ${BASH_SOURCE[0]}"
WIKI_TOOL="$WIKI_TOOL_DIR/sumela-wiki.sh"
WIKI_TOOL_ROOT="${WIKI_TOOL_DIR%/*/*/*/*}"            # .sumela/skills/using-second-brain/scripts
[ -n "$WIKI_TOOL_ROOT" ] && [ "$WIKI_TOOL_ROOT" != "$WIKI_TOOL_DIR" ] ||
  wiki_start_fail "cannot find the install of $WIKI_TOOL"
[ -f "$WIKI_TOOL_DIR/lib/wiki-common.sh" ] || wiki_start_fail "lib/wiki-common.sh is missing beside $WIKI_TOOL"
# shellcheck source=lib/wiki-common.sh
. "$WIKI_TOOL_DIR/lib/wiki-common.sh" || wiki_start_fail "lib/wiki-common.sh cannot be read"

WIKI_MODULE_FILE="$WIKI_TOOL_DIR/lib/wiki-$WIKI_MODULE.sh"
if [ ! -f "$WIKI_MODULE_FILE" ]; then
  # Not built yet in this version, or missing from an install whose version has it.
  have=""
  if wiki_regular_file "$WIKI_TOOL_ROOT/.sumela/VERSION"; then
    IFS= read -r have < "$WIKI_TOOL_ROOT/.sumela/VERSION" || [ -n "$have" ] || have=""
    have="${have%$'\r'}"; have="${have#$'\357\273\277'}"      # as PowerShell reads it: a BOM dropped [R1-16 review]
  fi
  if [ -n "$have" ] && WIKI_HAVE="$have" WIKI_SHIPS="$WIKI_SHIPS" LC_ALL=C awk -v BINMODE=3 'BEGIN {
       a = ENVIRON["WIKI_HAVE"]; b = ENVIRON["WIKI_SHIPS"]
       if (a !~ /^[0-9]+\.[0-9]+\.[0-9]+/) exit 1
       split(a, x, "."); split(b, y, ".")
       for (k = 1; k <= 3; k++) { if (x[k] + 0 > y[k] + 0) exit 0; if (x[k] + 0 < y[k] + 0) exit 1 }
       exit 0 }'; then
    internal_error "lib/wiki-$WIKI_MODULE.sh is missing from this install of SumelaOS $(wiki_safe "$have")"
  fi
  [ -n "$have" ] || have="of unknown version"
  refuse "$WIKI_SUB is not in this version of the tool (SumelaOS $(wiki_safe "$have")); it ships with SumelaOS $WIKI_SHIPS. Nothing was done."
fi
# shellcheck source=/dev/null
. "$WIKI_MODULE_FILE" || internal_error "lib/wiki-$WIKI_MODULE.sh cannot be read"
command -v "wiki_${WIKI_MODULE}_main" >/dev/null 2>&1 || internal_error "lib/wiki-$WIKI_MODULE.sh defines no wiki_${WIKI_MODULE}_main"
wiki_anchor "$WIKI_C"
"wiki_${WIKI_MODULE}_main" "$@"
wiki_rc=$?
WIKI_EXITING=true
exit "$wiki_rc"
