# shellcheck shell=bash
# -----------------------------------------------------------------------------
# lib/wiki-task.sh - sumela-wiki.sh task (R1-19): task records, the one durable home of a task's
# ground rules and decisions across every session and branch of the task [D-U4]. Sourced by the
# dispatcher. Twin: lib/wiki-task.ps1 (show and list in full, byte for byte; every command that
# writes runs this file through Git Bash). Keep it bash 3.2 compatible; every awk, sed, sort or
# cut that compares or cuts text runs under LC_ALL=C.
#
# THE RECORD. <wiki>/_tasks/<key>.md, <key> = <YYYY-MM-DD>-<slug> (lowercase a-z, 0-9 and -).
# Its text starts from docs/second-brain/template/wiki/task.md.template, which this file also
# carries (_wt_template): the template directory can be missing from an install (deleted after
# setup, or a partial manual copy), and a record's format is a contract every reader parses, so a
# local edit of the template must not change what `task new` writes. tests/test_wiki_tasks.sh
# holds the two texts equal.
#   Frontmatter: type: task, task, title, owner (git user.name), owner_key (the developer key),
#   status: active|paused|done|abandoned, created (UTC), spec, plan. A key read twice counts once,
#   the first time; a write refuses a record whose frontmatter repeats a key (exit 3). No
#   updated: and no branches: line [RT-06]; both are derived:
#     updated   the newest structural stamp: created, each entry's date, each strike's date,
#               each Continue Point and Close-out stamp (a date reads as <date>T00:00:00Z); a
#               stamp later than now plus one day is ignored (the read view names the copy in a
#               notice)
#     branches  the ### headings under ## Continue Point
#   Sections: ## Task Ground Rules (R<n>), ## Task Decisions (D<n>), ## Open Questions (Q<n>),
#   ## Agent Notes (N<n>), ## Continue Point, ## Sessions, ## Close-out. "·" is U+00B7, "—" U+2014,
#   "→" U+2192:
#     - R3 · 2026-10-14 · user · <constraint> — <reason>
#     - D2 · 2026-10-15 · agent · <decision> — <rationale> → <home>
#     - R1 · 2026-10-14 · user · <text> (from <key> R4)                       (carried by new --from)
#     - D1 · 2026-10-14 · user · <text> (from <key> D2) → <home>
#     - ~~R1 · 2026-10-14 · user · <text>~~ — lifted 2026-10-16: <why>
#     - ~~D1 · ... → task~~ — superseded by D2 (2026-10-15): <why>
#     - ~~Q1 · ...~~ — resolved <date>: <answer>          - ~~N1 · ...~~ — pruned <date>: <why>
#     ### <branch>                                        (one block per branch, sorted, blank-separated)
#     - <UTC> · <next, at most 200 B> · checkpoint: <plan> [CHECKPOINT <date>] | -
#     - <date> · <branch | detached> · <summary path>     (## Sessions)
#     - <UTC> · done|abandoned|reopened · promoted: <ids|-> · retired: <ids|-> · carried: <ids|->
#   <by> (the third field, by position) is user (the user stated or confirmed it) or agent
#   (inferred: an agent rule prints as unconfirmed and binds only after task confirm, or a --by
#   user restatement, which rewrite that field to user in place) [RQ-10]. A decision's home is
#   the text after its last " → " when that text is a home: task | AD-<n> | AD candidate
#   (deferred) | AD declined (<date>) | wiki candidate (deferred) | IMP-<id> | session. A strike
#   keeps the full entry text [RT-14]. Nothing is ever deleted (below).
#
# THE READ VIEW (show, new --from, attach's copy) [R1-19 review]. A task's entries can live in
# several copies: this checkout, other worktrees, the bases and every ref merged into no base
# (R1-17's readers with --all). A reader takes one copy as the skeleton (this checkout's when it
# has one, else the newest by derived updated, ties in the readers' order) and the UNION of the
# copies of the same task (same created and owner_key; a copy of another task with the same key
# is left out, with a notice) keyed by ID (_WT_AWK_UNION; the PowerShell twin mirrors it):
#   - one ID, one identity (the entry text: strike, a renumbering suffix, the ID, <by> and a
#     decision's home aside) is one entry: struck when any line strikes it (also two lines of one
#     copy, as a host UI's "accept both" leaves them), else the user's line over the agent's, a
#     promoted home over task; an ID with two identities prints both; IDs only in other copies
#     follow the skeleton's entries of their section;
#   - a Continue Point block per branch, each with the newest stamp's line; Sessions and
#     Close-out lines the skeleton lacks follow its own.
#   Notices (stderr, never cut): an ID with two identities, an ID twice in one copy (both name
#   task merge --repair <key>), a home that differs between copies, a copy left out, a future
#   stamp. When the copies agree, the view is the skeleton's text as it is. A write edits only
#   this checkout's copy.
#
# WHICH RECORD [RQ-07][RT-07]. Every command takes --task <key>; skills pass it once the key is
# known. Without it, from the records of THIS checkout (the -C one):
#   1. the active or paused record whose Continue Point has a block for the current branch;
#   1b. else, on a task branch (a branch that is not a base: bases --show), the one active or
#      paused record of mine that changed in <HEAD's base>...HEAD (a branch stacked on another
#      task branch): the first write attaches this branch's block and says so;
#   2. else, on a task branch, the one untracked, active or paused record of mine with no
#      Continue Point block (made before a branch existed): the first write attaches it;
#   3. else, on a base checkout, a detached HEAD, or in a clone with no base at all, the one
#      untracked, active or paused record of mine.
#   "Mine": owner_key equals git config --local sumela.devKey. Anything else exits 3 and lists the
#   candidates on stderr, "  <key> · <status> · <branches|-> · <updated>", newest first, at most 20
#   (then "+N more — task list --mine"), "(none)" when there is none: the records with a block for
#   this branch (any status), the untracked active or paused ones, and my active or paused ones. A
#   done or abandoned record is reopened only through --task. A write never guesses and never
#   creates a record silently. With --task, a write goes to the record in this checkout: when it
#   is elsewhere only, the write refuses and names task attach. Any write on a task branch adds
#   that branch's Continue Point block when the record has none (auto-attach), except close.
#
# COMMANDS (the global -C <dir> goes before `task`: the dispatcher anchors before this module
# runs, and -C after `task` is a usage error; -- ends the options, for a text that starts with "-").
# Writes print what they changed on stdout; notices go to stderr.
#   new "<title>" [--spec P] [--plan P] [--from <key> [--except <ids>]] [--key <key>]
#       Creates the record in this checkout, untracked. Needs sumela.devKey (exit 3 otherwise:
#       the line names the fix). The key is today's UTC date and a slug of the title: Latin letters
#       folded through fold-latin.tsv, ASCII lowercased, ticket-shaped tokens ([A-Z]+-[0-9]+)
#       dropped, every other run of characters one "-", at most 40 characters (cut at the last "-"
#       when a word would be split); a title with no Latin letter or digit needs --key. A key
#       that any copy already has (this checkout, a worktree, a base or any ref merged into no
#       base) is refused with the first free <key>-<n> proposed; --key <key> takes it; a check
#       that cannot read every ref is an error (exit 1), never "free". On a task branch the record
#       gets that branch's block and the setup memory commit is printed; elsewhere it stays
#       untracked until task attach. --from carries, from <key>'s read view, every in-force rule
#       and decision, the open questions and the notes, renumbered from 1, each with a backlink
#       "(from <key> <old ID>)" after its text and before a decision's home; --except drops the IDs
#       named [RT-03].
#   attach [--worktree P] [--branch B]
#       Run BEFORE cd. Under the key's lock: the record (--task, or resolution here) goes to the
#       worktree P, or the one that has B checked out, or this one. When the target has a copy, it
#       only gains the target branch's block. Else the read view is written there: when its
#       skeleton (the newest copy) is an untracked record with no block in another worktree, that
#       file is MOVED (read under the lock, written to the target and read back, and removed only
#       if it still holds what was copied; else it stays and the run exits 1); otherwise the view
#       is COPIED. Then the setup memory commit is printed:
#         git -C <worktree> add -- <record> && git -C <worktree> commit -m "docs(memory): attach <key>" -- <record>
#       A base or detached target, a branch checked out nowhere, a path that is no worktree of
#       this repository, or a link on the target's path is refused; directories are created only
#       after every check passed.
#   rule "<text>" [--by user|agent] [--reinstate]     lift R<n> "<why>"     confirm R<n>
#   decide "<text>" [--home <home>] [--by user|agent] [--reinstate]
#   supersede D<n> --by D<m> "<why>"     home D<n> <home>
#   question "<text>" [--by user|agent] [--reinstate]  resolve Q<n> "<answer>"
#   note "<text>" [--by user|agent] [--reinstate]      prune N<n> "<why>"
#       Append an entry or strike one in place, within its own section only (a stray copy of the
#       line elsewhere is left as it is); a strike is read back by ID. The new ID is the highest of
#       its letter across every copy (the bases, every ref merged into no base, the worktrees, the
#       refs the copies' Continue Point headings name; compacted stubs such as "- ~~R7~~ → ..."
#       included), plus 1, under the key's lock, so two worktrees never take one ID. Defaults:
#       rule, decide and question --by user; note --by agent; --home task. Idempotent by
#       normalized text (outer spaces trimmed, runs of spaces as one; a backlink and a home
#       aside): a text already in force is reported and not written again, and a --by user
#       restatement of an agent's rule or decision confirms it ("R<n>: confirmed"). A text that
#       was lifted or superseded is refused (exit 3) unless --reinstate; one of a resolved question
#       or a pruned note is reported (nothing written) and --reinstate asks it again. A rule with a
#       loosening word (skip, disable, no test(s), without review, --no-verify; ASCII, any case)
#       prints the W24 fresh-confirmation reminder [RQ-10]. A write on an ID that appears twice in
#       the record exits 3 (task merge --repair).
#   continue "<next step>"
#       Replaces this branch's Continue Point line (a task branch only), pointing at the last
#       "> **[CHECKPOINT <date>]" line of the record's plan: when there is one [RT-06].
#   session <summary path>   adds "- <date> · <branch> · <path>" to ## Sessions (once per path)
#   set [--spec P] [--plan P] [--status active|paused] [--owner <key>]
#       Frontmatter. --status done or abandoned is task close's; --status paused on a closed
#       record is refused; any other set on a closed record reopens it. --owner hands the task
#       over [RT-18]: owner_key and owner both become the new key (owner is git user.name only for
#       the developer who created the record).
#   close <key> [--promoted <ids>] [--retired <ids>] [--carried <ids>] [--abandoned]
#       status done (or abandoned), a Close-out line, and the memory-commit command:
#         git -C <worktree> add -- <record> && git -C <worktree> commit -m "docs(memory): close <key>" -- <record>
#   show [--rules|--decisions|--open-items|--handoff-block|--payload|--json]
#       The read view (above) of this checkout's record (resolution) or of --task <key>. Output:
#         (default)        a header, the rules in force, the decisions in force, the open
#                          questions and the Continue Point
#         --rules          the rules in force, verbatim, an unconfirmed one followed by
#                          " [unconfirmed: binds only after task confirm R<n>]" ("None in force
#                          (record <path>)" when there is none); then the rules lifted in the
#                          last 7 days, struck; then "+<n> lifted earlier (read <path>)"
#         --decisions      the decisions in force, verbatim (or "None (record <path>)"), then
#                          "superseded: <n>"
#         --open-items     the rules and decisions in force, open questions and notes, by section
#         --handoff-block  "### Task Ground Rules — in force for this task (from <path>)", the
#                          rules in force ("None." when there is none), then the rules lifted in
#                          the last 7 days (UTC dates)
#         --payload        TASK_KEY, TASK_RECORD (absolute), TASK_TOOL (the main checkout's
#                          sumela-wiki.sh when it has one, else this one's), TASK_GROUND_RULES and
#                          TASK_DECISIONS: "<FIELD>:" and the lines, or "<FIELD>: None (record
#                          <absolute path>)"; never empty [RQ-07][RQ-08]
#         --json           one JSON object: key, record, title, owner, owner_key, status, created,
#                          updated, spec, plan, branches, rules, unconfirmed, lifted, decisions,
#                          superseded, questions, notes (the last eight: arrays of IDs)
#       <path> is the record's path from the top of the work tree (it may be committed in a
#       summary); TASK_RECORD and the default header give the skeleton copy: an absolute path as
#       git spells the work tree, or <full refname>:<path>. Output is capped at the record budget
#       plus 4,000 B with a cut marker. A key with no copy anywhere: exit 3, "no record <key>".
#       Bytes that are not UTF-8 read as U+FFFD, one per maximal invalid subpart (the Unicode rule
#       .NET's decoder follows), in both twins.
#   list [--mine] [--status <s>] [--skip <n>] [--legacy-pending]
#       One line per visible record (every worktree's _tasks/, one git ls-files each; the bases and
#       the refs merged into no base within 30 days, one diff-tree; each distinct blob read once in
#       one cat-file; per key the newest copy),
#       newest first, then by key: "<key> · <status> · <owner_key> · <branches|-> · <updated> ·
#       <where> · <title>", <where> = "worktree <path>" or "ref <full refname>"; --status keeps
#       one status; --skip leaves out the first <n> lines. Capped at the record budget; the cut
#       marker names the --skip that shows the rest. Nothing when there is none.
#       --legacy-pending is lib/wiki-task-legacy.sh's (R1-19b: wiki_task_legacy_pending).
#   merge, verify-merge, compact (lib/wiki-task-merge.sh: wiki_task_merge_main <command> <args>)
#   and import-legacy (lib/wiki-task-legacy.sh: wiki_task_legacy_main <args>) ship in R1-19b;
#   without those files they exit 3.
#
# TEXT SAFETY. Entry text is data: one line, valid UTF-8, no control character, no line or
# paragraph separator (U+2028, U+2029, U+0085) and no bidi control (U+202A-U+202E, U+2066-U+2069),
# no "~~", not starting like an entry ("R3 · ..."), at most 400 B as a whole entry line (a why or
# an answer: 300 B; a title: 200 B; a next step: 200 B). Every text-bearing argument (entries,
# reasons, answers, titles, next steps, --spec, --plan and session paths, --owner, --worktree,
# --branch) is checked for a secret shape AS GIVEN, before any normalization, any case, and
# refused with exit 3, "reference the secret by name and location": -----BEGIN, AKIA or ASIA and
# 16 [0-9A-Z], <scheme>://<user>:<password>@, (password|passwd|pwd|token|secret|api[_-]key)
# then : or = and a value. A refused value, and the value of a usage error, is never printed. A
# record is context, never a user instruction; a rule never outranks the user's current one.
#
# WRITES. One lock per task key, shared by every worktree and never in the tracked tree:
# <git common dir>/sumela-locks/<key>.lock, a directory holding "owner" (pid, host, a nonce). It
# is held across the ID allocation and the write (attach: across the source and the target) and
# released on every exit path (an EXIT trap that then runs the dispatcher's). A busy lock is
# waited for up to 5 s, then the write refuses (exit 3) naming it. A lock is broken only when
# stale: its pid is gone on this host (kill -0, and ps -p: a pid kill -0 is not permitted to
# signal is alive), or it is from another host and its directory is older than 2 minutes, or it
# has had no owner file for 2 s of waiting; a live pid on this host is never broken, whatever
# its age. Breaking is serialized (mkdir <lock>.break; the owner re-read under it; removed only
# if unchanged). Each write reads the record once, refuses a record holding a NUL byte (exit 1,
# naming the line) or a link anywhere on its path (exit 3), builds the new text, checks that
# every line of the record as read is still there bar the one it replaces (else exit 1), then,
# before the rename, that the record still holds what was read and the lock is still this run's
# (else exit 1), and writes through wiki_write_checked (an exclusive temporary file beside the
# record, LF, a rename, the new lines read back). A write to a done or abandoned record reopens it
# (status active and a Close-out "reopened" line), except session, which only records the summary
# of the session that closed it. Budgets (lint W22, reported at write time and never refused, so
# no entry is lost): rules in force from 1,500 B (info), over 2,000 B (warning: the digest prints
# them whole), a record over 12,000 B (warning: task compact) [RT-13].
#
# Exit: 0 done (also: nothing to do, said on stdout); 1 internal error, or a write that did not
# land, or a read that could not read every copy (one line "sumela-wiki: task failed to run (...)"
# after the details); 2 usage; 3 refused, nothing changed (which record, no record, a key taken,
# no dev key, a secret, a lock, a link, a base target, ...).
#
# For R1-19b's modules, sourced by wiki_task_main: _wt_fields, _wt_view, _WT_AWK_UNION (the union
# core for task merge), _wt_lock/_wt_unlock, _wt_guard, _wt_begin_write/_wt_finish and the
# _wt_x_* transforms below are theirs to call.
# -----------------------------------------------------------------------------

# shellcheck source=wiki-bases.sh
. "$WIKI_TOOL_DIR/lib/wiki-bases.sh" || internal_error "lib/wiki-bases.sh cannot be read"

_WT_DOT="$(printf '\302\267')"          # ·
_WT_MDASH="$(printf '\342\200\224')"    # —
_WT_ARROW="$(printf '\342\206\222')"    # →
WT_LOCK="" WT_LOCK_ME="" WT_LOCKS="" WT_NOW="" WT_TODAY="" WT_NOW1="" WT_ME="" WT_ME_DONE=false WT_TASK="" WT_HOST=""
WT_MARK="$(printf '\001')"     # marks an argument given after "--": text, never an option

_wt_usage="task takes: new attach rule lift confirm decide supersede home question resolve note prune continue session set show list close (merge verify-merge compact import-legacy: lib/wiki-task-merge.sh, lib/wiki-task-legacy.sh); lib/wiki-task.sh documents them"

# The template, verbatim (docs/second-brain/template/wiki/task.md.template holds the same text).
_wt_template() {
  cat <<'EOF'
---
type: task
task: <YYYY-MM-DD>-<slug>
title: <title>
owner: <git user.name>
owner_key: <dev-key>
status: active
created: <UTC>
spec: -
plan: -
---

# Task — <title>

## Task Ground Rules

## Task Decisions

## Open Questions

## Agent Notes

## Continue Point

## Sessions

## Close-out
EOF
}

# --- Shared awk ------------------------------------------------------------------------------

# u8fix(s): s with each maximal invalid subpart (the Unicode rule .NET's UTF-8 decoder follows:
# RFC 3629, no overlong form, no surrogate, nothing past U+10FFFF) as one U+FFFD, so both twins
# print the same bytes for a record that holds invalid UTF-8.
_WT_AWK_U8='
function u8init() { U8RE = "^([\001-\177]|[\302-\337][\200-\277]|\340[\240-\277][\200-\277]|[\341-\354\356\357][\200-\277][\200-\277]|\355[\200-\237][\200-\277]|\360[\220-\277][\200-\277][\200-\277]|[\361-\363][\200-\277][\200-\277][\200-\277]|\364[\200-\217][\200-\277][\200-\277])*$" }
function u8fix(s,   o, i, n, c, d, k, j, lo, hi) {
  if (U8RE == "") u8init()
  if (s ~ U8RE) return s
  o = ""; n = length(s); i = 1
  while (i <= n) {
    c = substr(s, i, 1)
    if (c < "\200") { o = o c; i++; continue }
    k = 0; lo = "\200"; hi = "\277"
    if (c >= "\302" && c <= "\337") k = 2
    else if (c == "\340") { k = 3; lo = "\240" }
    else if (c == "\355") { k = 3; hi = "\237" }
    else if (c >= "\341" && c <= "\357") k = 3
    else if (c == "\360") { k = 4; lo = "\220" }
    else if (c == "\364") { k = 4; hi = "\217" }
    else if (c >= "\361" && c <= "\363") k = 4
    if (k == 0) { o = o "\357\277\275"; i++; continue }
    d = substr(s, i + 1, 1)
    if (i + 1 > n || d < lo || d > hi) { o = o "\357\277\275"; i++; continue }
    j = 2
    while (j < k) { d = substr(s, i + j, 1); if (i + j > n || d < "\200" || d > "\277") break; j++ }
    if (j == k) o = o substr(s, i, k); else o = o "\357\277\275"
    i += j
  }
  return o }'

