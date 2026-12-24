# Second Brain Schema

> **This file is the canonical format source.** The wiki's structure, page templates, frontmatter schema, and naming conventions are defined here. The `using-second-brain` skill points to this file and does not duplicate the details. When setting up second-brain in a new project, copy `_SCHEMA.md` as-is — it is entirely project-independent.

---

## 1. Three-Layer Architecture

Karpathy's LLM Wiki pattern is based on three distinct layers:

```
docs/second-brain/
├── raw_sources/      ← IMMUTABLE. Raw sources provided by the user.
│   └── assets/       ← Images, diagrams, downloaded attachments.
├── artifacts/        ← IMMUTABLE. LLM-generated but write-once documents.
│   ├── plans/        ← writing-plans skill outputs.
│   └── specs/        ← brainstorming skill outputs.
└── wiki/             ← LIVE. Synthesis layer continuously updated by the LLM.
    ├── archive/      ← Pages retired from the wiki but not deleted.
    ├── index/        ← Sub-indexes: a category of _INDEX.md above 25 lines.
    ├── insights/     ← Analyses saved via query write-back.
    ├── summaries/    ← LLM-generated summary page for each raw_source file.
    ├── session-summaries/ ← Per-session work records (ingested into Qdrant chat_history).
    ├── _tasks/            ← Task records, one per task (Section 19).
    ├── _team/             ← Focus files, one per developer and branch (Section 19).
    ├── _INDEX.md          ← Special: the catalog of wiki pages.
    ├── _LOG.md            ← Special: chronological activity log.
    ├── _SCHEMA.md         ← Special: this file.
    ├── _SEARCH_INDEX.md   ← Special: agent-optimized search index.
    └── *.md               ← Synthesis pages (entity, concept, decision, core).
```

**Layer rules:**
- `raw_sources/`: The LLM **reads** from this folder, **never writes**. Raw and immutable.
- `artifacts/`: The LLM **writes** to this folder (as skill output), then **does not touch it**. Write-once.
- `wiki/`: The LLM **continuously updates** this folder. Synthesis, contradiction resolution, and cross-referencing live here.

---

## 2. Page Types

Every wiki page falls under a type. The type is specified in the frontmatter via the `type:` field.

| Type | Description | Example |
|---|---|---|
| `core` | The project's foundational reference pages | `architecture-and-stack`, `developer-onboarding`, `active-project-context` |
| `entity` | An entity or domain object in the system | `domain-entities`, `user-model`, `payment-flow` |
| `concept` | A concept, pattern, or subsystem | `api-registry`, `tech-debt-and-known-issues`, `caching-strategy` |
| `decision` | Architecture decision records (ADR-style) | `architecture-decisions` |
| `insight` | Analyses saved from query write-back | `insights/2026-04-08-cache-vs-redis-comparison` |
| `archive` | Content no longer in active use but retained | `archive/sprint-history` |
| `source-summary` | A summary of a raw_source file | `summaries/karpathy-llm-wiki` |
| `session-summary` | A per-session work record (who did what, decisions, artifacts) — the conversational memory ingested into Qdrant `chat_history` | `session-summaries/2026-06-04-card-limit-refactor` |
| `task`, `team-member` | A task record, a focus file: written only by `sumela-wiki.sh task` and `team`, never by hand (Section 19) | `_tasks/2026-06-04-card-limits` |

**Special files (DO NOT take frontmatter):** `_INDEX.md`, `_LOG.md`, `_SCHEMA.md`, `_SEARCH_INDEX.md`

---

## 3. YAML Frontmatter Schema

Every wiki page (EXCEPT special files) MUST begin with this frontmatter:

```yaml
---
type: entity              # required — page type (from the table above)
tags: [domain, auth]      # required — minimum 1 tag; for search and Dataview
date_created: 2026-04-08  # required — ISO 8601 (YYYY-MM-DD)
date_updated: 2026-04-08  # required — last update date
sources_referenced: 0     # optional — number of sources this page was derived from
status: active            # optional — active | archive | deprecated
---
```

**Type-specific additional fields:**

```yaml
# for the decision type:
---
type: decision
decision_id: AD-12        # required for a STANDALONE one-decision page; OMITTED on the
                          # `architecture-decisions.md` CONTAINER page, which holds many
                          # `## AD-XX` sections whose ids/status are per-entry (see Section 8)
decision_status: accepted # accepted | superseded | deprecated. Same exemption as decision_id:
                          # on the container page each entry states `**Status:**` inline instead.
                          # MIGRATION: both fields were unconditionally required before v0.18, so an
                          # upgrading install's existing architecture-decisions.md still carries them
                          # and is now non-conforming — delete the two lines from that page. Folded
                          # into the one-time migration in `using-second-brain` operation 5.
superseded_by: AD-15      # optional — if superseded
---

# for the insight type:
---
type: insight
query_origin: "Redis vs in-memory cache comparison"  # required — source question
related_pages: [caching-strategy, performance]
---

# for the source-summary type:
---
type: source-summary
source_path: ../../raw_sources/karpathy-llm-wiki.md  # required
source_type: article | book | meeting | code-snapshot | external
ingested_date: 2026-04-08
---

