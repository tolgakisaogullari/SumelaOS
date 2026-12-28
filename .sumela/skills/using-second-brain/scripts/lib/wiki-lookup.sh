# shellcheck shell=bash
# -----------------------------------------------------------------------------
# lib/wiki-lookup.sh - what the read-only lookups share (R1-18): catalog, search and entry load it
# at the top of their module file. Twin: lib/wiki-lookup.ps1, which must give the same answers
# byte for byte. It defines functions and awk code only; loading it runs nothing. Structure only,
# never a language: no stemming, no stop words, no locale.
#
# Folding (spec B.4; fold-latin.tsv beside the tool documents the table):
#   A text is folded byte-wise under LC_ALL=C: ASCII A-Z lowercased (and nothing else), then each
#   UTF-8 character the table lists replaced by its fold (o-umlaut -> o, sharp s -> ss, dotted
#   capital I -> i). Besides the table [R1-18 review]:
#     - a combining mark (U+0300-U+036F) is dropped, so a decomposed (NFD) "u" + umlaut folds
#       as the composed letter does;
#     - Unicode spaces and punctuation read as a space: U+00A0-U+00BF but the letters U+00AA,
#       U+00B5 and U+00BA; U+2000-U+206F (dashes, quotes, the bullet, ...); U+3000-U+303F but
#       the letters and numerals in it (U+3005-U+3007, U+3021-U+3029, U+3031-U+3035,
#       U+3038-U+303C). So "the \"gateway\"" with curly quotes, "Retries-gateway" with an em
#       dash, a no-break space or guillemets all leave "gateway" at a word start, and an em dash
#       in a query is no term.
#   Every other byte stays as it is, so Greek or Cyrillic text is matched as written. "cafe" finds
#   "cafe" spelled with an e-acute, "munchen" finds "Munchen" spelled with a u-umlaut.
# Terms (search, catalog --match, entry --grep):
#   The query is folded, then cut into terms: runs of ASCII letters and digits, bytes of
#   non-ASCII letters, and the joiners - _ . / inside a run (AD-12, v0.20.1, src/a.txt stay one
#   term); a joiner at either end of a run is dropped. Terms shorter than 2 bytes are dropped
#   unless that leaves none; each term counts once, at most 16, in the order given.
#   A term matches a folded text when the text holds it starting at a word start: the first byte,
#   or a byte after one that is not an ASCII letter or digit and not a non-ASCII byte. So a term
#   matches a word by its prefix: "export" finds "exports" and "beta-export", never "reexport".
#   Several terms are alternatives (any one matches), so a query may hold the same idea in two
#   languages ("bilingual terms", spec B.4): the tool translates nothing; the caller names both.
# Dates (catalog --since/--before): YYYY-MM-DD with a month 01-12 and a day 01-31, compared as
#   text. A document's date is the YYYY-MM-DD its file name starts with; else the first of the
#   frontmatter keys date, session_date, created, date_created, date_updated, reviewed_at whose
#   value starts with one.
# Reading a file: a trailing CR and a leading UTF-8 BOM are dropped (a first line holding only
#   the BOM is no line; numbering keeps it). A line's text ends at its first NUL byte (the rest of
#   that line is not read) [R1-18 review]. Printed text never carries a control character: a TAB
#   prints as a space, every other C0 control, DEL and every C1 control (U+0080-U+009F) as ?.
# Line structure (_WIKI_AWK_DOC; every lookup reads a file through it):
#   frontmatter  a first line "---" up to the next "---" or "..."
#   fence        a line starting, after up to three spaces, with ``` or ~~~, up to a line starting
#                with the same marker
#   comment      a line starting, after up to three spaces, with "<!--": the line alone when it
#                also holds "-->", else up to the line that holds "-->" (CommonMark's HTML block,
#                start condition 2). A "<!--" elsewhere on a line opens nothing [R1-18 review].
#   heading      ATX: up to three spaces, 1-6 "#", then a blank or the end of the line (the text
#                without closing "#"s); setext: a line of text (not a list item, table row or
#                quote) directly above a line of "=" (level 1) or "-" (level 2) only, after up to
#                three spaces. The underline line is part of the heading.
#   Recall first [R1-18 review]: when a file ends inside an unclosed frontmatter, comment or
#   fence, its opening line is read as text and the file is parsed again, as often as needed, so
#   a stray "<!--" or a missing "---" never hides the rest of the page.
#
#   _WIKI_AWK_LOOKUP          awk functions: fold_load(<table>), fold(s), term_hit(s, t),
#                             terms_of(query, T) -> count (T[1..n] the terms), is_date(s),
#                             name_date(base), clean(s), trim(s), trim3(s), cut(s, lim)
#                             (wiki_cut of lib/wiki-common.sh), bound(s, lim) (cut with "..." as
#                             an ellipsis when it cuts), and rd_all(file): its lines in A[1..n],
#                             their physical numbers in LN[1..n]; returns n (RD_ERR = 1 when the
#                             file cannot be read)
#   _WIKI_AWK_DOC             awk: doc_parse(n) classifies A[1..n] into K[i] (fm-open fm-close fm
#                             fence comment heading setext blank text), LV[i] (a heading's level),
#                             TX[i] (its text), FK[i] and FV[i] (a frontmatter key and value; a
#                             list item's value with no key)
#   wiki_lookup_terms <var> <query>
#                             sets <var> to the terms, one per line ("" when there is none)
#   wiki_lookup_date_ok <text>    0 when <text> is a YYYY-MM-DD date as above
#   wiki_lookup_fold_file     sets WIKI_FOLD_FILE, the fold table's path; an internal error when
#                             it is missing (call it in the main shell)
#   wiki_lookup_md_files <dir> [deep]
#                             the *.md regular files directly in <dir> (with "deep": at any depth),
#                             one path per line, sorted by byte; names starting with "." (files or
#                             directories) and symbolic links are left out, and a linked directory
#                             is never entered. <dir> itself is read through its physical path and
#                             printed with the <dir> given.
#   wiki_lookup_linked <base> <dir>
#                             0 when <dir>, or a directory between <base> and it, is a symbolic link
#   wiki_lookup_collection <var> <name> <root> <dir>
#                             sets <var> to <dir>, or to "" after one stderr line when <dir> (or a
#                             directory between <root> and it) is a link [R1-18 review]: a collection
#                             never reads through a link below its root. The root itself (the wiki,
#                             the artifacts directory, the checkout's .sumela) is read physically
#                             wherever it points, a link above it allowed [R1-18 review 2].
#   wiki_lookup_key <path>    <path> relative to the install read (WIKI_ROOT) when it is inside it,
#                             else as given: the form every lookup prints
#   wiki_lookup_artifacts     prints the artifacts directory: docs/second-brain/artifacts of the
#                             install read (where the brainstorming and writing-plans skills save
#                             specs and plans), whatever WIKI_PATH says
#   wiki_lookup_reviews       prints "<root><TAB><dir>": the directory of review reports,
#                             .sumela/reviews/ of the main checkout (requesting-code-review writes
#                             them there, gitignored), found with git rev-parse --git-common-dir, and
#                             its root (that checkout's .sumela); this install's own outside git or
#                             when the main checkout has none
# -----------------------------------------------------------------------------

