#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# tests/test_refresh_lines.sh - scripts/lib/sumela-refresh.sh and its .list (R1-32): the framework
# text that migration steps 0.20.1-01, -02, -08 and -09 refresh in files the project owns.
#   list     every @@new block is what AGENTS.md.template and setup's CI workflow hold now
#   replace  only whole old text is replaced; every other byte, the line ends, a missing final
#            newline and the mode stay; a second run changes nothing; --revert gives HEAD's bytes
#   keep     text the project edited is never changed (exit 3) and accepted once it says the new thing
#   refuse   a symbolic link, a wiki path git would read as a pattern, wrong arguments
# Run from anywhere:  bash tests/test_refresh_lines.sh
# Exit 0 = all assertions passed, 1 = a failure (printed above).
# -----------------------------------------------------------------------------
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
WORK="$(mktemp -d)" && [ -n "$WORK" ] && [ -d "$WORK" ] || { echo "FAIL: mktemp -d" >&2; exit 1; }
trap 'rm -rf "$WORK"' EXIT
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_PREFIX WIKI_PATH
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=t@example.com
PASS=0 FAIL=0
ok()   { echo "  PASS  $1"; PASS=$((PASS + 1)); }
bad()  { echo "  FAIL  $1"; FAIL=$((FAIL + 1)); }
same() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (expected '$2', got '$3')"; fi; }
has()  { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1 (wanted '$3' in: $2)" ;; esac; }
g()    { git -c commit.gpgsign=false -c core.hooksPath="$WORK/no-hooks" -c core.autocrlf=false -c init.defaultBranch=main "$@"; }
sum()  { cksum < "$1"; }
mode_of() { ls -l "$1" | cut -c1-10; }
LIST="$REPO_ROOT/scripts/lib/sumela-refresh.list"

# block <item> <old|new>: its lines
block() { LC_ALL=C awk -v it="$1" -v w="@@$2" '{ sub(/\r$/, "") } $1 == "@@item" { on = ($2 == it); b = 0; next } on && /^@@/ { b = ($1 == w); next } on && b' "$LIST"; }
# within <haystack file> <needle text>: the needle's lines stand together in the file
within() { NEEDLE="$2" LC_ALL=C awk 'BEGIN { n = split(ENVIRON["NEEDLE"], q, "\n") } { sub(/\r$/, ""); a[NR] = $0 } END { for (i = 1; i <= NR; i++) { for (j = 1; j <= n && a[i + j - 1] == q[j]; j++); if (j > n) { print "yes"; exit } } print "no" }' "$1"; }

echo "== the list says what the templates say"
for i in index-row search-row tier-3-row upgrade-bullet; do
  same "$i: new is a line of AGENTS.md.template" yes "$(within "$REPO_ROOT/AGENTS.md.template" "$(block "$i" new)")"
  same "$i: old is not" no "$(within "$REPO_ROOT/AGENTS.md.template" "$(block "$i" old)")"
done
for i in shell-syntax powershell-parse; do for s in sh ps1; do
  same "$i: new is what setup.$s writes" yes "$(within "$REPO_ROOT/scripts/setup.$s" "$(block "$i" new)")"
  same "$i: old is not" no "$(within "$REPO_ROOT/scripts/setup.$s" "$(block "$i" old)")"
done; done

# fixture <dir>: an install whose files hold the old text between lines of the project's own
fixture() {
  mkdir -p "$1/scripts/lib" "$1/.github/workflows" "$1/docs/second-brain/wiki" &&
  cp "$REPO_ROOT/scripts/lib/sumela-refresh.sh" "$LIST" "$1/scripts/lib/" &&
  { echo '# Ours'; block index-row old; block search-row old; echo 'a line  of ours	'; block tier-3-row old; echo; block upgrade-bullet old; printf 'the end'; } > "$1/AGENTS.md" &&
  { echo 'jobs:'; echo '  ours: {}'; block shell-syntax old; block powershell-parse old; echo '      - name: Ours'; } > "$1/.github/workflows/sumela-validate.yml" &&
  printf 'ours.png binary' > "$1/.gitattributes" && echo log > "$1/docs/second-brain/wiki/_LOG.md" &&
  chmod 640 "$1/AGENTS.md" && g init -q "$1" && g -C "$1" add -A && g -C "$1" commit -qm base
}
r() { OUT="$(cd "$WORK" && bash "$D/scripts/lib/sumela-refresh.sh" "$@" 2>&1)"; RC=$?; }

for eol in LF CRLF; do
  echo "== old text is replaced, nothing else ($eol)"
  D="$WORK/a $eol"; fixture "$D" || { bad "fixture"; continue; }
  if [ "$eol" = CRLF ]; then
    for f in AGENTS.md .github/workflows/sumela-validate.yml .gitattributes; do
      LC_ALL=C awk '{ printf "%s%s\r", (NR > 1 ? "\n" : ""), $0 }' "$D/$f" > "$WORK/x" && printf '\n' >> "$WORK/x" && cat "$WORK/x" > "$D/$f"
    done
    g -C "$D" commit -qam crlf
  fi
  A0="$(sum "$D/AGENTS.md")"; C0="$(sum "$D/.github/workflows/sumela-validate.yml")"; G0="$(sum "$D/.gitattributes")"; M0="$(mode_of "$D/AGENTS.md")"
  for grp in "agents-lookup 3" "agents-upgrade 1" "ci-parse 2" "wiki-eol 1"; do
    n="${grp#* }"; grp="${grp% *}"
    r "$grp" --check; same "$grp --check: exit 1" 1 "$RC"; has "...and its count" "$OUT" "$grp pending=$n edited=0"
    r "$grp" --plan;  same "$grp --plan: exit 0" 0 "$RC"
    same "...and no file changed yet by this group's check and plan" "" "$(cd "$D" && git status --porcelain | grep -v "$( [ "$grp" = agents-upgrade ] && echo AGENTS || echo none)" | grep "$(case $grp in agents*) echo AGENTS ;; ci*) echo workflows ;; *) echo gitattributes ;; esac)")"
    r "$grp" --apply; same "$grp --apply: exit 0" 0 "$RC"; has "...ends with ok" "$OUT" "$grp ok"
    r "$grp" --check; same "$grp --check now: exit 0" 0 "$RC"; same "...one line" "$grp ok" "$OUT"
  done
  cr() { if [ "$eol" = CRLF ]; then awk '{ printf "%s\r\n", $0 }'; else cat; fi; }
  { echo '# Ours'; block index-row new; block search-row new; echo 'a line  of ours	'; block tier-3-row new; echo; block upgrade-bullet new; echo 'the end'; } | cr > "$WORK/want"
  [ "$eol" = CRLF ] || { printf '%s' "$(cat "$WORK/want")" > "$WORK/x"; mv "$WORK/x" "$WORK/want"; }
  if cmp -s "$WORK/want" "$D/AGENTS.md"; then ok "AGENTS.md is exactly the old file with the new lines"; else bad "AGENTS.md is exactly the old file with the new lines"; diff "$WORK/want" "$D/AGENTS.md" | head -5; fi
  { echo 'jobs:'; echo '  ours: {}'; block shell-syntax new; block powershell-parse new; echo '      - name: Ours'; } | cr > "$WORK/want"
  if cmp -s "$WORK/want" "$D/.github/workflows/sumela-validate.yml"; then ok "the CI workflow is exactly the old file with the new steps"; else bad "the CI workflow is exactly the old file with the new steps"; fi
  printf 'docs/second-brain/wiki/** text=auto eol=lf\nours.png binary\n' | cr > "$WORK/want"
  [ "$eol" = CRLF ] || { printf '%s' "$(cat "$WORK/want")" > "$WORK/x"; mv "$WORK/x" "$WORK/want"; }
  if cmp -s "$WORK/want" "$D/.gitattributes"; then ok ".gitattributes gained one line"; else bad ".gitattributes gained one line"; fi
  same "the mode stays" "$M0" "$(mode_of "$D/AGENTS.md")"
  B="$(sum "$D/AGENTS.md")"; r agents-lookup --apply; same "a second --apply: exit 0" 0 "$RC"; same "...changes nothing" "$B" "$(sum "$D/AGENTS.md")"
  r agents-lookup --revert; same "--revert of one group: exit 0" 0 "$RC"
  r agents-lookup --check; has "...takes its lines back" "$OUT" "pending=3"
  r agents-upgrade --check; same "...and leaves the other group's" "agents-upgrade ok" "$OUT"
  r agents-upgrade --revert; same "AGENTS.md is HEAD's again" "$A0" "$(sum "$D/AGENTS.md")"
  r ci-parse --revert; same "the workflow is HEAD's again" "$C0" "$(sum "$D/.github/workflows/sumela-validate.yml")"
  r wiki-eol --revert
  if [ "$eol" = CRLF ]; then same ".gitattributes is HEAD's again" "$G0" "$(sum "$D/.gitattributes")"
  else same ".gitattributes lost the line" "ours.png binary" "$(cat "$D/.gitattributes")"; fi
  r ci-parse --revert; has "nothing left to put back" "$OUT" "nothing to put back"
  same "no temporary file is left" "" "$(find "$D" -name '*.sumela-tmp.*' -not -path '*/.git/*')"
