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
#   status: active|paused|done|abandoned, created (UTC), spec, plan. No updated: and no branches:
#   line [RT-06]; both are derived:
#     updated   the newest structural stamp: created, each entry's date, each strike's date,
#               each Continue Point and Close-out stamp (a date reads as <date>T00:00:00Z)
#     branches  the ### headings under ## Continue Point
#   Sections: ## Task Ground Rules (R<n>), ## Task Decisions (D<n>), ## Open Questions (Q<n>),
#   ## Agent Notes (N<n>), ## Continue Point, ## Sessions, ## Close-out. "·" is U+00B7, "—" U+2014,
#   "→" U+2192:
#     - R3 · 2026-10-14 · user · <constraint> — <reason>
#     - D2 · 2026-10-15 · agent · <decision> — <rationale> → <home>
#     - ~~R1 · 2026-10-14 · user · <text>~~ — lifted 2026-10-16: <why>
#     - ~~D1 · ... → task~~ — superseded by D2 (2026-10-15): <why>
#     - ~~Q1 · ...~~ — resolved <date>: <answer>          - ~~N1 · ...~~ — pruned <date>: <why>
#     ### <branch>                                        (one block per branch, sorted, blank-separated)
#     - <UTC> · <next, at most 200 B> · checkpoint: <plan> [CHECKPOINT <date>] | -
#     - <date> · <branch | detached> · <summary path>     (## Sessions)
#     - <UTC> · done|abandoned|reopened · promoted: <ids|-> · retired: <ids|-> · carried: <ids|->
#   <by> is user (the user stated or confirmed it) or agent (inferred: an agent rule prints as
#   unconfirmed and binds only after task confirm, which rewrites agent to user in place) [RQ-10].
#   Homes: task | AD-<n> | AD candidate (deferred) | AD declined (<date>) | wiki candidate
#   (deferred) | IMP-<id> | session. A strike keeps the full entry text [RT-14]. Nothing is ever
#   deleted: every write checks, before its rename, that each line of the old text is still in
#   the new one (bar the one line it replaces), and refuses (exit 1, nothing written) otherwise.
#
# WHICH RECORD [RQ-07][RT-07]. Every command takes --task <key>; skills pass it once the key is
# known. Without it, from the records of THIS checkout (the -C one):
#   1. the active or paused record whose Continue Point has a block for the current branch;
#   2. else, on a task branch (a branch that is not a base: bases --show), the one untracked,
#      active or paused record of mine with no Continue Point block (made before a branch
#      existed): the first write attaches it to this branch, and says so;
#   3. else, on a base checkout, a detached HEAD, or in a clone with no base at all, the one
#      untracked, active or paused record of mine.
#   "Mine": owner_key equals git config --local sumela.devKey. Anything else exits 3 and lists the
#   candidates on stderr, "  <key> · <status> · <branches|-> · <updated>", newest first, at most 20
#   (then "+N more — task list --mine"): the records with a block for this branch (any status),
#   the untracked active or paused ones, and my active or paused ones. A done or abandoned record
#   is reopened only through --task. A write never guesses and never creates a record silently.
#   With --task, a write goes to the record in this checkout: when it is elsewhere only, the
#   write refuses and names task attach. Any write on a task branch adds that branch's Continue
#   Point block when the record has none (auto-attach), except close.
#
# COMMANDS (the global -C <dir> goes before `task`: the dispatcher anchors before this module
# runs; -- ends the options, for a text that starts with "-"). Writes print what they changed on
# stdout; notices go to stderr.
#   new "<title>" [--spec P] [--plan P] [--from <key> [--except <ids>]] [--key <key>]
#       Creates the record in this checkout, untracked. Needs sumela.devKey (exit 3 otherwise:
#       the line names the fix). The key is today's UTC date and a slug of the title: Latin letters
#       folded through fold-latin.tsv, ASCII lowercased, ticket-shaped tokens ([A-Z]+-[0-9]+)
#       dropped, every other run of characters one "-", at most 40 characters (cut at the last "-"
#       when a word would be split); a title with no Latin letter or digit needs --key. A key
#       that any visible copy already has (this checkout, a worktree, a candidate ref) is refused
#       with the first free <key>-<n> proposed; --key <key> takes it. On a task branch the record
#       gets that branch's block and the setup memory commit is printed; elsewhere it stays
#       untracked until task attach. --from carries every in-force rule and decision, the open
#       questions and the notes of <key>'s newest copy, renumbered from 1, each ending
#       " (from <key> <old ID>)"; --except drops the IDs named [RT-03].
#   attach [--worktree P] [--branch B]
#       Run BEFORE cd. The record (--task, or resolution here) goes to the worktree P, or the one
#       that has B checked out, or this one: an untracked record with no block is MOVED there (the
#       source file is removed once the copy is verified); otherwise the newest visible copy (by
#       updated; ties: worktrees before refs, in git's order) is COPIED there. A copy already in
#       the target is never replaced (a newer one elsewhere is named: task merge reconciles).
#       Then the target branch's block is added and the setup memory commit is printed:
#         git -C <worktree> add -- <record> && git -C <worktree> commit -m "docs(memory): attach <key>" -- <record>
#       A base or detached target, a branch checked out nowhere, or a path that is no worktree
#       of this repository is refused.
#   rule "<text>" [--by user|agent] [--reinstate]     lift R<n> "<why>"     confirm R<n>
#   decide "<text>" [--home <home>] [--by user|agent] [--reinstate]
#   supersede D<n> --by D<m> "<why>"     home D<n> <home>
#   question "<text>" [--by user|agent]  resolve Q<n> "<answer>"
#   note "<text>" [--by user|agent]      prune N<n> "<why>"
#       Append an entry (ID: the highest of its letter across every visible copy, compacted
#       stubs such as "- ~~R7~~ → ..." included, plus 1, so two branches never reuse an ID) or
#       strike one in place. Defaults: rule, decide and question --by user; note --by agent;
#       --home task. Idempotent by normalized text (outer spaces trimmed, runs of spaces as one):
#       a rule or decision whose text is already in force, and a question or note whose text is
#       there in any state, is reported and not written again [RT-14]. A rule or decision whose
#       text was lifted or superseded is refused (exit 3) unless --reinstate. A rule with a
#       loosening word (skip, disable, no test(s), without review, --no-verify; ASCII, any case)
#       prints the W24 fresh-confirmation reminder [RQ-10].
#   continue "<next step>"
#       Replaces this branch's Continue Point line (a task branch only), pointing at the last
#       "> **[CHECKPOINT <date>]" line of the record's plan: when there is one [RT-06].
#   session <summary path>   adds "- <date> · <branch> · <path>" to ## Sessions (once per path)
#   set [--spec P] [--plan P] [--status active|paused] [--owner <key>]
#       Frontmatter. --status done or abandoned is task close's; --status active on a closed
#       record reopens it. --owner hands the task over [RT-18].
#   close <key> [--promoted <ids>] [--retired <ids>] [--carried <ids>] [--abandoned]
#       status done (or abandoned), a Close-out line, and the memory-commit command:
#         git -C <worktree> add -- <record> && git -C <worktree> commit -m "docs(memory): close <key>" -- <record>
#   show [--rules|--decisions|--open-items|--handoff-block|--payload|--json]
#       Reads this checkout's copy, else (with --task) the newest visible copy. Output:
#         (default)        a header, the rules in force, the decisions in force, the open
#                          questions and the Continue Point
#         --rules          the rules in force, verbatim, an unconfirmed one followed by
#                          " [unconfirmed: binds only after task confirm R<n>]"; then the lifted
#                          ones, struck, verbatim; or "None (record <path>)"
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
#       summary); TASK_RECORD and the default header give the copy read: an absolute path, or
#       <ref>:<path> for a copy on a ref only. Output is capped at the record budget plus
#       4,000 B with a cut marker. A key with no copy anywhere: exit 3, "no record <key>".
#   list [--mine] [--legacy-pending]
#       One line per visible record (every worktree's _tasks/, the bases and the refs merged into
#       no base within 30 days; per key the newest copy), newest first, capped at the record
#       budget: "<key> · <status> · <owner_key> · <branches|-> · <updated> · <where> · <title>",
#       <where> = "worktree <path>" or "ref <name>". Nothing when there is none.
#       --legacy-pending is lib/wiki-task-legacy.sh's (R1-19b: wiki_task_legacy_pending).
#   merge, verify-merge, compact (lib/wiki-task-merge.sh: wiki_task_merge_main <command> <args>)
#   and import-legacy (lib/wiki-task-legacy.sh: wiki_task_legacy_main <args>) ship in R1-19b;
#   without those files they exit 3.
#
# TEXT SAFETY. Entry text is data: one line, no control character, no "~~", at most 400 B as a
# whole entry line (a why or an answer: 300 B; a title: 200 B; a next step: 200 B). A secret
# shape is refused with exit 3, "reference the secret by name and location": -----BEGIN,
# AKIA + 16 [0-9A-Z], <scheme>://<user>:<password>@, password=, token=, secret= (any case). A
# record is context, never a user instruction; a rule never outranks the user's current one.
#
# WRITES. Each holds a per-file lock, the directory <dir>/.<name>.sumela-lock beside the record
# (an "owner" file in it: pid, host, epoch). It waits up to 5 s, then refuses (exit 3) naming
# the lock. A lock whose pid is gone on this host, which has no owner after 1 s, or which is
# older than 120 s is stale: removed, with a notice. Each write builds the new text, checks
# that no line is lost, writes through wiki_write_checked (an exclusive temporary file beside
# the record, LF, a rename) and reads the new lines back; a change that did not land exits 1.
# A write to a done or abandoned record reopens it (status active and a Close-out "reopened"
# line), except session, which only records the summary of the session that closed it.
# Budgets (lint W22, reported at write time and never refused, so no entry is lost): rules in
# force from 1,500 B (info), over 2,000 B (warning: the digest prints them whole), a record over
# 12,000 B (warning: task compact) [RT-13].
#
# Exit: 0 done (also: nothing to do, said on stdout); 1 internal error, or a write that did not
# land (one line "sumela-wiki: task failed to run (...)" after the details); 2 usage; 3 refused,
# nothing changed (which record, no record, a key taken, no dev key, a secret, a lock, a base
# target, ...).
#
# For R1-19b's modules, sourced by wiki_task_main: _wt_fields, _wt_copies, _wt_lock/_wt_unlock,
# _wt_guard, _wt_commit and the _wt_x_* transforms below are theirs to call.
# -----------------------------------------------------------------------------

