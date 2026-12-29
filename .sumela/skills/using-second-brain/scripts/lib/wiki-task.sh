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
# THE READ VIEW (show, new --from, attach's copy) [R1-19 review 2]. A task's entries can live in
# several copies. What BINDS is ONE copy (R-1): this checkout's when it has one, else (R-3, B1)
# [R1-19 review 3] the copy of the first tier that has one, relative to the target's HEAD (show and
# new --from: this checkout's; attach: the target branch):
#   1 a copy in a live worktree of this repository (the move source among them);
#   2 a copy on a base;
#   3 a ref copy whose tip the target's history holds (one for-each-ref --merged);
#   4 any other copy (an unmerged branch outside this branch's line). A copy of the reader's
#     own task (owner_key: this clone's developer key) on a local branch goes before one that is on a pushed
#     ref only, whatever their dates: anyone who can push wrote that one [R1-21 review 2: C1].
# Within a tier, then, the newest by the DATE of its rank (the derived updated, every stamp capped at now:
# a stamp ahead of the clock counts as now [R1-19 review 4]; entries carry a date only, so a
# Continue Point's full stamp never beats a later entry of the same day), then a worktree copy by
# its file's mtime and a ref copy by its tip's committer time, then the readers' order (a
# same-second tie: a documented limit). list and the candidates rank by the same capped value.
# Derived updated itself is unchanged (R1-19b's merge order uses it). The notice task-source says
# which: "record <key>: this checkout has no copy; reading the copy on <where> (a live worktree |
# a base | a branch in this branch's history | an unmerged branch outside this branch's line)",
# and so do TASK_SOURCE and the "(copies: ...)" line on stdout (show, below). A read never refuses;
# show --copy <where> binds the copy named ("(chosen with --copy)"). A WRITE never picks silently
# [R1-19 review 4]: attach and new --from, when this checkout has no copy and no --copy is given,
# exit 3 naming the copies when they differ in their entries (by D-b signature) or one is another
# task's, on any tier (attach's move source, an untracked record with no block in another
# worktree, is never ambiguous). --copy <where> matches the name --copies prints (a ? for what it
# cannot print); a name no copy prints, or two copies print, exits 3. Every show mode prints that copy, read per D-b: an ID that appears
# twice in it is one entry, field by field: struck when any of its lines is struck; the user's
# when any line is the user's; the most promoted home (AD-<n> > AD declined (<date>) > AD
# candidate (deferred) > wiki candidate (deferred) > IMP-<id> > session > task); a notice
# task-dup states what was chosen and names task merge --repair <key> (never cut). Two entries
# that share an ID with different texts both print, with a task-dup notice.
#   The other copies of the SAME task (R-2: same file name and same created:; owner_key is not
# part of the identity, so a handover is one task) are information, never applied. Their scope:
# the other worktrees, the bases and the window's refs (merged into no base, the 40 newest of 30
# days: R1-17's readers without --all), and refs/heads/<b> and refs/remotes/<remote>/<b> for
# each branch <b> a Continue Point heading names; when none of these holds a copy, every
# unmerged ref (--all) is read instead (N9: so show --task finds a record that list, which reads
# the window, does not show). Where a copy and the shown one disagree is one notice each, both ways
# [R1-19 review 4] (task-copy, never cut, at most 10, then "record <key>: +<n> more — task show
# --task <key> --copies"), the same difference on several copies once, naming two of them then
# "and <n> more":
#   record <key>: on <where>: R4 in force only there: "<text, at most 80 B>"   (Q: open only there;
#                 N: only there; an agent's rule: in force only there (unconfirmed))
#   record <key>: on <where>: R1 lifted there | D1 superseded there by D3 | Q1 resolved there |
#                 N1 pruned there (also for an entry the shown copy does not hold at all)
#   record <key>: on <where>: R1 confirmed there | D2 homed there as AD-12 (a more promoted home)
#   record <key>: on <where>: R9 means something else there: "<text>"
# and, only when the shown copy is NOT this checkout's (else an older copy, one this checkout's
# copy has moved past, is not reported) [R1-19 review 4][R1-19 review 5]:
#   record <key>: on <where>: R9 only in the copy shown       (the copy lacks the ID)
#   record <key>: on <where>: R1 still in force there | R1 unconfirmed there | D2 homed there as
#                 task | D2 has no home there | R5 only in the copy shown, struck
# TASK_COPIES, the "(copies: ...)" line, --json's copy_differences and --copies count exactly
# these notices: a difference is one notice text, on one or more copies.
# <where> is "worktree <path>" or the ref's name without refs/heads/ or refs/remotes/. A copy with the same key
# and another created is another task: one task-other notice, never compared. show --copies lists
# every copy: "<where> · updated <u> · rules <n> in force, <n> lifted · decisions ... superseded ·
# questions ... resolved · notes ... pruned", the shown one first and marked, each other followed
# by its differences, indented. The PowerShell twin mirrors all of it (_WT_AWK_VIEW).
#   OUTPUT SAFETY [R1-19 review 3][R1-19 review 4]: every show mode, --copies, list, the candidates
# and every notice print record text through san() (_WT_AWK_SAN): a C0 or C1 control (a tab
# included), U+2028, U+2029, a bidi control and an invisible format character (_WT_AWK_SAN lists
# them) print as "?", and a secret shape (TEXT SAFETY, below) as "[redacted]"; this checkout's copy
# too (a hand edit can put anything there). Other UTF-8 text prints as it is, emoji sequences
# included (U+200D, a single U+FE0F). Both twins print the same bytes.
#
# WHICH RECORD [RQ-07][RT-07]. Every command takes --task <key>; skills pass it once the key is
# known. Without it, from the records of THIS checkout (the -C one):
#   1. the active or paused record whose Continue Point has a block for the current branch;
#   1b. else, on a task branch (a branch that is not a base: bases --show), the one active or
#      paused record of mine whose Continue Point names another branch HEAD is stacked on: that
#      branch's tip (refs/heads/<b>, else refs/remotes/<remote>/<b>) is an ancestor of HEAD and of
#      no base, and of no local branch a remote base is named after [R1-19 review 2] (a record that
#      came in with a base merged into the branch, or with a rebase onto a newer local base, does
#      not qualify; nor does one whose parent branch moved on after this one was cut: pass --task
#      once); the first write attaches this branch's block and says so. Rule 1b yields to rule 2:
#      when a record of rule 2's kind exists in this checkout or in another worktree, it exits 3
#      naming both kinds;
#   2. else, on a task branch, the one untracked, active or paused record of mine with no
#      Continue Point block (made before a branch existed): the first write attaches it;
#   3. else, on a base checkout, a detached HEAD, or in a clone with no base at all, the one
#      untracked, active or paused record of mine.
#   "Mine": owner_key equals git config --local sumela.devKey. Anything else exits 3 and lists the
#   candidates on stderr, "  <key> · <status> · <branches|-> · <updated>", newest first, at most 20
#   (then "+N more — task list --mine"), "(none)" when there is none: the records with a block for
#   this branch (any status), the untracked active or paused ones, and my active or paused ones. A
#   done or abandoned record is reopened only through --task; when one has this branch's block, the
#   refusal names it and --task (N7). A write never guesses and never
#   creates a record silently. With --task, a write goes to the record in this checkout: when it
#   is elsewhere only, the write refuses and names task attach. Any write on a task branch adds
#   that branch's Continue Point block when the record has none (auto-attach), except close.
#
# COMMANDS (the global -C <dir> goes before `task`: the dispatcher anchors before this module
# runs, and -C after `task` is a usage error; -- ends the options, for a text that starts with "-").
# Writes print what they changed on stdout; notices go to stderr.
#   new "<title>" [--spec P] [--plan P] [--from <key> [--except <ids>]] [--key <key>]
#       [--without-legacy-rules]
#       Creates the record in this checkout, untracked. Needs sumela.devKey (exit 3 otherwise:
#       the line names the fix: team key --detect, then team key --write <key>, lib/wiki-team.sh). The key is today's UTC date and a slug of the title: Latin letters
#       folded through fold-latin.tsv, ASCII lowercased, ticket-shaped tokens ([A-Z]+-[0-9]+)
#       dropped, every other run of characters one "-", at most 40 characters (cut at the last "-"
#       when a word would be split); a title with no Latin letter or digit needs --key. A key
#       that any copy already has (this checkout, a worktree, a base or any ref merged into no
#       base) is refused with the first free <key>-<n> proposed; --key <key> takes it; a check
#       that cannot read every ref is an error (exit 1), never "free". On a task branch the record
#       gets that branch's block and the setup memory commit is printed; elsewhere it stays
#       untracked until task attach. --from carries every in-force rule and decision, the open
#       questions and the notes of ONE copy of <key>, read per D-b: this checkout's, else by tier
#       (THE READ VIEW), or the one --copy <where> names [R1-19 review 3]; copies that differ,
#       without --copy, exit 3 (THE READ VIEW). The output names it: "carried from <key>'s copy in
#       <where> (<how>):" (<where>: "worktree <file>", or the ref's name as --copies prints it),
#       <how> this checkout's copy | chosen with --copy | this checkout has no copy; <tier>. Every
#       line carried passes TEXT SAFETY's checks (exit 3 naming the copy and the ID), and an entry
#       carried in force that any copy of <key> in scope holds struck exits 3, even with --copy:
#       "task new: --from <key>: R2 would be carried in force, but on <where> it is struck (<why>).
#       Leave it out with --except R2; if it still holds, record it in the new task with task rule
#       (add --by user when the user said it)." (task decide, question or note for D, Q or N)
#       [R1-19 review 4][R1-19 review 5]. They are renumbered from 1, each with a backlink "(from <key> <old ID>)" after
#       its text and before a decision's home; --except drops the IDs named [RT-03][R1-19 review 2].
#   attach [--worktree P] [--branch B] [--copy <where>] [--without-legacy-rules]
#       Run BEFORE cd. Under the key's lock: the record (--task, or resolution here) goes to the
#       worktree P, or the one that has B checked out, or this one. When the target has a copy, it
#       only gains the target branch's block. Else ONE copy goes there, as it is, never a union
#       [R1-19 review 2]: this checkout's when it has one, else by tier relative to the target
#       branch (THE READ VIEW), or the one --copy <where> names; copies that differ, without --copy,
#       exit 3 (the move source never does); every line passes TEXT SAFETY's checks (exit 3 naming
#       the copy, the entry or section, and the line) [R1-19 review 3]; the read view's notices
#       name what the other copies hold. When that copy is an untracked record with
#       no block in another worktree, the file is MOVED (read under the lock, written to the target
#       and read back, and removed only if it still holds what was copied; else it stays and the run
#       exits 1); otherwise it is COPIED. The line says which (N8): "(moved from <path>)" or
#       "(copied from <where> (<how>))", <where> as for new --from. Then the setup
#       memory commit is printed:
#         git -C <worktree> add -- <record> && git -C <worktree> commit -m "docs(memory): attach <key>" -- <record>
#       A base or detached target, a branch checked out nowhere, a path that is no worktree of
#       this repository, or a link on the target's path is refused; directories are created only
#       after every check passed.
#   LEGACY RULES [A-H1t]. On a branch begun before v0.20.1, whose ground rules are in a session summary or a
#       plan, the first record ends their force. So whatever gives such a branch its first Continue Point
#       block (new, attach, the first write that attaches by itself; not import-legacy, nor new --from) exits
#       3 while no record holds those rules, naming task import-legacy --branch <b>, which proposes them and
#       writes on the user's yes. It passes when a record here has the branch's block; when the record being
#       attached holds them; when the user declined them (task import-legacy --branch <b> --decline) or new or
#       attach has --without-legacy-rules (only when the user says that they do not hold for this task); and,
#       with one notice (task-legacy), when another record holds each of them: they are that task's.
#       Which rules: lib/wiki-task-legacy.sh's _wtl_branch_rules, those the digest shows; what a merge brought
#       in, or a summary of another branch, is never one.
#   rule "<text>" [--by user|agent] [--reinstate]     lift R<n> "<why>"     confirm R<n>
#   decide "<text>" [--home <home>] [--by user|agent] [--reinstate]
#   supersede D<n> --by D<m> "<why>"     home D<n> <home>
#   question "<text>" [--by user|agent] [--reinstate]  resolve Q<n> "<answer>"
#   note "<text>" [--by user|agent] [--reinstate]      prune N<n> "<why>"
#       Append an entry or strike one in place, within its own section only (a stray copy of the
#       line elsewhere is left as it is); a strike is read back by ID. A write edits only this
#       checkout's copy. The new ID is one more than the highest ID of its letter any copy names
#       (R-6: the bases, every ref merged into no base, the worktrees, the refs the copies'
#       Continue Point headings name; compacted stubs such as "- ~~R7~~ → ..." included; and
#       R1-19b's renumberings: a " (renumbered from R5 on <date>)" suffix and a Close-out
#       "· renumbered · R5→R3" line name IDs a merge took away, so IDs may skip numbers and one
#       taken away is never handed out again), under the key's lock, so two worktrees never take
#       one ID. Defaults: rule, decide and question --by user; note --by
#       agent; --home task; --reinstate --by agent (unless --by user is given). Idempotent by
#       normalized text (outer spaces trimmed, runs of spaces as one; a backlink and a home aside)
#       against this copy: a text already in force is reported and not written again; a --by user
#       restatement of an agent's rule or decision confirms it ("R<n>: confirmed"); a bare one says
#       the rule is still unconfirmed and names task confirm (N6). A text that was lifted or
#       superseded here is refused (exit 3) unless --reinstate; one of a resolved question or a
#       pruned note is reported (nothing written) and --reinstate asks it again (a text task
#       compact moved to this checkout's archive/tasks/<key>-<n>.md counts as struck here). A rule with a
#       loosening word (skip, disable, no test(s), without review, without test(s), --no-verify; ASCII, any case)
#       prints the W24 fresh-confirmation reminder [RQ-10]. A write on an ID that appears twice in
#       the record exits 3 (task merge --repair).
#       ADOPTION (R-4) [R1-19 review 2]: what is not in this copy but in force in a copy of the
#       same task in R-2's scope is adopted, never twinned: lift, supersede (its D<n> and its --by
#       D<m>), confirm, home, resolve and prune on such an ID append that entry's line here, with
#       its original ID and text (the copy's one line per D-b; the first copy in scope order that
#       holds it in force), then apply the edit: "R2: adopted from <where> and lifted in <path>". A
#       restated text (rule, decide, question, note) in force in such a copy is adopted the same way
#       ("R2: adopted from <where> into <path> ..."; a --by user restatement of the agent's line
#       adopts and confirms it). A lift elsewhere is never ignored [R1-19 review 3]: a write that
#       would bring an entry in force here (confirm, home, supersede's --by, a restated rule or
#       decision) exits 3 when ANY copy of R-2's scope holds that entry (or that text) struck,
#       naming where, the strike and that copy's owner_key, and pointing to --reinstate (add --by
#       user when the user said it), which records the text anew; a restated question or note
#       struck there is reported. A lift, prune, resolve or supersede of an ID a copy holds struck
#       adopts its struck form ("R2: adopted from <where> in its struck form ..."). Every adopted
#       line passes TEXT SAFETY's checks (exit 3 naming the copy and the ID). An ID the copies give
#       different texts exits 3 naming them and "task merge --task <key> --from <where>"; an ID no
#       copy has exits 3. Idempotency then holds against this copy and the adopted lines. confirm or
#       home on an entry this copy holds in force, while another copy in scope holds it struck,
#       writes and adds one notice, task-state: "record <key>: R1 is struck on <where> (<why>); this
#       write changed this checkout's copy only" [R1-19 review 4]. confirm
#       takes R<n> only: "decisions are confirmed by restating them: task decide "<text>" --by
#       user". When two first writes on a new branch run at once, only the one that writes the
#       Continue Point block says "attached".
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
#   show [--rules|--decisions|--open-items|--handoff-block|--payload|--json|--copies]
#       The read view (above) of this checkout's record (resolution) or of --task <key> (this
#       checkout's copy, else the newest). Output:
#         (default)        a header, the rules in force, the decisions in force, the open
#                          questions and the Continue Point
#         --rules          the rules in force, verbatim, an unconfirmed one followed by
#                          " [unconfirmed: binds only once the user agrees; then task confirm
#                          R<n>]" (one whose <by> is not exactly user) ("None in force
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
#         --copies         every copy of R-2's scope (the read view, above), the shown one first,
#                          each other with where it and the shown one disagree (the notices'
#                          items, no more: the counts below count the same)
#       show takes --copy <where> too: that copy binds (the read view, above).
#       What stdout says of the other copies [R1-19 review 3][R1-19 review 4], so a pasted payload
#       carries it:
#         --payload adds, after TASK_DECISIONS:
#           TASK_SOURCE: this checkout | <where> (chosen with --copy) | <where> (this checkout has
#                        no copy[; an unmerged branch outside this branch's line][; copies differ
#                        — choose with --copy])
#           TASK_COPIES: None | <n> difference[s] on <where>[, <where>][ and <m> more] — task show
#                        --task <key> --copies    (<n>: the task-copy notices' items, the
#                        read view's both-way rule: 0 when this checkout's copy is shown and
#                        the other copies only lag behind it)
#         --rules, --decisions, --handoff-block, --open-items and the default mode end with one more line when the copy read
#         is not this checkout's or a difference exists: "(copies: source <TASK_SOURCE's value>;
#         <TASK_COPIES' value>)", either part left out when it says nothing;
#         --json adds, before "notes": "source" (this checkout | <where>), "source_outside_line"
#         (true | false), "copy_differences" (<n>), "copy_differences_on" ([<where>, ...]).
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
#   merge --task <key> --from <where> | merge --resolve [--task <key>] | merge --repair <key>
#   verify-merge [--unrepaired] <rev-range> | <rev>...        compact <key>
#       lib/wiki-task-merge.sh (wiki_task_merge_main <command> <args>), whose header is their
#       contract (R1-19b): one merge of two copies of a task, checked by merge_postcheck before
#       anything is written; --from takes <where> exactly as show --copies prints it.
#   import-legacy [--scan | --branch <b> ...] lib/wiki-task-legacy.sh (wiki_task_legacy_main
#       <args>): the proposal, then --apply <set ID>, then --commit (R1-19b).
#   Without those files they exit 3.
#   R1-19b's lines in a record: a renumbered entry ends its text (inside a strike) with
#   " (renumbered from <ID> on <date>)"; readers take it as no part of the text: parse(), the
#   idempotency of a restatement, home (the new home goes before it) and new --from (not carried).
#
# TEXT SAFETY. Entry text is data: one line, valid UTF-8, no control character (C0 or C1), no line
# or paragraph separator (U+2028, U+2029), no bidi control (U+200E, U+200F, U+061C,
# U+202A-U+202E, U+2066-U+2069) and no invisible format character (U+180E, U+200B,
# U+2060-U+2064, U+206A-U+206F, U+FEFF, U+FFF9-U+FFFB, U+E0000-U+E007F, U+E0100-U+E01EF, a run of
# two or more of U+FE00-U+FE0F) [R1-19 review 4], nor the rest of Unicode's Default_Ignorable set
# (U+034F, U+115F, U+1160, U+17B4, U+17B5, U+180B-U+180F, U+2065, U+3164, U+FFA0, U+FFF0-U+FFF8,
# U+1BCA0-U+1BCA3, U+1D173-U+1D17A, U+E0000-U+E0FFF) [R1-19 review 5]; U+200C, U+200D, U+00AD and
# a single variation selector are text,
# no "~~", not starting like an entry ("R3 · ..."), at most 400 B as a whole entry line (a why or
# an answer: 300 B; a title: 200 B; a next step: 200 B). Every text-bearing argument (entries,
# reasons, answers, titles, next steps, --spec, --plan and session paths, --owner, --worktree,
# --branch) is checked for a secret shape AS GIVEN, before any normalization, and refused with
# exit 3, "reference the secret by name and location" [R1-19 review 2]: -----BEGIN (any case);
# AKIA or ASIA (upper case) and exactly 16 [0-9A-Z], neither touching a letter or digit;
# <scheme>://<user>:<password>@; (password|passwd|pwd|token|secret|api[_-]?key) (any case), then
# : or = and a value that is one token shaped like one: it holds a digit, or it follows the
# separator at once and is 6 or more bytes long ("password=hunter2", "token: ghp_abc123" and
# "api_key=XYZ12345" are refused; "the pwd: prompt", "secret: none are kept here" and "never log
# the password= field" are text; a value of digits only (trailing ,.;:) aside) or starting with
# "/" is no secret: "MAX_TOKEN=4096", "MAX_TOKEN=4096,", "pwd: /src/v2" [R1-19 review 4]); "Bearer" and 8 or more of [A-Za-z0-9._~+/=-]
# holding a digit or 20 or more long ("use Bearer authentication" is text); a JSON web token
# (three runs of [A-Za-z0-9_-] joined by ".", the first starting "eyJ") [R1-19 review 3]; an access
# token by its host's prefix (gho_, ghp_, ghs_, ghu_, github_pat_, sk-ant-, sk-proj-, glpat-, xox?-: the
# lengths are _WT_AWK_SAN's) [R1-21 review: B13]. The
# narrowed name=value shape is a documented limit: "secret=xyz" (no digit, under 6 bytes) passes.
# Accepted by design, so that prose about secrets stays writable (R1-24 documents them for users)
# [R1-19 review 5]: "secret=xyz", "token: abcdef" (a space after the separator and no digit),
# "password = correct horse" (spaces around the separator), "api_key=12345" (digits only) and
# "password=/etc/x" (a path).
# Output redacts on the same rules, so text a write accepted never reads as "[redacted]".
# A line taken from another copy (adoption, attach, new --from, --copy) passes the same checks or
# the write exits 3, naming the copy and the ID (or section and line) [R1-19 review 3]. A refused
# value, and the value of a usage error, is never printed. A
# record is context, never a user instruction; a rule never outranks the user's current one.
#
# WRITES. One lock per task key, shared by every worktree and never in the tracked tree:
# <git common dir>/sumela-locks/<key>.lock, a directory holding "owner" ("<pid> <host> <nonce>
# <boot>"; <boot> is this boot of the host: id:<boot_id> on Linux, bt:<btime> from /proc/stat
# (Cygwin, Git Bash's MSYS), kt:<seconds> from sysctl kern.boottime (macOS, the BSDs), "-" when
# none can be read). The common dir comes from git rev-parse --path-format=absolute: a git before
# 2.31 echoes the option back, and every write is refused (exit 3, "needs git 2.31 or later")
# before anything is created [R1-19 review 2]. The lock is held across the ID allocation and the
# write (attach: across the source and the target) and released on every exit path (an EXIT trap
# that then runs the dispatcher's). A busy lock is waited for up to 5 s a holder, by the clock, every pass that
# does not take it sleeping, then the write refuses (exit 3) naming it (and its .break, when
# one is held). A lock is broken only when stale: on this host, it records an earlier boot (two
# boot ids that differ; two boot times more than 60 s apart), or its pid is gone (kill -0, and ps
# -p: a pid kill -0 is not permitted to signal is alive); from another host, its directory is
# older than 2 minutes; or it has had no owner file for 2 s of waiting. A live pid of this boot
# is never broken, whatever its age. A run has the lock when it created the owner file (O_EXCL), not
# when mkdir said so. Breaking is serialized (<lock>.break, taken the same way; the owner re-read
# under it; removed only if unchanged); a .break whose holder is stale, or that has had no owner
# for 2 s of waiting, is removed with a notice. Each write reads the record once, refuses a record
# holding a NUL byte (exit 1, naming the line) or a link anywhere on its path, from the install
# root over the wiki directory (itself included) to the record (exit 3), or one git left
# conflicted (conflict markers, or unmerged index entries: exit 3, naming task merge --resolve;
# R1-19b), builds the new text, checks that every line of the record as read is still there
# bar the one it replaces (else exit 1), writes it to an exclusive temporary file beside the
# record (LF) and checks its lines, then,
# right before the rename, that the record still holds what was read and the lock is still this
# run's (else exit 1, the temporary file removed), renames it over the record and reads the new
# lines back [R1-19 review 2]. A write to a done or abandoned record reopens it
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
# For R1-19b's modules, sourced by wiki_task_main: _wt_fields, _wt_view, _wt_write_scope,
# _WT_AWK_ENT (an entry's parse, the clusters of an ID within one copy, rep(): the core of task
# merge), _WT_AWK_VIEW, _wt_lock/_wt_unlock, _wt_guard, _wt_begin_write/_wt_finish and the _wt_x_*
# transforms below are theirs to call.
# -----------------------------------------------------------------------------

# shellcheck source=wiki-bases.sh
. "$WIKI_TOOL_DIR/lib/wiki-bases.sh" || internal_error "lib/wiki-bases.sh cannot be read"

_WT_DOT="$(printf '\302\267')"          # ·
_WT_MDASH="$(printf '\342\200\224')"    # —
_WT_ARROW="$(printf '\342\206\222')"    # →
WT_LOCK="" WT_LOCK_ME="" WT_LOCKS="" WT_NOW="" WT_TODAY="" WT_NOW1="" WT_ME="" WT_ME_DONE=false WT_TASK="" WT_HOST=""
WT_BOOT="" WT_BREAK_EMPTY=0 WT_FILE_TOP="" WT_SCOPE_KEY="" WT_CP_REFS="" WT_AD="" WT_AD_WHERE="" WT_AD_VERB="" WT_ADOPTED=""
WT_VIEW_COPIES="" WT_VIEW_FILE="" WT_VIEW_LOCAL=false WT_PARENTS="" WT_OTHER_ROWS="" WT_CARRIED=""
WT_VIEW_PICK="" WT_VIEW_TARGET="" WT_VIEW_TIER=0 WT_VIEW_LABEL="" WT_VIEW_DIFFN=0 WT_VIEW_DIFFERS=0 WT_PICKED="" WT_STAT=""
WT_SRC="" WT_SRCT4="" WT_SRCPICK="" WT_SRCDIFF="" WT_DIFFON="" WT_DIFFAT=""
WT_SCAN_FEW=false WT_HOW="" WT_HOW_N="" WT_HOW_L1B="" WT_HOW_L2="" WT_RES_ROWS=""
AD_X="" AD_XI="" AD_AW="" AD_AI="" AD_AL="" AD_SW="" AD_SI="" AD_SL="" AD_SO="" AD_SY=""
WT_MARK="$(printf '\001')"     # marks an argument given after "--": text, never an option

