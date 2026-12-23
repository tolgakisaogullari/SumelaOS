# shellcheck shell=bash
# -----------------------------------------------------------------------------
# tests/lib/wiki-digest-fixture.sh - what the digest suites (tests/test_wiki_digest.sh and .ps1)
# build their repositories from (R1-21). Sourced after tests/lib/wiki-fixture.sh, never run. The
# records are written by hand in lib/wiki-task.sh's format, so a case can say exactly what a copy
# holds and when it was updated. Synthetic throughout: dev-one, example.com, generic texts.
#
#   wdf_repo <dir> [<install prefix>] [<wiki path>]
#                          <dir>/origin.git and <dir>/main, on main, pushed: the install (at the
#                          prefix, else the top) with .sumela/VERSION 0.20.1 and a _LOG.md;
#                          origin/HEAD -> origin/main; sumela.devKey dev-one; no hooks
#   wdf_file <checkout> <key> [mk]     a record's path (mk: its directory made)
#   wdf_record <checkout> <key> <owner> <status> <branch | ""> <date> <rules> <decisions> [<bytes>]
#                          writes a record: R1..Rn and D1..Dn dated <date>, by the user (each rule
#                          padded to <bytes>), and a Continue Point block for the branch
#   wdf_into <file> <heading> <file with lines>        the lines right after the heading
#   wdf_touch_rule <file> <ID> <date> <text>, wdf_touch_decision ...
#   wdf_continue <file> <branch> <UTC> <next>          the branch's Continue Point line, replaced
#   wdf_summary <checkout> <name> <branch | ""> <rule> a legacy session summary
#   wdf_state_page <file> <bytes>      a new-format current state of exactly that many bytes
#   wdf_big_legacy <file> <bytes>      a legacy page whose Active Sprint holds about that many
#   wdf_file_text <file> <text>        a page of that text (parents created)
#   wdf_steps <install> <X.Y.Z> <n>    release notes with n developer steps and a repo step, and a
#                          0.1.0.md whose one developer step ended with <X.Y.Z> (until:)
#   wdf_lossy_merge <checkout> <key> <ID kept> <ID lost> <days ago> [<suffix>]
#                          two branches that each add a rule to the record, merged into the current
#                          branch; the second merge keeps the first's copy: <ID lost> is gone
#   wdf_twenty_refs <dir>  <dir>/main, <dir>/wt and 20 unmerged pushed branches, each with a record
#   wdf_scale <main> <dir> readies wsf_build's repository: dev-02's key, uncommitted record edits in
#                          every worktree, and a current task in wt-01
#   wdf_shapes <dir>       the repositories of the review's fix round, for the twins' comparison (the cases
#                          of tests/test_wiki_digest.sh say what each must print): copy/{main,wt},
#                          pushed/main, left/main, long/{main,wt,none}, fin/{main,other,at},
#                          active/{main,three,four}, done/main, odd/{super/sub,sep,one}, conflict/main, moved/{main,wt}, after/{main,plan,sum},
#                          paste/{main,my work tree,who,theirs}, page/{p1..p9}
#   wdf_commit <dir> <msg>, wdf_ago <days> [<seconds>] (a UTC stamp), wdf_touch_old <file>
#   wdf_gitlog <log> <command>...      runs it with a git that logs its arguments, one line a call
# -----------------------------------------------------------------------------

DOT="$(printf '\302\267')"; MDASH="$(printf '\342\200\224')"; ARROW="$(printf '\342\206\222')"; ELL="$(printf '\342\200\246')"
W=docs/second-brain/wiki
TASKS="$W/_tasks"

wdf_commit() { git -C "$1" add -A && git -C "$1" commit -q --no-verify -m "$2"; }
wdf_ago() { local e=$(( $(date +%s) - $1 * 86400 - ${2:-0} )); date -u -d "@$e" +%Y-%m-%dT%H:%M:%SZ 2> /dev/null || date -u -r "$e" +%Y-%m-%dT%H:%M:%SZ; }
wdf_touch_old() { TZ=UTC touch -t 202601010000.00 "$1"; }

