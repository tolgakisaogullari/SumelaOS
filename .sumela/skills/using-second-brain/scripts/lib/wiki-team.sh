# shellcheck shell=bash
# -----------------------------------------------------------------------------
# lib/wiki-team.sh - sumela-wiki.sh team (R1-20): the team view and the developers' focus files
# [D-U3], option (ii') of DEC-2 [RT-04]: per-task state lives in each developer's own task records
# (lib/wiki-task.sh, the contract of record for their format, derived updated, the read view, locks
# and text safety); the only team files are the focus files, one per developer AND BRANCH, so no
# two branches ever write one file and no merge order can conflict; the team view is derived at
# read time and nothing derived is stored (no task blocks, no tombstones, no team rebuild).
# Sourced by the dispatcher. Twin: lib/wiki-team.ps1 (show in full, byte for byte; key and focus
# run this file through Git Bash). Keep it bash 3.2 compatible; every awk, sed, sort or cut that
# compares or cuts text runs under LC_ALL=C.
#
# THE FOCUS FILE. <wiki>/_team/<dev-key>/<branch slug>.md, at most the wiki-record focus budget
# (600 B), written only from a checkout of that branch. Its text comes from
# docs/second-brain/template/wiki/team-member.md.template, which this file also carries
# (_wtm_template; tests/test_wiki_team.sh holds the two equal), so a missing or edited template in
# an install cannot change what is written; its one comment line (<!-- ... -->, the privacy note
# below) is for the template's reader and is not written:
#     ---
#     type: team-member
#     developer_key: <dev-key>
#     branch: <the branch's name>
#     ---
#
#     ## Focus
#     - <focus line>                (one or two lines, each at most 200 B)
#     - <second focus line>
#     updated: <UTC>                (the stamp of the team focus that wrote them)
#   <branch slug>: the branch's name ASCII-lowercased, each run of characters outside [a-z0-9] as
#   one "-", "-" trimmed at both ends, at most 40 characters, then "-" and the first 8 hex digits
#   of sha256("sumela-branch:" + the branch's name as git spells it): two branches whose names
#   fold alike (feat/a, feat-a, Feat/A) get two files. A detached HEAD and a base checkout have no
#   slug and no file. A reader takes the frontmatter's first developer_key and branch, the first
#   two "- " lines of ## Focus and its first "updated:" line (YYYY-MM-DDTHH:MM:SSZ, else none). A
#   file whose developer_key is not its directory's key is malformed: the view leaves it out with a
#   notice, and it never blocks a write.
#
# COMMANDS (the global -C <dir> goes before `team`; "--" ends the options).
#   key --detect
#       Proposes two keys from git config user.email and writes nothing: (a) the address's local
#       part (the text before its last "@", outer spaces dropped), ASCII-lowercased, each run of
#       characters outside [a-z0-9] as one "-", "-" trimmed, at most 40 characters; (b) the first 8
#       hex digits of sha256("sumela-dev-key:" + the address, outer spaces dropped and ASCII-
#       lowercased). The hash does not show the address, but the prefix is public: anyone holding a
#       candidate address can hash it and confirm it, so it hides the address from readers of the
#       files, not from someone who has a list of addresses (in a public repository the commits'
#       author addresses are usually readable anyway). The output says both. The address itself is
#       never printed. No user.email: exit 3.
#   key --write <key> [--confirm]
#       <key>: [a-z0-9-], a letter or digit first, at most 40 (else exit 2). Sets git config --local
#       sumela.devKey and reads it back. --confirm also CLAIMS it for this clone (sumela.devKey
#       Claimed, below). Without --confirm it looks for evidence of the key (CLAIMS): none, and it
#       claims the key PROVISIONALLY (sumela.devKeyClaimed "provisional:<key>"), so the developer's
#       own task records, written next, never count against them, and says to fetch first if
#       teammates may use the key; the first focus write here looks at the focus files again (a
#       fetch since may have brought some) and then makes the claim final, or prints the guide;
#       some evidence, and it sets the key and prints the guide: the first focus write here will
#       ask for --confirm. Run again while the claim is provisional for that key, it looks at the
#       focus files only (as the first focus write does) and says the claim stays provisional, or
#       prints the guide. A --confirm claim is final at once.
#   focus "<text>" ["<second line>"]
#       Only on the developer's request (an agent never sets a focus on its own). Each text: one
#       line of plain text, checked as lib/wiki-task.sh checks a record's text (TEXT SAFETY): a
#       control character, bytes that are not UTF-8, an invisible character or a secret shape
#       refuses the run (exit 3, the text never printed); outer spaces trimmed and runs of spaces as
#       one; empty, or more than 200 B: exit 2. Needs sumela.devKey (exit 3 naming team key
#       --detect) and the claim (CLAIMS). On a task branch (lib/wiki-task.sh: a branch that is not a
#       base, in a clone that has a base) it writes this checkout's _team/<key>/<slug>.md and
#       nothing else, under the developer's lock <git common dir>/sumela-locks/team-<key>.lock
#       (R1-19's lock: owner file, stale rules, 5 s wait, then exit 3), with no symbolic link on its
#       path, through a temporary file renamed after the compare-and-swap, then read back. The
#       branch's name must pass the text checks too (it is recorded). The whole file stays within
#       the focus budget (else exit 3). The same lines already there: "focus unchanged". Then the
#       memory commit is printed:
#         git -C <top> add -- <path> && git -C <top> commit -m "docs(memory): focus <key>" -- <path>
#       A pending line (below) is dropped, and said so: the new focus supersedes it.
#       On a base checkout, a detached HEAD or in a clone without a base it writes no file: under
#       the same lock it keeps the lines, the key and the stamp in the developer's state directory
#       (scripts/lib/sumela-state.sh, shared by the main checkout and every linked worktree), file
#       team-focus-pending (0600), and says that the next memory commit on a task branch takes it.
#   focus --flush
#       THE HAND-OFF of a pending line: on a task branch, writes the pending lines with their own
#       stamp into this branch's file as team focus would (the same checks, claim, lock and memory
#       commit line); then, still under the lock, removes the pending file only if it still holds
#       what was read (a line kept meanwhile stays, and that is said). Nothing pending: "nothing
#       pending", exit 0. Not on a task branch: exit 3, it stays. A pending line kept for another
#       key, one whose stamp is not a stamp or lies past now plus a day, or one that fails the text
#       checks again (the state file was edited), exits 3 and stays. This branch's file newer than
#       the pending line wins: the pending file is removed, nothing written. Who calls it: the
#       next team focus on a task branch supersedes the line; the memory-commit flows (R1-25's
#       handoff commit, R1-26's close-out commit unless the task is complete or discarded, when it
#       runs --clear) run team focus --flush before their memory commit, where exit 3 is not fatal (the line stays pending); the digest (R1-21) names a
#       pending line among its notices.
#   focus --clear [--branch <branch>]
#       On a task branch, under the lock: removes this branch's focus file (R1-26's close-out,
#       finishing-a-development-branch Step 4b, runs it), and with it the developer's files a
#       renamed or deleted branch of THIS branch's own work left in this checkout (_wtm_orphans:
#       only one this branch added since it left its base, never one a base holds), naming each,
#       and prints the memory commit when git tracks them; nothing there: "nothing to clear".
#       With --branch it removes this checkout's copy of the developer's own file of that branch, and no
#       other, for a branch that is finished while the memory commit is made on another one (a docs-only or a
#       follow-up branch) [A-M2t]. A file whose frontmatter names another developer_key or branch: exit 3.
#   show [--all] [--mine | --section]
#       THE TEAM VIEW (below). Read-only (its caches aside). Not in a git work tree, no base, or a
#       wiki outside the install's work tree: exit 3. --mine needs sumela.devKey (exit 3).
#
# CLAIMS [RT-18]. A key names one developer; this clone writes focus files under its key only once
# it has claimed it: git config --local sumela.devKeyClaimed <key>. Threat model: (T1) two
# developers with one key by accident (the same local part at two domains, a copied configuration)
# would write files under one directory and read each other's records as "mine"; (T2) a
# collaborator using a teammate's key on purpose: anyone who can push can write any file by hand,
# so the tool guides, never authenticates, and lint W20 (R1-22) reports foreign edits; (T3)
# privacy: nothing about a person is read or published (no author address is read at all); (T4) a
# pusher to a feeding remote can force a one-time confirmation (a planted file of your key makes
# your next write ask for --confirm), never a permanent refusal; a push anywhere else changes
# nothing. Rule: when sumela.devKeyClaimed is not the key, team focus and --flush look for evidence
# that the key is in use, in the sources the view reads and this clone's own: well-formed focus
# files of the key (developer_key = <key>) in every worktree, on the bases, on the feeding
# remotes' refs the view considers (THE TEAM VIEW: Sources; all of them, not only the window's)
# and on every local branch; and task records on the bases whose owner_key is the key (the bases'
# rows, so a key whose focus files were cleared still counts). None: this first write claims the
# key, and says so ("none found in this clone's bases, fetched branches and worktrees; fetch first
# if teammates may use this key": what a clone has not fetched it cannot see); after a
# provisional claim of team key --write, the focus files only are looked at again; some: exit 3,
# naming where, with the guide: "Ask the user whether they are theirs (another clone of theirs, a
# squash merge): --confirm states that the key is the user's. If they are: team key --write <key>
# --confirm; if not, choose another key with the user (team key --detect)". A malformed file
# (another developer_key) is no evidence and never blocks.
#
# PRIVACY OF BRANCH NAMES. A focus file records its branch's name (branch:) and its file name
# carries the folded name; once committed and merged, both stay in the base's history for good,
# also after the branch is deleted and after team focus --clear. A branch name that holds a ticket
# ID, a customer's name or anything else not for every reader of the repository is published so:
# name such branches neutrally before setting a focus on them.
#
# THE TEAM VIEW (show; digest section 6 and digest --team, R1-21). UNAUTHENTICATED: it shows what
# whoever can push to the remotes below wrote; the header says so and names them.
#   Sources [RT-21][RU-I12]:
#     - the bases (bases --show): every record <wiki>/_tasks/<key>.md and focus file
#       <wiki>/_team/<dev-key>/<slug>.md in each base's tree (a regular file; a link is no copy),
#       listed by one diff-tree --stdin and read by one cat-file --batch, cached (below);
#     - pushed refs: refs/remotes/<remote>/* of the remotes the bases live on (origin when a base
#       is origin/main), merged into no base, committed within 14 days and not after tomorrow (a
#       ref dated later is left out, with a notice, so it cannot crowd the window), newest first;
#       of those, the 8 newest (--all: 20) that changed _tasks/ or _team/. Another remote only when
#       git config sumela.teamRemotes names it (space-separated, any scope); refs named like pull or
#       merge requests (<remote>/pr/..., pull/..., mr/..., merge-requests/...) only with git config
#       sumela.teamPullRefs true;
#     - for the reader's own records (owner_key = sumela.devKey) and focus files only: every local
#       branch merged into no base, every worktree's files (uncommitted work included), and the
#       pending focus line.
#     The refs come from one pre-filtered for-each-ref (one --no-merged per base). From a ref only
#     the files its own commits changed are read: one git log --stdin --source over the refs (the
#     pushed first) with ^<base> for every base, path-limited to _tasks/ and _team/ (the merge-base
#     rule of git diff <base>...<ref>, for every ref at once); one diff-tree --stdin of those refs'
#     trees against the first base's gives the blobs (equal to the base's: the base's copy; a
#     deletion or a link: no copy); one cat-file --batch-check gives their sizes and one cat-file
#     --batch reads the rest. A blob over 262,144 B is left out with a notice. Worktree files come
#     from one find over the worktrees' _tasks/ and _team/<key>/ with stat, through a stat cache:
#     (path, size, mtime) -> (blob, holds the key), entries not trusted within a second of being
#     written; only the files it misses are grepped for the key and hashed (one hash-object
#     --stdin-paths), and the cache is rewritten only when a file was new, changed or gone. A
#     (kind, name, blob) read twice is one copy; one in this checkout marks that copy as this
#     checkout's.
#     CACHES, per worktree, in its git directory (git rev-parse --git-path sumela-wiki: never a
#     tracked file, so no branch can plant one): team-cache.tsv (the bases' rows; header: format,
#     the tool's .sumela/VERSION, the wiki's path, every base's ref=tree, the row count; every row
#     re-validated on load: kind, field count, source, flags, name pattern, blob id, stamp shapes;
#     any doubt rebuilds it; a row with a stamp past now is never cached), team-stat.tsv (the stat
#     cache; both twins read and write it), state-dir (the developer's state directory, keyed by the
#     twin, the common dir, the install's prefix and the variables it derives from). A cache that
#     cannot be written is skipped. A worktree whose team-cache.tsv or team-stat.tsv is missing or
#     does not match reads the main worktree's (<git common dir>/sumela-wiki/) once instead, never
#     through a link and under the same checks, and writes its own: a new worktree, one per task,
#     does not start cold [R1-21 review: A14].
#   Ranking. A copy's rank is the newest stamp of the record (lib/wiki-task.sh's derived updated)
#   that the clock has reached: a stamp ahead of now ranks nothing until then, and one later than
#   now plus a day is ignored altogether, so a stamp ahead of the clock never makes its copy the
#   newest; on equal ranks a copy holding a stamp ahead of now loses, then the lower blob id wins.
#   A derived updated that is not a full stamp ranks as none.
#   Per task (a record's file name): the reader's OWN task (a copy whose owner_key is the reader's
#   key) binds exactly as lib/wiki-task.sh's read view binds a copy (its _wt_tier_pick, with R1-19b's
#   tie), over every place that holds a copy: by tier, 0 this checkout's copy, 1 a live worktree's,
#   2 a base's, 3 a ref's whose tip HEAD's history holds, 4 any other (a local branch's before one on
#   a pushed ref only [R1-21 review 2: C1]: what the reader pushed from another machine, a close
#   included, shows here once it is pulled); within a tier the newest by the DATE of
#   lib/wiki-task.sh's rank (its derived updated capped at now), then a worktree's file
#   mtime or a ref's tip committer time (either ahead of now counts as now), then a worktree's place
#   in git worktree list (the readers' order) or the smaller full refname. The inputs travel as rows
#   (rank-date on each copy; P, W and R rows: _wtm_merge), so the view stays a pure function of its
#   rows. Its next step is the bound copy's newest Continue Point line, each stamp capped at now as
#   lib/wiki-task.sh caps it (a line ahead of the clock counts as now; one past now plus a day does
#   not count; on a tie the later stamp as written). The copies it can bind are the view's
#   (Sources): a ref copy outside the window, which task show may read, is not one. Every other
#   task: the copy with the highest rank; its next step the newest Continue Point line across
#   every copy of that task (same created) by stamp, then the lower blob id (lines ahead of now do
#   not count). done and abandoned hide a task.
#   Per developer, the focus shown is the newest by rank across their focus files and sources
#   (ties as above); the reader's own binds to their own sources (worktrees, the pending line)
#   when there are any. A focus file stamped ahead of now has no rank yet.
#   Age [RT-18]: another developer's task or focus older than 14 days is labelled stale, older
#   than 30 days (or without a rank) hidden; the reader's own are never hidden by age. Developers:
#   the reader first, then by their newest rank, then by key. A task whose owner_key is not a key
#   is listed under "(no valid owner_key)".
#   OUTPUT SAFETY: every field read from a record, a focus file, a ref name, a path or the state
#   directory prints through lib/wiki-task.sh's san() (controls, a tab included, line and paragraph
#   separators, bidi and invisible format characters as "?", secret shapes as "[redacted]"), then
#   is cut to its width (never inside a UTF-8 sequence); messages and notices too. A copy whose
#   task, status, owner_key or created line holds a tab is left out, with a notice.
#   Output (show; the budget wiki-output digest-team, 4,000 B, cut with a marker):
#     as of base @ <fetch time>; pushed branches of <remotes> included, unauthenticated; local work is invisible
#     <dev-key>[ (you)] · focus: <line>[ / <line>] · <date> · <branch>[ · stale][ · pending ...] | focus: -
#       <task key> · <status> · <date>[ · stale] · <title, 60 B> · next: <next, 100 B> (<branch, 40 B>) | next: -
#       +<n> more — task list                          (past 6 tasks of one developer)
#     overlap: <path> · also changed by <dev-key> (<task key>) on <ref>[ · +<n> more paths]
#   (no remote feeds it: "no pushed branches"). <fetch time> is the newer mtime of <git common dir>/
#   FETCH_HEAD and this worktree's own FETCH_HEAD as a UTC stamp, or "no fetch yet". --mine: the reader's block (and the overlap lines).
#   Overlap flags: on a task branch only, the paths HEAD changed since its base (git diff --name-only
#   <base>...HEAD) that a pushed ref holding another developer's task also changed in its own
#   commits (one git log --stdin --source; a shared commit counts for the ref git reached it
#   through first). The wiki's own files never count. At most 5 lines (--section: 2). No commit
#   author is read for the view ("authors off"): a developer is their key.
#   --section (digest section 6: its 400 B cap, R1-21's DIGEST_SECTIONS, never exceeded):
#     team: as of base; pushed branches of <remotes>, unauthenticated; local work is invisible
#     <dev-key>: <n> active, <n> paused[, <n> other][ (<n> stale)] · focus: <line> | no open task ...
#     <dev-key> (you): focus: <line>          no count: the digest's "Your work" lists the reader's tasks from
#                                             more copies than this view reads [R1-21 review 2: C5]
#     overlap: <path, 30 B> · <dev-key> (<task key>)
#     +<n> more — team show
#   at most 4 developers (64 B each), then at most 2 overlap lines (64 B), then the marker when a
#   line was left out; lines drop from the end (other developers first, then flags) until it fits.
#
# LIBRARY ENTRY (R1-21's digest): wiki_team_text <full|mine|section> [all] prints the view as show
# does. A caller that has them already sets, first: WTM_IN_REFS (a file holding git for-each-ref
# --sort=-committerdate --format='%(refname)%09%(committerdate:unix)%09%(symref)%09%(tree)'
# --no-merged=<each base> refs/heads refs/remotes), WTM_IN_WORKTREES (a file holding git worktree
# list --porcelain), WTM_COMMON and WTM_GITPATH (git rev-parse --path-format=absolute
# --git-common-dir --git-path sumela-wiki); each one not set is read here. It works in the
# caller's run directory $RT (wiki_rt: created when unset, removed by the dispatcher's exit trap):
# the caller owns $RT and cleans it, and the files named team-*, loc.*, rows*, refs.*, kf.*, orph*,
# base.*, ref.*, frame.*, ov.*, log.*, attr.tsv, merged, myp, refp, refown, oversize* and
# pending.* in it are this module's. Timing (tests/test_wiki_team.ps1 on R1-21's wsf_build): the
# PowerShell twin's first call in a process 0.6-0.9 s, a second 0.4 s; bash about 0.75 s a run.
#   WTM_OWN_OUT (R1-21's digest, section 3): when set, a file the view also writes the copies of the
#   reader's own tasks to (a task any copy of which names the reader's key as its owner, closed ones
#   included), one row per place that holds a copy, in no order [R1-21 review: A2, B1]:
#     <task key> <w: a worktree | h: a local branch | b: a base | r: any other ref> <the place: a
#     worktree's place among those that hold a _tasks/ or _team/<key>/ directory ($RT/loc.wt's order,
#     ten digits), else the full refname> <blob> <status> <owner_key> <updated up to now | ->
#     <rank-date> <seconds: the file's mtime or the tip's commit time, 0 when not read> <the copy's
#     newest Continue Point stamp | -> <its branch | -> <its next step | -> <title>
#   tab-separated, the text fields as the parse gives them (san() them before printing). A local
#   branch counts also when a pushed ref holds the same commits (git log --source names one ref per
#   commit, the pushed one) or that ref is past the window: $RT/rows.held. Which copy speaks for the
#   task is the caller's choice. PowerShell: $script:WtmOwnOut, a List the view adds
#   an object per place to (Place: a worktree's path there).
#
# EARLY VISIBILITY [RT-05]. wiki_team_push_offer <worktree> <branch> <key>: task attach
# (lib/wiki-task.sh's _wt_cmd_attach) sources this file after its own output and calls it; this
# file then leaves lib/wiki-task.sh's state as it is. With git config sumela.pushOnAttach offer
# (any scope), it prints, last, an offer to push the branch so teammates see the task now, and the
# exact command:
#   pushOnAttach: teammates see <key> in the team view only once <branch> is pushed to <remote>.
#   Nothing was pushed: nothing has left this machine. Ask the user; on a yes, run:
#     git -C <worktree> push [-u] <remote> <branch>
# It never pushes (the tool never touches the network: the agent asks, then runs it); the
# PowerShell dispatcher runs task attach through Git Bash, so pwsh users see the same lines.
# Off (unset or "off"): nothing. Another value: a notice.
# The remote: branch.<b>.pushRemote, remote.pushDefault, branch.<b>.remote, the first base's
# remote, origin, the only remote; none: a notice. Nothing when refs/remotes/<remote>/<b> already
# is the branch's tip. The command is printed only when it runs as it reads: the remote is one git
# remote lists (else a notice names the setting), neither name starts with "-", and the branch,
# the remote and the worktree path pass textbad() (no control, bidi, separator or invisible
# character); otherwise the explanation prints without a command and asks the user to check and
# push by hand.
#
# Exit: 0 done (also nothing to do, said on stdout); 1 internal error (a git call failed, a write
# that did not land); 2 usage; 3 refused, nothing changed.
# -----------------------------------------------------------------------------

