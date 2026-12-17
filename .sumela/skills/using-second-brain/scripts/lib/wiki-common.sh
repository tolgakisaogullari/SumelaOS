# shellcheck shell=bash
# -----------------------------------------------------------------------------
# lib/wiki-common.sh - what every sumela-wiki.sh subcommand shares (R1-16). Sourced by the
# dispatcher, never run. Twin: lib/wiki-common.ps1. Keep it bash 3.2 compatible (no declare -A,
# mapfile, ${x,,} or |&), and run every awk, sed, sort or cut that compares or cuts text under
# LC_ALL=C: bytes, never the locale.
#
# Set by the dispatcher before a subcommand runs:
#   WIKI_TOOL        the absolute path of sumela-wiki.sh
#   WIKI_TOOL_DIR    its directory: fold-latin.tsv and lib/ live there
#   WIKI_TOOL_ROOT   the install this copy of the tool belongs to (four levels above
#                    WIKI_TOOL_DIR). Its scripts/lib/ holds the budgets table and the state
#                    library. Not the install the subcommand reads: that is WIKI_ROOT.
#   WIKI_SUB         the subcommand, for messages
# Set by wiki_anchor (the dispatcher calls it before a subcommand's module runs):
#   WIKI_ROOT        the install read: the nearest directory at or above -C <dir>, else the
#                    working directory, that holds .sumela/. Absolute, symlinks resolved.
#   WIKI_REL         the wiki directory: $WIKI_PATH (default docs/second-brain/wiki), relative to
#                    WIKI_ROOT, with a leading ./, doubled slashes and a trailing / dropped. An
#                    absolute WIKI_PATH is kept absolute (git takes it as a pathspec too).
#   WIKI_DIR         the wiki directory, absolute
#   WIKI_SUMMARIES_REL, WIKI_SUMMARIES_DIR
#                    the session summaries: $SUMELA_SUMMARIES_DIR, default $WIKI_REL/session-summaries
#   WIKI_STATE       $WIKI_ROOT/.sumela/.wiki: runtime state, one per worktree, gitignored.
#                    wiki_state_mkdir creates it; nothing else does.
#
# Messages and exits (every exit code is the dispatcher's contract):
#   wiki_err <text>          "sumela-wiki: <text>" on stderr
#   usage_error <text>       that, then exit 2
#   refuse <text>            that, then exit 3 (a precondition: nothing was changed)
#   internal_error <reason>  "sumela-wiki: <sub> failed to run (<reason>)", one line, exit 1.
#                            In a $(...) these exit only the subshell: call them from the main
#                            shell, or test the subshell's status.
#   wiki_rt                  sets RT, a temporary directory for this run (made once, under
#                            $TMPDIR); the dispatcher removes it on exit
#
# Text (spec B.1 [RU-C3]): every reader strips a trailing CR, every writer writes LF, every
# write that a later session depends on is read back.
#   strip_cr [<file>]                 <file> or stdin, each line without a trailing CR, LF ends
#   utf8_cut <max-bytes>              stdin, cut to at most <max-bytes> BYTES, never inside a
#                                     UTF-8 sequence
#   cap_section <file> <cap> <hint>   <file> whole when it fits in <cap> bytes; else the most
#                                     whole lines that leave room for the marker, then
#                                     "[cut: +N lines - <hint>]" (an em dash), all within <cap>
#                                     bytes (the marker itself cut when even it does not fit)
#   write_lf <file>                   stdin to <file> with LF line ends, through a temporary file
#                                     in the same directory and a rename; an existing file's mode
#                                     is kept. 0 written; 1 failed (said why; <file> unchanged)
#   wiki_reread_check <file> <line>...
#                                     0 when every <line> is a whole line of <file> (CRs ignored);
#                                     else names each missing line on stderr and returns 1
#   write_verified <file> <line>...   write_lf, but only when every <line> is a whole line of the
#                                     new text; then <file> is read back and checked again.
#                                     0 written and verified; 1 not written (<file> unchanged) or
#                                     missing after the write (said which)
#
# Budgets (scripts/lib/sumela-context-budgets.tsv of WIKI_TOOL_ROOT, kinds wiki-output,
# wiki-page and wiki-record; the table's header documents them):
#   wiki_budgets_load                 reads the table once, and the consumer-owned
#                                     $WIKI_ROOT/.sumela/context-budgets.local.tsv when present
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
#   that nor '-') is ignored with a notice. Local rows of other kinds, or for keys the table
#   does not have, are not read here (lint's business).
#
# Notices:
#   wiki_notice <code> <text>         prints "sumela-wiki: notice: <text>" on stderr and records
#                                     "<code><TAB><text>" once (an identical line is not added
#                                     again) in <state dir>/wiki-notices, where <state dir> is the
#                                     developer's state directory for WIKI_ROOT
#                                     (scripts/lib/sumela-state.sh of WIKI_TOOL_ROOT). Without one
#                                     (no git, no library) the notice is only printed, and says so.
# -----------------------------------------------------------------------------

