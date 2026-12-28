# shellcheck shell=bash
# -----------------------------------------------------------------------------
# lib/wiki-catalog.sh - sumela-wiki.sh catalog (R1-18): the catalogs generated at read time
# (spec B.1, B.4). Sourced by the dispatcher. Twin: lib/wiki-catalog.ps1 (a full twin: the same
# bytes on stdout and stderr, the same exit codes). Read-only; no git except to find the review
# reports. lib/wiki-lookup.sh holds the folding, the terms and the dates it shares with search and
# entry.
#
#   catalog index
#       The page catalog, <wiki>/_INDEX.md, CRs and a leading BOM dropped, whole when it fits in
#       the catalog budget (wiki-output catalog, 16,000 B), else cut with
#       "[cut: +N lines — search "<terms>" finds a page]".
#       A legacy index (v0.19: one paragraph per artifact) is recognized by its per-artifact
#       lines: a line holding a markdown link to a .md file under an artifacts/ directory, or a
#       wikilink or markdown link into the session summaries directory (SUMELA_SUMMARIES_DIR,
#       when it lies inside the wiki). A link inside an HTML comment does not count (the
#       v0.20.1 template's comments name such links as examples) [R1-18 review]. Those lines,
#       and the indented lines that continue them, are left out; every other line is curated
#       and printed, after one note line:
#         [legacy _INDEX.md: <n> per-artifact lines not shown; catalog specs, plans, reviews or summaries list them]
#   catalog specs|plans|summaries|reviews|tasks [--match "<terms>"] [--since D] [--before D]
#       One header line, then one line per document, newest first:
#         <kind> in <dir>/: <n> documents, newest first[ (match "<terms>")][ (since D)][ (before D)]
#         <date> · <slug> · <H1, at most 120 B>
#       Where each kind lives (the *.md regular files directly in it; names starting with "."
#       and symbolic links left out; a missing directory lists nothing). A kind's directory that
#       is a symbolic link, or lies under one below its own root, is not read: one stderr line
#       says so and the header shows 0 documents [R1-18 review]. The roots are read physically,
#       wherever they point (a link above them is no reason to skip) [R1-18 review 2]: the wiki
#       (WIKI_PATH) for tasks and summaries inside it; docs/second-brain/artifacts for specs and
#       plans; the checkout's .sumela for reviews; a SUMELA_SUMMARIES_DIR outside the wiki is a
#       root of its own.
#         specs, plans  docs/second-brain/artifacts/specs/ and .../plans/ of the install read,
#                       where the brainstorming and writing-plans skills save them
#         summaries     the session summaries directory (SUMELA_SUMMARIES_DIR, default
#                       <wiki>/session-summaries)
#         reviews       .sumela/reviews/ of the main checkout (requesting-code-review's reports,
#                       gitignored, written there from any worktree); outside git, or when the
#                       main checkout has none, the install's own .sumela/reviews/
#         tasks         <wiki>/_tasks/, the task records of this checkout (R1-19), tracked or not;
#                       `task list` shows the records other branches hold
#       date   the YYYY-MM-DD the file name starts with (a review's <UTC-ISO>- prefix too); else
#              the frontmatter's date, session_date, created, date_created, date_updated or
#              reviewed_at, the first of them that holds one; else "undated"
#       slug   the file name without .md and without the date (and a review's time) it starts
#              with: <dir>/<date>-<slug>.md is the file when its name holds the date
#       H1     the first level-1 heading (ATX or setext) outside frontmatter, fenced code and HTML
#              comments; else the frontmatter title; else "(no title)". Control characters print
#              as ? (lib/wiki-lookup.sh).
#       Order: newest first, then by path (bytes); undated documents last.
#       --match keeps the documents whose file name, H1 or a frontmatter value matches any of
#       the terms (lib/wiki-lookup.sh: folded, a word start, any term). --since D keeps the
#       documents dated D or later, --before D those dated before D (undated ones included);
#       D is YYYY-MM-DD.
#       The header shows at most 300 B of the directory and 200 B of the terms ("..." when cut).
#       At most the catalog budget (16,000 B) in all. When documents remain, the output ends with
#         [cut: +N older — --before <date>]
#       where <date> is the date of the last document shown: the same command with
#       --before <date> lists the rest. A page never ends inside a group of documents with the
#       same date when an earlier group was shown (that group moves to the next page). When one
#       date alone holds more than a page, the marker adds "; M more dated <date>: narrow with
#       --match"; when undated documents remain it reads "[cut: +N undated — narrow with --match]".
#
# Exit: 0 ok (no document is not an error); 1 internal error; 2 usage (no or unknown kind, an
# unknown or repeated option, an option without its value, a date that is not YYYY-MM-DD, terms
# that hold no term, an option given to catalog index); 3 refused, nothing read (catalog index:
# no _INDEX.md, or it is not a regular file).
# -----------------------------------------------------------------------------

