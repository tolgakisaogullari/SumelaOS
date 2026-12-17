# shellcheck shell=bash
# -----------------------------------------------------------------------------
# lib/wiki-entry.sh - sumela-wiki.sh entry (R1-18): bounded lookups in a register page, such as
# architecture-decisions or tech-debt-and-known-issues, never read whole (spec B.1, B.4) [RQ-22]
# [RT-08]. Sourced by the dispatcher. Twin: lib/wiki-entry.ps1 (a full twin: the same bytes on
# stdout and stderr, the same exit codes). Read-only. lib/wiki-lookup.sh holds the folding and the
# terms; --next-id reads every visible copy through lib/wiki-bases.sh's shared ref helpers.
#
#   entry <page> --list [--grep "<terms>"] [--open]
#   entry <page> --next-id [<PREFIX>]
#   entry <page> <ID>
#
# <page> names a page of the wiki: a path relative to the wiki directory, with or without .md
# (architecture-decisions, insights/2026-01-08-x.md); a leading "./" or the wiki's own path
# (docs/second-brain/wiki/...) is dropped, \ reads as / and // as /. It must stay inside the wiki: an
# absolute path, a ".." part, a control character, a link (the page or a directory on the way,
# resolved: the page's directory must lie in the wiki directory) or a page that is not a regular
# file is refused (exit 3).
#
# What an entry is (structure only):
#   - a heading, level 1 to 6, whose text starts with an ID: an uppercase ASCII letter, more
#     uppercase letters or digits, then "-" and a digit, then letters or digits, and more
#     "-<letters or digits>" parts (AD-12, TD-3, ADR-007, IMP-20260414-a3f8; AD-NN and AD-XX are
#     placeholders, not IDs), ended by the end of the text or a character that is not a letter,
#     digit or _. Its title is the rest of the heading, leading blanks, ":", "-", ".", ")", an
#     en or em dash and a middle dot dropped. It runs to the line before the next heading of
#     its level or a higher one, or the next entry heading, or the end of the page. This is the
#     shape the architecture-decisions template and _SCHEMA.md's decision page give
#     ("## AD-NN: <title>").
#   - outside any heading entry, a table row whose first cell (blanks and the markup ** __ `
#     ~~ [[ ]] dropped) is exactly an ID. Its title is the second cell; its Status is the cell
#     under the table's "Status" header, when the header row (the row above a |---| separator)
#     has one. The entry is that one row.
#   Headings inside frontmatter, fenced code or an HTML comment block are not headings (the
#   template's own "## AD-NN" example sits in a fence).
#   Status: the first line of a heading entry (fenced code and comments aside) that reads
#   "**Status:** <value>", "**Status**: <value>" or "Status: <value>" (S or s, after an
#   optional list bullet); the value without surrounding * _ ` and blanks, at most 60 B. A
#   standalone decision page (one entry) without such a line takes its frontmatter
#   decision_status. No value: the entry is in force, printed "(none — in force)", never "—":
#   pages written before v0.18 have no Status lines and are allow-by-default [RQ-22].
#
#   --list    one line per entry, in page order:
#                 L<line> · <ID> · <title, at most 120 B, "(no title)" when empty> · status: <value>
#             <line> is the physical line number of the heading or row (a first line holding
#             only a UTF-8 BOM counts). At most the entry-list budget (8,000 B); when cut, the
#             last line is "[cut: +N lines — narrow with --grep "<terms>" (several synonyms) or --open]".
#             --grep keeps the entries any of whose lines matches any term (lib/wiki-lookup.sh:
#             folded, at a word start). --open drops the entries whose status starts (ASCII case
#             ignored) with superseded, deprecated, resolved, closed, fixed, done, retired,
#             rejected, withdrawn, obsolete, wontfix or won't: every other entry, and every
#             entry without a status, is in force. With no entry it prints what an entry is;
#             with none left by --grep or --open, says so (exit 0 either way).
#   <ID>      every entry with that ID, verbatim (CRs dropped; a heading entry without its
#             trailing blank lines; a table entry with its table's header row and separator),
#             separated by one blank line, at most the entry-id budget (16,000 B), else cut with
#             "[cut: +N lines — read the rest in <path>]". IDs compare with ASCII letters
#             upper-cased and leading zeros of each all-digit part dropped (ad-3 finds AD-03).
#             More than one match prints them all and a notice, recorded as W10 (a duplicate ID),
#             naming their lines. No match: exit 3.
#   --next-id the next free ID: the highest number in use with the prefix, across every visible
#             copy of the page (lib/wiki-bases.sh wiki_all_copies: this checkout's worktrees,
#             then the bases and the refs merged into no base active within 30 days) [RT-08],
#             plus 1. In use counts every ID heading and ID table row of any copy, fenced or not,
#             and every "decision_id: <ID>" line: a number shown in an example is skipped too,
#             never reused. The prefix is <PREFIX> when given, else the prefix most of those IDs
#             carry (ties: the first seen), else the first placeholder such as AD-NN or AD-XX in
#             the page. The number keeps the digit count of the highest one (AD-09 -> AD-10),
#             two digits when the prefix has no ID yet (AD-01). Outside git, only this
#             checkout's file is read.
#
# Exit: 0 ok; 1 internal error (a git call failed reading the copies); 2 usage (no page, no or two
# modes, an unknown option, --grep or --open without --list, an ID or prefix that is not one,
# --grep holding no term); 3 refused, nothing printed on stdout (a page outside the wiki or
# missing, no entry with the ID, no prefix to number from).
# -----------------------------------------------------------------------------

