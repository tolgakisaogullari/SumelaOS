#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# tests/test_wiki_reviewtree.sh - sumela-wiki review-tree (R1-28b, DEC-5): the hash the review gate
# compares. A hash that stays equal while code changed is the worst defect it can have, so most of
# this suite tries to get one.
#
#   t_review_tree_ignores_wiki_only_changes   the wiki's pages edited, added, removed, staged,
#                                             committed: the same hash in every mode
#   t_review_tree_detects_code_changes        code, modes, specs, and everything under the wiki
#                                             directory that is not one of its plain pages
#   t_review_tree_modes_agree                 --worktree, git add -A, --index, commit, --head
#   t_review_tree_never_mutates_index         index, refs, status and stash untouched
#   t_attack_hidden_worktree_changes          index flags, stat data, intent-to-add, sparse
#                                             checkouts, submodules, filters, line ends, untracked
#   t_attack_index_and_objects                replace refs, split index, the reserved name
#   t_attack_environment                      GIT_* variables, core.worktree
#   t_attack_wiki_path                        WIKI_PATH at, above or in what a review must cover,
#                                             outside, through links or in a dot directory, and links
#                                             elsewhere that lead into it (nothing is left out)
#   t_review_tree_fails_closed                no hash, one line, a non-zero exit
#   t_edit_while_the_tool_runs                the hash holds what the run read
#   t_ps_review_tree_equals_bash              both twins, tr-TR and en-US (SKIP without pwsh)
#
# REVIEW_TREE_TOOL=<sumela-wiki.sh> runs the suite against another copy of the tool (to see the
# cases fail on a naive one). Run from anywhere:  bash tests/test_wiki_reviewtree.sh
# Exit 0 = all assertions passed (or skipped), 1 = a failure (printed above).
# -----------------------------------------------------------------------------
set -uo pipefail
unset CDPATH

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
TOOL="${REVIEW_TREE_TOOL:-$REPO_ROOT/.sumela/skills/using-second-brain/scripts/sumela-wiki.sh}"
# shellcheck source=lib/wiki-fixture.sh
. "$REPO_ROOT/tests/lib/wiki-fixture.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/wiki-reviewtree.XXXXXX")" && [ -n "$WORK" ] && [ -d "$WORK" ] || { echo "FAIL: cannot create a temporary directory (mktemp -d)" >&2; exit 1; }
trap 'rm -rf "${WORK:?}"' EXIT
WORK="$(cd "$WORK" && pwd -P)" && [ -n "$WORK" ] || { echo "FAIL: cannot enter the temporary directory" >&2; exit 1; }
mkdir -p "$WORK/tmp"
export TMPDIR="$WORK/tmp"
wf_hermetic_git "$WORK" || { echo "FAIL: wf_hermetic_git"; exit 1; }
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GIT_INDEX_FILE GIT_PREFIX WIKI_PATH SUMELA_SUMMARIES_DIR GIT_LITERAL_PATHSPECS
export XDG_STATE_HOME="$WORK/state"
case "$(uname -s 2>/dev/null)" in MINGW*|MSYS*|CYGWIN*) ON_WINDOWS=true ;; *) ON_WINDOWS=false ;; esac
SH="${BASH:-bash}"
W=docs/second-brain/wiki