# lib/wiki-task.sh once: task attach (lib/wiki-task.sh) sources this file for wiki_team_push_offer at
# the integration step, and sourcing wiki-task.sh again would reset its lock's globals mid-write
if ! command -v wiki_task_main > /dev/null 2>&1; then
  # shellcheck source=wiki-task.sh
  . "$WIKI_TOOL_DIR/lib/wiki-task.sh" || internal_error "lib/wiki-task.sh cannot be read"
fi

WTM_ME="" WTM_ME_RAW="" WTM_CLAIMED="" WTM_PROV="" WTM_CFG_DONE=false WTM_TEAMREMOTES="" WTM_PULLREFS=false
WTM_EPOCH="" WTM_C14="" WTM_C30="" WTM_FETCH="" WTM_HDR="" WTM_SHDR="" WTM_CAP=8 WTM_WROTE=false
WTM_COMMON="${WTM_COMMON:-}" WTM_GITPATH="${WTM_GITPATH:-}" WTM_IN_REFS="${WTM_IN_REFS:-}" WTM_IN_WORKTREES="${WTM_IN_WORKTREES:-}" WTM_OWN_OUT="${WTM_OWN_OUT:-}"
WTM_SEED="" WTM_PFILE="" WTM_P_KEY="" WTM_P_UPD="" WTM_P_L1="" WTM_P_L2="" WTM_FEEDS="" WTM_SLUG="" WTM_STATFL=""
WTM_SECTION_CAP=400     # digest section 6's cap: the budget wiki-output digest-team-section (wiki_team_text reads it)
WTM_MAXBLOB=262144      # a record or focus file larger than this is left out of the view
WTM_CACHE_FORMAT=4
_wtm_usage="team takes: key --detect | key --write <key> [--confirm] | focus \"<text>\" [\"<second line>\"] | focus --flush | focus --clear [--branch <branch>] | show [--all] [--mine | --section]; lib/wiki-team.sh documents them"

# The template, verbatim (docs/second-brain/template/wiki/team-member.md.template holds the same text).
_wtm_template() {
  cat <<'EOF'
---
type: team-member
developer_key: <dev-key>
branch: <branch>
---
<!-- Privacy: branch: and this file's name publish the branch's name in the repository's history for good, also after the branch is deleted and after team focus --clear; name a branch neutrally (no ticket IDs, no customer names) before setting a focus on it. This line is not written into a focus file. -->

## Focus
- <focus>
updated: <UTC>
EOF
}

# _wtm_render <key> <branch> <utc> <line> [<line>]: the focus file's text, the template filled
_wtm_render() {
  _wtm_template | WTM_K="$1" WTM_B="$2" WTM_U="$3" WTM_L1="$4" WTM_L2="${5:-}" LC_ALL=C awk -v BINMODE=3 '
    $0 == "developer_key: <dev-key>" { print "developer_key: " ENVIRON["WTM_K"]; f++; next }
    $0 == "branch: <branch>" { print "branch: " ENVIRON["WTM_B"]; f++; next }
    $0 == "- <focus>" { print "- " ENVIRON["WTM_L1"]; if (ENVIRON["WTM_L2"] != "") print "- " ENVIRON["WTM_L2"]; f++; next }
    $0 == "updated: <UTC>" { print "updated: " ENVIRON["WTM_U"]; f++; next }
    /^<!--.*-->$/ { next }
    { print }
    END { exit (f == 4) ? 0 : 1 }'
}

_wtm_key_ok() {  # <key>: [a-z0-9-], a letter or digit first, at most 40 (no process)
  case "$1" in [abcdefghijklmnopqrstuvwxyz0123456789]*) ;; *) return 1 ;; esac
  case "$1" in *[!abcdefghijklmnopqrstuvwxyz0123456789-]*) return 1 ;; esac
  [ "${#1}" -le 40 ]
}

_wtm_sha256() {  # stdin -> lowercase hex
  if command -v sha256sum >/dev/null 2>&1; then sha256sum
  elif command -v shasum >/dev/null 2>&1; then shasum -a 256
  else openssl dgst -sha256 -r
  fi | cut -d' ' -f1
}

# _wtm_slug <branch>: WTM_SLUG, the branch's focus file name without .md (THE FOCUS FILE)
_wtm_slug() {
  local s h
  s="$(WTM_B="$1" LC_ALL=C awk -v BINMODE=3 'BEGIN { l = tolower(ENVIRON["WTM_B"]); gsub(/[^a-z0-9]+/, "-", l); sub(/^-+/, "", l); sub(/-+$/, "", l)
      if (length(l) > 40) { l = substr(l, 1, 40); sub(/-+$/, "", l) }; printf "%s", l }')" || internal_error "deriving the branch slug failed"
  h="$(printf 'sumela-branch:%s' "$1" | _wtm_sha256 | cut -c1-8)"
  case "$h" in [0123456789abcdef][0123456789abcdef][0123456789abcdef][0123456789abcdef][0123456789abcdef][0123456789abcdef][0123456789abcdef][0123456789abcdef]) ;;
    *) internal_error "no sha256 tool (sha256sum, shasum or openssl)" ;; esac
  WTM_SLUG="${s:+$s-}$h"
}

# _wtm_say <width> <text>: the text through san(), cut to <width> bytes (every echoed value)
_wtm_say() {
  WIKI_T="$2" LC_ALL=C awk -v BINMODE=3 -v w="$1" "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT"'BEGIN { printf "%s", wiki_cut(san(u8fix(ENVIRON["WIKI_T"])), w) }'
}

# _wtm_cfg: one git config call: WTM_ME (sumela.devKey, local scope, when it is a key; WTM_ME_RAW as
# set), WTM_CLAIMED (sumela.devKeyClaimed, local; WTM_PROV instead when it reads
# "provisional:<key>"), WTM_TEAMREMOTES and WTM_PULLREFS (any scope)
_wtm_cfg() {
  local out rc
  [ "$WTM_CFG_DONE" = true ] && return 0
  out="$(wiki_git config --show-scope --get-regexp '^sumela\.(devkey|devkeyclaimed|teamremotes|teampullrefs)$')"; rc=$?
  [ "$rc" -le 1 ] || internal_error "git config failed (exit $rc) reading the sumela settings"
  out="$(printf '%s\n' "$out" | LC_ALL=C awk -v BINMODE=3 -F '\t' '
    { sp = index($2, " "); k = sp ? substr($2, 1, sp - 1) : $2; v = sp ? substr($2, sp + 1) : ""
      if (k == "sumela.devkey" && $1 == "local") me = v
      else if (k == "sumela.devkeyclaimed" && $1 == "local") cl = v
      else if (k == "sumela.teamremotes") tr = v
      else if (k == "sumela.teampullrefs") pr = tolower(v) }
    END { printf "%s\001%s\001%s\001%s", me, cl, tr, pr }')" || internal_error "reading the sumela settings failed"
  WTM_ME_RAW="${out%%$'\001'*}"; out="${out#*$'\001'}"
  WTM_CLAIMED="${out%%$'\001'*}"; out="${out#*$'\001'}"
  WTM_PROV=""
  case "$WTM_CLAIMED" in provisional:*) WTM_PROV="${WTM_CLAIMED#provisional:}"; WTM_CLAIMED="" ;; esac
  WTM_TEAMREMOTES="${out%%$'\001'*}"
  case "${out#*$'\001'}" in true|yes|on|1) WTM_PULLREFS=true ;; *) WTM_PULLREFS=false ;; esac
  WTM_ME="$WTM_ME_RAW"; _wtm_key_ok "$WTM_ME" || WTM_ME=""
  WT_ME="$WTM_ME_RAW" WT_ME_DONE=true
  WTM_CFG_DONE=true
}

# _wtm_clock: one epoch for the run: WT_NOW, WT_NOW1 (now plus a day), WT_TODAY (for R1-19's
# parser), WTM_C14 and WTM_C30 (14 and 30 days ago), all UTC stamps
_WTM_AWK_ISO='function iso(s,   d, r, z, era, doe, yoe, y, doy, mp, dd, mm) {
  d = int(s / 86400); r = s - d * 86400
  z = d + 719468; era = int(z / 146097); doe = z - era * 146097
  yoe = int((doe - int(doe / 1460) + int(doe / 36524) - int(doe / 146096)) / 365)
  y = yoe + era * 400; doy = doe - (365 * yoe + int(yoe / 4) - int(yoe / 100)); mp = int((5 * doy + 2) / 153)
  dd = doy - int((153 * mp + 2) / 5) + 1; mm = (mp < 10) ? mp + 3 : mp - 9; if (mm <= 2) y++
  return sprintf("%04d-%02d-%02dT%02d:%02d:%02dZ", y, mm, dd, int(r / 3600), int((r % 3600) / 60), r % 60) }'
_wtm_clock() {
  [ -n "$WTM_EPOCH" ] && return 0
  _wiki_epoch WTM_EPOCH || internal_error "date failed"
  _wiki_iso WT_NOW "$WTM_EPOCH"; _wiki_iso WT_NOW1 $((WTM_EPOCH + 86400))
  _wiki_iso WTM_C14 $((WTM_EPOCH - 14 * 86400)); _wiki_iso WTM_C30 $((WTM_EPOCH - 30 * 86400))
  WT_TODAY="${WT_NOW%%T*}"
}

_wtm_need_wiki() {  # <command>: a git work tree whose wiki git sees
  wiki_work_tree || refuse "team $1: $(_wtm_say 400 "$WIKI_ROOT") is not in a git work tree"
  [ -n "$WIKI_TOP_REL" ] || refuse "team $1: the wiki ($(_wtm_say 400 "$WIKI_DIR")) is outside this install's git work tree; focus files and the team view live in the repository's history"
}