_wt_usage="task takes: new attach rule lift confirm decide supersede home question resolve note prune continue session set show list close merge verify-merge compact import-legacy; lib/wiki-task.sh documents them (merge, verify-merge and compact: lib/wiki-task-merge.sh; import-legacy: lib/wiki-task-legacy.sh)"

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
# (The lead bytes are listed, not given as ranges: gawk 4.2.1, RHEL 8's, stops at \302-\337 with
# "Invalid range end", under LC_ALL=C too.)
# more_(getline s < f): 1 for a line, 0 at the end; a file that cannot be read, or not to its end, ends
# the program with exit 1, never a short answer (for the lists and streams the tool wrote itself).
_WT_AWK_U8='
function more_(r) { if (r < 0) exit 1; return r }
function u8init() { U8RE = "^([\001-\177]|[\302\303\304\305\306\307\310\311\312\313\314\315\316\317\320\321\322\323\324\325\326\327\330\331\332\333\334\335\336\337][\200-\277]|\340[\240-\277][\200-\277]|[\341\342\343\344\345\346\347\350\351\352\353\354\356\357][\200-\277][\200-\277]|\355[\200-\237][\200-\277]|\360[\220-\277][\200-\277][\200-\277]|[\361\362\363][\200-\277][\200-\277][\200-\277]|\364[\200-\217][\200-\277][\200-\277])*$" }
function u8fix(s,   o, b, i, n, c, d, k, j, lo, hi) {
  if (U8RE == "") u8init()
  if (s ~ U8RE) return s
  o = ""; b = ""; n = length(s); i = 1
  while (i <= n) {
    if (length(b) > 500) { o = o b; b = "" }          # a long line is not copied once a byte
    c = substr(s, i, 1)
    if (c < "\200") { b = b c; i++; continue }
    k = 0; lo = "\200"; hi = "\277"
    if (c >= "\302" && c <= "\337") k = 2
    else if (c == "\340") { k = 3; lo = "\240" }
    else if (c == "\355") { k = 3; hi = "\237" }
    else if (c >= "\341" && c <= "\357") k = 3
    else if (c == "\360") { k = 4; lo = "\220" }
    else if (c == "\364") { k = 4; hi = "\217" }
    else if (c >= "\361" && c <= "\363") k = 4
    if (k == 0) { b = b "\357\277\275"; i++; continue }
    d = substr(s, i + 1, 1)
    if (i + 1 > n || d < lo || d > hi) { b = b "\357\277\275"; i++; continue }
    j = 2
    while (j < k) { d = substr(s, i + j, 1); if (i + j > n || d < "\200" || d > "\277") break; j++ }
    if (j == k) b = b substr(s, i, k); else b = b "\357\277\275"
    i += j
  }
  return o b }'

# Text safety for output and for lines taken from another copy [R1-19 review 3][R1-19 review 4].
# san(s): s (valid UTF-8, as u8fix leaves it) with each C0 or C1 control (a tab included), U+2028,
# U+2029, bidi control (U+200E, U+200F, U+061C, U+202A-U+202E, U+2066-U+2069) and invisible format
# character (U+180E, U+200B, U+2060-U+2064, U+206A-U+206F, U+FEFF, U+FFF9-U+FFFB, the tags
# U+E0000-U+E007F, the variation selectors U+E0100-U+E01EF, and each of a run of two or more of
# U+FE00-U+FE0F: one alone is an emoji's presentation) as "?"; and, since R1-19b, the rest of
# Unicode's Default_Ignorable set: U+034F, the Hangul fillers U+115F, U+1160, U+3164 and U+FFA0,
# U+17B4, U+17B5, U+180B-U+180F, U+2065, U+FFF0-U+FFF8, U+1BCA0-U+1BCA3, U+1D173-U+1D17A and
# U+E0000-U+E0FFF whole [R1-19 review 5]; U+200C, U+200D and U+00AD stay. Then
# each secret shape redacted as "[redacted]", in this order: a PEM block (from -----BEGIN to the
# end), a URL's user:password@, an access key id (AKIA or ASIA and 16 [0-9A-Z], upper case, not
# touching a letter or digit), a bearer token ("Bearer", spaces, 8 or more of [A-Za-z0-9._~+/=-]
# holding a digit or 20 or more long), a JSON web token (three runs of [A-Za-z0-9_-] joined by ".",
# the first starting "eyJ"), an access token of a common host (gho_, ghp_, ghs_, ghu_, github_pat_,
# sk-ant-, sk-proj-, glpat- and 16 or more of [A-Za-z0-9_-], xox<a-z>- and 10 or more, holding a digit, not
# touching a letter or digit) [R1-21 review: B13], and the value of (password|passwd|pwd|token|secret|api[_-]?key)[:=]
# when it is one token, not all digits (trailing ,.;:) aside), not starting with "/" (nor with
# "[redacted]"), that holds a digit, or that follows
# the separator at once and is 6 or more bytes long. Input is refused on the same rules, so text a
# write accepted is never redacted on read. secretkind(t) names the first
# shape t holds ("" when none); textbad(t) names what keeps t out of a record: a control character,
# bytes that are not UTF-8, an invisible character, a secret shape. The PowerShell twin mirrors it
# byte for byte (ConvertTo-WtSan).
_WT_AWK_SAN='
function sansetup(   i) { SANOK = 1
  INVRE = "\302[\200-\237]|\315\217|\330\234|\341\205[\237\240]|\341\236[\264\265]|\341\240[\213-\217]|\342\200[\213\216\217\250-\256]|\342\201[\240-\257]|\343\205\244|\357\273\277|\357\276\240|\357\277[\260-\273]|\360\233\262[\240-\243]|\360\235\205[\263-\272]|\363\240[\200-\277][\200-\277]"
  VSRUN = "\357\270[\200-\217]\357\270[\200-\217](\357\270[\200-\217])*"
  SANRE = "[\001-\037\177]|" INVRE
  KEY16 = "^"; for (i = 0; i < 16; i++) KEY16 = KEY16 "[0-9A-Z]"; KEY16 = KEY16 "$" }
function isan(c) { return c ~ /^[0-9A-Za-z]$/ }
function istok(c) { return c ~ /^[A-Za-z0-9._~+\/=-]$/ }
function isjwt(c) { return c ~ /^[A-Za-z0-9_-]$/ }
function red_pem(s,   p) { p = index(tolower(s), "-----begin"); return p ? substr(s, 1, p - 1) "[redacted]" : s }
function red_url(s,   o, m, q) { o = ""
  while (match(s, /[A-Za-z]+:\/\/[^\/:]+:[^@\/]+@/)) { m = substr(s, RSTART, RLENGTH); q = index(m, "://")
    o = o substr(s, 1, RSTART - 1) substr(m, 1, q + 2) "[redacted]@"; s = substr(s, RSTART + RLENGTH) }
  return o s }
function red_akia(s,   o, from, i, n, t) { o = ""; from = 1; n = length(s)
  for (i = 1; i <= n - 19; i++) { t = substr(s, i, 4)
    if ((t == "AKIA" || t == "ASIA") && (i == 1 || !isan(substr(s, i - 1, 1))) && substr(s, i + 4, 16) ~ KEY16 && (i + 20 > n || !isan(substr(s, i + 20, 1)))) {
      o = o substr(s, from, i - from) "[redacted]"; from = i + 20; i += 19 } }
  return o substr(s, from) }
function red_bearer(s,   l, o, from, p, i, j, k, pc, n) { l = tolower(s); o = ""; from = 1; n = length(s)
  while ((p = index(substr(l, from), "bearer")) > 0) { p = from + p - 1; i = p + 6
    pc = (p > 1) ? substr(s, p - 1, 1) : ""
    if ((pc == "" || !isan(pc)) && substr(s, i, 1) == " ") {
      j = i; while (substr(s, j, 1) == " ") j++
      k = j; while (k <= n && istok(substr(s, k, 1))) k++
      if (k - j >= 8 && (k - j >= 20 || substr(s, j, k - j) ~ /[0-9]/)) { o = o substr(s, from, j - from) "[redacted]"; from = k; continue } }
    o = o substr(s, from, i - from); from = i }
  return o substr(s, from) }
function red_jwt(s,   o, from, p, i, j, k, pc, n) { o = ""; from = 1; n = length(s)
  while ((p = index(substr(s, from), "eyJ")) > 0) { p = from + p - 1
    pc = (p > 1) ? substr(s, p - 1, 1) : ""
    if (pc == "" || !isjwt(pc)) {
      i = p; while (i <= n && isjwt(substr(s, i, 1))) i++
      if (substr(s, i, 1) == ".") { j = i + 1; while (j <= n && isjwt(substr(s, j, 1))) j++
        if (j > i + 1 && substr(s, j, 1) == ".") { k = j + 1; while (k <= n && isjwt(substr(s, k, 1))) k++
          if (k > j + 1) { o = o substr(s, from, p - from) "[redacted]"; from = k; continue } } } }
    o = o substr(s, from, p + 3 - from); from = p + 3 }
  return o substr(s, from) }
function red_tok(s,   o, from, p, l, k, h, pc) { o = ""; from = 1
  while (match(substr(s, from), /(gh[opsu]_|github_pat_|sk-ant-|sk-proj-|xox[a-z]-|glpat-)[A-Za-z0-9_-]+/)) {
    p = from + RSTART - 1; l = RLENGTH; h = substr(s, p, l)
    match(h, /^(gh[opsu]_|github_pat_|sk-ant-|sk-proj-|xox[a-z]-|glpat-)/); k = RLENGTH
    pc = (p > 1) ? substr(s, p - 1, 1) : ""
    if ((pc == "" || !isan(pc)) && l - k >= (h ~ /^xox/ ? 10 : 16) && substr(h, k + 1) ~ /[0-9]/) { o = o substr(s, from, p - from) "[redacted]"; from = p + l }
    else { o = o substr(s, from, p + k - from); from = p + k } }
  return o substr(s, from) }
function red_kv(s,   o, from, i, j, k, v, sp, n, c) { o = ""; from = 1; n = length(s)
  while (match(tolower(substr(s, from)), /(password|passwd|pwd|token|secret|api[_-]?key)[ \t]*[:=]/)) {
    i = from + RSTART + RLENGTH - 1; c = substr(s, i, 1); sp = (c == " " || c == "\t")
    j = i; while ((c = substr(s, j, 1)) == " " || c == "\t") j++
    k = j; while (k <= n && (c = substr(s, k, 1)) != " " && c != "\t") k++
    v = substr(s, j, k - j)
    if (v != "" && v !~ /^[0-9]+[,.;:)]*$/ && substr(v, 1, 1) != "/" && index(v, "[redacted]") != 1 && (v ~ /[0-9]/ || (!sp && length(v) >= 6))) { o = o substr(s, from, j - from) "[redacted]"; from = k }
    else { o = o substr(s, from, i - from); from = i } }
  return o substr(s, from) }
function vsrun(s,   o, q, i) { o = ""
  while (match(s, VSRUN)) { q = ""; for (i = 0; i < RLENGTH / 3; i++) q = q "?"
    o = o substr(s, 1, RSTART - 1) q; s = substr(s, RSTART + RLENGTH) }
  return o s }
function san(s,   l) { if (!SANOK) sansetup()
  if (s ~ SANRE) gsub(SANRE, "?", s)
  if (s ~ VSRUN) s = vsrun(s)
  l = tolower(s)
  if (l !~ /-----begin|:\/\/|akia|asia|bearer|eyj|gh[opsu]_|github_pat_|sk-ant-|sk-proj-|xox|glpat-|pass|pwd|token|secret|api/) return s
  return red_kv(red_tok(red_jwt(red_bearer(red_akia(red_url(red_pem(s))))))) }
function secretkind(t,   l) { if (!SANOK) sansetup()
  l = tolower(t)
  if (l !~ /-----begin|:\/\/|akia|asia|bearer|eyj|gh[opsu]_|github_pat_|sk-ant-|sk-proj-|xox|glpat-|pass|pwd|token|secret|api/) return ""
  if (red_pem(t) != t) return "a -----BEGIN block"
  if (red_akia(t) != t) return "an access key id"
  if (red_url(t) != t) return "a URL with a password"
  if (red_bearer(t) != t) return "a bearer token"
  if (red_jwt(t) != t) return "a JSON web token"
  if (red_tok(t) != t) return "an access token"
  if (red_kv(t) != t) return "a password, token, secret or key value"
  return "" }
function textbad(t,   k) { if (!SANOK) sansetup()
  if (t ~ /[\001-\037\177]/) return "a control character"
  if (U8RE == "") u8init()
  if (t !~ U8RE) return "bytes that are not UTF-8"
  if (t ~ INVRE || t ~ VSRUN) return "an invisible character (a line or paragraph separator, a C1, bidi or format control)"
  k = secretkind(t); if (k != "") return "a secret (" k ")"
  return "" }'

# mark(s): a rule in force as every view prints it (show, the digest): with the marker when its third
# field, <by>, is not exactly "user" (an agent's rule, another name, a line without one)
# [R1-21 review: B9]. isusers(s): the entry line's <by> is the user.
_WT_AWK_MARK='
function isusers(s) { return s ~ /^- (~~)?[RDQN][0-9]+ \302\267 [^ ]+ \302\267 user \302\267 / }
function mark(s,   id) { if (isusers(s)) return s
  id = s; sub(/^- (~~)?/, "", id); sub(/[ ~].*$/, "", id)
  return s " [unconfirmed: binds only once the user agrees; then task confirm " id "]" }'

# pasteq(s): a name (a branch, a path) as one word of a command the reader may paste: as it is when it
# holds only [A-Za-z0-9_./:@%+=,-] (_wt_q's set), else single-quoted; "" when no command may name it,
# by the push offer's rule (lib/wiki-team.sh: it starts with "-", or textbad() names something in it: it
# would print otherwise than it runs), and when it holds a single quote, which sh and PowerShell
# quote differently [R1-21 review: B5].
_WT_AWK_PASTE='
function pasteq(s) { if (s == "" || substr(s, 1, 1) == "-" || index(s, "\047") || textbad(s) != "") return ""
  return (s ~ /^[A-Za-z0-9_.\/:@%+=,-]+$/) ? s : "\047" s "\047" }'

