# shellcheck shell=bash
# -----------------------------------------------------------------------------
# lib/wiki-reviewtree.sh - sumela-wiki.sh review-tree (R1-28b, DEC-5): the hash a code review is
# bound to. Sourced by the dispatcher. There is no PowerShell module on purpose: the hash decides
# whether reviewed code may ship, so there is one implementation, and sumela-wiki.ps1 runs this
# file through Git Bash.
#
#   review-tree --index      the tree `git commit` would write from the index
#   review-tree --worktree   the tree `git add -A` and then `git commit` would write: the tracked
#                            files as they are on disk, and the untracked files that are not
#                            ignored. `git diff` does not show untracked files, so they are named
#                            on stderr: the reviewer has to be given them.
#   review-tree --head       the tree of HEAD
#
# Each prints one line, tree:<id>, the id of a git tree object that exists in the repository, and
# names on stderr the mode and checkout hashed (compare it with the checkout under review) and how many
# pages were left out, or why none. At a gate: --index before the commit, --head after it. The
# three agree when they hold the same content: --worktree before `git add -A`, --index after it
# and --head after the commit print the same line.
#
# What is hashed: that whole tree, minus the wiki's own pages, plus one marker.
#   - Left out: an entry under the wiki directory with mode 100644 whose name ends in ".md". It
#     stays in when a part of its path below the wiki directory starts with ".", when the path
#     holds a "\", or when it is named AGENTS*.md, CLAUDE*.md, GEMINI*.md, SKILL*.md or _SCHEMA.md
#     (any case, and any Latin spelling a case-insensitive disk may read so): agents load those by
#     name. An executable, a symbolic link, a submodule and every other file type under the wiki
#     directory stay in.
#   - The marker: <wiki directory>/.review-tree-left-out, an empty file that is always added. It
#     binds the hash to the directory that was left out, so another WIKI_PATH at the gate than at
#     the review gives another hash. It also means that no line printed here equals a plain
#     `git write-tree`: a report written before 0.20.1 reads as stale.
# The result is compared with the full tree before it is printed: anything but those deletions
# and that marker is an error.
#
# NOTHING is left out, and stderr says why, when the wiki directory is outside the repository or is
# reached through a symbolic link (the directory itself or a parent, on disk or in the tree hashed);
# when a link in the tree hashed leads to it, into it or to a parent of it, through other links too,
# or cannot be resolved from the tree (absolute, out of the repository, a loop): code or an agent may
# read a page through it; when a part of its path starts with "." (an agent's own directory); or when
# git spells its path another way. The hash is then the whole tree plus another marker,
# .review-tree-nothing-left-out at its top. A tree that already holds that name is refused in every
# mode, so a hash of one kind never equals one of the other.
#
# Refused (exit 3): a wiki directory that is the top of the work tree, or a repository of its own
# inside it (a submodule too); one that holds, is, or lies in .sumela/, scripts/ or
# docs/second-brain/artifacts/ of the install or, outside the install, of the top of the work tree; a file or a submodule on its path in the tree; unmerged index
# entries; no commit yet (--head); a tree that already holds the marker; and a GIT_* variable
# that points git at another repository, index, object store or attribute source, because `git
# commit` would obey it.
#
# What cannot hide a change, and why:
#   - assume-unchanged, skip-worktree, core.ignoreStat, stat data: --worktree reads every tracked
#     file again through a new index without flags or stat data. A skip-worktree file that is not on
#     disk (a sparse checkout) counts as its index entry, which is what a commit records.
#   - intent-to-add: --index leaves such an entry out, as `git commit` does; --worktree reads the
#     file.
#   - refs/replace: ignored (GIT_NO_REPLACE_OBJECTS=1).
#   - clean filters, core.autocrlf, core.fileMode=false: the hash holds the content a commit would
#     store, so what they change or drop is not committed either.
#   - a submodule: its entry is the commit checked out there, whatever submodule.<name>.ignore says.
#     Its uncommitted changes cannot be committed from this repository.
#   - ignored files: not in the hash and not in a commit. One added with -f moves --index and --head.
#   - names that differ in case: compared byte for byte; another spelling of the wiki's path stays in.
#
# Known limits:
#   - SUMELA_SUMMARIES_DIR outside the wiki directory stays in the hash: committing a summary there
#     makes a review stale.
#   - a wrong WIKI_PATH at the review and at the gate alike leaves out that directory's plain .md
#     pages both times. stderr and the marker in the tree show which directory it was.
#   - task records, summaries and the other pages are bookkeeping by decision, although agents read
#     them: one can carry instructions that no review saw.
#   - a page that a build or a test executes (a doctest, a literate script) is left out like any
#     other. A tracked link outside the wiki to such a page puts the whole wiki back in the hash.
#   - a link into the wiki is not seen inside a submodule, nor, on a disk that ignores them, when its
#     target differs from a non-Latin wiki path only in case or Unicode form.
#
# The index is never written: a copy is. --worktree stores the files it reads, the untracked
# ones too (a secret among them), as loose objects in the repository; no ref names them, so they are
# not pushed, and git gc removes them later. It
# runs the clean filters the repository configures, as `git add` does.
# Exit: 0 printed; 1 an error; 2 usage; 3 refused. Every failure prints one line on stderr and no
# hash. No hash means the review is STALE.
# -----------------------------------------------------------------------------

