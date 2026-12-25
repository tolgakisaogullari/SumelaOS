---
name: finishing-a-development-branch
description: "Use when implementation is complete and all code review is approved - to commit staged changes, integrate the branch, and update the Second Brain."
---

<execution_workflow>
Execute these steps strictly in sequence. DO NOT announce the skill.

1. PRE-FLIGHT TEST & SECURITY CHECK (ADAPTIVE):
   - Run the project's test suite (e.g., `npm test`, `pytest`, `cargo test`) to ensure NO existing tests are broken (Regression Check).
   - If TDD Mode was Enabled: Verify all newly written tests pass.
   - If TDD Mode was Skipped: Verify that the project successfully builds/compiles, AND ensure any required security tests (from `secure-coding-standard`) pass successfully.
   - If ANY required test or build FAILS: Show failures to the user and STOP. Do not proceed to Step 2.
   - If tests/build PASS: Proceed to Step 2.

2. MANDATORY COMMIT (THE CHECKPOINT):
   - Run `git status` to check for uncommitted/staged changes.
   - CRITICAL REVIEW GATE — **check the artifact, do not trust your own recollection.** `requesting-code-review` Step 6c writes a report to the main checkout's `.sumela/reviews/`. Validate it against `requesting-code-review/review-report.md` → `<how_a_gate_checks_it>` — every numbered check, in order. Note that `user_decision: proceed` waives a non-`Yes` verdict but NEVER a stale `reviewed_state`. Any failure → STOP and run `requesting-code-review`.
   - Why an artifact and not a memory check: a gate that asks the agent whether it remembers running the review is a gate the agent can pass by being wrong. The report is the evidence; the hash is what makes it non-forgeable by drift.
   - If this task's spec or plan is still untracked (`git status --short docs/second-brain/artifacts/`) and the user has not declined to commit it, tell the user that committing it now means the review has to run again; on their yes commit it by path BEFORE the code, never with it (`git add -- <files> && git commit -m "docs: spec and plan of <key>" -- <files>`), then run `requesting-code-review` again. On a no, leave it untracked.
   - Commit the approved STAGED changes using a descriptive, conventional commit message (e.g., `git commit -m "feat: implement [feature] based on plan"`). If critical security mitigations were applied, mention them briefly in the commit body.
   - Right after it run `review-tree --head` and compare it with the report: a difference (a hook rewrote files) means STALE.
   - NEVER merge or push without committing the approved work first.
   - Memory files (`wiki/_tasks/`, `wiki/_team/`, `session-summaries/`) are never in this commit: `git restore --staged -- <path>` any that are staged. Step 4b commits them.

3. DETERMINE BASE:
   - Identify base branch silently (`git merge-base HEAD main` or `git merge-base HEAD master`).

