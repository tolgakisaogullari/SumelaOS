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
#                   branch> (the local default branch); a ref that does not exist says (missing),
#                   an origin/HEAD naming a branch that is gone says how to set it again
#         bases: <the bases in use, in order> (sumela.baseRefs | the fallback chain[; skipped: <names>])
#                | none (...)
#         HEAD: <branch | detached> -> <the base chosen for HEAD | none> (<why>)
#       The base chosen for HEAD [R1-17 review]: on a detached HEAD or a base checkout, the first
#       base; with one base, that one; with HEAD on a branch with no commit yet, the first base;
#       else the base with the fewest commits in <base>..HEAD, a tie going to the fewest in
#       HEAD..<base>, then to the configured order (the line lists both counts per base). A base
#       checkout is HEAD on a branch that is itself a base, or on <branch> where a base is
#       refs/remotes/<remote>/<branch> and <remote> is a configured remote (its name may hold a
#       /). A branch whose upstream is a base is not one: git sets that upstream for every
#       branch started from origin/<base>. The counts come from one for-each-ref
#       %(ahead-behind:HEAD) call (git 2.41 or later), else one rev-list --left-right --count per
#       base.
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
#         - greedy: the candidate whose line holds the most merges no chosen line holds is chosen,
#           while it holds 10 or more, up to 10. Ties: fewer commits above its newest merge, then
#           the ref a refs/remotes/<remote>/HEAD names, then fewer "/" in the name, then the name.
#           A merge counts for one line only: a branch cut from a base inherits that base's
#           merges, and they count for the base. A merge that brings in a line already chosen
#           (main merged into a feature to keep it current) does not count for a line that holds
#           commits of its own; a line of merges only (a release base taking develop) keeps it
#           [R1-17 review]. A line cut from another and busier since (a long release branch) takes
#           the shared history first; the older line is then proposed only with 10 merges of its
#           own since the cut. The user confirms the list, and --write takes any order.
#         - order: by containment. First the ref whose history holds the most of the other
#           proposed tips, then the ref a refs/remotes/<remote>/HEAD names, then the most merges
#           counted for it (the order chosen) [R1-17 review].
#       A refs/heads/* branch is never proposed (local branches are not shared).
#   bases --write "<ref> <ref>..."
#       Validates every name, then records them, in that order, with git config --local
#       --replace-all sumela.baseRefs, reads the value back and prints
#       "sumela.baseRefs: <the names>". The names may also come as several arguments. Each must
#       name an existing branch: <name> as refs/heads/<name>, refs/remotes/<name> or
#       refs/remotes/<name>/HEAD (in that order), or a full refs/heads/... or refs/remotes/...
#       name; a short name that two of those name (a local branch called origin/main beside the
#       remote one) is refused: give the full name. At most 10. The caller obtains the user's
#       consent first.
#   A shallow clone (git rev-parse --is-shallow-repository) adds a notice to --show and --detect:
#   the counts stop at the shallow boundary.
#
# Exit: 0 ok; 1 internal error (a git call failed; --write: the value did not read back),
# 2 usage (no or unknown argument; --write: no name, a malformed or repeated name, more than 10),
# 3 refused, nothing changed (not a git work tree; --write: a name that is no branch here, an
# ambiguous short name, or two names for one branch).
#
# Shared ref helpers (R1-18, R1-19 and R1-20 read refs through these, never their own copy)
# --------------------------------------------------------------------------------------------
# Load:  . "$WIKI_TOOL_DIR/lib/wiki-bases.sh" || internal_error "lib/wiki-bases.sh cannot be read"
#        at the top of the module file (the dispatcher sources a module after wiki-common.sh). Loading
#        defines functions and, the first time only, the globals below; it runs nothing. Sourcing it
#        again keeps what was loaded. Call each *_load / *_find function once in the main shell
#        before using its globals: a value set inside $(...) is lost, and a helper called in
#        $(...) without them loads again there (correct, slower, its notices printed again).
#        Every git call goes through wiki_git; no shell path is compared with a git-printed one.
#        Each helper sets its own IFS and leaves the caller's set -f as it was [R1-17 review].
#        Each returns 1 after saying why (wiki_err) when git fails, and then prints nothing it
#        would otherwise print; none exits.
#
#   wiki_bases_load        sets, once per run:
#       BASE_REFS          the bases in order, full refnames (refs/remotes/origin/main), symbolic
#                          refs resolved, each once, space-separated; "" when there is none
#       BASE_NAMES         the same bases as configured or as the chain names them (origin/HEAD),
#                          for messages
#       FIRST_BASE         the first of BASE_REFS ("" when none)
#       BASE_SOURCE        configured | fallback | none
#       WIKI_REMOTES       the configured remotes' names, one per line, each line ended by LF
#     sumela.baseRefs (local scope only) is read; a name that is malformed or names no branch here
#     (deleted, pruned, or not fetched yet) is skipped with a notice (wiki_notice base-missing,
#     base-malformed), so a reader never fails on a pruned branch; past 10 bases, the rest are
#     skipped with a notice. A short name that names two refs (refs/heads/origin/main beside
#     refs/remotes/origin/main) takes the one git reads, with a notice naming both
#     (base-ambiguous). When none remains, the fallback chain applies. Two git calls (three when
#     origin/HEAD is missing).
#   wiki_head_base_find    sets HEAD_REF (refs/heads/<branch>, "" when detached), HEAD_ON_BASE
#                          (true on a base checkout), HEAD_SELF_BASE (the base this checkout is,
#                          a full refname; "" when it is no base checkout), HEAD_BASE (a full
#                          refname, "" when there is no base), HEAD_BASE_NAME, HEAD_BASE_HOW
#                          (detached | base-checkout | only | unborn | nearest | uncounted |
#                          none) and HEAD_BASE_COUNTS ("<name> <behind>/<ahead>, ..." for nearest
#                          and uncounted: the commits in <base>..HEAD and in HEAD..<base>, "?"
#                          when not counted). HEAD_BASE follows the plan: the first base on a
#                          base checkout. A consumer of a range (<base>..HEAD on the branch this
#                          checkout is) reads HEAD_SELF_BASE when it is set; a reader for the whole
#                          team reads FIRST_BASE or every base. Two git calls with git 2.41 or
#                          later; before it, a failed probe, one rev-parse and a rev-list
#                          --left-right --count per base (with one base, on a base checkout or a
#                          detached HEAD, nothing is counted).
#   wiki_head_base         prints HEAD_BASE (a full refname) and a newline; 1 when there is none
#   wiki_candidate_refs_load
#                          sets WIKI_CANDIDATES: the bases (BASE_REFS order), then the refs under
#                          refs/heads and refs/remotes merged into no base and committed within
#                          30 days, newest first, at most 40, symbolic refs left out, each ref once
#                          (keeping the first): one for-each-ref with one --no-merged per base
#                          [RU-I12]. Newline-separated full refnames.
#   wiki_candidate_refs    prints WIKI_CANDIDATES, one per line
#   wiki_bases_reset       forgets everything the helpers above loaded in this run, so the next
#                          call reads git again: for a caller that creates refs or commits and
#                          then reads them back
#   <wiki-relative path>   for the three helpers below: a path under the wiki directory with no
#                          leading /, no drive, no empty, . or .. part, no trailing /, no control
#                          character and neither " nor \ (else 1, said why)
#   wiki_copy_sources <wiki-relative path>
#                          one line per visible copy of that wiki file, in this order:
#                            worktree<TAB><absolute path>   each worktree (git worktree list order)
#                                                           holding it at
#                                                           <worktree>/<WIKI_TOP_REL>/<path> as a
#                                                           regular file, no part of that path
#                                                           below the worktree a symbolic link
#                            ref<TAB><full refname>         each candidate ref whose tree holds it
#                                                           as a regular file (mode 100644 or
#                                                           100755; a symbolic link is no copy),
#                                                           in WIKI_CANDIDATES order
#                          One git worktree list and one diff-tree --stdin over the candidates'
#                          trees; no blob is read. A wiki outside the install's work tree
#                          (WIKI_TOP_REL empty) has one copy at most: worktree<TAB>$WIKI_DIR/<path>.
#   wiki_copies_framed <wiki-relative path>
#                          every copy wiki_copy_sources lists, in the same order, each as a frame
#                          line then its text lines:
#                            @<TAB>worktree<TAB><absolute path>  or  @<TAB>ref<TAB><full refname>
#                            |<line>                              one per line of that copy
#                          Every text line starts with |, every frame line with @, so no file text
#                          can pass for a frame. A copy's lines: a trailing CR dropped, a leading
#                          UTF-8 BOM dropped (strip_cr's rule), a NUL byte read as \001, a last
#                          line without LF kept. An empty copy is a frame alone. One git cat-file
#                          --batch reads every ref's blob once (a blob that several refs hold, once).
#                          In a partial clone a blob that was never fetched is not fetched (the
#                          tool never touches the network): it is an error (1, with a notice).
#   wiki_all_copies <wiki-relative path>
#                          wiki_copies_framed's text lines, frames dropped and the | removed: every
#                          line of every copy, in the same order, each copy ending in LF.
# -----------------------------------------------------------------------------

