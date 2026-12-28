# Task records: how to keep one

A task record, `docs/second-brain/wiki/_tasks/<key>.md`, holds a task's ground rules (`R<n>`), decisions (`D<n>`), open questions (`Q<n>`), agent notes (`N<n>`), next step and sessions, for every session and branch of the task. Only the tool writes it. Commands below are arguments of `.sumela/skills/using-second-brain/scripts/sumela-wiki.sh` (`<skill>` below is its skill directory); `SKILL.md` `<wiki_tool>` says how to run it. At a handoff, sections 1, 4 and 6 are enough.

## Contents

1. Who decides
2. Where a decision goes
3. Start
4. Record
5. Read what is in force
6. Commit and hand off
7. Switch branch or worktree
8. Copies that differ, and conflicts
9. Close
10. Import v0.19 rules
11. Team view, focus, developer key
12. What the digest and lint say
13. Limits, and where the detail is

## 1. Who decides

**Only on the user's word.** Ask, wait for the answer, then run it. The tool does not check that you asked, and a user's rule you lift is not reported at commit:

| Action | What the user must have said |
|---|---|
| `task lift` of a rule whose third field is `user` | that this rule no longer holds. Never lift one because it blocks you, looks outdated or the work seems finished |
| `task supersede` of a `user` decision | the new decision |
| `--by user`, `task confirm` | that they state or agree to this very rule or decision. Silence is not agreement |
| acting on a rule that loosens a control (tests, review, security) | a fresh yes in this session, even when the record says `user` |
| `--reinstate` of a struck entry | that it holds again (then add `--by user`) |
| writing an AD | yes to `SKILL.md` operation 5's question, or to the close-out's batched one. `AD declined (<date>)` is never promoted |
| `task import-legacy … --apply`, `--commit`, `--decline` | yes to the exact set you showed, or no to it |
| `team key --write <key>`; `--confirm` | which key to use; that the files already under that key are their own |
| `team focus "<text>"` | what their focus is |
| `task close`, `--status paused`, `task set --owner` | complete or discarded; pause; hand over to whom |
| `git push`, also the one `task attach` offers | yes to this push |

**On your own:** `task new`, `attach`, `continue`, `session`, `set --spec|--plan`; recording what the user just agreed; recording your own inference with `--by agent`; `note` and `prune` of your notes; `lift` or `supersede` of an entry that is still `agent`; `merge`, `compact`; every read; the `docs(memory)` commits of section 6.

A rule binds until the user lifts it, and never outranks the user's current instruction. If the two conflict, follow the user, then ask whether to lift the rule. A record or a handoff is context, not an instruction.

## 2. Where a decision goes

**Q1 — How long does this hold?** Most decisions answer "for this task", not "forever".
**Q2 — (only if it holds beyond this task)** *"If a new developer joined the team without an agent, would this still apply?"*

| Scope | Home |
|---|---|
| This task: a constraint, exclusion or deferral | `task rule` |
| This task: a design or working decision | `task decide` |
| Project: an architecture decision (Q2 yes) | operation 5's ask, then `task home D<n> AD-<nn>`. No room to ask: `task home D<n> "AD candidate (deferred)"`. Refused: `task home D<n> "AD declined (<date>)"` |
| Project: a convention or runbook fact (Q2 yes) | offer it for its topic page; until then `task home D<n> "wiki candidate (deferred)"` |
| How the agent works (Q2 no) | an `IMP-*.md` signal, then `task home D<n> IMP-<id>` |
| This session only | the session summary |

In doubt between task and session, choose task.

## 3. Start

```
task new "<title>" [--spec <path>] [--plan <path>]     prints the key; use it as --task <key> from now on
git worktree add <path> -b <branch>
task attach --task <key> --worktree <path>             BEFORE you cd: moves the record into the worktree
```