_RT_MARK=.review-tree-left-out
_RT_FULL=.review-tree-nothing-left-out
_rt_stop() { refuse "review-tree: $1. No hash: the review counts as STALE."; }
# _rt_fail <what>: exit 1, with the first line git printed, if any
_rt_fail() {
  local why=""
  [ -s "$RT/rt.err" ] && IFS= read -r why < "$RT/rt.err"
  internal_error "$1${why:+: $(wiki_safe "$why")}; no hash: the review counts as STALE"
}

# _rt_git <index file> <args>...: wiki_git on that index file, with replace refs off and every
# setting that would let git skip a file or an error fixed; stderr goes to $RT/rt.err
_rt_git() {
  local idx="$1"
  shift
  ( unset GIT_PREFIX GIT_CONFIG
    GIT_INDEX_FILE="$idx" GIT_NO_REPLACE_OBJECTS=1 GIT_NO_LAZY_FETCH=1 GIT_LITERAL_PATHSPECS=1 exec git -C "$WIKI_TOP" \
      -c core.hooksPath=/dev/null/sumela-wiki-no-hooks -c core.fsmonitor=false -c core.quotepath=off \
      -c core.sparseCheckout=false -c index.sparse=false -c core.splitIndex=false -c core.ignoreStat=false \
      -c core.checkStat=default -c core.trustctime=true -c core.safecrlf=false -c add.ignoreErrors=false "$@" ) 2> "$RT/rt.err"
}

# _rt_protected <path from the top>: refuses one that holds, is, or lies in what a review must cover
_rt_protected() {
  local p a b
  a="$(printf '%s' "/$1/" | tr 'A-Z' 'a-z')"
  case "$a" in */.sumela/*) _rt_stop "the wiki directory $(wiki_safe "$WIKI_REL") (WIKI_PATH) lies in .sumela/, which a review must cover" ;; esac
  # The install's own directories and, for a wiki outside an install below the top, those of the top
  # (an install at scripts/tool keeps its wiki below the top's scripts/).
  set -- "$WIKI_PREFIX.sumela" "${WIKI_PREFIX}scripts" "${WIKI_PREFIX}docs/second-brain/artifacts"
  case "$a" in "$(printf '%s' "/$WIKI_PREFIX" | tr 'A-Z' 'a-z')"*) ;; *) set -- "$@" .sumela scripts docs/second-brain/artifacts ;; esac
  for p in "$@"; do
    b="$(printf '%s' "/$p/" | tr 'A-Z' 'a-z')"
    case "$a" in "$b"*) _rt_stop "the wiki directory $(wiki_safe "$WIKI_REL") (WIKI_PATH) lies in $p/, which a review must cover" ;; esac
    case "$b" in "$a"*) _rt_stop "the wiki directory $(wiki_safe "$WIKI_REL") (WIKI_PATH) holds $p/, which a review must cover" ;; esac
  done
}

# _rt_dot <path from the top>: 0 when a part of it below the install starts with "."
_rt_dot() { case "/${1#"$WIKI_PREFIX"}" in */.*) RT_WHY="has a part that starts with a dot"; return 0 ;; esac; return 1; }