if [ -z "${WIKI_BASES_LIB:-}" ]; then
  WIKI_BASES_LIB=1
  WIKI_NL='
'
  WIKI_BASES_LOADED=false BASE_REFS="" BASE_NAMES="" FIRST_BASE="" BASE_SOURCE="" WIKI_REMOTES=""
  WIKI_BASES_CONFIGURED="" WIKI_BASES_HAVE_CONFIG=false WIKI_BASES_FALLBACK="" WIKI_BASES_SKIPPED="" WIKI_BASES_TREES=""
  WIKI_HEAD_DONE=false HEAD_REF="" HEAD_ON_BASE=false HEAD_SELF_BASE="" HEAD_BASE="" HEAD_BASE_NAME="" HEAD_BASE_HOW="" HEAD_BASE_COUNTS=""
  WIKI_CANDIDATES_DONE=false WIKI_CANDIDATES="" _WIKI_CAND_ROWS=""
  WIKI_AB=""
  _WB_REFS="" _WB_SYM="" _WB_TREE="" _WB_HIT="" _WB_HIT_TREE="" _WB_FIRST="" _WB_AMBIG="" _WB_DEF=""
fi

wiki_bases_reset() {  # forget what this run loaded: the next helper call reads git again
  WIKI_BASES_LOADED=false BASE_REFS="" BASE_NAMES="" FIRST_BASE="" BASE_SOURCE="" WIKI_REMOTES=""
  WIKI_BASES_CONFIGURED="" WIKI_BASES_HAVE_CONFIG=false WIKI_BASES_FALLBACK="" WIKI_BASES_SKIPPED="" WIKI_BASES_TREES=""
  WIKI_HEAD_DONE=false HEAD_REF="" HEAD_ON_BASE=false HEAD_SELF_BASE="" HEAD_BASE="" HEAD_BASE_NAME="" HEAD_BASE_HOW="" HEAD_BASE_COUNTS=""
  WIKI_CANDIDATES_DONE=false WIKI_CANDIDATES="" _WIKI_CAND_ROWS=""
  WIKI_AB=""
  return 0
}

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
# fallback chain. Sets _WB_REFS to "\n<ref>\t<symbolic ref target>\t<tree>\n..." (exact lines: a
# pattern also lists the refs below it, which a lookup never matches). Every <name> must pass
# _wiki_bases_name_ok: none holds a space or a glob character.
_wiki_bases_refs() {
  local IFS=$' \t\n'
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
  out="$(wiki_git for-each-ref --format='%(refname)%09%(symref)%09%(tree)' $pats \
    refs/remotes/origin/HEAD refs/remotes/origin/main refs/remotes/origin/master refs/heads/main refs/heads/master)" ||
    { wiki_err "git for-each-ref failed (listing the bases)"; return 1; }
  _WB_REFS="$WIKI_NL$out$WIKI_NL"
}

