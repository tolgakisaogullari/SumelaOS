# shellcheck shell=bash
# -----------------------------------------------------------------------------
# lib/wiki-entry.sh - sumela-wiki.sh entry (R1-18): bounded lookups in a register page, such as
# architecture-decisions or tech-debt-and-known-issues, never read whole (spec B.1, B.4) [RQ-22]
# [RT-08]. Sourced by the dispatcher. Twin: lib/wiki-entry.ps1 (a full twin: the same bytes on
# stdout and stderr, the same exit codes). Read-only. lib/wiki-lookup.sh holds the folding, the
# terms and the line structure (frontmatter, fences, comments, ATX and setext headings, the recall
# re-parse); --next-id reads every visible copy through lib/wiki-bases.sh's shared ref helpers.
#
#   entry <page> --list [--grep "<terms>"] [--open]
#   entry <page> --next-id [<PREFIX>]
#   entry <page> <ID>
#
# <page> names a page of the wiki: a path relative to the wiki directory, with or without .md
# (architecture-decisions, insights/2026-01-08-x.md); a leading "./" or the wiki's own path
# (docs/second-brain/wiki/...) is dropped, \ reads as / and // as /. An absolute path is taken
# when it resolves inside the wiki directory [R1-18 review]. It must stay inside the wiki: a ".."
# or "." part, a control character, a link (the page or a directory on the way, resolved: the
# page's directory must lie in the wiki directory) or a page that is not a regular file is refused
# (exit 3).
#
# What an entry is (structure only; recall first [R1-18 review]):
#   An ID: an uppercase ASCII letter, more uppercase letters or digits, then "-" and a digit, then
#   letters or digits, and more "-<letters or digits>" parts (AD-12, TD-3, ADR-007,
#   IMP-20260414-a3f8; AD-NN and AD-XX are placeholders, not IDs), ended by the end of the text
#   or a character that is not a letter, digit or _. Markup before it (** __ ~~ ` [, any number)
#   is dropped first: "## **AD-02**: x", "## ~~AD-03: x~~" and "## [AD-04] x" are entries, and a
#   markdown link around the ID ("[TD-07](#td-07) x") drops its target from the title [R1-18
#   review 2]. An ID followed by "." and a digit (### AD-12.1 ...) names a part of AD-12, not an
#   entry.
#   - a heading (ATX, up to three spaces of indent, or setext) whose text starts with an ID. Its
#     title is the rest: the markup's closers (when there was markup), then blanks, ":", "-", ".",
#     ")", an en or em dash and a middle dot dropped at the start, and the closers again at the
#     end. It runs to the line before the next heading of its level or a higher one, or the next
#     entry heading, or the end of the page. This is the shape the architecture-decisions
#     template and _SCHEMA.md's decision page give ("## AD-NN: <title>"). A setext heading
#     without an ID (often a line right above a "---" separator) is read as text: it never ends
#     an entry, and it can be the entry's Status line [R1-18 review 2].
#   - outside any heading entry, a bullet register line: a list item ("- ", "* ", "+ ", "1. " or
#     "1) ", any indent, after an optional task box "[ ]" or "[x]") whose text starts with an ID
#     ("- **TD-01** — <title>", "- [ ] TD-08 ...", "1. TD-06 ..."). Its title is the rest of the
#     line, as for a heading. An ID item nested under another is an entry of its own; any other
#     line that starts with a blank (a nested "  - **Status:** x", a continued paragraph) belongs
#     to the innermost open item indented less than it (a tab counts four), and extends that
#     item and the items it is nested in; a blank or unindented line ends them all [R1-18
#     review 2].
#   - outside any heading entry, a table row whose ID cell (blanks and the markup ** __ ` ~~
#     [[ ]] dropped) is exactly an ID. The ID cell is the one under the table's "ID" header when
#     the header row (the row above a |---| separator) has one, else the first; the title is
#     the cell under "Title", else the cell after the ID; the Status the cell under "Status"
#     (headers compared with ASCII case ignored). "\|" is a pipe inside a cell, not a column
#     break. The entry is that one row.
#   A table row or bullet line whose ID a heading entry of the page also has is a summary of that
#   entry, not one of its own (no false duplicate) [R1-18 review].
#   Headings inside frontmatter, fenced code or an HTML comment block are not headings (the
#   template's own "## AD-NN" example sits in a fence).
#   Status: the first line of a heading or bullet entry (fenced code and comments aside) that
#   reads "**Status:** <value>", "**Status**: <value>" or "Status: <value>" (S or s, after an
#   optional list bullet), wherever it stands in the entry; the value without surrounding * _ `
#   and blanks, at most 60 B. A standalone decision page (one entry) without such a line takes its
#   frontmatter decision_status. No value: the entry is in force, printed "(none — in force)",
#   never "—": pages written before v0.18 have no Status lines and are allow-by-default [RQ-22].
#
#   --list    one line per entry, in page order:
#                 L<line> · <ID> · <title, at most 120 B, "(no title)" when empty> · status: <value>
#             <line> is the physical line number of the heading, line or row (a first line
#             holding only a UTF-8 BOM counts). At most the entry-list budget (8,000 B); when cut,
#             the last line is "[cut: +N lines — narrow with --grep "<terms>" (several synonyms) or --open]".
#             --grep keeps the entries any of whose lines matches any term (lib/wiki-lookup.sh:
#             folded, at a word start). When what --grep keeps is over the budget, the lines are
#             ordered best match first before the cut, so the entries cut are the weakest matches,
#             not the last of the page; ties stay in page order, and the marker says "best matches
#             first" [R1-33]. The score is search's: the sum of the matched terms' IDF weights in
#             hundredths, over the page's entries, twice for a term on the entry's first line.
#             A list within the budget stays in page order. --open drops an entry only when its status is closed:
#             it starts (ASCII case ignored) with superseded, deprecated, resolved, closed, fixed,
#             done, retired, rejected, withdrawn, obsolete, wontfix or won't, as a whole word, and
#             holds no "part" (in part, partly, partially) [R1-18 review]: every other entry, and
#             every entry without a status, is in force. With no entry it prints what an entry
#             is; with none left by --grep or --open, says so (exit 0 either way).
#   <ID>      every entry with that ID, verbatim (CRs dropped; a heading entry without its
#             trailing blank lines; a table entry with its table's header row and separator),
#             separated by one blank line, at most the entry-id budget (16,000 B), else cut with
#             "[cut: +N lines — read the rest in <path>]". IDs compare with ASCII letters
#             upper-cased and leading zeros of each all-digit part dropped (ad-3 finds AD-03).
#             More than one match prints them all and a notice, recorded as W10 (a duplicate ID),
#             naming their lines. No match: exit 3.
#   --next-id the next free ID: the highest number in use with the prefix, across every visible
#             copy of the page, plus 1 [RT-08]. The copies are wiki_all_copies --distinct --all
#             (lib/wiki-bases.sh): this checkout's worktrees, the bases and EVERY ref merged into
#             no base (no date cut, no cap), each distinct blob read once. The prefix is <PREFIX>
#             when given, else the prefix most of the page's IDs carry (entries as above,
#             fenced or not, and "decision_id: <ID>" lines; ties: the first seen), else the first
#             placeholder such as AD-NN or AD-XX in the page; never a token in prose (UTF-8,
#             ISO-8601, RFC-2119): with neither, exit 3 and name the prefix [R1-18 review 2].
#             Then "in use" is every token
#             <PREFIX>-<digits> on any line of any copy, the prefix in any case, not preceded by a
#             letter, digit or _ [R1-18 review]: an ID in a heading with markup or indent, a
#             bullet, a lowercase heading on another branch, a cross-reference: a number skipped
#             is harmless, a number reused is the bug. A number longer than 15 digits is not
#             counted. The result keeps the digit count of the highest one (AD-09 -> AD-10), two
#             digits when the prefix has no number yet (AD-01).
#             Without git: when the install's work tree cannot be read while a .git exists at or
#             above it (git missing, refused: "dubious ownership"), exit 1 after git's message; in
#             no repository at all, this checkout's file alone is read, with a notice saying so.
#
# Exit: 0 ok; 1 internal error (a git call failed reading the copies, or git cannot read the
# repository the install is in); 2 usage (no page, no or two modes, an unknown option, --grep or
# --open without --list, an ID or prefix that is not one, --grep holding no term); 3 refused,
# nothing printed on stdout (a page outside the wiki or missing, no entry with the ID, no prefix
# to number from).
# -----------------------------------------------------------------------------

