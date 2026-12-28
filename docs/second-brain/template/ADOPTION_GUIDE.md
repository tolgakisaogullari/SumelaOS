# Second Brain Adoption Guide

> **Primary audience:** AI coding agents (Claude Code, Cursor, Cline, Kilo Code, Trae, OpenCode, or any AGENTS.md-compatible agent). Secondary audience: human users reviewing the output.
>
> This guide provides step-by-step instructions for adopting the Karpathy LLM Wiki second brain template in both new (greenfield) and existing (brownfield) projects.

---

## 1. Overview

This template implements Andrej Karpathy's LLM Wiki pattern — a three-layer knowledge system:

- **`raw_sources/`** — Immutable. User-provided source materials (articles, meeting notes, screenshots).
- **`artifacts/`** — Immutable. LLM-generated write-once documents (plans, specs).
- **`wiki/`** — Live. Continuously updated synthesis layer maintained by the agent.

The template includes 4 wiki special files (`_INDEX.md`, `_LOG.md`, `_SCHEMA.md`, `_SEARCH_INDEX.md`), the `_improvement-queue/` directory (one `IMP-*.md` per signal — team-safe, no merge conflicts), two starter pages (`active-project-context.md` for the team's current state, and `architecture-decisions.md` — the standing AD record that `context-handoff` points each new session at), and empty directory scaffolding for sources and artifacts. Two more templates, `task.md.template` and `team-member.md.template`, show the format of the files the wiki tool writes: task records (`wiki/_tasks/`) and focus files (`wiki/_team/`).

Companion components (not included in this template but required for full functionality):
- `AGENTS.md` — Canonical agent bootstrap file at repo root
- `.sumela/` — Portable skill engine with `SKILL_REGISTRY.md`
- IDE pointer files — Thin redirects so each IDE discovers `AGENTS.md`

---

## 2. Prerequisites

### Core (required for all setups)

| Requirement | Purpose |
|---|---|
| Git | Version control — the agent uses git for branch management, history, and handoff |
| Any AGENTS.md-compatible IDE | Agent runtime — Claude Code, Cursor, Cline, Kilo Code, Trae, OpenCode, or any IDE that reads `AGENTS.md` |

No build tools, databases, Python, or runtime dependencies are required for the core second brain + skill engine.

### Memory Plugins (optional — activate only what your environment supports)

| Requirement | Plugin | Purpose |
|---|---|---|
| Python 3.10+ | Both plugins | Script runtime for Qdrant and Graphify integrations |
| Qdrant + Ollama (`qwen3-embedding:0.6b`) | `qdrant-session-memory` | Tier-1 semantic search over past session summaries |
| `graphify` CLI + Node.js | `graphify-code-graph` | Tier-2 structural code graph (callers, callees, impact analysis) |

If no plugins are active, the agent degrades gracefully to Tier-3 (the wiki tool's `catalog index` and `search`) + Tier-4 (grep fallback). See [Plugin Activation](#11-plugin-activation) for setup instructions.

---

## 3. Mode A: Greenfield Project Adoption

Use this mode when starting a **new project** with no existing codebase or wiki.

### A.1. Copy the template

```bash
cp -r <source>/docs/second-brain/template/ <your-project>/docs/second-brain/
```

Or manually create the directory structure matching `README.md`.

### A.2. Create `AGENTS.md` at repo root

Write a canonical agent bootstrap file. Include:

1. **Project identity** — project name, one-line purpose.
2. **Language protocol** — which language for user interaction vs. code/comments (configurable per project).
3. **Eager-load directives** — instruct agent to read on session start:
   - `.sumela/SKILL_REGISTRY.md`
   - `.sumela/sumela-prompt.md` — its STEP 2 runs one command, `sumela-wiki.sh digest`, which prints the current state, the reader's open task, the team view and the pending `/evolve` count. The wiki's own files are not read at session start.
4. **Skill resolution protocol** — reference `.sumela/SKILL_REGISTRY.md`.
5. **Security mandate** — reference `secure-coding-standard` skill.
6. **Signal capture** — enable `self-improvement-curator` skill.

### A.3. Create IDE pointer files

Create thin pointer files for each IDE you use. Each file should be ≤15 lines and contain only:

```markdown
# [IDE Name] Agent Configuration

> **This is a pointer file.** Canonical agent instructions live in `AGENTS.md` at
> the project root. Read that file first.

**Directives:**
1. Read `AGENTS.md` — it is the single source of truth.
2. Follow `.sumela/SKILL_REGISTRY.md` for skill resolution.
3. Do not duplicate instructions across IDE-specific files.
```

Files to create:
- `CLAUDE.md` (root) — for Claude Code
- `.cursor/rules/00-agent.md` — for Cursor
- `.clinerules` — for Cline
- `.kilocode/rules.md` — for Kilo Code
- `.trae/rules/00-agent.md` — for Trae
- `.opencode/AGENTS.md` — for OpenCode

### A.4. Initialize `active-project-context.md`

Replace all placeholder values:
- `[Project Name]` → your project name
- `YYYY-MM-DD` → today's date
- Fill in `## Focus`, `## Next` and `## Risks & Blockers`; keep these headings, the digest reads the page by them

### A.5. Copy `.sumela/` skill engine

Copy the entire `.sumela/` directory from the source project. This includes:
- `SKILL_REGISTRY.md` — skill catalog
- `skills/` — all skill definitions
- `rules/` — portable rule files (customize per project), incl. `rules/templates/` and any `rules/domains/` (team domain rules)
- New rules added later by `self-improvement-curator` / `/evolve` land directly in `rules/` (the legacy `learned-rules/` path is no longer used)

### A.6. Run validation

```bash
bash scripts/setup.sh    # Mac/Linux
# OR
powershell -File scripts/setup.ps1   # Windows
```

### A.7. First commit

```bash
# Include scripts/ (setup.sh/status.sh/update.sh — teammates need these for /onboardSumela
# and `setup.sh --hooks-only`) and the *.template + IDE pointer files. Simplest: review,
# then `git add -A`. Explicit form:
git add scripts/ docs/second-brain/ .sumela/ AGENTS.md CLAUDE.md \
        .cursor/ .clinerules .kilocode/ .trae/ .opencode/ \
        .gitignore .gitattributes *.template
git commit -m "feat(meta): initialize second brain + skill engine"
```

---

## 4. Mode B: Brownfield Project Adoption

Use this mode when adding the second brain to an **existing project** with code already in development. The agent must extract knowledge from the codebase rather than starting blank.

### B.1. Repository Reconnaissance

The agent MUST perform these reads before writing any wiki page:

1. **Read `README.md`** (or equivalent) — extract project purpose, tech stack, setup instructions.
2. **Read top-level directory structure** — `ls` or `tree` at depth 2 to understand module organization.
3. **Read `package.json` / `*.csproj` / `Cargo.toml` / `go.mod`** — extract dependencies, framework versions.
4. **Read recent git log** — `git log --oneline -30` to understand recent activity, active features, team conventions.
5. **Read any existing documentation** — `docs/`, `wiki/`, `CONTRIBUTING.md`, `ARCHITECTURE.md`.

<!-- INFERRED FROM CODE, NEEDS CONFIRMATION -->
Mark all extracted information with this comment until the user confirms.

### B.2. Entity & Architecture Discovery

From the code analysis, build an initial understanding of:

- **Architecture pattern** — monolith, microservices, clean architecture, MVC, etc.
- **Domain entities** — primary data models, their relationships.
- **API surface** — endpoints, authentication, versioning.
- **Infrastructure** — database, cache, message queue, cloud services.
- **Tech debt signals** — TODO/FIXME comments, deprecated patterns, known issues.

**CRITICAL RULES:**
- **NEVER guess.** If information is ambiguous, ask the user.
- Mark all inferred content with `<!-- INFERRED FROM CODE, NEEDS CONFIRMATION -->`.
- Limit initial wiki to **5-10 pages** maximum. Expand incrementally.
- Defer architectural decisions to `/evolve` review — do not commit to interpretations.

### B.3. Initial Wiki Page Synthesis

Create pages in this order (skip any that don't apply):

1. `active-project-context.md` — the team's focus, next steps, risks and blockers (at most 3,000 B)
2. `architecture-and-stack.md` — tech stack, architecture pattern, layer boundaries
3. `domain-entities.md` — primary entities and relationships
4. `developer-onboarding.md` — setup instructions, required tools, environment variables
5. `api-registry.md` — endpoint catalog (if API project)
6. `tech-debt-and-known-issues.md` — seeded from TODO/FIXME markers + recent bugfix commits
7. `architecture-decisions.md` — skeleton with inferred decisions (awaits user confirmation)

**User confirmation loop:**
```
Agent: "I've analyzed the codebase and drafted 6 initial wiki pages.
        Here's a summary of what I inferred:
        - [list key findings]
        Shall I show you each page for review, or should I proceed
        and you'll review via git diff?"
User:  [confirms or requests changes]
```

### B.4. Tech Debt & Known Issues Seeding

Scan the codebase for:
- `TODO`, `FIXME`, `HACK`, `XXX` comments → extract and categorize
- Recent bugfix commits (git log `--grep="fix"`) → identify recurring problem areas
- Deprecated dependencies → flag for upgrade

Create `tech-debt-and-known-issues.md` with prioritized items (High / Medium / Low).

### B.5. Finalize and Validate

1. Add one line per created page to `_INDEX.md` (at most 200 B).
2. Add one row per created page to `_SEARCH_INDEX.md`, with its key terms.
3. Append a `migration` entry to `_LOG.md`: `## [YYYY-MM-DD] migration | Initial second brain adoption from existing codebase`.
4. Run `scripts/setup.sh` or `setup.ps1` to validate structure, then `bash .sumela/skills/using-second-brain/scripts/sumela-wiki.sh lint` and fix what it reports.
5. Commit all wiki files.

---

## 5. Mode C: Team Onboarding

Use this mode when a **new team member** joins a project that already has SumelaOS set up. No template copying or project configuration is needed — but a few **one-time local steps** wire the per-developer pieces (git hooks, optional memory, your language), because git does not share those automatically.

### C.1. One-Time Local Setup (run once per clone)

Fastest path — let the agent onboard you. Do NOT re-run `/initSumela` or `setup.sh` (those are the first-time **installer** — they re-detect and regenerate the team-wide, committed config). As a teammate you only need the per-developer pieces, which `/onboardSumela` handles:

```
/onboardSumela
```

(If it doesn't resolve as a slash command, tell the agent to read and follow `.sumela/skills/onboard-sumela/SKILL.md`.) It wires your git hooks, asks only YOUR interaction language + business domain(s), writes the gitignored `.sumela/local.md`, and offers the optional memory runtime — without touching any tracked team config. Then `bash scripts/status.sh` confirms the green state.

Or do the equivalent by hand:

1. **Wire the git hooks** (required — hooks are NOT shared by git). Enables the pre-commit validation, the IDE-mirror drift check, and team memory sync:
   `git config core.hooksPath .sumela/git-hooks` (monorepo subdir: prefix the install path; multi-install dispatcher: run `bash scripts/setup.sh` once to re-register).
2. **Shared memory** (only if your team uses the Qdrant plugin): so teammates' committed session summaries sync into *your* local Qdrant on `git pull`, install Python 3.10+, a local Qdrant, and Ollama with `qwen3-embedding:0.6b`, then `pip install -r .sumela/memory-plugins/qdrant-session-memory/requirements.txt`. See [Plugin Activation](#11-plugin-activation). Without it, the lower memory tiers still work.
3. **Your interaction language + domains** (optional): copy `.sumela/local.md.example` to `.sumela/local.md` and set `interaction_language` and `domains:` (the business domain(s) you work in, from the taxonomy in `RULE_REGISTRY.md` `<domain_scopes>`). It's gitignored, so your choices don't change team config; code naming/documentation languages and the domain taxonomy stay team-wide. Work in a domain that doesn't exist yet? In **solo** mode the agent adds it directly; in **team** mode it routes the new domain through `/evolve` (a CODEOWNERS-reviewed PR) — your `domains:` is still set locally so you're unblocked, and it activates once that PR merges.
4. **Know the governance mode:** check `AGENTS.md` §8 (`governance: solo | team`). In **team** mode, your `/evolve` changes to the agent-control surface (rules, skills, prompt, schema) open a **pull request** for a code owner to review instead of applying directly.

### C.2. Read the Core Files

The agent (or human) reads these files in order on the first session:

1. **`AGENTS.md`** (repo root) — project identity, language protocol, developer commands, architecture conventions.
2. **`.sumela/SKILL_REGISTRY.md`** — discover all available skills (eager and lazy).
3. **The digest** — `bash .sumela/skills/using-second-brain/scripts/sumela-wiki.sh digest` (Windows: `powershell -NoProfile -File .sumela/skills/using-second-brain/scripts/sumela-wiki.ps1 digest`): the current state, who works on what, your open tasks, recent decisions.
4. **`docs/second-brain/wiki/_improvement-queue/`** — check pending count. If > 0, review with `/evolve`.

### C.3. What to Expect on First Session

The agent will automatically:

1. **Run the full bootstrap sequence** (per `sumela-prompt.md`):
   - Read `SKILL_REGISTRY.md` + `RULE_REGISTRY.md`
   - Run `sumela-wiki.sh digest`: the current state, your open task and its ground rules, the team view, the pending `/evolve` count. The first time, your IDE may ask you to allow this command (see [Allowing the digest command](#allowing-the-digest-command))
   - Eager-load 2 skills: `using-superpowers` (dispatcher) + `context-handoff` (context-pressure guardian)
   - Load applicable rules based on phase + stack scope
2. **Complete bootstrap silently and answer directly** — the agent does NOT print a Context Manifest at session start. The manifest prints only on explicit request (`/context`, "show context") or immediately before a high-stakes action (commit, code-review dispatch, finishing a branch, shipping, `/evolve`); when shown, it lists active skills, loaded rules, detected stack scope, and any rule gaps.
3. **Report readiness** — if any expected file is missing, the agent will flag the gap.

### C.4. How to Contribute

| Action | Method |
|---|---|
| Add a new skill | Follow the `writing-skills` skill — create `SKILL.md` under `.sumela/skills/<name>/`, register in `SKILL_REGISTRY.md` |
| Add a new rule | Use `/evolve` — the agent creates the rule file, registers it in `RULE_REGISTRY.md`, and updates the phase-to-rule matrix |
| Report friction or a correction | Use `/evolve` — the agent captures the signal as a new file in `_improvement-queue/` for review |
| Ingest a new source document | Place in `docs/second-brain/raw_sources/`, then trigger ingest via the `using-second-brain` skill |

In **team** governance mode, `/evolve`'s rule/skill/schema changes don't land directly — they open a pull request for a code owner (`CODEOWNERS`) to review before they become everyone's standard. The pre-commit hook and CI also run the structure + mirror-drift checks on your commits; bypass an individual commit with `git commit --no-verify`.

### C.5. Staying Current

One person upgrades SumelaOS for the team: their agent does it from a clone of the new release and opens one pull request (see [Upgrading with an agent](#upgrading-with-an-agent)). Everyone else gets it with a normal `git pull` once that pull request is merged. When a release has setup steps for each developer, `bash scripts/status.sh` counts them and names the command that lists them (`bash scripts/sumela-migrate.sh plan --scope developer`), and your agent can walk you through them.

After a pull, the git hooks print a one-line notice when a newer SumelaOS release exists. It names this upgrade procedure, or says to merge your base branch when that branch already has the newer release. The base branch is the first ref in `git config sumela.baseRefs`, else `origin/HEAD`.

Do not upgrade by running the `scripts/update.sh` in your checkout: the updater must come from the new release, not from your older copy.

The upgrade refreshes the framework **core** and never overwrites your **overlay** (AGENTS.md, stack rules, wiki, registries, governance/CI choices, `.sumela/local.md`); the few changes it makes there, each with your consent, are listed in [Upgrading SumelaOS](#upgrading-sumelaos-core-vs-overlay).

### C.6. Check Health Anytime

One read-only command tells you whether your install is healthy and what (if anything) needs attention. It changes nothing — every flagged item lists the single command that fixes it (`update.sh`, `setup`, or `/evolve`):

```bash
bash scripts/status.sh        # Windows: powershell -NoProfile -File scripts/status.ps1
```

It reports framework version + governance mode, structure validity, skill-registry drift, IDE-mirror drift, pending `_improvement-queue/` signals, whether git hooks are wired, and which memory plugins are installed. Exit `0` = healthy, `1` = at least one item needs attention. Good first thing to run after cloning, after a pull, or whenever something feels off.

---

## 6. IDE Pointer Configuration

Each IDE has a different discovery mechanism. Create only the files relevant to your IDE(s):

| IDE | File | Auto-discovered? |
|---|---|---|
| Claude Code | `CLAUDE.md` (root) | Yes — reads on session start |
| Cursor | `.cursor/rules/00-agent.md` | Yes — loads rule files from `.cursor/rules/` |
| Cline | `.clinerules` (root) | Yes — reads on session start |
| Kilo Code | `.kilocode/rules.md` | Yes — reads on session start |
| Trae | `.trae/rules/00-agent.md` | Yes — loads rule files from `.trae/rules/` |
| OpenCode | `.opencode/AGENTS.md` | Yes — reads on session start |

All pointer files use the identical template from Section 3.3 above. Updates go to `AGENTS.md` only; pointers never drift.

### Allowing the digest command

Every session starts with one read-only command, so an IDE that asks before each shell command asks every time. Allow this one command, never `bash` as a whole:

```text
bash .sumela/skills/using-second-brain/scripts/sumela-wiki.sh digest
```

| IDE | Where |
|---|---|
| Claude Code | `/permissions`, or `permissions.allow` in `.claude/settings.local.json`: `"Bash(bash .sumela/skills/using-second-brain/scripts/sumela-wiki.sh digest:*)"` |
| Cursor | Cursor Settings → Agents → Approvals & Execution, the command allowlist; or `terminalAllowlist` in `.cursor/permissions.json`, which replaces the list in the settings instead of adding to it |
| Cline | No list for single commands in the extension: approve it when asked. "Execute safe commands" (Auto Approve) lets the model decide which commands are safe, so it allows more than this one |
| Kilo Code | Settings → Auto Approve, or `kilo.jsonc`: the command as a key under `permission.bash`, with the value `"allow"`. The last matching rule wins: put it after `"*"` |
| Trae | The command auto-run settings of the app, if your version lists single commands; else approve it when asked |
| OpenCode | `opencode.jsonc`: `{ "action": "shell", "resource": "<the command>", "effect": "allow" }` in `permissions`, after any broader rule (older versions: the command as a key under `permission.bash`) |

These settings belong to the IDEs and change between versions; when one differs, follow the IDE's own documentation.

**`.gitignore` considerations:**
- `.kilocode/*` should be ignored EXCEPT `!.kilocode/rules.md`
- `.cursor/` generally tracked (rules are shared)
- `.trae/` generally tracked (rules are shared)
- SumelaOS setup (`setup.sh` / `setup.ps1` / `/initSumela`) seeds two managed blocks idempotently — don't hand-maintain them: a **per-developer/runtime** block (`.sumela/local.md`, the sync logs, `graphify-out/`, `qdrant-storage/`) and a **secret baseline** (`.env`, `*.pem`, `*.key`, … with `!.env.example` kept). In `.gitattributes`, the append-only `_LOG.md` gets a `merge=union` rule, and the wiki and the framework's scripts get LF line ends.

---

## 7. Project Identity Customization

After copying the template, customize these project-specific values:

### In `AGENTS.md`:
- **Project name** — replace with your project's name
- **Project purpose** — one-line description
- **Language protocol** — set the team-wide interaction language (e.g., Turkish, English, Japanese) plus code naming and documentation languages (typically English). The interaction language is a **default**: each developer can override their own (and set their active business `domain(s)`) by copying `.sumela/local.md.example` to `.sumela/local.md` (gitignored) and setting `interaction_language` / `domains`. Code naming/documentation languages and the domain taxonomy stay team-wide and are not locally overridable.
- **Tech stack summary** — frameworks, languages, databases

### In `active-project-context.md`:
- Fill in `## Focus`, `## Next` and `## Risks & Blockers` with the team's current state
- Add the topic pages it needs under `## Pointers`

### In `.sumela/rules/`:
- Review each rule file — remove project-specific rules that don't apply
- Keep generic rules (architecture patterns, security, git workflow)
- Add new rules specific to your project's conventions

---

## 8. First Session Expectations

When an agent loads the project for the first time after adoption, it runs the full bootstrap sequence (defined in `sumela-prompt.md`):

1. **Read discovery surfaces** — `SKILL_REGISTRY.md` + `RULE_REGISTRY.md`.
2. **Second-brain init** — `sumela-wiki.sh digest`: one page of at most 8,000 B. No wiki file is read whole.
3. **Eager-load 2 skills** — `using-superpowers` (top-level dispatcher) + `context-handoff` (context-pressure guardian). All other skills load lazily on demand.
4. **Load applicable rules** — universal rules always, phase-conditional rules based on active phase, stack-conditional rules based on detected scope.
5. **Complete bootstrap silently** — the agent does NOT print a Context Manifest at session start; it answers directly. The manifest prints only on explicit request (`/context`) or before a high-stakes action (commit, code-review, finishing a branch, shipping, `/evolve`), where it shows active skills, loaded rules, stack scope, and rule gaps.
6. **Relay the digest's notices** — for example, if the `_improvement-queue/` pending count is > 0, the agent notifies you (in the project's interaction language) and offers to review via `/evolve`.

If any expected file is missing, the agent flags the gap and offers to create it.

---

## 9. Ongoing Maintenance

### Periodic Tasks

| Task | Frequency | Trigger |
|---|---|---|
| Revise `active-project-context.md` in place | When the team's focus, next steps or risks change | `finishing-a-development-branch` skill |
| Update a page's `_SEARCH_INDEX.md` row in place | When the page changes | Automatic during wiki operations |
| Append to `_LOG.md` | Every significant operation | Automatic |
| Review `_improvement-queue/` | When pending count > 0 | `/evolve` command |
| Lint the wiki (`sumela-wiki.sh lint`) | What a commit adds: on every commit. The whole wiki: monthly or when prompted | Pre-commit hook; `using-second-brain` |
| Archive old `_LOG.md` entries | Above 512 KiB | A pull request of its own (see `_SCHEMA.md` Section 11) |

### Personal Git Settings

Each developer sets these in their own clone; none is needed.

| Setting | Effect |
|---|---|
| `git config sumela.checkoutDigest false` | The post-checkout hook no longer prints your task and its ground rules after a branch switch or `git worktree add` (default: it does) |
| `git config sumela.pushOnAttach offer` | When a task is attached to a branch, the agent offers to push the branch so teammates see the task before its pull request. It asks first and never pushes on its own (default: no offer) |

### CI & Pre-Commit Enforcement

The structure contract is enforced automatically, not just by convention:

- **CI (opt-in):** `setup.sh --ci` / `setup.ps1 -Ci` (or answering `y` at the setup prompt) adds `.github/workflows/sumela-validate.yml`, which runs `bash scripts/validate-structure.sh --check-placeholders` (+ shell syntax) on every push/PR. It is **not** created by default — enable it only if you want GitHub Actions enforcement (the pre-commit hook below works regardless).
- **Pre-commit:** when `core.hooksPath` is wired (setup does this), `.sumela/git-hooks/pre-commit` runs the same validation locally before a commit that touches the agent-control surface — plus an **IDE-mirror drift check** (`sync-mirrors.sh --check`, a no-op unless you maintain mirrors) and, **if [gitleaks](https://github.com/gitleaks/gitleaks) is installed, an automatic secret scan** of your staged changes that blocks on a finding (no scanner installed → silent; `status.sh` recommends one). Bypass an individual commit with `git commit --no-verify`; see `.sumela/rules/security_protocol.md` for secret governance. Disable just the secret scan with `SUMELA_DISABLE_SECRET_SCAN=1`.

**Not on GitHub Actions?** The check is just one script — wire it into your CI:

```yaml
# GitLab CI (.gitlab-ci.yml)
sumela-validate:
  image: ubuntu:latest
  before_script: [ "apt-get update -qq && apt-get install -y -qq git python3" ]
  script:
    - bash scripts/validate-structure.sh --check-placeholders
    - bash scripts/sync-mirrors.sh --check
```

```yaml
# Azure Pipelines
- script: bash scripts/validate-structure.sh --check-placeholders
  displayName: SumelaOS Validate
- script: bash scripts/sync-mirrors.sh --check
  displayName: SumelaOS Mirror Drift Check
```

### Upgrading SumelaOS (core vs overlay)

The framework evolves. To pull CORE improvements without clobbering your project's
OVERLAY (your AGENTS.md, stack rules, wiki, registries, governance/CI choices and
`.sumela/local.md`), have your agent upgrade it: see
[Upgrading with an agent](#upgrading-with-an-agent). It follows the new release's
`scripts/sumela-migrations/README.md` and runs that release's updater, never the copy in
your project. In an agent's shell the updater only plans; the plan is applied after you
approve it:

```bash
# <tmp> is a clone of the new release, checked out at its tag
bash <tmp>/scripts/update.sh --source <tmp> --plan     # dry run: writes only .sumela/.upgrade/
powershell -NoProfile -File <tmp>/scripts/update.ps1 -SourceDir <tmp> -Plan   # Windows: the same updater, through Git Bash
# (blocked by the execution policy? see step 0 of that README)
```

- **CORE** (refreshed): `sumela-prompt.md`, `skills/`, `git-hooks/`, the seven
  universal rules, `scripts/*`, `docs/second-brain/template/`, and installed
  memory-plugins. Version-gated on `.sumela/VERSION`. Each file is decided against
  the release you have: a file you never changed is updated, your own changes are kept
  or merged in, and where yours and the release's overlap the file waits for your
  decision, your copy untouched.
- **OVERLAY** (never overwritten): `AGENTS.md`, `RULE_REGISTRY.md`, `SKILL_REGISTRY.md`,
  your stack rules (`backend_standards.md`, …, `operational_excellence_maintenance.md`),
  `docs/second-brain/wiki/*`, `.sumela/local.md`, `.gitignore`/`.gitattributes`,
  IDE pointers, CODEOWNERS, CI workflow. With your consent, an upgrade only adds the
  framework's missing `.gitignore` lines (the updater) and copies changed skill descriptions
  into `SKILL_REGISTRY.md`; the v0.20.0 upgrade also adds LF lines for the framework's scripts
  and hooks to `.gitattributes` (migration step 0.20.0-02, not the updater). The v0.20.1 upgrade
  adds one for the wiki and two for framework tables, and refreshes the framework's text in
  `AGENTS.md`, the CI workflow and the maintenance rule, only where it is still exactly as the
  framework wrote it (steps 0.20.1-01, -02, -08 to -11).
- `update.sh` also offers to refresh your **live** `docs/second-brain/wiki/_SCHEMA.md`
  from the updated template (diff + consent) — no manual copy needed.
- After an update that added/removed skills or rules, reconcile the registries
  (`/initSumela`'s registry step or `/evolve`) so `SKILL_REGISTRY.md` / `RULE_REGISTRY.md`
  match what's on disk.

**IDE mirrors:** if some IDE entrypoints carry the prompt body verbatim, list them in
`.sumela/mirrors.conf` (copy `.sumela/mirrors.conf.example`) and run
`scripts/sync-mirrors.sh` to regenerate them from `sumela-prompt.md` (`--init` scaffolds
a missing one). Pre-commit and CI run `sync-mirrors.sh --check` to fail on drift.

### Upgrading with an agent

Give your agent this one line, with the version you want:

> Upgrade SumelaOS to vX.Y.Z: fetch the release into a temporary clone, read
> `scripts/sumela-migrations/README.md` there, and follow it. Show me the plan first, ask
> before each consent step, verify every step, and open one PR.

**On Windows, first:** install Git for Windows; the PowerShell updater runs the bash updater
through its Git Bash. If Windows PowerShell blocks scripts (the default on Windows clients; see
`powershell -NoProfile -Command Get-ExecutionPolicy -List`, since pwsh 7 keeps a policy of its
own), the agent runs the bash commands through Git Bash, or asks you to allow `RemoteSigned` for
your user in Windows PowerShell. It never uses `-ExecutionPolicy Bypass`.

**What it asks you.** The agent works in a separate worktree on a new upgrade branch, and asks
before every step that changes something:

- which branch to start from, the prefix for the branch name, and where the worktree goes (by
  default next to your checkout, outside it);
- before undoing a commit in which an older updater stamped this release (see below);
- once for the whole plan, after showing it to you and before anything is written;
- for each instruction file (a skill, a rule, the prompt) where your changes were merged with
  the release's: it shows the result against your copy and against the release's;
- for each file that waits for you: keep yours, take a merge you edited, or take the
  release's copy (you type its path to confirm); for a retired file you had changed, keep it,
  or drop it once your lines are moved to its successor (you type its path to confirm);
- separately for your live `_SCHEMA.md`, and before syncing skill descriptions in
  `SKILL_REGISTRY.md` (security-related skills are named);
- before re-syncing the IDE mirror files listed in `.sumela/mirrors.conf`;
- for v0.20.0, before adding LF lines for the framework's scripts and hooks to
  `.gitattributes`; for v0.20.1, before each change to `AGENTS.md`, `.gitattributes` and the CI
  workflow, with the old and the new text;
- before the commit and the pull request. Nothing is pushed to your base branch.

After the merge, each developer's next session offers that developer's own steps. For v0.20.1:
which branches work is merged into, the short name their task records carry, and importing the
ground rules of work in flight into task records, branch by branch.

The Qdrant memory collections are not a step of the upgrade. When the install holds the
qdrant-session-memory plugin, the plan's `Memory:` line says so: each developer's next pull or
checkout (the post-merge and post-checkout hooks) migrates that developer's local collections
once, and the line names the command that does it now on the machine that ran the plan.

**How you know it worked.** Every step is checked by what it produced, and a failed check
stops the run until it is fixed. At the end `update.sh --verify-applied` prints
`verified: upgrade complete <version>`, the structure validation passes, and the pull request
carries the plan summary and each check's output.

**Undoing it.** Before the pull request is merged, the agent rolls the steps back in reverse
order (`sumela-migrate rollback <id> --confirmed-by-user`); rolling back the first step
removes the upgrade worktree and its branch. After the merge, `git revert -m 1 <merge commit>`
undoes it. **Except v0.20.0, which rolls forward:** reverting it brings back the old updater,
which overwrites your changes. Fix forward with a patch release instead.

**Never run an older `update.sh` (or `update.ps1`)**, including the copy in your project:
always the release clone's, `bash <tmp>/scripts/update.sh --source <tmp>`. An older `update.sh`
from v0.7.2 on, run against v0.20.0 or newer, only writes a plan; an `update.sh` before v0.7.2
or an older `update.ps1` still overwrites the files you changed and stamps VERSION. If one ran,
the agent's procedure covers each case (step 8 of the release's
`scripts/sumela-migrations/README.md`):

- **Not committed.** The agent's `plan` says so and plans from what is committed. The agent
  shows you `git status --short -- .sumela scripts docs/second-brain/template` and, on your
  yes, sets those writes aside from the install root (the directory that holds `.sumela/`). The
  stash may hold changes of yours too, so it is never dropped without your yes:

  ```bash
  git stash push --include-untracked -m "SumelaOS writes before the upgrade to vX.Y.Z (may hold your own changes)" -- .sumela scripts docs/second-brain/template
  ```

- **Committed, at this release's version.** Nothing to do by hand. The agent's `plan --source`
  notices the VERSION commit that came without the procedure (no
  `.sumela/migrations-applied/*@<version>` ledger is committed) and plans the repo steps from the
  version before it. In the upgrade worktree the agent shows you the `git revert` that undoes that
  commit and runs it on your yes; the later steps wait until that undo is committed. The undo
  keeps the paths that commit changed outside SumelaOS. An IDE mirror file listed in
  `.sumela/mirrors.conf` goes back with the prompt it mirrors only when that commit changed it
  within its marked block alone; when the commit also changed it outside that block, the mirror
  is kept too, and a file of yours that a later commit deleted or renamed stays as you committed
  it. If git reports a conflict (a file changed since that commit), the agent shows it to you and
  resolves it as you choose. The upgrade then merges your changed files with the
  release as any upgrade does, and the pull request carries the undo and the upgrade. Only the
  release clone's file list tells SumelaOS's paths from your own, so while that clone is missing
  or unreadable no undo is shown; the agent runs `plan` again, which clones a missing release
  clone again, and then shows the undo. The upgrade worktree never undoes a commit it made
  itself after its apply step, also after its pull request is merged: if such a commit was made
  without its ledgers, the agent shows you the missing ledgers and commits them on your yes
  instead. If an older updater's commit comes into the upgrade branch while the upgrade runs
  other than by a commit made there (the upgrade branch merges your base, or a remote copy of it
  such as `origin/main`, or is rebased onto one, after a teammate's older updater committed
  there), or by a commit made there before the apply step (a squash merge or a cherry-pick of
  it), the agent shows you that commit's undo, and names the other choice in case the upgrade
  made that commit itself; you choose. If such a commit comes in once the upgrade branch has
  reached the release, by a merge (the host's "Update branch" on the pull request with a merge
  commit, then a pull) or a rebase (`git pull --rebase`, the host's "Update with rebase"), the
  agent shows you the checkout that puts back the upgrade's copies of the SumelaOS files it
  brought (for a file the upgrade left alone, your base's copy from before that commit, your
  team's changes to it included), and runs it on your yes; a file both the upgrade and your base
  changed it shows you to combine. Bring your base into the upgrade branch only by a merge: once
  the branch has reached the release, a squash merge or a cherry-pick of such a commit is not
  detected.
- **Committed, at an older version than this release.** From v0.20.0 on, the agent's
  `plan --source` notices it, plans that version's steps again, and names each file of yours the
  commit overwrote (your live `_SCHEMA.md` included) with the command that brings it back. Below v0.20.0 it is not detected, so
  tell the agent about it. When files are named and you want them back, or
  the version was below v0.20.0, the agent runs, before the upgrade's plan is applied,
  `bash <tmp>/scripts/update.sh --source <tmp> --recover-forks` (PowerShell: `-RecoverForks`),
  adding the `--from <parent>` that `plan` printed, if it printed one. This plans bringing your
  changed files back from before that commit. It shows you that plan, applies it with
  `--apply-plan` once you agree (a file that waits is settled with `--resolve`), and commits.

After the upgrade's pull request is merged, the agent runs `plan` once in the main checkout. It
says so if the merge itself lost one of your changed files.

### Wiki Hygiene Rules

- **Never delete pages** — archive them (`wiki/archive/`).
- **Never overwrite contradictions** — note them explicitly (see `_SCHEMA.md` Section 9).
- **Keep `_INDEX.md` a catalog** — one line per page, ≤200 B; ≤8,000 B in all. Specs, plans, session summaries and tasks get no line: `sumela-wiki.sh catalog` lists them.
- **Never edit a task record or focus file by hand** — `sumela-wiki.sh task` and `team` write them (see `_SCHEMA.md` Section 19).
- **Update frontmatter `date_updated`** on every page edit.

---

## 10. Scale Path — Four-Tier Memory Stack

Tier 3 (the wiki tool) and Tier 4 (grep) need nothing installed and work at any size. When to add Tier 1 (Qdrant) or Tier 2 (Graphify) is one table: `_SCHEMA.md` Section 16.

To activate Tier 1 (Qdrant semantic session memory):
1. Install Qdrant locally (`docker run -p 6333:6333 qdrant/qdrant`) and Ollama with `qwen3-embedding:0.6b`.
2. `pip install qdrant-client requests` in your project's Python env.
3. Run `.sumela/memory-plugins/qdrant-session-memory/scripts/setup-qdrant.py` once to create collections.
4. Each session-end, agent runs `.sumela/memory-plugins/qdrant-session-memory/scripts/session-ingest.py <summary.md>` (auto-invoked by `context-handoff` and `finishing-a-development-branch`).

To activate Tier 2 (Graphify structural search):
1. Install `graphify` CLI: `uv tool install graphifyy` (PyPI package `graphifyy` — see [graphify repo](https://github.com/safishamsi/graphify)).
2. Run `/graphify .` in your IDE or `graphify update .` in terminal (AST-only, no API key) to seed `graphify-out/graph.json`.
3. Optional: `graphify hook install` for auto-rebuild on commit.
4. After each commit, agent invokes `scripts/auto-update-memory.py` (auto via `finishing-a-development-branch`).

**Routing rules** for which tier handles which query type live in the `using-second-brain` skill, not in this guide — keep skill as single source of truth.

---

## 11. Plugin Activation

Memory plugins are optional add-ons that enhance agent recall. Each plugin is a self-contained package under `.sumela/memory-plugins/<name>/` with its own `SKILL.md`, scripts, and dependencies.

### Enabling a Plugin After Initial Setup

1. **Install dependencies:**
   ```bash
   pip install -r .sumela/memory-plugins/<plugin-name>/requirements.txt
   ```

2. **Register in `SKILL_REGISTRY.md`** — add a `<skill>` entry before the closing `</available_skills>` tag:
   ```xml
   <skill activation="lazy">
   <name><plugin-name></name>
   <description>Memory plugin — see `.sumela/memory-plugins/<plugin-name>/SKILL.md` for routing and prerequisites.</description>
   <path>.sumela/memory-plugins/<plugin-name>/SKILL.md</path>
   </skill>
   ```

3. **Ensure external services are running** (Qdrant, Ollama, graphify CLI — see plugin's `README.md`).

4. **Run the plugin's setup script** (if available):
   ```bash
   python .sumela/memory-plugins/<plugin-name>/scripts/setup-qdrant.py
   ```

The `setup.sh` / `setup.ps1` script automates steps 1-2 for all selected plugins during initial setup.

### Disabling a Plugin

1. Remove the plugin's `<skill>` entry from `.sumela/SKILL_REGISTRY.md`.
2. Optionally remove the plugin directory from `.sumela/memory-plugins/`.
3. The agent degrades gracefully — queries fall through to the next tier.

### Plugin Health Check

| Plugin | Verify Command | Expected Output |
|---|---|---|
| `qdrant-session-memory` | `python .sumela/memory-plugins/qdrant-session-memory/scripts/query-qdrant.py "test" --limit 1` | JSON results (may be empty if no sessions ingested yet) |
| `graphify-code-graph` | `python .sumela/memory-plugins/graphify-code-graph/scripts/query-graph.py "main" --depth 1` | Callers/callees list or "No matches" |

If either command fails with a connection error, check that the external service (Qdrant on `localhost:6333`, graphify CLI on PATH) is running.

### Indexing extra doc dirs (beyond the wiki)

By default the Qdrant `wiki_pages` Tier-1 index covers only `docs/second-brain/wiki/`. If your project keeps authoritative reference docs elsewhere in the repo (architecture docs, ADRs, API references), list those directories so their `.md` files are ingested into the **same** index — on the same pull-time/background terms as the wiki, without copying them into the wiki (which would drift).

This is a **mechanism with an empty default**: SumelaOS ships no paths; you supply your own, project-owned, in either place (env wins when set non-empty):

1. **`.sumela/ingest.conf`** (tracked, shared with your team) — one repo-relative dir per line; `#` comments and blank lines ignored. Copy the shipped `.sumela/ingest.conf.example` to get started:

   ```bash
   cp .sumela/ingest.conf.example .sumela/ingest.conf
   # then edit, e.g.:
   #   docs/architecture
   #   docs/adr
   ```

2. **`EXTRA_INGEST_DIRS`** env var (comma- or colon-separated) — for a shell/CI override; takes precedence over the file when set non-empty.

Rules (enforced; invalid entries are skipped with a warning, never fail a pull):

- **Repo-relative only** — no absolute paths, `~`, `..`, globs, or drive letters; anything that escapes the repo root (symlink targets included) is rejected.
- **Docs only** — only `.md` files are ingested; the code corpus (`code_chunks`) is untouched.
- **Trust note** — `.sumela/ingest.conf` is tracked, so a path you add will be background-ingested on every teammate's pull. Treat adding a path like adding a git hook; in **team mode**, protect the file via `CODEOWNERS`.

`scripts/status.sh` (and `status.ps1`) list the resolved extra dirs under **Memory plugins**, so you can confirm what is configured. `update.sh` never overwrites `.sumela/ingest.conf` — it is project overlay, not framework core.

> **Survival across updates:** `scripts/update.sh` ships `.sumela/ingest.conf.example` and the resolver, but never touches your `.sumela/ingest.conf` (it is not in the core manifest). If you adopted SumelaOS before this feature, just create `.sumela/ingest.conf` by hand using the format above.

---

## 12. Troubleshooting

### Agent doesn't read `AGENTS.md`

- **Cause:** IDE pointer file missing or misconfigured.
- **Fix:** Verify the pointer file exists for your IDE (Section 6). Ensure it contains the directive to read `AGENTS.md`.

### Two improvement-queue entries with the same ID

- **Cause:** Extremely rare random-suffix clash in `IMP-YYYYMMDD-<short>` (there is no
  shared counter to desync — concurrent captures create separate files). Typically
  surfaces as a git **add/add conflict** on the same `IMP-*.md` path during merge.
- **Fix:** Rename one entry file to a fresh `IMP-YYYYMMDD-<short>` and update its `id:`
  frontmatter to match, then re-add. IDs are the filename; never reuse one.

### Wiki pages have no frontmatter

- **Cause:** Page created without following `_SCHEMA.md` template.
- **Fix:** Add YAML frontmatter per `_SCHEMA.md` Section 3. Run lint to catch all non-conforming pages.

### `_SEARCH_INDEX.md` out of sync with `_INDEX.md`

- **Cause:** Pages added to one but not the other.
- **Fix:** Run `sumela-wiki.sh lint`: it names each page without an index line and each row that repeats a page. Then add the missing `_SEARCH_INDEX.md` rows; the `using-second-brain` LINT operation compares the two files.

### `setup.sh` / `setup.ps1` reports missing files

- **Cause:** Incomplete template copy or directory structure.
- **Fix:** Re-copy missing files from template. Check that `.gitkeep` files are present in empty directories.

### Agent creates duplicate wiki pages

- **Cause:** The agent did not look for an existing page first.
- **Fix:** Before creating a page, run `sumela-wiki.sh catalog index` and `sumela-wiki.sh search "<terms>"`, and update the page they find. Do not add `_INDEX.md` to the files read at session start.

### Brownfield adoption: agent guesses incorrectly

- **Cause:** Insufficient codebase analysis or skipped user confirmation.
- **Fix:** All inferred content must be marked with `<!-- INFERRED FROM CODE, NEEDS CONFIRMATION -->`. The agent must ask the user to confirm before finalizing. Use `/evolve` to review and correct.

---

## 13. Monorepos & Multiple Installs

SumelaOS can live at the repo root **or** in a subdirectory, and a single repo can host several installs. Setup handles each case automatically — you never edit `core.hooksPath` by hand.

### Single install in a subdirectory

Install SumelaOS in `packages/app/` (a `.sumela/` there) and run setup from that directory. Setup wires `core.hooksPath` to the **repo-root-relative** path (`packages/app/.sumela/git-hooks`), and the hooks **self-anchor** to their install dir — so pre-commit validation, mirror-drift, and the secret scan run against *that* subtree. (Earlier versions assumed SumelaOS sat at the git root and silently did nothing in a subdir.)

### Multiple installs in one repo (`packages/app` + `packages/api`)

`core.hooksPath` can hold only one path, so the second `setup` run **auto-promotes to a dispatcher**: it creates `.sumela-hooks/` at the repo root (three small hook scripts + an `installs` list) and points `core.hooksPath` there. On every git event the dispatcher runs the matching hook in **every** registered install; pre-commit fails if *any* install's checks fail, so none is silently skipped.

- **Commit `.sumela-hooks/`** so teammates share the dispatcher. Each developer still runs `setup` once locally to set their own `core.hooksPath` (hooks are never shared by git).
- Adding a third install later just appends it to `.sumela-hooks/installs`.

### Org-shared rules (`.sumela-shared/rules/`)

Rules every package must obey shouldn't be copy-pasted into each install. Put them **once** in `.sumela-shared/rules/*.md` at the repo (or monorepo) root. Setup then runs `sync-shared-rules.py` (an agent-run upgrade does not: after one, run `python3 scripts/sync-shared-rules.py`), which for each install:

- copies each shared rule into `<install>/.sumela/rules/<name>.md` (with a managed-marker header — edit the **source** in `.sumela-shared/rules/`, then re-sync; never edit the copy);
- registers it in that install's `RULE_REGISTRY.md` as a **universal** rule (`applies_phases="all"`), so the normal rule loader picks it up in every phase — no phase/stack judgement needed.

`scripts/status.sh` reports shared-rule drift, and `python3 scripts/sync-shared-rules.py` (or re-running `setup.sh`) brings an install back in sync. A shared rule whose source is later removed is **reported, not auto-deleted** (retire it and its registry entry by hand). Project- and stack-specific rules still belong in each install and go through `/evolve`.

Resolution is **nearest-ancestor**: each install uses the closest `.sumela-shared/rules/` above it. A nested `.sumela-shared/` (e.g. under `packages/`) **shadows** the monorepo-root one for the packages beneath it — there is no inheritance/merge across levels, so keep shared rules at a single level unless you intend that override.