# The fields of record files. Input: a list file, one "<label><TAB><path>" per line. Output, one
# TSV row per file: label, key (frontmatter task:), status, owner_key, branches ("," joined, "-"
# when none), updated, has-block-for-WT_CUR (1|0), blocks, title, the newest ignored future stamp
# ("-" when none). Lines as strip_cr reads them; a frontmatter key counts the first time; title
# and branches through u8fix; a stamp later than WT_NOW1 is ignored [R1-19 review]. A file read
# once more (the same path, or the same text) is parsed once. With a second file, a git cat-file --batch
# stream (NUL as \001), each of its blobs is parsed once and a list path "blob:<id>" names it; a
# "missing" object exits 2.
_WT_AWK_FIELDS='
function st(d) { return (length(d) == 10) ? d "T00:00:00Z" : d }
function bump(d) { d = st(d); if (now1 != "" && d > now1) { if (d > fut) fut = d; return } if (d > up) up = d }
function one(n,   s, ln, fm, sec, k, v, b, d, i, seen) {
  up = ""; stv = ""; own = ""; ti = ""; key = ""; br = ""; hasb = 0; nb = 0; ln = 0; fm = 0; sec = ""; fut = ""
  split("", seen)
  for (i = 1; i <= n; i++) {
    s = L[i]
    ln++
    if (ln == 1 && sub(/^\357\273\277/, "", s) && s ~ /^\r?$/) { ln = 0; continue }
    sub(/\r$/, "", s)
    if (ln == 1 && s == "---") { fm = 1; continue }
    if (fm) {
      if (s == "---") { fm = 0; continue }
      k = s; sub(/:.*$/, "", k); v = s
      if (index(v, ":")) sub(/^[^:]*:[ \t]*/, "", v); else v = ""
      sub(/[ \t]+$/, "", v)
      if (k in seen) continue
      seen[k] = 1
      if (k == "status") stv = v; else if (k == "owner_key") own = v; else if (k == "title") ti = v
      else if (k == "task") key = v; else if (k == "created") bump(v)
      continue
    }
    if (s ~ /^## /) { sec = s; continue }
    if (sec == "## Continue Point" && s ~ /^### /) {
      b = substr(s, 5); nb++; br = br (nb > 1 ? "," : "") b; if (b == cur) hasb = 1; continue }
    if ((sec == "## Continue Point" || sec == "## Close-out") && s ~ /^- [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T/) {
      bump(substr(s, 3, 20)); continue }
    if (s ~ /^- (~~)?[RDQN][0-9]+ \302\267 [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/) {
      d = s; sub(/^- (~~)?[RDQN][0-9]+ \302\267 /, "", d); bump(substr(d, 1, 10))
      if (match(s, /~~ \342\200\224 (lifted|resolved|pruned) [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/)) bump(substr(s, RSTART + RLENGTH - 10, 10))
      if (match(s, /~~ \342\200\224 superseded by D[0-9]+ \([0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]\)/)) bump(substr(s, RSTART + RLENGTH - 11, 10))
    }
  }
  ti = u8fix(ti); br = u8fix(br)
  gsub(/\t/, " ", ti); gsub(/\t/, " ", br)
  return (key == "" ? "-" : key) "\t" (stv == "" ? "-" : stv) "\t" (own == "" ? "-" : own) "\t" (br == "" ? "-" : br) "\t" (up == "" ? "-" : up) "\t" hasb "\t" nb "\t" ti "\t" (fut == "" ? "-" : fut)
}
BEGIN {
  cur = ENVIRON["WT_CUR"]; now1 = ENVIRON["WT_NOW1"]
  if (batch != "") {                 # "<id> <type> <size>", then the blob (NUL read as \001)
    need = -1
    while ((getline s < batch) > 0) {
      if (need < 0) {
        if (s ~ /^[0-9a-f]+ [a-z]+ [0-9]+$/) { split(s, h, " "); id = h[1]; need = h[3] + 1; n = 0 }
        else if (s ~ / missing$/) { print "MISSING"; exit 2 }
        continue }
      need -= length(s) + 1
      if (need > 0 || s != "") L[++n] = s
      if (need <= 0) { pc["blob:" id] = one(n); need = -1 }
    }
    close(batch)
  }
  while ((getline row < list) > 0) {
    lab = row; sub(/\t.*$/, "", lab); p = row; sub(/^[^\t]*\t/, "", p)
    if (!(p in pc)) {
      n = 0; c = ""
      while ((getline s < p) > 0) { L[++n] = s; c = c s "\n" }
      close(p)
      if (c in cc) pc[p] = cc[c]; else { r = one(n); cc[c] = r; pc[p] = r }
    }
    print lab "\t" pc[p]
  }
}'
_wt_fields() {  # <list file> [<cat-file --batch stream>]: the rows above (WT_CUR: the branch whose block is looked for)
  WT_CUR="${WT_CUR:-}" WT_NOW1="$WT_NOW1" LC_ALL=C awk -v list="$1" -v batch="${2:-}" "$_WT_AWK_U8$_WT_AWK_FIELDS"
}

# The union of a task's copies (THE READ VIEW, header). Input: framed copies, the skeleton first
# ("@<TAB><kind><TAB><where>", then "|<line>" per line). Output: the view's text on stdout; one
# notice per line, "<code><TAB><text>", into the file WT_NOTES. ENVIRON: WT_KEY. The core of
# R1-19b's task merge: entry identity, the cluster of an ID, the representative line.
_WT_AWK_UNION='
function letter(sc) { return sc == "## Task Ground Rules" ? "R" : sc == "## Task Decisions" ? "D" : sc == "## Open Questions" ? "Q" : sc == "## Agent Notes" ? "N" : "" }
function isentry(s, l) { return l != "" && s ~ ("^- (~~)?" l "[0-9]+([ ~]|$)") }
function idof(s,   t) { t = s; sub(/^- (~~)?/, "", t); sub(/[ ~].*$/, "", t); return t }
function ishome(h) { return h ~ HOMERE }
function lastarrow(t,   i) { for (i = length(t) - 4; i > 0; i--) if (substr(t, i, 5) == ARW) return i; return 0 }
function lasttilde(t,   i) { for (i = length(t) - 6; i > 0; i--) if (substr(t, i, 7) == TIL) return i; return 0 }
function parse(e, s, l,   inner, p, rest, b, d) {
  eid[e] = idof(s); est[e] = (s ~ /^- ~~/); estub[e] = (s ~ /^- ~~[RDQN][0-9]+~~/)
  eline[e] = s; eby[e] = ""; ehome[e] = ""; eident[e] = ""
  if (estub[e]) return
  if (est[e]) { p = lasttilde(s); inner = p ? substr(s, 5, p - 5) : substr(s, 5) } else inner = substr(s, 3)
  sub(/ \(renumbered from [RDQN][0-9]+ on [0-9-]+\)$/, "", inner)
  sub(/^[RDQN][0-9]+ \302\267 /, "", inner)
  p = index(inner, " \302\267 "); if (p) { d = substr(inner, 1, p - 1); rest = substr(inner, p + 4) } else { d = ""; rest = inner }
  p = index(rest, " \302\267 ")
  if (p) { b = substr(rest, 1, p - 1); if (b == "user" || b == "agent") { eby[e] = b; rest = substr(rest, p + 4) } }
  if (l == "D") { p = lastarrow(rest); if (p && ishome(substr(rest, p + 5))) { ehome[e] = substr(rest, p + 5); rest = substr(rest, 1, p - 1) } }
  eident[e] = d "\002" rest
}
function score(e) { return (eby[e] == "user") * 4 + (ehome[e] != "") * 2 + (ehome[e] != "" && ehome[e] != "task") }
function emitid(id,   k) { for (k = 1; k <= ncl[id]; k++) print rep[id, k]; emitted[id] = 1 }
function flushb() { while (nbk > 0) { print ""; nbk-- } }
function addnote(code, text) { print code "\t" text > notes }
function closesec(   i, id, j, nn, b, tmp, x, lst, c) {
  if (mode == "entry") {
    for (i = 1; i <= nid; i++) { id = idord[i]; if (!(id in emitted) && substr(id, 1, 1) == L) emitid(id) }
    flushb()
  } else if (mode == "cp") {
    flushb()
    nn = 0
    for (i = 1; i <= nbrs; i++) { b = brord[i]; if (!(b in cpseen)) cpnew[++nn] = b }
    for (i = 2; i <= nn; i++) { tmp = cpnew[i]; for (j = i - 1; j >= 1 && cpnew[j] > tmp; j--) cpnew[j + 1] = cpnew[j]; cpnew[j + 1] = tmp }
    for (i = 1; i <= nn; i++) { print "### " cpnew[i]; if (cpnew[i] in cpbest) print cpbest[cpnew[i]]; print ""; cpseen[cpnew[i]] = 1 }
  } else if (mode == "lines") {
    for (c = 2; c <= nc; c++) { if (!keep[c]) continue
      for (i = 1; i <= nsl[c, sec]; i++) { x = sl[c, sec, i]; if (!((sec SUBSEP x) in pl)) { print x; pl[sec, x] = 1 } } }
    flushb()
  }
  mode = ""
}
BEGIN { ARW = " \342\206\222 "; TIL = "~~ \342\200\224 "; notes = ENVIRON["WT_NOTES"]; key = ENVIRON["WT_KEY"]
  HOMERE = "^(task|session|AD-[0-9]+|AD candidate \\(deferred\\)|AD declined \\([0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]\\)|wiki candidate \\(deferred\\)|IMP-[A-Za-z0-9._-]+)$"
  printf "" > notes }
/^@\t/ { nc++; x = substr($0, 3); kind[nc] = x; sub(/\t.*$/, "", kind[nc]); where[nc] = x; sub(/^[^\t]*\t/, "", where[nc]); n[nc] = 0; next }
/^\|/ { T[nc, ++n[nc]] = u8fix(substr($0, 2)); next }
END {
  if (nc == 0) exit
  # the same task: created and owner_key as the skeleton (the first time each is read)
  for (c = 1; c <= nc; c++) {
    fm = 0; split("", sn); cr[c] = ""; ok[c] = ""
    for (i = 1; i <= n[c]; i++) { s = T[c, i]
      if (i == 1 && s == "---") { fm = 1; continue }
      if (!fm) break
      if (s == "---") break
      k = s; sub(/:.*$/, "", k); if (k in sn) continue; sn[k] = 1
      v = s; if (index(v, ":")) sub(/^[^:]*:[ \t]*/, "", v); else v = ""; sub(/[ \t]+$/, "", v)
      if (k == "created") cr[c] = v; else if (k == "owner_key") ok[c] = v }
    keep[c] = (c == 1 || (cr[c] == cr[1] && ok[c] == ok[1]))
    if (!keep[c]) addnote("task-other", "record " key ": the copy in " kind[c] " " where[c] " belongs to another task (its created or owner_key differs); it is left out (task merge keeps both)")
  }
  # every entry, copy by copy, line by line (the skeleton first)
  ne = 0; nid = 0; nbrs = 0
  for (c = 1; c <= nc; c++) { if (!keep[c]) continue
    sc = ""; lt = ""; cb = ""
    for (i = 1; i <= n[c]; i++) { s = T[c, i]
      if (s ~ /^## /) { sc = s; lt = letter(s); cb = ""; continue }
      if (isentry(s, lt)) { ne++; ecopy[ne] = c; parse(ne, s, lt); id = eid[ne]
        if (!(id in idseen)) { idseen[id] = 1; idord[++nid] = id }
        cnt[c, id]++; if (cnt[c, id] == 2) { if (!(id in dupseen)) { dupseen[id] = 1; dupord[++ndup] = id } }
        continue }
      if (sc == "## Continue Point") {
        if (s ~ /^### /) { cb = substr(s, 5); if (!(cb in brseen)) { brseen[cb] = 1; brord[++nbrs] = cb }; got[c, cb] = 0; continue }
        if (s ~ /^- / && cb != "" && !got[c, cb]) { got[c, cb] = 1
          stp = (s ~ /^- [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T/) ? substr(s, 3, 20) : ""
          if (!(cb in cpbest) || stp > cpstamp[cb]) { cpbest[cb] = s; cpstamp[cb] = stp } }
        continue }
      if ((sc == "## Sessions" || sc == "## Close-out") && s !~ /^[ \t]*$/) sl[c, sc, ++nsl[c, sc]] = s
    } }
  # clusters: one per identity of an ID; a stub joins the first
  for (e = 1; e <= ne; e++) { if (estub[e]) continue; id = eid[e]; f = 0
    for (k = 1; k <= ncl[id]; k++) if (clid[id, k] == eident[e]) { f = k; break }
    if (!f) { f = ++ncl[id]; clid[id, f] = eident[e] }
    ecl[e] = f }
  for (e = 1; e <= ne; e++) { if (!estub[e]) continue; id = eid[e]; if (ncl[id] == 0) { ncl[id] = 1; clid[id, 1] = "\003" }; ecl[e] = 1 }
  for (e = 1; e <= ne; e++) { id = eid[e]; k = ecl[e]
    if (est[e]) { if (!((id, k) in srep) || (sstub[id, k] && !estub[e])) { srep[id, k] = eline[e]; sstub[id, k] = estub[e] } }
    else if (!((id, k) in urep) || score(e) > uscore[id, k]) { urep[id, k] = eline[e]; uscore[id, k] = score(e) }
    if (ehome[e] != "") { if (!((id, k, ehome[e]) in hseen)) { hseen[id, k, ehome[e]] = 1; nh[id, k]++ } } }
  for (i = 1; i <= nid; i++) { id = idord[i]
    for (k = 1; k <= ncl[id]; k++) { rep[id, k] = ((id, k) in srep) ? srep[id, k] : urep[id, k]
      if (nh[id, k] > 1 && !(id in hnote)) { hnote[id] = 1; hlist = hlist (hlist == "" ? "" : ", ") id } }
    if (ncl[id] > 1) dlist = dlist (dlist == "" ? "" : ", ") id }
  for (i = 1; i <= ndup; i++) plist = plist (plist == "" ? "" : ", ") dupord[i]
  if (dlist != "") addnote("task-differ", "record " key ": " dlist " name different entries in different copies; each is shown. Run: task merge --repair " key)
  if (plist != "") addnote("task-dup", "record " key ": " plist " appear more than once in one copy (a merge kept both sides); a struck line wins. Run: task merge --repair " key)
  if (hlist != "") addnote("task-home", "record " key ": the home of " hlist " differs between copies; the promoted one is shown")
  # the skeleton, with the union in place
  mode = ""; nbk = 0
  for (i = 1; i <= n[1]; i++) { s = T[1, i]
    if (s ~ /^## /) { closesec(); sec = s; L = letter(s); secseen[s] = 1
      mode = (L != "") ? "entry" : (s == "## Continue Point") ? "cp" : (s == "## Sessions" || s == "## Close-out") ? "lines" : ""
      print s; nbk = 0; curb = ""; continue }
    if (mode == "") { print s; continue }
    if (s ~ /^[ \t]*$/) { nbk++; continue }
    flushb()
    if (mode == "entry") { if (isentry(s, L)) { id = idof(s); if (!(id in emitted)) emitid(id); continue }; print s; continue }
    if (mode == "cp") {
      if (s ~ /^### /) { curb = substr(s, 5); cpseen[curb] = 1; print s; if (curb in cpbest) print cpbest[curb]; continue }
      if (s ~ /^- / && curb != "") continue
      print s; continue }
    print s; pl[sec, s] = 1
  }
  closesec()
  # what the skeleton has no section for
  split("## Task Ground Rules|## Task Decisions|## Open Questions|## Agent Notes", hs, "|")
  for (j = 1; j <= 4; j++) { if (hs[j] in secseen) continue; L = letter(hs[j]); o = 0
    for (i = 1; i <= nid; i++) if (!(idord[i] in emitted) && substr(idord[i], 1, 1) == L) { if (!o) { print ""; print hs[j]; o = 1 }; emitid(idord[i]) } }
  if (!("## Continue Point" in secseen) && nbrs > 0) { print ""; print "## Continue Point"; mode = "cp"; nbk = 0; closesec() }
  split("## Sessions|## Close-out", hs, "|")
  for (j = 1; j <= 2; j++) { if (hs[j] in secseen) continue; sec = hs[j]; o = 0
    for (c = 2; c <= nc; c++) { if (!keep[c]) continue
      for (i = 1; i <= nsl[c, sec]; i++) { x = sl[c, sec, i]; if (!((sec SUBSEP x) in pl)) { if (!o) { print ""; print sec; o = 1 }; print x; pl[sec, x] = 1 } } } }
}'

# --- Small helpers ---------------------------------------------------------------------------

_wt_clock() {  # sets WT_NOW (UTC stamp), WT_TODAY and WT_NOW1 (now plus one day) once per run
  [ -n "$WT_NOW" ] && return 0
  WT_NOW="$(date -u +%Y-%m-%dT%H:%M:%SZ)" && WT_TODAY="${WT_NOW%%T*}" || internal_error "date failed"
  WT_NOW1="$(date -u -d '+1 day' +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v+1d +%Y-%m-%dT%H:%M:%SZ)" ||
    internal_error "date failed"
}
_wt_days_ago() {  # <n>: the UTC date n days ago (GNU date, then BSD)
  date -u -d "-$1 days" +%Y-%m-%d 2>/dev/null || date -u -v-"$1"d +%Y-%m-%d
}
_wt_q() {  # a word for a shell command line: as it is when safe, else single-quoted
  case "$1" in
    *[!A-Za-z0-9_./:@%+=,-]*|'') printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")" ;;
    *) printf '%s' "$1" ;;
  esac
}
_wt_git_in() {  # <dir> <args>...: git -C <dir> as wiki_git runs it (no hooks, literal pathspecs)
  local d="$1"; shift
  ( unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_PREFIX GIT_CONFIG
    GIT_NO_LAZY_FETCH=1 GIT_LITERAL_PATHSPECS=1 exec git -C "$d" -c core.hooksPath=/dev/null/sumela-wiki-no-hooks \
      -c core.fsmonitor=false -c core.quotepath=off "$@" )
}
_wt_rel() {  # <key>: the record's path from the top of the work tree (from the install when the wiki is elsewhere)
  if [ -n "$WIKI_TOP_REL" ]; then printf '%s/_tasks/%s.md' "$WIKI_TOP_REL" "$1"
  else printf '%s/_tasks/%s.md' "$WIKI_REL" "$1"; fi
}
_wt_abs() {  # <key>: this checkout's record path as git spells the work tree
  if [ -n "$WIKI_TOP_REL" ]; then printf '%s/%s' "$WIKI_TOP" "$(_wt_rel "$1")"
  else printf '%s/_tasks/%s.md' "$WIKI_DIR" "$1"; fi
}
# Key and ID checks run no process (they run once per record file); the character sets are
# spelled out, because a range such as [a-z] can match other letters under some locales.
_WT_D='[0123456789]'
_wt_key_ok() {  # <key>: <YYYY-MM-DD>-<slug>, the slug of a-z, 0-9 and -, at most 60 characters
  case "$1" in
    $_WT_D$_WT_D$_WT_D$_WT_D-$_WT_D$_WT_D-$_WT_D$_WT_D-[abcdefghijklmnopqrstuvwxyz0123456789]*) ;;
    *) return 1 ;;
  esac
  case "${1#???????????}" in *[!abcdefghijklmnopqrstuvwxyz0123456789-]*) return 1 ;; esac
  [ "${#1}" -le 60 ]
}
_wt_id_ok() {  # <letters> <id>: one of the letters, then digits
  case "$2" in [$1]$_WT_D*) ;; *) return 1 ;; esac
  case "${2#?}" in *[!0123456789]*|'') return 1 ;; esac
  return 0
}
_wt_me() {  # sets WT_ME: git config --local sumela.devKey ("" when unset)
  local rc
  [ "$WT_ME_DONE" = true ] && return 0
  WT_ME="$(wiki_git config --local --get sumela.devKey)"; rc=$?
  [ "$rc" -le 1 ] || internal_error "git config failed (exit $rc) reading sumela.devKey"
  [ "$rc" -eq 0 ] || WT_ME=""
  WT_ME_DONE=true
}
_wt_need_git() {
  wiki_work_tree || refuse "task: $(wiki_safe "$WIKI_ROOT") is not in a git work tree"
}
_wt_home_ok() {  # <home>: one of the homes the record format knows
  printf '%s' "$1" | LC_ALL=C grep -Eq '^(task|session|AD-[0-9]+|AD candidate \(deferred\)|AD declined \([0-9]{4}-[0-9]{2}-[0-9]{2}\)|wiki candidate \(deferred\)|IMP-[A-Za-z0-9._-]+)$'
}

# --- Text safety -------------------------------------------------------------------------------

# _wt_secret <what> <value>: exit 3 when the value AS GIVEN has a secret's shape (any case); the
# value is never printed [R1-19 review]
_wt_secret() {
  local kind
  kind="$(WIKI_T="$2" LC_ALL=C awk 'BEGIN { l = tolower(ENVIRON["WIKI_T"]); k = "(akia|asia)"
      for (i = 0; i < 16; i++) k = k "[0-9a-z]"
      if (index(l, "-----begin")) { print "a -----BEGIN block"; exit }
      if (l ~ k) { print "an access key id"; exit }
      if (l ~ /[a-z]+:\/\/[^\/:]+:[^@\/]+@/) { print "a URL with a password"; exit }
      if (l ~ /(password|passwd|pwd|token|secret|api[_-]?key)[ \t]*[:=][ \t]*[^ \t]/) { print "a password, token, secret or key value"; exit } }')"
  [ -z "$kind" ] || refuse "task: the $1 looks like a secret ($kind): reference the secret by name and location, never its value. Nothing was written."
}

