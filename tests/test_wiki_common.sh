#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# tests/test_wiki_common.sh - the sumela-wiki skeleton (R1-16): the dispatcher, lib/wiki-common.sh,
# the eol subcommand, the fold table and the two fixture builders. Twin suite:
# tests/test_wiki_common.ps1 (the PowerShell twins, the byte-for-byte cut parity, Git Bash
# location, the tr-TR culture).
#
#   t_utf8_cut_never_splits                   every cut point over ö, ş, İ, € and an emoji
#   t_cap_section_marker_within_cap           every cap; whole lines, then the marker, within the cap
#   t_budgets_from_tsv_and_local_override     the table's wiki rows; .sumela/context-budgets.local.tsv
#   t_non_overridable_rows_refuse_override    the digest and current state keep their value, with a notice
#   t_unknown_subcommand_exit2                usage errors exit 2 and print nothing on stdout
#   t_dispatch_contract                       module per subcommand, arguments, exit code, anchoring;
#                                             a subcommand not built yet exits 3, a missing one 1
#   t_anchor_and_paths                        -C, the nearest .sumela/, WIKI_PATH, SUMELA_SUMMARIES_DIR
#   t_anchor_work_tree_links_and_paths        the walk stays in its work tree; WIKI_TOP, WIKI_TOP_REL;
#                                             links, backslashes, CDPATH [R1-16 review]
#   t_write_temp_files                        exclusive temporary files, links never followed, TERM
#   t_state_mkdir_refuses_links               wiki_state_mkdir: .sumela, .sumela/.wiki or its .gitignore
#                                             a link: refused, nothing written; the .gitignore "*"
#                                             written through a temporary file [R1-20 review]
#   t_reader_edge_inputs                      k=v.md operands, BOMs, UTF-16, 0x01, devices, cap_section speed
#   t_dispatcher_argv_file_and_unexpected_exit  --argv-file; bash stopping still ends with one line
#   t_crlf_input_lf_output                    strip_cr, write_lf [RU-C3]
#   t_write_verified_fails_on_missing_heading wiki_write_checked, the re-read check [RU-C3]
#   t_eol_check_and_recheckout_refuses_dirty_wiki
#   t_fold_table_well_formed                  fold-latin.tsv
#   t_wiki_fixture_shape                      tests/lib/wiki-fixture.sh
#   t_scale_fixture_shape                     tests/lib/wiki-scale-fixture.sh [RU-I12]
#
# Every case builds its own throwaway repositories under one temporary directory; the state base
# is redirected into it. The CI "windows" job also runs this suite under Git Bash with
# core.autocrlf=true (tests/run-gitbash-fixtures.sh).
#
# Run from anywhere:  bash tests/test_wiki_common.sh
# Exit 0 = all assertions passed, 1 = a failure (printed above).
# -----------------------------------------------------------------------------
set -uo pipefail
unset CDPATH    # a CDPATH match makes `cd` print the directory, which $(cd … && pwd) would capture

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
TOOL_DIR="$REPO_ROOT/.sumela/skills/using-second-brain/scripts"
TOOL="$TOOL_DIR/sumela-wiki.sh"
TSV="$REPO_ROOT/scripts/lib/sumela-context-budgets.tsv"
for f in "$TOOL" "$TOOL_DIR/lib/wiki-common.sh" "$TOOL_DIR/lib/wiki-eol.sh" "$TOOL_DIR/fold-latin.tsv"; do
  [ -f "$f" ] || { echo "FAIL: $f missing"; exit 1; }
done
# shellcheck source=lib/wiki-scale-fixture.sh
. "$REPO_ROOT/tests/lib/wiki-scale-fixture.sh"       # also sources wiki-fixture.sh
# shellcheck source=../scripts/lib/sumela-state.sh
. "$REPO_ROOT/scripts/lib/sumela-state.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/wiki-common.XXXXXX")" && [ -n "$WORK" ] && [ -d "$WORK" ] || { echo "FAIL: cannot create a temporary directory (mktemp -d)" >&2; exit 1; }
trap 'rm -rf "$WORK"' EXIT
WORK="$(cd "$WORK" && pwd -P)" && [ -n "$WORK" ] || { echo "FAIL: cannot enter the temporary directory" >&2; exit 1; }
mkdir -p "$WORK/tmp"
export TMPDIR="$WORK/tmp"
# Before the first git call: the repositories here see the caller's global core.autocrlf and
# nothing else of the global config (tests/lib/wiki-fixture.sh).
CALLER_AUTOCRLF="$(git config --global --get core.autocrlf)" || CALLER_AUTOCRLF=""
wf_hermetic_git "$WORK" || { echo "FAIL: wf_hermetic_git"; exit 1; }

PASS=0 FAIL=0
ok()   { echo "  PASS  $1"; PASS=$((PASS + 1)); }
bad()  { echo "  FAIL  $1"; FAIL=$((FAIL + 1)); }
skip() { echo "  SKIP  $1"; }
gp() { if [ "$ON_WINDOWS" = true ]; then cygpath -m "$1"; else printf '%s' "$1"; fi; }      # as the tool and git spell a path
same() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (expected '$2', got '$3')"; fi; }
has()  { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1 (wanted '$3' in '$2')" ;; esac; }
hasnt() { case "$2" in *"$3"*) bad "$1 ('$3' found in '$2')" ;; *) ok "$1" ;; esac; }

case "$(uname -s 2>/dev/null)" in MINGW*|MSYS*|CYGWIN*) ON_WINDOWS=true ;; *) ON_WINDOWS=false ;; esac
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_PREFIX WIKI_PATH SUMELA_SUMMARIES_DIR GIT_LITERAL_PATHSPECS
export XDG_STATE_HOME="$WORK/state"
if [ "$ON_WINDOWS" = true ]; then
  mkdir -p "$WORK/localappdata"; LOCALAPPDATA="$(cygpath -w "$WORK/localappdata")"; export LOCALAPPDATA
fi

# lib <dir> <command>...: runs <command> in a subshell in <dir> with lib/wiki-common.sh loaded
# and anchored there, as the dispatcher sets it up. An exit inside ends only the subshell.
lib() {
  local d="$1"; shift
  ( cd "$d" || exit 99
    WIKI_TOOL_DIR="$TOOL_DIR" WIKI_TOOL_ROOT="$REPO_ROOT" WIKI_TOOL="$TOOL" WIKI_SUB=test
    # shellcheck source=../.sumela/skills/using-second-brain/scripts/lib/wiki-common.sh
    . "$TOOL_DIR/lib/wiki-common.sh"
    wiki_anchor ""
    wiki_rt
    "$@" )
}
pb() { local v; wiki_budget v "$1" "$2" "${3:-bytes}"; printf '%s\n' "$v"; }   # print one budget
bytes() { LC_ALL=C wc -c < "$1" | tr -d ' '; }
# utf8_valid <file>: 0 when the file is well-formed UTF-8 (structure: leads and continuations)
utf8_valid() {
  LC_ALL=C awk 'BEGIN { RS = "\001" } { s = s $0 } END {
    n = length(s); i = 1
    while (i <= n) {
      c = substr(s, i, 1)
      if (c < "\200") { i++; continue }
      if (c >= "\302" && c <= "\337") need = 1
      else if (c >= "\340" && c <= "\357") need = 2
      else if (c >= "\360" && c <= "\364") need = 3
      else exit 1
      for (j = 1; j <= need; j++) { d = substr(s, i + j, 1); if (d == "" || d < "\200" || d > "\277") exit 1 }
      i += need + 1
    }
    exit 0 }' "$1"
}
mkinstall() {  # <dir>: a git repository holding .sumela/ and a wiki directory, one commit
  mkdir -p "$1/.sumela" "$1/docs/second-brain/wiki" && git init -q -b main "$1" &&
    git -C "$1" config user.email fixture@example.com && git -C "$1" config user.name Fixture &&
    git -C "$1" config commit.gpgsign false && mkdir -p "$1/.git/fx-no-hooks" &&
    git -C "$1" config core.hooksPath "$1/.git/fx-no-hooks" &&
    printf '0.20.0\n' > "$1/.sumela/VERSION" && printf '# Log\n' > "$1/docs/second-brain/wiki/_LOG.md" &&
    git -C "$1" add -A && git -C "$1" commit -qm init
}
snap() {  # <dir>: a checksum of every file under <dir> but .git, one line each
  ( cd "$1" && find . -path ./.git -prune -o -type f -exec cksum {} + | LC_ALL=C sort )
}
crs() { LC_ALL=C tr -cd '\r' < "$1" | wc -c | tr -d ' '; }
P="$WORK/plain"; mkdir -p "$P/.sumela"     # an install for the library calls that need no repository