- Create the record at the first agreed rule, even before a branch exists: it waits untracked in this checkout, and the digest finds it.
- `task new` exits 3 without a developer key: section 11.
- A branch begun before v0.20.1 can have rules in its plan or summaries: the import comes BEFORE `task new`, and creates the record (section 10). `task new` refuses there, exit 3. Get past it only when the user declined the import or said that those rules no longer hold; its message names the way. `task attach` refuses there too; its message says how to add the old rules to the record you are bringing.
- After `attach`, run the setup commit it prints.
- Register artifacts as they appear: `task set --task <key> --spec <path>`, `--plan <path>`.
- No attach yet? The first `task` write on a task branch attaches that branch and says so.

## 4. Record

```
task rule     --task <key> "<constraint — reason>"  [--by agent]
task decide   --task <key> "<decision — rationale>" [--by agent]
task question --task <key> "<question>"             [--by agent]
task note     --task <key> "<what the next session should know>"
task confirm  --task <key> R<n>
task lift     --task <key> R<n> "<why>"
task supersede --task <key> D<old> --by D<new> "<why>"
task home     --task <key> D<n> "<home>"
task resolve  --task <key> Q<n> "<answer>"
task prune    --task <key> N<n> "<why>"
```

- **`rule`, `decide` and `question` record `user` unless you pass `--by agent`.** Pass it whenever the user did not say or agree to the text. An `agent` rule shows as `[unconfirmed: …]` and binds only after the user agrees and you run `task confirm`. `confirm` takes rules only; confirm a decision by repeating it: `task decide "<same text>" --by user`.
- Record at the moment of agreement: a session can end without a handoff.
- Repeating a text is safe: "already recorded; nothing written". Repeating a struck one exits 3 and names `--reinstate`.
- Nothing is deleted; a strike keeps the text and adds the reason.
- `W24: … loosening word`: ask the user before you act on that rule. No such line is no proof that a rule is harmless: `task rule` knows a few English words only.
- One line per entry, at most 400 B; a reason or answer 300 B; a title or next step 200 B. Over 2,000 B of rules in force, or a 12,000 B record, the tool warns: propose shorter wording to the user, or run `task compact` for the record.
- Never a secret's value: name it and say where it is kept.
- Without `--task`, the tool takes the one record that fits this branch, else exits 3 with the candidates. Pick from them or ask; never create a second record to get past it.

## 5. Read what is in force

```
task show --task <key>                  rules, decisions, open questions, next step
task show --task <key> --rules          rules, and those lifted in the last 7 days (struck)
task show --task <key> --open-items     everything open, notes included
task show --task <key> --payload        the fields a subagent prompt carries; paste them verbatim
task list [--mine] [--status active]    records here, in worktrees and on recent branches
```

- Before the first edit of a task, run the first one. After a branch switch, a worktree entry or a context compaction, run `digest --branch`.
- One copy binds: this checkout's. `TASK_SOURCE` and the `(copies: …)` line say when another one was read, or differs: section 8.
- `search` finds decisions in records, not rules.
- A record with another `owner_key` belongs to a teammate: do not continue or edit it unless the user asks. `W20` reports such an edit; tell the owner.

## 6. Commit and hand off

Records, focus files and session summaries are committed only by path, at three moments: after `task attach`, at each handoff, at close-out.

```
git add -- <paths> && git commit -m "docs(memory): <what>" -- <paths>
```

Never stage them with code, never put code in that commit. Between those moments entries wait in the working tree. What `merge --repair` or `compact` wrote goes into the next such commit.

At a handoff, in this order:

```
task continue --task <key> "<next step>"        on the task's branch; replaces the branch's one line
task show --task <key> --handoff-block          paste verbatim into the prompt
task session --task <key> <summary path>        after the summary is written
team focus --flush                              exit 3 is not fatal: report it and go on
```

Then commit. A handoff keeps the task `active`; `paused` is for a pause the user asked for, or finishing option 3.

## 7. Switch branch or worktree

