# shellcheck shell=bash
# -----------------------------------------------------------------------------
# lib/wiki-task-legacy.sh - sumela-wiki.sh task import-legacy and task list --legacy-pending
# (R1-19b): the bridge for tasks in flight at the upgrade [RQ-06][RT-10][RU-I4]. A v0.19 task kept
# its ground rules in a plan's "## Task Ground Rules" block and in each session summary's, and its
# decisions in each summary's "## Decisions Made"; this imports them, verbatim, into a task record
# (lib/wiki-task.sh's format and write path). Sourced by lib/wiki-task.sh; PowerShell runs it
# through Git Bash. Keep it bash 3.2 compatible; every awk, sed, sort or cut that compares or cuts
# text runs under LC_ALL=C; awk is POSIX.
#
# CONSENT, IN TWO STEPS (an agent drives this; the user decides):
#   1. Without --apply, nothing is written: the PROPOSAL is printed: where the record would go, the
#      sources read, every entry exactly as it would be written, and a set ID (12 hex digits: a hash
#      of the key, the target, the title and those lines without their IDs). --decisions prints the
#      decisions grouped by session for the user to pick from (every line through san()). A record
#      that holds every entry already: "holds everything ... nothing to import", no set ID.
#   2. --apply <set ID> writes the record, and only that set: the proposal is computed again and a
#      different set ID (a source changed, another option) exits 3, nothing written; under the key's
#      lock it is computed once more from the record as it is then, and its entries numbered past
#      every copy's IDs as they are then (a write between the proposal and --apply never makes an
#      ID twice). So the user confirms one exact set, and the agent passes back the ID it printed.
#   3. --commit (with --apply) also makes the docs(memory) pathspec commit, with the repository's
#      own hooks (pre-commit, commit-msg: a commit of the user's); without it the commit is printed,
#      never run. A failed commit (a hook, signing) leaves the record written and uncommitted, and
#      prints the commit command (exit 1). A branch with no worktree is written through a temporary
#      linked worktree outside the run's temporary directory, added and removed with no hook run (a
#      post-checkout hook must never re-index the wiki), then removed (git worktree remove; failing
#      that, its files and its own administrative directory, never a repository-wide prune). A
#      failed commit keeps it, moved (git worktree move, no hook) to <git common dir>/sumela-import/
#      <id>, where no temporary-file cleanup reaches the only copy of the record, and names it. A
#      later run of that branch says so; with --commit it commits the record there (the
#      repository's hooks run) and removes the kept worktree (no hook, no prune, never --force: one
#      that holds other uncommitted files stays, named) [I4]. That record was confirmed and written
#      under its own set ID, so this --commit finishes the earlier confirmed write and does not
#      check the set ID the later --apply gives. There,
#      --apply needs --commit (else exit 3: the record would vanish with the worktree).
#   --decline records that the user declined a branch, or a summary by its path (the developer's state
#   directory: a pull or another worktree changes nothing about it), so --scan and list
#   --legacy-pending stop listing it; writes nothing else.
#   As with R1-19's writes, the record is written under the key's lock, through a temporary file,
#   checked, renamed and read back; then `sumela-wiki.sh -C <that worktree> task show --task <key>`
#   must find it before success is reported (else exit 1) [RU-I4].
#
# COMMANDS
#   import-legacy --branch <b> [--plan <path>] [--summary <path>]... [--key <key>] [--title "<t>"]
#                 [--decisions] [--pick <d-list> | newest | all | none] [--apply <set ID> [--commit]]
#   import-legacy (--plan <path> | --summary <path>...) [...]   no branch: into this checkout, as an
#                 untracked record (like task new on a base); --commit does not apply
#   import-legacy --branch <b> --decline
#   import-legacy --summary <path>... --decline      a summary the scan lists without a branch
#   import-legacy --scan [--mine]      the same list as task list --legacy-pending [--mine]
#   Paths are relative to the install (docs/second-brain/artifacts/plans/<x>.md, the summaries
#   directory: SUMELA_SUMMARIES_DIR, default <wiki>/session-summaries).
#
# SOURCES (association). With --branch <b> (a local branch, not a base): the summaries and plans
# added in <merge-base with the first base>..<b> (one git log), and the untracked ones in b's
# worktree; --plan and --summary add (or, for the plan, choose) more. The plan: --plan, else the one
# plan added on the branch that holds a ground-rules block (two: exit 3, name one with --plan), else
# the plan the summaries' plan_artifact: names; a plan moved since (git mv) is read at its path now,
# which the sources line says, and one at no path is named in a notice with --plan [I1]: a source is
# never dropped silently. Without --branch: --plan, --summary, and the
# summaries of this checkout whose plan_artifact: names the plan. Each source's time: its adding
# commit's committer time (for the plan, through renames; the file's mtime when it is untracked).
# Read from b's worktree when it has one, else from b's tree.
#
#   A summary whose frontmatter names a task record (task: <a valid key>) is of the record era: its rules
#   were copied from that record, so it is never a source, neither here nor for --scan; named with
#   --summary it exits 3. The branch's older summaries, without task:, stay sources [R1-25].
#
# WHAT IS IMPORTED
#   Rules ("## Task Ground Rules" or "### Task Ground Rules" in each source; "- " or "* " items, an
#   indented line continuing an item, HTML comments and "none" left out):
#     - the SET IN FORCE: the newest summary's list, and each line of the plan's block whose text
#       (normalized: the bullet, spacing and line ends aside) the plan's block did not hold at that
#       summary's adding commit (the plan read there with git show, its path followed through
#       renames; a plan not there yet: every line of its block). An uncommitted newest summary is
#       compared with the plan as the branch has it committed, so only uncommitted plan lines join
#       it; an uncommitted plan is compared as it is on disk. A text any older list holds (an
#       earlier summary's, or the plan's block at an earlier summary's commit) and the newest
#       summary's does not was pruned: no plan line brings it back, however new the plan file [I2].
#       With no summary list, the newest list. A [CHECKPOINT] appended, a reformatted block
#       (trailing spaces, "*" bullets, CRLF, the same rules rewritten) or a git mv never makes old
#       lines newer.
#     - an item of the newest list written "~~<text>~~ — lifted <date>: <why>" is imported struck
#       (lifted, with that date and why);
#     - an item seen only in older lists was pruned by omission under v0.19's rules: imported
#       struck, "— retired before import <date>: absent from the newest list", never in force
#       (when an older list lifted it, that lift is kept instead). A legacy import never revives a
#       rule dropped before the newest list.
#     Each as "- R<n> · <the date it first appeared> · user · <text>" (the user confirmed the set),
#     in the order it first appeared.
#   Decisions (each summary's "## Decisions Made" or "## Decisions"): grouped by session. The
#     newest session's are picked by default (--pick d1,d4 | newest | all | none picks others);
#     "AD candidate (deferred)" and "AD declined (<date>)" lines are ALWAYS imported (promotion
#     depends on them); a line homed AD-<n> or IMP-<id> is imported as a pointer (that home); a
#     "session-scoped" line stays in its summary. The home is the text after the last "→" when it
#     is one (backticks and a final "." aside), else task. "- D<n> · <session date> · user · <text>
#     → <home>".
#   Sessions: "- <session date> · <b> · <summary path>" per summary read. The Continue Point block
#   of <b> points at the plan's last [CHECKPOINT] when it has one.
#   Every imported text passes R1-19's checks (TEXT SAFETY: no control or invisible character,
#   valid UTF-8, no secret shape; no "~~" inside a text; at most 380 B, a why at most 300 B), so it
#   never prints later as "?" or "[redacted]"; one that fails exits 3 naming the file and line,
#   never the text. Fix the source (it is the user's file) and run again.
#   Idempotent: an entry whose identity (its date and text: entry_core) the record holds already,
#   or the target's archive of the record holds (task compact moved it), is not written again; a
#   record that holds everything says so (exit 0). The record is the one the
#   target holds with a Continue Point block for <b> (or --key's), else a new one: --key, else
#   today's date and a slug of the title (the plan's H1, else the branch), refused like task new's
#   when any copy has that key.
#
# --scan (task list --legacy-pending), at most 30 days old, one line each:
#   branch <b> · <n> legacy sources, newest <date> · task import-legacy --branch <b>
#       a local branch merged into no base with a ground-rules block in a plan or summary added on
#       it, and no record with its block (a declined branch is left out)
#   worktree summary <path> (worktree <wt>) · <n> rules · task import-legacy --branch <b>
#       an untracked summary with a ground-rules block in another worktree
#   plan <path> · <n> rules · task import-legacy --plan <path>
#       a plan on the first base with a ground-rules block and no record naming it (plan:)
#   summary <path> · <n> rules · <date> · task import-legacy --summary <path>
#       a summary on the first base by this developer (developer: is git user.name) with a
#       ground-rules block, whose plan no record names
#   A summary (either kind) that a record names under ## Sessions was imported, and one the user declined
#   by its path was judged: neither is listed. Each line but a plan's ends with "(declined: the same with
#   --decline)". --mine keeps the branches and the summaries by this developer. "(none)" when there is none.
#
# Exit: 0 done (a proposal, a listing, nothing to do); 1 internal error, a write that did not land, a
# record that task show cannot find; 2 usage; 3 refused, nothing written.
# -----------------------------------------------------------------------------

command -v entry_core > /dev/null 2>&1 || _wt_load_module merge "task import-legacy"

# The parse of the sources. Input: framed sources, oldest first: "@<TAB><plan|summary><TAB><date of
# its time, YYYY-MM-DD><TAB><path>" then "|<line>". Output lines (TAB-separated):
#   R  <first date> <in|lifted|retired> <text> <lift date> <why> <path:line>
#   D  <session n> <date> <home> <text> <newest|always|pick|stays> <path:line> <path>
#   S  <date> <path>                       a summary read
#   T  <title>                             the plan's H1
#   C  <[CHECKPOINT <date>]>               the plan's last checkpoint
#   W  <path>                              the newest list's source
#   X  <path:line> <why>                   a text R1-19's checks refuse
_WTL_AWK_PARSE='
function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
function norm(s) { gsub(/[ \t]+/, " ", s); return trim(s) }
function isdate(d) { return d ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$/ }
function bad(where, why) { if (!(where in BADS)) { BADS[where] = 1; print "X\t" where "\t" why } }
function check(where, t, max, inner,   w) {
  w = textbad(t); if (w != "") { bad(where, w); return 0 }
  if (inner && index(t, "~~")) { bad(where, "\"~~\" inside its text (a strike marker in a record)"); return 0 }
  if (inner && t ~ /^-? ?(~~)?[RDQN][0-9]+ \302\267 /) { bad(where, "a text that starts like a record entry"); return 0 }
  if (length(t) > max) { bad(where, "a text of " length(t) " B (at most " max " B)"); return 0 }
  return 1 }
