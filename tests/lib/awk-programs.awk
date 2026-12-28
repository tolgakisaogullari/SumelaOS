# awk-programs.awk: every awk program the shell files assemble, as assembled, checked for names that
# one awk takes and another does not. Used by t_awk_portable of tests/test_wiki_lint.sh.
#
#   LC_ALL=C awk -f tests/lib/awk-programs.awk <shell file>...
#
# It reads the files as text and runs nothing. A program is the first word after "awk" and its options
# (or after _wdg_awk, the digest's wrapper): the quoted pieces joined, each $NAME of an awk constant
# (NAME='...' at the start of a line, "AWK" in the name) replaced by its text (as is $(<name>_awklib), a
# function that prints a here-document up to AWK), any other expansion by 0.
#
# One line per finding, "<file>:<line>: <what>"; then "programs <n>", and with -v consts=1 one line
# "constant <NAME> <number of programs that hold it>" for each constant. A finding is:
#   - a variable, a parameter or a -v name that is a function of the same program (mawk stops on it, or
#     reads the call as something else); a function or a parameter given twice
#   - a variable, parameter or function named as one of gawk's own variables (gawk writes them itself:
#     getline sets RT) or as a function or keyword only gawk has
#   - a call of a function that is neither in the program nor in POSIX (fflush apart)
#   - a word where the program should be that is no literal ("$prog")
function words(s, A,   n, i, a) { n = split(s, a, " "); for (i = 1; i <= n; i++) A[a[i]] = 1 }
function say(what) { if (!((SITE, what) in SAID)) { SAID[SITE, what] = 1; print SITE ": " what } }

# --- the shell side: a word from (LN, CO) on; sets WD, LN, CO; WQ is 1 when a piece of it was quoted
function rest() { return substr(T[LN], CO) }
function nextline() { LN++; CO = 1; return LN <= NT }
function blanks(   s) { while (LN <= NT) { s = rest(); if (match(s, /^[ \t]+/)) { CO += RLENGTH; s = rest() }; if (s == "\\") { nextline(); continue }; return } }
function squote(   s, i, o) { o = ""
  while (LN <= NT) { s = rest(); i = index(s, "\047"); if (i) { CO += i; return o substr(s, 1, i - 1) }; o = o s "\n"; nextline() }
  return o }
