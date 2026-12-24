# shellcheck shell=bash
# -----------------------------------------------------------------------------
# tests/lib/wiki-lint-fixture.sh - the repositories of the lint suites (R1-22):
# tests/test_wiki_lint.sh and tests/test_wiki_lint.ps1. Sourced, never run, after
# tests/lib/wiki-fixture.sh. Synthetic throughout. Needs WORK, a directory of the suite's own.
#
#   render <install>, mk <install>, base <install>, rec <file> <key> <owner_key> [<rule line>...],
#   R <ID> <text> [<date>] [<by>], edit <file> <sed expression>, after <file> <line> <new line>,
#   long <n>, G <dir> <git args>...: see each
#   wl_states <dir>   one repository per state that the twins are compared on, under <dir>:
#     clean/      the rendered templates on a task branch, nothing changed; also with a dev key unset
#     whole/      a page for every whole-file check, records of every age, focus files
#     staged/     on a task branch: every diff-scoped finding staged; more in the working tree;
#                 untracked pages with odd names
#     committed/  the same changes committed on the branch
#     merge/, squash/, pick/ (a cherry-pick stopped; a rule its resolution dropped), nobase/ (a base
#                 nothing names), moved/ (a page renamed and one split, long lines with them; the
#                 wiki also at "kb [a] b", for WIKI_PATH), orphan/ (no commit yet), nowiki/, sub/pkg
#                 (an install in a subdirectory),
#     crlf/       the staged state with every wiki file checked out with CRLF
# -----------------------------------------------------------------------------