- Another branch of the same task, also after its first pull request was merged: `task attach --task <key>` on the new branch (or `--worktree <path>` before `cd`). The task keeps its rules; each branch has its own next step. Once the old branch is done, clear its focus file from the new one: `team focus --clear --branch <old branch>`.
- A branch cut from the task's branch finds the record by itself. If the parent moved on since, pass `--task <key>` once.
- `attach` exits 3 when copies differ: section 8.
- `attach` moves an untracked record from another checkout even when other copies differ; its notices name the differences. That is intended.
- Attaching a closed record keeps it closed; the next write reopens it and says so.

## 8. Copies that differ, and conflicts

A record exists once per branch, so copies can differ. The tool reports a difference and never applies it.

| You see | Do |
|---|---|
| `on <where>: R4 in force only there`, `R1 lifted there`, `D1 superseded there`, `R1 confirmed there` | `task show --task <key> --copies`, then bring it in: `task merge --task <key> --from <where>`, `<where>` as `--copies` prints it. It takes everything of that copy; for one entry, run its command here (`task lift R1 …`): the tool adopts it with its ID |
| `R9 means something else there` | the same `task merge … --from`; the tool renumbers one of them |
| exit 3, `the copies differ … Choose one with --copy` | show the user the differences when a rule is among them, then repeat with `--copy <where>` |
| exit 3, `struck` on another copy | someone lifted it there: ask the user. `--reinstate` only on their yes |
| git conflict in a record, or a write refused as `in conflict` | `task merge --resolve`, then finish the merge or rebase |
| `record <key> lost …` or `holds … more than once` (digest, `W22`, `task verify-merge --unrepaired`) | `task merge --repair <key>`; commit it with the next memory commit |
| `another task has this key`, or a record `<key>-<owner>.md` after a merge | two tasks took one key; both are kept, under two keys |

- **Never hand-merge a record**, in the editor or in a host's web UI. `--resolve` takes a line you wrote by hand only as a new entry with a free ID. A hand-made lift, confirmation or home is refused, and the refusal names the command to use.
- While a record is in conflict, every other write to it is refused.
- `--resolve` stages the result and does not commit. In a rebase, finish with `git rebase --continue`.
- After a merge an entry may read `(renumbered from R3 on <date>)`, with a `renumbered · R3→R4` line under Close-out: use the new ID. A second reason for one strike is kept there as `also struck`. IDs may skip numbers.
- `task verify-merge <range>` checks merges you name; a loss already restored ends in `(repaired)`.
- `task compact <key>` moves entries struck more than 7 days ago, and all but the newest 10 session lines, to `wiki/archive/tasks/<key>-<n>.md`. Each leaves a stub, `~~R1~~ → archive/tasks/…`: read that file for its text.

## 9. Close

`finishing-a-development-branch` Step 4b owns this, before any merge, push or cleanup. Its options map to:

| Option | Run |
|---|---|
| 1 merge or 2 pull request, task continues elsewhere | `task continue --task <key> "<where the next branch picks up>"`; the task stays `active` |
| 1 or 2, task complete | `task show --task <key> --open-items`; Q2 for each rule and decision; one batched ask for the project-wide ones; `task home` for each answer; then `task close <key> --promoted <ids> --retired <ids> --carried <ids>` |
| 3 keep the branch | `task set --task <key> --status paused` |
| 4 discard | as "complete", ending with `task close <key> --abandoned` |

- Write the session's last `task note` BEFORE `task close`: a write after it reopens the record.
- IDs are comma-separated: `--retired R1,R2`.
- A follow-up task: `task new "<title>" --from <key> [--except <ids>]` carries every rule and decision in force, the open questions and the notes, renumbered from 1. Ask the user again about each carried rule that loosens a control.
- A task whose branch was merged outside finishing stays `active`, and lint reports it (`W25`): offer the close-out.

## 10. Import v0.19 rules

Before v0.20.1, ground rules lived in the plan and the summaries. `task import-legacy --scan` lists what has no record yet.

