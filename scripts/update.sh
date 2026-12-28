#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# update.sh — refresh the SumelaOS framework CORE in an adopting project, WITHOUT
# touching the project's OVERLAY, and without ever overwriting a locally modified
# ("forked") CORE file unless you decide so (v0.20.0+).
#
# CORE (refreshed by a three-way merge, see below):
#   .sumela/sumela-prompt.md, .sumela/skills/, .sumela/git-hooks/,
#   universal rules (engineering_philosophy, identity_and_behavior,
#   architecture_patterns, audit_and_output, security_protocol,
#   git_workflow_mandatory_review_protocol, self_improvement_protocol),
#   docs/second-brain/template/ (incl. template/wiki/_SCHEMA.md),
#   .sumela/memory-plugins/<plugin>/ (only plugins already installed),
#   scripts/*, .sumela/VERSION
#   Plus a DERIVED file: the live docs/second-brain/wiki/_SCHEMA.md is merged against the
#   template like any CORE file, so your own edits to it survive.
#
# OVERLAY (never touched): AGENTS.md, .sumela/RULE_REGISTRY.md,
#   .sumela/SKILL_REGISTRY.md, stack rules (backend/frontend/mobile_standards,
#   operational_excellence_maintenance), docs/second-brain/wiki/* (except the
#   derived _SCHEMA.md above),
#   .sumela/local.md, .gitignore, .gitattributes, IDE pointers, CODEOWNERS, CI workflow.
#
# How each CORE file is decided. Three trees are read from git, never from a working tree, and a
# tree that cannot be read in full is never used:
#   THEIRS  the new release: the source's release tag v<version>, or, from a full clone checked out
#           (detached) at it, an annotated release candidate v<version>-rc.<n> (a canary; never
#           chosen by the updater itself);
#   BASE    upstream at the installed version: the provenance record's upstream_commit
#           (.sumela/.last-update.json), else the tag v<installed>. It counts only when its own
#           .sumela/VERSION is the installed version;
#   LOCAL   your file. Right after an older updater overwrote files and stamped VERSION without
#           a commit (the "self-heal"), HEAD's copy is LOCAL wherever the working copy is a version
#           upstream committed (what that updater wrote). A working copy with changes of yours stays
#           LOCAL; where it may also hold that updater's write, its row waits for your decision, with
#           HEAD's copy in .sumela/.upgrade/<path>.head, in this run and every later one.
# A line-ending difference never counts as a change.
#   add, readd   LOCAL is absent (readd: you deleted it)         -> upstream's file; a file you
#                                                                    deleted comes back only on your
#                                                                    yes in a terminal
#   apply        LOCAL = BASE: nothing of yours to lose           -> upstream's file
#   keep         upstream did not change the file                 -> yours, untouched
#   merge        both changed, `git merge-file` is clean and the release's merge pins
#                (scripts/lib/sumela-merge-pins/) hold             -> the merge: your lines stay
#   conflict     the changes overlap, or the merge breaks a pin   -> yours; the merge is in
#                                                                    .sumela/.upgrade/<path>.merge
#   collision    yours sits at a path upstream newly ships        -> yours; upstream's copy is in
#                                                                    .sumela/.upgrade/<path>.theirs
#   review       no valid BASE, a binary file, an ambiguous base  -> as for collision
#                tag, a merge error, a working copy changed after an older updater wrote it
#   remove, keep-removed, carry   a path scripts/lib/sumela-removed-files.list retires: removed
#                only when LOCAL = BASE, otherwise kept; when a successor is named, your hunks go
#                to .sumela/.upgrade/<path>.carry, to move into the successor
#   schema       the live _SCHEMA.md, when it is still the installed template: the new template
#   floor        an updater (scripts/update.sh, update.ps1) older than v0.20.0 is never installed
# conflict, collision, review and carry rows wait for YOUR decision. In a terminal the updater
# asks; --yes and an unanswered prompt decide nothing, and never take upstream's copy of a fork.
# VERSION is stamped only when no row waits; until then the record says partial_upgrade and a
# plain re-run resumes. Installed and merged files take the release's git mode (a merged hook
# stays executable), and a file already identical to the release's regains its executable bit;
# kept files keep yours.
#
# Usage:
#   bash scripts/update.sh                 # clone the newest release tag from --repo and refresh
#   bash scripts/update.sh --source <dir>  # use a local framework git checkout (no clone)
#   bash scripts/update.sh --dry-run       # show what would happen; write nothing anywhere
#   bash scripts/update.sh --yes           # apply what needs no decision, without prompts
#   bash scripts/update.sh --help          # print this usage (-h), wherever it stands; nothing else runs
#   bash scripts/update.sh --force         # run even if versions match
#   --rollback-to <X.Y.Z>                  # install that older release, BASE being the installed
#                                          # one; an updater older than v0.20.0 is never installed
#   --allow-dirty-source                   # maintainer tests only: accept a --source with
#                                          # uncommitted CORE changes (they are never installed)
#   --allow-untagged-source                # maintainer tests only: accept a --source whose HEAD
#                                          # is not a release tag (that commit is then installed)
# scripts/update.ps1 takes the same options as PowerShell parameters (-SourceDir, -Plan, ...) and
# runs this file through Git Bash; the commands a run prints to run next then take its form. A
# relative --source is taken from where you run the updater.
#
# Agent mode (an agent's shell has no terminal). A run without a terminal, --yes or --dry-run is
# --plan, and exits 2.
#   --plan                 a dry run: writes .sumela/.upgrade/plan.tsv and the previews, prints a
#                          summary of at most 2 KB. Refused (exit 5) when the first configured base
#                          (git config sumela.baseRefs, else origin/HEAD) is above the installed version
#                          and got there after this branch forked from it, or got the migration
#                          procedure's upgrade (a ledger .sumela/migrations-applied/*@<its version>)
#                          after that (merge it instead)
#   --plan-check           "plan ok: <counts>" while the plan still holds for this tree and source
#   --apply-plan [--without schema,gitignore,readd]
#                          applies exactly the plan; --without declines whole classes
#   --resolve <path> --take merged|local|theirs|keep|drop [--confirm-path <path>]
#                          settles one row that waits: theirs and drop need --confirm-path <path>,
#                          keep and drop settle a carry row. The last one stamps VERSION. Refused
#                          (exit 2) when the files the run wrote no longer hold the upgrade
#   --status               upgrade complete <v> | partial upgrade <v>: <n> unresolved | no v2 record
#   --verify-applied       kept files are as they were (or as you decided), merged files still hold
#                          your lines, and every file the plan installed or removed still is
#   --stage                git add -A exactly the paths the runs since the last commit wrote
#   --undo-plan            before that commit: puts each of those paths, and its index entry, back
#                          as it was; a file you changed after the run goes to .sumela/.upgrade/undone/
#   --recover-forks [--from <commit>]
#                          forks an older updater overwrote and committed: a plan that merges them
#                          back from the parent of the commit that changed VERSION (or <commit>);
#                          the live _SCHEMA.md too, over which it copied the template
# .sumela/.upgrade/ ignores itself (its .gitignore holds "*"). plan.tsv: "# <key> <value>" lines,
# one row per file "action<TAB>path<TAB>local_blob<TAB>theirs_blob<TAB>added<TAB>removed" in apply
# order (added/removed: the lines the row changes in your file; for a row that waits, against
# upstream's copy), then "# fingerprint <hash>". The previews (.merged, .theirs, .head) are
# read-only: a re-plan rewrites them; edit only a .merge. local-lines.tsv: the lines of yours each
# merge keeps. applied.tsv: every path written since the last commit (outside git: since the last
# finished run), "tracked" (its bytes before are in undo/), "created", or "state" (the record, never
# staged), each with its index entry before the run, and a "wrote" row with what each write left.
# unresolved.tsv: the rows that wait, tied to the plan they came from; decisions.tsv: what you
# decided. The outgoing scripts/update.{sh,ps1} is kept as .sumela/.upgrade/scripts/update.*.bak.
# --apply-plan writes nothing outside the install: it never migrates the Qdrant memory collections
# (an interactive or --yes run does). No step is needed for them: each developer's next pull or
# checkout (the post-merge and post-checkout hooks) migrates that developer's local collections once;
# when that plugin ran on this machine (.sumela/_migration/), the plan says so and names the command.
#
# Exit: 0 updated, already current, --dry-run, or a check that passed;
#       1 error (usage, no install, bad, dirty, untagged or older source, clone failure, a tree
#         that cannot be read in full, a failed write);
#       2 no terminal: only the plan was written; --resolve refused the decision;
#       3 partial upgrade: file(s) wait for a decision and VERSION is unchanged; --verify-applied
#         or --recover-forks found rows that need you;
#       4 --plan-check or --apply-plan: no plan, or the tree or the source changed since --plan;
#       5 --plan: the base already has this release (merge it instead);
#       6 re-run pending: this run installed a new scripts/update.sh, which must finish the
#         upgrade (VERSION is unchanged; run the command printed last).
# -----------------------------------------------------------------------------
set -uo pipefail
# A hook's git layout is not this install's: every git call below names its repository.
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_PREFIX
# The release's scripts/lib/sumela-gitignore.sh hands a pre-0.20 updater's run to the release's
# own updater; this updater says what it is before it sources that library [RU-C2].
export SUMELA_UPDATER_SCHEMA=2

REPO_URL_DEFAULT="https://github.com/tolgakisaogullari/SumelaOS.git"
SOURCE_DIR=""
REPO_URL="$REPO_URL_DEFAULT"
REPO_GIVEN=false
DRY_RUN=false
ASSUME_YES=false
FORCE=false
ALLOW_DIRTY_SOURCE=false
ALLOW_UNTAGGED_SOURCE=false
MODE="" NO_TTY=false WITHOUT="" RESOLVE_PATH="" TAKE="" CONFIRM_PATH="" ROLLBACK_TO="" FROM_COMMIT=""

usage_err() { echo "$1" >&2; exit 1; }
need_value() { [ "$2" -ge 2 ] || usage_err "$1 needs a value"; }
set_mode() { [ -z "$MODE" ] || [ "$MODE" = "$1" ] || usage_err "--$MODE and --$1 exclude each other"; MODE="$1"; }
# The running file, not the install's (possibly older) copy: its usage is the header above.
UPDATER_SELF="${BASH_SOURCE[0]:-$0}"
print_usage() {  # the header of the running file, from "# Usage:" to its closing ruler, "# " stripped
  local u=""
  [ -n "$UPDATER_SELF" ] && [ -f "$UPDATER_SELF" ] &&
    u="$(tr -d '\r' < "$UPDATER_SELF" 2>/dev/null | LC_ALL=C awk '/^# Usage:/ { p = 1 } p && /^# -----/ { exit } p { sub(/^# ?/, ""); print }')"
  if [ -n "$u" ]; then printf '%s\n' "$u"; else echo "usage: see the header of scripts/update.sh"; fi
}
for _a in "$@"; do case "$_a" in -h|--help) print_usage; exit 0 ;; esac; done
while [[ $# -gt 0 ]]; do
  case "$1" in
    --source) need_value "$1" $#; SOURCE_DIR="$2"; shift 2 ;;
    --repo)   need_value "$1" $#; REPO_URL="$2"; REPO_GIVEN=true; shift 2 ;;
    --dry-run) DRY_RUN=true; shift ;;
    --yes|-y)  ASSUME_YES=true; shift ;;
    --force)  FORCE=true; shift ;;
    --plan|--plan-check|--apply-plan|--status|--undo-plan|--verify-applied|--stage|--recover-forks)
      set_mode "${1#--}"; shift ;;
    --resolve) need_value "$1" $#; set_mode resolve; RESOLVE_PATH="$2"; shift 2 ;;
    --take)    need_value "$1" $#; TAKE="$2"; shift 2 ;;
    --confirm-path) need_value "$1" $#; CONFIRM_PATH="$2"; shift 2 ;;
    --without) need_value "$1" $#; WITHOUT="$2"; shift 2 ;;
    --rollback-to) need_value "$1" $#; ROLLBACK_TO="$2"; shift 2 ;;
    --from)    need_value "$1" $#; FROM_COMMIT="$2"; shift 2 ;;
    --allow-dirty-source) ALLOW_DIRTY_SOURCE=true; shift ;;         # maintainer tests only [RU-I8]
    --allow-untagged-source) ALLOW_UNTAGGED_SOURCE=true; shift ;;   # maintainer tests only [RU-I6]
    *) usage_err "Unknown option: $1 (bash $(printf '%q' "$UPDATER_SELF") --help lists the options)" ;;
  esac
done
[ -z "$WITHOUT" ] || [ "$MODE" = apply-plan ] || usage_err "--without goes with --apply-plan"
WITHOUT="$(printf '%s' "$WITHOUT" | tr ',' ' ')"
for _w in $WITHOUT; do
  case "$_w" in schema|gitignore|readd) ;; *) usage_err "--without takes schema, gitignore and readd, not '$_w'" ;; esac
done
if [ "$MODE" = resolve ]; then
  case "$TAKE" in merged|local|theirs|keep|drop) ;; *) usage_err "--resolve <path> needs --take merged|local|theirs|keep|drop" ;; esac
elif [ -n "$TAKE$CONFIRM_PATH" ]; then usage_err "--take and --confirm-path go with --resolve"; fi
[ -z "$FROM_COMMIT" ] || [ "$MODE" = recover-forks ] || usage_err "--from goes with --recover-forks"
if [ -n "$ROLLBACK_TO" ]; then
  [[ "$ROLLBACK_TO" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || usage_err "--rollback-to takes a release version (X.Y.Z), not '$ROLLBACK_TO'"
  case "$MODE" in ''|plan|plan-check|apply-plan) ;; *) usage_err "--rollback-to does not go with --$MODE" ;; esac
fi
if [ -n "$MODE" ]; then
  [ "$DRY_RUN" != true ] || usage_err "--dry-run does not go with --$MODE (--plan is agent mode's dry run)"
  [ "$ASSUME_YES" != true ] || usage_err "--yes does not go with --$MODE"
fi
# An agent's shell has no terminal: every read returns EOF, and EOF used to mean "apply all".
if [ -z "$MODE" ] && [ "$ASSUME_YES" != true ] && [ "$DRY_RUN" != true ] && [ ! -t 0 ]; then MODE=plan; NO_TTY=true; fi

if command -v tput &>/dev/null && [ -t 1 ]; then
  GREEN=$(tput setaf 2) RED=$(tput setaf 1) YELLOW=$(tput setaf 3) CYAN=$(tput setaf 6) RESET=$(tput sgr0) BOLD=$(tput bold)
else
  GREEN="" RED="" YELLOW="" CYAN="" RESET="" BOLD=""
fi
info() { echo "${CYAN}[INFO]${RESET} $1"; }
ok()   { echo "${GREEN}[OK]${RESET} $1"; }
warn() { echo "${YELLOW}[WARN]${RESET} $1"; }
err()  { echo "${RED}[ERROR]${RESET} $1"; }
TAB="$(printf '\t')" NL=$'\n'

# The libraries come from the running updater's own release (resolved before any cd), never
# from the install or the source: their functions must match this file.
UPDATER_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd)" || UPDATER_DIR=""
UPDATER_NAME="$(basename "${BASH_SOURCE[0]:-$0}")"
if [ -z "$UPDATER_DIR" ] || [ ! -f "$UPDATER_DIR/lib/sumela-provenance.sh" ]; then
  err "Missing ${UPDATER_DIR:-<updater dir>}/lib/sumela-provenance.sh: this updater needs the library of its own release."
  err "  Run the release's own updater: bash <release clone>/scripts/update.sh --source <release clone>"
  exit 1
fi
# shellcheck source=lib/sumela-provenance.sh
. "$UPDATER_DIR/lib/sumela-provenance.sh"
command -v git >/dev/null 2>&1 || { err "git not found: the updater reads every tree with git"; exit 1; }

# Anchor to the nearest ancestor that actually contains `.sumela/` — NOT the git
# toplevel, so adopting SumelaOS inside a monorepo subdir updates the right install.
ROOT="$(pwd)"
while [ "$ROOT" != "/" ] && [ ! -d "$ROOT/.sumela" ]; do ROOT="$(dirname "$ROOT")"; done
if [ ! -d "$ROOT/.sumela" ]; then
  err "No .sumela/ found from $(pwd) upward — run update.sh inside a SumelaOS project."
  exit 1