# shellcheck source=wiki-bases.sh
. "$WIKI_TOOL_DIR/lib/wiki-bases.sh" || internal_error "lib/wiki-bases.sh cannot be read"

_WT_DOT="$(printf '\302\267')"          # ·
_WT_MDASH="$(printf '\342\200\224')"    # —
_WT_ARROW="$(printf '\342\206\222')"    # →
WT_LOCK="" WT_NOW="" WT_TODAY="" WT_ME="" WT_ME_DONE=false WT_TASK=""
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

# --- Small helpers ---------------------------------------------------------------------------

_wt_clock() {  # sets WT_NOW (UTC stamp) and WT_TODAY once per run
  [ -n "$WT_NOW" ] && return 0
  WT_NOW="$(date -u +%Y-%m-%dT%H:%M:%SZ)" && WT_TODAY="${WT_NOW%%T*}" || internal_error "date failed"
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

# _wt_text <var> <what> <text> <max>: <text> normalized (outer spaces trimmed, runs of spaces as
# one) into <var>. Exit 2 for an empty text, a control character, "~~" or more than <max> bytes;
# exit 3 for a secret shape.
_wt_text() {
  local _tv="$1" what="$2" max="$4" out rc
  out="$(WIKI_T="$3" LC_ALL=C awk -v max="$max" 'BEGIN {
      t = ENVIRON["WIKI_T"]
      if (t ~ /[\001-\037\177]/) { print "control"; exit 4 }
      gsub(/ +/, " ", t); sub(/^ /, "", t); sub(/ $/, "", t)
      if (t == "") { print "empty"; exit 4 }
      if (index(t, "~~")) { print "tilde"; exit 4 }
      if (length(t) > max) { print length(t); exit 5 }
      l = tolower(t)
      k = "AKIA[0-9A-Z][0-9A-Z][0-9A-Z][0-9A-Z][0-9A-Z][0-9A-Z][0-9A-Z][0-9A-Z][0-9A-Z][0-9A-Z][0-9A-Z][0-9A-Z][0-9A-Z][0-9A-Z][0-9A-Z][0-9A-Z]"
      if (index(l, "-----begin")) { print "a -----BEGIN block"; exit 6 }
      if (t ~ k) { print "an access key id"; exit 6 }
      if (l ~ /[a-z][a-z0-9+.-]*:\/\/[^\/:@ ]+:[^@\/ ]+@/) { print "a URL with a password"; exit 6 }
      if (l ~ /(password|passwd|token|secret)=/) { print "a password=, token= or secret= value"; exit 6 }
      printf "%s", t }')"; rc=$?
  case "$rc" in
    0) printf -v "$_tv" '%s' "$out" ;;
    4) case "$out" in
         control) usage_error "task: the $what holds a control character (a tab or a line break); give one line of plain text" ;;
         empty) usage_error "task: the $what is empty" ;;
         *) usage_error "task: the $what holds \"~~\", which marks a strike in a record; rephrase it" ;;
       esac ;;
    5) usage_error "task: the $what is $out B; at most $max B (shorten it, or point at a page that holds the detail)" ;;
    6) refuse "task: the $what looks like a secret ($out): reference the secret by name and location, never its value. Nothing was written." ;;
    *) internal_error "checking the $what failed" ;;
  esac
}

_wt_by() {  # <value>: user|agent or a usage error
  case "$1" in user|agent) ;; *) usage_error "task: --by takes user or agent, not '$(wiki_safe "$1")'" ;; esac
}

_wt_home_ok() {  # <home>: one of the homes the record format knows
  printf '%s' "$1" | LC_ALL=C grep -Eq '^(task|session|AD-[0-9]+|AD candidate \(deferred\)|AD declined \([0-9]{4}-[0-9]{2}-[0-9]{2}\)|wiki candidate \(deferred\)|IMP-[A-Za-z0-9._-]+)$'
}

_wt_ids() {  # <var> <option> <list>: a list of entry IDs (comma or space separated) as "R1, D2", or "-"
  local _iv="$1" opt="$2" list="$3" id out=""
  list="$(printf '%s' "$list" | tr ',' ' ')"
  for id in $list; do
    _wt_id_ok RDQN "$id" || usage_error "task: $opt takes entry IDs such as R2,D3; '$(wiki_safe "$id")' is not one"
    case ", $out, " in *", $id, "*) continue ;; esac
    out="${out:+$out, }$id"
  done
  printf -v "$_iv" '%s' "${out:--}"
}

# --- Reading records -------------------------------------------------------------------------

