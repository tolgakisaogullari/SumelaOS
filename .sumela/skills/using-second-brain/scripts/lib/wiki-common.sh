# shellcheck shell=bash
# -----------------------------------------------------------------------------
# lib/wiki-common.sh - what every sumela-wiki.sh subcommand shares (R1-16). Sourced by the
# dispatcher, never run. Twin: lib/wiki-common.ps1. Keep it bash 3.2 compatible (no declare -A,
# mapfile, ${x,,} or |&), and run every awk, sed, sort or cut that compares or cuts text under
# LC_ALL=C: bytes, never the locale. awk reads a file through "<" (or a path that starts with
# / or ./): an operand such as k=v.md would be taken as an assignment.
#
# Set by the dispatcher before a subcommand runs:
#   WIKI_TOOL        the absolute path of sumela-wiki.sh
#   WIKI_TOOL_DIR    its directory: fold-latin.tsv and lib/ live there
#   WIKI_TOOL_ROOT   the install this copy of the tool belongs to (four levels above
#                    WIKI_TOOL_DIR). Its scripts/lib/ holds the budgets table and the state
#                    library. Not the install the subcommand reads: that is WIKI_ROOT.
#   WIKI_SUB         the subcommand, for messages
# Set by wiki_anchor (the dispatcher calls it before a subcommand's module runs). It runs no git
# and spawns nothing on its usual path:
#   WIKI_ROOT        the install read: the nearest directory at or above -C <dir>, else the
#                    working directory, that holds .sumela/; physical (links resolved, `cd -P`).
#                    The walk refuses (exit 3) at the top of a linked worktree, a directory whose
#                    .git FILE names <...>/worktrees/<name>, even a broken one [R1-16 review]: a
#                    worktree of a branch without .sumela/ never reads the main checkout's
#                    install. A nested clone (a .git directory) or a submodule (a .git file naming
#                    <...>/modules/<name>) under the install does not stop the walk.
#   WIKI_REL         the wiki directory: $WIKI_PATH (default docs/second-brain/wiki), relative to
#                    WIKI_ROOT, with \ read as /, a leading ./, doubled slashes and a trailing /
#                    dropped. An absolute WIKI_PATH (/x, C:/x, C:\x) is kept absolute. One that
#                    is empty, ., / or holds a .. part is refused (exit 3).
#   WIKI_DIR         the wiki directory, absolute
#   WIKI_SUMMARIES_REL, WIKI_SUMMARIES_DIR
#                    the session summaries: $SUMELA_SUMMARIES_DIR, default $WIKI_REL/session-summaries,
#                    normalized and refused as WIKI_PATH is
#   WIKI_STATE       $WIKI_ROOT/.sumela/.wiki: runtime state, one per worktree, gitignored.
#                    wiki_state_mkdir creates it; nothing else does. It returns 1, saying why
#                    and creating nothing, when .sumela, .sumela/.wiki or the .gitignore in it is a
#                    symbolic link (a branch can commit one, so a write there could land outside the
#                    repository) [R1-20 review]; it writes .sumela/.wiki/.gitignore holding "*"
#                    (through a temporary file and a rename) unless that is a regular file holding
#                    exactly that, so a declined gitignore reconcile never commits the directory
#                    [RU-M8].
# Set by wiki_work_tree, which a module calls (in the main shell, once) before it uses them;
# wiki_git calls it too. Each value is git's own output, and the tool compares git's strings only
# with git's strings: a shell's spelling of the same directory can differ (case on a
# case-insensitive disk, Windows 8.3 short names) [R1-16 review]:
#   WIKI_TOP         the top of the install's work tree (git rev-parse --show-toplevel from
#                    WIKI_ROOT); empty when there is none (wiki_work_tree then returns 1)
#   WIKI_PREFIX      WIKI_ROOT within it, as --show-prefix prints it ("" at the top, else "x/y/")
#   WIKI_TOP_REL     the wiki directory as git names it from WIKI_TOP (--show-prefix from the
#                    wiki, links resolved); also in an install in a subdirectory of the
#                    repository. Empty when the wiki is in another work tree. The path for
#                    pathspecs and <rev>:<path> reads.
#   WIKI_DIR_TOP     git's top seen from the wiki directory (equal to WIKI_TOP when the wiki is in
#                    the install's own work tree)

