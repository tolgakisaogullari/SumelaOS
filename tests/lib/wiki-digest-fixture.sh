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