# _wtm_paths: WTM_COMMON (the git common dir) and WTM_GITPATH (this worktree's sumela-wiki directory
# in its git directory), from one rev-parse (git 2.31 or later), unless the caller set both
_wtm_paths() {
  local out
  [ -n "$WTM_COMMON" ] && [ -n "$WTM_GITPATH" ] && return 0
  out="$(wiki_git rev-parse --path-format=absolute --git-common-dir --git-path sumela-wiki)" || internal_error "git rev-parse --git-common-dir failed"
  WTM_COMMON="${out%%"$WIKI_NL"*}"; WTM_GITPATH="${out#*"$WIKI_NL"}"
  case "$WTM_COMMON$WIKI_NL$WTM_GITPATH" in *--path-format*) refuse "team: needs git 2.31 or later (git rev-parse --path-format=absolute)" ;; esac
  case "$WTM_GITPATH" in *"$WIKI_NL"*|'') refuse "team: needs git 2.31 or later (git rev-parse --path-format=absolute); this git answered with something else" ;; esac
  case "$WTM_COMMON" in /*|[A-Za-z]:/*) ;; *) refuse "team: needs git 2.31 or later (git rev-parse --path-format=absolute); this git answered with a relative path" ;; esac
  case "$WTM_GITPATH" in /*|[A-Za-z]:/*) ;; *) refuse "team: needs git 2.31 or later (git rev-parse --path-format=absolute); this git answered with a relative path" ;; esac
}
# _wtm_cache_dir: 0 when WTM_GITPATH is a directory that is no link (created when missing)
_wtm_cache_dir() {
  _wtm_paths
  [ -L "$WTM_GITPATH" ] && return 1
  [ -d "$WTM_GITPATH" ] || mkdir -p -- "$WTM_GITPATH" 2>/dev/null || return 1
  [ -d "$WTM_GITPATH" ] && [ ! -L "$WTM_GITPATH" ]
}

# _wtm_seed <file>: WTM_SEED, the main worktree's cache of that name (<git common dir>/sumela-wiki/), which
# a worktree without its own reads once, under the same checks (header: CACHES); "" in the main
# worktree, for a link anywhere on it, or when there is none
_wtm_seed() {
  local d="$WTM_COMMON/sumela-wiki"
  WTM_SEED=""
  [ "$d" != "$WTM_GITPATH" ] && [ -d "$d" ] && [ ! -L "$d" ] && wiki_regular_file "$d/$1" && WTM_SEED="$d/$1"
  return 0
}

# _wtm_state_dir: WIKI_STATE_DIR, the developer's state directory, as wiki_notice finds it (they
# share it), "-" when there is none; remembered in <git-path>/state-dir, keyed by the twin, the common
# dir, the install's prefix and the variables the directory derives from, so a run that finds it
# there spends no git call on it
_wtm_state_dir() {
  local lib="$WIKI_TOOL_ROOT/scripts/lib/sumela-state.sh" why="" f k="" d="" k0
  [ -n "$WIKI_STATE_DIR" ] && return 0
  WIKI_STATE_DIR=-
  # the library is sourced either way: sumela_state_write (the pending line, wiki_notice) needs it
  if [ ! -f "$lib" ]; then WIKI_STATE_WHY="$lib is missing"; return 0; fi
  if ! { command -v sumela_state_write >/dev/null 2>&1 || . "$lib"; }; then WIKI_STATE_WHY="$lib cannot be read"; return 0; fi
  _wtm_paths
  f="$WTM_GITPATH/state-dir"
  k0="sh|$WTM_COMMON|${WIKI_PREFIX:-}|${XDG_STATE_HOME:-}|${HOME:-}|${LOCALAPPDATA:-}"
  if wiki_regular_file "$f"; then
    { IFS= read -r k; IFS= read -r d; } < "$f" 2>/dev/null || k=""
    if [ "$k" = "$k0" ] && [ -n "$d" ] && [ -d "$d" ] && [ ! -L "$d" ]; then WIKI_STATE_DIR="$d"; return 0; fi
  fi
  if WIKI_STATE_DIR="$(sumela_state_dir --create --root "$WIKI_ROOT")" && [ -n "$WIKI_STATE_DIR" ]; then
    if _wtm_cache_dir; then printf '%s\n%s\n' "$k0" "$WIKI_STATE_DIR" | write_lf "$f" 2>/dev/null || :; fi
  else WIKI_STATE_DIR=-; why="no state directory"
  fi
  WIKI_STATE_WHY="$why"
  return 0
}

# --- Text checks ------------------------------------------------------------------------------

# _wtm_text <var> <what> <value>: a focus line (header: focus): exit 3 for what textbad() names, 2
# for empty or over 200 B; the value is never printed
_wtm_text() {
  local _tv="$1" what="$2" out rc
  out="$(WIKI_T="$3" LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN"'BEGIN { t = ENVIRON["WIKI_T"]; w = textbad(t)
      if (w != "") { print w; exit 3 }
      gsub(/ +/, " ", t); sub(/^ /, "", t); sub(/ $/, "", t)
      if (t == "") exit 4
      if (length(t) > 200) { print length(t); exit 5 }
      printf "%s", t }')"; rc=$?
  case "$rc" in
    0) printf -v "$_tv" '%s' "$out" ;;
    3) refuse "team focus: the $what holds $out; give one line of plain text, and reference a secret by name and location, never its value. Nothing was written." ;;
    4) usage_error "team focus: the $what is empty" ;;
    5) usage_error "team focus: the $what is $out B; at most 200 B (shorten it)" ;;
    *) internal_error "checking the $what failed" ;;
  esac
}
_wtm_textbad() {  # <text>: what keeps it out of a file ("" when nothing)
  WIKI_T="$1" LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN"'BEGIN { printf "%s", textbad(ENVIRON["WIKI_T"]) }'
}

# --- key ----------------------------------------------------------------------------------------

_wtm_cmd_key() {
  local mode="" val="" confirm=false email lp lc h cur a
  case "${1:-}" in
    --detect) [ $# -eq 1 ] || usage_error "team key --detect takes nothing more"; mode=detect ;;
    --write)
      shift; mode=write
      for a in "$@"; do
        case "$a" in
          --confirm) [ "$confirm" = false ] || usage_error "team key --write: --confirm is given twice"; confirm=true ;;
          -*) usage_error "team key --write takes one key and --confirm" ;;
          *) [ -z "$val" ] || usage_error "team key --write takes one key"; val="$a" ;;
        esac
      done
      [ -n "$val" ] || usage_error "team key --write takes one key" ;;
    *) usage_error "team key takes --detect or --write <key> [--confirm]" ;;
  esac
  if [ "$mode" = write ]; then
    _wtm_key_ok "$val" || usage_error "team key --write: a key is [a-z0-9-], a letter or digit first, at most 40 characters"
  fi
  wiki_work_tree || refuse "team key: $(_wtm_say 400 "$WIKI_ROOT") is not in a git work tree"
  _wtm_cfg; cur="$WTM_ME_RAW"
  if [ "$mode" = detect ]; then
    email="$(wiki_git config --get user.email)"
    [ -n "$email" ] || refuse "team key --detect: git config user.email is not set; set it, or choose a key yourself ([a-z0-9-], at most 40) and run team key --write <key>"
    lp="$(WTM_E="$email" LC_ALL=C awk -v BINMODE=3 'BEGIN { e = ENVIRON["WTM_E"]; sub(/^[ \t]+/, "", e); sub(/[ \t]+$/, "", e)
        p = e; for (i = length(e); i > 0; i--) if (substr(e, i, 1) == "@") { p = substr(e, 1, i - 1); break }
        l = tolower(p); gsub(/[^a-z0-9]+/, "-", l); sub(/^-+/, "", l); sub(/-+$/, "", l)
        if (length(l) > 40) { l = substr(l, 1, 40); sub(/-+$/, "", l) }
        print l; printf "%s", tolower(e) }')" || internal_error "reading user.email failed"
    lc="${lp#*"$WIKI_NL"}"; lp="${lp%%"$WIKI_NL"*}"
    h="$(printf 'sumela-dev-key:%s' "$lc" | _wtm_sha256 | cut -c1-8)"
    case "$h" in [0123456789abcdef][0123456789abcdef][0123456789abcdef][0123456789abcdef][0123456789abcdef][0123456789abcdef][0123456789abcdef][0123456789abcdef]) ;;
      *) internal_error "no sha256 tool (sha256sum, shasum or openssl)" ;; esac
    echo "team key --detect: two keys from git config user.email (nothing was written):"
    if [ -n "$lp" ] && _wtm_key_ok "$lp"; then
      printf '  %s  the local part of the address: readable, it names you in the repository\n' "$lp"
    else
      echo "  (the local part of the address has no letter or digit to propose)"
    fi
    printf '  %s  a hash of user.email: suits a public repository, as it does not show the address; anyone who holds a candidate address can still hash it and confirm it\n' "$h"
    if [ -n "$cur" ]; then printf 'sumela.devKey is %s now\n' "$(_wtm_say 80 "$cur")"; else echo "sumela.devKey is not set"; fi
    echo "choose one with the user, then: team key --write <key>"
    return 0
  fi
  if [ "$cur" = "$val" ] && { [ "$confirm" = false ] || [ "$WTM_CLAIMED" = "$val" ]; }; then
    echo "sumela.devKey: $val (unchanged)"
  else
    wiki_git config --local sumela.devKey "$val" || internal_error "git config --local sumela.devKey failed"
    [ "$(wiki_git config --local --get sumela.devKey)" = "$val" ] || internal_error "sumela.devKey does not read back as $val"
    if [ "$confirm" = true ]; then
      wiki_git config --local sumela.devKeyClaimed "$val" || internal_error "git config --local sumela.devKeyClaimed failed"
      [ "$(wiki_git config --local --get sumela.devKeyClaimed)" = "$val" ] || internal_error "sumela.devKeyClaimed does not read back as $val"
      echo "sumela.devKey: $val (claimed: this clone writes focus files under it)"
    else
      echo "sumela.devKey: $val"
    fi
    if [ -n "$cur" ] && [ "$cur" != "$val" ]; then
      echo "(it was $(_wtm_say 80 "$cur"): records keep their owner_key; task set --owner $val --task <key> hands one over)"
    fi
  fi
  # unclaimed: the guide when evidence of the key exists; none: a PROVISIONAL claim, which the
  # first focus write here makes final after looking at the focus files again (the developer's
  # own task records, written after this, are no evidence against them)
  if [ "$confirm" = false ] && [ "$WTM_CLAIMED" != "$val" ] && [ -n "$WIKI_TOP_REL" ] && [ "$WTM_PROV" = "$val" ]; then
    # already provisional for this key: the focus files only, as the first focus write looks
    wiki_rt; _wtm_clock
    _wtm_key_files "$val" focus
    if [ "$WTM_KF_N" -eq 0 ]; then
      echo "(this clone's claim of the key $val stays provisional: no focus file of it found in this clone's bases, fetched branches and worktrees; fetch first if teammates may use this key: the first focus write here looks at the focus files again)"
    else
      echo "$(_wtm_claim_guide "$val")"
    fi
  elif [ "$confirm" = false ] && [ "$WTM_CLAIMED" != "$val" ] && [ -n "$WIKI_TOP_REL" ]; then
    wiki_rt; _wtm_clock
    _wtm_key_files "$val"
    if [ "$WTM_KF_N" -eq 0 ]; then
      wiki_git config --local sumela.devKeyClaimed "provisional:$val" || internal_error "git config --local sumela.devKeyClaimed failed"
      echo "(this clone claims the key $val provisionally: no focus file or task record of it found in this clone's bases, fetched branches and worktrees; fetch first if teammates may use this key: the first focus write here looks at the focus files again)"
    else
      echo "$(_wtm_claim_guide "$val")"
    fi
  fi
  return 0
}

# --- Claims -------------------------------------------------------------------------------------------

# _wtm_key_files <key>: WTM_KF_N, the evidence that <key> is in use, and WTM_KF_WHERE, the first
# one's place (sanitized), from the sources the view reads and this clone's own (CLAIMS): every
# worktree's _team/<key>/ (well-formed focus files: developer_key = <key>); the bases' rows (their
# focus files of <key> and their task records whose owner_key is <key>: the base cache's rows, no
# other read); the feeding remotes' refs the view considers (all of them, not only the window) and
# every local branch, for focus files of <key> (one diff-tree, one cat-file)
_wtm_key_files() {  # <key> [focus]: focus: focus files only (no task records)
  local key="$1" only="${2:-}" wt br f e trees
  WTM_KF_N=0 WTM_KF_WHERE=""
  _wt_worktrees
  : > "$RT/kf.files"
  while IFS="$WIKI_TAB" read -r wt br; do
    [ -n "$wt" ] || continue
    _wtm_dir_ok "$wt" "$WIKI_TOP_REL/_team/$key" || continue
    for f in "$wt/$WIKI_TOP_REL/_team/$key/"*.md; do
      wiki_regular_file "$f" && printf '%s\n' "$f" >> "$RT/kf.files"
    done
  done < "$RT/wt.tsv"
  if [ -s "$RT/kf.files" ]; then
    _wiki_frame_files "$(cat "$RT/kf.files")" > "$RT/kf.framed" || internal_error "cannot read the worktrees' focus files (the message above names it)"
    _wtm_kf_count "$key" worktree < "$RT/kf.framed"
    [ "$WTM_KF_N" -eq 0 ] || return 0
  fi
  wiki_bases_load || internal_error "cannot read the bases (git's message is above)"
  _wtm_paths; _wtm_feeds
  [ -e "$RT/oversize" ] || : > "$RT/oversize"
  _wtm_base
  WTM_KEY="$key" WTM_ONLY="$only" LC_ALL=C awk -v BINMODE=3 -F '\t' '
    ($1 == "T" && NF == 21 && ENVIRON["WTM_ONLY"] != "focus" && $9 == ENVIRON["WTM_KEY"]) || ($1 == "F" && NF == 13 && $8 == ENVIRON["WTM_KEY"] && index($4, ENVIRON["WTM_KEY"] "/") == 1) {
      n++; if (w == "") { w = $3; sub(/^refs\/remotes\//, "", w); sub(/^refs\/heads\//, "", w) } }
    END { printf "%d\t%s", n, w }' "$RT/rows.base" > "$RT/kf.base" || internal_error "reading the bases' rows failed"
  IFS= read -r f < "$RT/kf.base" || :
  WTM_KF_N="${f%%"$WIKI_TAB"*}"; WTM_KF_WHERE="${f#*"$WIKI_TAB"}"
  [ "${WTM_KF_N:-0}" -eq 0 ] || return 0
  WTM_KF_N=0 WTM_KF_WHERE=""
  _wtm_refs
  [ -s "$RT/refs.tsv" ] || return 0
  trees="$(LC_ALL=C awk -v BINMODE=3 -F '\t' '$2 != "" && !s[$2]++ { print $2 }' "$RT/refs.tsv")"
  case "$(printf '%s' "$trees" | head -1)" in
    ????????????????????????????????????????????????????????????????) e=6ef19b41225c5369f1c104d45d8d85efa9b057b53b14b4b9b939dd74decc5321 ;;
    *) e=4b825dc642cb6eb9a060e54bf8d69288fbee4904 ;;
  esac
  printf '%s\n' "$trees" | LC_ALL=C awk -v BINMODE=3 -v e="$e" '$0 != "" { print e " " $0 }' > "$RT/kf.din" ||
    internal_error "reading the refs' trees failed"
  wiki_git diff-tree --stdin -r --raw --no-relative -- "$WIKI_TOP_REL/_team/$key/" < "$RT/kf.din" > "$RT/kf.dt" ||
    internal_error "git diff-tree failed (the focus files of $key)"
  LC_ALL=C cut -f1,2 "$RT/refs.tsv" | WTM_P="$WIKI_TOP_REL/_team/$key/" LC_ALL=C awk -v BINMODE=3 -F '\t' "$_WTM_AWK_NAMES"'
    FILENAME == ARGV[1] { if ($0 ~ /^[0-9a-f]+ [0-9a-f]+$/) { split($0, h, " "); t = h[2]; next }
      if (substr($1, 1, 1) != ":") next; split($1, m, " "); if (m[2] != "100644" && m[2] != "100755") next
      p = $2; if (index(p, ENVIRON["WTM_P"]) != 1 || !slugok(substr(p, length(ENVIRON["WTM_P"]) + 1))) next
      c[t]++; b[t, c[t]] = m[4]; next }
    { for (i = 1; i <= c[$2]; i++) if (!s[b[$2, i]]++) print ++n "\t" b[$2, i] "\t" $1 }' "$RT/kf.dt" - > "$RT/kf.blobs" ||
    internal_error "reading the focus files of $key failed"
  [ -s "$RT/kf.blobs" ] || return 0
  _wiki_frame_blobs "$(LC_ALL=C cut -f1,2 "$RT/kf.blobs")" > "$RT/kf.framed" || internal_error "cannot read the focus files of $key (git's message is above)"
  _wtm_kf_count "$key" "$RT/kf.blobs" < "$RT/kf.framed"
}
# _wtm_kf_count <key> worktree | <blobs file>: counts the framed copies whose developer_key is <key>
_wtm_kf_count() {
  local out
  out="$(WTM_K="$2" WTM_KEY="$1" LC_ALL=C awk -v BINMODE=3 -F '\t' '
    function done_() { if (on && dk == KEY) { n++; if (w == "") w = where } }
    BEGIN { KEY = ENVIRON["WTM_KEY"]; src = ENVIRON["WTM_K"]
            if (src != "worktree") { while ((r = (getline l < src)) > 0) { split(l, a, "\t"); lab[a[1]] = a[3] }; if (r < 0) exit 1 } }
    /^@\t/ { done_(); x = substr($0, 3); kind = x; sub(/\t.*$/, "", kind); where = x; sub(/^[^\t]*\t/, "", where)
             if (kind == "ref") { where = lab[where]; sub(/^refs\/heads\//, "", where); sub(/^refs\/remotes\//, "", where) } else where = "worktree " where
             on = 1; ln = 0; fm = 0; dk = ""; split("", seen); next }
    { s = substr($0, 2); ln++
      if (ln == 1 && s == "---") { fm = 1; next }
      if (fm) { if (s == "---") { fm = 0; next }
        k = s; sub(/:.*$/, "", k); if (k in seen) next; seen[k] = 1
        if (k == "developer_key") { v = s; if (index(v, ":")) sub(/^[^:]*:[ \t]*/, "", v); else v = ""; sub(/[ \t]+$/, "", v); dk = v } } }
    END { done_(); printf "%d\t%s", n, w }')" || internal_error "reading the focus files failed"
  WTM_KF_N="${out%%"$WIKI_TAB"*}"; WTM_KF_WHERE="${out#*"$WIKI_TAB"}"
}
_wtm_claim_guide() {  # <key>
  printf 'focus files or task records of %s already exist (on %s), and this clone has not claimed the key. Ask the user whether they are theirs (another clone of theirs, a squash merge): --confirm states that the key is the user'"'"'s. If they are: team key --write %s --confirm; if not, choose another key with the user (team key --detect)' \
    "$1" "$(_wtm_say 400 "$WTM_KF_WHERE")" "$1"
}
# _wtm_claim_gate <command>: CLAIMS (header): 0 when this clone may write under WTM_ME (claiming
# it when no evidence of the key is found; a provisional claim of team key --write looks at the
# focus files only, then becomes final); exit 3 with the guide otherwise
_wtm_claim_gate() {
  local what="focus file or task record"
  [ "$WTM_CLAIMED" = "$WTM_ME" ] && return 0
  if [ "$WTM_PROV" = "$WTM_ME" ]; then _wtm_key_files "$WTM_ME" focus; what="focus file"
  else _wtm_key_files "$WTM_ME"; fi
  [ "$WTM_KF_N" -eq 0 ] || refuse "team $1: $(_wtm_claim_guide "$WTM_ME"). Nothing was written."
  wiki_git config --local sumela.devKeyClaimed "$WTM_ME" || internal_error "git config --local sumela.devKeyClaimed failed"
  WTM_CLAIMED="$WTM_ME" WTM_PROV=""
  echo "(this clone now claims the key $WTM_ME: no $what of it found in this clone's bases, fetched branches and worktrees; fetch first if teammates may use this key)"
}

# --- The lock (lib/wiki-task.sh's, with the team's message) ------------------------------------------

# _wtm_lock <name> <what>: <git common dir>/sumela-locks/<name>.lock, R1-19's lock (owner file, stale
# rules, .break, 5 s), refusing with <what> in the message. The loop is _wt_lock's: that one names a
# task record in its refusal.
_wtm_lock() {
  local name="$1" what="$2" lock o last="" t0=$SECONDS t1=$SECONDS e0=0 empty=0 races=0 nonce held
  _wt_lock_dir
  lock="$WT_LOCKS/$name.lock"
  nonce="$$-$RANDOM$RANDOM-$(date +%s)"
  WT_BREAK_EMPTY=0 WT_BREAK_T0=0
  while :; do
    _wt_lock_clock
    if mkdir -- "$lock" 2>/dev/null; then
      printf '%s %s %s %s\n' "$$" "$WT_HOST" "$nonce" "$WT_BOOT" > "$lock/owner" || { rm -rf -- "$lock"; internal_error "cannot write $(_wtm_say 400 "$lock")/owner"; }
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
      [ -d "$lock.break" ] && held="; $(_wtm_say 400 "$lock.break") is held too ($(_wtm_say 120 "$(_wt_owner "$lock.break")"))"
      refuse "team: $what is locked by another write ($(_wtm_say 400 "$lock"): $(_wtm_say 120 "${o:-no owner yet}")$held); waited $t1 s, nothing was written. If no team or task command is running, remove it: rm -r $(_wt_q "$lock")$( [ -d "$lock.break" ] && printf ' %s' "$(_wt_q "$lock.break")")"
    fi
    sleep 0.1 2>/dev/null || sleep 1
  done
}

# --- focus ------------------------------------------------------------------------------------------

_wtm_focus_rel() { printf '%s/_team/%s/%s.md' "$WIKI_TOP_REL" "$WTM_ME" "$WTM_SLUG"; }

# _wtm_no_links <top> <path below it>: exit 3 when an existing part of the path is a symbolic link
_wtm_no_links() {
  local p="$1" rest="$2" c
  while [ -n "$rest" ]; do
    c="${rest%%/*}"
    case "$rest" in */*) rest="${rest#*/}" ;; *) rest="" ;; esac
    [ -n "$c" ] || continue
    p="$p/$c"
    [ -L "$p" ] && refuse "team focus: $(_wtm_say 400 "$p") is a symbolic link; a focus write never follows a link. Nothing was written."
  done
  return 0
}
_wtm_dir_ok() {  # <worktree> <dir below it>: no part of <dir> is a symbolic link
  local p="$1" rest="$2"
  while :; do
    p="$p/${rest%%/*}"; [ -L "$p" ] && return 1
    case "$rest" in */*) rest="${rest#*/}" ;; *) break ;; esac
  done
  return 0
}

# _wtm_here: what this checkout is when it is no task branch, for messages
_wtm_here() {
  if [ -z "$FIRST_BASE" ]; then printf 'this clone has no base (bases --detect)'
  elif [ -z "$WT_BRANCH" ]; then printf 'HEAD is detached'
  else printf '%s is a base' "$(_wtm_say 80 "$WT_BRANCH")"; fi
}

# _wtm_pending_read: WTM_PFILE (the pending file; "" when there is no state directory) and, when it
# holds a line, WTM_P_KEY, WTM_P_UPD, WTM_P_L1, WTM_P_L2; a copy of its bytes in $RT/pending.raw
_wtm_pending_read() {
  local out
  WTM_PFILE="" WTM_P_KEY="" WTM_P_UPD="" WTM_P_L1="" WTM_P_L2=""
  [ ! -e "$RT/pending.raw" ] || rm -f -- "$RT/pending.raw"
  _wtm_state_dir
  [ "$WIKI_STATE_DIR" != - ] || return 0
  WTM_PFILE="$WIKI_STATE_DIR/team-focus-pending"
  wiki_regular_file "$WTM_PFILE" || return 0
  cp -- "$WTM_PFILE" "$RT/pending.raw" 2>/dev/null || return 0
  out="$(strip_cr "$RT/pending.raw" | LC_ALL=C awk -v BINMODE=3 -F '\t' '
    $1 == "key" && !hk { hk = 1; k = substr($0, 5); next }
    $1 == "updated" && !hu { hu = 1; u = substr($0, 9); next }
    $1 == "line" && n < 2 { l[++n] = substr($0, 6); next }
    END { printf "%s\001%s\001%s\001%s", k, u, l[1], l[2] }')" || return 0
  WTM_P_KEY="${out%%$'\001'*}"; out="${out#*$'\001'}"
  WTM_P_UPD="${out%%$'\001'*}"; out="${out#*$'\001'}"
  WTM_P_L1="${out%%$'\001'*}"; WTM_P_L2="${out#*$'\001'}"
  return 0
}

_wtm_stamp_ok() {  # <stamp>: YYYY-MM-DDTHH:MM:SSZ
  case "$1" in
    $_WT_D$_WT_D$_WT_D$_WT_D-$_WT_D$_WT_D-$_WT_D${_WT_D}T$_WT_D$_WT_D:$_WT_D$_WT_D:$_WT_D${_WT_D}Z) return 0 ;;
  esac
  return 1
}

