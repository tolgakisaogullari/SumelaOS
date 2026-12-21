# shellcheck shell=bash
# -----------------------------------------------------------------------------
# lib/wiki-team.sh - sumela-wiki.sh team (R1-20): the team view and the developer's focus file
# [D-U3], option (ii') of DEC-2 [RT-04]: per-task state lives in each developer's own task records
# (lib/wiki-task.sh, the contract of record for their format, derived updated, the capped rank, the
# read view, locks and text safety); the only team file is the developer's focus file; the team
# view is derived at read time and nothing derived is stored (no task blocks, no tombstones, no
# team rebuild). Sourced by the dispatcher. Twin: lib/wiki-team.ps1 (show in full, byte for byte;
# key and focus run this file through Git Bash). Keep it bash 3.2 compatible; every awk, sed, sort
# or cut that compares or cuts text runs under LC_ALL=C.
#
# THE FOCUS FILE. <wiki>/_team/<dev-key>.md, at most the wiki-record focus budget (600 B). Its text
# comes from docs/second-brain/template/wiki/team-member.md.template, which this file also carries
# (_wtm_template; tests/test_wiki_team.sh holds the two equal), so a missing or edited template in
# an install cannot change what is written:
#     ---
#     type: team-member
#     developer_key: <dev-key>
#     ---
#
#     ## Focus
#     - <focus line>                (one or two lines, each at most 200 B)
#     - <second focus line>
#     updated: <UTC>                (the stamp of the team focus that wrote them)
#   A reader takes the frontmatter's first developer_key, the first two "- " lines of ## Focus and
#   its first "updated:" line (a stamp of the record format, YYYY-MM-DDTHH:MM:SSZ, else none). A
#   copy whose developer_key is not its file's name is no copy of anyone's focus. A stamp later
#   than now plus one day is ignored, as lib/wiki-task.sh ignores one in a record.
#
# COMMANDS (the global -C <dir> goes before `team`; "--" ends the options).
#   key --detect
#       Proposes two keys from git config user.email and writes nothing: (a) the address's local
#       part (the text before its last "@", outer spaces dropped), ASCII-lowercased, each run of
#       characters outside [a-z0-9] as one "-", "-" trimmed at both ends, at most 40 characters;
#       (b) an 8-character hash: the first 8 hex digits of sha256("sumela-dev-key:" + the whole
#       address, outer spaces dropped and ASCII-lowercased). The "sumela-dev-key:" prefix keeps it
#       from matching a plain sha256 of the address (the form public avatar services publish).
#       One line says the hash suits a public repository. The address itself is never printed.
#       Limit: 32 bits hide the address from a reader of the files, not from someone who holds a
#       list of candidate addresses (each can be hashed and compared); in a public repository the
#       commits' author addresses are usually readable anyway, so the key adds nothing to them.
#       No user.email: exit 3. A local part with no letter or digit: only the hash is proposed.
#   key --write <key>
#       <key>: [a-z0-9-], starting with a letter or digit, at most 40 (else exit 2). Refused (exit
#       3) when the key is someone else's (CLAIMS, below; not checked when the wiki is outside the
#       install's work tree, where git holds no focus file). Sets git config --local sumela.devKey,
#       reads it back (exit 1 when it does not read back) and prints "sumela.devKey: <key>"; a key
#       that replaces another says that records keep their owner_key (task set --owner hands one
#       over).
#   focus "<text>" ["<second line>"]
#       Only on the developer's request (an agent never sets a focus on its own). Each text: one
#       line of plain text, checked as lib/wiki-task.sh checks a record's text (TEXT SAFETY): a
#       control character, bytes that are not UTF-8, an invisible character (a line or paragraph
#       separator, a C1, bidi or format control) or a secret shape refuses the run (exit 3, the
#       text never printed); outer spaces trimmed and runs of spaces as one; empty, or more than
#       200 B: exit 2. Needs sumela.devKey (exit 3 naming team key --detect).
#       On a task branch (lib/wiki-task.sh: a branch that is not a base, in a clone that has a
#       base) it writes this checkout's <wiki>/_team/<key>.md and nothing else, under the lock
#       <git common dir>/sumela-locks/team-<key>.lock (R1-19's lock: owner file, stale rules, 5 s
#       wait, then exit 3), after CLAIMS and PARALLEL (below) passed and with no symbolic link on
#       its path; through a temporary file beside it, renamed after the compare-and-swap (the file
#       still as read, the lock still this run's) and read back. The whole file stays within the
#       focus budget (else exit 3). The same focus lines already there: "focus unchanged", nothing
#       written. Then it prints the memory commit:
#         git -C <top> add -- <path> && git -C <top> commit -m "docs(memory): focus <key>" -- <path>
#       A pending line (below) is dropped, and said so: the new focus supersedes it.
#       On a base checkout, a detached HEAD or in a clone without a base it writes no file: it
#       keeps the lines, the key and the stamp in the developer's state directory
#       (scripts/lib/sumela-state.sh, shared by the main checkout and every linked worktree),
#       file team-focus-pending, and says that the next memory commit on a task branch takes it.
#   focus --flush
#       THE HAND-OFF of a pending line: on a task branch, writes the pending lines with their own
#       stamp as team focus would (the same checks, lock and memory commit line), then removes the
#       pending file. Nothing pending: "nothing pending", exit 0. Not on a task branch: exit 3, the
#       line stays pending. A pending line kept for another key than sumela.devKey, or one that
#       fails the text checks again (the state file was edited), exits 3 and stays. A focus file
#       here that is newer than the pending line wins: the pending file is removed, nothing
#       written. Who calls it: the developer's next team focus on a task branch supersedes the
#       line; the memory-commit flows (R1-22b's hook, R1-25's finishing) run team focus --flush
#       before their memory commit; the digest (R1-21) names a pending line among its notices.
#   show [--all] [--mine | --section]
#       THE TEAM VIEW (below). Read-only (its cache aside). Not in a git work tree, no base, or a
#       wiki outside the install's work tree: exit 3. --mine needs sumela.devKey (exit 3).
#
# CLAIMS (focus and key --write) [RT-18]. "Claiming a focus file whose developer_key belongs to
# someone else is refused" (exit 3, nothing written). Threat model: (T1) two developers end up with
# one key by accident (the same local part at two domains, a copied configuration); they would
# overwrite each other's focus file, and each would read the other's records as "mine". (T2) a
# collaborator sets a teammate's key on purpose: anyone who can push can edit any file by hand, so
# the tool only refuses to make it silent or easy, and lint W20 (R1-25) reports such edits. (T3)
# privacy: the check must publish nothing, in a public repository too: no address, and no hash of
# one beyond the hashed key a developer chose. Rule, from evidence the clone already holds and
# never writes:
#   1. a copy of <wiki>/_team/<key>.md (this checkout, the other worktrees, the bases, every ref
#      merged into no base) whose frontmatter developer_key is not <key> is refused, naming where;
#   2. a commit that ADDED that file, reachable from a base, a ref merged into no base or HEAD,
#      whose author address (raw, or as the mailmap maps it) is not this developer's (git config
#      user.email, or GIT_AUTHOR_EMAIL when set; compared ASCII case-insensitively, raw and mapped)
#      is evidence that the key belongs to someone else: refused, naming the commit and the ref.
#      A commit without parents is no evidence (a root commit, or a shallow clone's boundary,
#      which shows every file as added). With such a commit and no address of one's own: refused
#      (whose it is cannot be told).
# The address is compared in memory only and printed nowhere; the refusal names the commit, so
# the developer can look. An adder that is the developer under an earlier address is mapped by a
# mailmap kept outside the repository (git config mailmap.file <file>). Two developers who each
# added the file are both refused: a collision is surfaced to both.
#
# PARALLEL (focus) [RT-04]. One developer's parallel tasks never conflict: a focus file changed on
# two unmerged branches would, and so would one changed here and on the base since this branch was
# cut. So a focus write refuses (exit 3) when the file is changed by a commit that HEAD does not
# hold and that a base holds ("bring the base in first": merge or rebase), or that a ref merged into
# no base (local or remote-tracking) holds, other than this branch's own refs (refs/heads/<branch>,
# refs/remotes/*/<branch>, which a rebase leaves behind): the refusal names the ref; set the focus
# there, or here once it merged (or, when it never will, delete it or revert its change). One git
# log --stdin --source over the bases, then those refs, with ^HEAD.
#
# THE TEAM VIEW (show; digest section 6 and digest --team, R1-21).
#   Sources [RT-21][RU-I12]:
#     - the bases (bases --show): every record <wiki>/_tasks/<key>.md and focus file
#       <wiki>/_team/<dev-key>.md in each base's tree (a regular file; a link is no copy), listed by
#       one diff-tree --stdin, read by one cat-file --batch, parsed, and cached in
#       <install root>/.sumela/.wiki/team-cache.tsv (per worktree; .sumela/.wiki/ is gitignored by
#       scripts/lib/sumela-gitignore.list and holds a .gitignore of its own with "*") keyed by
#       the cache format, the wiki's path and every base's ref and tree id. A cache that does not
#       match, or that does not parse, is rebuilt; one holding a copy with a stamp ignored as
#       future is not written (that copy reads again on every run);
#     - pushed refs: refs/remotes/* merged into no base and committed within 14 days, newest first,
#       at most 8 (--all: 20);
#     - for the reader's own records (owner_key = sumela.devKey) and focus file only: every local
#       branch merged into no base, every worktree's files (uncommitted work included), and the
#       pending focus line.
#     The refs come from one pre-filtered for-each-ref (one --no-merged per base). From a ref only
#     the files its own commits changed are read: one git log --stdin --source over the refs (the
#     pushed first) with ^<base> for every base, path-limited to _tasks/ and _team/, names each
#     file a ref's own commits changed (the merge-base rule of git diff <base>...<ref>, for every
#     ref at once); one diff-tree --stdin of each such ref's tree against the first base's gives
#     the file's blob there (a file equal to the base's is the base's copy; a deletion or a link
#     is no copy); one cat-file --batch reads the blobs. Worktree files are found by one find
#     (regular files only), kept when they hold the key's bytes, and hashed by one hash-object
#     --stdin-paths; a file whose (name, blob) the bases, the refs or an earlier worktree gave is
#     not read again (one in this checkout marks that copy as this checkout's). A (name, blob) read
#     twice is one copy.
#   Per task (a record's file name): the copy shown is, for the reader's own task with a copy in
#   THIS checkout (the -C one), that copy, as task show binds it [R1-19 review 3]: this checkout
#   is the developer's authority over their own work in progress, and task set --status paused,
#   confirm and home add no stamp, so ranking by stamps alone would let an older copy of the same
#   rank win at random; for every other task, the copy with the highest capped rank (lib/wiki-
#   task.sh: the derived updated with every stamp capped at now, so a stamp ahead of the clock
#   counts as now and one later than now plus a day not at all), ties by the lower blob id. Its
#   status, owner_key and title are shown; done and abandoned hide the task. The next step shown
#   is the newest Continue Point line across every copy of that task (same created), by capped
#   stamp, then by the stamp itself, then by the lower blob id; a line stamped later than now plus
#   a day is ignored; its " · checkpoint: ..." part is left out.
#   Per developer, the focus shown is the copy with the highest capped updated (ties by the lower
#   blob id; the pending line ranks by its own stamp and wins a tie: it is always the later
#   statement, since a focus written on a task branch removes it).
#   Age [RT-18]: another developer's task or focus whose rank is older than 14 days is labelled
#   stale, older than 30 days (or without a stamp) hidden; the reader's own are never hidden by
#   age. Developers: the reader first, then by their newest rank, then by key. A task whose
#   owner_key is not a key is listed under "(no valid owner_key)".
#   OUTPUT SAFETY: every field read from a record or a focus file prints through lib/wiki-task.sh's
#   san() (controls, a tab included, line and paragraph separators, bidi and invisible format
#   characters as "?", secret shapes as "[redacted]"), then is cut to its width (never inside a
#   UTF-8 sequence): the text of a teammate's pushed branch is data an agent reads, and no field
#   can start a line, add a row or a tab-separated column. A copy whose task, status, owner_key or
#   created line holds a tab (so that its fields cannot be told apart) is left out, with a notice.
#   Output (show; the budget wiki-output digest-team, 4,000 B, cut with a marker):
#     as of base @ <fetch time>; pushed branches included; local work is invisible
#     <dev-key>[ (you)] · focus: <line>[ / <line>] · <date>[ · stale][ · pending ...] | focus: -
#       <task key> · <status> · <date>[ · stale] · <title, 60 B> · next: <next, 100 B> (<branch, 40 B>) | next: -
#       +<n> more — task list                          (past 6 tasks of one developer)
#     overlap: <path> · also changed by <dev-key> (<task key>) on <ref>[ · +<n> more paths]
#   <fetch time> is the mtime of <git common dir>/FETCH_HEAD as a UTC stamp, or "no fetch yet";
#   <date> the shown copy's capped rank's date. --mine: the reader's block (and the overlap lines)
#   only. With nobody to show, one line says so.
#   Overlap flags: on a task branch only, the paths HEAD changed since its base (git diff --name-only
#   <base>...HEAD) that a pushed ref holding another developer's task also changed in its own
#   commits (one git log --stdin --source over those refs, ^ every base and ^HEAD; a commit two of
#   those refs share counts for the one git reached it through first). The wiki's own files never
#   count. Pushed refs in for-each-ref's order; at most 5 lines (--section: 2). The ref's developer
#   and task: the lowest task key among its records of another owner. No commit author is read
#   for the view ("authors off"): a developer is their key.
#   --section (digest section 6: its 400 B cap, R1-21's DIGEST_SECTIONS, never exceeded):
#     team: as of base; pushed branches included; local work is invisible
#     <dev-key>[ (you)]: <n> active, <n> paused[, <n> other][ (<n> stale)] · focus: <line> | no open task ...
#     overlap: <path, 30 B> · <dev-key> (<task key>)
#     +<n> more — team show
#   (the fetch time is the digest header's), at most 4 developers, one line each (at most 64 B),
#   then at most 2 overlap lines (at most 64 B), then the marker when a developer or a flag was left
#   out. Lines are dropped from the end (other developers first, then flags) until it fits: the
#   header, the reader's line, two flags and the marker always do.
#
# EARLY VISIBILITY [RT-05]. wiki_team_push_offer <worktree> <branch> <key>, for task attach (R1-19,
# at the integration step; it sources this file, which then leaves lib/wiki-task.sh as it is): with
# git config sumela.pushOnAttach offer (any scope), prints, last, an
# offer to push the branch so teammates see the task now, and the exact command; it never pushes
# (the tool never touches the network: the agent asks, then runs it). Off (unset or "off"): nothing.
# Another value: a notice, nothing offered. The remote: branch.<b>.pushRemote, remote.pushDefault,
# branch.<b>.remote, the first base's remote, origin, the only remote; none: a notice. Nothing is
# offered when refs/remotes/<remote>/<b> already is the branch's tip.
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