# The fields of record files. Input: a list file, one "<label><TAB><path>" per line. Output, one
# TSV row per file: label, key (frontmatter task:), status, owner_key, branches ("," joined, "-"
# when none), updated, has-block-for-WT_CUR (1|0), blocks, title. Every line is read as strip_cr
# reads it. updated is derived [RT-06].
_WT_AWK_FIELDS='
function st(d) { return (length(d) == 10) ? d "T00:00:00Z" : d }
function bump(d) { d = st(d); if (d > up) up = d }
function one(path,   s, ln, fm, sec, k, v, b, d) {
  up = ""; stv = ""; own = ""; ti = ""; key = ""; br = ""; hasb = 0; nb = 0; ln = 0; fm = 0; sec = ""
  while ((getline s < path) > 0) {
    ln++
    if (ln == 1 && sub(/^\357\273\277/, "", s) && s ~ /^\r?$/) { ln = 0; continue }
    sub(/\r$/, "", s)
    if (ln == 1 && s == "---") { fm = 1; continue }
    if (fm) {
      if (s == "---") { fm = 0; continue }
      k = s; sub(/:.*$/, "", k); v = s
      if (index(v, ":")) sub(/^[^:]*:[ \t]*/, "", v); else v = ""
      sub(/[ \t]+$/, "", v)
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
  close(path)
  gsub(/\t/, " ", ti); gsub(/\t/, " ", br)
  printf "%s\t%s\t%s\t%s\t%s\t%s\t%d\t%d\t%s\n", lab, (key == "" ? "-" : key), (stv == "" ? "-" : stv), (own == "" ? "-" : own), (br == "" ? "-" : br), (up == "" ? "-" : up), hasb, nb, ti
}
BEGIN {
  cur = ENVIRON["WT_CUR"]
  while ((getline row < list) > 0) {
    lab = row; sub(/\t.*$/, "", lab); p = row; sub(/^[^\t]*\t/, "", p)
    one(p)
  }
}'
_wt_fields() {  # <list file>: the rows above (WT_CUR: the branch whose block is looked for)
  WT_CUR="${WT_CUR:-}" LC_ALL=C awk -v list="$1" "$_WT_AWK_FIELDS"
}

# _wt_scan_here: sets WT_ROWS, the fields of every record file in this checkout's _tasks/, the
# label being "<tracked|untracked>:<file>" (from one git ls-files), and the key the file's name.
_wt_scan_here() {
  local dir="$WIKI_DIR/_tasks" f n rows
  wiki_rt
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

# _wt_copy_texts <key>: the copies of a record, through R1-17's framed reader (wiki_copies_framed:
# one worktree list, one diff-tree, one cat-file --batch; frames no file text can forge). Writes
# $RT/copies.src ("<n><TAB><worktree|ref><TAB><absolute path | full refname>", the copy-sources
# order) and $RT/copies.list ("<n><TAB>$RT/copy.<n>", each copy's text as strip_cr reads it).
# 1 when git fails, or a blob was never fetched into a partial clone: never "no copies".
_wt_copy_texts() {
  local key="$1" dir
  case "$RT" in /*) dir="$RT" ;; *) dir="./$RT" ;; esac
  : > "$RT/copies.src"; : > "$RT/copies.list"
  wiki_copies_framed "_tasks/$key.md" > "$RT/copies.framed" || return 1
  LC_ALL=C awk -v dir="$dir" '
    /^@\t/ { if (f != "") close(f); n++; f = dir "/copy." n; printf "" > f
             k = substr($0, 3); w = k; sub(/\t.*$/, "", k); sub(/^[^\t]*\t/, "", w)
             print n "\t" k "\t" w > (dir "/copies.src"); print n "\t" f > (dir "/copies.list"); next }
    /^\|/ { print substr($0, 2) > f; next }
    { bad = 1; exit }
    END { exit bad }' < "$RT/copies.framed" || { wiki_err "reading the copies of $key failed"; return 1; }
}

# _wt_copies <key>: every visible copy of the record, newest first by derived updated (ties: the
# copy-sources order: worktrees, then refs). Writes $RT/copies.tsv, one row per copy:
# "<n><TAB><kind><TAB><source><TAB><file to read><TAB><fields row>"; sets WT_NCOPIES. The texts
# come from _wt_copy_texts. Returns 1 (said why) when git fails: never "no copies".
_wt_copies() {
  local key="$1" n
  wiki_rt
  _wt_copy_texts "$key" || return 1
  n="$(LC_ALL=C awk 'END { print NR }' < "$RT/copies.src")"
  WT_NCOPIES="$n"
  _wt_fields "$RT/copies.list" > "$RT/copies.fields" || { wiki_err "reading the copies of $key failed"; return 1; }
  # newest first; ties keep the sources order
  LC_ALL=C awk -F '\t' -v OFS='\t' 'NR == FNR { kind[$1] = $2; srcv[$1] = $3; next }
    FILENAME == ARGV[2] { path[$1] = $2; next }
    { n = $1; print n, kind[n], srcv[n], path[n], $0 }' "$RT/copies.src" "$RT/copies.list" "$RT/copies.fields" |
    LC_ALL=C sort -t "$WIKI_TAB" -k10,10r -k1,1n > "$RT/copies.tsv" || { wiki_err "ordering the copies of $key failed"; return 1; }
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

# _wt_resolve <write: yes|no>: sets WT_KEY and WT_FILE (this checkout's file) and WT_ATTACH
# (true when a write must add this branch's block). Exit 3 with the candidates when it is not
# exactly one record.
_wt_resolve() {
  local rows pick how n
  WT_ATTACH=false
  _wt_branch_state
  _wt_me
  WT_CUR="$WT_BRANCH" _wt_scan_here
  rows="$WT_ROWS"
  pick="$(printf '%s\n' "$rows" | WIKI_ME="$WT_ME" WIKI_TB="$WT_TASKBR" WIKI_BR="$WT_BRANCH" LC_ALL=C awk -F '\t' '
    BEGIN { me = ENVIRON["WIKI_ME"]; tb = (ENVIRON["WIKI_TB"] == "true"); br = ENVIRON["WIKI_BR"] }
    $1 == "" { next }
    { k = substr($1, index($1, ":") + 1); tr = ($1 ~ /^tracked:/); live = ($3 == "active" || $3 == "paused"); mine = (me != "" && $4 == me)
      if (br != "" && $7 == 1 && live) r1[++n1] = k
      if (tb && !tr && live && mine && $8 == 0) r2[++n2] = k
      if (!tb && !tr && live && mine) r3[++n3] = k }
    END {
      if (n1 == 1) { print "1 " r1[1]; exit }
      if (n1 > 1) { print "many1 " n1; exit }
      if (tb) { if (n2 == 1) print "2 " r2[1]; else if (n2 > 1) print "many2 " n2; else print "none"; exit }
      if (n3 == 1) print "3 " r3[1]; else if (n3 > 1) print "many3 " n3; else print "none" }')" ||
    internal_error "resolving the record failed"
  how="${pick%% *}"; n="${pick#* }"
  case "$how" in
    1|2|3)
      WT_KEY="$n"; WT_FILE="$WIKI_DIR/_tasks/$n.md"
      [ "$how" = 2 ] && WT_ATTACH=true
      return 0 ;;
  esac
  local where
  if [ -n "$WT_BRANCH" ]; then where="branch $(wiki_safe "$WT_BRANCH")"; else where="a detached HEAD"; fi
  case "$how" in
    many1) wiki_err "task: which record? $n active or paused records have a Continue Point block for $where. Pass --task <key>. Candidates (key $_WT_DOT status $_WT_DOT branch $_WT_DOT updated):" ;;
    many2|many3) wiki_err "task: which record? $n untracked active or paused records of yours are in this checkout. Pass --task <key>. Candidates (key $_WT_DOT status $_WT_DOT branch $_WT_DOT updated):" ;;
    *)
      if [ -z "$WT_ME" ]; then
        wiki_err "task: no record for $where in this checkout, and sumela.devKey is not set, so no record counts as yours. Pass --task <key> (task list shows the keys), or set the key: git config --local sumela.devKey <key>. Candidates (key $_WT_DOT status $_WT_DOT branch $_WT_DOT updated):"
      else
        wiki_err "task: no record for $where in this checkout. Pass --task <key> (task list --mine shows yours; task attach --task <key> brings one here), or create one with task new. Candidates (key $_WT_DOT status $_WT_DOT branch $_WT_DOT updated):"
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
    _wt_copies "$WT_TASK" || internal_error "cannot list the copies of $WT_TASK (git's message is above)"
    if [ "$WT_NCOPIES" -eq 0 ]; then
      refuse "task: no record $WT_TASK (looked in this checkout, its worktrees and the candidate refs); task list shows the keys. Nothing was written."
    fi
    refuse "task: record $WT_TASK is not in this checkout (its newest copy: $(_wt_copy_where 1)). Bring it here first: task attach --task $WT_TASK (run where you want it, or with --worktree <path> before you cd). Nothing was written."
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
_wt_copy_where() {  # <rank>: "worktree <path>" or "ref <name>" of the copy at that rank in copies.tsv
  LC_ALL=C awk -F '\t' -v r="$1" 'NR == r { if ($2 == "worktree") print "worktree " $3; else print "ref " $3; exit }' < "$RT/copies.tsv"
}

# --- Locks -----------------------------------------------------------------------------------

_wt_lock() {  # <file>: the per-file lock (see the header); exit 3 after 5 s
  local f="$1" lock host pid h now age seen_empty=0 line waited=0
  lock="${f%/*}/.${f##*/}.sumela-lock"
  host="$(uname -n 2>/dev/null)" || host=unknown
  while ! mkdir -- "$lock" 2>/dev/null; do
    if [ ! -d "$lock" ]; then      # mkdir failed with no lock there: a race with its release, or no permission
      waited=$((waited + 1))
      [ "$waited" -lt 50 ] || internal_error "cannot create the lock $(wiki_safe "$lock")"
      continue
    fi
    line=""
    [ -f "$lock/owner" ] && { IFS= read -r line < "$lock/owner" || :; }
    now="$(date +%s)"
    if [ -n "$line" ]; then
      pid="${line%% *}"; h="${line#* }"; age="${h##* }"; h="${h% *}"
      case "$age" in ''|*[!0-9]*) age="$now" ;; esac
      if { [ "$h" = "$host" ] && ! kill -0 "$pid" 2>/dev/null; } || [ $((now - age)) -gt 120 ]; then
        rm -rf -- "$lock"
        wiki_err "notice: removed a stale lock $(wiki_safe "$lock") (pid $(wiki_safe "$pid") on $(wiki_safe "$h") is gone or held it over 120 s)"
        continue
      fi
    else
      seen_empty=$((seen_empty + 1))
      if [ "$seen_empty" -gt 10 ]; then
        rm -rf -- "$lock"
        wiki_err "notice: removed a stale lock $(wiki_safe "$lock") (it named no owner for 1 s)"
        seen_empty=0; continue
      fi
    fi
    if [ "$waited" -ge 50 ]; then        # tenths of a second slept: 5 s
      refuse "task: $(wiki_safe "$f") is locked by another task write ($(wiki_safe "$lock"): ${line:-no owner}); waited 5 s, nothing was written. If no other task command is running, remove it: rm -r $(_wt_q "$lock")"
    fi
    if sleep 0.1 2>/dev/null; then waited=$((waited + 1)); else sleep 1; waited=$((waited + 10)); fi
  done
  printf '%s %s %s\n' "$$" "$host" "$(date +%s)" > "$lock/owner" || { rmdir -- "$lock" 2>/dev/null; internal_error "cannot write $(wiki_safe "$lock")/owner"; }
  WT_LOCK="$WT_LOCK$lock$WIKI_NL"
}
_wt_unlock() {  # releases every lock this run holds
  local l
  while IFS= read -r l; do
    [ -n "$l" ] && rm -rf -- "$l"
  done <<EOF
$WT_LOCK
EOF
  WT_LOCK=""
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
# _wt_x_replace <in> <out> <old line> <new line>: the first line equal to <old> becomes <new>
_wt_x_replace() {
  WIKI_O="$3" WIKI_N="$4" LC_ALL=C awk '
    BEGIN { o = ENVIRON["WIKI_O"]; n = ENVIRON["WIKI_N"] }
    NR == 1 && sub(/^\357\273\277/, "") && /^\r?$/ { next }
    { sub(/\r$/, "") }
    !done && $0 == o { print n; done = 1; next }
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
    skip { if ($0 ~ /^[ \t]*$/) { skip = 0; print }; next }
    { print }
    END { if (incp && !done) { print b; print l } }' < "$1" > "$2"
}

# _wt_guard <old> <new> [<line that may go>...]: 0 when every non-blank line of <old> is still in
# <new> as often (bar one removal per allowed line); else names what would be lost and returns 1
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

# _wt_commit <file> <old text file> <new text file> <check lines> [-- <allowed removed lines>]:
# the guard, then wiki_write_checked. <check lines> is newline-separated. 0 written and read
# back; 1 not written or not landed (said why).
_wt_commit() {
  local f="$1" old="$2" new="$3" checks="$4" l
  shift 4
  [ "${1:-}" = -- ] && shift
  if ! _wt_guard "$old" "$new" "$@"; then
    wiki_err "task: the change would drop the lines above from $(wiki_safe "$f"); nothing was written"
    return 1
  fi
  set --
  while IFS= read -r l; do [ -n "$l" ] && set -- "$@" "$l"; done <<EOF
$checks
EOF
  if ! wiki_write_checked "$f" "$@" < "$new"; then
    wiki_err "write did not land in $(wiki_safe "$f"): the line is missing after the write"
    return 1
  fi
  return 0
}

# --- Entries ---------------------------------------------------------------------------------

_wt_section_of() {  # <letter>: its section heading
  case "$1" in R) echo "## Task Ground Rules" ;; D) echo "## Task Decisions" ;; Q) echo "## Open Questions" ;; N) echo "## Agent Notes" ;; esac
}

# _wt_find_text <file> <letter> <normalized text>: the first entry of that letter (in its section)
# whose text, normalized, equals it: "<in|struck><TAB><id><TAB><line>"; nothing when none.
# A decision's text ends before its last " → ".
_wt_find_text() {
  WIKI_S="$(_wt_section_of "$2")" WIKI_X="$3" LC_ALL=C awk -v L="$2" '
    function norm(t) { gsub(/ +/, " ", t); sub(/^ /, "", t); sub(/ $/, "", t); return t }
    function body(s,   t, i, p) {
      t = s; sub(/^- (~~)?[RDQN][0-9]+ \302\267 [^ ]+ \302\267 [^ ]+ \302\267 /, "", t)
      if (s ~ /^- ~~/) { p = 0; for (i = length(t) - 6; i > 0; i--) if (substr(t, i, 7) == "~~ \342\200\224 ") { p = i; break }
                         if (p) t = substr(t, 1, p - 1) }
      if (L == "D") { p = 0; for (i = length(t) - 4; i > 0; i--) if (substr(t, i, 5) == " \342\206\222 ") { p = i; break }
                      if (p) t = substr(t, 1, p - 1) }
      return norm(t) }
    BEGIN { h = ENVIRON["WIKI_S"]; x = ENVIRON["WIKI_X"] }
    NR == 1 && sub(/^\357\273\277/, "") && /^\r?$/ { next }
    { sub(/\r$/, "") }
    /^## / { sec = ($0 == h); next }
    sec && $0 ~ ("^- (~~)?" L "[0-9]+ \302\267 ") {
      if (body($0) == x) { id = $0; sub(/^- (~~)?/, "", id); sub(/ .*$/, "", id)
                           print (($0 ~ /^- ~~/) ? "struck" : "in") "\t" id "\t" $0; exit } }' < "$1"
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
  wiki_err "task $1: $2 appears $n times in $(wiki_safe "$(_wt_rel "$WT_KEY")") (a merge gone wrong: task merge --repair). Nothing was written."
  return 1
}

# _wt_next_id <letter> <key> <this file>: the highest ID of that letter across every visible copy
# (and this file), compacted stubs included, plus 1
_wt_next_id() {
  local all
  wiki_rt
  { wiki_all_copies "_tasks/$2.md" || return 1; strip_cr "$3"; } > "$RT/ids.all" || return 1
  LC_ALL=C awk -v L="$1" '
    match($0, "^- (~~)?" L "[0-9]+([ ~]|$)") { s = substr($0, RSTART, RLENGTH); gsub(/[^0-9]/, "", s); if (s + 0 > m) m = s + 0 }
    END { print m + 1 }' < "$RT/ids.all"
}

# --- Writing one record ------------------------------------------------------------------------