# subst(): after "$(": to its ")", quotes and nested ones included
function subst(   s, c, d) { d = 1
  while (LN <= NT) { s = rest()
    if (!match(s, /[()"\047\\]/)) { nextline(); continue }
    c = substr(s, RSTART, 1); CO += RSTART
    if (c == "\\") CO++; else if (c == "\047") squote(); else if (c == "\"") dquote(); else if (c == "(") d++; else if (!--d) return } }
# expand(): after "$": the text it stands for
function expand(   s, n) { s = rest()
  if (match(s, /^\([a-z_]*awklib\)/)) { CO += RLENGTH; return CONST[substr(s, 2, RLENGTH - 2)] }
  if (substr(s, 1, 1) == "(") { CO++; subst(); return "0" }
  if (substr(s, 1, 1) == "{") { n = index(s, "}"); CO += n; n = substr(s, 2, n - 2) }
  else if (match(s, /^([A-Za-z_][A-Za-z0-9_]*|[0-9@#?*!$-])/)) { n = substr(s, 1, RLENGTH); CO += RLENGTH }
  else return "$"
  if (n in CONST) { USED[n] = 1; return CONST[n] }
  OPEN = OPEN " " n
  return (n == "prog") ? "\003" : "0" }
function dquote(   s, c, o) { o = ""
  while (LN <= NT) { s = rest()
    if (!match(s, /["$\\`]/)) { o = o s "\n"; nextline(); continue }
    o = o substr(s, 1, RSTART - 1); c = substr(s, RSTART, 1); CO += RSTART
    if (c == "\"") return o
    if (c == "$") { o = o expand(); continue }
    if (c == "\\") { s = substr(rest(), 1, 1); CO++; if (rest() == "" && s == "") { nextline(); continue }; o = o (index("\"$\\`", s) ? "" : "\\") s; continue }
    o = o c }
  return o }
function word(   s, c) { WD = ""; WQ = 0; blanks()
  while (LN <= NT) { s = rest(); if (s == "") return
    c = substr(s, 1, 1)
    if (index(" \t;|&()<>", c)) return
    CO++
    if (c == "\047") { WQ = 1; WD = WD squote() } else if (c == "\"") { WQ = 1; WD = WD dquote() }
    else if (c == "$") WD = WD expand()
    else if (c == "\\") { WD = WD substr(rest(), 1, 1); CO++ }
    else WD = WD c } }

# program(): after the command's name: its options, then the program into WD; OPTV, the -v names
function program(   v) { OPTV = ""; OPEN = ""
  while (1) { word()
    if (WD == "" && !WQ) return 0
    if (WD == "-v" || WD == "-F") { v = (WD == "-v"); word() } else if (WD ~ /^-v./) { v = 1; WD = substr(WD, 3) } else if (WD ~ /^-[F]./) continue; else if (WD == "--") continue
    else return WQ
    if (v) { sub(/=.*$/, "", WD); if (WD != "BINMODE") OPTV = OPTV " " WD } } }

# --- the awk side
# clean(s): a line of a program without its strings, regular expressions and comment
function clean(s,   o, c, p) { o = ""
  while (match(s, /["\/#]/)) {
    c = substr(s, RSTART, 1); o = o substr(s, 1, RSTART - 1); s = substr(s, RSTART + 1)
    if (c == "#") return o
    if (c == "\"") { while (match(s, /["\\]/)) { if (substr(s, RSTART, 1) == "\\") { s = substr(s, RSTART + 2); continue }; s = substr(s, RSTART + 1); break }; o = o "\"\""; continue }
    p = o; sub(/[ \t]+$/, "", p)
    if (p != "" && p !~ /[(,~!{};&|=?:]$/ && p !~ /(^|[^A-Za-z0-9_])(return|print|in)$/) { o = o "/"; continue }
    while (match(s, /[\/\\\[]/)) { c = substr(s, RSTART, 1)
      if (c == "\\") { s = substr(s, RSTART + 2); continue }
      s = substr(s, RSTART + 1); if (c == "/") break
      sub(/^\^?\]?/, "", s); while (match(s, /[]\\]|\[:/)) { if (substr(s, RSTART, 2) == "[:") { s = substr(s, RSTART + 2); s = substr(s, index(s, ":]") + 2); continue }
        if (substr(s, RSTART, 1) == "\\") { s = substr(s, RSTART + 2); continue }; s = substr(s, RSTART + 1); break } }
    o = o "\"\"" }
  return o s }
# names(s): the marks of a cleaned line: "f<name>" a function defined, "p<name>" its parameters, "c<name>" a
# call, "v<name>" any other name
function names(s,   o, b, w, a, n, i, P) { o = ""
  while (match(s, /[A-Za-z_][A-Za-z0-9_]*/)) { b = substr(s, RSTART - 1, 1); w = substr(s, RSTART, RLENGTH); s = substr(s, RSTART + RLENGTH)
    if (RSTART > 1 && b ~ /[0-9]/) continue
    if (w == "func") { o = o " v" w; continue }
    if (w == "function" && match(s, /^[ \t]+[A-Za-z_][A-Za-z0-9_]*[ \t]*\([^)]*\)/)) { a = substr(s, 1, RLENGTH); s = substr(s, RLENGTH + 1)
      w = a; sub(/^[ \t]+/, "", w); sub(/[ \t]*\(.*$/, "", w); o = o " f" w
      sub(/^[^(]*\(/, "", a); sub(/\)$/, "", a); n = split(a, P, /[ \t,]+/); for (i = 1; i <= n; i++) if (P[i] != "") o = o " p" P[i]; continue }
    if (w in KEYW) continue
    o = o ((s ~ /^\(/) ? " c" : (s ~ /^[ \t]+\(/ && (w in POSIX)) ? " c" : " v") w }
  return o }
function check(text, optv,   n, i, k, L, m, M, F, V, C, P, fn, t, x) {
  split("", F); split("", V); split("", C)
  n = split(text, L, "\n")
  for (i = 1; i <= n; i++) {
    if (!(L[i] in NAMES)) NAMES[L[i]] = names(clean(L[i]))
    k = split(NAMES[L[i]], M, " ")
    for (m = 1; m <= k; m++) { t = substr(M[m], 1, 1); x = substr(M[m], 2)
      if (t == "f") { if (x in F) say("the function " x " is defined twice"); F[x] = 1; fn = x; split("", P); if (x in GAWK) say("the function " x " has a name of gawk") }
      else if (t == "p") { if (x in P) say("the function " fn " has the parameter " x " twice"); P[x] = 1; if (!(x in V)) V[x] = fn "()" }
      else if (t == "c") C[x] = 1
      else if (!(x in V)) V[x] = "the program" } }
  k = split(optv, M, " "); for (m = 1; m <= k; m++) if (!(M[m] in V)) V[M[m]] = "-v"
  for (x in V) { if (x in F) say("the name " x " of " V[x] " is a function of the program too"); if (x in GAWK) say("the name " x " of " V[x] " is one of gawk") }
  for (x in C) if (!(x in F) && !(x in POSIX)) say("the function " x " is called but is not defined") }

BEGIN {
  words("BEGIN END if else while for in do break continue next exit return delete getline print printf function NR NF FNR FS OFS ORS RS SUBSEP RSTART RLENGTH FILENAME ENVIRON ARGC ARGV CONVFMT OFMT", KEYW)
  words("atan2 cos exp int log rand sin sqrt srand gsub index length match split sprintf sub substr tolower toupper close system fflush getline print printf if while for return exit in delete", POSIX)
  words("RT FPAT FIELDWIDTHS IGNORECASE ERRNO PROCINFO SYMTAB FUNCTAB LINT TEXTDOMAIN ARGIND BINMODE func nextfile BEGINFILE ENDFILE switch case default and or xor compl lshift rshift strtonum gensub asort asorti systime strftime mktime isarray typeof patsplit mkbool dcgettext dcngettext bindtextdomain", GAWK) }
FNR == 1 { FILE[++NFILE] = FILENAME; FROM[NFILE] = NT + 1; T[++NT] = "" }        # an unclosed quote stays in its file as far as it can
{ T[++NT] = $0 }
END {
  FROM[NFILE + 1] = NT + 1
  for (i = 1; i <= NT; i++) if (match(T[i], /^_?[A-Z_]*AWK[A-Z0-9_]*=/)) { nm = substr(T[i], 1, RLENGTH - 1); LN = i; CO = RLENGTH + 1; word(); CONST[nm] = WD; ORD[++NC] = nm }
    else if (match(T[i], /^[a-z_]*awklib\(\) *\{/)) { nm = T[i]; sub(/\(.*$/, "", nm); for (j = i + 2; j <= NT && T[j] != "AWK"; j++) CONST[nm] = CONST[nm] T[j] "\n" }
  # the wrapper first: its program, with \003 where the caller s goes
  for (pass = 1; pass <= 2; pass++) for (f = 1; f <= NFILE; f++) for (i = FROM[f] + 1; i < FROM[f + 1]; i++) {
    if (!index(T[i], "awk") || T[i] ~ /^[ \t]*#/) continue
    at = 1
    while (match(substr(T[i], at), /(^|[ \t;|(!`])(_wdg_)?awk[ \t]/)) { st = at + RSTART - 1; at = st + RLENGTH - 1; wr = index(substr(T[i], st, RLENGTH), "_wdg_awk")
      split("", USED); LN = i; CO = at; ok = program(); SITE = FILE[f] ":" (i - FROM[f])
      if (pass == 1) { if (!wr && ok && index(WD, "\003")) { WRAP = WD; for (u in USED) WUSED[u] = 1 }; continue }
      if (!wr && index(WD, "\003")) continue
      if (!ok || WD !~ /[{}\/=]|^[a-z]+$/) { if (OPEN != "" && (LN == i || ok)) say("the program is not a literal:" OPEN); continue }
      if (wr) { j = index(WRAP, "\003"); if (!j) { say("the wrapper s program was not found"); continue }; WD = substr(WRAP, 1, j - 1) WD substr(WRAP, j + 1); for (u in WUSED) USED[u] = 1 }
      NPROG++; for (u in USED) HOLD[u]++
      if (dump != "") { fn_ = dump "/" NPROG ".awk"; printf "%s", WD > fn_; close(fn_); print NPROG "\t" SITE > (dump "/sites") }
      check(WD, OPTV) } }
  print "programs " NPROG + 0
  if (consts != "") for (i = 1; i <= NC; i++) print "constant " ORD[i] " " HOLD[ORD[i]] + 0 }