# _rt_link: 0 when a part of the configured wiki path, below the install, is a symbolic link on disk
_rt_link() {
  local rest p="$WIKI_ROOT"
  case "$WIKI_DIR" in "$WIKI_ROOT"/*) rest="${WIKI_DIR#"$WIKI_ROOT"/}" ;; *) return 1 ;; esac
  while [ -n "$rest" ]; do
    p="$p/${rest%%/*}"
    [ ! -L "$p" ] || return 0
    case "$rest" in */*) rest="${rest#*/}" ;; *) rest="" ;; esac
  done
  return 1
}

# _rt_guard: refuses, or sets RT_WIKI (the wiki directory from the top of the work tree), or sets
# RT_WHY, the reason why nothing is left out
_rt_guard() {
  local v a top
  for v in GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES \
           GIT_NAMESPACE GIT_GRAFT_FILE GIT_REPLACE_REF_BASE GIT_ATTR_SOURCE; do
    [ -z "${!v+x}" ] || _rt_stop "$v is set, so git would read or commit something else than this checkout; unset it"
  done
  wiki_work_tree || _rt_stop "$(wiki_safe "$WIKI_ROOT") is not in a git work tree"
  [ "$WIKI_TOP/$WIKI_PREFIX" -ef "$WIKI_ROOT" ] || _rt_stop "git's work tree ($(wiki_safe "$WIKI_TOP")) does not hold this install (core.worktree)"
  if ! _wiki_abs "$WIKI_REL"; then
    _rt_protected "$WIKI_PREFIX$WIKI_REL"
    ! _rt_dot "$WIKI_PREFIX$WIKI_REL" || return 0
  fi
  if _rt_link; then RT_WHY="is reached through a symbolic link"; return 0; fi
  RT_WIKI="$WIKI_TOP_REL"
  if [ -z "$RT_WIKI" ]; then
    [ -z "$WIKI_DIR_TOP" ] || [ "$WIKI_DIR_TOP" != "$WIKI_TOP" ] || _rt_stop "the wiki directory $(wiki_safe "$WIKI_REL") (WIKI_PATH) is the top of this work tree"
    a="$(cd -P -- "$WIKI_DIR" 2>/dev/null && pwd "$WIKI_PWD")" || a=""
    top="$(cd -P -- "$WIKI_TOP" 2>/dev/null && pwd "$WIKI_PWD")" && [ -n "$top" ] || _rt_fail "cannot enter $(wiki_safe "$WIKI_TOP")"
    case "$a" in "$top"/*) _rt_stop "the wiki directory $(wiki_safe "$WIKI_REL") (WIKI_PATH) is a repository of its own inside this work tree" ;; esac
    RT_WHY="is outside this repository"; return 0
  fi
  _rt_protected "$RT_WIKI"
  # An absolute WIKI_PATH may name the directory through a link above the install, or in another spelling.
  a="${WIKI_DIR%/"$RT_WIKI"}"
  if [ "$a" = "$WIKI_DIR" ] || [ ! "$a" -ef "$WIKI_TOP" ]; then RT_WHY="is $(wiki_safe "$RT_WIKI") for git (a symbolic link or another spelling)"; return 0; fi
  _rt_dot "$RT_WIKI" || return 0
}

# _rt_fold <text>: RT_F = <text> as a disk that ignores case may read it: Latin letters folded
# through fold-latin.tsv, the Kelvin and Angstrom signs too, invisible and combining characters dropped
_RT_FROM=() _RT_TO=()
_rt_fold() {
  local k t i v
  RT_F="$1"
  case "$RT_F" in *[!\ -~]*) ;; *) return 0 ;; esac
  if [ "${#_RT_FROM[@]}" -eq 0 ]; then
    while IFS="$WIKI_TAB" read -r k t || [ -n "$k" ]; do
      t="${t%$'\r'}"; case "$k" in ''|'#'*) continue ;; esac
      _RT_FROM[${#_RT_FROM[@]}]="$k"; _RT_TO[${#_RT_TO[@]}]="$t"
    done < "$WIKI_TOOL_DIR/fold-latin.tsv"
    [ "${#_RT_FROM[@]}" -gt 100 ] || _rt_fail "cannot read fold-latin.tsv"
    _RT_FROM[${#_RT_FROM[@]}]=$'\342\204\252'; _RT_TO[${#_RT_TO[@]}]=k
    _RT_FROM[${#_RT_FROM[@]}]=$'\342\204\253'; _RT_TO[${#_RT_TO[@]}]=a
  fi
  # U+0300-036F, 00AD, 061C, 180B-180F, 200B-200F, 202A-202E, 2060-206F, FE00-FE0F, FEFF
  for v in $'\314'[$'\200'-$'\277'] $'\315'[$'\200'-$'\257'] $'\302\255' $'\330\234' $'\341\240'[$'\213'-$'\217'] $'\342\200'[$'\213'-$'\217'] \
           $'\342\200'[$'\252'-$'\256'] $'\342\201'[$'\240'-$'\257'] $'\357\270'[$'\200'-$'\217'] $'\357\273\277'; do RT_F="${RT_F//$v/}"; done
  for ((i = 0; i < ${#_RT_FROM[@]}; i++)); do
    case "$RT_F" in *[!\ -~]*) ;; *) return 0 ;; esac
    RT_F="${RT_F//"${_RT_FROM[i]}"/${_RT_TO[i]}}"
  done
}

# _rt_left_out <mode> <path>: 0 when the entry is one of the wiki's own pages
_rt_left_out() {
  local rc=0 RT_F
  [ -z "$RT_WHY" ] && [ "$1" = 100644 ] || return 1
  case "$2" in "$RT_WIKI"/*.md) _rt_fold "${2#"$RT_WIKI"/}" ;; *) return 1 ;; esac
  case "/$RT_F" in */.*|*\\*) return 1 ;; esac
  shopt -s nocasematch
  case "${RT_F##*/}" in AGENTS*|CLAUDE*|GEMINI*|SKILL*|_SCHEMA.md) rc=1 ;; esac
  shopt -u nocasematch
  return "$rc"
}