. "$WIKI_TOOL_DIR/lib/wiki-lookup.sh" || internal_error "lib/wiki-lookup.sh cannot be read"
. "$WIKI_TOOL_DIR/lib/wiki-bases.sh" || internal_error "lib/wiki-bases.sh cannot be read"

_wiki_entry_usage='entry takes <page> --list [--grep "<terms>"] [--open], <page> --next-id [<PREFIX>] or <page> <ID>'

# The entry parser, shared by --list and <ID>: reads the lines of <f> and fills, per entry j,
# ES[j] (first line, physical), EE[j] (last line), EID[j], ETI[j] (title), EST[j] (status, "" when
# none), ET[j] ("h" heading, "t" table row), EH[j] and ESP[j] (a table row's header and separator
# line indexes, 0 when none); A[i] the lines, LN[i] their physical numbers, n their count.
_WIKI_AWK_ENTRY='
function is_id(s) { return s ~ /^[A-Z][A-Z0-9]*-[0-9][A-Za-z0-9]*(-[A-Za-z0-9]+)*$/ }
function lead_id(s) {
  if (!match(s, /^[A-Z][A-Z0-9]*-[0-9][A-Za-z0-9]*(-[A-Za-z0-9]+)*/)) return ""
  if (substr(s, RLENGTH + 1, 1) ~ /[A-Za-z0-9_]/) return ""
  return substr(s, 1, RLENGTH)
}
function strip_sep(s,   c) {
  while (s != "") {
    c = substr(s, 1, 1)
    if (c == " " || c == "\t" || c == ":" || c == "-" || c == "." || c == ")") { s = substr(s, 2); continue }
    if (substr(s, 1, 3) == "\342\200\224" || substr(s, 1, 3) == "\342\200\223") { s = substr(s, 4); continue }
    if (substr(s, 1, 2) == "\302\267") { s = substr(s, 3); continue }
    break
  }
  return s
}
function cell_clean(s) { gsub(/\*\*|__|`|~~|\[\[|\]\]/, "", s); return trim(s) }
function cells(s, C,   k) {
  s = trim(s); if (substr(s, 1, 1) == "|") s = substr(s, 2)
  if (substr(s, length(s), 1) == "|") s = substr(s, 1, length(s) - 1)
  k = split(s, C, "|")
  return k
}
function is_sep(s) { return s ~ /^[ \t]*\|?[ \t:|-]*-[ \t:|-]*$/ && index(s, "|") > 0 }
function status_of(s,   v) {
  STOK = 0
  sub(/^[ \t]*([-*+][ \t]+)?/, "", s)
  if (!(match(s, /^\*\*[Ss]tatus:?\*\*:?/) || match(s, /^__[Ss]tatus:?__:?/) || match(s, /^[Ss]tatus:/))) return ""
  STOK = 1
  v = trim(substr(s, RLENGTH + 1))
  gsub(/^[*_`]+|[*_`]+$/, "", v)
  return trim(v)
}
function close_entry(last) { if (cur) { EE[cur] = last; cur = 0 } }
function parse(f,   i, k, C, H, hk, s, id, v, tab, hdr, sepl, scol) {
  RD_NR = 0; n = 0
  while (rd_next(f)) { A[++n] = RD_LINE; LN[n] = RD_NR }
  if (RD_ERR) return 0
  doc_reset(); ne = 0; cur = 0; tab = 0; hdr = 0; sepl = 0; scol = 0; fmst = ""
  for (i = 1; i <= n; i++) {
    doc_line(A[i])
    if (DOC_KIND == "fm") { if (DOC_FMKEY == "decision_status" && fmst == "") fmst = DOC_FMVAL; continue }
    if (DOC_KIND == "heading") {
      tab = 0
      id = lead_id(DOC_TEXT)
      if (cur && (id != "" || DOC_LEVEL <= curlev)) close_entry(i - 1)
      if (id != "") {
        cur = ++ne; curlev = DOC_LEVEL; ES[ne] = i; EID[ne] = id; ET[ne] = "h"; EST[ne] = ""; EH[ne] = 0; ESP[ne] = 0
        ETI[ne] = strip_sep(substr(DOC_TEXT, length(id) + 1)); gotst[ne] = 0
      }
      continue
    }
    if (DOC_KIND != "text") { if (DOC_KIND != "fence" && DOC_KIND != "comment") tab = 0; continue }
    if (cur) {
      if (!gotst[cur]) { v = status_of(A[i]); if (STOK) { EST[cur] = v; gotst[cur] = 1 } }
      continue
    }
    s = A[i]
    if (s !~ /^[ \t]*\|/) { tab = 0; continue }
    if (is_sep(s)) {
      if (tab && i - 1 == last_pipe) { hdr = i - 1; sepl = i; scol = 0; hk = cells(A[i - 1], H); for (k = 1; k <= hk; k++) if (tolower(cell_clean(H[k])) == "status") { scol = k; break } }
      tab = 1; last_pipe = i; continue
    }
    if (!tab) { tab = 1; hdr = 0; sepl = 0; scol = 0 }
    last_pipe = i
    k = cells(s, C)
    id = cell_clean(C[1])
    if (!is_id(id)) continue
    ne++; ES[ne] = i; EE[ne] = i; EID[ne] = id; ET[ne] = "t"; EH[ne] = hdr; ESP[ne] = sepl
    ETI[ne] = (k >= 2) ? cell_clean(C[2]) : ""
    v = (scol && scol <= k) ? cell_clean(C[scol]) : ""
    gsub(/^[*_`]+|[*_`]+$/, "", v); EST[ne] = trim(v)
  }
  close_entry(n)
  for (k = 1; k <= ne; k++) if (ET[k] == "h") while (EE[k] > ES[k] && A[EE[k]] ~ /^[ \t]*$/) EE[k]--
  if (ne == 1 && EST[1] == "" && fmst != "") EST[1] = fmst
  return 1
}
function idnorm(s,   P, k, i, out, p) {
  s = toupper(s); k = split(s, P, "-"); out = ""
  for (i = 1; i <= k; i++) {
    p = P[i]
    if (p ~ /^[0-9]+$/) { sub(/^0+/, "", p); if (p == "") p = "0" }
    out = out (i > 1 ? "-" : "") p
  }
  return out
}
'

wiki_entry_main() {
  local page="" mode="" id="" grep="" have_grep=false open=false prefix="" rel f d wd cap terms=""
  [ $# -gt 0 ] || usage_error "$_wiki_entry_usage"
  case "$1" in -*) usage_error "$_wiki_entry_usage (the page comes first)" ;; esac
  page="$1"; shift
  while [ $# -gt 0 ]; do
    case "$1" in
      --list|--next-id)
        [ -z "$mode" ] || usage_error "entry: one of --list, --next-id or an ID, not two"
        mode="${1#--}"; shift
        if [ "$mode" = next-id ] && [ $# -gt 0 ]; then
          case "$1" in -*) ;; *) prefix="$1"; shift
            printf '%s' "$prefix" | LC_ALL=C grep -Eq '^[A-Z][A-Z0-9]*$' ||
              usage_error "entry: --next-id takes an ID prefix such as AD, not '$(wiki_safe "$prefix")'" ;;
          esac
        fi ;;
      --grep)
        [ "$have_grep" = false ] || usage_error "entry: --grep is given twice"
        [ $# -ge 2 ] || usage_error "entry: --grep needs terms"
        have_grep=true; grep="$2"; shift 2 ;;
      --open)
        [ "$open" = false ] || usage_error "entry: --open is given twice"
        open=true; shift ;;
      -*) usage_error "entry: unknown option '$(wiki_safe "$1")' ($_wiki_entry_usage)" ;;
      *)
        [ -z "$mode" ] || usage_error "entry: one of --list, --next-id or an ID, not two"
        mode=id; id="$1"; shift
        printf '%s' "$id" | LC_ALL=C grep -Eq '^[A-Za-z][A-Za-z0-9]*-[0-9][A-Za-z0-9]*(-[A-Za-z0-9]+)*$' ||
          usage_error "entry: '$(wiki_safe "$id")' is not an entry ID such as AD-12; find entries with entry <page> --list --grep \"<terms>\"" ;;
    esac
  done
  [ -n "$mode" ] || usage_error "$_wiki_entry_usage"
  if [ "$mode" != list ] && { [ "$have_grep" = true ] || [ "$open" = true ]; }; then
    usage_error "entry: --grep and --open go with --list"
  fi
  if [ "$have_grep" = true ]; then
    wiki_lookup_terms terms "$grep"
    [ -n "$terms" ] || usage_error "entry: --grep '$(wiki_safe "$grep")' holds no term"
  fi
  # The page: inside the wiki, a regular file.
  rel="${page//\\//}"
  while :; do case "$rel" in ./*) rel="${rel#./}" ;; *) break ;; esac; done
  while :; do case "$rel" in *//*) rel="${rel%%//*}/${rel#*//}" ;; *) break ;; esac; done
  case "$rel" in "$WIKI_REL"/*) rel="${rel#"$WIKI_REL"/}" ;; esac
  case "/$rel/" in
    //|*/../*|*/./*) refuse "entry: '$(wiki_safe "$page")' does not name a page inside the wiki" ;;
  esac
  case "$rel" in
    /*|[A-Za-z]:*|*[[:cntrl:]]*) refuse "entry: '$(wiki_safe "$page")' does not name a page inside the wiki" ;;
  esac
  case "$rel" in *.md) ;; *) rel="$rel.md" ;; esac
  f="$WIKI_DIR/$rel"
  if ! wiki_regular_file "$f"; then
    refuse "entry: no page $(wiki_safe "$rel") in $(wiki_safe "$WIKI_REL") (WIKI_PATH), or it is not a regular file"
  fi
  wd="$(cd -P -- "$WIKI_DIR" && pwd -P)" && d="$(cd -P -- "${f%/*}" && pwd -P)" ||
    internal_error "cannot resolve the directory of $(wiki_safe "$rel")"
  case "$d/" in "$wd"/*) ;; *) refuse "entry: '$(wiki_safe "$page")' leads out of the wiki through a link" ;; esac
  wiki_rt
  wiki_lookup_fold_file
  case "$mode" in
    list) _wiki_entry_list "$f" "$rel" "$page" "$terms" "$open" "$grep" ;;
    id) _wiki_entry_id "$f" "$rel" "$id" ;;
    next-id) _wiki_entry_next "$f" "$rel" "$prefix" ;;
  esac
}

_wiki_entry_list() {  # <file> <rel> <page as given> <terms> <open> <grep as given>
  local cap hint
  wiki_budget cap wiki-output entry-list
  WIKI_TERMS="$4" WIKI_A_f="$1" WIKI_A_rel="$2" WIKI_A_fold_file="$WIKI_FOLD_FILE" LC_ALL=C awk -v open="$5" \
    'BEGIN { f = ENVIRON["WIKI_A_f"]; rel = ENVIRON["WIKI_A_rel"]; fold_file = ENVIRON["WIKI_A_fold_file"] }'"$_WIKI_AWK_LOOKUP$_WIKI_AWK_DOC$_WIKI_AWK_ENTRY"'
    function closed(s) {
      s = tolower(s)
      return s ~ /^(superseded|deprecated|resolved|closed|fixed|done|retired|rejected|withdrawn|obsolete|wontfix|won\047t)/
    }
    BEGIN {
      if (!parse(f)) exit 2
      nt = split(ENVIRON["WIKI_TERMS"], T, "\n")
      if (nt) fold_load(fold_file)
      if (ne == 0) {
        print "no entries in " clean(rel) ": an entry is a heading \"## <ID>: <title>\" (an ID such as AD-12 or TD-3) or a table row whose first cell is an ID"
        exit
      }
      shown = 0
      for (j = 1; j <= ne; j++) {
        if (open == "true" && closed(EST[j])) continue
        if (nt) {
          ok = 0
          for (i = ES[j]; i <= EE[j] && !ok; i++) { s = fold(A[i]); for (t = 1; t <= nt && !ok; t++) if (term_hit(s, T[t])) ok = 1 }
          if (!ok) continue
        }
        ti = cut(clean(ETI[j]), 120); if (ti == "") ti = "(no title)"
        st = cut(clean(EST[j]), 60); if (st == "") st = "(none \342\200\224 in force)"
        print "L" LN[ES[j]] " \302\267 " clean(EID[j]) " \302\267 " ti " \302\267 status: " st
        shown++
      }
      if (!shown) print "no entry in " clean(rel) " is left by " ((nt && open == "true") ? "--grep and --open" : nt ? "--grep" : "--open") " (" ne " entr" (ne == 1 ? "y" : "ies") " in all)"
    }' > "$RT/entry.out" || internal_error "cannot read $(wiki_safe "$2")"
  if [ -n "$6" ]; then hint="narrow with --grep \"$(wiki_safe "$6")\" (more terms) or --open"
  else hint='narrow with --grep "<terms>" (several synonyms) or --open'; fi
  cap_section "$RT/entry.out" "$cap" "$hint" || internal_error "cannot print the entries"
}

_wiki_entry_id() {  # <file> <rel> <ID as given>
  local cap out n
  wiki_budget cap wiki-output entry-id
  out="$(WIKI_ID="$3" WIKI_A_f="$1" WIKI_A_out="$RT/entry.out" LC_ALL=C awk 'BEGIN { f = ENVIRON["WIKI_A_f"]; out = ENVIRON["WIKI_A_out"] }'"$_WIKI_AWK_LOOKUP$_WIKI_AWK_DOC$_WIKI_AWK_ENTRY"'
    BEGIN {
      if (!parse(f)) exit 2
      want = idnorm(ENVIRON["WIKI_ID"]); m = 0; lines = ""
      for (j = 1; j <= ne; j++) {
        if (idnorm(EID[j]) != want) continue
        if (m++) print "" > out
        if (ET[j] == "t") { if (EH[j]) print A[EH[j]] > out; if (ESP[j]) print A[ESP[j]] > out }
        for (i = ES[j]; i <= EE[j]; i++) print A[i] > out
        lines = lines (lines == "" ? "" : ", ") "L" LN[ES[j]]
        id = EID[j]
      }
      close(out)
      printf "%d\t%s\t%s", m, id, lines
    }')" || internal_error "cannot read $(wiki_safe "$2")"
  n="${out%%"$WIKI_TAB"*}"
  [ "$n" -gt 0 ] || refuse "entry: no entry $(wiki_safe "$3") in $(wiki_safe "$2"); entry ${2%.md} --list lists them"
  cap_section "$RT/entry.out" "$cap" "read the rest in $(wiki_safe "$(wiki_lookup_key "$1")")" || internal_error "cannot print the entry"
  if [ "$n" -gt 1 ]; then
    out="${out#*"$WIKI_TAB"}"
    wiki_notice W10 "W10 duplicate ID: $(wiki_safe "$2") holds $n entries with the ID $(wiki_safe "${out%%"$WIKI_TAB"*}") (${out#*"$WIKI_TAB"}); all are printed above. Give the newer one the next free ID (entry ${2%.md} --next-id)"
  fi
  return 0
}

_wiki_entry_next() {  # <file> <rel> <prefix or "">
  local res
  if wiki_work_tree && [ -n "$WIKI_TOP_REL" ]; then
    wiki_all_copies "$2" > "$RT/entry.copies" || internal_error "cannot read the copies of $(wiki_safe "$2") on the visible refs"
  else
    strip_cr "$1" > "$RT/entry.copies" || internal_error "cannot read $(wiki_safe "$2")"
  fi
  res="$(WIKI_A_f="$RT/entry.copies" LC_ALL=C awk -v want="$3" 'BEGIN { f = ENVIRON["WIKI_A_f"] }'"$_WIKI_AWK_LOOKUP$_WIKI_AWK_ENTRY"'
    function take(id,   p, num) {
      if (!match(id, /-[0-9]+/)) return
      p = substr(id, 1, RSTART - 1); num = substr(id, RSTART + 1, RLENGTH - 1)
      if (!(p in CNT)) ORD[++np] = p
      CNT[p]++
      if (!(p in MAX) || num + 0 > MAX[p] + 0) { MAX[p] = num + 0; WID[p] = length(num) }
    }
    BEGIN {
      RD_NR = 0
      while (rd_next(f)) {
        s = RD_LINE
        id = ""
        if (match(s, /^#+[ \t]/) && RLENGTH <= 7) id = lead_id(trim(substr(s, RLENGTH + 1)))
        else if (s ~ /^[ \t]*\|/) { k = cells(s, C); id = cell_clean(C[1]); if (!is_id(id)) id = "" }
        else if (match(s, /^decision_id:[ \t]*/)) { id = trim(substr(s, RLENGTH + 1)); gsub(/^["\047]|["\047]$/, "", id); if (!is_id(id)) id = "" }
        if (id != "") { take(id); continue }
        if (ph == "" && match(s, /[A-Z][A-Z0-9]*-(NN|XX)/)) { ph = substr(s, RSTART, RLENGTH); sub(/-(NN|XX)$/, "", ph) }
      }
      if (RD_ERR) exit 2
      p = want
      if (p == "") { best = 0; for (i = 1; i <= np; i++) if (CNT[ORD[i]] > best) { best = CNT[ORD[i]]; p = ORD[i] } }
      if (p == "") p = ph
      if (p == "") { print "-"; exit }
      if (p in MAX) { num = MAX[p] + 1; w = WID[p] } else { num = 1; w = 2 }
      num = num ""
      while (length(num) < w) num = "0" num
      print p "-" num
    }')" || internal_error "cannot read the copies of $(wiki_safe "$2")"
  [ "$res" != - ] || refuse "entry: $(wiki_safe "$2") holds no entry ID to number from; name the prefix: entry ${2%.md} --next-id AD"
  printf '%s\n' "$res"
}