WIKI_TAB="$(printf '\t')"

wiki_err() { printf 'sumela-wiki: %s\n' "$*" >&2; }
usage_error() { wiki_err "$*"; exit 2; }
refuse() { wiki_err "$*"; exit 3; }
internal_error() { printf 'sumela-wiki: %s failed to run (%s)\n' "${WIKI_SUB:-sumela-wiki}" "$*" >&2; exit 1; }

RT=""
wiki_rt() {  # sets RT: this run's temporary directory (an explicit template: macOS mktemp ignores TMPDIR without one)
  [ -n "$RT" ] && [ -d "$RT" ] && return 0
  RT="$(mktemp -d "${TMPDIR:-/tmp}/sumela-wiki.XXXXXX")" && [ -n "$RT" ] && [ -d "$RT" ] ||
    internal_error "cannot create a temporary directory under ${TMPDIR:-/tmp}"
}

# wiki_norm_rel <path>: a leading ./ (any number), doubled slashes and a trailing / dropped
wiki_norm_rel() {
  local p="$1"
  while :; do case "$p" in ./*) p="${p#./}" ;; *) break ;; esac; done
  while :; do case "$p" in *//*) p="${p%%//*}/${p#*//}" ;; *) break ;; esac; done
  while :; do case "$p" in ?*/) p="${p%/}" ;; *) break ;; esac; done
  printf '%s' "$p"
}