function flush(   i, s, fm, k, v, sec, item, iln, d, nm, p, q) {
  if (src == "") return
  OLDMODE = (kind == "planold" || kind == "planearly")
  fm = 0; sec = ""; inc = 0; item = ""; SD = ""; DEV = ""; nm = path; sub(/^.*\//, "", nm)
  for (i = 1; i <= nl; i++) { s = LN[i]
    if (i == 1 && s == "---") { fm = 1; continue }
    if (fm) { if (s == "---") { fm = 0; continue }
      k = s; sub(/:.*$/, "", k); v = s; if (index(v, ":")) sub(/^[^:]*:[ \t]*/, "", v); else v = ""; v = trim(v)
      if (k == "session_date" && SD == "") SD = v; continue } }
  d = SD; if (!isdate(d)) { d = substr(nm, 1, 10); if (!isdate(d)) d = fdate }
  if (kind == "summary" && !OLDMODE) { NSESS++; print "S\t" d "\t" path }
  hasr = 0; hasd = 0; fm = 0; sec = ""; item = ""; incom = 0; infence = 0
  for (i = 1; i <= nl + 1; i++) { s = (i <= nl) ? LN[i] : "## END"
    if (i == 1 && s == "---") { fm = 1; continue }
    if (fm) { if (s == "---") fm = 0; continue }
    if (i <= nl && s ~ /^[ \t]*(```|~~~)/) { infence = !infence; continue }
    if (infence && i <= nl) continue
    # an HTML comment is no text: a line holding only a comment is skipped; a comment inside a
    # line is cut out
    if (incom) { p = index(s, "-->"); if (!p) continue; s = substr(s, p + 3); incom = 0; if (s ~ /^[ \t]*$/) continue }
    while ((p = index(s, "<!--")) > 0) { q = index(substr(s, p + 4), "-->")
      if (q) s = substr(s, 1, p - 1) substr(s, p + 4 + q + 2); else { s = substr(s, 1, p - 1); incom = 1; break } }
    if (s ~ /^[ \t]*$/ && LN[i] !~ /^[ \t]*$/) continue
    if (s ~ /^(#|##|###) / || s ~ /^## END$/) {
      if (item != "") { take(sec, item, iln, d); item = "" }
      if (s ~ /^(##|###) Task Ground Rules/) { sec = "R"; if (!OLDMODE) { hasr = 1; RL[++NLIST] = path; LD[NLIST] = d; LK[NLIST] = kind } }
      else if (kind == "summary" && s ~ /^## Decisions( Made)?[ \t]*$/) { sec = "D"; hasd = 1 }
      else sec = ""
      if (kind == "plan" && TITLE == "" && s ~ /^# /) TITLE = trim(substr(s, 3))
      continue }
    if (kind == "plan" && s ~ /^> \*\*\[CHECKPOINT [^]]*\]/) { match(s, /\[CHECKPOINT [^]]*\]/); CKP = substr(s, RSTART, RLENGTH) }
    if (sec == "") continue
    if (s ~ /^[-*] /) { if (item != "") take(sec, item, iln, d); item = trim(substr(s, 3)); iln = i; continue }
    if (item != "" && s ~ /^[ \t]+[^ \t]/) { item = item " " trim(s); continue }
    if (item != "") { take(sec, item, iln, d); item = "" } }
  if (kind == "summary" && hasd) LASTD = NSESS
  if (hasr) NEWEST = NLIST
  src = "" }
function take(sec, t, ln, d,   inner, suf, key, p, q, h, home, txt) {
  if (tolower(t) ~ /^none\.?$/ || t == "") return
  if (sec == "R") {
    inner = t; suf = ""
    if (t ~ /^~~/ && (p = lasttil2(t)) > 0) { inner = substr(t, 3, p - 3); suf = substr(t, p + 2) }
    inner = trim(inner); key = norm(inner)
    if (key == "") return
    if (OLDMODE) { if (kind == "planold") OLDK[key] = 1; else EARLYK[key] = 1; return }
    n_ = ++NI; IL[n_] = NLIST; IK[n_] = key; IT[n_] = inner; IS[n_] = (suf != "" || t ~ /^~~/); ISUF[n_] = suf; IW[n_] = path ":" ln; ID_[n_] = d; ILN[n_] = ln
    return }
  # a decision: the home after the last arrow, when it is one
  home = "task"; txt = t; p = 0
  for (q = length(t) - 2; q > 0; q--) if (substr(t, q, 3) == "\342\206\222") { p = q; break }
  if (p) { h = trim(substr(t, p + 3)); gsub(/`/, "", h); sub(/\.$/, "", h); h = trim(h)
    if (h == "session-scoped") h = "session"
    if (h ~ HOMERE) { home = h; txt = trim(substr(t, 1, p - 1)) } }
  NDC++; DS[NDC] = NSESS; DD[NDC] = d; DH[NDC] = home; DT[NDC] = txt; DW[NDC] = path ":" ln; DP[NDC] = path }
function lasttil2(t,   i) { for (i = length(t) - 1; i > 2; i--) if (substr(t, i, 2) == "~~") return i; return 0 }
function liftof(suf, d,   s, ld, why) {
  s = trim(suf); sub(/^(\342\200\224|\342\200\223|-)+[ \t]*/, "", s)
  ld = ""; why = s
  if (s ~ /^lifted /) { s = substr(s, 8); if (isdate(substr(s, 1, 10))) { ld = substr(s, 1, 10); s = substr(s, 11) }
    sub(/^[ \t]*:[ \t]*/, "", s); why = trim(s) }
  if (!isdate(ld)) ld = d
  LIFTD = ld; LIFTW = why }
BEGIN { HOMERE = "^(task|session|AD-[0-9]+|AD candidate \\(deferred\\)|AD declined \\([0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]\\)|wiki candidate \\(deferred\\)|IMP-[A-Za-z0-9._-]+)$"
  TODAY = ENVIRON["WTL_TODAY"]
  # each source'"'"'s time ("<epoch><TAB><date><TAB><kind><TAB><path>"); WTL_PLANOLD: "given" (a planold
  # source holds the plan as it was at the newest summary'"'"'s commit), "absent" (the plan was not
  # there yet), "" (not needed)
  tf = ENVIRON["WTL_TIMES"]; if (tf != "") { while (more_(getline l < tf)) { split(l, a, "\t"); STIME[a[4]] = a[1] + 0 }; close(tf) }
  PLANOLD = ENVIRON["WTL_PLANOLD"] }
/^@\t/ { flush(); split(substr($0, 3), f, "\t"); kind = f[1]; fdate = f[2]; path = f[3]; src = path; nl = 0; next }
/^\|/ { LN[++nl] = substr($0, 2); next }
END { flush()
  if (TITLE != "") print "T\t" TITLE
  if (CKP != "") print "C\t" CKP
  # the set in force [D11, N2]: the newest summary'"'"'s list, and each line of the plan'"'"'s block whose
  # text (normalized: bullet, spacing, line ends aside) its block did not hold at that summary'"'"'s
  # commit; with no summary list, the newest list. Of two such lines of one text, the plan'"'"'s decides.
  NS = 0; for (i = 1; i <= NLIST; i++) if (LK[i] == "summary") NS = i
  if (NS) SE = STIME[RL[NS]] + 0
  # a text in an older list (an earlier summary'"'"'s, or the plan'"'"'s block at an earlier summary'"'"'s
  # commit) and not in the newest summary'"'"'s was pruned: no plan line brings it back [I2]
  for (n_ = 1; n_ <= NI; n_++) if (LK[IL[n_]] == "summary" && IL[n_] != NS) OLDSUM[IK[n_]] = 1
  for (n_ = 1; n_ <= NI; n_++) { k = IK[n_]
    if (!(k in FIRST)) { FIRST[k] = ++NK; KO[NK] = k; FD[k] = ID_[n_]; FW[k] = IW[n_]; TX[k] = IT[n_] }
    if (IS[n_]) { LS[k] = ISUF[n_]; LSD[k] = ID_[n_] }
    inn = 0; ot = 0
    if (NS) { if (IL[n_] == NS) { inn = 1; ot = SE }
      else if (LK[IL[n_]] == "plan" && (PLANOLD == "absent" || (PLANOLD == "given" && !(k in OLDK))) && !(k in OLDSUM) && !(k in EARLYK)) { inn = 1; ot = 9e15 } }
    else if (IL[n_] == NEWEST) inn = 1
    if (inn && (!(k in NOT) || ot >= NOT[k])) { if (NS && IL[n_] != NS && !(k in FROMPL)) { FROMPL[k] = 1; NPL++ }
      NOT[k] = ot; INNEW[k] = IS[n_] ? "lifted" : "in"; TX[k] = IT[n_]; NW[k] = IW[n_]; NSUF[k] = ISUF[n_]; NSD[k] = ID_[n_] } }
  if (NS) print "W\t" RL[NS] "\t" (NPL + 0); else if (NEWEST) print "W\t" RL[NEWEST] "\t0"
  for (j = 1; j <= NK; j++) { k = KO[j]; w = (k in NW) ? NW[k] : FW[k]; t = TX[k]
    if (k in INNEW) st = INNEW[k]; else if (k in LS) st = "lifted"; else st = "retired"
    ld = ""; why = ""
    if (st == "lifted") { if (k in INNEW) liftof(NSUF[k], NSD[k]); else liftof(LS[k], LSD[k]); ld = LIFTD; why = LIFTW; if (why == "") why = "lifted in " w; if (!check(w, why, 300, 0)) continue }
    if (!check(w, t, 380, 1)) continue
    print "R\t" FD[k] "\t" st "\t" t "\t" ld "\t" why "\t" w }
  for (j = 1; j <= NDC; j++) { h = DH[j]
    cls = (h == "session") ? "stays" : (h == "AD candidate (deferred)" || h ~ /^AD declined /) ? "always" : (DS[j] == LASTD) ? "newest" : "pick"
    if (cls != "stays" && !check(DW[j], DT[j], 380, 1)) continue
    print "D\t" DS[j] "\t" DD[j] "\t" h "\t" DT[j] "\t" cls "\t" DW[j] "\t" DP[j] } }'

# --- Paths and sources ---------------------------------------------------------------------------

# _wtl_paths: WTL_SUMI / WTL_SUMG (the summaries directory from the install, and from the top of the
# work tree: "" when it is outside it), WTL_PLANI / WTL_PLANG (the plans directory, likewise)
_wtl_paths() {
  WTL_SUMI="$WIKI_SUMMARIES_REL" WTL_SUMG=""
  _wiki_abs "$WIKI_SUMMARIES_REL" || WTL_SUMG="$WIKI_PREFIX$WIKI_SUMMARIES_REL"
  WTL_PLANI="docs/second-brain/artifacts/plans" WTL_PLANG="${WIKI_PREFIX}docs/second-brain/artifacts/plans"
}
_wtl_date_of() {  # <epoch>: its UTC date (GNU date, then BSD)
  date -u -d "@$1" +%Y-%m-%d 2>/dev/null || date -u -r "$1" +%Y-%m-%d
}
_wtl_mtime() {  # <file>: its mtime, seconds
  if [ -z "$WT_STAT" ]; then if stat -c '%Y' -- / > /dev/null 2>&1; then WT_STAT=gnu; else WT_STAT=bsd; fi; fi
  if [ "$WT_STAT" = gnu ]; then stat -c '%Y' -- "$1"; else stat -f '%m' -- "$1"; fi
}
_wtl_rel_ok() {  # <var> <option> <path>: an install-relative path, one line, no ..
  local _rv="$1" p
  _wt_secret "$2 path" "$3"
  wiki_norm_rel p "$3"
  case "$p" in ''|/*|[A-Za-z]:*|..|../*|*/../*|*/..) usage_error "task import-legacy: $2 takes a path relative to the install (docs/second-brain/...)" ;; esac
  case "$p" in *"$WIKI_NL"*|*"$WIKI_TAB"*) usage_error "task import-legacy: $2 takes one path" ;; esac
  printf -v "$_rv" '%s' "$p"
}

# _wtl_branch_files <b>: $RT/l.files: "<epoch><TAB><date><TAB><kind><TAB><install path>" for each
# summary and plan added in <merge-base>..<b> (one git log), and each untracked one in b's worktree
_wtl_branch_files() {
  local b="$1" mb="" range pre="$WIKI_PREFIX" f m
  : > "$RT/l.files"
  if [ -n "$FIRST_BASE" ]; then mb="$(wiki_git merge-base "$FIRST_BASE" "refs/heads/$b" 2>/dev/null)" || mb=""; fi
  if [ -n "$mb" ]; then range="$mb..refs/heads/$b"; else range="refs/heads/$b"; fi
  set -- "$WTL_PLANG/"
  [ -n "$WTL_SUMG" ] && set -- "$@" "$WTL_SUMG/"
  TZ=UTC wiki_git log --diff-filter=A --name-only --format='@%ct %cd %H' --date=format-local:%Y-%m-%d --end-of-options "$range" -- "$@" > "$RT/l.log" ||
    internal_error "git log failed (the files added on $b)"
  WIKI_PRE="$pre" WIKI_S="$WTL_SUMG/" WIKI_P="$WTL_PLANG/" WIKI_H="$RT/l.hash" LC_ALL=C awk -v BINMODE=3 '
    /^@/ { split(substr($0, 2), h, " "); t = h[1]; d = h[2]; c = h[3]; next }
    $0 == "" { next }
    { p = $0; if (p in seen) next; seen[p] = 1; print substr(p, length(ENVIRON["WIKI_PRE"]) + 1) "\t" c >> ENVIRON["WIKI_H"]
      if (ENVIRON["WIKI_S"] != "/" && index(p, ENVIRON["WIKI_S"]) == 1 && p ~ /\.md$/) k = "summary"
      else if (index(p, ENVIRON["WIKI_P"]) == 1 && p ~ /\.md$/ && !index(substr(p, length(ENVIRON["WIKI_P"]) + 1), "/")) k = "plan"
      else next
      print t "\t" d "\t" k "\t" substr(p, length(ENVIRON["WIKI_PRE"]) + 1) }' "$RT/l.log" >> "$RT/l.files"
  [ -n "$WTL_WT" ] || return 0
  set -- "$WTL_PLANG/"
  [ -n "$WTL_SUMG" ] && set -- "$@" "$WTL_SUMG/"
  _wt_git_in "$WTL_WT" ls-files -o --exclude-standard -- "$@" > "$RT/l.untr" || internal_error "git ls-files failed in $(_wt_san_str "$WTL_WT")"
  while IFS= read -r f; do
    case "$f" in *.md) ;; *) continue ;; esac
    wiki_regular_file "$WTL_WT/$f" || continue
    m="$(_wtl_mtime "$WTL_WT/$f")" || continue
    case "$f" in "$WTL_SUMG"/*) k=summary ;; "$WTL_PLANG"/*) case "${f#"$WTL_PLANG"/}" in */*) continue ;; esac; k=plan ;; *) continue ;; esac
    printf '%s\t%s\t%s\t%s\n' "$m" "$(_wtl_date_of "$m")" "$k" "${f#"$pre"}"
  done < "$RT/l.untr" >> "$RT/l.files"
}

# _wtl_time_of <rev> <install path> <tree root or ""> : "<epoch><TAB><date>" of a file named
# explicitly: its adding commit's (on <rev>), else its mtime when untracked
_wtl_time_of() {
  local rev="$1" p="$2" root="$3" t
  t="$(TZ=UTC wiki_git log -1 --diff-filter=A --format='%ct%x09%cd%x09%H' --date=format-local:%Y-%m-%d --end-of-options "$rev" -- "$WIKI_PREFIX$p" 2>/dev/null)" || t=""
  if [ -n "$t" ]; then printf '%s\t%s\n' "$p" "${t##*"$WIKI_TAB"}" >> "$RT/l.hash"; t="${t%"$WIKI_TAB"*}"; fi
  if [ -z "$t" ] && [ -n "$root" ] && wiki_regular_file "$root/$WIKI_PREFIX$p"; then
    t="$(_wtl_mtime "$root/$WIKI_PREFIX$p")" && t="$t$WIKI_TAB$(_wtl_date_of "$t")"
  fi
  printf '%s' "$t"
}