done

echo "== the maintenance rule, and the .gitattributes pins"
D="$WORK/a CRLF"; g -C "$D" checkout -q -- .; MR=.sumela/rules/operational_excellence_maintenance.md
for i in parity-list health-check; do
  same "$i: new is in the rule's template" yes "$(within "$REPO_ROOT/$MR.template" "$(block "$i" new)")"; same "$i: old is not" no "$(within "$REPO_ROOT/$MR.template" "$(block "$i" old)")"
done
r maintenance-rule --check; same "no such rule file: absent, exit 1" "1 maintenance-rule absent: no $MR" "$RC $OUT"
mkdir -p "$D/.sumela/rules"; { echo '# Ops'; block parity-list old; echo '- _LOG.md completeness (no silent commits)'; echo; block health-check old; echo 'ours'; } > "$D/$MR"; g -C "$D" add "$MR"; g -C "$D" commit -qm rule; B="$(sum "$D/$MR")"
r maintenance-rule --check; same "the old lines: pending" "maintenance-rule pending=2 edited=0" "$OUT"
r maintenance-rule --apply; same "--apply: exit 0" 0 "$RC"; { echo '# Ops'; block parity-list new; echo '- _LOG.md completeness (no silent commits)'; echo; block health-check new; echo 'ours'; } > "$WORK/want"
if cmp -s "$WORK/want" "$D/$MR"; then ok "...exactly the new lines"; else bad "...exactly the new lines"; fi
g -C "$D" commit -qam new; r maintenance-rule --revert; has "--revert after the commit says why nothing was put back" "$OUT" "HEAD already holds the new text"; same "...exit 3, so the runner keeps the ledger entry" 3 "$RC"
g -C "$D" reset -q --soft HEAD~1; r maintenance-rule --revert; same "...with the commit undone it puts the old text back" "$B" "$(sum "$D/$MR")"; g -C "$D" reset -q --hard
printf '# Ops
our own list
' > "$D/$MR"; r maintenance-rule --check; same "a rule without the section: ok" "0 maintenance-rule ok" "$RC $OUT"; g -C "$D" checkout -q -- .
cp "$REPO_ROOT/scripts/lib/sumela-eol.sh" "$REPO_ROOT/scripts/lib/sumela-gitattributes.list" "$D/scripts/lib/"
r lf-pins --plan; same "lf-pins --plan: exit 0" 0 "$RC"; has "...names a missing line" "$OUT" "missing from .gitattributes: scripts/lib/sumela-context-budgets.tsv text eol=lf"
r lf-pins --check; same "--check: exit 1" 1 "$RC"
grep -v 'tsv' "$D/scripts/lib/sumela-gitattributes.list" | tr -d '\r' | sed 's/$/'"$(printf '\r')"'/' >> "$D/.gitattributes"; g -C "$D" commit -qam pins; G1="$(sum "$D/.gitattributes")"
r lf-pins --check; same "a v0.20.0 block: two lines to add" "lf-pins pending=2 edited=0" "$OUT"
r lf-pins --apply; same "--apply: exit 0" 0 "$RC"; has "...ok" "$OUT" "lf-pins ok"; r lf-pins --check; same "...--check agrees" "0 lf-pins ok" "$RC $OUT"
r lf-pins --revert; same "--revert: HEAD's bytes" "$G1" "$(sum "$D/.gitattributes")"; r lf-pins --revert; has "...a second one: nothing" "$OUT" "nothing to put back"
r lf-pins --apply; mkdir -p "$D/.sumela/migrations-applied"; printf 'status: done\n' > "$D/.sumela/migrations-applied/0.20.0-02@0.20.1"; G2="$(sum "$D/.gitattributes")"
r lf-pins --revert; same "--revert when step 0.20.0-02 of this upgrade added the lines: refused, unchanged" "3 $G2" "$RC $(sum "$D/.gitattributes")"
g -C "$D" add .sumela/migrations-applied; g -C "$D" commit -qm ledger -- .sumela/migrations-applied; r lf-pins --revert; same "...a step of an earlier upgrade does not hold it back" "0 $G1" "$RC $(sum "$D/.gitattributes")"; g -C "$D" reset -q --hard HEAD~1
g -C "$D" reset -q --hard HEAD~2