_WIKI_AWK_LOOKUP='
function fold_load(f,   line, n, k) {
  while ((getline line < f) > 0) {
    sub(/\r$/, "", line)
    if (line ~ /^#/ || line ~ /^[ \t]*$/) continue
    n = index(line, "\t")
    if (n < 2) continue
    k = substr(line, 1, n - 1); sub(/^\357\273\277/, "", k)
    WFOLD[k] = substr(line, n + 1)
  }
  close(f)
}
# fold_of(seq): what one UTF-8 character folds to: the table, a combining mark to nothing, a
# Unicode space or punctuation mark to a space, anything else to itself.
function fold_of(q,   n, a, b, c) {
  if (q in WFOLD) return WFOLD[q]
  n = length(q); a = substr(q, 1, 1); b = substr(q, 2, 1); c = substr(q, 3, 1)
  if (n == 2) {
    if (a == "\302" && b >= "\240" && b != "\252" && b != "\265" && b != "\272") return " "
    if (a == "\314" || (a == "\315" && b <= "\257")) return ""
  } else if (n == 3) {
    if (a == "\342" && (b == "\200" || (b == "\201" && c <= "\257"))) return " "
    if (a == "\343" && b == "\200") {
      if ((c >= "\205" && c <= "\207") || (c >= "\241" && c <= "\251") || (c >= "\261" && c <= "\265") || (c >= "\270" && c <= "\274")) return q
      return " "
    }
  }
  return q
}
# fold(s): linear in the length of s: one pass finds the distinct characters to replace, then
# one gsub each (a UTF-8 lead byte starts a character, so a match never starts inside one).
function fold(s,   n, C, i, j, c, len, q, r, SEEN, k, TQ, TR) {
  s = tolower(s)
  if (!match(s, /[\200-\377]/)) return s
  n = split(s, C, ""); k = 0
  for (i = 1; i <= n; i++) {
    c = C[i]
    if (c < "\300") continue
    len = (c >= "\360") ? 4 : (c >= "\340") ? 3 : 2
    q = c
    for (j = 1; j < len && i + j <= n; j++) q = q C[i + j]
    i += j - 1
    if (q in SEEN) continue
    SEEN[q] = 1
    r = fold_of(q)
    if (r != q) { TQ[++k] = q; TR[k] = r }
  }
  for (i = 1; i <= k; i++) gsub(TQ[i], TR[i], s)
  return s
}
function term_hit(s, t,   r) {
  if (!(t in TRX)) { r = t; gsub(/\./, "[.]", r); TRX[t] = "(^|[^a-z0-9\200-\377])" r }
  return match(s, TRX[t]) > 0
}
function termbyte(c) { return (c ~ /[a-z0-9_.\/-]/ || c >= "\200") }
function terms_of(q, T,   i, n, c, cur, k, all, seen, m) {
  q = fold(q) " "; n = 0; k = 0; m = 0; cur = ""
  for (i = 1; i <= length(q); i++) {
    c = substr(q, i, 1)
    if (termbyte(c)) { cur = cur c; continue }
    if (cur != "") {
      while (cur ~ /^[_.\/-]/) cur = substr(cur, 2)
      while (cur ~ /[_.\/-]$/) cur = substr(cur, 1, length(cur) - 1)
      if (cur != "" && !(cur in seen)) { seen[cur] = 1; all[++k] = cur }
      cur = ""
    }
  }
  for (i = 1; i <= k; i++) if (length(all[i]) < 2) m++
  for (i = 1; i <= k && n < 16; i++) if (length(all[i]) >= 2 || m == k) T[++n] = all[i]
  return n
}
function is_date(s) {
  if (s !~ /^[0-9][0-9][0-9][0-9]-[01][0-9]-[0-3][0-9]$/) return 0
  if (substr(s, 6, 2) + 0 < 1 || substr(s, 6, 2) + 0 > 12) return 0
  if (substr(s, 9, 2) + 0 < 1 || substr(s, 9, 2) + 0 > 31) return 0
  return 1
}
function name_date(b,   c) {
  c = substr(b, 11, 1)
  if (c != "" && c != "-" && c != "_" && c != "T" && c != ".") return ""
  return is_date(substr(b, 1, 10)) ? substr(b, 1, 10) : ""
}
function clean(s) { gsub(/\t/, " ", s); gsub(/[\001-\037\177]/, "?", s); gsub(/\302[\200-\237]/, "?", s); return s }
function rd_all(f,   l, r, n, p, i) {
  if (!NULINIT) { NULINIT = 1; NULCH = sprintf("%c", 0) }
  n = 0; p = 0; RD_ERR = 0
  while ((r = (getline l < f)) > 0) {
    p++
    if (p == 1 && sub(/^\357\273\277/, "", l) && l ~ /^\r?$/) continue
    if (NULCH != "" && (i = index(l, NULCH)) > 0) l = substr(l, 1, i - 1)
    sub(/\r$/, "", l)
    A[++n] = l; LN[n] = p
  }
  if (r < 0) RD_ERR = 1
  close(f)
  return n
}
function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
function trim3(L) { if (substr(L, 1, 1) == " ") L = substr(L, 2); if (substr(L, 1, 1) == " ") L = substr(L, 2); if (substr(L, 1, 1) == " ") L = substr(L, 2); return L }
function bound(s, lim,   t) { t = wiki_cut(s, lim); return (t == s) ? s : t "..." }
'"$_WIKI_AWK_CUT"'
function cut(s, lim) { return wiki_cut(s, lim) }
'

_WIKI_AWK_DOC='
function doc_parse(n,   p, u) {
  split("", NOOPEN)
  for (p = 1; p <= 200; p++) { u = doc_pass(n); if (!u) return; NOOPEN[u] = 1 }
}
function setext_under(s) { s = trim3(s); sub(/[ \t]+$/, "", s); return (s != "" && (s ~ /^=+$/ || s ~ /^-+$/)) }
function setext_text(s,   t) {
  if (s ~ /^[ \t]*$/) return 0
  t = trim3(s)
  if (t ~ /^[ \t]/ || t ~ /^([-*+]|[0-9]+[.)])([ \t]|$)/ || t ~ /^[|>]/) return 0
  return 1
}
function doc_pass(n,   i, L, t3, m, lv, c, fm, fence, fopen, com, copen) {
  fm = 0; fence = ""; com = 0
  for (i = 1; i <= n; i++) {
    L = A[i]; LV[i] = 0; TX[i] = ""; FK[i] = ""; FV[i] = ""
    if (i == 1 && L == "---" && !(1 in NOOPEN)) { fm = 1; K[i] = "fm-open"; continue }
    if (fm) {
      if (L == "---" || L == "...") { fm = 0; K[i] = "fm-close"; continue }
      K[i] = "fm"
      if (match(L, /^[A-Za-z_][A-Za-z0-9_-]*:/)) { FK[i] = substr(L, 1, RLENGTH - 1); FV[i] = trim(substr(L, RLENGTH + 1)) }
      else if (match(L, /^[ \t]*- /)) FV[i] = trim(substr(L, RLENGTH + 1))
      continue
    }
    if (fence != "") { K[i] = "fence"; if (substr(trim3(L), 1, 3) == fence) fence = ""; continue }
    if (com) { K[i] = "comment"; if (index(L, "-->")) com = 0; continue }
    t3 = trim3(L); m = substr(t3, 1, 3)
    if ((m == "```" || m == "~~~") && !(i in NOOPEN)) { fence = m; fopen = i; K[i] = "fence"; continue }
    if (substr(t3, 1, 4) == "<!--") {
      K[i] = "comment"
      if (!index(substr(t3, 5), "-->")) { if (i in NOOPEN) K[i] = "text"; else { com = 1; copen = i } }
      continue
    }
    if (match(t3, /^#+/) && (lv = RLENGTH) <= 6 && ((c = substr(t3, lv + 1, 1)) == "" || c == " " || c == "\t")) {
      K[i] = "heading"; LV[i] = lv; TX[i] = trim(substr(t3, lv + 1)); sub(/[ \t]+#+$/, "", TX[i])
      continue
    }
    if (i < n && setext_text(L) && setext_under(A[i + 1])) {
      K[i] = "heading"; LV[i] = (substr(trim3(A[i + 1]), 1, 1) == "=") ? 1 : 2; TX[i] = trim(L)
      i++; K[i] = "setext"; LV[i] = 0; TX[i] = ""; FK[i] = ""; FV[i] = ""
      continue
    }
    K[i] = (L ~ /^[ \t]*$/) ? "blank" : "text"
  }
  if (com) return copen
  if (fm) return 1
  if (fence != "") return fopen
  return 0
}
'

WIKI_FOLD_FILE=""
wiki_lookup_fold_file() {  # sets WIKI_FOLD_FILE (call it in the main shell): an internal error when it is missing
  WIKI_FOLD_FILE="$WIKI_TOOL_DIR/fold-latin.tsv"
  wiki_regular_file "$WIKI_FOLD_FILE" || internal_error "the fold table is missing, or not a regular file: $WIKI_FOLD_FILE"
}

wiki_lookup_terms() {  # wiki_lookup_terms <var> <query>
  local _wl_out _wl_fold
  wiki_lookup_fold_file
  _wl_fold="$WIKI_FOLD_FILE"
  _wl_out="$(WIKI_Q="$2" WIKI_A_fold_file="$_wl_fold" LC_ALL=C awk -v BINMODE=3 'BEGIN { fold_file = ENVIRON["WIKI_A_fold_file"] }'"$_WIKI_AWK_LOOKUP"'
    BEGIN { fold_load(fold_file); n = terms_of(ENVIRON["WIKI_Q"], T); for (i = 1; i <= n; i++) print T[i] }')" ||
    internal_error "awk failed reading the terms"
  printf -v "$1" '%s' "$_wl_out"
}

wiki_lookup_date_ok() {
  case "$1" in [0-9][0-9][0-9][0-9]-[01][0-9]-[0-3][0-9]) ;; *) return 1 ;; esac
  case "${1:5:2}" in 0[1-9]|1[0-2]) ;; *) return 1 ;; esac
  case "${1:8:2}" in 0[1-9]|[12][0-9]|3[01]) ;; *) return 1 ;; esac
  return 0
}