# _wiki_bases_has <ref>: 0 when <ref> exists (in _WB_REFS); sets _WB_SYM to its target ("" when it
# is not a symbolic ref) and _WB_TREE to its commit's tree
_wiki_bases_has() {
  local rest
  case "$_WB_REFS" in *"$WIKI_NL$1$WIKI_TAB"*) ;; *) return 1 ;; esac
  rest="${_WB_REFS#*"$WIKI_NL$1$WIKI_TAB"}"; rest="${rest%%"$WIKI_NL"*}"
  _WB_SYM="${rest%%"$WIKI_TAB"*}"; _WB_TREE="${rest#*"$WIKI_TAB"}"
  return 0
}

# _wiki_bases_lookup <name>: 0 when <name> names a branch. Sets _WB_HIT to its full refname (a
# symbolic ref resolved), _WB_HIT_TREE, _WB_FIRST to the ref git reads it as, and _WB_AMBIG to a
# second ref the same short name also names ("" when none). Tried in git's order: refs/<name>
# (heads/... or remotes/...), refs/heads/<name>, refs/remotes/<name>, refs/remotes/<name>/HEAD; a
# full name as it is.
_wiki_bases_lookup() {
  local c
  _WB_FIRST="" _WB_AMBIG=""
  case "$1" in
    refs/heads/*|refs/remotes/*) set -- "$1" ;;
    refs/*) return 1 ;;
    heads/*|remotes/*) set -- "refs/$1" "refs/heads/$1" "refs/remotes/$1" "refs/remotes/$1/HEAD" ;;
    *) set -- "refs/heads/$1" "refs/remotes/$1" "refs/remotes/$1/HEAD" ;;
  esac
  for c in "$@"; do
    _wiki_bases_has "$c" || continue
    if [ -z "$_WB_FIRST" ]; then _WB_FIRST="$c" _WB_HIT="${_WB_SYM:-$c}" _WB_HIT_TREE="$_WB_TREE"
    elif [ -z "$_WB_AMBIG" ] && [ "$c" != "$_WB_FIRST" ]; then _WB_AMBIG="$c"
    fi
  done
  [ -n "$_WB_FIRST" ]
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
  local IFS=$' \t\n'
  local out rc line scope key val def="" n names="" count=0 seen=" " c found="" fb="" fbt="" tgt noglob=""
  [ "$WIKI_BASES_LOADED" = true ] && return 0
  wiki_work_tree || { wiki_err "bases: $(wiki_safe "$WIKI_ROOT") is not in a git work tree"; return 1; }
  # sumela.baseRefs from the local scope only (what --write writes); init.defaultBranch and the
  # remotes from any.
  out="$(wiki_git config --show-scope --get-regexp '^(sumela\.baserefs|init\.defaultbranch|remote\..+\.url)$')"; rc=$?
  [ "$rc" -le 1 ] || { wiki_err "git config failed (exit $rc) reading sumela.baseRefs"; return 1; }
  WIKI_BASES_CONFIGURED="" WIKI_BASES_HAVE_CONFIG=false WIKI_REMOTES=""
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    scope="${line%%"$WIKI_TAB"*}"; line="${line#*"$WIKI_TAB"}"
    key="${line%% *}"; case "$line" in *" "*) val="${line#* }" ;; *) val="" ;; esac
    case "$key" in
      sumela.baserefs) if [ "$scope" = local ]; then WIKI_BASES_CONFIGURED="$val"; WIKI_BASES_HAVE_CONFIG=true; fi ;;
      init.defaultbranch) def="$val" ;;
      remote.?*.url)
        c="${key#remote.}"; c="${c%.url}"
        case "$WIKI_NL$WIKI_REMOTES" in *"$WIKI_NL$c$WIKI_NL"*) ;; *) WIKI_REMOTES="$WIKI_REMOTES$c$WIKI_NL" ;; esac ;;
    esac
  done <<EOF
$out
EOF
  _WB_DEF=""
  if [ -n "$def" ] && _wiki_bases_name_ok "$def"; then
    case "$def" in refs/*) ;; *) _WB_DEF="$def" ;; esac
  fi
  # The configured names, split at whitespace, never globbed (the caller's set -f kept).
  case "$-" in *f*) noglob=1 ;; esac
  set -f
  # shellcheck disable=SC2086
  set -- $WIKI_BASES_CONFIGURED
  [ -n "$noglob" ] || set +f
  for n in "$@"; do
    if _wiki_bases_name_ok "$n"; then names="$names $n"
    else wiki_notice base-malformed "sumela.baseRefs holds '$(wiki_safe "$n")', which cannot name a branch; it is skipped. bases --detect proposes a list; bases --write records one"
    fi
  done
  # shellcheck disable=SC2086
  _wiki_bases_refs $names || return 1
  BASE_REFS="" BASE_NAMES="" FIRST_BASE="" BASE_SOURCE=none WIKI_BASES_SKIPPED="" WIKI_BASES_TREES=""
  for n in $names; do
    if ! _wiki_bases_lookup "$n"; then
      WIKI_BASES_SKIPPED="$WIKI_BASES_SKIPPED $n"
      wiki_notice base-missing "sumela.baseRefs names $(wiki_safe "$n"), which is not a branch here (deleted, pruned, or not fetched yet); it is skipped. bases --detect proposes a new list; bases --write records it"
      continue
    fi
    if [ -n "$_WB_AMBIG" ]; then
      wiki_notice base-ambiguous "sumela.baseRefs names $(wiki_safe "$n"), which is both $(wiki_safe "$_WB_FIRST") and $(wiki_safe "$_WB_AMBIG"); $(wiki_safe "$_WB_FIRST") is used, as git reads the name. Record the full name (bases --write $(wiki_safe "$_WB_AMBIG") ...) or delete the other ref"
    fi
    case "$seen" in *" $_WB_HIT "*) continue ;; esac            # two names, one branch: the first stands
    if [ "$count" -ge 10 ]; then
      WIKI_BASES_SKIPPED="$WIKI_BASES_SKIPPED $n"
      wiki_notice base-too-many "sumela.baseRefs names more than 10 bases; the first 10 are used and $(wiki_safe "$n") is skipped"
      continue
    fi
    seen="$seen$_WB_HIT " count=$((count + 1))
    BASE_REFS="$BASE_REFS $_WB_HIT" BASE_NAMES="$BASE_NAMES $n" WIKI_BASES_TREES="$WIKI_BASES_TREES $_WB_HIT_TREE"
  done
  WIKI_BASES_SKIPPED="${WIKI_BASES_SKIPPED# }"
  # The fallback chain: shown whole by --show, its first existing ref used when nothing
  # configured stands.
  WIKI_BASES_FALLBACK=""
  if _wiki_bases_has refs/remotes/origin/HEAD; then
    if [ -n "$_WB_SYM" ]; then WIKI_BASES_FALLBACK="origin/HEAD (= $(_wiki_bases_short "$_WB_SYM"))"; else WIKI_BASES_FALLBACK="origin/HEAD"; fi
    fb="${_WB_SYM:-refs/remotes/origin/HEAD} origin/HEAD" fbt="$_WB_TREE"
  elif tgt="$(wiki_git symbolic-ref -q refs/remotes/origin/HEAD)" && [ -n "$tgt" ]; then
    WIKI_BASES_FALLBACK="origin/HEAD (missing: it names $(_wiki_bases_short "$tgt"), which does not exist; git remote set-head origin -a sets it again)"
  else WIKI_BASES_FALLBACK="origin/HEAD (missing)"
  fi
  for c in main master; do
    if _wiki_bases_has "refs/remotes/origin/$c"; then
      WIKI_BASES_FALLBACK="$WIKI_BASES_FALLBACK, origin/$c"
      [ -n "$fb" ] || { fb="${_WB_SYM:-refs/remotes/origin/$c} origin/$c"; fbt="$_WB_TREE"; }
    else WIKI_BASES_FALLBACK="$WIKI_BASES_FALLBACK, origin/$c (missing)"
    fi
  done
  found=""
  for c in $_WB_DEF main master; do
    if _wiki_bases_has "refs/heads/$c"; then found="$c"; break; fi
  done
  if [ -n "$found" ]; then
    WIKI_BASES_FALLBACK="$WIKI_BASES_FALLBACK, $found (the local default branch)"
    [ -n "$fb" ] || { fb="refs/heads/$found $found"; fbt="$_WB_TREE"; }
  else WIKI_BASES_FALLBACK="$WIKI_BASES_FALLBACK, the local default branch (missing)"
  fi
  if [ -n "$BASE_REFS" ]; then
    BASE_SOURCE=configured
  elif [ -n "$fb" ]; then
    BASE_SOURCE=fallback BASE_REFS=" ${fb%% *}" BASE_NAMES=" ${fb#* }" WIKI_BASES_TREES=" $fbt"
  fi
  BASE_REFS="${BASE_REFS# }" BASE_NAMES="${BASE_NAMES# }" WIKI_BASES_TREES="${WIKI_BASES_TREES# }"
  FIRST_BASE="${BASE_REFS%% *}"
  WIKI_BASES_LOADED=true
  return 0
}

# _wiki_bases_name_of <full refname>: the name BASE_NAMES gives that base
_wiki_bases_name_of() {
  local IFS=$' \t\n'
  local r n names="$BASE_NAMES"
  for r in $BASE_REFS; do
    n="${names%% *}"; names="${names#* }"
    [ "$r" = "$1" ] && { printf '%s' "$n"; return 0; }
  done
  _wiki_bases_short "$1"
}

# --- The base chosen for HEAD ------------------------------------------------------------------------

wiki_head_base_find() {
  local IFS=$' \t\n'
  local out line r n a b nb=0 best="" bestn="" besta="" counts="" branch ab=no unborn=false
  [ "$WIKI_HEAD_DONE" = true ] && return 0
  wiki_bases_load || return 1
  HEAD_REF="" HEAD_ON_BASE=false HEAD_SELF_BASE="" HEAD_BASE="" HEAD_BASE_NAME="" HEAD_BASE_HOW=none HEAD_BASE_COUNTS=""
  HEAD_REF="$(wiki_git symbolic-ref -q HEAD)" || HEAD_REF=""     # exit 1: detached
  case "$HEAD_REF" in refs/heads/?*) ;; *) HEAD_REF="" ;; esac
  if [ -z "$FIRST_BASE" ]; then WIKI_HEAD_DONE=true; return 0; fi
  for b in $BASE_REFS; do nb=$((nb + 1)); done
  # A base checkout: HEAD's branch is a base, or a base is <configured remote>/<that branch>.
  if [ -n "$HEAD_REF" ]; then
    branch="${HEAD_REF#refs/heads/}"
    for b in $BASE_REFS; do
      if [ "$b" = "$HEAD_REF" ]; then HEAD_SELF_BASE="$b"; break; fi
      case "$b" in
        refs/remotes/?*/"$branch")
          r="${b#refs/remotes/}"; r="${r%/"$branch"}"
          case "$WIKI_NL$WIKI_REMOTES" in *"$WIKI_NL$r$WIKI_NL"*) HEAD_SELF_BASE="$b"; break ;; esac ;;
      esac
    done
  fi
  [ -n "$HEAD_SELF_BASE" ] && HEAD_ON_BASE=true
  if [ -z "$HEAD_REF" ]; then
    HEAD_BASE="$FIRST_BASE" HEAD_BASE_HOW=detached
  elif [ "$HEAD_ON_BASE" = true ]; then
    HEAD_BASE="$FIRST_BASE" HEAD_BASE_HOW=base-checkout
  elif [ "$nb" -eq 1 ]; then
    HEAD_BASE="$FIRST_BASE" HEAD_BASE_HOW=only
  else
    # Every base's ahead-behind against HEAD in one for-each-ref (git 2.41+): <ahead> = the
    # commits in HEAD..<base>, <behind> = those in <base>..HEAD.
    out=""
    if [ "$WIKI_AB" != no ]; then
      # shellcheck disable=SC2086
      if out="$(wiki_git for-each-ref --format='%(refname)%09%(ahead-behind:HEAD)' $BASE_REFS 2>/dev/null)"; then
        WIKI_AB=yes ab=yes
      fi
    fi
    if [ "$ab" = no ]; then
      # The probe failed: git before 2.41, or a branch with no commit yet (then nothing is counted).
      if wiki_git rev-parse -q --verify HEAD > /dev/null; then WIKI_AB=no; else unborn=true; fi
    fi
    if [ "$unborn" = true ]; then
      HEAD_BASE="$FIRST_BASE" HEAD_BASE_HOW=unborn
    else
      for b in $BASE_REFS; do
        n="" a=""
        if [ "$ab" = yes ]; then
          while IFS= read -r line; do
            [ "${line%%"$WIKI_TAB"*}" = "$b" ] || continue
            line="${line##*"$WIKI_TAB"}"; a="${line%% *}"; n="${line#* }"
          done <<EOF