# Messages and exits (every exit code is the dispatcher's contract):
#   wiki_err <text>          "sumela-wiki: <text>" on stderr
#   wiki_safe <text>         <text> with control bytes as '?': run every path or name that came
#                            from a file or an argument through it before printing it
#   usage_error <text>       that, then exit 2
#   refuse <text>            that, then exit 3 (a precondition: nothing was changed)
#   internal_error <reason>  "sumela-wiki: <sub> failed to run (<reason>)", one line, exit 1.
#                            In a $(...) these exit only the subshell: call them from the main
#                            shell, or test the subshell's status. An exit through any other path
#                            (bash stopping on its own) still ends with that line: the
#                            dispatcher's exit trap prints it when none of these ran.
#   wiki_rt                  sets RT, a temporary directory for this run under $TMPDIR (0700),
#                            made on first use; the dispatcher removes it on exit. Call it in the
#                            main shell: one made inside a $(...) is never removed.
#
# git:
#   wiki_git <args>...       git -C "$WIKI_TOP" with a hook's GIT_* variables cleared, literal
#                            pathspecs, core.quotepath=off, hooks off (core.hooksPath names a path
#                            that cannot exist) and core.fsmonitor=false: the tool's own git
#                            plumbing runs no command the repository configures. A module that
#                            must see a hook's index (lint --staged) calls git itself.
#                            [R1-17 review] It, and every git call of the tool, also runs with
#                            GIT_CONFIG unset (it would make git config read and write another
#                            file) and GIT_NO_LAZY_FETCH=1: a partial clone never fetches a missing
#                            object over the network (git 2.44 and later honor it).
#
# Text (spec B.1 [RU-C3]): every reader strips a trailing CR and a leading UTF-8 byte-order mark
# (a first line that holds only the mark is no line: a file holding only a BOM reads as empty in
# both twins), every writer writes LF, every write that a later session depends on is read back.
#   wiki_regular_file <path>          0 when <path> is a regular file, not a symbolic link (a
#                                     device or a link to one would hang or mislead a reader)
#   strip_cr [<file>]                 <file> or stdin, each line without a trailing CR (and the
#                                     first without a BOM), LF ends
#   utf8_cut <max-bytes>              stdin, cut to at most <max-bytes> BYTES, never inside a
#                                     UTF-8 sequence. Every byte but NUL is kept. Three processes.
#   utf8_cut_str <max-bytes> <string> the same for a short string (it travels in the environment),
#                                     one process
#   cap_section <file> <cap> <hint>   <file> (CRs and a BOM dropped) whole when it fits in <cap>
#                                     bytes; else the most whole lines that leave room for the
#                                     marker, then "[cut: +N lines - <hint>]" (an em dash), all
#                                     within <cap> bytes (the marker itself cut when even it does
#                                     not fit). One awk pass [R1-16 review].
#   write_lf <file>                   stdin to <file> with LF line ends, through a temporary file
#                                     created exclusively beside it (<dir>/.<name>.sumela-tmp.XXXXXX)
#                                     and a rename; an existing file keeps its permission bits (cp
#                                     -p onto the new file), a new file gets 0666 less the umask,
#                                     and a file the user cannot write is refused. A link at <file>
#                                     is replaced, never followed. 0 written; 1 failed (said why;
#                                     <file> unchanged). It sets its own INT, TERM and HUP traps (and
#                                     EXIT in a subshell), so the temporary file goes when the run
#                                     is cut short, also in a pipeline (... | write_lf f).
#   wiki_reread_check <file> <line>...
#                                     0 when every <line> is a whole line of <file>, read as the
#                                     line readers read it; else names each missing line (an empty
#                                     one too) on stderr and returns 1
#   wiki_write_checked <file> <line>...
#                                     write_lf, but only when every <line> is a whole line of the
#                                     new text; then <file> is read back and checked again.
#                                     0 written and verified; 1 not written (<file> unchanged) or
#                                     missing after the write (said which). R1-19's write_verified
#                                     is built on it.
#
# Budgets (scripts/lib/sumela-context-budgets.tsv of WIKI_TOOL_ROOT, kinds wiki-output,
# wiki-page and wiki-record; the table's header documents them):
#   wiki_budgets_load                 reads the table once, and the consumer-owned
#                                     $WIKI_ROOT/.sumela/context-budgets.local.tsv when it is a
#                                     regular file
#   wiki_budget <var> <kind> <key> [bytes|lines|max_line]
#                                     sets <var> to the row's value (bytes by default; '-' when
#                                     that column is not pinned). A missing table or row is an
#                                     internal error. Loads the table first if needed: call
#                                     wiki_budgets_load in the main shell once, so a later
#                                     $(...) does not read the files again.
#   A local row with the same kind and key replaces an overridable=yes row. For an
#   overridable=no row (the digest, current state and what the digest never cuts) a local row
#   with other values is refused: the table's value stands, with a notice. A malformed local row
#   (not 7 columns; bytes not a whole number without a leading zero; lines or max_line neither
#   that nor '-') is ignored with a notice, and so is the whole local file when it is UTF-16 or
#   not a regular file. Local rows of other kinds, or for keys the table does not have, are not
#   read here (lint's business). A UTF-8 BOM is dropped in either file.
#
# Notices:
#   wiki_notice <code> <text>         prints "sumela-wiki: notice: <text>" on stderr and records
#                                     "<code><TAB><text>" once (an identical line is not added
#                                     again) in <state dir>/wiki-notices, where <state dir> is the
#                                     developer's state directory for WIKI_ROOT
#                                     (scripts/lib/sumela-state.sh of WIKI_TOOL_ROOT), found once
#                                     per run. Without one (no git, no library) the notice is only
#                                     printed, and says so.
# -----------------------------------------------------------------------------

WIKI_TAB="$(printf '\t')"
WIKI_PWD="${WIKI_PWD:--P}"      # how a physical directory is spelled: the dispatcher sets -W on Git Bash (D:/a/b)
WIKI_EXITING=false     # true once an exit below runs: the dispatcher's trap adds no line then
WIKI_TMP=""            # the write primitives' temporary file while it exists
RT=""