# for the session-summary type:
---
type: session-summary
session_date: 2026-06-04                 # required — ISO date the work happened (drives "last week" queries)
session_topics: [card-limits, refactor]  # required — 2-5 topics (also ingested for filtering)
developer: Ada Lovelace                  # required — who DID the work (git config user.name); "unknown" if unset
developer_email: ada@example.com          # optional — git config user.email
domains: [Card]                           # optional — domain(s) this session's work belongs to (from .sumela/local.md)
branch: feat/card-limits                  # optional — the branch the work happened on; the digest matches it
task: 2026-06-04-card-limits              # optional — the task record's key; check the record before relying on a decision here
spec_artifact: ../../artifacts/specs/2026-06-04-card-limits-design.md   # optional — spec produced/used this session
plan_artifact: ../../artifacts/plans/2026-06-04-card-limits.md          # optional — plan produced/used this session
---
```

---

## 4. Naming Conventions

| Location | Format | Example |
|---|---|---|
| Wiki pages | `kebab-case.md` | `domain-entities.md`, `tech-debt-and-known-issues.md` |
| Artifacts (plans/specs) | `YYYY-MM-DD-feature-name.md` | `2026-04-08-second-brain-restructure.md` |
| Insights | `insights/YYYY-MM-DD-topic.md` | `insights/2026-04-08-cache-comparison.md` |
| Archive pages | `archive/<original-name>.md` | `archive/sprint-history.md` |
| Source summaries | `summaries/<source-slug>.md` | `summaries/karpathy-llm-wiki.md` |
| Web-captured sources | `raw_sources/YYYY-MM-DD-<slug>.md` | `raw_sources/2026-04-11-react-native-hls.md` |

**Rules:**
- Lowercase only, separated by hyphens (`kebab-case`)
- ASCII only — transliterate non-ASCII letters to ASCII via Unicode NFKD (accents/umlauts/cedillas → base letter; e.g. a-with-umlaut → a, e-with-acute → e, n-with-tilde → n; non-decomposable letters like dotless-i → i, eszett → ss)
- NO spaces
- In dated files, the date ALWAYS comes first

---

## 5. Cross-Reference Convention

**Two formats** are used for references within the wiki:

### Obsidian wikilink (preferred)
```markdown
[[domain-entities]]                    # no extension, kebab-case file name
[[domain-entities|Domain Model]]       # custom label
[[architecture-decisions#AD-05]]       # to a specific heading
```

Obsidian wikilinks are resolved by file name within the vault — no need to know the path. As a result, they work even when files are moved to different folders.

### Standard markdown link (relative path)
```markdown
[domain-entities](./domain-entities.md)
[plan file](../artifacts/plans/2026-04-08-second-brain-restructure.md)
```

**Usage rule:**
- References within the wiki → Obsidian wikilink (`[[...]]`)
- References outside the wiki (artifacts, raw_sources, .sumela) → Standard markdown link (relative path)
- Never use an absolute path

---

## 6. `_LOG.md` Entry Format

`_LOG.md` MUST be parse-friendly. The format Karpathy recommends:

```markdown
## [YYYY-MM-DD] type | topic

- Bullet point description
- Second bullet
- Affected wiki pages: [[page-1]], [[page-2]]
- Commit (if any): `abc1234`
```

An entry holds at most 6 bullets and 1,500 B, no line over 500 B. A finished branch gets ONE entry: `code-commit | <branch> — <summary>`.

**Type whitelist (single word, lowercase):**
| Type | When |
|---|---|
| `ingest` | A new raw_source was processed, wiki pages were updated |
| `query` | A user question was answered and an insight was saved to the wiki |
| `lint` | A wiki health check was performed |
| `code-commit` | A development branch was finished, the wiki was updated to reflect it |
| `decision` | A new architecture decision was recorded (decision page updated) |
| `evolve` | Self-improvement queue review (`/evolve`) — an IMP entry became proposed/applied/superseded |
| `migration` | A structural wiki change (folder move, format update) |

**Parse verification:**
```bash
grep "^## \[" docs/second-brain/wiki/_LOG.md | tail -10
```
This command should list the last 10 entries. No entry should be written in a non-parseable format.

---

## 7. `_INDEX.md` Structure

`_INDEX.md` is the catalog of wiki pages, read at query time with `sumela-wiki.sh catalog index`. One line per page, at most 200 B; the whole file at most 8,000 B:

```markdown
- [[page-name]] — the question it answers
```

| Section | Holds |
|---|---|
| Core Pages; Entity & Concept Pages; Decision Records; Insights; Source Summaries | one line per page of that type |
| Collections | one line per collection with the command that lists it: every `artifacts/` folder, session summaries, `_tasks/`, `_team/` |
| Archive | one line for `archive/` |

- Specs, plans, session summaries, task records and focus files get no line of their own: `catalog specs|plans|summaries|tasks` and `team show` list them.
- A category above 25 lines moves to `index/<category>.md` (same line format, at most 24,000 B) and leaves one line: `- [Entities](index/entities.md) — 31 entity pages`.

---

## 8. Page Templates

### Core Page Template

```markdown
---
type: core
tags: [<primary-concern>, <project-name>]
date_created: YYYY-MM-DD
date_updated: YYYY-MM-DD
status: active
---

# [Page Title] — [Project Name]

> **The purpose of this file and how often it is read.** (E.g., "Read at the start of every session.")

---

## [Section 1]
Content...

## [Section 2]
Content...

---

## References
- [[related-page-1]]
- [[related-page-2]]
```

### Entity Page Template

```markdown
---
type: entity
tags: [domain, <feature-area>]
date_created: YYYY-MM-DD
date_updated: YYYY-MM-DD
sources_referenced: 0
status: active
---

# [Entity Name]

## Definition
What is this entity, what does it do?

## Fields / Properties
| Field | Type | Description |
|---|---|---|

## Relationships
- one-to-many with `[[other-entity]]`
- many-to-many with `[[third-entity]]`

## Usage Locations
- `[[api-registry#endpoint-X]]`
- `[[caching-strategy]]`

## Sources
- `../artifacts/specs/YYYY-MM-DD-feature-design.md`
```

### Decision Page Template (Architecture Decision Record)

> **Two shapes exist — pick by where the decision lives.** `architecture-decisions.md` is a
> CONTAINER page holding many decisions as `## AD-XX` sections (that is what `[[architecture-decisions#AD-05]]`
> links into). Its frontmatter carries `type: decision` but NO `decision_id`/`decision_status`,
> because those are per-entry: each entry states `**Status:**` and `**Superseded by:**` inline. The
> template below is the STANDALONE form — one page, one decision — and its frontmatter must not be
> pasted into the container page. The container's own header documents the entry shape to copy.


```markdown
---
type: decision
decision_id: AD-XX
decision_status: accepted
tags: [architecture, <area>]
date_created: YYYY-MM-DD
date_updated: YYYY-MM-DD
---

## AD-XX: [Decision Title]

**Decision:** In one sentence, what was decided.

**Context:** Why was this decision needed? What problems existed?

**Alternatives:** Which options were evaluated?
- Option A: ... (Pros / Cons)
- Option B: ... (Pros / Cons)

**Outcome:** What did the decision lead to? Which pages are affected?
- change on `[[entity-X]]`
- new endpoint in `[[api-registry]]`

**Sources:** `../artifacts/specs/YYYY-MM-DD-design.md`
```

### Insight Page Template (Query Write-Back)

```markdown
---
type: insight
query_origin: "The original question the user asked"
tags: [insight, <area>]
date_created: YYYY-MM-DD
date_updated: YYYY-MM-DD
related_pages: [page-1, page-2]
---

# [Insight Title]

## Question
[The user's original question]

## Answer / Synthesis
[An analysis that combines 3+ wiki pages]

## Linked Pages
- `[[page-1]]` — relevant in this respect
- `[[page-2]]` — relevant in this respect

## Open Questions / Follow-up
- ?
```

### Source Summary Page Template

```markdown
---
type: source-summary
source_path: ../../raw_sources/<filename>
source_type: article
ingested_date: YYYY-MM-DD
tags: [source, <topic>]
date_created: YYYY-MM-DD
date_updated: YYYY-MM-DD
---

# [Source Title]

## Summary
What is this source about? 3-5 sentences.

## Key Takeaways
- Takeaway 1
- Takeaway 2

## Reflection in the Wiki
Which wiki pages did this source update?
- `[[page-1]]` — this part was added
- `[[page-2]]` — this contradiction was noted

## Contradictions
Does this source contradict the existing wiki? How was it resolved?
```

### Session Summary Page Template

The per-session work record. Written at the end of a task (`finishing-a-development-branch`) AND on a context-pressure handoff (`context-handoff`), via the canonical procedure in `using-second-brain` `<session_summary_protocol>`. It is ingested into Qdrant `chat_history`, so its frontmatter is what makes "which developer did what last week, in which domain" queryable.

**This must be substantive, not lip-service.** Record the actual decisions (with rationale), the task ground rules still in force, the concrete work (commits + changed files), the spec/plan paths if the task produced them, and the experience notes a follow-on session would otherwise rediscover the hard way — so a future session (or teammate) can reconstruct what happened and why. A pointer-only stub defeats the memory.

Copy this frontmatter verbatim and fill the values — do NOT keep inline `# comments` in it (omit optional lines you don't use rather than commenting them). Write `domains` in the canonical `<domain_scopes>` casing (e.g. `Card`, not `card`) so `--domain` queries match (the filter is exact):

```markdown
---
type: session-summary
session_date: YYYY-MM-DD
session_topics: [topic-1, topic-2]
developer: <git config user.name, or "unknown">
developer_email: <git config user.email>
domains: [<Domain>]
branch: <git branch --show-current>
task: <task key>
spec_artifact: ../../artifacts/specs/YYYY-MM-DD-<topic>-design.md
plan_artifact: ../../artifacts/plans/YYYY-MM-DD-<topic>.md
tags: [session, <domain-or-topic>]
date_created: YYYY-MM-DD
date_updated: YYYY-MM-DD
---

# Session Summary — [YYYY-MM-DD] [Primary Topic]

> What was discussed, decided, and done this session. Read to reconstruct context.

## Topics Discussed
- Topic 1 — brief description
- Topic 2 — brief description

## Decisions Made
- **Decision 1** — what was decided AND the rationale (the "why")
- **Decision 2** — ...

## Work Completed
- Task/change 1 — files touched, commit hash(es) if committed
- Task/change 2 — ...

## Artifacts Created / Updated
- Spec: [<spec-name>](../../artifacts/specs/YYYY-MM-DD-<topic>-design.md)   <!-- omit if none -->
- Plan: [<plan-name>](../../artifacts/plans/YYYY-MM-DD-<topic>.md)          <!-- omit if none -->

## Open Questions / Blockers
- Question / blocker for next session (or "none")

## Task Ground Rules
<!-- Constraints that hold for the WHOLE task, not just this session: scope exclusions,
     off-limits areas, work deferred to another team. A dropped rule looks like an agent
     confidently doing work it was told not to do. With a task record this section is
     copied from `task show --rules`; never pruned by hand. A rule ends only with `task lift`
     or at the task's close-out; one that turns out to hold beyond the task belongs in
     architecture-decisions.md instead. Write "none" if none. -->
As of YYYY-MM-DD — current state: `task show --task <key>`
- Constraint — why, and what to do instead

## Notes for the Next Session
<!-- Hard-won EXPERIENCE: what the next session would otherwise waste time rediscovering.
     Approaches tried and rejected (and why), tooling/environment quirks, files that look
     relevant but are not, a measurement that came back negative, how this user prefers to
     work. This is the session-to-session experience channel and it is deliberately NOT the
     /evolve queue: a pending signal is inert until /evolve runs, and the next session sees
     only its count. Write it here so the next session reads it immediately. Prune what is no
     longer true when carrying notes forward. -->
- Note — why it matters next time

## Related Wiki Pages
- [[architecture-decisions]] / [[active-project-context]] / domain pages touched
```

**Required frontmatter:** the base required fields every page carries (`tags`, `date_created`, `date_updated` — see Section 3) PLUS `type`, `session_date`, `session_topics`, `developer`. `domains`/`spec_artifact`/`plan_artifact`/`branch`/`task` are optional but SHOULD be filled when applicable (they power domain- and artifact-scoped recall; `task` names the record that says which decisions still stand). Artifact paths are relative to THIS page's directory (`wiki/session-summaries/`), so they start `../../artifacts/` — one level deeper than a page sitting directly in `wiki/`.

**Structural headings stay in English, even in a non-English project.** `## Decisions Made` is parsed verbatim by `session-ingest.py` (`DECISION_HEADERS`, which also accepts `## Decisions`) and is read by `context-handoff` `<decision_triage>` when it routes each decision to its durable home. Translating the heading — `## Alınan Kararlar`, `## Entscheidungen` — extracts ZERO decisions, silently, on both paths. The prose UNDER the heading follows the project's documentation language; the heading itself is structure, like the `_LOG.md` entry-type enum. On a branch without a task record the digest prints the newest summary's `## Task Ground Rules`, and `task import-legacy` reads that section and `## Decisions Made`; the next session looks for its blockers under `## Open Questions / Blockers`. The same rule applies to every `##` heading in this template.

---

## 9. Contradiction Management

The core value of the Karpathy pattern: when new sources refute old claims, this is **explicitly noted in the wiki, not overwritten**.

**Example:**
```markdown
## Cache Strategy

~~Old claim (2026-03-15): All endpoints should be cached with Redis.~~
**Refuted (2026-04-02):** [2026-04-02-cache-analysis-design](../artifacts/specs/2026-04-02-cache-analysis-design.md) → 
only read-heavy endpoints should be placed in Redis; for write-heavy endpoints the cache invalidation cost outweighs the benefit.
```

Contradictions are also recorded in `_LOG.md` as a `decision` entry.

---

## 10. Special Files Contract

These four files **take no frontmatter** and are subject to special rules:

| File | Rule |
|---|---|
| `_INDEX.md` | The catalog of wiki pages, at most 8,000 B. Read with `catalog index` at query time, never at session start. Section 7. |
| `_LOG.md` | Read with grep, never whole. Append-only. Only new entries are added, older ones are NEVER modified (historical accuracy). |
| `_SCHEMA.md` | This file. Updated only when the schema changes. |
| `_SEARCH_INDEX.md` | One row per curated page, updated in place. Read with `search`, never whole. Section 13. |

**Historical accuracy rule:** `_LOG.md` is considered immutable history. Once an entry is written, rewriting it for path or name changes is forbidden — instead, a new `migration` entry is added.

**Team concurrency model (multi-developer merge strategy):**
- `_LOG.md` → because it is append-only, it is marked with `merge=union` in the repo root's `.gitattributes`: concurrent log additions from different developers merge instead of conflicting. Rotation is the exception: Section 11.
- `_improvement-queue/` → because each signal is a separate `IMP-*.md` file, concurrent capture produces no conflicts at all (no merge driver needed).
- `_tasks/<key>.md` → one record per task, written by its owner's sessions only. Two branches of one task can still conflict: `sumela-wiki.sh task merge --resolve`, never by hand (Section 19).
- `_team/<dev-key>/<branch-slug>.md` → one focus file per developer and branch, so no two branches write one file. Who works on what is derived at read time (`team show`) and stored nowhere.
- `active-project-context.md` → team-level state only, revised in place. `union` is NOT applied (it would corrupt the sections); a real conflict is resolved by hand. A line about one developer or one branch belongs in the task record or the focus file.

---

## 11. `_LOG.md` Rotation Mechanism

`_LOG.md` is read with grep, so its length costs a session nothing. Rotate it only above 512 KiB, and only when the user agrees:

1. In a pull request of its own that holds nothing else, merged while no other branch adds log entries: `merge=union` would silently bring moved entries back.
2. Move the entries older than 6 months, verbatim, to `archive/_LOG-YYYY.md`. Archived log files are immutable.
3. Record the move as a `migration` entry.

---

## 12. Obsidian Ecosystem Guide (Karpathy Tips)

The wiki is designed to be used as an Obsidian vault. The following settings and plugins are recommended:

**Basic Settings:**
- **Files and links → Attachment folder path:** `raw_sources/assets/` (so images are downloaded to a central location)
- **Files and links → New link format:** `Relative path to file` (wikilink compatibility)

**Recommended Plugins:**
- **Graph View** (core) — Visualizes the shape of the wiki; helps detect hub pages and orphans.
- **Dataview** — Produces dynamic tables and lists from YAML frontmatter (e.g., `TABLE date_updated, type FROM "wiki" SORT date_updated DESC`).
- **Obsidian Web Clipper** — Converts web articles to markdown and saves them under `raw_sources/`.

**Optional:**
- **Marp** — A markdown-based presentation format. Slides can be generated directly from wiki content.

---

## 13. `_SEARCH_INDEX.md` (Agent-Optimized Search)

Lookups run in this order; neither index is read whole:

1. `sumela-wiki.sh catalog index` → the sub-index it names, if relevant.
2. `sumela-wiki.sh search "<terms in English and the documentation language>"` (it also reads headings, frontmatter, task records, summaries, specs and plans).
3. Read only the matched pages. For a register: `entry <page> --list`, then `entry <page> <ID>`.

### `_SEARCH_INDEX.md` Structure

```markdown
| Page | Type | Tags | Key Terms | Summary |
|---|---|---|---|---|
| [[page-name]] | core | tag1, tag2 | term1, term2, term3 | One-line description |
```

**Column rules:**
- **Page:** Obsidian wikilink (clickable)
- **Type:** One of the page types from `_SCHEMA.md` Section 2
- **Tags:** A copy of the frontmatter `tags` field (comma-separated)
- **Key Terms:** 5-15 search terms extracted from the page's content — technical concepts, technology names, IDs (e.g., `AD-01..AD-12`, `TD-01..TD-14`), domain terms. **Different from Tags:** tags categorize, key terms enable search matching.
- **Summary:** One line, maximum ~100 characters

### Maintenance Rules

- One row per curated page, updated in place when the page changes; never a second row.
- No rows for session summaries, specs, plans, task records or focus files: `search` reads them directly.
- If a page is moved to the archive → the row is updated with the `archive/` prefix.
- Since a page is never deleted (NEVER delete — always archive) → a row is never removed.
- Every curated page has one line in `_INDEX.md` (or a sub-index) and one row here.

When to add Qdrant or Graphify: Section 16.

---

## 14. Complete List of Special Files

Current special files (DO NOT take frontmatter):

| File | Purpose | Maintenance Frequency |
|---|---|---|
| `_INDEX.md` | Catalog of wiki pages (Obsidian navigation) | When a page is added, renamed or archived |
| `_LOG.md` | Chronological append-only activity log | Every operation |
| `_SCHEMA.md` | Canonical format rules | On schema change |
| `_SEARCH_INDEX.md` | Agent-optimized search index (tag + key term table) | When a page's content changes |
| `_improvement-queue/` | Self-improvement suggestion queue — a directory, each signal its own `IMP-*.md` file (signal capture + approval + challenge) | A new file each time a signal is captured |

---

## 15. Self-Improvement Queue (`_improvement-queue/`)

This is the persistent suggestion queue used so the agent can learn across sessions. It is managed by the `self-improvement-curator` skill and reviewed via the `/evolve` slash command. The queue is a **directory** (each signal its own `IMP-*.md` file) — so that concurrent capture across a team does not produce merge conflicts. See `_improvement-queue/README.md`.

### 15.1 Purpose

The Karpathy wiki pattern provides contradiction tolerance for **knowledge**; `_improvement-queue/` applies the same pattern for **the agent learning its own behavior/rules**. The goal:
- Write correction/confirmation/decision signals captured in a session to the queue without losing them
- Strictly prevent writing to a rule/skill/wiki without an approval gate
- Allow old learned rules to be **challenged + superseded**
- Preserve the history of learnings from different LLM providers (the `provider_context` field)

### 15.2 File Structure (Directory — Each Signal Its Own File)

The queue is **not a monolithic file**, it is a directory: `_improvement-queue/`. Each signal
**is its own file**. On a team, multiple developers' agents capture signals at the same time —
because each signal is a separate file, concurrent captures **do not produce merge
conflicts**. There is **NO** shared `IMP-NNN` counter (a shared counter would collide on
concurrent capture). The status (pending/applied/...) lives in each file's frontmatter;
a status change is an edit to a single small file, not a contended rewrite of a monolith.

**File name = ID:** `IMP-YYYYMMDD-<short>.md`
- `IMP-` prefix (greppable) + `YYYYMMDD` capture date (chronological) + `<short>`
  (4-character base36, generated locally, no coordination). Before writing, the agent
  verifies that the file name does not already exist; on a rare collision it regenerates.
  A "human-friendly GUID": counterless and collision-free, yet sayable in review ("apply
  IMP-20260601-a3f8").
- The `id:` frontmatter field **must equal** the file name's root name. The file name is the
  single source of truth; there is no counter anywhere to be incremented.
- Only `IMP-*.md` files are entries. `README.md` is not an entry; all status
  queries glob `IMP-*.md` (README does not count).

The frontmatter holds the scannable metadata; the body holds human-readable prose (`## Proposed
Change`, `## Evidence`):

```markdown
---
id: IMP-20260414-a3f8
detected: 2026-04-14
signal_type: correction
scope: rule
target: .sumela/rules/backend_standards.md
provider_context: claude-opus-4-8
confidence: high
status: pending
---

## Proposed Change

EF Core queries with 3+ joins must explicitly declare `AsSplitQuery()`.

## Evidence

Session 2026-04-14: N+1 + Cartesian explosion was caught; the user approved AsSplitQuery.
```

When the status changes, the file is edited **in place** (not moved): `applied`/`superseded`/
`rejected` entries are **not deleted** (historical accuracy), only their frontmatter is updated.

### 15.3 Entry Schema (Required Fields)

`proposed_change` and `evidence` live in the body (under the `## Proposed Change` / `## Evidence`
headings); the following fields are in the frontmatter:

| Field | Type | Description |
|---|---|---|
| `id` | `IMP-YYYYMMDD-<short>` | The file name's root name. No counter, never reuse. |
| `detected` | `YYYY-MM-DD` | The date the signal was captured |
| `signal_type` | enum | `correction` \| `confirmation` \| `decision` \| `friction` \| `challenge` \| `resolution` \| `preference` |
| `scope` | enum | `rule` \| `skill` \| `wiki` \| `schema` \| `active-context` |
| `target` | path | The relative path of the file to be touched. For `scope: rule`, default `.sumela/rules/<topic>.md` (portable, IDE-agnostic). |
| `provider_context` | string | The model that captured the signal (`claude-opus-4-8`, `claude-sonnet-4-6`, etc.) |
| `confidence` | enum | `high` \| `medium` \| `low` (see 15.5) |
| `status` | enum | `pending` \| `proposed` \| `applied` \| `superseded` \| `rejected` |

**Additional frontmatter fields by status (added in place when the status changes):**
- `proposed` (team-mode, gated scope — PR open) → `pr: <pr-url>` (the actual PR URL; not just the branch name), `proposed_at: YYYY-MM-DD`
- `applied` → `applied: YYYY-MM-DD`, `last_validated: YYYY-MM-DD`, `challenges: [IMP-ID, ...]`
- `superseded` → `superseded_by: IMP-ID`, `superseded_at: YYYY-MM-DD`
- `rejected` → `rejected_at: YYYY-MM-DD`, `rejection_reason: text`
- `pending` (deferred at `/evolve`) → `deferred_at: YYYY-MM-DD` (status stays `pending`)
- `signal_type: challenge` → `supersedes: IMP-ID` (which applied entry it questions)

### 15.4 Signal Types (What Gets Captured?)

| Type | When |
|---|---|
| `correction` | When the user says "no, that's not it" / "don't do it like that again" / "don't use that" |
| `confirmation` | When the user approves a debatable choice ("yes, exactly like that", "the right choice") |
| `decision` | When an architecture decision is made during brainstorming/ULTRATHINK |
| `friction` | When the same error/question recurs 2+ times (pattern detection) |
| `challenge` | When new evidence is found that contradicts an existing `applied` entry |
| `resolution` | When the agent diagnoses and resolves a bug/problem **itself** — the GENERALIZED lesson is captured, not the instance (e.g., not "service X wasn't registered" but "new services must be registered in DI") |
| `preference` | When the user gives a forward-looking, persistent working rule without it being a reaction to an error ("from now on always do X", "keep comments minimal") — different from a reactive `correction`: a proactive stance |

### 15.5 Confidence Thresholds (To Avoid Staying Silent)

It is unacceptable for `self-improvement-curator` to set the threshold too high and never write anything. The rule:

- **`high`**: The user explicitly confirmed OR rejected OR made the same correction 2+ times → **ALWAYS** written to the queue.
- **`medium`**: Debatable but the evidence is concrete (there is a code/log/file reference) → **ALWAYS** written to the queue, presented to the user in review with an "I'm not sure" note.
- **`low`**: Only intuition, no concrete evidence → **NOT written** (to avoid noise).

**Rule:** When in doubt, pick `medium`, don't fall back to `low`. The review gate protects the user — missing a signal for the sake of reducing the agent's workload is unacceptable.

### 15.6 Challenge & Supersede Flow (Updating Old Learnings)

Different providers/times may decide differently. If the agent, in a new session, finds concrete evidence that contradicts an existing `applied` entry:

1. **It creates a new entry**, with `signal_type: challenge` and a `supersedes: <IMP-ID>` field referencing the original.
2. The entry is written to the queue as `pending` — it is **never applied automatically**.
3. If the user approves the challenge in the `/evolve` review:
   - The original entry file's frontmatter is updated in place: `status: superseded`, `superseded_by: <new-IMP-ID>`, `superseded_at` is added
   - The new entry becomes `status: applied` and is applied to the relevant file
   - An `evolve` entry in `_LOG.md`: *"IMP-20260714-c3d4 applied; supersedes IMP-20260601-a1b2 — reason: ..."*
4. The original entry file is **not deleted** — only its frontmatter is set to `superseded`, the file stays in place (historical accuracy).

### 15.7 Proactive Re-validation

At the start of a session, within the `using-second-brain` eager-load:
- The number of pending entries is reported (if the count > 0, the user is told *"N suggestions await approval, you can review them with /evolve"*)
- A summary of the last 5 applied entries is shown (that's the context budget) — scan the directory with `grep -l "^status: applied" IMP-*.md` and take the most recent 5 by date
- **Re-validation pulse**: One random applied entry whose `last_validated` has not been updated in the last 90 days is selected → the agent passively attends, throughout the session, to whether this entry is still valid. If it sees a contradiction, it automatically opens a `challenge` signal.

### 15.8 Approval Model (Double-Approval Rule)

| Scope | Approval Model |
|---|---|
| `wiki` (synthesis pages) | Single approval + diff preview |
| `active-context` | Single approval |
| `skill` (new) | Single approval + `writing-skills` skill is mandatory |
| `skill` (existing edit) | Single approval + diff + list of affected workflows |
| `rule` (`.sumela/rules/*.md`) | **Double approval:** "should this rule be written?" → then "apply?" |
| `schema` (`_SCHEMA.md`) | **Double approval** + manual review mandatory |

**Governance mode (team) — PR gate for gated scopes:** If `governance` in `AGENTS.md` Section 8 is `team`, changes with `rule` / `skill` / `schema` scope (i.e., those affecting every developer's agent) are not applied directly; `/evolve` applies them on a `sumela/evolve-<IMP-ID>` branch + commit + opens a **pull request** and the entry becomes `status: proposed`. Once a code owner merges the PR, it becomes `applied` (see 15.10 reconcile). In `solo` mode OR for `wiki`/`active-context` scopes, today's direct-apply behavior applies. Detail: `self-improvement-curator/SKILL.md` `<evolve_review_workflow>`.

### 15.9 Hygiene & Archiving

- If `_improvement-queue/` has 500+ entries, `superseded` and `rejected` files are moved to the `_improvement-queue/archive/YYYY/` subdirectory (files are not deleted)
- `applied` entries are **never** archived (active learning, must remain challengeable)
- Archiving is recorded with a `migration` log entry
- The session-start eager-load reads only `pending` + the last 5 `applied` (context budget); the status directory is scanned with `grep -l "^status: <status>" IMP-*.md`

### 15.10 `_LOG.md` Integration

The following events are written to `_LOG.md` as an `evolve` entry:
- When an IMP entry becomes `proposed` (team-mode, PR opened)
- When an IMP entry becomes `applied` (solo direct apply OR team-mode PR merge — reconcile)
- When an IMP entry becomes `superseded` (challenge approval; `supersedes: <IMP-ID>` is added to the applied log line)

`rejected` events are **not written** to `_LOG.md` (to avoid log noise) — neither a solo rejection nor a PR closed in team-mode.

Format:
```markdown
## [2026-04-14] evolve | IMP-20260414-a3f8 applied: AsSplitQuery rule added
- Scope: rule → .sumela/rules/backend_standards.md
- Provider: claude-opus-4-8
- PR: <url> (team mode; none in solo)
- Challenges: none
```

**Reconcile (team mode):** At the start of `/evolve`, the PR of every entry in the `proposed` status is checked (`gh pr view` / `glab mr view`; if missing, the user is asked): if merged → `applied` (+ `applied`/`last_validated`), if closed without merging → `rejected`, if still open → stays `proposed`.

## 16. Scale Playbook (Wiki Growth Roadmap)

The only ladder. Each step is taken when its condition holds, whatever the others say:

| When | Search stack | Do |
|---|---|---|
| Any size | `catalog index` → `search` → the matched pages; grep last | Nothing: no dependencies |
| A category of `_INDEX.md` passes 25 lines | Same | Move it to `index/<category>.md` (Section 7) |
| Past sessions must be found by meaning, or 300+ pages | + **Qdrant** (`chat_history`, `wiki_pages`) | Install the `qdrant-session-memory` plugin |
| Code questions (callers, impact), any size | + **Graphify** | Install the `graphify-code-graph` plugin |
| 1000+ pages | Qdrant + Graphify first, `search` second | Nothing more to install |

The digest's Health line shows the page count.

## 17. Image Reading Workflow (Karpathy Image Pattern)

LLMs (including Claude) generally cannot read inline images in a single pass. The pattern Karpathy recommends is applied in this wiki as follows:

1. The agent first reads the source markdown text (full textual context is established).
2. The agent identifies the image references (`![[...]]` or `![](../raw_sources/assets/...)`).
3. The agent additionally views the images using its native image-read capability.
4. The agent combines the text + image content in the source-summary page.

**Storage rule:** all image assets are kept under `raw_sources/assets/` (see Section 12 "Obsidian Ecosystem Guide"). The Obsidian "Attachment folder path" setting must be mapped to this directory.

---

## 18. Budgets and Lint

A budget is a reason to revise or split a page, never a reason to drop a rule or a decision. Sizes are bytes. The tool reads them from `scripts/lib/sumela-context-budgets.tsv`; a row marked overridable there can be changed in `.sumela/context-budgets.local.tsv`.

| File | Budget | Longest line |
|---|---|---|
| `_INDEX.md` | 8,000 | 200 |
| `index/*.md` | 24,000 | 200 |
| `_SEARCH_INDEX.md` | 24,000 | — |
| `active-project-context.md` | 3,000 | 300 |
| Curated pages | 24,000 | 2,000 |
| `architecture-decisions.md`, `tech-debt-and-known-issues.md` | 48,000; above it, read with `entry` only | — |
| A `_LOG.md` entry | 1,500 | 500 |
| A task record; its rules in force | 12,000; 2,000 (reported from 1,500) | 400 (an entry) |
| A focus file | 600 | 200 (a focus line) |

**Where it runs:** `sumela-wiki.sh lint --staged` on every commit that touches the wiki (it warns, never blocks); `lint --branch` when a branch is finished; `lint --file <page>` after editing one page; `lint` for the whole wiki; `lint --strict --new-only` as an opt-in CI gate. `SUMELA_DISABLE_BUDGET_WARN=1` silences only the budget checks. Every finding names its fix.

| Codes | What they report |
|---|---|
| W01, W02, W03 | a page over its bytes, its lines (where the table pins them), its longest line |
| W04 | a line for one artifact or session summary in `_INDEX.md` or current state |
| W05, W06, W07 | current state: per-developer bullets; completed items; not revised for 30 days while merges landed |
| W08, W09 | a page listed twice in the index; a second, malformed or non-page search row |
| W10 | one AD or TD ID on two entries |
| W11, W12 | a page without an index line, or a line without its page; a broken link |
| W13, W14 | a malformed or too long log entry; no `lint` entry for 30 days |
| W15, W16 | a page over 256 KiB; a register over its budget |
| W17, W18 | current state without its headings; a line about one branch or developer added to it |
| W19 | reserved |
| W20 | an edit to another developer's task record or focus file |
| W21, W22 | a focus file, a task record: over budget, malformed, or an entry, strike or confirmation lost |
| W23, W25 | active tasks not updated for 30 days; tasks still active after their branch merged |
| W24 | a new rule that loosens a control: ask the user to confirm it |

**Structural headings are English in every project**, because tools parse them; the text under them follows the documentation language. They are current state's `## Focus`, `## Next`, `## Risks & Blockers` and `## Pointers`, `_INDEX.md`'s `## Core Pages`, and the headings of session summaries (Section 8), task records and focus files (Section 19).

Exact rules: the header of `.sumela/skills/using-second-brain/scripts/lib/wiki-lint.sh`.

---

## 19. Task Records and Focus Files

Written only through `sumela-wiki.sh task …` and `team …`, never by hand: the tool allocates IDs, locks, and checks every write. They are not curated pages: no index line, no search row, no orphan check.

| | Task record | Focus file |
|---|---|---|
| Path | `_tasks/<YYYY-MM-DD>-<slug>.md` | `_team/<dev-key>/<branch-slug>.md` |
| One per | task, across all its sessions and branches | developer and branch |
| Written by | its owner's sessions; `task set --owner <key>` hands it over | that developer, on that branch, only on their request |
| Frontmatter | `type: task`, `task`, `title`, `owner`, `owner_key`, `status` (`active`, `paused`, `done`, `abandoned`), `created`, `spec`, `plan` | `type: team-member`, `developer_key`, `branch` |
| Body | the sections below | `## Focus`: one or two lines, then `updated: <UTC>` |
| Ends with | `task close` (the file stays) | `team focus --clear` |

`<branch-slug>` is the branch name in lowercase, every run of characters other than `a-z0-9` as one `-`, at most 40 characters, then `-` and 8 hex digits of a hash of the exact name.

| Record section | One line each | Ended by |
|---|---|---|
| `## Task Ground Rules` | `- R1 · <date> · user\|agent · <constraint> — <reason>` | `task lift` |
| `## Task Decisions` | `- D1 · <date> · user\|agent · <decision> — <rationale> → <home>` | `task supersede` |
| `## Open Questions` | `- Q1 · <date> · user\|agent · <question>` | `task resolve` |
| `## Agent Notes` | `- N1 · <date> · user\|agent · <note>` | `task prune` |
| `## Continue Point` | `### <branch>`, then `- <UTC> · <next step> · checkpoint: …` | replaced by `task continue` |
| `## Sessions` | `- <date> · <branch> · <summary path>` | — |
| `## Close-out` | `- <UTC> · done\|abandoned\|reopened · promoted: … · retired: … · carried: …` | — |

An entry is never deleted: ending it strikes the whole line through and appends the reason (`- ~~R1 · …~~ — lifted <date>: <why>`). IDs are never reused and may skip numbers. A record is never merged by hand and never committed together with code.

The procedure (who may lift a rule, a decision's homes, commits, conflicts, close-out) is in `.sumela/skills/using-second-brain/task-records.md`: read it before the first `task` write of a session. Exact formats: the headers of `wiki-task.sh`, `wiki-task-merge.sh` and `wiki-team.sh` in that skill's `scripts/lib/`.
