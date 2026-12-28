# shellcheck shell=bash
# -----------------------------------------------------------------------------
# lib/wiki-lint.sh - sumela-wiki.sh lint (R1-22): the mechanical checks of the wiki's discipline and
# of the task records' integrity (spec B.7). Sourced by the dispatcher. Structure only: no language
# is parsed, no page is judged by its words (W24's short word list aside). Read-only: its one write
# is the last-run cache below. Twin: lib/wiki-lint.ps1: the page checks (W01-W18) in full, byte for
# byte; the task-record and focus-file checks (W20-W25) run here through Git Bash in both twins
# (--record-rows, below), because the code that tells one entry from another exists once
# (lib/wiki-task-merge.sh, as task verify-merge). Keep it bash 3.2 compatible; every awk, sort or
# cut that compares or cuts text runs under LC_ALL=C; awk is POSIX.
#
# IT RUNS ON EVERY COMMIT that touches the wiki (scripts/validate-structure.sh section 5b; for a
# commit that script does not look at, .sumela/git-hooks/pre-commit), so two rules come first:
#   Never in the way. The exit code is 0 whatever it finds and whatever breaks: an internal error,
#   a crash, a missing file or tool prints one line, "sumela-wiki: lint failed to run (<why>)", and
#   exits 0. The page checks and the record checks fail apart: one that breaks leaves the other's
#   findings standing. It never reads stdin, never takes an optional git lock, never fetches.
#   Never cry wolf. --staged judges only what the commit itself adds or changes. Nothing is said of
#   a line that was there before, that moved (W03: also to another page), or that was edited in
#   place without getting worse; or of a boot file the commit creates (setup's templates).
#   While another commit's work lands, what it holds was judged when it was written, so only this runs:
#     a merge (MERGE_HEAD)       W10; task verify-merge judges the merge commit itself
#     a rebase or cherry-pick (rebase-merge/, rebase-apply/, CHERRY_PICK_HEAD), and the commit of
#     git merge --squash (SQUASH_MSG)
#                                W10 and W22's integrity part: no later check sees a line that a
#                                conflict's resolution dropped there
#   git rebase --continue runs no pre-commit hook (git commit during the stop, and git cherry-pick
#   --continue, do): run lint --staged before it.
#
# A FIX IS ADVICE AN AGENT FOLLOWS TO THE LETTER. Followed so, it clears its finding (W20 and W24 ask
#   a person something; an info finding may need 0.20.2). It never retires a rule or decision the user
#   made on the agent's own judgement, and never has the agent word one for the user: it puts the old
#   text back first, and names the command that strikes it only for the case that the user dropped it.
#   For another developer's record, task or focus file it says to tell the owner.
#
# USAGE   lint [<mode>] [--summary] [--strict [--new-only]] [--no-budget] [--all]
#   (no mode)         the whole wiki as it stands in this checkout: the whole-file checks, all info
#   --file F          the whole-file checks for one page, task record or focus file. F: a path from
#                     the working directory, the install or the wiki directory
#   --staged          the index against HEAD (a hook's GIT_INDEX_FILE is honoured, so commit -a
#                     and commit <paths> are judged as they will land)
#   --changed         the working tree, untracked files included, against HEAD
#   --branch          the working tree against the merge base of HEAD and its base (lib/wiki-bases.sh
#                     chooses it): everything this branch adds, committed or not. When no base is
#                     known, or HEAD and its base have no common commit here (a shallow clone), one
#                     line on stderr says so, and only the uncommitted changes are judged
#   --merges <range>  W22 for the merge commits of a revision range: each line of task verify-merge
#                     --unrepaired as a finding
#   --summary         one line instead of the findings (THE SUMMARY, below)
#   --strict          exit 1 when a whole-file W01-W05 or W15 finding exists (opt-in CI, after a
#                     compaction only: any legacy page fails it); with a diff mode, as --new-only
#   --strict --new-only
#                     exit 1 on a diff-scoped finding (--branch unless a diff mode is given). W20 and
#                     W24 do not count: both ask a person something, and no edit clears them. A run
#                     that broke, or could not compare (--branch without a base, no git work tree),
#                     exits 1 too: a gate that could not look must not pass
#   --no-budget       leaves out the budget checks: W01-W05, W15 and the size parts of W21 and W22.
#                     SUMELA_DISABLE_BUDGET_WARN=1 makes validate-structure.sh pass it. W20, W22's
#                     integrity part and W24 always run [RQ-12]
#   --all             every finding; without it --staged prints at most 10, the other modes 60, then
#                     one line "+N more" that names the command listing them
#
# THE FINDINGS. One line each, the ones that matter most first:
#     <code>[ (info)] <path>[:<line>]: <what is wrong> — fix: <what to do, in this release>
#   One line per check, file and reason: the first line number, then "(+N more lines)". Paths are from
#   the top of the work tree. Every part that comes from a file, a name or a ref goes through
#   lib/wiki-task.sh's san() (controls and invisible characters as "?", secret shapes as
#   "[redacted]") and is cut to its width. Findings name files, entry IDs and link targets; they never
#   print an entry's text. An older text is named by its commit's abbreviated hash (HEAD's, or with
#   --branch the merge base's, at the time of the run), so the command holds before the commit, after
#   it and after an --amend; a path in a command is quoted when a shell needs it.
#   After the findings (and beyond their limit), one closing line says how to run the commands they name: the tool's path from
#   the top of the work tree (absolute when the tool belongs to another install), the .sh in both twins,
#   as task show --payload names it.
#
# THE CHECKS (D diff modes, W whole-file modes; W findings are info until operation 10 ships in
# 0.20.2 [same-release rule]; "budget": what --no-budget leaves out):
#   W01 W    budget  a page over its byte budget (_INDEX.md, active-project-context.md,
#                    _SEARCH_INDEX.md, index/*.md, curated pages). _LOG.md, archive/ and session
#                    summaries have none
#   W02 W    budget  a page over its line budget, for a page whose budgets row pins lines
#   W03 D W  budget  an added line over the page's longest line: _INDEX.md 200 B, current state 300 B,
#                    _LOG.md 500 B, curated pages 2,000 B. D: not when the lines it replaces were over
#                    too, nor for a line the same change removes from another page of the wiki
#   W04 D W  budget  a line of _INDEX.md or current state that links one artifact or session summary.
#                    D: only for a target the file did not link before; on a task branch it is W18
#   W05 W    budget  "## Active Work" with "- @name" bullets (the per-developer section of 0.19)
#   W06 W            completed items left in current state: the check mark U+2705, "- [x]", "~~...~~"
#   W07 W            current state not revised for 30 days while merges landed in the base
#   W08 W            one page listed by two lines of _INDEX.md and index/*.md
#   W09 D W          _SEARCH_INDEX.md: a second row for a page, a session-summary or artifact row, a
#                    row without 5 cells
#   W10 D W          one ID on two entries of architecture-decisions.md or
#                    tech-debt-and-known-issues.md (entries as lib/wiki-entry.sh reads them). D: a
#                    duplicate HEAD did not have; also during a merge [RT-08]. "### AD-06 details"
#                    under "## AD-06" is a second entry to that reader, so it is one here
#   W11 W            parity: a curated page without a line in _INDEX.md, an index line whose page is
#                    gone, an artifacts/ folder the index never links. _tasks/, _team/, archive/,
#                    session summaries and _improvement-queue/ are no curated pages [RT-15]
#   W12 W            broken [[wikilinks]] and relative links of curated pages (fences, comments and
#                    `code` aside). An orphan is a W11 page no page links. Current state may link
#                    domain-entities, tech-debt-and-known-issues and api-registry before they exist:
#                    v0.19's template did, and installs keep that page
#   W13 D            an added _LOG.md entry: its header is not "## [YYYY-MM-DD] type | topic" with a
#                    whitelisted type, or it is over 1,500 B
#   W14 W            no lint entry in _LOG.md for 30 days (the automatic pings of 0.19 aside)
#   W15 W    budget  a page over 256 KiB (_LOG.md and the registers aside)
#   W16 W            a register over 48,000 B: read it with entry, never whole
#   W17 W            current state without any structural heading the digest can bound, of the 0.20.1
#                    or the 0.19 layout
#   W18 D            on a task branch, an added line of current state that belongs to one branch or
#                    developer: this branch's name, a "- @name" bullet, an entry that starts with a
#                    past date, a completed item, a link to one artifact (_INDEX.md too), or more
#                    than 10 lines of net growth. A link to another page the branch adds is none: a
#                    new topic page belongs under Pointers. (0.20.2 adds the legacy lines a
#                    resolution brings back into a compacted file)
#   W19              from 0.20.2
#   W20 D            this change edits a task record whose owner_key, or a focus file whose key, is
#                    another developer's. Silent when the change hands the record over (its
#                    owner_key changes: task set --owner), and without sumela.devKey (--summary says
#                    so). It fires after task merge --from or --repair on another developer's
#                    record: expected there, and the owner should know. With --branch: only what my
#                    own commits (author: user.email) and working tree changed. A file in my own
#                    _team/<key>/ that names another developer_key counts, and is mine to correct
#   W21 D W          a focus file (_team/<key>/<slug>.md) over 600 B [budget]; whose developer_key is
#                    not its directory's; whose name is not its branch:'s slug. W: more than 5 active
#                    tasks for one developer
#   W22 D            integrity: a record lost an R, D, Q or N entry, its strike or the user's
#                    confirmation, or holds an ID or an entry twice. Entries compare by R1-19's
#                    identity, row by row, with task verify-merge's own functions, so compact's
#                    stubs (their archive in the same change), a merge's renumbering, a fold and
#                    --repair's dedupe are no loss. A deleted record is one
#       D W  budget  a record over 12,000 B (D: when the change crosses the budget, or one more step
#                    of 2,000 B above it); its rules in force over 2,000 B (D: and grown), or from
#                    1,500 B (W)
#   W23 W            active tasks not updated for 30 days, one line per developer
#   W24 D            a new rule in force that holds a loosening word: lib/wiki-task.sh's list (skip,
#                    disable, no test, without review, without test, --no-verify) and git config
#                    sumela.looseningWords (any scope, comma-separated: the documentation
#                    language's words). In doubt it warns. Silent only when
#                    - a negation (never, not, no, cannot, don't, mustn't, shouldn't, won't, can't,
#                      nobody, avoid, forbidden, prohibited) stands right before the word, with
#                      nothing between them but be, been, ever, to, just or simply: "never skip",
#                      "must not be disabled"; before --no-verify also the words of its command:
#                      "never commit with --no-verify", "do not push to main with --no-verify";
#                    - "without review" or "without test" follows a negation anywhere in its clause
#                      that holds no if, when or unless before it and no such word, nor but, so, just,
#                      simply or instead, after it: "never merge ... without review";
#                    - "no test(s) may|must|can|should" goes on to forbid harm to the tests (be
#                      deleted, skipped, disabled, weakened, ...) or their reaching out (hit, call,
#                      touch, ...). "No tests should be written for this" warns.
#                    A clause ends at . ; : , ( ) and an em dash
#   W25 W            a zombie: a record still active on the first base, not updated for 7 days, whose
#                    branches are all gone or merged, the last landing over 7 days ago [RT-05]; one
#                    line per developer
#   Budgets come from lib/wiki-common.sh's table (wiki-page and wiki-record rows); the numbers above are
#   its own. A column a row does not pin ("-") is not checked.
#
# THE SUMMARY. One line, at most 120 B, no newline inside:
#     lint[ --<diff mode>]: clean | <n> finding[s] (<code> <n>, <code> <n>, <code> <n>[, +<k> codes])[; W20 off: no dev key]
#   the codes by count, then by number.
# THE LAST RUN. Every run over the whole wiki (no mode, with or without --summary) that succeeded
#   records itself in <git rev-parse --git-path sumela-wiki>/lint-last.tsv: one line per worktree, in
#   its git directory (never tracked, so no branch can plant one), written through a temporary file
#   and a rename, by both twins alike. Six TAB-separated fields:
#     sumela-lint  1  <UTC stamp>  <findings>  <code>=<n> <code>=<n>... (by number; - when none)  <the summary line>
#   A reader (the digest's Health line, status) takes the line only when it has the six fields, the
#   first two as here, a stamp YYYY-MM-DDTHH:MM:SSZ and a number, and prints the last through san().
#
# Internal: --record-rows (lib/wiki-lint.ps1 uses it; not for people) prints the record checks' rows
# instead of findings, sanitized, TAB-separated: rank, W|I|N, code, class (B budget, A asks a
# person, else -), path, line, text, fix. An N row says that no developer key is set.
#
# Exit: 0 (findings or not, an internal error too); 1 with --strict, as above; 2 usage; 3 --file
# names no page, record or focus file of the wiki.
# -----------------------------------------------------------------------------

WL_MODE="" WL_SUMMARY=false WL_STRICT=false WL_NEW=false WL_NOBUDGET=false WL_ALL=false WL_ROWS=false WL_RANGE="" WL_SEL=""
WL_FROM="" WL_SPEC="" WL_DARGS=() WL_BUSY=false WL_LAND="" WL_FAILED=false WL_BLIND=false
_wl_usage='lint takes at most one of --staged, --changed, --branch, --merges <rev-range>, --file <path>; and --summary, --strict [--new-only], --no-budget, --all'

wiki_lint_main() {
  local rc err why
  _wl_args "$@"
  # Everything runs in a subshell: whatever stops it (internal_error, an unset variable, a missing
  # module) ends there, and this shell turns it into the one line and the exit code above.
  { err="$( { _wl_body 1>&3 < /dev/null; } 2>&1 )"; rc=$?; } 3>&1
  case "$rc" in
    0|10) [ "$WL_MODE" = staged ] || [ -z "$err" ] || printf '%s\n' "$err" >&2 ;;
    *)
      why="$(printf '%s\n' "$err" | LC_ALL=C awk -v BINMODE=3 '/^sumela-wiki: lint failed to run \(/ && !n++ { print substr($0, 1, 400) }')"
      [ -n "$why" ] || why="sumela-wiki: lint failed to run (stopped with exit $rc: $(printf '%s\n' "$err" | LC_ALL=C awk -v BINMODE=3 'NF { l = $0 } END { print substr(l, 1, 300) }'))"
      printf '%s\n' "$(wiki_safe "$why")" >&2
      [ "$WL_STRICT" = true ] && return 1
      return 0 ;;
  esac
  [ "$rc" -eq 10 ] && return 1
  return 0
}