WTM_ME="" WTM_ME_SET=false WTM_EPOCH="" WTM_C14="" WTM_C30="" WTM_COMMON="" WTM_FETCH="" WTM_CAP=8
WTM_PFILE="" WTM_P_KEY="" WTM_P_UPD="" WTM_P_L1="" WTM_P_L2="" WTM_HDR=""
WTM_SECTION_CAP=400   # digest section 6's cap: R1-21's DIGEST_SECTIONS "team:400:cut" (the plan's table)
WTM_CACHE_FORMAT=1 WTM_WROTE=false
_wtm_usage="team takes: key --detect | key --write <key> | focus \"<text>\" [\"<second line>\"] | focus --flush | show [--all] [--mine | --section]; lib/wiki-team.sh documents them"

# The template, verbatim (docs/second-brain/template/wiki/team-member.md.template holds the same text).
_wtm_template() {
  cat <<'EOF'
---
type: team-member
developer_key: <dev-key>
---

## Focus
- <focus>
updated: <UTC>
EOF
}

# _wtm_render <key> <utc> <line> [<line>]: the focus file's text, the template filled
_wtm_render() {
  _wtm_template | WTM_K="$1" WTM_U="$2" WTM_L1="$3" WTM_L2="${4:-}" LC_ALL=C awk '
    $0 == "developer_key: <dev-key>" { print "developer_key: " ENVIRON["WTM_K"]; f++; next }
    $0 == "- <focus>" { print "- " ENVIRON["WTM_L1"]; if (ENVIRON["WTM_L2"] != "") print "- " ENVIRON["WTM_L2"]; f++; next }
    $0 == "updated: <UTC>" { print "updated: " ENVIRON["WTM_U"]; f++; next }
    { print }
    END { exit (f == 3) ? 0 : 1 }'
}

_wtm_key_ok() {  # <key>: [a-z0-9-], a letter or digit first, at most 40 (no process)
  case "$1" in [abcdefghijklmnopqrstuvwxyz0123456789]*) ;; *) return 1 ;; esac
  case "$1" in *[!abcdefghijklmnopqrstuvwxyz0123456789-]*) return 1 ;; esac
  [ "${#1}" -le 40 ]
}

# _wtm_me: WTM_ME, sumela.devKey when it is a key ("" when unset or not a key; WTM_ME_SET says set)
_wtm_me() {
  _wt_me
  WTM_ME="$WT_ME" WTM_ME_SET=false
  [ -n "$WT_ME" ] && WTM_ME_SET=true
  _wtm_key_ok "$WTM_ME" || WTM_ME=""
  return 0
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
  local out
  [ -n "$WTM_EPOCH" ] && return 0
  WTM_EPOCH="$(date +%s)" || internal_error "date failed"
  case "$WTM_EPOCH" in ''|*[!0123456789]*) internal_error "date +%s printed no number" ;; esac
  out="$(LC_ALL=C awk -v e="$WTM_EPOCH" "$_WTM_AWK_ISO"'BEGIN { print iso(e); print iso(e + 86400); print iso(e - 14 * 86400); print iso(e - 30 * 86400) }')" ||
    internal_error "computing the dates failed"
  WT_NOW="${out%%"$WIKI_NL"*}"; out="${out#*"$WIKI_NL"}"
  WT_NOW1="${out%%"$WIKI_NL"*}"; out="${out#*"$WIKI_NL"}"
  WTM_C14="${out%%"$WIKI_NL"*}"; WTM_C30="${out#*"$WIKI_NL"}"
  WT_TODAY="${WT_NOW%%T*}"
}

_wtm_need_wiki() {  # <command>: a git work tree whose wiki git sees
  wiki_work_tree || refuse "team $1: $(wiki_safe "$WIKI_ROOT") is not in a git work tree"
  [ -n "$WIKI_TOP_REL" ] || refuse "team $1: the wiki ($(wiki_safe "$WIKI_DIR")) is outside this install's git work tree; focus files and the team view live in the repository's history"
}

