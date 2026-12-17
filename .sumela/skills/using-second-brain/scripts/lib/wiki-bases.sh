# shellcheck shell=bash
# -----------------------------------------------------------------------------
# lib/wiki-bases.sh - sumela-wiki.sh bases (R1-17): this clone's integration bases, and the shared
# ref helpers every module reads refs through. Sourced by the dispatcher for `bases`, and by any
# module that needs the helpers (below). Twin: lib/wiki-bases.ps1 (--show, --detect and every
# helper in full, byte for byte; --write runs this file through Git Bash).
#
# A base is a branch, local or remote-tracking, that work is merged into. The bases are an
# ordered list in this clone's own git config: sumela.baseRefs (git config --local, one value,
# the names separated by spaces), proposed by --detect and confirmed by the user once [RD2].
# Without one, the fallback chain gives a single base: the first of origin/HEAD, origin/main,
# origin/master and the local default branch that exists. The local default branch is the local
# branch named by init.defaultBranch when it is set and exists, else main, else master.
# "Unmerged" means merged into none of the bases.
#
#   bases --show
#       Four lines on stdout; changes nothing:
#         configured: <sumela.baseRefs as stored> | none (sumela.baseRefs is not set; ...)
#         fallback: origin/HEAD (= <its target>), origin/main, origin/master, <the local default
#                   branch> (the local default branch); a ref that does not exist says (missing)
#         bases: <the bases in use, in order> (sumela.baseRefs | the fallback chain[; skipped: <names>])
#                | none (...)
#         HEAD: <branch | detached> -> <the base chosen for HEAD | none> (<why>)
#       The base chosen for HEAD: on a detached HEAD or a base checkout, the first base; with one
#       base, that one; else the base with the fewest commits in <base>..HEAD, ties going to the
#       configured order (the line lists each count). A base checkout is a branch that is itself
#       a base, whose upstream is a base, or whose name is a base's on a remote
#       (refs/remotes/<remote>/<branch>). The counts come from one for-each-ref
#       %(ahead-behind:HEAD) call (git 2.41 or later), else one rev-list --count per base.
#   bases --detect
#       Read-only. One line on stdout: the remote-tracking refs that are the first-parent target
#       of 10 or more merges in the last 90 days, at most 10, the one containing the others first
#       [RU-M3]. Each is printed as <remote>/<branch>, or in full (refs/remotes/...) when a local
#       branch has that name. When none qualifies, stdout stays empty and stderr says so (exit 0).
#       How it counts, from one pre-filtered for-each-ref call and one rev-list walk [RU-I12]:
#         - candidates: refs/remotes/* but symbolic refs, committed within 90 days (one
#           for-each-ref --sort=-committerdate, its output cut by date);
#         - one rev-list --parents --max-age walk from their tips gives every commit of the
#           window; a candidate's line is its first-parent chain within the window;
#         - greedy: the candidate whose line holds the most merges no chosen line holds is chosen
#           (ties: fewer commits above its newest merge, then the name), while it holds 10 or
#           more, up to 10. A merge counts for one line only: a branch cut from a base (with or
#           without merges of the base into it) inherits that base's merges, and they count for
#           the base. A line cut from another and busier since (a long release branch) takes the
#           shared history first; the older line is then proposed only with 10 merges of its own
#           since the cut. The user confirms the list, and --write takes any order.
#         - order: by containment. First the ref whose history holds the most of the other
#           proposed tips, then the most of the merges counted for the others, then the order
#           chosen.
#       A refs/heads/* branch is never proposed (local branches are not shared).
#   bases --write "<ref> <ref>..."
#       Validates every name, then records them, in that order, with git config --local
#       --replace-all sumela.baseRefs, reads the value back and prints
#       "sumela.baseRefs: <the names>". The names may also come as several arguments. Each must
#       name an existing branch: <name> as refs/heads/<name>, refs/remotes/<name> or
#       refs/remotes/<name>/HEAD (in that order), or a full refs/heads/... or refs/remotes/...
#       name. At most 10. The caller obtains the user's consent first.
#   A shallow clone (git rev-parse --is-shallow-repository) adds a notice to --show and --detect:
#   the counts stop at the shallow boundary.
#
# Exit: 0 ok; 1 internal error (a git call failed; --write: the value did not read back),
# 2 usage (no or unknown argument; --write: no name, a malformed or repeated name, more than 10),
# 3 refused, nothing changed (not a git work tree; --write: a name that is no branch here, or two
# names for one branch).
#
# Shared ref helpers (R1-18 and R1-19 read refs through these, never their own copy) [wave-1 note]
# --------------------------------------------------------------------------------------------
# Load:  . "$WIKI_TOOL_DIR/lib/wiki-bases.sh" || internal_error "lib/wiki-bases.sh cannot be read"
#        at the top of the module file (the dispatcher sources a module after wiki-common.sh). Loading
#        defines functions and, the first time only, the globals below; it runs nothing. Sourcing it
#        again keeps what was loaded. Call each *_load / *_find function once in the main shell
#        before using its globals: a value set inside $(...) is lost, and a helper called in
#        $(...) without them loads again there (correct, slower, its notices printed again).
#        Every git call goes through wiki_git; no shell path is compared with a git-printed one.
#        Each returns 1 after saying why (wiki_err) when git fails; none exits.
#
#   wiki_bases_load        sets, once per run:
#       BASE_REFS          the bases in order, full refnames (refs/remotes/origin/main), symbolic
#                          refs resolved, each once, space-separated; "" when there is none
#       BASE_NAMES         the same bases as configured or as the chain names them (origin/HEAD),
#                          for messages
#       FIRST_BASE         the first of BASE_REFS ("" when none)
#       BASE_SOURCE        configured | fallback | none
#     sumela.baseRefs (local scope only) is read; a name that is malformed or names no branch here
#     (deleted, pruned, or not fetched yet) is skipped with a notice (wiki_notice base-missing,
#     base-malformed), so a reader never fails on a pruned branch; past 10 bases, the rest are
#     skipped with a notice. When none remains, the fallback chain applies. Two git calls.
#   wiki_head_base_find    sets HEAD_REF (refs/heads/<branch>, "" when detached), HEAD_ON_BASE
#                          (true on a base checkout), HEAD_BASE (a full refname, "" when there is
#                          no base), HEAD_BASE_NAME, HEAD_BASE_HOW (detached | base-checkout |
#                          only | nearest | uncounted | none) and HEAD_BASE_COUNTS ("<name> <n>,
#                          ..." for nearest and uncounted). Two git calls with git 2.41 or later;
#                          before it, a failed probe, one for-each-ref and a rev-list --count per
#                          base (with one base, or on a base checkout, no count is needed).
#   wiki_head_base         prints HEAD_BASE (a full refname) and a newline; 1 when there is none
#   wiki_candidate_refs_load
#                          sets WIKI_CANDIDATES: the bases (BASE_REFS order), then the refs under
#                          refs/heads and refs/remotes merged into no base and committed within
#                          30 days, newest first, at most 40, symbolic refs left out, each ref once
#                          (keeping the first): one for-each-ref with one --no-merged per base
#                          [RU-I12]. Newline-separated full refnames.
#   wiki_candidate_refs    prints WIKI_CANDIDATES, one per line
#   wiki_copy_sources <wiki-relative path>
#                          one line per visible copy of that wiki file, in this order:
#                            worktree<TAB><absolute path>   each worktree (git worktree list order)
#                                                           holding it as a regular file, read at
#                                                           <worktree>/<WIKI_TOP_REL>/<path>
#                            ref<TAB><full refname>         each candidate ref whose tree holds it
#                                                           as a blob, in WIKI_CANDIDATES order
#                          A wiki outside the install's work tree (WIKI_TOP_REL empty) has one
#                          copy at most: worktree<TAB>$WIKI_DIR/<path>. The path is relative to
#                          the wiki directory, with no leading /, no .. part and no control
#                          character (else 1).
#   wiki_all_copies <wiki-relative path>
#                          the text of every copy wiki_copy_sources lists, in the same order: only
#                          file text (no git header, no "missing" line), each copy's lines with a
#                          trailing CR dropped and its leading UTF-8 BOM dropped (strip_cr's rule),
#                          each copy ending in LF. A NUL byte in a blob reads as \001.
# -----------------------------------------------------------------------------