wiki_err() { printf 'sumela-wiki: %s\n' "$*" >&2; }
wiki_safe() { printf '%s' "$*" | LC_ALL=C tr '\000-\037\177' '?'; }
usage_error() { wiki_err "$*"; WIKI_EXITING=true; exit 2; }
refuse() { wiki_err "$*"; WIKI_EXITING=true; exit 3; }
internal_error() { printf 'sumela-wiki: %s failed to run (%s)\n' "${WIKI_SUB:-sumela-wiki}" "$*" >&2; WIKI_EXITING=true; exit 1; }

# Without a process, which costs a few milliseconds here and 20 to 40 in Git Bash:
# _wiki_cat <file>: the file on stdout, byte for byte (cat reads it when it holds a NUL). As cat: not 0
# for a file that cannot be read, and nothing said when the reader stops early (bash 3.2's printf would)
_wiki_cat() {
  local _wc_s LC_ALL=C
  { [ -f "$1" ] && [ -r "$1" ]; } || { command cat -- "$1"; return; }
  if IFS= read -r -d '' _wc_s < "$1"; then command cat -- "$1"; else printf '%s' "$_wc_s" 2> /dev/null; fi
}
# _wiki_epoch <var>: now, in seconds; _wiki_iso <var> <epoch>: its UTC stamp, YYYY-MM-DDTHH:MM:SSZ
_wiki_epoch() {
  local _we_v="${EPOCHSECONDS:-}"
  [ "${BASH_VERSINFO[0]}" -ge 5 ] && [ -n "$_we_v" ] || _we_v="$(date +%s)" || return 1
  case "$_we_v" in ''|*[!0123456789]*) return 1 ;; esac
  printf -v "$1" '%s' "$_we_v"
}
_wiki_iso() {
  local s="$2" z era doe yoe doy mp d m y
  z=$((s / 86400 + 719468)); s=$((s % 86400)); era=$((z / 146097)); doe=$((z - era * 146097))
  yoe=$(((doe - doe / 1460 + doe / 36524 - doe / 146096) / 365)); doy=$((doe - (365 * yoe + yoe / 4 - yoe / 100)))
  mp=$(((5 * doy + 2) / 153)); d=$((doy - (153 * mp + 2) / 5 + 1)); m=$((mp < 10 ? mp + 3 : mp - 9)); y=$((yoe + era * 400 + (m <= 2 ? 1 : 0)))
  printf -v "$1" '%04d-%02d-%02dT%02d:%02d:%02dZ' "$y" "$m" "$d" $((s / 3600)) $((s % 3600 / 60)) $((s % 60))
}

wiki_rt() {  # sets RT: this run's temporary directory (an explicit template: macOS mktemp ignores TMPDIR without one)
  [ -n "$RT" ] && [ -d "$RT" ] && return 0
  RT="$(mktemp -d "${TMPDIR:-/tmp}/sumela-wiki.XXXXXX")" && [ -n "$RT" ] && [ -d "$RT" ] ||
    internal_error "cannot create a temporary directory under ${TMPDIR:-/tmp}"
  echo "$WIKI_RT_MARK" > "$RT/.sumela-wiki-run" || internal_error "cannot write in $(wiki_safe "$RT")"
}
WIKI_RT_MARK="a temporary directory of sumela-wiki; safe to delete"      # what proves it (the digest's _wdg_sweep)

# _wiki_plain_git <args>...: git with a hook's GIT_* variables cleared (for discovery from -C)
_wiki_plain_git() { ( unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_PREFIX GIT_CONFIG; GIT_NO_LAZY_FETCH=1 exec git "$@" ); }

# The tool's own git plumbing runs nothing the repository configures: hooks are off through a
# hooks path that cannot exist (a directory below /dev/null), and so is the fsmonitor.
wiki_git() {
  wiki_work_tree || { wiki_err "wiki_git: $(wiki_safe "$WIKI_ROOT") is not in a git work tree"; return 1; }
  ( unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_PREFIX GIT_CONFIG
    GIT_NO_LAZY_FETCH=1 GIT_LITERAL_PATHSPECS=1 exec git -C "$WIKI_TOP" -c core.hooksPath=/dev/null/sumela-wiki-no-hooks \
      -c core.fsmonitor=false -c core.quotepath=off "$@" )
}

