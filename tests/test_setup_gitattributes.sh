#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# tests/test_setup_gitattributes.sh — setup pins the framework's scripts and hooks to LF.
#
# Git for Windows checks text out with CRLF by default (core.autocrlf=true). Git Bash runs a CRLF
# script, but bash in WSL, Linux or macOS cannot run one or an extension-less hook ("env: bash\r").
# setup.sh and setup.ps1 write the lines of scripts/lib/sumela-gitattributes.list into the
# project's .gitattributes (follow-up B.8).
#
#   t_list_pins_every_framework_script   under the list's lines alone, every tracked shell script
#                                        of the framework (a *.sh, or a file with a shell shebang,
#                                        under scripts/ or .sumela/) and every hook resolves to
#                                        eol=lf, while a project's own scripts stay unpinned (no
#                                        repo-wide *.sh rule)
#   t_setup_sh_writes_pins_once          a fresh install: each line once, under one marker, and
#                                        `git check-attr eol` says lf for a framework script and a
#                                        hook; the wiki gets its own rule, which leaves an image as
#                                        it is; a second run leaves .gitattributes byte for byte
#   t_setup_sh_from_its_own_directory    `cd scripts && bash setup.sh` still finds the lists beside
#                                        it: the pins and the managed .gitignore block are written
#   t_setup_sh_backfills_missing_lines   an install that has the marker and some of the lines,
#                                        with CRLF line ends and no final newline: only the missing
#                                        lines are added, each on a line of its own
#   t_setup_ps1_writes_the_same_lines    setup.ps1 (with pwsh) writes the same lines in the same
#                                        order, once, and backfills as setup.sh does
#   t_add_pins                           scripts/lib/sumela-eol.sh --add-pins (and its PowerShell
#                                        twin), what migration steps run: only missing lines, at the
#                                        end of the marker's block, in the file's own line ends,
#                                        every other byte kept; a second run adds nothing; a
#                                        project's own later rule still wins; a link, a directory,
#                                        a read-only or a UTF-16 file is refused, unchanged; both
#                                        shells write the same bytes
#   t_notes_name_the_same_marker         migration step 0.20.0-02 names the marker setup writes
#
# Run from anywhere:  bash tests/test_setup_gitattributes.sh
# Exit 0 = all assertions passed, 1 = a failure (printed above).
# -----------------------------------------------------------------------------
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
LIST="$REPO_ROOT/scripts/lib/sumela-gitattributes.list"

PASS=0 FAIL=0
ok()   { echo "  PASS  $1"; PASS=$((PASS + 1)); }
bad()  { echo "  FAIL  $1"; FAIL=$((FAIL + 1)); }
same() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (expected '$2', got '$3')"; fi; }

WORK="$(mktemp -d)" && [ -n "$WORK" ] && [ -d "$WORK" ] || { echo "FAIL: cannot create a temporary directory (mktemp -d)" >&2; exit 1; }
trap 'rm -rf "$WORK"' EXIT
WORK="$(cd "$WORK" && pwd -P)" && [ -n "$WORK" ] || { echo "FAIL: cannot enter the temporary directory" >&2; exit 1; }
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_PREFIX
export SUMELA_SKIP_MEMORY_SETUP=1 QDRANT_HOST=127.0.0.1 QDRANT_PORT=1
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=t@example.com
g() { git -c commit.gpgsign=false -c core.hooksPath="$WORK/no-hooks" -c init.defaultBranch=main "$@"; }
PWSH="$(command -v pwsh 2>/dev/null || true)"
MARKER="# SumelaOS — LF line ends for framework files: bash in WSL, Linux or macOS cannot run them with CRLF"

WIKI_LINE="docs/second-brain/wiki/** text=auto eol=lf"

[ -f "$LIST" ] || { echo "FAIL: $LIST missing"; exit 1; }
list_lines() { tr -d '\r' < "$LIST" | grep -vE '^[[:space:]]*(#|$)'; }
LINES="$(list_lines)"
NLINES="$(printf '%s\n' "$LINES" | wc -l | tr -d ' ')"