if [ -z "${WIKI_BASES_LIB:-}" ]; then
  WIKI_BASES_LIB=1
  WIKI_NL='
'
  WIKI_BASES_LOADED=false BASE_REFS="" BASE_NAMES="" FIRST_BASE="" BASE_SOURCE=""
  WIKI_BASES_CONFIGURED="" WIKI_BASES_HAVE_CONFIG=false WIKI_BASES_FALLBACK="" WIKI_BASES_SKIPPED=""
  WIKI_HEAD_DONE=false HEAD_REF="" HEAD_ON_BASE=false HEAD_BASE="" HEAD_BASE_NAME="" HEAD_BASE_HOW="" HEAD_BASE_COUNTS=""
  WIKI_CANDIDATES_DONE=false WIKI_CANDIDATES=""
  _WB_REFS="" _WB_SYM="" _WB_HIT="" _WB_DEF=""
fi

# --- Names and refs ------------------------------------------------------------------------------

# _wiki_bases_name_ok <name>: 0 when <name> can name a branch: no whitespace or control character,
# none of ~ ^ : ? * [ \, no "..", "@{" or "//", not starting with - or /, not ending in / . or .lock
_wiki_bases_name_ok() {
  case "$1" in
    ''|-*|/*|*/|*.|*.lock|*..*|*@\{*|*//*|@) return 1 ;;
  esac
  case "$1" in
    *[[:cntrl:]]*|*[' ~^:?*[\']*) return 1 ;;
  esac
  return 0
}

# _wiki_bases_refs <name>...: ONE for-each-ref for every ref each <name> may mean, and for the
# fallback chain. Sets _WB_REFS to "\n<ref>\t<symbolic ref target>\n..." (exact lines: a pattern
# also lists the refs below it, which a lookup never matches). Every <name> must pass
# _wiki_bases_name_ok: none holds a space or a glob character.
_wiki_bases_refs() {
  local n pats="" out
  for n in "$@"; do
    case "$n" in
      refs/heads/*|refs/remotes/*) pats="$pats $n" ;;
      refs/*) ;;
      heads/*|remotes/*) pats="$pats refs/$n refs/heads/$n refs/remotes/$n refs/remotes/$n/HEAD" ;;
      *) pats="$pats refs/heads/$n refs/remotes/$n refs/remotes/$n/HEAD" ;;
    esac
  done
  [ -n "$_WB_DEF" ] && pats="$pats refs/heads/$_WB_DEF"
  # shellcheck disable=SC2086
  out="$(wiki_git for-each-ref --format='%(refname)%09%(symref)' $pats \
    refs/remotes/origin/HEAD refs/remotes/origin/main refs/remotes/origin/master refs/heads/main refs/heads/master)" ||
    { wiki_err "git for-each-ref failed (listing the bases)"; return 1; }
  _WB_REFS="$WIKI_NL$out$WIKI_NL"
}

# _wiki_bases_has <ref>: 0 when <ref> exists (in _WB_REFS); sets _WB_SYM to its target, "" when it
# is not a symbolic ref
_wiki_bases_has() {
  case "$_WB_REFS" in *"$WIKI_NL$1$WIKI_TAB"*) ;; *) return 1 ;; esac
  _WB_SYM="${_WB_REFS#*"$WIKI_NL$1$WIKI_TAB"}"; _WB_SYM="${_WB_SYM%%"$WIKI_NL"*}"
  return 0
}

# _wiki_bases_lookup <name>: 0 when <name> names a branch; sets _WB_HIT to its full refname, a
# symbolic ref resolved. Tried in git's order: refs/<name> (heads/... or remotes/...),
# refs/heads/<name>, refs/remotes/<name>, refs/remotes/<name>/HEAD; a full name as it is.
_wiki_bases_lookup() {
  local c
  case "$1" in
    refs/heads/*|refs/remotes/*) set -- "$1" ;;
    refs/*) return 1 ;;
    heads/*|remotes/*) set -- "refs/$1" "refs/heads/$1" "refs/remotes/$1" "refs/remotes/$1/HEAD" ;;
    *) set -- "refs/heads/$1" "refs/remotes/$1" "refs/remotes/$1/HEAD" ;;
  esac
  for c in "$@"; do
    if _wiki_bases_has "$c"; then _WB_HIT="${_WB_SYM:-$c}"; return 0; fi
  done
  return 1
}

# _wiki_bases_short <full refname>: <remote>/<branch> or <branch>, as messages name a ref
_wiki_bases_short() {
  case "$1" in
    refs/remotes/*) printf '%s' "${1#refs/remotes/}" ;;
    refs/heads/*) printf '%s' "${1#refs/heads/}" ;;
    *) printf '%s' "$1" ;;
  esac
}

# --- wiki_bases_load ------------------------------------------------------------------------------

wiki_bases_load() {
  local out rc line scope key val def="" n names="" count=0 seen=" " c found="" fb=""
  [ "$WIKI_BASES_LOADED" = true ] && return 0
  wiki_work_tree || { wiki_err "bases: $(wiki_safe "$WIKI_ROOT") is not in a git work tree"; return 1; }
  # sumela.baseRefs from the local scope only (what --write writes); init.defaultBranch from any.
  out="$(wiki_git config --show-scope --get-regexp '^(sumela\.baserefs|init\.defaultbranch)$')"; rc=$?
  [ "$rc" -le 1 ] || { wiki_err "git config failed (exit $rc) reading sumela.baseRefs"; return 1; }
  WIKI_BASES_CONFIGURED="" WIKI_BASES_HAVE_CONFIG=false
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    scope="${line%%"$WIKI_TAB"*}"; line="${line#*"$WIKI_TAB"}"
    key="${line%% *}"; case "$line" in *" "*) val="${line#* }" ;; *) val="" ;; esac
    case "$key" in
      sumela.baserefs) if [ "$scope" = local ]; then WIKI_BASES_CONFIGURED="$val"; WIKI_BASES_HAVE_CONFIG=true; fi ;;
      init.defaultbranch) def="$val" ;;
    esac
  done <<EOF
$out
EOF
  _WB_DEF=""
  if [ -n "$def" ] && _wiki_bases_name_ok "$def"; then
    case "$def" in refs/*) ;; *) _WB_DEF="$def" ;; esac
  fi
  # The configured names, split at whitespace, never globbed.
  set -f
  # shellcheck disable=SC2086
  set -- $WIKI_BASES_CONFIGURED
  set +f
  for n in "$@"; do
    if _wiki_bases_name_ok "$n"; then names="$names $n"
    else wiki_notice base-malformed "sumela.baseRefs holds '$(wiki_safe "$n")', which cannot name a branch; it is skipped. bases --detect proposes a list; bases --write records one"
    fi
  done
  # shellcheck disable=SC2086
  _wiki_bases_refs $names || return 1
  BASE_REFS="" BASE_NAMES="" FIRST_BASE="" BASE_SOURCE=none WIKI_BASES_SKIPPED=""
  for n in $names; do
    if ! _wiki_bases_lookup "$n"; then
      WIKI_BASES_SKIPPED="$WIKI_BASES_SKIPPED $n"
      wiki_notice base-missing "sumela.baseRefs names $(wiki_safe "$n"), which is not a branch here (deleted, pruned, or not fetched yet); it is skipped. bases --detect proposes a new list; bases --write records it"
      continue
    fi
    case "$seen" in *" $_WB_HIT "*) continue ;; esac            # two names, one branch: the first stands
    if [ "$count" -ge 10 ]; then
      WIKI_BASES_SKIPPED="$WIKI_BASES_SKIPPED $n"
      wiki_notice base-too-many "sumela.baseRefs names more than 10 bases; the first 10 are used and $(wiki_safe "$n") is skipped"
      continue
    fi
    seen="$seen$_WB_HIT " count=$((count + 1))
    BASE_REFS="$BASE_REFS $_WB_HIT" BASE_NAMES="$BASE_NAMES $n"
  done
  WIKI_BASES_SKIPPED="${WIKI_BASES_SKIPPED# }"
  # The fallback chain: shown whole by --show, its first existing ref used when nothing
  # configured stands.
  WIKI_BASES_FALLBACK=""
  if _wiki_bases_has refs/remotes/origin/HEAD; then
    if [ -n "$_WB_SYM" ]; then WIKI_BASES_FALLBACK="origin/HEAD (= $(_wiki_bases_short "$_WB_SYM"))"; else WIKI_BASES_FALLBACK="origin/HEAD"; fi
    fb="${_WB_SYM:-refs/remotes/origin/HEAD} origin/HEAD"
  else WIKI_BASES_FALLBACK="origin/HEAD (missing)"
  fi
  for c in main master; do
    if _wiki_bases_has "refs/remotes/origin/$c"; then
      WIKI_BASES_FALLBACK="$WIKI_BASES_FALLBACK, origin/$c"
      [ -n "$fb" ] || fb="${_WB_SYM:-refs/remotes/origin/$c} origin/$c"
    else WIKI_BASES_FALLBACK="$WIKI_BASES_FALLBACK, origin/$c (missing)"
    fi
  done
  found=""
  for c in $_WB_DEF main master; do
    if _wiki_bases_has "refs/heads/$c"; then found="$c"; break; fi
  done
  if [ -n "$found" ]; then
    WIKI_BASES_FALLBACK="$WIKI_BASES_FALLBACK, $found (the local default branch)"
    [ -n "$fb" ] || fb="refs/heads/$found $found"
  else WIKI_BASES_FALLBACK="$WIKI_BASES_FALLBACK, the local default branch (missing)"
  fi
  if [ -n "$BASE_REFS" ]; then
    BASE_SOURCE=configured
  elif [ -n "$fb" ]; then
    BASE_SOURCE=fallback BASE_REFS=" ${fb%% *}" BASE_NAMES=" ${fb#* }"
  fi
  BASE_REFS="${BASE_REFS# }" BASE_NAMES="${BASE_NAMES# }"
  FIRST_BASE="${BASE_REFS%% *}"
  WIKI_BASES_LOADED=true
  return 0
}

# _wiki_bases_name_of <full refname>: the name BASE_NAMES gives that base
_wiki_bases_name_of() {
  local r n names="$BASE_NAMES"
  for r in $BASE_REFS; do
    n="${names%% *}"; names="${names#* }"
    [ "$r" = "$1" ] && { printf '%s' "$n"; return 0; }
  done
  _wiki_bases_short "$1"
}

# --- The base chosen for HEAD ------------------------------------------------------------------------

WIKI_AB="${WIKI_AB:-}"     # %(ahead-behind:...) works here: yes | no | "" (not probed yet)

wiki_head_base_find() {
  local out line r up ab n b nb=0 best="" bestn="" counts="" branch
  [ "$WIKI_HEAD_DONE" = true ] && return 0
  wiki_bases_load || return 1
  HEAD_REF="" HEAD_ON_BASE=false HEAD_BASE="" HEAD_BASE_NAME="" HEAD_BASE_HOW=none HEAD_BASE_COUNTS=""
  HEAD_REF="$(wiki_git symbolic-ref -q HEAD)" || HEAD_REF=""     # exit 1: detached
  case "$HEAD_REF" in refs/heads/?*) ;; *) HEAD_REF="" ;; esac
  if [ -z "$FIRST_BASE" ]; then WIKI_HEAD_DONE=true; return 0; fi
  for b in $BASE_REFS; do nb=$((nb + 1)); done
  if [ -z "$HEAD_REF" ]; then
    HEAD_BASE="$FIRST_BASE" HEAD_BASE_HOW=detached
  else
    branch="${HEAD_REF#refs/heads/}"
    for b in $BASE_REFS; do
      case "$b" in
        "$HEAD_REF") HEAD_ON_BASE=true ;;
        refs/remotes/*/"$branch") r="${b#refs/remotes/}"; r="${r%/"$branch"}"
                                  case "$r" in */*|'') ;; *) HEAD_ON_BASE=true ;; esac ;;
      esac
    done
    # One for-each-ref: the branch's upstream and, with more than one base, each base's
    # ahead-behind against HEAD (behind = the commits in <base>..HEAD).
    out="" ab=no
    if [ "$HEAD_ON_BASE" = false ] && [ "$nb" -gt 1 ] && [ "$WIKI_AB" != no ]; then
      # shellcheck disable=SC2086
      if out="$(wiki_git for-each-ref --format='%(refname)%09%(upstream)%09%(ahead-behind:HEAD)' $BASE_REFS "$HEAD_REF" 2>/dev/null)"; then
        WIKI_AB=yes ab=yes
      else
        WIKI_AB=no out=""          # git before 2.41 (or an unborn HEAD): rev-list --count below
      fi
    fi
    if [ "$ab" = no ] && [ "$HEAD_ON_BASE" = false ]; then
      out="$(wiki_git for-each-ref --format='%(refname)%09%(upstream)' "$HEAD_REF")" ||
        { wiki_err "git for-each-ref failed (reading the upstream of $(wiki_safe "$branch"))"; return 1; }
    fi
    while IFS= read -r line; do
      [ "${line%%"$WIKI_TAB"*}" = "$HEAD_REF" ] || continue
      up="${line#*"$WIKI_TAB"}"; up="${up%%"$WIKI_TAB"*}"
      [ -n "$up" ] && case " $BASE_REFS " in *" $up "*) HEAD_ON_BASE=true ;; esac
    done <<EOF
$out
EOF
    if [ "$HEAD_ON_BASE" = true ]; then
      HEAD_BASE="$FIRST_BASE" HEAD_BASE_HOW=base-checkout
    elif [ "$nb" -eq 1 ]; then
      HEAD_BASE="$FIRST_BASE" HEAD_BASE_HOW=only
    else
      for b in $BASE_REFS; do
        n=""
        if [ "$ab" = yes ]; then
          while IFS= read -r line; do
            [ "${line%%"$WIKI_TAB"*}" = "$b" ] || continue
            n="${line##*"$WIKI_TAB"}"; n="${n#* }"
          done <<EOF
$out
EOF
        else
          n="$(wiki_git rev-list --count "$b..HEAD")" || n=""
        fi
        case "$n" in ''|*[!0-9]*) n="?" ;; esac
        counts="$counts, $(_wiki_bases_name_of "$b") $n"
        [ "$n" = "?" ] && continue
        if [ -z "$best" ] || [ "$n" -lt "$bestn" ]; then best="$b" bestn="$n"; fi
      done
      HEAD_BASE_COUNTS="${counts#, }"
      if [ -n "$best" ]; then HEAD_BASE="$best" HEAD_BASE_HOW=nearest
      else HEAD_BASE="$FIRST_BASE" HEAD_BASE_HOW=uncounted
      fi
    fi
  fi
  HEAD_BASE_NAME="$(_wiki_bases_name_of "$HEAD_BASE")"
  WIKI_HEAD_DONE=true
  return 0
}

wiki_head_base() {
  wiki_head_base_find || return 1
  [ -n "$HEAD_BASE" ] || return 1
  printf '%s\n' "$HEAD_BASE"
}

# --- Candidate refs and the copies of a wiki file ------------------------------------------------------

wiki_candidate_refs_load() {
  local nm="" b cut out
  [ "$WIKI_CANDIDATES_DONE" = true ] && return 0
  wiki_bases_load || return 1
  for b in $BASE_REFS; do nm="$nm --no-merged=$b"; done
  cut=$(( $(date +%s) - 30 * 86400 ))
  # shellcheck disable=SC2086
  out="$(wiki_git for-each-ref --sort=-committerdate --format='%(refname)%09%(committerdate:unix)%09%(symref)' $nm refs/heads refs/remotes)" ||
    { wiki_err "git for-each-ref failed (listing the refs merged into no base)"; return 1; }
  WIKI_CANDIDATES="$(WIKI_CB="$BASE_REFS" LC_ALL=C awk -F '\t' -v cut="$cut" '
    BEGIN { n = split(ENVIRON["WIKI_CB"], b, " "); for (i = 1; i <= n; i++) if (!(b[i] in seen)) { seen[b[i]] = 1; print b[i] } }
    $1 == "" || $3 != "" || ($1 in seen) { next }
    $2 + 0 < cut { exit }                        # newest first: every later ref is older
    { seen[$1] = 1; print $1; if (++k == 40) exit }' <<EOF
$out
EOF
)" || { wiki_err "listing the candidate refs failed"; return 1; }
  WIKI_CANDIDATES_DONE=true
}

wiki_candidate_refs() {
  wiki_candidate_refs_load || return 1
  [ -z "$WIKI_CANDIDATES" ] || printf '%s\n' "$WIKI_CANDIDATES"
}

# _wiki_copy_path_ok <path>: a path relative to the wiki directory (no leading /, no drive, no ..
# part, no control character)
_wiki_copy_path_ok() {
  case "$1" in
    ''|/*|[A-Za-z]:*|..|../*|*/..|*/../*|*[[:cntrl:]]*) wiki_err "'$(wiki_safe "$1")' is not a path relative to the wiki directory"; return 1 ;;
  esac
  return 0
}

# _wiki_worktree_copies <path>: "worktree<TAB><file>" for each worktree holding <path> as a
# regular file (git's worktree list order)
_wiki_worktree_copies() {
  local out wt
  out="$(wiki_git worktree list --porcelain)" || { wiki_err "git worktree list failed"; return 1; }
  while IFS= read -r wt; do
    case "$wt" in "worktree "?*) wt="${wt#worktree }" ;; *) continue ;; esac
    wiki_regular_file "$wt/$WIKI_TOP_REL/$1" && printf 'worktree\t%s\n' "$wt/$WIKI_TOP_REL/$1"
  done <<EOF
$out
EOF
  return 0
}

wiki_copy_sources() {
  local rel="$1" types
  _wiki_copy_path_ok "$rel" || return 1
  wiki_candidate_refs_load || return 1
  if [ -z "$WIKI_TOP_REL" ]; then
    wiki_regular_file "$WIKI_DIR/$rel" && printf 'worktree\t%s\n' "$WIKI_DIR/$rel"
    return 0
  fi
  _wiki_worktree_copies "$rel" || return 1
  [ -n "$WIKI_CANDIDATES" ] || return 0
  # One --batch-check: one line per input, in order; a blob prints "blob".
  types="$(printf '%s\n' "$WIKI_CANDIDATES" | WIKI_CP="$WIKI_TOP_REL/$rel" LC_ALL=C awk '{ print $0 ":" ENVIRON["WIKI_CP"] }' |
    wiki_git cat-file --batch-check='%(objecttype)')" || { wiki_err "git cat-file --batch-check failed"; return 1; }
  printf '%s\n' "$WIKI_CANDIDATES" | WIKI_T="$types" LC_ALL=C awk '
    BEGIN { n = split(ENVIRON["WIKI_T"], t, "\n") }
    t[NR] == "blob" { print "ref\t" $0 }'
}

wiki_all_copies() {
  local rel="$1" src kind file
  _wiki_copy_path_ok "$rel" || return 1
  wiki_candidate_refs_load || return 1
  if [ -z "$WIKI_TOP_REL" ]; then
    wiki_regular_file "$WIKI_DIR/$rel" && strip_cr "$WIKI_DIR/$rel"
    return 0
  fi
  src="$(_wiki_worktree_copies "$rel")" || return 1
  if [ -n "$src" ]; then
    while IFS="$WIKI_TAB" read -r kind file; do strip_cr "$file"; done <<EOF
$src
EOF
  fi
  [ -n "$WIKI_CANDIDATES" ] || return 0
  # One --batch: a "<type> <size>" header, then <size> bytes and a newline, per found object; a
  # "<ref>:<path> missing" line (it holds a colon, no header does) for the others. Only blobs'
  # text is printed, with strip_cr's rules per copy; a NUL reads as \001 so that awk counts every
  # byte of a binary object it skips.
  printf '%s\n' "$WIKI_CANDIDATES" | WIKI_CP="$WIKI_TOP_REL/$rel" LC_ALL=C awk '{ print $0 ":" ENVIRON["WIKI_CP"] }' |
    wiki_git cat-file --batch='%(objecttype) %(objectsize)' | LC_ALL=C tr '\000' '\001' | LC_ALL=C awk '
    function emit(s) {
      if (!blob) return
      if (first) { first = 0; if (sub(/^\357\273\277/, "", s) && s ~ /^\r?$/) return }
      sub(/\r$/, "", s); print s
    }
    BEGIN { need = -1 }
    need < 0 {
      if ($0 ~ /^[a-z]+ [0-9]+$/) { blob = ($1 == "blob"); need = $2 + 1; first = 1 }
      next
    }
    {
      need -= length($0) + 1
      if (need > 0) emit($0)
      else { if ($0 != "") emit($0); need = -1 }
    }'
}

# --- The subcommand -------------------------------------------------------------------------------------

_wiki_bases_usage="bases takes --show, --detect or --write \"<ref> <ref>...\""

_wiki_bases_need_git() {
  if ! wiki_work_tree; then
    _wiki_plain_git -C "$WIKI_ROOT" rev-parse --show-toplevel > /dev/null     # git's own reason, on stderr
    refuse "bases: $(wiki_safe "$WIKI_ROOT") is not in a git work tree"
  fi
}

_wiki_bases_shallow_note() {
  local s
  s="$(wiki_git rev-parse --is-shallow-repository)" || return 0
  [ "$s" = true ] || return 0
  wiki_notice bases-shallow "this clone is shallow: its history stops at the shallow boundary, so the commits counted for HEAD's base and the merges bases --detect counts may be incomplete (git fetch --unshallow fetches the rest)"
}

_wiki_bases_show() {
  local why br
  _wiki_bases_shallow_note
  wiki_bases_load || internal_error "cannot read the bases (git's message is above)"
  wiki_head_base_find || internal_error "cannot choose the base for HEAD (git's message is above)"
  if [ "$WIKI_BASES_HAVE_CONFIG" = false ]; then
    echo "configured: none (sumela.baseRefs is not set; bases --detect proposes a list)"
  elif [ -z "${WIKI_BASES_CONFIGURED//[[:space:]]/}" ]; then
    echo "configured: none (sumela.baseRefs is empty)"
  else
    printf 'configured: %s\n' "$(wiki_safe "$WIKI_BASES_CONFIGURED")"
  fi
  printf 'fallback: %s\n' "$(wiki_safe "$WIKI_BASES_FALLBACK")"
  case "$BASE_SOURCE" in
    configured) why="sumela.baseRefs" ;;
    fallback) why="the fallback chain" ;;
    *) why="" ;;
  esac
  [ -n "$WIKI_BASES_SKIPPED" ] && why="$why; skipped: $WIKI_BASES_SKIPPED"
  if [ "$BASE_SOURCE" = none ]; then
    printf 'bases: none (no configured base and no fallback ref%s)\n' "$( [ -n "$WIKI_BASES_SKIPPED" ] && printf '; skipped: %s' "$(wiki_safe "$WIKI_BASES_SKIPPED")")"
  else
    printf 'bases: %s (%s)\n' "$(wiki_safe "$BASE_NAMES")" "$(wiki_safe "$why")"
  fi
  if [ -n "$HEAD_REF" ]; then br="${HEAD_REF#refs/heads/}"; else br=detached; fi
  case "$HEAD_BASE_HOW" in
    none) why="no base" ;;
    detached) why="a detached HEAD: the first base" ;;
    base-checkout) why="a base checkout: the first base" ;;
    only) why="the only base" ;;
    nearest) why="the nearest base; commits in <base>..HEAD: $HEAD_BASE_COUNTS" ;;
    uncounted) why="the first base: commits in <base>..HEAD could not be counted ($HEAD_BASE_COUNTS)" ;;
  esac
  printf 'HEAD: %s -> %s (%s)\n' "$(wiki_safe "$br")" "$(wiki_safe "${HEAD_BASE_NAME:-none}")" "$(wiki_safe "$why")"
}

_wiki_bases_detect() {
  local cut line dir
  _wiki_bases_shallow_note
  wiki_rt
  cut=$(( $(date +%s) - 90 * 86400 ))
  # The one pre-filtered for-each-ref [RU-I12]: newest first; local heads only for the names.
  wiki_git for-each-ref --sort=-committerdate --format='%(refname)%09%(objectname)%09%(committerdate:unix)%09%(symref)' \
    refs/heads refs/remotes > "$RT/bases.refs" || internal_error "git for-each-ref failed (listing the remote refs)"
  # Its date cut, then one walk over the window from every candidate tip.
  LC_ALL=C awk -F '\t' -v cut="$cut" 'index($1, "refs/remotes/") == 1 && $4 == "" && $3 + 0 >= cut { print $2 }' \
    < "$RT/bases.refs" | LC_ALL=C sort -u > "$RT/bases.tips" || internal_error "reading the remote refs failed"
  : > "$RT/bases.graph"
  if [ -s "$RT/bases.tips" ]; then
    wiki_git rev-list --parents --timestamp --max-age="$cut" --stdin < "$RT/bases.tips" > "$RT/bases.graph" ||
      internal_error "git rev-list failed (walking the last 90 days)"
  fi
  case "$RT" in /*) dir="$RT" ;; *) dir="./$RT" ;; esac      # never an awk assignment operand
  line="$(LC_ALL=C awk -v cut="$cut" '
    FILENAME == ARGV[1] {
      split($0, f, "\t")
      if (index(f[1], "refs/heads/") == 1) { head[substr(f[1], 12)] = 1; next }
      if (index(f[1], "refs/remotes/") != 1 || f[4] != "" || f[3] + 0 < cut) next
      nc++; cref[nc] = f[1]; ctip[nc] = f[2]; next
    }
    {
      n = split($0, f, " "); c = f[2]; inw[c] = 1; np[c] = n - 2
      if (n >= 3) fp[c] = f[3]
      for (i = 3; i <= n; i++) par[c, i - 2] = f[i]
    }
    # seg(t): sets own[] (merges) and ab[] (commits above the first merge) for every untaken commit
    # on the first-parent line from t, memoized in done[] for this round
    function seg(t,   c, k, x, o, a) {
      k = 0; c = t
      while (c != "" && (c in inw) && !(c in taken) && !(c in done)) { stk[++k] = c; c = (c in fp) ? fp[c] : "" }
      if (c != "" && (c in done)) { o = own[c]; a = ab[c] } else { o = 0; a = 0 }
      for (; k >= 1; k--) {
        x = stk[k]
        if (np[x] > 1) { o = o + 1; a = 0 } else a = a + 1
        own[x] = o; ab[x] = a; done[x] = 1
      }
    }
    END {
      chosen = 0
      while (chosen < 10) {
        split("", own); split("", ab); split("", done)
        best = 0
        for (k = 1; k <= nc; k++) {
          if (k in picked) continue
          t = ctip[k]
          if (!(t in inw) || (t in taken)) continue
          seg(t); o = own[t]; a = ab[t]
          if (best == 0 || o > bo || (o == bo && (a < ba || (a == ba && cref[k] < cref[best])))) { best = k; bo = o; ba = a }
        }
        if (best == 0 || bo < 10) break
        picked[best] = 1; order[++chosen] = best; cmn[best] = 0
        c = ctip[best]
        while (c != "" && (c in inw) && !(c in taken)) {
          taken[c] = best
          if (np[c] > 1) cm[best, ++cmn[best]] = c
          c = (c in fp) ? fp[c] : ""
        }
      }
      if (chosen == 0) exit
      # Containment: one walk over the window (every parent) from each chosen tip.
      for (i = 1; i <= chosen; i++) {
        a = order[i]
        split("", seen); split("", q); qh = 1; qt = 0
        q[++qt] = ctip[a]; seen[ctip[a]] = 1
        while (qh <= qt) {
          c = q[qh++]
          for (j = 1; j <= np[c]; j++) { p = par[c, j]; if ((p in inw) && !(p in seen)) { seen[p] = 1; q[++qt] = p } }
        }
        k1 = 0; k2 = 0
        for (j = 1; j <= chosen; j++) {
          if (j == i) continue
          b = order[j]
          if (ctip[b] in seen) k1++
          for (m = 1; m <= cmn[b]; m++) if (cm[b, m] in seen) k2++
        }
        key1[i] = k1; key2[i] = k2; pos[i] = i
      }
      for (i = 2; i <= chosen; i++) {            # insertion sort: key1, then key2, descending; stable
        x = pos[i]
        for (j = i - 1; j >= 1; j--) {
          y = pos[j]
          if (key1[x] > key1[y] || (key1[x] == key1[y] && key2[x] > key2[y])) pos[j + 1] = y
          else break
        }
        pos[j + 1] = x
      }
      out = ""
      for (i = 1; i <= chosen; i++) {
        r = cref[order[pos[i]]]; s = substr(r, 14)
        out = out (i > 1 ? " " : "") ((s in head) ? r : s)
      }
      print out
    }' "$dir/bases.refs" "$dir/bases.graph")" || internal_error "counting the merges failed"
  if [ -n "$line" ]; then
    printf '%s\n' "$(wiki_safe "$line")"
  else
    wiki_err "bases --detect: no remote-tracking ref was the first-parent target of 10 or more merges in the last 90 days, so none is proposed; the bases in use stay as bases --show prints them. bases --write \"<ref>\" records one by hand."
  fi
  return 0
}

_wiki_bases_write() {
  local n names="" count=0 seen=" " fulls=" " missing="" same="" joined="" v
  set -f
  # shellcheck disable=SC2048,SC2086
  set -- $*
  set +f
  [ $# -ge 1 ] || usage_error "bases --write needs at least one ref name"
  for n in "$@"; do
    _wiki_bases_name_ok "$n" || usage_error "bases --write: '$(wiki_safe "$n")' cannot name a branch"
    case "$seen" in *" $n "*) usage_error "bases --write: $(wiki_safe "$n") is given twice" ;; esac
    seen="$seen$n " count=$((count + 1))
    case "$n" in refs/heads/*|refs/remotes/*) ;; refs/*) usage_error "bases --write: $(wiki_safe "$n") is not a branch (refs/heads/... or refs/remotes/...)" ;; esac
  done
  [ "$count" -le 10 ] || usage_error "bases --write takes at most 10 refs ($count given)"
  _wiki_bases_need_git
  _WB_DEF=""
  _wiki_bases_refs "$@" || internal_error "cannot list the refs (git's message is above)"
  for n in "$@"; do
    if ! _wiki_bases_lookup "$n"; then missing="$missing $n"; continue; fi
    case "$fulls" in *" $_WB_HIT "*) same="$same $n" ;; esac
    fulls="$fulls$_WB_HIT "
    joined="$joined $n"
  done
  [ -z "$missing" ] || refuse "bases --write: no branch here is named$(wiki_safe "$missing") (local, remote-tracking, or <remote>/HEAD; git fetch first if it is new); nothing was written"
  [ -z "$same" ] || refuse "bases --write:$(wiki_safe "$same") names a branch an earlier name already names; give each base once. Nothing was written"
  joined="${joined# }"
  wiki_git config --local --replace-all sumela.baseRefs "$joined" ||
    internal_error "git config --local sumela.baseRefs failed (git's message is above)"
  v="$(wiki_git config --local --get sumela.baseRefs)" || v=""
  [ "$v" = "$joined" ] || internal_error "sumela.baseRefs reads back as '$(wiki_safe "$v")', not '$(wiki_safe "$joined")'"
  printf 'sumela.baseRefs: %s\n' "$(wiki_safe "$joined")"
}

wiki_bases_main() {
  [ $# -ge 1 ] || usage_error "$_wiki_bases_usage"
  case "$1" in
    --show)
      [ $# -eq 1 ] || usage_error "bases --show takes no argument"
      _wiki_bases_need_git; _wiki_bases_show ;;
    --detect)
      [ $# -eq 1 ] || usage_error "bases --detect takes no argument"
      _wiki_bases_need_git; _wiki_bases_detect ;;
    --write)
      shift
      _wiki_bases_write "$@" ;;
    *) usage_error "bases: unknown argument '$(wiki_safe "$1")' ($_wiki_bases_usage)" ;;
  esac
}