. "$WIKI_TOOL_DIR/lib/wiki-lookup.sh" || internal_error "lib/wiki-lookup.sh cannot be read"

_wiki_catalog_kinds="index, specs, plans, summaries, reviews or tasks"

wiki_catalog_main() {
  local kind cap terms="" query="" since="" before="" seen=" " dir dirkey rv shown=""
  [ $# -gt 0 ] || usage_error "catalog takes one of $_wiki_catalog_kinds"
  kind="$1"; shift
  case "$kind" in
    index|specs|plans|summaries|reviews|tasks) ;;
    *) usage_error "catalog: unknown kind '$(wiki_safe "$kind")' ($_wiki_catalog_kinds)" ;;
  esac
  while [ $# -gt 0 ]; do
    case "$1" in
      --match|--since|--before)
        [ "$kind" != index ] || usage_error "catalog index takes no option"
        case "$seen" in *" $1 "*) usage_error "catalog: $1 is given twice" ;; esac
        seen="$seen$1 "
        [ $# -ge 2 ] || usage_error "catalog: $1 needs a value"
        case "$1" in
          --match)
            query="$2"
            wiki_lookup_terms terms "$query"
            [ -n "$terms" ] || usage_error "catalog: --match '$(wiki_safe "$query")' holds no term" ;;
          --since|--before)
            wiki_lookup_date_ok "$2" || usage_error "catalog: $1 takes a date YYYY-MM-DD, not '$(wiki_safe "$2")'"
            if [ "$1" = --since ]; then since="$2"; else before="$2"; fi ;;
        esac
        shift 2 ;;
      *)
        [ "$kind" != index ] || usage_error "catalog index takes no argument"
        usage_error "catalog: unknown argument '$(wiki_safe "$1")' (--match \"<terms>\", --since YYYY-MM-DD, --before YYYY-MM-DD)" ;;
    esac
  done
  wiki_budget cap wiki-output catalog
  wiki_rt
  if [ "$kind" = index ]; then
    _wiki_catalog_index "$cap"
    return 0
  fi
  case "$kind" in
    specs|plans) wiki_lookup_collection dir "$kind" "$(wiki_lookup_artifacts)" "$(wiki_lookup_artifacts)/$kind" ;;
    summaries)
      case "$WIKI_SUMMARIES_DIR/" in
        "$WIKI_DIR"/*) wiki_lookup_collection dir summaries "$WIKI_DIR" "$WIKI_SUMMARIES_DIR" ;;
        *) dir="$WIKI_SUMMARIES_DIR" ;;      # SUMELA_SUMMARIES_DIR outside the wiki: configured, read where it points
      esac ;;
    reviews) rv="$(wiki_lookup_reviews)"; wiki_lookup_collection dir reviews "${rv%%"$WIKI_TAB"*}" "${rv#*"$WIKI_TAB"}"; shown="${rv#*"$WIKI_TAB"}" ;;
    tasks) wiki_lookup_collection dir tasks "$WIKI_DIR" "$WIKI_DIR/_tasks" ;;
  esac
  [ -n "$shown" ] || shown="$dir"
  if [ -n "$dir" ]; then
    wiki_lookup_md_files "$dir" > "$RT/catalog.files" || internal_error "cannot list $(wiki_safe "$dir")"
  else
    : > "$RT/catalog.files"
    case "$kind" in specs|plans) shown="$(wiki_lookup_artifacts)/$kind" ;; summaries) shown="$WIKI_SUMMARIES_DIR" ;; tasks) shown="$WIKI_DIR/_tasks" ;; esac
  fi
  wiki_lookup_fold_file
  WIKI_TERMS="$terms" WIKI_A_fold_file="$WIKI_FOLD_FILE" WIKI_A_root="$WIKI_ROOT/" WIKI_A_list="$RT/catalog.files" LC_ALL=C awk -v BINMODE=3 -v kind="$kind" -v since="$since" -v before="$before" \
    'BEGIN { fold_file = ENVIRON["WIKI_A_fold_file"]; root = ENVIRON["WIKI_A_root"]; list = ENVIRON["WIKI_A_list"] }'"$_WIKI_AWK_LOOKUP$_WIKI_AWK_DOC"'
    function key(p) { return (index(p, root) == 1) ? substr(p, length(root) + 1) : p }
    BEGIN {
      fold_load(fold_file)
      nt = split(ENVIRON["WIKI_TERMS"], T, "\n")
      split("date session_date created date_created date_updated reviewed_at", DK, " ")
      while ((lrc = (getline f < list)) > 0) {
        b = f; sub(/^.*\//, "", b); stem = b; sub(/\.md$/, "", stem)
        h1 = ""; title = ""; hay = fold(stem); split("", FD)
        n = rd_all(f)
        if (RD_ERR) { printf "sumela-wiki: cannot read %s; it is not listed\n", clean(key(f)) > "/dev/stderr"; continue }
        doc_parse(n)
        for (i = 1; i <= n; i++) {
          if (K[i] == "fm") {
            if (FK[i] != "" && !(FK[i] in FD) && is_date(substr(FV[i], 1, 10))) FD[FK[i]] = substr(FV[i], 1, 10)
            if (FK[i] == "title" && title == "") title = FV[i]
            if (nt && FV[i] != "") hay = hay "\n" fold(FV[i])
          } else if (K[i] == "heading" && LV[i] == 1) { h1 = TX[i]; break }
        }
        d = name_date(stem); slug = stem
        if (d != "") {
          slug = substr(stem, 11)
          if (substr(slug, 1, 1) == "T") { if ((i = index(slug, "Z-")) > 0) slug = substr(slug, i + 1) }
          sub(/^[-_.]/, "", slug)
          if (slug == "") slug = stem
        } else {
          for (i = 1; i <= 6; i++) if (DK[i] in FD) { d = FD[DK[i]]; break }
        }
        if (h1 == "") {
          if (title != "") { h1 = title; if (h1 ~ /^".*"$/ || h1 ~ /^\047.*\047$/) h1 = substr(h1, 2, length(h1) - 2) }
          else h1 = "(no title)"
        }
        if (since != "" && (d == "" || d < since)) continue
        if (before != "" && d != "" && d >= before) continue
        if (nt) {
          hay = hay "\n" fold(h1); ok = 0
          m = split(hay, H, "\n")
          for (i = 1; i <= nt && !ok; i++) for (j = 1; j <= m && !ok; j++) if (term_hit(H[j], T[i])) ok = 1
          if (!ok) continue
        }
        printf "%s\t%s\t%s\t%s\n", d, clean(key(f)), cut(clean(slug), 120), cut(clean(h1), 120)
      }
      if (lrc < 0) exit 1            # the list itself could not be read to its end
      close(list)
    }' > "$RT/catalog.rows" || internal_error "awk failed reading the $kind"
  LC_ALL=C sort -t "$WIKI_TAB" -k1,1r -k2,2 "$RT/catalog.rows" > "$RT/catalog.sorted" || internal_error "sort failed"
  dirkey="$(wiki_lookup_key "$shown")/"
  WIKI_Q="$(printf '%s' "$terms" | LC_ALL=C tr '\n' ' ')" WIKI_A_dir="$dirkey" LC_ALL=C awk -v BINMODE=3 -F '\t' -v cap="$cap" -v kind="$kind" \
    -v since="$since" -v before="$before" 'BEGIN { dir = ENVIRON["WIKI_A_dir"] }'"$_WIKI_AWK_LOOKUP"'
    { D[++n] = $1; L[n] = (($1 == "") ? "undated" : $1) " \302\267 " $3 " \302\267 " $4 }
    END {
      n += 0; q = ENVIRON["WIKI_Q"]; sub(/ $/, "", q)
      head = kind " in " bound(clean(dir), 300) ": " n " document" (n == 1 ? "" : "s") ", newest first"
      if (q != "") head = head " (match \"" bound(clean(q), 200) "\")"
      if (since != "") head = head " (since " since ")"
      if (before != "") head = head " (before " before ")"
      head = cut(head, cap - 1)
      print head; used = length(head) + 1
      k = 0
      while (k < n && used + length(L[k + 1]) + 1 + ((k + 1 < n) ? 120 : 0) <= cap) { k++; used += length(L[k]) + 1 }
      if (k < n && k > 0 && D[k] != "" && D[k + 1] == D[k]) {
        for (j = k; j >= 1 && D[j] == D[k]; j--) ;
        if (j >= 1) { for (i = j + 1; i <= k; i++) used -= length(L[i]) + 1; k = j }
      }
      for (i = 1; i <= k; i++) print L[i]
      if (k < n) {
        r = n - k
        if (k == 0 || D[k] == "") m = "[cut: +" r " undated \342\200\224 narrow with --match]"
        else {
          m = "[cut: +" r " older \342\200\224 --before " D[k]
          same = 0
          for (i = k + 1; i <= n && D[i] == D[k]; i++) same++
          if (same) m = m "; " same " more dated " D[k] ": narrow with --match"
          m = m "]"
        }
        printf "%s", cut(m "\n", cap - used)
      }
    }' "$RT/catalog.sorted" || internal_error "awk failed printing the $kind"
  return 0
}

# What makes a line a per-artifact one (catalog index leaves it out; lib/wiki-lint.sh's W04, W09 and
# W18 read links with the same functions): per_artifact(s), a markdown link to a .md file under an
# artifacts/ directory or into the session summaries; wiki_artifact(s), a wikilink to one;
# arttarget(t), such a markdown target. The global sump names the summaries directory within the
# wiki ("session-summaries/", "" when it lies outside). Needs _WIKI_AWK_LOOKUP.
_WIKI_AWK_PERART='
function arttarget(t) {
  sub(/#.*/, "", t); sub(/^</, "", t); sub(/>$/, "", t); t = trim(t)
  while (substr(t, 1, 2) == "./") t = substr(t, 3)
  if (t ~ /(^|\/)artifacts\/.*\.md$/) return 1
  return (sump != "" && index(t, sump) == 1 && length(t) > length(sump))
}
function per_artifact(s,   i, j, t) {
  while ((i = index(s, "](")) > 0) {
    s = substr(s, i + 2); j = index(s, ")"); if (!j) break
    if (arttarget(substr(s, 1, j - 1))) return 1
    s = substr(s, j + 1)
  }
  return 0
}
function wiki_artifact(s,   i, j, t) {
  while ((i = index(s, "[[")) > 0) {
    s = substr(s, i + 2); j = index(s, "]]"); if (!j) break
    t = substr(s, 1, j - 1); sub(/[|#].*/, "", t); t = trim(t)
    if (t ~ /(^|\/)artifacts\// || (sump != "" && index(t, sump) == 1 && length(t) > length(sump))) return 1
    s = substr(s, j + 2)
  }
  return 0
}
# no_comments(s): s without its inline <!-- ... --> spans (an unclosed one runs to the end)
function no_comments(s,   a, t, b) {
  while ((a = index(s, "<!--")) > 0) {
    t = substr(s, a + 4); b = index(t, "-->")
    if (!b) return substr(s, 1, a - 1)
    s = substr(s, 1, a - 1) " " substr(t, b + 3)
  }
  return s
}
'

# _wiki_catalog_index <cap>: the page catalog; a legacy one without its per-artifact lines
_wiki_catalog_index() {
  local cap="$1" f="$WIKI_DIR/_INDEX.md" sump=""
  wiki_regular_file "$f" || refuse "catalog index: no _INDEX.md in $(wiki_safe "$WIKI_REL") (WIKI_PATH), or it is not a regular file"
  case "$WIKI_SUMMARIES_REL" in "$WIKI_REL"/?*) sump="${WIKI_SUMMARIES_REL#"$WIKI_REL"/}/" ;; esac
  WIKI_A_f="$f" WIKI_A_sump="$sump" WIKI_A_out="$RT/index.out" LC_ALL=C awk -v BINMODE=3 'BEGIN { f = ENVIRON["WIKI_A_f"]; sump = ENVIRON["WIKI_A_sump"]; out = ENVIRON["WIKI_A_out"] }'"$_WIKI_AWK_LOOKUP$_WIKI_AWK_DOC$_WIKI_AWK_PERART"'
    BEGIN {
      n = rd_all(f)
      if (RD_ERR) exit 2
      doc_parse(n)
      for (i = 1; i <= n; i++) {
        if (skip && K[i] == "text" && A[i] ~ /^[ \t]+[^ \t]/) { cut_n++; continue }
        skip = 0
        if (K[i] == "text" || K[i] == "heading") {
          s = no_comments(A[i])
          if (per_artifact(s) || wiki_artifact(s)) { cut_n++; skip = 1; continue }
        }
        L[++m] = A[i]
      }
      if (cut_n) print "[legacy _INDEX.md: " cut_n " per-artifact line" (cut_n == 1 ? "" : "s") " not shown; catalog specs, plans, reviews or summaries list them]" > out
      for (i = 1; i <= m; i++) print L[i] > out
      close(out)
    }' || internal_error "cannot read $(wiki_safe "$WIKI_REL")/_INDEX.md"
  [ -f "$RT/index.out" ] || : > "$RT/index.out"
  cap_section "$RT/index.out" "$cap" 'search "<terms>" finds a page' || internal_error "cannot print the index"
}