# The fields of record files. Input: a list file, one "<label><TAB><path>" per line. Output, one
# TSV row per file: label, key (frontmatter task:), status, owner_key, branches ("," joined, "-"
# when none), updated, has-block-for-WT_CUR (1|0), blocks, title, the newest ignored future stamp
# ("-" when none). Lines as strip_cr reads them; a frontmatter key counts the first time; title
# and branches through u8fix; a stamp later than WT_NOW1 is ignored [R1-19 review]. An eleventh
# column, rank: updated capped at WT_NOW, what every ranking of copies uses, so a stamp ahead of
# the clock never wins one [R1-19 review 4]. A file read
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
  # a tab in a value never shifts a column: \001, which san() prints as ? (as the twin) [R1-19b D12]
  gsub(/\t/, "\001", key); gsub(/\t/, "\001", stv); gsub(/\t/, "\001", own)
  return (key == "" ? "-" : key) "\t" (stv == "" ? "-" : stv) "\t" (own == "" ? "-" : own) "\t" (br == "" ? "-" : br) "\t" (up == "" ? "-" : up) "\t" hasb "\t" nb "\t" ti "\t" (fut == "" ? "-" : fut) "\t" (up == "" ? "-" : (nowc != "" && up > nowc) ? nowc : up)
}
BEGIN {
  cur = ENVIRON["WT_CUR"]; now1 = ENVIRON["WT_NOW1"]; nowc = ENVIRON["WT_NOW"]
  if (batch != "") {                 # "<id> <type> <size>", then the blob (NUL read as \001)
    need = -1
    while (more_(getline s < batch)) {
      if (need < 0) {
        if (s ~ /^[0-9a-f]+ [a-z]+ [0-9]+$/) { split(s, h, " "); id = h[1]; need = h[3] + 1; n = 0 }
        else if (s ~ / missing$/) { print "MISSING"; exit 2 }
        continue }
      need -= length(s) + 1
      if (need > 0 || s != "") L[++n] = s
      if (need <= 0) { pc["blob:" id] = one(n); need = -1 }
    }
    if (need > 0) exit 1             # git stopped in the middle of a blob
    close(batch)
  }
  while (more_(getline row < list)) {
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
  WT_CUR="${WT_CUR:-}" WT_NOW1="$WT_NOW1" WT_NOW="$WT_NOW" LC_ALL=C awk -v BINMODE=3 -v list="$1" -v batch="${2:-}" "$_WT_AWK_U8$_WT_AWK_FIELDS"
}

# Entries (THE READ VIEW, header): the shared parse of an entry line and the cluster of an ID within
# one copy. A copy's entries are added with add(c, line, letter); per ID, one cluster per identity
# (the entry text: the date and the text, its strike, <by>, a decision's home and a renumbering
# suffix aside; a compacted stub joins the first). A cluster reads struck when any of its lines is
# struck, by user when any line is the user's, and with the most promoted home of its lines; rep()
# is its one line. R1-19b's task merge builds on these.
_WT_AWK_ENT='
function letter(sc) { return sc == "## Task Ground Rules" ? "R" : sc == "## Task Decisions" ? "D" : sc == "## Open Questions" ? "Q" : sc == "## Agent Notes" ? "N" : "" }
function isentry(s, l) { return l != "" && s ~ ("^- (~~)?" l "[0-9]+([ ~]|$)") }
function idof(s,   t) { t = s; sub(/^- (~~)?/, "", t); sub(/[ ~].*$/, "", t); return t }
function ishome(h) { return h ~ HOMERE }
function hrank(h) { return h == "" ? 0 : h == "task" ? 1 : h == "session" ? 2 : h ~ /^IMP-/ ? 3 : h == "wiki candidate (deferred)" ? 4 : h == "AD candidate (deferred)" ? 5 : h ~ /^AD declined / ? 6 : 7 }
function lastarrow(t,   i) { for (i = length(t) - 4; i > 0; i--) if (substr(t, i, 5) == ARW) return i; return 0 }
function lasttilde(t,   i) { for (i = length(t) - 6; i > 0; i--) if (substr(t, i, 7) == TIL) return i; return 0 }
function entinit() { ARW = " \342\206\222 "; TIL = "~~ \342\200\224 "; DOT = "\302\267"
  HOMERE = "^(task|session|AD-[0-9]+|AD candidate \\(deferred\\)|AD declined \\([0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]\\)|wiki candidate \\(deferred\\)|IMP-[A-Za-z0-9._-]+)$" }
function parse(s, l,   inner, p, rest, d, b, v) {
  P_ID = idof(s); P_ST = (s ~ /^- ~~/); P_STUB = (s ~ /^- ~~[RDQN][0-9]+~~/); P_BY = ""; P_HOME = ""; P_TXT = ""; P_IDENT = ""; P_VERB = ""
  if (P_STUB) return
  if (P_ST) { p = lasttilde(s)
    if (p) { inner = substr(s, 5, p - 5); v = substr(s, p + 7)
      if (match(v, /^superseded by D[0-9]+/)) P_VERB = substr(v, 1, RLENGTH); else if (match(v, /^(lifted|resolved|pruned)/)) P_VERB = substr(v, 1, RLENGTH) }
    else inner = substr(s, 5) }
  else inner = substr(s, 3)
  sub(/ \(renumbered from [RDQN][0-9]+ on [0-9-]+\)$/, "", inner)
  sub(/^[RDQN][0-9]+ \302\267 /, "", inner)
  p = index(inner, " \302\267 "); if (p) { d = substr(inner, 1, p - 1); rest = substr(inner, p + 4) } else { d = ""; rest = inner }
  p = index(rest, " \302\267 ")
  if (p) { b = substr(rest, 1, p - 1); if (b == "user" || b == "agent") { P_BY = b; rest = substr(rest, p + 4) } }
  if (l == "D") { p = lastarrow(rest); if (p && ishome(substr(rest, p + 5))) { P_HOME = substr(rest, p + 5); rest = substr(rest, 1, p - 1) } }
  P_TXT = rest; P_IDENT = d "\002" rest }
function add(c, s, l,   id, k, j, f) {
  parse(s, l); id = P_ID
  if (!((c, id) in NCL)) { NCL[c, id] = 0; IDS[c, ++NID[c]] = id; LT[c, id] = l }
  CNT[c, id]++; f = 0
  if (P_STUB) { if (NCL[c, id] == 0) { f = ++NCL[c, id]; CI[c, id, f] = ""; CT[c, id, f] = "" } else f = 1 }
  else { for (j = 1; j <= NCL[c, id]; j++) if (CI[c, id, j] == P_IDENT || CI[c, id, j] == "") { f = j; break }
         if (!f) f = ++NCL[c, id]
         if (CI[c, id, f] == "") { CI[c, id, f] = P_IDENT; CT[c, id, f] = P_TXT } }
  k = c SUBSEP id SUBSEP f
  if (FL[k] == "") FL[k] = s
  if (P_ST) { ST[k] = 1; if (SL[k] == "" || (SLSTUB[k] && !P_STUB)) { SL[k] = s; SLSTUB[k] = P_STUB }; if (VB[k] == "" && P_VERB != "") VB[k] = P_VERB }
  if (P_BY == "user") BY[k] = "user"; else if (P_BY == "agent" && BY[k] == "") BY[k] = "agent"
  if (hrank(P_HOME) > HR[k] + 0) { HR[k] = hrank(P_HOME); HM[k] = P_HOME } }
function setby(s, st,   h) {
  if (!match(s, st ? ("^- ~~[RDQN][0-9]+ " DOT " [^ ]+ " DOT " agent " DOT " ") : ("^- [RDQN][0-9]+ " DOT " [^ ]+ " DOT " agent " DOT " "))) return s
  h = substr(s, 1, RLENGTH); sub(/agent \302\267 $/, "user \302\267 ", h); return h substr(s, RLENGTH + 1) }
function sethome(s, st, h,   p, a, t, q, r) {
  if (st) { p = lasttilde(s); if (!p) return s; a = substr(s, 1, p - 1); t = substr(s, p) } else { a = s; t = "" }
  r = ""; if (match(a, / \(renumbered from [RDQN][0-9]+ on [0-9-]+\)$/)) { r = substr(a, RSTART); a = substr(a, 1, RSTART - 1) }
  q = lastarrow(a); if (q && ishome(substr(a, q + 5))) a = substr(a, 1, q - 1)
  return a ARW h r t }
function rep(k, l,   s, st) {
  st = ST[k]; s = st ? SL[k] : FL[k]
  if (s ~ /^- ~~[RDQN][0-9]+~~/) return s
  if (BY[k] == "user") s = setby(s, st)
  if (l == "D" && HR[k] + 0 > 0) { parse(s, l); if (HR[k] > hrank(P_HOME)) s = sethome(s, st, HM[k]) }
  return s }
function label(c,   w) { w = WHERE[c]
  if (KIND[c] == "worktree") { if (REL != "" && length(w) > length(REL) + 1 && substr(w, length(w) - length(REL)) == "/" REL) w = substr(w, 1, length(w) - length(REL) - 1); return "worktree " w }
  if (w ~ /^refs\/heads\//) return substr(w, 12)
  if (w ~ /^refs\/remotes\//) return substr(w, 14)
  return w }
function quote(s) { return "\"" wiki_cut(san(u8fix(s)), 80) "\"" }
function created(c,   i, s, fm, k, v, sn) {
  fm = 0; split("", sn)
  for (i = 1; i <= N[c]; i++) { s = T[c, i]
    if (i == 1 && s == "---") { fm = 1; continue }
    if (!fm || s == "---") break
    k = s; sub(/:.*$/, "", k); if (k in sn) continue; sn[k] = 1
    if (k == "created") { v = s; if (index(v, ":")) sub(/^[^:]*:[ \t]*/, "", v); else v = ""; sub(/[ \t]+$/, "", v); return v } }
  return "" }
function scan(c,   i, s, lt) { lt = ""
  for (i = 1; i <= N[c]; i++) { s = T[c, i]; if (s ~ /^## /) { lt = letter(s); continue }; if (isentry(s, lt)) add(c, s, lt) } }
function frame(x,   f) { f = substr(x, 3); nc++; UPD[nc] = f; sub(/\t.*$/, "", UPD[nc]); sub(/^[^\t]*\t/, "", f)
  KIND[nc] = f; sub(/\t.*$/, "", KIND[nc]); WHERE[nc] = f; sub(/^[^\t]*\t/, "", WHERE[nc]); N[nc] = 0 }'

# THE READ VIEW (header). Input: framed copies, "@<TAB><updated><TAB><kind><TAB><where>" then "|<line>"
# per line, the copy shown (the skeleton) first. Output: the skeleton, each duplicated ID read as one
# entry (D-b), on stdout; the notices into WT_NOTES ("<code><TAB><text>", san()); with WT_COPIES,
# the listing of show --copies into that file (and no task-copy notice); into WT_META, "<name><TAB>
# <value>" lines: source (the skeleton's where), diffn (the differences), diffat (each copy that
# has one, in scope order), differs (1 when another copy holds other entries, or is another
# task's), label (every copy's where, in order). ENVIRON: WT_KEY, WT_REL (the record's path from the
# top of the work tree, to name a worktree), WT_LOCAL (non-empty when the skeleton is this
# checkout's copy), WT_TIER (how it was chosen when it is not: 1-4, or 5 for --copy).
_WT_AWK_VIEW='
function note(code, text) { print code "\t" san(u8fix(text)) > NOTES }
function labs(g) { return GL[g] (GN[g] > 2 ? " and " (GN[g] - 2) " more" : "") }
function item(c, t,   j, lb) { lb = label(c)
  if (!((c, t) in CIT)) { CIT[c, t] = 1; CITEM[c, ++NCI[c]] = t }
  if (!(t in GI)) { GI[t] = ++NG; GT[NG] = t; GL[NG] = lb; GN[NG] = 1; GS[NG, lb] = 1; return }
  j = GI[t]; if (!((j, lb) in GS)) { GS[j, lb] = 1; GN[j]++; if (GN[j] <= 2) GL[j] = GL[j] ", " lb } }
function struckthere(id, v) {
  if (v ~ /^superseded by /) return id " superseded there by " substr(v, 15)
  if (v != "") return id " " v " there"
  return id " struck there" }
function onlythere(id, l, k, tx) {
  return id ((l == "Q") ? " open only there" : (l == "N") ? " only there" : " in force only there") ((l == "R" && BY[k] != "user") ? " (unconfirmed)" : "") ": " quote(tx) }
function whyof(k,   p) { p = lasttilde(SL[k]); return p ? substr(SL[k], p + 7) : (VB[k] != "" ? VB[k] : "struck") }
function sig(c,   j, id, q, n, a, i, t, o) { n = 0
  for (j = 1; j <= NID[c]; j++) { id = IDS[c, j]; for (q = 1; q <= NCL[c, id]; q++) a[++n] = rep(c SUBSEP id SUBSEP q, LT[c, id]) }
  for (i = 2; i <= n; i++) { t = a[i]; for (j = i - 1; j >= 1 && a[j] > t; j--) a[j + 1] = a[j]; a[j + 1] = t }
  o = ""; for (i = 1; i <= n; i++) o = o a[i] "\n"; return o }
BEGIN { entinit(); NOTES = ENVIRON["WT_NOTES"]; KEY = ENVIRON["WT_KEY"]; REL = ENVIRON["WT_REL"]; LOCAL = ENVIRON["WT_LOCAL"]; COPIES = ENVIRON["WT_COPIES"]
  META = ENVIRON["WT_META"]; TIER = ENVIRON["WT_TIER"] + 0
  TT[1] = "a live worktree"; TT[2] = "a base"; TT[3] = "a branch in this branch'"'"'s history"; TT[4] = "an unmerged branch outside this branch'"'"'s line"
  printf "" > NOTES; printf "" > META; if (COPIES != "") printf "" > COPIES }
/^@\t/ { frame($0); next }
/^\|/ { T[nc, ++N[nc]] = u8fix(substr($0, 2)); next }
END {
  if (nc == 0) exit
  which = (LOCAL != "") ? "this checkout'"'"'s copy" : "the copy shown"
  if (TIER == 5) note("task-source", "record " KEY ": reading the copy on " label(1) " (chosen with --copy)")
  else if (LOCAL == "") note("task-source", "record " KEY ": this checkout has no copy; reading the copy on " label(1) " (" TT[TIER] ")")
  CR[1] = created(1); SAME[1] = 1; scan(1)
  for (c = 2; c <= nc; c++) { CR[c] = created(c); SAME[c] = (CR[c] == CR[1]); if (SAME[c]) scan(c) }
  # the skeleton, one line per entry (D-b)
  lt = ""
  for (i = 1; i <= N[1]; i++) { s = T[1, i]
    if (s ~ /^## /) { lt = letter(s); print s; continue }
    if (isentry(s, lt)) { id = idof(s); if (id in DONE) continue; DONE[id] = 1
      for (j = 1; j <= NCL[1, id]; j++) print rep(1 SUBSEP id SUBSEP j, lt)
      continue }
    print s }
  # an ID twice in the skeleton
  for (j = 1; j <= NID[1]; j++) { id = IDS[1, j]; if (CNT[1, id] < 2) continue
    if (NCL[1, id] > 1) { dl = dl (dl == "" ? "" : ", ") id; continue }
    k = 1 SUBSEP id SUBSEP 1
    pl = pl (pl == "" ? "" : ", ") id
    pc = pc (pc == "" ? "" : "; ") id ": " (ST[k] ? "struck" : "in force") (BY[k] != "" ? ", by " BY[k] : "") (HM[k] != "" ? ", home " HM[k] : "") }
  if (pl != "") note("task-dup", "record " KEY ": " pl " appear more than once in " which " (a merge kept both sides); each reads as one entry (" pc "). Run: task merge --repair " KEY)
  if (dl != "") note("task-dup", "record " KEY ": " dl ": different entries share one ID in " which "; each is shown. Run: task merge --repair " KEY)
  # copies of another task
  no = 0
  for (c = 2; c <= nc; c++) if (!SAME[c]) { no++; if (no <= 2) ol = ol (ol == "" ? "" : ", ") label(c) }
  if (no > 0) note("task-other", "record " KEY ": another task has this key (its created differs) on " ol (no > 2 ? " and " (no - 2) " more" : "") "; it is not compared (task merge keeps both)")
  # where the other copies of this task disagree with the skeleton: information, never applied.
  # Both ways [R1-19 review 4]: what a copy holds that the skeleton does not, and what the skeleton
  # holds that a copy does not; when the skeleton is the copy of this checkout, an older copy (one that
  # holds in force what is struck here, is behind on <by> or a home, or lacks an entry recorded here
  # since [R1-19 review 5]) is not reported.
  nl = (LOCAL == "")
  for (c = 2; c <= nc; c++) { if (!SAME[c]) continue
    for (j = 1; j <= NID[c]; j++) { id = IDS[c, j]; l = LT[c, id]
      for (q = 1; q <= NCL[c, id]; q++) { k = c SUBSEP id SUBSEP q; ti = CI[c, id, q]; tx = CT[c, id, q]
        if (!((1, id) in NCL)) { if (ST[k]) item(c, struckthere(id, VB[k])); else item(c, onlythere(id, l, k, tx)); continue }
        f = 0; for (r = 1; r <= NCL[1, id]; r++) if (ti == "" || CI[1, id, r] == "" || CI[1, id, r] == ti) { f = r; break }
        if (!f) { item(c, id " means something else there: " quote(tx)); continue }
        h = 1 SUBSEP id SUBSEP f
        if (ST[h] && ST[k]) continue
        if (ST[h]) { if (nl) item(c, id " still in force there"); continue }
        if (ST[k]) { item(c, struckthere(id, VB[k])); if (!(id in SE)) { SE[id] = 1; print "struckelse\t" id "\t" san(u8fix(label(c))) "\t" san(u8fix(whyof(k))) > META }; continue }
        if (BY[k] == "user" && BY[h] == "agent") item(c, id " confirmed there")
        if (nl && BY[h] == "user" && BY[k] == "agent") item(c, id " unconfirmed there")
        if (l == "D" && HR[k] + 0 > HR[h] + 0) item(c, id " homed there as " HM[k])
        if (nl && l == "D" && HR[h] + 0 > HR[k] + 0) item(c, id (HM[k] != "" ? " homed there as " HM[k] : " has no home there")) } }
    if (nl) for (j = 1; j <= NID[1]; j++) { id = IDS[1, j]; if ((c, id) in NCL) continue
      for (q = 1; q <= NCL[1, id]; q++) { h = 1 SUBSEP id SUBSEP q
        item(c, id " only in the copy shown" (ST[h] ? ", struck" : "")) } } }
  # what the reader is told on stdout (TASK_SOURCE, TASK_COPIES) and what attach and new --from check
  print "source\t" san(u8fix(label(1))) > META; print "diffn\t" NG + 0 > META
  differs = 0; s1 = sig(1)
  for (c = 2; c <= nc; c++) { if (NCI[c] > 0) print "diffat\t" san(u8fix(label(c))) > META
    if (!SAME[c] || sig(c) != s1) differs = 1 }
  print "differs\t" differs > META
  for (c = 1; c <= nc; c++) print "label\t" san(u8fix(label(c))) > META
  if (COPIES == "") {
    for (g = 1; g <= NG && g <= 10; g++) note("task-copy", "record " KEY ": on " labs(g) ": " GT[g])
    if (NG > 10) note("task-copy", "record " KEY ": +" (NG - 10) " more \342\200\224 task show --task " KEY " --copies")
    exit }
  print "copies of " KEY " (the one shown binds; the others are information, never applied):" > COPIES
  for (c = 1; c <= nc; c++) {
    if (!SAME[c]) { print san(u8fix(label(c) " " DOT " another task (created " (CR[c] == "" ? "-" : CR[c]) ")")) > COPIES; continue }
    split("", F1); split("", S1)
    for (j = 1; j <= NID[c]; j++) { id = IDS[c, j]; l = LT[c, id]
      for (q = 1; q <= NCL[c, id]; q++) { if (ST[c, id, q]) S1[l]++; else F1[l]++ } }
    print san(u8fix(label(c) " " DOT " updated " UPD[c] " " DOT " rules " F1["R"] + 0 " in force, " S1["R"] + 0 " lifted " DOT " decisions " F1["D"] + 0 " in force, " S1["D"] + 0 " superseded " DOT " questions " F1["Q"] + 0 " open, " S1["Q"] + 0 " resolved " DOT " notes " F1["N"] + 0 " open, " S1["N"] + 0 " pruned" (c == 1 ? " " DOT " " (LOCAL != "" ? "this checkout'"'"'s copy" : (TIER == 5 ? "chosen with --copy" : TT[TIER])) ", shown" : ""))) > COPIES
    for (i = 1; i <= NCI[c]; i++) print "  " san(CITEM[c, i]) > COPIES } }'

# The adoption lookup for a write [R1-19 review 2][R1-19 review 3]. Input: the framed copies of R-2's
# scope (this checkout's copy left out), "@<TAB><kind><TAB><where>" frames, read as they are (a
# line taken from another copy is checked, never repaired). ENVIRON: WT_CREATED (this copy's:
# another task's copies are left out), WT_REL, and WT_ID (by ID) or WT_L and WT_X (by normalized
# text, a backlink aside). Output, a line each (where, owner and why through san()):
#   X<TAB><where: "text">; ...                       the copies give the ID different texts
#   A<TAB><where><TAB><id><TAB><line>                in force: the first copy in scope order
#                                                    that holds it so; its cluster's one line
#   S<TAB><where><TAB><id><TAB><line><TAB><owner_key of that copy><TAB><why>
#                                                    struck: the first copy that holds it so
# By text, A names the ID first found in force with that text, S the first found struck.
_WT_AWK_ADOPT='
function norm(t) { gsub(/ +/, " ", t); sub(/^ /, "", t); sub(/ $/, "", t); return t }
function nobl(t) { sub(/ \(from [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[a-z0-9-]+ [RDQN][0-9]+\)$/, "", t); return t }
function fmval(c, key,   i, s, fm, k, v, sn) {
  fm = 0; split("", sn)
  for (i = 1; i <= N[c]; i++) { s = T[c, i]
    if (i == 1 && s == "---") { fm = 1; continue }
    if (!fm || s == "---") break
    k = s; sub(/:.*$/, "", k); if (k in sn) continue; sn[k] = 1
    if (k == key) { v = s; if (index(v, ":")) sub(/^[^:]*:[ \t]*/, "", v); else v = ""; sub(/[ \t]+$/, "", v); return v } }
  return "" }
function why(s,   p) { if (s ~ /^- ~~[RDQN][0-9]+~~/) { p = s; sub(/^- ~~[RDQN][0-9]+~~ *(\342\206\222 *)?/, "", p); return "compacted into " p }
  p = lasttilde(s); return p ? substr(s, p + 7) : "" }
function where(c) { return san(u8fix(label(c))) }
function conflict(id,   c, q, ni, i, f, x) { ni = 0; x = ""
  for (c = 1; c <= nc; c++) { if (!SAME[c] || !((c, id) in NCL)) continue
    for (q = 1; q <= NCL[c, id]; q++) { if (CI[c, id, q] == "") continue
      f = 0; for (i = 1; i <= ni; i++) if (ID_[i] == CI[c, id, q]) f = 1
      if (!f) { ID_[++ni] = CI[c, id, q]; x = x (x == "" ? "" : "; ") where(c) ": " quote(CT[c, id, q]) } } }
  split("", ID_)
  if (ni > 1) { print "X\t" id "\t" x; return 1 }
  return 0 }
function notab(s) { gsub(/\t/, "\001", s); return s }
function aline(c, id, k) { print "A\t" where(c) "\t" id "\t" notab(rep(k, LT[c, id])) }
function sline(c, id, k,   r) { r = rep(k, LT[c, id]); print "S\t" where(c) "\t" id "\t" notab(r) "\t" san(u8fix(fmval(c, "owner_key"))) "\t" san(u8fix(why(r))) }
BEGIN { entinit(); REL = ENVIRON["WT_REL"]; MYCR = ENVIRON["WT_CREATED"] }
/^@\t/ { nc++; x = substr($0, 3); KIND[nc] = x; sub(/\t.*$/, "", KIND[nc]); WHERE[nc] = x; sub(/^[^\t]*\t/, "", WHERE[nc]); N[nc] = 0; next }
/^\|/ { T[nc, ++N[nc]] = substr($0, 2); next }
END {
  for (c = 1; c <= nc; c++) { SAME[c] = (created(c) == MYCR); if (SAME[c]) scan(c) }
  if (ENVIRON["WT_ID"] != "") { id = ENVIRON["WT_ID"]; if (conflict(id)) exit
    for (c = 1; c <= nc && !a; c++) if (SAME[c] && ((c, id) in NCL)) for (q = 1; q <= NCL[c, id]; q++) if (!ST[c, id, q]) { aline(c, id, c SUBSEP id SUBSEP q); a = 1; break }
    for (c = 1; c <= nc && !s; c++) if (SAME[c] && ((c, id) in NCL)) for (q = 1; q <= NCL[c, id]; q++) if (ST[c, id, q]) { sline(c, id, c SUBSEP id SUBSEP q); s = 1; break }
    exit }
  L = ENVIRON["WT_L"]; X = ENVIRON["WT_X"]
  for (c = 1; c <= nc && !a; c++) { if (!SAME[c]) continue
    for (j = 1; j <= NID[c] && !a; j++) { id = IDS[c, j]; if (LT[c, id] != L) continue
      for (q = 1; q <= NCL[c, id]; q++) if (CI[c, id, q] != "" && !ST[c, id, q] && norm(nobl(CT[c, id, q])) == X) {
        if (conflict(id)) exit
        aline(c, id, c SUBSEP id SUBSEP q); a = 1; break } } }
  for (c = 1; c <= nc && !s; c++) { if (!SAME[c]) continue
    for (j = 1; j <= NID[c] && !s; j++) { id = IDS[c, j]; if (LT[c, id] != L) continue
      for (q = 1; q <= NCL[c, id]; q++) if (CI[c, id, q] != "" && ST[c, id, q] && norm(nobl(CT[c, id, q])) == X) { sline(c, id, c SUBSEP id SUBSEP q); s = 1; break } } } }'

# --- Small helpers ---------------------------------------------------------------------------

_wt_clock() {  # sets WT_NOW (UTC stamp), WT_TODAY and WT_NOW1 (now plus one day) once per run
  [ -n "$WT_NOW" ] && return 0
  local e
  _wiki_epoch e || internal_error "date failed"
  _wiki_iso WT_NOW "$e"; _wiki_iso WT_NOW1 $((e + 86400)); WT_TODAY="${WT_NOW%%T*}"
}
_wt_days_ago() {  # <n>: the UTC date n days ago
  local e t
  _wiki_epoch e && _wiki_iso t $((e - $1 * 86400)) && printf '%s\n' "${t%%T*}"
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
# fmtask(<line>): awk: the task key a frontmatter line "task: <key>" gives (quotes aside), "" when the
# line is none or the key is no key (_wt_key_ok's rule). A session summary with one is of the record era:
# its rules were copied from that record [R1-25]
_WT_AWK_FMTASK='
function fmtask(s) { if (s !~ /^task:/) return ""
  sub(/^task:[ \t]*/, "", s); sub(/[ \t\r]+$/, "", s); if (s ~ /^".*"$/ || s ~ /^\047.*\047$/) s = substr(s, 2, length(s) - 2)
  return (length(s) <= 60 && s ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[a-z0-9][a-z0-9-]*$/) ? s : "" }
'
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

# _wt_secret <what> <value>: exit 3 when the value AS GIVEN has a secret's shape (header); the
# value is never printed [R1-19 review][R1-19 review 2]
_wt_secret() {
  local kind
  kind="$(WIKI_T="$2" LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN"'BEGIN { printf "%s", secretkind(ENVIRON["WIKI_T"]) }')"
  [ -z "$kind" ] || refuse "task: the $1 looks like a secret ($kind): reference the secret by name and location, never its value. Nothing was written."
}

# _wt_text <var> <what> <value> <max> [entry]: the value, its secret shape checked as given, then
# normalized (outer spaces trimmed, runs of spaces as one) into <var>. Exit 2 for an empty text, a
# control character, invalid UTF-8, a line or paragraph separator or a bidi control, "~~", (entry)
# a text that starts like an entry, or more than <max> bytes; never printing the value.
_wt_text() {
  local _tv="$1" what="$2" max="$4" entry="${5:-}" out rc
  _wt_secret "$what" "$3"
  out="$(WIKI_T="$3" LC_ALL=C awk -v BINMODE=3 -v max="$max" -v entry="$entry" "$_WT_AWK_U8$_WT_AWK_SAN"'BEGIN {
      t = ENVIRON["WIKI_T"]
      if (t ~ /[\001-\037\177]/) { print "control"; exit 4 }
      u8init(); if (t !~ U8RE) { print "utf8"; exit 4 }
      sansetup(); if (t ~ INVRE || t ~ VSRUN) { print "invisible"; exit 4 }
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
         invisible) usage_error "task: the $what holds an invisible character (a line or paragraph separator, a C1, bidi or format control); give plain text" ;;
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
# _wt_no_links_here <key>: no link on the record's path, from the install root over the wiki
# directory (itself included) and _tasks/ to the record [R1-19 review 2]; in another worktree
# (WT_FILE_TOP: attach's target), from its top and from its install root. A wiki outside the work
# tree (an absolute WIKI_PATH): the wiki directory itself, then below it.
_wt_no_links_here() {
  local top="$WT_FILE_TOP" base
  if [ -n "$top" ]; then
    _wt_no_links "$top" "$(_wt_rel "$1")"
    if ! _wiki_abs "$WIKI_REL"; then
      base="$top"; [ -n "$WIKI_PREFIX" ] && base="$top/${WIKI_PREFIX%/}"
      _wt_no_links "$base" "$WIKI_REL/_tasks/$1.md"
    fi
    return 0
  fi
  if _wiki_abs "$WIKI_REL"; then
    [ -L "$WIKI_DIR" ] && refuse "task: $(wiki_safe "$WIKI_DIR") is a symbolic link; a task write never follows a link. Nothing was written."
    _wt_no_links "$WIKI_DIR" "_tasks/$1.md"
  else
    _wt_no_links "$WIKI_ROOT" "$WIKI_REL/_tasks/$1.md"
  fi
  [ -n "$WIKI_TOP_REL" ] && _wt_no_links "$WIKI_TOP" "$WIKI_TOP_REL/_tasks/$1.md"
  return 0
}

# --- Reading records -------------------------------------------------------------------------

# _wt_scan_here: sets WT_ROWS, the fields of every record file in this checkout's _tasks/, the
# label being "<tracked|untracked>:<file>" (from one git ls-files), and the key the file's name.
# WT_SCAN_FEW=true (R1-21's digest): only the records a rule of _wt_resolve_pick can pick, the files
# that hold the current branch's block heading or the reader's key (one grep), are parsed.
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
    if [ "$WT_SCAN_FEW" = true ] && [ -s "$RT/here.files" ]; then
      set --
      [ -n "${WT_CUR:-}" ] && set -- "$@" -e "### $WT_CUR"
      [ -n "$WT_ME" ] && set -- "$@" -e "$WT_ME"
      : > "$RT/here.hold"
      if [ $# -gt 0 ]; then
        LC_ALL=C cut -f2- "$RT/here.files" | LC_ALL=C tr '\n' '\000' | xargs -0 grep -l -F "$@" -- > "$RT/here.hold" 2> "$RT/here.err"
        [ ! -s "$RT/here.err" ] || internal_error "reading the task records failed"
      fi
      LC_ALL=C awk -v BINMODE=3 -F '\t' 'FILENAME == ARGV[1] { h[$0] = 1; next } ($2 in h)' "$RT/here.hold" "$RT/here.files" > "$RT/here.few" && mv -f -- "$RT/here.few" "$RT/here.files" ||
        internal_error "reading the task records failed"
    fi
    WIKI_P="$WIKI_TOP_REL/_tasks/" LC_ALL=C awk -v BINMODE=3 -F '\t' 'FILENAME == ARGV[1] { t[$0] = 1; next }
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

# _wt_cp_framed <key> <framed file> [<this copy's text>]: on stdout, framed as wiki_copies_framed
# frames them, the copies on the refs the Continue Point headings name (refs/heads/<b> and
# refs/remotes/<remote>/<b> for each heading of a copy in <framed file> or of this copy) that the
# file does not frame yet. Sets WT_CP_REFS: every such ref that exists, framed before or not. A
# git failure, or a blob this clone cannot read, exits 1.
_wt_cp_framed() {
  local key="$1" have="$2" mine="${3:-}" pats="" b r refs want
  WT_CP_REFS=""
  [ -n "$WIKI_TOP_REL" ] || return 0
  wiki_bases_load || internal_error "cannot read the bases (git's message is above)"
  { LC_ALL=C awk -v BINMODE=3 '/^@\t/ { cp = 0; next } { s = substr($0, 2) } s ~ /^## / { cp = (s == "## Continue Point"); next } cp && s ~ /^### / { print substr(s, 5) }' < "$have"
    if [ -n "$mine" ]; then LC_ALL=C awk -v BINMODE=3 '{ sub(/\r$/, "") } /^## / { cp = ($0 == "## Continue Point"); next } cp && /^### / { print substr($0, 5) }' < "$mine"; fi
  } | LC_ALL=C sort -u > "$RT/cp.names" || internal_error "reading the Continue Point headings failed"
  while IFS= read -r b; do
    case "$b" in ''|*[!A-Za-z0-9._/@+-]*|-*|*..*) continue ;; esac
    pats="$pats refs/heads/$b"
    while IFS= read -r r; do [ -n "$r" ] && pats="$pats refs/remotes/$r/$b"; done <<EOF
$WIKI_REMOTES
EOF
  done < "$RT/cp.names"
  [ -n "$pats" ] || return 0
  # shellcheck disable=SC2086
  refs="$(wiki_git for-each-ref --format='%(refname)' $pats)" || internal_error "git for-each-ref failed (the branches the record names)"
  WT_CP_REFS="$(WIKI_P="$pats" LC_ALL=C awk -v BINMODE=3 'BEGIN { n = split(ENVIRON["WIKI_P"], p, " "); for (i = 1; i <= n; i++) w[p[i]] = 1 }
    ($0 in w) && !s[$0]++ { print }' <<EOF
$refs
EOF
)"
  [ -n "$WT_CP_REFS" ] || return 0
  want="$(WIKI_R="$WT_CP_REFS" LC_ALL=C awk -v BINMODE=3 'BEGIN { n = split(ENVIRON["WIKI_R"], r, "\n"); for (i = 1; i <= n; i++) w[r[i]] = 1 }
    /^@\tref\t/ { delete w[substr($0, 7)] }
    END { for (i = 1; i <= n; i++) if (r[i] in w) print r[i] }' < "$have")"
  [ -n "$want" ] || return 0
  printf '%s\n' "$want" | WIKI_CP="$WIKI_TOP_REL/_tasks/$key.md" LC_ALL=C awk -v BINMODE=3 '{ print $0 ":" ENVIRON["WIKI_CP"] }' > "$RT/cp.in" &&
    wiki_git cat-file --batch-check='%(objectname) %(objecttype)' < "$RT/cp.in" > "$RT/cp.chk" ||
    internal_error "git cat-file failed (the branches the record names)"
  printf '%s\n' "$want" | LC_ALL=C awk -v BINMODE=3 'FILENAME == ARGV[1] { c[++n] = $0; next } { k++; split(c[k], a, " "); if (a[2] == "blob") print $0 "\t" a[1] }' "$RT/cp.chk" - > "$RT/cp.map" ||
    internal_error "reading the branches the record names failed"
  [ -s "$RT/cp.map" ] || return 0
  LC_ALL=C awk -v BINMODE=3 -F '\t' '!s[$2]++ { print $2 }' < "$RT/cp.map" > "$RT/cp.oids" &&
    wiki_git cat-file --batch='%(objectname) %(objecttype) %(objectsize)' < "$RT/cp.oids" > "$RT/cp.cf" &&
    LC_ALL=C tr '\000' '\001' < "$RT/cp.cf" > "$RT/cp.raw" || internal_error "git cat-file failed (the branches the record names)"
  LC_ALL=C awk -v BINMODE=3 'FILENAME == ARGV[1] { t = index($0, "\t"); ref[++nr] = substr($0, 1, t - 1); oid[nr] = substr($0, t + 1); next }
    need < 1 { if ($0 ~ /^[0-9a-f]+ [a-z]+ [0-9]+$/) { split($0, h, " "); id = h[1]; need = h[3] + 1; n[id] = 0 } else if ($0 ~ / missing$/) bad = 1; next }
    { s = $0; need -= length(s) + 1
      if (need > 0 || s != "") { if (n[id] == 0 && sub(/^\357\273\277/, "", s) && s ~ /^\r?$/) { if (need <= 0) need = 0; next }
                                 sub(/\r$/, "", s); L[id, ++n[id]] = s }
      if (need <= 0) need = 0 }
    END { if (bad) exit 1
          for (i = 1; i <= nr; i++) { print "@\tref\t" ref[i]; for (j = 1; j <= n[oid[i]]; j++) print "|" L[oid[i], j] } }' "$RT/cp.map" "$RT/cp.raw" ||
    internal_error "cannot read a copy of $key on a branch the record names (a blob was never fetched into this partial clone?)"
}

# _wt_view <key> [<this checkout's file>]: THE READ VIEW (header). The copies of R-2's scope: R1-17's
# framed reader (the worktrees, the bases and the window's refs; a failure exits 1, never "no copy"),
# this checkout's file, and the refs the Continue Point headings name; when none holds a copy, every
# unmerged ref (--all) [N9]. The skeleton is this checkout's copy when a file is given, else the
# newest by derived updated (ties in the readers' order). Writes the skeleton, read per D-b, to
# $RT/view.md, and with WT_VIEW_COPIES=1 the show --copies listing to $RT/view.copies. Sets
# WT_VIEW_N (copies read), WT_VIEW_KIND, WT_VIEW_WHERE and WT_VIEW_UPD (the skeleton's), WT_VIEW_FILE
# (its text as read) and WT_VIEW_LOCAL (true when it is this checkout's). Prints the notices.
_wt_view() {
  local key="$1" local_f="${2:-}" dir want n pick rel mine="" l i
  wiki_rt; _wt_clock
  dir="$RT"; _wiki_abs "$dir" || dir="./$dir"
  WT_VIEW_N=0 WT_VIEW_KIND="" WT_VIEW_WHERE="" WT_VIEW_UPD="" WT_VIEW_FILE="" WT_VIEW_LOCAL=false
  wiki_copies_framed "_tasks/$key.md" > "$RT/v.framed" ||
    internal_error "cannot read the copies of $key (git's message is above)"
  want=""
  if [ -n "$local_f" ]; then
    want="$(_wt_abs "$key")"
    if ! LC_ALL=C grep -qxF "@$WIKI_TAB""worktree$WIKI_TAB$want" "$RT/v.framed"; then
      { printf '@\tworktree\t%s\n' "$want"; strip_cr "$local_f" | LC_ALL=C sed 's/^/|/'; cat "$RT/v.framed"; } > "$RT/v.f2" &&
        mv -f -- "$RT/v.f2" "$RT/v.framed" || internal_error "reading $(wiki_safe "$local_f") failed"
    fi
  fi
  _wt_cp_framed "$key" "$RT/v.framed" "$local_f" > "$RT/v.cp"
  cat "$RT/v.cp" >> "$RT/v.framed" || internal_error "reading the copies of $key failed"
  if [ ! -s "$RT/v.framed" ]; then
    wiki_copies_framed --all "_tasks/$key.md" > "$RT/v.framed" ||
      internal_error "cannot read every copy of $key (git's message is above)"
    _wt_cp_framed "$key" "$RT/v.framed" "" > "$RT/v.cp"
    cat "$RT/v.cp" >> "$RT/v.framed" || internal_error "reading the copies of $key failed"
  fi
  # one text file per copy, for the fields
  [ ! -e "$RT/v.c.1" ] || rm -f "$RT"/v.c.*
  LC_ALL=C awk -v BINMODE=3 -v dir="$dir" '
    /^@\t/ { if (f != "") close(f); n++; f = dir "/v.c." n; printf "" > f
             k = substr($0, 3); w = k; sub(/\t.*$/, "", k); sub(/^[^\t]*\t/, "", w)
             print n "\t" k "\t" w > (dir "/v.src"); print n "\t" f > (dir "/v.list"); next }
    /^\|/ { print substr($0, 2) > f; next }
    { bad = 1; exit }
    END { if (n == 0) { printf "" > (dir "/v.src"); printf "" > (dir "/v.list") }; exit bad }' < "$RT/v.framed" ||
    internal_error "reading the copies of $key failed"
  WT_VIEW_N="$(LC_ALL=C awk -v BINMODE=3 'END { print NR }' < "$RT/v.src")"
  [ "$WT_VIEW_N" -gt 0 ] || return 0
  _wt_fields "$RT/v.list" > "$RT/v.fields" || internal_error "reading the copies of $key failed"
  rel=""; [ -n "$WIKI_TOP_REL" ] && rel="$WIKI_TOP_REL/_tasks/$key.md"
  # this checkout's copy, the future stamps, and each copy's where as --copies prints it
  WIKI_W="$want" WT_REL="$rel" LC_ALL=C awk -v BINMODE=3 -F '\t' -v k="$key" "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WT_AWK_ENT"'
    BEGIN { REL = ENVIRON["WT_REL"] }
    FILENAME == ARGV[1] { KIND[$1] = $2; WHERE[$1] = $3; next }
    { n = $1; if ($10 != "-") print "N\ttask-future\t" san(u8fix("record " k ": the copy in " KIND[n] " " WHERE[n] " holds a stamp in the future (" $10 "); it is ignored when choosing a copy"))
      if (ENVIRON["WIKI_W"] != "" && KIND[n] == "worktree" && WHERE[n] == ENVIRON["WIKI_W"] && !mine) mine = n
      print "C\t" n "\t" KIND[n] "\t" substr($11, 1, 10) "\t" san(u8fix(label(n))) }
    END { print "M\t" mine }' "$RT/v.src" "$RT/v.fields" > "$RT/v.pick" || internal_error "choosing the copy of $key failed"
  while IFS="$WIKI_TAB" read -r n pick; do
    case "$n" in
      N) wiki_notice "${pick%%"$WIKI_TAB"*}" "$(wiki_safe "${pick#*"$WIKI_TAB"}")" ;;
      M) mine="$pick" ;;
    esac
  done < "$RT/v.pick"
  WT_VIEW_TIER=0
  if [ -n "$WT_VIEW_PICK" ]; then
    n="$(WIKI_P="$WT_VIEW_PICK" LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 == "C" && $5 == ENVIRON["WIKI_P"] { print $2 }' "$RT/v.pick")"
    [ -n "$n" ] || refuse "task: --copy $(_wt_san_str "$WT_VIEW_PICK"): no copy of $key is there (task show --task $key --copies lists them, as --copy takes them)"
    case "$n" in *"$WIKI_NL"*)
      refuse "task: --copy $(_wt_san_str "$WT_VIEW_PICK"): $(printf '%s\n' "$n" | LC_ALL=C grep -c .) copies of $key print as that name (a ? stands for a character that cannot be printed); --copy cannot choose between them: rename or remove one" ;;
    esac
    WT_VIEW_TIER=5
    if [ "$n" = "$mine" ]; then WT_VIEW_TIER=0; else mine=""; fi
  elif [ -n "$mine" ]; then
    n="$mine"
  else
    _wt_tier_pick
    n="${WT_PICKED%%"$WIKI_TAB"*}"; WT_VIEW_TIER="${WT_PICKED#*"$WIKI_TAB"}"
  fi
  WT_VIEW_KIND="" WT_VIEW_WHERE="" WT_VIEW_UPD=""
  while IFS= read -r l; do
    case "$l" in "$n$WIKI_TAB"*) l="${l#*"$WIKI_TAB"}"; WT_VIEW_KIND="${l%%"$WIKI_TAB"*}" WT_VIEW_WHERE="${l#*"$WIKI_TAB"}"; break ;; esac
  done < "$RT/v.src"
  [ -n "$mine" ] && WT_VIEW_LOCAL=true
  WT_VIEW_FILE="$RT/v.c.$n"
  while IFS= read -r l; do                       # the sixth field
    case "$l" in "$n$WIKI_TAB"*) for i in 1 2 3 4 5; do l="${l#*"$WIKI_TAB"}"; done; WT_VIEW_UPD="${l%%"$WIKI_TAB"*}"; break ;; esac
  done < "$RT/v.fields"
  # the frames again, each with its updated, the skeleton first
  LC_ALL=C awk -v BINMODE=3 -v p="$n" 'FILENAME == ARGV[1] { split($0, f, "\t"); u[f[1]] = f[6]; next }
    /^@\t/ { c++; $0 = "@\t" u[c] "\t" substr($0, 3) } { if (c == p) a = a $0 "\n"; else b = b $0 "\n" } END { printf "%s%s", a, b }' \
    "$RT/v.fields" "$RT/v.framed" > "$RT/v.uin" || internal_error "ordering the copies of $key failed"
  WT_KEY="$key" WT_NOTES="$RT/v.notes" WT_REL="$rel" WT_LOCAL="$mine" WT_COPIES="${WT_VIEW_COPIES:+$RT/view.copies}" \
    WT_META="$RT/v.meta" WT_TIER="$WT_VIEW_TIER" \
    LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WT_AWK_ENT$_WT_AWK_VIEW" < "$RT/v.uin" > "$RT/view.md" ||
    internal_error "reading the copies of $key failed"
  while IFS="$WIKI_TAB" read -r n pick; do
    [ -n "$n" ] && wiki_notice "$n" "$(wiki_safe "$pick")"
  done < "$RT/v.notes"
  WT_VIEW_LABEL="" WT_VIEW_DIFFN="" WT_VIEW_DIFFERS=""
  while IFS= read -r l; do
    case "$l" in
      "source$WIKI_TAB"*) WT_VIEW_LABEL="${l#*"$WIKI_TAB"}" ;;
      "diffn$WIKI_TAB"*) WT_VIEW_DIFFN="${l#*"$WIKI_TAB"}" ;;
      "differs$WIKI_TAB"*) WT_VIEW_DIFFERS="${l#*"$WIKI_TAB"}" ;;
    esac
  done < "$RT/v.meta"
  return 0
}
_wt_san_str() {  # <text>: san()'s output for it, for a message that echoes a value given
  WIKI_T="$1" LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN"'BEGIN { printf "%s", san(u8fix(ENVIRON["WIKI_T"])) }'
}
# _wt_view_labels: every copy's where (as --copies names it), comma-separated
_wt_view_labels() {
  LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 == "label" { o = o (o == "" ? "" : ", ") substr($0, 7) } END { print o }' "$RT/v.meta"
}
# _wt_view_place: the copy read, for the messages of attach and new --from: a worktree's file path,
# else the ref's name as --copies names it
_wt_view_place() {
  if [ "$WT_VIEW_KIND" = worktree ]; then printf 'worktree %s' "$(wiki_safe "$WT_VIEW_WHERE")"; else printf '%s' "$WT_VIEW_LABEL"; fi
}

# _wt_tier_pick: for a checkout without a copy, the copy to read [R1-19 review 3]: the first tier
# that has one (1: a worktree's; 2: a base's; 3: a ref whose tip WT_VIEW_TARGET's history holds,
# one for-each-ref --merged; 4: any other, a local branch's copy of the reader's own task (owner_key: the
# developer key) before a pushed ref's [R1-21 review 2: C1]; a teammate's moves on where they push it),
# within it the newest by the DATE of the derived updated
# (entries carry a date only, so a Continue Point's full stamp never beats a later entry of that
# day), then by the file's mtime (a worktree's) or the tip's committer time (a ref's), either one
# ahead of the clock counting as now [R1-19 review 5: R1-19b], then the readers' order. Sets
# WT_PICKED "<n><TAB><tier>". From $RT/v.pick, v.src, v.fields.
_wt_tier_pick() {
  local refs="" r t target="${WT_VIEW_TARGET:-HEAD}" merged="" times="" paths=() f
  while IFS="$WIKI_TAB" read -r t r f; do
    [ "$t" = ref ] && refs="$refs$WIKI_NL$f"
    [ "$t" = worktree ] && paths[${#paths[@]}]="$f"
  done < <(LC_ALL=C awk -v BINMODE=3 -F '\t' '{ print $2 "\t" $1 "\t" substr($0, length($1) + length($2) + 3) }' "$RT/v.src")
  refs="${refs#"$WIKI_NL"}"
  : > "$RT/v.mtime"
  if [ ${#paths[@]} -ge 2 ]; then
    if [ -z "$WT_STAT" ]; then if stat -c '%Y' -- / > /dev/null 2>&1; then WT_STAT=gnu; else WT_STAT=bsd; fi; fi
    if [ "$WT_STAT" = gnu ]; then stat -c '%Y %n' -- "${paths[@]}" > "$RT/v.mtime" 2> /dev/null
    else stat -f '%m %N' -- "${paths[@]}" > "$RT/v.mtime" 2> /dev/null; fi
  fi
  if [ -n "$refs" ]; then
    wiki_bases_load || internal_error "cannot read the bases (git's message is above)"
    # shellcheck disable=SC2086
    times="$(wiki_git for-each-ref --format='%(refname)%09%(committerdate:unix)' $refs)" ||
      internal_error "git for-each-ref failed (the refs that hold a copy)"
    if wiki_git rev-parse -q --verify "$target^{commit}" > /dev/null; then
      # shellcheck disable=SC2086
      merged="$(wiki_git for-each-ref --merged="$target" --format='%(refname)' $refs)" ||
        internal_error "git for-each-ref --merged failed (the refs that hold a copy)"
    fi
  fi
  case "$WIKI_NL$refs" in *"${WIKI_NL}refs/heads/"*) _wt_me ;; esac
  WT_PICKED="$(WIKI_ME="$WT_ME" WIKI_B="$BASE_REFS" WIKI_M="$merged" WIKI_T="$times" WIKI_NOWE="$(date -u +%s)" LC_ALL=C awk -v BINMODE=3 -F '\t' '
    BEGIN { n = split(ENVIRON["WIKI_B"], a, " "); for (i = 1; i <= n; i++) base[a[i]] = 1
            n = split(ENVIRON["WIKI_M"], a, "\n"); for (i = 1; i <= n; i++) mg[a[i]] = 1
            nowe = ENVIRON["WIKI_NOWE"] + 0; me = ENVIRON["WIKI_ME"]
            n = split(ENVIRON["WIKI_T"], a, "\n"); for (i = 1; i <= n; i++) { split(a[i], b, "\t"); tm[b[1]] = b[2] + 0; if (nowe > 0 && tm[b[1]] > nowe) tm[b[1]] = nowe } }
    FILENAME == ARGV[1] { p = index($0, " "); mt[substr($0, p + 1)] = substr($0, 1, p - 1) + 0; if (nowe > 0 && mt[substr($0, p + 1)] > nowe) mt[substr($0, p + 1)] = nowe; next }
    FILENAME == ARGV[2] { kind[$1] = $2; w = $0; sub(/^[^\t]*\t[^\t]*\t/, "", w); wh[$1] = w; next }
    FILENAME == ARGV[3] { own[$1] = $4; next }
    $1 == "C" { n = $2; d = $4
      if (kind[n] == "worktree") { t = 1; x = mt[wh[n]] + 0 }
      else { t = (wh[n] in base) ? 2 : (wh[n] in mg) ? 3 : 4; x = tm[wh[n]] + 0 }
      l = (t == 4 && me != "" && own[n] == me && substr(wh[n], 1, 11) == "refs/heads/")
      # a tie between refs after the cap: the smaller full refname, never git'"'"'s order [R1-19b D12]
      if (best == "" || t < bt || (t == bt && l > bl) || (t == bt && l == bl && (d > bd || (d == bd && (x > bx || (x == bx && t >= 2 && (wh[n] "") < (bw ""))))))) { best = n; bt = t; bl = l; bd = d; bx = x; bw = wh[n] } }
    END { print best "\t" bt }' "$RT/v.mtime" "$RT/v.src" "$RT/v.fields" "$RT/v.pick")" || internal_error "choosing the copy failed"
}

# _wt_write_scope <key> <this copy's text>: for a write, under the key's lock, once per run: one
# read of every copy into $RT/s.framed (--all: the worktrees, the bases, every unmerged ref; and the
# copies on the refs the Continue Point headings name), which the next ID reads whole (R-6) and
# adoption narrows to R-2's scope (_wt_scope_copies) [R1-19 review 2].
_wt_write_scope() {
  [ "$WT_SCOPE_KEY" = "$1" ] && return 0
  wiki_copies_framed --all "_tasks/$1.md" > "$RT/s.framed" ||
    internal_error "cannot read every copy of $1 (git's message is above)"
  _wt_cp_framed "$1" "$RT/s.framed" "$2" > "$RT/s.cp"
  cat "$RT/s.cp" >> "$RT/s.framed" || internal_error "reading the copies of $1 failed"
  WT_SCOPE_KEY="$1"
}
# _wt_scope_copies <out> [window]: the copies of $RT/s.framed but this checkout's file, each distinct
# text once (the first copy that holds it: adoption names the first copy in scope order, and a
# copy identical to an earlier one adds nothing) [N10]; with "window", only R-2's scope: the other
# worktrees, the window's refs and the Continue Point refs
_wt_scope_copies() {
  local win=""
  if [ -n "${2:-}" ]; then
    wiki_candidate_refs_load || internal_error "cannot list the candidate refs (git's message is above)"
    win="$WIKI_CANDIDATES$WIKI_NL$WT_CP_REFS"
  fi
  WIKI_W="$(_wt_abs "$WT_KEY")" WIKI_C="$win" WIKI_ON="${2:-}" LC_ALL=C awk -v BINMODE=3 '
    BEGIN { n = split(ENVIRON["WIKI_C"], a, "\n"); for (i = 1; i <= n; i++) ok[a[i]] = 1; all = (ENVIRON["WIKI_ON"] == "") }
    function flush() { if (keep && !(txt in seen)) { seen[txt] = 1; printf "%s%s", fr, txt }; txt = "" }
    /^@\t/ { flush(); x = substr($0, 3); k = x; sub(/\t.*$/, "", k); w = x; sub(/^[^\t]*\t/, "", w)
             keep = (k == "worktree") ? (w != ENVIRON["WIKI_W"]) : (all || (w in ok)); fr = $0 "\n"; next }
    { txt = txt $0 "\n" }
    END { flush() }' < "$RT/s.framed" > "$1" || internal_error "reading the copies of $WT_KEY failed"
}

# _wt_adopt_lookup <id> | <letter> <normalized text>: sets WT_AD to _WT_AWK_ADOPT's line over the
# copies of R-2's scope ("" when none has it) [R1-19 review 2]. Every other copy is looked at
# first: when none has it, the narrower scope has not either, and the window's refs need not be
# listed (the common case: a new text).
_wt_adopt_lookup() {
  local cr rel="" f
  _wt_write_scope "$WT_KEY" "$RT/w.0"
  cr="$(_wt_fm_get "$RT/w.0" created)"
  [ -n "$WIKI_TOP_REL" ] && rel="$WIKI_TOP_REL/_tasks/$WT_KEY.md"
  for f in s.others s.scope; do
    if [ "$f" = s.others ]; then _wt_scope_copies "$RT/$f"; else _wt_scope_copies "$RT/$f" window; fi
    if [ $# -eq 1 ]; then
      WT_AD="$(WT_ID="$1" WT_L="" WT_X="" WT_CREATED="$cr" WT_REL="$rel" LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WT_AWK_ENT$_WT_AWK_ADOPT" < "$RT/$f")"
    else
      WT_AD="$(WT_ID="" WT_L="$1" WT_X="$2" WT_CREATED="$cr" WT_REL="$rel" LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WT_AWK_ENT$_WT_AWK_ADOPT" < "$RT/$f")"
    fi || internal_error "reading the other copies of $WT_KEY failed"
    [ -n "$WT_AD" ] || return 0
  done
}

# _wt_ad_parse: WT_AD's lines into AD_X and AD_XI (the copies give the ID AD_XI different texts), AD_AW, AD_AI,
# AD_AL (where, ID and line of the first copy that holds it in force) and AD_SW, AD_SI, AD_SL, AD_SO,
# AD_SY (where, ID, line, that copy's owner_key and the strike's why, for the first copy that holds
# it struck)
_wt_ad_parse() {
  local l r
  AD_X="" AD_XI="" AD_AW="" AD_AI="" AD_AL="" AD_SW="" AD_SI="" AD_SL="" AD_SO="" AD_SY=""
  while IFS= read -r l; do
    case "$l" in
      X"$WIKI_TAB"*) r="${l#X"$WIKI_TAB"}"; AD_XI="${r%%"$WIKI_TAB"*}"; AD_X="${r#*"$WIKI_TAB"}" ;;
      A"$WIKI_TAB"*) r="${l#A"$WIKI_TAB"}"; AD_AW="${r%%"$WIKI_TAB"*}"; r="${r#*"$WIKI_TAB"}"; AD_AI="${r%%"$WIKI_TAB"*}"; AD_AL="${r#*"$WIKI_TAB"}" ;;
      S"$WIKI_TAB"*) r="${l#S"$WIKI_TAB"}"; AD_SW="${r%%"$WIKI_TAB"*}"; r="${r#*"$WIKI_TAB"}"; AD_SI="${r%%"$WIKI_TAB"*}"; r="${r#*"$WIKI_TAB"}"
                     AD_SL="${r%%"$WIKI_TAB"*}"; r="${r#*"$WIKI_TAB"}"; AD_SO="${r%%"$WIKI_TAB"*}"; AD_SY="${r#*"$WIKI_TAB"}" ;;
    esac
  done <<EOF
$WT_AD
EOF
}
_wt_ad_conflict() {  # <command> <what>: exit 3 when the copies give one ID different texts (C2)
  [ -n "$AD_X" ] || return 0
  refuse "task $1: $2, and other copies of this task give it different texts ($(wiki_safe "$AD_X")); bring the one you mean here with task merge --task $WT_KEY --from <where>, <where> one of those named. Nothing was written."
}
# _wt_copy_line_ok <command> <where> <id> <line>: a line taken from another copy must pass what a
# text given here passes (no control character, valid UTF-8, no line or paragraph separator, C1 or
# bidi control, no secret shape); else exit 3 naming the copy and the ID [R1-19 review 3]
_wt_copy_line_ok() {
  local why
  why="$(WIKI_T="$4" LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN"'BEGIN { printf "%s", textbad(ENVIRON["WIKI_T"]) }')"
  [ -z "$why" ] || refuse "task $1: $3 on $(wiki_safe "$2") holds $why; it is not copied here. Fix it there, or record the entry anew. Nothing was written."
}
# _wt_copy_text_ok <command> <where> <file> [<ids>]: the same for every line of a copy that is to be
# written here (attach), or for every line of the entries <ids> names (new --from); the message names
# the entry, else the section, and the line
_wt_copy_text_ok() {
  local bad
  bad="$(WIKI_IDS="${4:-}" LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN"'
    BEGIN { n = split(ENVIRON["WIKI_IDS"], a, " "); for (i = 1; i <= n; i++) want[a[i]] = 1; only = (n > 0) }
    { s = $0; sub(/\r$/, "", s) }
    s ~ /^## / { sec = s }
    { id = ""; if (s ~ /^- (~~)?[RDQN][0-9]+([ ~]|$)/) { id = s; sub(/^- (~~)?/, "", id); sub(/[ ~].*$/, "", id) }
      if (only && !(id in want)) next
      w = textbad(s)
      if (w != "") { printf "%s\t%s\t%s", NR, (id != "" ? id : sec != "" ? sec : "the frontmatter and title"), w; exit } }' < "$3")" ||
    internal_error "checking the copy on $(wiki_safe "$2") failed"
  [ -z "$bad" ] && return 0
  refuse "task $1: the copy on $(wiki_safe "$2") holds ${bad##*"$WIKI_TAB"} in $(wiki_safe "$(printf '%s' "$bad" | cut -f2)") (its line $(printf '%s' "$bad" | cut -f1)); nothing was copied. Fix it there, or choose another copy with --copy <where> (task show --task $WT_KEY --copies names them). Nothing was written."
}

# _wt_adopt_id <command> <id> <force|strike>: R-4 for an ID this copy does not have
# [R1-19 review 2][R1-19 review 3]. Different texts in the copies, or no copy: exit 3.
#   force (confirm, home, supersede's --by: the entry is to be in force here): struck in any copy of
#     R-2's scope: exit 3, naming where, the strike and that copy's owner_key, and --reinstate.
#     Else the first copy's line in force is appended to its section here (a step), 0.
#   strike (lift, supersede, resolve, prune): struck in a copy: its struck line is appended, 2 (the
#     strike is done); else the line in force, 0.
# The line passes _wt_copy_line_ok first. WT_ADOPTED gets "<id><TAB><where>".
_wt_adopt_id() {
  local cmd="$1" id="$2" mode="$3" rel line lab
  rel="$(wiki_safe "$(_wt_rel "$WT_KEY")")"
  _wt_adopt_lookup "$id"; _wt_ad_parse
  _wt_ad_conflict "$cmd" "$id is not in $rel"
  if [ -n "$AD_SI" ] && [ "$mode" = force ]; then
    if [ "$cmd" = supersede ]; then
      refuse "task $cmd: $id is not in $rel, and on $(wiki_safe "$AD_SW") it is struck ($(wiki_safe "$AD_SY")); it comes back in force only on the user's word: restate it with --reinstate (add --by user when the user said it). Nothing was written."
    fi
    refuse "task $cmd: $id is not in $rel, and on $(wiki_safe "$AD_SW") it is struck ($(wiki_safe "$AD_SY"); that copy's owner_key: $(wiki_safe "${AD_SO:--}")); it comes back in force only on the user's word: restate it with --reinstate (add --by user when the user said it). Nothing was written."
  fi
  if [ -n "$AD_SI" ]; then line="$AD_SL" lab="$AD_SW"
  elif [ -n "$AD_AI" ]; then line="$AD_AL" lab="$AD_AW"
  else refuse "task $cmd: no $id in $rel, nor in another copy of this task (task show --task $WT_KEY --copies lists them). Nothing was written."
  fi
  _wt_copy_line_ok "$cmd" "$lab" "$id" "$line"
  _wt_step _wt_x_insert "$(_wt_section_of "${id%%[0-9]*}")" "$line"
  WT_ADOPTED="${WT_ADOPTED:+$WT_ADOPTED$WIKI_NL}$id$WIKI_TAB$lab"
  [ -n "$AD_SI" ] && return 2
  return 0
}
# _wt_state_notice <id>: after a write to an entry this copy holds in force, one notice when another
# copy of R-2's scope holds it struck: the write changed this checkout's copy only [R1-19 review 4]
_wt_state_notice() {
  _wt_adopt_lookup "$1"; _wt_ad_parse
  [ -n "$AD_SI" ] || return 0
  wiki_notice task-state "record $WT_KEY: $1 is struck on $(wiki_safe "$AD_SW") ($(wiki_safe "$AD_SY")); this write changed this checkout's copy only"
}
_wt_adopted_from() {  # <id>: where the run adopted <id> from ("" when it did not)
  printf '%s\n' "$WT_ADOPTED" | LC_ALL=C awk -v BINMODE=3 -F '\t' -v id="$1" '$1 == id { print $2; exit }'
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
  printf '%s\n' "$1" | WIKI_ME="$WT_ME" LC_ALL=C awk -v BINMODE=3 -F '\t' '
    BEGIN { me = ENVIRON["WIKI_ME"] }
    $1 == "" { next }
    { tr = ($1 ~ /^tracked:/); live = ($3 == "active" || $3 == "paused")
      if ($7 == 1 || (!tr && live) || (live && me != "" && $4 == me)) print $11 "\t" substr($1, index($1, ":") + 1) "\t" $3 "\t" $5 "\t" $6 }' |
    LC_ALL=C sort -t "$WIKI_TAB" -k1,1r -k2,2 | LC_ALL=C awk -v BINMODE=3 -F '\t' -v dot="$_WT_DOT" -v dash="$_WT_MDASH" "$_WT_AWK_U8$_WT_AWK_SAN"'
      NR <= 20 { print "  " san(u8fix($2 " " dot " " $3 " " dot " " $4 " " dot " " $5)) }
      END { if (NR > 20) printf "  +%d more %s task list --mine\n", NR - 20, dash; if (NR == 0) print "  (none)" }' >&2
}

# _wt_stack_parents <rows>: sets WT_PARENTS, the keys (one per line) of the active or paused records
# of mine whose Continue Point names another branch that HEAD is stacked on: that branch's tip
# (refs/heads/<b>, or refs/remotes/<remote>/<b>) is an ancestor of HEAD and of no base, and of no
# local branch a remote base is named after (rule 1b) [R1-19 review 2]. A record that came in with a
# base merged into the branch, or with a rebase onto a newer local base, names only branches a base
# holds, and does not qualify. One for-each-ref and one rev-list, only when such a record names
# another branch.
_wt_stack_parents() {
  local names pats="" bpats="" b r x refs tips bl stack
  WT_PARENTS=""
  names="$(printf '%s\n' "$1" | WIKI_ME="$WT_ME" WIKI_BR="$WT_BRANCH" LC_ALL=C awk -v BINMODE=3 -F '\t' '
    BEGIN { me = ENVIRON["WIKI_ME"]; br = ENVIRON["WIKI_BR"] }
    $1 != "" && ($3 == "active" || $3 == "paused") && me != "" && $4 == me && $5 != "-" {
      n = split($5, b, ","); for (i = 1; i <= n; i++) if (b[i] != br && !s[b[i]]++) print b[i] }')"
  [ -n "$names" ] || return 0
  : > "$RT/sp.map"
  while IFS= read -r b; do
    case "$b" in ''|*[!A-Za-z0-9._/@+-]*|-*|*..*) continue ;; esac
    pats="$pats refs/heads/$b"; printf 'refs/heads/%s\t%s\n' "$b" "$b" >> "$RT/sp.map"
    while IFS= read -r r; do
      [ -n "$r" ] || continue
      pats="$pats refs/remotes/$r/$b"; printf 'refs/remotes/%s/%s\t%s\n' "$r" "$b" "$b" >> "$RT/sp.map"
    done <<EOF
$WIKI_REMOTES
EOF
  done <<EOF
$names
EOF
  [ -n "$pats" ] || return 0
  for b in $BASE_REFS; do
    case "$b" in
      refs/remotes/*)
        r="${b#refs/remotes/}"
        while IFS= read -r x; do
          [ -n "$x" ] || continue
          case "$r" in "$x"/?*) bpats="$bpats refs/heads/${r#"$x"/}" ;; esac
        done <<EOF
$WIKI_REMOTES
EOF
        ;;
    esac
  done
  # shellcheck disable=SC2086
  refs="$(wiki_git for-each-ref --format='%(refname)%09%(objectname)' $pats $bpats)" ||
    internal_error "git for-each-ref failed (the branches the records name)"
  # a pattern also matches the refs below it: exact names only
  tips="$(WIKI_P="$pats" LC_ALL=C awk -v BINMODE=3 -F '\t' 'BEGIN { n = split(ENVIRON["WIKI_P"], p, " "); for (i = 1; i <= n; i++) w[p[i]] = 1 } ($1 in w) { print }' <<EOF
$refs
EOF
)"
  [ -n "$tips" ] || return 0
  bl="$(WIKI_P="$bpats" LC_ALL=C awk -v BINMODE=3 -F '\t' 'BEGIN { n = split(ENVIRON["WIKI_P"], p, " "); for (i = 1; i <= n; i++) w[p[i]] = 1 } ($1 in w) { print $1 }' <<EOF
$refs
EOF
)"
  # shellcheck disable=SC2086
  stack="$(wiki_git rev-list HEAD --not $BASE_REFS $bl --)" || internal_error "git rev-list failed (the branches HEAD is stacked on)"
  [ -n "$stack" ] || return 0
  WT_PARENTS="$(printf '%s\n' "$1" | WIKI_T="$tips" WIKI_S="$stack" WIKI_ME="$WT_ME" WIKI_BR="$WT_BRANCH" LC_ALL=C awk -v BINMODE=3 -F '\t' '
    FILENAME == ARGV[1] { br[$1] = $2; next }
    FNR == 1 && !init { init = 1; m = split(ENVIRON["WIKI_S"], s, "\n"); for (i = 1; i <= m; i++) st[s[i]] = 1
      m = split(ENVIRON["WIKI_T"], t, "\n"); for (i = 1; i <= m; i++) { split(t[i], a, "\t"); if ((a[1] in br) && (a[2] in st)) ok[br[a[1]]] = 1 } }
    $1 != "" && ($3 == "active" || $3 == "paused") && ENVIRON["WIKI_ME"] != "" && $4 == ENVIRON["WIKI_ME"] && $5 != "-" {
      n = split($5, b, ","); for (i = 1; i <= n; i++) if (b[i] != ENVIRON["WIKI_BR"] && (b[i] in ok)) { print substr($1, index($1, ":") + 1); break } }' "$RT/sp.map" -)" ||
    internal_error "resolving the record failed"
}

# _wt_other_pre_branch: sets WT_OTHER_ROWS, the fields of the untracked, active or paused records of
# mine with no Continue Point block in the OTHER worktrees' _tasks/ (rule 2's kind elsewhere), each
# labelled "untracked:<key> (worktree <path>)". One git ls-files -o per other worktree; run only when
# rule 1b has a candidate.
_wt_other_pre_branch() {
  local wt br out f n
  WT_OTHER_ROWS=""
  [ -n "$WIKI_TOP_REL" ] && [ -n "$WT_ME" ] || return 0
  _wt_worktrees
  while IFS="$WIKI_TAB" read -r wt br; do
    [ -n "$wt" ] && [ "$wt" != "$WIKI_TOP" ] || continue
    [ -d "$wt/$WIKI_TOP_REL/_tasks" ] && [ ! -L "$wt/$WIKI_TOP_REL/_tasks" ] || continue
    out="$(_wt_git_in "$wt" ls-files -o -- "$WIKI_TOP_REL/_tasks/")" || internal_error "git ls-files failed in $(wiki_safe "$wt")"
    while IFS= read -r f; do
      n="${f##*/}"; n="${n%.md}"
      [ "$f" = "$WIKI_TOP_REL/_tasks/$n.md" ] || continue
      _wt_key_ok "$n" || continue
      [ -f "$wt/$f" ] && [ ! -L "$wt/$f" ] || continue
      printf 'untracked:%s (worktree %s)\t%s\n' "$n" "$wt" "$wt/$f"
    done <<EOF
$out
EOF
  done < "$RT/wt.tsv" > "$RT/op.list"
  [ -s "$RT/op.list" ] || return 0
  _wt_fields "$RT/op.list" > "$RT/op.fields" || internal_error "reading the task records of the other worktrees failed"
  WT_OTHER_ROWS="$(WIKI_ME="$WT_ME" LC_ALL=C awk -v BINMODE=3 -F '\t' '($3 == "active" || $3 == "paused") && $4 == ENVIRON["WIKI_ME"] && $8 == 0' < "$RT/op.fields")"
}

