# shellcheck shell=bash
# -----------------------------------------------------------------------------
# lib/wiki-eol.sh - sumela-wiki.sh eol (R1-16): the wiki's line ends [RU-C3]. Sourced by the
# dispatcher. Twin: lib/wiki-eol.ps1 (--check in full; --recheckout runs this file through Git Bash).
#
# Git for Windows defaults to core.autocrlf=true, which checks the wiki out with CRLF line ends.
# Every reader of the wiki strips a trailing CR, so the tools read such a checkout correctly; this
# subcommand reports it and, once .gitattributes pins the wiki to LF (migration step 0.20.1-02:
# "<wiki path>/** text=auto eol=lf"), checks the wiki out again so the files on disk are LF too.
#
# The wiki must lie in the install's own work tree: git's top seen from the install (WIKI_TOP) and
# from the wiki directory (WIKI_DIR_TOP) must be the same string, both as git prints them, never
# compared with a shell's spelling of a path (case, 8.3 names). A wiki directory in a nested
# repository or a submodule, or one reached through a link into another checkout, is refused
# (exit 3) by both modes, so --recheckout never rewrites a file of another repository
# [R1-16 review]. Its tracked files are read at the path git gives the wiki (WIKI_TOP_REL).
#
#   eol --check        prints one line, crlf=<n>: the tracked files under the wiki whose
#                      working-tree copy has a CRLF line end (git ls-files --eol: w/crlf or
#                      w/mixed). Nothing else is printed when it succeeds, so a migration step can
#                      expect "equals:crlf=0". Changes nothing.
#   eol --recheckout   checks out again, from the index, each tracked file under the wiki that has
#                      a CRLF line end in the working tree while its index blob has none, through
#                      the eol rules in force. [R1-16 review] It refuses, changing nothing:
#                        - while the wiki has staged changes (git diff --cached) or unmerged entries;
#                        - while a file it would rewrite differs from its index entry once its
#                          line ends are normalized (git hash-object, through the eol rules): a
#                          real local change, which a checkout would overwrite.
#                        - while a file it would rewrite changed its mode (git diff-files: a
#                          chmod +x where core.fileMode holds), which a checkout would take back.
#                      A tracked file replaced by a link is never rewritten (named as left).
#                      It does not refuse for untracked files (it never touches them), nor for a
#                      file that only changed its line ends (that is what it is for). A file
#                      flagged assume-unchanged or skip-worktree is left as it is and named.
#                      For each file it rewrites, it first clears the index entry's cached file
#                      data (same mode and blob: the index content does not change), then checks
#                      the file out (git checkout-index -f -u), which writes it through the eol
#                      rules in force and refreshes its entry. It touches no other file: not an
#                      untracked or ignored one, not one outside the wiki, not a symlink. The tool's
#                      git calls run no hook. It prints what it did and then crlf=<n>.
#                      One narrow race remains: a write to such a file between the content check
#                      and the checkout, a moment later, is overwritten.
#                      Files still CRLF afterwards are named with the reason: committed with CRLF
#                      line ends (a commit that renormalizes them fixes it); git writes CRLF there
#                      (core.autocrlf=true and no "eol=lf" rule covers them); or flagged.
# Exit: 0 done (--check: always, once it could count; --recheckout: crlf=0 at the end);
# 1 --recheckout ended with files still CRLF, whether or not it rewrote any (named, then the
# one-line internal-error form), or an internal error; 2 usage; 3 refused, nothing changed (not a
# git work tree, no wiki directory, the wiki in another work tree, staged or unmerged changes, a
# local change or a mode change in a file it would rewrite).
# -----------------------------------------------------------------------------

# _wiki_eol_scan: reads every tracked file under the wiki once. Sets EOL_CRLF (the count
# --check prints) and writes, NUL-separated, paths relative to the top of the work tree:
#   $RT/eol.fix       "<mode> <sha><TAB><path>" for the files a checkout can turn LF
#   $RT/eol.paths     "<path>" of the same files;  $RT/eol.want  their blob ids, one per line
#   $RT/eol.blob      CRLF files whose index blob holds CRLF (committed that way)
#   $RT/eol.skipped   "<tag> <path>" of CRLF files flagged assume-unchanged or skip-worktree
#   $RT/eol.unmerged  "<path>" of unmerged entries
_wiki_eol_scan() {
  local r head info path tag mode sha stage i w last=""
  EOL_CRLF=0 EOL_CANDS="
"
  for r in fix paths want blob skipped unmerged; do : > "$RT/eol.$r" || internal_error "cannot write under $RT"; done
  wiki_git ls-files -z -v -s --eol -- "$EOL_SPEC" > "$RT/eol.ls" || internal_error "git ls-files failed under $(wiki_safe "$WIKI_REL")"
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
    if [ "$stage" != 0 ]; then    # once per path, not once per stage
      [ "$path" = "$last" ] || printf '%s\0' "$path" >> "$RT/eol.unmerged"; last="$path"; continue
    fi
    case "$w" in w/crlf|w/mixed) ;; *) continue ;; esac
    EOL_CRLF=$((EOL_CRLF + 1))
    case "$mode" in 100644|100755) ;; *) continue ;; esac
    case "$tag" in
      H) ;;
      *) printf '%s %s\0' "$tag" "$path" >> "$RT/eol.skipped"; continue ;;     # h, s, S: hidden from git status
    esac
    case "$path" in *"
