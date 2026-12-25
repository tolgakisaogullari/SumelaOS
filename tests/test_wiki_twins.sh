#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# tests/test_wiki_twins.sh - the two sumela-wiki twins (sumela-wiki.sh and sumela-wiki.ps1) on one
# fixture: every read-only subcommand that exists prints the same bytes on stdout and on stderr
# and exits with the same code (R1-18; spec B.1: read-only subcommands have full twins).
#
#   t_twins_read_only_subcommands   eol --check; bases --show and --detect; catalog index, specs,
#                                   plans, summaries, reviews and tasks with and without --match,
#                                   --since and --before; search with --deep, --type and --limit;
#                                   lint with each mode (R1-22; every check: test_wiki_lint.ps1);
#                                   entry --list (--grep, --open), <ID>, --next-id; task list
#                                   (--mine) and task show with each flag, on records the bash twin
#                                   wrote; team show, --all, --mine and --section (R1-20) with a
#                                   focus line written and one pending, with and without a dev key;
#                                   digest with each flag (R1-21); review-tree with each mode
#                                   (R1-28b: no .ps1 module, the dispatcher runs the bash one);
#                                   the usage errors and refusals of each. From the main
#                                   checkout, two linked worktrees, an install with WIKI_PATH and
#                                   SUMELA_SUMMARIES_DIR set, a directory outside git, and the
#                                   R1-18 review's page shapes (tests/lib/wiki-lookup-fixture.sh
#                                   wlf_review_pages). The twins are compared with each other only,
#                                   never with fixed text: a format change in one module changes
#                                   both twins or fails here.
#   t_twins_cover_every_subcommand  every subcommand the dispatcher's table lists whose module has
#                                   a .ps1 twin is exercised above (a new twin must be added here)
#
# A subcommand that does not exist yet (no lib/wiki-<module>.sh) is skipped. Without pwsh the suite
# SKIPs. The CI "windows" job runs it under Git Bash too.
#
# Run from anywhere:  bash tests/test_wiki_twins.sh
# Exit 0 = all assertions passed (or skipped), 1 = a failure (printed above).
# -----------------------------------------------------------------------------
set -uo pipefail
unset CDPATH

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
TOOL_DIR="$REPO_ROOT/.sumela/skills/using-second-brain/scripts"
TOOL="$TOOL_DIR/sumela-wiki.sh"
TOOL_PS="$TOOL_DIR/sumela-wiki.ps1"
PWSH="$(command -v pwsh 2>/dev/null || true)"
if [ -z "$PWSH" ]; then
  echo "  SKIP  pwsh is not installed: the twins are not compared"
  echo ""
  echo "test_wiki_twins.sh: 0 passed, 0 failed (skipped)"
  exit 0
fi
# shellcheck source=lib/wiki-lookup-fixture.sh
. "$REPO_ROOT/tests/lib/wiki-lookup-fixture.sh"     # also sources wiki-fixture.sh

WORK="$(mktemp -d "${TMPDIR:-/tmp}/wiki-twins.XXXXXX")" && [ -n "$WORK" ] && [ -d "$WORK" ] || { echo "FAIL: cannot create a temporary directory (mktemp -d)" >&2; exit 1; }
trap 'rm -rf "$WORK"' EXIT
WORK="$(cd "$WORK" && pwd -P)" && [ -n "$WORK" ] || { echo "FAIL: cannot enter the temporary directory" >&2; exit 1; }
mkdir -p "$WORK/tmp"
export TMPDIR="$WORK/tmp"
wf_hermetic_git "$WORK" || { echo "FAIL: wf_hermetic_git"; exit 1; }

PASS=0 FAIL=0
ok()   { echo "  PASS  $1"; PASS=$((PASS + 1)); }
bad()  { echo "  FAIL  $1"; FAIL=$((FAIL + 1)); }
skip() { echo "  SKIP  $1"; }

