# Contributing to SumelaOS

Guidelines for adding skills, rules, memory plugins, and improving the framework.

## Adding a New Skill

1. **Create the skill directory:**
   ```bash
   mkdir -p .sumela/skills/<skill-name>
   ```

2. **Write `SKILL.md`** following the format defined in the `writing-skills` skill (`.sumela/skills/writing-skills/SKILL.md`). Required sections:
   - `<skill_header>` — name, description, triggers
   - `<prerequisites>` — what must be true before loading
   - `<execution_workflow>` — step-by-step procedure
   - `<output_format>` — what the agent produces
   - `<error_handling>` — failure modes and fallbacks

3. **Register in `SKILL_REGISTRY.md`** — add a `<skill>` entry under `<available_skills>`:
   ```xml
   <skill activation="lazy">
   <name>your-skill-name</name>
   <description>The skill's frontmatter description, byte for byte.</description>
   <path>.sumela/skills/your-skill-name/SKILL.md</path>
   </skill>
   ```
   Use `activation="eager"` only for session-start skills (rare — most skills are `lazy`).
   The `<description>` must equal the `description:` in the skill's frontmatter byte for byte
   (without its outer quotes): it is what the dispatcher routes on.
   `bash scripts/sumela-registry-parity.sh --check` compares them, and `validate-structure.sh`
   runs it (a failure in this repository); `--sync` copies a frontmatter description into its
   registry entry.

4. **Validate:**
   ```bash
   bash scripts/validate-structure.sh
   ```

## Adding a New Rule

1. **Create the rule file:**
   ```bash
   # For universal rules:
   touch .sumela/rules/your-rule-name.md

   # For stack-specific rules:
   touch .sumela/rules/templates/your-rule-name.md.best-practice
   touch .sumela/rules/templates/your-rule-name.md.empty
   ```

2. **Follow the rule format** — see existing rules in `.sumela/rules/` for structure. Include:
   - Rule name and scope
   - Concrete directives (not guidelines — rules are enforceable)
   - Examples of correct and incorrect patterns

3. **Register in `RULE_REGISTRY.md`** — add a `<rule>` entry under `<available_rules>`:
   ```xml
   <rule activation="universal" applies_phases="all">
   <name>your-rule-name</name>
   <description>When to load this rule and what it enforces.</description>
   <path>.sumela/rules/your-rule-name.md</path>
   </rule>
   ```

4. **Update `<phase_to_rule_matrix>`** — add your rule to the appropriate phase rows.

5. **Validate:**
   ```bash
   bash scripts/validate-structure.sh
   ```

## Creating a Memory Plugin

1. **Create the plugin directory:**
   ```bash
   mkdir -p .sumela/memory-plugins/<plugin-name>/scripts
   ```

2. **Write required files:**
   - `SKILL.md` — routing triggers, commands, prerequisites (same format as skills)
   - `README.md` — setup instructions, configuration, troubleshooting
   - `requirements.txt` — Python dependencies (one per line)
   - `scripts/` — executable scripts the agent invokes

3. **Register in `SKILL_REGISTRY.md`** — add a `<skill>` entry pointing to the plugin's `SKILL.md`:
   ```xml
   <skill activation="lazy">
   <name>your-plugin-name</name>
   <description>The plugin's SKILL.md frontmatter description, byte for byte.</description>
   <path>.sumela/memory-plugins/your-plugin-name/SKILL.md</path>
   </skill>
   ```
   The same parity rule applies as for skills. When `setup` or `setup-memory` installs a
   plugin in a project, it registers it by copying the frontmatter description
   (`sumela_registry_register_plugin` in `scripts/lib/sumela-registry.sh`, and its PowerShell
   twin), so write the routing text there.

4. **Test the health check** — document a verify command in `README.md` that users can run to confirm the plugin works.

## Framework Rules

These hold for every change to the framework itself:

- **New names.** Every new file under `scripts/` carries the `sumela-` prefix, and every new
  directory under the wiki the `_` prefix. A generic name can collide with a project's own
  `scripts/` file or wiki page, and the updater would then treat the project's file as
  framework core. Every framework shell script must resolve to LF under
  `scripts/lib/sumela-gitattributes.list` (a `sumela-` name already does;
  `tests/test_setup_gitattributes.sh` checks it); a line added there needs a migration step for
  existing installs.
- **Tests are discovered.** `tests/smoke.sh` runs every `tests/test_*.sh`, `test_*.py` and
  `test_*.ps1` it finds: add a suite there, with no edit to `smoke.sh`.
- **Instruction text is never silently lost.** In a skill, a memory plugin's `.md` files, a
  core rule, `.sumela/sumela-prompt.md`, `AGENTS.md.template` or the wiki `_SCHEMA.md`, every
  removed non-blank line needs a move row, or a retirement row giving its reason and any
  replacement, under `tests/normative/`.
  `python3 -I tests/test_normative_floor.py --suggest <slug>` prints the skeleton rows for a
  unit (`context-handoff`, `sumela-prompt`, ...).
- **The wiki tool.** `sumela-wiki` lives in `.sumela/skills/using-second-brain/scripts/`: a
  dispatcher and one module per subcommand in `lib/wiki-<name>.sh`, whose header is the contract of
  record. A read-only subcommand has a PowerShell twin that prints the same bytes
  (`tests/test_wiki_twins.sh`); one that writes runs its bash module through Git Bash, so there is
  one write path. Every reader accepts CRLF; every write goes through a temporary file, a check, a
  rename and a read-back. bash 3.2, POSIX awk under `LC_ALL=C`, Windows PowerShell 5.1.
- **Releases.** A release adds merge pins (`scripts/lib/sumela-merge-pins/`, see its README)
  for every CORE instruction file whose behavior it changes, and ships its upgrade notes in
  `scripts/sumela-migrations/` through the notes lint and the end-to-end run
  (`bash scripts/sumela-migrate.sh lint`, `bash tests/test_migration_notes.sh`). Its
  `(vX.Y.Z)` CHANGELOG bullet names the retirement counts that
  `test_normative_floor.py --summary` prints. It goes out as `vX.Y.Z-rc.N` first; the final
  `vX.Y.Z` tag follows once the candidate is verified.

## PR Process

1. **Fork** the repository.
2. **Create a branch** from `master`:
   ```bash
   git checkout -b feat/your-skill-name
   ```
3. **Make your changes** — skills, rules, or plugins.
4. **Validate structure:**
   ```bash
   bash scripts/validate-structure.sh
   ```
5. **Commit** with Conventional Commits format:
   ```
   feat(skill): add your-skill-name
   fix(rule): correct phase matrix for backend_standards
   docs(plugin): update qdrant setup instructions
   ```
6. **Open a PR** against `master` with:
   - Description of what the skill/rule/plugin does
   - Which triggers or phases it covers
   - Any new dependencies or prerequisites

## Code of Conduct

Be constructive. Assume good intent. Focus on making the framework better for all agents and users.

## Questions?

Open an issue or start a discussion in the repository.