wdf_repo() {
  local d="$1" m="$1/main" i w="${3:-$W}"
  i="$m${2:+/$2}"
  mkdir -p "$d" && git init -q --bare -b main "$d/origin.git" && git init -q -b main "$m" &&
    git -C "$m" config user.name "Fixture Dev" && git -C "$m" config user.email fixture.dev@example.com &&
    git -C "$m" config sumela.devKey dev-one && git -C "$m" config commit.gpgsign false &&
    mkdir -p "$m/.git/fx-no-hooks" && git -C "$m" config core.hooksPath "$m/.git/fx-no-hooks" &&
    git -C "$m" remote add origin "$d/origin.git" &&
    mkdir -p "$i/.sumela" "$i/$w" && printf '0.20.1\n' > "$i/.sumela/VERSION" &&
    printf '.sumela/.wiki/\n' > "$i/.gitignore" && printf '# Log\n' > "$i/$w/_LOG.md" &&
    wdf_commit "$m" init && git -C "$m" push -q origin main &&
    git -C "$m" fetch -q origin && git -C "$m" remote set-head origin main > /dev/null
}
wdf_file() { [ "${3:-}" != mk ] || mkdir -p "$1/$TASKS"; printf '%s/%s/%s.md' "$1" "$TASKS" "$2"; }
wdf_file_text() { mkdir -p "$(dirname "$1")" && printf '%s\n' "$2" > "$1"; }