# _wtl_read <out framed> : reads every file of $RT/l.sel ("<epoch><TAB><date><TAB><kind><TAB><path>",
# sorted) from WTL_ROOT's disk when it is set, else from WTL_REV's tree (one cat-file), framed; a summary
# of the record era (header: SOURCES) is left out, its path in $RT/l.era
_wtl_read() {
  _wtl_read_all "$RT/l.all"
  WTL_ERA="$RT/l.era" LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_FMTASK"'
    function out(   i) { if (era) print p > ENVIRON["WTL_ERA"]; else for (i = 0; i <= n; i++) print B[i]; n = -1 }
    BEGIN { n = -1; printf "" > ENVIRON["WTL_ERA"] }
    /^@\t/ { out(); split(substr($0, 3), f, "\t"); p = f[3]; n = 0; B[0] = $0; era = 0; fm = (f[1] == "summary"); next }
    { B[++n] = $0
      if (fm) { s = substr($0, 2); if (n == 1) fm = (s == "---"); else if (s == "---") fm = 0; else if (s ~ /^task:/) { era = (fmtask(s) != ""); fm = 0 } } }
    END { out() }' "$RT/l.all" > "$1" || internal_error "reading the legacy sources failed"
}
_wtl_not_era() {  # <file of "<epoch><TAB><date><TAB><kind><TAB><path>">: without the summaries _wtl_read left out
  [ -s "$RT/l.era" ] || return 0
  LC_ALL=C awk -v BINMODE=3 -F '\t' 'FILENAME == ARGV[1] { e[$0] = 1; next } !($3 == "summary" && ($4 in e))' "$RT/l.era" "$1" > "$1.era" && mv -f -- "$1.era" "$1" || internal_error "reading the legacy sources failed"
}
_wtl_read_all() {  # <out framed>: every one of them
  local out="$1" t d k p
  : > "$out"; : > "$RT/l.missing"
  if [ -n "$WTL_ROOT" ]; then
    while IFS="$WIKI_TAB" read -r t d k p; do
      [ -n "$p" ] || continue
      wiki_regular_file "$WTL_ROOT/$WIKI_PREFIX$p" || { printf '%s\n' "$p" >> "$RT/l.missing"; continue; }
      printf '@\t%s\t%s\t%s\n' "$k" "$d" "$p"
      strip_cr "$WTL_ROOT/$WIKI_PREFIX$p" | LC_ALL=C tr '\000' '\001' | LC_ALL=C sed 's/^/|/'
    done < "$RT/l.sel" > "$out" || internal_error "reading the legacy sources failed"
    return 0
  fi
  LC_ALL=C awk -v BINMODE=3 -F '\t' -v r="$WTL_REV" -v pre="$WIKI_PREFIX" '{ print r ":" pre $4 }' "$RT/l.sel" > "$RT/l.q"
  wiki_git cat-file --batch < "$RT/l.q" | LC_ALL=C tr '\000' '\001' > "$RT/l.raw"
  [ "${PIPESTATUS[*]}" = "0 0" ] || internal_error "git cat-file failed (the legacy sources)"
  WTL_MISS="$RT/l.missing" LC_ALL=C awk -v BINMODE=3 -F '\t' 'FILENAME == ARGV[1] { K[++n] = $3; D[n] = $2; P[n] = $4; next }
    need < 1 { if ($0 ~ / missing$/) { k++; print P[k] > ENVIRON["WTL_MISS"]; next }
               if ($0 ~ /^[0-9a-f]+ blob [0-9]+$/) { k++; split($0, h, " "); need = h[3] + 1; first = 1; print "@\t" K[k] "\t" D[k] "\t" P[k] }; next }
    { s = $0; need -= length(s) + 1
      if (need > 0 || s != "") { if (first) { first = 0; if (sub(/^\357\273\277/, "", s) && s ~ /^\r?$/) { if (need <= 0) need = 0; next } }
        sub(/\r$/, "", s); print "|" s }
      if (need <= 0) need = 0 }' "$RT/l.sel" "$RT/l.raw" > "$out" || internal_error "reading the legacy sources failed"
}

# --- The gate of the first record ----------------------------------------------------------------