fi
# Git for Windows: native git reads a /c/... path only through MSYS's argument conversion, which
# skips an argument holding a quote or a backtick (C:\Users\O'Neil). A mixed path (C:/...) needs none.
native_path() { if command -v cygpath >/dev/null 2>&1; then cygpath -m -- "$1" 2>/dev/null || printf '%s' "$1"; else printf '%s' "$1"; fi; }
psq() {  # a PowerShell single-quoted string: ', and the typographic quotes it also ends one on, doubled
  printf "'%s'" "$(printf '%s' "$1" | LC_ALL=C sed -e "s/'/''/g" -e $'s/\xe2\x80\x98/&&/g' -e $'s/\xe2\x80\x99/&&/g' \
    -e $'s/\xe2\x80\x9a/&&/g' -e $'s/\xe2\x80\x9b/&&/g')"
}
ROOT="$(native_path "$ROOT")"
# A relative --source names a directory from where you ran this, not from the install root.
case "$SOURCE_DIR" in ''|/*|[A-Za-z]:[\\/]*) ;; *) SOURCE_DIR="$(pwd)/$SOURCE_DIR" ;; esac
cd "$ROOT" || { err "Cannot cd to project root"; exit 1; }

# Single source for the upstream URL (fork-overridable, shared with the pull-time
# update check): honor .sumela/upstream.conf unless --repo/--source was given.
# NOTE: upstream.conf is NOT a CORE file, so once a fork sets it, updates never
# overwrite it — to re-sync to the original upstream, edit/delete it manually.
if [ -z "$SOURCE_DIR" ] && [ "$REPO_URL" = "$REPO_URL_DEFAULT" ] && [ -f "$ROOT/.sumela/upstream.conf" ]; then
  _cfg_url="$(grep -vE '^[[:space:]]*(#|$)' "$ROOT/.sumela/upstream.conf" 2>/dev/null | head -1 | tr -d '[:space:]')"
  [ -n "$_cfg_url" ] && REPO_URL="$_cfg_url"
fi

# --- The CORE file list (relative paths) -------------------------------------
CORE_FILES=(
  ".sumela/sumela-prompt.md"
  ".sumela/rules/engineering_philosophy.md"
  ".sumela/rules/identity_and_behavior.md"
  ".sumela/rules/architecture_patterns.md"
  ".sumela/rules/audit_and_output.md"
  ".sumela/rules/security_protocol.md"
  ".sumela/rules/git_workflow_mandatory_review_protocol.md"
  ".sumela/rules/self_improvement_protocol.md"
  # NOT covered by CORE_DIRS: that entry is .sumela/rules/templates/, one level
  # BELOW this file. init-sumela copies it to a LIVE rule, so an edit here only
  # reaches an existing install if it is named explicitly.
  ".sumela/rules/operational_excellence_maintenance.md.template"
  # The same trap one directory up: .sumela/ itself is not a CORE_DIR, so anything shipped at
  # its ROOT reaches fresh installs only. This template is framework-authored (init-sumela
  # renders it into the OVERLAY RULE_REGISTRY.md) and it carried the anti-fork guidance added
  # in v0.9.0 — which therefore never reached a single upgrading install. The RENDERED
  # RULE_REGISTRY.md stays OVERLAY and is still never overwritten.
  ".sumela/RULE_REGISTRY.md.template"
)
CORE_DIRS=(
  ".sumela/skills"
  ".sumela/git-hooks"
  ".sumela/memory-plugins"
  ".sumela/rules/templates"
  "docs/second-brain/template"
  "scripts"
)
# The top-level paths materialized from each tree (every CORE file lives under one of them).
CORE_PATHS=".sumela scripts docs/second-brain/template"
# Derived file: the LIVE docs/second-brain/wiki/_SCHEMA.md is generated from the template at
# setup. It is framework-authored schema living in the overlay zone, so it is classified like a
# CORE file with BASE and THEIRS taken from the template [RU-M12]. Only when a live copy exists.
SCHEMA_LIVE="docs/second-brain/wiki/_SCHEMA.md"
SCHEMA_SRC="docs/second-brain/template/wiki/_SCHEMA.md"
# The updater and the library it sources: applied last, so a run cut short never leaves a new
# updater beside an old library. A consumer's patched updater is merged like any other file.
UPDATER_FILES="scripts/update.ps1 scripts/lib/sumela-provenance.sh scripts/lib/sumela-provenance.ps1 scripts/update.sh"
# Every update.sh from v0.20.0 on writes the v2 record through sumela_record_write, and every
# update.ps1 runs the update.sh beside it through Invoke-GitBashUpdater. An older one overwrites
# forks on an empty answer, so it is never installed (kept: updater-floor).
UPDATER_MARK_SH="sumela_record_write"
UPDATER_MARK_PS1="Invoke-GitBashUpdater"
# Tags that sit on a later commit than their VERSION bump; used only when the source's history
# is too shallow to find the bump (see setup_ambiguity).
KNOWN_AMBIGUOUS_TAGS=" 0.6.0 0.11.0 0.12.1 0.13.0 "

# --- Working directories -------------------------------------------------------
CLONE_TMP="" WORK="" CUR_TMP=""
REC="$ROOT/.sumela/.last-update.json"
cleanup() {
  [ -n "$CUR_TMP" ] && rm -f "$CUR_TMP"
  rm -f "$REC.sumela-tmp.$$"   # the record library's temporary file, when a cut came mid-write
  [ -n "$CLONE_TMP" ] && rm -rf "$CLONE_TMP"
  [ -n "$WORK" ] && rm -rf "$WORK"
}
trap cleanup EXIT
# An explicit template: macOS mktemp ignores TMPDIR without one.
WORK="$(mktemp -d "${TMPDIR:-/tmp}/sumela-update.XXXXXX")" || { err "cannot create a temporary directory"; exit 1; }
[ -n "$WORK" ] && [ -d "$WORK" ] || { err "cannot create a temporary directory"; exit 1; }
# Every later template-less "mktemp -d" in this process, the sourced record library's included,
# lands inside $WORK, so a run cut short (a signal mid-write) leaves no directory behind.
mktemp() { if [ "$#" -eq 1 ] && [ "$1" = -d ]; then command mktemp -d "$WORK/tmp.XXXXXX"; else command mktemp "$@"; fi; }
UPG="$ROOT/.sumela/.upgrade"   # what you inspect and edit: .merge, .theirs, .carry, .pin, .head
STAGE="$WORK/upg"              # where classification writes them first (a dry run publishes nothing)
THEIRS_DIR="$WORK/theirs"
ABSENT="$WORK/absent"          # never created: LOCAL is "no file"
mkdir -p "$STAGE" || { err "cannot create $STAGE"; exit 1; }
# The running updater's bytes as they were when it started: this run may replace its own file.
cp "$UPDATER_DIR/$UPDATER_NAME" "$WORK/running-updater" || { err "cannot read the running updater"; exit 1; }

# --- Tree helpers -----------------------------------------------------------------
child_of() { case "$1" in *:) printf '%s%s' "$1" "$2" ;; *:*) printf '%s/%s' "${1%/}" "$2" ;; *) printf '%s:%s' "$1" "$2" ;; esac; }
present_paths() {  # <top> <tree-ish> <path>... -> the paths the tree has, space-separated
  local top="$1" t="$2" p out=""
  shift 2
  for p in "$@"; do git -C "$top" cat-file -e "$(child_of "$t" "$p")" 2>/dev/null && out="$out $p"; done
  printf '%s' "$out"
}
tree_list() {  # <top> <tree-ish> <list> <path>...: "<mode><TAB><path>" per file; the raw listing in <list>.z
  local top="$1" t="$2" list="$3"
  shift 3
  git -C "$top" ls-tree -r -z "$t" -- "$@" > "$list.z" || return 1
  tr '\000' '\n' < "$list.z" | LC_ALL=C awk -F '\t' '{ split($1, m, " ") } NF == 2 && m[2] == "blob" { print m[1] "\t" $2 }' > "$list"
}
verify_tree() {  # <out-dir> <list>: every listed file was written; prints the first that was not
  local m p
  while IFS="$TAB" read -r m p; do
    [ -e "$1/$p" ] || [ -L "$1/$p" ] || { printf '%s\n' "$p"; return 1; }
  done < "$2"
}
# materialize <git-dir> <tree-ish> <out-dir> <path>... -> 0 complete, 1 unknown tree-ish,
# 2 not readable in full. <out-dir>.ls lists the tree's files ("<mode><TAB><path>").
materialize() {
  local g="$1" t="$2" n="$2" out="$3" present top miss
  shift 3
  # "$t", not "$t^{tree}": peeling is not parsed after a path ("HEAD:<prefix>/^{tree}" fails).
  # Its object id from here on, never a name: Git for Windows' MSYS2 hands git.exe an argument with
  # a '/' before a ':' that a '.' follows as a path list, so refs/tags/v1.2.3:.sumela would arrive
  # as refs\tags\v1.2.3;.sumela and the tree would look empty.
  t="$(git -C "$g" rev-parse -q --verify "$t")" || return 1
  # From the top of the work tree: run in a monorepo subdirectory, git would prefix the
  # pathspecs with that subdirectory, and ".sumela" would never match inside HEAD:<prefix>.
  top="$(git -C "$g" rev-parse --show-toplevel)" || return 2
  present="$(present_paths "$top" "$t" "$@")"
  mkdir -p "$out" || return 2
  : > "$out.ls"
  [ -n "$present" ] || return 0
  # shellcheck disable=SC2086  # $present: CORE paths, which hold no spaces
  tree_list "$top" "$t" "$out.ls" $present || return 2
  # shellcheck disable=SC2086
  # tar reads the archive from standard input: GNU tar takes an archive name like C:/x (a TMPDIR set in Windows form) for host:path.
  { git -C "$top" archive --format=tar -o "$WORK/t.tar" "$t" -- $present && tar -xf - -C "$out" < "$WORK/t.tar" && rm -f "$WORK/t.tar"; } || return 2
  # git archive honors the tree's export-ignore attributes: a tree it cannot reproduce in full is not used.
  if ! miss="$(verify_tree "$out" "$out.ls")"; then err "git archive left $miss out of $n (an export-ignore attribute?)"; return 2; fi
}
# materialize_index: the same, through a temporary index and checkout-index, so attributes of the
# tree itself (export-ignore, export-subst, which git archive honors) never apply. Used for HEAD,
# whose .gitattributes is the project's own. The real index is never touched.
materialize_index() {
  local g="$1" t="$2" n="$2" out="$3" present top miss idx="$WORK/head.index"
  shift 3
  # The object id, as in materialize. Defensive only: today's callers pass HEAD:<prefix> and
  # <commit id>:<prefix>, which MSYS2 leaves alone; a later caller naming a ref with a '/' would not be.
  t="$(git -C "$g" rev-parse -q --verify "$t")" || return 1
  top="$(git -C "$g" rev-parse --show-toplevel)" || return 2
  present="$(present_paths "$top" "$t" "$@")"
  mkdir -p "$out" || return 2
  : > "$out.ls"
  [ -n "$present" ] || return 0
  # shellcheck disable=SC2086
  tree_list "$top" "$t" "$out.ls" $present || return 2
  rm -f "$idx"
  GIT_INDEX_FILE="$idx" git -C "$top" update-index -z --index-info < "$out.ls.z" || return 2
  GIT_INDEX_FILE="$idx" git -C "$top" checkout-index -a -f --prefix="$out/" || return 2
  if ! miss="$(verify_tree "$out" "$out.ls")"; then err "could not read $miss from $n"; return 2; fi
}
listed() { p="$2" LC_ALL=C awk -F '\t' 'BEGIN { p = ENVIRON["p"] } $2 == p { f = 1; exit } END { exit !f }' "$1"; }   # <list> <path>
have_rev() { git -C "$SRC" rev-parse -q --verify "$1^{commit}" >/dev/null; }
rev_of() { git -C "$SRC" rev-parse -q --verify "$1^{commit}"; }
read_ver() { [ -f "$1/.sumela/VERSION" ] && tr -d '[:space:]' < "$1/.sumela/VERSION" || echo "unknown"; }
same() { cmp -s "$1" "$2"; }
same_text() {  # equal once CR bytes are dropped: a CRLF checkout of an unmodified file is not a fork
  [ -f "$1" ] && [ -f "$2" ] || return 1
  same "$1" "$2" && return 0
  tr -d '\r' < "$1" > "$WORK/a" && tr -d '\r' < "$2" > "$WORK/b" && same "$WORK/a" "$WORK/b"
}
# git's own test (numstat "-"), against an empty file: on Windows a /dev/null argument reaches
# the native git.exe through MSYS path conversion.
is_binary() {
  : > "$WORK/empty" && [ "$(git -c core.autocrlf=false -c core.safecrlf=false diff --no-index --numstat -- "$WORK/empty" "$1" | cut -f1)" = "-" ]
}
ver_gt() {  # ver_gt <a> <b>: a > b for X.Y.Z versions; anything else is false
  LC_ALL=C awk -v a="$1" -v b="$2" 'BEGIN {
    if (a !~ /^[0-9]+\.[0-9]+\.[0-9]+$/ || b !~ /^[0-9]+\.[0-9]+\.[0-9]+$/) exit 1
    split(a, x, "."); split(b, y, ".")
    for (i = 1; i <= 3; i++) { if (x[i] + 0 > y[i] + 0) exit 0; if (x[i] + 0 < y[i] + 0) exit 1 }
    exit 1 }'
}
newest_release_tag() {  # `git ls-remote --tags --refs` on stdin -> the highest vX.Y.Z; never a release candidate [RU-I6]
  LC_ALL=C awk '{ sub(/\r$/, ""); r = $2; sub(/^refs\/tags\//, "", r); if (r ~ /^v[0-9]+\.[0-9]+\.[0-9]+$/) print substr(r, 2) }' |
    LC_ALL=C sort -t. -k1,1n -k2,2n -k3,3n | tail -1 | LC_ALL=C sed 's/^./v&/'
}
# udiff <label-a> <file-a> <label-b> <file-b> <rel>: a unified diff with stable labels, CRs
# dropped and git's diff settings pinned, so every platform writes the same bytes. A missing file
# reads as empty.
udiff() {
  local d="$WORK/udiff" a="$1/$5" b="$3/$5"
  rm -rf "$d"; mkdir -p "$(dirname "$d/$a")" "$(dirname "$d/$b")" || return 1
  if [ -f "$2" ]; then tr -d '\r' < "$2" > "$d/$a"; else : > "$d/$a"; fi
  if [ -f "$4" ]; then tr -d '\r' < "$4" > "$d/$b"; else : > "$d/$b"; fi
  chmod 644 "$d/$a" "$d/$b"
  git -C "$d" -c core.quotepath=off -c diff.noprefix=false -c diff.mnemonicPrefix=false \
    -c diff.suppressBlankEmpty=false -c diff.algorithm=myers -c diff.interHunkContext=0 -c color.diff=never \
    -c core.autocrlf=false -c core.safecrlf=false \
    diff --no-index --no-color --no-ext-diff --no-textconv --no-prefix -U3 -- "$a" "$b"
  return 0
}

# --- The provenance record -------------------------------------------------------------
REC_OK=false
if [ -f "$REC" ]; then
  _rc=0; sumela_record_get version "$REC" >/dev/null || _rc=$?
  if [ "$_rc" -eq 3 ]; then warn "$REC is unreadable (the reason is above): treated as absent."; else REC_OK=true; fi
fi
rec_get() { [ "$REC_OK" = true ] || return 0; sumela_record_get "$1" "$REC" || true; }   # <key> -> value or nothing
REC_SCHEMA="$(rec_get updater_schema)"; REC_VER="$(rec_get version)"
REC_OPEN=false   # an unfinished run (partial, or waiting for its re-run) wrote the record
[ "$(rec_get partial_upgrade)" = true ] || [ "$(rec_get pending_rerun)" = true ] && REC_OPEN=true

# --- .sumela/.upgrade/: the plan, the manifest, the decisions -----------------------------------
: > "$WORK/gi.missing"   # the .gitignore lines this release adds: a plan row each
: > "$WORK/empty"
upg_dir() {  # [<dir under .sumela/.upgrade/>]: creates it; .sumela/.upgrade/ ignores itself [RU-M8]
  mkdir -p "$UPG/${1:-.}" || return 1
  [ -f "$UPG/.gitignore" ] || printf '*\n' > "$UPG/.gitignore"
}
head_commit() { git -C "$ROOT" rev-parse -q --verify HEAD 2>/dev/null || echo -; }
blob_of() { if [ -f "$1" ]; then git hash-object --no-filters -- "$1"; else echo -; fi; }   # <file> -> its blob, the bytes as they are
text_blob_of() { if [ -f "$1" ]; then tr -d '\r' < "$1" | git hash-object --no-filters --stdin; else echo -; fi; }   # <file> -> the blob of its bytes without CRs
root_blobs() {  # <list of paths under the install> -> "<path><TAB><blob>" each, "-" when no regular file
  mkdir -p "$WORK/hb" && _sumela_rec_blobs "$ROOT" "$WORK/hb" "$1" ||
    { err "git cannot hash the install's files: $(_sumela_rec_errline "$WORK/hb/git.err")"; return 1; }
}
plan_get() { sed -n "s/^# $1 //p" "$UPG/plan.tsv" 2>/dev/null | head -1; }   # <key>: a header value of plan.tsv
plan_field() {  # <path> <n> -> field <n> of plan.tsv's row for <path>
  p="$1" LC_ALL=C awk -F '\t' -v n="$2" 'BEGIN { p = ENVIRON["p"] } !/^#/ && $1 != "gitignore" && $2 == p { print $n; exit }' "$UPG/plan.tsv"
}
free_prev() {  # <file> -> <file>.prev, else <file>.prev.2, ...: the first free name, so no earlier copy is lost
  local c="$1.prev" n=2
  while [ -e "$c" ]; do c="$1.prev.$n"; n=$((n + 1)); done
  printf '%s' "$c"
}
is_core_path() {  # <rel>: a CORE file path, relative and without "." or ".." segments
  local d
  case "/$1/" in */../*|*/./*|//*) return 1 ;; esac
  for d in "${CORE_FILES[@]}"; do [ "$1" = "$d" ] && return 0; done
  for d in "${CORE_DIRS[@]}"; do case "$1" in "$d"/?*) return 0 ;; esac; done
  return 1
}
shared_rule() {  # <name>: the nearest .sumela-shared/rules/ above the install has it (as sync-shared-rules.py looks)
  local d="$ROOT" up
  while :; do
    if [ -d "$d/.sumela-shared/rules" ]; then [ -f "$d/.sumela-shared/rules/$1" ]; return; fi
    up="$(dirname "$d")"; [ "$up" != "$d" ] || return 1; d="$up"
  done
}
manifest_path_ok() {  # <rel>: a path some run of this updater writes (a forged applied.tsv names another) [I4]
  case "/$1/" in */../*|*/./*|//*) return 1 ;; esac
  case "$1" in
    .sumela/VERSION|.gitignore|.sumela/.last-update.json|.sumela/SKILL_REGISTRY.md|.sumela/RULE_REGISTRY.md|"$SCHEMA_LIVE") return 0 ;;
    .sumela/rules/*/*) ;;
    # an org-shared rule sync-shared-rules.py copies in; never a stack rule of the overlay [N7]
    .sumela/rules/?*) shared_rule "${1#.sumela/rules/}" && return 0 ;;
  esac
  is_core_path "$1"
}
# The manifest, .sumela/.upgrade/applied.tsv [RU-M4]: "# head <commit|->", then a row per path the
# runs since the last commit wrote: "<kind><TAB><path><TAB><index>", kind tracked (its bytes before
# are in undo/), created, or state (the record: "+" when it existed, else "-"); <index> is the path's
# index entry before the first write, "<mode> <blob>", "-" (none) or "?" (no git, or unmerged).
# Each write appends "wrote<TAB><path><TAB><mode> <blob> <git blob>" ("-" for a removal): the bytes
# as written, and the blob git add would store (EOL conversion applied); the last one counts.
MANIFEST_OK=false MAN_SET=""
index_entry() {  # <rel> -> its stage-0 index entry "<mode> <blob>", "-" when none, "?" without git or when unmerged
  local l rest
  l="$(git --literal-pathspecs -C "$ROOT" ls-files -s -- "$1" 2>/dev/null)" || { echo '?'; return 0; }
  [ -n "$l" ] || { echo -; return 0; }
  case "$l" in *"$TAB$1") ;; *) echo '?'; return 0 ;; esac
  rest="${l#* }"
  case "${rest#* }" in "0$TAB"*) printf '%s %s\n' "${l%% *}" "${rest%% *}" ;; *) echo '?' ;; esac
}
manifest_view() {  # [<manifest>]: "<kind><TAB><path><TAB><index><TAB><after>" per entry; <after> "?" when no write was recorded
  LC_ALL=C awk -F '\t' -v OFS='\t' '/^#/ { next } $1 == "wrote" { a[$2] = $3; next }
    ($1 == "tracked" || $1 == "created" || $1 == "state") && !($2 in k) { o[++n] = $2; k[$2] = $1; x[$2] = $3 }
    END { for (i = 1; i <= n; i++) { p = o[i]; print k[p], p, x[p], ((p in a) ? a[p] : "?") } }' "${1:-$UPG/applied.tsv}"
}
tops_of() { LC_ALL=C awk -F/ 'length($1) { print $1 }' "$1" | LC_ALL=C sort -u; }   # <list>: the paths' top-level names
# uncommitted_paths <list>: the listed paths whose working copy is not HEAD's (changed, added,
# deleted, untracked or ignored). Pathspecs: the top-level names only (Windows' 32K line limit).
uncommitted_paths() {
  local list="$1" pre t
  pre="$(git -C "$ROOT" rev-parse --show-prefix)" || return 1
  set --
  while IFS= read -r t; do if [ -n "$t" ]; then set -- "$@" "$t"; fi; done <<EOF
$(tops_of "$list")
EOF
  [ $# -gt 0 ] || return 0
  git -C "$ROOT" --no-optional-locks --literal-pathspecs status --porcelain=v1 -z --no-renames \
    --untracked-files=all --ignored=matching -- "$@" > "$WORK/st.z" || return 1
  [ -s "$WORK/st.z" ] || return 0
  tr '\n\000' '\001\n' < "$WORK/st.z" | pre="$pre" LC_ALL=C awk 'FNR == NR { want[$0] = 1; next }
    { p = substr($0, 4); pre = ENVIRON["pre"]; if (pre != "" && substr(p, 1, length(pre)) == pre) p = substr(p, length(pre) + 1)
      if (p in want) print p }' "$list" -
}
# manifest_rebase: HEAD moved since applied.tsv was written. An entry whose write HEAD now holds
# (HEAD's blob is its last "wrote" blob; for a removal, HEAD has no such file), or whose working
# copy is HEAD's, leaves the manifest; every other entry stays with its undo copy, so neither an
# unrelated commit nor a merge that touched a written file strands an uncommitted upgrade
# [rev2-2][N3]. It writes $WORK/man.tsv, the manifest as it now stands, and $WORK/man.dropped;
# only a run's first write saves them (manifest_rebase_save): --stage and --undo-plan read
# man.tsv, so a refused --undo-plan changes nothing [N6].
manifest_rebase() {
  local old new pre top t
  cp "$UPG/applied.tsv" "$WORK/man.tsv" && : > "$WORK/man.dropped" || return 1
  old="$(sed -n 's/^# head //p' "$WORK/man.tsv")"; new="$(head_commit)"
  [ "$old" != "$new" ] || return 0
  manifest_view "$WORK/man.tsv" > "$WORK/rb.view" || return 1
  LC_ALL=C awk -F '\t' '$1 == "tracked" || $1 == "created" { print $2 }' "$WORK/rb.view" > "$WORK/rb.paths"
  : > "$WORK/rb.dirty"; : > "$WORK/rb.head"
  if [ "$new" = - ]; then cp "$WORK/rb.paths" "$WORK/rb.dirty"   # no HEAD now: nothing can have been committed
  elif [ -s "$WORK/rb.paths" ]; then
    uncommitted_paths "$WORK/rb.paths" > "$WORK/rb.dirty" || { err "git cannot read the status of the install"; return 1; }
    pre="$(git -C "$ROOT" rev-parse --show-prefix)" && top="$(git -C "$ROOT" rev-parse --show-toplevel)" || return 1
    set --
    while IFS= read -r t; do if [ -n "$t" ]; then set -- "$@" "$t"; fi; done <<EOF
$(tops_of "$WORK/rb.paths")
EOF
    # HEAD's blob of each path (none when HEAD's tree lacks the install's directory)
    if git -C "$top" ls-tree -r -z "$new:$pre" -- "$@" > "$WORK/rb.head.z" 2>/dev/null; then
      tr '\000' '\n' < "$WORK/rb.head.z" | LC_ALL=C awk -F '\t' '{ split($1, m, " "); print $2 "\t" m[3] }' > "$WORK/rb.head"
    fi
  fi
  dropf="$WORK/man.dropped" LC_ALL=C awk -F '\t' -v OFS='\t' -v new="$new" 'BEGIN { df = ENVIRON["dropf"] }
    FILENAME == ARGV[1] { d[$0] = 1; next } FILENAME == ARGV[2] { h[$1] = $2; next }
    FILENAME == ARGV[3] { if ($1 == "tracked" || $1 == "created") {
                            split($4, w, " "); held = ($4 == "-") ? !($2 in h) : ($4 != "?" && ($2 in h) && (h[$2] == w[2] || h[$2] == w[3]))
                            if (($2 in d) && !held) { keep[$2] = 1; any = 1 } }
                          if ($1 == "state") st[$2] = 1; next }
    FNR == 1 { print "# head " new }
    /^#/ { next }
    ($2 in keep) || (any && ($2 in st)) { print; next }
    $1 != "wrote" { print $2 > df }' \
    "$WORK/rb.dirty" "$WORK/rb.head" "$WORK/rb.view" "$WORK/man.tsv" > "$WORK/rb.new" || return 1
  mv -f "$WORK/rb.new" "$WORK/man.tsv"
}
manifest_rebase_save() {  # applied.tsv becomes $WORK/man.tsv; the undo copies of the entries that left go
  local p n=0
  while IFS= read -r p; do
    manifest_path_ok "$p" || continue
    rm -f -- "$UPG/undo/$p"; n=$((n + 1))
  done < "$WORK/man.dropped"
  mv -f "$WORK/man.tsv" "$UPG/applied.tsv" || return 1
  [ "$n" -eq 0 ] || info "HEAD moved since the upgrade wrote its files: $n of them HEAD holds now (committed) and leave .sumela/.upgrade/applied.tsv."
}
man_set_load() { MAN_SET="$NL$(LC_ALL=C awk -F '\t' '$1 == "tracked" || $1 == "created" || $1 == "state" { print $2 }' "$UPG/applied.tsv")$NL"; }
manifested() { case "$MAN_SET" in *"$NL$1$NL"*) return 0 ;; esac; return 1; }   # <rel>
manifest_open() {  # this run's first write
  local h
  upg_dir "" || return 1
  h="$(head_commit)"
  if [ -f "$UPG/applied.tsv" ] && [ "$h" = - ] && [ "$REC_OPEN" != true ]; then
    # No commit to tell runs apart (outside git, or before the first commit): a finished run
    # closes the manifest, so --undo-plan never reaches past it [I3].
    rm -rf "$UPG/undo" && rm -f "$UPG/applied.tsv" || return 1
  fi
  if [ -f "$UPG/applied.tsv" ]; then manifest_rebase && manifest_rebase_save || return 1
  else printf '# head %s\n' "$h" > "$UPG/applied.tsv" || return 1; fi
  man_set_load
  sweep_tmp
  MANIFEST_OK=true
}
manifest() {  # <rel> [state]: before this run first writes or removes <rel>, its bytes go to undo/ [RU-M4]
  local kind="${2:-}" idx
  if [ "$MANIFEST_OK" != true ]; then manifest_open || return 1; fi
  manifested "$1" && return 0
  if [ "$kind" = state ]; then idx=-; [ ! -f "$ROOT/$1" ] || idx=+; else idx="$(index_entry "$1")"; fi
  if [ -f "$ROOT/$1" ]; then
    mkdir -p "$(dirname "$UPG/undo/$1")" && cp -p "$ROOT/$1" "$UPG/undo/$1" ||
      { err "cannot keep a copy of $1 for --undo-plan: nothing written to it"; return 1; }
    kind="${kind:-tracked}"
  else
    kind="${kind:-created}"
  fi
  printf '%s\t%s\t%s\n' "$kind" "$1" "$idx" >> "$UPG/applied.tsv" || return 1
  MAN_SET="$MAN_SET$1$NL"
}
manifest_wrote() {  # <rel> <git mode>|-: what this write left, so a later change is told apart from it
  local a=- g
  if [ "$2" != - ]; then
    g="$(git -C "$ROOT" hash-object -- "$1" 2>/dev/null)" || g=-
    a="$2 $(blob_of "$ROOT/$1") ${g:--}"
  fi
  printf 'wrote\t%s\t%s\n' "$1" "$a" >> "$UPG/applied.tsv"
}
same_xbit() { if [ -x "$1" ]; then [ -x "$2" ]; else [ ! -x "$2" ]; fi; }   # <a> <b>
# A tool that may leave a file as it was (a registry sync): manifest_try before it, manifest_settle
# after it. A path that run first manifests and the tool leaves as it was leaves the manifest
# again, so --stage never stages it [M5]; every other one gets its "wrote" row.
: > "$WORK/try.paths"
manifest_try() {  # <rel>...
  local p new
  for p in "$@"; do
    if [ "$MANIFEST_OK" != true ]; then manifest_open || return 1; fi
    new=old; manifested "$p" || new=new
    manifest "$p" || return 1
    printf '%s\t%s\n' "$new" "$p" >> "$WORK/try.paths"
  done
}
manifest_settle() {
  local new p u m
  while IFS="$TAB" read -r new p; do
    u="$UPG/undo/$p"
    if [ "$new" = new ] && { if [ -f "$u" ]; then same "$u" "$ROOT/$p" && same_xbit "$u" "$ROOT/$p"; else [ ! -e "$ROOT/$p" ]; fi; }; then
      p="$p" LC_ALL=C awk -F '\t' 'BEGIN { p = ENVIRON["p"] } $2 != p' "$UPG/applied.tsv" > "$UPG/applied.tsv.tmp" &&
        mv -f "$UPG/applied.tsv.tmp" "$UPG/applied.tsv" && rm -f "$u" || return 1
    elif [ -f "$ROOT/$p" ]; then
      m=100644; [ ! -x "$ROOT/$p" ] || m=100755
      manifest_wrote "$p" "$m"
    else
      manifest_wrote "$p" -
    fi
  done < "$WORK/try.paths"
  : > "$WORK/try.paths"
  man_set_load
}
# A write cut short (a signal) leaves <file>.sumela-tmp.<pid> beside its target, which git add -A
# would commit: a run's first write removes those whose process is gone [M1].
# core_find <find-expression>...: under the directories a run writes (the CORE directories, .sumela/
# itself and the live schema's), never the runtime caches beside them.
core_find() {
  { find "$ROOT/.sumela" "$ROOT/docs/second-brain/wiki" -maxdepth 1 "$@"
    find "$ROOT/.sumela/skills" "$ROOT/.sumela/git-hooks" "$ROOT/.sumela/memory-plugins" "$ROOT/.sumela/rules" \
      "$ROOT/scripts" "$ROOT/docs/second-brain/template" "$@"; } 2>/dev/null
}
sweep_tmp() {
  local f pid
  core_find -name '*.sumela-tmp.*' -type f > "$WORK/tmp.found"
  while IFS= read -r f; do
    pid="${f##*.sumela-tmp.}"
    case "$pid" in ''|*[!0-9]*) continue ;; esac
    if [ "$pid" = "$$" ] || kill -0 "$pid" 2>/dev/null; then continue; fi
    rm -f -- "$f" && info "removed ${f#"$ROOT/"} (an interrupted write left it)"
  done < "$WORK/tmp.found"
}