# A project as bootstrap.sh lays it out: the framework's files from this working tree, in a fresh
# repository (so no .gitattributes of this repository comes along).
seed() {
  local dst="$1"
  mkdir -p "$dst"
  ( cd "$REPO_ROOT" && git -c core.quotePath=false ls-files -z -c -o --exclude-standard -- .sumela scripts AGENTS.md.template \
      CLAUDE.md.template .clinerules.template .cursor .kilocode .trae .opencode docs/second-brain/template |
      while IFS= read -r -d '' p; do [ -f "$p" ] && printf '%s\0' "$p"; done ) > "$WORK/seed.list"
  ( cd "$REPO_ROOT" && tar -c -f - --null -T "$WORK/seed.list" ) | tar -x -f - -C "$dst" || return 1
  g init -q "$dst" && g -C "$dst" config core.autocrlf false && g -C "$dst" add -A && g -C "$dst" commit -qm vendor
}
# count_line <file> <line>: how many whole lines of the file equal <line> (CRs ignored)
count_line() { tr -d '\r' < "$1" | grep -cxF -- "$2"; }
attr() { git -C "$1" check-attr eol -- "${@:2}" | sed 's/.*: eol: //' | tr '\n' ' ' | sed 's/ $//'; }

echo "setup: LF pins for the framework's scripts and hooks"

echo "== t_list_pins_every_framework_script"
P="$WORK/attr"; mkdir -p "$P"; g init -q "$P"
printf '%s\n' "$LINES" > "$P/.gitattributes"
( cd "$REPO_ROOT" && git ls-files -- scripts .sumela ) > "$WORK/tracked"
: > "$WORK/scripts"
while IFS= read -r p; do
  case "$p" in
    *.sh|.sumela/git-hooks/*) printf '%s\n' "$p" >> "$WORK/scripts" ;;
    *) head -n 1 "$REPO_ROOT/$p" 2>/dev/null | LC_ALL=C grep -qE '^#!.*(/bash|/sh|env bash|env sh)' && printf '%s\n' "$p" >> "$WORK/scripts" ;;
  esac
done < "$WORK/tracked"
n="$(wc -l < "$WORK/scripts" | tr -d ' ')"
unpinned="$(git -C "$P" check-attr --stdin eol < "$WORK/scripts" | LC_ALL=C grep -v ': eol: lf$' | sed 's/: eol: .*//' | tr '\n' ' ')"
same "every one of the framework's $n tracked shell scripts and hooks resolves to eol=lf" "" "$unpinned"
LC_ALL=C grep -qx '.sumela/git-hooks/pre-commit' "$WORK/scripts" && ok "…the extension-less hooks among them" || bad "…the extension-less hooks among them"
same "a project's own scripts stay unpinned (no repo-wide *.sh rule)" "unspecified unspecified unspecified unspecified" \
  "$(attr "$P" scripts/deploy.sh build.sh tools/run.sh scripts/lib/helpers.sh)"
same "the list has no repo-wide line" "" "$(printf '%s\n' "$LINES" | LC_ALL=C grep -E '^(\*|\*\*/)' || true)"

echo "== t_setup_sh_writes_pins_once"
P="$WORK/fresh"
if ! seed "$P"; then bad "could not seed a project"; else
  if ( cd "$P" && bash scripts/setup.sh --non-interactive --project-name Demo --ides claude ) > "$WORK/fresh.log" 2>&1; then
    ok "setup.sh exits 0"
  else
    bad "setup.sh exits 0"; tail -15 "$WORK/fresh.log" | sed 's/^/        /'
  fi
  if [ -f "$P/.gitattributes" ]; then
    twice=""; while IFS= read -r l; do [ "$(count_line "$P/.gitattributes" "$l")" = 1 ] || twice="$twice [$l]"; done <<EOF