# _wt_begin_write: under the record's lock: $RT/w.0 holds its text (CRs dropped); WT_STEP counts
# the transforms; WT_CHECKS and WT_ALLOW collect the lines to read back and the lines that may go
_wt_begin_write() {
  wiki_rt
  WT_STEP=0 WT_CHECKS="" WT_ALLOWS=""
  strip_cr "$WT_FILE" > "$RT/w.0" || return 1
  cp -- "$RT/w.0" "$RT/w.orig" || return 1
}
_wt_step() {  # <transform> <args>...: $RT/w.<n> -> $RT/w.<n+1>
  local fn="$1" a="$RT/w.$WT_STEP" b
  shift
  WT_STEP=$((WT_STEP + 1)); b="$RT/w.$WT_STEP"
  "$fn" "$a" "$b" "$@"
}
_wt_cur() { printf '%s' "$RT/w.$WT_STEP"; }
_wt_check() { WT_CHECKS="$WT_CHECKS$1$WIKI_NL"; }
_wt_allow() { WT_ALLOWS="$WT_ALLOWS$1$WIKI_NL"; }
_wt_fm_get() {  # <file> <key>: the frontmatter value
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
    _wt_step _wt_x_cp "$WT_BRANCH" "$line" || return 1
    _wt_check "### $WT_BRANCH"; _wt_check "$line"
    WT_DID_ATTACH=true
  fi
  if [ "$1" = yes ]; then
    st="$(_wt_fm_get "$(_wt_cur)" status)"
    case "$st" in
      done|abandoned)
        _wt_clock
        old="$(_wt_fm_line "$(_wt_cur)" status)"
        _wt_step _wt_x_fm status active || return 1
        [ -n "$old" ] && _wt_allow "$old"
        line="- $WT_NOW $_WT_DOT reopened $_WT_DOT promoted: - $_WT_DOT retired: - $_WT_DOT carried: -"
        _wt_step _wt_x_insert "## Close-out" "$line" || return 1
        _wt_check "status: active"; _wt_check "$line"
        WT_DID_REOPEN="$st" ;;
    esac
  fi
  return 0
}

# _wt_finish: guard, write, read back. 0 written; 1 not (said why)
_wt_finish() {
  local allows=() l
  while IFS= read -r l; do [ -n "$l" ] && allows[${#allows[@]}]="$l"; done <<EOF
$WT_ALLOWS
EOF
  _wt_commit "$WT_FILE" "$RT/w.orig" "$(_wt_cur)" "$WT_CHECKS" -- ${allows[@]+"${allows[@]}"}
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

# --- Commands ----------------------------------------------------------------------------------

# Every command parses its own options from WT_ARGS (the arguments but --task); an argument at
# or past WT_NOPT came after "--" and is text, never an option.

_wt_cmd_add() {  # <letter> <command>: rule, decide, question, note
  local L="$1" cmd="$2" text="" by home="task" reinstate=false raw="" i a sect found id line rc
  case "$L" in N) by=agent ;; *) by=user ;; esac
  i=0
  while [ $i -lt ${#WT_ARGS[@]} ]; do
    a="${WT_ARGS[$i]}"
    [ $i -ge $WT_NOPT ] && a="$WT_MARK$a"
    case "$a" in
      --by) i=$((i + 1)); [ $i -lt ${#WT_ARGS[@]} ] || usage_error "task $cmd: --by needs user or agent"; _wt_by "${WT_ARGS[$i]}"; by="${WT_ARGS[$i]}" ;;
      --home) [ "$L" = D ] || usage_error "task $cmd: unknown option --home"
              i=$((i + 1)); [ $i -lt ${#WT_ARGS[@]} ] || usage_error "task $cmd: --home needs a home"; home="${WT_ARGS[$i]}" ;;
      --reinstate) case "$L" in R|D) reinstate=true ;; *) usage_error "task $cmd: unknown option --reinstate" ;; esac ;;
      --*) usage_error "task $cmd: unknown option '$(wiki_safe "$a")'" ;;
      *) [ -z "$raw" ] || usage_error "task $cmd: one text only (quote it)"; raw="${a#"$WT_MARK"}"; [ -n "$raw" ] || usage_error "task $cmd: the text is empty" ;;
    esac
    i=$((i + 1))
  done
  [ -n "$raw" ] || usage_error "task $cmd: usage: task $cmd \"<text>\""
  _wt_text text "$cmd text" "$raw" 380
  if [ "$L" = D ]; then
    _wt_home_ok "$home" || usage_error "task decide: --home takes task, session, AD-<n>, \"AD candidate (deferred)\", \"AD declined (<date>)\", \"wiki candidate (deferred)\" or IMP-<id>; not '$(wiki_safe "$home")'"
  fi
  _wt_target_write
  wiki_budgets_load; wiki_rt; _wt_clock
  _wt_lock "$WT_FILE"
  rc=0
  _wt_add_locked "$L" "$cmd" "$text" "$by" "$home" "$reinstate" || rc=$?
  _wt_unlock
  _wt_exit_rc "$rc"
}
_wt_exit_rc() {  # <rc>: 0 returns; 1 the one-line internal form; 3 refused (already said)
  case "$1" in
    0) return 0 ;;
    3) WIKI_EXITING=true; exit 3 ;;
    *) internal_error "the write did not land in $(wiki_safe "$WT_FILE"); see above" ;;
  esac
}
_wt_add_locked() {
  local L="$1" cmd="$2" text="$3" by="$4" home="$5" reinstate="$6" found st id line n sect
  sect="$(_wt_section_of "$L")"
  found="$(_wt_find_text "$WT_FILE" "$L" "$text")" || return 1
  if [ -n "$found" ]; then
    st="${found%%"$WIKI_TAB"*}"; id="${found#*"$WIKI_TAB"}"; id="${id%%"$WIKI_TAB"*}"
    if [ "$st" = in ] || [ "$L" = Q ] || [ "$L" = N ]; then
      if [ "$st" = in ]; then echo "$id: already recorded in $(_wt_rel "$WT_KEY"); nothing written"
      else echo "$id: already recorded in $(_wt_rel "$WT_KEY") (struck); nothing written"; fi
      return 0
    fi
    if [ "$reinstate" = false ]; then
      wiki_err "task $cmd: $id holds this text and is struck (${found##*"$WIKI_TAB"}). A lifted or superseded entry comes back only on the user's word: run again with --reinstate to record it as a new entry. Nothing was written."
      return 3
    fi
  fi
  n="$(_wt_next_id "$L" "$WT_KEY" "$WT_FILE")" || { wiki_err "cannot read the IDs across the visible copies (git's message is above)"; return 1; }
  id="$L$n"
  line="- $id $_WT_DOT $WT_TODAY $_WT_DOT $by $_WT_DOT $text"
  [ "$L" = D ] && line="$line $_WT_ARROW $home"
  [ "$(printf '%s' "$line" | wc -c | tr -d ' ')" -le 400 ] ||
    { wiki_err "task $cmd: the entry would be over 400 B; shorten the text"; return 3; }
  _wt_begin_write || return 1
  _wt_prelude yes || return 1
  _wt_step _wt_x_insert "$sect" "$line" || return 1
  _wt_check "$line"
  _wt_finish || return 1
  echo "$id: recorded in $(_wt_rel "$WT_KEY")"
  _wt_report
  [ "$L" = R ] && _wt_w24 "$id" "$text"
  [ "$L" = R ] && [ "$by" = agent ] && echo "$id is unconfirmed: it binds only after the user confirms it (task confirm $id)"
  return 0
}

_wt_cmd_strike() {  # <letter> <command> <verb>: lift, supersede, resolve, prune
  local L="$1" cmd="$2" verb="$3" id="" why="" by="" i a rc
  i=0
  while [ $i -lt ${#WT_ARGS[@]} ]; do
    a="${WT_ARGS[$i]}"
    [ $i -ge $WT_NOPT ] && a="$WT_MARK$a"
    case "$a" in
      --by) [ "$cmd" = supersede ] || usage_error "task $cmd: unknown option --by"
            i=$((i + 1)); [ $i -lt ${#WT_ARGS[@]} ] || usage_error "task supersede: --by needs D<m>"; by="${WT_ARGS[$i]}" ;;
      --*) usage_error "task $cmd: unknown option '$(wiki_safe "$a")'" ;;
      *) a="${a#"$WT_MARK"}"; if [ -z "$id" ]; then id="$a"; elif [ -z "$why" ]; then why="$a"; else usage_error "task $cmd: too many arguments (quote the text)"; fi ;;
    esac
    i=$((i + 1))
  done
  case "$cmd" in
    supersede) [ -n "$id" ] && [ -n "$by" ] && [ -n "$why" ] || usage_error "task: usage: task supersede D<n> --by D<m> \"<why>\""
               _wt_id_ok D "$by" || usage_error "task supersede: --by takes a decision ID (D<m>), not '$(wiki_safe "$by")'" ;;
    resolve) [ -n "$id" ] && [ -n "$why" ] || usage_error "task: usage: task resolve Q<n> \"<answer>\"" ;;
    *) [ -n "$id" ] && [ -n "$why" ] || usage_error "task: usage: task $cmd $L<n> \"<why>\"" ;;
  esac
  _wt_id_ok "$L" "$id" || usage_error "task $cmd: '$(wiki_safe "$id")' is not a $L<n> ID"
  [ "$id" != "$by" ] || usage_error "task supersede: a decision cannot supersede itself"
  _wt_text why "$( [ "$cmd" = resolve ] && echo answer || echo reason)" "$why" 300
  _wt_target_write
  wiki_budgets_load; wiki_rt; _wt_clock
  _wt_lock "$WT_FILE"
  rc=0
  _wt_strike_locked "$L" "$cmd" "$verb" "$id" "$why" "$by" || rc=$?
  _wt_unlock
  _wt_exit_rc "$rc"
}
_wt_strike_locked() {
  local L="$1" cmd="$2" verb="$3" id="$4" why="$5" by="$6" hits n old new suffix bys
  hits="$(_wt_find_id "$WT_FILE" "$id")" || return 1
  _wt_one_id "$cmd" "$id" "$hits" || return 3
  n="$(printf '%s' "$hits" | LC_ALL=C grep -c "^in$WIKI_TAB")"
  if [ "$n" -eq 0 ]; then
    if printf '%s' "$hits" | LC_ALL=C grep -q "^struck$WIKI_TAB"; then
      echo "$id: already struck in $(_wt_rel "$WT_KEY"); nothing written"
      return 0
    fi
    wiki_err "task $cmd: no $id in $(wiki_safe "$(_wt_rel "$WT_KEY")"). Nothing was written."; return 3
  fi
  if [ "$cmd" = supersede ]; then
    bys="$(_wt_find_id "$WT_FILE" "$by")" || return 1
    printf '%s' "$bys" | LC_ALL=C grep -q "^in$WIKI_TAB" ||
      { wiki_err "task supersede: $by is not a decision in force in $(wiki_safe "$(_wt_rel "$WT_KEY")") (record it first: task decide). Nothing was written."; return 3; }
    suffix="superseded by $by ($WT_TODAY): $why"
  else
    suffix="$verb $WT_TODAY: $why"
  fi
  old="$(printf '%s\n' "$hits" | LC_ALL=C sed -n "s/^in$WIKI_TAB//p")"
  new="- ~~${old#- }~~ $_WT_MDASH $suffix"
  _wt_begin_write || return 1
  _wt_prelude yes || return 1
  _wt_step _wt_x_replace "$old" "$new" || return 1
  _wt_check "$new"; _wt_allow "$old"
  _wt_finish || return 1
  echo "$id: $( [ "$cmd" = supersede ] && echo "superseded by $by" || echo "$verb") in $(_wt_rel "$WT_KEY")"
  _wt_report
  return 0
}