# _rt_index: RT_TREE = the tree a commit of the index would write, from a copy of the index
_rt_index() {
  local f
  # Not --git-path index: git answers that with GIT_INDEX_FILE, which _rt_git sets.
  f="$(_rt_git "$RT/rt.none" rev-parse --absolute-git-dir)" && [ -n "$f" ] || _rt_fail "cannot find the index"
  f="$f/index"
  if [ -e "$f" ]; then cp -- "$f" "$RT/rt.idx" 2> "$RT/rt.err" || _rt_fail "cannot copy the index"; fi
  _rt_git "$RT/rt.idx" ls-files -u -z > "$RT/rt.unmerged" || _rt_fail "git ls-files failed"
  [ ! -s "$RT/rt.unmerged" ] || _rt_stop "the index has unmerged entries"
  RT_TREE="$(_rt_git "$RT/rt.idx" write-tree)" && [ -n "$RT_TREE" ] || _rt_fail "git write-tree failed"
}

# _rt_worktree: RT_TREE = the tree of the files on disk (needs _rt_index first)
_rt_worktree() {
  local r tag mode sha path
  _rt_git "$RT/rt.idx" ls-files -o --exclude-standard -z > "$RT/rt.new" || _rt_fail "git ls-files failed"
  # The entries `git add` would not follow: skip-worktree ones and submodules. Records become
  # lines for sed (a newline in a name travels as \001).
  _rt_git "$RT/rt.idx" ls-files -v -s -z > "$RT/rt.ls" || _rt_fail "git ls-files failed"
  tr '\n\000' '\001\n' < "$RT/rt.ls" | sed -n -e '/^[Ss] /p' -e '/^. 160000 /p' | tr '\n\001' '\000\n' > "$RT/rt.special" ||
    _rt_fail "cannot read the index entries"
  _rt_git "$RT/rt.wt" read-tree "$RT_TREE" || _rt_fail "git read-tree failed"
  _rt_git "$RT/rt.wt" add -A || _rt_fail "git add failed on the working tree"
  : > "$RT/rt.fix" || _rt_fail "cannot write under $RT"
  while IFS= read -r -d '' r; do             # "<tag> <mode> <id> <stage><TAB><path>"
    path="${r#*"$WIKI_TAB"}"; r="${r%%"$WIKI_TAB"*}"
    tag="${r%% *}"; r="${r#* }"; mode="${r%% *}"; r="${r#* }"; sha="${r%% *}"
    if [ "$mode" = 160000 ] && [ -e "$WIKI_TOP/$path/.git" ]; then
      sha="$(GIT_NO_REPLACE_OBJECTS=1 _wiki_plain_git -C "$WIKI_TOP/$path" rev-parse -q --verify 'HEAD^{commit}' 2> "$RT/rt.err")" && [ -n "$sha" ] ||
        _rt_fail "cannot read the commit of the submodule $(wiki_safe "$path")"
    else
      case "$tag" in S|s) ;; *) continue ;; esac
      [ ! -e "$WIKI_TOP/$path" ] && [ ! -L "$WIKI_TOP/$path" ] || continue
    fi
    printf '%s %s\t%s\0' "$mode" "$sha" "$path" >> "$RT/rt.fix"
  done < "$RT/rt.special"
  if [ -s "$RT/rt.fix" ]; then _rt_git "$RT/rt.wt" update-index -z --index-info < "$RT/rt.fix" || _rt_fail "git update-index failed"; fi
  RT_TREE="$(_rt_git "$RT/rt.wt" write-tree)" && [ -n "$RT_TREE" ] || _rt_fail "git write-tree failed"
}

