# shellcheck shell=bash
# -----------------------------------------------------------------------------
# tests/lib/wiki-fixture.sh - a small repository with a legacy (v0.19-shaped) wiki for the
# sumela-wiki suites (R1-16; the R1-17 onward suites reuse it). Sourced, never run. Everything
# is synthetic: generic names, example.com identities, Latin text with o-umlaut, s-cedilla,
# g-breve, dotless i and dotted capital I, plus "cafe"/"Munchen" spelled with their accents.
#
#   wf_build <dir>
#       Builds, under <dir> (created; it must not exist or be empty):
#         <dir>/origin.git  a bare remote; its HEAD and origin/HEAD name main
#         <dir>/main        its clone, the install: .sumela/VERSION (0.20.0), a .gitignore with
#                           the runtime entries, the legacy wiki (wf_legacy_wiki) and artifacts.
#                           Checked out on main. Branches:
#           main                  the first base (2 commits)
#           develop               the second base: cut from main, then two merges (--no-ff) of
#                                 feature branches, so its first-parent history has merges
#           feature/alpha-search  merged into develop; pushed
#           feature/delta-cache   merged into develop; pushed
#           feature/beta-export   unmerged, cut from develop; pushed
#           fix/gamma-timeout     unmerged, cut from main; local only
#         <dir>/wt-beta     a linked worktree on feature/beta-export
#         <dir>/wt-gamma    a linked worktree on fix/gamma-timeout
#       Sets WF_DIR, WF_ORIGIN, WF_MAIN, WF_WT_BETA, WF_WT_GAMMA. Author and committer dates
#       start at WF_T0 and advance one day per commit (WF_TICK, reset by every build), so every
#       ordering is deterministic. WF_T0 is 20 days before the build, so the history falls inside
#       the 30- and 90-day windows the subcommands use; set WF_EPOCH (seconds since 1970) before
#       the call to pin it instead. Calls wf_hermetic_git <dir> unless a suite already did.
#       Returns non-zero, saying why, when a step fails.
#   wf_legacy_wiki <install>
#       Writes the legacy wiki and its artifacts into <install> (no commit):
#         docs/second-brain/wiki/: _INDEX.md (curated lines and per-artifact links),
#           active-project-context.md (the eight v0.19 sections, with Active Work bullets),
#           _SEARCH_INDEX.md, _LOG.md, architecture-decisions.md (AD-01 accepted, AD-02
#           superseded by AD-03, AD-03 accepted, AD-04 without a Status line),
#           tech-debt-and-known-issues.md (TD-01, TD-02), session-summaries/ (one summary with
#           "## Task Ground Rules" and a branch: line)
#         docs/second-brain/artifacts/: specs/ and plans/, dated file names
#   wf_install_tool <install>
#       Copies this repository's sumela-wiki tool (.sumela/skills/using-second-brain/scripts/)
#       and the files it reads from its own install (scripts/lib/sumela-state.sh and .ps1,
#       scripts/lib/sumela-context-budgets.tsv) into <install>. No commit.
#   wf_git <dir> <args>...   git -C <dir> with the fixture identity and dates (WF_TICK advances
#                            the date by a day on every commit made through wf_commit)
#   wf_commit <dir> <message>   commits every change in <dir> at the next date
#   wf_hermetic_git <dir>
#       Points GIT_CONFIG_GLOBAL (exported) at <dir>/gitconfig, which holds only the caller's
#       global core.autocrlf, when it has one, and names an empty <dir>/git-empty as
#       core.attributesFile and core.excludesFile (git reads ~/.config/git/attributes and
#       .../ignore otherwise, GIT_CONFIG_GLOBAL or not). A suite calls it once, before its first git
#       call; the builders call it themselves when no suite did (WF_GITCONFIG set means done).
#
# The suites' repositories never read the machine's system git config, nor the developer's
# global one beyond core.autocrlf: a global core.hooksPath, core.excludesFile, init template or
# signing setting cannot reach them. core.autocrlf is kept on purpose: the CI job sets
# core.autocrlf=true globally for the CRLF run, and the linked worktrees are then checked out
# with CRLF line ends, as on Windows. Every repository also points core.hooksPath at an empty
# directory.
# Requires git 2.28+ (init -b).
# -----------------------------------------------------------------------------