# wiki_work_tree: sets WIKI_TOP, WIKI_PREFIX, WIKI_TOP_REL and WIKI_DIR_TOP from git, once per
# run; 0 when the install is in a git work tree. Every value is git's own spelling, and the tool
# compares git's strings with git's strings only: a shell path and git's can differ in case on a
# case-insensitive disk, or as an 8.3 short name, for the same directory [R1-16 review].
WIKI_WT_DONE=false
wiki_work_tree() {
  local out p
  if [ "$WIKI_WT_DONE" = true ]; then [ -n "$WIKI_TOP" ]; return; fi
  WIKI_WT_DONE=true WIKI_TOP="" WIKI_PREFIX="" WIKI_TOP_REL="" WIKI_DIR_TOP=""
  # Probed quietly: "not a git repository" is a normal answer here.
  out="$(_wiki_plain_git -C "$WIKI_ROOT" rev-parse --show-toplevel --show-prefix 2>/dev/null)" && [ -n "$out" ] || return 1
  WIKI_TOP="${out%%$'\n'*}"
  case "$out" in *$'\n'*) WIKI_PREFIX="${out#*$'\n'}" ;; esac
  if [ -d "$WIKI_DIR" ]; then
    out="$(_wiki_plain_git -C "$WIKI_DIR" rev-parse --show-toplevel --show-prefix 2>/dev/null)" || out=""
    WIKI_DIR_TOP="${out%%$'\n'*}"
    if [ -n "$out" ] && [ "$WIKI_DIR_TOP" = "$WIKI_TOP" ]; then
      case "$out" in *$'\n'*) p="${out#*$'\n'}"; WIKI_TOP_REL="${p%/}" ;; esac
    fi
  elif ! _wiki_abs "$WIKI_REL"; then
    WIKI_TOP_REL="$WIKI_PREFIX$WIKI_REL"
  fi
  return 0
}

# wiki_norm_rel <var> <path>: sets <var> to <path> with \ as /, a leading ./ (any number), doubled
# slashes and a trailing / dropped (in this shell: no subshell)
wiki_norm_rel() {
  local _wn_p="$2"
  _wn_p="${_wn_p//\\//}"
  while :; do case "$_wn_p" in ./*) _wn_p="${_wn_p#./}" ;; *) break ;; esac; done
  while :; do case "$_wn_p" in *//*) _wn_p="${_wn_p%%//*}/${_wn_p#*//}" ;; *) break ;; esac; done
  while :; do case "$_wn_p" in ?*/) _wn_p="${_wn_p%/}" ;; *) break ;; esac; done
  printf -v "$1" '%s' "$_wn_p"
}
_wiki_bad_rel() { case "/$1/" in //|///|/./|*/../*) return 0 ;; esac; return 1; }
_wiki_abs() { case "$1" in /*|[A-Za-z]:/*) return 0 ;; esac; return 1; }

# _wiki_linked_worktree <.git file>: 0 when it names a linked worktree's git directory
# (gitdir: <...>/worktrees/<name>), even one whose directory is gone. A submodule's .git file
# (gitdir: <...>/modules/<name>) is not one.
_wiki_linked_worktree() {
  local line="" gd
  IFS= read -r line < "$1" || [ -n "$line" ] || return 1
  line="${line%$'\r'}"
  case "$line" in "gitdir: "*) gd="${line#gitdir: }" ;; *) return 1 ;; esac
  gd="${gd//\\//}"
  while :; do case "$gd" in ?*/) gd="${gd%/}" ;; *) break ;; esac; done
  gd="${gd%/*}"
  [ "${gd##*/}" = worktrees ]
}

# wiki_anchor [<dir>]: the install read and where its wiki is. Exit 3 when there is none, or when
# WIKI_PATH or SUMELA_SUMMARIES_DIR is not a directory of its own. It runs no git: the walk up
# from <dir> stops at the first directory that holds .sumela/ (the install), or refuses at the top
# of a linked worktree (a .git file naming <...>/worktrees/<name>) [R1-16 review]: a worktree of a
# branch without .sumela/ never reads the main checkout's install. A nested clone (a .git
# directory) or a submodule (a .git file naming <...>/modules/<name>) under the install does not
# stop it.
wiki_anchor() {
  local d="${1:-}" p start parent rel here="$PWD"
  [ -n "$d" ] || d="$PWD"
  [ -d "$d" ] || refuse "no such directory: $(wiki_safe "$d")"
  cd -P -- "$d" || refuse "cannot enter $(wiki_safe "$d")"
  start="$PWD"; [ "$WIKI_PWD" = -P ] || start="$(pwd "$WIKI_PWD")" && [ -n "$start" ] || internal_error "cannot name the directory $(wiki_safe "$d")"
  cd -- "$here" || internal_error "cannot go back to $(wiki_safe "$here")"
  p="$start"
  while [ ! -d "$p/.sumela" ]; do
    if [ -f "$p/.git" ] && _wiki_linked_worktree "$p/.git"; then
      refuse "no SumelaOS install (.sumela/) in this linked worktree ($(wiki_safe "$p")), at or above $(wiki_safe "$start"): a worktree of a branch without one never reads the main checkout's install. Run with -C <a checkout that has one>"
    fi
    parent="${p%/*}"; [ -n "$parent" ] || parent=/
    [ "$parent" = "$p" ] && refuse "no SumelaOS install (.sumela/) at or above $(wiki_safe "$start")"
    p="$parent"
  done
  WIKI_ROOT="$p" WIKI_WT_DONE=false
  wiki_norm_rel rel "${WIKI_PATH:-docs/second-brain/wiki}"
  _wiki_bad_rel "$rel" && refuse "WIKI_PATH must name the wiki directory, not '$(wiki_safe "${WIKI_PATH:-}")'"
  WIKI_REL="$rel"
  if _wiki_abs "$rel"; then WIKI_DIR="$rel"; else WIKI_DIR="$WIKI_ROOT/$rel"; fi
  wiki_norm_rel rel "${SUMELA_SUMMARIES_DIR:-$WIKI_REL/session-summaries}"
  _wiki_bad_rel "$rel" && refuse "SUMELA_SUMMARIES_DIR must name the summaries directory, not '$(wiki_safe "${SUMELA_SUMMARIES_DIR:-}")'"
  WIKI_SUMMARIES_REL="$rel"
  if _wiki_abs "$rel"; then WIKI_SUMMARIES_DIR="$rel"; else WIKI_SUMMARIES_DIR="$WIKI_ROOT/$rel"; fi
  WIKI_STATE="$WIKI_ROOT/.sumela/.wiki"
}

