#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# tests/test_wiki_team.sh - sumela-wiki team (R1-20): the team view and the focus file [D-U3],
# option (ii') of DEC-2 [RT-04]. Twin suite: tests/test_wiki_team.ps1 (show, byte for byte).
#
# The plan's tests:
#   t_q7_convergence_all_merge_orders   A (A1, A2, one task across A3 and A4; a task closed on A1
#                                       while A2 starts one) and B (B1): every merge order into the
#                                       base merges clean and ends in one tree, and the team view
#                                       read from the pushed branches equals the one read from the
#                                       base after the merges [RT-04]
#   t_view_is_pure_function_of_rows, t_closed_record_hides_resurrected_copy,
#   t_reopened_record_shows_again, t_others_stale_14_30_hidden_after_30_own_never_hidden [RT-18],
#   t_focus_written_only_on_task_branch_waits_on_base, t_foreign_focus_claim_refused,
#   t_hashed_key_option [RT-18], t_scale_view_under_budget (500 records x 20 refs, cached base)
#   [RT-21], t_ps_show_equals_bash_show (tests/test_wiki_team.ps1 and tests/test_wiki_twins.sh)
# and the adaptations of the R1-19 reviews:
#   t_future_stamp_copy_never_newest     the capped rank: a stamp ahead of the clock ranks as now,
#                                        one past now plus a day not at all; the Continue Point too
#   t_hostile_text_one_line_per_task     controls, bidi, U+2028, tabs, secrets and forged lines in a
#                                        teammate's pushed record and focus file print through san()
#   t_own_task_binds_this_checkout       an uncommitted pause of my own task shows, though a pushed
#                                        copy of the same rank says active
#   t_sources_and_window                 14 days, 8 refs (--all 20), merged refs, local branches and
#                                        worktrees for my own records only
#   t_cache_keyed_by_base_tree           written in .sumela/.wiki (gitignored), hit, rebuilt when a
#                                        base's tree changes or the file is damaged
#   t_focus_text_checks, t_focus_lock, t_focus_parallel_branches_guarded, t_key_write,
#   t_section_form_bounded, t_overlap_flags, t_header_fetch_time, t_push_on_attach_offer,
#   t_mine_and_no_key, t_template_file_equals_tool_text, t_usage_errors
#
# Every case builds its own repositories under one temporary directory; the state base is
# redirected into it. Run from anywhere:  bash tests/test_wiki_team.sh   (SKIP_SCALE=1 skips the
# scale fixture). Exit 0 = all assertions passed, 1 = a failure (printed above).
# -----------------------------------------------------------------------------
set -uo pipefail
unset CDPATH

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
TOOL_DIR="$REPO_ROOT/.sumela/skills/using-second-brain/scripts"
TOOL="$TOOL_DIR/sumela-wiki.sh"
for f in "$TOOL" "$TOOL_DIR/lib/wiki-common.sh" "$TOOL_DIR/lib/wiki-task.sh" "$TOOL_DIR/lib/wiki-team.sh"; do
  [ -f "$f" ] || { echo "FAIL: $f missing"; exit 1; }
done
# shellcheck source=lib/wiki-fixture.sh
. "$REPO_ROOT/tests/lib/wiki-fixture.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/wiki-team.XXXXXX")" && [ -n "$WORK" ] && [ -d "$WORK" ] || { echo "FAIL: cannot create a temporary directory (mktemp -d)" >&2; exit 1; }
trap 'rm -rf "$WORK"' EXIT
WORK="$(cd "$WORK" && pwd -P)" && [ -n "$WORK" ] || { echo "FAIL: cannot enter the temporary directory" >&2; exit 1; }
mkdir -p "$WORK/tmp"
export TMPDIR="$WORK/tmp"
wf_hermetic_git "$WORK" || { echo "FAIL: wf_hermetic_git"; exit 1; }

PASS=0 FAIL=0
ok()   { echo "  PASS  $1"; PASS=$((PASS + 1)); }
bad()  { echo "  FAIL  $1"; FAIL=$((FAIL + 1)); }
skip() { echo "  SKIP  $1"; }
same() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (expected '$2', got '$3')"; fi; }
has()  { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1 (wanted '$3' in '$2')" ;; esac; }
hasnt() { case "$2" in *"$3"*) bad "$1 ('$3' found in '$2')" ;; *) ok "$1" ;; esac; }

case "$(uname -s 2>/dev/null)" in MINGW*|MSYS*|CYGWIN*) ON_WINDOWS=true ;; *) ON_WINDOWS=false ;; esac
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_PREFIX WIKI_PATH SUMELA_SUMMARIES_DIR GIT_LITERAL_PATHSPECS GIT_AUTHOR_EMAIL
export XDG_STATE_HOME="$WORK/state"
if [ "$ON_WINDOWS" = true ]; then
  mkdir -p "$WORK/localappdata"; LOCALAPPDATA="$(cygpath -w "$WORK/localappdata")"; export LOCALAPPDATA
fi
SH="${BASH:-bash}"
DOT="$(printf '\302\267')"; MDASH="$(printf '\342\200\224')"
TODAY="$(date -u +%Y-%m-%d)"
NOWS="$(date +%s)"
W=docs/second-brain/wiki
TASKS="$W/_tasks"; TEAM="$W/_team"

# TM <dir> <team args>...: the tool, -C <dir>; sets OUT, ERR, RC.  TK: the same for task.
TM() { local d="$1"; shift; OUT="$("$SH" "$TOOL" -C "$d" team "$@" 2> "$WORK/run.err")"; RC=$?; ERR="$(cat "$WORK/run.err")"; }
TK() { local d="$1"; shift; OUT="$("$SH" "$TOOL" -C "$d" task "$@" 2> "$WORK/run.err")"; RC=$?; ERR="$(cat "$WORK/run.err")"; }
ms() { perl -MTime::HiRes=time -e 'printf "%d\n", time * 1000' 2>/dev/null || echo $(( $(date +%s) * 1000 )); }
# lib <dir> <command>...: <command> with the module loaded and anchored at <dir>, as the dispatcher sets it up
lib() {
  local d="$1"; shift
  ( cd "$d" || exit 99
    WIKI_TOOL_DIR="$TOOL_DIR" WIKI_TOOL_ROOT="$REPO_ROOT" WIKI_TOOL="$TOOL" WIKI_SUB=team
    . "$TOOL_DIR/lib/wiki-common.sh"; . "$TOOL_DIR/lib/wiki-team.sh"
    wiki_anchor ""
    "$@" )
}
# iso <epoch>: a UTC stamp
iso() { LC_ALL=C awk -v e="$1" 'BEGIN { d = int(e / 86400); r = e - d * 86400; z = d + 719468; era = int(z / 146097); doe = z - era * 146097
  yoe = int((doe - int(doe / 1460) + int(doe / 36524) - int(doe / 146096)) / 365); y = yoe + era * 400; doy = doe - (365 * yoe + int(yoe / 4) - int(yoe / 100))
  mp = int((5 * doy + 2) / 153); dd = doy - int((153 * mp + 2) / 5) + 1; mm = (mp < 10) ? mp + 3 : mp - 9; if (mm <= 2) y++
  printf "%04d-%02d-%02dT%02d:%02d:%02dZ\n", y, mm, dd, int(r / 3600), int((r % 3600) / 60), r % 60 }'; }
ago() { iso $((NOWS - $1 * 86400)); }          # <days>: a stamp that many days ago
ahead() { iso $((NOWS + $1)); }                # <seconds>: a stamp that far ahead