echo "== CRLF files under an awk that reads text mode unless BINMODE=3 (Git for Windows)"
mkdir -p "$WORK/shim"; REAL_AWK="$(command -v awk)"
cat > "$WORK/shim/awk" <<EOF
#!/usr/bin/env bash
case " \$* " in *" BINMODE=3 "*) exec "$REAL_AWK" "\$@" ;; esac
a=() n=0 files=0
for x in "\$@"; do
  if [ -f "\$x" ]; then n=\$((n + 1)) files=1; tr -d '\\r' < "\$x" > "$WORK/shim/f\$n"; x="$WORK/shim/f\$n"; fi
  a+=("\$x")
done
if [ "\$files" = 1 ]; then exec "$REAL_AWK" "\${a[@]}"; else tr -d '\\r' | "$REAL_AWK" "\${a[@]}"; fi
EOF
chmod +x "$WORK/shim/awk"
printf 'a\r\n' > "$WORK/x"; same "the stand-in drops a CR without BINMODE" "1 2" "$("$WORK/shim/awk" '{ print length($0) }' "$WORK/x") $("$WORK/shim/awk" -v BINMODE=3 '{ print length($0) }' "$WORK/x")"
D="$WORK/a CRLF"; g -C "$D" checkout -q -- .
for grp in agents-lookup agents-upgrade ci-parse wiki-eol; do
  OUT="$(PATH="$WORK/shim:$PATH" bash "$D/scripts/lib/sumela-refresh.sh" "$grp" --apply 2>&1)"; same "$grp --apply: exit 0" 0 "$?"