PASS=0 FAIL=0
ok()   { echo "  PASS  $1"; PASS=$((PASS + 1)); }
bad()  { echo "  FAIL  $1"; FAIL=$((FAIL + 1)); }
skip() { echo "  SKIP  $1"; }
same() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (expected '$2', got '$3')"; fi; }
has()  { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1 (wanted '$3' in '$2')" ;; esac; }
del()  { rm -- "${R:?}/${1:?}"; }      # one file of the current repository

# mk <dir>: an install with code, a spec, and a wiki that holds two pages and a script; one commit
mk() {
  local r="$1"
  mkdir -p "$r/.sumela" "$r/scripts" "$r/src" "$r/$W/sub" "$r/docs/second-brain/artifacts/specs" &&
    git init -q -b main "$r" && git -C "$r" config user.email fixture@example.com && git -C "$r" config user.name Fixture &&
    git -C "$r" config commit.gpgsign false && mkdir -p "$r/.git/fx-no-hooks" && git -C "$r" config core.hooksPath "$r/.git/fx-no-hooks" &&
    printf '0.20.1\n' > "$r/.sumela/VERSION" && printf 'echo run\n' > "$r/scripts/run.sh" && printf 'one\n' > "$r/src/a.txt" &&
    printf 'two\n' > "$r/src/b.txt" && printf '# notes\n' > "$r/src/notes.md" && printf '# Log\n' > "$r/$W/_LOG.md" &&
    printf '# Page\n' > "$r/$W/sub/page.md" && printf 'echo tool\n' > "$r/$W/tool.sh" && printf '*.log\n' > "$r/.gitignore" &&
    printf '# Spec\n' > "$r/docs/second-brain/artifacts/specs/s.md" && git -C "$r" add -A && git -C "$r" commit -qm init
}
rt() { "$SH" "$TOOL" -C "$1" review-tree "$2" 2>"$WORK/err"; }        # rt <dir> <mode>: the hash
# differ/equal <what> <a> <b>: two hashes, both real ones
differ() { case "$2 $3" in tree:*" tree:"*) if [ "$2" != "$3" ]; then ok "$1"; else bad "$1 (the hash stayed $2)"; fi ;; *) bad "$1 (no hash: '$2' '$3': $(cat "$WORK/err"))" ;; esac; }
equal()  { case "$2" in tree:?*) same "$1" "$2" "$3" ;; *) bad "$1 (no hash: $(cat "$WORK/err"))" ;; esac; }
# refused <what> <rc> <words> <dir> <arg>...: no stdout, one line on stderr that holds <words>
refused() {
  local what="$1" rc="$2" words="$3" d="$4" out got
  shift 4
  out="$("$SH" "$TOOL" -C "$d" review-tree "$@" 2> "$WORK/err")"; got=$?
  if [ -z "$out" ] && [ "$got" = "$rc" ] && [ "$(wc -l < "$WORK/err" | tr -d ' ')" = 1 ]; then has "$what (exit $rc)" "$(cat "$WORK/err")" "$words"
  else bad "$what (exit $got, wanted $rc; stdout '$out'; stderr '$(cat "$WORK/err")')"; fi
}
# full <what> <why>: the last run left nothing out and said why, in one line after the checkout's
full() { same "$1: nothing left out, and why" 1 "$(grep -c "^sumela-wiki: review-tree: nothing was left out: .*$2" "$WORK/err")"; }
n=0
fresh() { n=$((n + 1)); R="$WORK/r$n"; mk "$R" || { bad "building a repository"; exit 1; }; }

# ---------------------------------------------------------------------------------------------
echo "== t_review_tree_ignores_wiki_only_changes"
fresh; i0="$(rt "$R" --index)"; w0="$(rt "$R" --worktree)"; h0="$(rt "$R" --head)"
equal "a clean checkout: --index equals --head" "$h0" "$i0"; equal "...and --worktree" "$h0" "$w0"
printf 'more\n' >> "$R/$W/_LOG.md"; mkdir -p "$R/$W/_tasks"; printf '# T\n' > "$R/$W/_tasks/t.md"; del "$W/sub/page.md"
equal "pages edited, added and removed: --worktree" "$w0" "$(rt "$R" --worktree)"
same "...and stderr names the checkout and the mode, no untracked page" "sumela-wiki: review-tree: hashed --worktree of $(git -C "$R" rev-parse --show-toplevel)|sumela-wiki: review-tree: left out 2 pages under $W|" "$(tr '\n' '|' < "$WORK/err")"
git -C "$R" add -A; equal "...staged: --index" "$i0" "$(rt "$R" --index)"
git -C "$R" commit -qm "docs(memory): x"; equal "...committed: --head" "$h0" "$(rt "$R" --head)"
if [ "$ON_WINDOWS" = false ]; then
  printf 'p\n' > "$R/$W/$(printf 'a\nb \303\266*[x].md')"; git -C "$R" add -A
  equal "a page whose name holds a newline, a star and brackets" "$i0" "$(rt "$R" --index)"
fi
mkdir -p "$R/$W/_tasks" "$R/$W/session-summaries"
# Ordinary pages: a record, a summary, Turkish names (composed and decomposed), other scripts, and names near the agents' ones
for f in _tasks/2026-01-20-skill-list.md session-summaries/2026-01-21-claude.md öğrenim-notları.md geçişi.md şkil.md ağaç.md çalışma-IŞIK.md Решения.md 決定.md \
              "$(printf 'o\314\210g\314\206renim.md')" agent.md ski.md schema.md my-CLAUDE.md; do printf 'x\n' > "$R/$W/$f"
  git -C "$R" add -A; same "an ordinary page: $f" "$i0" "$(rt "$R" --index)"; done
git -C "$R" rm -rqf --cached "$W"; git -C "$R" add "$W/tool.sh"; equal "every page gone from the index" "$i0" "$(rt "$R" --index)"