$LINES
EOF
    same "each of the list's $NLINES lines is in .gitattributes once" "" "$twice"
    same "…under one marker" 1 "$(count_line "$P/.gitattributes" "$MARKER")"
    same "…in the list's order, right below the marker" "$LINES" "$(tr -d '\r' < "$P/.gitattributes" | M="$MARKER" awk 'f { print } $0 == ENVIRON["M"] { f = 1 }')"
    same "…next to the union rule, which stays" 1 "$(count_line "$P/.gitattributes" "docs/second-brain/wiki/_LOG.md merge=union")"
    same "…and one LF rule for the wiki" 1 "$(count_line "$P/.gitattributes" "$WIKI_LINE")"
    same "git check-attr: the wiki's pages, at any depth, are eol=lf" "lf lf" "$(attr "$P" docs/second-brain/wiki/_LOG.md docs/second-brain/wiki/_tasks/2026-01-05-alpha.md)"
    # an image saved under the wiki, and a page written with CRLF
    printf '\211PNG\r\n\032\n\000\000\000\rIHDR\r\n\000' > "$P/docs/second-brain/wiki/shot.png"; printf 'a\r\nb\r\n' > "$P/docs/second-brain/wiki/crlf.md"
    g -C "$P" add docs/second-brain/wiki/shot.png docs/second-brain/wiki/crlf.md 2> /dev/null
    if git -C "$P" cat-file blob :docs/second-brain/wiki/shot.png | cmp -s - "$P/docs/second-brain/wiki/shot.png"; then ok "…an image under the wiki is stored byte for byte"; else bad "…an image under the wiki is stored byte for byte"; fi
    same "…and a CRLF page is stored with LF" 0 "$(git -C "$P" cat-file blob :docs/second-brain/wiki/crlf.md | LC_ALL=C tr -cd '\r' | wc -c | tr -d ' ')"
    same "the live wiki holds no page made from the task and focus templates" "" "$(cd "$P/docs/second-brain/wiki" && ls | grep -E '^(task|team-member)' || true)"
    same "git check-attr: a framework script, a lib, a hook and a skill script are eol=lf" "lf lf lf lf" \
      "$(attr "$P" scripts/update.sh scripts/lib/sumela-state.sh .sumela/git-hooks/pre-commit .sumela/skills/brainstorming/scripts/start-server.sh)"
    same "…and the project's own scripts/deploy.sh is not pinned" unspecified "$(attr "$P" scripts/deploy.sh)"
    cp "$P/.gitattributes" "$WORK/fresh.ga"
    ( cd "$P" && bash scripts/setup.sh --non-interactive --project-name Demo --ides claude ) > "$WORK/fresh2.log" 2>&1
    if cmp -s "$P/.gitattributes" "$WORK/fresh.ga"; then ok "a second run leaves .gitattributes byte for byte"; else bad "a second run leaves .gitattributes byte for byte"; diff "$WORK/fresh.ga" "$P/.gitattributes" | head -8 | sed 's/^/        /'; fi
    LC_ALL=C grep -q "already pins the framework's scripts and hooks to LF" "$WORK/fresh2.log" && ok "…and says so" || bad "…and says so"
  else
    bad "setup.sh wrote .gitattributes"
  fi
fi