$out
EOF
        else
          line="$(wiki_git rev-list --left-right --count "$b...HEAD")" || line=""
          a="${line%%[!0-9]*}"; n="${line##*[!0-9]}"
        fi
        case "$n" in ''|*[!0-9]*) n="?" ;; esac
        case "$a" in ''|*[!0-9]*) a="?" ;; esac
        counts="$counts, $(_wiki_bases_name_of "$b") $n/$a"
        [ "$n" = "?" ] && continue
        [ "$a" = "?" ] && a=999999999
        if [ -z "$best" ] || [ "$n" -lt "$bestn" ] || { [ "$n" -eq "$bestn" ] && [ "$a" -lt "$besta" ]; }; then
          best="$b" bestn="$n" besta="$a"
        fi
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
  local IFS=$' \t\n'
  local nm="" b cut out rows ref tree
  [ "$WIKI_CANDIDATES_DONE" = true ] && return 0
  wiki_bases_load || return 1
  for b in $BASE_REFS; do nm="$nm --no-merged=$b"; done
  cut=$(( $(date +%s) - 30 * 86400 ))
  # shellcheck disable=SC2086
  out="$(wiki_git for-each-ref --sort=-committerdate --format='%(refname)%09%(committerdate:unix)%09%(symref)%09%(tree)' $nm refs/heads refs/remotes)" ||
    { wiki_err "git for-each-ref failed (listing the refs merged into no base)"; return 1; }
  # "<ref>\t<tree>" rows: the bases first, then the refs.
  rows="$(WIKI_CB="$BASE_REFS" WIKI_CT="$WIKI_BASES_TREES" LC_ALL=C awk -F '\t' -v cut="$cut" '
    BEGIN { n = split(ENVIRON["WIKI_CB"], b, " "); split(ENVIRON["WIKI_CT"], t, " ")
            for (i = 1; i <= n; i++) if (!(b[i] in seen)) { seen[b[i]] = 1; print b[i] "\t" t[i] } }
    $1 == "" || $3 != "" || ($1 in seen) { next }
    $2 + 0 < cut { exit }                        # newest first: every later ref is older
    { seen[$1] = 1; print $1 "\t" $4; if (++k == 40) exit }' <<EOF
