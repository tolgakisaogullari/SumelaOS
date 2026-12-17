# shellcheck shell=bash
# -----------------------------------------------------------------------------
# lib/wiki-search.sh - sumela-wiki.sh search (R1-18): a folded, IDF-weighted search over the wiki's
# structure (spec B.1, B.4) [RT-16]. Sourced by the dispatcher. Twin: lib/wiki-search.ps1 (a full
# twin: the same bytes on stdout and stderr, the same exit codes). Read-only; no git except to
# find the review reports (--type reviews). lib/wiki-lookup.sh holds the folding and the terms.
#
#   search "<terms>" [--type T[,T...]] [--deep] [--limit N]
#       The words given are one query (search cafe munchen = search "cafe munchen"). Its terms
#       are alternatives: a document matches when any term does (lib/wiki-lookup.sh: folded, at a
#       word start, a term matches a word by its prefix).
#   What it reads (the *.md regular files; names starting with "." left out):
#       wiki       the wiki directory at any depth, but archive/, _tasks/, _team/ and the
#                  session summaries: its pages, its index files (a name starting with _INDEX
#                  or _SEARCH_INDEX), and, with --deep only, _LOG.md, _SCHEMA.md and the files
#                  under any other directory whose name starts with _ (_improvement-queue/)
#       tasks      <wiki>/_tasks/ (R1-19's task records)
#       summaries  the session summaries directory (SUMELA_SUMMARIES_DIR), at any depth
#       specs, plans   docs/second-brain/artifacts/specs/ and .../plans/ (top level)
#       archive    <wiki>/archive/ at any depth: with --deep, or when --type names it
#       reviews    .sumela/reviews/ of the main checkout (catalog reviews' directory): only
#                  when --type names it
#       _team/ (focus files) is never read. Without --type: wiki, tasks, summaries, specs and
#       plans, and archive with --deep. --type keeps only the named collections.
#   Which lines count, and their weight (spec B.4: x2 for frontmatter, headings, index lines):
#       x2  a frontmatter value (the text after "key:", or a list item, in the first block
#           "---" ... "---"); a heading's text (outside fenced code and HTML comments); every
#           non-blank line of an index file, outside comments (table separators aside)
#       x1  a line of "## Task Decisions" in a task record that starts with "- " (struck ones
#           too) [RT-16]
#       x1  with --deep, every other non-blank line: bodies, fenced code, comments
#   A hit on an index line counts for the page that line links to, when it links to a document
#   that is read (the first [[wikilink]], resolved from the wiki directory, or markdown link,
#   resolved from the index file's directory, that names one); else for the index file.
#   Score: a document's score is the sum, over the terms it matches, of the term's weight times
#   the best multiplier among its matching lines. A term's weight is its IDF in hundredths:
#       w(t) = max(1, int(100 * ln((N + 1) / (df(t) + 0.5)) + 0.5))
#   N the documents read, df(t) the documents t matches. Integers throughout: both twins agree.
#   Order: score, highest first; ties to the newer date (catalog's date: the file name's
#   YYYY-MM-DD, else the frontmatter's), then by path (bytes).
#   Output: at most --limit lines (default and maximum: the search budget's lines, 20), one per
#   document:
#       <score as units.hundredths> · <path from the install> · <terms it matched, comma-joined> · <first matching line>
#   The first matching line is the document's own first line that matched, in file order (else
#   the first index line that counted for it), leading blanks dropped, at most 160 B, control
#   characters as ? (a TAB as a space). The whole output stays within the search budget
#   (4,000 B); when documents remain it ends with "[cut: +N more — narrow the terms or add --type]".
#   With no hit it prints, on stdout:
#       no match for "<terms>" in <where it looked>
#       try: <search ... --deep when not deep> · catalog specs|plans|summaries|reviews|tasks --match "<terms>" · Tier-1b, the session-memory plugin's wiki_pages (when it is installed)
#
# Exit: 0 ok, hits or none; 1 internal error; 2 usage (no terms, a query that holds no term, an
# unknown or repeated option, --type with an unknown collection, --limit that is not a whole
# number from 1); 3 refused, nothing read (no wiki directory).
# -----------------------------------------------------------------------------

. "$WIKI_TOOL_DIR/lib/wiki-lookup.sh" || internal_error "lib/wiki-lookup.sh cannot be read"