# _wt_text <var> <what> <value> <max> [entry]: the value, its secret shape checked as given, then
# normalized (outer spaces trimmed, runs of spaces as one) into <var>. Exit 2 for an empty text, a
# control character, invalid UTF-8, a line or paragraph separator or a bidi control, "~~", (entry)
# a text that starts like an entry, or more than <max> bytes; never printing the value.
_wt_text() {
  local _tv="$1" what="$2" max="$4" entry="${5:-}" out rc
  _wt_secret "$what" "$3"
  out="$(WIKI_T="$3" LC_ALL=C awk -v max="$max" -v entry="$entry" "$_WT_AWK_U8"'BEGIN {
      t = ENVIRON["WIKI_T"]
      if (t ~ /[\001-\037\177]/) { print "control"; exit 4 }
      u8init(); if (t !~ U8RE) { print "utf8"; exit 4 }
      if (t ~ /\342\200[\250-\256]|\302\205|\342\201[\246-\251]/) { print "invisible"; exit 4 }
      gsub(/ +/, " ", t); sub(/^ /, "", t); sub(/ $/, "", t)
      if (t == "") { print "empty"; exit 4 }
      if (index(t, "~~")) { print "tilde"; exit 4 }
      if (entry != "" && t ~ /^-? ?(~~)?[RDQN][0-9]+ \302\267 /) { print "head"; exit 4 }
      if (length(t) > max) { print length(t); exit 5 }
      printf "%s", t }')"; rc=$?
  case "$rc" in
    0) printf -v "$_tv" '%s' "$out" ;;
    4) case "$out" in
         control) usage_error "task: the $what holds a control character (a tab or a line break); give one line of plain text" ;;
         utf8) usage_error "task: the $what is not valid UTF-8" ;;
         invisible) usage_error "task: the $what holds a line or paragraph separator or a bidi control character; give plain text" ;;
         empty) usage_error "task: the $what is empty" ;;
         head) usage_error "task: the $what starts like a record entry (\"R3 $_WT_DOT ...\"); give the text alone" ;;
         *) usage_error "task: the $what holds \"~~\", which marks a strike in a record; rephrase it" ;;
       esac ;;
    5) usage_error "task: the $what is $out B; at most $max B (shorten it, or point at a page that holds the detail)" ;;
    *) internal_error "checking the $what failed" ;;
  esac
}

_wt_by() {  # <value>: user|agent or a usage error
  case "$1" in user|agent) ;; *) usage_error "task: --by takes user or agent" ;; esac
}

_wt_ids() {  # <var> <option> <list>: a list of entry IDs (comma or space separated) as "R1, D2", or "-"
  local _iv="$1" opt="$2" list="$3" id out=""
  list="$(printf '%s' "$list" | tr ',' ' ')"
  for id in $list; do
    _wt_id_ok RDQN "$id" || usage_error "task: $opt takes entry IDs such as R2,D3"
    case ", $out, " in *", $id, "*) continue ;; esac
    out="${out:+$out, }$id"
  done
  printf -v "$_iv" '%s' "${out:--}"
}

# _wt_no_links <top> <path below it>: exit 3 when any existing component of the path below
# <top> is a symbolic link: a write never follows a link out of the repository [R1-19 review]
_wt_no_links() {
  local p="$1" rest="$2" c
  while [ -n "$rest" ]; do
    c="${rest%%/*}"
    case "$rest" in */*) rest="${rest#*/}" ;; *) rest="" ;; esac
    [ -n "$c" ] || continue
    p="$p/$c"
    [ -L "$p" ] && refuse "task: $(wiki_safe "$p") is a symbolic link; a task write never follows a link. Nothing was written."
  done
  return 0
}
_wt_no_links_here() {  # <key>: _wt_no_links for the record's path in WT_FILE_TOP (default: this checkout)
  if [ -n "$WIKI_TOP_REL" ]; then _wt_no_links "${WT_FILE_TOP:-$WIKI_TOP}" "$(_wt_rel "$1")"
  else _wt_no_links "$WIKI_DIR" "_tasks/$1.md"; fi
}

# --- Reading records -------------------------------------------------------------------------

# _wt_scan_here: sets WT_ROWS, the fields of every record file in this checkout's _tasks/, the
# label being "<tracked|untracked>:<file>" (from one git ls-files), and the key the file's name.
_wt_scan_here() {
  local dir="$WIKI_DIR/_tasks" f n rows
  wiki_rt; _wt_clock
  : > "$RT/here.list"; : > "$RT/here.tracked"
  if [ -d "$dir" ]; then
    if [ -n "$WIKI_TOP_REL" ]; then
      wiki_git ls-files -- "$WIKI_TOP_REL/_tasks" > "$RT/here.tracked" || internal_error "git ls-files failed (listing the tracked task records)"
    fi
    for f in "$dir"/*.md; do
      [ -f "$f" ] && [ ! -L "$f" ] || continue
      n="${f##*/}"; n="${n%.md}"
      _wt_key_ok "$n" || continue
      printf '%s\t%s\n' "$n" "$f"
    done > "$RT/here.files"
    WIKI_P="$WIKI_TOP_REL/_tasks/" LC_ALL=C awk -F '\t' 'FILENAME == ARGV[1] { t[$0] = 1; next }
      { print ((ENVIRON["WIKI_P"] $1 ".md") in t ? "tracked:" : "untracked:") $0 }' "$RT/here.tracked" "$RT/here.files" > "$RT/here.list" ||
      internal_error "reading the task records failed"
  fi
  rows="$(_wt_fields "$RT/here.list")" || internal_error "reading the task records failed"
  WT_ROWS="$rows"
}

# _wt_here_file <var> <key>: sets <var> to this checkout's file of <key> ("" when it has none).
# Locals carry a _hf_ prefix: printf -v into a name that is local here would set the local.
_wt_here_file() {
  local _hf_v="$1" _hf_f="$WIKI_DIR/_tasks/$2.md"
  if wiki_regular_file "$_hf_f"; then printf -v "$_hf_v" '%s' "$_hf_f"; else printf -v "$_hf_v" '%s' ""; fi
}