$out
EOF
)" || { wiki_err "listing the candidate refs failed"; return 1; }
  _WIKI_CAND_ROWS="$rows" WIKI_CANDIDATES=""
  while IFS="$WIKI_TAB" read -r ref tree; do
    [ -n "$ref" ] && WIKI_CANDIDATES="$WIKI_CANDIDATES$ref$WIKI_NL"
  done <<EOF
$rows
EOF
  WIKI_CANDIDATES="${WIKI_CANDIDATES%"$WIKI_NL"}"
  WIKI_CANDIDATES_DONE=true
}

wiki_candidate_refs() {
  wiki_candidate_refs_load || return 1
  [ -z "$WIKI_CANDIDATES" ] || printf '%s\n' "$WIKI_CANDIDATES"
}

# _wiki_copy_path_ok <path>: a path relative to the wiki directory
_wiki_copy_path_ok() {
  case "/$1/" in
    //|*//*|*/./*|*/../*) wiki_err "'$(wiki_safe "$1")' is not a path relative to the wiki directory"; return 1 ;;
  esac
  case "$1" in
    /*|*/|[A-Za-z]:*|*[[:cntrl:]]*|*\"*|*\\*) wiki_err "'$(wiki_safe "$1")' is not a path relative to the wiki directory"; return 1 ;;
  esac
  return 0
}

