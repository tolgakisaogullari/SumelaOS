# shellcheck shell=bash
# -----------------------------------------------------------------------------
# tests/lib/wiki-scale-fixture.sh - a repository with the flagship's aggregate shape, for the
# sumela-wiki performance checks [RU-I12] (R1-16; R1-17, R1-21 and R1-22 time against it).
# Sourced, never run. Synthetic throughout: generic task titles, dev-NN@example.com owners.
#
#   wsf_build <dir>
#       Builds, under <dir> (created; it must not exist or be empty):
#         <dir>/origin.git  an empty bare remote (the remote-tracking refs are written directly;
#                           nothing is pushed or fetched)
#         <dir>/main        the install, checked out on main: .sumela/VERSION, the legacy wiki of
#                           tests/lib/wiki-fixture.sh, WSF_RECORDS task records in
#                           wiki/_tasks/, WSF_SUMMARIES session summaries in all (the legacy
#                           wiki's one included), 12 focus files, one per developer, in
#                           wiki/_team/dev-NN/<slug>.md (lib/wiki-team.sh's format and slug), each
#                           for that developer's branch feature/open-NNN and stamped NN days
#                           before the build, so the team view shows them
#         <dir>/wt-NN       WSF_WORKTREES linked worktrees, each on its own unmerged branch
#       History and refs (commit dates relative to the time of the build, so a date cut such as
#       "the last 90 days" always selects the same refs):
#         - develop, the integration base: one merge commit (--no-ff shape) per merged branch,
#           spread over the past year, the newest about five days old;
#         - main, the release base: a merge of develop after every 20th merge into develop;
#         - refs/remotes/origin/feature/done-NNNN: each merged branch's tip (merged into develop);
#         - refs/remotes/origin/feature/open-NNN: WSF_UNMERGED unmerged branches, each cut from
#           develop in the past six months, each changing one task record; the first
#           WSF_WORKTREES also exist as local branches, checked out in the worktrees;
#         - origin/main, origin/develop and origin/HEAD (-> origin/main).
#       The number of merged branches is chosen so that `git for-each-ref` lists WSF_REFS refs
#       in all (default ~1,300). Sets WSF_DIR, WSF_MAIN, WSF_SECONDS (the build time).
#   Counts (environment, before the call): WSF_REFS=1300, WSF_UNMERGED=120, WSF_WORKTREES=14,
#   WSF_RECORDS=500, WSF_SUMMARIES=160. The flagship: about 1,330 remote-tracking refs, 120
#   unmerged branches, 14 checkouts, 500 records, 160 summaries.
#
# Like wf_build, it calls wf_hermetic_git <dir> unless a suite already did.
# Requires git 2.28+ and tests/lib/wiki-fixture.sh beside this file (sourced here).
# -----------------------------------------------------------------------------

# shellcheck source=wiki-fixture.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/wiki-fixture.sh"