wiki_lookup_md_files() {  # wiki_lookup_md_files <dir> [deep]
  local d="$1" p
  [ -d "$d" ] || return 0
  p="$(cd -P -- "$d" && pwd "$WIKI_PWD")" && [ -n "$p" ] || return 0
  if [ "${2:-}" = deep ]; then
    find "$p" -mindepth 1 -name '.*' -prune -o -type f -name '*.md' -print
  else
    find "$p" -mindepth 1 -maxdepth 1 -name '.*' -prune -o -type f -name '*.md' -print
  fi | WIKI_A_p="$p/" WIKI_A_d="$d/" LC_ALL=C awk -v BINMODE=3 'BEGIN { p = ENVIRON["WIKI_A_p"]; d = ENVIRON["WIKI_A_d"] }
    index($0, p) == 1 { print d substr($0, length(p) + 1) }' | LC_ALL=C sort
}

wiki_lookup_linked() {  # wiki_lookup_linked <base> <dir>
  local base="${1%/}" d="${2%/}" rest c
  case "$d" in "$base") [ -L "$d" ]; return ;; "$base"/*) rest="${d#"$base"/}" ;; *) [ -L "$d" ]; return ;; esac
  d="$base"
  while [ -n "$rest" ]; do
    c="${rest%%/*}"
    case "$rest" in */*) rest="${rest#*/}" ;; *) rest="" ;; esac
    d="$d/$c"
    [ -L "$d" ] && return 0
  done
  return 1
}

