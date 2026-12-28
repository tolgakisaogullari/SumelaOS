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
#                         record, a base checkout and a detached HEAD included (R1-22b's hook);
#                         that costs no team view.
#   digest --wip          every open task of the reader, newest first (digest-wip, 4,000 B)
#   digest --team         the team view as `team show` prints it (digest-team, 4,000 B)
#   digest --fallback     the three STEP 2 rungs with their commands, and the tool's whole path
#   digest --integrity    internal (the PowerShell twin): brings the integrity cache up to date, and
#                         writes the Health line's words, the losses and "--", a line each, to the file
#                         $SUMELA_DIGEST_INT_OUT names
#   digest --legacy       internal (the PowerShell twin): writes this branch's old ground rules that the record
#                         shown lacks (YOUR WORK: "summary" or "plan", the path, the lines) and "--" to that file
#
# TRUST. The agent trusts the page only when its last line is there. Everything is rendered into
# files first and printed at once, last line included, so a run that fails prints nothing on
# stdout, one line on stderr ("sumela-wiki: digest failed to run (...)") and exits 1: the agent
# falls back (STEP 2's rungs 2 and 3). Nothing here fetches, and nothing is written but the
# caches named below, the copy and the notices' state.
#   Git that cannot answer is a failure, never an answer [R1-21 review: A3, A4]: a .git here that git
# refuses (its owner, a broken file) is no "not a repository"; the output of a call started ahead is
# used only when it ended with 0; the base's pages only when all of them came whole. Two exceptions, both
# said on the page: whether a branch changed after its Continue Point ("git could not say whether ..."),
# and the check of the merges (the Health line).
#   A full run also removes the temporary directories killed runs left behind, once a day old (_wdg_sweep).
#   Every field a user or a teammate can write (branch and file names, record and page text, commit
# subjects) prints through lib/wiki-task.sh's san(): controls, bidi and invisible characters as
# "?", secret shapes as "[redacted]"; and is bounded by its renderer. A rule in force is printed
# verbatim (san() aside), whole, or named by a line that says it continues. A page line that would
# read as one of the digest's own is prefixed with "| " (guard()): one that starts with "# " or with one of
# the page's labels ("Your current task", "Task Ground Rules", "tool (", "Health:", "team:", "[cut:", the
# last line and the like), any case, whatever blanks, heading marks or characters that do not show stand
# before or inside it [R1-21 review: B12]. A section marked keep that still exceeds its cap is a renderer
# bug and fails the run; no content can cause it [RQ-11].
#   A command on the page runs as it is printed [R1-21 review: B5]: a branch, a ref or a path stands in one
# only whole and by the push offer's rule (lib/wiki-task.sh: pasteq()), else the command is given without
# it ("its worktree (git worktree list)"), or by the file (import-legacy --summary, for a branch name that
# command does not take). Task keys hold [a-z0-9-] only.
#
# SECTIONS, in order, each within its cap in bytes (WDG_SECTIONS); a section with nothing to say is
# left out:
#   header 300    "SumelaOS wiki digest: <branch, 60 B> @ <HEAD, 10 digits> · base <name>[ (nearest
#                 of <n>)] · last fetch <the newer mtime of the common directory's and this worktree's
#                 FETCH_HEAD>", then "tool (runs the commands below): <path> (PowerShell: .ps1)": the
#                 main checkout's sumela-wiki.sh when it has one, else this one, $HOME as ~, quoted
#                 when it holds a blank, a path over 150 B shortened (--fallback prints it whole)
#                 [RT-10]
#   notices 380   "# Notices", at most 6 lines, then "+<n> more, in the next sessions" (NOTICES, below)
#   wip 2,900     "# Your work" (YOUR WORK, below)
#   current 3,040 "# Current state (<base | this checkout>, <date_updated>[; this checkout's copy differs:
#                 git diff <base> -- <path>])", from the base version (CURRENT STATE, below)
#   catalog 450   "# Catalog": the fixed Pointers line (never cut), "Core pages:" the pages of
#                 _INDEX.md's "## Core" section, and "Decisions:" the count of AD entries in force
#                 and the three newest of them (a heading AD-<n> of architecture-decisions.md whose
#                 Status is not superseded, deprecated, rejected or withdrawn)
#   team 400      wiki_team_text section (lib/wiki-team.sh), when there is a base
#   landed 200    "# Recently landed": the 3 newest first-parent merges into the base, by UTC day (every
#                 day on the page is one) and branch name (the text git and the hosts write around it
#                 left out)
#   log 120       "# Log": the 2 newest "## [<date>] <type> | <topic>" headers of the base's
#                 _LOG.md, by date
#   health 120    "Health: records ok | records: <n> not repaired | ... (INTEGRITY); <the last lint run |
#                 lint not run>; last lint entry <the log's | never> (left out when neither happened);
#                 pages <n>, specs <n>, plans <n>, summaries <n>": what does not fit goes from the end
#   "The base" is the one chosen for HEAD (bases --show). Its pages are read with one cat-file; a
# page the base does not hold, or no base, or no git: this checkout's file, labelled so.
#
# YOUR WORK [RT-01][RQ-07]. lib/wiki-task.sh's record rules and read view, called, never copied:
#   On a task branch, the record _wt_resolve_pick picks (rule 1, 1b or 2); in a clone without a base, on
#   a branch, the one with a block for it (rule 1) [R1-21 review: A8]. It is this checkout's file, always:
#   no other copy adds or takes a rule; that copies differ is said, no more:
#     Your current task <key>[ (owner <key>, not you: do not continue it unless the user asks)] - read
#       <record> before the first edit               (the owner only when the reader has a key)
#     (copies: ...)                                              (as task show prints it)
#     Title: <title, 80 B> · <status>
#     Task Ground Rules (IN FORCE):
#     - R2 · ... [unconfirmed: binds only once the user agrees; then task confirm R2]    (every rule whose
#                                              author is not exactly "user": lib/wiki-task.sh's mark();
#                                              away from the task's branch "... R2 on its branch]", or
#                                              "... R2 --task <key>]" when the record is in this checkout;
#                                              no command for a finished task whose record is elsewhere)
#     +<n> lines without an ID: read the record                  (then never "none in force")
#     Next (<branch> · <stamp>[ · stale: ...]): <next step, 200 B>
#     Lifted in the last 7 days (no longer binding):
#     - ~~R1 · ...~~ - lifted <date>
#     Decisions in force[ (+<n> superseded)]:
#     - D2 · <headline, 120 B in all>
#     Last summary: <path>[; newest handoff (of any task): <path>]
#     Other tasks of yours:                                      (one line each, 6 at most: THE OTHERS)
#   An ID two entries hold is marked on both ("[R2 is in the record twice]"). The last summary is the
#   path of the record's newest "## Sessions" line, only when it is a regular file in the summaries
#   directory of the worktree the record was read in; the handoff that worktree's newest latest-*.md.
#   Rules over the rules-in-force budget (2,000 B) end "continues: ..."; decisions that do not fit,
#   "[cut: +<n> decisions in force - ...]"; each with task show's command on the task's branch; elsewhere
#   "in the record named above", because task show reads by its own order there (its READ VIEW), which can be
#   another copy [R1-21 review 2: C1]. Other tasks, "+<n> more - digest --wip". What gives way when names are
#   long, in this order: the lines on the other copies, the title, the next step's text, the paths of
#   the label; never a rule within the budget.
#   On a base checkout or a detached HEAD: the same block for the first of the reader's open tasks, headed
#   "Applies when you work on <key> (branch <b>, worktree <w>)" and "Then read <the copy it shows> first",
#   its rules "they bind when you work on that task", never "IN FORCE". Without a base: the one record of
#   rule 3.
#   WHICH COPY speaks for a task there [R1-21 review: A2, B1]: one copy gives the rules, the lifted ones, the
#   next step, the decisions and the counts, and the pointer and every command of the block and of the lists
#   lead to that copy (that worktree's file, or git show <ref>:<path>). Of the copies here, in order
#   [R1-21 review 2: D1]: the newest Continue Point line; the most recent update (the derived updated); the
#   one in the worktree, or on the local branch, that this line names; this checkout's, a worktree's, a
#   base's, a local branch's. So a branch or worktree a merged PR left behind never beats a base's newer copy.
#   "(copies: another one differs, on ...)" names a local copy with other text whose newest entry is of the
#   same day or later, or that is alive; with no command on a full tie (one Continue Point line, one update):
#   task show --copies would mark that other copy, not the one shown here, as the one that binds. Known limits: entries carry a day only, so of two copies with one
#   Continue Point line (two of one second count as one) that both changed the same day the one where the
#   branch is alive speaks, on a further tie the first in the readers' order; and a rule
#   lifted or added in this checkout is told of only until the branch goes on on a later day: write rules
#   where the task goes on.
#   A copy that is only on a pushed ref never speaks and is never read: anyone who can push wrote it; one that
#   is newer is told: "(a copy at least as new is on origin/<x>, pushed, unauthenticated)". Known limit: a
#   stranger's branch fetched INTO a local branch is a local branch: a record on it that names the reader's
#   key speaks as the reader's own until that branch is deleted [R1-21 review 2: C6].
#   A task is closed when the newest word of a copy here says so; a copy that names another owner is not the
#   reader's.
#   THE OTHERS, and the choice of the first: the tasks that go on, the most recently updated first (by the
#   date of the newest stamp in the worktrees and on the local branches, then by that copy's mtime or commit
#   time); then the finished ones, whose branch is merged or gone and in no worktree ("branch <b> merged or
#   gone: if finished, offer ...") [B8]: task close <key> when the copy is in this checkout; "git pull, then
#   task close <key>" when it is on the remote's branch of the one checked out; else that command and where to
#   run it (in <worktree>, on <branch>[ after git pull]) [R1-21 review 2: C3]; not offered for a task the
#   branch checked out worked on (it was renamed); last, never as the block, those with a pushed copy only:
#     <key> · <status> · <n> rules · <m> decisions · digest --branch in <worktree> | task show ...
#     <key> · pushed copy only (<remote>/<branch>), unauthenticated
#   stale [RT-01]: a commit of that branch, or a change in its worktree (when it has one), more than a
#   minute newer than the Continue Point line, in a file outside the wiki (the memory commit that saves the
#   line is newer than it). A deleted file has no time and does not count; an untracked directory counts
#   by its own mtime; the first 300 changed paths are looked at.
#   A task branch without a record [RT-11] says so, and how to attach or create one. Only there, the ground
#   rules of the 0.19 kind [R1-21 review: B4], from the files this branch added (a commit of <base>..HEAD,
#   first-parent, no merge) or holds untracked: the "## Task Ground Rules" of the newest session summary
#   that has the section, one whose branch: names this branch before one that names none, never one of
#   another branch, nor of one that names a task record (task: <a valid key>: its rules were copied from
#   that record [R1-25]); when no summary has one, a plan's (docs/second-brain/artifacts/plans/, "##" or "###").
#   With such rules the import is offered, not task new, which refuses there [A-H1t].
#   The same rules stand under a record that has no block for this branch yet (rule 1b or 2: it may be of
#   another task), while the first write on it would be refused for them (lib/wiki-task.sh: LEGACY RULES):
#   not once a record holds them or the user declined them. The record's own rules come first in the cap.
#   Next to a summary's, a plan that has the section too is named. Then the branch's newest summary (when it
#   is not the one named above) and the newest handoff. Several records that fit: how many, task list (it
#   names them, whoever owns them) and task show --task. No open task on a base checkout: says so, and names
#   task list --legacy-pending when there is any summary or plan here.
#
# CURRENT STATE. A page with "## Focus" and no "## Active Work" or "## Active Sprint" is the new
# format: its sections without the frontmatter, the H1, the ">" header, comments, rules and blank
# lines, so a page within its budget (3,000 B) is whole; one over it is cut with a marker, and
# a notice (W01) says so. Any other page is a legacy one (v0.19): a line names it, says what is left out
# and how to see it; of its "## Active Work", a line per developer or branch, only the reader's lines show:
# a bullet that names this task branch, else one that names "@<the developer key>", at most 2, each with the
# lines indented under it joined by " / " and cut at 300 B ("[cut]"), then how many more there are; from this
# checkout's copy when that differs from the base's and holds one: the 0.19 handoff wrote it on the branch
# [R1-21 review: B2]. Another form (a table, sub-headings, a handle that is not the key) is not recognized, so
# the page says that the reader's line may be there [R1-21 review 2: C2]; the other sections share 2,500 B,
# or what the lines above leave of the cap (the short ones whole, the long ones an equal part each, 220 B at least, else the last ones are counted); each cut
# marker names the section and the page. When the whole page is at most 16,000 B, 2,000 lines and
# 2,000 B a line, a line adds that it may be Read whole later [RQ-24]. Of a page over 32,000 B
# (this one or _INDEX.md) only the first 4,000 B of each "## " section are looked at, and the
# marker counts the lines after them: a v0.19 page can hold hundreds of KB. When this checkout's file holds
# other text than the base's (line ends aside), the heading says so, with the command that shows the
# difference [B3]; that gives way to a page within its budget, the command first.
#
# NOTICES, in this order: record-integrity losses (INTEGRITY; on every run until repaired; those of the
# task shown first; the ones that do not fit are counted, with the command that lists them all); the record
# shown when it is in conflict (a merge not finished: task merge --resolve) or holds an ID twice (task merge
# --repair, where that copy is), once [R1-21 review: A12, A13, B15]; a current state over its budget;
# pending developer migration steps (scripts/sumela-migrations/ against <state dir>/migrations.log; a step
# marked "#@ platform: windows" counts on Windows only); IDs renumbered
# by a merge in the last 14 days (the Close-out lines "· renumbered ·" of the records read; an "also
# struck" line gets none); a pending focus line; pending /evolve entries; raw sources without a
# summary; sumela.baseRefs trouble; and the one-time offers (sumela.baseRefs unset, sumela.devKey
# unset; legacy rules without a record are offered in "Your work"). Losses, a doubled ID and renumberings
# show on every run; the others once per developer and size band (the counts 1, 5, 10, 25, 50 and 100; for the page,
# its budget and each doubling of it), remembered in <state dir>/digest-notices
# ("<code><TAB><band><TAB><UTC>"; a count back to none forgets its bands). A notice that did not fit
# is not remembered, so the next run shows it. Without a state directory every notice shows.
#
# INTEGRITY [RT-06][RQ-12]. The losses `task verify-merge --unrepaired` reports for the merges of
# HEAD's history, checked incrementally; "records ok" only when no loss and no merge left to check is known
# [R1-21 review: A1, A9]. <git dir>/sumela-wiki/digest-integrity.tsv remembers, by the merges' hashes, what a
# merge can never change: which were checked, what they lost, which wait. A run lists the merges of
# <the commit listed last>..HEAD (git rev-list, none when HEAD has not moved; then lib/wiki-task-merge.sh's
# wiki_task_merges keeps those that changed a record), checks WDG_INT_MAX of those not checked yet (HEAD's
# first, the newest first; the rest wait for the next runs, on any branch, and the Health line counts them),
# and judges the losses in HEAD's history against the record files as they are now. A loss of a merge
# that HEAD's history does not hold stays remembered and is not shown. The first run looks WDG_INT_DAYS back;
# when this checkout holds a record older than that, the Health line says from when on merges were checked.
# A shallow clone: not checked, said, nothing remembered [A7]. The file:
#     sumela-wiki digest integrity <2> <wiki path> <commit listed last> <first day | -> <written, epoch> <files> <rows>
#     C <commit>                                           checked, nothing lost
#     T <commit> <1: in HEAD's history | 0>                changed a record, not checked yet
#     I <commit> <abbreviation> <key> <kind> <letter> <IDs> <identity> <x> <repaired 1|0> <1: in HEAD's history | 0>
#   tab-separated; I holds lib/wiki-task-merge.sh's "item" fields; <files> is the size and mtime of each
#   record the losses of HEAD's history name (and its archives) when they were judged: unchanged, the
#   judgement stands. Every row is validated on load; any doubt and the file counts as absent. Its size is
#   bounded: the WDG_INT_KEEP newest C rows (a dropped one is checked again if it is ever listed again), and
#   a row per merge that waits or lost something; a commit this clone no longer has goes. Per worktree,
#   because a file every worktree writes would lose rows between two runs at once; a new worktree starts from
#   the main worktree's file, as from its own [A14]. When a check fails (an object this clone does not
#   have), the Health line says so and nothing is remembered.
#
# LINT. The digest never runs lint; the Health line shows the last run over the whole wiki, from
# lib/wiki-lint.sh's lint-last.tsv (its header: THE LAST RUN) in the same git directory: the summary line,
# through san(), and its day; of a line that does not fit, the count and the day; anything else: "lint not run".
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
WDG_INT_MAX=20 WDG_INT_DAYS=180 WDG_INT_KEEP=2000
WDG_PF_N=0 WDG_PF_KEY=() WDG_PF_FILE=() WDG_OUT=/dev/null
WDG_GIT=false WDG_INT=false WDG_HEAD="" WDG_HAVE_WIKI=false WDG_TASKBR=false WDG_ONBR=false WDG_STALE="" WDG_CONFLICT=false
WDG_MAIN="" WDG_HOME="" WDG_PICKED="" WT_BRANCH="" WT_TASKBR=false WTM_ME_RAW=""
WT_VIEW_KIND="" WT_VIEW_WHERE="" WT_VIEW_N=0
_wdg_usage="digest takes --branch [--if-record], --wip, --team or --fallback, or nothing"

