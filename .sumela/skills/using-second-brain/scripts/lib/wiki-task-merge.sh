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
#   text (the higher first), so merge(a, b) == merge(b, a). The first is "newer", the other "older".
#     Frontmatter    the newer copy's, but created: (the earlier of the two). A key whose value
#                    differs: with a common base (--resolve's stage :1:), the side that changed it
#                    wins (a handover, set --spec or --plan made on the copy ranked older is kept);
#                    both changed, or no base: the newer copy's value stays and the output names
#                    the other value (task set changes it), as it names a key only the older copy
#                    has.
#     Entries        (## Task Ground Rules R, ## Task Decisions D, ## Open Questions Q, ## Agent
#                    Notes N): each entry line is read as R1-19's parse() reads it. Its identity
#                    is its date and its text: the ID, a strike and its suffix, <by> (the third
#                    field), a decision's trailing " → <home>" and a " (renumbered from <ID> on
#                    <date>)" suffix aside. Lines of one ID and one identity, on either side and
#                    in either copy, are ONE entry, written as R1-19's per-field representative:
#                    struck when any line is struck (a strike only ever adds; the first struck
#                    line in the newer-then-older walk gives the strike text), the user's when any
#                    line is the user's, the most promoted home (AD-<n> > AD declined > AD
#                    candidate > wiki candidate > IMP > session > task). A line that carries
#                    " (renumbered from X on <date>)" is the same entry as X's line of the same
#                    identity (a merge renumbered it before), so a later merge never renumbers it
#                    twice. Different identities under one ID are different entries: the first
#                    in the walk keeps the ID, every other one is renumbered to the next free ID
#                    of its letter (above the highest ID in every copy of the task: R1-19's R-6
#                    scope, stubs and the archive included) with " (renumbered from <ID> on
#                    <date>)" at the end of its text (inside the strike), and one Close-out line
#                    "- <UTC> · renumbered · <ID>→<new>" per renumbering, which the digest shows
#                    as a notice (R1-21). Which ID an entry keeps: a compacted stub's (never
#                    renumbered: its archive names it), else the highest ID a renumbering gave it,
#                    else its own; when two entries want one ID, stubs first, then renumbered
#                    ones, then the newer-then-older walk. A strike text that names a renumbered ID ("superseded by D2") is not
#                    rewritten; the Close-out line names the move (a documented limit).
#                    Order: the newer copy's entries in its order (each one line), then the older
#                    copy's entries the newer lacks, in its order, then the renumbered ones.
#     Stubs          "- ~~R7~~ → archive/tasks/<key>-<n>.md" (task compact): struck, its ID
#                    reserved. Its identity is the archived line's (archive/tasks/<key>-*.md of
#                    either side). A full line of that identity on the other side (struck or not)
#                    joins the stub: the stub is written, never the full line again (no
#                    resurrection, no duplicate). When the archive cannot be read and the other
#                    side holds that ID as a full line, the merge refuses (exit 3, nothing
#                    written): whether it is the same entry cannot be told.
#     Continue Point one "### <branch>" block per branch of either copy, sorted by branch, each
#                    with the line of the newest stamp (a tie: the newer copy's).
#     Every other line (Sessions, Close-out, the title, prose, comments): the newer copy's lines,
#                    then the older copy's lines the newer copy's section lacks, exact text, in
#                    order. A section only the older copy has comes last.
#   merge_postcheck <a> <b> <merged> [<archive lines>] then checks, from the files alone, that
#   every entry of a and b is in the merged text (by identity, a stub through its archive line),
#   with its strike, its confirmation and its home rank kept (an entry a stub covers is archived and
#   struck: its <by> and home live in the archive), its ID kept or renumbered, and
#   every other non-blank line kept (a Continue Point per branch, its newest stamp; the
#   frontmatter by the rule above). A failure writes nothing and exits 1: "task merge would lose
#   lines:" and each line (san()). entry_core prints each entry's identity
#   ("<letter><TAB><date> · <text><TAB><ID>"; a stub: "<letter><TAB>~~<ID>~~<TAB><ID>").
#
# TEXT SAFETY. A line that enters this checkout's copy from another copy (a merge side, the
#   parents of a merge, a conflict stage) passes R1-19's checks (textbad: a control character,
#   bytes that are not UTF-8, an invisible character, a secret shape) before anything is
#   written: one that fails exits 3, naming the copy, its line number and the entry or section,
#   never the text. A merge never writes a line it was refused, and never drops one silently: it
#   refuses the whole merge instead. Lines this checkout's copy holds already are not checked
#   again (R1-19 prints them through san()).
#
# COMMANDS (the global -C goes before `task`; --task <key> names the record; "--" ends options):
#   merge --task <key> --from <where>
#       Merges the copy named <where> (exactly as `task show --task <key> --copies` prints it; a
#       name of an unmerged ref outside that listing is found too) into this checkout's copy,
#       under the key's lock (R1-19's _wt_lock, _wt_begin_write, _wt_finish). Prints what came in,
#       what was renumbered, and the memory commit; commits nothing. This checkout's copy itself
#       or a copy that adds nothing: "nothing to merge" (exit 0). No copy here: exit 3 (task
#       attach brings one). <where> holding another task (its created differs): that copy is
#       written beside this one as <key>-<owner_key>.md (else <key>-<n>.md, the first free), its
#       task: line set to that key: two tasks, both kept.
#   merge --resolve [--task <key>]
#       During a git merge (or rebase, cherry-pick) that left task records conflicted: for each
#       (or the one named), reads stages :2: and :3:, merges them as above, writes the result over
#       the conflicted file under the key's lock and stages it (git add). Refused (exit 3, nothing
#       written): a record deleted on one side; a conflicted file holding lines in neither stage
#       (edited by hand: finish by hand, or git checkout -m <path> and run again). Add/add of two
#       tasks (created differs): ours stays, theirs is written as <key>-<owner_key>.md (as above),
#       both staged. A conflicted archive file (archive/tasks/<key>-<n>.md, two compactions) is
#       resolved to the union of its two stages. Everything is computed and checked before the
#       first write. It commits nothing: git merge --continue (or git commit) is the user's.
#   merge --repair <key>
#       Finds the newest merge commit in HEAD's history that lost an entry of <key> or made an ID
#       appear twice (verify-merge's test), merges that merge's two parents' copies again, merges
#       the result with this checkout's copy (so nothing recorded since is lost) and writes it into
#       the working tree, for a docs(memory) commit (printed, never run). With no such merge, it
#       dedupes this checkout's copy in place: the merge above with one side (one line per entry;
#       different entries under one ID renumbered). Nothing to repair: exit 0.
#   verify-merge <rev-range> | <rev>...
#       A range (an argument holding "..") checks every merge commit in it; bare revisions check
#       those commits only (post-commit's HEAD). For each merge that touched a record under
#       _tasks/: an entry (R, D, Q or N) of a parent's copy whose ID the merge's copy lacks, and
#       whose identity it does not hold under a renumbered ID, is lost; a record the merge deleted
#       loses every entry; an add/add of two tasks is followed to the <key>-<...>.md the merge
#       added. Prints, on stdout, per merge and record:
#         record <key> lost <IDs> in <merge>
#         record <key> holds <IDs> more than once after <merge>     (an ID twice that no parent had twice)
#       <merge> is git's abbreviated hash. Exit 0 whenever it could read (it reports; lint and the
#       hooks decide how to show it), 1 when git fails. Cost: one git log, one git diff-tree
#       --stdin and one git cat-file --batch, however many merges.
#   compact [<key>] [--task <key>]
#       Moves, verbatim, every struck entry whose strike is older than 7 days (the rules lifted in
#       the last 7 days stay: show --rules and --handoff-block print them) and the Sessions lines
#       beyond the newest 10 (by date) to <wiki>/archive/tasks/<key>-<n>.md (n: one more than any
#       archive of <key> in this checkout or named by a stub in any copy), and leaves one stub per
#       moved entry, in its place: "- ~~R1~~ → archive/tasks/<key>-<n>.md". The ID stays reserved
#       (next ID, every reader of R1-19 reads a stub as a struck entry) and entry <record> R1 finds
#       the stub, which names the archive. <wiki> is the wiki R1-19's _tasks/ lives in (WIKI_PATH,
#       default docs/second-brain/wiki in a consumer install). The archive is written first (a new
#       file, read back), then the record (R1-19's write path); if the record's write fails, the
#       archive goes. A record with an ID twice is refused (task merge --repair first). Prints the
#       memory commit for both files. The archive's frontmatter says type: task-archive: catalog
#       and task list never read it as a record; search reads it with --deep (R1-18's archive/).
#
# Exit: 0 done (or nothing to do, said on stdout); 1 internal error, a merge that would lose a
# line, a write that did not land; 2 usage; 3 refused, nothing written.
# -----------------------------------------------------------------------------

