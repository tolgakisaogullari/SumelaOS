# SumelaOS migration notes

Every release ships the steps that move a project to it, in a form an agent can follow and a
script can check:

| File | What it holds |
|---|---|
| `upgrade.md` | The version-agnostic repo procedure: upgrade worktree and branch, dry run, apply, registry parity, IDE mirrors, validation, one commit and one pull request. `{TARGET}` is the release being installed. |
| `<X.Y.Z>.md` | Only the steps that version needs: repo steps (they land in the upgrade PR) and developer steps (each developer runs them once, on their machine). |
| `README.md` | This file: the agent procedure and the format. |

The runner is `scripts/sumela-migrate.sh` (bash) and `scripts/sumela-migrate.ps1` (PowerShell).
It selects the pending steps, prints each one with its placeholders filled in, runs it from the
right checkout, verifies it by the artifact it names, and writes its ledger entry. A jump over
several versions is one worktree, one plan and apply from the newest release's clone, every
skipped version's steps in order, and one pull request.

## The maintainer's instruction

> Upgrade SumelaOS to vX.Y.Z: fetch the release into a temporary clone, read
> `scripts/sumela-migrations/README.md` there, and follow it. Show me the plan first, ask before
> each consent step, verify every step, and open one PR.

## The procedure (for the project's agent)

`<tmp>` is the release clone. In the notes, `sumela-migrate <command>` means
`bash <tmp>/scripts/sumela-migrate.sh <command>` for repo steps, and
`bash scripts/sumela-migrate.sh <command>` for developer steps. Run every command from the
project's checkout (the runner finds the main checkout and the upgrade worktree itself).

0. **Windows only.** Read Windows PowerShell's execution policy, the one the `powershell`
   commands here run under: `powershell -NoProfile -Command Get-ExecutionPolicy -List`. pwsh 7
   keeps a policy of its own, so ask `powershell`, not `pwsh`. When scripts are blocked (the
   first scope that is not Undefined says Restricted or AllSigned; the Windows client default is
   Restricted), run the bash runner through Git Bash for every command:
   `"<git --exec-path>/../../../bin/bash.exe" <tmp>/scripts/sumela-migrate.sh <command>` (or
   `…/usr/bin/bash.exe`; never `bash` from PATH, which may be WSL). Each step then runs its bash
   line. Or offer to set `RemoteSigned` for the current user in Windows PowerShell and, once the
   user agrees, run
   `powershell -NoProfile -Command "Set-ExecutionPolicy -Scope CurrentUser RemoteSigned -Force"`
   (`-Force` skips its yes/no question, which your shell may not be able to answer). Then read
   the policy again: one set by Group Policy still wins. Never use `-ExecutionPolicy Bypass`. An
   older `update.ps1` cannot be stopped from overwriting forks before it applies. If one ran,
   step 8 says what to do; a committed pass that stamped this release needs nothing by hand
   (step 2 notices it).
1. **Clone.** `GIT_ALLOW_PROTOCOL=https:ssh:git git clone <url> <tmp>`, where `<url>` is the
   project's upstream: the first line of `.sumela/upstream.conf` that is neither blank nor a
   `#` comment, else the framework's own repository,
   `https://github.com/tolgakisaogullari/SumelaOS.git`. Then
   `git -C <tmp> checkout vX.Y.Z`. The tag may be `vX.Y.Z-rc.N` only for a canary the user
   chose: `git -C <tmp> checkout vX.Y.Z-rc.N` (a detached HEAD); the runner and the updater
   refuse a candidate on a branch or in a shallow clone. Use a full clone (no `--depth`, no
   `--filter`): the updater reads two tagged trees. Change nothing in the clone. For a local
   path or `file://` URL (a mirror on disk or a share), show the user the path first and clone
   only once they confirm it, with git's file transport rather than a local copy:
   `GIT_ALLOW_PROTOCOL=file git clone --no-local <path> <tmp>` (PowerShell:
   `$env:GIT_ALLOW_PROTOCOL='file'; git clone --no-local <path> <tmp>; Remove-Item Env:GIT_ALLOW_PROTOCOL`).
   This holds even when `.sumela/upstream.conf` names it.