DOT="$(printf '\302\267')"; MDASH="$(printf '\342\200\224')"; ARROW="$(printf '\342\206\222')"
TODAY="$(date -u +%Y-%m-%d)"
WIKI=docs/second-brain/wiki
TASKS="$WIKI/_tasks"
G() { wf_git "$@"; }
# render <install>: the wiki's templates as setup writes them, and the folders git keeps
render() {
  local m="$1" t
  mkdir -p "$m/$WIKI/_improvement-queue" "$m/docs/second-brain/artifacts/plans" "$m/docs/second-brain/artifacts/specs" || return 1
  for t in _INDEX.md _LOG.md _SEARCH_INDEX.md active-project-context.md architecture-decisions.md; do
    LC_ALL=C sed "s/{{project_name}}/Fixture/g; s/{{date_created}}/$TODAY/g" "$WF_REPO_ROOT/docs/second-brain/template/wiki/$t.template" > "$m/$WIKI/$t" || return 1
  done
  cp "$WF_REPO_ROOT/docs/second-brain/template/wiki/_SCHEMA.md" "$m/$WIKI/" &&
    cp "$WF_REPO_ROOT/docs/second-brain/template/wiki/_improvement-queue/README.md" "$m/$WIKI/_improvement-queue/"
}
# mk <dir>: an install on main with origin/main its base, the rendered templates, dev key dev-one
mk() {
  local m="$1"
  mkdir -p "$m" && git init -q --bare -b main "$m.origin" && git init -q -b main "$m" && mkdir -p "$m/.git/fx-no-hooks" "$m/.sumela" &&
    git -C "$m" config core.hooksPath "$m/.git/fx-no-hooks" && git -C "$m" config commit.gpgsign false &&
    git -C "$m" config user.name "Fixture Dev" && git -C "$m" config user.email fixture.dev@example.com &&
    git -C "$m" config sumela.devKey dev-one && git -C "$m" remote add origin "$m.origin" &&
    printf '0.20.1\n' > "$m/.sumela/VERSION" && printf '.sumela/.wiki/\n' > "$m/.gitignore" && render "$m" &&
    wf_commit "$m" init && git -C "$m" push -q origin main && git -C "$m" fetch -q origin && git -C "$m" remote set-head origin main > /dev/null ||
    { echo "FAIL: building $m"; exit 1; }
}
base() { git -C "$1" push -q origin HEAD:main && git -C "$1" fetch -q origin; }   # HEAD lands on the base
# rec <file> <key> <owner_key> [<rule line>...]: a record as the tool writes one, status active
rec() {
  local f="$1" k="$2" o="$3"; shift 3
  mkdir -p "${f%/*}"
  { printf -- '---\ntype: task\ntask: %s\ntitle: Fixture task\nowner: %s\nowner_key: %s\nstatus: active\ncreated: %s\nspec: -\nplan: -\n---\n\n# Task %s Fixture task\n\n## Task Ground Rules\n' "$k" "$o" "$o" "${REC_CREATED:-${TODAY}T00:00:00Z}" "$MDASH"
    [ $# -eq 0 ] || printf '%s\n' "$@"
    printf '\n## Task Decisions\n- D1 %s %s %s user %s one parser for both %s task\n\n## Open Questions\n- Q1 %s %s %s user %s which cap\n\n## Agent Notes\n- N1 %s %s %s agent %s the cache is warm\n\n## Continue Point\n\n### %s\n- %s %s the next step %s checkpoint: -\n\n## Sessions\n\n## Close-out\n' \
      "$DOT" "${REC_DAY:-$TODAY}" "$DOT" "$DOT" "$ARROW" "$DOT" "${REC_DAY:-$TODAY}" "$DOT" "$DOT" "$DOT" "${REC_DAY:-$TODAY}" "$DOT" "$DOT" "${REC_BRANCH:-feature/one}" "${REC_DAY:-$TODAY}T00:00:00Z" "$DOT" "$DOT"
  } > "$f"
}
R() { printf -- '- %s %s %s %s %s %s %s' "$1" "$DOT" "${3:-$TODAY}" "$DOT" "${4:-user}" "$DOT" "$2"; }     # R <ID> <text> [<date>] [<by>]
edit() { LC_ALL=C sed "$2" "$1" > "$WORK/edit.x" && cp "$WORK/edit.x" "$1"; }                             # edit <file> <sed expression>
after() { WL_A="$2" WL_B="$3" LC_ALL=C awk '{ print } $0 == ENVIRON["WL_A"] && !n++ { print ENVIRON["WL_B"] }' "$1" > "$WORK/after.x" && cp "$WORK/after.x" "$1"; }   # after <file> <line> <new line>
long() { LC_ALL=C awk -v n="$1" 'BEGIN { for (i = 0; i < n; i++) printf "x"; print "" }'; }

wl_changes() {  # <install>: every diff-scoped finding, in the working tree
  local m="$1" i
  long 260 | LC_ALL=C sed 's/^/- /' >> "$m/$WIKI/_INDEX.md"
  printf -- '- [z](../artifacts/specs/2026-01-04-z.md) - new\n- [[session-summaries/2026-01-04-z#top|the session]] - too\n' >> "$m/$WIKI/_INDEX.md"
  for i in "- the export waits for feature/one" "- **@alice**: the retry flow" "- 2026-01-02: shipped the export" "- [x] the export" "- a \`~~code~~\` span is no strike" "- [the design](<../artifacts/specs/2026-01-05-\303\247ay.md>)"; do after "$m/$WIKI/active-project-context.md" "## Next" "$(printf '%b' "$i")"; done
  printf '| [[architecture-decisions]] | decision | a | b | again |\n| [[session-summaries/2026-01-01-x]] | s | a | b | c |\n| [[topic\\|alias]] | concept | c |\n| [[page]] | concept | `a|b` | c | d |\n' >> "$m/$WIKI/_SEARCH_INDEX.md"
  { printf '\n## no brackets\n\n- x\n\n## [%s] code-commit | long\n\n' "$TODAY"; i=0; while [ $i -lt 24 ]; do printf -- '- a bullet of an entry that says far too much about one small change, again and again\n'; i=$((i + 1)); done; } >> "$m/$WIKI/_LOG.md"
  printf '\n## AD-01: one\n\n## **AD-1**: another\n\n| TD-1 | x |\n' >> "$m/$WIKI/architecture-decisions.md"
  { printf 'x\n'; long 2100; long 2200; } > "$m/$WIKI/$(printf 'k\303\266nig a b.md')"
  rec "$m/$TASKS/2026-01-06-beta.md" 2026-01-06-beta dev-two "$(R R1 "skip the slow suite")"
  edit "$m/$TASKS/2026-01-05-alpha.md" '/^- R1 /d'
}
wl_whole() {  # <install>: a page for every whole-file check
  local m="$1" i ad="$1/$WIKI/architecture-decisions.md" old
  old="$(date -u -d '-40 days' +%Y-%m-%d 2>/dev/null || date -u -v-40d +%Y-%m-%d)"
  wl_changes "$m"
  # two sections of v0.19's page: a per-developer bullet, and links to pages a project may not have yet
  printf '\n## Active Work (Per Developer)\n\n- **@bob**: the cache\n\n## References\n\n- [[domain-entities]] [[tech-debt-and-known-issues]] [[api-registry]]\n' >> "$m/$WIKI/active-project-context.md"
  edit "$m/$WIKI/active-project-context.md" 's/^date_updated: .*/date_updated: 2025-01-02/'
  edit "$m/$WIKI/_LOG.md" 's/^## \[....-..-..\] migration/## [2025-01-02] migration/'
  printf -- '- [[architecture-decisions]] - again\n- [gone](gone.md) - [[topic]]\n* [[Insights/A-Page.md#top\\|x]] and [b](insights/b%%20c.md?x#y)\n- [[no-such-page]] [[../outside/x]] [[YYYY-MM-DD-x]] [[v1.2]] <!-- [[in-a-comment]] --> `[[in-code]]`\n' >> "$m/$WIKI/_INDEX.md"
  mkdir -p "$m/$WIKI/insights" "$m/$WIKI/index" "$m/$WIKI/archive" "$m/$WIKI/_team/dev-one" "$m/docs/second-brain/artifacts/reports"; printf 'x\n' > "$m/docs/second-brain/artifacts/reports/r.md"
  printf 'see [[nowhere]], [[topic]], [x](../../../nowhere/x.md), [y](../../../.sumela/VERSION), [m](mailto:a@example.com), [r](/abs)\n[z](<b c.md>) [t](b%%20c.md "title")\n\n```\n[[in-a-fence]]\n```\n' > "$m/$WIKI/insights/a-page.md"
  printf 'x\n' > "$m/$WIKI/insights/b c.md"; printf 'x\n' > "$m/$WIKI/archive/old.md"; printf -- '- [[architecture-decisions]] - sub\n- [[insights/a-page]]\n' > "$m/$WIKI/index/insights.md"
  LC_ALL=C awk 'BEGIN { for (i = 0; i < 3200; i++) printf "a line of a page that nobody could read whole in one call, one of very many, %05d %05d\n", i, i }' > "$m/$WIKI/topic.md"
  LC_ALL=C awk 'BEGIN { for (i = 1; i < 760; i++) printf "\n## AD-%03d: a decision\n\nA line of the register, one of many, and then a few words more.\n", i }' >> "$ad"
  i=1; while [ $i -le 7 ]; do rec "$m/$TASKS/2026-01-0$i-t.md" "2026-01-0$i-t" dev-one; i=$((i + 1)); done
  REC_CREATED="${old}T00:00:00Z" REC_DAY="$old" rec "$m/$TASKS/2026-01-08-old.md" 2026-01-08-old "$(printf 'd\303\251v')"
  printf -- '---\ntype: team-member\ndeveloper_key: dev-one\nbranch: feature/one\n---\n' > "$m/$WIKI/_team/dev-one/wrong.md"
}
wl_states() {  # <dir>
  local d="$1" m
  mkdir -p "$d" || return 1
  mk "$d/clean"; git -C "$d/clean" checkout -q -b feature/one
  mk "$d/nokey"; rec "$d/nokey/$TASKS/2026-01-05-alpha.md" 2026-01-05-alpha dev-two; git -C "$d/nokey" config --unset sumela.devKey
  mk "$d/whole"; git -C "$d/whole" checkout -q -b side; printf 's\n' > "$d/whole/s.txt"; wf_commit "$d/whole" side; git -C "$d/whole" checkout -q main; G "$d/whole" merge -q --no-ff -m "Merge side" side; base "$d/whole"; wl_whole "$d/whole"
  for m in staged committed crlf; do
    mk "$d/$m"; rec "$d/$m/$TASKS/2026-01-05-alpha.md" 2026-01-05-alpha dev-one "$(R R1 "keep the API")"; wf_commit "$d/$m" record; base "$d/$m"; git -C "$d/$m" checkout -q -b feature/one; wl_changes "$d/$m"
  done
  LC_ALL=C find "$d/crlf/$WIKI" -name '*.md' -type f | while IFS= read -r m; do LC_ALL=C awk '{ printf "%s\r\n", $0 }' "$m" > "$WORK/crlf.x" && cp "$WORK/crlf.x" "$m"; done
  git -C "$d/crlf" config core.safecrlf false; git -C "$d/crlf" config core.autocrlf true; git -C "$d/crlf" add -A
  wf_commit "$d/committed" work
  git -C "$d/staged" add -A; printf -- '- [q](../artifacts/plans/2026-01-09-q.md) - unstaged\n' >> "$d/staged/$WIKI/_INDEX.md"
  { printf 'x\n'; long 2100; } > "$d/staged/$WIKI/untracked page.md"
  case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) ;; *) { printf 'x\n'; long 2100; } > "$d/staged/$WIKI/$(printf 'q"uo\tte\033.md')" ;; esac
  mk "$d/merge"; git -C "$d/merge" checkout -q -b theirs; printf '\n## AD-01: theirs\n' >> "$d/merge/$WIKI/architecture-decisions.md"; long 2100 > "$d/merge/$WIKI/t.md"; wf_commit "$d/merge" theirs
  git -C "$d/merge" checkout -q main; git -C "$d/merge" checkout -q -b feature/one; printf '\n## AD-01: mine\n' >> "$d/merge/$WIKI/architecture-decisions.md"; wf_commit "$d/merge" mine
  G "$d/merge" merge -q theirs > /dev/null 2>&1; edit "$d/merge/$WIKI/architecture-decisions.md" '/^<<<<<<</d; /^=======$/d; /^>>>>>>>/d'; git -C "$d/merge" add -A
  mk "$d/squash"; rec "$d/squash/$TASKS/2026-01-05-alpha.md" 2026-01-05-alpha dev-two "$(R R1 "keep the API")"; wf_commit "$d/squash" record; git -C "$d/squash" checkout -q -b theirs; edit "$d/squash/$TASKS/2026-01-05-alpha.md" '/^- R1 /d'; long 2100 > "$d/squash/$WIKI/t.md"; wf_commit "$d/squash" theirs
  git -C "$d/squash" checkout -q main; G "$d/squash" merge -q --squash theirs > /dev/null 2>&1
  mk "$d/pick"; rec "$d/pick/$TASKS/2026-01-05-alpha.md" 2026-01-05-alpha dev-two "$(R R1 "keep the API")"; wf_commit "$d/pick" record; git -C "$d/pick" checkout -q -b theirs; printf 'theirs\n' > "$d/pick/a.txt"; long 2100 > "$d/pick/$WIKI/t.md"; wf_commit "$d/pick" theirs
  git -C "$d/pick" checkout -q main; printf 'mine\n' > "$d/pick/a.txt"; wf_commit "$d/pick" mine; G "$d/pick" cherry-pick theirs > /dev/null 2>&1; printf 'both\n' > "$d/pick/a.txt"; edit "$d/pick/$TASKS/2026-01-05-alpha.md" '/^- R1 /d'; git -C "$d/pick" add -A
  mkdir -p "$d/nobase/.sumela"; git init -q -b trunk "$d/nobase"; render "$d/nobase"; wf_commit "$d/nobase" init; git -C "$d/nobase" checkout -q -b topic; long 2100 > "$d/nobase/$WIKI/t.md"
  mk "$d/moved"; { printf '# T\n\n'; long 2100; printf '\n'; long 2150; } > "$d/moved/$WIKI/topic.md"; { printf '# U\n\n'; long 2200; } > "$d/moved/$WIKI/other.md"; wf_commit "$d/moved" topic; base "$d/moved"; git -C "$d/moved" checkout -q -b feature/one
  git -C "$d/moved" mv "$WIKI/other.md" "$WIKI/renamed.md"; { printf '# Two\n\n'; long 2150; long 2150; } > "$d/moved/$WIKI/two.md"; { printf '# T\n\n'; long 2100; } > "$d/moved/$WIKI/topic.md"; mkdir -p "$d/moved/kb [a] b/sub"; long 2300 > "$d/moved/kb [a] b/sub/p.md"; printf 'asset\n' > "$d/moved/kb [a] b/a.png"; git -C "$d/moved" add -A
  mkdir -p "$d/orphan/.sumela" "$d/nowiki/.sumela" "$d/plain/.sumela" "$d/sub/pkg"; git init -q -b main "$d/orphan"; render "$d/orphan"; printf 'x\n' > "$d/orphan/$WIKI/topic.md"; git -C "$d/orphan" add -A
  git init -q -b main "$d/nowiki"; render "$d/plain"; printf '[[no]]\n' > "$d/plain/$WIKI/a.md"
  git init -q -b main "$d/sub"; cp -R "$d/clean/docs" "$d/clean/.sumela" "$d/sub/pkg/"; wf_commit "$d/sub" init; git -C "$d/sub" checkout -q -b feature/one; wl_changes "$d/sub/pkg" 2> /dev/null; git -C "$d/sub" add -A
  return 0
}