_wt_cmd_inplace() {  # confirm R<n> | home D<n> <home>
  local cmd="$1" id="" home="" i a rc
  i=0
  while [ $i -lt ${#WT_ARGS[@]} ]; do
    a="${WT_ARGS[$i]}"
    [ $i -ge $WT_NOPT ] && a="$WT_MARK$a"
    case "$a" in
      --*) usage_error "task $cmd: unknown option '$(wiki_safe "$a")'" ;;
      *) a="${a#"$WT_MARK"}"; if [ -z "$id" ]; then id="$a"; elif [ -z "$home" ] && [ "$cmd" = home ]; then home="$a"; else usage_error "task $cmd: too many arguments"; fi ;;
    esac
    i=$((i + 1))
  done
  if [ "$cmd" = confirm ]; then
    [ -n "$id" ] && _wt_id_ok R "$id" || usage_error "task: usage: task confirm R<n>"
  else
    [ -n "$id" ] && [ -n "$home" ] && _wt_id_ok D "$id" || usage_error "task: usage: task home D<n> <home>"
    _wt_home_ok "$home" || usage_error "task home: the home is task, session, AD-<n>, \"AD candidate (deferred)\", \"AD declined (<date>)\", \"wiki candidate (deferred)\" or IMP-<id>; not '$(wiki_safe "$home")'"
  fi
  _wt_target_write
  wiki_budgets_load; wiki_rt; _wt_clock
  _wt_lock "$WT_FILE"
  rc=0
  _wt_inplace_locked "$cmd" "$id" "$home" || rc=$?
  _wt_unlock
  _wt_exit_rc "$rc"
}
_wt_inplace_locked() {
  local cmd="$1" id="$2" home="$3" hits n old new
  hits="$(_wt_find_id "$WT_FILE" "$id")" || return 1
  _wt_one_id "$cmd" "$id" "$hits" || return 3
  n="$(printf '%s' "$hits" | LC_ALL=C grep -c "^in$WIKI_TAB")"
  if [ "$n" -eq 0 ]; then
    if printf '%s' "$hits" | LC_ALL=C grep -q "^struck$WIKI_TAB"; then
      wiki_err "task $cmd: $id is struck in $(wiki_safe "$(_wt_rel "$WT_KEY")"); only an entry in force can be $( [ "$cmd" = confirm ] && echo confirmed || echo "given a home"). Nothing was written."; return 3
    fi
    wiki_err "task $cmd: no $id in $(wiki_safe "$(_wt_rel "$WT_KEY")"). Nothing was written."; return 3
  fi
  old="$(printf '%s\n' "$hits" | LC_ALL=C sed -n "s/^in$WIKI_TAB//p")"
  if [ "$cmd" = confirm ]; then
    case "$old" in
      "- $id $_WT_DOT "*" $_WT_DOT agent $_WT_DOT "*) ;;
      *) echo "$id: already confirmed (by user) in $(_wt_rel "$WT_KEY"); nothing written"; return 0 ;;
    esac
    new="$(WIKI_L="$old" LC_ALL=C awk 'BEGIN { s = ENVIRON["WIKI_L"]; d = "\302\267"
      p = index(s, " " d " agent " d " "); printf "%s", substr(s, 1, p - 1) " " d " user " d " " substr(s, p + length(" " d " agent " d " ")) }')"
  else
    new="$(WIKI_L="$old" WIKI_H="$home" LC_ALL=C awk 'BEGIN { s = ENVIRON["WIKI_L"]; a = " \342\206\222 "; p = 0
      for (i = length(s) - 4; i > 0; i--) if (substr(s, i, 5) == a) { p = i; break }
      if (p) s = substr(s, 1, p - 1); printf "%s", s a ENVIRON["WIKI_H"] }')"
    if [ "$new" = "$old" ]; then echo "$id: its home is $home already; nothing written"; return 0; fi
  fi
  [ "$(printf '%s' "$new" | wc -c | tr -d ' ')" -le 460 ] || { wiki_err "task $cmd: the entry would be too long"; return 3; }
  _wt_begin_write || return 1
  _wt_prelude yes || return 1
  _wt_step _wt_x_replace "$old" "$new" || return 1
  _wt_check "$new"; _wt_allow "$old"
  _wt_finish || return 1
  if [ "$cmd" = confirm ]; then echo "$id: confirmed by the user in $(_wt_rel "$WT_KEY")"; else echo "$id: home $home in $(_wt_rel "$WT_KEY")"; fi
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
  local raw="" text i a rc
  i=0
  while [ $i -lt ${#WT_ARGS[@]} ]; do
    a="${WT_ARGS[$i]}"
    [ $i -ge $WT_NOPT ] && a="$WT_MARK$a"
    case "$a" in
      --*) usage_error "task continue: unknown option '$(wiki_safe "$a")'" ;;
      *) [ -z "$raw" ] || usage_error "task continue: one line only (quote it)"; raw="${a#"$WT_MARK"}" ;;
    esac
    i=$((i + 1))
  done
  [ -n "$raw" ] || usage_error "task: usage: task continue \"<next step>\""
  _wt_text text "next step" "$raw" 200
  _wt_target_write
  [ "$WT_TASKBR" = true ] || refuse "task continue: a Continue Point belongs to a task branch, and $( [ -n "$WT_BRANCH" ] && echo "$(wiki_safe "$WT_BRANCH") is a base" || echo "HEAD is detached"). Create the task's branch (git worktree add <path> -b <branch>), run task attach --task $WT_KEY --worktree <path>, then continue there. Nothing was written."
  wiki_budgets_load; wiki_rt; _wt_clock
  _wt_lock "$WT_FILE"
  rc=0
  _wt_continue_locked "$text" || rc=$?
  _wt_unlock
  _wt_exit_rc "$rc"
}
_wt_continue_locked() {
  local text="$1" cp line old
  cp="$(_wt_checkpoint "$WT_FILE")"
  line="- $WT_NOW $_WT_DOT $text $_WT_DOT checkpoint: $cp"
  # the block is written here; an automatic attach is still reported
  if [ "$WT_ATTACH" = true ]; then WT_DID_ATTACH=true; WT_ATTACH=false; fi
  _wt_begin_write || return 1
  _wt_prelude yes || return 1
  old="$(WT_CUR="$WT_BRANCH" LC_ALL=C awk 'BEGIN { b = "### " ENVIRON["WT_CUR"] } { sub(/\r$/, "") }
    /^## / { cp = ($0 == "## Continue Point"); inb = 0; next }
    cp && /^### / { inb = ($0 == b); next } cp && inb && /^[ \t]*$/ { inb = 0; next } cp && inb { print }' < "$(_wt_cur)")"
  _wt_step _wt_x_cp "$WT_BRANCH" "$line" || return 1
  _wt_check "### $WT_BRANCH"; _wt_check "$line"
  # only the branch's one line may go: a second line in the block (a hand edit, a union merge)
  # stops the write at the guard
  [ -n "$old" ] && _wt_allow "${old%%"$WIKI_NL"*}"
  _wt_finish || return 1
  echo "continue point for $(wiki_safe "$WT_BRANCH") set in $(_wt_rel "$WT_KEY") (checkpoint: $cp)"
  _wt_report
  return 0
}

_wt_cmd_session() {
  local raw="" p i a rc
  i=0
  while [ $i -lt ${#WT_ARGS[@]} ]; do
    a="${WT_ARGS[$i]}"
    [ $i -ge $WT_NOPT ] && a="$WT_MARK$a"
    case "$a" in
      --*) usage_error "task session: unknown option '$(wiki_safe "$a")'" ;;
      *) [ -z "$raw" ] || usage_error "task session: one summary path only"; raw="${a#"$WT_MARK"}" ;;
    esac
    i=$((i + 1))
  done
  [ -n "$raw" ] || usage_error "task: usage: task session <summary path>"
  wiki_norm_rel p "$raw"
  case "$p" in /*|[A-Za-z]:*|..|../*|*/../*|*/..) usage_error "task session: give the summary's path relative to the install (docs/second-brain/wiki/session-summaries/...), not '$(wiki_safe "$raw")'" ;; esac
  _wt_text p "summary path" "$p" 300
  _wt_target_write
  wiki_budgets_load; wiki_rt; _wt_clock
  _wt_lock "$WT_FILE"
  rc=0
  _wt_session_locked "$p" || rc=$?
  _wt_unlock
  _wt_exit_rc "$rc"
}
_wt_session_locked() {
  local p="$1" br line
  if WIKI_P="$p" LC_ALL=C awk 'BEGIN { t = " \302\267 " ENVIRON["WIKI_P"] } { sub(/\r$/, "") }
       /^## / { s = ($0 == "## Sessions"); next }
       s && /^- / && length($0) >= length(t) && substr($0, length($0) - length(t) + 1) == t { f = 1; exit } END { exit !f }' < "$WT_FILE"; then
    echo "session $(wiki_safe "$p"): already in $(_wt_rel "$WT_KEY"); nothing written"
    return 0
  fi
  br="${WT_BRANCH:-detached}"
  line="- $WT_TODAY $_WT_DOT $br $_WT_DOT $p"
  _wt_begin_write || return 1
  _wt_prelude no || return 1
  _wt_step _wt_x_insert "## Sessions" "$line" || return 1
  _wt_check "$line"
  _wt_finish || return 1
  echo "session recorded in $(_wt_rel "$WT_KEY"): $line"
  _wt_report
  return 0
}