# _wt_resolve_pick: WHICH RECORD's rules (header) without a message or an exit (_wt_resolve prints
# them; R1-21's digest shows the outcome in its own words). Sets WT_HOW, the rule that picked (1,
# 1b, 2 or 3: then WT_KEY, WT_FILE and WT_ATTACH too, and 0 is returned), or why none did (1):
# many1, many2, many3 (WT_HOW_N records), many1b (WT_HOW_L1B, their keys), both (WT_HOW_L1B and
# WT_HOW_L2) or none (WT_HOW_N "<closed records with this branch's block><TAB><them><TAB><the last
# one's key><TAB><its status>"); and WT_RES_ROWS, the records looked at.
_wt_resolve_pick() {
  local rows pick how n l1b="" l2=""
  WT_ATTACH=false WT_HOW="" WT_HOW_N="" WT_HOW_L1B="" WT_HOW_L2=""
  _wt_branch_state
  _wt_me
  WT_CUR="$WT_BRANCH" _wt_scan_here
  rows="$WT_ROWS"
  WT_PARENTS=""
  if [ "$WT_TASKBR" = true ] && [ "$HEAD_BASE_HOW" != unborn ]; then _wt_stack_parents "$rows"; fi
  pick="$(printf '%s\n' "$rows" | WIKI_ME="$WT_ME" WIKI_TB="$WT_TASKBR" WIKI_BR="$WT_BRANCH" WIKI_PAR="$WT_PARENTS" LC_ALL=C awk -v BINMODE=3 -F '\t' '
    BEGIN { me = ENVIRON["WIKI_ME"]; tb = (ENVIRON["WIKI_TB"] == "true"); br = ENVIRON["WIKI_BR"]
            m = split(ENVIRON["WIKI_PAR"], p, "\n"); for (i = 1; i <= m; i++) par[p[i]] = 1 }
    function sorted(a, n,   i, j, t, o) { for (i = 2; i <= n; i++) { t = a[i]; for (j = i - 1; j >= 1 && a[j] > t; j--) a[j + 1] = a[j]; a[j + 1] = t }
      o = ""; for (i = 1; i <= n; i++) o = o (i > 1 ? ", " : "") a[i]; return o }
    $1 == "" { next }
    { k = substr($1, index($1, ":") + 1); tr = ($1 ~ /^tracked:/); live = ($3 == "active" || $3 == "paused"); mine = (me != "" && $4 == me)
      if (br != "" && $7 == 1 && live) r1[++n1] = k
      if (br != "" && $7 == 1 && !live) { ad[++nd] = k " (" $3 ")"; dk = k; ds = $3 }
      if (tb && live && mine && (k in par)) { a1b[++n1b] = k; k1b = k }
      if (tb && !tr && live && mine && $8 == 0) { a2[++n2] = k; k2 = k }
      if (!tb && !tr && live && mine) r3[++n3] = k }
    END {
      l1b = sorted(a1b, n1b); l2 = sorted(a2, n2); dl = sorted(ad, nd)
      if (n1 == 1) { print "1\t" r1[1]; exit }
      if (n1 > 1) { print "many1\t" n1; exit }
      if (tb && n1b >= 1 && n2 >= 1) { print "both\t" l1b "\t" l2; exit }
      if (tb && n1b == 1) { print "1b\t" k1b "\t" k1b; exit }
      if (tb && n1b > 1) { print "many1b\t" l1b "\t" l1b; exit }
      if (tb) { if (n2 == 1) { print "2\t" k2; exit } if (n2 > 1) { print "many2\t" n2; exit } }
      else { if (n3 == 1) { print "3\t" r3[1]; exit } if (n3 > 1) { print "many3\t" n3; exit } }
      print "none\t" nd + 0 "\t" dl "\t" dk "\t" ds }')" ||
    internal_error "resolving the record failed"
  how="${pick%%"$WIKI_TAB"*}"; n="${pick#*"$WIKI_TAB"}"
  case "$how" in
    1b|many1b|both)
      # rule 1b yields to a record made before any branch existed, here or in another worktree
      l1b="${n%%"$WIKI_TAB"*}"; l2=""; [ "$how" = both ] && l2="${n#*"$WIKI_TAB"}"
      _wt_other_pre_branch
      if [ -n "$WT_OTHER_ROWS" ]; then
        l2="$l2${l2:+, }$(printf '%s\n' "$WT_OTHER_ROWS" | LC_ALL=C awk -v BINMODE=3 -F '\t' '{ l = l (l == "" ? "" : ", ") substr($1, index($1, ":") + 1) } END { print l }')"
        rows="$rows$WIKI_NL$WT_OTHER_ROWS"
      fi
      if [ -n "$l2" ]; then how=both; else n="${n%%"$WIKI_TAB"*}"; fi ;;
  esac
  WT_HOW="$how" WT_HOW_N="$n" WT_HOW_L1B="$l1b" WT_HOW_L2="$l2" WT_RES_ROWS="$rows"
  case "$how" in
    1|1b|2|3)
      WT_KEY="$n"; WT_FILE="$WIKI_DIR/_tasks/$n.md"
      case "$how" in 1b|2) WT_ATTACH=true ;; esac
      return 0 ;;
  esac
  return 1
}