4. PRESENT OPTIONS:
   - PRE-FLIGHT: Before presenting options, check if the current feature branch is already merged into base (e.g., via fast-forward performed outside this skill). Run `git merge-base --is-ancestor <current-feature-branch> <base-branch>` silently. If it returns true (0), the branch is already merged. In this case, SKIP Options 1-4 selection and proceed to Step 4b, then Step 7 (Memory Verification). Do NOT ask the user to choose; the merge is already a fact. Already merged: run Step 4b anyway; its memory commit goes on a new docs-only branch cut from the base and is offered as a pull request (confirm-then-do). Declining leaves the record active, and the digest reports it as a zombie until it is closed.
   Present EXACTLY these 4 options to the user. Do not add any explanations or conversational filler:
   "Implementation, tests, and security reviews complete. Changes are committed. What would you like to do?
   1. Merge back to <base-branch> locally AND update Second Brain
   2. Push, create a Pull Request AND update Second Brain
   3. Keep the branch as-is (I'll handle it later)
   4. Discard this work"
   Wait for user selection.

4b. CLOSE-OUT (after the user picks an option, BEFORE any merge, push, branch deletion or worktree removal), in three parts.
   **A. THE TASK RECORD.** Skip every `task` command and question when the branch has no record — `sumela-wiki.sh task show --task <key>`, or without `--task` when no key is known, exits 3 with "no record" — but not the docs-only branch below, nor parts B and C.
   - READ `.sumela/skills/using-second-brain/task-records.md` first if it is not in context this session.
   - Already merged, or Option 4 (show Step 5's warning and get the typed `discard` FIRST): a memory commit on this branch would be lost. Commit pending memory files here by pathspec, then ask: "Keep this work's memory on a docs-only branch, pushed as a pull request?"
     - Yes → `git switch -c docs/memory-<key, or a short name> <base-branch>`, `task attach --task <key> --copy <feature-branch>`, `task merge --task <key> --from <feature-branch>` ("nothing to merge" is fine), and `git checkout <feature-branch> -- <each summary its ## Sessions lists>` (they join the memory commit). Run the rest of this step there (already merged: as for Option 1), then push that branch and open the pull request. Option 4: Step 6 removes the worktree although it now holds that branch.
     - No → already merged: skip the rest of this step and tell the user that nothing was recorded. Option 4: close out here, and tell the user that the record, the summaries and any AD recorded now are deleted with the branch.
   - Option 1 or 2: ask ONCE: "Is task <key> complete, or does it continue on another branch?"
     - Continues → `task continue --task <key> "<where the next branch picks up>"`. The status stays `active`; nothing is promoted or retired.
     - Complete → (a) `task show --task <key> --open-items`, and re-check every open rule and decision with `context-handoff` Q2. When it ends with a `(copies: …)` line, read `task show --task <key> --copies` before any promotion ask: a decision declined or superseded on another copy still shows as a candidate here; never offer it as one. Project-wide items → ONE batched operation-5 ask: "These N decisions look project-wide: record as ADs? [all/pick/none]"; one at a time, number it with `sumela-wiki.sh entry architecture-decisions --next-id` and write it, then record the outcome with `task home D<n> AD-NN` or `task home D<n> "AD declined (<date>)"`. Conventions and runbook facts → item 1b's offer (part B), made now, or `task home D<n> "wiki candidate (deferred)"`. Items about how the agent works → ONE batch of `/evolve` signals. The rest retire with the record. (b) Record this session's notes (`task note`) NOW, because a note written after `task close` reopens the record; then the EXPERIENCE ROLL-UP (part B). (c) `task close <key> --promoted … --retired … --carried …`.
   - Option 3: `task set --task <key> --status paused`. Nothing else is asked, promoted or retired.
   - Option 4: the same close-out as "Complete", ending with `task close <key> --abandoned`; the promotion ask is included, because a discarded branch can still hold project decisions.
   **B. THE WIKI (Options 1 and 2, and already merged; with or without a record) — CODE-COMMIT INGEST:** make these edits NOW, so they reach the same merge or pull request as the code.
   - CRITICAL SKILL LOAD: Before proceeding with the update, you MUST explicitly ensure the `using-second-brain` skill is loaded in your context. If you haven't read it in this session, read `.sumela/skills/using-second-brain/SKILL.md` now. Then read `docs/second-brain/wiki/_SCHEMA.md` (it is NOT pre-loaded at session start; the agent loads it automatically here, before any wiki write, without waiting for user input).
   - Execute this 8-item CODE-COMMIT INGEST checklist in order. Skipping any applicable item is a violation:
     1. **Core: `active-project-context.md`** - revise current state IN PLACE only when TEAM-level state changed; delete completed team lines; never add per-branch or per-developer lines (those live in the task record and the focus file); leave a legacy `## Active Work` section alone.
     1b. **Overlay: topic page** - for each convention or runbook fact this task produced (from part A, or a `wiki candidate (deferred)` line in the record), OFFER to add it to its curated topic page as one line in the page's existing structure; on a yes, revise in place and add the spec to the page's `## Sources`. Never create a page for it without asking.
     2. **Overlay: domain/entity page** - if the project has `domain-entities.md` (or equivalent) and new domain entities/value objects were introduced, update it following `_SCHEMA.md` and the existing page structure.
     3. **Overlay: API/interface registry** - if the project has `api-registry.md` (or equivalent) and APIs, public interfaces, CLIs, events, or contracts changed, update it following `_SCHEMA.md` and the existing page structure.
     4. **Core: `architecture-decisions.md`** - if any architectural decisions were made (new pattern, library swap, layer change), add a new AD entry using the **Entry shape** documented at the top of that page (`## AD-XX`, then `**Status:** accepted` / `**Date:**` / `**Superseded by:** —`, then Decision → Context → Alternatives → Outcome).
        - **Repair the page first** — the same three checks as `using-second-brain` operation 5, done mechanically with NO consent prompt (that ASK governs capturing a DECISION mid-conversation, not materializing the page, and this item is already mandatory and non-interactive):
          - **Absent** → create it from `docs/second-brain/template/wiki/architecture-decisions.md.template`, substituting `{{project_name}}` / `{{date_created}}`, and add its `_INDEX.md` + `_SEARCH_INDEX.md` rows.
          - **Present but unlinked** → add those index rows.
          - **Present but in the pre-0.18 shape** (`## AD-` entries, no `## Decisions` section, no per-entry `**Status:**`) → run the one-time migration in operation 5: wrap the existing entries in the `## Conventions` + Entry-shape + `## Decisions` scaffold, keep every entry byte-identical, and drop the now-exempt `decision_id`/`decision_status` page frontmatter.
        - **Then promote what a `context-handoff` deferred.** For a branch with a task record, part A already asked and recorded each outcome in the record, so this item writes no AD the user did not approve there and NEVER promotes from summary copies; for a branch without one, `AD candidate (deferred)` lines in its summaries are promotable — the user was never asked. Two markers are NOT: `AD declined` means the user was asked and refused, and the v0.18.0 spelling `AD candidate (not yet filed)` covered BOTH refusal and deferral, so neither can be written from this non-interactive step without risking turning a refusal into a silent write. Leave those in place and tell the user they need a decision, which operation 5's ask will take.
     5. **Core: `tech-debt-and-known-issues.md`** - add TD entries for deferred work, mark resolved ones using the page's existing convention.
     6. **Overlay: history/archive page** - if this commit closes a sprint, milestone, or release and the project has `wiki/archive/sprint-history.md` (or equivalent), add a compact row following `_SCHEMA.md` and the existing table structure. Do NOT hardcode project-specific columns; copy the page's established format.
     7. **Core: `_LOG.md`** - append ONE `code-commit` entry: `## [date] code-commit | <branch> — <summary>`, at most 6 bullets and 1,500 B. Format is enforced by `_SCHEMA.md`.
     8. **Core: `_SEARCH_INDEX.md`** - one row per CURATED page modified or created in items 1–6, updated in place; never a row for summaries, task records or focus files. Format is defined in `_SCHEMA.md`.
   - **EXPERIENCE ROLL-UP (batch, end of task).** Gather the task record's `## Agent Notes`, struck ones included,
     AND the `## Notes for the Next Session` of every summary listed in its `## Sessions` (without a
     record: this task's summaries) — including notes earlier handoffs carried forward. Most are
     task-local and die here, correctly. For the ones that GENERALIZE beyond this task (a tooling
     quirk anyone will hit, an approach that reliably fails, a standing way this user wants to work),
     file them as `/evolve` signals in ONE batch per `<signal_capture>` rules, then say how many you
     filed. Do this HERE, not at handoff: a signal sits `pending` until `/evolve` runs and the next
     session is shown only its count, so filing mid-task would take the experience OUT of circulation
     instead of passing it on. Handoff carries experience forward; this step decides what becomes
     permanent. If nothing generalizes, say so and file nothing — an empty roll-up is a valid result.
     With a task record this runs in part A (b), before the close.
   - IF you create a completely NEW concept page during this step, you MUST link it with ONE line (≤200 B) under its category or sub-index in `_INDEX.md`.
   - MEMORY SYNC: run `python scripts/auto-update-memory.py` NOW, as `using-second-brain` `<development_context_hook>` says: the wiki pages it changes belong in the memory commit below.
   **C. THE SUMMARY AND ONE MEMORY COMMIT (every option):**
   - **SESSION SUMMARY (chat_history) — MANDATORY, in addition to items 1-8.** Items 1-8 record durable FACTS into the curated wiki (ADRs, registries, `_LOG`); they do NOT capture the session's conversational narrative. So ALSO write this session's **session summary** and ingest it into Qdrant `chat_history`, following `using-second-brain` `<session_summary_protocol>` (load `using-second-brain` if not already). This guarantees EVERY finished task leaves a "who did what, decided what (+ rationale), produced which spec/plan" record — even when no `context-handoff` fired this session. Stamp `developer` (`git config user.name`), `domains` (`.sumela/local.md`), and `spec_artifact`/`plan_artifact` if this task produced/used them. Be substantive, not lip-service. After `task close`, copy the notes verbatim from the record and run only `task session`, never `task note`.
   - With a record, run `sumela-wiki.sh team focus --flush` or, for "Complete" and Option 4, `sumela-wiki.sh team focus --clear` instead, which leaves a pending line for the next task branch (exit 3 is not fatal: report it and go on). When the memory commit is made on another branch, the docs-only one: `team focus --clear --branch <feature-branch>`. "Continues": clear this branch's file the same way from the next branch, once this one is merged.
   - Make ONE memory commit by pathspec: `git add -- <paths> && git commit -m "docs(memory): close-out <key, or the branch>" -- <paths>`, where `<paths>` names every file parts A to C wrote: the record, the summary and those brought over, the focus files the `team focus` command printed a memory commit for, the wiki pages of part B, `_LOG.md`, the index files and `IMP-*.md` signals. Never include code. Check with `git status --short` that nothing under `docs/second-brain/wiki/` is left, and no spec or plan of this task under `docs/second-brain/artifacts/` (Step 2's ask).

5. EXECUTE CHOICE:
   - Dirty worktree guard (before Options 1, 2, or 4): run `git status --short`. If unrelated dirty files are present, STOP and ask the user whether to stash them. If stashing is approved, use a descriptive stash name and later report: stash name/message, captured files, why it was needed, and whether it was reapplied or dropped. The task record, your focus file, session summaries and Step 4b's wiki edits are never 'unrelated' and are never stashed: Step 4b committed them.
   - Linked worktree (Options 1 and 4): git refuses to check out a base that another worktree holds, and to delete a branch a worktree holds. Run the commands from the checkout that holds the base, and delete the branch AFTER Step 6 removed its worktree.
   - Option 1 (Merge): `git checkout <base>`, `git pull`, `git merge <current-feature-branch>`, run tests again on merged result. If pass, `git branch -d <current-feature-branch>`. Proceed to Step 6.
   - Option 2 (PR): Push branch (`git push -u origin <branch>`). Create PR using the GitHub connector/IDE tool when available, or `gh pr create` otherwise. The PR body MUST include Summary, Security Notes, and Test Plan sections. Bash-compatible fallback:
     ```bash
     gh pr create --title "<conventional-prefix>: <feature summary>" --body "$(cat <<'EOF'
     ## Summary
     - <2-3 bullets describing what changed and why>

     ## Security Notes
     - <list any secure-coding-standard mitigations applied; write "None applicable." if not relevant>

     ## Test Plan
     - [ ] <verification steps the reviewer should run>
     EOF
     )"
     ```
     PowerShell-compatible fallback: create the same body in a temporary markdown file, then run `gh pr create --title "<conventional-prefix>: <feature summary>" --body-file <temp-file>`.
     Do NOT cleanup worktree.
   - Option 3 (Keep): Do nothing. Report "Worktree preserved." Do NOT cleanup worktree.
   - Option 4 (Discard): Show the user this exact warning before deleting anything (once: not again when Step 4b already got the answer):
     ```
     This will permanently delete:
     - Branch: <branch-name>
     - Commits: <list of commit hashes + first lines>
     - Worktree at: <worktree-path>
     Type 'discard' to confirm.
     ```
     Require them to type EXACTLY "discard" to confirm. Any other input aborts. If confirmed: checkout base, `git branch -D <current-feature-branch>`. Proceed to Step 6.

6. WORKTREE CLEANUP:
   - ONLY for Options 1 and 4: Identify the target worktree with `git worktree list`. Verify the resolved absolute path belongs to the current feature branch and is inside the expected repository/worktree parent. If uncertain, STOP and ask the user. Then remove it (`git worktree remove <path>`) and report the removed path. Never `--force`. If removal refuses, run `git status --short`: commit pending `wiki/_tasks/`, `wiki/_team/` or `session-summaries/` changes by pathspec first; anything else → STOP and ask.

7. MEMORY VERIFICATION (after integration):
   - SILENT LINT (final step - do not block on findings): run `sumela-wiki.sh lint --branch`; report its findings IF ANY; stay silent if clean.
   - Run `git status --short`: Step 4b committed every memory file. If one is left, report it and ask; never commit it to the base or push again on your own.

8. DEPLOYMENT PROMPT (OPTIONAL - ALWAYS ASK):
   - After the Second Brain update is complete, present this question to the user in the configured interaction language (English reference):
     "Branch closed and the Second Brain is updated. Want to ship these changes to production? (Yes -> I'll start the `shipping-and-launch` steps / No -> we finish here)"
   - If YES: Invoke the `shipping-and-launch` skill immediately.
   - If NO: Proceed directly to Step 9 without invoking any other skill. Do not ask again.
   - IMPORTANT: This is ALWAYS asked - even for small tasks. The user decides; the agent never assumes.

9. FINAL REPORTING (MANDATORY):
   - Explicitly inform the user, in the configured interaction language, that the entire workflow is complete.
   - You MUST clearly state that the Second Brain is updated (`_LOG.md`, the session summary, the task record, and current state when it changed), followed by the one-line output of `sumela-wiki.sh lint --branch --summary` as evidence. (e.g., "Done — the code was committed successfully and the Second Brain memory is updated.")
</execution_workflow>