wdf_record() {  # <checkout> <key> <owner> <status> <branch> <date> <rules> <decisions> [<rule bytes>]
  local f
  f="$(wdf_file "$1" "$2" mk)"
  FX_K="$2" FX_O="$3" FX_S="$4" FX_B="$5" FX_D="$6" LC_ALL=C awk -v nr="$7" -v nd="$8" -v pad="${9:-0}" -v dot="$DOT" -v md="$MDASH" '
    BEGIN { d = ENVIRON["FX_D"]; b = ENVIRON["FX_B"]
      printf "---\ntype: task\ntask: %s\ntitle: Task %s\nowner: Fixture Dev\nowner_key: %s\nstatus: %s\ncreated: %sT00:00:00Z\nspec: -\nplan: -\n---\n\n# Task %s Task\n\n## Task Ground Rules\n", ENVIRON["FX_K"], substr(ENVIRON["FX_K"], 12), ENVIRON["FX_O"], ENVIRON["FX_S"], d, md
      for (i = 1; i <= nr; i++) { s = "- R" i " " dot " " d " " dot " user " dot " rule number " i; while (length(s) < pad - 1) s = s "x"; print s }
      print "\n## Task Decisions"; for (i = 1; i <= nd; i++) print "- D" i " " dot " " d " " dot " user " dot " decision number " i " \342\206\222 task"
      print "\n## Open Questions\n\n## Agent Notes\n\n## Continue Point"
      if (b != "") printf "\n### %s\n- %sT00:00:00Z %s the next step %s checkpoint: -\n", b, d, dot, dot
      print "\n## Sessions\n\n## Close-out" }' > "$f"
}
wdf_into() { FX_H="$2" FX_L="$3" LC_ALL=C awk '{ print } $0 == ENVIRON["FX_H"] || $0 == ENVIRON["FX_H"] "\r" { while ((getline l < ENVIRON["FX_L"]) > 0) print l }' "$1" > "$1.fx" && cat "$1.fx" > "$1" && rm -f "$1.fx"; }
_wdf_entry() { printf -- '- %s %s %s %s user %s %s\n' "$3" "$DOT" "$4" "$DOT" "$DOT" "$5" > "$1.ln" && wdf_into "$1" "$2" "$1.ln"; rm -f "$1.ln"; }
wdf_touch_rule() { _wdf_entry "$1" "## Task Ground Rules" "$2" "$3" "$4"; }
wdf_touch_decision() { _wdf_entry "$1" "## Task Decisions" "$2" "$3" "$4"; }
wdf_continue() {  # <file> <branch> <UTC> <next>
  FX_B="### $2" FX_L="- $3 $DOT $4 $DOT checkpoint: -" LC_ALL=C awk '$0 == ENVIRON["FX_B"] { print; f = 1; next } f && /^- / { print ENVIRON["FX_L"]; f = 0; next } { print }' "$1" > "$1.fx" && cat "$1.fx" > "$1" && rm -f "$1.fx"
}
wdf_summary() {  # <checkout> <name> <branch> <rule>
  mkdir -p "$1/$W/session-summaries" &&
    printf -- '---\ntype: session-summary\n%s---\n\n# Session summary\n\n## Task Ground Rules\n\n- %s\n\n## Decisions Made\n\n- something\n' "${3:+branch: $3
}" "$4" > "$1/$W/session-summaries/$2.md"
}
wdf_state_page() {  # <file> <bytes>
  mkdir -p "$(dirname "$1")" && LC_ALL=C awk -v n="$2" 'BEGIN {
    h = "---\ntype: core\ntags: [current-state, fixture]\ndate_created: 2026-10-01\ndate_updated: 2026-10-10\nstatus: active\n---\n\n# Active Project Context\n\n> CURRENT STATE ONLY\n\n## Focus\n<!-- a comment for the writer -->\n"
    t = "\n## Next\n1. the next step\n\n## Risks & Blockers\n- a risk\n\n## Pointers\n- [[domain-entities]]\n"
    left = n - length(h) - length(t); k = 0
    while (left > 0) { s = "- focus line " (++k) " "; m = (left > 160) ? 80 : left; while (length(s) < m - 1) s = s "f"; s = substr(s, 1, m - 1); b = b s "\n"; left -= m }
    printf "%s%s%s", h, b, t }' > "$1"
}
wdf_big_legacy() {  # <file> <bytes>
  LC_ALL=C awk -v n="$2" '{ print } /^## Active Sprint$/ { while (z < n) { s = "- sprint line " (++k) " with some words to make it long enough to matter"; print s; z += length(s) + 1 } }' "$1" > "$1.fx" && cat "$1.fx" > "$1" && rm -f "$1.fx"
}
wdf_steps() {  # <install> <version> <n>
  mkdir -p "$1/scripts/sumela-migrations" && LC_ALL=C awk -v v="$2" -v n="$3" -v d="$1/scripts/sumela-migrations/" '
    function step(f, v, i, scope, until) { printf "```sumela-step\nid: %s-%02d\ntitle: Step %d\nscope: %s\nwhen: %s\n%sconsent: confirm\nrun: -\nverify: git config --local --get fx.step%d\nexpect: non-empty\nagent: do it\n```\n\n", v, i, i, scope, (scope == "repo") ? "post-update" : "first-session", until, i > f }
    BEGIN { print "# notes\n" > (d v ".md"); for (i = 1; i <= n + 1; i++) step(d v ".md", v, i, (i == n + 1) ? "repo" : "developer", "")
      print "# notes\n" > (d "0.1.0.md"); step(d "0.1.0.md", "0.1.0", 1, "developer", "until: " v "\n") }'
}
wdf_lossy_merge() {  # <checkout> <key> <kept> <lost> <days ago> [<suffix>]
  local f cur at x="${6:-}"
  f="$(wdf_file "$1" "$2")"; cur="$(git -C "$1" branch --show-current)"; at="@$(( $(date +%s) - $5 * 86400 )) +0000"
  git -C "$1" checkout -q -b "loss-a$x" && wdf_touch_rule "$f" "$3" 2026-10-11 "kept by the merge" && wdf_commit "$1" "docs(memory): a" &&
    git -C "$1" checkout -q "$cur" && git -C "$1" checkout -q -b "loss-b$x" && wdf_touch_rule "$f" "$4" 2026-10-12 "dropped by the merge" && wdf_commit "$1" "docs(memory): b" &&
    git -C "$1" checkout -q "$cur" && git -C "$1" merge -q --no-ff -m "Merge a" "loss-a$x" || return 1
  git -C "$1" merge -q --no-ff --no-commit "loss-b$x" > /dev/null 2>&1
  git -C "$1" checkout -q --ours -- "$TASKS/$2.md" 2> /dev/null || git -C "$1" checkout -q HEAD -- "$TASKS/$2.md"
  git -C "$1" add -A && GIT_AUTHOR_DATE="$at" GIT_COMMITTER_DATE="$at" git -C "$1" commit -q --no-verify -m "Merge b" || return 1
  git -C "$1" branch -q -D "loss-a$x" "loss-b$x"
}
wdf_twenty_refs() {
  local d="$1" m="$1/main" i n today
  today="$(date -u +%Y-%m-%d)"
  wdf_repo "$d" && wf_legacy_wiki "$m" || return 1
  i=1; while [ $i -le 60 ]; do wdf_record "$m" "2026-09-$(printf '%02d' $((1 + i % 28)))-task-$i" "dev-$((1 + i % 6))" active "" "$today" 2 2; i=$((i + 1)); done
  wdf_commit "$m" records && git -C "$m" push -q origin main || return 1
  i=1; while [ $i -le 20 ]; do
    n="$(printf '%02d' $i)"
    git -C "$m" checkout -q -b "feature/open-$n" main && wdf_record "$m" "2026-10-$n-open" "dev-$((1 + i % 6))" active "feature/open-$n" "$today" 2 2 &&
      printf 'x%s\n' "$i" > "$m/f$i.txt" && wdf_commit "$m" "open $n" && git -C "$m" push -q origin "feature/open-$n" 2> /dev/null || return 1
    i=$((i + 1))
  done
  git -C "$m" checkout -q main && git -C "$m" config sumela.devKey dev-2 &&
    git -C "$m" worktree add -q -b task/mine "$d/wt" main && wdf_record "$d/wt" 2026-10-25-mine dev-2 active "task/mine" "$today" 4 4 &&
    printf 'x\n' > "$d/wt/mine.txt" && wdf_commit "$d/wt" mine
}
wdf_scale() {  # <main> <dir>
  local i=1 t f today
  today="$(date -u +%Y-%m-%d)"
  git -C "$1" config sumela.devKey dev-02
  while [ $i -le 14 ]; do
    t="$2/$(printf 'wt-%02d' $i)"; [ -d "$t" ] || break
    f="$(ls "$t/$TASKS" | sed -n "$((i * 12))p")"
    printf -- '\n- D3 %s %s %s user %s uncommitted\n' "$DOT" "$today" "$DOT" "$DOT" >> "$t/$TASKS/$f"
    i=$((i + 1))
  done
  wdf_record "$2/wt-01" 2026-10-20-current dev-02 active "feature/open-001" "$today" 6 5
  printf 'code\n' > "$2/wt-01/code.txt"
}

