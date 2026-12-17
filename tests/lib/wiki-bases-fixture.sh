# shellcheck shell=bash
# -----------------------------------------------------------------------------
# tests/lib/wiki-bases-fixture.sh - repositories for the sumela-wiki bases suites (R1-17).
# Sourced, never run. Synthetic throughout: generic branch names, dev-NN@example.com identities.
# Sources tests/lib/wiki-fixture.sh (wf_hermetic_git, wf_legacy_wiki).
#
#   wbf_gitflow <dir> <back-merge: yes|no>
#       Builds, under <dir> (created; it must not exist or be empty):
#         <dir>/origin.git  an empty bare remote (the remote-tracking refs are written directly)
#         <dir>/main        the install (.sumela/VERSION, the legacy wiki), checked out on main
#       History, one fast-import stream, every commit within the last 70 days, one day apart:
#         - 12 features, each merged into develop (--no-ff shape): refs/remotes/origin/feature/f-NN;
#         - after each of the features 2 to 12, develop merged into main (11 release merges);
#         - with back-merge yes, main merged back into develop after each release (git-flow's
#           "finish"), so develop's first-parent line holds 23 merges and its history holds
#           main's tip; with no, develop holds 12 merges and main's history holds develop's tip;
#         - refs/remotes/origin/feature/open-sync: cut from develop right after the merge of feature 6
#           (10 merges on its line with back-merges, 6 without), one commit,
#           develop merged into it after feature 10, one more commit (unmerged);
#         - refs/remotes/origin/feature/open-plain: one commit on develop's tip (unmerged);
#         - main and develop, local and as origin/main and origin/develop; origin/HEAD -> origin/main.
#       Sets WBF_DIR, WBF_MAIN.
#   wbf_lines <repo> <count> <merges> <days-ago>
#       Adds <count> remote-tracking refs refs/remotes/origin/line/NN to <repo>, each cut from
#       the commit of develop's first-parent line that is <days-ago> days old, each taking
#       <merges> merges (--no-ff shape, a one-commit topic each) dated between 50 and 10 days ago.
#       Merge targets that are no base, for the at-most-10 cut.
#   wbf_trunk <dir> <shape: release|synced>   [R1-17 review]
#       Builds <dir>/origin.git (empty, bare) and <dir>/main (the install, on main) with a trunk:
#       origin/main takes PR merges (--no-ff shape) over the last 80 days; origin/HEAD names it.
#         release  30 merges; refs/remotes/origin/release/2.x cut from main after its 15th merge,
#                  then 12 hotfix merges of its own (a release line busier than nothing, younger
#                  than the trunk: the trunk is proposed first)
#         synced   26 merges; refs/remotes/origin/feature/migration cut after the 2nd, then a
#                  commit of its own and a merge of main into it after every second merge of the
#                  trunk (12 such merges): a long-lived feature kept current, never a base
#       Sets WBF_DIR, WBF_MAIN.
# Requires git 2.28+.
# -----------------------------------------------------------------------------

# shellcheck source=wiki-fixture.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/wiki-fixture.sh"

