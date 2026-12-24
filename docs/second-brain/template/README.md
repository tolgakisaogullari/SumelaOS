# Second Brain Template — Karpathy LLM Wiki Pattern

A portable, IDE-agnostic second brain starter kit implementing Andrej Karpathy's LLM Wiki pattern. Works with Claude Code, Cursor, Cline, Kilo Code, Trae, OpenCode, and any AGENTS.md-compatible agent.

## Quick Start

1. **Create the wiki** from this template: run `/initSumela`, or `bash scripts/setup.sh` (Windows: `powershell -File scripts/setup.ps1`). It fills in the project's name and dates and never overwrites a page that already exists.

2. **Edit `wiki/active-project-context.md`:** the team's focus, next steps and risks. Keep its `##` headings: the session digest reads the page by them.

3. **Verify `wiki/_SCHEMA.md`** — this is the canonical format reference. Do not modify unless you need project-specific schema extensions.

4. **Start your first agent session.** The agent will:
   - Run `sumela-wiki.sh digest`: one bounded page with your open task, the current state and the team view (`_SCHEMA.md` is read only before a wiki write, not at session start)
   - Begin building wiki pages as you work (entity pages, decision records, etc.)
   - Log activity to `_LOG.md`

## Directory Structure

```
docs/second-brain/
├── raw_sources/          <- IMMUTABLE. User-provided source materials.
│   └── assets/           <- Images, diagrams, downloaded attachments.
├── artifacts/            <- IMMUTABLE. LLM-generated write-once documents.
│   ├── plans/            <- Sprint/implementation plans.
│   └── specs/            <- Design specs and brainstorming output.
└── wiki/                 <- LIVE. Continuously updated synthesis layer.
    ├── _INDEX.md          <- Catalog of wiki pages, one line each (`sumela-wiki.sh catalog index`).
    ├── _LOG.md            <- Chronological append-only activity log (read with grep).
    ├── _SCHEMA.md         <- Canonical format rules (do not modify lightly).
    ├── _SEARCH_INDEX.md   <- One row per page, searched with `sumela-wiki.sh search "<terms>"`.
    ├── _improvement-queue/ <- Self-improvement queue (one IMP-*.md per signal; team-safe).
    ├── _tasks/            <- One task record per task: its ground rules and decisions.
    ├── _team/             <- One focus file per developer and branch.
    ├── summaries/         <- One summary page per raw_sources/ file.
    ├── session-summaries/ <- Per-session work records (ingested into Qdrant chat_history).
    ├── active-project-context.md <- The team's current state (in every session's digest).
    └── architecture-decisions.md <- Standing AD record; the cumulative decision surface
                                     a handoff points the next session at.
```

## Companion Files (Not Included)

This template covers `docs/second-brain/` only. For the full agent experience, you also need:

- **`AGENTS.md`** (repo root) — Canonical agent bootstrap file
- **`.sumela/`** — Portable skill engine (SKILL_REGISTRY.md + skills/)
- **IDE pointer files** — `CLAUDE.md`, `.cursor/rules/00-agent.md`, `.clinerules`, `.kilocode/rules.md`, `.trae/rules/00-agent.md`, `.opencode/AGENTS.md`

See `ADOPTION_GUIDE.md` for complete setup instructions covering greenfield and brownfield projects.

## Scale Path

The wiki tool (`catalog index`, `search`) and grep need nothing installed and are enough to start. Qdrant (semantic session memory) and Graphify (code call graph) are optional plugins; `_SCHEMA.md` Section 16 says when to add each.

## Format Reference

All wiki pages follow the schema defined in `_SCHEMA.md`:
- YAML frontmatter with `type`, `tags`, `date_created`, `date_updated`
- Kebab-case file naming
- Obsidian wikilinks for internal references
- Standard markdown links for external references (artifacts, raw_sources)