# --- Modes that need no source -------------------------------------------------------------------
status_line() {  # upgrade complete <v> | partial upgrade <v>: <n> unresolved | no v2 record
  local v="$REC_VER" n="?"
  [ "$REC_SCHEMA" = 2 ] || { echo "no v2 record"; return 0; }
  [ "$REC_OPEN" = true ] || { echo "upgrade complete $REC_VER"; return 0; }
  if [ -f "$UPG/unresolved.tsv" ]; then
    n="$(LC_ALL=C awk '!/^#/ { n++ } END { print n + 0 }' "$UPG/unresolved.tsv")"
    v="$(sed -n 's/^# version //p' "$UPG/unresolved.tsv")"; [ -n "$v" ] || v="$REC_VER"
  elif [ "$(rec_get partial_upgrade)" != true ]; then n=0; fi
  echo "partial upgrade $v: $n unresolved"
  [ "$(rec_get pending_rerun)" != true ] || echo "(a re-run of the new scripts/update.sh is pending: it stamps VERSION)"
}
# stale_rows [strict]: the plan's rows that installed or removed a file, whose file no longer holds
# what the upgrade put there [C1]: add, apply, schema and readd hold upstream's copy (as is, or with
# its CRs dropped: theirs_blob is git's), remove left none. A merge row: for --resolve (strict),
# before VERSION is stamped, the file must be the merge the plan published (merged_held) [R1]; for
# --verify-applied, whose merged-lines check sees your lines too, it must not be back to the copy
# before the upgrade, unless the merge changed nothing there (0 added, 0 removed) [N1]. A row the
# record keeps (declined) is left out. Prints "<action><TAB><path>".
merged_held() {  # <rel> <its blob>: the file is the .merged the plan published, CRs aside; if that
                 # preview is gone, what the install of it left (the manifest's last "wrote")
  local m="$UPG/$1.merged" mb
  [ "$2" != - ] || return 1
  if [ -f "$m" ]; then
    mb="$(blob_of "$m")"; [ "$2" = "$mb" ] && return 0
    tr -d '\r' < "$m" > "$WORK/st.mm" && mb="$(git hash-object --no-filters -- "$WORK/st.mm")" || return 1
  else
    mb="$(p="$1" LC_ALL=C awk -F '\t' 'BEGIN { p = ENVIRON["p"] } $1 == "wrote" && $2 == p { split($3, w, " "); b = w[2] } END { print b }' \
      "$UPG/applied.tsv" 2>/dev/null)"
    [ -n "$mb" ] || return 1
    [ "$2" = "$mb" ] && return 0
  fi
  tr -d '\r' < "$ROOT/$1" > "$WORK/st.mf" && [ "$(git hash-object --no-filters -- "$WORK/st.mf")" = "$mb" ]
}
stale_rows() {
  local a p lb tb ad rm cur
  rec_get kept | cut -f1 > "$WORK/st.kept"
  LC_ALL=C awk -F '\t' -v OFS='\t' 'FILENAME == ARGV[1] { k[$0] = 1; next } /^#/ || ($2 in k) { next }
    $1 == "add" || $1 == "apply" || $1 == "schema" || $1 == "readd" || $1 == "remove" || $1 == "merge" { print $1, $2, $3, $4, $5, $6 }' \
    "$WORK/st.kept" "$UPG/plan.tsv" > "$WORK/st.rows"
  cut -f2 "$WORK/st.rows" > "$WORK/st.paths"
  root_blobs "$WORK/st.paths" > "$WORK/st.blobs" || return 1
  LC_ALL=C awk -F '\t' -v OFS='\t' 'FILENAME == ARGV[1] { b[$1] = $2; next } { print $1, $2, $3, $4, $5, $6, b[$2] }' \
    "$WORK/st.blobs" "$WORK/st.rows" > "$WORK/st.j"
  while IFS="$TAB" read -r a p lb tb ad rm cur <&3; do
    case "$a" in
      remove) [ "$cur" = - ] && continue ;;
      merge)  if [ "${1:-}" = strict ]; then merged_held "$p" "$cur" && continue
              else [ "$cur" != - ] && { [ "$cur" != "$lb" ] || [ "$ad:$rm" = 0:0 ]; } && continue; fi ;;
      *)      [ "$cur" = "$tb" ] && continue
              if [ "$cur" != - ] && tr -d '\r' < "$ROOT/$p" > "$WORK/st.x" &&
                 [ "$(git hash-object --no-filters -- "$WORK/st.x")" = "$tb" ]; then continue; fi ;;
    esac
    printf '%s\t%s\n' "$a" "$p"
  done 3< "$WORK/st.j"
}
verify_applied() {  # the result, not an exit code [RU-M4]
  local p why lb db n_kept=0 n_merged=0 miss a take b tb cb ctb n_dec=0 dec_list
  if [ "$REC_SCHEMA" != 2 ] || [ "$REC_OPEN" = true ]; then echo "not verified: $(status_line | head -1)"; exit 3; fi
  if [ "$(read_ver "$ROOT")" != "$REC_VER" ]; then echo "not verified: .sumela/VERSION says $(read_ver "$ROOT"), the record $REC_VER"; exit 3; fi
  if [ ! -f "$UPG/plan.tsv" ] || [ ! -f "$UPG/local-lines.tsv" ] || [ "$(plan_get kind)" != upgrade ] ||
     [ "$(plan_get version | cut -d' ' -f1)" != "$REC_VER" ]; then
    echo "not verified: .sumela/.upgrade/ holds no plan of the upgrade to $REC_VER to check the files against"; exit 3
  fi
  : > "$WORK/v.bad"
  # The decisions of this plan: a decision settles a row that waits (conflict, collision, review,
  # carry), and decisions.tsv outlives the plan it was taken under. A later build of the same version
  # (a release candidate, then the next) that writes the decided file, adds it back or keeps it as a
  # fork has its own row for it, checked below as that row; the earlier decision no longer says
  # what the file holds.
  : > "$WORK/v.decrows"
  if [ -f "$UPG/decisions.tsv" ] && [ "$(sed -n 's/^# version //p' "$UPG/decisions.tsv")" = "$REC_VER" ]; then
    LC_ALL=C awk -F '\t' 'FILENAME == ARGV[1] { if (!/^#/ && ($1 == "conflict" || $1 == "collision" || $1 == "review" || $1 == "carry")) w[$2] = 1; next }
      !/^#/ && ($1 in w)' "$UPG/plan.tsv" "$UPG/decisions.tsv" > "$WORK/v.decrows"
  fi
  # A kept file you decided on (--resolve, or an answer in a terminal) is checked against the file
  # as that decision left it: you may have combined both versions into it first [rev2-1].
  LC_ALL=C awk -F '\t' '$2 == "local" || $2 == "keep" { print $1 "\t" $3 }' "$WORK/v.decrows" > "$WORK/v.dec"
  rec_get kept > "$WORK/v.kept"
  while IFS="$TAB" read -r p why; do
    [ -n "$p" ] || continue
    lb="$(plan_field "$p" 3)"
    [ -n "$lb" ] || continue                                   # kept by an earlier pass, not by this plan
    db="$(p="$p" LC_ALL=C awk -F '\t' 'BEGIN { p = ENVIRON["p"] } $1 == p { b = $2 } END { print b }' "$WORK/v.dec")"
    [ -z "$db" ] || lb="$db"
    n_kept=$((n_kept + 1))
    [ "$(blob_of "$ROOT/$p")" = "$lb" ] || { echo "  changed since the upgrade: $p (kept: $why)"; printf '%s\n' "$p" >> "$WORK/v.bad"; }
  done < "$WORK/v.kept"
  rec_get merged > "$WORK/v.merged"
  while IFS= read -r p; do
    [ -n "$p" ] && [ "$(plan_field "$p" 1)" = merge ] || continue   # a merge you edited yourself is yours
    n_merged=$((n_merged + 1))
    if [ -f "$ROOT/$p" ]; then tr -d '\r' < "$ROOT/$p" > "$WORK/v.file"; else : > "$WORK/v.file"; fi
    miss="$(p="$p" LC_ALL=C awk 'BEGIN { p = ENVIRON["p"] } FILENAME == ARGV[1] { have[$0] = 1; next }
      { i = index($0, "\t"); if (substr($0, 1, i - 1) != p) next; l = substr($0, i + 1)
        if (l != "" && !(l in have)) { n++; if (n == 1) f = l } }
      END { if (n) printf "%d line(s) gone, the first: %s", n, f }' "$WORK/v.file" "$UPG/local-lines.tsv")"
    [ -z "$miss" ] || { echo "  merged without your lines: $p ($miss)"; printf '%s\n' "$p" >> "$WORK/v.bad"; }
  done < "$WORK/v.merged"
  stale_rows > "$WORK/v.stale" || { echo "not verified: git cannot hash the install's files"; exit 3; }
  while IFS="$TAB" read -r a p; do
    echo "  no longer as the upgrade left it: $p ($a)"; printf '%s\n' "$p" >> "$WORK/v.bad"
  done < "$WORK/v.stale"
  # The rows you decided in this plan (--resolve, or an answer in a terminal), each named: merged and
  # theirs leave the file as the decision wrote it, CRs aside; drop leaves none; local and keep are
  # the kept files checked above.
  : > "$WORK/v.decided"
  if [ -s "$WORK/v.decrows" ]; then
    while IFS="$TAB" read -r p take b tb; do
      case "$p" in ''|'#'*) continue ;; esac
      case "$take" in
        merged|theirs)
          n_dec=$((n_dec + 1)); printf '%s %s\n' "$take" "$p" >> "$WORK/v.decided"
          cb="$(blob_of "$ROOT/$p")"
          [ "$cb" != - ] && [ "$cb" = "$b" ] && continue
          ctb="$(text_blob_of "$ROOT/$p")"
          if [ -z "$tb" ] && [ -n "$b" ] && git -C "$ROOT" cat-file -e "$b" 2>/dev/null; then
            tb="$(git -C "$ROOT" cat-file blob "$b" | tr -d '\r' | git hash-object --no-filters --stdin)"   # a row written before the fourth field
          fi
          [ "$ctb" != - ] && [ -n "$tb" ] && [ "$ctb" = "$tb" ] && continue
          echo "  changed since your decision: $p ($take)"; printf '%s\n' "$p" >> "$WORK/v.bad" ;;
        drop)
          n_dec=$((n_dec + 1)); printf '%s %s\n' "$take" "$p" >> "$WORK/v.decided"
          [ -e "$ROOT/$p" ] || [ -L "$ROOT/$p" ] || continue
          echo "  back since your decision: $p (drop)"; printf '%s\n' "$p" >> "$WORK/v.bad" ;;
        local|keep) n_dec=$((n_dec + 1)); printf '%s %s\n' "$take" "$p" >> "$WORK/v.decided" ;;
      esac
    done < "$WORK/v.decrows"
  fi
  if [ -s "$WORK/v.bad" ]; then
    echo "not verified: the $(LC_ALL=C sort -u "$WORK/v.bad" | wc -l | tr -d ' ') file(s) above no longer hold what the upgrade left"; exit 3
  fi
  dec_list=""
  if [ "$n_dec" -gt 0 ]; then
    # Within about 120 bytes, then "(+N more)" (cap_list's rule; it is defined after this mode runs).
    dec_list="; $n_dec decided by you ($(LC_ALL=C awk -v cap=120 '{ if (length(s) + length($0) + 2 <= cap) s = s (s != "" ? ", " : "") $0; else more++ }
      END { printf "%s%s", s, (more ? (s != "" ? " " : "") "(+" more " more)" : "") }' "$WORK/v.decided"))"
  fi
  echo "verified: upgrade complete $REC_VER; $n_kept kept unchanged; $n_merged merged keep their local lines$dec_list"
  exit 0
}
# exist_filter <list>: the listed paths that are files in the install
exist_filter() { while IFS= read -r p; do if [ -f "$ROOT/$p" ]; then printf '%s\n' "$p"; fi; done < "$1"; }
stage_applied() {  # exactly the paths of applied.tsv, deletions included [RU-M4]
  local p n=0 m
  git -C "$ROOT" rev-parse --git-dir >/dev/null 2>&1 || { err "--stage needs the install inside a git repository"; exit 1; }
  [ -f "$UPG/applied.tsv" ] || { info "Nothing to stage: no run wrote a file since the last commit (.sumela/.upgrade/applied.tsv)."; exit 0; }
  manifest_rebase || { err "could not bring .sumela/.upgrade/applied.tsv up to HEAD: nothing was staged"; exit 1; }
  manifest_view "$WORK/man.tsv" > "$WORK/stage.view" || exit 1
  LC_ALL=C awk -F '\t' '$1 == "tracked" || $1 == "created" { print $2 }' "$WORK/stage.view" > "$WORK/stage.all"
  while IFS= read -r p; do
    manifest_path_ok "$p" || { err "applied.tsv names $p, which no run of this updater writes (edited by hand?): nothing was staged"; exit 1; }
  done < "$WORK/stage.all"
  # git add refuses a whole call that names a gitignored file it does not track: such a path is left
  # out. -z, as check-ignore quotes a path with a non-ASCII byte otherwise [rev2-12].
  tr '\n' '\000' < "$WORK/stage.all" | git -C "$ROOT" check-ignore -z --stdin 2>/dev/null | tr '\000' '\n' > "$WORK/stage.ignored"
  : > "$WORK/stage.paths"
  while IFS= read -r p; do
    LC_ALL=C grep -qxF -- "$p" "$WORK/stage.ignored" && continue
    if [ ! -e "$ROOT/$p" ] && [ -z "$(git --literal-pathspecs -C "$ROOT" ls-files -- "$p")" ]; then continue; fi
    printf '%s\n' "$p" >> "$WORK/stage.paths"; n=$((n + 1))
  done < "$WORK/stage.all"
  if [ "$n" -gt 0 ]; then
    tr '\n' '\000' < "$WORK/stage.paths" | git --literal-pathspecs -C "$ROOT" add -A --pathspec-from-file=- --pathspec-file-nul ||
      { err "git add failed (above)"; exit 1; }
    # Git for Windows keeps the executable bit in the index only (core.fileMode=false), and git add
    # never sets it there: each path gets the mode the run installed [rev2-4].
    if [ "$(git -C "$ROOT" config --bool core.fileMode 2>/dev/null)" = false ]; then
      for m in 100755:+x 100644:-x; do
        m="${m%%:*}" LC_ALL=C awk -F '\t' 'BEGIN { m = ENVIRON["m"] } FILENAME == ARGV[1] { s[$0] = 1; next }
          ($2 in s) && substr($4, 1, length(m) + 1) == m " " { print $2 }' "$WORK/stage.paths" "$WORK/stage.view" > "$WORK/stage.m"
        exist_filter "$WORK/stage.m" | tr '\n' '\000' > "$WORK/stage.mz"
        [ -s "$WORK/stage.mz" ] || continue
        git --literal-pathspecs -C "$ROOT" add --chmod="${m#*:}" --pathspec-from-file="$WORK/stage.mz" --pathspec-file-nul ||
          { err "git add --chmod=${m#*:} failed (above)"; exit 1; }
      done
    fi
  fi
  ok "Staged $n path(s) the upgrade wrote (git diff --cached lists them)."
  if [ -s "$WORK/stage.ignored" ]; then warn "Not staged, as gitignored here: $(tr '\n' ' ' < "$WORK/stage.ignored")"; fi
  exit 0
}
undo_applied() {  # before the commit: every path the runs since the last commit wrote, back as it was [RU-M4]
  local kind p idx after cur d top pre old moved=false n_back=0 n_gone=0 n_idx=0
  [ -f "$UPG/applied.tsv" ] || { info "Nothing to undo: no run wrote a file since the last commit (.sumela/.upgrade/applied.tsv)."; exit 0; }
  sweep_tmp
  old="$(sed -n 's/^# head //p' "$UPG/applied.tsv")"; [ "$old" = "$(head_commit)" ] || moved=true
  manifest_rebase || { err "could not bring .sumela/.upgrade/applied.tsv up to HEAD: nothing was undone"; exit 1; }
  manifest_view "$WORK/man.tsv" > "$WORK/u.view" || exit 1
  if [ "$moved" = true ] && ! LC_ALL=C awk -F '\t' '$1 == "tracked" || $1 == "created" { f = 1 } END { exit !f }' "$WORK/u.view"; then
    err "HEAD moved since these files were written, and it holds them now (or they are as HEAD has them): --undo-plan undoes an uncommitted upgrade only; revert the commit instead. Nothing was changed."
    exit 1
  fi
  if [ -s "$WORK/man.dropped" ]; then
    info "HEAD holds $(LC_ALL=C awk 'END { print NR }' "$WORK/man.dropped") of the files the upgrade wrote now (committed): they stay as they are; revert that commit for them."
  fi
  # Nothing is touched while a row names a path no run writes, or a copy from before the run is gone [I4][I5].
  while IFS="$TAB" read -r kind p idx after; do
    manifest_path_ok "$p" || { err "applied.tsv names $p, which no run of this updater writes (edited by hand?): nothing was undone."; exit 1; }
    case "$kind:$idx" in
      tracked:*|state:+)
        [ -f "$UPG/undo/$p" ] || {
          err "The copy of $p from before the run (.sumela/.upgrade/undo/$p) is gone: nothing was undone."
          err "  To put the upgrade's files back as HEAD has them instead: git checkout HEAD -- <each path in .sumela/.upgrade/applied.tsv>"
          exit 1; } ;;
    esac
  done < "$WORK/u.view"
  # A file changed after the run wrote it (or whose write was cut short) goes aside, never lost [I2].
  LC_ALL=C awk -F '\t' '$1 != "state" { print $2 }' "$WORK/u.view" > "$WORK/u.paths"
  root_blobs "$WORK/u.paths" > "$WORK/u.blobs" || exit 1
  LC_ALL=C awk -F '\t' -v OFS='\t' 'FILENAME == ARGV[1] { b[$1] = $2; next } $1 != "state" { print $1, $2, $3, $4, b[$2] }' \
    "$WORK/u.blobs" "$WORK/u.view" > "$WORK/u.rows"
  : > "$WORK/u.aside"
  while IFS="$TAB" read -r kind p idx after cur; do
    [ "$cur" != - ] || continue                          # gone: nothing of anyone's left to keep
    case "$after" in
      -)  ;;                                             # the run removed it: someone made it again
      '?') [ "$kind" = tracked ] && same "$UPG/undo/$p" "$ROOT/$p" && continue ;;   # not written (cut short)
      *)  after="${after#* }"; [ "${after%% *}" = "$cur" ] && continue ;;
    esac
    printf '%s\n' "$p" >> "$WORK/u.aside"
  done < "$WORK/u.rows"
  # The index entries, read before the working tree changes [I1]: an entry --stage (or git add) left
  # goes back to the one before the run; any other is yours, left as it is and named.
  : > "$WORK/u.iset"; : > "$WORK/u.irm"; : > "$WORK/u.ikeep"
  if top="$(git -C "$ROOT" rev-parse --show-toplevel 2>/dev/null)" && pre="$(git -C "$ROOT" rev-parse --show-prefix)"; then
    git -C "$ROOT" diff --name-only -z --relative -- . 2>/dev/null | tr '\000' '\n' > "$WORK/u.idiff"
    git -C "$ROOT" ls-files -s -z -- . 2>/dev/null | tr '\000' '\n' > "$WORK/u.ls"
    pre="$pre" kf="$WORK/u.ikeep" rf="$WORK/u.irm" sf="$WORK/u.iset" LC_ALL=C awk -F '\t' -v OFS='\t' '
      BEGIN { pre = ENVIRON["pre"]; kf = ENVIRON["kf"]; rf = ENVIRON["rf"]; sf = ENVIRON["sf"] }
      FILENAME == ARGV[1] { d[$0] = 1; next }
      FILENAME == ARGV[2] { split($1, e, " "); i[$2] = (e[3] == "0" && !($2 in i)) ? e[1] " " e[2] : "?"; next }
      ($1 != "tracked" && $1 != "created") || $3 == "?" { next }
      { now = (($2 in i) ? i[$2] : "-"); if (now == $3) next
        if (now == "?") { print $2 > kf; next }
        split(now, e, " "); split($4, w, " ")
        if (($2 in d) && !(now != "-" && (e[2] == w[2] || e[2] == w[3]))) { print $2 > kf; next }
        if ($3 == "-") print $2 > rf; else print $3, pre $2 > sf }' \
      "$WORK/u.idiff" "$WORK/u.ls" "$WORK/u.view" || { err "could not read the index: nothing was undone"; exit 1; }
  fi
  # The changes: the files kept aside, the working tree, then the index.
  while IFS= read -r p; do
    d="$UPG/undone/$p"; [ ! -e "$d" ] || d="$(free_prev "$d")"
    mkdir -p "$(dirname "$d")" && mv -f "$ROOT/$p" "$d" || { err "could not move $p aside to ${d#"$ROOT/"}: nothing was undone"; exit 1; }
  done < "$WORK/u.aside"
  while IFS="$TAB" read -r kind p idx after <&3; do
    if [ -f "$UPG/undo/$p" ]; then
      CUR_TMP="$ROOT/$p.sumela-tmp.$$"
      if mkdir -p "$(dirname "$ROOT/$p")" && cp -p "$UPG/undo/$p" "$CUR_TMP" && mv -f "$CUR_TMP" "$ROOT/$p"; then CUR_TMP=""
      else rm -f "$CUR_TMP"; CUR_TMP=""; err "could not put $p back (its copy stays in .sumela/.upgrade/undo/)"; exit 1; fi
      n_back=$((n_back + 1))
    elif [ -e "$ROOT/$p" ] || [ -L "$ROOT/$p" ]; then
      rm -f -- "$ROOT/$p" && [ ! -e "$ROOT/$p" ] || { err "could not remove $p"; exit 1; }
      d="$(dirname "$p")"
      while [ "$d" != . ] && [ "$d" != / ] && rmdir -- "$ROOT/$d" 2>/dev/null; do d="$(dirname "$d")"; done
      n_gone=$((n_gone + 1))
    fi
  done 3< "$WORK/u.view"
  if [ -s "$WORK/u.iset" ]; then
    tr '\n' '\000' < "$WORK/u.iset" | git -C "$top" update-index -z --index-info || { err "could not put the index entries back (above)"; exit 1; }
    n_idx=$((n_idx + $(LC_ALL=C awk 'END { print NR }' "$WORK/u.iset")))
  fi
  if [ -s "$WORK/u.irm" ]; then
    tr '\n' '\000' < "$WORK/u.irm" | git --literal-pathspecs -C "$ROOT" update-index --force-remove -z --stdin ||
      { err "could not take the upgrade's files out of the index (above)"; exit 1; }
    n_idx=$((n_idx + $(LC_ALL=C awk 'END { print NR }' "$WORK/u.irm")))
  fi
  rm -rf "$UPG/undo"; rm -f "$UPG/applied.tsv" "$UPG/unresolved.tsv" "$UPG/decisions.tsv"
  ok "Undone: $n_back path(s) put back as they were, $n_gone removed, $n_idx index entr$([ "$n_idx" -eq 1 ] && echo y || echo ies) as before the run. The plan stays: .sumela/.upgrade/plan.tsv"
  if [ -s "$WORK/u.aside" ]; then
    warn "Changed after the run wrote them, so moved to .sumela/.upgrade/undone/ (nothing is lost):"
    sed 's/^/  /' "$WORK/u.aside"
  fi
  if [ -s "$WORK/u.ikeep" ]; then
    warn "The index holds another copy of these (staged after the run?), left as it is; git restore --staged -- <path> unstages one:"
    sed 's/^/  /' "$WORK/u.ikeep"
  fi
  exit 0
}
case "$MODE" in
  status) status_line; exit 0 ;;
  verify-applied) verify_applied ;;
  stage) stage_applied ;;
  undo-plan) undo_applied ;;
esac
# --plan-check and --apply-plan: the plan says what it installs.
PLAN_KIND=""
if [ "$MODE" = plan-check ] || [ "$MODE" = apply-plan ]; then
  [ -f "$UPG/plan.tsv" ] || { err "No plan: run --plan first (.sumela/.upgrade/plan.tsv is missing). Nothing was written."; exit 4; }
  PLAN_KIND="$(plan_get kind)"
  case "$PLAN_KIND" in upgrade|recover) ;; *) err "$UPG/plan.tsv is no plan of this updater: re-run --plan. Nothing was written."; exit 4 ;; esac
  _rb="$(plan_get rollback)"
  if [ -n "$ROLLBACK_TO" ] && [ "$ROLLBACK_TO" != "$_rb" ]; then
    if [ -n "$_rb" ]; then _rb_is="a rollback to v$_rb"; else _rb_is="no rollback"; fi
    err "The plan is $_rb_is, not --rollback-to $ROLLBACK_TO: re-run --plan. Nothing was written."; exit 4
  fi
  ROLLBACK_TO="$_rb"
fi

# --- Acquire the framework source -------------------------------------------
# The source is a git checkout: THEIRS is its release tag's tree, never its working tree.
SRC_FROM_CLONE=false SRC_TAG="" SRC_RC_TAG="" RC_STAMP=""
if [ -n "$SOURCE_DIR" ]; then
  SRC="$(cd "$SOURCE_DIR" 2>/dev/null && pwd)" || { err "--source '$SOURCE_DIR' is not a directory"; exit 1; }
  SRC="$(native_path "$SRC")"
  [ -d "$SRC/.sumela" ] || { err "--source '$SRC' is not a SumelaOS checkout (.sumela/ missing)"; exit 1; }
  if ! git -C "$SRC" rev-parse --git-dir >/dev/null; then
    err "--source '$SRC' is not a git checkout: the updater installs a release tag's tree, never a working tree."
    exit 1
  fi
  if [ -n "$(git -C "$SRC" rev-parse --show-prefix)" ]; then
    err "--source '$SRC' must be the top directory of a SumelaOS git checkout."
    exit 1
  fi
else
  CLONE_TMP="$(mktemp -d)" || { err "cannot create a temporary directory"; exit 1; }
  _target="$(sed -n 's/^# version //p' "$UPG/unresolved.tsv" 2>/dev/null | head -1)"
  if [ -n "$ROLLBACK_TO" ]; then
    SRC_TAG="v$ROLLBACK_TO"
  elif [ "$MODE" = resolve ] && [[ "$_target" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$ ]]; then
    SRC_TAG="v$_target"   # the release the rows wait for, never a newer one [rev2-5]
  else
    info "Finding the newest release of $REPO_URL ..."
    # Restrict transports so a poisoned .sumela/upstream.conf can't run code via git's
    # ext::/file:: transport (the framework is only ever fetched over https/ssh/git).
    _tags="$(GIT_ALLOW_PROTOCOL=https:ssh:git git ls-remote --tags --refs "$REPO_URL")" || { err "could not list the tags of $REPO_URL"; exit 1; }
    SRC_TAG="$(printf '%s\n' "$_tags" | newest_release_tag)"
    [ -n "$SRC_TAG" ] || { err "no release tag (vX.Y.Z) at $REPO_URL"; exit 1; }
  fi
  info "Cloning $REPO_URL at $SRC_TAG ..."
  GIT_ALLOW_PROTOCOL=https:ssh:git git clone --quiet --depth 1 --branch "$SRC_TAG" "$REPO_URL" "$CLONE_TMP" || { err "clone failed"; exit 1; }
  SRC="$CLONE_TMP"; SRC_FROM_CLONE=true
fi
SRC_SHALLOW="$(git -C "$SRC" rev-parse --is-shallow-repository)"

# fetch_into_src <what> <refspec>: best effort, and only into a clone this updater made or a
# shallow one (the clone a pre-0.20 updater left), never during --dry-run: a full checkout of
# yours is never fetched into.
fetch_into_src() {
  if [ "$SRC_FROM_CLONE" != true ]; then
    [ "$DRY_RUN" != true ] && [ "$SRC_SHALLOW" = true ] || return 1
  fi
  git -C "$SRC" remote get-url origin >/dev/null 2>&1 || return 1
  info "Fetching $1 from the source's origin (best effort) ..."
  GIT_ALLOW_PROTOCOL=https:ssh:git git -C "$SRC" fetch --quiet --depth 1 --no-tags origin "$2" || { warn "could not fetch $1"; return 1; }
}
# rc_tag_at_head <version>: the annotated v<version>-rc.<n> tag at the source's HEAD, by the rule of
# sumela-migrate.sh's clone_tag (the first one git lists); exit 1 when there is none. Detachment is
# the caller's test (the refusal of a candidate whose release is another commit needs the tag
# whether HEAD is detached or not).
rc_tag_at_head() {
  local head t n
  head="$(rev_of HEAD)" || return 1
  while IFS= read -r t; do
    t="${t%$'\r'}"
    case "$t" in "v$1-rc."?*) n="${t#"v$1-rc."}" ;; *) continue ;; esac
    case "$n" in *[!0-9]*) continue ;; esac
    [ "$(git -C "$SRC" cat-file -t "refs/tags/$t" 2>/dev/null | tr -d '\r')" = tag ] || continue
    [ "$(rev_of "refs/tags/$t")" = "$head" ] || continue
    printf '%s\n' "$t"; return 0
  done <<EOF
$(git -C "$SRC" tag --points-at HEAD 2>/dev/null)
EOF
  return 1
}
src_detached() { ! git -C "$SRC" symbolic-ref -q HEAD >/dev/null 2>&1; }
# src_q <path>: a path as the agent pastes it into the shell that runs this updater: PowerShell
# quoting under update.ps1 (which names itself in SUMELA_UPDATER_PS1), else bash's.
src_q() { if [ -n "${SUMELA_UPDATER_PS1:-}" ]; then psq "$(native_path "$1")"; else printf '%q' "$1"; fi; }
# rc_hint <version>: why no candidate of <version> was taken (one line), or nothing: (a) a
# v<version>-rc.<n> at HEAD that is lightweight; (b) an annotated one at HEAD while HEAD is a branch;
# (c) an annotated one at a detached HEAD, which the refusal reaches only when the clone is shallow
# (without an origin to fetch the release from) or git cannot tell: a candidate installs only from a
# full clone; (d) else the highest annotated v<version>-rc.<n> elsewhere in the clone (never HEAD's).
rc_hint() {
  local v="$1" head t n b q
  q="$(src_q "$SRC")"
  head="$(rev_of HEAD)" || return 0
  while IFS= read -r t; do
    t="${t%$'\r'}"
    case "$t" in "v$v-rc."?*) n="${t#"v$v-rc."}" ;; *) continue ;; esac
    case "$n" in *[!0-9]*) continue ;; esac
    [ "$(rev_of "refs/tags/$t")" = "$head" ] || continue
    if [ "$(git -C "$SRC" cat-file -t "refs/tags/$t" 2>/dev/null | tr -d '\r')" != tag ]; then
      echo "  $t at HEAD is a lightweight tag: a release candidate counts only as the annotated tag the release pushed (git -C $q fetch --tags --force origin replaces it)."
      return 0
    fi
    if ! src_detached; then
      b="$(git -C "$SRC" symbolic-ref -q --short HEAD 2>/dev/null | tr -d '\r')"
      echo "  HEAD is the branch $b, whose tip carries the release candidate $t: a candidate is installed only when checked out on purpose, and only if the user chose to canary it: git -C $q checkout $t"
      return 0
    fi
    echo "  $t at HEAD is a release candidate, but this clone is shallow (or git cannot tell): a candidate installs only from a full clone, for a canary only and only if the user chose one (git clone <url> <dir>, no --depth, then git -C <dir> checkout $t); otherwise wait for v$v."
    return 0
  done <<EOF
$(git -C "$SRC" tag --points-at HEAD 2>/dev/null)
EOF
  while IFS= read -r t; do
    t="${t%$'\r'}"
    case "$t" in "v$v-rc."?*) n="${t#"v$v-rc."}" ;; *) continue ;; esac
    case "$n" in *[!0-9]*) continue ;; esac
    [ "$(git -C "$SRC" cat-file -t "refs/tags/$t" 2>/dev/null | tr -d '\r')" = tag ] || continue
    [ "$(rev_of "refs/tags/$t")" != "$head" ] || continue
    echo "  $t is a release candidate of v$v in this clone, not at HEAD: for a canary only, and only if the user chose one (git -C $q checkout $t); otherwise wait for v$v."
    return 0
  done <<EOF
$(git -C "$SRC" tag --list "v$v-rc.*" --sort=-v:refname 2>/dev/null)
EOF
  return 0
}

# SRC_REF: the commit THEIRS comes from. A clone sits on its tag. A --source checkout gives the tag
# of the version its HEAD carries; a full clone checked out (detached) at an annotated release
# candidate of that version gives the candidate (a canary, which the user chose: the updater never
# picks one itself); a shallow one without the release tag (the depth-1 clone of the default branch
# a pre-0.20 updater made) gives the newest release tag of its origin; anything else is refused,
# unless --allow-untagged-source (maintainer tests) installs the HEAD commit.
if [ "$SRC_FROM_CLONE" = true ]; then
  SRC_REF="$(rev_of HEAD)"; SRC_LABEL="$SRC_TAG"
else
  _v="$(git -C "$SRC" show HEAD:.sumela/VERSION | tr -d '[:space:]')"
  [ -n "$_v" ] || { err "the source's HEAD commit has no .sumela/VERSION"; exit 1; }
  # A rollback installs the older release's tag, which the source's history must hold.
  [ -z "$ROLLBACK_TO" ] || _v="$ROLLBACK_TO"
  have_rev "refs/tags/v$_v" || fetch_into_src "tag v$_v" "refs/tags/v$_v:refs/tags/v$_v" || true
  if [ -n "$ROLLBACK_TO" ] && ! have_rev "refs/tags/v$_v"; then
    err "The source has no tag v$_v: --rollback-to needs a source that holds that release (git fetch --tags)."
    exit 1
  fi
  if have_rev "refs/tags/v$_v"; then
    SRC_REF="$(rev_of "refs/tags/v$_v")"; SRC_LABEL="v$_v"
    # HEAD at a candidate while the release tag is another commit: which one was meant is not ours to guess.
    if [ "$SRC_SHALLOW" = false ] && [ -z "$ROLLBACK_TO" ] && [ "$SRC_REF" != "$(rev_of HEAD)" ] &&
       _rc="$(rc_tag_at_head "$_v")"; then
      err "The source's HEAD is the release candidate $_rc, but v$_v is commit ${SRC_REF:0:12}, not HEAD: check out the one you mean, then run the updater again. Nothing was changed."
      echo "  The release: git -C $(src_q "$SRC") checkout v$_v"
      echo "  If git -C $(src_q "$SRC") cat-file -t v$_v prints commit (a tag made locally, not the release's), delete it: git -C $(src_q "$SRC") tag -d v$_v"
      echo "  The candidate stays for a canary only, and only if the user chose to canary it."
      exit 1
    fi
    [ "$SRC_REF" = "$(rev_of HEAD)" ] || [ -n "$ROLLBACK_TO" ] || info "The source's HEAD is not v$_v: installing the tag's tree, not HEAD's."
  # [ "$SRC_SHALLOW" = false ]: a git too old for --is-shallow-repository never takes a candidate.
  elif [ "$SRC_SHALLOW" = false ] && [ -z "$ROLLBACK_TO" ] && src_detached && SRC_RC_TAG="$(rc_tag_at_head "$_v")"; then
    SRC_REF="$(rev_of HEAD)"; SRC_LABEL="$SRC_RC_TAG"
    [ "$MODE" = plan ] || warn "The source is the release candidate $SRC_RC_TAG (no v$_v tag there yet): installing it, for a canary only; the team upgrades from v$_v once it is tagged."
  elif [ "$SRC_SHALLOW" = true ] && git -C "$SRC" remote get-url origin >/dev/null 2>&1; then
    if [ "$DRY_RUN" = true ]; then
      err "The source is a shallow clone whose HEAD (v$_v) is not a release, and --dry-run fetches nothing into it."
      err "  Run without --dry-run, or point --source at a release clone (git clone --branch v<X.Y.Z>)."
      exit 1
    fi
    _t="$(GIT_ALLOW_PROTOCOL=https:ssh:git git -C "$SRC" ls-remote --tags --refs origin | newest_release_tag)"
    [ -n "$_t" ] || { err "the source's origin has no release tag (vX.Y.Z)"; exit 1; }
    have_rev "refs/tags/$_t" || fetch_into_src "the newest release, $_t" "refs/tags/$_t:refs/tags/$_t" || true
    have_rev "refs/tags/$_t" || { err "could not fetch $_t into the source"; exit 1; }
    SRC_REF="$(rev_of "refs/tags/$_t")"; SRC_LABEL="$_t"
    info "The source is a shallow clone at v$_v, which is not a release: installing the newest release, $_t."
    if _rc="$(rc_tag_at_head "$_v")"; then
      info "  Its HEAD is the release candidate $_rc, which this updater never installs from a shallow clone. A candidate is for a canary only, and only if the user chose to canary it (a full clone checked out at it: git clone <url> <dir>, then git -C <dir> checkout $_rc); otherwise wait for v$_v."
    fi
  elif [ "$ALLOW_UNTAGGED_SOURCE" = true ]; then
    SRC_REF="$(rev_of HEAD)"; SRC_LABEL="HEAD"
    warn "--allow-untagged-source: v$_v is not tagged in the source; installing its HEAD commit (committed content only)."
  else
    err "The source's HEAD (.sumela/VERSION $_v) is neither the release tag v$_v nor an annotated release candidate v$_v-rc.<n> checked out on purpose (a detached HEAD in a full clone): the updater installs a release or, for a canary, such a candidate."
    _h="$(rc_hint "$_v")"; [ -z "$_h" ] || printf '%s\n' "$_h"
    # A clone without an origin fetches from the release's URL.
    _o=origin; git -C "$SRC" remote get-url origin >/dev/null 2>&1 || _o='<url>'
    echo "  Check the clone out at the release:"
    echo "    git -C $(src_q "$SRC") fetch --tags $_o"
    echo "    git -C $(src_q "$SRC") checkout v$_v"
    echo "  (no v$_v yet: the release is not out; wait for it.) Nothing was changed."
    exit 1
  fi
  # A dirty source would have its uncommitted changes silently ignored [RU-I8]: refuse it.
  _dirty="$(git -C "$SRC" --no-optional-locks status --porcelain=v1 --untracked-files=all -- "${CORE_FILES[@]}" "${CORE_DIRS[@]}")" ||
    { err "git cannot read the status of the source"; exit 1; }
  if [ -n "$_dirty" ]; then
    if [ "$ALLOW_DIRTY_SOURCE" = true ]; then
      warn "--allow-dirty-source: the source has uncommitted CORE changes; they are NOT installed (THEIRS is $SRC_LABEL)."
    else
      err "The source has uncommitted or untracked changes under the CORE paths:"
      printf '%s\n' "$_dirty" | head -20 | sed 's/^/  /'
      err "  Commit them (and tag the release), or pass --allow-dirty-source (maintainer tests only)."
      exit 1
    fi
  fi