echo "== t_setup_keeps_the_projects_own_rules"
# The wiki's line goes first, so a rule the project had before setup still decides for its files.
own() {  # own <label> <project> <setup command...>
  local label="$1" P="$2"; shift 2
  if ! seed "$P"; then bad "$label: could not seed a project"; return; fi
  printf '\357\273\277*.pdf binary\n*.eml -text\n' > "$P/.gitattributes"
  ( cd "$P" && "$@" ) > "$WORK/own.log" 2>&1 || bad "$label exits 0"
  same "$label: *.pdf binary and *.eml -text still win under the wiki, a page is auto and eol=lf" "unset unset auto lf" \
    "$(git -C "$P" check-attr text -- docs/second-brain/wiki/b.pdf docs/second-brain/wiki/m.eml docs/second-brain/wiki/p.md | sed 's/.*: //' | tr '\n' ' ')$(attr "$P" docs/second-brain/wiki/p.md)"
  same "$label: the byte order mark stays first" "efbbbf" "$(head -c 3 "$P/.gitattributes" | od -An -tx1 | tr -d ' \n')"
  ( cd "$P" && "$@" ) > "$WORK/own2.log" 2>&1; same "$label: run again after a byte order mark, the wiki's line is there once" 1 "$(grep -cF "$WIKI_LINE" "$P/.gitattributes")"
}
own setup.sh "$WORK/own-sh" bash scripts/setup.sh --non-interactive --project-name Demo --ides claude
if [ -n "$PWSH" ]; then own setup.ps1 "$WORK/own-ps" "$PWSH" -NoProfile -NonInteractive -File scripts/setup.ps1 -NonInteractive -ProjectName Demo -IDEs claude
else echo "  SKIP  setup.ps1 (no pwsh)"; fi

echo "== t_setup_sh_from_its_own_directory"
# `cd scripts && bash setup.sh`: setup moves to the install root first; its libraries must still be
# found beside it.
P="$WORK/fromdir"
if ! seed "$P"; then bad "could not seed a project"; else
  ( cd "$P/scripts" && bash setup.sh --non-interactive --project-name Demo --ides claude ) > "$WORK/fromdir.log" 2>&1
  same "run from scripts/: every list line is in .gitattributes" "$NLINES" "$(printf '%s\n' "$LINES" | while IFS= read -r l; do count_line "$P/.gitattributes" "$l"; done | LC_ALL=C grep -cx 1)"
  same "…and the managed .gitignore block is written" 1 "$(count_line "$P/.gitignore" ".sumela/local.md")"
  LC_ALL=C grep -q "missing — skipping" "$WORK/fromdir.log" && bad "…with no library reported missing" || ok "…with no library reported missing"
fi

echo "== t_setup_sh_backfills_missing_lines"
# backfill <label> <setup command...>: a project whose .gitattributes has CRLF line ends, the union
# rule, the marker and two of the lines, and no newline after the last one.
backfill() {
  local label="$1" P="$WORK/backfill-$1" first third twice l; shift
  if ! seed "$P"; then bad "[$label] could not seed a project"; return; fi
  first="$(printf '%s\n' "$LINES" | sed -n 1p)"; third="$(printf '%s\n' "$LINES" | sed -n 3p)"
  printf '*.png binary\r\ndocs/second-brain/wiki/_LOG.md merge=union\r\n%s\r\n%s\r\n%s' "$MARKER" "$first" "$third" > "$P/.gitattributes"
  ( cd "$P" && "$@" ) > "$WORK/backfill-$label.log" 2>&1 < /dev/null ||
    { bad "[$label] setup exits 0"; tail -15 "$WORK/backfill-$label.log" | sed 's/^/        /'; }
  twice=""; while IFS= read -r l; do [ "$(count_line "$P/.gitattributes" "$l")" = 1 ] || twice="$twice [$l]"; done <<EOF
$LINES
EOF
  same "[$label] every list line is there once (the two present ones are not repeated)" "" "$twice"
  same "[$label] …the marker is not repeated" 1 "$(count_line "$P/.gitattributes" "$MARKER")"
  same "[$label] …the unterminated last line was ended, not joined to an added one" 1 "$(count_line "$P/.gitattributes" "$third")"
  same "[$label] …the project's own line stays" 1 "$(count_line "$P/.gitattributes" "*.png binary")"
  same "[$label] …the wiki's rule is added, once" 1 "$(count_line "$P/.gitattributes" "$WIKI_LINE")"
  same "[$label] …and git reads every pin" "lf lf" "$(attr "$P" scripts/update.sh .sumela/git-hooks/pre-commit)"
}
backfill sh bash scripts/setup.sh --non-interactive --project-name Demo --ides claude

echo "== t_setup_ps1_writes_the_same_lines"
if [ -z "$PWSH" ]; then
  echo "  SKIP  pwsh is not on PATH"
