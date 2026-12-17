# shellcheck shell=bash
# -----------------------------------------------------------------------------
# lib/wiki-lookup.sh - what the read-only lookups share (R1-18): catalog, search and entry load it
# at the top of their module file. Twin: lib/wiki-lookup.ps1, which must give the same answers
# byte for byte. It defines functions and awk code only; loading it runs nothing. Structure only,
# never a language: no stemming, no stop words, no locale.
#
# Folding (spec B.4; fold-latin.tsv beside the tool documents the table):
#   A text is folded byte-wise under LC_ALL=C: ASCII A-Z lowercased (and nothing else), then each
#   UTF-8 sequence the table lists replaced by its fold (o-umlaut -> o, sharp s -> ss, dotted
#   capital I -> i). Every other byte stays as it is, so Greek or Cyrillic text is matched as
#   written. "cafe" finds "cafe" spelled with an e-acute, "munchen" finds "Munchen" spelled with
#   a u-umlaut.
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
#
#   _WIKI_AWK_LOOKUP          awk functions: fold_load(<table>), fold(s), term_hit(s, t),
#                             terms_of(query, T) -> count (T[1..n] the terms), is_date(s),
#                             name_date(base), clean(s) (control bytes as ?, a TAB as a space),
#                             trim(s), cut(s, lim) (wiki_cut of lib/wiki-common.sh), and
#                             rd_next(file): the next line of <file> in RD_LINE (its physical
#                             number in RD_NR; set RD_NR = 0 before the first call), a trailing CR
#                             and a leading UTF-8 BOM dropped, a first line holding only the BOM
#                             skipped (strip_cr's rule, numbering kept); 0 at the end (RD_ERR = 1
#                             when the file cannot be read)
#   _WIKI_AWK_DOC             awk: the line structure every lookup reads, per file:
#                             doc_reset(), then doc_line(<line>) for each line read, which sets
#                             DOC_KIND to one of
#                               fm-open fm-close fm (a frontmatter line; DOC_FMKEY, DOC_FMVAL)
#                               fence (a fence line or a line inside a fenced block)
#                               comment (inside an HTML comment block)
#                               heading (DOC_LEVEL 1-6, DOC_TEXT the heading text)
#                               blank, text
#                             Frontmatter is a first line "---" up to the next "---"; a fence is a
#                             line starting (after up to three spaces) with ``` or ~~~, closed by
#                             the same marker; an HTML comment block starts at a line whose
#                             "<!--" is not closed on it and ends at the line holding "-->".
#   wiki_lookup_terms <var> <query>
#                             sets <var> to the terms, one per line ("" when there is none)
#   wiki_lookup_date_ok <text>    0 when <text> is a YYYY-MM-DD date as above
#   wiki_lookup_fold_file     sets WIKI_FOLD_FILE, the fold table's path; an internal error when
#                             it is missing (call it in the main shell)
#   wiki_lookup_md_files <dir> [deep]
#                             the *.md regular files directly in <dir> (with "deep": at any depth),
#                             one absolute path per line, sorted by byte; names starting with "."
#                             (files or directories) and symbolic links are left out
#   wiki_lookup_key <path>    <path> relative to the install read (WIKI_ROOT) when it is inside it,
#                             else as given: the form every lookup prints
#   wiki_lookup_artifacts     prints the artifacts directory: docs/second-brain/artifacts of the
#                             install read (where the brainstorming and writing-plans skills save
#                             specs and plans), whatever WIKI_PATH says
#   wiki_lookup_reviews       prints the directory of review reports: .sumela/reviews/ of the
#                             main checkout (requesting-code-review writes them there, gitignored),
#                             found with git rev-parse --git-common-dir; this install's own
#                             .sumela/reviews/ outside git or when the main checkout has none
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
function fold(s,   out, j, c, len, seq) {
  s = tolower(s)
  if (!match(s, /[\200-\377]/)) return s
  out = ""
  while ((j = match(s, /[\200-\377]/)) > 0) {
    out = out substr(s, 1, j - 1)
    c = substr(s, j, 1)
    len = (c >= "\360") ? 4 : (c >= "\340") ? 3 : (c >= "\300") ? 2 : 1
    seq = substr(s, j, len)
    out = out ((seq in WFOLD) ? WFOLD[seq] : seq)
    s = substr(s, j + len)
  }
  return out s
}
function wordbyte(c) { return (c ~ /[a-z0-9]/ || c >= "\200") }
function term_hit(s, t,   i, p) {
  p = 0
  while ((i = index(substr(s, p + 1), t)) > 0) {
    p += i
    if (p == 1 || !wordbyte(substr(s, p - 1, 1))) return 1
  }
  return 0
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
function clean(s) { gsub(/\t/, " ", s); gsub(/[\001-\037\177]/, "?", s); return s }
function rd_next(f,   l, r) {
  r = (getline l < f)
  if (r > 0 && RD_NR == 0 && sub(/^\357\273\277/, "", l) && l ~ /^\r?$/) { RD_NR++; r = (getline l < f) }
  if (r <= 0) { if (r < 0) RD_ERR = 1; close(f); return 0 }
  RD_NR++; sub(/\r$/, "", l); RD_LINE = l
  return 1
}
function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
'"$_WIKI_AWK_CUT"'
function cut(s, lim) { return wiki_cut(s, lim) }
'

_WIKI_AWK_DOC='
function doc_reset() { DOC_N = 0; DOC_FM = 0; DOC_FENCE = ""; DOC_COMMENT = 0 }
function doc_line(L,   m) {
  DOC_N++; DOC_FMKEY = ""; DOC_FMVAL = ""; DOC_LEVEL = 0; DOC_TEXT = ""
  if (DOC_N == 1 && L == "---") { DOC_FM = 1; DOC_KIND = "fm-open"; return }
  if (DOC_FM) {
    if (L == "---" || L == "...") { DOC_FM = 0; DOC_KIND = "fm-close"; return }
    DOC_KIND = "fm"
    if (match(L, /^[A-Za-z_][A-Za-z0-9_-]*:/)) { DOC_FMKEY = substr(L, 1, RLENGTH - 1); DOC_FMVAL = trim(substr(L, RLENGTH + 1)) }
    else if (match(L, /^[ \t]*- /)) DOC_FMVAL = trim(substr(L, RLENGTH + 1))
    return
  }
  if (DOC_FENCE != "") {
    DOC_KIND = "fence"
    if (substr(trim3(L), 1, 3) == DOC_FENCE) DOC_FENCE = ""
    return
  }
  if (DOC_COMMENT) { DOC_KIND = "comment"; if (index(L, "-->")) DOC_COMMENT = 0; return }
  m = substr(trim3(L), 1, 3)
  if (m == "```" || m == "~~~") { DOC_FENCE = m; DOC_KIND = "fence"; return }
  if ((m = index(L, "<!--")) > 0 && !index(substr(L, m + 4), "-->")) { DOC_COMMENT = 1; DOC_KIND = "comment"; return }
  if (match(L, /^#+[ \t]/) && RLENGTH <= 7) {
    DOC_KIND = "heading"; DOC_LEVEL = RLENGTH - 1; DOC_TEXT = trim(substr(L, RLENGTH + 1))
    sub(/[ \t]+#+$/, "", DOC_TEXT)
    return
  }
  DOC_KIND = (L ~ /^[ \t]*$/) ? "blank" : "text"
}
function trim3(L) { if (substr(L, 1, 1) == " ") L = substr(L, 2); if (substr(L, 1, 1) == " ") L = substr(L, 2); if (substr(L, 1, 1) == " ") L = substr(L, 2); return L }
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
  _wl_out="$(WIKI_Q="$2" WIKI_A_fold_file="$_wl_fold" LC_ALL=C awk 'BEGIN { fold_file = ENVIRON["WIKI_A_fold_file"] }'"$_WIKI_AWK_LOOKUP"'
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
  local d="$1"
  [ -d "$d" ] || return 0
  if [ "${2:-}" = deep ]; then
    find "$d" -mindepth 1 -name '.*' -prune -o -type f -name '*.md' -print
  else
    find "$d" -mindepth 1 -maxdepth 1 -name '.*' -prune -o -type f -name '*.md' -print
  fi | LC_ALL=C sort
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
        if [ -d "$main/$WIKI_PREFIX.sumela/reviews" ]; then printf '%s\n' "$main/$WIKI_PREFIX.sumela/reviews"; return 0; fi ;;
    esac
  fi
  printf '%s\n' "$WIKI_ROOT/.sumela/reviews"
}