# _wt_resolve <write: yes|no>: sets WT_KEY and WT_FILE (this checkout's file) and WT_ATTACH
# (true when a write must add this branch's block). Exit 3 with the candidates when it is not
# exactly one record.
_wt_resolve() {
  local how n where cands l1b l2 dn dk ds
  _wt_resolve_pick && return 0
  how="$WT_HOW" n="$WT_HOW_N" l1b="$WT_HOW_L1B" l2="$WT_HOW_L2"
  if [ -n "$WT_BRANCH" ]; then where="branch $(wiki_safe "$WT_BRANCH")"; else where="a detached HEAD"; fi
  cands="Candidates (key $_WT_DOT status $_WT_DOT branch $_WT_DOT updated):"
  case "$how" in
    many1) wiki_err "task: which record? $n active or paused records have a Continue Point block for $where. Pass --task <key>. $cands" ;;
    both) wiki_err "task: which record? $where is stacked on a branch that records of yours continue ($(wiki_safe "$l1b")), and records of yours made before any branch existed have no branch yet ($(wiki_safe "$l2")); either could be this branch's. Pass --task <key>. $cands" ;;
    many1b) wiki_err "task: which record? $where is stacked on a branch that records of yours continue: $(wiki_safe "$n"). Pass --task <key>. $cands" ;;
    many2|many3) wiki_err "task: which record? $n untracked active or paused records of yours are in this checkout. Pass --task <key>. $cands" ;;
    *)
      dn="${n%%"$WIKI_TAB"*}"; n="${n#*"$WIKI_TAB"}"
      dk="${n#*"$WIKI_TAB"}"; ds="${dk#*"$WIKI_TAB"}"; dk="${dk%%"$WIKI_TAB"*}"; n="${n%%"$WIKI_TAB"*}"
      if [ "$dn" = 1 ]; then
        wiki_err "task: no active or paused record for $where in this checkout: $dk has this branch's Continue Point block but is $ds. Pass --task $dk to read it (a write with --task $dk reopens it). $cands"
      elif [ "$dn" -gt 1 ]; then
        wiki_err "task: no active or paused record for $where in this checkout: the records with this branch's Continue Point block are closed ($n). Pass --task <key> to read one (a write with --task <key> reopens it). $cands"
      elif [ -z "$WT_ME" ]; then
        wiki_err "task: no record for $where in this checkout, and sumela.devKey is not set, so no record counts as yours. Pass --task <key> (task list shows the keys), or set your key: choose a key with the user (team key --detect proposes two), then run team key --write <key>; if focus files or task records of that key exist already, it asks you to confirm with the user that they are theirs (team key --write <key> --confirm). $cands"
      else
        wiki_err "task: no record for $where in this checkout. Pass --task <key> (task list --mine shows yours; task attach --task <key> brings one here), or create one with task new. $cands"
      fi ;;
  esac
  _wt_candidates "$WT_RES_ROWS"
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
  WT_CUR="$WT_CUR" LC_ALL=C awk -v BINMODE=3 'BEGIN { b = "### " ENVIRON["WT_CUR"] }
    { sub(/\r$/, "") } /^## / { cp = ($0 == "## Continue Point"); next } cp && $0 == b { f = 1; exit } END { exit !f }' < "$1"
}
_wt_sources() {  # <key>: sets WT_SRC (wiki_copy_sources --all); a failure exits 1, never "no copy" [R1-19 review]
  WT_SRC="$(wiki_copy_sources --all "_tasks/$1.md")" || internal_error "cannot read every ref for $1 (git's message is above)"
}

# --- Locks [R1-19 review] ---------------------------------------------------------------------

_wt_lock_dir() {  # sets WT_LOCKS (<git common dir>/sumela-locks, created), WT_HOST and WT_BOOT
  local cd
  [ -n "$WT_LOCKS" ] && return 0
  cd="$(wiki_git rev-parse --path-format=absolute --git-common-dir)" || internal_error "git rev-parse --git-common-dir failed"
  # git before 2.31 does not know --path-format and prints it back as a line of its own: refused
  # before anything is created [R1-19 review 2]
  case "$cd" in
    *"$WIKI_NL"*|''|-*) refuse "task: a task write needs git 2.31 or later (git rev-parse --path-format=absolute); this git answered with something else. Nothing was written." ;;
    /*|[A-Za-z]:/*) ;;
    *) refuse "task: a task write needs git 2.31 or later (git rev-parse --path-format=absolute); this git answered with a relative path. Nothing was written." ;;
  esac
  WT_LOCKS="$cd/sumela-locks"
  mkdir -p -- "$WT_LOCKS" || internal_error "cannot create $(wiki_safe "$WT_LOCKS")"
  WT_HOST="$(uname -n 2>/dev/null)" || WT_HOST=unknown
  WT_HOST="${WT_HOST:-unknown}"
  _wt_boot
}
# _wt_boot: sets WT_BOOT, this boot of the host, kind-prefixed: "id:<boot_id>" (Linux,
# /proc/sys/kernel/random/boot_id), "bt:<seconds>" (/proc/stat btime: Linux without it, Cygwin and
# Git Bash's MSYS), "kt:<seconds>" (sysctl kern.boottime: macOS and the BSDs); "-" when none can be
# read, and then a lock's pid alone decides [R1-19 review 2]
_wt_boot() {
  local l="" a b rest
  WT_BOOT=-
  if [ -r /proc/sys/kernel/random/boot_id ] && IFS= read -r l < /proc/sys/kernel/random/boot_id && [ -n "$l" ]; then
    case "$l" in *[!0-9a-fA-F-]*) ;; *) WT_BOOT="id:$l"; return 0 ;; esac
  fi
  if [ -r /proc/stat ]; then
    while IFS=' ' read -r a b rest; do
      [ "$a" = btime ] || continue
      case "$b" in ''|*[!0-9]*) ;; *) WT_BOOT="bt:$b"; return 0 ;; esac
    done < /proc/stat
  fi
  l="$(sysctl -n kern.boottime 2>/dev/null)" || l=""
  case "$l" in *"sec = "*) l="${l#*sec = }"; l="${l%%,*}" ;; *) l="" ;; esac
  case "$l" in ''|*[!0-9]*) ;; *) WT_BOOT="kt:$l" ;; esac
  return 0
}
_wt_boot_differs() {  # <boot>: 0 when it and WT_BOOT are both known, of one kind, and name different boots
  local b="$1" k m
  case "$b" in ''|-) return 1 ;; esac
  case "$WT_BOOT" in ''|-) return 1 ;; esac
  [ "${b%%:*}" = "${WT_BOOT%%:*}" ] || return 1
  case "$b" in id:*) [ "$b" != "$WT_BOOT" ]; return ;; esac
  # seconds since the epoch: a clock step moves them, so only a gap over a minute is another boot
  k="${b#*:}"; m="${WT_BOOT#*:}"
  case "$k" in ''|*[!0-9]*) return 1 ;; esac
  case "$m" in ''|*[!0-9]*) return 1 ;; esac
  [ $((k - m)) -gt 60 ] || [ $((m - k)) -gt 60 ]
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
_wt_lock_stale() {  # <lock dir> <owner line "pid host nonce boot">: 0 when the lock may be broken (empty owners: the caller's grace)
  local pid="" host="" nonce="" boot=""
  read -r pid host nonce boot <<EOF
$2
EOF
  if [ "$host" = "$WT_HOST" ]; then
    _wt_boot_differs "$boot" && return 0      # taken before this host last booted: its pid means nothing now
    _wt_alive "$pid" && return 1
    return 0
  fi
  [ -n "$(find "$1" -maxdepth 0 -mmin +2 2>/dev/null)" ]
}
# _wt_lock_since <a value of $SECONDS> <n> [<passes>]: over <n> seconds ago (at most one more: $SECONDS is
# whole seconds), and seen in 5 passes at least when their number is given: the clock of a machine that slept
# jumps, and a holder gets a moment to write its owner file. By the clock, not by the passes: one takes
# 0.1 s here and 0.3 s in Git Bash, where 5 s became 13
_wt_lock_since() { [ $((SECONDS - $1)) -gt "$2" ] && [ "${3:-5}" -ge 5 ]; }
# _wt_lock_clock: $SECONDS follows the wall clock. Set back, it falls below the waits' start values (the
# caller's t0, t1 and e0), and no limit would end the wait until it caught up: those start again
_wt_lock_clock() {
  [ "$SECONDS" -ge "$t0" ] || t0=$SECONDS
  [ "$SECONDS" -ge "$t1" ] || t1=$SECONDS
  [ "$SECONDS" -ge "$e0" ] || e0=$SECONDS
  [ "$SECONDS" -ge "$WT_BREAK_T0" ] || WT_BREAK_T0=$SECONDS
}
# _wt_lock_take <lock dir> <owner line>: 0 when this run has the lock: it created the owner file, which only
# one run can (noclobber: open with O_EXCL). mkdir's own answer decides nothing: uutils' mkdir (Ubuntu since
# 25.10) also exits 0 when another run made the directory a moment before. 1: another run has it, or it
# is gone again
_wt_lock_take() {
  local made i=0
  mkdir -- "$1" 2>/dev/null || return 1
  while :; do
    set -C; if { true > "$1/owner"; } 2>/dev/null; then made=true; else made=false; fi; set +C
    if [ "$made" = true ]; then
      printf '%s\n' "$2" > "$1/owner" && return 0
      _wt_lock_drop "$1"; internal_error "cannot write $(wiki_safe "$1")/owner"
    fi
    [ -d "$1" ] && [ ! -e "$1/owner" ] || return 1
    i=$((i + 1)); [ $i -lt 5 ] || { rmdir -- "$1" 2>/dev/null; internal_error "cannot write $(wiki_safe "$1")/owner"; }
  done
}
# _wt_lock_drop <lock dir>: releases a lock this run has. The owner file goes, then the directory if it is
# still empty: a run that took it in between keeps it
_wt_lock_drop() { rm -f -- "$1/owner"; rmdir -- "$1" 2>/dev/null || :; }
# _wt_lock_break <lock dir> <owner line as judged>: under <lock>.break, removes the lock if it is
# still that one: 0 when it did. 1 when it did not: the lock changed, or another run holds the
# .break. A .break whose holder is stale (as a lock is judged) is removed, and so is one that has
# had no owner for 2 s of waiting (WT_BREAK_EMPTY counts the passes that saw it so) [R1-19 review 2].
_wt_lock_break() {
  local lock="$1" seen="$2" b="$1.break" bo rc=1
  if _wt_lock_take "$b" "$$ $WT_HOST break $WT_BOOT"; then
    WT_BREAK_EMPTY=0
    if [ -d "$lock" ] && [ "$(_wt_owner "$lock")" = "$seen" ]; then
      rm -rf -- "$lock"; rc=0
      wiki_err "notice: removed a stale lock $(wiki_safe "$lock") (${seen:-no owner}: gone, from an earlier boot, or from another host and over 2 minutes old)"
    fi
    _wt_lock_drop "$b"
    return $rc
  fi
  bo="$(_wt_owner "$b")"
  if [ -z "$bo" ]; then
    [ "$WT_BREAK_EMPTY" -gt 0 ] || WT_BREAK_T0=$SECONDS
    WT_BREAK_EMPTY=$((WT_BREAK_EMPTY + 1))
    if _wt_lock_since "$WT_BREAK_T0" 2 "$WT_BREAK_EMPTY" && [ -d "$b" ]; then
      rm -rf -- "$b"; WT_BREAK_EMPTY=0
      wiki_err "notice: removed $(wiki_safe "$b"), left without an owner for 2 s"
    fi
  else
    WT_BREAK_EMPTY=0
    _wt_lock_stale "$b" "$bo" && rm -rf -- "$b"
  fi
  return 1
}
# _wt_lock_absent <lock dir>: mkdir failed, and no lock is there: released in between, or Windows is still
# removing it (another program holds a file of it open), so the caller tries again: at once a few times,
# then every 0.1 s, for 5 s of its t0 in all (races: its tries). What waiting cannot change ends the run
_wt_lock_absent() {
  if [ -e "$1" ] || [ -L "$1" ]; then
    [ -d "$1" ] || internal_error "cannot create the lock $(wiki_safe "$1"): something that is no directory stands in its place; remove it. Nothing was written"
    return 0
  fi
  [ -d "$WT_LOCKS" ] && [ -w "$WT_LOCKS" ] || internal_error "cannot create the lock $(wiki_safe "$1"): its directory is gone or read-only. Nothing was written"
  races=$((races + 1)); [ "$races" -gt 5 ] || return 0
  if _wt_lock_since "$t0" 5; then
    local why
    if why="$(mkdir -- "$1" 2>&1)"; then rmdir -- "$1" 2>/dev/null; t0=$SECONDS; races=0; return 0; fi    # free again: the caller takes it
    internal_error "cannot create the lock $(wiki_safe "$1") (waited 5 s: $(wiki_safe "$why")). Nothing was written"
  fi
  sleep 0.1 2>/dev/null || sleep 1
}
_wt_lock() {  # <key> [<subject>]: the key's lock (header); exit 3 when one holder keeps it for 5 s, or
  # several do for 60 s: writers that take turns are waited for. Every pass that does not take the lock
  # or break a stale one sleeps; the times are the clock's [R1-19 review 2]. <subject>
  # opens the refusal (default "task: record <key>"), for another module that locks a key [R1-19b].
  local key="$1" subj="${2:-}" lock o last="" t0=$SECONDS t1=$SECONDS e0=0 empty=0 races=0 nonce held
  [ -n "$subj" ] || subj="task: record $key"
  _wt_lock_dir
  lock="$WT_LOCKS/$key.lock"
  nonce="$$-$RANDOM$RANDOM-$(date +%s)"
  WT_BREAK_EMPTY=0 WT_BREAK_T0=0
  while :; do
    _wt_lock_clock
    if _wt_lock_take "$lock" "$$ $WT_HOST $nonce $WT_BOOT"; then
      WT_LOCK="$lock" WT_LOCK_ME="$$ $WT_HOST $nonce $WT_BOOT"
      return 0
    fi
    if [ ! -d "$lock" ]; then _wt_lock_absent "$lock"; continue; fi
    o="$(_wt_owner "$lock")"
    if [ -z "$o" ]; then
      [ "$empty" -gt 0 ] || e0=$SECONDS
      empty=$((empty + 1))
      if _wt_lock_since "$e0" 2 "$empty" && _wt_lock_break "$lock" ""; then empty=0; continue; fi
    else
      empty=0
      if _wt_lock_stale "$lock" "$o" && _wt_lock_break "$lock" "$o"; then continue; fi
      [ "$o" = "$last" ] || { last="$o"; t0=$SECONDS; }
    fi
    if _wt_lock_since "$t0" 5 || _wt_lock_since "$t1" 60; then
      held=""; t1=$((SECONDS - t1)); [ "$t1" -ge 10 ] || t1=5
      [ -d "$lock.break" ] && held="; $(wiki_safe "$lock.break") is held too ($(wiki_safe "$(_wt_owner "$lock.break")"))"
      refuse "$subj is locked by another task write ($(wiki_safe "$lock"): $(wiki_safe "${o:-no owner yet}")$held); waited $t1 s, nothing was written. If no task command is running, remove it: rm -r $(_wt_q "$lock")$( [ -d "$lock.break" ] && printf ' %s' "$(_wt_q "$lock.break")")"
    fi
    sleep 0.1 2>/dev/null || sleep 1
  done
}
_wt_lock_mine() {  # 0 when the lock this run took is still this run's
  [ -n "$WT_LOCK" ] && [ "$(_wt_owner "$WT_LOCK")" = "$WT_LOCK_ME" ]
}
_wt_unlock() {  # releases the lock this run holds, if it is still this run's
  [ -n "$WT_LOCK" ] || return 0
  _wt_lock_mine && _wt_lock_drop "$WT_LOCK"
  WT_LOCK="" WT_LOCK_ME=""
}
_wt_tmp_drop() {  # the temporary file of a write that stops before its rename
  [ -n "${WIKI_TMP:-}" ] && rm -f -- "$WIKI_TMP"
  WIKI_TMP=""
}
_wt_on_exit() {  # the EXIT trap: a temporary file and the lock go, then the dispatcher's own trap runs
  local rc=$?
  _wt_tmp_drop
  _wt_unlock
  if command -v wiki_on_exit > /dev/null 2>&1; then (exit "$rc"); wiki_on_exit; fi
  return "$rc"
}

# --- Transforms: one file in, one file out; CRs dropped ------------------------------------------

# _wt_x_insert <in> <out> <heading> <line>: <line> at the end of the section (the plan's insert_under)
_wt_x_insert() {
  WIKI_H="$3" WIKI_L="$4" LC_ALL=C awk -v BINMODE=3 '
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
  WIKI_H="$3" WIKI_O="$4" WIKI_N="$5" LC_ALL=C awk -v BINMODE=3 '
    BEGIN { h = ENVIRON["WIKI_H"]; o = ENVIRON["WIKI_O"]; n = ENVIRON["WIKI_N"] }
    NR == 1 && sub(/^\357\273\277/, "") && /^\r?$/ { next }
    { sub(/\r$/, "") }
    /^## / { sec = ($0 == h); print; next }
    sec && !done && $0 == o { print n; done = 1; next }
    { print }' < "$1" > "$2"
}
# _wt_x_fm <in> <out> <key> <value>: the frontmatter line "<key>: <value>" (replaced, else added last)
_wt_x_fm() {
  WIKI_K="$3" WIKI_V="$4" LC_ALL=C awk -v BINMODE=3 '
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
  WIKI_B="### $3" WIKI_L="$4" LC_ALL=C awk -v BINMODE=3 '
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
  _wiki_abs "$old" || old="./$old"
  _wiki_abs "$new" || new="./$new"
  WIKI_A="$allowed" LC_ALL=C awk -v BINMODE=3 '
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
# R1-19's text of an entry line and the IDs a line names, shared by the readers and R1-19b's
# merge (lib/wiki-task-merge.sh's hand-line check uses them, never a copy) [R1-19b round 3]:
#   ftbody(s, L): the entry's text as a restatement compares it: the ID, date, <by> (FTBY), a strike
#     and its suffix, a renumbering suffix, a decision's home and a " (from <key> <ID>)" backlink
#     aside; outer spaces trimmed, runs of spaces as one
#   idsof(s, L, arr): arr[ID] = 1 for each ID of letter L the line names: an entry line's own, a
#     " (renumbered from <ID> on <date>)" suffix's, a Close-out "· renumbered · <ID>→<ID>" line's two
_WT_AWK_TEXT='
function ftnorm(t) { gsub(/ +/, " ", t); sub(/^ /, "", t); sub(/ $/, "", t); return t }
function ftnobl(t) { sub(/ \(from [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[a-z0-9-]+ [RDQN][0-9]+\)$/, "", t); return t }
function ftbody(s, L,   t, i, p) {
  if (FTHOMERE == "") FTHOMERE = "^(task|session|AD-[0-9]+|AD candidate \\(deferred\\)|AD declined \\([0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]\\)|wiki candidate \\(deferred\\)|IMP-[A-Za-z0-9._-]+)$"
  t = s; sub(/^- (~~)?[RDQN][0-9]+ \302\267 [^ ]+ \302\267 /, "", t)
  FTBY = ""; if (t ~ /^(user|agent) \302\267 /) { FTBY = substr(t, 1, index(t, " ") - 1); sub(/^(user|agent) \302\267 /, "", t) }
  if (s ~ /^- ~~/) { p = 0; for (i = length(t) - 6; i > 0; i--) if (substr(t, i, 7) == "~~ \342\200\224 ") { p = i; break }
                     if (p) t = substr(t, 1, p - 1) }
  sub(/ \(renumbered from [RDQN][0-9]+ on [0-9-]+\)$/, "", t)
  if (L == "D") { p = 0; for (i = length(t) - 4; i > 0; i--) if (substr(t, i, 5) == " \342\206\222 ") { p = i; break }
                  if (p && substr(t, p + 5) ~ FTHOMERE) t = substr(t, 1, p - 1) }
  return ftnorm(ftnobl(t)) }
function idsof(s, L, arr,   t, z) {
  if (match(s, "^- (~~)?" L "[0-9]+([ ~]|$)")) { t = substr(s, RSTART, RLENGTH); gsub(/[^0-9]/, "", t); arr[L (t + 0)] = 1 }
  if (match(s, / \(renumbered from [RDQN][0-9]+ on /)) { t = substr(s, RSTART + 18, RLENGTH - 22); if (substr(t, 1, 1) == L) arr[t] = 1 }
  if (match(s, / \302\267 renumbered \302\267 [RDQN][0-9]+\342\206\222[RDQN][0-9]+$/)) { t = substr(s, RSTART + 17); sub(/\342\206\222/, " ", t); split(t, z, " ")
    if (substr(z[1], 1, 1) == L) arr[z[1]] = 1; if (substr(z[2], 1, 1) == L) arr[z[2]] = 1 } }'
_wt_find_text() {
  WIKI_S="$(_wt_section_of "$2")" WIKI_X="$3" LC_ALL=C awk -v BINMODE=3 -v L="$2" "$_WT_AWK_TEXT"'
    BEGIN { h = ENVIRON["WIKI_S"]; x = ftnobl(ENVIRON["WIKI_X"]) }
    NR == 1 && sub(/^\357\273\277/, "") && /^\r?$/ { next }
    { sub(/\r$/, "") }
    /^## / { sec = ($0 == h); next }
    sec && $0 ~ ("^- (~~)?" L "[0-9]+ \302\267 ") {
      if (ftbody($0, L) == x) { id = $0; sub(/^- (~~)?/, "", id); sub(/ .*$/, "", id)
                                print (($0 ~ /^- ~~/) ? "struck" : "in") "\t" id "\t" FTBY "\t" $0; exit } }' < "$1"
}

# _wt_find_archived <letter> <normalized text>: _wt_find_text over this checkout's archives of the
# record (<wiki>/archive/tasks/<key>-<n>.md, written by R1-19b's task compact, verbatim and under
# the same section headings): a struck entry compacted away keeps refusing a bare restatement
_wt_find_archived() {
  local f hit
  for f in "$WIKI_DIR/archive/tasks/$WT_KEY"-*.md; do
    wiki_regular_file "$f" || continue
    case "${f##*/}" in "$WT_KEY"-*[!0123456789]*.md) continue ;; esac
    hit="$(_wt_find_text "$f" "$1" "$2")" || return 1
    case "$hit" in struck"$WIKI_TAB"*) printf '%s' "$hit"; return 0 ;; esac
  done
  return 0
}