# _wtm_branch_check: the branch's name may be recorded (the text checks, at most 200 B); exit 3 else
_wtm_branch_check() {
  local w
  w="$(_wtm_textbad "$WT_BRANCH")"
  [ -z "$w" ] || refuse "team focus: the branch's name holds $w; a focus file records it, so it is refused here. Nothing was written."
  [ ${#WT_BRANCH} -le 200 ] || refuse "team focus: the branch's name is over 200 B; a focus file records it. Nothing was written."
}

# _wtm_focus_write <utc> <line> [<line>]: the task-branch write under the lock the caller holds
# (header: focus). Prints what it did; WTM_WROTE says whether it wrote.
_wtm_focus_write() {
  local utc="$1" l1="$2" l2="${3:-}" rel f dir cap size old new
  rel="$(_wtm_focus_rel)"
  f="$WIKI_TOP/$rel"
  dir="${f%/*}"
  WTM_WROTE=false
  _wtm_no_links "$WIKI_TOP" "$rel"
  [ ! -e "$f" ] || wiki_regular_file "$f" || refuse "team focus: $(_wtm_say 400 "$rel") is not a regular file. Nothing was written."
  _wtm_render "$WTM_ME" "$WT_BRANCH" "$utc" "$l1" "$l2" > "$RT/focus.new" || internal_error "filling the focus template failed"
  wiki_budgets_load; wiki_budget cap wiki-record focus
  size="$(LC_ALL=C wc -c < "$RT/focus.new" | tr -d ' ')"
  [ "$size" -le "$cap" ] || refuse "team focus: the focus file would be $size B, over its $cap B budget (wiki-record focus); shorten the focus. Nothing was written."
  rm -f -- "$RT/focus.raw"
  if [ -e "$f" ]; then
    cp -p -- "$f" "$RT/focus.raw" || internal_error "cannot read $(_wtm_say 400 "$f")"
    old="$(strip_cr "$RT/focus.raw" | LC_ALL=C awk -v BINMODE=3 '/^## / { s = ($0 == "## Focus"); next } s && /^- / { print }')"
    new="$(LC_ALL=C awk -v BINMODE=3 '/^## / { s = ($0 == "## Focus"); next } s && /^- / { print }' < "$RT/focus.new")"
    if [ "$old" = "$new" ] && [ "$(_wt_fm_get "$RT/focus.raw" developer_key)" = "$WTM_ME" ] && [ "$(_wt_fm_get "$RT/focus.raw" branch)" = "$WT_BRANCH" ]; then
      echo "focus unchanged in $(_wtm_say 400 "$rel") ($(_wtm_say 40 "$(strip_cr "$RT/focus.raw" | LC_ALL=C sed -n 's/^updated: //p' | head -1)"))"
      return 0
    fi
  fi
  mkdir -p -- "$dir" || internal_error "cannot create $(_wtm_say 400 "$dir")"
  _wtm_no_links "$WIKI_TOP" "$rel"
  set -- "developer_key: $WTM_ME" "branch: $WT_BRANCH" "- $l1" "updated: $utc"
  [ -n "$l2" ] && set -- "$@" "- $l2"
  _wiki_write_tmp "$f" < "$RT/focus.new" || internal_error "the write did not land in $(_wtm_say 400 "$f"); see above"
  [ -z "$(_wiki_missing_lines "$WIKI_TMP" "$@")" ] || { _wt_tmp_drop; internal_error "the new text of $(_wtm_say 400 "$rel") misses a line; nothing was written"; }
  if [ -e "$RT/focus.raw" ]; then
    cmp -s -- "$f" "$RT/focus.raw" || { _wt_tmp_drop; internal_error "$(_wtm_say 400 "$rel") changed while this write was prepared; nothing was written: run the command again"; }
  else
    [ ! -e "$f" ] || { _wt_tmp_drop; internal_error "$(_wtm_say 400 "$rel") appeared while this write was prepared; nothing was written: run the command again"; }
  fi
  _wt_lock_mine || { _wt_tmp_drop; internal_error "the lock on the focus files of $WTM_ME is no longer this run's (it was broken as stale); nothing was written: run the command again"; }
  _wiki_rename_tmp "$f" || internal_error "the write did not land in $(_wtm_say 400 "$f"); see above"
  wiki_reread_check "$f" "$@" || internal_error "$(_wtm_say 400 "$f") was written, but reading it back misses a line (above)"
  WTM_WROTE=true
  echo "focus written to $(_wtm_say 400 "$rel") (updated $utc); memory commit:"
  echo "  git -C $(_wt_q "$WIKI_TOP") add -- $(_wt_q "$rel") && git -C $(_wt_q "$WIKI_TOP") commit -m $(_wt_q "docs(memory): focus $WTM_ME") -- $(_wt_q "$rel")"
  return 0
}

# _wtm_pending_drop: under the lock, removes the pending file only when it still holds the bytes read
_wtm_pending_drop() {
  [ -n "$WTM_PFILE" ] && [ -e "$RT/pending.raw" ] && wiki_regular_file "$WTM_PFILE" || return 0
  if cmp -s -- "$WTM_PFILE" "$RT/pending.raw"; then
    rm -f -- "$WTM_PFILE" || internal_error "cannot remove $(_wtm_say 400 "$WTM_PFILE")"
    return 0
  fi
  echo "(a pending focus line was kept meanwhile; it stays: $(_wtm_say 400 "$WTM_PFILE"))"
  return 1
}

# _wtm_orphans <this branch's file, relative>: $RT/orphans, "<relative path><TAB><branch>" for the
# developer's own focus files in this checkout that a renamed or deleted branch left behind: a
# regular file under _team/<key>/, not this branch's, whose frontmatter names developer_key <key>
# and a branch whose slug is the file's name, that branch no local branch and no remote-tracking
# branch of any remote; and only one THIS branch's own work added (committed since it left its
# base, git diff --diff-filter=A <merge-base>, or not committed yet) and no base's tree holds. A
# file that came from a base is left alone: a branch alive elsewhere (another clone, a remote ref
# pruned or never fetched) still owns it, and its own close-out clears it. (A file brought in by an
# unmerged branch this one was cut from is, to git, this branch's addition.) Another key's file, or one whose branch: is missing or does not match its
# name, is never touched.
_wtm_orphans() {
  local dir rel f b nm refs mb ok
  : > "$RT/orphans"; : > "$RT/orph.c"
  rel="$WIKI_TOP_REL/_team/$WTM_ME"
  dir="$WIKI_TOP/$rel"
  [ -d "$dir" ] && _wtm_dir_ok "$WIKI_TOP" "$rel" || return 0
  : > "$RT/orph.files"
  for f in "$dir"/*.md; do
    [ "$rel/${f##*/}" != "$1" ] || continue
    wiki_regular_file "$f" && printf '%s\n' "$f" >> "$RT/orph.files"
  done
  [ -s "$RT/orph.files" ] || return 0
  # each file's frontmatter: its first developer_key and branch (one awk per candidate: few)
  while IFS= read -r f; do
    WTM_K="$WTM_ME" LC_ALL=C awk -v BINMODE=3 '
      { sub(/\r$/, "") }
      NR == 1 { if ($0 != "---") exit; fm = 1; next }
      fm && $0 == "---" { if (dk == ENVIRON["WTM_K"] && hb && br != "") print br; exit }
      fm { k = $0; sub(/:.*$/, "", k); v = $0; if (index(v, ":")) sub(/^[^:]*:[ \t]*/, "", v); else v = ""; sub(/[ \t]+$/, "", v)
           if (k == "developer_key" && !hd) { hd = 1; dk = v } else if (k == "branch" && !hb) { hb = 1; br = v } }' "$f" > "$RT/orph.b" 2> /dev/null || continue
    IFS= read -r b < "$RT/orph.b" || continue
    [ -n "$b" ] && printf '%s\t%s\n' "$f" "$b" >> "$RT/orph.c"
  done < "$RT/orph.files"
  [ -s "$RT/orph.c" ] || return 0
  wiki_bases_load || internal_error "cannot read the bases (git's message is above)"
  wiki_head_base_find || internal_error "cannot read HEAD and the bases (git's message is above)"
  [ -n "$HEAD_BASE" ] && [ "$HEAD_BASE_HOW" != unborn ] || return 0
  mb="$(wiki_git merge-base "$HEAD_BASE" HEAD 2> /dev/null)" || return 0
  { wiki_git diff --name-only --no-renames --diff-filter=A "$mb" -- "$rel/" &&
    wiki_git ls-files --others --exclude-standard -- "$rel/"; } > "$RT/orph.own" || internal_error "git diff failed (what this branch added under $rel)"
  : > "$RT/orph.base"
  for b in $BASE_REFS; do
    wiki_git ls-tree -r --name-only "$b" -- "$rel/" >> "$RT/orph.base" || internal_error "git ls-tree failed ($(_wtm_say 200 "$b"))"
  done
  ok="$(LC_ALL=C awk -v BINMODE=3 'FILENAME == ARGV[1] { b[$0] = 1; next } !($0 in b)' "$RT/orph.base" "$RT/orph.own")" || internal_error "reading what this branch added failed"
  [ -n "$ok" ] || return 0
  refs="$(wiki_git for-each-ref --format='%(refname)' refs/heads refs/remotes)" || internal_error "git for-each-ref failed (the branches)"
  while IFS="$WIKI_TAB" read -r f b; do
    _wtm_slug "$b"
    nm="${f##*/}"
    [ "$nm" = "$WTM_SLUG.md" ] || continue
    case "$WIKI_NL$ok$WIKI_NL" in *"$WIKI_NL$rel/$nm$WIKI_NL"*) ;; *) continue ;; esac
    if WTM_B="$b" WTM_R="$WIKI_REMOTES" LC_ALL=C awk -v BINMODE=3 '
         BEGIN { b = ENVIRON["WTM_B"]; n = split(ENVIRON["WTM_R"], r, "\n") }
         $0 == "refs/heads/" b { f = 1; exit }
         { for (i = 1; i <= n; i++) if (r[i] != "" && $0 == "refs/remotes/" r[i] "/" b) { f = 1; exit } }
         END { exit !f }' <<ORPH_EOF
$refs
ORPH_EOF
    then continue; fi
    printf '%s\t%s\n' "$rel/$nm" "$b" >> "$RT/orphans"
  done < "$RT/orph.c"
  return 0
}

_wtm_cmd_focus() {
  local a l1="" l2="" n=0 mode=text raw1="" raw2="" seen_end=false here hs cb="" want=false
  for a in "$@"; do
    if [ "$want" = true ]; then want=false; cb="$a"; [ -n "$a" ] || usage_error "team focus --clear: --branch needs a branch"; continue; fi
    if [ "$seen_end" = false ]; then
      case "$a" in
        --) seen_end=true; continue ;;
        --flush|--clear) [ "$mode" = text ] || usage_error "team focus takes one of a text, --flush and --clear"; mode="${a#--}"; continue ;;
        --branch) [ -z "$cb" ] || usage_error "team focus --clear: --branch is given twice"; want=true; continue ;;
        -*) usage_error "team focus: an unknown option (focus \"<text>\" [\"<second line>\"], focus --flush, focus --clear [--branch <branch>]; -- before a text that starts with -)" ;;
      esac
    fi
    n=$((n + 1))
    case "$n" in 1) raw1="$a" ;; 2) raw2="$a" ;; *) usage_error "team focus: at most two lines" ;; esac
  done
  [ "$want" = false ] || usage_error "team focus --clear: --branch needs a branch"
  [ -z "$cb" ] || [ "$mode" = clear ] || usage_error "team focus: --branch goes with --clear"
  [ -z "$cb" ] || _wt_secret branch "$cb"
  if [ "$mode" != text ]; then
    [ "$n" -eq 0 ] || usage_error "team focus --$mode takes no text"
  else
    [ "$n" -ge 1 ] || usage_error "team focus: usage: team focus \"<text>\" [\"<second line>\"] | team focus --flush | team focus --clear"
    _wtm_text l1 "focus" "$raw1"
    [ "$n" -lt 2 ] || _wtm_text l2 "second focus line" "$raw2"
  fi
  _wtm_need_wiki focus
  wiki_rt; _wtm_clock
  _wtm_cfg
  if [ -z "$WTM_ME" ]; then
    if [ -n "$WTM_ME_RAW" ]; then refuse "team focus: sumela.devKey is not a key ([a-z0-9-], at most 40): team key --detect, then team key --write <key>. Nothing was written."; fi
    refuse "team focus: sumela.devKey is not set, so the focus file has no place: team key --detect, then team key --write <key>. Nothing was written."
  fi
  _wt_branch_state
  if [ "$WT_TASKBR" = true ]; then _wtm_slug "$WT_BRANCH"; fi
  if [ "$mode" = clear ]; then
    [ "$WT_TASKBR" = true ] || refuse "team focus --clear: this is no task branch ($(_wtm_here)); only a task branch has a focus file. Nothing was changed."
    [ -z "$cb" ] || _wtm_slug "$cb"
    _wtm_lock "team-$WTM_ME" "the focus files of $WTM_ME"
    here="$(_wtm_focus_rel)"
    _wtm_no_links "$WIKI_TOP" "$here"
    if [ -e "$WIKI_TOP/$here" ] && ! wiki_regular_file "$WIKI_TOP/$here"; then
      refuse "team focus --clear: $(_wtm_say 400 "$here") is not a regular file. Nothing was changed."
    fi
    if [ -n "$cb" ]; then
      : > "$RT/orphans"
      if [ -e "$WIKI_TOP/$here" ] && ! strip_cr "$WIKI_TOP/$here" | WTM_K="$WTM_ME" WTM_B="$cb" LC_ALL=C awk -v BINMODE=3 '
           NR == 1 { if ($0 != "---") exit; next }
           $0 == "---" { exit }
           /^developer_key:/ && !k++ { v = $0; sub(/^developer_key:[ \t]*/, "", v); sub(/[ \t]+$/, "", v); dk = (v "" == ENVIRON["WTM_K"]) }
           /^branch:/ && !b++ { v = $0; sub(/^branch:[ \t]*/, "", v); sub(/[ \t]+$/, "", v); br = (v "" == ENVIRON["WTM_B"]) }
           END { exit !(dk && br) }'; then
        refuse "team focus --clear: $(_wtm_say 400 "$here") does not name $WTM_ME (developer_key:) and $(_wtm_say 200 "$cb") (branch:), so it is not cleared. Nothing was changed."
      fi
    else _wtm_orphans "$here"; fi
    if [ ! -e "$WIKI_TOP/$here" ] && [ ! -s "$RT/orphans" ]; then
      _wt_unlock; echo "team focus --clear: nothing to clear ($(_wtm_say 400 "$here") does not exist)"; return 0
    fi
    : > "$RT/cleared"
    if [ -e "$WIKI_TOP/$here" ]; then
      rm -f -- "$WIKI_TOP/$here" || internal_error "cannot remove $(_wtm_say 400 "$here")"
      printf '%s\n' "$here" >> "$RT/cleared"
      echo "focus cleared: $(_wtm_say 400 "$here") removed"
    fi
    while IFS="$WIKI_TAB" read -r a hs; do
      [ -n "$a" ] || continue
      rm -f -- "$WIKI_TOP/$a" || internal_error "cannot remove $(_wtm_say 400 "$a")"
      printf '%s\n' "$a" >> "$RT/cleared"
      echo "focus cleared: $(_wtm_say 400 "$a") removed too: its branch $(_wtm_say 200 "$hs") is no local or remote-tracking branch any more"
    done < "$RT/orphans"
    _wt_unlock
    hs=""
    while IFS= read -r a; do
      if wiki_git ls-files --error-unmatch -- "$a" > /dev/null 2>&1; then hs="$hs $(_wt_q "$a")"; else echo "($(_wtm_say 400 "$a") was never committed)"; fi
    done < "$RT/cleared"
    if [ -n "$hs" ]; then
      echo "memory commit:"
      echo "  git -C $(_wt_q "$WIKI_TOP") add --$hs && git -C $(_wt_q "$WIKI_TOP") commit -m $(_wt_q "docs(memory): clear focus $WTM_ME") --$hs"
    fi
    return 0
  fi
  if [ "$mode" = flush ]; then
    _wtm_pending_read
    if [ -z "$WTM_PFILE" ] || [ ! -e "$RT/pending.raw" ]; then echo "team focus --flush: nothing pending"; return 0; fi
    hs="$(_wtm_say 400 "$WTM_PFILE")"
    [ "$WTM_P_KEY" = "$WTM_ME" ] || refuse "team focus --flush: the pending focus was kept for $(_wtm_say 40 "${WTM_P_KEY:-no key}"), not for $WTM_ME (sumela.devKey); run team focus again to replace it. It stays pending ($hs)."
    _wtm_stamp_ok "$WTM_P_UPD" || refuse "team focus --flush: the pending focus in $hs has no valid stamp; run team focus again to replace it, or remove that file. Nothing was written."
    [ ! "$WTM_P_UPD" \> "$WT_NOW1" ] || refuse "team focus --flush: the pending focus in $hs is stamped after tomorrow; run team focus again to replace it, or remove that file. Nothing was written."
    [ -n "$WTM_P_L1" ] || refuse "team focus --flush: the pending focus in $hs holds no line; run team focus again, or remove that file. Nothing was written."
    _wtm_text l1 "pending focus" "$WTM_P_L1"
    [ -z "$WTM_P_L2" ] || _wtm_text l2 "pending second focus line" "$WTM_P_L2"
    [ "$WT_TASKBR" = true ] || refuse "team focus --flush: this is no task branch ($(_wtm_here)); the focus stays pending until a run on a task branch. Nothing was written."
    _wtm_branch_check
    _wtm_claim_gate "focus --flush"
    _wtm_lock "team-$WTM_ME" "the focus files of $WTM_ME"
    here="$WIKI_TOP/$(_wtm_focus_rel)"
    if wiki_regular_file "$here"; then
      a="$(strip_cr "$here" | LC_ALL=C awk -v BINMODE=3 '/^## / { s = ($0 == "## Focus"); next } s && /^updated: / { print substr($0, 10); exit }')"
      if _wtm_stamp_ok "$a" && [ "$a" \> "$WTM_P_UPD" ]; then
        if _wtm_pending_drop; then echo "team focus --flush: this branch's focus ($a) is newer than the pending one ($WTM_P_UPD); the pending one was dropped, nothing written"; fi
        _wt_unlock
        return 0
      fi
    fi
    _wtm_focus_write "$WTM_P_UPD" "$l1" "$l2"
    if _wtm_pending_drop; then
      if [ "$WTM_WROTE" = true ]; then echo "(the pending focus of $WTM_P_UPD is written; it is no longer pending)"
      else echo "(the pending focus of $WTM_P_UPD held what the file holds; it is no longer pending)"; fi
    fi
    _wt_unlock
    return 0
  fi
  if [ "$WT_TASKBR" != true ]; then
    _wtm_state_dir
    [ "$WIKI_STATE_DIR" != - ] ||
      refuse "team focus: this is no task branch, and the developer's state directory, where the line would wait, cannot be found (${WIKI_STATE_WHY:-}). Nothing was written."
    WTM_PFILE="$WIKI_STATE_DIR/team-focus-pending"
    _wtm_lock "team-$WTM_ME" "the focus files of $WTM_ME"
    { printf 'key\t%s\nupdated\t%s\nline\t%s\n' "$WTM_ME" "$WT_NOW" "$l1"; [ -z "$l2" ] || printf 'line\t%s\n' "$l2"; } |
      sumela_state_write --root "$WIKI_ROOT" team-focus-pending || internal_error "cannot write $(_wtm_say 400 "$WTM_PFILE")"
    _wt_unlock
    echo "focus kept, not written: $(_wtm_here), and a focus file is written only on a task branch. It waits in $(_wtm_say 400 "$WTM_PFILE") and is written by the next memory commit on a task branch (team focus --flush there)."
    return 0
  fi
  _wtm_branch_check
  _wtm_claim_gate focus
  _wtm_lock "team-$WTM_ME" "the focus files of $WTM_ME"
  _wtm_pending_read
  _wtm_focus_write "$WT_NOW" "$l1" "$l2"
  if [ -e "$RT/pending.raw" ] && _wtm_pending_drop; then
    echo "(a pending focus of $(_wtm_say 40 "${WTM_P_UPD:-an unknown time}") was dropped: this one supersedes it)"
  fi
  _wt_unlock
  return 0
}

# --- Early visibility (task attach, at the integration step) [RT-05] ---------------------------------

# wiki_team_push_offer <worktree> <branch> <key>: EARLY VISIBILITY (header). 0 always (a git failure
# exits 1).
wiki_team_push_offer() {
  local wt="$1" br="$2" key="$3" v rc remote="" src="" r tip rtip why="" bad
  v="$(wiki_git config --get sumela.pushOnAttach)"; rc=$?
  [ "$rc" -le 1 ] || internal_error "git config failed (exit $rc) reading sumela.pushOnAttach"
  case "$v" in
    ''|off) return 0 ;;
    offer) ;;
    *) wiki_notice team-push "sumela.pushOnAttach is '$(_wtm_say 40 "$v")', neither offer nor off: nothing is offered"; return 0 ;;
  esac
  wiki_bases_load || internal_error "cannot read the bases (git's message is above)"
  for v in "branch.$br.pushRemote" remote.pushDefault "branch.$br.remote"; do
    r="$(wiki_git config --get "$v")"; rc=$?
    [ "$rc" -le 1 ] || internal_error "git config failed (exit $rc) reading a remote setting"
    if [ -n "$r" ] && [ "$r" != . ]; then remote="$r"; src="$v"; break; fi
  done
  if [ -z "$remote" ] && [ -n "$FIRST_BASE" ]; then
    while IFS= read -r r; do
      [ -n "$r" ] || continue
      case "$FIRST_BASE" in "refs/remotes/$r/"*) [ ${#r} -gt ${#remote} ] && remote="$r" ;; esac
    done <<EOF
$WIKI_REMOTES
EOF
    [ -z "$remote" ] || src="the first base's remote"
  fi
  if [ -z "$remote" ]; then
    case "$WIKI_NL$WIKI_REMOTES" in *"${WIKI_NL}origin$WIKI_NL"*) remote=origin; src=origin ;; esac
  fi
  if [ -z "$remote" ] && [ "$(printf '%s' "$WIKI_REMOTES" | LC_ALL=C grep -c .)" = 1 ]; then remote="${WIKI_REMOTES%"$WIKI_NL"}"; src="the only remote"; fi
  if [ -z "$remote" ]; then wiki_notice team-push "sumela.pushOnAttach is offer, but this clone has no remote to push $(_wtm_say 80 "$br") to: nothing is offered"; return 0; fi
  tip="$(wiki_git rev-parse -q --verify "refs/heads/$br^{commit}")" || return 0
  case "$WIKI_NL$WIKI_REMOTES$WIKI_NL" in *"$WIKI_NL$remote$WIKI_NL"*) rtip="$(wiki_git rev-parse -q --verify "refs/remotes/$remote/$br^{commit}")" || rtip="" ;; *) rtip="" ;; esac
  [ "$tip" = "$rtip" ] && return 0
  # the command a user approves must be exactly what runs: only a remote git remote lists, never a
  # name that reads as an option, never text that prints otherwise than it runs (textbad())
  case "$WIKI_NL$WIKI_REMOTES$WIKI_NL" in
    *"$WIKI_NL$remote$WIKI_NL"*) ;;
    *) why="$(_wtm_say 200 "$src") names a remote this clone does not list (git remote)"
       wiki_notice team-push "sumela.pushOnAttach: $(_wtm_say 200 "$src") is '$(_wtm_say 80 "$remote")', which is no remote this clone lists (git remote): no push command is offered" ;;
  esac
  if [ -z "$why" ]; then
    case "$remote" in -*) why="the remote's name starts with '-'" ;; esac
    case "$br" in -*) why="the branch's name starts with '-'" ;; esac
  fi
  if [ -z "$why" ]; then
    bad="$(_wtm_textbad "$br")"; [ -z "$bad" ] || why="the branch's name holds $bad"
  fi
  if [ -z "$why" ]; then
    bad="$(_wtm_textbad "$remote")"; [ -z "$bad" ] || why="the remote's name holds $bad"
  fi
  if [ -z "$why" ]; then
    bad="$(_wtm_textbad "$wt")"; [ -z "$bad" ] || why="the worktree's path holds $bad"
  fi
  if [ -n "$why" ]; then
    echo "pushOnAttach: teammates see $key in the team view only once $(_wtm_say 80 "$br") is pushed. Nothing was pushed: nothing has left this machine. No command is offered: $why; ask the user to check it and push the branch by hand."
    return 0
  fi
  echo "pushOnAttach: teammates see $key in the team view only once $(_wtm_say 80 "$br") is pushed to $(_wtm_say 80 "$remote"). Nothing was pushed: nothing has left this machine. Ask the user; on a yes, run:"
  if [ -n "$rtip" ]; then
    echo "  git -C $(_wt_q "$wt") push $(_wt_q "$remote") $(_wt_q "$br")"
  else
    echo "  git -C $(_wt_q "$wt") push -u $(_wt_q "$remote") $(_wt_q "$br")"
  fi
  return 0
}