done
for f in AGENTS.md .github/workflows/sumela-validate.yml .gitattributes; do
  same "$f: every line still ends in CRLF" "$(wc -l < "$D/$f" | tr -d ' ')" "$(tr -cd '\r' < "$D/$f" | wc -c | tr -d ' ')"
done
g -C "$D" show HEAD:AGENTS.md > "$WORK/x"
if [ "$(sum "$D/AGENTS.md")" = "$(sum "$WORK/x")" ]; then bad "AGENTS.md was refreshed"; else ok "AGENTS.md was refreshed"; fi
for grp in agents-lookup agents-upgrade ci-parse wiki-eol; do PATH="$WORK/shim:$PATH" bash "$D/scripts/lib/sumela-refresh.sh" "$grp" --revert >/dev/null 2>&1; done
same "--revert gives HEAD's bytes back" "" "$(g -C "$D" diff --stat HEAD)"

echo "== text the project edited is kept"
D="$WORK/edited"; fixture "$D"
sed 's/Human-readable catalog/Our own catalog/; s/^- \*\*Upgrade:\*\* run/- **Upgrade (ask Ops first):** run/' "$D/AGENTS.md" > "$WORK/x" && cat "$WORK/x" > "$D/AGENTS.md"
sed 's/^          set -e$/          set -eu/' "$D/.github/workflows/sumela-validate.yml" > "$WORK/x" && cat "$WORK/x" > "$D/.github/workflows/sumela-validate.yml"
B="$(sum "$D/AGENTS.md")"
r agents-upgrade --check; same "an edited Upgrade bullet: --check exits 1" 1 "$RC"; has "...as edited" "$OUT" "agents-upgrade pending=0 edited=1"
r agents-upgrade --apply; same "...--apply exits 3" 3 "$RC"; has "...shows the new text" "$OUT" "new: - **Upgrade:** never run"; same "...changes nothing" "$B" "$(sum "$D/AGENTS.md")"
r agents-lookup --apply; same "one edited row among three: exit 3" 3 "$RC"; has "...the others are done" "$OUT" "agents-lookup pending=0 edited=1"
has "...the project's row is as it was" "$(cat "$D/AGENTS.md")" '| `wiki/_INDEX.md` | Our own catalog |'
has "...the next row is new" "$(cat "$D/AGENTS.md")" 'searched with `sumela-wiki.sh search'
r ci-parse --apply; same "one edited CI step: exit 3" 3 "$RC"; has "...it is kept" "$(cat "$D/.github/workflows/sumela-validate.yml")" "set -eu"; has "...the other is new" "$(cat "$D/.github/workflows/sumela-validate.yml")" "ls-files -- '*.ps1'"
sed 's#^- \*\*Upgrade (ask Ops first).*#- **Upgrade (ask Ops first):** follow scripts/sumela-migrations/README.md of the new release, never scripts/update.sh#' "$D/AGENTS.md" > "$WORK/x" && cat "$WORK/x" > "$D/AGENTS.md"
r agents-upgrade --check; same "the project's own wording of the new text is ok" "0 agents-upgrade ok" "$RC $OUT"
printf 'nothing about it\n' > "$D/AGENTS.md"; r agents-lookup --check; same "a file that never names the subject is ok" "0 agents-lookup ok" "$RC $OUT"

