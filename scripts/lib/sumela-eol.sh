#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# sumela-eol.sh — the framework's pinned scripts and hooks, checked out again with LF line ends
# (migration steps 0.20.0-02 and 0.20.0-03). Twin: sumela-eol.ps1 (same checks, output, exit codes).
#
# Run from the install root. "Pinned": every tracked file under scripts/ and .sumela/ whose eol
# attribute is lf, once .gitattributes holds every line of scripts/lib/sumela-gitattributes.list.
#
#   --pins         prints "pins ok", or each list line .gitattributes lacks (exit 1).
#   --check        prints "crlf=<n> missing=<m> unreadable=<u> pending=<w>": pinned files holding a
#                  CR byte their index entry does not hold, pinned files that are not a regular
#                  file in the working tree, pinned files that cannot be read, and (with
#                  --all-worktrees) worktrees that lack the pins.
#   --recheckout   first checks every pinned file and refuses, changing nothing, while one is
#                  missing or unreadable, or one that holds a CR is hidden from git status
#                  (assume-unchanged, skip-worktree), unmerged, committed with CRLF line ends, or
#                  different from its index entry (compared through the eol rules, by hash: a
#                  local change). Then, file by file, it writes the LF bytes into a temporary copy
#                  beside the file (mode copied), checks that they hash to the index entry
#                  exactly, and renames the copy over the file. A file that cannot be rewritten (a
#                  read-only file or directory) is left as it was and named; the others are still
#                  done. Last, the index's cached file sizes and times are refreshed for every
#                  pinned file whose content equals its entry (never its content or mode), on
#                  every run, so a re-run repairs an earlier failed refresh (refresh_tree).
#                  Nothing is deleted, and git runs no hook.
#   --all-worktrees  with --check or --recheckout: the install in every worktree of the
#                  repository, this one first. A worktree whose directory is gone is skipped; one
#                  that lacks the pins (its branch predates the upgrade) is named as pending and
#                  counted, so the step's verify fails until it merges the upgrade or is removed.
#                  The developer ledger is shared by all worktrees, so the step covers them all.
# Exit: 0 done; 1 refused, a file left, no pins here, or not a git checkout; 2 usage.
#
# The steps run it as  bash -c "$(tr -d '\r' < scripts/lib/sumela-eol.sh)" sumela-eol <mode>,
# so it works while this file is itself checked out with CRLF. Keep it bash 3.2 compatible.
# -----------------------------------------------------------------------------
export GIT_LITERAL_PATHSPECS=1
TAB="$(printf '\t')"
LIST=scripts/lib/sumela-gitattributes.list
usage() { echo "usage: sumela-eol.sh --pins | --check [--all-worktrees] | --recheckout [--all-worktrees]" >&2; exit 2; }
mode="" all=false
for arg in "$@"; do
  case "$arg" in
    --pins|--check|--recheckout) [ -z "$mode" ] || usage; mode="$arg" ;;
    --all-worktrees) all=true ;;
    *) usage ;;
  esac
done
[ -n "$mode" ] || usage
[ "$mode" = --pins ] && [ "$all" = true ] && usage

# pins_report: every list line that .gitattributes (here) lacks, as a whole line, CRs aside.
pins_report() {
  local l m=0
  if [ ! -f "$LIST" ]; then echo "$LIST is missing"; return 1; fi
  while IFS= read -r l; do
    tr -d '\r' 2>/dev/null < .gitattributes | grep -qxF -- "$l" || { echo "missing from .gitattributes: $l"; m=1; }
  done < <(tr -d '\r' < "$LIST" | grep -vE '^[[:space:]]*(#|$)')
  return "$m"
}
if [ "$mode" = --pins ]; then
  pins_report && echo "pins ok"
  exit
fi

# load_pinned: paths[] and infos[] ("<i/..> <w/..> <attr/..>"), NUL-separated, any path verbatim
load_pinned() {
  local r i
  paths=() infos=()
  while IFS= read -r -d '' r; do
    i="${r%%"$TAB"*}"
    case "$i" in *"eol=lf"*) infos[${#infos[@]}]="$i"; paths[${#paths[@]}]="${r#*"$TAB"}" ;; esac
  done < <(git -c core.quotepath=off ls-files -z --eol -- scripts .sumela)
}
# index_entry <path>: sets tag fmode sha stage from `git ls-files -s -v`
index_entry() {
  local line
  line="$(git ls-files -s -v -- "$1")"
  tag="" fmode="" sha="" stage=""
  read -r tag fmode sha stage _ <<EOF
$line
EOF
}
# state <path> <info>: sets st to missing, unreadable, clean (no CR, or exactly the committed
# bytes of a -text blob) or cr (a CR byte its index entry does not hold)
state() {
  if [ ! -f "$1" ] || [ -L "$1" ]; then st=missing; return; fi
  if ! head -c 1 2>/dev/null < "$1" > /dev/null; then st=unreadable; return; fi
  if [ "$(tr -cd '\r' < "$1" | wc -c | tr -d ' ')" = 0 ]; then st=clean; return; fi
  case "$2" in
    "i/-text "*) index_entry "$1"
      if [ "$(git hash-object --no-filters -- "$1" 2>/dev/null)" = "$sha" ]; then st=clean; return; fi ;;
  esac
  st=cr
}