wbf_gitflow() {  # <dir> <yes|no>
  local d="$1" back="$2" m now t0
  case "$back" in yes|no) ;; *) echo "wbf_gitflow: back-merge must be yes or no" >&2; return 1 ;; esac
  mkdir -p "$d" || { echo "wbf_gitflow: cannot create $d" >&2; return 1; }
  d="$(cd "$d" && pwd -P)" && [ -n "$d" ] || return 1
  [ -z "$(ls -A "$d")" ] || { echo "wbf_gitflow: $d is not empty" >&2; return 1; }
  wf_hermetic_git "$d" || return 1
  WBF_DIR="$d" WBF_MAIN="$d/main"
  m="$WBF_MAIN"
  now="$(date +%s)"
  t0=$((now - 70 * 86400))
  {
    git init -q --bare -b main "$d/origin.git" &&
      git -C "$d/origin.git" symbolic-ref HEAD refs/heads/main &&
      git init -q -b main "$m" && mkdir -p "$m/.git/fx-no-hooks" &&
      git -C "$m" config core.hooksPath "$m/.git/fx-no-hooks" &&
      git -C "$m" config commit.gpgsign false &&
      git -C "$m" remote add origin "$d/origin.git"
  } || { echo "wbf_gitflow: git init failed" >&2; return 1; }
  mkdir -p "$m/.sumela" && printf '0.20.0\n' > "$m/.sumela/VERSION" &&
    printf '.sumela/.wiki/\n.sumela/.upgrade/\n.sumela/.handoff/\n' > "$m/.gitignore" &&
    wf_legacy_wiki "$m" || { echo "wbf_gitflow: writing the base tree failed" >&2; return 1; }
  {
    git -C "$m" add -A &&
      GIT_AUTHOR_NAME="Dev 01" GIT_AUTHOR_EMAIL="dev-01@example.com" GIT_AUTHOR_DATE="@$t0 +0000" \
      GIT_COMMITTER_NAME="Dev 01" GIT_COMMITTER_EMAIL="dev-01@example.com" GIT_COMMITTER_DATE="@$t0 +0000" \
      git -C "$m" commit -q --no-verify -m "init: install and legacy wiki" &&
      git -C "$m" branch develop
  } || { echo "wbf_gitflow: the base commit failed" >&2; return 1; }
  LC_ALL=C awk -v base="$(git -C "$m" rev-parse HEAD)" -v t0="$t0" -v back="$back" '
    function data(s) { printf "data %d\n%s\n", length(s), s }
    function commit(ref, msg, from, merge, path, text) {
      t += 86400; mk++
      printf "commit %s\nmark :%d\ncommitter Dev %02d <dev-%02d@example.com> %d +0000\n", ref, mk, 1 + (mk % 12), 1 + (mk % 12), t
      data(msg); printf "from %s\n", from
      if (merge != "") printf "merge %s\n", merge
      printf "M 100644 inline %s\n", path; data(text); print ""
      return ":" mk
    }
    BEGIN {
      t = t0; mk = 0; dev = base; mainp = base
      for (i = 1; i <= 12; i++) {
        f = commit(sprintf("refs/remotes/origin/feature/f-%02d", i), sprintf("feat: f-%02d", i), dev, "", sprintf("src/f-%02d.txt", i), sprintf("feature %02d", i))
        dev = commit("refs/heads/develop", sprintf("Merge branch %cfeature/f-%02d%c into develop", 39, i, 39), dev, f, sprintf("src/f-%02d.txt", i), sprintf("feature %02d", i))
        if (i == 6) cut = dev
        if (i == 7) os = commit("refs/remotes/origin/feature/open-sync", "feat: open sync, part one", cut, "", "src/open-sync.txt", "one")
        if (i == 10) {
          os = commit("refs/remotes/origin/feature/open-sync", "Merge branch \047develop\047 into feature/open-sync", os, dev, "src/open-sync.txt", "one, synced")
          os = commit("refs/remotes/origin/feature/open-sync", "feat: open sync, part two", os, "", "src/open-sync.txt", "two")
        }
        if (i >= 2) {
          mainp = commit("refs/heads/main", "Merge branch \047develop\047 into main", mainp, dev, "src/release.txt", sprintf("release %02d", i))
          if (back == "yes") dev = commit("refs/heads/develop", "Merge branch \047main\047 into develop", dev, mainp, "src/release.txt", sprintf("release %02d", i))
        }
      }
      commit("refs/remotes/origin/feature/open-plain", "feat: open plain", dev, "", "src/open-plain.txt", "plain")
      printf "reset refs/remotes/origin/main\nfrom %s\n\n", mainp
      printf "reset refs/remotes/origin/develop\nfrom %s\n\n", dev
    }' > "$d/stream" || { echo "wbf_gitflow: writing the fast-import stream failed" >&2; return 1; }
  git -C "$m" fast-import --quiet < "$d/stream" || { echo "wbf_gitflow: git fast-import failed" >&2; return 1; }
  rm -f "$d/stream"
  {
    git -C "$m" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main &&
      git -C "$m" reset -q --hard main
  } || { echo "wbf_gitflow: checking out main failed" >&2; return 1; }
  return 0
}

wbf_lines() {  # <repo> <count> <merges> <days-ago>
  local r="$1" count="$2" merges="$3" ago="$4" cut now
  now="$(date +%s)"
  cut="$(git -C "$r" rev-list --first-parent -1 --before="$((now - ago * 86400))" refs/remotes/origin/develop)" && [ -n "$cut" ] ||
    { echo "wbf_lines: develop has no commit $ago days old" >&2; return 1; }
  LC_ALL=C awk -v cut="$cut" -v count="$count" -v merges="$merges" -v now="$now" '
    function data(s) { printf "data %d\n%s\n", length(s), s }
    BEGIN {
      mk = 0
      for (l = 1; l <= count; l++) {
        tip = cut
        for (j = 1; j <= merges; j++) {
          t = now - 50 * 86400 + int(40 * 86400 * j / (merges + 1)) + l * 60
          mk++
          printf "commit refs/sumela-fixture/topic\nmark :%d\ncommitter Dev %02d <dev-%02d@example.com> %d +0000\n", mk, 1 + (l % 12), 1 + (l % 12), t - 600
          data(sprintf("fix: line %02d topic %02d", l, j)); printf "from %s\n", tip
          printf "M 100644 inline src/line-%02d.txt\n", l; data(sprintf("line %02d topic %02d", l, j)); print ""
          topic = ":" mk; mk++
          printf "commit refs/remotes/origin/line/%02d\nmark :%d\ncommitter Dev %02d <dev-%02d@example.com> %d +0000\n", l, mk, 1 + (l % 12), 1 + (l % 12), t
          data(sprintf("Merge branch %cfix-%02d-%02d%c into line/%02d", 39, l, j, 39, l)); printf "from %s\nmerge %s\n", tip, topic
          printf "M 100644 inline src/line-%02d.txt\n", l; data(sprintf("line %02d topic %02d", l, j)); print ""
          tip = ":" mk
        }
      }
    }' > "$r/.git/wbf-stream" || { echo "wbf_lines: writing the stream failed" >&2; return 1; }
  git -C "$r" fast-import --quiet < "$r/.git/wbf-stream" || { echo "wbf_lines: git fast-import failed" >&2; return 1; }
  rm -f "$r/.git/wbf-stream"
  git -C "$r" update-ref -d refs/sumela-fixture/topic || { echo "wbf_lines: removing the topic ref failed" >&2; return 1; }
}