# mkorigin <d>: <d>/origin.git with one commit on main: the install (.sumela/VERSION) and the wiki
mkorigin() {
  local d="$1" s="$1/seed"
  mkdir -p "$d" && git init -q --bare -b main "$d/origin.git" && git init -q -b main "$s" &&
    git -C "$s" config user.name Seed && git -C "$s" config user.email seed@example.com && git -C "$s" config commit.gpgsign false &&
    mkdir -p "$s/.git/fx-no-hooks" && git -C "$s" config core.hooksPath "$s/.git/fx-no-hooks" &&
    mkdir -p "$s/.sumela" "$s/$W" "$s/src" && printf '0.20.1\n' > "$s/.sumela/VERSION" &&
    printf '.sumela/.wiki/\n' > "$s/.gitignore" && printf '# Log\n' > "$s/$W/_LOG.md" && printf 'one\n' > "$s/src/a.txt" &&
    git -C "$s" add -A && git -C "$s" commit -qm init && git -C "$s" remote add origin "$d/origin.git" && git -C "$s" push -q origin main
}
# mkdev <d> <name> <email> <key>: a clone of <d>/origin.git at <d>/<name> (key "" leaves sumela.devKey unset)
mkdev() {
  local m="$1/$2"
  git clone -q "$1/origin.git" "$m" && git -C "$m" config user.name "$2" && git -C "$m" config user.email "$3" &&
    git -C "$m" config commit.gpgsign false && mkdir -p "$m/.git/fx-no-hooks" && git -C "$m" config core.hooksPath "$m/.git/fx-no-hooks" &&
    { [ -z "$4" ] || git -C "$m" config sumela.devKey "$4"; }
}
# wt <clone> <branch> <dir>: a worktree on a new branch from origin/main
wt() { git -C "$1" worktree add -q -b "$2" "$3" origin/main; }
# commitpush <dir> <message>: commit everything, push the branch (upstream set)
commitpush() { git -C "$1" add -A && git -C "$1" commit -qm "$2" && git -C "$1" push -q -u origin HEAD 2> /dev/null; }
# rec <file> <key> <owner_key> <status> <created> [<cp branch> <cp stamp> <next>] [<title>]: a record by hand
rec() {
  local f="$1" k="$2" o="$3" s="$4" c="$5" b="${6:-}" st="${7:-}" nx="${8:-}" ti="${9:-Task $2}"
  mkdir -p "$(dirname "$f")"
  { printf -- '---\ntype: task\ntask: %s\ntitle: %s\nowner: Some One\nowner_key: %s\nstatus: %s\ncreated: %s\nspec: -\nplan: -\n---\n\n# Task %s %s\n\n## Task Ground Rules\n\n## Task Decisions\n\n## Open Questions\n\n## Agent Notes\n\n## Continue Point\n' "$k" "$ti" "$o" "$s" "$c" "$MDASH" "$ti"
    [ -z "$b" ] || printf '\n### %s\n- %s %s %s %s checkpoint: -\n' "$b" "$st" "$DOT" "$nx" "$DOT"
    printf '\n## Sessions\n\n## Close-out\n'; } > "$f"
}
# focusf <file> <developer_key> <updated> <line>: a focus file by hand
focusf() { mkdir -p "$(dirname "$1")"; printf -- '---\ntype: team-member\ndeveloper_key: %s\n---\n\n## Focus\n- %s\nupdated: %s\n' "$2" "$4" "$3" > "$1"; }
fetchat() { git -C "$1" fetch -q origin && TZ=UTC touch -t 202601020304.05 "$(git -C "$1" rev-parse --path-format=absolute --git-common-dir)/FETCH_HEAD"; }
HDR="as of base @ 2026-01-02T03:04:05Z; pushed branches included; local work is invisible"
NL='
'
line_of() { printf '%s\n' "$1" | LC_ALL=C grep -F -- "$2" | head -1; }

# ---------------------------------------------------------------------------------------------
echo "== t_template_file_equals_tool_text"
mkorigin "$WORK/f0" && mkdev "$WORK/f0" a dev-a@example.com dev-a || { echo "FAIL: building the fixture"; exit 1; }
A0="$WORK/f0/a"
same "the tool carries docs/second-brain/template/wiki/team-member.md.template verbatim" "$(cat "$REPO_ROOT/docs/second-brain/template/wiki/team-member.md.template")" "$(lib "$A0" _wtm_template)"
same "...and fills it" "$(printf -- '---\ntype: team-member\ndeveloper_key: dev-a\n---\n\n## Focus\n- one\n- two\nupdated: 2026-01-01T00:00:00Z')" "$(lib "$A0" _wtm_render dev-a 2026-01-01T00:00:00Z one two)"

# ---------------------------------------------------------------------------------------------
echo "== t_usage_errors"
TM "$A0"; same "no command: exit 2" 2 "$RC"
TM "$A0" nope; same "an unknown command: exit 2" 2 "$RC"
TM "$A0" key; same "key without --detect or --write: exit 2" 2 "$RC"
TM "$A0" key --write; same "key --write without a key: exit 2" 2 "$RC"
TM "$A0" key --write "Bad Key"; same "key --write with a malformed key: exit 2" 2 "$RC"
hasnt "...the value is not printed" "$ERR" "Bad Key"
TM "$A0" key --write "$(printf 'x%.0s' $(seq 1 41))"; same "key --write with 41 characters: exit 2" 2 "$RC"
TM "$A0" key --write -abc; same "key --write starting with -: exit 2" 2 "$RC"
TM "$A0" show --bogus; same "show with an unknown argument: exit 2" 2 "$RC"
TM "$A0" show --mine --section; same "show --mine --section: exit 2" 2 "$RC"
TM "$A0" focus; same "focus without a text: exit 2" 2 "$RC"
TM "$A0" focus a b c; same "focus with three lines: exit 2" 2 "$RC"
TM "$A0" focus --flush x; same "focus --flush with a text: exit 2" 2 "$RC"
TM "$A0" focus --bogus; same "focus with an unknown option: exit 2" 2 "$RC"
TM "$A0" -C x show; same "-C after team: exit 2" 2 "$RC"

# ---------------------------------------------------------------------------------------------
echo "== t_hashed_key_option"
expect_hash() { printf 'sumela-dev-key:%s' "$1" | { command -v sha256sum > /dev/null 2>&1 && sha256sum || shasum -a 256; } | cut -c1-8; }
git -C "$A0" config user.email "  Dev.A+Tag@Example.COM "
git -C "$A0" config --unset sumela.devKey
TM "$A0" key --detect
same "key --detect: exit 0" 0 "$RC"
has "...proposes the local part, lowercased and sanitized to [a-z0-9-]" "$OUT" "  dev-a-tag  the local part of the address"
has "...and an 8-character hash of the whole address (trimmed, lowercased)" "$OUT" "  $(expect_hash dev.a+tag@example.com)  a hash of the whole address: suits a public repository"
same "...the hash is 8 hex characters" 1 "$(printf '%s\n' "$OUT" | LC_ALL=C grep -cE '^  [0-9a-f]{8}  a hash')"
hasnt "...the address itself is not printed" "$OUT$ERR" "example.com"
hasnt "...nor a plain sha256 of it" "$OUT" "$(printf '%s' dev.a+tag@example.com | { command -v sha256sum > /dev/null 2>&1 && sha256sum || shasum -a 256; } | cut -c1-8)"
has "...says the key is not set" "$OUT" "sumela.devKey is not set"
same "...nothing was written" "" "$(git -C "$A0" config --local --get sumela.devKey)"
git -C "$A0" config user.email "___@example.com"
TM "$A0" key --detect
same "a local part with no letter or digit: exit 0" 0 "$RC"
has "...only the hash is proposed" "$OUT" "has no letter or digit"
git -C "$A0" config user.email "$(printf 'x%.0s' $(seq 1 50))@example.com"
TM "$A0" key --detect
same "a long local part is cut to 40" 40 "$(printf '%s\n' "$OUT" | sed -n 's/^  \([a-z0-9-]*\)  the local part.*/\1/p' | tr -d '\n' | wc -c | tr -d ' ')"
git -C "$A0" config --unset user.email
TM "$A0" key --detect
same "no user.email: exit 3" 3 "$RC"
git -C "$A0" config user.email dev-a@example.com

# ---------------------------------------------------------------------------------------------
echo "== t_key_write"
TM "$A0" key --write dev-a
same "key --write: exit 0" "0 sumela.devKey: dev-a" "$RC $OUT"
same "...set in the local config" dev-a "$(git -C "$A0" config --local --get sumela.devKey)"
TM "$A0" key --write dev-a
has "the same key again: unchanged" "$OUT" "(unchanged)"
TM "$A0" key --write dev-a2
has "another key: says records keep their owner_key" "$OUT" "it was dev-a"
git -C "$A0" config sumela.devKey dev-a

# ---------------------------------------------------------------------------------------------
echo "== t_focus_text_checks"
wt "$A0" task/a1 "$WORK/f0/a1"
A1="$WORK/f0/a1"
for v in "$(printf 'a\tb')" "$(printf 'a\342\200\256b')" "$(printf 'a\342\200\250b')" "$(printf 'a\302\205b')" "$(printf 'a\342\200\213b')" "password=hunter22" "token: ghp_abc123" "$(printf 'bad \377 utf8')"; do
  TM "$A1" focus "$v"
  same "a focus line with a control, bidi, separator, C1, invisible, secret or bad byte: exit 3" 3 "$RC"