_wtm_common() {  # WTM_COMMON: the git common dir (absolute; git 2.31 or later)
  [ -n "$WTM_COMMON" ] && return 0
  WTM_COMMON="$(wiki_git rev-parse --path-format=absolute --git-common-dir)" || internal_error "git rev-parse --git-common-dir failed"
  case "$WTM_COMMON" in
    *"$WIKI_NL"*|''|-*) refuse "team: needs git 2.31 or later (git rev-parse --path-format=absolute); this git answered with something else" ;;
    /*|[A-Za-z]:/*) ;;
    *) refuse "team: needs git 2.31 or later (git rev-parse --path-format=absolute); this git answered with a relative path" ;;
  esac
}

# _wtm_state_dir: WIKI_STATE_DIR, the developer's state directory, found once per run as
# wiki_notice finds it (they share it); "-" when there is none
_wtm_state_dir() {
  local lib="$WIKI_TOOL_ROOT/scripts/lib/sumela-state.sh" why=""
  [ -n "$WIKI_STATE_DIR" ] && return 0
  WIKI_STATE_DIR=-
  if [ ! -f "$lib" ]; then why="$lib is missing"
  elif ! { command -v sumela_state_dir >/dev/null 2>&1 || . "$lib"; }; then why="$lib cannot be read"
  elif WIKI_STATE_DIR="$(sumela_state_dir --create --root "$WIKI_ROOT")" && [ -n "$WIKI_STATE_DIR" ]; then :
  else WIKI_STATE_DIR=-; why="no state directory"
  fi
  WIKI_STATE_WHY="$why"
  return 0
}

# --- Text checks ------------------------------------------------------------------------------

# _wtm_text <var> <what> <value>: a focus line. A control character, bytes that are not UTF-8, an
# invisible character or a secret shape: exit 3 (lib/wiki-task.sh's textbad(), as given); outer
# spaces trimmed, runs as one; empty or over 200 B: exit 2. The value is never printed.
_wtm_text() {
  local _tv="$1" what="$2" out rc
  out="$(WIKI_T="$3" LC_ALL=C awk "$_WT_AWK_U8$_WT_AWK_SAN"'BEGIN { t = ENVIRON["WIKI_T"]; w = textbad(t)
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

# --- key ----------------------------------------------------------------------------------------

_wtm_sha256() {  # stdin -> lowercase hex
  if command -v sha256sum >/dev/null 2>&1; then sha256sum
  elif command -v shasum >/dev/null 2>&1; then shasum -a 256
  else openssl dgst -sha256 -r
  fi | cut -d' ' -f1
}

# _wtm_email: WTM_EMAIL, the address this developer's commits carry: GIT_AUTHOR_EMAIL when set,
# else git config user.email ("" when neither)
_wtm_email() {
  local rc
  if [ -n "${GIT_AUTHOR_EMAIL:-}" ]; then WTM_EMAIL="$GIT_AUTHOR_EMAIL"; return 0; fi
  WTM_EMAIL="$(wiki_git config --get user.email)"; rc=$?
  [ "$rc" -le 1 ] || internal_error "git config failed (exit $rc) reading user.email"
  [ "$rc" -eq 0 ] || WTM_EMAIL=""
  return 0
}

_wtm_cmd_key() {
  local mode="" val="" email lp lc h cur=""
  case "${1:-}" in
    --detect) [ $# -eq 1 ] || usage_error "team key --detect takes nothing more"; mode=detect ;;
    --write) [ $# -eq 2 ] || usage_error "team key --write takes one key"; mode=write; val="$2" ;;
    *) usage_error "team key takes --detect or --write <key>" ;;
  esac
  if [ "$mode" = write ]; then
    _wtm_key_ok "$val" || usage_error "team key --write: a key is [a-z0-9-], a letter or digit first, at most 40 characters"
  fi
  wiki_work_tree || refuse "team key: $(wiki_safe "$WIKI_ROOT") is not in a git work tree"
  _wtm_me; cur="$WT_ME"
  if [ "$mode" = detect ]; then
    email="$(wiki_git config --get user.email)"
    [ -n "$email" ] || refuse "team key --detect: git config user.email is not set; set it, or choose a key yourself ([a-z0-9-], at most 40) and run team key --write <key>"
    lp="$(WTM_E="$email" LC_ALL=C awk 'BEGIN { e = ENVIRON["WTM_E"]; sub(/^[ \t]+/, "", e); sub(/[ \t]+$/, "", e)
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
    printf '  %s  a hash of the whole address: suits a public repository (the address cannot be read from it)\n' "$h"
    if [ -n "$cur" ]; then printf 'sumela.devKey is %s now\n' "$(wiki_safe "$cur")"; else echo "sumela.devKey is not set"; fi
    echo "choose one with the user, then: team key --write <key>"
    return 0
  fi
  if [ "$cur" = "$val" ]; then echo "sumela.devKey: $val (unchanged)"; return 0; fi
  wiki_rt; _wtm_clock
  [ -z "$WIKI_TOP_REL" ] || _wtm_claim_check "$val" "key --write"
  wiki_git config --local sumela.devKey "$val" || internal_error "git config --local sumela.devKey failed"
  [ "$(wiki_git config --local --get sumela.devKey)" = "$val" ] || internal_error "sumela.devKey does not read back as $val"
  echo "sumela.devKey: $val"
  if [ -n "$cur" ]; then
    echo "(it was $(wiki_safe "$cur"): records keep their owner_key; task set --owner $val --task <key> hands one over)"
  fi
  return 0
}

# --- Claims and parallel branches ------------------------------------------------------------------

# _wtm_claim_check <key> <command>: CLAIMS (header); exit 3 when the key is someone else's
_wtm_claim_check() {
  local key="$1" cmd="$2" rel bad refs adders mine mapped x lab
  rel="$WIKI_TOP_REL/_team/$key.md"
  # 1. every copy's developer_key
  wiki_copies_framed --all "_team/$key.md" > "$RT/claim.framed" ||
    internal_error "cannot read every copy of _team/$key.md (git's message is above)"
  bad="$(WTM_K="$key" LC_ALL=C awk "$_WT_AWK_U8$_WT_AWK_SAN"'
    function done_() { if (on && !said && dk != ENVIRON["WTM_K"]) { said = 1; print san(u8fix(where)) "\t" (dk == "" ? "(none)" : san(u8fix(dk))); exit } }
    /^@\t/ { done_(); x = substr($0, 3); kind = x; sub(/\t.*$/, "", kind); where = x; sub(/^[^\t]*\t/, "", where)
             if (kind == "ref") { sub(/^refs\/heads\//, "", where); sub(/^refs\/remotes\//, "", where) } else where = "worktree " where
             on = 1; ln = 0; fm = 0; dk = ""; split("", seen); next }
    { s = substr($0, 2); ln++
      if (ln == 1 && s == "---") { fm = 1; next }
      if (fm) { if (s == "---") { fm = 0; next }
        k = s; sub(/:.*$/, "", k); if (k in seen) next; seen[k] = 1
        if (k == "developer_key") { v = s; if (index(v, ":")) sub(/^[^:]*:[ \t]*/, "", v); else v = ""; sub(/[ \t]+$/, "", v); dk = v } } }
    END { done_() }' < "$RT/claim.framed")" || internal_error "reading the copies of _team/$key.md failed"
  if [ -n "$bad" ]; then
    refuse "team $cmd: _team/$key.md on ${bad%%"$WIKI_TAB"*} is not $key's: its developer_key is ${bad#*"$WIKI_TAB"}; a key names one developer. Choose another key (team key --detect), or fix that file. Nothing was written."
  fi
  # 2. the commits that added it, and their authors
  wiki_candidate_refs_load --all || internal_error "cannot list the refs (git's message is above)"
  refs="$WIKI_CANDIDATES_ALL"
  { [ -n "$refs" ] && printf '%s\n' "$refs"; wiki_git rev-parse -q --verify HEAD > /dev/null && echo HEAD; } > "$RT/claim.revs"
  [ -s "$RT/claim.revs" ] || return 0
  wiki_git log --stdin --diff-filter=A --no-renames --source --format='%H%x09%P%x09%ae%x09%aE%x09%S' -- "$rel" < "$RT/claim.revs" > "$RT/claim.log" ||
    internal_error "git log failed (the commits that added _team/$key.md)"
  adders="$(LC_ALL=C awk -F '\t' '$1 != "" && $2 != "" && !s[$1]++' < "$RT/claim.log")"
  [ -n "$adders" ] || return 0
  _wtm_email
  if [ -z "$WTM_EMAIL" ]; then
    x="${adders%%"$WIKI_NL"*}"
    refuse "team $cmd: _team/$key.md was added by commit $(printf '%s' "${x%%"$WIKI_TAB"*}" | cut -c1-12), and whose it is cannot be told: set git config user.email (the address your commits carry). Nothing was written."
  fi
  mapped="$(wiki_git check-mailmap "<$WTM_EMAIL>" 2>/dev/null)" || mapped=""
  mapped="${mapped#*<}"; mapped="${mapped%>*}"
  x="$(printf '%s\n' "$adders" | WTM_E="$WTM_EMAIL" WTM_M="$mapped" LC_ALL=C awk -F '\t' '
    BEGIN { e = tolower(ENVIRON["WTM_E"]); m = tolower(ENVIRON["WTM_M"]) }
    { if (tolower($3) == e || (m != "" && tolower($4) == m) || tolower($4) == e) next
      print $1 "\t" $5; exit }')"
  [ -z "$x" ] && return 0
  lab="${x#*"$WIKI_TAB"}"; lab="${lab#refs/heads/}"; lab="${lab#refs/remotes/}"
  refuse "team $cmd: the key $key is someone else's: _team/$key.md was added by another author (commit $(printf '%s' "${x%%"$WIKI_TAB"*}" | cut -c1-12), on $(wiki_safe "$lab")); a key names one developer. Choose another key (team key --detect proposes a hash of your address), then team key --write <key>. If that commit is yours under an earlier address, map it to this one in a mailmap file outside the repository (git config mailmap.file <file>). Nothing was written."
}

# _wtm_parallel_check <key>: PARALLEL (header); exit 3 when a base changed the file since HEAD left it,
# or another unmerged branch changed it: either change and this one would conflict when they meet
_wtm_parallel_check() {
  local key="$1" rel b r refs hit
  rel="$WIKI_TOP_REL/_team/$key.md"
  wiki_candidate_refs_load --all || internal_error "cannot list the refs (git's message is above)"
  b="$WT_BRANCH"
  refs="$(printf '%s\n' "$WIKI_CANDIDATES_ALL" | WIKI_B="$BASE_REFS" WTM_BR="$b" LC_ALL=C awk '
    BEGIN { n = split(ENVIRON["WIKI_B"], a, " "); for (i = 1; i <= n; i++) base[a[i]] = 1; br = ENVIRON["WTM_BR"] }
    $0 == "" || ($0 in base) { next }
    $0 == "refs/heads/" br { next }
    index($0, "refs/remotes/") == 1 && length($0) > length(br) + 1 && substr($0, length($0) - length(br)) == "/" br { next }
    { print }')"
  # the bases first: a commit they hold names the base (--source: the first tip that reached it)
  { for r in $BASE_REFS; do printf '%s\n' "$r"; done; [ -z "$refs" ] || printf '%s\n' "$refs"; echo '^HEAD'; } > "$RT/par.revs"
  wiki_git log --stdin --no-renames --source --format='%S' -- "$rel" < "$RT/par.revs" > "$RT/par.log" ||
    internal_error "git log failed (the branches that changed _team/$key.md)"
  hit="$(LC_ALL=C sed -n '/./{p;q;}' "$RT/par.log")"
  [ -n "$hit" ] || return 0
  case " $BASE_REFS " in
    *" $hit "*)
      hit="${hit#refs/heads/}"; hit="${hit#refs/remotes/}"
      refuse "team focus: your focus file changed on the base $(wiki_safe "$hit") since this branch left it; a change here would conflict with that one. Bring the base in first (git merge or rebase onto $(wiki_safe "$hit")), then set the focus. Nothing was written." ;;
  esac
  hit="${hit#refs/heads/}"; hit="${hit#refs/remotes/}"
  refuse "team focus: your focus file is also changed on $(wiki_safe "$hit"), which is merged into no base yet; a second change here would conflict when both merge. Set the focus on that branch, or here once it has merged (if it never will, delete it or revert its change there). Nothing was written."
}

# --- The lock (lib/wiki-task.sh's, with the team's message) ------------------------------------------

# _wtm_lock <name> <what>: <git common dir>/sumela-locks/<name>.lock, R1-19's lock (owner file, stale
# rules, .break, 5 s), refusing with <what> in the message. The loop is _wt_lock's: that one names a
# task record in its refusal.
_wtm_lock() {
  local name="$1" what="$2" lock o waited=0 empty=0 races=0 nonce held
  _wt_lock_dir
  lock="$WT_LOCKS/$name.lock"
  nonce="$$-$RANDOM$RANDOM-$(date +%s)"
  WT_BREAK_EMPTY=0
  while :; do
    if mkdir -- "$lock" 2>/dev/null; then
      printf '%s %s %s %s\n' "$$" "$WT_HOST" "$nonce" "$WT_BOOT" > "$lock/owner" || { rm -rf -- "$lock"; internal_error "cannot write $(wiki_safe "$lock")/owner"; }
      WT_LOCK="$lock" WT_LOCK_ME="$$ $WT_HOST $nonce $WT_BOOT"
      return 0
    fi
    if [ ! -d "$lock" ]; then
      races=$((races + 1)); [ "$races" -lt 50 ] || internal_error "cannot create the lock $(wiki_safe "$lock")"
      continue
    fi
    o="$(_wt_owner "$lock")"
    if [ -z "$o" ]; then
      empty=$((empty + 1))
      if [ "$empty" -ge 20 ] && _wt_lock_break "$lock" ""; then empty=0; continue; fi
    else
      empty=0
      if _wt_lock_stale "$lock" "$o" && _wt_lock_break "$lock" "$o"; then continue; fi
    fi
    if [ "$waited" -ge 50 ]; then
      held=""
      [ -d "$lock.break" ] && held="; $(wiki_safe "$lock.break") is held too ($(wiki_safe "$(_wt_owner "$lock.break")"))"
      refuse "team: $what is locked by another write ($(wiki_safe "$lock"): $(wiki_safe "${o:-no owner yet}")$held); waited 5 s, nothing was written. If no team or task command is running, remove it: rm -r $(_wt_q "$lock")$( [ -d "$lock.break" ] && printf ' %s' "$(_wt_q "$lock.break")")"
    fi
    if sleep 0.1 2>/dev/null; then waited=$((waited + 1)); else sleep 1; waited=$((waited + 10)); fi
  done
}