# _wiki_copy_file_ok <root> <path>: 0 when <root>/<path> is a regular file and no part of <path>
# below <root> is a symbolic link (a link out of the wiki is never read) [R1-17 review]
_wiki_copy_file_ok() {
  local p="$1" rest="$2"
  while :; do
    p="$p/${rest%%/*}"
    [ -L "$p" ] && return 1
    case "$rest" in */*) rest="${rest#*/}" ;; *) break ;; esac
  done
  [ -f "$p" ]
}

# _wiki_worktree_copies <path>: "<file>" for each worktree holding <path> (git's worktree order)
_wiki_worktree_copies() {
  local out wt
  out="$(wiki_git worktree list --porcelain)" || { wiki_err "git worktree list failed"; return 1; }
  while IFS= read -r wt; do
    case "$wt" in "worktree "?*) wt="${wt#worktree }" ;; *) continue ;; esac
    _wiki_copy_file_ok "$wt" "$WIKI_TOP_REL/$1" && printf '%s\n' "$wt/$WIKI_TOP_REL/$1"
  done <<EOF
$out
EOF
  return 0
}

# _wiki_ref_copies <path>: "<ref>\t<blob>" for each candidate ref whose tree holds <path> as a
# regular file, in candidate order. One diff-tree --stdin against the empty tree over the
# candidates' distinct trees: it reads trees only (a partial clone has them), and its raw lines
# give each entry's mode and blob.
_wiki_ref_copies() {
  local want="$WIKI_TOP_REL/$1" e first out
  [ -n "$_WIKI_CAND_ROWS" ] || return 0
  first="${_WIKI_CAND_ROWS#*"$WIKI_TAB"}"; first="${first%%"$WIKI_NL"*}"
  case "${#first}" in
    64) e=6ef19b41225c5369f1c104d45d8d85efa9b057b53b14b4b9b939dd74decc5321 ;;
    *) e=4b825dc642cb6eb9a060e54bf8d69288fbee4904 ;;
  esac
  out="$(printf '%s\n' "$_WIKI_CAND_ROWS" | LC_ALL=C awk -F '\t' -v e="$e" '$2 != "" && !seen[$2]++ { print e " " $2 }' |
    wiki_git diff-tree --stdin -r --raw --no-relative -- "$want")" ||
    { wiki_err "git diff-tree failed (reading the candidate refs' trees for $(wiki_safe "$1"))"; return 1; }
  printf '%s\n' "$_WIKI_CAND_ROWS" | WIKI_D="$out" WIKI_W="$want" LC_ALL=C awk -F '\t' '
    BEGIN { n = split(ENVIRON["WIKI_D"], d, "\n"); w = ENVIRON["WIKI_W"]
      for (i = 1; i <= n; i++) {
        if (d[i] ~ /^[0-9a-f]+ [0-9a-f]+$/) { split(d[i], h, " "); t = h[2]; continue }
        if (substr(d[i], 1, 1) != ":") continue
        tab = index(d[i], "\t")
        if (!tab || substr(d[i], tab + 1) != w) continue      # a quoted path is never ours: ours holds no " \ or control
        split(substr(d[i], 1, tab - 1), m, " ")                # :000000 <mode> <zeros> <blob> A
        if (m[2] == "100644" || m[2] == "100755") blob[t] = m[4]
      } }
    ($2 in blob) { print $1 "\t" blob[$2] }'
}

# _wiki_frame_files <files, one per line>: each file framed (@<TAB>worktree<TAB><file>, then
# |<line>s). One wc -c, one cat, one tr and one awk for every file: the bytes are split by the
# sizes wc gave, so a file's text never ends another's. 1 when a file cannot be read or changed
# size while it was read.
_WIKI_AWK_COPY_LINE='function emit(s) {
  if (first) { first = 0; if (sub(/^\357\273\277/, "", s) && s ~ /^\r?$/) return }
  sub(/\r$/, "", s); print "|" s }'
