# shellcheck shell=bash
# -----------------------------------------------------------------------------
# lib/wiki-task-merge.sh - sumela-wiki.sh task merge, verify-merge and compact (R1-19b): task
# records across branches [D-U4]. Sourced by lib/wiki-task.sh (wiki_task_merge_main), which has
# loaded wiki-common.sh, wiki-bases.sh and its own helpers; it uses R1-19's internals (the module
# header of lib/wiki-task.sh is the contract they keep). PowerShell runs every command here through
# Git Bash (lib/wiki-task.ps1). Keep it bash 3.2 compatible; every awk, sed, sort or cut that
# compares or cuts text runs under LC_ALL=C; awk is POSIX (BSD, GNU and mawk read it alike).
#
# THE MERGE (one algorithm for every command below; merge_postcheck checks it last, exactly).
#   Two copies of one task (same file name and same created:; owner_key is no part of the
#   identity, so a handover stays one task) are ordered by R1-19's capped rank (the 11th field of
#   _wt_fields: the derived updated, every stamp capped at now), then by the blob hash of each
#   text (the higher first): the first is "newer", the other "older"; equal ranks are a "tie".
#   The output depends on the two texts only, never on which copy is named first (but task:, and
#   a stub whose archive is not readable: see below, which go by which copy is this checkout's),
#   and merging a result with either input again changes nothing: merge(a, b) == merge(b, a) and
#   merge(merge(a, b), a) == merge(a, b) [D7].
#     Entries        (## Task Ground Rules R, ## Task Decisions D, ## Open Questions Q, ## Agent
#                    Notes N): each entry line is read as R1-19's parse() reads it. Its identity
#                    is its letter, its date and its text: the ID, a strike and its suffix, <by>,
#                    a decision's trailing " → <home>" and a " (renumbered from <ID> on <date>)"
#                    suffix aside; a stub's identity is its archived line's. Each copy's lines
#                    are ROWS, one per (ID, identity) [F1]: two IDs one copy holds apart are two
#                    entries (R1-19 made them so: a rule lifted, then reinstated the same day,
#                    shares the struck one's identity), but for two rows of one identity both in
#                    force (R1-19 never writes that: an entry in force is never restated), which
#                    are one row under the lower ID. A row of one copy pairs with the other copy's
#                    row of the same ID and identity; rows still unpaired pair with the other
#                    copy's rows of their identity under other IDs, in ID order (a renumbering, an
#                    ID another clone took): one entry [D1]. An entry is written once, as R1-19's
#                    per-field representative: struck when any of its lines is struck or stubbed
#                    (a strike only ever adds: no lifted rule comes back), the user's when any
#                    line is. Its home [F2]: the side that changed it since the common base (both
#                    changed: the more promoted; no base: the more promoted, named: "kept <home>;
#                    the other copy had ..." or "took <home>; this checkout had ..."); R1-19's task
#                    home may move a home back (AD declined), which a merge keeps. Two different
#                    strike texts: the first in byte order is the strike, every other one a
#                    Close-out line "- <UTC> · also struck · <ID>: <strike text>" (named) [D3].
#                    Its ID: a compacted stub's (never renumbered: its archive names it); else the
#                    highest ID a renumbering gave it; else its lowest ID. An entry first takes an
#                    ID no other entry wants; an ID two entries want goes to stubs first, then to
#                    renumbered ones, then to the entry of the earliest date (its allocation),
#                    then of the smaller identity; an entry left without an ID is renumbered to
#                    the next free ID of its letter (above the highest ID of every copy of the
#                    task: R1-19's R-6 scope, stubs, the archives and the Close-out lines below
#                    included) with " (renumbered from <ID> on <date>)" at the end of its text
#                    (inside the strike), and one Close-out line "- <UTC> · renumbered ·
#                    <ID>→<new>" per renumbering (R1-21 shows it). An ID an entry leaves behind
#                    (one entry under two IDs, now one) gets the same Close-out line, "R5→R3" [N6],
#                    and the output names it; R1-19's next ID never hands out an ID such a line
#                    names. A strike text naming a renumbered ID ("superseded by D2") is not
#                    rewritten (a documented limit). Entries are written in ID order.
#     Stubs          "- ~~R7~~ → archive/tasks/<key>-<n>.md" (task compact): struck, its ID
#                    reserved, its identity the archived line's (archive/tasks/<key>-<n>.md of
#                    this checkout, or of the other copy's worktree or tree). A full line of that
#                    identity, struck or not, pairs with the stub: it is never written again (no
#                    resurrection). One stub per ID: the lowest archive number when two copies
#                    stubbed it into different archives (both files are kept) [D2]. The other
#                    copy's stub whose archive cannot be read, while a full line holds that ID:
#                    the full line is kept (named in the output); this checkout's own such stub:
#                    exit 3, nothing written (whether they are one entry cannot be told). Two
#                    different archived entries stubbed under one ID, or one archive name holding
#                    different entries under a stub's ID in the two copies [N3]: exit 3.
#     Frontmatter    every key either copy has, in the order of the copy with more keys; task:
#                    always this checkout's (never the other copy's) [D8]; created: the earlier.
#                    A value that differs: with a common base (--resolve's stage :1:, --from's
#                    merge base) the side that changed it; else the newer copy's (a tie: the
#                    greater value); --repair: this checkout's [N4]. The output names each. A copy
#                    with a key twice: exit 3.
#     Continue Point one "### <branch>" block per branch of either copy, sorted by branch. Each
#                    side's line of a block is its newest stamped "- " line; the newest of the two
#                    (a tie: the greater text) is the block's line and the older one goes (the
#                    Continue Point is replaced in place). Every other line of a block (no stamp,
#                    a second line) stays, after it [D3].
#     Sessions and Close-out: every line of either copy, sorted by date (stamp), then by text; a
#                    Sessions line this checkout's archive holds (task compact moved it) is not
#                    written again [D10]. Two exactly equal lines in one copy are one (R1-19 never
#                    writes the same Sessions or Close-out line twice).
#     Every other line (the title, prose, a section the template lacks): each region's lines in
#                    the order of the copy with more of them, then the other copy's lines it
#                    lacks, exact text. Sections in the template's order, then the others.
#   merge_postcheck <a> <b> <merged> [<archive lines>] then checks, from the files alone, that the
#   merged text holds every heading of a and b; every row of a and of b, paired as above with a
#   row of the merged text (a stub through its archive), whose strike it keeps, whose user's
#   confirmation it keeps, whose home it does not demote (but to the other copy's, when there was
#   a base), and whose strike texts it keeps (as a strike or an "also struck" line); every
#   Continue Point line but a replaced older block line; every other non-blank line; every
#   frontmatter key, task: a's, created the earlier, each value one copy's, no key twice; no
#   identity in force under two IDs; a Close-out line per new renumbering. A failure writes nothing and exits 1: "task merge would lose lines:" and
#   each line (san()). A merge whose text holds the same lines as this checkout's copy, section by
#   section, writes nothing ("nothing to merge"): a record R1-19 wrote is a fixed point. entry_core
#   prints each entry's identity ("<letter><TAB><date> · <text><TAB><ID>"; a stub:
#   "<letter><TAB>~~<ID>~~<TAB><ID>").
#
# TEXT SAFETY. A line that enters this checkout from another copy (a merge side, a parent of a
#   merge, either conflict stage, a hand-written line of a conflicted file, an archive) passes
#   R1-19's input rules before anything is written: textbad (a control character, bytes that are
#   not UTF-8, an invisible character, a secret shape), an entry text of at most 380 B and a
#   strike reason of at most 300 B (its verb and date aside), no "~~" inside either, a heading of
#   at most 200 B and any line of at most 1000 B. One that fails exits 3, naming the copy, its
#   line number and the entry ID or the section (san()), never the text. During a rebase the
#   stages swap sides, so both stages are checked (every line stage :1: lacks). A merge never
#   writes a line it was refused, and never drops one silently. Lines this checkout's copy holds
#   already are not checked again (R1-19 prints them through san()).
#
# COMMANDS (the global -C goes before `task`; --task <key> names the record; "--" ends options):
#   merge --task <key> --from <where>
#       Merges the copy named <where> (exactly as `task show --task <key> --copies` prints it; a
#       name of an unmerged ref outside that listing is found too) into this checkout's copy,
#       under the key's lock (R1-19's _wt_lock, _wt_begin_write, _wt_finish), against the copy at
#       the merge base of HEAD and <where>'s commit as the common base [F2]. An archive file a
#       stub taken from <where> names comes into this checkout's archive/tasks/ with it [D10]:
#       only the entry lines the merged stubs name, with the frontmatter and the headings they
#       need (a file of that name already here gets those it lacks) [N3]. Prints what came in, what was
#       renumbered, and the memory commit (the record and those archives); commits nothing. This
#       checkout's copy itself, or a copy that adds nothing: "nothing to merge" (exit 0). No copy
#       here: exit 3 (task attach brings one). <where> holding another task (its created
#       differs): that copy is written beside this one as <key>-<owner_key>.md (else <key>-<n>.md,
#       the first free), its task: line set to that key: two tasks, both kept.
#   merge --resolve [--task <key>]
#       During a git merge (or rebase, cherry-pick) that left task records conflicted: for each
#       (or the one named), merges stages :2: and :3: as above (:1: the common base), writes the
#       result over the conflicted file under the key's lock and stages it (git add). Every check
#       runs before the first write, for every record and archive, and the lock of every key the
#       run writes (an add/add's new key too: chosen, then found free again under its lock) is
#       taken first, in key order, and held to the end: exit 3 means nothing was written [D6].
#       Refused: a record or archive deleted on one side; a line written by hand
#       into the conflicted file (in neither stage) that is not a new entry [N1]: not a
#       well-formed entry line in its own section, a stub, a line R1-19's input rules refuse,
#       one whose identity or text (R1-19's own normalization, lib/wiki-task.sh's ftbody: the
#       backlink " (from <key> <ID>)" aside) the stages or the archives hold (a struck one: the
#       refusal names task rule "<text>" --reinstate; a strike, a confirmation or a home changed
#       by hand: task lift, task confirm, task home), one under an ID another entry holds, or one
#       under an ID a renumbering took away (idsof, as R1-19's next ID reads them). The message
#       names the line's number in the conflicted file. A new entry written by hand is merged as
#       a third side and listed in the output (a rule with a loosening word: W24, as task rule
#       prints it). Add/add of two tasks (created differs): ours stays, theirs is
#       written as <key>-<owner_key>.md (as above), both staged; another write that takes that
#       key while --resolve runs makes it exit 3 before anything is written ("run it again"). A
#       conflicted archive file (archive/tasks/<key>-<n>.md, two compactions) is resolved to the
#       union of its two stages. It commits nothing: git merge --continue (or git commit) is the
#       user's. The merged texts of every record and archive (an add/add's other task under its new
#       key too) enter the index in ONE git update-index, before any file is written: when it fails (an
#       index.lock another program holds), nothing was staged or written, and the same command runs again.
#       Once it is through, git merge --continue commits every line of both sides, whatever happens to
#       the files: a write that fails then exits 1, names the files that still hold the old text and the
#       git checkout that puts the staged text there.
#       A documented limit: the IDs a renumbering gives are chosen while the merge is computed,
#       before the locks are taken (only an add/add's new key is checked again under its lock). A
#       write in another worktree at that moment can take the same ID, so one ID means two
#       entries across the copies; the merge that joins them renumbers one, with its Close-out
#       line, and nothing is lost.
#   merge --repair <key>
#       Joins into this checkout's copy, newest first, the parents' copies of every merge in
#       HEAD's history that verify-merge reports for <key> and that this copy has not repaired
#       yet (a loss this copy still lacks) [D5], each against that merge's own copy as the base:
#       this checkout's frontmatter and homes stand [N4, F2], but the home a reported loss names,
#       restored from the parent that holds it (one output line, naming that base) [M2, M4]; then
#       dedupes it (one row per identity in force; different entries under one ID renumbered).
#       The output names every home change and every ID that leaves the record. Writes the
#       working tree, for a docs(memory) commit (printed, never run). Every reported loss held
#       already and no ID twice: "nothing to repair" (exit 0). A parent holding another task
#       under the key (created differs) is skipped, and named.
#   verify-merge [--unrepaired] <rev-range> | <rev>...
#       A range (an argument holding "..") checks every merge commit in it; bare revisions check
#       those commits only (post-commit's HEAD after an amend); --unrepaired alone checks every merge in HEAD's
#       history (what --repair reads) [R1-21 review: A13]. For each merge that touched a record under
#       _tasks/, against each parent's copy, row by row (THE MERGE's rows and pairing) [D4, F1]:
#       a parent's row (R, D, Q or N) is lost when no row of the merge's copy pairs with it (a
#       stub by its archived line); its strike is lost when its paired row is in force (judged
#       per ID: a reinstated entry beside the struck one is no loss); its confirmation when the
#       user's row is the agent's there; its home when it is less promoted there, unless the
#       merge took it from another parent that changed it since the merge base [F2], or when it
#       is more promoted there, as another parent has it, while this parent moved it back since
#       the merge base (a move back a host UI dropped) [M2]. A record
#       the merge deleted loses every entry; an add/add of two tasks is followed to the
#       <key>-<...>.md the merge added. Prints, on stdout, per merge and record:
#         record <key> lost <IDs> in <merge>
#         record <key> lost the strike of <IDs> in <merge>
#         record <key> lost the confirmation of <IDs> in <merge>
#         record <key> lost the home of <IDs> in <merge>
#         record <key> holds <IDs> more than once after <merge>     (an ID twice no parent had twice)
#         record <key> holds one entry as <IDs> after <merge>       (one identity in force twice)
#       with " (repaired)" at the end when this checkout's working copy of the record (and its
#       archives) already holds what the line names; --unrepaired prints only the lines without
#       it (what R1-21's digest, R1-22's lint and R1-22b's hooks show). <merge> is git's
#       abbreviated hash. Exit 0 whenever it could read (it reports; lint and the hooks decide
#       how to show it), 1 when git fails. Cost: one git log (after one git rev-list for a range:
#       wiki_task_merges says why), one git diff-tree --stdin and one
#       git cat-file --batch, however many merges (the archives a merge changed come in the same
#       diff-tree and cat-file); only when a row needs it, a second read [N5]: an archive the
#       merge did not change (a stub's identity) and the merge base of a home in question (the
#       parents' homes differ; one git merge-base per such merge, one more cat-file in all).
#   compact [<key>] [--task <key>]
#       Moves, verbatim, every struck entry whose strike is older than 7 days (the rules lifted in
#       the last 7 days stay: show --rules and --handoff-block print them) and the Sessions lines
#       beyond the newest 10 (by date) to <wiki>/archive/tasks/<key>-<n>.md and leaves one stub
#       per moved entry, in its place: "- ~~R1~~ → archive/tasks/<key>-<n>.md". <n>: the archive
#       another copy's stub already names for the same entries when this checkout has no file of
#       that name [D2]; else one more than any archive of <key> here or named by a stub in any
#       copy. The ID stays reserved (next ID, every reader of R1-19 reads a stub as a struck
#       entry), and the stub names the archive, a file to read. <wiki> is the wiki
#       R1-19's _tasks/ lives in (WIKI_PATH, default docs/second-brain/wiki in a consumer
#       install). The archive is written first (a new file, read back), then the record (R1-19's
#       write path); if the record's write fails, the archive goes, but never once the record
#       names it. A record with an ID twice is refused (task merge --repair first). Prints the
#       memory commit for both files. The archive's frontmatter says type: task-archive: catalog
#       and task list never read it as a record; search reads it with --deep (R1-18's archive/).
#
# Exit: 0 done (or nothing to do, said on stdout); 1 internal error, a merge that would lose a
# line, a write that did not land; 2 usage; 3 refused, nothing written.
# -----------------------------------------------------------------------------