# --- The shared git inputs ------------------------------------------------------------------------

# _wdg_start <key> <dir> <git args>...: git -C <dir> <args> in the background, run as wiki_git runs
# it; _wdg_join waits for all of them; _wdg_hit <key> answers with one's output, messages and status
# (99: not asked for, or it did not finish); _wdg_out gives its output as a file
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
_wdg_alias() {  # <key> <another key>: the same call answers both
  local i=$((WDG_PF_N + 1)) k=1
  while [ "${WDG_PF_KEY[$k]}" != "$1" ]; do k=$((k + 1)); done
  WDG_PF_N=$i; WDG_PF_KEY[$i]="$2"; WDG_PF_FILE[$i]=$k
}
_wdg_split() {  # the call "both": its first two lines answer the install's place, the rest the git directories
  local i=$((WDG_PF_N + 1)) j=$((WDG_PF_N + 2)) n=0 l
  _wdg_find both any || return 0
  WDG_PF_N=$j; WDG_PF_KEY[$i]="plain -C $WIKI_ROOT rev-parse --show-toplevel --show-prefix"
  WDG_PF_KEY[$j]="rev-parse --path-format=absolute --git-common-dir --git-path sumela-wiki"
  : > "$RT/pf.$i.out"; : > "$RT/pf.$j.out"
  while IFS= read -r l; do n=$((n + 1)); if [ "$n" -le 2 ]; then printf '%s\n' "$l" >> "$RT/pf.$i.out"; else printf '%s\n' "$l" >> "$RT/pf.$j.out"; fi; done < "$RT/pf.$WDG_AT.out"
  for l in $i $j; do _wiki_cat "$RT/pf.$WDG_AT.err" > "$RT/pf.$l.err"; [ ! -s "$RT/pf.$WDG_AT.rc" ] || _wiki_cat "$RT/pf.$WDG_AT.rc" > "$RT/pf.$l.rc"; done
}
_wdg_join() { wait; }
_wdg_find() {  # <key> [any]: sets WDG_AT, its number (any: a call that did not finish too); 1 when there is none
  local i=1
  WDG_AT=0
  while [ "$i" -le "$WDG_PF_N" ]; do
    if [ "${WDG_PF_KEY[$i]}" = "$1" ]; then
      WDG_AT="${WDG_PF_FILE[$i]:-$i}"
      if [ -n "${2:-}" ] || [ -s "$RT/pf.$WDG_AT.rc" ]; then return 0; fi
      WDG_AT=0
    fi
    i=$((i + 1))
  done
  return 1
}
_wdg_hit() {
  local rc
  _wdg_find "$1" || return 99
  [ ! -s "$RT/pf.$WDG_AT.err" ] || _wiki_cat "$RT/pf.$WDG_AT.err" >&2
  [ ! -s "$RT/pf.$WDG_AT.out" ] || _wiki_cat "$RT/pf.$WDG_AT.out"
  IFS= read -r rc < "$RT/pf.$WDG_AT.rc"
  return "$rc"
}
# _wdg_out <key> [<what>]: WDG_OUT, the file with that call's output (/dev/null when it was never
# started). A call that failed or did not finish ends the run, naming <what>; without <what>: 1
_wdg_out() {
  local rc=""
  WDG_OUT=/dev/null
  _wdg_find "$1" any || return 0
  { IFS= read -r rc < "$RT/pf.$WDG_AT.rc"; } 2> /dev/null || rc=""
  if [ "$rc" = 0 ]; then WDG_OUT="$RT/pf.$WDG_AT.out"; return 0; fi
  [ -n "${2:-}" ] || return 1
  [ ! -s "$RT/pf.$WDG_AT.err" ] || _wiki_cat "$RT/pf.$WDG_AT.err" >&2
  internal_error "$2 (git's message is above)"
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
# would read as the digest's own, prefixed; it is judged without the characters that do not show, the
# blanks before it and its heading marks. page(f): a Markdown page's lines (PT[1..PN], PF[i]: in a
# fenced block): no frontmatter (PDU: its date_updated), comment, thematic break or blank line; a
# "<!--" nothing closes is text. capfit(...) prints L[a..b] within cap bytes, whole lines, then
# "[cut: +N lines — hint]"; returns 1 when it cut. A line "\002<n>" stands for n lines that
# _wdg_pages left out of a large page.
_WDG_AWK_LIB='
function cl(s) { return san(u8fix(s)) }
function ell(s, n) { return (length(s) <= n) ? s : (n < 4) ? "" : wiki_cut(s, n - 3) "\342\200\246" }
function guard(s,   t) { t = tolower(s)
  gsub(/\302\255|\342\200[\214\215]|\357\270[\200-\217]/, "", t); gsub(/\302\240|\342\200[\200-\212\257]|\342\201\237|\343\200\200/, " ", t); sub(/^[ \t?]+/, "", t)
  if (t ~ /^#($|[ \t?])/) return "| " s
  sub(/^#+[ \t]*/, "", t)
  return (t ~ /^(your current task|applies when you work on|then read |task ground rules|next \(|lifted in the last|decisions in force|(open|other) tasks of yours|no (open )?task record|which task|last summary|pointers:|core pages:|health:|team:|tool(:| \()|\[cut:|(sumelaos wiki )?digest:|--+ *end of wiki digest)/) ? "| " s : s }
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
# where a task whose copy is on the ref r can be closed: "pull" when git pull brings that copy here (r is the
# current branch on a remote), else the branch to be on; closed(): what to run, for a list line (w: the copy
# is here, H, in the worktree q, W, or on a ref, held: heldby()) [R1-21 review 2: C3]
function heldby(r,   c, l) { c = ENVIRON["WDG_CO"]
  if (r !~ /^refs\/remotes\//) { sub(/^refs\/heads\//, "", r); return ell(cl(r), 40) }
  l = length(r) - length(c); if (c != "" && l > 0 && substr(r, l) == "/" c) return "pull"
  sub(/^refs\/remotes\/[^\/]*\//, "", r); return ell(cl(r), 40) " after git pull" }
function closed(key, w, q, held) { if (held == "pull") return "git pull, then task close " key
  return "task close " key (w == "H" ? "" : w == "W" ? " in " (q == "" ? "its worktree (git worktree list)" : q) : " on " held) }
function capfit(L, a, b, cap, hint,   i, tot, used, k, left, some) {
  tot = 0; left = 0; some = 0; for (i = a; i <= b; i++) { tot += length(shown(L[i], hint)) + 1; left += weight(L[i]); if (weight(L[i]) != 1 || substr(L[i], 1, 1) == "\002") some = 1 }
  if (tot <= cap) { for (i = a; i <= b; i++) print shown(L[i], hint); return some }
  used = 0; k = a
  while (k <= b && substr(L[k], 1, 1) != "\002" && used + length(L[k]) + 1 + length(cutmark(left - 1, hint)) + 1 <= cap) { used += length(L[k]) + 1; print L[k]; left--; k++ }
  if (cap - used > 4) print ell(cutmark(left, hint), cap - used - 1)
  return 1 }
'
_wdg_awk() {  # <program> [<awk operand>...]: the shared functions, then the program
  local prog="$1"
  shift
  LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN$_WT_AWK_MARK$_WT_AWK_PASTE$_WIKI_AWK_CUT$_WT_AWK_ENT$_WDG_AWK_LIB$prog" "$@"
}

# --- Inputs: what the sections read ---------------------------------------------------------------------

# _wdg_repo_here: 0 when a .git stands at the install or above it (where git would look): then "git
# cannot say" is a failure, never "not a repository" [R1-21 review: A3]
_wdg_repo_here() {
  local d="$WIKI_ROOT" u
  while :; do
    [ ! -e "$d/.git" ] && [ ! -L "$d/.git" ] || return 0
    case "$d" in */*) u="${d%/*}" ;; *) return 1 ;; esac
    [ -n "$u" ] || u=/
    [ "$u" != "$d" ] || return 1
    case ":${GIT_CEILING_DIRECTORIES:-}:" in *":$u:"*) return 1 ;; esac
    d="$u"
    [ "$d" != / ] || { [ -e /.git ]; return; }
  done
}

# _wdg_worktree_self: this worktree's entry in the answer of git worktree list, under the path git gives
# its top directory. Git lists another one for a submodule and a separate git directory (the git
# directory's), and for a worktree added under another case of its path; every helper compares the
# two [R1-21 review: A6]. No entry that can be this one: the list stays, and HEAD is asked of git.
_wdg_worktree_self() {
  local main="" f l
  _wdg_find "worktree list --porcelain" || return 0
  f="$RT/pf.$WDG_AT.out"
  while IFS= read -r l; do [ "$l" != "worktree $WIKI_TOP" ] || return 0; done < "$f"
  [ "$WTM_GITPATH" != "$WTM_COMMON/sumela-wiki" ] || main=1
  WDG_TOP="$WIKI_TOP" WDG_M="$main" LC_ALL=C awk -v BINMODE=3 '
    { L[NR] = $0 } /^worktree / { n++; at[n] = NR; p[n] = substr($0, 10) }
    END { t = ENVIRON["WDG_TOP"]; for (i = 1; i <= n && !k; i++) if (tolower(p[i]) == tolower(t)) k = i
      if (!k && ENVIRON["WDG_M"] != "") k = 1
      if (k) L[at[k]] = "worktree " t
      for (i = 1; i <= NR; i++) print L[i] }' "$f" > "$RT/wtself" && mv -f -- "$RT/wtself" "$f" || internal_error "reading git worktree list failed"
}

# _wdg_inputs: git's answers, asked at once (header). After it WDG_GIT, WDG_HEAD, WDG_HAVE_WIKI (git
# sees the wiki, and there is a base), WDG_TASKBR, WDG_ONBR (a branch in a clone without a base), and the
# pages in $RT/page.<n> (_wdg_pages)
_wdg_inputs() {
  local l cur="" nm=""
  # one git for two answers, twice (each start costs more than what it asks): the install's place and the git
  # directories, split below; the settings of the bases and of the developer, whose readers each skip the
  # other's keys
  _wdg_start both "$WIKI_ROOT" rev-parse --show-toplevel --show-prefix --path-format=absolute --git-common-dir --git-path sumela-wiki
  [ -d "$WIKI_DIR" ] && _wdg_start "plain -C $WIKI_DIR rev-parse --show-toplevel --show-prefix" "$WIKI_DIR" rev-parse --show-toplevel --show-prefix
  # these answer alike from anywhere in the work tree
  _wdg_start settings "$WIKI_ROOT" config --show-scope --get-regexp '^(sumela\.(baserefs|devkey|devkeyclaimed|teamremotes|teampullrefs)|init\.defaultbranch|remote\..+\.url|remote\..+\.promisor|extensions\.partialclone)$'
  _wdg_alias settings 'config --show-scope --get-regexp ^(sumela\.baserefs|init\.defaultbranch|remote\..+\.url|remote\..+\.promisor|extensions\.partialclone)$'
  _wdg_alias settings 'config --show-scope --get-regexp ^sumela\.(devkey|devkeyclaimed|teamremotes|teampullrefs)$'
  _wdg_start "worktree list --porcelain" "$WIKI_ROOT" worktree list --porcelain
  _wdg_join
  _wdg_split
  if ! wiki_work_tree; then
    _wdg_repo_here || return 0
    _wdg_find "plain -C $WIKI_ROOT rev-parse --show-toplevel --show-prefix" any && l="$(head -1 "$RT/pf.$WDG_AT.err" 2> /dev/null)" || l=""
    internal_error "there is a .git here, and git cannot read the repository: $(_wtm_say 300 "${l:-no message}")"
  fi
  WDG_GIT=true
  _wdg_out "worktree list --porcelain" "git worktree list failed"
  _wtm_paths
  _wdg_worktree_self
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
  else
    WDG_HEAD="$(wiki_git rev-parse -q --verify 'HEAD^{commit}')" || WDG_HEAD=""
  fi
  _wtm_clock
  _wtm_cfg
  wiki_bases_load || internal_error "cannot read the bases (git's message is above)"
  wiki_head_base_find || internal_error "cannot read HEAD and the bases (git's message is above)"
  WT_BRANCH="${HEAD_REF#refs/heads/}" WT_TASKBR=false
  if [ -n "$HEAD_REF" ] && [ "$HEAD_ON_BASE" = false ] && [ -n "$FIRST_BASE" ]; then WT_TASKBR=true; fi
  WDG_TASKBR="$WT_TASKBR"
  if [ -n "$HEAD_REF" ] && [ -z "$FIRST_BASE" ]; then WDG_ONBR=true; fi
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
  [ -n "$WDG_HEAD" ] && { [ "$WDG_TASKBR" = true ] || [ "$WDG_ONBR" = true ]; } || return 0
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
# <type | topic>": the 2 newest headers), $RT/ad.tsv ("<entries> <in force>", then the three newest
# in force, "<number> <title>"), $RT/active.txt (the reader's bullets of "## Active Work", at most 2;
# from this checkout's copy when it differs and holds one: then a first line "here") and $RT/pages.tsv
# ("<n> <size | -1 (none)> <base | here>"; "lint <date | ->"; "differs" when this checkout's
# active-project-context.md holds other text than the base's): from the base, or this checkout for a
# page the base does not hold
_wdg_pages() {
  local raw="" n=0 p has="" br=""
  for p in active-project-context _INDEX _LOG architecture-decisions; do
    n=$((n + 1)); _wiki_copy_file_ok "$WIKI_DIR" "$p.md" && has="$has $n "
  done
  _wdg_out wdg-pages "cannot read the base's pages"
  if [ "$WDG_OUT" != /dev/null ]; then
    LC_ALL=C tr '\000' '\001' < "$WDG_OUT" > "$RT/pages.raw" || internal_error "reading the base's pages failed"
    raw="$RT/pages.raw"
  fi
  [ "$WDG_TASKBR" = false ] || br="$WT_BRANCH"
  WDG_RAW="$raw" WDG_DIR="$WIKI_DIR" WDG_RT="$RT" WDG_HAS="$has" WDG_KEY="$WTM_ME" WDG_BR="$br" LC_ALL=C awk -v BINMODE=3 '
    # the bullets of "## Active Work" that name this branch (2) or "@<the developer key>" (1), each with the lines
    # indented under it; w: 1 the base, 2 this checkout
    function named(s,   l, p, q, a, b) { l = " " s " "
      if (BR != "") { q = 1; while ((p = index(substr(l, q), BR)) > 0) { p = q + p - 1; a = substr(l, p - 1, 1); b = substr(l, p + length(BR), 1)
        if (a !~ /[A-Za-z0-9_.\/-]/ && b !~ /[A-Za-z0-9_\/-]/) return 2; q = p + 1 } }
      return (KEY != "" && tolower(l) ~ ("@" KEY "[^a-z0-9_-]")) ? 1 : 0 }
    function active(s, w,   d, h) {
      if (s ~ /^##? /) { ain[w] = (s ~ /^## Active Work/); acur[w] = 0; return }
      if (!ain[w]) return
      if (ac[w]) { if (index(s, "-->")) ac[w] = 0; return }
      if (index(s, "<!--")) { if (!index(s, "-->")) ac[w] = 1; return }
      if (s ~ /^[ \t]*$/) return
      match(s, /^[ \t]*/); d = RLENGTH
      if (acur[w] && d > aind[w]) { if (length(AL[w, an[w]]) < 900) { sub(/^[ \t]+([-*+][ \t]+)?/, "", s); AL[w, an[w]] = AL[w, an[w]] " / " s }; return }
      acur[w] = 0; if (s !~ /^[ \t]*[-*+][ \t]/ || !(h = named(s))) return
      acur[w] = 1; aind[w] = d; AL[w, ++an[w]] = substr(s, d + 1); AB[w, an[w]] = h }
    function out(n, s) {
      if (n == 1) active(s, 1)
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
    function text(n, s) { sub(/\r$/, "", s)
      if (n == 1 && cmp) { if ((getline t < own) <= 0) dif = 1; else { sub(/\r$/, "", t); if (t != s) dif = 1 }; if (dif) cmp = 0 }
      if (first) { first = 0; if (sub(/^\357\273\277/, "", s) && s == "") return }; out(n, s) }
    BEGIN {
      rt = ENVIRON["WDG_RT"]; dir = ENVIRON["WDG_DIR"]; raw = ENVIRON["WDG_RAW"]; lint = ""; d1 = ""; d2 = ""; id = ""; KEY = ENVIRON["WDG_KEY"]; BR = ENVIRON["WDG_BR"]
      nm[1] = "active-project-context"; nm[2] = "_INDEX"; nm[3] = "_LOG"; nm[4] = "architecture-decisions"; own = dir "/" nm[1] ".md"
      for (n = 1; n <= 2; n++) printf "" > (rt "/page." n)
      for (n = 1; n <= 4; n++) sz[n] = -1
      if (raw != "") {
        n = 0; need = 0
        while ((r = (getline s < raw)) > 0) {
          if (need > 0) { need -= length(s) + 1; if (need > 0 || s != "") text(n, s); continue }
          left_out(n); acc = 0; n++; if (n > 4) break
          if (s ~ /^blob [0-9]+$/) { sz[n] = substr(s, 6) + 0; where[n] = "base"; need = sz[n] + 1; first = 1; big = (sz[n] > 32000); cmp = (n == 1 && index(ENVIRON["WDG_HAS"], " 1 ")) } }
        left_out(n)
        if (r < 0 || n < 4 || need > 0) exit 4
        if (sz[1] >= 0 && index(ENVIRON["WDG_HAS"], " 1 ")) { if (!dif && (getline t < own) > 0) dif = 1; close(own) } }
      for (n = 1; n <= 4; n++) { if (sz[n] >= 0) continue
        where[n] = "here"; if (!index(ENVIRON["WDG_HAS"], " " n " ")) continue
        f = dir "/" nm[n] ".md"; first = 1; k = 0; acc = 0; om = 0; cmp = 0
        while ((getline s < f) > 0) k += length(s) + 1
        close(f); if (!k) continue
        sz[n] = k; big = (k > 32000); while ((getline s < f) > 0) text(n, s)
        close(f); left_out(n) }
      if (dif && (KEY != "" || BR != "")) { while ((getline s < own) > 0) { sub(/\r$/, "", s); active(s, 2) }; close(own) }
      printf "" > (rt "/active.txt"); w = an[2] ? 2 : 1
      if (an[w]) { print (w == 2 ? "here" : "page") > (rt "/active.txt"); print (an[w] > 2 ? an[w] - 2 : 0) > (rt "/active.txt")
        k = 0; for (h = 2; h > 0; h--) for (i = 1; i <= an[w] && k < 2; i++) if (AB[w, i] == h) { k++; print AL[w, i] > (rt "/active.txt") } }
      for (n = 1; n <= 4; n++) print n "\t" sz[n] "\t" where[n] > (rt "/pages.tsv")
      print "lint\t" (lint == "" ? "-" : lint) > (rt "/pages.tsv"); if (dif) print "differs\t1" > (rt "/pages.tsv")
      printf "" > (rt "/log.tsv"); if (d1 != "") print d1 "\t" t1 > (rt "/log.tsv"); if (d2 != "") print d2 "\t" t2 > (rt "/log.tsv")
      n = 0; m = 0; for (k in ADT) { n++; if (ADS[k] ~ /^(superseded|deprecated|rejected|withdrawn)/) delete ADT[k]; else m++ }
      print n "\t" m > (rt "/ad.tsv")
      for (i = 1; i <= 3; i++) { b = -1; for (k in ADT) if (k + 0 > b) b = k + 0; if (b < 0) break; print b "\t" ADT[b] > (rt "/ad.tsv"); delete ADT[b] }
    }'
  case $? in 0) ;; 4) internal_error "git's answer with the base's pages is not whole" ;; *) internal_error "reading the base's pages failed" ;; esac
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
      # the path runs as it is printed: with $HOME as ~, or whole and quoted; a long one is shortened, and says so
      p = ENVIRON["WDG_T"]; h = ENVIRON["WDG_HM"]; t = (h != "" && index(p, h "/") == 1) ? "~" substr(p, length(h) + 1) : p
      if (t !~ /^~?[A-Za-z0-9_.\/:@%+=,-]+$/) t = pasteq(p)
      if (t == "" || length(t) > 150) { t = cl(p); if (length(t) > 120) { e = t; while (length(e) > 70) { k = index(substr(e, 2), "/"); if (!k) break; e = substr(e, k + 1) }
          if (length(e) > 80) e = ""
          t = wiki_cut(t, 117 - length(e)) "\342\200\246" e }
        t = t " (digest --fallback: whole)" }
      t2 = "tool (runs the commands below): " t " (PowerShell: .ps1)"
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
  local size where budget rel n a b dif=""
  size=-1 where=here
  while IFS="$WIKI_TAB" read -r n a b; do case "$n" in 1) size="$a"; where="$b" ;; differs) dif=1 ;; esac; done < "$RT/pages.tsv"
  wiki_budget budget wiki-page active-project-context.md
  rel="$WIKI_REL/active-project-context.md"
  WDG_F="$RT/page.1" WDG_SZ="$size" WDG_WH="$where" WDG_BUD="$budget" WDG_R="$rel" WDG_META="$RT/current.meta" WDG_ACT="$RT/active.txt" WDG_DIF="$dif" \
    WDG_TR="${WIKI_PREFIX:+:/}$WIKI_TOP_REL/active-project-context.md" WDG_BN="$(_wiki_bases_short "${HEAD_BASE:-}")" _wdg_awk '
    function put(k, s) { SN[k]++; SL[k, SN[k]] = s }
    function say(s) { print s; USED += length(s) + 1 }
    BEGIN {
      CAP = 3040; USED = 0; SZ = ENVIRON["WDG_SZ"] + 0; BUD = ENVIRON["WDG_BUD"] + 0; META = ENVIRON["WDG_META"]; rel = ell(cl(ENVIRON["WDG_R"]), 120); printf "" > META
      src = (ENVIRON["WDG_WH"] == "base") ? "base" : "this checkout"
      if (SZ < 0) { print "# Current state"; print "(no active-project-context.md on the base or in this checkout)"; exit }
      page(ENVIRON["WDG_F"]); mx = 0; nraw = 0; if (SZ <= 16000) for (i = 1; (i in RAW); i++) { nraw++; if (length(RAW[i]) > mx) mx = length(RAW[i]) }
      # the heading, and what it says when this checkout holds another text
      H[1] = "# Current state (" src (PDU == "" ? "" : ", " PDU) ")"; nh = 1
      if (ENVIRON["WDG_DIF"] != "") { h = substr(H[1], 1, length(H[1]) - 1); H[++nh] = h "; this checkout\047s copy differs)"
        a = pasteq(ENVIRON["WDG_BN"]); b = pasteq(ENVIRON["WDG_TR"]); if (a != "" && b != "" && length(a) + length(b) <= 200) H[++nh] = h "; this checkout\047s copy differs: git diff " a " -- " b ")" }
      ns = 0; SN[0] = 0; SH[0] = ""; focus = 0; old = 0
      for (i = 1; i <= PN; i++) { s = PT[i]
        if (!PF[i]) {
          if (s ~ /^# /) continue
          if (s ~ /^## /) { SH[++ns] = guard(ell(cl(s), 120)); SN[ns] = 0; if (s ~ /^## Focus[ \t]*$/) focus = 1; if (s ~ /^## Active (Work|Sprint)/) old = 1; continue }
          if (ns == 0 && s ~ /^>/) continue }
        put(ns, (substr(s, 1, 1) == "\002") ? s : guard(cl(s))) }
      n = 0
      if (focus && !old) {
        for (k = 0; k <= ns; k++) { if (k) L[++n] = SH[k]; for (i = 1; i <= SN[k]; i++) L[++n] = SL[k, i] }
        tot = 0; for (i = 1; i <= n; i++) tot += (substr(L[i], 1, 1) == "\002") ? BUD : length(L[i]) + 1
        # a page within its budget is whole: the longest heading that leaves it room
        for (h = nh; h > 1; h--) if (length(H[h]) + 1 + (tot < BUD ? tot : BUD) <= CAP) break
        say(H[h]); room = CAP - USED; if (room > BUD) room = BUD
        if (tot > room) for (i = 1; i <= n; i++) L[i] = ell(L[i], 400)
        if (n == 0) print "(the page is empty)"
        if (capfit(L, 1, n, room, (SZ > BUD ? "over the page budget (W01): " : "") rel)) print "cut" > META
        if (SZ > BUD) print "w01\t" SZ > META
        exit }
      # a legacy page: Active Work left out but for the lines of the reader, the other sections within 2,500 B and the cap
      say(H[nh]); skip = 0; m = 0; tot = 0
      for (k = 0; k <= ns; k++) { if (SH[k] ~ /^## Active Work/) { skip = 1; continue }
        if (SN[k] == 0) continue
        m++; KS[m] = k; z = (k ? length(SH[k]) + 1 : 0); for (i = 1; i <= SN[k]; i++) { SL[k, i] = ell(SL[k, i], 400); z += (substr(SL[k, i], 1, 1) == "\002") ? 2500 : length(SL[k, i]) + 1 }; Z[m] = z; got[m] = 0; tot += z }
      na = 0; if ((getline s < ENVIRON["WDG_ACT"]) > 0) { from = s; getline more < ENVIRON["WDG_ACT"]
        while (more_(getline s < ENVIRON["WDG_ACT"])) { sub(/^[ \t]+/, "", s); s = cl(s); A[++na] = (length(s) > 300) ? ell(s, 294) " [cut]" : s }
        if (more + 0 > 0) A[++na] = "+" (more + 0) " more line" (more + 0 == 1 ? "" : "s") " of yours in that section" }
      l1 = "[" rel ", a page of the 0.19 layout, " SZ " B, until it is compacted."
      if (skip) l1 = l1 (na ? " Of its \"## Active Work\", a line per developer or branch, only what names you or this branch is here: the rest is in" : " Its \"## Active Work\", a line per developer or branch, is left out, and yours may be there: read") " that section of the file (grep -n \"^## \" finds it)."
      l2 = (SZ <= 16000 && nraw <= 2000 && mx <= 2000) ? "[when the task needs the rest, you may Read that file whole, later]" : ""
      la = na ? "From its \"## Active Work\"" (from == "here" ? ", in this checkout\047s copy" : "") ":" : ""
      need = length(l1) + 1 + (l2 == "" ? 0 : length(l2) + 1); if (na) { need += length(la) + 1; for (i = 1; i <= na; i++) need += length(A[i]) + 1 }
      room = CAP - USED - need; c1 = " Its sections are cut to fit."
      cutn = (tot > 2500 || tot > room); if (cutn) { room -= length(c1); l1 = l1 c1 }
      if (room > 2500) room = 2500
      if (skip || cutn) { say(l1 "]"); if (l2 != "") say(l2); print "cut" > META }
      if (na) { say(la); for (i = 1; i <= na; i++) say(A[i]) }
      if (m == 0 && !skip) print "(the page is empty)"
      # the sections shown: as many, from the first, as can have MIN bytes or all of theirs
      MIN = 220; if (tot > room) { r = room - 60; z = 0; for (i = 1; i <= m; i++) { z += (Z[i] < MIN) ? Z[i] : MIN; if (z > r) break }
        if (i <= m) { drop = m - i + 1; m = i - 1; room = r } }
      left = room; open_ = m
      while (open_ > 0) { share = int(left / open_); hit = 0
        for (i = 1; i <= m; i++) if (!got[i] && Z[i] <= share) { got[i] = Z[i]; left -= Z[i]; open_--; hit = 1 }
        if (!hit) { for (i = 1; i <= m; i++) if (!got[i]) got[i] = share; break } }
      for (j = 1; j <= m; j++) { k = KS[j]; n = 0; split("", L); if (k) L[++n] = SH[k]; for (i = 1; i <= SN[k]; i++) L[++n] = SL[k, i]
        h = SH[k]; gsub(/"/, "\047", h); capfit(L, 1, n, got[j], (k ? "\"" ell(h, 50) "\" of " : "the top of ") rel) }
      if (drop) print "[+" drop " more section" (drop == 1 ? "" : "s") " of that page]" }' > "$RT/s.current" || internal_error "rendering the current state failed"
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
      while (more_(getline s < ENVIRON["WDG_AD"])) { split(s, a, "\t"); t = s; sub(/^[^\t]*\t/, "", t); T[++k] = sprintf("AD-%02d", a[1]) " " cl(t) }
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
  _wdg_start wdg-landed "$WIKI_TOP" log --first-parent --merges -n 3 --format=%ct%x09%s "$HEAD_BASE" --
}
_wdg_landed_log() {
  _wdg_out wdg-landed "cannot read what landed on the base"
  WDG_L="$WDG_OUT" WDG_G="$RT/log.tsv" WDG_OL="$RT/s.landed" WDG_OG="$RT/s.log" _wdg_awk "$_WTM_AWK_ISO"'
    function item(s, w, m,   t, x, y, d) { t = index(s, "\t"); x = substr(s, t + 1); d = substr(s, 1, t - 1)
      if (m) { d = substr(iso(d + 0), 1, 10)          # a UTC day, as every day on the page
        # what git and the hosts write around the branch name
        if (match(x, /^Merge (remote-tracking )?branch \047[^\047]+\047/)) { y = substr(x, 1, RLENGTH); x = substr(x, RLENGTH + 1); sub(/^[^\047]*\047/, "", y); sub(/\047$/, "", y); sub(/^ into [^ ]+/, "", x); x = y x }
        else if (x ~ /^Merge pull request #[0-9]+ from [^ \/]+\/[^ ]+$/) { y = x; sub(/^Merge pull request /, "", y); sub(/ .*$/, "", y); sub(/^.* from [^\/]+\//, "", x); x = x " (" y ")" }
        else if (x ~ /^Merged in [^ ]+ \(pull request #[0-9]+\)$/) { y = x; sub(/^.*pull request /, "", y); sub(/^Merged in /, "", x); sub(/ .*$/, "", x); x = x " (" y } }
      return ell("- " d " " cl(x), w) }
    BEGIN { n = 0; while (more_(getline s < ENVIRON["WDG_L"])) { if (!n++) print "# Recently landed" > ENVIRON["WDG_OL"]; print item(s, 59, 1) > ENVIRON["WDG_OL"] }
      n = 0; while (more_(getline s < ENVIRON["WDG_G"])) { if (!n++) print "# Log" > ENVIRON["WDG_OG"]; print item(s, 56, 0) > ENVIRON["WDG_OG"] } }' ||
    internal_error "rendering what landed and the log failed"
}

# --- Section 3: your work -------------------------------------------------------------------------------------

# _wdg_own: $RT/own.sorted, the reader's open tasks, one row each, from the team view's rows (one per place
# that holds a copy): the copy that speaks for the task (header: WHICH COPY) and where it is:
#   <key> <status> <where: H this checkout | W another worktree | L a local branch no worktree holds | B a
#   base | R a pushed ref only> <the copy: its file | its full refname> <its worktree | -> <its branch, else
#   the branch of its newest Continue Point line | -> <A the task goes on there | N no branch yet | O that
#   branch is here, with an older copy | P that branch is only pushed | F merged or gone> <Continue Point
#   stamp, branch, next> <title> <blob> <another copy as new: where | -> <how many> <a pushed copy as new:
#   where | -> <how many> <1: one of those here ties with this copy in stamp and update>
# in order: the live ones, then the finished (F), then the pushed-only (R); each the most recently updated
# first: the newest rank-date of the copies in the worktrees and on the local branches, then that copy's
# mtime or commit time.
_wdg_own() {
  : > "$RT/own.sorted"
  [ -s "$RT/own.tsv" ] || return 0
  [ -f "$RT/loc.wt" ] || : > "$RT/loc.wt"
  WDG_TOP="$WIKI_TOP" WDG_W="$WIKI_TOP_REL" WDG_ME="$WTM_ME" WDG_RM="$WIKI_REMOTES" WDG_HR="$([ "$WDG_TASKBR" = true ] && printf '%s' "$HEAD_REF")" LC_ALL=C awk -v BINMODE=3 -F '\t' -v OFS='\t' '
    function closed(j) { return ST[j] == "done" || ST[j] == "abandoned" }
    function ord(j) { return KD[j] == "w" ? (WT[j] == TOP ? 0 : 1) : KD[j] == "b" ? 2 : 3 }
    function lt(a, b) { return (a == "-" ? "" : a) < (b == "-" ? "" : b) }
    function better(i, j) {
      if (CS[i] != CS[j]) return lt(CS[j], CS[i])
      if (UP[i] != UP[j]) return lt(UP[j], UP[i])
      if (LV[i] != LV[j]) return LV[i]
      if (ord(i) != ord(j)) return ord(i) < ord(j)
      if (SC[i] != SC[j]) return SC[i] > SC[j]
      return PL[i] < PL[j] }
    function name(j,   r) { if (KD[j] == "w") return "worktree " WT[j]; r = PL[j]; sub(/^refs\/(heads|remotes)\//, "", r); return r }
    BEGIN { TOP = ENVIRON["WDG_TOP"]; W = ENVIRON["WDG_W"]; ME = ENVIRON["WDG_ME"]; HR = ENVIRON["WDG_HR"]; nr_ = split(ENVIRON["WDG_RM"], RM, "\n") }
    FILENAME == ARGV[1] { t = index($0, "\t"); w = substr($0, t + 1); if (!(w in s)) { s[w] = 1; P[n++] = w }; next }
    FILENAME == ARGV[2] { br[$1] = $2; if ($2 != "-") held[$2] = 1; next }
    FILENAME == ARGV[3] { if ($3 != "") next
      if ($1 ~ /^refs\/heads\//) alive[substr($1, 12)] = 1
      else if ($1 ~ /^refs\/remotes\//) { x = substr($1, 14); b = ""; for (i = 1; i <= nr_; i++) if (RM[i] != "" && index(x, RM[i] "/") == 1 && length(RM[i]) > length(b)) b = RM[i]; if (b != "") pushed[substr(x, length(b) + 2)] = 1 }
      next }
    { j = ++m; K[j] = $1; KD[j] = $2; PL[j] = $3; BL[j] = $4; ST[j] = $5; OW[j] = $6; UP[j] = $7; RD[j] = $8; SC[j] = $9 + 0; CS[j] = $10; CB[j] = $11; CN[j] = $12; TI[j] = $13
      if ($2 == "w") WT[j] = P[$3 + 0]
      LV[j] = (CS[j] != "-" && (($2 == "w" && br[WT[j]] == "refs/heads/" CB[j]) || ($2 == "h" && $3 == "refs/heads/" CB[j]))) ? 1 : 0
      if (!($1 in at)) { at[$1] = 1; KEYS[++nk] = $1 }; IX[$1] = IX[$1] " " j }
    END { for (q = 1; q <= nk; q++) { k = KEYS[q]; c = split(substr(IX[k], 2), a, " "); w = 0; r = 0
        for (i = 1; i <= c; i++) { j = a[i]; if (KD[j] == "r") { if (OW[j] == ME && !closed(j) && (!r || better(j, r))) r = j } else if (!w || better(j, w)) w = j }
        if (!w) { if (r) print 2, RD[r], sprintf("%020d", SC[r]), k, ST[r], "R", PL[r], "-", "-", "P", "-", "-", "-", TI[r], BL[r], "-", 0, "-", 0, 0; continue }
        # the newest word of a copy here on whether the task is open; a task handed over is not the reader'"'"'s
        done_ = closed(w); for (i = 1; i <= c; i++) { j = a[i]; if (KD[j] != "r" && closed(j) && !lt(UP[j], UP[w])) done_ = 1 }
        if (done_ || OW[w] != ME) continue
        rd = ""; sc = 0; ol = "-"; on = 0; pl = "-"; pn = 0; tie = 0; here_ = 0; split("", so)
        for (i = 1; i <= c; i++) { j = a[i]
          if ((KD[j] == "w" || KD[j] == "h") && (rd == "" || RD[j] > rd || (RD[j] == rd && SC[j] > sc))) { rd = RD[j]; sc = SC[j] }
          if (KD[j] == "h" && PL[j] == HR) here_ = 1
          if (j == w || KD[j] == "r" || BL[j] == BL[w] || (BL[j] in so)) continue
          if (LV[j] || !(RD[j] < RD[w])) { so[BL[j]] = 1; if (!on++) ol = name(j); if (CS[j] == CS[w] && UP[j] == UP[w]) tie = 1 } }
        for (i = 1; i <= c; i++) { j = a[i]; if (KD[j] == "r" && BL[j] != BL[w] && !(BL[j] in so) && lt(UP[w], UP[j])) { so[BL[j]] = 1; if (!pn++) pl = name(j) } }
        if (rd == "") { rd = RD[w]; sc = SC[w] }
        wh = (KD[w] == "w") ? (WT[w] == TOP ? "H" : "W") : (KD[w] == "h") ? "L" : "B"; b = CB[w]
        fl = LV[w] ? "A" : (b == "-") ? "N" : (("refs/heads/" b) in held || (b in alive)) ? "O" : (b in pushed) ? "P" : here_ ? "O" : "F"
        print (fl == "F") ? 1 : 0, rd, sprintf("%020d", sc), k, ST[w], wh, (KD[w] == "w") ? WT[w] "/" W "/_tasks/" k ".md" : PL[w], (KD[w] == "w") ? WT[w] : "-", b, fl, CS[w], CB[w], CN[w], TI[w], BL[w], ol, on, pl, pn, tie } }' \
    "$RT/loc.wt" "$RT/wt.tsv" "$RT/fer.out" "$RT/own.tsv" > "$RT/own.raw" &&
    LC_ALL=C sort -t "$WIKI_TAB" -k1,1 -k2,2r -k3,3r -k4,4r "$RT/own.raw" > "$RT/own.o" && LC_ALL=C cut -f4- "$RT/own.o" > "$RT/own.sorted" || internal_error "ordering the reader's tasks failed"
}

# _wdg_stale <dir | -> <stamp>: sets WDG_STALE to "1" when the branch moved on more than a minute after
# <stamp>, outside the wiki (header: stale), to "?" when git could not say; from the calls wdg-commits
# and wdg-status (<dir>: the worktree the second one looked at)
_wdg_stale() {
  local dir="$1" stamp="$2" ref p out
  WDG_STALE=""
  _wtm_stamp_ok "$stamp" || return 0
  _wdg_out wdg-commits || { WDG_STALE="?"; return 0; }
  out="$(WDG_S="$stamp" WDG_P="$WIKI_TOP_REL/" LC_ALL=C awk -v BINMODE=3 "$_WTM_AWK_ISO"'
    function epoch(s,   y, m, d, era, yoe, doy, doe) { y = substr(s, 1, 4) + 0; m = substr(s, 6, 2) + 0; d = substr(s, 9, 2) + 0; if (m <= 2) y--
      era = int(y / 400); yoe = y - era * 400; doy = int((153 * (m + (m > 2 ? -3 : 9)) + 2) / 5) + d - 1; doe = yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
      return (era * 146097 + doe - 719468) * 86400 + substr(s, 12, 2) * 3600 + substr(s, 15, 2) * 60 + substr(s, 18, 2) }
    BEGIN { lim = epoch(ENVIRON["WDG_S"]) + 60; pre = ENVIRON["WDG_P"] }
    /^\001/ { new = (substr($0, 2) + 0 > lim); next }
    new && $0 != "" && index($0, pre) != 1 { hit = 1; exit }
    END { if (hit) { print "hit"; exit }
      t = iso(lim); gsub(/[-:TZ]/, "", t); print substr(t, 1, 12) "." substr(t, 13, 2) }' < "$WDG_OUT")" || internal_error "reading the branch's commits failed"
  if [ "$out" = hit ]; then WDG_STALE=1; return 0; fi
  [ "$dir" != - ] || return 0
  _wdg_out wdg-status || { WDG_STALE="?"; return 0; }
  [ -s "$WDG_OUT" ] || return 0
  ref="$RT/stale.ref"
  TZ=UTC touch -t "$out" "$ref" 2>/dev/null || { WDG_STALE="?"; return 0; }
  while IFS= read -r p; do
    [ -n "$p" ] && [ "$dir/$p" -nt "$ref" ] && { WDG_STALE=1; break; }
  done <<EOF
$(LC_ALL=C tr '\000' '\n' < "$WDG_OUT" | WDG_P="$WIKI_TOP_REL/" LC_ALL=C awk -v BINMODE=3 'BEGIN { pre = ENVIRON["WDG_P"] }
    substr($0, 3, 1) != " " { next } { x = substr($0, 1, 2); p = substr($0, 4) }
    x ~ /D$/ || x == "D " || index(p, pre) == 1 { next } ++n <= 300 { print p }')
EOF
  return 0
}

# _wdg_legacy: on a task branch without a record (header: YOUR WORK), from the summaries and the plans this
# branch added (one git log) or holds untracked (one git ls-files), the newest 20 of each by name:
# $RT/legacy.txt, the ground rules in force: "summary" or "plan", the file's path, then the lines of its
# "## Task Ground Rules" (the newest summary's that has the section, "None" included; a plan's only when no
# summary has one); $RT/legacy.plan, the newest plan with such a section, when legacy.txt is not its;
# $RT/legacy.sum, the branch's newest summary. Empty when there is none
_wdg_legacy() {
  local srel="" prel="${WIKI_PREFIX}docs/second-brain/artifacts/plans" pd="$WIKI_ROOT/docs/second-brain/artifacts/plans" l
  : > "$RT/legacy.txt"; : > "$RT/legacy.plan"; : > "$RT/legacy.sum"
  [ "$WDG_TASKBR" = true ] && [ "$HEAD_BASE_HOW" != unborn ] || return 0
  case "$WIKI_SUMMARIES_REL" in
    "$WIKI_REL"/?*) [ -z "$WIKI_TOP_REL" ] || srel="$WIKI_TOP_REL/${WIKI_SUMMARIES_REL#"$WIKI_REL"/}" ;;
    /*|[A-Za-z]:/*) ;;
    *) srel="$WIKI_PREFIX$WIKI_SUMMARIES_REL" ;;
  esac
  [ -d "$WIKI_SUMMARIES_DIR" ] && [ ! -L "$WIKI_SUMMARIES_DIR" ] || srel=""
  [ -d "$pd" ] && [ ! -L "$pd" ] || prel=""
  set -- ${srel:+"$srel/"} ${prel:+"$prel/"}
  [ $# -gt 0 ] || return 0
  _wdg_start wdg-sum-added "$WIKI_TOP" log --first-parent --no-merges --no-renames --diff-filter=A --name-only --format= "$HEAD_BASE..HEAD" -- "$@"
  _wdg_start wdg-sum-new "$WIKI_TOP" ls-files -o -- "$@"
  _wdg_join
  _wdg_out wdg-sum-added "git could not list the summaries and plans this branch added"; cp -- "$WDG_OUT" "$RT/legacy.in"
  _wdg_out wdg-sum-new "git could not list this checkout's untracked summaries and plans"; cat "$WDG_OUT" >> "$RT/legacy.in" || internal_error "reading this branch's summaries failed"
  [ -s "$RT/legacy.in" ] || return 0
  WDG_S="${srel:+$srel/}" WDG_P="${prel:+$prel/}" LC_ALL=C awk -v BINMODE=3 'BEGIN { d["s"] = ENVIRON["WDG_S"]; d["p"] = ENVIRON["WDG_P"] }
    !s[$0]++ { for (k in d) if (d[k] != "" && index($0, d[k]) == 1) { n = substr($0, length(d[k]) + 1); if (n ~ /\.md$/ && !index(n, "/")) print k "\t" n } }' < "$RT/legacy.in" |
    LC_ALL=C sort -r | while IFS="$WIKI_TAB" read -r k l; do
      if [ "$k" = s ]; then ! wiki_regular_file "$WIKI_SUMMARIES_DIR/$l" || printf 's\t%s\n' "$l"
      else ! wiki_regular_file "$pd/$l" || printf 'p\t%s\n' "$l"; fi; done |
    LC_ALL=C awk -v BINMODE=3 -F '\t' '++n[$1] <= 20' > "$RT/legacy.names" || internal_error "ordering the session summaries failed"
  WDG_SD="$WIKI_SUMMARIES_DIR/" WDG_SR="$WIKI_SUMMARIES_REL/" WDG_PD="$pd/" WDG_PR="docs/second-brain/artifacts/plans/" WDG_B="$WT_BRANCH" WDG_RT="$RT" _wdg_awk "$_WT_AWK_FMTASK"'
    # rules(): T[1..m], the lines of the page'"'"'s ground-rules section; 0 when it has none
    function rules(   i, on, lv, x) { m = 0; on = 0; split("", T)
      for (i = 1; i <= PN; i++) { if (!PF[i] && PT[i] ~ /^##?#? /) { x = PT[i]; match(x, /^#+/)
            if (on) { if (RLENGTH <= lv) break } else if (x ~ /^###? Task Ground Rules/) { on = 1; lv = RLENGTH; continue } else continue }
        if (on) T[++m] = PT[i] }
      return on }
    function show(kind, path,   i) { if (m == 0 || (m == 1 && tolower(T[1]) ~ /^[-* ]*(none|n\/a|-)[ .]*$/)) return
      print kind > (rt "/legacy.txt"); print path > (rt "/legacy.txt"); for (i = 1; i <= m; i++) print guard(cl(T[i])) > (rt "/legacy.txt") }
    BEGIN { FS = "\t"; rt = ENVIRON["WDG_RT"] }
    { NM[$1, ++N[$1]] = $2 }
    END {
      for (j = 1; j <= N["s"]; j++) { f = ENVIRON["WDG_SD"] NM["s", j]; n = readall(f); if (n == 0) continue
        b = ""; era = 0; tk = 0; if (RAW[1] == "---") for (k = 2; k <= n; k++) { if (RAW[k] == "---") break; if (RAW[k] ~ /^task:/ && !tk++) era = (fmtask(RAW[k]) != ""); if (b == "" && RAW[k] ~ /^branch:/) { b = RAW[k]; sub(/^branch:[ \t]*/, "", b); sub(/[ \t]+$/, "", b); if (b ~ /^".*"$/ || b ~ /^\047.*\047$/) b = substr(b, 2, length(b) - 2) } }
        if (b != "" && b != ENVIRON["WDG_B"]) continue
        if (b != "" && !newb) { newb = 1; new_ = NM["s", j] } else if (new_ == "") new_ = NM["s", j]
        if (era || bestb || (b == "" && best != "")) continue
        page(f); if (!rules()) continue
        best = NM["s", j]; bestb = (b != ""); bm = m; for (i = 1; i <= m; i++) BT[i] = T[i] }
      if (new_ != "") print ENVIRON["WDG_SR"] new_ > (rt "/legacy.sum")
      if (best != "") { m = bm; for (i = 1; i <= m; i++) T[i] = BT[i]; show("summary", ENVIRON["WDG_SR"] best) }
      for (j = 1; j <= N["p"]; j++) { page(ENVIRON["WDG_PD"] NM["p", j]); if (!rules()) continue
        if (best == "") show("plan", ENVIRON["WDG_PR"] NM["p", j]); else print ENVIRON["WDG_PR"] NM["p", j] > (rt "/legacy.plan")
        exit } }' < "$RT/legacy.names" ||
    internal_error "reading the session summaries and plans failed"
}

# _wdg_legacy_unheld <the record's file>: _wdg_legacy's files on a task branch whose record has no block for it,
# only when the first write on it would be refused for them: the judgement is lib/wiki-task-legacy.sh's
# _wtl_branch_rules. Else they are empty. No git is asked when no summary or plan here has such a section
_wdg_legacy_unheld() {
  local v k p
  : > "$RT/legacy.txt"; : > "$RT/legacy.plan"
  [ "$WDG_TASKBR" = true ] && ! WT_CUR="$WT_BRANCH" _wt_has_block "$1" || return 0
  set --
  for v in "$WIKI_SUMMARIES_DIR" "$WIKI_ROOT/docs/second-brain/artifacts/plans"; do [ -d "$v" ] && set -- "$@" "$v"; done
  [ $# -gt 0 ] || return 0
  # -D skip: BSD grep would wait on a FIFO there for ever; a grep that has no -D (above 1) skips one itself
  LC_ALL=C grep -D skip -rqsF 'Task Ground Rules' "$@" 2> /dev/null ||
    { [ $? -gt 1 ] && LC_ALL=C grep -rqsF 'Task Ground Rules' "$@" 2> /dev/null; } || return 0
  _wdg_legacy
  [ -s "$RT/legacy.txt" ] || [ -s "$RT/legacy.plan" ] || return 0
  # a judgement that failed leaves the rules shown: unseen, they would be broken
  v="$(_wt_load_module legacy digest && _wtl_branch_rules "$WIKI_TOP" "$WT_BRANCH" "$1")" 2> /dev/null || return 0
  case "$v" in "open$WIKI_TAB"*) ;; *) : > "$RT/legacy.txt"; : > "$RT/legacy.plan"; return 0 ;; esac
  [ -s "$RT/legacy.txt" ] && return 0
  # the plan's rules added after a summary whose list is none
  v="${v#*"$WIKI_TAB"}"; k="${v%%"$WIKI_TAB"*}"; p="${v#*"$WIKI_TAB"}"
  { printf '%s\n%s\n' "$k" "$p"; _wdg_awk '{ print guard(cl("- " $0)) }' < "$RT/lg.rules"; } > "$RT/legacy.txt" || internal_error "reading this branch's old ground rules failed"
  : > "$RT/legacy.plan"
}

# _wdg_pick: _wt_resolve_pick, once per run
_wdg_pick() {
  if [ -z "$WDG_PICKED" ]; then WT_SCAN_FEW=true; if _wt_resolve_pick; then WDG_PICKED=yes; else WDG_PICKED=no; fi; fi
  [ "$WDG_PICKED" = yes ]
}

# _wdg_view <key> <this checkout's file>: on the task's branch: lib/wiki-task.sh's read view of the record
# (this checkout's copy; the other copies only as the "(copies: ...)" line): $RT/view.md and the
# variables of _wt_view and _wt_view_src
_wdg_view() {
  WT_VIEW_COPIES="" WT_VIEW_PICK="" WT_VIEW_TARGET=HEAD
  _wt_view "$1" "$2"
  [ "$WT_VIEW_N" -gt 0 ] || internal_error "the record $1 cannot be read"
  _wt_view_src
}
# _wdg_one <key> <where: H|W|L|B> <its file | -> <its blob>: that one copy, read as the read view reads one
# (an ID held twice is one entry: D-b), into $RT/view.md; no other copy is read [R1-21 review: A2, B1]
_wdg_one() {
  WT_SRC="" WT_SRCT4="" WT_VIEW_DIFFN=0 WT_DIFFAT=""
  case "$2" in
    H|W) _wiki_frame_files "$3" > "$RT/one.raw" || internal_error "cannot read the record $1 (the message above names it)" ;;
    *) _wiki_frame_blobs "one$WIKI_TAB$4" > "$RT/one.raw" || internal_error "cannot read the record $1 (git's message is above)" ;;
  esac
  [ -s "$RT/one.raw" ] || internal_error "the record $1 cannot be read"
  LC_ALL=C sed "1s/^@$WIKI_TAB/@$WIKI_TAB-$WIKI_TAB/" "$RT/one.raw" |
    WT_KEY="$1" WT_NOTES="$RT/one.notes" WT_REL="" WT_LOCAL=1 WT_COPIES="" WT_META="$RT/one.meta" WT_TIER=0 \
    LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WT_AWK_ENT$_WT_AWK_VIEW" > "$RT/view.md" || internal_error "reading the record $1 failed"
  [ ! -s "$RT/one.notes" ] || cat "$RT/one.notes" >> "$RT/wn"
}

# _wdg_work <variant: full | branch> <cap>: the section's facts, then its text into $RT/s.wip; WDG_MAIN is
# the record it shows ("" when none)
_wdg_work() {
  local variant="$1" key="" file="" label=current where="" b="" wd="" flag="" ref="" blob="" note=- noten=0 pnote=- pnoten=0 tie=0 stamp="" cb="" sm="" handoff="" n f root="" legacy=""
  WDG_MAIN="" WDG_STALE="" WDG_CONFLICT=false WDG_THERE=""
  if [ "$WDG_TASKBR" = true ] || { [ "$WDG_ONBR" = true ] && _wdg_pick && [ "$WT_HOW" = 1 ]; }; then
    if _wdg_pick; then key="$WT_KEY" file="$WT_FILE" where=H b="$WT_BRANCH" wd="$WIKI_TOP"; fi
  elif [ "$WDG_HAVE_WIKI" = true ]; then
    label=applies
    LC_ALL=C awk -v BINMODE=3 -F '\t' 'NR == 1 { print $1; print $3; print $4; print $5; print $6; print $7; print $12; print $13; print $14; print $15; print $16; print $17 }' < "$RT/own.sorted" > "$RT/head.own" || internal_error "reading the reader's tasks failed"
    { IFS= read -r key; IFS= read -r where; IFS= read -r file; IFS= read -r wd; IFS= read -r b; IFS= read -r flag; IFS= read -r blob; IFS= read -r note; IFS= read -r noten; IFS= read -r pnote; IFS= read -r pnoten; IFS= read -r tie; } < "$RT/head.own" || key=""
    if [ "$where" = R ]; then key=""; fi
    if [ -n "$key" ]; then
      ref="$file"; [ "$b" != - ] || b=""; [ "$wd" != - ] || wd=""
    fi
  else
    label=applies flag=N
    if [ "$WDG_GIT" = true ] && _wdg_pick; then key="$WT_KEY" file="$WT_FILE" where=H; fi
  fi
  if [ -n "$key" ]; then
    WDG_MAIN="$key"
    [ "$where" = H ] || WDG_THERE=", where that copy is"
    if [ "$label" = current ]; then _wdg_view "$key" "$file"; _wdg_legacy_unheld "$file"; else _wdg_one "$key" "$where" "$file" "$blob"; fi
    # the Continue Point line: this branch's on a task branch, else the newest; each stamp capped at
    # now, one past now plus a day left out; then the path of the newest "## Sessions" line
    WDG_B="$( [ "$label" = current ] && printf '%s' "$WT_BRANCH")" WDG_N="$WT_NOW" WDG_N1="$WT_NOW1" LC_ALL=C awk -v BINMODE=3 '
      function lastck(t,   i, k, n) { k = " \302\267 checkpoint: "; n = length(k); for (i = length(t) - n + 1; i > 0; i--) if (substr(t, i, n) == k) return i; return 0 }
      BEGIN { me = ENVIRON["WDG_B"]; now = ENVIRON["WDG_N"]; n1 = ENVIRON["WDG_N1"] }
      /^## / { cp = ($0 == "## Continue Point"); se = ($0 == "## Sessions"); br = ""; next }
      cp && /^### / { br = substr($0, 5); next }
      cp && /^- [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z/ { st = substr($0, 3, 20); if (st > n1) next
        c = (st > now) ? now : st; m = (me != "" && br == me); if (bs == "" || m > bm || (m == bm && c > bs)) { bs = c; bm = m; bb = br; bt = $0 } }
      se && /^- [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] \302\267 / { d = substr($0, 3, 10); if (d >= sd) { sd = d; sm = $0; while ((p = index(sm, " \302\267 ")) > 0) sm = substr(sm, p + 4) } }
      END { if (bs != "") { sub(/^- [^ ]+ \302\267 /, "", bt); p = lastck(bt); if (p) bt = substr(bt, 1, p - 1) }; print bs; print bb; print bt; print sm }' < "$RT/view.md" > "$RT/cp.txt" ||
      internal_error "reading the Continue Point failed"
    { IFS= read -r stamp; IFS= read -r cb; IFS= read -r n; IFS= read -r sm; } < "$RT/cp.txt" || :
    if [ "$label" = current ]; then
      [ -z "$stamp" ] || _wdg_stale "$WIKI_TOP" "$stamp"
      # a merge in progress left the record in conflict (git status: UU, AA and the like; when git
      # status failed, a conflict marker in the record)
      if _wdg_out wdg-status; then
        n="$(_wt_rel "$key")"
        while IFS= read -r -d '' f; do case "$f" in "DD $n"|"AU $n"|"UD $n"|"UA $n"|"DU $n"|"AA $n"|"UU $n") WDG_CONFLICT=true; break ;; esac; done < "$WDG_OUT"
      elif LC_ALL=C grep -q '^<<<<<<< ' "$file"; then WDG_CONFLICT=true; fi
    elif [ -n "$stamp" ] && [ "$flag" = A ]; then
      n="${wd:-$WIKI_TOP}"
      # shellcheck disable=SC2086
      _wdg_start wdg-commits "$n" log --no-merges --no-renames --name-only --format=%x01%ct -n 100 "refs/heads/$b" --not $BASE_REFS --
      [ -z "$wd" ] || _wdg_start wdg-status "$wd" --no-optional-locks status --porcelain=v1 -z --no-renames --untracked-files=normal
      _wdg_join
      _wdg_stale "${wd:--}" "$stamp"
    fi
    case "$where" in H) root="$WIKI_ROOT" ;; W) root="$wd${WIKI_PREFIX:+/${WIKI_PREFIX%/}}" ;; esac
    _wdg_summary "$root" "$sm"
    sm="$WDG_SUM"
  elif [ "$variant" = branch ] && [ "$WDG_IFREC" = true ] && { [ "$WDG_TASKBR" = false ] || [ "$WT_HOW" = none ]; }; then
    return 0
  elif [ "$WDG_TASKBR" = true ] && [ "$WT_HOW" = none ]; then
    _wdg_legacy
    IFS= read -r sm < "$RT/legacy.sum" || sm=""
    root="$WIKI_ROOT"
  elif [ "$WDG_GIT" = true ] && [ "$WDG_TASKBR" = false ]; then
    # work of the 0.19 kind may wait for its record: worth naming only where there is any summary or plan
    for f in "$WIKI_SUMMARIES_DIR"/*.md "$WIKI_ROOT/docs/second-brain/artifacts/plans"/*.md; do [ ! -f "$f" ] || { legacy=1; break; }; done
  fi
  # the newest handoff file of the worktree the record was read in: of any task, so labelled so
  if [ -n "$root" ] && [ ! -L "$root/.sumela" ] && [ ! -L "$root/.sumela/.handoff" ]; then
    for f in "$root/.sumela/.handoff"/latest-*.md; do
      [ -f "$f" ] && [ ! -L "$f" ] || continue
      if [ -z "$handoff" ] || [ "$f" -nt "$handoff" ]; then handoff="$f"; fi
    done
    [ -z "$handoff" ] || handoff=".sumela/.handoff/${handoff##*/}"
  fi
  # the other tasks (left out of --branch when the branch has a record)
  if [ "$variant" = full ] || [ "$label" = applies ] || [ -z "$key" ]; then
    WDG_K="$key" LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 != ENVIRON["WDG_K"]' < "$RT/own.sorted" > "$RT/others.tsv" || internal_error "reading the reader's tasks failed"
  else : > "$RT/others.tsv"; fi
  _wdg_counts "$RT/others.tsv" 6 > "$RT/others.n"
  WDG_KEY="$key" WDG_LB="$label" WDG_B="$b" WDG_CO="$WT_BRANCH" WDG_WH="$where" WDG_WT="$wd" WDG_FL="$flag" WDG_FILE="$file" WDG_REF="$ref" WDG_HM="$WDG_HOME" WDG_REL_="$([ -n "$key" ] && _wt_rel "$key")" WDG_NL="$note" WDG_NN="$noten" WDG_PL="$pnote" WDG_PN="$pnoten" WDG_TIE="$tie" \
    WDG_ME="${WTM_ME_RAW:-}" WDG_V="$RT/view.md" WDG_CP="$RT/cp.txt" WDG_ST="$WDG_STALE" WDG_SM="$sm" WDG_HO="$handoff" WDG_O="$RT/others.n" WDG_HOW="$WT_HOW" WDG_HN="$WT_HOW_N" WDG_L1="$WT_HOW_L1B" WDG_L2="$WT_HOW_L2" \
    WDG_LEG="$RT/legacy.txt" WDG_LEGP="$RT/legacy.plan" WDG_LP="$legacy" WDG_SRC4="${WT_SRCT4:-}" WDG_S="${WT_SRC:-}" WDG_DN="${WT_VIEW_DIFFN:-0}" WDG_DO="${WT_DIFFAT:-}" WDG_C7="$(_wt_days_ago 7)" WDG_TB="$WDG_TASKBR" WDG_GT="$WDG_GIT" \
    WDG_CAP="$2" WDG_RCAP="$WDG_RULES" WDG_CUTF="$RT/s.wip.cut" _wdg_awk "$_WDG_AWK_WORK" > "$RT/s.wip" || internal_error "rendering your work failed"
}
# _wdg_summary <root> <path>: WDG_SUM, the path a "## Sessions" line gives, when it is a regular file (no
# link) in the summaries directory of the worktree <root>, else "": the line is a record's text, and a path
# printed is a path read [R1-21 review: B10]
_wdg_summary() {
  local n d
  WDG_SUM=""
  [ -n "$1" ] || return 0
  case "$2" in "$WIKI_SUMMARIES_REL"/?*.md) n="${2#"$WIKI_SUMMARIES_REL"/}" ;; *) return 0 ;; esac
  case "$n" in */*) return 0 ;; esac
  case "$WIKI_SUMMARIES_REL" in /*|[A-Za-z]:/*) d="$WIKI_SUMMARIES_REL" ;; *) d="$1/$WIKI_SUMMARIES_REL" ;; esac
  if [ ! -L "$d" ] && wiki_regular_file "$d/$n"; then WDG_SUM="$2"; fi
}

# _wdg_counts <own.sorted rows> <max>: the first <max> rows as "<key> <status> <where> <worktree | the copy's
# name> <branch> <flag> <rules in force> <decisions in force> <superseded> <Continue Point stamp, branch,
# next> <title>", then "+<n>" for the rest; the entries read as the read view reads one copy (an ID struck in
# any line is struck). After the title, for a copy on a ref: "pull" when git pull brings it (the current
# branch on a remote), else that branch. A copy that is only on a ref here is read with one cat-file --batch; a
# pushed-only one is never read
_wdg_counts() {
  : > "$RT/cnt.raw"
  LC_ALL=C awk -v BINMODE=3 -F '\t' -v m="$2" 'NR <= m && ($3 == "L" || $3 == "B") { print $12 }' < "$1" > "$RT/cnt.in" || internal_error "reading the reader's tasks failed"
  if [ -s "$RT/cnt.in" ]; then
    wiki_git cat-file --batch < "$RT/cnt.in" > "$RT/cnt.cf" || internal_error "git cat-file failed (the reader's tasks)"
    LC_ALL=C tr '\000' '\001' < "$RT/cnt.cf" > "$RT/cnt.raw" || internal_error "reading the reader's tasks failed"
  fi
  WDG_RAW="$RT/cnt.raw" WDG_CO="$WT_BRANCH" _wdg_awk '
    function count(c,   j, id, q) { split("", F1); split("", S1); scan(c); for (j = 1; j <= NID[c]; j++) { id = IDS[c, j]; for (q = 1; q <= NCL[c, id]; q++) { if (ST[c, id, q]) S1[LT[c, id]]++; else F1[LT[c, id]]++ } } }
    BEGIN { FS = "\t"; entinit(); raw = ENVIRON["WDG_RAW"] }
    { if (NR > '"$2"') { more++; next }
      N[NR] = 0
      if ($3 == "L" || $3 == "B") { if (!more_(getline s < raw)) exit 1; if (s ~ / blob [0-9]+$/) { split(s, h, " "); need = h[3] + 1
          while (need > 0) { if (!more_(getline s < raw)) exit 1; need -= length(s) + 1; if (need > 0 || s != "") { sub(/\r$/, "", s); T[NR, ++N[NR]] = u8fix(s) } } } }
      else if ($3 != "R") { while ((getline s < $4) > 0) { sub(/\r$/, "", s); T[NR, ++N[NR]] = u8fix(s) }; close($4) }
      count(NR); w = ($5 == "-") ? $4 : $5; sub(/^refs\/(heads|remotes)\//, "", w)
      print $1 "\t" $2 "\t" $3 "\t" w "\t" $6 "\t" $7 "\t" F1["R"] + 0 "\t" F1["D"] + 0 "\t" S1["D"] + 0 "\t" $8 "\t" $9 "\t" $10 "\t" $11 "\t" (($3 == "L" || $3 == "B") ? heldby($4) : "") }
    END { if (more) print "+" more }' < "$1" || internal_error "reading the reader's tasks failed"
}

# The section's text. Every line that must be there (the label, where the record is, the rules or the line
# that says they continue, the lines without an ID, the Next line, the markers) is paid for first (REST);
# the lines after them take what is left, in their order, each list with its own marker (header: YOUR WORK).
_WDG_AWK_WORK='
function putl(s) { OUT[++NO] = s; USED += length(s) + 1 }
function putopt(s) { if (s == "") return 0; if (USED + length(s) + 1 + REST <= CAP) { putl(s); return 1 }; cut = 1; return 0 }
function home(p,   h) { h = ENVIRON["WDG_HM"]; return (h != "" && index(p, h "/") == 1) ? "~" substr(p, length(h) + 1) : p }
function tailcut(p, n) { p = cl(home(p)); if (length(p) <= n) return p; while (length(p) > n - 3) { k_ = index(substr(p, 2), "/"); if (!k_) return ell(p, n); p = substr(p, k_ + 1) } return "\342\200\246" p }
function lab(s) { return (s ~ /^worktree \//) ? "worktree " tailcut(substr(s, 10), 50) : ell(s, 60) }
function plural(n, w) { return n " " w (n == 1 ? "" : "s") }
function stru(s, n,   p, q) { if (length(s) <= n) return s; p = lasttilde(s); if (!p) return ell(s, n); q = "~~ \342\200\224 " substr(s, p + 7, 17); return ell(substr(s, 1, p - 1), n - length(q)) q }
function twice(id) { return " [" id " is in the record twice]" }
function headline(s,   t, h, by) { t = s; sub(/^- D[0-9]+ \302\267 [^ ]+ \302\267 /, "", t); by = ""
  if (t ~ /^user \302\267 /) sub(/^user \302\267 /, "", t); else if (t ~ /^agent \302\267 /) { sub(/^agent \302\267 /, "", t); by = " [agent]" }
  parse(s, "D"); h = (P_HOME != "" && P_HOME != "task" && P_HOME != "session") ? ARW P_HOME : ""; if (P_HOME != "") t = P_TXT
  h = ell(cl(h by), 60); return "- " idof(s) " " DOT " " ell(cl(t), 114 - length(idof(s)) - length(h)) h }
# where a digest --branch is run: the worktree as a word that can be pasted, "" when it has none
function dirword(p,   h) { h = home(p); if (h ~ /^~?[A-Za-z0-9_.\/:@%+=,-]+$/ && length(h) <= 120) return h; h = pasteq(p); return (length(h) <= 240) ? h : "" }
function refname(r) { sub(/^refs\/(heads|remotes)\//, "", r); return r }
# how a finished task is closed: where its copy is [R1-21 review 2: C3]
function closing(   q) { q = heldby(ENVIRON["WDG_REF"])
  return (wh == "H" ? ":" : wh == "W" ? " in its worktree:" : q == "pull" ? ": git pull, then" : " on " q ":") " task close " key }
# the label (1) and where the record is (2), in the form f: 1 whole, 2 the file by its path in the
# worktree, 3 without a path
function lbl(n, f,   p, br, wt, q, fl) {
  br = (b == "") ? "no branch yet" : "branch " ell(cl(b), 60); wt = tailcut(ENVIRON["WDG_WT"], f == 3 ? 40 : 90); fl = ENVIRON["WDG_FL"]
  if (n == 1) {
    if (fl == "F") p = br ", merged or gone: if finished, offer to close it" closing()
    else if (fl == "A") p = br (wh == "W" ? ", worktree " wt : wh == "L" ? ", no worktree" : "")
    else p = br (fl == "P" ? ", pushed, not in this clone" : "") (wh == "W" ? "; its record is in " wt : wh == "L" ? "; its record is on " ell(cl(refname(ENVIRON["WDG_REF"])), 40) : "")
    return "Applies when you work on " key " (" p ")" }
  if (wh == "H") return "Then read " rel " first"
  if (wh == "W") { p = cl(home(ENVIRON["WDG_FILE"])); if (f == 1 && length(p) <= 220) return "Then read " p " first"
    return (f == 3) ? "Then read its record in that worktree first" : "Then read, in that worktree, " rel " first" }
  q = ENVIRON["WDG_REF"]; sub(/^refs\//, "", q); q = pasteq(q ":" ENVIRON["WDG_REL_"])
  return (f < 3 && q != "" && length(q) <= 240) ? "Then read it first: git show " q : "Then read its record on " ell(cl(refname(ENVIRON["WDG_REF"])), 40) " first (task show --task " key " --copies names it)" }
BEGIN {
  entinit(); CAP = ENVIRON["WDG_CAP"] + 0; RCAP = ENVIRON["WDG_RCAP"] + 0; MD = " \342\200\224 "; SD = " " DOT " "; CUTF = ENVIRON["WDG_CUTF"]; cut = 0; REST = 0
  key = ENVIRON["WDG_KEY"]; lb = ENVIRON["WDG_LB"]; me = ENVIRON["WDG_ME"]; b = ENVIRON["WDG_B"]; wh = ENVIRON["WDG_WH"]
  no = 0; while (more_(getline s < ENVIRON["WDG_O"])) { if (substr(s, 1, 1) == "+") { omore = substr(s, 2) + 0; continue }; OR[++no] = s }
  ntot = no + omore; oo = ntot ? length(omark(ntot)) + 1 : 0
  sm = ENVIRON["WDG_SM"]; ho = ENVIRON["WDG_HO"]; lines_ = lastline()
  putl("# Your work")
  if (key == "") { none(); others(1); flush(); exit }
  # the record, as the read view gives it
  ln = 0; fm = 0; lt = ""; nr = 0; nd = 0; ns = 0; nl = 0; stray = 0; inc = 0
  while (more_(getline s < ENVIRON["WDG_V"])) { ln++
    if (ln == 1 && s == "---") { fm = 1; continue }
    if (fm) { if (s == "---") { fm = 0; continue }; k = s; sub(/:.*$/, "", k); v = s; if (index(v, ":")) sub(/^[^:]*:[ \t]*/, "", v); else v = ""; sub(/[ \t]+$/, "", v); if (!(k in F)) F[k] = v; continue }
    if (s ~ /^## /) { lt = letter(s); inc = 0; continue }
    if (lt == "R") {
      if (inc) { if (index(s, "-->")) inc = 0; continue }
      if (s ~ /^- R[0-9]+ \302\267 /) { R[++nr] = marked(cl(s)); RI[nr] = idof(s); C["R", RI[nr]]++; continue }
      if (s ~ /^- ~~R[0-9]+ \302\267 /) { if (match(s, /~~ \342\200\224 lifted [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/) && substr(s, RSTART + RLENGTH - 10, 10) >= ENVIRON["WDG_C7"]) X[++nl] = cl(s); continue }
      if (s ~ /^- ~~R[0-9]+([ ~]|$)/ || s ~ /^[ \t]*$/) continue
      if (s ~ /^[ \t]*<!--/) { if (!index(s, "-->")) inc = 1; continue }
      stray++; continue }
    if (lt == "D" && s ~ /^- D[0-9]+ \302\267 /) { D[++nd] = headline(s); DI[nd] = idof(s); C["D", DI[nd]]++; continue }
    if (lt == "D" && s ~ /^- ~~D[0-9]+/) ns++ }
  for (i = 1; i <= nr; i++) if (C["R", RI[i]] > 1) R[i] = R[i] twice(RI[i])
  for (i = 1; i <= nd; i++) if (C["D", DI[i]] > 1) D[i] = D[i] twice(DI[i])
  rel = cl(ENVIRON["WDG_REL_"]); if (length(rel) > 160) rel = (lb == "current") ? "its record (task show --task " key " names it)" : "\342\200\246/_tasks/" key ".md"
  st = ""; cb = ""; cn = ""; if ((getline st < ENVIRON["WDG_CP"]) > 0) { getline cb < ENVIRON["WDG_CP"]; getline cn < ENVIRON["WDG_CP"] }
  # what must follow the label
  rh = (nr == 0) ? (stray ? "Task Ground Rules: none with an ID" : "Task Ground Rules: none in force") : lb == "current" ? "Task Ground Rules (IN FORCE):" : "Task Ground Rules (they bind when you work on that task):"
  rs = stray ? "+" plural(stray, "line") " without an ID: read the record" : ""
  z = 0; for (i = 1; i <= nr; i++) z += length(R[i]) + 1
  # the old rules of this branch that no record holds: LFIX, their fixed lines; lw, what they want; lmin, their floor
  legacy_(); LFIX = 0; lw = 0; lmin = 0
  if (LGN) { if (!nr && !stray) rh = "Task Ground Rules: none in force in this record"
    limp = "Offer the user: task import-legacy " LQ " puts them into a record of their own, with --key " key " into this one (it proposes first)"
    LFIX = length(LHEAD) + 1 + length(limp) + 1 + (LPLAN == "" ? 0 : length(LPLAN) + 1)
    lw = (LZ > RCAP) ? RCAP : LZ; lmin = length(LMARK) + 123; if (lmin > lw) lmin = lw }
  owed = oo + (nd ? length(dmark(nd)) + 1 : 0)
  if (st != "") nh = "Next (" ((lb == "current" && cb == b) ? "" : ell(cl(cb), 40) SD) substr(st, 1, 16) "Z" (ENVIRON["WDG_ST"] == "1" ? SD "stale: the branch changed after it" : ENVIRON["WDG_ST"] == "?" ? SD "git could not say whether the branch changed after it" : "") "): "
  REST = length(rh) + 1 + (z > RCAP ? RCAP : z) + (rs == "" ? 0 : length(rs) + 1) + (st == "" ? 0 : length(nh) + 21) + owed + LFIX + lw
  if (lb == "current") { own = F["owner_key"]
    L1 = "Your current task " key ((me != "" && own != me) ? " (owner " (own == "" ? "none" : ell(cl(own), 40)) ", not you: do not continue it unless the user asks)" : "") MD "read " rel " before the first edit"; putl(L1) }
  else { for (f = 1; f < 3; f++) if (USED + length(lbl(1, f)) + length(lbl(2, f)) + 2 + REST <= CAP) break
    putl(lbl(1, f)); putl(lbl(2, f)) }
  # what the other copies say: on its branch as task show says it (TASK_SOURCE, TASK_COPIES); else that another
  # local copy differs, and that a pushed one is newer (never read, so no command opens it)
  tl = ""
  if (lb == "current") { src = ENVIRON["WDG_S"]; dn = ENVIRON["WDG_DN"] + 0; na = split(ENVIRON["WDG_DO"], at, "\t")
    if (src != "") tl = "source " lab(src) (ENVIRON["WDG_SRC4"] != "" ? ", an unmerged branch outside this branch'"'"'s line" : "")
    if (dn > 0) tl = tl (tl == "" ? "" : "; ") plural(dn, "difference") " on " lab(at[1]) (na > 1 ? " and " (na - 1) " more" : "") MD "task show --task " key " --copies" }
  else if (ENVIRON["WDG_NN"] + 0 > 0) tl = "another one differs, on " lab(cl(ENVIRON["WDG_NL"])) (ENVIRON["WDG_NN"] > 1 ? " and " (ENVIRON["WDG_NN"] - 1) " more" : "") (ENVIRON["WDG_TIE"] == "1" ? "" : MD "task show --task " key " --copies")
  if (tl != "") putopt("(copies: " tl ")")
  if (lb != "current" && ENVIRON["WDG_PN"] + 0 > 0) putopt("(a copy at least as new is on " lab(cl(ENVIRON["WDG_PL"])) (ENVIRON["WDG_PN"] > 1 ? " and " (ENVIRON["WDG_PN"] - 1) " more" : "") ", pushed, unauthenticated)")
  putopt("Title: " ell(cl(F["title"]), 80) SD ell(cl(F["status"]), 20))
  # the rules: whole lines up to the budget, else a line that says they continue
  putl(rh); REST -= length(rh) + 1 + (z > RCAP ? RCAP : z) + lw - lmin
  if (nr) { rc = CAP - USED - REST; if (rc > RCAP) rc = RCAP
    if (z <= rc) for (i = 1; i <= nr; i++) putl(R[i])
    else { cut = 1; z = 0; for (i = 1; i <= nr; i++) { m = cmark(nr - i); if (z + length(R[i]) + 1 + length(m) + 1 > rc) break; putl(R[i]); z += length(R[i]) + 1 }
      if (i == 1) { m = cmark(nr - 1) " (" RI[1] " above is cut)"; putl(ell(R[1], rc - length(m) - 2)); i = 2 } else m = cmark(nr - i + 1)
      putl(m) } }
  if (rs != "") { putl(rs); REST -= length(rs) + 1 }
  if (LGN) { putl(LHEAD); REST -= length(LHEAD) + 1 + lmin; rc = CAP - USED - REST; legput(rc > RCAP ? RCAP : rc)
    if (LPLAN != "") putl(LPLAN); putl(limp); REST -= LFIX - length(LHEAD) - 1 }
  if (st != "") { REST -= length(nh) + 21; left = CAP - USED - REST - length(nh) - 1; w = (left < 200) ? left : 200; if (w >= 20) putl(nh ell(cl(cn), w)); else cut = 1 }
  # lifted in the last 7 days: the reader may still have them in context
  if (nl) { h = "Lifted in the last 7 days (no longer binding):"; z = length(h) + 1; for (i = 1; i <= nl && i <= 3; i++) { X[i] = stru(X[i], 140); z += length(X[i]) + 1 }
    m = (nl > 3) ? "+" (nl - 3) " more" MD whole("--rules") : ""; if (m != "") z += length(m) + 1
    if (USED + REST + z <= CAP) { putl(h); for (i = 1; i <= nl && i <= 3; i++) putl(X[i]); if (m != "") putl(m) }
    else { putopt("+" plural(nl, "rule") " lifted in the last 7 days" MD whole("--rules")); cut = 1 } }
  REST = oo
  if (nd) { h = "Decisions in force" (ns ? " (+" ns " superseded)" : "") ":"; z = length(h) + 1; for (i = 1; i <= nd; i++) z += length(D[i]) + 1
    if (USED + oo + z <= CAP) { putl(h); for (i = 1; i <= nd; i++) putl(D[i]) }
    else { cut = 1; if (USED + oo + length(h) + 1 + length(D[1]) + 1 + length(dmark(nd)) + 1 <= CAP) { putl(h); for (i = 1; i <= nd; i++) { if (USED + oo + length(D[i]) + 1 + length(dmark(nd)) + 1 > CAP) break; putl(D[i]) }; putl(dmark(nd - i + 1)) }
      else putl(dmark(nd)) } }
  else if (ns) putopt("Decisions: none in force (+" ns " superseded)")
  putopt(lines_)
  others(0); flush() }
# mark(), and away from the branch of the task where that command writes to this record and no other; a
# finished task has no branch to run it on, so there the mark names no command
function marked(s,   m, c) { m = mark(s); if (lb == "current" || m == s) return m
  c = "; then task confirm " idof(s) "]"
  if (wh != "H" && ENVIRON["WDG_FL"] == "F" && substr(m, length(m) - length(c) + 1) == c) return substr(m, 1, length(m) - length(c)) "]"
  return substr(m, 1, length(m) - 1) (wh == "H" ? " --task " key : " on its branch") "]" }
# where the rest of the record is: the command on its branch; elsewhere the copy the label names, which is not
# the one task show reads there [R1-21 review 2: C1]
function whole(o) { return (lb == "current") ? "task show --task " key " " o : "in the record named above" }
function cmark(n) { return "continues" MD (n ? "+" plural(n, "rule") " in force" (lb == "current" ? ": " : ", ") : "") whole("--rules") }
function dmark(n) { return "[cut: +" plural(n, "decision") " in force" MD whole("--decisions") "]" }
function lastline(   l) { l = ""
  if (sm != "") l = "Last summary: " ell(cl(sm), 120)
  if (ho != "") l = l (l == "" ? "Newest handoff" : "; newest handoff") " (of any task): " ell(cl(ho), 90)
  return (l != "" && wh == "W") ? "In that worktree: " l : l }
function omark(n) { return "+" n " more open " (n == 1 ? "task" : "tasks") " of yours" MD "digest --wip" }
function others(first,   i, a, l, h, r, q) { if (!ntot) return
  h = (first ? "Open tasks of yours:" : "Other tasks of yours:")
  for (i = 1; i <= no; i++) { split(OR[i], a, "\t")
    if (a[3] == "R") l = a[1] SD "pushed copy only (" ell(cl(a[4]), 80) "), unauthenticated"
    else { l = a[1] SD ell(cl(a[2]), 12) SD plural(a[7] + 0, "rule") SD plural(a[8] + 0, "decision") SD
      q = (a[3] == "W") ? dirword(a[4]) : ""
      if (a[6] == "F") l = l "branch " ell(cl(a[5]), 50) " merged or gone: if finished, offer " closed(a[1], a[3], q, a[14])
      else if (a[3] == "W") { l = l (a[6] == "A" ? "digest --branch" : "task show --task " a[1]) " in " (q == "" ? "its worktree (git worktree list)" : q) }
      else { q = (a[3] == "H") ? "" : pasteq(a[4]); l = l "task show --task " a[1] ((q != "" && length(q) <= 120) ? " --copy " q : a[3] == "H" ? "" : " --copies") } }
    r = (ntot > i) ? length(omark(ntot - i)) + 1 : 0
    if (USED + (i == 1 ? length(h) + 1 : 0) + length(l) + 1 + r > CAP) break
    if (i == 1) putl(h); putl(l) }
  if (i <= ntot && ntot - i + 1 > 0) { cut = 1; if (USED + length(omark(ntot - i + 1)) + 1 <= CAP) putl(omark(ntot - i + 1)) } }
# legacy_(): the old ground rules of this branch, from the files of _wdg_legacy: LG[1..LGN], their bytes LZ, from the
# LKIND LP; LHEAD, their heading; LMARK, the line that says they continue; LPLAN, the plan that has some too; LQ,
# what import-legacy takes: the branch, when its name is one that command takes, else the file
function legacy_(   s, n, i) {
  n = 0; LKIND = ""; LP = ""; while (more_(getline s < ENVIRON["WDG_LEG"])) { if (LKIND == "") { LKIND = s; continue }; if (!n++) { LP = s; continue }; LG[n - 1] = s }
  LGN = n ? n - 1 : 0; LZ = 0; for (i = 1; i <= LGN; i++) LZ += length(LG[i]) + 1
  LQ = ENVIRON["WDG_CO"]; if (LQ ~ /^[A-Za-z0-9_@+][A-Za-z0-9._\/@+-]*$/ && length(LQ) <= 160) LQ = "--branch " LQ
  else { LQ = pasteq(LP); LQ = "--" (LKIND == "plan" ? "plan " : "summary ") ((LQ != "" && length(LQ) <= 200) ? LQ : "<that file>") }
  LHEAD = "Task Ground Rules of this branch, from its " (LKIND == "plan" ? "plan " : "newest session summary ") tailcut(LP, 120) " (IN FORCE until a record holds them):"
  LMARK = "continues" MD "read that " (LKIND == "plan" ? "plan" : "summary") "'"'"'s Task Ground Rules"
  LPLAN = ""; s = ""; getline s < ENVIRON["WDG_LEGP"]; if (s != "") LPLAN = "The plan " tailcut(s, 120) " has a \"## Task Ground Rules\" too: read it before the first edit" }
function legput(rc,   i, z) {
  if (LZ <= rc) { for (i = 1; i <= LGN; i++) putl(LG[i]); return }
  cut = 1; z = 0; for (i = 1; i <= LGN; i++) { if (z + length(LG[i]) + 1 + length(LMARK) + 1 > rc) break; putl(LG[i]); z += length(LG[i]) + 1 }
  if (i == 1) putl(ell(LG[1], rc - length(LMARK) - 2)); putl(LMARK) }
function none(   how, s, n, f, co, imp, rc) { how = ENVIRON["WDG_HOW"]; co = ell(cl(ENVIRON["WDG_CO"]), 60); REST = oo
  if (ENVIRON["WDG_GT"] != "true") { putl("No task records: not a git work tree"); return }
  if (ENVIRON["WDG_TB"] != "true") {
    if (how ~ /^many/) { putl("Several untracked records of yours are in this checkout: ask the user which, then task show --task <key> (task list --mine)"); return }
    if (me == "") putl("sumela.devKey is not set, so no task counts as yours (team key --detect, then team key --write <key>)")
    else putl("No task record of yours is open here (a new task: task new \"<title>\")")
    if (ENVIRON["WDG_LP"] != "") putl("Work begun before task records existed, if any is left: task list --legacy-pending" (me == "" ? "" : " --mine"))
    return }
  if (how == "many1" || how == "many2") { split(ENVIRON["WDG_HN"], f, "\t"); putl("Which task? " f[1] " open records fit the branch " co ": ask the user, then task show --task <key> (task list names them)"); return }
  if (how == "both" || how == "many1b") { s = ENVIRON["WDG_L1"] (how == "both" ? ", " ENVIRON["WDG_L2"] : ""); putl("Which task? Several of your records could be the one of " co ": " ell(cl(s), 240) MD "ask the user, then task show --task <key>"); return }
  n = split(ENVIRON["WDG_HN"], f, "\t")
  if (f[1] + 0 > 0) putl("The record of " co " is closed: " ell(cl(f[2]), 160) MD "task show --task " (f[1] == 1 ? f[3] : "<key>") " reads it")
  # the legacy ground rules of this branch (RT-11) [R1-21 review: B4]: with them, the import is the one way offered (task new refuses) [A-H1t]
  legacy_()
  if (f[1] + 0 > 0) ;
  else if (LGN) putl("No task record for " co " in this checkout" (ntot ? ": task attach --task <key> brings one of yours here" : ""))
  else putl("No task record for " co " in this checkout" (ntot ? ": task attach --task <key> brings one of yours here," : ":") " task new \"<title>\" creates one")
  imp = "Offer the user: task import-legacy " LQ " puts them into a task record (it proposes first)"
  if (LGN) {
    REST += length(imp) + 1
    putl(LHEAD)
    if (LPLAN != "") REST += length(LPLAN) + 1
    if (LKIND == "summary" && LP == sm) { sm = ""; lines_ = lastline() }          # named already [R1-21 review 2: C4]
    rc = CAP - USED - REST; legput(rc > RCAP ? RCAP : rc)
    REST = oo; if (LPLAN != "") putl(LPLAN); putl(imp) }
  else if (LPLAN != "") putl(LPLAN)
  putopt(lines_) }
function flush(   i) { for (i = 1; i <= NO; i++) print OUT[i]; if (cut) print "cut" > CUTF }
'

# --- The integrity of merged records ------------------------------------------------------------------------------

_wdg_int_magic="sumela-wiki digest integrity${WIKI_TAB}2"

# _wdg_int_load: $RT/int.rows (the cache's rows), WDG_IT (the commit whose history was listed last), WDG_IF
# (the first day looked at, or -), WDG_IW and WDG_IS (when and over which files the findings were judged),
# WDG_ISEED (true: the main worktree's file, this one has none). A cache that is absent, of another wiki
# path or in any row not of its shape leaves them empty (header).
_wdg_int_load() {
  local f h=""
  WDG_IT="" WDG_IF="" WDG_IW=0 WDG_IS="" WDG_ISEED=false
  : > "$RT/int.rows"
  _wtm_cache_dir || return 0
  _wtm_seed digest-integrity.tsv
  for f in "$WTM_GITPATH/digest-integrity.tsv" ${WTM_SEED:+"$WTM_SEED"}; do
    [ -z "$h" ] && wiki_regular_file "$f" || continue
    h="$(WDG_M="$_wdg_int_magic$WIKI_TAB$WIKI_TOP_REL$WIKI_TAB" WDG_O="$RT/int.rows" LC_ALL=C awk -v BINMODE=3 -F '\t' '
      function sha(s) { return s ~ /^[0-9a-f]+$/ && (length(s) == 40 || length(s) == 64) }
      NR == 1 { m = ENVIRON["WDG_M"]; if (index($0, m) != 1) { bad = 1; exit }; n = split(substr($0, length(m) + 1), h, "\t")
        if (n != 5 || !sha(h[1]) || h[2] !~ /^(-|[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9])$/ || h[3] !~ /^[0-9]+$/ || length(h[3]) > 12 || h[4] !~ /^[-a-z0-9=:, ]+$/ || h[5] !~ /^[0-9]+$/) { bad = 1; exit }
        next }
      $1 == "C" && NF == 2 && sha($2) { r[NR] = $0; next }
      $1 == "T" && NF == 3 && sha($2) && $3 ~ /^[01]$/ { r[NR] = $0; next }
      $1 == "I" && NF == 11 && sha($2) && $3 ~ /^[0-9a-f]+$/ && index($2, $3) == 1 && $4 ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[a-z0-9][a-z0-9-]*$/ && length($4) <= 60 && $5 ~ /^(lost|strike|by|home|dup|twice)$/ && $6 ~ /^[RDQN]$/ && $7 ~ /^[RDQN][0-9]+( [RDQN][0-9]+)*$/ && $10 ~ /^[01]$/ && $11 ~ /^[01]$/ { r[NR] = $0; next }
      { bad = 1; exit }
      END { if (bad || NR == 0 || NR - 1 != h[5] + 0) exit; for (i = 2; i <= NR; i++) print r[i] > ENVIRON["WDG_O"]; print h[1] " " h[2] " " h[3]; print h[4] }' < "$f")" || h=""
    [ -z "$h" ] || [ "$f" = "$WTM_GITPATH/digest-integrity.tsv" ] || WDG_ISEED=true
  done
  [ -n "$h" ] || return 0
  WDG_IS="${h#*"$WIKI_NL"}"; h="${h%%"$WIKI_NL"*}"
  WDG_IT="${h%% *}"; h="${h#* }"; WDG_IF="${h%% *}"; WDG_IW="${h#* }"
}

# _wdg_int_files: sets WDG_SIG, the size and mtime of each record the losses of HEAD's history name and of
# its archives
_wdg_int_files() {
  local k f out=""
  WDG_SIG=-
  set --
  while IFS= read -r k; do
    set -- "$@" "$WIKI_DIR/_tasks/$k.md"
    for f in "$WIKI_DIR/archive/tasks/$k"-*.md; do [ -f "$f" ] && set -- "$@" "$f"; done
  done <<EOF
$(LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 == "I" && $11 == 1 && !s[$4]++ { print $4 }' < "$RT/int.rows" | LC_ALL=C sort)
EOF
  [ $# -gt 0 ] && [ "$1" != "$WIKI_DIR/_tasks/.md" ] || return 0
  _wtm_stat_guess
  for k in "$WTM_STATFL" gnu bsd; do
    case "$k" in gnu) out="$(stat -c '%s:%Y %n' -- "$@" 2> /dev/null)" ;; bsd) out="$(stat -f '%z:%m %N' -- "$@" 2> /dev/null)" ;; esac
    [ -n "$out" ] && break
  done
  WDG_SIG="$(printf '%s\n' "$out" | LC_ALL=C sort | LC_ALL=C awk -v BINMODE=3 '{ p = index($0, " "); n = substr($0, p + 1); sub(/^.*\//, "", n); sub(/\.md$/, "", n); if (n ~ /^[a-z0-9-]+$/) s = s (s == "" ? "" : ",") n "=" substr($0, 1, p - 1) } END { print (s == "") ? "-" : s }')"
}

_wdg_int_start() {  # the merges since the commit listed last, asked with the other inputs
  WDG_INT=false
  [ -n "$WIKI_TOP_REL" ] && [ -n "$WDG_HEAD" ] || return 0
  if [ -s "$WTM_COMMON/shallow" ]; then WDG_INT=shallow; return 0; fi
  WDG_INT=true
  _wdg_int_load
  [ "$WDG_IT" != "$WDG_HEAD" ] || return 0
  if [ -n "$WDG_IT" ]; then
    _wdg_start wdg-merges "$WIKI_TOP" rev-list --merges --end-of-options "$WDG_IT..$WDG_HEAD"
  else
    WDG_IF="$(_wt_days_ago "$WDG_INT_DAYS")"
    _wdg_start wdg-merges "$WIKI_TOP" rev-list --merges "--since=${WDG_IF}T00:00:00Z" --end-of-options "$WDG_HEAD"
  fi
}

_wdg_int_failed() {  # the check could not run: said on the Health line, git's own message on stderr
  WDG_RECORDS="records: the check failed (task verify-merge --unrepaired)"
  : > "$RT/int.lines"
  LC_ALL=C grep -v '^sumela-wiki: digest failed to run' "$RT/int.err" >&2 || :
}
_wdg_int_merge() {  # <function> [<argument>...]: run with lib/wiki-task-merge.sh, in a run directory of its own ($RT0: this run's)
  ( mkdir -p "$RT/int" && RT0="$RT" && RT="$RT/int" || exit 1
    . "$WIKI_TOOL_DIR/lib/wiki-task-merge.sh" || exit 1
    "$@" ) 2> "$RT/int.err"
}
_wdg_int_filter() { wiki_task_merges %H < "$RT0/int.listed" > "$RT0/int.new"; }
_wdg_int_scan() {  # the merges of int.now checked: int.found, "I" rows, "T" for one that cannot be kept (a tab in its text), else "C"
  local k
  set --
  while IFS= read -r k; do set -- "$@" "$k"; done < "$RT0/int.now"
  _wtm_scan_run nowalk "$@"
  LC_ALL=C awk -v BINMODE=3 -F '\t' -v OFS='\t' 'FILENAME == ARGV[1] { split($0, h, " "); full[h[2]] = h[1]; next }
    FILENAME == ARGV[2] { if ($1 != "item" || !($2 in full)) next; m = full[$2]; if (NF != 9) { bad[m] = 1; next }; I[m] = I[m] "I" OFS m OFS $2 OFS $3 OFS $4 OFS $5 OFS $6 OFS $7 OFS $8 OFS $9 "\n"; next }
    FILENAME == ARGV[3] { in_[$2] = $3; next }
    { hi = ($1 in in_) ? in_[$1] : 0; if ($1 in bad) { print "T", $1, hi; next }
      if (!($1 in I)) { print "C", $1; next }
      n = split(I[$1], x, "\n"); for (i = 1; i < n; i++) print x[i], hi }' "$RT/v.log" "$RT/v.find" "$RT0/int.wait" "$RT0/int.now" > "$RT0/int.found"
}
_wdg_int_judge() {  # the findings in HEAD's history judged against this checkout's files: int.r2, the rows again
  LC_ALL=C awk -v BINMODE=3 -F '\t' -v OFS='\t' '$1 == "I" && $11 == 1 { print "item", $3, $4, $5, $6, $7, $8, $9 }' < "$RT0/int.rows" > "$RT/j.in"
  _wtm_judge "$RT/j.in" "$RT/j.out"
  LC_ALL=C awk -v BINMODE=3 -F '\t' -v OFS='\t' 'FILENAME == ARGV[1] { r[++n] = $NF; next } $1 == "I" && $11 == 1 { $10 = r[++k] } { print }' "$RT/j.out" "$RT0/int.rows" > "$RT0/int.r2"
}
_wdg_int_lines() {
  LC_ALL=C awk -v BINMODE=3 -F '\t' -v OFS='\t' '$1 == "I" && $11 == 1 { print "item", $3, $4, $5, $6, $7, $8, $9, $10 }' < "$RT0/int.rows" > "$RT/int.f"
  _wtm_findings "$RT/int.f" unrepaired > "$RT0/int.lines"
}

# _wdg_integrity: $RT/int.lines, the losses not repaired here, as task verify-merge --unrepaired
# prints them, and WDG_RECORDS, the Health line's words (header: INTEGRITY); it runs beside the
# other sections (_wdg_beside), so its files are its own: int.* and int/
_wdg_integrity() {
  local moved=false changed=false k n
  : > "$RT/int.lines"
  WDG_RECORDS="records: not checked"
  if [ "$WDG_INT" = shallow ]; then WDG_RECORDS="records: not checked (shallow clone)"; return 0; fi
  [ "$WDG_INT" = true ] || return 0
  if [ "$WDG_IT" != "$WDG_HEAD" ] || [ "$WDG_ISEED" = true ]; then
    moved=true changed=true
    : > "$RT/int.listed"
    if [ "$WDG_IT" != "$WDG_HEAD" ] && ! _wdg_hit wdg-merges > "$RT/int.listed" 2> "$RT/int.err"; then
      # the commit listed last is gone (rewritten and pruned): the first run's window again; what is known of
      # the merges stands
      WDG_IF="$(_wt_days_ago "$WDG_INT_DAYS")"
      wiki_git rev-list --merges "--since=${WDG_IF}T00:00:00Z" --end-of-options "$WDG_HEAD" > "$RT/int.listed" 2> "$RT/int.err" || { _wdg_int_failed; return 0; }
    fi
    # the listed merges not known yet, those that touched a record
    LC_ALL=C awk -v BINMODE=3 -F '\t' 'FILENAME == ARGV[1] { k[$2] = 1; next } !($1 in k)' "$RT/int.rows" "$RT/int.listed" > "$RT/int.l2" && mv -f -- "$RT/int.l2" "$RT/int.listed" || internal_error "reading the remembered merges failed"
    : > "$RT/int.new"
    if [ -s "$RT/int.listed" ]; then _wdg_int_merge _wdg_int_filter || { _wdg_int_failed; return 0; }; fi
    # what waits or was lost: is its merge in HEAD's history? A commit this clone no longer has goes
    if LC_ALL=C grep -q '^[TI]' "$RT/int.rows"; then
      LC_ALL=C awk -v BINMODE=3 -F '\t' '($1 == "T" || $1 == "I") && !s[$2]++ { print $2 }' < "$RT/int.rows" > "$RT/int.revs"
      { wiki_git cat-file --batch-check='%(objectname) %(objecttype)' < "$RT/int.revs" > "$RT/int.chk" &&
          LC_ALL=C awk -v BINMODE=3 '$2 == "commit" { print $1 }' < "$RT/int.chk" > "$RT/int.have" &&
          { cat "$RT/int.have"; echo "^$WDG_HEAD"; } > "$RT/int.revs" && wiki_git rev-list --stdin < "$RT/int.revs" > "$RT/int.out"; } 2> "$RT/int.err" || { _wdg_int_failed; return 0; }
      LC_ALL=C awk -v BINMODE=3 -F '\t' -v OFS='\t' 'FILENAME == ARGV[1] { have[$1] = 1; next } FILENAME == ARGV[2] { out[$1] = 1; next }
        $1 == "C" { print; next } !($2 in have) { next } { h = ($2 in out) ? 0 : 1; if ($1 == "T") $3 = h; else $11 = h; print }' "$RT/int.have" "$RT/int.out" "$RT/int.rows" > "$RT/int.r2" &&
        mv -f -- "$RT/int.r2" "$RT/int.rows" || internal_error "reading the remembered merges failed"
    fi
    { LC_ALL=C sed "s/^/T$WIKI_TAB/; s/\$/${WIKI_TAB}1/" "$RT/int.new"; cat "$RT/int.rows"; } > "$RT/int.r2" && mv -f -- "$RT/int.r2" "$RT/int.rows" || internal_error "reading the remembered merges failed"
  fi
  # the merges to check now: those of HEAD's history first, the newest first; the others wait
  LC_ALL=C grep "^T" "$RT/int.rows" > "$RT/int.wait"
  if [ -s "$RT/int.wait" ]; then
    changed=true
    { LC_ALL=C awk -v BINMODE=3 -F '\t' '$3 == 1 { print $2 }' < "$RT/int.wait"; LC_ALL=C awk -v BINMODE=3 -F '\t' '$3 != 1 { print $2 }' < "$RT/int.wait"; } | sed "${WDG_INT_MAX}q" > "$RT/int.now"
    _wdg_int_merge _wdg_int_scan || { _wdg_int_failed; return 0; }
    { LC_ALL=C grep "^[TI]" "$RT/int.found"; LC_ALL=C awk -v BINMODE=3 -F '\t' 'FILENAME == ARGV[1] { d[$1] = 1; next } $1 != "C" && !($1 == "T" && ($2 in d))' "$RT/int.now" "$RT/int.rows"
      { LC_ALL=C grep "^C" "$RT/int.found"; LC_ALL=C grep "^C" "$RT/int.rows"; } | sed "${WDG_INT_KEEP}q"; } > "$RT/int.r2"
    mv -f -- "$RT/int.r2" "$RT/int.rows" || internal_error "reading the merges' findings failed"
  fi
  WDG_SIG=-
  if LC_ALL=C grep -q "^I.*${WIKI_TAB}1\$" "$RT/int.rows"; then
    _wdg_int_files
    if [ "$changed" = true ] || [ "$WDG_SIG" != "$WDG_IS" ] || ! printf '%s\n' "$WDG_SIG" | WDG_W="$WDG_IW" LC_ALL=C awk -v BINMODE=3 '{ n = split($0, a, ","); for (i = 1; i <= n; i++) { t = a[i]; sub(/^.*:/, "", t); if (t + 0 >= ENVIRON["WDG_W"] - 1) exit 1 } }'; then
      changed=true
      _wdg_int_merge _wdg_int_judge && mv -f -- "$RT/int.r2" "$RT/int.rows" || { _wdg_int_failed; return 0; }
    fi
    _wdg_int_merge _wdg_int_lines || { _wdg_int_failed; return 0; }
  fi
  if [ "$changed" = true ] && _wtm_cache_dir; then
    { printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$_wdg_int_magic" "$WIKI_TOP_REL" "$WDG_HEAD" "${WDG_IF:--}" "$WTM_EPOCH" "$WDG_SIG" "$(LC_ALL=C awk -v BINMODE=3 'END { print NR }' < "$RT/int.rows")"; cat "$RT/int.rows"; } |
      write_lf "$WTM_GITPATH/digest-integrity.tsv" 2> /dev/null || :
  fi
  n="$(LC_ALL=C awk -v BINMODE=3 'END { print NR }' < "$RT/int.lines")"
  k="$(LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 == "T" && $3 == 1 { n++ } END { print n + 0 }' < "$RT/int.rows")"
  # never "ok" while a loss or a merge not checked is known
  WDG_RECORDS="records ok"
  if [ "$n" -gt 0 ]; then WDG_RECORDS="records: $n not repaired"; elif [ "$k" -gt 0 ]; then WDG_RECORDS="records:"; fi
  if [ "$k" -gt 0 ]; then WDG_RECORDS="$WDG_RECORDS$( [ "$n" = 0 ] || printf ,) $k merge$([ "$k" = 1 ] || printf s) not checked yet"; fi
  _wdg_int_since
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
  local last=- lint="lint not run" short="" f l pages=0 specs=0 plans=0 sums=0 a n art="$WIKI_ROOT/docs/second-brain/artifacts"
  while IFS="$WIKI_TAB" read -r n a; do [ "$n" = lint ] && last="$a"; done < "$RT/pages.tsv"
  [ "$last" != - ] || last=never
  # the last run of lint over the whole wiki (lib/wiki-lint.sh: THE LAST RUN)
  if [ "$WDG_GIT" = true ] && _wtm_cache_dir && wiki_regular_file "$WTM_GITPATH/lint-last.tsv"; then
    l="$(_wdg_awk 'BEGIN { FS = "\t" } NR == 1 { sub(/\r$/, "") }
      NR == 1 && NF == 6 && $1 == "sumela-lint" && $2 == "1" && $3 ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z$/ && $4 ~ /^[0-9]+$/ && $6 ~ /^lint: ./ { d = " " substr($3, 1, 10); r = "lint " ell(cl(substr($6, 7)), 80) d; q = "lint " ($4 + 0) " finding" ($4 + 0 == 1 ? "" : "s") d }
      END { if (NR == 1 && r != "") { print r; print q } }' < "$WTM_GITPATH/lint-last.tsv")" || l=""
    if [ -n "$l" ]; then lint="${l%%"$WIKI_NL"*}" short="${l#*"$WIKI_NL"}"; fi
  fi
  for f in "$WIKI_DIR"/*.md "$WIKI_DIR"/*/*.md; do
    [ -f "$f" ] || continue
    case "${f#"$WIKI_DIR"/}" in _*|archive/*|session-summaries/*) continue ;; esac
    pages=$((pages + 1))
  done
  for f in "$art/specs/"*.md; do [ -f "$f" ] && specs=$((specs + 1)); done
  for f in "$art/plans/"*.md; do [ -f "$f" ] && plans=$((plans + 1)); done
  for f in "$WIKI_SUMMARIES_DIR/"*.md; do [ -f "$f" ] && sums=$((sums + 1)); done
  # what does not fit goes from the end: the counts, the log's lint entry, the codes of the lint summary
  if [ -z "$short" ] && [ "$last" = never ]; then last=""; else last="; last lint entry $last"; fi
  WDG_1="Health: $WDG_RECORDS" WDG_2="; $lint" WDG_S="; ${short:-$lint}" WDG_3="$last" WDG_4="; pages $pages, specs $specs, plans $plans, summaries $sums" LC_ALL=C awk -v BINMODE=3 'BEGIN {
    l = ENVIRON["WDG_1"]; x = ENVIRON["WDG_2"]; if (length(l) + length(x) > 119) x = ENVIRON["WDG_S"]; if (length(l) + length(x) <= 119) l = l x
    for (i = 3; i <= 4; i++) { x = ENVIRON["WDG_" i]; if (length(l) + length(x) > 119) break; l = l x }
    print substr(l, 1, 119) }' > "$RT/s.health" || internal_error "rendering the health line failed"
}

# --- Section 2: notices ---------------------------------------------------------------------------------------------

_wdg_band() {  # <count>: its size band (header: NOTICES)
  local b=0 t
  for t in 1 5 10 25 50 100; do [ "$1" -ge "$t" ] && b="$t"; done
  printf '%s' "$b"
}
_wdg_note() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" >> "$RT/notes"; }   # <code> <band | ! (every run)> <text>

_wdg_steps() {  # the pending developer steps of the installed release (scripts/sumela-migrate.sh: select_steps)
  local ver="" log=/dev/null win=0
  if wiki_regular_file "$WIKI_ROOT/.sumela/VERSION"; then IFS= read -r ver < "$WIKI_ROOT/.sumela/VERSION" || :; fi
  ver="${ver%$'\r'}"; ver="${ver#$'\357\273\277'}"
  case "$ver" in [0-9]*.[0-9]*.[0-9]*) ;; *) return 0 ;; esac
  case "$ver" in *[!0-9.]*) return 0 ;; esac
  set --
  for f in "$WIKI_ROOT/scripts/sumela-migrations/"[0-9]*.md; do wiki_regular_file "$f" && set -- "$@" "$f"; done
  [ $# -gt 0 ] || return 0
  [ "$WIKI_STATE_DIR" = - ] || ! wiki_regular_file "$WIKI_STATE_DIR/migrations.log" || log="$WIKI_STATE_DIR/migrations.log"
  # "#@ platform: windows" in a step: only Windows (Git Bash) has it to do. $OSTYPE says so without a process
  case "${OSTYPE:-$(uname -s 2>/dev/null)}" in msys*|cygwin*|MINGW*|MSYS*|CYGWIN*) win=1 ;; esac
  n="$(WDG_VER="$ver" WDG_WIN="$win" LC_ALL=C awk -v BINMODE=3 '
    function vk(v,   a) { split(v, a, "."); return sprintf("%05d%05d%05d", a[1], a[2], a[3]) }
    function close_() { if (id != "" && scope == "developer" && !(plat && ENVIRON["WDG_WIN"] != "1") && vk(v) <= top && !(until != "" && vk(until) <= top)) { s = st[id]; if (s == "" || s == "rolled-back") n++ } }
    BEGIN { top = vk(ENVIRON["WDG_VER"]) }
    { sub(/\r$/, "") }
    FILENAME == ARGV[1] { if (split($0, f, "\t") >= 2) st[f[1]] = f[2]; next }
    FNR == 1 { v = FILENAME; sub(/^.*\//, "", v); sub(/\.md$/, "", v); inb = 0 }
    $0 == "```sumela-step" { inb = 1; id = ""; scope = ""; until = ""; plat = 0; next }
    inb && /^```/ { close_(); inb = 0; next }
    inb && $0 == "#@ platform: windows" { plat = 1 }
    inb && /^id: / { id = substr($0, 5) } inb && /^scope: / { scope = substr($0, 8) } inb && /^until: / { until = substr($0, 8) }
    END { print n + 0 }' "$log" "$@")" || return 0
  if [ "${n:-0}" -gt 0 ]; then _wdg_note steps "$ver:$(_wdg_band "$n")" "SumelaOS $ver: $n setup step$([ "$n" = 1 ] || printf s) for you $MDASH_ I can walk you through them (scripts/sumela-migrate.sh plan)"; else _wdg_note steps 0 ""; fi
}

_wdg_wn() {  # <code>: 0 when the helpers left such a notice
  local l
  while IFS= read -r l; do case "$l" in "$1$WIKI_TAB"*) return 0 ;; esac; done < "$RT/wn"
  return 1
}
_wdg_notices() {
  local n f k stem slug l c t legacy=false
  : > "$RT/notes"; : > "$RT/shown"
  if [ "$WDG_GIT" = true ]; then _wtm_state_dir; else WIKI_STATE_DIR=-; fi
  # the losses, those of the task shown first
  while IFS= read -r l; do case "$l" in "record ${WDG_MAIN:-*} "*) _wdg_note loss ! "$l" ;; esac; done < "$RT/int.lines"
  while IFS= read -r l; do case "$l" in "record ${WDG_MAIN:-*} "*) ;; *) _wdg_note loss ! "$l" ;; esac; done < "$RT/int.lines"
  # the record shown, in conflict (a merge not finished: --resolve joins its two sides) or with an ID twice
  # (--repair), once [R1-21 review: A12]
  if [ -n "$WDG_MAIN" ]; then
    if [ "$WDG_CONFLICT" = true ]; then _wdg_note dup ! "record $WDG_MAIN is in conflict, a merge is not finished: before anything else, task merge --resolve --task $WDG_MAIN"
    elif _wdg_wn task-dup; then _wdg_note dup ! "record $WDG_MAIN holds an ID twice $MDASH_ task merge --repair $WDG_MAIN$WDG_THERE"; fi
  fi
  if [ -n "${WDG_W01:-}" ]; then
    k=3000; while [ "$WDG_W01" -gt $((k * 2)) ]; do k=$((k * 2)); done
    _wdg_note w01 "$k" "active-project-context.md is $WDG_W01 B, over its 3,000 B budget (W01): revise it in place"
  else _wdg_note w01 0 ""; fi
  f=""; _wdg_steps
  # IDs a merge renumbered in the last 14 days, in the records read above
  if [ -n "$WDG_MAIN" ]; then
    WDG_C="$WTM_C14" WDG_K="$WDG_MAIN" LC_ALL=C awk -v BINMODE=3 '/^## / { on = ($0 == "## Close-out"); next }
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
  if [ $# -gt 0 ]; then n="$(LC_ALL=C grep -l "^status: pending" -- "$@" | LC_ALL=C awk -v BINMODE=3 'END { print NR }')"; fi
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
$(LC_ALL=C awk -v BINMODE=3 '{ l = tolower($0); gsub(/[\001-\057\072-\140\173-\177]+/, "-", l); sub(/^-+/, "", l); sub(/-+$/, "", l); print l "" }' < "$RT/raw")
EOF
  fi
  _wdg_note raw "$(_wdg_band "$n")" "$n raw source$([ "$n" = 1 ] || printf s) without a summary page $MDASH_ offer to ingest (never automatic)"
  if [ "$WDG_GIT" = true ]; then
    if [ -n "$WIKI_BASES_SKIPPED" ]; then _wdg_note bases "$WIKI_BASES_SKIPPED" "sumela.baseRefs names what is no branch here $MDASH_ bases --show"; else _wdg_note bases 0 ""; fi
    if [ "$BASE_SOURCE" = fallback ]; then _wdg_note offer-bases 1 "sumela.baseRefs is not set; $(_wtm_say 40 "$(_wiki_bases_short "$HEAD_BASE")") is assumed $MDASH_ offer bases --detect"; fi
    [ -n "$WTM_ME" ] || _wdg_note offer-key 1 "sumela.devKey is $([ -z "$WTM_ME_RAW" ] && printf 'not set' || printf 'no valid key'), so no task counts as yours $MDASH_ offer team key --detect"
  fi
  l=/dev/null
  [ "$WIKI_STATE_DIR" = - ] || ! wiki_regular_file "$WIKI_STATE_DIR/digest-notices" || l="$WIKI_STATE_DIR/digest-notices"
  WDG_ST="$l" WDG_SH="$RT/shown" WDG_NOW="$WT_NOW" WDG_CUTF="$RT/s.notices.cut" _wdg_awk '
    BEGIN { FS = "\t"; MD = " \342\200\224 "; CAP = 380; TAIL = 34          # "+<n> more, in the next sessions"
      while (more_(getline s < ENVIRON["WDG_ST"])) { if (split(s, a, "\t") != 3) continue; seen[a[1] SUBSEP a[2]] = 1; OS[++no] = s; OC[no] = a[1] } }
    { if ($2 == "0") { zero[$1] = 1; next }
      if ($2 != "!" && (($1 SUBSEP $2) in seen)) next
      if ($1 == "loss") { LO[++nl] = "- " ell(cl($3), 200); next }
      C[++n] = $1; B[n] = $2; X[n] = "- " ell(cl($3), 170) }
    function put(s) { OUT[++nout] = s; used += length(s) + 1 }
    END {
      used = 10; fix = "  repair: task merge --repair <key>"
      if (nl) { lines = 0
        z = length(fix) + 1; for (i = 1; i <= nl; i++) z += length(LO[i]) + 1
        if (z <= CAP - used - TAIL && nl <= 6) { for (i = 1; i <= nl; i++) put(LO[i]) }
        else { more = " more losses" MD "all of them: task verify-merge --unrepaired"
          for (i = 1; i <= nl && i <= 5; i++) { if (used + length(LO[i]) + 1 + length(fix) + 1 + length(more) + 10 + TAIL > CAP) break; put(LO[i]) }
          put("+" (nl - i + 1) more); cut = 1 }
        lines = nout; put(fix) }
      for (i = 1; i <= n; i++) { r = (i < n) ? TAIL : 0
        if (lines >= 6 || used + length(X[i]) + 1 + r > CAP) break
        put(X[i]); lines++; if (B[i] != "!") { print C[i] "\t" B[i] "\t" ENVIRON["WDG_NOW"] > ENVIRON["WDG_SH"] } }
      if (i <= n) { put("+" (n - i + 1) " more, in the next sessions"); cut = 1 }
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
  why="$(WDG_P="$parts" WDG_CAPS="$WDG_SECTIONS" WDG_RT="$RT" LC_ALL=C awk -v BINMODE=3 -v total="$total" 'BEGIN {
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
  _wiki_cat "$RT/digest.body"
}

_wdg_copy() {  # .sumela/.wiki/digest.md; a copy that cannot be written is said on stderr and is no failure
  ! cmp -s "$RT/digest.body" "$WIKI_STATE/digest.md" 2> /dev/null || return 0
  wiki_state_mkdir && write_lf "$WIKI_STATE/digest.md" < "$RT/digest.body" || :
}

# _wdg_sweep: the temporary directories of runs killed outright (SIGKILL, a power cut: no trap runs), once
# they are over a day old; this user's own, never a link, and only with wiki_rt's mark in it: a name alone
# (sumela-wiki.backup) proves nothing. After the page is out, and with no process while there is none
_wdg_sweep() {
  local d l
  for d in "${TMPDIR:-/tmp}"/sumela-wiki.??????; do
    if [ "$d" = "$RT" ] || [ -L "$d" ] || [ ! -d "$d" ] || [ ! -O "$d" ] || ! wiki_regular_file "$d/.sumela-wiki-run"; then continue; fi
    IFS= read -r l < "$d/.sumela-wiki-run" && [ "$l" = "$WIKI_RT_MARK" ] || continue
    find "$d" -prune -type d -mtime +1 -exec rm -rf -- {} + 2> /dev/null
  done
  return 0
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
    function dirword(p,   h) { h = home(p); if (h ~ /^~?[A-Za-z0-9_.\/:@%+=,-]+$/ && length(h) <= 200) return h; h = pasteq(p); return (length(h) <= 220) ? h : "" }
    BEGIN { SD = " \302\267 "; MD = " \342\200\224 "; CAP = ENVIRON["WDG_CAP"] + 0; print "# Your open tasks (newest first)"; used = 34
      while (more_(getline s < ENVIRON["WDG_O"])) { if (substr(s, 1, 1) == "+") { more = substr(s, 2) + 0; continue }; R[++n] = s }
      if (n == 0) print (ENVIRON["WDG_ME"] == "") ? "sumela.devKey is not set, so no task counts as yours (team key --detect)" : "none (task new \"<title>\" creates one)"
      for (i = 1; i <= n; i++) { split(R[i], a, "\t"); l = a[1] SD ell(cl(a[2]), 12) SD ell(cl(a[13]), 80) "\n  "
        if (a[3] == "R") l = a[1] SD "pushed copy only (" ell(cl(a[4]), 80) "), unauthenticated"
        else { l = l plural(a[7] + 0, "rule") SD plural(a[8] + 0, "decision") (a[9] > 0 ? " (+" a[9] " superseded)" : "") SD
          if (a[3] == "H") l = l "in this checkout"
          else if (a[3] == "W") { q = dirword(a[4]); l = l (a[6] == "A" ? "digest --branch" : "task show --task " a[1]) " in " (q == "" ? "its worktree (git worktree list)" : q) }
          else { q = pasteq(a[4]); l = l "on " ell(cl(a[4]), 80) ", no worktree: task show --task " a[1] (q != "" && length(q) <= 120 ? " --copy " q : " --copies") }
          if (a[6] == "F") l = l "\n  branch " ell(cl(a[5]), 60) " merged or gone: if finished, offer " closed(a[1], a[3], a[3] == "W" ? dirword(a[4]) : "", a[14])
          if (a[10] != "-" && a[10] != "") l = l "\n  next (" ell(cl(a[11]), 40) SD substr(a[10], 1, 16) "Z): " ell(cl(a[12]), 120) }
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
tool: $(WDG_T="$t" _wdg_awk 'BEGIN { t = pasteq(ENVIRON["WDG_T"]); print (t == "" || length(t) > 1000) ? wiki_cut(cl(ENVIRON["WDG_T"]), 1000) : t }')
1. The line for your shell tool (never bash from PowerShell: it may be WSL):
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
      --branch|--wip|--team|--fallback|--integrity|--legacy) [ "$mode" = full ] || usage_error "$_wdg_usage"; mode="${a#--}" ;;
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
    case "$WDG_RECORDS" in *failed*) return 1 ;; esac
    if [ -n "${SUMELA_DIGEST_INT_OUT:-}" ]; then { printf '%s\n' "$WDG_RECORDS"; cat "$RT/int.lines"; echo --; } > "$SUMELA_DIGEST_INT_OUT" || return 1; fi
    return 0
  fi
  if [ "$mode" = legacy ]; then
    _wdg_join
    if [ "$WDG_TASKBR" = true ] && _wdg_pick; then _wdg_legacy_unheld "$WT_FILE"; fi
    [ -z "${SUMELA_DIGEST_INT_OUT:-}" ] || { cat "$RT/legacy.txt"; echo --; } > "$SUMELA_DIGEST_INT_OUT" || return 1
    return 0
  fi
  if [ "$mode" = branch ] && [ "$WDG_IFREC" = true ] && [ "$WDG_TASKBR" = false ]; then
    # a clone without a base: only a record with a block for this branch
    _wdg_join
    if [ "$WDG_ONBR" = false ] || ! _wdg_pick || [ "$WT_HOW" != 1 ]; then return 0; fi
  fi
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
      _wdg_copy; _wdg_remember; _wdg_sweep ;;
  esac
  return 0
}