_wiki_frame_files() {
  local IFS=$' \t\n'
  local list="$1" w s rest out n=0 f sizes="" st
  set --
  while IFS= read -r f; do [ -n "$f" ] && set -- "$@" "$f"; done <<EOF
$list
EOF
  [ $# -gt 0 ] || return 0
  w="$(wc -c -- "$@")" || { wiki_err "cannot read a worktree copy (wc -c failed)"; return 1; }
  while read -r s rest; do
    [ "$n" -lt $# ] || break
    sizes="$sizes $s" n=$((n + 1))
  done <<EOF
$w
EOF
  out="$(cat -- "$@" | LC_ALL=C tr '\000' '\001' | WIKI_SZ="$sizes" WIKI_FN="$list" LC_ALL=C awk "$_WIKI_AWK_COPY_LINE"'
    function adv() {                     # the current copy ends: its last line without LF, then the next frame
      if (cur != "") emit(cur)
      cur = ""
      while (++k <= n) { print "@\tworktree\t" fn[k]; rem = sz[k] + 0; first = 1; if (rem > 0) return 1 }
      return 0
    }
    BEGIN { n = split(ENVIRON["WIKI_SZ"], sz, " "); split(ENVIRON["WIKI_FN"], fn, "\n"); k = 0; live = adv() }
    {
      s = $0
      while (length(s) > 0) {
        if (!live) { bad = 1; exit }
        if (rem == 0) { live = adv(); continue }
        L = length(s)
        if (L <= rem) { cur = cur s; rem -= L; s = "" } else { cur = cur substr(s, 1, rem); s = substr(s, rem + 1); rem = 0 }
      }
      while (live && rem == 0) live = adv()  # the LF that ends this record belongs to the next copy with bytes
      if (!live) next                      # the stream ended without one
      emit(cur); cur = ""; rem -= 1
    }
    END {
      if (bad) exit 2
      if (live) { if (rem != 0) exit 2; if (cur != "") emit(cur) }
      while (++k <= n) { if (sz[k] + 0 > 0) exit 2; print "@\tworktree\t" fn[k] }
    }'; st="${PIPESTATUS[*]}"; [ "$st" = "0 0 0" ])" ||
    { wiki_err "cannot read the worktree copies (one changed or vanished while it was read)"; return 1; }
  [ -z "$out" ] || printf '%s\n' "$out"
}

# _wiki_frame_blobs <"<ref>\t<blob>" lines>: each ref's copy framed (@<TAB>ref<TAB><ref>, then
# |<line>s), from one cat-file --batch over the distinct blobs. 1 when git fails or a blob is not
# in this clone (a partial clone: never fetched here).
_wiki_frame_blobs() {
  local blobs out st miss
  blobs="$(printf '%s\n' "$1" | LC_ALL=C awk -F '\t' '$2 != "" && !s[$2]++ { print $2 }')"
  out="$(printf '%s\n' "$blobs" | wiki_git cat-file --batch='%(objecttype) %(objectsize)' | LC_ALL=C tr '\000' '\001' |
    WIKI_PLAN="$1" WIKI_BL="$blobs" LC_ALL=C awk "$_WIKI_AWK_COPY_LINE"'
    BEGIN { nb = split(ENVIRON["WIKI_BL"], bl, "\n"); np = split(ENVIRON["WIKI_PLAN"], pl, "\n"); need = -1; k = 0 }
    function keep(s,   b) {             # one line of blob bl[k], CR and BOM rules applied
      if (first) { first = 0; if (sub(/^\357\273\277/, "", s) && s ~ /^\r?$/) return }
      sub(/\r$/, "", s); b = bl[k]; txt[b, ++cnt[b]] = s
    }
    need < 0 {
      k++
      if ($0 ~ /^[a-z]+ [0-9]+$/) { need = $2 + 1; first = 1; cnt[bl[k]] += 0 }
      else miss[bl[k]] = 1                  # "<blob> missing": no content follows
      next
    }
    {
      need -= length($0) + 1
      if (need > 0) keep($0)
      else { if ($0 != "") keep($0); need = -1 }
    }
    END {
      for (i = 1; i <= np; i++) { split(pl[i], f, "\t"); if (f[2] in miss) { print "!" f[1]; bad = 1 } }
      if (bad) exit 3
      for (i = 1; i <= np; i++) {
        split(pl[i], f, "\t"); print "@\tref\t" f[1]
        for (j = 1; j <= cnt[f[2]]; j++) print "|" txt[f[2], j]
      }
    }'; st="${PIPESTATUS[*]}"; printf '\n%s' "$st"; [ "$st" = "0 0 0 0" ])"
  st="${out##*"$WIKI_NL"}"; out="${out%"$WIKI_NL"*}"
  case "$st" in
    "0 0 0 0") ;;
    "0 0 0 3")
      miss="$(printf '%s\n' "$out" | LC_ALL=C sed -n 's/^!//p' | tr '\n' ' ')"
      wiki_notice partial-clone "this clone is partial (git clone --filter): the copy on $(wiki_safe "${miss% }") was never fetched, and the tool never fetches; git fetch, or reading the file once (git show <ref>:<path>), brings it"
      wiki_err "cannot read every copy: a blob was never fetched into this partial clone"; return 1 ;;
    *) wiki_err "git cat-file --batch failed (reading the refs' copies)"; return 1 ;;
  esac
  [ -z "$out" ] || printf '%s\n' "$out"
}

wiki_copy_sources() {
  local IFS=$' \t\n'
  local rel="$1" files refs ref blob f
  _wiki_copy_path_ok "$rel" || return 1
  wiki_candidate_refs_load || return 1
  if [ -z "$WIKI_TOP_REL" ]; then
    _wiki_copy_file_ok "$WIKI_DIR" "$rel" && printf 'worktree\t%s\n' "$WIKI_DIR/$rel"
    return 0
  fi
  files="$(_wiki_worktree_copies "$rel")" || return 1
  refs="$(_wiki_ref_copies "$rel")" || return 1
  if [ -n "$files" ]; then
    while IFS= read -r f; do printf 'worktree\t%s\n' "$f"; done <<EOF
$files
EOF
  fi
  if [ -n "$refs" ]; then
    while IFS="$WIKI_TAB" read -r ref blob; do printf 'ref\t%s\n' "$ref"; done <<EOF
$refs
EOF
  fi
  return 0
}

wiki_copies_framed() {
  local IFS=$' \t\n'
  local rel="$1" files="" refs="" wt_out="" ref_out=""
  _wiki_copy_path_ok "$rel" || return 1
  wiki_candidate_refs_load || return 1
  if [ -z "$WIKI_TOP_REL" ]; then
    _wiki_copy_file_ok "$WIKI_DIR" "$rel" && files="$WIKI_DIR/$rel"
  else
    files="$(_wiki_worktree_copies "$rel")" || return 1
    refs="$(_wiki_ref_copies "$rel")" || return 1
  fi
  if [ -n "$files" ]; then wt_out="$(_wiki_frame_files "$files")" || return 1; fi
  if [ -n "$refs" ]; then ref_out="$(_wiki_frame_blobs "$refs")" || return 1; fi
  [ -z "$wt_out" ] || printf '%s\n' "$wt_out"
  [ -z "$ref_out" ] || printf '%s\n' "$ref_out"
  return 0
}