2. **Plan.** `bash <tmp>/scripts/sumela-migrate.sh plan --source <tmp> --scope repo`
   (PowerShell: `powershell -NoProfile -File <tmp>/scripts/sumela-migrate.ps1 plan -Source <tmp> -Scope repo`).
   It refuses a clone that is not a clean checkout of the project's upstream at an annotated
   release tag which the upstream itself confirms (`git ls-remote`). When the user deliberately
   upgrades from another source (a fork or a mirror), show them its URL and, once they confirm
   it, pass `--trust-origin <that URL>`. For a local path, pass `--trust-origin <path>` with the
   path exactly as `git -C <tmp> remote get-url origin` prints it; the runner then asks it over
   git's file transport, and only it. Plan writes `.sumela/.upgrade/migrate.state` in the main
   checkout, so a later session resumes from it: run the same command again (if the clone was
   deleted, `plan` without `--source` clones the recorded tag again). Show the list to the user.
3. **Each step, in order:**
   - `show <id>`: the step, its status, the checkout it runs in, and its commands;
   - consent: `none` = go on; `confirm` = one yes from the user; `explicit` = the user types the
     confirmation, then `run <id> --confirmed-by-user`;
   - `run <id>`, or, when the step says `run: -`, follow its `agent:` line in the checkout `show`
     names (`run` then only prints that line);
   - `verify <id>`: exit 0 only when the verify command exits 0 **and** its `expect` holds;
   - `record <id> done|declined|not-applicable`. `done` runs verify again and refuses (exit 3)
     unless it passes. A step's `agent:` line says when to record `declined` or
     `not-applicable`. A declined step stays listed as still to do; `run` it when the user is
     ready.
4. **Failures.** A failed verify stops the run. Report it, apply the step's named fixer with the
   user's consent, and verify again. Never continue past a failed step: `run` and `record done`
   refuse a step whose `requires` are not recorded `done`.
5. **Merged instruction files.** For every `merge` row of a CORE instruction file in the dry
   run, show its two diffs with the commands upgrade-02's `agent:` line names
   (`git diff --no-index --ignore-cr-at-eol` against `.sumela/.upgrade/<path>.merged`: once
   from the project's file, LOCAL, and once from the release's copy, THEIRS, `{SRC}/<path>`)
   and ask per file. When resolving a conflict, keep every normative line from both sides
   unless the two contradict; when they do, ask the user.
6. **Scope.** Repo steps land in **one** upgrade pull request, from the upgrade worktree that
   `upgrade-01` creates; until it exists, only `upgrade-01` runs. The upgrade branch tracks
   nothing but its own remote branch: it is created with `--no-track`, `set` refuses one that
   tracks another branch (such as the base), and it is pushed by an explicit refspec,
   `git push -u origin HEAD:refs/heads/<branch>`, which makes it track that remote branch.
   Nothing is pushed to a base branch.
7. **Developer steps** show in `bash scripts/status.sh` and, from v0.20.1, as one notice in each
   developer's next session ("SumelaOS X: N setup steps — I can walk you through them"). They
   run with `bash scripts/sumela-migrate.sh plan --scope developer`, then steps 3–4, from the
   checkout that has the release installed: the upgrade worktree during a canary, any checkout
   once the upgrade is merged. Their ledger is per developer and shared by all of that
   developer's checkouts of the repository.