# --- The team view: sources --------------------------------------------------------------------------

# Names: kindof(<path>, <wiki prefix>) is T for <prefix>_tasks/<key>.md, F for
# <prefix>_team/<dev-key>/<slug>.md, "" for anything else; nameof(<path>, <kind>) is the task key or
# "<dev-key>/<slug>"; slugok(<file name>) a slug and .md
# lemit <file> <worktree> <kind> <blob> <mtime>: a worktree copy to read (a meta row), unless the
# bases, the refs or an earlier worktree gave the same (kind, name, blob): then one in this checkout
# marks that copy instead (L: the binding of my own task). A record also gives its place, every
# time: "W<TAB><name><TAB><blob><TAB><0: this checkout | 1><TAB><mtime><TAB><the worktree's place in
# git worktree list>" (the reader's own tasks bind as lib/wiki-task.sh binds). Needs TOP, seen[],
# WO[] (worktree -> place), meta, mk, wf.
_WTM_AWK_LOCEMIT='
function lemit(p, wt, k, b, m,   nm, loc, key) {
  nm = p; sub(/\.md$/, "", nm); if (k == "T") sub(/^.*\//, "", nm); else sub(/^.*\/_team\//, "", nm)
  loc = (wt == TOP) ? 1 : 0; key = k SUBSEP nm SUBSEP b
  if (k == "T") print "W\t" nm "\t" b "\t" (loc ? 0 : 1) "\t" (m + 0) "\t" (WO[wt] + 0) > wf
  if (key in seen) { if (loc) print "L\t" k "\t" nm "\t" b > mk; return }
  seen[key] = 1
  print ++nmeta "\t" k "\twt\t" wt "\t" nm "\t" b "\t" loc "\t" (loc ? 0 : 1) "\t" p > meta }
'
_WTM_AWK_NAMES='
function keyok(k) { return k ~ /^[a-z0-9][a-z0-9-]*$/ && length(k) <= 40 }
function slugok(n) { return n ~ /^[a-z0-9][a-z0-9-]*\.md$/ && length(n) <= 52 }
function kindof(p, pre,   r, n, i) {
  if (index(p, pre) != 1) return ""; r = substr(p, length(pre) + 1)
  if (index(r, "_tasks/") == 1) { n = substr(r, 8); if (n ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[a-z0-9][a-z0-9-]*\.md$/ && length(n) <= 63) return "T"; return "" }
  if (index(r, "_team/") == 1) { n = substr(r, 7); i = index(n, "/"); if (!i) return ""
    if (keyok(substr(n, 1, i - 1)) && slugok(substr(n, i + 1))) return "F"; return "" }
  return "" }
function nameof(p, k,   n) { n = p; sub(/\.md$/, "", n)
  if (k == "T") { sub(/^.*\//, "", n); return n }
  sub(/^.*\/_team\//, "", n); return n }'

# _WTM_AWK_PARSE: framed copies in (the frames of _wiki_frame_blobs "@<TAB>ref<TAB><n>" and of
# _wiki_frame_files "@<TAB>worktree<TAB><file>", then "|<line>"s); the first file is the meta table
# "<n> <T|F> <src> <where> <name> <blob> <local> <tier> <file or ->". One row per copy out:
#   T src where name blob local tier status owner_key updated updated-now title created cp-stamp
#     cp-branch cp-next future rank-date own-cp-stamp own-cp-branch own-cp-next      (21 fields)
#   F src where name blob local tier developer_key branch updated line line future     (13)
#   X src where name blob local tier            a record whose fields cannot be told apart (7)
# A record's fields are lib/wiki-task.sh's (_WT_AWK_FIELDS one(): status, owner_key, title, future,
# and updated, read twice: with the stamps up to now plus a day, and up to now); updated and
# updated-now that are not full stamps read as "-"; rank-date is lib/wiki-task.sh's own: the first
# 10 bytes of updated capped at now (one()'s last field), what its read view ranks a copy by within
# a tier, kept as it is for the reader's own tasks (THE TEAM VIEW). own-cp-*: the newest Continue
# Point line with each stamp capped at now (as lib/wiki-task.sh caps it; one past now plus a day
# ignored; on a tie the later stamp as written, then the first line), the next step of an own
# task's bound copy. The newest Continue Point line counts only
# stamps up to now. A tab in what this parse adds reads as \001 (san() prints "?" for both).
_WTM_AWK_PARSE='
function tabx(s) { gsub(/\t/, "\001", s); return s }
function fmv(s,   v) { v = s; if (index(v, ":")) sub(/^[^:]*:[ \t]*/, "", v); else v = ""; sub(/[ \t]+$/, "", v); return v }
function stampok(s) { return s ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z$/ }
function lastck(t,   i, k, n) { k = " \302\267 checkpoint: "; n = length(k); for (i = length(t) - n + 1; i > 0; i--) if (substr(t, i, n) == k) return i; return 0 }
function rec(m,   r, f, g, nf, i, s, sec, fm, ln, k, cr, br, sta, nx, bst, bbr, bnx, p, seen, save, up, upn, c, obst, oraw, obr, onx) {
  r = one(NL); nf = split(r, f, "\t")
  # a tab in task, status or owner_key: no row (one() of R1-19b gives it as \001; of R1-19, more fields)
  if (nf != 10 || index(f[1] f[2] f[3], "\001")) { print "X\t" m; return }
  save = now1; now1 = nowc; split(one(NL), g, "\t"); now1 = save
  up = stampok(f[5]) ? f[5] : "-"; upn = stampok(g[5]) ? g[5] : "-"
  cr = ""; fm = 0; ln = 0; sec = ""; split("", seen); bst = ""; bbr = ""; bnx = ""; br = ""; obst = ""; oraw = ""; obr = ""; onx = ""
  for (i = 1; i <= NL; i++) { s = L[i]; ln++
    if (ln == 1 && s == "---") { fm = 1; continue }
    if (fm) { if (s == "---") { fm = 0; continue }
      k = s; sub(/:.*$/, "", k); if (k in seen) continue; seen[k] = 1
      if (k == "created") cr = fmv(s); continue }
    if (s ~ /^## /) { sec = s; continue }
    if (sec != "## Continue Point") continue
    if (s ~ /^### /) { br = substr(s, 5); continue }
    if (s ~ /^- [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T/) {
      sta = substr(s, 3, 20); if (!stampok(sta)) continue
      nx = s; sub(/^- [^ ]+ \302\267 /, "", nx); p = lastck(nx); if (p) nx = substr(nx, 1, p - 1)
      if (now1 == "" || sta <= now1) { c = (sta > nowc) ? nowc : sta
        if (obst == "" || c > obst || (c == obst && sta > oraw)) { obst = c; oraw = sta; obr = br; onx = nx } }
      if (sta > nowc) continue
      if (bst == "" || sta > bst) { bst = sta; bbr = br; bnx = nx } } }
  print "T\t" m "\t" u8fix(f[2]) "\t" u8fix(f[3]) "\t" up "\t" upn "\t" f[8] "\t" tabx(u8fix(cr)) "\t" (bst == "" ? "-" : bst) "\t" (bst == "" ? "-" : tabx(u8fix(bbr))) "\t" (bst == "" ? "-" : tabx(u8fix(bnx))) "\t" u8fix(f[9]) "\t" substr(f[10], 1, 10) \
    "\t" (obst == "" ? "-" : obst) "\t" (obst == "" ? "-" : tabx(u8fix(obr))) "\t" (obst == "" ? "-" : tabx(u8fix(onx))) }
function foc(m,   i, s, ln, fm, sec, k, seen, dk, bn, up, l1, l2, nl, fut, hu) {
  dk = ""; bn = ""; up = ""; l1 = ""; l2 = ""; nl = 0; fm = 0; ln = 0; sec = ""; fut = "-"; hu = 0; split("", seen)
  for (i = 1; i <= NL; i++) { s = L[i]; ln++
    if (ln == 1 && s == "---") { fm = 1; continue }
    if (fm) { if (s == "---") { fm = 0; continue }
      k = s; sub(/:.*$/, "", k); if (k in seen) continue; seen[k] = 1
      if (k == "developer_key") dk = fmv(s); else if (k == "branch") bn = fmv(s); continue }
    if (s ~ /^## /) { sec = s; continue }
    if (sec != "## Focus") continue
    if (s ~ /^- / && nl < 2) { if (++nl == 1) l1 = substr(s, 3); else l2 = substr(s, 3); continue }
    if (!hu && s ~ /^updated:/) { hu = 1; up = fmv(s) } }
  if (!stampok(up)) up = "-"
  else if (now1 != "" && up > now1) { fut = up; up = "-" }
  print "F\t" m "\t" tabx(u8fix(dk)) "\t" tabx(u8fix(bn)) "\t" up "\t" tabx(u8fix(l1)) "\t" tabx(u8fix(l2)) "\t" fut }
function flush() { if (cn == "") return
  if (K[cn] == "T") rec(M[cn]); else foc(M[cn]); cn = "" }
BEGIN { FS = "\t" }
FILENAME == ARGV[1] { K[$1] = $2; M[$1] = $3 "\t" tabx($4) "\t" $5 "\t" $6 "\t" $7 "\t" $8; if ($9 != "-") P[$9] = $1; next }
/^@\t/ { flush(); x = substr($0, 3); kd = x; sub(/\t.*$/, "", kd); w = x; sub(/^[^\t]*\t/, "", w)
         cn = (kd == "ref") ? w : ((w in P) ? P[w] : ""); NL = 0; next }
/^\|/ { L[++NL] = substr($0, 2); next }
END { flush() }'

# _wtm_parse <meta> <framed> <out>: the rows (above), appended to <out>
_wtm_parse() {
  WT_CUR="" WT_NOW1="$WT_NOW1" WT_NOW="$WT_NOW" LC_ALL=C awk -v BINMODE=3 -v list=/dev/null -v batch= \
    "$_WT_AWK_U8$_WT_AWK_FIELDS$_WTM_AWK_PARSE" "$1" "$2" >> "$3" || internal_error "reading the records and focus files failed"
}

# _wtm_frame <meta> <what>: the copies the meta table names, framed: blobs through one cat-file
# --batch-check (a blob over WTM_MAXBLOB is left out: "O<TAB>meta" lines into $RT/oversize) and one
# cat-file (_wiki_frame_blobs), files through one read (_wiki_frame_files); exits 1 on a failure
_wtm_frame() {
  local blobs files
  blobs="$(LC_ALL=C awk -v BINMODE=3 -F '\t' '$9 == "-" { print $1 "\t" $6 }' < "$1")" || internal_error "reading $2 failed"
  if [ -n "$blobs" ]; then
    printf '%s\n' "$blobs" | LC_ALL=C awk -v BINMODE=3 -F '\t' '!s[$2]++ { print $2 }' > "$RT/frame.in" || internal_error "reading $2 failed"
    wiki_git cat-file --batch-check='%(objectname) %(objectsize)' < "$RT/frame.in" > "$RT/frame.sz" || internal_error "git cat-file --batch-check failed ($2)"
    blobs="$(LC_ALL=C awk -v BINMODE=3 -F '\t' -v max="$WTM_MAXBLOB" -v ov="$RT/oversize" 'FILENAME == ARGV[1] { split($0, a, " "); if (a[2] ~ /^[0-9]+$/) sz[a[1]] = a[2] + 0; next }
        $9 == "-" { if (($6 in sz) && sz[$6] > max) { if ($3 != "held") print "O\t" $3 "\t" $4 "\t" $5 "\t" sz[$6] >> ov; next } print $1 "\t" $6 }' "$RT/frame.sz" "$1")" ||
      internal_error "reading $2 failed"
  fi
  files="$(LC_ALL=C awk -v BINMODE=3 -F '\t' '$9 != "-" { print $9 }' < "$1")" || internal_error "reading $2 failed"
  if [ -n "$blobs" ]; then _wiki_frame_blobs "$blobs" || internal_error "cannot read $2 (git's message is above)"; fi
  if [ -n "$files" ]; then _wiki_frame_files "$files" || internal_error "cannot read $2 (the message above names it)"; fi
  return 0
}

# _wtm_feeds: WTM_FEEDS, the remotes whose refs feed the view (header: Sources), one per line, and
# WTM_HDR / WTM_SHDR, the headers that name them
_wtm_feeds() {
  local b r best names
  WTM_FEEDS=""
  for b in $BASE_REFS; do
    best=""
    while IFS= read -r r; do
      [ -n "$r" ] || continue
      case "$b" in "refs/remotes/$r/"*) [ ${#r} -gt ${#best} ] && best="$r" ;; esac
    done <<EOF
$WIKI_REMOTES
EOF
    [ -n "$best" ] && WTM_FEEDS="$WTM_FEEDS$best$WIKI_NL"
  done
  for r in $WTM_TEAMREMOTES; do
    case "$WIKI_NL$WIKI_REMOTES" in *"$WIKI_NL$r$WIKI_NL"*) WTM_FEEDS="$WTM_FEEDS$r$WIKI_NL" ;; esac
  done
  r="$WTM_FEEDS" WTM_FEEDS=""                # each once, in order
  while [ -n "$r" ]; do
    best="${r%%"$WIKI_NL"*}"; r="${r#*"$WIKI_NL"}"
    case "$WIKI_NL$WTM_FEEDS$WIKI_NL" in *"$WIKI_NL$best$WIKI_NL"*) ;; *) WTM_FEEDS="$WTM_FEEDS${WTM_FEEDS:+$WIKI_NL}$best" ;; esac
  done
  if [ -n "$WTM_FEEDS" ]; then
    names="$(_wtm_say 60 "${WTM_FEEDS//"$WIKI_NL"/ }")"
    if [ "$WTM_PULLREFS" = true ]; then names="pushed branches and pull requests of $names"; else names="pushed branches of $names"; fi
    WTM_HDR="as of base @ $WTM_FETCH; $names included, unauthenticated; local work is invisible"
    WTM_SHDR="team: as of base; $names, unauthenticated; local work is invisible"
  else
    WTM_HDR="as of base @ $WTM_FETCH; no pushed branches (no base is a remote's branch); local work is invisible"
    WTM_SHDR="team: as of base; no pushed branches; local work is invisible"
  fi
}

# _wtm_refs: $RT/refs.tsv "<ref><TAB><tree><TAB><p|l><TAB><date>": the candidate pushed refs (the
# feeding remotes, merged into no base, committed within 14 days and not after tomorrow, newest
# first; pull-request refs only when opted in), then every local branch merged into no base. From
# WTM_IN_REFS when the caller gave it, else one for-each-ref. $RT/refs.future counts the refs left
# out as dated after tomorrow.
_wtm_refs() {
  local nm="" b
  if [ -n "$WTM_IN_REFS" ]; then
    cp -- "$WTM_IN_REFS" "$RT/fer.out" || internal_error "cannot read $(_wtm_say 400 "$WTM_IN_REFS")"
  else
    for b in $BASE_REFS; do nm="$nm --no-merged=$b"; done
    # shellcheck disable=SC2086
    wiki_git for-each-ref --sort=-committerdate --format='%(refname)%09%(committerdate:unix)%09%(symref)%09%(tree)' $nm refs/heads refs/remotes > "$RT/fer.out" ||
      internal_error "git for-each-ref failed (the refs merged into no base)"
  fi
  WIKI_CB="$BASE_REFS" WTM_F="$WTM_FEEDS" LC_ALL=C awk -v BINMODE=3 -F '\t' -v cut="$((WTM_EPOCH - 14 * 86400))" -v top="$((WTM_EPOCH + 86400))" \
    -v pull="$WTM_PULLREFS" -v fut="$RT/refs.future" '
    BEGIN { n = split(ENVIRON["WIKI_CB"], b, " "); for (i = 1; i <= n; i++) base[b[i]] = 1
            n = split(ENVIRON["WTM_F"], f, "\n"); for (i = 1; i <= n; i++) if (f[i] != "") fr[++nf] = "refs/remotes/" f[i] "/" }
    $1 == "" || $3 != "" || ($1 in base) { next }
    $1 ~ /^refs\/remotes\// { ok = ""; for (i = 1; i <= nf; i++) if (index($1, fr[i]) == 1 && length(fr[i]) > length(ok)) ok = fr[i]
      if (ok == "") next
      s = substr($1, length(ok) + 1)
      if (pull != "true" && s ~ /^(pr|pull|mr|merge-requests)\//) next
      if ($2 + 0 > top) { nfut++; next }
      if ($2 + 0 >= cut) print $1 "\t" $4 "\tp\t" $2
      next }
    $1 ~ /^refs\/heads\// { l[++nl] = $1 "\t" $4 "\tl\t" $2 }
    END { for (i = 1; i <= nl; i++) print l[i]; print nfut + 0 > fut }' < "$RT/fer.out" > "$RT/refs.tsv" || internal_error "listing the refs failed"
}

# _wtm_base: $RT/rows.base, the rows of every base's records and focus files, from the cache when it
# matches and every row passes (header: CACHES)
_wtm_base() {
  local key="" r t i=0 trees e cache="" ok=false ver="" from
  set -- $WIKI_BASES_TREES
  for r in $BASE_REFS; do
    i=$((i + 1)); eval "t=\${$i:-}"
    key="$key $r=$t"
  done
  if wiki_regular_file "$WIKI_TOOL_ROOT/.sumela/VERSION"; then IFS= read -r ver < "$WIKI_TOOL_ROOT/.sumela/VERSION" || :; fi
  ver="${ver%$'\r'}"; ver="${ver#$'\357\273\277'}"
  key="sumela-wiki team cache$WIKI_TAB$WTM_CACHE_FORMAT$WIKI_TAB${ver:--}$WIKI_TAB$WIKI_TOP_REL$WIKI_TAB${key# }"
  if _wtm_cache_dir; then cache="$WTM_GITPATH/team-cache.tsv"; fi
  _wtm_seed team-cache.tsv
  for from in ${cache:+"$cache"} ${WTM_SEED:+"$WTM_SEED"}; do
    [ "$ok" = false ] && wiki_regular_file "$from" || continue
    if WTM_KEY="$key" WIKI_CB="$BASE_REFS" LC_ALL=C awk -v BINMODE=3 -F '\t' "$_WTM_AWK_NAMES"'
         function st(s) { return s == "-" || s ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z$/ }
         BEGIN { n = split(ENVIRON["WIKI_CB"], b, " "); for (i = 1; i <= n; i++) base[b[i]] = 1 }
         NR == 1 { if (index($0, ENVIRON["WTM_KEY"] "\t") != 1) exit 1; want = substr($0, length(ENVIRON["WTM_KEY"]) + 2); if (want !~ /^[0-9]+$/) exit 1; next }
         { rows++
           if ($1 == "P") { if (NF == 5 && $2 ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[a-z0-9][a-z0-9-]*$/ && length($2) <= 60 && $3 ~ /^[0-9a-f]+$/ && (length($3) == 40 || length($3) == 64) && $4 == "2" && ($5 in base)) next; exit 1 }
           if ($2 != "base" || !($3 in base) || $6 != "0" || $7 != "2" || $5 !~ /^[0-9a-f]+$/ || (length($5) != 40 && length($5) != 64)) exit 1
           if ($1 == "T" && NF == 21 && length($18) >= 1 && length($18) <= 10 && st($19) && ($19 == "-") == ($14 == "-") && $4 ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[a-z0-9][a-z0-9-]*$/ && length($4) <= 60 && st($10) && $10 == $11 && st($14) && $17 == "-") next
           if ($1 == "F" && NF == 13 && index($4, "/") && keyok(substr($4, 1, index($4, "/") - 1)) && slugok(substr($4, index($4, "/") + 1) ".md") && st($10) && $13 == "-") next
           if ($1 == "X" && NF == 7) next
           exit 1 }
         END { if (NR == 0 || rows != want) exit 1 }' < "$from"; then
      LC_ALL=C sed 1d "$from" > "$RT/rows.base" && ok=true
      if [ "$ok" = true ] && [ -n "$cache" ] && [ "$from" != "$cache" ]; then write_lf "$cache" < "$from" 2>/dev/null || :; fi
    fi
  done
  [ "$ok" = true ] && return 0
  trees="$(printf '%s\n' $WIKI_BASES_TREES | LC_ALL=C awk -v BINMODE=3 '$0 != "" && !s[$0]++')"
  case "$(printf '%s' "$trees" | head -1)" in
    ????????????????????????????????????????????????????????????????) e=6ef19b41225c5369f1c104d45d8d85efa9b057b53b14b4b9b939dd74decc5321 ;;
    *) e=4b825dc642cb6eb9a060e54bf8d69288fbee4904 ;;
  esac
  : > "$RT/rows.base"
  if [ -n "$trees" ]; then
    printf '%s\n' "$trees" | LC_ALL=C awk -v BINMODE=3 -v e="$e" '{ print e " " $0 }' > "$RT/base.din" || internal_error "reading the bases' trees failed"
    wiki_git diff-tree --stdin -r --raw --no-relative --no-renames -- "$WIKI_TOP_REL/_tasks/" "$WIKI_TOP_REL/_team/" < "$RT/base.din" > "$RT/base.dt" ||
      internal_error "git diff-tree failed (the bases' records)"
    : > "$RT/base.dup"
    WIKI_B="$BASE_REFS" WIKI_T="$WIKI_BASES_TREES" WTM_P="$WIKI_TOP_REL/" LC_ALL=C awk -v BINMODE=3 -v dup="$RT/base.dup" "$_WTM_AWK_NAMES"'
      BEGIN { nb = split(ENVIRON["WIKI_B"], b, " "); split(ENVIRON["WIKI_T"], tr, " "); pre = ENVIRON["WTM_P"] }
      /^[0-9a-f]+ [0-9a-f]+$/ { split($0, h, " "); t = h[2]; next }
      substr($0, 1, 1) != ":" { next }
      { tab = index($0, "\t"); p = substr($0, tab + 1); split(substr($0, 1, tab - 1), m, " ")
        if (m[2] != "100644" && m[2] != "100755") next
        k = kindof(p, pre); if (k == "") next
        c[t] = c[t] + 1; NM[t, c[t]] = k "\t" nameof(p, k); BL[t, c[t]] = m[4] }
      END { n = 0
        for (i = 1; i <= nb; i++) { t = tr[i]; for (j = 1; j <= c[t]; j++) { split(NM[t, j], q, "\t")
          if ((q[1], q[2], BL[t, j]) in seen) { if (q[1] == "T") print "P\t" q[2] "\t" BL[t, j] "\t2\t" b[i] > dup; continue }
          seen[q[1], q[2], BL[t, j]] = 1
          print ++n "\t" q[1] "\tbase\t" b[i] "\t" q[2] "\t" BL[t, j] "\t0\t2\t-" } } }' < "$RT/base.dt" > "$RT/base.meta" ||
      internal_error "reading the bases' records failed"
    if [ -s "$RT/base.meta" ]; then
      _wtm_frame "$RT/base.meta" "the bases' records" > "$RT/base.framed"
      _wtm_parse "$RT/base.meta" "$RT/base.framed" "$RT/rows.base"
    fi
    cat "$RT/base.dup" >> "$RT/rows.base" || internal_error "reading the bases' records failed"
  fi
  # the cache: never a row with a stamp past now (it would rank differently later), nor an oversized blob
  if [ -n "$cache" ] && [ ! -s "$RT/oversize" ] && ! WT_NOW="$WT_NOW" LC_ALL=C awk -v BINMODE=3 -F '\t' '($1 == "T" && ($17 != "-" || $10 != $11)) || ($1 == "F" && ($13 != "-" || ($10 != "-" && $10 > ENVIRON["WT_NOW"]))) { f = 1; exit } END { exit !f }' < "$RT/rows.base"; then
    { printf '%s\t%s\n' "$key" "$(LC_ALL=C awk -v BINMODE=3 'END { print NR }' < "$RT/rows.base")"; cat "$RT/rows.base"; } | write_lf "$cache" 2>/dev/null || :
  fi
  return 0
}

# _wtm_ref_rows: the rows of what the windowed refs' own commits changed (header: Sources); $RT/rows.ref.
# For WTM_OWN_OUT also $RT/rows.held: git names one ref per commit, so a local branch whose commits a
# pushed ref holds too (it was pushed) has no row there; these are the copies such branches hold of the
# records any ref changed, read in the same calls (source "held") [R1-21 review: B1]
_wtm_ref_rows() {
  local b bt
  : > "$RT/rows.ref"; : > "$RT/rows.held"; : > "$RT/attr.tsv"; : > "$RT/refs.win"; : > "$RT/held.tr"
  [ -s "$RT/refs.tsv" ] || return 0
  { LC_ALL=C cut -f1 "$RT/refs.tsv"; for b in $BASE_REFS; do printf '^%s\n' "$b"; done; } > "$RT/log.revs"
  wiki_git log --stdin --no-renames --name-only --source --format='%x01%S' -- "$WIKI_TOP_REL/_tasks/" "$WIKI_TOP_REL/_team/" < "$RT/log.revs" > "$RT/log.out" ||
    internal_error "git log failed (the records the refs changed)"
  # attributed files; then the window: the WTM_CAP newest pushed refs that changed one, every local branch
  WTM_P="$WIKI_TOP_REL/" LC_ALL=C awk -v BINMODE=3 -F '\t' -v cap="$WTM_CAP" -v win="$RT/refs.win" "$_WTM_AWK_NAMES"'
    BEGIN { pre = ENVIRON["WTM_P"] }
    FILENAME == ARGV[1] { if ($0 ~ /^\001/) { cur = substr($0, 2); next }
      if ($0 == "" || cur == "") next
      if (kindof($0, pre) != "" && !s[cur, $0]++) { na[cur]++; A[cur, na[cur]] = $0 }; next }
    { if (!(($1) in na)) next
      if ($3 == "p") { if (++np > cap) next }
      print > win
      for (i = 1; i <= na[$1]; i++) print $1 "\t" A[$1, i] }' "$RT/log.out" "$RT/refs.tsv" > "$RT/attr.tsv" ||
    internal_error "reading git log failed"
  if [ -n "$WTM_OWN_OUT" ]; then
    LC_ALL=C awk -v BINMODE=3 -v t="$WIKI_TOP_REL/_tasks/" '!/^\001/ && index($0, t) == 1 && !s[$0]++' < "$RT/log.out" > "$RT/held.p" &&
      LC_ALL=C awk -v BINMODE=3 -F '\t' -v some="$( [ -s "$RT/held.p" ] && echo 1)" 'some && $3 == "l"' < "$RT/refs.tsv" > "$RT/held.tr" || internal_error "reading git log failed"
  fi
  [ -s "$RT/attr.tsv" ] || : > "$RT/refs.win"
  [ -s "$RT/attr.tsv" ] || [ -s "$RT/held.tr" ] || return 0
  bt="${WIKI_BASES_TREES%% *}"
  LC_ALL=C awk -v BINMODE=3 -F '\t' 'FILENAME == ARGV[1] { t[$1] = $2; next } FILENAME == ARGV[2] { print t[$1]; next } { print $2 }' "$RT/refs.win" "$RT/attr.tsv" "$RT/held.tr" |
    LC_ALL=C awk -v BINMODE=3 -v b="$bt" '$0 != "" && !s[$0]++ { print b " " $0 }' > "$RT/ref.din" ||
    internal_error "reading the refs' trees failed"
  wiki_git diff-tree --stdin -r --raw --no-relative --no-renames -- "$WIKI_TOP_REL/_tasks/" "$WIKI_TOP_REL/_team/" < "$RT/ref.din" > "$RT/ref.dt" ||
    internal_error "git diff-tree failed (the refs' records)"
  WTM_P="$WIKI_TOP_REL/" LC_ALL=C awk -v BINMODE=3 -F '\t' "$_WTM_AWK_NAMES"'
    BEGIN { pre = ENVIRON["WTM_P"] }
    FILENAME == ARGV[1] { t[$1] = $2; kd[$1] = $3; next }
    FILENAME == ARGV[2] { if ($0 ~ /^[0-9a-f]+ [0-9a-f]+$/) { split($0, h, " "); tr = h[2]; next }
      if (substr($0, 1, 1) != ":") next
      split($1, m, " "); if (m[2] != "100644" && m[2] != "100755") next
      bl[tr, $2] = m[4]; next }
    FILENAME == ARGV[3] { k = kindof($2, pre); x = t[$1]; at[$1, $2] = 1
      if (!((x, $2) in bl)) next
      print ++n "\t" k "\t" (kd[$1] == "p" ? "ref" : "head") "\t" $1 "\t" nameof($2, k) "\t" bl[x, $2] "\t0\t4\t-"; next }
    FILENAME == ARGV[4] { if (kindof($0, pre) == "T") hp[++nh] = $0; next }
    { for (i = 1; i <= nh; i++) if (!(($1, hp[i]) in at) && (($2, hp[i]) in bl)) print ++n "\tT\theld\t" $1 "\t" nameof(hp[i], "T") "\t" bl[$2, hp[i]] "\t0\t4\t-" }' \
    "$RT/refs.win" "$RT/ref.dt" "$RT/attr.tsv" "$([ -s "$RT/held.tr" ] && echo "$RT/held.p" || echo /dev/null)" "$RT/held.tr" > "$RT/ref.meta" || internal_error "reading the refs' records failed"
  [ -s "$RT/ref.meta" ] || return 0
  _wtm_frame "$RT/ref.meta" "the refs' records" > "$RT/ref.framed"
  _wtm_parse "$RT/ref.meta" "$RT/ref.framed" "$RT/rows.ref"
  [ -s "$RT/held.tr" ] || return 0
  LC_ALL=C awk -v BINMODE=3 -F '\t' -v h="$RT/rows.held" '$2 == "held" { print > h; next } { print }' < "$RT/rows.ref" > "$RT/rows.ref2" && mv -f -- "$RT/rows.ref2" "$RT/rows.ref" ||
    internal_error "reading the refs' records failed"
}

# _wtm_held_out: the places in $RT/rows.held of the reader's own tasks, into WTM_OWN_OUT (header)
_wtm_held_out() {
  [ -n "$WTM_OWN_OUT" ] && [ -n "$WTM_ME" ] && [ -s "$RT/rows.held" ] || return 0
  WTM_ME="$WTM_ME" WTM_NOWE="$WTM_EPOCH" LC_ALL=C awk -v BINMODE=3 -F '\t' -v OFS='\t' 'BEGIN { me = ENVIRON["WTM_ME"]; now = ENVIRON["WTM_NOWE"] + 0 }
    FILENAME == ARGV[1] { sec[$1] = (now > 0 && $4 + 0 > now) ? now : $4 + 0; next }
    FILENAME == ARGV[2] { own[$1] = 1; next }
    $1 != "T" { next }
    { if ($9 == me) own[$4] = 1; r[++n] = $0; next }
    END { for (i = 1; i <= n; i++) { split(r[i], f, "\t"); if (f[4] in own) print f[4], "h", f[3], f[5], f[8], f[9], f[11], f[18], sec[f[3]], f[19], f[20], f[21], f[12] } }' \
    "$RT/held.tr" "$WTM_OWN_OUT" "$RT/rows.held" > "$RT/held.out" && cat "$RT/held.out" >> "$WTM_OWN_OUT" || internal_error "reading the refs' records failed"
}

# _wtm_worktree_list: $RT/wt.tsv "<path><TAB><branch ref or ->" from WTM_IN_WORKTREES or git
_wtm_worktree_list() {
  if [ -n "$WTM_IN_WORKTREES" ]; then
    wiki_rt
    LC_ALL=C awk -v BINMODE=3 '/^worktree / { if (p != "") print p "\t" b; p = substr($0, 10); b = "-"; next }
      /^branch / { b = substr($0, 8); next } /^bare$/ { p = "" } END { if (p != "") print p "\t" b }' < "$WTM_IN_WORKTREES" > "$RT/wt.tsv" ||
      internal_error "cannot read $(_wtm_say 400 "$WTM_IN_WORKTREES")"
  else
    _wt_worktrees
  fi
}

# _wtm_stat_guess: WTM_STATFL, the stat flavor (gnu: stat -c; bsd: stat -f), guessed from the
# shell's OSTYPE without a process (a stat that refuses it is probed: _wtm_stat_files); probed when
# OSTYPE says nothing
_wtm_stat_guess() {
  [ -n "$WTM_STATFL" ] && return 0
  case "${OSTYPE:-}" in
    darwin*|*bsd*|dragonfly*) WTM_STATFL=bsd ;;
    linux*|msys*|cygwin*|*gnu*) WTM_STATFL=gnu ;;
    *) _wtm_stat_probe ;;
  esac
}
_wtm_stat_probe() {  # WTM_STATFL from stat itself: gnu, bsd, or none (neither works)
  if stat -c '%s' -- / > /dev/null 2>&1; then WTM_STATFL=gnu
  elif stat -f '%z' -- / > /dev/null 2>&1; then WTM_STATFL=bsd
  else WTM_STATFL=none; fi
}
_wtm_stat_run() {  # <dir>...: "<size> <mtime> <path>" per record or focus file into $RT/loc.stat
  if [ "$WTM_STATFL" = gnu ]; then find "$@" -maxdepth 1 -type f -name '*.md' -exec stat -c '%s %Y %n' -- {} + > "$RT/loc.stat" 2> "$RT/loc.err"
  else find "$@" -maxdepth 1 -type f -name '*.md' -exec stat -f '%z %m %N' -- {} + > "$RT/loc.stat" 2> "$RT/loc.err"; fi
  [ $? -eq 0 ] && [ ! -s "$RT/loc.err" ]
}
# _wtm_stat_files <dir>...: $RT/loc.stat under the guessed flavor; when stat refuses it, the flavor
# is probed once and the run repeated; when no stat works, the files are listed without one (size
# and mtime 0: every file a miss, and WTM_STATFL=none: the stat cache is neither read nor written).
# A stat that fails never makes show fail.
_wtm_stat_files() {
  _wtm_stat_guess
  if [ "$WTM_STATFL" != none ] && _wtm_stat_run "$@"; then return 0; fi
  _wtm_stat_probe
  if [ "$WTM_STATFL" != none ] && _wtm_stat_run "$@"; then return 0; fi
  WTM_STATFL=none
  find "$@" -maxdepth 1 -type f -name '*.md' -print 2> /dev/null | LC_ALL=C awk -v BINMODE=3 '{ print "0 0 " $0 }' > "$RT/loc.stat" ||
    internal_error "listing the worktrees' files failed"
  return 0
}

# _wtm_local_rows: the reader's own files in every worktree, through the stat cache, and the pending
# focus (header: Sources); $RT/rows.local ("L" marks after the parsed rows)
_wtm_local_rows() {
  local wt br d dirs=() me="$WTM_ME" sc="" sf="" fl="" w0="" f a
  : > "$RT/rows.local"; : > "$RT/loc.marks"; : > "$RT/loc.meta"; : > "$RT/loc.miss0"; : > "$RT/loc.w"; if [ -e "$RT/loc.all" ] || [ -e "$RT/loc.done" ]; then rm -f -- "$RT/loc.all" "$RT/loc.done"; fi
  [ -n "$me" ] || return 0
  _wtm_worktree_list
  : > "$RT/loc.wt"
  while IFS="$WIKI_TAB" read -r wt br; do
    [ -n "$wt" ] || continue
    for d in "$WIKI_TOP_REL/_tasks" "$WIKI_TOP_REL/_team/$me"; do
      if [ -d "$wt/$d" ] && _wtm_dir_ok "$wt" "$d"; then dirs[${#dirs[@]}]="$wt/$d"; printf '%s\t%s\n' "$wt/$d" "$wt" >> "$RT/loc.wt"; fi
    done
  done < "$RT/wt.tsv"
  if [ ${#dirs[@]} -gt 0 ]; then
    # the stat cache: header "sumela-wiki team stat<TAB>2<TAB><key><TAB><gnu|bsd|-><TAB><written>"
    # (the stat flavor that wrote it; "-": the PowerShell twin's, which needs none). The flavor is
    # this run's (_wtm_stat_files); a cache written under the other one is a miss.
    if _wtm_cache_dir; then sc="$WTM_GITPATH/team-stat.tsv"; fi
    _wtm_seed team-stat.tsv
    for f in ${sc:+"$sc"} ${WTM_SEED:+"$WTM_SEED"}; do
      [ -z "$w0" ] && wiki_regular_file "$f" || continue
      sf="$f"
      IFS= read -r w0 < "$f" || w0=""
      case "$w0" in "sumela-wiki team stat${WIKI_TAB}2$WIKI_TAB$me$WIKI_TAB"gnu"$WIKI_TAB"*) fl=gnu ;; "sumela-wiki team stat${WIKI_TAB}2$WIKI_TAB$me$WIKI_TAB"bsd"$WIKI_TAB"*) fl=bsd ;;
        "sumela-wiki team stat${WIKI_TAB}2$WIKI_TAB$me$WIKI_TAB-$WIKI_TAB"*) fl=- ;; *) w0="" ;; esac
    done
    _wtm_stat_files "${dirs[@]}"
    if [ "$WTM_STATFL" = none ]; then w0="" sc=""
    elif [ "$fl" != - ] && [ "$fl" != "$WTM_STATFL" ]; then w0=""; fi
    fl="$WTM_STATFL"
    # the join, one pass: each file against the cache (a hit: same size and mtime, the mtime a second
    # older than the cache). With no miss, the common run, it also picks the copies to read (lemit);
    # with misses it lists them, and every row, for the pass below. loc.state: keep, write or miss.
    WIKI_TOP_="$WIKI_TOP" LC_ALL=C awk -v BINMODE=3 -v sc="${w0:+$sf}" -v seed="$( [ -z "$w0" ] || [ "$sf" = "$sc" ] || echo 1)" -v max="$WTM_MAXBLOB" -v ov="$RT/oversize" -v mk="$RT/loc.marks" \
        -v meta="$RT/loc.meta" -v all="$RT/loc.all" -v miss="$RT/loc.miss0" -v st="$RT/loc.state" -v wf="$RT/loc.w" "$_WTM_AWK_LOCEMIT"'
      BEGIN { TOP = ENVIRON["WIKI_TOP_"]
              if (sc != "") { getline h < sc; split(h, hh, "\t"); wr = hh[5] + 0
                while ((getline l < sc) > 0) { split(l, a, "\t"); if (a[2] ~ /^[0-9]+$/ && a[3] ~ /^[0-9]+$/ && ((a[4] ~ /^[0-9a-f]+$/ && (length(a[4]) == 40 || length(a[4]) == 64)) || a[4] == "-") && (a[5] == "0" || a[5] == "1"))
                  { C[a[1]] = a[2] "\t" a[3]; CB[a[1]] = a[4]; CH[a[1]] = a[5]; nc++ } } } }
      FILENAME == ARGV[1] || FILENAME == ARGV[2] { split($0, r, "\t"); if (r[1] == "T" || r[1] == "F") seen[r[1] SUBSEP r[4] SUBSEP r[5]] = 1; next }
      FILENAME == ARGV[3] { t = index($0, "\t"); if (t) { w[substr($0, 1, t - 1)] = substr($0, t + 1); if (!(substr($0, t + 1) in WO)) WO[substr($0, t + 1)] = nwo++ }; next }
      { sp1 = index($0, " "); s = substr($0, 1, sp1 - 1); r_ = substr($0, sp1 + 1); sp2 = index(r_, " "); m = substr(r_, 1, sp2 - 1); p = substr(r_, sp2 + 1)
        d = p; sub(/\/[^\/]*$/, "", d); if (!(d in w)) next
        n = substr(p, length(d) + 2)
        if (d ~ /\/_team\/[^\/]*$/) { k = "F"; if (n !~ /^[a-z0-9][a-z0-9-]*\.md$/ || length(n) > 52) next }
        else { k = "T"; if (n !~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[a-z0-9][a-z0-9-]*\.md$/ || length(n) > 63) next }
        if (index(p, "\t")) next
        if (s + 0 > max) { print "O\twt\t" w[d] "\t" substr(p, length(w[d]) + 2) "\t" s >> ov; next }
        N++; P[N] = p; WT[N] = w[d]; K[N] = k; S[N] = s; M[N] = m
        if ((p in C) && C[p] == s "\t" m && m + 0 < wr - 1) { B[N] = CB[p]; H[N] = CH[p] }
        else { B[N] = "?"; H[N] = (k == "F") ? 1 : "?"; nm_++; if (k == "T") printf "%s%c", p, 0 > miss } }
      END { if (nm_ == 0) { for (i = 1; i <= N; i++) if (H[i] == 1) lemit(P[i], WT[i], K[i], B[i], M[i]) }
            if (seed != "") nc = -1                   # read from the main worktree: this one writes its own
            if (nm_ > 0 || N != nc) for (i = 1; i <= N; i++) print P[i] "\t" WT[i] "\t" K[i] "\t" S[i] "\t" M[i] "\t" B[i] "\t" H[i] > all
            print (nm_ > 0) ? "miss" : (N != nc) ? "write" : "keep" > st }' \
      "$RT/rows.base" "$RT/rows.ref" "$RT/loc.wt" "$RT/loc.stat" || internal_error "reading the worktrees' files failed"
    IFS= read -r a < "$RT/loc.state" || a=""
    if [ "$a" = miss ]; then
      # the misses: which records hold the key (one grep), the blobs of those that do (one
      # hash-object), then the copies to read, in the join's order
      : > "$RT/loc.holds"; : > "$RT/loc.hashout"
      if [ -s "$RT/loc.miss0" ]; then
        xargs -0 grep -l -F -e "$me" -- < "$RT/loc.miss0" > "$RT/loc.holds" 2> "$RT/loc.err"
        [ ! -s "$RT/loc.err" ] || internal_error "reading the worktrees' records failed: $(_wtm_say 400 "$(head -1 "$RT/loc.err")")"
      fi
      LC_ALL=C awk -v BINMODE=3 -F '\t' 'FILENAME == ARGV[1] { h[$0] = 1; next } $6 == "?" && ($7 == 1 || ($7 == "?" && ($1 in h))) { print $1 }' \
        "$RT/loc.holds" "$RT/loc.all" > "$RT/loc.hashin" || internal_error "reading the worktrees' records failed"
      if [ -s "$RT/loc.hashin" ]; then
        wiki_git hash-object --no-filters --stdin-paths < "$RT/loc.hashin" > "$RT/loc.hashout" || internal_error "git hash-object failed (the worktrees' records)"
      fi
      WIKI_TOP_="$WIKI_TOP" LC_ALL=C awk -v BINMODE=3 -v mk="$RT/loc.marks" -v meta="$RT/loc.meta" -v all="$RT/loc.done" -v wf="$RT/loc.w" "$_WTM_AWK_LOCEMIT"'
        BEGIN { TOP = ENVIRON["WIKI_TOP_"] }
        FILENAME == ARGV[1] || FILENAME == ARGV[2] { split($0, r, "\t"); if (r[1] == "T" || r[1] == "F") seen[r[1] SUBSEP r[4] SUBSEP r[5]] = 1; next }
        FILENAME == ARGV[3] { t = index($0, "\t"); if (t && !(substr($0, t + 1) in WO)) WO[substr($0, t + 1)] = nwo++; next }
        FILENAME == ARGV[4] { h[$0] = 1; next }
        FILENAME == ARGV[5] { hb[++nh] = $0; next }
        { split($0, r, "\t"); if (r[7] == "?") r[7] = (r[1] in h) ? 1 : 0
          if (r[6] == "?") r[6] = (r[7] == 1) ? hb[++ih] : "-"
          if (r[7] == 1) lemit(r[1], r[2], r[3], r[6], r[5])
          print r[1] "\t" r[4] "\t" r[5] "\t" r[6] "\t" r[7] > all }' \
        "$RT/rows.base" "$RT/rows.ref" "$RT/loc.wt" "$RT/loc.holds" "$RT/loc.hashout" "$RT/loc.all" || internal_error "reading the worktrees' records failed"
    elif [ "$a" = write ]; then
      LC_ALL=C awk -v BINMODE=3 -F '\t' '{ print $1 "\t" $4 "\t" $5 "\t" $6 "\t" $7 }' < "$RT/loc.all" > "$RT/loc.done" || internal_error "reading the worktrees' records failed"
    fi
    # the stat cache is written only when a file was new, changed or gone
    if [ -n "$sc" ] && { [ "$a" = miss ] || [ "$a" = write ]; }; then
      { printf 'sumela-wiki team stat\t2\t%s\t%s\t%s\n' "$me" "$fl" "$WTM_EPOCH"; cat "$RT/loc.done"; } | write_lf "$sc" 2>/dev/null || :
    fi
  fi
  # the pending focus, as the focus file it would become
  _wtm_pending_read
  if [ "$WTM_P_KEY" = "$me" ] && [ -n "$WTM_P_L1" ] && _wtm_stamp_ok "$WTM_P_UPD"; then
    _wtm_render "$me" "-" "$WTM_P_UPD" "$WTM_P_L1" "$WTM_P_L2" > "$RT/pending.md" 2>/dev/null &&
      printf '%s\tF\tpending\tpending\t%s/pending\t!\t0\t1\t%s\n' "$(( $(LC_ALL=C awk -v BINMODE=3 'END { print NR }' < "$RT/loc.meta") + 1 ))" "$me" "$RT/pending.md" >> "$RT/loc.meta"
  fi
  if [ -s "$RT/loc.meta" ]; then
    _wtm_frame "$RT/loc.meta" "the worktrees' records" > "$RT/loc.framed"
    _wtm_parse "$RT/loc.meta" "$RT/loc.framed" "$RT/rows.local"
  fi
  if [ -s "$RT/loc.marks" ]; then _wiki_cat "$RT/loc.marks" >> "$RT/rows.local" || internal_error "reading the worktrees' records failed"; fi
  if [ -s "$RT/loc.w" ]; then _wiki_cat "$RT/loc.w" >> "$RT/rows.local" || internal_error "reading the worktrees' records failed"; fi
  return 0
}

# _wtm_tiers: what the reader's own tasks need to bind as lib/wiki-task.sh binds them: $RT/merged,
# the refs holding a copy of an own task that has no copy in a worktree or on a base, whose tip
# HEAD's history holds (tier 3; one for-each-ref --merged); $RT/rows.rt, "R<TAB><base ref><TAB>
# <committer time>" for the bases, read only when an own task's best tier is the bases' and two of
# them hold different blobs of it (one for-each-ref). An own task: a copy names the reader's key.
_wtm_tiers() {
  local out refs="" need=false l
  : > "$RT/merged"; : > "$RT/rows.rt"
  [ -n "$WTM_ME" ] || return 0
  out="$(WTM_ME="$WTM_ME" LC_ALL=C awk -v BINMODE=3 -F '\t' '
    $1 == "T" { if ($9 == ENVIRON["WTM_ME"]) own[$4] = 1
      if ($2 == "ref" || $2 == "head") { if (!(($4, $3) in rs)) { rs[$4, $3] = 1; r[$4] = r[$4] " " $3 } }
      else if ($2 == "base") { near[$4] = 1; if (!(($4, $5) in bb)) { bb[$4, $5] = 1; nb[$4]++ }; if (!(($4, $3) in br)) { br[$4, $3] = 1; nbr[$4]++ } }
      else near[$4] = 1
      next }
    $1 == "P" { near[$2] = 1; if (!(($2, $3) in bb)) { bb[$2, $3] = 1; nb[$2]++ }; if (!(($2, $5) in br)) { br[$2, $5] = 1; nbr[$2]++ }; next }
    $1 == "W" { wt[$2] = 1; next }
    END { for (k in own) { if (!(k in wt) && nb[k] >= 2 && nbr[k] >= 2) b = 1
            if (k in near) continue; n = split(r[k], a, " "); for (i = 1; i <= n; i++) if (!s[a[i]]++) print "M\t" a[i] }
          if (b) print "B" }' "$RT/rows.base" "$RT/rows.ref" "$RT/rows.local")" || internal_error "reading the own tasks' copies failed"
  while IFS= read -r l; do
    case "$l" in M"$WIKI_TAB"*) refs="$refs ${l#M"$WIKI_TAB"}" ;; B) need=true ;; esac
  done <<TIERS_EOF
$out
TIERS_EOF
  if [ -n "$refs" ] && wiki_git rev-parse -q --verify 'HEAD^{commit}' > /dev/null; then
    # shellcheck disable=SC2086
    wiki_git for-each-ref --merged=HEAD --format='%(refname)' $refs > "$RT/merged" || internal_error "git for-each-ref --merged failed (the refs that hold my records)"
  fi
  if [ "$need" = true ]; then
    # shellcheck disable=SC2086
    wiki_git for-each-ref --format='R%09%(refname)%09%(committerdate:unix)' $BASE_REFS > "$RT/rows.rt" ||
      internal_error "git for-each-ref failed (the bases' commit times)"
  fi
  return 0
}

# $RT/refown ("<ref><TAB><dev-key><TAB><task key>"); empty off a task branch
_wtm_overlap() {
  local refs r
  : > "$RT/myp"; : > "$RT/refp"; : > "$RT/refown"
  [ "$WT_TASKBR" = true ] && [ -n "$HEAD_BASE" ] && [ "$HEAD_BASE_HOW" != unborn ] || return 0
  WTM_ME="$WTM_ME" LC_ALL=C awk -v BINMODE=3 -F '\t' "$_WTM_AWK_NAMES"'
    $1 == "T" && $2 == "ref" && keyok($9) && $9 != ENVIRON["WTM_ME"] { if (!($3 in d) || $4 < n[$3]) { d[$3] = $9; n[$3] = $4 }; if (!s[$3]++) o[++k] = $3 }
    END { for (i = 1; i <= k; i++) print o[i] "\t" d[o[i]] "\t" n[o[i]] }' "$RT/rows.ref" > "$RT/refown" || internal_error "reading the refs' owners failed"
  [ -s "$RT/refown" ] || return 0
  refs="$(LC_ALL=C cut -f1 "$RT/refown")"
  wiki_git diff --name-only --no-renames "$HEAD_BASE...HEAD" > "$RT/myp" || internal_error "git diff failed (the paths this branch changed)"
  [ -s "$RT/myp" ] || return 0
  { printf '%s\n' "$refs"; for r in $BASE_REFS; do printf '^%s\n' "$r"; done; echo '^HEAD'; } > "$RT/ov.revs"
  wiki_git log --stdin --no-renames --name-only --source --format='%x01%S' < "$RT/ov.revs" > "$RT/ov.log" ||
    internal_error "git log failed (the paths the pushed refs changed)"
  LC_ALL=C awk -v BINMODE=3 '/^\001/ { cur = substr($0, 2); next } $0 != "" && cur != "" && !s[cur, $0]++ { print cur "\t" $0 }' < "$RT/ov.log" > "$RT/refp" ||
    internal_error "reading git log failed"
}

# --- The team view: the view ------------------------------------------------------------------------

# _WTM_AWK_VIEW: the view, a pure function of its input (no input order matters): ARGV[1] the
# windowed refs ("<ref><TAB><tree><TAB><p|l><TAB><date>", for-each-ref's order), ARGV[2] HEAD's
# paths, ARGV[3] the refs' paths ("<ref><TAB><path>"), ARGV[4] each such ref's other developer
# ("<ref><TAB><dev-key><TAB><task key>"), ARGV[5] the rows (each one copy: the parse's, with the
# tier set; and for the reader's own tasks every place of a copy, P, W and R: _wtm_merge). ENVIRON:
# WTM_ME, WTM_NOW, WTM_NOWE (now, epoch seconds), WTM_C14, WTM_C30, WTM_MODE (full | mine |
# section), WTM_HDR, WTM_SHDR, WTM_TOPREL, WTM_SCAP. Prints the view (--section within WTM_SCAP).
# An own task binds as lib/wiki-task.sh's read view binds a copy (its _wt_tier_pick, with R1-19b's
# tie): the place of the lowest tier; in tier 4 a local branch's copy that names the reader as its owner
# before a pushed ref's; then the newest rank-date, then a worktree's file mtime
# or a ref's tip committer time (either ahead of now counts as now), then a worktree's place in git
# worktree list (the readers' order) or the smaller full refname.
_WTM_AWK_VIEW='
function rk(u) { return (u == "-" || u == "" || u > NOW) ? "" : u }
function ahd(u) { return (u != "-" && u != "" && u > NOW) }
function tbeats(i, j, own,   a, b) {
  if (own && TTI[i] != TTI[j]) return TTI[i] < TTI[j]
  a = rk(TUN[i]); b = rk(TUN[j]); if (a != b) return a > b
  a = ahd(TU[i]); b = ahd(TU[j]); if (a != b) return !a
  return TB[i] < TB[j] }
function xcap(x) { x = x + 0; return (NOWE > 0 && x > NOWE) ? NOWE : x }
function pbet(t, l, d, x, w, bt, bl, bd, bx, bw) { if (t != bt) return t < bt; if (l != bl) return l
  if (d != bd) return d > bd; if (x != bx) return x > bx; return w < bw }
function cpb(i, j) { if (TCS[i] != TCS[j]) return TCS[i] > TCS[j]; return TB[i] < TB[j] }
function fbeats(i, j,   a, b) { a = rk(FU[i]); b = rk(FU[j]); if (a != b) return a > b; a = ahd(FU[i]); b = ahd(FU[j]); if (a != b) return !a; return FB[i] < FB[j] }
function cx(s, n) { return wiki_cut(san(s), n) }
function day(r) { return r == "" ? "-" : cx(wiki_cut(r, 10), 10) }
function short(r) { sub(/^refs\/remotes\//, "", r); sub(/^refs\/heads\//, "", r); return r }
function devlt(a, b) { if (a == ME) return 1; if (b == ME) return 0; if (ACT[a] != ACT[b]) return ACT[a] > ACT[b]; return a < b }
function tlt(a, b) { if (VR[a] != VR[b]) return VR[a] > VR[b]; return VN[a] < VN[b] }
function addev(d, r) { if (!(d in DV)) { DV[d] = 1; DEVS[++ND] = d; ACT[d] = r } else if (r > ACT[d]) ACT[d] = r }
function dlab(d) { return d == "-" ? "(no valid owner_key)" : d }
function keyok(k) { return k ~ /^[a-z0-9][a-z0-9-]*$/ && length(k) <= 40 }
BEGIN { FS = "\t"; ME = ENVIRON["WTM_ME"]; NOW = ENVIRON["WTM_NOW"]; C14 = ENVIRON["WTM_C14"]; C30 = ENVIRON["WTM_C30"]
  NOWE = ENVIRON["WTM_NOWE"] + 0; MODE = ENVIRON["WTM_MODE"]; HDR = ENVIRON["WTM_HDR"]; SHDR = ENVIRON["WTM_SHDR"]; TOP = ENVIRON["WTM_TOPREL"] "/"; SCAP = ENVIRON["WTM_SCAP"] + 0; OWNF = ENVIRON["WTM_OWNF"]
  DOT = "\302\267"; MD = "\342\200\224" }
FILENAME == ARGV[1] { if ($3 == "p") { PR[++NPR] = $1 }; RTM[$1] = $4 + 0; next }
FILENAME == ARGV[2] { if ($0 != "" && index($0, TOP) != 1) MY[$0] = 1; next }
FILENAME == ARGV[3] { if (index($2, TOP) != 1 && ($2 in MY) && !(($1, $2) in RPS)) { RPS[$1, $2] = 1; RC[$1]++; RP[$1, RC[$1]] = $2 }; next }
FILENAME == ARGV[4] { RD[$1] = $2; RN[$1] = $3; next }
$1 == "R" && NF == 3 { RTM[$2] = $3 + 0; next }
$1 == "P" && NF == 5 { n = ++NPL; PLN[n] = $2; PLB[n] = $3; PLT[n] = $4 + 0; PLX[n] = "r"; PLW[n] = $5; PI[$2] = PI[$2] " " n; next }
$1 == "W" && NF == 6 { n = ++NPL; PLN[n] = $2; PLB[n] = $3; PLT[n] = $4 + 0; PLX[n] = $5 + 0; PLW[n] = sprintf("%010d", $6 + 0); PI[$2] = PI[$2] " " n; next }
$1 == "T" && NF == 21 { n = ++NT; TS[n] = $2; TW[n] = $3; TN[n] = $4; TB[n] = $5; TL[n] = $6; TTI[n] = $7 + 0; TST[n] = $8; TO[n] = $9; TU[n] = $10; TUN[n] = $11
  TT[n] = $12; TC[n] = $13; TCS[n] = $14; TCB[n] = $15; TCN[n] = $16; TRK[n] = $18; TOS[n] = $19; TOB[n] = $20; TON[n] = $21; TK[$4, $5] = n
  if (!($4 in TG)) { TG[$4] = 1; NAMES[++NN] = $4 }; TI[$4] = TI[$4] " " n; next }
$1 == "F" && NF == 13 { d = $4; sub(/\/.*$/, "", d); if ($8 != d) next
  n = ++NF_; FS_[n] = $2; FD[n] = d; FB[n] = $5; FTI[n] = $7 + 0; FBR[n] = $9; FU[n] = $10; F1[n] = $11; F2[n] = $12
  if (!(d in FG)) { FG[d] = 1; FNAMES[++NFN] = d }; FI[d] = FI[d] " " n; next }
END {
  # tasks
  for (j = 1; j <= NN; j++) { nm = NAMES[j]; k = split(substr(TI[nm], 2), ix, " "); w = 0; own = 0
    for (q = 1; q <= k; q++) if (ME != "" && TO[ix[q]] == ME) own = 1
    np = 0
    if (own) { np = split(substr(PI[nm], 2), pq, " "); bt = ""
      for (q = 1; q <= np; q++) { p = pq[q]; if (!((nm, PLB[p]) in TK)) continue; i = TK[nm, PLB[p]]
        x = (PLX[p] == "r") ? xcap(RTM[PLW[p]]) : xcap(PLX[p])
        loc = (PLT[p] == 4 && TO[i] == ME && index(PLW[p], "refs/heads/") == 1) ? 1 : 0
        if (bt == "" || pbet(PLT[p], loc, TRK[i], x, PLW[p], bt, bloc, bd, bx, bw)) { w = i; bt = PLT[p]; bloc = loc; bd = TRK[i]; bx = x; bw = PLW[p] } } }
    if (!w) for (q = 1; q <= k; q++) { i = ix[q]; if (!w || tbeats(i, w, own)) w = i }
    cb = 0
    if (own) { if (TOS[w] != "-") cb = w }
    else for (q = 1; q <= k; q++) { i = ix[q]; if (TC[i] != TC[w] || TCS[i] == "-") continue; if (!cb || cpb(i, cb)) cb = i }
    if (own && OWNF != "") for (q = 1; q <= np; q++) { p = pq[q]; if (!((nm, PLB[p]) in TK)) continue; i = TK[nm, PLB[p]]
      print nm "\t" ((PLX[p] != "r") ? "w" : (PLT[p] == 2) ? "b" : (index(PLW[p], "refs/heads/") == 1) ? "h" : "r") "\t" PLW[p] "\t" TB[i] "\t" TST[i] "\t" TO[i] "\t" TUN[i] "\t" TRK[i] "\t" ((PLX[p] == "r") ? xcap(RTM[PLW[p]]) : xcap(PLX[p])) "\t" TOS[i] "\t" TOB[i] "\t" TON[i] "\t" TT[i] > OWNF }
    st = TST[w]; if (st == "done" || st == "abandoned") continue
    mine = (ME != "" && TO[w] == ME); r = rk(TUN[w]); stl = 0
    if (!mine) { if (r == "" || r < C30) continue; if (r < C14) stl = 1 }
    d = keyok(TO[w]) ? TO[w] : "-"
    v = ++NV; VD[v] = d; VN[v] = nm; VR[v] = r; VS[v] = st; VST[v] = stl; VT[v] = TT[w]
    VCB[v] = !cb ? "-" : own ? TOB[cb] : TCB[cb]; VCN[v] = !cb ? "-" : own ? TON[cb] : TCN[cb]
    DT[d] = DT[d] " " v; addev(d, r) }
  # focus: the newest per developer; mine from my own sources when there are any
  for (j = 1; j <= NFN; j++) { d = FNAMES[j]; k = split(substr(FI[d], 2), ix, " "); w = 0; oo = 0
    if (ME != "" && d == ME) for (q = 1; q <= k; q++) if (FTI[ix[q]] <= 1) oo = 1
    for (q = 1; q <= k; q++) { i = ix[q]; if (oo && FTI[i] > 1) continue; if (!w || fbeats(i, w)) w = i }
    mine = (ME != "" && d == ME); r = rk(FU[w]); stl = 0
    if (!mine) { if (r == "" || r < C30) continue; if (r < C14) stl = 1 }
    FOC[d] = 1; FL1[d] = F1[w]; FL2[d] = F2[w]; FR[d] = r; FST[d] = stl; FP[d] = (FS_[w] == "pending"); FBN[d] = FBR[w]
    addev(d, r) }
  if (MODE == "mine" && !(ME in DV)) { DV[ME] = 1; DEVS[++ND] = ME; ACT[ME] = "" }
  for (i = 2; i <= ND; i++) { t = DEVS[i]; for (j = i - 1; j >= 1 && devlt(t, DEVS[j]); j--) DEVS[j + 1] = DEVS[j]; DEVS[j + 1] = t }
  # overlap flags: windowed pushed refs that hold another developer task, in for-each-ref order
  for (i = 1; i <= NPR; i++) { r = PR[i]; if (!(r in RD) || RC[r] == 0) continue
    m = RC[r]; for (a = 1; a <= m; a++) P[a] = RP[r, a]
    for (a = 2; a <= m; a++) { t = P[a]; for (b = a - 1; b >= 1 && P[b] > t; b--) P[b + 1] = P[b]; P[b + 1] = t }
    NOV++; OVP[NOV] = P[1]; OVD[NOV] = RD[r]; OVN[NOV] = RN[r]; OVR[NOV] = short(r); OVM[NOV] = m - 1 }
  if (MODE == "section") section(); else full()
}
function ovline(i, w) { return "overlap: " cx(OVP[i], w) " " DOT " also changed by " cx(OVD[i], 40) " (" cx(OVN[i], 60) ") on " cx(OVR[i], 60) (OVM[i] > 0 ? " " DOT " +" OVM[i] " more path" (OVM[i] > 1 ? "s" : "") : "") }
function full(   i, d, k, q, v, x, line, ts, nt, shown) {
  print HDR; shown = 0
  for (i = 1; i <= ND; i++) { d = DEVS[i]; if (MODE == "mine" && d != ME) continue; shown++
    line = cx(dlab(d), 40) (d == ME ? " (you)" : "") " " DOT " focus: "
    if (d in FOC) { line = line cx(FL1[d], 120); if (FL2[d] != "") line = line " / " cx(FL2[d], 120)
      line = line " " DOT " " day(FR[d]) (FBN[d] != "-" && FBN[d] != "" ? " " DOT " " cx(FBN[d], 40) : "") (FST[d] ? " " DOT " stale" : "") (FP[d] ? " " DOT " pending (team focus --flush on a task branch writes it)" : "") }
    else line = line "-"
    print line
    nt = split(substr(DT[d], 2), ts, " ")
    for (k = 2; k <= nt; k++) { x = ts[k]; for (q = k - 1; q >= 1 && tlt(x, ts[q]); q--) ts[q + 1] = ts[q]; ts[q + 1] = x }
    for (k = 1; k <= nt && k <= 6; k++) { v = ts[k]
      print "  " cx(VN[v], 60) " " DOT " " cx(VS[v], 20) " " DOT " " day(VR[v]) (VST[v] ? " " DOT " stale" : "") " " DOT " " cx(VT[v], 60) " " DOT " next: " (VCN[v] == "-" ? "-" : cx(VCN[v], 100) " (" cx(VCB[v], 40) ")") }
    if (nt > 6) print "  +" (nt - 6) " more " MD " task list"
    if (nt == 0 && MODE == "mine") print "  (no open task)" }
  if (shown == 0) print "(no open task and no focus on the base or the pushed branches)"
  for (i = 1; i <= NOV && i <= 5; i++) print ovline(i, 80) }
function section(   i, d, k, q, v, ts, na, np, nx, ns, line, ns_, ov, tot, drop, mk, last, H) {
  H = wiki_cut(SHDR, 100); ns_ = 0
  for (i = 1; i <= ND && ns_ < 4; i++) { d = DEVS[i]; na = 0; np = 0; nx = 0; ns = 0
    k = split(substr(DT[d], 2), ts, " ")
    for (q = 1; q <= k; q++) { v = ts[q]; if (VS[v] == "active") na++; else if (VS[v] == "paused") np++; else nx++; if (VST[v]) ns++ }
    line = cx(dlab(d), 40) (d == ME ? " (you)" : "") ": "
    # the count of the reader is left out: the digest lists those tasks itself, local ones too [R1-21 review 2: C5]
    if (d != ME) line = line ((k == 0) ? "no open task" : na " active, " np " paused" (nx ? ", " nx " other" : "") (ns ? " (" ns " stale)" : "")) " " DOT " "
    line = line "focus: " ((d in FOC) ? cx(FL1[d], 64) : "-")
    SL[++ns_] = wiki_cut(line, 64); SD[ns_] = d }
  ov = (NOV < 2) ? NOV : 2
  for (i = 1; i <= ov; i++) OL[i] = wiki_cut("overlap: " cx(OVP[i], 30) " " DOT " " cx(OVD[i], 40) " (" cx(OVN[i], 60) ")", 64)
  drop = (ND - ns_) + (NOV - ov)
  while (1) { tot = length(H) + 1
    for (i = 1; i <= ns_; i++) if (SL[i] != "") tot += length(SL[i]) + 1
    for (i = 1; i <= ov; i++) if (OL[i] != "") tot += length(OL[i]) + 1
    mk = "+" drop " more " MD " team show"; if (drop > 0) tot += length(mk) + 1
    if (tot <= SCAP) break
    last = 0; for (i = ns_; i >= 1; i--) if (SL[i] != "" && SD[i] != ME) { last = i; break }
    if (last) { SL[last] = ""; drop++; continue }
    last = 0; for (i = ov; i >= 1; i--) if (OL[i] != "") { last = i; break }
    if (last) { OL[last] = ""; drop++; continue }
    break }
  print H
  for (i = 1; i <= ns_; i++) if (SL[i] != "") print SL[i]
  if (ND == 0) print "(no open task and no focus on the base or the pushed branches)"
  for (i = 1; i <= ov; i++) if (OL[i] != "") print OL[i]
  if (drop > 0) print mk }'

# _wtm_view <rows file> <mode>: the view of the rows ($RT/refs.win, $RT/myp, $RT/refp and $RT/refown beside them)
_wtm_view() {
  WTM_ME="$WTM_ME" WTM_NOW="$WT_NOW" WTM_NOWE="$WTM_EPOCH" WTM_C14="$WTM_C14" WTM_C30="$WTM_C30" WTM_MODE="$2" WTM_HDR="$WTM_HDR" WTM_SHDR="$WTM_SHDR" \
    WTM_TOPREL="$WIKI_TOP_REL" WTM_SCAP="$WTM_SECTION_CAP" WTM_OWNF="$WTM_OWN_OUT" \
    LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WTM_AWK_VIEW" "$RT/refs.win" "$RT/myp" "$RT/refp" "$RT/refown" "$1"
}

# _wtm_fetch_time: WTM_FETCH, the newer mtime of <git common dir>/FETCH_HEAD and this worktree's own
# (a git fetch run in a linked worktree writes that one) as a UTC stamp [R1-21 review: A10]
_wtm_fetch_time() {
  local f="" s="" g
  _wtm_paths
  WTM_FETCH="no fetch yet"
  [ ! -f "$WTM_COMMON/FETCH_HEAD" ] || f="$WTM_COMMON/FETCH_HEAD"
  g="${WTM_GITPATH%/*}/FETCH_HEAD"
  if [ "$g" != "$WTM_COMMON/FETCH_HEAD" ] && [ -f "$g" ] && { [ -z "$f" ] || [ "$g" -nt "$f" ]; }; then f="$g"; fi
  if [ -n "$f" ]; then
    _wtm_stat_guess
    for g in "$WTM_STATFL" gnu bsd; do
      case "$g" in gnu) s="$(stat -c '%Y' -- "$f" 2>/dev/null)" || s="" ;; bsd) s="$(stat -f '%m' -- "$f" 2>/dev/null)" || s="" ;; *) s="" ;; esac
      case "$s" in ''|*[!0123456789]*) s="" ;; *) break ;; esac
    done
    [ -z "$s" ] || _wiki_iso WTM_FETCH "$s"
  fi
}