# wiki_anchor [<dir>]: the install read, and where its wiki is. Exit 3 when there is none, or
# when WIKI_PATH or SUMELA_SUMMARIES_DIR leaves it.
wiki_anchor() {
  local d="${1:-}" p start parent rel
  [ -n "$d" ] || d="$PWD"
  [ -d "$d" ] || refuse "no such directory: $d"
  start="$(cd -- "$d" && pwd -P)" || refuse "cannot enter $d"
  p="$start"
  while [ ! -d "$p/.sumela" ]; do
    parent="${p%/*}"; [ -n "$parent" ] || parent=/
    [ "$parent" = "$p" ] && refuse "no SumelaOS install (.sumela/) at or above $start"
    p="$parent"
  done
  WIKI_ROOT="$p"
  rel="$(wiki_norm_rel "${WIKI_PATH:-docs/second-brain/wiki}")"
  case "/$rel/" in
    //|///|/./|*/../*) refuse "WIKI_PATH must name the wiki directory, not '${WIKI_PATH:-}'" ;;
  esac
  WIKI_REL="$rel"
  case "$rel" in /*|[A-Za-z]:/*) WIKI_DIR="$rel" ;; *) WIKI_DIR="$WIKI_ROOT/$rel" ;; esac
  rel="$(wiki_norm_rel "${SUMELA_SUMMARIES_DIR:-$WIKI_REL/session-summaries}")"
  case "/$rel/" in
    //|///|/./|*/../*) refuse "SUMELA_SUMMARIES_DIR must name the summaries directory, not '${SUMELA_SUMMARIES_DIR:-}'" ;;
  esac
  WIKI_SUMMARIES_REL="$rel"
  case "$rel" in /*|[A-Za-z]:/*) WIKI_SUMMARIES_DIR="$rel" ;; *) WIKI_SUMMARIES_DIR="$WIKI_ROOT/$rel" ;; esac
  WIKI_STATE="$WIKI_ROOT/.sumela/.wiki"
}

wiki_state_mkdir() {  # creates WIKI_STATE (the runtime state of this worktree); 1 when it cannot
  mkdir -p -- "$WIKI_STATE" || { wiki_err "cannot create $WIKI_STATE"; return 1; }
}

# --- Text: CRLF in, LF out, bounded output --------------------------------------------------

strip_cr() {  # strip_cr [<file>]: every line without a trailing CR; the last line LF-terminated
  LC_ALL=C awk '{ sub(/\r$/, ""); print }' ${1+"$1"}
}

utf8_cut() {  # utf8_cut <max-bytes>: stdin -> at most max bytes, never splitting a UTF-8 sequence
  LC_ALL=C awk -v max="$1" 'BEGIN { RS = "\001"; ORS = "" } { s = s $0 }
    END { if (length(s) <= max) { printf "%s", s; exit }
      t = substr(s, 1, max); i = max
      while (i > 0) { c = substr(t, i, 1); if (c < "\200" || c > "\277") break; i-- }
      if (i > 0) { c = substr(t, i, 1); need = (c >= "\360") ? 4 : (c >= "\340") ? 3 : (c >= "\300") ? 2 : 1
                   if (max - i + 1 < need) t = substr(t, 1, i - 1) }
      printf "%s", t }'
}

# Two fixes to the plan's text, each proven by t_cap_section_marker_within_cap (the plan's text
# fails it):
#   - a file that fits whole is printed whole, with no marker. The loop reserves room for a
#     marker after every line, so it cut a file within the cap (by up to one marker's size);
#   - total counts a last line without a final newline (wc -l does not), so the loop never
#     drops such a line without a marker.
# The loop itself is the plan's.
cap_section() {  # cap_section <file> <cap> <hint>: whole lines that fit, then "[cut: +N lines — <hint>]", all within <cap> BYTES
  local f="$1" cap="$2" hint="$3" total size kept=0 used=0 n m line
  read -r total size <<EOF
$(LC_ALL=C awk '{ b += length($0) + 1 } END { print NR, b + 0 }' "$f")
EOF
  if [ "$size" -le "$cap" ]; then LC_ALL=C awk '{ print }' "$f"; return 0; fi    # every line, as printed below
  while IFS= read -r line || [ -n "$line" ]; do
    n="$(printf '%s\n' "$line" | wc -c | tr -d ' ')"                      # bytes, not characters: "—" is 3 bytes
    m="$(printf '[cut: +%s lines — %s]\n' "$((total - kept - 1))" "$hint" | wc -c | tr -d ' ')"
    [ $((used + n + m)) -le "$cap" ] || break
    printf '%s\n' "$line"; used=$((used + n)); kept=$((kept + 1))
  done < "$f"
  if [ "$kept" -lt "$total" ]; then printf '[cut: +%s lines — %s]\n' "$((total - kept))" "$hint" | utf8_cut "$((cap - used))"; fi
  return 0
}

# --- Writes: LF only, temporary file and rename, read back -----------------------------------

_wiki_tmp_of() {  # <file> -> the temporary file beside it
  local dir base
  case "$1" in */*) dir="${1%/*}"; base="${1##*/}" ;; *) dir=.; base="$1" ;; esac
  [ -n "$dir" ] || dir=/
  printf '%s/.%s.sumela-tmp.%s' "$dir" "$base" "$$"
}

_wiki_write_tmp() {  # <file> <tmp>: stdin -> <tmp> with LF line ends, <file>'s mode when it exists
  local f="$1" tmp="$2" dir
  dir="${tmp%/*}"
  [ -d "$dir" ] || { wiki_err "cannot write $f: no directory $dir"; return 1; }
  if [ -f "$f" ]; then
    cp -p -- "$f" "$tmp" || { rm -f -- "$tmp"; wiki_err "cannot write $f: cannot create $tmp"; return 1; }
  fi
  if LC_ALL=C awk '{ sub(/\r$/, ""); print }' > "$tmp"; then return 0; fi
  rm -f -- "$tmp"; wiki_err "cannot write $f: writing $tmp failed"; return 1
}

write_lf() {  # write_lf <file>: stdin -> <file>, LF only, through a temporary file and a rename
  local f="$1" tmp
  tmp="$(_wiki_tmp_of "$f")"
  _wiki_write_tmp "$f" "$tmp" || return 1
  mv -f -- "$tmp" "$f" || { rm -f -- "$tmp"; wiki_err "cannot write $f: the rename failed"; return 1; }
}

_wiki_missing_lines() {  # <file> <line>...: prints each <line> that is not a whole line of <file> (CRs ignored)
  local f="$1"
  shift
  printf '%s\n' "$@" | LC_ALL=C awk '
    NR == FNR { sub(/\r$/, ""); if (!($0 in w)) { w[$0] = 1; order[++n] = $0 }; next }
    { sub(/\r$/, ""); if ($0 in w) got[$0] = 1 }
    END { for (i = 1; i <= n; i++) if (!(order[i] in got)) print order[i] }' - "$f"
}