# --- focus ------------------------------------------------------------------------------------------

_wtm_focus_rel() { printf '%s/_team/%s.md' "$WIKI_TOP_REL" "$1"; }

# _wtm_no_links <top> <path below it>: exit 3 when an existing part of the path is a symbolic link
# (a write never follows one out of the repository)
_wtm_no_links() {
  local p="$1" rest="$2" c
  while [ -n "$rest" ]; do
    c="${rest%%/*}"
    case "$rest" in */*) rest="${rest#*/}" ;; *) rest="" ;; esac
    [ -n "$c" ] || continue
    p="$p/$c"
    [ -L "$p" ] && refuse "team focus: $(wiki_safe "$p") is a symbolic link; a focus write never follows a link. Nothing was written."
  done
  return 0
}

# _wtm_here: what this checkout is when it is no task branch, for messages
_wtm_here() {
  if [ -z "$FIRST_BASE" ]; then printf 'this clone has no base (bases --detect)'
  elif [ -z "$WT_BRANCH" ]; then printf 'HEAD is detached'
  else printf '%s is a base' "$(wiki_safe "$WT_BRANCH")"; fi
}

# _wtm_pending_read: WTM_PFILE (the pending file; "" when there is no state directory) and, when it
# holds a line, WTM_P_KEY, WTM_P_UPD, WTM_P_L1, WTM_P_L2 (a line that does not parse leaves them "")
_wtm_pending_read() {
  local out
  WTM_PFILE="" WTM_P_KEY="" WTM_P_UPD="" WTM_P_L1="" WTM_P_L2=""
  _wtm_state_dir
  [ "$WIKI_STATE_DIR" != - ] || return 0
  WTM_PFILE="$WIKI_STATE_DIR/team-focus-pending"
  wiki_regular_file "$WTM_PFILE" || return 0
  out="$(strip_cr "$WTM_PFILE" | LC_ALL=C awk -F '\t' '
    $1 == "key" && k == "" { k = substr($0, 5); next }
    $1 == "updated" && u == "" { u = substr($0, 9); next }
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

# _wtm_focus_write <key> <utc> <line> [<line>]: the task-branch write (header: focus). Prints what
# it did; 0 written or unchanged; exits otherwise.
_wtm_focus_write() {
  local key="$1" utc="$2" l1="$3" l2="${4:-}" rel f dir cap size old new
  rel="$(_wtm_focus_rel "$key")"
  f="$WIKI_TOP/$rel"
  dir="${f%/*}"
  _wtm_lock "team-$key" "the focus file of $key"
  _wtm_no_links "$WIKI_TOP" "$rel"
  [ ! -e "$f" ] || wiki_regular_file "$f" || refuse "team focus: $(wiki_safe "$rel") is not a regular file. Nothing was written."
  _wtm_claim_check "$key" focus
  _wtm_parallel_check "$key"
  _wtm_render "$key" "$utc" "$l1" "$l2" > "$RT/focus.new" || internal_error "filling the focus template failed"
  wiki_budgets_load; wiki_budget cap wiki-record focus
  size="$(LC_ALL=C wc -c < "$RT/focus.new" | tr -d ' ')"
  [ "$size" -le "$cap" ] || refuse "team focus: the focus file would be $size B, over its $cap B budget (wiki-record focus); shorten the focus. Nothing was written."
  if [ -e "$f" ]; then
    cp -p -- "$f" "$RT/focus.raw" || internal_error "cannot read $(wiki_safe "$f")"
    old="$(strip_cr "$RT/focus.raw" | LC_ALL=C awk '/^## / { s = ($0 == "## Focus"); next } s && /^- / { print }')"
    new="$(LC_ALL=C awk '/^## / { s = ($0 == "## Focus"); next } s && /^- / { print }' < "$RT/focus.new")"
    if [ "$old" = "$new" ] && [ "$(_wt_fm_get "$RT/focus.raw" developer_key)" = "$key" ]; then
      _wt_unlock; WTM_WROTE=false
      echo "focus unchanged in $rel ($(wiki_safe "$(strip_cr "$RT/focus.raw" | LC_ALL=C sed -n 's/^updated: //p' | head -1)"))"
      return 0
    fi
  fi
  mkdir -p -- "$dir" || internal_error "cannot create $(wiki_safe "$dir")"
  _wtm_no_links "$WIKI_TOP" "$rel"
  set -- "developer_key: $key" "- $l1" "updated: $utc"
  [ -n "$l2" ] && set -- "$@" "- $l2"
  _wiki_write_tmp "$f" < "$RT/focus.new" || internal_error "the write did not land in $(wiki_safe "$f"); see above"
  [ -z "$(_wiki_missing_lines "$WIKI_TMP" "$@")" ] || { _wt_tmp_drop; internal_error "the new text of $(wiki_safe "$rel") misses a line; nothing was written"; }
  if [ -e "$RT/focus.raw" ]; then
    cmp -s -- "$f" "$RT/focus.raw" || { _wt_tmp_drop; internal_error "$rel changed while this write was prepared; nothing was written: run the command again"; }
  else
    [ ! -e "$f" ] || { _wt_tmp_drop; internal_error "$rel appeared while this write was prepared; nothing was written: run the command again"; }
  fi
  _wt_lock_mine || { _wt_tmp_drop; internal_error "the lock on the focus file of $key is no longer this run's (it was broken as stale); nothing was written: run the command again"; }
  _wiki_rename_tmp "$f" || internal_error "the write did not land in $(wiki_safe "$f"); see above"
  wiki_reread_check "$f" "$@" || internal_error "$(wiki_safe "$f") was written, but reading it back misses a line (above)"
  _wt_unlock; WTM_WROTE=true
  echo "focus written to $rel (updated $utc); memory commit:"
  echo "  git -C $(_wt_q "$WIKI_TOP") add -- $(_wt_q "$rel") && git -C $(_wt_q "$WIKI_TOP") commit -m $(_wt_q "docs(memory): focus $key") -- $(_wt_q "$rel")"
  return 0
}

_wtm_cmd_focus() {
  local a l1="" l2="" n=0 flush=false raw1="" raw2="" seen_end=false here
  for a in "$@"; do
    if [ "$seen_end" = false ]; then
      case "$a" in
        --) seen_end=true; continue ;;
        --flush) flush=true; continue ;;
        -*) usage_error "team focus: an unknown option (focus \"<text>\" [\"<second line>\"], focus --flush; -- before a text that starts with -)" ;;
      esac
    fi
    n=$((n + 1))
    case "$n" in 1) raw1="$a" ;; 2) raw2="$a" ;; *) usage_error "team focus: at most two lines" ;; esac
  done
  if [ "$flush" = true ]; then
    [ "$n" -eq 0 ] || usage_error "team focus --flush takes no text"
  else
    [ "$n" -ge 1 ] || usage_error "team focus: usage: team focus \"<text>\" [\"<second line>\"] | team focus --flush"
    _wtm_text l1 "focus" "$raw1"
    [ "$n" -lt 2 ] || _wtm_text l2 "second focus line" "$raw2"
  fi
  _wtm_need_wiki focus
  wiki_rt; _wtm_clock
  _wtm_me
  if [ -z "$WTM_ME" ]; then
    if [ "$WTM_ME_SET" = true ]; then refuse "team focus: sumela.devKey is not a key ([a-z0-9-], at most 40): team key --detect, then team key --write <key>. Nothing was written."; fi
    refuse "team focus: sumela.devKey is not set, so the focus file has no name: team key --detect, then team key --write <key>. Nothing was written."
  fi
  _wt_branch_state
  _wtm_pending_read
  if [ "$flush" = true ]; then
    if [ -z "$WTM_PFILE" ] || ! wiki_regular_file "$WTM_PFILE"; then echo "team focus --flush: nothing pending"; return 0; fi
    [ "$WTM_P_KEY" = "$WTM_ME" ] || refuse "team focus --flush: the pending focus was kept for $(wiki_safe "${WTM_P_KEY:-no key}"), not for $WTM_ME (sumela.devKey); run team focus again to replace it. It stays pending ($(wiki_safe "$WTM_PFILE"))."
    _wtm_stamp_ok "$WTM_P_UPD" || refuse "team focus --flush: the pending focus in $(wiki_safe "$WTM_PFILE") has no valid stamp; run team focus again to replace it, or remove that file. Nothing was written."
    [ -n "$WTM_P_L1" ] || refuse "team focus --flush: the pending focus in $(wiki_safe "$WTM_PFILE") holds no line; run team focus again, or remove that file. Nothing was written."
    _wtm_text l1 "pending focus" "$WTM_P_L1"
    [ -z "$WTM_P_L2" ] || _wtm_text l2 "pending second focus line" "$WTM_P_L2"
    [ "$WT_TASKBR" = true ] || refuse "team focus --flush: this is no task branch ($(_wtm_here)); the focus stays pending until a run on a task branch. Nothing was written."
    here="$WIKI_TOP/$(_wtm_focus_rel "$WTM_ME")"
    if wiki_regular_file "$here"; then
      a="$(strip_cr "$here" | LC_ALL=C awk '/^## / { s = ($0 == "## Focus"); next } s && /^updated: / { print substr($0, 10); exit }')"
      if _wtm_stamp_ok "$a" && [ "$a" \> "$WTM_P_UPD" ]; then
        rm -f -- "$WTM_PFILE" || internal_error "cannot remove $(wiki_safe "$WTM_PFILE")"
        echo "team focus --flush: the focus in $(_wtm_focus_rel "$WTM_ME") ($a) is newer than the pending one ($WTM_P_UPD); the pending one was dropped, nothing written"
        return 0
      fi
    fi
    _wtm_focus_write "$WTM_ME" "$WTM_P_UPD" "$l1" "$l2"
    rm -f -- "$WTM_PFILE" || internal_error "the focus was written, but $(wiki_safe "$WTM_PFILE") cannot be removed: remove it"
    if [ "$WTM_WROTE" = true ]; then echo "(the pending focus of $WTM_P_UPD is written; it is no longer pending)"
    else echo "(the pending focus of $WTM_P_UPD held what the file holds; it is no longer pending)"; fi
    return 0
  fi
  if [ "$WT_TASKBR" != true ]; then
    [ "$WIKI_STATE_DIR" != - ] && [ -n "$WTM_PFILE" ] ||
      refuse "team focus: this is no task branch, and the developer's state directory, where the line would wait, cannot be found (${WIKI_STATE_WHY:-}). Nothing was written."
    { printf 'key\t%s\nupdated\t%s\nline\t%s\n' "$WTM_ME" "$WT_NOW" "$l1"; [ -z "$l2" ] || printf 'line\t%s\n' "$l2"; } |
      sumela_state_write --root "$WIKI_ROOT" team-focus-pending || internal_error "cannot write $(wiki_safe "$WTM_PFILE")"
    echo "focus kept, not written: $(_wtm_here), and a focus file is written only on a task branch. It waits in $(wiki_safe "$WTM_PFILE") and is written by the next memory commit on a task branch (team focus --flush there)."
    return 0
  fi
  _wtm_focus_write "$WTM_ME" "$WT_NOW" "$l1" "$l2"
  if [ -n "$WTM_PFILE" ] && wiki_regular_file "$WTM_PFILE"; then
    rm -f -- "$WTM_PFILE" || internal_error "cannot remove $(wiki_safe "$WTM_PFILE")"
    echo "(a pending focus of ${WTM_P_UPD:-an unknown time} was dropped: this one supersedes it)"
  fi
  return 0
}