# _wtl_branch_rules <work tree> <its branch> [<record file>]: whether a record that starts on this branch
# would take ground rules of the v0.19 kind out of force [A-H1t]. Prints nothing (none, the user declined
# the branch or each summary by its path, a record here has the branch's block, or <record file> holds them), else one line:
#   open<TAB><summary | plan><TAB><path>    in force, and no record holds them all
#   held<TAB><summary | plan><TAB><path>    another record holds each of them, in force or struck: that
#                                           record's task, not this one's, unless the user says otherwise
# The rules are those the digest shows (lib/wiki-digest.sh: _wdg_legacy): of the summaries and plans the
# branch itself added (first parent, no merge) or holds untracked, the newest summary's list, one whose
# branch: names this branch first, never another branch's nor a record-era one; else a plan's. A plan's rule
# beside a summary whose list is none counts when the import would take it; a struck line never does. Two git calls when there is no source.
_wtl_branch_rules() {
  local top="$1" br="$2" own="${3:-}" base="$HEAD_BASE" f b n best="" k p
  _wtl_paths
  [ -n "$FIRST_BASE" ] && [ -n "$WIKI_TOP_REL" ] || return 0
  if [ "refs/heads/$br" != "$HEAD_REF" ]; then
    base="$FIRST_BASE"
    case "$BASE_REFS" in *" "*|*"$WIKI_NL"*)
      for b in $BASE_REFS; do
        n="$(wiki_git rev-list --count "$b..refs/heads/$br" 2>/dev/null)" || continue
        if [ -z "$best" ] || [ "$n" -lt "$best" ]; then best="$n" base="$b"; fi
      done ;;
    esac
  fi
  set -- "$WTL_PLANG/"
  [ -n "$WTL_SUMG" ] && set -- "$@" "$WTL_SUMG/"
  : > "$RT/lg.in"
  if wiki_git rev-parse -q --verify "refs/heads/$br^{commit}" > /dev/null; then
    wiki_git log --first-parent --no-merges --no-renames --diff-filter=A --name-only --format= "$base..refs/heads/$br" -- "$@" > "$RT/lg.in" || internal_error "git log failed (the summaries and plans added on $(_wt_san_str "$br"))"
  fi
  _wt_git_in "$top" ls-files -o -- "$@" >> "$RT/lg.in" || internal_error "git ls-files failed in $(_wt_san_str "$top")"
  [ -s "$RT/lg.in" ] || return 0
  _wtl_declined > "$RT/lg.dec"
  LC_ALL=C grep -qxF -- "$br" "$RT/lg.dec" && return 0
  for f in "$top/$WIKI_TOP_REL/_tasks/"*.md; do
    wiki_regular_file "$f" && WT_CUR="$br" _wt_has_block "$f" && return 0
  done
  WIKI_PRE="$WIKI_PREFIX" WIKI_S="${WTL_SUMG:+$WTL_SUMG/}" WIKI_P="$WTL_PLANG/" LC_ALL=C awk -v BINMODE=3 '
    function direct(d) { return d != "" && index($0, d) == 1 && !index(substr($0, length(d) + 1), "/") }
    FILENAME == ARGV[1] { if (sub(/^summary:/, "")) no[$0] = 1; next }
    !/\.md$/ || s[$0]++ { next }
    { k = direct(ENVIRON["WIKI_S"]) ? "summary" : direct(ENVIRON["WIKI_P"]) ? "plan" : ""; p = substr($0, length(ENVIRON["WIKI_PRE"]) + 1)
      if (k != "" && !(k == "summary" && (p in no))) print "0\t-\t" k "\t" p }' "$RT/lg.dec" "$RT/lg.in" |
    LC_ALL=C sort -t "$WIKI_TAB" -k3,3r -k4,4r | while IFS="$WIKI_TAB" read -r n b k p; do
      ! wiki_regular_file "$top/$WIKI_PREFIX$p" || printf '%s\t%s\t%s\t%s\n' "$n" "$b" "$k" "$p"; done |
    LC_ALL=C awk -v BINMODE=3 -F '\t' '++n[$3] <= 20' > "$RT/l.sel" || internal_error "ordering the summaries and plans failed"
  [ -s "$RT/l.sel" ] || return 0
  WTL_ROOT="$top"; _wtl_read "$RT/lg.src"
  # "<summary | plan><TAB><path>", then the rules, one a line; "?<TAB><path>": the summary's list is none, and a plan has rules
  WIKI_B="$br" WTL_LGR="$RT/lg.rules" LC_ALL=C awk -v BINMODE=3 '
    function trim(s) { gsub(/[ \t]+/, " ", s); sub(/^ /, "", s); sub(/ $/, "", s); return s }
    function put() { if (item != "") { x = tolower(item); if (x !~ /^~~/ && x !~ /^[-* ]*(none|n\/a|-)?[ .]*$/) T[++m] = item }; item = "" }
    function done_(   i) { if (path == "") return
      put()
      if (on != 0 && !(kind == "summary" && ((b != "" && b != ENVIRON["WIKI_B"]) || bestb || (b == "" && best != ""))) && !(kind == "plan" && plan != "")) {
        if (kind == "summary") { best = path; bestb = (b != ""); bm = m; for (i = 1; i <= m; i++) BT[i] = T[i] }
        else if (m) { plan = path; pm = m; for (i = 1; i <= m; i++) PT[i] = T[i] } }
      path = "" }
    /^@\t/ { done_(); split(substr($0, 3), f, "\t"); kind = f[1]; path = f[3]; ln = 0; fm = 0; on = 0; lv = 0; m = 0; b = ""; item = ""; com = 0; next }
    { s = substr($0, 2); ln++ }
    ln == 1 && s == "---" { fm = 1; next }
    fm { if (s == "---") fm = 0; else if (b == "" && s ~ /^branch:/) { b = s; sub(/^branch:[ \t]*/, "", b); sub(/[ \t]+$/, "", b); if (b ~ /^".*"$/ || b ~ /^\047.*\047$/) b = substr(b, 2, length(b) - 2) }; next }
    com { if ((p = index(s, "-->")) == 0) next; s = substr(s, p + 3); com = 0 }
    { while ((p = index(s, "<!--")) > 0) { q = index(substr(s, p + 4), "-->"); if (q) s = substr(s, 1, p - 1) substr(s, p + q + 6); else { s = substr(s, 1, p - 1); com = 1; break } } }
    s ~ /^[ \t]*(```|~~~)/ { fence = !fence; next }
    !fence && s ~ /^#+ / { match(s, /^#+/); if (on == 1 && RLENGTH <= lv) { put(); on = 2 }; if (!on && s ~ /^###? Task Ground Rules/) { on = 1; lv = RLENGTH }; next }
    on != 1 { next }
    s ~ /^[-*] / { put(); item = trim(substr(s, 3)); next }
    s ~ /^[ \t]*$/ { put(); next }
    { item = (item != "" && s ~ /^[ \t]/) ? item " " trim(s) : (put() "" trim(s)) }
    END { done_(); r = ENVIRON["WTL_LGR"]; printf "" > r
      if (best != "" && bm) { print "summary\t" best; for (i = 1; i <= bm; i++) print BT[i] > r }
      else if (plan != "") { print (best != "" ? "?" : "plan") "\t" plan; for (i = 1; i <= pm; i++) print PT[i] > r } }' "$RT/lg.src" > "$RT/lg.best" || internal_error "reading the legacy sources failed"
  IFS="$WIKI_TAB" read -r k p < "$RT/lg.best" || return 0
  if [ "$k" = "?" ]; then
    k=plan
    if ( WTL_BRANCH="$br" WTL_PLAN="$p" WTL_SUMS=""; _wtl_gather ) > /dev/null 2>&1; then
      LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 == "R" && $3 == "in" { print $4 }' "$RT/l.ent" > "$RT/lg.rules"
      [ -s "$RT/lg.rules" ] || return 0
    fi
  fi
  if [ -n "$own" ] && printf '%s\n' "$own" > "$RT/lg.recs" && _wtl_held; then return 0; fi
  # any record the reader can see (its struck entries included), and the archives here
  : > "$RT/lg.recs"
  ( _wt_visible ) > /dev/null 2>&1 && LC_ALL=C awk -v BINMODE=3 -F '\t' '$2 !~ /^blob:/ { print $2 }' "$RT/vis.list" >> "$RT/lg.recs"
  [ ! -s "$RT/vis.raw" ] || printf '%s\n' "$RT/vis.raw" >> "$RT/lg.recs"
  if _wtl_held; then b=held; else b=open; fi
  printf '%s\t%s\t%s\n' "$b" "$k" "$p"
}
# _wtl_held: 0 when the records $RT/lg.recs names, and the archives of _wtl_branch_rules' work tree and this
# one, hold every rule of $RT/lg.rules (its text, whatever its ID, date, author or strike)
_wtl_held() {
  local f
  for f in "$top/$WIKI_TOP_REL/archive/tasks/"*.md "$WIKI_DIR/archive/tasks/"*.md; do wiki_regular_file "$f" && printf '%s\n' "$f"; done > "$RT/lg.arch"
  cat "$RT/lg.recs" "$RT/lg.arch" | while IFS= read -r f; do LC_ALL=C grep -a '^- \(~~\)\{0,1\}R[0-9]' "$f"; done > "$RT/lg.lines"
  LC_ALL=C awk -v BINMODE=3 '
    function core(s) { gsub(/[ \t\r]+/, " ", s); sub(/ $/, "", s); return s }
    FILENAME == ARGV[1] { s = core($0); sub(/^- (~~)?/, "", s); for (i = 0; i < 3; i++) { p = index(s, " \302\267 "); if (!p) next; s = substr(s, p + 4) }
      if ((p = index(s, "~~")) > 0) s = substr(s, 1, p - 1)
      sub(/ \(renumbered from R[0-9]+ on [0-9-]+\)$/, "", s); H[s] = 1; sub(/ \(from [0-9a-z-]+ R[0-9]+\)$/, "", s); H[s] = 1; next }
    { s = core($0); if (s ~ /^~~/) { s = substr(s, 3); if ((p = index(s, "~~")) > 0) s = substr(s, 1, p - 1) }; if (!(s in H)) { miss = 1; exit } }
    END { exit miss }' "$RT/lg.lines" "$RT/lg.rules"
}

# --- The proposal --------------------------------------------------------------------------------

# _wtl_gather: from the options, sets WTL_* (target, record, key, title) and $RT/l.ent (the parse)
_wtl_gather() {
  local b="$WTL_BRANCH" n plans p t d k pa named="$WTL_SUMS" era=""
  _wtl_paths
  WTL_WT="" WTL_ROOT="" WTL_REV="" WTL_TARGET="" WTL_TEMP=false WTL_MUST="" WTL_PLANFROM=""
  : > "$RT/l.files"; : > "$RT/l.hash"
  if [ -n "$b" ]; then
    wiki_git rev-parse -q --verify "refs/heads/$b^{commit}" > /dev/null ||
      refuse "task import-legacy: no local branch $(_wt_san_str "$b") (a remote one: git branch $(_wt_san_str "$b") <remote>/$(_wt_san_str "$b") first). Nothing was written."
    _wt_is_base_branch "$b" && refuse "task import-legacy: $(_wt_san_str "$b") is a base (bases --show); a legacy import goes into a task branch. Nothing was written."
    _wt_worktrees
    WTL_WT="$(LC_ALL=C awk -v BINMODE=3 -F '\t' -v b="refs/heads/$b" '$2 == b { print $1; exit }' < "$RT/wt.tsv")"
    WTL_REV="refs/heads/$b"
    if [ -n "$WTL_WT" ]; then WTL_ROOT="$WTL_WT" WTL_TARGET="$WTL_WT"; else WTL_TEMP=true; fi
    _wtl_branch_files "$b"
  else
    WTL_ROOT="$WIKI_TOP" WTL_REV="HEAD" WTL_TARGET="$WIKI_TOP"
    [ -n "$WTL_PLAN$WTL_SUMS" ] || usage_error "task import-legacy: name a branch (--branch <b>), a plan (--plan <path>) or summaries (--summary <path>); --scan lists the candidates"
    # the summaries of this checkout whose plan_artifact: names the plan (one grep, then exact)
    if [ -n "$WTL_PLAN" ] && [ -n "$WTL_SUMG" ] && [ -d "$WIKI_TOP/$WTL_SUMG" ]; then
      LC_ALL=C grep -rlF -- "${WTL_PLAN##*/}" "$WIKI_TOP/$WTL_SUMG" 2>/dev/null | LC_ALL=C grep '\.md$' > "$RT/l.cand" || :
      while IFS= read -r p; do
        wiki_regular_file "$p" || continue
        k="${p#"$WIKI_TOP/"}"; k="${k#"$WIKI_PREFIX"}"
        pa="$(WIKI_D="${k%/*}" LC_ALL=C awk -v BINMODE=3 '{ sub(/\r$/, "") } NR == 1 && $0 != "---" { exit } NR > 1 && $0 == "---" { exit }
          /^plan_artifact:/ { v = $0; sub(/^plan_artifact:[ \t]*/, "", v); sub(/[ \t]+$/, "", v); gsub(/^["'"'"']|["'"'"']$/, "", v)
            n = split(ENVIRON["WIKI_D"] "/" v, a, "/"); m = 0; for (i = 1; i <= n; i++) { if (a[i] == "" || a[i] == ".") continue; if (a[i] == "..") { if (m > 0) m--; continue }; o[++m] = a[i] }
            r = ""; for (i = 1; i <= m; i++) r = r (i > 1 ? "/" : "") o[i]; print r; exit }' < "$p")"
        [ "$pa" = "$WTL_PLAN" ] || continue
        case "$WIKI_NL$WTL_SUMS" in *"$WIKI_NL$k$WIKI_NL"*) continue ;; esac
        WTL_SUMS="$WTL_SUMS$k$WIKI_NL"
      done < "$RT/l.cand"
    fi
  fi
  # the plan: --plan, else the one added on the branch with a ground-rules block, else plan_artifact:
  printf '%s\n' "$WTL_SUMS" | LC_ALL=C awk -v BINMODE=3 'NF' > "$RT/l.given"
  while IFS= read -r p; do
    t="$(_wtl_time_of "$WTL_REV" "$p" "$WTL_ROOT")"
    [ -n "$t" ] || refuse "task import-legacy: --summary $(_wt_san_str "$p"): no such file on $(_wt_san_str "${b:-this checkout}"). Nothing was written."
    printf '%s\tsummary\t%s\n' "$t" "$p" >> "$RT/l.files"
    WTL_MUST="$WTL_MUST$p$WIKI_NL"
  done < "$RT/l.given"
  # the summaries keep only what they hold; plans are chosen below
  LC_ALL=C awk -v BINMODE=3 -F '\t' '$3 == "summary" && !s[$4]++' "$RT/l.files" > "$RT/l.sums"
  # a summary of the record era is no source
  cp -- "$RT/l.sums" "$RT/l.sel"; _wtl_read "$RT/l.sm"; _wtl_not_era "$RT/l.sums"
  while IFS= read -r p; do
    printf '%s' "$named" | LC_ALL=C grep -qxF -- "$p" &&
      refuse "task import-legacy: --summary $(_wt_san_str "$p") names a task record (task:), so its rules were copied from that record: read them there (task show --task <key>). Nothing was written."
    era=" (a summary that names a task record is none)"
  done < "$RT/l.era"
  # the printed command names only the summaries read
  [ -z "$era" ] || WTL_SUMS="$(printf '%s' "$WTL_SUMS" | LC_ALL=C awk -v BINMODE=3 'FILENAME == ARGV[1] { e[$0] = 1; next } !($0 in e)' "$RT/l.era" -)$WIKI_NL"
  # a plan added here and moved since (git mv): read at its path now, named so [I1]
  : > "$RT/l.files2"
  while IFS="$WIKI_TAB" read -r t d k p; do
    if [ "$k" = plan ]; then
      _wtl_plan_where "$p"
      if [ -z "$WTL_PLANAT" ]; then wiki_err "notice: the plan $(_wt_san_str "$p"), added on $(_wt_san_str "${b:-this checkout}"), is not there at any path now (deleted?); it is not read (name a plan with --plan <path>)"; continue; fi
      [ "$WTL_PLANAT" = "$p" ] || { WTL_PLANFROM="$p"; p="$WTL_PLANAT"; }
    fi
    printf '%s\t%s\t%s\t%s\n' "$t" "$d" "$k" "$p" >> "$RT/l.files2"
  done < "$RT/l.files"
  mv -f -- "$RT/l.files2" "$RT/l.files" || internal_error "reading the sources failed"
  plans="$(LC_ALL=C awk -v BINMODE=3 -F '\t' '$3 == "plan" && !s[$4]++ { print $4 }' "$RT/l.files")"
  WTL_PLANUSED=""
  if [ -n "$WTL_PLAN" ]; then
    WTL_PLANUSED="$WTL_PLAN"; WTL_MUST="$WTL_MUST$WTL_PLAN$WIKI_NL"
  elif [ -n "$plans" ]; then
    # the plans added here that hold a ground-rules block
    LC_ALL=C awk -v BINMODE=3 -F '\t' '$3 == "plan"' "$RT/l.files" | LC_ALL=C sort -t "$WIKI_TAB" -k4,4 -u > "$RT/l.sel"
    _wtl_read "$RT/l.pl"
    n="$(LC_ALL=C awk -v BINMODE=3 '/^@\t/ { p = $0; sub(/^@\t[^\t]*\t[^\t]*\t/, "", p); next } /^\|(##|###) Task Ground Rules/ && !s[p]++ { print p }' "$RT/l.pl")"
    case "$n" in
      *"$WIKI_NL"*) refuse "task import-legacy: more than one plan added on $(_wt_san_str "$b") holds a ground-rules block ($(_wt_san_str "$(printf '%s' "$n" | tr '\n' ' ')")); name one with --plan <path>. Nothing was written." ;;
      ?*) WTL_PLANUSED="$n" ;;
    esac
  fi
  if [ -z "$WTL_PLANUSED" ] && [ -s "$RT/l.sums" ]; then
    # the plan the summaries name (plan_artifact:, relative to the summary's directory)
    cp -- "$RT/l.sums" "$RT/l.sel"; _wtl_read "$RT/l.sm"
    pa="$(LC_ALL=C awk -v BINMODE=3 '/^@\t/ { split(substr($0, 3), f, "\t"); p = f[3]; d = p; sub(/\/[^\/]*$/, "", d); fm = 0; ln = 0; next }
      { s = substr($0, 2); ln++ } ln == 1 && s == "---" { fm = 1; next } fm && s == "---" { fm = 0; next }
      fm && s ~ /^plan_artifact:/ { v = s; sub(/^plan_artifact:[ \t]*/, "", v); sub(/[ \t]+$/, "", v); gsub(/^["'"'"']|["'"'"']$/, "", v); if (v == "") next
        n = split(d "/" v, a, "/"); m = 0; for (i = 1; i <= n; i++) { if (a[i] == "" || a[i] == ".") continue; if (a[i] == "..") { if (m > 0) m--; continue }; o[++m] = a[i] }
        r = ""; for (i = 1; i <= m; i++) r = r (i > 1 ? "/" : "") o[i]; if (!(r in s_)) { s_[r] = 1; print r } }' "$RT/l.sm")"
    case "$pa" in *"$WIKI_NL"*) pa="" ;; esac
    WTL_PLANUSED=""
    if [ -n "$pa" ]; then
      _wtl_plan_where "$pa"
      if [ -z "$WTL_PLANAT" ]; then
        wiki_err "notice: the summaries name the plan $(_wt_san_str "$pa") (plan_artifact:), which is not on $(_wt_san_str "${b:-this checkout}") at any path (deleted, or never committed there?); it is not read: name it with --plan <path>"
      else
        WTL_PLANUSED="$WTL_PLANAT"; [ "$WTL_PLANAT" = "$pa" ] || WTL_PLANFROM="$pa"
      fi
    fi
  fi
  # every source, oldest first (ties: the date, then the path)
  cp -- "$RT/l.sums" "$RT/l.sel"
  if [ -n "$WTL_PLANUSED" ]; then
    # the plan's time: the commit that added it (through renames), so a later edit, a reformat or
    # a git mv never moves the date its rules first appeared [N2]; an untracked plan: its mtime
    t="$(TZ=UTC wiki_git log -1 --follow --diff-filter=A --format='%ct%x09%cd' --date=format-local:%Y-%m-%d --end-of-options "$WTL_REV" -- "$WIKI_PREFIX$WTL_PLANUSED" 2>/dev/null)" || t=""
    if [ -z "$t" ] && [ -n "$WTL_ROOT" ] && wiki_regular_file "$WTL_ROOT/$WIKI_PREFIX$WTL_PLANUSED"; then
      d="$(_wtl_mtime "$WTL_ROOT/$WIKI_PREFIX$WTL_PLANUSED")" && t="$d$WIKI_TAB$(_wtl_date_of "$d")"
    fi
    if [ -z "$t" ] && wiki_git cat-file -e "$WTL_REV:$WIKI_PREFIX$WTL_PLANUSED" 2>/dev/null; then
      t="$(TZ=UTC wiki_git log -1 --format='%ct%x09%cd' --date=format-local:%Y-%m-%d --end-of-options "$WTL_REV" 2>/dev/null)" || t=""
    fi
    [ -n "$t" ] || refuse "task import-legacy: the plan $(_wt_san_str "$WTL_PLANUSED") is not on $(_wt_san_str "${b:-this checkout}"). Nothing was written."
    printf '%s\tplan\t%s\n' "$t" "$WTL_PLANUSED" >> "$RT/l.sel"
  fi
  [ -s "$RT/l.sel" ] || refuse "task import-legacy: no legacy source${b:+ on $(_wt_san_str "$b")} (no plan or summary added there$era; name them with --plan or --summary). Nothing was written."
  LC_ALL=C sort -t "$WIKI_TAB" -k1,1n -k2,2 -k4,4 "$RT/l.sel" > "$RT/l.sel2" && mv -f -- "$RT/l.sel2" "$RT/l.sel" || internal_error "ordering the sources failed"
  _wtl_read "$RT/l.src"
  if [ -s "$RT/l.missing" ]; then
    while IFS= read -r p; do
      printf '%s' "$WTL_MUST" | LC_ALL=C grep -qxF -- "$p" &&
        refuse "task import-legacy: $(_wt_san_str "$p") is not on $(_wt_san_str "${b:-this checkout}") (removed since it was added?). Nothing was written."
    done < "$RT/l.missing"
    while IFS= read -r p; do
      [ -n "$p" ] && wiki_err "notice: $(_wt_san_str "$p") is not on $(_wt_san_str "${b:-this checkout}") (removed since it was added?); it is not read$( [ "$p" = "$WTL_PLANUSED" ] && printf ' (name the plan with --plan <path>)')"
    done < "$RT/l.missing"
    LC_ALL=C awk -v BINMODE=3 -F '\t' 'FILENAME == ARGV[1] { m[$0] = 1; next } !($4 in m)' "$RT/l.missing" "$RT/l.sel" > "$RT/l.sel2" && mv -f -- "$RT/l.sel2" "$RT/l.sel" || internal_error "ordering the sources failed"
    [ -s "$RT/l.sel" ] || refuse "task import-legacy: no legacy source is left on $(_wt_san_str "${b:-this checkout}"). Nothing was written."
  fi
  WTL_TODAY="$WT_TODAY" WTL_TIMES="$RT/l.sel" WTL_PLANOLD="" LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN$_WTL_AWK_PARSE" < "$RT/l.src" > "$RT/l.ent" || internal_error "reading the legacy sources failed"
  _wtl_plan_before
  if [ -n "$WTL_PLANOLD" ]; then
    cat "$RT/l.old" "$RT/l.src" | WTL_TODAY="$WT_TODAY" WTL_TIMES="$RT/l.sel" WTL_PLANOLD="$WTL_PLANOLD" LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN$_WTL_AWK_PARSE" > "$RT/l.ent" ||
      internal_error "reading the legacy sources failed"
  fi
  if LC_ALL=C grep -q '^X	' "$RT/l.ent"; then
    p="$(LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 == "X" { print $2 " (" $3 ")"; n++ } END { }' "$RT/l.ent" | head -5 | LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN"'{ print san(u8fix($0)) }' | tr '\n' ';')"
    refuse "task import-legacy: R1-19's text checks refuse these lines, which are not imported: ${p%;} (the text is not printed). Fix them in the source (it is the user's file; reference a secret by name and location, never its value), then run again. Nothing was written."
  fi
}

# _wtl_plan_where <install path>: sets WTL_PLANAT, the plan's path on the branch now (WTL_REV's tree,
# or the worktree's disk): the path itself when it is there, else where git mv took it (the renames
# of the plans directory in WTL_REV's history, followed in order) [I1]; "" when it is at no path
_wtl_plan_where() {
  local p="$1" q
  WTL_PLANAT=""
  if { [ -n "$WTL_ROOT" ] && wiki_regular_file "$WTL_ROOT/$WIKI_PREFIX$p"; } || wiki_git cat-file -e "$WTL_REV:$WIKI_PREFIX$p" 2>/dev/null; then WTL_PLANAT="$p"; return 0; fi
  q="$(wiki_git log -M --diff-filter=R --name-status --format= --reverse --end-of-options "$WTL_REV" -- "$WTL_PLANG/" 2>/dev/null |
    WIKI_P="$WIKI_PREFIX$p" LC_ALL=C awk -v BINMODE=3 -F '\t' 'BEGIN { p = ENVIRON["WIKI_P"] } $1 ~ /^R[0-9]*$/ && $2 == p { p = $3 } END { print p }')" || q=""
  q="${q#"$WIKI_PREFIX"}"
  [ -n "$q" ] && [ "$q" != "$p" ] || return 0
  if { [ -n "$WTL_ROOT" ] && wiki_regular_file "$WTL_ROOT/$WIKI_PREFIX$q"; } || wiki_git cat-file -e "$WTL_REV:$WIKI_PREFIX$q" 2>/dev/null; then WTL_PLANAT="$q"; fi
}

# _wtl_plan_before: after a first parse, the plan's text as it was at the newest summary's commit
# [N2]: that summary's adding commit (an uncommitted summary: the branch as committed, WTL_REV), the
# plan's path there followed through renames (git log --follow); framed as a "planold" source into
# $RT/l.old, and WTL_PLANOLD set (given, absent, or "" when the newest list is no summary or there is
# no plan)
_wtl_plan_before() {
  local w c path t n
  WTL_PLANOLD=""; : > "$RT/l.old"
  [ -n "$WTL_PLANUSED" ] || return 0
  w="$(LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 == "W" { print $2; exit }' "$RT/l.ent")"
  [ -n "$w" ] || return 0
  LC_ALL=C awk -v BINMODE=3 -F '\t' -v p="$w" '$3 == "summary" && $4 == p { f = 1 } END { exit !f }' "$RT/l.sel" || return 0
  # the plan's paths through its history (git log --follow): "<time><TAB><path after that commit>"
  wiki_git log --follow --name-status --format='@%ct' --end-of-options "$WTL_REV" -- "$WIKI_PREFIX$WTL_PLANUSED" 2>/dev/null |
    LC_ALL=C awk -v BINMODE=3 -F '\t' '/^@/ { t = substr($0, 2); next } $1 ~ /^R[0-9]*$/ { print t "\t" $3; next } NF >= 2 && $1 != "D" { print t "\t" $2 }' > "$RT/l.phist" || : > "$RT/l.phist"
  # each summary's commit (an uncommitted newest summary: the branch as committed), the plan's
  # path then: the newest by time; the newest summary's -> planold, every other one -> planearly
  : > "$RT/l.pq"; : > "$RT/l.pk"
  while IFS="$WIKI_TAB" read -r t d k p; do
    [ "$k" = summary ] || continue
    c="$(LC_ALL=C awk -v BINMODE=3 -F '\t' -v p="$p" '$1 == p { print $2; exit }' "$RT/l.hash" 2>/dev/null)"
    if [ -z "$c" ]; then [ "$p" = "$w" ] || continue; c="$WTL_REV"; t=9999999999; fi
    path="$(LC_ALL=C awk -v BINMODE=3 -F '\t' -v t="$t" '$1 + 0 <= t + 0 { print $2; exit }' "$RT/l.phist")"
    [ -n "$path" ] || continue
    printf '%s:%s\n' "$c" "$path" >> "$RT/l.pq"; printf '%s\n' "$( [ "$p" = "$w" ] && echo planold || echo planearly)" >> "$RT/l.pk"
  done < "$RT/l.sel"
  WTL_PLANOLD=absent
  [ -s "$RT/l.pq" ] || return 0
  : > "$RT/l.given"
  wiki_git cat-file --batch < "$RT/l.pq" | LC_ALL=C tr '\000' '\001' | WTL_PK="$RT/l.pk" WTL_PLAN="$WTL_PLANUSED" WTL_G="$RT/l.given" LC_ALL=C awk -v BINMODE=3 '
    BEGIN { while ((r = (getline k < ENVIRON["WTL_PK"])) > 0) K[++nk] = k; if (r < 0) exit 1; need = -1 }
    need < 0 { if ($0 ~ /^[0-9a-f]+ blob [0-9]+$/) { i++; split($0, h, " "); need = h[3] + 1; printf "@\t%s\t-\t%s\n", K[i], ENVIRON["WTL_PLAN"]; if (K[i] == "planold") print "GIVEN" > ENVIRON["WTL_G"] } else if ($0 ~ / missing$/) i++; next }
    { need -= length($0) + 1; s = $0; sub(/\r$/, "", s); if (need > 0 || $0 != "") print "|" s; if (need <= 0) need = -1 }' > "$RT/l.old"
  [ "${PIPESTATUS[*]}" = "0 0 0" ] || internal_error "reading the plan at the summaries' commits failed"
  LC_ALL=C grep -q GIVEN "$RT/l.given" && WTL_PLANOLD=given
  return 0
}

# _wtl_target: the record: WTL_KEY, WTL_TITLE, WTL_EXISTS (the file in the target, or ""), WTL_DIR
# (the target's _tasks directory; "" for a temporary worktree not made yet)
_wtl_target() {
  local b="$WTL_BRANCH" t slug f n hit=""
  WTL_KEY="" WTL_TITLE="$WTL_TITLE_OPT"
  if [ -z "$WTL_TITLE" ]; then
    t="$(LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 == "T" { print $2; exit }' "$RT/l.ent")"
    [ -n "$t" ] || t="${b:-$(LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 == "S" { p = $3 } END { sub(/^.*\//, "", p); sub(/\.md$/, "", p); print p }' "$RT/l.ent")}"
    WTL_TITLE="$(utf8_cut_str 200 "$t")"
  fi
  _wt_text WTL_TITLE title "$WTL_TITLE" 200
  WTL_EXISTS=""
  if [ -n "$WTL_KEY_OPT" ]; then
    WTL_KEY="$WTL_KEY_OPT"
  elif [ -n "$b" ]; then
    # a record that continues this branch already: on the target (its worktree, else the branch)
    if [ -n "$WTL_ROOT" ] && [ -d "$WTL_ROOT/$WIKI_TOP_REL/_tasks" ]; then
      for f in "$WTL_ROOT/$WIKI_TOP_REL/_tasks/"*.md; do
        wiki_regular_file "$f" || continue
        WT_CUR="$b" _wt_has_block "$f" && hit="$hit${f##*/}$WIKI_NL"
      done
    else
      wiki_git ls-tree --name-only "refs/heads/$b" -- "$WIKI_TOP_REL/_tasks/" > "$RT/l.lst" 2>/dev/null || : > "$RT/l.lst"
      LC_ALL=C awk -v BINMODE=3 -v r="refs/heads/$b" '/\.md$/ { print r ":" $0 }' "$RT/l.lst" > "$RT/l.q2"
      if [ -s "$RT/l.q2" ]; then
        hit="$(wiki_git cat-file --batch < "$RT/l.q2" | LC_ALL=C tr '\000' '\001' | WIKI_B="### $b" LC_ALL=C awk -v BINMODE=3 'FILENAME == ARGV[1] { q[++n] = $0; next }
          /^[0-9a-f]+ blob [0-9]+$/ { k++; cp = 0; next } { sub(/\r$/, "") } /^## / { cp = ($0 == "## Continue Point") } cp && $0 == ENVIRON["WIKI_B"] { p = q[k]; sub(/^.*\//, "", p); print p }' "$RT/l.q2" -; [ "${PIPESTATUS[*]}" = "0 0 0" ])" ||
          internal_error "reading the task records on $(_wt_san_str "$b") failed"
      fi
    fi
    hit="$(printf '%s' "$hit" | LC_ALL=C awk -v BINMODE=3 'NF && !s[$0]++')"
    case "$hit" in
      *"$WIKI_NL"*) refuse "task import-legacy: more than one record continues $(_wt_san_str "$b") ($(printf '%s' "$hit" | tr '\n' ' ')); name one with --key <key>. Nothing was written." ;;
      ?*) WTL_KEY="${hit%.md}" ;;
    esac
  fi
  if [ -z "${WTL_KEY:-}" ]; then
    slug="$(_wt_slug "$WTL_TITLE")" || internal_error "deriving the slug failed"
    [ -n "$slug" ] || usage_error "task import-legacy: the title gives no slug; pass --key <YYYY-MM-DD>-<slug>"
    WTL_KEY="$WT_TODAY-$slug"
  fi
  _wt_key_ok "$WTL_KEY" || usage_error "task import-legacy: the key is not <YYYY-MM-DD>-<slug>"
  # the record in the target, when it has one
  if [ -n "$WTL_ROOT" ]; then
    f="$WTL_ROOT/$WIKI_TOP_REL/_tasks/$WTL_KEY.md"; [ -n "$WIKI_TOP_REL" ] || f="$WIKI_DIR/_tasks/$WTL_KEY.md"
    wiki_regular_file "$f" && WTL_EXISTS="$f"
  else
    if wiki_git cat-file -e "refs/heads/$b:$WIKI_TOP_REL/_tasks/$WTL_KEY.md" 2>/dev/null; then
      wiki_git cat-file blob "refs/heads/$b:$WIKI_TOP_REL/_tasks/$WTL_KEY.md" | strip_cr > "$RT/l.exist" || internal_error "reading the record on $(_wt_san_str "$b") failed"
      WTL_EXISTS="$RT/l.exist"
    fi
  fi
  if [ -z "$WTL_EXISTS" ] && _wt_taken "$WTL_KEY"; then
    n=2; while [ $n -lt 100 ] && _wt_taken "$WTL_KEY-$n"; do n=$((n + 1)); done
    refuse "task import-legacy: a record $WTL_KEY exists already elsewhere (task list shows where). If it is this task, bring it here first: task attach --task $WTL_KEY --without-legacy-rules (with --worktree or --branch), then run this again; if not, take another key: --key $WTL_KEY-$n. Nothing was written."
  fi
}

# _wtl_lines [<work tree of the target>]: the entry lines the record would gain, numbered past every
# copy's IDs, into $RT/l.lines ("<letter><TAB><line>": R, D, S for Sessions, P for the Continue Point
# line), and WTL_SET, the set ID: a hash of the key, the target, the title and those lines without
# their IDs (the IDs are given again under the key's lock when the set is written) [D11]. An entry
# the record holds, or the target's archive of the record holds (task compact), is not imported again.
_wtl_lines() {
  local root="${1:-$WTL_ROOT}" ad f
  : > "$RT/l.have"; : > "$RT/l.old"
  if [ -n "$WTL_EXISTS" ]; then entry_core < "$WTL_EXISTS" > "$RT/l.have"; strip_cr "$WTL_EXISTS" > "$RT/l.old"; fi
  if [ -n "$root" ]; then
    if [ -n "$WIKI_TOP_REL" ]; then ad="$root/$WIKI_TOP_REL/archive/tasks"; else ad="$WIKI_DIR/archive/tasks"; fi
    for f in "$ad/$WTL_KEY"-*.md; do
      _wtm_arch_name_ok "$WTL_KEY" "${f##*/}" && wiki_regular_file "$f" || continue
      strip_cr "$f" | entry_core >> "$RT/l.have" || internal_error "reading $(_wt_san_str "$f") failed"
    done
  elif [ -n "$WTL_BRANCH" ]; then
    wiki_git ls-tree --name-only "refs/heads/$WTL_BRANCH" -- "$WIKI_TOP_REL/archive/tasks/" > "$RT/l.alst" 2>/dev/null || : > "$RT/l.alst"
    LC_ALL=C awk -v BINMODE=3 -v r="refs/heads/$WTL_BRANCH" -v k="$WTL_KEY" '{ n = $0; sub(/^.*\//, "", n); if (substr(n, 1, length(k) + 1) == k "-" && substr(n, length(k) + 2) ~ /^[0-9]+\.md$/) print r ":" $0 }' "$RT/l.alst" > "$RT/l.aq"
    if [ -s "$RT/l.aq" ]; then
      wiki_git cat-file --batch < "$RT/l.aq" | LC_ALL=C tr '\000' '\001' | LC_ALL=C awk -v BINMODE=3 '/^[0-9a-f]+ blob [0-9]+$/ { print "## (archive)"; next } { print }' | entry_core >> "$RT/l.have"
      [ "${PIPESTATUS[*]}" = "0 0 0 0" ] || internal_error "reading the archives on $(_wt_san_str "$WTL_BRANCH") failed"
    fi
  fi
  WT_KEY="$WTL_KEY"
  if [ -n "$WTL_EXISTS" ]; then _wt_write_scope "$WTL_KEY" "$WTL_EXISTS"; else : > "$RT/s.framed"; fi
  _wtm_maxids "$RT/s.framed" ${WTL_EXISTS:+"$WTL_EXISTS"}
  WTL_PICKS="$WTL_PICK" WTM_MAX_R="$WTM_MAX_R" WTM_MAX_D="$WTM_MAX_D" WIKI_BR="${WTL_BRANCH:-${WT_BRANCH:-detached}}" WTL_TODAY="$WT_TODAY" \
    LC_ALL=C awk -v BINMODE=3 -F '\t' -v dot="$_WT_DOT" -v mdash="$_WT_MDASH" -v arw="$_WT_ARROW" '
    FILENAME == ARGV[1] { have[$1 "\t" $2] = 1; next }
    FILENAME == ARGV[2] { old[$0] = 1; next }
    FNR == 1 { r = ENVIRON["WTM_MAX_R"] + 0; d = ENVIRON["WTM_MAX_D"] + 0; pk = ENVIRON["WTL_PICKS"]; if (pk == "") pk = "newest"
      n = split(pk, a, /[ ,]+/); for (i = 1; i <= n; i++) if (a[i] != "") want[a[i]] = 1 }
    $1 == "R" { if (("R\t" $2 " " dot " " $4) in have) next
      if ($3 == "in") print "R\t- R" (++r) " " dot " " $2 " " dot " user " dot " " $4
      else if ($3 == "lifted") print "R\t- ~~R" (++r) " " dot " " $2 " " dot " user " dot " " $4 "~~ " mdash " lifted " $5 ": " $6
      else print "R\t- ~~R" (++r) " " dot " " $2 " " dot " user " dot " " $4 "~~ " mdash " retired before import " ENVIRON["WTL_TODAY"] ": absent from the newest list"
      next }
    $1 == "D" { nd++; if ($6 == "stays") next
      if (!($6 == "always" || ("all" in want) || (("newest" in want) && $6 == "newest") || (("d" nd) in want))) next
      if (("D\t" $3 " " dot " " $5) in have) next
      print "D\t- D" (++d) " " dot " " $3 " " dot " user " dot " " $5 " " arw " " $4; next }
    $1 == "S" { l = "- " $2 " " dot " " ENVIRON["WIKI_BR"] " " dot " " $3; if (!(l in old)) print "S\t" l; next }' "$RT/l.have" "$RT/l.old" "$RT/l.ent" > "$RT/l.lines" ||
    internal_error "numbering the imported entries failed"
  # a pick that names no decision is a usage error
  if [ -n "$WTL_PICK" ]; then
    LC_ALL=C awk -v BINMODE=3 -F '\t' -v pk="$WTL_PICK" 'FILENAME == ARGV[1] { if ($1 == "D") n++; next } END { m = split(pk, a, /[ ,]+/); for (i = 1; i <= m; i++) { x = a[i]; if (x == "" || x == "newest" || x == "all" || x == "none") continue; if (x !~ /^d[0-9]+$/ || substr(x, 2) + 0 < 1 || substr(x, 2) + 0 > n) { print x; exit 1 } } }' "$RT/l.ent" /dev/null > "$RT/l.badpick" ||
      usage_error "task import-legacy: --pick takes d<n> from --decisions (or newest, all, none); $(_wt_san_str "$(cat "$RT/l.badpick")") is none of them"
  fi
  { printf '%s\n%s\n%s\n' "$WTL_KEY" "$WTL_TARGET_LABEL" "$WTL_TITLE"
    LC_ALL=C awk -v BINMODE=3 -F '\t' '{ s = substr($0, length($1) + 2); if (match(s, /^- (~~)?[RD][0-9]+ /)) { p = substr(s, 1, RLENGTH); sub(/[RD][0-9]+ $/, "@ ", p); s = p substr(s, RLENGTH + 1) }; print $1 "\t" s }' "$RT/l.lines"; } > "$RT/l.set" ||
    internal_error "reading the imported entries failed"
  WTL_SET="$(git hash-object --stdin < "$RT/l.set")" ||
    internal_error "git hash-object failed"
  WTL_SET="$(printf '%s' "$WTL_SET" | cut -c1-12)"
}

_wtl_cmdline() {  # the command again, for the lines the proposal prints
  local o="task import-legacy"
  [ -n "$WTL_BRANCH" ] && o="$o --branch $(_wt_q "$WTL_BRANCH")"
  [ -n "$WTL_PLAN" ] && o="$o --plan $(_wt_q "$WTL_PLAN")"
  printf '%s\n' "$WTL_SUMS" | while IFS= read -r p; do [ -n "$p" ] && printf ' --summary %s' "$(_wt_q "$p")"; done > "$RT/l.sumopt"
  o="$o$(cat "$RT/l.sumopt")"
  [ -n "$WTL_KEY_OPT" ] && o="$o --key $WTL_KEY_OPT"
  [ -n "$WTL_TITLE_OPT" ] && o="$o --title $(_wt_q "$WTL_TITLE_OPT")"
  [ -n "$WTL_PICK" ] && o="$o --pick $(_wt_q "$WTL_PICK")"
  printf '%s' "$o"
}

_wtl_proposal() {
  local rel n
  rel="$(_wt_rel "$WTL_KEY")"
  echo "task import-legacy: the proposal (nothing is written until --apply):"
  if [ -n "$WTL_EXISTS" ]; then echo "  record: $rel (key $WTL_KEY, existing: what it holds is not imported again) in $WTL_TARGET_LABEL"
  else echo "  record: $rel (key $WTL_KEY, new; title: $WTL_TITLE) in $WTL_TARGET_LABEL"; fi
  echo "  sources, oldest first:"
  WTL_FROM="$WTL_PLANFROM" LC_ALL=C awk -v BINMODE=3 -F '\t' '{ print "    " $3 " " $4 " (" $2 ")" ($3 == "plan" && ENVIRON["WTL_FROM"] != "" ? ", moved from " ENVIRON["WTL_FROM"] " (git mv): read at its path now" : "") }' "$RT/l.sel" | LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN"'{ print san(u8fix($0)) }'
  n="$(LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 == "W" { print $2 ($3 + 0 > 0 ? ", and " $3 " line(s) of the plan'"'"'s block added after it" : ""); exit }' "$RT/l.ent")"
  echo "  the set in force: the newest ground-rules list, $(_wt_san_str "${n:-none (no source has a ground-rules block)}")"
  echo "  rules, as they would be written:"
  LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 == "R" { print "    " substr($0, 3); n++ } END { if (!n) print "    (none to add)" }' "$RT/l.lines"
  echo "  decisions picked ($(LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 == "D" { n++ } END { print n + 0 }' "$RT/l.ent") in the summaries; task import-legacy ... --decisions lists them by session):"
  LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 == "D" { print "    " substr($0, 3); n++ } END { if (!n) print "    (none to add)" }' "$RT/l.lines"
  echo "  sessions:"
  LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 == "S" { print "    " substr($0, 3); n++ } END { if (!n) print "    (none)" }' "$RT/l.lines"
  echo "  set: $WTL_SET"
  echo "Show this to the user; on their confirmation of this exact set:"
  echo "  $(_wtl_cmdline) --apply $WTL_SET$( [ "$WTL_TEMP" = true ] && echo " --commit")"
  [ "$WTL_TEMP" = true ] && echo "  ($(_wt_san_str "$WTL_BRANCH") has no worktree: the record goes through a temporary worktree, so --apply needs --commit, the docs(memory) commit, which is the user's consent too)" ||
    { [ -z "$WTL_BRANCH" ] || echo "  (add --commit to make the docs(memory) commit as well, when the user agrees)"; }
  if [ -n "$WTL_SUMS" ] && [ -z "$WTL_PLAN" ] && [ -s "$RT/l.sumopt" ]; then echo "  If the user declines: task import-legacy$(cat "$RT/l.sumopt") --decline"
  elif [ -n "$WTL_BRANCH" ]; then echo "  If the user declines: task import-legacy --branch $(_wt_q "$WTL_BRANCH") --decline"; fi
}

_wtl_decisions() {
  echo "task import-legacy: the decisions of the summaries, by session (x: picked; always: imported whatever is picked; stays: session-scoped, it stays in its summary):"
  _wtl_decisions_list | LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN"'{ print san(u8fix($0)) }'
  echo "pick with --pick d1,d3 (or newest, all, none), then show the proposal again: $(_wtl_cmdline)"
}
_wtl_decisions_list() {  # the listing itself (every line through san() by the caller) [D9]
  WTL_PICKS="${WTL_PICK:-newest}" LC_ALL=C awk -v BINMODE=3 -F '\t' -v arw="$_WT_ARROW" '
    BEGIN { n = split(ENVIRON["WTL_PICKS"], a, /[ ,]+/); for (i = 1; i <= n; i++) if (a[i] != "") want[a[i]] = 1 }
    $1 == "S" { s++; sd[s] = $2; sp[s] = $3; next }
    $1 == "D" { k++; if ($2 != last) { last = $2; print "## session " $3 " (" sp[$2 + 0] ")" }
      m = ($6 == "stays") ? "stays " : ($6 == "always") ? "always" : (("all" in want) || (("newest" in want) && $6 == "newest") || (("d" k) in want)) ? "[x]   " : "[ ]   "
      print "  " m " d" k " " $5 " " arw " " $4 }
    END { if (!k) print "  (no decisions in the summaries)" }' "$RT/l.ent"
}

# --- apply ---------------------------------------------------------------------------------------

# _wtl_tmpwt_drop: the temporary worktree goes: git worktree remove (no hook runs), else its files
# and its own administrative directory, never another worktree's (no repository-wide prune) [D11]
_wtl_tmpwt_drop() {
  [ -n "${WTL_TMPWT:-}" ] || return 0
  if ! wiki_git worktree remove --force -- "$WTL_TMPWT" > /dev/null 2>&1; then
    rm -rf -- "$WTL_TMPWT"
    [ -n "${WTL_TMPADMIN:-}" ] && [ -d "$WTL_TMPADMIN" ] && rm -rf -- "$WTL_TMPADMIN"
  fi
  [ -n "${WTL_TMPPARENT:-}" ] && rmdir -- "$WTL_TMPPARENT" 2>/dev/null
  WTL_TMPWT="" WTL_TMPADMIN="" WTL_TMPPARENT=""
}
_wtl_exit() {  # the EXIT trap while a temporary worktree exists: it goes, then R1-19's trap runs
  local rc=$?
  _wtl_tmpwt_drop
  (exit "$rc"); _wt_on_exit
}
# _wtl_git_hooks <dir> <args>...: git -C <dir> as the user runs it, the repository's hooks included
# (the --commit: pre-commit and commit-msg run, as for any commit of the user's) [D11]
_wtl_git_hooks() {
  local d="$1"; shift
  ( unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_PREFIX GIT_CONFIG
    GIT_LITERAL_PATHSPECS=1 exec git -C "$d" -c core.fsmonitor=false -c core.quotepath=off "$@" )
}

_wtl_apply() {
  local rel tdir tfile l line ckp out err cp kept
  rel="$(_wt_rel "$WTL_KEY")"
  if [ "$WTL_TEMP" = true ] && [ "$WTL_COMMIT" != true ]; then
    refuse "task import-legacy: $(_wt_san_str "$WTL_BRANCH") has no worktree, so the record goes through a temporary one, which is removed afterwards: --apply needs --commit (the docs(memory) commit; the user's consent), or check the branch out first (git worktree add <path> $(_wt_san_str "$WTL_BRANCH")). Nothing was written."
  fi
  if ! LC_ALL=C grep -q '^[RDS]	' "$RT/l.lines" && [ -n "$WTL_EXISTS" ]; then
    echo "task import-legacy: nothing to write: $rel holds every entry of the set already"
    return 0
  fi
  _wt_lock "$WTL_KEY"
  if [ "$WTL_TEMP" = true ]; then
    # outside this run's temporary directory (a failed --commit keeps it, with the record); git
    # worktree add runs with hooks off (a post-checkout hook must never re-index the wiki) [D11]
    WTL_TMPPARENT="$(mktemp -d "${TMPDIR:-/tmp}/sumela-import.XXXXXX")" && [ -d "$WTL_TMPPARENT" ] ||
      internal_error "cannot create a temporary directory for the worktree of $(_wt_san_str "$WTL_BRANCH")"
    WTL_TMPWT="$WTL_TMPPARENT/wt"
    trap '_wtl_exit' EXIT
    wiki_git worktree add -q -- "$WTL_TMPWT" "$WTL_BRANCH" > "$RT/l.wt.err" 2>&1 ||
      { cat "$RT/l.wt.err" >&2; internal_error "git worktree add failed (a temporary worktree of $(_wt_san_str "$WTL_BRANCH"))"; }
    WTL_TMPADMIN="$(_wt_git_in "$WTL_TMPWT" rev-parse --absolute-git-dir 2>/dev/null)" || WTL_TMPADMIN=""
    case "$WTL_TMPADMIN" in */worktrees/*) ;; *) WTL_TMPADMIN="" ;; esac
    tdir="$(_wt_git_in "$WTL_TMPWT" rev-parse --show-toplevel)" || internal_error "the temporary worktree cannot be read"
  else
    tdir="$WTL_TARGET"
  fi
  if [ -n "$WIKI_TOP_REL" ]; then tfile="$tdir/$rel"; else tfile="$WIKI_DIR/_tasks/$WTL_KEY.md"; fi
  WT_KEY="$WTL_KEY" WT_FILE="$tfile"
  [ "$tdir" != "$WIKI_TOP" ] && WT_FILE_TOP="$tdir"
  _wt_no_links_here "$WTL_KEY"
  ckp="$(LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 == "C" { print $2; exit }' "$RT/l.ent")"
  # under the key's lock: the set again, from the record as it is now, its IDs given past every
  # copy's IDs as they are now; another set than the one confirmed: exit 3 [D11]
  if [ -e "$tfile" ]; then WTL_EXISTS="$tfile"; elif [ "$WTL_TEMP" = true ]; then WTL_EXISTS=""; fi
  WT_SCOPE_KEY=""
  _wtl_lines "$tdir"
  [ "$WTL_SET" = "$WTL_APPLY" ] || refuse "task import-legacy: $(_wt_san_str "$rel") changed while this ran (another write?): the set is $WTL_SET now. Show the proposal again ($(_wtl_cmdline)) and confirm it with the user. Nothing was written."
  if [ -e "$tfile" ]; then
    _wt_begin_write
    [ "$(_wt_fm_get "$RT/w.0" task)" = "$WTL_KEY" ] || [ -z "$(_wt_fm_get "$RT/w.0" task)" ] || refuse "task import-legacy: $(_wt_san_str "$tfile") names another task; nothing was written"
  else
    _wt_me
    [ -n "$WT_ME" ] || refuse "task import-legacy: no developer key (sumela.devKey is not set), so the record would have no owner_key. Set it once: choose a key with the user (team key --detect proposes two), then run team key --write <key>; if focus files or task records of that key exist already, it asks you to confirm with the user that they are theirs (team key --write <key> --confirm). Nothing was written."
    printf '%s' "$WT_ME" | LC_ALL=C grep -Eq '^[a-z0-9][a-z0-9-]*$' && [ ${#WT_ME} -le 40 ] ||
      refuse "task import-legacy: sumela.devKey is not a key of [a-z0-9-] (at most 40). Nothing was written."
    _wt_taken "$WTL_KEY" && [ "$WTL_TEMP" = true ] && [ -z "$WTL_EXISTS" ] && refuse "task import-legacy: $WTL_KEY was taken meanwhile; run again. Nothing was written."
    cp="$(wiki_git config --get user.name)" || cp=""
    cp="$(printf '%s' "$cp" | LC_ALL=C tr '\000-\037\177' ' ')"; [ -n "$cp" ] || cp="$WT_ME"
    _wt_render "$WTL_KEY" "$WTL_TITLE" "$cp" "$WT_ME" "$WT_NOW" > "$RT/w.0" || internal_error "rendering the template failed"
    WT_STEP=0 WT_CHECKS="" WT_ALLOWS=""
    rm -f -- "$RT/w.raw"
    _wt_check "task: $WTL_KEY"
    for l in "## Task Ground Rules" "## Task Decisions" "## Open Questions" "## Agent Notes" "## Continue Point" "## Sessions" "## Close-out"; do _wt_check "$l"; done
    [ -n "$WTL_PLANUSED" ] && { _wt_step _wt_x_fm plan "$WTL_PLANUSED"; _wt_check "plan: $WTL_PLANUSED"; }
  fi
  while IFS="$WIKI_TAB" read -r l line; do
    case "$l" in
      R) _wt_step _wt_x_insert "## Task Ground Rules" "$line" ;;
      D) _wt_step _wt_x_insert "## Task Decisions" "$line" ;;
      S) LC_ALL=C grep -qxF -- "$line" "$(_wt_cur)" && continue; _wt_step _wt_x_insert "## Sessions" "$line" ;;
      *) continue ;;
    esac
    _wt_check "$line"
  done < "$RT/l.lines"
  if [ -n "$WTL_BRANCH" ] && ! WT_CUR="$WTL_BRANCH" _wt_has_block "$(_wt_cur)"; then
    line="- $WT_NOW $_WT_DOT imported from v0.19 (task import-legacy); next step not recorded yet $_WT_DOT checkpoint: ${WTL_PLANUSED:+$WTL_PLANUSED }${ckp:--}"
    [ -z "$ckp" ] && line="- $WT_NOW $_WT_DOT imported from v0.19 (task import-legacy); next step not recorded yet $_WT_DOT checkpoint: -"
    _wt_step _wt_x_cp "$WTL_BRANCH" "$line"
    _wt_check "### $WTL_BRANCH"; _wt_check "$line"
  fi
  mkdir -p -- "${tfile%/*}" || internal_error "cannot create $(_wt_san_str "${tfile%/*}")"
  _wt_no_links_here "$WTL_KEY"
  _wt_finish
  echo "task import-legacy: wrote $(LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 == "R" { r++ } $1 == "D" { d++ } END { print r + 0 " rules and " d + 0 " decisions" }' "$RT/l.lines") into $(_wt_san_str "$tfile") (set $WTL_SET)"
  # visible from that worktree [RU-I4]
  out="$("${BASH:-bash}" "$WIKI_TOOL" -C "$tdir" task show --task "$WTL_KEY" 2> "$RT/l.show.err")" ||
    { cat "$RT/l.show.err" >&2; internal_error "the record was written to $(_wt_san_str "$tfile"), but sumela-wiki.sh -C $(_wt_san_str "$tdir") task show --task $WTL_KEY does not find it"; }
  case "$out" in "task $WTL_KEY $_WT_DOT "*) ;; *) internal_error "the record was written, but task show -C $(_wt_san_str "$tdir") --task $WTL_KEY shows another record" ;; esac
  echo "verified: sumela-wiki.sh -C $(_wt_q "$tdir") task show --task $WTL_KEY finds it"
  if [ "$WTL_COMMIT" = true ]; then
    _wt_git_in "$tdir" add -- "$rel" || internal_error "the record is written, but git add failed (git's message is above)"
    if ! _wtl_git_hooks "$tdir" commit -q -m "docs(memory): import legacy task ground rules into $WTL_KEY" -- "$rel"; then
      wiki_err "task import-legacy: the record is written, but the docs(memory) commit failed (a hook, or signing: git's message is above); the record stays written and uncommitted. Commit it when that is fixed:"
      [ "$WTL_TEMP" = true ] || wiki_err "  git -C $(_wt_q "$tdir") commit -m $(_wt_q "docs(memory): import legacy task ground rules into $WTL_KEY") -- $(_wt_q "$rel")"
      if [ "$WTL_TEMP" = true ]; then
        # the only copy of the record: kept where no temporary-file cleanup reaches it, under the
        # repository's own git directory (git worktree move: no hook runs) [N7]
        kept="$(wiki_git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)/sumela-import/${WTL_TMPPARENT##*/}"
        if mkdir -p -- "${kept%/*}" && wiki_git worktree move "$WTL_TMPWT" "$kept" > /dev/null 2>&1; then
          rmdir -- "$WTL_TMPPARENT" 2>/dev/null; tdir="$kept"
        else kept="$tdir"; fi
        wiki_err "  the worktree of $(_wt_san_str "$WTL_BRANCH") that holds it is kept at $(_wt_q "$kept"); commit there:"
        wiki_err "  git -C $(_wt_q "$kept") commit -m $(_wt_q "docs(memory): import legacy task ground rules into $WTL_KEY") -- $(_wt_q "$rel")"
        wiki_err "  then remove it: git worktree remove $(_wt_q "$kept")"
        WTL_TMPWT="" WTL_TMPADMIN="" WTL_TMPPARENT=""
        trap '_wt_on_exit' EXIT
      fi
      internal_error "the docs(memory) commit failed; the record is written, uncommitted (above)"
    fi
    echo "committed on $(_wt_san_str "${WTL_BRANCH:-the current branch}"): docs(memory): import legacy task ground rules into $WTL_KEY"
  else
    echo "memory commit (with the user's consent):"
    echo "  git -C $(_wt_q "$tdir") add -- $(_wt_q "$rel") && git -C $(_wt_q "$tdir") commit -m $(_wt_q "docs(memory): import legacy task ground rules into $WTL_KEY") -- $(_wt_q "$rel")"
  fi
  if [ "$WTL_TEMP" = true ]; then
    _wtl_tmpwt_drop
    trap '_wt_on_exit' EXIT
  fi
  return 0
}

# _wtl_kept: the branch's worktree is one a failed --commit kept (<git common dir>/sumela-import/<id>)
# and it holds this record uncommitted [I4]: says so; with --commit, commits it there (the
# repository's hooks run) and removes the kept worktree (no hook, no repository-wide prune; never
# with --force: a worktree holding other uncommitted files stays where it is, named, and only the
# clean-up is skipped), returning 0 (done); without, prints the command that commits it and returns
# 1 (go on). The kept record was confirmed and written under its own set ID (the --apply that
# failed to commit it), so --commit here finishes that earlier confirmed write: the set ID the
# later --apply gives is not checked against it.
_wtl_kept() {
  local cd rel kept
  [ -n "$WTL_WT" ] || return 1
  cd="$(wiki_git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 1
  case "$WTL_WT" in "$cd"/sumela-import/*) ;; *) return 1 ;; esac
  rel="$(_wt_rel "$WTL_KEY")"; kept="$WTL_WT"
  [ -n "$(_wt_git_in "$kept" status --porcelain --untracked-files=all -- "$rel" 2>/dev/null)" ] || return 1
  echo "task import-legacy: the record a failed --commit left is in $(_wt_q "$kept") (the kept worktree of $(_wt_san_str "$WTL_BRANCH")), uncommitted"
  if [ "$WTL_COMMIT" != true ]; then
    echo "  commit it there: git -C $(_wt_q "$kept") add -- $(_wt_q "$rel") && git -C $(_wt_q "$kept") commit -m $(_wt_q "docs(memory): import legacy task ground rules into $WTL_KEY") -- $(_wt_q "$rel")"
    echo "  (or run task import-legacy --branch $(_wt_q "$WTL_BRANCH") --apply <the set ID> --commit), then git worktree remove $(_wt_q "$kept")"
    return 1
  fi
  _wt_git_in "$kept" add -- "$rel" || internal_error "git add failed in $(_wt_san_str "$kept") (git's message is above)"
  if ! _wtl_git_hooks "$kept" commit -q -m "docs(memory): import legacy task ground rules into $WTL_KEY" -- "$rel"; then
    wiki_err "task import-legacy: the docs(memory) commit failed again (a hook, or signing: git's message is above); the record stays in $(_wt_q "$kept"), uncommitted"
    internal_error "the docs(memory) commit failed; the record is written, uncommitted (above)"
  fi
  echo "committed on $(_wt_san_str "$WTL_BRANCH"): docs(memory): import legacy task ground rules into $WTL_KEY"
  if ! wiki_git worktree remove -- "$kept" > /dev/null 2>&1; then
    wiki_err "notice: the kept worktree $(_wt_q "$kept") stays where it is: it holds other uncommitted files, which git worktree remove keeps (check them, then: git worktree remove $(_wt_q "$kept"))"
  fi
  rmdir -- "$cd/sumela-import" 2>/dev/null
  return 0
}

# --- scan ----------------------------------------------------------------------------------------

_wtl_declined() {  # prints what the user declined (the developer's state directory): a branch, or "summary:<path>" (no branch name holds a ":")
  local lib="$WIKI_TOOL_ROOT/scripts/lib/sumela-state.sh" d
  [ -f "$lib" ] || return 0
  command -v sumela_state_dir > /dev/null 2>&1 || . "$lib" 2>/dev/null || return 0
  d="$(sumela_state_dir --root "$WIKI_ROOT" 2>/dev/null)" || return 0
  [ -f "$d/task-legacy-declined" ] && LC_ALL=C cut -f2 "$d/task-legacy-declined"
  return 0
}

_wtl_decline() {
  local lib="$WIKI_TOOL_ROOT/scripts/lib/sumela-state.sh"
  local p b
  [ -n "$WTL_BRANCH$WTL_SUMS" ] && [ -z "$WTL_PLAN" ] || usage_error "task import-legacy: --decline goes with --branch <b> or --summary <path>"
  [ -z "$WTL_BRANCH" ] || wiki_git rev-parse -q --verify "refs/heads/$WTL_BRANCH^{commit}" > /dev/null || refuse "task import-legacy: no local branch $(_wt_san_str "$WTL_BRANCH"). Nothing was written."
  [ -f "$lib" ] || internal_error "$lib is missing (the developer's state directory records a declined branch)"
  command -v sumela_state_dir > /dev/null 2>&1 || . "$lib" || internal_error "$lib cannot be read"
  # every summary named is one the scan can list: in a worktree, or on the first base
  _wtl_paths
  _wt_worktrees
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    case "$p" in "$WTL_SUMI"/?*.md) ;; *) refuse "task import-legacy: --decline takes a summary of $(_wt_san_str "$WTL_SUMI")/, as --scan prints it, not $(_wt_san_str "$p"). Nothing was written." ;; esac
    if wiki_regular_file "$WIKI_ROOT/$p" || { [ -n "$FIRST_BASE" ] && wiki_git cat-file -e "$FIRST_BASE:$WIKI_PREFIX$p" 2> /dev/null; }; then continue; fi
    while IFS="$WIKI_TAB" read -r b _; do wiki_regular_file "$b/$WIKI_PREFIX$p" && continue 2; done < "$RT/wt.tsv"
    refuse "task import-legacy: there is no summary $(_wt_san_str "$p") here, in another worktree or on the base. Nothing was written."
  done <<EOF
$WTL_SUMS
EOF
  # with a summary, --branch only says where it lies (the scan prints both): the branch's other sources stay open
  { [ -z "$WTL_BRANCH" ] || [ -n "$WTL_SUMS" ] || printf '%s\t%s\n' "$WT_NOW" "$WTL_BRANCH"
    printf '%s' "$WTL_SUMS" | while IFS= read -r p; do printf '%s\tsummary:%s\n' "$WT_NOW" "$p"; done
  } | sumela_state_write --root "$WIKI_ROOT" --append task-legacy-declined ||
    internal_error "recording what the user declined failed"
  { [ -z "$WTL_BRANCH" ] || [ -n "$WTL_SUMS" ] || printf '%s\n' "$WTL_BRANCH"; printf '%s' "$WTL_SUMS"; } | while IFS= read -r p; do
    echo "task import-legacy: $(_wt_san_str "$p") is recorded as declined; --scan and task list --legacy-pending leave it out. Nothing else was written."
  done
}

_wtl_named() {  # record texts on stdin: each plan: value, and each path a "## Sessions" line ends with
  LC_ALL=C awk -v BINMODE=3 '{ sub(/\r$/, "") }
    /^plan:/ { sub(/^plan:[ \t]*/, ""); sub(/[ \t]+$/, ""); if ($0 != "") print; next }
    /^- [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] \302\267 .*\.md$/ { while ((p = index($0, " \302\267 ")) > 0) $0 = substr($0, p + 4); print }'
}
# _wtl_scan [--mine]: the candidates (header)
_wtl_scan() {
  local mine="$1" cut cutd b mb tip wt n dec me f m d rules listed=""
  _wtl_paths
  cut="$(( $(date -u +%s) - 30 * 86400 ))"; cutd="$(_wt_days_ago 30)"
  _wt_me
  me="$(wiki_git config --get user.name)" || me=""
  dec="$(_wtl_declined)"
  _wt_worktrees
  : > "$RT/sc.out"
  wiki_bases_load || internal_error "cannot read the bases (git's message is above)"
  # 1. local branches merged into no base, committed within 30 days
  wiki_candidate_refs_load || internal_error "cannot list the candidate refs (git's message is above)"
  printf '%s\n' "$WIKI_CANDIDATES" | LC_ALL=C sed -n 's|^refs/heads/||p' > "$RT/sc.br"
  while IFS= read -r b; do
    [ -n "$b" ] || continue
    _wt_is_base_branch "$b" && continue
    printf '%s\n' "$dec" | LC_ALL=C grep -qxF -- "$b" && continue
    WTL_WT="$(LC_ALL=C awk -v BINMODE=3 -F '\t' -v r="refs/heads/$b" '$2 == r { print $1; exit }' < "$RT/wt.tsv")"
    _wtl_branch_files "$b"
    [ -s "$RT/l.files" ] || continue
    LC_ALL=C sort -t "$WIKI_TAB" -k1,1n "$RT/l.files" > "$RT/l.sel"
    if [ -n "$WTL_WT" ]; then WTL_ROOT="$WTL_WT"; else WTL_ROOT=""; WTL_REV="refs/heads/$b"; fi
    _wtl_read "$RT/sc.src"; _wtl_not_era "$RT/l.files"
    n="$(LC_ALL=C awk -v BINMODE=3 '/^@\t/ { r = 0; next } /^\|(##|###) Task Ground Rules/ { r = 1; next } /^\|(#|##|###) / { r = 0; next } r && /^\|[-*] / && tolower($0) !~ /^\|[-*] none\.?[ \t]*$/ { n++ } END { print n + 0 }' "$RT/sc.src")"
    [ "$n" -gt 0 ] || continue
    # a record continues it already?
    if [ -n "$WTL_WT" ] && [ -d "$WTL_WT/$WIKI_TOP_REL/_tasks" ]; then
      f=""; for m in "$WTL_WT/$WIKI_TOP_REL/_tasks/"*.md; do wiki_regular_file "$m" && WT_CUR="$b" _wt_has_block "$m" && f=1; done
      [ -z "$f" ] || continue
    fi
    if wiki_git ls-tree --name-only "refs/heads/$b" -- "$WIKI_TOP_REL/_tasks/" 2>/dev/null | LC_ALL=C awk -v BINMODE=3 -v r="refs/heads/$b" '/\.md$/ { print r ":" $0 }' > "$RT/sc.q" && [ -s "$RT/sc.q" ]; then
      wiki_git cat-file --batch < "$RT/sc.q" | LC_ALL=C tr '\000' '\001' | WIKI_B="### $b" LC_ALL=C awk -v BINMODE=3 '{ sub(/\r$/, "") } /^## / { cp = ($0 == "## Continue Point") } cp && $0 == ENVIRON["WIKI_B"] { f = 1 } END { exit f ? 10 : 0 }'
      case "${PIPESTATUS[*]}" in "0 0 0") ;; "0 0 10") continue ;; *) internal_error "reading the task records on $(_wt_san_str "$b") failed" ;; esac
    fi
    d="$(LC_ALL=C sort -t "$WIKI_TAB" -k1,1n "$RT/l.files" | tail -1 | cut -f2)"
    listed="$listed$b$WIKI_NL"
    printf 'branch %s %s %s legacy source(s) with %s rule line(s), newest %s %s task import-legacy --branch %s (declined: the same with --decline)\n' "$b" "$_WT_DOT" "$(LC_ALL=C awk -v BINMODE=3 'END { print NR }' "$RT/l.files")" "$n" "$d" "$_WT_DOT" "$(_wt_q "$b")" >> "$RT/sc.out"
  done < "$RT/sc.br"
  # what the records name: their plans, and the summaries under ## Sessions (imported, or of the record's own era)
  if [ -n "$FIRST_BASE" ]; then _wt_visible > /dev/null 2>&1 || :; fi
  { [ ! -f "$RT/vis.raw" ] || cat "$RT/vis.raw"
    for f in "$WIKI_DIR/_tasks/"*.md; do ! wiki_regular_file "$f" || { cat "$f"; echo; }; done; } | _wtl_named > "$RT/sc.named"
  # 2. untracked summaries in other worktrees
  if [ -n "$WTL_SUMG" ]; then
    while IFS="$WIKI_TAB" read -r wt b; do
      [ -n "$wt" ] && [ "$wt" != "$WIKI_TOP" ] || continue
      case "$b" in refs/heads/*) printf '%s\n%s' "$dec" "$listed" | LC_ALL=C grep -qxF -- "${b#refs/heads/}" && continue ;; esac
      _wt_git_in "$wt" ls-files -o --exclude-standard -- "$WTL_SUMG/" 2>/dev/null | while IFS= read -r f; do
        case "$f" in *.md) ;; *) continue ;; esac
        wiki_regular_file "$wt/$f" || continue
        printf '%s\n' "$dec" | LC_ALL=C grep -qxF -- "summary:${f#"$WIKI_PREFIX"}" && continue
        { cat "$RT/sc.named"; for m in "$wt/$WIKI_TOP_REL/_tasks/"*.md; do ! wiki_regular_file "$m" || _wtl_named < "$m"; done; } | LC_ALL=C grep -qxF -- "${f#"$WIKI_PREFIX"}" && continue
        LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_FMTASK"'{ sub(/\r$/, "") } NR == 1 { if ($0 != "---") exit; next } $0 == "---" { exit } /^task:/ { e = (fmtask($0) != ""); exit } END { exit !e }' < "$wt/$f" && continue
        m="$(_wtl_mtime "$wt/$f")" || continue
        [ "$m" -ge "$cut" ] || continue
        n="$(LC_ALL=C awk -v BINMODE=3 '{ sub(/\r$/, "") } /^(##|###) Task Ground Rules/ { r = 1; next } /^(#|##|###) / { r = 0; next } r && /^[-*] / && tolower($0) !~ /^[-*] none\.?[ \t]*$/ { n++ } END { print n + 0 }' < "$wt/$f")"
        [ "$n" -gt 0 ] || continue
        if [ "$mine" = true ]; then LC_ALL=C grep -qxF -- "developer: $me" "$wt/$f" || continue; fi
        printf 'worktree summary %s (worktree %s) %s %s rule line(s) %s task import-legacy%s --summary %s (declined: the same with --decline)\n' "${f#"$WIKI_PREFIX"}" "$wt" "$_WT_DOT" "$n" "$_WT_DOT" "$( [ "$b" != - ] && printf -- ' --branch %s' "$(_wt_q "${b#refs/heads/}")")" "$(_wt_q "${f#"$WIKI_PREFIX"}")"
      done
    done < "$RT/wt.tsv" >> "$RT/sc.out"
  fi
  # 3 and 4. plans and summaries on the first base, dated within 30 days, that no record names
  if [ -n "$FIRST_BASE" ]; then
    printf '%s\n' "$dec" | LC_ALL=C sed -n 's/^summary://p' >> "$RT/sc.named"
    set -- "$WTL_PLANG/"
    [ -n "$WTL_SUMG" ] && set -- "$@" "$WTL_SUMG/"
    wiki_git ls-tree -r --name-only "$FIRST_BASE" -- "$@" > "$RT/sc.base" 2>/dev/null || : > "$RT/sc.base"
    WIKI_CUT="$cutd" WIKI_S="$WTL_SUMG/" WIKI_P="$WTL_PLANG/" LC_ALL=C awk -v BINMODE=3 '{ n = $0; sub(/^.*\//, "", n); d = substr(n, 1, 10)
        if (n !~ /\.md$/ || d !~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$/ || d < ENVIRON["WIKI_CUT"]) next
        k = (index($0, ENVIRON["WIKI_P"]) == 1 && !index(substr($0, length(ENVIRON["WIKI_P"]) + 1), "/")) ? "plan" : (ENVIRON["WIKI_S"] != "/" && index($0, ENVIRON["WIKI_S"]) == 1) ? "summary" : ""
        if (k != "") print k "\t" $0 }' "$RT/sc.base" > "$RT/sc.bf"
    if [ -s "$RT/sc.bf" ]; then
      LC_ALL=C awk -v BINMODE=3 -F '\t' -v r="$FIRST_BASE" '{ print r ":" $2 }' "$RT/sc.bf" > "$RT/sc.bq"
      wiki_git cat-file --batch < "$RT/sc.bq" | LC_ALL=C tr '\000' '\001' | WIKI_ME="$me" WIKI_MINE="$mine" WIKI_PRE="$WIKI_PREFIX" WIKI_DOT="$_WT_DOT" LC_ALL=C awk -v BINMODE=3 -F '\t' "$_WT_AWK_FMTASK"'
        FILENAME == ARGV[1] { named[$0] = 1; next }
        FILENAME == ARGV[2] { K[++nf] = $1; P[nf] = substr($2, length(ENVIRON["WIKI_PRE"]) + 1); next }
        function out(   ok, line) { if (k < 1) return; ok = (rules > 0)
          if (K[k] == "plan") { if (named[P[k]] || ENVIRON["WIKI_MINE"] == "true") ok = 0; line = "plan " P[k] " " ENVIRON["WIKI_DOT"] " " rules " rule line(s) " ENVIRON["WIKI_DOT"] " task import-legacy --plan " P[k] }
          else { if (era) ok = 0; if (dev != ENVIRON["WIKI_ME"]) ok = 0; if (pa != "" && named[pa]) ok = 0; if (named[P[k]]) ok = 0
            line = "summary " P[k] " " ENVIRON["WIKI_DOT"] " " rules " rule line(s) " ENVIRON["WIKI_DOT"] " task import-legacy --summary " P[k] " (declined: the same with --decline)" }
          if (ok) print line }
        /^[0-9a-f]+ blob [0-9]+$/ { out(); k++; rules = 0; r = 0; fm = 0; ln = 0; dev = ""; pa = ""; era = 0; tk = 0; next }
        { s = $0; sub(/\r$/, "", s); ln++ }
        ln == 1 && s == "---" { fm = 1; next }
        fm { if (s == "---") { fm = 0; next }; if (s ~ /^task:/ && !tk++) era = (fmtask(s) != ""); if (s ~ /^developer:/) { dev = s; sub(/^developer:[ \t]*/, "", dev) }
             if (s ~ /^plan_artifact:/) { v = s; sub(/^plan_artifact:[ \t]*/, "", v); sub(/^(\.\.\/)+/, "", v); if (v ~ /^artifacts\//) v = "docs/second-brain/" v; pa = v }; next }
        s ~ /^(##|###) Task Ground Rules/ { r = 1; next }
        s ~ /^(#|##|###) / { r = 0; next }
        r && s ~ /^[-*] / && tolower(s) !~ /^[-*] none\.?[ \t]*$/ { rules++ }
        END { out() }' "$RT/sc.named" "$RT/sc.bf" - >> "$RT/sc.out"
      [ "${PIPESTATUS[*]}" = "0 0 0" ] || internal_error "git cat-file failed (the legacy sources of the base)"
    fi
  fi
  if [ -s "$RT/sc.out" ]; then LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN"'{ print san(u8fix($0)) }' "$RT/sc.out"; else echo "(none)"; fi
}

wiki_task_legacy_pending() {  # [--mine]: task list --legacy-pending (lib/wiki-task.sh routes it here)
  local mine=false
  [ "${1:-}" = --mine ] && mine=true
  _wt_need_git
  [ -n "$WIKI_TOP_REL" ] || { echo "(none)"; return 0; }
  wiki_rt; _wt_clock
  _wtl_scan "$mine"
}

# --- Entry point ---------------------------------------------------------------------------------

wiki_task_legacy_main() {
  local a end=false scan=false mine=false decisions=false decline=false
  WTL_BRANCH="" WTL_PLAN="" WTL_SUMS="" WTL_KEY_OPT="" WTL_TITLE_OPT="" WTL_PICK="" WTL_APPLY="" WTL_COMMIT=false WTL_TMPWT=""
  while [ $# -gt 0 ]; do
    a="$1"; shift
    [ "$end" = true ] && usage_error "task import-legacy: takes options only"
    case "$a" in
      --) end=true ;;
      -C) usage_error "task: -C goes before task: sumela-wiki -C <dir> task import-legacy ..." ;;
      --scan) scan=true ;;
      --mine) mine=true ;;
      --decisions) decisions=true ;;
      --decline) decline=true ;;
      --commit) WTL_COMMIT=true ;;
      --branch|--plan|--summary|--key|--task|--title|--pick|--apply)
        [ $# -ge 1 ] && [ -n "$1" ] || usage_error "task import-legacy: $a needs a value"
        case "$a" in
          --branch) [ -z "$WTL_BRANCH" ] || usage_error "task import-legacy: --branch is given twice"
                    _wt_secret branch "$1"
                    case "$1" in -*|*..*|*[!A-Za-z0-9._/@+-]*) usage_error "task import-legacy: --branch takes a branch name" ;; esac
                    WTL_BRANCH="$1" ;;
          --plan) [ -z "$WTL_PLAN" ] || usage_error "task import-legacy: --plan is given twice"; _wtl_rel_ok WTL_PLAN --plan "$1" ;;
          --summary) _wtl_rel_ok a --summary "$1"; WTL_SUMS="$WTL_SUMS$a$WIKI_NL" ;;
          --key|--task) _wt_key_ok "$1" || usage_error "task import-legacy: $a takes a task key (<YYYY-MM-DD>-<slug>)"; WTL_KEY_OPT="$1" ;;
          --title) WTL_TITLE_OPT="$1" ;;
          --pick) WTL_PICK="$1" ;;
          --apply) case "$1" in [0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]) ;; *) usage_error "task import-legacy: --apply takes the set ID the proposal printed (12 hex digits)" ;; esac
                   WTL_APPLY="$1" ;;
        esac
        shift ;;
      *) usage_error "task import-legacy: an unknown argument (--scan, --branch, --plan, --summary, --key, --title, --decisions, --pick, --apply, --commit, --decline)" ;;
    esac
  done
  [ "$WTL_COMMIT" = false ] || [ -n "$WTL_APPLY" ] || usage_error "task import-legacy: --commit goes with --apply <set ID>"
  [ "$WTL_COMMIT" = false ] || [ -n "$WTL_BRANCH" ] || usage_error "task import-legacy: --commit goes with --branch (a record of this checkout is untracked until it has a branch)"
  _wt_need_git
  wiki_rt; _wt_clock; wiki_budgets_load
  if [ "$scan" = true ]; then
    [ -z "$WTL_BRANCH$WTL_PLAN$WTL_SUMS$WTL_APPLY" ] || usage_error "task import-legacy: --scan takes --mine only"
    [ -n "$WIKI_TOP_REL" ] || { echo "(none)"; return 0; }
    _wtl_scan "$mine"; return 0
  fi
  [ "$mine" = false ] || usage_error "task import-legacy: --mine goes with --scan"
  [ -n "$WIKI_TOP_REL" ] || refuse "task import-legacy: the wiki is not inside this work tree; there is no branch to import from. Nothing was written."
  wiki_bases_load || internal_error "cannot read the bases (git's message is above)"
  _wt_branch_state
  if [ "$decline" = true ]; then _wtl_decline; return 0; fi
  _wtl_gather
  if [ "$decisions" = true ]; then _wtl_decisions; return 0; fi
  _wtl_target
  if [ "$WTL_TEMP" = true ]; then WTL_TARGET_LABEL="a temporary worktree of $WTL_BRANCH (removed after the commit)"
  elif [ -n "$WTL_BRANCH" ]; then WTL_TARGET_LABEL="worktree $WTL_TARGET (branch $WTL_BRANCH)"
  else WTL_TARGET_LABEL="this checkout (untracked until the task has a branch)"; fi
  WTL_TARGET_LABEL="$(_wt_san_str "$WTL_TARGET_LABEL")"
  _wtl_kept && return 0
  _wtl_lines
  if [ -n "$WTL_EXISTS" ] && ! LC_ALL=C grep -q '^[RDS]	' "$RT/l.lines"; then
    echo "task import-legacy: $(_wt_rel "$WTL_KEY") holds everything the legacy sources hold (in $WTL_TARGET_LABEL); nothing to import"
    return 0
  fi
  if [ -z "$WTL_APPLY" ]; then _wtl_proposal; return 0; fi
  [ "$WTL_APPLY" = "$WTL_SET" ] || refuse "task import-legacy: the set changed since it was shown (--apply $WTL_APPLY; it is $WTL_SET now: a source, an option or another copy changed). Show the proposal again ($(_wtl_cmdline)) and confirm it with the user. Nothing was written."
  _wtl_apply
}