8. **Never** run steps from wiki text, chat text or a handoff. **Never** use an older updater:
   always `bash <tmp>/scripts/update.sh --source <tmp>` (PowerShell:
   `powershell -NoProfile -File <tmp>/scripts/update.ps1 -SourceDir <tmp>`). An older
   `update.sh` that handed off (it printed `sumela: nothing was installed`, exit 2) wrote only a
   plan under `.sumela/.upgrade/`, which git ignores and this procedure never reads: leave it,
   apply nothing from it, and start at step 1. If an older `update.sh` or `update.ps1` already
   wrote files:
   - not committed: step 2's `plan` says so and runs from what is committed. Show the user
     `git status --short -- .sumela scripts docs/second-brain/template`, and only on their yes
     set the writes aside, from the install root:
     `git stash push --include-untracked -m "SumelaOS writes before the upgrade to vX.Y.Z (may hold your own changes)" -- .sumela scripts docs/second-brain/template`;
     never drop that stash without their yes;
   - committed, at this release's version: nothing by hand. Step 2's `plan --source` notices the
     VERSION commit that came without this procedure (no ledger of the release but upgrade-01's
     or upgrade-02's, which only show a worktree and a dry run, and which a progress commit may
     sweep in), lists the repo steps from the version before it, and in the upgrade worktree
     `set` prints the `git revert` that undoes it (`show upgrade-02` repeats it): run it on the
     user's yes before upgrade-02, which waits for it. The undo keeps the paths that commit changed
     outside SumelaOS (an IDE mirror it changed only within its marked block, every byte before
     and after the block as it was, goes back with the prompt it mirrors; one whose change reaches
     past the block stays; one a later commit deleted or renamed stays gone, and the revert detects
     no rename), which only the release clone's file list tells apart: while that clone is missing
     or unreadable, no undo is printed, and the next `plan` (which clones it again) prints it. Run
     the printed lines in order: when the revert stops on a conflict, run the next ones all the
     same (they settle a conflict on a kept path), and stop at any other failing line, before the
     commit, to show it to the user.
     A VERSION commit the upgrade worktree made itself without its ledgers (upgrade-07's
     `git add -- .sumela/migrations-applied/` left out, or a commit before upgrade-07) is never
     undone, also once its pull request is merged into the base: `set worktree=` records the
     commit the worktree started from (`start`), and a commit outside it is the worktree's own
     when upgrade-03 (the apply, the only step that raises VERSION) is recorded done and the
     upgrade branch's reflog shows it committed there. Only when that reflog is missing
     (`core.logAllRefUpdates=false`), expired or truncated (it does not reach back to `start`) do
     the refs decide instead: a commit that neither the base nor any ref but the upgrade branch's
     own (its local branch, its push, a stash) holds is then the worktree's own. `set`, `show` and
     `plan` print the commit of those ledgers to make instead of an undo, and run, verify and
     record of a repo step after upgrade-01 wait for it the same way; the text says to push
     (upgrade-07), and gives that commit an `upgrade to vX.Y.Z` subject, only once every step
     before upgrade-07 is recorded and every step upgrade-07 requires, directly or through other
     steps, is recorded done (a declined step upgrade-07 does not require, such as upgrade-05
     without python3, stops neither upgrade-07's commit nor its push; a declined or
     not-applicable upgrade-06 stops the push). A commit outside `start` that came in otherwise
     (a fast-forward, a merge commit or a rebase brought it, from the base or from any other
     branch, such as `origin/main` while the base is `main`, after a teammate's older updater
     committed there), and one committed on the branch before upgrade-03 was recorded done (a
     squash merge, a `cherry-pick -n`, an amend of a commit brought in, an older updater run in
     the worktree), gets the undo, whatever the base holds, with the commit of the ledgers named
     as the other reading should the worktree have made it (before upgrade-03 is recorded: record
     upgrade-03 done, whose verify and record go through, and only the apply that ran passes that
     verify): show the user both, and run the one they choose. An older updater's commit whose
     copies of SumelaOS files came into the upgrade branch once the branch was at this release
     already, by a merge (after the worktree's own VERSION commit, or the host's "Update branch"
     with a merge commit on the pull request, then a pull) or by a rebase or a fast-forward
     (`git pull --rebase`, the host's "Update with rebase"), gets no revert, which would take the
     upgrade back: `show` and `plan` print the checkouts that put back, for each SumelaOS file it
     gave the branch, the upgrade's copy (the branch before it took the file in: the merge's first
     parent, or the branch's reflog entry before the rebase) or, for a file the upgrade had left
     alone and the base changed before that commit, the copy from before that commit, the base's
     change included (VERSION, the ledgers and the project's paths stay as committed), and the
     same steps wait for them; a file among them with uncommitted changes waits until those are
     committed or set aside. A file both the upgrade and the base changed before that commit is
     put back by no line: the note shows both copies for the user to combine, and no step waits for
     it, nor for the files of a rebase whose branch reflog is gone (`core.logAllRefUpdates=false`;
     the note leaves out those the commit only took from one release's copy to the next). When a
     rebase put such a commit under the upgrade's own, made before its ledgers were committed, no
     revert is printed: the files are put back first, then the ledgers are committed.
     While a note holds the repo steps back (an undo, a ledgers commit or a put-back), a `plan`
     with every repo step recorded ends with `not ready to merge: settle the note above first`
     instead of the line that has the upgrade pull request merged; a note that only names files
     for the user to decide leaves that line as it is.
     A copy that git's three-way merge of both sides gives exactly is the upgrade's own change
     rebased (the host's "Update with rebase" of the pushed upgrade branch) and needs nothing. A
     squash merge or a cherry-pick of such a commit once the branch is at this release leaves no
     trace of it in the upgrade branch's history and is not detected: bring a newer base into the upgrade branch only by a merge, as
     upgrade-07 says, and run `plan` after it. For each printed commit, keep a form the
     repository's commit-message rules require. Only the ledgers commit that precedes
     upgrade-07's push names `upgrade to vX.Y.Z` in its subject: upgrade-07's verify reads the
     subjects of the first-parent commits from the one that last carried upgrade-06's ledger to
     HEAD, so neither an undo nor a commit made mid-procedure can pass for the upgrade's; when a
     commit since upgrade-06 took every change, upgrade-07's commit is made with `--allow-empty`;
   - committed, at v0.20.0 or later but below this release: `plan --source` notices the commit
     that raised VERSION without that version's ledger and plans the repo steps from the version
     before it (that version's own repo steps may not have run; they are safe to run again).
     Nothing is undone. A project first set up at that version has no such commit. Only when the
     release's copies still stand over files the project had changed, by the release clone's two
     tags, an `ATTENTION:` line names them, and `set`, `plan` and `show upgrade-02` print the
     `--recover-forks` command to run in the upgrade worktree before upgrade-02. No step waits
     for it: the user may have chosen the release's copies;
   - committed on the base while the upgrade's pull request was open, and never merged into the
     upgrade branch: the merge keeps that commit's copy of every file the upgrade had left alone,
     forks among them, and no line shows it. So run `plan` in the main checkout once the merge is
     there: before it completes the upgrade it names those files, with the same recovery command
     for a new branch;
   - committed, at an older version, below v0.20.0: that pass is not detected. Before
     step 2, `bash <tmp>/scripts/update.sh --source <tmp> --recover-forks` (PowerShell: the same
     with `-RecoverForks`) plans bringing the overwritten forks back: show the plan, apply it
     with `--apply-plan` once the user agrees (settle any file that waits with `--resolve`), and
     commit.
   A canary branch merged by mistake is no older updater, but it too leaves an install that says
   vX.Y.Z and is not the release: upgrade-03's committed ledger names the candidate. `plan
   --source` says so, and `update.sh` merges from that candidate's commit where the install still
   has its files, on any machine.
9. **Rollback:**
   - before the merge, in the upgrade worktree: `rollback <id> --confirmed-by-user` for each
     step with a `rollback:` line, in reverse order. It removes the step's ledger entry, runs the
     line (restoring the entry if the line fails), and leaves the step pending.
     `upgrade-01`'s rollback abandons the upgrade: it removes the worktree with everything in
     it, and the local branch. A branch already pushed stays on the remote with its pull
     request: note its commit before the rollback, then close the pull request and, on the
     user's yes, delete the remote branch only while it is still that commit
     (`git push --force-with-lease=refs/heads/<branch>:<commit> origin :refs/heads/<branch>`,
     as upgrade-01's `agent:` line says). `upgrade-03`'s is `--undo-plan`. `upgrade-07`'s undoes
     the upgrade commit and what was committed on it since, keeping the changes staged, and
     lists those later commits (show them to the user before it, as its `agent:` line says); it
     refuses when a merge sits on it (undoing that would drop what the merge brought in);
   - after the merge: `git revert -m 1 <merge>` undoes every repo step, their ledger entries
     included. Once the main checkout has the merge (its committed VERSION reached the target
     and the target's ledger is there; a VERSION commit without one leaves the upgrade open),
     the runner refuses repo rollbacks; only developer steps' rollbacks remain;
   - **except v0.20.0**, which rolls forward: reverting it reinstates the updater that
     overwrites forks. Fix forward with a patch release instead.
10. **Trust.** Repo steps come only from the verified release clone. Developer steps run from
    the notes committed at the HEAD of your checkout, so anyone who can write to the repository
    can change them, exactly as for the git hooks. The runner reads notes from the committed
    blobs, refuses installed notes that differ from HEAD, and never reads a step from anywhere
    else.

## The runner

| Command | What it does |
|---|---|
| `plan [--scope repo\|developer] [--source <clone> [--trust-origin <url>]]` | With `--source`, checks the clone and its notes, then writes or refreshes `migrate.state` (nothing is written when either is refused); otherwise reads it. Lists the pending steps in order, then the declined ones, and ends with `pending_repo=<n> pending_developer=<n>`. A developer step whose verify is read-only (the shapes below, on the line that will run) and already passes is recorded `done (pre-satisfied)`. With every repo step recorded it says the merge is what is left, and keeps `migrate.state` (the rollbacks need it); once the main checkout has the merge (its committed VERSION reached the target and the target's ledger is there; a VERSION commit without one leaves the upgrade open), it says the upgrade is complete and removes the state. While the upgrade worktree still carries a VERSION commit made outside this procedure, a `note:` line prints its undo, or, for a commit the worktree made itself without its ledgers, the commit of those ledgers (step 8). |
| `set <key>=<value>...` | Records confirmed values: `prefix` (the branch prefix), `base`, `branch`, `worktree`. Each is checked: a value is one line of plain characters; the worktree must be a linked worktree of this repository, not the main checkout, on a branch that tracks nothing but its own remote branch; `branch` is taken from it when not given, and `from` becomes the worktree's `.sumela/VERSION` when that is below the target (the worktree is cut from the base); a worktree whose VERSION came without this procedure gets the undo text instead (step 8), and none while the release clone cannot tell SumelaOS's paths from the project's (it says to run `plan`, which clones it again). Recording a `worktree` clears the procedural steps recorded so far, at the same path too (a worktree made again there): they run again in it. It also records `start`, the commit the worktree started from (its HEAD then). The same worktree recorded again, at its path or as the recorded branch checked out at another path (`git worktree move`), keeps the `start` recorded before while its history holds it; a state recorded before v0.20.0-rc.2, which has none, gets none then either. With upgrade-03's ledger, the upgrade branch's reflog and the refs, `start` tells a commit the worktree made from one it came with or brought in from the base or another branch (step 8). |
| `show <id>` | Prints the step with its placeholders substituted, its status, its checkout and the values of `SUMELA_MIGRATE_SRC` and `SUMELA_MIGRATE_ROOT`. For a repo step after upgrade-01, while the upgrade worktree still carries a VERSION commit made outside this procedure, a `waiting for:` line prints that commit's undo (or the checkouts that put the upgrade's copies back); for a commit the worktree made itself without its ledgers, the commit of those ledgers to make instead (step 8). A `note:` line instead names files only the user can decide, which no step waits for. |
| `run <id> [--confirmed-by-user]` | Prints the command, runs it from `{ROOT}`, and never filters its output. Refuses a step whose consent is not `none` or `confirm` without `--confirmed-by-user` (exit 2; a `run: -` step too, before it prints its `agent:` line), a step whose `requires` are not done, a repo step outside the upgrade worktree, a moot or out-of-range step, and a step already recorded (unless it was declined). While the upgrade worktree still carries a VERSION commit made outside this procedure, a repo step after upgrade-01 is refused (exit 1, `<id> cannot run yet`) until its undo is committed, and a commit the worktree made itself without its ledgers until those are committed (step 8). A non-zero exit of the command is reported with its code (exit 1). |
| `verify <id>` | Runs the verify command from `{ROOT}`, prints its output, exit 0 only when it exits 0 and `expect` holds (else exit 3). While the upgrade worktree still carries a VERSION commit made outside this procedure, a repo step after upgrade-01 is refused before anything runs (exit 1, `<id> cannot run yet`) until its undo is committed (step 8). A commit the worktree made itself without its ledgers (upgrade-07's `git add -- .sumela/migrations-applied/` left out, or a commit before upgrade-07) is refused the same way, with the commit of those ledgers to make instead of an undo (step 8). While upgrade-03 is not recorded done and the doubt is whether the worktree made such a commit (made before upgrade-03 was recorded, or one it made rewritten by a rebase), upgrade-03's verify goes through: only the apply that ran passes it. A note that only names files for the user to decide (step 8) holds nothing back. |
| `record <id> done\|declined\|not-applicable` | Writes the ledger entry (`done` checks the requires and verifies first). Repo steps record only in the upgrade worktree; while it still carries a VERSION commit made outside this procedure, a repo step after upgrade-01 is refused (exit 1, `<id> cannot run yet`) until its undo is committed, and a commit the worktree made itself without its ledgers until those are committed (step 8); `record upgrade-03 done` goes through while upgrade-03 is not recorded and the doubt is whether the worktree made such a commit, as its verify does. |
| `rollback <id> --confirmed-by-user` | Removes the ledger entry, runs the step's `rollback:` line from `{ROOT}` (the entry comes back if the line fails); the step is pending again. Repo steps roll back only in the upgrade worktree, and no more once the main checkout has reached the target (the merge). |
| `status [--scope …]` | Prints `pending_repo=<n> pending_developer=<n>`, and a second line `declined_repo=<n> declined_developer=<n>` when a step is declined. Offline: it never clones. |
| `lint [<file>…]` | The notes lint below; default: every notes file next to the runner. Exit 4 on a defect. |

Exit codes: 0 ok; 1 error (usage, a refused clone or notes, a failed command); 2 consent
required; 3 verify failed; 4 invalid notes. `--allow-untagged` accepts a clone that is not at a
release tag, for maintainer tests only: it works only with `SUMELA_MIGRATE_ALLOW_UNTAGGED=1` in
the environment. Only `plan` takes `--source` and `--trust-origin`; the other commands read the
clone `plan` recorded, checking offline that it is still clean, at the same commit, with the same
origin. The PowerShell runner takes the same commands with `-Source`, `-TrustOrigin`, `-Scope`,
`-ConfirmedByUser` and `-AllowUntagged`.

**What the runner does not trust.** The release clone's own git configuration: no fsmonitor
hook, untracked cache or relaxed stat check applies to its checks, and the tag check runs
`git ls-remote` against the trusted URL from outside every repository, so no
`url.<x>.insteadOf` in the clone can redirect it; it passes on only https, ssh, git and file of
`GIT_ALLOW_PROTOCOL` (https, ssh and git when unset), and adds git's file transport for a local
repository only for the exact path the user confirmed. A clone path with a control character (a
newline) is refused, and so is a notes file committed as a symlink: notes are read only from
regular blobs at HEAD, with `git cat-file`.

**Windows paths.** Both runners record, print and hand each step paths in the form git for Windows
prints (`C:/x`), whatever form they were given (`/c/x` from Git Bash, `C:\x` from PowerShell): Git
Bash does not convert a path that holds `'`, `` ` ``, `*`, `?`, `[` or `]` for git, which then
cannot open it. For the same reason a local-path origin matches the project's upstream (or the
`--trust-origin` URL) in any spelling of that path: `/c/x`, `C:\x`, `c:/x` and `file:///C:/x`
are one path (other MSYS paths, such as `/tmp/x`, as Git for Windows' `cygpath` maps them).
Nothing else is folded: another drive, directory or letter case past the drive is refused.
Matching a local path does not by itself allow git's file transport: see steps 1 and 2.

**Where steps run.** `{ROOT}` is the install root of the upgrade worktree once `upgrade-01` has
recorded it with `set worktree=…`, else of the main checkout (the first entry of
`git worktree list`), where only `upgrade-01` and `verify` work; developer steps run in the
checkout the runner runs in. `{SRC}` is the release clone (repo steps only). The runner sets
`SUMELA_MIGRATE_SRC` and `SUMELA_MIGRATE_ROOT` for each command. On Windows, the PowerShell runner
uses `run.ps1`/`verify.ps1`/`rollback.ps1` when a step has them and scripts may run; otherwise it
runs the bash line through Git Bash, located at `<git --exec-path>/../../../bin/bash.exe` or
`…/usr/bin/bash.exe`. `update.ps1` runs the `update.sh` beside it through that same Git Bash, so
both forms of an updater line run one updater.

**Selection.**

- Repo scope: every `upgrade.md` step, plus every repo step of each version in (`from`,
  `target`], without a ledger entry and not moot (`until` ≤ `target`). `from` is the installed
  version the upgrade started from and `target` the clone's `.sumela/VERSION`, both kept in
  `migrate.state`, so the steps after the apply stamps VERSION stay listed. A `ledger: none`
  step is listed only while `--source` is given; without it, `plan` names it on a line of its
  own while it is unrecorded.
- Developer scope: every developer step of the installed notes with a version ≤ the installed
  VERSION, without a ledger entry, not moot (`until` ≤ the installed VERSION) and not for another
  platform (`#@ platform: windows` off Windows). A teammate who
  pulls an upgrade therefore sees the developer steps of every version they skipped.
- A declined step stays listed (as declined), whatever the version range, until it is redone.
- Order: the `when` phase (`pre-update`, `update`, `post-update`, `finalize`, `quiet-window`,
  `first-session`), then the version (`upgrade.md` steps count as `target`), then the id, with
  `requires` respected.
- Complete: the main checkout's committed VERSION reached the target and the target's ledger
  is there (the upgrade is merged there; a VERSION commit without one leaves the upgrade open).
  `plan` then removes `migrate.state`. Before that, with every repo step recorded, the state
  stays for the rollbacks (it goes too when the upgrade worktree is gone); `status` reports
  nothing pending and stays silent.

**Ledgers.**

- Repo: `.sumela/migrations-applied/<id>` in `{ROOT}` (`upgrade-<NN>@<target>` for `upgrade.md`
  steps), with `status:`, `at:`, `version:` and `source:` (the release clone's tag and commit)
  lines. It is tracked, lands in the upgrade PR, and is added to the provenance record's
  `files`, so the review guard treats it as a framework write.
- Developer: `migrations.log` in the per-developer state directory
  (`${XDG_STATE_HOME:-~/.local/state}/sumela/<key>/`, `%LOCALAPPDATA%\sumela\<key>\` on
  Windows), one `<id><TAB><status><TAB><UTC>` line per entry, mode 0600; the newest line for an
  id wins.
- Procedural (`ledger: none`) repo steps leave no tracked entry: their verify is the evidence
  (for `upgrade-07`, the subjects of the first-parent commits from the one that last carried
  upgrade-06's ledger to HEAD). `record` notes them in `migrate.state`, so a resumed
  `plan --source` does not list them again. They belong to the worktree they were recorded in:
  `set worktree=` clears them, also for the same path (a worktree made again there).

## The format

One fenced `sumela-step` block per step, made of `key: value` lines. Full-line `#` comments are
allowed; inline comments are not, because a value is a verbatim command. Blanks around a value
are dropped. Prose outside the blocks is ignored.

A key added after v0.20.0 is written on a `#@` line (`#@ platform: windows`). A v0.20.0 runner
refuses notes with a key it does not know (exit 4, nothing runs from them), but skips a `#`
line, so it still reads the step, only without that key; later runners ignore a `#@` key they
do not know. So a `#@` key must be one a runner may miss without harm. `lint` refuses an
unknown one, a plain `platform:`, and an older key on a `#@` line.

| Key | Value |
|---|---|
| `id` | `<X.Y.Z>-<NN>` in `<X.Y.Z>.md`, `upgrade-<NN>` in `upgrade.md` (required) |
| `title` | one line (required) |
| `scope` | `repo` or `developer` (required; `upgrade.md` holds repo steps only) |
| `when` | `pre-update`, `update`, `post-update`, `finalize`, `first-session` or `quiet-window` (required) |
| `requires` | step ids of the same scope, space- or comma-separated; each must be recorded `done` first |
| `consent` | `none`, `confirm` or `explicit` (typed) (required) |
| `run` | the command, or `-` when the agent performs the step (required) |
| `run.ps1`, `verify.ps1`, `rollback.ps1` | the PowerShell forms |
| `verify` | the read-only check of the step's artifact (required) |
| `expect` | `exit0`, `non-empty`, `empty`, `equals:<s>` or `match:<ERE>` against the verify output (required) |
| `rollback` | the command that undoes the step (for a repo step: before the merge, in the upgrade worktree) |
| `agent` | the instruction for the agent: required when `run` is `-` |
| `ledger` | `none` for a procedural step that leaves no ledger entry |
| `until` | `<X.Y.Z>`: the step is moot once the release (repo) or the install (developer) reaches it |
| `#@ platform` | `windows`: a developer step only a Windows checkout needs. Elsewhere the runner does not list, count or run it (`show` says why), whatever its ledger says. Windows is what the runner runs under: Git Bash, MSYS2 or Cygwin for bash, `OS=Windows_NT` for PowerShell; WSL is Linux |

**Placeholders.** `{SRC}`, `{ROOT}` and `{TARGET}` are the only substitutions. In commands,
`{SRC}` and `{ROOT}` become `${SUMELA_MIGRATE_SRC}` and `${SUMELA_MIGRATE_ROOT}`
(`${env:…}` in PowerShell), so a path with spaces or quotes is never parsed again; they must
therefore sit inside double quotes (a `$( … )` opens its own quoting context). `{TARGET}` is the
release being installed (the clone's `.sumela/VERSION`, checked against
`[0-9]+.[0-9]+.[0-9]+(-rc.[0-9]+)?`; for a developer step, the installed version), substituted
literally, and inside a `match:` expect with its dots escaped. In `title` and `agent`, all three
are shown as plain values.

**The lint** (`lint`; it also runs on every notes file the runner loads):

- every file parses, and its name is `upgrade.md` or `<X.Y.Z>.md`; every block has the required
  keys, known keys only, once each, and valid values;
- ids match their file's version, once each; every `requires` resolves within the same scope,
  without a cycle; a `pre-update` repo step of a version requires `upgrade-01`;
- every `expect` form is valid; a `match:` pattern compiles and avoids POSIX classes and
  backslash escapes before a letter or digit, so both runners read it alike;
- every runnable step has a `run.ps1`, or a `run` line starting with `bash`, which the PowerShell
  runner sends to Git Bash;
- only `{SRC}`, `{ROOT}` and `{TARGET}` appear, the first two inside double quotes in commands;
  a developer step never uses `{SRC}` (a teammate has no release clone);
- `consent: none` only on a `run: -` step or a read-only one, and with a read-only verify: its
  `run`, `run.ps1`, `verify` and `verify.ps1` (each one it has; a `run: -` has no run line) is
  exactly one of these shapes. A word is plain: `[A-Za-z0-9_./:=@%+-]` characters, not starting
  with `@` (PowerShell splats `@name`), or one whole double-quoted string of those, spaces and
  commas; `{SRC}`, `{ROOT}` and `{TARGET}` may appear in either. Anything else is refused, so
  bash and PowerShell split the line alike: a tab, `#`, `$`, a backtick, `;`, `&`, `|`, `<`,
  `>`, parentheses, braces outside a placeholder, a single quote, a backslash, globs, `~`, `!`,
  a comma outside a string (an array in PowerShell), a quote inside a word, an empty string,
  and every non-ASCII character (PowerShell reads curly quotes as quotes and en dashes as
  dashes):
  - `bash <script.sh> [--source <dir>] <mode>`, where `<script.sh>` is a relative path or one
    under `{SRC}` or `{ROOT}`, and `<mode>` is one of `--plan`, `--plan-check`, `--status`,
    `--check`, `--verify-applied`, or `--has-baseline <name>`, and nothing else;
  - `bash <path>/validate-structure.sh`, with no argument;
  - `git [-C <dir>] config [--local|--global|--worktree] --get <key>`, where `<dir>` does not
    start with `-`;
  - for `run.ps1`: `powershell|pwsh [-NoProfile] [-NonInteractive] -File <script.ps1>
    [-SourceDir|-Source <dir>] <mode>`, where `<mode>` is one of `-Plan`, `-PlanCheck`,
    `-Status`, `-Check`, `-VerifyApplied`, or `-HasBaseline <name>` (or the bash forms), or
    the `git config` shape;
- the same shapes decide which developer verifies `plan` may run on its own (applied to the line
  that will run: `verify.ps1` when the PowerShell runner would use it);
- every `run: -` step has a `verify` and an `agent:` line; `until` is above the file's version.

## Writing notes (maintainers)

- Put a step in `upgrade.md` only when every release needs it; anything else goes into the
  version's own file. Make each step idempotent, verifiable by an artifact, and safe to resume.
- Every change to a tracked file or a setting needs consent. A step that loosens a control needs
  `explicit`.
- Run `bash scripts/sumela-migrate.sh lint` and `bash tests/test_migration_notes.sh` (the lint
  plus an end-to-end run of every repo step and every repo rollback on a v0.19-shaped project)
  before a release, and cut the release as `vX.Y.Z-rc.N` first.