# Shared helpers of the merge, its postcheck, the text checks and compact (they load U8, SAN, CUT
# and ENT first). Archive lines come framed: a line "\001F <file name> <here|there>" opens each
# archive file (here: this checkout's own archives, whose Sessions lines never come back).
_WTM_AWK_LIB='
function blank(s) { return s ~ /^[ \t]*$/ }
function idnum(id) { return substr(id, 2) + 0 }
function fmkey(s,   k) { k = s; sub(/:.*$/, "", k); return k }
function fmval(s,   v) { v = s; if (index(v, ":")) sub(/^[^:]*:[ \t]*/, "", v); else v = ""; sub(/[ \t]+$/, "", v); return v }
function cstamp(s) { return (s ~ /^- [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z/) ? substr(s, 3, 20) : "" }
function isstub(s) { return s ~ /^- ~~[RDQN][0-9]+~~/ }
function bodyof(s, st,   p) { if (!st) return substr(s, 3); p = lasttilde(s); return p ? substr(s, 5, p - 5) : substr(s, 5) }
function rsufof(s, st,   b) { if (isstub(s)) return ""; b = bodyof(s, st); return match(b, / \(renumbered from [RDQN][0-9]+ on [0-9-]+\)$/) ? substr(b, RSTART) : "" }
function renof(s, st,   r) { r = rsufof(s, st); if (r == "") return ""; r = substr(r, 19); sub(/ .*$/, "", r); return r }
function strikeof(s,   p) { if (s !~ /^- ~~/ || isstub(s)) return ""; p = lasttilde(s); return p ? substr(s, p + 7) : "" }
function stubfile(s,   t) { t = s; if (!sub(/^- ~~[RDQN][0-9]+~~ .*archive\/tasks\//, "", t)) return ""; return t }
function anum(f,   t) { t = f; sub(/\.md$/, "", t); sub(/^.*-/, "", t); return t + 0 }
function sortkey(s) { return (cstamp(s) != "") ? cstamp(s) : (s ~ /^- [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/) ? substr(s, 3, 10) : "" }
function alsoparse(s,   t) { A_ID = ""; A_SUF = ""
  if (s !~ /^- [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z \302\267 also struck \302\267 [RDQN][0-9]+: /) return 0
  t = substr(s, 24); sub(/^\302\267 also struck \302\267 /, "", t); A_ID = t; sub(/:.*$/, "", A_ID); A_SUF = substr(t, length(A_ID) + 3); return 1 }
function renparse(s,   t) { R_FROM = ""; R_TO = ""
  if (s !~ /^- [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z \302\267 renumbered \302\267 [RDQN][0-9]+\342\206\222[RDQN][0-9]+$/) return 0
  t = s; sub(/^.* renumbered \302\267 /, "", t); R_FROM = t; sub(/\342\206\222.*$/, "", R_FROM); R_TO = substr(t, length(R_FROM) + 4); return 1 }
function load(sd, f,   s, n) { n = 0; if (f != "") { while (more_(getline s < f)) { sub(/\r$/, "", s); if (n == 0) sub(/^\357\273\277/, "", s); TX[sd, ++n] = s }; close(f) }; NTX[sd] = n }
function side(sd,   n, i, s, cur, k, seen) {
  n = NTX[sd]; HASFM[sd] = 0; FMN[sd] = 0; FMDUP[sd] = ""; i = 1; split("", seen)
  if (n >= 1 && TX[sd, 1] == "---") {
    for (k = 2; k <= n; k++) if (TX[sd, k] == "---") break
    if (k <= n) { HASFM[sd] = 1
      for (i = 2; i < k; i++) { s = TX[sd, i]; FML[sd, ++FMN[sd]] = s; if (fmkey(s) in seen) { if (index(" " FMDUP[sd] " ", " " fmkey(s) " ") == 0) FMDUP[sd] = FMDUP[sd] (FMDUP[sd] == "" ? "" : " ") fmkey(s) }; seen[fmkey(s)] = 1 }
      i = k + 1 } }
  NSEC[sd] = 0; SECN[sd, 0] = 0; SECH[sd, 0] = ""; cur = 0
  for (; i <= n; i++) { s = TX[sd, i]
    if (s ~ /^## /) { if ((sd, s) in SIDX) cur = SIDX[sd, s]; else { cur = ++NSEC[sd]; SIDX[sd, s] = cur; SECH[sd, cur] = s; SECN[sd, cur] = 0 }; continue }
    SECL[sd, cur, ++SECN[sd, cur]] = s } }
function fmget(sd, key,   i) { for (i = 1; i <= FMN[sd]; i++) if (fmkey(FML[sd, i]) == key) return fmval(FML[sd, i]); return "" }
function fmhas(sd, key,   i) { for (i = 1; i <= FMN[sd]; i++) if (fmkey(FML[sd, i]) == key) return 1; return 0 }
function fmline(sd, key,   i) { for (i = 1; i <= FMN[sd]; i++) if (fmkey(FML[sd, i]) == key) return FML[sd, i]; return "" }
function archives(sd,   i, s, lt, sec, af, ah, t) { af = ""; ah = "here"
  for (i = 1; i <= NTX[sd]; i++) { s = TX[sd, i]
    if (substr(s, 1, 3) == "\001F ") { t = substr(s, 4); ah = t; sub(/^.* /, "", ah); af = t; sub(/ [^ ]*$/, "", af); AFN[af] = 1; FRAMED = 1; lt = ""; sec = ""; continue }
    if (s ~ /^## /) { sec = s; lt = letter(s); continue }
    if (sec == "## Sessions" && ah == "here" && s ~ /^- /) ARSESS[s] = 1
    if (!isentry(s, lt)) continue
    parse(s, lt); if (P_STUB) continue
    if (idnum(P_ID) > MAXI[lt] + 0) MAXI[lt] = idnum(P_ID)
    if (!((af, lt, P_ID) in ARCH)) { ARCH[af, lt, P_ID] = P_IDENT; ARSUF[af, lt, P_ID] = strikeof(s) }
    else if (ARCH[af, lt, P_ID] != P_IDENT) ARAMB[af, lt, P_ID] = 1
    if (!((lt, P_ID, P_IDENT) in ARSEEN)) { ARSEEN[lt, P_ID, P_IDENT] = 1; ARN[lt, P_ID]++; ARANY[lt, P_ID] = P_IDENT; ARANYSUF[lt, P_ID] = strikeof(s) } } }
# stubident(L, id, stub line, strict): the archived identity the stub names ("" when it cannot be
# told: the file holds two entries under that ID, or, strict, the file named is not among the
# archives read; archive lines given without file frames hold every file)
function stubident(L, id, s, strict,   f) { f = stubfile(s); STUBSUF = ""; STUBAMB = 0
  if ((f, L, id) in ARAMB) { STUBAMB = 1; return "" }
  if ((f, L, id) in ARCH) { STUBSUF = ARSUF[f, L, id]; return ARCH[f, L, id] }
  if (strict && FRAMED && !(f in AFN)) return ""
  if (ARN[L, id] + 0 == 1) { STUBSUF = ARANYSUF[L, id]; return ARANY[L, id] }
  return "" }
function mainline(sd, j, b,   i, s, cur, best, bt, t) { best = ""; bt = ""; cur = ""
  for (i = 1; i <= SECN[sd, j]; i++) { s = SECL[sd, j, i]
    if (s ~ /^### /) { cur = substr(s, 5); continue }
    if (blank(s)) { cur = ""; continue }
    if (cur == b && s ~ /^- / && cstamp(s) != "") { t = cstamp(s); if (best == "" || (t "") > (bt "") || (t == bt && (s "") > (best ""))) { best = s; bt = t } } }
  return best }
# linebad(line, section, letter): why the line breaks R1-19 input rules ("" when it does not)
function linebad(s, sec, lt,   w, v) {
  w = textbad(s); if (w != "") return w
  if (s ~ /^##/ && length(s) > 200) return "a heading over 200 B"
  if (length(s) > 1000) return "a line over 1000 B"
  if (lt != "" && isentry(s, lt) && !isstub(s)) { parse(s, lt)
    if (length(P_TXT) > 380) return "an entry text over 380 B"
    if (index(P_TXT, "~~")) return "\"~~\" inside an entry text"
    if (P_ST) { v = strikeof(s); if (length(v) > 340) return "a strike reason over 300 B"; if (index(v, "~~")) return "\"~~\" inside a strike reason" }
    else if (index(s, "~~")) return "\"~~\" inside an entry text" }
  return "" }
# THE ROWS [F1]: a copy'"'"'s entry lines as rows, one per (letter, ID, identity); a stub'"'"'s identity
# is its archived line'"'"'s (sid; "" when it cannot be told). In-force rows of one identity under two
# IDs in one copy are one row, under the lowest ID (R1-19 never writes that: an entry in force is
# never restated); a struck row and an in-force row of one identity (a reinstatement: R1-19 made
# them two entries) stay two.
function etadd(t, L, s, sid,   ident, k, n) {
  parse(s, L); ident = P_STUB ? sid : P_IDENT
  k = t SUBSEP L SUBSEP P_ID SUBSEP (ident == "" ? "?" : "=" ident)
  if (!(k in EIX)) { n = ++EN[t]; EIX[k] = n; EL[t, n] = L; EID[t, n] = P_ID; EX[t, n] = ident; EU[t, n] = (ident == ""); EIDS[t, n] = P_ID; ELIVE[t, n] = 1 }
  n = EIX[k]; ELN[t, n, ++ENL[t, n]] = s
  if (P_STUB || P_ST) ELIVE[t, n] = 0
  return n }
function etfold(t,   n, m, k) { EFOLDS[t] = 0
  for (n = 1; n <= EN[t]; n++) { if (!ELIVE[t, n] || EU[t, n]) continue; k = t SUBSEP EL[t, n] SUBSEP EX[t, n]
    if (!(k in EFIRST)) { EFIRST[k] = n; continue }
    m = EFIRST[k]; EFOLDS[t]++
    if (idnum(EID[t, n]) < idnum(EID[t, m])) { EFIRST[k] = n; efold(t, m, n) } else efold(t, n, m) } }
function efold(t, from, to,   i) { EDEAD[t, from] = to; EIDS[t, to] = EIDS[t, to] " " EIDS[t, from]
  for (i = 1; i <= ENL[t, from]; i++) ELN[t, to, ++ENL[t, to]] = ELN[t, from, i] }
function etalive(t, n) { while ((t, n) in EDEAD) n = EDEAD[t, n]; return n }
# ematch(a, b, p): pairs the rows of copy a with those of copy b: the same ID and identity first;
# then, for the rows still unpaired on both sides, one identity under different IDs, in ID order.
# PA[p, n] = m (a'"'"'s row n is b'"'"'s row m), PB[p, m] = n.
function ematch(a, b, p,   n, m, k, i, c, ids, q, r, x, y) {
  for (n = 1; n <= EN[a]; n++) { if ((a, n) in EDEAD) continue
    c = split(EIDS[a, n], ids, " ")
    for (i = 1; i <= c; i++) { k = b SUBSEP EL[a, n] SUBSEP ids[i] SUBSEP (EU[a, n] ? "?" : "=" EX[a, n])
      if (!(k in EIX)) continue
      m = etalive(b, EIX[k]); if ((p, m) in PB) continue
      PA[p, n] = m; PB[p, m] = n; break } }
  for (n = 1; n <= EN[a]; n++) if (!((a, n) in EDEAD) && !((p, n) in PA) && !EU[a, n]) { k = EL[a, n] SUBSEP EX[a, n]
    if (!((p, k) in UKS)) { UKS[p, k] = 1; UKL[p, ++UKN[p]] = k }; UA[p, k, ++UAN[p, k]] = n }
  for (m = 1; m <= EN[b]; m++) if (!((b, m) in EDEAD) && !((p, m) in PB) && !EU[b, m]) { k = EL[b, m] SUBSEP EX[b, m]
    if (!((p, k) in UKS)) { UKS[p, k] = 1; UKL[p, ++UKN[p]] = k }; UB[p, k, ++UBN[p, k]] = m }
  for (q = 1; q <= UKN[p]; q++) { k = UKL[p, q]; esort(a, p, k, 1); esort(b, p, k, 2)
    for (r = 1; r <= UAN[p, k] && r <= UBN[p, k]; r++) { x = UA[p, k, r]; y = UB[p, k, r]; PA[p, x] = y; PB[p, y] = x } } }
function esort(t, p, k, w,   i, j, v, n) { n = (w == 1) ? UAN[p, k] : UBN[p, k]
  for (i = 2; i <= n; i++) { v = (w == 1) ? UA[p, k, i] : UB[p, k, i]
    for (j = i - 1; j >= 1; j--) { if (idnum(EID[t, (w == 1) ? UA[p, k, j] : UB[p, k, j]]) <= idnum(EID[t, v])) break
      if (w == 1) UA[p, k, j + 1] = UA[p, k, j]; else UB[p, k, j + 1] = UB[p, k, j] }
    if (w == 1) UA[p, k, j + 1] = v; else UB[p, k, j + 1] = v } }
# an identity'"'"'s rows in a copy: XC of them, XL in force
function xcount(t, L, X,   n) { XC = 0; XL = 0; for (n = 1; n <= EN[t]; n++) { if (((t, n) in EDEAD) || EL[t, n] != L || EX[t, n] != X) continue; XC++; rowstate(t, n); if (!RST) XL++ } }
function hbetter(a, b) { return hrank(a) > hrank(b) || (hrank(a) == hrank(b) && (a "") > (b "")) }
# a row'"'"'s state: RST struck (a stub too), RSTUB, RUSER, RHR/RHM its most promoted home
function rowstate(t, n,   i, s, L) { RST = 0; RSTUB = 0; RUSER = 0; RHR = -1; RHM = ""; L = EL[t, n]
  for (i = 1; i <= ENL[t, n]; i++) { s = ELN[t, n, i]; parse(s, L)
    if (P_STUB) { RSTUB = 1; RST = 1; continue }
    if (P_ST) RST = 1
    if (P_BY == "user") RUSER = 1
    if (hrank(P_HOME) > RHR || (hrank(P_HOME) == RHR && (P_HOME "") > (RHM ""))) { RHR = hrank(P_HOME); RHM = P_HOME } } }'

# THE MERGE (header). ENVIRON: WTM_N, WTM_O (the newer and the older copy; WTM_O "" for a copy alone),
# WTM_X (archive lines), WTM_B0 (a common base, or ""), WTM_LOC (N or O: this checkout's side),
# WTM_TIE (1: the ranks tie), WTM_TODAY, WTM_NOW, WTM_REPORT, WTM_MAX_R/D/Q/N. The merged text on
# stdout. Into WTM_REPORT: "c <L> <ID> <sides> <struck in N> <struck in O> <struck>", "ren <L>
# <old> <new>", "also <ID> <strike text>", "keptfull <L> <ID> <archive>", "stub <L> <ID>
# <archive>", "fm <key> <kept> <N value> <O value> <base|newer|tie>", "fmonly <key> <side>
# <value>"; exit 4 with "stubunknown", "stubclash" or "fmdup <side> <keys>" lines when it cannot.
_WTM_AWK_MERGE='
function emit(s) { print s }
function setid(s, nid,   o) { o = idof(s); return (s ~ /^- ~~/) ? "- ~~" nid substr(s, 5 + length(o)) : "- " nid substr(s, 3 + length(o)) }
function setren(s, st, suf,   p, a, t) { a = s; t = ""
  if (st) { p = lasttilde(s); if (p) { a = substr(s, 1, p - 1); t = substr(s, p) } }
  sub(/ \(renumbered from [RDQN][0-9]+ on [0-9-]+\)$/, "", a)
  return a suf t }
function addid(g, id) { if (!((g, id) in GIDS)) { GIDS[g, id] = 1; GIDL[g, ++GNID[g]] = id } }
function rows(sd,   j, i, s, L, sid) {
  for (j = 1; j <= NSEC[sd]; j++) { L = letter(SECH[sd, j]); if (L == "") continue
    for (i = 1; i <= SECN[sd, j]; i++) { s = SECL[sd, j, i]; if (!isentry(s, L)) continue
      sid = isstub(s) ? stubident(L, idof(s), s, sd != LOC) : ""; SSUF[sd, s] = STUBSUF
      # two archive files of one name holding different entries under the ID a stub names [N3]
      if (isstub(s) && STUBAMB) ERR = ERR "archclash\t" L "\t" idof(s) "\t" stubfile(s) "\n"
      etadd(sd, L, s, sid) } }
  etfold(sd) }
function newgroup(sd, n,   g) { g = ++NG; GL[g] = EL[sd, n]; GU[g] = EU[sd, n]; GI[g] = EX[sd, n]; return g }
function addrow(g, sd, n,   i) { GROW[g, sd] = n; for (i = 1; i <= ENL[sd, n]; i++) addline(g, sd, EL[sd, n], ELN[sd, n, i]) }
# one entry per row of this copy, with the other copy'"'"'s row it pairs with [F1]
function groups(   n, m, g) {
  if (HASO) ematch("N", "O", "NO")
  for (n = 1; n <= EN["N"]; n++) { if (("N", n) in EDEAD) continue
    g = newgroup("N", n); addrow(g, "N", n); if (("NO", n) in PA) addrow(g, "O", PA["NO", n]) }
  for (m = 1; m <= EN["O"]; m++) { if ((("O", m) in EDEAD) || (("NO", m) in PB)) continue
    g = newgroup("O", m); addrow(g, "O", m) } }
function addline(g, sd, L, s,   id, st, stub, suf, ren, rs, f, h) {
  parse(s, L); id = P_ID; st = P_ST; stub = P_STUB
  if (idnum(id) > MAXI[L] + 0) MAXI[L] = idnum(id)
  rs = ""; ren = ""
  if (!stub) { rs = rsufof(s, st); if (rs != "") { ren = renof(s, st); if (idnum(ren) > MAXI[L] + 0) MAXI[L] = idnum(ren) } }
  STUBSUF = SSUF[sd, s]
  addid(g, id)
  GN[g]++; GLN[g, GN[g]] = s
  if (index(GSD[g], sd) == 0) GSD[g] = GSD[g] sd
  if (stub) { GST[g] = 1; GSTX[g, sd] = 1; GHASSTUB[g] = 1; f = stubfile(s)
    if (!((g, id) in GSTUB)) { GSTUBIDL[g, ++GNSTUB[g]] = id; GSTUB[g, id] = s }
    else if (anum(f) < anum(stubfile(GSTUB[g, id])) || (anum(f) == anum(stubfile(GSTUB[g, id])) && (s "") < (GSTUB[g, id] ""))) GSTUB[g, id] = s
    if (STUBSUF != "" && !((g, STUBSUF) in GSUF)) { GSUF[g, STUBSUF] = 1; GSUFL[g, ++GNSUF[g]] = STUBSUF }
    return g }
  if (st) { GST[g] = 1; GSTX[g, sd] = 1; suf = strikeof(s); if (!((g, suf) in GSUF)) { GSUF[g, suf] = 1; GSUFL[g, ++GNSUF[g]] = suf } }
  if (P_BY == "user") GBY[g] = "user"; else if (P_BY == "agent" && GBY[g] == "") GBY[g] = "agent"
  if (hrank(P_HOME) > GHR[g] + 0) { GHR[g] = hrank(P_HOME); GHM[g] = P_HOME }
  h = P_HOME; if (!((g, sd) in GSHM) || hbetter(h, GSHM[g, sd])) GSHM[g, sd] = h
  if (ren != "") { GREN[g, id] = 1; if (!((g, id) in GRENSUF) || (rs "") < (GRENSUF[g, id] "")) GRENSUF[g, id] = rs }
  else GPLAIN[g, id] = 1
  return g }
function alsoscan(sd,   j, i, s) { if (!((sd, "## Close-out") in SIDX)) return; j = SIDX[sd, "## Close-out"]
  for (i = 1; i <= SECN[sd, j]; i++) { s = SECL[sd, j, i]; if (alsoparse(s)) ALSOREC[A_ID, A_SUF] = 1
    # a renumbering or fold recorded: its IDs are never handed out again [N6]
    if (renparse(s)) { RENREC[R_FROM, R_TO] = 1
      if (idnum(R_FROM) > MAXI[substr(R_FROM, 1, 1)] + 0) MAXI[substr(R_FROM, 1, 1)] = idnum(R_FROM)
      if (idnum(R_TO) > MAXI[substr(R_TO, 1, 1)] + 0) MAXI[substr(R_TO, 1, 1)] = idnum(R_TO) } } }
# the common base'"'"'s homes (F2): of an (ID, identity), else of the identity
function basehomes(   j, i, s, L) {
  for (j = 1; j <= NSEC["B0"]; j++) { L = letter(SECH["B0", j]); if (L != "D") continue
    for (i = 1; i <= SECN["B0", j]; i++) { s = SECL["B0", j, i]; if (!isentry(s, L) || isstub(s)) continue; parse(s, L)
      if (!(("D", P_ID, P_IDENT) in BHOME)) BHOME["D", P_ID, P_IDENT] = P_HOME
      if (!(("D", P_IDENT) in BHOMEX)) BHOMEX["D", P_IDENT] = P_HOME } } }
# a decision'"'"'s home [F2]: a side that changed it since the common base wins (both changed: the more
# promoted); no base: the more promoted; --repair: this checkout'"'"'s change since the lossy merge wins
function ghome(g,   hn, ho, bh, i, k, kept, why) {
  # --repair: the home a reported loss names is restored (from the copy that holds it); any other
  # stays as this checkout has it
  if (REPAIR) { for (i = 1; i <= GNID[g]; i++) if ((GIDL[g, i] in HOMEFIX) && ((g, OTH) in GSHM) && GSHM[g, OTH] == HOMEFIX[GIDL[g, i]]) { kept = HOMEFIX[GIDL[g, i]]
      if (!((g, LOC) in GSHM) || GSHM[g, LOC] != kept) { GHWHY[g] = "repair"; GHOTHER[g] = ((g, LOC) in GSHM) ? GSHM[g, LOC] : "-" }
      return kept }
    if ((g, LOC) in GSHM) return GSHM[g, LOC] }
  if (!((g, "N") in GSHM)) return GSHM[g, "O"]
  if (!((g, "O") in GSHM)) return GSHM[g, "N"]
  hn = GSHM[g, "N"]; ho = GSHM[g, "O"]; if (hn == ho) return hn
  bh = "\001"
  for (i = 1; i <= GNID[g]; i++) { k = "D" SUBSEP GIDL[g, i] SUBSEP GI[g]; if (k in BHOME) { bh = BHOME[k]; break } }
  if (bh == "\001" && (("D" SUBSEP GI[g]) in BHOMEX)) bh = BHOMEX["D", GI[g]]
  if (bh != "\001" && REPAIR && GSHM[g, LOC] != bh) { kept = GSHM[g, LOC]; why = "since" }
  else if (bh != "\001" && !REPAIR && hn != bh && ho == bh) { kept = hn; why = "base" }
  else if (bh != "\001" && !REPAIR && ho != bh && hn == bh) { kept = ho; why = "base" }
  else { kept = hbetter(hn, ho) ? hn : ho; why = (bh == "\001") ? "nobase" : (REPAIR ? "max" : "both") }
  GHWHY[g] = why; GHOTHER[g] = (kept == hn) ? ho : hn
  return kept }
function dsort(a, n,   i, j, t) { for (i = 2; i <= n; i++) { t = a[i]; for (j = i - 1; j >= 1 && (idnum(a[j]) < idnum(t)); j--) a[j + 1] = a[j]; a[j + 1] = t } }
function usort(a, n,   i, j, t) { for (i = 2; i <= n; i++) { t = a[i]; for (j = i - 1; j >= 1 && (idnum(a[j]) > idnum(t)); j--) a[j + 1] = a[j]; a[j + 1] = t } }
function assign(   g, d, L, id, q, pass, hasren, n, nb, i, a, b, no, oi) {
  # the other copy'"'"'s stub whose archive is not readable: dropped when a full line holds that ID (the
  # full line is kept, named); this checkout'"'"'s own such stub: refused [D10]
  for (g = 1; g <= NG; g++) { if (!GU[g]) continue; L = GL[g]; id = GSTUBIDL[g, 1]
    for (d = 1; d <= NG; d++) if (d != g && GL[d] == L && !GU[d] && ((d, id) in GIDS)) {
      if ((g, LOC) in GSTX) ERR = ERR "stubunknown\t" L "\t" id "\n"
      else { DROP[g] = 1; print "keptfull\t" L "\t" id "\t" stubfile(GSTUB[g, id]) > REPORT }
      break } }
  for (g = 1; g <= NG; g++) { if (DROP[g] || !GHASSTUB[g]) continue; L = GL[g]
    # a stub group'"'"'s IDs in ID order (the order the copies were read in never shows)
    split("", a); for (q = 1; q <= GNSTUB[g]; q++) a[q] = GSTUBIDL[g, q]; usort(a, GNSTUB[g]); for (q = 1; q <= GNSTUB[g]; q++) GSTUBIDL[g, q] = a[q]
    for (q = 1; q <= GNSTUB[g]; q++) { id = GSTUBIDL[g, q]
      if (((L, id) in TAKEN) && TAKEN[L, id] != g) { ERR = ERR "stubclash\t" L "\t" id "\n"; continue }
      TAKEN[L, id] = g }
    GOUT[g] = GSTUBIDL[g, 1] }
  # an ID some other entry wants too is taken last: each entry first takes an ID it alone wants
  # (so an identity another copy holds under another ID joins that one, never displacing the
  # entry that has no other) [D1]; then the lowest free one; else it is renumbered
  for (g = 1; g <= NG; g++) if (!DROP[g] && !GHASSTUB[g]) for (i = 1; i <= GNID[g]; i++) CLAIM[GL[g], GIDL[g, i]]++
  # an ID two entries want: the earliest entry date (its allocation), then the smaller identity
  no = 0; for (g = 1; g <= NG; g++) if (!DROP[g] && !GHASSTUB[g]) GORD[++no] = g
  for (i = 2; i <= no; i++) { g = GORD[i]; for (q = i - 1; q >= 1 && (GI[GORD[q]] "") > (GI[g] ""); q--) GORD[q + 1] = GORD[q]; GORD[q + 1] = g }
  for (pass = 2; pass <= 3; pass++) for (sub_ = 1; sub_ <= 2; sub_++) for (oi = 1; oi <= no; oi++) { g = GORD[oi]
    if (DROP[g] || GHASSTUB[g] || GOUT[g] != "") continue
    L = GL[g]; hasren = 0
    for (i = 1; i <= GNID[g]; i++) if ((g, GIDL[g, i]) in GREN) hasren = 1
    if ((pass == 2) != hasren) continue
    split("", a); split("", b); n = 0; nb = 0
    for (i = 1; i <= GNID[g]; i++) { id = GIDL[g, i]; if ((g, id) in GREN) a[++n] = id; if ((g, id) in GPLAIN) b[++nb] = id }
    dsort(a, n); usort(b, nb)
    WANT[g] = (n > 0) ? a[1] : b[1]
    for (i = 1; i <= nb; i++) a[n + i] = b[i]
    for (i = 1; i <= n + nb; i++) if (!((L, a[i]) in TAKEN) && (sub_ == 2 || CLAIM[L, a[i]] == 1)) { GOUT[g] = a[i]; TAKEN[L, a[i]] = g; break }
    if (GOUT[g] == "" && sub_ == 2) LOSE[++NLOSE] = g }
  for (i = 1; i <= NLOSE; i++) { g = LOSE[i]; L = GL[g]; MAXI[L] = MAXI[L] + 1; GOUT[g] = L MAXI[L]; GFRESH[g] = WANT[g]; TAKEN[L, GOUT[g]] = g
    print "ren\t" L "\t" WANT[g] "\t" GOUT[g] > REPORT
    NEWCO[++NNEWCO] = "- " NOW " \302\267 renumbered \302\267 " WANT[g] "\342\206\222" GOUT[g] } }
function also(g, out, t,   i) { if (t == "") return
  for (i = 1; i <= GNID[g]; i++) if ((GIDL[g, i], t) in ALSOREC) return
  if ((out, t) in ALSOREC) return
  ALSOREC[out, t] = 1; NEWCO[++NNEWCO] = "- " NOW " \302\267 also struck \302\267 " out ": " t
  print "also\t" out "\t" t > REPORT }
function addout(L, id, s) { OUTID[L, ++OUTN[L]] = id; OUTS[L, OUTN[L]] = s; OUTSET[L, id] = 1; OUTLINE[L, id] = s }
function folds(   g, x, sd, n, c, ids, i, id, out, L, doc) {
  for (g = 1; g <= NG; g++) { if (DROP[g] || GOUT[g] == "") continue; L = GL[g]; out = GOUT[g]
    for (x = 1; x <= 2; x++) { sd = (x == 1) ? "N" : "O"; if (!((g, sd) in GROW)) continue; n = GROW[g, sd]
      c = split(EIDS[sd, n], ids, " ")
      for (i = 1; i <= c; i++) { id = ids[i]; if (GHASSTUB[g] && ((g, id) in GSTUB)) continue
        if (id == out || id == GFRESH[g]) continue
        doc = OUTLINE[L, out]; parse(doc, L); if (renof(doc, P_ST) == id) continue
        if (sd == LOC && !((L, id) in OUTSET)) print "gone\t" L "\t" id "\t" out > REPORT
        if (!((id, out) in RENREC)) { RENREC[id, out] = 1; NEWCO[++NNEWCO] = "- " NOW " \302\267 renumbered \302\267 " id "\342\206\222" out
          print "fold\t" L "\t" id "\t" out "\t" sd > REPORT } } } } }
function glines(g,   L, st, keep, best, s, i, q, id, out, kept, h) { L = GL[g]
  if (DROP[g]) return
  if (GHASSTUB[g]) {
    for (q = 1; q <= GNSTUB[g]; q++) { id = GSTUBIDL[g, q]; addout(L, id, GSTUB[g, id]); print "stub\t" L "\t" id "\t" stubfile(GSTUB[g, id]) > REPORT }
    # the strike texts the stubs'"'"' archives hold are kept there; every other one is a Close-out line
    if (GU[g]) return
    split("", kept); for (q = 1; q <= GNSTUB[g]; q++) { id = GSTUBIDL[g, q]; if (stubident(L, id, GSTUB[g, id], 0) != "") kept[STUBSUF] = 1 }
    for (i = 1; i <= GNSUF[g]; i++) if (!(GSUFL[g, i] in kept)) also(g, GSTUBIDL[g, 1], GSUFL[g, i])
    return }
  st = GST[g] + 0; keep = ""
  if (st) for (i = 1; i <= GNSUF[g]; i++) if (i == 1 || (GSUFL[g, i] "") < (keep "")) keep = GSUFL[g, i]
  best = ""
  for (i = 1; i <= GN[g]; i++) { s = GLN[g, i]
    if (st && !(s ~ /^- ~~/ && strikeof(s) == keep)) continue
    if (best == "" || (s "") < (best "")) best = s }
  s = best
  if (GBY[g] == "user") s = setby(s, st)
  out = GOUT[g]
  if (L == "D") { h = ghome(g); parse(s, L); if (h != "" && h != P_HOME) s = sethome(s, st, h)
    if (g in GHWHY) print "home\t" out "\t" h "\t" GHOTHER[g] "\t" GHWHY[g] "\t" (((g, LOC) in GSHM) ? GSHM[g, LOC] : "-") > REPORT }
  if (GFRESH[g] != "") s = setren(setid(s, out), st, " (renumbered from " GFRESH[g] " on " TODAY ")")
  else s = setren(setid(s, out), st, ((g, out) in GREN) ? GRENSUF[g, out] : "")
  addout(L, out, s)
  if (st) for (i = 1; i <= GNSUF[g]; i++) if (GSUFL[g, i] != keep) also(g, out, GSUFL[g, i]) }
# a region of either copy: the lines of the copy with more distinct lines (a tie: the smaller
# sequence) in its order, blank lines too when keepblank, then the lines of the other it lacks
function rgreset() { NRG[1] = 0; NRG[2] = 0 }
function rgadd(w, s) { RG[w, ++NRG[w]] = s }
function rgemit(keepblank,   w, i, c, sq, have, p, o, n, a, s, nn) {
  for (w = 1; w <= 2; w++) { split("", have); c[w] = 0; sq[w] = ""
    for (i = 1; i <= NRG[w]; i++) { s = RG[w, i]; if (blank(s) || (s in have)) continue; have[s] = 1; c[w]++; sq[w] = sq[w] s "\n" } }
  p = (c[2] > c[1] || (c[2] == c[1] && (sq[2] "") < (sq[1] ""))) ? 2 : 1; o = 3 - p
  split("", have); n = 0; nn = 0
  for (i = 1; i <= NRG[p]; i++) { s = RG[p, i]
    if (blank(s)) { if (keepblank) a[++n] = ""; continue }
    if (s in have) continue; have[s] = 1; a[++n] = s; nn++ }
  for (i = 1; i <= NRG[o]; i++) { s = RG[o, i]; if (blank(s) || (s in have)) continue; have[s] = 1; a[++n] = s; nn++ }
  while (n > 0 && blank(a[n])) n--
  if (nn == 0) return 0
  for (i = 1; i <= n; i++) emit(a[i])
  return nn }
function regsec(h, L, mode,   x, sd, j, i, s) { rgreset()
  for (x = 1; x <= 2; x++) { sd = (x == 1) ? "N" : "O"; if (!((sd, h) in SIDX)) continue; j = SIDX[sd, h]
    for (i = 1; i <= SECN[sd, j]; i++) { s = SECL[sd, j, i]; if (L != "" && isentry(s, L)) continue; rgadd(x, s) } }
  return rgemit(mode) }
function ents(h, L, last,   i, n, k, t, ti, a, b) { emit(h); regsec(h, L, 0)
  n = OUTN[L] + 0; for (i = 1; i <= n; i++) { a[i] = OUTID[L, i]; b[i] = OUTS[L, i] }
  for (i = 2; i <= n; i++) { t = a[i]; ti = b[i]; for (k = i - 1; k >= 1 && (idnum(a[k]) > idnum(t) || (idnum(a[k]) == idnum(t) && (b[k] "") > (ti ""))); k--) { a[k + 1] = a[k]; b[k + 1] = b[k] }; a[k + 1] = t; b[k + 1] = ti }
  for (i = 1; i <= n; i++) emit(b[i])
  if (!last) emit("") }
function before(x, y) { return (sortkey(x) "") < (sortkey(y) "") || (sortkey(x) == sortkey(y) && (x "") < (y "")) }
function sorted(h, last, extra, skiparch,   x, sd, j, i, s, have, n, a, k, t) { split("", have); n = 0
  for (x = 1; x <= 2; x++) { sd = (x == 1) ? "N" : "O"; if (!((sd, h) in SIDX)) continue; j = SIDX[sd, h]
    for (i = 1; i <= SECN[sd, j]; i++) { s = SECL[sd, j, i]; if (blank(s) || (s in have) || (skiparch && (s in ARSESS))) continue; have[s] = 1; a[++n] = s } }
  if (extra) for (i = 1; i <= NNEWCO; i++) if (!(NEWCO[i] in have)) { have[NEWCO[i]] = 1; a[++n] = NEWCO[i] }
  for (i = 2; i <= n; i++) { t = a[i]; for (k = i - 1; k >= 1 && before(t, a[k]); k--) a[k + 1] = a[k]; a[k + 1] = t }
  emit(h); for (i = 1; i <= n; i++) emit(a[i]); if (!last) emit("") }
function cps(h, last,   x, sd, j, i, s, cur, nb, bn, b, k, t, m, cs, xl, n, a) {
  nb = 0; split("", BLN)
  for (x = 1; x <= 2; x++) { sd = (x == 1) ? "N" : "O"; if (!((sd, h) in SIDX)) continue; j = SIDX[sd, h]; cur = ""
    for (i = 1; i <= SECN[sd, j]; i++) { s = SECL[sd, j, i]
      if (s ~ /^### /) { cur = substr(s, 5); if (!(cur in BSEEN)) { BSEEN[cur] = 1; bn[++nb] = cur }; continue }
      if (blank(s)) { cur = ""; continue }
      if (cur == "") continue
      if (!((cur, s) in BL)) { BL[cur, s] = 1; BLL[cur, ++BLN[cur]] = s } } }
  emit(h); emit("")
  # the lines before the first block
  rgreset()
  for (x = 1; x <= 2; x++) { sd = (x == 1) ? "N" : "O"; if (!((sd, h) in SIDX)) continue; j = SIDX[sd, h]; cur = ""
    for (i = 1; i <= SECN[sd, j]; i++) { s = SECL[sd, j, i]; if (s ~ /^### /) break; if (!blank(s)) rgadd(x, s) } }
  if (rgemit(0) > 0) emit("")
  for (i = 2; i <= nb; i++) { t = bn[i]; for (k = i - 1; k >= 1 && (bn[k] "") > (t ""); k--) bn[k + 1] = bn[k]; bn[k + 1] = t }
  for (i = 1; i <= nb; i++) { b = bn[i]; emit("### " b)
    m["N"] = ((("N", h) in SIDX) ? mainline("N", SIDX["N", h], b) : ""); m["O"] = ((("O", h) in SIDX) ? mainline("O", SIDX["O", h], b) : "")
    cs = m["N"]; if (cs == "" || (m["O"] != "" && ((cstamp(m["O"]) "") > (cstamp(cs) "") || (cstamp(m["O"]) == cstamp(cs) && (m["O"] "") > (cs ""))))) cs = m["O"]
    if (cs != "") emit(cs)
    n = 0
    for (k = 1; k <= BLN[b] + 0; k++) { xl = BLL[b, k]; if (xl == cs) continue
      if ((xl == m["N"] || xl == m["O"]) && cstamp(xl) != "") continue
      a[++n] = xl }
    for (k = 2; k <= n; k++) { t = a[k]; for (x = k - 1; x >= 1 && before(t, a[x]); x--) a[x + 1] = a[x]; a[x + 1] = t }
    for (k = 1; k <= n; k++) emit(a[k])
    if (!last || i < nb) emit("") } }
function gens(h, last) { emit(h); regsec(h, "", 1); if (!last) emit("") }
function fmpick(k,   vn, vo, b, s, kept) {
  if (k == "created" && CR != "") { if (fmhas("N", k) && fmget("N", k) == CR) return fmline("N", k); if (fmhas("O", k) && fmget("O", k) == CR) return fmline("O", k); return "created: " CR }
  if (k == "task") { if (fmhas(LOC, k)) return fmline(LOC, k); s = fmline(OTH, k); print "fmonly\t" k "\t" OTH "\t" fmval(s) > REPORT; return s }
  if (!(fmhas("N", k) && fmhas("O", k))) { s = fmhas("N", k) ? fmline("N", k) : fmline("O", k); if (!fmhas(LOC, k)) print "fmonly\t" k "\t" OTH "\t" fmval(s) > REPORT; return s }
  vn = fmget("N", k); vo = fmget("O", k)
  if (vn == vo) return fmline("N", k)
  # --repair: this checkout'"'"'s value stands (set after the lossy merge, or the merge'"'"'s own choice) [N4]
  if (REPAIR) { print "fm\t" k "\t" fmget(LOC, k) "\t" vn "\t" vo "\tlocal" > REPORT; return fmline(LOC, k) }
  if (HASB && fmhas("B0", k)) { b = fmget("B0", k)
    if (vn == b) { print "fm\t" k "\t" vo "\t" vn "\t" vo "\tbase" > REPORT; return fmline("O", k) }
    if (vo == b) { print "fm\t" k "\t" vn "\t" vn "\t" vo "\tbase" > REPORT; return fmline("N", k) } }
  if (TIE && (vo "") > (vn "")) { print "fm\t" k "\t" vo "\t" vn "\t" vo "\ttie" > REPORT; return fmline("O", k) }
  print "fm\t" k "\t" vn "\t" vn "\t" vo "\t" (TIE ? "tie" : "newer") > REPORT; return fmline("N", k) }
BEGIN { entinit(); TODAY = ENVIRON["WTM_TODAY"]; NOW = ENVIRON["WTM_NOW"]; REPORT = ENVIRON["WTM_REPORT"]; LOC = ENVIRON["WTM_LOC"]; if (LOC == "") LOC = "N"
  OTH = (LOC == "N") ? "O" : "N"; TIE = (ENVIRON["WTM_TIE"] == "1"); REPAIR = (ENVIRON["WTM_REPAIR"] == "1")
  nf_ = split(ENVIRON["WTM_HOMEFIX"], hf_, "\n"); for (i = 1; i <= nf_; i++) if (index(hf_[i], "=")) HOMEFIX[substr(hf_[i], 1, index(hf_[i], "=") - 1)] = substr(hf_[i], index(hf_[i], "=") + 1)
  split("R D Q N", LS, " "); for (i = 1; i <= 4; i++) MAXI[LS[i]] = ENVIRON["WTM_MAX_" LS[i]] + 0
  printf "" > REPORT
  load("N", ENVIRON["WTM_N"]); load("O", ENVIRON["WTM_O"]); load("X", ENVIRON["WTM_X"]); HASO = (ENVIRON["WTM_O"] != "")
  load("B0", ENVIRON["WTM_B0"]); HASB = (ENVIRON["WTM_B0"] != "")
  side("N"); side("O"); side("B0"); archives("X")
  if (FMDUP["N"] != "") ERR = ERR "fmdup\tN\t" FMDUP["N"] "\n"
  if (FMDUP["O"] != "") ERR = ERR "fmdup\tO\t" FMDUP["O"] "\n"
  rows("N"); rows("O"); groups(); alsoscan("N"); alsoscan("O"); if (HASB) basehomes(); assign()
  if (ERR != "") { printf "%s", ERR > REPORT; exit 4 }
  for (g = 1; g <= NG; g++) glines(g)
  folds()
  # the frontmatter [D8]: the keys of the copy with more keys (a tie: the smaller key sequence) in
  # its order, then the other copy'"'"'s keys it lacks; each value by fmpick
  if (HASFM["N"] || HASFM["O"]) {
    CR = fmget("N", "created"); co = fmget("O", "created"); if (CR == "" || (co != "" && (co "") < (CR ""))) CR = co
    kn = ""; for (i = 1; i <= FMN["N"]; i++) kn = kn fmkey(FML["N", i]) "\n"
    ko = ""; for (i = 1; i <= FMN["O"]; i++) ko = ko fmkey(FML["O", i]) "\n"
    fs = "N"; if (FMN["O"] > FMN["N"] || (FMN["O"] == FMN["N"] && (ko "") < (kn ""))) fs = "O"; ot = (fs == "N") ? "O" : "N"
    emit("---")
    for (x = 1; x <= 2; x++) { sd = (x == 1) ? fs : ot
      for (i = 1; i <= FMN[sd]; i++) { k = fmkey(FML[sd, i]); if (k in FSEEN) continue; FSEEN[k] = 1; emit(fmpick(k)) } }
    emit("---") }
  # sections in the template'"'"'s order, then any other heading: those of the copy with more of them
  # (a tie: the smaller sequence) in its order, then the other copy'"'"'s
  split("## Task Ground Rules|## Task Decisions|## Open Questions|## Agent Notes|## Continue Point|## Sessions|## Close-out", STD, "|")
  nh = 0; for (i = 1; i <= 7; i++) { HS[STD[i]] = 1; if ((("N", STD[i]) in SIDX) || (("O", STD[i]) in SIDX)) HO[++nh] = STD[i] }
  if (NNEWCO > 0 && !(("N", "## Close-out") in SIDX) && !(("O", "## Close-out") in SIDX)) HO[++nh] = "## Close-out"
  rgreset(); for (x = 1; x <= 2; x++) { sd = (x == 1) ? "N" : "O"; for (j = 1; j <= NSEC[sd]; j++) if (!(SECH[sd, j] in HS)) rgadd(x, SECH[sd, j]) }
  nx = 0; split("", XH)
  if (NRG[1] + NRG[2] > 0) { c1 = 0; s1 = ""; for (i = 1; i <= NRG[1]; i++) { c1++; s1 = s1 RG[1, i] "\n" }; c2 = 0; s2 = ""; for (i = 1; i <= NRG[2]; i++) { c2++; s2 = s2 RG[2, i] "\n" }
    p = (c2 > c1 || (c2 == c1 && (s2 "") < (s1 ""))) ? 2 : 1
    for (x = 0; x <= 1; x++) { w = (x == 0) ? p : 3 - p; for (i = 1; i <= NRG[w]; i++) if (!(RG[w, i] in XH)) { XH[RG[w, i]] = 1; HO[++nh] = RG[w, i] } } }
  # the title and anything else before the first section
  rgreset(); for (i = 1; i <= SECN["N", 0]; i++) rgadd(1, SECL["N", 0, i]); if (HASO) for (i = 1; i <= SECN["O", 0]; i++) rgadd(2, SECL["O", 0, i])
  if (rgemit(1) > 0 && nh > 0) emit("")
  for (i = 1; i <= nh; i++) { h = HO[i]; last = (i == nh); L = letter(h)
    if (L != "") ents(h, L, last)
    else if (h == "## Continue Point") cps(h, last)
    else if (h == "## Sessions") sorted(h, last, 0, 1)
    else if (h == "## Close-out") sorted(h, last, 1, 0)
    else gens(h, last) }
  for (g = 1; g <= NG; g++) if (GOUT[g] != "") print "c\t" GL[g] "\t" GOUT[g] "\t" GSD[g] "\t" (GSTX[g, "N"] + 0) "\t" (GSTX[g, "O"] + 0) "\t" (GST[g] + 0) > REPORT
  exit 0 }'

# merge_postcheck (header): ENVIRON WTM_A (this checkout's copy), WTM_B, WTM_M (the merged text), WTM_X
# (archive lines), WTM_NA and WTM_NB (names for the messages). Prints "lost: <name>: <what>" per loss;
# exit 1 then.
_WTM_AWK_POST='
function lost(f, what) { print "lost: " san(u8fix(NAME[f] ": " what)); BAD = 1 }
function prows(sd, strict,   j, L, i, s, sid) {
  for (j = 1; j <= NSEC[sd]; j++) { L = letter(SECH[sd, j]); if (L == "") continue
    for (i = 1; i <= SECN[sd, j]; i++) { s = SECL[sd, j, i]; if (!isentry(s, L)) continue
      sid = isstub(s) ? stubident(L, idof(s), s, strict) : ""; PSUF[sd, s] = STUBSUF; etadd(sd, L, s, sid)
      if (sd == "M") { MID[L, idof(s)] = 1; MLN[s] = 1 } else if (!isstub(s)) { parse(s, L); INRS[L, P_ID, rsufof(s, P_ST)] = 1 } } }
  etfold(sd) }
# the strike texts of a row (a stub: its archived line'"'"'s)
function rsufs(t, n, arr,   i, s) { split("", arr)
  for (i = 1; i <= ENL[t, n]; i++) { s = ELN[t, n, i]; if (isstub(s)) { if (PSUF[t, s] != "") arr[PSUF[t, s]] = 1 } else if (strikeof(s) != "") arr[strikeof(s)] = 1 } }
function alsocov(t, n, m, x,   c, ids, i) {
  c = split(EIDS[t, n] " " EIDS["M", m], ids, " "); for (i = 1; i <= c; i++) if ((ids[i], x) in MALSO) return 1
  return 0 }
function walkm(   j, L, h, i, s, br) {
  for (j = 0; j <= NSEC["M"]; j++) { h = SECH["M", j]; L = letter(h); br = ""
    for (i = 1; i <= SECN["M", j]; i++) { s = SECL["M", j, i]
      if (L != "" && isentry(s, L)) { if (!isstub(s)) { parse(s, L); if (rsufof(s, P_ST) != "") { NMR++; MRL[NMR] = L; MRID[NMR] = P_ID; MRS[NMR] = rsufof(s, P_ST); MRF[NMR] = renof(s, P_ST) } }; continue }
      if (h == "## Continue Point") {
        if (s ~ /^### /) { br = substr(s, 5); MCPB[br] = 1; continue }
        if (blank(s)) { br = ""; continue }
        if (br != "") { MCPL[br, s] = 1
          if (s ~ /^- / && cstamp(s) != "" && (!(br in MCPT) || (cstamp(s) "") > (MCPT[br] "") || (cstamp(s) == MCPT[br] && (s "") > (MCPM[br] "")))) { MCPT[br] = cstamp(s); MCPM[br] = s }
          continue } }
      if (h == "## Close-out") { if (alsoparse(s)) MALSO[A_ID, A_SUF] = 1; if (renparse(s)) MREN[R_FROM, R_TO] = 1 }
      if (!blank(s)) MLINE[h, s] = 1 } } }
# the entries [F1]: each row of a copy pairs with a row of the merged text (the same ID and identity,
# else one identity under another ID); its strike, its confirmation, its home (a home the merged
# text took from either copy, when there was a common base [F2]) and every strike text are there
function wrows(sd,   n, m, x, isuf, msuf, ist, iuser, ihr, ihm, istub, l) {
  for (n = 1; n <= EN[sd]; n++) { if ((sd, n) in EDEAD) continue; l = ELN[sd, n, 1]
    if (!((sd "M", n) in PA)) {
      if (EU[sd, n] && ((l in MLN) || ((EL[sd, n], EID[sd, n]) in MID))) continue
      lost(sd, l); continue }
    m = PA[sd "M", n]
    rowstate(sd, n); ist = RST; iuser = RUSER; ihr = RHR; ihm = RHM; istub = RSTUB
    rowstate("M", m)
    if (ist && !RST) lost(sd, "its strike: " l)
    if (iuser && !RUSER && !RSTUB) lost(sd, "its confirmation (by user): " l)
    if (EL[sd, n] == "D" && !istub && !RSTUB && ihr > RHR && !(HASBASE && ((m, RHM) in HOMESRC))) lost(sd, "its home " ihm ": " l)
    rsufs(sd, n, isuf); rsufs("M", m, msuf)
    for (x in isuf) if (!(x in msuf) && !alsocov(sd, n, m, x)) lost(sd, "its strike text: " l) } }
function homesrc(sd,   n, m) { for (n = 1; n <= EN[sd]; n++) { if ((sd, n) in EDEAD || !((sd "M", n) in PA)) continue
    m = PA[sd "M", n]; rowstate(sd, n); if (!RSTUB) HOMESRC[m, RHM] = 1 } }
function cpin(sd,   j, i, s, br) { if (!((sd, "## Continue Point") in SIDX)) return; j = SIDX[sd, "## Continue Point"]; br = ""
  for (i = 1; i <= SECN[sd, j]; i++) { s = SECL[sd, j, i]; if (s ~ /^### /) { br = substr(s, 5); continue }; if (blank(s)) { br = ""; continue }; if (br != "") INCP[br, s] = 1 } }
function walkin(sd,   j, L, h, i, s, br, ml) {
  for (j = 0; j <= NSEC[sd]; j++) { h = SECH[sd, j]; L = letter(h); br = ""
    if (j > 0 && !(("M", h) in SIDX)) lost(sd, "the heading " h)
    for (i = 1; i <= SECN[sd, j]; i++) { s = SECL[sd, j, i]
      if (L != "" && isentry(s, L)) continue
      if (h == "## Continue Point") {
        if (s ~ /^### /) { br = substr(s, 5); if (!(br in MCPB)) lost(sd, "the Continue Point block " s); continue }
        if (blank(s)) { br = ""; continue }
        if (br != "") { if ((br, s) in MCPL) continue
          ml = mainline(sd, j, br)
          if (s == ml && cstamp(s) != "" && ((br, MCPM[br]) in INCP) && ((MCPT[br] "") > (cstamp(s) "") || (MCPT[br] == cstamp(s) && (MCPM[br] "") > (s "")))) continue
          lost(sd, "the Continue Point line " s); continue } }
      if (blank(s) || ((h, s) in MLINE)) continue
      if (h == "## Sessions" && (s in ARSESS)) continue
      lost(sd, s) } } }
BEGIN { entinit(); NAME["A"] = ENVIRON["WTM_NA"]; NAME["B"] = ENVIRON["WTM_NB"]; NAME["M"] = "the merged text"; HASBASE = (ENVIRON["WTM_HASBASE"] == "1")
  load("X", ENVIRON["WTM_X"]); load("M", ENVIRON["WTM_M"]); load("A", ENVIRON["WTM_A"]); load("B", ENVIRON["WTM_B"])
  archives("X"); side("M"); side("A"); side("B")
  walkm(); prows("M", 0); prows("A", 0); prows("B", 1)
  if (EFOLDS["M"] > 0) lost("M", "one entry in force under two IDs")
  ematch("A", "M", "AM"); ematch("B", "M", "BM"); homesrc("A"); homesrc("B")
  wrows("A"); wrows("B")
  cpin("A"); cpin("B"); walkin("A"); walkin("B")
  # the frontmatter [D8]: every key either copy has, no key twice; task: this checkout'"'"'s; created
  # the earlier; each other value one copy'"'"'s
  if (FMDUP["M"] != "") lost("M", "a frontmatter key twice (" FMDUP["M"] ")")
  for (x = 1; x <= 2; x++) { sd = (x == 1) ? "A" : "B"; for (i = 1; i <= FMN[sd]; i++) { k = fmkey(FML[sd, i]); if (!fmhas("M", k)) lost(sd, "the frontmatter key " k) } }
  for (i = 1; i <= FMN["M"]; i++) { k = fmkey(FML["M", i]); v = fmval(FML["M", i]); a = fmget("A", k); b = fmget("B", k)
    if (k == "task" && fmhas("A", k)) { if (v != a) lost("M", "task: " v " is not this checkout" "'"'"'" "s " a); continue }
    if (k == "created") { e = a; if (e == "" || (b != "" && (b "") < (e ""))) e = b; if (e != "" && v != e) lost("M", "created: " v " is not the earlier of " a " and " b); continue }
    if (!((fmhas("A", k) && v == a) || (fmhas("B", k) && v == b))) lost("M", "the frontmatter value " k ": " v " is in neither copy") }
  # a renumbering this merge made has its Close-out line
  for (i = 1; i <= NMR; i++) if (!((MRL[i], MRID[i], MRS[i]) in INRS) && !((MRF[i], MRID[i]) in MREN)) lost("M", "the Close-out line of the renumbering " MRF[i] "\342\206\222" MRID[i])
  exit BAD }'

# entry_core: stdin, a record's lines -> each entry's identity (header); R1-19's parse(), so
# the strike, the renumbering suffix, the ID, <by> and a decision's home are no part of it
entry_core() {
  LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WT_AWK_ENT"'BEGIN { entinit() }
    { s = $0; sub(/\r$/, "", s) }
    s ~ /^## / { lt = letter(s); next }
    isentry(s, lt) { parse(s, lt)
      if (P_STUB) { print lt "\t~~" P_ID "~~\t" P_ID; next }
      x = P_IDENT; p = index(x, "\002"); print lt "\t" substr(x, 1, p - 1) " \302\267 " substr(x, p + 1) "\t" P_ID }'
}

# merge_postcheck <a> <b> <merged> [<archive lines>]: 0 when <merged> holds every entry and line of
# <a> and <b> (header); else prints each loss ("lost: ...") and returns 1. <b> may be an empty file.
merge_postcheck() {
  WTM_A="$1" WTM_B="$2" WTM_M="$3" WTM_X="${4:-}" WTM_NA="${WTM_NA:-$1}" WTM_NB="${WTM_NB:-$2}" \
    LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WT_AWK_ENT$_WTM_AWK_LIB$_WTM_AWK_POST" < /dev/null
}

# --- Helpers -----------------------------------------------------------------------------------

_wtm_abs() { if _wiki_abs "$1"; then printf '%s' "$1"; else printf './%s' "$1"; fi; }
_wtm_arch_dir() { printf '%s/archive/tasks' "$WIKI_DIR"; }               # this checkout's archives
_wtm_arch_top() {  # the archive directory as git names it from the top of the work tree ("" outside one)
  if [ -n "$WIKI_TOP_REL" ]; then printf '%s/archive/tasks' "$WIKI_TOP_REL"; fi
}
_wtm_arch_rel() {  # <file name>: an archive's path for messages and commit lines
  if [ -n "$WIKI_TOP_REL" ]; then printf '%s/archive/tasks/%s' "$WIKI_TOP_REL" "$1"; else printf '%s/archive/tasks/%s' "$WIKI_REL" "$1"; fi
}
_wtm_arch_name_ok() {  # <key> <file name>: 0 when the name is an archive of the key (<key>-<n>.md)
  case "$2" in "$1"-.md|"$1"-*[!0-9]*.md) return 1 ;; "$1"-*.md) return 0 ;; esac
  return 1
}
_wtm_x_put() { cp -- "$3" "$2"; }      # a transform for _wt_step: <in> <out> <file>: <file> is the new text
_wtm_has_stub() { LC_ALL=C grep -q -e '^- ~~[RDQN][0-9]*~~ ' -e '^|- ~~[RDQN][0-9]*~~ ' "$@" 2>/dev/null; }

# _wtm_order <a> <b>: sets WTM_NEWER and WTM_OLDER: by R1-19's capped rank (the 11th field of
# _wt_fields), then by the blob hash of each text, the higher first; WTM_TIE 1 when the ranks tie
_wtm_order() {
  local ra rb ha hb h
  printf 'a\t%s\nb\t%s\n' "$(_wtm_abs "$1")" "$(_wtm_abs "$2")" > "$RT/m.list"
  _wt_fields "$RT/m.list" > "$RT/m.rank" || internal_error "ranking the two copies failed"
  ra="$(LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 == "a" { print $11 }' "$RT/m.rank")"
  rb="$(LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 == "b" { print $11 }' "$RT/m.rank")"
  WTM_TIE=0; [ "$ra" = "$rb" ] && WTM_TIE=1
  h="$(git hash-object --no-filters -- "$1" "$2")" || internal_error "git hash-object failed"
  ha="${h%%"$WIKI_NL"*}"; hb="${h#*"$WIKI_NL"}"
  if WIKI_A="$ra$WIKI_TAB$ha" WIKI_B="$rb$WIKI_TAB$hb" LC_ALL=C awk -v BINMODE=3 'BEGIN { exit !((ENVIRON["WIKI_A"] "") >= (ENVIRON["WIKI_B"] "")) }'; then
    WTM_NEWER="$1" WTM_OLDER="$2"
  else
    WTM_NEWER="$2" WTM_OLDER="$1"
  fi
}

# _wtm_maxids <file>...: sets WTM_MAX_R, _D, _Q and _N, the highest ID of each letter on any
# entry line of the files (stubs and a renumbering's "from" ID too), the IDs R1-19 allocates past
_wtm_maxids() {
  local out
  out="$(LC_ALL=C awk -v BINMODE=3 '
    { s = $0; sub(/^\|/, "", s) }
    match(s, /^- (~~)?[RDQN][0-9]+([ ~]|$)/) { t = substr(s, RSTART, RLENGTH); sub(/^- (~~)?/, "", t); sub(/[ ~]$/, "", t)
      l = substr(t, 1, 1); n = substr(t, 2) + 0; if (n > m[l]) m[l] = n
      while (match(s, / \(renumbered from [RDQN][0-9]+ on /)) { t = substr(s, RSTART + 18, RLENGTH - 22); l = substr(t, 1, 1); n = substr(t, 2) + 0; if (n > m[l]) m[l] = n; s = substr(s, RSTART + RLENGTH) } }
    # a renumbering or a fold a Close-out line records: neither ID is handed out again [N6]
    match(s, / \302\267 renumbered \302\267 [RDQN][0-9]+\342\206\222[RDQN][0-9]+$/) { t = substr(s, RSTART + 17); sub(/\342\206\222/, " ", t); split(t, z, " ")
      for (i = 1; i <= 2; i++) { l = substr(z[i], 1, 1); n = substr(z[i], 2) + 0; if (n > m[l]) m[l] = n } }
    END { print m["R"] + 0, m["D"] + 0, m["Q"] + 0, m["N"] + 0 }' "$@" < /dev/null)" || internal_error "reading the IDs of every copy failed"
  set -- $out
  WTM_MAX_R="$1" WTM_MAX_D="$2" WTM_MAX_Q="$3" WTM_MAX_N="$4"
}

# _wtm_merge <a> <b | ""> <out> [<archive lines>] [<common base>]: the merge (header) of two copies,
# or of one copy alone (the dedupe), into <out>; then merge_postcheck. <a> is this checkout's side
# (its task: is kept); WTM_REPAIR=1: --repair's rules (<a>'s frontmatter and homes stand, but the homes
# WTM_HOMEFIX names: "<ID>=<home>" lines, the homes the reported losses name). Sets WTM_REPORT_F and WTM_LOCAL_SIDE (N or O: which side <a> became).
# WTM_MAX_* are read (set them first); WTM_NAME_A and WTM_NAME_B name the sides in messages (san()
# applied by the caller). 0 merged and checked; exits 3 on what cannot be merged, 1 on a loss.
_wtm_merge() {
  local a="$1" b="$2" out="$3" x="${4:-}" b0="${5:-}" rc lost w who
  WTM_REPORT_F="$RT/m.report"
  _wt_clock
  WTM_TIE=0
  if [ -n "$b" ]; then
    _wtm_order "$a" "$b"
  else
    WTM_NEWER="$a" WTM_OLDER=""
  fi
  if [ "$WTM_NEWER" = "$a" ]; then WTM_LOCAL_SIDE=N; else WTM_LOCAL_SIDE=O; fi
  WTM_N="$WTM_NEWER" WTM_O="$WTM_OLDER" WTM_X="$x" WTM_B0="$b0" WTM_LOC="$WTM_LOCAL_SIDE" WTM_TIE="$WTM_TIE" WTM_REPAIR="${WTM_REPAIR:-0}" WTM_HOMEFIX="${WTM_HOMEFIX:-}" \
    WTM_TODAY="$WT_TODAY" WTM_NOW="$WT_NOW" WTM_REPORT="$WTM_REPORT_F" \
    WTM_MAX_R="${WTM_MAX_R:-0}" WTM_MAX_D="${WTM_MAX_D:-0}" WTM_MAX_Q="${WTM_MAX_Q:-0}" WTM_MAX_N="${WTM_MAX_N:-0}" \
    LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WT_AWK_ENT$_WTM_AWK_LIB$_WTM_AWK_MERGE" < /dev/null > "$out"
  rc=$?
  if [ "$rc" -eq 4 ]; then
    w="$(LC_ALL=C awk -v BINMODE=3 -F '\t' -v me="$WTM_LOCAL_SIDE" '$1 == "fmdup" { print ($2 == me ? "A" : "B") "\t" $3; exit }' "$WTM_REPORT_F")"
    if [ -n "$w" ]; then
      if [ "${w%%"$WIKI_TAB"*}" = A ]; then who="${WTM_NAME_A:-}"; [ -n "$who" ] || who="this checkout's copy"; else who="${WTM_NAME_B:-the other copy}"; fi
      refuse "task merge: $who holds the frontmatter key $(_wt_san_str "${w#*"$WIKI_TAB"}") more than once; which one counts is unclear. Keep one of each there, then run again. Nothing was written."
    fi
    w="$(LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 == "archclash" { print $3 "\t" $4; exit }' "$WTM_REPORT_F")"
    [ -z "$w" ] || refuse "task merge: archive/tasks/$(_wt_san_str "${w#*"$WIKI_TAB"}") holds another entry under ${w%%"$WIKI_TAB"*} here than in the other copy, and a stub names it; the two archives cannot be joined. Rename one of them (and its stubs) by hand. Nothing was written."
    lost="$(LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 == "stubunknown" || $1 == "stubclash" { o = o (o == "" ? "" : ", ") $3 } END { print o }' "$WTM_REPORT_F")"
    if LC_ALL=C grep -q '^stubclash' "$WTM_REPORT_F"; then
      refuse "task merge: $lost is compacted in both copies with different archived entries; which one the ID names cannot be told. Nothing was written."
    fi
    refuse "task merge: $lost is compacted in this checkout's copy (- ~~$lost~~ → archive/tasks/...) and its archive is not readable here, while the other copy holds $lost in full: whether they are one entry cannot be told, so nothing was written. Bring the archive file into this checkout (git checkout <ref> -- <its path>, the stub names it) and run again."
  fi
  [ "$rc" -eq 0 ] || internal_error "the task merge failed (awk exit $rc)"
  : > "$RT/m.empty"
  [ -n "$b" ] || b="$RT/m.empty"
  lost="$(WTM_HASBASE="$( { [ -n "$b0" ] || [ "${WTM_REPAIR:-0}" = 1 ]; } && echo 1 || echo 0)" WTM_NA="${WTM_NAME_A:-$a}" WTM_NB="${WTM_NAME_B:-$b}" merge_postcheck "$a" "$b" "$out" "$x")"; rc=$?
  if [ "$rc" -ne 0 ]; then
    wiki_err "task merge would lose lines:"
    printf '%s\n' "$lost" | head -20 | while IFS= read -r l; do wiki_err "  $l"; done
    internal_error "task merge would lose the lines above; nothing was written"
  fi
}

# _wtm_same <a> <b>: 0 when both hold the same non-blank lines, section by section and Continue
# Point block by block, order aside (a merge that only reorders writes nothing)
_wtm_same() {
  LC_ALL=C awk -v BINMODE=3 'FNR == 1 { f++; sec = ""; blk = "" } { sub(/\r$/, "") }
    /^## / { sec = $0; blk = "" } /^### / { blk = $0 }
    $0 !~ /^[ \t]*$/ { c[sec SUBSEP blk SUBSEP $0] += (f == 1) ? 1 : -1 }
    END { for (k in c) if (c[k] != 0) exit 1; exit 0 }' "$(_wtm_abs "$1")" "$(_wtm_abs "$2")"
}

# _wtm_text_ok <command> <which copy, san() applied> <file> [<held file>...]: every line of <file>
# that no held file holds passes R1-19's input rules (header: TEXT SAFETY); else exit 3 naming the
# copy, the line and the entry ID or section, never the text
_wtm_text_ok() {
  local cmd="$1" where="$2" f="$3" bad n what why a args=()
  shift 3
  for a in "$@"; do [ -n "$a" ] && args[${#args[@]}]="$(_wtm_abs "$a")"; done
  bad="$(LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WT_AWK_ENT$_WTM_AWK_LIB"'
    BEGIN { entinit() }
    FILENAME != ARGV[ARGC - 1] { s = $0; sub(/\r$/, "", s); have[s] = 1; next }
    { s = $0; sub(/\r$/, "", s); if (FNR == 1) sub(/^\357\273\277/, "", s) }
    s ~ /^## / { sec = s; lt = letter(s) }
    (s in have) { next }
    { w = linebad(s, sec, lt)
      if (w != "") { what = (lt != "" && isentry(s, lt)) ? "entry " idof(s) : (s ~ /^##/) ? "a heading" : (sec != "") ? "the section " substr(san(u8fix(sec)), 1, 120) : "the frontmatter and title"
        printf "%s\t%s\t%s", FNR, what, w; exit } }' ${args[@]+"${args[@]}"} "$(_wtm_abs "$f")" < /dev/null)" ||
    internal_error "checking $where failed"
  [ -z "$bad" ] && return 0
  n="${bad%%"$WIKI_TAB"*}"; what="${bad#*"$WIKI_TAB"}"; why="${what#*"$WIKI_TAB"}"; what="${what%%"$WIKI_TAB"*}"
  refuse "task $cmd: $where holds $why in $what (its line $n); a merge never writes such a line, and never drops one silently. Fix it there (or remove that line), then run again. Nothing was written."
}

# _wtm_put_record <file> <new text>: the write itself, R1-19's way: the key's lock is held and
# _wt_begin_write has read WT_FILE; the new text's lines are checked in the temporary file and read
# back; every line the old text holds and the new one does not is allowed to go (the merge's
# postcheck has proven that nothing is lost)
_wtm_put_record() {
  local new="$1" l
  _wt_step _wtm_x_put "$new"
  LC_ALL=C awk -v BINMODE=3 'FILENAME == ARGV[1] { if ($0 !~ /^[ \t]*$/) c[$0]++; next }
    { sub(/\r$/, "") }
    $0 !~ /^[ \t]*$/ { o[$0]++; if (!($0 in seen)) { seen[$0] = 1; ord[++n] = $0 } }
    END { for (i = 1; i <= n; i++) { s = ord[i]; for (k = c[s] + 0; k < o[s]; k++) print s } }' "$(_wtm_abs "$new")" "$(_wtm_abs "$RT/w.0")" > "$RT/m.allow" ||
    internal_error "comparing the record with the merged text failed"
  while IFS= read -r l; do [ -n "$l" ] && _wt_allow "$l"; done < "$RT/m.allow"
  while IFS= read -r l; do [ -n "$l" ] && _wt_check "$l"; done < "$new"
  _wt_finish
}

# _wtm_report <report> <local side N|O>: what came into this checkout's copy
_wtm_report() {
  LC_ALL=C awk -v BINMODE=3 -F '\t' -v me="$2" -v arw="$_WT_ARROW" '
    $1 == "ren" { ren = ren (ren == "" ? "" : ", ") $3 arw $4; next }
    $1 == "also" { al = al (al == "" ? "" : ", ") $2; next }
    $1 == "keptfull" { kf = kf (kf == "" ? "" : ", ") $3 " (its stub named " $4 ")"; next }
    $1 == "fm" { loc = (me == "N") ? $4 : $5; oth = (me == "N") ? $5 : $4
      if ($3 == loc) fm[++nf] = "  frontmatter " $2 ": kept \"" loc "\"; the other copy had \"" oth "\" (task set changes it if that one is right)"
      else if ($6 == "base") fm[++nf] = "  frontmatter " $2 ": took \"" oth "\", changed on that side since the common base; this checkout had \"" loc "\""
      else fm[++nf] = "  frontmatter " $2 ": took \"" oth "\" from the " ($6 == "tie" ? "other copy (the copies rank equal: the greater value is kept)" : "newer copy") "; this checkout had \"" loc "\" (task set changes it back if that one is right)"
      next }
    $1 == "fmonly" { fm[++nf] = "  frontmatter " $2 ": came in from the other copy (\"" $4 "\")"; next }
    $1 == "home" { w = ($5 == "base") ? "changed on one side since the common base" : ($5 == "both") ? "changed on both sides since the common base: the more promoted" : ($5 == "repair") ? "restored: a merge lost it; the base was that merge'"'"'s own copy" : "no common base: the more promoted"
      if ($3 == $6) fm[++nf] = "  home of " $2 ": kept \"" $3 "\" (" w "); the other copy had \"" $4 "\" (task home changes it)"
      else fm[++nf] = "  home of " $2 ": took \"" $3 "\" (" w "); this checkout had \"" $6 "\" (task home changes it back)"
      next }
    $1 == "fold" { fo = fo (fo == "" ? "" : ", ") $3 arw $4; next }
    $1 == "gone" { go = go (go == "" ? "" : ", ") $3 " (now " $4 ")"; next }
    $1 != "c" { next }
    { if (index($4, me) == 0) add = add (add == "" ? "" : ", ") $3
      else if ($7 == 1 && $(me == "N" ? 5 : 6) == 0) st = st (st == "" ? "" : ", ") $3 }
    END { if (add != "") print "  came in: " add
          if (st != "") print "  struck there, so struck here now: " st
          if (ren != "") print "  renumbered (another entry held the ID; a Close-out line records each): " ren
          if (al != "") print "  struck twice with different reasons (the first is the strike, each other an \"also struck\" Close-out line): " al
          if (kf != "") print "  kept in full (the other copy compacted it, and its archive is not readable here): " kf
          if (fo != "") print "  one entry under two IDs, now one (a Close-out line records each; the ID is never handed out again): " fo
          if (go != "") print "  IDs this record no longer holds: " go
          for (i = 1; i <= nf; i++) print fm[i] }' "$1" | LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN"'{ print san(u8fix($0)) }'
}

_wtm_commit_line() {  # <message> <path>...: the memory commit, printed (never run)
  local msg="$1" p list=""
  shift
  for p in "$@"; do list="$list $(_wt_q "$p")"; done
  echo "  git -C $(_wt_q "$WIKI_TOP") add --$list && git -C $(_wt_q "$WIKI_TOP") commit -m $(_wt_q "$msg") --$list"
}

# _wtm_frame_all <key> <this copy's text> <out>: every copy of <key> (the worktrees, the bases, every
# unmerged ref, the refs the Continue Point headings name), framed "@<TAB><kind><TAB><where>" and
# "|<line>"; R1-19's one read for a write (_wt_write_scope)
_wtm_frame_all() {
  _wt_write_scope "$1" "$2"
  cp -- "$RT/s.framed" "$3" || internal_error "reading the copies of $1 failed"
}

# _wtm_archives_of <key> <out> [dir:<directory> | <tree-ish>]...: the archives of <key>
# (archive/tasks/<key>-<n>.md): this checkout's, then each directory's and tree's, one stream,
# each file opened by a line "\001F <file name> here|there" (here: this checkout's). <out>.files
# lists "<file name><TAB><a file holding its text>" for every "there" file.
_wtm_archives_of() {
  local key="$1" out="$2" f top a
  shift 2
  : > "$out"; : > "$out.files"; : > "$RT/m.ablobs"
  for f in "$(_wtm_arch_dir)/$key"-*.md; do
    _wtm_arch_name_ok "$key" "${f##*/}" && wiki_regular_file "$f" || continue
    printf '\001F %s here\n' "${f##*/}" >> "$out"
    strip_cr "$f" >> "$out" || internal_error "reading $(wiki_safe "$f") failed"
  done
  top="$(_wtm_arch_top)"
  for a in "$@"; do
    case "$a" in
      dir:*)
        for f in "${a#dir:}/$key"-*.md; do
          _wtm_arch_name_ok "$key" "${f##*/}" && wiki_regular_file "$f" || continue
          printf '\001F %s there\n' "${f##*/}" >> "$out"
          strip_cr "$f" >> "$out" || internal_error "reading $(wiki_safe "$f") failed"
          printf '%s\t%s\n' "${f##*/}" "$f" >> "$out.files"
        done ;;
      *)
        [ -n "$top" ] || continue
        wiki_git ls-tree -r --full-tree "$a" -- "$top/" > "$RT/m.lst" 2>/dev/null || continue
        LC_ALL=C awk -v BINMODE=3 -v k="$key" '{ t = index($0, "\t"); p = substr($0, t + 1); n = p; sub(/^.*\//, "", n)
          if (substr(n, 1, length(k) + 1) == k "-" && substr(n, length(k) + 2) ~ /^[0-9]+\.md$/) { split(substr($0, 1, t - 1), m, " "); if (m[2] == "blob") print m[3] " " n } }' "$RT/m.lst" >> "$RT/m.ablobs" ;;
    esac
  done
  [ -s "$RT/m.ablobs" ] || return 0
  LC_ALL=C awk -v BINMODE=3 '!s[$1]++' "$RT/m.ablobs" > "$RT/m.ablobs1"
  LC_ALL=C awk -v BINMODE=3 '{ print $1 }' "$RT/m.ablobs1" > "$RT/m.ain" || internal_error "reading the archives of $key failed"
  wiki_git cat-file --batch < "$RT/m.ain" | LC_ALL=C tr '\000' '\001' |
    WTM_MAP="$RT/m.ablobs1" WTM_FILES="$out.files" WTM_D="$RT" LC_ALL=C awk -v BINMODE=3 '
    BEGIN { while ((r = (getline l < ENVIRON["WTM_MAP"])) > 0) { split(l, a, " "); NM[a[1]] = a[2] }; if (r < 0) exit 1; need = -1 }
    need < 0 { if ($0 ~ /^[0-9a-f]+ blob [0-9]+$/) { split($0, h, " "); id = h[1]; need = h[3] + 1; f = ENVIRON["WTM_D"] "/ab." id; printf "" > f
                 print "\001F " NM[id] " there"; print NM[id] "\t" f > ENVIRON["WTM_FILES"]; first = 1 }
               next }
    { need -= length($0) + 1; s = $0; if (first) { first = 0; sub(/^\357\273\277/, "", s) }; sub(/\r$/, "", s)
      if (need > 0 || $0 != "") { print s; print s > f }
      if (need <= 0) { need = -1; close(f) } }' >> "$out"
  [ "${PIPESTATUS[*]}" = "0 0 0" ] || internal_error "reading the archives of $key failed"
}

# _wtm_insert_lines <pending> <in> <out>: <in> with each pending line ("<heading><TAB><line>") at
# the end of its section (a section <in> lacks comes last, with its lines)
_wtm_insert_lines() {
  LC_ALL=C awk -v BINMODE=3 'function flush() { if ((cur in P) && !(cur in DONE)) { printf "%s", P[cur]; DONE[cur] = 1 }; while (nb > 0) { print ""; nb-- } }
    FILENAME == ARGV[1] { t = index($0, "\t"); h = substr($0, 1, t - 1); if (!(h in P)) ord[++no] = h; P[h] = P[h] substr($0, t + 1) "\n"; next }
    { sub(/\r$/, "") }
    /^## / { flush(); cur = $0; print; next }
    /^[ \t]*$/ { nb++; next }
    { while (nb > 0) { print ""; nb-- }; print }
    END { flush(); for (i = 1; i <= no; i++) if (!(ord[i] in DONE) && ord[i] != "") { print ""; print ord[i]; printf "%s", P[ord[i]] } }' "$(_wtm_abs "$1")" "$(_wtm_abs "$2")" > "$3" ||
    internal_error "placing lines into their sections failed"
}

# _wtm_union <a> <b> <out>: an archive's two texts as one: <a>, with each line of <b> it lacks at the
# end of that line's section (b's frontmatter and title aside)
_wtm_union() {
  LC_ALL=C awk -v BINMODE=3 'FILENAME == ARGV[1] { sub(/\r$/, ""); h[$0] = 1; next }
    { sub(/\r$/, "") } /^## / { sec = $0; next }
    sec != "" && $0 !~ /^[ \t]*$/ && !($0 in h) { h[$0] = 1; print sec "\t" $0 }' "$(_wtm_abs "$1")" "$(_wtm_abs "$2")" > "$3.pend" ||
    internal_error "joining an archive's two sides failed"
  _wtm_insert_lines "$3.pend" "$1" "$3"
}

# _wtm_arch_bring <merged text> <archive file list> <plan>: for each archive the merged stubs name
# that another copy holds: the entry lines of the IDs those stubs name that this checkout's file of
# that name lacks (the frontmatter and the section headings they need; never prose, Sessions lines
# or an entry no stub names) [N3]. A file of that name here holding another entry under such an
# ID: exit 3, nothing written. Plan lines: "<name><TAB><source><TAB>new|union<TAB><the new text>".
_wtm_arch_bring() {
  local name src here k out why
  : > "$3"; k=0
  LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WT_AWK_ENT"'BEGIN { entinit() }
    /^## / { lt = letter($0); next }
    isentry($0, lt) && $0 ~ /^- ~~[RDQN][0-9]+~~ / { s = $0; sub(/^.*archive\/tasks\//, "", s); print s "\t" lt "\t" idof($0) }' "$1" > "$RT/m.anames" ||
    internal_error "reading the merged stubs failed"
  LC_ALL=C awk -v BINMODE=3 -F '\t' '!s[$1]++ { print $1 }' "$RT/m.anames" > "$RT/m.afiles"
  while IFS= read -r name; do
    src="$(LC_ALL=C awk -v BINMODE=3 -F '\t' -v n="$name" '$1 == n { print $2; exit }' "$2")"
    [ -n "$src" ] || continue
    here="$(_wtm_arch_dir)/$name"
    if [ -e "$here" ] || [ -L "$here" ]; then
      wiki_regular_file "$here" || refuse "task merge: $(wiki_safe "$(_wtm_arch_rel "$name")") is not a regular file (a link?); nothing was written"
    else here=""; fi
    k=$((k + 1)); out="$RT/m.apiece.$k"
    why="$(WTM_NAME="$name" WTM_IDS="$RT/m.anames" WTM_HERE="$here" WTM_OUT="$out" LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WT_AWK_ENT"'
      function rd(f, w,   s, fm, ln, lt, sec) { ln = 0; fm = 0; lt = ""; sec = ""
        while (more_(getline s < f)) { sub(/\r$/, "", s); ln++
          if (w == "S") SL[++SN] = s
          if (ln == 1 && s == "---") { fm = 1; if (w == "S") FM[++FMN_] = s; continue }
          if (fm) { if (w == "S") FM[++FMN_] = s; if (s == "---") fm = 0; continue }
          if (s ~ /^## /) { sec = s; lt = letter(s); continue }
          if (!isentry(s, lt) || s ~ /^- ~~[RDQN][0-9]+~~/) continue
          parse(s, lt)
          if (w == "H") { HX[lt, P_ID] = P_IDENT; HL[s] = 1 } else if (!((lt, P_ID) in SX)) { SX[lt, P_ID] = P_IDENT; SLN[lt, P_ID] = s; SSEC[lt, P_ID] = sec } }
        close(f) }
      BEGIN { entinit(); while (more_(getline l < ENVIRON["WTM_IDS"])) { split(l, a, "\t"); if (a[1] == ENVIRON["WTM_NAME"]) WANT[a[2], a[3]] = 1 }
        here = ENVIRON["WTM_HERE"]; if (here != "") rd(here, "H"); rd(ARGV[1], "S"); ARGV[1] = ""
        out = ENVIRON["WTM_OUT"]; printf "" > out; n = 0
        for (k in WANT) { split(k, z, SUBSEP); if (!((z[1], z[2]) in SX)) continue
          if (((z[1], z[2]) in HX) && HX[z[1], z[2]] != SX[z[1], z[2]]) { print "conflict\t" z[2]; exit }
          if ((z[1], z[2]) in HX) continue
          ADD[SSEC[z[1], z[2]]] = ADD[SSEC[z[1], z[2]]] SLN[z[1], z[2]] "\n"; if (!(SSEC[z[1], z[2]] in SEEN)) { SEEN[SSEC[z[1], z[2]]] = 1; ORD[++NO] = SSEC[z[1], z[2]] }; n++ }
        if (!n) { print "none"; exit }
        if (here == "") { for (i = 1; i <= FMN_; i++) print FM[i] > out
          for (i = 1; i <= NO; i++) { printf "\n%s\n\n%s", ORD[i], ADD[ORD[i]] > out }
          print "new"; exit }
        for (i = 1; i <= NO; i++) { m = split(ADD[ORD[i]], ls, "\n"); for (j = 1; j <= m; j++) if (ls[j] != "") print ORD[i] "\t" ls[j] > out }
        print "union" }' "$src")" || internal_error "reading the archive $(wiki_safe "$name") failed"
    case "$why" in
      conflict*) refuse "task merge: $(wiki_safe "$(_wtm_arch_rel "$name")") here holds another entry under ${why#*"$WIKI_TAB"} than the other copy's file of that name, which a stub names; the two archives cannot be joined. Rename one of them (and its stubs) by hand. Nothing was written." ;;
      none) continue ;;
      union) _wtm_insert_lines "$out" "$here" "$out.full"; printf '%s\t%s\tunion\t%s\n' "$name" "$src" "$out.full" >> "$3" ;;
      new) printf '%s\t%s\tnew\t%s\n' "$name" "$src" "$out" >> "$3" ;;
    esac
  done < "$RT/m.afiles"
}

# _wtm_arch_write <plan>: the planned archives written (each plan line'"'"'s new text: a new file, or
# this checkout'"'"'s file with the entry lines it lacked), each read back; WTM_ARCH_NEW lists the new
# files (the EXIT trap removes one while the record does not name it), WTM_ARCH_RELS their paths
_wtm_arch_write() {
  local name src how text here l
  WTM_ARCH_RELS=""
  while IFS="$WIKI_TAB" read -r name src how text; do
    [ -n "$name" ] || continue
    here="$(_wtm_arch_dir)/$name"
    if _wiki_abs "$WIKI_REL"; then _wt_no_links "$WIKI_DIR" "archive/tasks/$name"; else _wt_no_links "$WIKI_ROOT" "$WIKI_REL/archive/tasks/$name"; fi
    mkdir -p -- "$(_wtm_arch_dir)" || internal_error "cannot create $(wiki_safe "$(_wtm_arch_dir)")"
    if [ "$how" = new ]; then
      [ ! -e "$here" ] && [ ! -L "$here" ] || internal_error "$(wiki_safe "$(_wtm_arch_rel "$name")") appeared meanwhile"
      _wiki_write_tmp "$here" < "$text" || internal_error "writing $(wiki_safe "$(_wtm_arch_rel "$name")") failed"
      [ ! -e "$here" ] || { _wt_tmp_drop; internal_error "$(wiki_safe "$(_wtm_arch_rel "$name")") appeared meanwhile"; }
      WTM_ARCH_NEW="$WTM_ARCH_NEW$here$WIKI_NL"
      _wiki_rename_tmp "$here" || internal_error "writing $(wiki_safe "$(_wtm_arch_rel "$name")") failed"
    else
      _wiki_write_tmp "$here" < "$text" && _wiki_rename_tmp "$here" || internal_error "writing $(wiki_safe "$(_wtm_arch_rel "$name")") failed"
    fi
    set --
    while IFS= read -r l; do [ -n "$l" ] && set -- "$@" "$l"; done < "$text"
    wiki_reread_check "$here" "$@" || internal_error "$(wiki_safe "$(_wtm_arch_rel "$name")") was written, but reading it back misses a line (above)"
    WTM_ARCH_RELS="$WTM_ARCH_RELS$(_wtm_arch_rel "$name")$WIKI_NL"
  done < "$1"
}

# the EXIT trap while new archive files are written and the record is not: each new archive goes,
# but never one the record on disk names already [D10]
_wtm_arch_exit() {
  local rc=$? f
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    if [ -n "${WT_FILE:-}" ] && [ -f "$WT_FILE" ] && LC_ALL=C grep -qF "archive/tasks/${f##*/}" "$WT_FILE"; then continue; fi
    rm -f -- "$f"
  done <<EOF
${WTM_ARCH_NEW:-}
EOF
  WTM_ARCH_NEW=""
  (exit "$rc"); _wt_on_exit
}
_wtm_arch_rels_args() {  # prints WTM_ARCH_RELS as one line each (for a loop)
  printf '%s' "${WTM_ARCH_RELS:-}"
}

# --- merge --from --------------------------------------------------------------------------------

# _wtm_pick <framed file> <key> <where> <out text>: the one copy whose name (as --copies prints it:
# san(u8fix(label))) is <where>; sets WTM_PICK "<kind><TAB><where>" and writes its text to <out
# text>; exit 3 when none or more than one prints as that name. Call it in the main shell.
_wtm_pick() {
  local rel="" hits n
  [ -n "$WIKI_TOP_REL" ] && rel="$WIKI_TOP_REL/_tasks/$2.md"
  hits="$(WIKI_P="$3" WT_REL="$rel" WTM_OUT="$4" LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WT_AWK_ENT"'
    BEGIN { entinit(); REL = ENVIRON["WT_REL"]; want = ENVIRON["WIKI_P"]; out = ENVIRON["WTM_OUT"] }
    /^@\t/ { nc++; x = substr($0, 3); KIND[nc] = x; sub(/\t.*$/, "", KIND[nc]); WHERE[nc] = x; sub(/^[^\t]*\t/, "", WHERE[nc])
             nm[nc] = san(u8fix(label(nc))); if (nm[nc] == want) { hit++; if (hit == 1) pick = nc }; next }
    /^\|/ { if (nc == pick && hit == 1) print substr($0, 2) > out; next }
    END { if (hit == 1) { close(out); print KIND[pick] "\t" WHERE[pick] } else if (hit > 1) print "MANY\t" hit
          else { for (c = 1; c <= nc; c++) l = l (l == "" ? "" : ", ") nm[c]; print "NONE\t" l } }' < "$1")" ||
    internal_error "finding the copy named failed"
  case "$hits" in
    MANY"$WIKI_TAB"*) refuse "task merge: --from $(_wt_san_str "$3"): ${hits#*"$WIKI_TAB"} copies of $2 print as that name (a ? stands for a character that cannot be printed); rename or remove one. Nothing was written." ;;
    NONE"$WIKI_TAB"*) n="${hits#*"$WIKI_TAB"}"
      refuse "task merge: --from $(_wt_san_str "$3"): no copy of $2 is there; the copies are: ${n:-(none)} (task show --task $2 --copies names them). Nothing was written." ;;
  esac
  WTM_PICK="$hits"
}

# _wtm_newkey <key> <owner_key>: sets WTM_NEWKEY, the key another task with this key is saved
# under (add/add): <key>-<owner_key> when that is a key no copy has, else <key>-<n>, the first free n
# from 2. A key WTM_NEWKEY_SKIP lists (one per line: chosen already in this run) is not free. In
# the main shell: a git failure exits 1, never "free".
_wtm_key_free() {
  _wt_key_ok "$1" || return 1
  case "$WIKI_NL${WTM_NEWKEY_SKIP:-}" in *"$WIKI_NL$1$WIKI_NL"*) return 1 ;; esac
  ! _wt_taken "$1"
}
_wtm_newkey() {
  local key="$1" own="$2" k n
  k="$key-$own"
  if [ -n "$own" ] && [ "$own" != - ] && _wtm_key_free "$k"; then WTM_NEWKEY="$k"; return 0; fi
  n=2
  while [ $n -lt 100 ]; do
    k="$key-$n"
    if _wtm_key_free "$k"; then WTM_NEWKEY="$k"; return 0; fi
    n=$((n + 1))
  done
  refuse "task merge: no free key for the other task with key $key (tried $key-$own and $key-2..$key-99). Nothing was written."
}

# The locks of every key one run writes, taken before its first write and in key order (two runs
# never wait on each other in a circle), held until the run ends: --resolve writes several records
# (and, for an add/add, a record under a new key), and exit 3 must mean nothing was written.
# WTM_HELD: "<key><TAB><lock dir><TAB><owner line>" per line. R1-19's write path checks the one lock
# in WT_LOCK (_wt_lock_mine), so _wtm_held_use puts a held key's lock there for its write.
WTM_HELD=""
_wtm_lock_all() {  # <file: one key per line> <subject>: takes each lock, in key order
  local k
  LC_ALL=C sort -u -- "$1" > "$1.sorted" || internal_error "ordering the keys to lock failed"
  while IFS= read -r k; do
    [ -n "$k" ] || continue
    _wt_lock "$k" "$2 $k"
    WTM_HELD="$WTM_HELD$k$WIKI_TAB$WT_LOCK$WIKI_TAB$WT_LOCK_ME$WIKI_NL"
    WT_LOCK="" WT_LOCK_ME=""
  done < "$1.sorted"
}
_wtm_held_use() {  # <key>: its held lock becomes R1-19's current lock (WT_LOCK, WT_LOCK_ME)
  local k d o
  while IFS="$WIKI_TAB" read -r k d o; do
    [ "$k" = "$1" ] && { WT_LOCK="$d" WT_LOCK_ME="$o"; return 0; }
  done <<EOF
$WTM_HELD
EOF
  internal_error "the lock of $1 was not taken before the writes"
}
_wtm_unlock_held() {  # releases every held lock that is still this run's
  local k d o
  while IFS="$WIKI_TAB" read -r k d o; do
    [ -n "$d" ] || continue
    [ "$(_wt_owner "$d")" = "$o" ] && _wt_lock_drop "$d"
  done <<EOF
$WTM_HELD
EOF
  WTM_HELD="" WT_LOCK="" WT_LOCK_ME=""
}
# _wtm_stage_all <list: "<mode><TAB><path><TAB><its text>" a line>: every text into the index at its path,
# in one update-index (all of them, or none), through the filters git add uses; the hashes into <list>.sha
_wtm_stage_all() {
  local mode p f sha
  : > "$1.info"; : > "$1.sha"
  while IFS="$WIKI_TAB" read -r mode p f; do
    sha="$(wiki_git -c core.safecrlf=false hash-object -w --path="$p" --stdin < "$f")" && [ -n "$sha" ] || return 1
    printf '0 %s\t%s\0%s %s\t%s\0' "${sha//?/0}" "$p" "$mode" "$sha" "$p" >> "$1.info"      # mode 0: every stage of it goes
    printf '%s\n' "$sha" >> "$1.sha"
  done < "$1"
  wiki_git update-index -z --index-info < "$1.info"
}
_wtm_held_exit() {  # the EXIT trap while the locks are held; --resolve cut short after it staged says what is left
  local rc=$? p
  _wtm_unlock_held
  if [ "$rc" -ne 0 ] && [ -n "${WTM_LEFT:-}" ]; then
    wiki_err "task merge --resolve stopped partway. Nothing is lost: the merged text of every record is staged, and git merge --continue (or git commit; in a rebase: git rebase --continue) commits both sides' lines. The files below still hold the text from before: do not git add them; each command puts the staged text there (look at git diff first if you edited one):"
    while IFS= read -r p; do [ -z "$p" ] || wiki_err "  git -C $(_wt_q "$WIKI_TOP") checkout -- $(_wt_q "$p")"; done <<EOF
$WTM_LEFT
EOF
  fi
  (exit "$rc"); _wt_on_exit
}

# _wtm_save_other <text file> <key> <which copy, san() applied> <command> [<reserved key>]: another
# task's copy (its created differs) written as a record of its own in this checkout (header: two
# tasks, both kept). With <reserved key> (--resolve), the key was chosen, found free and locked
# before the run's first write (_wtm_lock_all), and its lock stays held.
_wtm_save_other() {
  local f="$1" key="$2" where="$3" cmd="$4" nk="${5:-}" own l
  own="$(_wt_fm_get "$f" owner_key)"
  _wtm_text_ok "$cmd" "$where" "$f"
  if [ -n "$nk" ]; then
    WT_KEY="$nk"
    _wtm_held_use "$nk"
    # only a write that bypasses the lock can get here: say exactly what holds
    [ ! -e "$WIKI_DIR/_tasks/$nk.md" ] && [ ! -L "$WIKI_DIR/_tasks/$nk.md" ] || { _wtm_left_drop "$(_wt_rel "$nk")"
      internal_error "task $cmd: $(wiki_safe "$(_wt_rel "$nk")") appeared while this run held its lock (a write outside the tool?): $where is staged under that name (git show :$(wiki_safe "$(_wt_rel "$nk")")), and the file there was left as it is"; }
  else
    _wt_unlock
    _wtm_newkey "$key" "$own"
    nk="$WTM_NEWKEY"
    WT_KEY="$nk"
    _wt_lock "$nk"
    if _wt_taken "$nk"; then refuse "task merge: $nk was taken meanwhile; run again. Nothing was written."; fi
  fi
  _wt_x_fm "$f" "$RT/m.other" task "$nk" || internal_error "rewriting the other task's key failed"
  WT_FILE="$WIKI_DIR/_tasks/$nk.md" WT_STEP=0 WT_CHECKS="" WT_ALLOWS=""
  rm -f -- "$RT/w.raw"
  cp -- "$RT/m.other" "$RT/w.0" || internal_error "staging the other task failed"
  while IFS= read -r l; do [ -n "$l" ] && _wt_check "$l"; done < "$RT/w.0"
  mkdir -p -- "$WIKI_DIR/_tasks" || internal_error "cannot create $(wiki_safe "$WIKI_DIR/_tasks")"
  _wt_no_links_here "$nk"
  _wt_finish
  if [ -n "${5:-}" ]; then WT_LOCK="" WT_LOCK_ME=""; else _wt_unlock; fi
  WTM_SAVED="$nk"
}

_wtm_cmd_from() {
  local key="$1" where="$2" pick kind src cr1 cr2 rel wn name asrc how atext held paths="" p changed=true mb wtop
  _wt_need_git
  _wt_secret "--from where" "$where"
  WT_KEY="$key"
  _wt_here_file WT_FILE "$key"
  [ -n "$WT_FILE" ] || refuse "task merge: this checkout has no copy of $key to merge into. Bring one here first (task attach --task $key, with --copy <where> to choose it). Nothing was written."
  rel="$(_wt_rel "$key")"
  wiki_budgets_load; wiki_rt; _wt_clock
  _wt_lock "$key"
  _wt_begin_write
  _wtm_frame_all "$key" "$RT/w.0" "$RT/m.framed"
  _wtm_pick "$RT/m.framed" "$key" "$where" "$RT/m.b"
  pick="$WTM_PICK"
  kind="${pick%%"$WIKI_TAB"*}"; src="${pick#*"$WIKI_TAB"}"
  wn="the copy on $(_wt_san_str "$where")"
  if [ "$kind" = worktree ] && [ "$src" = "$(_wt_abs "$key")" ]; then
    echo "task merge: $(_wt_san_str "$where") is this checkout's copy; nothing to merge (task merge --repair $key dedupes one copy)"
    return 0
  fi
  [ -f "$RT/m.b" ] || : > "$RT/m.b"
  cr1="$(_wt_fm_get "$RT/w.0" created)"; cr2="$(_wt_fm_get "$RT/m.b" created)"
  if [ "$cr1" != "$cr2" ]; then
    _wtm_save_other "$RT/m.b" "$key" "$wn" merge
    echo "task merge: $wn is another task (created $(_wt_san_str "${cr2:--}"), this one ${cr1:--}); it is not merged into $rel. It is saved beside it as $(_wt_rel "$WTM_SAVED") (task: $WTM_SAVED): two tasks, both kept. Memory commit:"
    _wtm_commit_line "docs(memory): keep $WTM_SAVED" "$(_wt_rel "$WTM_SAVED")"
    return 0
  fi
  _wtm_text_ok merge "$wn" "$RT/m.b" "$RT/w.0"
  # stubs need their archives: this checkout's, and those of the other copy's worktree or tree
  : > "$RT/m.arch"; : > "$RT/m.arch.files"
  if ! _wtm_has_stub "$RT/w.0" "$RT/m.b"; then _wtm_archives_of "$key" "$RT/m.arch"
  elif [ "$kind" = worktree ]; then _wtm_archives_of "$key" "$RT/m.arch" "dir:${src%/_tasks/"$key".md}/archive/tasks"
  else _wtm_archives_of "$key" "$RT/m.arch" "$src"; fi
  _wtm_maxids "$RT/s.framed" "$RT/w.0" "$RT/m.arch"
  # the common base [F2]: this copy at the merge base of HEAD and the other copy's commit (its
  # branch, or its worktree's HEAD); none when git cannot tell
  : > "$RT/m.base"; mb=""
  if [ -n "$WIKI_TOP_REL" ] && wiki_git rev-parse -q --verify HEAD^{commit} > /dev/null; then
    if [ "$kind" = worktree ]; then wtop="${src%/"$WIKI_TOP_REL"/_tasks/"$key".md}"; mb="$(_wt_git_in "$wtop" rev-parse -q --verify HEAD^{commit} 2>/dev/null)" || mb=""
    else mb="$src"; fi
    [ -z "$mb" ] || mb="$(wiki_git merge-base HEAD "$mb" 2>/dev/null)" || mb=""
    if [ -n "$mb" ] && wiki_git cat-file -e "$mb:$WIKI_TOP_REL/_tasks/$key.md" 2>/dev/null; then
      wiki_git cat-file blob "$mb:$WIKI_TOP_REL/_tasks/$key.md" | strip_cr > "$RT/m.base" || : > "$RT/m.base"
    fi
  fi
  WTM_NAME_A="this checkout's copy" WTM_NAME_B="$wn" _wtm_merge "$RT/w.0" "$RT/m.b" "$RT/m.out" "$RT/m.arch" "$( [ -s "$RT/m.base" ] && printf '%s' "$RT/m.base")"
  # the archives the merged stubs name come with them [D10], each checked first
  _wtm_arch_bring "$RT/m.out" "$RT/m.arch.files" "$RT/m.aplan"
  while IFS="$WIKI_TAB" read -r name asrc how atext; do
    held=""; [ "$how" = union ] && held="$(_wtm_arch_dir)/$name"
    _wtm_text_ok merge "the archive $(_wt_san_str "$name") on $(_wt_san_str "$where")" "$atext" ${held:+"$held"}
  done < "$RT/m.aplan"
  _wtm_same "$RT/m.out" "$RT/w.0" && changed=false
  if [ "$changed" = false ] && [ ! -s "$RT/m.aplan" ]; then
    echo "task merge: nothing to merge: $rel holds everything $wn holds"
    _wtm_report "$WTM_REPORT_F" "$WTM_LOCAL_SIDE"
    return 0
  fi
  WTM_ARCH_NEW=""
  trap '_wtm_arch_exit' EXIT
  _wtm_arch_write "$RT/m.aplan"
  [ "$changed" = false ] || _wtm_put_record "$RT/m.out"
  WTM_ARCH_NEW=""
  trap '_wt_on_exit' EXIT
  echo "task merge: merged $wn into $rel:"
  _wtm_report "$WTM_REPORT_F" "$WTM_LOCAL_SIDE"
  [ "$changed" = false ] || paths="$rel$WIKI_NL"
  if [ -n "$WTM_ARCH_RELS" ]; then
    echo "  archives that came with its stubs: $(printf '%s' "$WTM_ARCH_RELS" | LC_ALL=C awk -v BINMODE=3 'NF { o = o (o == "" ? "" : ", ") $0 } END { print o }')"
    paths="$paths$WTM_ARCH_RELS"
  fi
  echo "memory commit:"
  set --
  while IFS= read -r p; do [ -n "$p" ] && set -- "$@" "$p"; done <<EOF
$paths
EOF
  _wtm_commit_line "docs(memory): merge $key" "$@"
  [ "$changed" = false ] || _wt_budget_report "$WT_FILE"
  return 0
}

# --- merge --resolve -----------------------------------------------------------------------------

# _wtm_resolve_list <out>: "<path><TAB><stage><TAB><blob>" for every unmerged entry under _tasks/
# and archive/tasks/ (git ls-files -u -z)
_wtm_resolve_list() {
  wiki_git ls-files -u -z -- "$WIKI_TOP_REL/_tasks/" "$(_wtm_arch_top)/" | LC_ALL=C tr '\000' '\n' |
    LC_ALL=C awk -v BINMODE=3 '{ t = index($0, "\t"); if (!t) next; split(substr($0, 1, t - 1), m, " "); print substr($0, t + 1) "\t" m[3] "\t" m[2] "\t" m[1] }' > "$1"
  [ "${PIPESTATUS[*]}" = "0 0 0" ] || internal_error "git ls-files -u failed"
}
_wtm_stage_file() {  # <path> <stage>: the file holding that stage's text ("" when it has none)
  LC_ALL=C awk -v BINMODE=3 -F '\t' -v w="$1:$2" '$1 == w { print $2; exit }' "$RT/r.files"
}
_wtm_cur_file() {  # <path from the top> <out>: the work tree's file, CRs dropped; a link or no file: exit 3
  local f="$WIKI_TOP/$1"
  [ -f "$f" ] && [ ! -L "$f" ] || refuse "task merge --resolve: $(wiki_safe "$1") is not a regular file in the work tree (gone, or a link); resolve it by hand. Nothing was written."
  strip_cr "$f" > "$2" || internal_error "reading $(wiki_safe "$1") failed"
}

# _wtm_hand_lines <conflicted text> <out> <stage file>...: the lines of the conflicted text no stage
# holds (conflict markers and blank lines aside): "<line number><TAB><section><TAB><line>"
_wtm_hand_lines() {
  local f="$1" out="$2" a args=()
  shift 2
  for a in "$@"; do [ -n "$a" ] && [ "$a" != - ] && args[${#args[@]}]="$(_wtm_abs "$a")"; done
  WTM_LAST="$(_wtm_abs "$f")" LC_ALL=C awk -v BINMODE=3 'FILENAME != ENVIRON["WTM_LAST"] { sub(/\r$/, ""); h[$0] = 1; next }
    { sub(/\r$/, "") }
    /^## / { sec = $0 }
    /^(<<<<<<<|>>>>>>>|\|\|\|\|\|\|\|)( |$)/ || $0 == "=======" || /^[ \t]*$/ { next }
    !($0 in h) { print FNR "\t" sec "\t" $0 }' ${args[@]+"${args[@]}"} "$(_wtm_abs "$f")" > "$out" ||
    internal_error "reading the conflicted file failed"
}

# _wtm_hand_check <hand lines> <third out> <list out> <archive lines> <stage file>...: the lines written
# by hand into a conflicted record [N1]. Each must be a well-formed entry line in its own entry
# section that passes R1-19's input rules and whose identity and text are new to the stages and the
# archives: such a line goes to <third out> ("<heading><TAB><line>", the third side) and to <list out>
# ("<line number><TAB><ID><TAB><text>"). Any other line prints "<line number><TAB><what>" (the
# first one, its line number in the conflicted file) and the rest is not read.
_wtm_hand_check() {
  local hand="$1" third="$2" list="$3" x="$4" st=""
  shift 4
  for a in "$@"; do [ -n "$a" ] && [ "$a" != - ] && st="$st$a$WIKI_NL"; done
  WTM_THIRD="$third" WTM_HLIST="$list" WTM_X="$x" WTM_ST="$st" LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WT_AWK_ENT$_WT_AWK_TEXT$_WTM_AWK_LIB"'
    function ids_(s,   q, z, k) { for (q = 1; q <= 4; q++) { split("", z); idsof(s, substr("RDQN", q, 1), z); for (k in z) RETIRED[substr(k, 1, 1), k] = 1 } }
    function seen_(lt, s) { parse(s, lt); KID[lt, P_ID] = 1
      if (!((lt, P_IDENT) in KI)) KI[lt, P_IDENT] = P_ID
      if (P_ST) KST[lt, P_IDENT] = 1; if (P_BY == "user") KUS[lt, P_IDENT] = 1
      if (!((lt, P_IDENT) in KH) || hbetter(P_HOME, KH[lt, P_IDENT])) KH[lt, P_IDENT] = P_HOME
      t = ftbody(s, lt); if (!((lt, t) in TX)) TX[lt, t] = P_ID; if (P_ST) TXS[lt, t] = P_ID }
    function cmd(L, w) { if (w == "add") return (L == "R") ? "task rule" : (L == "D") ? "task decide" : (L == "Q") ? "task question" : "task note"
      return (L == "R") ? "task lift" : (L == "D") ? "task supersede" : (L == "Q") ? "task resolve" : "task prune" }
    function no(n, w) { print n "\t" w; exit }
    BEGIN { entinit(); third = ENVIRON["WTM_THIRD"]; list = ENVIRON["WTM_HLIST"]; printf "" > third; printf "" > list
      c = split(ENVIRON["WTM_ST"], fs, "\n")
      for (i = 1; i <= c; i++) { if (fs[i] == "") continue; lt = ""
        while (more_(getline s < fs[i])) { sub(/\r$/, "", s); ids_(s); if (s ~ /^## /) { lt = letter(s); continue }; if (isentry(s, lt) && !isstub(s)) seen_(lt, s); else if (isentry(s, lt)) KID[lt, idof(s)] = 1 }
        close(fs[i]) }
      if (ENVIRON["WTM_X"] != "") { lt = ""
        while (more_(getline s < ENVIRON["WTM_X"])) { if (substr(s, 1, 3) == "\001F " || s ~ /^## /) { lt = (s ~ /^## /) ? letter(s) : ""; continue }; if (isentry(s, lt) && !isstub(s)) seen_(lt, s) }
        close(ENVIRON["WTM_X"]) } }
    { n = $0; sub(/\t.*$/, "", n); r = substr($0, length(n) + 2); sec = r; sub(/\t.*$/, "", sec); s = substr(r, length(sec) + 2); L = letter(sec)
      if (!(L != "" && isentry(s, L))) no(n, "is not an entry line" (sec == "" ? "" : " (in the section " substr(san(u8fix(sec)), 1, 120) ")"))
      if (isstub(s)) no(n, "is a compaction stub written by hand")
      w = linebad(s, sec, L); if (w != "") no(n, "holds " w " (entry " idof(s) ")")
      parse(s, L); X = P_IDENT; id = P_ID; tx = ftbody(s, L)
      if ((L, X) in KI) { k = KI[L, X]
        if (P_ST && !((L, X) in KST)) no(n, "strikes " k " by hand: run " cmd(L, "strike") " " k " after resolving")
        if (!P_ST && ((L, X) in KST)) no(n, "brings back " k ", which is struck: a struck entry comes back only on the user'"'"'s word: after resolving, " cmd(L, "add") " \"" san(u8fix(tx)) "\" --reinstate")
        if (P_BY == "user" && !((L, X) in KUS)) no(n, "confirms " k " by hand: run task confirm " k " after resolving")
        if (L == "D" && P_HOME != KH[L, X]) no(n, "moves the home of " k " by hand: run task home " k " " san(u8fix(P_HOME)) " after resolving")
        no(n, "restates " k ", which is recorded already") }
      if (!P_ST && ((L, tx) in TXS)) no(n, "holds the text of " TXS[L, tx] ", which is struck: a struck entry comes back only on the user'"'"'s word: after resolving, " cmd(L, "add") " \"" san(u8fix(tx)) "\" --reinstate")
      if ((L, tx) in TX) no(n, "holds the text of " TX[L, tx] ", which is recorded already")
      if ((L, id) in KID) no(n, "takes " id ", which another entry holds: record it after resolving with " cmd(L, "add") " (it takes a free ID)")
      # an ID a renumbering took away (R1-19'"'"'s next ID never hands it out again) [round 3]
      if ((L, id) in RETIRED) no(n, "takes " id ", which a renumbering took away: record it after resolving with " cmd(L, "add") " (it takes a free ID)")
      print sec "\t" s > third; print n "\t" id "\t" tx > list }' < "$hand"
}

_wtm_left_drop() {  # <path>: its file is written
  local l="$WIKI_NL$WTM_LEFT"
  l="${l%%"$WIKI_NL$1$WIKI_NL"*}$WIKI_NL${l#*"$WIKI_NL$1$WIKI_NL"}"; WTM_LEFT="${l#"$WIKI_NL"}"
}
_wtm_cmd_resolve() {
  local key="$1" kind k p b1 b2 b3 s1 s2 s3 i=0 created2 created3 f4 f5 f6 f7 l bad ours nm nks="" x
  WTM_LEFT=""
  _wt_need_git
  [ -n "$WIKI_TOP_REL" ] || refuse "task merge --resolve: the wiki is not inside this work tree, so git holds no conflict in it. Nothing was written."
  wiki_budgets_load; wiki_rt; _wt_clock
  _wtm_resolve_list "$RT/r.u"
  # the records and archives in conflict (with --task, that key's only)
  LC_ALL=C awk -v BINMODE=3 -F '\t' -v top="$WIKI_TOP_REL" -v k="$key" '
    { p = $1; n = p; sub(/^.*\//, "", n); d = substr(p, 1, length(p) - length(n) - 1)
      if (d == top "/_tasks" && n ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[a-z0-9][a-z0-9-]*\.md$/) { kk = n; sub(/\.md$/, "", kk); kind = "rec" }
      else if (d == top "/archive/tasks" && n ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[a-z0-9][a-z0-9-]*-[0-9]+\.md$/) { kk = n; sub(/-[0-9]+\.md$/, "", kk); kind = "arch" }
      else next
      if (k != "" && kk != k) next
      if (!(p in seen)) { seen[p] = 1; ord[++np] = p; KIND[p] = kind; KEY[p] = kk }
      B[p, $2] = $3 }
    END { for (i = 1; i <= np; i++) { p = ord[i]; print KIND[p] "\t" KEY[p] "\t" p "\t" (B[p, 1] == "" ? "-" : B[p, 1]) "\t" (B[p, 2] == "" ? "-" : B[p, 2]) "\t" (B[p, 3] == "" ? "-" : B[p, 3]) } }' "$RT/r.u" > "$RT/r.list" ||
    internal_error "reading the conflicts failed"
  if [ ! -s "$RT/r.list" ]; then
    # a run killed between the index and the files: the entries are merged, the files are not written
    x=""
    for f4 in "$WIKI_TOP/$WIKI_TOP_REL/_tasks/$key"*.md "$WIKI_TOP/$(_wtm_arch_top)/$key"*.md; do
      wiki_regular_file "$f4" && LC_ALL=C grep -qE '^(<<<<<<<|>>>>>>>)' "$f4" && strip_cr "$f4" | LC_ALL=C grep -E '^(<<<<<<<|>>>>>>>)( |$)' > /dev/null || continue
      p="${f4#"$WIKI_TOP/"}"; _wt_staged_whole "$p" || continue
      x="$x$WIKI_NL  git -C $(_wt_q "$WIKI_TOP") checkout -- $(_wt_q "$p")"
    done
    [ -z "$x" ] || refuse "task merge --resolve: an earlier run was cut short after it staged the merged text. The files below still hold the text from before: do not git add them. Each command puts the staged text there (look at git diff first if you edited one):$x"
    echo "task merge --resolve: no task record${key:+ of $key} is in conflict here; nothing to resolve"
    return 0
  fi
  # every stage's text, one cat-file
  LC_ALL=C awk -v BINMODE=3 -F '\t' '{ for (i = 4; i <= 6; i++) if ($i != "-") print $3 ":" (i - 3) "\t" $i }' "$RT/r.list" > "$RT/r.plan"
  _wiki_frame_blobs "$(cat "$RT/r.plan")" > "$RT/r.framed" || internal_error "cannot read the conflict stages (git's message is above)"
  : > "$RT/r.files"
  WIKI_RT="$RT" LC_ALL=C awk -v BINMODE=3 '/^@\tref\t/ { if (f != "") close(f); n++; f = ENVIRON["WIKI_RT"] "/r.s." n; printf "" > f; print substr($0, 7) "\t" f > (ENVIRON["WIKI_RT"] "/r.files"); next }
    /^\|/ { print substr($0, 2) > f }' < "$RT/r.framed" || internal_error "reading the conflict stages failed"
  # 1. every check and every merge, before anything is written [D6]: the archives first (a merge
  # reads them; a conflicted one is the union of its two stages), then the records
  : > "$RT/r.archx"; : > "$RT/r.todo"
  while IFS="$WIKI_TAB" read -r kind k p b1 b2 b3; do
    [ "$kind" = arch ] || continue
    i=$((i + 1)); nm="$(_wt_san_str "$p")"
    s1="$(_wtm_stage_file "$p" 1)"; s2="$(_wtm_stage_file "$p" 2)"; s3="$(_wtm_stage_file "$p" 3)"
    [ -n "$s2" ] && [ -n "$s3" ] || refuse "task merge --resolve: $nm was deleted on one side; resolve it by hand (git add or git rm). Nothing was written."
    _wtm_cur_file "$p" "$RT/r.cur.$i"
    _wtm_text_ok "merge --resolve" "stage :2: (ours) of $nm" "$s2" ${s1:+"$s1"}
    _wtm_text_ok "merge --resolve" "stage :3: (theirs) of $nm" "$s3" ${s1:+"$s1"}
    _wtm_hand_lines "$RT/r.cur.$i" "$RT/r.hand.$i" "$s1" "$s2" "$s3"
    [ ! -s "$RT/r.hand.$i" ] || refuse "task merge --resolve: $nm holds a line in neither side (its line $(LC_ALL=C awk -v BINMODE=3 -F '\t' 'NR == 1 { print $1 }' "$RT/r.hand.$i")); an archive is never written by hand, so --resolve would drop it. Finish the file by hand (remove the conflict markers, keep the lines you want, git add), then run again. Nothing was written."
    _wtm_union "$s2" "$s3" "$RT/r.au.$i"
    { printf '\001F %s here\n' "${p##*/}"; cat "$RT/r.au.$i"; } >> "$RT/r.archx"
    printf 'arch\t%s\t%s\t%s\t%s\t-\t-\n' "$k" "$p" "$RT/r.au.$i" "$RT/r.cur.$i" >> "$RT/r.todo"
  done < "$RT/r.list"
  while IFS="$WIKI_TAB" read -r kind k p b1 b2 b3; do
    [ "$kind" = rec ] || continue
    i=$((i + 1)); nm="$(_wt_san_str "$p")"
    s1="$(_wtm_stage_file "$p" 1)"; s2="$(_wtm_stage_file "$p" 2)"; s3="$(_wtm_stage_file "$p" 3)"
    [ -n "$s2" ] && [ -n "$s3" ] ||
      refuse "task merge --resolve: $nm was deleted on one side and changed on the other; a record is never deleted by a merge: keep it (git checkout --ours or --theirs, then git add) or remove it (git rm) by hand. Nothing was written."
    _wtm_cur_file "$p" "$RT/r.cur.$i"
    # during a rebase the stages swap sides: both are checked, every line the base lacks [D9]
    _wtm_text_ok "merge --resolve" "stage :2: (ours) of $nm" "$s2" ${s1:+"$s1"}
    _wtm_text_ok "merge --resolve" "stage :3: (theirs) of $nm" "$s3" ${s1:+"$s1"}
    _wtm_hand_lines "$RT/r.cur.$i" "$RT/r.hand.$i" "$s1" "$s2" "$s3"
    created2="$(_wt_fm_get "$s2" created)"; created3="$(_wt_fm_get "$s3" created)"
    if [ "$created2" != "$created3" ]; then
      [ ! -s "$RT/r.hand.$i" ] || refuse "task merge --resolve: $nm holds two tasks (their created differ) and a line in neither side (its line $(LC_ALL=C awk -v BINMODE=3 -F '\t' 'NR == 1 { print $1 }' "$RT/r.hand.$i")) that belongs to neither for sure; finish the file by hand, then run again. Nothing was written."
      # theirs becomes a record of its own: every line of it is checked, and its key is chosen
      # now (locked, and found free again under that lock, before the first write)
      _wtm_text_ok "merge --resolve" "stage :3: (theirs) of $nm" "$s3"
      WTM_NEWKEY_SKIP="$nks" _wtm_newkey "$k" "$(_wt_fm_get "$s3" owner_key)"
      nks="$nks$WTM_NEWKEY$WIKI_NL"
      _wt_no_links_here "$WTM_NEWKEY"
      printf 'addadd\t%s\t%s\t%s\t%s\t%s\t%s\n' "$k" "$p" "$s2" "$RT/r.cur.$i" "$s3" "$WTM_NEWKEY" >> "$RT/r.todo"
      continue
    fi
    ours="$s2"
    WT_KEY="$k"
    _wtm_archives_of "$k" "$RT/r.arch.$i"
    cat "$RT/r.archx" >> "$RT/r.arch.$i"
    : > "$RT/r.hlist.$i"
    if [ -s "$RT/r.hand.$i" ]; then
      # the lines written by hand: a new entry each, under task rule's rules, or refused [N1]
      bad="$(_wtm_hand_check "$RT/r.hand.$i" "$RT/r.third.$i" "$RT/r.hlist.$i" "$RT/r.arch.$i" "$s1" "$s2" "$s3")" || internal_error "reading the lines written by hand failed"
      [ -z "$bad" ] || refuse "task merge --resolve: $nm holds a line written by hand (its line ${bad%%"$WIKI_TAB"*}) that ${bad#*"$WIKI_TAB"}; --resolve takes only a new entry line written by hand. Remove that line (then run again), or finish the file by hand (remove the conflict markers, git add). Nothing was written."
      _wtm_insert_lines "$RT/r.third.$i" "$s2" "$RT/r.o.$i"
      ours="$RT/r.o.$i"
    fi
    WT_SCOPE_KEY=""
    _wt_write_scope "$k" "$s2"
    _wtm_maxids "$RT/s.framed" "$ours" "$s3" "$RT/r.arch.$i"
    WT_SCOPE_KEY=""
    WTM_NAME_A="ours ($nm :2$( [ "$ours" = "$s2" ] || printf ' and the lines written by hand'))" WTM_NAME_B="theirs ($nm :3)" \
      _wtm_merge "$ours" "$s3" "$RT/r.out.$i" "$RT/r.arch.$i" "$( [ -n "$s1" ] && [ -s "$s1" ] && printf '%s' "$s1")"
    cp -- "$WTM_REPORT_F" "$RT/r.rep.$i" || internal_error "keeping the merge report failed"
    printf 'rec\t%s\t%s\t%s\t%s\t%s\t%s\n' "$k" "$p" "$RT/r.out.$i" "$RT/r.cur.$i" "$WTM_LOCAL_SIDE:$RT/r.rep.$i" "$( [ "$ours" = "$s2" ] && printf '-' || printf '%s' "$RT/r.hlist.$i")" >> "$RT/r.todo"
  done < "$RT/r.list"
  # 2. the lock of every key this run writes (an add/add's new key too), in key order, before the
  # first write; under them, every new key is still free and every conflicted file still holds
  # what was read: else exit 3, and nothing was written [D6]
  LC_ALL=C awk -v BINMODE=3 -F '\t' '{ print $2; if ($1 == "addadd") print $7 }' "$RT/r.todo" > "$RT/r.keys" ||
    internal_error "listing the keys to lock failed"
  trap '_wtm_held_exit' EXIT
  _wtm_lock_all "$RT/r.keys" "task merge --resolve: record"
  while IFS="$WIKI_TAB" read -r kind k p f4 f5 f6 f7; do
    [ "$kind" = addadd ] || continue
    _wt_taken "$f7" && refuse "task merge --resolve: $f7, the key chosen for the other task in $(_wt_san_str "$p") (theirs: its created differs), was taken by another write while --resolve ran; nothing was written. Run it again: it chooses another key."
  done < "$RT/r.todo"
  while IFS="$WIKI_TAB" read -r kind k p f4 f5 f6 f7; do
    strip_cr "$WIKI_TOP/$p" 2>/dev/null | cmp -s - "$f5" ||
      refuse "task merge --resolve: $(_wt_san_str "$p") changed while --resolve ran; nothing was written. Run it again."
    # what would stop the write below stops it here, before the index changes
    if IFS= read -r -d '' x < "$WIKI_TOP/$p"; then internal_error "$(_wt_san_str "$p") holds a NUL byte; a write would lose the rest of that line, so nothing was written: remove it by hand"; fi
    [ -w "$WIKI_TOP/$p" ] && [ -w "$WIKI_TOP/${p%/*}" ] ||
      refuse "task merge --resolve: $(_wt_san_str "$p") or its directory is read-only. Nothing was written."
    if [ "$kind" = arch ]; then _wt_no_links "$WIKI_TOP" "$p"; else WT_FILE_TOP="" _wt_no_links_here "$k"; fi
  done < "$RT/r.todo"
  # 3. the index, all of it at once [R1-32 review]: from here on a commit holds both sides' lines
  : > "$RT/r.idx"
  while IFS="$WIKI_TAB" read -r kind k p f4 f5 f6 f7; do
    x="$(WIKI_P="$p" LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 == ENVIRON["WIKI_P"] && $2 == 2 { print $4; exit }' "$RT/r.u")"
    case "$x" in 100644|100755) ;; *) refuse "task merge --resolve: $(_wt_san_str "$p") is no regular file in the index (mode ${x:-none}); resolve it by hand. Nothing was written." ;; esac
    printf '%s\t%s\t%s\n' "$x" "$p" "$f4" >> "$RT/r.idx"
    WTM_LEFT="$WTM_LEFT$p$WIKI_NL"
    [ "$kind" = addadd ] || continue
    _wt_x_fm "$f6" "$RT/r.oth.$f7" task "$f7" || internal_error "rewriting the other task's key failed"
    printf '100644\t%s\t%s\n' "$(_wt_rel "$f7")" "$RT/r.oth.$f7" >> "$RT/r.idx"
    WTM_LEFT="$WTM_LEFT$(_wt_rel "$f7")$WIKI_NL"
  done < "$RT/r.todo"
  x="$WTM_LEFT"; WTM_LEFT=""
  _wtm_stage_all "$RT/r.idx" ||
    internal_error "staging the merged records failed (git's message is above); nothing was staged or written. Remove what stopped it (an index.lock another program holds goes by itself), then run task merge --resolve again"
  WTM_LEFT="$x"
  # 4. the files, under the locks taken above (released when the run ends)
  while IFS="$WIKI_TAB" read -r kind k p f4 f5 f6 f7; do
    WT_KEY="$k" WT_FILE="$WIKI_TOP/$p"; nm="$(_wt_san_str "$p")"
    case "$kind" in
      arch)
        _wtm_held_use "$k"
        _wt_no_links "$WIKI_TOP" "$p"
        strip_cr "$WT_FILE" | cmp -s - "$f5" || { _wtm_left_drop "$p"; internal_error "$nm changed while --resolve ran: its file was left as it is, and the merged text is staged (git diff shows the two)"; }
        _wiki_write_tmp "$WT_FILE" < "$f4" && _wiki_rename_tmp "$WT_FILE" || internal_error "writing $nm failed"
        set --; while IFS= read -r l; do [ -n "$l" ] && set -- "$@" "$l"; done < "$f4"
        wiki_reread_check "$WT_FILE" "$@" || internal_error "$nm was written, but reading it back misses a line (above)"
        WT_LOCK="" WT_LOCK_ME=""
        _wtm_left_drop "$p"
        echo "resolved $nm: the archive holds both sides' lines; staged" ;;
      rec)
        _wtm_held_use "$k"
        WTM_CONFLICTED=1 _wt_begin_write
        cmp -s -- "$RT/w.0" "$f5" || { _wtm_left_drop "$p"; internal_error "$nm changed while --resolve ran: its file was left as it is, and the merged text is staged (git diff shows the two)"; }
        _wtm_put_record "$f4"
        WT_LOCK="" WT_LOCK_ME=""
        _wtm_left_drop "$p"
        if [ "$f7" != - ]; then
          echo "resolved $nm: both sides merged, with the entry lines written by hand into the conflicted file; staged"
          echo "  written by hand, now entries: $(LC_ALL=C awk -v BINMODE=3 -F '\t' '{ o = o (o == "" ? "" : ", ") $2 " (its line " $1 ")" } END { print o }' "$f7")"
          while IFS="$WIKI_TAB" read -r l id x; do case "$id" in R*) _wt_w24 "$id" "$x" ;; esac; done < "$f7"
        else echo "resolved $nm: both sides merged; staged"; fi
        _wtm_report "${f6#*:}" "${f6%%:*}" ;;
      addadd)
        _wtm_held_use "$k"
        WTM_CONFLICTED=1 _wt_begin_write
        cmp -s -- "$RT/w.0" "$f5" || { _wtm_left_drop "$p"; internal_error "$nm changed while --resolve ran: its file was left as it is, and the merged text is staged (git diff shows the two)"; }
        _wtm_put_record "$f4"
        WT_LOCK="" WT_LOCK_ME=""
        _wtm_left_drop "$p"
        _wtm_save_other "$f6" "$k" "stage :3: (theirs) of $nm" "merge --resolve" "$f7"
        _wtm_left_drop "$(_wt_rel "$WTM_SAVED")"
        echo "resolved $nm: two tasks share the key (their created differ): ours stays, theirs is $(_wt_rel "$WTM_SAVED") (task: $WTM_SAVED); both staged" ;;
    esac
  done < "$RT/r.todo"
  _wtm_unlock_held
  trap '_wt_on_exit' EXIT
  # each file is what the index holds, and git status need not read them again (a busy index: it will)
  LC_ALL=C cut -f2 "$RT/r.idx" > "$RT/r.done"
  wiki_git -c core.safecrlf=false hash-object --stdin-paths < "$RT/r.done" > "$RT/r.have" && cmp -s -- "$RT/r.have" "$RT/r.idx.sha" ||
    internal_error "a file differs from its staged text after --resolve (git diff names it); the staged text holds both sides' lines"
  wiki_git update-index -q --refresh > /dev/null 2>&1 || :
  echo "next: git merge --continue (or git commit; in a rebase: git rebase --continue)"
  return 0
}

# --- verify-merge and the scan -------------------------------------------------------------------

# The scan's test [D4, F1], over the blobs of one cat-file: per (merge, record) row, the merge's
# copy against each parent's, row by row (the rows and their pairing of THE MERGE: the same ID and
# identity, else one identity under another ID). A parent's row no row of the merge pairs with is
# lost; a struck (or stubbed) row the merge holds in force lost its strike; the user's row the
# merge holds as the agent's lost its confirmation; a decision's home less promoted in the merge
# lost its home, unless the merge took it from another parent that changed it since the merge base
# [F2]. A stub's identity comes from the archive blob of its own commit: the archives the merge
# changed against a parent come in the same diff-tree; any other one, and the merge base of a home
# in question, in a second read (one git merge-base per such merge, one cat-file in all), only when
# some row needs them [N5]. Prints "item<TAB><merge><TAB><key><TAB><kind><TAB><letter><TAB><IDs>
# <TAB><identity><TAB><count or rank>" (kind: lost, strike, by, home, dup, twice), "par<TAB><merge>
# <TAB><key><TAB><path><TAB><parent blobs><TAB><merge commit><TAB><parent commits><TAB><merge
# blob>", and, on the first read, "need<TAB>..." lines for the second.
_WTM_AWK_SCAN='
function keyof(p,   n) { n = p; sub(/^.*\//, "", n); sub(/\.md$/, "", n); return n }
function nameof(p,   n) { n = p; sub(/^.*\//, "", n); return n }
function zero(b) { return b == "" || b ~ /^0+$/ }
function blobline(id, s,   k, L) {
  NL_[id]++
  if (NL_[id] == 1 && s == "---") { FMO[id] = 1; return }
  if (FMO[id]) { if (s == "---") { FMO[id] = 0; return }
    k = fmkey(s); if (k == "created" && !(id in CRS)) { CRS[id] = 1; CR[id] = fmval(s) }; return }
  if (s ~ /^## /) { LT_[id] = letter(s); return }
  L = LT_[id]; if (!isentry(s, L)) return
  BE[id, ++BEN[id]] = L; BES[id, BEN[id]] = s
  parse(s, L)
  if (!P_STUB && !((id, L, P_ID) in ARB)) ARB[id, L, P_ID] = P_IDENT
  CNTI[id, L P_ID]++; if (!((id, L P_ID) in SEENI)) { SEENI[id, L P_ID] = 1; IDL[id, ++NIDL[id]] = L P_ID } }
function readraw(f,   s, need, id, h, first) { need = -1
  while (more_(getline s < f)) {
    if (need < 0) {
      if (s ~ /^[0-9a-f]+ blob [0-9]+$/) { split(s, h, " "); id = h[1]; need = h[3] + 1; CR[id] = CR[id]; first = 1; RESP[++NRESP] = id }
      else if (s ~ / missing$/) { if (f == ENVIRON["WTM_RAW"]) { print "missing\t" s; exit 2 }; RESP[++NRESP] = "0" }
      continue }
    need -= length(s) + 1
    if (need > 0 || s != "") { if (first) { first = 0; if (sub(/^\357\273\277/, "", s) && s ~ /^\r?$/) { if (need <= 0) need = -1; continue } }
      sub(/\r$/, "", s); blobline(id, s) }
    if (need <= 0) need = -1 }
  if (need > 0) exit 1               # git stopped in the middle of a blob
  close(f) }
# the identity a stub names: the archive blob of its commit (role 0: the merge, k: parent k)
function sident(r, role, L, s,   f, ab, c) { f = stubfile(s); parse(s, L)
  ab = (role == 0) ? MAB[MC[r], f] : PAB[MC[r], role, f]
  if (zero(ab)) { c = (role == 0) ? MC[r] : PCOM[r, role]
    if (!PHASE2 && c != "") NEED["arch\t" MC[r] "\t" role "\t" c "\t" f] = 1
    return "" }
  return ((ab, L, P_ID) in ARB) ? ARB[ab, L, P_ID] : "" }
function tload(t, b, r, role,   i, L, s) { if (t in TLOADED) return; TLOADED[t] = 1
  if (zero(b)) { EN[t] = 0; return }
  for (i = 1; i <= BEN[b]; i++) { L = BE[b, i]; s = BES[b, i]; etadd(t, L, s, isstub(s) ? sident(r, role, L, s) : "") }
  etfold(t) }
function item(r, kind, L, ids, ident, x,   k) { k = MS[r] SUBSEP keyof(MP[r]) SUBSEP kind SUBSEP L ids
  if (k in DONE_) return; DONE_[k] = 1
  print "item\t" MS[r] "\t" keyof(MP[r]) "\t" kind "\t" L "\t" ids "\t" ident "\t" x }
# the merge base'"'"'s home of a merge row (its ID and identity, else its identity); "\001" unknown
function basehome(r, tm, m,   tb, n, c, ids, i, h) { if (!((MC[r], MP[r]) in BASEB)) return "\001"
  tb = "b" r; tload(tb, BASEB[MC[r], MP[r]], r, -1); h = "\001"
  c = split(EIDS[tm, m], ids, " ")
  for (n = 1; n <= EN[tb]; n++) { if ((tb, n) in EDEAD || EL[tb, n] != EL[tm, m] || EX[tb, n] != EX[tm, m]) continue
    rowstate(tb, n); if (h == "\001") h = RHM
    for (i = 1; i <= c; i++) if (index(" " EIDS[tb, n] " ", " " ids[i] " ")) return RHM }
  return h }
BEGIN { entinit(); PHASE2 = (ENVIRON["WTM_RAW2"] != "")
  readraw(ENVIRON["WTM_RAW"]); NRESP = 0
  nr = 0
  while (more_(getline row < ENVIRON["WTM_TAB"])) { split(row, f, "\t")
    if (f[1] == "arch") { np = split(f[5], pb, " "); MAB[f[6], nameof(f[3])] = f[4]; for (k = 1; k <= np; k++) PAB[f[6], k, nameof(f[3])] = pb[k]; continue }
    nr++; MS[nr] = f[2]; MP[nr] = f[3]; MBL[nr] = f[4]; PBL[nr] = f[5]; MC[nr] = f[6]; PCL[nr] = f[7]; BYM[f[2], ++NBYM[f[2]]] = nr
    q = split(f[7], pc, " "); for (k = 1; k <= q; k++) PCOM[nr, k] = pc[k] }
  close(ENVIRON["WTM_TAB"])
  # the second read: "arch<TAB><merge><TAB><role><TAB><name>" or "base<TAB><merge><TAB><path>", one per
  # response, in order
  if (PHASE2) { readraw(ENVIRON["WTM_RAW2"]); i = 0
    while (more_(getline l < ENVIRON["WTM_MAP2"])) { i++; split(l, f, "\t"); b = RESP[i]
      if (f[1] == "arch") { if (f[3] == 0) MAB[f[2], f[4]] = b; else PAB[f[2], f[3], f[4]] = b }
      else if (f[1] == "base") BASEB[f[2], f[3]] = b } }
  for (r = 1; r <= nr; r++) { c = MS[r]; mb = MBL[r]; key = keyof(MP[r]); np = split(PBL[r], pb, " ")
    print "par\t" c "\t" key "\t" MP[r] "\t" PBL[r] "\t" MC[r] "\t" PCL[r] "\t" mb
    # each parent against the merge'"'"'s copy (an add/add of two tasks: the <key>-<...>.md the merge added)
    # (a parent whose copy is the merge'"'"'s own is paired too: its homes say what the merge took)
    for (k = 1; k <= np; k++) { b = pb[k]; TG[r, k] = ""; if (zero(b)) continue
      tgt = mb
      if (!zero(tgt) && CR[b] != CR[tgt]) {
        tgt = "0"; for (q = 1; q <= NBYM[c]; q++) { r2 = BYM[c, q]; if (r2 == r) continue
          if (substr(keyof(MP[r2]), 1, length(key) + 1) == key "-" && !zero(MBL[r2]) && CR[MBL[r2]] == CR[b]) { tgt = MBL[r2]; break } } }
      TG[r, k] = tgt; tm = "m" r "_" tgt; tp = "p" r "_" k
      tload(tm, tgt, r, 0); tload(tp, b, r, k); ematch(tp, tm, tp "|" tm)
      for (n = 1; n <= EN[tp]; n++) if (!((tp, n) in EDEAD) && ((tp "|" tm, n) in PA)) { rowstate(tp, n); if (!RSTUB) PHOME[r, k, PA[tp "|" tm, n]] = RHM } }
    for (k = 1; k <= np; k++) { b = pb[k]; tgt = TG[r, k]; if (tgt == "" || b == mb) continue
      tm = "m" r "_" tgt; tp = "p" r "_" k; p = tp "|" tm
      for (n = 1; n <= EN[tp]; n++) { if ((tp, n) in EDEAD) continue; L = EL[tp, n]; id = EID[tp, n]; X = EX[tp, n]
        if (zero(tgt)) { xcount(tp, L, X); item(r, "lost", L, id, X, XC); continue }
        if (!((p, n) in PA)) {
          # a stub whose archive cannot be told: held when the merge holds that line or that ID
          if (EU[tp, n]) { held = 0; for (m = 1; m <= EN[tm]; m++) if (!((tm, m) in EDEAD) && index(" " EIDS[tm, m] " ", " " id " ")) held = 1
            if (!held) item(r, "lost", L, id, "", 0); continue }
          xcount(tp, L, X); item(r, "lost", L, id, X, XC); continue }
        m = PA[p, n]
        rowstate(tp, n); ist = RST; iuser = RUSER; ihr = RHR; ihm = RHM; istub = RSTUB
        rowstate(tm, m)
        if (ist && !RST) { xcount(tp, L, X); item(r, "strike", L, id, X, XL) }
        if (iuser && !RUSER && !RSTUB) item(r, "by", L, id, X, "")
        if (L == "D" && !istub && !RSTUB && ihm != RHM) { mhm = RHM
          # the merge took another parent'"'"'s value: is either side'"'"'s change since the merge base lost? [F2, M2]
          other = 0; for (j = 1; j <= np; j++) if (j != k && ((r, j, m) in PHOME) && PHOME[r, j, m] == mhm) other = 1
          if (hbetter(ihm, mhm)) {
            # less promoted in the merge: a loss, unless that parent changed it since the base
            took = other
            if (took) { bh = basehome(r, tm, m)
              if (bh == "\001") { if (!PHASE2 && np == 2) NEED["base\t" MC[r] "\t" MP[r] "\t" PCL[r]] = 1; if (!PHASE2) took = 0 }
              else if (bh == mhm) took = 0 }
            if (!took) item(r, "home", L, id, X, ihr ":" ihm ":d") }
          else if (other) {
            # more promoted in the merge, as another parent has it: this parent'"'"'s move back is lost when
            # it moved it since the base and the merge kept the base'"'"'s value (only parents that differ)
            bh = basehome(r, tm, m)
            if (bh == "\001") { if (!PHASE2 && np == 2) NEED["base\t" MC[r] "\t" MP[r] "\t" PCL[r]] = 1 }
            else if (bh == mhm && ihm != bh) item(r, "home", L, id, X, ihr ":" ihm ":b") } } } }
    if (!zero(mb)) {
      # an ID twice that no parent had twice; one entry in force under two IDs that no parent had so
      for (q = 1; q <= NIDL[mb]; q++) { li = IDL[mb, q]; if (CNTI[mb, li] < 2) continue
        mx = 0; for (k = 1; k <= np; k++) if (!zero(pb[k]) && CNTI[pb[k], li] > mx) mx = CNTI[pb[k], li]
        if (CNTI[mb, li] > mx) item(r, "dup", substr(li, 1, 1), substr(li, 2), "", "") }
      tm = "m" r "_" mb; tload(tm, mb, r, 0)
      for (m = 1; m <= EN[tm]; m++) { if ((tm, m) in EDEAD) continue; cm = split(EIDS[tm, m], z, " "); if (cm < 2) continue
        mx = 1; for (k = 1; k <= np; k++) { if (zero(pb[k])) continue; tp = "p" r "_" k; tload(tp, pb[k], r, k)
          for (n = 1; n <= EN[tp]; n++) if (!((tp, n) in EDEAD) && EL[tp, n] == EL[tm, m] && EX[tp, n] == EX[tm, m] && split(EIDS[tp, n], zz, " ") > mx) mx = split(EIDS[tp, n], zz, " ") }
        if (cm > mx) { ids = EIDS[tm, m]; item(r, "twice", EL[tm, m], ids, EX[tm, m], "") } } } }
  if (!PHASE2) for (k in NEED) print "need\t" k
  exit 0 }'

# Which findings this checkout's working copy repaired already [D4]: stdin, the findings; WTM_CUR, per
# key "\001K <key>", that key's archives (framed as _wtm_archives_of frames them), "\001R", its
# record. Prints each finding with a last field: 1 repaired, 0 not. Row by row [F1]: the row of the
# finding'"'"'s ID and identity when the copy holds it, else the identity'"'"'s rows.
_WTM_AWK_REPAIRED='
function flush_(   n, t) { if (key == "") return; etfold(key) }
BEGIN { entinit(); f = ENVIRON["WTM_CUR"]
  while (more_(getline s < f)) {
    if (substr(s, 1, 3) == "\001K ") { flush_(); key = substr(s, 4); mode = "a"; lt = ""; af = ""; continue }
    if (substr(s, 1, 3) == "\001F ") { af = substr(s, 4); sub(/ [^ ]*$/, "", af); lt = ""; continue }
    if (s == "\001R") { mode = "r"; lt = ""; continue }
    if (s ~ /^## /) { lt = letter(s); continue }
    if (!isentry(s, lt)) continue
    parse(s, lt)
    if (mode == "a") { if (!P_STUB && !((key, af, lt, P_ID) in CA)) CA[key, af, lt, P_ID] = P_IDENT; continue }
    CID[key, lt P_ID]++
    sid = ""; if (P_STUB) { ff = stubfile(s); if ((key, ff, lt, P_ID) in CA) sid = CA[key, ff, lt, P_ID] }
    etadd(key, lt, s, sid) }
  flush_(); close(f) }
function exact(t, L, id, X,   n) { for (n = 1; n <= EN[t]; n++) if (!((t, n) in EDEAD) && EL[t, n] == L && EX[t, n] == X && index(" " EIDS[t, n] " ", " " id " ")) return n; return 0 }
$1 != "item" { print; next }
{ split($0, x, "\t"); key = x[3]; kind = x[4]; L = x[5]; ids = x[6]; X = x[7]; rp = 0
  n = (X != "") ? exact(key, L, ids, X) : 0
  if (kind == "lost") { if (X == "") rp = (CID[key, L ids] + 0 > 0); else if (n) rp = 1; else { xcount(key, L, X); rp = (XC >= x[8] + 0) } }
  else if (kind == "strike") { if (n) { rowstate(key, n); rp = RST } else { xcount(key, L, X); rp = (XC > 0 && XL <= x[8] + 0) } }
  else if (kind == "by") { if (n) { rowstate(key, n); rp = RUSER || RSTUB } }
  else if (kind == "home") { split(x[8], hh, ":"); if (n) { rowstate(key, n); rp = (hh[3] == "b") ? (RHM == hh[2] || RSTUB) : (RHR >= hh[1] + 0 || RHM == hh[2] || RSTUB) } }
  else if (kind == "dup") rp = (CID[key, L ids] + 0 <= 1)
  else if (kind == "twice") { c = 0; for (m = 1; m <= EN[key]; m++) if (!((key, m) in EDEAD) && EL[key, m] == L && EX[key, m] == X) { rowstate(key, m); if (!RST) c += split(EIDS[key, m], zz, " ") }; rp = (c <= 1) }
  print $0 "\t" rp }'

# wiki_task_merges <format>: of the merge commits on stdin (one hash a line), those that changed a
# record against a parent, in the order given, in git log's <format>. The merges of a range are
# listed first, without a path (git rev-list --merges <range>), and filtered here: asked for a range
# and a path at once, git compares a merge only with its parents inside the range, so the usual loss (a
# branch takes its own copy when it merges main: the merge equals its one parent in main..HEAD) is
# not listed as soon as main has moved on [R1-21 review: A1]. Returns git's status.
wiki_task_merges() {
  cat > "$RT/v.given" || return 1
  [ -s "$RT/v.given" ] || return 0
  wiki_git log --stdin --no-walk=unsorted --merges --full-history --format="$1" -- "$WIKI_TOP_REL/_tasks/" < "$RT/v.given"
}

# _wtm_scan <mode: range|nowalk> <rev>...: every merge commit that touched a record (header), into
# $RT/v.find: the findings ("item ..." as _WTM_AWK_SCAN prints them, a last field: repaired 1|0),
# newest merge first; and the "par" rows. One git log (a range: one rev-list before it), one
# diff-tree --stdin, one cat-file.
_wtm_scan() {
  local mode="$1" dir adir k
  shift
  dir="$WIKI_TOP_REL/_tasks/"; adir="$(_wtm_arch_top)/"
  : > "$RT/v.find"
  if [ "$mode" = nowalk ]; then
    wiki_git log --no-walk --merges --full-history --format='%H %h %P' --end-of-options "$@" -- "$dir" > "$RT/v.log" ||
      internal_error "git log failed (the merges given)"
  else
    wiki_git rev-list --merges --end-of-options "$@" > "$RT/v.range" || internal_error "git rev-list failed (the merges in the range)"
    wiki_task_merges '%H %h %P' < "$RT/v.range" > "$RT/v.log" || internal_error "git log failed (the merges in the range)"
  fi
  [ -s "$RT/v.log" ] || return 0
  LC_ALL=C awk -v BINMODE=3 '{ for (i = 3; i <= NF; i++) print $1 " " $i }' "$RT/v.log" > "$RT/v.pairs"
  wiki_git diff-tree --stdin --always -r --raw --no-abbrev --no-renames -- "$dir" "$adir" < "$RT/v.pairs" > "$RT/v.dt" ||
    internal_error "git diff-tree failed (the merges' records)"
  # per (merge, record or archive): the merge's blob and each parent's
  WIKI_D="$dir" WIKI_AD="$adir" LC_ALL=C awk -v BINMODE=3 '
    FILENAME == ARGV[1] { M[++nm] = $1; S[$1] = $2; np[$1] = NF - 2; PC[$1] = ""; for (i = 3; i <= NF; i++) PC[$1] = PC[$1] (i > 3 ? " " : "") $i; next }
    /^[0-9a-f]+$/ { cur = $0; pi[cur]++; k = pi[cur]; next }
    substr($0, 1, 1) == ":" { t = index($0, "\t"); p = substr($0, t + 1); n = p; sub(/^.*\//, "", n); d = substr(p, 1, length(p) - length(n))
      if (d == ENVIRON["WIKI_D"] && n ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[a-z0-9][a-z0-9-]*\.md$/) kind = "rec"
      else if (d == ENVIRON["WIKI_AD"] && n ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[a-z0-9][a-z0-9-]*-[0-9]+\.md$/) kind = "arch"
      else next
      split(substr($0, 1, t - 1), m, " "); if (!((cur, p) in seen)) { seen[cur, p] = 1; P[cur, ++NP[cur]] = p; K[cur, p] = kind }
      PB[cur, k, p] = m[3]; MB[cur, p] = m[4]; LISTED[cur, k, p] = 1 }
    END { for (i = 1; i <= nm; i++) { c = M[i]
        for (j = 1; j <= NP[c]; j++) { p = P[c, j]; o = ""
          for (k = 1; k <= np[c]; k++) o = o (k > 1 ? " " : "") (((c, k, p) in LISTED) ? PB[c, k, p] : MB[c, p])
          print K[c, p] "\t" S[c] "\t" p "\t" MB[c, p] "\t" o "\t" c "\t" PC[c] } } }' "$RT/v.log" "$RT/v.dt" > "$RT/v.tab" ||
    internal_error "reading the merges' records failed"
  LC_ALL=C grep -q '^rec' "$RT/v.tab" || return 0
  LC_ALL=C awk -v BINMODE=3 -F '\t' '{ print $4; n = split($5, b, " "); for (i = 1; i <= n; i++) print b[i] }' "$RT/v.tab" |
    LC_ALL=C awk -v BINMODE=3 '$0 !~ /^0+$/ && !s[$0]++' > "$RT/v.blobs"
  wiki_git cat-file --batch < "$RT/v.blobs" | LC_ALL=C tr '\000' '\001' > "$RT/v.raw"
  [ "${PIPESTATUS[*]}" = "0 0" ] || internal_error "git cat-file failed (the merges' records)"
  WTM_RAW="$RT/v.raw" WTM_TAB="$RT/v.tab" WTM_RAW2="" \
    LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WT_AWK_ENT$_WTM_AWK_LIB$_WTM_AWK_SCAN" < /dev/null > "$RT/v.items" || return $?
  # the second read [N5, F2], only when a row needs it: the archives no diff-tree line named and
  # the merge base of a home in question (one git merge-base per such merge, one cat-file in all)
  if LC_ALL=C grep -q '^need' "$RT/v.items"; then
    : > "$RT/v.q2"; : > "$RT/v.map2"
    LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 == "need"' "$RT/v.items" | LC_ALL=C sort > "$RT/v.need"
    WTM_MAP2="$RT/v.map2" LC_ALL=C awk -v BINMODE=3 -F '\t' -v ad="$adir" '$2 == "arch" { print $5 ":" ad $6; print "arch\t" $3 "\t" $4 "\t" $6 > ENVIRON["WTM_MAP2"] }' "$RT/v.need" > "$RT/v.q2" ||
      internal_error "reading what the second read needs failed"
    while IFS="$WIKI_TAB" read -r k kind mc path pcs; do
      [ "$kind" = base ] || continue
      set -- $pcs
      [ $# -eq 2 ] || continue
      k="$(wiki_git merge-base "$1" "$2" 2>/dev/null)" || continue
      [ -n "$k" ] || continue
      printf '%s:%s\n' "$k" "$path" >> "$RT/v.q2"; printf 'base\t%s\t%s\n' "$mc" "$path" >> "$RT/v.map2"
    done < "$RT/v.need"
    if [ -s "$RT/v.q2" ]; then
      wiki_git cat-file --batch < "$RT/v.q2" | LC_ALL=C tr '\000' '\001' > "$RT/v.raw2"
      [ "${PIPESTATUS[*]}" = "0 0" ] || internal_error "git cat-file failed (the archives and merge bases a row needs)"
      WTM_RAW="$RT/v.raw" WTM_TAB="$RT/v.tab" WTM_RAW2="$RT/v.raw2" WTM_MAP2="$RT/v.map2" \
        LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WT_AWK_ENT$_WTM_AWK_LIB$_WTM_AWK_SCAN" < /dev/null > "$RT/v.items" || return $?
    else
      LC_ALL=C grep -v '^need' "$RT/v.items" > "$RT/v.items2"; mv -f -- "$RT/v.items2" "$RT/v.items"
    fi
  fi
  _wtm_judge "$RT/v.items" "$RT/v.find"
}

# _wtm_judge <findings> <out>: the findings ("item ..." rows) with the last field, repaired 1|0, that
# this checkout's copies give them now: each key's record and archives, as they are here. No git
# (R1-21's digest judges the losses it remembers with it)
_wtm_judge() {
  local k
  : > "$RT/v.cur"
  LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 == "item" && !s[$3]++ { print $3 }' "$1" > "$RT/v.keys"
  while IFS= read -r k; do
    [ -n "$k" ] || continue
    printf '\001K %s\n' "$k" >> "$RT/v.cur"
    _wtm_archives_of "$k" "$RT/v.ka"
    cat "$RT/v.ka" >> "$RT/v.cur"
    printf '\001R\n' >> "$RT/v.cur"
    if wiki_regular_file "$WIKI_DIR/_tasks/$k.md"; then strip_cr "$WIKI_DIR/_tasks/$k.md" >> "$RT/v.cur"; fi
  done < "$RT/v.keys"
  WTM_CUR="$RT/v.cur" LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WT_AWK_ENT$_WTM_AWK_LIB$_WTM_AWK_REPAIRED" < "$1" > "$2" ||
    internal_error "comparing the findings with this checkout's records failed"
}

# _wtm_scan_run <mode> <rev>...: _wtm_scan, its awk's exit read (a blob this clone cannot read: 1)
_wtm_scan_run() {
  local rc
  _wtm_scan "$@"; rc=$?
  [ "$rc" -eq 0 ] || internal_error "reading the merges' records failed (a blob missing from this clone?)"
}

# _wtm_findings <find file> <all|unrepaired>: the lines verify-merge prints (header), one per
# merge, record, kind and repaired state, in the order found
_wtm_findings() {
  LC_ALL=C awk -v BINMODE=3 -F '\t' -v only="$2" '
    $1 != "item" { next }
    only == "unrepaired" && $9 == 1 { next }
    { g = $2 SUBSEP $3 SUBSEP $4 SUBSEP $9; if (!(g in ids)) { ord[++n] = g; G2[g] = $2; G3[g] = $3; G4[g] = $4; G9[g] = $9 }
      v = $6; if ($4 == "twice") { gsub(/ /, " and ", v) } else v = $6
      ids[g] = ids[g] (ids[g] == "" ? "" : ", ") v }
    END { for (i = 1; i <= n; i++) { g = ord[i]; k = G4[g]; r = (G9[g] == 1) ? " (repaired)" : ""
        if (k == "lost") t = "lost " ids[g] " in " G2[g]
        else if (k == "strike") t = "lost the strike of " ids[g] " in " G2[g]
        else if (k == "by") t = "lost the confirmation of " ids[g] " in " G2[g]
        else if (k == "home") t = "lost the home of " ids[g] " in " G2[g]
        else if (k == "dup") t = "holds " ids[g] " more than once after " G2[g]
        else t = "holds one entry as " ids[g] " after " G2[g]
        print "record " G3[g] " " t r } }' "$1"
}

_wtm_cmd_verify() {
  local mode=nowalk a n m r only=all
  if [ "${1:-}" = --unrepaired ]; then only=unrepaired; shift; fi
  if [ $# -eq 0 ] && [ "$only" = unrepaired ]; then set -- HEAD; mode=range; fi
  [ $# -gt 0 ] || usage_error "task verify-merge: usage: task verify-merge [--unrepaired] <rev-range> | <rev>... (ORIG_HEAD..HEAD after a merge, HEAD after a merge commit); --unrepaired alone: every merge in HEAD's history"
  for a in "$@"; do
    case "$a" in -*|'') usage_error "task verify-merge: takes revisions only (a range such as ORIG_HEAD..HEAD, or commits), after --unrepaired" ;; *..*) mode=range ;; esac
    case "$a" in *[[:cntrl:]]*) usage_error "task verify-merge: a revision holds a control character" ;; esac
  done
  _wt_need_git
  [ -n "$WIKI_TOP_REL" ] || { echo "task verify-merge: the wiki is not inside this work tree; git holds no record to check" >&2; return 0; }
  wiki_rt
  _wtm_scan_run "$mode" "$@"
  _wtm_findings "$RT/v.find" "$only" > "$RT/v.out"
  cat "$RT/v.out"
  n="$(_wtm_findings "$RT/v.find" all | LC_ALL=C awk -v BINMODE=3 'END { print NR }')"
  r="$(_wtm_findings "$RT/v.find" all | LC_ALL=C awk -v BINMODE=3 '/ \(repaired\)$/ { n++ } END { print n + 0 }')"
  m="$(LC_ALL=C awk -v BINMODE=3 'END { print NR }' "$RT/v.log" 2>/dev/null)"
  if [ "$n" -gt "$r" ]; then
    wiki_err "task verify-merge: ${m:-0} merge(s) touching task records checked; $((n - r)) finding(s) this checkout has not repaired$( [ "$r" -gt 0 ] && printf ' (and %s repaired)' "$r"). Repair: task merge --repair <key> (it joins back what the merges lost and dedupes an ID held twice), then commit the record."
  elif [ "$n" -gt 0 ]; then
    wiki_err "task verify-merge: ${m:-0} merge(s) touching task records checked; $n finding(s), every one repaired in this checkout's copy already"
  else
    wiki_err "task verify-merge: ${m:-0} merge(s) touching task records checked; nothing lost"
  fi
  return 0
}

# --- merge --repair ------------------------------------------------------------------------------

# _wtm_self_dups <file>: the IDs the record holds twice, and the entries in force under two IDs
_wtm_self_dups() {
  LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WT_AWK_ENT"'BEGIN { entinit() }
    { s = $0; sub(/\r$/, "", s) } s ~ /^## / { lt = letter(s); next }
    isentry(s, lt) { parse(s, lt); if (c[lt P_ID]++ == 1) o = o (o == "" ? "" : ", ") P_ID
      if (!P_STUB && !P_ST) { k = lt SUBSEP P_IDENT; if (k in live) o = o (o == "" ? "" : ", ") live[k] " and " P_ID; else live[k] = P_ID } }
    END { print o }' < "$1"
}

_wtm_cmd_repair() {
  local key="$1" rel merges m row pbl pcl mbl b pc i acc n dups skipped="" did="" cr WTM_HOMEFIX=""
  _wt_need_git
  WT_KEY="$key"
  _wt_here_file WT_FILE "$key"
  [ -n "$WT_FILE" ] || refuse "task merge --repair: this checkout has no copy of $key to repair (task attach --task $key brings one). Nothing was written."
  rel="$(_wt_rel "$key")"
  wiki_budgets_load; wiki_rt; _wt_clock
  : > "$RT/v.find"
  if [ -n "$WIKI_TOP_REL" ] && wiki_git rev-parse -q --verify HEAD^{commit} > /dev/null; then
    _wtm_scan_run range HEAD
  fi
  _wt_lock "$key"
  _wt_begin_write
  # every merge with a loss this copy still lacks, newest first [D5]
  merges="$(LC_ALL=C awk -v BINMODE=3 -F '\t' -v k="$key" '$1 == "item" && $3 == k && $9 == 0 && ($4 == "lost" || $4 == "strike" || $4 == "by" || $4 == "home") && !s[$2]++ { print $2 }' "$RT/v.find")"
  dups="$(_wtm_self_dups "$RT/w.0")"
  # the homes the reported losses name, restored as such (any other home stays as this copy has it) [M2]
  WTM_HOMEFIX="$(LC_ALL=C awk -v BINMODE=3 -F '\t' -v k="$key" '$1 == "item" && $3 == k && $9 == 0 && $4 == "home" { split($8, h, ":"); print $6 "=" h[2] }' "$RT/v.find")"
  if [ -z "$merges" ] && [ -z "$dups" ]; then
    echo "task merge --repair: no merge in this branch's history lost an entry of $key that $rel lacks, and it holds no ID twice; nothing to repair"
    return 0
  fi
  _wt_write_scope "$key" "$RT/w.0"
  cr="$(_wt_fm_get "$RT/w.0" created)"
  acc="$RT/w.0"; i=0
  for m in $merges; do
    row="$(LC_ALL=C awk -v BINMODE=3 -F '\t' -v m="$m" -v k="$key" '$1 == "par" && $2 == m && $3 == k { print; exit }' "$RT/v.find")"
    pbl="$(printf '%s' "$row" | cut -f5)"; pcl="$(printf '%s' "$row" | cut -f7)"; mbl="$(printf '%s' "$row" | cut -f8)"
    # the lossy merge's own copy is the base: what this checkout changed since then stands [N4, F2]
    : > "$RT/p.base.$m"
    case "$mbl" in *[!0]*)
      _wiki_frame_blobs "b$WIKI_TAB$mbl" > "$RT/p.framed" || internal_error "cannot read the copy of $key in $m"
      LC_ALL=C awk -v BINMODE=3 -v f="$RT/p.base.$m" '/^@\t/ { printf "" > f; next } /^\|/ { print substr($0, 2) > f }' < "$RT/p.framed" || internal_error "reading the copy of $key in $m failed" ;;
    esac
    n=0
    set -- $pcl
    for b in $pbl; do
      n=$((n + 1)); pc="${1:-}"; [ $# -gt 0 ] && shift
      case "$b" in *[!0]*) ;; *) continue ;; esac
      i=$((i + 1))
      _wiki_frame_blobs "p$WIKI_TAB$b" > "$RT/p.framed" || internal_error "cannot read parent $n's copy of $key in $m"
      LC_ALL=C awk -v BINMODE=3 -v f="$RT/p.$i" '/^@\t/ { printf "" > f; next } /^\|/ { print substr($0, 2) > f }' < "$RT/p.framed" || internal_error "reading parent $n's copy failed"
      if [ "$(_wt_fm_get "$RT/p.$i" created)" != "$cr" ]; then
        skipped="$skipped${skipped:+, }parent $n of $m (another task under this key)"; continue
      fi
      _wtm_text_ok "merge --repair" "parent $n's copy in $m" "$RT/p.$i" "$RT/w.0"
      if _wtm_has_stub "$acc" "$RT/p.$i"; then _wtm_archives_of "$key" "$RT/p.arch.$i" ${pc:+"$pc"}; else _wtm_archives_of "$key" "$RT/p.arch.$i"; fi
      _wtm_maxids "$RT/s.framed" "$acc" "$RT/p.$i" "$RT/p.arch.$i"
      WTM_REPAIR=1 WTM_NAME_A="this checkout's copy" WTM_NAME_B="parent $n's copy in $m" _wtm_merge "$acc" "$RT/p.$i" "$RT/p.out.$i" "$RT/p.arch.$i" "$( [ -s "$RT/p.base.$m" ] && printf '%s' "$RT/p.base.$m")"
      acc="$RT/p.out.$i"; cat "$RT/p.arch.$i" >> "$RT/p.archall"
      LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 == "ren" || $1 == "also" || $1 == "keptfull" || $1 == "fold"' "$WTM_REPORT_F" >> "$RT/p.ren"
    done
    did="$did${did:+, }$m"
  done
  # the result against this checkout's copy as it was (one line per identity): what the output names
  : >> "$RT/p.archall"; : >> "$RT/p.ren"
  if [ "$acc" = "$RT/w.0" ]; then
    _wtm_archives_of "$key" "$RT/p.archall"
    _wtm_maxids "$RT/s.framed" "$RT/w.0" "$RT/p.archall"
    WTM_REPAIR=1 WTM_NAME_A="this checkout's copy" _wtm_merge "$RT/w.0" "" "$RT/m.out" "$RT/p.archall"
  else
    _wtm_archives_of "$key" "$RT/p.archl"; cat "$RT/p.archl" >> "$RT/p.archall"
    _wtm_maxids "$RT/s.framed" "$RT/w.0" "$acc" "$RT/p.archall"
    WTM_REPAIR=1 WTM_NAME_A="this checkout's copy" WTM_NAME_B="the parents' copies joined" _wtm_merge "$RT/w.0" "$acc" "$RT/m.out" "$RT/p.archall"
  fi
  if _wtm_same "$RT/m.out" "$RT/w.0"; then
    echo "task merge --repair: joining the parents' copies again changed nothing in $rel${skipped:+ (skipped: $skipped)}; nothing to repair"
    return 0
  fi
  _wtm_put_record "$RT/m.out"
  cat "$RT/p.ren" >> "$WTM_REPORT_F"
  if [ -n "$did" ]; then
    echo "task merge --repair: joined the parents' copies of $did (newest first: the merges that lost what $rel lacked) into $rel${skipped:+ (skipped: $skipped)}:"
  else
    echo "task merge --repair: $dups appeared more than once in $rel; now one line each (one entry: struck when any line was, the user's when any was, the most promoted home; different entries under one ID renumbered):"
  fi
  _wtm_report "$WTM_REPORT_F" "$WTM_LOCAL_SIDE"
  echo "memory commit:"
  _wtm_commit_line "docs(memory): repair $key" "$rel"
  _wt_budget_report "$WT_FILE"
  return 0
}

# --- compact -------------------------------------------------------------------------------------

# _wtm_reuse <key> <moved lines>: the archive name another copy already stubbed for the moved
# entries, each holding the same archived entry ("" when none, or when they disagree) [D2]
_wtm_reuse() {
  local key="$1" a args=() kind where
  _wtm_has_stub "$RT/s.framed" || return 0
  while IFS="$WIKI_TAB" read -r a kind where; do
    [ -n "$where" ] || continue
    case "$kind" in
      worktree) args[${#args[@]}]="dir:${where%/_tasks/"$key".md}/archive/tasks" ;;
      *) args[${#args[@]}]="$where" ;;
    esac
  done <<EOF
$(LC_ALL=C grep "^@$WIKI_TAB" "$RT/s.framed")
EOF
  _wtm_archives_of "$key" "$RT/c.oarch" ${args[@]+"${args[@]}"}
  WTM_X="$RT/c.oarch" WTM_FR="$RT/s.framed" LC_ALL=C awk -v BINMODE=3 -F '\t' "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WT_AWK_ENT$_WTM_AWK_LIB"'
    BEGIN { entinit(); load("X", ENVIRON["WTM_X"]); archives("X")
      f = ENVIRON["WTM_FR"]
      while (more_(getline s < f)) { if (s ~ /^@\t/) { lt = ""; continue }; s = substr(s, 2)
        if (s ~ /^## /) { lt = letter(s); continue }
        if (isentry(s, lt) && isstub(s)) { id = idof(s); OS[lt, id] = OS[lt, id] " " stubfile(s) } }
      close(f) }
    $1 != "S" { s = substr($0, length($1) + 2); L = $1; parse(s, L); id = P_ID
      if (!((L, id) in OS)) next
      n = split(OS[L, id], a, " "); hit = ""
      for (i = 1; i <= n; i++) if (((a[i], L, id) in ARCH) && !((a[i], L, id) in ARAMB) && ARCH[a[i], L, id] == P_IDENT) hit = a[i]
      if (hit == "") bad = 1; else if (want == "") want = hit; else if (want != hit) bad = 1 }
    END { if (!bad && want != "") print want }' < "$2"
}

_wtm_cmd_compact() {
  local key="$1" rel n afile arel afull moved cut size0 size1 dups f c l reuse
  _wt_need_git
  WT_KEY="$key"
  _wt_here_file WT_FILE "$key"
  [ -n "$WT_FILE" ] || refuse "task compact: this checkout has no copy of $key (task attach --task $key brings one). Nothing was written."
  rel="$(_wt_rel "$key")"
  wiki_budgets_load; wiki_rt; _wt_clock
  cut="$(_wt_days_ago 7)"
  _wt_lock "$key"
  _wt_begin_write
  dups="$(LC_ALL=C awk -v BINMODE=3 '/^## / { s = $0; next } match($0, /^- (~~)?[RDQN][0-9]+([ ~]|$)/) { t = substr($0, RSTART, RLENGTH); sub(/^- (~~)?/, "", t); sub(/[ ~]$/, "", t)
      l = substr(t, 1, 1); if ((l == "R" && s == "## Task Ground Rules") || (l == "D" && s == "## Task Decisions") || (l == "Q" && s == "## Open Questions") || (l == "N" && s == "## Agent Notes")) if (c[t]++ == 1) o = o (o == "" ? "" : ", ") t }
      END { print o }' "$RT/w.0")"
  [ -z "$dups" ] || refuse "task compact: $dups appear more than once in $rel; run task merge --repair $key first. Nothing was written."
  _wt_write_scope "$key" "$RT/w.0"
  # what moves (header), and the record with its stubs (the archive's name is set below)
  : > "$RT/c.rec"; : > "$RT/c.mov"
  WTM_CUT="$cut" WTM_STUB=" $_WT_ARROW archive/tasks/@ARCHIVE@" WTM_REC="$RT/c.rec" WTM_MOV="$RT/c.mov" \
    LC_ALL=C awk -v BINMODE=3 "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WT_AWK_ENT"'
    function sdate(s,   v) {
      if (match(s, /~~ \342\200\224 (lifted|resolved|pruned) [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/)) return substr(s, RSTART + RLENGTH - 10, 10)
      if (match(s, /~~ \342\200\224 superseded by D[0-9]+ \([0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]\)/)) return substr(s, RSTART + RLENGTH - 11, 10)
      if (match(s, /~~ \342\200\224 [a-z ]+ [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/)) return substr(s, RSTART + RLENGTH - 10, 10)
      return "" }
    BEGIN { entinit(); cut = ENVIRON["WTM_CUT"]; stub = ENVIRON["WTM_STUB"] }
    { L[++n] = $0 }
    END {
      sec = ""; lt = ""; ns = 0
      for (i = 1; i <= n; i++) { s = L[i]
        if (s ~ /^## /) { sec = s; lt = letter(s); continue }
        if (sec == "## Sessions" && s ~ /^- [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] /) { SI[++ns] = i; SD[ns] = substr(s, 3, 10) } }
      # the newest 10 Sessions lines by date (a tie: the later line) stay
      for (a = 1; a <= ns; a++) { r = 0; for (b = 1; b <= ns; b++) if (b != a && ((SD[b] "") > (SD[a] "") || (SD[b] == SD[a] && b > a))) r++; if (r >= 10) MOVE[SI[a]] = "S" }
      sec = ""; lt = ""
      for (i = 1; i <= n; i++) { s = L[i]
        if (s ~ /^## /) { sec = s; lt = letter(s); continue }
        if (isentry(s, lt) && s ~ /^- ~~/ && s !~ /^- ~~[RDQN][0-9]+~~/) { d = sdate(s); if (d == "" || (d "") < (cut "")) MOVE[i] = lt } }
      for (i = 1; i <= n; i++) { s = L[i]
        if (!(i in MOVE)) { print s > ENVIRON["WTM_REC"]; continue }
        print MOVE[i] "\t" s > ENVIRON["WTM_MOV"]
        if (MOVE[i] != "S") print "- ~~" idof(s) "~~" stub > ENVIRON["WTM_REC"] }
    }' < "$RT/w.0" || internal_error "choosing what to move failed"
  moved="$(LC_ALL=C awk -v BINMODE=3 'END { print NR }' "$RT/c.mov")"
  if [ "$moved" -eq 0 ]; then
    echo "task compact: nothing to move in $rel (no entry struck before $cut, at most 10 Sessions lines)"
    return 0
  fi
  # the archive's number: the one another copy already stubbed these entries into, when this
  # checkout has no file of that name [D2]; else one more than any archive of this key here or
  # named by a stub in any copy
  reuse="$(_wtm_reuse "$key" "$RT/c.mov")" || internal_error "reading the other copies' archives failed"
  if [ -n "$reuse" ] && _wtm_arch_name_ok "$key" "$reuse" && [ ! -e "$(_wtm_arch_dir)/$reuse" ] && [ ! -L "$(_wtm_arch_dir)/$reuse" ]; then
    n="${reuse#"$key"-}"; n="${n%.md}"
  else
    n="$( { for f in "$(_wtm_arch_dir)/$key"-*.md; do [ -e "$f" ] && printf '%s\n' "${f##*/}"; done
            LC_ALL=C awk -v BINMODE=3 '{ s = $0; sub(/^\|/, "", s) } s ~ /^- ~~[RDQN][0-9]+~~ / { sub(/^.* archive\/tasks\//, "", s); print s }' "$RT/s.framed" "$RT/w.0"; } |
          LC_ALL=C awk -v BINMODE=3 -v k="$key" 'substr($0, 1, length(k) + 1) == k "-" { t = substr($0, length(k) + 2); if (t ~ /^[0-9]+\.md$/) { t += 0; if (t > m) m = t } } END { print m + 1 }')"
  fi
  afile="$key-$n.md"; arel="$(_wtm_arch_rel "$afile")"
  WTM_AF="$afile" LC_ALL=C awk -v BINMODE=3 '{ s = $0; i = index(s, "@ARCHIVE@"); if (i && s ~ /^- ~~[RDQN][0-9]+~~ /) s = substr(s, 1, i - 1) ENVIRON["WTM_AF"] substr(s, i + 9); print s }' "$RT/c.rec" > "$RT/c.rec1" &&
    mv -f -- "$RT/c.rec1" "$RT/c.rec" || internal_error "naming the archive in the stubs failed"
  # the archive: a new file, its sections in the record's order, each moved line verbatim
  WTM_KEY="$key" WTM_N="$n" WTM_NOW="$WT_NOW" WTM_RELP="$rel" WTM_AF="archive/tasks/$afile" LC_ALL=C awk -v BINMODE=3 -F '\t' '
    { c = $1; s = substr($0, length(c) + 2); L[c, ++n_[c]] = s }
    END { print "---"; print "type: task-archive"; print "task: " ENVIRON["WTM_KEY"]; print "archive: " ENVIRON["WTM_N"]
      print "archived: " ENVIRON["WTM_NOW"]; print "record: " ENVIRON["WTM_RELP"]; print "---"; print ""
      print "# Task archive \342\200\224 " ENVIRON["WTM_KEY"] " (" ENVIRON["WTM_N"] ")"; print ""
      print "Moved out of " ENVIRON["WTM_RELP"] " by task compact, verbatim. Each entry left a stub there, in its place: - ~~<ID>~~ \342\206\222 " ENVIRON["WTM_AF"]
      split("R D Q N S", o, " "); h["R"] = "## Task Ground Rules"; h["D"] = "## Task Decisions"; h["Q"] = "## Open Questions"; h["N"] = "## Agent Notes"; h["S"] = "## Sessions"
      for (k = 1; k <= 5; k++) { c = o[k]; if (!(n_[c] + 0)) continue; print ""; print h[c]; print ""; for (i = 1; i <= n_[c]; i++) print L[c, i] } }' < "$RT/c.mov" > "$RT/c.arc" ||
    internal_error "building the archive failed"
  _wtm_text_ok compact "this checkout's copy" "$RT/c.arc" "$RT/w.0"
  # every moved line is in the archive, and every moved entry has its stub in the record
  LC_ALL=C awk -v BINMODE=3 -F '\t' 'FILENAME == ARGV[1] { a[$0] = 1; next } FILENAME == ARGV[2] { r[$0] = 1; next }
    { s = substr($0, length($1) + 2); if (!(s in a)) { print "not archived: " s; bad = 1 }
      if ($1 != "S") { id = s; sub(/^- ~~/, "", id); sub(/[ ~].*$/, "", id); found = 0; for (x in r) if (index(x, "- ~~" id "~~ ") == 1) found = 1; if (!found) { print "no stub: " id; bad = 1 } } }
    END { exit bad }' "$(_wtm_abs "$RT/c.arc")" "$(_wtm_abs "$RT/c.rec")" "$(_wtm_abs "$RT/c.mov")" > "$RT/c.chk" ||
    internal_error "task compact would lose lines ($(head -3 "$RT/c.chk" | tr '\n' ' ')); nothing was written"
  # the archive first (never over an existing file), read back; the record next, R1-19's write
  afull="$(_wtm_arch_dir)/$afile"
  if _wiki_abs "$WIKI_REL"; then _wt_no_links "$WIKI_DIR" "archive/tasks/$afile"; else _wt_no_links "$WIKI_ROOT" "$WIKI_REL/archive/tasks/$afile"; fi
  [ ! -e "$afull" ] && [ ! -L "$afull" ] || refuse "task compact: $(wiki_safe "$arel") exists already; nothing was written"
  mkdir -p -- "$(_wtm_arch_dir)" || internal_error "cannot create $(wiki_safe "$(_wtm_arch_dir)")"
  WTM_ARCH_NEW=""
  trap '_wtm_arch_exit' EXIT
  _wiki_write_tmp "$afull" < "$RT/c.arc" || internal_error "writing $(wiki_safe "$arel") failed"
  [ ! -e "$afull" ] || { _wt_tmp_drop; refuse "task compact: $(wiki_safe "$arel") appeared meanwhile; nothing was written"; }
  WTM_ARCH_NEW="$afull$WIKI_NL"
  _wiki_rename_tmp "$afull" || internal_error "writing $(wiki_safe "$arel") failed"
  set --
  while IFS= read -r l; do [ -n "$l" ] && set -- "$@" "$l"; done < "$RT/c.arc"
  wiki_reread_check "$afull" "$@" || internal_error "$(wiki_safe "$arel") was written, but reading it back misses a line (above)"
  size0="$(wc -c < "$RT/w.0" | tr -d ' ')"
  _wt_step _wtm_x_put "$RT/c.rec"
  while IFS="$WIKI_TAB" read -r c l; do _wt_allow "$l"; done < "$RT/c.mov"
  LC_ALL=C grep '^- ~~[RDQN][0-9]*~~ ' "$RT/c.rec" > "$RT/c.stubs"
  while IFS= read -r l; do _wt_check "$l"; done < "$RT/c.stubs"
  _wt_finish
  WTM_ARCH_NEW=""
  trap '_wt_on_exit' EXIT
  size1="$(strip_cr "$WT_FILE" | wc -c | tr -d ' ')"
  echo "task compact: moved $(LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 != "S" { n++ } END { print n + 0 }' "$RT/c.mov") struck entries ($(LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 != "S" { s = substr($0, 3); sub(/^- ~~/, "", s); sub(/[ ~].*$/, "", s); o = o (o == "" ? "" : ", ") s } END { print (o == "" ? "none" : o) }' "$RT/c.mov")) and $(LC_ALL=C awk -v BINMODE=3 -F '\t' '$1 == "S" { n++ } END { print n + 0 }' "$RT/c.mov") Sessions lines from $rel to $arel, verbatim; each entry left a stub ($size0 B -> $size1 B)"
  [ -z "$reuse" ] || [ "$afile" != "$reuse" ] || echo "  $afile is the archive another copy already stubbed these entries into: a merge joins the two files"
  echo "memory commit:"
  _wtm_commit_line "docs(memory): compact $key" "$rel" "$arel"
  _wt_budget_report "$WT_FILE"
  return 0
}

# --- Entry point ---------------------------------------------------------------------------------

wiki_task_merge_main() {
  local cmd="$1" a key="" from="" resolve=false repair="" end=false pos=() unrep=false
  shift
  while [ $# -gt 0 ]; do
    a="$1"; shift
    if [ "$end" = true ]; then pos[${#pos[@]}]="$a"; continue; fi
    case "$a" in
      --) end=true ;;
      -C) usage_error "task: -C goes before task: sumela-wiki -C <dir> task $cmd ..." ;;
      --task) [ $# -ge 1 ] && [ -n "$1" ] || usage_error "task $cmd: --task needs a key"
              [ -z "$key" ] || usage_error "task $cmd: --task is given twice"
              _wt_key_ok "$1" || usage_error "task $cmd: --task takes a task key (<YYYY-MM-DD>-<slug>)"
              key="$1"; shift ;;
      --from) [ "$cmd" = merge ] || usage_error "task $cmd: --from is task merge's"
              [ $# -ge 1 ] && [ -n "$1" ] || usage_error "task merge: --from needs a where (task show --task <key> --copies names them)"
              [ -z "$from" ] || usage_error "task merge: --from is given twice"
              from="$1"; shift ;;
      --resolve) [ "$cmd" = merge ] || usage_error "task $cmd: --resolve is task merge's"; resolve=true ;;
      --repair) [ "$cmd" = merge ] || usage_error "task $cmd: --repair is task merge's"
                [ $# -ge 1 ] && [ -n "$1" ] && case "$1" in -*) false ;; esac || { repair=-; continue; }
                _wt_key_ok "$1" || usage_error "task merge: --repair takes a task key"
                repair="$1"; shift ;;
      --unrepaired) [ "$cmd" = verify-merge ] || usage_error "task $cmd: --unrepaired is task verify-merge's"; unrep=true ;;
      -*) if [ "$cmd" = verify-merge ]; then usage_error "task verify-merge: takes revisions only (a range such as ORIG_HEAD..HEAD, or commits), after --unrepaired"; fi
          usage_error "task $cmd: an unknown option" ;;
      *) pos[${#pos[@]}]="$a" ;;
    esac
  done
  case "$cmd" in
    verify-merge)
      [ -z "$key" ] || usage_error "task verify-merge: --task does not apply (it checks every record a merge touched)"
      if [ "$unrep" = true ]; then _wtm_cmd_verify --unrepaired ${pos[@]+"${pos[@]}"}; else _wtm_cmd_verify ${pos[@]+"${pos[@]}"}; fi
      return $? ;;
    compact)
      [ ${#pos[@]} -le 1 ] || usage_error "task compact: one key only"
      if [ ${#pos[@]} -eq 1 ]; then
        _wt_key_ok "${pos[0]}" || usage_error "task compact: that is not a task key"
        [ -z "$key" ] || [ "$key" = "${pos[0]}" ] || usage_error "task compact: the key and --task differ"
        key="${pos[0]}"
      fi
      [ -n "$key" ] || usage_error "task: usage: task compact <key> (or --task <key>; the key is never guessed)"
      _wtm_cmd_compact "$key"; return $? ;;
  esac
  [ ${#pos[@]} -eq 0 ] || usage_error "task merge: an unknown argument; usage: task merge --task <key> --from <where> | --resolve [--task <key>] | --repair <key>"
  if [ -n "$repair" ]; then
    [ "$resolve" = false ] && [ -z "$from" ] || usage_error "task merge: one of --from, --resolve, --repair"
    [ "$repair" != - ] || repair="$key"
    [ -n "$repair" ] || usage_error "task merge: --repair needs the key: task merge --repair <key>"
    [ -z "$key" ] || [ "$key" = "$repair" ] || usage_error "task merge: the key and --task differ"
    _wtm_cmd_repair "$repair"; return $?
  fi
  if [ "$resolve" = true ]; then
    [ -z "$from" ] || usage_error "task merge: one of --from, --resolve, --repair"
    _wtm_cmd_resolve "$key"; return $?
  fi
  if [ -n "$from" ]; then
    [ -n "$key" ] || usage_error "task merge: --from needs --task <key>: task merge --task <key> --from <where>"
    _wtm_cmd_from "$key" "$from"; return $?
  fi
  usage_error "task merge: usage: task merge --task <key> --from <where> | --resolve [--task <key>] | --repair <key>"
}
