# shellcheck shell=bash
# -----------------------------------------------------------------------------
# lib/wiki-eol.sh - sumela-wiki.sh eol (R1-16): the wiki's line ends [RU-C3]. Sourced by the
# dispatcher. Twin: lib/wiki-eol.ps1 (--check in full; --recheckout runs this file through Git Bash).
#
# Git for Windows defaults to core.autocrlf=true, which checks the wiki out with CRLF line ends.
# Every reader of the wiki strips a trailing CR, so the tools read such a checkout correctly; this
# subcommand reports it and, once .gitattributes pins the wiki to LF (migration step 0.20.1-02:
# "<wiki path>/** text eol=lf"), checks the wiki out again so the files on disk are LF too.
#
#   eol --check        prints one line, crlf=<n>: the tracked files under the wiki whose
#                      working-tree copy has a CRLF line end (git ls-files --eol: w/crlf or
#                      w/mixed). Nothing else is printed when it succeeds, so a migration step can
#                      expect "equals:crlf=0". Changes nothing.
#   eol --recheckout   refuses, changing nothing, unless `git status --porcelain -- <wiki>` is
#                      empty, and while a tracked file under the wiki is flagged assume-unchanged
#                      or skip-worktree (git status does not show changes in it). Then checks out
#                      again, from the index, each tracked file under the wiki that has a CRLF
#                      line end in the working tree and whose index blob has none: first its index
#                      entry's cached file data is cleared (same mode and blob: the index content
#                      does not change), then it is checked out (git checkout-index -f -u), which
#                      writes it through the eol rules in force and refreshes its entry. Right
#                      before that, each file's content is hashed through the same rules and must
#                      still equal its index entry, else nothing is checked out. It touches no
#                      other file: not an untracked or ignored one, not one outside the wiki, not
#                      a symlink. git runs no hook. It prints what it did and then crlf=<n>.
#                      Files still CRLF afterwards are named with the reason: committed with CRLF
#                      line ends (a commit that renormalizes them fixes it), or git still writes
#                      CRLF there (core.autocrlf=true and no "text eol=lf" rule covers them).
# Exit: 0 done (--check: always, once it could count); 2 usage; 3 refused, or files still CRLF
# after --recheckout, or not a git checkout, or no wiki directory; 1 internal error.
# -----------------------------------------------------------------------------

# _wiki_eol_git <args>...: git at the top of WIKI_ROOT's work tree; pathspecs literal; a hook's
# GIT_* variables do not redirect it to another repository.
_wiki_eol_git() {
  ( unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_PREFIX
    GIT_LITERAL_PATHSPECS=1 git -C "$EOL_TOP" -c core.quotepath=off "$@" )
}

# _wiki_eol_scan: reads every tracked file under the wiki once. Sets EOL_CRLF (the count
# --check prints) and writes, NUL-separated:
#   $RT/eol.fix      "<mode> <sha><TAB><path>" for the files a checkout can turn LF
#   $RT/eol.paths    "<path>" of the same files
#   $RT/eol.blob     "<path>" of CRLF files whose index blob holds CRLF (committed that way)
#   $RT/eol.flagged  "<tag> <path>" of entries git status does not watch (assume-unchanged,
#                    skip-worktree) or that are unmerged
# Paths are relative to the top of the work tree.
_wiki_eol_scan() {
  local r head info path tag mode sha stage i w
  EOL_CRLF=0
  : > "$RT/eol.fix" && : > "$RT/eol.paths" && : > "$RT/eol.blob" && : > "$RT/eol.flagged" ||
    internal_error "cannot write under $RT"
  _wiki_eol_git ls-files -z -v -s --eol -- "$EOL_SPEC" > "$RT/eol.ls" ||
    internal_error "git ls-files failed under $WIKI_REL"
  while IFS= read -r -d '' r; do
    # "<tag> <mode> <sha> <stage><TAB><i/..> <w/..> <attr/..><TAB><path>"; the eol fields are
    # padded with spaces.
    head="${r%%"$WIKI_TAB"*}"; r="${r#*"$WIKI_TAB"}"
    info="${r%%"$WIKI_TAB"*}"; path="${r#*"$WIKI_TAB"}"
    tag="${head%% *}"; head="${head#* }"
    mode="${head%% *}"; head="${head#* }"
    sha="${head%% *}"; stage="${head#* }"
    i="${info%% *}"; info="${info#"$i"}"; info="${info#"${info%%[! ]*}"}"
    w="${info%% *}"
    case "$tag" in
      H) [ "$stage" = 0 ] || printf '%s %s\0' "$tag" "$path" >> "$RT/eol.flagged" ;;
      *) printf '%s %s\0' "$tag" "$path" >> "$RT/eol.flagged" ;;
    esac
    case "$w" in w/crlf|w/mixed) ;; *) continue ;; esac
    EOL_CRLF=$((EOL_CRLF + 1))
    case "$mode" in 100644|100755) ;; *) continue ;; esac
    case "$i" in
      i/crlf|i/mixed) printf '%s\0' "$path" >> "$RT/eol.blob" ;;
      i/lf|i/none|i/) printf '%s %s\t%s\0' "$mode" "$sha" "$path" >> "$RT/eol.fix"
                      printf '%s\0' "$path" >> "$RT/eol.paths" ;;
    esac
  done < "$RT/eol.ls"
}