fi
[ -n "$SRC_REF" ] || { err "cannot resolve the source's commit"; exit 1; }
# The stamp of a candidate says so: once v<version> is tagged on the same commit, the install is that release.
[ -z "$SRC_RC_TAG" ] || RC_STAMP=" from the release candidate $SRC_RC_TAG (a canary; if v$_v is tagged on this same commit ${SRC_REF:0:12}, this install is that release)"
# shellcheck disable=SC2086
materialize "$SRC" "$SRC_REF" "$THEIRS_DIR" $CORE_PATHS || { err "cannot read $SRC_LABEL's tree from the source in full: nothing was changed"; exit 1; }
SRC_VER="$(read_ver "$THEIRS_DIR")"
LOCAL_VER="$(read_ver "$ROOT")"
[ "$SRC_VER" != unknown ] || { err "$SRC_LABEL of the source has no .sumela/VERSION"; exit 1; }
[ -z "$ROLLBACK_TO" ] || [ "$SRC_VER" = "$ROLLBACK_TO" ] || { err "v$ROLLBACK_TO's tree says it is v$SRC_VER: nothing was changed"; exit 1; }
info "Local core version: ${LOCAL_VER}    Upstream: ${SRC_VER} ($SRC_LABEL, ${SRC_REF:0:12})"
# The running updater knows the new CORE list exactly when it is the release's own updater, or
# runs from the source itself.
RUNNING_IS_THEIRS=false
if same_text "$WORK/running-updater" "$THEIRS_DIR/scripts/update.sh" ||
   [ "$(cd "$UPDATER_DIR" && pwd -P)" = "$(cd "$SRC/scripts" 2>/dev/null && pwd -P)" ]; then RUNNING_IS_THEIRS=true; fi

# --- The self-heal check -----------------------------------------------------------------
IN_GIT=false PREFIX=""
# Expected to fail for an install outside git: the self-heal and the HEAD probes are then off.
if PREFIX="$(git -C "$ROOT" rev-parse --show-prefix 2>/dev/null)"; then IN_GIT=true; else PREFIX=""; fi
FILEMODE=true   # false: Git for Windows, where only the index holds an executable bit
if [ "$IN_GIT" = true ] && [ "$(git -C "$ROOT" config --bool core.fileMode 2>/dev/null)" = false ]; then FILEMODE=false; fi
HEAD_VER=""
[ "$IN_GIT" = true ] && HEAD_VER="$(git -C "$ROOT" show "HEAD:./.sumela/VERSION" 2>/dev/null | tr -d '[:space:]')"
# Self-heal: HEAD's VERSION differs from the working tree's and no v2 record vouches for the
# working tree. An older updater overwrote files and stamped VERSION, uncommitted: the forks are
# rebuilt from what is committed.
SELF_HEAL=false
if [ -n "$HEAD_VER" ] && [ "$HEAD_VER" != "$LOCAL_VER" ]; then
  if [ "$REC_SCHEMA" = 2 ] && [ "$REC_VER" = "$LOCAL_VER" ]; then :; else SELF_HEAL=true; fi
fi
BASE_VER="$LOCAL_VER"
[ "$SELF_HEAL" = true ] && BASE_VER="$HEAD_VER"

# Never downgrade by accident: an older --source is refused before anything is written.
if [ -n "$ROLLBACK_TO" ]; then
  ver_gt "$BASE_VER" "$SRC_VER" || { err "--rollback-to $SRC_VER: this install is v$BASE_VER, not newer. Nothing was changed."; exit 1; }
elif ver_gt "$BASE_VER" "$SRC_VER"; then
  err "The source is v$SRC_VER, older than this install (v$BASE_VER): refusing to downgrade."
  err "  Point --source at a release checkout of v$BASE_VER or newer (--rollback-to $SRC_VER installs it on purpose). Nothing was changed."
  exit 1
fi

# A branch cut before the upgrade landed must merge its base, not upgrade a second time [RU-C2].
# ledgers_at <commit> <version>: the migration procedure's ledgers of <version> in <commit>'s tree
# (.sumela/migrations-applied/*@<version>, which its upgrade commit carries), one name a line
ledgers_at() {
  git -C "$ROOT" ls-tree --name-only "$1:${PREFIX}.sumela/migrations-applied" 2>/dev/null | tr -d '\r' |
    LC_ALL=C awk -v s="@$2" 'length($0) > length(s) && substr($0, length($0) - length(s) + 1) == s'
}
base_has_release() {  # the first configured base (sumela.baseRefs, else origin/HEAD) above the installed version
  local base rest bc bv mb fv lb lf n new=""
  [ "$IN_GIT" = true ] || return 1
  read -r base rest <<EOF
$(git -C "$ROOT" config --local --get sumela.baseRefs 2>/dev/null | tr -d '\r')
EOF
  [ -n "$base" ] || base=origin/HEAD
  # The commit id, never "$base:<path>": Git for Windows' MSYS2 hands git.exe origin/HEAD:.sumela/VERSION
  # as the path list origin\HEAD;.sumela\VERSION (see materialize), and the base would look empty.
  bc="$(git -C "$ROOT" rev-parse -q --verify "$base^{commit}" 2>/dev/null)" && [ -n "$bc" ] || return 1
  bv="$(git -C "$ROOT" show "$bc:${PREFIX}.sumela/VERSION" 2>/dev/null | tr -d '[:space:]')"
  # Above the installed version, even below this release: upgrading here would diverge from the base.
  [ -n "$bv" ] && ver_gt "$bv" "$BASE_VER" || return 1
  # Only a base that got there after this branch forked from it: where the fork point already had
  # that version (a base this branch holds, or one that moved on by other commits since), a merge
  # changes nothing about it, and a branch below it on purpose (the migration procedure's revert of
  # a VERSION commit made outside it) upgrades from where it is. Unless the procedure's own upgrade
  # landed on the base after the fork: the base then holds a ledger of that version the fork point
  # lacks, and a second upgrade here would diverge from it just the same.
  if mb="$(git -C "$ROOT" merge-base "$bc" HEAD 2>/dev/null)" && [ -n "$mb" ]; then
    mb="${mb%$'\r'}"
    fv="$(git -C "$ROOT" show "$mb:${PREFIX}.sumela/VERSION" 2>/dev/null | tr -d '[:space:]')"
    if [ "$fv" = "$bv" ]; then
      lb="$(ledgers_at "$bc" "$bv")"; lf="$(ledgers_at "$mb" "$bv")"
      while IFS= read -r n; do
        [ -n "$n" ] || continue
        printf '%s\n' "$lf" | LC_ALL=C grep -Fxq -- "$n" || { new="$n"; break; }
      done <<EOF
$lb
EOF
      [ -n "$new" ] || return 1
    fi
  fi
  err "$base already has SumelaOS v$bv and this branch is on v$BASE_VER (this release is v$SRC_VER): merge the base instead (git merge $base);"
  err "  a second upgrade on this branch would diverge from it. Nothing was written."
  # A merge would refuse, or overwrite, the VERSION and files an older updater left uncommitted.
  [ "$SELF_HEAL" = true ] || return 0
  err "  First set aside the older updater's uncommitted writes (VERSION v$LOCAL_VER over HEAD's v$BASE_VER):"
  err "    git -C $(printf '%q' "$ROOT") stash push --include-untracked -m \"older SumelaOS updater\" -- .sumela scripts docs/second-brain/template"
  err "  (or drop them: git -C $(printf '%q' "$ROOT") checkout HEAD -- .sumela scripts docs/second-brain/template), then git merge $base."
}
if [ "$MODE" = plan ] && [ -z "$ROLLBACK_TO" ] && ver_gt "$SRC_VER" "$BASE_VER" && base_has_release; then exit 5; fi

# --- Reconcile the SumelaOS-managed .gitignore patterns ----------------------
# Runs BEFORE the version gate, so even an already-current install backfills any
# newly-shipped managed pattern. .gitignore is OVERLAY (never overwritten), so new
# managed runtime-artifact patterns would otherwise reach only FRESH installs, not
# projects that upgrade via this script (the gap that left .sumela/.update-check
# untracked on upgrade from <0.7.1). Backfill from the SINGLE SOURCE that setup.sh
# also uses (scripts/lib/sumela-gitignore.sh, taken from the release's tree). Idempotent:
# only ADDS patterns absent anywhere in .gitignore; never duplicates an existing
# entry and never touches the user's own lines. An unanswered prompt adds nothing.
# --plan only lists them (a plan row each), and --apply-plan adds them.
append_gitignore() {  # <file of patterns>: appended to the install's .gitignore under the SumelaOS heading
  local gi="$ROOT/.gitignore"
  manifest .gitignore || return 1
  {
    [ -s "$gi" ] && echo ""
    echo "# SumelaOS — runtime artifacts (reconciled by update.sh)"
    cat "$1"
  } >> "$gi" || return 1
  manifest_wrote .gitignore 100644   # [N5]
}
reconcile_gitignore() {
  local lib="$THEIRS_DIR/scripts/lib/sumela-gitignore.sh"
  [ -f "$lib" ] || return 0
  # shellcheck disable=SC1090
  . "$lib"
  command -v sumela_gitignore_lines >/dev/null 2>&1 || return 0

  local gi="$ROOT/.gitignore" ln yn=""
  local -a missing=()
  if [ -f "$gi" ]; then tr -d '\r' < "$gi" > "$WORK/gi.now"; else : > "$WORK/gi.now"; fi
  while IFS= read -r ln; do
    [ -n "$ln" ] || continue
    LC_ALL=C grep -qxF -- "$ln" "$WORK/gi.now" && continue
    missing+=( "$ln" )
  done <<EOF
$(sumela_gitignore_lines)
EOF

  [ "${#missing[@]}" -gt 0 ] || return 0
  printf '%s\n' "${missing[@]}" > "$WORK/gi.missing"
  [ "$MODE" != plan ] || return 0

  echo ""
  info ".gitignore is missing ${#missing[@]} SumelaOS runtime-artifact pattern(s):"
  for ln in ${missing[@]+"${missing[@]}"}; do echo "  + $ln"; done

  if [ "$DRY_RUN" = true ]; then warn "--dry-run: would add the above to $gi (nothing written)"; return 0; fi
  if [ "$ASSUME_YES" != true ]; then
    printf "Add these to .gitignore? [Y/n]: "
    if ! read -r yn; then echo ""; info "no answer (end of input): .gitignore left as it is"; return 0; fi
    case "$yn" in n|N) info "skipped .gitignore reconcile"; return 0 ;; esac
  fi

  append_gitignore "$WORK/gi.missing" || { err "could not write $gi"; return 0; }
  ok ".gitignore reconciled (+${#missing[@]} entr$([ "${#missing[@]}" -eq 1 ] && echo y || echo ies))"
}
case "$MODE" in ''|plan) reconcile_gitignore ;; esac
managed_gitignore_lines() {  # every line the release's list manages (a plan's gitignore row must be one)
  local lib="$THEIRS_DIR/scripts/lib/sumela-gitignore.sh"
  [ -f "$lib" ] || return 0
  # shellcheck disable=SC1090
  ( . "$lib" && command -v sumela_gitignore_lines >/dev/null 2>&1 && sumela_gitignore_lines ) || true
}

# --- Migrate Qdrant memory collections to per-project namespacing ------------
# Runs BEFORE the version gate so an already-current install still migrates (the
# namespacing change can ship without a version bump that the gate would otherwise
# skip). Best-effort + idempotent: the script records its per-(instance,slug)
# decisions and no-ops on re-run; it does NOTHING unless the qdrant-session-memory
# plugin is installed AND a local Qdrant is reachable. Honors --dry-run.
HAVE_PY=""
have_python() {  # a python3 that runs: the Windows Store alias passes command -v and runs nothing [rev2-14]
  if [ -z "$HAVE_PY" ]; then
    if python3 -c 'import sys' < /dev/null > /dev/null 2>&1; then HAVE_PY=true; else HAVE_PY=false; fi
  fi
  [ "$HAVE_PY" = true ]
}
QDRANT_MIG=".sumela/memory-plugins/qdrant-session-memory/scripts/migrate-collections.py"
migrate_qdrant_collections() {
  local mig="$ROOT/$QDRANT_MIG"
  [ -f "$mig" ] || return 0
  have_python || return 0
  local qhost="${QDRANT_HOST:-localhost}" qport="${QDRANT_PORT:-6333}"
  command -v curl >/dev/null 2>&1 || return 0
  curl -fsS --max-time 2 "http://${qhost}:${qport}/readyz" >/dev/null 2>&1 || return 0
  local -a margs=()
  [ "$DRY_RUN" = true ] && margs+=(--dry-run)
  echo ""
  info "Checking Qdrant memory collections for per-project namespacing…"
  python3 "$mig" ${margs[@]+"${margs[@]}"} 2>&1 | sed 's/^/  /'
}
# Never in agent mode: --apply-plan writes only what its plan lists and --undo-plan can put back,
# and Qdrant's collections live outside the install. The plan names the command instead [M9].
[ -n "$MODE" ] || migrate_qdrant_collections

# candidate_build <version>: a canary merged by mistake leaves an install of v<version> whose files are
# a release candidate's, on machines without the (gitignored) record too. The committed ledger of
# upgrade-03 names the source: prints that candidate's commit when the source holds it and, where it
# differs from the tag v<version>, more of the install's files, as committed (a run half done changes
# none of those), are its copies than the release's (an install brought to the release since keeps
# the old ledger); exit 1 otherwise.
candidate_build() {
  local l t c r f d="$WORK/cb" nc=0 nr=0
  [ "$IN_GIT" = true ] || return 1
  l="$(git -C "$ROOT" show "HEAD:./.sumela/migrations-applied/upgrade-03@$1" 2>/dev/null | tr -d '\r' | sed -n 's/^source: //p' | head -1)"
  t="${l%% *}"; c="${l##* }"
  case "$t" in "v$1-rc."*) ;; *) return 1 ;; esac
  [ -n "$c" ] && [ -z "$(printf '%s' "$c" | tr -d '0-9a-f')" ] && have_rev "$c" || return 1
  c="$(rev_of "$c")"
  if have_rev "refs/tags/v$1"; then
    r="$(rev_of "refs/tags/v$1")"
    [ "$r" != "$c" ] || return 1
    mkdir -p "$d" || return 1
    # shellcheck disable=SC2086
    git -C "$SRC" -c core.quotepath=off diff --no-renames --name-only "$c" "$r" -- $CORE_PATHS > "$d/paths" || return 1
    while IFS= read -r f; do
      git -C "$ROOT" show "HEAD:./$f" > "$d/h" 2>/dev/null || continue
      if git -C "$SRC" show "$c:$f" > "$d/a" 2>/dev/null && same_text "$d/h" "$d/a"; then nc=$((nc + 1)); fi
      if git -C "$SRC" show "$r:$f" > "$d/b" 2>/dev/null && same_text "$d/h" "$d/b"; then nr=$((nr + 1)); fi
    done < "$d/paths"
    [ "$nc" -gt "$nr" ] || return 1
  fi
  printf '%s' "$c"
}

# --- Version gate ------------------------------------------------------------
# A partial record passes it: a plain re-run resumes the upgrade. --apply-plan and --plan-check
# follow the plan, and --resolve and --recover-forks need no newer release. --plan on a current
# install writes a plan with no change, so --plan-check and --apply-plan still answer [rev2-8].
NOCHANGE=false
plan_stamped() {  # plan.tsv is the plan whose upgrade to this source's release the record stamped
  [ "$REC_SCHEMA" = 2 ] && [ "$REC_OPEN" != true ] && [ "$REC_VER" = "$SRC_VER" ] && [ "$(plan_get kind)" = upgrade ] &&
    [ "$(plan_get version)" = "$SRC_VER $SRC_REF" ] && [ "$(rec_get upstream_commit)" = "$SRC_REF" ]
}
case "$MODE" in ''|plan)
  if [ "$SRC_VER" = "$LOCAL_VER" ] && [ "$FORCE" != true ] && [ "$SELF_HEAL" != true ] && [ "$REC_OPEN" != true ]; then
    ok "Already on core version ${LOCAL_VER}. (Use --force to re-check files anyway.)"
    if [ "$MODE" = plan ] && [ -s "$WORK/gi.missing" ]; then
      info "  .gitignore lacks $(LC_ALL=C awk 'END { print NR }' "$WORK/gi.missing") SumelaOS pattern(s): --plan --force plans them."
    fi
    # The same version, another build (a release candidate and a later one): say which, never silently.
    _uc="" _by="the record"
    if [ "$REC_SCHEMA" = 2 ]; then _uc="$(rec_get upstream_commit)"
    else _by="the committed ledger names this release candidate"; _uc="$(candidate_build "$LOCAL_VER")" || _uc=""; fi
    if [ -n "$_uc" ] && [ "$_uc" != "$SRC_REF" ]; then
      if [ -z "$(printf '%s' "$_uc" | tr -d '0-9a-f')" ] && have_rev "$_uc" && git -C "$SRC" merge-base --is-ancestor "$_uc" "$SRC_REF" 2>/dev/null; then
        info "  This install's v${LOCAL_VER} is build ${_uc:0:12} ($_by); the source's $SRC_LABEL is build ${SRC_REF:0:12}, a later build of v${LOCAL_VER}: --plan --force, then --apply-plan, updates this install to it, merging from the recorded build."
      # Older or unrelated only where the source can show it: a full clone that holds the recorded build.
      elif [ "$SRC_SHALLOW" = false ] && [ -z "$(printf '%s' "$_uc" | tr -d '0-9a-f')" ] && have_rev "$_uc"; then
        info "  This install's v${LOCAL_VER} is build ${_uc:0:12} ($_by); the source's $SRC_LABEL is build ${SRC_REF:0:12}, which is older than, or unrelated to, the installed one: nothing to do with this source."
      else
        info "  This install's v${LOCAL_VER} is build ${_uc:0:12} ($_by); the source's $SRC_LABEL is build ${SRC_REF:0:12}. This source cannot tell whether that is a later build: it does not hold the recorded build in full history (a shallow clone, such as the one a run without --source makes, holds only its own commit). To check, clone the release in full (git clone <url> <dir>, no --depth, then git -C <dir> checkout $SRC_LABEL) and run --plan again with --source <dir>."
      fi
    fi
    [ "$MODE" = plan ] || exit 0
    # The plan this version's stamp followed stays: --verify-applied checks the files against it,
    # and a plan with no change would make that check empty [N2].
    if plan_stamped; then
      info "  The plan of that upgrade stays in .sumela/.upgrade/plan.tsv: --verify-applied checks the files against it."
      exit 0
    fi
    NOCHANGE=true; : > "$WORK/gi.missing"
  fi ;;
esac

: > "$WORK/oldpass"; : > "$WORK/head.ls"; : > "$WORK/heal"
OLDPASS_KNOWN=false
if [ "$SELF_HEAL" = true ]; then
  # HEAD's copy through a temporary index: complete whatever the project's .gitattributes says.
  # shellcheck disable=SC2086
  if materialize_index "$ROOT" "HEAD:$PREFIX" "$WORK/head" $CORE_PATHS "$SCHEMA_LIVE"; then
    warn "VERSION says $LOCAL_VER but HEAD says $HEAD_VER, and no record vouches for the change: an older updater"
    warn "  overwrote files without a commit. Your forks are taken from HEAD (v$HEAD_VER) and merged again."
    # The paths that older updater's own (pre-0.20) record lists: it wrote them.
    if [ "$REC_SCHEMA" != 2 ] && [ "$REC_VER" = "$LOCAL_VER" ]; then sumela_record_files "$REC" > "$WORK/oldpass"; OLDPASS_KNOWN=true; fi
  else
    err "VERSION says $LOCAL_VER but HEAD says $HEAD_VER (an older updater's uncommitted pass?), and HEAD's copy cannot be read in full."
    err "  Restore the files (git checkout -- .sumela scripts) or commit them, then re-run. Nothing was changed."
    exit 1
  fi
fi
OURS="$WORK/head"   # HEAD's copy of the install (self-heal only); its file list is $WORK/head.ls
# Rows an earlier run left waiting for your decision: its record lists them as "kept: pending". They
# wait again, whatever .sumela/.upgrade/ still holds, until you decide; HEAD's current copy of each
# ($WORK/pend) is what a working copy that settled them must equal, and what .head offers again.
: > "$WORK/pending"
if [ "$REC_OK" = true ]; then
  { sumela_record_get kept "$REC" || true; } | LC_ALL=C awk -F '\t' '$2 == "pending" && $1 != "" { print $1 }' > "$WORK/pending"
fi
if [ -s "$WORK/pending" ] && [ "$IN_GIT" = true ]; then
  _pend_paths=()
  while IFS= read -r _p; do _pend_paths+=("$_p"); done < "$WORK/pending"
  materialize_index "$ROOT" "HEAD:$PREFIX" "$WORK/pend" "${_pend_paths[@]}" ||
    warn "HEAD's copies of the rows still waiting for your decision cannot be read; they wait all the same."
fi