done
hasnt "...the value is never printed" "$ERR" "ghp_abc123"
same "...nothing was written" "" "$(ls "$A1/$TEAM" 2>/dev/null)"
TM "$A1" focus "   "; same "an empty focus: exit 2" 2 "$RC"
TM "$A1" focus "$(printf 'y%.0s' $(seq 1 201))"; same "a focus line over 200 B: exit 2" 2 "$RC"
TM "$A1" focus -- "-starts with a dash"; same "-- before a text that starts with -: exit 0" 0 "$RC"
TM "$A1" focus "  the parser   rewrite " "then the cache"
same "two lines: exit 0" 0 "$RC"
F="$A1/$TEAM/dev-a.md"
has "...the file holds the first line, spaces normalized" "$(cat "$F")" "- the parser rewrite"
has "...and the second" "$(cat "$F")" "- then the cache"
same "...the file is within 600 B" 1 "$([ "$(wc -c < "$F")" -le 600 ] && echo 1)"
same "...developer_key is the key" "developer_key: dev-a" "$(sed -n 3p "$F")"
same "...one updated: stamp, now" 1 "$(grep -c "^updated: ${TODAY}T" "$F")"
has "...the memory commit is printed" "$OUT" "commit -m 'docs(memory): focus dev-a' -- $TEAM/dev-a.md"
TM "$A1" focus "the parser rewrite" "then the cache"
has "the same focus again: unchanged, not written" "$OUT" "focus unchanged"
TM "$A1" focus "$(printf 'y%.0s' $(seq 1 200))" "$(printf 'z%.0s' $(seq 1 200))"
same "two lines of 200 B: within the budget, exit 0" 0 "$RC"
printf 'wiki-record\tfocus\t250\t-\t-\tyes\tsmaller\n' > "$A1/.sumela/context-budgets.local.tsv"
TM "$A1" focus "$(printf 'y%.0s' $(seq 1 200))" "another"
same "over a smaller local focus budget: exit 3" 3 "$RC"
rm -f "$A1/.sumela/context-budgets.local.tsv"