# _rt_untracked: RT_NEW, RT_NAMES: the untracked files in the hash (after _rt_reduce)
_rt_untracked() {
  local path n=0 names=""
  while IFS= read -r -d '' path; do
    _rt_left_out 100644 "$path" && [ ! -x "$WIKI_TOP/$path" ] && [ ! -L "$WIKI_TOP/$path" ] && continue
    n=$((n + 1)); [ "$n" -gt 5 ] || names="$names${names:+, }$(wiki_safe "$path")"
  done < "$RT/rt.new"
  [ "$n" -le 5 ] || names="$names, +$((n - 5)) more"
  RT_NEW="$n" RT_NAMES="$names"
}

# _rt_tree_path: the wiki path in RT_TREE: a link in it means that nothing is left out (RT_WHY);
# a file or a submodule in it is refused
_rt_tree_path() {
  local rest="$RT_WIKI" p="" r
  while [ -n "$rest" ]; do
    p="$p${p:+/}${rest%%/*}"
    case "$rest" in */*) rest="${rest#*/}" ;; *) rest="" ;; esac
    _rt_git "$RT/rt.none" ls-tree -z --full-tree "$RT_TREE" -- "$p" > "$RT/rt.part" || _rt_fail "git ls-tree failed"
    r=""; IFS= read -r -d '' r < "$RT/rt.part"
    case "$r" in
      ''|"040000 "*) ;;
      "120000 "*) RT_WHY="is reached through a symbolic link in this tree"; return 0 ;;
      *) _rt_stop "$(wiki_safe "$p"), on the path of the wiki directory (WIKI_PATH), is a file or a submodule in this tree" ;;
    esac
  done
}