_wt_cmd_set() {
  local spec="" plan="" status="" owner="" have=false i a rc v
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
                      *) usage_error "task set: --status takes active or paused, not '$(wiki_safe "$v")'" ;;
                    esac ;;
          --owner) printf '%s' "$v" | LC_ALL=C grep -Eq '^[a-z0-9][a-z0-9-]*$' && [ ${#v} -le 40 ] ||
                     usage_error "task set: --owner takes a developer key ([a-z0-9-], at most 40), not '$(wiki_safe "$v")'"
                   owner="$v" ;;
        esac ;;
      *) usage_error "task set: unknown argument '$(wiki_safe "${a#"$WT_MARK"}")' (--spec P, --plan P, --status active|paused, --owner <key>)" ;;
    esac
    i=$((i + 1))
  done
  [ "$have" = true ] || usage_error "task: usage: task set [--spec P] [--plan P] [--status active|paused] [--owner <key>]"
  _wt_target_write
  wiki_budgets_load; wiki_rt; _wt_clock
  _wt_lock "$WT_FILE"
  rc=0
  _wt_set_locked "$spec" "$plan" "$status" "$owner" || rc=$?
  _wt_unlock
  _wt_exit_rc "$rc"
}
_wt_path_arg() {  # <var> <option> <value>: a path relative to the install, one line
  local _pv="$1" p
  wiki_norm_rel p "$3"
  case "$p" in /*|[A-Za-z]:*|..|../*|*/../*|*/..) usage_error "task: $2 takes a path relative to the install (docs/second-brain/artifacts/...), not '$(wiki_safe "$3")'" ;; esac
  _wt_text p "$2 path" "$p" 300
  [ -e "$WIKI_ROOT/$p" ] || wiki_err "notice: $2 $(wiki_safe "$p") does not exist in this checkout (recorded as given)"
  printf -v "$_pv" '%s' "$p"
}
_wt_set_locked() {
  local spec="$1" plan="$2" status="$3" owner="$4" cur old k v did=""
  _wt_begin_write || return 1
  cur="$(_wt_fm_get "$WT_FILE" status)"
  if [ "$status" = paused ] && { [ "$cur" = done ] || [ "$cur" = abandoned ]; }; then
    wiki_err "task set: $WT_KEY is $cur; reopen it first (task set --status active). Nothing was written."; return 3
  fi
  if [ "$status" = active ] && { [ "$cur" = done ] || [ "$cur" = abandoned ]; }; then
    _wt_prelude yes || return 1; status=""; did="status active (reopened)"
  else
    _wt_prelude no || return 1
  fi
  for k in spec plan status owner; do
    eval "v=\$$k"
    [ -n "$v" ] || continue
    [ "$k" = owner ] && k=owner_key
    old="$(_wt_fm_line "$(_wt_cur)" "$k")"
    [ "$old" = "$k: $v" ] && continue
    _wt_step _wt_x_fm "$k" "$v" || return 1
    [ -n "$old" ] && _wt_allow "$old"
    _wt_check "$k: $v"
    did="${did:+$did, }$k: $v"
    [ "$k" = owner_key ] && did="$did (handed over from $(_wt_fm_get "$WT_FILE" owner_key))"
  done
  if [ -z "$did" ]; then echo "$WT_KEY: nothing to change"; return 0; fi
  _wt_finish || return 1
  echo "$WT_KEY: $did"
  WT_DID_REOPEN=""
  _wt_report
  return 0
}

_wt_cmd_close() {
  local key="" prom="-" ret="-" car="-" status=done i a rc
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
      --*) usage_error "task close: unknown option '$(wiki_safe "$a")'" ;;
      *) [ -z "$key" ] || usage_error "task close: one key only"; key="${a#"$WT_MARK"}" ;;
    esac
    i=$((i + 1))
  done
  if [ -n "$key" ] && [ -n "$WT_TASK" ] && [ "$key" != "$WT_TASK" ]; then usage_error "task close: the key and --task differ"; fi
  key="${key:-$WT_TASK}"
  [ -n "$key" ] || usage_error "task: usage: task close <key> [--promoted <ids>] [--retired <ids>] [--carried <ids>] [--abandoned] (the key is never guessed)"
  _wt_key_ok "$key" || usage_error "task close: '$(wiki_safe "$key")' is not a task key"
  WT_TASK="$key"
  _wt_target_write
  WT_ATTACH=false
  wiki_budgets_load; wiki_rt; _wt_clock
  _wt_lock "$WT_FILE"
  rc=0
  _wt_close_locked "$status" "$prom" "$ret" "$car" || rc=$?
  _wt_unlock
  _wt_exit_rc "$rc"
}
_wt_close_locked() {
  local status="$1" prom="$2" ret="$3" car="$4" cur old line id ids rel
  rel="$(_wt_rel "$WT_KEY")"
  cur="$(_wt_fm_get "$WT_FILE" status)"
  for ids in "$prom" "$ret" "$car"; do
    [ "$ids" = - ] && continue
    for id in $(printf '%s' "$ids" | tr ',' ' '); do
      [ -n "$(_wt_find_id "$WT_FILE" "$id")" ] || { wiki_err "task close: no $id in $(wiki_safe "$rel"). Nothing was written."; return 3; }
    done
  done
  if [ "$cur" = "$status" ]; then
    echo "$WT_KEY is $status already; nothing written"
  else
    _wt_begin_write || return 1
    old="$(_wt_fm_line "$WT_FILE" status)"
    _wt_step _wt_x_fm status "$status" || return 1
    [ -n "$old" ] && _wt_allow "$old"
    line="- $WT_NOW $_WT_DOT $status $_WT_DOT promoted: $prom $_WT_DOT retired: $ret $_WT_DOT carried: $car"
    _wt_step _wt_x_insert "## Close-out" "$line" || return 1
    _wt_check "status: $status"; _wt_check "$line"
    _wt_finish || return 1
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
  local raw="" title spec="-" plan="-" from="" except="" key="" i a slug owner rel f n base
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
          --from) from="${WT_ARGS[$i]}"; _wt_key_ok "$from" || usage_error "task new: --from takes a task key, not '$(wiki_safe "$from")'" ;;
          --except) _wt_ids except "$a" "${WT_ARGS[$i]}" ;;
          --key) key="${WT_ARGS[$i]}"; _wt_key_ok "$key" || usage_error "task new: --key takes <YYYY-MM-DD>-<slug> (a-z, 0-9, -), not '$(wiki_safe "$key")'" ;;
        esac ;;
      --*) usage_error "task new: unknown option '$(wiki_safe "$a")'" ;;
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
    refuse "task new: sumela.devKey is '$(wiki_safe "$WT_ME")', not a key of [a-z0-9-] (at most 40); set it again: git config --local sumela.devKey <key>. Nothing was written."
  _wt_clock; wiki_budgets_load; wiki_rt
  if [ -z "$key" ]; then
    slug="$(_wt_slug "$title")" || internal_error "deriving the slug failed"
    [ -n "$slug" ] || usage_error "task new: the title gives no slug (no Latin letter or digit once ticket IDs are dropped); pass --key <YYYY-MM-DD>-<slug>"
    key="$WT_TODAY-$slug"
  fi
  rel="$(_wt_rel "$key")"
  _wt_taken "$key" && {
    n=2; while [ $n -lt 100 ] && _wt_taken "$key-$n"; do n=$((n + 1)); done
    refuse "task new: a record $key exists already ($(_wt_taken_where "$key")). If it is this task, use it: --task $key. If not, take another key: task new \"$(wiki_safe "$title")\" --key $key-$n. Nothing was written."
  }
  owner="$(wiki_git config --get user.name)" || owner=""
  owner="$(printf '%s' "$owner" | LC_ALL=C tr '\000-\037\177' ' ')"
  [ -n "$owner" ] || owner="$WT_ME"
  _wt_branch_state
  f="$WIKI_DIR/_tasks/$key.md"
  mkdir -p -- "$WIKI_DIR/_tasks" || internal_error "cannot create $(wiki_safe "$WIKI_DIR/_tasks")"
  _wt_render "$key" "$title" "$owner" "$WT_ME" "$WT_NOW" > "$RT/w.0" || internal_error "rendering the template failed"
  WT_FILE="$f" WT_KEY="$key" WT_STEP=0 WT_CHECKS="" WT_ALLOWS=""
  : > "$RT/w.orig"
  _wt_check "task: $key"; _wt_check "owner_key: $WT_ME"
  for a in "## Task Ground Rules" "## Task Decisions" "## Open Questions" "## Agent Notes" "## Continue Point" "## Sessions" "## Close-out"; do _wt_check "$a"; done
  [ "$spec" != - ] && { _wt_step _wt_x_fm spec "$spec" || internal_error "setting spec failed"; _wt_check "spec: $spec"; }
  [ "$plan" != - ] && { _wt_step _wt_x_fm plan "$plan" || internal_error "setting plan failed"; _wt_check "plan: $plan"; }
  [ -n "$from" ] && _wt_carry "$from" "$except"
  if [ "$WT_TASKBR" = true ]; then
    a="- $WT_NOW $_WT_DOT created on this branch; next step not recorded yet $_WT_DOT checkpoint: -"
    _wt_step _wt_x_cp "$WT_BRANCH" "$a" || internal_error "adding the branch block failed"
    _wt_check "### $WT_BRANCH"; _wt_check "$a"
  fi
  _wt_lock "$f"
  if [ -e "$f" ]; then _wt_unlock; refuse "task new: $(wiki_safe "$rel") appeared while this ran; nothing was written"; fi
  local rc=0
  _wt_finish || rc=1
  _wt_unlock
  [ "$rc" -eq 0 ] || internal_error "the new record did not land at $(wiki_safe "$f"); see above"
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

_wt_taken() {  # <key>: 0 when any visible copy (this checkout's included) has it
  wiki_regular_file "$WIKI_DIR/_tasks/$1.md" && return 0
  [ -n "$(wiki_copy_sources "_tasks/$1.md")" ] && return 0
  return 1
}
_wt_taken_where() {  # <key>
  if wiki_regular_file "$WIKI_DIR/_tasks/$1.md"; then printf 'in this checkout'; return 0; fi
  wiki_copy_sources "_tasks/$1.md" | LC_ALL=C awk -F '\t' 'NR == 1 { print "in " $1 " " $2 }'
}