# _wiki_eol_list <file> <max>: the NUL-separated entries of <file>, one per line, indented; the
# first <max>, then "+N more"
_wiki_eol_list() {
  LC_ALL=C tr '\0' '\n' < "$1" | LC_ALL=C awk -v max="$2" 'NR <= max { print "  " $0 } END { if (NR > max) print "  +" (NR - max) " more" }'
}

wiki_eol_main() {
  local mode="" status n left
  [ $# -eq 1 ] || usage_error "eol takes one of --check or --recheckout"
  case "$1" in --check|--recheckout) mode="$1" ;; *) usage_error "eol: unknown argument '$1' (--check or --recheckout)" ;; esac
  # git's own message, when it has one, is printed above ours.
  EOL_TOP="$(cd "$WIKI_ROOT" && unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_PREFIX &&
    git rev-parse --show-toplevel)" && [ -n "$EOL_TOP" ] || refuse "eol: $WIKI_ROOT is not in a git work tree"
  [ -d "$WIKI_DIR" ] || refuse "eol: no wiki directory at $WIKI_REL (WIKI_PATH)"
  # The wiki as a pathspec from the top of the work tree (an absolute WIKI_PATH is taken as is).
  EOL_SPEC="$(cd "$WIKI_DIR" && unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_PREFIX &&
    git rev-parse --show-prefix)" || refuse "eol: the wiki directory $WIKI_REL is not in the work tree of $WIKI_ROOT"
  EOL_SPEC="${EOL_SPEC%/}"
  [ -n "$EOL_SPEC" ] || refuse "eol: the wiki directory $WIKI_REL is the top of the work tree; it must be a directory of its own"
  wiki_rt
  _wiki_eol_scan
  if [ "$mode" = --check ]; then
    printf 'crlf=%s\n' "$EOL_CRLF"
    return 0
  fi

  # --recheckout: the preconditions, all checked before anything changes.
  status="$(_wiki_eol_git status --porcelain -- "$EOL_SPEC")" || internal_error "git status failed"
  if [ -n "$status" ]; then
    wiki_err "eol --recheckout refused: the wiki has changes git status shows; nothing was changed. Commit or stash them, then run it again:"
    printf '%s\n' "$status" | LC_ALL=C awk 'NR <= 20 { print "  " $0 } END { if (NR > 20) print "  +" (NR - 20) " more" }' >&2
    exit 3
  fi
  if [ -s "$RT/eol.flagged" ]; then
    wiki_err "eol --recheckout refused: these files are flagged assume-unchanged or skip-worktree (h, S or s), or unmerged, so git status does not show a change in them and a checkout could overwrite it; nothing was changed. Clear the flag (git update-index --no-assume-unchanged --no-skip-worktree -- <path>) and check them:"
    _wiki_eol_list "$RT/eol.flagged" 20 >&2
    exit 3
  fi
  n="$(LC_ALL=C tr -cd '\0' < "$RT/eol.paths" | wc -c | tr -d ' ')"
  if [ "$n" -gt 0 ]; then
    # Each file must still hash to its index entry through the eol rules (a change made since
    # git status ran would otherwise be overwritten).
    LC_ALL=C tr '\0' '\n' < "$RT/eol.fix" | LC_ALL=C awk -F '\t' '{ split($1, a, " "); print a[2] }' > "$RT/eol.want" &&
      LC_ALL=C tr '\0' '\n' < "$RT/eol.paths" | _wiki_eol_git hash-object --stdin-paths > "$RT/eol.have" ||
      internal_error "git hash-object failed under $WIKI_REL"
    if ! cmp -s "$RT/eol.want" "$RT/eol.have"; then
      refuse "eol --recheckout refused: a file under $WIKI_REL changed while it ran; nothing was changed. Run it again."
    fi
    _wiki_eol_git update-index -z --index-info < "$RT/eol.fix" ||
      internal_error "git update-index failed; the index's cached file data may be stale (git status refreshes it)"
    _wiki_eol_git checkout-index -f -u -z --stdin < "$RT/eol.paths" ||
      internal_error "git checkout-index failed under $WIKI_REL (git's message is above); git status shows what is left"
    echo "checked out again: $n files under $WIKI_REL"
  else
    echo "nothing to check out again under $WIKI_REL"
  fi
  _wiki_eol_scan
  echo "crlf=$EOL_CRLF"
  [ "$EOL_CRLF" -eq 0 ] && return 0
  left=0
  if [ -s "$RT/eol.blob" ]; then
    wiki_err "still CRLF: committed with CRLF line ends, so a checkout writes them so. A commit that renormalizes them fixes it (git add --renormalize -- <path>, then commit):"
    _wiki_eol_list "$RT/eol.blob" 20 >&2
    left=1
  fi
  if [ -s "$RT/eol.paths" ]; then
    wiki_err "still CRLF: git writes these with CRLF line ends here (core.autocrlf=true, or core.eol=crlf), and no 'text eol=lf' rule in .gitattributes covers them. Add '$EOL_SPEC/** text eol=lf' (migration step 0.20.1-02), then run this again:"
    _wiki_eol_list "$RT/eol.paths" 20 >&2
    left=1
  fi
  [ "$left" = 1 ] || wiki_err "still CRLF: $EOL_CRLF files that are not regular files in the index (symlinks or submodules); they were left as they are"
  exit 3
}