WF_REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export GIT_CONFIG_NOSYSTEM=1
WF_TICK=0
WF_T0=""

wf_date() { printf '@%s +0000' $((WF_T0 + WF_TICK * 86400)); }

wf_hermetic_git() {  # <dir>
  local ac f="$1/gitconfig" empty="$1/git-empty"
  [ -n "${WF_GITCONFIG:-}" ] && return 0
  ac="$(git config --global --get core.autocrlf)" || ac=""     # exit 1 and no output: not set
  mkdir -p "$1" && : > "$f" && : > "$empty" || { echo "wf_hermetic_git: cannot write $f" >&2; return 1; }
  # git reads $XDG_CONFIG_HOME/git/attributes and .../ignore (else ~/.config/git/...) even with
  # GIT_CONFIG_GLOBAL set: name empty files instead.
  git config --file "$f" core.attributesFile "$empty" && git config --file "$f" core.excludesFile "$empty" || return 1
  if [ -n "$ac" ]; then git config --file "$f" core.autocrlf "$ac" || return 1; fi
  export GIT_CONFIG_GLOBAL="$f"
  WF_GITCONFIG="$f"
}

wf_git() {
  local d="$1"; shift
  GIT_AUTHOR_NAME="Fixture Dev" GIT_AUTHOR_EMAIL="fixture.dev@example.com" \
  GIT_COMMITTER_NAME="Fixture Dev" GIT_COMMITTER_EMAIL="fixture.dev@example.com" \
  GIT_AUTHOR_DATE="$(wf_date)" GIT_COMMITTER_DATE="$(wf_date)" git -C "$d" "$@"
}

wf_commit() {  # <dir> <message>
  WF_TICK=$((WF_TICK + 1))
  wf_git "$1" add -A && wf_git "$1" commit -q --no-verify -m "$2"
}

wf_write() {  # <file> <text>: the text and a final LF, parents created
  mkdir -p "$(dirname "$1")" && printf '%s\n' "$2" > "$1"
}