else
  P="$WORK/ps"
  if ! seed "$P"; then bad "could not seed a project"; else
    ( cd "$P" && "$PWSH" -NoProfile -NonInteractive -File scripts/setup.ps1 -NonInteractive -ProjectName Demo -IDEs claude ) > "$WORK/ps.log" 2>&1 < /dev/null
    if [ -f "$P/.gitattributes" ] && [ -f "$WORK/fresh.ga" ]; then
      same "setup.ps1 writes setup.sh's .gitattributes, line for line (CRs aside)" "$(tr -d '\r' < "$WORK/fresh.ga")" "$(tr -d '\r' < "$P/.gitattributes")"
      cp "$P/.gitattributes" "$WORK/ps.ga"
      ( cd "$P" && "$PWSH" -NoProfile -NonInteractive -File scripts/setup.ps1 -NonInteractive -ProjectName Demo -IDEs claude ) > "$WORK/ps2.log" 2>&1 < /dev/null
      if cmp -s "$P/.gitattributes" "$WORK/ps.ga"; then ok "…and a second setup.ps1 run leaves it byte for byte"; else bad "…and a second setup.ps1 run leaves it byte for byte"; fi
    else
      bad "setup.ps1 wrote .gitattributes (and setup.sh's run above did too)"; tail -15 "$WORK/ps.log" | sed 's/^/        /'
    fi
  fi
  backfill ps1 "$PWSH" -NoProfile -NonInteractive -File scripts/setup.ps1 -NonInteractive -ProjectName Demo -IDEs claude
fi