"*) printf '%s %s\0' "$tag" "$path" >> "$RT/eol.skipped"; continue ;; esac     # a newline: no --stdin-paths
    if [ -L "$WIKI_TOP/$path" ]; then printf 'L %s\0' "$path" >> "$RT/eol.skipped"; continue; fi   # replaced by a link: never rewritten
    case "$i" in
      i/crlf|i/mixed) printf '%s\0' "$path" >> "$RT/eol.blob" ;;
      i/lf|i/none|i/) EOL_CANDS="$EOL_CANDS$path
"
                      printf '%s %s\t%s\0' "$mode" "$sha" "$path" >> "$RT/eol.fix"
                      printf '%s\0' "$path" >> "$RT/eol.paths"; printf '%s\n' "$sha" >> "$RT/eol.want" ;;
    esac
  done < "$RT/eol.ls"
}

# _wiki_eol_list <file> <max>: the NUL-separated entries of <file>, one per line, indented, their
# control bytes as '?'; the first <max>, then "+N more"
_wiki_eol_list() {
  LC_ALL=C tr '\001-\037\177' '?' < "$1" | LC_ALL=C tr '\0' '\n' |
    LC_ALL=C awk -v BINMODE=3 -v max="$2" 'NR <= max { print "  " $0 } END { if (NR > max) print "  +" (NR - max) " more" }'
}
_wiki_eol_count() { LC_ALL=C tr -cd '\0' < "$1" | wc -c | tr -d ' '; }

wiki_eol_main() {
  local mode="" n rc meta path src dst
  [ $# -eq 1 ] || usage_error "eol takes one of --check or --recheckout"
  case "$1" in --check|--recheckout) mode="$1" ;; *) usage_error "eol: unknown argument '$(wiki_safe "$1")' (--check or --recheckout)" ;; esac
  wiki_rt
  if ! wiki_work_tree; then
    _wiki_plain_git -C "$WIKI_ROOT" rev-parse --show-toplevel > /dev/null     # git's own reason, on stderr
    refuse "eol: $(wiki_safe "$WIKI_ROOT") is not in a git work tree"
  fi
  [ -d "$WIKI_DIR" ] || refuse "eol: no wiki directory at $(wiki_safe "$WIKI_REL") (WIKI_PATH)"
  # Same work tree: git's top seen from the install and from the wiki, two strings git printed.
  if [ "$WIKI_DIR_TOP" != "$WIKI_TOP" ]; then
    refuse "eol: the wiki directory $(wiki_safe "$WIKI_REL") is not in this install's work tree ($(wiki_safe "$WIKI_TOP")) but in $(wiki_safe "${WIKI_DIR_TOP:-no work tree}"): a nested repository, a submodule or a link out of the checkout. Nothing was changed."
  fi
  [ -n "$WIKI_TOP_REL" ] || refuse "eol: the wiki directory $(wiki_safe "$WIKI_REL") is the top of the work tree; it must be a directory of its own"
  EOL_SPEC="$WIKI_TOP_REL"
  _wiki_eol_scan
  if [ "$mode" = --check ]; then
    printf 'crlf=%s\n' "$EOL_CRLF"
    return 0
  fi

  # --recheckout: the preconditions, all checked before anything changes.
  if [ -s "$RT/eol.unmerged" ]; then
    wiki_err "eol --recheckout refused: the wiki has unmerged entries; nothing was changed. Finish or abort the merge first:"
    _wiki_eol_list "$RT/eol.unmerged" 20 >&2
    WIKI_EXITING=true; exit 3
  fi
  wiki_git diff --cached --quiet -- "$EOL_SPEC"; rc=$?
  if [ "$rc" -eq 1 ]; then
    wiki_err "eol --recheckout refused: the wiki has staged changes; nothing was changed. Commit them, or unstage them (git restore --staged -- <path>), then run it again:"
    wiki_git diff --cached --name-only -z -- "$EOL_SPEC" > "$RT/eol.staged" || internal_error "git diff --cached failed"
    _wiki_eol_list "$RT/eol.staged" 20 >&2
    WIKI_EXITING=true; exit 3
  fi
  [ "$rc" -eq 0 ] || internal_error "git diff --cached failed under $(wiki_safe "$WIKI_REL")"
  # A mode change (chmod +x) on a file it would rewrite: a checkout would take it back
  # [R1-16 review]. git reports one only where core.fileMode holds.
  wiki_git diff-files --raw -z -- "$EOL_SPEC" > "$RT/eol.raw" || internal_error "git diff-files failed under $(wiki_safe "$WIKI_REL")"
  : > "$RT/eol.modes"
  while IFS= read -r -d '' meta && IFS= read -r -d '' path; do
    src="${meta#:}"; src="${src%% *}"; dst="${meta#* }"; dst="${dst%% *}"
    [ "$src" = "$dst" ] && continue
    case "$EOL_CANDS" in *"