_wl_args() {
  local a f=""
  _wl_set_mode() { [ -z "$WL_MODE" ] || usage_error "$_wl_usage"; WL_MODE="$1"; }
  while [ $# -gt 0 ]; do
    a="$1"; shift
    case "$a" in
      --staged|--changed|--branch) _wl_set_mode "${a#--}" ;;
      --merges) _wl_set_mode merges
        [ $# -gt 0 ] && [ -n "$1" ] || usage_error "lint: --merges needs a revision range (ORIG_HEAD..HEAD)"
        case "$1" in -*|*[[:cntrl:]]*) usage_error "lint: --merges takes a revision range (ORIG_HEAD..HEAD)" ;; esac
        WL_RANGE="$1"; shift ;;
      --file) _wl_set_mode file
        [ $# -gt 0 ] && [ -n "$1" ] || usage_error "lint: --file needs a path"
        f="$1"; shift ;;
      --summary) WL_SUMMARY=true ;;
      --strict) WL_STRICT=true ;;
      --new-only) WL_NEW=true ;;
      --no-budget) WL_NOBUDGET=true ;;
      --all) WL_ALL=true ;;
      --record-rows) WL_ROWS=true ;;
      *) usage_error "lint: unknown argument '$(wiki_safe "$a")'; $_wl_usage" ;;
    esac
  done
  if [ "$WL_NEW" = true ]; then
    [ "$WL_STRICT" = true ] || usage_error "lint: --new-only goes with --strict"
    case "$WL_MODE" in "") WL_MODE=branch ;; staged|changed|branch) ;; *) usage_error "lint: --strict --new-only takes a diff mode (--branch, --staged or --changed)" ;; esac
  fi
  [ -n "$WL_MODE" ] || WL_MODE=whole
  [ "$WL_MODE" != file ] || _wl_file_arg "$f"
}

# _wl_file_arg <path>: WL_SEL, the page relative to the wiki directory; exit 3 when it is none
_wl_file_arg() {
  local f="${1//\\//}" c d wd
  wd="$(cd -P -- "$WIKI_DIR" 2>/dev/null && pwd "$WIKI_PWD")" || wd=""
  [ -n "$wd" ] || refuse "lint --file: no wiki directory ($(wiki_safe "$WIKI_REL"))"
  for c in "$f" "$WIKI_ROOT/$f" "$WIKI_DIR/$f"; do
    wiki_regular_file "$c" || continue
    case "$c" in */*) d="${c%/*}" ;; *) d=. ;; esac
    d="$(cd -P -- "${d:-/}" 2>/dev/null && pwd "$WIKI_PWD")" || continue
    case "$d/" in "$wd"/*) WL_SEL="$d/${c##*/}"; WL_SEL="${WL_SEL#"$wd"/}" ;; *) continue ;; esac
    case "$WL_SEL" in *.md) return 0 ;; esac
  done
  refuse "lint --file: $(wiki_safe "$1") is no page of the wiki ($(wiki_safe "$WIKI_REL"))"
}

# --- The run ------------------------------------------------------------------------------------

_wl_drop() { [ -n "$RT" ] && [ -d "$RT" ] && rm -rf -- "$RT"; }

# _wl_group <name> <function>: one group of checks in a subshell of its own; its failure is one line
# and leaves the other group's rows standing
_wl_group() {
  local e rc
  e="$( ( "$2" ) 2>&1 )"; rc=$?
  if [ "$rc" -eq 0 ]; then [ -z "$e" ] || printf '%s\n' "$e" >&2; return 0; fi
  WL_FAILED=true
  e="$(printf '%s\n' "$e" | LC_ALL=C awk -v BINMODE=3 'NF { l = $0 } END { sub(/^sumela-wiki: lint failed to run \(/, "", l); sub(/\)$/, "", l); print substr(l, 1, 300) }')"
  wiki_err "lint failed to run (the $1 checks: ${e:-exit $rc})"
}

_wl_load() {  # <module>...: sources lib/wiki-<module>.sh once
  local m
  for m in "$@"; do
    case " $WL_LOADED " in *" $m "*) continue ;; esac
    WL_LOADED="$WL_LOADED $m"
    # shellcheck source=/dev/null
    . "$WIKI_TOOL_DIR/lib/wiki-$m.sh" || internal_error "lib/wiki-$m.sh cannot be read"
  done
}
WL_LOADED=""

_wl_body() {
  local rc=0
  trap '_wl_drop' EXIT
  trap 'exit 129' HUP; trap 'exit 130' INT; trap 'exit 143' TERM
  wiki_work_tree || :                   # outside git: WIKI_TOP_REL "", the page checks still read files
  case "$WL_MODE" in
    staged|changed|branch)
      if ! _wl_diff; then                  # nothing to judge
        [ "$WL_SUMMARY" = false ] || echo "lint --$WL_MODE: clean"
        [ "$WL_STRICT" = true ] && [ "$WL_BLIND" = true ] && return 10
        return 0
      fi ;;
    merges) [ -d "$WIKI_DIR" ] || return 0; _wl_start; _wl_group "merge" _wl_merges ;;
    whole|file)
      [ -d "$WIKI_DIR" ] || { [ "$WL_SUMMARY" = false ] || echo "lint: no wiki"; return 0; }
      _wl_start
      [ "$WL_ROWS" = true ] || _wl_group "page" _wl_whole_pages
      _wl_group "task-record" _wl_whole_records ;;
  esac
  _wl_print; rc=$?
  [ "$WL_FAILED" = false ] || return 11
  [ "$WL_STRICT" = true ] && [ "$WL_BLIND" = true ] && return 10
  return $rc
}

_wl_start() {  # the run directory, what every group needs, the empty rows
  wiki_rt
  _wl_load task
  wiki_budgets_load
  : > "$RT/rows"
}

# _wl_limit <var> <kind> <key> <column>: a budget of the table; 0, no limit, where the row pins nothing
_wl_limit() {
  local _wm_v
  wiki_budget _wm_v "$2" "$3" "$4"
  [ "$_wm_v" != - ] || _wm_v=0
  printf -v "$1" '%s' "$_wm_v"
}

# --- Shared awk ---------------------------------------------------------------------------------