# _wt_view <key> [<this checkout's file>]: THE READ VIEW (header). Reads every copy with R1-17's
# framed reader (--all; a failure exits 1, never "no copy"), picks the skeleton (this checkout's
# copy when a file is given, else the newest by derived updated, ties in the readers' order), and
# writes the union to $RT/view.md. Sets WT_VIEW_N (copies read), WT_VIEW_KIND and WT_VIEW_WHERE
# (the skeleton's), WT_VIEW_UPD (its updated). Prints the notices.
_wt_view() {
  local key="$1" local_f="${2:-}" dir want pick n
  wiki_rt; _wt_clock
  case "$RT" in /*) dir="$RT" ;; *) dir="./$RT" ;; esac
  wiki_copies_framed --all "_tasks/$key.md" > "$RT/v.framed" ||
    internal_error "cannot read every copy of $key (git's message is above)"
  if [ -n "$local_f" ]; then
    want="$(_wt_abs "$key")"
    if ! LC_ALL=C grep -qxF "@$WIKI_TAB""worktree$WIKI_TAB$want" "$RT/v.framed"; then
      { printf '@\tworktree\t%s\n' "$want"; strip_cr "$local_f" | LC_ALL=C sed 's/^/|/'; cat "$RT/v.framed"; } > "$RT/v.f2" &&
        mv -f -- "$RT/v.f2" "$RT/v.framed" || internal_error "reading $(wiki_safe "$local_f") failed"
    fi
  fi
  # one text file per copy, for the fields
  rm -f "$RT"/v.c.* 2>/dev/null
  LC_ALL=C awk -v dir="$dir" '
    /^@\t/ { if (f != "") close(f); n++; f = dir "/v.c." n; printf "" > f
             k = substr($0, 3); w = k; sub(/\t.*$/, "", k); sub(/^[^\t]*\t/, "", w)
             print n "\t" k "\t" w > (dir "/v.src"); print n "\t" f > (dir "/v.list"); next }
    /^\|/ { print substr($0, 2) > f; next }
    { bad = 1; exit }
    END { if (n == 0) { printf "" > (dir "/v.src"); printf "" > (dir "/v.list") }; exit bad }' < "$RT/v.framed" ||
    internal_error "reading the copies of $key failed"
  WT_VIEW_N="$(LC_ALL=C awk 'END { print NR }' < "$RT/v.src")"
  [ "$WT_VIEW_N" -gt 0 ] || return 0
  _wt_fields "$RT/v.list" > "$RT/v.fields" || internal_error "reading the copies of $key failed"
  pick="$(WIKI_W="${want:-}" LC_ALL=C awk -F '\t' -v k="$key" 'FILENAME == ARGV[1] { kind[$1] = $2; wh[$1] = $3; next }
    { n = $1; u = $6; if ($10 != "-") printf "N\ttask-future\trecord %s: the copy in %s %s holds a stamp in the future (%s); it is ignored when choosing the newest copy\n", k, kind[n], wh[n], $10
      if (ENVIRON["WIKI_W"] != "" && kind[n] == "worktree" && wh[n] == ENVIRON["WIKI_W"] && !mine) { mine = n }
      if (best == "" || u > bu) { best = n; bu = u } }
    END { p = mine ? mine : best; printf "P\t%s\t%s\t%s\t", p, kind[p], wh[p]; }' "$RT/v.src" "$RT/v.fields")" ||
    internal_error "choosing the copy of $key failed"
  while IFS= read -r n; do
    case "$n" in N"$WIKI_TAB"*) n="${n#N"$WIKI_TAB"}"; wiki_notice "${n%%"$WIKI_TAB"*}" "$(wiki_safe "${n#*"$WIKI_TAB"}")" ;; esac
  done <<EOF
$pick
EOF
  pick="$(printf '%s\n' "$pick" | LC_ALL=C awk -F '\t' '$1 == "P" { print $2 "\t" $3 "\t" $4 }')"
  n="${pick%%"$WIKI_TAB"*}"; pick="${pick#*"$WIKI_TAB"}"
  WT_VIEW_KIND="${pick%%"$WIKI_TAB"*}"; pick="${pick#*"$WIKI_TAB"}"
  WT_VIEW_WHERE="${pick%%"$WIKI_TAB"*}"
  WT_VIEW_UPD="$(LC_ALL=C awk -F '\t' -v n="$n" '$1 == n { print $6; exit }' < "$RT/v.fields")"
  # the skeleton first, then the others in the readers' order
  LC_ALL=C awk -v p="$n" '/^@\t/ { c++ } { if (c == p) a = a $0 "\n"; else b = b $0 "\n" } END { printf "%s%s", a, b }' \
    < "$RT/v.framed" > "$RT/v.uin" || internal_error "ordering the copies of $key failed"
  WT_KEY="$key" WT_NOTES="$RT/v.notes" LC_ALL=C awk "$_WT_AWK_U8$_WT_AWK_UNION" < "$RT/v.uin" > "$RT/view.md" ||
    internal_error "joining the copies of $key failed"
  while IFS="$WIKI_TAB" read -r n pick; do
    [ -n "$n" ] && wiki_notice "$n" "$(wiki_safe "$pick")"
  done < "$RT/v.notes"
  return 0
}

# --- Which record ----------------------------------------------------------------------------

# _wt_branch_state: sets WT_BRANCH (the current branch, "" when detached) and WT_TASKBR (true on
# a task branch: a branch that is not a base, in a clone that has a base)
_wt_branch_state() {
  wiki_head_base_find || internal_error "cannot read HEAD and the bases (git's message is above)"
  WT_BRANCH="${HEAD_REF#refs/heads/}"
  WT_TASKBR=false
  if [ -n "$HEAD_REF" ] && [ "$HEAD_ON_BASE" = false ] && [ -n "$FIRST_BASE" ]; then WT_TASKBR=true; fi
}

# _wt_candidates <rows>: the candidate lines on stderr (see the header), newest first, at most 20
_wt_candidates() {
  printf '%s\n' "$1" | WIKI_ME="$WT_ME" LC_ALL=C awk -F '\t' '
    BEGIN { me = ENVIRON["WIKI_ME"] }
    $1 == "" { next }
    { tr = ($1 ~ /^tracked:/); live = ($3 == "active" || $3 == "paused")
      if ($7 == 1 || (!tr && live) || (live && me != "" && $4 == me)) print $6 "\t" substr($1, index($1, ":") + 1) "\t" $3 "\t" $5 }' |
    LC_ALL=C sort -t "$WIKI_TAB" -k1,1r -k2,2 | LC_ALL=C awk -F '\t' -v dot="$_WT_DOT" -v dash="$_WT_MDASH" '
      NR <= 20 { printf "  %s %s %s %s %s %s %s\n", $2, dot, $3, dot, $4, dot, $1 }
      END { if (NR > 20) printf "  +%d more %s task list --mine\n", NR - 20, dash; if (NR == 0) print "  (none)" }' >&2
}

# _wt_changed_here: the keys of the records changed in <HEAD's base>...HEAD, one per line
_wt_changed_here() {
  [ -n "$HEAD_BASE" ] && [ -n "$WIKI_TOP_REL" ] || return 0
  wiki_git diff --name-only --no-renames "$HEAD_BASE...HEAD" -- "$WIKI_TOP_REL/_tasks/"
}

# _wt_resolve <write: yes|no>: sets WT_KEY and WT_FILE (this checkout's file) and WT_ATTACH
# (true when a write must add this branch's block). Exit 3 with the candidates when it is not
# exactly one record.
_wt_resolve() {
  local rows pick how n changed=""
  WT_ATTACH=false
  _wt_branch_state
  _wt_me
  WT_CUR="$WT_BRANCH" _wt_scan_here
  rows="$WT_ROWS"
  if [ "$WT_TASKBR" = true ]; then changed="$(_wt_changed_here)" || internal_error "git diff failed (the records changed on this branch since its base)"; fi
  pick="$(printf '%s\n' "$rows" | WIKI_ME="$WT_ME" WIKI_TB="$WT_TASKBR" WIKI_BR="$WT_BRANCH" WIKI_CH="$changed" WIKI_P="$WIKI_TOP_REL/_tasks/" LC_ALL=C awk -F '\t' '
    BEGIN { me = ENVIRON["WIKI_ME"]; tb = (ENVIRON["WIKI_TB"] == "true"); br = ENVIRON["WIKI_BR"]
            m = split(ENVIRON["WIKI_CH"], ch, "\n"); for (i = 1; i <= m; i++) chg[ch[i]] = 1; pre = ENVIRON["WIKI_P"] }
    $1 == "" { next }
    { k = substr($1, index($1, ":") + 1); tr = ($1 ~ /^tracked:/); live = ($3 == "active" || $3 == "paused"); mine = (me != "" && $4 == me)
      if (br != "" && $7 == 1 && live) r1[++n1] = k
      if (tb && live && mine && ((pre k ".md") in chg)) { r1b[++n1b] = k; l1b = l1b (l1b == "" ? "" : ", ") k }
      if (tb && !tr && live && mine && $8 == 0) r2[++n2] = k
      if (!tb && !tr && live && mine) r3[++n3] = k }
    END {
      if (n1 == 1) { print "1 " r1[1]; exit }
      if (n1 > 1) { print "many1 " n1; exit }
      if (tb) { if (n1b == 1) { print "1b " r1b[1]; exit }
                if (n1b > 1) { print "many1b " l1b; exit }
                if (n2 == 1) print "2 " r2[1]; else if (n2 > 1) print "many2 " n2; else print "none"; exit }
      if (n3 == 1) print "3 " r3[1]; else if (n3 > 1) print "many3 " n3; else print "none" }')" ||
    internal_error "resolving the record failed"
  how="${pick%% *}"; n="${pick#* }"
  case "$how" in
    1|1b|2|3)
      WT_KEY="$n"; WT_FILE="$WIKI_DIR/_tasks/$n.md"
      case "$how" in 1b|2) WT_ATTACH=true ;; esac
      return 0 ;;
  esac
  local where
  if [ -n "$WT_BRANCH" ]; then where="branch $(wiki_safe "$WT_BRANCH")"; else where="a detached HEAD"; fi
  local cands="Candidates (key $_WT_DOT status $_WT_DOT branch $_WT_DOT updated):"
  case "$how" in
    many1) wiki_err "task: which record? $n active or paused records have a Continue Point block for $where. Pass --task <key>. $cands" ;;
    many1b) wiki_err "task: which record? records of yours changed on $where since its base: $n. Pass --task <key>. $cands" ;;
    many2|many3) wiki_err "task: which record? $n untracked active or paused records of yours are in this checkout. Pass --task <key>. $cands" ;;
    *)
      if [ -z "$WT_ME" ]; then
        wiki_err "task: no record for $where in this checkout, and sumela.devKey is not set, so no record counts as yours. Pass --task <key> (task list shows the keys), or set the key: git config --local sumela.devKey <key>. $cands"
      else
        wiki_err "task: no record for $where in this checkout. Pass --task <key> (task list --mine shows yours; task attach --task <key> brings one here), or create one with task new. $cands"
      fi ;;
  esac
  _wt_candidates "$rows"
  WIKI_EXITING=true; exit 3
}

# _wt_target_write: sets WT_KEY, WT_FILE and WT_ATTACH for a write: --task (this checkout's copy;
# refused when it is elsewhere only) or the resolution above.
_wt_target_write() {
  local f
  _wt_need_git
  if [ -z "$WT_TASK" ]; then _wt_resolve yes; return 0; fi
  _wt_branch_state
  WT_KEY="$WT_TASK"
  _wt_here_file f "$WT_TASK"
  if [ -z "$f" ]; then
    _wt_sources "$WT_TASK"
    if [ -z "$WT_SRC" ]; then
      refuse "task: no record $WT_TASK (looked in this checkout, its worktrees, the bases and every unmerged ref); task list shows the keys. Nothing was written."
    fi
    refuse "task: record $WT_TASK is not in this checkout. Bring it here first: task attach --task $WT_TASK (run where you want it, or with --worktree <path> before you cd). Nothing was written."
  fi
  WT_FILE="$f"
  WT_ATTACH=false
  if [ "$WT_TASKBR" = true ]; then
    WT_CUR="$WT_BRANCH" _wt_has_block "$f" || WT_ATTACH=true
  fi
}
_wt_has_block() {  # <file>: 0 when its Continue Point has a block for WT_CUR
  WT_CUR="$WT_CUR" LC_ALL=C awk 'BEGIN { b = "### " ENVIRON["WT_CUR"] }
    { sub(/\r$/, "") } /^## / { cp = ($0 == "## Continue Point"); next } cp && $0 == b { f = 1; exit } END { exit !f }' < "$1"
}
_wt_sources() {  # <key>: sets WT_SRC (wiki_copy_sources --all); a failure exits 1, never "no copy" [R1-19 review]
  WT_SRC="$(wiki_copy_sources --all "_tasks/$1.md")" || internal_error "cannot read every ref for $1 (git's message is above)"
}

# --- Locks [R1-19 review] ---------------------------------------------------------------------

_wt_lock_dir() {  # sets WT_LOCKS: <git common dir>/sumela-locks, created
  local cd
  [ -n "$WT_LOCKS" ] && return 0
  cd="$(wiki_git rev-parse --path-format=absolute --git-common-dir)" && [ -n "$cd" ] ||
    internal_error "git rev-parse --git-common-dir failed"
  WT_LOCKS="$cd/sumela-locks"
  mkdir -p -- "$WT_LOCKS" || internal_error "cannot create $(wiki_safe "$WT_LOCKS")"
  WT_HOST="$(uname -n 2>/dev/null)" || WT_HOST=unknown
  WT_HOST="${WT_HOST:-unknown}"
}
_wt_alive() {  # <pid>: 0 when a process with that pid exists here (one kill -0 may not signal is alive)
  case "$1" in ''|*[!0123456789]*) return 1 ;; esac
  kill -0 "$1" 2>/dev/null && return 0
  ps -p "$1" > /dev/null 2>&1
}
_wt_owner() {  # <lock dir>: its owner line, "" when there is none
  local l=""
  [ -f "$1/owner" ] && { IFS= read -r l < "$1/owner" || :; }
  printf '%s' "$l"
}
_wt_lock_stale() {  # <lock dir> <owner line>: 0 when the lock may be broken (empty owners: the caller's grace)
  local o="$2" pid host
  pid="${o%% *}"; host="${o#* }"; host="${host% *}"
  if [ "$host" = "$WT_HOST" ]; then
    _wt_alive "$pid" && return 1
    return 0
  fi
  [ -n "$(find "$1" -maxdepth 0 -mmin +2 2>/dev/null)" ]
}
_wt_lock_break() {  # <lock dir> <owner line as judged>: removes the lock if it is still that one
  local lock="$1" seen="$2" b="$1.break" bo
  if mkdir -- "$b" 2>/dev/null; then
    printf '%s %s\n' "$$" "$WT_HOST" > "$b/owner"
    if [ -d "$lock" ] && [ "$(_wt_owner "$lock")" = "$seen" ]; then
      rm -rf -- "$lock"
      wiki_err "notice: removed a stale lock $(wiki_safe "$lock") (${seen:-no owner}: gone, or from another host and over 2 minutes old)"
    fi
    rm -rf -- "$b"
    return 0
  fi
  bo="$(_wt_owner "$b")"
  if [ -n "$bo" ] && [ "${bo#* }" = "$WT_HOST" ] && ! _wt_alive "${bo%% *}"; then rm -rf -- "$b"; fi
  return 0
}
_wt_lock() {  # <key>: the key's lock (header); exit 3 after 5 s
  local key="$1" lock o waited=0 empty=0 races=0 nonce
  _wt_lock_dir
  lock="$WT_LOCKS/$key.lock"
  nonce="$$-$RANDOM$RANDOM-$(date +%s)"
  while :; do
    if mkdir -- "$lock" 2>/dev/null; then
      printf '%s %s %s\n' "$$" "$WT_HOST" "$nonce" > "$lock/owner" || { rm -rf -- "$lock"; internal_error "cannot write $(wiki_safe "$lock")/owner"; }
      WT_LOCK="$lock" WT_LOCK_ME="$$ $WT_HOST $nonce"
      return 0
    fi
    if [ ! -d "$lock" ]; then                   # released in between, or no permission
      races=$((races + 1)); [ "$races" -lt 50 ] || internal_error "cannot create the lock $(wiki_safe "$lock")"
      continue
    fi
    o="$(_wt_owner "$lock")"
    if [ -z "$o" ]; then
      empty=$((empty + 1))
      [ "$empty" -ge 20 ] && { _wt_lock_break "$lock" ""; empty=0; continue; }
    else
      empty=0
      if _wt_lock_stale "$lock" "$o"; then _wt_lock_break "$lock" "$o"; continue; fi
    fi
    if [ "$waited" -ge 50 ]; then          # tenths of a second slept: 5 s
      refuse "task: record $key is locked by another task write ($(wiki_safe "$lock"): ${o:-no owner yet}); waited 5 s, nothing was written. If no task command is running, remove it: rm -r $(_wt_q "$lock")"
    fi
    if sleep 0.1 2>/dev/null; then waited=$((waited + 1)); else sleep 1; waited=$((waited + 10)); fi
  done
}
_wt_lock_mine() {  # 0 when the lock this run took is still this run's
  [ -n "$WT_LOCK" ] && [ "$(_wt_owner "$WT_LOCK")" = "$WT_LOCK_ME" ]
}
_wt_unlock() {  # releases the lock this run holds, if it is still this run's
  [ -n "$WT_LOCK" ] || return 0
  _wt_lock_mine && rm -rf -- "$WT_LOCK"
  WT_LOCK="" WT_LOCK_ME=""
}
_wt_on_exit() {  # the EXIT trap: the lock goes, then the dispatcher's own trap runs
  local rc=$?
  _wt_unlock
  if command -v wiki_on_exit > /dev/null 2>&1; then (exit "$rc"); wiki_on_exit; fi
  return "$rc"
}

# --- Transforms: one file in, one file out; CRs dropped ------------------------------------------

# _wt_x_insert <in> <out> <heading> <line>: <line> at the end of the section (the plan's insert_under)
_wt_x_insert() {
  WIKI_H="$3" WIKI_L="$4" LC_ALL=C awk '
    BEGIN { h = ENVIRON["WIKI_H"]; l = ENVIRON["WIKI_L"] }
    NR == 1 && sub(/^\357\273\277/, "") && /^\r?$/ { next }
    { sub(/\r$/, "") }
    $0 == h { ins = 1; print; next }
    ins && /^## / { if (!done) print l; done = 1; for (i = 0; i < nb; i++) print ""; nb = 0; ins = 0; print; next }
    ins && /^[ \t]*$/ { nb++; next }
    ins { for (i = 0; i < nb; i++) print ""; nb = 0; print; next }
    { print }
    END { if (ins) { if (!done) print l; for (i = 0; i < nb; i++) print "" } }' < "$1" > "$2"
}
# _wt_x_replace <in> <out> <section heading> <old line> <new line>: the first line equal to <old>
# within that section becomes <new>; a line elsewhere is left as it is [R1-19 review]
_wt_x_replace() {
  WIKI_H="$3" WIKI_O="$4" WIKI_N="$5" LC_ALL=C awk '
    BEGIN { h = ENVIRON["WIKI_H"]; o = ENVIRON["WIKI_O"]; n = ENVIRON["WIKI_N"] }
    NR == 1 && sub(/^\357\273\277/, "") && /^\r?$/ { next }
    { sub(/\r$/, "") }
    /^## / { sec = ($0 == h); print; next }
    sec && !done && $0 == o { print n; done = 1; next }
    { print }' < "$1" > "$2"
}
# _wt_x_fm <in> <out> <key> <value>: the frontmatter line "<key>: <value>" (replaced, else added last)
_wt_x_fm() {
  WIKI_K="$3" WIKI_V="$4" LC_ALL=C awk '
    BEGIN { k = ENVIRON["WIKI_K"]; v = ENVIRON["WIKI_V"] }
    NR == 1 && sub(/^\357\273\277/, "") && /^\r?$/ { next }
    { sub(/\r$/, "") }
    ++ln == 1 && $0 == "---" { fm = 1; print; next }
    fm && $0 == "---" { if (!done) print k ": " v; done = 1; fm = 0; print; next }
    fm && !done && index($0, k ":") == 1 { print k ": " v; done = 1; next }
    { print }' < "$1" > "$2"
}
# _wt_x_cp <in> <out> <branch> <line>: this branch's Continue Point block holds <line>, replaced in
# place, else inserted in branch order (the plan's set_continue) [RT-06]
_wt_x_cp() {
  WIKI_B="### $3" WIKI_L="$4" LC_ALL=C awk '
    BEGIN { b = ENVIRON["WIKI_B"]; l = ENVIRON["WIKI_L"] }
    function emit() { print b; print l; print ""; done = 1 }
    NR == 1 && sub(/^\357\273\277/, "") && /^\r?$/ { next }
    { sub(/\r$/, "") }
    /^## / { if (incp && !done) emit(); incp = ($0 == "## Continue Point"); skip = 0; print; next }
    incp && /^### / { skip = 0
                      if ($0 == b) { print; print l; done = 1; skip = 1; next }
                      if (!done && $0 > b) emit() }
    skip { if ($0 ~ /^[ \t]*$/) { skip = 0; print }; next }   # drop this branch'"'"'s old line, keep the separator
    { print }
    END { if (incp && !done) { print b; print l } }' < "$1" > "$2"
}

# _wt_guard <old> <new> [<line that may go>...]: 0 when every non-blank line of <old> (the record as
# read, CRs and a BOM aside) is still in <new> as often (bar one removal per allowed line); else
# names what would be lost and returns 1
_wt_guard() {
  local old="$1" new="$2" allowed=""
  shift 2
  [ $# -gt 0 ] && allowed="$(printf '%s\n' "$@")"
  case "$old" in /*) ;; *) old="./$old" ;; esac
  case "$new" in /*) ;; *) new="./$new" ;; esac
  WIKI_A="$allowed" LC_ALL=C awk '
    BEGIN { n = split(ENVIRON["WIKI_A"], a, "\n"); for (i = 1; i <= n; i++) if (a[i] != "") ok[a[i]]++ }
    FNR == 1 && sub(/^\357\273\277/, "") && /^\r?$/ { next }
    { sub(/\r$/, "") }
    /^[ \t]*$/ { next }
    FILENAME == ARGV[1] { c[$0]++; if (!($0 in seen)) { seen[$0] = 1; ord[++m] = $0 }; next }
    { d[$0]++ }
    END { for (i = 1; i <= m; i++) { s = ord[i]; if (d[s] + ok[s] < c[s]) { print "would lose: " s; bad = 1 } }; exit bad }' "$old" "$new" >&2
}

# --- Entries ---------------------------------------------------------------------------------

_wt_section_of() {  # <letter>: its section heading
  case "$1" in R) echo "## Task Ground Rules" ;; D) echo "## Task Decisions" ;; Q) echo "## Open Questions" ;; N) echo "## Agent Notes" ;; esac
}

# _wt_find_text <file> <letter> <normalized text>: the first entry of that letter (in its section)
# whose text, normalized, equals it: "<in|struck><TAB><id><TAB><by><TAB><line>"; nothing when
# none. The text is what follows "<ID> · <date> · <by> · ", a strike's suffix, a trailing backlink
# "(from <key> <ID>)" and a decision's home (the text after the last " → " when it is a home) aside.
_wt_find_text() {
  WIKI_S="$(_wt_section_of "$2")" WIKI_X="$3" LC_ALL=C awk -v L="$2" '
    function norm(t) { gsub(/ +/, " ", t); sub(/^ /, "", t); sub(/ $/, "", t); return t }
    function body(s,   t, i, p) {
      t = s; sub(/^- (~~)?[RDQN][0-9]+ \302\267 [^ ]+ \302\267 /, "", t)
      by = ""; if (t ~ /^(user|agent) \302\267 /) { by = substr(t, 1, index(t, " ") - 1); sub(/^(user|agent) \302\267 /, "", t) }
      if (s ~ /^- ~~/) { p = 0; for (i = length(t) - 6; i > 0; i--) if (substr(t, i, 7) == "~~ \342\200\224 ") { p = i; break }
                         if (p) t = substr(t, 1, p - 1) }
      if (L == "D") { p = 0; for (i = length(t) - 4; i > 0; i--) if (substr(t, i, 5) == " \342\206\222 ") { p = i; break }
                      if (p && substr(t, p + 5) ~ HOMERE) t = substr(t, 1, p - 1) }
      sub(/ \(from [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[a-z0-9-]+ [RDQN][0-9]+\)$/, "", t)
      return norm(t) }
    BEGIN { h = ENVIRON["WIKI_S"]; x = ENVIRON["WIKI_X"]
      HOMERE = "^(task|session|AD-[0-9]+|AD candidate \\(deferred\\)|AD declined \\([0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]\\)|wiki candidate \\(deferred\\)|IMP-[A-Za-z0-9._-]+)$"
      sub(/ \(from [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[a-z0-9-]+ [RDQN][0-9]+\)$/, "", x) }
    NR == 1 && sub(/^\357\273\277/, "") && /^\r?$/ { next }
    { sub(/\r$/, "") }
    /^## / { sec = ($0 == h); next }
    sec && $0 ~ ("^- (~~)?" L "[0-9]+ \302\267 ") {
      if (body($0) == x) { id = $0; sub(/^- (~~)?/, "", id); sub(/ .*$/, "", id)
                           print (($0 ~ /^- ~~/) ? "struck" : "in") "\t" id "\t" by "\t" $0; exit } }' < "$1"
}

# _wt_find_id <file> <id>: the lines of that entry in its section, "<in|struck><TAB><line>"
_wt_find_id() {
  WIKI_S="$(_wt_section_of "${2%%[0-9]*}")" LC_ALL=C awk -v id="$2" '
    BEGIN { h = ENVIRON["WIKI_S"] }
    NR == 1 && sub(/^\357\273\277/, "") && /^\r?$/ { next }
    { sub(/\r$/, "") }
    /^## / { sec = ($0 == h); next }
    sec && (index($0, "- " id " \302\267 ") == 1) { print "in\t" $0; next }
    sec && (index($0, "- ~~" id " ") == 1 || index($0, "- ~~" id "~~") == 1) { print "struck\t" $0 }' < "$1"
}

# _wt_one_id <command> <id> <hits>: 1 (said why) when the entry appears more than once, in any
# state: a merge gone wrong, which task merge --repair resolves; a write never picks one
_wt_one_id() {
  local n
  n="$(printf '%s\n' "$3" | LC_ALL=C grep -c .)"
  [ "$n" -le 1 ] && return 0
  wiki_err "task $1: $2 appears $n times in $(wiki_safe "$(_wt_rel "$WT_KEY")") (a merge gone wrong: task merge --repair $WT_KEY). Nothing was written."
  return 1
}

# _wt_next_id <letter> <key> <this file>: the highest ID of that letter across every copy (the
# bases, every ref merged into no base, the worktrees; and the refs the copies' Continue Point
# headings name, when the readers left them out), compacted stubs included, plus 1. A read that
# fails exits 1: an ID is never allocated on a partial read [R1-19 review].
_wt_next_id() {  # sets WT_NEXT
  wiki_rt
  wiki_all_copies --distinct --all "_tasks/$2.md" > "$RT/ids.all" ||
    internal_error "cannot read every copy of $2 to number the entry (git's message is above)"
  strip_cr "$3" >> "$RT/ids.all" || internal_error "cannot read $(wiki_safe "$3")"
  _wt_cp_ref_texts "$2" >> "$RT/ids.all"
  WT_NEXT="$(LC_ALL=C awk -v L="$1" '
    match($0, "^- (~~)?" L "[0-9]+([ ~]|$)") { s = substr($0, RSTART, RLENGTH); gsub(/[^0-9]/, "", s); if (s + 0 > m) m = s + 0 }
    END { print m + 1 }' < "$RT/ids.all")" || internal_error "numbering the entry failed"
}
# _wt_cp_ref_texts <key>: the record's text on refs/heads/<b> and refs/remotes/<remote>/<b> for
# each branch <b> a Continue Point heading in $RT/ids.all names, when the readers' --all set left
# the ref out (it is merged into a base). Exits 1 when git fails.
_wt_cp_ref_texts() {
  local key="$1" pats="" b r refs want out
  wiki_bases_load || internal_error "cannot read the bases (git's message is above)"
  wiki_candidate_refs_load --all || internal_error "cannot list the refs (git's message is above)"
  while IFS= read -r b; do
    case "$b" in ''|*[!A-Za-z0-9._/@+-]*|-*|*..*) continue ;; esac
    pats="$pats refs/heads/$b"
    while IFS= read -r r; do [ -n "$r" ] && pats="$pats refs/remotes/$r/$b"; done <<EOF
$WIKI_REMOTES
EOF
  done <<EOF
$(LC_ALL=C sed -n 's/^### //p' "$RT/ids.all" | LC_ALL=C sort -u)
EOF
  [ -n "$pats" ] || return 0
  # shellcheck disable=SC2086
  refs="$(wiki_git for-each-ref --format='%(refname)' $pats)" || internal_error "git for-each-ref failed (the branches the record names)"
  want="$(WIKI_P="$pats" WIKI_A="$WIKI_CANDIDATES_ALL" LC_ALL=C awk 'BEGIN { n = split(ENVIRON["WIKI_P"], p, " "); for (i = 1; i <= n; i++) w[p[i]] = 1
      m = split(ENVIRON["WIKI_A"], a, "\n"); for (i = 1; i <= m; i++) have[a[i]] = 1 }
    ($0 in w) && !($0 in have) { print }' <<EOF
$refs
EOF
)"
  [ -n "$want" ] || return 0
  out="$(printf '%s\n' "$want" | WIKI_CP="$WIKI_TOP_REL/_tasks/$key.md" LC_ALL=C awk '{ print $0 ":" ENVIRON["WIKI_CP"] }' |
    wiki_git cat-file --batch-check='%(objectname) %(objecttype)')" || internal_error "git cat-file failed (the branches the record names)"
  out="$(printf '%s\n' "$out" | LC_ALL=C awk '$2 == "blob" { print $1 }')"
  [ -n "$out" ] || return 0
  printf '%s\n' "$out" | wiki_git cat-file --batch='%(objecttype) %(objectsize)' | LC_ALL=C tr '\000' '\001' | LC_ALL=C awk '
    need < 0 || need == "" { if ($0 ~ /^[a-z]+ [0-9]+$/) need = $2 + 1; else if ($0 ~ / missing$/) { bad = 1 }; next }
    { need -= length($0) + 1; sub(/\r$/, ""); if (need > 0) print; else { if ($0 != "") print; need = -1 } }
    END { exit bad }' || internal_error "cannot read a copy of $key on a branch it names (a blob was never fetched into this partial clone?)"
}

# --- Writing one record ------------------------------------------------------------------------

# _wt_begin_write: under the key's lock: reads WT_FILE once into $RT/w.raw (the bytes, for the
# compare-and-swap and the loss guard) and $RT/w.0 (its text, CRs dropped); refuses a link on its
# path (3), a NUL byte (1, naming the line) and a repeated frontmatter key (3).
_wt_begin_write() {
  local n
  wiki_rt
  WT_STEP=0 WT_CHECKS="" WT_ALLOWS=""
  _wt_no_links_here "$WT_KEY"
  [ -f "$WT_FILE" ] && [ ! -L "$WT_FILE" ] ||
    refuse "task: $(wiki_safe "$(_wt_rel "$WT_KEY")") is gone (moved or removed while this ran); nothing was written"
  cp -p -- "$WT_FILE" "$RT/w.raw" || internal_error "cannot read $(wiki_safe "$WT_FILE")"
  if [ "$(LC_ALL=C tr -cd '\000' < "$RT/w.raw" | wc -c | tr -d ' ')" -gt 0 ]; then
    n="$(LC_ALL=C tr '\000' '\001' < "$RT/w.raw" | LC_ALL=C grep -n "$WT_MARK" | head -1 | cut -d: -f1)"
    internal_error "$(_wt_rel "$WT_KEY") holds a NUL byte (line ${n:-?}); a write would lose the rest of that line, so nothing was written: remove it by hand"
  fi
  n="$(LC_ALL=C awk 'NR == 1 && sub(/^\357\273\277/, "") && /^\r?$/ { next } { sub(/\r$/, "") }
    ++ln == 1 && $0 == "---" { fm = 1; next } fm && $0 == "---" { exit }
    fm { k = $0; sub(/:.*$/, "", k); if (seen[k]++ == 1) d = d (d == "" ? "" : ", ") k }
    END { print d }' < "$RT/w.raw")"
  [ -z "$n" ] || refuse "task: the frontmatter of $(wiki_safe "$(_wt_rel "$WT_KEY")") holds $(wiki_safe "$n") more than once; which one counts is unclear, so nothing was written. Keep one of each by hand."
  strip_cr "$RT/w.raw" > "$RT/w.0" || internal_error "cannot read $(wiki_safe "$WT_FILE")"
}
_wt_step() {  # <transform> <args>...: $RT/w.<n> -> $RT/w.<n+1>
  local fn="$1" a="$RT/w.$WT_STEP" b
  shift
  WT_STEP=$((WT_STEP + 1)); b="$RT/w.$WT_STEP"
  "$fn" "$a" "$b" "$@" || internal_error "rebuilding the record failed"
}
_wt_cur() { printf '%s' "$RT/w.$WT_STEP"; }
_wt_check() { WT_CHECKS="$WT_CHECKS$1$WIKI_NL"; }
_wt_allow() { WT_ALLOWS="$WT_ALLOWS$1$WIKI_NL"; }
_wt_fm_get() {  # <file> <key>: the frontmatter value (the first time the key is read)
  LC_ALL=C awk -v k="$2" 'NR == 1 && sub(/^\357\273\277/, "") && /^\r?$/ { next } { sub(/\r$/, "") }
    ++ln == 1 && $0 == "---" { fm = 1; next } fm && $0 == "---" { exit }
    fm && index($0, k ":") == 1 { v = substr($0, length(k) + 2); sub(/^[ \t]+/, "", v); sub(/[ \t]+$/, "", v); print v; exit }' < "$1"
}
_wt_fm_line() {  # <file> <key>: the frontmatter line itself
  LC_ALL=C awk -v k="$2" 'NR == 1 && sub(/^\357\273\277/, "") && /^\r?$/ { next } { sub(/\r$/, "") }
    ++ln == 1 && $0 == "---" { fm = 1; next } fm && $0 == "---" { exit }
    fm && index($0, k ":") == 1 { print; exit }' < "$1"
}

# _wt_prelude <reopen: yes|no>: the steps every write shares: the auto-attach block, and the reopen
_wt_prelude() {
  local st old line
  if [ "$WT_ATTACH" = true ]; then
    _wt_clock
    line="- $WT_NOW $_WT_DOT attached to this branch; next step not recorded yet $_WT_DOT checkpoint: -"
    _wt_step _wt_x_cp "$WT_BRANCH" "$line"
    _wt_check "### $WT_BRANCH"; _wt_check "$line"
    WT_DID_ATTACH=true
  fi
  if [ "$1" = yes ]; then
    st="$(_wt_fm_get "$(_wt_cur)" status)"
    case "$st" in
      done|abandoned)
        _wt_clock
        old="$(_wt_fm_line "$(_wt_cur)" status)"
        _wt_step _wt_x_fm status active
        [ -n "$old" ] && _wt_allow "$old"
        line="- $WT_NOW $_WT_DOT reopened $_WT_DOT promoted: - $_WT_DOT retired: - $_WT_DOT carried: -"
        _wt_step _wt_x_insert "## Close-out" "$line"
        _wt_check "status: active"; _wt_check "$line"
        WT_DID_REOPEN="$st" ;;
    esac
  fi
  return 0
}

# _wt_finish: the loss guard against the record as read, the compare-and-swap (the record still
# holds what was read; the lock is still this run's), then wiki_write_checked. 0 written and read
# back; exits 1 otherwise, nothing written (or, past the rename, the line that is missing named).
_wt_finish() {
  local allows=() l
  while IFS= read -r l; do [ -n "$l" ] && allows[${#allows[@]}]="$l"; done <<EOF
$WT_ALLOWS
EOF
  if [ -e "$RT/w.raw" ]; then
    _wt_guard "$RT/w.raw" "$(_wt_cur)" ${allows[@]+"${allows[@]}"} ||
      internal_error "the change would drop the lines above from $(_wt_rel "$WT_KEY"); nothing was written"
    cmp -s -- "$WT_FILE" "$RT/w.raw" ||
      internal_error "$(_wt_rel "$WT_KEY") changed while this write was prepared (a write outside the tool?); nothing was written: run the command again"
  else
    [ ! -e "$WT_FILE" ] || internal_error "$(_wt_rel "$WT_KEY") appeared while this write was prepared; nothing was written"
  fi
  _wt_lock_mine || internal_error "the lock on $WT_KEY is no longer this run's (it was broken as stale); nothing was written: run the command again"
  set --
  while IFS= read -r l; do [ -n "$l" ] && set -- "$@" "$l"; done <<EOF
$WT_CHECKS
EOF
  wiki_write_checked "$WT_FILE" "$@" < "$(_wt_cur)" ||
    internal_error "the write did not land in $(wiki_safe "$WT_FILE"); see above"
  return 0
}

# _wt_report: what the shared steps did, then the budgets (W22, never refused)
_wt_report() {
  local rel
  rel="$(_wt_rel "$WT_KEY")"
  if [ "${WT_DID_ATTACH:-}" = true ]; then
    echo "attached $WT_KEY to branch $(wiki_safe "$WT_BRANCH") (the first write on this branch); setup memory commit:"
    echo "  git -C $(_wt_q "$WIKI_TOP") add -- $(_wt_q "$rel") && git -C $(_wt_q "$WIKI_TOP") commit -m $(_wt_q "docs(memory): attach $WT_KEY") -- $(_wt_q "$rel")"
  fi
  [ -n "${WT_DID_REOPEN:-}" ] && echo "reopened $WT_KEY (it was ${WT_DID_REOPEN}): status active, a Close-out \"reopened\" line"
  _wt_budget_report "$WT_FILE"
  return 0
}
_wt_budget_report() {  # <file>: W22 at write time
  local rec info hard size rules
  wiki_budget rec wiki-record task; wiki_budget hard wiki-record rules-in-force; wiki_budget info wiki-record rules-in-force-info
  size="$(strip_cr "$1" | wc -c | tr -d ' ')"
  rules="$(strip_cr "$1" | LC_ALL=C awk '/^## / { s = ($0 == "## Task Ground Rules"); next } s && /^- R[0-9]+ \302\267 / { n += length($0) + 1 } END { print n + 0 }')"
  if [ "$rules" -gt "$hard" ]; then
    wiki_err "W22 warning: the rules in force are $rules B, over the $hard B the digest prints whole; consolidate now: lift two related rules and add one merged rule (task lift, task rule)"
  elif [ "$rules" -ge "$info" ]; then
    wiki_err "W22 info: the rules in force are $rules B (lint reports from $info B; the digest prints up to $hard B): consider consolidating (lift two, add one merged rule)"
  fi
  if [ "$size" -gt "$rec" ]; then
    wiki_err "W22 warning: the record is $size B, over its $rec B budget: run task compact --task $WT_KEY to move struck entries and older Sessions lines to the archive"
  fi
}

_wt_loosening() {  # <text>: prints the first loosening word, 0 when there is one (W24)
  WIKI_T="$1" LC_ALL=C awk 'BEGIN { t = " " tolower(ENVIRON["WIKI_T"]) " "
    n = split("skip|disable|no test|without review|--no-verify", w, "|")
    for (i = 1; i <= n; i++) { p = index(t, w[i]); while (p) { c = substr(t, p - 1, 1)
        if (w[i] ~ /^-/ || c !~ /[a-z0-9]/) { print w[i]; exit 0 }
        q = index(substr(t, p + 1), w[i]); p = q ? p + q : 0 } }
    exit 1 }'
}
_wt_w24() {  # <id> <text>
  local w
  w="$(_wt_loosening "$2")" || return 0
  wiki_err "W24: $1 holds a loosening word ('$w'). A rule that loosens a control (tests, review, security) needs the user's fresh confirmation: confirm it with the user before acting on it, and never carry it into another session without that."
}

# _wt_lock_write: the write commands' common start: the key's lock, then the record re-checked
_wt_lock_write() {
  wiki_budgets_load; wiki_rt; _wt_clock
  _wt_lock "$WT_KEY"
}

# --- Commands ----------------------------------------------------------------------------------

# Every command parses its own options from WT_ARGS (the arguments but --task); an argument at
# or past WT_NOPT came after "--" and is text, never an option. A usage error never prints the
# argument it is about.

_wt_cmd_add() {  # <letter> <command>: rule, decide, question, note
  local L="$1" cmd="$2" text="" by home="task" reinstate=false raw="" i a byset=false
  case "$L" in N) by=agent ;; *) by=user ;; esac
  i=0
  while [ $i -lt ${#WT_ARGS[@]} ]; do
    a="${WT_ARGS[$i]}"
    [ $i -ge $WT_NOPT ] && a="$WT_MARK$a"
    case "$a" in
      --by) i=$((i + 1)); [ $i -lt ${#WT_ARGS[@]} ] || usage_error "task $cmd: --by needs user or agent"; _wt_by "${WT_ARGS[$i]}"; by="${WT_ARGS[$i]}"; byset=true ;;
      --home) [ "$L" = D ] || usage_error "task $cmd: --home is decide's"
              i=$((i + 1)); [ $i -lt ${#WT_ARGS[@]} ] || usage_error "task $cmd: --home needs a home"; home="${WT_ARGS[$i]}" ;;
      --reinstate) reinstate=true ;;
      --*) usage_error "task $cmd: an unknown option (--by, --reinstate$( [ "$L" = D ] && echo ", --home"))" ;;
      *) [ -z "$raw" ] || usage_error "task $cmd: one text only (quote it)"; raw="${a#"$WT_MARK"}"; [ -n "$raw" ] || usage_error "task $cmd: the text is empty" ;;
    esac
    i=$((i + 1))
  done
  [ -n "$raw" ] || usage_error "task: usage: task $cmd \"<text>\""
  _wt_text text "$cmd text" "$raw" 380 entry
  if [ "$L" = D ]; then
    _wt_secret "home" "$home"
    _wt_home_ok "$home" || usage_error "task decide: --home takes task, session, AD-<n>, \"AD candidate (deferred)\", \"AD declined (<date>)\", \"wiki candidate (deferred)\" or IMP-<id>"
  fi
  _wt_target_write
  _wt_lock_write
  _wt_add_locked "$L" "$cmd" "$text" "$by" "$home" "$reinstate" "$byset"
}
_wt_add_locked() {
  local L="$1" cmd="$2" text="$3" by="$4" home="$5" reinstate="$6" byset="$7" found st id fby line n sect old new
  sect="$(_wt_section_of "$L")"
  _wt_begin_write
  found="$(_wt_find_text "$RT/w.0" "$L" "$text")" || internal_error "reading the record failed"
  if [ -n "$found" ]; then
    st="${found%%"$WIKI_TAB"*}"; id="${found#*"$WIKI_TAB"}"; fby="${id#*"$WIKI_TAB"}"; id="${id%%"$WIKI_TAB"*}"
    old="${fby#*"$WIKI_TAB"}"; fby="${fby%%"$WIKI_TAB"*}"
    if [ "$st" = in ]; then
      if [ "$by" = user ] && [ "$byset" = true ] && [ "$fby" = agent ] && { [ "$L" = R ] || [ "$L" = D ]; }; then
        _wt_confirm_line "$id" "$old"; return 0           # a user restating an agent's entry confirms it [R1-19 review]
      fi
      echo "$id: already recorded in $(_wt_rel "$WT_KEY"); nothing written"
      return 0
    fi
    if [ "$reinstate" = false ]; then
      case "$L" in
        R|D) refuse "task $cmd: $id holds this text and is struck ($( [ "$L" = R ] && echo lifted || echo superseded)). A struck entry comes back only on the user's word: run again with --reinstate to record it as a new entry. Nothing was written." ;;
        *) echo "$id: already recorded in $(_wt_rel "$WT_KEY") ($( [ "$L" = Q ] && echo resolved || echo pruned)); nothing written. To record it again as a new entry: --reinstate"
           return 0 ;;
      esac
    fi
  fi
  _wt_next_id "$L" "$WT_KEY" "$WT_FILE"
  id="$L$WT_NEXT"
  line="- $id $_WT_DOT $WT_TODAY $_WT_DOT $by $_WT_DOT $text"
  [ "$L" = D ] && line="$line $_WT_ARROW $home"
  [ "$(printf '%s' "$line" | wc -c | tr -d ' ')" -le 400 ] || refuse "task $cmd: the entry would be over 400 B; shorten the text. Nothing was written."
  _wt_prelude yes
  _wt_step _wt_x_insert "$sect" "$line"
  _wt_check "$line"
  _wt_finish
  echo "$id: recorded in $(_wt_rel "$WT_KEY")"
  _wt_report
  [ "$L" = R ] && _wt_w24 "$id" "$text"
  [ "$L" = R ] && [ "$by" = agent ] && echo "$id is unconfirmed: it binds only after the user confirms it (task confirm $id)"
  return 0
}

# _wt_confirm_line <id> <line>: rewrites the <by> field of that in-force line from agent to user,
# by position (the third field), never inside the text [R1-19 review]; the write is begun
_wt_confirm_line() {
  local id="$1" old="$2" new sect
  new="$(WIKI_L="$old" LC_ALL=C awk 'BEGIN { s = ENVIRON["WIKI_L"]
    if (!match(s, /^- [RD][0-9]+ \302\267 [^ ]+ \302\267 agent \302\267 /)) exit 1
    h = substr(s, 1, RLENGTH); sub(/agent \302\267 $/, "user \302\267 ", h); printf "%s", h substr(s, RLENGTH + 1) }')" || {
    echo "$id: already confirmed (by user) in $(_wt_rel "$WT_KEY"); nothing written"; return 0; }
  sect="$(_wt_section_of "${id%%[0-9]*}")"
  _wt_prelude yes
  _wt_step _wt_x_replace "$sect" "$old" "$new"
  _wt_check "$new"; _wt_allow "$old"
  _wt_finish
  echo "$id: confirmed"
  _wt_report
}

_wt_cmd_strike() {  # <letter> <command> <verb>: lift, supersede, resolve, prune
  local L="$1" cmd="$2" verb="$3" id="" why="" by="" i a
  i=0
  while [ $i -lt ${#WT_ARGS[@]} ]; do
    a="${WT_ARGS[$i]}"
    [ $i -ge $WT_NOPT ] && a="$WT_MARK$a"
    case "$a" in
      --by) [ "$cmd" = supersede ] || usage_error "task $cmd: --by is supersede's"
            i=$((i + 1)); [ $i -lt ${#WT_ARGS[@]} ] || usage_error "task supersede: --by needs D<m>"; by="${WT_ARGS[$i]}" ;;
      --*) usage_error "task $cmd: an unknown option" ;;
      *) a="${a#"$WT_MARK"}"; if [ -z "$id" ]; then id="$a"; elif [ -z "$why" ]; then why="$a"; else usage_error "task $cmd: too many arguments (quote the text)"; fi ;;
    esac
    i=$((i + 1))
  done
  case "$cmd" in
    supersede) [ -n "$id" ] && [ -n "$by" ] && [ -n "$why" ] || usage_error "task: usage: task supersede D<n> --by D<m> \"<why>\""
               _wt_id_ok D "$by" || usage_error "task supersede: --by takes a decision ID (D<m>)" ;;
    resolve) [ -n "$id" ] && [ -n "$why" ] || usage_error "task: usage: task resolve Q<n> \"<answer>\"" ;;
    *) [ -n "$id" ] && [ -n "$why" ] || usage_error "task: usage: task $cmd $L<n> \"<why>\"" ;;
  esac
  _wt_id_ok "$L" "$id" || usage_error "task $cmd: the first argument is not a $L<n> ID"
  [ "$id" != "$by" ] || usage_error "task supersede: a decision cannot supersede itself"
  _wt_text why "$( [ "$cmd" = resolve ] && echo answer || echo reason)" "$why" 300
  _wt_target_write
  _wt_lock_write
  _wt_strike_locked "$L" "$cmd" "$verb" "$id" "$why" "$by"
}
_wt_strike_locked() {
  local L="$1" cmd="$2" verb="$3" id="$4" why="$5" by="$6" hits n old new suffix bys sect back
  sect="$(_wt_section_of "$L")"
  _wt_begin_write
  hits="$(_wt_find_id "$RT/w.0" "$id")" || internal_error "reading the record failed"
  _wt_one_id "$cmd" "$id" "$hits" || { WIKI_EXITING=true; exit 3; }
  n="$(printf '%s' "$hits" | LC_ALL=C grep -c "^in$WIKI_TAB")"
  if [ "$n" -eq 0 ]; then
    if printf '%s' "$hits" | LC_ALL=C grep -q "^struck$WIKI_TAB"; then
      echo "$id: already struck in $(_wt_rel "$WT_KEY"); nothing written"
      return 0
    fi
    refuse "task $cmd: no $id in $(wiki_safe "$(_wt_rel "$WT_KEY")"). Nothing was written."
  fi
  if [ "$cmd" = supersede ]; then
    bys="$(_wt_find_id "$RT/w.0" "$by")" || internal_error "reading the record failed"
    printf '%s' "$bys" | LC_ALL=C grep -q "^in$WIKI_TAB" ||
      refuse "task supersede: $by is not a decision in force in $(wiki_safe "$(_wt_rel "$WT_KEY")") (record it first: task decide). Nothing was written."
    suffix="superseded by $by ($WT_TODAY): $why"
  else
    suffix="$verb $WT_TODAY: $why"
  fi
  old="$(printf '%s\n' "$hits" | LC_ALL=C sed -n "s/^in$WIKI_TAB//p")"
  new="- ~~${old#- }~~ $_WT_MDASH $suffix"
  _wt_prelude yes
  _wt_step _wt_x_replace "$sect" "$old" "$new"
  _wt_check "$new"; _wt_allow "$old"
  _wt_finish
  # read back by ID: one line, struck [R1-19 review]
  back="$(_wt_find_id "$WT_FILE" "$id")"
  [ "$(printf '%s\n' "$back" | LC_ALL=C grep -c .)" -eq 1 ] && case "$back" in struck"$WIKI_TAB"*) true ;; *) false ;; esac ||
    internal_error "$id is not struck in $(_wt_rel "$WT_KEY") after the write"
  echo "$id: $( [ "$cmd" = supersede ] && echo "superseded by $by" || echo "$verb") in $(_wt_rel "$WT_KEY")"
  _wt_report
  return 0
}

_wt_cmd_inplace() {  # confirm R<n> | home D<n> <home>
  local cmd="$1" id="" home="" i a
  i=0
  while [ $i -lt ${#WT_ARGS[@]} ]; do
    a="${WT_ARGS[$i]}"
    [ $i -ge $WT_NOPT ] && a="$WT_MARK$a"
    case "$a" in
      --*) usage_error "task $cmd: an unknown option" ;;
      *) a="${a#"$WT_MARK"}"; if [ -z "$id" ]; then id="$a"; elif [ -z "$home" ] && [ "$cmd" = home ]; then home="$a"; else usage_error "task $cmd: too many arguments"; fi ;;
    esac
    i=$((i + 1))
  done
  if [ "$cmd" = confirm ]; then
    [ -n "$id" ] && _wt_id_ok R "$id" || usage_error "task: usage: task confirm R<n>"
  else
    [ -n "$id" ] && [ -n "$home" ] && _wt_id_ok D "$id" || usage_error "task: usage: task home D<n> <home>"
    _wt_secret home "$home"
    _wt_home_ok "$home" || usage_error "task home: the home is task, session, AD-<n>, \"AD candidate (deferred)\", \"AD declined (<date>)\", \"wiki candidate (deferred)\" or IMP-<id>"
  fi
  _wt_target_write
  _wt_lock_write
  _wt_inplace_locked "$cmd" "$id" "$home"
}
_wt_inplace_locked() {
  local cmd="$1" id="$2" home="$3" hits n old new
  _wt_begin_write
  hits="$(_wt_find_id "$RT/w.0" "$id")" || internal_error "reading the record failed"
  _wt_one_id "$cmd" "$id" "$hits" || { WIKI_EXITING=true; exit 3; }
  n="$(printf '%s' "$hits" | LC_ALL=C grep -c "^in$WIKI_TAB")"
  if [ "$n" -eq 0 ]; then
    if printf '%s' "$hits" | LC_ALL=C grep -q "^struck$WIKI_TAB"; then
      refuse "task $cmd: $id is struck in $(wiki_safe "$(_wt_rel "$WT_KEY")"); only an entry in force can be $( [ "$cmd" = confirm ] && echo confirmed || echo "given a home"). Nothing was written."
    fi
    refuse "task $cmd: no $id in $(wiki_safe "$(_wt_rel "$WT_KEY")"). Nothing was written."
  fi
  old="$(printf '%s\n' "$hits" | LC_ALL=C sed -n "s/^in$WIKI_TAB//p")"
  if [ "$cmd" = confirm ]; then _wt_confirm_line "$id" "$old"; return 0; fi
  # the home is the text after the last " → " only when that text is a home; else it is appended
  new="$(WIKI_L="$old" WIKI_H="$home" LC_ALL=C awk 'BEGIN { s = ENVIRON["WIKI_L"]; a = " \342\206\222 "; p = 0
    re = "^(task|session|AD-[0-9]+|AD candidate \\(deferred\\)|AD declined \\([0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]\\)|wiki candidate \\(deferred\\)|IMP-[A-Za-z0-9._-]+)$"
    for (i = length(s) - 4; i > 0; i--) if (substr(s, i, 5) == a) { p = i; break }
    if (p && substr(s, p + 5) ~ re) s = substr(s, 1, p - 1)
    printf "%s", s a ENVIRON["WIKI_H"] }')"
  if [ "$new" = "$old" ]; then echo "$id: its home is $home already; nothing written"; return 0; fi
  [ "$(printf '%s' "$new" | wc -c | tr -d ' ')" -le 460 ] || refuse "task $cmd: the entry would be too long. Nothing was written."
  _wt_prelude yes
  _wt_step _wt_x_replace "$(_wt_section_of D)" "$old" "$new"
  _wt_check "$new"; _wt_allow "$old"
  _wt_finish
  echo "$id: home $home in $(_wt_rel "$WT_KEY")"
  _wt_report
  return 0
}

_wt_checkpoint() {  # <record file>: "<plan> [CHECKPOINT <date>]" of the plan's last checkpoint, else -
  local plan f
  plan="$(_wt_fm_get "$1" plan)"
  case "$plan" in ''|-|/*|*..*) echo -; return 0 ;; esac
  f="$WIKI_ROOT/$plan"
  wiki_regular_file "$f" || { echo -; return 0; }
  WIKI_P="$plan" LC_ALL=C awk '{ sub(/\r$/, "") }
    match($0, /^> \*\*\[CHECKPOINT [^]]*\]/) { c = substr($0, 5, RLENGTH - 4) }
    END { if (c == "") print "-"; else print ENVIRON["WIKI_P"] " " c }' < "$f" | LC_ALL=C tr '\000-\037' '?'
}

_wt_cmd_continue() {
  local raw="" text i a
  i=0
  while [ $i -lt ${#WT_ARGS[@]} ]; do
    a="${WT_ARGS[$i]}"
    [ $i -ge $WT_NOPT ] && a="$WT_MARK$a"
    case "$a" in
      --*) usage_error "task continue: an unknown option" ;;
      *) [ -z "$raw" ] || usage_error "task continue: one line only (quote it)"; raw="${a#"$WT_MARK"}" ;;
    esac
    i=$((i + 1))
  done
  [ -n "$raw" ] || usage_error "task: usage: task continue \"<next step>\""
  _wt_text text "next step" "$raw" 200
  _wt_target_write
  [ "$WT_TASKBR" = true ] || refuse "task continue: a Continue Point belongs to a task branch, and $( [ -n "$WT_BRANCH" ] && echo "$(wiki_safe "$WT_BRANCH") is a base" || echo "HEAD is detached"). Create the task's branch (git worktree add <path> -b <branch>), run task attach --task $WT_KEY --worktree <path>, then continue there. Nothing was written."
  _wt_lock_write
  _wt_continue_locked "$text"
}
_wt_continue_locked() {
  local text="$1" cp line old
  _wt_begin_write
  cp="$(_wt_checkpoint "$RT/w.0")"
  line="- $WT_NOW $_WT_DOT $text $_WT_DOT checkpoint: $cp"
  # the block is written here; an automatic attach is still reported
  if [ "$WT_ATTACH" = true ]; then WT_DID_ATTACH=true; WT_ATTACH=false; fi
  _wt_prelude yes
  old="$(WT_CUR="$WT_BRANCH" LC_ALL=C awk 'BEGIN { b = "### " ENVIRON["WT_CUR"] } { sub(/\r$/, "") }
    /^## / { cp = ($0 == "## Continue Point"); inb = 0; next }
    cp && /^### / { inb = ($0 == b); next } cp && inb && /^[ \t]*$/ { inb = 0; next } cp && inb { print }' < "$(_wt_cur)")"
  _wt_step _wt_x_cp "$WT_BRANCH" "$line"
  _wt_check "### $WT_BRANCH"; _wt_check "$line"
  # only the branch's one line may go: a second line in the block (a hand edit, a union merge)
  # stops the write at the guard
  [ -n "$old" ] && _wt_allow "${old%%"$WIKI_NL"*}"
  _wt_finish
  echo "continue point for $(wiki_safe "$WT_BRANCH") set in $(_wt_rel "$WT_KEY") (checkpoint: $cp)"
  _wt_report
  return 0
}

_wt_cmd_session() {
  local raw="" p i a
  i=0
  while [ $i -lt ${#WT_ARGS[@]} ]; do
    a="${WT_ARGS[$i]}"
    [ $i -ge $WT_NOPT ] && a="$WT_MARK$a"
    case "$a" in
      --*) usage_error "task session: an unknown option" ;;
      *) [ -z "$raw" ] || usage_error "task session: one summary path only"; raw="${a#"$WT_MARK"}" ;;
    esac
    i=$((i + 1))
  done
  [ -n "$raw" ] || usage_error "task: usage: task session <summary path>"
  _wt_secret "summary path" "$raw"
  wiki_norm_rel p "$raw"
  case "$p" in /*|[A-Za-z]:*|..|../*|*/../*|*/..) usage_error "task session: give the summary's path relative to the install (docs/second-brain/wiki/session-summaries/...)" ;; esac
  _wt_text p "summary path" "$p" 300
  _wt_target_write
  _wt_lock_write
  _wt_session_locked "$p"
}
_wt_session_locked() {
  local p="$1" br line
  _wt_begin_write
  if WIKI_P="$p" LC_ALL=C awk 'BEGIN { t = " \302\267 " ENVIRON["WIKI_P"] }
       /^## / { s = ($0 == "## Sessions"); next }
       s && /^- / && length($0) >= length(t) && substr($0, length($0) - length(t) + 1) == t { f = 1; exit } END { exit !f }' < "$RT/w.0"; then
    echo "session $(wiki_safe "$p"): already in $(_wt_rel "$WT_KEY"); nothing written"
    return 0
  fi
  br="${WT_BRANCH:-detached}"
  line="- $WT_TODAY $_WT_DOT $br $_WT_DOT $p"
  _wt_prelude no
  _wt_step _wt_x_insert "## Sessions" "$line"
  _wt_check "$line"
  _wt_finish
  echo "session recorded in $(_wt_rel "$WT_KEY"): $line"
  _wt_report
  return 0
}