# --- The candidates: every CORE file of the release's tree (git ls-tree, never find) ----------
plugin_absent() {
  # For a file UNDER a plugin dir (.sumela/memory-plugins/<plugin>/...): skip if that
  # plugin isn't installed locally. Top-level files (e.g. memory-plugins/README.md)
  # are NOT plugin-gated — the `*/*` pattern requires at least one nested segment.
  case "$1" in
    .sumela/memory-plugins/*/*)
      local rest="${1#.sumela/memory-plugins/}"; local plugin="${rest%%/*}"
      [ -d "$ROOT/.sumela/memory-plugins/$plugin" ] || return 0 ;;
  esac
  return 1
}
is_updater() { case " $UPDATER_FILES " in *" $1 "*) return 0 ;; *) return 1 ;; esac; }
# A warning per row: --plan gathers them into one capped line of its summary, so the output stays
# within 2 KB however many rows warn [rev2-9]; every other run prints them.
: > "$WORK/notes"
note() { if [ "$MODE" = plan ]; then printf '%s\n' "$1" >> "$WORK/notes"; else warn "$1"; fi; }
git -C "$SRC" ls-tree -r -z "$SRC_REF" -- "${CORE_FILES[@]}" "${CORE_DIRS[@]}" > "$WORK/cand.lsz" ||
  { err "git cannot list $SRC_LABEL's tree"; exit 1; }
# A path the record could not hold (a quote, a backslash, a control character) is named and
# skipped, and so is a symlink or submodule.
tr '\000' '\n' < "$WORK/cand.lsz" | skipf="$WORK/cand.skipped" LC_ALL=C awk -F '\t' '
  BEGIN { sf = ENVIRON["skipf"]; printf "" > sf }
  { split($1, m, " ") }
  m[2] != "blob" || (m[1] != "100644" && m[1] != "100755") { print "skipped (not a regular file): " $2 > sf; next }
  NF != 2 || $2 ~ /[[:cntrl:]"\\]/ { print "skipped (unsupported characters in the path): " $0 > sf; next }
  { print $2 }' > "$WORK/cand.all"
while IFS= read -r _l; do note "$_l"; done < "$WORK/cand.skipped"
: > "$WORK/cand"; : > "$WORK/cand.updater"
while IFS= read -r f; do
  plugin_absent "$f" && continue
  if is_updater "$f"; then printf '%s\n' "$f" >> "$WORK/cand.updater"; else printf '%s\n' "$f" >> "$WORK/cand"; fi
done < "$WORK/cand.all"
# Lookups the rows need, read once: a newline-delimited set and a bash case test, no process per row [rev2-16].
in_set() { case "$1" in *"$NL$2$NL"*) return 0 ;; esac; return 1; }   # <set> <item>
PENDING_SET="$NL$(cat "$WORK/pending")$NL"
THEIRS_X="$NL$(LC_ALL=C awk -F '\t' '$1 == "100755" { print $2 }' "$THEIRS_DIR.ls")$NL"
# A CORE directory that is a symlink out of the install: a write through it would change a file
# somewhere else (a directory shared with other checkouts). Such a row is never written [M3].
: > "$WORK/outside"
ROOT_REAL="$(cd "$ROOT" && pwd -P)"
{ for _l in .sumela docs docs/second-brain docs/second-brain/wiki; do if [ -L "$ROOT/$_l" ]; then printf '%s\n' "$ROOT/$_l"; fi; done
  core_find -type l; } | LC_ALL=C sort -u > "$WORK/links"
while IFS= read -r _l; do
  [ -d "$_l" ] || continue
  _r="$(cd "$_l" 2>/dev/null && pwd -P)" || continue
  case "$_r/" in "$ROOT_REAL"/*) continue ;; esac
  printf '%s\n' "${_l#"$ROOT/"}" >> "$WORK/outside"
done < "$WORK/links"
OUTSIDE_SET="$NL$(cat "$WORK/outside")$NL"
outside_install() {  # <rel>: under a directory symlinked out of the install
  local d="$1"
  [ "$OUTSIDE_SET" != "$NL$NL" ] || return 1
  while [ "$d" != . ] && [ "$d" != / ] && [ -n "$d" ]; do
    in_set "$OUTSIDE_SET" "$d" && return 0
    d="$(dirname "$d")"
  done
  return 1
}

# --- BASE: selection and validation [RU-C1] ---------------------------------------------------
BASE_REF="" BASE_LABEL="" BASE_COMMIT="" BASE_NOTE="" BASE_FROM="" HAVE_BASE=false
select_base() {  # the record's upstream_commit for this version, else the candidate its ledger names, else the tag v<BASE_VER>, else none
  local uc
  uc="$(rec_get upstream_commit)"
  if [ "$REC_VER" = "$BASE_VER" ] && [ -n "$uc" ] && [ -z "$(printf '%s' "$uc" | tr -d '0-9a-f')" ]; then
    have_rev "$uc" || fetch_into_src "the recorded base commit ${uc:0:12}" "$uc" || true
    if have_rev "$uc"; then BASE_REF="$(rev_of "$uc")"; BASE_LABEL="the recorded commit ${uc:0:12}"; BASE_FROM=record; return 0; fi
    warn "The record's base commit ${uc:0:12} is not in the source: using the tag v$BASE_VER instead."
  fi
  [ "$BASE_VER" != unknown ] || return 0
  if uc="$(candidate_build "$BASE_VER")"; then
    BASE_REF="$uc"; BASE_LABEL="a release candidate of v$BASE_VER, as the committed ledger says"; BASE_FROM=ledger; return 0
  fi
  have_rev "refs/tags/v$BASE_VER" || fetch_into_src "tag v$BASE_VER" "refs/tags/v$BASE_VER:refs/tags/v$BASE_VER" || true
  if have_rev "refs/tags/v$BASE_VER"; then BASE_REF="$(rev_of "refs/tags/v$BASE_VER")"; BASE_LABEL="v$BASE_VER"; BASE_FROM=tag; fi
}
# --- Self-heal: whose bytes are in the working tree? ---------------------------------------
# heal_class <rel> <tree-rel> -> one word, decided once per path from the state before this run:
#   same       the working copy is HEAD's (or neither has the file)
#   written    HEAD has the file and the working copy is a version upstream committed: an older
#              updater wrote it. LOCAL is HEAD's copy, which goes back before any question.
#   afterpass  HEAD has the file, the working copy is no upstream version, and that updater may
#              have written the file (its record lists it, or it left no record): a change on top of
#              its write, whose parts nobody can tell apart. LOCAL is the working copy, which stays;
#              HEAD's copy is offered as .sumela/.upgrade/<path>.head, and the row waits for your
#              decision in this run and in every later one while that .head exists.
#   yours      HEAD has the file, the working copy is no upstream version, and that updater's record
#              does not list it: your uncommitted change. LOCAL is the working copy.
#   deleted    HEAD has the file and the working copy is gone: your deletion.
#   added      HEAD has no such file and does not ignore the path, the working copy is a version
#              upstream committed, and that updater wrote it (its record) or you had deleted the file
#              (HEAD's history): LOCAL is "no file".
#   untracked  HEAD has no such file otherwise (a host file, a gitignored live file): LOCAL is the
#              working copy, and its absence from HEAD decides nothing.
# upstream_versions: "$WORK/upstream.blobs", "<path><TAB><blob>" for every version upstream committed
# between BASE and THEIRS (both included): what an older updater upgrading this install could have
# written. An older version is yours to have chosen (a revert), never taken for that updater's write.
upstream_versions() {
  local z
  [ -f "$WORK/upstream.blobs" ] && return 0
  { if [ "$HAVE_BASE" = true ]; then
      git -C "$SRC" -c core.quotepath=off log -m --no-renames --format= --raw --no-abbrev "$BASE_REF..$SRC_REF" \
        -- "${CORE_FILES[@]}" "${CORE_DIRS[@]}" |
        LC_ALL=C awk -F '\t' '/^:/ { split($1, f, " "); print $2 "\t" f[3]; print $2 "\t" f[4] }'
    fi
    for z in "$THEIRS_DIR.ls.z" "$WORK/base.ls.z"; do
      [ -f "$z" ] && tr '\000' '\n' < "$z" | LC_ALL=C awk -F '\t' '{ split($1, m, " "); print $2 "\t" m[3] }'
    done; } | LC_ALL=C sort -u > "$WORK/upstream.blobs"
}
is_upstream_version() {  # <tree-rel> <file>: the file, as is or with its CRs dropped, is a version upstream committed
  local h1 h2
  upstream_versions
  h1="$(git -C "$SRC" hash-object --no-filters -- "$2")" || return 1
  tr -d '\r' < "$2" > "$WORK/hob" && h2="$(git -C "$SRC" hash-object --no-filters -- "$WORK/hob")" || return 1
  p="$1" a="$h1" b="$h2" LC_ALL=C awk -F '\t' 'BEGIN { p = ENVIRON["p"]; a = ENVIRON["a"]; b = ENVIRON["b"] }
    $1 == p && ($2 == a || $2 == b) { f = 1; exit } END { exit !f }' "$WORK/upstream.blobs"
}
ignored_path() { git -C "$ROOT" check-ignore -q -- "$1" 2>/dev/null; }    # <rel>: gitignored (a probe: 1 = no)
IGNORED_NOTE="gitignored in this project, never committed"
never_committed() {  # <rel>: absent because this project ignores it, not because you deleted it
  [ "$IN_GIT" = true ] && ignored_path "$1" && [ -z "$(git -C "$ROOT" log -1 --format=%H HEAD -- "$1" 2>/dev/null)" ]
}
deleted_before() { [ -n "$(git -C "$ROOT" log -1 --format=%H --diff-filter=D HEAD -- "$1")" ]; }   # <rel>: HEAD's history deleted it
heal_class() {  # <rel> <tree-rel> -> the class above (cached)
  local f="$1" tf="${2:-$1}" W="$ROOT/$1" c
  c="$(p="$f" LC_ALL=C awk -F '\t' 'BEGIN { p = ENVIRON["p"] } $1 == p { print $2; exit }' "$WORK/heal")"
  if [ -z "$c" ]; then
    if listed "$WORK/head.ls" "$f"; then
      if [ ! -e "$W" ] && [ ! -L "$W" ]; then c=deleted
      elif same_text "$W" "$OURS/$f"; then c=same
      elif [ -f "$W" ] && is_upstream_version "$tf" "$W"; then c=written
      elif [ "$OLDPASS_KNOWN" = true ] && ! LC_ALL=C grep -qxF -- "$f" "$WORK/oldpass"; then c=yours
      else c=afterpass; fi
    elif [ -f "$W" ] && ! ignored_path "$f" && is_upstream_version "$tf" "$W" &&
         { LC_ALL=C grep -qxF -- "$f" "$WORK/oldpass" || deleted_before "$f"; }; then c=added
    elif [ -e "$W" ] || [ -L "$W" ]; then c=untracked
    else c=same; fi
    printf '%s\t%s\n' "$f" "$c" >> "$WORK/heal"
  fi
  printf '%s' "$c"
}
local_of() {  # <rel> [<tree-rel>] -> the file that is LOCAL: the working copy, except in a self-heal (above)
  [ "$SELF_HEAL" = true ] || { printf '%s' "$ROOT/$1"; return; }
  case "$(heal_class "$1" "${2:-$1}")" in
    written) printf '%s' "$OURS/$1" ;;
    added)   printf '%s/%s' "$ABSENT" "$1" ;;
    *)       printf '%s' "$ROOT/$1" ;;
  esac
}
# waits_for_you <rel> <tree-rel>: the row waits for your decision whatever else holds: a self-heal
# "afterpass" copy, or one an earlier run left undecided (its record says "kept: pending", or its
# .head is still there), until the working copy is HEAD's current copy or the .head again.
waits_for_you() {
  local w="$ROOT/$1"
  if [ "$SELF_HEAL" = true ] && [ "$(heal_class "$1" "$2")" = afterpass ]; then return 0; fi
  [ -f "$UPG/$1.head" ] || in_set "$PENDING_SET" "$1" || return 1
  [ -f "$w" ] || return 1
  if [ -f "$WORK/pend/$1" ] && same_text "$w" "$WORK/pend/$1"; then return 1; fi
  if [ -f "$UPG/$1.head" ] && same_text "$w" "$UPG/$1.head"; then return 1; fi
  return 0
}
validate_base() {  # sets HAVE_BASE and BASE_NOTE [RU-C1]
  local p bv L n=0 bad=0 names="" rc=0 hint=""
  HAVE_BASE=false
  [ "$BASE_VER" != unknown ] || { BASE_NOTE="the install has no .sumela/VERSION: merging disabled"; return 0; }
  [ "$DRY_RUN" = true ] && [ "$SRC_FROM_CLONE" != true ] && hint=" (--dry-run fetches nothing into --source; a real run fetches it)"
  [ -n "$BASE_REF" ] || { BASE_NOTE="no base for v$BASE_VER in the source: merging disabled$hint"; return 0; }
  # shellcheck disable=SC2086
  materialize "$SRC" "$BASE_REF" "$WORK/base" $CORE_PATHS || rc=$?
  [ "$rc" -eq 0 ] || { BASE_NOTE="the base tree ($BASE_LABEL) cannot be read in full: merging disabled"; return 0; }
  bv="$(read_ver "$WORK/base")"
  [ "$bv" = "$BASE_VER" ] || { BASE_NOTE="the base tree ($BASE_LABEL) says v${bv}, the install says v$BASE_VER: merging disabled"; return 0; }
  HAVE_BASE=true
  BASE_COMMIT="$BASE_REF"
  # A v1 record vouches for nothing: it lists files re-forked by hand inside the upgrade commit.
  [ "$REC_SCHEMA" = 2 ] && [ "$REC_VER" = "$BASE_VER" ] || return 0
  # Only a FINISHED run vouches for its files: an unfinished one (partial, or waiting for its
  # re-run) has already written the new release's bytes into the files it lists.
  [ "$REC_OPEN" = true ] && return 0
  while IFS= read -r p; do
    [ -n "$p" ] && [ -f "$ROOT/$p" ] && [ -f "$WORK/base/$p" ] || continue
    L="$(local_of "$p")"
    if same_text "$L" "$WORK/base/$p"; then n=$((n + 1)); continue; fi
    # Already the new release's bytes: no evidence about the base either way.
    [ -f "$THEIRS_DIR/$p" ] && same_text "$L" "$THEIRS_DIR/$p" && continue
    n=$((n + 1)); bad=$((bad + 1)); names="$names $p"   # a fork for this file only
  done <<EOF
$(sumela_record_files "$REC")
EOF
  if [ "$n" -gt 0 ] && [ $((bad * 2)) -gt "$n" ]; then
    HAVE_BASE=false; BASE_COMMIT=""
    BASE_NOTE="$bad of $n vouched files differ from base v$BASE_VER (wrong base?):$names"
  fi
}
AMBIG_ALL=false
setup_ambiguity() {  # the tag sits on a later commit than its VERSION bump: those files are ambiguous
  local bump rc=0
  : > "$WORK/ambiguous"
  # Only a tag can sit after its bump: a recorded upstream_commit is the exact commit installed.
  [ "$HAVE_BASE" = true ] && [ "$BASE_FROM" = tag ] || return 0
  if [ "$SRC_SHALLOW" = true ]; then
    # The bump is not in a shallow history. For the tags known to sit after it, treat every file
    # as ambiguous: it applies only when it is still the tag's copy, otherwise it is reviewed.
    case "$KNOWN_AMBIGUOUS_TAGS" in *" $BASE_VER "*) AMBIG_ALL=true ;; esac
    return 0
  fi
  bump="$(git -C "$SRC" log --format=%H -S"$BASE_VER" "$BASE_REF" -- .sumela/VERSION | tail -1)"
  [ -n "$bump" ] && [ "$bump" != "$BASE_REF" ] || return 0
  # shellcheck disable=SC2086
  git -C "$SRC" -c core.quotepath=off diff --name-only "$bump" "$BASE_REF" -- $CORE_PATHS > "$WORK/ambiguous" || AMBIG_ALL=true
  # shellcheck disable=SC2086
  if [ -s "$WORK/ambiguous" ]; then materialize "$SRC" "$bump" "$WORK/bump" $CORE_PATHS || rc=$?; fi
  [ "$rc" -eq 0 ] || AMBIG_ALL=true   # no full copy of the bump: nothing can be matched against it
  return 0
}
is_ambiguous() { [ "$AMBIG_ALL" = true ] || LC_ALL=C grep -qxF -- "$1" "$WORK/ambiguous"; }

select_base
validate_base
setup_ambiguity

# --- Classification and merge ------------------------------------------------------------
classify() {  # classify <rel> [<tree-rel>] -> "<action>[<TAB><note>]" on stdout
  local f="$1" tf="${2:-$1}" L T B
  T="$THEIRS_DIR/$tf"; B="$WORK/base/$tf"
  if outside_install "$f"; then printf 'review\ta directory on its path is a symlink out of the install\n'; return; fi
  L="$(local_of "$f" "$tf")"
  if waits_for_you "$f" "$tf"; then
    printf 'review\tchanged after an older updater wrote it; HEAD'"'"'s copy (your fork) is .head\n'; return
  fi
  if [ ! -e "$L" ] && [ ! -L "$L" ]; then
    if [ "$HAVE_BASE" = true ] && [ -f "$B" ]; then
      if never_committed "$f"; then printf 'readd\t%s\n' "$IGNORED_NOTE"; else echo readd; fi
    else echo add; fi
    return
  fi
  if [ -L "$L" ] || [ ! -f "$L" ]; then printf 'review\tnot a regular file\n'; return; fi
  same_text "$L" "$T" && { echo same; return; }
  [ "$HAVE_BASE" = true ] || { printf 'review\tmerging disabled\n'; return; }   # no valid BASE: never guess
  [ -f "$B" ] || { echo collision; return; }                 # host file at a newly CORE path
  same_text "$L" "$B" && { echo apply; return; }             # no local content to lose
  if is_ambiguous "$tf"; then
    if [ -f "$WORK/bump/$tf" ] && same_text "$L" "$WORK/bump/$tf"; then echo apply
    else printf 'review\tthe v%s tag sits after its version bump and this file changed in between\n' "$BASE_VER"; fi
    return
  fi
  same_text "$T" "$B" && { echo keep; return; }              # fork; upstream did not touch it
  if is_binary "$L" || is_binary "$T"; then printf 'review\tbinary file\n'; return; fi
  echo merge3
}
pins_ok() {  # pins_ok <rel> <merged-file>: each require literal present, no forbid literal; prints the first violation [RQ-21]
  local pf line kind lit n
  for pf in "$THEIRS_DIR"/scripts/lib/sumela-merge-pins/*.pins; do
    [ -f "$pf" ] && [ "$(LC_ALL=C sed -n 's/^# path: //p' "$pf" | tr -d '\r')" = "$1" ] || continue
    n=0
    while IFS= read -r line || [ -n "$line" ]; do
      n=$((n + 1)); line="${line%$'\r'}"
      case "$line" in ''|'#'*) continue ;; esac
      kind="${line%%"$TAB"*}"; lit="${line#*"$TAB"}"
      # A row this updater cannot read is a violation, never a pass: the pin exists for safety.
      if [ "$kind" = "$line" ] || [ -z "$lit" ]; then printf 'pin: unreadable row %s:%s\n' "${pf##*/}" "$n"; return 1; fi
      case "$kind" in
        require) LC_ALL=C grep -qF -- "$lit" "$2" || { printf 'pin: missing %s\n' "$lit"; return 1; } ;;
        forbid)  LC_ALL=C grep -qF -- "$lit" "$2" && { printf 'pin: forbidden %s\n' "$lit"; return 1; } ;;
        *) printf 'pin: unknown kind "%s" at %s:%s\n' "$kind" "${pf##*/}" "$n"; return 1 ;;
      esac
    done < "$pf"
  done
  return 0
}
try_merge() {  # try_merge <rel> [<tree-rel>] -> merge | conflict[<TAB>pin: ...] | review<TAB>...; result left in $STAGE
  local f="$1" tf="${2:-$1}" d="$WORK/m" out="$STAGE/$1" rc v
  mkdir -p "$d" "$(dirname "$out")"
  if ! { tr -d '\r' < "$(local_of "$f" "$tf")" > "$d/local" && tr -d '\r' < "$WORK/base/$tf" > "$d/base" &&
         tr -d '\r' < "$THEIRS_DIR/$tf" > "$d/theirs"; }; then
    printf 'review\tcannot read the three versions\n'; return
  fi
  git merge-file -L local -L "base v$BASE_VER" -L "upstream ${SRC_RC_TAG:-v$SRC_VER}" "$d/local" "$d/base" "$d/theirs" >&2; rc=$?
  if [ "$rc" -eq 0 ]; then
    if v="$(pins_ok "$f" "$d/local")"; then mv -f "$d/local" "$out.merged"; echo merge
    else mv -f "$d/local" "$out.merge"; printf '%s\n' "$v" > "$out.pin"; printf 'conflict\t%s\n' "$v"; fi   # clean, but it breaks a merge pin [RQ-21]
  elif [ "$rc" -gt 0 ] && [ "$rc" -lt 128 ]; then mv -f "$d/local" "$out.merge"; echo conflict
  else printf 'review\tgit merge-file failed (exit %s)\n' "$rc"   # merge-file error (exit 255): never guess
  fi
}
row_of() {  # row_of <rel> <tree-rel> -> appends "<action><TAB><rel><TAB><tree-rel><TAB><note>" to the rows
  local r a note=""
  r="$(classify "$1" "$2")"
  [ "${r%%"$TAB"*}" = merge3 ] && r="$(try_merge "$1" "$2")"
  a="${r%%"$TAB"*}"; [ "$a" = "$r" ] || note="${r#*"$TAB"}"
  printf '%s\t%s\t%s\t%s\n' "$a" "$1" "$2" "$note" >> "$WORK/rows"
}
lacks_mark() {  # <rel> <file>: <file>, a copy of the updater at <rel>, predates v0.20.0 (or is missing)
  case "$1" in
    scripts/update.sh)  ! LC_ALL=C grep -qF "$UPDATER_MARK_SH" "$2" 2>/dev/null ;;
    scripts/update.ps1) ! LC_ALL=C grep -qF "$UPDATER_MARK_PS1" "$2" 2>/dev/null ;;
    *) return 1 ;;
  esac
}
old_updater_warning() {  # <rel>: the install keeps a pre-0.20 updater, which overwrites forks on an empty answer
  warn "Your $1 predates v0.20.0: run with no terminal, it overwrites forks."
  if [ "$1" = scripts/update.ps1 ]; then
    warn "  Install a v0.20.0 or later updater: $(ps_host) -NoProfile -File $(psq '<release clone>/scripts/update.ps1') -SourceDir $(psq '<release clone>')"
  else
    warn "  Install a v0.20.0 or later updater: bash <release clone>/scripts/update.sh --source <release clone>"
  fi
}
floored() {  # <rel>: the release's copy of an updater (update.sh, update.ps1) predates v0.20.0, or it has none [updater-floor]
  case "$1" in
    scripts/update.sh|scripts/update.ps1) lacks_mark "$1" "$THEIRS_DIR/$1" ;;
    # A rollback keeps the library the kept update.sh sources, and its PowerShell one beside a kept update.ps1.
    scripts/lib/sumela-provenance.sh)  [ -n "$ROLLBACK_TO" ] && floored scripts/update.sh ;;
    scripts/lib/sumela-provenance.ps1) [ -n "$ROLLBACK_TO" ] && floored scripts/update.ps1 ;;
    *) return 1 ;;
  esac
}
carry_row() {  # carry_row <rel> <successor> <local>: the hunks LOCAL adds to BASE, for the successor
  mkdir -p "$(dirname "$STAGE/$1")"
  udiff "v$BASE_VER" "$WORK/base/$1" yours "$3" "$1" > "$STAGE/$1.carry"
  printf 'carry\t%s\t%s\t%s\n' "$1" "$1" "$2" >> "$WORK/rows"
}
removal_rows() {  # rows for the paths scripts/lib/sumela-removed-files.list retires in (BASE_VER, SRC_VER] [RU-I10]
  local list="$THEIRS_DIR/scripts/lib/sumela-removed-files.list" v p s L B
  [ -f "$list" ] || return 0
  LC_ALL=C awk '{ sub(/\r$/, "") } /^[ \t]*(#|$)/ { next } { print }' "$list" > "$WORK/removed.rows"
  while IFS="$TAB" read -r v p s <&3; do
    if [ -z "$p" ] || [ -z "$s" ] || ! printf '%s\n' "$p" | LC_ALL=C grep -qv '[[:cntrl:]"\\]' ||
       ! is_core_path "$p" || { [ "$s" != "-" ] && ! is_core_path "$s"; }; then
      note "sumela-removed-files.list: row skipped (not a CORE path, or unreadable): $v $p $s"; continue
    fi
    ver_gt "$v" "$BASE_VER" && ! ver_gt "$v" "$SRC_VER" || continue
    [ -e "$THEIRS_DIR/$p" ] && continue          # shipped again by this release: an ordinary row
    plugin_absent "$p" && continue
    L="$(local_of "$p")"; B="$WORK/base/$p"
    [ -f "$L" ] || continue                      # nothing (or no regular file) left to remove
    if outside_install "$p"; then printf 'keep-removed\t%s\t%s\t\n' "$p" "$p" >> "$WORK/rows"; continue; fi
    if waits_for_you "$p" "$p"; then carry_row "$p" "$s" "$ROOT/$p"; continue; fi   # whose change? you decide
    if [ "$HAVE_BASE" = true ] && [ -f "$B" ] && same_text "$L" "$B"; then
      printf 'remove\t%s\t%s\t\n' "$p" "$p" >> "$WORK/rows"
    elif [ "$s" = "-" ]; then
      printf 'keep-removed\t%s\t%s\t\n' "$p" "$p" >> "$WORK/rows"
    else
      carry_row "$p" "$s" "$L"
    fi
  done 3< "$WORK/removed.rows"
}
# rollback_rows: what the installed release ships and v<ROLLBACK_TO> does not goes, only where it is
# still the installed release's copy; the updater files stay (floor), whatever they are.
rollback_rows() {
  local m p L
  [ -n "$ROLLBACK_TO" ] && [ "$HAVE_BASE" = true ] || return 0
  while IFS="$TAB" read -r m p <&3; do
    is_core_path "$p" && [ ! -e "$THEIRS_DIR/$p" ] || continue
    plugin_absent "$p" && continue
    L="$(local_of "$p")"
    [ -f "$L" ] || continue
    if is_updater "$p"; then printf 'floor\t%s\t%s\tv%s has no such file\n' "$p" "$p" "$SRC_VER" >> "$WORK/rows.updater"
    elif ! outside_install "$p" && ! waits_for_you "$p" "$p" && same_text "$L" "$WORK/base/$p"; then printf 'remove\t%s\t%s\t\n' "$p" "$p" >> "$WORK/rows"
    else printf 'keep-removed\t%s\t%s\t\n' "$p" "$p" >> "$WORK/rows"; fi
  done 3< "$WORK/base.ls"
}

# --- Publish what a decision needs ------------------------------------------------------------
has_markers() { tr -d '\r' < "$1" | LC_ALL=C grep -nE '^(<<<<<<< |=======$|>>>>>>> |\|\|\|\|\|\|\| )' | head -1 | cut -d: -f1; }
# publish <src> <artifact>: into .sumela/.upgrade/. What differs and may be yours (a .merge you
# resolved, an earlier .head) first moves to a free .prev name; an untouched .merge (its conflict
# markers still in it) is simply replaced.
publish() {
  local dst="$UPG/$2" keep
  upg_dir "$(dirname "$2")" || return 1
  if [ -f "$dst" ] && ! same "$1" "$dst"; then
    case "$2" in
      *.merge) if [ -z "$(has_markers "$dst")" ]; then
                 keep="$(free_prev "$dst")"; mv -f "$dst" "$keep" || return 1
                 note "your earlier edit of .sumela/.upgrade/$2 is now ${keep#"$UPG/"}"
               fi ;;
      *.head|*.working) keep="$(free_prev "$dst")"; mv -f "$dst" "$keep" || return 1 ;;
    esac
  fi
  cp "$1" "$dst"
}
retire() {  # retire <artifact>: a preview this run does not offer is never offered again; a .merge you edited moves to a free .prev name
  local dst="$UPG/$1" keep
  [ -f "$dst" ] || return 0
  case "$1" in
    *.merge) if [ -n "$(has_markers "$dst")" ]; then rm -f "$dst"
             else keep="$(free_prev "$dst")"; mv -f "$dst" "$keep" || return 1
                  note "a .merge you edited in an earlier run is now ${keep#"$UPG/"} (never offered as [m]erged)"; fi ;;
    *) rm -f "$dst" ;;
  esac
}

