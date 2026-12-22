# shellcheck shell=bash
# -----------------------------------------------------------------------------
# lib/wiki-digest.sh - sumela-wiki.sh digest (R1-21): the one bounded page every agent session
# reads before its first answer (contract STEP 2). It replaces reading the wiki's boot files, so
# what it leaves out or gets wrong misleads every session: quality first, then the caps, then the
# speed. Sourced by the dispatcher. Twin: lib/wiki-digest.ps1 (a full twin: the same bytes on
# stdout, the same exit codes; it runs this file through Git Bash only to check merges it has not
# seen, below). Keep it bash 3.2 compatible; every awk, sed, sort or cut that compares or cuts
# text runs under LC_ALL=C; awk is POSIX.
#
#   digest                the page, at most the digest budget (8,000 B), its last line
#                           -- end of wiki digest (<bytes> B; cut: <k> sections) --
#                         <bytes> counts the whole output, that line included; <k> the sections
#                         that show less than they hold (each says where the rest is). It also
#                         writes the page to .sumela/.wiki/digest.md.
#   digest --branch [--if-record]
#                         "Your work" alone, at most the digest-branch budget (2,900 B), the last
#                         line included: after a branch switch, on entering a worktree, after a
#                         context compaction. On a task branch with a record it leaves out the
#                         other tasks. --if-record prints nothing (exit 0) when the branch has no
#                         record, a base checkout and a detached HEAD included (R1-22b's hook).
#   digest --wip          every open task of the reader, newest first (digest-wip, 4,000 B)
#   digest --team         the team view as `team show` prints it (digest-team, 4,000 B)
#   digest --fallback     the three STEP 2 rungs with their commands, and the tool's whole path
#   digest --integrity    internal (the PowerShell twin): brings the integrity cache up to date
#
# TRUST. The agent trusts the page only when its last line is there. Everything is rendered into
# files first and printed at once, last line included, so a run that fails prints nothing on
# stdout, one line on stderr ("sumela-wiki: digest failed to run (...)") and exits 1: the agent
# falls back (STEP 2's rungs 2 and 3). Nothing here fetches, and nothing is written but the
# caches named below, the copy and the notices' state.
#   Every field a user or a teammate can write (branch and file names, record and page text, commit
# subjects) prints through lib/wiki-task.sh's san(): controls, bidi and invisible characters as
# "?", secret shapes as "[redacted]"; and is bounded by its renderer. A rule in force is printed
# verbatim (san() aside), whole, or named by a line that says it continues. A page line that would
# read as one of the digest's own (a "# " heading, "Your current task", "Applies when you work on",
# "Task Ground Rules", "tool: ", the last line) is prefixed with "| ". A section marked keep that
# still exceeds its cap is a renderer bug and fails the run; no content can cause it [RQ-11].
#
# SECTIONS, in order, each within its cap in bytes (WDG_SECTIONS); a section with nothing to say is
# left out:
#   header 300    "SumelaOS wiki digest: <branch, 60 B> @ <HEAD, 10 digits> · base <name>[ (nearest
#                 of <n>)] · last fetch <the mtime of the common dir's FETCH_HEAD>", then "tool:
#                 <path> (PowerShell: .ps1)": the main checkout's sumela-wiki.sh when it has one,
#                 else this one, $HOME as ~, a path over 160 B shortened (--fallback prints it
#                 whole) [RT-10]
#   notices 380   "# Notices", at most 6 lines, then "+<n> more - status" (NOTICES, below)
#   wip 2,900     "# Your work" (YOUR WORK, below)
#   current 3,040 "# Current state (<base | this checkout>, <date_updated>)", from the base version
#                 (CURRENT STATE, below)
#   catalog 450   "# Catalog": the fixed Pointers line (never cut), "Core pages:" the pages of
#                 _INDEX.md's "## Core" section, and "Decisions:" the count of AD entries in force
#                 and the three newest of them (a heading AD-<n> of architecture-decisions.md whose
#                 Status is not superseded, deprecated, rejected or withdrawn)
#   team 400      wiki_team_text section (lib/wiki-team.sh), when there is a base
#   landed 200    "# Recently landed": the 3 newest first-parent merges into the base, by date and
#                 branch name (the text git and the hosts write around it left out)
#   log 120       "# Log": the 2 newest "## [<date>] <type> | <topic>" headers of the base's
#                 _LOG.md, by date
#   health 120    "Health: records ok | <n> losses not repaired | ...; last lint <date | never>;
#                 <lint summary>; pages <n>, specs <n>, plans <n>, summaries <n>"
#   "The base" is the one chosen for HEAD (bases --show). Its pages are read with one cat-file; a
# page the base does not hold, or no base, or no git: this checkout's file, labelled so.
#
# YOUR WORK [RT-01][RQ-07]. lib/wiki-task.sh's record rules and read view, called, never copied:
#   On a task branch, the record _wt_resolve_pick picks (rule 1, 1b or 2):
#     Your current task <key> - read <record> before the first edit
#     (copies: ...)                                              (as task show prints it: the copy
#                                                                read is not this checkout's, or
#                                                                copies differ)
#     Title: <title, 80 B> · <status>[ · owner <key>]            (the owner when it is not the reader)
#     Task Ground Rules (IN FORCE):
#     - R2 · ... [unconfirmed: binds only after task confirm R2]
#     Next (<branch> · <stamp>[ · stale: ...]): <next step, 200 B>
#     Lifted in the last 7 days (no longer binding):
#     - ~~R1 · ...~~ - lifted <date>
#     Decisions in force[ (+<n> superseded)]:
#     - D2 · <headline, 120 B in all>
#     Last summary: <path>[ · handoff: <path>]                    (150 B)
#     Other tasks of yours:                                      (one line each, newest first, 6 at most)
#     <key> · <status> · <n> rules · <m> decisions · digest --branch in <worktree>
#   Rules over the rules-in-force budget (2,000 B) end "continues: ..."; decisions that do not fit,
#   "[cut: +<n> decisions in force - task show ...]"; other tasks, "+<n> more - digest --wip".
#   On a base checkout, a detached HEAD or a clone without a base: the same block for the reader's
#   most recently updated open task over this checkout, the worktrees and the local branches
#   (by the date of its newest stamp, then by the copy's mtime or commit time), headed "Applies when
#   you work on <key> (branch <b>, worktree <w>)", its rules "they bind when you work on that task",
#   never "IN FORCE". <b>: the branch of its newest Continue Point line, else the one checked out
#   where the copy is.
#   stale [RT-01]: a commit of that branch, or a change in its worktree, more than a minute newer
#   than the Continue Point line, in a file outside the wiki (the memory commit that saves the line
#   is newer than it). A deleted file has no time and does not count; an untracked directory counts
#   by its own mtime; the first 300 changed paths are looked at.
#   A task branch without a record [RT-11]: says so, how to attach or create one, and, only there,
#   the "## Task Ground Rules" of the newest legacy session summary of this branch: added by a
#   commit of <base>..HEAD (first-parent, no merge) or untracked here, whose branch: names this
#   branch, else one that names no branch; a summary of another branch never. Several records that
#   fit: their keys, and --task.
#
# CURRENT STATE. A page with "## Focus" and no "## Active Work" or "## Active Sprint" is the new
# format: its sections without the frontmatter, the H1, the ">" header, comments, rules and blank
# lines, so a page within its budget (3,000 B) is always whole; one over it is cut with a marker, and
# a notice (W01) says so. Any other page is a legacy one (v0.19): the "## Active Work" section is
# left out, the others share 2,500 B (the short ones whole, the long ones an equal part each, cut
# with a marker), and a line says why; when the whole page is at most 16,000 B, 2,000 lines and
# 2,000 B a line, it adds that the page may be Read whole later [RQ-24]. Of a page over 32,000 B
# (this one or _INDEX.md) only the first 4,000 B of each "## " section are looked at, and the
# marker counts the lines after them: a v0.19 page can hold hundreds of KB.
#
# NOTICES, in this order: record-integrity losses (INTEGRITY; on every run until repaired); a
# record's ID held twice in the copy read; a current state over its budget; pending developer
# migration steps (scripts/sumela-migrations/ against <state dir>/migrations.log); IDs renumbered
# by a merge in the last 14 days (the Close-out lines "· renumbered ·" of the records read; an "also
# struck" line gets none); a pending focus line; pending /evolve entries; raw sources without a
# summary; sumela.baseRefs trouble; and the one-time offers (sumela.baseRefs unset, sumela.devKey
# unset, legacy rules without a record). Losses, a doubled ID and renumberings show on every run;
# the others once per developer and size band (the counts 1, 5, 10, 25, 50 and 100; for the page,
# its budget and each doubling of it), remembered in <state dir>/digest-notices
# ("<code><TAB><band><TAB><UTC>"; a count back to none forgets its bands). A notice that did not fit
# is not remembered, so the next run shows it. Without a state directory every notice shows.
#
# INTEGRITY [RT-06][RQ-12]. The losses `task verify-merge --unrepaired` reports for the merges of
# HEAD's history, checked incrementally: <git dir>/sumela-wiki/digest-integrity.tsv remembers the
# last commit checked and every finding since, so a loss stays until this checkout's copy holds
# what was lost, whatever its age. A run lists the merges of <last>..HEAD that touched a record (one
# git log, none when HEAD has not moved), checks the newest WDG_INT_MAX of those not checked yet
# (the rest wait for the next runs, and the Health line counts them), and judges every remembered
# finding against the record files as they are now. The first run looks WDG_INT_DAYS back; when
# this checkout holds a record older than that, the Health line says from when on merges were
# checked. A finding whose merge has left HEAD's history is dropped: the merges of the way back
# are in <last>..HEAD again. The file:
#     sumela-wiki digest integrity <1> <wiki path> <last commit> <first day | -> <written, epoch> <files> <rows>
#     T <commit>                                           a merge found, not checked yet
#     I <commit> <abbreviation> <key> <kind> <letter> <IDs> <identity> <x> <repaired 1|0>
#   tab-separated; I holds lib/wiki-task-merge.sh's "item" fields; <files> is each named record's
#   (and its archives') size and mtime when it was judged: unchanged, the judgement stands. Every
#   row is validated on load; any doubt and the file counts as absent. When a check fails (an object
#   this clone does not have), the Health line says so and nothing is remembered.
#
# LINT SUMMARY. The digest never runs lint; it reads the last result from
# <git dir>/sumela-wiki/lint-summary (git rev-parse --git-path sumela-wiki/lint-summary: per
# worktree, never tracked), which lint writes (R1-22). One line, LF, six tab-separated fields:
#     sumela-wiki lint summary <1> <UTC YYYY-MM-DDTHH:MM:SSZ> <warnings, digits> <infos, digits> <codes>
#   <codes>: the finding codes, comma-separated ([A-Z0-9,], at most 60 B), "-" when none. Anything
#   else, or no file: "lint not run".
#
# INPUTS AND SPEED [RU-I12]. The gate: 2 s and 25 git calls on tests/lib/wiki-scale-fixture.sh.
# The git calls every section shares (the bases' and the team's config, the worktree list, HEAD, one
# for-each-ref of the refs merged into no base, the base's pages, the record list, the branch's
# commits and working tree) run at once, ahead of the helpers that need them: wiki_git and
# _wiki_plain_git are wrapped to answer such a call from its result (same arguments, same output,
# status and messages), so the helpers run unchanged and a change in one costs time, never a wrong
# answer. The wrapper lives in this process only. The notices the helpers print (wiki_notice) are
# collected instead: the page says what matters. The current state, the catalog, the log and the
# integrity check run beside the team view, the longest section; the PowerShell twin, one process,
# lets one git grep find the records worth reading instead.
#
# Exit: 0 printed (or nothing to print: --if-record); 1 internal error, nothing on stdout;
#       2 usage; 3 refused by the dispatcher (no install).
# -----------------------------------------------------------------------------

# shellcheck source=wiki-team.sh
. "$WIKI_TOOL_DIR/lib/wiki-team.sh" || internal_error "lib/wiki-team.sh cannot be read"

# <name>:<cap>:<keep: the renderer's bound must hold | cut: its first lines are kept>
WDG_SECTIONS="header:300:keep notices:380:keep wip:2900:keep current:3040:keep catalog:450:cut team:400:cut landed:200:cut log:120:cut health:120:cut"
WDG_INT_MAX=20 WDG_INT_DAYS=180
WDG_PF_N=0 WDG_PF_KEY=() WDG_PF_RUN=()
WDG_GIT=false WDG_INT=false WDG_HEAD="" WDG_HAVE_WIKI=false WDG_TASKBR=false WDG_STALE=""
WDG_MAIN="" WDG_HOME="" WDG_PICKED="" WT_BRANCH="" WT_TASKBR=false WTM_ME_RAW=""
WT_VIEW_KIND="" WT_VIEW_WHERE="" WT_VIEW_N=0
_wdg_usage="digest takes --branch [--if-record], --wip, --team or --fallback, or nothing"

# --- The shared git inputs ------------------------------------------------------------------------

# _wdg_start <key> <dir> <git args>...: git -C <dir> <args> in the background, run as wiki_git runs
# it; _wdg_join waits for all of them; _wdg_hit <key> answers with one's output, messages and status
# (99: not asked for, or it did not finish)
_wdg_start() {
  local i=$((WDG_PF_N + 1)) key="$1" dir="$2"
  shift 2
  WDG_PF_N=$i; WDG_PF_KEY[$i]="$key"
  ( unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_PREFIX GIT_CONFIG
    GIT_NO_LAZY_FETCH=1 GIT_LITERAL_PATHSPECS=1 git -C "$dir" -c core.hooksPath=/dev/null/sumela-wiki-no-hooks \
      -c core.fsmonitor=false -c core.quotepath=off "$@" < "${WDG_IN:-/dev/null}" > "$RT/pf.$i.out" 2> "$RT/pf.$i.err"
    echo $? > "$RT/pf.$i.rc" ) &
}
_wdg_answer() {  # <key> <status> [<line>]: an answer another call's output gives already
  local i=$((WDG_PF_N + 1))
  WDG_PF_N=$i; WDG_PF_KEY[$i]="$1"
  : > "$RT/pf.$i.err"; printf '%s' "${3:+$3$WIKI_NL}" > "$RT/pf.$i.out"; echo "$2" > "$RT/pf.$i.rc"
}
_wdg_join() { wait; }
_wdg_find() {  # <key>: sets WDG_AT, its number; 1 when there is none
  local i=1
  WDG_AT=0
  while [ "$i" -le "$WDG_PF_N" ]; do
    [ "${WDG_PF_KEY[$i]}" = "$1" ] && [ -s "$RT/pf.$i.rc" ] && { WDG_AT=$i; return 0; }
    i=$((i + 1))
  done
  return 1
}
_wdg_hit() {
  local rc
  _wdg_find "$1" || return 99
  [ ! -s "$RT/pf.$WDG_AT.err" ] || cat "$RT/pf.$WDG_AT.err" >&2
  [ ! -s "$RT/pf.$WDG_AT.out" ] || cat "$RT/pf.$WDG_AT.out"
  IFS= read -r rc < "$RT/pf.$WDG_AT.rc"
  return "$rc"
}

