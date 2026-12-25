---
name: receiving-code-review
description: "Use when receiving code review feedback from a subagent reviewer or human partner - before implementing any suggested changes."
---

<severity_model>
**This section is the CANONICAL severity model for all SumelaOS code review.** The parallel
panel's lanes in `requesting-code-review`, a human partner's comments, and an external PR
reviewer's feedback all map onto this one table. It is defined HERE and nowhere else — do not
restate or redefine it in another skill, because two copies drift and the reviewer and the
author then disagree about what blocks.

| Severity | What qualifies | Required action |
|----------|----------------|-----------------|
| Critical | Security flaw, data loss, broken functionality, exploitable token-lifecycle gap, silent breaking contract change | Blocks commit/merge; must fix before proceeding |
| Important | Architecture problem, missed requirement, risky error handling, meaningful test gap | Required before proceeding unless technically disproven |
| Minor | Style, small clarity, non-blocking optimization | Optional; author may ignore at their discretion |
| Recommendations / FYI | Informational — an observation, not an asserted defect | No action needed unless the author chooses |

**`(unproven)` does NOT lower severity.** A finding the reviewer could not settle from the
code keeps the severity it was given; the label says the EVIDENCE is incomplete, not that the
finding is weak. This matters because the findings verification most often cannot settle are
absence-of-control findings — no revocation path, no security-boundary test, no rollback —
and you cannot prove a negative by opening files. Demoting them would quietly empty the
security floor of exactly the class it exists to catch. Treat `(unproven)` as "settle this",
not "ignore this".

**Approval standard:** Accept feedback as complete when the change definitively improves overall code health and no Critical or Important findings remain. Do not block on style preferences or optional suggestions.
</severity_model>

<feedback_sources>
Treat feedback source as part of the context:
- **Human partner / user:** Highest priority. If feedback conflicts with the current plan, clarify intent before changing direction.
- **Local subagent review:** Strong signal, but still verify against code, tests, architecture, and security constraints. This may arrive as a **merged parallel-panel report** — a task-scoped set of lanes (always a Correctness & Security floor, plus task-composed lanes) synthesized by `requesting-code-review`: the combined gate is AND (any lane's Critical blocks), and a `CONFLICT` marker means the lanes disagreed — resolve it on technical merit, do not auto-pick one side. A finding flagged by multiple lanes is corroborated, not duplicated. Every Critical and Important in that report already carries an evidence line from the orchestrator's Step 6a verification: `CONFIRMED` findings are code-backed, `(unproven)` ones could not be settled and keep their severity — settle them, do not discount them — and anything in the `Rejected on verification` appendix is NOT actionable and must not be implemented. After you apply fixes, `requesting-code-review` Step 8 will ask the user whether to re-review or proceed — surface that choice, don't auto-advance.
- **External / GitHub reviewer:** Evaluate as a suggestion unless repository policy or the user makes it mandatory. If it conflicts with an earlier user decision or documented architecture, stop and ask the user.
</feedback_sources>

<workflow>
Execute feedback processing using these strict steps:

1. READ & CLARIFY: Read all feedback. If ANY item in a multi-item request is unclear, STOP and ask for clarification immediately. DO NOT partially implement.

2. VERIFY & SECURITY CHECK (CRITICAL): Cross-check feedback against the actual codebase. Verify whether it breaks existing functionality, backward compatibility, or prior architectural decisions. You MUST also verify requested changes against `secure-coding-standard`. If a requested change introduces a vulnerability, bypasses security layers, leaks sensitive data, or weakens logging hygiene, DO NOT implement it.

3. YAGNI CHECK: If feedback requests expanding or fixing an unused/dead feature, endpoint, option, or abstraction, propose removing the dead surface instead of implementing the fix.

4. RESPOND & IMPLEMENT (CONTEXT-AWARE EXECUTION):
   - If feedback is incorrect, breaking, insecure, or contradicts a user-approved decision: Push back using this hierarchy: technical facts and data override opinions; style guides govern style; architecture decisions govern design. State: "Disagreeing because [technical fact/reference]. Evidence: [code/test/doc]." DO NOT modify the code.
   - Never accept "I'll fix it later" for Critical or Important findings. Resolve before proceeding, or file an explicit TD entry when the user approves deferral.
   - Cannot verify? State the limitation explicitly: "Cannot verify [X] without [Y]. Should I investigate, ask, or proceed?" DO NOT proceed under uncertainty.
   - Multi-item order: clarify all unclear items first, then implement in this order: (1) blocking issues - breaks/security, (2) simple fixes - typos/imports, (3) complex fixes - refactoring/logic. Test each fix individually before moving to the next.

   SCENARIO A (Local Subagent Review / Uncommitted Changes):
   - Implement accepted items one by one. If TDD mode was enabled for this task, update/add the corresponding tests and run them.
   - If the reviewed work was staged, stage every fix, new files included: the next round and the gate read the index. Stage other fixes only when the active workflow or user explicitly expects staged output. Never commit.
   - Reply factually with what changed and which files are staged or unstaged.

   SCENARIO B (Remote GitHub PR Review):
   - Implement accepted items one by one and test each.
   - Commit/push only when the active GitHub PR workflow or the user explicitly authorizes it.
   - Reply directly to inline review comments via the repository's approved API/tooling when available. Avoid top-level PR comments for inline findings.

5. OUTCOME LEDGER (before you report anything as complete):
   Every finding id in the panel report gets EXACTLY ONE outcome — no finding may quietly vanish:
   | Outcome | Meaning |
   |---|---|
   | `fixed` | the edit is in the tree |
   | `skipped` | real, deliberately not applied — the reason is reported, and a Critical/Important needs the user's explicit deferral |
   | `no_change_needed` | wrong, already handled, or disproven — with the evidence that disproves it |

   Write them back into the report's `outcomes:` frontmatter (`requesting-code-review/review-report.md` defines the field), then **print two numbers and make them match**: the count of finding ids in the report body versus the count of `outcomes:` entries. A mismatch means you are not done — name the unaccounted ids rather than reporting completion. This is the difference between a ledger that is enforced and one that is merely requested: the counts are greppable by anyone, including the next round.

   `Rejected on verification` entries are NOT findings and get no outcome — they were already disproven before the report was written and must not be implemented. An `(unproven)` finding DOES get one: it keeps its severity, so "could not settle it" is `skipped` with the reason, never silence.

6. FINAL VERIFICATION: Ensure required fixes are complete, verification has run or blockers are stated, and the worktree/staged state matches the active workflow before returning to `requesting-code-review`, `subagent-driven-development`, or `finishing-a-development-branch`.
</workflow>

<communication_constraints>
- BANNED BEHAVIORS: Do not use performative agreement, emotional responses, gratitude, or apologies (for example, "You're absolutely right", "Great point", "Thanks for catching that").
- DELETE-IT RULE: If you catch yourself about to write gratitude or emotional agreement, delete it and state the technical result instead.
- ACTIONS > WORDS: Do not say "I will fix this" when you can fix it. State the result.
- CORRECTING YOURSELF: If your pushback was proven wrong, state factually: "Verified. My initial understanding was wrong because [reason]. Fixing." Do not over-explain.
</communication_constraints>