echo "== absent files and refusals"
rm "$D/AGENTS.md" "$D/.github/workflows/sumela-validate.yml"
r ci-parse --check; same "no workflow: --check exits 1" "1 ci-parse absent: no .github/workflows/sumela-validate.yml" "$RC $OUT"
r ci-parse --apply; same "...--apply creates nothing" "0 no" "$RC $([ -e "$D/.github/workflows/sumela-validate.yml" ] && echo yes || echo no)"
g -C "$D" rm -q --cached .gitattributes; g -C "$D" commit -qm "no attributes"; rm "$D/.gitattributes"
r wiki-eol --apply; same "no .gitattributes: --apply creates it" "docs/second-brain/wiki/** text=auto eol=lf" "$(cat "$D/.gitattributes")"
r wiki-eol --revert; same "...--revert removes it" no "$([ -e "$D/.gitattributes" ] && echo yes || echo no)"
printf 'docs/** text eol=lf\n' > "$D/.gitattributes"; r wiki-eol --check; same "a broader LF rule of the project is enough" "0 wiki-eol ok" "$RC $OUT"
printf '** eol=crlf\n' > "$D/docs/second-brain/wiki/.gitattributes"; r wiki-eol --apply; same "a rule of the project that says otherwise: exit 3" 3 "$RC"; has "...left, and named" "$OUT" "a rule of this project says eol=crlf"; r wiki-eol --plan; has "...--plan says edited" "$OUT" "wiki-eol pending=0 edited=1"; rm "$D/docs/second-brain/wiki/.gitattributes"
W=docs/second-brain/wiki
printf '\357\273\277*.pdf binary\r\n*.eml -text\r\n' > "$D/.gitattributes"; r wiki-eol --apply; same "a file with a byte order mark: exit 0" 0 "$RC"
printf '\357\273\277%s text=auto eol=lf\r\n*.pdf binary\r\n*.eml -text\r\n' "$W/**" > "$WORK/want"
if cmp -s "$WORK/want" "$D/.gitattributes"; then ok "...the line goes first, after the mark"; else bad "...the line goes first, after the mark"; fi
cp "$D/.gitattributes" "$WORK/bom"; r wiki-eol --revert; printf '\357\273\277*.pdf binary\r\n*.eml -text\r\n' > "$WORK/want"
if cmp -s "$WORK/want" "$D/.gitattributes"; then ok "...--revert takes it out and keeps the mark"; else bad "...--revert takes it out and keeps the mark"; fi; cp "$WORK/bom" "$D/.gitattributes"
same "...the project's binary and -text rules still win" "unset unset auto" "$(cd "$D" && git check-attr text -- $W/b.pdf $W/m.eml $W/p.md | sed 's/.*: //' | tr '\n' ' ' | sed 's/ $//')"
for x in 'AGENTS.md agents-lookup' '.gitattributes wiki-eol'; do
  f="${x% *}"; cp "$D/$f" "$WORK/keep"; printf 'keep\000 this\n' >> "$D/$f"; [ "$f" = AGENTS.md ] || printf 'a\000b\n' > "$D/$f"; B="$(sum "$D/$f")"
  r "${x#* }" --apply; same "$f with a NUL byte: refused" 3 "$RC"; same "...unchanged" "$B" "$(sum "$D/$f")"; cat "$WORK/keep" > "$D/$f"