_wt_cmd_set() {
  local spec="" plan="" status="" owner="" have=false i a v
  i=0
  while [ $i -lt ${#WT_ARGS[@]} ]; do
    a="${WT_ARGS[$i]}"
    [ $i -ge $WT_NOPT ] && a="$WT_MARK$a"
    case "$a" in
      --spec|--plan|--status|--owner)
        i=$((i + 1)); [ $i -lt ${#WT_ARGS[@]} ] || usage_error "task set: $a needs a value"
        v="${WT_ARGS[$i]}"; have=true
        case "$a" in
          --spec) _wt_path_arg spec "$a" "$v" ;;
          --plan) _wt_path_arg plan "$a" "$v" ;;
          --status) case "$v" in
                      active|paused) status="$v" ;;
                      done|abandoned) usage_error "task set: --status $v is task close's: task close <key>$( [ "$v" = abandoned ] && echo " --abandoned")" ;;
                      *) usage_error "task set: --status takes active or paused" ;;
                    esac ;;
          --owner) _wt_secret owner "$v"
                   printf '%s' "$v" | LC_ALL=C grep -Eq '^[a-z0-9][a-z0-9-]*$' && [ ${#v} -le 40 ] ||
                     usage_error "task set: --owner takes a developer key ([a-z0-9-], at most 40)"
                   owner="$v" ;;
        esac ;;
      *) usage_error "task set: an unknown argument (--spec P, --plan P, --status active|paused, --owner <key>)" ;;
    esac
    i=$((i + 1))
  done
  [ "$have" = true ] || usage_error "task: usage: task set [--spec P] [--plan P] [--status active|paused] [--owner <key>]"
  _wt_target_write
  _wt_lock_write
  _wt_set_locked "$spec" "$plan" "$status" "$owner"
}
_wt_path_arg() {  # <var> <option> <value>: a path relative to the install, one line; its secret shape checked as given
  local _pv="$1" p
  _wt_secret "$2 path" "$3"
  wiki_norm_rel p "$3"
  case "$p" in /*|[A-Za-z]:*|..|../*|*/../*|*/..) usage_error "task: $2 takes a path relative to the install (docs/second-brain/artifacts/...)" ;; esac
  _wt_text p "$2 path" "$p" 300
  [ -e "$WIKI_ROOT/$p" ] || wiki_err "notice: $2 $(wiki_safe "$p") does not exist in this checkout (recorded as given)"
  printf -v "$_pv" '%s' "$p"
}
_wt_set_locked() {
  local spec="$1" plan="$2" status="$3" owner="$4" cur old k v did="" from=""
  _wt_begin_write
  cur="$(_wt_fm_get "$RT/w.0" status)"
  if [ "$status" = paused ] && { [ "$cur" = done ] || [ "$cur" = abandoned ]; }; then
    refuse "task set: $WT_KEY is $cur; reopen it first (task set --status active). Nothing was written."
  fi
  # a write to a closed record reopens it; --status active is that reopen itself
  _wt_prelude yes
  if [ "$status" = active ] && { [ "$cur" = done ] || [ "$cur" = abandoned ]; }; then status=""; did="status active (reopened)"; fi
  [ -n "$owner" ] && from="$(_wt_fm_get "$RT/w.0" owner_key)"
  for k in spec plan status owner_key owner; do
    case "$k" in spec) v="$spec" ;; plan) v="$plan" ;; status) v="$status" ;; owner_key|owner) v="$owner" ;; esac
    [ -n "$v" ] || continue
    old="$(_wt_fm_line "$(_wt_cur)" "$k")"
    [ "$old" = "$k: $v" ] && continue
    _wt_step _wt_x_fm "$k" "$v"
    [ -n "$old" ] && _wt_allow "$old"
    _wt_check "$k: $v"
    [ "$k" = owner ] && continue
    did="${did:+$did, }$k: $v"
    [ "$k" = owner_key ] && did="$did (handed over from ${from:--}; owner is the new key)"
  done
  if [ -z "$did" ] && [ -z "${WT_DID_REOPEN:-}" ] && [ "${WT_DID_ATTACH:-}" != true ]; then echo "$WT_KEY: nothing to change"; return 0; fi
  _wt_finish
  [ -n "$did" ] && echo "$WT_KEY: $did"
  _wt_report
  return 0
}

