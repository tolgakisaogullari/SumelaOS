# shellcheck shell=bash
# -----------------------------------------------------------------------------
# tests/lib/wiki-lookup-fixture.sh - pages for the sumela-wiki lookup suites (R1-18): catalog,
# search and entry. Sourced, never run. Synthetic throughout: generic titles, example.com
# identities, Latin text with o-umlaut, s-cedilla, g-breve, dotless i and dotted capital I.
# Sources tests/lib/wiki-fixture.sh (wf_write, wf_commit).
#
#   wlf_extend <install>
#       Adds to a wf_build install (its main checkout) and commits on its current branch:
#         wiki/_tasks/2026-01-07-export-queue.md   an active task record (R1-19's format) whose
#               Task Decisions hold a struck D1 and a D2 about acking "idempotently", and whose
#               Agent Notes name a "kuyruk" label (found by search --deep only)
#         wiki/_tasks/2026-01-03-cache-warmup.md   a done record, one decision
#         wiki/archive/2025-sprint-history.md      the only page that names "zeppelin"
#         wiki/risk-register.md                    a table register: RISK-01 open, RISK-02
#               mitigated, **RISK-03** closed, under a | ID | Risk | Status | Owner | header
#         wiki/tech-debt-and-known-issues.md       gains a second TD-02 (a duplicate ID), TD-03
#               without a Status line and TD-04 resolved
#         wiki/insights/2026-01-0N-*.md            IDF pages: "ledger" in four headings,
#               "quasar" in two (and in the body of 2026-01-05-ledger-sync), both in the
#               heading of 2026-01-04-ledger-quasar
#         wiki/session-summaries/beta-kickoff.md   dated by its session_date only (2026-01-08)
#       Then, untracked: .sumela/reviews/2026-01-09T10-00-00Z-feature-beta-export.md (a review
#       report, dated by its name).
#   wlf_many_specs <install> <count> [<group>]
#       Writes <count> specs into docs/second-brain/artifacts/specs/ (no commit), each with an H1
#       of about 110 bytes; dates descend one day every 3 specs from 2026-12-31. With <group>, the
#       newest <group> specs share the date 2027-01-01 (one date larger than a page).
#   wlf_big_register <file> <min-bytes>
#       Writes a TD register of at least <min-bytes> bytes to <file>: frontmatter, an H1, then
#       "## TD-NNNN: <title>" entries (four digits) with a Status line (every 7th entry has none,
#       every 5th is resolved) and a body paragraph. Entry TD-1500 alone names "needlework".
#       Prints the number of entries.
#   wlf_review_pages <wiki directory>
#       Writes the R1-18 review's shapes (no commit), each page named review-*.md:
#         review-ad.md        entries after a line holding "<!--" mid-line (C1); headings with
#               markup, struck, indented and setext (C2, M12); AD-12.1 under AD-12 (M6); Status
#               after a paragraph, after **Date:**, after a sub-heading (I1); partly superseded
#               or done statuses (I2)
#         review-bullets.md   a bullet register: "- **TD-01** — <title>", an indented Status
#         review-table.md     a summary table above heading entries (I4), escaped pipes (I5), a
#               table whose ID sits under an "ID" header that is not the first column
#         review-unfm.md      frontmatter never closed (I6)
#         review-uncom.md     an HTML comment opened at a line start and never closed (C1)
#         review-punct.md     words next to curly quotes, an em dash, a no-break space and
#               guillemets (I3)
#         review-nfd.md       "Mu" + U+0308 + "nchen", decomposed (M2)
#         review-prose.md, review-rfc.md   no entry, no placeholder, only ID-shaped prose
#               ("UTF-8", "ISO-8601", "RFC-2119") (review 2, N1)
#         review-rule.md      Status lines and a last paragraph right above "---" separators (N2)
#         review-list.md      list items: a nested ID item, a "*" item, an ordered item, a link
#               around the ID, a task-list item, Status lines at two depths (N6)
# -----------------------------------------------------------------------------

# shellcheck source=wiki-fixture.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/wiki-fixture.sh"