# wsf_focus <install> <dev-key> <branch> <line> <epoch>: the focus file `team focus` would write on
# <branch> (lib/wiki-team.sh: THE FOCUS FILE; the slug is the folded name cut at 40 characters, "-",
# and 8 hex digits of sha256("sumela-branch:" + the name))
wsf_focus() {
  local dir="$1/docs/second-brain/wiki/_team/$2" slug h stamp
  slug="$(printf '%s' "$3" | LC_ALL=C tr 'A-Z' 'a-z' | LC_ALL=C sed -e 's/[^a-z0-9][^a-z0-9]*/-/g' -e 's/^-*//' | cut -c1-40 | sed -e 's/-*$//')"
  h="$(printf 'sumela-branch:%s' "$3" | { if command -v sha256sum > /dev/null 2>&1; then sha256sum; else shasum -a 256; fi; } | cut -c1-8)"
  stamp="$(date -u -d "@$5" +%Y-%m-%dT%H:%M:%SZ 2> /dev/null || date -u -r "$5" +%Y-%m-%dT%H:%M:%SZ)"
  [ -n "$slug" ] && [ ${#h} -eq 8 ] && [ -n "$stamp" ] && mkdir -p "$dir" &&
    printf -- '---\ntype: team-member\ndeveloper_key: %s\nbranch: %s\n---\n\n## Focus\n- %s\nupdated: %s\n' "$2" "$3" "$4" "$stamp" > "$dir/$slug-$h.md"
}

wsf_build() {  # <dir>
  local d="$1" m now t0 merged refs_fixed start w
  local refs="${WSF_REFS:-1300}" unmerged="${WSF_UNMERGED:-120}" wts="${WSF_WORKTREES:-14}"
  local records="${WSF_RECORDS:-500}" summaries="${WSF_SUMMARIES:-160}"
  start="$(date +%s)"
  mkdir -p "$d" || { echo "wsf_build: cannot create $d" >&2; return 1; }
  d="$(cd "$d" && pwd -P)" && [ -n "$d" ] || return 1
  [ -z "$(ls -A "$d")" ] || { echo "wsf_build: $d is not empty" >&2; return 1; }
  wf_hermetic_git "$d" || return 1
  [ "$wts" -le "$unmerged" ] || { echo "wsf_build: WSF_WORKTREES ($wts) exceeds WSF_UNMERGED ($unmerged)" >&2; return 1; }
  # Refs listed: heads main, develop and one per worktree; origin/main, origin/develop,
  # origin/HEAD; the unmerged remote refs; the rest are merged branches.
  refs_fixed=$((2 + wts + 3 + unmerged))
  merged=$((refs - refs_fixed))
  [ "$merged" -ge 20 ] || { echo "wsf_build: WSF_REFS ($refs) leaves fewer than 20 merged branches" >&2; return 1; }
  WSF_DIR="$d" WSF_MAIN="$d/main"
  m="$WSF_MAIN"
  now="$(date +%s)"
  t0=$((now - 400 * 86400))
  {
    git init -q --bare -b main "$d/origin.git" &&
      git -C "$d/origin.git" symbolic-ref HEAD refs/heads/main &&
      git init -q -b main "$m" && mkdir -p "$m/.git/fx-no-hooks" &&
      git -C "$m" config core.hooksPath "$m/.git/fx-no-hooks" &&
      git -C "$m" config commit.gpgsign false &&
      git -C "$m" remote add origin "$d/origin.git"
  } || { echo "wsf_build: git init failed" >&2; return 1; }

  # The base tree: the install, the legacy wiki, the records, the summaries, the focus files.
  mkdir -p "$m/.sumela" "$m/docs/second-brain/wiki/_tasks" "$m/docs/second-brain/wiki/_team" \
    "$m/docs/second-brain/wiki/session-summaries" "$m/src" &&
    printf '0.20.0\n' > "$m/.sumela/VERSION" &&
    printf '.sumela/.wiki/\n.sumela/.upgrade/\n.sumela/.handoff/\n' > "$m/.gitignore" &&
    printf 'base\n' > "$m/src/feature.txt" &&
    wf_legacy_wiki "$m" || { echo "wsf_build: writing the base tree failed" >&2; return 1; }
  LC_ALL=C awk -v w="$m/docs/second-brain/wiki" -v nrec="$records" -v nsum="$summaries" '
    BEGIN {
      split("active active active active paused done done done done abandoned", st, " ")
      for (i = 1; i <= nrec; i++) {
        f = sprintf("%s/_tasks/%s.md", w, key(i))
        printf "%s", record(i, "") > f; close(f)
      }
      for (i = 1; i < nsum; i++) {     # the legacy wiki holds one more
        f = sprintf("%s/session-summaries/2026-%02d-%02d-session-%03d.md", w, 1 + (i % 12), 1 + (i % 28), i)
        printf "---\ntype: session-summary\nbranch: feature/open-%03d\ntask: %s\n---\n\n# Session summary %03d\n\n## Task Ground Rules\n\n- R1: keep the change small (session %03d).\n- R2: tests first.\n\n## Decisions\n\n- D1: generic decision %03d.\n", (i % 120) + 1, key(i), i, i, i > f; close(f)
      }
    }
    function key(i) { return sprintf("2026-%02d-%02d-task-%03d", 1 + (i % 12), 1 + (i % 28), i) }
    function record(i, extra,   s) {
      s = sprintf("---\ntype: task\ntask: %s\ntitle: Generic task %03d\nowner: Dev %02d\nowner_key: dev-%02d\nstatus: %s\ncreated: 2026-01-01T10:00:00Z\nspec: -\nplan: -\n---\n\n# Task — Generic task %03d\n\n", key(i), i, 1 + (i % 12), 1 + (i % 12), st[1 + (i % 10)], i)
      s = s "## Task Ground Rules\n\n- R1 · 2026-01-01 · user · never call the network from a reader\n- R2 · 2026-01-02 · user · fold text byte-wise\n\n"
      s = s "## Task Decisions\n\n- D1 · 2026-01-03 · one fold table for both twins\n" extra "\n"
      s = s "## Open Questions\n\n## Agent Notes\n\n## Continue Point\n\n## Sessions\n\n## Close-out\n"
      return s
    }' || { echo "wsf_build: writing the records failed" >&2; return 1; }
  # one focus file per developer, for a branch of theirs (the open branch u is dev 1 + u % 12)
  w=1
  while [ "$w" -le 12 ]; do
    wsf_focus "$m" "$(printf 'dev-%02d' $((1 + w % 12)))" "$(printf 'feature/open-%03d' "$w")" "task $w: in progress" $((now - w * 86400)) ||
      { echo "wsf_build: writing the focus files failed" >&2; return 1; }
    w=$((w + 1))
  done
  {
    git -C "$m" add -A &&
      GIT_AUTHOR_NAME="Dev 01" GIT_AUTHOR_EMAIL="dev-01@example.com" GIT_AUTHOR_DATE="@$t0 +0000" \
      GIT_COMMITTER_NAME="Dev 01" GIT_COMMITTER_EMAIL="dev-01@example.com" GIT_COMMITTER_DATE="@$t0 +0000" \
      git -C "$m" commit -q --no-verify -m "init: install, legacy wiki, records"
  } || { echo "wsf_build: the base commit failed" >&2; return 1; }

  # History and refs, in one fast-import stream.
  LC_ALL=C awk -v base="$(git -C "$m" rev-parse HEAD)" -v merged="$merged" -v unmerged="$unmerged" \
    -v wts="$wts" -v nrec="$records" -v t0="$t0" -v now="$now" '
    function data(s) { printf "data %d\n%s\n", length(s), s }
    function who(i, t) { return sprintf("Dev %02d <dev-%02d@example.com> %d +0000", 1 + (i % 12), 1 + (i % 12), t) }
    function key(i) { return sprintf("2026-%02d-%02d-task-%03d", 1 + (i % 12), 1 + (i % 28), i) }
    function record(i, extra,   s) {
      s = sprintf("---\ntype: task\ntask: %s\ntitle: Generic task %03d\nowner: Dev %02d\nowner_key: dev-%02d\nstatus: %s\ncreated: 2026-01-01T10:00:00Z\nspec: -\nplan: -\n---\n\n# Task — Generic task %03d\n\n", key(i), i, 1 + (i % 12), 1 + (i % 12), st[1 + (i % 10)], i)
      s = s "## Task Ground Rules\n\n- R1 · 2026-01-01 · user · never call the network from a reader\n- R2 · 2026-01-02 · user · fold text byte-wise\n\n"
      s = s "## Task Decisions\n\n- D1 · 2026-01-03 · one fold table for both twins\n" extra "\n"
      s = s "## Open Questions\n\n## Agent Notes\n\n## Continue Point\n\n## Sessions\n\n## Close-out\n"
      return s
    }
    BEGIN {
      split("active active active active paused done done done done abandoned", st, " ")
      span = (now - 5 * 86400) - (t0 + 10 * 86400)
      dev = base; mainp = base; rel = 0
      for (k = 1; k <= merged; k++) {
        t = t0 + 10 * 86400 + int(span * k / merged)
        tm[k] = t
        printf "commit refs/remotes/origin/feature/done-%04d\nmark :%d\ncommitter %s\n", k, 3 * k + 1, who(k, t - 3600)
        data(sprintf("feat: done %04d", k))
        printf "from %s\nM 100644 inline src/feature.txt\n", dev; data(sprintf("done %04d", k)); print ""
        printf "commit refs/heads/develop\nmark :%d\ncommitter %s\n", 3 * k + 2, who(k, t)
        data(sprintf("Merge branch %cfeature/done-%04d%c into develop", 39, k, 39))
        printf "from %s\nmerge :%d\nM 100644 inline src/feature.txt\n", dev, 3 * k + 1; data(sprintf("done %04d", k)); print ""
        dev = ":" (3 * k + 2); devm[k] = dev
        if (k % 20 == 0) {
          printf "commit refs/heads/main\nmark :%d\ncommitter %s\n", 3 * k + 3, who(k, t + 600)
          data(sprintf("Merge branch %cdevelop%c (release %d)", 39, 39, ++rel))
          printf "from %s\nmerge %s\nM 100644 inline src/feature.txt\n", mainp, dev; data(sprintf("done %04d", k)); print ""
          mainp = ":" (3 * k + 3)
        }
      }
      for (u = 1; u <= unmerged; u++) {
        p = int(merged / 2) + int((merged - int(merged / 2) - 1) * (u - 1) / (unmerged > 1 ? unmerged - 1 : 1))
        if (p < 1) p = 1
        r = 1 + ((u * 7) % nrec)
        printf "commit refs/remotes/origin/feature/open-%03d\nmark :%d\ncommitter %s\n", u, 3 * merged + 10 + u, who(u, tm[p] + 7200)
        data(sprintf("task %s: a decision", key(r)))
        printf "from %s\nM 100644 inline docs/second-brain/wiki/_tasks/%s.md\n", devm[p], key(r)
        data(record(r, sprintf("- D2 · 2026-02-01 · decision on open branch %03d\n", u))); print ""
        if (u <= wts) printf "reset refs/heads/feature/open-%03d\nfrom :%d\n\n", u, 3 * merged + 10 + u
      }
      printf "reset refs/heads/main\nfrom %s\n\n", mainp
      printf "reset refs/remotes/origin/main\nfrom %s\n\n", mainp
      printf "reset refs/remotes/origin/develop\nfrom %s\n\n", dev
    }' > "$d/stream" || { echo "wsf_build: writing the fast-import stream failed" >&2; return 1; }
  git -C "$m" fast-import --quiet < "$d/stream" || { echo "wsf_build: git fast-import failed" >&2; return 1; }
  rm -f "$d/stream"
  {
    git -C "$m" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main &&
      git -C "$m" reset -q --hard main
  } || { echo "wsf_build: checking out main failed" >&2; return 1; }
  w=1
  while [ "$w" -le "$wts" ]; do
    git -C "$m" worktree add -q "$d/$(printf 'wt-%02d' "$w")" "$(printf 'feature/open-%03d' "$w")" ||
      { echo "wsf_build: adding worktree $w failed" >&2; return 1; }
    w=$((w + 1))
  done
  WSF_SECONDS=$(( $(date +%s) - start ))
  return 0
}