. "$WIKI_TOOL_DIR/lib/wiki-lookup.sh" || internal_error "lib/wiki-lookup.sh cannot be read"
. "$WIKI_TOOL_DIR/lib/wiki-bases.sh" || internal_error "lib/wiki-bases.sh cannot be read"

_wiki_entry_usage='entry takes <page> --list [--grep "<terms>"] [--open], <page> --next-id [<PREFIX>] or <page> <ID>'

# The entry parser, shared by --list, <ID> and --next-id: parse(f) reads the lines of <f> into
# A[1..n] (lib/wiki-lookup.sh rd_all and doc_parse) and fills, per entry j, ES[j] and EE[j] (its
# first and last line index), EID[j], ETI[j] (title), EST[j] (status, "" when none), ET[j] ("h"
# heading, "b" bullet line, "t" table row), EH[j] and ESP[j] (a table row's header and separator
# line indexes, 0 when none); ne the count. LN[i] is line i's physical number.
_WIKI_AWK_ENTRY='
function is_id(s) { return s ~ /^[A-Z][A-Z0-9]*-[0-9][A-Za-z0-9]*(-[A-Za-z0-9]+)*$/ }
function lead_markup(s,   c) {
  LEADMK = 0
  while (s != "") {
    c = substr(s, 1, 2)
    if (c == "**" || c == "__" || c == "~~") { s = substr(s, 3); LEADMK = 1; continue }
    c = substr(s, 1, 1)
    if (c == "`" || c == "[") { s = substr(s, 2); LEADMK = 1; continue }
    break
  }
  return s
}
function lead_id(s,   t, c, d) {
  LID_REST = ""
  t = lead_markup(s)
  if (!match(t, /^[A-Z][A-Z0-9]*-[0-9][A-Za-z0-9]*(-[A-Za-z0-9]+)*/)) return ""
  c = substr(t, RLENGTH + 1, 1); d = substr(t, RLENGTH + 2, 1)
  if (c ~ /[A-Za-z0-9_]/) return ""
  if (c == "." && d ~ /[0-9]/) return ""
  LID_REST = substr(t, RLENGTH + 1)
  return substr(t, 1, RLENGTH)
}
function closers(s,   c) {
  while (s != "") {
    c = substr(s, 1, 2)
    if (c == "**" || c == "__" || c == "~~") { s = substr(s, 3); continue }
    c = substr(s, 1, 1)
    if (c == "`" || c == "]") { s = substr(s, 2); continue }
    break
  }
  return s
}
function tail_closers(s,   c) {
  while (s != "") {
    c = substr(s, length(s) - 1)
    if (c == "**" || c == "__" || c == "~~") { s = substr(s, 1, length(s) - 2); continue }
    c = substr(s, length(s))
    if (c == "`" || c == "]") { s = substr(s, 1, length(s) - 1); continue }
    break
  }
  return s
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
function title_of(r,   mk, j) {
  mk = LEADMK
  if (mk && substr(r, 1, 2) == "](") { j = index(r, ")"); r = j ? substr(r, j + 1) : substr(r, 3) }   # [ID](target): the target dropped
  if (mk) r = closers(r)
  r = strip_sep(r)
  if (mk) r = tail_closers(trim(r))
  return trim(r)
}
function cell_clean(s) { gsub(/\*\*|__|`|~~|\[\[|\]\]/, "", s); return trim(s) }
function cells(s, C,   k, i) {
  s = trim(s); if (substr(s, 1, 1) == "|") s = substr(s, 2)
  if (substr(s, length(s), 1) == "|" && substr(s, length(s) - 1, 1) != "\\") s = substr(s, 1, length(s) - 1)
  gsub(/\\\|/, "\001", s)
  k = split(s, C, "|")
  for (i = 1; i <= k; i++) gsub(/\001/, "|", C[i])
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
function idnorm(s,   P, k, i, out, p) {
  s = toupper(s); k = split(s, P, "-"); out = ""
  for (i = 1; i <= k; i++) {
    p = P[i]
    if (p ~ /^[0-9]+$/) { sub(/^0+/, "", p); if (p == "") p = "0" }
    out = out (i > 1 ? "-" : "") p
  }
  return out
}
# bullet_text(s): the text of a list item ("-", "*", "+" or "1." / "1)", any indent) after its
# marker and a task box ("[ ]", "[x]"); ISBUL says whether s is a list item at all
function bullet_text(s,   t) {
  ISBUL = 0
  if (!match(s, /^[ \t]*([-*+]|[0-9]+[.)])[ \t]+/)) return ""
  ISBUL = 1; t = substr(s, RLENGTH + 1)
  if (match(t, /^\[[ xX]\][ \t]+/)) t = substr(t, RLENGTH + 1)
  return t
}
function indent_of(s,   i, c, k) {
  k = 0
  for (i = 1; i <= length(s); i++) { c = substr(s, i, 1); if (c == " ") k++; else if (c == "\t") k += 4; else break }
  return k
}
function add_entry(i, id, kind, title, hdr, sepl) {
  ne++; ES[ne] = i; EE[ne] = i; EID[ne] = id; ET[ne] = kind; ETI[ne] = title; EST[ne] = ""; EH[ne] = hdr; ESP[ne] = sepl; GOTST[ne] = 0
  return ne
}
function parse(f,   i, j, k, C, H, hk, hn, s, bt, id, v, kd, tab, hdr, sepl, scol, icol, tcol, ic, cur, curlev, nb, BST, BIND, lastpipe, fmst, HID, m) {
  n = rd_all(f)
  if (RD_ERR) return 0
  doc_parse(n)
  ne = 0; cur = 0; nb = 0; tab = 0; hdr = 0; sepl = 0; scol = 0; icol = 0; tcol = 0; lastpipe = -1; fmst = ""
  for (i = 1; i <= n; i++) {
    kd = K[i]
    if (kd == "fm") { if (FK[i] == "decision_status" && fmst == "") fmst = FV[i]; continue }
    # A setext heading without an ID (often a line above a "---" separator) is read as text:
    # it never ends an entry, and it can be the Status line of the entry [R1-18 review 2].
    if (kd == "heading" && K[i + 1] == "setext" && lead_id(TX[i]) == "") kd = "text"
    if (kd == "heading") {
      tab = 0; nb = 0
      id = lead_id(TX[i])
      if (cur && (id != "" || LV[i] <= curlev)) { EE[cur] = i - 1; cur = 0 }
      if (id != "") { cur = add_entry(i, id, "h", title_of(LID_REST), 0, 0); curlev = LV[i] }
      continue
    }
    if (kd == "setext") continue
    if (kd != "text") { if (kd != "fence" && kd != "comment") { tab = 0; nb = 0 }; continue }
    if (cur) { if (!GOTST[cur]) { v = status_of(A[i]); if (STOK) { EST[cur] = v; GOTST[cur] = 1 } }; continue }
    s = A[i]
    # Bullet register lines. An ID item, at any indent, is an entry of its own (a nested one too);
    # an indented line belongs to the innermost open item indented less than it [R1-18 review 2].
    bt = bullet_text(s)
    if (ISBUL && (id = lead_id(bt)) != "") {
      k = indent_of(s)
      while (nb > 0 && BIND[nb] >= k) nb--
      m = add_entry(i, id, "b", title_of(LID_REST), 0, 0)
      BST[++nb] = m; BIND[nb] = k; tab = 0
      continue
    }
    if (nb > 0 && s ~ /^[ \t]/) {
      k = indent_of(s)
      while (nb > 0 && BIND[nb] >= k) nb--
      if (nb > 0) {
        for (j = 1; j <= nb; j++) EE[BST[j]] = i
        if (!GOTST[BST[nb]]) { v = status_of(s); if (STOK) { EST[BST[nb]] = v; GOTST[BST[nb]] = 1 } }
        continue
      }
    }
    nb = 0
    if (ISBUL) { tab = 0; continue }
    if (s !~ /^[ \t]*\|/) { tab = 0; continue }
    if (is_sep(s)) {
      if (tab && i - 1 == lastpipe) {
        hdr = i - 1; sepl = i; scol = 0; icol = 0; tcol = 0; hk = cells(A[i - 1], H)
        for (k = 1; k <= hk; k++) {
          hn = tolower(cell_clean(H[k]))
          if (hn == "status" && !scol) scol = k
          if (hn == "id" && !icol) icol = k
          if (hn == "title" && !tcol) tcol = k
        }
      }
      tab = 1; lastpipe = i; continue
    }
    if (!tab) { tab = 1; hdr = 0; sepl = 0; scol = 0; icol = 0; tcol = 0 }
    lastpipe = i
    k = cells(s, C)
    ic = icol ? icol : 1
    id = (ic <= k) ? cell_clean(C[ic]) : ""
    if (!is_id(id)) continue
    v = tcol ? tcol : ic + 1
    m = add_entry(i, id, "t", (v <= k) ? cell_clean(C[v]) : "", hdr, sepl)
    v = (scol && scol <= k) ? cell_clean(C[scol]) : ""
    gsub(/^[*_`]+|[*_`]+$/, "", v); EST[m] = trim(v)
  }
  if (cur) EE[cur] = n
  for (k = 1; k <= ne; k++) if (ET[k] == "h") while (EE[k] > ES[k] && A[EE[k]] ~ /^[ \t]*$/) EE[k]--
  # A table row or bullet line whose ID a heading entry has is a summary of that entry.
  for (k = 1; k <= ne; k++) if (ET[k] == "h") HID[idnorm(EID[k])] = 1
  m = 0
  for (k = 1; k <= ne; k++) {
    if (ET[k] != "h" && (idnorm(EID[k]) in HID)) continue
    m++; ES[m] = ES[k]; EE[m] = EE[k]; EID[m] = EID[k]; ET[m] = ET[k]; ETI[m] = ETI[k]; EST[m] = EST[k]; EH[m] = EH[k]; ESP[m] = ESP[k]
  }
  ne = m
  if (ne == 1 && EST[1] == "" && fmst != "") EST[1] = fmst
  return 1
}
'

# _wiki_entry_rx <text> <ERE>: 0 when the whole text matches (one test on the whole string, never
# line by line: "AD\nX" is no prefix) [R1-18 review]
_wiki_entry_rx() { WIKI_V="$1" WIKI_RX="$2" LC_ALL=C awk -v BINMODE=3 'BEGIN { exit !(ENVIRON["WIKI_V"] ~ ENVIRON["WIKI_RX"]) }'; }

wiki_entry_main() {
  local page="" mode="" id="" grep="" have_grep=false open=false prefix="" rel f d wd p pd terms=""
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
            _wiki_entry_rx "$prefix" '^[A-Z][A-Z0-9]*$' ||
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
        _wiki_entry_rx "$id" '^[A-Za-z][A-Za-z0-9]*-[0-9][A-Za-z0-9]*(-[A-Za-z0-9]+)*$' ||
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
  case "$rel" in *[[:cntrl:]]*) refuse "entry: '$(wiki_safe "$page")' does not name a page inside the wiki" ;; esac
  wd="$(cd -P -- "$WIKI_DIR" 2>/dev/null && pwd "$WIKI_PWD")" || wd=""
  case "$rel" in
    /*|[A-Za-z]:/*)
      # An absolute path: taken when its directory resolves inside the wiki directory.
      p="$rel"; case "$p" in *.md) ;; *) p="$p.md" ;; esac
      pd="$(cd -P -- "${p%/*}/" 2>/dev/null && pwd "$WIKI_PWD")" || pd=""
      [ -n "$wd" ] && [ -n "$pd" ] || refuse "entry: '$(wiki_safe "$page")' does not name a page inside the wiki"
      case "$pd/" in
        "$wd"/) rel="${p##*/}" ;;
        "$wd"/*) rel="${pd#"$wd"/}/${p##*/}" ;;
        *) refuse "entry: '$(wiki_safe "$page")' does not name a page inside the wiki" ;;
      esac ;;
  esac
  while :; do case "$rel" in ./*) rel="${rel#./}" ;; *) break ;; esac; done
  while :; do case "$rel" in *//*) rel="${rel%%//*}/${rel#*//}" ;; *) break ;; esac; done
  case "$rel" in "$WIKI_REL"/*) rel="${rel#"$WIKI_REL"/}" ;; esac
  case "/$rel/" in
    //|*/../*|*/./*) refuse "entry: '$(wiki_safe "$page")' does not name a page inside the wiki" ;;
  esac
  case "$rel" in
    /*|[A-Za-z]:*) refuse "entry: '$(wiki_safe "$page")' does not name a page inside the wiki" ;;
  esac
  case "$rel" in *.md) ;; *) rel="$rel.md" ;; esac
  f="$WIKI_DIR/$rel"
  if ! wiki_regular_file "$f"; then
    refuse "entry: no page $(wiki_safe "$rel") in $(wiki_safe "$WIKI_REL") (WIKI_PATH), or it is not a regular file"
  fi
  [ -n "$wd" ] && d="$(cd -P -- "${f%/*}" && pwd "$WIKI_PWD")" || internal_error "cannot resolve the directory of $(wiki_safe "$rel")"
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
  local cap hint g gc
  wiki_budget cap wiki-output entry-list
  rm -f "$RT/entry.ranked"
  WIKI_TERMS="$4" WIKI_A_f="$1" WIKI_A_rel="$2" WIKI_A_fold_file="$WIKI_FOLD_FILE" LC_ALL=C awk -v BINMODE=3 -v open="$5" -v cap="$cap" -v ranked="$RT/entry.ranked" \
    'BEGIN { f = ENVIRON["WIKI_A_f"]; rel = ENVIRON["WIKI_A_rel"]; fold_file = ENVIRON["WIKI_A_fold_file"] }'"$_WIKI_AWK_LOOKUP$_WIKI_AWK_DOC$_WIKI_AWK_ENTRY"'
    function closed(s) {
      s = tolower(s)
      if (index(s, "part")) return 0
      return s ~ /^(superseded|deprecated|resolved|closed|fixed|done|retired|rejected|withdrawn|obsolete|wontfix|won\047t)([^a-z0-9_]|$)/
    }
    BEGIN {
      if (!parse(f)) exit 2
      nt = split(ENVIRON["WIKI_TERMS"], T, "\n")
      if (nt) fold_load(fold_file)
      if (ne == 0) {
        print "no entries in " clean(rel) ": an entry is a heading \"## <ID>: <title>\" (an ID such as AD-12 or TD-3), a bullet line \"- <ID>: <title>\" or a table row whose first cell is an ID"
        exit
      }
      shown = 0; total = 0
      for (j = 1; j <= ne; j++) {
        if (nt) {
          # HIT[j, t]: 2 on the entry line itself, 1 below it; every entry counts for the weights
          left = nt
          for (i = ES[j]; i <= EE[j] && left; i++) {
            s = fold(A[i])
            for (t = 1; t <= nt; t++) if (!((j, t) in HIT) && term_hit(s, T[t])) { HIT[j, t] = (i == ES[j]) ? 2 : 1; DF[t]++; left-- }
          }
          if (left == nt) continue
        }
        if (open == "true" && closed(EST[j])) continue
        ti = cut(clean(ETI[j]), 120); if (ti == "") ti = "(no title)"
        st = cut(clean(EST[j]), 60); if (st == "") st = "(none \342\200\224 in force)"
        shown++; OE[shown] = j
        OL[shown] = "L" LN[ES[j]] " \302\267 " clean(EID[j]) " \302\267 " ti " \302\267 status: " st
        total += length(OL[shown]) + 1
      }
      if (nt && total > cap + 0) {
        # over the budget: the best matches first, as many as the budget can hold; the rest, which
        # the cut drops, follows in page order
        for (t = 1; t <= nt; t++) { W[t] = int(100 * log((ne + 1) / (DF[t] + 0.5)) + 0.5); if (W[t] < 1) W[t] = 1 }
        for (k = 1; k <= shown; k++) { SC[k] = 0; for (t = 1; t <= nt; t++) if ((OE[k], t) in HIT) SC[k] += W[t] * HIT[OE[k], t] }
        for (used = 0; used <= cap + 0; ) {
          b = 0
          for (k = 1; k <= shown; k++) if (!(k in DONE) && (!b || SC[k] > SC[b])) b = k
          DONE[b] = 1; print OL[b]; used += length(OL[b]) + 1
        }
        printf "" > ranked
      }
      for (k = 1; k <= shown; k++) if (!(k in DONE)) print OL[k]
      if (!shown) print "no entry in " clean(rel) " is left by " ((nt && open == "true") ? "--grep and --open" : nt ? "--grep" : "--open") " (" ne " entr" (ne == 1 ? "y" : "ies") " in all)"
    }' > "$RT/entry.out" || internal_error "cannot read $(wiki_safe "$2")"
  if [ -n "$6" ]; then
    # the terms shown at most 200 B ("..." when cut), so the marker always fits [R1-18 review 2]
    g="$(wiki_safe "$6")"; gc="$(utf8_cut_str 200 "$g")"; [ "$gc" = "$g" ] || gc="$gc..."
    hint="narrow with --grep \"$gc\" (more terms) or --open"
    [ ! -e "$RT/entry.ranked" ] || hint="best matches first; $hint"
  else hint='narrow with --grep "<terms>" (several synonyms) or --open'; fi
  cap_section "$RT/entry.out" "$cap" "$hint" || internal_error "cannot print the entries"
}

_wiki_entry_id() {  # <file> <rel> <ID as given>
  local cap out n
  wiki_budget cap wiki-output entry-id
  out="$(WIKI_ID="$3" WIKI_A_f="$1" WIKI_A_out="$RT/entry.out" LC_ALL=C awk -v BINMODE=3 'BEGIN { f = ENVIRON["WIKI_A_f"]; out = ENVIRON["WIKI_A_out"] }'"$_WIKI_AWK_LOOKUP$_WIKI_AWK_DOC$_WIKI_AWK_ENTRY"'
    BEGIN {
      if (!parse(f)) exit 2
      want = idnorm(ENVIRON["WIKI_ID"]); m = 0; lines = ""
      printf "" > out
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

# _wiki_entry_in_repo: 0 when a .git (a directory or a file) exists at or above the install
_wiki_entry_in_repo() {
  local p="$WIKI_ROOT"
  while :; do
    [ -e "$p/.git" ] && return 0
    case "$p" in */*) p="${p%/*}" ;; *) return 1 ;; esac
    [ -n "$p" ] || { [ -e /.git ]; return; }
  done
}

_wiki_entry_next() {  # <file> <rel> <prefix or "">
  local res
  if wiki_work_tree; then
    if [ -n "$WIKI_TOP_REL" ]; then
      wiki_all_copies --distinct --all "$2" > "$RT/entry.copies" || internal_error "cannot read the copies of $(wiki_safe "$2") on the visible refs"
    else
      wiki_err "notice: the wiki is not in the install's work tree: only this checkout's $(wiki_safe "$2") was read"
      strip_cr "$1" > "$RT/entry.copies" || internal_error "cannot read $(wiki_safe "$2")"
    fi
  elif _wiki_entry_in_repo; then
    _wiki_plain_git -C "$WIKI_ROOT" rev-parse --show-toplevel > /dev/null     # git's own reason, on stderr
    internal_error "git cannot read the repository of $(wiki_safe "$WIKI_ROOT") (its message is above): --next-id reads every copy of $(wiki_safe "$2")"
  else
    wiki_err "notice: $(wiki_safe "$WIKI_ROOT") is in no git repository: only this checkout's $(wiki_safe "$2") was read"
    strip_cr "$1" > "$RT/entry.copies" || internal_error "cannot read $(wiki_safe "$2")"
  fi
  res="$(WIKI_A_f="$RT/entry.copies" LC_ALL=C awk -v BINMODE=3 -v want="$3" 'BEGIN { f = ENVIRON["WIKI_A_f"] }'"$_WIKI_AWK_LOOKUP$_WIKI_AWK_DOC$_WIKI_AWK_ENTRY"'
    function take(id,   p) {
      if (!match(id, /-[0-9]/)) return
      p = substr(id, 1, RSTART - 1)
      if (!(p in CNT)) ORD[++np] = p
      CNT[p]++
    }
    BEGIN {
      p = want
      if (p == "") {
        # The prefix comes from entries (ID headings, ID list items, ID table cells, decision_id
        # lines) or placeholders only, never from prose (UTF-8, ISO-8601) [R1-18 review 2].
        pv = ""; icol = 0
        while ((r = (getline s < f)) > 0) {
          pipe = (s ~ /^[ \t]*\|/)
          if (pipe && is_sep(s)) {
            icol = 0
            if (pv ~ /^[ \t]*\|/) { k = cells(pv, C); for (i = 1; i <= k; i++) if (tolower(cell_clean(C[i])) == "id") { icol = i; break } }
            pv = s; continue
          }
          if (!pipe) icol = 0
          pv = s
          if (!index(s, "-")) continue            # no ID or placeholder without a "-"
          id = ""; t = trim3(s)
          if (match(t, /^#+/) && RLENGTH <= 6 && ((c = substr(t, RLENGTH + 1, 1)) == "" || c == " " || c == "\t")) id = lead_id(trim(substr(t, RLENGTH + 1)))
          else if (pipe) { k = cells(s, C); ic = icol ? icol : 1; id = (ic <= k) ? cell_clean(C[ic]) : ""; if (!is_id(id)) id = "" }
          else if (match(s, /^decision_id:[ \t]*/)) { id = trim(substr(s, RLENGTH + 1)); gsub(/^["\047]|["\047]$/, "", id); if (!is_id(id)) id = "" }
          else { bt = bullet_text(s); if (ISBUL) id = lead_id(bt) }
          if (id != "") { take(id); continue }
          if (ph == "" && match(s, /[A-Z][A-Z0-9]*-(NN|XX)/)) { ph = substr(s, RSTART, RLENGTH); sub(/-(NN|XX)$/, "", ph) }
        }
        close(f)
        if (r < 0) exit 2
        best = 0; for (i = 1; i <= np; i++) if (CNT[ORD[i]] > best) { best = CNT[ORD[i]]; p = ORD[i] }
        if (p == "") p = ph
        if (p == "") { print "-"; exit }
      }
      rx = "(^|[^a-z0-9_])" tolower(p) "-[0-9]+"; pl = tolower(p) "-"
      have = 0
      while ((r = (getline s < f)) > 0) {
        s = tolower(s)
        if (!index(s, pl)) continue
        while (match(s, rx)) {
          tok = substr(s, RSTART, RLENGTH); sub(/^.*-/, "", tok)
          if (length(tok) <= 15 && (!have || tok + 0 > max)) { max = tok + 0; wid = length(tok); have = 1 }
          s = substr(s, RSTART + RLENGTH)
        }
      }
      close(f)
      if (r < 0) exit 2
      if (have) { num = sprintf("%.0f", max + 1); w = wid } else { num = "1"; w = 2 }
      while (length(num) < w) num = "0" num
      print p "-" num
    }')" || internal_error "cannot read the copies of $(wiki_safe "$2")"
  [ "$res" != - ] || refuse "entry: $(wiki_safe "$2") holds no entry ID to number from; name the prefix: entry ${2%.md} --next-id AD"
  printf '%s\n' "$res"
}