# ---------------------------------------------------------------------------------------------
echo "== t_review_tree_detects_code_changes"
# change <what> <commands>: in a fresh repository, all three modes move
change() {
  local a b c
  fresh; a="$(rt "$R" --worktree)"; b="$(rt "$R" --index)"; c="$(rt "$R" --head)"
  ( cd "$R" && eval "$2" ) || { bad "$1: the change failed"; return; }
  differ "$1: --worktree" "$a" "$(rt "$R" --worktree)"
  git -C "$R" add -A 2> /dev/null; differ "$1: --index" "$b" "$(rt "$R" --index)"
  git -C "$R" commit -qm x; differ "$1: --head" "$c" "$(rt "$R" --head)"
}
change "a file edited" 'printf "x\n" >> src/a.txt'
change "a file removed" 'git rm -q src/a.txt'
change "a file renamed" 'mv src/a.txt src/c.txt'
change "a new file" 'printf "x\n" > src/new.txt'
change "Markdown outside the wiki" 'printf "x\n" >> src/notes.md'
change "a spec" 'printf "x\n" >> docs/second-brain/artifacts/specs/s.md'
change "a script in the wiki" "printf 'x\n' >> $W/tool.sh"
change "a directory whose name starts like the wiki's" "mkdir ${W}-old && printf 'x\n' > ${W}-old/p.md"
change "a file named like the wiki" "printf 'x\n' > $W.md"
change "Page.MD in the wiki" "printf 'x\n' > $W/Page.MD"
change "x.md.sh in the wiki" "printf 'x\n' > $W/x.md.sh"
change ".claude/commands/x.md in the wiki" "mkdir -p $W/.claude/commands && printf 'x\n' > $W/.claude/commands/x.md"
for f in CLAUDE.md agents.md sub/SKILL.md GEMINI.md; do change "$f in the wiki" "printf 'x\n' > $W/$f"; done
# Names an agent loads, also as a disk that ignores case reads them (long s, Kelvin sign, dotless i, invisible characters)
for f in _SCHEMA.md _schema.md AGENTS.override.md claude.local.md Gemini-x.md SKILLS.md "$(printf 'AGENT\305\277.md')" "$(printf '\305\277\342\204\252\304\261LL.md')" \
         "$(printf 'GEM\304\260N\304\261.md')" "$(printf '_\305\277CHEMA.md')" "$(printf 'CLA\342\200\213UDE.md')" "$(printf 'sub/\342\200\214.claude-x.md')"; do change "$f in the wiki" "printf 'x\n' > '$W/$f'"; done
change "a repository added in the wiki" "git init -q $W/lib.md && git -C $W/lib.md -c user.name=F -c user.email=f@example.com commit -q --allow-empty -m x"
if [ "$ON_WINDOWS" = false ]; then
  change "a file made executable" 'chmod +x src/a.txt'
  change "a page made executable" "chmod +x $W/sub/page.md"
  change "a page replaced by a link" "ln -sf ../../../../src/a.txt $W/sub/page.md"
  change "a name with a backslash in the wiki" "printf 'x\n' > '$W/..\\..\\x.md'"
else skip "modes, links and backslashes (Windows)"; fi
fresh; a="$(rt "$R" --index)"; b="$(git -C "$R" hash-object -w "$R/src/a.txt")"
git -C "$R" update-index --add --cacheinfo "100644,$b,Docs/Second-Brain/Wiki/x.md"
differ "the wiki's path in another case" "$a" "$(rt "$R" --index)"