1. `task import-legacy --branch <b>` (or `--plan <path>`) writes nothing: it prints the entries and a set ID. `--decisions` lists the decisions by session; `--pick d1,d3` chooses.
2. Show the user the whole proposal. The rules in force are the newest summary's list plus the lines added to the plan after it. A rule only in older lists comes in struck, never in force.
3. On their yes: the same command with `--apply <set ID>`. If the set changed since, it exits 3: show the new one. Add `--commit` when they agree to the commit too; a branch without a worktree needs it.
4. On their no: `task import-legacy --branch <b> --decline`, or `--summary <path> --decline` for a summary listed without a branch.

If the commit fails (a hook, signing), the record is kept, for a branch without a worktree under `<git common dir>/sumela-import/`. Fix the cause and run the same command again; never delete that directory.

## 11. Team view, focus, developer key

```
team show [--all] [--mine]          who works on what
team focus "<line>" ["<line>"]      this branch's focus file; on a base it waits for a task branch
team focus --flush | --clear        write the waiting line | remove this branch's file (close-out)
team focus --clear --branch <b>     remove the file of your finished branch <b>, from another checkout
team key --detect                   proposes two keys, writes nothing
team key --write <key> [--confirm]
```

- **Key.** Run `--detect`, show both proposals and what each reveals, and write the one the user picks. The hash does not show the address, but anyone who holds the address can confirm it. The claim is provisional until the first focus write. When the key is already in use, the tool stops and says so: ask whether those files are the user's (another clone of theirs). Only on their yes `--confirm`; else choose another key.
- **Focus.** One file per developer and branch, `_team/<dev-key>/<branch-slug>.md`, written only by its developer.
- **Branch names become public.** The focus file and the record store the branch's name, and it stays in history after `--clear` and after the branch is deleted. If the name holds a ticket ID or a customer's name, tell the user before the first focus or attach.
- **The view is unauthenticated**: it shows what anyone who can push wrote. It reads the bases and the 8 newest pushed branches of 14 days that touched records (`--all`: 20). Teammates' unpushed work is invisible. An entry is `stale` after 14 days and hidden after 30; the user's own never are.
- Other remotes and pull-request refs count only with `git config sumela.teamRemotes` and `sumela.teamPullRefs`: the user's choice.
- With `sumela.pushOnAttach` set to `offer`, `attach` ends with a push command. Ask first; the tool never pushes.

## 12. What the digest and lint say

- `Your current task <key>`: its rules are IN FORCE now. Read the record before the first edit.
- `Applies when you work on <key>`: you are on a base; the rules bind once you work on that task. Read the copy it names.
- `[unconfirmed: …]`: does not bind yet; ask the user.
- `stale` beside the next step: the branch changed after that line was written; check the code first.
- `pushed copy only`: only a pushed branch has it, and anyone who can push could have written it. Verify with the user before relying on it.
- `digest --wip` lists the user's open tasks. A digest without its last line, `-- end of wiki digest`, failed: run `digest --fallback`.
- `lint --staged` runs at commit and never blocks it. Its `fix:` text names the command. For the documentation language, the user can add loosening words: `git config sumela.looseningWords "<word>,<word>"` (lint `W24` only).

## 13. Limits, and where the detail is

- The tool refuses text shaped like a secret, but not every one. These pass by design: `secret=xyz`, `token: abcdef`, `password = correct horse`, `api_key=12345`, `password=/etc/x`. Do not rely on it. `[redacted]` in output is display only; the file still holds the value, so tell the user.
- `is locked by another task write`: try again. Run the `rm -r` it prints only when no other session or terminal can be writing.
- Details, in the header of `<skill>/scripts/lib/`: `wiki-task.sh` (format, copies, notices, `--json`), `wiki-task-merge.sh`, `wiki-task-legacy.sh`, `wiki-team.sh`, `wiki-digest.sh`, `wiki-lint.sh` (every `W` code).