# _wdg_wrap: wiki_git, _wiki_plain_git and wiki_notice as this module needs them (header: INPUTS AND SPEED)
_wdg_wrap() {
  local f
  f="$(declare -f wiki_git)" && eval "_wdg_git${f#wiki_git}"
  f="$(declare -f _wiki_plain_git)" && eval "_wdg_plain_git${f#_wiki_plain_git}"
  wiki_git() { if _wdg_find "$*"; then _wdg_hit "$*"; else _wdg_git "$@"; fi; }
  _wiki_plain_git() { if _wdg_find "plain $*"; then _wdg_hit "plain $*"; else _wdg_plain_git "$@"; fi; }
  wiki_notice() { printf '%s\t%s\n' "$1" "$(wiki_safe "$2")" >> "$RT/wn"; }
  : > "$RT/wn"
}

# --- Shared awk ------------------------------------------------------------------------------------

# cl(s): a field as it prints. ell(s, n): s, cut to n bytes with "…". guard(s): a page's line that
# would read as the digest's own, prefixed. page(f): a Markdown page's lines (PT[1..PN], PF[i]: in a
# fenced block): no frontmatter (PDU: its date_updated), comment, thematic break or blank line; a
# "<!--" nothing closes is text. capfit(...) prints L[a..b] within cap bytes, whole lines, then
# "[cut: +N lines — hint]"; returns 1 when it cut. A line "\002<n>" stands for n lines that
# _wdg_pages left out of a large page.
_WDG_AWK_LIB='
function cl(s) { return san(u8fix(s)) }
function ell(s, n) { return (length(s) <= n) ? s : (n < 4) ? "" : wiki_cut(s, n - 3) "\342\200\246" }
function guard(s) { return (s ~ /^(# |Your current task|Applies when you work on|Task Ground Rules|-- end of wiki digest|tool: )/) ? "| " s : s }
function isdate(s) { return s ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$/ }
function readall(f,   s, n) { n = 0; while ((getline s < f) > 0) { sub(/\r$/, "", s); if (n == 0) sub(/^\357\273\277/, "", s); RAW[++n] = s }; close(f); return n }
function page(f,   s, n, i, k, fence, inc, o, a, b, lastc) {
  n = readall(f); PN = 0; PDU = ""; i = 1; lastc = 0
  if (n > 0 && RAW[1] == "---") {
    for (k = 2; k <= n; k++) if (RAW[k] == "---") break
    if (k <= n) { for (i = 2; i < k; i++) if (PDU == "" && RAW[i] ~ /^date_updated:/) { PDU = RAW[i]; sub(/^date_updated:[ \t]*/, "", PDU); PDU = substr(PDU, 1, 10); if (!isdate(PDU)) PDU = "" }
      i = k + 1 } }
  for (k = i; k <= n; k++) if (index(RAW[k], "-->")) lastc = k
  fence = ""; inc = 0
  for (; i <= n; i++) { s = RAW[i]
    if (fence != "") { PT[++PN] = s; PF[PN] = 1; o = s; sub(/^ +/, "", o); if (substr(o, 1, 3) == fence) fence = ""; continue }
    if (!inc && s ~ /^ ? ? ?(```|~~~)/) { o = s; sub(/^ +/, "", o); fence = substr(o, 1, 3); PT[++PN] = s; PF[PN] = 1; continue }
    o = ""
    while (1) {
      if (inc) { b = index(s, "-->"); if (!b) break; s = substr(s, b + 3); inc = 0; continue }
      a = index(s, "<!--"); if (!a || (lastc <= i && !index(substr(s, a + 4), "-->"))) { o = o s; break }
      o = o substr(s, 1, a - 1); s = substr(s, a + 4); inc = 1 }
    if (o ~ /^[ \t]*$/ || o ~ /^ ? ? ?(---+|\*\*\*+|___+)[ \t]*$/) continue
    PT[++PN] = o; PF[PN] = 0 } }
function cutmark(n, hint) { return "[cut: +" n " line" (n == 1 ? "" : "s") " \342\200\224 " hint "]" }
function weight(s) { return (substr(s, 1, 1) == "\002") ? substr(s, 2) + 0 : 1 }
function shown(s, hint) { return (substr(s, 1, 1) == "\002") ? cutmark(substr(s, 2) + 0, hint) : s }
function capfit(L, a, b, cap, hint,   i, tot, used, k, left, some) {
  tot = 0; left = 0; some = 0; for (i = a; i <= b; i++) { tot += length(shown(L[i], hint)) + 1; left += weight(L[i]); if (weight(L[i]) != 1 || substr(L[i], 1, 1) == "\002") some = 1 }
  if (tot <= cap) { for (i = a; i <= b; i++) print shown(L[i], hint); return some }
  used = 0; k = a
  while (k <= b && substr(L[k], 1, 1) != "\002" && used + length(L[k]) + 1 + length(cutmark(left - 1, hint)) + 1 <= cap) { used += length(L[k]) + 1; print L[k]; left--; k++ }
  print ell(cutmark(left, hint), cap - used - 1)
  return 1 }
'
_wdg_awk() {  # <program> [<awk operand>...]: the shared functions, then the program
  local prog="$1"
  shift
  LC_ALL=C awk "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WT_AWK_ENT$_WDG_AWK_LIB$prog" "$@"
}

# --- Inputs: what the sections read ---------------------------------------------------------------------

# _wdg_inputs: git's answers, asked at once (header). After it WDG_GIT, WDG_HEAD, WDG_HAVE_WIKI (git
# sees the wiki, and there is a base), WDG_TASKBR, and the pages in $RT/page.<n> (_wdg_pages)
_wdg_inputs() {
  local l cur="" nm="" b
  _wdg_start "plain -C $WIKI_ROOT rev-parse --show-toplevel --show-prefix" "$WIKI_ROOT" rev-parse --show-toplevel --show-prefix
  [ -d "$WIKI_DIR" ] && _wdg_start "plain -C $WIKI_DIR rev-parse --show-toplevel --show-prefix" "$WIKI_DIR" rev-parse --show-toplevel --show-prefix
  # these answer alike from anywhere in the work tree
  l='^(sumela\.baserefs|init\.defaultbranch|remote\..+\.url|remote\..+\.promisor|extensions\.partialclone)$'
  _wdg_start "config --show-scope --get-regexp $l" "$WIKI_ROOT" config --show-scope --get-regexp "$l"
  l='^sumela\.(devkey|devkeyclaimed|teamremotes|teampullrefs)$'
  _wdg_start "config --show-scope --get-regexp $l" "$WIKI_ROOT" config --show-scope --get-regexp "$l"
  _wdg_start "worktree list --porcelain" "$WIKI_ROOT" worktree list --porcelain
  _wdg_start "rev-parse --path-format=absolute --git-common-dir --git-path sumela-wiki" "$WIKI_ROOT" rev-parse --path-format=absolute --git-common-dir --git-path sumela-wiki
  _wdg_join
  wiki_work_tree || return 0
  WDG_GIT=true
  # HEAD and its branch, from this worktree's entry: two questions the helpers need not ask git again
  while IFS= read -r l; do
    case "$l" in
      "worktree "*) [ "$cur" != "$WIKI_TOP" ] || break; cur="${l#worktree }" ;;
      "HEAD "*) [ "$cur" != "$WIKI_TOP" ] || WDG_HEAD="${l#HEAD }" ;;
      "branch "*) [ "$cur" != "$WIKI_TOP" ] || nm="${l#branch }" ;;
    esac
  done <<EOF
$(wiki_git worktree list --porcelain)
EOF
  if [ -n "$WDG_HEAD" ]; then
    if [ -n "$nm" ]; then _wdg_answer "symbolic-ref -q HEAD" 0 "$nm"; else _wdg_answer "symbolic-ref -q HEAD" 1; fi
    case "$WDG_HEAD" in *[!0]*) _wdg_answer "rev-parse -q --verify HEAD^{commit}" 0 "$WDG_HEAD" ;; *) WDG_HEAD="" ;; esac       # a branch without a commit: zeros
  fi
  _wtm_clock
  _wtm_cfg
  wiki_bases_load || internal_error "cannot read the bases (git's message is above)"
  wiki_head_base_find || internal_error "cannot read HEAD and the bases (git's message is above)"
  WT_BRANCH="${HEAD_REF#refs/heads/}" WT_TASKBR=false
  if [ -n "$HEAD_REF" ] && [ "$HEAD_ON_BASE" = false ] && [ -n "$FIRST_BASE" ]; then WT_TASKBR=true; fi
  WDG_TASKBR="$WT_TASKBR"
  [ -n "$WIKI_TOP_REL" ] && [ -n "$FIRST_BASE" ] && WDG_HAVE_WIKI=true
  if [ -n "$WIKI_TOP_REL" ] && [ -d "$WIKI_DIR/_tasks" ] && { [ "$WDG_TASKBR" = true ] || [ -z "$FIRST_BASE" ]; }; then
    _wdg_start "ls-files -- $WIKI_TOP_REL/_tasks" "$WIKI_TOP" ls-files -- "$WIKI_TOP_REL/_tasks"
  fi
  return 0
}

# _wdg_refs: the for-each-ref the team view and the read view ask (the same arguments)
_wdg_refs() {
  local nm="" b f='--format=%(refname)%09%(committerdate:unix)%09%(symref)%09%(tree)'
  for b in $BASE_REFS; do nm="$nm --no-merged=$b"; done
  # shellcheck disable=SC2086
  _wdg_start "for-each-ref --sort=-committerdate $f$nm refs/heads refs/remotes" "$WIKI_TOP" for-each-ref --sort=-committerdate "$f" $nm refs/heads refs/remotes
}

# _wdg_branch_start: what tells whether the branch moved on after its Continue Point (HEAD's)
_wdg_branch_start() {
  [ "$WDG_TASKBR" = true ] && [ "$HEAD_BASE_HOW" != unborn ] || return 0
  # shellcheck disable=SC2086
  _wdg_start wdg-commits "$WIKI_TOP" log --no-merges --no-renames --name-only --format=%x01%ct -n 100 HEAD --not $BASE_REFS --
  _wdg_start wdg-status "$WIKI_TOP" --no-optional-locks status --porcelain=v1 -z --no-renames --untracked-files=normal
}

# _wdg_pages_start: the base's pages, one cat-file --batch
_wdg_pages_start() {
  local p
  [ "$WDG_HAVE_WIKI" = true ] || return 0
  for p in active-project-context _INDEX _LOG architecture-decisions; do
    printf '%s:%s/%s.md\n' "$HEAD_BASE" "$WIKI_TOP_REL" "$p"
  done > "$RT/pages.in"
  WDG_IN="$RT/pages.in"
  _wdg_start wdg-pages "$WIKI_TOP" cat-file --batch='%(objecttype) %(objectsize)'
  WDG_IN=""
}

# _wdg_pages: $RT/page.1 (active-project-context.md) and page.2 (_INDEX.md), $RT/log.tsv ("<date>
# <type | topic>": the 2 newest headers) and $RT/ad.tsv ("<entries> <in force>", then the three newest
# in force, "<number> <title>"), and
# $RT/pages.tsv ("<n> <size | -1 (none)> <base | here>"; "lint <date | ->" last): from the base, or this
# checkout for a page the base does not hold
_wdg_pages() {
  local raw=/dev/null n=0 p has=""
  for p in active-project-context _INDEX _LOG architecture-decisions; do
    n=$((n + 1)); _wiki_copy_file_ok "$WIKI_DIR" "$p.md" && has="$has $n "
  done
  if _wdg_find wdg-pages; then
    LC_ALL=C tr '\000' '\001' < "$RT/pf.$WDG_AT.out" > "$RT/pages.raw" || internal_error "reading the base's pages failed"
    raw="$RT/pages.raw"
  fi
  WDG_RAW="$raw" WDG_DIR="$WIKI_DIR" WDG_RT="$RT" WDG_HAS="$has" LC_ALL=C awk '
    function out(n, s) {
      if (n == 3) {
        if (substr(s, 1, 4) != "## [" || s !~ /^## \[[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]\]/) return
        d = substr(s, 5, 10); t = substr(s, 16); sub(/^[ \t]+/, "", t)
        if (t ~ /^lint([ \t|]|$)/ && t !~ /^lint[ \t]*\|[ \t]*Auto memory update/ && d > lint) lint = d
        if (d >= d1) { d2 = d1; t2 = t1; d1 = d; t1 = t } else if (d >= d2) { d2 = d; t2 = t }
        return }
      if (n == 4) {
        if (!index("# `~-*Ss\t", substr(s, 1, 1))) return
        if (s ~ /^ ? ? ?(```|~~~)/) { fence = !fence; return }
        if (fence) return
        if (s ~ /^##+[ \t]+AD-[0-9]+/) { x = s; sub(/^##+[ \t]+AD-/, "", x); match(x, /^[0-9]+/); if (RLENGTH > 9) { id = ""; return }; id = x + 0; sub(/^[0-9]+/, "", x)
          sub(/^[ \t]*(:|\.|-|\342\200\224|\342\200\223)?[ \t]*/, "", x)
          ADT[id] = x; ADS[id] = ""; return }
        if (id != "" && ADS[id] == "" && s ~ /^[ \t]*([-*][ \t]+)?(\*\*)?[Ss]tatus(\*\*)?:/) { x = tolower(s); sub(/^[^:]*:(\*\*)?[ \t]*/, "", x); ADS[id] = (x == "") ? "-" : x }
        return }
      if (big) {
        if (substr(s, 1, 3) == "## ") { left_out(n); acc = 0 }
        else { acc += length(s) + 1; if (acc > 4000) { om++; return } } }
      print s > (rt "/page." n) }
    function left_out(n) { if (om) print "\002" om > (rt "/page." n); om = 0 }
    function text(n, s) { sub(/\r$/, "", s); if (first) { first = 0; if (sub(/^\357\273\277/, "", s) && s == "") return }; out(n, s) }
    BEGIN {
      rt = ENVIRON["WDG_RT"]; dir = ENVIRON["WDG_DIR"]; raw = ENVIRON["WDG_RAW"]; lint = ""; d1 = ""; d2 = ""; id = ""
      nm[1] = "active-project-context"; nm[2] = "_INDEX"; nm[3] = "_LOG"; nm[4] = "architecture-decisions"
      for (n = 1; n <= 2; n++) printf "" > (rt "/page." n)
      for (n = 1; n <= 4; n++) sz[n] = -1
      n = 0; need = 0
      while ((getline s < raw) > 0) {
        if (need > 0) { need -= length(s) + 1; if (need > 0 || s != "") text(n, s); continue }
        left_out(n); acc = 0; n++; if (n > 4) break
        if (s ~ /^blob [0-9]+$/) { sz[n] = substr(s, 6) + 0; where[n] = "base"; need = sz[n] + 1; first = 1; big = (sz[n] > 32000) } }
      left_out(n)
      for (n = 1; n <= 4; n++) { if (sz[n] >= 0) continue
        where[n] = "here"; if (!index(ENVIRON["WDG_HAS"], " " n " ")) continue
        f = dir "/" nm[n] ".md"; first = 1; k = 0; acc = 0; om = 0
        while ((getline s < f) > 0) k += length(s) + 1
        close(f); if (!k) continue
        sz[n] = k; big = (k > 32000); while ((getline s < f) > 0) text(n, s)
        close(f); left_out(n) }
      for (n = 1; n <= 4; n++) print n "\t" sz[n] "\t" where[n] > (rt "/pages.tsv")
      print "lint\t" (lint == "" ? "-" : lint) > (rt "/pages.tsv")
      printf "" > (rt "/log.tsv"); if (d1 != "") print d1 "\t" t1 > (rt "/log.tsv"); if (d2 != "") print d2 "\t" t2 > (rt "/log.tsv")
      n = 0; m = 0; for (k in ADT) { n++; if (ADS[k] ~ /^(superseded|deprecated|rejected|withdrawn)/) delete ADT[k]; else m++ }
      print n "\t" m > (rt "/ad.tsv")
      for (i = 1; i <= 3; i++) { b = -1; for (k in ADT) if (k + 0 > b) b = k + 0; if (b < 0) break; print b "\t" ADT[b] > (rt "/ad.tsv"); delete ADT[b] }
    }' || internal_error "reading the base's pages failed"
}

# --- Section 1: the header ---------------------------------------------------------------------------------

_wdg_tool() {  # sets WDG_TOOL, the path the header names (RT-10), $HOME as ~ when it is git's spelling
  if [ "$WDG_GIT" = true ]; then WDG_TOOL="$(_wt_tool_path)"; else WDG_TOOL="$WIKI_TOOL_DIR/sumela-wiki.sh"; fi
  WDG_HOME=""
  case "${HOME:-}" in /?*) WDG_HOME="${HOME%/}" ;; esac
}
_wdg_header() {
  local how="" n=0 b
  _wdg_tool
  for b in $BASE_REFS; do n=$((n + 1)); done
  [ "$HEAD_BASE_HOW" = nearest ] && how="nearest of $n"
  if [ "$WDG_GIT" = true ]; then _wtm_fetch_time; else WTM_FETCH="no git"; fi
  WDG_B="$WT_BRANCH" WDG_H="$WDG_HEAD" WDG_BN="$(_wiki_bases_short "${HEAD_BASE:-}")" WDG_BH="$how" WDG_FT="$WTM_FETCH" WDG_T="$WDG_TOOL" WDG_HM="$WDG_HOME" WDG_G="$WDG_GIT" \
    _wdg_awk 'BEGIN { DOT = " \302\267 "
      t = ENVIRON["WDG_T"]; h = ENVIRON["WDG_HM"]; if (h != "" && index(t, h "/") == 1) t = "~" substr(t, length(h) + 1)
      t = cl(t); if (length(t) > 160) { e = t; while (length(e) > 100) { k = index(substr(e, 2), "/"); if (!k) break; e = substr(e, k + 1) }
        if (length(e) > 110) e = ""
        t = wiki_cut(t, 157 - length(e) - 27) "\342\200\246" e " (digest --fallback: whole)" }
      t2 = "tool: " t " (PowerShell: .ps1)"
      if (ENVIRON["WDG_G"] != "true") l = "SumelaOS wiki digest: not a git work tree"
      else {
        b = ENVIRON["WDG_B"]; b = (b == "") ? "detached HEAD" : ell(cl(b), 60)
        hd = ENVIRON["WDG_H"]; hd = (hd == "") ? " (no commit yet)" : " @ " substr(hd, 1, 10)
        ft = ENVIRON["WDG_FT"]; ft = (ft ~ /^[0-9]/) ? "last fetch " substr(ft, 1, 16) "Z" : ft
        avail = 300 - length(t2) - 2
        bn = cl(ENVIRON["WDG_BN"]); bh = ENVIRON["WDG_BH"]
        l = "SumelaOS wiki digest: " b hd
        base = (bn == "") ? "no base" : "base "
        room = avail - length(l) - length(DOT) - length(base) - length(DOT) - length(ft)
        if (room < 12 && b != "detached HEAD") { l = "digest: " b hd; room = avail - length(l) - length(DOT) - length(base) - length(DOT) - length(ft) }
        if (bn != "") { if (room < 8) { base = ""; bn = "" } else { bn = ell(bn, room < 40 ? room : 40); if (bh != "" && length(bn) + length(bh) + 3 <= room) bn = bn " (" bh ")" } }
        if (base != "") l = l DOT base bn
        if (length(l) + length(DOT) + length(ft) <= avail) l = l DOT ft
        l = wiki_cut(l, avail) }
      print l; print t2 }' > "$RT/s.header" || internal_error "rendering the header failed"
}

# --- Section 4: current state --------------------------------------------------------------------------------

_wdg_current() {
  local size where budget rel n
  size=-1 where=here
  while IFS="$WIKI_TAB" read -r n a b; do [ "$n" = 1 ] && { size="$a"; where="$b"; }; done < "$RT/pages.tsv"
  wiki_budget budget wiki-page active-project-context.md
  rel="$WIKI_REL/active-project-context.md"
  WDG_F="$RT/page.1" WDG_SZ="$size" WDG_WH="$where" WDG_BUD="$budget" WDG_R="$rel" WDG_META="$RT/current.meta" _wdg_awk '
    function put(k, s) { SN[k]++; SL[k, SN[k]] = s }
    BEGIN {
      SZ = ENVIRON["WDG_SZ"] + 0; BUD = ENVIRON["WDG_BUD"] + 0; META = ENVIRON["WDG_META"]; rel = ell(cl(ENVIRON["WDG_R"]), 120); printf "" > META
      src = (ENVIRON["WDG_WH"] == "base") ? "base" : "this checkout"
      if (SZ < 0) { print "# Current state"; print "(no active-project-context.md on the base or in this checkout)"; exit }
      page(ENVIRON["WDG_F"]); mx = 0; nraw = 0; if (SZ <= 16000) for (i = 1; (i in RAW); i++) { nraw++; if (length(RAW[i]) > mx) mx = length(RAW[i]) }
      print "# Current state (" src (PDU == "" ? "" : ", " PDU) ")"
      ns = 0; SN[0] = 0; SH[0] = ""; focus = 0; old = 0
      for (i = 1; i <= PN; i++) { s = PT[i]
        if (!PF[i]) {
          if (s ~ /^# /) continue
          if (s ~ /^## /) { SH[++ns] = cl(s); SN[ns] = 0; if (s ~ /^## Focus[ \t]*$/) focus = 1; if (s ~ /^## Active (Work|Sprint)/) old = 1; continue }
          if (ns == 0 && s ~ /^>/) continue }
        put(ns, (substr(s, 1, 1) == "\002") ? s : guard(cl(s))) }
      n = 0
      if (focus && !old) {
        for (k = 0; k <= ns; k++) { if (k) L[++n] = SH[k]; for (i = 1; i <= SN[k]; i++) L[++n] = SL[k, i] }
        tot = 0; for (i = 1; i <= n; i++) tot += (substr(L[i], 1, 1) == "\002") ? BUD : length(L[i]) + 1
        if (tot > BUD) for (i = 1; i <= n; i++) L[i] = ell(L[i], 400)
        if (n == 0) print "(the page is empty)"
        if (capfit(L, 1, n, BUD, "over the page budget (W01): " rel)) print "cut" > META
        if (SZ > BUD) print "w01\t" SZ > META
        exit }
      # a legacy page: Active Work left out, the other sections with text share 2,500 B
      skip = 0; m = 0
      for (k = 0; k <= ns; k++) { if (SH[k] ~ /^## Active Work/) { skip = 1; continue }
        if (SN[k] == 0) continue
        m++; KS[m] = k; z = (k ? length(SH[k]) + 1 : 0); for (i = 1; i <= SN[k]; i++) { SL[k, i] = ell(SL[k, i], 400); z += (substr(SL[k, i], 1, 1) == "\002") ? 2500 : length(SL[k, i]) + 1 }; Z[m] = z; got[m] = 0 }
      left = 2500; open_ = m; cutn = 0
      while (open_ > 0) { share = int(left / open_); hit = 0
        for (i = 1; i <= m; i++) if (!got[i] && Z[i] <= share) { got[i] = Z[i]; left -= Z[i]; open_--; hit = 1 }
        if (!hit) { for (i = 1; i <= m; i++) if (!got[i]) { got[i] = share; cutn++ }; break } }
      if (skip || cutn) {
        printf "[a legacy page, %d B: %s%s until it is compacted]\n", SZ, (skip ? "its per-developer section is left out" (cutn ? " and " : "") : ""), (cutn ? "the rest is cut to 2,500 B" : "")
        if (SZ <= 16000 && nraw <= 2000 && mx <= 2000) print "[when the task needs the rest, you may Read " rel " whole, later]"
        print "cut" > META }
      if (m == 0 && !skip) print "(the page is empty)"
      for (j = 1; j <= m; j++) { k = KS[j]; n = 0; split("", L); if (k) L[++n] = SH[k]; for (i = 1; i <= SN[k]; i++) L[++n] = SL[k, i]
        capfit(L, 1, n, got[j], "the page") } }' > "$RT/s.current" || internal_error "rendering the current state failed"
  ! LC_ALL=C grep -q '^cut' "$RT/current.meta" || : > "$RT/s.current.cut"
}

# --- Section 5: the catalog head ---------------------------------------------------------------------------

_wdg_catalog() {
  WDG_F="$RT/page.2" WDG_AD="$RT/ad.tsv" WDG_META="$RT/s.catalog.cut" _wdg_awk '
    BEGIN { DOT = " \302\267 "; AR = " \342\206\222 "
      print "# Catalog"
      p = "Pointers: decisions" AR "entry architecture-decisions --list" DOT "debt" AR "entry tech-debt-and-known-issues --list" DOT "pages" AR "catalog index" DOT "anything" AR "search \"<terms>\""
      print p; room = 450 - 10 - length(p) - 1
      # the decisions first in the arithmetic: at most 170 B, the Core pages take what is left
      d = ""; n = 0; f = 0; k = 0
      if ((getline s < ENVIRON["WDG_AD"]) > 0) { split(s, a, "\t"); n = a[1] + 0; f = a[2] + 0 }
      while ((getline s < ENVIRON["WDG_AD"]) > 0) { split(s, a, "\t"); t = s; sub(/^[^\t]*\t/, "", t); T[++k] = sprintf("AD-%02d", a[1]) " " cl(t) }
      if (n > 0) { d = "Decisions: " f " in force" (n > f ? " of " n : ""); if (k) { d = d "; newest: "; w = int((170 - length(d) - (k - 1) * length(DOT)) / k); for (i = 1; i <= k; i++) d = d (i > 1 ? DOT : "") ell(T[i], w) }
        room -= length(d) + 1 }
      page(ENVIRON["WDG_F"]); core = 0; m = 0
      for (i = 1; i <= PN; i++) { if (PF[i]) continue; s = PT[i]
        if (s ~ /^## /) { core = (s ~ /^## Core/); continue }
        if (!core) continue
        x = ""; a1 = index(s, "[["); if (a1) { x = substr(s, a1 + 2); b1 = index(x, "]]"); x = b1 ? substr(x, 1, b1 - 1) : ""; sub(/[|#].*$/, "", x) }
        else { a1 = index(s, "]("); if (a1) { x = substr(s, a1 + 2); b1 = index(x, ")"); x = b1 ? substr(x, 1, b1 - 1) : ""; sub(/#.*$/, "", x); sub(/\.md$/, "", x) } }
        x = cl(x); if (x != "" && !(x in seen)) { seen[x] = 1; C[++m] = ell(x, 60) } }
      if (m) { l = "Core pages: "; k = 0
        for (i = 1; i <= m; i++) { t = (k ? ", " : "") C[i]; r = (i < m) ? length(", +" (m - i) " more") : 0
          if (length(l) + length(t) + r + 1 > room) break; l = l t; k++ }
        if (k < m) { l = l (k ? ", " : "") "+" (m - k) " more"; print "cut" > ENVIRON["WDG_META"] }
        if (length(l) + 1 <= room) print l }
      if (d != "") print d }' > "$RT/s.catalog" || internal_error "rendering the catalog failed"
}

# --- Sections 7 and 8: recently landed, the log --------------------------------------------------------------

_wdg_landed_start() {
  [ "$WDG_HAVE_WIKI" = true ] || return 0
  _wdg_start wdg-landed "$WIKI_TOP" log --first-parent --merges -n 3 --format=%cs%x09%s "$HEAD_BASE" --
}
_wdg_landed_log() {
  local landed=/dev/null
  _wdg_find wdg-landed && landed="$RT/pf.$WDG_AT.out"
  WDG_L="$landed" WDG_G="$RT/log.tsv" WDG_OL="$RT/s.landed" WDG_OG="$RT/s.log" _wdg_awk '
    function item(s, w, m,   t, x, y) { t = index(s, "\t"); x = substr(s, t + 1)
      if (m) { # what git and the hosts write around the branch name
        if (match(x, /^Merge (remote-tracking )?branch \047[^\047]+\047/)) { y = substr(x, 1, RLENGTH); x = substr(x, RLENGTH + 1); sub(/^[^\047]*\047/, "", y); sub(/\047$/, "", y); sub(/^ into [^ ]+/, "", x); x = y x }
        else if (x ~ /^Merge pull request #[0-9]+ from [^ \/]+\/[^ ]+$/) { y = x; sub(/^Merge pull request /, "", y); sub(/ .*$/, "", y); sub(/^.* from [^\/]+\//, "", x); x = x " (" y ")" }
        else if (x ~ /^Merged in [^ ]+ \(pull request #[0-9]+\)$/) { y = x; sub(/^.*pull request /, "", y); sub(/^Merged in /, "", x); sub(/ .*$/, "", x); x = x " (" y } }
      return ell("- " substr(s, 1, t - 1) " " cl(x), w) }
    BEGIN { n = 0; while ((getline s < ENVIRON["WDG_L"]) > 0) { if (!n++) print "# Recently landed" > ENVIRON["WDG_OL"]; print item(s, 59, 1) > ENVIRON["WDG_OL"] }
      n = 0; while ((getline s < ENVIRON["WDG_G"]) > 0) { if (!n++) print "# Log" > ENVIRON["WDG_OG"]; print item(s, 56, 0) > ENVIRON["WDG_OG"] } }' ||
    internal_error "rendering what landed and the log failed"
}

# --- Section 3: your work -------------------------------------------------------------------------------------

# _wdg_own: $RT/own.sorted, the reader's open tasks, the most recently updated first, from the team view's
# own rows: <key> <status> <where: w | h | b | r> <the copy there: its file | its full refname> <worktree
# | -> <branch | -> <Continue Point stamp, branch, next> <title> <blob>. Where the task goes on: w, the
# worktree that has checked out the branch of its newest Continue Point line (of the copy there; the
# newest such line when several do); else where the bound copy is: h this checkout (also when the
# task goes on here), b another worktree, r a ref no worktree holds.
_wdg_own() {
  : > "$RT/own.sorted"
  [ -s "$RT/own.tsv" ] || return 0
  [ -f "$RT/loc.wt" ] || : > "$RT/loc.wt"
  WDG_TOP="$WIKI_TOP" WDG_W="$WIKI_TOP_REL" LC_ALL=C awk -F '\t' -v OFS='\t' '
    BEGIN { TOP = ENVIRON["WDG_TOP"]; W = ENVIRON["WDG_W"] }
    FILENAME == ARGV[1] { t = index($0, "\t"); w = substr($0, t + 1); if (!(w in s)) { s[w] = 1; P[n++] = w }; next }
    FILENAME == ARGV[2] { br[$1] = $2; next }
    $1 == "@" { wt = P[$3 + 0]; if (br[wt] == "refs/heads/" $5 && (!($2 in as) || $4 > as[$2])) { as[$2] = $4; aw[$2] = wt; ab[$2] = $5 }; next }
    { r[++nr] = $0 }
    END { for (i = 1; i <= nr; i++) { split(r[i], x, "\t"); key = x[1]; k = x[4]; wt = "-"; b = "-"; f = x[5]
        if (k == "w") { wt = P[x[5] + 0]; f = wt "/" W "/_tasks/" key ".md"; k = (wt == TOP) ? "h" : "b" } else k = "r"
        if (key in as) { wt = aw[key]; b = ab[key]; k = (wt == TOP) ? "h" : "w"; f = wt "/" W "/_tasks/" key ".md" }
        print x[7], sprintf("%020d", x[8]), key, x[2], k, f, wt, b, x[9], x[10], x[11], x[12], x[6] } }' "$RT/loc.wt" "$RT/wt.tsv" "$RT/own.tsv" |
    LC_ALL=C sort -t "$WIKI_TAB" -k1,1r -k2,2r -k3,3r | LC_ALL=C cut -f3- > "$RT/own.sorted" || internal_error "ordering the reader's tasks failed"
}

# _wdg_stale <dir | -> <commits output> <status output> <stamp>: sets WDG_STALE to "1" when the branch
# moved on more than a minute after <stamp>, outside the wiki (header: stale)
_wdg_stale() {
  local dir="$1" commits="$2" status="$3" stamp="$4" ref p out
  WDG_STALE=""
  _wtm_stamp_ok "$stamp" || return 0
  out="$(WDG_S="$stamp" WDG_P="$WIKI_TOP_REL/" LC_ALL=C awk "$_WTM_AWK_ISO"'
    function epoch(s,   y, m, d, era, yoe, doy, doe) { y = substr(s, 1, 4) + 0; m = substr(s, 6, 2) + 0; d = substr(s, 9, 2) + 0; if (m <= 2) y--
      era = int(y / 400); yoe = y - era * 400; doy = int((153 * (m + (m > 2 ? -3 : 9)) + 2) / 5) + d - 1; doe = yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
      return (era * 146097 + doe - 719468) * 86400 + substr(s, 12, 2) * 3600 + substr(s, 15, 2) * 60 + substr(s, 18, 2) }
    BEGIN { lim = epoch(ENVIRON["WDG_S"]) + 60; pre = ENVIRON["WDG_P"] }
    /^\001/ { new = (substr($0, 2) + 0 > lim); next }
    new && $0 != "" && index($0, pre) != 1 { hit = 1; exit }
    END { if (hit) { print "hit"; exit }
      t = iso(lim); gsub(/[-:TZ]/, "", t); print substr(t, 1, 12) "." substr(t, 13, 2) }' < "$commits")" || internal_error "reading the branch's commits failed"
  if [ "$out" = hit ]; then WDG_STALE=1; return 0; fi
  [ "$dir" != - ] && [ -s "$status" ] || return 0
  ref="$RT/stale.ref"
  TZ=UTC touch -t "$out" "$ref" 2>/dev/null || return 0
  while IFS= read -r p; do
    [ -n "$p" ] && [ "$dir/$p" -nt "$ref" ] && { WDG_STALE=1; break; }
  done <<EOF
$(LC_ALL=C tr '\000' '\n' < "$status" | WDG_P="$WIKI_TOP_REL/" LC_ALL=C awk 'BEGIN { pre = ENVIRON["WDG_P"] }
    substr($0, 3, 1) != " " { next } { x = substr($0, 1, 2); p = substr($0, 4) }
    x ~ /D$/ || x == "D " || index(p, pre) == 1 { next } ++n <= 300 { print p }')
EOF
  return 0
}

# _wdg_legacy: on a task branch without a record, $RT/legacy.txt: the path of the newest legacy
# summary of this branch that has a "## Task Ground Rules" section, then that section's lines
# (header: YOUR WORK); empty when there is none
_wdg_legacy() {
  local rel l
  : > "$RT/legacy.txt"
  [ "$WDG_TASKBR" = true ] && [ "$HEAD_BASE_HOW" != unborn ] || return 0
  case "$WIKI_SUMMARIES_REL" in
    "$WIKI_REL"/?*) [ -n "$WIKI_TOP_REL" ] || return 0; rel="$WIKI_TOP_REL/${WIKI_SUMMARIES_REL#"$WIKI_REL"/}" ;;
    /*|[A-Za-z]:/*) return 0 ;;
    *) rel="$WIKI_PREFIX$WIKI_SUMMARIES_REL" ;;
  esac
  [ -d "$WIKI_SUMMARIES_DIR" ] && [ ! -L "$WIKI_SUMMARIES_DIR" ] || return 0
  _wdg_start wdg-sum-added "$WIKI_TOP" log --first-parent --no-merges --no-renames --diff-filter=A --name-only --format= "$HEAD_BASE..HEAD" -- "$rel/"
  _wdg_start wdg-sum-new "$WIKI_TOP" ls-files -o -- "$rel/"
  _wdg_join
  { _wdg_hit wdg-sum-added && _wdg_hit wdg-sum-new; } > "$RT/legacy.in" || internal_error "git could not list this branch's session summaries"
  [ -s "$RT/legacy.in" ] || return 0
  WDG_D="$rel/" LC_ALL=C awk 'BEGIN { d = ENVIRON["WDG_D"] } index($0, d) == 1 && !s[$0]++ { n = substr($0, length(d) + 1); if (n ~ /\.md$/ && !index(n, "/")) print n }' < "$RT/legacy.in" |
    LC_ALL=C sort -r | while IFS= read -r l; do ! wiki_regular_file "$WIKI_SUMMARIES_DIR/$l" || printf '%s\n' "$l"; done | sed 20q > "$RT/legacy.names" || internal_error "ordering the session summaries failed"
  WDG_D="$WIKI_SUMMARIES_DIR/" WDG_SR="$WIKI_SUMMARIES_REL/" WDG_B="$WT_BRANCH" _wdg_awk '
    { f = ENVIRON["WDG_D"] $0; n = readall(f); if (n == 0) next
      b = ""; i = 1
      if (RAW[1] == "---") { for (k = 2; k <= n; k++) { if (RAW[k] == "---") break; if (b == "" && RAW[k] ~ /^branch:/) { b = RAW[k]; sub(/^branch:[ \t]*/, "", b); sub(/[ \t]+$/, "", b); if (b ~ /^".*"$/ || b ~ /^\047.*\047$/) b = substr(b, 2, length(b) - 2) } } }
      if (b != "" && b != ENVIRON["WDG_B"]) next
      if (b == "" && best != "") next
      page(f); on = 0; m = 0; split("", T)
      for (i = 1; i <= PN; i++) { if (!PF[i] && PT[i] ~ /^##? /) { if (on) break; on = (PT[i] ~ /^## Task Ground Rules/); if (on) has = 1; continue }
        if (on) T[++m] = PT[i] }
      if (!has) next
      has = 0; best = ENVIRON["WDG_SR"] $0; bm = m; for (i = 1; i <= m; i++) BT[i] = T[i]
      if (b != "") exit }
    END { if (best == "" || bm == 0 || (bm == 1 && tolower(BT[1]) ~ /^[-* ]*(none|n\/a|-)[ .]*$/)) exit
      print best; for (i = 1; i <= bm; i++) print guard(cl(BT[i])) }' < "$RT/legacy.names" > "$RT/legacy.txt" ||
    internal_error "reading the session summaries failed"
}

# _wdg_pick: _wt_resolve_pick, once per run
_wdg_pick() {
  if [ -z "$WDG_PICKED" ]; then WT_SCAN_FEW=true; if _wt_resolve_pick; then WDG_PICKED=yes; else WDG_PICKED=no; fi; fi
  [ "$WDG_PICKED" = yes ]
}

# _wdg_view <key> <this checkout's file | "">: lib/wiki-task.sh's read view of the record: $RT/view.md
# and the variables of _wt_view and _wt_view_src
_wdg_view() {
  WT_VIEW_COPIES="" WT_VIEW_PICK="" WT_VIEW_TARGET=HEAD
  _wt_view "$1" "$2"
  [ "$WT_VIEW_N" -gt 0 ] || internal_error "the record $1 cannot be read"
  _wt_view_src
}

# _wdg_work <variant: full | branch> <cap>: the section's facts, then its text into $RT/s.wip; WDG_MAIN is
# the record it shows ("" when none)
_wdg_work() {
  local variant="$1" key="" file="" label=current where=- b="" w="-" wd="" commits=/dev/null status=/dev/null stamp="" cb="" handoff="" n l f
  WDG_MAIN=""
  [ "$WDG_GIT" = false ] || _wt_worktrees
  if [ "$WDG_TASKBR" = true ]; then
    if _wdg_pick; then key="$WT_KEY" file="$WT_FILE"; fi
  elif [ "$WDG_HAVE_WIKI" = true ]; then
    label=applies
    IFS="$WIKI_TAB" read -r key n where f w b n < "$RT/own.sorted" || key=""
    [ -n "$key" ] && _wt_here_file file "$key"
  else
    label=applies
    if [ "$WDG_GIT" = true ] && _wdg_pick; then key="$WT_KEY" file="$WT_FILE"; fi
  fi
  if [ -n "$key" ]; then
    WDG_MAIN="$key"
    _wdg_view "$key" "$file"
    # the Continue Point line: this branch's on a task branch, else the newest; each stamp capped at
    # now, one past now plus a day left out
    WDG_B="$( [ "$label" = current ] && printf '%s' "$WT_BRANCH")" WDG_N="$WT_NOW" WDG_N1="$WT_NOW1" LC_ALL=C awk '
      function lastck(t,   i, k, n) { k = " \302\267 checkpoint: "; n = length(k); for (i = length(t) - n + 1; i > 0; i--) if (substr(t, i, n) == k) return i; return 0 }
      BEGIN { me = ENVIRON["WDG_B"]; now = ENVIRON["WDG_N"]; n1 = ENVIRON["WDG_N1"] }
      /^## / { cp = ($0 == "## Continue Point"); br = ""; next }
      cp && /^### / { br = substr($0, 5); next }
      cp && /^- [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z/ { st = substr($0, 3, 20); if (st > n1) next
        c = (st > now) ? now : st; m = (me != "" && br == me); if (bs == "" || m > bm || (m == bm && c > bs)) { bs = c; bm = m; bb = br; bt = $0 } }
      END { if (bs == "") exit; sub(/^- [^ ]+ \302\267 /, "", bt); p = lastck(bt); if (p) bt = substr(bt, 1, p - 1); print bs; print bb; print bt }' < "$RT/view.md" > "$RT/cp.txt" ||
      internal_error "reading the Continue Point failed"
    { IFS= read -r stamp; IFS= read -r cb; } < "$RT/cp.txt" || :
    if [ "$label" = applies ]; then
      # where the task goes on (_wdg_own); else the branch its newest Continue Point line names, which no
      # worktree has checked out; else no branch yet, and the worktree its record is in when not this one
      case "$where" in
        w|h) if [ "$b" != - ]; then wd="$w"; else b=""; fi ;;
        *) b="" ;;
      esac
      if [ -z "$b" ]; then
        b="$cb"
        [ -n "$b" ] || [ "$WT_VIEW_LOCAL" = true ] || [ "$WT_VIEW_KIND" != worktree ] || wd="${WT_VIEW_WHERE%/"$WIKI_TOP_REL"/_tasks/"$key".md}"
      fi
    else
      b="$WT_BRANCH" wd="$WIKI_TOP"
    fi
    if [ -n "$stamp" ]; then
      if [ "$label" = current ]; then
        _wdg_find wdg-commits && commits="$RT/pf.$WDG_AT.out"
        _wdg_find wdg-status && status="$RT/pf.$WDG_AT.out"
        _wdg_stale "$WIKI_TOP" "$commits" "$status" "$stamp"
      elif [ -n "$b" ] && [ -n "$wd" ]; then
        # shellcheck disable=SC2086
        _wdg_start wdg-commits "$wd" log --no-merges --no-renames --name-only --format=%x01%ct -n 100 "refs/heads/$b" --not $BASE_REFS --
        _wdg_start wdg-status "$wd" --no-optional-locks status --porcelain=v1 -z --no-renames --untracked-files=normal
        _wdg_join
        _wdg_find wdg-commits && commits="$RT/pf.$WDG_AT.out"
        _wdg_find wdg-status && status="$RT/pf.$WDG_AT.out"
        _wdg_stale "$wd" "$commits" "$status" "$stamp"
      fi
    fi
    l="$WIKI_ROOT"; [ -z "$wd" ] || l="$wd${WIKI_PREFIX:+/${WIKI_PREFIX%/}}"
    for f in "$l/.sumela/.handoff"/latest-*.md; do
      [ -f "$f" ] && [ ! -L "$f" ] || continue
      if [ -z "$handoff" ] || [ "$f" -nt "$handoff" ]; then handoff="$f"; fi
    done
  elif [ "$variant" = branch ] && [ "$WDG_IFREC" = true ] && { [ "$WDG_TASKBR" = false ] || [ "$WT_HOW" = none ]; }; then
    return 0
  elif [ "$WDG_TASKBR" = true ] && [ "$WT_HOW" = none ]; then
    _wdg_legacy
  fi
  # the other tasks (left out of --branch when the branch has a record); a copy no worktree holds is read here
  if [ "$variant" = full ] || [ "$label" = applies ] || [ -z "$key" ]; then
    WDG_K="$key" LC_ALL=C awk -F '\t' '$1 != ENVIRON["WDG_K"]' < "$RT/own.sorted" > "$RT/others.tsv" || internal_error "reading the reader's tasks failed"
  else : > "$RT/others.tsv"; fi
  _wdg_counts "$RT/others.tsv" 6 > "$RT/others.n"
  WDG_KEY="$key" WDG_LB="$label" WDG_B="$b" WDG_CO="$WT_BRANCH" WDG_WT="$wd" WDG_HM="$WDG_HOME" WDG_REL_="$([ -n "$key" ] && _wt_rel "$key")" WDG_LOC="$WT_VIEW_LOCAL" WDG_KIND="$WT_VIEW_KIND" \
    WDG_ME="${WTM_ME_RAW:-}" WDG_V="$RT/view.md" WDG_CP="$RT/cp.txt" WDG_ST="$WDG_STALE" WDG_HO="$handoff" WDG_O="$RT/others.n" WDG_HOW="$WT_HOW" WDG_HN="$WT_HOW_N" WDG_L1="$WT_HOW_L1B" WDG_L2="$WT_HOW_L2" \
    WDG_LEG="$RT/legacy.txt" WDG_SRC4="${WT_SRCT4:-}" WDG_S="${WT_SRC:-}" WDG_DN="${WT_VIEW_DIFFN:-0}" WDG_DO="${WT_DIFFAT:-}" WDG_C7="$(_wt_days_ago 7)" WDG_TB="$WDG_TASKBR" WDG_GT="$WDG_GIT" \
    WDG_CAP="$2" WDG_RCAP="$WDG_RULES" WDG_CUTF="$RT/s.wip.cut" _wdg_awk "$_WDG_AWK_WORK" > "$RT/s.wip" || internal_error "rendering your work failed"
}

# _wdg_counts <own.sorted rows> <max>: the first <max> rows as "<key> <status> <where> <worktree | branch>
# <rules in force> <decisions in force> <superseded> <Continue Point stamp, branch, next> <title>", then
# "+<n>" for the rest; the entries read as THE READ VIEW reads one copy (an ID struck in any line is struck).
# A copy that no worktree holds is read with one cat-file --batch.
_wdg_counts() {
  : > "$RT/cnt.raw"
  LC_ALL=C awk -F '\t' -v m="$2" 'NR <= m && $4 !~ /^(\/|[A-Za-z]:\/)/ { print $11 }' < "$1" > "$RT/cnt.in" || internal_error "reading the reader's tasks failed"
  if [ -s "$RT/cnt.in" ]; then
    wiki_git cat-file --batch < "$RT/cnt.in" | LC_ALL=C tr '\000' '\001' > "$RT/cnt.raw" || internal_error "git cat-file failed (the reader's tasks)"
  fi
  WDG_RAW="$RT/cnt.raw" _wdg_awk '
    function count(c,   j, id, q) { split("", F1); split("", S1); scan(c); for (j = 1; j <= NID[c]; j++) { id = IDS[c, j]; for (q = 1; q <= NCL[c, id]; q++) { if (ST[c, id, q]) S1[LT[c, id]]++; else F1[LT[c, id]]++ } } }
    BEGIN { FS = "\t"; entinit(); raw = ENVIRON["WDG_RAW"] }
    { if (NR > '"$2"') { more++; next }
      N[NR] = 0
      if ($4 !~ /^(\/|[A-Za-z]:\/)/) { if ((getline s < raw) > 0 && s ~ / blob [0-9]+$/) { split(s, h, " "); need = h[3] + 1
          while (need > 0 && (getline s < raw) > 0) { need -= length(s) + 1; if (need > 0 || s != "") { sub(/\r$/, "", s); T[NR, ++N[NR]] = u8fix(s) } } } }
      else { while ((getline s < $4) > 0) { sub(/\r$/, "", s); T[NR, ++N[NR]] = u8fix(s) }; close($4) }
      count(NR); w = $5; if ($3 == "r") { w = $4; sub(/^refs\/heads\//, "", w); sub(/^refs\/remotes\//, "", w) }
      print $1 "\t" $2 "\t" $3 "\t" w "\t" F1["R"] + 0 "\t" F1["D"] + 0 "\t" S1["D"] + 0 "\t" $7 "\t" $8 "\t" $9 "\t" $10 }
    END { if (more) print "+" more }' < "$1" || internal_error "reading the reader's tasks failed"
}

# The section's text. Every line that must be there (the label, the rules or the line that says they
# continue, the Next line, the markers) is paid for first; the lines after them take what is left, in
# their order, each list with its own marker (header: YOUR WORK).
_WDG_AWK_WORK='
function putl(s) { OUT[++NO] = s; USED += length(s) + 1 }
function home(p,   h) { h = ENVIRON["WDG_HM"]; return (h != "" && index(p, h "/") == 1) ? "~" substr(p, length(h) + 1) : p }
function tailcut(p, n) { p = cl(home(p)); if (length(p) <= n) return p; while (length(p) > n - 3) { k_ = index(substr(p, 2), "/"); if (!k_) return ell(p, n); p = substr(p, k_ + 1) } return "\342\200\246" p }
function lab(s) { return (s ~ /^worktree \//) ? "worktree " tailcut(substr(s, 10), 50) : ell(s, 60) }
function plural(n, w) { return n " " w (n == 1 ? "" : "s") }
function stru(s, n,   p, q) { if (length(s) <= n) return s; p = lasttilde(s); if (!p) return ell(s, n); q = "~~ \342\200\224 " substr(s, p + 7, 17); return ell(substr(s, 1, p - 1), n - length(q)) q }
function mark(s) { return (s ~ ("^- R[0-9]+ " DOT " [^ ]+ " DOT " agent " DOT " ")) ? s " [unconfirmed: binds only after task confirm " idof(s) "]" : s }
function headline(s,   t, h, by) { t = s; sub(/^- D[0-9]+ \302\267 [^ ]+ \302\267 /, "", t); by = ""
  if (t ~ /^user \302\267 /) sub(/^user \302\267 /, "", t); else if (t ~ /^agent \302\267 /) { sub(/^agent \302\267 /, "", t); by = " [agent]" }
  parse(s, "D"); h = (P_HOME != "" && P_HOME != "task" && P_HOME != "session") ? ARW P_HOME : ""; if (P_HOME != "") t = P_TXT
  h = ell(cl(h by), 60); return "- " idof(s) " " DOT " " ell(cl(t), 114 - length(idof(s)) - length(h)) h }
BEGIN {
  entinit(); CAP = ENVIRON["WDG_CAP"] + 0; RCAP = ENVIRON["WDG_RCAP"] + 0; MD = " \342\200\224 "; SD = " " DOT " "; CUTF = ENVIRON["WDG_CUTF"]; cut = 0
  key = ENVIRON["WDG_KEY"]; lb = ENVIRON["WDG_LB"]; me = ENVIRON["WDG_ME"]; b = ENVIRON["WDG_B"]; wt = ENVIRON["WDG_WT"]
  no = 0; while ((getline s < ENVIRON["WDG_O"]) > 0) { if (substr(s, 1, 1) == "+") { omore = substr(s, 2) + 0; continue }; OR[++no] = s }
  ntot = no + omore; putl("# Your work")
  if (key == "") { none(); others(1); flush(); exit }
  # the record, as the read view gives it
  ln = 0; fm = 0; sec = ""; lt = ""; nr = 0; nd = 0; ns = 0; nl = 0; sm = ""
  while ((getline s < ENVIRON["WDG_V"]) > 0) { ln++
    if (ln == 1 && s == "---") { fm = 1; continue }
    if (fm) { if (s == "---") { fm = 0; continue }; k = s; sub(/:.*$/, "", k); v = s; if (index(v, ":")) sub(/^[^:]*:[ \t]*/, "", v); else v = ""; sub(/[ \t]+$/, "", v); if (!(k in F)) F[k] = v; continue }
    if (s ~ /^## /) { sec = s; lt = letter(s); continue }
    if (lt == "R" && s ~ /^- R[0-9]+ \302\267 /) { R[++nr] = mark(cl(s)); continue }
    if (lt == "R" && s ~ /^- ~~R[0-9]+ \302\267 /) { if (match(s, /~~ \342\200\224 lifted [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/) && substr(s, RSTART + RLENGTH - 10, 10) >= ENVIRON["WDG_C7"]) X[++nl] = cl(s); continue }
    if (lt == "D" && s ~ /^- D[0-9]+ \302\267 /) { D[++nd] = headline(s); continue }
    if (lt == "D" && s ~ /^- ~~D[0-9]+/) { ns++; continue }
    if (sec == "## Sessions" && s ~ /^- [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] \302\267 /) { x = s; while ((p = index(x, " \302\267 ")) > 0) x = substr(x, p + 4); if (substr(s, 3, 10) >= smd) { smd = substr(s, 3, 10); sm = x } } }
  rel = cl(ENVIRON["WDG_REL_"]); if (length(rel) > 160) rel = "its record (task show --task " key " names it)"
  loc = (ENVIRON["WDG_LOC"] == "true")
  if (lb == "current") putl("Your current task " key MD "read " rel " before the first edit")
  else { p = (b == "") ? "no branch yet" (wt == "" ? "" : "; its record is in " tailcut(wt, 90)) : "branch " ell(cl(b), 60) (wt == "" ? ", no worktree" : ", worktree " tailcut(wt, 90))
    putl("Applies when you work on " key " (" p ")" ); putl("Then read " (loc ? rel : ENVIRON["WDG_KIND"] == "worktree" ? "its record in that worktree" : "its record") " first (task show --task " key ")") }
  # what the other copies say, as task show says it (TASK_SOURCE, TASK_COPIES)
  src = ENVIRON["WDG_S"]; dn = ENVIRON["WDG_DN"] + 0; na = split(ENVIRON["WDG_DO"], at, "\t"); tl = ""
  if (src != "") tl = "source " lab(src) (ENVIRON["WDG_SRC4"] != "" ? ", an unmerged branch outside this branch'"'"'s line" : "")
  if (dn > 0) tl = tl (tl == "" ? "" : "; ") plural(dn, "difference") " on " lab(at[1]) (na > 1 ? " and " (na - 1) " more" : "") MD "task show --task " key " --copies"
  if (tl != "") putl("(copies: " tl ")")
  ti = "Title: " ell(cl(F["title"]), 80) SD ell(cl(F["status"]), 20) ((F["owner_key"] != me) ? SD "owner " ell(cl(F["owner_key"] == "" ? "-" : F["owner_key"]), 40) : "")
  # what is owed after the rules
  owed = 0; if (nd) owed += length(dmark(nd)) + 1; if (ntot) owed += length(omark(ntot)) + 1
  st = ""; cb = ""; cn = ""; if ((getline st < ENVIRON["WDG_CP"]) > 0) { getline cb < ENVIRON["WDG_CP"]; getline cn < ENVIRON["WDG_CP"] }
  # the title, when the rules, a Next line and what is owed still fit after it
  z = 0; for (i = 1; i <= nr; i++) z += length(R[i]) + 1; if (z > RCAP) z = RCAP
  if (USED + length(ti) + 1 + 60 + z + (st != "" ? 260 : 0) + owed <= CAP) putl(ti)
  # the rules: whole lines up to the budget, else a line that says they continue
  if (nr == 0) putl("Task Ground Rules: none in force")
  else {
    putl(lb == "current" ? "Task Ground Rules (IN FORCE):" : "Task Ground Rules (they bind when you work on that task):")
    z = 0; for (i = 1; i <= nr; i++) z += length(R[i]) + 1
    if (z <= RCAP) for (i = 1; i <= nr; i++) putl(R[i])
    else { cut = 1; z = 0; for (i = 1; i <= nr; i++) { m = cmark(nr - i); if (z + length(R[i]) + 1 + length(m) + 1 > RCAP) break; putl(R[i]); z += length(R[i]) + 1 }
      if (i == 1) { m = cmark(nr - 1) " (R1 above is cut)"; sub(/R1/, idof(R[1]), m); putl(ell(R[1], RCAP - length(m) - 2)); i = 2 } else m = cmark(nr - i + 1)
      putl(m) } }
  if (st != "") { h = "Next (" ((lb == "current" && cb == b) ? "" : ell(cl(cb), 40) SD) substr(st, 1, 16) "Z" (ENVIRON["WDG_ST"] != "" ? SD "stale: the branch changed after it" : "") "): "
    left = CAP - USED - owed - length(h) - 1; w = (left < 200) ? left : 200; if (w >= 20) putl(h ell(cl(cn), w)); else { cut = 1 } }
  # lifted in the last 7 days: the reader may still have them in context
  if (nl) { h = "Lifted in the last 7 days (no longer binding):"; z = length(h) + 1; for (i = 1; i <= nl && i <= 3; i++) { X[i] = stru(X[i], 140); z += length(X[i]) + 1 }
    m = (nl > 3) ? "+" (nl - 3) " more" MD "task show --task " key " --rules" : ""; if (m != "") z += length(m) + 1
    if (USED + owed + z <= CAP) { putl(h); for (i = 1; i <= nl && i <= 3; i++) putl(X[i]); if (m != "") putl(m) }
    else { m = "+" plural(nl, "rule") " lifted in the last 7 days" MD "task show --task " key " --rules"; if (USED + owed + length(m) + 1 <= CAP) putl(m); cut = 1 } }
  oo = ntot ? length(omark(ntot)) + 1 : 0
  if (nd) { h = "Decisions in force" (ns ? " (+" ns " superseded)" : "") ":"; z = length(h) + 1; for (i = 1; i <= nd; i++) z += length(D[i]) + 1
    if (USED + oo + z <= CAP) { putl(h); for (i = 1; i <= nd; i++) putl(D[i]) }
    else { cut = 1; if (USED + oo + length(h) + 1 + length(D[1]) + 1 + length(dmark(nd)) + 1 <= CAP) { putl(h); for (i = 1; i <= nd; i++) { if (USED + oo + length(D[i]) + 1 + length(dmark(nd)) + 1 > CAP) break; putl(D[i]) }; putl(dmark(nd - i + 1)) }
      else putl(dmark(nd)) } }
  else if (ns) { h = "Decisions: none in force (+" ns " superseded)"; if (USED + oo + length(h) + 1 <= CAP) putl(h) }
  p = ""; if (sm != "") p = "Last summary: " tailcut(sm, 100); ho = ENVIRON["WDG_HO"]; if (ho != "") p = p (p == "" ? "Handoff: " : SD "handoff: ") tailcut(ho, p == "" ? 130 : 150 - length(p) - 14)
  if (p != "") { p = ell(p, 149); if (USED + oo + length(p) + 1 <= CAP) putl(p) }
  others(0); flush() }
function cmark(n) { return "continues" MD (n ? "+" plural(n, "rule") " in force: " : "") "task show --task " key " --rules" }
function dmark(n) { return "[cut: +" plural(n, "decision") " in force" MD "task show --task " key " --decisions]" }
function omark(n) { return "+" n " more open " (n == 1 ? "task" : "tasks") " of yours" MD "digest --wip" }
function others(first,   i, a, l, h, r) { if (!ntot) return
  h = (first ? "Open tasks of yours:" : "Other tasks of yours:")
  for (i = 1; i <= no; i++) { split(OR[i], a, "\t")
    l = a[1] SD ell(cl(a[2]), 12) SD plural(a[5] + 0, "rule") SD plural(a[6] + 0, "decision") SD (a[3] == "w" ? "digest --branch in " tailcut(a[4], 90) : "task show --task " a[1] (a[3] == "r" ? " (on " ell(cl(a[4]), 60) ")" : a[3] == "b" ? " (in " tailcut(a[4], 60) ")" : ""))
    r = (ntot > i) ? length(omark(ntot - i)) + 1 : 0
    if (USED + (i == 1 ? length(h) + 1 : 0) + length(l) + 1 + r > CAP) break
    if (i == 1) putl(h); putl(l) }
  if (i <= ntot && ntot - i + 1 > 0) { cut = 1; if (USED + length(omark(ntot - i + 1)) + 1 <= CAP) putl(omark(ntot - i + 1)) } }
function none(   how, s, n, f, z, i, m, co) { how = ENVIRON["WDG_HOW"]; co = ell(cl(ENVIRON["WDG_CO"]), 60)
  if (ENVIRON["WDG_GT"] != "true") { putl("No task records: not a git work tree"); return }
  if (ENVIRON["WDG_TB"] != "true") {
    if (how ~ /^many/) { putl("Several untracked records of yours are in this checkout: pass --task <key> (task list --mine)"); return }
    putl(me == "" ? "sumela.devKey is not set, so no task counts as yours (team key --detect, then team key --write <key>)" : "No open task of yours here (task new \"<title>\" creates one)"); return }
  if (how == "many1" || how == "many2") { split(ENVIRON["WDG_HN"], f, "\t"); putl("Which task? " f[1] " open records fit the branch " co ": ask the user, then pass --task <key> (task list --mine)"); return }
  if (how == "both" || how == "many1b") { s = ENVIRON["WDG_L1"] (how == "both" ? ", " ENVIRON["WDG_L2"] : ""); putl("Which task? Several of your records could be the one of " co ": " ell(cl(s), 240) MD "ask the user, then pass --task <key>"); return }
  n = split(ENVIRON["WDG_HN"], f, "\t")
  if (f[1] + 0 > 0) putl("The record of " co " is closed: " ell(cl(f[2]), 160) MD "task show --task <key> reads it")
  else putl("No task record for " co " in this checkout" (ntot ? ": task attach --task <key> brings one of yours here," : ":") " task new \"<title>\" creates one")
  # the legacy ground rules of this branch (RT-11)
  n = 0; while ((getline s < ENVIRON["WDG_LEG"]) > 0) { if (!n++) { LP = s; continue }; LG[n - 1] = s }
  if (n < 2) return
  putl("Task Ground Rules of this branch, from its newest session summary " tailcut(LP, 120) " (IN FORCE until a record holds them):")
  z = 0; for (i = 1; i < n; i++) z += length(LG[i]) + 1
  m = "continues" MD "read that summary'"'"'s Task Ground Rules"
  if (z <= RCAP) for (i = 1; i < n; i++) putl(LG[i])
  else { cut = 1; z = 0; for (i = 1; i < n; i++) { if (z + length(LG[i]) + 1 + length(m) + 1 > RCAP) break; putl(LG[i]); z += length(LG[i]) + 1 }; if (i == 1) putl(ell(LG[1], RCAP - length(m) - 2)); putl(m) }
  putl("Offer the user: task import-legacy --branch " co " puts them into a task record (it proposes first)") }
function flush(   i) { for (i = 1; i <= NO; i++) print OUT[i]; if (cut) print "cut" > CUTF }
'

# --- The integrity of merged records ------------------------------------------------------------------------------

_wdg_int_magic="sumela-wiki digest integrity${WIKI_TAB}1"

# _wdg_int_load: $RT/int.rows (the cache's rows), WDG_IT (the last commit checked), WDG_IF (the first
# day looked at, or -), WDG_IW and WDG_IS (when and over which files the findings were judged). A cache
# that is absent, of another wiki path or in any row not of its shape leaves them empty (header).
_wdg_int_load() {
  local f="$WTM_GITPATH/digest-integrity.tsv" h
  WDG_IT="" WDG_IF="" WDG_IW=0 WDG_IS=""
  : > "$RT/int.rows"
  _wtm_cache_dir && wiki_regular_file "$f" || return 0
  h="$(WDG_M="$_wdg_int_magic$WIKI_TAB$WIKI_TOP_REL$WIKI_TAB" WDG_O="$RT/int.rows" LC_ALL=C awk -F '\t' '
    function sha(s) { return s ~ /^[0-9a-f]+$/ && (length(s) == 40 || length(s) == 64) }
    NR == 1 { m = ENVIRON["WDG_M"]; if (index($0, m) != 1) { bad = 1; exit }; n = split(substr($0, length(m) + 1), h, "\t")
      if (n != 5 || !sha(h[1]) || h[2] !~ /^(-|[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9])$/ || h[3] !~ /^[0-9]+$/ || length(h[3]) > 12 || h[4] !~ /^[-a-z0-9=:, ]+$/ || h[5] !~ /^[0-9]+$/) { bad = 1; exit }
      next }
    $1 == "T" && NF == 2 && sha($2) { r[NR] = $0; next }
    $1 == "I" && NF == 10 && sha($2) && $3 ~ /^[0-9a-f]+$/ && index($2, $3) == 1 && $4 ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[a-z0-9][a-z0-9-]*$/ && length($4) <= 60 && $5 ~ /^(lost|strike|by|home|dup|twice)$/ && $6 ~ /^[RDQN]$/ && $7 ~ /^[RDQN][0-9]+( [RDQN][0-9]+)*$/ && $10 ~ /^[01]$/ { r[NR] = $0; next }
    { bad = 1; exit }
    END { if (bad || NR == 0 || NR - 1 != h[5] + 0) exit; for (i = 2; i <= NR; i++) print r[i] > ENVIRON["WDG_O"]; print h[1] " " h[2] " " h[3]; print h[4] }' < "$f")" || return 0
  [ -n "$h" ] || return 0
  WDG_IS="${h#*"$WIKI_NL"}"; h="${h%%"$WIKI_NL"*}"
  WDG_IT="${h%% *}"; h="${h#* }"; WDG_IF="${h%% *}"; WDG_IW="${h#* }"
}

# _wdg_int_files: sets WDG_SIG, the size and mtime of each record the rows name and of its archives
_wdg_int_files() {
  local k f fmt out=""
  WDG_SIG=-
  set --
  while IFS= read -r k; do
    set -- "$@" "$WIKI_DIR/_tasks/$k.md"
    for f in "$WIKI_DIR/archive/tasks/$k"-*.md; do [ -f "$f" ] && set -- "$@" "$f"; done
  done <<EOF
$(LC_ALL=C awk -F '\t' '$1 == "I" && !s[$4]++ { print $4 }' < "$RT/int.rows" | LC_ALL=C sort)
EOF
  [ $# -gt 0 ] && [ "$1" != "$WIKI_DIR/_tasks/.md" ] || return 0
  _wtm_stat_guess
  for k in "$WTM_STATFL" gnu bsd; do
    case "$k" in gnu) out="$(stat -c '%s:%Y %n' -- "$@" 2> /dev/null)" ;; bsd) out="$(stat -f '%z:%m %N' -- "$@" 2> /dev/null)" ;; esac
    [ -n "$out" ] && break
  done
  WDG_SIG="$(printf '%s\n' "$out" | LC_ALL=C sort | LC_ALL=C awk '{ p = index($0, " "); n = substr($0, p + 1); sub(/^.*\//, "", n); sub(/\.md$/, "", n); if (n ~ /^[a-z0-9-]+$/) s = s (s == "" ? "" : ",") n "=" substr($0, 1, p - 1) } END { print (s == "") ? "-" : s }')"
}

_wdg_int_start() {  # the merges since the last commit checked, asked with the other inputs
  local since
  WDG_INT=false
  [ -n "$WIKI_TOP_REL" ] && [ -n "$WDG_HEAD" ] || return 0
  WDG_INT=true
  _wtm_paths
  _wdg_int_load
  [ "$WDG_IT" != "$WDG_HEAD" ] || return 0
  if [ -n "$WDG_IT" ]; then
    _wdg_start wdg-merges "$WIKI_TOP" log --merges --full-history --format=%H "$WDG_IT..HEAD" -- "$WIKI_TOP_REL/_tasks/"
  else
    WDG_IF="$(_wt_days_ago "$WDG_INT_DAYS")"
    _wdg_start wdg-merges "$WIKI_TOP" log --merges --full-history --format=%H "--since=${WDG_IF}T00:00:00Z" HEAD -- "$WIKI_TOP_REL/_tasks/"
  fi
}

_wdg_int_failed() {  # the check could not run: said on the Health line, git's own message on stderr
  WDG_RECORDS="records: the check failed (task verify-merge HEAD)"
  LC_ALL=C grep -v '^sumela-wiki: digest failed to run' "$RT/int.err" >&2 || :
}

# _wdg_integrity: $RT/int.lines, the losses not repaired here, as task verify-merge --unrepaired
# prints them, and WDG_RECORDS, the Health line's words (header: INTEGRITY); it runs beside the
# other sections (_wdg_beside), so its files are its own: int.* and int/
_wdg_integrity() {
  local moved=false changed=false k n
  : > "$RT/int.lines"
  WDG_RECORDS="records not checked"
  [ "$WDG_INT" = true ] || return 0
  if [ "$WDG_IT" = "$WDG_HEAD" ] && [ ! -s "$RT/int.rows" ]; then WDG_RECORDS="records ok"; _wdg_int_since; return 0; fi
  : > "$RT/int.new"
  if [ "$WDG_IT" != "$WDG_HEAD" ]; then
    moved=true changed=true
    if ! _wdg_hit wdg-merges > "$RT/int.new" 2> "$RT/int.err"; then
      # the last commit checked is gone (rewritten and pruned): as the first run
      WDG_IF="$(_wt_days_ago "$WDG_INT_DAYS")"; : > "$RT/int.rows"
      wiki_git log --merges --full-history --format=%H "--since=${WDG_IF}T00:00:00Z" HEAD -- "$WIKI_TOP_REL/_tasks/" > "$RT/int.new" ||
        { : > "$RT/int.err"; _wdg_int_failed; return 0; }
    fi
  fi
  if [ "$moved" = true ] && [ -s "$RT/int.rows" ]; then
    # a row whose merge HEAD's history does not hold goes
    { LC_ALL=C cut -f2 "$RT/int.rows" | LC_ALL=C sort -u; echo ^HEAD; } > "$RT/int.revs"
    if wiki_git rev-list --stdin < "$RT/int.revs" > "$RT/int.gone"; then
      LC_ALL=C awk -F '\t' 'FILENAME == ARGV[1] { g[$0] = 1; next } !($2 in g)' "$RT/int.gone" "$RT/int.rows" > "$RT/int.r2" && mv -f -- "$RT/int.r2" "$RT/int.rows" ||
        internal_error "reading the remembered merges failed"
    else : > "$RT/int.rows"; fi
  fi
  # the merges to check now, the newest first; the others wait
  { cat "$RT/int.new"; LC_ALL=C sed -n "s/^T$WIKI_TAB//p" "$RT/int.rows"; } | LC_ALL=C awk '!s[$0]++' > "$RT/int.todo"
  if [ -s "$RT/int.todo" ]; then
    changed=true
    sed "${WDG_INT_MAX}q" "$RT/int.todo" > "$RT/int.now"
    ( mkdir -p "$RT/int" && RT0="$RT" && RT="$RT/int" || exit 1
      . "$WIKI_TOOL_DIR/lib/wiki-task-merge.sh" || exit 1
      set --
      while IFS= read -r k; do set -- "$@" "$k"; done < "$RT0/int.now"
      _wtm_scan_run nowalk "$@"
      # "item" rows with the merge's whole hash; one that cannot be kept (a tab in its text) keeps its merge waiting
      LC_ALL=C awk -F '\t' -v OFS='\t' 'FILENAME == ARGV[1] { split($0, h, " "); full[h[2]] = h[1]; next }
        $1 != "item" { next }
        NF == 9 && ($2 in full) { print "I", full[$2], $2, $3, $4, $5, $6, $7, $8, $9; next }
        ($2 in full) && !t[$2]++ { print "T", full[$2] }' "$RT/v.log" "$RT/v.find" > "$RT0/int.found" ) 2> "$RT/int.err" ||
      { _wdg_int_failed; return 0; }
    { LC_ALL=C grep "^I" "$RT/int.rows"; cat "$RT/int.found"; LC_ALL=C sed "1,${WDG_INT_MAX}d" "$RT/int.todo" | LC_ALL=C sed "s/^/T$WIKI_TAB/"; } |
      LC_ALL=C awk '!s[$0]++' > "$RT/int.r2"
    mv -f -- "$RT/int.r2" "$RT/int.rows" || internal_error "reading the merges' findings failed"
  fi
  if LC_ALL=C grep -q "^I" "$RT/int.rows"; then
    _wdg_int_files
    if [ "$changed" = true ] || [ "$WDG_SIG" != "$WDG_IS" ] || ! printf '%s\n' "$WDG_SIG" | WDG_W="$WDG_IW" LC_ALL=C awk '{ n = split($0, a, ","); for (i = 1; i <= n; i++) { t = a[i]; sub(/^.*:/, "", t); if (t + 0 >= ENVIRON["WDG_W"] - 1) exit 1 } }'; then
      changed=true
      ( mkdir -p "$RT/int" && RT0="$RT" && RT="$RT/int" || exit 1
        . "$WIKI_TOOL_DIR/lib/wiki-task-merge.sh" || exit 1
        LC_ALL=C awk -F '\t' -v OFS='\t' '$1 == "I" { print "item", $3, $4, $5, $6, $7, $8, $9 }' < "$RT0/int.rows" > "$RT/j.in"
        _wtm_judge "$RT/j.in" "$RT/j.out"
        LC_ALL=C awk -F '\t' -v OFS='\t' 'FILENAME == ARGV[1] { r[++n] = $NF; next } $1 == "I" { $10 = r[++k] } { print }' "$RT/j.out" "$RT0/int.rows" > "$RT0/int.r2" ) 2> "$RT/int.err" &&
        mv -f -- "$RT/int.r2" "$RT/int.rows" || { _wdg_int_failed; return 0; }
    fi
    ( . "$WIKI_TOOL_DIR/lib/wiki-task-merge.sh" || exit 1
      LC_ALL=C awk -F '\t' -v OFS='\t' '$1 == "I" { print "item", $3, $4, $5, $6, $7, $8, $9, $10 }' < "$RT/int.rows" > "$RT/int.f" && _wtm_findings "$RT/int.f" unrepaired ) > "$RT/int.lines" 2> "$RT/int.err" ||
      { : > "$RT/int.lines"; _wdg_int_failed; return 0; }
  else WDG_SIG=-; fi
  if [ "$changed" = true ] && _wtm_cache_dir; then
    { printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$_wdg_int_magic" "$WIKI_TOP_REL" "$WDG_HEAD" "${WDG_IF:--}" "$WTM_EPOCH" "$WDG_SIG" "$(LC_ALL=C awk 'END { print NR }' < "$RT/int.rows")"; cat "$RT/int.rows"; } |
      write_lf "$WTM_GITPATH/digest-integrity.tsv" 2> /dev/null || :
  fi
  n="$(LC_ALL=C awk 'END { print NR }' < "$RT/int.lines")"
  k="$(LC_ALL=C grep -c "^T" "$RT/int.rows")"
  if [ "$n" -gt 0 ]; then WDG_RECORDS="records: $n not repaired"; else WDG_RECORDS="records ok"; fi
  if [ "$k" -gt 0 ]; then WDG_RECORDS="$WDG_RECORDS, $k older merges to check"; else _wdg_int_since; fi
  return 0
}
_wdg_int_since() {  # a record here older than the first run's window: older merges were not checked
  local f first=""
  for f in "$WIKI_DIR/_tasks/"[0123456789]*.md; do [ -f "$f" ] && { first="${f##*/}"; first="${first%"${first#??????????}"}"; }; break; done
  if [ "${WDG_IF:--}" != - ] && [ -n "$first" ] && [ "$first" \< "$WDG_IF" ]; then WDG_RECORDS="$WDG_RECORDS (merges since $WDG_IF)"; fi
  return 0
}

# --- Section 9: health -------------------------------------------------------------------------------------------

_wdg_health() {
  local last=- lint="lint not run" f l pages=0 specs=0 plans=0 sums=0 a b n art="$WIKI_ROOT/docs/second-brain/artifacts"
  while IFS="$WIKI_TAB" read -r n a; do [ "$n" = lint ] && last="$a"; done < "$RT/pages.tsv"
  [ "$last" != - ] || last=never
  if [ "$WDG_GIT" = true ] && _wtm_cache_dir && wiki_regular_file "$WTM_GITPATH/lint-summary"; then
    l="$(LC_ALL=C awk -F '\t' 'NR == 1 { sub(/\r$/, "") } NR == 1 && NF == 6 && $1 == "sumela-wiki lint summary" && $2 == "1" && $3 ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z$/ && $4 ~ /^[0-9]+$/ && length($4) <= 6 && $5 ~ /^[0-9]+$/ && length($5) <= 6 && ($6 == "-" || ($6 ~ /^[A-Z0-9,]+$/ && length($6) <= 60)) { ok = 1; r = "lint " $4 + 0 " warn, " $5 + 0 " info" } END { if (ok && NR == 1) print r }' < "$WTM_GITPATH/lint-summary")" || l=""
    [ -z "$l" ] || lint="$l"
  fi
  for f in "$WIKI_DIR"/*.md "$WIKI_DIR"/*/*.md; do
    [ -f "$f" ] || continue
    case "${f#"$WIKI_DIR"/}" in _*|archive/*|session-summaries/*) continue ;; esac
    pages=$((pages + 1))
  done
  for f in "$art/specs/"*.md; do [ -f "$f" ] && specs=$((specs + 1)); done
  for f in "$art/plans/"*.md; do [ -f "$f" ] && plans=$((plans + 1)); done
  for f in "$WIKI_SUMMARIES_DIR/"*.md; do [ -f "$f" ] && sums=$((sums + 1)); done
  l="Health: $WDG_RECORDS; last lint $last; $lint"
  a="$l; pages $pages, specs $specs, plans $plans, summaries $sums"
  [ ${#a} -le 119 ] || a="$l"
  printf '%.119s\n' "$a" > "$RT/s.health"
}

# --- Section 2: notices ---------------------------------------------------------------------------------------------

_wdg_band() {  # <count>: its size band (header: NOTICES)
  local b=0 t
  for t in 1 5 10 25 50 100; do [ "$1" -ge "$t" ] && b="$t"; done
  printf '%s' "$b"
}
_wdg_note() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" >> "$RT/notes"; }   # <code> <band | ! (every run)> <text>

_wdg_steps() {  # the pending developer steps of the installed release (scripts/sumela-migrate.sh: select_steps)
  local ver="" log=/dev/null
  if wiki_regular_file "$WIKI_ROOT/.sumela/VERSION"; then IFS= read -r ver < "$WIKI_ROOT/.sumela/VERSION" || :; fi
  ver="${ver%$'\r'}"; ver="${ver#$'\357\273\277'}"
  case "$ver" in [0-9]*.[0-9]*.[0-9]*) ;; *) return 0 ;; esac
  case "$ver" in *[!0-9.]*) return 0 ;; esac
  set --
  for f in "$WIKI_ROOT/scripts/sumela-migrations/"[0-9]*.md; do wiki_regular_file "$f" && set -- "$@" "$f"; done
  [ $# -gt 0 ] || return 0
  [ "$WIKI_STATE_DIR" = - ] || ! wiki_regular_file "$WIKI_STATE_DIR/migrations.log" || log="$WIKI_STATE_DIR/migrations.log"
  n="$(WDG_VER="$ver" LC_ALL=C awk '
    function vk(v,   a) { split(v, a, "."); return sprintf("%05d%05d%05d", a[1], a[2], a[3]) }
    function close_() { if (id != "" && scope == "developer" && vk(v) <= top && !(until != "" && vk(until) <= top)) { s = st[id]; if (s == "" || s == "rolled-back") n++ } }
    BEGIN { top = vk(ENVIRON["WDG_VER"]) }
    { sub(/\r$/, "") }
    FILENAME == ARGV[1] { if (split($0, f, "\t") >= 2) st[f[1]] = f[2]; next }
    FNR == 1 { v = FILENAME; sub(/^.*\//, "", v); sub(/\.md$/, "", v); inb = 0 }
    $0 == "```sumela-step" { inb = 1; id = ""; scope = ""; until = ""; next }
    inb && /^```/ { close_(); inb = 0; next }
    inb && /^id: / { id = substr($0, 5) } inb && /^scope: / { scope = substr($0, 8) } inb && /^until: / { until = substr($0, 8) }
    END { print n + 0 }' "$log" "$@")" || return 0
  if [ "${n:-0}" -gt 0 ]; then _wdg_note steps "$ver:$(_wdg_band "$n")" "SumelaOS $ver: $n setup step$([ "$n" = 1 ] || printf s) for you $MDASH_ I can walk you through them (scripts/sumela-migrate.sh plan)"; else _wdg_note steps 0 ""; fi
}

_wdg_notices() {
  local n f k stem slug l c t legacy=false
  : > "$RT/notes"; : > "$RT/shown"
  if [ "$WDG_GIT" = true ]; then _wtm_state_dir; else WIKI_STATE_DIR=-; fi
  while IFS= read -r l; do _wdg_note loss ! "$l"; done < "$RT/int.lines"
  while IFS="$WIKI_TAB" read -r c t; do
    case "$c" in
      task-dup) [ -n "$WDG_MAIN" ] && _wdg_note dup ! "record $WDG_MAIN holds an ID twice $MDASH_ task merge --repair $WDG_MAIN" ;;
    esac
  done < "$RT/wn"
  if [ -n "${WDG_W01:-}" ]; then
    k=3000; while [ "$WDG_W01" -gt $((k * 2)) ]; do k=$((k * 2)); done
    _wdg_note w01 "$k" "active-project-context.md is $WDG_W01 B, over its 3,000 B budget (W01): revise it in place"
  else _wdg_note w01 0 ""; fi
  f=""; _wdg_steps
  # IDs a merge renumbered in the last 14 days, in the records read above
  if [ -n "$WDG_MAIN" ]; then
    WDG_C="$WTM_C14" WDG_K="$WDG_MAIN" LC_ALL=C awk '/^## / { on = ($0 == "## Close-out"); next }
      on && /^- [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z \302\267 renumbered \302\267 [RDQN][0-9]+\342\206\222[RDQN][0-9]+$/ && substr($0, 3, 20) >= ENVIRON["WDG_C"] { x = $0; sub(/^.* renumbered \302\267 /, "", x); n++; if (n <= 8) o = o (o == "" ? "" : ", ") x }
      END { if (n) print "renumbered\t!\trecord " ENVIRON["WDG_K"] ": a merge renumbered " o (n > 8 ? " and " (n - 8) " more" : "") " (update references)" }' < "$RT/view.md" >> "$RT/notes"
  fi
  if [ "$WDG_GIT" = true ] && [ -n "$WTM_ME" ]; then
    _wtm_pending_read
    if [ "$WTM_P_KEY" = "$WTM_ME" ] && [ -n "$WTM_P_L1" ] && _wtm_stamp_ok "$WTM_P_UPD"; then
      _wdg_note focus "$WTM_P_UPD" "a focus line waits: team focus --flush on a task branch writes it"
    else _wdg_note focus 0 ""; fi
  fi
  set --
  for f in "$WIKI_DIR/_improvement-queue/"IMP-*.md; do [ -f "$f" ] && set -- "$@" "$f"; done
  n=0
  if [ $# -gt 0 ]; then n="$(LC_ALL=C grep -l "^status: pending" -- "$@" | LC_ALL=C awk 'END { print NR }')"; fi
  _wdg_note evolve "$(_wdg_band "$n")" "$n self-improvement signal$([ "$n" = 1 ] || printf s) pending $MDASH_ review with /evolve"
  # raw sources without a summary page of their name (as it is, or as a slug)
  n=0; : > "$RT/raw"
  for f in "$WIKI_ROOT/docs/second-brain/raw_sources/"*; do
    [ -f "$f" ] || continue
    stem="${f##*/}"; [ "$stem" != README.md ] || continue
    stem="${stem%.*}"
    [ -f "$WIKI_DIR/summaries/$stem.md" ] || printf '%s\n' "$stem" >> "$RT/raw"
  done
  if [ -s "$RT/raw" ]; then
    while IFS= read -r slug; do [ -n "$slug" ] && [ -f "$WIKI_DIR/summaries/$slug.md" ] || n=$((n + 1)); done <<EOF
$(LC_ALL=C awk '{ l = tolower($0); gsub(/[\001-\057\072-\140\173-\177]+/, "-", l); sub(/^-+/, "", l); sub(/-+$/, "", l); print l "" }' < "$RT/raw")
EOF
  fi
  _wdg_note raw "$(_wdg_band "$n")" "$n raw source$([ "$n" = 1 ] || printf s) without a summary page $MDASH_ offer to ingest (never automatic)"
  if [ "$WDG_GIT" = true ]; then
    if [ -n "$WIKI_BASES_SKIPPED" ]; then _wdg_note bases "$WIKI_BASES_SKIPPED" "sumela.baseRefs names what is no branch here $MDASH_ bases --show"; else _wdg_note bases 0 ""; fi
    if [ "$BASE_SOURCE" = fallback ]; then _wdg_note offer-bases 1 "sumela.baseRefs is not set; $(_wtm_say 40 "$(_wiki_bases_short "$HEAD_BASE")") is assumed $MDASH_ offer bases --detect"; fi
    [ -n "$WTM_ME" ] || _wdg_note offer-key 1 "sumela.devKey is $([ -z "$WTM_ME_RAW" ] && printf 'not set' || printf 'no valid key'), so no task counts as yours $MDASH_ offer team key --detect"
    [ ! -s "$RT/legacy.txt" ] || _wdg_note offer-legacy "$(_wtm_say 80 "$WT_BRANCH")" "this branch has legacy ground rules and no record $MDASH_ offer task import-legacy"
  fi
  l=/dev/null
  [ "$WIKI_STATE_DIR" = - ] || ! wiki_regular_file "$WIKI_STATE_DIR/digest-notices" || l="$WIKI_STATE_DIR/digest-notices"
  WDG_ST="$l" WDG_SH="$RT/shown" WDG_NOW="$WT_NOW" WDG_CUTF="$RT/s.notices.cut" _wdg_awk '
    BEGIN { FS = "\t"; MD = " \342\200\224 "; CAP = 380
      while ((getline s < ENVIRON["WDG_ST"]) > 0) { if (split(s, a, "\t") != 3) continue; seen[a[1] SUBSEP a[2]] = 1; OS[++no] = s; OC[no] = a[1] } }
    { if ($2 == "0") { zero[$1] = 1; next }
      if ($2 != "!" && (($1 SUBSEP $2) in seen)) next
      if ($1 == "loss") { LO[++nl] = "- " ell(cl($3), 200); LM[nl] = $3; sub(/^.* /, "", LM[nl]); if (LM[nl] !~ /^[0-9a-f]+$/) LM[nl] = ""; next }
      C[++n] = $1; B[n] = $2; X[n] = "- " ell(cl($3), 170) }
    function put(s) { OUT[++nout] = s; used += length(s) + 1 }
    END {
      used = 10; fix = "  repair: task merge --repair <key>"
      if (nl) { more = "+%d more losses" MD "task verify-merge --unrepaired"; lines = 0
        z = length(fix) + 1; for (i = 1; i <= nl; i++) z += length(LO[i]) + 1
        if (z <= CAP - used - 24 && nl <= 6) { for (i = 1; i <= nl; i++) put(LO[i]) }
        else { for (i = 1; i <= nl && i <= 5; i++) { if (used + length(LO[i]) + 1 + length(fix) + 1 + length(more) + 40 + 24 > CAP) break; put(LO[i]) }
          more = sprintf(more, nl - i + 1); for (; i <= nl; i++) if (!(LM[i] in ms) && nm < 3) { ms[LM[i]] = 1; nm++; more = more " " LM[i] }
          put(more); cut = 1 }
        lines = nout; put(fix) }
      for (i = 1; i <= n; i++) { r = (i < n) ? 24 : 0
        if (lines >= 6 || used + length(X[i]) + 1 + r > CAP) break
        put(X[i]); lines++; if (B[i] != "!") { print C[i] "\t" B[i] "\t" ENVIRON["WDG_NOW"] > ENVIRON["WDG_SH"] } }
      if (i <= n) { put("+" (n - i + 1) " more" MD "status"); cut = 1 }
      if (nout) { print "# Notices"; for (i = 1; i <= nout; i++) print OUT[i] }
      if (cut) print "cut" > ENVIRON["WDG_CUTF"]
      # the state: what was shown before, but the codes whose count is back to none
      drop = 0; for (i = 1; i <= no; i++) if (OC[i] in zero) drop = 1
      if (drop) print "drop" > (ENVIRON["WDG_SH"] ".drop")
      for (i = 1; i <= no; i++) if (!(OC[i] in zero)) print OS[i] > (ENVIRON["WDG_SH"] ".old") }' < "$RT/notes" > "$RT/s.notices" || internal_error "rendering the notices failed"
  [ -s "$RT/s.notices" ] || rm -f -- "$RT/s.notices"
}
_wdg_remember() {  # after the page is out: the notices it showed
  [ "$WIKI_STATE_DIR" != - ] && [ -n "$WIKI_STATE_DIR" ] || return 0
  [ -s "$RT/shown" ] || [ -f "$RT/shown.drop" ] || return 0
  ( umask 077; { [ ! -f "$RT/shown.old" ] || cat "$RT/shown.old"; cat "$RT/shown"; } | write_lf "$WIKI_STATE_DIR/digest-notices" ) || :
}

# --- Assembly ------------------------------------------------------------------------------------------------------------

# _wdg_assemble <cap> <section>...: the sections, each within its cap, then the last line, all within <cap>
# bytes; printed at once. A renderer whose section breaks its cap fails the run (header: TRUST).
_wdg_assemble() {
  local total="$1" name parts="" why
  shift
  for name in "$@"; do
    [ -s "$RT/s.$name" ] || continue
    if [ -f "$RT/s.$name.cut" ]; then parts="$parts $name:1"; else parts="$parts $name:0"; fi
  done
  # the last line is ASCII; three rounds settle its own digits in the count
  why="$(WDG_P="$parts" WDG_CAPS="$WDG_SECTIONS" WDG_RT="$RT" LC_ALL=C awk -v total="$total" 'BEGIN {
      rt = ENVIRON["WDG_RT"]; n = split(ENVIRON["WDG_CAPS"], c, " "); for (i = 1; i <= n; i++) { split(c[i], x, ":"); cap[x[1]] = x[2] + 0 }
      np = split(ENVIRON["WDG_P"], p, " "); bytes = 0; cut = 0; out = rt "/digest.body"; printf "" > out
      for (i = 1; i <= np; i++) { split(p[i], x, ":"); f = rt "/s." x[1]; z = 0; cut += x[2]
        while ((getline s < f) > 0) { z += length(s) + 1; print s > out }
        close(f); lim = (x[1] in cap) ? cap[x[1]] : total
        if (z > lim) { print "the renderer of \047" x[1] "\047 broke its bound (" z " B, cap " lim " B)"; exit 3 }
        bytes += z }
      n = bytes; for (i = 1; i <= 3; i++) { line = "-- end of wiki digest (" n " B; cut: " cut " sections) --"; n = bytes + length(line) + 1 }
      if (n > total) { print "the digest is " n " B, over its " total " B"; exit 3 }
      print line > out }')" || internal_error "${why:-assembling the digest failed}"
  cat "$RT/digest.body"
}

_wdg_copy() {  # .sumela/.wiki/digest.md; a copy that cannot be written is said on stderr and is no failure
  ! cmp -s "$RT/digest.body" "$WIKI_STATE/digest.md" 2> /dev/null || return 0
  wiki_state_mkdir && write_lf "$WIKI_STATE/digest.md" < "$RT/digest.body" || :
}

# _wdg_beside <name> <function>...: runs the functions in order in the background, while the team view
# (most of the run) goes on; _wdg_beside_done <name> waits and takes a failure over (its message is out)
_wdg_beside() {
  local name="$1" f
  shift
  ( ( for f in "$@"; do "$f"; done ); echo $? > "$RT/job.$name" ) &
}
_wdg_beside_done() {
  local rc=1
  _wdg_join
  { IFS= read -r rc < "$RT/job.$1"; } 2> /dev/null || rc=1
  [ "$rc" = 0 ] || { WIKI_EXITING=true; exit 1; }
}
_wdg_int_job() { _wdg_integrity; printf '%s\n' "$WDG_RECORDS" > "$RT/int.words"; }

# --- The variants ----------------------------------------------------------------------------------------------------------

_wdg_wip() {
  local cap="$1"
  { [ "$WDG_HAVE_WIKI" = true ] && _wdg_counts "$RT/own.sorted" 40 || :; } > "$RT/wip.n"
  WDG_O="$RT/wip.n" WDG_CAP="$cap" WDG_ME="$WTM_ME_RAW" WDG_HM="$WDG_HOME" WDG_CUTF="$RT/s.wipall.cut" _wdg_awk '
    function home(p,   h) { h = ENVIRON["WDG_HM"]; return (h != "" && index(p, h "/") == 1) ? "~" substr(p, length(h) + 1) : p }
    function plural(n, w) { return n " " w (n == 1 ? "" : "s") }
    BEGIN { SD = " \302\267 "; MD = " \342\200\224 "; CAP = ENVIRON["WDG_CAP"] + 0; print "# Your open tasks (newest first)"; used = 34
      while ((getline s < ENVIRON["WDG_O"]) > 0) { if (substr(s, 1, 1) == "+") { more = substr(s, 2) + 0; continue }; R[++n] = s }
      if (n == 0) print (ENVIRON["WDG_ME"] == "") ? "sumela.devKey is not set, so no task counts as yours (team key --detect)" : "none (task new \"<title>\" creates one)"
      for (i = 1; i <= n; i++) { split(R[i], a, "\t")
        l = a[1] SD ell(cl(a[2]), 12) SD ell(cl(a[11]), 80) "\n  " plural(a[5] + 0, "rule") SD plural(a[6] + 0, "decision") (a[7] > 0 ? " (+" a[7] " superseded)" : "") SD (a[3] == "h" ? "in this checkout" : (a[3] == "w" || a[3] == "b") ? (a[3] == "w" ? "digest --branch in " : "in ") ell(cl(home(a[4])), 200) : "on " ell(cl(a[4]), 80) ", no worktree")
        if (a[8] != "-" && a[8] != "") l = l "\n  next (" ell(cl(a[9]), 40) SD substr(a[8], 1, 16) "Z): " ell(cl(a[10]), 120)
        r = n - i + more; m = r ? length("+" r " more" MD "task list --mine") + 1 : 0
        if (used + length(l) + 1 + m > CAP) break
        print l; used += length(l) + 1 }
      r = n - i + 1 + more; if (r > 0) { print "+" r " more" MD "task list --mine"; print "cut" > ENVIRON["WDG_CUTF"] } }' > "$RT/s.wipall" || internal_error "rendering your open tasks failed"
}

_wdg_fallback() {
  local t="$WIKI_TOOL_DIR/sumela-wiki.sh" d=docs/second-brain/wiki
  if wiki_work_tree; then t="$(_wt_tool_path)"; fi
  cat > "$RT/s.fallback" <<EOF
# Fallback for a digest without its end line (contract STEP 2); tell the user once
tool: $(_wtm_say 1000 "$t")
1. The other shell's twin of the same command:
  bash .sumela/skills/using-second-brain/scripts/sumela-wiki.sh digest
  powershell -NoProfile -File .sumela/skills/using-second-brain/scripts/sumela-wiki.ps1 digest
2. No tool at all:
  Bash: head -c 8000 $d/active-project-context.md; grep "^## \[" $d/_LOG.md | tail -5; grep -l "^status: pending" $d/_improvement-queue/IMP-*.md 2>/dev/null | wc -l; grep -l "^### \$(git branch --show-current)\$" $d/_tasks/*.md 2>/dev/null
  PowerShell: \$b=[IO.File]::ReadAllBytes('$d/active-project-context.md'); [Text.Encoding]::UTF8.GetString(\$b,0,[Math]::Min(8000,\$b.Length)); Select-String -Path $d/_LOG.md -Pattern '^## \[' | Select-Object -Last 5; @(Get-ChildItem $d/_improvement-queue/IMP-*.md -EA SilentlyContinue | Select-String -Pattern '^status: pending').Count; Select-String -Path $d/_tasks/*.md -Pattern ('^### ' + (git branch --show-current) + '\$') -List -EA SilentlyContinue | ForEach-Object Path
  A task record path printed: read that record whole before the first edit.
3. No shell tool: read the first 60 lines of $d/active-project-context.md, and the task record a handoff names.
EOF
  [ -s "$RT/s.fallback" ] || internal_error "rendering the fallback failed"
}

# --- Entry point --------------------------------------------------------------------------------------------------------------

wiki_digest_main() {
  local mode=full a cap
  WDG_IFREC=false WDG_W01="" MDASH_="$(printf '\342\200\224')"
  for a in "$@"; do
    case "$a" in
      --branch|--wip|--team|--fallback|--integrity) [ "$mode" = full ] || usage_error "$_wdg_usage"; mode="${a#--}" ;;
      --if-record) [ "$WDG_IFREC" = false ] || usage_error "$_wdg_usage"; WDG_IFREC=true ;;
      *) usage_error "digest: unknown argument '$(wiki_safe "$a")' ($_wdg_usage)" ;;
    esac
  done
  [ "$WDG_IFREC" = false ] || [ "$mode" = branch ] || usage_error "$_wdg_usage"
  wiki_rt
  if [ "$mode" = fallback ]; then _wdg_fallback; _wdg_assemble 4000 fallback; return 0; fi
  _wdg_wrap
  wiki_budgets_load
  wiki_budget WDG_RULES wiki-record rules-in-force
  : > "$RT/own.sorted"; : > "$RT/view.md"; : > "$RT/cp.txt"; : > "$RT/legacy.txt"; : > "$RT/int.lines"
  _wdg_inputs
  if [ "$mode" = integrity ]; then
    [ "$WDG_GIT" = true ] || return 0
    _wdg_int_start; _wdg_join; _wdg_integrity
    return 0
  fi
  if [ "$mode" = branch ] && [ "$WDG_IFREC" = true ] && [ "$WDG_TASKBR" = false ]; then _wdg_join; return 0; fi
  if [ "$WDG_GIT" = true ]; then
    _wdg_refs
    [ "$mode" = wip ] || [ "$mode" = team ] || _wdg_branch_start
    if [ "$mode" = full ]; then _wdg_pages_start; _wdg_landed_start; _wdg_int_start; fi
    _wdg_join
  else _wtm_clock; WTM_ME_RAW=""; fi
  _wdg_tool
  if [ "$mode" = team ]; then
    wiki_budget cap wiki-output digest-team
    if [ "$WDG_HAVE_WIKI" = true ]; then wiki_team_text full > "$RT/team.full" || internal_error "the team view failed"
    else echo "no team view: it needs a git work tree that holds the wiki, and a base (bases --show)" > "$RT/team.full"; fi
    cap_section "$RT/team.full" $((cap - 80)) "team show" > "$RT/s.teamall" || internal_error "rendering the team view failed"
    cmp -s "$RT/team.full" "$RT/s.teamall" || : > "$RT/s.teamall.cut"
    _wdg_assemble "$cap" teamall
    return 0
  fi
  # beside the rest: what needs neither the team view nor the record
  if [ "$mode" = full ]; then
    _wdg_pages
    _wdg_beside pages _wdg_current _wdg_catalog _wdg_landed_log
    _wdg_beside int _wdg_int_job
  fi
  # --if-record: done, without the team view, when no record fits the branch (the checkout hook's
  # most common case)
  if [ "$WDG_IFREC" = true ] && ! _wdg_pick && [ "$WT_HOW" = none ]; then _wdg_join; return 0; fi
  # the team view first: it lists the reader's own tasks, which "Your work" needs. On a task branch
  # --branch shows the current task alone and does without it.
  if [ "$WDG_HAVE_WIKI" = true ] && { [ "$mode" != branch ] || [ "$WDG_TASKBR" = false ] || ! _wdg_pick; }; then
    WTM_OWN_OUT="$RT/own.tsv"; : > "$WTM_OWN_OUT"
    wiki_team_text section > "$RT/s.team" || internal_error "the team view failed"
    if LC_ALL=C grep -q ' more .* team show$' "$RT/s.team"; then : > "$RT/s.team.cut"; fi
    _wt_worktrees
    _wdg_own
  fi
  case "$mode" in
    wip)
      wiki_budget cap wiki-output digest-wip
      _wdg_wip $((cap - 80)); _wdg_assemble "$cap" wipall ;;
    branch)
      wiki_budget cap wiki-output digest-branch
      _wdg_work branch $((cap - 80))
      [ -s "$RT/s.wip" ] || return 0
      _wdg_assemble "$cap" wip ;;
    full)
      _wdg_header
      _wdg_work full 2900
      _wdg_beside_done pages; _wdg_beside_done int
      IFS= read -r WDG_RECORDS < "$RT/int.words" || :
      while IFS="$WIKI_TAB" read -r a cap; do [ "$a" != w01 ] || WDG_W01="$cap"; done < "$RT/current.meta"
      wiki_budget cap wiki-output digest
      _wdg_health; _wdg_notices
      _wdg_assemble "$cap" header notices wip current catalog team landed log health
      _wdg_copy; _wdg_remember ;;
  esac
  return 0
}