# ---------------------------------------------------------------------------------------------
echo "== t_suites_check_mktemp"
# A suite that arms `trap 'rm -rf "$WORK"' EXIT` after an unchecked WORK="$(mktemp -d)" deletes
# its working directory when mktemp fails: WORK is empty, `cd ""` stays put and `pwd -P` names
# the current directory (from the repository root, the checkout). Every mktemp assignment in a
# suite or a fixture builder handles the failure on its own line.
# Quoted or not, $( ) or backticks: x="$(mktemp …)", x=$(mktemp …), x=`mktemp …`.
r="$(cd "$REPO_ROOT" && LC_ALL=C grep -nE '^[^#]*="?(\$\(|`)[[:space:]]*mktemp' tests/*.sh tests/lib/*.sh tests/eval/*.sh tests/eval/*/*.sh 2>/dev/null | LC_ALL=C grep -v '||')"
same "every mktemp assignment under tests/ checks its result before anything uses it" "" "$r"

# ---------------------------------------------------------------------------------------------
echo "== t_utf8_cut_never_splits"
S="$WORK/u.txt"
printf 'aö€😀İş\nxğ' > "$S"                     # a(1) ö(2) €(3) emoji(4) İ(2) ş(2) LF(1) x(1) ğ(2)
BOUNDS="0 1 3 6 10 12 14 15 16 18"
LEN="$(bytes "$S")"
same "the test string is 18 bytes" 18 "$LEN"
cut_bad=""
max=0
while [ "$max" -le $((LEN + 1)) ]; do
  lib "$P" utf8_cut "$max" < "$S" > "$WORK/u.out"
  want=0; for b in $BOUNDS; do [ "$b" -le "$max" ] && want="$b"; done
  got="$(bytes "$WORK/u.out")"
  if [ "$want" -gt 0 ]; then head -c "$want" "$S" > "$WORK/u.want"; else : > "$WORK/u.want"; fi
  if [ "$got" != "$want" ] || ! cmp -s "$WORK/u.out" "$WORK/u.want" || ! utf8_valid "$WORK/u.out"; then
    cut_bad="$cut_bad $max(got $got B, want $want B)"
  fi
  max=$((max + 1))
done
if [ -z "$cut_bad" ]; then ok "at every cut point 0..$((LEN + 1)): the longest whole-character prefix, valid UTF-8"
else bad "utf8_cut splits or over-cuts at:$cut_bad"; fi
printf 'a\n\n' | lib "$P" utf8_cut 10 > "$WORK/u.nl"
same "trailing newlines are kept (input within the cap)" "$(printf 'a\n\n' | od -An -tx1)" "$(od -An -tx1 < "$WORK/u.nl")"
printf '' | lib "$P" utf8_cut 5 > "$WORK/u.empty"
same "empty input gives empty output" 0 "$(bytes "$WORK/u.empty")"

# ---------------------------------------------------------------------------------------------
echo "== t_cap_section_marker_within_cap"
# cap_all <file> <hint> <dir> <cap>...: cap_section at each cap, into <dir>/<cap> (run under lib)
cap_all() {
  local f="$1" hint="$2" dir="$3" c; shift 3
  mkdir -p "$dir" || return 1
  for c in "$@"; do cap_section "$f" "$c" "$hint" > "$dir/$c"; done
}
# cap_ref <file> <hint> <dir> <cap>...: the contract, written out on its own, into <dir>/<cap>:
# the whole file when it fits; else the most whole lines k that leave room for the marker for
# the other lines, then that marker, cut to the bytes left on a character boundary.
cap_ref() {
  local f="$1" hint="$2" dir="$3"; shift 3
  mkdir -p "$dir" && LC_ALL=C awk -v caps="$*" -v hint="$hint" -v dir="$dir" '
    function mark(c) { return "[cut: +" c " lines \342\200\224 " hint "]\n" }
    function cut(s, lim,   i, c, w, best) {
      if (length(s) <= lim) return s
      best = 0; i = 1
      while (i <= length(s)) {
        c = substr(s, i, 1)
        w = (c < "\200") ? 1 : (c >= "\360") ? 4 : (c >= "\340") ? 3 : 2
        if (i + w - 1 > lim) break
        best = i + w - 1; i += w
      }
      return substr(s, 1, best)
    }
    { L[NR] = $0 }
    END {
      T = NR; S = 0; for (i = 1; i <= T; i++) S += length(L[i]) + 1
      n = split(caps, cs, " ")
      for (q = 1; q <= n; q++) {
        c = cs[q] + 0; out = ""
        if (S <= c) { for (i = 1; i <= T; i++) out = out L[i] "\n" }
        else {
          k = 0; used = 0
          while (k < T && used + length(L[k + 1]) + 1 + length(mark(T - k - 1)) <= c) { used += length(L[k + 1]) + 1; k++ }
          for (i = 1; i <= k; i++) out = out L[i] "\n"
          out = out cut(mark(T - k), c - used)
        }
        f = dir "/" cs[q]; printf "%s", out > f; close(f)
      }
    }' "$f"
}
# capcheck <file> <hint> <cap>...: one line per violation; nothing when every cap passes
capcheck() {
  local f="$1" hint="$2" got="$WORK/cap.got" want="$WORK/cap.want"
  shift 2
  rm -rf "$got" "$want"
  lib "$P" cap_all "$f" "$hint" "$got" "$@" || { echo "cap_section did not run"; return; }
  cap_ref "$f" "$hint" "$want" "$@"
  # Within the cap and valid UTF-8, each output on its own (a file is one record; an empty one
  # is neither long nor invalid).
  LC_ALL=C awk 'BEGIN { RS = "\001" }
    { s = $0; c = FILENAME; sub(/.*\//, "", c)
      if (length(s) > c + 0) print "cap " c ": " length(s) " B printed"
      n = length(s); i = 1
      while (i <= n) {
        ch = substr(s, i, 1)
        if (ch < "\200") { i++; continue }
        if (ch >= "\302" && ch <= "\337") w = 1; else if (ch >= "\340" && ch <= "\357") w = 2
        else if (ch >= "\360" && ch <= "\364") w = 3; else { print "cap " c ": not valid UTF-8"; break }
        for (j = 1; j <= w; j++) { d = substr(s, i + j, 1); if (d == "" || d < "\200" || d > "\277") { print "cap " c ": not valid UTF-8"; i = n + 1; break } }
        i += w + 1
      } }' "$got"/*
  ( cd "$got" && cksum * ) > "$WORK/cap.got.sum"; ( cd "$want" && cksum * ) > "$WORK/cap.want.sum"
  LC_ALL=C awk 'NR == FNR { w[$3] = $1 " " $2; next } w[$3] != $1 " " $2 { print "cap " $3 ": not the contract'"'"'s output (" $2 " B)" }' "$WORK/cap.want.sum" "$WORK/cap.got.sum"
}
seq_caps() { local i="$1" out=""; while [ "$i" -le "$2" ]; do out="$out $i"; i=$((i + 1)); done; printf '%s' "$out"; }
F1="$WORK/cap1.txt"
printf '%s\n' '## State' '- Ödeme — şema' '- İçerik 😀' '- last' > "$F1"
F1B="$(bytes "$F1")"
# shellcheck disable=SC2046
r="$(capcheck "$F1" 'task show --rules' $(seq_caps 0 $((F1B + 3))))"
if [ -z "$r" ]; then ok "four lines, an ASCII hint, every cap 0..$((F1B + 3)): within the cap, valid UTF-8, whole lines then the marker, the whole file once it fits"
else bad "four lines, an ASCII hint:"; printf '%s\n' "$r" | head -8 | sed 's/^/        /'; fi
# shellcheck disable=SC2046
r="$(capcheck "$F1" 'görev — ayrıntı' $(seq_caps 0 40) $((F1B - 1)) "$F1B")"
if [ -z "$r" ]; then ok "a non-ASCII hint: the marker is cut on a character boundary"
else bad "a non-ASCII hint:"; printf '%s\n' "$r" | head -8 | sed 's/^/        /'; fi
F2="$WORK/cap2.txt"
printf '%s\n%s' "$(printf 'a%.0s' $(seq_caps 1 40))" "$(printf 'b%.0s' $(seq_caps 1 50))" > "$F2"   # 40 a, LF, 50 b, no final LF
r="$(capcheck "$F2" h 0 21 22 62 63 64 91 92 93)"
if [ -z "$r" ]; then ok "a last line without a final newline: counted, never dropped without a marker"
else bad "a last line without a final newline:"; printf '%s\n' "$r" | head -8 | sed 's/^/        /'; fi
lib "$P" cap_section "$F2" 63 h > "$WORK/cap2.out"
same "…at a cap with room for the first line and a marker only: the first line, then '+1 lines'" \
  "$(printf 'a%.0s' $(seq_caps 1 40))|[cut: +1 lines — h]|" "$(tr '\n' '|' < "$WORK/cap2.out")"
lib "$P" cap_section "$F2" 92 h > "$WORK/cap2.out"
same "…at its printed size (92 B): whole, its last line ended with LF" "$(cat "$F2")|" "$(cat "$WORK/cap2.out")|"
F3="$WORK/cap3.txt"; : > "$F3"
lib "$P" cap_section "$F3" 10 h > "$WORK/cap3.out"
same "an empty file prints nothing" 0 "$(bytes "$WORK/cap3.out")"
lib "$P" cap_section "$F1" "$F1B" h > "$WORK/cap4.out"
if cmp -s "$F1" "$WORK/cap4.out"; then ok "a file exactly at the cap is printed whole"; else bad "a file exactly at the cap is printed whole"; fi

# ---------------------------------------------------------------------------------------------
echo "== t_budgets_from_tsv_and_local_override"
B="$WORK/budgets"; mkinstall "$B" || bad "the budgets install could not be built"
tsv_rows() { LC_ALL=C awk -F '\t' '{ sub(/\r$/, "") } !/^#/ && $1 ~ /^wiki-/ { print $1 "\t" $2 "\t" $3 "\t" $4 "\t" $5 "\t" $6 }' "$TSV"; }
n_rows=0 row_bad=""
while IFS="$(printf '\t')" read -r kind key b l ml ov; do
  n_rows=$((n_rows + 1))
  got="$(lib "$B" pb "$kind" "$key")/$(lib "$B" pb "$kind" "$key" lines)/$(lib "$B" pb "$kind" "$key" max_line)"
  [ "$got" = "$b/$l/$ml" ] || row_bad="$row_bad $kind:$key($got≠$b/$l/$ml)"
done <<EOF
$(tsv_rows)
EOF
if [ "$n_rows" -gt 0 ] && [ -z "$row_bad" ]; then ok "every wiki row of the table reads back as the table has it ($n_rows rows)"
else bad "wiki rows read back ($n_rows rows):$row_bad"; fi
# The rows the plan names, with the plan's numbers (a KB is 1,000 B).
set -f    # a key can be *
for want in "wiki-output digest 8000 no" "wiki-output digest-branch 2900 no" "wiki-output digest-wip 4000 yes" \
            "wiki-output digest-team 4000 yes" "wiki-output digest-team-section 400 no" "wiki-output catalog 16000 yes" "wiki-output search 4000 yes" \
            "wiki-output entry-list 8000 yes" "wiki-output entry-id 16000 yes" "wiki-page active-project-context.md 3000 no" \
            "wiki-page _INDEX.md 8000 yes" "wiki-record task 12000 yes" "wiki-record rules-in-force 2000 no" \
            "wiki-record rules-in-force-info 1500 yes" "wiki-record focus 600 yes" "wiki-record log-entry 1500 yes" \
            "wiki-page _SEARCH_INDEX.md 24000 yes" "wiki-page _LOG.md 524288 yes" "wiki-page index/* 24000 yes" \
            "wiki-page registers 48000 yes" "wiki-page * 24000 yes"; do
  set -- $want
  got="$(LC_ALL=C awk -F '\t' -v k="$1" -v key="$2" '{ sub(/\r$/, "") } $1 == k && $2 == key { print $3 " " $6 }' "$TSV")"
  same "the table has $1 $2 at $3 B, overridable=$4" "$3 $4" "$got"
done
set +f
same "…and _INDEX.md's lines at most 200 B" 200 "$(lib "$B" pb wiki-page _INDEX.md max_line)"
same "…and search at most 20 lines" 20 "$(lib "$B" pb wiki-output search lines)"
same "no local file: the table's value" 16000 "$(lib "$B" pb wiki-output catalog)"
printf 'wiki-output\tcatalog\t12000\t-\t-\tyes\tsmaller here\r\nwiki-output\tsearch\t3000\t40\t-\tyes\tlines too\r\neager-member\tCLAUDE.md.template\t1\t-\t-\tyes\tnot the tool'"'"'s\r\n' > "$B/.sumela/context-budgets.local.tsv"
same "a local row replaces an overridable row (the local file has CRLF line ends)" 12000 "$(lib "$B" pb wiki-output catalog 2>"$WORK/b.err")"
same "…its lines column too" 40 "$(lib "$B" pb wiki-output search lines 2>/dev/null)"
same "…and prints no notice" "" "$(cat "$WORK/b.err")"
same "a row the local file does not name keeps the table's value" 8000 "$(lib "$B" pb wiki-output entry-list 2>/dev/null)"
printf 'wiki-output\tcatalog\t12k\t-\t-\tyes\tbad\nwiki-output\tsearch\t3000\t-\tyes\tsix columns\nwiki-output\tentry-id\t09000\t-\t-\tyes\tleading zero\n' > "$B/.sumela/context-budgets.local.tsv"
same "a malformed local row is ignored" 16000 "$(lib "$B" pb wiki-output catalog 2>"$WORK/b.err")"
has "…with a notice naming its line" "$(cat "$WORK/b.err")" "sumela-wiki: notice: .sumela/context-budgets.local.tsv line 1 is malformed and was ignored"
has "…a row with six columns too" "$(cat "$WORK/b.err")" "line 2 is malformed"
has "…and a number with a leading zero" "$(cat "$WORK/b.err")" "line 3 is malformed"
lib "$P" pb wiki-output no-such-row > "$WORK/b.out" 2>"$WORK/b.err"; rc=$?
same "a row missing from the table is an internal error (exit 1)" 1 "$rc"
same "…one line: sumela-wiki: <sub> failed to run (<reason>)" "sumela-wiki: test failed to run (no budget wiki-output no-such-row in $REPO_ROOT/scripts/lib/sumela-context-budgets.tsv)" "$(cat "$WORK/b.err")"

# ---------------------------------------------------------------------------------------------
echo "== t_non_overridable_rows_refuse_override"
got="$(LC_ALL=C awk -F '\t' '{ sub(/\r$/, "") } !/^#/ && $1 ~ /^wiki-/ && $6 == "no" { printf "%s:%s ", $1, $2 }' "$TSV")"
same "the rows that cannot be overridden: the digest, its sections 3 and 6, current state, the rules in force" \
  "wiki-output:digest wiki-output:digest-branch wiki-output:digest-team-section wiki-page:active-project-context.md wiki-record:rules-in-force " "$got"
printf 'wiki-output\tdigest\t9000\t-\t-\tyes\tmore room\nwiki-page\tactive-project-context.md\t5000\t-\t-\tno\tbigger page\nwiki-record\trules-in-force\t2000\t-\t-\tno\tsame value\nwiki-output\tcatalog\t12000\t-\t-\tyes\tallowed\n' > "$B/.sumela/context-budgets.local.tsv"
same "the digest keeps 8,000 B" 8000 "$(lib "$B" pb wiki-output digest 2>"$WORK/n.err")"
NOTICE1="sumela-wiki: notice: .sumela/context-budgets.local.tsv line 1 changes the budget wiki-output digest, which cannot be overridden; 8000 B stands"
NOTICE2="sumela-wiki: notice: .sumela/context-budgets.local.tsv line 2 changes the budget wiki-page active-project-context.md, which cannot be overridden; 3000 B stands"
has "…with a notice on stderr" "$(cat "$WORK/n.err")" "$NOTICE1"
has "…current state keeps 3,000 B, with its own notice" "$(cat "$WORK/n.err")" "$NOTICE2"
same "current state reads 3000" 3000 "$(lib "$B" pb wiki-page active-project-context.md 2>/dev/null)"
hasnt "a local row equal to the table's (rules in force) gives no notice" "$(cat "$WORK/n.err")" "rules-in-force"
same "an overridable row in the same file still applies" 12000 "$(lib "$B" pb wiki-output catalog 2>/dev/null)"
SD="$(sumela_state_dir --root "$B")"
same "the notices are recorded in the state directory, once each" 2 "$(LC_ALL=C grep -c '^budget-override-refused	' "$SD/wiki-notices" 2>/dev/null)"
lib "$B" pb wiki-output digest >/dev/null 2>&1; lib "$B" pb wiki-output digest >/dev/null 2>&1
same "…and not again on later runs" 2 "$(LC_ALL=C grep -c '^budget-override-refused	' "$SD/wiki-notices" 2>/dev/null)"
has "…as <code><TAB><text>" "$(cat "$SD/wiki-notices")" "$(printf 'budget-override-refused\t%s' "${NOTICE1#sumela-wiki: notice: }")"
NG="$WORK/nogit"; mkdir -p "$NG/.sumela"
printf 'wiki-output\tdigest\t9000\t-\t-\tyes\tmore room\n' > "$NG/.sumela/context-budgets.local.tsv"
same "outside a git work tree the value still stands" 8000 "$(GIT_CEILING_DIRECTORIES="$WORK" lib "$NG" pb wiki-output digest 2>"$WORK/ng.err")"
has "…and the notice says it was not recorded" "$(cat "$WORK/ng.err")" "(not recorded: no state directory)"

# ---------------------------------------------------------------------------------------------
echo "== t_unknown_subcommand_exit2"
# usage_case <label> <args>...: exit 2, nothing on stdout, a reason and the usage on stderr
usage_case() {
  local label="$1" rc; shift
  ( cd "$B" && bash "$TOOL" "$@" ) > "$WORK/x.out" 2> "$WORK/x.err"; rc=$?
  if [ "$rc" = 2 ] && [ ! -s "$WORK/x.out" ] && LC_ALL=C grep -q '^sumela-wiki: ' "$WORK/x.err"; then ok "$label: exit 2, stdout empty"
  else bad "$label: exit 2, stdout empty (exit $rc; stdout '$(cat "$WORK/x.out")'; stderr '$(cat "$WORK/x.err")')"; fi
}
usage_case "an unknown subcommand" frobnicate
has "…named on stderr, with the usage" "$(cat "$WORK/x.err")" "sumela-wiki: unknown subcommand 'frobnicate'"
has "…the usage lists the subcommands" "$(cat "$WORK/x.err")" "subcommands: digest bases catalog search entry lint task team eol review-tree compact resolve-legacy"
usage_case "no subcommand"
usage_case "an unknown option" --verbose eol --check
usage_case "-C without a directory" -C
usage_case "-C given twice" -C . -C . eol --check
usage_case "eol without its argument" eol
usage_case "eol with an unknown argument" eol --fix
usage_case "eol with two arguments" eol --check --recheckout
usage_case "a subcommand is case-sensitive" EOL --check
( cd "$B" && bash "$TOOL" --help ) > "$WORK/x.out" 2> "$WORK/x.err"; rc=$?
same "--help exits 0" 0 "$rc"
has "…and prints the usage on stdout" "$(cat "$WORK/x.out")" "usage: sumela-wiki [-C <dir>] <subcommand> [<argument>...]"

# ---------------------------------------------------------------------------------------------
echo "== t_dispatch_contract"
TC="$WORK/toolcopy"
mkdir -p "$TC/.sumela/skills/using-second-brain/scripts/lib" "$TC/scripts/lib"
cp "$TOOL" "$TC/.sumela/skills/using-second-brain/scripts/"
cp "$TOOL_DIR/lib/wiki-common.sh" "$TC/.sumela/skills/using-second-brain/scripts/lib/"
cp "$TSV" "$REPO_ROOT/scripts/lib/sumela-state.sh" "$TC/scripts/lib/"
TCT="$TC/.sumela/skills/using-second-brain/scripts/sumela-wiki.sh"
printf '0.20.0\n' > "$TC/.sumela/VERSION"
run_tc() { ( cd "$B" && bash "$TCT" "$@" ) > "$WORK/d.out" 2> "$WORK/d.err"; echo $?; }
same "a subcommand this version has not built yet exits 3" 3 "$(run_tc digest --branch)"
same "…naming the release that ships it" "sumela-wiki: digest is not in this version of the tool (SumelaOS 0.20.0); it ships with SumelaOS 0.20.1. Nothing was done." "$(cat "$WORK/d.err")"
same "…and prints nothing on stdout" "" "$(cat "$WORK/d.out")"
printf '0.20.1\r\n' > "$TC/.sumela/VERSION"
same "missing from an install whose version ships it: exit 1" 1 "$(run_tc digest)"
same "…as an internal error, one line" "sumela-wiki: digest failed to run (lib/wiki-digest.sh is missing from this install of SumelaOS 0.20.1)" "$(cat "$WORK/d.err")"
same "a 0.20.2 subcommand under 0.20.1 is still not built (exit 3)" 3 "$(run_tc compact --plan)"
has "…it ships with 0.20.2" "$(cat "$WORK/d.err")" "it ships with SumelaOS 0.20.2"
mv "$TC/.sumela/VERSION" "$TC/.sumela/VERSION.off"
same "no VERSION: not built (exit 3)" 3 "$(run_tc digest)"
has "…of unknown version" "$(cat "$WORK/d.err")" "(SumelaOS of unknown version)"
mv "$TC/.sumela/VERSION.off" "$TC/.sumela/VERSION"
# A module: resolve-legacy lives in lib/wiki-legacy.sh (the table maps subcommand to module).
cat > "$TC/.sumela/skills/using-second-brain/scripts/lib/wiki-legacy.sh" <<'MOD'
wiki_legacy_main() {
  printf 'root=%s\nwiki=%s\nsummaries=%s\nstate=%s\nsub=%s\nargc=%s\n' "$WIKI_ROOT" "$WIKI_REL" "$WIKI_SUMMARIES_REL" "$WIKI_STATE" "$WIKI_SUB" "$#"
  printf 'arg=%s\n' "$@"
  return 7
}
MOD
mkdir -p "$B/sub/deeper"
rc="$(cd "$WORK" && bash "$TCT" -C "$B/sub/deeper" resolve-legacy --scan "two words" > "$WORK/d.out" 2> "$WORK/d.err"; echo $?)"
same "a module's return is the exit code" 7 "$rc"
same "…it gets the subcommand's arguments as given, the anchor set from -C" \
  "root=$(gp "$B")|wiki=docs/second-brain/wiki|summaries=docs/second-brain/wiki/session-summaries|state=$(gp "$B")/.sumela/.wiki|sub=resolve-legacy|argc=2|arg=--scan|arg=two words" \
  "$(tr '\n' '|' < "$WORK/d.out" | sed 's/|$//')"
same "…and nothing on stderr" "" "$(cat "$WORK/d.err")"
printf 'wiki_other() { :; }\n' > "$TC/.sumela/skills/using-second-brain/scripts/lib/wiki-legacy.sh"
same "a module without its entry function: exit 1" 1 "$(run_tc resolve-legacy)"
same "…naming it" "sumela-wiki: resolve-legacy failed to run (lib/wiki-legacy.sh defines no wiki_legacy_main)" "$(cat "$WORK/d.err")"
same "-C naming no directory: exit 3" 3 "$(cd "$WORK" && bash "$TOOL" -C "$WORK/none" eol --check > /dev/null 2> "$WORK/d.err"; echo $?)"
same "…said so" "sumela-wiki: no such directory: $WORK/none" "$(cat "$WORK/d.err")"
mkdir -p "$WORK/bare-dir"
same "no .sumela/ at or above: exit 3" 3 "$(cd "$WORK/bare-dir" && bash "$TOOL" eol --check > /dev/null 2> "$WORK/d.err"; echo $?)"
has "…said so" "$(cat "$WORK/d.err")" "sumela-wiki: no SumelaOS install (.sumela/) at or above $(gp "$WORK/bare-dir")"
mv "$TC/.sumela/skills/using-second-brain/scripts/lib/wiki-common.sh" "$TC/.sumela/skills/using-second-brain/scripts/lib/wiki-common.off"
same "lib/wiki-common.sh missing: exit 1" 1 "$(run_tc eol --check)"
has "…one line naming it" "$(cat "$WORK/d.err")" "sumela-wiki: eol failed to run (lib/wiki-common.sh is missing beside"
mv "$TC/.sumela/skills/using-second-brain/scripts/lib/wiki-common.off" "$TC/.sumela/skills/using-second-brain/scripts/lib/wiki-common.sh"

# ---------------------------------------------------------------------------------------------
echo "== t_anchor_and_paths"
anchor() { printf '%s|%s|%s|%s|%s' "$WIKI_ROOT" "$WIKI_REL" "$WIKI_DIR" "$WIKI_SUMMARIES_REL" "$WIKI_SUMMARIES_DIR"; }
same "from a subdirectory: the nearest .sumela/ above it" \
  "$B|docs/second-brain/wiki|$B/docs/second-brain/wiki|docs/second-brain/wiki/session-summaries|$B/docs/second-brain/wiki/session-summaries" \
  "$(lib "$B/sub/deeper" anchor)"
same "WIKI_PATH: a leading ./, doubled slashes and a trailing / dropped" \
  "$B|docs/kb|$B/docs/kb|docs/kb/session-summaries|$B/docs/kb/session-summaries" "$(WIKI_PATH='./docs//kb/' lib "$B" anchor)"
same "SUMELA_SUMMARIES_DIR is its own path" \
  "$B|docs/second-brain/wiki|$B/docs/second-brain/wiki|notes/summaries|$B/notes/summaries" "$(SUMELA_SUMMARIES_DIR=notes/summaries/ lib "$B" anchor)"
mkdir -p "$B/nested/.sumela"
same "a nested install wins over the outer one" "$B/nested" "$(lib "$B/nested" anchor | cut -d'|' -f1)"
for wp in . ./ .. ../wiki a/../b; do
  rc="$(WIKI_PATH="$wp" lib "$B" anchor > /dev/null 2> "$WORK/a.err"; echo $?)"
  same "WIKI_PATH='$wp' is refused (exit 3)" 3 "$rc"
done
has "…saying why" "$(cat "$WORK/a.err")" "sumela-wiki: WIKI_PATH must name the wiki directory, not 'a/../b'"
same "SUMELA_SUMMARIES_DIR='..' is refused (exit 3)" 3 "$(SUMELA_SUMMARIES_DIR=.. lib "$B" anchor > /dev/null 2>&1; echo $?)"

# ---------------------------------------------------------------------------------------------
echo "== t_anchor_work_tree_links_and_paths"
# A linked worktree nested in the main checkout, on a commit without .sumela/, never reads the
# main checkout's install [R1-16 review].
blob="$(printf 'readme\n' | git -C "$B" hash-object -w --stdin)"
tree="$(printf '100644 blob %s\tREADME\n' "$blob" | git -C "$B" mktree)"
bare_commit="$(GIT_AUTHOR_NAME=F GIT_AUTHOR_EMAIL=f@example.com GIT_COMMITTER_NAME=F GIT_COMMITTER_EMAIL=f@example.com git -C "$B" commit-tree -m "no install" "$tree")"
git -C "$B" worktree add -q --detach "$B/.claude/worktrees/wt" "$bare_commit" > /dev/null 2>&1
same "a nested linked worktree without .sumela/: exit 3, not the main checkout's install" 3 "$(cd "$WORK" && bash "$TOOL" -C "$B/.claude/worktrees/wt" eol --check > "$WORK/a.out" 2> "$WORK/a.err"; echo $?)"
has "…saying so, and how to name a checkout" "$(cat "$WORK/a.err")" "sumela-wiki: no SumelaOS install (.sumela/) in this linked worktree ($(gp "$B/.claude/worktrees/wt")), at or above $(gp "$B/.claude/worktrees/wt"): a worktree of a branch without one never reads the main checkout's install. Run with -C <a checkout that has one>"
same "…and prints nothing on stdout" "" "$(cat "$WORK/a.out")"
git -C "$B" worktree remove --force "$B/.claude/worktrees/wt"
# The work tree and the wiki's path in it, for an install in a subdirectory of the repository.
MONO="$WORK/mono"; mkdir -p "$MONO/svc/a/.sumela" "$MONO/svc/a/docs/second-brain/wiki" "$MONO/svc/a/src"
git init -q -b main "$MONO" && git -C "$MONO" config core.autocrlf true
printf 'x\r\n' > "$MONO/svc/a/docs/second-brain/wiki/page.md"; printf 'y\r\n' > "$MONO/docs-outside.md"
git -C "$MONO" add -A && GIT_AUTHOR_NAME=F GIT_AUTHOR_EMAIL=f@example.com GIT_COMMITTER_NAME=F GIT_COMMITTER_EMAIL=f@example.com git -C "$MONO" commit -qm mono
topinfo() { wiki_work_tree; printf '%s|%s|%s|%s' "$WIKI_TOP" "$WIKI_PREFIX" "$WIKI_TOP_REL" "$(wiki_git ls-files -- "$WIKI_TOP_REL" | tr '\n' ' ')"; }
same "an install in a subdirectory: WIKI_TOP, WIKI_PREFIX and WIKI_TOP_REL, and wiki_git lists its wiki" \
  "$(gp "$MONO")|svc/a/|svc/a/docs/second-brain/wiki|svc/a/docs/second-brain/wiki/page.md " "$(lib "$MONO/svc/a/src" topinfo)"
same "…eol --check counts its wiki only" "crlf=1" "$(bash "$TOOL" -C "$MONO/svc/a/src" eol --check 2>&1)"
topvars() { wiki_work_tree; printf '%s|%s|%s' "$WIKI_ROOT" "$WIKI_TOP" "$WIKI_TOP_REL"; }
same "outside any work tree: WIKI_TOP and WIKI_TOP_REL are empty" "$P||" "$(GIT_CEILING_DIRECTORIES="$WORK" lib "$P" topvars)"
# Links: both twins resolve them (physical paths); bash already did, this pins it.
cat > "$TC/.sumela/skills/using-second-brain/scripts/lib/wiki-legacy.sh" <<'MOD'
wiki_legacy_main() { printf 'root=%s\n' "$WIKI_ROOT"; return 0; }
MOD
if ln -s "$B" "$WORK/link-to-install" 2>/dev/null && [ -L "$WORK/link-to-install" ]; then
  same "-C through a symbolic link anchors at the physical install" "root=$(gp "$B")" "$(cd "$WORK" && bash "$TCT" -C "$WORK/link-to-install/sub" resolve-legacy 2>&1)"
  same "…and so does a working directory reached through it" "$B" "$(lib "$WORK/link-to-install/sub" topvars | cut -d'|' -f1)"
else skip "-C through a symbolic link (no symlinks here)"; fi
# The walk is bounded by the file system, not by git [R1-16 review, second pass]: a broken
# linked-worktree link still stops it; a nested clone or a submodule under the install does not.
mkdir -p "$B/broken-wt/deeper"; printf 'gitdir: %s/.git/worktrees/gone\n' "$B" > "$B/broken-wt/.git"
same "a broken linked-worktree link (.git file into worktrees/ that is gone): exit 3" 3 "$(bash "$TOOL" -C "$B/broken-wt/deeper" eol --check > /dev/null 2> "$WORK/a.err"; echo $?)"
has "…in the worktree wording" "$(cat "$WORK/a.err")" "in this linked worktree ($(gp "$B/broken-wt"))"
mkdir -p "$B/vendor"; git init -q "$B/vendor/lib"
out="$(bash "$TOOL" -C "$B/vendor/lib" eol --check 2>&1)"; rc=$?
same "inside a nested clone (a .git directory) under the install: the install's wiki" "0|crlf=0" "$rc|$out"
mkdir -p "$B/vendor/sub/src"; printf 'gitdir: ../../.git/modules/sub\n' > "$B/vendor/sub/.git"
same "inside a submodule (a .git file naming modules/) under the install: the install" "root=$(gp "$B")" "$(bash "$TCT" -C "$B/vendor/sub/src" resolve-legacy 2>&1)"
# Spelling: a case-insensitive disk lets the shell spell a directory one way and git another.
mkdir -p "$WORK/CaseProbe"
if [ -d "$WORK/caseprobe" ]; then
  mkdir -p "$WORK/v"; mkinstall "$WORK/v/CaseRepo" || bad "the case install could not be built"
  git -C "$WORK/v/CaseRepo" config core.autocrlf true
  printf 'x\r\n' > "$WORK/v/CaseRepo/docs/second-brain/wiki/page.md"; printf 'docs/second-brain/wiki/** text eol=lf\n' > "$WORK/v/CaseRepo/.gitattributes"
  git -C "$WORK/v/CaseRepo" add -A && git -C "$WORK/v/CaseRepo" commit -qm crlf
  same "a working directory spelled in another case: eol --check counts as usual" "crlf=1" "$(cd "$WORK/v/caserepo" && bash "$TOOL" eol --check 2>&1)"
  same "…and -C spelled so" "crlf=1" "$(bash "$TOOL" -C "$WORK/v/caserepo/docs" eol --check 2>&1)"
  same "…and --recheckout runs" "0|checked out again: 1 files under docs/second-brain/wiki|crlf=0|" "$(bash "$TOOL" -C "$WORK/v/CASEREPO" eol --recheckout > "$WORK/a.out" 2>&1; echo "$?|$(tr '\n' '|' < "$WORK/a.out")")"
  mkinstall "$WORK/v/W" || bad "the worktree install could not be built"
  wt_tree="$(git -C "$WORK/v/W" mktree < /dev/null)"
  wt_commit="$(GIT_AUTHOR_NAME=F GIT_AUTHOR_EMAIL=f@example.com GIT_COMMITTER_NAME=F GIT_COMMITTER_EMAIL=f@example.com git -C "$WORK/v/W" commit-tree -m "no install" "$wt_tree")"
  git -C "$WORK/v/W" worktree add -q --detach "$WORK/v/W/.claude/worktrees/wt-old" "$wt_commit" > /dev/null 2>&1
  same "a nested linked worktree reached in another case: exit 3, never the main checkout's install" 3 "$(bash "$TOOL" -C "$WORK/v/w/.claude/worktrees/wt-old" eol --check > /dev/null 2> "$WORK/a.err"; echo $?)"
  has "…in the worktree wording" "$(cat "$WORK/a.err")" "in this linked worktree"
else skip "spellings in another case (this file system tells case apart)"; fi
# A backslash reads as a slash, so it cannot hide a .. part; C:\x is absolute in both twins.
same "WIKI_PATH='docs\\..\\..\\x' is refused (exit 3)" 3 "$(WIKI_PATH='docs\..\..\x' lib "$B" anchor > /dev/null 2>&1; echo $?)"
same "WIKI_PATH='docs\\kb\\' reads as docs/kb" "docs/kb" "$(WIKI_PATH='docs\kb\' lib "$B" anchor | cut -d'|' -f2)"
same "WIKI_PATH='C:\\wiki' is absolute" "C:/wiki|C:/wiki" "$(WIKI_PATH='C:\wiki' lib "$B" anchor | cut -d'|' -f2,3)"
same "SUMELA_SUMMARIES_DIR='notes\\..\\..' is refused (exit 3)" 3 "$(SUMELA_SUMMARIES_DIR='notes\..\..' lib "$B" anchor > /dev/null 2>&1; echo $?)"
# CDPATH never redirects a relative -C [R1-16 review].
mkdir -p "$WORK/cdp/sub/.sumela" "$B/sub"
same "a relative -C with CDPATH set reads ./sub, not a CDPATH entry" "root=$(gp "$B")" \
  "$(cd "$B" && CDPATH="$WORK/cdp" bash "$TCT" -C sub resolve-legacy 2>&1 | grep '^root=')"

# ---------------------------------------------------------------------------------------------
echo "== t_crlf_input_lf_output"
same "strip_cr drops each trailing CR" "$(printf 'a\nb\n' | od -An -tx1)" "$(printf 'a\r\nb\r\n' | lib "$P" strip_cr | od -An -tx1)"
same "…ends an unterminated last line with LF" "$(printf 'a\nb\n' | od -An -tx1)" "$(printf 'a\r\nb' | lib "$P" strip_cr | od -An -tx1)"
same "…and keeps a CR inside a line" "$(printf 'a\rb\n' | od -An -tx1)" "$(printf 'a\rb\r\n' | lib "$P" strip_cr | od -An -tx1)"
R="$WORK/crlf/record.md"; mkdir -p "$WORK/crlf/.sumela"
printf -- '---\r\ntype: task\r\n---\r\n\r\n## Task Ground Rules\r\n\r\n- R1 · keep it LF\r\n' > "$R"
if [ "$ON_WINDOWS" = true ]; then skip "a heading match on a CRLF record fails without strip_cr (the grep of Git Bash drops the CR itself)"
else same "a heading match on a CRLF record fails without strip_cr (the defect)" 0 "$(LC_ALL=C grep -cx '## Task Ground Rules' "$R")"; fi
same "…and matches with it" 1 "$(lib "$WORK/crlf" strip_cr "$R" | LC_ALL=C grep -cx '## Task Ground Rules')"
chmod 755 "$R"
printf -- '---\r\ntype: task\r\n---\r\n\r\n## Task Ground Rules\r\n\r\n- R1 · keep it LF\r\n- R2 · ş, İ and ı unchanged\r\n' | lib "$WORK/crlf" write_lf "$R"; rc=$?
same "write_lf: exit 0" 0 "$rc"
same "…no CR is written" 0 "$(crs "$R")"
same "…the text is kept, LF line ends" "$(printf -- '---\ntype: task\n---\n\n## Task Ground Rules\n\n- R1 · keep it LF\n- R2 · ş, İ and ı unchanged\n' | od -An -tx1)" "$(od -An -tx1 < "$R")"
if [ "$ON_WINDOWS" = true ]; then skip "…the file's mode is kept (no POSIX modes on Windows)"
else same "…the file's mode is kept" 755 "$(stat -c %a "$R" 2>/dev/null || stat -f %Lp "$R")"; fi
same "…no temporary file is left beside it" "record.md" "$(cd "$WORK/crlf" && ls -A | grep -v '^\.sumela$' | tr '\n' ' ' | sed 's/ $//')"
printf 'x\n' | lib "$WORK/crlf" write_lf "$WORK/crlf/no-such-dir/f.md" 2> "$WORK/w.err"; rc=$?
same "write_lf into a missing directory: exit 1" 1 "$rc"
has "…saying why" "$(cat "$WORK/w.err")" "sumela-wiki: cannot write $WORK/crlf/no-such-dir/f.md: no directory $WORK/crlf/no-such-dir"

# ---------------------------------------------------------------------------------------------
echo "== t_write_verified_fails_on_missing_heading"
V="$WORK/crlf/task.md"
printf '# Task\n\n## Task Ground Rules\n\n- R1 · first\n' > "$V"; cp "$V" "$WORK/v.before"
printf '# Task\n\n## Task Decisions\n\n- R1 · first\n- R2 · second\n' | lib "$WORK/crlf" wiki_write_checked "$V" '## Task Ground Rules' '- R2 · second' 2> "$WORK/v.err"; rc=$?
same "the new text lacks a heading it must have: exit 1" 1 "$rc"
if cmp -s "$V" "$WORK/v.before"; then ok "…the file is left as it was"; else bad "…the file is left as it was"; fi
same "…stderr names only the missing line, and that nothing was written" \
  "sumela-wiki: $V: the new text is missing a line: ## Task Ground Rules|sumela-wiki: $V was not written" "$(tr '\n' '|' < "$WORK/v.err" | sed 's/|$//')"
same "…no temporary file is left" "record.md task.md" "$(cd "$WORK/crlf" && ls -A | grep -v '^\.sumela$' | tr '\n' ' ' | sed 's/ $//')"
printf '# Task\r\n\r\n## Task Ground Rules\r\n\r\n- R1 · first\r\n- R2 · second\r\n' | lib "$WORK/crlf" wiki_write_checked "$V" '## Task Ground Rules' '- R2 · second' 2> "$WORK/v.err"; rc=$?
same "CRLF text with every line it must have: exit 0" 0 "$rc"
same "…written with LF line ends" 0 "$(crs "$V")"
same "…the new line is there" 1 "$(LC_ALL=C grep -cx -- '- R2 · second' "$V")"
same "…nothing on stderr" "" "$(cat "$WORK/v.err")"
printf 'only this\n' > "$WORK/crlf/check.md"
lib "$WORK/crlf" wiki_reread_check "$WORK/crlf/check.md" 'only this' 'and this' 2> "$WORK/v.err"; rc=$?
same "wiki_reread_check: a missing line returns 1" 1 "$rc"
same "…and is named" "sumela-wiki: $WORK/crlf/check.md: a line is missing: and this" "$(cat "$WORK/v.err")"
same "wiki_reread_check: every line present returns 0" 0 "$(lib "$WORK/crlf" wiki_reread_check "$WORK/crlf/check.md" 'only this'; echo $?)"

# ---------------------------------------------------------------------------------------------
echo "== t_write_temp_files"
D="$WORK/tmpfiles"; mkdir -p "$D/.sumela"
printf 'outside\n' > "$WORK/outside-target"
# The old temporary name was <dir>/.<name>.sumela-tmp.<pid>, and $$ is the same in a subshell:
# a link planted there was followed.
ln -s "$WORK/outside-target" "$D/.page.md.sumela-tmp.$$" 2>/dev/null || true
printf 'new text\r\n' | lib "$D" write_lf "$D/page.md"; rc=$?
same "write_lf with a link planted at the old temporary name: exit 0" 0 "$rc"
same "…the file outside is untouched" "outside" "$(cat "$WORK/outside-target")"
same "…the page is a regular file with the new text, LF" "regular|new text" "$( [ -f "$D/page.md" ] && [ ! -L "$D/page.md" ] && echo regular)|$(cat "$D/page.md")"
same "…no temporary file is left (the planted link aside)" "" "$(cd "$D" && ls -A | grep 'sumela-tmp' | grep -v "^.page.md.sumela-tmp.$$\$")"
rm -f "$D/.page.md.sumela-tmp.$$"
ln -s "$WORK/outside-target" "$D/linked.md"
printf 'replaced\n' | lib "$D" write_lf "$D/linked.md"
same "a link at the target itself is replaced, never followed" "outside|regular" "$(cat "$WORK/outside-target")|$( [ ! -L "$D/linked.md" ] && echo regular)"
# the helpers that spare a process: the same bytes as cat, the same stamps as date
LC_ALL=C awk 'BEGIN { for (i = 1; i < 256; i++) printf "%c", i; printf "\n\n  x \t\r\n\n" }' > "$WORK/bytes"; printf 'a\000b\n' > "$WORK/nul"; : > "$WORK/none"
for f in bytes nul none; do lib "$D" _wiki_cat "$WORK/$f" > "$WORK/bytes.out"; if cmp -s "$WORK/$f" "$WORK/bytes.out"; then ok "_wiki_cat $f: byte for byte"; else bad "_wiki_cat $f: byte for byte"; fi; done
# as cat: a file that cannot be read is an error, and a reader that stops early makes no message
rm -f "$WORK/gone"; lib "$D" _wiki_cat "$WORK/gone" > "$WORK/bytes.out" 2> "$WORK/bytes.err"; rc=$?
if [ "$rc" -ne 0 ] && [ -s "$WORK/bytes.err" ]; then ok "_wiki_cat of a file that is not there: not 0, and it says so"; else bad "_wiki_cat of a file that is not there: not 0, and it says so (exit $rc)"; fi
LC_ALL=C awk 'BEGIN { for (i = 0; i < 20000; i++) print "worktree /a/long/enough/path/to/fill/a/pipe/" i }' > "$WORK/longlist"
# (a script of its own, with the traps the tool sets: there bash 3.2's printf says "Broken pipe")
printf '%s\n' '. "$1"; trap "echo end" EXIT; trap "exit 143" TERM' 'for i in 1 2 3; do _wiki_cat "$2" | { IFS= read -r x; printf "%s\n" "$x"; }; done' > "$WORK/early.sh"
same "_wiki_cat to a reader that stops early: nothing on stderr" "" "$("${BASH:-bash}" "$WORK/early.sh" "$TOOL_DIR/lib/wiki-common.sh" "$WORK/longlist" 2>&1 > /dev/null)"
isos() { local e x; for e in "$@"; do _wiki_iso x "$e"; printf '%s ' "$x"; done; }
same "_wiki_iso: the epoch, leap days, year ends, past 2038" "1970-01-01T00:00:00Z 2000-02-29T00:00:00Z 2024-02-29T23:59:59Z 2024-12-31T23:59:59Z 2025-01-01T00:00:00Z 2100-02-28T23:59:59Z 2100-03-01T00:00:00Z " \
  "$(lib "$D" isos 0 951782400 1709251199 1735689599 1735689600 4107542399 4107542400)"
now_() { local e; _wiki_epoch e; echo $(( e - $(date +%s) )); }; n="$(lib "$D" now_)"; case "$n" in 0|-1) ok "_wiki_epoch: now" ;; *) bad "_wiki_epoch: now (off by $n s)" ;; esac
# A directory in the file's place: mv would move the new file into it, one more at every run.
mkdir "$D/dir.md"; printf 'x\n' | lib "$D" write_lf "$D/dir.md" 2> "$WORK/w.err"; rc=$?
same "a directory at the target: refused, nothing in it" "1|" "$rc|$(ls -A "$D/dir.md")"
has "…and said" "$(cat "$WORK/w.err")" "dir.md: it is a directory"
mkdir "$WORK/outside-dir"; ln -s "$WORK/outside-dir" "$D/dirlink.md"; printf 'x\n' | lib "$D" write_lf "$D/dirlink.md"
if [ "$ON_WINDOWS" = true ]; then skip "a link to a directory at the target (Windows)"
else same "a link to a directory is replaced, never followed" "|regular" "$(ls -A "$WORK/outside-dir")|$( [ -f "$D/dirlink.md" ] && [ ! -L "$D/dirlink.md" ] && echo regular)"; fi
# Cut short by TERM while it writes: the temporary file goes.
cat > "$TC/.sumela/skills/using-second-brain/scripts/lib/wiki-legacy.sh" <<'MOD'
wiki_legacy_main() { wiki_write_checked "$WIKI_ROOT/slow.md" "x" < <(sleep 2; printf 'x\n'); }
MOD
( cd "$D" && exec bash "$TCT" resolve-legacy ) > /dev/null 2>&1 &
pid=$!
sleep 1; kill -TERM "$pid" 2>/dev/null; wait "$pid"; rc=$?
same "TERM while it writes: exit 143" 143 "$rc"
same "…no temporary file and no half-written page are left" "" "$(cd "$D" && ls -A | grep 'slow')"
# The pipeline form (... | write_lf f) runs the write in a subshell, where the dispatcher's traps
# do not hold: TERM to the whole process group still leaves no temporary file [R1-16 review].
cat > "$TC/.sumela/skills/using-second-brain/scripts/lib/wiki-legacy.sh" <<'MOD'
wiki_legacy_main() { { sleep 2; printf 'x\n'; } | write_lf "$WIKI_ROOT/piped.md"; }
MOD
set -m
( cd "$D" && exec bash "$TCT" resolve-legacy ) > /dev/null 2>&1 &
pid=$!
set +m
sleep 1; kill -TERM -- "-$pid" 2>/dev/null; wait "$pid" 2>/dev/null
same "TERM to the process group during a piped write: no temporary file and no page left" "" "$(cd "$D" && ls -A | grep 'piped')"
# Permissions: an existing file keeps its bits; a file the user cannot write is refused.
if [ "$ON_WINDOWS" = true ]; then skip "permission bits (Windows)"
else
  mode_of() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }
  for m in 600 640 755; do
    printf 'old\n' > "$D/perm-$m.md"; chmod "$m" "$D/perm-$m.md"
    printf 'new\r\n' | lib "$D" write_lf "$D/perm-$m.md"
    same "a $m file keeps $m and takes the new text" "$m|new" "$(mode_of "$D/perm-$m.md")|$(cat "$D/perm-$m.md")"
  done
  printf 'locked\n' > "$D/perm-444.md"; chmod 444 "$D/perm-444.md"
  printf 'new\n' | lib "$D" write_lf "$D/perm-444.md" 2> "$WORK/w.err"; rc=$?
  same "a 0444 file: refused, unchanged" "1|locked|444" "$rc|$(cat "$D/perm-444.md")|$(mode_of "$D/perm-444.md")"
  has "…saying it is read-only" "$(cat "$WORK/w.err")" "perm-444.md is read-only; it was not written"
  chmod 644 "$D/perm-444.md"
  printf 'new\n' | lib "$D" write_lf "$D/brand-new.md"
  same "a new file gets 0666 less the umask" "$(printf '%o' $((0666 & ~$(umask))))" "$(mode_of "$D/brand-new.md")"
fi
same "no temporary file is left in the directory" "" "$(cd "$D" && ls -A | grep 'sumela-tmp')"

# ---------------------------------------------------------------------------------------------
echo "== t_state_mkdir_refuses_links"
SM0="$WORK/statemk"; mkdir -p "$SM0/a/.sumela" "$WORK/sm-outside"
lib "$SM0/a" wiki_state_mkdir 2> "$WORK/s.err"; rc=$?
same "a fresh install: exit 0" "0|" "$rc|$(cat "$WORK/s.err")"
same "...its .gitignore holds * and LF" "$(printf '*\n' | od -An -tx1)" "$(od -An -tx1 < "$SM0/a/.sumela/.wiki/.gitignore")"
same "...no temporary file is left" ".gitignore" "$(ls -A "$SM0/a/.sumela/.wiki" | tr '\n' ' ' | sed 's/ $//')"
if [ "$ON_WINDOWS" = true ]; then skip "an unchanged .gitignore is not rewritten (inode numbers)"
else
  ino="$(ls -i "$SM0/a/.sumela/.wiki/.gitignore" | awk '{ print $1 }')"
  lib "$SM0/a" wiki_state_mkdir
  same "a second call leaves a correct .gitignore as it is" "$ino" "$(ls -i "$SM0/a/.sumela/.wiki/.gitignore" | awk '{ print $1 }')"
fi
printf 'notes\n!keep\n' > "$SM0/a/.sumela/.wiki/.gitignore"
lib "$SM0/a" wiki_state_mkdir
same "an edited .gitignore is written back to *" "*" "$(cat "$SM0/a/.sumela/.wiki/.gitignore")"
if [ "$ON_WINDOWS" = true ]; then skip "links (Git Bash makes copies)"
else
  mkdir -p "$SM0/b/.sumela"; ln -s "$WORK/sm-outside" "$SM0/b/.sumela/.wiki"
  lib "$SM0/b" wiki_state_mkdir 2> "$WORK/s.err"; rc=$?
  same ".sumela/.wiki a link to a directory outside: exit 1" 1 "$rc"
  has "...saying why" "$(cat "$WORK/s.err")" "is a symbolic link; nothing is written there"
  same "...nothing written outside" "" "$(ls -A "$WORK/sm-outside")"
  mkdir -p "$SM0/c"; ln -s "$WORK/sm-outside" "$SM0/c/.sumela"
  lib "$SM0/c" wiki_state_mkdir 2> /dev/null; rc=$?
  same ".sumela itself a link: refused, nothing written outside" "refused|" "$([ "$rc" -ne 0 ] && echo refused)|$(ls -A "$WORK/sm-outside")"
  mkdir -p "$SM0/d/.sumela/.wiki"; ln -s "$WORK/sm-outside/planted" "$SM0/d/.sumela/.wiki/.gitignore"
  lib "$SM0/d" wiki_state_mkdir 2> /dev/null; rc=$?
  same "a dangling .gitignore link: exit 1, its target never created" "1|" "$rc|$(ls -A "$WORK/sm-outside")"
  same "...the link left as it was" 1 "$([ -L "$SM0/d/.sumela/.wiki/.gitignore" ] && echo 1)"
fi

# ---------------------------------------------------------------------------------------------
echo "== t_reader_edge_inputs"
R2="$WORK/readers"; mkdir -p "$R2/.sumela"
printf 'line one\r\nline two\r\n' > "$R2/k=v.md"
same "strip_cr reads a file named like an awk assignment (k=v.md)" "line one|line two|" "$(lib "$R2" strip_cr 'k=v.md' < /dev/null | tr '\n' '|')"
same "cap_section reads it too, and drops its CRs" "line one|line two|" "$(lib "$R2" cap_section 'k=v.md' 100 h < /dev/null | tr '\n' '|')"
printf '\357\273\277first\r\nsecond\r\n' > "$R2/bom.md"
same "strip_cr drops a leading UTF-8 BOM" "first|second|" "$(lib "$R2" strip_cr "$R2/bom.md" | tr '\n' '|')"
same "…so does cap_section" "first|second|" "$(lib "$R2" cap_section "$R2/bom.md" 100 h | tr '\n' '|')"
same "utf8_cut keeps 0x01 bytes" "$(printf 'a\001b\001' | od -An -tx1)" "$(printf 'a\001b\001' | lib "$R2" utf8_cut 10 | od -An -tx1)"
printf '\357\273\277' > "$R2/bom-only.md"; printf '\357\273\277\r\n' > "$R2/bom-crlf-line.md"
same "a file holding only a BOM reads as empty (strip_cr)" 0 "$(lib "$R2" strip_cr "$R2/bom-only.md" | wc -c | tr -d ' ')"
same "…(cap_section)" 0 "$(lib "$R2" cap_section "$R2/bom-only.md" 100 h | wc -c | tr -d ' ')"
same "…and a BOM alone on its first line is no line either" 0 "$(lib "$R2" cap_section "$R2/bom-crlf-line.md" 100 h | wc -c | tr -d ' ')"
printf '\357\273\277## H\r\nbody\r\n' > "$R2/bom-h.md"
same "wiki_reread_check finds a heading on a BOM'd CRLF first line" 0 "$(lib "$R2" wiki_reread_check "$R2/bom-h.md" '## H' 2>/dev/null; echo $?)"
same "…and reports a missing empty line" "1|sumela-wiki: $R2/bom-h.md: a line is missing: " "$(lib "$R2" wiki_reread_check "$R2/bom-h.md" '## H' '' 2> "$WORK/r.err"; echo "$?|$(cat "$WORK/r.err")")"
same "utf8_cut_str: the same cut as utf8_cut, from a string" "$(printf 'aö€' | lib "$R2" utf8_cut 4 | od -An -tx1)" "$(lib "$R2" utf8_cut_str 4 'aö€' | od -An -tx1)"
awk 'BEGIN { for (i = 1; i <= 300; i++) printf "- line %03d of a long section, with some text to make it longer\n", i }' > "$R2/long.md"
start=$SECONDS; k=0
while [ "$k" -lt 20 ]; do lib "$R2" cap_section "$R2/long.md" 3040 "task show" > /dev/null; k=$((k + 1)); done
el=$((SECONDS - start))
if [ "$el" -le 4 ]; then ok "cap_section on a 300-line section, 20 times: ${el} s (one awk pass each)"; else bad "cap_section on a 300-line section, 20 times: ${el} s (one awk pass each)"; fi
mkinstall "$WORK/bom-install" > /dev/null 2>&1
printf '\357\273\277wiki-output\tcatalog\t12000\t-\t-\tyes\tafter a BOM\n' > "$WORK/bom-install/.sumela/context-budgets.local.tsv"
same "a local table that starts with a UTF-8 BOM is read" 12000 "$(lib "$WORK/bom-install" pb wiki-output catalog 2>/dev/null)"
printf '\377\376w\000i\000' > "$WORK/bom-install/.sumela/context-budgets.local.tsv"
same "a UTF-16 local table is ignored" 16000 "$(lib "$WORK/bom-install" pb wiki-output catalog 2> "$WORK/r.err")"
has "…with a notice" "$(cat "$WORK/r.err")" "sumela-wiki: notice: .sumela/context-budgets.local.tsv is UTF-16 and was ignored (save it as UTF-8)"
if [ -c /dev/zero ] && [ "$ON_WINDOWS" != true ]; then
  rm -f "$WORK/bom-install/.sumela/context-budgets.local.tsv"; ln -s /dev/zero "$WORK/bom-install/.sumela/context-budgets.local.tsv"
  same "a local table that is a link to a device is ignored, never read" 16000 "$(lib "$WORK/bom-install" pb wiki-output catalog 2> "$WORK/r.err")"
  has "…with a notice" "$(cat "$WORK/r.err")" "sumela-wiki: notice: .sumela/context-budgets.local.tsv is not a regular file (a link or a device) and was ignored"
else skip "a local table linked to /dev/zero (no device here)"; fi

# ---------------------------------------------------------------------------------------------
echo "== t_dispatcher_argv_file_and_unexpected_exit"
cat > "$TC/.sumela/skills/using-second-brain/scripts/lib/wiki-legacy.sh" <<'MOD'
wiki_legacy_main() { printf 'root=%s\n' "$WIKI_ROOT"; printf 'arg=[%s]\n' "$@"; return 0; }
MOD
printf '%s\0' -C "$B" resolve-legacy 'Use "pnpm"' 'C:\build\out' 'two  spaces' 'ş İ ı' '' > "$WORK/argv"
same "--argv-file: every argument arrives as written (quotes, backslashes, spaces, non-ASCII, an empty one)" \
  "root=$(gp "$B")|arg=[Use \"pnpm\"]|arg=[C:\\build\\out]|arg=[two  spaces]|arg=[ş İ ı]|arg=[]|" "$(bash "$TCT" --argv-file "$WORK/argv" 2>&1 | tr '\n' '|')"
same "--argv-file with no file: usage (exit 2)" 2 "$(bash "$TCT" --argv-file "$WORK/none" > /dev/null 2>&1; echo $?)"
cat > "$TC/.sumela/skills/using-second-brain/scripts/lib/wiki-legacy.sh" <<'MOD'
wiki_legacy_main() { printf '%s\n' "$UNSET_IN_THIS_MODULE"; return 0; }
MOD
( cd "$B" && bash "$TCT" resolve-legacy ) > /dev/null 2> "$WORK/x.err"; rc=$?
same "bash stopping on its own (an unset variable): a non-zero exit" 1 "$( [ "$rc" -ne 0 ] && echo 1 || echo 0)"
same "…ends with the one-line form" "sumela-wiki: resolve-legacy failed to run (bash stopped with exit $rc; its message, if any, is above)" "$(tail -1 "$WORK/x.err")"
has "…after bash's own message" "$(cat "$WORK/x.err")" "UNSET_IN_THIS_MODULE: unbound variable"
cat > "$TC/.sumela/skills/using-second-brain/scripts/lib/wiki-legacy.sh" <<'MOD'
wiki_legacy_main() { return 5; }
MOD
( cd "$B" && bash "$TCT" resolve-legacy ) > /dev/null 2> "$WORK/x.err"; rc=$?
same "a module's own non-zero return gets no extra line" "5|" "$rc|$(cat "$WORK/x.err")"
mv "$TC/.sumela/skills/using-second-brain/scripts/lib/wiki-legacy.sh" "$WORK/legacy.off"
printf '\357\273\2770.20.2\r\n' > "$TC/.sumela/VERSION"
same "a VERSION file with a BOM reads as its version (0.20.2 ships resolve-legacy: missing, exit 1)" 1 "$( (cd "$B" && bash "$TCT" resolve-legacy) > /dev/null 2> "$WORK/x.err"; echo $?)"
has "…named as such" "$(cat "$WORK/x.err")" "lib/wiki-legacy.sh is missing from this install of SumelaOS 0.20.2"
printf '0.20.0\n' > "$TC/.sumela/VERSION"; mv "$WORK/legacy.off" "$TC/.sumela/skills/using-second-brain/scripts/lib/wiki-legacy.sh"

# ---------------------------------------------------------------------------------------------
echo "== t_eol_check_and_recheckout_refuses_dirty_wiki"
E="$WORK/eol"
mkinstall "$E" || bad "the eol install could not be built"
git -C "$E" config core.autocrlf true
W="$E/docs/second-brain/wiki"
mkdir -p "$W/_tasks" "$E/docs/other"
printf '# Log\r\n\r\n## [2026-01-01] note | one\r\n' > "$W/_LOG.md"
printf -- '---\r\ntype: task\r\n---\r\n## Task Ground Rules\r\n' > "$W/_tasks/2026-01-01-task-one.md"
printf '# Öğrenim notları\r\n' > "$W/notes-öğrenim.md"
printf '# Outside the wiki\r\n' > "$E/docs/other/outside.md"
printf 'docs/second-brain/wiki/*.local\n' > "$E/.gitignore"
git -C "$E" add -A && git -C "$E" commit -qm "wiki with CRLF in the working tree"
printf 'docs/second-brain/wiki/** text eol=lf\n' > "$E/.gitattributes"
git -C "$E" add .gitattributes && git -C "$E" commit -qm "pin the wiki to LF"
printf 'ignored\r\n' > "$W/scratch.local"
( cd "$E" && bash "$TOOL" eol --check ) > "$WORK/e.out" 2> "$WORK/e.err"; rc=$?
same "eol --check: exit 0" 0 "$rc"
same "…prints exactly crlf=<n>: the three tracked wiki files, not the one outside, not the ignored one" "crlf=3" "$(cat "$WORK/e.out")"
same "…and nothing on stderr" "" "$(cat "$WORK/e.err")"
same "…from anywhere, with -C" "crlf=3" "$(cd "$WORK" && bash "$TOOL" -C "$E/docs" eol --check 2>&1)"
before="$(snap "$E")"
# A real change in a file it would rewrite: refused, nothing touched.
printf 'new line\r\n' >> "$W/_LOG.md"
( cd "$E" && bash "$TOOL" eol --recheckout ) > "$WORK/e.out" 2> "$WORK/e.err"; rc=$?
same "a wiki file with a real change: --recheckout refuses (exit 3)" 3 "$rc"
has "…saying a checkout would overwrite it and nothing was changed" "$(cat "$WORK/e.err")" "eol --recheckout refused: these wiki files have changes beyond their line ends, which a checkout would overwrite; nothing was changed"
has "…naming the file" "$(cat "$WORK/e.err")" "  docs/second-brain/wiki/_LOG.md"
same "…stdout stays empty" "" "$(cat "$WORK/e.out")"
printf '# Log\r\n\r\n## [2026-01-01] note | one\r\n' > "$W/_LOG.md"
same "…every file is byte for byte as it was" "$before" "$(snap "$E")"
# A staged change in the wiki: refused.
printf 'staged\n' > "$W/staged.md"; git -C "$E" add docs/second-brain/wiki/staged.md
( cd "$E" && bash "$TOOL" eol --recheckout ) > "$WORK/e.out" 2> "$WORK/e.err"; rc=$?
same "a staged change in the wiki: refused (exit 3)" 3 "$rc"
has "…naming it" "$(cat "$WORK/e.err")" "  docs/second-brain/wiki/staged.md"
git -C "$E" rm -q --cached docs/second-brain/wiki/staged.md; rm -f "$W/staged.md"
same "…and nothing changed" "$before" "$(snap "$E")"
# A run with an untracked file, a skip-worktree entry, an ignored file, a file outside the wiki
# and a hook that would record its own run.
printf 'draft\r\n' > "$W/untracked-draft.md"; cp "$W/untracked-draft.md" "$WORK/draft.before"
git -C "$E" update-index --skip-worktree docs/second-brain/wiki/_tasks/2026-01-01-task-one.md
cp "$E/docs/other/outside.md" "$WORK/outside.before"; cp "$W/scratch.local" "$WORK/scratch.before"
printf '#!/bin/sh\necho "$0" >> "%s/hooks-ran"\n' "$WORK" > "$E/.git/fx-no-hooks/post-index-change"; chmod 755 "$E/.git/fx-no-hooks/post-index-change"
( cd "$E" && bash "$TOOL" eol --recheckout ) > "$WORK/e.out" 2> "$WORK/e.err"; rc=$?
same "an untracked file and a skip-worktree entry do not block: it rewrites the rest, then exits 1 for the one left" 1 "$rc"
same "…stdout: what it did, then crlf=1" "checked out again: 2 files under docs/second-brain/wiki|crlf=1" "$(tr '\n' '|' < "$WORK/e.out" | sed 's/|$//')"
has "…the skip-worktree file is named as left" "$(cat "$WORK/e.err")" "  S docs/second-brain/wiki/_tasks/2026-01-01-task-one.md"
same "…stderr ends with the one-line internal-error form" \
  "sumela-wiki: eol failed to run (1 files under docs/second-brain/wiki are still checked out with CRLF line ends (named above))" "$(tail -1 "$WORK/e.err")"
same "…the rewritten files hold no CR" "0 0" "$(crs "$W/_LOG.md") $(crs "$W/notes-öğrenim.md")"
same "…their text is the committed text" "$(git -C "$E" show HEAD:docs/second-brain/wiki/notes-öğrenim.md | od -An -tx1)" "$(od -An -tx1 < "$W/notes-öğrenim.md")"
same "…the skip-worktree file is untouched (still CRLF)" 4 "$(crs "$W/_tasks/2026-01-01-task-one.md")"
if cmp -s "$W/untracked-draft.md" "$WORK/draft.before"; then ok "…the untracked file is untouched"; else bad "…the untracked file is untouched"; fi
if cmp -s "$E/docs/other/outside.md" "$WORK/outside.before"; then ok "…the file outside the wiki is untouched (still CRLF)"; else bad "…the file outside the wiki is untouched"; fi
if cmp -s "$W/scratch.local" "$WORK/scratch.before"; then ok "…the ignored file inside the wiki is untouched"; else bad "…the ignored file inside the wiki is untouched"; fi
same "…and no hook ran (the tool's git calls run with hooks off)" no "$( [ -e "$WORK/hooks-ran" ] && echo yes || echo no)"
rm -f "$E/.git/fx-no-hooks/post-index-change" "$W/untracked-draft.md"
git -C "$E" update-index --no-skip-worktree docs/second-brain/wiki/_tasks/2026-01-01-task-one.md
( cd "$E" && bash "$TOOL" eol --recheckout ) > "$WORK/e.out" 2> "$WORK/e.err"; rc=$?
same "the flag cleared: the last file too, exit 0" "0|checked out again: 1 files under docs/second-brain/wiki|crlf=0|" "$rc|$(tr '\n' '|' < "$WORK/e.out")$(cat "$WORK/e.err")"
same "…git status stays clean" "" "$(git -C "$E" status --porcelain)"
# A file saved again with CRLF after the LF pin: only its line ends differ, which is what the
# command is for (git status may show it modified; git diff shows nothing).
printf '# Öğrenim notları\r\n' > "$W/notes-öğrenim.md"
same "…a CRLF re-save after the pin: git diff shows nothing" 0 "$(git -C "$E" diff --quiet; echo $?)"
( cd "$E" && bash "$TOOL" eol --recheckout ) > "$WORK/e.out" 2> "$WORK/e.err"; rc=$?
same "…and --recheckout fixes it, exit 0" "0|checked out again: 1 files under docs/second-brain/wiki|crlf=0|" "$rc|$(tr '\n' '|' < "$WORK/e.out")$(cat "$WORK/e.err")"
# A mode change in a file it would rewrite: refused, since a checkout would take it back
# [R1-16 review, second pass].
if [ "$ON_WINDOWS" = true ]; then skip "a mode change in a file it would rewrite (core.fileMode is false on Windows)"
else
  printf '# Öğrenim notları\r\n' > "$W/notes-öğrenim.md"; chmod 755 "$W/notes-öğrenim.md"
  before_m="$(snap "$E")"
  ( cd "$E" && bash "$TOOL" eol --recheckout ) > "$WORK/e.out" 2> "$WORK/e.err"; rc=$?
  same "a chmod +x on a file it would rewrite: refused (exit 3)" 3 "$rc"
  has "…naming it with both modes" "$(cat "$WORK/e.err")" "  docs/second-brain/wiki/notes-öğrenim.md 100644 -> 100755"
  same "…the file keeps its mode and its bytes" "x|$before_m" "$( [ -x "$W/notes-öğrenim.md" ] && echo x)|$(snap "$E")"
  chmod 644 "$W/notes-öğrenim.md"
  same "…once the mode is back, it runs" 0 "$(cd "$E" && bash "$TOOL" eol --recheckout > /dev/null 2>&1; echo $?)"
  # A tracked file replaced by a link to a CRLF file outside: never rewritten through the link.
  printf 'outside\r\n' > "$WORK/link-target.md"; cp "$WORK/link-target.md" "$WORK/link-target.before"
  rm -f "$W/_tasks/2026-01-01-task-one.md"; ln -s "$WORK/link-target.md" "$W/_tasks/2026-01-01-task-one.md"
  ( cd "$E" && bash "$TOOL" eol --recheckout ) > /dev/null 2>&1
  same "a tracked file replaced by a link stays a link" yes "$( [ -L "$W/_tasks/2026-01-01-task-one.md" ] && echo yes)"
  if cmp -s "$WORK/link-target.md" "$WORK/link-target.before"; then ok "…and the file it points to is untouched"; else bad "…and the file it points to is untouched"; fi
  rm -f "$W/_tasks/2026-01-01-task-one.md"; git -C "$E" checkout -- docs/second-brain/wiki/_tasks/2026-01-01-task-one.md
fi
# A configured fsmonitor command never runs from the tool's git calls.
printf '#!/bin/sh\necho ran >> "%s/fsmonitor-ran"\nexit 1\n' "$WORK" > "$WORK/fsmonitor.sh"; chmod 755 "$WORK/fsmonitor.sh"
printf '# Öğrenim notları\r\n' > "$W/notes-öğrenim.md"
git -C "$E" config core.fsmonitor "$WORK/fsmonitor.sh"
( cd "$E" && bash "$TOOL" eol --recheckout ) > "$WORK/e.out" 2>&1; rc=$?
git -C "$E" config --unset core.fsmonitor
same "with core.fsmonitor set: --recheckout runs (exit 0)" 0 "$rc"
same "…and the fsmonitor command never ran" no "$( [ -e "$WORK/fsmonitor-ran" ] && echo yes || echo no)"
( cd "$E" && bash "$TOOL" eol --recheckout ) > "$WORK/e.out" 2>&1; rc=$?
same "a second run: nothing to do, exit 0" "0|nothing to check out again under docs/second-brain/wiki|crlf=0" "$rc|$(tr '\n' '|' < "$WORK/e.out" | sed 's/|$//')"
# Unmerged entries: refused.
E4="$WORK/eol-merge"; mkinstall "$E4" || bad "the merge install could not be built"
printf 'one\n' > "$E4/docs/second-brain/wiki/page.md"; git -C "$E4" add -A && git -C "$E4" commit -qm page
git -C "$E4" checkout -q -b side && printf 'side\n' > "$E4/docs/second-brain/wiki/page.md" && git -C "$E4" commit -qam side
git -C "$E4" checkout -q main && printf 'main\n' > "$E4/docs/second-brain/wiki/page.md" && git -C "$E4" commit -qam main
git -C "$E4" merge -q side > /dev/null 2>&1
( cd "$E4" && bash "$TOOL" eol --recheckout ) > "$WORK/e.out" 2> "$WORK/e.err"; rc=$?
same "an unmerged wiki file: refused (exit 3)" 3 "$rc"
has "…named once" "$(cat "$WORK/e.err")" "unmerged entries; nothing was changed. Finish or abort the merge first:
  docs/second-brain/wiki/page.md"
git -C "$E4" merge --abort
# Without the LF rule, core.autocrlf=true writes CRLF again: said, exit 1.
E2="$WORK/eol2"
mkinstall "$E2" || bad "the second eol install could not be built"
git -C "$E2" config core.autocrlf true
printf '# Log, with CRLF\r\n' > "$E2/docs/second-brain/wiki/_LOG.md"
git -C "$E2" add -A && git -C "$E2" commit -qm crlf
( cd "$E2" && bash "$TOOL" eol --recheckout ) > "$WORK/e.out" 2> "$WORK/e.err"; rc=$?
same "no 'text eol=lf' rule under core.autocrlf=true: exit 1 (files were rewritten, so not 3)" 1 "$rc"
same "…stdout says what it did and what is left" "checked out again: 1 files under docs/second-brain/wiki|crlf=1" "$(tr '\n' '|' < "$WORK/e.out" | sed 's/|$//')"
has "…stderr names the cause and the fix" "$(cat "$WORK/e.err")" "Add 'docs/second-brain/wiki/** text=auto eol=lf' (migration step 0.20.1-02)"
has "…and the file" "$(cat "$WORK/e.err")" "  docs/second-brain/wiki/_LOG.md"
same "…git status stays clean" "" "$(git -C "$E2" status --porcelain)"
if [ "$ON_WINDOWS" = true ]; then skip "a committed file name with control bytes (Windows names cannot hold them)"
else
  esc="$(printf '\033')"; bel="$(printf '\007')"
  printf 'x\r\n' > "$E2/docs/second-brain/wiki/bad${esc}[31m${bel}.md"
  git -C "$E2" add -A && git -C "$E2" commit -qm "a name with control bytes"
  ( cd "$E2" && bash "$TOOL" eol --recheckout ) > "$WORK/e.out" 2> "$WORK/e.err"
  has "a name with control bytes is printed with '?' for them" "$(cat "$WORK/e.err")" "  docs/second-brain/wiki/bad?[31m?.md"
  same "…and no control byte reaches the terminal" 0 "$(LC_ALL=C tr -cd '\001-\010\013-\037\177' < "$WORK/e.err" | wc -c | tr -d ' ')"
fi
# The wiki must be in the install's own work tree [R1-16 review].
OTHER="$WORK/eol-other"; mkinstall "$OTHER" || bad "the other checkout could not be built"
git -C "$OTHER" config core.autocrlf true
printf 'theirs\r\n' > "$OTHER/docs/second-brain/wiki/_LOG.md"; git -C "$OTHER" add -A && git -C "$OTHER" commit -qm crlf
E3="$WORK/eol3"; mkinstall "$E3" || bad "the third eol install could not be built"
git -C "$E3" config core.autocrlf true
printf 'ours\r\n' > "$E3/docs/second-brain/wiki/_LOG.md"; git -C "$E3" add -A && git -C "$E3" commit -qm crlf
printf 'docs/second-brain/wiki/** text eol=lf\n' > "$E3/.gitattributes"; git -C "$E3" add -A && git -C "$E3" commit -qm pin
before3="$(snap "$E3")"; beforeO="$(snap "$OTHER")"
( cd "$E3" && WIKI_PATH="$OTHER/docs/second-brain/wiki" bash "$TOOL" eol --recheckout ) > "$WORK/e.out" 2> "$WORK/e.err"; rc=$?
same "WIKI_PATH naming another checkout's wiki: refused (exit 3)" 3 "$rc"
has "…saying the wiki is not in this install's work tree" "$(cat "$WORK/e.err")" "is not in this install's work tree ($(gp "$E3")) but in $(gp "$OTHER")"
same "…--check refuses the same way" 3 "$(cd "$E3" && WIKI_PATH="$OTHER/docs/second-brain/wiki" bash "$TOOL" eol --check > /dev/null 2>&1; echo $?)"
same "…neither checkout changed" "$before3|$beforeO" "$(snap "$E3")|$(snap "$OTHER")"
if [ "$ON_WINDOWS" = true ]; then skip "a wiki reached through a link into another checkout (links need privileges on Windows)"
else
  ln -s "$OTHER/docs/second-brain/wiki" "$E3/docs/linked-wiki"
  same "a wiki reached through a link into another checkout: refused (exit 3)" 3 "$(cd "$E3" && WIKI_PATH=docs/linked-wiki bash "$TOOL" eol --recheckout > /dev/null 2>&1; echo $?)"
  rm -f "$E3/docs/linked-wiki"
  same "…neither checkout changed" "$before3|$beforeO" "$(snap "$E3")|$(snap "$OTHER")"
fi
NEST="$WORK/eol-nested"; mkinstall "$NEST" || bad "the nested install could not be built"
git init -q -b main "$NEST/docs/second-brain/wiki" 2>/dev/null
same "a wiki directory that is a repository of its own: refused (exit 3)" 3 "$(cd "$NEST" && bash "$TOOL" eol --check > /dev/null 2> "$WORK/e.err"; echo $?)"
has "…naming it" "$(cat "$WORK/e.err")" "but in $(gp "$NEST")/docs/second-brain/wiki"
NGE="$WORK/nogit-eol"; mkdir -p "$NGE/.sumela" "$NGE/docs/second-brain/wiki"
same "not a git work tree: exit 3" 3 "$( (cd "$NGE" && GIT_CEILING_DIRECTORIES="$WORK" bash "$TOOL" eol --check) > /dev/null 2> "$WORK/e.err"; echo $?)"
has "…said" "$(cat "$WORK/e.err")" "sumela-wiki: eol: $(gp "$NGE") is not in a git work tree"
same "no wiki directory: exit 3" 3 "$( (cd "$E" && WIKI_PATH=docs/none bash "$TOOL" eol --check) > /dev/null 2> "$WORK/e.err"; echo $?)"
same "…said" "sumela-wiki: eol: no wiki directory at docs/none (WIKI_PATH)" "$(cat "$WORK/e.err")"

# ---------------------------------------------------------------------------------------------
echo "== t_fold_table_well_formed"
FOLD="$TOOL_DIR/fold-latin.tsv"
r="$(LC_ALL=C awk -F '\t' '
  { sub(/\r$/, "") }
  /^#/ || /^$/ { next }
  { rows++ }
  NF != 2 { print "line " NR ": " NF " columns"; next }
  $2 !~ /^[a-z][a-z]?$/ { print "line " NR ": the fold is not one or two lowercase ASCII letters: " $2 }
  { c = substr($1, 1, 1); n = length($1)
    if (!((c >= "\302" && c <= "\337" && n == 2) || (c >= "\340" && c <= "\357" && n == 3))) print "line " NR ": not one 2- or 3-byte UTF-8 letter" }
  ($1 in seen) { print "line " NR ": listed twice" }
  { seen[$1] = 1 }
  END { print "rows " rows }' "$FOLD")"
same "every row is <one non-ASCII letter><TAB><a or ab>, no letter twice, 195 rows" "rows 195" "$r"
fold_of() { LC_ALL=C awk -F '\t' -v k="$1" '{ sub(/\r$/, "") } $1 == k { print $2 }' "$FOLD"; }   # CRLF checkouts too
same "the Turkish letters fold as the plan's fixtures need" "o s g i i u c" "$(fold_of ö) $(fold_of ş) $(fold_of ğ) $(fold_of ı) $(fold_of İ) $(fold_of Ü) $(fold_of Ç)"
same "café and München fold to cafe and munchen" "e u" "$(fold_of é) $(fold_of ü)"
same "letters without a base letter take their ASCII spelling" "ss ae oe th" "$(fold_of ß) $(fold_of æ) $(fold_of Œ) $(fold_of þ)"
same "ASCII is not in the table (each twin lowercases A-Z itself)" "" "$(LC_ALL=C awk -F '\t' '{ sub(/\r$/, "") } !/^#/ && $1 ~ /^[ -~]+$/' "$FOLD")"

# ---------------------------------------------------------------------------------------------
echo "== t_wiki_fixture_shape"
if wf_build "$WORK/fx" > "$WORK/fx.log" 2>&1; then ok "wf_build builds the fixture"; else bad "wf_build builds the fixture: $(cat "$WORK/fx.log")"; fi
M="$WF_MAIN"
same "the bases and the branches" \
  "refs/heads/develop refs/heads/feature/alpha-search refs/heads/feature/beta-export refs/heads/feature/delta-cache refs/heads/fix/gamma-timeout refs/heads/main" \
  "$(git -C "$M" for-each-ref --format='%(refname)' refs/heads | tr '\n' ' ' | sed 's/ $//')"
same "origin/HEAD names origin/main" refs/remotes/origin/main "$(git -C "$M" symbolic-ref refs/remotes/origin/HEAD)"
same "two merges on develop's first-parent history" 2 "$(git -C "$M" rev-list --first-parent --merges develop | wc -l | tr -d ' ')"
same "unmerged into develop: beta-export and gamma-timeout" "feature/beta-export fix/gamma-timeout" \
  "$(git -C "$M" for-each-ref --no-merged=develop --format='%(refname:short)' refs/heads | tr '\n' ' ' | sed 's/ $//')"
same "two linked worktrees beside the main checkout" 3 "$(git -C "$M" worktree list --porcelain | LC_ALL=C grep -c '^worktree ')"
has "non-ASCII Latin text in the wiki" "$(cat "$M/docs/second-brain/wiki/active-project-context.md")" "İçerik dışa aktarma"
same "…and a page with a non-ASCII name" yes "$( [ -f "$M/docs/second-brain/wiki/notes-öğrenim.md" ] && echo yes)"
same "an AD without a Status line (pre-v0.18)" 1 "$(LC_ALL=C awk '/^## AD-04/ { f = 1; next } /^## / { f = 0 } f && /Status/ { n++ } END { print (n ? 0 : 1) }' "$M/docs/second-brain/wiki/architecture-decisions.md")"
same "eol --check runs in a worktree through -C" "crlf=" "$(bash "$TOOL" -C "$WF_WT_BETA" eol --check 2>&1 | cut -c1-5)"
dates() { git -C "$1" log --all --format=%ct | LC_ALL=C sort -n | sed -n '1p;$p' | tr '\n' ' '; }
now="$(date +%s)"
read -r first last <<EOF
$(dates "$M")
EOF
if [ "$first" -ge $((now - 31 * 86400)) ] && [ "$last" -le "$now" ] && [ "$first" -lt "$last" ]; then ok "the history lies in the last 30 days, oldest first"
else bad "the history lies in the last 30 days (first $first, last $last, now $now)"; fi
wf_build "$WORK/fx2" > /dev/null 2>&1 && wf_build "$WORK/fx3" > /dev/null 2>&1 && wf_build "$WORK/fx4" > /dev/null 2>&1 ||
  bad "three more builds in the same shell"
offsets() { git -C "$1" log --all --format='%ct %s' | LC_ALL=C sort -n | LC_ALL=C awk 'NR == 1 { f = $1 } { $1 = $1 - f; print }' | tr '\n' '|'; }
same "the fourth build in one shell spaces its commits as the first did (the tick restarts)" "$(offsets "$M")" "$(offsets "$WF_MAIN")"
read -r a4 b4 <<EOF
$(dates "$WF_MAIN")
EOF
if [ $((a4 - first)) -ge 0 ] && [ $((a4 - first)) -le 120 ]; then ok "…and starts again at the build time minus 20 days"
else bad "…and starts again at the build time minus 20 days (first build from $first, fourth from $a4)"; fi
( WF_EPOCH=1767225600 wf_build "$WORK/fx5" > /dev/null 2>&1 ) || bad "a build with WF_EPOCH"
same "WF_EPOCH pins the first commit's date" 1767312000 "$(git -C "$WORK/fx5/main" log --reverse --format=%ct main | head -1)"
# A developer's global config: hooks, an excludes file that drops *.md, and core.autocrlf.
HOSTILE="$WORK/hostile"; mkdir -p "$HOSTILE/hooks"
for h in post-commit post-receive reference-transaction; do
  printf '#!/bin/sh\necho %s >> "%s/hook-ran"\n' "$h" "$HOSTILE" > "$HOSTILE/hooks/$h"; chmod 755 "$HOSTILE/hooks/$h"
done
printf '*.md\n' > "$HOSTILE/excludes"
printf '[core]\n\thooksPath = %s/hooks\n\texcludesFile = %s/excludes\n\tautocrlf = input\n[commit]\n\tgpgsign = true\n' "$HOSTILE" "$HOSTILE" > "$HOSTILE/gitconfig"
( unset WF_GITCONFIG; GIT_CONFIG_GLOBAL="$HOSTILE/gitconfig" wf_build "$WORK/fx6" > "$WORK/fx6.log" 2>&1 ) || bad "a build under a developer's global config: $(tail -3 "$WORK/fx6.log")"
same "a global core.hooksPath never runs in the fixtures" no "$( [ -e "$HOSTILE/hook-ran" ] && echo yes || echo no)"
same "a global core.excludesFile never drops fixture files" yes "$(git -C "$WORK/fx6/main" ls-files --error-unmatch docs/second-brain/wiki/_INDEX.md > /dev/null 2>&1 && echo yes || echo no)"
# The developer's XDG attributes and ignore files never reach the fixtures either.
mkdir -p "$HOSTILE/xdg/git"; printf '*.md\n' > "$HOSTILE/xdg/git/ignore"; printf '*.md text eol=crlf\n' > "$HOSTILE/xdg/git/attributes"
( unset WF_GITCONFIG; export XDG_CONFIG_HOME="$HOSTILE/xdg"; wf_build "$WORK/fx7" > "$WORK/fx7.log" 2>&1 ) || bad "a build under a developer's XDG git files: $(tail -3 "$WORK/fx7.log")"
same "a global ignore file (XDG) never drops fixture files" yes "$(git -C "$WORK/fx7/main" ls-files --error-unmatch docs/second-brain/wiki/_INDEX.md > /dev/null 2>&1 && echo yes || echo no)"
same "…and a global attributes file never applies" "unspecified" "$(XDG_CONFIG_HOME="$HOSTILE/xdg" GIT_CONFIG_GLOBAL="$WORK/fx7/gitconfig" git -C "$WORK/fx7/main" check-attr eol -- docs/second-brain/wiki/_INDEX.md | sed 's/.*: eol: //')"
same "the fixture's global config holds the caller's core.autocrlf and nothing else (and empty attributes and ignore files)" \
  "core.attributesfile=$(gp "$WORK")/fx6/git-empty core.excludesfile=$(gp "$WORK")/fx6/git-empty core.autocrlf=input" "$(git config --file "$WORK/fx6/gitconfig" --list | tr '\n' ' ' | sed 's/ $//')"
same "this suite's own global config holds only core.autocrlf, when the caller has one" \
  "${CALLER_AUTOCRLF:+core.autocrlf=$CALLER_AUTOCRLF}" "$(git config --file "$WF_GITCONFIG" --list | grep -v '^core.attributesfile=\|^core.excludesfile=' | tr '\n' ' ' | sed 's/ $//')"

# ---------------------------------------------------------------------------------------------
echo "== t_scale_fixture_shape"
if wsf_build "$WORK/sc" > "$WORK/sc.log" 2>&1; then ok "wsf_build builds the scale fixture (${WSF_SECONDS} s)"; else bad "wsf_build builds the scale fixture: $(tail -5 "$WORK/sc.log")"; fi
SM="$WSF_MAIN"
same "≈1,300 refs" 1300 "$(git -C "$SM" for-each-ref | wc -l | tr -d ' ')"
same "120 unmerged branches (into either base)" "120 120" \
  "$(git -C "$SM" for-each-ref --no-merged=develop refs/remotes/origin/feature | wc -l | tr -d ' ') $(git -C "$SM" for-each-ref --no-merged=main refs/remotes/origin/feature/open-* | wc -l | tr -d ' ')"
same "14 linked worktrees" 15 "$(git -C "$SM" worktree list --porcelain | LC_ALL=C grep -c '^worktree ')"
same "500 task records, 160 summaries" "500 160" \
  "$(ls "$SM/docs/second-brain/wiki/_tasks" | wc -l | tr -d ' ') $(ls "$SM/docs/second-brain/wiki/session-summaries" | wc -l | tr -d ' ')"
d90="$(git -C "$SM" rev-list --first-parent --merges --since=90.days develop | wc -l | tr -d ' ')"
m90="$(git -C "$SM" rev-list --first-parent --merges --since=90.days main | wc -l | tr -d ' ')"
if [ "$d90" -ge 10 ] && [ "$m90" -ge 10 ]; then ok "both bases took at least 10 merges in 90 days (develop $d90, main $m90)"
else bad "both bases took at least 10 merges in 90 days (develop $d90, main $m90)"; fi
recent="$(git -C "$SM" for-each-ref --no-merged=develop --format='%(committerdate:unix)' refs/remotes/origin/feature |
  LC_ALL=C awk -v c=$(( $(date +%s) - 90 * 86400 )) '$1 >= c { n++ } END { print n + 0 }')"
if [ "$recent" -gt 0 ] && [ "$recent" -lt 120 ]; then ok "a 90-day cut keeps some unmerged branches and drops others ($recent of 120 kept)"
else bad "a 90-day cut keeps some unmerged branches and drops others ($recent of 120 kept)"; fi
same "the main checkout is clean" "" "$(git -C "$SM" status --porcelain)"

echo ""
echo "test_wiki_common.sh: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
