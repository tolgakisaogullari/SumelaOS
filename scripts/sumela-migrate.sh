#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# sumela-migrate.sh — run a SumelaOS release's migration steps, in order (v0.20.0+).
#
# A release ships machine-readable notes in scripts/sumela-migrations/: upgrade.md (the
# version-agnostic repo procedure) and <X.Y.Z>.md (the steps one version needs). This runner
# selects the steps that are still pending, prints each one with its placeholders substituted,
# runs it from the right checkout, verifies it by the artifact it names (never by the exit code
# alone) and writes its ledger entry. scripts/sumela-migrations/README.md is the agent
# procedure and the notes format; scripts/sumela-migrate.ps1 is the PowerShell twin.
#
# Usage (from inside the project's checkout; the runner may live in the release clone):
#   bash <clone>/scripts/sumela-migrate.sh plan --source <clone> [--scope repo|developer] [--trust-origin <url>]
#   bash scripts/sumela-migrate.sh plan [--scope repo|developer]  # resume, or developer steps
#   bash scripts/sumela-migrate.sh set <key>=<value>...           # prefix, base, branch, worktree
#   bash scripts/sumela-migrate.sh show <id>
#   bash scripts/sumela-migrate.sh run <id> [--confirmed-by-user]
#   bash scripts/sumela-migrate.sh verify <id>
#   bash scripts/sumela-migrate.sh record <id> done|declined|not-applicable
#   bash scripts/sumela-migrate.sh rollback <id> --confirmed-by-user
#   bash scripts/sumela-migrate.sh status [--scope repo|developer]
#   bash scripts/sumela-migrate.sh lint [<notes.md>...]
# --trust-origin <url> (plan --source only): the user confirmed a release clone of <url>, which is
# not the project's upstream; the clone's origin must be <url>, and <url> must confirm the tag. For a
# local repository (a path or file:// URL, the upstream's included) it is the user's consent to git's
# file transport: <url> must then be the clone's origin exactly as git records it.
# --allow-untagged (maintainer tests only, and only with SUMELA_MIGRATE_ALLOW_UNTAGGED=1 in the
# environment) accepts a release clone whose HEAD is not an annotated v<X.Y.Z> or
# v<X.Y.Z>-rc.<n> tag.
#
# Exit codes: 0 ok; 1 error (usage, refused source, failed command); 2 consent required (a step
# whose consent is not none or confirm, a run: - one included, or a rollback, without
# --confirmed-by-user); 3 verify failed; 4 invalid notes.
#
# The release clone (plan --source) is trusted only when: its path is plain (no control
# character); it is a clean checkout (every tracked file as committed, nothing untracked, no
# assume-unchanged or skip-worktree entry); HEAD is at an annotated v<target> or v<target>-rc.<n>
# tag; its origin is this project's upstream (.sumela/upstream.conf, else the default below) or
# the URL the user confirmed (--trust-origin), a local path on Windows in any of its spellings
# (/c/x, C:\x, file:///C:/x: url_key); and `git ls-remote <that URL> <tag>^{}`, run
# outside every repository, names HEAD. A release candidate v<target>-rc.<n> counts only at a
# detached HEAD (checked out on purpose) of a full clone, and only while that URL has no v<target>
# (once it has, the candidate is superseded). The ls-remote uses the environment's
# GIT_ALLOW_PROTOCOL within https, ssh, git and file (https:ssh:git when unset), and git's file
# transport for a local repository only when the user confirmed that exact path (--trust-origin).
# The clone's own git configuration is not trusted: no
# fsmonitor hook, untracked cache or relaxed stat check applies (cgit), and no url.<x>.insteadOf
# can redirect the ls-remote. Later commands check the same clone offline against the commit
# and origin plan recorded. Notes are read from the HEAD blobs with cat-file (regular files only,
# never a symlink), never from the working tree.
#
# Beyond printing and running:
#   - run and record done refuse a step whose requires are not recorded done;
#   - repo steps run, record and roll back only in the upgrade worktree (upgrade-01 creates it;
#     set worktree=... records it, and refuses a branch that tracks anything but its own remote
#     branch), never in the main checkout, where only upgrade-01's agent: line is printed; a
#     step with run: - only prints its agent: line, after the consent gate;
#   - run refuses a moot or out-of-range step, and one already recorded (unless it was declined);
#   - record done re-runs the verify first and records nothing when it fails;
#   - plan records a developer step whose read-only verify (the lint's allow-list) already
#     passes as "done (pre-satisfied)", and lists the declined steps of both scopes;
#   - rollback removes the step's ledger entry, runs its rollback line (restoring the entry if
#     the line fails), and so makes the step pending again; a repo rollback needs the upgrade
#     worktree, and stops once the main checkout reaches the target (after the merge,
#     git revert -m 1 <merge> undoes the repo steps);
#   - plan removes migrate.state once the upgrade is complete: the main checkout's committed
#     VERSION reached the target and the target's ledger is there (.sumela/migrations-applied/
#     *@<target>: the merged upgrade); or once every repo step is recorded and the upgrade
#     worktree is gone. Until then it stays, so the repo rollbacks still work before the merge;
#     status reports nothing pending;
#   - a committed VERSION that reached the target without that ledger (an updater run outside
#     this procedure, and committed) is not complete: plan --source plans the repo steps from the
#     version before that commit, and when the upgrade worktree's history holds it, set, show and
#     plan print the git revert that undoes it there (keeping the paths it changed outside
#     SumelaOS), and run, verify and record refuse every repo step after upgrade-01 until that
#     undo is committed. A VERSION commit the upgrade worktree made itself without its ledgers
#     (one not in the start commit set worktree= recorded, made after upgrade-03 was recorded
#     done, which the upgrade branch's reflog shows committed there or, without that reflog, no
#     ref but the branch's own holds) is never undone: they print the commit of those ledgers
#     instead, and refuse the same way until it is made. One brought in after that start, or
#     committed on the branch before upgrade-03 was recorded, gets the undo, with the other reading
#     named for the case it is the upgrade's own (recording upgrade-03 while it is not recorded,
#     else the ledgers commit). One whose copies of SumelaOS files a merge, a rebase or a
#     fast-forward brought in once the branch was at the target gets the checkouts that put back
#     the upgrade's copies, or the base's from before it where the upgrade left a file alone
#     (late_stamp); a file only the user can decide is named in a note that holds no step back.
#     Uncommitted SumelaOS writes in the main checkout are a warning only: the upgrade runs from
#     what is committed;
#   - a commit that raised VERSION without its ledger to a version from v0.20.0 up to below the target
#     (stamped_below) has that version's repo steps planned too, and nothing undone; where it left the
#     release's copies over files the project had changed (stamp_copies, by the clone's tags), plan,
#     set and show upgrade-02 print the update.sh --recover-forks line that plans bringing them back
#     (below_note), which holds no step back. Before plan retires the state, the main checkout is
#     checked the same way for such a commit that reached the base while the upgrade was under way
#     (merged_stamps);
#   - a `#@ platform: windows` developer step is neither listed, counted nor run off Windows;
#   - a state recorded from a release candidate never continues under another tag (plan --source
#     refuses while its worktree exists, and starts afresh once it is gone); a rollback that
#     removes the worktree, or set worktree= naming another one, clears the procedural entries.
#
# Files:
#   <main checkout>/.sumela/.upgrade/migrate.state   key=value lines: from, target, tag, commit,
#       clone, url (written by plan --source), prefix, base, branch, worktree (written by set),
#       start (the commit the worktree started from: its HEAD when set worktree= recorded it, kept
#       when the same worktree, at its path or on the recorded branch at another, is recorded
#       again; a state written before v0.20.0-rc.2 gets none then), and procedural (the recorded
#       ledger: none steps, as <name>:<status> words). The main checkout is the first entry of
#       `git worktree list`; a resumed or new session reads it.
#   .sumela/migrations-applied/<id>   the repo ledger (tracked; a generic step's file is
#       upgrade-<NN>@<target>): "status:", "at:", "version:" and "source: <tag> <commit>" lines,
#       added to the provenance record's "files" (scripts/lib/sumela-provenance.sh). Written in {ROOT}.
#   <main checkout>/.sumela/.upgrade/unstamp-keep.txt   the paths outside SumelaOS the commit to undo
#       changed (NUL-separated) that the worktree's HEAD holds, restored after its git revert (see
#       above); unstamp-absent.txt those HEAD lacks, removed after it; unstamp-restore.txt the
#       SumelaOS files a stamp gave the branch once it was at the target, put back from the branch
#       before it took them in, and unstamp-restore-parent.txt those put back from the stamp's
#       parent (late_stamp). Each is written with that text.
#   <state dir>/migrations.log        the developer ledger, "<id>\t<status>\t<UTC>" per line,
#       mode 0600 in the 0700 per-developer state directory (scripts/lib/sumela-state.sh).
#
# Trust boundary: repo steps come only from the verified release clone; developer steps only from
# the notes committed at the HEAD of the checkout the runner runs in (unmodified against HEAD).
# Nothing else is ever read as a step. Steps run with {SRC} and {ROOT} as ${SUMELA_MIGRATE_SRC}
# and ${SUMELA_MIGRATE_ROOT}, so a path with spaces or quotes is never re-parsed; {TARGET} is the
# validated release version (the clone's .sumela/VERSION; an RC tag v<X.Y.Z>-rc.<n> selects its
# release's notes), regex-escaped inside a match: expect. {ROOT} is the upgrade worktree once
# upgrade-01 has recorded it, else the main checkout; a developer step runs in the checkout the
# runner runs in, with {TARGET} = the installed version.
#
# bash 3.2 compatible; CRLF-tolerant readers; LF writers; temp-then-rename writes. Command
# output is never suppressed.
# -----------------------------------------------------------------------------
if [ -z "${BASH_VERSION:-}" ]; then
  echo "sumela-migrate: run it with bash: bash scripts/sumela-migrate.sh <command>" >&2
  exit 1
fi
set -uo pipefail

PROG="sumela-migrate"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
NOTES_REL="scripts/sumela-migrations"
# The framework's own repository: the upstream when .sumela/upstream.conf names none (update.sh
# uses the same default).
DEFAULT_UPSTREAM="https://github.com/tolgakisaogullari/SumelaOS.git"
TAB="$(printf '\t')"
# Git Bash, MSYS2 or Cygwin: git is a native Windows program there (see native_path).
case "$(uname -s 2>/dev/null)" in MINGW*|MSYS*|CYGWIN*) ON_WINDOWS=true ;; *) ON_WINDOWS=false ;; esac
# A hook's environment would point every git call (and every step) at another layout.
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_PREFIX

say()  { printf '%s\n' "$PROG: $*"; }
warn() { printf '%s\n' "$PROG: $*" >&2; }
die()  { warn "$*"; exit 1; }

usage() {
  cat <<'EOF'
usage: sumela-migrate.sh <command> [arguments] [options]
  plan [--scope repo|developer] [--source <clone> [--trust-origin <url>]]   list the pending steps in order
  set <key>=<value>...                               record confirmed values (prefix, base, branch, worktree)
  show <id>                                          print a step, placeholders substituted
  run <id> [--confirmed-by-user]                     run a step's command from {ROOT}
  verify <id>                                        exit 0 only when verify exits 0 and expect holds
  record <id> done|declined|not-applicable           write the ledger entry (done re-runs verify first)
  rollback <id> --confirmed-by-user                  run a step's rollback line; the step is pending again
  status [--scope repo|developer]                    print pending_repo=<n> pending_developer=<n>
  lint [<notes.md>...]                               check notes files (default: the shipped ones)
options: --confirmed-by-user (run, rollback: the user typed the confirmation),
         --trust-origin <url> (plan --source: the user confirmed a clone of <url>, which is not
         the project's upstream), --allow-untagged (maintainer tests only, with
         SUMELA_MIGRATE_ALLOW_UNTAGGED=1)
exit: 0 ok; 1 error; 2 consent required; 3 verify failed; 4 invalid notes
See scripts/sumela-migrations/README.md.
EOF
}

# --- Arguments ------------------------------------------------------------------------------
CMD="${1:-}"
[ $# -gt 0 ] && shift
SCOPE="" SOURCE="" TRUST_ORIGIN="" CONFIRMED=false ALLOW_UNTAGGED=false
ARGS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --scope)  [ $# -ge 2 ] || { warn "--scope needs repo or developer"; exit 1; }; SCOPE="$2"; shift ;;
    --scope=*) SCOPE="${1#--scope=}" ;;
    --source) [ $# -ge 2 ] || { warn "--source needs a directory"; exit 1; }; SOURCE="$2"; shift ;;
    --source=*) SOURCE="${1#--source=}" ;;
    --trust-origin) [ $# -ge 2 ] || { warn "--trust-origin needs the URL the user confirmed"; exit 1; }; TRUST_ORIGIN="$2"; shift ;;
    --trust-origin=*) TRUST_ORIGIN="${1#--trust-origin=}" ;;
    --confirmed-by-user) CONFIRMED=true ;;
    --allow-untagged) ALLOW_UNTAGGED=true ;;
    -h|--help) usage; exit 0 ;;
    --) shift; while [ $# -gt 0 ]; do ARGS+=("$1"); shift; done; break ;;
    -*) warn "unknown option: $1"; usage >&2; exit 1 ;;
    *) ARGS+=("$1") ;;
  esac
  shift
done
case "$SCOPE" in ''|repo|developer) ;; *) warn "--scope must be repo or developer, not '$SCOPE'"; exit 1 ;; esac
if [ -n "$SOURCE" ] && [ "$CMD" != plan ]; then
  warn "only plan takes --source: the other commands read the release clone that plan --source recorded"; exit 1
fi
if [ -n "$TRUST_ORIGIN" ] && { [ "$CMD" != plan ] || [ -z "$SOURCE" ]; }; then
  warn "--trust-origin goes with plan --source <clone>: it names the clone's origin the user confirmed"; exit 1
fi
if [ "$ALLOW_UNTAGGED" = true ] && [ -z "${SUMELA_MIGRATE_ALLOW_UNTAGGED:-}" ]; then
  warn "--allow-untagged is for maintainer tests only: it also takes SUMELA_MIGRATE_ALLOW_UNTAGGED=1 in the environment"; exit 1