# kindof(p): what a path under the wiki directory is: index, active, search, log, reg (a register),
# page (any other curated page), rec, focus, arch (task compact's archives), sum (a session
# summary), or "" (not checked). SUMP: the summaries directory within the wiki, "x/", or "".
# No function shares its name with a parameter or variable of a program it is part of (POSIX; mawk
# stops on it). unq(s): a path as git prints it, its quoting undone. row(): one finding, a tab in a value as \001.
_WL_AWK='
function kindof(p) {
  if (p !~ /\.md$/ || p ~ /(^|\/)\./) return ""
  if (SUMP != "" && index(p, SUMP) == 1) return "sum"
  if (p == "_INDEX.md" || p ~ /^index\/[^\/]+\.md$/) return "index"
  if (p == "active-project-context.md") return "active"
  if (p == "_SEARCH_INDEX.md") return "search"
  if (p == "_LOG.md") return "log"
  if (p ~ /^_tasks\/[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[a-z0-9][a-z0-9-]*\.md$/) return "rec"
  if (p ~ /^_team\/[^\/]+\/[^\/]+\.md$/) return "focus"
  if (p ~ /^archive\/tasks\/[^\/]+\.md$/) return "arch"
  if (p ~ /(^|\/)_/ || p ~ /(^|\/)archive\// || p ~ /(^|\/)README\.md$/) return ""
  if (p == "architecture-decisions.md" || p == "tech-debt-and-known-issues.md") return "reg"
  return "page" }
function unq(s,   o, i, n, c, d) {
  if (substr(s, 1, 1) != "\"") return s
  o = ""; n = length(s) - 1
  for (i = 2; i <= n; i++) { c = substr(s, i, 1)
    if (c != "\\") { o = o c; continue }
    i++; c = substr(s, i, 1)
    if (c ~ /[0-7]/) { d = substr(s, i, 1) * 64 + substr(s, i + 1, 1) * 8 + substr(s, i + 2, 1); o = o sprintf("%c", d); i += 2 }
    else if (c == "n") o = o "\n"; else if (c == "t") o = o "\t"; else if (c == "r") o = o "\r"
    else if (c == "a") o = o "\007"; else if (c == "b") o = o "\010"; else if (c == "v") o = o "\013"; else if (c == "f") o = o "\014"
    else o = o c }
  return o }
function flat(s) { gsub(/[\t\n]/, "\001", s); return s }
function row(rank, sev, code, cls, path, line, text, fix) {
  print rank "\t" sev "\t" code "\t" cls "\t" flat(path) "\t" line "\t" flat(text) "\t" flat(fix) }
# shq(s): a word for a shell command line, single-quoted when it needs it (_wt_q)
function shq(s) { if (s ~ /^[A-Za-z0-9_.\/:@%+=,-]+$/) return s; gsub(/\047/, "\047\\\\\047\047", s); return "\047" s "\047" }
function plural(n, sg, pl) { return n " " (n == 1 ? sg : pl) }
'

# Rows from the page text: links, table rows, current state's signals. Needs _WIKI_AWK_LOOKUP,
# _WIKI_AWK_PERART (lib/wiki-catalog.sh).
_WL_AWK_TEXT='
# nocode(s): s without `code` spans
function nocode(s) { gsub(/`[^`]*`/, " ", s); return s }
# arts(s, T): the artifact and session-summary targets s links, in T[1..n]; returns n
function arts(s, T,   n, i, j, t, u) { n = 0; u = s
  while ((i = index(u, "](")) > 0) { u = substr(u, i + 2); j = index(u, ")"); if (!j) break
    t = substr(u, 1, j - 1); u = substr(u, j + 1); if (arttarget(t)) { sub(/#.*/, "", t); T[++n] = t } }
  u = s
  while ((i = index(u, "[[")) > 0) { u = substr(u, i + 2); j = index(u, "]]"); if (!j) break
    t = substr(u, 1, j - 1); u = substr(u, j + 2)
    if (wiki_artifact("[[" t "]]")) { sub(/[|#].*/, "", t); T[++n] = trim(t) } }
  return n }
function lastpart(t) { t = trim(t); sub(/^</, "", t); sub(/>$/, "", t); sub(/^.*\//, "", t); return bound(t, 80) }
# cells of a search-index row: a pipe inside a wikilink, a code span or after \ is no cell break
function scells(s, C,   k, a, b, m) {
  gsub(/\\\|/, "\002", s)
  while (match(s, /\[\[[^]|]*\|/)) s = substr(s, 1, RSTART + RLENGTH - 2) "\002" substr(s, RSTART + RLENGTH)
  a = ""; while (match(s, /`[^`]*`/)) { m = substr(s, RSTART, RLENGTH); gsub(/\|/, "\002", m); a = a substr(s, 1, RSTART - 1) m; s = substr(s, RSTART + RLENGTH) }
  s = trim(a s); sub(/^\|/, "", s); sub(/\|$/, "", s)
  return split(s, C, "|") }
# srow(s): a search-index row s: SR_KEY its page ("" for the header, the separator and any other
# line), SR_N its cells, SR_ART 1 for a session summary or an artifact
function srow(s,   C, t) { SR_KEY = ""; SR_N = 0; SR_ART = 0
  if (s !~ /^[ \t]*\|/ || s ~ /^[ \t|:-]+$/) return 0
  SR_N = scells(s, C); t = trim(C[1])
  if (tolower(t) == "page") return 0
  SR_ART = (per_artifact(t) || wiki_artifact(t)) ? 1 : 0
  if (t ~ /\]\(/) { sub(/^.*\]\(/, "", t); sub(/\).*$/, "", t) }
  gsub(/\[\[|\]\]|\*\*|`/, "", t); sub(/[\002#].*$/, "", t); t = trim(t); sub(/\.md$/, "", t)
  SR_KEY = (t == "") ? "?" : t
  return 1 }
# current state'"'"'s signals
function sig_done(s) { s = nocode(s); return index(s, "\342\234\205") || s ~ /^[ \t]*[-*+][ \t]+\[[xX]\]/ || s ~ /~~[^~]+~~/ }
function sig_at(s) { return s ~ /^[ \t]*[-*+][ \t]+(\*\*|__)?@[A-Za-z0-9_][A-Za-z0-9_.-]*([^A-Za-z0-9_.\/-]|$)/ }
function sig_date(s,   d) { if (!match(s, /^[ \t]*([-*+]|#+|[0-9]+[.)])[ \t]+[*_[(]*[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/)) return 0
  d = substr(s, RSTART + RLENGTH - 10, 10); return is_date(d) && d <= TODAY && substr(s, RSTART + RLENGTH, 1) !~ /[0-9]/ }
# this branch'"'"'s name as a whole word; a name without a "/" could be prose, so only when it stands in
# `code`, brackets or parentheses
function sig_branch(s,   p, u, b, e) { if (BRANCH == "") return 0
  u = s; b = " "
  while ((p = index(u, BRANCH)) > 0) { if (p > 1) b = substr(u, p - 1, 1); e = substr(u, p + length(BRANCH), 1)
    if (BRANCH ~ /\// ? (b !~ /[A-Za-z0-9_\/-]/ && e !~ /[A-Za-z0-9_\/-]/) : (b ~ /[`([]/ && e ~ /[]`)]/)) return 1
    b = substr(u, p + length(BRANCH) - 1, 1); u = substr(u, p + length(BRANCH)) }
  return 0 }
'

# --- The diff modes -----------------------------------------------------------------------------

# _wl_git <args>...: git as wiki_git runs it, but with the caller's index (a hook's
# GIT_INDEX_FILE: the index git commit -a and git commit <paths> build), and writing nothing: no
# optional lock, and no index refresh after a git diff of the working tree (that one takes the lock
# whatever GIT_OPTIONAL_LOCKS says); and without git's line-ending warnings, which core.autocrlf=true gives
# for every changed page
_wl_git() {
  ( unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_PREFIX GIT_CONFIG
    [ "$WL_MODE" = staged ] && [ -n "${GIT_INDEX_FILE:-}" ] || unset GIT_INDEX_FILE
    GIT_OPTIONAL_LOCKS=0 GIT_NO_LAZY_FETCH=1 GIT_LITERAL_PATHSPECS=1 exec git -C "$WIKI_TOP" \
      -c core.hooksPath=/dev/null/sumela-wiki-no-hooks -c core.fsmonitor=false -c core.quotepath=off -c core.safecrlf=false -c diff.autoRefreshIndex=false "$@" )
}

# _wl_diff: the change as $RT/raw (git diff --raw) and $RT/tab (kind, status, old blob, new blob, new
# file, quoted path), then the two groups. 1: nothing in the wiki changed.
_wl_diff() {
  local raw others="" p base f
  wiki_work_tree || { WL_BLIND=true; wiki_err "lint --$WL_MODE: $(wiki_safe "$WIKI_ROOT") is not in a git work tree; nothing was checked"; return 1; }
  [ -n "$WIKI_TOP_REL" ] || return 1
  # the wiki's .md files, at any depth: no check reads anything else, and git diffs no large asset
  # (a glob character in the path stands in brackets: git for Windows takes a backslash for a slash)
  WL_SPEC="${WIKI_TOP_REL//\[/[[]}"; WL_SPEC="${WL_SPEC//\\/[\\\\]}"; WL_SPEC="${WL_SPEC//\*/[*]}"; WL_SPEC=":(glob)${WL_SPEC//\?/[?]}/**/*.md"
  case "$WL_MODE" in
    staged) WL_DARGS=(--cached) WL_FROM=HEAD ;;
    *)
      if WL_FROM="$(_wl_git rev-parse -q --verify HEAD^{commit})"; then :
      else WL_FROM="$(_wl_git hash-object -t tree /dev/null)" || internal_error "git hash-object failed"; WL_MODE=changed; fi
      if [ "$WL_MODE" = branch ]; then
        _wl_load bases
        wiki_head_base_find || internal_error "cannot read HEAD and the bases"
        base="${HEAD_SELF_BASE:-$HEAD_BASE}"
        if [ -z "$base" ]; then
          WL_BLIND=true; wiki_err "lint --branch: no base is known here (bases --detect proposes one), so only the uncommitted changes were checked"
        elif p="$(_wl_git merge-base HEAD "$base")" && [ -n "$p" ]; then WL_FROM="$p"
        else
          WL_BLIND=true; wiki_err "lint --branch: HEAD and its base $(wiki_safe "$HEAD_BASE_NAME") have no common commit here (a shallow clone?), so only the uncommitted changes were checked"
        fi
      fi
      WL_DARGS=("$WL_FROM")
      others="$(_wl_git --no-literal-pathspecs ls-files --others --exclude-standard -- "$WL_SPEC")" || internal_error "git ls-files failed" ;;
  esac
  raw="$(_wl_git --no-literal-pathspecs diff "${WL_DARGS[@]}" --raw --no-renames --no-abbrev --no-color --no-ext-diff --no-textconv --ignore-submodules -- "$WL_SPEC")" ||
    internal_error "git diff failed (the wiki's changes)"
  [ -n "$raw$others" ] || return 1
  _wl_start
  p="$(_wl_git rev-parse --path-format=absolute --git-path MERGE_HEAD --git-path CHERRY_PICK_HEAD --git-path rebase-merge --git-path rebase-apply --git-path SQUASH_MSG)" ||
    internal_error "git rev-parse failed (is a merge in progress?)"
  while IFS= read -r f; do
    [ -n "$f" ] && [ -e "$f" ] || continue
    case "$f" in */MERGE_HEAD) WL_BUSY=true ;; */SQUASH_MSG) WL_LAND="${WL_LAND:-a squash merge waits for its commit}" ;; *) WL_LAND="a rebase or cherry-pick is in progress" ;; esac
  done <<EOF
$p
EOF
  if [ "$WL_BUSY" = true ]; then WL_LAND=""; wiki_err "lint --$WL_MODE: a merge is in progress; only W10 is checked"
  elif [ -n "$WL_LAND" ]; then wiki_err "lint --$WL_MODE: $WL_LAND; only W10 and W22 are checked"; fi
  printf '%s\n' "$raw" > "$RT/raw"; printf '%s\n' "$others" > "$RT/others"
  WL_W="$WIKI_TOP_REL/" WL_SUMP="$(_wl_sump)" WL_TOP="$WIKI_TOP" WL_RT="$RT" WL_M="$WL_MODE" LC_ALL=C awk -v BINMODE=3 "$_WL_AWK"'
    BEGIN { W = ENVIRON["WL_W"]; SUMP = ENVIRON["WL_SUMP"]; TOP = ENVIRON["WL_TOP"]; staged = (ENVIRON["WL_M"] == "staged") }
    function out(st, ob, nb, q, sym,   p, k, nf) { p = unq(q); if (index(p, W) != 1) return
      k = kindof(substr(p, length(W) + 1)); if (k == "" || k == "sum" || sym) return
      nf = (st == "D") ? "-" : staged ? ENVIRON["WL_RT"] "/b." nb : (q ~ /^"/) ? "?" : TOP "/" q
      print k "\t" st "\t" (ob ~ /^0+$/ ? "-" : ob) "\t" (st == "D" ? "-" : nb) "\t" nf "\t" q }
    FILENAME == ARGV[1] { if (substr($0, 1, 1) != ":") next
      t = index($0, "\t"); split(substr($0, 2, t - 2), m, " "); st = substr(m[5], 1, 1); if (st == "U") next
      if (st == "T") st = "M"
      out(st, m[3], m[4], substr($0, t + 1), m[2] ~ /^1[26]0000$/); next }
    $0 != "" { out("A", "0", "", $0, 0) }' "$RT/raw" "$RT/others" > "$RT/tab" || internal_error "reading the wiki's changes failed"
  [ -s "$RT/tab" ] || return 1
  # every blob a check reads, once, as a file $RT/b.<id>
  LC_ALL=C awk -v BINMODE=3 -F '\t' -v staged="$( [ "$WL_MODE" = staged ] && echo 1)" '
    $1 == "page" { next }
    { if ($3 != "-" && !s[$3]++) print $3; if (staged && $4 != "-" && !s[$4]++) print $4 }' "$RT/tab" > "$RT/ids"
  if [ -s "$RT/ids" ]; then _wl_blobs "$RT/ids" "$RT/b." || internal_error "git cat-file failed (the changed wiki files)"; fi
  [ "$WL_ROWS" = true ] || _wl_group "page" _wl_diff_pages
  [ "$WL_BUSY" = true ] || _wl_group "task-record" _wl_diff_records
  return 0
}

_wl_sump() { case "$WIKI_SUMMARIES_REL" in "$WIKI_REL"/?*) printf '%s/' "${WIKI_SUMMARIES_REL#"$WIKI_REL"/}" ;; esac; }

# _wl_blobs <file of object names> <prefix>: each blob into <prefix><id> (NUL as \001); 1 when git
# fails or this clone lacks one
_wl_blobs() {
  local st
  _wl_git cat-file --batch < "$1" | LC_ALL=C tr '\000' '\001' | WL_P="$2" LC_ALL=C awk -v BINMODE=3 '
    BEGIN { need = -1 }
    need < 0 { if ($0 ~ /^[0-9a-f]+ blob [0-9]+$/) { split($0, h, " "); f = ENVIRON["WL_P"] h[1]; need = h[3] + 1; printf "" > f; next } bad = 1; next }
    { need -= length($0) + 1; if (need > 0 || $0 != "") print > f; if (need <= 0) { need = -1; close(f) } }
    END { exit bad }'
  st="${PIPESTATUS[*]}"
  [ "$st" = "0 0 0" ]
}

_wl_any() {  # <file> <start>...: 0 when a line of it starts with one of them (a few lines: no process)
  local f="$1" l s
  shift
  while IFS= read -r l; do for s in "$@"; do case "$l" in "$s"*) return 0 ;; esac; done; done < "$f"
  return 1
}
_wl_diff_pages() {
  local br="" task=0 xidx xact xpag xlog ents today
  _wl_any "$RT/tab" index active search log reg page || return 0
  _wl_load entry catalog
  if [ "$WL_BUSY" = false ] && [ -z "$WL_LAND" ] && _wl_any "$RT/tab" "index$WIKI_TAB" "active$WIKI_TAB"; then
    _wt_branch_state
    if [ "$WT_TASKBR" = true ]; then task=1 br="$WT_BRANCH"; fi
  fi
  _wl_limit xidx wiki-page _INDEX.md max_line; _wl_limit xact wiki-page active-project-context.md max_line
  _wl_limit xlog wiki-page _LOG.md max_line; _wl_limit xpag wiki-page '*' max_line
  _wl_limit ents wiki-record log-entry bytes
  _wiki_epoch today && _wiki_iso today "$today" || internal_error "date failed"
  _wl_git --no-literal-pathspecs diff "${WL_DARGS[@]}" -U0 --inter-hunk-context=0 --text --no-renames --src-prefix=a/ --dst-prefix=b/ --no-color --no-ext-diff \
    --no-textconv --ignore-submodules -- "$WL_SPEC" > "$RT/patch" || internal_error "git diff failed (the wiki's added lines)"
  WL_W="$WIKI_TOP_REL/" WL_SUMP="$(_wl_sump)" WL_RT="$RT" WL_BR="$br" WL_TOP="$WIKI_TOP" LC_ALL=C awk -v BINMODE=3 -v today="${today%%T*}" -v task="$task" -v busy="$( [ "$WL_BUSY" = false ] && [ -z "$WL_LAND" ] || echo true)" \
    -v xidx="$xidx" -v xact="$xact" -v xlog="$xlog" -v xpag="$xpag" -v ents="$ents" \
    "$_WIKI_AWK_LOOKUP$_WIKI_AWK_DOC$_WIKI_AWK_ENTRY$_WIKI_AWK_PERART$_WL_AWK$_WL_AWK_TEXT$_WL_AWK_DIFF" "$RT/tab" "$RT/patch" >> "$RT/rows" ||
    internal_error "awk failed reading the wiki's added lines"
}

# The diff-scoped page checks. ARGV: the table, then the patch (-U0). Per file f: AN[f] added lines
# AL (physical number), AT, AH (hunk); RT_[f, text] removed lines not matched yet; per hunk, how many
# removed lines already broke a check (HC[f, hunk, check]), so an edit in place is no news. GONE_[text]:
# the lines over the shortest limit that any page of the wiki lost (W03: a page renamed or split).
_WL_AWK_DIFF='
function maxof(k) { return k == "index" ? xidx : k == "active" ? xact : k == "log" ? xlog : (k == "page" || k == "reg") ? xpag : 0 }
function num(s) { return (s == "" ? 1 : s + 0) }
function credit(f, h, c) { if (HC[f, h, c] > 0) { HC[f, h, c]--; return 1 } return 0 }
# one finding per file, check and reason: the first line (they come in order) and what it names
function hit(f, rank, code, cls, line, why, fix, what,   k) { k = f SUBSEP code SUBSEP why
  if (!(k in HN)) { HO[++NH] = k; HF[k] = f; HR[k] = rank; HCD[k] = code; HCL[k] = cls; HL[k] = line; HW[k] = why (what == "" ? "" : " (" what ")"); HX[k] = fix }
  HN[k]++ }
function removed(f, s,   n, i, T) { REM[f, s]++; ND[f]++
  if (maxof(KD[f]) > 0 && length(s) > maxof(KD[f])) HC[f, H, "long"]++
  if (KD[f] == "index" || KD[f] == "active") { n = arts(no_comments(s), T); for (i = 1; i <= n; i++) OLDT[f, T[i]] = 1 }
  if (KD[f] == "active") { if (sig_done(s)) HC[f, H, "done"]++; if (sig_at(s)) HC[f, H, "at"]++; if (sig_date(s)) HC[f, H, "date"]++; if (sig_branch(s)) HC[f, H, "br"]++ } }
function rows_of(file, CN,   n, i) { split("", CN); n = rd_all(file); if (RD_ERR) return; doc_parse(n)
  for (i = 1; i <= n; i++) if (K[i] == "text" && srow(A[i])) CN[SR_KEY]++ }
function ids_of(file, CN, CL,   k, u) { split("", CN); split("", CL); if (!parse(file)) return
  for (k = 1; k <= ne; k++) { if (EID[k] !~ /^(AD|ADR|TD)-/) continue; u = idnorm(EID[k]); CN[u]++; CL[u] = CL[u] (CL[u] == "" ? "" : ", ") LN[ES[k]] } }
function check(f,   k, n, i, s, a, j, h, T, c, nt, ADDED, OC, NC, OL, NL, OLDN, sz, u, ty, old, art) {
  k = KD[f]; old = (OB[f] == "-") ? "" : ENVIRON["WL_RT"] "/b." OB[f]
  if (k == "reg") {
    ids_of(NF_[f], NC, NL); split("", OC); if (old != "") ids_of(old, OC, OL)
    for (u in NC) if (NC[u] > 1 && NC[u] > OC[u] + 0) row(40, "W", "W10", "-", P[f], 0, u " names " NC[u] " entries (lines " NL[u] ")", "renumber the newer one (entry " substr(P[f], length(W) + 1) " --next-id prints a free ID); a heading that only details its entry starts with another word than the ID") }
  if (busy == "true") return
  split("", OLDN); if (k == "search" && old != "") rows_of(old, OLDN)
  if (k != "page") { n = rd_all(NF_[f]); if (RD_ERR) return; doc_parse(n); for (i = 1; i <= n; i++) AT_[LN[i]] = i }
  split("", ADDED)
  # a boot file this change creates comes from a template: nobody grew it
  if (ST[f] == "A" && k != "page" && k != "reg") return
  for (a = 1; a <= AN[f]; a++) { s = AT[f, a]
    if (REM[f, s] > 0) { REM[f, s]--; if (GONE_[s] > 0) GONE_[s]--; continue }                 # moved within the file
    ADDED[AL[f, a]] = 1
    c = (k == "page") ? "text" : K[AT_[AL[f, a]]]
    if (c == "fm" || c == "fm-open" || c == "fm-close" || c == "blank" || c == "comment") continue
    if (length(s) > maxof(k) && maxof(k) > 0 && !credit(f, AH[f, a], "long")) {
      if (GONE_[s] > 0) GONE_[s]--
      else hit(f, 70, "W03", "B", AL[f, a], "an added line is over " maxof(k) " B", k == "index" ? "one line per page: shorten it to a one-line summary" : k == "log" ? "shorten it, or keep the detail in the session summary" : k == "active" ? "shorten it, or move the detail to a topic page or the task record" : "shorten it, or move the detail to a page of its own; only a plain paragraph can be broken over several lines") }
    if (c == "fence") continue
    if (k == "index" || k == "active") {
      art = 0; nt = arts(no_comments(s), T)
      for (j = 1; j <= nt; j++) if (!((f, T[j]) in OLDT)) { art = 1; break }
      if (art) { hit(f, task ? 60 : 62, task ? "W18" : "W04", task ? "-" : "B", AL[f, a], "an added line links one artifact or session summary", "drop the line: the task record names it (task set --spec|--plan, task session) and catalog specs, plans or summaries lists it", lastpart(T[j])); continue } }
    if (k == "active" && task) { h = AH[f, a]
      if (sig_at(s)) { if (!credit(f, h, "at")) hit(f, 60, "W18", "-", AL[f, a], "an added line is one developer'"'"'s (a \"- @name\" bullet)", "drop it; on the developer'"'"'s request: team focus \"<line>\""); continue }
      if (sig_branch(s)) { if (!credit(f, h, "br")) hit(f, 60, "W18", "-", AL[f, a], "an added line names this branch", "move it to the task record: task continue \"<next step>\" or task note \"<text>\""); continue }
      if (sig_done(s)) { if (!credit(f, h, "done")) hit(f, 60, "W18", "-", AL[f, a], "an added line is a completed item", "drop the line: _LOG.md and the session summary record what is done"); continue }
      if (sig_date(s)) { if (!credit(f, h, "date")) hit(f, 60, "W18", "-", AL[f, a], "an added line is a dated entry", "revise the text in place; the entry belongs in the task record (task note, task decide) or the session summary"); continue } } }
  if (k == "active" && task && AN[f] - ND[f] > 10)
    row(61, "W", "W18", "-", P[f], 0, "this change grows current state by " (AN[f] - ND[f]) " lines", "revise it in place; move the detail to a topic page or the task record")
  if (k == "search") {
    split("", NC); for (i = 1; i <= n; i++) if (K[i] == "text" && srow(A[i])) NC[SR_KEY]++
    for (i = 1; i <= n; i++) { if (!(LN[i] in ADDED) || K[i] != "text" || !srow(A[i])) continue
      if (SR_ART) { hit(f, 64, "W09", "-", LN[i], "an added row is for a session summary or an artifact", "drop the row: curated pages only; catalog summaries --match \"<terms>\" finds it"); continue }
      if (SR_N != 5) { hit(f, 64, "W09", "-", LN[i], "an added row does not have 5 cells", "Page | Type | Tags | Key Terms | Summary; write a pipe inside a cell as \\|"); continue }
      if (NC[SR_KEY] > 1 && NC[SR_KEY] > OLDN[SR_KEY] + 0) hit(f, 64, "W09", "-", LN[i], "an added row repeats a page that has a row", "keep one row per page: revise the row it has", bound(SR_KEY, 80)) } }
  if (k == "log") for (i = 1; i <= n; i++) { if (K[i] != "heading" || LV[i] != 2 || !(LN[i] in ADDED)) continue
      s = A[i]; ty = ""
      if (match(s, /^## \[[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]\] [a-z-]+ \| [^ ]/)) { ty = substr(s, 17, RLENGTH - 20); if (!is_date(substr(s, 5, 10)) || index(" code-commit decision evolve ingest lint migration query ", " " ty " ") == 0) ty = "" }
      if (ty == "") hit(f, 66, "W13", "-", LN[i], "an added entry'"'"'s header does not parse", "## [YYYY-MM-DD] type | topic, type one of code-commit, decision, evolve, ingest, lint, migration, query")
      sz = 0; for (j = i + 1; j <= n && !(K[j] == "heading" && LV[j] <= 2); j++) sz += length(A[j]) + 1
      if (sz > ents) hit(f, 66, "W13", "-", LN[i], "an added entry is over " ents " B", "keep a few bullets; the detail goes to the session summary") } }
BEGIN { W = ENVIRON["WL_W"]; SUMP = ENVIRON["WL_SUMP"]; sump = SUMP; BRANCH = ENVIRON["WL_BR"]; TODAY = today; FS = "\t" }
FILENAME == ARGV[1] { if ($1 ~ /^(rec|focus|arch)$/) next
  f = ++NFILES; KD[f] = $1; ST[f] = $2; OB[f] = $3; NF_[f] = $5; P[f] = unq($6); IX[P[f]] = f
  if ($5 == "?") NF_[f] = ENVIRON["WL_TOP"] "/" P[f]
  if ($2 == "A" && $4 == "") UN[f] = 1
  next }
inold > 0 && substr($0, 1, 1) == "-" { inold--; s = substr($0, 2); sub(/\r$/, "", s); if (length(s) > xidx + 0) GONE_[s]++; if (cur) removed(cur, s); next }
innew > 0 && substr($0, 1, 1) == "+" { innew--; ln++; if (cur) { s = substr($0, 2); sub(/\r$/, "", s); a = ++AN[cur]; AL[cur, a] = ln; AT[cur, a] = s; AH[cur, a] = H }; next }
/^\+\+\+ / { s = substr($0, 5); sub(/\t$/, "", s); s = unq(s); cur = (s ~ /^b\// && (substr(s, 3) in IX)) ? IX[substr(s, 3)] : 0; next }
/^diff --git / { cur = 0; inold = 0; innew = 0; next }
/^@@ -/ { split($0, hh, " "); o = substr(hh[2], 2); m = substr(hh[3], 2); H++
  inold = num(index(o, ",") ? substr(o, index(o, ",") + 1) : ""); innew = num(index(m, ",") ? substr(m, index(m, ",") + 1) : ""); ln = m; sub(/,.*/, "", ln); ln = ln - 1; next }
END {
  for (f = 1; f <= NFILES; f++) { if (ST[f] == "D") continue
    if (UN[f]) { H++; n = rd_all(NF_[f]); if (RD_ERR) continue; for (i = 1; i <= n; i++) { a = ++AN[f]; AL[f, a] = LN[i]; AT[f, a] = A[i]; AH[f, a] = H } }
    split("", AT_); check(f) }
  for (i = 1; i <= NH; i++) { k = HO[i]
    row(HR[k], "W", HCD[k], HCL[k], P[HF[k]], HL[k], HW[k] (HN[k] > 1 ? " (+" plural(HN[k] - 1, "more line", "more lines") ")" : ""), HX[k]) } }'

# --- The record checks of a change (W20, W21, W22, W24) --------------------------------------------

_wl_diff_records() {
  local rec foc hard words mine="" email from
  _wl_any "$RT/tab" rec focus || return 0
  _wl_load task-merge
  _wt_me
  # what a fix names: the commit that holds the text before this change
  from="$WL_FROM"; [ "$from" != HEAD ] || from="$(_wl_git rev-parse -q --verify HEAD^{commit})" || from=""
  _wl_limit rec wiki-record task bytes; _wl_limit hard wiki-record rules-in-force bytes; _wl_limit foc wiki-record focus bytes
  words="$(wiki_git config --get sumela.looseningWords)" || words=""
  # the archives a stub names: this side's (the index, or the working tree) and the old side's
  : > "$RT/arch"
  WL_RT="$RT" LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 == "rec" { if ($3 != "-") print "o\t" ENVIRON["WL_RT"] "/b." $3; if ($5 != "-") print "n\t" $5 }' "$RT/tab" > "$RT/recf"
  LC_ALL=C awk -v BINMODE=3 -F '\t' '{ while ((getline s < $2) > 0) if (s ~ /^- ~~[RDQN][0-9]+~~ .*archive\/tasks\/[0-9a-z-]+\.md\r?$/) { sub(/\r$/, "", s); sub(/^.*archive\/tasks\//, "", s); if (!(($1, s) in S)) { S[$1, s] = 1; print $1 "\t" s } } close($2) }' "$RT/recf" > "$RT/stubs" ||
    internal_error "reading the task records' stubs failed"
  [ ! -s "$RT/stubs" ] || _wl_archives
  if [ "$WL_MODE" = branch ] && [ -n "$WT_ME" ] && [ -z "$WL_LAND" ]; then
    # W20 with --branch: only what my own commits and my working tree changed
    email="$(wiki_git config --get user.email)" || email=""
    { _wl_git log --first-parent --no-merges --format='@%ae' --name-only "$WL_FROM..HEAD" -- "$WIKI_TOP_REL/_tasks/" "$WIKI_TOP_REL/_team/" &&
        echo "@$email" && _wl_git diff --name-only --no-renames --no-ext-diff HEAD -- "$WIKI_TOP_REL/_tasks/" "$WIKI_TOP_REL/_team/" &&
        cat "$RT/others"; } > "$RT/log" || internal_error "git log failed (whose edits these are)"
    WL_E="$email" LC_ALL=C awk -v BINMODE=3 '/^@/ { me = (substr($0, 2) == ENVIRON["WL_E"]); next } me && $0 != "" { print }' "$RT/log" > "$RT/mine"
    mine="$RT/mine"
  fi
  WL_W="$WIKI_TOP_REL/" WL_TOP="$WIKI_TOP" WL_RT="$RT" WL_ME="$WT_ME" WL_MINE="$mine" WL_WORDS="$words" WL_FROM="${from:0:12}" \
    LC_ALL=C awk -v BINMODE=3 -v recb="$rec" -v hard="$hard" -v focb="$foc" -v land="${WL_LAND:+1}" -v staged="$( [ "$WL_MODE" = staged ] && echo 1)" \
    "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WT_AWK_ENT$_WT_AWK_LOOSE$_WTM_AWK_LIB$_WL_AWK$_WL_AWK_REC$_WL_AWK_RECDIFF" "$RT/tab" > "$RT/rec.out" ||
    internal_error "comparing the task records failed"
  _wl_slugs "$RT/rec.out" >> "$RT/rows"
}

# _wl_slugs <rows>: the rows, each "slug<TAB><path><TAB><file name><TAB><branch>" line replaced by
# its W21 finding when the name is not the branch's slug (lib/wiki-team.sh's, in a subshell of its
# own: that module and lib/wiki-task-merge.sh name helpers alike)
_wl_slugs() {
  local t p n b d to fix sev=W rank=50
  case "$WL_MODE" in whole|file) sev=I rank=121 ;; esac
  : > "$RT/slugs"
  while IFS= read -r t; do case "$t" in "slug$WIKI_TAB"*) printf '%s\n' "$t" >> "$RT/slugs" ;; *) printf '%s\n' "$t" ;; esac; done < "$1"
  [ -s "$RT/slugs" ] || return 0
  (
    . "$WIKI_TOOL_DIR/lib/wiki-team.sh" || internal_error "lib/wiki-team.sh cannot be read"
    while IFS="$WIKI_TAB" read -r t p n b; do
      _wtm_slug "$b"
      [ "$WTM_SLUG.md" != "$n" ] || continue
      d="${p%/*}"; to="$d/$WTM_SLUG.md"; d="${d##*/}"
      if [ -n "${WT_ME:-}" ] && [ "$d" != "$WT_ME" ]; then fix="tell its owner"
      elif if [ "$WL_MODE" = staged ]; then _wl_git ls-files --error-unmatch -- "$to" > /dev/null 2>&1; else [ -e "$WIKI_TOP/$to" ]; fi; then
        fix="that branch has its focus file ($WTM_SLUG.md) already: remove this one"
        if _wl_git ls-files --error-unmatch -- "$p" > /dev/null 2>&1; then fix="$fix: git rm -f -- $(_wt_q "$p")"; else fix="$fix: rm -- $(_wt_q "$p")"; fi
      elif _wl_git ls-files --error-unmatch -- "$p" > /dev/null 2>&1; then fix="git mv -- $(_wt_q "$p") $(_wt_q "$to")"
      else fix="mv -- $(_wt_q "$p") $(_wt_q "$to")"; fi
      printf '%s\t%s\tW21\t-\t%s\t0\tits name is not the slug of the branch it names\t%s\n' "$rank" "$sev" "$p" "$fix"
    done < "$RT/slugs"
  )
}

# _wl_archives: $RT/arch, "<o|n><TAB><name><TAB><file>" for each archive a stub names that its side
# holds: n the index (--staged) or the working tree, o the tree the change starts from; and
# "d<TAB><name>" for one the index lacks but the working tree holds
_wl_archives() {
  local side name spec out
  : > "$RT/arch.q"
  while IFS="$WIKI_TAB" read -r side name; do
    if [ "$side" = n ] && [ "$WL_MODE" != staged ]; then
      wiki_regular_file "$WIKI_DIR/archive/tasks/$name" && printf 'n\t%s\t%s\n' "$name" "$WIKI_DIR/archive/tasks/$name" >> "$RT/arch"
      continue
    fi
    if [ "$side" = n ]; then spec=":0"; wiki_regular_file "$WIKI_DIR/archive/tasks/$name" && printf 'd\t%s\n' "$name" >> "$RT/arch"; else spec="$WL_FROM"; fi
    printf '%s\t%s\t%s:%s/archive/tasks/%s\n' "$side" "$name" "$spec" "$WIKI_TOP_REL" "$name" >> "$RT/arch.q"
  done < "$RT/stubs"
  [ -s "$RT/arch.q" ] || return 0
  LC_ALL=C cut -f3 "$RT/arch.q" > "$RT/arch.in" || internal_error "reading the names of the task archives failed"
  out="$(_wl_git cat-file --batch-check='%(objectname) %(objecttype)' < "$RT/arch.in" 2>/dev/null)" || internal_error "git cat-file failed (the task archives)"
  printf '%s\n' "$out" | LC_ALL=C awk -v BINMODE=3 '$2 == "blob" { print $1 }' | LC_ALL=C sort -u > "$RT/arch.ids"
  if [ -s "$RT/arch.ids" ]; then _wl_blobs "$RT/arch.ids" "$RT/b." || internal_error "git cat-file failed (the task archives)"; fi
  printf '%s\n' "$out" | WL_RT="$RT" LC_ALL=C awk -v BINMODE=3 'NR == FNR { q[++n] = $0; next } { k++; if ($2 == "blob") { split(q[k], f, "\t"); print f[1] "\t" f[2] "\t" ENVIRON["WL_RT"] "/b." $1 } }' "$RT/arch.q" - >> "$RT/arch"
}

# A record or focus file read into globals: loadrec(t, way, file) (way: o the old side, n the new):
# its entries as THE ROWS of lib/wiki-task-merge.sh (etadd, etfold), owner RO[t], created RC[t],
# size RZ[t], the rules in force RB[t] (bytes), the lines per ID CNTL[t, ID], and the ID list
# IDL[t, 1..NIDL[t]].
_WL_AWK_REC='
function rdline(s) { sub(/\r$/, "", s); return s }
function loadarch(   r, f, s, lt) { while (more_(getline r < (ENVIRON["WL_RT"] "/arch"))) { split(r, f, "\t"); lt = ""
    if (f[1] == "d") { ONDISK[f[2]] = 1; continue }
    while ((getline s < f[3]) > 0) { s = rdline(s); if (s ~ /^## /) { lt = letter(s); continue }
      if (!isentry(s, lt)) continue; parse(s, lt); if (!P_STUB && !((f[1], f[2], lt, P_ID) in ARID)) ARID[f[1], f[2], lt, P_ID] = P_IDENT }
    close(f[3]) }
  close(ENVIRON["WL_RT"] "/arch") }
function loadrec(t, way, file,   s, n, fm, lt, sid, sn, k) { n = 0; fm = 0; lt = ""; split("", sn); RZ[t] = 0; RB[t] = 0; RO[t] = ""; RC[t] = ""; EN[t] = 0; NIDL[t] = 0
  while ((getline s < file) > 0) { s = rdline(s); n++
    if (n == 1) sub(/^\357\273\277/, "", s)
    RZ[t] += length(s) + 1
    if (n == 1 && s == "---") { fm = 1; continue }
    if (fm) { if (s == "---") { fm = 0; continue }
      k = fmkey(s); if (k in sn) continue; sn[k] = 1
      if (k == "owner_key") RO[t] = fmval(s); else if (k == "created") RC[t] = fmval(s)
      continue }
    if (s ~ /^## /) { lt = letter(s); continue }
    if (lt == "R" && s ~ /^- R[0-9]+ \302\267 /) RB[t] += length(s) + 1
    if (!isentry(s, lt)) continue
    parse(s, lt); if (CNTL[t, P_ID]++ == 0) IDL[t, ++NIDL[t]] = P_ID
    sid = ""; if (P_STUB) { sid = stubfile(s); sid = ((way, sid, lt, P_ID) in ARID) ? ARID[way, sid, lt, P_ID] : "" }
    etadd(t, lt, s, sid) }
  close(file); etfold(t) }
function loadfocus(file,   s, n, fm, k, sn) { FK_ = ""; FB_ = ""; FZ_ = 0; n = 0; fm = 0; split("", sn)
  while ((getline s < file) > 0) { s = rdline(s); n++; if (n == 1) sub(/^\357\273\277/, "", s); FZ_ += length(s) + 1
    if (n == 1 && s == "---") { fm = 1; continue }
    if (!fm) continue
    if (s == "---") { fm = 0; continue }
    k = fmkey(s); if (k in sn) continue; sn[k] = 1
    if (k == "developer_key") FK_ = fmval(s); else if (k == "branch") FB_ = fmval(s) }
  close(file) }
# the two size advices: no rule is retired, and none reworded, but on the user'"'"'s word
function COMPACTFIX(key) { return "task compact " key "; when it has nothing to move, no more is needed now: prune notes that no longer help (task prune N<n> --task " key " \"<why>\"), and task compact moves them 7 days on" }
function MERGEFIX() { return "ask the user which related rules to merge; only on their word lift those (task lift) and record the merged rule as the user words it (task rule)" }
function join(l, s) { return l == "" ? s : l ", " s }
# idlist(l): at most 8 IDs of a ", " list
function idlist(l,   n, a, i, o) { n = split(l, a, ", "); if (n <= 8) return l; o = a[1]; for (i = 2; i <= 8; i++) o = o ", " a[i]; return o ", +" (n - 8) " more" }
'

# The change, record by record. The pairing is verify-merge's (ematch): a row of the old text that
# no row of the new one pairs with is lost.
_WL_AWK_RECDIFF='
# was(p): the older text of the file p, as a command that prints it
function was(p) { return "git show " shq(FROMC ":" p) }
function mine(p) { return MINEF == "" || (p in MINE) }
function owned(o) { return ME == "" || o == "" || o == "-" || o == ME }
# strikecmd(id, key): the command that strikes one entry, runnable as it reads but for what only a
# person can fill in
function strikecmd(id, key,   L, k) { L = substr(id, 1, 1); k = " --task " key
  return L == "R" ? "task lift " id k " \"<why>\"" : L == "D" ? "task supersede " id " --by D<m>" k " \"<why>\"" : L == "Q" ? "task resolve " id k " \"<answer>\"" : "task prune " id k " \"<why>\"" }
# letters(l): the letters of a ", " list of IDs; FIRSTID[letter] its first ID
function letters(l,   n, a, i, c, o) { split("", FIRSTID); o = ""; n = split(l, a, ", ")
  for (i = 1; i <= n; i++) { c = substr(a[i], 1, 1); if (!(c in FIRSTID)) { FIRSTID[c] = a[i]; o = o c } }
  return o }
# strikes(l, key): the strike command of the first ID of each letter
function strikes(l, key,   ls, i, o) { ls = letters(l); o = ""; for (i = 1; i <= length(ls); i++) o = o (i > 1 ? "; " : "") strikecmd(FIRSTID[substr(ls, i, 1)], key); return o }
# afterlost(l, key), afterrew(l, key): what comes after the old text is back, and on whose word
function afterlost(l, key,   ls) { ls = letters(l)
  return ". " (ls == "R" ? "Only if the user dropped it: " : ls == "D" ? "Only if a later decision replaced it: " : ls == "Q" ? "Only if it is answered: " : ls == "N" ? "Only if it no longer helps: " : "Strike one only if it no longer holds, a rule only if the user dropped it: ") strikes(l, key) }
function afterrew(l, key,   ls) { ls = letters(l)
  return ". " (ls == "N" ? "Only if it no longer helps: " strikes(l, key) ", then the new note: task note --task " key " \"<text>\"" : \
    "Only if the user changed it: strike the old one (" strikes(l, key) ") and record the user'"'"'s own words as a new entry (" (ls == "R" ? "task rule" : ls == "D" ? "task decide, before the supersede" : ls == "Q" ? "task question" : "task rule, decide, question or note") " --task " key " \"<their words>\")") }
# negated(t, p, w): whether a negation takes back the loosening word w at position p of the
# lowercased rule t (THE CHECKS, W24)
function negated(t, p, w,   u, n, a, i, k, wide) { u = substr(t, 1, p - 1)
  # "no tests may be deleted, disabled or skipped": the word is what no test may be
  if (u ~ /(^|[^a-z])no tests? (may|must|can|should) (ever )?be ([a-z]+(,|,? (or|nor|and)) )*$/) return 1
  gsub(/\342\200\231/, "\047", u); sub(/^.*[.;:,()]/, "", u); sub(/^.*\342\200\224/, "", u)
  n = split(u, a, /[ \t]+/); wide = (w ~ /^without /)
  for (i = n; i >= 1; i--) { k = a[i]; gsub(/^[^a-z]+|[^a-z]+$/, "", k); if (k == "") continue
    if (k ~ /^(never|not|no|cannot|don\047t|dont|mustn\047t|can\047t|shouldn\047t|won\047t|nobody|avoid|forbidden|prohibited)$/) {
      # an if before it: the negation belongs to the condition ("if CI is not green merge without review")
      if (wide || w == "--no-verify") for (i--; i >= 1; i--) if (a[i] ~ /^(if|when|unless)$/) return 0
      return 1 }
    if (wide) { if (k ~ /^(if|when|unless|but|so|just|simply|instead)$/) return 0 }
    else if (k !~ /^(be|been|ever|to|just|simply)$/ && !(w == "--no-verify" && k ~ /^(use|uses|using|commit|commits|committing|push|pushes|pushing|merge|merges|merging|pass|run|git|with|via|the|a|any|flag|on|to|from|main|master|and|or)$/)) return 0 }
  return 0 }
# protects(s): s, from "no test" on, forbids harming the tests, or a test from reaching out
function protects(s) { return s ~ /^no tests? (may|must|can|should) (ever )?(be (deleted|removed|dropped|skipped|disabled|weakened|muted|silenced|ignored|commented|marked)|(hit|touch|call|reach|access|depend|rely|sleep))[^a-z]/ }
function loosein(txt,   t, i, p) { t = " " tolower(txt) " "
  for (i = 1; i <= NLW; i++) { p = 1; while ((p = loose_find(t, LW[i], p)) > 0) {
      if (!(LW[i] == "no test" && protects(substr(t, p))) && !negated(t, p, LW[i])) return LW[i]
      p++ } }
  return "" }
# over(z): how many 2,000 B steps a record of z bytes is over its budget (1: just over)
function over(z) { return z > recb + 0 ? 1 + int((z - recb) / 2000) : 0 }
function dorec(i,   o, n, p, q, j, m, id, lost, rew, strk, by, arc, dup, key, cnt, w, path, x, z, c, mx, zz, l1, old, own) {
  o = "o" i; n = "n" i; path = P[i]; old = path; key = path; sub(/^.*\//, "", key); sub(/\.md$/, "", key)
  if (OF[i] != "") loadrec(o, "o", OF[i]); else { EN[o] = 0; NIDL[o] = 0; RO[o] = ""; RZ[o] = 0; RB[o] = 0 }
  if (NW[i] != "") loadrec(n, "n", NW[i]); else { EN[n] = 0; NIDL[n] = 0; RO[n] = ""; RZ[n] = 0; RB[n] = 0
    # deleted: a record of the same task added beside it is its new name
    for (j = 1; j <= NR_; j++) if (KN[j] == "rec" && ST[j] == "A" && !(j in TAKEN)) { if (!(j in LOADED)) { LOADED[j] = 1; loadrec("t" j, "n", NW[j]) }; if (RC["t" j] != "" && RC["t" j] == RC[o]) { TAKEN[j] = 1; n = "t" j; path = P[j]; key = path; sub(/^.*\//, "", key); sub(/\.md$/, "", key); break } }
    if (n == "n" i) { cnt = 0; for (q = 1; q <= EN[o]; q++) if (!((o, q) in EDEAD)) cnt++
      z = ((getline c < (ENVIRON["WL_TOP"] "/" path)) >= 0); close(ENVIRON["WL_TOP"] "/" path)   # git rm --cached: the file stands, maybe with edits
      row(10, "W", "W22", "-", path, 0, "the record is deleted, " plural(cnt, "entry", "entries") " with it", "git restore --source=" FROMC " --staged" (z ? "" : " --worktree") " -- " shq(path) "; a finished task is closed" (owned(RO[o]) ? " (task close " key ")" : " by its owner") ", never deleted") } }
  # W20: whose record; a change of owner_key is the handover itself
  x = (OF[i] == "") ? RO[n] : RO[o]
  own = owned(x)
  if (!land && !own && (mine(path) || mine(old)) && (OF[i] == "" || NW[i] == "" || RO[n] == RO[o]))
    row(20, "W", "W20", "A", path, 0, "this change edits a record that belongs to " wiki_cut(san(u8fix(x)), 40) " (expected after task merge --from or --repair)", "tell its owner; only if the user asks you to take the task over: task set --task " key " --owner " ME)
  if (n == "n" i && NW[i] == "") return
  if (OF[i] != "") {
    p = o "|" n; ematch(o, n, p)
    for (q = 1; q <= EN[o]; q++) { if ((o, q) in EDEAD) continue; id = EID[o, q]
      if (!((p, q) in PA)) {
        x = 0; w = ""                                   # another row of the new text under that ID
        for (m = 1; m <= EN[n]; m++) if (!((n, m) in EDEAD) && index(" " EIDS[n, m] " ", " " id " ")) { x = 1; if (EU[n, m]) { w = stubfile(ELN[n, m, 1]) } }
        if (EU[o, q] && x) continue
        if (w != "") { arc = join(arc, id); ARCN = w } else if (x) rew = join(rew, id); else lost = join(lost, id)
        continue }
      m = PA[p, q]; rowstate(o, q); z = RST; c = RUSER; rowstate(n, m)
      if (z && !RST) strk = join(strk, id)
      if (c && !RUSER && !RSTUB) by = join(by, id) }
    if (lost != "") row(10, "W", "W22", "-", path, 0, "the record lost " idlist(lost) ": an entry is struck through, never deleted", "put the line back (" was(old) ")" (own ? afterlost(lost, key) : ""))
    if (rew != "") row(11, "W", "W22", "-", path, 0, "the text of " idlist(rew) " was rewritten in place", "put the old line back (" was(old) ")" (own ? afterrew(rew, key) : ""))
    if (arc != "") row(12, "W", "W22", "-", path, 0, idlist(arc) " became a stub, but this change does not hold " ARCN, (ARCN in ONDISK) ? "add the archive to the commit: git add -- " shq(W "archive/tasks/" ARCN) : "that archive is not here, so put the line back (" was(old) "); task compact --task " key " writes a stub and its archive together")
    if (strk != "") row(13, "W", "W22", "-", path, 0, "the strike of " idlist(strk) " is gone: a lifted entry reads as in force", "put the struck line back (" was(old) ")" (own ? ". Only if the user wants it in force again, after that: " (substr(strk, 1, 1) == "R" ? "task rule" : substr(strk, 1, 1) == "D" ? "task decide" : substr(strk, 1, 1) == "Q" ? "task question" : "task note") " --reinstate --task " key " \"<its text>\"" : ""))
    if (by != "") row(14, "W", "W22", "-", path, 0, "the user'"'"'s confirmation of " idlist(by) " is gone", "put the line back (" was(old) ")") }
  # an ID twice, or one entry in force under two IDs, that the old text did not have so
  for (q = 1; q <= NIDL[n]; q++) { id = IDL[n, q]; if (CNTL[n, id] > 1 && CNTL[n, id] > CNTL[o, id] + 0) dup = join(dup, id) }
  if (dup != "") row(15, "W", "W22", "-", path, 0, "the record holds " idlist(dup) " more than once", "task merge --repair " key)
  for (m = 1; m <= EN[n]; m++) { if ((n, m) in EDEAD) continue; c = split(EIDS[n, m], zz, " "); if (c < 2) continue
    mx = 1; for (q = 1; q <= EN[o]; q++) if (!((o, q) in EDEAD) && EL[o, q] == EL[n, m] && EX[o, q] == EX[n, m] && split(EIDS[o, q], zz, " ") > mx) mx = split(EIDS[o, q], zz, " ")
    if (c > mx) { l1 = EIDS[n, m]; gsub(/ /, " and ", l1); row(16, "W", "W22", "-", path, 0, "the record holds one entry as " l1, "task merge --repair " key) } }
  if (land) return
  # W24: a rule in force that the old text did not hold
  for (m = 1; m <= EN[n]; m++) { if (((n, m) in EDEAD) || EL[n, m] != "R" || EU[n, m] || (OF[i] != "" && ((p, m) in PB))) continue
    rowstate(n, m); if (RST) continue
    parse(ELN[n, m, 1], "R"); x = loosein(P_TXT); if (x == "") continue
    row(30, "W", "W24", "A", path, 0, "new rule " EID[n, m] " holds a loosening word (\"" x "\")", own ? "unless the user already confirmed it, ask now, and act on it only after that; if the user drops it: " strikecmd(EID[n, m], key) : "tell its owner: it needs the user'"'"'s fresh confirmation") }
  # sizes: only when this change made them so
  if (over(RZ[n]) > over(RZ[o])) row(55, "W", "W22", "B", path, 0, "the record is " RZ[n] " B, over its " recb " B budget", own ? COMPACTFIX(key) : "tell its owner")
  if (RB[n] > hard + 0 && RB[n] > RB[o]) row(56, "W", "W22", "B", path, 0, "its rules in force are " RB[n] " B, over the " hard " B the digest prints whole", own ? MERGEFIX() : "tell its owner") }
# A focus file: whose directory it is in decides whose it is; in my own, another developer_key is a
# line to correct
function dofocus(i,   path, d, nm, ok, os, q) { path = P[i]; q = shq(path); nm = path; sub(/^.*\//, "", nm); d = substr(path, 1, length(path) - length(nm) - 1); sub(/^.*\//, "", d)
  ok = ""; os = 0; if (OF[i] != "") { loadfocus(OF[i]); ok = FK_; os = FZ_ }
  FK_ = ""; FB_ = ""; FZ_ = 0; if (NW[i] != "") loadfocus(NW[i])
  if (d != ME && ME != "" && mine(path)) {
    row(21, "W", "W20", "A", path, 0, "this change edits a focus file that belongs to " wiki_cut(san(u8fix(d)), 40), "only its owner'"'"'s sessions write it: " (OF[i] != "" ? "git restore --source=" FROMC " --staged --worktree -- " q : staged ? "git rm --cached -- " q " leaves it out of the commit" : UNT[i] ? "rm -- " q : "git rm -f -- " q)); return }
  if (NW[i] == "") return
  if (ME != "" && d == ME && FK_ != "" && FK_ != ME && mine(path)) {
    row(21, "W", "W20", "A", path, 0, "this change writes a focus file for " wiki_cut(san(u8fix(FK_)), 40) " into your directory", "set its developer_key line to " ME); return }
  if (FK_ != d) row(50, "W", "W21", "-", path, 0, "its developer_key is not its directory'"'"'s name: the team view leaves it out", owned(d) ? "set its developer_key line to " d : "tell its owner")
  else if (FB_ != "") print "slug\t" flat(path) "\t" flat(nm) "\t" flat(FB_)
  if (FZ_ > focb + 0 && FZ_ > os) row(51, "W", "W21", "B", path, 0, "the focus file is " FZ_ " B, over its " focb " B budget", owned(d) ? "on its branch: team focus \"<one short line>\" replaces it" : "tell its owner") }
BEGIN { FS = "\t"; entinit(); W = ENVIRON["WL_W"]; ME = ENVIRON["WL_ME"]; MINEF = ENVIRON["WL_MINE"]; loadarch()
  FROMC = ENVIRON["WL_FROM"]
  if (MINEF != "") while (more_(getline s < MINEF)) MINE[unq(s)] = 1
  NLW = split(LOOSE_WORDS, LW, "|")
  n = split(ENVIRON["WL_WORDS"], a, ","); for (i = 1; i <= n; i++) { s = tolower(a[i]); sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); if (s != "") LW[++NLW] = s } }
$1 == "rec" || $1 == "focus" { i = ++NR_; KN[i] = $1; ST[i] = $2; OF[i] = ($3 == "-") ? "" : ENVIRON["WL_RT"] "/b." $3; NW[i] = ($5 == "-") ? "" : $5; P[i] = unq($6); UNT[i] = ($4 == ""); if ($5 == "?") NW[i] = ENVIRON["WL_TOP"] "/" P[i] }
END { for (i = 1; i <= NR_; i++) if (KN[i] == "rec" && ST[i] == "D") dorec(i)
  for (i = 1; i <= NR_; i++) if (KN[i] == "rec" && ST[i] != "D" && !(i in TAKEN)) dorec(i)
  for (i = 1; i <= NR_; i++) if (KN[i] == "focus" && !land) dofocus(i) }'

# --- The merges of a range ------------------------------------------------------------------------

_wl_merges() {
  _wl_load task-merge
  wiki_work_tree || internal_error "$(wiki_safe "$WIKI_ROOT") is not in a git work tree"
  wiki_task_merge_main verify-merge --unrepaired "$WL_RANGE" > "$RT/merges" 2> "$RT/merges.err" || { cat "$RT/merges.err" >&2; exit 1; }
  WL_W="$WIKI_TOP_REL/" LC_ALL=C awk -v BINMODE=3 "$_WL_AWK"'
    { k = $2; t = $0; sub(/^record [^ ]+ /, "", t)
      row(10, "W", "W22", "-", ENVIRON["WL_W"] "_tasks/" k ".md", 0, "a merge left it wrong: " t, "task merge --repair " k ", then commit the record") }' "$RT/merges" >> "$RT/rows"
}

# --- The whole wiki -------------------------------------------------------------------------------

_wl_whole_pages() {
  local d n p upd cut30 lands="" xidx xact xlog xpag bidx bsub bact bsrc bpag breg lidx lact
  _wl_load entry catalog
  _wl_limit xidx wiki-page _INDEX.md max_line; _wl_limit xact wiki-page active-project-context.md max_line
  _wl_limit xlog wiki-page _LOG.md max_line; _wl_limit xpag wiki-page '*' max_line
  _wl_limit bidx wiki-page _INDEX.md bytes; _wl_limit bsub wiki-page 'index/*' bytes
  _wl_limit bact wiki-page active-project-context.md bytes; _wl_limit bsrc wiki-page _SEARCH_INDEX.md bytes
  _wl_limit bpag wiki-page '*' bytes; _wl_limit breg wiki-page registers bytes
  _wl_limit lidx wiki-page _INDEX.md lines; _wl_limit lact wiki-page active-project-context.md lines
  cut30="$(_wt_days_ago 30)" || internal_error "date failed"
  wiki_lookup_md_files "$WIKI_DIR" deep > "$RT/files" || internal_error "cannot list the wiki's pages"
  # the artifacts folders that hold something
  : > "$RT/artd"
  for d in "$(wiki_lookup_artifacts)"/*/; do
    d="${d%/}"; n="${d##*/}"
    [ -d "$d" ] && [ ! -L "$d" ] || continue
    for p in "$d"/*; do [ -e "$p" ] && { printf '%s\n' "$n" >> "$RT/artd"; break; }; done
  done
  WL_D="$WIKI_DIR/" WL_W="$(_wl_wrel)" WL_SUMP="$(_wl_sump)" WL_RT="$RT" LC_ALL=C awk -v BINMODE=3 -v today="$(date -u +%Y-%m-%d)" -v cut30="$cut30" \
    -v xidx="$xidx" -v xact="$xact" -v xlog="$xlog" -v xpag="$xpag" -v bidx="$bidx" -v bsub="$bsub" -v bact="$bact" -v bsrc="$bsrc" \
    -v bpag="$bpag" -v breg="$breg" -v lidx="$lidx" -v lact="$lact" \
    "$_WIKI_AWK_LOOKUP$_WIKI_AWK_DOC$_WIKI_AWK_ENTRY$_WIKI_AWK_PERART$_WL_AWK$_WL_AWK_TEXT$_WL_AWK_WHOLE" < "$RT/files" >> "$RT/rows" ||
    internal_error "awk failed reading the wiki's pages"
  [ -f "$RT/links" ] || : > "$RT/links"
  # a relative link that leaves the wiki, or names no page of it, is looked up on disk
  LC_ALL=C awk -v BINMODE=3 -F '\t' '$7 == "check" && !s[$6]++ { print $6 }' "$RT/links" > "$RT/check"
  while IFS= read -r p; do [ -e "$WIKI_DIR/$p" ] || printf '%s\n' "$p"; done < "$RT/check" > "$RT/gone"
  WL_W="$(_wl_wrel)" WL_SEL="$WL_SEL" LC_ALL=C awk -v BINMODE=3 -F '\t' "$_WL_AWK$_WL_AWK_LINKS" "$RT/gone" "$RT/links" >> "$RT/rows" ||
    internal_error "awk failed resolving the wiki's links"
  # W07: current state not revised for 30 days while the base moved on
  upd=""; [ -f "$RT/upd" ] && IFS= read -r upd < "$RT/upd"
  if [ -n "$upd" ] && [[ "$upd" < "$cut30" ]] && wiki_work_tree && wiki_head_base_find && [ -n "$FIRST_BASE" ]; then
    lands="$(wiki_git rev-list --count --first-parent --merges --since="$upd" "$FIRST_BASE")" || lands=""
    case "$lands" in ''|0|*[!0-9]*) ;; *)
      printf '%s\tI\tW07\t-\t%sactive-project-context.md\t0\tlast revised %s; %s merges into the base since\tnothing when it still holds; else revise it in place at the next finish\n' \
        107 "$(_wl_wrel)" "$upd" "$lands" >> "$RT/rows" ;;
    esac
  fi
  return 0
}

_wl_wrel() { if [ -n "$WIKI_TOP_REL" ]; then printf '%s/' "$WIKI_TOP_REL"; else printf '%s/' "$WIKI_REL"; fi; }

# The whole-file page checks. stdin: the pages' paths. Into $RT/links, one line per link of a
# curated page: <kind><TAB><file><TAB><line><TAB>w|m<TAB><as shown><TAB><target path><TAB>ok|miss|check,
# then lines whose first field starts with "=": a curated page, whether there is an _INDEX.md, an
# artifacts folder it does not name, the page an index line lists first;
# into $RT/upd, current state's date_updated.
_WL_AWK_WHOLE='
function info(n, code, cls, f, line, text, fix) { row(100 + n, "I", code, cls, W REL[f], line, text, fix) }
function norm(p,   a, n, i, o, m, B) { n = split(p, a, "/"); m = 0
  for (i = 1; i <= n; i++) { if (a[i] == "" || a[i] == ".") continue
    if (a[i] == ".." && m > 0 && B[m] != "..") { m--; continue }
    B[++m] = a[i] }
  o = ""; for (i = 1; i <= m; i++) o = o (i > 1 ? "/" : "") B[i]
  return o }
function pct(s,   o, i, h) { if (!index(s, "%")) return s
  o = ""; while (match(s, /%[0-9A-Fa-f][0-9A-Fa-f]/)) { h = tolower(substr(s, RSTART + 1, 2)); i = (index("0123456789abcdef", substr(h, 1, 1)) - 1) * 16 + index("0123456789abcdef", substr(h, 2, 1)) - 1
    o = o substr(s, 1, RSTART - 1) (i > 0 ? sprintf("%c", i) : ""); s = substr(s, RSTART + 3) }
  return o s }
function link(f, line, ty, shown, path, st, pos,   k) { print KIND[f] "\t" flat(REL[f]) "\t" line "\t" ty "\t" flat(cut(shown, 120)) "\t" flat(path) "\t" st > LINKS
  k = flat(REL[f]) SUBSEP line; if (!(k in FPOS) || pos < FPOS[k]) { FPOS[k] = pos; FTGT[k] = (st == "ok") ? flat(path) : "-" } }
function example(t) { return t ~ /[<>{}]|YYYY|XX|NN|\.\.\.|\342\200\246/ }
function links_of(f, line, s,   i, j, t, d, l, p, o) {
  s = nocode(no_comments(s)); d = REL[f]; if (!sub(/\/[^\/]*$/, "", d)) d = ""; p = s
  while ((i = index(p, "[[")) > 0) { o = length(s) - length(p) + i; p = substr(p, i + 2); j = index(p, "]]"); if (!j) break
    t = substr(p, 1, j - 1); p = substr(p, j + 2); l = t; sub(/\\?[|#].*$/, "", t); t = trim(t); sub(/\.md$/, "", t)
    if (t == "" || example(t) || t ~ /\.[A-Za-z0-9]+$/) continue
    if (KIND[f] == "active" && t ~ /^(domain-entities|tech-debt-and-known-issues|api-registry)$/ && !(t in SUF)) continue   # the v0.19 template links them before a project has them, and installs keep that page
    l = tolower(t)
    if (l in SUF) { link(f, line, "w", "[[" t "]]", SUF[l], "ok", o); continue }
    if (t ~ /^\.\.?\//) { l = norm(d "/" t); if (l ~ /^\.\.\//) { link(f, line, "w", "[[" t "]]", l ".md", "check", o); continue } if (tolower(l) in SUF) { link(f, line, "w", "[[" t "]]", SUF[tolower(l)], "ok", o); continue } }
    link(f, line, "w", "[[" t "]]", t, "miss", o) }
  p = s
  while ((i = index(p, "](")) > 0) { o = length(s) - length(p) + i; p = substr(p, i + 2); j = index(p, ")"); if (!j) break
    t = trim(substr(p, 1, j - 1)); p = substr(p, j + 1)
    if (substr(t, 1, 1) == "<") { t = substr(t, 2); sub(/>.*$/, "", t) } else sub(/[ \t].*$/, "", t)
    if (t == "" || example(t) || t ~ /^[A-Za-z][A-Za-z0-9+.-]*:/ || t ~ /^[\/#]/) continue
    sub(/[?#].*$/, "", t); if (t !~ /[\/.]/ || t ~ /\/$/) continue          # a folder: git keeps no empty one
    l = norm(d "/" pct(t))
    link(f, line, "m", t, l, (l in KNOWN) ? "ok" : "check", o) } }
# named(s, t): s holds t, and a character that would go on with a name does not follow
function named(s, t,   i) { while ((i = index(s, t)) > 0) { s = substr(s, i + length(t)); if (s != "" && substr(s, 1, 1) !~ /[A-Za-z0-9_-]/) return 1 } return 0 }
function many(n, list) { return n > 3 ? list ", +" (n - 3) " more" : list }
function page(f,   k, n, i, s, sz, over, ov1, lim, bud, lb, T, art, art1, dn, dn1, at, at1, sec, u, ids, heads, C1, dupn, dupl, bad, bad1, arow, arow1, first, newest, h) {
  k = KIND[f]; n = rd_all(DIR REL[f]); if (RD_ERR) return; doc_parse(n)
  sz = 0; over = 0; art = 0; dn = 0; at = 0; sec = 0; heads = 0; bad = 0; arow = 0; dupn = 0; dupl = ""; first = ""; newest = ""
  split("", C1)
  lim = k == "index" ? xidx : k == "active" ? xact : k == "log" ? xlog : k == "search" ? 0 : xpag
  for (i = 1; i <= n; i++) { s = A[i]; sz += length(s) + 1
    if (lim > 0 && length(s) > lim && K[i] != "comment" && K[i] !~ /^fm/ && s !~ /^>/) { if (!over++) ov1 = LN[i] }
    if (k == "log") { if (K[i] == "heading" && LV[i] == 2 && match(s, /^## \[[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]\] /)) { h = substr(s, 5, 10)
        if (first == "" || h < first) first = h
        if (substr(s, 17, 7) == "lint | " && s !~ /\| Auto memory update/ && h > newest) newest = h }
      continue }
    if (k == "active" && K[i] == "fm" && FK[i] == "date_updated" && is_date(substr(FV[i], 1, 10))) print substr(FV[i], 1, 10) > UPD
    if (k == "index") for (u in ARTD) if (named(s, "artifacts/" u) || index(s, "catalog " u)) ARTSEEN[u] = 1
    if (K[i] != "text" && K[i] != "heading") continue
    if (k == "search") { if (!srow(s)) continue
      if (SR_ART) { if (!arow++) arow1 = LN[i]; continue }
      if (SR_N != 5) { if (!bad++) bad1 = LN[i]; continue }
      if (C1[SR_KEY]++ == 1) { dupn++; if (dupn <= 3) dupl = dupl (dupl == "" ? "" : ", ") bound(SR_KEY, 60) }
      continue }
    if (k == "index" || k == "active") { if (arts(no_comments(s), T)) { if (!art++) art1 = LN[i]; continue } }
    if (k == "active") {
      if (K[i] == "heading") { sec = (LV[i] == 2 && TX[i] ~ /^Active Work/); if (LV[i] == 2 && TX[i] ~ /^(Focus|Next|Risks & Blockers|Pointers|Active Sprint|Active Work.*|Next Steps|Latest Maintenance|Last Completed Sprint|Infrastructure Updates|Open Tech Debt)$/) heads++ }
      if (sec && sig_at(s)) { if (!at++) at1 = LN[i] }
      if (sig_done(no_comments(s))) { if (!dn++) dn1 = LN[i] } }
    links_of(f, LN[i], s)
    if (k == "index" && (s ~ /^[ \t]*[-*+][ \t]/ || s ~ /^\[\[/)) LFIRST[flat(REL[f]), LN[i]] = 1 }
  if (k == "log") { if ((newest == "" && first != "" && first < cut30) || (newest != "" && newest < cut30))
      info(14, "W14", "-", f, 0, newest == "" ? "no lint entry in the log" : "the last lint entry is from " newest, "run the LINT operation of using-second-brain and record it")
    return }
  bud = k == "index" ? (REL[f] == "_INDEX.md" ? bidx : bsub) : k == "active" ? bact : k == "search" ? bsrc : k == "reg" ? 0 : bpag
  lb = REL[f] == "_INDEX.md" ? lidx : k == "active" ? lact : 0
  h = k == "index" ? "keep one short line per page; catalog index leaves the per-artifact lines out" : k == "active" ? "revise it in place: what the whole team needs now; detail goes to topic pages and task records" : k == "search" ? "keep one row per curated page" : "split it by topic, or move closed parts to a page under archive/"
  if (bud > 0 && sz > bud) info(1, "W01", "B", f, 0, "the page is " sz " B, over its " bud " B budget", h)
  if (lb > 0 && n > lb) info(2, "W02", "B", f, 0, "the page has " n " lines, over its " lb, h)
  if (over) info(3, "W03", "B", f, ov1, plural(over, "line is", "lines are") " over " lim " B", "shorten them when you next revise the page")
  if (art) info(4, "W04", "B", f, art1, plural(art, "line links", "lines link") " one artifact or session summary", "add none; catalog specs, plans and summaries list them, and catalog index leaves them out")
  if (at) info(5, "W05", "B", f, at1, "the per-developer section holds " plural(at, "bullet", "bullets"), "a developer'"'"'s work belongs in task records and a focus file (task new, team focus)")
  if (dn) info(6, "W06", "-", f, dn1, plural(dn, "completed item is", "completed items are") " left in current state", "drop them at the next revision: _LOG.md records what is done")
  if (arow) info(9, "W09", "-", f, arow1, plural(arow, "row is", "rows are") " for session summaries or artifacts", "add none; catalog summaries --match \"<terms>\" finds them")
  if (bad) info(9, "W09", "-", f, bad1, plural(bad, "row does", "rows do") " not have 5 cells", "Page | Type | Tags | Key Terms | Summary; write a pipe inside a cell as \\|")
  if (dupn) info(9, "W09", "-", f, 0, plural(dupn, "page has", "pages have") " more than one row: " many(dupn, dupl), "keep the last row of each")
  if (sz > 262144 && k != "reg") info(15, "W15", "B", f, 0, "the page is " sz " B, too large to read whole", "never read it whole: search and catalog index read it in parts")
  if (k == "reg") {
    if (sz > breg) info(16, "W16", "-", f, 0, "the register is " sz " B, over " breg " B", "read it with entry " REL[f] " --list and entry " REL[f] " <ID>, never whole")
    parse(DIR REL[f]); ids = ""; dupn = 0
    for (i = 1; i <= ne; i++) { if (EID[i] !~ /^(AD|ADR|TD)-/) continue; u = idnorm(EID[i]); if (C1["i" u]++ == 1) { dupn++; if (dupn <= 3) ids = ids (ids == "" ? "" : ", ") u } }
    if (dupn) info(10, "W10", "-", f, 0, plural(dupn, "ID names", "IDs name") " more than one entry: " many(dupn, ids), "renumber the newer one (entry " REL[f] " --next-id prints a free ID); a heading that only details its entry starts with another word than the ID") }
  if (k == "active" && !heads) info(17, "W17", "-", f, 0, "none of the headings the digest reads by is there", "use the template'"'"'s: ## Focus, ## Next, ## Risks & Blockers, ## Pointers") }
BEGIN { DIR = ENVIRON["WL_D"]; W = ENVIRON["WL_W"]; SUMP = ENVIRON["WL_SUMP"]; sump = SUMP; TODAY = today; LINKS = ENVIRON["WL_RT"] "/links"; UPD = ENVIRON["WL_RT"] "/upd"
  while ((r = (getline s < (ENVIRON["WL_RT"] "/artd"))) > 0) ARTD[s] = 1; if (r < 0) exit 1 }
{ if (index($0, DIR) != 1) next
  f = ++NF_; REL[f] = substr($0, length(DIR) + 1); KIND[f] = kindof(REL[f]); KNOWN[REL[f]] = 1
  s = tolower(REL[f]); sub(/\.md$/, "", s); while (1) { if (!(s in SUF)) SUF[s] = REL[f]; if (!sub(/^[^\/]*\//, "", s)) break } }
END { for (f = 1; f <= NF_; f++) if (KIND[f] ~ /^(index|active|search|log|reg|page)$/) page(f)
  for (f = 1; f <= NF_; f++) if (KIND[f] ~ /^(reg|page|active)$/) print "=page\t" flat(REL[f]) "\t0\t-\t-\t-\t-" > LINKS
  for (f = 1; f <= NF_; f++) if (REL[f] == "_INDEX.md") print "=index\t_INDEX.md\t0\t-\t-\t-\t-" > LINKS
  for (s in ARTD) if (!(s in ARTSEEN)) print "=artifacts\t" s "\t0\t-\t-\t-\t-" > LINKS
  for (s in LFIRST) if ((s in FTGT) && FTGT[s] != "-") { split(s, h, SUBSEP); print "=first\t" h[1] "\t" h[2] "\t-\t-\t" FTGT[s] "\t-" > LINKS } }'

# W08, W11 and W12 over the links. ARGV: the targets that are not on disk, then the links.
_WL_AWK_LINKS='
function sortl(a, n,   i, j, v) { for (i = 2; i <= n; i++) { v = a[i]; for (j = i - 1; j >= 1 && (a[j] "") > (v ""); j--) a[j + 1] = a[j]; a[j + 1] = v } }
function names(a, n,   o, i) { sortl(a, n); o = a[1]; for (i = 2; i <= n && i <= 3; i++) o = o ", " a[i]; return n > 3 ? o ", +" (n - 3) " more" : o }
FILENAME == ARGV[1] { GONE[$0] = 1; next }
$7 == "check" { $7 = ($6 in GONE) ? "miss" : "ok" }
$1 == "=page" { PG[$2] = 1; next }
$1 == "=index" { HASIDX = 1; next }
$1 == "=artifacts" { ADN[++nad] = $2; next }
$1 == "=first" { if (C8[$6]++ == 1) D8[++n8] = $6; next }
{ if ($7 == "ok") { if ($6 != $2) INB[$6] = 1
    if ($1 == "index") LISTED[$6] = 1
    next }
  if (!($2 in BL)) { BL[$2] = $3; BO[++nb] = $2 }
  if (!(($2, $5) in BSEEN)) { BSEEN[$2, $5] = 1; BN[$2]++; BX[$2, BN[$2]] = $5 }
  if ($1 == "index") ISIDX[$2] = 1 }
END { W = ENVIRON["WL_W"]; SEL = ENVIRON["WL_SEL"]
  if (n8) row(108, "I", "W08", "-", W "_INDEX.md", 0, plural(n8, "page is", "pages are") " listed by more than one line: " names(D8, n8), "keep one line per page")
  for (i = 1; i <= nb; i++) { f = BO[i]; n = BN[f]; split("", T); for (j = 1; j <= n; j++) T[j] = BX[f, j]
    if (f in ISIDX) row(111, "I", "W11", "-", W f, BL[f], plural(n, "link names", "links name") " a page or file that is not there: " names(T, n), "drop the line, or correct the name")
    else row(112, "I", "W12", "-", W f, BL[f], plural(n, "link", "links") " to a page or file that is not there: " names(T, n), "correct the name, or drop the link") }
  if (HASIDX) {
    n = 0; no = 0; split("", T)
    for (p in PG) if (!(p in LISTED)) { T[++n] = p; if (!(p in INB)) no++; if (p == SEL) row(111, "I", "W11", "-", W p, 0, "no line of _INDEX.md lists this page" ((p in INB) ? "" : ", and no page links it"), "add one line for it to _INDEX.md") }
    if (n) row(111, "I", "W11", "-", W "_INDEX.md", 0, plural(n, "page has", "pages have") " no line here" (no ? " (" no " linked from nowhere)" : "") ": " names(T, n), "add one line per page")
    if (nad) row(111, "I", "W11", "-", W "_INDEX.md", 0, plural(nad, "artifacts folder is", "artifacts folders are") " not named here: " names(ADN, nad), "add one line per folder under Collections") } }'

# The whole-file record checks: W21, W22's sizes, W23, W25; and whether a developer key is set
_wl_whole_records() {
  local rec hard info foc cut30 cut7 f
  [ -d "$WIKI_DIR/_tasks" ] || [ -d "$WIKI_DIR/_team" ] || return 0
  _wl_load bases task-merge
  if wiki_work_tree; then
    _wt_me
    [ -n "$WT_ME" ] || printf '0\tN\tW20\t-\t-\t0\tno developer key\t-\n' >> "$RT/rows"
  fi
  _wl_limit rec wiki-record task bytes; _wl_limit hard wiki-record rules-in-force bytes
  _wl_limit info wiki-record rules-in-force-info bytes; _wl_limit foc wiki-record focus bytes
  cut30="$(_wt_days_ago 30)" && cut7="$(_wt_days_ago 7)" || internal_error "date failed"
  _wt_scan_here
  printf '%s\n' "$WT_ROWS" > "$RT/recs"
  : > "$RT/focs"
  for f in "$WIKI_DIR"/_team/*/*.md; do wiki_regular_file "$f" && printf '%s\n' "$f" >> "$RT/focs"; done
  : > "$RT/zombies"
  if [ "$WL_MODE" = whole ] && [ -n "$WIKI_TOP_REL" ] && wiki_head_base_find && [ -n "$FIRST_BASE" ]; then _wl_zombies "$FIRST_BASE" "$cut7"; fi
  WL_W="$(_wl_wrel)" WL_D="$WIKI_DIR/" WL_RT="$RT" WL_SEL="$WL_SEL" WL_ME="${WT_ME:-}" LC_ALL=C awk -v BINMODE=3 -v recb="$rec" -v hard="$hard" -v inf="$info" -v focb="$foc" -v cut30="$cut30" \
    "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WT_AWK_ENT$_WTM_AWK_LIB$_WL_AWK$_WL_AWK_REC$_WL_AWK_RECWHOLE" < /dev/null > "$RT/rec.out" ||
    internal_error "reading the task records failed"
  _wl_slugs "$RT/rec.out" >> "$RT/rows"
}

# _wl_zombies <base> <cutoff date>: into $RT/zombies "<owner><TAB><key>" for each record of W25
_wl_zombies() {
  local base="$1" cut="$2" now
  wiki_git ls-tree -r --full-tree "$base" -- "$WIKI_TOP_REL/_tasks/" | LC_ALL=C awk -v BINMODE=3 '
    { t = index($0, "\t"); p = substr($0, t + 1); split(substr($0, 1, t - 1), m, " "); sub(/^.*\//, "", p)
      if (m[2] == "blob" && m[1] ~ /^100/ && p ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[a-z0-9][a-z0-9-]*\.md$/) { sub(/\.md$/, "", p); print p "\tblob:" m[3] } }' > "$RT/z.list"
  [ "${PIPESTATUS[*]}" = "0 0" ] || internal_error "git ls-tree failed (the task records of the base)"
  [ -s "$RT/z.list" ] || return 0
  LC_ALL=C sed 's/^.*blob://' "$RT/z.list" | LC_ALL=C sort -u > "$RT/z.in" || internal_error "ordering the task records of the base failed"
  wiki_git cat-file --batch < "$RT/z.in" | LC_ALL=C tr '\000' '\001' > "$RT/z.batch"
  _wt_fields "$RT/z.list" "$RT/z.batch" > "$RT/z.rows" ||          # a partial clone: the other checks go on
    { wiki_err "lint: W25 was not checked: this clone cannot read every task record of the base"; return 0; }
  LC_ALL=C awk -v BINMODE=3 -F '\t' -v cut="$cut" '$3 == "active" && $5 != "-" && $6 != "-" && $6 < cut' "$RT/z.rows" > "$RT/z.old"
  [ -s "$RT/z.old" ] || return 0
  { wiki_git for-each-ref --format='%(refname)' --no-merged="$base" refs/heads refs/remotes && wiki_git worktree list --porcelain; } > "$RT/z.refs" ||
    internal_error "git failed listing the branches that are unmerged or checked out"
  LC_ALL=C sed -n -e 's/^branch //p' -e '/^refs\//p' "$RT/z.refs" > "$RT/z.alive" || internal_error "reading the branches failed"
  wiki_git log --first-parent -m --format='@%ct' --name-only "$base" -- "$WIKI_TOP_REL/_tasks/" > "$RT/z.log" || internal_error "git log failed (the task records' landings)"
  now="$(date +%s)" || internal_error "date failed"
  # alive: a ref whose name ends in the branch, unmerged or checked out; landed: the record's newest
  # first-parent commit on the base; a copy closed here waits only for its own merge
  LC_ALL=C awk -v BINMODE=3 -F '\t' -v old=$((now - 7 * 86400)) '
    FILENAME == ARGV[1] { s = $0; sub(/^refs\/(heads|remotes)\//, "", s); while (1) { AL[s] = 1; if (!sub(/^[^\/]*\//, "", s)) break }; next }
    FILENAME == ARGV[2] { if ($0 ~ /^@[0-9]+$/) { ct = substr($0, 2) + 0; next } p = $0; sub(/^.*\//, "", p); sub(/\.md$/, "", p); if (p != "" && !(p in L)) L[p] = ct; next }
    FILENAME == ARGV[3] { k = $1; sub(/^[a-z]*:/, "", k); if ($3 == "done" || $3 == "abandoned") CL[k] = 1; next }
    { if (($1 in CL) || !($1 in L) || L[$1] > old) next
      n = split($5, b, ","); for (i = 1; i <= n; i++) if (b[i] in AL) next
      print $4 "\t" $1 }' "$RT/z.alive" "$RT/z.log" "$RT/recs" "$RT/z.old" > "$RT/zombies"
}

_WL_AWK_RECWHOLE='
function keep(owner, key, T, C,   n) { n = ++C[owner]; if (!(owner in OSEEN)) { OSEEN[owner] = 1; OWN[++NOWN] = owner }; if (n <= 3) T[owner] = T[owner] (n > 1 ? ", " : "") key }
function many(owner, T, C) { return T[owner] (C[owner] > 3 ? ", +" (C[owner] - 3) " more" : "") }
# toowner(o, fix): the fix for a task or file of developer o: the owner'"'"'s to do
function toowner(o, fix) { return o == ME ? fix : ME == "" ? "tell its owner; if it is yours: " fix : "tell its owner" }
function who(o) { return o == "-" ? "(no owner_key)" : wiki_cut(san(u8fix(o)), 40) }
BEGIN { FS = "\t"; entinit(); W = ENVIRON["WL_W"]; D = ENVIRON["WL_D"]; RTD = ENVIRON["WL_RT"]; SEL = ENVIRON["WL_SEL"]; ME = ENVIRON["WL_ME"]; TD = W "_tasks/"
  while (more_(getline r < (RTD "/recs"))) { split(r, f, "\t"); k = f[1]; sub(/^[a-z]*:/, "", k); if (k == "") continue
    if (SEL != "" && SEL != "_tasks/" k ".md") continue
    if (f[3] != "active" && f[3] != "paused") continue
    loadsize(D "_tasks/" k ".md")
    if (SZ > recb + 0) row(122, "I", "W22", "B", TD k ".md", 0, "the record is " SZ " B, over its " recb " B budget", toowner(f[4], COMPACTFIX(k)))
    if (RB_ > hard + 0) row(122, "I", "W22", "B", TD k ".md", 0, "its rules in force are " RB_ " B, over the " hard " B the digest prints whole", toowner(f[4], MERGEFIX()))
    else if (RB_ >= inf + 0) row(122, "I", "W22", "B", TD k ".md", 0, "its rules in force are " RB_ " B (reported from " inf " B)", toowner(f[4], MERGEFIX()))
    if (f[3] != "active") continue
    keep(f[4], k, NT, NC)
    if (f[6] != "-" && f[6] < cut30) { if (SEL != "") row(123, "I", "W23", "-", TD k ".md", 0, "an active task not updated since " substr(f[6], 1, 10), toowner(f[4], "task close " k ", or task set --task " k " --status paused")); else keep(f[4], k, OT, OC) } }
  while (more_(getline r < (RTD "/zombies"))) { split(r, f, "\t"); keep(f[1], f[2], ZT, ZC) }
  for (i = 1; i <= NOWN && SEL == ""; i++) { o = OWN[i]
    if (NC[o] > 5) row(121, "I", "W21", "-", TD, 0, who(o) " has " NC[o] " active tasks (over 5)", toowner(o, "pause the ones at rest (task set --task <key> --status paused) or close them (task close <key>)"))
    if (OC[o]) row(123, "I", "W23", "-", TD, 0, plural(OC[o], "active task of ", "active tasks of ") who(o) " not updated for 30 days: " many(o, OT, OC), toowner(o, "task close <key>, or task set --task <key> --status paused"))
    if (ZC[o]) row(125, "I", "W25", "-", TD, 0, plural(ZC[o], "task of ", "tasks of ") who(o) " still active on the base over 7 days after its last branch landed: " many(o, ZT, ZC), toowner(o, "close it on a docs-only branch: task close <key>, then the memory commit it prints")) }
  while (more_(getline r < (RTD "/focs"))) { p = substr(r, length(D) + 1); if (SEL != "" && SEL != p) continue
    n = p; sub(/^.*\//, "", n); d = substr(p, 7, length(p) - length(n) - 7); loadfocus(r)
    if (FZ_ > focb + 0) row(121, "I", "W21", "B", W p, 0, "the focus file is " FZ_ " B, over its " focb " B budget", toowner(d, "on its branch: team focus \"<one short line>\" replaces it"))
    if (FK_ != d) row(121, "I", "W21", "-", W p, 0, "its developer_key is not its directory'"'"'s name: the team view leaves it out", toowner(d, "set its developer_key line to " d))
    else if (FB_ != "") print "slug\t" flat(W p) "\t" flat(n) "\t" flat(FB_) } }
function loadsize(file,   s, fm, sec) { SZ = 0; RB_ = 0; sec = 0
  while ((getline s < file) > 0) { s = rdline(s); SZ += length(s) + 1; if (s ~ /^## /) { sec = (letter(s) == "R"); continue }; if (sec && s ~ /^- R[0-9]+ \302\267 /) RB_ += length(s) + 1 }
  close(file) }'

# --- The output -------------------------------------------------------------------------------------

# _wl_print: the rows, sanitized, filtered (--no-budget, --file), ordered; then the findings, the
# summary or (--record-rows) the rows. Returns 10 when --strict finds what it stops at.
_wl_print() {
  local cap=60 more strict n
  WL_NB="$WL_NOBUDGET" WL_ONLY="$( [ "$WL_MODE" = file ] && printf '%s%s' "$(_wl_wrel)" "$WL_SEL")" LC_ALL=C awk -v BINMODE=3 -F '\t' "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT"'
    function say_(s, w,   t) { s = san(u8fix(s)); t = wiki_cut(s, w); return t == s ? s : t "..." }
    BEGIN { nb = (ENVIRON["WL_NB"] == "true"); only = ENVIRON["WL_ONLY"] }
    nb && $4 == "B" { next }
    only != "" && $2 != "N" && $5 != only { next }
    { print $1 "\t" $2 "\t" $3 "\t" $4 "\t" say_($5, 200) "\t" $6 "\t" say_($7, 300) "\t" say_($8, 700) }' "$RT/rows" |
    LC_ALL=C sort -t "$WIKI_TAB" -k1,1n -k5,5 -k6,6n -k3,3 -k7,7 -k8,8 > "$RT/sorted" || internal_error "ordering the findings failed"
  if [ "$WL_ROWS" = true ]; then cat "$RT/sorted"; return 0; fi
  _wl_summary > "$RT/summary" || internal_error "counting the findings failed"
  if [ "$WL_SUMMARY" = true ]; then LC_ALL=C sed -n 1p "$RT/summary"
  else
    [ "$WL_MODE" = staged ] && cap=10
    [ "$WL_ALL" = true ] && cap=999999
    case "$WL_MODE" in
      staged) more="lint --staged --all lists them before the commit, lint --branch --all after it" ;;
      *) more="the same command with --all lists them" ;;
    esac
    WL_MORE="$more" WL_HOW="$(_wl_how)" LC_ALL=C awk -v BINMODE=3 -F '\t' -v cap="$cap" '$2 == "N" { next }
      { n++; if (n <= cap) print $3 ($2 == "I" ? " (info)" : "") " " $5 ($6 + 0 > 0 ? ":" $6 : "") ": " $7 " \342\200\224 fix: " $8 }
      END { if (n > cap) print "+" (n - cap) " more \342\200\224 " ENVIRON["WL_MORE"]; if (n) print ENVIRON["WL_HOW"] }' "$RT/sorted" || internal_error "printing the findings failed"
  fi
  if [ "$WL_MODE" = whole ] && [ "$WL_NOBUDGET" = false ] && [ "$WL_FAILED" = false ]; then _wl_record_run; fi
  [ "$WL_STRICT" = true ] || return 0
  strict="$(LC_ALL=C awk -v BINMODE=3 -F '\t' -v w="$( [ "$WL_MODE" = whole ] || [ "$WL_MODE" = file ] && echo 1)" '
    $2 == "N" { next } w ? ($3 ~ /^W0[1-5]$/ || $3 == "W15") : $4 != "A" { n++ } END { print n + 0 }' "$RT/sorted")"
  [ "$strict" = 0 ] || return 10
  return 0
}

# _wl_how: the closing line: how to run the commands the findings name
_wl_how() {
  local t="$WIKI_TOOL_DIR/sumela-wiki.sh"
  if [ -n "$WIKI_TOP" ] && [ "$WIKI_TOOL_ROOT" = "$WIKI_ROOT" ]; then t="$WIKI_PREFIX.sumela/skills/using-second-brain/scripts/sumela-wiki.sh"; fi
  # the tool finds its install from the working directory: below the top, it has to be told
  printf 'run the commands above from the top of the work tree; task, team, entry, catalog, search and lint are: bash %s%s <command>' "$(_wt_q "$(_wt_san_str "$t")")" \
    "$( [ -n "$WIKI_TOP" ] && [ -n "$WIKI_PREFIX" ] && printf ' -C %s' "$(_wt_q "$(_wt_san_str "${WIKI_PREFIX%/}")")")"
}

# _wl_summary: THE SUMMARY (header), then the codes with their counts, by number, "-" when none, then
# the number of findings
_wl_summary() {
  WL_M="$WL_MODE" LC_ALL=C awk -v BINMODE=3 -F '\t' '
    $2 == "N" { nokey = 1; next }
    { n++; c[$3]++ }
    END { m = ENVIRON["WL_M"]; o = "lint" ((m == "whole") ? "" : " --" m) ": "; all = ""; k = 0
      for (i = 1; i <= 25; i++) { w = sprintf("W%02d", i); if (w in c) { L[++k] = w; all = all (all == "" ? "" : " ") w "=" c[w] } }
      for (i = 2; i <= k; i++) { v = L[i]; for (j = i - 1; j >= 1 && c[L[j]] < c[v]; j--) L[j + 1] = L[j]; L[j + 1] = v }
      if (!n) o = o "clean"
      else { o = o n (n == 1 ? " finding (" : " findings ("); for (i = 1; i <= k && i <= 3; i++) o = o (i > 1 ? ", " : "") L[i] " " c[L[i]]
        if (k > 3) o = o ", +" (k - 3) (k == 4 ? " code" : " codes"); o = o ")" }
      if (nokey) o = o "; W20 off: no dev key"
      print o; print (all == "" ? "-" : all); print n + 0 }' "$RT/sorted"
}

# _wl_record_run: THE LAST RUN (header); a cache that cannot be written is skipped
_wl_record_run() {
  local d s c n
  wiki_work_tree || return 0
  # not --path-format=absolute --git-path: it resolves a link there, so the test below would not see it
  d="$(wiki_git rev-parse --absolute-git-dir 2>/dev/null)" || return 0
  case "$d" in /*|[A-Za-z]:/*) d="$d/sumela-wiki" ;; *) return 0 ;; esac
  case "$d" in *"$WIKI_NL"*) return 0 ;; esac
  [ ! -L "$d" ] && { [ -d "$d" ] || mkdir -p -- "$d" 2>/dev/null; } || return 0
  { IFS= read -r s; IFS= read -r c; IFS= read -r n; } < "$RT/summary" || return 0
  printf 'sumela-lint\t1\t%s\t%s\t%s\t%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$n" "$c" "$s" | ( write_lf "$d/lint-last.tsv" ) 2>/dev/null || :
}
