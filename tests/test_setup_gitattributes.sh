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

echo "== t_notes_name_the_same_marker"
same "setup.sh writes the marker this test expects" 1 "$(LC_ALL=C grep -cF "GITATTR_EOL_MARKER=\"$MARKER\"" "$REPO_ROOT/scripts/setup.sh")"
same "migration step 0.20.0-02 names that marker" 1 "$(LC_ALL=C grep -cF "\`$MARKER\`" "$REPO_ROOT/scripts/sumela-migrations/0.20.0.md")"

echo ""
echo "Result: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