case "$(uname -s 2>/dev/null)" in MINGW*|MSYS*|CYGWIN*) ON_WINDOWS=true ;; *) ON_WINDOWS=false ;; esac
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_PREFIX WIKI_PATH SUMELA_SUMMARIES_DIR GIT_LITERAL_PATHSPECS
export XDG_STATE_HOME="$WORK/state"
if [ "$ON_WINDOWS" = true ]; then
  mkdir -p "$WORK/localappdata"; LOCALAPPDATA="$(cygpath -w "$WORK/localappdata")"; export LOCALAPPDATA
fi
SH="${BASH:-bash}"
gp() { if [ "$ON_WINDOWS" = true ]; then cygpath -m "$1"; else printf '%s' "$1"; fi; }

EXERCISED=" "
# twin <dir> <args>...: both twins with -C <dir>; the same stdout, stderr and exit code
twin() {
  local d="$1" brc prc label
  shift
  label="$(printf '%s ' "$@" | sed 's/ $//') @ ${d#"$WORK"/}"
  [ -f "$TOOL_DIR/lib/wiki-$(_module "$1").sh" ] || { skip "$label (not built yet)"; return 0; }
  EXERCISED="$EXERCISED$1 "
  "$SH" "$TOOL" -C "$d" "$@" > "$WORK/b.out" 2> "$WORK/b.err"; brc=$?
  "$PWSH" -NoProfile -File "$(gp "$TOOL_PS")" -C "$(gp "$d")" "$@" > "$WORK/p.out" 2> "$WORK/p.err"; prc=$?
  if [ "$ON_WINDOWS" = true ]; then
    # Git Bash names absolute paths /c/..., PowerShell C:/...: compare them in one spelling.
    sed "s|$(gp "$WORK")|$WORK|g" "$WORK/p.out" > "$WORK/p.out2" && mv "$WORK/p.out2" "$WORK/p.out"
    sed "s|$(gp "$WORK")|$WORK|g" "$WORK/p.err" > "$WORK/p.err2" && mv "$WORK/p.err2" "$WORK/p.err"
  fi
  if cmp -s "$WORK/b.out" "$WORK/p.out" && cmp -s "$WORK/b.err" "$WORK/p.err" && [ "$brc" = "$prc" ]; then
    ok "$label (exit $brc, $(LC_ALL=C wc -c < "$WORK/b.out" | tr -d ' ') B)"
  else
    bad "$label (bash exit $brc, pwsh exit $prc)"
    diff "$WORK/b.out" "$WORK/p.out" | sed 's/^/      out /' | head -12
    diff "$WORK/b.err" "$WORK/p.err" | sed 's/^/      err /' | head -12
  fi
}
# _module <subcommand>: its module name, from the dispatcher's table
_module() {
  local spec
  for spec in $(sed -n 's/^WIKI_SUBCOMMANDS="\(.*\)"$/\1/p' "$TOOL"); do
    [ "${spec%%:*}" = "$1" ] && { spec="${spec#*:}"; printf '%s' "${spec%%:*}"; return 0; }
  done
  printf '%s' "$1"
}

echo "== building the fixture"
if wf_build "$WORK/fx" > "$WORK/fx.log" 2>&1 && wlf_extend "$WORK/fx/main" >> "$WORK/fx.log" 2>&1; then ok "the fixture"
else bad "building the fixture: $(tail -3 "$WORK/fx.log")"; echo "test_wiki_twins.sh: $PASS passed, $FAIL failed"; exit 1; fi
F="$WORK/fx/main"
W="$F/docs/second-brain/wiki"
n_big="$(wlf_big_register "$W/tech-debt-big.md" 131072)"
wlf_many_specs "$WORK/fx/wt-gamma" 120 > /dev/null
printf '\n## AD-07: Uncommitted in gamma\n' >> "$WORK/fx/wt-gamma/docs/second-brain/wiki/architecture-decisions.md"
# An install with its wiki elsewhere (WIKI_PATH) and summaries outside it (SUMELA_SUMMARIES_DIR).
A="$WORK/alt"
mkdir -p "$A/.sumela" "$A/kb" "$A/notes" && printf '0.20.1\n' > "$A/.sumela/VERSION" &&
  cp -R "$W/." "$A/kb/" && mv "$A/kb/session-summaries" "$A/notes/summaries" && mkdir -p "$A/docs/second-brain" &&
  cp -R "$F/docs/second-brain/artifacts" "$A/docs/second-brain/" || bad "building the alternate install"