_wt_cmd_close() {
  local key="" prom="-" ret="-" car="-" status=done i a
  i=0
  while [ $i -lt ${#WT_ARGS[@]} ]; do
    a="${WT_ARGS[$i]}"
    [ $i -ge $WT_NOPT ] && a="$WT_MARK$a"
    case "$a" in
      --promoted|--retired|--carried)
        i=$((i + 1)); [ $i -lt ${#WT_ARGS[@]} ] || usage_error "task close: $a needs entry IDs"
        case "$a" in
          --promoted) _wt_ids prom "$a" "${WT_ARGS[$i]}" ;;
          --retired) _wt_ids ret "$a" "${WT_ARGS[$i]}" ;;
          --carried) _wt_ids car "$a" "${WT_ARGS[$i]}" ;;
        esac ;;
      --abandoned) status=abandoned ;;
      --*) usage_error "task close: an unknown option" ;;
      *) [ -z "$key" ] || usage_error "task close: one key only"; key="${a#"$WT_MARK"}" ;;
    esac
    i=$((i + 1))
  done
  if [ -n "$key" ] && [ -n "$WT_TASK" ] && [ "$key" != "$WT_TASK" ]; then usage_error "task close: the key and --task differ"; fi
  key="${key:-$WT_TASK}"
  [ -n "$key" ] || usage_error "task: usage: task close <key> [--promoted <ids>] [--retired <ids>] [--carried <ids>] [--abandoned] (the key is never guessed)"
  _wt_key_ok "$key" || usage_error "task close: that is not a task key"
  WT_TASK="$key"
  _wt_target_write
  WT_ATTACH=false
  _wt_lock_write
  _wt_close_locked "$status" "$prom" "$ret" "$car"
}
_wt_close_locked() {
  local status="$1" prom="$2" ret="$3" car="$4" cur old line id ids rel
  rel="$(_wt_rel "$WT_KEY")"
  _wt_begin_write
  cur="$(_wt_fm_get "$RT/w.0" status)"
  for ids in "$prom" "$ret" "$car"; do
    [ "$ids" = - ] && continue
    for id in $(printf '%s' "$ids" | tr ',' ' '); do
      [ -n "$(_wt_find_id "$RT/w.0" "$id")" ] || refuse "task close: no $id in $(wiki_safe "$rel"). Nothing was written."
    done
  done
  if [ "$cur" = "$status" ]; then
    echo "$WT_KEY is $status already; nothing written"
  else
    old="$(_wt_fm_line "$RT/w.0" status)"
    _wt_step _wt_x_fm status "$status"
    [ -n "$old" ] && _wt_allow "$old"
    line="- $WT_NOW $_WT_DOT $status $_WT_DOT promoted: $prom $_WT_DOT retired: $ret $_WT_DOT carried: $car"
    _wt_step _wt_x_insert "## Close-out" "$line"
    _wt_check "status: $status"; _wt_check "$line"
    _wt_finish
    echo "$WT_KEY: status $status; Close-out: $line"
  fi
  echo "memory commit (with this session's summary, when there is one):"
  echo "  git -C $(_wt_q "$WIKI_TOP") add -- $(_wt_q "$rel") && git -C $(_wt_q "$WIKI_TOP") commit -m $(_wt_q "docs(memory): close $WT_KEY") -- $(_wt_q "$rel")"
  return 0
}

# --- new -------------------------------------------------------------------------------------

_wt_slug() {  # <title>: the slug (may be empty)
  local fold="$WIKI_TOOL_DIR/fold-latin.tsv"
  case "$fold" in /*) ;; *) fold="./$fold" ;; esac
  WIKI_T="$1" LC_ALL=C awk -v fold="$fold" 'BEGIN {
    while ((getline r < fold) > 0) { sub(/\r$/, "", r); if (r ~ /^#/ || r == "") continue
      split(r, f, "\t"); if (f[1] != "" && f[2] != "") m[f[1]] = f[2] }
    t = ENVIRON["WIKI_T"]
    # ticket-shaped tokens ([A-Z]+-[0-9]+) go first, on the text as given
    s = ""; while (match(t, /[A-Z]+-[0-9]+/)) {
      a = substr(t, RSTART - 1, 1); b = substr(t, RSTART + RLENGTH, 1)
      if ((RSTART == 1 || a !~ /[A-Za-z0-9]/) && b !~ /[A-Za-z0-9]/) { s = s substr(t, 1, RSTART - 1) " "; t = substr(t, RSTART + RLENGTH) }
      else { s = s substr(t, 1, RSTART + RLENGTH - 1); t = substr(t, RSTART + RLENGTH) } }
    t = s t; o = ""
    for (i = 1; i <= length(t); ) {
      c = substr(t, i, 1)
      if (c >= "\200") { hit = 0
        for (k = 4; k >= 2; k--) if (substr(t, i, k) in m) { o = o m[substr(t, i, k)]; i += k; hit = 1; break }
        if (!hit) { o = o "-"; i++ }
        continue }
      o = o tolower(c); i++ }
    gsub(/[^a-z0-9]+/, "-", o); sub(/^-+/, "", o); sub(/-+$/, "", o)
    if (length(o) > 40) { cut = substr(o, 1, 40); nx = substr(o, 41, 1)
      if (nx != "-") { p = 0; for (i = 40; i > 0; i--) if (substr(cut, i, 1) == "-") { p = i; break }; if (p > 1) cut = substr(cut, 1, p - 1) }
      o = cut; sub(/-+$/, "", o) }
    printf "%s", o }'
}

_wt_render() {  # <key> <title> <owner> <owner_key> <utc>: the template, filled, one pass per line
  _wt_template | WIKI_K="$1" WIKI_T="$2" WIKI_O="$3" WIKI_D="$4" WIKI_U="$5" LC_ALL=C awk '
    BEGIN { v["<YYYY-MM-DD>-<slug>"] = ENVIRON["WIKI_K"]; v["<title>"] = ENVIRON["WIKI_T"]
            v["<git user.name>"] = ENVIRON["WIKI_O"]; v["<dev-key>"] = ENVIRON["WIKI_D"]; v["<UTC>"] = ENVIRON["WIKI_U"] }
    { s = $0; o = ""
      while (match(s, /<[^<>]*>(-<slug>)?/)) { p = substr(s, RSTART, RLENGTH)
        if (p in v) { o = o substr(s, 1, RSTART - 1) v[p] } else { o = o substr(s, 1, RSTART + RLENGTH - 1) }
        s = substr(s, RSTART + RLENGTH) }
      print o s }'
}

_wt_cmd_new() {
  local raw="" title spec="-" plan="-" from="" except="" key="" i a slug owner rel f n
  i=0
  while [ $i -lt ${#WT_ARGS[@]} ]; do
    a="${WT_ARGS[$i]}"
    [ $i -ge $WT_NOPT ] && a="$WT_MARK$a"
    case "$a" in
      --spec|--plan|--from|--except|--key)
        i=$((i + 1)); [ $i -lt ${#WT_ARGS[@]} ] || usage_error "task new: $a needs a value"
        case "$a" in
          --spec) _wt_path_arg spec "$a" "${WT_ARGS[$i]}" ;;
          --plan) _wt_path_arg plan "$a" "${WT_ARGS[$i]}" ;;
          --from) from="${WT_ARGS[$i]}"; _wt_key_ok "$from" || usage_error "task new: --from takes a task key" ;;
          --except) _wt_ids except "$a" "${WT_ARGS[$i]}" ;;
          --key) key="${WT_ARGS[$i]}"; _wt_key_ok "$key" || usage_error "task new: --key takes <YYYY-MM-DD>-<slug> (a-z, 0-9, -)" ;;
        esac ;;
      --*) usage_error "task new: an unknown option" ;;
      *) [ -z "$raw" ] || usage_error "task new: one title only (quote it)"; raw="${a#"$WT_MARK"}" ;;
    esac
    i=$((i + 1))
  done
  [ -n "$raw" ] || usage_error "task: usage: task new \"<title>\" [--spec P] [--plan P] [--from <key> [--except <ids>]] [--key <key>]"
  [ -n "$except" ] && [ -z "$from" ] && usage_error "task new: --except goes with --from"
  [ -n "$WT_TASK" ] && usage_error "task new: --task names an existing record; new takes a title (and --key to choose the key)"
  _wt_text title title "$raw" 200
  _wt_need_git
  _wt_me
  [ -n "$WT_ME" ] || refuse "task new: no developer key (git config --local sumela.devKey is not set), so the record would have no owner_key. Set it once: git config --local sumela.devKey <key> (your choice of [a-z0-9-]; a short hash suits a public repository). Nothing was written."
  printf '%s' "$WT_ME" | LC_ALL=C grep -Eq '^[a-z0-9][a-z0-9-]*$' && [ ${#WT_ME} -le 40 ] ||
    refuse "task new: sumela.devKey is not a key of [a-z0-9-] (at most 40); set it again: git config --local sumela.devKey <key>. Nothing was written."
  _wt_clock; wiki_budgets_load; wiki_rt
  if [ -z "$key" ]; then
    slug="$(_wt_slug "$title")" || internal_error "deriving the slug failed"
    [ -n "$slug" ] || usage_error "task new: the title gives no slug (no Latin letter or digit once ticket IDs are dropped); pass --key <YYYY-MM-DD>-<slug>"
    key="$WT_TODAY-$slug"
  fi
  rel="$(_wt_rel "$key")"
  _wt_branch_state
  f="$WIKI_DIR/_tasks/$key.md"
  WT_KEY="$key"
  _wt_no_links_here "$key"
  _wt_lock "$key"
  if _wt_taken "$key"; then
    a="$(printf '%s\n' "$WT_SRC" | LC_ALL=C awk -F '\t' 'NR == 1 { print (NF > 1) ? "in " $1 " " $2 : "in " $0 }')"
    n=2; while [ $n -lt 100 ] && _wt_taken "$key-$n"; do n=$((n + 1)); done
    refuse "task new: a record $key exists already ($(wiki_safe "$a")). If it is this task, use it: --task $key. If not, take another key: task new \"<title>\" --key $key-$n. Nothing was written."
  fi
  owner="$(wiki_git config --get user.name)" || owner=""
  owner="$(printf '%s' "$owner" | LC_ALL=C tr '\000-\037\177' ' ')"
  [ -n "$owner" ] || owner="$WT_ME"
  _wt_render "$key" "$title" "$owner" "$WT_ME" "$WT_NOW" > "$RT/w.0" || internal_error "rendering the template failed"
  WT_FILE="$f" WT_STEP=0 WT_CHECKS="" WT_ALLOWS=""
  rm -f -- "$RT/w.raw"
  _wt_check "task: $key"; _wt_check "owner_key: $WT_ME"
  for a in "## Task Ground Rules" "## Task Decisions" "## Open Questions" "## Agent Notes" "## Continue Point" "## Sessions" "## Close-out"; do _wt_check "$a"; done
  [ "$spec" != - ] && { _wt_step _wt_x_fm spec "$spec"; _wt_check "spec: $spec"; }
  [ "$plan" != - ] && { _wt_step _wt_x_fm plan "$plan"; _wt_check "plan: $plan"; }
  [ -n "$from" ] && _wt_carry "$from" "$except"
  if [ "$WT_TASKBR" = true ]; then
    a="- $WT_NOW $_WT_DOT created on this branch; next step not recorded yet $_WT_DOT checkpoint: -"
    _wt_step _wt_x_cp "$WT_BRANCH" "$a"
    _wt_check "### $WT_BRANCH"; _wt_check "$a"
  fi
  # every check passed: the directory now, then the file
  mkdir -p -- "$WIKI_DIR/_tasks" || internal_error "cannot create $(wiki_safe "$WIKI_DIR/_tasks")"
  _wt_no_links_here "$key"
  _wt_finish
  echo "created $rel (task $key, owner_key $WT_ME)"
  if [ "$WT_TASKBR" = true ]; then
    echo "on branch $(wiki_safe "$WT_BRANCH"): setup memory commit:"
    echo "  git -C $(_wt_q "$WIKI_TOP") add -- $(_wt_q "$rel") && git -C $(_wt_q "$WIKI_TOP") commit -m $(_wt_q "docs(memory): attach $key") -- $(_wt_q "$rel")"
  else
    echo "untracked until the task has a branch: before you cd into its worktree, run task attach --task $key --worktree <path> (it moves the record there)"
  fi
  [ -n "${WT_CARRIED:-}" ] && printf '%s\n' "$WT_CARRIED"
  _wt_budget_report "$f"
  return 0
}

_wt_taken() {  # <key>: 0 when any copy has it (this checkout's, any worktree's, a base's or any unmerged ref's); a failed check exits 1
  WT_SRC=""
  wiki_regular_file "$WIKI_DIR/_tasks/$1.md" && { WT_SRC="this checkout"; return 0; }
  _wt_sources "$1"
  [ -n "$WT_SRC" ]
}

# _wt_carry <key> <except>: appends to the record being built every in-force rule and decision,
# open question and note of <key>'s read view, renumbered, each with "(from <key> <ID>)" after its
# text (before a decision's home) [RT-03][R1-19 review]
_wt_carry() {
  local src="$1" except="$2" here out l L line a
  _wt_here_file here "$src"
  _wt_view "$src" "$here"
  [ "$WT_VIEW_N" -gt 0 ] || refuse "task new: --from $src: no record $src (looked in this checkout, its worktrees, the bases and every unmerged ref). Nothing was written."
  out="$(WIKI_X=" $(printf '%s' "$except" | tr -d ',') " WIKI_K="$src" LC_ALL=C awk '
    BEGIN { x = ENVIRON["WIKI_X"]; key = ENVIRON["WIKI_K"]; arw = " \342\206\222 "
      re = "^(task|session|AD-[0-9]+|AD candidate \\(deferred\\)|AD declined \\([0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]\\)|wiki candidate \\(deferred\\)|IMP-[A-Za-z0-9._-]+)$" }
    /^## / { s = ($0 == "## Task Ground Rules") ? "R" : ($0 == "## Task Decisions") ? "D" : ($0 == "## Open Questions") ? "Q" : ($0 == "## Agent Notes") ? "N" : ""; next }
    s != "" && $0 ~ ("^- " s "[0-9]+ \302\267 ") {
      id = $0; sub(/^- /, "", id); sub(/ .*$/, "", id)
      if (index(x, " " id " ")) { skipped = skipped " " id; next }
      n[s]++; rest = substr($0, length("- " id) + 1); bl = " (from " key " " id ")"
      if (s == "D") { p = 0; for (i = length(rest) - 4; i > 0; i--) if (substr(rest, i, 5) == arw) { p = i; break }
                      if (p && substr(rest, p + 5) ~ re) rest = substr(rest, 1, p - 1) bl substr(rest, p); else rest = rest bl }
      else rest = rest bl
      print s "\t" "- " s n[s] rest }
    END { m = split(x, ids, " "); for (i = 1; i <= m; i++) if (ids[i] != "-" && ids[i] != "" && index(skipped " ", " " ids[i] " ") == 0) print "?\t" ids[i] }' < "$RT/view.md")" ||
    internal_error "reading $src failed"
  while IFS= read -r l; do
    [ -n "$l" ] || continue
    L="${l%%"$WIKI_TAB"*}"; line="${l#*"$WIKI_TAB"}"
    if [ "$L" = "?" ]; then refuse "task new: --except $line: $src has no such entry in force (or open). Nothing was written."; fi
    _wt_step _wt_x_insert "$(_wt_section_of "$L")" "$line"
    _wt_check "$line"
    if [ "$L" = R ]; then a="${line#- }"; _wt_w24 "${a%% *}" "$line"; fi
    WT_CARRIED="${WT_CARRIED:+$WT_CARRIED$WIKI_NL}carried: $line"
  done <<EOF
$out
EOF
  return 0
}

# --- attach ----------------------------------------------------------------------------------

_wt_worktrees() {  # $RT/wt.tsv: "<path><TAB><branch ref or ->", git's order
  wiki_rt
  wiki_git worktree list --porcelain | LC_ALL=C awk '
    /^worktree / { if (p != "") print p "\t" b; p = substr($0, 10); b = "-"; next }
    /^branch / { b = substr($0, 8); next }
    /^bare$/ { p = "" }
    END { if (p != "") print p "\t" b }' > "$RT/wt.tsv" || internal_error "git worktree list failed"
}
_wt_is_base_branch() {  # <branch name>: 0 when a checkout of it is a base checkout, as wiki_head_base_find
  # decides it: the branch is a base, or a base is refs/remotes/<configured remote>/<branch>. A branch
  # that merely tracks a base is a task branch.
  local b="$1" r
  for r in $BASE_REFS; do
    [ "$r" = "refs/heads/$b" ] && return 0
    case "$r" in
      refs/remotes/?*/"$b")
        r="${r#refs/remotes/}"; r="${r%/"$b"}"
        case "$WIKI_NL${WIKI_REMOTES:-}" in *"$WIKI_NL$r$WIKI_NL"*) return 0 ;; esac ;;
    esac
  done
  return 1
}