# _wt_find_id <file> <id>: the lines of that entry in its section, "<in|struck><TAB><line>"
_wt_find_id() {
  WIKI_S="$(_wt_section_of "${2%%[0-9]*}")" LC_ALL=C awk -v BINMODE=3 -v id="$2" '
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
# bases, every ref merged into no base, the worktrees, the refs the copies' Continue Point headings
# name, this file; compacted stubs such as "- ~~R7~~ -> ..." included), plus 1 [R-6]. The copies
# come from _wt_write_scope's one read, which adoption shares. A read that fails exits 1: an ID is
# never allocated on a partial read [R1-19 review].
_wt_next_id() {  # sets WT_NEXT
  _wt_write_scope "$2" "$3"
  { LC_ALL=C sed -n 's/^|//p' "$RT/s.framed" && strip_cr "$3"; } > "$RT/ids.all" ||
    internal_error "cannot read every copy of $2 to number the entry"
  # an ID a renumbering or a fold took away (R1-19b: the Close-out line "· renumbered · R5→R3",
  # the suffix "(renumbered from R5 on <date>)") is never handed out again
  WT_NEXT="$(LC_ALL=C awk -v BINMODE=3 -v L="$1" "$_WT_AWK_TEXT"'
    { split("", z); idsof($0, L, z); for (k in z) if (substr(k, 2) + 0 > m) m = substr(k, 2) + 0 }
    END { print m + 1 }' < "$RT/ids.all")" || internal_error "numbering the entry failed"
}

# --- Writing one record ------------------------------------------------------------------------

# _wt_begin_write: under the key's lock: reads WT_FILE once into $RT/w.raw (the bytes, for the
# compare-and-swap and the loss guard) and $RT/w.0 (its text, CRs dropped); refuses a link on its
# path (3), a NUL byte (1, naming the line), a repeated frontmatter key (3) and a record git left
# conflicted (conflict markers, or unmerged index entries: 3, naming task merge --resolve), but
# when WTM_CONFLICTED is set (task merge --resolve replaces it whole, from the stages) [R1-19b D6].
# _wt_staged_whole <path from the top>: the index holds the path merged and without a conflict marker
_wt_staged_whole() {
  [ -n "$WIKI_TOP_REL" ] && [ -z "$(wiki_git ls-files -u -- "$WIKI_TOP/$1" 2>/dev/null)" ] &&
    wiki_git cat-file blob ":0:$1" > "$RT/w.stg" 2>/dev/null &&
    ! LC_ALL=C grep -qE '^(<<<<<<<|>>>>>>>)( |$)' "$RT/w.stg"
}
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
  n="$(LC_ALL=C awk -v BINMODE=3 'NR == 1 && sub(/^\357\273\277/, "") && /^\r?$/ { next } { sub(/\r$/, "") }
    ++ln == 1 && $0 == "---" { fm = 1; next } fm && $0 == "---" { exit }
    fm { k = $0; sub(/:.*$/, "", k); if (seen[k]++ == 1) d = d (d == "" ? "" : ", ") k }
    END { print d }' < "$RT/w.raw")"
  [ -z "$n" ] || [ -n "${WTM_CONFLICTED:-}" ] || refuse "task: the frontmatter of $(wiki_safe "$(_wt_rel "$WT_KEY")") holds $(wiki_safe "$n") more than once; which one counts is unclear, so nothing was written. Keep one of each by hand."
  strip_cr "$RT/w.raw" > "$RT/w.0" || internal_error "cannot read $(wiki_safe "$WT_FILE")"
  [ -z "${WTM_CONFLICTED:-}" ] || return 0
  n="$(LC_ALL=C awk -v BINMODE=3 '/^(<<<<<<<|>>>>>>>)( |$)/ { print NR; exit }' "$RT/w.0")"
  if [ -n "$n" ]; then n="conflict markers, line $n"
  elif [ -n "$WIKI_TOP_REL" ] && [ -n "$(wiki_git ls-files -u -- "$WT_FILE" 2>/dev/null)" ]; then n="unmerged in git's index"
  fi
  [ -z "$n" ] || ! _wt_staged_whole "$(_wt_rel "$WT_KEY")" ||
    refuse "task: $(wiki_safe "$(_wt_rel "$WT_KEY")") still holds the text from before a merge ($n), and git's index holds the record without the conflict: a task merge --resolve was cut short. Do not git add the file. Look at git diff if you edited it, then put the staged text there: git -C $(_wt_q "$WIKI_TOP") checkout -- $(_wt_q "$(_wt_rel "$WT_KEY")"). Nothing was written."
  [ -z "$n" ] || refuse "task: $(wiki_safe "$(_wt_rel "$WT_KEY")") is in conflict ($n); a write now would keep the conflict. Resolve it first: task merge --resolve --task $WT_KEY (or finish the file by hand and git add it). Nothing was written."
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
  LC_ALL=C awk -v BINMODE=3 -v k="$2" 'NR == 1 && sub(/^\357\273\277/, "") && /^\r?$/ { next } { sub(/\r$/, "") }
    ++ln == 1 && $0 == "---" { fm = 1; next } fm && $0 == "---" { exit }
    fm && index($0, k ":") == 1 { v = substr($0, length(k) + 2); sub(/^[ \t]+/, "", v); sub(/[ \t]+$/, "", v); print v; exit }' < "$1"
}
_wt_fm_line() {  # <file> <key>: the frontmatter line itself
  LC_ALL=C awk -v BINMODE=3 -v k="$2" 'NR == 1 && sub(/^\357\273\277/, "") && /^\r?$/ { next } { sub(/\r$/, "") }
    ++ln == 1 && $0 == "---" { fm = 1; next } fm && $0 == "---" { exit }
    fm && index($0, k ":") == 1 { print; exit }' < "$1"
}

# _wt_prelude <reopen: yes|no>: the steps every write shares: the auto-attach block, and the reopen
_wt_prelude() {
  local st old line
  # under the lock: a writer that ran first may have attached this branch already; only the one
  # that writes the block says "attached" [R1-19 review 3]
  if [ "$WT_ATTACH" = true ] && WT_CUR="$WT_BRANCH" _wt_has_block "$(_wt_cur)"; then WT_ATTACH=false; fi
  if [ "$WT_ATTACH" = true ]; then
    _wt_legacy_gate "task" "$WIKI_TOP" "$WT_BRANCH" "$(_wt_cur)" "" "$WT_KEY"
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

# _wt_finish: the loss guard against the record as read; the new text into wiki-common's exclusive
# temporary file beside the record, checked for every line it must hold; then, as late as it can
# be, right before the rename, the compare-and-swap (the record still holds what was read; the
# lock is still this run's) [R1-19 review 2]; the rename; the new lines read back. 0 written and
# read back; exits 1 otherwise, nothing written (or, past the rename, the line that is missing named).
_wt_finish() {
  local allows=() l missing f="$WT_FILE"
  while IFS= read -r l; do [ -n "$l" ] && allows[${#allows[@]}]="$l"; done <<EOF
$WT_ALLOWS
EOF
  if [ -e "$RT/w.raw" ]; then
    _wt_guard "$RT/w.raw" "$(_wt_cur)" ${allows[@]+"${allows[@]}"} ||
      internal_error "the change would drop the lines above from $(_wt_rel "$WT_KEY"); nothing was written"
  fi
  set --
  while IFS= read -r l; do [ -n "$l" ] && set -- "$@" "$l"; done <<EOF
$WT_CHECKS
EOF
  _wiki_write_tmp "$f" < "$(_wt_cur)" || internal_error "the write did not land in $(wiki_safe "$f"); see above"
  if [ $# -gt 0 ]; then
    missing="$(_wiki_missing_lines "$WIKI_TMP" "$@")" ||
      { _wt_tmp_drop; internal_error "the new text of $(wiki_safe "$f") cannot be read back; nothing was written"; }
    if [ -n "$missing" ]; then
      _wt_tmp_drop
      while IFS= read -r l; do wiki_err "$(wiki_safe "$f"): the new text is missing a line: $(wiki_safe "${l#-}")"; done <<EOF
$missing
EOF
      internal_error "the write did not land in $(wiki_safe "$f"): its new text misses the lines above; nothing was written"
    fi
  fi
  if [ -e "$RT/w.raw" ]; then
    cmp -s -- "$f" "$RT/w.raw" || { _wt_tmp_drop
      internal_error "$(_wt_rel "$WT_KEY") changed while this write was prepared (a write outside the tool?); nothing was written: run the command again"; }
  else
    [ ! -e "$f" ] || { _wt_tmp_drop; internal_error "$(_wt_rel "$WT_KEY") appeared while this write was prepared; nothing was written"; }
  fi
  _wt_lock_mine || { _wt_tmp_drop
    internal_error "the lock on $WT_KEY is no longer this run's (it was broken as stale); nothing was written: run the command again"; }
  _wiki_rename_tmp "$f" || internal_error "the write did not land in $(wiki_safe "$f"); see above"
  wiki_reread_check "$f" "$@" || internal_error "$(wiki_safe "$f") was written, but reading it back misses a line (above)"
  return 0
}

# _wt_report: what the shared steps did, then the budgets (W22, never refused)
_wt_report() {
  local rel
  rel="$(_wt_rel "$WT_KEY")"
  if [ "${WT_DID_ATTACH:-}" = true ]; then
    echo "attached $WT_KEY to branch $(_wt_san_str "$WT_BRANCH") (the first write on this branch); setup memory commit:"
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
  rules="$(strip_cr "$1" | LC_ALL=C awk -v BINMODE=3 '/^## / { s = ($0 == "## Task Ground Rules"); next } s && /^- R[0-9]+ \302\267 / { n += length($0) + 1 } END { print n + 0 }')"
  if [ "$rules" -gt "$hard" ]; then
    wiki_err "W22 warning: the rules in force are $rules B, over the $hard B the digest prints whole; ask the user which related rules to merge, and only on their word lift those (task lift) and record the merged rule as the user words it (task rule)"
  elif [ "$rules" -ge "$info" ]; then
    wiki_err "W22 info: the rules in force are $rules B (lint reports from $info B; the digest prints up to $hard B): consider asking the user which related rules to merge"
  fi
  if [ "$size" -gt "$rec" ]; then
    wiki_err "W22 warning: the record is $size B, over its $rec B budget: run task compact --task $WT_KEY to move struck entries and older Sessions lines to the archive"
  fi
}

# The loosening words of W24 (LOOSE_WORDS, "|" between them), and loose_find(t, w, from): where the
# lowercased text t (a blank before its first word) holds the word w at or after position <from>, at
# a word start (0: nowhere). lib/wiki-lint.sh reads new rules with both.
_WT_AWK_LOOSE='
BEGIN { LOOSE_WORDS = "skip|disable|no test|without review|without test|--no-verify" }
function loose_find(t, w, from,   p, q) {
  p = from - 1
  while ((q = index(substr(t, p + 1), w)) > 0) { p += q; if (w ~ /^-/ || substr(t, p - 1, 1) !~ /[a-z0-9]/) return p }
  return 0 }
'
_wt_loosening() {  # <text>: prints the first loosening word, 0 when there is one (W24)
  WIKI_T="$1" LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_LOOSE"'BEGIN { t = " " tolower(ENVIRON["WIKI_T"]) " "
    n = split(LOOSE_WORDS, w, "|")
    for (i = 1; i <= n; i++) if (loose_find(t, w[i], 1)) { print w[i]; exit 0 }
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
  # a struck entry comes back on the user's word: --reinstate records the agent's unless --by user
  # is given [R1-19 review 2]
  if [ "$reinstate" = true ] && [ "$byset" = false ]; then by=agent; fi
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
  local L="$1" cmd="$2" text="$3" by="$4" home="$5" reinstate="$6" byset="$7" found st id fby line n sect old rel
  sect="$(_wt_section_of "$L")"
  rel="$(_wt_rel "$WT_KEY")"
  _wt_begin_write
  found="$(_wt_find_text "$RT/w.0" "$L" "$text")" || internal_error "reading the record failed"
  # a text task compact moved to this checkout's archive is still struck (R1-19b)
  [ -n "$found" ] || found="$(_wt_find_archived "$L" "$text")" || internal_error "reading the record's archive failed"
  if [ -n "$found" ]; then
    st="${found%%"$WIKI_TAB"*}"; id="${found#*"$WIKI_TAB"}"; fby="${id#*"$WIKI_TAB"}"; id="${id%%"$WIKI_TAB"*}"
    old="${fby#*"$WIKI_TAB"}"; fby="${fby%%"$WIKI_TAB"*}"
    if [ "$st" = in ]; then
      if [ "$fby" = agent ] && { [ "$L" = R ] || [ "$L" = D ]; }; then
        if [ "$by" = user ] && [ "$byset" = true ]; then
          _wt_confirm_line "$id" "$old"; return 0           # a user restating an agent's entry confirms it [R1-19 review]
        fi
        # a bare restatement does not [R1-19 review 2]
        if [ "$L" = R ]; then
          echo "$id: already recorded in $rel as the agent's, and still unconfirmed: it binds only after the user confirms it (task confirm $id); nothing written"
        else
          echo "$id: already recorded in $rel as the agent's; nothing written (when the user states it, record it with --by user)"
        fi
        return 0
      fi
      echo "$id: already recorded in $rel; nothing written"
      return 0
    fi
    if [ "$reinstate" = false ]; then
      case "$L" in
        R|D) refuse "task $cmd: $id holds this text and is struck ($( [ "$L" = R ] && echo lifted || echo superseded)). A struck entry comes back only on the user's word: run again with --reinstate (add --by user when the user said it) to record it as a new entry. Nothing was written." ;;
        *) echo "$id: already recorded in $rel ($( [ "$L" = Q ] && echo resolved || echo pruned)); nothing written. To record it again as a new entry: --reinstate"
           return 0 ;;
      esac
    fi
  else
    # not in this copy: the same text in force in another copy of this task is adopted with its
    # own ID [R1-19 review 2]; struck in any copy of R-2's scope, it comes back only on the user's
    # word: --reinstate records it anew [R1-19 review 3]
    _wt_adopt_lookup "$L" "$text"; _wt_ad_parse
    _wt_ad_conflict "$cmd" "this text is ${AD_AI:-$AD_XI} elsewhere"
    if [ -n "$AD_SI" ]; then
      if [ "$reinstate" = false ]; then
        case "$L" in
          R|D) refuse "task $cmd: this text is $AD_SI on $(wiki_safe "$AD_SW"), struck there ($(wiki_safe "$AD_SY"); that copy's owner_key: $(wiki_safe "${AD_SO:--}")). A struck entry comes back only on the user's word: run again with --reinstate (add --by user when the user said it) to record it as a new entry. Nothing was written." ;;
          *) echo "$AD_SI: on $(wiki_safe "$AD_SW") it is struck ($(wiki_safe "$AD_SY")); nothing written. To record it again as a new entry: --reinstate"
             return 0 ;;
        esac
      fi
    elif [ -n "$AD_AI" ]; then
      [ -z "$(_wt_find_id "$RT/w.0" "$AD_AI")" ] ||
        refuse "task $cmd: this text is $AD_AI on $(wiki_safe "$AD_AW"), but $AD_AI in $(wiki_safe "$rel") is another entry; bring the one you mean here with task merge --task $WT_KEY --from $(wiki_safe "$AD_AW"). Nothing was written."
      _wt_copy_line_ok "$cmd" "$AD_AW" "$AD_AI" "$AD_AL"
      _wt_adopt_add "$L" "$AD_AI" "$AD_AL" "$AD_AW" "$by" "$byset" "$text"
      return 0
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
  echo "$id: recorded in $rel"
  _wt_report
  [ "$L" = R ] && _wt_w24 "$id" "$text"
  [ "$L" = R ] && [ "$by" = agent ] && echo "$id is unconfirmed: it binds only after the user confirms it (task confirm $id)"
  return 0
}
# _wt_adopt_add <letter> <id> <line> <where> <by> <byset> <text>: the restated text is <id> in force on
# <where>: that line comes here with its ID; a --by user restatement of the agent's confirms it (D-e)
_wt_adopt_add() {
  local L="$1" id="$2" line="$3" lab="$4" by="$5" byset="$6" text="$7" new did=""
  if [ "$by" = user ] && [ "$byset" = true ] && { [ "$L" = R ] || [ "$L" = D ]; }; then
    new="$(_wt_by_user "$line")" && { line="$new"; did=" and confirmed"; }
  fi
  _wt_prelude yes
  _wt_step _wt_x_insert "$(_wt_section_of "$L")" "$line"
  _wt_check "$line"
  _wt_finish
  echo "$id: adopted from $(wiki_safe "$lab")$did into $(_wt_rel "$WT_KEY") (the same text, with its ID)"
  _wt_report
  [ "$L" = R ] && _wt_w24 "$id" "$text"
  if [ "$L" = R ] && _wt_by_user "$line" > /dev/null; then
    echo "$id is unconfirmed: it binds only after the user confirms it (task confirm $id)"
  fi
  return 0
}
# _wt_by_user <in-force line>: the line with its <by> field (the third, by position) user: "agent"
# replaced; before any other third field (a hand edit: another name, none), "user · " put in, what
# parse() takes as text kept [R1-21 review: B9]. 1 when it is the user's already, 2 when the line has no
# date to put it after
_wt_by_user() {
  WIKI_L="$1" LC_ALL=C awk -v BINMODE=3 'BEGIN { s = ENVIRON["WIKI_L"]
    if (s ~ /^- [RDQN][0-9]+ \302\267 [^ ]+ \302\267 user \302\267 /) exit 1
    if (match(s, /^- [RDQN][0-9]+ \302\267 [^ ]+ \302\267 agent \302\267 /)) { h = substr(s, 1, RLENGTH); sub(/agent \302\267 $/, "user \302\267 ", h) }
    else if (match(s, /^- [RDQN][0-9]+ \302\267 [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] \302\267 /)) h = substr(s, 1, RLENGTH) "user \302\267 "
    else exit 2
    printf "%s", h substr(s, RLENGTH + 1) }'
}