NG="$WORK/nogit"; mkdir -p "$NG/.sumela"

echo "== t_twins_read_only_subcommands"
for d in "$F" "$WORK/fx/wt-beta" "$WORK/fx/wt-gamma"; do
  twin "$d" eol --check
  twin "$d" bases --show
  twin "$d" bases --detect
  twin "$d" catalog index
  for k in specs plans summaries reviews tasks; do twin "$d" catalog "$k"; done
  twin "$d" search "cafe munchen"
  twin "$d" entry architecture-decisions --list
  twin "$d" entry architecture-decisions --next-id
done
twin "$NG" eol --check
twin "$NG" bases --show
twin "$NG" catalog specs
twin "$NG" search x
twin "$NG" entry architecture-decisions --list
git -C "$F" config --local sumela.baseRefs "origin/main origin/develop"
twin "$F" bases --show
twin "$WORK/fx/wt-beta" bases --show
twin "$F" entry architecture-decisions --next-id
git -C "$F" config --local sumela.baseRefs "origin/gone origin/main"
twin "$F" bases --show
twin "$F" entry architecture-decisions --next-id
git -C "$F" config --local --unset sumela.baseRefs
twin "$F" eol --recheckout-not-an-option
twin "$F" bases --write-x
for a in "--match cafe" "--match ONBELLEK" "--since 2026-01-03" "--before 2026-01-04" "--since 2026-01-01 --before 2026-01-05 --match alpha" "--match !!" "--since 2026-02-31x" "--before"; do
  # shellcheck disable=SC2086
  twin "$F" catalog specs $a
done
for k in tasks summaries reviews plans; do twin "$F" catalog "$k" --match beta; done
twin "$WORK/fx/wt-gamma" catalog specs
twin "$WORK/fx/wt-gamma" catalog specs --before 2026-11-01
twin "$WORK/fx/wt-gamma" catalog specs --match "generic spec 0042"
twin "$F" catalog index --match x
twin "$F" catalog nope
twin "$F" catalog
for q in "cafe" "MUNCHEN" "icerik" "İçerik şema" "ağ zaman" "ledger quasar" "idempotently" "chatty" "kuyruk" "zeppelin" "AD-03" "gateway retry" "src/alpha.txt" "v0.20.1" "a"; do
  twin "$F" search "$q"
  twin "$F" search "$q" --deep
done
twin "$F" search zeppelin --type archive
twin "$F" search warm --type tasks,wiki
twin "$F" search beta --type reviews
twin "$F" search alpha --type specs,plans --limit 1
twin "$F" search generic --deep --limit 2
twin "$F" search -- --deep
for a in "" "--deep" "!!" "x --type nope" "x --limit 0" "x --limit" "x --deep --deep" "x --bogus"; do
  # shellcheck disable=SC2086
  twin "$F" search $a
done
for p in architecture-decisions tech-debt-and-known-issues risk-register active-project-context _INDEX tech-debt-big; do
  twin "$F" entry "$p" --list
  twin "$F" entry "$p" --list --open
  twin "$F" entry "$p" --list --grep "gateway café"
  twin "$F" entry "$p" --next-id
done
for id in AD-01 ad-3 AD-04 AD-99 TD-02 TD-04; do twin "$F" entry architecture-decisions "$id"; twin "$F" entry tech-debt-and-known-issues "$id"; done
twin "$F" entry risk-register RISK-03
twin "$F" entry tech-debt-big TD-0100
twin "$F" entry tech-debt-big "TD-$(printf '%04d' "$n_big")"
twin "$F" entry tech-debt-big --next-id TD
twin "$F" entry ./docs/second-brain/wiki/architecture-decisions.md --list
twin "$F" entry "$W/architecture-decisions.md" --list
# The R1-18 review's page shapes: every mode on each page.
wlf_review_pages "$W" || bad "wlf_review_pages"
for p in review-ad review-bullets review-table review-unfm review-uncom review-punct review-nfd review-prose review-rfc review-rule review-list; do
  twin "$F" entry "$p" --list
  twin "$F" entry "$p" --list --open
  twin "$F" entry "$p" --next-id