wiki_state_mkdir() {  # creates WIKI_STATE (the runtime state of this worktree); 1 when it cannot
  local p="${WIKI_STATE%/*}" gi="$WIKI_STATE/.gitignore" g=""
  if [ -L "$p" ] || [ -L "$WIKI_STATE" ] || [ -L "$gi" ]; then
    wiki_err "$(wiki_safe "$WIKI_STATE"), or its parent or its .gitignore, is a symbolic link; nothing is written there"; return 1
  fi
  mkdir -p -- "$WIKI_STATE" || { wiki_err "cannot create $(wiki_safe "$WIKI_STATE")"; return 1; }
  if [ -L "$p" ] || [ -L "$WIKI_STATE" ] || [ ! -d "$WIKI_STATE" ]; then
    wiki_err "$(wiki_safe "$WIKI_STATE") became a symbolic link or is no directory; nothing is written there"; return 1
  fi
  if wiki_regular_file "$gi"; then IFS= read -r g < "$gi" || :; [ "$g" = '*' ] && [ "$(wc -c < "$gi" | tr -d ' ')" = 2 ] && return 0; fi
  [ ! -d "$gi" ] || { wiki_err "$(wiki_safe "$gi") is a directory; nothing is written there"; return 1; }
  printf '*\n' | write_lf "$gi" || { wiki_err "cannot write $(wiki_safe "$gi")"; return 1; }
}

# --- Text: CRLF in, LF out, bounded output --------------------------------------------------

wiki_regular_file() { [ -f "$1" ] && [ ! -L "$1" ]; }

# Every line reader below drops a trailing CR, and a first line that holds only a UTF-8 BOM (a CR
# aside) is not a line, so a file holding only a BOM reads as empty in both twins [R1-16 review].
_WIKI_AWK_LINES='NR == 1 && sub(/^\357\273\277/, "") && /^\r?$/ { next } { sub(/\r$/, "") }'

strip_cr() {  # strip_cr [<file>]: every line without a trailing CR (and the BOM rule above); LF ends
  if [ $# -gt 0 ]; then
    LC_ALL=C awk -v BINMODE=3 "$_WIKI_AWK_LINES"' { print }' < "$1"
  else
    LC_ALL=C awk -v BINMODE=3 "$_WIKI_AWK_LINES"' { print }'
  fi
}

# wiki_cut(s, lim): the longest prefix of s within lim bytes that does not end inside a UTF-8
# sequence (the plan's utf8_cut rule, shared by the three cuts below)
_WIKI_AWK_CUT='function wiki_cut(s, lim,   i, c, need, t) {
  if (length(s) <= lim) return s
  if (lim <= 0) return ""
  t = substr(s, 1, lim); i = lim
  while (i > 0) { c = substr(t, i, 1); if (c < "\200" || c > "\277") break; i-- }
  if (i > 0) { c = substr(t, i, 1); need = (c >= "\360") ? 4 : (c >= "\340") ? 3 : (c >= "\300") ? 2 : 1
               if (lim - i + 1 < need) t = substr(t, 1, i - 1) }
  return t }'

# The plan's utf8_cut read the input as records split at \001, which dropped those bytes; the
# input is read as lines here, with a sentinel byte appended so that whether it ended in a newline
# is known [R1-16 review]. That costs two processes; utf8_cut_str needs one.
utf8_cut() {  # utf8_cut <max-bytes>: stdin -> at most max bytes, never splitting a UTF-8 sequence
  { cat; printf x; } | LC_ALL=C awk -v BINMODE=3 -v max="$1" "$_WIKI_AWK_CUT"'
    BEGIN { ORS = "" } { s = s $0 "\n" }
    END { s = substr(s, 1, length(s) - 2); printf "%s", wiki_cut(s, max) }'
}
utf8_cut_str() {  # utf8_cut_str <max-bytes> <string>: the same for a short string (an environment value), one process
  WIKI_CUT_S="$2" LC_ALL=C awk -v BINMODE=3 -v max="$1" "$_WIKI_AWK_CUT"' BEGIN { printf "%s", wiki_cut(ENVIRON["WIKI_CUT_S"], max) }'
}