wf_legacy_wiki() {
  local w="$1/docs/second-brain/wiki" a="$1/docs/second-brain/artifacts"
  wf_write "$w/_INDEX.md" '# Wiki Index — fixture

> **Schema reference:** See `[[_SCHEMA]]` before any wiki write.

## Core Pages
[[active-project-context]] - Current sprint, next steps, open tech-debt. Slim snapshot (read every session).

## Decision Records
- [[architecture-decisions]] — the standing AD record.
- [[tech-debt-and-known-issues]] — known issues, TD-NN entries.

## Plans & Specs (Immutable Artifacts)

### Active
- [2026-01-04-alpha-search-design](../artifacts/specs/2026-01-04-alpha-search-design.md) — Alpha search: folded terms, so cafe finds café and munchen finds München.
- [2026-01-05-alpha-search-plan](../artifacts/plans/2026-01-05-alpha-search-plan.md) — Alpha search implementation plan.

### Recently Completed
- [2026-01-02-cache-layer-design](../artifacts/specs/2026-01-02-cache-layer-design.md) — Önbellek katmanı: the cache layer design.

## Session Summaries
- [[session-summaries/2026-01-06-alpha-search]] — alpha search session; ground rules recorded.'
  wf_write "$w/active-project-context.md" '---
type: core
tags: [active-context, sprint, fixture]
date_created: 2026-01-01
date_updated: 2026-01-06
status: active
---

# Active Project Context — fixture

> **This file is read at the start of every session.**

---

## Active Sprint

Sprint 3: alpha search and the export flow (İçerik dışa aktarma). Goal: folded search over the wiki.

---

## Active Work (Per Developer)

- **@dev-one** (feature/alpha-search): folded search terms — done, in review.
- **@dev-two** (feature/beta-export): export flow, şema checks — in progress.
- **@dev-three** (fix/gamma-timeout): ağ zaman aşımı (network timeout) retry — blocked on AD-03.

---

## Latest Maintenance

Lint run on 2026-01-05: two orphan pages fixed.

---

## Last Completed Sprint

Sprint 2: the cache layer (Önbellek katmanı).

---

## Infrastructure Updates

CI runs the fixture suites on three platforms.

---

## Next Steps

1. Ship alpha search.
2. Start the beta export review.

---

## Open Tech Debt

- TD-01: the retry budget is not configurable.

---

## References

- **Architecture decisions:** [[architecture-decisions]]
- **Tech debt:** [[tech-debt-and-known-issues]]'
  wf_write "$w/_SEARCH_INDEX.md" '# Wiki Search Index

| Page | Type | Tags | Key Terms | Summary |
|---|---|---|---|---|
| [[active-project-context]] | core | active-context, sprint | current-state, next-steps | Active sprint snapshot |
| [[architecture-decisions]] | decision | architecture, decisions | AD-01, AD-02, AD-03, AD-04, gateway, café | Standing architecture decision record |
| [[tech-debt-and-known-issues]] | concept | tech-debt | TD-01, TD-02, retry, München | Known issues |'
  wf_write "$w/_LOG.md" '# Activity Log

## [2026-01-01] migration | Initial second brain adoption

- Second brain template adopted for fixture.

## [2026-01-03] decision | AD-03 replaces AD-02

- Affected wiki pages: [[architecture-decisions]]

## [2026-01-06] code-commit | alpha search

- Folded search terms; İçerik and şema spelled with their letters.'
  wf_write "$w/architecture-decisions.md" '---
type: decision
tags: [architecture, decisions, fixture]
date_created: 2026-01-01
date_updated: 2026-01-03
---

# Architecture Decisions — fixture

---

## Decisions

## AD-01: All external calls go through the gateway

**Status:** accepted
**Date:** 2026-01-01
**Superseded by:** —

**Decision:** Every outbound call goes through the gateway module.

## AD-02: Retries live in each client

**Status:** superseded
**Date:** 2026-01-02
**Superseded by:** AD-03

**Decision:** Each client retries on its own.

## AD-03: Retries live in the gateway

**Status:** accepted
**Date:** 2026-01-03
**Superseded by:** —

**Decision:** The gateway owns the retry budget (ağ zaman aşımı).

## AD-04: Text is stored as UTF-8

**Date:** 2025-12-20

**Decision:** Every stored text is UTF-8; names such as Öztürk and İnci round-trip.'
  wf_write "$w/tech-debt-and-known-issues.md" '---
type: concept
tags: [tech-debt]
date_created: 2026-01-01
date_updated: 2026-01-03
---

# Tech Debt and Known Issues — fixture

## TD-01: The retry budget is not configurable

**Status:** open

## TD-02: Café menu export drops München entries

**Status:** open'
  wf_write "$w/session-summaries/2026-01-06-alpha-search.md" '---
type: session-summary
date: 2026-01-06
branch: feature/alpha-search
---

# Session summary — alpha search

## Task Ground Rules

- R1: never call the network from a reader.
- R2: fold text byte-wise; a Turkish locale must not change İ or ı.

## Decisions

- D1: one fold table, shared by both twins.'
  wf_write "$a/specs/2026-01-02-cache-layer-design.md" '# Cache layer design (Önbellek katmanı)

A read-through cache in front of the gateway.'
  wf_write "$a/specs/2026-01-04-alpha-search-design.md" '# Alpha search design

Folded, IDF-weighted search: cafe finds café, munchen finds München.'
  wf_write "$a/plans/2026-01-05-alpha-search-plan.md" '# Alpha search implementation plan

Task 1: the fold table. Task 2: the scorer.'
}

wf_install_tool() {  # <install>
  local i="$1" src="$WF_REPO_ROOT/.sumela/skills/using-second-brain/scripts" dst
  dst="$i/.sumela/skills/using-second-brain/scripts"
  mkdir -p "$dst" "$i/scripts/lib" &&
    cp -R "$src/." "$dst/" &&
    cp "$WF_REPO_ROOT/scripts/lib/sumela-state.sh" "$WF_REPO_ROOT/scripts/lib/sumela-state.ps1" \
       "$WF_REPO_ROOT/scripts/lib/sumela-context-budgets.tsv" "$i/scripts/lib/" ||
    { echo "wf_install_tool: copying the tool into $i failed" >&2; return 1; }
}