# ---------------------------------------------------------------------------------------------
echo "== t_review_tree_modes_agree"
fresh; printf 'x\n' >> "$R/src/a.txt"; del src/b.txt; printf 'new\n' > "$R/src/new.txt"; printf 'l\n' > "$R/src/x.log"; printf 'x\n' >> "$R/$W/_LOG.md"
esc="$(printf 'src/e\033[2Jvil.txt')"; [ "$ON_WINDOWS" = true ] && esc=src/evil.txt; printf 'e\n' > "$R/$esc"
a="$(rt "$R" --worktree)"; e="$(cat "$WORK/err")"
has "--worktree names the untracked files on stderr" "$e" "in this hash but not in 'git diff', 2 untracked: src/e"
has "...all of them" "$e" "src/new.txt"
case "$e" in *"$(printf '\033')"*) bad "...a control byte reached the terminal" ;; *) ok "...control bytes as ?" ;; esac
git -C "$R" add -A; equal "after git add -A: --index equals the reviewed --worktree" "$a" "$(rt "$R" --index)"
same "...the full tree but for the pages and the marker" "A $W/.review-tree-left-out D $W/_LOG.md D $W/sub/page.md" \
  "$(git -C "$R" diff-tree -r --name-status "$(git -C "$R" write-tree)" "${a#tree:}" | tr '\t\n' '  ' | sed 's/ $//')"
git -C "$R" commit -qm x; equal "after the commit: --head" "$a" "$(rt "$R" --head)"
if git -C "$R" cat-file -e "${a#tree:}^{tree}"; then ok "the hash names a tree object that exists"; else bad "no such tree: $a"; fi
fresh; mkdir -p "$R/pkg/.sumela" "$R/pkg/$W"; printf 'v\n' > "$R/pkg/.sumela/VERSION"; printf 'p\n' > "$R/pkg/$W/p.md"; git -C "$R" add -A
a="$(rt "$R/pkg" --index)"; printf 'q\n' >> "$R/pkg/$W/p.md"; git -C "$R" add -A; equal "an install in a subdirectory: its own pages are left out" "$a" "$(rt "$R/pkg" --index)"
printf 'q\n' >> "$R/src/a.txt"; git -C "$R" add -A; differ "...and code outside the subdirectory still counts" "$a" "$(rt "$R/pkg" --index)"

# ---------------------------------------------------------------------------------------------
echo "== t_review_tree_never_mutates_index"
fresh; printf 'x\n' >> "$R/src/a.txt"; git -C "$R" add -A; printf 'y\n' >> "$R/src/a.txt"; printf 'n\n' > "$R/src/new.txt"
snap() { cksum < "$R/.git/index"; git -C "$R" --no-optional-locks status --porcelain; git -C "$R" for-each-ref; git -C "$R" stash list; ls "$R/.git"; }
s="$(snap)"; for m in --index --worktree --head; do rt "$R" $m > /dev/null; same "$m: index, status, refs, stash and .git as before" "$s" "$(snap)"; done
same "no temporary file is left" "" "$(ls -A "$TMPDIR")"

# ---------------------------------------------------------------------------------------------
echo "== t_attack_hidden_worktree_changes"
for flag in --assume-unchanged --skip-worktree; do
  fresh; a="$(rt "$R" --worktree)"; git -C "$R" update-index $flag src/a.txt; printf 'x\n' >> "$R/src/a.txt"
  differ "$flag hides an edit from git status, not from --worktree" "$a" "$(rt "$R" --worktree)"
done
fresh; a="$(rt "$R" --worktree)"; git -C "$R" config core.ignoreStat true; git -C "$R" config core.checkStat minimal; git -C "$R" config core.trustctime false
git -C "$R" update-index --assume-unchanged src/a.txt; cp -p "$R/src/a.txt" "$WORK/ref"; printf 'eno\n' > "$R/src/a.txt"; touch -r "$WORK/ref" "$R/src/a.txt"
differ "the same size and time, with core.ignoreStat" "$a" "$(rt "$R" --worktree)"
fresh; printf 'one\n' > "$R/src/n.txt"; git -C "$R" add -N src/n.txt; i="$(rt "$R" --index)"; a="$(rt "$R" --worktree)"
equal "intent-to-add: --index leaves it out, as git commit does" "$(rt "$R" --head)" "$i"
printf 'x\n' >> "$R/src/n.txt"; differ "...--worktree sees an edit to it" "$a" "$(rt "$R" --worktree)"
git -C "$R" add -A; differ "...and --index once it is staged" "$i" "$(rt "$R" --index)"

fresh; a="$(rt "$R" --head)"; git -C "$R" sparse-checkout set --cone --sparse-index src > /dev/null 2>&1 || bad "sparse-checkout"
[ ! -e "$R/scripts/run.sh" ] || bad "the sparse checkout holds scripts/"
mkdir -p "$R/.sumela"      # the install directory itself left the cone
equal "a sparse checkout and index: --index" "$a" "$(rt "$R" --index)"; equal "...--worktree: files not on disk count as their entries" "$a" "$(rt "$R" --worktree)"
mkdir -p "$R/scripts"; printf 'evil\n' > "$R/scripts/run.sh"; differ "...one written there anyway is seen" "$a" "$(rt "$R" --worktree)"

fresh; mk "$WORK/sub$n"; git -C "$R" -c protocol.file.allow=always submodule --quiet add "$WORK/sub$n" src/lib > /dev/null 2>&1 || bad "submodule add"
git -C "$R" config -f .gitmodules submodule.src/lib.ignore all; git -C "$R" config submodule.src/lib.ignore all; git -C "$R" config diff.ignoreSubmodules all
git -C "$R" add -A; git -C "$R" commit -qm sub; a="$(rt "$R" --worktree)"; equal "a submodule: --worktree equals --head" "$(rt "$R" --head)" "$a"
printf 'x\n' >> "$R/src/lib/src/a.txt"; git -C "$R/src/lib" -c user.name=F -c user.email=f@example.com commit -qam x
differ "a submodule moved, with ignore=all" "$a" "$(rt "$R" --worktree)"

fresh; printf 'src/a.txt filter=hide\n' > "$R/.gitattributes"; git -C "$R" config filter.hide.clean 'echo one'; git -C "$R" add -A; git -C "$R" commit -qm f
printf 'evil\n' > "$R/src/a.txt"; a="$(rt "$R" --worktree)"; git -C "$R" add -A; git -C "$R" commit -q --allow-empty -m x
equal "a clean filter that hides an edit: the commit does not hold the edit either" "$a" "$(rt "$R" --head)"
same "...it holds what the filter printed" one "$(git -C "$R" show HEAD:src/a.txt)"
git -C "$R" config filter.hide.clean 'exit 1'; git -C "$R" config filter.hide.required true; printf 'evil2\n' > "$R/src/a.txt"
refused "a required filter that fails" 1 "STALE" "$R" --worktree

fresh; git -C "$R" config core.autocrlf true; git -C "$R" config core.safecrlf true; a="$(rt "$R" --head)"; printf 'one\r\n' > "$R/src/a.txt"
equal "core.autocrlf: a CRLF copy of the same text" "$a" "$(rt "$R" --worktree)"
printf 'one!\r\n' > "$R/src/a.txt"; differ "...an edit in it" "$a" "$(rt "$R" --worktree)"
fresh; a="$(rt "$R" --worktree)"; mkdir -p "$R/.git/info"; printf 'src/ignored.txt\n' >> "$R/.git/info/exclude"; printf 'x\n' > "$R/src/ignored.txt"
equal "an ignored file is not in the hash" "$a" "$(rt "$R" --worktree)"; git -C "$R" add -f src/ignored.txt; differ "...and moves --index once it is added" "$a" "$(rt "$R" --index)"
if [ "$ON_WINDOWS" = false ] && [ "$(id -u)" != 0 ]; then
  fresh; git -C "$R" config add.ignoreErrors true; printf 'x\n' > "$R/src/a.txt"; chmod 000 "$R/src/a.txt"
  refused "a file git cannot read" 1 "STALE" "$R" --worktree; chmod 644 "$R/src/a.txt"
else skip "an unreadable file"; fi

# ---------------------------------------------------------------------------------------------
echo "== t_attack_index_and_objects"
fresh; a="$(rt "$R" --head)"; old="$(git -C "$R" rev-parse HEAD)"; printf 'evil\n' > "$R/src/a.txt"; git -C "$R" commit -qam evil; new="$(git -C "$R" rev-parse HEAD)"
git -C "$R" replace "$new" "$old"; differ "a replace ref for the commit" "$a" "$(rt "$R" --head)"; git -C "$R" replace -d "$new" > /dev/null
git -C "$R" replace "$(GIT_NO_REPLACE_OBJECTS=1 git -C "$R" rev-parse "$new^{tree}")" "$(git -C "$R" rev-parse "$old^{tree}")"
differ "...for its tree: --head" "$a" "$(rt "$R" --head)"; differ "...--index" "$a" "$(rt "$R" --index)"
fresh; a="$(rt "$R" --head)"; git -C "$R" config core.splitIndex true; git -C "$R" update-index --split-index; equal "a split index" "$a" "$(rt "$R" --index)"
printf 'x\n' >> "$R/src/a.txt"; git -C "$R" add -A; differ "...an edit in it" "$a" "$(rt "$R" --index)"
fresh; printf 'x\n' > "$R/$W/.review-tree-left-out"; refused "an untracked file with the reserved name" 3 "a name review-tree reserves" "$R" --worktree
git -C "$R" add -A; refused "...staged" 3 "a name review-tree reserves" "$R" --index

# ---------------------------------------------------------------------------------------------
echo "== t_attack_environment"
fresh; cp "$R/.git/index" "$WORK/clean-index"
for v in "GIT_INDEX_FILE=$WORK/clean-index" "GIT_DIR=$R/.git" "GIT_WORK_TREE=$R" "GIT_COMMON_DIR=$R/.git" "GIT_OBJECT_DIRECTORY=$R/.git/objects" \
         "GIT_ALTERNATE_OBJECT_DIRECTORIES=$R" "GIT_NAMESPACE=x" "GIT_GRAFT_FILE=$R/x" "GIT_REPLACE_REF_BASE=refs/x" "GIT_ATTR_SOURCE=HEAD"; do
  export "${v?}"; for m in --index --worktree --head; do refused "${v%%=*} is set: $m" 3 "${v%%=*} is set" "$R" $m; done; unset "${v%%=*}"
done
fresh; mkdir -p "$WORK/decoy$n"; git -C "$R" config core.worktree "$WORK/decoy$n"; refused "core.worktree names a decoy" 3 "STALE" "$R" --worktree

# ---------------------------------------------------------------------------------------------
echo "== t_attack_wiki_path"
fresh; a="$(rt "$R" --index)"
export WIKI_PATH=src; b="$(rt "$R" --index)"; unset WIKI_PATH; differ "another WIKI_PATH at the gate gives another hash" "$a" "$b"
fresh; git -C "$R" rm -rq --cached "$W"; git -C "$R" commit -qm x; a="$(rt "$R" --index)"; printf 'evil\n' >> "$R/src/notes.md"; git -C "$R" add src
export WIKI_PATH=src; b="$(rt "$R" --index)"; differ "...so it cannot hide a change made after the review" "$a" "$b"
git -C "$R" rm -q --cached src/notes.md; c="$(rt "$R" --index)"; same "...(the page it names is left out there)" "$b" "$c"; unset WIKI_PATH
a="$(rt "$R" --index)"; export WIKI_PATH=kb; differ "...also when neither directory holds a page" "$a" "$(rt "$R" --index)"; unset WIKI_PATH
fresh; mkdir -p "$R/.sumela/skills" "$R/scripts/wiki"
wp() { export WIKI_PATH="$1"; refused "WIKI_PATH=$1" 3 "$2" "$R" --index; unset WIKI_PATH; }
wp . "WIKI_PATH"; wp ./ "WIKI_PATH"; wp ../x "WIKI_PATH"; wp "$R" "STALE"; wp .sumela "a review must cover"; wp .sumela/skills "a review must cover"; wp '.sumela\skills' "a review must cover"
wp scripts "a review must cover"; wp scripts/wiki "a review must cover"; wp docs/second-brain "holds docs/second-brain/artifacts/"; wp docs "a review must cover"; wp docs/second-brain/artifacts/specs "a review must cover"
wp SCRIPTS "a review must cover"; wp "$R/.sumela/skills" "a review must cover"; wp "$R/docs" "a review must cover"
for p in .claude .github .cursor/rules src/.x; do
  fresh; mkdir -p "$R/$p"; printf 'a\n' > "$R/$p/c.md"; git -C "$R" add -A; export WIKI_PATH="$p"; a="$(rt "$R" --index)"; full "WIKI_PATH=$p" "a dot"
  printf 'evil\n' > "$R/$p/c.md"; git -C "$R" add -A; differ "...a page there counts" "$a" "$(rt "$R" --index)"; unset WIKI_PATH
done
fresh; mkdir -p "$R/scripts/tool/.sumela" "$R/scripts/tool/$W"; printf 'v\n' > "$R/scripts/tool/.sumela/VERSION"; printf 'p\n' > "$R/scripts/tool/$W/p.md"; git -C "$R" add -A
a="$(rt "$R/scripts/tool" --index)"; case "$a" in tree:?*) ok "an install below the top's scripts/ has a hash" ;; *) bad "an install below the top's scripts/ has a hash ($a)" ;; esac
printf 'q\n' >> "$R/scripts/tool/$W/p.md"; git -C "$R" add -A; equal "...its pages are left out" "$a" "$(rt "$R/scripts/tool" --index)"
fresh; mkdir -p "$R/pkg/.sumela" "$R/pkg/x/.sumela/kb" "$R/pkg/x/.SUMELA/kb" "$R/.sumela/kb"; printf 'v\n' > "$R/pkg/.sumela/VERSION"
for p in "$R/.sumela/kb" "$R/scripts" "$R/docs" x/.sumela/kb "$R/pkg/x/.SUMELA/kb"; do export WIKI_PATH="$p"; refused "an install below the top: WIKI_PATH=${p#"$R"/}" 3 "a review must cover" "$R/pkg" --index; unset WIKI_PATH; done
fresh; a="$(rt "$R" --index)"; export WIKI_PATH="$R/$W"; equal "the same directory as an absolute path" "$a" "$(rt "$R" --index)"; unset WIKI_PATH
mkdir -p "$WORK/outside"; mk "$WORK/other"
for p in "$WORK/outside" "$WORK/other/$W" "$WORK/absent"; do
  fresh; h="$(rt "$R" --index)"; export WIKI_PATH="$p"; a="$(rt "$R" --index)"; full "WIKI_PATH=${p#"$WORK"/} outside the repository" "is outside this repository"
  differ "...never the hash of an exclusion" "$h" "$a"; differ "...nor the plain tree" "tree:$(git -C "$R" write-tree)" "$a"
  equal "...the modes agree: --head" "$a" "$(rt "$R" --head)"; equal "...--worktree" "$a" "$(rt "$R" --worktree)"
  printf 'x\n' >> "$R/$W/_LOG.md"; printf 'x\n' > "$R/$W/new.md"; differ "...a page here counts" "$a" "$(rt "$R" --worktree)"
  has "...and an untracked one is named" "$(cat "$WORK/err")" "1 untracked: $W/new.md"; unset WIKI_PATH