fi
NARGS=${#ARGS[@]}
arg() { if [ "$1" -lt "$NARGS" ]; then printf '%s' "${ARGS[$1]}"; fi; }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/sumela-migrate.XXXXXX")" || die "cannot create a temporary directory"
trap 'rm -rf "$WORK"' EXIT
TABLE="$WORK/table.tsv"; : > "$TABLE"

# --- Shared awk functions (the lint, the selection and the read-only gate use them) --------------
AWK_LIB='
function vkey(v,   a) { sub(/-rc\.[0-9]+$/, "", v); split(v, a, "."); return sprintf("%06d.%06d.%06d", a[1] + 0, a[2] + 0, a[3] + 0) }
function base(f,   b) { b = f; sub(/.*\//, "", b); return b }
function dirof(f,   d) { d = f; if (d !~ /\//) return "."; sub(/\/[^\/]*$/, "", d); return d }
# words(s, t): the words of a command line made of plain characters only, in t[1..n]; -1 for
# anything else. A word is a run of [A-Za-z0-9_./:=@%+-] that does not start with @ (PowerShell
# splats @name), or one whole double-quoted string of those characters, spaces and commas (a
# quote never sits inside a word; no empty string). Words are separated by spaces. {SRC},
# {ROOT} and {TARGET} may sit in either. Refused, so bash and PowerShell split the line alike:
# a tab, # (a comment in bash), $, a backtick, ; & | < > ( ) { } outside a placeholder, a single
# quote, a backslash, * ? [ ] ~ !, a comma outside a string (an array in PowerShell), and every
# character outside ASCII (PowerShell reads curly quotes as quotes and en dashes as dashes).
function words(s, t,   n, i, L, c, w, st, pl) {
  n = 0; w = ""; st = 0; L = length(s); i = 1     # st: 0 between words, 1 in a word, 2 in a string, 3 just after one
  while (i <= L) {
    c = substr(s, i, 1)
    if (c == " ") {
      if (st == 2) w = w c
      else { if (st != 0) { t[++n] = w; w = "" }; st = 0 }
      i++; continue
    }
    if (st == 3) return -1
    if (c == "\"") {
      if (st == 0) st = 2
      else if (st == 2) { if (w == "") return -1; st = 3 }
      else return -1
      i++; continue
    }
    if (c == "{") {
      pl = 0
      if (substr(s, i, 5) == "{SRC}") pl = 5
      else if (substr(s, i, 6) == "{ROOT}") pl = 6
      else if (substr(s, i, 8) == "{TARGET}") pl = 8
      if (pl == 0) return -1
      w = w substr(s, i, pl); i += pl
      if (st == 0) st = 1
      continue
    }
    if (index("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_./:=@%+-", c) == 0 && !(st == 2 && c == ",")) return -1
    if (st == 0 && c == "@") return -1
    w = w c; i++
    if (st == 0) st = 1
  }
  if (st == 2) return -1
  if (st != 0) t[++n] = w
  return n
}
function is_script(w, ext) { return w !~ /^-/ && w ~ ("^([{](SRC|ROOT)[}]/)?([A-Za-z0-9_.-]+/)*[A-Za-z0-9_.-]+[.]" ext "$") }
function ro_mode(w) { return (w == "--plan" || w == "--plan-check" || w == "--status" || w == "--check" || w == "--verify-applied") }
# git [-C <dir>] config [--local|--global|--worktree] --get <key>, and nothing else
function git_get(t, n, from,   i) {
  i = from
  if (i <= n && t[i] == "-C") { if (i + 1 > n || t[i + 1] ~ /^-/) return 0; i += 2 }
  if (i > n || t[i] != "config") return 0
  i++
  if (i <= n && (t[i] == "--local" || t[i] == "--global" || t[i] == "--worktree")) i++
  if (i > n || t[i] != "--get") return 0
  return (i + 1 == n && t[n] ~ /^[A-Za-z0-9._-]+$/)
}
# A read-only bash line [RU-M10]: bash <script.sh> [--source <dir>] with exactly one of --plan,
# --plan-check, --status, --check, --verify-applied or --has-baseline <name>; bash
# <path>/validate-structure.sh with no argument; or git config ... --get <key>.
function readonly_cmd(s,   t, n, i, sc) {
  n = words(s, t); if (n < 1) return 0
  if (t[1] == "git") return git_get(t, n, 2)
  if (t[1] != "bash" || n < 2 || !is_script(t[2], "sh")) return 0
  sc = base(t[2])
  if (sc == "validate-structure.sh") return (n == 2)
  i = 3
  if (i <= n && t[i] == "--source") { if (i + 1 > n || t[i + 1] ~ /^-/) return 0; i += 2 }
  if (i > n) return 0
  if (ro_mode(t[i])) return (i == n)
  if (t[i] == "--has-baseline") return (i + 1 == n && t[n] ~ /^[A-Za-z0-9._-]+$/)
  return 0
}
# The PowerShell twin of that shape: powershell|pwsh [-NoProfile] [-NonInteractive] -File
# <script.ps1> [-SourceDir|-Source <dir>] with exactly one of -Plan, -PlanCheck, -Status, -Check,
# -VerifyApplied, -HasBaseline <name> (or their --forms); or git config ... --get <key>.
function readonly_ps(s,   t, n, i, l) {
  n = words(s, t); if (n < 1) return 0
  l = tolower(t[1])
  if (l == "git") return git_get(t, n, 2)
  if (l != "powershell" && l != "pwsh") return 0
  i = 2
  while (i <= n && (tolower(t[i]) == "-noprofile" || tolower(t[i]) == "-noninteractive")) i++
  if (i > n || tolower(t[i]) != "-file") return 0
  i++
  if (i > n || !is_script(t[i], "ps1")) return 0
  i++
  l = tolower(t[i])
  if (i <= n && (l == "-sourcedir" || l == "-source" || t[i] == "--source")) { if (i + 1 > n || t[i + 1] ~ /^-/) return 0; i += 2 }
  if (i > n) return 0
  l = tolower(t[i])
  if (l == "-plan" || l == "-plancheck" || l == "-status" || l == "-check" || l == "-verifyapplied" || ro_mode(t[i])) return (i == n)
  if (l == "-hasbaseline" || t[i] == "--has-baseline") return (i + 1 == n && t[n] ~ /^[A-Za-z0-9._-]+$/)
  return 0
}
# Every {SRC} and {ROOT} sits inside double quotes, in the quoting context it is written in:
# backslash escapes in bash lines, backtick escapes in PowerShell lines (isps); nothing expands
# inside single quotes; $( ... ) opens a new context. An escaped placeholder never expands.
function dq_ok(s, isps,   i, n, c, st, sp, stk) {
  st = 0; n = length(s); sp = 0
  for (i = 1; i <= n; i++) {
    c = substr(s, i, 1)
    if (st == 2) {
      if (c == "\047") st = 0
      else if (substr(s, i, 5) == "{SRC}" || substr(s, i, 6) == "{ROOT}") return 0
      continue
    }
    if ((!isps && c == "\\") || (isps && c == "`")) {
      if (substr(s, i + 1, 5) == "{SRC}" || substr(s, i + 1, 6) == "{ROOT}") return 0
      i++; continue
    }
    if (c == "$" && substr(s, i + 1, 1) == "(") { stk[++sp] = st; st = 0; i++; continue }
    if (c == ")" && st == 0 && sp > 0) { st = stk[sp--]; continue }
    if (c == "\"") { if (isps && st == 1 && substr(s, i + 1, 1) == "\"") { i++; continue }; st = (st == 1) ? 0 : 1; continue }
    if (st == 0 && c == "\047") { st = 2; continue }
    if (substr(s, i, 5) == "{SRC}" || substr(s, i, 6) == "{ROOT}") { if (st != 1) return 0 }
  }
  return 1
}
'

# --- Notes: parse, check, load ---------------------------------------------------------------
# parse_notes <file>... -> rows, file order:
#   B<TAB>file<TAB>line<TAB>block              a ```sumela-step fence
#   S<TAB>file<TAB>line<TAB>block<TAB>key<TAB>value
#   X<TAB>file<TAB>line<TAB>block<TAB>key<TAB>value   a `#@ key: value` line: a key added after v0.20.0,
#                                              whose runner refuses an unknown key but skips a comment
#   E<TAB>file<TAB>line<TAB>message            a malformed line
parse_notes() {
  LC_ALL=C awk '
    FNR == 1 { if (inb) print "E\t" pf "\t" bs "\tunterminated sumela-step block (no closing fence)"; inb = 0; pf = FILENAME }
    { l = $0; sub(/\r$/, "", l) }
    !inb && l ~ /^```sumela-step[ \t]*$/ { inb = 1; blk++; bs = FNR; print "B\t" FILENAME "\t" FNR "\t" blk; next }
    inb && l ~ /^```[ \t]*$/ { inb = 0; next }
    { kind = "S" }
    inb && l ~ /^#@[ \t]/ { kind = "X"; sub(/^#@[ \t]+/, "", l) }
    inb && l ~ /^[ \t]*(#|$)/ { next }
    inb {
      p = index(l, ":")
      if (p == 0) { print "E\t" FILENAME "\t" FNR "\tnot a key: value line: " l; next }
      key = substr(l, 1, p - 1); val = substr(l, p + 1); sub(/^[ \t]+/, "", val); sub(/[ \t]+$/, "", val)
      if (key == "" || key ~ /[ \t]/) { print "E\t" FILENAME "\t" FNR "\tnot a key: value line: " l; next }
      if (index(val, "\t")) { print "E\t" FILENAME "\t" FNR "\ta value holds a tab character (key " key ")"; next }
      print kind "\t" FILENAME "\t" FNR "\t" blk "\t" key "\t" val
    }
    END { if (inb) print "E\t" pf "\t" bs "\tunterminated sumela-step block (no closing fence)" }' "$@"
}

# check_rows <report-list-file> < rows -> "D<TAB>file<TAB>line<TAB>message" defects for the files
# the list names, and "M<TAB>file<TAB>line<TAB>pattern" for each match: pattern to compile. An unknown
# #@ key is a defect in the lint command only: the runner that loads notes ignores one, so notes
# with a key it does not know yet still run (a #@ key must be safe to ignore).
check_rows() {
  MIG_REPORT="$1" MIG_STRICT="$LINT_SCAN_DIR" LC_ALL=C awk "$AWK_LIB"'
    function defect(f, l, m) { if (f in report) print "D\t" f "\t" l "\t" m }
    function ph(s, f, l, k, iscmd, isdev,   rest, name, pre) {
      rest = s
      while (match(rest, /\{[A-Za-z_][A-Za-z0-9_]*\}/)) {
        name = substr(rest, RSTART + 1, RLENGTH - 2)
        pre = (RSTART > 1) ? substr(rest, RSTART - 1, 1) : ""
        rest = substr(rest, RSTART + RLENGTH)
        if (pre == "$") continue
        if (name != "SRC" && name != "ROOT" && name != "TARGET") { defect(f, l, "unknown placeholder {" name "} in " k " (only {SRC}, {ROOT} and {TARGET})"); continue }
        if (isdev && name == "SRC") defect(f, l, "a developer step cannot use {SRC}: a teammate has no release clone")
        if (k == "expect" && name != "TARGET") defect(f, l, "expect cannot use {" name "}")
      }
      if (iscmd && !dq_ok(s, k ~ /\.ps1$/)) defect(f, l, "{SRC} and {ROOT} must sit inside double quotes in " k)
    }
    BEGIN {
      FS = "\t"
      RO_SH = "bash <script.sh> [--source <dir>] with one of --plan, --plan-check, --status, --check, --verify-applied or --has-baseline <name>; bash <path>/validate-structure.sh; or git [-C <dir>] config [--local] --get <key>, in plain words and whole double-quoted strings of [A-Za-z0-9_./:=@%+-]"
      RO_PS = "powershell -NoProfile -File <script.ps1> [-SourceDir <dir>] with one of -Plan, -PlanCheck, -Status, -Check, -VerifyApplied or -HasBaseline <name>; or git [-C <dir>] config [--local] --get <key>, in plain words and whole double-quoted strings of [A-Za-z0-9_./:=@%+-]"
      known = " id title scope when requires consent run run.ps1 verify verify.ps1 expect rollback rollback.ps1 agent ledger until "
      ext = " platform "
      nreq = split("id title scope when consent run verify expect", reqk, " ")
      while ((getline line < ENVIRON["MIG_REPORT"]) > 0) report[line] = 1
    }
    $1 == "E" { defect($2, $3, $4); next }
    $1 == "B" { b = $4; nb++; order[nb] = b; bf[b] = $2; bl[b] = $3; next }
    $1 == "X" && index(ext, " " $5 " ") == 0 {
      if (index(known, " " $5 " ")) defect($2, $3, $5 " is written without #@ (a #@ line is a comment to a v0.20.0 runner)")
      else if (ENVIRON["MIG_STRICT"] == "true") defect($2, $3, "unknown key #@ " $5)
      next
    }
    $1 == "S" || $1 == "X" {
      b = $4; k = $5; v = $6
      if ($1 == "S" && index(ext, " " k " ")) { defect($2, $3, "write " k " as #@ " k ": " v " (a v0.20.0 runner refuses the plain key and skips a # line)"); next }
      if ($1 == "S" && index(known, " " k " ") == 0) { defect($2, $3, "unknown key " k); next }
      if ((b, k) in val) { defect($2, $3, "duplicate key " k " in one step"); next }
      if (v == "") { defect($2, $3, "empty value for " k); next }
      val[b, k] = v; kl[b, k] = $3; keys[b] = keys[b] " " k
      next
    }
    END {
      for (i = 1; i <= nb; i++) {        # pass 1: ids, per directory
        b = order[i]; f = bf[b]; d = dirof(f); id = ((b, "id") in val) ? val[b, "id"] : ""
        if (id == "") continue
        if ((d, id) in owner) { defect(f, kl[b, "id"], "duplicate id " id " (also in " bf[owner[d, id]] ":" bl[owner[d, id]] ")"); dup[b] = 1; continue }
        owner[d, id] = b
      }
      for (i = 1; i <= nb; i++) {        # pass 2: each step
        b = order[i]; f = bf[b]; d = dirof(f); bn = base(f); l = bl[b]
        generic = (bn == "upgrade.md"); fver = bn; sub(/\.md$/, "", fver)
        id = ((b, "id") in val) ? val[b, "id"] : ""
        if (id == "") { defect(f, l, "a step without an id"); continue }
        if (dup[b]) continue
        for (j = 1; j <= nreq; j++) if (!((b, reqk[j]) in val)) defect(f, l, "step " id ": missing " reqk[j] (reqk[j] == "verify" && val[b, "run"] == "-" ? " (a run: - step must name its verify)" : ""))
        if (generic) { if (id !~ /^upgrade-[0-9][0-9]$/) defect(f, kl[b, "id"], "id " id " must be upgrade-<NN> in upgrade.md") }
        else if (substr(id, 1, length(fver) + 1) != fver "-" || substr(id, length(fver) + 2) !~ /^[0-9][0-9]$/) defect(f, kl[b, "id"], "id " id " must be " fver "-<NN> in " bn)
        sc = val[b, "scope"]; wh = val[b, "when"]; co = val[b, "consent"]; r = val[b, "run"]
        if ((b, "scope") in val && sc != "repo" && sc != "developer") defect(f, kl[b, "scope"], "scope must be repo or developer, not " sc)
        if (generic && (b, "scope") in val && sc != "repo") defect(f, kl[b, "scope"], "upgrade.md holds repo steps only")
        if ((b, "when") in val && wh !~ /^(pre-update|update|post-update|finalize|first-session|quiet-window)$/) defect(f, kl[b, "when"], "when must be pre-update, update, post-update, finalize, first-session or quiet-window, not " wh)
        if ((b, "consent") in val && co !~ /^(none|confirm|explicit)$/) defect(f, kl[b, "consent"], "consent must be none, confirm or explicit, not " co)
        if ((b, "ledger") in val && val[b, "ledger"] != "none") defect(f, kl[b, "ledger"], "ledger takes only none (leave it out for a ledger entry)")
        if ((b, "platform") in val) {
          if (val[b, "platform"] != "windows") defect(f, kl[b, "platform"], "platform takes only windows, not " val[b, "platform"])
          if (sc != "developer") defect(f, kl[b, "platform"], "platform is for developer steps only: a repo step lands in the upgrade pull request, whatever runs it")
        }
        if ((b, "until") in val) {
          u = val[b, "until"]
          if (u !~ /^[0-9]+\.[0-9]+\.[0-9]+$/) defect(f, kl[b, "until"], "until must be a version X.Y.Z, not " u)
          else if (!generic && vkey(u) <= vkey(fver)) defect(f, kl[b, "until"], "until " u " is not above " fver ": the step would never be selected")
        }
        if ((b, "expect") in val) {
          e = val[b, "expect"]
          if (e == "exit0" || e == "non-empty" || e == "empty" || e ~ /^equals:/) ;
          else if (e ~ /^match:./) {
            p = substr(e, 7)
            if (p ~ /\[\[:/ || p ~ /\\[A-Za-z0-9]/) defect(f, kl[b, "expect"], "match: uses a POSIX class or a backslash escape; keep to the subset both runners read alike")
            else print "M\t" f "\t" kl[b, "expect"] "\t" p
          } else defect(f, kl[b, "expect"], "expect must be exit0, non-empty, empty, equals:<s> or match:<ERE>, not " e)
        }
        if ((b, "run") in val) {
          if (r != "-" && !((b, "run.ps1") in val) && r !~ /^bash[ \t]/) defect(f, kl[b, "run"], "step " id ": a runnable step needs run.ps1, or a run line that starts with bash (the PowerShell runner sends it to Git Bash)")
          if (r == "-" && !((b, "agent") in val)) defect(f, l, "step " id ": a run: - step needs an agent: instruction")
        }
        # consent: none runs without asking, and so does its verify: every command line it has
        # must be one of the read-only shapes.
        if ((b, "consent") in val && co == "none") {
          if ((b, "run") in val && r != "-" && !readonly_cmd(r)) defect(f, kl[b, "consent"], "step " id ": consent: none needs run: - or a read-only run: " RO_SH)
          if ((b, "run.ps1") in val && !readonly_ps(val[b, "run.ps1"])) defect(f, kl[b, "run.ps1"], "step " id ": consent: none needs a read-only run.ps1 too: " RO_PS)
          if ((b, "verify") in val && !readonly_cmd(val[b, "verify"])) defect(f, kl[b, "verify"], "step " id ": consent: none needs a read-only verify too (it runs without asking): " RO_SH)
          if ((b, "verify.ps1") in val && !readonly_ps(val[b, "verify.ps1"])) defect(f, kl[b, "verify.ps1"], "step " id ": consent: none needs a read-only verify.ps1 too: " RO_PS)
        }
        n = split(substr(keys[b], 2), ks, " ")
        for (j = 1; j <= n; j++) {
          k = ks[j]
          ph(val[b, k], f, kl[b, k], k, k ~ /^(run|verify|rollback)(\.ps1)?$/, sc == "developer")
        }
        if ((b, "requires") in val) {
          m = split(val[b, "requires"], rq, /[ ,]+/)
          for (j = 1; j <= m; j++) {
            q = rq[j]; if (q == "") continue
            if (q == id) { defect(f, kl[b, "requires"], "step " id " requires itself"); continue }
            if (!((d, q) in owner)) { defect(f, kl[b, "requires"], "step " id " requires " q ", which no notes file in " d " defines"); continue }
            if (val[owner[d, q], "scope"] != sc) { defect(f, kl[b, "requires"], "step " id " (" sc ") requires " q " (" val[owner[d, q], "scope"] "): requires stays within one scope"); continue }
            edge[b] = edge[b] " " owner[d, q]
          }
        }
        if (!generic && sc == "repo" && wh == "pre-update" && (" " val[b, "requires"] " ") !~ /[ ,]upgrade-01[ ,]/) defect(f, l, "step " id ": a pre-update repo step needs requires: upgrade-01 (repo steps run in the upgrade worktree it creates)")
      }
      # requires cycles (Kahn): whatever cannot be ordered sits on a cycle
      for (i = 1; i <= nb; i++) { b = order[i]; if (!((b, "id") in val) || dup[b]) continue; live[b] = 1; nl++
        m = split(substr(edge[b], 2), es, " "); indeg[b] = m }
      changed = 1
      while (changed) {
        changed = 0
        for (b in live) if (!placed[b] && indeg[b] == 0) {
          placed[b] = 1; changed = 1
          for (c in live) if (!placed[c]) { m = split(substr(edge[c], 2), es, " "); for (j = 1; j <= m; j++) if (es[j] == b) indeg[c]-- }
        }
      }
      for (b in live) if (!placed[b]) defect(bf[b], bl[b], "step " val[b, "id"] ": requires forms a cycle")
    }'
}

# lint_files <report-files...>: prints defects as file:line: message; returns 4 on any defect.
# Every notes file beside a reported one is read too, so requires resolves across the directory
# (LINT_SCAN_DIR=false: only the files given, as the runner loads exactly the committed ones).
LINT_SCAN_DIR=true
lint_files() {
  local f bn rep="$WORK/report.list" ctx="$WORK/context.list" defects="$WORK/defects" d p n=0
  : > "$rep"; : > "$ctx"; : > "$defects"
  for f in "$@"; do
    case "$f" in */*) ;; *) f="./$f" ;; esac       # the same spelling the directory scan produces
    bn="${f##*/}"
    case "$bn" in
      README.md) say "$f: documentation, not notes (skipped)"; continue ;;
      upgrade.md) ;;
      *.md) if ! printf '%s' "${bn%.md}" | LC_ALL=C grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then
              printf '%s:1: not a notes file name (upgrade.md or <X.Y.Z>.md)\n' "$f" >> "$defects"; continue; fi ;;
      *) printf '%s:1: not a notes file name (upgrade.md or <X.Y.Z>.md)\n' "$f" >> "$defects"; continue ;;
    esac
    [ -f "$f" ] && [ -r "$f" ] || { printf '%s:1: cannot read the file\n' "$f" >> "$defects"; continue; }
    printf '%s\n' "$f" >> "$rep"
    d="$(dirname "$f")"
    [ "$LINT_SCAN_DIR" = true ] && for p in "$d"/upgrade.md "$d"/*.md; do
      [ -f "$p" ] || continue
      case "${p##*/}" in upgrade.md) ;; *) printf '%s' "${p##*/}" | LC_ALL=C grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+\.md$' || continue ;; esac
      p="$d/${p##*/}"
      LC_ALL=C grep -qxF -- "$p" "$ctx" || printf '%s\n' "$p" >> "$ctx"
    done
    LC_ALL=C grep -qxF -- "$f" "$ctx" || printf '%s\n' "$f" >> "$ctx"
  done
  if [ -s "$ctx" ]; then
    local -a files=()
    while IFS= read -r p; do files+=("$p"); done < "$ctx"
    parse_notes "${files[@]}" > "$WORK/rows.tsv"
    check_rows "$rep" < "$WORK/rows.tsv" > "$WORK/checks.tsv"
    while IFS="$TAB" read -r kind f l m; do
      case "$kind" in
        D) printf '%s:%s: %s\n' "$f" "$l" "$m" >> "$defects" ;;
        M) p="$(replace_all "$m" "{TARGET}" '0\.0\.0')"
           printf '' | LC_ALL=C grep -E -- "$p" >/dev/null 2>&1
           [ $? -eq 2 ] && printf '%s:%s: match: %s is not a valid extended regular expression\n' "$f" "$l" "$m" >> "$defects" ;;
      esac
    done < "$WORK/checks.tsv"
  fi
  if [ -s "$defects" ]; then cat "$defects"; return 4; fi
  while IFS= read -r f; do
    n="$(LC_ALL=C awk -F'\t' -v f="$f" '$1 == "B" && $2 == f { c++ } END { print c + 0 }' "$WORK/rows.tsv")"
    if [ "$n" = 1 ]; then say "$f: ok (1 step)"; else say "$f: ok ($n steps)"; fi
  done < "$rep"
  return 0
}

# notes_files <dir> -> "<mode><TAB><blob><TAB><path>" for each notes file committed at the HEAD
# of <dir> (upgrade.md and <X.Y.Z>.md, path relative to <dir>)
notes_files() {
  cgit -C "$1" -c core.quotePath=false ls-tree -r HEAD -- "$NOTES_REL/" 2>/dev/null | tr -d '\r' |
    LC_ALL=C awk -v rel="$NOTES_REL" '{ t = index($0, "\t"); if (t == 0) next; split(substr($0, 1, t - 1), m, " "); p = substr($0, t + 1)
      if (p !~ ("^" rel "/(upgrade|[0-9]+[.][0-9]+[.][0-9]+)[.]md$")) next
      print m[1] "\t" m[3] "\t" p }'
}
map_paths() {  # <from> <to> < text: every <from> becomes <to> (literal strings)
  MIG_FROM="$1" MIG_TO="$2" LC_ALL=C awk '{ f = ENVIRON["MIG_FROM"]; t = ENVIRON["MIG_TO"]; s = $0; out = ""
    while ((i = index(s, f)) > 0) { out = out substr(s, 1, i - 1) t; s = substr(s, i + length(f)) }
    print out s }'
}

# load_set <set: repo|dev> <dir>: validates the notes committed at the HEAD of <dir>, read from
# their blobs (never the working tree), and appends that set's steps (repo: scope repo; dev:
# scope developer) to $TABLE. Returns 0 loaded, 1 the notes differ from HEAD (developer notes)
# or cannot be read, 4 invalid notes (messages on stderr). Rows:
#   M<TAB>set<TAB>id<TAB>origin(generic|version)<TAB>version<TAB>file<TAB>line
#   K<TAB>set<TAB>id<TAB>key<TAB>value
load_set() {
  local set="$1" dir="$2" rel mode blob want rc tmpd shown
  local -a files=()
  tmpd="$WORK/notes-$set"; rm -rf "$tmpd"; mkdir -p "$tmpd" || return 1
  shown="$dir/$NOTES_REL"
  while IFS="$TAB" read -r mode blob rel; do
    [ -n "$rel" ] || continue
    # Only regular files: a committed symlink would point outside HEAD.
    case "$mode" in
      100644|100755) ;;
      *) warn "$rel at the HEAD of $dir is not a regular file (mode $mode: a symlink?): refusing to read steps from it"; return 1 ;;
    esac
    cgit -C "$dir" cat-file blob "$blob" > "$tmpd/${rel##*/}" || { warn "cannot read $rel at the HEAD of $dir"; return 1; }
    files+=("$tmpd/${rel##*/}")
  done <<EOF