$path
"*) printf '%s %s -> %s\0' "$path" "$src" "$dst" >> "$RT/eol.modes" ;; esac
  done < "$RT/eol.raw"
  if [ -s "$RT/eol.modes" ]; then
    wiki_err "eol --recheckout refused: these wiki files changed their mode (git diff shows it), which a checkout would take back; nothing was changed. Commit the change, or undo it (chmod), then run it again:"
    _wiki_eol_list "$RT/eol.modes" 20 >&2
    WIKI_EXITING=true; exit 3
  fi
  n="$(_wiki_eol_count "$RT/eol.paths")"
  if [ "$n" -gt 0 ]; then
    # Each file must hash, through the eol rules, to its index entry: anything else is a local
    # change that the checkout would overwrite.
    LC_ALL=C tr '\0' '\n' < "$RT/eol.paths" > "$RT/eol.names" || internal_error "reading the list of wiki files failed"
    wiki_git hash-object --stdin-paths < "$RT/eol.names" > "$RT/eol.have" ||
      internal_error "git hash-object failed under $(wiki_safe "$WIKI_REL")"
    LC_ALL=C awk -v BINMODE=3 'FILENAME == ARGV[1] { want[FNR] = $0; next } FILENAME == ARGV[2] { have[FNR] = $0; next }
      have[FNR] != want[FNR] { printf "%s%c", $0, 0 }' "$RT/eol.want" "$RT/eol.have" "$RT/eol.names" > "$RT/eol.changed" ||
      internal_error "comparing the wiki files with the index failed"
    if [ -s "$RT/eol.changed" ]; then
      wiki_err "eol --recheckout refused: these wiki files have changes beyond their line ends, which a checkout would overwrite; nothing was changed. Commit or stash them, then run it again:"
      _wiki_eol_list "$RT/eol.changed" 20 >&2
      WIKI_EXITING=true; exit 3
    fi
    wiki_git update-index -z --index-info < "$RT/eol.fix" ||
      internal_error "git update-index failed; the index's cached file data may be stale (git status refreshes it)"
    wiki_git checkout-index -f -u -z --stdin < "$RT/eol.paths" ||
      internal_error "git checkout-index failed under $(wiki_safe "$WIKI_REL") (git's message is above); git status shows what is left"
    echo "checked out again: $n files under $(wiki_safe "$WIKI_REL")"
  else
    echo "nothing to check out again under $(wiki_safe "$WIKI_REL")"
  fi
  _wiki_eol_scan
  echo "crlf=$EOL_CRLF"
  [ "$EOL_CRLF" -eq 0 ] && return 0
  if [ -s "$RT/eol.paths" ]; then
    wiki_err "still CRLF: git writes these with CRLF line ends here (core.autocrlf=true, or core.eol=crlf), and no 'eol=lf' rule in .gitattributes covers them. Add '$(wiki_safe "$EOL_SPEC")/** text=auto eol=lf' (migration step 0.20.1-02), then run this again:"
    _wiki_eol_list "$RT/eol.paths" 20 >&2
  fi
  if [ -s "$RT/eol.blob" ]; then
    wiki_err "still CRLF: committed with CRLF line ends, so a checkout writes them so. A commit that renormalizes them fixes it (git add --renormalize -- <path>, then commit):"
    _wiki_eol_list "$RT/eol.blob" 20 >&2
  fi
  if [ -s "$RT/eol.skipped" ]; then
    wiki_err "still CRLF, left as they are: flagged assume-unchanged or skip-worktree (h, s or S), so git status would not show a change in them (git update-index --no-assume-unchanged --no-skip-worktree -- <path> clears it); replaced by a link (L); or a name that holds a newline:"
    _wiki_eol_list "$RT/eol.skipped" 20 >&2
  fi
  internal_error "$EOL_CRLF files under $(wiki_safe "$WIKI_REL") are still checked out with CRLF line ends (named above)"
}