wf_build() {  # <dir>
  local d="$1" m
  mkdir -p "$d" || { echo "wf_build: cannot create $d" >&2; return 1; }
  d="$(cd "$d" && pwd -P)" && [ -n "$d" ] || return 1
  [ -z "$(ls -A "$d")" ] || { echo "wf_build: $d is not empty" >&2; return 1; }
  WF_DIR="$d" WF_ORIGIN="$d/origin.git" WF_MAIN="$d/main" WF_WT_BETA="$d/wt-beta" WF_WT_GAMMA="$d/wt-gamma"
  wf_hermetic_git "$d" || return 1
  WF_TICK=0 WF_T0="${WF_EPOCH:-$(( $(date +%s) - 20 * 86400 ))}"
  m="$WF_MAIN"
  {
    git init -q --bare -b main "$WF_ORIGIN" &&
      git init -q -b main "$m" && mkdir -p "$m/.git/fx-no-hooks" &&
      git -C "$m" config core.hooksPath "$m/.git/fx-no-hooks" &&
      git -C "$m" config commit.gpgsign false &&
      git -C "$m" remote add origin "$WF_ORIGIN"
  } || { echo "wf_build: git init failed" >&2; return 1; }
  mkdir -p "$m/.sumela" && printf '0.20.0\n' > "$m/.sumela/VERSION" &&
    printf '.sumela/.wiki/\n.sumela/.upgrade/\n.sumela/.handoff/\n' > "$m/.gitignore" &&
    wf_legacy_wiki "$m" && wf_commit "$m" "init: install and legacy wiki" || { echo "wf_build: the first commit failed" >&2; return 1; }
  wf_write "$m/docs/second-brain/wiki/notes-öğrenim.md" '# Öğrenim notları (learning notes)' &&
    wf_commit "$m" "docs: a page with a non-ASCII name" || { echo "wf_build: the second commit failed" >&2; return 1; }
  {
    wf_git "$m" checkout -q -b develop &&
      wf_git "$m" checkout -q -b feature/alpha-search &&
      wf_write "$m/src/alpha.txt" 'alpha search' && wf_commit "$m" "feat: alpha search" &&
      wf_git "$m" checkout -q develop && WF_TICK=$((WF_TICK + 1)) &&
      wf_git "$m" merge -q --no-ff --no-verify -m "Merge branch 'feature/alpha-search' into develop" feature/alpha-search &&
      wf_git "$m" checkout -q -b feature/delta-cache &&
      wf_write "$m/src/delta.txt" 'delta cache' && wf_commit "$m" "feat: delta cache" &&
      wf_git "$m" checkout -q develop && WF_TICK=$((WF_TICK + 1)) &&
      wf_git "$m" merge -q --no-ff --no-verify -m "Merge branch 'feature/delta-cache' into develop" feature/delta-cache &&
      wf_git "$m" checkout -q -b feature/beta-export &&
      wf_write "$m/docs/second-brain/artifacts/specs/2026-01-10-beta-export-design.md" '# Beta export design (İçerik dışa aktarma)

Exports keep ş, ğ and ı as they are.' &&
      wf_commit "$m" "docs: beta export design" &&
      wf_git "$m" checkout -q main &&
      wf_git "$m" checkout -q -b fix/gamma-timeout &&
      wf_write "$m/src/gamma.txt" 'gamma timeout (ağ zaman aşımı)' && wf_commit "$m" "fix: gamma timeout" &&
      wf_git "$m" checkout -q main
  } || { echo "wf_build: building the branches failed" >&2; return 1; }
  {
    wf_git "$m" push -q origin main develop feature/alpha-search feature/delta-cache feature/beta-export &&
      git -C "$WF_ORIGIN" symbolic-ref HEAD refs/heads/main &&
      wf_git "$m" fetch -q origin &&
      wf_git "$m" remote set-head origin main >/dev/null
  } || { echo "wf_build: pushing to the bare remote failed" >&2; return 1; }
  {
    wf_git "$m" worktree add -q "$WF_WT_BETA" feature/beta-export &&
      wf_git "$m" worktree add -q "$WF_WT_GAMMA" fix/gamma-timeout
  } || { echo "wf_build: adding the worktrees failed" >&2; return 1; }
  return 0
}