wbf_trunk() {  # <dir> <release|synced>
  local d="$1" shape="$2" m now t0
  case "$shape" in release|synced) ;; *) echo "wbf_trunk: the shape must be release or synced" >&2; return 1 ;; esac
  mkdir -p "$d" || { echo "wbf_trunk: cannot create $d" >&2; return 1; }
  d="$(cd "$d" && pwd -P)" && [ -n "$d" ] || return 1
  [ -z "$(ls -A "$d")" ] || { echo "wbf_trunk: $d is not empty" >&2; return 1; }
  wf_hermetic_git "$d" || return 1
  WBF_DIR="$d" WBF_MAIN="$d/main"
  m="$WBF_MAIN"
  now="$(date +%s)"
  t0=$((now - 85 * 86400))
  {
    git init -q --bare -b main "$d/origin.git" &&
      git init -q -b main "$m" && mkdir -p "$m/.git/fx-no-hooks" &&
      git -C "$m" config core.hooksPath "$m/.git/fx-no-hooks" &&
      git -C "$m" config commit.gpgsign false &&
      git -C "$m" remote add origin "$d/origin.git" &&
      mkdir -p "$m/.sumela" && printf '0.20.0\n' > "$m/.sumela/VERSION" &&
      printf '.sumela/.wiki/\n' > "$m/.gitignore" && git -C "$m" add -A &&
      GIT_AUTHOR_NAME="Dev 01" GIT_AUTHOR_EMAIL="dev-01@example.com" GIT_AUTHOR_DATE="@$t0 +0000" \
      GIT_COMMITTER_NAME="Dev 01" GIT_COMMITTER_EMAIL="dev-01@example.com" GIT_COMMITTER_DATE="@$t0 +0000" \
      git -C "$m" commit -q --no-verify -m "init: install"
  } || { echo "wbf_trunk: git init failed" >&2; return 1; }
  LC_ALL=C awk -v base="$(git -C "$m" rev-parse HEAD)" -v now="$now" -v shape="$shape" '
    function data(s) { printf "data %d\n%s\n", length(s), s }
    function c(ref, from, merge, t, msg) {
      mk++; printf "commit %s\nmark :%d\ncommitter Dev %02d <dev-%02d@example.com> %d +0000\n", ref, mk, 1 + (mk % 12), 1 + (mk % 12), t
      data(msg); printf "from %s\n", from; if (merge != "") printf "merge %s\n", merge
      printf "M 100644 inline src/f%d.txt\n", mk; data("x"); print ""; return ":" mk
    }
    BEGIN {
      m = base
      if (shape == "release") {
        for (i = 1; i <= 30; i++) {
          t = now - (78 - 2.5 * i) * 86400; tp = c("refs/sumela-fixture/topic", m, "", t - 100, "topic")
          m = c("refs/heads/main", m, tp, t, "Merge pull request #" i); if (i == 15) rel = m
        }
        r = rel
        for (j = 1; j <= 12; j++) {
          t = now - (38 - 3 * j) * 86400; tp = c("refs/sumela-fixture/topic", r, "", t - 100, "hotfix")
          r = c("refs/remotes/origin/release/2.x", r, tp, t, "Merge pull request #h" j)
        }
      } else {
        for (i = 1; i <= 26; i++) {
          t = now - (82 - 3 * i) * 86400; tp = c("refs/sumela-fixture/topic", m, "", t - 100, "topic")
          m = c("refs/heads/main", m, tp, t, "Merge pull request #" i)
          if (i == 2) f = c("refs/remotes/origin/feature/migration", m, "", t + 50, "start the migration")
          if (i > 2 && i % 2 == 0) {
            f = c("refs/remotes/origin/feature/migration", f, "", t + 60, "more of the migration")
            f = c("refs/remotes/origin/feature/migration", f, m, t + 70, "Merge branch \047main\047 into feature/migration")
          }
        }
      }
      printf "reset refs/remotes/origin/main\nfrom %s\n\n", m
    }' > "$d/stream" || { echo "wbf_trunk: writing the fast-import stream failed" >&2; return 1; }
  git -C "$m" fast-import --quiet < "$d/stream" || { echo "wbf_trunk: git fast-import failed" >&2; return 1; }
  rm -f "$d/stream"
  {
    git -C "$m" update-ref -d refs/sumela-fixture/topic &&
      git -C "$m" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main &&
      git -C "$m" reset -q --hard main
  } || { echo "wbf_trunk: checking out main failed" >&2; return 1; }
  return 0
}