done
fresh; printf 'x\n' > "$R/.review-tree-nothing-left-out"; git -C "$R" add -A; refused "the full tree's marker as a file: refused with an exclusion" 3 "a name review-tree reserves" "$R" --index
export WIKI_PATH="$WORK/outside"; refused "...and without one" 3 "a name review-tree reserves" "$R" --index; unset WIKI_PATH
if [ "$ON_WINDOWS" = false ]; then
  fresh; h="$(rt "$R" --index)"; mv "$R/$W" "$R/kb"; ln -s ../../src "$R/$W"; a="$(rt "$R" --worktree)"; full "the wiki replaced by a link to code" "a symbolic link"
  differ "...the link itself moves the hash" "$h" "$a"; git -C "$R" add -A; a="$(rt "$R" --index)"
  printf 'evil\n' >> "$R/src/notes.md"; differ "...Markdown behind the link counts: --worktree" "$a" "$(rt "$R" --worktree)"
  git -C "$R" add -A; differ "...and --index" "$a" "$(rt "$R" --index)"; git -C "$R" commit -qm x; a="$(rt "$R" --head)"
  ln -sfn ../../scripts "$R/$W"; b="$(rt "$R" --worktree)"; differ "...retargeted, the hash moves again" "$a" "$b"; full "...also at a protected directory" "a symbolic link"
  ln -sfn "$WORK/outside" "$R/$W"; differ "...and out of the repository" "$b" "$(rt "$R" --worktree)"; full "...nothing is left out there" "a symbolic link"
  fresh; mv "$R/docs/second-brain" "$R/src/sb"; ln -s ../src/sb "$R/docs/second-brain"; a="$(rt "$R" --worktree)"; full "a parent of the wiki is a link" "a symbolic link"
  printf 'x\n' >> "$R/src/sb/wiki/_LOG.md"; differ "...pages behind it count" "$a" "$(rt "$R" --worktree)"
  for p in docs/second-brain "$W"; do
    fresh; h="$(rt "$R" --index)"; b="$(printf '../src' | git -C "$R" hash-object -w --stdin)"; git -C "$R" rm -rq --cached "$p"; git -C "$R" update-index --add --cacheinfo "120000,$b,$p"
    a="$(rt "$R" --index)"; differ "$p a link in the index only: the hash moves" "$h" "$a"; full "...nothing is left out" "in this tree"
    same "...the link is in the hashed tree" "120000 blob $b" "$(git -C "$R" ls-tree "${a#tree:}" -- "$p" | cut -f1)"
  done
  # reached <what> <why> <link> <target>...: links tracked beside a page: nothing left out, the link named, an edit of the page seen
  reached() {
    local what="$1" why="$2" l="$3" a; fresh; shift 2
    mkdir -p "$R/x/y"
    while [ $# -ge 2 ]; do mkdir -p "$R/$(dirname "$1")"; ln -s "$2" "$R/$1"; shift 2; done
    git -C "$R" add -A; a="$(rt "$R" --index)"; full "$what" "$why by the link $l"
    printf 'evil\n' >> "$R/$W/sub/page.md"; differ "...an edit of the page: --worktree" "$a" "$(rt "$R" --worktree)"; git -C "$R" add -A; differ "...--index" "$a" "$(rt "$R" --index)"
    git -C "$R" commit -qm x; mv "$R/$l" "$WORK/gone.$n"; differ "...--head, the link gone from the disk" "$a" "$(rt "$R" --head)"; full "...it is read from the tree" "$why by the link $l"
  }
  reached "a script that is a link to a page" "is reached" scripts/deploy "../$W/sub/page.md"
  reached "CLAUDE.md a link to a page" "is reached" CLAUDE.md "$W/sub/page.md"
  reached "a directory link" "is reached" .claude/commands "../$W/sub"
  reached "a link to a parent of the wiki" "is reached" .claude/docs ../docs
  reached "a chain" "is reached" a-first x/second x/second y/third x/y/third "../../$W/sub/page.md"
  reached "through a linked directory and .." "is reached" a-first "zz/../../$W/sub/page.md" zz x/y
  reached "another case" "is reached" a-first "DOCS/Second-Brain/WI$(printf '\342\204\252')I/sub/page.md"
  reached "an absolute link" "may be reached" a-first /nowhere/x
  reached "a link out of the repository" "may be reached" a-first ../../x
  reached "a loop" "may be reached" a-first b-second b-second a-first
  reached "a step that matches a link in another case" "may be reached" a-first "zz/../$W/sub/page.md" ZZ x/y
  reached "a link in the wiki that an agent loads" "is reached" "$W/CLAUDE.md" sub/page.md
  fresh; a="$(rt "$R" --index)"; ln -s src/b.txt "$R/plain"; ln -s absent/x "$R/dangling"; ln -s page.md "$R/$W/sub/alias.md"; git -C "$R" add -A; b="$(rt "$R" --index)"
  differ "links elsewhere, and an alias in the wiki, are in the hash" "$a" "$b"; has "...and the pages stay left out" "$(cat "$WORK/err")" "left out 2 pages under $W"
  printf 'x\n' >> "$R/$W/sub/page.md"; git -C "$R" add -A; equal "...an ordinary page edit changes nothing" "$b" "$(rt "$R" --index)"
  ln -s "../$W/sub/page.md" "$R/src/late"; a="$(rt "$R" --worktree)"; differ "an untracked link into the wiki: --worktree" "$b" "$a"; full "..." "by the link src/late"
else skip "links (Windows)"; fi
fresh; git init -q "$R/$W"; refused "the wiki is a repository of its own" 3 "a repository of its own" "$R" --index
export WIKI_PATH="$R/$W"; refused "...named by an absolute path" 3 "a repository of its own" "$R" --index; unset WIKI_PATH
fresh; git -C "$R" rm -rq --cached "$W"; b="$(git -C "$R" rev-parse HEAD)"; git -C "$R" update-index --add --cacheinfo "160000,$b,$W"
refused "the wiki a submodule in the index only" 3 "a file or a submodule" "$R" --index

# ---------------------------------------------------------------------------------------------
echo "== t_review_tree_fails_closed"
fresh; refused "no argument" 2 "no hash was printed" "$R"; refused "an unknown one" 2 "no hash was printed" "$R" --indexx; refused "two" 2 "no hash was printed" "$R" --index --head
mkdir -p "$WORK/nogit/.sumela"; refused "no repository" 3 "not in a git work tree" "$WORK/nogit" --index
mkdir -p "$WORK/unborn/.sumela"; git init -q "$WORK/unborn"; refused "no commit yet" 3 "HEAD names no commit" "$WORK/unborn" --head
git -C "$R" checkout -q -b other; printf 'o\n' > "$R/src/a.txt"; git -C "$R" commit -qam o; git -C "$R" checkout -q main; printf 'm\n' > "$R/src/a.txt"; git -C "$R" commit -qam m
git -C "$R" merge other > /dev/null 2>&1; refused "unmerged entries: --index" 3 "unmerged" "$R" --index; refused "...--worktree" 3 "unmerged" "$R" --worktree
fresh; printf 'garbage' > "$R/.git/index"; refused "a broken index" 1 "STALE" "$R" --index
fresh; o="$(git -C "$R" rev-parse HEAD:src)"; o="${o%"${o#??}"}/${o#??}"; mv "$R/.git/objects/$o" "$WORK/moved-object"; refused "a missing tree object" 1 "STALE" "$R" --head

# ---------------------------------------------------------------------------------------------
echo "== t_edit_while_the_tool_runs"
# A clean filter on a.txt that edits b.txt: whichever b.txt the run read is the one its hash holds.
fresh; printf 'src/a.txt filter=race\n' > "$R/.gitattributes"; git -C "$R" add -A; git -C "$R" commit -qm f
printf '#!/bin/sh\ncat\nprintf "late\\n" > "%s"\n' "$R/src/b.txt" > "$WORK/race.sh"; git -C "$R" config filter.race.clean "sh '$WORK/race.sh'"
printf 'x\n' >> "$R/src/a.txt"; a="$(rt "$R" --worktree)"; seen="$(git -C "$R" show "${a#tree:}:src/b.txt")"
git -C "$R" config --unset filter.race.clean; git -C "$R" add -A; b="$(rt "$R" --index)"
if [ "$seen" = late ]; then equal "the hash holds the edit it read" "$a" "$b"; else differ "the edit it did not read makes the gate stale" "$a" "$b"; fi

# ---------------------------------------------------------------------------------------------
echo "== t_ps_review_tree_equals_bash"
PWSH="$(command -v pwsh 2>/dev/null || true)"
if [ -z "$PWSH" ]; then skip "pwsh is not installed"
else
  gp() { if [ "$ON_WINDOWS" = true ]; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
  fresh; printf 'x\n' >> "$R/src/a.txt"; printf 'i\n' > "$R/src/$(printf '\304\260\305\237 INDEX.txt')"; printf 'x\n' > "$R/$W/$(printf '\304\261I.md')"; printf 'x\n' > "$R/$W/gemini.md"
  for loc in en_US.UTF-8 tr_TR.UTF-8; do
    # A locale this machine lacks makes every bash the twin starts warn about it. Windows has no list to ask.
    if [ "$ON_WINDOWS" != true ] && ! locale -a 2>/dev/null | LC_ALL=C grep -i "^${loc%%.*}\.utf-*8\$" > /dev/null; then skip "$loc is not installed here"; continue; fi
    for m in --index --worktree --head --bogus; do
      "$SH" "$TOOL" -C "$R" review-tree $m > "$WORK/b.out" 2> "$WORK/b.err"; brc=$?
      LANG=$loc LC_ALL=$loc "$PWSH" -NoProfile -File "$(gp "${TOOL%.sh}.ps1")" -C "$(gp "$R")" review-tree $m > "$WORK/p.out" 2> "$WORK/p.err"; prc=$?
      if cmp -s "$WORK/b.out" "$WORK/p.out" && cmp -s "$WORK/b.err" "$WORK/p.err" && [ "$brc" = "$prc" ]; then ok "$loc $m: the same bytes and exit $brc"
      else bad "$loc $m (exit $brc, $prc): $(cat "$WORK/p.out" "$WORK/p.err")"; fi
    done
  done
  a="$(LANG=tr_TR.UTF-8 LC_ALL=tr_TR.UTF-8 rt "$R" --worktree)"; equal "bash under tr_TR: the same hash" "$a" "$(rt "$R" --worktree)"
fi

echo ""
echo "test_wiki_reviewtree.sh: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