# One awk pass [R1-16 review]: the plan's loop spawned about eight processes per line. Its two
# fixes stay: a file that fits whole is printed whole, and a last line without a final newline
# counts as a line.
cap_section() {  # cap_section <file> <cap> <hint>: whole lines that fit, then "[cut: +N lines — <hint>]", all within <cap> BYTES
  WIKI_CAP_HINT="$3" LC_ALL=C awk -v BINMODE=3 -v cap="$2" "$_WIKI_AWK_CUT"'
    function mark(n) { return "[cut: +" n " lines \342\200\224 " hint "]\n" }
    BEGIN { hint = ENVIRON["WIKI_CAP_HINT"] }
    '"$_WIKI_AWK_LINES"'
    { L[++T] = $0; size += length($0) + 1 }
    END {
      if (size <= cap) { for (i = 1; i <= T; i++) print L[i]; exit }
      k = 0; used = 0
      while (k < T && used + length(L[k + 1]) + 1 + length(mark(T - k - 1)) <= cap) { used += length(L[k + 1]) + 1; k++ }
      for (i = 1; i <= k; i++) print L[i]
      printf "%s", wiki_cut(mark(T - k), cap - used)
    }' < "$1"
}

# --- Writes: LF only, an exclusive temporary file and a rename, read back ----------------------

# The write primitives set their own INT, TERM and HUP traps (and EXIT in a subshell): a pipeline
# such as `... | write_lf f` runs them in a subshell, where the dispatcher's traps do not hold.
_wiki_tmp_gone() { [ -n "$WIKI_TMP" ] && rm -f -- "$WIKI_TMP"; WIKI_TMP=""; WIKI_EXITING=true; exit "$1"; }
_wiki_tmp_traps() {
  trap '_wiki_tmp_gone 129' HUP; trap '_wiki_tmp_gone 130' INT; trap '_wiki_tmp_gone 143' TERM
  if [ "${BASH_SUBSHELL:-0}" -gt 0 ]; then trap '[ -n "$WIKI_TMP" ] && rm -f -- "$WIKI_TMP"' EXIT; fi
}

_wiki_write_tmp() {  # <file>: stdin -> WIKI_TMP, a new file beside <file>, LF line ends, <file>'s permissions
  local f="$1" dir base um
  case "$f" in */*) dir="${f%/*}"; base="${f##*/}" ;; *) dir=.; base="$f" ;; esac
  [ -n "$dir" ] || dir=/
  [ -d "$dir" ] || { wiki_err "cannot write $(wiki_safe "$f"): no directory $(wiki_safe "$dir")"; return 1; }
  if [ -f "$f" ] && [ ! -L "$f" ] && [ ! -w "$f" ]; then
    wiki_err "$(wiki_safe "$f") is read-only; it was not written"; return 1
  fi
  _wiki_tmp_traps
  # mktemp creates it exclusively (O_EXCL, 0600): nothing there beforehand, a link included, is used.
  WIKI_TMP="$(mktemp "$dir/.$base.sumela-tmp.XXXXXX")" && [ -n "$WIKI_TMP" ] && [ -f "$WIKI_TMP" ] && [ ! -L "$WIKI_TMP" ] ||
    { WIKI_TMP=""; wiki_err "cannot write $(wiki_safe "$f"): cannot create a temporary file in $(wiki_safe "$dir")"; return 1; }
  # An existing file's permission bits (cp -p onto the new file), else 0666 less the umask; then
  # the new text, through a redirect into that same file.
  if [ -f "$f" ] && [ ! -L "$f" ]; then
    cp -p -- "$f" "$WIKI_TMP" || { rm -f -- "$WIKI_TMP"; WIKI_TMP=""; wiki_err "cannot write $(wiki_safe "$f"): cannot copy its permissions"; return 1; }
  else
    um="$(umask)"
    chmod "$(printf '%o' $((0666 & ~um)))" "$WIKI_TMP" || { rm -f -- "$WIKI_TMP"; WIKI_TMP=""; wiki_err "cannot write $(wiki_safe "$f"): chmod failed"; return 1; }
  fi
  if LC_ALL=C awk -v BINMODE=3 '{ sub(/\r$/, ""); print }' > "$WIKI_TMP"; then return 0; fi
  rm -f -- "$WIKI_TMP"; WIKI_TMP=""
  wiki_err "cannot write $(wiki_safe "$f"): writing its temporary file failed"; return 1
}
_wiki_rename_tmp() {  # <file>: WIKI_TMP over <file>
  # mv would move it INTO a directory in the file's place, one more at every run: a directory is
  # refused, a link to one replaced (as the rename replaces any other link)
  if [ -L "$1" ] && [ -d "$1" ]; then rm -f -- "$1"; fi
  if [ -d "$1" ]; then
    rm -f -- "$WIKI_TMP"; WIKI_TMP=""
    wiki_err "cannot write $(wiki_safe "$1"): it is a directory"; return 1
  fi
  if mv -f -- "$WIKI_TMP" "$1"; then WIKI_TMP=""; return 0; fi
  rm -f -- "$WIKI_TMP"; WIKI_TMP=""
  wiki_err "cannot write $(wiki_safe "$1"): the rename failed"; return 1
}

write_lf() {  # write_lf <file>: stdin -> <file>, LF only, through an exclusive temporary file and a rename
  _wiki_write_tmp "$1" && _wiki_rename_tmp "$1"
}