# _wtm_merge: one copy per (kind, name, blob), this checkout's mark and the tiers set ($RT/rows); the
# notices of copies left out, sorted, through san()
_wtm_merge() {
  local a
  : > "$RT/oversize.n"
  # pass 1: the own tasks (a copy names the reader's key); pass 2: one row per (kind, name, blob),
  # and for the own tasks every place of a copy: P (a base's or a ref's: name, blob, tier, ref), W
  # (a worktree's, from the local rows) and R (a base's commit time)
  cat "$RT/rows.base" "$RT/rows.ref" "$RT/rows.local" "$RT/rows.rt" > "$RT/rows.all" || internal_error "merging the copies failed"
  WTM_ME="$WTM_ME" LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 == "T" && ENVIRON["WTM_ME"] != "" && $9 == ENVIRON["WTM_ME"] && !s[$4]++ { print $4 }' < "$RT/rows.all" > "$RT/own.names" ||
    internal_error "merging the copies failed"
  WTM_ME="$WTM_ME" LC_ALL=C awk -v BINMODE=3 -F '\t' -v OFS='\t' -v xs="$RT/rows.x" '
    FILENAME == ARGV[1] { mg[$0] = 1; next }
    FILENAME == ARGV[2] { own[$0] = 1; next }
    function setcol(j, c, v,   f, r, i, n) { n = split(row[j], f, "\t"); f[c] = v; r = f[1]; for (i = 2; i <= n; i++) r = r "\t" f[i]; row[j] = r }
    $1 == "X" { print > xs; next }
    $1 == "L" { k = $2 SUBSEP $3 SUBSEP $4; if (k in at) { setcol(at[k], 6, 1); setcol(at[k], 7, 0); tier[at[k]] = 0 }; next }
    $1 == "P" { if ($2 in own) pl[++np] = $0; next }
    $1 == "W" { if ($2 in own) pl[++np] = $0; next }
    $1 == "R" { pl[++np] = $0; next }
    $1 != "T" && $1 != "F" { next }
    $1 == "T" && ($2 == "head" || $2 == "wt") && !($4 in own) { next }
    $1 == "F" && ($2 == "head" || $2 == "wt") && $8 != ENVIRON["WTM_ME"] { next }
    $1 == "F" { d = $4; sub(/\/.*$/, "", d); if ($8 != d) { print "M\t" $0 > xs; next } }
    { if (($2 == "ref" || $2 == "head") && ($3 in mg)) $7 = 3
      if ($1 == "T" && ($4 in own) && $2 != "wt") pl[++np] = "P\t" $4 "\t" $5 "\t" $7 "\t" $3
      k = $1 SUBSEP $4 SUBSEP $5
      if (k in at) { if ($6 == 1) { setcol(at[k], 6, 1); setcol(at[k], 7, 0); tier[at[k]] = 0 } else if ($7 + 0 < tier[at[k]]) { setcol(at[k], 7, $7); tier[at[k]] = $7 + 0 }; next }
      at[k] = ++n; row[n] = $0; tier[n] = $7 + 0 }
    END { for (i = 1; i <= n; i++) print row[i]; for (i = 1; i <= np; i++) print pl[i] }' "$RT/merged" "$RT/own.names" "$RT/rows.all" > "$RT/rows" ||
    internal_error "merging the copies failed"
  : > "$RT/rows.xn"
  if [ -s "$RT/rows.x" ] || [ -s "$RT/oversize" ] || [ "$(cat "$RT/refs.future" 2>/dev/null)" != 0 ]; then
    { [ ! -s "$RT/rows.x" ] || cat "$RT/rows.x"; [ ! -s "$RT/oversize" ] || cat "$RT/oversize"; } | LC_ALL=C awk -v BINMODE=3 -F '\t' -v max="$WTM_MAXBLOB" "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT"'
      function where(s, w) { if (s == "wt") return "worktree " w; sub(/^refs\/heads\//, "", w); sub(/^refs\/remotes\//, "", w); return w }
      function say_(s, n) { return wiki_cut(san(u8fix(s)), n) }
      $1 == "X" { print "team: the record " say_($4, 60) " on " say_(where($2, $3), 200) " has a tab in its task, status, owner_key or created line; it is left out of the view"; next }
      $1 == "M" { print "team: the focus file _team/" say_($5, 100) ".md on " say_(where($3, $4), 200) " names developer_key " say_($9, 40) ", not its directory; it is left out of the view"; next }
      $1 == "O" { print "team: " say_($4, 120) " on " say_(where($2, $3), 200) " is " $5 " B, over the " max " B a record or focus file may be; it is left out of the view" }' |
      LC_ALL=C sort -u > "$RT/rows.xn"
    a="$(cat "$RT/refs.future" 2>/dev/null)"
    case "$a" in ''|0) ;; *) printf 'team: %s pushed ref(s) dated after tomorrow are left out of the view\n' "$a" >> "$RT/rows.xn" ;; esac
    while IFS= read -r a; do wiki_notice team-view "$a"; done < "$RT/rows.xn"
  fi
}