# _rt_links: a link in RT_TREE that leads to the wiki's pages, or that the tree alone cannot resolve,
# means that nothing is left out (RT_WHY names it): a page read through it is not bookkeeping.
# A link in the wiki counts unless it is named like a plain page.
_rt_links() {
  local r path hdr tgt who RT_F
  _rt_git "$RT/rt.none" ls-tree -r -z --full-tree "$RT_TREE" > "$RT/rt.all" || _rt_fail "git ls-tree failed"
  tr '\n\000' '\001\n' < "$RT/rt.all" | sed -n '/^120000 /p' > "$RT/rt.links" || _rt_fail "cannot read the links"
  [ -s "$RT/rt.links" ] || return 0
  LC_ALL=C awk -v BINMODE=3 '{ print $3 }' < "$RT/rt.links" | cut -f1 > "$RT/rt.ids" || _rt_fail "cannot read the links"
  _rt_git "$RT/rt.none" cat-file --batch < "$RT/rt.ids" > "$RT/rt.targets" || _rt_fail "git cat-file failed"
  : > "$RT/rt.map" || _rt_fail "cannot write under $RT"
  while IFS= read -r r <&3; do
    path="${r#*"$WIKI_TAB"}"
    IFS= read -r hdr <&4 && IFS= read -r tgt <&4 || _rt_fail "cannot read the link $(wiki_safe "$path")"
    # A target that holds a newline, a tab, a \ or a NUL, and a name that does: not resolved.
    if [ "${hdr##* }" != "${#tgt}" ]; then RT_WHY="may be reached by the link $(wiki_safe "$path")"; return 0; fi
    case "$path$tgt" in *"$WIKI_TAB"*|*$'\001'*|*\\*) RT_WHY="may be reached by the link $(wiki_safe "$path")"; return 0 ;; esac
    who=1; _rt_left_out 100644 "$path" && who=0
    _rt_fold "$path"; r="$RT_F"; _rt_fold "$tgt"
    printf '%s\t%s\t%s\t%s\t%s\n' "$who" "$path" "$r" "$tgt" "$RT_F" >> "$RT/rt.map" || _rt_fail "cannot write under $RT"
  done 3< "$RT/rt.links" 4< "$RT/rt.targets"
  _rt_fold "$RT_WIKI"
  r="$(RT_W="$RT_F" LC_ALL=C awk -v BINMODE=3 -F '\t' '
    # Where link i leads: the folded path from the top, or "?" when the tree cannot say. Every path is
    # carried as spelled (d) and folded (fd). A step that only matches a link once folded may or may not
    # be that link on the disk: "?".
    function up(p) { return sub(/\/[^\/]*$/, "", p) ? p : "" }
    function lead(i,   d, fd, t, ft, c, fc, p, fp, k, hops) {
      d = up(name[i]); fd = up(fold[i]); t = to[i]; ft = fto[i]
      if (t ~ /^\//) return "?"
      while (t != "") {
        if (k = index(t, "/")) { c = substr(t, 1, k - 1); t = substr(t, k + 1) } else { c = t; t = "" }
        if (k = index(ft, "/")) { fc = substr(ft, 1, k - 1); ft = substr(ft, k + 1) } else { fc = ft; ft = "" }
        if (c == "" || c == ".") continue
        if (c == "..") { if (d == "") return "?"; d = up(d); fd = up(fd); continue }
        if (fc == "" || fc == "." || fc == "..") return "?"
        p = (d == "") ? c : d "/" c; fp = (fd == "") ? fc : fd "/" fc
        if (p in at) {
          if (++hops > 40 || to[at[p]] ~ /^\//) return "?"
          t = to[at[p]] ((t == "") ? "" : "/" t); ft = fto[at[p]] ((ft == "") ? "" : "/" ft)
        } else if (fp in fat) return "?"
        else { d = p; fd = fp }
      }
      return fd }
    { who[NR] = $1; name[NR] = $2; fold[NR] = tolower($3); to[NR] = $4; fto[NR] = tolower($5); at[$2] = NR; fat[tolower($3)] = NR }
    END {
      w = tolower(ENVIRON["RT_W"])
      for (i = 1; i <= NR; i++) {
        if (!who[i]) continue
        t = lead(i)
        if (t == "?") { print "may be reached by the link " name[i]; exit }
        if (t == "" || index(t "/", w "/") == 1 || index(w "/", t "/") == 1) { print "is reached by the link " name[i]; exit }
      } }' < "$RT/rt.map")" || _rt_fail "cannot resolve the links"
  RT_WHY="$(wiki_safe "$r")"
}

# _rt_reduce: RT_OUT = RT_TREE without the wiki's own pages, with its marker; checked
_rt_reduce() {
  local r mode sha path blob marker n=0 d=0 mark=0
  # The marker of a full tree is reserved in every mode, so no hash of one kind equals one of the other.
  _rt_git "$RT/rt.none" ls-tree -z --full-tree "$RT_TREE" -- "$_RT_FULL" > "$RT/rt.part" || _rt_fail "git ls-tree failed"
  [ ! -s "$RT/rt.part" ] || _rt_stop "this tree holds $_RT_FULL, a name review-tree reserves; remove it"
  [ -n "$RT_WHY" ] || _rt_tree_path
  [ -n "$RT_WHY" ] || _rt_links
  marker="$RT_WIKI/$_RT_MARK"; [ -z "$RT_WHY" ] || marker="$_RT_FULL"
  : > "$RT/rt.wiki" || _rt_fail "cannot write under $RT"
  if [ -z "$RT_WHY" ]; then _rt_git "$RT/rt.none" ls-tree -r -z --full-tree "$RT_TREE" -- "$RT_WIKI" > "$RT/rt.wiki" || _rt_fail "git ls-tree failed"; fi
  : > "$RT/rt.drop" || _rt_fail "cannot write under $RT"
  while IFS= read -r -d '' r; do             # "<mode> <type> <id><TAB><path>"
    path="${r#*"$WIKI_TAB"}"; r="${r%%"$WIKI_TAB"*}"; mode="${r%% *}"; sha="${r##* }"
    [ "$path" != "$marker" ] || _rt_stop "this tree holds $(wiki_safe "$path"), a name review-tree reserves; remove it"
    _rt_left_out "$mode" "$path" || continue
    n=$((n + 1)); printf '0 %s\t%s\0' "${sha//?/0}" "$path" >> "$RT/rt.drop"
  done < "$RT/rt.wiki"
  blob="$(_rt_git "$RT/rt.none" hash-object -w --stdin < /dev/null)" && [ -n "$blob" ] || _rt_fail "git hash-object failed"
  printf '100644 %s\t%s\0' "$blob" "$marker" >> "$RT/rt.drop" || _rt_fail "cannot write under $RT"
  _rt_git "$RT/rt.out" read-tree "$RT_TREE" || _rt_fail "git read-tree failed"
  _rt_git "$RT/rt.out" update-index -z --index-info < "$RT/rt.drop" || _rt_fail "git update-index failed"
  RT_OUT="$(_rt_git "$RT/rt.out" write-tree)" || _rt_fail "git write-tree failed"
  # Read back: what differs from the full tree is exactly the pages left out and the marker.
  _rt_git "$RT/rt.none" diff-tree -r -z --raw --no-renames --no-abbrev "$RT_TREE" "$RT_OUT" > "$RT/rt.diff" || _rt_fail "git diff-tree failed"
  while IFS= read -r -d '' r && IFS= read -r -d '' path; do      # ":<old mode> <new mode> <old id> <new id> <status>", "<path>"
    mode="${r#:}"; mode="${mode%% *}"
    if [ "${r##* }" = D ] && _rt_left_out "$mode" "$path"; then d=$((d + 1))
    elif [ "${r##* }" = A ] && [ "$path" = "$marker" ]; then mark=$((mark + 1))
    else _rt_fail "leaving out the wiki would also change $(wiki_safe "$path")"; fi
  done < "$RT/rt.diff"
  [ "$d" -eq "$n" ] && [ "$mark" -eq 1 ] || _rt_fail "the tree without the wiki does not read back as written"
  RT_PAGES="$n"
  case "$RT_OUT" in ''|*[!0-9a-f]*) _rt_fail "git write-tree printed no tree id" ;; esac
}