done
for id in AD-02 AD-03 AD-05 AD-12 AD-31 TD-01 TD-41 TD-51 AD-61 AD-72; do
  for p in review-ad review-bullets review-table review-unfm review-uncom; do twin "$F" entry "$p" "$id"; done
done
for id in AD-1 AD-3 TD-02 TD-03 TD-07 TD-09; do for p in review-rule review-list; do twin "$F" entry "$p" "$id"; done; done
twin "$F" entry review-prose --next-id TD
twin "$F" entry tech-debt-big --list --grep "module $(LC_ALL=C awk 'BEGIN { while (n++ < 9000) printf "z" }')"
for q in gateway queue cache ledger vault munchen "zebra — giraffe" poll; do twin "$F" search "$q"; twin "$F" search "$q" --deep; done
twin "$F" catalog index
for a in "" "--list" "architecture-decisions" "architecture-decisions --list AD-01" "architecture-decisions --open" "architecture-decisions gateway" \
         "architecture-decisions --next-id ad" "architecture-decisions --list --grep" "../x --list" "/etc/hosts --list" "nope --list"; do
  # shellcheck disable=SC2086
  twin "$F" entry $a
done
for d in "$A"; do
  export WIKI_PATH=kb SUMELA_SUMMARIES_DIR=notes/summaries
  twin "$d" catalog index
  twin "$d" catalog summaries
  twin "$d" catalog specs
  twin "$d" search "beta kickoff"
  twin "$d" search ledger --deep
  twin "$d" entry architecture-decisions --list
  twin "$d" entry architecture-decisions --next-id
  unset WIKI_PATH SUMELA_SUMMARIES_DIR
done

# task: show and list (R1-19), on records the bash twin writes. The twins are compared with each
# other only: the record format may change, both twins with it.
git -C "$F" config user.name "Fixture Dev" && git -C "$F" config user.email fixture.dev@example.com &&
  git -C "$F" config sumela.devKey dev-one || bad "configuring the task writer"
if [ -f "$TOOL_DIR/lib/wiki-task.sh" ]; then
  K=2026-01-20-twin-record
  { "$SH" "$TOOL" -C "$F" task new "Twin record for the lookups" --key "$K" &&
    "$SH" "$TOOL" -C "$F" task rule --task "$K" "never read through a link — the wiki stays inside" &&
    "$SH" "$TOOL" -C "$F" task rule --task "$K" "agent-inferred rule" --by agent &&
    "$SH" "$TOOL" -C "$F" task decide --task "$K" "fold Unicode punctuation to a space — recall" &&
    "$SH" "$TOOL" -C "$F" task decide --task "$K" "treat bullets as entries — recall first" &&
    "$SH" "$TOOL" -C "$F" task supersede --task "$K" D1 --by D2 "a narrower first try" &&
    "$SH" "$TOOL" -C "$F" task question --task "$K" "should setext headings count?" &&
    "$SH" "$TOOL" -C "$F" task note --task "$K" "İçerik and ğ survive the round trip"; } > "$WORK/task.log" 2>&1 ||
    bad "writing the task record with the bash twin: $(tail -3 "$WORK/task.log")"
  twin "$F" task list
  twin "$F" task list --mine
  for fl in "" --rules --decisions --open-items --handoff-block --payload --json; do
    # shellcheck disable=SC2086
    twin "$F" task show --task "$K" $fl
  done
  twin "$F" task show --task 2026-01-07-export-queue
  twin "$F" task show --task 2026-01-07-export-queue --json
  twin "$F" task show --task no-such-key
  twin "$WORK/fx/wt-beta" task list
fi