# --- Early visibility (task attach, at the integration step) [RT-05] ---------------------------------

# wiki_team_push_offer <worktree> <branch> <key>: EARLY VISIBILITY (header). 0 always (a git failure
# exits 1).
wiki_team_push_offer() {
  local wt="$1" br="$2" key="$3" v rc remote="" r tip rtip
  v="$(wiki_git config --get sumela.pushOnAttach)"; rc=$?
  [ "$rc" -le 1 ] || internal_error "git config failed (exit $rc) reading sumela.pushOnAttach"
  case "$v" in
    ''|off) return 0 ;;
    offer) ;;
    *) wiki_notice team-push "sumela.pushOnAttach is '$(wiki_safe "$v")', neither offer nor off: nothing is offered"; return 0 ;;
  esac
  wiki_bases_load || internal_error "cannot read the bases (git's message is above)"
  for v in "branch.$br.pushRemote" remote.pushDefault "branch.$br.remote"; do
    r="$(wiki_git config --get "$v")"; rc=$?
    [ "$rc" -le 1 ] || internal_error "git config failed (exit $rc) reading $v"
    if [ -n "$r" ] && [ "$r" != . ]; then remote="$r"; break; fi
  done
  if [ -z "$remote" ] && [ -n "$FIRST_BASE" ]; then
    while IFS= read -r r; do
      [ -n "$r" ] || continue
      case "$FIRST_BASE" in "refs/remotes/$r/"*) [ ${#r} -gt ${#remote} ] && remote="$r" ;; esac
    done <<EOF
$WIKI_REMOTES
EOF
  fi
  if [ -z "$remote" ]; then
    case "$WIKI_NL$WIKI_REMOTES" in *"${WIKI_NL}origin$WIKI_NL"*) remote=origin ;; esac
  fi
  if [ -z "$remote" ] && [ "$(printf '%s' "$WIKI_REMOTES" | LC_ALL=C grep -c .)" = 1 ]; then remote="${WIKI_REMOTES%"$WIKI_NL"}"; fi
  if [ -z "$remote" ]; then wiki_notice team-push "sumela.pushOnAttach is offer, but this clone has no remote to push $(wiki_safe "$br") to: nothing is offered"; return 0; fi
  tip="$(wiki_git rev-parse -q --verify "refs/heads/$br^{commit}")" || return 0
  rtip="$(wiki_git rev-parse -q --verify "refs/remotes/$remote/$br^{commit}")" || rtip=""
  [ "$tip" = "$rtip" ] && return 0
  echo "pushOnAttach: teammates see $key in the team view only once $(wiki_safe "$br") is pushed. Ask the user; on a yes, run:"
  if [ -n "$rtip" ]; then
    echo "  git -C $(_wt_q "$wt") push $(_wt_q "$remote") $(_wt_q "$br")"
  else
    echo "  git -C $(_wt_q "$wt") push -u $(_wt_q "$remote") $(_wt_q "$br")"
  fi
  return 0
}

# --- The team view: sources --------------------------------------------------------------------------