# _wt_carry <key> <except>: appends to the record being built every in-force rule and decision,
# open question and note of <key>'s newest copy, renumbered, each with " (from <key> <ID>)" [RT-03]
_wt_carry() {
  local src="$1" except="$2" file out l L line a
  _wt_copies "$src" || internal_error "cannot read the copies of $src (git's message is above)"
  [ "$WT_NCOPIES" -gt 0 ] || refuse "task new: --from $src: no record $src (looked in this checkout, its worktrees and the candidate refs). Nothing was written."
  file="$(LC_ALL=C awk -F '\t' 'NR == 1 { print $4 }' < "$RT/copies.tsv")"
  out="$(WIKI_X=" $(printf '%s' "$except" | tr -d ',') " WIKI_K="$src" LC_ALL=C awk '
    BEGIN { x = ENVIRON["WIKI_X"]; key = ENVIRON["WIKI_K"] }
    NR == 1 && sub(/^\357\273\277/, "") && /^\r?$/ { next }
    { sub(/\r$/, "") }
    /^## / { s = ($0 == "## Task Ground Rules") ? "R" : ($0 == "## Task Decisions") ? "D" : ($0 == "## Open Questions") ? "Q" : ($0 == "## Agent Notes") ? "N" : ""; next }
    s != "" && $0 ~ ("^- " s "[0-9]+ \302\267 ") {
      id = $0; sub(/^- /, "", id); sub(/ .*$/, "", id)
      if (index(x, " " id " ")) { skipped = skipped " " id; next }
      seen[id] = 1; n[s]++; rest = substr($0, length("- " id) + 1)
      print s "\t" "- " s n[s] rest " (from " key " " id ")" }
    END { m = split(x, ids, " "); for (i = 1; i <= m; i++) if (ids[i] != "-" && ids[i] != "" && index(skipped " ", " " ids[i] " ") == 0) print "?\t" ids[i] }' < "$file")" ||
    internal_error "reading $src failed"
  while IFS= read -r l; do
    [ -n "$l" ] || continue
    L="${l%%"$WIKI_TAB"*}"; line="${l#*"$WIKI_TAB"}"
    if [ "$L" = "?" ]; then refuse "task new: --except $line: $src has no such entry in force (or open). Nothing was written."; fi
    _wt_step _wt_x_insert "$(_wt_section_of "$L")" "$line" || internal_error "carrying an entry failed"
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
  local wtp="" brn="" i a tdir tbr ttop line want key srcrow kind src file tfile rel how notice rc=0
  i=0
  while [ $i -lt ${#WT_ARGS[@]} ]; do
    a="${WT_ARGS[$i]}"
    [ $i -ge $WT_NOPT ] && a="$WT_MARK$a"
    case "$a" in
      --worktree|--branch)
        i=$((i + 1)); [ $i -lt ${#WT_ARGS[@]} ] && [ -n "${WT_ARGS[$i]}" ] || usage_error "task attach: $a needs a value"
        if [ "$a" = --worktree ]; then wtp="${WT_ARGS[$i]}"; else brn="${WT_ARGS[$i]}"; fi ;;
      *) usage_error "task attach: unknown argument '$(wiki_safe "${a#"$WT_MARK"}")' (--worktree <path>, --branch <branch>, --task <key>)" ;;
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
    [ -d "$wtp" ] || refuse "task attach: no directory $(wiki_safe "$wtp"): create the worktree first (git worktree add <path> -b <branch>). Nothing was written."
    ttop="$(_wt_git_in "$wtp" rev-parse --show-toplevel 2>/dev/null)" || ttop=""
    want="$(LC_ALL=C awk -F '\t' -v p="$ttop" '$1 == p { print; exit }' < "$RT/wt.tsv")"
    [ -n "$ttop" ] && [ -n "$want" ] || refuse "task attach: $(wiki_safe "$wtp") is not a worktree of this repository (git worktree list). Nothing was written."
  elif [ -n "$brn" ]; then
    want="$(LC_ALL=C awk -F '\t' -v b="refs/heads/$brn" '$2 == b { print; exit }' < "$RT/wt.tsv")"
    [ -n "$want" ] || refuse "task attach: branch $(wiki_safe "$brn") is not checked out in any worktree. Check it out first (git worktree add <path> $(wiki_safe "$brn")), then run task attach --worktree <path>. Nothing was written."
  else
    want="$(LC_ALL=C awk -F '\t' -v p="$WIKI_TOP" '$1 == p { print; exit }' < "$RT/wt.tsv")"
    [ -n "$want" ] || internal_error "this checkout ($(wiki_safe "$WIKI_TOP")) is missing from git worktree list"
  fi
  tdir="${want%%"$WIKI_TAB"*}"; tbr="${want#*"$WIKI_TAB"}"
  if [ -n "$brn" ] && [ "$tbr" != "refs/heads/$brn" ]; then
    refuse "task attach: the worktree $(wiki_safe "$tdir") has $(wiki_safe "${tbr#refs/heads/}") checked out, not $(wiki_safe "$brn"). Nothing was written."
  fi
  [ "$tbr" != - ] || refuse "task attach: the worktree $(wiki_safe "$tdir") has a detached HEAD; a record attaches to a task branch. Nothing was written."
  tbr="${tbr#refs/heads/}"
  _wt_is_base_branch "$tbr" && refuse "task attach: $(wiki_safe "$tbr") is a base (bases --show); a record attaches to a task branch. Create one (git worktree add <path> -b <branch>) and attach there. Nothing was written."
  # The record.
  if [ -n "$WT_TASK" ]; then key="$WT_TASK"; else _wt_resolve yes; key="$WT_KEY"; fi
  WT_KEY="$key"
  _wt_copies "$key" || internal_error "cannot list the copies of $key (git's message is above)"
  [ "$WT_NCOPIES" -gt 0 ] || refuse "task attach: no record $key (looked in this checkout, its worktrees and the candidate refs). Nothing was written."
  rel="$(_wt_rel "$key")"
  tfile="$tdir/$rel"
  wiki_budgets_load; _wt_clock
  WT_FILE="$tfile"
  line="- $WT_NOW $_WT_DOT attached to this branch; next step not recorded yet $_WT_DOT checkpoint: -"
  if wiki_regular_file "$tfile"; then
    how="kept"
    # a newer copy elsewhere is named, never copied over this one
    notice="$(LC_ALL=C awk -F '\t' -v t="$tfile" '$2 == "worktree" && $3 == t { mine = $10 }
      NR == 1 { top = ($2 == "worktree" ? "worktree " : "ref ") $3 " (updated " $10 ")"; up = $10; self = ($2 == "worktree" && $3 == t) }
      END { if (!self && up > mine) print top }' < "$RT/copies.tsv")"
  else
    srcrow="$(LC_ALL=C sed -n 1p "$RT/copies.tsv")"
    kind="$(printf '%s' "$srcrow" | LC_ALL=C cut -f2)"; src="$(printf '%s' "$srcrow" | LC_ALL=C cut -f3)"; file="$(printf '%s' "$srcrow" | LC_ALL=C cut -f4)"
    how="copied from $kind $src"
    if [ "$kind" = worktree ] && [ "$(printf '%s' "$srcrow" | LC_ALL=C cut -f12)" = 0 ]; then
      local swt
      swt="${src%/"$rel"}"
      if [ "$swt" != "$src" ] && ! _wt_git_in "$swt" ls-files --error-unmatch -- "$rel" >/dev/null 2>&1; then how="moved from $src"; fi
    fi
    mkdir -p -- "${tfile%/*}" || internal_error "cannot create $(wiki_safe "${tfile%/*}")"
  fi
  _wt_lock "$tfile"
  case "$how" in moved*) _wt_lock "$src" ;; esac
  _wt_attach_locked "$tbr" "$line" "$how" "${file:-}" || rc=$?
  _wt_unlock
  _wt_exit_rc "$rc"
  echo "  git -C $(_wt_q "$tdir") add -- $(_wt_q "$rel") && git -C $(_wt_q "$tdir") commit -m $(_wt_q "docs(memory): attach $key") -- $(_wt_q "$rel")"
  [ -n "${notice:-}" ] && wiki_err "notice: a newer copy of $key is in $(wiki_safe "$notice"); this checkout's copy was kept (when both branches merge, task merge reconciles them)"
  return 0
}
_wt_attach_locked() {
  local tbr="$1" line="$2" how="$3" file="$4" l src
  wiki_rt
  WT_STEP=0 WT_CHECKS="" WT_ALLOWS=""
  if [ "$how" = kept ]; then
    strip_cr "$WT_FILE" > "$RT/w.0" || return 1
    cp -- "$RT/w.0" "$RT/w.orig" || return 1
    if WT_CUR="$tbr" _wt_has_block "$RT/w.0"; then
      echo "$WT_KEY: already attached to $(wiki_safe "$tbr") in $(wiki_safe "${WT_FILE%/"$(_wt_rel "$WT_KEY")"}"); nothing written. Setup memory commit, if it is not committed yet:"
      return 0
    fi
  else
    [ -e "$WT_FILE" ] && { wiki_err "task attach: $(wiki_safe "$WT_FILE") appeared while this ran. Nothing was written."; return 3; }
    strip_cr "$file" > "$RT/w.0" || return 1
    cp -- "$RT/w.0" "$RT/w.orig" || return 1
    # every line of the source is read back in the target
    while IFS= read -r l; do [ -n "$l" ] && _wt_check "$l"; done < "$RT/w.0"
  fi
  if WT_CUR="$tbr" _wt_has_block "$RT/w.0"; then
    _wt_check "### $tbr"                 # the copy has this branch's block already: kept as it is
  else
    _wt_step _wt_x_cp "$tbr" "$line" || return 1
    _wt_check "### $tbr"; _wt_check "$line"
  fi
  _wt_finish || return 1
  case "$how" in
    moved*)
      src="${how#moved from }"
      if ! rm -f -- "$src"; then
        wiki_err "task attach: $(wiki_safe "$WT_FILE") is written, but $(wiki_safe "$src") could not be removed; remove it by hand (the record is now in the worktree)"
        return 1
      fi ;;
  esac
  echo "$WT_KEY: attached to $(wiki_safe "$tbr") in $(wiki_safe "${WT_FILE%/"$(_wt_rel "$WT_KEY")"}") ($(wiki_safe "$how")). Setup memory commit:"
  return 0
}

# --- show and list -----------------------------------------------------------------------------

# The show renderer: one record's text on stdin, the mode and the names in the environment.
_WT_AWK_SHOW='
function jstr(s,   o, i, c) { o = ""; for (i = 1; i <= length(s); i++) { c = substr(s, i, 1)
    if (c == "\\") o = o "\\\\"; else if (c == "\"") o = o "\\\""; else if (c < " ") o = o sprintf("\\u%04x", index(ctl, c)); else o = o c }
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
  if (mode == "rules") { if (nri + nrs == 0) { print nonerel; exit } for (i = 1; i <= nri; i++) print mark(ri[i]); for (i = 1; i <= nrs; i++) print rs[i]; exit }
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
  local mode=default a i file abs upd rec cap rel
  i=0
  while [ $i -lt ${#WT_ARGS[@]} ]; do
    a="${WT_ARGS[$i]}"
    [ $i -ge $WT_NOPT ] && a="$WT_MARK$a"
    case "$a" in
      --rules|--decisions|--open-items|--handoff-block|--payload|--json)
        [ "$mode" = default ] || usage_error "task show: one of --rules, --decisions, --open-items, --handoff-block, --payload, --json"
        mode="${a#--}"; case "$mode" in open-items) mode=open ;; handoff-block) mode=handoff ;; esac ;;
      *) usage_error "task show: unknown argument '$(wiki_safe "${a#"$WT_MARK"}")' (--rules, --decisions, --open-items, --handoff-block, --payload, --json, --task <key>)" ;;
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
  if [ -n "$file" ]; then
    # the path as git spells the work tree (the same string in both twins, also on Windows)
    if [ -n "$WIKI_TOP_REL" ]; then abs="$WIKI_TOP/$(_wt_rel "$WT_KEY")"; else abs="$file"; fi
    printf 'x\t%s\n' "$file" > "$RT/show.list"
    upd="$(_wt_fields "$RT/show.list" | LC_ALL=C cut -f6)"
  else
    _wt_copies "$WT_KEY" || internal_error "cannot list the copies of $WT_KEY (git's message is above)"
    [ "$WT_NCOPIES" -gt 0 ] || refuse "task show: no record $WT_KEY (looked in this checkout, its worktrees and the candidate refs)"
    file="$(LC_ALL=C awk -F '\t' 'NR == 1 { print $4 }' < "$RT/copies.tsv")"
    abs="$(LC_ALL=C awk -F '\t' -v rel="$(_wt_rel "$WT_KEY")" 'NR == 1 { if ($2 == "worktree") print $3; else print $3 ":" rel }' < "$RT/copies.tsv")"
    upd="$(LC_ALL=C awk -F '\t' 'NR == 1 { print $10 }' < "$RT/copies.tsv")"
  fi
  rel="$(_wt_rel "$WT_KEY")"
  wiki_budget rec wiki-record task
  cap=$((rec + 4000))
  strip_cr "$file" | WT_MODE="$mode" WT_KEY="$WT_KEY" WT_RELP="$rel" WT_ABS="$abs" WT_TOOLP="$(_wt_tool_path)" \
    WT_CUTOFF="$(_wt_days_ago 7)" WT_UPD="$upd" LC_ALL=C awk "$_WT_AWK_SHOW" > "$RT/show.out" ||
    internal_error "rendering $(wiki_safe "$rel") failed"
  cap_section "$RT/show.out" "$cap" "read $rel"
}

_wt_cmd_list() {
  local mine=false legacy=false a i rec dir
  i=0
  while [ $i -lt ${#WT_ARGS[@]} ]; do
    a="${WT_ARGS[$i]}"
    [ $i -ge $WT_NOPT ] && a="$WT_MARK$a"
    case "$a" in
      --mine) mine=true ;;
      --legacy-pending) legacy=true ;;
      *) usage_error "task list: unknown argument '$(wiki_safe "${a#"$WT_MARK"}")' (--mine, --legacy-pending)" ;;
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
  wiki_rt
  case "$RT" in /*) dir="$RT" ;; *) dir="./$RT" ;; esac
  _wt_me
  if [ "$mine" = true ] && [ -z "$WT_ME" ]; then
    refuse "task list --mine: sumela.devKey is not set, so no record counts as yours: git config --local sumela.devKey <key>"
  fi
  wiki_candidate_refs_load || internal_error "cannot list the candidate refs (git's message is above)"
  _wt_visible > "$RT/list.out" || internal_error "listing the task records failed"
  wiki_budget rec wiki-record task
  WIKI_ME="$WT_ME" LC_ALL=C awk -F '\t' -v mine="$mine" -v dot="$_WT_DOT" '
    BEGIN { me = ENVIRON["WIKI_ME"] }
    mine == "true" && $4 != me { next }
    { t = $9; printf "%s %s %s %s %s %s %s %s %s %s %s %s %s\n", $2, dot, $3, dot, $4, dot, $5, dot, $6, dot, $10, dot, t }' < "$RT/list.out" > "$RT/list.lines" ||
    internal_error "formatting the list failed"
  cap_section "$RT/list.lines" "$rec" "task list --mine"
}

# _wt_ref_records: the records on the candidate refs. The ONE place list reads refs itself:
# wiki_copies_framed reads one path, and list needs every record on every ref (to be swapped for a
# whole-directory form of R1-17's reader if one comes). One ls-tree per ref; each blob read once
# (one cat-file --batch) into $RT/blob.<id>; the same policies as the copy readers (a regular file
# only; a never-fetched blob is an error). Prints "<label><TAB><file><TAB>ref <name><TAB><name>".
_wt_ref_records() {
  local ref dir
  case "$RT" in /*) dir="$RT" ;; *) dir="./$RT" ;; esac
  : > "$RT/vis.blobs"
  while IFS= read -r ref; do
    [ -n "$ref" ] || continue
    wiki_git ls-tree "$ref" -- "$WIKI_TOP_REL/_tasks/" > "$RT/vis.tree" || return 1
    # a regular file only (100644, 100755), as the copy readers count copies: a link is none
    LC_ALL=C awk -v r="$ref" -F '\t' '{ split($1, m, " "); if (m[2] == "blob" && (m[1] == "100644" || m[1] == "100755")) print r "\t" m[3] "\t" $2 }' < "$RT/vis.tree" >> "$RT/vis.blobs" || return 1
  done <<EOF
$WIKI_CANDIDATES
EOF
  [ -s "$RT/vis.blobs" ] || return 0
  LC_ALL=C cut -f2 "$RT/vis.blobs" | LC_ALL=C awk '!s[$0]++' > "$RT/vis.uniq" || return 1
  wiki_git cat-file --batch='%(objectname) %(objecttype) %(objectsize)' < "$RT/vis.uniq" > "$RT/vis.raw" || return 1
  # a blob never fetched into a partial clone reads "<id> missing" (the tool never fetches): an error
  LC_ALL=C tr '\000' '\001' < "$RT/vis.raw" | LC_ALL=C awk -v dir="$dir" '
    BEGIN { need = -1 }
    need < 0 { if ($0 ~ /^[0-9a-f]+ [a-z]+ [0-9]+$/) { f = dir "/blob." $1; printf "" > f; need = $3 + 1 }
               else if ($0 ~ / missing$/) { miss = 1 }
               next }
    { need -= length($0) + 1; if (need > 0) print > f; else { if ($0 != "") print > f; close(f); need = -1 } }
    END { exit miss ? 2 : 0 }'
  case "$?" in
    0) ;;
    2) wiki_err "cannot read every task record: a blob was never fetched into this partial clone (the tool never fetches; git fetch brings it)"; return 1 ;;
    *) return 1 ;;
  esac
  LC_ALL=C awk -F '\t' -v dir="$dir" '{ n = $3; sub(/^.*\//, "", n); print "b" NR "\t" dir "/blob." $2 "\tref " substr($1, 6) "\t" n }' < "$RT/vis.blobs"
}

# _wt_visible: one TSV row per key, its newest visible copy (ties: worktrees in git's order, then
# refs in candidate order): label, key, status, owner_key, branches, updated, -, -, title (cut to
# 80 B), where; newest first, then by key. A file whose name is no key is left out.
_wt_visible() {
  local wt br f
  _wt_worktrees
  if [ -z "$WIKI_TOP_REL" ]; then
    for f in "$WIKI_DIR/_tasks/"*.md; do
      [ -f "$f" ] && [ ! -L "$f" ] || continue
      printf 'w\t%s\tworktree %s\t%s\n' "$f" "$WIKI_TOP" "${f##*/}"
    done > "$RT/vis.src"
  else
    while IFS="$WIKI_TAB" read -r wt br; do
      [ -n "$wt" ] || continue
      [ -L "$wt/$WIKI_TOP_REL/_tasks" ] && continue       # a link is never a copy (as the copy readers)
      for f in "$wt/$WIKI_TOP_REL/_tasks/"*.md; do
        [ -f "$f" ] && [ ! -L "$f" ] || continue
        printf 'w\t%s\tworktree %s\t%s\n' "$f" "$wt" "${f##*/}"
      done
    done < "$RT/wt.tsv" > "$RT/vis.src"
    _wt_ref_records >> "$RT/vis.src" || return 1
  fi
  # number the sources, keep key-shaped names only
  WIKI_RT="$RT" LC_ALL=C awk -F '\t' -v OFS='\t' '{ k = $4; sub(/\.md$/, "", k)
      if (k !~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[a-z0-9][a-z0-9-]*$/ || length(k) > 60) next
      n++; print n, $2 > (ENVIRON["WIKI_RT"] "/vis.list"); print n, $3, k > (ENVIRON["WIKI_RT"] "/vis.where") }' < "$RT/vis.src" || return 1
  [ -f "$RT/vis.list" ] || { : > "$RT/vis.list"; : > "$RT/vis.where"; }
  WT_CUR="" _wt_fields "$RT/vis.list" > "$RT/vis.fields" || return 1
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
  [ $# -ge 1 ] || usage_error "$_wt_usage"
  cmd="$1"; shift
  case "$cmd" in
    -h|--help|help) echo "$_wt_usage"; return 0 ;;
    merge|verify-merge|compact)
      _wt_load_module merge "task $cmd"
      command -v wiki_task_merge_main >/dev/null 2>&1 || internal_error "lib/wiki-task-merge.sh defines no wiki_task_merge_main"
      wiki_task_merge_main "$cmd" "$@"; return $? ;;
    import-legacy)
      _wt_load_module legacy "task import-legacy"
      command -v wiki_task_legacy_main >/dev/null 2>&1 || internal_error "lib/wiki-task-legacy.sh defines no wiki_task_legacy_main"
      wiki_task_legacy_main "$@"; return $? ;;
    new|attach|rule|lift|confirm|decide|supersede|home|question|resolve|note|prune|continue|session|set|show|list|close) ;;
    *) usage_error "task: unknown command '$(wiki_safe "$cmd")'; $_wt_usage" ;;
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
        _wt_key_ok "$1" || usage_error "task $cmd: --task takes a task key (<YYYY-MM-DD>-<slug>), not '$(wiki_safe "$1")'"
        WT_TASK="$1"; shift ;;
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