# ---------------------------------------------------------------------------------------------
echo "== t_focus_lock"
cd_lock="$(git -C "$A1" rev-parse --path-format=absolute --git-common-dir)/sumela-locks/team-dev-a.lock"
mkdir -p "$cd_lock" && printf '%s %s held 0\n' "$$" "$(uname -n)" > "$cd_lock/owner"
t0="$(ms)"; TM "$A1" focus "while locked"; t1="$(ms)"
same "a held lock (a live pid): exit 3" 3 "$RC"
has "...named in the refusal" "$ERR" "is locked by another write"
same "...after about 5 s" 1 "$([ $((t1 - t0)) -ge 4500 ] && echo 1)"
hasnt "...nothing written" "$(cat "$F")" "while locked"
rm -rf "$cd_lock"
TM "$A1" focus "after the lock"
same "released: exit 0" 0 "$RC"
same "...the lock is gone after the write" "" "$(ls "${cd_lock%/*}" 2>/dev/null | grep team-dev-a)"

# ---------------------------------------------------------------------------------------------
echo "== t_focus_written_only_on_task_branch_waits_on_base"
statedir() { . "$WIKI_TOOL_ROOT/scripts/lib/sumela-state.sh"; sumela_state_dir --root "$WIKI_ROOT"; }
SD="$(lib "$A0" statedir)"
TM "$A0" focus "on the base checkout"
same "on a base checkout: exit 0" 0 "$RC"
has "...kept, not written" "$OUT" "focus kept, not written: main is a base"
same "...no focus file in the base checkout" "" "$(ls "$A0/$TEAM" 2>/dev/null)"
same "...the line waits in the state directory" "$(printf 'key\tdev-a')" "$(sed -n 1p "$SD/team-focus-pending")"
has "...with its line" "$(cat "$SD/team-focus-pending")" "on the base checkout"
PSTAMP="$(sed -n 's/^updated	//p' "$SD/team-focus-pending")"
git -C "$A0" checkout -q --detach
TM "$A0" focus --flush
same "flush on a detached HEAD: exit 3, it stays pending" "3 1" "$RC $([ -f "$SD/team-focus-pending" ] && echo 1)"
git -C "$A0" checkout -q main
TM "$A0" show --mine
has "my view shows the pending focus" "$OUT" "focus: on the base checkout"
has "...marked pending" "$OUT" "pending (team focus --flush on a task branch writes it)"
TM "$A1" focus --flush
same "flush on a task branch: exit 0" 0 "$RC"
same "...writes the pending line with its own stamp" "updated: $PSTAMP" "$(grep '^updated:' "$F")"
has "...the line" "$(cat "$F")" "- on the base checkout"
same "...the pending file is removed" "" "$(ls "$SD" | grep team-focus-pending)"
has "...and the memory commit printed" "$OUT" "docs(memory): focus dev-a"
TM "$A0" show --mine
has "my view from the base checkout reads my focus file in the task worktree (uncommitted)" "$OUT" "dev-a (you) $DOT focus: on the base checkout $DOT"
hasnt "...no longer pending" "$OUT" "pending (team focus"
TM "$A1" focus --flush
has "nothing pending: said, exit 0" "$RC $OUT" "0 team focus --flush: nothing pending"
TM "$A0" focus "superseded later"
TM "$A1" focus "the newer one"
has "a focus on a task branch while a line is pending drops it" "$OUT" "was dropped: this one supersedes it"
same "...pending removed" "" "$(ls "$SD" | grep team-focus-pending)"
TM "$A0" focus "older than the file"
sed 's/^updated	.*/updated	2020-01-01T00:00:00Z/' "$SD/team-focus-pending" > "$WORK/p" && cp "$WORK/p" "$SD/team-focus-pending"
TM "$A1" focus --flush
has "a pending line older than this checkout's file: dropped, nothing written" "$OUT" "is newer than the pending one"
has "...the file keeps the newer line" "$(cat "$F")" "- the newer one"
TM "$A0" focus "for another key"
git -C "$A0" config sumela.devKey dev-x
TM "$A1" focus --flush
same "a pending line kept for another key: exit 3, it stays" "3 1" "$RC $([ -f "$SD/team-focus-pending" ] && echo 1)"
git -C "$A0" config sumela.devKey dev-a
printf 'key\tdev-a\nupdated\t%s\nline\tpassword=hunter22\n' "$(ago 1)" > "$SD/team-focus-pending"
TM "$A1" focus --flush
same "a pending line that fails the text checks (an edited state file): exit 3" 3 "$RC"
rm -f "$SD/team-focus-pending"

# ---------------------------------------------------------------------------------------------
echo "== t_foreign_focus_claim_refused"
mkorigin "$WORK/f1" && mkdev "$WORK/f1" alice alice@example.com dev && mkdev "$WORK/f1" bob bob@example.org dev &&
  mkdev "$WORK/f1" alice2 Alice@Example.com dev || bad "building the claim fixture"
wt "$WORK/f1/alice" task/al "$WORK/f1/al"
TM "$WORK/f1/al" focus "alice's focus"
same "alice writes her focus: exit 0" 0 "$RC"
commitpush "$WORK/f1/al" "docs(memory): focus dev" && git -C "$WORK/f1/alice" fetch -q origin
git -C "$WORK/f1/bob" fetch -q origin
wt "$WORK/f1/bob" task/bo "$WORK/f1/bo"
TM "$WORK/f1/bo" focus "bob's focus"
same "bob, with the same key, is refused: exit 3" 3 "$RC"
has "...the key is someone else's, the commit named" "$ERR" "the key dev is someone else's: _team/dev.md was added by another author (commit "
has "...on alice's pushed branch" "$ERR" "on origin/task/al"
hasnt "...no address printed" "$ERR" "@example"
same "...nothing written" "" "$(ls "$WORK/f1/bo/$TEAM" 2>/dev/null)"
TM "$WORK/f1/bob" key --write dev
same "bob already holds the key: --write of the same key is a no-op" 0 "$RC"
git -C "$WORK/f1/bob" config --unset sumela.devKey
TM "$WORK/f1/bob" key --write dev
same "key --write of someone else's key: exit 3" 3 "$RC"
same "...not set" "" "$(git -C "$WORK/f1/bob" config --local --get sumela.devKey)"
TM "$WORK/f1/bob" key --write dev-bob
same "another key: exit 0" 0 "$RC"
TM "$WORK/f1/bo" focus "bob's focus"
same "...then his own focus file: exit 0" 0 "$RC"
git -C "$WORK/f1/alice2" fetch -q origin; git -C "$WORK/f1/alice2" config --unset sumela.devKey
TM "$WORK/f1/alice2" key --write dev
same "alice from another clone (her address in another case) takes her key: exit 0" 0 "$RC"
wt "$WORK/f1/alice2" task/al2 "$WORK/f1/al2"
TM "$WORK/f1/al2" focus "alice from another clone"
same "...a focus there while her other clone's branch changed it unmerged: refused as parallel, not as a claim" 3 "$RC"
has "..." "$ERR" "also changed on origin/task/al"
hasnt "..." "$ERR" "someone else's"
# a mailmap kept outside the repository maps an earlier address
mkdev "$WORK/f1" alice3 alice.new@example.com ""
TM "$WORK/f1/alice3" key --write dev
same "alice under a new address: refused" 3 "$RC"
printf '<alice.new@example.com> <alice@example.com>\n' > "$WORK/f1/mailmap"
git -C "$WORK/f1/alice3" config mailmap.file "$WORK/f1/mailmap"
TM "$WORK/f1/alice3" key --write dev
same "...with a mailmap outside the repository mapping the old one: exit 0" 0 "$RC"
# a copy whose developer_key is not its name
focusf "$WORK/f1/bo/$TEAM/dev-carol.md" dev-zed 2026-01-01T00:00:00Z "not carol"
commitpush "$WORK/f1/bo" "a hand edit"
mkdev "$WORK/f1" carol carol@example.com dev-carol
wt "$WORK/f1/carol" task/ca "$WORK/f1/ca"
TM "$WORK/f1/ca" focus "carol"
same "a file at my key's path whose developer_key is another: exit 3" 3 "$RC"
has "...named" "$ERR" "its developer_key is dev-zed"
# a shallow clone: its boundary commit shows every file as added; that is no evidence (a documented limit)
git -C "$WORK/f1/al" push -q origin HEAD:main 2> /dev/null
git clone -q --depth 1 --no-local "$WORK/f1/origin.git" "$WORK/f1/shallow"
git -C "$WORK/f1/shallow" config user.email nobody@example.net && git -C "$WORK/f1/shallow" config user.name nobody
same "...(the fixture: _team/dev.md on the shallow clone's boundary commit)" 1 "$([ -f "$WORK/f1/shallow/$TEAM/dev.md" ] && echo 1)"
TM "$WORK/f1/shallow" key --write dev
same "a shallow clone: the boundary commit (no parents) is no evidence" 0 "$RC"

# ---------------------------------------------------------------------------------------------
echo "== t_focus_parallel_branches_guarded"
mkorigin "$WORK/f2" && mkdev "$WORK/f2" a dev-a@example.com dev-a || bad "building the parallel fixture"
wt "$WORK/f2/a" task/p1 "$WORK/f2/p1"; wt "$WORK/f2/a" task/p2 "$WORK/f2/p2"
TM "$WORK/f2/p1" focus "on p1"; commitpush "$WORK/f2/p1" "docs(memory): focus"
TM "$WORK/f2/p2" focus "on p2"
same "a focus on a second unmerged branch while p1 changed it: exit 3" 3 "$RC"
has "...names the branch" "$ERR" "also changed on task/p1"
TM "$WORK/f2/p1" focus "again on p1"
same "the same branch again: exit 0" 0 "$RC"
git -C "$WORK/f2/p1" commit -q --amend -am "docs(memory): focus, rewritten (not pushed yet)"
TM "$WORK/f2/p1" focus "after a rewrite"
same "...after a rewrite its own pushed ref (left behind) is left aside: exit 0" 0 "$RC"
git -C "$WORK/f2/p1" commit -qam "docs(memory): focus" && git -C "$WORK/f2/p1" push -q -f origin HEAD 2> /dev/null
git -C "$WORK/f2/p1" push -q origin HEAD:main && git -C "$WORK/f2/a" fetch -q origin
TM "$WORK/f2/p2" focus "on p2"
same "p1 merged into the base, p2 cut before it: exit 3" 3 "$RC"
has "...bring the base in first" "$ERR" "changed on the base origin/main since this branch left it"
git -C "$WORK/f2/p2" merge -q --no-edit origin/main
TM "$WORK/f2/p2" focus "on p2"
same "...once the base is merged in: exit 0" 0 "$RC"

# ---------------------------------------------------------------------------------------------
echo "== t_header_fetch_time and t_mine_and_no_key"
mkorigin "$WORK/f3" && mkdev "$WORK/f3" a dev-a@example.com "" || bad "building the header fixture"
TM "$WORK/f3/a" show
same "no fetch yet: the header says so" "as of base @ no fetch yet; pushed branches included; local work is invisible" "$(printf '%s\n' "$OUT" | head -1)"
has "no dev key: a notice says local work is not shown" "$ERR" "sumela.devKey is not set, so your local work is not in the team view"
fetchat "$WORK/f3/a"
TM "$WORK/f3/a" show
same "the header: the common dir's FETCH_HEAD mtime" "$HDR" "$(printf '%s\n' "$OUT" | head -1)"
has "nobody to show: one line says so" "$OUT" "(no open task and no focus on the base or the pushed branches)"
TM "$WORK/f3/a" show --mine
same "--mine without a key: exit 3" 3 "$RC"
git -C "$WORK/f3/a" config sumela.devKey dev-a
TM "$WORK/f3/a" show --mine
same "--mine with nothing: my line and (no open task)" "$HDR
dev-a (you) $DOT focus: -
  (no open task)" "$OUT"
TM "$WORK/nowhere" show
same "outside an install: exit 3" 3 "$RC"

# ---------------------------------------------------------------------------------------------
echo "== t_closed_record_hides_resurrected_copy and t_reopened_record_shows_again"
mkorigin "$WORK/f4" && mkdev "$WORK/f4" a dev-a@example.com dev-a && mkdev "$WORK/f4" b dev-b@example.com dev-b || bad "building the fixture"
K=2026-01-10-resurrect
wt "$WORK/f4/b" task/old "$WORK/f4/old"
rec "$WORK/f4/old/$TASKS/$K.md" "$K" dev-b active "$(ago 3)" task/old "$(ago 3)" "the old next step"
commitpush "$WORK/f4/old" "docs(memory): old"
wt "$WORK/f4/b" task/close "$WORK/f4/close"
rec "$WORK/f4/close/$TASKS/$K.md" "$K" dev-b done "$(ago 3)" task/old "$(ago 3)" "the old next step"
printf -- '- %s %s done %s promoted: - %s retired: - %s carried: -\n' "$(ago 1)" "$DOT" "$DOT" "$DOT" "$DOT" >> "$WORK/f4/close/$TASKS/$K.md"
commitpush "$WORK/f4/close" "docs(memory): close"
git -C "$WORK/f4/close" push -q origin HEAD:main
fetchat "$WORK/f4/a"
TM "$WORK/f4/a" show
same "the base holds it closed (newer); an older pushed branch still says active: hidden" "" "$(line_of "$OUT" "$K")"
rec "$WORK/f4/close/$TASKS/$K.md" "$K" dev-b active "$(ago 3)" task/old "$(ago 3)" "the old next step"
printf -- '- %s %s done %s promoted: - %s retired: - %s carried: -\n- %s %s reopened %s promoted: - %s retired: - %s carried: -\n' "$(ago 1)" "$DOT" "$DOT" "$DOT" "$DOT" "$(iso $((NOWS - 3600)))" "$DOT" "$DOT" "$DOT" "$DOT" >> "$WORK/f4/close/$TASKS/$K.md"
commitpush "$WORK/f4/close" "docs(memory): reopen"
fetchat "$WORK/f4/a"
TM "$WORK/f4/a" show
has "reopened on a pushed branch (newer than the base's done): shown again" "$(line_of "$OUT" "$K")" "$K $DOT active"
has "...under its owner" "$OUT" "dev-b $DOT focus: -"

# ---------------------------------------------------------------------------------------------
echo "== t_others_stale_14_30_hidden_after_30_own_never_hidden"
mkorigin "$WORK/f5" && mkdev "$WORK/f5" a dev-a@example.com dev-a && mkdev "$WORK/f5" b dev-b@example.com dev-b || bad "building the fixture"
S="$WORK/f5/seed"
rec "$S/$TASKS/2026-01-01-b-fresh.md" 2026-01-01-b-fresh dev-b active "$(ago 2)"
rec "$S/$TASKS/2026-01-01-b-stale.md" 2026-01-01-b-stale dev-b active "$(ago 20)"
rec "$S/$TASKS/2026-01-01-b-gone.md" 2026-01-01-b-gone dev-b paused "$(ago 40)"
rec "$S/$TASKS/2026-01-01-a-old.md" 2026-01-01-a-old dev-a paused "$(ago 90)"
focusf "$S/$TEAM/dev-b.md" dev-b "$(ago 20)" "b's stale focus"
focusf "$S/$TEAM/dev-c.md" dev-c "$(ago 40)" "c's old focus"
focusf "$S/$TEAM/dev-a.md" dev-a "$(ago 90)" "a's old focus"
git -C "$S" add -A && git -C "$S" commit -qm records && git -C "$S" push -q origin main
fetchat "$WORK/f5/a"
TM "$WORK/f5/a" show
has "another's task within 14 days: shown, not stale" "$(line_of "$OUT" b-fresh)" "active $DOT $(ago 2 | cut -c1-10) $DOT Task"
has "another's task older than 14 days: stale" "$(line_of "$OUT" b-stale)" "$DOT stale $DOT"
same "another's task older than 30 days: hidden" "" "$(line_of "$OUT" b-gone)"
has "my own task older than 30 days: never hidden" "$(line_of "$OUT" a-old)" "paused"
hasnt "...and not labelled stale" "$(line_of "$OUT" a-old)" "stale"
has "another's focus older than 14 days: stale" "$OUT" "focus: b's stale focus $DOT $(ago 20 | cut -c1-10) $DOT stale"
hasnt "another's focus older than 30 days: hidden" "$OUT" "c's old focus"
has "my own old focus: shown" "$OUT" "dev-a (you) $DOT focus: a's old focus"
same "I come first" "dev-a (you)" "$(printf '%s\n' "$OUT" | sed -n 2p | cut -d' ' -f1-2)"

# ---------------------------------------------------------------------------------------------
echo "== t_future_stamp_copy_never_newest"
mkorigin "$WORK/f6" && mkdev "$WORK/f6" a dev-a@example.com dev-a && mkdev "$WORK/f6" b dev-b@example.com dev-b || bad "building the fixture"
K=2026-01-11-future
wt "$WORK/f6/b" task/real "$WORK/f6/real"
rec "$WORK/f6/real/$TASKS/$K.md" "$K" dev-b active "$(ago 2)" task/real "$(iso $((NOWS - 60)))" "the real next step" "Real title"
commitpush "$WORK/f6/real" "docs(memory): real"
wt "$WORK/f6/b" task/far "$WORK/f6/far"
rec "$WORK/f6/far/$TASKS/$K.md" "$K" dev-b paused "$(ago 2)" task/far "2099-01-01T00:00:00Z" "a far future next step" "Far title"
commitpush "$WORK/f6/far" "docs(memory): far"
fetchat "$WORK/f6/a"
TM "$WORK/f6/a" show
has "a copy stamped far in the future (past now plus a day) never wins" "$(line_of "$OUT" "$K")" "active"
has "...its Continue Point line is ignored" "$(line_of "$OUT" "$K")" "next: the real next step (task/real)"
wt "$WORK/f6/b" task/near "$WORK/f6/near"
rec "$WORK/f6/near/$TASKS/$K.md" "$K" dev-b paused "$(ago 2)" task/near "$(ahead 7200)" "a near future next step" "Near title"
commitpush "$WORK/f6/near" "docs(memory): near"
rec "$WORK/f6/real/$TASKS/$K.md" "$K" dev-b active "$(ago 2)" task/real "$(ahead 3600)" "the real next step, now ahead too" "Real title"
commitpush "$WORK/f6/real" "docs(memory): real ahead"
fetchat "$WORK/f6/a"
TM "$WORK/f6/a" show
X="$(line_of "$OUT" "$K")"
B_REAL="$(git -C "$WORK/f6/a" rev-parse "origin/task/real:$TASKS/$K.md")"; B_NEAR="$(git -C "$WORK/f6/a" rev-parse "origin/task/near:$TASKS/$K.md")"
if [ "$B_REAL" \< "$B_NEAR" ]; then want=active wnext="the real next step, now ahead too (task/real)"; else want=paused wnext="a near future next step (task/near)"; fi
has "two copies stamped ahead of the clock both rank as now: the lower blob id wins, not the later stamp" "$X" "$K $DOT $want"
same "...the next step: capped stamps tie, then the later stamp" "next: a near future next step (task/near)" "next: ${X##*next: }"

# ---------------------------------------------------------------------------------------------
echo "== t_own_task_binds_this_checkout"
mkorigin "$WORK/f7" && mkdev "$WORK/f7" a dev-a@example.com dev-a || bad "building the fixture"
wt "$WORK/f7/a" task/own "$WORK/f7/own"
TK "$WORK/f7/own" new "Own task" --key 2026-01-12-own
commitpush "$WORK/f7/own" "docs(memory): own"
TK "$WORK/f7/own" set --status paused
same "a stampless pause in this checkout (uncommitted): exit 0" 0 "$RC"
fetchat "$WORK/f7/a"
TM "$WORK/f7/own" show --mine
has "this checkout's copy binds my own task: paused, though the pushed copy of the same rank says active" "$(line_of "$OUT" 2026-01-12-own)" "2026-01-12-own $DOT paused"
TM "$WORK/f7/a" show --mine
has "from another checkout (no copy there): by rank, the copies tie; blob order decides" "$(line_of "$OUT" 2026-01-12-own)" "2026-01-12-own $DOT"

# ---------------------------------------------------------------------------------------------
echo "== t_hostile_text_one_line_per_task"
mkorigin "$WORK/f8" && mkdev "$WORK/f8" a dev-a@example.com dev-a && mkdev "$WORK/f8" b dev-b@example.com dev-b || bad "building the fixture"
wt "$WORK/f8/b" task/evil "$WORK/f8/evil"
EV="$WORK/f8/evil"
rec "$EV/$TASKS/2026-01-13-evil.md" 2026-01-13-evil dev-b active "$(ago 1)" "$(printf 'task/x\342\200\256gnp')" "$(ago 1)" "$(printf 'next \342\200\250  2026-01-01-forged %s active\tcol \302\205  2026-01-01-forged2 password=hunter22 AKIAABCDEFGHIJKLMNOP\r' "$DOT")" "$(printf 'Title \342\200\256 bidi \342\200\213 zw \302\205 c1 token: ghp_abc123')"
rec "$EV/$TASKS/2026-01-13-tabowner.md" 2026-01-13-tabowner "$(printf 'dev-b\tforged')" active "$(ago 1)"
rec "$EV/$TASKS/2026-01-13-fakeowner.md" 2026-01-13-fakeowner "overlap: src/x" active "$(ago 1)"
focusf "$EV/$TEAM/dev-b.md" dev-b "$(ago 1)" "$(printf 'focus\033[31m red \342\200\256 -----BEGIN RSA PRIVATE KEY----- abc')"
focusf "$EV/$TEAM/dev-mallory.md" dev-alice "$(ago 1)" "mallory pretends"
commitpush "$EV" "docs(memory): evil"
fetchat "$WORK/f8/a"
TM "$WORK/f8/a" show
same "exit 0" 0 "$RC"
EVL="$(line_of "$OUT" 2026-01-13-evil)"
same "one line per task: the forged rows are no rows" "" "$(printf '%s\n' "$OUT" | grep '^  2026-01-01-forged')"
has "...they print inside the one line, as ?" "$EVL" "next: next ?  2026-01-01-forged $DOT active?col ?  2026-01-01-forged2 password=[redacted] [redacted]"
hasnt "no tab printed" "$OUT" "$(printf '\t')"
hasnt "no CR printed" "$OUT" "$(printf '\r')"
hasnt "no ESC printed" "$OUT" "$(printf '\033')"
hasnt "no bidi override printed" "$OUT" "$(printf '\342\200\256')"
hasnt "no zero-width space printed" "$OUT" "$(printf '\342\200\213')"
hasnt "no line separator printed" "$OUT" "$(printf '\342\200\250')"
hasnt "no C1 control printed" "$OUT" "$(printf '\302\205')"
has "the secrets are redacted" "$EVL" "token: [redacted]"
hasnt "...no secret value printed" "$OUT" "ghp_abc123"
hasnt "...nor the password" "$OUT" "hunter22"
hasnt "...nor the access key id" "$OUT" "AKIAABCDEFGHIJKLMNOP"
hasnt "...nor the PEM block" "$OUT" "RSA PRIVATE KEY"
has "the focus prints through san()" "$OUT" "dev-b $DOT focus: focus?[31m red ? [redacted]"
same "a record whose owner_key holds a tab is left out" "" "$(line_of "$OUT" tabowner)"
has "...with a notice" "$ERR" "the record 2026-01-13-tabowner on origin/task/evil has a tab in its task, status, owner_key or created line"
has "an owner_key that is not a key lists under (no valid owner_key), never as a line of its own" "$OUT" "(no valid owner_key) $DOT focus: -"
same "...no line starts with the forged owner" "" "$(printf '%s\n' "$OUT" | grep '^overlap: src/x')"
hasnt "a focus file whose developer_key is not its name is nobody's focus" "$OUT" "mallory pretends"
same "every line is a header, a developer, a task or an overlap" "" "$(printf '%s\n' "$OUT" | grep -v -e '^as of base' -e '^[a-z0-9(][^ ]* .*focus: ' -e '^  [0-9]' -e '^  +' -e '^overlap: ')"

# ---------------------------------------------------------------------------------------------
echo "== t_sources_and_window"
mkorigin "$WORK/f9" && mkdev "$WORK/f9" a dev-a@example.com dev-a && mkdev "$WORK/f9" b dev-b@example.com dev-b || bad "building the fixture"
B9="$WORK/f9/b"
i=1
while [ $i -le 22 ]; do
  n="$(printf '%02d' $i)"
  git -C "$B9" checkout -q -b "task/r$n" origin/main
  rec "$B9/$TASKS/2026-02-01-r$n.md" "2026-02-01-r$n" "dev-r$n" active "$(ago 1)"
  git -C "$B9" add -A && GIT_COMMITTER_DATE="@$((NOWS - 3600 * (30 - i))) +0000" git -C "$B9" commit -qm "r$n" && git -C "$B9" push -q origin "task/r$n" 2> /dev/null
  i=$((i + 1))
done
git -C "$B9" checkout -q -b task/aged origin/main
rec "$B9/$TASKS/2026-02-01-aged.md" 2026-02-01-aged dev-b active "$(ago 1)"
git -C "$B9" add -A && GIT_COMMITTER_DATE="@$((NOWS - 15 * 86400)) +0000" git -C "$B9" commit -qm aged && git -C "$B9" push -q origin task/aged 2> /dev/null
git -C "$B9" checkout -q -b task/merged origin/main
rec "$B9/$TASKS/2026-02-01-merged.md" 2026-02-01-merged dev-b active "$(ago 1)" task/merged "$(ago 1)" "on the merged branch"
git -C "$B9" add -A && git -C "$B9" commit -qm merged && git -C "$B9" push -q origin task/merged 2> /dev/null
git -C "$B9" checkout -q main && git -C "$B9" pull -q origin main 2> /dev/null && git -C "$B9" merge -q --no-ff -m "merge" task/merged && git -C "$B9" push -q origin main
fetchat "$WORK/f9/a"
TM "$WORK/f9/a" show
same "at most 8 pushed refs, the newest" 8 "$(printf '%s\n' "$OUT" | grep -c '^  2026-02-01-r')"
has "...r22 (the newest) is read" "$OUT" "2026-02-01-r22"
hasnt "...r14 is not" "$OUT" "2026-02-01-r14 "
hasnt "a ref committed 15 days ago is not read" "$OUT" "2026-02-01-aged"
has "a merged branch's record is read from the base" "$(line_of "$OUT" 2026-02-01-merged)" "on the merged branch"
TM "$WORK/f9/a" show --all
same "--all: at most 20" 20 "$(printf '%s\n' "$OUT" | grep -c '^  2026-02-01-r')"
# my own local work: a local branch and a worktree, uncommitted; another's record on my local branch is not
A9="$WORK/f9/a"
git -C "$A9" checkout -q -b task/mine origin/main
rec "$A9/$TASKS/2026-02-02-local.md" 2026-02-02-local dev-a active "$(ago 1)"
rec "$A9/$TASKS/2026-02-02-foreign.md" 2026-02-02-foreign dev-b active "$(ago 1)"
git -C "$A9" add -A && git -C "$A9" commit -qm local && git -C "$A9" checkout -q main
wt "$A9" task/wt "$WORK/f9/awt"
rec "$WORK/f9/awt/$TASKS/2026-02-02-untracked.md" 2026-02-02-untracked dev-a active "$(ago 1)"
rec "$WORK/f9/awt/$TASKS/2026-02-02-theirs.md" 2026-02-02-theirs dev-b active "$(ago 1)"
TM "$A9" show
has "my record on a local branch (unpushed) is read" "$OUT" "2026-02-02-local"
has "my untracked record in another worktree is read" "$OUT" "2026-02-02-untracked"
hasnt "another's record on my local branch is not (their local work is invisible)" "$OUT" "2026-02-02-foreign"
hasnt "another's record in my worktree is not" "$OUT" "2026-02-02-theirs"
TM "$WORK/f9/b" show
hasnt "my local work is invisible to the other developer" "$OUT" "2026-02-02-local"

# ---------------------------------------------------------------------------------------------
echo "== t_cache_keyed_by_base_tree"
C9="$A9/.sumela/.wiki/team-cache.tsv"
same "the cache is in the install's .sumela/.wiki/" 1 "$([ -f "$C9" ] && echo 1)"
same "...which ignores itself" "*" "$(cat "$A9/.sumela/.wiki/.gitignore")"
same "...and git ignores it" 0 "$(git -C "$A9" check-ignore -q .sumela/.wiki/team-cache.tsv; echo $?)"
has "...keyed by the base's ref and tree id" "$(head -1 "$C9")" "refs/remotes/origin/main=$(git -C "$A9" rev-parse origin/main^{tree})"
before="$(cat "$C9")"; ino="$(ls -i "$C9" | awk '{ print $1 }')"; TM "$A9" show; out1="$OUT"
same "a second run reads the cache, never writes it" "$ino" "$(ls -i "$C9" | awk '{ print $1 }')"
printf 'T\tgarbage\n' >> "$C9"
TM "$A9" show
same "a damaged cache is rebuilt" "$before" "$(cat "$C9")"
same "...the same view" "$out1" "$OUT"
S9="$WORK/f9/seed"; git -C "$S9" pull -q origin main 2> /dev/null
rec "$S9/$TASKS/2026-02-03-new-on-base.md" 2026-02-03-new-on-base dev-z active "$(ago 1)"
git -C "$S9" add -A && git -C "$S9" commit -qm "new on base" && git -C "$S9" push -q origin main
fetchat "$A9"
TM "$A9" show
has "the base's tree changed: the cache is rebuilt, the new record read" "$OUT" "2026-02-03-new-on-base"
has "...the cache key names the new tree" "$(head -1 "$C9")" "=$(git -C "$A9" rev-parse origin/main^{tree})"

# ---------------------------------------------------------------------------------------------
echo "== t_section_form_bounded and t_overlap_flags"
mkorigin "$WORK/fa" && mkdev "$WORK/fa" a dev-a@example.com dev-a || bad "building the fixture"
SA="$WORK/fa/seed"
for d in b c d e f g; do
  rec "$SA/$TASKS/2026-03-01-$d-one.md" "2026-03-01-$d-one" "dev-$d" active "$(ago 1)"
  rec "$SA/$TASKS/2026-03-01-$d-two.md" "2026-03-01-$d-two" "dev-$d" paused "$(ago 16)"
  focusf "$SA/$TEAM/dev-$d.md" "dev-$d" "$(ago 1)" "$(printf 'w%.0s' $(seq 1 190))"
done
git -C "$SA" add -A && git -C "$SA" commit -qm many && git -C "$SA" push -q origin main
for d in b c d; do
  git -C "$SA" checkout -q -b "task/$d-x" main
  rec "$SA/$TASKS/2026-03-02-$d-x.md" "2026-03-02-$d-x" "dev-$d" active "$(ago 0)"
  printf '%s\n' "$d" >> "$SA/src/a.txt"; printf '%s\n' "$d" > "$SA/src/$d.txt"; printf 'shared\n' > "$SA/src/shared-$d.txt"
  git -C "$SA" add -A && git -C "$SA" commit -qm "$d" && git -C "$SA" push -q origin "task/$d-x" 2> /dev/null
done
git -C "$SA" checkout -q main
fetchat "$WORK/fa/a"
wt "$WORK/fa/a" task/mine "$WORK/fa/mine"
printf 'mine\n' >> "$WORK/fa/mine/src/a.txt"; printf 'mine\n' > "$WORK/fa/mine/src/shared-b.txt"
TK "$WORK/fa/mine" new "My task" --key 2026-03-03-mine
git -C "$WORK/fa/mine" add -A && git -C "$WORK/fa/mine" commit -qm mine
TM "$WORK/fa/mine" show --section
same "--section: exit 0" 0 "$RC"
same "...within 400 B" 1 "$([ "$(printf '%s\n' "$OUT" | wc -c)" -le 400 ] && echo 1)"
same "...the header first" "team: as of base; pushed branches included; local work is invisible" "$(printf '%s\n' "$OUT" | head -1)"
has "...my line" "$OUT" "dev-a (you): 1 active, 0 paused $DOT focus: -"
has "...the flags in their short form" "$OUT" "overlap: src/a.txt $DOT dev-"
same "...at most 4 developers" 1 "$([ "$(printf '%s\n' "$OUT" | grep -c ': .* active, ')" -le 4 ] && echo 1)"
same "...at most 2 overlap flags" 1 "$([ "$(printf '%s\n' "$OUT" | grep -c '^overlap: ')" -le 2 ] && echo 1)"
has "...a marker names what was left out" "$OUT" "more $MDASH team show"
has "...stale counted" "$OUT" "(1 stale)"
TM "$WORK/fa/mine" show
has "overlap: a path both changed, the other developer and task named" "$OUT" "overlap: src/a.txt $DOT also changed by dev-b (2026-03-02-b-x) on origin/task/b-x $DOT +1 more path"
has "...for each pushed ref that holds another developer's task" "$OUT" "also changed by dev-c (2026-03-02-c-x) on origin/task/c-x"
hasnt "the wiki's own files never count" "$OUT" "overlap: $W"
same "a developer's tasks, by rank: the pushed one, then the base's" "2026-03-02-b-x 2026-03-01-b-one 2026-03-01-b-two" "$(printf '%s\n' "$OUT" | sed -n 's/^  \(2026-03-0[12]-b-[a-z-]*\) .*/\1/p' | tr '\n' ' ' | sed 's/ $//')"
same "within 4,000 B" 1 "$([ "$(printf '%s\n' "$OUT" | wc -c)" -le 4000 ] && echo 1)"
TM "$WORK/fa/a" show
hasnt "on the base checkout: no overlap flag" "$OUT" "overlap: "

# ---------------------------------------------------------------------------------------------
echo "== t_view_is_pure_function_of_rows"
VD="$WORK/fa/view"; mkdir -p "$VD"
TM "$WORK/fa/mine" show > /dev/null
# the rows as the run built them: one run with RT kept
keeprows() { _wtm_cmd_show > "$VD/out.direct" 2> /dev/null
  cp "$RT/rows" "$RT/refs.tsv" "$RT/myp" "$RT/refp" "$RT/refown" "$VD/" && printf '%s\n' "$WTM_HDR" > "$VD/hdr" && rm -rf "$RT"; }
viewof() { wiki_work_tree; _wtm_me; _wtm_clock; WTM_HDR="$(cat "$VD/hdr")"; RT="$VD"; _wtm_view "$1" "$2"; }
lib "$WORK/fa/mine" keeprows
v1="$(lib "$WORK/fa/mine" viewof "$VD/rows" full 2> /dev/null)"
LC_ALL=C awk 'BEGIN { srand(7) } { print rand() "\t" $0 }' "$VD/rows" | LC_ALL=C sort | cut -f2- > "$VD/rows.shuf"
LC_ALL=C sort -r "$VD/rows" > "$VD/rows.rev"
v2="$(lib "$WORK/fa/mine" viewof "$VD/rows.shuf" full 2> /dev/null)"
v3="$(lib "$WORK/fa/mine" viewof "$VD/rows.rev" section 2> /dev/null)"
v4="$(lib "$WORK/fa/mine" viewof "$VD/rows" section 2> /dev/null)"
same "the rows give the view the run printed" "$(cat "$VD/out.direct")" "$v1"
same "the same rows shuffled give the same view" "$v1" "$v2"
same "...reversed, the section form too" "$v4" "$v3"
same "...the view is not empty" 1 "$([ "$(printf '%s\n' "$v1" | wc -l)" -gt 5 ] && echo 1)"

# ---------------------------------------------------------------------------------------------
echo "== t_q7_convergence_all_merge_orders"
mkorigin "$WORK/q7" && mkdev "$WORK/q7" a dev-a@example.com dev-a && mkdev "$WORK/q7" b dev-b@example.com dev-b &&
  mkdev "$WORK/q7" c dev-c@example.com dev-c || bad "building the Q7 fixture"
QA="$WORK/q7/a"; QB="$WORK/q7/b"
wt "$QA" task/a1 "$WORK/q7/A1"; wt "$QA" task/a2 "$WORK/q7/A2"; wt "$QA" task/a3 "$WORK/q7/A3"
wt "$QB" task/b1 "$WORK/q7/B1"
q7ok=true
q() { "$SH" "$TOOL" -C "$1" "${@:2}" > /dev/null 2> "$WORK/q7.err" || { q7ok=false; echo "    step failed: ${*:2} ($(head -1 "$WORK/q7.err"))"; }; }
q "$WORK/q7/A1" task new "A one" --key 2026-04-01-a-one
q "$WORK/q7/A1" task continue "write the parser"
q "$WORK/q7/A1" team focus "the parser and the lexer"
commitpush "$WORK/q7/A1" "docs(memory): a-one" || q7ok=false
q "$WORK/q7/A2" task new "A two" --key 2026-04-01-a-two
q "$WORK/q7/A2" task rule "keep the API"
commitpush "$WORK/q7/A2" "docs(memory): a-two" || q7ok=false
q "$WORK/q7/A3" task new "A three across two branches" --key 2026-04-01-a-three
commitpush "$WORK/q7/A3" "docs(memory): a-three" || q7ok=false
git -C "$QA" worktree add -q -b task/a4 "$WORK/q7/A4" task/a3            # the task's second branch, stacked on a3
q "$WORK/q7/A4" task continue --task 2026-04-01-a-three "the second half on a4"
commitpush "$WORK/q7/A4" "docs(memory): a-three on a4" || q7ok=false
sleep 1
q "$WORK/q7/A3" task continue "the first half on a3"
commitpush "$WORK/q7/A3" "docs(memory): a-three continue" || q7ok=false
q "$WORK/q7/A1" task close 2026-04-01-a-one
commitpush "$WORK/q7/A1" "docs(memory): close a-one (while a-two starts on a2)" || q7ok=false
q "$WORK/q7/B1" task new "B one" --key 2026-04-01-b-one
q "$WORK/q7/B1" task continue "b's next step"
q "$WORK/q7/B1" team focus "b on the exporter"
commitpush "$WORK/q7/B1" "docs(memory): b-one" || q7ok=false
[ "$q7ok" = true ] && ok "the writes on five branches of two developers" || bad "the writes on five branches of two developers"
QC="$WORK/q7/c"
fetchat "$QC"
TM "$QC" show
PRE="$OUT"
has "before any merge, from a third clone: A's tasks from the pushed branches" "$(line_of "$PRE" 2026-04-01-a-two)" "active"
has "...the task across a3 and a4: the newest Continue Point line across both copies" "$(line_of "$PRE" 2026-04-01-a-three)" "next: the first half on a3 (task/a3)"
same "...the task closed on a1 is hidden" "" "$(line_of "$PRE" 2026-04-01-a-one)"
has "...B's task" "$(line_of "$PRE" 2026-04-01-b-one)" "next: b's next step (task/b1)"
has "...both focus lines" "$PRE" "dev-a $DOT focus: the parser and the lexer"
# every order of the five branches, by git merge-tree when this git has --write-tree (2.38), else in a worktree
QS="$WORK/q7/s"; git clone -q "$WORK/q7/origin.git" "$QS" && git -C "$QS" config user.name s && git -C "$QS" config user.email s@example.com
BR="origin/task/a1 origin/task/a2 origin/task/a3 origin/task/a4 origin/task/b1"
BASEC="$(git -C "$QS" rev-parse origin/main)"
: > "$WORK/q7.trees"; conflicts=0; orders=0
if git -C "$QS" merge-tree --write-tree "$BASEC" "$BASEC" > /dev/null 2>&1; then
  dfs() {  # <commit> <remaining branches...>
    local c="$1" b t m rest
    shift
    if [ $# -eq 0 ]; then git -C "$QS" rev-parse "$c^{tree}" >> "$WORK/q7.trees"; orders=$((orders + 1)); return; fi
    for b in "$@"; do
      rest=""; for t in "$@"; do [ "$t" = "$b" ] || rest="$rest $t"; done
      if t="$(git -C "$QS" merge-tree --write-tree "$c" "$b" 2> /dev/null)" && t="${t%%"$NL"*}" && [ -n "$t" ]; then
        m="$(git -C "$QS" commit-tree "$t" -p "$c" -p "$b" -m "merge $b")"
        # shellcheck disable=SC2086
        dfs "$m" $rest
      else
        conflicts=$((conflicts + 1))
      fi
    done
  }
  # shellcheck disable=SC2086
  dfs "$BASEC" $BR
else
  perms() { local p="$1" b r t; shift; if [ $# -eq 0 ]; then printf '%s\n' "$p"; return; fi
    for b in "$@"; do r=""; for t in "$@"; do [ "$t" = "$b" ] || r="$r $t"; done; perms "$p $b" $r; done; }
  # shellcheck disable=SC2086
  perms "" $BR > "$WORK/q7.perms"
  while IFS= read -r p; do
    git -C "$QS" checkout -q --detach "$BASEC"
    for b in $p; do git -C "$QS" merge -q --no-ff --no-edit "$b" > /dev/null 2>&1 || { conflicts=$((conflicts + 1)); git -C "$QS" merge --abort 2> /dev/null; }; done
    git -C "$QS" rev-parse "HEAD^{tree}" >> "$WORK/q7.trees"; orders=$((orders + 1))
  done < "$WORK/q7.perms"
fi
same "all 120 merge orders ran" 120 "$orders"
same "...no merge conflicted (across developers, and across one developer's parallel tasks)" 0 "$conflicts"
same "...every order ends in one tree" 1 "$(LC_ALL=C sort -u "$WORK/q7.trees" | wc -l | tr -d ' ')"
# the view after the merges, read from the base only, equals the one read from the pushed branches
TIPS=""; for b in $BR; do TIPS="$TIPS $(git -C "$QS" rev-parse "$b")"; done
git -C "$QS" checkout -q -B main origin/main
for b in $TIPS; do git -C "$QS" merge -q --no-ff --no-edit "$b" > /dev/null 2>&1; done
git -C "$QS" push -q origin main && git -C "$QS" push -q origin --delete task/a1 task/a2 task/a3 task/a4 task/b1 2> /dev/null
git -C "$QC" fetch -q --prune origin; fetchat "$QC"
TM "$QC" show
same "after the merges (one order), the view from the base equals the view from the pushed branches" "$PRE" "$OUT"
git -C "$QS" reset -q --hard "$BASEC"
for b in $(printf '%s\n' $TIPS | LC_ALL=C sort -r); do git -C "$QS" merge -q --no-ff --no-edit "$b" > /dev/null 2>&1; done
same "...(the fixture: the reverse order holds every record and focus file)" 6 "$(git -C "$QS" ls-tree --name-only HEAD "$TASKS/" "$TEAM/" | wc -l | tr -d ' ')"
git -C "$QS" push -q -f origin HEAD:main
fetchat "$QC"
TM "$QC" show
same "...and after the reverse order" "$PRE" "$OUT"

# ---------------------------------------------------------------------------------------------
echo "== t_push_on_attach_offer"
mkorigin "$WORK/fb" && mkdev "$WORK/fb" a dev-a@example.com dev-a || bad "building the fixture"
FB="$WORK/fb/a"; wt "$FB" task/po "$WORK/fb/po"
offer() { OUT="$(lib "$FB" wiki_team_push_offer "$WORK/fb/po" task/po 2026-05-01-po 2> "$WORK/run.err")"; RC=$?; ERR="$(cat "$WORK/run.err")"; }
offer; same "sumela.pushOnAttach unset: nothing" "0 " "$RC $OUT"
git -C "$FB" config sumela.pushOnAttach off; offer; same "off: nothing" "0 " "$RC $OUT"
git -C "$FB" config sumela.pushOnAttach yes; offer; same "another value: nothing offered" "0 " "$RC $OUT"
has "...a notice says so" "$ERR" "neither offer nor off"
git -C "$FB" config sumela.pushOnAttach offer; offer
has "offer, the branch not pushed: the offer and the command with -u" "$OUT" "  git -C $WORK/fb/po push -u origin task/po"
has "...asks first" "$OUT" "Ask the user"
git -C "$WORK/fb/po" push -q -u origin task/po 2> /dev/null; offer
same "pushed and up to date: nothing" "0 " "$RC $OUT"
git -C "$WORK/fb/po" commit -q --allow-empty -m more; offer
has "ahead of its pushed ref: the offer, no -u" "$OUT" "  git -C $WORK/fb/po push origin task/po"
git -C "$FB" config --global sumela.pushOnAttach offer 2> /dev/null; git -C "$FB" config --unset sumela.pushOnAttach; offer
has "set in the global config: offered too" "$OUT" "push origin task/po"
git config --global --unset sumela.pushOnAttach
same "task attach can source wiki-team.sh for the offer: wiki-task.sh is not sourced again (its lock state kept)" "held-by-attach wiki_team_push_offer" \
  "$( cd "$FB" && WIKI_TOOL_DIR="$TOOL_DIR" WIKI_TOOL_ROOT="$REPO_ROOT" WIKI_TOOL="$TOOL" WIKI_SUB=task && . "$TOOL_DIR/lib/wiki-common.sh" &&
      . "$TOOL_DIR/lib/wiki-task.sh" && WT_LOCK=held-by-attach && . "$TOOL_DIR/lib/wiki-team.sh" && printf '%s %s' "$WT_LOCK" "$(command -v wiki_team_push_offer)" )"

# ---------------------------------------------------------------------------------------------
echo "== t_scale_view_under_budget"
if [ -n "${SKIP_SCALE:-}" ]; then
  skip "SKIP_SCALE is set"
else
  SC="$WORK/sc"; mkorigin "$SC" && mkdev "$SC" a dev-01@example.com dev-01 || bad "building the scale fixture"
  SS="$SC/seed"
  t0="$(ms)"
  mkdir -p "$SS/$W/_tasks" "$SS/$W/_team"
  LC_ALL=C awk -v w="$SS/$W" -v dot="$DOT" -v md="$MDASH" -v now="$NOWS" '
    function iso(e,   d, r, z, era, doe, yoe, y, doy, mp, dd, mm) { d = int(e / 86400); r = e - d * 86400; z = d + 719468; era = int(z / 146097); doe = z - era * 146097
      yoe = int((doe - int(doe / 1460) + int(doe / 36524) - int(doe / 146096)) / 365); y = yoe + era * 400; doy = doe - (365 * yoe + int(yoe / 4) - int(yoe / 100))
      mp = int((5 * doy + 2) / 153); dd = doy - int((153 * mp + 2) / 5) + 1; mm = (mp < 10) ? mp + 3 : mp - 9; if (mm <= 2) y++
      return sprintf("%04d-%02d-%02dT%02d:%02d:%02dZ", y, mm, dd, int(r / 3600), int((r % 3600) / 60), r % 60) }
    BEGIN { split("active active active active paused done done done done abandoned", st, " ")
      for (i = 1; i <= 500; i++) { k = sprintf("2026-%02d-%02d-task-%03d", 1 + (i % 12), 1 + (i % 28), i); f = w "/_tasks/" k ".md"
        c = iso(now - (i % 40) * 86400)
        printf "---\ntype: task\ntask: %s\ntitle: Generic task %03d\nowner: Dev %02d\nowner_key: dev-%02d\nstatus: %s\ncreated: %s\nspec: -\nplan: -\n---\n\n# Task %s Generic task %03d\n\n## Task Ground Rules\n\n- R1 %s %s %s user %s never call the network from a reader\n\n## Task Decisions\n\n- D1 %s %s %s user %s one fold table\n\n## Open Questions\n\n## Agent Notes\n\n## Continue Point\n\n### feature/t%03d\n- %s %s next step %03d %s checkpoint: -\n\n## Sessions\n\n## Close-out\n", k, i, 1 + (i % 12), 1 + (i % 12), st[1 + (i % 10)], c, md, i, dot, substr(c, 1, 10), dot, dot, dot, substr(c, 1, 10), dot, dot, i, c, dot, i, dot > f; close(f) }
      for (i = 1; i <= 12; i++) { f = sprintf("%s/_team/dev-%02d.md", w, i); printf "---\ntype: team-member\ndeveloper_key: dev-%02d\n---\n\n## Focus\n- focus of developer %02d\nupdated: %s\n", i, i, iso(now - i * 86400) > f; close(f) } }' 2> /dev/null ||
    bad "writing the scale records"
  git -C "$SS" add -A && git -C "$SS" commit -qm "500 records" && git -C "$SS" push -q origin main
  i=1
  while [ $i -le 20 ]; do
    n="$(printf '%02d' $i)"; git -C "$SS" checkout -q -b "feature/open-$n" main
    for r in $((i * 7 % 500 + 1)) $((i * 13 % 500 + 1)) $((i * 29 % 500 + 1)); do
      f="$(ls "$SS/$TASKS" | sed -n "${r}p")"; printf -- '- D2 %s %s %s user %s decision on open branch %s\n' "$DOT" "$TODAY" "$DOT" "$DOT" "$n" >> "$SS/$TASKS/$f"
    done
    git -C "$SS" add -A && git -C "$SS" commit -qm "open $n" && git -C "$SS" push -q origin "feature/open-$n" 2> /dev/null
    i=$((i + 1))
  done
  git -C "$SS" checkout -q main
  fetchat "$SC/a"
  wt "$SC/a" feature/mine "$SC/mine"
  echo "  time  building the scale fixture: $(( $(ms) - t0 )) ms (500 records, 12 focus files, 20 pushed refs)"
  t0="$(ms)"; TM "$SC/mine" show; t1="$(ms)"
  same "team show on the scale fixture (cache cold): exit 0" 0 "$RC"
  echo "  time  team show, cache cold: $((t1 - t0)) ms"
  t0="$(ms)"; TM "$SC/mine" show; t1="$(ms)"
  same "team show (cached base): exit 0" 0 "$RC"
  if [ $((t1 - t0)) -le 2000 ]; then ok "team show with a cached base under 2 s ($((t1 - t0)) ms)"; else bad "team show with a cached base under 2 s ($((t1 - t0)) ms)"; fi
  same "...within 4,000 B" 1 "$([ "$(printf '%s\n' "$OUT" | wc -c)" -le 4000 ] && echo 1)"
  t0="$(ms)"; TM "$SC/mine" show --section; t1="$(ms)"
  echo "  time  team show --section (cached base): $((t1 - t0)) ms"
  same "...--section within 400 B" 1 "$([ "$(printf '%s\n' "$OUT" | wc -c)" -le 400 ] && echo 1)"
  t0="$(ms)"; TM "$SC/mine" show --all; t1="$(ms)"
  echo "  time  team show --all (cached base): $((t1 - t0)) ms"
fi

echo ""
echo "test_wiki_team.sh: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