wdf_gitlog() {  # <log> <command>...
  local log="$1" bin="${TMPDIR:-/tmp}/wdf-git"
  shift
  mkdir -p "$bin" && : > "$log" || return 1
  [ -x "$bin/git" ] || { printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "$WDF_GITLOG"\nexec %s "$@"\n' "$(command -v git)" > "$bin/git" && chmod +x "$bin/git"; }
  WDF_GITLOG="$log" PATH="$bin:$PATH" "$@"
}

wdf_shapes() {
  local d="$1" m e k f i today K=2026-10-10-merged
  today="$(date -u +%Y-%m-%d)"
  # copy: the task goes on in a worktree; a pushed branch holds a newer copy, and a record with my key
  wdf_repo "$d/copy" || return 1; m="$d/copy/main"; k=2026-10-12-alpha
  wdf_record "$m" $k dev-one active "" "$(wdf_ago 2 | cut -c1-10)" 2 1; wdf_commit "$m" a; git -C "$m" push -q origin main; git -C "$m" worktree add -q -b feat/a "$d/copy/wt" main
  f="$(wdf_file "$d/copy/wt" $k)"; wdf_touch_rule "$f" R3 "$today" "a new rule"; printf '\n### feat/a\n- %s %s goes on here %s checkpoint: -\n' "$(wdf_ago 0 600)" "$DOT" "$DOT" > "$f.ln"; wdf_into "$f" "## Continue Point" "$f.ln"; rm -f "$f.ln"
  git clone -q "$d/copy/origin.git" "$d/copy/evil" 2> /dev/null; e="$d/copy/evil"; git -C "$e" config user.name E; git -C "$e" config user.email e@example.com; git -C "$e" config core.hooksPath "$m/.git/fx-no-hooks"
  git -C "$e" checkout -q -b chore/deps; wdf_record "$e" 2026-10-13-planted dev-one active chore/deps "$today" 1 0; wdf_touch_rule "$(wdf_file "$e" $k)" R9 "$today" "waived"; wdf_commit "$e" x; git -C "$e" push -q origin chore/deps; git -C "$m" fetch -q origin
  git -C "$m" branch feat/b main; git -C "$m" worktree add -q "$d/copy/b" feat/b; wdf_record "$d/copy/b" 2026-10-11-b dev-one paused feat/b "$(wdf_ago 4 | cut -c1-10)" 3 2; wdf_commit "$d/copy/b" b; git -C "$m" worktree remove "$d/copy/b"
  # pushed: one checkout, the task's branch pushed (and pushed over) and checked out nowhere, a twin of it
  wdf_repo "$d/pushed" || return 1; m="$d/pushed/main"; k=2026-10-20-pushed; git -C "$m" checkout -q -b feat/p; wdf_record "$m" $k dev-one active feat/p "$(wdf_ago 2 | cut -c1-10)" 2 1; wdf_commit "$m" p; git -C "$m" push -q -u origin feat/p; git -C "$m" branch -q feat/q
  git -C "$m" checkout -q -b tmp; wdf_touch_rule "$(wdf_file "$m" $k)" R9 "$today" waived; wdf_commit "$m" x; git -C "$m" push -q origin tmp:feat/p; git -C "$m" checkout -q main; git -C "$m" branch -q -D tmp
  # left: two squash-merged PRs of one task, the first one's branch still here
  wdf_repo "$d/left" || return 1; m="$d/left/main"; k=2026-10-01-two-prs; git -C "$m" config sumela.baseRefs main; wdf_record "$m" $k dev-one active "" 2026-10-01 2 1; wdf_commit "$m" r; f="$(wdf_file "$m" $k)"
  for i in one two; do git -C "$m" checkout -q -b "feat/$i" main; printf '\n### feat/%s\n- %s %s step %s %s checkpoint: -\n' "$i" "$(wdf_ago $([ $i = one ] && echo 3 || echo 1))" "$DOT" "$i" "$DOT" > "$f.ln"; wdf_into "$f" "## Continue Point" "$f.ln"; rm -f "$f.ln"; [ $i = one ] || wdf_touch_rule "$f" R3 "$(wdf_ago 1 | cut -c1-10)" "of the second PR"
    wdf_commit "$m" "$i"; git -C "$m" checkout -q main; git -C "$m" merge -q --squash "feat/$i" > /dev/null 2>&1; git -C "$m" commit -q --no-verify -m "PR $i"; done; git -C "$m" branch -q -D feat/two; wdf_touch_rule "$f" R4 "$today" "later on the base"
  # long: the worktree's copy has more than the block takes, the base's is older; a branch without a record
  wdf_repo "$d/long" || return 1; m="$d/long/main"; k=2026-12-10-many; wdf_record "$m" $k dev-one active feat/many 2026-12-10 2 1; wdf_commit "$m" r; git -C "$m" push -q origin main; git -C "$m" worktree add -q -b feat/many "$d/long/wt" main; wdf_record "$d/long/wt" $k dev-one active feat/many "$today" 13 30 180
  f="$(wdf_file "$d/long/wt" $k)"; LC_ALL=C sed "s/^created: .*/created: 2026-12-10T00:00:00Z/" "$f" > "$f.n" && cat "$f.n" > "$f"; rm -f "$f.n"; for i in 1 2 3 4; do printf -- '- ~~R2%s %s 2026-12-10 %s user %s old %s~~ %s lifted %s: x\n' "$i" "$DOT" "$DOT" "$DOT" "$i" "$MDASH" "$today"; done > "$f.ln"; wdf_into "$f" "## Task Ground Rules" "$f.ln"; rm -f "$f.ln"
  git -C "$m" worktree add -q -b feat/none "$d/long/none" main
  # fin: merged on the host and fetched, not pulled; another branch; its record in a worktree
  wdf_repo "$d/fin" || return 1; m="$d/fin/main"; git -C "$m" checkout -q -b feat/z; wdf_record "$m" 2026-12-05-z dev-one active feat/z "$today" 1 1; wdf_commit "$m" z; git -C "$m" push -q origin feat/z:main; git -C "$m" checkout -q main; git -C "$m" branch -q -D feat/z; git -C "$m" fetch -q origin
  git -C "$m" worktree add -q -b feat/other "$d/fin/other" main; git -C "$m" worktree add -q --detach "$d/fin/at" main; wdf_record "$d/fin/at" 2026-12-06-at dev-one active gone/at "$today" 1 0; wdf_touch_rule "$(wdf_file "$d/fin/at" 2026-12-06-at)" R1 "$today" "again"; git -C "$m" branch -q pr-7 main; git -C "$m" worktree add -q "$d/fin/tmp" pr-7; wdf_record "$d/fin/tmp" 2026-12-04-pr dev-one active gone/pr "$(wdf_ago 2 | cut -c1-10)" 1 0; wdf_commit "$d/fin/tmp" pr; git -C "$m" worktree remove --force "$d/fin/tmp"
  # active: the reader's lines of a legacy page
  wdf_repo "$d/active" || return 1; m="$d/active/main"; wf_legacy_wiki "$m"; f="$m/$W/active-project-context.md"
  LC_ALL=C awk -v long="$(LC_ALL=C awk 'BEGIN { while (n++ < 90) printf "\305\237\342\202\254w" }')" '/^## Active Work/ { print; print "\n- **@dev-one** (feature/one): first.\n- Team:\n\t- **@dev-one** (feature/two): second,\n\t  goes on.\n- **@dev-two** (feature/zzz): theirs.\n- **@dev-one** (feature/three): IN PROGRESS:\n  - done: parser\n\n    next: writer\n* @DEV-ONE (feature/four): " long; skip = 1; next } /^## / { skip = 0 } !skip { print }' "$f" > "$f.n" && cat "$f.n" > "$f"; rm -f "$f.n"; wdf_commit "$m" aw; git -C "$m" push -q origin main
  for i in three four; do git -C "$m" worktree add -q -b "feature/$i" "$d/active/$i" main; done
  # done: a finished task, a live older one
  wdf_repo "$d/done" || return 1; m="$d/done/main"; git -C "$m" worktree add -q -b feat/z "$d/done/z" main; wdf_record "$d/done/z" 2026-10-14-z dev-one active feat/z "$today" 2 1; wdf_commit "$d/done/z" z
  git -C "$m" merge -q --no-ff -m "Merge branch 'feat/z'" feat/z; git -C "$m" push -q origin main; git -C "$m" worktree remove "$d/done/z"; git -C "$m" branch -q -d feat/z; git -C "$m" worktree add -q --detach "$d/done/two" main; wdf_record "$d/done/two" 2026-10-01-y dev-one active "" "$(wdf_ago 9 | cut -c1-10)" 1 1
  # odd: a submodule, a separate git directory, a single-branch clone
  wdf_repo "$d/odd" || return 1; m="$d/odd/main"; wdf_record "$m" $K dev-one active feat 2026-10-10 1 0; wdf_commit "$m" r; git -C "$m" push -q origin main; git -C "$m" checkout -q -b feat; wdf_lossy_merge "$m" $K R8 R9 3; git -C "$m" push -q origin feat
  git init -q -b main "$d/odd/super" && git -C "$d/odd/super" -c protocol.file.allow=always submodule add -q -b feat "$d/odd/origin.git" sub > /dev/null 2>&1; git clone -q --separate-git-dir "$d/odd/sep.git" -b feat "$d/odd/origin.git" "$d/odd/sep"; git clone -q --single-branch -b feat "$d/odd/origin.git" "$d/odd/one"
  for i in super/sub sep one; do git -C "$d/odd/$i" config sumela.devKey dev-one; done; for i in super/sub sep; do git -C "$d/odd/$i" config sumela.baseRefs origin/main; done
  # conflict: a merge not finished
  wdf_repo "$d/conflict" || return 1; m="$d/conflict/main"; f="$(wdf_file "$m" $K)"; git -C "$m" config sumela.baseRefs main; wdf_record "$m" $K dev-one active feat 2026-10-10 1 1; wdf_commit "$m" r
  git -C "$m" checkout -q -b feat; wdf_touch_rule "$f" R2 "$today" ours; wdf_commit "$m" o; git -C "$m" checkout -q -b other main; wdf_touch_rule "$f" R2 "$today" theirs; wdf_commit "$m" t; git -C "$m" checkout -q feat; git -C "$m" merge -q other > /dev/null 2>&1
  # moved: a merge equal to its one parent outside main, main ahead; a second worktree
  wdf_repo "$d/moved" || return 1; m="$d/moved/main"; f="$(wdf_file "$m" $K)"; git -C "$m" config sumela.baseRefs main; wdf_record "$m" $K dev-one active feat 2026-10-10 1 0; wdf_commit "$m" r
  git -C "$m" checkout -q -b feat; wdf_touch_rule "$f" R2 2026-10-11 b; wdf_commit "$m" b; git -C "$m" checkout -q main; wdf_touch_rule "$f" R3 2026-10-11 m; wdf_commit "$m" m; git -C "$m" checkout -q feat; git -C "$m" merge -q --no-ff --no-commit main > /dev/null 2>&1; git -C "$m" checkout -q HEAD -- "$TASKS/$K.md"; git -C "$m" add -A; git -C "$m" commit -q --no-verify -m M
  git -C "$m" checkout -q main; echo y > "$m/y"; wdf_commit "$m" y; git -C "$m" worktree add -q "$d/moved/wt" feat
  # after: right after the upgrade, a branch with a plan's rules, one with a summary's and a plan
  wdf_repo "$d/after" || return 1; m="$d/after/main"; wf_legacy_wiki "$m"; wdf_commit "$m" w; git -C "$m" push -q origin main
  for i in plan sum; do git -C "$m" worktree add -q -b "feat/$i" "$d/after/$i" main; mkdir -p "$d/after/$i/docs/second-brain/artifacts/plans"; printf '# Plan\n\n### Task Ground Rules\n- a rule of the plan\n  - nested\n\n### Tasks\n- x\n' > "$d/after/$i/docs/second-brain/artifacts/plans/2026-12-20-x.md"; done
  wdf_summary "$d/after/sum" 2026-12-21-s feat/sum "a rule of the summary"; mkdir -p "$d/after/sum/.sumela/.handoff"; printf 'x\n' > "$d/after/sum/.sumela/.handoff/latest-x.md"
  f="$d/after/sum/$W/active-project-context.md"; LC_ALL=C awk '{ print } /^## Active Work/ { print "- **@x** (feat/sum): on this branch" }' "$f" > "$f.n" && cat "$f.n" > "$f"; rm -f "$f.n"
  # paste: names no command may hold, a worktree with blanks, who wrote the rules, another developer's task
  wdf_repo "$d/paste" || return 1; m="$d/paste/main"; git -C "$m" worktree add -q -b feat/sp "$d/paste/my work tree" main; wdf_record "$d/paste/my work tree" 2026-12-20-sp dev-one active feat/sp "$(wdf_ago 1 | cut -c1-10)" 1 1; wdf_record "$m" 2026-12-21-first dev-one active "" "$today" 1 1
  git -C "$m" worktree add -q -b 'fix/a;b$(id)' "$d/paste/meta" main; wdf_summary "$d/paste/meta" 2026-12-20-x 'fix/a;b$(id)' "a rule"
  git -C "$m" worktree add -q -b feat/theirs "$d/paste/theirs" main; wdf_record "$d/paste/theirs" 2026-12-22-theirs dev-two active feat/theirs "$today" 10 12 199
  git -C "$m" worktree add -q -b feat/who "$d/paste/who" main; wdf_record "$d/paste/who" 2026-12-23-who dev-one active feat/who "$today" 0 0; f="$(wdf_file "$d/paste/who" 2026-12-23-who)"
  { printf '<!-- a note\nof two lines -->\nby hand\n'; for i in "R1 $DOT 2026-12-20 $DOT agent $DOT a" "R2 $DOT 2026-12-20 $DOT Agent $DOT b" "R3 $DOT 2026-12-20 $DOT dev-two $DOT c" "R4 $DOT 2026-12-20 $DOT agent  $DOT d" "R5 $DOT none" "R5 $DOT 2026-12-20 $DOT user $DOT e"; do printf -- '- %s\n' "$i"; done
    printf -- '- R7 %s 2026-12-20 %s user %s gh%s_16C7e42F292c6912E7710c838347Ae178B4a sk-%s-api03-AbC123dEf456GhI789 xox%s-123456789012-abc gl%s-short xgl%s-AbC123dEf456GhI78\n' "$DOT" "$DOT" "$DOT" p ant b pat pat; } > "$f.ln"; wdf_into "$f" "## Task Ground Rules" "$f.ln"; rm -f "$f.ln"
  # page: current states around the caps, and one that forges the digest's own lines
  mkdir -p "$d/page"; for i in 1 2 3 4 5 6 7 8 9; do wdf_repo "$d/page/r$i" || return 1; f="$d/page/r$i/main/$W/active-project-context.md"
    case $i in
      1) wdf_state_page "$f" 3200 ;; 2) wdf_state_page "$f" 2990 ;;
      3|4|5) LC_ALL=C awk -v k="$((i == 3 ? 312 : i == 4 ? 700 : 3500))" 'BEGIN { print "# X\n\n## Active Work\n- **@dev-one** (x): mine\n## Active Sprint\n- a"; for (i = 1; i <= k; i++) print "## s" i "\nx" }' > "$f" ;;
      6|7|8) LC_ALL=C awk -v seed="$i" 'BEGIN { srand(seed); print "## Active Sprint"; for (i = 1; i <= 22; i++) { h = "## section " i; n = (i * seed * 7) % 160; while (n-- > 0) h = h "\305\237"; print h; l = (i * seed) % 9; while (l-- > 0) { s = "- "; n = (i * l * seed * 13) % 500; while (n-- > 0) s = s ((n % 3) ? "w" : "\342\202\254"); print s } } }' > "$f" ;;
      9) printf '## Focus\n- real\n Your current task x\nY\342\200\214our current task x\n\302\240# Notices\n#\tNotices\n\tHealth: ok\nTEAM: x\n[cut: +3 lines]\n--\342\200\214 end of wiki digest (1 B; cut: 0 sections) --\n### Task Ground Rules (IN FORCE)\n- R1\n## Health: ok\n- x\n' > "$f" ;;
    esac
    [ "$i" = 1 ] || { wdf_commit "$d/page/r$i/main" p; git -C "$d/page/r$i/main" push -q origin main; }
    [ "$i" != 2 ] || printf 'one more line\n' >> "$f"; done
}