wlf_extend() {  # <install>
  local m="$1" w="$1/docs/second-brain/wiki"
  wf_write "$w/_tasks/2026-01-07-export-queue.md" '---
type: task
task: 2026-01-07-export-queue
title: Export queue for the beta flow
owner: Fixture Dev
owner_key: dev-one
status: active
created: 2026-01-07T09:00:00Z
spec: -
plan: -
---

# Task — Export queue for the beta flow

## Task Ground Rules

- R1 · 2026-01-07 · user · never write to the shared bucket — use the staging prefix instead

## Task Decisions

- ~~D1 · 2026-01-07 · agent · poll the queue every second — simple → task~~ — superseded by D2 (2026-01-08): too chatty
- D2 · 2026-01-08 · user · the exporter acks each message idempotently — retries stay safe → AD candidate (deferred)

## Open Questions

## Agent Notes

- N1 · 2026-01-08 · agent · the kuyruk (queue) label is shown in Turkish in the UI

## Continue Point

### feature/beta-export
- 2026-01-08T10:00:00Z · wire the ack path · checkpoint: -

## Sessions

## Close-out' &&
  wf_write "$w/_tasks/2026-01-03-cache-warmup.md" '---
type: task
task: 2026-01-03-cache-warmup
title: Cache warmup at deploy time
owner: Fixture Dev
owner_key: dev-two
status: done
created: 2026-01-03T09:00:00Z
spec: -
plan: -
---

# Task — Cache warmup at deploy time

## Task Ground Rules

## Task Decisions

- D1 · 2026-01-03 · user · warm the cache at deploy time — cold starts hurt → task

## Open Questions

## Agent Notes

## Continue Point

## Sessions

## Close-out

- 2026-01-04T12:00:00Z · done · promoted: - · retired: - · carried: -' &&
  wf_write "$w/archive/2025-sprint-history.md" '---
type: archive
tags: [archive]
---

# Sprint history (archived)

The legacy zeppelin importer was retired in sprint 1.' &&
  wf_write "$w/risk-register.md" '---
type: concept
tags: [risk]
date_created: 2026-01-02
date_updated: 2026-01-05
---

# Risk register — fixture

| ID | Risk | Status | Owner |
|---|---|---|---|
| RISK-01 | Exports stall on a full disk | open | dev-one |
| RISK-02 | Önbellek warms too slowly | mitigated | dev-two |
| **RISK-03** | Gateway retries hide outages | closed | dev-three |' &&
  printf '%s\n' '' '## TD-02: Duplicate number given on another branch' '' '**Status:** open' '' 'Two branches allocated TD-02 in the same week.' \
    '' '## TD-03: Şema checks run twice' '' 'No status line: written before v0.18.' \
    '' '## TD-04: The İçerik export lost ğ' '' '- **Status:** resolved (2026-01-06)' >> "$w/tech-debt-and-known-issues.md" &&
  wf_write "$w/insights/2026-01-04-ledger-quasar.md" '# Ledger and quasar together' &&
  wf_write "$w/insights/2026-01-05-ledger-sync.md" '# Ledger sync notes

A quasar note in the body only.' &&
  wf_write "$w/insights/2026-01-06-ledger-audit.md" '# Ledger audit' &&
  wf_write "$w/insights/2026-01-07-ledger-export.md" '# Ledger export' &&
  wf_write "$w/insights/2026-01-08-quasar-probe.md" '# Quasar probe' &&
  wf_write "$w/session-summaries/beta-kickoff.md" '---
type: session-summary
session_date: 2026-01-08
developer: Fixture Dev
---

# Session summary — beta kickoff' &&
  wf_commit "$m" "docs: lookup fixture pages" &&
  wf_write "$m/.sumela/reviews/2026-01-09T10-00-00Z-feature-beta-export.md" '---
reviewed_at: 2026-01-09T10:00:00Z
branch: feature/beta-export
verdict: With fixes
---

# Review — feature/beta-export' ||
  { echo "wlf_extend: writing the lookup pages into $m failed" >&2; return 1; }
}

wlf_many_specs() {  # <install> <count> [<group>]
  local d="$1/docs/second-brain/artifacts/specs"
  mkdir -p "$d" || return 1
  LC_ALL=C awk -v d="$d" -v n="$2" -v g="${3:-0}" 'BEGIN {
    t = 0
    for (i = 1; i <= n; i++) {
      if (i <= g) date = "2027-01-01"
      else { k = int((i - g - 1) / 3); m = 12 - int(k / 28); day = 28 - (k % 28); if (m < 1) m = 1; date = sprintf("2026-%02d-%02d", m, day) }
      f = sprintf("%s/%s-generic-spec-%04d-design.md", d, date, i)
      printf "# Generic spec %04d: a design title long enough to fill one hundred and ten bytes of the H1 line\n\nBody %04d.\n", i, i > f
      close(f)
    }
  }'
}