wiki_lookup_collection() {  # wiki_lookup_collection <var> <name> <base> <dir>
  if [ -e "$4" ] && wiki_lookup_linked "$3" "$4"; then
    wiki_err "notice: the $2 directory $(wiki_safe "$(wiki_lookup_key "$4")")/ is a symbolic link or lies under one; it is not read"
    printf -v "$1" '%s' ""
  else
    printf -v "$1" '%s' "$4"
  fi
}

wiki_lookup_key() {
  case "$1" in "$WIKI_ROOT"/*) printf '%s' "${1#"$WIKI_ROOT"/}" ;; *) printf '%s' "$1" ;; esac
}

wiki_lookup_artifacts() { printf '%s\n' "$WIKI_ROOT/docs/second-brain/artifacts"; }

wiki_lookup_reviews() {
  local common main
  if wiki_work_tree; then
    common="$(wiki_git rev-parse --path-format=absolute --git-common-dir)" || common=""
    case "$common" in
      */.git)
        main="${common%/.git}"
        if [ -d "$main/$WIKI_PREFIX.sumela/reviews" ]; then printf '%s\t%s\n' "$main/$WIKI_PREFIX.sumela" "$main/$WIKI_PREFIX.sumela/reviews"; return 0; fi ;;
    esac
  fi
  printf '%s\t%s\n' "$WIKI_ROOT/.sumela" "$WIKI_ROOT/.sumela/reviews"
}