wiki_reviewtree_main() {
  local mode RT_WIKI="" RT_TREE="" RT_OUT="" RT_WHY="" RT_PAGES=0 RT_NEW=0 RT_NAMES=""
  [ $# -eq 1 ] || usage_error "review-tree takes one of --index, --worktree or --head; no hash was printed"
  case "$1" in --index|--worktree|--head) mode="$1" ;; *) usage_error "review-tree: unknown argument '$(wiki_safe "$1")' (--index, --worktree or --head); no hash was printed" ;; esac
  export LC_ALL=C
  _rt_guard
  wiki_rt
  case "$mode" in
    --head) RT_TREE="$(_rt_git "$RT/rt.none" rev-parse -q --verify 'HEAD^{tree}')" && [ -n "$RT_TREE" ] || _rt_stop "HEAD names no commit" ;;
    --index) _rt_index ;;
    --worktree) _rt_index; _rt_worktree ;;
  esac
  _rt_reduce
  [ "$mode" != --worktree ] || _rt_untracked
  printf 'tree:%s\n' "$RT_OUT" || internal_error "cannot print the hash"
  wiki_err "review-tree: hashed $mode of $(wiki_safe "$WIKI_TOP")"
  if [ -z "$RT_WHY" ]; then wiki_err "review-tree: left out $RT_PAGES pages under $(wiki_safe "$RT_WIKI")"
  else wiki_err "review-tree: nothing was left out: the wiki directory $(wiki_safe "$WIKI_REL") (WIKI_PATH) $RT_WHY, so its commits here make a review stale"; fi
  [ "$RT_NEW" -eq 0 ] || wiki_err "review-tree: in this hash but not in 'git diff', $RT_NEW untracked: $RT_NAMES"
  return 0
}