# _wt_confirm_line <id> <line>: rewrites the <by> field of that in-force line to user,
# by position (the third field), never inside the text [R1-19 review]; the write is begun
_wt_confirm_line() {
  local id="$1" old="$2" new sect from rc
  from="$(_wt_adopted_from "$id")"
  new="$(_wt_by_user "$old")"; rc=$?
  [ "$rc" -ne 2 ] || refuse "task confirm: $id has no date in $(wiki_safe "$(_wt_rel "$WT_KEY")"): it was written by hand. Record it anew once the user agrees: task rule \"<text>\". Nothing was written."
  [ "$rc" -eq 0 ] || {
    if [ -n "$from" ]; then
      _wt_prelude yes; _wt_check "$old"; _wt_finish
      echo "$id: adopted from $(wiki_safe "$from") into $(_wt_rel "$WT_KEY"); it is confirmed (by user) there already"
      _wt_report; return 0
    fi
    echo "$id: already confirmed (by user) in $(_wt_rel "$WT_KEY"); nothing written"; return 0; }
  sect="$(_wt_section_of "${id%%[0-9]*}")"
  _wt_prelude yes
  _wt_step _wt_x_replace "$sect" "$old" "$new"
  _wt_check "$new"; _wt_allow "$old"
  _wt_finish
  if [ -n "$from" ]; then echo "$id: adopted from $(wiki_safe "$from") and confirmed in $(_wt_rel "$WT_KEY")"; else echo "$id: confirmed"; fi
  _wt_report
  [ -n "$from" ] && return 0
  _wt_state_notice "$id"
  # another copy lifted it: a confirmation of a loosening rule needs the user's fresh word (W24)
  # [R1-19 review 5: R1-19b]
  [ -n "$AD_SI" ] && _wt_w24 "$id" "$new"
  return 0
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
  local L="$1" cmd="$2" verb="$3" id="$4" why="$5" by="$6" hits n old new suffix bys sect back from rel rc
  sect="$(_wt_section_of "$L")"
  rel="$(_wt_rel "$WT_KEY")"
  _wt_begin_write
  hits="$(_wt_find_id "$RT/w.0" "$id")" || internal_error "reading the record failed"
  _wt_one_id "$cmd" "$id" "$hits" || { WIKI_EXITING=true; exit 3; }
  if [ -z "$hits" ]; then
    # not in this copy: adopted from another copy of this task, then struck here [R1-19 review 2];
    # struck in a copy already, its struck form is adopted, and that is all [R1-19 review 3]
    _wt_adopt_id "$cmd" "$id" strike; rc=$?
    if [ "$rc" -eq 2 ]; then
      _wt_prelude yes
      _wt_check "$AD_SL"
      _wt_finish
      echo "$id: adopted from $(wiki_safe "$AD_SW") in its struck form into $rel ($(wiki_safe "$AD_SY")); it was struck there already, so nothing else was changed"
      _wt_report
      return 0
    fi
    hits="$(_wt_find_id "$(_wt_cur)" "$id")" || internal_error "reading the record failed"
  fi
  n="$(printf '%s' "$hits" | LC_ALL=C grep -c "^in$WIKI_TAB")"
  if [ "$n" -eq 0 ]; then
    echo "$id: already struck in $rel; nothing written"
    return 0
  fi
  if [ "$cmd" = supersede ]; then
    bys="$(_wt_find_id "$(_wt_cur)" "$by")" || internal_error "reading the record failed"
    if [ -z "$bys" ]; then
      _wt_adopt_id "$cmd" "$by" force
      bys="$(_wt_find_id "$(_wt_cur)" "$by")" || internal_error "reading the record failed"
      _wt_check "$(printf '%s\n' "$bys" | LC_ALL=C sed -n "s/^in$WIKI_TAB//p" | head -1)"
    fi
    _wt_one_id "$cmd" "$by" "$bys" || { WIKI_EXITING=true; exit 3; }
    printf '%s' "$bys" | LC_ALL=C grep -q "^in$WIKI_TAB" ||
      refuse "task supersede: $by is not a decision in force in $(wiki_safe "$rel") (record it first: task decide). Nothing was written."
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
    internal_error "$id is not struck in $rel after the write"
  from="$(_wt_adopted_from "$id")"
  [ -n "$from" ] && from="adopted from $(wiki_safe "$from") and "
  [ "$cmd" = supersede ] && [ -n "$(_wt_adopted_from "$by")" ] && echo "$by: adopted from $(wiki_safe "$(_wt_adopted_from "$by")") into $rel (the decision that supersedes $id)"
  echo "$id: $from$( [ "$cmd" = supersede ] && echo "superseded by $by" || echo "$verb") in $rel"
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
    if [ -n "$id" ] && _wt_id_ok D "$id"; then
      usage_error "task confirm: decisions are confirmed by restating them: task decide \"<text>\" --by user"
    fi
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
  local cmd="$1" id="$2" home="$3" hits n old new rel from
  rel="$(_wt_rel "$WT_KEY")"
  _wt_begin_write
  hits="$(_wt_find_id "$RT/w.0" "$id")" || internal_error "reading the record failed"
  _wt_one_id "$cmd" "$id" "$hits" || { WIKI_EXITING=true; exit 3; }
  if [ -z "$hits" ]; then
    _wt_adopt_id "$cmd" "$id" force
    hits="$(_wt_find_id "$(_wt_cur)" "$id")" || internal_error "reading the record failed"
  fi
  n="$(printf '%s' "$hits" | LC_ALL=C grep -c "^in$WIKI_TAB")"
  if [ "$n" -eq 0 ]; then
    refuse "task $cmd: $id is struck in $(wiki_safe "$rel"); only an entry in force can be $( [ "$cmd" = confirm ] && echo confirmed || echo "given a home"). Nothing was written."
  fi
  old="$(printf '%s\n' "$hits" | LC_ALL=C sed -n "s/^in$WIKI_TAB//p")"
  if [ "$cmd" = confirm ]; then _wt_confirm_line "$id" "$old"; return 0; fi
  from="$(_wt_adopted_from "$id")"
  # the home is the text after the last " → " only when that text is a home; else it is appended
  new="$(WIKI_L="$old" WIKI_H="$home" LC_ALL=C awk -v BINMODE=3 'BEGIN { s = ENVIRON["WIKI_L"]; a = " \342\206\222 "; p = 0; r = ""
    re = "^(task|session|AD-[0-9]+|AD candidate \\(deferred\\)|AD declined \\([0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]\\)|wiki candidate \\(deferred\\)|IMP-[A-Za-z0-9._-]+)$"
    if (match(s, / \(renumbered from [RDQN][0-9]+ on [0-9-]+\)$/)) { r = substr(s, RSTART); s = substr(s, 1, RSTART - 1) }
    for (i = length(s) - 4; i > 0; i--) if (substr(s, i, 5) == a) { p = i; break }
    if (p && substr(s, p + 5) ~ re) s = substr(s, 1, p - 1)
    printf "%s", s a ENVIRON["WIKI_H"] r }')"
  if [ "$new" = "$old" ]; then
    if [ -n "$from" ]; then
      _wt_prelude yes; _wt_check "$old"; _wt_finish
      echo "$id: adopted from $(wiki_safe "$from") into $rel; its home is $home there already"
      _wt_report; return 0
    fi
    echo "$id: its home is $home already; nothing written"; return 0
  fi
  [ "$(printf '%s' "$new" | wc -c | tr -d ' ')" -le 460 ] || refuse "task $cmd: the entry would be too long. Nothing was written."
  _wt_prelude yes
  _wt_step _wt_x_replace "$(_wt_section_of D)" "$old" "$new"
  _wt_check "$new"; _wt_allow "$old"
  _wt_finish
  echo "$id: ${from:+adopted from $(wiki_safe "$from") and given }home $home in $rel"
  _wt_report
  [ -n "$from" ] || _wt_state_notice "$id"
  return 0
}

_wt_checkpoint() {  # <record file>: "<plan> [CHECKPOINT <date>]" of the plan's last checkpoint, else -
  local plan f
  plan="$(_wt_fm_get "$1" plan)"
  case "$plan" in ''|-|/*|*..*) echo -; return 0 ;; esac
  f="$WIKI_ROOT/$plan"
  wiki_regular_file "$f" || { echo -; return 0; }
  WIKI_P="$plan" LC_ALL=C awk -v BINMODE=3 '{ sub(/\r$/, "") }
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
  if [ "$WT_ATTACH" = true ]; then
    WT_CUR="$WT_BRANCH" _wt_has_block "$RT/w.0" || { _wt_legacy_gate "task continue" "$WIKI_TOP" "$WT_BRANCH" "$RT/w.0" "" "$WT_KEY"; WT_DID_ATTACH=true; }
    WT_ATTACH=false
  fi
  _wt_prelude yes
  old="$(WT_CUR="$WT_BRANCH" LC_ALL=C awk -v BINMODE=3 'BEGIN { b = "### " ENVIRON["WT_CUR"] } { sub(/\r$/, "") }
    /^## / { cp = ($0 == "## Continue Point"); inb = 0; next }
    cp && /^### / { inb = ($0 == b); next } cp && inb && /^[ \t]*$/ { inb = 0; next } cp && inb { print }' < "$(_wt_cur)")"
  _wt_step _wt_x_cp "$WT_BRANCH" "$line"
  _wt_check "### $WT_BRANCH"; _wt_check "$line"
  # only the branch's one line may go: a second line in the block (a hand edit, a union merge)
  # stops the write at the guard
  [ -n "$old" ] && _wt_allow "${old%%"$WIKI_NL"*}"
  _wt_finish
  echo "continue point for $(_wt_san_str "$WT_BRANCH") set in $(_wt_rel "$WT_KEY") (checkpoint: $cp)"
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
  if WIKI_P="$p" LC_ALL=C awk -v BINMODE=3 'BEGIN { t = " \302\267 " ENVIRON["WIKI_P"] }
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
  _wiki_abs "$fold" || fold="./$fold"
  WIKI_T="$1" LC_ALL=C awk -v BINMODE=3 -v fold="$fold" 'BEGIN {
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
  _wt_template | WIKI_K="$1" WIKI_T="$2" WIKI_O="$3" WIKI_D="$4" WIKI_U="$5" LC_ALL=C awk -v BINMODE=3 '
    BEGIN { v["<YYYY-MM-DD>-<slug>"] = ENVIRON["WIKI_K"]; v["<title>"] = ENVIRON["WIKI_T"]
            v["<git user.name>"] = ENVIRON["WIKI_O"]; v["<dev-key>"] = ENVIRON["WIKI_D"]; v["<UTC>"] = ENVIRON["WIKI_U"] }
    { s = $0; o = ""
      while (match(s, /<[^<>]*>(-<slug>)?/)) { p = substr(s, RSTART, RLENGTH)
        if (p in v) { o = o substr(s, 1, RSTART - 1) v[p] } else { o = o substr(s, 1, RSTART + RLENGTH - 1) }
        s = substr(s, RSTART + RLENGTH) }
      print o s }'
}

# _wt_legacy_gate <the command, for the messages> <work tree> <branch> <record file | ""> <again: its text with
# --without-legacy-rules, or ""> [<the key of the record written, or that attach brings>]: refuses the first record of a branch begun before task records while its
# ground rules are in no record (header: LEGACY RULES) [A-H1t]
_wt_legacy_gate() {
  local out k p q s a
  [ -f "$WIKI_TOOL_DIR/lib/wiki-task-legacy.sh" ] || return 0
  out="$(_wt_load_module legacy "$1" && _wtl_branch_rules "$2" "$3" "$4")" || internal_error "looking for the ground rules $(wiki_safe "$3") had before task records failed (the message above says why)"
  [ -n "$out" ] || return 0
  s="${out%%"$WIKI_TAB"*}"; out="${out#*"$WIKI_TAB"}"; k="${out%%"$WIKI_TAB"*}"; p="${out#*"$WIKI_TAB"}"
  if [ "$s" = held ]; then
    wiki_notice task-legacy "the ground rules of $(wiki_safe "$p") are in another task's record already, so this record starts without them. If it is the same task, use that record: task list finds it, task attach --task <key> brings it here"
    return 0
  fi
  case "$3" in
    -*|*..*|*[!A-Za-z0-9._/@+-]*) q="--$k $(_wt_q "$(wiki_safe "$p")")"; s="" ;;
    *) q="--branch $3"; s="task import-legacy --branch $3 --decline" ;;
  esac
  # the way into the record chosen already; attach: a proposal needs the record there first, so these two, in this order
  a=""; [ -z "${6:-}" ] || [ -n "$5" ] || a="To add them to $6 itself: task import-legacy $q --key $6 (the same two steps). "
  [ -z "${6:-}" ] || [ -z "$5" ] || a="To add them to $6 itself: $5 --without-legacy-rules (with the same --worktree or --branch), then AT ONCE task import-legacy $q --key $6. "
  [ -z "$5" ] || s="$s${s:+, or }$5 --without-legacy-rules"
  refuse "$1: $(wiki_safe "$3") has ground rules from before task records ($k $(wiki_safe "$p")) that no record holds; a record without them would take them out of force. Import them first: task import-legacy $q shows a proposal, and writes it only when the user confirms it. ${a}${s:+Only when the user says that they do not hold for this task: $s. }Nothing was written."
}

_wt_cmd_new() {
  local raw="" title spec="-" plan="-" from="" except="" key="" copy="" nolegacy=false i a slug owner rel f n
  i=0
  while [ $i -lt ${#WT_ARGS[@]} ]; do
    a="${WT_ARGS[$i]}"
    [ $i -ge $WT_NOPT ] && a="$WT_MARK$a"
    case "$a" in
      --spec|--plan|--from|--except|--key|--copy)
        i=$((i + 1)); [ $i -lt ${#WT_ARGS[@]} ] || usage_error "task new: $a needs a value"
        case "$a" in
          --copy) [ -n "${WT_ARGS[$i]}" ] || usage_error "task new: --copy needs a where"; _wt_secret copy "${WT_ARGS[$i]}"; copy="${WT_ARGS[$i]}" ;;
          --spec) _wt_path_arg spec "$a" "${WT_ARGS[$i]}" ;;
          --plan) _wt_path_arg plan "$a" "${WT_ARGS[$i]}" ;;
          --from) from="${WT_ARGS[$i]}"; _wt_key_ok "$from" || usage_error "task new: --from takes a task key" ;;
          --except) _wt_ids except "$a" "${WT_ARGS[$i]}" ;;
          --key) key="${WT_ARGS[$i]}"; _wt_key_ok "$key" || usage_error "task new: --key takes <YYYY-MM-DD>-<slug> (a-z, 0-9, -)" ;;
        esac ;;
      --without-legacy-rules) nolegacy=true ;;
      --*) usage_error "task new: an unknown option" ;;
      *) [ -z "$raw" ] || usage_error "task new: one title only (quote it)"; raw="${a#"$WT_MARK"}" ;;
    esac
    i=$((i + 1))
  done
  [ -n "$raw" ] || usage_error "task: usage: task new \"<title>\" [--spec P] [--plan P] [--from <key> [--except <ids>] [--copy <where>]] [--key <key>] [--without-legacy-rules]"
  [ -n "$except" ] && [ -z "$from" ] && usage_error "task new: --except goes with --from"
  [ -n "$copy" ] && [ -z "$from" ] && usage_error "task new: --copy goes with --from"
  [ -n "$WT_TASK" ] && usage_error "task new: --task names an existing record; new takes a title (and --key to choose the key)"
  _wt_text title title "$raw" 200
  _wt_need_git
  _wt_me
  [ -n "$WT_ME" ] || refuse "task new: no developer key (sumela.devKey is not set), so the record would have no owner_key. Set it once: choose a key with the user (team key --detect proposes two), then run team key --write <key>; if focus files or task records of that key exist already, it asks you to confirm with the user that they are theirs (team key --write <key> --confirm). Nothing was written."
  printf '%s' "$WT_ME" | LC_ALL=C grep -Eq '^[a-z0-9][a-z0-9-]*$' && [ ${#WT_ME} -le 40 ] ||
    refuse "task new: sumela.devKey is not a key of [a-z0-9-] (at most 40); set it again: choose a key with the user (team key --detect proposes two), then run team key --write <key>; if focus files or task records of that key exist already, it asks you to confirm with the user that they are theirs (team key --write <key> --confirm). Nothing was written."
  _wt_clock; wiki_budgets_load; wiki_rt
  if [ -z "$key" ]; then
    slug="$(_wt_slug "$title")" || internal_error "deriving the slug failed"
    [ -n "$slug" ] || usage_error "task new: the title gives no slug (no Latin letter or digit once ticket IDs are dropped); pass --key <YYYY-MM-DD>-<slug>"
    key="$WT_TODAY-$slug"
  fi
  rel="$(_wt_rel "$key")"
  _wt_branch_state
  [ "$WT_TASKBR" != true ] || [ -n "$from" ] || [ "$nolegacy" = true ] || _wt_legacy_gate "task new" "$WIKI_TOP" "$WT_BRANCH" "" "task new \"<title>\""
  f="$WIKI_DIR/_tasks/$key.md"
  WT_KEY="$key"
  _wt_no_links_here "$key"
  _wt_lock "$key"
  if _wt_taken "$key"; then
    a="$(printf '%s\n' "$WT_SRC" | LC_ALL=C awk -v BINMODE=3 -F '\t' 'NR == 1 { print (NF > 1) ? "in " $1 " " $2 : "in " $0 }')"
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
  [ -n "$from" ] && _wt_carry "$from" "$except" "$copy"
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
    echo "on branch $(_wt_san_str "$WT_BRANCH"): setup memory commit:"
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

# _wt_view_how: how the copy read was chosen, for the messages of attach and new --from
_wt_view_how() {
  case "$WT_VIEW_TIER" in
    0) echo "this checkout's copy" ;;
    5) echo "chosen with --copy" ;;
    1) echo "this checkout has no copy; a live worktree" ;;
    2) echo "this checkout has no copy; a base" ;;
    3) echo "this checkout has no copy; a branch in this branch's history" ;;
    *) echo "this checkout has no copy; an unmerged branch outside this branch's line" ;;
  esac
}
# _wt_choice_check <command> <key> <the command again, with --copy>: a write never picks silently
# between copies that differ [R1-19 review 4]: when this checkout has no copy and none was named with
# --copy, the copies of R-2's scope must agree in their entries (and none be another task's), else
# exit 3 naming them and asking for --copy, on any tier. A tier-4 copy used alone says so in the
# read view's notice. attach does not call it for the move source.
_wt_choice_check() {
  [ "$WT_VIEW_LOCAL" != true ] && [ "$WT_VIEW_TIER" != 5 ] && [ "$WT_VIEW_DIFFERS" = 1 ] || return 0
  refuse "task $1: this checkout has no copy of $2, and the copies differ ($(wiki_safe "$(_wt_view_labels)")); the one that would be used is on $(wiki_safe "$WT_VIEW_LABEL") ($(_wt_view_how | sed 's/^this checkout has no copy; //')). Choose one with --copy <where>, as task show --task $2 --copies names it: $3. Nothing was written."
}

# _wt_carry <key> <except> [<--copy where>]: appends to the record being built every in-force rule
# and decision, open question and note of ONE copy of <key>, chosen as show chooses it (this
# checkout's, else by tier: _wt_tier_pick), or the one --copy names; read per D-b; renumbered, each
# with "(from <key> <ID>)" after its text (before a decision's home) [RT-03][R1-19 review][R1-19
# review 2][R1-19 review 3]. The read view's notices name what the other copies hold; every line
# carried passes _wt_copy_text_ok.
_wt_carry() {
  local src="$1" except="$2" pick="${3:-}" here out l L line a id ids="" vb
  _wt_here_file here "$src"
  WT_VIEW_PICK="$pick" WT_VIEW_TARGET=HEAD
  _wt_view "$src" "$here"
  WT_VIEW_PICK=""
  [ "$WT_VIEW_N" -gt 0 ] || refuse "task new: --from $src: no record $src (looked in this checkout, its worktrees, the bases and every unmerged ref). Nothing was written."
  _wt_choice_check "new --from $src" "$src" "task new \"<title>\" --from $src --copy <where>"
  WT_CARRIED="carried from $src's copy in $(_wt_view_place) ($(_wt_view_how)):"
  out="$(WIKI_X=" $(printf '%s' "$except" | tr -d ',') " WIKI_K="$src" LC_ALL=C awk -v BINMODE=3 '
    BEGIN { x = ENVIRON["WIKI_X"]; key = ENVIRON["WIKI_K"]; arw = " \342\206\222 "
      re = "^(task|session|AD-[0-9]+|AD candidate \\(deferred\\)|AD declined \\([0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]\\)|wiki candidate \\(deferred\\)|IMP-[A-Za-z0-9._-]+)$" }
    /^## / { s = ($0 == "## Task Ground Rules") ? "R" : ($0 == "## Task Decisions") ? "D" : ($0 == "## Open Questions") ? "Q" : ($0 == "## Agent Notes") ? "N" : ""; next }
    s != "" && $0 ~ ("^- " s "[0-9]+ \302\267 ") {
      id = $0; sub(/^- /, "", id); sub(/ .*$/, "", id)
      if (index(x, " " id " ")) { skipped = skipped " " id; next }
      n[s]++; rest = substr($0, length("- " id) + 1); bl = " (from " key " " id ")"
      sub(/ \(renumbered from [RDQN][0-9]+ on [0-9-]+\)$/, "", rest)
      if (s == "D") { p = 0; for (i = length(rest) - 4; i > 0; i--) if (substr(rest, i, 5) == arw) { p = i; break }
                      if (p && substr(rest, p + 5) ~ re) rest = substr(rest, 1, p - 1) bl substr(rest, p); else rest = rest bl }
      else rest = rest bl
      print s "\t" id "\t" "- " s n[s] rest }
    END { m = split(x, ids, " "); for (i = 1; i <= m; i++) if (ids[i] != "-" && ids[i] != "" && index(skipped " ", " " ids[i] " ") == 0) print "?\t" ids[i] "\t" }' < "$RT/view.md")" ||
    internal_error "reading $src failed"
  while IFS= read -r l; do
    [ -n "$l" ] || continue
    L="${l%%"$WIKI_TAB"*}"; l="${l#*"$WIKI_TAB"}"; id="${l%%"$WIKI_TAB"*}"
    if [ "$L" = "?" ]; then refuse "task new: --except $id: $src has no such entry in force (or open). Nothing was written."; fi
    ids="$ids $id"
  done <<EOF
$out
EOF
  _wt_copy_text_ok "new --from $src" "$WT_VIEW_LABEL" "$WT_VIEW_FILE" "$ids"
  # an entry carried in force that another copy of the source holds struck: refused [R1-19 review 4]
  l="$(WIKI_IDS="$ids" LC_ALL=C awk -v BINMODE=3 -F '\t' 'BEGIN { n = split(ENVIRON["WIKI_IDS"], a, " "); for (i = 1; i <= n; i++) w[a[i]] = 1 }
    $1 == "struckelse" && ($2 in w) { print $2 "\t" $3 "\t" $4; exit }' "$RT/v.meta")"
  if [ -n "$l" ]; then
    id="${l%%"$WIKI_TAB"*}"; l="${l#*"$WIKI_TAB"}"
    case "$id" in R*) vb=rule ;; D*) vb=decide ;; Q*) vb=question ;; *) vb=note ;; esac
    refuse "task new: --from $src: $id would be carried in force, but on $(wiki_safe "${l%%"$WIKI_TAB"*}") it is struck ($(wiki_safe "${l#*"$WIKI_TAB"}")). Leave it out with --except $id; if it still holds, record it in the new task with task $vb (add --by user when the user said it). Nothing was written."
  fi
  while IFS= read -r l; do
    [ -n "$l" ] || continue
    L="${l%%"$WIKI_TAB"*}"; l="${l#*"$WIKI_TAB"}"; line="${l#*"$WIKI_TAB"}"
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
  wiki_git worktree list --porcelain | LC_ALL=C awk -v BINMODE=3 '
    /^worktree / { if (p != "") print p "\t" b; p = substr($0, 10); b = "-"; next }
    /^branch / { b = substr($0, 8); next }
    /^bare$/ { p = "" }
    END { if (p != "") print p "\t" b }' > "$RT/wt.tsv"
  [ "${PIPESTATUS[*]}" = "0 0" ] || internal_error "git worktree list failed"      # git's status too, never a list of none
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
  local wtp="" brn="" copy="" nolegacy=false i a tdir tbr ttop line want key rel tfile how src="" swt tracked here
  i=0
  while [ $i -lt ${#WT_ARGS[@]} ]; do
    a="${WT_ARGS[$i]}"
    [ $i -ge $WT_NOPT ] && a="$WT_MARK$a"
    case "$a" in
      --worktree|--branch|--copy)
        i=$((i + 1)); [ $i -lt ${#WT_ARGS[@]} ] && [ -n "${WT_ARGS[$i]}" ] || usage_error "task attach: $a needs a value"
        _wt_secret "${a#--}" "${WT_ARGS[$i]}"
        case "$a" in --worktree) wtp="${WT_ARGS[$i]}" ;; --branch) brn="${WT_ARGS[$i]}" ;; *) copy="${WT_ARGS[$i]}" ;; esac ;;
      --without-legacy-rules) nolegacy=true ;;
      *) usage_error "task attach: an unknown argument (--worktree <path>, --branch <branch>, --copy <where>, --without-legacy-rules, --task <key>)" ;;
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
    want="$(LC_ALL=C awk -v BINMODE=3 -F '\t' -v p="$ttop" '$1 == p { print; exit }' < "$RT/wt.tsv")"
    [ -n "$ttop" ] && [ -n "$want" ] || refuse "task attach: that directory is not a worktree of this repository (git worktree list). Nothing was written."
  elif [ -n "$brn" ]; then
    want="$(LC_ALL=C awk -v BINMODE=3 -F '\t' -v b="refs/heads/$brn" '$2 == b { print; exit }' < "$RT/wt.tsv")"
    [ -n "$want" ] || refuse "task attach: that branch is not checked out in any worktree. Check it out first (git worktree add <path> <branch>), then run task attach --worktree <path>. Nothing was written."
  else
    want="$(LC_ALL=C awk -v BINMODE=3 -F '\t' -v p="$WIKI_TOP" '$1 == p { print; exit }' < "$RT/wt.tsv")"
    [ -n "$want" ] || internal_error "this checkout ($(wiki_safe "$WIKI_TOP")) is missing from git worktree list"
  fi
  tdir="${want%%"$WIKI_TAB"*}"; tbr="${want#*"$WIKI_TAB"}"
  if [ -n "$brn" ] && [ "$tbr" != "refs/heads/$brn" ]; then
    refuse "task attach: the worktree $(_wt_san_str "$tdir") has $(_wt_san_str "${tbr#refs/heads/}") checked out, not the branch given. Nothing was written."
  fi
  [ "$tbr" != - ] || refuse "task attach: the worktree $(_wt_san_str "$tdir") has a detached HEAD; a record attaches to a task branch. Nothing was written."
  tbr="${tbr#refs/heads/}"
  _wt_is_base_branch "$tbr" && refuse "task attach: $(_wt_san_str "$tbr") is a base (bases --show); a record attaches to a task branch. Create one (git worktree add <path> -b <branch>) and attach there. Nothing was written."
  # The record, and from here on its key's lock: every copy is read and written under it.
  if [ -n "$WT_TASK" ]; then key="$WT_TASK"; else _wt_resolve yes; key="$WT_KEY"; fi
  WT_KEY="$key"
  rel="$(_wt_rel "$key")"
  tfile="$tdir/$rel"
  wiki_budgets_load; _wt_clock; wiki_rt
  _wt_lock "$key"
  line="- $WT_NOW $_WT_DOT attached to this branch; next step not recorded yet $_WT_DOT checkpoint: -"
  WT_FILE="$tfile" WT_FILE_TOP="$tdir"
  _wt_no_links_here "$key"
  if [ -e "$tfile" ] || [ -L "$tfile" ]; then
    # the target has its own copy: it gains this branch's block, nothing else
    WT_BRANCH="$tbr"
    _wt_begin_write
    if WT_CUR="$tbr" _wt_has_block "$RT/w.0"; then
      echo "$key: already attached to $(_wt_san_str "$tbr") in $(_wt_san_str "$tdir"); nothing written. Setup memory commit, if it is not committed yet:"
    else
      [ "$nolegacy" = true ] || _wt_legacy_gate "task attach" "$tdir" "$tbr" "$RT/w.0" "task attach --task $key" "$key"
      _wt_step _wt_x_cp "$tbr" "$line"
      _wt_check "### $tbr"; _wt_check "$line"
      _wt_finish
      echo "$key: attached to $(_wt_san_str "$tbr") in $(_wt_san_str "$tdir") (its own copy kept). Setup memory commit:"
    fi
  else
    # ONE copy goes there, never a union: this checkout's when it has one, else the newest of R-2's
    # scope; the read view's notices name what the other copies hold [R1-19 review 2]
    _wt_here_file here "$key"
    WT_VIEW_PICK="$copy" WT_VIEW_TARGET="refs/heads/$tbr"
    _wt_view "$key" "$here"
    WT_VIEW_PICK=""
    [ "$WT_VIEW_N" -gt 0 ] || refuse "task attach: no record $key (looked in this checkout, its worktrees, the bases and every unmerged ref). Nothing was written."
    how="copied from $(_wt_view_place) ($(_wt_view_how))"
    WT_STEP=0 WT_CHECKS="" WT_ALLOWS=""
    rm -f -- "$RT/w.raw"
    cp -- "$WT_VIEW_FILE" "$RT/w.0" || internal_error "cannot stage the copy"
    # the move source (an untracked record with no block in another worktree) is never ambiguous;
    # any other copy is taken without --copy only when the copies agree [R1-19 review 4]
    tracked=x
    if [ "$WT_VIEW_KIND" = worktree ]; then
      swt="${WT_VIEW_WHERE%/"$rel"}"
      if [ "$swt" != "$WT_VIEW_WHERE" ] && [ "$swt" != "$tdir" ] && WT_CUR="" _wt_blocks0 "$WT_VIEW_WHERE"; then
        tracked="$(_wt_git_in "$swt" ls-files -- "$rel")" || internal_error "git ls-files failed in $(wiki_safe "$swt") (is the record tracked there?)"
      fi
    fi
    [ -z "$tracked" ] || _wt_choice_check attach "$key" "task attach --task $key --copy <where> (and --worktree or --branch as before)"
    if [ "$WT_VIEW_KIND" = worktree ]; then
      if [ -z "$tracked" ]; then
        if :; then
          # move: the source as it is now, read under the lock, is what is written
          src="$WT_VIEW_WHERE"
          _wt_no_links "$swt" "$rel"
          cp -p -- "$src" "$RT/src.raw" || internal_error "cannot read $(wiki_safe "$src")"
          [ "$(LC_ALL=C tr -cd '\000' < "$RT/src.raw" | wc -c | tr -d ' ')" -eq 0 ] ||
            internal_error "$(wiki_safe "$src") holds a NUL byte; moving it would change it, so nothing was written: remove it by hand"
          strip_cr "$RT/src.raw" > "$RT/w.0" || internal_error "cannot read $(wiki_safe "$src")"
          how="moved from $src"
        fi
      fi
    fi
    _wt_copy_text_ok attach "$WT_VIEW_LABEL" "$RT/w.0"
    [ "$nolegacy" = true ] || _wt_legacy_gate "task attach" "$tdir" "$tbr" "$RT/w.0" "task attach --task $key" "$key"
    while IFS= read -r a; do [ -n "$a" ] && _wt_check "$a"; done < "$RT/w.0"
    if ! WT_CUR="$tbr" _wt_has_block "$RT/w.0"; then
      _wt_step _wt_x_cp "$tbr" "$line"
      _wt_check "### $tbr"; _wt_check "$line"
    fi
    # every check passed: the directory now, then the file
    mkdir -p -- "${tfile%/*}" || internal_error "cannot create $(wiki_safe "${tfile%/*}")"
    _wt_no_links_here "$key"
    _wt_finish
    if [ -n "$src" ]; then
      cmp -s -- "$src" "$RT/src.raw" ||
        internal_error "$(wiki_safe "$src") changed while it was moved; it was kept, and $(wiki_safe "$tfile") holds what it held before (compare the two, then remove one)"
      rm -f -- "$src" && [ ! -e "$src" ] ||
        internal_error "$(wiki_safe "$tfile") is written, but $(wiki_safe "$src") could not be removed; remove it by hand (the record is now in the worktree)"
    fi
    echo "$key: attached to $(_wt_san_str "$tbr") in $(_wt_san_str "$tdir") ($(_wt_san_str "$how")). Setup memory commit:"
  fi
  echo "  git -C $(_wt_q "$tdir") add -- $(_wt_q "$rel") && git -C $(_wt_q "$tdir") commit -m $(_wt_q "docs(memory): attach $key") -- $(_wt_q "$rel")"
  # EARLY VISIBILITY (lib/wiki-team.sh, R1-20): with git config sumela.pushOnAttach offer, printed
  # last, an offer to push the branch and the exact command; nothing is pushed (the tool never
  # touches the network: the agent asks the user, then runs it). Sourcing lib/wiki-team.sh leaves
  # this file's state as it is (it sources this file only when wiki_task_main is not defined).
  # It runs in a subshell: nothing it does (an internal error included) can change attach's exit
  # code or what attach printed; a failure is one line on stderr.
  if [ -f "$WIKI_TOOL_DIR/lib/wiki-team.sh" ]; then
    ( . "$WIKI_TOOL_DIR/lib/wiki-team.sh" && wiki_team_push_offer "$tdir" "$tbr" "$key" ) ||
      wiki_err "task attach: the push offer (sumela.pushOnAttach) failed (above); $key is attached all the same"
  fi
  return 0
}
_wt_blocks0() {  # <file>: 0 when its Continue Point has no block
  ! LC_ALL=C awk -v BINMODE=3 '{ sub(/\r$/, "") } /^## / { cp = ($0 == "## Continue Point"); next } cp && /^### / { f = 1; exit } END { exit !f }' < "$1"
}

# --- show and list -----------------------------------------------------------------------------

# The show renderer: one record's text on stdin, the mode and the names in the environment; every
# line and name through san() [R1-19 review 3]. WT_SRC: the copy read when this checkout has none
# ("" when it has one), WT_SRCT4 (1: on an unmerged branch outside this branch's line), WT_DIFFN,
# WT_DIFFON (where, as the notices name them), WT_DIFFAT (each where, tab-separated): what --payload,
# --rules, --handoff-block, --json and the default mode say about the other copies.
_WT_AWK_SHOW='
function jstr(s,   o, i, c) { o = ""; for (i = 1; i <= length(s); i++) { c = substr(s, i, 1)
    if (c == "\\") o = o "\\\\"; else if (c == "\"") o = o "\\\""; else if (c < " ") o = o sprintf("%cu%04x", 92, index(ctl, c)); else o = o c }
  return "\"" o "\"" }
function jarr(a, n,   o, i) { o = "["; for (i = 1; i <= n; i++) o = o (i > 1 ? ", " : "") jstr(a[i]); return o "]" }
function idof(s,   t) { t = s; sub(/^- (~~)?/, "", t); sub(/[ ~].*$/, "", t); return t }
BEGIN { D = "\302\267"; mode = ENVIRON["WT_MODE"]; key = ENVIRON["WT_KEY"]; rel = san(u8fix(ENVIRON["WT_RELP"])); abs = san(u8fix(ENVIRON["WT_ABS"]))
  tool = san(u8fix(ENVIRON["WT_TOOLP"])); cut = ENVIRON["WT_CUTOFF"]; upd = san(u8fix(ENVIRON["WT_UPD"]))
  for (i = 1; i < 32; i++) ctl = ctl sprintf("%c", i)
  src = ENVIRON["WT_SRC"]; t4 = (ENVIRON["WT_SRCT4"] != ""); dn = ENVIRON["WT_DIFFN"] + 0; don = ENVIRON["WT_DIFFON"]
  ndat = (ENVIRON["WT_DIFFAT"] == "") ? 0 : split(ENVIRON["WT_DIFFAT"], dat, "\t")
  pk = (ENVIRON["WT_SRCPICK"] != ""); df = (ENVIRON["WT_SRCDIFF"] != "")
  srcv = (src == "") ? "this checkout" : pk ? src " (chosen with --copy)" : src " (this checkout has no copy" (t4 ? "; an unmerged branch outside this branch'"'"'s line" : "") (df ? "; copies differ \342\200\224 choose with --copy" : "") ")"
  copv = (dn == 0) ? "None" : dn " difference" (dn == 1 ? "" : "s") " on " don " \342\200\224 task show --task " key " --copies"
  tl = (src == "") ? "" : "source " srcv
  if (dn > 0) tl = tl (tl == "" ? "" : "; ") copv
  if (tl != "") tl = "(copies: " tl ")" }
NR == 1 && sub(/^\357\273\277/, "") && /^\r?$/ { next }
{ sub(/\r$/, ""); $0 = san($0) }
++ln == 1 && $0 == "---" { fm = 1; next }
fm { if ($0 == "---") { fm = 0; next }
     k = $0; sub(/:.*$/, "", k); v = $0; if (index(v, ":")) sub(/^[^:]*:[ \t]*/, "", v); else v = ""; sub(/[ \t]+$/, "", v)
     if (!(k in f)) f[k] = v; next }