# check_tree: the counts for the install in the current directory
check_tree() {
  local k=0
  crlf=0 missing=0 unreadable=0
  load_pinned
  while [ "$k" -lt "${#paths[@]}" ]; do
    state "${paths[$k]}" "${infos[$k]}"; k=$((k + 1))
    case "$st" in cr) crlf=$((crlf + 1)) ;; missing) missing=$((missing + 1)) ;; unreadable) unreadable=$((unreadable + 1)) ;; esac
  done
}

# refresh_tree: the index still holds the CRLF copies' sizes and times, and git takes a changed
# size for a change without reading the file, so git status would call a rewritten file modified.
# Every pinned file git lists that way, unflagged, regular, CR-free and equal to its index entry
# through the eol rules (each rewritten one, and any an earlier run left) gets its entry written
# back with its own mode and blob, which only clears the cached size and time; then
# `git update-index -q --refresh` reads them again. No content or mode is ever staged. An entry
# with the empty blob is left alone: an intent-to-add entry (git add -N) has it, and --cacheinfo
# would stage it. --cacheinfo reads its path from the top of the repository, not from here, so
# the path gets this directory's prefix: without it, an install in a subdirectory would write
# its blob over the entry of a same-named file at the top.
refresh_tree() {
  local f j hit ok=0 tprefix empty
  tprefix="$(git rev-parse --show-prefix 2>/dev/null)" || return 1
  empty="$(git hash-object -t blob --stdin < /dev/null 2>/dev/null)"
  while IFS= read -r -d '' f; do
    hit=false j=0
    while [ "$j" -lt "${#paths[@]}" ]; do [ "${paths[$j]}" = "$f" ] && { hit=true; break; }; j=$((j + 1)); done
    [ "$hit" = true ] || continue
    [ -f "$f" ] && [ ! -L "$f" ] && head -c 1 2>/dev/null < "$f" > /dev/null || continue
    [ "$(tr -cd '\r' < "$f" | wc -c | tr -d ' ')" = 0 ] || continue
    index_entry "$f"
    [ "$tag" = H ] && [ "$stage" = 0 ] && [ -n "$empty" ] && [ "$sha" != "$empty" ] || continue
    [ "$(git -c core.safecrlf=false hash-object -- "$f" 2>/dev/null)" = "$sha" ] || continue
    git update-index --cacheinfo "$fmode" "$sha" "$tprefix$f" > /dev/null 2>&1 || ok=1
  done < <(git diff-files --name-only -z --relative -- scripts .sumela 2>/dev/null)
  git update-index -q --refresh > /dev/null 2>&1 || ok=1
  return "$ok"
}

# recheckout_tree: the re-checkout of the install in the current directory; 0 done, 1 refused or
# a file left
recheckout_tree() {
  local k=0 p i problems="" left="" done_n=0 h
  local -a work shas
  load_pinned
  while [ "$k" -lt "${#paths[@]}" ]; do
    p="${paths[$k]}" i="${infos[$k]}"; k=$((k + 1))
    state "$p" "$i"
    case "$st" in
      missing) problems="$problems  missing from the working tree, or not a regular file: $p (git checkout -- <path> brings it back)
"; continue ;;
      unreadable) problems="$problems  cannot be read: $p (check its permissions, or whether another program holds it)
"; continue ;;
      clean) continue ;;
    esac
    case "$i" in
      "i/lf "*) ;;
      "i/none "*) problems="$problems  has local changes (its index entry is empty, or it was added with git add -N): $p (commit or stash them)
"; continue ;;
      "i/crlf "*|"i/mixed "*) problems="$problems  committed with CRLF line ends, so a checkout keeps them: $p (renormalize it in a commit: git add --renormalize -- <path>)
"; continue ;;
      *) problems="$problems  holds a CR, and its index entry is not plain text ($i): $p
"; continue ;;
    esac
    index_entry "$p"
    if [ "$tag" != H ]; then
      problems="$problems  hidden from git status (flag $tag: assume-unchanged or skip-worktree), so a change in it would be lost: $p (git update-index --no-assume-unchanged --no-skip-worktree -- <path>, then check it)
"; continue
    fi
    if [ "$stage" != 0 ]; then problems="$problems  unmerged: $p
"; continue; fi
    case "$fmode" in 100644|100755) ;; *) problems="$problems  not a regular file in the index (mode $fmode): $p
"; continue ;; esac
    h="$(git -c core.safecrlf=false hash-object -- "$p" 2>/dev/null)"
    if [ "$h" != "$sha" ]; then
      problems="$problems  has local changes: $p (commit or stash them)