# Shared helpers of the merge and its postcheck (they load U8, SAN, CUT and ENT before this).
_WTM_AWK_LIB='
function blank(s) { return s ~ /^[ \t]*$/ }
function idnum(id) { return substr(id, 2) + 0 }
function fmkey(s,   k) { k = s; sub(/:.*$/, "", k); return k }
function fmval(s,   v) { v = s; if (index(v, ":")) sub(/^[^:]*:[ \t]*/, "", v); else v = ""; sub(/[ \t]+$/, "", v); return v }
function cstamp(s) { return (s ~ /^- [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z/) ? substr(s, 3, 20) : "" }
function bodyof(s, st,   p) { if (!st) return substr(s, 3); p = lasttilde(s); return p ? substr(s, 5, p - 5) : substr(s, 5) }
function renof(s, st,   b, r) { b = bodyof(s, st)
  if (!match(b, / \(renumbered from [RDQN][0-9]+ on [0-9-]+\)$/)) return ""
  r = substr(b, RSTART + 18); sub(/ .*$/, "", r); return r }
function load(sd, f,   s, n) { n = 0; if (f != "") { while ((getline s < f) > 0) { sub(/\r$/, "", s); TX[sd, ++n] = s }; close(f) }; NTX[sd] = n }
function side(sd,   n, i, s, cur, k) {
  n = NTX[sd]; HASFM[sd] = 0; FMN[sd] = 0; i = 1
  if (n >= 1 && TX[sd, 1] == "---") {
    for (k = 2; k <= n; k++) if (TX[sd, k] == "---") break
    if (k <= n) { HASFM[sd] = 1; for (i = 2; i < k; i++) FML[sd, ++FMN[sd]] = TX[sd, i]; i = k + 1 } }
  NSEC[sd] = 0; SECN[sd, 0] = 0; SECH[sd, 0] = ""; cur = 0
  for (; i <= n; i++) { s = TX[sd, i]
    if (s ~ /^## /) { if ((sd, s) in SIDX) cur = SIDX[sd, s]; else { cur = ++NSEC[sd]; SIDX[sd, s] = cur; SECH[sd, cur] = s; SECN[sd, cur] = 0 }; continue }
    SECL[sd, cur, ++SECN[sd, cur]] = s } }
function fmget(sd, key,   i) { for (i = 1; i <= FMN[sd]; i++) if (fmkey(FML[sd, i]) == key) return fmval(FML[sd, i]); return "" }
function fmhas(sd, key,   i) { for (i = 1; i <= FMN[sd]; i++) if (fmkey(FML[sd, i]) == key) return 1; return 0 }
function fmline(sd, key,   i) { for (i = 1; i <= FMN[sd]; i++) if (fmkey(FML[sd, i]) == key) return FML[sd, i]; return "" }
function archives(sd,   i, s, lt) { lt = ""
  for (i = 1; i <= NTX[sd]; i++) { s = TX[sd, i]
    if (s ~ /^## /) { lt = letter(s); continue }
    if (!isentry(s, lt)) continue
    parse(s, lt); if (P_STUB) continue
    if (idnum(P_ID) > MAXI[lt] + 0) MAXI[lt] = idnum(P_ID)
    if (!((lt, P_ID) in ARCH)) ARCH[lt, P_ID] = P_IDENT } }'

# THE MERGE (header). ENVIRON: WTM_N, WTM_O (the newer and the older copy; WTM_O may be "" for a
# copy alone), WTM_X (archive lines, possibly ""), WTM_TODAY, WTM_NOW, WTM_REPORT (a file),
# WTM_MAX_R/D/Q/N (the highest ID of each letter in every copy of the task). The merged text on
# stdout. Into WTM_REPORT: "ren<TAB><L><TAB><old><TAB><new>" per renumbering and "c<TAB><L><TAB><ID>
# <TAB><sides: N, O or NO><TAB><struck in N><TAB><struck in O><TAB><struck>" per entry; exit 4 with
# "stubunknown<TAB><ID>" or "stubclash<TAB><ID>" lines when a stub cannot be placed.
_WTM_AWK_MERGE='
function emit(s) { print s }
function setid(s, nid,   o) { o = idof(s); return (s ~ /^- ~~/) ? "- ~~" nid substr(s, 5 + length(o)) : "- " nid substr(s, 3 + length(o)) }
function setren(s, st, suf,   p, a, t) { a = s; t = ""
  if (st) { p = lasttilde(s); if (p) { a = substr(s, 1, p - 1); t = substr(s, p) } }
  sub(/ \(renumbered from [RDQN][0-9]+ on [0-9-]+\)$/, "", a)
  return a suf t }
function addc(sd, L, s,   id, ident, ren, suf, b, k, c) {
  parse(s, L); id = P_ID
  if (idnum(id) > MAXI[L] + 0) MAXI[L] = idnum(id)
  ren = ""; suf = ""
  if (!P_STUB) { b = bodyof(s, P_ST)
    if (match(b, / \(renumbered from [RDQN][0-9]+ on [0-9-]+\)$/)) { suf = substr(b, RSTART); ren = renof(s, P_ST)
      if (idnum(ren) > MAXI[L] + 0) MAXI[L] = idnum(ren) } }
  ident = P_STUB ? (((L, id) in ARCH) ? ARCH[L, id] : "?") : P_IDENT
  k = L SUBSEP id SUBSEP ident
  if (k in CK) c = CK[k]
  else if (ren != "" && ((L, ren, ident) in CK)) c = CK[L, ren, ident]
  else { c = ++NC; CLET[c] = L; CIDN[c] = ident }
  if (!(k in CK)) CK[k] = c
  if (ren != "" && !((L, ren, ident) in CK)) CK[L, ren, ident] = c
  if (CFL[c] == "") CFL[c] = s
  if (index(CSD[c], sd) == 0) CSD[c] = CSD[c] sd
  if (P_STUB) { CST[c] = 1; CSTX[c, sd] = 1; if (CSTUB[c] == "") { CSTUB[c] = s; CSTUBID[c] = id }; return c }
  if (P_ST) { CST[c] = 1; CSTX[c, sd] = 1; if (CSL[c] == "") CSL[c] = s }
  if (P_BY == "user") CBY[c] = "user"; else if (P_BY == "agent" && CBY[c] == "") CBY[c] = "agent"
  if (hrank(P_HOME) > CHR[c] + 0) { CHR[c] = hrank(P_HOME); CHM[c] = P_HOME }
  if (ren != "") { if (CRENID[c] == "" || idnum(id) > idnum(CRENID[c])) { CRENID[c] = id; CRENSUF[c] = suf } }
  else if (CPLAIN[c] == "") CPLAIN[c] = id
  return c }
function clusterize(sd,   j, i, s, L) {
  for (j = 1; j <= NSEC[sd]; j++) { L = letter(SECH[sd, j]); if (L == "") continue
    for (i = 1; i <= SECN[sd, j]; i++) { s = SECL[sd, j, i]; if (isentry(s, L)) LCL[sd, j, i] = addc(sd, L, s) } } }
function assign(   pass, c, d, L, w, i) {
  for (c = 1; c <= NC; c++) {
    if (CSTUB[c] == "" || CIDN[c] != "?") continue
    for (d = 1; d <= NC; d++) if (d != c && CLET[d] == CLET[c] && (CPLAIN[d] == CSTUBID[c] || CRENID[d] == CSTUBID[c] || CSTUBID[d] == CSTUBID[c])) { ERR = ERR "stubunknown\t" CLET[c] "\t" CSTUBID[c] "\n"; break } }
  for (pass = 1; pass <= 3; pass++)
    for (c = 1; c <= NC; c++) { L = CLET[c]
      if (pass == 1) { if (CSTUB[c] == "") continue; w = CSTUBID[c] }
      else if (pass == 2) { if (CSTUB[c] != "" || CRENID[c] == "") continue; w = CRENID[c] }
      else { if (CSTUB[c] != "" || CRENID[c] != "") continue; w = CPLAIN[c] }
      if ((L, w) in TAKEN) {
        if (pass == 1) { ERR = ERR "stubclash\t" L "\t" w "\n"; continue }
        LOSE[++NLOSE] = c; WANT[c] = w; continue }
      TAKEN[L, w] = c; CID[c] = w }
  for (i = 1; i <= NLOSE; i++) { c = LOSE[i]; L = CLET[c]; MAXI[L] = MAXI[L] + 1; CID[c] = L MAXI[L]; CFRESH[c] = WANT[c]
    print "ren\t" L "\t" WANT[c] "\t" CID[c] > REPORT } }
function crep(c,   s, st, L, oid) {
  if (CSTUB[c] != "") return CSTUB[c]
  L = CLET[c]; st = CST[c] + 0; s = st ? CSL[c] : CFL[c]
  if (CBY[c] == "user") s = setby(s, st)
  if (L == "D" && CHR[c] + 0 > 0) { parse(s, L); if (CHR[c] > hrank(P_HOME)) s = sethome(s, st, CHM[c]) }
  oid = idof(s)
  if (CFRESH[c] != "") s = setren(setid(s, CID[c]), st, " (renumbered from " CFRESH[c] " on " TODAY ")")
  else if (CID[c] != oid) s = setren(setid(s, CID[c]), st, CRENSUF[c])
  return s }
function tailblanks(sd, j,   n, tb) { n = SECN[sd, j]; tb = 0; while (n - tb >= 1 && blank(SECL[sd, j, n - tb])) tb++; return tb }
function gens(sd, j, oj, co,   n, tb, i, s, have, q, c) {
  split("", have); n = SECN[sd, j]; tb = tailblanks(sd, j)
  for (i = 1; i <= n - tb; i++) { s = SECL[sd, j, i]; emit(s); have[s] = 1 }
  if (oj != "") for (i = 1; i <= SECN["O", oj]; i++) { s = SECL["O", oj, i]; if (blank(s) || (s in have)) continue; have[s] = 1; emit(s) }
  if (co) { for (q = 1; q <= NLOSE; q++) { c = LOSE[q]; emit("- " NOW " \302\267 renumbered \302\267 " CFRESH[c] "\342\206\222" CID[c]) }; CODONE = 1 }
  for (i = n - tb + 1; i <= n; i++) emit(SECL[sd, j, i]) }
function ents(sd, j, oj, L,   n, tb, i, s, c, have, nd, def, q) {
  split("", have); split("", def); nd = 0; n = SECN[sd, j]; tb = tailblanks(sd, j)
  for (i = 1; i <= n - tb; i++) { s = SECL[sd, j, i]
    if (isentry(s, L)) { c = LCL[sd, j, i]; if (c in DONE) continue; DONE[c] = 1; if (CFRESH[c] != "") def[++nd] = c; else emit(crep(c)); continue }
    emit(s); have[s] = 1 }
  if (oj != "") for (i = 1; i <= SECN["O", oj]; i++) { s = SECL["O", oj, i]
    if (isentry(s, L)) { c = LCL["O", oj, i]; if (c in DONE) continue; DONE[c] = 1; if (CFRESH[c] != "") def[++nd] = c; else emit(crep(c)); continue }
    if (blank(s) || (s in have)) continue; have[s] = 1; emit(s) }
  for (q = 1; q <= nd; q++) emit(crep(def[q]))
  for (i = n - tb + 1; i <= n; i++) emit(SECL[sd, j, i]) }
function cps(sd, j, oj,   x, sdx, jj, i, s, cur, t, have, np, pr, nb, b, k) {
  split("", have); np = 0; nb = 0
  for (x = 1; x <= 2; x++) {
    if (x == 1) { sdx = sd; jj = j } else { if (oj == "") break; sdx = "O"; jj = oj }
    cur = ""
    for (i = 1; i <= SECN[sdx, jj]; i++) { s = SECL[sdx, jj, i]
      if (s ~ /^### /) { cur = substr(s, 5); if (!(cur in BSEEN)) { BSEEN[cur] = 1; BN[++nb] = cur }; continue }
      if (blank(s)) { cur = ""; continue }
      if (cur == "") { if (!(s in have)) { have[s] = 1; pr[++np] = s }; continue }
      if (s ~ /^- /) { t = cstamp(s); if (!(cur in BEST) || (t "") > (BESTT[cur] "")) { BEST[cur] = s; BESTT[cur] = t }; continue }
      if (!((cur, s) in BX)) { BX[cur, s] = 1; BXL[cur, ++BXN[cur]] = s } } }
  emit("")
  for (i = 1; i <= np; i++) emit(pr[i])
  if (np > 0) emit("")
  for (i = 2; i <= nb; i++) { t = BN[i]; for (k = i - 1; k >= 1 && (BN[k] "") > (t ""); k--) BN[k + 1] = BN[k]; BN[k + 1] = t }
  for (i = 1; i <= nb; i++) { b = BN[i]; emit("### " b); if (b in BEST) emit(BEST[b]); for (k = 1; k <= BXN[b] + 0; k++) emit(BXL[b, k]); emit("") } }
function secemit(sd, j,   h, oj, L) {
  h = SECH[sd, j]; oj = ""
  if (sd == "N" && HASO) { if (j == 0) oj = 0; else if (("O", h) in SIDX) oj = SIDX["O", h] }
  if (j > 0) emit(h)
  L = letter(h)
  if (L != "") ents(sd, j, oj, L)
  else if (h == "## Continue Point") cps(sd, j, oj)
  else gens(sd, j, oj, h == "## Close-out") }
BEGIN { entinit(); TODAY = ENVIRON["WTM_TODAY"]; NOW = ENVIRON["WTM_NOW"]; REPORT = ENVIRON["WTM_REPORT"]
  split("R D Q N", LS, " "); for (i = 1; i <= 4; i++) MAXI[LS[i]] = ENVIRON["WTM_MAX_" LS[i]] + 0
  printf "" > REPORT
  load("N", ENVIRON["WTM_N"]); load("O", ENVIRON["WTM_O"]); load("X", ENVIRON["WTM_X"]); HASO = (ENVIRON["WTM_O"] != "")
  load("B0", ENVIRON["WTM_B0"]); HASB = (ENVIRON["WTM_B0"] != "")
  side("N"); side("O"); side("B0"); archives("X")
  clusterize("N"); clusterize("O"); assign()
  if (ERR != "") { printf "%s", ERR > REPORT; exit 4 }
  fs = HASFM["N"] ? "N" : (HASFM["O"] ? "O" : "")
  if (fs != "") { cr = fmget("N", "created"); co = fmget("O", "created"); if (cr == "" || (co != "" && (co "") < (cr ""))) cr = co
    emit("---"); seen = 0
    for (i = 1; i <= FMN[fs]; i++) { s = FML[fs, i]; k = fmkey(s)
      if (k in FSEEN) { emit(s); continue }               # a repeated key: as it is (the first counts)
      FSEEN[k] = 1
      if (k == "created") { seen = 1; if (cr != "" && fmval(s) != cr) s = "created: " cr; emit(s); continue }
      if (fs == "N" && HASO && fmhas("O", k)) { vn = fmval(s); vo = fmget("O", k)
        if (vo != vn) {
          if (HASB && fmhas("B0", k) && vn == fmget("B0", k)) { s = fmline("O", k); print "fmtook\t" k "\t" vo "\t" vn > REPORT }
          else if (!(HASB && fmhas("B0", k) && vo == fmget("B0", k))) print "fmkept\t" k "\t" vn "\t" vo > REPORT } }
      emit(s) }
    if (!seen && cr != "") emit("created: " cr)
    if (fs == "N" && HASO) for (i = 1; i <= FMN["O"]; i++) { k = fmkey(FML["O", i]); if ((k in FSEEN) || k == "created") continue; FSEEN[k] = 1
      if (HASB && !fmhas("B0", k)) { emit(FML["O", i]); print "fmtook\t" k "\t" fmval(FML["O", i]) "\t-" > REPORT }
      else print "fmonly\t" k "\t" fmval(FML["O", i]) > REPORT }
    emit("---") }
  for (j = 0; j <= NSEC["N"]; j++) secemit("N", j)
  for (j = 1; j <= NSEC["O"]; j++) if (!(("N", SECH["O", j]) in SIDX)) secemit("O", j)
  if (NLOSE > 0 && !CODONE) { emit(""); emit("## Close-out"); for (q = 1; q <= NLOSE; q++) { c = LOSE[q]; emit("- " NOW " \302\267 renumbered \302\267 " CFRESH[c] "\342\206\222" CID[c]) } }
  for (c = 1; c <= NC; c++) print "c\t" CLET[c] "\t" CID[c] "\t" CSD[c] "\t" (CSTX[c, "N"] + 0) "\t" (CSTX[c, "O"] + 0) "\t" (CST[c] + 0) > REPORT
  exit 0 }'

# merge_postcheck (header): ENVIRON WTM_A, WTM_B, WTM_M (the merged text), WTM_X (archive lines),
# WTM_NA and WTM_NB (names for the messages). Prints "lost: <name>: <what>" per loss; exit 1 then.
_WTM_AWK_POST='
function lost(f, what) { print "lost: " san(u8fix(NAME[f] ": " what)); BAD = 1 }
function walkm(   j, L, h, i, s, id, ident, br) {
  for (j = 0; j <= NSEC["M"]; j++) { h = SECH["M", j]; L = letter(h); br = ""
    for (i = 1; i <= SECN["M", j]; i++) { s = SECL["M", j, i]
      if (L != "" && isentry(s, L)) { parse(s, L); id = P_ID; MID[L, id] = 1
        if (P_STUB) { MSTUB[s] = 1; ident = ((L, id) in ARCH) ? ARCH[L, id] : "" } else ident = P_IDENT
        if (ident == "") continue
        MH[L, ident] = 1; if (P_ST || P_STUB) MST[L, ident] = 1; if (P_BY == "user") MBY[L, ident] = 1
        if (hrank(P_HOME) > MHR[L, ident] + 0) MHR[L, ident] = hrank(P_HOME)
        if (P_STUB) { MBY[L, ident] = 1; MHR[L, ident] = 99 }   # archived and struck: its fields live in the archive
        if (!P_STUB && renof(s, P_ST) != "") MREN[L, ident] = 1
        continue }
      if (h == "## Continue Point") {
        if (s ~ /^### /) { br = substr(s, 5); MCPB[br] = 1; continue }
        if (blank(s)) { br = ""; continue }
        if (br != "" && s ~ /^- /) { if (!(br in MCP) || (cstamp(s) "") > (MCP[br] "")) MCP[br] = cstamp(s); continue } }
      if (!blank(s)) MLINE[s] = 1 } } }
function walkin(sd,   j, L, h, i, s, id, ident, br, cpt, b) {
  split("", cpt)
  for (j = 0; j <= NSEC[sd]; j++) { h = SECH[sd, j]; L = letter(h); br = ""
    for (i = 1; i <= SECN[sd, j]; i++) { s = SECL[sd, j, i]
      if (L != "" && isentry(s, L)) { parse(s, L); id = P_ID
        if (P_STUB) { if (!(s in MSTUB)) lost(sd, s); continue }
        ident = P_IDENT
        if (!((L, ident) in MH)) { lost(sd, s); continue }
        if (P_ST && !((L, ident) in MST)) lost(sd, "its strike: " s)
        if (P_BY == "user" && !((L, ident) in MBY)) lost(sd, "its confirmation (by user): " s)
        if (hrank(P_HOME) > MHR[L, ident] + 0) lost(sd, "its home " P_HOME ": " s)
        if (!((L, id) in MID) && !((L, ident) in MREN)) lost(sd, "its ID " id ": " s)
        continue }
      if (h == "## Continue Point") {
        if (s ~ /^### /) { br = substr(s, 5); if (!(br in MCPB)) lost(sd, "the Continue Point block " s); continue }
        if (blank(s)) { br = ""; continue }
        if (br != "" && s ~ /^- /) { if (!(br in cpt) || (cstamp(s) "") > (cpt[br] "")) cpt[br] = cstamp(s); continue } }
      if (!blank(s) && !(s in MLINE)) lost(sd, s) } }
  for (b in cpt) if (!(b in MCP) || (MCP[b] "") < (cpt[b] "")) lost(sd, "the newest Continue Point line of " b) }
BEGIN { entinit(); NAME["A"] = ENVIRON["WTM_NA"]; NAME["B"] = ENVIRON["WTM_NB"]
  load("X", ENVIRON["WTM_X"]); load("M", ENVIRON["WTM_M"]); load("A", ENVIRON["WTM_A"]); load("B", ENVIRON["WTM_B"])
  archives("X"); side("M"); side("A"); side("B")
  walkm(); walkin("A"); walkin("B")
  # the frontmatter by rule: the newer copy'"'"'s values, created the earlier
  for (i = 1; i <= FMN["M"]; i++) { k = fmkey(FML["M", i]); if (k in MK) continue; MK[k] = 1; v = fmval(FML["M", i])
    a = fmget("A", k); b = fmget("B", k)
    if (k == "created") { e = a; if (e == "" || (b != "" && (b "") < (e ""))) e = b; if (e != "" && v != e) { NAME["M"] = "the merged text"; lost("M", "created: " v " is not the earlier of " a " and " b) } }
    else if (v != a && v != b) { NAME["M"] = "the merged text"; lost("M", "frontmatter " k ": " v " is in neither copy") } }
  exit BAD }'

# entry_core: stdin, a record's lines -> each entry's identity (header); R1-19's parse(), so
# the strike, the renumbering suffix, the ID, <by> and a decision's home are no part of it
entry_core() {
  LC_ALL=C awk "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WT_AWK_ENT"'BEGIN { entinit() }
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
    LC_ALL=C awk "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WT_AWK_ENT$_WTM_AWK_LIB$_WTM_AWK_POST" < /dev/null
}

# --- Helpers -----------------------------------------------------------------------------------

_wtm_abs() { case "$1" in /*) printf '%s' "$1" ;; *) printf './%s' "$1" ;; esac; }
_wtm_arch_dir() { printf '%s/archive/tasks' "$WIKI_DIR"; }               # this checkout's archives
_wtm_arch_top() {  # the archive directory as git names it from the top of the work tree ("" outside one)
  if [ -n "$WIKI_TOP_REL" ]; then printf '%s/archive/tasks' "$WIKI_TOP_REL"; fi
}
_wtm_arch_rel() {  # <file name>: an archive's path for messages and commit lines
  if [ -n "$WIKI_TOP_REL" ]; then printf '%s/archive/tasks/%s' "$WIKI_TOP_REL" "$1"; else printf '%s/archive/tasks/%s' "$WIKI_REL" "$1"; fi
}
_wtm_x_put() { cp -- "$3" "$2"; }      # a transform for _wt_step: <in> <out> <file>: <file> is the new text

# _wtm_order <a> <b>: sets WTM_NEWER and WTM_OLDER: by R1-19's capped rank (the 11th field of
# _wt_fields), then by the blob hash of each text, the higher first
_wtm_order() {
  local ra rb ha hb h
  printf 'a\t%s\nb\t%s\n' "$(_wtm_abs "$1")" "$(_wtm_abs "$2")" > "$RT/m.list"
  _wt_fields "$RT/m.list" > "$RT/m.rank" || internal_error "ranking the two copies failed"
  ra="$(LC_ALL=C awk -F '\t' '$1 == "a" { print $11 }' "$RT/m.rank")"
  rb="$(LC_ALL=C awk -F '\t' '$1 == "b" { print $11 }' "$RT/m.rank")"
  h="$(git hash-object --no-filters -- "$1" "$2")" || internal_error "git hash-object failed"
  ha="${h%%"$WIKI_NL"*}"; hb="${h#*"$WIKI_NL"}"
  if WIKI_A="$ra$WIKI_TAB$ha" WIKI_B="$rb$WIKI_TAB$hb" LC_ALL=C awk 'BEGIN { exit !((ENVIRON["WIKI_A"] "") >= (ENVIRON["WIKI_B"] "")) }'; then
    WTM_NEWER="$1" WTM_OLDER="$2"
  else
    WTM_NEWER="$2" WTM_OLDER="$1"
  fi
}

# _wtm_maxids <file>...: sets WTM_MAX_R, _D, _Q and _N, the highest ID of each letter on any
# entry line of the files (stubs and a renumbering's "from" ID too), the IDs R1-19 allocates past
_wtm_maxids() {
  local out
  out="$(LC_ALL=C awk '
    { s = $0; sub(/^\|/, "", s) }
    match(s, /^- (~~)?[RDQN][0-9]+([ ~]|$)/) { t = substr(s, RSTART, RLENGTH); sub(/^- (~~)?/, "", t); sub(/[ ~]$/, "", t)
      l = substr(t, 1, 1); n = substr(t, 2) + 0; if (n > m[l]) m[l] = n
      while (match(s, / \(renumbered from [RDQN][0-9]+ on /)) { t = substr(s, RSTART + 18, RLENGTH - 22); l = substr(t, 1, 1); n = substr(t, 2) + 0; if (n > m[l]) m[l] = n; s = substr(s, RSTART + RLENGTH) } }
    END { print m["R"] + 0, m["D"] + 0, m["Q"] + 0, m["N"] + 0 }' "$@" < /dev/null)" || internal_error "reading the IDs of every copy failed"
  set -- $out
  WTM_MAX_R="$1" WTM_MAX_D="$2" WTM_MAX_Q="$3" WTM_MAX_N="$4"
}

# _wtm_merge <a> <b | ""> <out> [<archive lines>] [<common base>]: the merge (header) of two copies,
# or of one copy alone (the dedupe), into <out>; then merge_postcheck. Sets WTM_REPORT_F and WTM_LOCAL_SIDE (N or
# O: which side <a> became). WTM_MAX_* are read (set them first); 0 merged and checked; exits 3 on
# a stub that cannot be placed, 1 on a loss.
_wtm_merge() {
  local a="$1" b="$2" out="$3" x="${4:-}" b0="${5:-}" rc lost
  WTM_REPORT_F="$RT/m.report"
  _wt_clock
  if [ -n "$b" ]; then
    _wtm_order "$a" "$b"
  else
    WTM_NEWER="$a" WTM_OLDER=""
  fi
  if [ "$WTM_NEWER" = "$a" ]; then WTM_LOCAL_SIDE=N; else WTM_LOCAL_SIDE=O; fi
  WTM_N="$WTM_NEWER" WTM_O="$WTM_OLDER" WTM_X="$x" WTM_B0="$b0" WTM_TODAY="$WT_TODAY" WTM_NOW="$WT_NOW" WTM_REPORT="$WTM_REPORT_F" \
    WTM_MAX_R="${WTM_MAX_R:-0}" WTM_MAX_D="${WTM_MAX_D:-0}" WTM_MAX_Q="${WTM_MAX_Q:-0}" WTM_MAX_N="${WTM_MAX_N:-0}" \
    LC_ALL=C awk "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WT_AWK_ENT$_WTM_AWK_LIB$_WTM_AWK_MERGE" < /dev/null > "$out"
  rc=$?
  if [ "$rc" -eq 4 ]; then
    lost="$(LC_ALL=C awk -F '\t' '$1 == "stubunknown" || $1 == "stubclash" { o = o (o == "" ? "" : ", ") $3 } END { print o }' "$WTM_REPORT_F")"
    if LC_ALL=C grep -q '^stubclash' "$WTM_REPORT_F"; then
      refuse "task merge: $lost is compacted on both sides with different archived entries; which one the ID names cannot be told. Nothing was written."
    fi
    refuse "task merge: $lost is compacted in one copy (- ~~$lost~~ → archive/tasks/...) and its archive is not readable here, while the other copy holds $lost in full: whether they are one entry cannot be told, so nothing was written. Bring the archive file into this checkout (git checkout <ref> -- <its path>, the stub names it) and run again."
  fi
  [ "$rc" -eq 0 ] || internal_error "the task merge failed (awk exit $rc)"
  [ -n "$b" ] || b="$RT/m.empty"
  : > "$RT/m.empty"
  lost="$(WTM_NA="${WTM_NAME_A:-$a}" WTM_NB="${WTM_NAME_B:-$b}" merge_postcheck "$a" "$b" "$out" "$x")"; rc=$?
  if [ "$rc" -ne 0 ]; then
    wiki_err "task merge would lose lines:"
    printf '%s\n' "$lost" | head -20 | while IFS= read -r l; do wiki_err "  $l"; done
    internal_error "task merge would lose the lines above; nothing was written"
  fi
}

# _wtm_text_ok <command> <where> <file> <local file>: every line of <file> that <local file> does
# not hold passes R1-19's text checks (textbad); else exit 3 naming the copy, the line and the entry
# or section, never the text (header: TEXT SAFETY)
_wtm_text_ok() {
  local bad n id why
  bad="$(WTM_L="$4" LC_ALL=C awk "$_WT_AWK_U8$_WT_AWK_SAN"'
    BEGIN { f = ENVIRON["WTM_L"]; if (f != "") { while ((getline s < f) > 0) { sub(/\r$/, "", s); have[s] = 1 }; close(f) } }
    { s = $0; sub(/\r$/, "", s) }
    s ~ /^## / { sec = s }
    (s in have) { next }
    { w = textbad(s)
      if (w != "") { id = ""; if (s ~ /^- (~~)?[RDQN][0-9]+([ ~]|$)/) { id = s; sub(/^- (~~)?/, "", id); sub(/[ ~].*$/, "", id) }
        printf "%s\t%s\t%s", NR, (id != "" ? id : sec != "" ? sec : "the frontmatter and title"), w; exit } }' < "$3")" ||
    internal_error "checking the copy on $(_wt_san_str "$2") failed"
  [ -z "$bad" ] && return 0
  n="${bad%%"$WIKI_TAB"*}"; id="${bad#*"$WIKI_TAB"}"; why="${id#*"$WIKI_TAB"}"; id="${id%%"$WIKI_TAB"*}"
  refuse "task $1: the copy on $(_wt_san_str "$2") holds $why in $(wiki_safe "$id") (its line $n); a merge never writes such a line, and never drops one silently. Fix it there (or remove that line), then run again. Nothing was written."
}

# _wtm_put_record <file> <new text> [<lines that may go>]: the write itself, R1-19's way: the key's
# lock is held and _wt_begin_write has read WT_FILE; the new text's lines are checked in the
# temporary file and read back; every line the old text holds and the new one does not is allowed
# to go (the merge's postcheck has proven that nothing is lost), as are the extra lines given
_wtm_put_record() {
  local new="$1" l
  _wt_step _wtm_x_put "$new"
  LC_ALL=C awk 'FILENAME == ARGV[1] { if ($0 !~ /^[ \t]*$/) c[$0]++; next }
    { sub(/\r$/, "") }
    $0 !~ /^[ \t]*$/ { o[$0]++; if (!($0 in seen)) { seen[$0] = 1; ord[++n] = $0 } }
    END { for (i = 1; i <= n; i++) { s = ord[i]; for (k = c[s] + 0; k < o[s]; k++) print s } }' "$(_wtm_abs "$new")" "$(_wtm_abs "$RT/w.0")" > "$RT/m.allow" ||
    internal_error "comparing the record with the merged text failed"
  while IFS= read -r l; do [ -n "$l" ] && _wt_allow "$l"; done < "$RT/m.allow"
  while IFS= read -r l; do [ -n "$l" ] && _wt_check "$l"; done < "$new"
  _wt_finish
}

# _wtm_report <report> <local side N|O> <other's name>: what came into this checkout's copy
_wtm_report() {
  LC_ALL=C awk -F '\t' -v me="$2" -v arw="$_WT_ARROW" '
    $1 == "ren" { ren = ren (ren == "" ? "" : ", ") $3 arw $4; next }
    $1 == "fmtook" { fm[++nf] = "  frontmatter " $2 ": \"" $3 "\", changed on one side since the common base, is kept" ($4 != "-" ? " (the other side kept \"" $4 "\")" : ""); next }
    $1 == "fmkept" { fm[++nf] = "  frontmatter " $2 " differs: \"" $3 "\" is kept (the newer copy: " (me == "N" ? "this checkout" : "the other one") "); the " (me == "N" ? "other copy" : "copy here") " had \"" $4 "\" (task set changes it if that one is right)"; next }
    $1 == "fmonly" { fm[++nf] = "  frontmatter " $2 ": only the older copy had it (\"" $3 "\"); it is not kept (task set adds it if it is right)"; next }
    $1 != "c" { next }
    { other = (me == "N") ? "O" : "N"
      if (index($4, me) == 0) add = add (add == "" ? "" : ", ") $3
      else if ($7 == 1 && $(me == "N" ? 5 : 6) == 0) st = st (st == "" ? "" : ", ") $3 }
    END { if (add != "") print "  came in: " add
          if (st != "") print "  struck there, so struck here now: " st
          if (ren != "") print "  renumbered (another entry held the ID; a Close-out line records each): " ren
          for (i = 1; i <= nf; i++) print fm[i] }' "$1" | LC_ALL=C awk "$_WT_AWK_U8$_WT_AWK_SAN"'{ print san(u8fix($0)) }' 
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

# _wtm_archives_of <key> <out> [<tree-ish>...]: the archive lines of <key> (archive/tasks/<key>-<n>.md)
# in this checkout's working tree and in each tree-ish given, one stream (section headings kept)
_wtm_archives_of() {
  local key="$1" out="$2" f top t
  shift 2
  : > "$out"
  for f in "$(_wtm_arch_dir)/$key"-*.md; do
    wiki_regular_file "$f" || continue
    case "${f##*/}" in "$key"-*[!0-9]*.md) continue ;; esac
    strip_cr "$f" >> "$out" || internal_error "reading $(wiki_safe "$f") failed"
  done
  top="$(_wtm_arch_top)"
  [ -n "$top" ] && [ $# -gt 0 ] || return 0
  for t in "$@"; do
    wiki_git ls-tree -r --full-tree "$t" -- "$top/" > "$RT/m.lst" 2>/dev/null || continue
    LC_ALL=C awk -v k="$key" '{ t = index($0, "\t"); p = substr($0, t + 1); n = p; sub(/^.*\//, "", n)
      if (substr(n, 1, length(k) + 1) == k "-" && substr(n, length(k) + 2) ~ /^[0-9]+\.md$/) { split(substr($0, 1, t - 1), m, " "); if (m[2] == "blob") print m[3] } }' "$RT/m.lst"
  done | LC_ALL=C awk '!s[$0]++' > "$RT/m.ablobs"
  [ -s "$RT/m.ablobs" ] || return 0
  wiki_git cat-file --batch < "$RT/m.ablobs" | LC_ALL=C tr '\000' '\001' | LC_ALL=C awk '
    need < 1 { if ($0 ~ /^[0-9a-f]+ blob [0-9]+$/) { split($0, h, " "); need = h[3] + 1 }; next }
    { need -= length($0) + 1; sub(/\r$/, ""); if (need > 0 || $0 != "") print; if (need <= 0) need = 0 }' >> "$out" ||
    internal_error "reading the archives of $key failed"
}

# --- merge --from --------------------------------------------------------------------------------

# _wtm_pick <framed file> <key> <where> <out text>: the one copy whose name (as --copies prints it:
# san(u8fix(label))) is <where>; sets WTM_PICK "<kind><TAB><where>" and writes its text to <out
# text>; exit 3 when none or more than one prints as that name. Call it in the main shell.
_wtm_pick() {
  local rel="" hits n
  [ -n "$WIKI_TOP_REL" ] && rel="$WIKI_TOP_REL/_tasks/$2.md"
  hits="$(WIKI_P="$3" WT_REL="$rel" WTM_OUT="$4" LC_ALL=C awk "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WT_AWK_ENT"'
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
# from 2. In the main shell: a git failure exits 1, never "free".
_wtm_newkey() {
  local key="$1" own="$2" k n
  k="$key-$own"
  if [ -n "$own" ] && [ "$own" != - ] && _wt_key_ok "$k" && ! _wt_taken "$k"; then WTM_NEWKEY="$k"; return 0; fi
  n=2
  while [ $n -lt 100 ]; do
    k="$key-$n"
    if _wt_key_ok "$k" && ! _wt_taken "$k"; then WTM_NEWKEY="$k"; return 0; fi
    n=$((n + 1))
  done
  refuse "task merge: no free key for the other task with key $key (tried $key-$own and $key-2..$key-99). Nothing was written."
}

# _wtm_save_other <text file> <key> <where> <command>: another task's copy (its created differs)
# written as a record of its own in this checkout (header: two tasks, both kept); prints its key
_wtm_save_other() {
  local f="$1" key="$2" where="$3" cmd="$4" own nk l
  own="$(_wt_fm_get "$f" owner_key)"
  _wtm_text_ok "$cmd" "$where" "$f" ""
  _wt_unlock
  _wtm_newkey "$key" "$own"
  nk="$WTM_NEWKEY"
  WT_KEY="$nk"
  _wt_lock "$nk"
  if _wt_taken "$nk"; then refuse "task merge: $nk was taken meanwhile; run again. Nothing was written."; fi
  _wt_x_fm "$f" "$RT/m.other" task "$nk" || internal_error "rewriting the other task's key failed"
  WT_FILE="$WIKI_DIR/_tasks/$nk.md" WT_STEP=0 WT_CHECKS="" WT_ALLOWS=""
  rm -f -- "$RT/w.raw"
  cp -- "$RT/m.other" "$RT/w.0" || internal_error "staging the other task failed"
  while IFS= read -r l; do [ -n "$l" ] && _wt_check "$l"; done < "$RT/w.0"
  mkdir -p -- "$WIKI_DIR/_tasks" || internal_error "cannot create $(wiki_safe "$WIKI_DIR/_tasks")"
  _wt_no_links_here "$nk"
  _wt_finish
  _wt_unlock
  WTM_SAVED="$nk"
}

_wtm_cmd_from() {
  local key="$1" where="$2" pick kind src cr1 cr2 rel f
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
  if [ "$kind" = worktree ] && [ "$src" = "$(_wt_abs "$key")" ]; then
    echo "task merge: $(_wt_san_str "$where") is this checkout's copy; nothing to merge (task merge --repair $key dedupes one copy)"
    return 0
  fi
  [ -f "$RT/m.b" ] || : > "$RT/m.b"
  cr1="$(_wt_fm_get "$RT/w.0" created)"; cr2="$(_wt_fm_get "$RT/m.b" created)"
  if [ "$cr1" != "$cr2" ]; then
    _wtm_save_other "$RT/m.b" "$key" "$where" merge
    echo "task merge: the copy on $(_wt_san_str "$where") is another task (created $(_wt_san_str "${cr2:--}"), this one ${cr1:--}); it is not merged into $rel. It is saved beside it as $(_wt_rel "$WTM_SAVED") (task: $WTM_SAVED): two tasks, both kept. Memory commit:"
    _wtm_commit_line "docs(memory): keep $WTM_SAVED" "$(_wt_rel "$WTM_SAVED")"
    return 0
  fi
  _wtm_text_ok merge "$where" "$RT/m.b" "$RT/w.0"
  # stubs need their archives: this checkout's working tree and the other copy's tree or worktree
  : > "$RT/m.arch"
  if LC_ALL=C grep -q '^- ~~[RDQN][0-9]*~~' "$RT/w.0" "$RT/m.b"; then
    if [ "$kind" = ref ]; then _wtm_archives_of "$key" "$RT/m.arch" "$src"
    else
      _wtm_archives_of "$key" "$RT/m.arch"
      for f in "${src%/_tasks/"$key".md}/archive/tasks/$key"-*.md; do wiki_regular_file "$f" && strip_cr "$f" >> "$RT/m.arch"; done
    fi
  fi
  _wtm_maxids "$RT/s.framed" "$RT/w.0" "$RT/m.arch"
  WTM_NAME_A="this checkout's copy" WTM_NAME_B="the copy on $(_wt_san_str "$where")" _wtm_merge "$RT/w.0" "$RT/m.b" "$RT/m.out" "$RT/m.arch"
  if cmp -s -- "$RT/m.out" "$RT/w.0"; then
    echo "task merge: nothing to merge: $rel holds everything the copy on $(_wt_san_str "$where") holds"
    _wtm_report "$WTM_REPORT_F" "$WTM_LOCAL_SIDE"
    return 0
  fi
  _wtm_put_record "$RT/m.out"
  echo "task merge: merged the copy on $(_wt_san_str "$where") into $rel:"
  _wtm_report "$WTM_REPORT_F" "$WTM_LOCAL_SIDE"
  echo "memory commit:"
  _wtm_commit_line "docs(memory): merge $key" "$rel"
  _wt_budget_report "$WT_FILE"
  return 0
}

# --- merge --resolve -----------------------------------------------------------------------------

# _wtm_resolve_list <out>: "<path><TAB><stage><TAB><blob>" for every unmerged entry under _tasks/
# and archive/tasks/ (git ls-files -u -z)
_wtm_resolve_list() {
  wiki_git ls-files -u -z -- "$WIKI_TOP_REL/_tasks/" "$(_wtm_arch_top)/" | LC_ALL=C tr '\000' '\n' |
    LC_ALL=C awk '{ t = index($0, "\t"); if (!t) next; split(substr($0, 1, t - 1), m, " "); print substr($0, t + 1) "\t" m[3] "\t" m[2] }' > "$1" ||
    internal_error "git ls-files -u failed"
}
_wtm_stage_file() {  # <path> <stage>: the file holding that stage's text ("" when it has none)
  LC_ALL=C awk -F '\t' -v w="$1:$2" '$1 == w { print $2; exit }' "$RT/r.files"
}

_wtm_cmd_resolve() {
  local key="$1" kind k p b1 b2 b3 s1 s2 s3 i=0 created2 created3 f4 f5 f6 f7 f8 top done_list="" l
  _wt_need_git
  [ -n "$WIKI_TOP_REL" ] || refuse "task merge --resolve: the wiki is not inside this work tree, so git holds no conflict in it. Nothing was written."
  wiki_budgets_load; wiki_rt; _wt_clock
  _wtm_resolve_list "$RT/r.u"
  top="$WIKI_TOP_REL"
  # the records and archives in conflict (with --task, that key's only)
  LC_ALL=C awk -F '\t' -v top="$top" -v k="$key" '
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
    echo "task merge --resolve: no task record${key:+ of $key} is in conflict here; nothing to resolve"
    return 0
  fi
  # every stage's text, one cat-file
  LC_ALL=C awk -F '\t' '{ for (i = 4; i <= 6; i++) if ($i != "-") print $3 ":" (i - 3) "\t" $i }' "$RT/r.list" > "$RT/r.plan"
  _wiki_frame_blobs "$(cat "$RT/r.plan")" > "$RT/r.framed" || internal_error "cannot read the conflict stages (git's message is above)"
  : > "$RT/r.files"
  WIKI_RT="$RT" LC_ALL=C awk '/^@\tref\t/ { if (f != "") close(f); n++; f = ENVIRON["WIKI_RT"] "/r.s." n; printf "" > f; print substr($0, 7) "\t" f > (ENVIRON["WIKI_RT"] "/r.files"); next }
    /^\|/ { print substr($0, 2) > f }' < "$RT/r.framed" || internal_error "reading the conflict stages failed"
  # the archives first: a merge reads them; a conflicted one is the union of its two stages
  : > "$RT/r.archx"; : > "$RT/r.todo"
  while IFS="$WIKI_TAB" read -r kind k p b1 b2 b3; do
    [ "$kind" = arch ] || continue
    s2="$(_wtm_stage_file "$p" 2)"; s3="$(_wtm_stage_file "$p" 3)"
    [ -n "$s2" ] && [ -n "$s3" ] || refuse "task merge --resolve: $(wiki_safe "$p") was deleted on one side; resolve it by hand (git add or git rm). Nothing was written."
    _wtm_text_ok "merge --resolve" "the other side of $p" "$s3" "$s2"
    i=$((i + 1))
    LC_ALL=C awk 'FILENAME == ARGV[1] { print; if ($0 !~ /^[ \t]*$/) h[$0] = 1; next } $0 !~ /^[ \t]*$/ && !($0 in h) { h[$0] = 1; print }' "$(_wtm_abs "$s2")" "$(_wtm_abs "$s3")" > "$RT/r.au.$i" ||
      internal_error "joining the archive's two sides failed"
    cat "$RT/r.au.$i" >> "$RT/r.archx"
    printf 'arch\t%s\t%s\t%s\t%s\t%s\t-\t-\n' "$k" "$p" "$RT/r.au.$i" "$s2" "$s3" >> "$RT/r.todo"
  done < "$RT/r.list"
  i=0
  while IFS="$WIKI_TAB" read -r kind k p b1 b2 b3; do
    [ "$kind" = rec ] || continue
    i=$((i + 1))
    s1="$(_wtm_stage_file "$p" 1)"; s2="$(_wtm_stage_file "$p" 2)"; s3="$(_wtm_stage_file "$p" 3)"
    [ -n "$s2" ] && [ -n "$s3" ] ||
      refuse "task merge --resolve: $(wiki_safe "$p") was deleted on one side and changed on the other; a record is never deleted by a merge: keep it (git checkout --ours or --theirs, then git add) or remove it (git rm) by hand. Nothing was written."
    [ -n "$s1" ] || { s1="$RT/r.none"; : > "$s1"; }
    created2="$(_wt_fm_get "$s2" created)"; created3="$(_wt_fm_get "$s3" created)"
    if [ "$created2" != "$created3" ]; then
      _wtm_text_ok "merge --resolve" "the other side of $p" "$s3" ""
      printf 'addadd\t%s\t%s\t%s\t%s\t%s\t-\t-\n' "$k" "$p" "$s1" "$s2" "$s3" >> "$RT/r.todo"
      continue
    fi
    _wtm_text_ok "merge --resolve" "the other side of $p" "$s3" "$s2"
    WT_KEY="$k"
    : > "$RT/r.arch.$i"
    if LC_ALL=C grep -q '^- ~~[RDQN][0-9]*~~' "$s2" "$s3"; then
      _wtm_archives_of "$k" "$RT/r.arch.$i"
      cat "$RT/r.archx" >> "$RT/r.arch.$i"
    fi
    WT_SCOPE_KEY=""
    _wt_write_scope "$k" "$s2"
    _wtm_maxids "$RT/s.framed" "$s2" "$s3" "$RT/r.arch.$i"
    WT_SCOPE_KEY=""
    WTM_NAME_A="ours ($p :2)" WTM_NAME_B="theirs ($p :3)" _wtm_merge "$s2" "$s3" "$RT/r.out.$i" "$RT/r.arch.$i" "$( [ -s "$s1" ] && printf '%s' "$s1")"
    cp -- "$WTM_REPORT_F" "$RT/r.rep.$i" || internal_error "keeping the merge report failed"
    printf 'rec\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$k" "$p" "$s1" "$s2" "$s3" "$RT/r.out.$i" "$WTM_LOCAL_SIDE:$RT/r.rep.$i" >> "$RT/r.todo"
  done < "$RT/r.list"
  # every merge is computed and checked: now the writes, one key's lock at a time
  while IFS="$WIKI_TAB" read -r kind k p f4 f5 f6 f7 f8; do
    WT_KEY="$k" WT_FILE="$WIKI_TOP/$p"
    case "$kind" in
      arch)
        _wt_lock "$k"
        _wt_no_links "$WIKI_TOP" "$p"
        [ -f "$WT_FILE" ] && [ ! -L "$WT_FILE" ] || refuse "task merge --resolve: $(wiki_safe "$p") is gone. Nothing more was written."
        strip_cr "$WT_FILE" > "$RT/r.cur" || internal_error "reading $(wiki_safe "$p") failed"
        _wtm_hand_edits_file "$p" "$RT/r.cur" "$f5" "$f6"
        _wiki_write_tmp "$WT_FILE" < "$f4" && _wiki_rename_tmp "$WT_FILE" || internal_error "writing $(wiki_safe "$p") failed"
        set --; while IFS= read -r l; do [ -n "$l" ] && set -- "$@" "$l"; done < "$f4"
        wiki_reread_check "$WT_FILE" "$@" || internal_error "$(wiki_safe "$p") was written, but reading it back misses a line (above)"
        wiki_git add -- "$p" || internal_error "git add $(wiki_safe "$p") failed"
        _wt_unlock
        done_list="$done_list$p$WIKI_NL"
        echo "resolved $(wiki_safe "$p"): the archive holds both sides' lines; staged" ;;
      rec)
        _wt_lock "$k"
        WTM_CONFLICTED=1 _wt_begin_write
        _wtm_hand_edits_file "$p" "$RT/w.0" "$f4" "$f5" "$f6"
        _wtm_put_record "$f7"
        wiki_git add -- "$p" || internal_error "git add $(wiki_safe "$p") failed"
        _wt_unlock
        done_list="$done_list$p$WIKI_NL"
        echo "resolved $(wiki_safe "$p"): both sides merged; staged"
        _wtm_report "${f8#*:}" "${f8%%:*}" ;;
      addadd)
        _wt_lock "$k"
        WTM_CONFLICTED=1 _wt_begin_write
        _wtm_hand_edits_file "$p" "$RT/w.0" "$f4" "$f5" "$f6"
        _wtm_put_record "$f5"
        wiki_git add -- "$p" || internal_error "git add $(wiki_safe "$p") failed"
        _wtm_save_other "$f6" "$k" "the other side of $p" "merge --resolve"
        wiki_git add -- "$(_wt_rel "$WTM_SAVED")" || internal_error "git add $(wiki_safe "$(_wt_rel "$WTM_SAVED")") failed"
        done_list="$done_list$p$WIKI_NL"
        echo "resolved $(wiki_safe "$p"): two tasks share the key (their created differ): ours stays, theirs is $(_wt_rel "$WTM_SAVED") (task: $WTM_SAVED); both staged" ;;
    esac
  done < "$RT/r.todo"
  printf '%s' "$done_list" > "$RT/r.done"
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    [ -z "$(wiki_git ls-files -u -- "$p")" ] || internal_error "$(wiki_safe "$p") is still in conflict after --resolve (git ls-files -u)"
  done < "$RT/r.done"
  echo "next: git merge --continue (or git commit; in a rebase: git rebase --continue)"
  return 0
}

# _wtm_hand_edits_file <path> <conflicted text> <stage file>...: the conflicted file holds only
# conflict markers and lines of a stage; else exit 3 (edited by hand: --resolve would drop it)
_wtm_hand_edits_file() {
  local p="$1" f="$2" n a args=()
  shift 2
  for a in "$@"; do [ -n "$a" ] && [ "$a" != - ] && args[${#args[@]}]="$(_wtm_abs "$a")"; done
  n="$(WTM_LAST="$(_wtm_abs "$f")" LC_ALL=C awk 'FILENAME != ENVIRON["WTM_LAST"] { sub(/\r$/, ""); h[$0] = 1; next }
    { sub(/\r$/, "") }
    /^(<<<<<<<|>>>>>>>|\|\|\|\|\|\|\|)( |$)/ || $0 == "=======" || /^[ \t]*$/ { next }
    !($0 in h) { print FNR; exit }' ${args[@]+"${args[@]}"} "$(_wtm_abs "$f")")" ||
    internal_error "reading the conflicted file failed"
  [ -z "$n" ] || refuse "task merge --resolve: $(wiki_safe "$p") holds a line that is in neither side (its line $n: edited by hand?); --resolve would drop it. Finish the file by hand, or redo the conflict (git checkout -m -- $(wiki_safe "$p")) and run again. Nothing was written."
}

# --- verify-merge and the scan -------------------------------------------------------------------

# _wtm_scan <mode: range|walk|nowalk> <rev>...: every merge commit that touched a record (header),
# into $RT/v.find: "loss<TAB><merge short><TAB><key><TAB><IDs>" and "dup<TAB><merge short><TAB><key>
# <TAB><IDs>", newest merge first, and $RT/v.par: "<merge short><TAB><key><TAB><path><TAB><parent
# blobs, space-separated, in parent order>". One git log, one diff-tree --stdin, one cat-file.
_wtm_scan() {
  local mode="$1" dir
  shift
  dir="$WIKI_TOP_REL/_tasks/"
  : > "$RT/v.find"; : > "$RT/v.par"
  if [ "$mode" = nowalk ]; then
    wiki_git log --no-walk --merges --full-history --format='%H %h %P' --end-of-options "$@" -- "$dir" > "$RT/v.log" ||
      internal_error "git log failed (the merges given)"
  else
    wiki_git log --merges --full-history --format='%H %h %P' --end-of-options "$@" -- "$dir" > "$RT/v.log" ||
      internal_error "git log failed (the merges in the range)"
  fi
  [ -s "$RT/v.log" ] || return 0
  LC_ALL=C awk '{ for (i = 3; i <= NF; i++) print $1 " " $i }' "$RT/v.log" > "$RT/v.pairs"
  wiki_git diff-tree --stdin --always -r --raw --no-abbrev --no-renames -- "$dir" < "$RT/v.pairs" > "$RT/v.dt" ||
    internal_error "git diff-tree failed (the merges' records)"
  # per (merge, record): the merge's blob and each parent's
  WIKI_D="$dir" LC_ALL=C awk '
    FILENAME == ARGV[1] { M[++nm] = $1; S[$1] = $2; np[$1] = NF - 2; next }
    /^[0-9a-f]+$/ { cur = $0; pi[cur]++; k = pi[cur]; next }
    substr($0, 1, 1) == ":" { t = index($0, "\t"); p = substr($0, t + 1); n = p; sub(/^.*\//, "", n)
      if (substr(p, 1, length(ENVIRON["WIKI_D"])) != ENVIRON["WIKI_D"] || index(substr(p, length(ENVIRON["WIKI_D"]) + 1), "/")) next
      if (n !~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[a-z0-9][a-z0-9-]*\.md$/) next
      split(substr($0, 1, t - 1), m, " "); if (!((cur, p) in seen)) { seen[cur, p] = 1; P[cur, ++NP[cur]] = p }
      PB[cur, k, p] = m[3]; MB[cur, p] = m[4]; LISTED[cur, k, p] = 1 }
    END { z = "0000000000000000000000000000000000000000"
      for (i = 1; i <= nm; i++) { c = M[i]
        for (j = 1; j <= NP[c]; j++) { p = P[c, j]; o = ""
          for (k = 1; k <= np[c]; k++) o = o (k > 1 ? " " : "") (((c, k, p) in LISTED) ? PB[c, k, p] : MB[c, p])
          print S[c] "\t" p "\t" MB[c, p] "\t" o } } }' "$RT/v.log" "$RT/v.dt" > "$RT/v.tab" ||
    internal_error "reading the merges' records failed"
  [ -s "$RT/v.tab" ] || return 0
  LC_ALL=C awk -F '\t' '{ print $3; n = split($4, b, " "); for (i = 1; i <= n; i++) print b[i] }' "$RT/v.tab" |
    LC_ALL=C awk '$0 !~ /^0+$/ && !s[$0]++' > "$RT/v.blobs"
  wiki_git cat-file --batch < "$RT/v.blobs" | LC_ALL=C tr '\000' '\001' > "$RT/v.raw" ||
    internal_error "git cat-file failed (the merges' records)"
  WTM_RAW="$RT/v.raw" WTM_TAB="$RT/v.tab" WTM_PAR="$RT/v.par" \
    LC_ALL=C awk "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WT_AWK_ENT$_WTM_AWK_LIB"'
    function keyof(p,   n) { n = p; sub(/^.*\//, "", n); sub(/\.md$/, "", n); return n }
    function blobline(id, s,   k, v) {               # one line of blob <id>, as the readers read it
      NL_[id]++
      if (NL_[id] == 1 && s == "---") { FMO[id] = 1; return }
      if (FMO[id]) { if (s == "---") { FMO[id] = 0; return }
        k = fmkey(s); if (k == "created" && !(id in CR)) CR[id] = fmval(s); return }
      if (s ~ /^## /) { LT_[id] = letter(s); return }
      if (!isentry(s, LT_[id])) return
      parse(s, LT_[id]); k = LT_[id] P_ID
      E[id, ++NE[id]] = LT_[id] SUBSEP P_ID SUBSEP (P_STUB ? "" : P_IDENT)
      HAS[id, k] = 1; CNTI[id, k]++
      if (!P_STUB && renof(s, P_ST) != "") HREN[id, LT_[id], P_IDENT] = 1
      if (!((id, k) in SEENI)) { SEENI[id, k] = 1; IDL[id, ++NIDL[id]] = k } }
    BEGIN { entinit(); RAW = ENVIRON["WTM_RAW"]; need = -1
      while ((getline s < RAW) > 0) {
        if (need < 0) {
          if (s ~ /^[0-9a-f]+ blob [0-9]+$/) { split(s, h, " "); id = h[1]; need = h[3] + 1; CR[id] = CR[id]; first = 1 }
          else if (s ~ / missing$/) { print "missing\t" s; exit 2 }
          continue }
        need -= length(s) + 1
        if (need > 0 || s != "") { if (first) { first = 0; if (sub(/^\357\273\277/, "", s) && s ~ /^\r?$/) { if (need <= 0) need = -1; continue } }
          sub(/\r$/, "", s); blobline(id, s) }
        if (need <= 0) need = -1 }
      close(RAW)
      nr = 0
      while ((getline row < ENVIRON["WTM_TAB"]) > 0) { split(row, f, "\t"); nr++; MS[nr] = f[1]; MP[nr] = f[2]; MBL[nr] = f[3]; PBL[nr] = f[4]; BYM[f[1], ++NBYM[f[1]]] = nr }
      for (r = 1; r <= nr; r++) { c = MS[r]; mb = MBL[r]; key = keyof(MP[r]); np = split(PBL[r], pb, " "); lostl = ""; split("", LOSTS)
        print c "\t" key "\t" MP[r] "\t" PBL[r] > ENVIRON["WTM_PAR"]
        for (k = 1; k <= np; k++) { b = pb[k]; if (b ~ /^0+$/ || b == mb) continue
          tgt = mb
          if (tgt !~ /^0+$/ && CR[b] != CR[tgt]) {           # another task under this key: the merge saved it as <key>-<...>.md
            tgt = "0"; for (q = 1; q <= NBYM[c]; q++) { r2 = BYM[c, q]; if (r2 == r) continue
              if (substr(keyof(MP[r2]), 1, length(key) + 1) == key "-" && MBL[r2] !~ /^0+$/ && CR[MBL[r2]] == CR[b]) { tgt = MBL[r2]; break } } }
          for (e = 1; e <= NE[b]; e++) { split(E[b, e], x, SUBSEP); lt = x[1]; id = x[2]; ident = x[3]
            if (tgt !~ /^0+$/ && ((tgt, lt id) in HAS)) continue
            if (tgt !~ /^0+$/ && ident != "" && ((tgt, lt, ident) in HREN)) continue
            if (!((lt id) in LOSTS)) { LOSTS[lt id] = 1; lostl = lostl (lostl == "" ? "" : ", ") id } } }
        if (lostl != "") print "loss\t" c "\t" key "\t" lostl
        if (mb !~ /^0+$/) { dl = ""
          for (q = 1; q <= NIDL[mb]; q++) { li = IDL[mb, q]; if (CNTI[mb, li] < 2) continue
            mx = 0; for (k = 1; k <= np; k++) if (pb[k] !~ /^0+$/ && CNTI[pb[k], li] > mx) mx = CNTI[pb[k], li]
            if (CNTI[mb, li] > mx) dl = dl (dl == "" ? "" : ", ") substr(li, 2) }
          if (dl != "") print "dup\t" c "\t" key "\t" dl } }
      exit 0 }' < /dev/null > "$RT/v.find"
}

_wtm_cmd_verify() {
  local mode=nowalk a n m
  [ $# -gt 0 ] || usage_error "task verify-merge: usage: task verify-merge <rev-range> | <rev>... (ORIG_HEAD..HEAD after a merge, HEAD after a merge commit)"
  for a in "$@"; do
    case "$a" in -*|'') usage_error "task verify-merge: takes revisions only (a range such as ORIG_HEAD..HEAD, or commits)" ;; *..*) mode=range ;; esac
    case "$a" in *[[:cntrl:]]*) usage_error "task verify-merge: a revision holds a control character" ;; esac
  done
  _wt_need_git
  [ -n "$WIKI_TOP_REL" ] || { echo "task verify-merge: the wiki is not inside this work tree; git holds no record to check" >&2; return 0; }
  wiki_rt
  _wtm_scan_run "$mode" "$@"
  LC_ALL=C awk -F '\t' '$1 == "loss" { print "record " $3 " lost " $4 " in " $2 } $1 == "dup" { print "record " $3 " holds " $4 " more than once after " $2 }' "$RT/v.find"
  n="$(LC_ALL=C awk 'END { print NR }' "$RT/v.find")"
  m="$(LC_ALL=C awk 'END { print NR }' "$RT/v.log" 2>/dev/null)"
  if [ "$n" -gt 0 ]; then
    wiki_err "task verify-merge: ${m:-0} merge(s) touching task records checked; $n finding(s) above. Repair: task merge --repair <key> (it restores what a merge lost and dedupes an ID held twice), then commit the record."
  else
    wiki_err "task verify-merge: ${m:-0} merge(s) touching task records checked; nothing lost"
  fi
  return 0
}

# _wtm_scan_run <mode> <rev>...: _wtm_scan, its awk's exit read (a blob this clone cannot read: 1)
_wtm_scan_run() {
  local rc
  _wtm_scan "$@"; rc=$?
  [ "$rc" -eq 0 ] || internal_error "reading the merges' records failed (a blob missing from this clone?)"
}

# --- merge --repair ------------------------------------------------------------------------------

_wtm_cmd_repair() {
  local key="$1" rel find merge pblobs p1 p2 rest n out dups
  _wt_need_git
  WT_KEY="$key"
  _wt_here_file WT_FILE "$key"
  [ -n "$WT_FILE" ] || refuse "task merge --repair: this checkout has no copy of $key to repair (task attach --task $key brings one). Nothing was written."
  rel="$(_wt_rel "$key")"
  wiki_budgets_load; wiki_rt; _wt_clock
  find=""
  if [ -n "$WIKI_TOP_REL" ] && wiki_git rev-parse -q --verify HEAD^{commit} > /dev/null; then
    _wtm_scan_run range HEAD
    find="$(LC_ALL=C awk -F '\t' -v k="$key" '$3 == k { print; exit }' "$RT/v.find")"
  fi
  _wt_lock "$key"
  _wt_begin_write
  _wtm_maxids "$RT/w.0"
  if [ -n "$find" ]; then
    merge="$(printf '%s' "$find" | cut -f2)"
    pblobs="$(LC_ALL=C awk -F '\t' -v m="$merge" -v k="$key" '$1 == m && $2 == k { print $4; exit }' "$RT/v.par")"
    set -- $pblobs
    [ $# -eq 2 ] || refuse "task merge --repair: the merge $merge has $# parents holding $key; repair it by hand (git show <parent>:$rel). Nothing was written."
    p1="$1"; p2="$2"
    case "$p1$p2" in *0000000000*) refuse "task merge --repair: one parent of $merge has no copy of $key (the record was added or removed there); nothing to merge again: repair it by hand. Nothing was written." ;; esac
    _wiki_frame_blobs "p1$WIKI_TAB$p1$WIKI_NL""p2$WIKI_TAB$p2" > "$RT/p.framed" || internal_error "cannot read the parents' copies of $key"
    LC_ALL=C awk -v d="$RT" '/^@\tref\t/ { f = d "/p." substr($0, 7); printf "" > f; next } /^\|/ { print substr($0, 2) > f }' < "$RT/p.framed" ||
      internal_error "reading the parents' copies failed"
    [ "$(_wt_fm_get "$RT/p.p1" created)" = "$(_wt_fm_get "$RT/p.p2" created)" ] ||
      refuse "task merge --repair: the merge $merge joined two tasks that share the key $key (their created differ); a merge of the two is not what it lost. Restore the other as a task of its own by hand (git show <parent>:$rel). Nothing was written."
    : > "$RT/p.arch"
    if LC_ALL=C grep -q '^- ~~[RDQN][0-9]*~~' "$RT/p.p1" "$RT/p.p2" "$RT/w.0"; then
      _wtm_archives_of "$key" "$RT/p.arch" "$merge^1" "$merge^2"
    fi
    _wt_write_scope "$key" "$RT/w.0"
    _wtm_maxids "$RT/s.framed" "$RT/w.0" "$RT/p.p1" "$RT/p.p2" "$RT/p.arch"
    _wtm_text_ok "merge --repair" "a parent of $merge" "$RT/p.p1" "$RT/w.0"
    _wtm_text_ok "merge --repair" "a parent of $merge" "$RT/p.p2" "$RT/w.0"
    WTM_NAME_A="the first parent of $merge" WTM_NAME_B="the second parent of $merge" _wtm_merge "$RT/p.p1" "$RT/p.p2" "$RT/p.m1" "$RT/p.arch"
    WTM_NAME_A="this checkout's copy" WTM_NAME_B="the merge of $merge's parents" _wtm_merge "$RT/w.0" "$RT/p.m1" "$RT/m.out" "$RT/p.arch"
    if cmp -s -- "$RT/m.out" "$RT/w.0"; then
      echo "task merge --repair: $rel holds everything $merge lost already; nothing to repair"
      _wtm_report "$WTM_REPORT_F" "$WTM_LOCAL_SIDE"
      return 0
    fi
    _wtm_put_record "$RT/m.out"
    echo "task merge --repair: merged the two parents of $merge again (it lost $(printf '%s' "$find" | cut -f4)) and joined the result with $rel:"
    _wtm_report "$WTM_REPORT_F" "$WTM_LOCAL_SIDE"
  else
    dups="$(LC_ALL=C awk '/^## / { s = $0; next } match($0, /^- (~~)?[RDQN][0-9]+([ ~]|$)/) { t = substr($0, RSTART, RLENGTH); sub(/^- (~~)?/, "", t); sub(/[ ~]$/, "", t)
      l = substr(t, 1, 1); if ((l == "R" && s == "## Task Ground Rules") || (l == "D" && s == "## Task Decisions") || (l == "Q" && s == "## Open Questions") || (l == "N" && s == "## Agent Notes")) if (c[t]++ == 1) o = o (o == "" ? "" : ", ") t }
      END { print o }' "$RT/w.0")"
    if [ -z "$dups" ]; then
      echo "task merge --repair: no merge in this branch's history lost an entry of $key, and $rel holds no ID twice; nothing to repair"
      return 0
    fi
    _wt_write_scope "$key" "$RT/w.0"
    : > "$RT/p.arch"
    if LC_ALL=C grep -q '^- ~~[RDQN][0-9]*~~' "$RT/w.0"; then _wtm_archives_of "$key" "$RT/p.arch"; fi
    _wtm_maxids "$RT/s.framed" "$RT/w.0" "$RT/p.arch"
    WTM_NAME_A="this checkout's copy" _wtm_merge "$RT/w.0" "" "$RT/m.out" "$RT/p.arch"
    _wtm_put_record "$RT/m.out"
    echo "task merge --repair: $dups appeared more than once in $rel; now one line each (one entry: struck when any line was, the user's when any was, the most promoted home; different entries under one ID renumbered):"
    _wtm_report "$WTM_REPORT_F" N
  fi
  echo "memory commit:"
  _wtm_commit_line "docs(memory): repair $key" "$rel"
  _wt_budget_report "$WT_FILE"
  return 0
}

# --- compact -------------------------------------------------------------------------------------

_wtm_cmd_compact() {
  local key="$1" rel n afile arel afull moved cut size0 size1 dups f c l
  _wt_need_git
  WT_KEY="$key"
  _wt_here_file WT_FILE "$key"
  [ -n "$WT_FILE" ] || refuse "task compact: this checkout has no copy of $key (task attach --task $key brings one). Nothing was written."
  rel="$(_wt_rel "$key")"
  wiki_budgets_load; wiki_rt; _wt_clock
  cut="$(_wt_days_ago 7)"
  _wt_lock "$key"
  _wt_begin_write
  dups="$(LC_ALL=C awk '/^## / { s = $0; next } match($0, /^- (~~)?[RDQN][0-9]+([ ~]|$)/) { t = substr($0, RSTART, RLENGTH); sub(/^- (~~)?/, "", t); sub(/[ ~]$/, "", t)
      l = substr(t, 1, 1); if ((l == "R" && s == "## Task Ground Rules") || (l == "D" && s == "## Task Decisions") || (l == "Q" && s == "## Open Questions") || (l == "N" && s == "## Agent Notes")) if (c[t]++ == 1) o = o (o == "" ? "" : ", ") t }
      END { print o }' "$RT/w.0")"
  [ -z "$dups" ] || refuse "task compact: $dups appear more than once in $rel; run task merge --repair $key first. Nothing was written."
  # the archive's number: one more than any archive of this key here or named by a stub in any copy
  _wt_write_scope "$key" "$RT/w.0"
  n="$( { for f in "$(_wtm_arch_dir)/$key"-*.md; do [ -e "$f" ] && printf '%s\n' "${f##*/}"; done
          LC_ALL=C awk '{ s = $0; sub(/^\|/, "", s) } s ~ /^- ~~[RDQN][0-9]+~~ / { sub(/^.* archive\/tasks\//, "", s); print s }' "$RT/s.framed" "$RT/w.0"; } |
        LC_ALL=C awk -v k="$key" 'substr($0, 1, length(k) + 1) == k "-" { t = substr($0, length(k) + 2); if (t ~ /^[0-9]+\.md$/) { t += 0; if (t > m) m = t } } END { print m + 1 }')"
  afile="$key-$n.md"; arel="$(_wtm_arch_rel "$afile")"
  # what moves (header), and the record with its stubs
  : > "$RT/c.rec"; : > "$RT/c.mov"
  WTM_CUT="$cut" WTM_STUB=" $_WT_ARROW archive/tasks/$afile" WTM_REC="$RT/c.rec" WTM_MOV="$RT/c.mov" \
    LC_ALL=C awk "$_WT_AWK_U8$_WT_AWK_SAN$_WIKI_AWK_CUT$_WT_AWK_ENT"'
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
        if (s ~ /^## /) { sec = s }
        if (!(i in MOVE)) { print s > ENVIRON["WTM_REC"]; continue }
        print MOVE[i] "\t" s > ENVIRON["WTM_MOV"]
        if (MOVE[i] != "S") print "- ~~" idof(s) "~~" stub > ENVIRON["WTM_REC"] }
    }' < "$RT/w.0" || internal_error "choosing what to move failed"
  moved="$(LC_ALL=C awk 'END { print NR }' "$RT/c.mov")"
  if [ "$moved" -eq 0 ]; then
    echo "task compact: nothing to move in $rel (no entry struck before $cut, at most 10 Sessions lines)"
    return 0
  fi
  # the archive: a new file, its sections in the record's order, each moved line verbatim
  WTM_KEY="$key" WTM_N="$n" WTM_NOW="$WT_NOW" WTM_RELP="$rel" WTM_AF="archive/tasks/$afile" LC_ALL=C awk -F '\t' '
    { c = $1; s = substr($0, length(c) + 2); L[c, ++n_[c]] = s }
    END { print "---"; print "type: task-archive"; print "task: " ENVIRON["WTM_KEY"]; print "archive: " ENVIRON["WTM_N"]
      print "archived: " ENVIRON["WTM_NOW"]; print "record: " ENVIRON["WTM_RELP"]; print "---"; print ""
      print "# Task archive \342\200\224 " ENVIRON["WTM_KEY"] " (" ENVIRON["WTM_N"] ")"; print ""
      print "Moved out of " ENVIRON["WTM_RELP"] " by task compact, verbatim. Each entry left a stub there, in its place: - ~~<ID>~~ \342\206\222 " ENVIRON["WTM_AF"]
      split("R D Q N S", o, " "); h["R"] = "## Task Ground Rules"; h["D"] = "## Task Decisions"; h["Q"] = "## Open Questions"; h["N"] = "## Agent Notes"; h["S"] = "## Sessions"
      for (k = 1; k <= 5; k++) { c = o[k]; if (!(n_[c] + 0)) continue; print ""; print h[c]; print ""; for (i = 1; i <= n_[c]; i++) print L[c, i] } }' < "$RT/c.mov" > "$RT/c.arc" ||
    internal_error "building the archive failed"
  _wtm_text_ok compact "this checkout" "$RT/c.arc" "$RT/w.0"
  # every moved line is in the archive, and every moved entry has its stub in the record
  LC_ALL=C awk -F '\t' 'FILENAME == ARGV[1] { a[$0] = 1; next } FILENAME == ARGV[2] { r[$0] = 1; next }
    { s = substr($0, length($1) + 2); if (!(s in a)) { print "not archived: " s; bad = 1 }
      if ($1 != "S") { id = s; sub(/^- ~~/, "", id); sub(/[ ~].*$/, "", id); found = 0; for (x in r) if (index(x, "- ~~" id "~~ ") == 1) found = 1; if (!found) { print "no stub: " id; bad = 1 } } }
    END { exit bad }' "$(_wtm_abs "$RT/c.arc")" "$(_wtm_abs "$RT/c.rec")" "$(_wtm_abs "$RT/c.mov")" > "$RT/c.chk" ||
    internal_error "task compact would lose lines ($(head -3 "$RT/c.chk" | tr '\n' ' ')); nothing was written"
  # the archive first (never over an existing file), read back; the record next, R1-19's write
  afull="$(_wtm_arch_dir)/$afile"
  if _wiki_abs "$WIKI_REL"; then _wt_no_links "$WIKI_DIR" "archive/tasks/$afile"; else _wt_no_links "$WIKI_ROOT" "$WIKI_REL/archive/tasks/$afile"; fi
  [ ! -e "$afull" ] && [ ! -L "$afull" ] || refuse "task compact: $(wiki_safe "$arel") exists already; nothing was written"
  mkdir -p -- "$(_wtm_arch_dir)" || internal_error "cannot create $(wiki_safe "$(_wtm_arch_dir)")"
  WTM_ARCHIVE_NEW=""
  trap '_wtm_compact_exit' EXIT
  _wiki_write_tmp "$afull" < "$RT/c.arc" || internal_error "writing $(wiki_safe "$arel") failed"
  [ ! -e "$afull" ] || { _wt_tmp_drop; refuse "task compact: $(wiki_safe "$arel") appeared meanwhile; nothing was written"; }
  _wiki_rename_tmp "$afull" || internal_error "writing $(wiki_safe "$arel") failed"
  WTM_ARCHIVE_NEW="$afull"
  set --
  while IFS= read -r l; do [ -n "$l" ] && set -- "$@" "$l"; done < "$RT/c.arc"
  wiki_reread_check "$afull" "$@" || internal_error "$(wiki_safe "$arel") was written, but reading it back misses a line (above)"
  size0="$(wc -c < "$RT/w.0" | tr -d ' ')"
  _wt_step _wtm_x_put "$RT/c.rec"
  while IFS="$WIKI_TAB" read -r c l; do _wt_allow "$l"; done < "$RT/c.mov"
  LC_ALL=C grep '^- ~~[RDQN][0-9]*~~ ' "$RT/c.rec" > "$RT/c.stubs"
  while IFS= read -r l; do _wt_check "$l"; done < "$RT/c.stubs"
  _wt_finish
  WTM_ARCHIVE_NEW=""
  trap '_wt_on_exit' EXIT
  size1="$(strip_cr "$WT_FILE" | wc -c | tr -d ' ')"
  echo "task compact: moved $(LC_ALL=C awk -F '\t' '$1 != "S" { n++ } END { print n + 0 }' "$RT/c.mov") struck entries ($(LC_ALL=C awk -F '\t' '$1 != "S" { s = substr($0, 3); sub(/^- ~~/, "", s); sub(/[ ~].*$/, "", s); o = o (o == "" ? "" : ", ") s } END { print (o == "" ? "none" : o) }' "$RT/c.mov")) and $(LC_ALL=C awk -F '\t' '$1 == "S" { n++ } END { print n + 0 }' "$RT/c.mov") Sessions lines from $rel to $arel, verbatim; each entry left a stub ($size0 B -> $size1 B)"
  echo "memory commit:"
  _wtm_commit_line "docs(memory): compact $key" "$rel" "$arel"
  _wt_budget_report "$WT_FILE"
  return 0
}
_wtm_compact_exit() {  # the EXIT trap while the archive is written and the record is not: the archive goes
  local rc=$?
  [ -n "${WTM_ARCHIVE_NEW:-}" ] && rm -f -- "$WTM_ARCHIVE_NEW"
  WTM_ARCHIVE_NEW=""
  (exit "$rc"); _wt_on_exit
}

# --- Entry point ---------------------------------------------------------------------------------

wiki_task_merge_main() {
  local cmd="$1" a key="" from="" resolve=false repair="" end=false pos=() i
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
      -*) if [ "$cmd" = verify-merge ]; then usage_error "task verify-merge: takes revisions only (a range such as ORIG_HEAD..HEAD, or commits)"; fi
          usage_error "task $cmd: an unknown option" ;;
      *) pos[${#pos[@]}]="$a" ;;
    esac
  done
  case "$cmd" in
    verify-merge)
      [ -z "$key" ] || usage_error "task verify-merge: --task does not apply (it checks every record a merge touched)"
      _wtm_cmd_verify ${pos[@]+"${pos[@]}"}; return $? ;;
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