_wiki_search_types="wiki tasks summaries specs plans archive reviews"

wiki_search_main() {
  local query="" terms deep=false limit="" types="" t cap lines art sumd wikikey seen=" " typed
  while [ $# -gt 0 ]; do
    case "$1" in
      --deep)
        case "$seen" in *" --deep "*) usage_error "search: --deep is given twice" ;; esac
        seen="$seen--deep "; deep=true; shift ;;
      --type|--limit)
        case "$seen" in *" $1 "*) usage_error "search: $1 is given twice" ;; esac
        seen="$seen$1 "
        [ $# -ge 2 ] || usage_error "search: $1 needs a value"
        if [ "$1" = --limit ]; then
          case "$2" in ''|*[!0-9]*|0*) usage_error "search: --limit takes a whole number from 1, not '$(wiki_safe "$2")'" ;; esac
          [ "${#2}" -le 6 ] || usage_error "search: --limit takes a whole number from 1, not '$(wiki_safe "$2")'"
          limit="$2"
        else
          types=" "
          set -f                    # split at commas and blanks, never globbed: the twin does not glob
          for t in $(printf '%s' "$2" | LC_ALL=C tr ',' ' '); do
            case " $_wiki_search_types " in *" $t "*) ;; *) usage_error "search: --type takes $(printf '%s' "$_wiki_search_types" | sed 's/ /, /g'), not '$(wiki_safe "$t")'" ;; esac
            case "$types" in *" $t "*) ;; *) types="$types$t " ;; esac
          done
          set +f
          [ "$types" != " " ] || usage_error "search: --type needs a collection"
        fi
        shift 2 ;;
      --) shift; while [ $# -gt 0 ]; do query="$query${query:+ }$1"; shift; done ;;
      -*) usage_error "search: unknown option '$(wiki_safe "$1")' (--type, --deep, --limit)" ;;
      *) query="$query${query:+ }$1"; shift ;;
    esac
  done
  [ -n "$query" ] || usage_error "search takes \"<terms>\" [--type T] [--deep] [--limit N]"
  wiki_lookup_terms terms "$query"
  [ -n "$terms" ] || usage_error "search: '$(wiki_safe "$query")' holds no term"
  [ -d "$WIKI_DIR" ] || refuse "search: no wiki directory at $(wiki_safe "$WIKI_REL") (WIKI_PATH)"
  wiki_budget cap wiki-output search
  wiki_budget lines wiki-output search lines
  case "$lines" in -) lines=20 ;; esac
  if [ -z "$limit" ] || [ "$limit" -gt "$lines" ]; then limit="$lines"; fi
  [ -n "$types" ] || { types=" wiki tasks summaries specs plans "; [ "$deep" = true ] && types="${types}archive "; }
  wiki_rt
  art="$(wiki_lookup_artifacts)"
  sumd="$WIKI_SUMMARIES_DIR"
  {
    wiki_lookup_md_files "$WIKI_DIR" deep | LC_ALL=C awk '{ print "w\t" $0 }'
    case "$sumd/" in "$WIKI_DIR"/*) ;; *) wiki_lookup_md_files "$sumd" deep | LC_ALL=C awk '{ print "summaries\t" $0 }' ;; esac
    wiki_lookup_md_files "$art/specs" | LC_ALL=C awk '{ print "specs\t" $0 }'
    wiki_lookup_md_files "$art/plans" | LC_ALL=C awk '{ print "plans\t" $0 }'
    case "$types" in *" reviews "*) wiki_lookup_md_files "$(wiki_lookup_reviews)" | LC_ALL=C awk '{ print "reviews\t" $0 }' ;; esac
  } > "$RT/search.files" || internal_error "cannot list the documents to search"
  wikikey="$(wiki_lookup_key "$WIKI_DIR")"
  wiki_lookup_fold_file
  WIKI_TERMS="$terms" WIKI_A_fold_file="$WIKI_FOLD_FILE" WIKI_A_list="$RT/search.files" WIKI_A_root="$WIKI_ROOT/" WIKI_A_wikidir="$WIKI_DIR/" WIKI_A_sumdir="$sumd/" WIKI_A_wikikey="$wikikey" LC_ALL=C awk \
    -v types="$types" -v deep="$deep" \
    'BEGIN { fold_file = ENVIRON["WIKI_A_fold_file"]; list = ENVIRON["WIKI_A_list"]; root = ENVIRON["WIKI_A_root"]; wikidir = ENVIRON["WIKI_A_wikidir"]; sumdir = ENVIRON["WIKI_A_sumdir"]; wikikey = ENVIRON["WIKI_A_wikikey"] }'"$_WIKI_AWK_LOOKUP$_WIKI_AWK_DOC"'
    function key(p) { return (index(p, root) == 1) ? substr(p, length(root) + 1) : p }
    function norm(p,   n, P, i, out, k, O) {
      n = split(p, P, "/"); k = 0
      for (i = 1; i <= n; i++) {
        if (P[i] == "." || (P[i] == "" && i > 1)) continue
        if (P[i] == ".." && k > 0 && O[k] != ".." && O[k] != "") { k--; continue }
        O[++k] = P[i]
      }
      out = ""
      for (i = 1; i <= k; i++) out = out (i > 1 ? "/" : "") O[i]
      return out
    }
    function dirof(p) { return (p ~ /\//) ? substr(p, 1, match(p, /\/[^\/]*$/) - 1) : "" }
    function target(s, self,   i, j, t, u) {
      u = s
      while ((i = index(u, "[[")) > 0) {
        u = substr(u, i + 2); j = index(u, "]]"); if (!j) break
        t = substr(u, 1, j - 1); sub(/[|#].*/, "", t); t = trim(t); u = substr(u, j + 2)
        if (t == "") continue
        if (t !~ /\.md$/) t = t ".md"
        t = norm(wikikey "/" t)
        if (t in DOCS) return t
      }
      u = s
      while ((i = index(u, "](")) > 0) {
        u = substr(u, i + 2); j = index(u, ")"); if (!j) break
        t = substr(u, 1, j - 1); u = substr(u, j + 1)
        sub(/^</, "", t); sub(/[ \t].*/, "", t); sub(/>$/, "", t); sub(/#.*/, "", t)
        if (t == "" || t ~ /^[A-Za-z][A-Za-z0-9+.-]*:/ || t ~ /^\//) continue
        t = norm(dirof(self) "/" t)
        if (t in DOCS) return t
      }
      return self
    }
    function hit(u, m, line, idx,   i, f, any, H) {
      f = fold(FOLDME); any = 0
      for (i = 1; i <= nt; i++) if (term_hit(f, T[i])) { H[i] = 1; any = 1 }
      if (!any) return
      if (idx) u = target(line, u)
      for (i = 1; i <= nt; i++) if ((i in H) && BEST[u, i] < m) BEST[u, i] = m
      HIT[u] = 1
      if (!idx && !(u in OWN)) OWN[u] = line
      if (idx && !(u in IDXL)) IDXL[u] = line
    }
    BEGIN {
      fold_load(fold_file)
      nt = split(ENVIRON["WIKI_TERMS"], T, "\n")
      split("date session_date created date_created date_updated reviewed_at", DK, " ")
      while ((getline e < list) > 0) {
        c = substr(e, 1, index(e, "\t") - 1); p = substr(e, index(e, "\t") + 1)
        cls = "page"
        if (c == "w") {
          r = substr(p, length(wikidir) + 1)
          b = r; sub(/^.*\//, "", b)
          if (index(p, sumdir) == 1) c = "summaries"
          else if (r ~ /^archive\//) c = "archive"
          else if (r ~ /^_team\//) continue
          else if (r ~ /^_tasks\//) { c = "tasks"; cls = "task" }
          else {
            c = "wiki"
            if (r ~ /^_[^\/]*\// || r == "_LOG.md" || r == "_SCHEMA.md") { if (deep != "true") continue }
            else if (b ~ /^_INDEX/ || b ~ /^_SEARCH_INDEX/) cls = "index"
          }
        }
        if (!index(types, " " c " ")) continue
        F[++nf] = p; FC[nf] = cls; DOCS[key(p)] = 1
      }
      close(list)
      for (fi = 1; fi <= nf; fi++) {
        p = F[fi]; k = key(p); cls = FC[fi]
        stem = p; sub(/^.*\//, "", stem); sub(/\.md$/, "", stem)
        RD_NR = 0; RD_ERR = 0; doc_reset(); sec = ""; split("", FD)
        while (rd_next(p)) {
          L = RD_LINE; doc_line(L)
          if (DOC_KIND == "fm-open" || DOC_KIND == "fm-close" || DOC_KIND == "blank") continue
          if (DOC_KIND == "fm") {
            if (DOC_FMKEY != "" && !(DOC_FMKEY in FD) && is_date(substr(DOC_FMVAL, 1, 10))) FD[DOC_FMKEY] = substr(DOC_FMVAL, 1, 10)
            if (DOC_FMVAL != "") { FOLDME = DOC_FMVAL; hit(k, 2, L, 0) }
            continue
          }
          if (cls == "index") {
            if (DOC_KIND == "comment" || L ~ /^[ \t|:-]+$/) continue
            FOLDME = L; hit(k, 2, L, 1)
            continue
          }
          if (DOC_KIND == "heading") {
            if (DOC_LEVEL == 2) sec = DOC_TEXT
            FOLDME = DOC_TEXT; hit(k, 2, L, 0)
            continue
          }
          if (cls == "task" && sec == "Task Decisions" && substr(L, 1, 2) == "- ") { FOLDME = L; hit(k, 1, L, 0); continue }
          if (deep == "true") { FOLDME = L; hit(k, 1, L, 0) }
        }
        if (RD_ERR) printf "sumela-wiki: cannot read %s; it is not searched\n", clean(k) > "/dev/stderr"
        d = name_date(stem)
        if (d == "") for (i = 1; i <= 6; i++) if (DK[i] in FD) { d = FD[DK[i]]; break }
        DATE[k] = d
      }
      for (u in HIT) for (i = 1; i <= nt; i++) if (BEST[u, i] > 0) DF[i]++
      for (i = 1; i <= nt; i++) { W[i] = int(100 * log((nf + 1) / (DF[i] + 0.5)) + 0.5); if (W[i] < 1) W[i] = 1 }
      for (u in HIT) {
        s = 0; tl = ""
        for (i = 1; i <= nt; i++) if (BEST[u, i] > 0) { s += W[i] * BEST[u, i]; tl = tl (tl == "" ? "" : ",") T[i] }
        line = (u in OWN) ? OWN[u] : IDXL[u]
        sub(/^[ \t]+/, "", line)
        printf "%d\t%s\t%s\t%s\t%s\n", s, DATE[u], clean(u), clean(tl), cut(clean(line), 160)
      }
    }' > "$RT/search.rows" || internal_error "awk failed searching"
  LC_ALL=C sort -t "$WIKI_TAB" -k1,1nr -k2,2r -k3,3 "$RT/search.rows" > "$RT/search.sorted" || internal_error "sort failed"
  typed=no
  case "$seen" in *" --type "*) typed=yes ;; esac
  WIKI_Q="$(printf '%s' "$terms" | LC_ALL=C tr '\n' ' ')" LC_ALL=C awk -F '\t' -v cap="$cap" -v limit="$limit" -v deep="$deep" \
    -v types="$types" -v typed="$typed" "$_WIKI_AWK_LOOKUP"'
    function mark(r) { return "[cut: +" r " more \342\200\224 narrow the terms or add --type]\n" }
    { L[++n] = sprintf("%d.%02d", int($1 / 100), $1 % 100) " \302\267 " $3 " \302\267 " $4 " \302\267 " $5 "\n" }
    END {
      q = ENVIRON["WIKI_Q"]; sub(/ $/, "", q); q = clean(q)
      if (n == 0) {
        w = (deep == "true") ? "any line" : "frontmatter, headings, index lines and task decisions"
        t = types; sub(/^ /, "", t); sub(/ $/, "", t); gsub(/ /, ", ", t)
        if (typed == "yes") w = w " of " t
        print "no match for \"" q "\" in " w
        s = "try: "
        if (deep != "true") s = s "search \"" q "\" --deep \302\267 "
        print s "catalog specs|plans|summaries|reviews|tasks --match \"" q "\" \302\267 Tier-1b, the session-memory plugin\047s wiki_pages (when it is installed)"
        exit
      }
      used = 0; k = 0
      while (k < n && k < limit && used + length(L[k + 1]) + ((k + 1 < n) ? length(mark(n - k - 1)) : 0) <= cap) { k++; used += length(L[k]) }
      for (i = 1; i <= k; i++) printf "%s", L[i]
      if (k < n) printf "%s", cut(mark(n - k), cap - used)
    }' "$RT/search.sorted" || internal_error "awk failed printing the matches"
  return 0
}