echo "== t_add_pins"
FIRST="$(printf '%s\n' "$LINES" | sed -n 1p)"; REST="$(printf '%s\n' "$LINES" | sed 1d)"
TSV1=".sumela/skills/using-second-brain/scripts/fold-latin.tsv"; TSV2="scripts/lib/sumela-context-budgets.tsv"
crlf() { LC_ALL=C awk -v BINMODE=3 '{ printf "%s\r\n", $0 }'; }
# pin <sh|ps> <dir> <add|check>: OUT, RC
pin() {
  if [ "$1" = sh ]; then OUT="$(cd "$2" && bash scripts/lib/sumela-eol.sh "$([ "$3" = add ] && echo --add-pins || echo --pins)" 2>&1)"; RC=$?
  else OUT="$(cd "$2" && "$PWSH" -NoProfile -NonInteractive -File scripts/lib/sumela-eol.ps1 "$([ "$3" = add ] && echo -AddPins || echo -Pins)" 2>&1 < /dev/null)"; RC=$?; OUT="$(printf '%s' "$OUT" | tr -d '\r')"; fi
}
# want <case>: the file each case starts from (absent: none) and the bytes expected, in $WORK/ap.in and $WORK/ap.want
want() {
  rm -f "$WORK/ap.in"; : > "$WORK/ap.want"
  case "$1" in
    absent) { printf '%s\n' "$MARKER" "$LINES"; } > "$WORK/ap.want" ;;
    empty) : > "$WORK/ap.in"; printf '%s\n' "$MARKER" "$LINES" > "$WORK/ap.want" ;;
    own) printf '*.png binary\n' > "$WORK/ap.in"; { cat "$WORK/ap.in"; echo; printf '%s\n' "$MARKER" "$LINES"; } > "$WORK/ap.want" ;;
    own-open) printf '*.png binary' > "$WORK/ap.in"; { printf '*.png binary\n\n'; printf '%s\n' "$MARKER" "$LINES"; } > "$WORK/ap.want" ;;
    own-crlf) printf '*.png binary\r\n\r\n# \303\266\r\n' > "$WORK/ap.in"; { cat "$WORK/ap.in"; { echo; printf '%s\n' "$MARKER" "$LINES"; } | crlf; } > "$WORK/ap.want" ;;
    # a v0.20.0 install: the block lacks the lines v0.20.1 adds, and the project's own rules follow it
    block) { printf '* text=auto\n\n%s\n' "$MARKER"; printf '%s\n' "$LINES" | grep -v '\.tsv '; printf '\n# ours\n*.tsv text eol=crlf\n*.bin -text'; } > "$WORK/ap.in"
      { printf '* text=auto\n\n%s\n' "$MARKER"; printf '%s\n' "$LINES"; printf '\n# ours\n*.tsv text eol=crlf\n*.bin -text'; } > "$WORK/ap.want" ;;
    block-crlf-open) { { printf '%s\n' "$MARKER" | crlf; } ; printf '%s' "$FIRST"; } > "$WORK/ap.in"; { printf '%s\r\n' "$MARKER"; printf '%s\n' "$FIRST" "$REST"; } > "$WORK/ap.want" ;;
    mixed) { printf 'a -text\r\nb -text\r\nc -text\n'; } > "$WORK/ap.in"; { cat "$WORK/ap.in"; { echo; printf '%s\n' "$MARKER" "$LINES"; } | crlf; } > "$WORK/ap.want" ;;
    # one of the lines stands in the project's own part: it is not repeated
    elsewhere) { printf '%s\n' "$FIRST" '*.x -text'; } > "$WORK/ap.in"; { cat "$WORK/ap.in"; echo; printf '%s\n' "$MARKER" "$REST"; } > "$WORK/ap.want" ;;
  esac
}
for sh in sh ps; do
  if [ $sh = ps ] && [ -z "$PWSH" ]; then echo "  SKIP  pwsh is not on PATH"; continue; fi
  P="$WORK/ap-$sh"; mkdir -p "$P/scripts/lib"; cp "$LIST" "$REPO_ROOT/scripts/lib/sumela-eol.sh" "$REPO_ROOT/scripts/lib/sumela-eol.ps1" "$P/scripts/lib/"; g init -q "$P"
  for c in absent empty own own-open own-crlf block block-crlf-open mixed elsewhere; do
    want "$c"; rm -f "$P/.gitattributes"; [ ! -f "$WORK/ap.in" ] || cp "$WORK/ap.in" "$P/.gitattributes"
    pin $sh "$P" check; same "[$sh] $c: the check fails first" "1|no" "$RC|$(printf '%s\n' "$OUT" | grep -qx 'pins ok' && echo yes || echo no)"
    n="$(printf '%s\n' "$OUT" | grep -c '^missing from .gitattributes: ')"
    pin $sh "$P" add; same "[$sh] $c: exit 0, each missing line named, then pins ok" "0|$n|pins ok" "$RC|$(printf '%s\n' "$OUT" | grep -c '^added to .gitattributes: ')|$(printf '%s\n' "$OUT" | tail -n 1)"
    if cmp -s "$P/.gitattributes" "$WORK/ap.want"; then ok "[$sh] $c: the file is what it was plus those lines, byte for byte"; else bad "[$sh] $c: the file is what it was plus those lines, byte for byte"; diff <(od -c "$WORK/ap.want") <(od -c "$P/.gitattributes") | head -6 | sed 's/^/        /'; fi
    pin $sh "$P" check; same "[$sh] $c: the check passes" "0|pins ok" "$RC|$OUT"
    pin $sh "$P" add; same "[$sh] $c: again: nothing to add" "0|pins ok" "$RC|$OUT"
    cmp -s "$P/.gitattributes" "$WORK/ap.want" && ok "[$sh] $c: ...and nothing written" || bad "[$sh] $c: ...and nothing written"
    [ "$c" != block ] || same "[$sh] $c: the project's own rule after the block still wins, for its files and ours" "crlf crlf lf" "$(attr "$P" data/x.tsv "$TSV1" scripts/update.sh)"
    [ "$c" != own ] || same "[$sh] $c: git reads the new pins, and leaves the project's own .tsv alone" "lf lf unspecified" "$(attr "$P" "$TSV1" "$TSV2" data/x.tsv)"
  done
  same "[$sh] no temporary file is left" "" "$(ls -A "$P" | grep sumela-tmp)"
  # what it must not write to
  printf 'outside\n' > "$WORK/outside.ga"; rm -f "$P/.gitattributes"
  if ln -s "$WORK/outside.ga" "$P/.gitattributes" 2> /dev/null && [ -L "$P/.gitattributes" ]; then
    pin $sh "$P" add; case "$RC|$OUT" in "1|refused, nothing was changed: .gitattributes is a symbolic link"*) ok "[$sh] a link: refused" ;; *) bad "[$sh] a link: refused ($RC|$OUT)" ;; esac
    same "[$sh] ...the file it leads to is untouched, the link stays" "outside|link" "$(cat "$WORK/outside.ga")|$( [ -L "$P/.gitattributes" ] && echo link)"
    rm -f "$P/.gitattributes"; ln -s "$WORK/nowhere" "$P/.gitattributes"; pin $sh "$P" add; same "[$sh] a link to nothing: refused, nothing created" "1|no" "$RC|$( [ -e "$WORK/nowhere" ] && echo yes || echo no)"
  else echo "  SKIP  [$sh] symbolic links"; fi
  rm -f "$P/.gitattributes"; mkdir "$P/.gitattributes"; pin $sh "$P" add; same "[$sh] a directory: refused, nothing in it" "1|" "$RC|$(ls -A "$P/.gitattributes")"; rmdir "$P/.gitattributes"
  printf '\377\376*\000.\000p\000\n\000' > "$P/.gitattributes"; cp "$P/.gitattributes" "$WORK/u16"; pin $sh "$P" add
  same "[$sh] UTF-16: refused, saying so, unchanged" "1|yes|same" "$RC|$(printf '%s' "$OUT" | grep -q 'UTF-16' && echo yes)|$(cmp -s "$WORK/u16" "$P/.gitattributes" && echo same)"
  printf '*.a -text\n' > "$P/.gitattributes"; chmod 444 "$P/.gitattributes"
  if [ -w "$P/.gitattributes" ]; then echo "  SKIP  [$sh] a read-only file (this user can write it)"
  else pin $sh "$P" add; same "[$sh] read-only: refused, unchanged" "1|*.a -text" "$RC|$(cat "$P/.gitattributes")"; fi
  chmod 644 "$P/.gitattributes"; mv "$P/scripts/lib/sumela-gitattributes.list" "$WORK/list.aside"; pin $sh "$P" add; same "[$sh] no list: exit 1, unchanged" "1|*.a -text" "$RC|$(cat "$P/.gitattributes")"; mv "$WORK/list.aside" "$P/scripts/lib/sumela-gitattributes.list"