# --- Install helpers ---------------------------------------------------------------------------
theirs_mode() { if in_set "$THEIRS_X" "$1"; then echo 755; else echo 644; fi; }   # <tree-rel> -> THEIRS' git mode [RU-I7]
HEAD_X=""
head_mode() {  # <rel> -> 755 or 644, from HEAD's git mode of the install's file
  [ -n "$HEAD_X" ] || HEAD_X="$NL$(LC_ALL=C awk -F '\t' '$1 == "100755" { print $2 }' "$WORK/head.ls")$NL"
  if in_set "$HEAD_X" "$1"; then echo 755; else echo 644; fi
}
install_file() {  # install_file <src-file> <rel> <mode>: a temp file beside the target, then a rename; re-read
  local dst="$ROOT/$2" b
  [ -d "$dst" ] && { err "$2 is a directory: not replaced"; return 1; }
  outside_install "$2" && { err "$2: a directory on its path is a symlink out of the install: not written"; return 1; }
  manifest "$2" || return 1
  mkdir -p "$(dirname "$dst")" || { err "cannot create the directory of $2"; return 1; }
  case "$2" in   # the one file you cannot diff during the run: its outgoing copy goes to .sumela/.upgrade/ [M2]
    scripts/update.sh|scripts/update.ps1)
      if [ -f "$dst" ]; then
        b="$UPG/$2.bak"
        if upg_dir scripts; then
          if [ -f "$b" ] && ! same "$dst" "$b"; then mv -f "$b" "$(free_prev "$b")" || warn "could not keep the earlier ${b#"$ROOT/"}"; fi
          cp "$dst" "$b" || warn "could not keep the outgoing $2 as ${b#"$ROOT/"}"
        fi
      fi ;;
  esac
  CUR_TMP="$dst.sumela-tmp.$$"
  if cp "$1" "$CUR_TMP" && chmod "$3" "$CUR_TMP" && mv -f "$CUR_TMP" "$dst"; then CUR_TMP=""
  else rm -f "$CUR_TMP"; CUR_TMP=""; err "could not write $2"; return 1; fi
  same "$1" "$dst" || { err "$2 does not hold what was written"; return 1; }
  manifest_wrote "$2" "100$3"
}
remove_file() {  # <rel>, then the directories it leaves empty
  local d
  outside_install "$1" && { err "$1: a directory on its path is a symlink out of the install: not removed"; return 1; }
  manifest "$1" || return 1
  rm -f -- "$ROOT/$1"
  [ ! -e "$ROOT/$1" ] || { err "could not remove $1"; return 1; }
  manifest_wrote "$1" -
  d="$(dirname "$1")"
  while [ "$d" != . ] && [ "$d" != / ] && rmdir -- "$ROOT/$d" 2>/dev/null; do d="$(dirname "$d")"; done
  return 0
}
restore_local() {  # <rel> <tree-rel>: put LOCAL back in the working tree (self-heal)
  local L; L="$(local_of "$1" "$2")"
  [ "$L" = "$ROOT/$1" ] && return 0
  case "$L" in
    "$ABSENT"/*) { [ -e "$ROOT/$1" ] || [ -L "$ROOT/$1" ]; } || return 0
                 remove_file "$1" && ok "removed $1 again (HEAD has no such file; an older updater had added it)" ;;
    *) same_text "$ROOT/$1" "$L" && return 0      # restored before the questions already
       install_file "$L" "$1" "$(head_mode "$1")" && ok "restored $1 (HEAD's copy; an older updater had overwritten it)" ;;
  esac
}
# Self-heal, before any question: HEAD's copy goes back wherever an older updater wrote upstream's
# bytes over it (a row that installs upstream's file or a merge writes it anyway). Where the working
# copy may hold both that updater's write and changes of yours, it stays, and HEAD's copy is
# offered as .head: the questions and [d]iff then show both. --plan only offers the .head files.
heal_working_tree() {  # [previews]
  local a f tf note
  while IFS="$TAB" read -r a f tf note <&3; do
    case "$(heal_class "$f" "$tf")" in
      afterpass)
        publish "$OURS/$f" "$f.head" || return 1
        # --plan's summary lists the row with the same note: no line of its own there [rev2-9].
        [ "${1:-}" = previews ] ||
          warn "  $f changed after an older updater wrote it: your working copy stays; HEAD's copy (your fork) is .sumela/.upgrade/$f.head" ;;
      written)
        [ "${1:-}" != previews ] || continue
        # The bytes this replaces are upstream's, yet maybe nowhere else on this machine: kept.
        publish "$ROOT/$f" "$f.working" || return 1
        case "$a" in add|readd|apply|schema|merge|remove) ;; *)
          install_file "$OURS/$f" "$f" "$(head_mode "$f")" || return 1
          ok "restored $f (HEAD's copy; an older updater had overwritten it; that copy is .sumela/.upgrade/$f.working)" ;;
        esac ;;
    esac
  done 3< "$WORK/rows"
}

# --- Decisions (conflict, collision, review, carry) -----------------------------------------
: > "$WORK/decisions"   # "<rel><TAB>keep|merged|theirs|drop|skip"
decide() { printf '%s\t%s\n' "$1" "$2" >> "$WORK/decisions"; }
decision_of() { p="$1" LC_ALL=C awk -F '\t' 'BEGIN { p = ENVIRON["p"] } $1 == p { d = $2 } END { print d }' "$WORK/decisions"; }
merged_ok() {  # merged_ok <rel> [nopins]: the .merge this run published, edited, may be installed
  local m="$UPG/$1.merge" line v
  [ -f "$m" ] || { echo "  There is no .merge file for this row: edit $1 itself and choose [k]eep, or choose [t]heirs."; return 1; }
  line="$(has_markers "$m")"
  if [ -n "$line" ]; then
    echo "  .sumela/.upgrade/$1.merge still has a conflict marker at line $line: edit it first."
    [ -f "$m.prev" ] && [ -z "$(has_markers "$m.prev")" ] &&
      echo "  Your earlier edit is in .sumela/.upgrade/$1.merge.prev: copy it over the .merge file to use it."
    return 1
  fi
  [ "${2:-}" != nopins ] || return 0
  v="$(tr -d '\r' < "$m" > "$WORK/merge.check" && pins_ok "$1" "$WORK/merge.check")" ||
    { echo "  .sumela/.upgrade/$1.merge breaks a merge pin of v$SRC_VER ($v): edit it, or keep yours."; return 1; }
  return 0
}
# A --resolve decision stands while its file is as that decision left it, and settles the row in
# later runs too. decisions.tsv: "# version <release>", then "<rel><TAB><take><TAB><blob><TAB><text
# blob>" rows: <blob> is the file's bytes, <text blob> the same with its CRs dropped (since
# v0.20.0-rc.2; a row without it has three fields).
standing() {  # <rel> -> keep | merged
  local t="" b=""
  [ -f "$UPG/decisions.tsv" ] && [ "$(sed -n 's/^# version //p' "$UPG/decisions.tsv")" = "$SRC_VER" ] || return 1
  IFS="$TAB" read -r t b <<EOF
$(p="$1" LC_ALL=C awk -F '\t' 'BEGIN { p = ENVIRON["p"] } !/^#/ && $1 == p { t = $2; b = $3 } END { if (t != "") print t "\t" b }' "$UPG/decisions.tsv")
EOF
  [ -n "$t" ] && [ "$(blob_of "$ROOT/$1")" = "$b" ] || return 1
  case "$t" in local|keep) echo keep ;; merged) echo merged ;; *) return 1 ;; esac
}
save_decision() {  # <rel> <take>
  upg_dir "" || return 1
  { if [ -f "$UPG/decisions.tsv" ] && [ "$(sed -n 's/^# version //p' "$UPG/decisions.tsv")" = "$SRC_VER" ]; then
      p="$1" LC_ALL=C awk -F '\t' 'BEGIN { p = ENVIRON["p"] } $1 != p' "$UPG/decisions.tsv"
    else printf '# version %s\n' "$SRC_VER"; fi
    printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$(blob_of "$ROOT/$1")" "$(text_blob_of "$ROOT/$1")"; } > "$UPG/decisions.tsv.tmp" &&
    mv -f "$UPG/decisions.tsv.tmp" "$UPG/decisions.tsv"
}

: > "$WORK/cls.files"; : > "$WORK/cls.merged"; : > "$WORK/cls.kept"; : > "$WORK/cls.theirs"; : > "$WORK/cls.removed"; : > "$WORK/unresolved"
cls() { if [ $# -ge 3 ]; then printf '%s\t%s\n' "$2" "$3" >> "$WORK/cls.$1"; else printf '%s\n' "$2" >> "$WORK/cls.$1"; fi; }
waits() { case "$1" in conflict|collision|review|carry) return 0 ;; *) return 1 ;; esac; }
artifact_of() {  # artifact_of <action> <rel> -> the file under .sumela/.upgrade/ that row offers
  case "$1" in
    conflict) printf '.sumela/.upgrade/%s.merge' "$2" ;;
    collision|review) printf '.sumela/.upgrade/%s.theirs' "$2" ;;
    carry) printf '.sumela/.upgrade/%s.carry' "$2" ;;
  esac
}

write_version() {  # <version>: temp-then-rename, then re-read; a VERSION that holds it already stays as it is
  local v="$ROOT/.sumela/VERSION"
  [ "$(read_ver "$ROOT")" != "$1" ] || return 0
  manifest .sumela/VERSION || return 1
  CUR_TMP="$v.sumela-tmp.$$"
  if printf '%s\n' "$1" > "$CUR_TMP" && mv -f "$CUR_TMP" "$v"; then CUR_TMP=""; else rm -f "$CUR_TMP"; CUR_TMP=""; fi
  [ "$(read_ver "$ROOT")" = "$1" ] || { err "could not write .sumela/VERSION ($1)"; return 1; }
  manifest_wrote .sumela/VERSION 100644
}
write_record() {  # write_record <version> complete|partial [--pending-rerun]
  local ver="$1" state="$2" uc
  shift 2
  if [ "$ver" = "$SRC_VER" ] && [ "$state" = complete ]; then uc="$SRC_REF"; else uc="$BASE_COMMIT"; fi
  manifest .sumela/.last-update.json state || return 1
  sumela_record_write "$ver" "$state" "$@" --record "$REC" --base-version "$BASE_VER" --upstream-commit "$uc" \
    --files "$(cat "$WORK/cls.files")" --merged "$(cat "$WORK/cls.merged")" --kept "$(cat "$WORK/cls.kept")" \
    --theirs-over-fork "$(cat "$WORK/cls.theirs")" --removed "$(cat "$WORK/cls.removed")" ||
    { err "could not write the provenance record $REC (the reason is above)"; return 1; }
}
# write_unresolved <kind> <version>: $WORK/unresolved as .sumela/.upgrade/unresolved.tsv (none when
# empty), tied to the plan this run followed: --resolve refuses once another plan replaced it [C1].
write_unresolved() {
  if [ ! -s "$WORK/unresolved" ]; then rm -f "$UPG/unresolved.tsv"; return 0; fi
  upg_dir "" || return 1
  { printf '# kind %s\n# version %s\n# plan %s\n' "$1" "$2" "$(plan_get fingerprint)"; cat "$WORK/unresolved"; } > "$UPG/unresolved.tsv.tmp" &&
    mv -f "$UPG/unresolved.tsv.tmp" "$UPG/unresolved.tsv"
}
# updater_cmd <updater> [<word>...] [-- <note>...] -> the command that runs it again, from the
# install root, on this source, with the words, then the note. A run that came through update.ps1
# (which names itself in SUMELA_UPDATER_PS1) gets the update.ps1 beside <updater> when that one is
# v0.20.0+, and each --option word as its parameter: Windows PowerShell 5.1 parses no `&&`, and
# the `bash` on its PATH may be WSL [RU-I9]. That form is one script block, `& { ... }`: pasted
# into bash it is a syntax error, so nothing runs from the wrong directory.
ps_host() { if command -v cygpath >/dev/null 2>&1; then printf powershell; else printf pwsh; fi; }   # Windows has no pwsh by default, Unix no powershell
ps_param() {  # <word> -> --apply-plan as -ApplyPlan; any other word as it is
  case "$1" in
    --*) printf '%s' "${1#--}" | LC_ALL=C awk -F- '{ s = ""; for (i = 1; i <= NF; i++) s = s toupper(substr($i, 1, 1)) substr($i, 2); printf "-%s", s }' ;;
    *) printf '%s' "$1" ;;
  esac
}
updater_cmd() {
  local u="$1" a="" n="" w ps1 note=false
  shift
  ps1="$(dirname "$u")/update.ps1"
  if [ -n "${SUMELA_UPDATER_PS1:-}" ] && [ -f "$ps1" ] && LC_ALL=C grep -qF "$UPDATER_MARK_PS1" "$ps1"; then
    if [ -n "$SOURCE_DIR" ]; then a=" -SourceDir $(psq "$SRC")"
    elif [ "$REPO_GIVEN" = true ]; then a=" -RepoUrl $(psq "$REPO_URL")"; fi
    for w in "$@"; do
      if [ "$w" = -- ]; then note=true; elif [ "$note" = true ]; then n="$n $(ps_param "$w")"; else a="$a $(ps_param "$w")"; fi
    done
    printf '& { Set-Location -LiteralPath %s -ErrorAction Stop; %s -NoProfile -File %s%s }%s' \
      "$(psq "$ROOT")" "$(ps_host)" "$(psq "$(native_path "$ps1")")" "$a" "$n"
    return
  fi
  if [ -n "$SOURCE_DIR" ]; then a=" --source $(printf '%q' "$SRC")"
  elif [ "$REPO_GIVEN" = true ]; then a=" --repo $(printf '%q' "$REPO_URL")"; fi
  for w in "$@"; do [ "$w" = -- ] || a="$a $w"; done
  printf 'cd %s && bash %s%s' "$(printf '%q' "$ROOT")" "$(printf '%q' "$u")" "$a"
}

# --- The plan ------------------------------------------------------------------------------------
numstat() {  # <from> <to> -> "<added><TAB><removed>": the lines the change adds and removes; a missing file is empty
  local a="$1" b="$2" r
  [ -f "$a" ] || a="$WORK/empty"
  [ -f "$b" ] || b="$WORK/empty"
  # No EOL conversion: core.autocrlf would print a warning per file and change nothing counted.
  r="$(git -c core.autocrlf=false -c core.safecrlf=false diff --no-index --numstat --ignore-cr-at-eol --no-ext-diff --no-textconv \
    -- "$a" "$b" | cut -f1,2)"
  printf '%s\n' "${r:-0${TAB}0}"
}
publish_previews() {  # what each row offers under .sumela/.upgrade/; a preview a row no longer offers is retired
  local a f tf note okp=true
  while IFS="$TAB" read -r a f tf note <&3; do
    case "$a" in
      conflict)
        publish "$STAGE/$f.merge" "$f.merge" || okp=false
        if [ -f "$STAGE/$f.pin" ]; then publish "$STAGE/$f.pin" "$f.pin" || okp=false; else retire "$f.pin" || okp=false; fi
        retire "$f.theirs" && retire "$f.carry" && retire "$f.merged" || okp=false ;;
      collision|review)
        publish "$THEIRS_DIR/$tf" "$f.theirs" || okp=false
        retire "$f.merge" && retire "$f.pin" && retire "$f.carry" && retire "$f.merged" || okp=false ;;
      carry)
        publish "$STAGE/$f.carry" "$f.carry" || okp=false
        retire "$f.merge" && retire "$f.pin" && retire "$f.theirs" && retire "$f.merged" || okp=false ;;
      merge) publish "$STAGE/$f.merged" "$f.merged" || okp=false ;;
      *) retire "$f.merged" || okp=false ;;
    esac
    # A row still waiting from an earlier run gets HEAD's copy offered again, if it was cleaned away.
    case "$a" in review|carry)
      if [ ! -f "$UPG/$f.head" ] && [ -f "$WORK/pend/$f" ] && LC_ALL=C grep -qxF -- "$f" "$WORK/pending"; then
        publish "$WORK/pend/$f" "$f.head" || okp=false
      fi ;;
    esac
  done 3< "$WORK/rows"
  [ "$okp" = true ]
}
local_lines() {  # "<path><TAB><line>": the lines LOCAL adds to BASE, for each merge row (--verify-applied)
  local a f tf note
  while IFS="$TAB" read -r a f tf note <&3; do
    [ "$a" = merge ] || continue
    udiff "v$BASE_VER" "$WORK/base/$tf" yours "$(local_of "$f" "$tf")" "$f" |
      p="$f" LC_ALL=C awk 'BEGIN { p = ENVIRON["p"] } /^@@/ { h = 1; next } h && /^\+/ { print p "\t" substr($0, 2) }'
  done 3< "$WORK/rows"
}
upgrade_plan_rows() {  # $WORK/rows -> plan rows: action, path, local_blob, theirs_blob, added, removed
  local a f tf lb tb L ns
  cut -f2 "$WORK/rows" > "$WORK/rows.paths"
  root_blobs "$WORK/rows.paths" > "$WORK/rows.blobs" || return 1
  tr '\000' '\n' < "$THEIRS_DIR.ls.z" | LC_ALL=C awk -F '\t' '{ split($1, m, " "); print $2 "\t" m[3] }' > "$WORK/theirs.blobs"
  LC_ALL=C awk -F '\t' -v OFS='\t' 'FILENAME == ARGV[1] { lb[$1] = $2; next } FILENAME == ARGV[2] { tb[$1] = $2; next }
    { print $1, $2, $3, (($2 in lb) ? lb[$2] : "-"), (($3 in tb) ? tb[$3] : "-") }' \
    "$WORK/rows.blobs" "$WORK/theirs.blobs" "$WORK/rows" > "$WORK/rows.j" || return 1
  while IFS="$TAB" read -r a f tf lb tb <&3; do
    L="$ROOT/$f"
    if [ "$SELF_HEAL" = true ]; then L="$(local_of "$f" "$tf")"; [ "$L" = "$ROOT/$f" ] || lb="$(blob_of "$L")"; fi
    case "$a" in
      same|keep|keep-removed|floor) ns="0${TAB}0" ;;
      merge)        ns="$(numstat "$L" "$STAGE/$f.merged")" ;;
      remove|carry) ns="$(numstat "$L" "$WORK/empty")" ;;
      *)            ns="$(numstat "$L" "$THEIRS_DIR/$tf")" ;;
    esac
    printf '%s\t%s\t%s\t%s\t%s\n' "$a" "$f" "$lb" "$tb" "$ns"
  done 3< "$WORK/rows.j"
}
# fingerprint <plan-body>: the plan holds for exactly this tree, this source and this body. The
# record counts by what decides the rows, not by "files", which tools (the migration ledgers) add to;
# except in a self-heal under an older updater's record, whose "files" decide the rows.
fingerprint() {
  local kind
  kind="$(sed -n 's/^# kind //p' "$1")"
  { printf '%s\n' .sumela/VERSION .gitignore .sumela/.upgrade/decisions.tsv
    k="$kind" LC_ALL=C awk -F '\t' 'BEGIN { k = ENVIRON["k"] } /^#/ || $1 == "gitignore" { next } { print $2 }
      $1 == "merge" { print ".sumela/.upgrade/" $2 ".merged" }
      k == "recover" && $1 == "keep" { print ".sumela/.upgrade/" $2 ".ours" }' "$1"; } > "$WORK/fp.paths"
  root_blobs "$WORK/fp.paths" > "$WORK/fp.blobs" || return 1
  { [ "$kind" = recover ] || printf 'src %s\nbase %s\n' "$SRC_REF" "${BASE_REF:--}"
    printf 'head %s\nrecord %s %s %s %s\n' "$(head_commit)" "$REC_SCHEMA" "$REC_VER" "$(rec_get upstream_commit)" "$REC_OPEN"
    rec_get kept
    [ "$OLDPASS_KNOWN" != true ] || { echo oldpass; cat "$WORK/oldpass"; }
    cat "$WORK/fp.blobs" "$1"; } | git hash-object --stdin
}
write_plan() {  # <kind> <rows> [<header>...]: .sumela/.upgrade/plan.tsv; the previews it names are published already
  local kind="$1" rows="$2" h fp
  shift 2
  upg_dir "" || return 1
  { printf '# sumela-update plan\n# kind %s\n' "$kind"
    for h in "$@"; do printf '# %s\n' "$h"; done
    LC_ALL=C awk '{ print "gitignore\t" $0 "\t-\t-\t1\t0" }' "$WORK/gi.missing"
    cat "$rows"; } > "$WORK/plan.body" || return 1
  fp="$(fingerprint "$WORK/plan.body")" && [ -n "$fp" ] || return 1
  { cat "$WORK/plan.body"; printf '# fingerprint %s\n' "$fp"; } > "$UPG/plan.tsv.tmp" && mv -f "$UPG/plan.tsv.tmp" "$UPG/plan.tsv"
}
check_plan() {  # exit 4 unless plan.tsv still holds for this tree and this source
  local want
  LC_ALL=C sed '/^# fingerprint /d' "$UPG/plan.tsv" > "$WORK/plan.body"
  want="$(plan_get fingerprint)"
  if [ -z "$want" ] || [ "$(fingerprint "$WORK/plan.body")" != "$want" ]; then
    # The plan of an upgrade that is complete: the tree changed because the plan was applied [M-b].
    if plan_stamped; then
      _done="the upgrade to v$SRC_VER this plan describes is complete (--verify-applied checks the files)"
      if [ "$MODE" = plan-check ]; then echo "plan ok: applied: $_done"; else ok "Nothing to apply: $_done."; fi
      exit 0
    fi
    err "The tree or the source changed since --plan (or the plan was edited): re-run --plan. Nothing was written."
    exit 4
  fi
}
plan_counts() {  # <plan or rows> -> "3 apply, 1 merge, ..." in the order of first appearance
  LC_ALL=C awk -F '\t' '/^#/ || $1 == "same" { next } { n[$1]++; if (!($1 in o)) { o[$1] = ++k; w[k] = $1 } }
    END { for (i = 1; i <= k; i++) s = s (i > 1 ? ", " : "") n[w[i]] " " w[i]; print (k ? s : "no change") }' "$1"
}
plan_artifacts() {  # the previews, local-lines.tsv and plan.tsv of the rows (the plan this run follows)
  publish_previews || return 1
  if [ "$MODE" = plan ] && [ "$SELF_HEAL" = true ]; then heal_working_tree previews || return 1; fi
  upg_dir "" && local_lines > "$UPG/local-lines.tsv" || return 1
  upgrade_plan_rows > "$WORK/plan.rows" || return 1
  write_plan upgrade "$WORK/plan.rows" "source $SRC" "version $SRC_VER $SRC_REF" "base $BASE_VER ${BASE_COMMIT:--}" \
    ${SRC_RC_TAG:+"candidate $SRC_RC_TAG"} ${ROLLBACK_TO:+"rollback $ROLLBACK_TO"} || return 1
  if [ "$MODE" = plan ] && [ -s "$WORK/notes" ]; then cp "$WORK/notes" "$UPG/notes.txt"; else rm -f "$UPG/notes.txt"; fi
}
cap_list() {  # <cap> < lines -> "a, b, c" within about <cap> bytes, then "(+N more)"
  LC_ALL=C awk -v cap="$1" '{ if (length(s) + length($0) + 2 <= cap) s = s (s != "" ? ", " : "") $0; else more++ }
    END { printf "%s%s\n", s, (more ? (s != "" ? " " : "") "(+" more " more)" : "") }'
}
memory_in_use() {  # the Qdrant plugin ran on this machine, here or in the main checkout, which every worktree shares
  local c
  [ ! -d "$ROOT/.sumela/_migration" ] || return 0
  [ "$IN_GIT" = true ] || return 1
  c="$(git -C "$ROOT" rev-parse --path-format=absolute --git-common-dir 2>/dev/null | tr -d '\r')"
  case "$c" in */.git) [ -d "${c%/.git}/${PREFIX}.sumela/_migration" ] ;; *) return 1 ;; esac
}
plan_sections() {  # <list cap>: the summary's lines after the rows (each list within about <cap> bytes)
  local a n l
  LC_ALL=C awk -F '\t' '$1 == "merge" && $2 ~ /\.md(\.template)?$/ { print $2 }' "$WORK/rows" > "$WORK/sum.instr"
  if [ -s "$WORK/sum.instr" ]; then
    # [RQ-21] a clean merge can still contradict itself: each one is reviewed.
    echo "  Merged instruction files: review each .merged against yours and upstream's, one by one: $(cap_list $(($1 * 2)) < "$WORK/sum.instr")"
  fi
  if [ -s "$WORK/gi.missing" ]; then
    echo "  .gitignore gains $(LC_ALL=C awk 'END { print NR }' "$WORK/gi.missing") line(s) (--without gitignore declines them): $(cap_list "$1" < "$WORK/gi.missing")"
  fi
  a="$(p="$SCHEMA_LIVE" LC_ALL=C awk -F '\t' 'BEGIN { p = ENVIRON["p"] } $2 == p && $1 != "same" { print $1 }' "$WORK/rows")"
  [ -z "$a" ] || echo "  Schema:   $SCHEMA_LIVE is a $a row (--without schema declines it)"
  n="$(LC_ALL=C awk -F '\t' -v g="$IGNORED_NOTE" '$1 == "readd" && $4 != g { n++ } END { print n + 0 }' "$WORK/rows")"
  [ "$n" -eq 0 ] || echo "  $n file(s) you deleted come back (readd; --without readd keeps them deleted)"
  n="$(LC_ALL=C awk -F '\t' -v g="$IGNORED_NOTE" '$1 == "readd" && $4 == g { n++ } END { print n + 0 }' "$WORK/rows")"
  [ "$n" -eq 0 ] || echo "  $n file(s) your .gitignore ignores, never committed here, are written but not staged (readd; --without readd leaves them out)"
  if [ -f "$THEIRS_DIR/scripts/sumela-registry-parity.sh" ] && [ -f "$ROOT/.sumela/SKILL_REGISTRY.md" ]; then
    echo "  Registry parity now: $(parity_status "$THEIRS_DIR/scripts/sumela-registry-parity.sh"). --apply-plan never syncs: bash scripts/sumela-registry-parity.sh --sync"
  fi
  [ ! -f "$ROOT/$QDRANT_MIG" ] || ! memory_in_use ||
    echo "  Memory:   no step: each developer's next pull or checkout (the post-merge and post-checkout hooks) migrates their local Qdrant collections once; --apply-plan never does. Now, on this machine: python3 $QDRANT_MIG (--dry-run first)"
  if [ -s "$WORK/notes" ]; then
    echo "  Notes:    $(LC_ALL=C awk 'END { print NR }' "$WORK/notes") warning(s), all in .sumela/.upgrade/notes.txt: $(cap_list "$1" < "$WORK/notes")"
  fi
  # The IDE mirrors carry the prompt verbatim: a changed prompt leaves them behind [RU-I11].
  a="$(p=.sumela/sumela-prompt.md LC_ALL=C awk -F '\t' 'BEGIN { p = ENVIRON["p"] } $2 == p { print $1 }' "$WORK/rows")"
  case "$a" in ''|same|keep) return 0 ;; esac
  [ -f "$ROOT/.sumela/mirrors.conf" ] || return 0
  sed 's/#.*//' "$ROOT/.sumela/mirrors.conf" | tr -d '\r' | LC_ALL=C awk '{ gsub(/^[ \t]+|[ \t]+$/, "") } $0 != ""' > "$WORK/sum.mirrors"
  [ -s "$WORK/sum.mirrors" ] || return 0
  echo "  IDE mirrors of the prompt to re-sync (bash scripts/sync-mirrors.sh): $(cap_list "$1" < "$WORK/sum.mirrors")"
  have_python ||
    echo "  ${YELLOW}[WARN]${RESET} python3 is not installed: sync-mirrors.sh cannot re-sync them, and its --check passes anyway"
}
parity_status() {  # <parity script> -> its summary line ("<n> checked, <m> out of parity ..."), else its last line [rev2-6]
  bash "$1" --check < /dev/null > "$WORK/parity.out" 2>&1
  { LC_ALL=C grep -E '^sumela-registry-parity: [0-9]+ checked' "$WORK/parity.out" || tail -1 "$WORK/parity.out"; } |
    tail -1 | sed 's/^sumela-registry-parity: //' | cut -c1-140
}
# procedure_first: an upgrade planned in the main checkout, to a release that ships the migration
# procedure (upgrade.md: its worktree, parity, mirror and version steps). In a linked worktree, where
# that procedure plans and applies, the plan names --apply-plan as before.
procedure_first() {
  local gd cd
  [ "$IN_GIT" = true ] && [ -z "$ROLLBACK_TO" ] && ver_gt "$SRC_VER" "$BASE_VER" || return 1
  LC_ALL=C grep -q '^```sumela-step' "$THEIRS_DIR/scripts/sumela-migrations/upgrade.md" 2>/dev/null || return 1
  gd="$(git -C "$ROOT" rev-parse --path-format=absolute --git-dir 2>/dev/null)" &&
    cd="$(git -C "$ROOT" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" && [ "$gd" = "$cd" ]
}
# plan_summary: about 1.4 KB at most, however many rows: with the run's other lines, under 2 KB.
# The header, the sections and the command come first; the rows get the bytes that are left.
plan_summary() {
  local s="$WORK/sum" left n
  { echo ""
    echo "${BOLD}=== SumelaOS core update plan: ${BASE_VER} → ${SRC_VER} ===${RESET}"
    if [ "$HAVE_BASE" = true ]; then echo "  Base:     $BASE_LABEL (${BASE_COMMIT:0:12})"; else warn "Base: $(printf '%s' "$BASE_NOTE" | cut -c1-160)"; fi
    [ -z "$SRC_RC_TAG" ] || echo "  Source:   $SRC_RC_TAG, a release candidate: for a canary only; the team upgrades from v$SRC_VER once it is tagged"
    echo "  Files:    $(plan_counts "$WORK/plan.body")"; } > "$s.head"
  # A pre-0.20 updater's hand-off (scripts/lib/sumela-gitignore.sh) runs in the checkout it was
  # started from, usually the base branch: the plan is applied only by the upgrade procedure, in
  # its own worktree and branch, so the plan names that procedure, not --apply-plan here.
  if [ "${SUMELA_UPDATER_HANDOFF:-}" = 1 ]; then
    echo "Plan: .sumela/.upgrade/plan.tsv (previews are read-only). Do not apply it here: ask your agent to upgrade by $SRC/scripts/sumela-migrations/README.md, which applies the plan on an upgrade branch in its own worktree." > "$s.foot"
  elif procedure_first; then
    # The release's repo steps go beyond the files: applied here, they would be skipped.
    n="$SRC/scripts/sumela-migrations/README.md"
    [ "$SRC_FROM_CLONE" != true ] || n="the release's scripts/sumela-migrations/README.md"
    echo "Plan: .sumela/.upgrade/plan.tsv (previews are read-only). This release has migration steps beyond these files, and this is the main checkout: do not apply it here; ask your agent to upgrade by $n, on an upgrade branch in its own worktree." > "$s.foot"
  else
    echo "Plan: .sumela/.upgrade/plan.tsv (previews are read-only; edit only a .merge). Apply it: $(updater_cmd "$UPDATER_DIR/$UPDATER_NAME" --apply-plan)" > "$s.foot"
  fi
  plan_sections 120 > "$s.fixed"
  [ $(($(cat "$s.head" "$s.fixed" "$s.foot" | wc -c))) -le 1280 ] || plan_sections 40 > "$s.fixed"
  left=$((1400 - $(cat "$s.head" "$s.fixed" "$s.foot" | wc -c)))
  [ "$left" -ge 120 ] || left=120
  cat "$s.head"
  # The rows that wait for a decision first: a cut never hides one behind kept forks [N8].
  p="$WORK/standing" LC_ALL=C awk -F '\t' -v cap="$left" '
    BEGIN { f = ENVIRON["p"]; while ((getline l < f) > 0) { split(l, s, "\t"); d[s[1]] = s[2] } }
    $1 == "same" || $1 == "add" || $1 == "apply" || ($1 == "merge" && $2 ~ /\.md(\.template)?$/) { next }
    { line = sprintf("    %-12s %s%s%s", $1, $2, ($4 != "" ? "  (" $4 ")" : ""), (($2 in d) ? "  (decided: " d[$2] ")" : ""))
      if (length(line) > 160) line = substr(line, 1, 157) "..."
      if ($1 == "conflict" || $1 == "collision" || $1 == "review" || $1 == "carry") w[++nw] = line; else o[++no] = line }
    function put(line) { if (used + length(line) + 1 > cap) { more++; return } used += length(line) + 1; print line }
    END { for (i = 1; i <= nw; i++) put(w[i]); for (i = 1; i <= no; i++) put(o[i])
          if (more) printf "    ... and %d more row(s) in .sumela/.upgrade/plan.tsv\n", more }' "$WORK/rows"
  cat "$s.fixed" "$s.foot"
}