wlf_big_register() {  # <file> <min-bytes>
  mkdir -p "$(dirname "$1")" || return 1
  LC_ALL=C awk -v f="$1" -v min="$2" 'BEGIN {
    s = "---\ntype: concept\ntags: [tech-debt]\ndate_created: 2026-01-01\ndate_updated: 2026-01-09\n---\n\n# Tech Debt and Known Issues — synthetic register\n\n"
    printf "%s", s > f; size = length(s); i = 0
    while (size < min) {
      i++
      e = sprintf("## TD-%04d: Generic issue %04d in module m-%02d\n\n", i, i, i % 40)
      if (i % 7 != 0) e = e ((i % 5 == 0) ? "**Status:** resolved\n" : "**Status:** open\n") "**Date:** 2026-01-01\n\n"
      e = e sprintf("Issue %04d: a synthetic paragraph about the module m-%02d, its retry budget and its export path, kept long enough to make the register large.%s\n\n", i, i % 40, (i == 1500) ? " The needlework fix lands here." : "")
      printf "%s", e > f; size += length(e)
    }
    close(f); print i
  }'
}

wlf_review_pages() {  # <wiki directory>
  local w="$1"
  wf_write "$w/review-ad.md" '# Review decisions

## AD-01: Comment markers

**Decision:** generated blocks start with a line that holds `<!--` and a marker name.

**Status:** accepted

## **AD-02**: Bold ID in the heading

**Status:** accepted

## ~~AD-03: Struck heading~~

**Status:** superseded by AD-05

  ## AD-04: Indented heading

**Date:** 2026-01-04
**Status:** superseded

AD-05: Setext heading
---------------------

A paragraph first.

**Status:** accepted

## AD-06: Status after a sub-heading

### Context

**Status:** deprecated

## AD-07: Partly superseded

**Status:** Superseded in part by AD-08 (the write path still applies)

## AD-08: Done partially

**Status:** Done: partially — only the read side shipped

## AD-09: Done whole

**Status:** done

## AD-12: Parent

**Status:** accepted

### AD-12.1 A part of AD-12

**Status:** superseded' &&
  wf_write "$w/review-bullets.md" '# Bullet register

- **TD-01** — First bullet issue
  - **Status:** resolved
- TD-02: Second bullet issue
- Not an entry: the plain bullet' &&
  wf_write "$w/review-table.md" '# Table register

## Summary

| ID | Title | Status |
|---|---|---|
| AD-31 | Summarised | accepted |

## AD-31: Summarised

**Status:** accepted

## Escaped

| ID | Title | Status |
|----|-------|--------|
| TD-41 | Remove the \| flag | open |
| TD-42 | Pipe `a\|b` in code | resolved |

## Second column

| # | ID | Title | Status |
|---|---|---|---|
| 1 | TD-51 | Under the ID header | open |' &&
  wf_write "$w/review-unfm.md" '---
type: decision
tags: [x]

# Unclosed frontmatter

## AD-61: Still listed

**Status:** accepted' &&
  wf_write "$w/review-uncom.md" '# Unclosed comment

## AD-71: Before the comment

<!-- a comment that never closes

## AD-72: After the comment

**Status:** accepted' &&
  printf '%s\n' '# Punctuation page' '' '## AD-81: All calls go through the “gateway”' '' '## AD-82: Retries—queue' '' "$(printf '## AD-83: No-break\302\240cache')" '' '## AD-84: Notes on «ledger» and ‘vault’' > "$w/review-punct.md" &&
  printf '# Decomposed Mu\314\210nchen\n' > "$w/review-nfd.md" &&
  wf_write "$w/review-prose.md" '# Tech Debt and Known Issues

Text is stored as UTF-8 and dates follow ISO-8601.' &&
  wf_write "$w/review-rfc.md" '# Decisions

We follow RFC-2119 wording.' &&
  wf_write "$w/review-rule.md" '# Rules between entries

## AD-1: One

**Status:** superseded
---

## AD-2: Two

**Status:** accepted

## AD-3: Three

The last paragraph of AD-3.
---

## AD-4: Four' &&
  wf_write "$w/review-list.md" '# Tech debt

- **TD-01** — retries are not configurable
  Status: resolved
  More detail here.
- TD-02: export lost characters
  - TD-03 nested follow-up item
  - **Status:** open
- TD-04 — plain one
* TD-05 star bullet
1. TD-06 ordered list item
- [TD-07](#td-07) linked bullet
- [ ] TD-08 task-list bullet
- [x] TD-09 done task-list bullet'
}