# _wiki_missing_lines <file> <line>...: prints "-<line>" for each <line> that is not a whole line
# of <file> (read as the line readers above read it). The "-" keeps a missing empty line visible
# through $(...) [R1-16 review].
_wiki_missing_lines() {
  local f="$1"
  shift
  _wiki_abs "$f" || f="./$f"                    # never an awk assignment; C:/x is absolute too
  printf '%s\n' "$@" | LC_ALL=C awk -v BINMODE=3 '
    NR == FNR { sub(/\r$/, ""); if (!($0 in w)) { w[$0] = 1; order[++n] = $0 }; next }
    FNR == 1 && sub(/^\357\273\277/, "") && /^\r?$/ { next }
    { sub(/\r$/, ""); if ($0 in w) got[$0] = 1 }
    END { for (i = 1; i <= n; i++) if (!(order[i] in got)) print "-" order[i] }' - "$f"
}

wiki_reread_check() {  # wiki_reread_check <file> <line>...: every <line> a whole line of <file>, CRs ignored
  local f="$1" missing line
  shift
  wiki_regular_file "$f" || { wiki_err "$(wiki_safe "$f") is missing (or not a regular file)"; return 1; }
  [ $# -gt 0 ] || return 0
  missing="$(_wiki_missing_lines "$f" "$@")" || { wiki_err "cannot read $(wiki_safe "$f")"; return 1; }
  [ -z "$missing" ] && return 0
  while IFS= read -r line; do wiki_err "$(wiki_safe "$f"): a line is missing: $(wiki_safe "${line#-}")"; done <<EOF
$missing
EOF
  return 1
}

wiki_write_checked() {  # wiki_write_checked <file> <line>...: write_lf, only when every <line> is in the new text; then read back
  local f="$1" missing line
  shift
  _wiki_write_tmp "$f" || return 1
  if [ $# -gt 0 ]; then
    missing="$(_wiki_missing_lines "$WIKI_TMP" "$@")" ||
      { rm -f -- "$WIKI_TMP"; WIKI_TMP=""; wiki_err "cannot write $(wiki_safe "$f"): its new text cannot be read back"; return 1; }
    if [ -n "$missing" ]; then
      rm -f -- "$WIKI_TMP"; WIKI_TMP=""
      while IFS= read -r line; do wiki_err "$(wiki_safe "$f"): the new text is missing a line: $(wiki_safe "${line#-}")"; done <<EOF
$missing
EOF
      wiki_err "$(wiki_safe "$f") was not written"
      return 1
    fi
  fi
  _wiki_rename_tmp "$f" || return 1
  wiki_reread_check "$f" "$@" || { wiki_err "$(wiki_safe "$f") was written, but reading it back misses a line (above)"; return 1; }
}

# --- Budgets ---------------------------------------------------------------------------------

WIKI_BUDGETS="" WIKI_BUDGETS_LOADED=false

wiki_budgets_load() {
  local tsv="$WIKI_TOOL_ROOT/scripts/lib/sumela-context-budgets.tsv" local_tsv out line
  local local_name=".sumela/context-budgets.local.tsv"
  [ "$WIKI_BUDGETS_LOADED" = true ] && return 0
  wiki_regular_file "$tsv" || internal_error "the budgets table is missing, or not a regular file: $tsv"
  local_tsv="${WIKI_ROOT:+$WIKI_ROOT/$local_name}"
  if [ -n "$local_tsv" ] && [ -e "$local_tsv" ] && ! wiki_regular_file "$local_tsv"; then
    wiki_notice budget-local-invalid "$local_name is not a regular file (a link or a device) and was ignored"
    local_tsv=""
  fi
  [ -n "$local_tsv" ] && [ -f "$local_tsv" ] || local_tsv=/dev/null
  _wiki_abs "$tsv" || tsv="./$tsv"; _wiki_abs "$local_tsv" || local_tsv="./$local_tsv"
  # One pass: rows "R<TAB>kind<TAB>key<TAB>bytes<TAB>lines<TAB>max_line", notices "N<TAB>code<TAB>text",
  # a defect of the framework's own table "E<TAB>reason".
  out="$(LC_ALL=C awk -v BINMODE=3 -F '\t' -v local_name="$local_name" '
    function num(v) { return v ~ /^(0|[1-9][0-9]*)$/ }
    function pin(v) { return v == "-" || num(v) }
    FNR == 1 { file++; skip = 0
      if ($0 ~ /^\377\376/ || $0 ~ /^\376\377/) {
        if (file == 1) { print "E\tthe budgets table is UTF-16; it must be UTF-8"; exit }
        print "N\tbudget-local-invalid\t" local_name " is UTF-16 and was ignored (save it as UTF-8)"; skip = 1 }
      sub(/^\357\273\277/, "") }
    skip { next }
    { sub(/\r$/, "") }
    /^#/ || /^[ \t]*$/ { next }
    $1 !~ /^wiki-/ { next }
    file == 1 {
      if (NF != 7 || !num($3) || !pin($4) || !pin($5) || ($6 != "yes" && $6 != "no") || $2 == "") {
        print "E\tline " FNR " of the budgets table is malformed: " $0; next }
      k = $1 SUBSEP $2
      if (!(k in b)) order[++n] = k
      kind[k] = $1; key[k] = $2; b[k] = $3; l[k] = $4; ml[k] = $5; ov[k] = $6; next
    }
    {
      k = $1 SUBSEP $2
      if (!(k in b)) next
      if (NF != 7 || !num($3) || !pin($4) || !pin($5)) {
        print "N\tbudget-local-invalid\t" local_name " line " FNR " is malformed and was ignored (7 TAB-separated columns; bytes a whole number; lines and max_line a whole number or -)"; next }
      if (($3 "") == b[k] && ($4 "") == l[k] && ($5 "") == ml[k]) next     # as strings, never as numbers
      if (ov[k] == "no") {
        print "N\tbudget-override-refused\t" local_name " line " FNR " changes the budget " $1 " " $2 ", which cannot be overridden; " b[k] " B stands"; next }
      b[k] = $3; l[k] = $4; ml[k] = $5
    }
    END { for (i = 1; i <= n; i++) { k = order[i]; print "R\t" kind[k] "\t" key[k] "\t" b[k] "\t" l[k] "\t" ml[k] } }
  ' "$tsv" "$local_tsv")" || internal_error "cannot read the budgets table $tsv"
  WIKI_BUDGETS=""
  while IFS= read -r line; do
    case "$line" in
      E"$WIKI_TAB"*) internal_error "${line#E"$WIKI_TAB"}" ;;
      N"$WIKI_TAB"*) line="${line#N"$WIKI_TAB"}"; wiki_notice "${line%%"$WIKI_TAB"*}" "$(wiki_safe "${line#*"$WIKI_TAB"}")" ;;
      R"$WIKI_TAB"*) WIKI_BUDGETS="$WIKI_BUDGETS${line#R"$WIKI_TAB"}
" ;;
    esac
  done <<EOF
$out
EOF
  WIKI_BUDGETS_LOADED=true
}

wiki_budget() {  # wiki_budget <var> <kind> <key> [bytes|lines|max_line]
  # Locals carry a _wb_ prefix: printf -v into a name that is local here would set the local.
  local _wb_var="$1" _wb_kind="$2" _wb_key="$3" _wb_col="${4:-bytes}" _wb_row _wb_rest _wb_v
  case "$_wb_col" in bytes|lines|max_line) ;; *) internal_error "wiki_budget: unknown column '$_wb_col'" ;; esac
  wiki_budgets_load
  while IFS= read -r _wb_row; do
    [ "${_wb_row%%"$WIKI_TAB"*}" = "$_wb_kind" ] || continue
    _wb_rest="${_wb_row#*"$WIKI_TAB"}"
    [ "${_wb_rest%%"$WIKI_TAB"*}" = "$_wb_key" ] || continue
    _wb_rest="${_wb_rest#*"$WIKI_TAB"}"          # bytes<TAB>lines<TAB>max_line
    case "$_wb_col" in
      bytes) _wb_v="${_wb_rest%%"$WIKI_TAB"*}" ;;
      lines) _wb_v="${_wb_rest#*"$WIKI_TAB"}"; _wb_v="${_wb_v%%"$WIKI_TAB"*}" ;;
      max_line) _wb_v="${_wb_rest##*"$WIKI_TAB"}" ;;
    esac
    printf -v "$_wb_var" '%s' "$_wb_v"
    return 0
  done <<EOF