# --- --resolve: one row that waits ---------------------------------------------------------------
index_mode() {  # <rel> -> 755 or 644, from the install's git index
  case "$(git --literal-pathspecs -C "$ROOT" ls-files -s -- "$1" 2>/dev/null | cut -d' ' -f1)" in 100755) echo 755 ;; *) echo 644 ;; esac
}
drop_unresolved() {  # <rel>: settled, so it no longer waits
  p="$1" LC_ALL=C awk -F '\t' 'BEGIN { p = ENVIRON["p"] } $2 != p' "$UPG/unresolved.tsv" > "$UPG/unresolved.tsv.tmp" &&
    mv -f "$UPG/unresolved.tsv.tmp" "$UPG/unresolved.tsv" || { err "could not update .sumela/.upgrade/unresolved.tsv"; exit 1; }
}
n_unresolved() { LC_ALL=C awk '!/^#/ { n++ } END { print n + 0 }' "$UPG/unresolved.tsv"; }
list_unresolved() { LC_ALL=C awk -F '\t' '!/^#/ { printf "  %-10s %s   (%s)\n", $1, $2, $3 }' "$UPG/unresolved.tsv"; }
resolve_row() {
  local f="$RESOLVE_PATH" a kind target tf n pend="" lb
  [ -f "$UPG/unresolved.tsv" ] || { err "Nothing waits for a decision (no .sumela/.upgrade/unresolved.tsv): run --apply-plan first."; exit 2; }
  kind="$(sed -n 's/^# kind //p' "$UPG/unresolved.tsv")"; target="$(sed -n 's/^# version //p' "$UPG/unresolved.tsv")"
  a="$(p="$f" LC_ALL=C awk -F '\t' 'BEGIN { p = ENVIRON["p"] } !/^#/ && $2 == p { print $1; exit }' "$UPG/unresolved.tsv")"
  [ -n "$a" ] || { err "$f does not wait for a decision. These do:"; list_unresolved; exit 2; }
  case "$a:$TAKE" in
    carry:keep|carry:drop) ;;
    carry:*) err "$f is a carry row: --take keep (the orphan stays) or --take drop (once you moved its hunks)"; exit 2 ;;
    *:keep|*:drop) err "--take keep and drop settle a carry row; $f is a $a row: --take merged, local or theirs"; exit 2 ;;
    conflict:*|collision:*|review:*) ;;
    *) err "$f could not be written in the last run ($a): fix the cause, then re-run --plan and --apply-plan"; exit 2 ;;
  esac
  case "$TAKE" in
    theirs) [ "$CONFIRM_PATH" = "$f" ] || { err "--take theirs replaces your copy of $f with upstream's: confirm it with --confirm-path $f"; exit 2; } ;;
    drop)   [ "$CONFIRM_PATH" = "$f" ] || { err "--take drop deletes $f: confirm it with --confirm-path $f"; exit 2; } ;;   # [M7]
  esac
  # The rows wait from the run that followed the plan in plan.tsv; a later --plan replaced it [C1].
  if [ "$(sed -n 's/^# plan //p' "$UPG/unresolved.tsv")" != "$(plan_get fingerprint)" ]; then
    err "These rows wait from a run that followed another plan (--plan ran since): nothing was decided."
    err "  Apply the plan in .sumela/.upgrade/plan.tsv first ($(updater_cmd "$UPDATER_DIR/$UPDATER_NAME" --apply-plan)); decisions you took stand."
    exit 2
  fi
  [ "$kind" != recover ] || resolve_recovered "$f"
  [ "$target" = "$SRC_VER" ] || { err "These rows wait for the upgrade to v$target; this source is v$SRC_VER."; exit 2; }
  [ "$SELF_HEAL" != true ] || { err "VERSION and HEAD disagree again (did an older updater run?): re-run --plan."; exit 2; }
  # A re-tagged release would install bytes nobody reviewed [M7].
  [ "$(plan_get version | cut -d' ' -f2)" = "$SRC_REF" ] ||
    { err "The source's v$SRC_VER is commit ${SRC_REF:0:12}, not the one the plan was made from: re-run --plan. Nothing was decided."; exit 2; }
  # VERSION is stamped only over a tree that holds the upgrade: a file the run installed, merged or
  # removed that is back to its old copy (git checkout, git stash) refuses every decision [C1].
  stale_rows strict > "$WORK/stale" || exit 1
  if [ -s "$WORK/stale" ]; then
    err "These files no longer hold what the upgrade wrote (reverted, stashed, or changed since?): nothing was decided."
    LC_ALL=C awk -F '\t' '{ printf "  %-10s %s\n", $1, $2 }' "$WORK/stale"
    err "  Re-run --plan, then --apply-plan (they take a change of yours in as yours); decisions you already took stand:"
    err "    $(updater_cmd "$UPDATER_DIR/$UPDATER_NAME" --plan)"
    err "    $(updater_cmd "$UPDATER_DIR/$UPDATER_NAME" --apply-plan)"
    exit 2
  fi
  tf="$f"; [ "$f" != "$SCHEMA_LIVE" ] || tf="$SCHEMA_SRC"
  if [ "$TAKE" = merged ]; then
    # .merge was made from the file as the plan saw it: a later edit of the file would be lost [M7].
    lb="$(plan_field "$f" 3)"
    if [ -n "$lb" ] && [ "$(blob_of "$ROOT/$f")" != "$lb" ]; then
      err "$f changed since --plan: installing .merge would drop that change. Put it into $(artifact_of conflict "$f"), or keep yours (--take local), or re-run --plan."
      exit 2
    fi
  fi
  case "$TAKE" in
    merged) merged_ok "$f" || exit 2
            install_file "$UPG/$f.merge" "$f" "$(theirs_mode "$tf")" || exit 1
            cls merged "$f"; ok "merged  $f (your edited merge)" ;;
    local)  cls kept "$f" conflict:local; ok "kept    $f (your decision)" ;;
    theirs) install_file "$THEIRS_DIR/$tf" "$f" "$(theirs_mode "$tf")" || exit 1
            cls theirs "$f"; ok "replaced $f with upstream's copy (your decision)" ;;
    keep)   cls kept "$f" removed-upstream; ok "kept    $f (retired upstream; your decision)" ;;
    drop)   remove_file "$f" || exit 1
            cls removed "$f"; ok "removed $f (your decision; its hunks stay in $(artifact_of carry "$f"))" ;;
  esac
  if [ -f "$ROOT/$f" ] && lacks_mark "$f" "$ROOT/$f"; then old_updater_warning "$f"; fi
  rm -f "$UPG/$f.head"
  save_decision "$f" "$TAKE" || warn "could not record the decision in .sumela/.upgrade/decisions.tsv"
  drop_unresolved "$f"
  n="$(n_unresolved)"
  # A record that waits for a new updater's re-run keeps waiting, unless this run is that updater.
  if [ "$(rec_get pending_rerun)" = true ] && [ "$RUNNING_IS_THEIRS" != true ] &&
     ! same_text "$WORK/running-updater" "$ROOT/scripts/update.sh"; then pend=--pending-rerun; fi
  if [ "$n" -gt 0 ]; then
    # shellcheck disable=SC2086
    write_record "$BASE_VER" partial $pend || exit 1
    warn "Partial upgrade: $n file(s) still wait for a decision (VERSION stays $BASE_VER):"
    list_unresolved
    exit 3
  fi
  rm -f "$UPG/unresolved.tsv"
  if [ -n "$pend" ]; then
    write_record "$BASE_VER" complete --pending-rerun || exit 1
    warn "Every row is decided; the new updater finishes the upgrade (VERSION stays $BASE_VER): $(updater_cmd "$ROOT/scripts/update.sh")"
    exit 3
  fi
  # The record first: a cut before VERSION then leaves a record of this version, never the sign of
  # an older updater's pass (VERSION ahead of a record that does not vouch for it) [M6].
  # decisions.tsv stays: --verify-applied checks each decided file as the decision left it [rev2-1].
  write_record "$SRC_VER" complete && write_version "$SRC_VER" || exit 1
  rm -f "$ROOT/.sumela/.update-check"
  ok "Core updated to ${SRC_VER}${RC_STAMP}: every row is decided."
  exit 0
}
resolve_recovered() {  # <rel>: a row of a --recover-forks plan (VERSION and the record are not its business)
  local f="$1"
  case "$TAKE" in
    merged) merged_ok "$f" nopins || exit 2
            install_file "$UPG/$f.merge" "$f" "$(index_mode "$f")" || exit 1; ok "merged  $f (your edited merge)" ;;
    local)  [ -f "$UPG/$f.ours" ] || { err ".sumela/.upgrade/$f.ours is gone: re-run --recover-forks"; exit 2; }
            install_file "$UPG/$f.ours" "$f" "$(index_mode "$f")" || exit 1; ok "restored $f (your fork, as it was)" ;;
    theirs) ok "kept    $f as it is now (your decision)" ;;
  esac
  drop_unresolved "$f"
  if [ "$(n_unresolved)" -gt 0 ]; then warn "$(n_unresolved) recovered file(s) still wait for a decision:"; list_unresolved; exit 3; fi
  rm -f "$UPG/unresolved.tsv"
  ok "Every recovered fork is decided: review git diff, then commit."
  exit 0
}

# --- --recover-forks: forks an older updater overwrote and committed [RU-C2] -----------------------
# OURS is the parent of the newest commit that changed .sumela/VERSION (or --from), BASE the release
# OURS was on, THEIRS each file as it is now. The paths: those the older updater's (pre-0.20) record
# lists, else every CORE path that changed since OURS. Its plan restores (keep) or merges the forks;
# VERSION and the record stay.
was_template() {  # <file>: some release up to the source's shipped exactly this _SCHEMA.md template (CRs aside)
  local id
  id="$(tr -d '\r' < "$1" | git hash-object --no-filters --stdin)" || return 1
  git -C "$SRC" log -m --no-renames --format= --raw --no-abbrev "$SRC_REF" -- "$SCHEMA_SRC" |
    id="$id" LC_ALL=C awk 'BEGIN { id = ENVIRON["id"] } /^:/ && ($3 == id || $4 == id) { f = 1 } END { exit !f }'
}
recover_forks() {
  local ours bump pv from p O B T a note rc have_b=false d="$WORK/rm" okp=true ns c
  [ "$IN_GIT" = true ] || { err "--recover-forks needs the install inside a git repository"; exit 1; }
  if [ -n "$FROM_COMMIT" ]; then
    ours="$(git -C "$ROOT" rev-parse -q --verify "$FROM_COMMIT^{commit}")" || { err "--from $FROM_COMMIT: no such commit here"; exit 1; }
  else
    bump="$(git -C "$ROOT" log -1 --format=%H -- .sumela/VERSION)"
    [ -n "$bump" ] || { err "No commit changed .sumela/VERSION: nothing to recover."; exit 1; }
    ours="$(git -C "$ROOT" rev-parse -q --verify "$bump^")" ||
      { err "The commit that changed .sumela/VERSION (${bump:0:12}) has no parent: pass --from <the commit that held your forks>."; exit 1; }
  fi
  pv="$(git -C "$ROOT" show "$ours:./.sumela/VERSION" 2>/dev/null | tr -d '[:space:]')"
  [ -n "$pv" ] || { err "${ours:0:12} has no .sumela/VERSION: pass --from <the commit that held your forks>."; exit 1; }
  if [ "$REC_OK" = true ] && [ "$REC_SCHEMA" != 2 ] && [ "$REC_VER" = "$LOCAL_VER" ]; then
    # v0.16 to v0.18 copied the template over the live _SCHEMA.md and did not list it
    { sumela_record_files "$REC"; printf '%s\n' "$SCHEMA_LIVE"; } > "$WORK/rf.paths"; from="the paths the older updater's record lists"
  else
    # shellcheck disable=SC2086
    git -C "$ROOT" -c core.quotepath=off diff --no-renames --name-only --relative "$ours" HEAD -- $CORE_PATHS "$SCHEMA_LIVE" > "$WORK/rf.paths" ||
      { err "git cannot compare ${ours:0:12} with HEAD"; exit 1; }
    from="the CORE paths changed since ${ours:0:12}"
  fi
  LC_ALL=C sort -u "$WORK/rf.paths" > "$WORK/rf.sorted"
  # A fork you replaced with upstream's copy on purpose (--take theirs) is never merged back [M8].
  rec_get theirs_over_fork > "$WORK/rf.theirs"
  if [ -s "$WORK/rf.theirs" ]; then
    LC_ALL=C awk 'FILENAME == ARGV[1] { t[$0] = 1; next } ($0 in t) { print > "/dev/stderr"; next } { print }' \
      "$WORK/rf.theirs" "$WORK/rf.sorted" > "$WORK/rf.left" 2> "$WORK/rf.out" && mv -f "$WORK/rf.left" "$WORK/rf.sorted"
    [ ! -s "$WORK/rf.out" ] || info "Left out, as you took upstream's copy on purpose (theirs_over_fork): $(tr '\n' ' ' < "$WORK/rf.out")"
  fi
  # shellcheck disable=SC2086
  materialize_index "$ROOT" "$ours:$PREFIX" "$WORK/rours" $CORE_PATHS "$SCHEMA_LIVE" || { err "cannot read ${ours:0:12}'s copy of the install in full"; exit 1; }
  have_rev "refs/tags/v$pv" || fetch_into_src "tag v$pv" "refs/tags/v$pv:refs/tags/v$pv" || true
  # shellcheck disable=SC2086
  if have_rev "refs/tags/v$pv" && materialize "$SRC" "refs/tags/v$pv" "$WORK/rbase" $CORE_PATHS && [ "$(read_ver "$WORK/rbase")" = "$pv" ]; then
    have_b=true
  else
    warn "The source has no full v$pv tree: every overwritten fork waits for your review."
  fi
  : > "$WORK/rows"; mkdir -p "$d"
  while IFS= read -r p <&3; do
    [ -n "$p" ] && { is_core_path "$p" || [ "$p" = "$SCHEMA_LIVE" ]; } || continue
    O="$WORK/rours/$p" B="$WORK/rbase/$p" T="$ROOT/$p" note=""
    # The live _SCHEMA.md: an older updater copies its template over it, so the template is its base.
    [ "$p" != "$SCHEMA_LIVE" ] || B="$WORK/rbase/$SCHEMA_SRC"
    [ -f "$O" ] && [ -f "$T" ] && [ ! -L "$T" ] || continue     # added by that updater, or gone since
    if same_text "$O" "$T"; then a=same
    elif [ "$have_b" != true ]; then a=review; note="no base v$pv"
    elif [ ! -f "$B" ]; then a=review; note="v$pv did not ship it"
    elif same_text "$O" "$B"; then a=apply                       # never forked: it stays as it is
    elif [ "$p" = "$SCHEMA_LIVE" ] && was_template "$O"; then a=apply   # an earlier release's template: no fork either
    elif same_text "$T" "$B"; then a=keep                        # the fork comes back
    elif is_binary "$O" || is_binary "$T"; then a=review; note="binary file"
    else
      mkdir -p "$(dirname "$STAGE/$p")"
      tr -d '\r' < "$O" > "$d/local"; tr -d '\r' < "$B" > "$d/base"; tr -d '\r' < "$T" > "$d/theirs"
      git merge-file -L yours -L "base v$pv" -L "now v$LOCAL_VER" "$d/local" "$d/base" "$d/theirs" >&2; rc=$?
      if [ "$rc" -eq 0 ]; then mv -f "$d/local" "$STAGE/$p.merged"; a=merge
      elif [ "$rc" -lt 128 ]; then mv -f "$d/local" "$STAGE/$p.merge"; a=conflict
      else a=review; note="git merge-file failed (exit $rc)"; fi
    fi
    # A pre-0.20 updater never comes back: it overwrites forks on an empty answer [updater-floor].
    case "$a" in
      same|apply) ;;
      *) c="$O"; [ "$a" != merge ] || c="$STAGE/$p.merged"
         if lacks_mark "$p" "$c"; then a=floor; note="your copy predates v0.20.0: the current one stays"; fi ;;
    esac
    printf '%s\t%s\t%s\t%s\n' "$a" "$p" "$p" "$note" >> "$WORK/rows"
  done 3< "$WORK/rf.sorted"
  if ! LC_ALL=C awk -F '\t' '$1 != "same" && $1 != "apply" { f = 1 } END { exit !f }' "$WORK/rows"; then
    ok "Nothing to recover: no fork among $from was overwritten since ${ours:0:12} (v$pv)."
    exit 0
  fi
  while IFS="$TAB" read -r a p _tf note <&3; do
    case "$a" in
      keep|review) publish "$WORK/rours/$p" "$p.ours" || okp=false ;;
      merge)       publish "$STAGE/$p.merged" "$p.merged" || okp=false ;;
      conflict)    publish "$WORK/rours/$p" "$p.ours" && publish "$STAGE/$p.merge" "$p.merge" || okp=false ;;
    esac
  done 3< "$WORK/rows"
  [ "$okp" = true ] || { err "could not write the previews under .sumela/.upgrade/; nothing else was written"; exit 1; }
  while IFS="$TAB" read -r a p _tf note <&3; do
    O="$WORK/rours/$p" T="$ROOT/$p"
    case "$a" in same|apply|floor) ns="0${TAB}0" ;; merge) ns="$(numstat "$T" "$STAGE/$p.merged")" ;; *) ns="$(numstat "$T" "$O")" ;; esac
    printf '%s\t%s\t%s\t%s\t%s\n' "$a" "$p" "$(blob_of "$O")" "$(blob_of "$T")" "$ns"
  done 3< "$WORK/rows" > "$WORK/plan.rows"
  : > "$WORK/gi.missing"
  write_plan recover "$WORK/plan.rows" "ours $ours" "version $LOCAL_VER" "base $pv" ||
    { err "could not write .sumela/.upgrade/plan.tsv"; exit 1; }
  echo ""
  echo "${BOLD}=== SumelaOS fork recovery: your forks at ${ours:0:12} (v$pv) → the files as committed (v$LOCAL_VER) ===${RESET}"
  echo "  Paths:    $from"
  echo "  Files:    $(plan_counts "$WORK/rows")"
  LC_ALL=C awk -F '\t' '$1 == "same" || $1 == "apply" { next } { printf "    %-12s %s%s\n", $1, $2, ($4 != "" ? "  (" $4 ")" : "") }' "$WORK/rows"
  echo "Plan: .sumela/.upgrade/plan.tsv (a fork that comes back: <path>.ours; a merge: <path>.merged). Apply it: $(updater_cmd "$UPDATER_DIR/$UPDATER_NAME" --apply-plan)"
  if LC_ALL=C awk -F '\t' '$1 == "conflict" || $1 == "review" { f = 1 } END { exit !f }' "$WORK/rows"; then exit 3; fi
  exit 0
}
apply_recover_plan() {  # exactly the --recover-forks plan: its previews go in; VERSION and the record stay
  local a f lb tb rest n=0
  : > "$WORK/unresolved"
  while IFS="$TAB" read -r a f lb tb rest <&3; do
    case "$a" in
      '#'*|same|apply) ;;
      floor) ok "kept    $f (your copy predates v0.20.0)" ;;
      keep)  if install_file "$UPG/$f.ours" "$f" "$(index_mode "$f")"; then ok "restored $f (your fork)"; n=$((n + 1)); else FAILED=true; fi ;;
      merge) if install_file "$UPG/$f.merged" "$f" "$(index_mode "$f")"; then ok "merged  $f (your fork's lines are back)"; n=$((n + 1)); else FAILED=true; fi ;;
      conflict) printf '%s\t%s\t.sumela/.upgrade/%s.merge\n' "$a" "$f" "$f" >> "$WORK/unresolved" ;;
      *)        printf '%s\t%s\t.sumela/.upgrade/%s.ours\n' "$a" "$f" "$f" >> "$WORK/unresolved" ;;
    esac
  done 3< "$WORK/plan.body"
  write_unresolved recover "$LOCAL_VER" || warn "could not write .sumela/.upgrade/unresolved.tsv"
  [ "$FAILED" != true ] || { err "Some files could not be written (above): fix the cause, then re-run --recover-forks."; exit 1; }
  if [ -s "$WORK/unresolved" ]; then
    warn "Recovered $n fork(s); $(LC_ALL=C awk 'END { print NR }' "$WORK/unresolved") file(s) wait for your decision:"
    LC_ALL=C awk -F '\t' '{ printf "  %-10s %s   (%s)\n", $1, $2, $3 }' "$WORK/unresolved"
    warn "  Decide each: $(updater_cmd "$UPDATER_DIR/$UPDATER_NAME" --resolve '<path>' --take 'merged|local|theirs' -- '(theirs:' --confirm-path '<path>)')"
    exit 3
  fi
  ok "Recovered $n fork(s); VERSION and the record are unchanged. Review git diff, then commit."
  exit 0
}

# plan_rows_ok: every row of plan.tsv is one a plan of this updater holds: a known action on a CORE
# path (or the live schema) that fits the release (a removal only of a path it retires), a .gitignore
# line from the release's list. The fingerprint is a plain hash, so a hand-made row with a fresh one
# passes it; this does not [I4].
plan_rows_ok() {
  local a p tf bad="" theirs_all removed_set base_set="$NL" gi_set list="$THEIRS_DIR/scripts/lib/sumela-removed-files.list"
  theirs_all="$NL$(cut -f2 "$THEIRS_DIR.ls")$NL"
  removed_set="$NL$(if [ -f "$list" ]; then LC_ALL=C awk -F '\t' '{ sub(/\r$/, "") } !/^[ \t]*(#|$)/ { print $2 }' "$list"; fi)$NL"
  if [ -n "$ROLLBACK_TO" ] && [ -f "$WORK/base.ls" ]; then base_set="$NL$(cut -f2 "$WORK/base.ls")$NL"; fi
  gi_set="$NL$(managed_gitignore_lines | tr -d '\r')$NL"
  while IFS="$TAB" read -r a p _rest <&3; do
    case "$a" in '#'*|'') continue ;; esac
    if [ "$a" = gitignore ]; then in_set "$gi_set" "$p" || bad="$a $p"
    elif [ "$PLAN_KIND" = recover ]; then
      case "$a" in same|apply|keep|merge|conflict|review) is_core_path "$p" || [ "$p" = "$SCHEMA_LIVE" ] || bad="$a $p" ;; floor) is_updater "$p" || bad="$a $p" ;; *) bad="$a $p" ;; esac
    elif [ "$p" != "$SCHEMA_LIVE" ] && ! is_core_path "$p"; then bad="$a $p"
    else
      tf="$p"; [ "$p" != "$SCHEMA_LIVE" ] || tf="$SCHEMA_SRC"
      case "$a" in
        same|add|readd|apply|merge|keep|conflict|collision|review) in_set "$theirs_all" "$tf" || bad="$a $p" ;;
        schema) { [ "$p" = "$SCHEMA_LIVE" ] && in_set "$theirs_all" "$tf"; } || bad="$a $p" ;;
        remove|keep-removed|carry)
          { [ "$p" != "$SCHEMA_LIVE" ] && ! in_set "$theirs_all" "$p" && { in_set "$removed_set" "$p" || in_set "$base_set" "$p"; }; } || bad="$a $p" ;;
        floor) is_updater "$p" || bad="$a $p" ;;
        *) bad="$a $p" ;;
      esac
    fi
    [ -z "$bad" ] || break
  done 3< "$WORK/plan.body"
  [ -n "$bad" ] || return 0
  err "plan.tsv holds a row no plan of this updater holds (edited by hand?): $bad. Nothing was written: re-run --plan."
  return 1
}

# --- One dispatch point: everything above is defined ------------------------------------------------
FAILED=false
case "$MODE" in
  resolve) resolve_row ;;
  recover-forks) recover_forks ;;
  plan-check|apply-plan)
    check_plan
    plan_rows_ok || exit 4
    if [ "$MODE" = plan-check ]; then echo "plan ok: $(plan_counts "$WORK/plan.body")"; exit 0; fi
    [ "$PLAN_KIND" != recover ] || apply_recover_plan ;;
esac

# Rows in apply order: files, removals, the live schema, then the updater files last.
: > "$WORK/rows"; : > "$WORK/rows.updater"
if [ "$MODE" = apply-plan ]; then
  # Exactly the plan's rows; its .gitignore lines apart.
  : > "$WORK/gi.missing"
  gi="$WORK/gi.missing" s="$SCHEMA_LIVE" t="$SCHEMA_SRC" LC_ALL=C awk -F '\t' -v OFS='\t' '
    BEGIN { gi = ENVIRON["gi"]; s = ENVIRON["s"]; t = ENVIRON["t"] }
    /^#/ { next }
    $1 == "gitignore" { print $2 > gi; next }
    { print $1, $2, ($2 == s ? t : $2), "" }' "$WORK/plan.body" > "$WORK/rows"
elif [ "$NOCHANGE" != true ]; then
  while IFS= read -r f <&3; do row_of "$f" "$f"; done 3< "$WORK/cand"
  removal_rows
  rollback_rows
  if [ -f "$ROOT/$SCHEMA_LIVE" ] && [ -f "$THEIRS_DIR/$SCHEMA_SRC" ]; then
    row_of "$SCHEMA_LIVE" "$SCHEMA_SRC"
    # Its own consent class: the copy of a still-unmodified template is the "schema" action.
    LC_ALL=C awk -F '\t' -v OFS='\t' -v p="$SCHEMA_LIVE" '$2 == p && $1 == "apply" { $1 = "schema" } { print }' "$WORK/rows" > "$WORK/rows.t" &&
      mv -f "$WORK/rows.t" "$WORK/rows"
  fi
  while IFS= read -r f <&3; do
    row_of "$f" "$f"
    # A pre-0.20 updater is never installed, whatever the row: it would overwrite forks again.
    if floored "$f"; then
      LC_ALL=C awk -F '\t' -v OFS='\t' -v p="$f" '$2 == p && $1 != "same" && $1 != "keep" { $1 = "floor"; $4 = "the release'"'"'s copy predates v0.20.0" } { print }' \
        "$WORK/rows" > "$WORK/rows.t" && mv -f "$WORK/rows.t" "$WORK/rows"
    fi
  done 3< "$WORK/cand.updater"
  cat "$WORK/rows.updater" >> "$WORK/rows"
fi
# The rows a --resolve decision already settles.
: > "$WORK/standing"
while IFS="$TAB" read -r a f tf note <&3; do
  waits "$a" || continue
  _s="$(standing "$f")" && printf '%s\t%s\n' "$f" "$_s" >> "$WORK/standing"
done 3< "$WORK/rows"
standing_take() { p="$1" LC_ALL=C awk -F '\t' 'BEGIN { p = ENVIRON["p"] } $1 == p { print $2; exit }' "$WORK/standing"; }

if [ "$MODE" = plan ]; then
  plan_artifacts || { err "could not write the plan and its previews under .sumela/.upgrade/; nothing else was written"; exit 1; }
  if [ "$NOCHANGE" = true ]; then echo "Plan: no change (.sumela/.upgrade/plan.tsv); --plan-check says so."; exit 0; fi
  plan_summary
  if [ "$NO_TTY" = true ]; then
    echo ""; warn "No terminal: review the plan, then run --apply-plan. Only .sumela/.upgrade/ was written."
    exit 2
  fi
  exit 0
fi

# --- Summary -------------------------------------------------------------------------------
echo ""
echo "${BOLD}=== SumelaOS core update: ${BASE_VER} → ${SRC_VER} ===${RESET}"
if [ "$HAVE_BASE" = true ]; then echo "  Base:     $BASE_LABEL (${BASE_COMMIT:0:12})"; else warn "Base: $BASE_NOTE"; fi
echo "  Overlay (AGENTS.md, RULE/SKILL_REGISTRY, stack rules, wiki, governance/CI): left untouched"
echo "  Files:    $(LC_ALL=C awk -F '\t' '$1 != "same" { n[$1]++; if (!($1 in o)) { o[$1] = ++k; w[k] = $1 } }
  END { for (i = 1; i <= k; i++) s = s (i > 1 ? " · " : "") n[w[i]] " " w[i]; print (k ? s : "no change") }' "$WORK/rows")"
LC_ALL=C awk -F '\t' -v all="$DRY_RUN" '$1 == "same" { next } all != "true" && ($1 == "add" || $1 == "apply") { next }
  { printf "    %-12s %s%s\n", $1, $2, ($4 != "" ? "  (" $4 ")" : "") }' "$WORK/rows"
N_WAIT="$(LC_ALL=C awk -F '\t' '$1 == "conflict" || $1 == "collision" || $1 == "review" || $1 == "carry"' "$WORK/rows" | wc -l | tr -d ' ')"
N_WAIT=$((N_WAIT - $(LC_ALL=C awk 'END { print NR }' "$WORK/standing")))