# wiki_team_text <full|mine|section> [all]: LIBRARY ENTRY (header): the view as show prints it
wiki_team_text() {
  local mode="$1" cap
  [ "${2:-}" = all ] && WTM_CAP=20
  _wtm_need_wiki show
  wiki_budgets_load; wiki_rt; _wtm_clock
  wiki_budget WTM_SECTION_CAP wiki-output digest-team-section
  _wtm_cfg
  if [ "$mode" = mine ] && [ -z "$WTM_ME" ]; then
    refuse "team show --mine: sumela.devKey is not set (or not a key), so nothing counts as yours: team key --detect, then team key --write <key>"
  fi
  wiki_bases_load || internal_error "cannot read the bases (git's message is above)"
  [ -n "$FIRST_BASE" ] || refuse "team show: this clone has no base (bases --show says why; bases --detect proposes one), and the team view is read from the base"
  wiki_head_base_find || internal_error "cannot read HEAD and the bases (git's message is above)"
  WT_BRANCH="${HEAD_REF#refs/heads/}" WT_TASKBR=false
  if [ -n "$HEAD_REF" ] && [ "$HEAD_ON_BASE" = false ]; then WT_TASKBR=true; fi
  if [ -z "$WTM_ME" ]; then
    if [ -n "$WTM_ME_RAW" ]; then wiki_notice team-no-key "team: sumela.devKey is not a key ([a-z0-9-], at most 40), so your local work is not in the team view: team key --detect, then team key --write <key>"
    else wiki_notice team-no-key "team: sumela.devKey is not set, so your local work is not in the team view: team key --detect, then team key --write <key>"; fi
  fi
  _wtm_paths
  _wtm_fetch_time
  _wtm_feeds
  : > "$RT/oversize"
  _wtm_refs
  _wtm_base
  _wtm_ref_rows
  _wtm_local_rows
  _wtm_tiers
  _wtm_overlap
  _wtm_merge
  _wtm_view "$RT/rows" "$mode" > "$RT/view.out" || internal_error "rendering the team view failed"
  _wtm_held_out
  if [ "$mode" = section ]; then
    [ $(( $(LC_ALL=C wc -c < "$RT/view.out") )) -le "$WTM_SECTION_CAP" ] || internal_error "the team section broke its bound ($WTM_SECTION_CAP B)"
    _wiki_cat "$RT/view.out"
    return 0
  fi
  wiki_budget cap wiki-output digest-team
  cap_section "$RT/view.out" "$cap" "team show --mine; task list"
}

_wtm_cmd_show() {
  local a mode=full all=""
  for a in "$@"; do
    case "$a" in
      --all) [ -z "$all" ] || usage_error "team show: --all is given twice"; all=all ;;
      --mine) [ "$mode" = full ] || usage_error "team show takes one of --mine and --section"; mode=mine ;;
      --section) [ "$mode" = full ] || usage_error "team show takes one of --mine and --section"; mode=section ;;
      *) usage_error "team show: an unknown argument (--all, --mine, --section)" ;;
    esac
  done
  wiki_team_text "$mode" $all
}

# --- Entry point ---------------------------------------------------------------------------------

wiki_team_main() {
  local cmd
  trap '_wt_on_exit' EXIT
  [ $# -ge 1 ] || usage_error "$_wtm_usage"
  cmd="$1"; shift
  case "$cmd" in
    -h|--help|help) echo "$_wtm_usage"; return 0 ;;
    -C) usage_error "team: -C goes before team: sumela-wiki -C <dir> team ..." ;;
    key) _wtm_cmd_key "$@" ;;
    focus) _wtm_cmd_focus "$@" ;;
    show) _wtm_cmd_show "$@" ;;
    *) usage_error "team: an unknown command; $_wtm_usage" ;;
  esac
}