# _WTM_AWK_PARSE: framed copies in (wiki_copies_framed's frames: "@<TAB>ref<TAB><n>" from
# _wiki_frame_blobs, "@<TAB>worktree<TAB><file>" from _wiki_frame_files, then "|<line>"s); the
# first file is the meta table, "<n><TAB><T|F><TAB><src><TAB><where><TAB><name><TAB><blob><TAB>
# <local><TAB><file or ->". One row per copy out:
#   T <src> <where> <name> <blob> <local> <status> <owner_key> <updated> <title> <created>
#     <cp stamp> <cp branch> <cp next> <future>                       (15 fields)
#   F <src> <where> <name> <blob> <local> <developer_key> <updated> <line> <line> <future>   (11)
#   X <src> <where> <name> <blob> <local>      a record whose fields cannot be told apart
# A record's fields are lib/wiki-task.sh's (_WT_AWK_FIELDS one(): status, owner_key, updated,
# title, future); a tab in what this parse adds reads as \001 (san() prints "?" for both).
_WTM_AWK_PARSE='
function tabx(s) { gsub(/\t/, "\001", s); return s }
function fmv(s,   v) { v = s; if (index(v, ":")) sub(/^[^:]*:[ \t]*/, "", v); else v = ""; sub(/[ \t]+$/, "", v); return v }
function lastck(t,   i, k, n) { k = " \302\267 checkpoint: "; n = length(k); for (i = length(t) - n + 1; i > 0; i--) if (substr(t, i, n) == k) return i; return 0 }
function rec(m,   r, f, nf, i, s, sec, fm, ln, k, cr, br, st, nx, bst, bbr, bnx, p, seen) {
  r = one(NL); nf = split(r, f, "\t")
  if (nf != 10) { print "X\t" m; return }
  cr = ""; fm = 0; ln = 0; sec = ""; split("", seen); bst = ""; bbr = ""; bnx = ""; br = ""
  for (i = 1; i <= NL; i++) { s = L[i]; ln++
    if (ln == 1 && s == "---") { fm = 1; continue }
    if (fm) { if (s == "---") { fm = 0; continue }
      k = s; sub(/:.*$/, "", k); if (k in seen) continue; seen[k] = 1
      if (k == "created") cr = fmv(s); continue }
    if (s ~ /^## /) { sec = s; continue }
    if (sec != "## Continue Point") continue
    if (s ~ /^### /) { br = substr(s, 5); continue }
    if (s ~ /^- [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T/) {
      st = substr(s, 3, 20); if (now1 != "" && st > now1) continue
      if (bst == "" || st > bst) { bst = st; bbr = br; nx = s; sub(/^- [^ ]+ \302\267 /, "", nx); p = lastck(nx); if (p) nx = substr(nx, 1, p - 1); bnx = nx } } }
  print "T\t" m "\t" u8fix(f[2]) "\t" u8fix(f[3]) "\t" u8fix(f[5]) "\t" f[8] "\t" tabx(u8fix(cr)) "\t" (bst == "" ? "-" : tabx(u8fix(bst))) "\t" (bst == "" ? "-" : tabx(u8fix(bbr))) "\t" (bst == "" ? "-" : tabx(u8fix(bnx))) "\t" u8fix(f[9]) }
function foc(m,   i, s, ln, fm, sec, k, seen, dk, up, l1, l2, nl, fut, hu) {
  dk = ""; up = ""; l1 = ""; l2 = ""; nl = 0; fm = 0; ln = 0; sec = ""; fut = "-"; hu = 0; split("", seen)
  for (i = 1; i <= NL; i++) { s = L[i]; ln++
    if (ln == 1 && s == "---") { fm = 1; continue }
    if (fm) { if (s == "---") { fm = 0; continue }
      k = s; sub(/:.*$/, "", k); if (k in seen) continue; seen[k] = 1
      if (k == "developer_key") dk = fmv(s); continue }
    if (s ~ /^## /) { sec = s; continue }
    if (sec != "## Focus") continue
    if (s ~ /^- / && nl < 2) { if (++nl == 1) l1 = substr(s, 3); else l2 = substr(s, 3); continue }
    if (!hu && s ~ /^updated:/) { hu = 1; up = fmv(s) } }
  if (up !~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z$/) up = "-"
  else if (now1 != "" && up > now1) { fut = up; up = "-" }
  print "F\t" m "\t" tabx(u8fix(dk)) "\t" up "\t" tabx(u8fix(l1)) "\t" tabx(u8fix(l2)) "\t" fut }
function flush() { if (cn == "") return
  if (K[cn] == "T") rec(M[cn]); else foc(M[cn]); cn = "" }
BEGIN { FS = "\t" }
FILENAME == ARGV[1] { K[$1] = $2; M[$1] = $3 "\t" tabx($4) "\t" $5 "\t" $6 "\t" $7; if ($8 != "-") P[$8] = $1; next }
/^@\t/ { flush(); x = substr($0, 3); kd = x; sub(/\t.*$/, "", kd); w = x; sub(/^[^\t]*\t/, "", w)
         cn = (kd == "ref") ? w : ((w in P) ? P[w] : ""); NL = 0; next }
/^\|/ { L[++NL] = substr($0, 2); next }
END { flush() }'

# _wtm_parse <meta> <framed> <out>: the rows (above), appended to <out>
_wtm_parse() {
  WT_CUR="" WT_NOW1="$WT_NOW1" WT_NOW="$WT_NOW" LC_ALL=C awk -v list=/dev/null -v batch= \
    "$_WT_AWK_U8$_WT_AWK_FIELDS$_WTM_AWK_PARSE" "$1" "$2" >> "$3" || internal_error "reading the records and focus files failed"
}

# _wtm_frame <meta>: the copies the meta table names, framed: the blobs through one cat-file
# (_wiki_frame_blobs), the files through one read (_wiki_frame_files); 1 when git or a read fails
_wtm_frame() {
  local blobs files
  blobs="$(LC_ALL=C awk -F '\t' '$8 == "-" { print $1 "\t" $6 }' < "$1")" || return 1
  files="$(LC_ALL=C awk -F '\t' '$8 != "-" { print $8 }' < "$1")" || return 1
  if [ -n "$blobs" ]; then _wiki_frame_blobs "$blobs" || return 1; fi
  if [ -n "$files" ]; then _wiki_frame_files "$files" || return 1; fi
  return 0
}

# _wtm_refs: $RT/refs.tsv "<ref><TAB><tree><TAB><p|l>": the pushed refs (refs/remotes, merged into no
# base, committed within 14 days, newest first, at most WTM_CAP), then every local branch merged into
# no base; one for-each-ref
_wtm_refs() {
  local nm="" b out
  for b in $BASE_REFS; do nm="$nm --no-merged=$b"; done
  # shellcheck disable=SC2086
  out="$(wiki_git for-each-ref --sort=-committerdate --format='%(refname)%09%(committerdate:unix)%09%(symref)%09%(tree)' $nm refs/heads refs/remotes)" ||
    internal_error "git for-each-ref failed (the refs merged into no base)"
  printf '%s\n' "$out" | WIKI_CB="$BASE_REFS" LC_ALL=C awk -F '\t' -v cut="$((WTM_EPOCH - 14 * 86400))" -v cap="$WTM_CAP" '
    BEGIN { n = split(ENVIRON["WIKI_CB"], b, " "); for (i = 1; i <= n; i++) base[b[i]] = 1 }
    $1 == "" || $3 != "" || ($1 in base) { next }
    $1 ~ /^refs\/remotes\// { if ($2 + 0 >= cut && np < cap) { np++; print $1 "\t" $4 "\tp" } next }
    $1 ~ /^refs\/heads\// { l[++nl] = $1 "\t" $4 "\tl" }
    END { for (i = 1; i <= nl; i++) print l[i] }' > "$RT/refs.tsv" || internal_error "listing the refs failed"
}

# _wtm_base: $RT/rows.base, the rows of every base's records and focus files, from the cache when it
# matches (header: Sources)
_wtm_base() {
  local key="" r t i=0 trees e cache="$WIKI_STATE/team-cache.tsv" ok=false
  set -- $WIKI_BASES_TREES
  for r in $BASE_REFS; do
    i=$((i + 1)); eval "t=\${$i:-}"
    key="$key $r=$t"
  done
  key="sumela-wiki team cache$WIKI_TAB$WTM_CACHE_FORMAT$WIKI_TAB$WIKI_TOP_REL$WIKI_TAB${key# }"
  if wiki_regular_file "$cache"; then
    if WTM_KEY="$key" LC_ALL=C awk -F '\t' 'NR == 1 { if ($0 != ENVIRON["WTM_KEY"]) exit 1; next }
         ($1 == "T" && NF == 15) || ($1 == "F" && NF == 11) || ($1 == "X" && NF == 6) { next } { exit 1 }
         END { if (NR == 0) exit 1 }' < "$cache"; then
      LC_ALL=C sed 1d "$cache" > "$RT/rows.base" && ok=true
    fi
  fi
  [ "$ok" = true ] && return 0
  # every base's tree against the empty tree: its records and focus files (regular files only)
  trees="$(printf '%s\n' $WIKI_BASES_TREES | LC_ALL=C awk '$0 != "" && !s[$0]++')"
  case "$(printf '%s' "$trees" | head -1)" in
    ????????????????????????????????????????????????????????????????) e=6ef19b41225c5369f1c104d45d8d85efa9b057b53b14b4b9b939dd74decc5321 ;;
    *) e=4b825dc642cb6eb9a060e54bf8d69288fbee4904 ;;
  esac
  : > "$RT/rows.base"
  if [ -n "$trees" ]; then
    printf '%s\n' "$trees" | LC_ALL=C awk -v e="$e" '{ print e " " $0 }' |
      wiki_git diff-tree --stdin -r --raw --no-relative --no-renames -- "$WIKI_TOP_REL/_tasks/" "$WIKI_TOP_REL/_team/" > "$RT/base.dt" ||
      internal_error "git diff-tree failed (the bases' records)"
    # the copies, base by base, a (name, blob) once
    WIKI_B="$BASE_REFS" WIKI_T="$WIKI_BASES_TREES" WTM_P="$WIKI_TOP_REL/" LC_ALL=C awk "$_WTM_AWK_NAMES"'
      BEGIN { nb = split(ENVIRON["WIKI_B"], b, " "); split(ENVIRON["WIKI_T"], tr, " "); pre = ENVIRON["WTM_P"] }
      /^[0-9a-f]+ [0-9a-f]+$/ { split($0, h, " "); t = h[2]; next }
      substr($0, 1, 1) != ":" { next }
      { tab = index($0, "\t"); p = substr($0, tab + 1); split(substr($0, 1, tab - 1), m, " ")
        if (m[2] != "100644" && m[2] != "100755") next
        k = kindof(p, pre); if (k == "") next
        c[t] = c[t] + 1; NM[t, c[t]] = k "\t" nameof(p); BL[t, c[t]] = m[4] }
      END { n = 0
        for (i = 1; i <= nb; i++) { t = tr[i]; for (j = 1; j <= c[t]; j++) { split(NM[t, j], q, "\t")
          if ((q[2], BL[t, j]) in seen) continue; seen[q[2], BL[t, j]] = 1
          print ++n "\t" q[1] "\tbase\t" b[i] "\t" q[2] "\t" BL[t, j] "\t0\t-" } } }' < "$RT/base.dt" > "$RT/base.meta" ||
      internal_error "reading the bases' records failed"
    if [ -s "$RT/base.meta" ]; then
      _wtm_frame "$RT/base.meta" > "$RT/base.framed" || internal_error "cannot read the bases' records (git's message is above)"
      _wtm_parse "$RT/base.meta" "$RT/base.framed" "$RT/rows.base"
    fi
  fi
  # the cache: not when a copy holds a stamp ignored as future (it reads again next time)
  if ! LC_ALL=C awk -F '\t' '($1 == "T" && $15 != "-") || ($1 == "F" && $11 != "-") { f = 1; exit } END { exit !f }' < "$RT/rows.base"; then
    _wtm_cache_write "$cache" "$key"
  fi
  return 0
}

# _wtm_cache_write <file> <key line>: the cache, best effort (a failure is said, never fatal). The
# runtime directory gets a .gitignore holding "*" first, so a declined gitignore reconcile can
# never commit it [RU-M8].
_wtm_cache_write() {
  local f="$1"
  wiki_state_mkdir 2>/dev/null || { wiki_err "notice: the team cache was not written ($(wiki_safe "$WIKI_STATE") cannot be created)"; return 0; }
  if [ ! -e "$WIKI_STATE/.gitignore" ]; then printf '*\n' > "$WIKI_STATE/.gitignore" 2>/dev/null || :; fi
  { printf '%s\n' "$2"; cat "$RT/rows.base"; } | write_lf "$f" 2>/dev/null ||
    wiki_err "notice: the team cache was not written ($(wiki_safe "$f"))"
  return 0
}

# Names: kindof(<path>, <wiki prefix>) is T for <prefix>_tasks/<key>.md, F for <prefix>_team/<dev-key>.md,
# "" for anything else; nameof(<path>) its file name without .md
_WTM_AWK_NAMES='
function nameof(p) { sub(/^.*\//, "", p); sub(/\.md$/, "", p); return p }
function kindof(p, pre,   r, n) {
  if (index(p, pre) != 1) return ""; r = substr(p, length(pre) + 1)
  if (index(r, "_tasks/") == 1) { n = substr(r, 8); if (n ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[a-z0-9][a-z0-9-]*\.md$/ && length(n) <= 63) return "T"; return "" }
  if (index(r, "_team/") == 1) { n = substr(r, 7); if (n ~ /^[a-z0-9][a-z0-9-]*\.md$/ && length(n) <= 43) return "F"; return "" }
  return "" }'

# _wtm_ref_rows: the rows of what the refs' own commits changed (header: Sources); $RT/rows.ref
_wtm_ref_rows() {
  local b bt
  : > "$RT/rows.ref"; : > "$RT/attr.tsv"
  [ -s "$RT/refs.tsv" ] || return 0
  { LC_ALL=C cut -f1 "$RT/refs.tsv"; for b in $BASE_REFS; do printf '^%s\n' "$b"; done; } > "$RT/log.revs"
  wiki_git log --stdin --no-renames --name-only --source --format='%x01%S' -- "$WIKI_TOP_REL/_tasks/" "$WIKI_TOP_REL/_team/" < "$RT/log.revs" > "$RT/log.out" ||
    internal_error "git log failed (the records the refs changed)"
  WTM_P="$WIKI_TOP_REL/" LC_ALL=C awk "$_WTM_AWK_NAMES"'
    BEGIN { pre = ENVIRON["WTM_P"] }
    /^\001/ { cur = substr($0, 2); next }
    $0 == "" || cur == "" { next }
    { k = kindof($0, pre); if (k != "" && !s[cur, $0]++) print cur "\t" $0 }' < "$RT/log.out" > "$RT/attr.tsv" ||
    internal_error "reading git log failed"
  [ -s "$RT/attr.tsv" ] || return 0
  bt="${WIKI_BASES_TREES%% *}"
  # each attributed ref's tree against the first base's: the blob there, when it differs
  LC_ALL=C awk -F '\t' 'FILENAME == ARGV[1] { t[$1] = $2; next } { print t[$1] }' "$RT/refs.tsv" "$RT/attr.tsv" |
    LC_ALL=C awk -v b="$bt" '$0 != "" && !s[$0]++ { print b " " $0 }' |
    wiki_git diff-tree --stdin -r --raw --no-relative --no-renames -- "$WIKI_TOP_REL/_tasks/" "$WIKI_TOP_REL/_team/" > "$RT/ref.dt" ||
    internal_error "git diff-tree failed (the refs' records)"
  WTM_P="$WIKI_TOP_REL/" LC_ALL=C awk -F '\t' "$_WTM_AWK_NAMES"'
    BEGIN { pre = ENVIRON["WTM_P"] }
    FILENAME == ARGV[1] { t[$1] = $2; kd[$1] = $3; next }
    FILENAME == ARGV[2] { if ($0 ~ /^[0-9a-f]+ [0-9a-f]+$/) { split($0, h, " "); tr = h[2]; next }
      if (substr($0, 1, 1) != ":") next
      split($1, m, " "); if (m[2] != "100644" && m[2] != "100755") next
      bl[tr, $2] = m[4]; next }
    FILENAME == ARGV[3] { k = kindof($2, pre); x = t[$1]
      if (!((x, $2) in bl)) next
      print ++n "\t" k "\t" (kd[$1] == "p" ? "ref" : "head") "\t" $1 "\t" nameof($2) "\t" bl[x, $2] "\t0\t-" }' \
    "$RT/refs.tsv" "$RT/ref.dt" "$RT/attr.tsv" > "$RT/ref.meta" || internal_error "reading the refs' records failed"
  [ -s "$RT/ref.meta" ] || return 0
  _wtm_frame "$RT/ref.meta" > "$RT/ref.framed" || internal_error "cannot read the refs' records (git's message is above)"
  _wtm_parse "$RT/ref.meta" "$RT/ref.framed" "$RT/rows.ref"
}

# _wtm_local_rows: the reader's own files in every worktree and the pending focus (header: Sources);
# $RT/rows.local
_wtm_local_rows() {
  local wt br d dirs=() n=0 f me="$WTM_ME"
  : > "$RT/rows.local"; : > "$RT/loc.marks"
  [ -n "$me" ] || return 0
  _wt_worktrees
  : > "$RT/loc.files"; : > "$RT/loc.wt"
  while IFS="$WIKI_TAB" read -r wt br; do
    [ -n "$wt" ] || continue
    d="$WIKI_TOP_REL/_tasks"
    if [ -d "$wt/$d" ] && _wtm_dir_ok "$wt" "$d"; then dirs[${#dirs[@]}]="$wt/$d"; printf '%s\t%s\n' "$wt/$d" "$wt" >> "$RT/loc.wt"; fi
    f="$WIKI_TOP_REL/_team/$me.md"
    if _wiki_copy_file_ok "$wt" "$f"; then printf '%s\t%s\n' "$wt/$f" "$wt" >> "$RT/loc.files"; fi
  done < "$RT/wt.tsv"
  if [ ${#dirs[@]} -gt 0 ]; then
    find "${dirs[@]}" -maxdepth 1 -type f -name '*.md' -exec grep -l -F -e "$me" -- {} + > "$RT/loc.grep" 2> "$RT/loc.err"
    [ ! -s "$RT/loc.err" ] || internal_error "reading the worktrees' records failed: $(wiki_safe "$(head -1 "$RT/loc.err")")"
    LC_ALL=C awk -F '\t' 'FILENAME == ARGV[1] { w[$1] = $2; next }
      { d = $0; sub(/\/[^\/]*$/, "", d); if (!(d in w)) next
        n = substr($0, length(d) + 2); if (n !~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[a-z0-9][a-z0-9-]*\.md$/ || length(n) > 63) next
        print $0 "\t" w[d] }' "$RT/loc.wt" "$RT/loc.grep" >> "$RT/loc.files" || internal_error "reading the worktrees' records failed"
  fi
  if [ -s "$RT/loc.files" ]; then
    LC_ALL=C cut -f1 "$RT/loc.files" | wiki_git hash-object --no-filters --stdin-paths > "$RT/loc.blobs" ||
      internal_error "git hash-object failed (the worktrees' records)"
    # a (kind, name, blob) the bases, the refs or an earlier worktree gave is not read again; one
    # in this checkout marks that copy instead (L: the binding of my own task)
    WIKI_TOP_="$WIKI_TOP" LC_ALL=C awk -F '\t' -v mk="$RT/loc.marks" '
      FILENAME == ARGV[1] || FILENAME == ARGV[2] { if ($1 == "T" || $1 == "F") seen[$1 SUBSEP $4 SUBSEP $5] = 1; next }
      FILENAME == ARGV[3] { b[++nb] = $0; next }
      { k = ($1 ~ /\/_team\/[^\/]*$/) ? "F" : "T"; nm = $1; sub(/^.*\//, "", nm); sub(/\.md$/, "", nm); i++
        loc = ($2 == ENVIRON["WIKI_TOP_"]) ? 1 : 0; key = k SUBSEP nm SUBSEP b[i]
        if (key in seen) { if (loc) print "L\t" k "\t" nm "\t" b[i] > mk; next }
        seen[key] = 1
        print ++n "\t" k "\twt\t" $2 "\t" nm "\t" b[i] "\t" loc "\t" $1 }' \
      "$RT/rows.base" "$RT/rows.ref" "$RT/loc.blobs" "$RT/loc.files" > "$RT/loc.meta" || internal_error "reading the worktrees' records failed"
  else
    : > "$RT/loc.meta"
  fi
  # the pending focus, as the focus file it would become
  _wtm_pending_read
  if [ "$WTM_P_KEY" = "$me" ] && [ -n "$WTM_P_L1" ] && _wtm_stamp_ok "$WTM_P_UPD"; then
    _wtm_render "$me" "$WTM_P_UPD" "$WTM_P_L1" "$WTM_P_L2" > "$RT/pending.md" 2>/dev/null &&
      printf '%s\tF\tpending\tpending\t%s\t!\t0\t%s\n' "$(( $(LC_ALL=C awk 'END { print NR }' < "$RT/loc.meta") + 1 ))" "$me" "$RT/pending.md" >> "$RT/loc.meta"
  fi
  if [ -s "$RT/loc.meta" ]; then
    _wtm_frame "$RT/loc.meta" > "$RT/loc.framed" || internal_error "cannot read the worktrees' records (the message above names it)"
    _wtm_parse "$RT/loc.meta" "$RT/loc.framed" "$RT/rows.local"
  fi
  if [ -s "$RT/loc.marks" ]; then cat "$RT/loc.marks" >> "$RT/rows.local" || internal_error "reading the worktrees' records failed"; fi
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

# _wtm_overlap: $RT/myp (the paths HEAD changed since its base) and $RT/refp ("<ref><TAB><path>": the
# paths the pushed refs that hold another developer's task changed in their own commits); empty off
# a task branch
_wtm_overlap() {
  local refs r
  : > "$RT/myp"; : > "$RT/refp"; : > "$RT/refown"
  [ "$WT_TASKBR" = true ] && [ -n "$HEAD_BASE" ] && [ "$HEAD_BASE_HOW" != unborn ] || return 0
  # each pushed ref's other developer: the lowest task key among its records of another owner
  WTM_ME="$WTM_ME" LC_ALL=C awk -F '\t' "$_WTM_AWK_KEYOK"'
    $1 == "T" && $2 == "ref" && keyok($8) && $8 != ENVIRON["WTM_ME"] { if (!($3 in d) || $4 < n[$3]) { d[$3] = $8; n[$3] = $4 }; if (!s[$3]++) o[++k] = $3 }
    END { for (i = 1; i <= k; i++) print o[i] "\t" d[o[i]] "\t" n[o[i]] }' "$RT/rows.ref" > "$RT/refown" || internal_error "reading the refs' owners failed"
  [ -s "$RT/refown" ] || return 0
  refs="$(LC_ALL=C cut -f1 "$RT/refown")"
  wiki_git diff --name-only --no-renames "$HEAD_BASE...HEAD" > "$RT/myp" || internal_error "git diff failed (the paths this branch changed)"
  [ -s "$RT/myp" ] || return 0
  { printf '%s\n' "$refs"; for r in $BASE_REFS; do printf '^%s\n' "$r"; done; echo '^HEAD'; } > "$RT/ov.revs"
  wiki_git log --stdin --no-renames --name-only --source --format='%x01%S' < "$RT/ov.revs" > "$RT/ov.log" ||
    internal_error "git log failed (the paths the pushed refs changed)"
  LC_ALL=C awk '/^\001/ { cur = substr($0, 2); next } $0 != "" && cur != "" && !s[cur, $0]++ { print cur "\t" $0 }' < "$RT/ov.log" > "$RT/refp" ||
    internal_error "reading git log failed"
}

_WTM_AWK_KEYOK='function keyok(k) { return k ~ /^[a-z0-9][a-z0-9-]*$/ && length(k) <= 40 }'

# --- The team view: the view ------------------------------------------------------------------------

# _WTM_AWK_VIEW: the view, a pure function of its input (no input order matters): ARGV[1] the refs
# ("<ref><TAB><tree><TAB><p|l>", for-each-ref's order), ARGV[2] HEAD's paths, ARGV[3] the refs'
# paths ("<ref><TAB><path>"), ARGV[4] each such ref's other developer ("<ref><TAB><dev-key><TAB>
# <task key>"), ARGV[5] the rows. ENVIRON: WTM_ME, WTM_NOW, WTM_C14, WTM_C30, WTM_MODE
# (full | mine | section), WTM_HDR, WTM_TOPREL, WTM_SCAP. Prints the view (--section within WTM_SCAP).
_WTM_AWK_VIEW='
function rk(u) { return (u == "-" || u == "") ? "" : (u > NOW ? NOW : u) }
function beats(r1, b1, r2, b2) { if (r1 != r2) return r1 > r2; return b1 < b2 }
function cpb(i, j,   a, b) { a = rk(TCS[i]); b = rk(TCS[j]); if (a != b) return a > b; if (TCS[i] != TCS[j]) return TCS[i] > TCS[j]; return TB[i] < TB[j] }
function cx(s, n) { return wiki_cut(san(s), n) }
function day(r) { return r == "" ? "-" : cx(wiki_cut(r, 10), 10) }
function short(r) { sub(/^refs\/remotes\//, "", r); sub(/^refs\/heads\//, "", r); return r }
function devlt(a, b) { if (a == ME) return 1; if (b == ME) return 0; if (ACT[a] != ACT[b]) return ACT[a] > ACT[b]; return a < b }
function tlt(a, b) { if (VR[a] != VR[b]) return VR[a] > VR[b]; return VN[a] < VN[b] }
function addev(d, r) { if (!(d in DV)) { DV[d] = 1; DEVS[++ND] = d; ACT[d] = r } else if (r > ACT[d]) ACT[d] = r }
function dlab(d) { return d == "-" ? "(no valid owner_key)" : d }
BEGIN { FS = "\t"; ME = ENVIRON["WTM_ME"]; NOW = ENVIRON["WTM_NOW"]; C14 = ENVIRON["WTM_C14"]; C30 = ENVIRON["WTM_C30"]
  MODE = ENVIRON["WTM_MODE"]; HDR = ENVIRON["WTM_HDR"]; TOP = ENVIRON["WTM_TOPREL"] "/"; SCAP = ENVIRON["WTM_SCAP"] + 0
  DOT = "\302\267"; MD = "\342\200\224" }
FILENAME == ARGV[1] { if ($3 == "p") { PR[++NPR] = $1 }; next }
FILENAME == ARGV[2] { if ($0 != "" && index($0, TOP) != 1) MY[$0] = 1; next }
FILENAME == ARGV[3] { if (index($2, TOP) != 1 && ($2 in MY) && !(($1, $2) in RPS)) { RPS[$1, $2] = 1; RC[$1]++; RP[$1, RC[$1]] = $2 }; next }
FILENAME == ARGV[4] { RD[$1] = $2; RN[$1] = $3; next }
$1 == "T" && NF == 15 { n = ++NT; TS[n] = $2; TW[n] = $3; TN[n] = $4; TB[n] = $5; TL[n] = $6; TST[n] = $7; TO[n] = $8; TU[n] = $9; TT[n] = $10
  TC[n] = $11; TCS[n] = $12; TCB[n] = $13; TCN[n] = $14
  if (!($4 in TG)) { TG[$4] = 1; NAMES[++NN] = $4 }; TI[$4] = TI[$4] " " n; next }
$1 == "F" && NF == 11 { if ($7 != $4) next; n = ++NF_; FS_[n] = $2; FN[n] = $4; FB[n] = $5; FU[n] = $8; F1[n] = $9; F2[n] = $10
  if (!($4 in FG)) { FG[$4] = 1; FNAMES[++NFN] = $4 }; FI[$4] = FI[$4] " " n; next }
END {
  # tasks
  for (j = 1; j <= NN; j++) { nm = NAMES[j]; k = split(substr(TI[nm], 2), ix, " "); w = 0
    for (q = 1; q <= k; q++) { i = ix[q]; if (ME != "" && TL[i] == 1 && TO[i] == ME) { w = i; break } }
    if (!w) for (q = 1; q <= k; q++) { i = ix[q]; if (!w || beats(rk(TU[i]), TB[i], rk(TU[w]), TB[w])) w = i }
    cb = 0
    for (q = 1; q <= k; q++) { i = ix[q]; if (TC[i] != TC[w] || TCS[i] == "-") continue; if (!cb || cpb(i, cb)) cb = i }
    st = TST[w]; if (st == "done" || st == "abandoned") continue
    own = (ME != "" && TO[w] == ME); r = rk(TU[w]); stl = 0
    if (!own) { if (r == "" || r < C30) continue; if (r < C14) stl = 1 }
    d = (TO[w] ~ /^[a-z0-9][a-z0-9-]*$/ && length(TO[w]) <= 40) ? TO[w] : "-"
    v = ++NV; VD[v] = d; VN[v] = nm; VR[v] = r; VS[v] = st; VST[v] = stl; VT[v] = TT[w]
    VCB[v] = cb ? TCB[cb] : "-"; VCN[v] = cb ? TCN[cb] : "-"
    DT[d] = DT[d] " " v; addev(d, r) }
  # focus
  for (j = 1; j <= NFN; j++) { nm = FNAMES[j]; k = split(substr(FI[nm], 2), ix, " "); w = 0
    for (q = 1; q <= k; q++) { i = ix[q]; if (!w || beats(rk(FU[i]), FB[i], rk(FU[w]), FB[w])) w = i }
    own = (ME != "" && nm == ME); r = rk(FU[w]); stl = 0
    if (!own) { if (r == "" || r < C30) continue; if (r < C14) stl = 1 }
    FOC[nm] = 1; FL1[nm] = F1[w]; FL2[nm] = F2[w]; FR[nm] = r; FST[nm] = stl; FP[nm] = (FS_[w] == "pending")
    addev(nm, r) }
  if (MODE == "mine" && !(ME in DV)) { DV[ME] = 1; DEVS[++ND] = ME; ACT[ME] = "" }
  for (i = 2; i <= ND; i++) { t = DEVS[i]; for (j = i - 1; j >= 1 && devlt(t, DEVS[j]); j--) DEVS[j + 1] = DEVS[j]; DEVS[j + 1] = t }
  # overlap flags: pushed refs that hold another developer task, in for-each-ref order
  for (i = 1; i <= NPR; i++) { r = PR[i]; if (!(r in RD) || RC[r] == 0) continue
    m = RC[r]; for (a = 1; a <= m; a++) P[a] = RP[r, a]
    for (a = 2; a <= m; a++) { t = P[a]; for (b = a - 1; b >= 1 && P[b] > t; b--) P[b + 1] = P[b]; P[b + 1] = t }
    NOV++; OVP[NOV] = P[1]; OVD[NOV] = RD[r]; OVN[NOV] = RN[r]; OVR[NOV] = short(r); OVM[NOV] = m - 1 }
  if (MODE == "section") section(); else full()
}
function ovline(i, w) { return "overlap: " cx(OVP[i], w) " " DOT " also changed by " OVD[i] " (" OVN[i] ") on " cx(OVR[i], 60) (OVM[i] > 0 ? " " DOT " +" OVM[i] " more path" (OVM[i] > 1 ? "s" : "") : "") }
function full(   i, d, k, q, v, x, line, ts, nt) {
  print HDR; shown = 0
  for (i = 1; i <= ND; i++) { d = DEVS[i]; if (MODE == "mine" && d != ME) continue; shown++
    line = dlab(d) (d == ME ? " (you)" : "") " " DOT " focus: "
    if (d in FOC) { line = line cx(FL1[d], 120); if (FL2[d] != "") line = line " / " cx(FL2[d], 120)
      line = line " " DOT " " day(FR[d]) (FST[d] ? " " DOT " stale" : "") (FP[d] ? " " DOT " pending (team focus --flush on a task branch writes it)" : "") }
    else line = line "-"
    print line
    nt = split(substr(DT[d], 2), ts, " ")
    for (k = 2; k <= nt; k++) { x = ts[k]; for (q = k - 1; q >= 1 && tlt(x, ts[q]); q--) ts[q + 1] = ts[q]; ts[q + 1] = x }
    for (k = 1; k <= nt && k <= 6; k++) { v = ts[k]
      print "  " VN[v] " " DOT " " cx(VS[v], 20) " " DOT " " day(VR[v]) (VST[v] ? " " DOT " stale" : "") " " DOT " " cx(VT[v], 60) " " DOT " next: " (VCN[v] == "-" ? "-" : cx(VCN[v], 100) " (" cx(VCB[v], 40) ")") }
    if (nt > 6) print "  +" (nt - 6) " more " MD " task list"
    if (nt == 0 && MODE == "mine") print "  (no open task)" }
  if (shown == 0) print "(no open task and no focus on the base or the pushed branches)"
  for (i = 1; i <= NOV && i <= 5; i++) print ovline(i, 80) }
function section(   i, d, k, q, v, ts, na, np, nx, ns, line, ns_, ov, tot, drop, mk, last) {
  H = "team: as of base; pushed branches included; local work is invisible"; ns_ = 0
  for (i = 1; i <= ND && ns_ < 4; i++) { d = DEVS[i]; na = 0; np = 0; nx = 0; ns = 0
    k = split(substr(DT[d], 2), ts, " ")
    for (q = 1; q <= k; q++) { v = ts[q]; if (VS[v] == "active") na++; else if (VS[v] == "paused") np++; else nx++; if (VST[v]) ns++ }
    line = dlab(d) (d == ME ? " (you)" : "") ": "
    if (k == 0) line = line "no open task"
    else { line = line na " active, " np " paused" (nx ? ", " nx " other" : "") (ns ? " (" ns " stale)" : "") }
    line = line " " DOT " focus: " ((d in FOC) ? cx(FL1[d], 64) : "-")
    SL[++ns_] = wiki_cut(line, 64); SD[ns_] = d }
  ov = (NOV < 2) ? NOV : 2
  for (i = 1; i <= ov; i++) OL[i] = wiki_cut("overlap: " cx(OVP[i], 30) " " DOT " " OVD[i] " (" OVN[i] ")", 64)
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

# _wtm_view <rows file> <mode>: the view of the rows ($RT/refs.tsv, $RT/myp, $RT/refp and $RT/refown beside them)
_wtm_view() {
  WTM_ME="$WTM_ME" WTM_NOW="$WT_NOW" WTM_C14="$WTM_C14" WTM_C30="$WTM_C30" WTM_MODE="$2" WTM_HDR="$WTM_HDR" \
    WTM_TOPREL="$WIKI_TOP_REL" WTM_SCAP="$WTM_SECTION_CAP" \
    LC_ALL=C awk "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WTM_AWK_VIEW" "$RT/refs.tsv" "$RT/myp" "$RT/refp" "$RT/refown" "$1"
}

# _wtm_fetch_time: WTM_HDR, the header, with the mtime of <git common dir>/FETCH_HEAD
_wtm_fetch_time() {
  local f s=""
  _wtm_common
  f="$WTM_COMMON/FETCH_HEAD"
  WTM_FETCH="no fetch yet"
  if [ -f "$f" ]; then
    s="$(stat -c '%Y' -- "$f" 2>/dev/null)" || s=""
    case "$s" in ''|*[!0123456789]*) s="$(stat -f '%m' -- "$f" 2>/dev/null)" || s="" ;; esac
    case "$s" in ''|*[!0123456789]*) ;; *) WTM_FETCH="$(LC_ALL=C awk -v e="$s" "$_WTM_AWK_ISO"'BEGIN { print iso(e) }')" ;; esac
  fi
  WTM_HDR="as of base @ $WTM_FETCH; pushed branches included; local work is invisible"
}

_wtm_cmd_show() {
  local a mode=full all=false cap
  for a in "$@"; do
    case "$a" in
      --all) [ "$all" = false ] || usage_error "team show: --all is given twice"; all=true ;;
      --mine) [ "$mode" = full ] || usage_error "team show takes one of --mine and --section"; mode=mine ;;
      --section) [ "$mode" = full ] || usage_error "team show takes one of --mine and --section"; mode=section ;;
      *) usage_error "team show: an unknown argument (--all, --mine, --section)" ;;
    esac
  done
  [ "$all" = true ] && WTM_CAP=20
  _wtm_need_wiki show
  wiki_budgets_load; wiki_rt; _wtm_clock
  _wtm_me
  if [ "$mode" = mine ] && [ -z "$WTM_ME" ]; then
    refuse "team show --mine: sumela.devKey is not set (or not a key), so nothing counts as yours: team key --detect, then team key --write <key>"
  fi
  wiki_bases_load || internal_error "cannot read the bases (git's message is above)"
  [ -n "$FIRST_BASE" ] || refuse "team show: this clone has no base (bases --show says why; bases --detect proposes one), and the team view is read from the base"
  wiki_head_base_find || internal_error "cannot read HEAD and the bases (git's message is above)"
  WT_BRANCH="${HEAD_REF#refs/heads/}" WT_TASKBR=false
  if [ -n "$HEAD_REF" ] && [ "$HEAD_ON_BASE" = false ]; then WT_TASKBR=true; fi
  if [ -z "$WTM_ME" ]; then
    if [ "$WTM_ME_SET" = true ]; then wiki_notice team-no-key "team: sumela.devKey is not a key ([a-z0-9-], at most 40), so your local work is not in the team view: team key --detect, then team key --write <key>"
    else wiki_notice team-no-key "team: sumela.devKey is not set, so your local work is not in the team view: team key --detect, then team key --write <key>"; fi
  fi
  _wtm_fetch_time
  _wtm_refs
  _wtm_base
  _wtm_ref_rows
  _wtm_local_rows
  _wtm_overlap
  # one copy per (name, blob), this checkout's mark kept; then the notices of copies left out
  cat "$RT/rows.base" "$RT/rows.ref" "$RT/rows.local" | WTM_ME="$WTM_ME" LC_ALL=C awk -F '\t' -v OFS='\t' '
    $1 == "X" { print > "/dev/stderr"; next }
    $1 == "L" { k = $2 SUBSEP $3 SUBSEP $4; if (k in at) { split(row[at[k]], f, "\t"); f[6] = 1; r = f[1]; for (i = 2; i in f; i++) r = r "\t" f[i]; row[at[k]] = r }; next }
    $1 != "T" && $1 != "F" { next }
    $1 == "T" && ($2 == "head" || $2 == "wt") && $8 != ENVIRON["WTM_ME"] { next }
    $1 == "F" && ($2 == "head" || $2 == "wt") && $4 != ENVIRON["WTM_ME"] { next }
    { k = $1 SUBSEP $4 SUBSEP $5
      if (k in at) { if ($6 == 1) { split(row[at[k]], f, "\t"); f[6] = 1; r = f[1]; for (i = 2; i <= NF; i++) r = r "\t" f[i]; row[at[k]] = r }; next }
      at[k] = ++n; row[n] = $0 }
    END { for (i = 1; i <= n; i++) print row[i] }' > "$RT/rows" 2> "$RT/rows.x" || internal_error "merging the copies failed"
  if [ -s "$RT/rows.x" ]; then
    LC_ALL=C awk -F '\t' "$_WT_AWK_U8$_WT_AWK_SAN"'{ w = $3; if ($2 == "wt") w = "worktree " w; else { sub(/^refs\/heads\//, "", w); sub(/^refs\/remotes\//, "", w) }
        print "team: the record " $4 " on " san(u8fix(w)) " has a tab in its task, status, owner_key or created line; it is left out of the view" }' "$RT/rows.x" |
      LC_ALL=C sort -u > "$RT/rows.xn"
    while IFS= read -r a; do wiki_notice team-malformed "$a"; done < "$RT/rows.xn"
  fi
  _wtm_view "$RT/rows" "$mode" > "$RT/view.out" || internal_error "rendering the team view failed"
  if [ "$mode" = section ]; then
    [ "$(LC_ALL=C wc -c < "$RT/view.out" | tr -d ' ')" -le "$WTM_SECTION_CAP" ] || internal_error "the team section broke its bound ($WTM_SECTION_CAP B)"
    cat "$RT/view.out"
    return 0
  fi
  wiki_budget cap wiki-output digest-team
  cap_section "$RT/view.out" "$cap" "team show --mine; task list"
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