$WIKI_BUDGETS
EOF
  internal_error "no budget $_wb_kind $_wb_key in $WIKI_TOOL_ROOT/scripts/lib/sumela-context-budgets.tsv"
}

# --- Notices ---------------------------------------------------------------------------------

WIKI_STATE_DIR=""      # this run's state directory once found; "-" when there is none

wiki_notice() {  # wiki_notice <code> <text>: the text with control bytes as "?" (wiki_safe), as the PowerShell twin prints and records it
  local code="$1" text lib="$WIKI_TOOL_ROOT/scripts/lib/sumela-state.sh" why=""
  text="$(wiki_safe "$2")"
  if [ -z "$WIKI_STATE_DIR" ]; then
    WIKI_STATE_DIR=-
    if [ ! -f "$lib" ]; then why="$lib is missing"
    elif ! { command -v sumela_state_dir >/dev/null 2>&1 || . "$lib"; }; then why="$lib cannot be read"
    elif [ -n "${WIKI_ROOT:-}" ] && WIKI_STATE_DIR="$(sumela_state_dir --create --root "$WIKI_ROOT")" && [ -n "$WIKI_STATE_DIR" ]; then :
    else WIKI_STATE_DIR=-; why="no state directory"
    fi
    WIKI_STATE_WHY="$why"
  fi
  if [ "$WIKI_STATE_DIR" = - ]; then wiki_err "notice: $text (not recorded: ${WIKI_STATE_WHY:-no state directory})"; return 0; fi
  wiki_err "notice: $text"
  if [ -f "$WIKI_STATE_DIR/wiki-notices" ] && LC_ALL=C grep -qxF -- "$code$WIKI_TAB$text" "$WIKI_STATE_DIR/wiki-notices"; then return 0; fi
  printf '%s\t%s\n' "$code" "$text" | sumela_state_write --root "$WIKI_ROOT" --append wiki-notices ||
    wiki_err "the notice above was not recorded in $WIKI_STATE_DIR/wiki-notices"
  return 0
}