wiki_reread_check() {  # wiki_reread_check <file> <line>...: every <line> a whole line of <file>, CRs ignored
  local f="$1" missing line
  shift
  [ -f "$f" ] || { wiki_err "$f is missing"; return 1; }
  [ $# -gt 0 ] || return 0
  missing="$(_wiki_missing_lines "$f" "$@")" || { wiki_err "cannot read $f"; return 1; }
  [ -z "$missing" ] && return 0
  while IFS= read -r line; do wiki_err "$f: a line is missing: $line"; done <<EOF
$missing
EOF
  return 1
}

write_verified() {  # write_verified <file> <line>...: write_lf, only when every <line> is in the new text; then read back
  local f="$1" tmp missing line
  shift
  tmp="$(_wiki_tmp_of "$f")"
  _wiki_write_tmp "$f" "$tmp" || return 1
  if [ $# -gt 0 ]; then
    missing="$(_wiki_missing_lines "$tmp" "$@")" || { rm -f -- "$tmp"; wiki_err "cannot write $f: cannot read $tmp back"; return 1; }
    if [ -n "$missing" ]; then
      rm -f -- "$tmp"
      while IFS= read -r line; do wiki_err "$f: the new text is missing a line: $line"; done <<EOF
$missing
EOF
      wiki_err "$f was not written"
      return 1
    fi
  fi
  mv -f -- "$tmp" "$f" || { rm -f -- "$tmp"; wiki_err "cannot write $f: the rename failed"; return 1; }
  wiki_reread_check "$f" "$@" || { wiki_err "$f was written, but reading it back misses a line (above)"; return 1; }
}

# --- Budgets ---------------------------------------------------------------------------------

WIKI_BUDGETS="" WIKI_BUDGETS_LOADED=false

wiki_budgets_load() {
  local tsv="$WIKI_TOOL_ROOT/scripts/lib/sumela-context-budgets.tsv" local_tsv out line
  [ "$WIKI_BUDGETS_LOADED" = true ] && return 0
  [ -f "$tsv" ] || internal_error "the budgets table is missing: $tsv"
  local_tsv="${WIKI_ROOT:+$WIKI_ROOT/.sumela/context-budgets.local.tsv}"
  [ -n "$local_tsv" ] && [ -f "$local_tsv" ] || local_tsv=/dev/null
  # One pass: rows "R<TAB>kind<TAB>key<TAB>bytes<TAB>lines<TAB>max_line", notices "N<TAB>code<TAB>text",
  # a defect of the framework's own table "E<TAB>reason".
  out="$(LC_ALL=C awk -F '\t' -v local_name=".sumela/context-budgets.local.tsv" '
    function num(v) { return v ~ /^(0|[1-9][0-9]*)$/ }
    function pin(v) { return v == "-" || num(v) }
    { sub(/\r$/, "") }
    /^#/ || /^[ \t]*$/ { next }
    $1 !~ /^wiki-/ { next }
    FNR == NR {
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
      N"$WIKI_TAB"*) line="${line#N"$WIKI_TAB"}"; wiki_notice "${line%%"$WIKI_TAB"*}" "${line#*"$WIKI_TAB"}" ;;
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

wiki_notice() {  # wiki_notice <code> <text>
  local code="$1" text="$2" lib="$WIKI_TOOL_ROOT/scripts/lib/sumela-state.sh" d=""
  if [ ! -f "$lib" ]; then
    wiki_err "notice: $text (not recorded: $lib is missing)"; return 0
  fi
  if ! command -v sumela_state_dir >/dev/null 2>&1; then
    # shellcheck source=/dev/null
    . "$lib" || { wiki_err "notice: $text (not recorded: $lib cannot be read)"; return 0; }
  fi
  if [ -z "${WIKI_ROOT:-}" ] || ! d="$(sumela_state_dir --create --root "$WIKI_ROOT")"; then
    wiki_err "notice: $text (not recorded: no state directory)"; return 0
  fi
  wiki_err "notice: $text"
  if [ -f "$d/wiki-notices" ] && LC_ALL=C grep -qxF -- "$code$WIKI_TAB$text" "$d/wiki-notices"; then return 0; fi
  printf '%s\t%s\n' "$code" "$text" | sumela_state_write --root "$WIKI_ROOT" --append wiki-notices ||
    wiki_err "the notice above was not recorded in $d/wiki-notices"
  return 0
}