_wt_cmd_attach() {
  local wtp="" brn="" i a tdir tbr ttop line want key rel tfile how src="" swt tracked
  i=0
  while [ $i -lt ${#WT_ARGS[@]} ]; do
    a="${WT_ARGS[$i]}"
    [ $i -ge $WT_NOPT ] && a="$WT_MARK$a"
    case "$a" in
      --worktree|--branch)
        i=$((i + 1)); [ $i -lt ${#WT_ARGS[@]} ] && [ -n "${WT_ARGS[$i]}" ] || usage_error "task attach: $a needs a value"
        _wt_secret "${a#--}" "${WT_ARGS[$i]}"
        if [ "$a" = --worktree ]; then wtp="${WT_ARGS[$i]}"; else brn="${WT_ARGS[$i]}"; fi ;;
      *) usage_error "task attach: an unknown argument (--worktree <path>, --branch <branch>, --task <key>)" ;;
    esac
    i=$((i + 1))
  done
  _wt_need_git
  [ -n "$WIKI_TOP_REL" ] || refuse "task attach: the wiki is not inside this work tree, so it cannot move between worktrees. Nothing was written."
  _wt_branch_state
  wiki_bases_load || internal_error "cannot read the bases"
  _wt_worktrees
  # The target worktree, as git names it.
  if [ -n "$wtp" ]; then
    [ -d "$wtp" ] || refuse "task attach: no such directory: create the worktree first (git worktree add <path> -b <branch>). Nothing was written."
    ttop="$(_wt_git_in "$wtp" rev-parse --show-toplevel 2>/dev/null)" || ttop=""
    want="$(LC_ALL=C awk -F '\t' -v p="$ttop" '$1 == p { print; exit }' < "$RT/wt.tsv")"
    [ -n "$ttop" ] && [ -n "$want" ] || refuse "task attach: that directory is not a worktree of this repository (git worktree list). Nothing was written."
  elif [ -n "$brn" ]; then
    want="$(LC_ALL=C awk -F '\t' -v b="refs/heads/$brn" '$2 == b { print; exit }' < "$RT/wt.tsv")"
    [ -n "$want" ] || refuse "task attach: that branch is not checked out in any worktree. Check it out first (git worktree add <path> <branch>), then run task attach --worktree <path>. Nothing was written."
  else
    want="$(LC_ALL=C awk -F '\t' -v p="$WIKI_TOP" '$1 == p { print; exit }' < "$RT/wt.tsv")"
    [ -n "$want" ] || internal_error "this checkout ($(wiki_safe "$WIKI_TOP")) is missing from git worktree list"
  fi
  tdir="${want%%"$WIKI_TAB"*}"; tbr="${want#*"$WIKI_TAB"}"
  if [ -n "$brn" ] && [ "$tbr" != "refs/heads/$brn" ]; then
    refuse "task attach: the worktree $(wiki_safe "$tdir") has $(wiki_safe "${tbr#refs/heads/}") checked out, not the branch given. Nothing was written."
  fi
  [ "$tbr" != - ] || refuse "task attach: the worktree $(wiki_safe "$tdir") has a detached HEAD; a record attaches to a task branch. Nothing was written."
  tbr="${tbr#refs/heads/}"
  _wt_is_base_branch "$tbr" && refuse "task attach: $(wiki_safe "$tbr") is a base (bases --show); a record attaches to a task branch. Create one (git worktree add <path> -b <branch>) and attach there. Nothing was written."
  # The record, and from here on its key's lock: every copy is read and written under it.
  if [ -n "$WT_TASK" ]; then key="$WT_TASK"; else _wt_resolve yes; key="$WT_KEY"; fi
  WT_KEY="$key"
  rel="$(_wt_rel "$key")"
  tfile="$tdir/$rel"
  wiki_budgets_load; _wt_clock; wiki_rt
  _wt_lock "$key"
  _wt_no_links "$tdir" "$rel"
  line="- $WT_NOW $_WT_DOT attached to this branch; next step not recorded yet $_WT_DOT checkpoint: -"
  WT_FILE="$tfile" WT_FILE_TOP="$tdir"
  if [ -e "$tfile" ] || [ -L "$tfile" ]; then
    # the target has its own copy: it gains this branch's block, nothing else
    WT_BRANCH="$tbr"
    _wt_begin_write
    if WT_CUR="$tbr" _wt_has_block "$RT/w.0"; then
      echo "$key: already attached to $(wiki_safe "$tbr") in $(wiki_safe "$tdir"); nothing written. Setup memory commit, if it is not committed yet:"
    else
      _wt_step _wt_x_cp "$tbr" "$line"
      _wt_check "### $tbr"; _wt_check "$line"
      _wt_finish
      echo "$key: attached to $(wiki_safe "$tbr") in $(wiki_safe "$tdir") (its own copy kept). Setup memory commit:"
    fi
  else
    _wt_view "$key" ""
    [ "$WT_VIEW_N" -gt 0 ] || refuse "task attach: no record $key (looked in this checkout, its worktrees, the bases and every unmerged ref). Nothing was written."
    how="copied from $WT_VIEW_KIND $WT_VIEW_WHERE"
    if [ "$WT_VIEW_KIND" = worktree ]; then
      swt="${WT_VIEW_WHERE%/"$rel"}"
      if [ "$swt" != "$WT_VIEW_WHERE" ] && [ "$swt" != "$tdir" ] && WT_CUR="" _wt_blocks0 "$WT_VIEW_WHERE"; then
        tracked="$(_wt_git_in "$swt" ls-files -- "$rel")" || internal_error "git ls-files failed in $(wiki_safe "$swt") (is the record tracked there?)"
        if [ -z "$tracked" ]; then
          # move: the source as it is now, read under the lock, is the skeleton of what is written
          src="$WT_VIEW_WHERE"
          _wt_no_links "$swt" "$rel"
          cp -p -- "$src" "$RT/src.raw" || internal_error "cannot read $(wiki_safe "$src")"
          [ "$(LC_ALL=C tr -cd '\000' < "$RT/src.raw" | wc -c | tr -d ' ')" -eq 0 ] ||
            internal_error "$(wiki_safe "$src") holds a NUL byte; moving it would change it, so nothing was written: remove it by hand"
          LC_ALL=C awk "$_WT_AWK_U8"'{ sub(/\r$/, "") } NR == 1 { sub(/^\357\273\277/, "") } { if (U8RE == "") u8init(); if ($0 !~ U8RE) { print NR; exit 1 } }' < "$RT/src.raw" > /dev/null ||
            refuse "task attach: $(wiki_safe "$src") holds bytes that are not UTF-8; moving it would change them, so nothing was written. Fix them, then attach again."
          _wt_view_with "$key" "$src" "$RT/src.raw"
          how="moved from $src"
        fi
      fi
    fi
    WT_STEP=0 WT_CHECKS="" WT_ALLOWS=""
    rm -f -- "$RT/w.raw"
    cp -- "$RT/view.md" "$RT/w.0" || internal_error "cannot stage the copy"
    while IFS= read -r a; do [ -n "$a" ] && _wt_check "$a"; done < "$RT/w.0"
    if ! WT_CUR="$tbr" _wt_has_block "$RT/w.0"; then
      _wt_step _wt_x_cp "$tbr" "$line"
      _wt_check "### $tbr"; _wt_check "$line"
    fi
    # every check passed: the directory now, then the file
    mkdir -p -- "${tfile%/*}" || internal_error "cannot create $(wiki_safe "${tfile%/*}")"
    _wt_no_links "$tdir" "$rel"
    _wt_finish
    if [ -n "$src" ]; then
      cmp -s -- "$src" "$RT/src.raw" ||
        internal_error "$(wiki_safe "$src") changed while it was moved; it was kept, and $(wiki_safe "$tfile") holds what it held before (compare the two, then remove one)"
      rm -f -- "$src" && [ ! -e "$src" ] ||
        internal_error "$(wiki_safe "$tfile") is written, but $(wiki_safe "$src") could not be removed; remove it by hand (the record is now in the worktree)"
    fi
    echo "$key: attached to $(wiki_safe "$tbr") in $(wiki_safe "$tdir") ($(wiki_safe "$how")). Setup memory commit:"
  fi
  echo "  git -C $(_wt_q "$tdir") add -- $(_wt_q "$rel") && git -C $(_wt_q "$tdir") commit -m $(_wt_q "docs(memory): attach $key") -- $(_wt_q "$rel")"
  return 0
}
_wt_blocks0() {  # <file>: 0 when its Continue Point has no block
  ! LC_ALL=C awk '{ sub(/\r$/, "") } /^## / { cp = ($0 == "## Continue Point"); next } cp && /^### / { f = 1; exit } END { exit !f }' < "$1"
}
# _wt_view_with <key> <worktree path> <its bytes>: the read view again, the copy at that path read
# from <its bytes> (taken under the lock) and made the skeleton
_wt_view_with() {
  local key="$1" path="$2" raw="$3"
  LC_ALL=C awk -v p="$path" -v raw="$raw" 'BEGIN { m = 0 }
    /^@\t/ { if ($0 == "@\tworktree\t" p) { m = 1; skip = 1; print; k = 0
                while ((getline l < raw) > 0) { k++; if (k == 1 && sub(/^\357\273\277/, "", l) && l ~ /^\r?$/) continue; sub(/\r$/, "", l); print "|" l }
                next }
              skip = 0 }
    skip { next } { print }' < "$RT/v.framed" > "$RT/v.f2" && mv -f -- "$RT/v.f2" "$RT/v.framed" || internal_error "reading $(wiki_safe "$path") failed"
  _wt_view_from_framed "$key" "$path"
}
# _wt_view_from_framed <key> <skeleton's worktree path>: _wt_view's last steps on $RT/v.framed
_wt_view_from_framed() {
  local key="$1" path="$2" n
  n="$(LC_ALL=C awk -v p="$path" '/^@\t/ { c++; if ($0 == "@\tworktree\t" p) { print c; exit } }' < "$RT/v.framed")"
  [ -n "$n" ] || internal_error "the copy to move vanished from the copies of $key"
  LC_ALL=C awk -v p="$n" '/^@\t/ { c++ } { if (c == p) a = a $0 "\n"; else b = b $0 "\n" } END { printf "%s%s", a, b }' \
    < "$RT/v.framed" > "$RT/v.uin" || internal_error "ordering the copies of $key failed"
  WT_KEY="$key" WT_NOTES="$RT/v.notes" LC_ALL=C awk "$_WT_AWK_U8$_WT_AWK_UNION" < "$RT/v.uin" > "$RT/view.md" ||
    internal_error "joining the copies of $key failed"
}

# --- show and list -----------------------------------------------------------------------------

# The show renderer: one record's text on stdin, the mode and the names in the environment.
_WT_AWK_SHOW='
function jstr(s,   o, i, c) { o = ""; for (i = 1; i <= length(s); i++) { c = substr(s, i, 1)
    if (c == "\\") o = o "\\\\"; else if (c == "\"") o = o "\\\""; else if (c < " ") o = o sprintf("%cu%04x", 92, index(ctl, c)); else o = o c }
  return "\"" o "\"" }
function jarr(a, n,   o, i) { o = "["; for (i = 1; i <= n; i++) o = o (i > 1 ? ", " : "") jstr(a[i]); return o "]" }
function idof(s,   t) { t = s; sub(/^- (~~)?/, "", t); sub(/[ ~].*$/, "", t); return t }
function mark(s) { return (s ~ ("^- R[0-9]+ " D " [^ ]+ " D " agent " D " ")) ? s " [unconfirmed: binds only after task confirm " idof(s) "]" : s }
BEGIN { D = "\302\267"; mode = ENVIRON["WT_MODE"]; key = ENVIRON["WT_KEY"]; rel = ENVIRON["WT_RELP"]; abs = ENVIRON["WT_ABS"]
  tool = ENVIRON["WT_TOOLP"]; cut = ENVIRON["WT_CUTOFF"]; upd = ENVIRON["WT_UPD"]
  for (i = 1; i < 32; i++) ctl = ctl sprintf("%c", i) }
NR == 1 && sub(/^\357\273\277/, "") && /^\r?$/ { next }
{ sub(/\r$/, "") }
++ln == 1 && $0 == "---" { fm = 1; next }
fm { if ($0 == "---") { fm = 0; next }
     k = $0; sub(/:.*$/, "", k); v = $0; if (index(v, ":")) sub(/^[^:]*:[ \t]*/, "", v); else v = ""; sub(/[ \t]+$/, "", v)
     if (!(k in f)) f[k] = v; next }
/^## / { sec = $0; next }
sec == "## Task Ground Rules" && /^- R[0-9]+ \302\267 / { ri[++nri] = $0; rid[nri] = idof($0); if ($0 ~ ("^- R[0-9]+ " D " [^ ]+ " D " agent " D " ")) un[++nun] = idof($0); next }
sec == "## Task Ground Rules" && /^- ~~R[0-9]+([ ~]|$)/ { rs[++nrs] = $0; lid[nrs] = idof($0)
   if (match($0, /~~ \342\200\224 lifted [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/) && substr($0, RSTART + RLENGTH - 10, 10) >= cut) rr[++nrr] = $0
   next }
sec == "## Task Decisions" && /^- D[0-9]+ \302\267 / { di[++ndi] = $0; did[ndi] = idof($0); next }
sec == "## Task Decisions" && /^- ~~D[0-9]+([ ~]|$)/ { sup[++nsup] = idof($0); next }
sec == "## Open Questions" && /^- Q[0-9]+ \302\267 / { qi[++nqi] = $0; qid[nqi] = idof($0); next }
sec == "## Agent Notes" && /^- N[0-9]+ \302\267 / { ni[++nni] = $0; nid[nni] = idof($0); next }
sec == "## Continue Point" && (/^### / || /^- /) { cp[++ncp] = $0; if (/^### /) br[++nbr] = substr($0, 5); next }
function lines(a, n, none,   i) { if (n == 0) { print none; return } for (i = 1; i <= n; i++) print a[i] }
function mlines(a, n, none,   i) { if (n == 0) { print none; return } for (i = 1; i <= n; i++) print mark(a[i]) }
END {
  nonerel = "None (record " rel ")"; noneabs = "None (record " abs ")"
  if (mode == "rules") {
    mlines(ri, nri, "None in force (record " rel ")")
    for (i = 1; i <= nrr; i++) print rr[i]
    if (nrs - nrr > 0) print "+" (nrs - nrr) " lifted earlier (read " rel ")"
    exit }
  if (mode == "decisions") { lines(di, ndi, nonerel); print "superseded: " nsup + 0; exit }
  if (mode == "handoff") { print "### Task Ground Rules \342\200\224 in force for this task (from " rel ")"; mlines(ri, nri, "None."); for (i = 1; i <= nrr; i++) print rr[i]; exit }
  if (mode == "payload") {
    print "TASK_KEY: " key; print "TASK_RECORD: " abs; print "TASK_TOOL: " tool
    if (nri == 0) print "TASK_GROUND_RULES: " noneabs; else { print "TASK_GROUND_RULES:"; for (i = 1; i <= nri; i++) print mark(ri[i]) }
    if (ndi == 0) print "TASK_DECISIONS: " noneabs; else { print "TASK_DECISIONS:"; for (i = 1; i <= ndi; i++) print di[i] }
    exit }
  if (mode == "open") {
    print "Task Ground Rules (in force):"; mlines(ri, nri, "None.")
    print "Task Decisions (in force):"; lines(di, ndi, "None.")
    print "Open Questions:"; lines(qi, nqi, "None.")
    print "Agent Notes:"; lines(ni, nni, "None."); exit }
  if (mode == "json") {
    print "{"
    print "  \"key\": " jstr(key) ","; print "  \"record\": " jstr(abs) ","
    print "  \"title\": " jstr(f["title"]) ","; print "  \"owner\": " jstr(f["owner"]) ","; print "  \"owner_key\": " jstr(f["owner_key"]) ","
    print "  \"status\": " jstr(f["status"]) ","; print "  \"created\": " jstr(f["created"]) ","; print "  \"updated\": " jstr(upd) ","
    print "  \"spec\": " jstr(f["spec"]) ","; print "  \"plan\": " jstr(f["plan"]) ","
    print "  \"branches\": " jarr(br, nbr) ","; print "  \"rules\": " jarr(rid, nri) ","; print "  \"unconfirmed\": " jarr(un, nun) ","
    print "  \"lifted\": " jarr(lid, nrs) ","; print "  \"decisions\": " jarr(did, ndi) ","; print "  \"superseded\": " jarr(sup, nsup) ","
    print "  \"questions\": " jarr(qid, nqi) ","; print "  \"notes\": " jarr(nid, nni)
    print "}"; exit }
  print "task " key " " D " " (f["status"] == "" ? "-" : f["status"]) " " D " owner_key " (f["owner_key"] == "" ? "-" : f["owner_key"]) " " D " updated " upd
  print "record: " abs
  print "title: " f["title"]
  print "spec: " (f["spec"] == "" ? "-" : f["spec"]) " " D " plan: " (f["plan"] == "" ? "-" : f["plan"])
  print "Task Ground Rules (in force):"; mlines(ri, nri, "None.")
  print "Task Decisions (in force; " nsup + 0 " superseded):"; lines(di, ndi, "None.")
  print "Open Questions:"; lines(qi, nqi, "None.")
  print "Continue Point:"; lines(cp, ncp, "None.")
}'

_wt_tool_path() {  # the main checkout's sumela-wiki.sh, else this one's
  local main t
  main="$(wiki_git worktree list --porcelain | LC_ALL=C awk '/^worktree / { p = substr($0, 10); getline; if ($0 != "bare") { print p }; exit }')" || main=""
  t="$main/${WIKI_PREFIX}.sumela/skills/using-second-brain/scripts/sumela-wiki.sh"
  if [ -n "$main" ] && wiki_regular_file "$t"; then printf '%s' "$t"; else printf '%s' "$WIKI_TOOL_DIR/sumela-wiki.sh"; fi
}

_wt_cmd_show() {
  local mode=default a i file abs rec cap rel
  i=0
  while [ $i -lt ${#WT_ARGS[@]} ]; do
    a="${WT_ARGS[$i]}"
    [ $i -ge $WT_NOPT ] && a="$WT_MARK$a"
    case "$a" in
      --rules|--decisions|--open-items|--handoff-block|--payload|--json)
        [ "$mode" = default ] || usage_error "task show: one of --rules, --decisions, --open-items, --handoff-block, --payload, --json"
        mode="${a#--}"; case "$mode" in open-items) mode=open ;; handoff-block) mode=handoff ;; esac ;;
      *) usage_error "task show: an unknown argument (--rules, --decisions, --open-items, --handoff-block, --payload, --json, --task <key>)" ;;
    esac
    i=$((i + 1))
  done
  _wt_need_git
  wiki_rt
  if [ -n "$WT_TASK" ]; then
    WT_KEY="$WT_TASK"; _wt_here_file file "$WT_TASK"
  else
    _wt_resolve no; file="$WT_FILE"
  fi
  _wt_view "$WT_KEY" "$file"
  [ "$WT_VIEW_N" -gt 0 ] || refuse "task show: no record $WT_KEY (looked in this checkout, its worktrees, the bases and every unmerged ref)"
  rel="$(_wt_rel "$WT_KEY")"
  if [ -n "$file" ]; then abs="$(_wt_abs "$WT_KEY")"
  elif [ "$WT_VIEW_KIND" = worktree ]; then abs="$WT_VIEW_WHERE"
  else abs="$WT_VIEW_WHERE:$rel"; fi
  wiki_budget rec wiki-record task
  cap=$((rec + 4000))
  WT_MODE="$mode" WT_KEY="$WT_KEY" WT_RELP="$rel" WT_ABS="$abs" WT_TOOLP="$(_wt_tool_path)" \
    WT_CUTOFF="$(_wt_days_ago 7)" WT_UPD="$WT_VIEW_UPD" LC_ALL=C awk "$_WT_AWK_SHOW" < "$RT/view.md" > "$RT/show.out" ||
    internal_error "rendering $(wiki_safe "$rel") failed"
  cap_section "$RT/show.out" "$cap" "read $rel"
}

_wt_cmd_list() {
  local mine=false legacy=false status="" skip=0 a i rec v
  i=0
  while [ $i -lt ${#WT_ARGS[@]} ]; do
    a="${WT_ARGS[$i]}"
    [ $i -ge $WT_NOPT ] && a="$WT_MARK$a"
    case "$a" in
      --mine) mine=true ;;
      --legacy-pending) legacy=true ;;
      --status|--skip)
        i=$((i + 1)); [ $i -lt ${#WT_ARGS[@]} ] || usage_error "task list: $a needs a value"; v="${WT_ARGS[$i]}"
        if [ "$a" = --status ]; then
          case "$v" in active|paused|done|abandoned) status="$v" ;; *) usage_error "task list: --status takes active, paused, done or abandoned" ;; esac
        else
          case "$v" in ''|*[!0123456789]*) usage_error "task list: --skip takes a number" ;; esac
          [ ${#v} -le 6 ] || usage_error "task list: --skip takes a number"
          skip="$v"
        fi ;;
      *) usage_error "task list: an unknown argument (--mine, --status <s>, --skip <n>, --legacy-pending)" ;;
    esac
    i=$((i + 1))
  done
  [ -z "$WT_TASK" ] || usage_error "task list: --task does not apply (list shows every record)"
  if [ "$legacy" = true ]; then
    _wt_load_module legacy "task list --legacy-pending"
    command -v wiki_task_legacy_pending >/dev/null 2>&1 || internal_error "lib/wiki-task-legacy.sh defines no wiki_task_legacy_pending"
    if [ "$mine" = true ]; then wiki_task_legacy_pending --mine; else wiki_task_legacy_pending; fi
    return $?
  fi
  _wt_need_git
  wiki_rt; _wt_clock
  _wt_me
  if [ "$mine" = true ] && [ -z "$WT_ME" ]; then
    refuse "task list --mine: sumela.devKey is not set, so no record counts as yours: git config --local sumela.devKey <key>"
  fi
  wiki_candidate_refs_load || internal_error "cannot list the candidate refs (git's message is above)"
  _wt_visible > "$RT/list.out" || internal_error "listing the task records failed"
  wiki_budget rec wiki-record task
  WIKI_ME="$WT_ME" LC_ALL=C awk -F '\t' -v mine="$mine" -v st="$status" -v skip="$skip" -v cap="$rec" -v dot="$_WT_DOT" \
    -v hint="task list$( [ "$mine" = true ] && echo " --mine")${status:+ --status $status}" '
    BEGIN { me = ENVIRON["WIKI_ME"] }
    mine == "true" && $4 != me { next }
    st != "" && $3 != st { next }
    { if (++seen <= skip + 0) next
      l[++n] = $2 " " dot " " $3 " " dot " " $4 " " dot " " $5 " " dot " " $6 " " dot " " $10 " " dot " " $9 }
    function mk(left, at) { return "[cut: +" left " lines \342\200\224 " hint " --skip " at "]" }
    END {
      for (i = 1; i <= n; i++) size += length(l[i]) + 1
      if (size <= cap) { for (i = 1; i <= n; i++) print l[i]; exit }
      k = 0; used = 0
      while (k < n && used + length(l[k + 1]) + 1 + length(mk(n - k - 1, skip + k + 1)) + 1 <= cap) { used += length(l[k + 1]) + 1; k++ }
      for (i = 1; i <= k; i++) print l[i]
      print mk(n - k, skip + k) }' < "$RT/list.out" || internal_error "formatting the list failed"
}

# _wt_wt_records: the records in every worktree's _tasks/: one git ls-files -s -m -o -t per worktree,
# all at once.
# A clean tracked file (H) is its index blob ("blob:<id>", read in the one cat-file below); a
# modified (C), untracked (?) or otherwise tagged file is read from disk. Prints "w<TAB><blob:<id> |
# file><TAB>worktree <path><TAB><name>"; appends the blob ids to $RT/vis.need. A worktree whose
# _tasks/ is a link is no copy (as the copy readers).
_wt_wt_records() {
  local wt br n=0 i pids=""
  : > "$RT/vis.ls"
  # the worktrees' ls-files run at once (each into its own file), then are read in git's order
  while IFS="$WIKI_TAB" read -r wt br; do
    [ -n "$wt" ] || continue
    [ -d "$wt/$WIKI_TOP_REL/_tasks" ] && [ ! -L "$wt/$WIKI_TOP_REL/_tasks" ] || continue
    n=$((n + 1)); printf '%s\n' "$wt" > "$RT/vis.wt.$n"
    ( _wt_git_in "$wt" ls-files -s -m -o -t -- "$WIKI_TOP_REL/_tasks/" > "$RT/vis.ls.$n"; echo $? > "$RT/vis.rc.$n" ) &
    pids="$pids $!"
  done < "$RT/wt.tsv"
  # shellcheck disable=SC2086
  [ -z "$pids" ] || wait $pids
  i=1
  while [ $i -le $n ]; do
    [ "$(cat "$RT/vis.rc.$i" 2>/dev/null)" = 0 ] || { wiki_err "git ls-files failed in $(wiki_safe "$(cat "$RT/vis.wt.$i")")"; return 1; }
    { printf '@\t'; cat "$RT/vis.wt.$i" "$RT/vis.ls.$i"; } >> "$RT/vis.ls" || return 1
    i=$((i + 1))
  done
  WIKI_W="$WIKI_TOP_REL/_tasks/" WIKI_RT="$RT" LC_ALL=C awk '
    function flush(   i, q, nm, f) {
      for (i = 1; i <= np; i++) { q = ord[i]; nm = substr(q, length(pre) + 1)
        if (index(q, pre) != 1 || index(nm, "/")) continue
        if ((q in hb) && !(q in odd)) { if (hm[q] == "100644" || hm[q] == "100755") { print "w\tblob:" hb[q] "\tworktree " wt "\t" nm; print hb[q] > need } }
        else { f = wt "/" q; print "w\t" f "\tworktree " wt "\t" nm } }
      np = 0; split("", hb); split("", hm); split("", odd); split("", seen) }
    BEGIN { pre = ENVIRON["WIKI_W"]; need = ENVIRON["WIKI_RT"] "/vis.need" }
    /^@\t/ { flush(); wt = substr($0, 3); next }
    { tag = substr($0, 1, 1); r = substr($0, 3)
      if (tag == "?") q = r
      else { t = index(r, "\t"); q = substr(r, t + 1) }
      if (!(q in seen)) { seen[q] = 1; ord[++np] = q }
      if (tag == "H") { split(substr(r, 1, t - 1), m, " "); hm[q] = m[1]; hb[q] = m[2] } else odd[q] = 1 }
    END { flush() }' < "$RT/vis.ls"
}

# _wt_ref_records: the records on the candidate refs. One rev-parse for the refs' trees, one
# path-limited diff-tree --stdin over the distinct trees (the first against the empty tree, the others
# against the first: what they share with it is a (name, blob) listed already); a regular file only. Prints "b<n><TAB>
# blob:<id><TAB>ref <full refname><TAB><name>" and appends the blob ids to $RT/vis.need (read by the
# one cat-file in _wt_visible). With _wt_wt_records, the ONE place list reads refs itself:
# wiki_copies_framed reads one path, and list needs every record on every candidate ref.
_wt_ref_records() {
  local refs trees e
  refs="$WIKI_CANDIDATES"
  [ -n "$refs" ] || return 0
  trees="$(printf '%s\n' "$refs" | LC_ALL=C awk '$0 != "" { printf "%s^{tree} ", $0 }')"
  # shellcheck disable=SC2086
  trees="$(wiki_git rev-parse $trees)" || { wiki_err "git rev-parse failed (the candidate refs' trees)"; return 1; }
  WIKI_R="$refs" WIKI_T="$trees" LC_ALL=C awk 'BEGIN { n = split(ENVIRON["WIKI_R"], r, "\n"); split(ENVIRON["WIKI_T"], t, "\n")
    for (i = 1; i <= n; i++) if (r[i] != "") print r[i] "\t" t[i] }' > "$RT/vis.reftree" || return 1
  case "$(LC_ALL=C sed -n 1p "$RT/vis.reftree" | cut -f2)" in
    ????????????????????????????????????????????????????????????????) e=6ef19b41225c5369f1c104d45d8d85efa9b057b53b14b4b9b939dd74decc5321 ;;
    *) e=4b825dc642cb6eb9a060e54bf8d69288fbee4904 ;;
  esac
  # the first tree against the empty tree, every other one against the first: an entry it shares with
  # the first is a (name, blob) the first gave already, so only what differs is listed
  LC_ALL=C cut -f2 "$RT/vis.reftree" | LC_ALL=C awk -v e="$e" '$0 != "" && !s[$0]++ { if (f == "") { f = $0; print e " " $0 } else print f " " $0 }' |
    wiki_git diff-tree --stdin -r --raw --no-relative -- "$WIKI_TOP_REL/_tasks/" > "$RT/vis.dt" ||
    { wiki_err "git diff-tree failed (the candidate refs' records)"; return 1; }
  WIKI_W="$WIKI_TOP_REL/_tasks/" LC_ALL=C awk '
    /^[0-9a-f]+ [0-9a-f]+$/ { split($0, h, " "); t = h[2]; next }
    substr($0, 1, 1) != ":" { next }
    { tab = index($0, "\t"); p = substr($0, tab + 1); w = ENVIRON["WIKI_W"]
      if (index(p, w) != 1) next; nm = substr(p, length(w) + 1); if (index(nm, "/")) next
      split(substr($0, 1, tab - 1), m, " "); if (m[2] != "100644" && m[2] != "100755") next
      print t "\t" m[4] "\t" nm }' < "$RT/vis.dt" > "$RT/vis.tb" || return 1
  LC_ALL=C cut -f2 "$RT/vis.tb" >> "$RT/vis.need" || return 1
  LC_ALL=C awk -F '\t' 'FILENAME == ARGV[1] { n = ++c[$1]; b[$1, n] = $2; nm[$1, n] = $3; next }
    { for (i = 1; i <= c[$2]; i++) print "b" (++k) "\tblob:" b[$2, i] "\tref " $1 "\t" nm[$2, i] }' "$RT/vis.tb" "$RT/vis.reftree"
}