done
# the way a step runs it, from a CRLF checkout of the helper
P="$WORK/ap-sh"; crlf < "$REPO_ROOT/scripts/lib/sumela-eol.sh" > "$P/scripts/lib/sumela-eol.sh"; rm -f "$P/.gitattributes"
OUT="$(cd "$P" && bash -c "$(tr -d '\r' < scripts/lib/sumela-eol.sh)" sumela-eol --add-pins)"; same "as a migration step runs it, from a CRLF copy" "0|pins ok|$NLINES" "$?|$(printf '%s\n' "$OUT" | tail -n 1)|$(grep -c 'eol=lf$' "$P/.gitattributes")"
bash "$REPO_ROOT/scripts/lib/sumela-eol.sh" --add-pins --all-worktrees > /dev/null 2>&1; same "--add-pins takes no other option: exit 2" 2 "$?"

echo "== t_notes_name_the_same_marker"
same "sumela-eol.sh, which setup runs, writes the marker this test expects" 1 "$(LC_ALL=C grep -cxF "MARKER=\"$MARKER\"" "$REPO_ROOT/scripts/lib/sumela-eol.sh")"
same "migration step 0.20.0-02 names that marker" 1 "$(LC_ALL=C grep -cF "\`$MARKER\`" "$REPO_ROOT/scripts/sumela-migrations/0.20.0.md")"

echo ""
echo "Result: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