wiki_all_copies() {
  local IFS=$' \t\n'
  local out
  wiki_candidate_refs_load || return 1
  out="$(wiki_copies_framed "$1")" || return 1
  [ -n "$out" ] || return 0
  printf '%s\n' "$out" | LC_ALL=C awk 'substr($0, 1, 1) == "|" { print substr($0, 2) }'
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
    base-checkout) why="a base checkout of $(_wiki_bases_name_of "$HEAD_SELF_BASE"): the first base" ;;
    only) why="the only base" ;;
    unborn) why="HEAD has no commit yet: the first base" ;;
    nearest) why="the nearest base; <base>..HEAD/HEAD..<base>: $HEAD_BASE_COUNTS" ;;
    uncounted) why="the first base: commits in <base>..HEAD could not be counted ($HEAD_BASE_COUNTS)" ;;
  esac
  printf 'HEAD: %s -> %s (%s)\n' "$(wiki_safe "$br")" "$(wiki_safe "${HEAD_BASE_NAME:-none}")" "$(wiki_safe "$why")"
}

_wiki_bases_detect() {
  local cut line dir
  _wiki_bases_shallow_note
  wiki_rt
  cut=$(( $(date +%s) - 90 * 86400 ))
  # The one pre-filtered for-each-ref [RU-I12]: newest first; local heads only for the names, and
  # the remote HEADs for what they name.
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
      if (index(f[1], "refs/remotes/") != 1) next
      if (f[4] != "") { if (f[1] ~ /\/HEAD$/) headt[f[4]] = 1; next }
      if (f[3] + 0 < cut) next
      nc++; cref[nc] = f[1]; ctip[nc] = f[2]; sl[nc] = gsub(/\//, "/", f[1]); next
    }
    {
      n = split($0, f, " "); c = f[2]; inw[c] = 1; np[c] = n - 2
      if (n >= 3) fp[c] = f[3]
      for (i = 3; i <= n; i++) par[c, i - 2] = f[i]
    }
    # seg(t): for every untaken commit on the first-parent line from t, memoized for this round:
    # all[] merges, own[] merges that bring in no chosen line, nm[] commits that are no merge,
    # ab[] commits above the first merge
    function seg(t,   c, k, x, j, o1, o2, m1, a1, sy) {
      k = 0; c = t
      while (c != "" && (c in inw) && !(c in taken) && !(c in done)) { stk[++k] = c; c = (c in fp) ? fp[c] : "" }
      if (c != "" && (c in done)) { o1 = all[c]; o2 = own[c]; m1 = nm[c]; a1 = ab[c] } else { o1 = 0; o2 = 0; m1 = 0; a1 = 0 }
      for (; k >= 1; k--) {
        x = stk[k]
        if (np[x] > 1) {
          sy = 0; for (j = 2; j <= np[x]; j++) if (par[x, j] in taken) sy = 1
          o1++; if (!sy) o2++; a1 = 0
        } else { m1++; a1++ }
        all[x] = o1; own[x] = o2; nm[x] = m1; ab[x] = a1; done[x] = 1
      }
    }
    function count(t) { return (nm[t] > 0) ? own[t] : all[t] }
    function better(k, b) {             # a tie: the ref a remote HEAD names, then fewer "/", then the name
      if ((cref[k] in headt) != (cref[b] in headt)) return (cref[k] in headt)
      if (sl[k] != sl[b]) return sl[k] < sl[b]
      return cref[k] < cref[b]
    }
    END {
      chosen = 0
      while (chosen < 10) {
        split("", all); split("", own); split("", nm); split("", ab); split("", done)
        best = 0
        for (k = 1; k <= nc; k++) {
          if (k in picked) continue
          t = ctip[k]
          if (!(t in inw) || (t in taken)) continue
          seg(t); o = count(t); a = ab[t]
          if (best == 0 || o > bo || (o == bo && (a < ba || (a == ba && better(k, best))))) { best = k; bo = o; ba = a }
        }
        if (best == 0 || bo < 10) break
        picked[best] = 1; order[++chosen] = best
        c = ctip[best]
        while (c != "" && (c in inw) && !(c in taken)) { taken[c] = best; c = (c in fp) ? fp[c] : "" }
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
        k1 = 0
        for (j = 1; j <= chosen; j++) if (j != i && (ctip[order[j]] in seen)) k1++
        key1[i] = k1; key2[i] = (cref[a] in headt) ? 1 : 0; pos[i] = i
      }
      for (i = 2; i <= chosen; i++) {            # insertion sort: key1, then a remote HEAD, descending; stable (most merges first)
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
  local IFS=$' \t\n'
  local n names="" count=0 seen=" " fulls=" " missing="" same="" ambig="" joined="" v noglob=""
  case "$-" in *f*) noglob=1 ;; esac
  set -f
  # shellcheck disable=SC2048,SC2086
  set -- $*
  [ -n "$noglob" ] || set +f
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
    if [ -n "$_WB_AMBIG" ]; then ambig="$ambig $n ($_WB_FIRST or $_WB_AMBIG)"; continue; fi
    case "$fulls" in *" $_WB_HIT "*) same="$same $n" ;; esac
    fulls="$fulls$_WB_HIT "
    joined="$joined $n"
  done
  [ -z "$missing" ] || refuse "bases --write: no branch here is named$(wiki_safe "$missing") (local, remote-tracking, or <remote>/HEAD; git fetch first if it is new); nothing was written"
  [ -z "$ambig" ] || refuse "bases --write: a short name that names two refs:$(wiki_safe "$ambig"); give the full name of the one you mean. Nothing was written"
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