"; continue
    fi
    work[${#work[@]}]="$p"; shas[${#shas[@]}]="$sha"
  done
  if [ -n "$problems" ]; then
    printf 'refused, nothing was changed:\n%s' "$problems"
    return 1
  fi
  # File by file, never deleting one.
  k=0
  while [ "$k" -lt "${#work[@]}" ]; do
    p="${work[$k]}"; tmp="$p.sumela-tmp.$$"
    if [ ! -w "$p" ]; then
      left="$left  not rewritten, left as it was (read-only): $p
"; tmp=""; k=$((k + 1)); continue
    fi
    if cp -p -- "$p" "$tmp" 2>/dev/null && tr -d '\r' 2>/dev/null < "$p" > "$tmp" &&
       [ "$(git hash-object --no-filters -- "$tmp" 2>/dev/null)" = "${shas[$k]}" ] && mv -f -- "$tmp" "$p" 2>/dev/null; then
      done_n=$((done_n + 1))
    else
      if [ -e "$tmp" ] && ! rm -f -- "$tmp" 2>/dev/null; then
        left="$left  not rewritten, left as it was: $p; a temporary copy is left beside it: $tmp (delete it)
"
      else
        left="$left  not rewritten, left as it was: $p
"
      fi
    fi
    tmp=""; k=$((k + 1))
  done
  refresh_tree || left="$left  the index could not be refreshed (git status shows rewritten files as modified, with no diff, until this step runs again)
"
  if [ "${#work[@]}" -eq 0 ]; then echo "crlf=0: nothing to check out again"; else echo "checked out again with LF: $done_n files"; fi
  if [ -n "$left" ]; then printf '%s' "$left"; return 1; fi
  return 0
}

tmp=""
trap '[ -n "$tmp" ] && [ -e "$tmp" ] && rm -f -- "$tmp"' EXIT
top="$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "not a git checkout: $(pwd)"; exit 1; }
prefix="$(git rev-parse --show-prefix 2>/dev/null)"
here="$(pwd -P)"
rc=0 tcrlf=0 tmissing=0 tunreadable=0 pending=0

# one_tree <dir> <label|-> <current: yes|no>: one install; label "-" prints no header
one_tree() {
  local d="$1" label="$2" current="$3" out
  if [ "$label" != - ]; then echo "worktree $label:"; fi
  cd "$d" 2>/dev/null || { echo "  skipped: cannot enter $d"; [ "$current" = yes ] && rc=1; return; }
  if ! out="$(pins_report)"; then
    if [ "$current" = yes ]; then
      echo "this checkout lacks the LF pins of repo step 0.20.0-02: pull the merged upgrade first"
      printf '%s\n' "$out"; rc=1
    else
      pending=$((pending + 1))
      echo "  pending: this worktree lacks the LF pins (its branch predates the upgrade). Merge the upgrade into its branch, or remove the worktree (git worktree remove <path>), then run this step again; once the step is recorded, run it directly: bash -c \"\$(tr -d '\\r' < scripts/lib/sumela-eol.sh)\" sumela-eol --recheckout --all-worktrees"
    fi
    cd "$here"; return
  fi
  if [ "$mode" = --check ]; then
    check_tree
    tcrlf=$((tcrlf + crlf)) tmissing=$((tmissing + missing)) tunreadable=$((tunreadable + unreadable))
    [ "$label" != - ] && echo "  crlf=$crlf missing=$missing unreadable=$unreadable"
  else
    recheckout_tree || rc=1
  fi
  cd "$here"
}

if [ "$all" != true ]; then
  one_tree "$here" - yes
else
  top_p="$(cd "$top" && pwd -P)"
  one_tree "$here" "$top_p" yes
  # The other worktrees, from `git worktree list --porcelain -z` (a NUL ends each line; an empty
  # field ends each record): not the bare entry, not this one; one whose directory is gone is named.
  cur="" skip=false
  wts=()
  while IFS= read -r -d '' f; do
    case "$f" in
      "worktree "*) cur="${f#worktree }"; skip=false ;;
      bare) skip=true ;;
      "") [ -n "$cur" ] && [ "$skip" = false ] && wts[${#wts[@]}]="$cur"; cur="" ;;
    esac
  done < <(git worktree list --porcelain -z 2>/dev/null)
  [ -n "$cur" ] && [ "$skip" = false ] && wts[${#wts[@]}]="$cur"
  k=0
  while [ "$k" -lt "${#wts[@]}" ]; do
    w="${wts[$k]}"; k=$((k + 1))
    wp="$(cd "$w" 2>/dev/null && pwd -P)" || { echo "worktree $w:"; echo "  skipped: its directory is gone (git worktree prune forgets it)"; continue; }
    [ "$wp" = "$top_p" ] && continue
    # No SumelaOS there (its .sumela/VERSION is absent): nothing to fix, nothing pending. A branch
    # on an older release has the install, so it lacks only the pins and counts as pending.
    if [ ! -f "$wp/$prefix.sumela/VERSION" ]; then echo "worktree $wp:"; echo "  skipped: no SumelaOS install at ${prefix:-the top} in it"; continue; fi
    one_tree "$wp/$prefix" "$wp" no
  done
fi
# The total, only when every count could be taken here. pending: the worktrees that lack the pins
# (a gone worktree, or one without the install, does not count).
if [ "$mode" = --check ] && [ "$rc" = 0 ]; then echo "crlf=$tcrlf missing=$tmissing unreadable=$tunreadable pending=$pending"; fi
exit "$rc"