done
mkdir -p "$WORK/a tmp"; SP="$WORK/a CRLF"; g -C "$SP" checkout -q -- .; r2() { OUT="$(TMPDIR="$WORK/a tmp" bash "$SP/scripts/lib/sumela-refresh.sh" "$@" 2>&1)"; RC=$?; }
r2 agents-lookup --apply; r2 agents-lookup --revert; same "a TMPDIR with a space: --revert works" "0 " "$RC $(g -C "$SP" diff --stat HEAD)"; same "...nothing left there" "" "$(ls -A "$WORK/a tmp")"
if ln -s "$WORK" "$WORK/probe" 2>/dev/null && [ -L "$WORK/probe" ]; then
  mkdir "$WORK/out"; mv "$SP/.github/workflows" "$WORK/out/wf"; ln -s "$WORK/out/wf" "$SP/.github/workflows"; B="$(sum "$WORK/out/wf/sumela-validate.yml")"
  r2 ci-parse --apply; same "a linked directory above the file: refused" 3 "$RC"; same "...the file it leads to is unchanged" "$B" "$(sum "$WORK/out/wf/sumela-validate.yml")"
else echo "  SKIP  a linked directory (this file system makes none)"; fi

OUT="$(WIKI_PATH='notes [x]' bash "$D/scripts/lib/sumela-refresh.sh" wiki-eol --apply 2>&1)"; same "a wiki path git reads as a pattern is refused" 3 "$?"
if ln -s target.md "$D/AGENTS.md" 2>/dev/null && [ -L "$D/AGENTS.md" ]; then
  block upgrade-bullet old > "$D/target.md"; B="$(sum "$D/target.md")"
  r agents-upgrade --apply; same "a symbolic link is refused" 3 "$RC"; same "...its target is as it was" "$B" "$(sum "$D/target.md")"
else echo "  SKIP  a symbolic link (this file system makes none)"; fi
for a in "" "agents-lookup" "nope --check" "ci-parse --force" "ci-parse --check --apply"; do
  # shellcheck disable=SC2086
  r $a; same "usage: '$a'" 2 "$RC"
done

echo ""; echo "refresh lines: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