# lint: every mode (R1-22), over the legacy wiki, the review's page shapes and the record above, with
# uncommitted work in the checkouts, and over the install with WIKI_PATH and SUMELA_SUMMARIES_DIR.
if [ -f "$TOOL_DIR/lib/wiki-lint.sh" ]; then
  for d in "$F" "$WORK/fx/wt-beta" "$WORK/fx/wt-gamma"; do
    for fl in "" --summary "--changed --all" "--branch --all" --staged; do
      # shellcheck disable=SC2086
      twin "$d" lint $fl
    done
  done
  twin "$F" lint --merges HEAD
  twin "$F" lint --file _INDEX.md
  twin "$F" lint --strict --new-only
  twin "$F" lint --bogus
  twin "$NG" lint
  twin "$NG" lint --staged
  export WIKI_PATH=kb SUMELA_SUMMARIES_DIR=notes/summaries
  twin "$A" lint
  twin "$A" lint --summary
  unset WIKI_PATH SUMELA_SUMMARIES_DIR
fi

# team: show (R1-20), after a focus line the bash twin writes on a task branch and one it keeps
# pending on the base checkout. The twins are compared with each other only.
if [ -f "$TOOL_DIR/lib/wiki-team.sh" ]; then
  { "$SH" "$TOOL" -C "$WORK/fx/wt-gamma" team focus "the twins' focus line $(printf '\342\200\224 \304\260\303\247erik')" &&
    "$SH" "$TOOL" -C "$F" team focus "a pending line from the base checkout"; } > "$WORK/team.log" 2>&1 ||
    bad "writing the focus lines with the bash twin: $(tail -3 "$WORK/team.log")"
  for d in "$F" "$WORK/fx/wt-beta" "$WORK/fx/wt-gamma"; do
    for fl in "" --all --mine --section "--all --section"; do
      # shellcheck disable=SC2086
      twin "$d" team show $fl
    done
  done
  twin "$NG" team show
  for a in "show --bogus" "show --mine --section" "key" "nope"; do
    # shellcheck disable=SC2086
    twin "$F" team $a
  done
  git -C "$F" config --local --unset sumela.devKey
  twin "$F" team show
  twin "$F" team show --mine
  git -C "$F" config sumela.devKey dev-one
fi

# digest (R1-21): every variant, on the records, focus lines and pages above. The first run of a clone
# shows its one-time notices and remembers them, so one run comes first; tests/test_wiki_digest.ps1
# compares the notices themselves.
if [ -f "$TOOL_DIR/lib/wiki-digest.sh" ]; then
  for d in "$F" "$WORK/fx/wt-beta" "$WORK/fx/wt-gamma" "$NG"; do
    "$SH" "$TOOL" -C "$d" digest > /dev/null 2>&1; "$SH" "$TOOL" -C "$d" digest > /dev/null 2>&1
    for fl in "" --branch "--branch --if-record" --wip --team --fallback; do
      # shellcheck disable=SC2086
      twin "$d" digest $fl
    done
  done
  twin "$F" digest --bogus
  twin "$F" digest --if-record
fi

# review-tree (R1-28b) has one implementation: the PowerShell dispatcher runs the bash module, so
# this compares the way there and back (tests/test_wiki_reviewtree.sh holds the cases).
for d in "$F" "$WORK/fx/wt-beta" "$WORK/fx/wt-gamma" "$NG"; do
  for m in --index --worktree --head; do twin "$d" review-tree "$m"; done
done
twin "$F" review-tree
twin "$F" review-tree --bogus
export WIKI_PATH=docs
twin "$F" review-tree --index
unset WIKI_PATH

echo "== t_twins_cover_every_subcommand"
for spec in $(sed -n 's/^WIKI_SUBCOMMANDS="\(.*\)"$/\1/p' "$TOOL"); do
  sub="${spec%%:*}" mod="${spec#*:}"; mod="${mod%%:*}"
  [ -f "$TOOL_DIR/lib/wiki-$mod.ps1" ] || continue
  # A twin whose every mode changes files (none so far) would be listed here as exempt.
  case "$EXERCISED" in *" $sub "*) ok "$sub (lib/wiki-$mod.ps1) is compared above" ;; *) bad "$sub has a twin (lib/wiki-$mod.ps1) this suite does not compare: add its read-only modes" ;; esac
done

echo ""
echo "test_wiki_twins.sh: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