/^## / { sec = $0; next }
sec == "## Task Ground Rules" && /^- R[0-9]+ \302\267 / { ri[++nri] = $0; rid[nri] = idof($0); if (!isusers($0)) un[++nun] = idof($0); next }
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
    if (tl != "") print tl
    exit }
  if (mode == "decisions") { lines(di, ndi, nonerel); print "superseded: " nsup + 0; if (tl != "") print tl; exit }
  if (mode == "handoff") { print "### Task Ground Rules \342\200\224 in force for this task (from " rel ")"; mlines(ri, nri, "None."); for (i = 1; i <= nrr; i++) print rr[i]
    if (tl != "") print tl
    exit }
  if (mode == "payload") {
    print "TASK_KEY: " key; print "TASK_RECORD: " abs; print "TASK_TOOL: " tool
    if (nri == 0) print "TASK_GROUND_RULES: " noneabs; else { print "TASK_GROUND_RULES:"; for (i = 1; i <= nri; i++) print mark(ri[i]) }
    if (ndi == 0) print "TASK_DECISIONS: " noneabs; else { print "TASK_DECISIONS:"; for (i = 1; i <= ndi; i++) print di[i] }
    print "TASK_SOURCE: " srcv; print "TASK_COPIES: " copv
    exit }
  if (mode == "open") {
    print "Task Ground Rules (in force):"; mlines(ri, nri, "None.")
    print "Task Decisions (in force):"; lines(di, ndi, "None.")
    print "Open Questions:"; lines(qi, nqi, "None.")
    print "Agent Notes:"; lines(ni, nni, "None.")
    if (tl != "") print tl
    exit }
  if (mode == "json") {
    print "{"
    print "  \"key\": " jstr(key) ","; print "  \"record\": " jstr(abs) ","
    print "  \"title\": " jstr(f["title"]) ","; print "  \"owner\": " jstr(f["owner"]) ","; print "  \"owner_key\": " jstr(f["owner_key"]) ","
    print "  \"status\": " jstr(f["status"]) ","; print "  \"created\": " jstr(f["created"]) ","; print "  \"updated\": " jstr(upd) ","
    print "  \"spec\": " jstr(f["spec"]) ","; print "  \"plan\": " jstr(f["plan"]) ","
    print "  \"branches\": " jarr(br, nbr) ","; print "  \"rules\": " jarr(rid, nri) ","; print "  \"unconfirmed\": " jarr(un, nun) ","
    print "  \"lifted\": " jarr(lid, nrs) ","; print "  \"decisions\": " jarr(did, ndi) ","; print "  \"superseded\": " jarr(sup, nsup) ","
    print "  \"questions\": " jarr(qid, nqi) ","
    print "  \"source\": " jstr(src == "" ? "this checkout" : src) ","; print "  \"source_outside_line\": " (t4 ? "true" : "false") ","
    print "  \"copy_differences\": " dn ","; print "  \"copy_differences_on\": " jarr(dat, ndat) ","
    print "  \"notes\": " jarr(nid, nni)
    print "}"; exit }
  print "task " key " " D " " (f["status"] == "" ? "-" : f["status"]) " " D " owner_key " (f["owner_key"] == "" ? "-" : f["owner_key"]) " " D " updated " upd
  print "record: " abs
  print "title: " f["title"]
  print "spec: " (f["spec"] == "" ? "-" : f["spec"]) " " D " plan: " (f["plan"] == "" ? "-" : f["plan"])
  print "Task Ground Rules (in force):"; mlines(ri, nri, "None.")
  print "Task Decisions (in force; " nsup + 0 " superseded):"; lines(di, ndi, "None.")
  print "Open Questions:"; lines(qi, nqi, "None.")
  print "Continue Point:"; lines(cp, ncp, "None.")
  if (tl != "") print tl
}'

# _wt_view_src: after _wt_view, sets WT_SRC (the copy read, "" when it is this checkout's), WT_SRCT4
# (1 when it is on an unmerged branch outside this branch's line), WT_SRCPICK (1: chosen with
# --copy), WT_SRCDIFF (1: the copies differ in their entries), WT_DIFFON (the copies with a
# difference, two named, then "and <n> more") and WT_DIFFAT (each, tab-separated), from $RT/v.meta
_wt_view_src() {
  WT_SRC="" WT_SRCT4="" WT_SRCPICK="" WT_SRCDIFF=""
  [ "$WT_VIEW_LOCAL" = true ] || WT_SRC="$WT_VIEW_LABEL"
  [ "$WT_VIEW_TIER" = 4 ] && WT_SRCT4=1
  [ "$WT_VIEW_TIER" = 5 ] && WT_SRCPICK=1
  [ "$WT_VIEW_DIFFERS" = 1 ] && WT_SRCDIFF=1
  WT_DIFFAT="$(LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 == "diffat" { o = o (o == "" ? "" : "\t") substr($0, 8) } END { printf "%s", o }' "$RT/v.meta")"
  WT_DIFFON="$(LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 == "diffat" { n++; if (n <= 2) o = o (o == "" ? "" : ", ") substr($0, 8) } END { if (n > 2) o = o " and " (n - 2) " more"; printf "%s", o }' "$RT/v.meta")"
}

_wt_tool_path() {  # the main checkout's sumela-wiki.sh, else this one's
  local main t
  main="$(wiki_git worktree list --porcelain | LC_ALL=C awk -v BINMODE=3 '/^worktree / { p = substr($0, 10); getline; if ($0 != "bare") { print p }; exit }')" || main=""
  t="$main/${WIKI_PREFIX}.sumela/skills/using-second-brain/scripts/sumela-wiki.sh"
  if [ -n "$main" ] && wiki_regular_file "$t"; then printf '%s' "$t"; else printf '%s' "$WIKI_TOOL_DIR/sumela-wiki.sh"; fi
}

_wt_cmd_show() {
  local mode=default a i file abs rec cap rel copy=""
  i=0
  while [ $i -lt ${#WT_ARGS[@]} ]; do
    a="${WT_ARGS[$i]}"
    [ $i -ge $WT_NOPT ] && a="$WT_MARK$a"
    case "$a" in
      --rules|--decisions|--open-items|--handoff-block|--payload|--json|--copies)
        [ "$mode" = default ] || usage_error "task show: one of --rules, --decisions, --open-items, --handoff-block, --payload, --json, --copies"
        mode="${a#--}"; case "$mode" in open-items) mode=open ;; handoff-block) mode=handoff ;; esac ;;
      --copy)
        i=$((i + 1)); [ $i -lt ${#WT_ARGS[@]} ] && [ -n "${WT_ARGS[$i]}" ] || usage_error "task show: --copy needs a where"
        [ -z "$copy" ] || usage_error "task show: --copy is given twice"
        copy="${WT_ARGS[$i]}" ;;
      *) usage_error "task show: an unknown argument (--rules, --decisions, --open-items, --handoff-block, --payload, --json, --copies, --copy <where>, --task <key>)" ;;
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
  WT_VIEW_COPIES=""; [ "$mode" = copies ] && WT_VIEW_COPIES=1
  WT_VIEW_PICK="$copy" WT_VIEW_TARGET=HEAD
  _wt_view "$WT_KEY" "$file"
  [ "$WT_VIEW_N" -gt 0 ] || refuse "task show: no record $WT_KEY (looked in this checkout, its worktrees, the bases and every unmerged ref)"
  rel="$(_wt_rel "$WT_KEY")"
  wiki_budget rec wiki-record task
  cap=$((rec + 4000))
  if [ "$mode" = copies ]; then cap_section "$RT/view.copies" "$cap" "read $rel"; return 0; fi
  if [ "$WT_VIEW_LOCAL" = true ]; then abs="$(_wt_abs "$WT_KEY")"
  elif [ "$WT_VIEW_KIND" = worktree ]; then abs="$WT_VIEW_WHERE"
  else abs="$WT_VIEW_WHERE:$rel"; fi
  _wt_view_src
  WT_MODE="$mode" WT_KEY="$WT_KEY" WT_RELP="$rel" WT_ABS="$abs" WT_TOOLP="$(_wt_tool_path)" \
    WT_CUTOFF="$(_wt_days_ago 7)" WT_UPD="$WT_VIEW_UPD" WT_SRC="$WT_SRC" WT_SRCT4="$WT_SRCT4" WT_DIFFN="$WT_VIEW_DIFFN" \
    WT_SRCPICK="$WT_SRCPICK" WT_SRCDIFF="$WT_SRCDIFF" \
    WT_DIFFON="$WT_DIFFON" WT_DIFFAT="$WT_DIFFAT" LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN$_WT_AWK_MARK$_WT_AWK_SHOW" < "$RT/view.md" > "$RT/show.out" ||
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
    refuse "task list --mine: sumela.devKey is not set, so no record counts as yours: choose a key with the user (team key --detect proposes two), then run team key --write <key>; if focus files or task records of that key exist already, it asks you to confirm with the user that they are theirs (team key --write <key> --confirm)"
  fi
  wiki_candidate_refs_load || internal_error "cannot list the candidate refs (git's message is above)"
  _wt_visible > "$RT/list.out" || internal_error "listing the task records failed"
  wiki_budget rec wiki-record task
  WIKI_ME="$WT_ME" LC_ALL=C awk -v BINMODE=3 -F '\t' -v mine="$mine" -v st="$status" -v skip="$skip" -v cap="$rec" -v dot="$_WT_DOT" \
    -v hint="task list$( [ "$mine" = true ] && echo " --mine")${status:+ --status $status}" "$_WT_AWK_U8$_WT_AWK_SAN"'
    BEGIN { me = ENVIRON["WIKI_ME"] }
    mine == "true" && $4 != me { next }
    st != "" && $3 != st { next }
    { if (++seen <= skip + 0) next
      l[++n] = san(u8fix($2 " " dot " " $3 " " dot " " $4 " " dot " " $5 " " dot " " $6 " " dot " " $10 " " dot " " $9)) }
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
  WIKI_W="$WIKI_TOP_REL/_tasks/" WIKI_RT="$RT" LC_ALL=C awk -v BINMODE=3 '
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
  trees="$(printf '%s\n' "$refs" | LC_ALL=C awk -v BINMODE=3 '$0 != "" { printf "%s^{tree} ", $0 }')"
  # shellcheck disable=SC2086
  trees="$(wiki_git rev-parse $trees)" || { wiki_err "git rev-parse failed (the candidate refs' trees)"; return 1; }
  WIKI_R="$refs" WIKI_T="$trees" LC_ALL=C awk -v BINMODE=3 'BEGIN { n = split(ENVIRON["WIKI_R"], r, "\n"); split(ENVIRON["WIKI_T"], t, "\n")
    for (i = 1; i <= n; i++) if (r[i] != "") print r[i] "\t" t[i] }' > "$RT/vis.reftree" || return 1
  case "$(LC_ALL=C sed -n 1p "$RT/vis.reftree" | cut -f2)" in
    ????????????????????????????????????????????????????????????????) e=6ef19b41225c5369f1c104d45d8d85efa9b057b53b14b4b9b939dd74decc5321 ;;
    *) e=4b825dc642cb6eb9a060e54bf8d69288fbee4904 ;;
  esac
  # the first tree against the empty tree, every other one against the first: an entry it shares with
  # the first is a (name, blob) the first gave already, so only what differs is listed
  LC_ALL=C cut -f2 "$RT/vis.reftree" | LC_ALL=C awk -v BINMODE=3 -v e="$e" '$0 != "" && !s[$0]++ { if (f == "") { f = $0; print e " " $0 } else print f " " $0 }' > "$RT/vis.din" ||
    { wiki_err "reading the candidate refs' trees failed"; return 1; }
  wiki_git diff-tree --stdin -r --raw --no-relative -- "$WIKI_TOP_REL/_tasks/" < "$RT/vis.din" > "$RT/vis.dt" ||
    { wiki_err "git diff-tree failed (the candidate refs' records)"; return 1; }
  WIKI_W="$WIKI_TOP_REL/_tasks/" LC_ALL=C awk -v BINMODE=3 '
    /^[0-9a-f]+ [0-9a-f]+$/ { split($0, h, " "); t = h[2]; next }
    substr($0, 1, 1) != ":" { next }
    { tab = index($0, "\t"); p = substr($0, tab + 1); w = ENVIRON["WIKI_W"]
      if (index(p, w) != 1) next; nm = substr(p, length(w) + 1); if (index(nm, "/")) next
      split(substr($0, 1, tab - 1), m, " "); if (m[2] != "100644" && m[2] != "100755") next
      print t "\t" m[4] "\t" nm }' < "$RT/vis.dt" > "$RT/vis.tb" || return 1
  LC_ALL=C cut -f2 "$RT/vis.tb" >> "$RT/vis.need" || return 1
  LC_ALL=C awk -v BINMODE=3 -F '\t' 'FILENAME == ARGV[1] { n = ++c[$1]; b[$1, n] = $2; nm[$1, n] = $3; next }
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
      LC_ALL=C awk -v BINMODE=3 '!s[$0]++' < "$RT/vis.need" > "$RT/vis.uniq" || return 1
      wiki_git cat-file --batch='%(objectname) %(objecttype) %(objectsize)' < "$RT/vis.uniq" > "$RT/vis.cf" || return 1
      LC_ALL=C tr '\000' '\001' < "$RT/vis.cf" > "$RT/vis.raw" || return 1
    fi
  fi
  # number the sources: key-shaped names only, a (name, blob) once, a file read only when it is a
  # regular file (not a link)
  WIKI_RT="$RT" LC_ALL=C awk -v BINMODE=3 -F '\t' -v OFS='\t' '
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
  LC_ALL=C awk -v BINMODE=3 -F '\t' -v OFS='\t' "$_WIKI_AWK_CUT"'
    FILENAME == ARGV[1] { w[$1] = $2; key[$1] = $3; next }
    { n = $1; k = key[n]
      if (!(k in best) || $11 > up[k]) { best[k] = n; up[k] = $11; row[k] = $0; wh[k] = w[n] } }
    END { for (k in best) { split(row[k], c, "\t")
            print best[k], k, c[3], c[4], c[5], c[6], c[7], c[8], wiki_cut(c[9], 80), wh[k], c[11] } }' \
    "$RT/vis.where" "$RT/vis.fields" | LC_ALL=C sort -t "$WIKI_TAB" -k11,11r -k2,2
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