if [ "$DRY_RUN" = true ]; then
  echo ""; info "--dry-run: nothing written."
  [ "$N_WAIT" -gt 0 ] && info "  $N_WAIT file(s) would wait for your decision; their merges and previews would go to .sumela/.upgrade/."
  exit 0
fi

# An applying run follows a plan too: --apply-plan the one it was given, this run the one it writes.
if [ "$MODE" != apply-plan ]; then
  plan_artifacts || { err "could not write the previews under .sumela/.upgrade/; no CORE file was changed"; exit 1; }
fi

if [ "$SELF_HEAL" = true ]; then
  heal_working_tree || { err "could not restore HEAD's copies (above); fix the cause and re-run"; exit 1; }
fi

# --- Decisions (conflict, collision, review, carry) -----------------------------------------
show_diff() {  # show_diff <rel> <tree-rel>: yours against upstream's, and HEAD's copy (.head) against yours
  udiff yours "$ROOT/$1" "upstream-v$SRC_VER" "$THEIRS_DIR/$2" "$1" | sed 's/^/  /'
  if [ -f "$UPG/$1.head" ]; then
    echo "  HEAD's copy (your fork, .sumela/.upgrade/$1.head) against yours:"
    udiff head "$UPG/$1.head" yours "$ROOT/$1" "$1" | sed 's/^/  /'
  fi
}
EOF_SEEN=false
ask_row() {  # ask_row <action> <rel> <tree-rel> <note>
  local a="$1" f="$2" tf="$3" note="$4" ans p bad=0
  echo ""
  echo "${BOLD}--- $a: $f ---${RESET}"
  case "$a" in
    conflict)
      case "$note" in
        pin:*) echo "  Your changes and upstream v$SRC_VER's merge cleanly, but the result breaks a merge pin ($note)." ;;
        *)     echo "  You and upstream v$SRC_VER both changed this file since v$BASE_VER, and the changes overlap." ;;
      esac
      echo "  The merge: $(artifact_of "$a" "$f")" ;;
    collision) echo "  v$SRC_VER ships a file at this path that v$BASE_VER did not: yours is a host file."
               echo "  Upstream's copy: $(artifact_of "$a" "$f")" ;;
    review)    echo "  Not merged: ${note:-review}."
               [ -f "$UPG/$f.head" ] && echo "  Yours is the working copy; HEAD's copy (your fork) is .sumela/.upgrade/$f.head: combine what you keep into $f, then [k]eep."
               echo "  Upstream's copy: $(artifact_of "$a" "$f")" ;;
    carry)     if [ "$note" = "-" ]; then echo "  v$SRC_VER retires this file (nothing replaces it). Your changes to it (against v$BASE_VER):"
               else echo "  v$SRC_VER retires this file; its successor is $note. Your changes to it (against v$BASE_VER):"; fi
               sed 's/^/    /' "$UPG/$f.carry"
               [ -f "$UPG/$f.head" ] && echo "  Yours is the working copy; HEAD's copy (your fork) is .sumela/.upgrade/$f.head"
               echo "  Move the hunks you still want, then drop the orphan, or keep it." ;;
  esac
  while :; do
    if [ "$a" = carry ]; then printf '[k]eep the orphan / [d]rop it after moving the hunks / [s]kip: '
    else printf '[k]eep / [m]erged (after editing .merge) / [t]heirs (type the path to confirm) / [d]iff / [s]kip: '; fi
    if ! read -r ans; then EOF_SEEN=true; echo ""; info "no answer (end of input): $f skipped"; decide "$f" skip; return; fi
    ans="${ans%$'\r'}"
    case "$a:$ans" in
      *:k|*:K) decide "$f" keep; return ;;
      *:s|*:S) decide "$f" skip; return ;;
      carry:d|carry:D)
        printf 'Remove %s? Its hunks stay in %s. [y/N]: ' "$f" "$(artifact_of carry "$f")"
        if ! read -r ans; then EOF_SEEN=true; echo ""; decide "$f" skip; return; fi
        case "${ans%$'\r'}" in y|Y) decide "$f" drop; return ;; esac ;;
      carry:*) invalid_answer bad && { decide "$f" skip; return; }; echo "  Answer k, d or s." ;;
      *:m|*:M) merged_ok "$f" && { decide "$f" merged; return; } ;;
      *:t|*:T)
        printf 'Type the path to replace it with upstream'"'"'s copy (%s): ' "$f"
        if ! read -r p; then EOF_SEEN=true; echo ""; decide "$f" skip; return; fi
        if [ "${p%$'\r'}" = "$f" ]; then decide "$f" theirs; return; fi
        echo "  Not confirmed: the path did not match." ;;
      *:d|*:D) show_diff "$f" "$tf" ;;
      *) invalid_answer bad && { decide "$f" skip; return; }; echo "  Answer k, m, t, d or s." ;;
    esac
  done
}
# invalid_answer <counter-var>: counts one more answer that is no choice. The third in a row is taken
# as the end of input (as `yes | update.sh` would loop forever): nothing more is decided.
invalid_answer() {
  eval "$1=\$((\$$1 + 1))"
  if [ "$(eval "printf '%s' \"\$$1\"")" -ge 3 ]; then
    EOF_SEEN=true; info "three answers that are none of the choices: taken as no answer, so nothing more is decided"
    return 0
  fi
  return 1
}
if [ "$N_WAIT" -gt 0 ]; then
  if [ "$MODE" = apply-plan ]; then
    :   # asks nothing: --resolve settles each row afterwards
  elif [ "$ASSUME_YES" = true ]; then
    echo ""; warn "--yes never decides these $N_WAIT file(s): each keeps your copy and waits for a decision."
  else
    echo ""
    _ans="" _bad=0
    while :; do
      printf '%s file(s) need your decision. [r]eview each / [s]kip all (VERSION stays %s until each is decided): ' "$N_WAIT" "$BASE_VER"
      if ! read -r _ans; then EOF_SEEN=true; echo ""; info "no answer (end of input): every decision deferred"; break; fi
      _ans="${_ans%$'\r'}"
      case "$_ans" in
        ''|r|R|s|S) break ;;
        *) invalid_answer _bad && break; echo "  Answer r or s." ;;
      esac
    done
    if [ "$EOF_SEEN" != true ] && [ "$_ans" != s ] && [ "$_ans" != S ]; then
      while IFS="$TAB" read -r a f tf note <&3; do
        waits "$a" || continue
        [ -z "$(standing_take "$f")" ] || continue
        [ "$EOF_SEEN" = true ] && { decide "$f" skip; continue; }
        ask_row "$a" "$f" "$tf" "$note"
      done 3< "$WORK/rows"
    fi
  fi
fi

# A file you deleted comes back only on your explicit yes, in a terminal: --yes, an unanswered
# prompt and [s]kip all keep it deleted (kept: declined).
ask_readd() {  # <rel> <note>
  local ans
  if [ "$2" = "$IGNORED_NOTE" ]; then printf '%s is not here (%s); v%s ships it. Write it? [y/N]: ' "$1" "$2" "$SRC_VER"
  else printf 'You deleted %s; v%s still ships it. Re-add it? [y/N]: ' "$1" "$SRC_VER"; fi
  if ! read -r ans; then EOF_SEEN=true; echo ""; return 1; fi
  case "${ans%$'\r'}" in y|Y|yes|Yes|YES) return 0 ;; esac
  return 1
}
without() { case " $WITHOUT " in *" $1 "*) return 0 ;; esac; return 1; }   # <class>: --apply-plan --without declines it
if [ "$MODE" = apply-plan ]; then
  # The plan listed every readd row, and you consented to the plan.
  if ! without readd; then LC_ALL=C awk -F '\t' '$1 == "readd" { print $2 "\treadd" }' "$WORK/rows" >> "$WORK/decisions"; fi
elif [ "$ASSUME_YES" != true ] && [ "$EOF_SEEN" != true ] && [ "${_ans:-}" != s ] && [ "${_ans:-}" != S ]; then
  while IFS="$TAB" read -r a f tf note <&3; do
    [ "$a" = readd ] || continue
    [ "$EOF_SEEN" = true ] && break
    if ask_readd "$f" "$note"; then decide "$f" readd; fi
  done 3< "$WORK/rows"
fi

# --- Apply -------------------------------------------------------------------------------
# Paths an earlier pass of this upgrade vendored (a re-run is pending), or the run that installed
# the release being re-checked (--force) did: still upstream's bytes, so still vouched for.
PRIOR=""
if [ "$(rec_get pending_rerun)" = true ] || { [ "$REC_SCHEMA" = 2 ] && [ "$REC_VER" = "$SRC_VER" ]; }; then
  PRIOR="$(sumela_record_files "$REC")"
fi
in_prior() { [ -n "$PRIOR" ] && printf '%s\n' "$PRIOR" | LC_ALL=C grep -qxF -- "$1"; }
MERGED_SRC="$STAGE"; [ "$MODE" != apply-plan ] || MERGED_SRC="$UPG"   # where a merge row's result is
apply_row() {  # apply_row <action> <rel> <tree-rel> <note>
  local a="$1" f="$2" tf="$3" d settled=true asked=false ie
  # --apply-plan --without schema: the live schema stays as it is, whatever its row.
  if [ "$f" = "$SCHEMA_LIVE" ] && without schema && [ "$a" != same ] && [ "$a" != keep ]; then
    restore_local "$f" "$tf" || return 1
    cls kept "$f" declined; info "kept    $f (--without schema)"; rm -f "$UPG/$f.head"; return 0
  fi
  case "$a" in
    same)
      if in_prior "$f"; then cls files "$f"
      # ...and it gets back the executable bit the release's file has: git ignores a hook that
      # lost it [RU-I7]. The file is then upstream's in content and mode, so it is vouched for.
      elif [ "$(theirs_mode "$tf")" = 755 ] && [ "$FILEMODE" = false ]; then
        # Git for Windows (core.fileMode=false): chmod sets no bit there and [ -x ] reads the
        # shebang. The bit lives in the index, where --stage sets it [rev2-11].
        ie="$(index_entry "$f")"
        case "$ie" in -|'?'|100755\ *) ;; *)
          manifest "$f" && manifest_wrote "$f" 100755 || return 1
          cls files "$f"; ok "marked  $f executable for --stage (as the release ships it)" ;;
        esac
      elif [ "$(theirs_mode "$tf")" = 755 ] && [ ! -x "$ROOT/$f" ]; then
        manifest "$f" || return 1
        chmod 755 "$ROOT/$f" && [ -x "$ROOT/$f" ] || { err "could not make $f executable"; return 1; }
        manifest_wrote "$f" 100755
        cls files "$f"; ok "made    $f executable again (as the release ships it)"
      fi ;;
    readd)
      # You deleted it: it comes back only on your yes, in a terminal, or with the plan you applied.
      if [ "$(decision_of "$f")" = readd ]; then
        install_file "$THEIRS_DIR/$tf" "$f" "$(theirs_mode "$tf")" || return 1
        cls files "$f"; ok "re-added $f (your decision)"
      else
        restore_local "$f" "$tf" || return 1
        cls kept "$f" declined; info "not re-added $f (${4:-you deleted it}; only your yes in a terminal re-adds it)"
      fi ;;
    add|apply|schema)
      install_file "$THEIRS_DIR/$tf" "$f" "$(theirs_mode "$tf")" || return 1
      cls files "$f"
      case "$a" in add) ok "added   $f" ;; *) ok "updated $f" ;; esac ;;
    merge)
      install_file "$MERGED_SRC/$f.merged" "$f" "$(theirs_mode "$tf")" || return 1
      cls merged "$f"; ok "merged  $f (your lines kept)" ;;
    keep)         restore_local "$f" "$tf" || return 1; cls kept "$f" fork ;;
    keep-removed) restore_local "$f" "$tf" || return 1; cls kept "$f" removed-upstream; info "kept    $f (retired upstream; you changed it)" ;;
    floor)        restore_local "$f" "$tf" || return 1; cls kept "$f" updater-floor
                  warn "kept    $f: the release's copy predates v0.20.0, and an updater that old is never installed" ;;
    remove)       remove_file "$f" || return 1; cls removed "$f"; ok "removed $f (retired upstream)" ;;
    conflict|collision|review|carry)
      d="$(decision_of "$f")"
      if [ -z "$d" ]; then
        case "$(standing_take "$f")" in keep) d=keep ;; merged) d=resolved-merge ;; esac
      else asked=true; fi
      case "$d" in
        resolved-merge)   # --resolve installed your merge; the file still holds it
          cls merged "$f"; ok "merged  $f (as --resolve left it)" ;;
        keep)
          restore_local "$f" "$tf" || return 1
          if [ "$a" = carry ]; then cls kept "$f" removed-upstream; else cls kept "$f" conflict:local; fi
          ok "kept    $f (your decision)" ;;
        merged)
          install_file "$UPG/$f.merge" "$f" "$(theirs_mode "$tf")" || return 1
          cls merged "$f"; ok "merged  $f (your edited merge)" ;;
        theirs)
          install_file "$THEIRS_DIR/$tf" "$f" "$(theirs_mode "$tf")" || return 1
          cls theirs "$f"; ok "replaced $f with upstream's copy (your decision)" ;;
        drop)
          remove_file "$f" || return 1; cls removed "$f"; ok "removed $f (your decision; its hunks stay in $(artifact_of carry "$f"))" ;;
        *)
          settled=false
          restore_local "$f" "$tf" || return 1
          # A row that waits whatever its classification is recorded, so a later run still waits
          # for it even when .sumela/.upgrade/ was cleaned away.
          if waits_for_you "$f" "$tf"; then cls kept "$f" pending; fi
          printf '%s\t%s\t%s\n' "$a" "$f" "$(artifact_of "$a" "$f")" >> "$WORK/unresolved" ;;
      esac ;;
    *) err "unknown action '$a' for $f"; return 1 ;;   # never guess on a row
  esac
  # A row settled now no longer waits: HEAD's copy offered for it earlier is not needed again.
  if [ "$settled" = true ]; then rm -f "$UPG/$f.head"; fi
  # An answer in a terminal is a decision like --resolve's: it stands in later runs, and
  # --verify-applied checks the file as it left it (you may have combined both versions) [rev2-1].
  if [ "$asked" = true ] && [ "$settled" = true ]; then
    case "$a:$d" in carry:keep) d=keep ;; *:keep) d=local ;; esac
    save_decision "$f" "$d" || warn "could not record the decision in .sumela/.upgrade/decisions.tsv"
  fi
  return 0
}
apply_rows() {  # apply_rows updater|other
  local a f tf note
  while IFS="$TAB" read -r a f tf note <&3; do
    if is_updater "$f"; then [ "$1" = updater ] || continue; else [ "$1" = other ] || continue; fi
    apply_row "$a" "$f" "$tf" "$note" || { FAILED=true; printf 'failed\t%s\t-\n' "$f" >> "$WORK/unresolved"; }
  done 3< "$WORK/rows"
}
echo ""
# --apply-plan's order: .gitignore, files, removals, schema, then the updater files.
if [ "$MODE" = apply-plan ] && [ -s "$WORK/gi.missing" ]; then
  if without gitignore; then info ".gitignore: $(LC_ALL=C awk 'END { print NR }' "$WORK/gi.missing") line(s) declined (--without gitignore)"
  elif append_gitignore "$WORK/gi.missing"; then ok ".gitignore reconciled (+$(LC_ALL=C awk 'END { print NR }' "$WORK/gi.missing"))"
  else err "could not write .gitignore"; FAILED=true; fi
fi
apply_rows other

# Skill registry: auto-register any newly-added on-disk skills (with consent);
# orphans are reported, not deleted. Rules are NOT auto-reconciled (they need
# phase/stack metadata) — handled by the reminder below. An unanswered prompt changes nothing.
# --apply-plan never syncs: it applies the plan only.
if [ "$MODE" != apply-plan ] && [ -f "$ROOT/scripts/reconcile-registry.py" ] && have_python; then
  reg_out="$(python3 "$ROOT/scripts/reconcile-registry.py" --check 2>&1)"; reg_rc=$?
  if [ "$reg_rc" -ne 0 ]; then
    echo ""; printf '%s\n' "$reg_out" | sed 's/^/  /'
    do_reg=true
    if [ "$ASSUME_YES" != true ]; then
      echo "Reconcile SKILL_REGISTRY.md now (register new skills; orphans only reported)? [Y/n]:"
      if read -r yn; then case "$yn" in n|N) do_reg=false ;; esac
      else do_reg=false; info "no answer (end of input): SKILL_REGISTRY.md left as it is"; fi
    fi
    if [ "$do_reg" = true ] && manifest_try .sumela/SKILL_REGISTRY.md; then
      python3 "$ROOT/scripts/reconcile-registry.py" | sed 's/^/  /'
      manifest_settle || warn "could not record SKILL_REGISTRY.md in .sumela/.upgrade/applied.tsv"
    fi
  fi
fi

# Org-shared rules (monorepo): if .sumela-shared/rules/ exists above this install,
# refresh the synced copies + register new ones (universal). No-op otherwise.
if [ "$MODE" != apply-plan ] && [ -f "$ROOT/scripts/sync-shared-rules.py" ] && have_python; then
  shr_out="$(python3 "$ROOT/scripts/sync-shared-rules.py" --check 2>&1)"; shr_rc=$?
  if [ "$shr_rc" -ne 0 ]; then
    echo ""; printf '%s\n' "$shr_out" | sed 's/^/  /'
    do_shr=true
    if [ "$ASSUME_YES" != true ]; then
      echo "Sync org-shared rules into this install now? [Y/n]:"
      if read -r yn; then case "$yn" in n|N) do_shr=false ;; esac
      else do_shr=false; info "no answer (end of input): org-shared rules left as they are"; fi
    fi
    # The files it rewrites go to the manifest first, so --undo-plan puts a synced rule you had
    # edited back, and --stage stages them [M4]: the rules its --check names, and the registry.
    _shr_paths=""
    if [ "$do_shr" = true ]; then
      while IFS= read -r _l; do
        # Python on Windows ends each line in CR LF, and the capture keeps those CRs (Git Bash drops
        # at most the last): org.md<CR> names no rule, and the sync would go unrecorded for --undo-plan.
        _l="${_l%$'\r'}"
        case "$_l" in
          "  shared rule out of date: "*) _n="${_l#  shared rule out of date: }"
            case "$_n" in ''|*/*|.|..) do_shr=false ;; *) _shr_paths="$_shr_paths$NL.sumela/rules/$_n" ;; esac ;;
          "  shared rule not registered: "*) _shr_paths="$_shr_paths$NL.sumela/RULE_REGISTRY.md" ;;
        esac
      done <<EOF
$shr_out
EOF
      [ "$do_shr" = true ] || warn "sync-shared-rules.py names a rule this updater cannot record for --undo-plan: not synced"
    fi
    if [ "$do_shr" = true ]; then
      while IFS= read -r _p; do
        [ -z "$_p" ] || manifest_try "$_p" || { do_shr=false; break; }
      done <<EOF
$_shr_paths
EOF
      if [ "$do_shr" = true ]; then python3 "$ROOT/scripts/sync-shared-rules.py" | sed 's/^/  /'; fi
      manifest_settle || warn "could not record the org-shared rules in .sumela/.upgrade/applied.tsv"
    fi
  fi
fi

# The updater and its library, last: before the stamp, so a failed install is never locked in
# behind the version gate, and before the record, because those paths are vendored too.
_inst="$ROOT/scripts/update.sh"
if [ -f "$_inst" ]; then cp "$_inst" "$WORK/installed-updater.before" || exit 1; fi
apply_rows updater
# A new scripts/update.sh defers the stamp unless this run is that updater, or the release's own:
# an older updater used its own CORE list. The deferral lasts until the installed updater runs: an
# older updater's pass never clears it. A pre-0.20 updater is never waited for.
UPDATER_CHANGED=false
if [ -f "$_inst" ] && [ "$RUNNING_IS_THEIRS" != true ] && ! same_text "$WORK/running-updater" "$_inst" &&
   LC_ALL=C grep -qF "$UPDATER_MARK_SH" "$_inst"; then
  if ! same "$WORK/installed-updater.before" "$_inst" || [ "$(rec_get pending_rerun)" = true ]; then UPDATER_CHANGED=true; fi
fi

# Registry parity: a release that changed a skill's description leaves the registry (overlay)
# behind. A run in a terminal, or --yes, syncs with consent per entry; --apply-plan only reports,
# because the migration step asks first. After the updater rows: the release's parity script
# sources the library they install [N4].
if [ -f "$ROOT/scripts/sumela-registry-parity.sh" ] && [ -f "$ROOT/.sumela/SKILL_REGISTRY.md" ]; then
  echo ""
  if [ "$MODE" = apply-plan ]; then
    info "Registry parity: $(parity_status "$ROOT/scripts/sumela-registry-parity.sh")"
    info "  --apply-plan never syncs it: bash scripts/sumela-registry-parity.sh --sync"
  elif manifest_try .sumela/SKILL_REGISTRY.md && manifest .sumela/.last-update.json state; then
    bash "$ROOT/scripts/sumela-registry-parity.sh" --sync || true
    manifest_settle || warn "could not record SKILL_REGISTRY.md in .sumela/.upgrade/applied.tsv"
  fi
fi

# --- Finalize: the stamp rule ------------------------------------------------------------------
# VERSION moves only when every CORE file is current, merged, or kept by decision. A new
# scripts/update.sh defers the stamp too (exit 6) unless this run IS the release's updater: an
# older one used its own CORE list, so files that became CORE since may be missing; the re-run
# with the new updater (VERSION unchanged) does a real pass.
N_UNRES="$(LC_ALL=C awk 'END { print NR }' "$WORK/unresolved")"
EXIT=0 NOTHING=false
_pend=""; [ "$UPDATER_CHANGED" = true ] && _pend="--pending-rerun"
# How to run an updater again, by absolute path from the install root. Never a bare
# "bash scripts/update.sh" when another updater ran: until its row is settled, the install's own
# copy may still be a pre-0.20 updater, which overwrites forks on an empty answer.
RERUN="$(updater_cmd "$UPDATER_DIR/$UPDATER_NAME")"
RERUN_NEW="$(updater_cmd "$ROOT/scripts/update.sh")"
write_unresolved upgrade "$SRC_VER" || warn "could not write .sumela/.upgrade/unresolved.tsv: --resolve cannot see the rows that wait"
if [ "$FAILED" = true ] || [ "$N_UNRES" -gt 0 ]; then
  # An older updater's stamp is withdrawn too: the upgrade is not done.
  [ "$SELF_HEAL" = true ] && { write_version "$BASE_VER" || EXIT=1; }
  # shellcheck disable=SC2086
  write_record "$BASE_VER" partial $_pend || EXIT=1
  [ "$EXIT" -eq 0 ] && EXIT=3
elif [ "$UPDATER_CHANGED" = true ]; then
  [ "$SELF_HEAL" = true ] && { write_version "$BASE_VER" || EXIT=1; }
  write_record "$BASE_VER" complete --pending-rerun || EXIT=1
  rm -f "$ROOT/.sumela/.update-check"
  [ "$EXIT" -eq 0 ] && EXIT=6
elif [ "$(LC_ALL=C awk -F '\t' '$1 != "same"' "$WORK/rows" | wc -l | tr -d ' ')" -eq 0 ] && [ ! -s "$WORK/cls.files" ] &&
     [ "$LOCAL_VER" = "$SRC_VER" ] && [ "$REC_SCHEMA" = 2 ] && [ "$REC_VER" = "$SRC_VER" ] && [ "$REC_OPEN" != true ]; then
  NOTHING=true   # a forced re-check that found nothing: the record of the run that installed this version stays
else
  # The record first: a cut before VERSION then leaves a record of this version, never the sign of
  # an older updater's pass (VERSION ahead of a record that does not vouch for it) [M6].
  # decisions.tsv stays: --verify-applied checks each decided file as the decision left it [rev2-1].
  write_record "$SRC_VER" complete || EXIT=1
  [ "$EXIT" -eq 0 ] && { write_version "$SRC_VER" || EXIT=1; }
  # The update-check cache still holds the version we were BEFORE this run, so the next pull
  # would announce an upgrade that already happened. Delete rather than rewrite: _lib.sh owns
  # the "<epoch>\t<remote_ver>" format and re-probes whenever the file is missing.
  rm -f "$ROOT/.sumela/.update-check"
fi

echo ""
if [ -f "$ROOT/scripts/validate-structure.sh" ]; then
  info "Validating structure..."
  bash "$ROOT/scripts/validate-structure.sh" || warn "validate-structure reported issues — review above."
fi

echo ""
if [ "$FAILED" = true ]; then
  err "Some files could not be written (above). VERSION stays $BASE_VER; fix the cause and re-run."
elif [ "$N_UNRES" -gt 0 ]; then
  warn "Partial upgrade: $N_UNRES file(s) wait for your decision; VERSION stays $BASE_VER:"
  LC_ALL=C awk -F '\t' '{ printf "  %-10s %s   (%s)\n", $1, $2, $3 }' "$WORK/unresolved"
  if [ "$UPDATER_CHANGED" = true ]; then _u="$ROOT/scripts/update.sh"; _r="$RERUN_NEW   (the new updater this run installed)"
  else _u="$UPDATER_DIR/$UPDATER_NAME"; _r="$RERUN"; fi
  warn "  Each keeps your copy until a decision. Show each one to the user (.sumela/.upgrade/<path>.merge, .theirs or .carry) and run the user's choice, no terminal needed:"
  warn "    $(updater_cmd "$_u" --resolve '<path>' --take 'merged|local|theirs' -- '(a carry row: keep|drop; theirs and drop only with the path the user typed back:' --confirm-path '<path>)')"
  warn "  or, in a terminal, re-run and answer each question: $_r"
elif [ "$UPDATER_CHANGED" = true ]; then
  warn "The updater itself changed upstream, and the NEW scripts/update.sh is installed. This run used an"
  warn "  older one, which cannot know about files that became CORE since. VERSION stays $BASE_VER until the"
  warn "  new updater finishes the upgrade. RE-RUN NOW:"
  warn "    $RERUN_NEW"
elif [ "$NOTHING" = true ]; then
  ok "Nothing to update: the core is current at ${SRC_VER}."
elif [ "$EXIT" -eq 0 ]; then
  ok "Core updated to ${SRC_VER}${RC_STAMP}."
fi
# Keeping a pre-0.20 updater keeps its flaw: it overwrites forks on an empty answer.
for _u in scripts/update.sh scripts/update.ps1; do
  if [ -f "$ROOT/$_u" ] && LC_ALL=C awk -F '\t' -v p="$_u" '$1 == p { f = 1 } END { exit !f }' "$WORK/cls.kept" &&
     lacks_mark "$_u" "$ROOT/$_u"; then old_updater_warning "$_u"; fi
done
# The self-heal fixed the working tree, not the index: what was staged before still commits.
if [ "$SELF_HEAL" = true ] && [ "$IN_GIT" = true ]; then
  _staged="$(git -C "$ROOT" diff --cached --name-only --relative -- .sumela scripts docs/second-brain)"
  if [ -n "$_staged" ]; then
    warn "These paths have changes staged before this run (likely the older updater's); a commit takes the staged copy:"
    printf '%s\n' "$_staged" | head -20 | sed 's/^/  /'
    warn "  Stage this run's result (git add) or unstage them (git restore --staged) before you commit."
  fi
fi
warn "Overlay was untouched. Skills were auto-reconciled into SKILL_REGISTRY.md; if RULES"
warn "changed, reconcile RULE_REGISTRY.md via /initSumela's registry step or /evolve (rules need phase/stack metadata)."
# Domain-scope migration notice: the prompt's STEP 4 (core, just refreshed) reads a
# <domain_scopes> section, but RULE_REGISTRY.md is OVERLAY (untouched). A project from
# before the domain feature won't have it — tell the user how to add it (no auto-edit of
# the overlay). Silent when the section is already present or no registry exists yet.
if [ -f "$ROOT/.sumela/RULE_REGISTRY.md" ] && ! grep -qE '^<domain_scopes>$' "$ROOT/.sumela/RULE_REGISTRY.md" 2>/dev/null; then
  warn "Business-domain support arrived in this core, but your RULE_REGISTRY.md has no <domain_scopes> section yet."
  warn "  To enable domains: add the <domain_scopes> block (see RULE_REGISTRY.md.template) — fastest via /onboardSumela or /evolve. Until then domains are simply inactive (no breakage)."
fi
echo "Review changes with 'git diff' before committing."
[ "$FAILED" = true ] && EXIT=1
exit "$EXIT"