$(notes_files "$dir")
EOF
  [ ${#files[@]} -gt 0 ] || return 0
  if [ "$set" = dev ] && ! cgit -C "$dir" diff --quiet --no-ext-diff --no-textconv HEAD -- "$NOTES_REL/"; then
    warn "the notes in $shown/ differ from HEAD: refusing to read steps from them"
    warn "  (restore them with: git -C \"$dir\" checkout HEAD -- $NOTES_REL/)"
    return 1
  fi
  LINT_SCAN_DIR=false lint_files "${files[@]}" > "$WORK/lint.out"; rc=$?
  if [ "$rc" -ne 0 ]; then
    map_paths "$tmpd" "$shown" < "$WORK/lint.out" >&2
    warn "invalid migration notes in $shown/ (at HEAD): nothing runs from them"
    return 4
  fi
  want=developer; [ "$set" = repo ] && want=repo
  parse_notes "${files[@]}" | LC_ALL=C awk -v set="$set" -v want="$want" "$AWK_LIB"'
    BEGIN { FS = "\t" }
    $1 == "B" { b = $4; nb++; order[nb] = b; bf[b] = $2; bl[b] = $3; next }
    $1 == "X" && $5 != "platform" { next }
    $1 == "S" || $1 == "X" { b = $4; n[b]++; k[b, n[b]] = $5; v[b, n[b]] = $6; if ($5 == "id") id[b] = $6; if ($5 == "scope") sc[b] = $6; next }
    END {
      for (i = 1; i <= nb; i++) {
        b = order[i]; if (sc[b] != want) continue
        bn = base(bf[b]); origin = (bn == "upgrade.md") ? "generic" : "version"; ver = bn; sub(/\.md$/, "", ver)
        if (origin == "generic") ver = ""
        print "M\t" set "\t" id[b] "\t" origin "\t" ver "\t" bf[b] "\t" bl[b]
        for (j = 1; j <= n[b]; j++) print "K\t" set "\t" id[b] "\t" k[b, j] "\t" v[b, j]
      }
    }' | map_paths "$tmpd" "$shown" >> "$TABLE"
  return 0
}

field() {  # <id> <key> -> the value, empty when absent
  LC_ALL=C awk -F'\t' -v id="$1" -v k="$2" '$1 == "K" && $3 == id && $4 == k { print $5; exit }' "$TABLE"
}
meta() {  # <id> <column: set|origin|version|file|line> -> the value; exit 1 when the id is unknown
  LC_ALL=C awk -F'\t' -v id="$1" -v c="$2" '
    BEGIN { col["set"] = 2; col["origin"] = 4; col["version"] = 5; col["file"] = 6; col["line"] = 7 }
    $1 == "M" && $3 == id { print $(col[c]); f = 1; exit } END { exit !f }' "$TABLE"
}

# --- Small helpers ---------------------------------------------------------------------------
has_ctrl() {  # <string>: 0 when it holds a control character (a newline or a tab included)
  case "$1" in *$'\n'*) return 0 ;; esac
  printf '%s' "$1" | LC_ALL=C grep -q '[[:cntrl:]]'
}
# cgit: git on the release clone, whose own configuration is not trusted: no fsmonitor hook runs,
# no untracked cache is believed and the stat cache is checked in full (an edit that keeps the
# size and the mtime still shows). Notes blobs are read with cat-file, which runs no filter.
cgit() { git -c core.fsmonitor=false -c core.untrackedCache=false -c core.checkStat=default -c core.trustctime=true -c core.ignoreStat=false "$@"; }
replace_all() {  # <string> <literal needle> <literal replacement>: no pattern or & semantics
  local s="$1" n="$2" r="$3" out=""
  while :; do
    case "$s" in
      *"$n"*) out="$out${s%%"$n"*}$r"; s="${s#*"$n"}" ;;
      *) break ;;
    esac
  done
  printf '%s' "$out$s"
}
subst_cmd() {  # a command value: {SRC} and {ROOT} become environment references, {TARGET} a literal
  local s
  s="$(replace_all "$1" "{SRC}" '${SUMELA_MIGRATE_SRC}')"
  s="$(replace_all "$s" "{ROOT}" '${SUMELA_MIGRATE_ROOT}')"
  replace_all "$s" "{TARGET}" "$STEP_TARGET"
}
subst_ps() {  # a PowerShell command value, as the PowerShell runner runs it
  local s
  s="$(replace_all "$1" "{SRC}" '${env:SUMELA_MIGRATE_SRC}')"
  s="$(replace_all "$s" "{ROOT}" '${env:SUMELA_MIGRATE_ROOT}')"
  replace_all "$s" "{TARGET}" "$STEP_TARGET"
}
subst_expect() {  # an expect value: inside match:, {TARGET} is matched literally (its dots escaped)
  case "$1" in
    match:*) replace_all "$1" "{TARGET}" "$(replace_all "$STEP_TARGET" "." '\.')" ;;
    *) replace_all "$1" "{TARGET}" "$STEP_TARGET" ;;
  esac
}
subst_text() {  # a display value (title, agent): literal paths, for the reader
  local s
  s="$(replace_all "$1" "{SRC}" "$STEP_SRC")"
  s="$(replace_all "$s" "{ROOT}" "$STEP_ROOT")"
  replace_all "$s" "{TARGET}" "$STEP_TARGET"
}
valid_version() { printf '%s' "$1" | LC_ALL=C grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+(-rc\.[0-9]+)?$'; }
vcmp() {  # <a> <b> -> -1, 0 or 1 (an -rc.N suffix is ignored: an RC selects its release's notes)
  LC_ALL=C awk -v a="$1" -v b="$2" "$AWK_LIB"'BEGIN { x = vkey(a); y = vkey(b); print (x < y) ? -1 : ((x > y) ? 1 : 0) }'
}
read_version() {  # <install root> -> its .sumela/VERSION, trimmed
  [ -f "$1/.sumela/VERSION" ] || return 1
  tr -d ' \t\r\n' < "$1/.sumela/VERSION"
}
join_root() { if [ -n "$2" ]; then printf '%s/%s' "${1%/}" "$2"; else printf '%s' "$1"; fi; }
# native_path <path>: on Windows, an absolute POSIX path in the form a native program reads,
# C:/x: cygpath -m when it exists (it knows the mount table: /tmp, /usr, the cygdrive prefix),
# else /x/rest maps to X:/rest. Any other path (C:/x, a relative one), and every path elsewhere,
# is returned as it is. Git Bash converts a POSIX path argument for a native program such as
# git, but not one that holds ' ` * ? [ or ]: git then receives /c/... and cannot open it. So
# every path the runner hands git, records (both twins read the state) or hands a step is native
# on Windows, the form git itself prints.
native_path() {
  local p="$1" d
  if [ "$ON_WINDOWS" != true ]; then printf '%s' "$p"; return 0; fi
  case "$p" in /*) ;; *) printf '%s' "$p"; return 0 ;; esac
  if command -v cygpath >/dev/null 2>&1 && d="$(cygpath -m "$p")" && [ -n "$d" ]; then printf '%s' "$d"; return 0; fi
  case "$p" in
    /[A-Za-z]|/[A-Za-z]/*) d="$(printf '%s' "${p:1:1}" | LC_ALL=C tr 'a-z' 'A-Z')"; p="${p:2}"; printf '%s:%s' "$d" "${p:-/}" ;;
    *) printf '%s' "$p" ;;
  esac
}
utc_now() { date -u +%Y-%m-%dT%H:%M:%SZ; }
# strip_userinfo <url>: never store or print a credential. http(s) URLs lose their whole
# userinfo (it is often a token); other scheme URLs keep the user name and lose the password.
strip_userinfo() {
  printf '%s' "$1" | LC_ALL=C awk '{ u = $0
    if (match(u, /^[A-Za-z][A-Za-z0-9+.-]*:\/\//)) {
      s = substr(u, 1, RLENGTH); r = substr(u, RLENGTH + 1); a = r; sub(/\/.*/, "", a); rest = substr(r, length(a) + 1)
      if (index(a, "@")) {
        ui = a; sub(/@[^@]*$/, "", ui); h = a; sub(/^.*@/, "", h)
        if (tolower(s) ~ /^https?:/) a = h; else { sub(/:.*/, "", ui); a = ui "@" h }
      }
      u = s a rest
    }
    print u }'
}
# local_url_path <url>: exit 0 with the path of a URL that names a local repository (a plain
# path, or a file:// URL, where file:///C:/x gives C:/x), backslashes as slashes; exit 1 for a
# remote URL (another scheme, or an scp-style host:path).
local_url_path() {
  printf '%s' "$1" | LC_ALL=C awk '{ u = $0
    if (match(u, /^[A-Za-z][A-Za-z0-9+.-]*:\/\//)) {
      if (tolower(substr(u, 1, RLENGTH)) != "file://") exit 1
      u = substr(u, RLENGTH + 1)
      if (u ~ /^\/[A-Za-z]:([\/\\]|$)/) u = substr(u, 2)
    } else if (u ~ /^[^\/]+:/ && u !~ /^[A-Za-z]:/) exit 1
    gsub(/\\/, "/", u)
    printf "%s", u }'
}
# url_key <url>: a comparable form of a repository URL: no scheme, no user, the host in lower
# case, an scp-style host:path as host/path, no trailing slash or .git. On Windows a local path
# is compared in its native form, the one git for Windows records as a clone's origin: /c/x,
# c:\x, C:/x, file:///c/x and file:///C:/x are all C:/x (native_path; the drive letter in upper
# case). Nothing else is folded: any other difference still refuses.
url_key() {
  local u="$1" p
  if [ "$ON_WINDOWS" = true ] && p="$(local_url_path "$u")"; then
    u="$(native_path "$p")"
    case "$u" in [abcdefghijklmnopqrstuvwxyz]:*) u="$(printf '%s' "${u%%:*}" | LC_ALL=C tr 'a-z' 'A-Z'):${u#*:}" ;; esac
  fi
  printf '%s' "$u" | LC_ALL=C awk '{ u = $0
    if (match(u, /^[A-Za-z][A-Za-z0-9+.-]*:\/\//)) { u = substr(u, RLENGTH + 1); a = u; sub(/\/.*/, "", a); rest = substr(u, length(a) + 1); sub(/^.*@/, "", a); u = tolower(a) rest }
    else if (u ~ /^[^\/]+:/ && u !~ /^[A-Za-z]:/) { a = u; sub(/:.*/, "", a); rest = substr(u, length(a) + 2); sub(/^.*@/, "", a); u = tolower(a) "/" rest }
    sub(/\/+$/, "", u); sub(/\.git$/, "", u); sub(/\/+$/, "", u)
    print u }'
}
# allowed_protocols: the environment's GIT_ALLOW_PROTOCOL within https, ssh, git and file
# (https:ssh:git when unset or empty); exit 1 when it allows none of them (ext, fd and the like are
# never passed on).
allowed_protocols() {
  local p out="" IFS=:
  if [ -z "${GIT_ALLOW_PROTOCOL:-}" ]; then printf 'https:ssh:git'; return 0; fi
  for p in $GIT_ALLOW_PROTOCOL; do
    case "$p" in https|ssh|git|file) case ":$out:" in *":$p:"*) ;; *) out="${out:+$out:}$p" ;; esac ;; esac
  done
  [ -n "$out" ] || return 1
  printf '%s' "$out"
}
# exact_path <path or URL>: the form two spellings must share to count as the same confirmed local
# path: native (C:/x on Windows), trailing slashes trimmed; nothing else (.git, case) is folded.
exact_path() {
  local p; p="$(native_path "$1")"
  while :; do case "$p" in ?*/) p="${p%/}" ;; *) break ;; esac; done
  printf '%s' "$p"
}
# local_key <path or URL>: the local path it names, in exact_path's form (local_url_path first, so
# /x and file:///x are one path); a remote URL as exact_path leaves it. For saying whether two
# spellings name one repository on disk, never for the exact match a confirmation needs.
local_key() { local p; if p="$(local_url_path "$1")"; then exact_path "$p"; else exact_path "$1"; fi; }
# dq <string>: a bash double-quoted word (\ " $ and backtick escaped), for a command printed to run
dq() { printf '"%s"' "$(printf '%s' "$1" | LC_ALL=C sed -e 's/[\\"$`]/\\&/g')"; }
# head_version <root>: the VERSION committed at the HEAD of <root>'s checkout (CRs and blanks dropped)
head_version() { git -C "$1" show "HEAD:./.sumela/VERSION" 2>/dev/null | tr -d ' \t\r\n'; }
upstream_url() {  # this project's upstream: .sumela/upstream.conf's first line, else the default
  local f="$LOCAL_ROOT/.sumela/upstream.conf" u=""
  # Only the ends are trimmed: a local path may hold spaces (a URL holds none).
  if [ -f "$f" ]; then u="$(LC_ALL=C grep -vE '^[[:space:]]*(#|$)' "$f" | head -1 | tr -d '\r' | LC_ALL=C sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"; fi
  printf '%s' "${u:-$DEFAULT_UPSTREAM}"
}

# --- Where things are --------------------------------------------------------------------------
find_install_root() {
  local d="$PWD" p
  while [ ! -d "$d/.sumela" ]; do p="$(dirname "$d")"; [ "$p" = "$d" ] && return 1; d="$p"; done
  printf '%s\n' "$d"
}
locate() {  # sets LOCAL_ROOT, PREFIX, MAIN_ROOT, STATE_FILE, COMMON
  local top bare
  LOCAL_ROOT="$(find_install_root)" || die "no .sumela/ above $PWD: run this inside a SumelaOS project's checkout"
  LOCAL_ROOT="$(native_path "$LOCAL_ROOT")"
  # git's own message (not redirected) says why it failed; the probe tells a directory git cannot
  # enter from a repository it does not find or refuses.
  if ! COMMON="$(git -C "$LOCAL_ROOT" rev-parse --path-format=absolute --git-common-dir)"; then
    git -C "$LOCAL_ROOT" version >/dev/null 2>&1 ||
      die "git cannot enter $LOCAL_ROOT (git's message is above): the directory is missing, unreadable, or named in a form git cannot open"
    die "$LOCAL_ROOT is not inside a git work tree, or git refuses the repository there (git's message is above)"
  fi
  COMMON="${COMMON%$'\r'}"
  # git before 2.31 does not fail on --path-format: it prints the option back, then a relative path.
  case "$COMMON" in
    *$'\n'*|'') die "git 2.31 or later is required: git rev-parse --path-format=absolute printed '$(printf '%s' "$COMMON" | head -1 | tr -d '\r')' ($(git version 2>&1 | tr -d '\r'))" ;;
    /*|[A-Za-z]:/*) ;;
    *) die "git 2.31 or later is required: git rev-parse --path-format=absolute printed '$COMMON' ($(git version 2>&1 | tr -d '\r'))" ;;
  esac
  PREFIX="$(git -C "$LOCAL_ROOT" rev-parse --show-prefix)" || die "git cannot read $LOCAL_ROOT"
  PREFIX="${PREFIX%$'\r'}"; PREFIX="${PREFIX%/}"
  top="$(git -C "$LOCAL_ROOT" worktree list --porcelain | LC_ALL=C awk '{ sub(/\r$/, "") } NR == 1 && /^worktree / { print substr($0, 10) } NR > 1 && /^$/ { exit } /^bare$/ { print "BARE" }')"
  bare="$(printf '%s\n' "$top" | sed -n '2p')"; top="$(printf '%s\n' "$top" | sed -n '1p')"
  MAIN_ROOT="$LOCAL_ROOT"
  if [ -n "$top" ] && [ "$bare" != BARE ] && [ -d "$(join_root "$top" "$PREFIX")/.sumela" ]; then MAIN_ROOT="$(join_root "$top" "$PREFIX")"; fi
  STATE_FILE="$MAIN_ROOT/.sumela/.upgrade/migrate.state"
}

# --- State (key=value lines in the main checkout) ----------------------------------------------
STATE_KEYS="from target tag commit clone url prefix base branch worktree start procedural"
state_get() {  # <key> -> value (the last line wins); exit 1 when absent
  [ -f "$STATE_FILE" ] || return 1
  LC_ALL=C awk -v k="$1" '{ sub(/\r$/, "") } (p = index($0, "=")) > 1 && substr($0, 1, p - 1) == k { v = substr($0, p + 1); f = 1 } END { if (f) print v; exit !f }' "$STATE_FILE"
}
# state_write <key=value>...: the given pairs replace those keys; every other key is kept. The
# file is rewritten through a temporary file and a rename, then re-read.
state_write() {
  local dir tmp k v pair given
  # One key=value per line: a value with a control character (a newline) could forge a key.
  for pair in "$@"; do has_ctrl "$pair" && die "refusing to record ${pair%%=*}: its value holds a control character (a newline?)"; done
  dir="$(dirname "$STATE_FILE")"
  if [ ! -d "$dir" ]; then
    mkdir -p "$dir" || die "cannot create $dir"
  fi
  # A runtime directory carries its own ignore file, so a v0.19 .gitignore never commits it [RU-M8].
  if [ ! -f "$dir/.gitignore" ]; then
    { printf '*\n' > "$dir/.gitignore.tmp.$$" && mv -f "$dir/.gitignore.tmp.$$" "$dir/.gitignore"; } || die "cannot write $dir/.gitignore"
  fi
  tmp="$dir/.migrate.state.tmp.$$"
  {
    for k in $STATE_KEYS; do
      given=false
      for pair in "$@"; do if [ "${pair%%=*}" = "$k" ]; then given=true; v="${pair#*=}"; fi; done
      if [ "$given" = true ]; then printf '%s=%s\n' "$k" "$v"
      elif v="$(state_get "$k")"; then printf '%s=%s\n' "$k" "$v"
      fi
    done
  } > "$tmp" && mv -f "$tmp" "$STATE_FILE" || { rm -f "$tmp"; die "cannot write $STATE_FILE"; }
  for pair in "$@"; do
    [ "$(state_get "${pair%%=*}")" = "${pair#*=}" ] || die "$STATE_FILE does not hold ${pair%%=*} after the write"
  done
}
state_drop() {  # <key>...: removes those keys
  local k tmp
  [ -f "$STATE_FILE" ] || return 0
  tmp="$(dirname "$STATE_FILE")/.migrate.state.tmp.$$"
  cp "$STATE_FILE" "$tmp" || die "cannot rewrite $STATE_FILE"
  for k in "$@"; do
    LC_ALL=C awk -v k="$k" '{ l = $0; sub(/\r$/, "", l) } !((p = index(l, "=")) > 1 && substr(l, 1, p - 1) == k) { print l }' "$tmp" > "$tmp.2" && mv -f "$tmp.2" "$tmp" ||
      { rm -f "$tmp" "$tmp.2"; die "cannot rewrite $STATE_FILE"; }
  done
  mv -f "$tmp" "$STATE_FILE" || die "cannot rewrite $STATE_FILE"
}
retire_state() {  # <why>: the upgrade is complete; its per-developer state goes
  rm -f "$STATE_FILE" || die "cannot remove $STATE_FILE"
  say "the upgrade to v$TARGET is complete ($1): removed $STATE_FILE"
}
main_at_target() {  # the upgrade is merged in the main checkout: its committed VERSION reached the
                    # target, and not by a commit outside the procedure (stamped_outside)
  local v
  v="$(head_version "$MAIN_ROOT")"
  valid_version "$v" || return 1
  [ "$(vcmp "$v" "$TARGET")" != -1 ] || return 1
  ! stamped_outside "$MAIN_ROOT" "$TARGET" > /dev/null
}

# --- A VERSION commit made outside the procedure ----------------------------------------------------
# upgrade_ledgers_in <root> <commit> <target>: exit 0 when <commit>'s tree holds a ledger of <target>
# (.sumela/migrations-applied/*@<target>) other than upgrade-01's and upgrade-02's. Those two show
# only that a worktree was made and a dry run done, before the apply raises VERSION; the upgrade's
# own commit always carries the later ones (upgrade-03's onward), and a progress commit that swept
# upgrade-01's or upgrade-02's in (git add -A) must not hide a stamp.
upgrade_ledgers_in() {
  git -C "$1" ls-tree --name-only "$2:./.sumela/migrations-applied" 2>/dev/null | tr -d '\r' |
    LC_ALL=C awk -v s="@$3" '$0 == "upgrade-01" s || $0 == "upgrade-02" s { next }
      length($0) > length(s) && substr($0, length($0) - length(s) + 1) == s { f = 1 } END { exit !f }'
}
# stamped_outside <root> <target>: prints "<commit> <from>" and exits 0 when <root>'s committed VERSION
# is <target>, no ledger of <target> is committed but upgrade-01's and upgrade-02's
# (upgrade_ledgers_in: the upgrade's own commit carries the later ones), and the newest commit that
# changed VERSION's value (the last 20 VERSION commits; one that changed only line ends or blanks is
# skipped) raised it from <from>, below <target>, to <target>. Committed data only: a ledger the
# upgrade worktree holds before its commit changes nothing.
stamped_outside() {
  local root="$1" t="$2" v c pc p vc
  v="$(head_version "$root")"
  valid_version "$v" && [ "$(vcmp "$v" "$t")" = 0 ] || return 1
  upgrade_ledgers_in "$root" HEAD "$t" && return 1
  while IFS= read -r c; do
    c="${c%$'\r'}"; [ -n "$c" ] || continue
    vc="$(git -C "$root" show "$c:./.sumela/VERSION" 2>/dev/null | tr -d ' \t\r\n')"
    valid_version "$vc" && [ "$(vcmp "$vc" "$t")" = 0 ] || return 1
    # The first parent, resolved first: no ^ ever sits next to a :path (MSYS2 leaves <sha>:./x alone).
    p=""
    if pc="$(git -C "$root" rev-parse -q --verify "$c^1" 2>/dev/null)"; then
      pc="${pc%$'\r'}"; p="$(git -C "$root" show "$pc:./.sumela/VERSION" 2>/dev/null | tr -d ' \t\r\n')"
    fi
    [ "$p" != "$vc" ] || continue
    if [ -n "$p" ] && valid_version "$p" && [ "$(vcmp "$p" "$t")" = -1 ]; then printf '%s %s\n' "$c" "$p"; return 0; fi
    return 1
  done <<EOF
$(git -C "$root" log --format=%H -n 20 -- .sumela/VERSION 2>/dev/null)
EOF
  return 1
}
# mirror_outside <root> <commit> <path> <out>: the bytes of <path> (install-relative) at <commit>
# before its first marked block (the line holding SUMELA-MIRROR:BEGIN, through the next line
# holding SUMELA-MIRROR:END, as sync-mirrors.sh finds it) into <out>.before, and those after it
# into <out>.after, exactly: CRs, blank lines and the last line end included (head and tail copy
# bytes; awk only numbers the lines). Exit 1 when git cannot show the file or it has no such block.
mirror_outside() {
  local b e
  git -C "$1" show "$2:./$3" > "$4" 2>/dev/null || return 1
  b="$(LC_ALL=C awk 'index($0, "SUMELA-MIRROR:BEGIN") { print NR; exit }' "$4")"
  [ -n "$b" ] || return 1
  e="$(LC_ALL=C awk -v b="$b" 'NR > b && index($0, "SUMELA-MIRROR:END") { print NR; exit }' "$4")"
  [ -n "$e" ] || return 1
  if [ "$b" -gt 1 ]; then head -n "$((b - 1))" "$4" > "$4.before" || return 1; else : > "$4.before" || return 1; fi
  tail -n "+$((e + 1))" "$4" > "$4.after"
}
# unstamp_sort <top> <commit> <from>: of the paths listed in $WORK/unstamp/changed (relative to <top>,
# one a line), which <commit> changed against its first parent, writes those outside SumelaOS to
# $WORK/unstamp/keep. A framework path lies under the install and is tracked in the release clone
# (at HEAD or at v<from>) under .sumela/, scripts/ or docs/second-brain/template/, or is the live
# docs/second-brain/wiki/_SCHEMA.md, or is an IDE mirror of the prompt that <commit> changed only
# within its marked block (the mirrors its .sumela/mirrors.conf lists, one install-relative path a
# line, # comments, as sync-mirrors.sh reads them): it goes back with the prompt it mirrors, so the
# worktree's pre-commit finds no drift. A listed mirror whose change reaches past its block is the
# project's too and stays; those are listed in $WORK/unstamp/mirror-kept, top-relative.
# Only tree listings are read from the clone. It fails closed: when the clone's listing at HEAD
# cannot be read (the clone is missing or unreadable) or any step fails, it prints why and exits 1,
# and nothing is offered, since a project's own path under scripts/ would then pass for SumelaOS's
# and be reverted. A clone without the tag v<from> only lists no path the release retired, which
# then stays as the commit left it.
unstamp_sort() {
  local top="$1" c="$2" from="$3" pc clone root m p d="$WORK/unstamp"
  clone="$(state_get clone 2>/dev/null || true)"
  [ -n "$clone" ] || { printf '%s' "the state records no release clone"; return 1; }
  [ -d "$clone" ] || { printf '%s' "the release clone $clone is missing"; return 1; }
  pc="$(git -C "$top" rev-parse -q --verify "$c^1" 2>/dev/null)" || { printf '%s' "git cannot read the parent of ${c:0:12}"; return 1; }
  pc="${pc%$'\r'}"
  { : > "$d/mirrors" && : > "$d/mirror-kept"; } || { printf '%s' "cannot write $d"; return 1; }
  if ! cgit -C "$clone" ls-tree -r --name-only -z HEAD 2>/dev/null | tr '\000' '\n' > "$d/release" || [ ! -s "$d/release" ]; then
    printf '%s' "git cannot list the files of the release clone $clone"; return 1
  fi
  { cgit -C "$clone" ls-tree -r --name-only -z "refs/tags/v$from" 2>/dev/null || true; } | tr '\000' '\n' >> "$d/release" ||
    { printf '%s' "cannot write $d/release"; return 1; }
  # The mirrors <commit> changed: B (only within the block, both sides have one) or W (past it:
  # the part before the block or the part after it differs by any byte, a line moved across the
  # block, a CR or a blank line included).
  root="$(join_root "$top" "$PREFIX")"
  if git -C "$root" show "$c:./.sumela/mirrors.conf" > "$d/mirrors.conf" 2> /dev/null; then
    # A path as git names it: slashes, no leading ./ (Python on Windows reads either form).
    tr -d '\r' < "$d/mirrors.conf" | LC_ALL=C sed 's/#.*//; s/^[[:space:]]*//; s/[[:space:]]*$//; s#\\#/#g; s#^\(\./\)*##' |
      LC_ALL=C awk 'NF && !s[$0]++' > "$d/mirrors.list" ||
      { printf '%s' "cannot read the mirrors ${c:0:12} lists"; return 1; }
    while IFS= read -r m; do
      if [ -n "$PREFIX" ]; then p="$PREFIX/$m"; else p="$m"; fi
      LC_ALL=C grep -Fxq -- "$p" "$d/changed" || continue
      if mirror_outside "$root" "$pc" "$m" "$d/mo-a" && mirror_outside "$root" "$c" "$m" "$d/mo-b" &&
         cmp -s "$d/mo-a.before" "$d/mo-b.before" && cmp -s "$d/mo-a.after" "$d/mo-b.after"; then
        printf 'B\t%s\n' "$p"
      else printf 'W\t%s\n' "$p"; fi
    done < "$d/mirrors.list" > "$d/mirrors" || { printf '%s' "cannot sort the mirrors ${c:0:12} changed"; return 1; }
  fi
  MIG_PRE="$PREFIX" LC_ALL=C awk -v kf="$d/mirror-kept" '
    BEGIN { pre = ENVIRON["MIG_PRE"]; if (pre != "") pre = pre "/" }
    FILENAME == ARGV[1] { rel[$0] = 1; next }
    FILENAME == ARGV[2] { mir[substr($0, 3)] = substr($0, 1, 1); next }
    { p = $0; sub(/\r$/, "", p); if (p == "") next
      if (mir[p] == "B") next
      if (pre == "" || substr(p, 1, length(pre)) == pre) {
        r = substr(p, length(pre) + 1)
        if (r == "docs/second-brain/wiki/_SCHEMA.md") next
        if (r ~ /^(\.sumela|scripts|docs\/second-brain\/template)\// && (r in rel)) next
      }
      print p
      if (mir[p] == "W") print p > kf }' "$d/release" "$d/mirrors" "$d/changed" > "$d/keep" || { printf '%s' "cannot sort the paths ${c:0:12} changed"; return 1; }
}
# nul_list <list> <file>: the lines of <list> into <file>, NUL-separated (written whole, then moved);
# prints why and exits 1 on failure
nul_list() {
  [ -d "$(dirname "$2")" ] || { printf '%s' "$(dirname "$2") is missing"; return 1; }
  tr '\n' '\000' < "$1" > "$2.tmp.$$" && mv -f "$2.tmp.$$" "$2" || { rm -f "$2.tmp.$$"; printf '%s' "cannot write $2"; return 1; }
}
# write_unstamp_keep <top> <commit> <from>: the paths <commit> changed (against its first parent)
# outside SumelaOS (unstamp_sort), NUL-separated and relative to <top>, split by the worktree's HEAD:
# those it holds into <main checkout>/.sumela/.upgrade/unstamp-keep.txt, restored from HEAD after
# the revert; those it lacks (a later commit deleted or renamed them) into
# .sumela/.upgrade/unstamp-absent.txt, removed after it, as $WORK/unstamp/absent lists them. A
# pathspec git finds in neither HEAD nor the index stops the whole checkout, so the split keeps
# every path the checkout names in HEAD. Prints the keep file when its list is not empty, nothing
# when it is; prints why and exits 1 as unstamp_sort does.
write_unstamp_keep() {
  local top="$1" c="$2" from="$3" pc d="$WORK/unstamp" f="$MAIN_ROOT/.sumela/.upgrade/unstamp-keep.txt" fa="$MAIN_ROOT/.sumela/.upgrade/unstamp-absent.txt"
  pc="$(git -C "$top" rev-parse -q --verify "$c^1" 2>/dev/null)" || { printf '%s' "git cannot read the parent of ${c:0:12}"; return 1; }
  pc="${pc%$'\r'}"
  mkdir -p "$d" || { printf '%s' "cannot create $d"; return 1; }
  git -C "$top" diff --no-renames --name-only -z "$pc" "$c" 2>/dev/null | tr '\000' '\n' > "$d/changed" ||
    { printf '%s' "git cannot list the paths ${c:0:12} changed"; return 1; }
  unstamp_sort "$top" "$c" "$from" || return 1
  git -C "$top" ls-tree -r --full-tree --name-only -z HEAD 2>/dev/null | tr '\000' '\n' > "$d/head" ||
    { printf '%s' "git cannot list the files of the worktree's HEAD"; return 1; }
  LC_ALL=C awk -v pf="$d/present" -v af="$d/absent" 'BEGIN { printf "" > pf; printf "" > af }
    FILENAME == ARGV[1] { h[$0] = 1; next }
    { if ($0 in h) print > pf; else print > af }' "$d/head" "$d/keep" || { printf '%s' "cannot sort the paths to keep"; return 1; }
  rm -f "$fa"
  [ ! -s "$d/absent" ] || nul_list "$d/absent" "$fa" || return 1
  [ -s "$d/present" ] || return 0
  nul_list "$d/present" "$f" || return 1
  printf '%s' "$(native_path "$f")"
}
# reflog_before <root> <commit> <branch> <target>: the commit the upgrade branch was at just before it
# took in <commit> (a rebase or a fast-forward put <commit> on its first-parent line): the newest
# entry of its reflog that does not hold <commit>, printed only when its VERSION is <target> (the
# branch was at the target already). Exit 1 without one (no branch, no reflog, or not at <target>).
reflog_before() {
  local h v
  [ -n "$3" ] || return 1
  while IFS= read -r h; do
    h="${h%$'\r'}"; [ -n "$h" ] || continue
    git -C "$1" merge-base --is-ancestor "$2" "$h" 2>/dev/null && continue
    v="$(git -C "$1" show "$h:./.sumela/VERSION" 2>/dev/null | tr -d ' \t\r\n')"
    valid_version "$v" && [ "$(vcmp "$v" "$4")" = 0 ] || return 1
    printf '%s' "$h"; return 0
  done <<EOF
$(git -C "$1" log -g --format=%H "refs/heads/$3" -- 2>/dev/null)
EOF
  return 1
}
# tree_keys <top> <commit|-> <out>: "<mode> <object><TAB><path>" per file of <commit>'s tree (- or a
# commit git cannot list: none)
tree_keys() {
  if [ "$2" = - ]; then : > "$3"; return 0; fi
  git -C "$1" ls-tree -r --full-tree -z "$2" 2>/dev/null | tr '\000' '\n' |
    LC_ALL=C awk '{ i = index($0, "\t"); if (!i) next; m = substr($0, 1, i - 1); split(m, f, " "); print f[1] " " f[3] "\t" substr($0, i + 1) }' > "$3"
}
# The live _SCHEMA.md, over which an older updater copies its template (these paths are fixed there,
# whatever WIKI_PATH says, as in update.sh)
SCHEMA_LIVE="docs/second-brain/wiki/_SCHEMA.md"
SCHEMA_SRC="docs/second-brain/template/wiki/_SCHEMA.md"
# rel_keys <dir> <commit> <out>: "<object><TAB><path>" per file under the framework directories of
# <commit>'s tree, and the live _SCHEMA.md, relative to <dir> (exit 1 when git cannot list it)
rel_keys() {
  cgit -C "$1" ls-tree -r -z "$2" -- .sumela scripts docs/second-brain/template "$SCHEMA_LIVE" > "$3.z" 2>/dev/null || return 1
  tr '\000' '\n' < "$3.z" | LC_ALL=C awk '{ i = index($0, "\t"); if (!i) next; split(substr($0, 1, i - 1), f, " "); print f[3] "\t" substr($0, i + 1) }' > "$3"
}
# text_id <dir> <object>: the id of that blob's bytes without CRs ("-" stays "-")
text_id() { if [ "$2" = - ]; then printf -- -; else git -C "$1" cat-file blob "$2" 2>/dev/null | tr -d '\r' | git hash-object --stdin; fi; }
# was_template <clone> <id>: some release up to the clone's HEAD shipped that _SCHEMA.md template
was_template() {
  cgit -C "$1" log -m --no-renames --format= --raw --no-abbrev HEAD -- "$SCHEMA_SRC" 2>/dev/null |
    LC_ALL=C awk -v id="$2" '/^:/ && ($3 == id || $4 == id) { f = 1 } END { exit !f }'
}
# stamp_copies <root> <commit> <from> <to>: how <commit>, which raised VERSION from <from> to <to>
# without this procedure, treated each framework file it changed against its first parent (CRs
# aside, VERSION and the ledgers left out), judged by the release clone's v<from> and v<to>: rows
# "<kind><TAB><held><TAB><path>", <path> relative to the install, <held> 1 while HEAD still has the
# commit's copy. Kinds: F, a fork overwritten: the release's v<to> copy went over a file that was
# neither release's; R, a release update: v<from>'s copy became v<to>'s (or was it already);
# ?, anything else (merged, or changed by hand). A v0.20 updater's pass has no F but where the
# user took upstream's copy. The live _SCHEMA.md is judged by the releases' template; one that is an
# earlier release's template is no fork. Exit 1 when the clone, one of the releases or a tree cannot
# be read.
stamp_copies() {
  local root="$1" c="$2" from="$3" to="$4" clone pc r1 d="$WORK/copies" x p s h b0 b1 tp held
  clone="$(state_get clone 2>/dev/null || true)"
  [ -n "$clone" ] && [ -d "$clone" ] || return 1
  pc="$(git -C "$root" rev-parse -q --verify "$c^1" 2>/dev/null)" || return 1
  if [ "$(vcmp "$to" "$TARGET")" = 0 ]; then r1=HEAD; else r1="refs/tags/v$to"; fi
  mkdir -p "$d" || return 1
  rel_keys "$root" "${pc%$'\r'}" "$d/p" && rel_keys "$root" "$c" "$d/s" && rel_keys "$root" HEAD "$d/h" &&
    rel_keys "$clone" "refs/tags/v$from" "$d/b0" && rel_keys "$clone" "$r1" "$d/b1" || return 1
  LC_ALL=C awk -F'\t' -v live="$SCHEMA_LIVE" -v tpl="$SCHEMA_SRC" '
    function k(i, x) { if (i > 3 && x == live) x = tpl; return ((i, x) in o) ? o[i, x] : "-" }
    FNR == 1 { while (FILENAME != ARGV[++n]) ; }
    { x = $0; sub(/^[^\t]*\t/, "", x); o[n, x] = $1; if (n == 1) ord[++m] = x }
    END { for (i = 1; i <= m; i++) { x = ord[i]
      if (x == ".sumela/VERSION" || index(x, ".sumela/migrations-applied/") == 1 || k(2, x) == "-" || k(2, x) == k(1, x)) continue
      print x "\t" k(1, x) "\t" k(2, x) "\t" k(3, x) "\t" k(4, x) "\t" k(5, x) } }' \
    "$d/p" "$d/s" "$d/h" "$d/b0" "$d/b1" > "$d/rows" || return 1
  while IFS="$TAB" read -r x p s h b0 b1; do
    held=0; [ "$h" != "$s" ] || held=1
    if [ "$s" != "$b1" ] && { [ "$b1" = - ] || [ "$(text_id "$root" "$s")" != "$(text_id "$clone" "$b1")" ]; }; then printf '?\t%s\t%s\n' "$held" "$x"; continue; fi
    if [ "$p" = "$b0" ]; then printf 'R\t%s\t%s\n' "$held" "$x"; continue; fi
    tp="$(text_id "$root" "$p")"
    if [ "$tp" = "$(text_id "$clone" "$b0")" ] || [ "$tp" = "$(text_id "$clone" "$b1")" ] ||
       { [ "$x" = "$SCHEMA_LIVE" ] && was_template "$clone" "$tp"; }; then printf 'R\t%s\t%s\n' "$held" "$x"
    else printf 'F\t%s\t%s\n' "$held" "$x"; fi
  done < "$d/rows"
}
# cap_line <file>: its first 8 lines joined by ", ", then "(+<n> more)"
cap_line() { LC_ALL=C awk 'NR <= 8 { printf "%s%s", s, $0; s = ", " } END { if (NR > 8) printf " (+%d more)", NR - 8 }' "$1"; }
# recover_cmd <root> <commit>: the update.sh line that plans bringing back the forks <commit> overwrote
recover_cmd() {
  local pc src
  pc="$(git -C "$1" rev-parse -q --verify "$2^1" 2>/dev/null | tr -d '\r')"
  src="$(state_get clone 2>/dev/null || true)"; { [ -n "$src" ] && [ -d "$src" ]; } || src="<release clone>"
  printf 'bash %s --source %s --recover-forks --from %s' "$(dq "$src/scripts/update.sh")" "$(dq "$src")" "$pc"
}
# lost_forks <root> <commit> <from> <to>: when HEAD of <root> still has the release's copies which
# <commit> put over the project's changed files (stamp_copies' F), their sentence; also when that
# cannot be told (no clone, no such tag there). Exit 1 when there is none.
lost_forks() {
  local d="$WORK/copies" lead
  lead="commit ${2:0:12} raised VERSION from v$3 to v$4 without this procedure (no .sumela/migrations-applied/*@$4)"
  mkdir -p "$d" || return 1
  if ! stamp_copies "$1" "$2" "$3" "$4" > "$d/out"; then
    printf '%s' "$lead, and the release clone cannot tell whether it overwrote files the project had changed (the clone is missing, or lacks the tag v$3 or v$4)."
    return 0
  fi
  LC_ALL=C awk -F'\t' '$1 == "F" && $2 == 1 { print $3 }' "$d/out" > "$d/lost"
  [ -s "$d/lost" ] || return 1
  printf '%s' "$lead, as an older SumelaOS updater does, and put the release's copy over file(s) the project had changed: $(cap_line "$d/lost"). Those changes are only in its parent now."
}
# stamped_below <root>: prints "<commit> <from> <version>" when <root>'s committed VERSION is below
# the target but at v0.20.0 or above, and stamped_outside finds the commit that raised it without
# this procedure: that version's own repo steps never ran. Versions below v0.20.0 never had ledgers.
stamped_below() {
  local v st
  v="$(head_version "$1")"
  valid_version "$v" && [ "$(vcmp "$v" 0.20.0)" != -1 ] && [ "$(vcmp "$v" "$TARGET")" = -1 ] || return 1
  st="$(stamped_outside "$1" "$v")" || return 1
  printf '%s %s\n' "$st" "$v"
}
# below_note <root>: in the upgrade worktree, before upgrade-03 is recorded, the text that has the
# forks such a commit overwrote brought back first; exit 1 when there is none. It holds no step
# back: the user may have chosen the release's copies.
below_note() {
  local st c from v t
  [ ! -f "$1/.sumela/migrations-applied/upgrade-03@$TARGET" ] || return 1
  st="$(stamped_below "$1")" || return 1
  read -r c from v <<EOF
$st
EOF
  t="$(lost_forks "$1" "$c" "$from" "$v")" || return 1
  printf '%s\n' "$t Before upgrade-02, show the user this and, on their yes, plan bringing them back, from $(dq "$1"): $(recover_cmd "$1" "$c"). Show that plan, apply it with the command it prints once they agree (settle what waits with --resolve), commit. If they chose the release's copies then, leave them: no step waits for this."
}
# merged_stamps <root>: for the main checkout once it holds the upgrade: each commit since start that
# raised VERSION to the target from below without a ledger (a teammate's older updater, on the base
# while the upgrade's pull request was open) and whose release copies over the project's changed
# files are still there after the merge, one text each; exit 1 when there is none.
merged_stamps() {
  local root="$1" sc c vc pc p t any=1
  sc="$(state_get start 2>/dev/null)" && [ -n "$sc" ] || return 1
  git -C "$root" merge-base --is-ancestor "$sc" HEAD 2>/dev/null || return 1
  while IFS= read -r c; do
    c="${c%$'\r'}"; [ -n "$c" ] || continue
    vc="$(git -C "$root" show "$c:./.sumela/VERSION" 2>/dev/null | tr -d ' \t\r\n')"
    valid_version "$vc" && [ "$(vcmp "$vc" "$TARGET")" = 0 ] || continue
    pc="$(git -C "$root" rev-parse -q --verify "$c^1" 2>/dev/null)" || continue
    p="$(git -C "$root" show "${pc%$'\r'}:./.sumela/VERSION" 2>/dev/null | tr -d ' \t\r\n')"
    valid_version "$p" && [ "$(vcmp "$p" "$TARGET")" = -1 ] || continue
    upgrade_ledgers_in "$root" "$c" "$TARGET" && continue
    t="$(lost_forks "$root" "$c" "$p" "$TARGET")" || continue
    any=0
    printf '%s\n' "$t It reached the base while the upgrade was under way, and the merge kept its copies. Show the user this and, on their yes, in a new worktree on a branch cut from the base, plan bringing them back: $(recover_cmd "$root" "$c"). Show that plan, apply it with the command it prints once they agree, commit, and open a pull request. If they chose the release's copies, leave them."
  done <<EOF
$(git -C "$root" log --full-history --no-merges --format=%H -n 100 "$sc..HEAD" -- .sumela/VERSION 2>/dev/null)
EOF
  return "$any"
}
# finish_state <why>: retire_state, after what the merge brought in (merged_stamps)
finish_state() {
  local t
  if t="$(merged_stamps "$MAIN_ROOT")"; then warn "ATTENTION: $t"; fi
  retire_state "$1"
}
# canary_ledger <root> <version>: prints "<tag> <commit>" when the committed ledger of upgrade-03 for
# <version> says a release candidate was installed whose commit is not the release's (a canary
# branch merged by mistake); exit 1 otherwise. The release's commit comes from the clone.
canary_ledger() {
  local l t c r
  l="$(git -C "$1" show "HEAD:./.sumela/migrations-applied/upgrade-03@$2" 2>/dev/null | tr -d '\r' | LC_ALL=C sed -n 's/^source: //p' | head -1)"
  t="${l%% *}"; c="${l##* }"
  case "$t" in "v$2-rc."*) ;; *) return 1 ;; esac
  printf '%s' "$c" | LC_ALL=C grep -Eq '^[0-9a-f]{40,64}$' || return 1
  r="$(cgit -C "$CLONE_TOP" rev-parse -q --verify "refs/tags/v$2^{commit}" 2>/dev/null | tr -d '\r')"
  [ -n "$r" ] && [ "$r" != "$c" ] || return 1
  printf '%s %s\n' "$t" "$c"
}
# late_stamp <root> <target>: prints "<commit> <from> <pre|-> <how> <bringer>" when an older updater's
# stamp in the upgrade branch's history since start (a commit that raised VERSION from <from>,
# below <target>, to <target> against its first parent, holds no ledger of <target>
# (upgrade_ledgers_in) and is not the worktree's own (upgrade_commit_unledgered)) gave the branch its
# copy of a SumelaOS path (unstamp_sort; VERSION and the ledgers aside) once the branch was at
# <target>: HEAD holds the stamp's copy, and <bringer>, the newest commit on the branch's
# first-parent line since start that changed the path, is a merge (<how> merge) or the stamp itself
# (rebase: a rebase or a fast-forward put it on that line). Any other newest commit decided the path
# itself (the branch's own VERSION commit installed that copy, or a later commit wrote it). <pre> is
# the branch as it was before it took the copy in: the merge's first parent, or (rebase) the newest
# entry of the branch's reflog without the stamp (reflog_before; - when there is none); its VERSION
# must be <target>. Each such path is then sorted by three copies, the branch's O at <pre>, the
# base's T at the stamp's parent and B at their merge base: O equal to the stamp's copy needs
# nothing; T equal to B (the base had not changed it), or O equal to T, puts O back; O equal to B
# (the upgrade had left it alone) puts T back, the base's own changes before the stamp included;
# otherwise, when git merge-file combines O and T over B cleanly into the stamp's very copy, that
# copy is the branch's own change rebased (the upgrade's own commit rewritten by a rebase), and needs
# nothing; else both sides changed it, and the user combines them. Without <pre> no path can be
# sorted (unknown), but one the stamp only updated from release to release (stamp_copies' R) is left
# out. The newest bringer is taken; paths another one brought wait for a later call.
# A squash merge or a cherry-pick leaves no trace of the stamp in the branch's history: not found.
# Files, relative to the worktree's top: <main checkout>/.sumela/.upgrade/unstamp-restore.txt (O,
# NUL-separated), unstamp-restore-parent.txt (T), $WORK/unstamp/both, $WORK/unstamp/unknown,
# $WORK/unstamp/dirty (O and T paths with uncommitted changes, which the checkout would overwrite),
# $WORK/unstamp/mirror-kept (unstamp_sort). Exit 0 when a path is put back; 3 when only the user can
# decide (both, unknown) and no other stamp has a path to put back; 1 when there is none; 2
# ($WORK/unstamp/why saying why) when SumelaOS's paths cannot be told from the project's. A stamp
# that came in while the branch was below <target> needs none of this: it is the newest VERSION
# commit, which stamped_outside finds and the revert undoes.
late_stamp() {
  local root="$1" t="$2" sc top c xp p vc pre how b x v1 mb br pp="" kf ko kb kt ks why n3="" d="$WORK/unstamp"
  local f="$MAIN_ROOT/.sumela/.upgrade/unstamp-restore.txt" fp="$MAIN_ROOT/.sumela/.upgrade/unstamp-restore-parent.txt"
  sc="$(state_get start 2>/dev/null)" && [ -n "$sc" ] || return 1
  sc="$(git -C "$root" rev-parse -q --verify "$sc^{commit}" 2>/dev/null)" || return 1
  sc="${sc%$'\r'}"
  top="$(git -C "$root" rev-parse --show-toplevel 2>/dev/null | tr -d '\r')"; [ -n "$top" ] || return 1
  top="$(native_path "$top")"
  mkdir -p "$d" || return 1
  br="$(state_get branch 2>/dev/null || true)"
  [ -z "$PREFIX" ] || pp="$PREFIX/"
  git -C "$root" rev-list --first-parent "$sc..HEAD" 2>/dev/null | tr -d '\r' > "$d/l-fp" || return 1
  [ -s "$d/l-fp" ] || return 1
  while IFS= read -r c; do
    c="${c%$'\r'}"; [ -n "$c" ] || continue
    vc="$(git -C "$root" show "$c:./.sumela/VERSION" 2>/dev/null | tr -d ' \t\r\n')"
    valid_version "$vc" && [ "$(vcmp "$vc" "$t")" = 0 ] || continue
    xp="$(git -C "$root" rev-parse -q --verify "$c^1" 2>/dev/null)" || continue
    xp="${xp%$'\r'}"; p="$(git -C "$root" show "$xp:./.sumela/VERSION" 2>/dev/null | tr -d ' \t\r\n')"
    valid_version "$p" && [ "$(vcmp "$p" "$t")" = -1 ] || continue
    upgrade_ledgers_in "$root" "$c" "$t" && continue
    ( upgrade_commit_unledgered "$root" "$c" ) && continue
    # The paths <commit> changed, VERSION and the ledgers aside, whose copy HEAD holds.
    git -C "$top" diff --no-renames --name-only -z "$xp" "$c" 2>/dev/null | tr '\000' '\n' |
      MIG_PP="$pp" LC_ALL=C awk 'BEGIN { pp = ENVIRON["MIG_PP"] }
        $0 != "" && $0 != pp ".sumela/VERSION" && index($0, pp ".sumela/migrations-applied/") != 1' > "$d/l-changed" || continue
    [ -s "$d/l-changed" ] || continue
    tree_keys "$top" "$c" "$d/k-c" && tree_keys "$top" HEAD "$d/k-h" || continue
    LC_ALL=C awk -F'\t' 'FILENAME == ARGV[1] { w[$0] = 1; next }
      { k = $1; sub(/^[^\t]*\t/, ""); if ($0 in w) key[FILENAME, $0] = k }
      END { for (x in w) if (key[ARGV[2], x] == key[ARGV[3], x]) print x }' "$d/l-changed" "$d/k-c" "$d/k-h" | LC_ALL=C sort > "$d/l-held" || continue
    [ -s "$d/l-held" ] || continue
    # The newest commit on the first-parent line since start that changed each of them.
    : > "$d/l-by"
    while IFS= read -r x; do
      b="$(git -C "$top" --literal-pathspecs log --first-parent -n 1 --format=%H "$sc..HEAD" -- "$x" 2>/dev/null | tr -d '\r')"
      [ -z "$b" ] || printf '%s\t%s\n' "$b" "$x" >> "$d/l-by"
    done < "$d/l-held"
    how=""; b=""
    while IFS= read -r x; do
      LC_ALL=C awk -F'\t' -v x="$x" '$1 == x { f = 1 } END { exit !f }' "$d/l-by" || continue
      if [ "$x" = "$c" ]; then how=rebase; b="$x"; break; fi
      if git -C "$root" rev-parse -q --verify "$x^2" > /dev/null 2>&1; then how=merge; b="$x"; break; fi
    done < "$d/l-fp"
    [ -n "$b" ] || continue
    LC_ALL=C awk -F'\t' -v b="$b" '$1 == b { sub(/^[^\t]*\t/, ""); print }' "$d/l-by" > "$d/l-group"
    if [ "$how" = rebase ]; then pre="$(reflog_before "$root" "$c" "$br" "$t")" || pre=-
    else
      pre="$(git -C "$root" rev-parse -q --verify "$b^1" 2>/dev/null)" || continue
      pre="${pre%$'\r'}"
      v1="$(git -C "$root" show "$pre:./.sumela/VERSION" 2>/dev/null | tr -d ' \t\r\n')"
      valid_version "$v1" && [ "$(vcmp "$v1" "$t")" = 0 ] || continue
    fi
    # O, T, both (M: git merge-file decides) or U (no <pre>), per path.
    if [ "$pre" = - ]; then
      # A file the stamp only brought from the release's v<from> copy to the target's held no fork.
      stamp_copies "$root" "$c" "$p" "$t" > "$d/l-copies" || : > "$d/l-copies"
      MIG_PP="$pp" LC_ALL=C awk -F'\t' 'FILENAME == ARGV[1] { if ($1 == "R") r[ENVIRON["MIG_PP"] $3] = 1; next } !($0 in r) { print "U\t" $0 }' \
        "$d/l-copies" "$d/l-group" > "$d/l-sorted"
    else
      mb="$(git -C "$top" merge-base "$pre" "$xp" 2>/dev/null | tr -d '\r' | head -n 1)"
      tree_keys "$top" "$pre" "$d/k-o" && tree_keys "$top" "$xp" "$d/k-t" && tree_keys "$top" "${mb:--}" "$d/k-b" || continue
      LC_ALL=C awk -F'\t' 'FILENAME == ARGV[1] { if (!($0 in w)) { w[$0] = 1; ord[++n] = $0 }; next }
        { k = $1; sub(/^[^\t]*\t/, ""); if ($0 in w) key[FILENAME, $0] = k }
        END { for (i = 1; i <= n; i++) {
                x = ord[i]; s = key[ARGV[2], x]; o = key[ARGV[3], x]; tt = key[ARGV[4], x]; bb = key[ARGV[5], x]
                if (o == s) continue
                if (tt == bb || o == tt) print "O\t" x
                else if (o == bb) print "T\t" x
                else print "M\t" x "\t" o "\t" bb "\t" tt "\t" s } }' \
        "$d/l-group" "$d/k-c" "$d/k-o" "$d/k-t" "$d/k-b" > "$d/l-raw" || continue
      : > "$d/l-sorted"
      while IFS="$TAB" read -r kf x ko kb kt ks; do
        if [ "$kf" != M ]; then printf '%s\t%s\n' "$kf" "$x" >> "$d/l-sorted"; continue; fi
        if merged_into "$top" "$ko" "$kb" "$kt" "$ks"; then continue; fi
        printf 'B\t%s\n' "$x" >> "$d/l-sorted"
      done < "$d/l-raw"
    fi
    [ -s "$d/l-sorted" ] || continue
    cut -f2- "$d/l-sorted" > "$d/changed" || continue
    if ! why="$(unstamp_sort "$top" "$c" "$p")"; then
      printf '%s' "$why" > "$d/why"; printf '%s %s %s %s %s\n' "$c" "$p" "$pre" "$how" "$b"; return 2
    fi
    LC_ALL=C awk -F'\t' -v dd="$d" 'FILENAME == ARGV[1] { k[$0] = 1; next }
      BEGIN { printf "" > (dd "/l-o"); printf "" > (dd "/l-t"); printf "" > (dd "/both"); printf "" > (dd "/unknown") }
      { x = $0; sub(/^[^\t]*\t/, "", x); if (x in k) next
        if ($1 == "O") print x > (dd "/l-o"); else if ($1 == "T") print x > (dd "/l-t")
        else if ($1 == "B") print x > (dd "/both"); else print x > (dd "/unknown") }' "$d/keep" "$d/l-sorted" || continue
    if [ ! -s "$d/l-o" ] && [ ! -s "$d/l-t" ]; then
      # Only the user can decide these: noted, while a later stamp may still have files to put back.
      if [ -z "$n3" ] && { [ -s "$d/both" ] || [ -s "$d/unknown" ]; }; then
        n3="$c $p $pre $how $b"
        for x in both unknown mirror-kept; do cp -f "$d/$x" "$d/n3-$x" || return 1; done
      fi
      continue
    fi
    git -C "$top" diff --name-only --no-renames -z HEAD 2>/dev/null | tr '\000' '\n' > "$d/modified" || continue
    # Uncommitted: changed against HEAD, or not in HEAD but on disk (the checkout would write it).
    cat "$d/l-o" "$d/l-t" | while IFS= read -r x; do
      if LC_ALL=C grep -Fxq -- "$x" "$d/modified" || { [ -e "$top/$x" ] && ! git -C "$top" cat-file -e "HEAD:./$x" 2>/dev/null; }; then
        printf '%s\n' "$x"
      fi
    done > "$d/dirty"
    rm -f "$f" "$fp"
    if [ -s "$d/l-o" ] && ! why="$(nul_list "$d/l-o" "$f")"; then
      printf '%s' "$why" > "$d/why"; printf '%s %s %s %s %s\n' "$c" "$p" "$pre" "$how" "$b"; return 2
    fi
    if [ -s "$d/l-t" ] && ! why="$(nul_list "$d/l-t" "$fp")"; then
      printf '%s' "$why" > "$d/why"; printf '%s %s %s %s %s\n' "$c" "$p" "$pre" "$how" "$b"; return 2
    fi
    printf '%s %s %s %s %s\n' "$c" "$p" "$pre" "$how" "$b"
    return 0
  done <<EOF
$(git -C "$root" log --full-history --format=%H -n 100 "$sc..HEAD" -- .sumela/VERSION 2>/dev/null)
EOF
  [ -n "$n3" ] || return 1
  for x in both unknown mirror-kept; do cp -f "$d/n3-$x" "$d/$x" || return 1; done
  printf '%s\n' "$n3"
  return 3
}
# merged_into <top> <O> <B> <T> <S>: exit 0 when git merge-file combines the regular files O and T
# over B (each "<mode> <object>", from a tree) without a conflict into exactly S's bytes
merged_into() {
  local d="$WORK/unstamp" i k
  for k in "$2" "$3" "$4" "$5"; do case "$k" in 100644\ *|100755\ *) ;; *) return 1 ;; esac; done
  i=0
  for k in "$2" "$3" "$4"; do
    i=$((i + 1)); git -C "$1" cat-file blob "${k#* }" > "$d/mf-$i" 2>/dev/null || return 1
  done
  git merge-file -q "$d/mf-1" "$d/mf-2" "$d/mf-3" > /dev/null 2>&1 || return 1
  [ "$(git -C "$1" hash-object --no-filters -- "$d/mf-1" 2>/dev/null | tr -d '\r')" = "${5#* }" ]
}
# other_refs_hold <root> <commit> <branch>: exit 0 when a ref other than the upgrade branch's own holds
# <commit>: the own ones are refs/heads/<branch>, the branch the worktree has checked out (the same
# branch renamed), refs/remotes/<remote>/<branch> (its push) and refs/stash (a stash's commits sit
# on the branch's).
other_refs_hold() {
  local cur
  cur="$(git -C "$1" symbolic-ref -q HEAD 2>/dev/null | tr -d '\r')"
  git -C "$1" for-each-ref --contains "$2" --format='%(refname)' 2>/dev/null | tr -d '\r' |
    LC_ALL=C awk -v b="$3" -v cur="$cur" '
      $0 == "" || $0 == "refs/stash" || $0 == cur { next }
      b != "" && $0 == "refs/heads/" b { next }
      b != "" && index($0, "refs/remotes/") == 1 && substr($0, length($0) - length(b)) == "/" b { next }
      { f = 1 } END { exit !f }'
}
# upgrade_commit_unledgered <root> <commit>: exit 0 when <commit> is a commit the upgrade worktree
# made without its ledgers (upgrade-07's git add -- .sumela/migrations-applied/ left out, or a
# commit before it): the worktree holds, uncommitted, a ledger of a repo step after upgrade-01 (one
# the gate let record, so the worktree was not stamped then) and upgrade-03's, recorded done (the
# apply: no other step of this procedure raises VERSION, so before it no commit of the procedure
# reaches the target, whatever else says so; UNLEDGERED_MAYBE is then "early" where the commit would
# otherwise hold); <commit> is not in the commit the worktree started from (the state's start, which
# set worktree= records: a stamp the worktree came with is in it); and the upgrade branch's reflog
# lists <commit> as a commit made on it ("commit:", "commit (amend):" or "commit (initial):"). Such a
# commit stays put when the upgrade's pull request is merged into the base. start alone cannot tell
# it from a commit that came into the branch after start otherwise (a merge, a fast-forward or a
# rebase, from the base or from any other ref: an older updater's stamp a teammate committed
# there). While the reflog reaches back to start (an entry at start, or its oldest entry is the
# branch's "branch: Created from"), one it does not list so does not hold, whatever the base holds,
# and UNLEDGERED_MAYBE is then "merged", so the undo text names both readings. Only a reflog that is
# missing (core.logAllRefUpdates=false), expired or truncated (it does not reach back to start)
# leaves it to the refs, read now: <commit> is "merged" when the base holds it or cannot be read, or
# a ref other than the upgrade branch's own holds it (other_refs_hold: origin/main after a
# teammate's push); it holds otherwise. A state without a start (recorded before v0.20.0-rc.2) falls
# back to the recorded base, read now; UNLEDGERED_MAYBE is then "no-start" when only the base held
# <commit>. Without either it does not hold. UNLEDGERED_LATE is true when upgrade-03 is recorded
# done in <root> (whether or not the rest holds).
UNLEDGERED_MAYBE="" UNLEDGERED_LATE=false
upgrade_commit_unledgered() {
  local root="$1" c="$2" base bc sc l rc br late=false
  UNLEDGERED_MAYBE=""; UNLEDGERED_LATE=false
  case "$(LC_ALL=C sed -n 's/^status: //p' "$root/.sumela/migrations-applied/upgrade-03@$TARGET" 2>/dev/null | tr -d '\r' | head -1)" in
    done|"done (pre-satisfied)") late=true; UNLEDGERED_LATE=true ;;
  esac
  for l in "$root/.sumela/migrations-applied/"?*"@$TARGET"; do
    [ -f "$l" ] && [ "${l##*/}" != "upgrade-01@$TARGET" ] && break
    l=""
  done
  [ -n "$l" ] || return 1
  base="$(state_get base 2>/dev/null || true)"
  if sc="$(state_get start 2>/dev/null)" && [ -n "$sc" ]; then
    sc="$(git -C "$root" rev-parse -q --verify "$sc^{commit}" 2>/dev/null)" || return 1
    sc="${sc%$'\r'}"
    git -C "$root" merge-base --is-ancestor "$c" "$sc" 2>/dev/null; rc=$?
    [ "$rc" = 1 ] || return 1
    br="$(state_get branch 2>/dev/null || true)"
    if [ -n "$br" ]; then
      # git log -g lists the newest entry first: the last line read is the oldest entry.
      case "$(git -C "$root" log -g --format='%H%x09%gs' "refs/heads/$br" -- 2>/dev/null | tr -d '\r' |
              LC_ALL=C awk -F'\t' -v c="$c" -v s="$sc" '
                NF < 2 || $1 == "" { next }
                $1 == c && $2 ~ /^commit( \((amend|initial)\))?:/ { own = 1 }
                $1 == s { reach = 1 }
                { last = $2 }
                END { if (own) print "own"; else if (reach || index(last, "branch: Created from ") == 1) print "merged" }')" in
        own) [ "$late" = true ] && return 0
             UNLEDGERED_MAYBE=early; return 1 ;;
        merged) UNLEDGERED_MAYBE=merged; return 1 ;;
      esac
    fi
    if [ -n "$base" ]; then
      if bc="$(git -C "$root" rev-parse -q --verify "$base^{commit}" 2>/dev/null)"; then
        git -C "$root" merge-base --is-ancestor "$c" "${bc%$'\r'}" 2>/dev/null; rc=$?
      else rc=2; fi
      [ "$rc" = 1 ] || { UNLEDGERED_MAYBE=merged; return 1; }
    fi
    if other_refs_hold "$root" "$c" "$br"; then UNLEDGERED_MAYBE=merged; return 1; fi
    [ "$late" = true ] && return 0
    UNLEDGERED_MAYBE=early
    return 1
  fi
  [ -n "$base" ] || return 1
  bc="$(git -C "$root" rev-parse -q --verify "$base^{commit}" 2>/dev/null)" || return 1
  git -C "$root" merge-base --is-ancestor "$c" "${bc%$'\r'}" 2>/dev/null; rc=$?
  [ "$rc" = 0 ] && UNLEDGERED_MAYBE=no-start
  [ "$rc" = 1 ] || return 1
  [ "$late" = true ] && return 0
  UNLEDGERED_MAYBE=early
  return 1
}
# ledgers_tail <selection file>: the last line of the ledgers text. upgrade-07's (push, verify it
# again) when the selection lists no pending repo step but upgrade-07, the commit then being
# upgrade-07's, and every step upgrade-07 requires, directly or through other steps (upgrade-06,
# upgrade-04, upgrade-03, ...), is met as record done counts it: one declined, or recorded
# not-applicable, keeps upgrade-07 from being recorded done, so the text does not send the agent
# to push (a declined step upgrade-07 does not require, such as upgrade-05 without python3, stops
# neither upgrade-07's commit nor its push); else one that fits any step (the selection of set is
# none).
ledgers_tail() {
  if [ -n "${1:-}" ] && [ -f "$1" ] && [ -f "$TABLE" ] &&
     LC_ALL=C awk -F'\t' '
       { sub(/\r$/, "") }
       FILENAME == ARGV[1] { if ($1 == "K" && $2 == "repo" && $4 == "requires") rq[$3] = $5; next }
       $1 == "P" && $2 != "upgrade-07" { bad = 1 }
       $1 == "D" { unmet[$2] = 1 }
       $1 == "X" && $3 == "recorded" && $4 != "done" && $4 != "done (pre-satisfied)" { unmet[$2] = 1 }
       END {
         if (bad) exit 1
         n = 1; q[1] = "upgrade-07"; seen["upgrade-07"] = 1
         for (i = 1; i <= n; i++) {
           m = split(rq[q[i]], r, /[ ,]+/)
           for (j = 1; j <= m; j++) {
             if (r[j] == "" || (r[j] in seen)) continue
             if (r[j] in unmet) exit 1
             seen[r[j]] = 1; q[++n] = r[j]
           }
         }
       }' "$TABLE" "$1"; then
    printf '%s\n' "Then push it as upgrade-07 says, and verify upgrade-07 again."
  else
    printf '%s\n' "Then run the step that waited for it again, and go on with the steps."
  fi
}
# upgrade07_verified <root>: upgrade-07's verify passes in <root> now (the upgrade's commit is made)
upgrade07_verified() {
  [ "$(meta upgrade-07 set 2>/dev/null)" = repo ] || return 1
  ( STEP_SRC="${SRC:-}" STEP_ROOT="$1" STEP_TARGET="$TARGET"; verify_quiet upgrade-07 ) > /dev/null 2>&1
}
# list_line <file>: its lines joined by ", "
list_line() { LC_ALL=C awk '{ printf "%s%s", s, $0; s = ", " }' "$1"; }
# stamp_note <root> [<selection file>]: when <root>'s history holds such a commit, the text that
# has the upgrade worktree undo it (several lines); exit 1 otherwise. $TARGET is the target. When
# the paths to keep cannot be told (write_unstamp_keep fails), the text says why and prints no
# undo: the gate stays closed until a plan or a show with the release clone prints it. When the
# upgrade worktree made the commit without its ledgers, the text has them committed instead, and
# never undoes it; its last line comes from ledgers_tail, and only with upgrade-07's push line does
# that commit's subject say "upgrade to v<target>" (upgrade-07's verify reads it). When that cannot
# be told (UNLEDGERED_MAYBE), the undo text says so and names the other reading, for the user to
# choose: before upgrade-03 is recorded done, recording it (only the apply that ran passes its
# verify); after it, the ledgers commit. A stamp whose copies of SumelaOS files a merge, a rebase or
# a fast-forward brought into the branch once it was at the target (late_stamp) gets the checkouts
# that put the upgrade's copies back, or the base's from before the stamp where the upgrade had left
# a file alone, before the ledgers of the branch's own commit; their push line only once upgrade-07's
# verify already passes (the checkouts' commit does not make the upgrade's). Exit 3 instead of 0 when
# the text only names files for the user to decide (late_stamp's both and unknown): run, verify and
# record do not wait for those. Every pathspec it prints is literal (--literal-pathspecs): a project
# path may hold * ? [.
stamp_note() {
  local root="$1" st="" c="" from="" own=false under=false maybe="" late=false top m="" keep q lead mk="" tail msg msg0 ls rc pre how b xp parts bt="" ut="" n3="" subj tl d="$WORK/unstamp"
  msg="   (if the repository's commit-message rules require another form, keep that form and keep upgrade to v$TARGET in the subject)"
  msg0="   (if the repository's commit-message rules require another form, keep that form)"
  if st="$(stamped_outside "$root" "$TARGET")"; then
    c="${st%% *}"; from="${st#* }"
    if upgrade_commit_unledgered "$root" "$c"; then own=true; fi
    maybe="$UNLEDGERED_MAYBE"; late="$UNLEDGERED_LATE"
    # The branch was at the target, with upgrade-03 recorded, before a rebase put <commit> under it:
    # its own VERSION commit came first, whether <commit> is that one rewritten or a stamp below it.
    # A revert would take the upgrade back: late_stamp puts back what a stamp overwrote, and the
    # ledgers are committed.
    if [ "$own" = false ] && [ "$maybe:$late" = merged:true ] &&
       reflog_before "$root" "$c" "$(state_get branch 2>/dev/null || true)" "$TARGET" > /dev/null; then own=true; under=true; fi
  else st=""; fi
  top="$(git -C "$root" rev-parse --show-toplevel 2>/dev/null | tr -d '\r')"; top="$(native_path "$top")"
  if [ -n "$st" ] && [ "$own" = false ]; then
    git -C "$root" rev-parse -q --verify "$c^2" > /dev/null 2>&1 && m="-m 1 "
    lead="the upgrade worktree's VERSION v$TARGET came from commit ${c:0:12} without this procedure (no .sumela/migrations-applied/*@$TARGET); your forks are as they were in its parent (v$from)."
    case "$maybe:$late" in
      no-start:true) lead="$lead Only the base told that commit from one the upgrade worktree made (the state was recorded before v0.20.0-rc.2 and has no start commit): if the worktree made it and its pull request was merged into the base since, never undo it; commit the ledgers the worktree holds uncommitted instead (git add -- .sumela/migrations-applied/, then a commit)." ;;
      no-start:*) lead="$lead Only the base told that commit from one the upgrade worktree made (the state was recorded before v0.20.0-rc.2 and has no start commit): if the worktree made it after upgrade-03 (the apply) ran, never undo it: record upgrade-03 done (its verify and record go through; only the apply that ran passes that verify), and this note then names the ledgers commit as the other reading." ;;
      merged:true) lead="$lead That commit came into the upgrade branch after the worktree was recorded, and the branch's reflog shows no commit of it made there (a merge, a fast-forward or a rebase brought it, as one of the base or of another branch brings an older updater's commit): if the upgrade worktree made it (a rebase of the upgrade branch rewrote it, or its pull request was merged into the base since), never undo it; commit the ledgers the worktree holds uncommitted instead (git add -- .sumela/migrations-applied/, then a commit)." ;;
      merged:*) lead="$lead That commit came into the upgrade branch after the worktree was recorded, and the branch's reflog shows no commit of it made there (a merge, a fast-forward or a rebase brought it, as one of the base or of another branch brings an older updater's commit): if the upgrade worktree made it after upgrade-03 (the apply) ran (a rebase of the upgrade branch rewrote it), never undo it: record upgrade-03 done (its verify and record go through; only the apply that ran passes that verify), and this note then names the ledgers commit as the other reading." ;;
      early:*) lead="$lead That commit was made on the upgrade branch before this procedure's apply (upgrade-03, the only step that raises VERSION) was recorded done: a squash merge, a cherry-pick -n, an amend of a commit brought in, or an older updater run in the worktree commits an older updater's VERSION that way. If the upgrade worktree made it after upgrade-03 ran and before upgrade-03 was recorded, never undo it: record upgrade-03 done (its verify and record go through; only the apply that ran passes that verify), and this note then names the ledgers commit to make instead." ;;
    esac
    if ! keep="$(write_unstamp_keep "$top" "$c" "$from")"; then
      printf '%s\n' "$lead Its undo keeps the paths that commit changed outside SumelaOS, and only the release clone's file list tells those from SumelaOS's own: $keep. So no undo is printed now (it would revert the project's own changes in that commit)."
      printf '%s\n' "Run plan (it clones the release again when it is missing; any other cause is named above): its note then prints the undo, as show of the next step does. The repo steps after upgrade-01 wait until that undo is committed."
      return 0
    fi
    [ ! -s "$d/mirror-kept" ] || mk="$(list_line "$d/mirror-kept")"
    q="$(dq "$top")"
    printf '%s\n' "$lead Show the user this, and on their yes undo that commit in the worktree as one commit, so the upgrade runs from v$from with your forks:"
    printf '%s\n' "  git -C $q revert ${m}--no-commit -X no-renames $c"
    [ -z "$keep" ] || printf '%s\n' "  git -C $q --literal-pathspecs checkout --no-overlay HEAD --pathspec-from-file=$(dq "$keep") --pathspec-file-nul"
    if [ -s "$d/absent" ]; then
      printf '%s\n' "  git -C $q --literal-pathspecs rm -q -f --ignore-unmatch --pathspec-from-file=$(dq "$(native_path "$MAIN_ROOT/.sumela/.upgrade/unstamp-absent.txt")") --pathspec-file-nul"
      printf '%s\n' "   (the paths that commit changed outside SumelaOS stay as they are; those a later commit deleted or renamed stay gone)"
    elif [ -n "$keep" ]; then
      printf '%s\n' "   (the paths that commit changed outside SumelaOS stay as they are)"
    fi
    printf '%s\n' "  git -C $q commit -m \"Undo ${c:0:12}, an older SumelaOS updater's commit (before upgrading to v$TARGET)\""
    printf '%s\n' "$msg0"
    tail="Run them in order. When the revert stops on a conflict, run the next lines all the same: those that keep the project's paths settle a conflict on them. If the commit then refuses because a conflict is left (a SumelaOS file changed since that commit), show it to the user, resolve it as they choose, git add it, then commit. If a line fails otherwise, stop and show the user what it printed; never commit then."
    [ -z "$mk" ] || tail="$tail The IDE mirror(s) $mk keep that commit's change, which reaches past their marked block: if the commit is refused because they drifted from .sumela/sumela-prompt.md, regenerate them with the worktree's scripts/sync-mirrors.sh (or .ps1), run from $(dq "$root"), git add them, then commit."
    printf '%s\n' "$tail If a v0.20 updater made that commit, the upgrade gives the same files back, and a file your team decided then (upstream's copy over a fork) waits for that decision again. Then go on with upgrade-02."
    return 0
  fi
  ls="$(late_stamp "$root" "$TARGET")"; rc=$?
  if [ "$rc" != 1 ] && [ -n "$ls" ]; then
    read -r c from pre how b <<EOF
$ls
EOF
    xp="$(git -C "$root" rev-parse -q --verify "$c^1" 2>/dev/null | tr -d '\r')"
    q="$(dq "$top")"
    if [ "$how" = merge ]; then lead="the upgrade branch took in commit ${c:0:12} with merge ${b:0:12}, made when the branch was at v$TARGET already"
    elif [ "$pre" = - ]; then lead="the upgrade branch took in commit ${c:0:12} by a rebase or a fast-forward, and its reflog does not show the branch before that"
    else lead="the upgrade branch took in commit ${c:0:12} by a rebase or a fast-forward, made when the branch was at v$TARGET already (its reflog shows it at ${pre:0:12} before)"; fi
    lead="$lead: that commit raised VERSION from v$from to v$TARGET without this procedure (no .sumela/migrations-applied/*@$TARGET), as an older SumelaOS updater's does, and the branch took its copies of SumelaOS files over the upgrade's (your forks among them)"
    if [ "$rc" = 2 ]; then
      printf '%s\n' "$lead. Putting the upgrade's copies back needs the release clone's file list, which alone tells SumelaOS's files from the project's own: $(cat "$d/why" 2>/dev/null). So nothing is printed now (it could put back the project's own changes in that commit)."
      printf '%s\n' "Run plan (it clones the release again when it is missing; any other cause is named above): its note then prints what to run, as show of the next step does. The repo steps after upgrade-01 wait until that is committed."
      return 0
    fi
    [ ! -s "$d/both" ] || bt=" Both the upgrade and the base changed $(list_line "$d/both") before that commit, so no line puts them back: for each, show the user git -C $q --literal-pathspecs diff $c $pre -- <path> (the upgrade's copy against that commit's) and git -C $q --literal-pathspecs diff $c $xp -- <path> (the base's copy before that commit against it), and on their yes combine them as they choose, then commit. If that commit is this upgrade's own, rewritten by a rebase, its copies are the upgrade's: keep them. The steps do not wait for these."
    [ ! -s "$d/unknown" ] || ut=" The runner cannot tell which of $(list_line "$d/unknown") held a fork the upgrade kept (the branch's reflog does not show the branch before that commit): show the user git -C $q show --stat $c, and for each of those files that upgrade-02's plan kept or merged as the project's, on their yes put back its copy from before that commit (git -C $q --literal-pathspecs checkout $xp -- <path>) or combine both, then commit ($(recover_cmd "$root" "$c") plans that for all of them). If that commit is this upgrade's own, rewritten by a rebase, keep its copies. The steps do not wait for these."
    [ ! -s "$d/mirror-kept" ] || mk=" The IDE mirror(s) $(list_line "$d/mirror-kept") keep that commit's change, which reaches past their marked block: if the commit is refused because they drifted from .sumela/sumela-prompt.md, regenerate them with the worktree's scripts/sync-mirrors.sh (or .ps1), run from $(dq "$root"), git add them, then commit."
    if [ "$rc" = 3 ]; then
      # Only the user can decide these: the branch's own commit without its ledgers still waits.
      if [ "$own" = false ]; then printf '%s\n' "$lead.$bt$ut"; return 3; fi
      n3="$lead.$bt$ut"
    else
      keep="$(native_path "$MAIN_ROOT/.sumela/.upgrade/unstamp-restore.txt")"
      parts=""
      [ ! -s "$d/l-o" ] || parts="the upgrade's copies of the files listed in $(dq "$keep") (at ${pre:0:12}, the branch before it took that commit in)"
      if [ -s "$d/l-t" ]; then
        [ -z "$parts" ] || parts="$parts, and "
        parts="${parts}the copies from before that commit of those listed in $(dq "$(native_path "$MAIN_ROOT/.sumela/.upgrade/unstamp-restore-parent.txt")") (at ${xp:0:12}: the upgrade had left them as they were, and the base's own changes to them before that commit stay)"
      fi
      lead="$lead. Put back $parts."
      if [ -s "$d/dirty" ]; then
        printf '%s\n' "$lead Some of them hold uncommitted changes, which putting them back would overwrite: $(list_line "$d/dirty"). Show the user git -C $q status --short, and on their yes commit those changes or set them aside; this note then prints the lines that put the files back. The repo steps after upgrade-01 wait until that is committed."
        return 0
      fi
      printf '%s\n' "$lead Show the user this, and on their yes do it in the worktree as one commit (VERSION, the ledgers and the paths outside SumelaOS stay as committed):"
      [ ! -s "$d/l-o" ] || printf '%s\n' "  git -C $q --literal-pathspecs checkout --no-overlay $pre --pathspec-from-file=$(dq "$keep") --pathspec-file-nul"
      [ ! -s "$d/l-t" ] || printf '%s\n' "  git -C $q --literal-pathspecs checkout --no-overlay $xp --pathspec-from-file=$(dq "$(native_path "$MAIN_ROOT/.sumela/.upgrade/unstamp-restore-parent.txt")") --pathspec-file-nul"
      printf '%s\n' "  git -C $q commit -m \"Put back the upgrade's SumelaOS files over ${c:0:12}, an older SumelaOS updater's commit\""
      printf '%s\n' "$msg0"
      tl="Then run the step that waited for it again, and go on with the steps."
      # The push line only once the upgrade's commit is made and carries every ledger: the commit of
      # these lines then sits on it.
      if [ -z "$(git -C "$root" status --porcelain -- .sumela/migrations-applied 2>/dev/null)" ]; then
        subj="$(ledgers_tail "${2:-}")"
        case "$subj" in "Then push"*) upgrade07_verified "$root" && tl="$subj" ;; esac
      fi
      printf '%s\n' "If a line fails, stop and show the user what it printed; never commit then.$mk$bt$ut $tl"
      return 0
    fi
  fi
  [ "$own" = true ] || return 1
  [ -z "$n3" ] || printf '%s\n' "$n3"
  q="$(dq "$root")"
  tl="$(ledgers_tail "${2:-}")"
  case "$tl" in
    "Then push"*) subj="chore(sumela): ledgers of the upgrade to v$TARGET" ;;
    *) subj="chore(sumela): ledgers of the upgrade steps so far (v$TARGET)"; msg="$msg0" ;;
  esac
  if [ "$under" = true ]; then
    printf '%s\n' "the upgrade branch was at v$TARGET, with upgrade-03 recorded done, before a rebase or a fast-forward put commit ${c:0:12} on it (its reflog shows so), and no ledger of this upgrade (.sumela/migrations-applied/*@$TARGET) is committed. Undo nothing: a revert would take the upgrade back. Show the user git -C $q status --short -- .sumela/migrations-applied, and on their yes commit the ledgers:"
  else
  printf '%s\n' "the upgrade worktree's VERSION v$TARGET came from commit ${c:0:12}, which holds no ledger of this upgrade (.sumela/migrations-applied/*@$TARGET) while the worktree holds them uncommitted: the upgrade worktree made that commit without its ledgers (git add -- .sumela/migrations-applied/ left out), so it is this procedure's own. Never undo it. Show the user git -C $q status --short -- .sumela/migrations-applied, and on their yes commit the ledgers:"
  fi
  printf '%s\n' "  git -C $q add -- .sumela/migrations-applied/"
  printf '%s\n' "  git -C $q commit -m \"$subj\""
  printf '%s\n' "$msg"
  printf '%s\n' "$tl"
}

# --- The release clone -------------------------------------------------------------------------
# clone_tag <clone> <target> -> the annotated release tag at HEAD (v<target> preferred over an
# RC, which counts only at a detached HEAD: checked out on purpose); exit 1 when there is none.
clone_tag() {
  local d="$1" t="$2" head tag pick="" detached=true
  head="$(cgit -C "$d" rev-parse -q --verify "HEAD^{commit}")" || return 1
  head="${head%$'\r'}"
  cgit -C "$d" symbolic-ref -q HEAD > /dev/null 2>&1 && detached=false
  while IFS= read -r tag; do
    tag="${tag%$'\r'}"
    case "$tag" in
      "v$t") ;;
      "v$t-rc."*) [ "$detached" = true ] || continue
                  printf '%s' "${tag#"v$t-rc."}" | LC_ALL=C grep -Eq '^[0-9]+$' || continue ;;
      *) continue ;;
    esac
    [ "$(cgit -C "$d" cat-file -t "refs/tags/$tag" 2>/dev/null | tr -d '\r')" = tag ] || continue
    [ "$(cgit -C "$d" rev-parse -q --verify "refs/tags/$tag^{commit}" | tr -d '\r')" = "$head" ] || continue
    if [ "$tag" = "v$t" ] || [ -z "$pick" ]; then pick="$tag"; fi
  done <<EOF
$(cgit -C "$d" tag --points-at HEAD 2>/dev/null)
EOF
  [ -n "$pick" ] && printf '%s\n' "$pick"
}
# branch_rc_tag <clone> <target> -> "<branch> <tag>": an annotated v<target>-rc.<n> at HEAD while HEAD
# is a branch (a plain clone whose tip carries it); exit 1 otherwise.
branch_rc_tag() {
  local d="$1" t="$2" head tag b
  b="$(cgit -C "$d" symbolic-ref -q --short HEAD 2>/dev/null | tr -d '\r')" || return 1
  [ -n "$b" ] || return 1
  head="$(cgit -C "$d" rev-parse -q --verify "HEAD^{commit}" | tr -d '\r')" || return 1
  while IFS= read -r tag; do
    tag="${tag%$'\r'}"
    case "$tag" in "v$t-rc."*) printf '%s' "${tag#"v$t-rc."}" | LC_ALL=C grep -Eq '^[0-9]+$' || continue ;; *) continue ;; esac
    [ "$(cgit -C "$d" cat-file -t "refs/tags/$tag" 2>/dev/null | tr -d '\r')" = tag ] || continue
    [ "$(cgit -C "$d" rev-parse -q --verify "refs/tags/$tag^{commit}" | tr -d '\r')" = "$head" ] || continue
    printf '%s %s\n' "$b" "$tag"; return 0
  done <<EOF
$(cgit -C "$d" tag --points-at HEAD 2>/dev/null)
EOF
  return 1
}
# shown_url <url>: a URL as it may be printed: without credentials, or "no origin"
shown_url() { if [ -n "$1" ]; then strip_userinfo "$1"; else printf 'no origin'; fi; }
# check_clone <clone> <source|state>: refuses (dies) unless the clone is a clean, tagged checkout
# of the trusted origin. source (plan --source): the origin must be this project's upstream, or
# the URL the user confirmed (--trust-origin), and that URL itself must name HEAD as the tag
# (git ls-remote, run outside the clone so its configuration cannot redirect it). state: the
# origin and HEAD must be the ones plan recorded (offline). Every git call on the clone is cgit.
# Sets CLONE_TOP, CLONE_TARGET, CLONE_TAG, CLONE_HEAD, CLONE_URL (credentials stripped).
check_clone() {
  local d="$1" mode="$2" v dirty hidden origin up trusted peeled rec brc proto lsr rel other cand=false byup=false
  local -a refs
  has_ctrl "$d" && die "refused: the release clone's path holds a control character (a newline?): clone it to a plain path"
  d="$(native_path "$d")"
  [ -d "$d" ] || die "release clone $d does not exist"
  CLONE_TOP="$(cgit -C "$d" rev-parse --show-toplevel 2>/dev/null)" || die "$d is not a git checkout of the release"
  CLONE_TOP="${CLONE_TOP%$'\r'}"
  has_ctrl "$CLONE_TOP" && die "refused: the release clone's path holds a control character (a newline?): clone it to a plain path"
  [ -f "$CLONE_TOP/.sumela/VERSION" ] || die "$CLONE_TOP is not a SumelaOS release clone (.sumela/VERSION missing)"
  v="$(read_version "$CLONE_TOP")"
  valid_version "$v" || die "$CLONE_TOP/.sumela/VERSION holds '$v', not a release version"
  CLONE_TARGET="$v"
  if [ "$(cgit -C "$CLONE_TOP" rev-parse --path-format=absolute --git-common-dir | tr -d '\r')" = "$COMMON" ]; then
    die "the release clone is this repository: run the runner from your project's checkout, with --source <clone>"
  fi
  CLONE_HEAD="$(cgit -C "$CLONE_TOP" rev-parse -q --verify "HEAD^{commit}" | tr -d '\r')"
  [ -n "$CLONE_HEAD" ] || die "$CLONE_TOP has no commit checked out"
  # Every file the steps may run comes from the tag: nothing modified, staged or untracked, and
  # no entry hidden from git status (assume-unchanged, skip-worktree).
  dirty="$(cgit -C "$CLONE_TOP" status --porcelain --untracked-files=normal --ignore-submodules=none)" ||
    die "git cannot read the status of $CLONE_TOP"
  [ -z "$dirty" ] || die "refused: the release clone $CLONE_TOP has local changes (git -C <clone> status): $(printf '%s\n' "$dirty" | head -3 | tr '\n' ' ')"
  hidden="$(cgit -C "$CLONE_TOP" ls-files -v | LC_ALL=C grep -E '^[a-zSM] ' | head -3 | tr '\n' ' ')"
  [ -z "$hidden" ] || die "refused: the release clone $CLONE_TOP hides local changes (assume-unchanged or skip-worktree entries): $hidden"
  if CLONE_TAG="$(clone_tag "$CLONE_TOP" "$v")"; then :
  elif brc="$(branch_rc_tag "$CLONE_TOP" "$v")"; then
    die "refused: $CLONE_TOP is on the branch ${brc%% *}, whose tip carries the release candidate ${brc#* }: a candidate counts only when checked out on purpose: git -C $(dq "$CLONE_TOP") checkout ${brc#* }"
  elif [ "$ALLOW_UNTAGGED" = true ]; then
    CLONE_TAG=""; warn "--allow-untagged: $CLONE_TOP is not at an annotated v$v tag (maintainer tests only)"
  else
    die "refused: $CLONE_TOP is not at an annotated release tag v$v or v$v-rc.<n> (git -C <clone> checkout v$v; git -C <clone> cat-file -t v$v must print tag)"
  fi
  case "$CLONE_TAG" in "v$v-rc."*) cand=true ;; esac
  if [ "$cand" = true ] && [ "$(cgit -C "$CLONE_TOP" rev-parse --is-shallow-repository 2>/dev/null | tr -d '\r')" = true ]; then
    die "refused: $CLONE_TOP is a shallow clone: a release candidate installs only from a full clone (git clone <url> <dir>, no --depth, then git -C <dir> checkout $CLONE_TAG)"
  fi
  origin="$(cgit -C "$CLONE_TOP" config --get remote.origin.url 2>/dev/null | tr -d '\r')" || origin=""
  if [ "$mode" = source ]; then
    up="$(upstream_url)"
    if [ -n "$origin" ] && [ "$(url_key "$origin")" = "$(url_key "$up")" ]; then
      trusted="$up"; byup=true
    elif [ -n "$origin" ] && [ -n "$TRUST_ORIGIN" ] && [ "$(url_key "$origin")" = "$(url_key "$TRUST_ORIGIN")" ]; then
      trusted="$TRUST_ORIGIN"
      warn "--trust-origin: the clone comes from $(shown_url "$origin"), which the user confirmed (this project's upstream is $(shown_url "$up"))"
    elif [ -n "$TRUST_ORIGIN" ]; then
      die "refused: the release clone comes from $(shown_url "$origin"), not from $(shown_url "$TRUST_ORIGIN") as --trust-origin says"
    else
      die "refused: the release clone comes from $(shown_url "$origin"), not from this project's upstream $(shown_url "$up") (.sumela/upstream.conf, else $DEFAULT_UPSTREAM): clone the upstream, or pass --trust-origin <url> once the user confirms that source"
    fi
    if [ -n "$CLONE_TAG" ]; then
      # git's file transport only for a local repository the user confirmed: the exact path the
      # clone's origin records, given as --trust-origin (also when .sumela/upstream.conf names it).
      # The tag check then asks that confirmed path itself: the origin match folds a trailing .git
      # or slash, but /x and /x.git are two repositories on disk. The refusal names the path a
      # confirmation makes the one asked (the origin's); it and the warning say when upstream.conf
      # names another one (another path on disk: file:///x and /x are one).
      proto="$(allowed_protocols)" || die "refused: GIT_ALLOW_PROTOCOL allows none of https, ssh, git, file"
      if local_url_path "$trusted" > /dev/null; then
        if [ -n "$TRUST_ORIGIN" ] && [ "$(exact_path "$origin")" = "$(exact_path "$TRUST_ORIGIN")" ]; then
          [ "$byup" = false ] || [ "$(local_key "$TRUST_ORIGIN")" = "$(local_key "$up")" ] ||
            warn "--trust-origin: the clone comes from $(shown_url "$origin"), which the user confirmed (this project's upstream is $(shown_url "$up"))"
          trusted="$TRUST_ORIGIN"
          case ":$proto:" in *:file:*) ;; *) proto="$proto:file" ;; esac
        else
          other=""
          [ "$byup" = false ] || [ "$(local_key "$up")" = "$(local_key "$origin")" ] ||
            other=" (.sumela/upstream.conf names $(shown_url "$up"), another path on disk)"
          case ":$proto:" in
            *:file:*) ;;
            *) die "refused: $(shown_url "$origin") is a local repository$other: the tag check asks it over git's file transport, which the runner uses only for a path the user confirmed. Show the user this path and, once they confirm it, pass --trust-origin <path>, written exactly as the clone's origin records it (git -C $(dq "$CLONE_TOP") remote get-url origin: $(shown_url "$origin"))" ;;
          esac
        fi
      fi
      # A candidate: the same call asks for the release, which supersedes it.
      refs=("refs/tags/$CLONE_TAG^{}")
      [ "$cand" = false ] || refs+=("refs/tags/v$v" "refs/tags/v$v^{}")
      # Asked of the trusted URL itself, without credentials (git would print them in its own
      # errors), from outside every repository: the clone's url.<x>.insteadOf cannot redirect it.
      # A local path goes to git in its native form (native_path).
      lsr="$(cd "$WORK" && GIT_CEILING_DIRECTORIES="$(dirname "$WORK")" GIT_ALLOW_PROTOCOL="$proto" \
        git ls-remote -- "$(native_path "$(strip_userinfo "$trusted")")" "${refs[@]}" | tr -d '\r')" || {
        if local_url_path "$trusted" > /dev/null; then die "refused: cannot ask $(shown_url "$trusted") for $CLONE_TAG: git ls-remote failed (its message is above)"
        else die "refused: cannot ask $(shown_url "$trusted") for $CLONE_TAG: git ls-remote failed (its message is above); for a remote URL the check needs the network"; fi
      }
      peeled="$(printf '%s\n' "$lsr" | LC_ALL=C awk -v r="refs/tags/$CLONE_TAG^{}" '$2 == r { print $1; exit }')"
      [ "$peeled" = "$CLONE_HEAD" ] || die "refused: $(shown_url "$trusted") says $CLONE_TAG is ${peeled:-absent}, but the clone's HEAD is $CLONE_HEAD"
      if [ "$cand" = true ]; then
        rel="$(printf '%s\n' "$lsr" | LC_ALL=C awk -v a="refs/tags/v$v" -v b="refs/tags/v$v^{}" '$2 == b { p = $1 } $2 == a { l = $1 } END { print (p != "" ? p : l) }')"
        if [ -n "$rel" ] && [ "$rel" != "$CLONE_HEAD" ]; then
          die "refused: $(shown_url "$trusted") has the release v$v (commit ${rel:0:12}), so the candidate $CLONE_TAG is superseded. Check the clone out at the release, then run plan --source again:
  git -C $(dq "$CLONE_TOP") fetch --tags origin
  git -C $(dq "$CLONE_TOP") checkout v$v"
        elif [ -n "$rel" ]; then
          die "refused: $(shown_url "$trusted") has the release v$v on this same commit; the clone lacks its tag. Fetch it, then run plan --source again (the runner then upgrades from the release):
  git -C $(dq "$CLONE_TOP") fetch --tags origin"
        fi
      fi
    fi
  else
    rec="$(state_get url || true)"
    [ "$(url_key "$origin")" = "$(url_key "$rec")" ] || die "refused: the release clone's origin is now $(shown_url "$origin"), not $(shown_url "$rec") as plan --source recorded"
    rec="$(state_get commit || true)"
    [ -z "$rec" ] || [ "$rec" = "$CLONE_HEAD" ] || die "refused: the release clone's HEAD is $CLONE_HEAD, not $rec as plan --source recorded"
  fi
  CLONE_URL="$(strip_userinfo "$origin")"
}
reclone() {  # <path>: the recorded clone is missing; clone the recorded tag again into it
  local d="$1" url tag proto nolocal=""
  proto="$(allowed_protocols)" || die "refused: GIT_ALLOW_PROTOCOL allows none of https, ssh, git, file"
  url="$(state_get url)" || url=""
  if [ -n "$url" ]; then
    # The recorded url is the clone's origin, which plan --source checked: a local one was confirmed
    # (or allowed). It is cloned over git's file transport, never as a local copy.
    if local_url_path "$url" > /dev/null; then
      nolocal=--no-local
      case ":$proto:" in *:file:*) ;; *) proto="$proto:file" ;; esac
    fi
  else
    url="$(upstream_url)"
  fi
  tag="$(state_get tag)" || tag=""; [ -n "$tag" ] || tag="v$(state_get target)"
  say "the release clone $d is missing: cloning $(strip_userinfo "$url") at $tag again"
  GIT_ALLOW_PROTOCOL="$proto" git clone ${nolocal:+"$nolocal"} --branch "$tag" -- "$(native_path "$url")" "$(native_path "$d")" ||
    die "cannot clone $(strip_userinfo "$url") at $tag into $d"
}

# --- Procedural steps (ledger: none) -----------------------------------------------------------------
# They leave no tracked ledger entry; this developer's state records them as <name>:<status> words.
proc_list() { if [ -f "$STATE_FILE" ]; then state_get procedural 2>/dev/null || true; fi; }
proc_status() { local e; for e in $(proc_list); do [ "${e%%:*}" = "$1" ] && printf '%s' "${e#*:}"; done; return 0; }
proc_set() {  # <name> <status|-> : replaces (or with -, removes) the entry
  local e out=""
  for e in $(proc_list); do [ "${e%%:*}" = "$1" ] || out="$out $e"; done
  [ "$2" = - ] || out="$out $1:$2"
  state_write "procedural=${out# }"
}

# --- Selection -----------------------------------------------------------------------------------
# recorded_list <scope> -> "<name><TAB><status>" for each recorded entry: repo -> the ledger files
# in {ROOT} and the procedural entries; developer -> each id's newest log line, unless it is
# rolled-back.
recorded_list() {
  local f st
  if [ "$1" = repo ]; then
    for f in "$RUN_ROOT/.sumela/migrations-applied"/*; do
      [ -f "$f" ] || continue
      st="$(LC_ALL=C sed -n 's/^status: //p' "$f" | tr -d '\r' | head -1)"
      printf '%s\t%s\n' "${f##*/}" "${st:-done}"
    done
    for f in $(proc_list); do printf '%s\t%s\n' "${f%%:*}" "${f#*:}"; done
  elif [ -f "$DEV_LOG" ]; then
    LC_ALL=C awk -F'\t' '{ sub(/\r$/, "") } NF >= 2 { s[$1] = $2 } END { for (i in s) if (s[i] != "rolled-back") print i "\t" s[i] }' "$DEV_LOG"
  fi
  return 0
}
# select_steps <scope> -> "P<TAB>id" rows for the pending steps, in run order, then "D<TAB>id"
# for the declined ones, then "X<TAB>id<TAB>reason<TAB>status" rows (recorded, moot, platform,
# out-of-range, unlisted) for the rest of the scope. platform: a Windows-only developer step elsewhere,
# never counted, whatever its ledger says.
select_steps() {
  local set=dev; [ "$1" = repo ] && set=repo
  recorded_list "$1" > "$WORK/recorded.list"
  MIG_REC="$WORK/recorded.list" LC_ALL=C awk -v set="$set" -v from="${FROM:-0.0.0}" -v target="${TARGET:-0.0.0}" \
      -v installed="${INSTALLED:-0.0.0}" -v withsrc="$WITH_SOURCE" -v win="$ON_WINDOWS" "$AWK_LIB"'
    BEGIN {
      FS = "\t"
      while ((getline line < ENVIRON["MIG_REC"]) > 0) { sub(/\r$/, "", line); t = index(line, "\t"); if (t > 1) rec[substr(line, 1, t - 1)] = substr(line, t + 1) }
      np = split("pre-update update post-update finalize quiet-window first-session", ph, " ")
      for (i = 1; i <= np; i++) rank[ph[i]] = i
    }
    $1 == "M" && $2 == set { n++; ids[n] = $3; origin[$3] = $4; ver[$3] = $5; next }
    $1 == "K" && $2 == set { kv[$3, $4] = $5; next }
    END {
      for (i = 1; i <= n; i++) {
        id = ids[i]; v = (origin[id] == "generic") ? target : ver[id]; u = kv[id, "until"]
        top = (set == "repo") ? target : installed
        if (u != "" && vkey(u) <= vkey(top)) { why[id] = "moot"; continue }
        if (kv[id, "platform"] == "windows" && win != "true") { why[id] = "platform"; continue }
        name = (set == "repo" && origin[id] == "generic") ? id "@" target : id
        st = (name in rec) ? rec[name] : ""
        key[id] = sprintf("%d|%s|%s", rank[kv[id, "when"]], vkey(v), id)
        if (st == "declined") { nd++; dec[nd] = id; continue }          # unfinished work, whatever the range
        if (st != "") { why[id] = "recorded"; stat[id] = st; continue }
        if (set == "repo") {
          if (origin[id] == "version" && !(vkey(from) < vkey(v) && vkey(v) <= vkey(target))) { why[id] = "out-of-range"; continue }
          if (kv[id, "ledger"] == "none" && withsrc != "1") { why[id] = "unlisted"; continue }
        } else if (vkey(v) > vkey(installed)) { why[id] = "out-of-range"; continue }
        m++; pend[m] = id; isp[id] = 1
      }
      for (out = 0; out < m; out++) {
        best = ""
        for (i = 1; i <= m; i++) {
          id = pend[i]; if (done[id]) continue
          ok = 1; c = split(kv[id, "requires"], rq, /[ ,]+/)
          for (j = 1; j <= c; j++) if (rq[j] != "" && (rq[j] in isp) && !done[rq[j]]) { ok = 0; break }
          if (ok && (best == "" || key[id] < key[best])) best = id
        }
        if (best == "") { print "CYCLE"; exit 4 }
        done[best] = 1; print "P\t" best
      }
      for (i = 1; i <= nd; i++) for (j = i + 1; j <= nd; j++) if (key[dec[j]] < key[dec[i]]) { x = dec[i]; dec[i] = dec[j]; dec[j] = x }
      for (i = 1; i <= nd; i++) print "D\t" dec[i]
      for (i = 1; i <= n; i++) if (ids[i] in why) print "X\t" ids[i] "\t" why[ids[i]] "\t" stat[ids[i]]
    }' "$TABLE" || die "the requires of the pending steps form a cycle"
}
count_rows() { LC_ALL=C awk -F'\t' -v k="$1" '$1 == k { c++ } END { print c + 0 }' "$2"; }
ids_of() { LC_ALL=C awk -F'\t' -v k="$1" '$1 == k { printf "%s%s", s, $2; s = " " }' "$2"; }

# --- Context: what a command needs ---------------------------------------------------------------
WITH_SOURCE=0
FROM="" TARGET="" INSTALLED="" SRC="" RUN_ROOT="" DEV_LOG="" HAVE_REPO=false REPO_NOTE=""
REPO_LOADED=false WT_OK=false WT_GONE="" REPO_DONE=""

# setup_dev: the developer scope reads the notes committed at this checkout's HEAD.
# Returns 0, or load_set's 1 or 4 (messages on stderr).
setup_dev() {
  local d
  INSTALLED="$(read_version "$LOCAL_ROOT")" || { warn "$LOCAL_ROOT/.sumela/VERSION is missing"; return 1; }
  valid_version "$INSTALLED" || { warn "$LOCAL_ROOT/.sumela/VERSION holds '$INSTALLED', not a version"; return 1; }
  d="$(sumela_state_dir --root "$LOCAL_ROOT")" || { warn "no per-developer state directory (scripts/lib/sumela-state.sh said why above)"; return 1; }
  DEV_LOG="$d/migrations.log"
  load_set dev "$LOCAL_ROOT"
}

# setup_repo [offline]: the repo scope reads the state and its verified release clone (cloned
# again when missing, unless offline). Returns 1 with REPO_NOTE when there is no upgrade in
# progress, when it is complete (REPO_DONE says why), or (offline) when its clone is unusable.
setup_repo() {
  local offline="${1:-}" clone wt top
  if [ -n "$SOURCE" ]; then            # plan --source: cmd_plan checked the clone and wrote the state
    WITH_SOURCE=1
    TARGET="$CLONE_TARGET"; SRC="$CLONE_TOP"; FROM="$(state_get from)"
  else
    [ -f "$STATE_FILE" ] || { REPO_NOTE="no upgrade in progress (start one with: plan --source <release clone>)"; return 1; }
    TARGET="$(state_get target)" || die "$STATE_FILE has no target: run plan --source <clone> again"
    valid_version "$TARGET" || die "$STATE_FILE holds target '$TARGET', not a version: run plan --source <clone> again"
    FROM="$(state_get from)" || die "$STATE_FILE has no from: run plan --source <clone> again"
    if main_at_target; then
      REPO_DONE="the main checkout is at v$(head_version "$MAIN_ROOT")"
      REPO_NOTE="the upgrade to v$TARGET is complete ($REPO_DONE)"; return 1
    fi
    clone="$(state_get clone)" || die "$STATE_FILE has no clone: run plan --source <clone> again"
    if [ ! -d "$clone" ]; then
      if [ "$offline" = offline ]; then
        REPO_NOTE="an upgrade to v$TARGET is recorded, but its release clone $clone is missing (plan clones it again)"
        return 1
      fi
      reclone "$clone"
    fi
    if [ "$offline" = offline ] && ! ( check_clone "$clone" state ) 2> "$WORK/clone.err"; then
      REPO_NOTE="an upgrade to v$TARGET is recorded, but its release clone $clone is unusable: $(tr '\n' ' ' < "$WORK/clone.err")"
      return 1
    fi
    check_clone "$clone" state
    [ "$CLONE_TARGET" = "$TARGET" ] || die "the release clone $clone now says v$CLONE_TARGET, the state says v$TARGET: run plan --source <clone>"
    SRC="$CLONE_TOP"
  fi
  RUN_ROOT="$MAIN_ROOT"
  if wt="$(state_get worktree)" && [ -n "$wt" ]; then
    top="$(join_root "$wt" "$PREFIX")"
    if [ -d "$top/.sumela" ]; then RUN_ROOT="$top"; WT_OK=true
    else WT_GONE="$wt"; REPO_NOTE="the recorded upgrade worktree $wt no longer exists: repo steps neither run nor roll back without it"
    fi
  fi
  if [ "$REPO_LOADED" != true ]; then
    load_set repo "$SRC"
    case $? in 0) ;; 4) [ "$offline" = offline ] && { REPO_NOTE="the release clone's notes are invalid (see above)"; return 1; }; exit 4 ;; *) exit 1 ;; esac
    REPO_LOADED=true
  fi
  HAVE_REPO=true
  return 0
}

# plan_repo_state: plan --source writes or refreshes the state, once the clone and its notes have
# been verified. Returns 0, or 2 when the install is already at the release.
plan_repo_state() {
  local old_target old_commit old_tag wt v wv st rec_ok=false below=""
  if [ -f "$STATE_FILE" ]; then
    old_target="$(state_get target || true)"; old_commit="$(state_get commit || true)"
    old_tag="$(state_get tag || true)"; wt="$(state_get worktree || true)"
    # A canary never continues under another tag: S2 upgrades from the release on a fresh state.
    case "$old_tag" in
      v*-rc.*)
        if [ "$old_tag" != "$CLONE_TAG" ]; then
          if [ -n "$wt" ] && [ -d "$wt" ]; then
            die "refused: an upgrade to v$old_target from the release candidate $old_tag is in progress in $wt ($STATE_FILE): a canary is discarded before the upgrade from ${CLONE_TAG:-v$CLONE_TARGET}. Once the user agrees, abandon it: rollback upgrade-01 --confirmed-by-user (it removes the worktree and its local branch; a pushed branch: see upgrade-01's agent line), then run plan --source again."
          fi
          say "replacing the state of the earlier upgrade to v$old_target from the release candidate $old_tag"
          rm -f "$STATE_FILE"
        fi ;;
    esac
  fi
  if [ -f "$STATE_FILE" ]; then
    if [ "$old_target" = "$CLONE_TARGET" ] && { [ -z "$old_commit" ] || [ "$old_commit" = "$CLONE_HEAD" ]; }; then
      if [ "$(state_get clone || true)" != "$(native_path "$CLONE_TOP")" ] || [ "$(state_get tag || true)" != "$CLONE_TAG" ]; then
        say "the upgrade to v$CLONE_TARGET continues from $CLONE_TOP${CLONE_TAG:+ ($CLONE_TAG)}"
        state_write "clone=$(native_path "$CLONE_TOP")" "tag=$CLONE_TAG" "commit=$CLONE_HEAD" "url=$CLONE_URL"
      fi
      return 0
    fi
    TARGET="$old_target"
    if valid_version "$old_target" && main_at_target; then
      finish_state "the main checkout is at v$(head_version "$MAIN_ROOT")"
    elif [ -n "$wt" ] && [ -d "$wt" ]; then
      die "an upgrade to v$old_target is in progress in $wt ($STATE_FILE): finish it (plan), or abandon it (rollback upgrade-01 --confirmed-by-user removes its worktree and branch); once its pull request is merged, update the main checkout and run plan --source again"
    else
      say "replacing the state of the earlier upgrade to v$old_target (its worktree is gone)"
      rm -f "$STATE_FILE"
    fi
  fi
  TARGET="$CLONE_TARGET"
  # What is committed: the upgrade runs in a worktree cut from a commit, never from this working tree.
  v="$(head_version "$LOCAL_ROOT")"
  [ -n "$v" ] || die "HEAD has no .sumela/VERSION: commit the install first (the upgrade runs in a worktree cut from a base)"
  valid_version "$v" || die "HEAD's .sumela/VERSION holds '$v', not a version"
  wv="$(read_version "$LOCAL_ROOT" || true)"
  if valid_version "$wv" && [ "$wv" != "$v" ]; then
    if [ "$(sumela_record_get updater_schema "$LOCAL_ROOT/.sumela/.last-update.json" 2>/dev/null)" = 2 ] &&
       [ "$(sumela_record_get version "$LOCAL_ROOT/.sumela/.last-update.json" 2>/dev/null)" = "$wv" ] &&
       [ "$(sumela_record_get partial_upgrade "$LOCAL_ROOT/.sumela/.last-update.json" 2>/dev/null)" != true ]; then rec_ok=true; fi
    # The commands name the install root: the runner may run from a directory below it.
    if [ "$rec_ok" = true ]; then
      warn "this checkout holds an uncommitted update to v$wv (update.sh --apply-plan, not committed): the procedure runs from what is committed, in its own worktree, and does not use it. On the user's yes undo it, from the install root $(dq "$LOCAL_ROOT"), before the merged upgrade is pulled here: bash $(dq "$CLONE_TOP/scripts/update.sh") --source $(dq "$CLONE_TOP") --undo-plan"
    else
      warn "this checkout holds uncommitted SumelaOS writes (.sumela/VERSION says v$wv, HEAD v$v), likely an older updater's: the upgrade runs from what is committed, in its own worktree, and does not use them. They must be gone before the merged upgrade is pulled here: show the user git -C $(dq "$LOCAL_ROOT") status --short -- .sumela scripts docs/second-brain/template, and on their yes run git -C $(dq "$LOCAL_ROOT") stash push --include-untracked -m \"SumelaOS writes before the upgrade to v$CLONE_TARGET (may hold your own changes)\" -- .sumela scripts docs/second-brain/template; never drop that stash without their yes."
    fi
  fi
  case "$(vcmp "$v" "$CLONE_TARGET")" in
    0) if st="$(stamped_outside "$LOCAL_ROOT" "$CLONE_TARGET")"; then
         say "this checkout's VERSION v$v came from commit ${st:0:12} without this procedure (no .sumela/migrations-applied/*@$CLONE_TARGET): the repo steps run from v${st#* }, the version before that commit. If the upgrade worktree's base holds that commit too, the runner has it undone there first, after upgrade-01."
         v="${st#* }"
       else
         if st="$(canary_ledger "$LOCAL_ROOT" "$v")"; then
           warn "ATTENTION: this install came from the release candidate ${st% *} (commit $(printf '%s' "${st#* }" | cut -c1-12)), by its committed ledger, not from the release v$v: a canary branch was merged. Unless it was brought to the release since, tell the user, and on their yes, in a new worktree on a branch cut from the base, plan the release's files: bash $(dq "$CLONE_TOP/scripts/update.sh") --source $(dq "$CLONE_TOP") --plan --force (its Base: line names the candidate), then --apply-plan, commit and open a pull request."
         fi
         say "this install is already at v$v: no repo steps (a teammate runs the developer steps: plan --scope developer)"
         return 2
       fi ;;
    -1) if st="$(canary_ledger "$LOCAL_ROOT" "$v")"; then
          say "this install's v$v came from the release candidate ${st% *}, by its committed ledger (a canary branch was merged): upgrade-02's dry run merges from that candidate's files where the install still has them (its Base: line says which)"
        fi
        below=""
        if st="$(stamped_below "$LOCAL_ROOT")"; then
          below="${st%% *}"; st="${st#* }"
          say "this checkout's VERSION v$v came from commit ${below:0:12} without this procedure (no .sumela/migrations-applied/*@$v), so v$v's own repo steps may not have run: the repo steps run from v${st%% *}, the version before it. Nothing is undone."
          v="${st%% *}"
        fi ;;
    1) die "the release clone (v$CLONE_TARGET) is older than this install (v$v): refusing (a downgrade is update.sh --rollback-to)" ;;
  esac
  state_write "from=$v" "target=$CLONE_TARGET" "tag=$CLONE_TAG" "commit=$CLONE_HEAD" "clone=$(native_path "$CLONE_TOP")" "url=$CLONE_URL"
  say "recorded the upgrade v$v -> v$CLONE_TARGET in $STATE_FILE"
  if [ -n "$below" ] && st="$(lost_forks "$LOCAL_ROOT" "$below" "$v" "$(head_version "$LOCAL_ROOT")")"; then
    warn "ATTENTION: $st After upgrade-01, set (and plan, and show upgrade-02) print the command that brings them back in the upgrade worktree, before upgrade-02."
  fi
}

# --- Resolving one step --------------------------------------------------------------------------
# {TARGET} is the release being installed for a repo step, the installed version for a developer step.
STEP_ID="" STEP_SCOPE="" STEP_SRC="" STEP_ROOT="" STEP_STATE="" STEP_TARGET=""
resolve_step() {  # <id>: loads what the step needs and sets the STEP_* variables
  local id="$1" row devrc=0
  [ -n "$id" ] || die "$CMD needs a step id"
  # A generic step is always a repo step. Any other id is looked up among the developer steps
  # installed here first, so a developer step never needs the release clone; a failure there
  # only matters when the id is not a repo step either.
  case "$id" in
    upgrade-*) ;;
    *) setup_dev 2> "$WORK/dev.err"; devrc=$? ;;
  esac
  if [ "$devrc" -eq 0 ] && [ "$(meta "$id" set 2>/dev/null)" = dev ]; then
    STEP_SCOPE=developer; STEP_SRC=""; STEP_ROOT="$LOCAL_ROOT"; STEP_TARGET="$INSTALLED"
  elif setup_repo && [ "$(meta "$id" set 2>/dev/null)" = repo ]; then
    STEP_SCOPE=repo; STEP_SRC="$SRC"; STEP_ROOT="$RUN_ROOT"; STEP_TARGET="$TARGET"
  else
    [ -s "$WORK/dev.err" ] && cat "$WORK/dev.err" >&2
    [ "$devrc" -ne 0 ] && exit "$devrc"
    if [ -n "$REPO_DONE" ]; then die "$REPO_NOTE: its repo steps neither run nor roll back any more (after the merge, git revert -m 1 <merge> undoes them)"; fi
    if [ "$HAVE_REPO" = true ]; then die "unknown step $id: not in the release clone's notes, nor a developer step installed at $LOCAL_ROOT"; fi
    die "unknown step $id: not a developer step installed at $LOCAL_ROOT, and $REPO_NOTE"
  fi
  STEP_ID="$id"
  select_steps "$STEP_SCOPE" > "$WORK/sel.tsv"
  row="$(LC_ALL=C awk -F'\t' -v id="$id" '$2 == id { print ($1 == "P") ? "pending" : (($1 == "D") ? "declined" : $3); exit }' "$WORK/sel.tsv")"
  STEP_STATE="${row:-unknown}"
}
ledger_name() { if [ "$(meta "$1" origin)" = generic ]; then printf '%s@%s' "$1" "$TARGET"; else printf '%s' "$1"; fi; }
ledger_status() {  # <id> -> the recorded status, empty when none
  local f
  if [ "$STEP_SCOPE" = repo ] && [ "$(field "$1" ledger)" = none ]; then
    proc_status "$(ledger_name "$1")"
  elif [ "$STEP_SCOPE" = repo ]; then
    f="$RUN_ROOT/.sumela/migrations-applied/$(ledger_name "$1")"
    [ -f "$f" ] && LC_ALL=C sed -n 's/^status: //p' "$f" | tr -d '\r' | head -1
  elif [ -f "$DEV_LOG" ]; then
    LC_ALL=C awk -F'\t' -v id="$1" '{ sub(/\r$/, "") } $1 == id { s = $2 } END { if (s != "") print s }' "$DEV_LOG"
  fi
  return 0
}
explain_state() {  # human text for STEP_STATE
  local v
  case "$STEP_STATE" in
    pending) printf 'pending' ;;
    declined) printf 'declined (run it when ready)' ;;
    recorded) printf 'recorded: %s' "$(ledger_status "$STEP_ID")" ;;
    moot) if [ "$STEP_SCOPE" = repo ]; then printf 'moot (until %s; the release is v%s)' "$(field "$STEP_ID" until)" "$TARGET"
          else printf 'moot (until %s; this install is at v%s)' "$(field "$STEP_ID" until)" "$INSTALLED"; fi ;;
    platform) printf 'not for this machine (platform windows: only a Windows checkout needs it)' ;;
    out-of-range)
      v="$(meta "$STEP_ID" version)"
      if [ "$STEP_SCOPE" = repo ]; then printf 'not selected (v%s is not in (v%s, v%s])' "$v" "$FROM" "$TARGET"
      else printf 'not selected (v%s is above the installed v%s)' "$v" "$INSTALLED"; fi ;;
    unlisted) printf 'listed only with --source (ledger: none)' ;;
    *) printf '%s' "$STEP_STATE" ;;
  esac
}
# unmet_requires: the step's requires that are not recorded done, as "<id> (<why>)" words. A
# required step outside this upgrade (moot, or of a version it does not span) counts as met.
unmet_requires() {
  local q row out="" st
  for q in $(field "$STEP_ID" requires | tr ',' ' '); do
    row="$(LC_ALL=C awk -F'\t' -v id="$q" '$2 == id { print $1 "\t" $3 "\t" $4; exit }' "$WORK/sel.tsv")"
    case "$row" in
      P*) out="$out $q (not done yet)" ;;
      D*) out="$out $q (declined)" ;;
      X"$TAB"recorded*) st="${row##*"$TAB"}"; case "$st" in done|"done (pre-satisfied)") ;; *) out="$out $q ($st)" ;; esac ;;
      X"$TAB"unlisted*) [ "$(proc_status "$(ledger_name "$q")")" = done ] || out="$out $q (not done yet)" ;;
    esac
  done
  printf '%s' "${out# }"
}
# need_worktree: repo steps run, record and roll back in the upgrade worktree, never in the main
# checkout, and never after their worktree is gone (after the merge: git revert -m 1 <merge>).
need_worktree() {
  [ "$STEP_SCOPE" = repo ] || return 0
  [ "$WT_OK" = true ] && return 0
  if [ -n "$WT_GONE" ]; then
    die "the recorded upgrade worktree $WT_GONE no longer exists: repo steps neither run, record nor roll back without it (after the merge, git revert -m 1 <merge> undoes the repo steps; to start again, create a worktree and set worktree=<path>)"
  fi
  die "$STEP_ID runs in the upgrade worktree, which upgrade-01 creates: follow upgrade-01's agent: line (set worktree=<path>) first"
}
# gate_stamp <run|verify|done|declined|not-applicable>: a repo step after upgrade-01 waits while the
# upgrade worktree still carries a VERSION commit made outside the procedure (stamp_note): run,
# verify and record refuse until its undo is committed (a text that only names files for the user
# to decide, stamp_note's exit 3, holds nothing back). One exception: while upgrade-03 is not
# recorded done and the doubt is whether the worktree made that commit (UNLEDGERED_MAYBE "early",
# "merged" or "no-start": a commit made after the apply ran, rewritten by a rebase among them),
# upgrade-03's verify and its record done go through. Only the apply that ran passes that verify
# (update.sh --verify-applied reads its record and plan in the worktree), and once it is recorded
# the note names the ledgers commit; its run stays gated, as an apply over a stamp would take the
# overwritten forks for the project's. A rollback is never gated (upgrade-01's abandons the
# upgrade).
gate_stamp() {
  local note st
  [ "$STEP_SCOPE" = repo ] && [ "$STEP_ID" != upgrade-01 ] && [ "$WT_OK" = true ] || return 0
  note="$(stamp_note "$RUN_ROOT" "$WORK/sel.tsv")"
  [ "$?" = 0 ] || return 0
  if [ "$STEP_ID" = upgrade-03 ] && { [ "${1:-}" = verify ] || [ "${1:-}" = done ]; } &&
     st="$(stamped_outside "$RUN_ROOT" "$TARGET")" && ! upgrade_commit_unledgered "$RUN_ROOT" "${st%% *}" &&
     [ "$UNLEDGERED_LATE" = false ]; then
    case "$UNLEDGERED_MAYBE" in early|merged|no-start) return 0 ;; esac
  fi
  die "$STEP_ID cannot run yet: $note"
}

# --- Running commands ----------------------------------------------------------------------------
in_step_env() { SUMELA_MIGRATE_SRC="$STEP_SRC" SUMELA_MIGRATE_ROOT="$STEP_ROOT" "$@"; }
print_env() { printf '  (SUMELA_MIGRATE_SRC=%s SUMELA_MIGRATE_ROOT=%s)\n' "$STEP_SRC" "$STEP_ROOT"; }
# run_line <command>: runs it from {ROOT}; output is never filtered. The step's own shell enters
# {ROOT}: no process of the runner sits in it meanwhile (Windows cannot remove a directory a
# process is in, and upgrade-01's rollback removes {ROOT}).
run_line() {
  in_step_env "${BASH:-bash}" -c 'cd "$SUMELA_MIGRATE_ROOT" || exit 1
'"$1"
}
VERIFY_OUT="" VERIFY_RC=0
# verify_quiet <id>: sets VERIFY_OUT (stdout and stderr, CRs dropped); 0 holds, 3 failed, 4 bad expect
verify_quiet() {
  local cmd exp all
  cmd="$(subst_cmd "$(field "$1" verify)")"; exp="$(subst_expect "$(field "$1" expect)")"
  all="$(run_line "$cmd" 2>&1; printf '\n%s' "$?")"
  VERIFY_RC="${all##*$'\n'}"
  VERIFY_OUT="$(printf '%s' "${all%$'\n'*}" | tr -d '\r')"
  [ "$VERIFY_RC" -eq 0 ] || return 3
  case "$exp" in
    exit0) return 0 ;;
    non-empty) [ -n "$VERIFY_OUT" ] && return 0 ;;
    empty) [ -z "$VERIFY_OUT" ] && return 0 ;;
    equals:*) [ "$VERIFY_OUT" = "${exp#equals:}" ] && return 0 ;;
    match:*) printf '%s\n' "$VERIFY_OUT" | LC_ALL=C grep -Eq -- "${exp#match:}" && return 0 ;;
    *) return 4 ;;
  esac
  return 3
}
# verify_step <id>: prints the command, its output and the verdict; 0, 3 or 4
verify_step() {
  local rc exp
  exp="$(subst_expect "$(field "$1" expect)")"
  say "verify $1 in $STEP_ROOT"
  printf '  $ %s\n' "$(subst_cmd "$(field "$1" verify)")"
  verify_quiet "$1"; rc=$?
  [ -n "$VERIFY_OUT" ] && printf '%s\n' "$VERIFY_OUT"
  case "$rc" in
    0) say "verify $1: ok (expect $exp)" ;;
    4) warn "verify $1: expect '$exp' is not a valid form" ;;
    *) if [ "${VERIFY_RC:-1}" -ne 0 ]; then warn "verify $1: FAILED (the verify command exited $VERIFY_RC)"
       else warn "verify $1: FAILED (expected $exp; the output is above)"; fi ;;
  esac
  return "$rc"
}

# --- Ledgers -------------------------------------------------------------------------------------
# write_ledger <id> <status>: repo -> {ROOT}/.sumela/migrations-applied/<name> plus provenance;
# developer -> one log line. Each write is re-read.
write_ledger() {
  local id="$1" status="$2" name dir f at src_tag src_commit
  at="$(utc_now)"
  if [ "$STEP_SCOPE" = repo ]; then
    if [ "$(field "$id" ledger)" = none ]; then
      # A procedural step leaves no tracked entry; this developer's state remembers it.
      proc_set "$(ledger_name "$id")" "$status"
      [ "$(ledger_status "$id")" = "$status" ] || die "$STATE_FILE does not hold $id $status after the write"
      say "recorded $id $status in $STATE_FILE (ledger: none: no tracked entry)"
      return 0
    fi
    name="$(ledger_name "$id")"; dir="$RUN_ROOT/.sumela/migrations-applied"; f="$dir/$name"
    mkdir -p "$dir" || die "cannot create $dir"
    src_tag="$(state_get tag 2>/dev/null || true)"; src_commit="$(state_get commit 2>/dev/null || true)"
    printf 'status: %s\nat: %s\nversion: %s\nsource: %s %s\n' "$status" "$at" "$TARGET" "${src_tag:--}" "${src_commit:--}" > "$f.tmp.$$" && mv -f "$f.tmp.$$" "$f" ||
      { rm -f "$f.tmp.$$"; die "cannot write $f"; }
    [ "$(ledger_status "$id")" = "$status" ] || die "$f does not hold status $status after the write"
    sumela_record_add_files --record "$RUN_ROOT/.sumela/.last-update.json" ".sumela/migrations-applied/$name" ||
      die "recorded $f, but the provenance record $RUN_ROOT/.sumela/.last-update.json was not updated (see above)"
    say "recorded $id $status in $f (added to the provenance record)"
  else
    printf '%s\t%s\t%s\n' "$id" "$status" "$at" | sumela_state_write --root "$LOCAL_ROOT" --append migrations.log ||
      die "cannot append to $DEV_LOG"
    [ "$(ledger_status "$id")" = "$status" ] || die "$DEV_LOG does not hold $id $status after the write"
    say "recorded $id $status in $DEV_LOG"
  fi
}

# --- Commands ------------------------------------------------------------------------------------
print_pending() {  # <scope> <sel file>: the pending lines, then the declined ones
  local id kind line
  if [ "$1" = repo ]; then STEP_SRC="$SRC"; STEP_ROOT="$RUN_ROOT"; STEP_TARGET="$TARGET"
  else STEP_SRC=""; STEP_ROOT="$LOCAL_ROOT"; STEP_TARGET="$INSTALLED"; fi
  while IFS="$TAB" read -r kind id _; do
    [ "$kind" = P ] || continue
    printf '    %s  %s  consent=%s  %s\n' "$id" "$(field "$id" when)" "$(field "$id" consent)" "$(subst_text "$(field "$id" title)")"
  done < "$2"
  line="$(ids_of D "$2")"
  [ -n "$line" ] && echo "  declined (still to do; run <id> when ready): $line"
  return 0
}

cmd_plan() {
  local want_repo=true want_dev=true repo_n=0 dev_n=0 id rc first="" line kind sn=1
  [ "$SCOPE" = developer ] && want_repo=false
  [ "$SCOPE" = repo ] && want_dev=false
  say "plan for $LOCAL_ROOT"
  if [ "$want_repo" = true ] && [ -n "$SOURCE" ]; then
    check_clone "$SOURCE" source
    # The clone's notes must pass the lint before anything is recorded.
    load_set repo "$CLONE_TOP"; rc=$?
    case "$rc" in 0) REPO_LOADED=true ;; *) exit "$rc" ;; esac
    plan_repo_state; rc=$?
    [ "$rc" -eq 2 ] && want_repo=false
  fi
  if [ "$want_repo" = true ]; then
    if setup_repo; then
      select_steps repo > "$WORK/sel-repo.tsv"
      repo_n="$(count_rows P "$WORK/sel-repo.tsv")"
      echo "Repo steps: v$FROM -> v$TARGET from $SRC${CLONE_TAG:+ ($CLONE_TAG)}"
      echo "  state: $STATE_FILE"
      echo "  root:  $RUN_ROOT$([ "$WT_OK" = true ] || printf ' (the main checkout: only upgrade-01 runs here)')"
      [ -n "$REPO_NOTE" ] && echo "  note:  $REPO_NOTE"
      if [ "$WT_OK" = true ]; then
        line="$(stamp_note "$RUN_ROOT" "$WORK/sel-repo.tsv")"; sn=$?
        case $sn in 0|3) printf '  note:  %s\n' "$line" ;; esac
        if line="$(below_note "$RUN_ROOT")"; then printf '  note:  %s\n' "$line"; fi
      fi
      echo "  pending ($repo_n, in order):"
      print_pending repo "$WORK/sel-repo.tsv"
      line="$(LC_ALL=C awk -F'\t' '$1 == "X" && $3 == "recorded" { printf "%s%s", sep, $2; sep = " " }' "$WORK/sel-repo.tsv")"
      [ -n "$line" ] && echo "  recorded: $line"
      first="$(LC_ALL=C awk -F'\t' '$1 == "P" { print $2; exit }' "$WORK/sel-repo.tsv")"
      line="$(LC_ALL=C awk -F'\t' '$1 == "X" && $3 == "unlisted" { printf "%s%s", sep, $2; sep = " " }' "$WORK/sel-repo.tsv")"
      [ -n "$line" ] && echo "  listed with --source only (ledger: none): $line"
      # The state outlives the last step until the merge reaches the main checkout: the repo
      # rollbacks need it before the merge. A note above that holds the steps back (stamp_note's
      # exit 0: a put-back, an undo or a ledgers commit) comes first: the merge would carry the
      # branch as it is, and the merged upgrade retires the state that note needs.
      if [ "$repo_n" -eq 0 ] && [ -z "$line" ] && [ -z "$(ids_of D "$WORK/sel-repo.tsv")" ]; then
        if [ "$WT_OK" = true ] && [ "$sn" = 0 ]; then
          echo "  not ready to merge: settle the note above first, then run plan again"
        elif [ "$WT_OK" = true ]; then
          echo "  every repo step is recorded: merge the upgrade pull request, then update the main checkout and run plan there once more, which checks what the merge brought in (until then, $STATE_FILE stays for the rollbacks)"
        else
          retire_state "every repo step is recorded and the upgrade worktree is gone"
        fi
      fi
    else
      [ -n "$REPO_DONE" ] && finish_state "$REPO_DONE"
      echo "Repo steps: $REPO_NOTE"
    fi
  fi
  if [ "$want_dev" = true ]; then
    setup_dev; rc=$?
    if [ "$rc" -ne 0 ]; then
      echo "Developer steps: not read (see above)"
      printf 'pending_repo=%s pending_developer=?\n' "$repo_n"
      exit "$rc"
    fi
    select_steps developer > "$WORK/sel-dev.tsv"
    # Developer steps whose read-only verify already passes are recorded done (pre-satisfied).
    while IFS="$TAB" read -r kind id _; do
      [ "$kind" = P ] || continue
      # The line reaches awk through the environment: awk -v would process its backslashes.
      MIG_S="$(field "$id" verify)" LC_ALL=C awk "$AWK_LIB"'BEGIN { exit !readonly_cmd(ENVIRON["MIG_S"]) }' || continue
      STEP_ID="$id"; STEP_SCOPE=developer; STEP_SRC=""; STEP_ROOT="$LOCAL_ROOT"; STEP_TARGET="$INSTALLED"
      if verify_quiet "$id"; then
        echo "  $id: its read-only verify already passes:"
        [ -n "$VERIFY_OUT" ] && printf '%s\n' "$VERIFY_OUT" | sed 's/^/    | /'
        write_ledger "$id" "done (pre-satisfied)"
      fi
    done < "$WORK/sel-dev.tsv"
    select_steps developer > "$WORK/sel-dev.tsv"
    dev_n="$(count_rows P "$WORK/sel-dev.tsv")"
    echo "Developer steps (installed v$INSTALLED, notes at the HEAD of $LOCAL_ROOT):"
    echo "  ledger: $DEV_LOG"
    echo "  pending ($dev_n, in order):"
    print_pending developer "$WORK/sel-dev.tsv"
    [ -n "$first" ] || first="$(LC_ALL=C awk -F'\t' '$1 == "P" { print $2; exit }' "$WORK/sel-dev.tsv")"
  fi
  [ -n "$first" ] && echo "next: show $first"
  printf 'pending_repo=%s pending_developer=%s\n' "$repo_n" "$dev_n"
}

# declined repo ledgers in the main checkout, without a release clone: a generic step's entry
# counts for the installed release only; a version step's entry until it is redone.
declined_ledgers() {
  local f n=0 v
  v="$(read_version "$MAIN_ROOT" || true)"
  for f in "$MAIN_ROOT/.sumela/migrations-applied"/*; do
    [ -f "$f" ] || continue
    case "${f##*/}" in *@*) [ "${f##*@}" = "$v" ] || continue ;; esac
    [ "$(LC_ALL=C sed -n 's/^status: //p' "$f" | tr -d '\r' | head -1)" = declined ] && n=$((n + 1))
  done
  printf '%s' "$n"
}
cmd_status() {
  local repo_n=0 dev_n=0 repo_d=0 dev_d=0
  if [ "$SCOPE" != developer ]; then
    if setup_repo offline; then
      select_steps repo > "$WORK/sel-repo.tsv"
      repo_n="$(count_rows P "$WORK/sel-repo.tsv")"; repo_d="$(count_rows D "$WORK/sel-repo.tsv")"
    else
      [ -f "$STATE_FILE" ] && [ -z "$REPO_DONE" ] && warn "$REPO_NOTE"
      repo_d="$(declined_ledgers)"
    fi
  fi
  if [ "$SCOPE" != repo ]; then
    setup_dev || exit $?
    select_steps developer > "$WORK/sel-dev.tsv"
    dev_n="$(count_rows P "$WORK/sel-dev.tsv")"; dev_d="$(count_rows D "$WORK/sel-dev.tsv")"
  fi
  case "$SCOPE" in
    repo) printf 'pending_repo=%s\n' "$repo_n"; [ "$repo_d" -eq 0 ] || printf 'declined_repo=%s\n' "$repo_d" ;;
    developer) printf 'pending_developer=%s\n' "$dev_n"; [ "$dev_d" -eq 0 ] || printf 'declined_developer=%s\n' "$dev_d" ;;
    *) printf 'pending_repo=%s pending_developer=%s\n' "$repo_n" "$dev_n"
       [ "$repo_d" -eq 0 ] && [ "$dev_d" -eq 0 ] || printf 'declined_repo=%s declined_developer=%s\n' "$repo_d" "$dev_d" ;;
  esac
}

# refuse_tracking <checkout> <branch>: the upgrade branch may track only its own remote branch
# (after git push -u). A branch that tracks the base would let a push land there.
refuse_tracking() {
  local up
  up="$(git -C "$1" config --get "branch.$2.merge" 2>/dev/null | tr -d '\r')"
  [ -z "$up" ] || [ "$up" = "refs/heads/$2" ] ||
    die "the upgrade branch $2 tracks $up: a push could land there. Remove its upstream (git branch --unset-upstream $2), or create the worktree with git worktree add --no-track"
}
cmd_set() {
  local pair k v top common gitdir br t pairs=() derived_branch="" new_from="" note="" st old_wt="" new_wt="" clear_proc=false new_start="" old_start rec_wt same_wt
  [ "$NARGS" -gt 0 ] || die "set needs <key>=<value> (keys: prefix, base, branch, worktree)"
  [ -f "$STATE_FILE" ] || die "no upgrade in progress: run plan --source <release clone> first"
  t="$(state_get target)" || die "$STATE_FILE has no target"
  for pair in "${ARGS[@]}"; do
    case "$pair" in *=*) ;; *) die "set takes <key>=<value>, not '$pair'" ;; esac
    k="${pair%%=*}"; v="${pair#*=}"
    has_ctrl "$v" && die "a value is one line of plain characters (this one holds a control character)"
    case "$k" in
      prefix)
        if ! git check-ref-format --branch "${v}upgrade-$t" >/dev/null 2>&1; then die "prefix '$v' does not make a valid branch name (${v}upgrade-$t)"; fi ;;
      base)
        git -C "$MAIN_ROOT" rev-parse -q --verify "$v^{commit}" >/dev/null || die "base '$v' is not a commit in this repository (git fetch first?)" ;;
      branch)
        git check-ref-format --branch "$v" >/dev/null 2>&1 || die "branch '$v' is not a valid branch name"
        refuse_tracking "$MAIN_ROOT" "$v" ;;
      worktree)
        v="$(native_path "$v")"
        [ -d "$v" ] || die "worktree $v does not exist (create it with git worktree add first)"
        top="$(git -C "$v" rev-parse --show-toplevel 2>/dev/null | tr -d '\r')" || die "$v is not a git checkout"
        common="$(git -C "$top" rev-parse --path-format=absolute --git-common-dir | tr -d '\r')"
        gitdir="$(git -C "$top" rev-parse --path-format=absolute --git-dir | tr -d '\r')"
        [ "$common" = "$COMMON" ] || die "$v is a checkout of another repository, not a worktree of this one"
        [ "$gitdir" != "$common" ] || die "$v is the main checkout: the upgrade runs in a new linked worktree (git worktree add --no-track -b <branch> <path> <base>)"
        [ -d "$(join_root "$top" "$PREFIX")/.sumela" ] || die "$v has no $(join_root . "$PREFIX")/.sumela/ install"
        v="$(native_path "$top")"; new_wt="$v"
        new_start="$(git -C "$top" rev-parse -q --verify "HEAD^{commit}" 2>/dev/null | tr -d '\r')"
        [ -n "$new_start" ] || die "git cannot read the commit checked out in $v"
        br="$(git -C "$top" rev-parse --abbrev-ref HEAD 2>/dev/null | tr -d '\r')"
        if [ -n "$br" ] && [ "$br" != HEAD ]; then refuse_tracking "$top" "$br"; derived_branch="$br"; fi
        new_from="$(read_version "$(join_root "$top" "$PREFIX")" || true)" ;;
      from|target|tag|commit|clone|url) die "$k comes from plan --source; set records only confirmed values (prefix, base, branch, worktree)" ;;
      *) die "unknown key '$k' (keys: prefix, base, branch, worktree)" ;;
    esac
    pairs+=("$k=$v")
  done
  case " ${pairs[*]} " in *" branch="*) ;; *) [ -n "$derived_branch" ] && pairs+=("branch=$derived_branch") ;; esac
  # start: the commit the worktree starts from (its HEAD now), which tells a VERSION commit the
  # worktree came with from one made in it (upgrade_commit_unledgered). The same worktree recorded
  # again (at the same path, or the recorded branch checked out at another path: git worktree move)
  # keeps the start recorded before while its history still holds it: a commit made in the
  # worktree since is the procedure's own. A state recorded before v0.20.0-rc.2 has no start: the
  # same worktree recorded again gets none either (its HEAD may already hold the worktree's own
  # commit), so the base still decides.
  if [ -n "$new_wt" ]; then
    old_start="$(state_get start 2>/dev/null || true)"; rec_wt="$(state_get worktree 2>/dev/null || true)"
    same_wt=false
    if [ -n "$rec_wt" ] && { [ "$rec_wt" = "$new_wt" ] ||
       { [ -n "$derived_branch" ] && [ "$derived_branch" = "$(state_get branch 2>/dev/null || true)" ]; }; }; then same_wt=true; fi
    if [ "$same_wt" = true ] && [ -z "$old_start" ]; then :
    elif [ "$same_wt" = true ] && git -C "$new_wt" merge-base --is-ancestor "$old_start" "$new_start" 2>/dev/null; then :
    else pairs+=("start=$new_start"); fi
  fi
  # The worktree is cut from the base: its VERSION is the version the upgrade starts from, or, when a
  # commit outside the procedure raised it (stamped_below), the version before that commit.
  if [ -n "$new_from" ]; then
    TARGET="$t"
    if st="$(stamped_below "$(join_root "$top" "$PREFIX")")"; then st="${st#* }"; new_from="${st%% *}"; fi
  fi
  if [ -n "$new_from" ] && valid_version "$new_from" && [ "$new_from" != "$(state_get from)" ]; then
    case "$(vcmp "$new_from" "$t")" in
      -1) pairs+=("from=$new_from"); say "the upgrade now starts from v$new_from (the worktree's version, or the one before a commit outside this procedure)" ;;
      0) TARGET="$t"
         if st="$(stamped_outside "$(join_root "$top" "$PREFIX")" "$t")"; then
           # A VERSION commit made outside the procedure: undone in the worktree, the upgrade runs from before it.
           [ "${st#* }" = "$(state_get from)" ] || pairs+=("from=${st#* }")
         else
           ls "$(join_root "$top" "$PREFIX")/.sumela/migrations-applied/"*"@$t" >/dev/null 2>&1 ||
             warn "the worktree is already at v$new_from (>= v$t): merge the base instead of upgrading (upgrade-02 refuses)"
         fi ;;
      *) warn "the worktree is already at v$new_from (>= v$t): merge the base instead of upgrading (upgrade-02 refuses)" ;;
    esac
  fi
  # The procedural entries (ledger: none) belong to the worktree they were recorded in. set worktree=
  # is upgrade-01's, before any procedural step of the worktree it records: a worktree recorded now
  # starts without them, also at the path recorded before (one made again there after the first
  # was removed), whose recorded steps did nothing in it.
  if [ -n "$new_wt" ] && [ -n "$(proc_list)" ]; then
    old_wt="$(state_get worktree 2>/dev/null || true)"; clear_proc=true
  fi
  state_write "${pairs[@]}"
  [ "$clear_proc" = false ] || state_drop procedural
  for pair in "${pairs[@]}"; do say "recorded ${pair%%=*}=${pair#*=}"; done
  if [ "$clear_proc" = true ]; then
    if [ -n "$old_wt" ]; then say "the recorded steps without a ledger (procedural) belonged to the worktree recorded before at $old_wt: cleared, so they run again in this one"
    else say "the recorded steps without a ledger (procedural) belonged to no recorded worktree: cleared, so they run again in this one"; fi
  fi
  if [ -n "$new_wt" ]; then
    TARGET="$t"
    note="$(stamp_note "$(join_root "$new_wt" "$PREFIX")")"; case $? in 0|3) printf '%s\n' "$note" ;; esac
    if note="$(below_note "$(join_root "$new_wt" "$PREFIX")")"; then printf '%s\n' "ATTENTION: $note"; fi
  fi
}

cmd_show() {
  local id="$1" k v line
  resolve_step "$id"
  echo "step: $id ($STEP_SCOPE, $(meta "$id" file):$(meta "$id" line))"
  echo "status: $(explain_state)"
  if [ "$STEP_SCOPE" = repo ] && [ "$id" != upgrade-01 ] && [ "$WT_OK" = true ]; then
    line="$(stamp_note "$RUN_ROOT" "$WORK/sel.tsv")"
    case $? in 0) printf 'waiting for: %s\n' "$line" ;; 3) printf 'note: %s\n' "$line" ;; esac
    if [ "$id" = upgrade-02 ] && line="$(below_note "$RUN_ROOT")"; then printf 'note: %s\n' "$line"; fi
  fi
  echo "root: $STEP_ROOT$([ "$STEP_SCOPE" = repo ] && [ "$WT_OK" != true ] && printf ' (no upgrade worktree yet: only upgrade-01 and verify work here)')"
  print_env
  LC_ALL=C awk -F'\t' -v id="$id" '$1 == "K" && $3 == id { print $4 "\t" $5 }' "$TABLE" > "$WORK/show.tsv"
  while IFS="$TAB" read -r k v; do
    case "$k" in
      title|agent) printf '%s: %s\n' "$k" "$(subst_text "$v")" ;;
      expect) printf '%s: %s\n' "$k" "$(subst_expect "$v")" ;;
      rollback.ps1) printf '%s: %s%s\n' "$k" "$(subst_ps "$v")" "$([ "$STEP_SCOPE" = repo ] && printf '   (before the merge only)')" ;;
      rollback) printf '%s: %s%s\n' "$k" "$(subst_cmd "$v")" "$([ "$STEP_SCOPE" = repo ] && printf '   (before the merge only)')" ;;
      *.ps1) printf '%s: %s\n' "$k" "$(subst_ps "$v")" ;;
      *) printf '%s: %s\n' "$k" "$(subst_cmd "$v")" ;;
    esac
  done < "$WORK/show.tsv"
  line="$(unmet_requires)"
  [ -n "$line" ] && echo "waiting for: $line"
  return 0
}

refuse_unselectable() {  # run/record/rollback only touch steps of the current selection
  case "$STEP_STATE" in
    pending|declined|recorded|unlisted) return 0 ;;
    *) die "$STEP_ID is $(explain_state): nothing to do" ;;
  esac
}

cmd_run() {
  local id="$1" cmd st req rc
  resolve_step "$id"
  gate_stamp run
  refuse_unselectable
  st="$(ledger_status "$id")"
  case "$st" in
    ''|rolled-back) ;;
    declined) say "$id was recorded declined: running it now" ;;
    *) die "$id is already recorded ($st): nothing to run" ;;
  esac
  req="$(unmet_requires)"
  [ -z "$req" ] || die "$id requires these steps to be recorded done first: $req"
  cmd="$(field "$id" run)"
  # Only upgrade-01, which creates the worktree, is followed from the main checkout: every other
  # repo step, an agent: line included, names {ROOT}, which must be the upgrade worktree.
  if [ "$cmd" != "-" ] || [ "$id" != upgrade-01 ]; then need_worktree; fi
  # Fail closed: anything but none or confirm needs the typed confirmation, run: - steps too.
  case "$(field "$id" consent)" in
    none|confirm) ;;
    *) warn "$id needs explicit consent (consent: $(field "$id" consent)): the user types the confirmation, then: run $id --confirmed-by-user"
       [ "$CONFIRMED" = true ] || exit 2 ;;
  esac
  if [ "$cmd" = "-" ]; then
    say "$id is performed by the agent (run: -): nothing was executed. Follow its agent: line, then: verify $id"
    printf 'agent: %s\n' "$(subst_text "$(field "$id" agent)")"
    return 0
  fi
  cmd="$(subst_cmd "$cmd")"
  say "run $id in $STEP_ROOT (consent: $(field "$id" consent))"
  printf '  $ %s\n' "$cmd"
  print_env
  run_line "$cmd"; rc=$?
  if [ "$rc" -ne 0 ]; then warn "run $id: the command exited $rc"; exit 1; fi
  say "run $id: the command exited 0. Next: verify $id"
}

cmd_verify() {
  resolve_step "$1"
  gate_stamp verify
  verify_step "$1"
}

cmd_record() {
  local id="$1" status="${2:-}" rc req
  case "$status" in done|declined|not-applicable) ;; *) die "record needs done, declined or not-applicable" ;; esac
  resolve_step "$id"
  gate_stamp "$status"
  refuse_unselectable
  need_worktree
  if [ "$status" = done ]; then
    req="$(unmet_requires)"
    [ -z "$req" ] || die "$id cannot be done before these steps are recorded done: $req"
    verify_step "$id"; rc=$?
    if [ "$rc" -ne 0 ]; then warn "not recorded: $id is done only when its verify passes"; exit "$rc"; fi
  fi
  write_ledger "$id" "$status"
}

cmd_rollback() {
  local id="$1" cmd rc name rel f saved="" staged=false proc="" wt
  resolve_step "$id"
  refuse_unselectable
  if [ "$CONFIRMED" != true ]; then
    warn "rollback changes the checkout: the user confirms, then: rollback $id --confirmed-by-user"
    exit 2
  fi
  cmd="$(field "$id" rollback)"
  [ -n "$cmd" ] || die "$id has no rollback line: nothing to undo"
  need_worktree
  # The ledger entry goes first: the rollback line may need a clean worktree. It comes back if
  # the line fails.
  if [ "$STEP_SCOPE" = repo ] && [ "$(field "$id" ledger)" = none ]; then
    proc="$(ledger_status "$id")"
    [ -n "$proc" ] && proc_set "$(ledger_name "$id")" -
  elif [ "$STEP_SCOPE" = repo ]; then
    rel=".sumela/migrations-applied/$(ledger_name "$id")"; f="$RUN_ROOT/$rel"
    if [ -f "$f" ]; then
      saved="$WORK/ledger.saved"; cp "$f" "$saved" || die "cannot keep a copy of $f"
      if git -C "$RUN_ROOT" ls-files --error-unmatch -- "$rel" >/dev/null 2>&1 && ! git -C "$RUN_ROOT" cat-file -e "HEAD:./$rel" 2>/dev/null; then
        staged=true; git -C "$RUN_ROOT" rm -q --cached -- "$rel" || die "cannot unstage $rel"
      fi
      rm -f "$f" || die "cannot remove $f"
    fi
  fi
  cmd="$(subst_cmd "$cmd")"
  say "rollback $id in $STEP_ROOT"
  printf '  $ %s\n' "$cmd"
  print_env
  run_line "$cmd"; rc=$?
  if [ "$rc" -ne 0 ]; then
    if [ -n "$proc" ]; then proc_set "$(ledger_name "$id")" "$proc"; fi
    if [ -n "$saved" ] && [ -d "$(dirname "$f")" ]; then
      cp "$saved" "$f" && { [ "$staged" = false ] || git -C "$RUN_ROOT" add -- "$rel"; } && say "restored the ledger entry $f"
    fi
    warn "rollback $id: the command exited $rc"; exit 1
  fi
  if [ "$STEP_SCOPE" = repo ]; then
    say "$id is pending again"
    wt="$(state_get worktree || true)"
    if [ -n "$wt" ] && [ ! -d "$(join_root "$wt" "$PREFIX")/.sumela" ]; then
      state_drop worktree branch start procedural
      say "the rollback removed the upgrade worktree $wt: cleared it, its branch, its start commit and its procedural steps from $STATE_FILE"
    fi
  elif [ -n "$(ledger_status "$id")" ]; then
    write_ledger "$id" rolled-back
  fi
  say "rollback $id: done"
}

cmd_lint() {
  local f
  if [ "$NARGS" -eq 0 ]; then
    for f in "$SCRIPT_DIR/sumela-migrations"/*.md; do [ -f "$f" ] && ARGS+=("$f"); done
    NARGS=${#ARGS[@]}
    [ "$NARGS" -gt 0 ] || die "no notes files in $SCRIPT_DIR/sumela-migrations/"
  fi
  lint_files "${ARGS[@]}"
}

# --- Dispatch ------------------------------------------------------------------------------------
case "$CMD" in
  ''|help) usage; [ -n "$CMD" ]; exit $? ;;
  lint) cmd_lint; exit $? ;;
  plan|status|set|show|run|verify|record|rollback) ;;
  *) warn "unknown command: $CMD"; usage >&2; exit 1 ;;
esac
for lib in sumela-state.sh sumela-provenance.sh; do
  [ -f "$SCRIPT_DIR/lib/$lib" ] || die "missing $SCRIPT_DIR/lib/$lib"
  # shellcheck disable=SC1090
  . "$SCRIPT_DIR/lib/$lib"
done
command -v git >/dev/null 2>&1 || die "git is required"
locate
case "$CMD" in
  plan) [ "$NARGS" -eq 0 ] || die "plan takes no arguments"; cmd_plan ;;
  status) [ "$NARGS" -eq 0 ] || die "status takes no arguments"; cmd_status ;;
  set) cmd_set ;;
  show) [ "$NARGS" -eq 1 ] || die "show needs one step id"; cmd_show "$(arg 0)" ;;
  run) [ "$NARGS" -eq 1 ] || die "run needs one step id"; cmd_run "$(arg 0)" ;;
  verify) [ "$NARGS" -eq 1 ] || die "verify needs one step id"; cmd_verify "$(arg 0)" ;;
  record) [ "$NARGS" -eq 2 ] || die "record needs <id> done|declined|not-applicable"; cmd_record "$(arg 0)" "$(arg 1)" ;;
  rollback) [ "$NARGS" -eq 1 ] || die "rollback needs one step id"; cmd_rollback "$(arg 0)" ;;
esac