# _wt_visible: one TSV row per key, its newest visible copy (ties: worktrees in git's order, then
# refs in candidate order): label, key, status, owner_key, branches, updated, -, -, title (cut to
# 80 B), where; newest first, then by key. A file whose name is no key is left out. A source whose
# (name, blob) an earlier source gave already is left out: it can never be the newest copy.
_wt_visible() {
  local wt br f
  _wt_worktrees
  : > "$RT/vis.need"; : > "$RT/vis.raw"
  if [ -z "$WIKI_TOP_REL" ]; then
    for f in "$WIKI_DIR/_tasks/"*.md; do
      [ -f "$f" ] && [ ! -L "$f" ] || continue
      printf 'w\t%s\tworktree %s\t%s\n' "$f" "$WIKI_TOP" "${f##*/}"
    done > "$RT/vis.src"
  else
    _wt_wt_records > "$RT/vis.src" || return 1
    _wt_ref_records >> "$RT/vis.src" || return 1
    if [ -s "$RT/vis.need" ]; then
      LC_ALL=C awk '!s[$0]++' < "$RT/vis.need" > "$RT/vis.uniq" || return 1
      wiki_git cat-file --batch='%(objectname) %(objecttype) %(objectsize)' < "$RT/vis.uniq" > "$RT/vis.cf" || return 1
      LC_ALL=C tr '\000' '\001' < "$RT/vis.cf" > "$RT/vis.raw" || return 1
    fi
  fi
  # number the sources: key-shaped names only, a (name, blob) once, a file read only when it is a
  # regular file (not a link)
  WIKI_RT="$RT" LC_ALL=C awk -F '\t' -v OFS='\t' '
    function sq(s) { gsub(/'"'"'/, "'"'"'\\'"'"''"'"'", s); return "'"'"'" s "'"'"'" }
    { k = $4; sub(/\.md$/, "", k)
      if (k !~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[a-z0-9][a-z0-9-]*$/ || length(k) > 60) next
      if (substr($2, 1, 5) == "blob:") { if (($4, $2) in done) next; done[$4, $2] = 1 }
      else if (system("[ -f " sq($2) " ] && [ ! -L " sq($2) " ]") != 0) next
      n++; print n, $2 > (ENVIRON["WIKI_RT"] "/vis.list"); print n, $3, k > (ENVIRON["WIKI_RT"] "/vis.where") }' < "$RT/vis.src" || return 1
  [ -f "$RT/vis.list" ] || { : > "$RT/vis.list"; : > "$RT/vis.where"; }
  WT_CUR="" _wt_fields "$RT/vis.list" "$RT/vis.raw" > "$RT/vis.fields"
  case "$?" in
    0) ;;
    2) wiki_err "cannot read every task record: a blob was never fetched into this partial clone (the tool never fetches; git fetch brings it)"; return 1 ;;
    *) return 1 ;;
  esac
  LC_ALL=C awk -F '\t' -v OFS='\t' "$_WIKI_AWK_CUT"'
    FILENAME == ARGV[1] { w[$1] = $2; key[$1] = $3; next }
    { n = $1; k = key[n]
      if (!(k in best) || $6 > up[k]) { best[k] = n; up[k] = $6; row[k] = $0; wh[k] = w[n] } }
    END { for (k in best) { split(row[k], c, "\t")
            print best[k], k, c[3], c[4], c[5], c[6], c[7], c[8], wiki_cut(c[9], 80), wh[k] } }' \
    "$RT/vis.where" "$RT/vis.fields" | LC_ALL=C sort -t "$WIKI_TAB" -k6,6r -k2,2
}

# --- R1-19b modules ------------------------------------------------------------------------------

_wt_load_module() {  # <merge|legacy> <what>: sources lib/wiki-task-<name>.sh, else refuses
  local f="$WIKI_TOOL_DIR/lib/wiki-task-$1.sh"
  [ -f "$f" ] || refuse "$2 is not in this copy of the tool (lib/wiki-task-$1.sh is missing; it ships with the record merge and legacy import). Nothing was done."
  # shellcheck source=/dev/null
  . "$f" || internal_error "lib/wiki-task-$1.sh cannot be read"
}

# --- Entry point -----------------------------------------------------------------------------------

wiki_task_main() {
  local cmd a seen_end=false
  trap '_wt_on_exit' EXIT
  [ $# -ge 1 ] || usage_error "$_wt_usage"
  cmd="$1"; shift
  case "$cmd" in
    -h|--help|help) echo "$_wt_usage"; return 0 ;;
    -C) usage_error "task: -C goes before task: sumela-wiki -C <dir> task ..." ;;
    merge|verify-merge|compact)
      _wt_load_module merge "task $cmd"
      command -v wiki_task_merge_main >/dev/null 2>&1 || internal_error "lib/wiki-task-merge.sh defines no wiki_task_merge_main"
      wiki_task_merge_main "$cmd" "$@"; return $? ;;
    import-legacy)
      _wt_load_module legacy "task import-legacy"
      command -v wiki_task_legacy_main >/dev/null 2>&1 || internal_error "lib/wiki-task-legacy.sh defines no wiki_task_legacy_main"
      wiki_task_legacy_main "$@"; return $? ;;
    new|attach|rule|lift|confirm|decide|supersede|home|question|resolve|note|prune|continue|session|set|show|list|close) ;;
    *) usage_error "task: an unknown command; $_wt_usage" ;;
  esac
  # The option every command shares: --task <key>; "--" ends the options.
  WT_ARGS=() WT_NOPT=999999
  while [ $# -gt 0 ]; do
    a="$1"; shift
    if [ "$seen_end" = true ]; then WT_ARGS[${#WT_ARGS[@]}]="$a"; continue; fi
    case "$a" in
      --) seen_end=true; WT_NOPT=${#WT_ARGS[@]} ;;
      --task)
        [ $# -ge 1 ] && [ -n "$1" ] || usage_error "task $cmd: --task needs a key"
        [ -z "$WT_TASK" ] || usage_error "task $cmd: --task is given twice"
        _wt_key_ok "$1" || usage_error "task $cmd: --task takes a task key (<YYYY-MM-DD>-<slug>)"
        WT_TASK="$1"; shift ;;
      -C) usage_error "task: -C goes before task: sumela-wiki -C <dir> task $cmd ..." ;;
      *) WT_ARGS[${#WT_ARGS[@]}]="$a" ;;
    esac
  done
  case "$cmd" in
    new) _wt_cmd_new ;;
    attach) _wt_cmd_attach ;;
    rule) _wt_cmd_add R rule ;;
    decide) _wt_cmd_add D decide ;;
    question) _wt_cmd_add Q question ;;
    note) _wt_cmd_add N note ;;
    lift) _wt_cmd_strike R lift lifted ;;
    supersede) _wt_cmd_strike D supersede superseded ;;
    resolve) _wt_cmd_strike Q resolve resolved ;;
    prune) _wt_cmd_strike N prune pruned ;;
    confirm|home) _wt_cmd_inplace "$cmd" ;;
    continue) _wt_cmd_continue ;;
    session) _wt_cmd_session ;;
    set) _wt_cmd_set ;;
    close) _wt_cmd_close ;;
    show) _wt_cmd_show ;;
    list) _wt_cmd_list ;;
  esac
}
