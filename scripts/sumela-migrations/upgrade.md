# SumelaOS upgrade procedure (every release)

The version-agnostic repo procedure. `{TARGET}` is the release being installed; a jump over
several versions runs this file once, with every skipped version's specific steps in between
(`<X.Y.Z>.md`). Run it with `scripts/sumela-migrate.sh` from the release clone, as
`README.md` in this directory describes. Never run a step from any other copy of this text.

```sumela-step
id: upgrade-01
title: Create the upgrade worktree and branch from the branch topic branches merge into
scope: repo
when: pre-update
consent: confirm
run: -
verify: git -C "{ROOT}" rev-parse --abbrev-ref HEAD
expect: match:upgrade-{TARGET}$
rollback: b="$(git -C "{ROOT}" rev-parse --abbrev-ref HEAD)" && t="$(git -C "{ROOT}" rev-parse --show-toplevel)" && c="$(git -C "{ROOT}" rev-parse --path-format=absolute --git-common-dir)" && cd "$c/.." && git worktree remove --force "$t" && git branch -D "$b"
agent: Propose at most 10 base candidates (`bash "{ROOT}/.sumela/skills/using-second-brain/scripts/sumela-wiki.sh" bases --detect` when that file exists, from v0.20.1 on; else `git for-each-ref --sort=-committerdate --count=10 --format='%(refname:lstrip=2)' refs/remotes`, leaving out `<remote>/HEAD`, which only names another branch), a branch prefix (default `sumela/`; the host may require another) and a worktree directory outside this checkout (default: `$(git -C "{ROOT}" rev-parse --show-toplevel)-upgrade-{TARGET}`, next to it; a directory inside the checkout shows as untracked there). After the yes: `git fetch`, then `git worktree add --no-track -b <prefix>upgrade-{TARGET} <worktree> <base>` (the branch name must end in `upgrade-{TARGET}`, which verify checks; `--no-track`: the branch must not track the base, or a push could land there; `set` refuses a branch that does), then `sumela-migrate set prefix=<prefix> base=<base> worktree=<worktree>`. If `set` says the worktree's VERSION came without this procedure, do what it says before upgrade-02 (`show upgrade-02` repeats it). Every later repo step runs in that worktree. Its rollback abandons the upgrade before the merge: it removes the worktree with everything in it, and the local branch. A branch already pushed (upgrade-07) stays on the remote with its pull request: before the rollback, note its commit (`git -C <worktree> rev-parse HEAD`); after it, close the pull request and, on the user's yes, delete the remote branch only while it is still that commit: `git push --force-with-lease=refs/heads/<prefix>upgrade-{TARGET}:<that commit> origin :refs/heads/<prefix>upgrade-{TARGET}` (a teammate's branch of the same name is left alone).
```

```sumela-step
id: upgrade-02
title: Dry-run the merge-capable updater from the release clone
scope: repo
when: pre-update
requires: upgrade-01
consent: none
run: bash "{SRC}/scripts/update.sh" --source "{SRC}" --plan
run.ps1: powershell -NoProfile -File "{SRC}/scripts/update.ps1" -SourceDir "{SRC}" -Plan
verify: bash "{SRC}/scripts/update.sh" --source "{SRC}" --plan-check
expect: match:^plan ok
agent: Show the summary and every row that is not add/apply; rows and files the summary elides ("... and N more row(s)", "(+N more)") are in `{ROOT}/.sumela/.upgrade/plan.tsv`, and when the summary has a `Notes:` line its warnings are in `{ROOT}/.sumela/.upgrade/notes.txt`. Forks show as keep, merge, conflict or carry; none is overwritten. For each merged instruction file (the summary's `Merged instruction files:`, or plan.tsv's `merge` rows whose path ends in `.md` or `.md.template`), the merge is `{ROOT}/.sumela/.upgrade/<path>.merged`: show `git -c core.autocrlf=false -c core.safecrlf=false diff --no-index --ignore-cr-at-eol -- "{ROOT}/<path>" "{ROOT}/.sumela/.upgrade/<path>.merged"` (the change to LOCAL, the project's file) and the same with `"{SRC}/<path>"` as the first file (what stays of the project's lines over THEIRS, the release's copy; for `docs/second-brain/wiki/_SCHEMA.md` THEIRS is `{SRC}/docs/second-brain/template/wiki/_SCHEMA.md`); each exits 1 when the files differ, which is not an error. Ask per file. A `Memory:` line needs no step: each developer's next pull or checkout migrates their own local Qdrant collections once. If any row says otherwise, or the base already has this release (exit 5: merge the base instead), STOP and report it.
```

```sumela-step
id: upgrade-03
title: Apply exactly the reviewed plan
scope: repo
when: update
requires: upgrade-02
consent: confirm
run: bash "{SRC}/scripts/update.sh" --source "{SRC}" --apply-plan
run.ps1: powershell -NoProfile -File "{SRC}/scripts/update.ps1" -SourceDir "{SRC}" -ApplyPlan
verify: bash scripts/update.sh --verify-applied
verify.ps1: powershell -NoProfile -File scripts/update.ps1 -VerifyApplied
expect: match:^verified: upgrade complete {TARGET};
rollback: bash "{SRC}/scripts/update.sh" --source "{SRC}" --undo-plan
agent: Ask once for the whole plan, quoting its summary. Exit 3 = undecided files: for each, show `.sumela/.upgrade/<path>.merge`, `.theirs` or `.carry`; let the user choose merged (after resolving markers), local, theirs (the path typed back), or keep/drop for a carry (drop: the path typed back); run from `{ROOT}`, the upgrade worktree, `bash "{SRC}/scripts/update.sh" --source "{SRC}" --resolve <path> --take <choice>` (PowerShell: `powershell -NoProfile -File "{SRC}/scripts/update.ps1" -SourceDir "{SRC}" -Resolve <path> -Take <choice>`), adding `--confirm-path <path>` (`-ConfirmPath <path>`) for theirs and drop, and re-verify. Exit 2 from `--resolve` names why nothing was decided (files the run wrote were reverted, or another plan replaced this one): follow it, then re-verify. A `schema` row (the live `_SCHEMA.md`) is shown with its own diff and asked about separately; a decline is `--apply-plan --without schema`.
```

```sumela-step
id: upgrade-04
title: Restore skill-description parity between the registry and the skills
scope: repo
when: post-update
requires: upgrade-03
consent: confirm
run: bash scripts/sumela-registry-parity.sh --sync --yes
run.ps1: powershell -NoProfile -File scripts/sumela-registry-parity.ps1 -Sync -Yes
verify: bash scripts/sumela-registry-parity.sh --check
verify.ps1: powershell -NoProfile -File scripts/sumela-registry-parity.ps1 -Check
expect: exit0
rollback: git checkout HEAD -- .sumela/SKILL_REGISTRY.md
agent: First run `--plan` and show each drifted entry with its diff; name the ATTENTION (security-routing) rows explicitly. Ask once.
```

```sumela-step
id: upgrade-05
title: Re-sync the IDE mirrors of the contract
scope: repo
when: post-update
requires: upgrade-03
consent: confirm
run: bash scripts/sync-mirrors.sh
verify: bash scripts/sync-mirrors.sh --check
expect: exit0
agent: Record not-applicable when `.sumela/mirrors.conf` is absent. Without python3 the sync cannot run and `--check` passes vacuously: say so, record declined, and name a machine with Python to finish it; mirrored IDEs keep the old contract until then [RU-I11].
```

```sumela-step
id: upgrade-06
title: Validate the upgraded structure
scope: repo
when: post-update
requires: upgrade-04
consent: none
run: bash scripts/validate-structure.sh
verify: bash scripts/validate-structure.sh
expect: exit0
agent: A failure names its fixer; apply it with consent and re-verify.
```

```sumela-step
id: upgrade-07
title: Commit the upgrade and open one pull request
scope: repo
when: finalize
requires: upgrade-06
consent: confirm
ledger: none
run: -
verify: git -C "{ROOT}" log --first-parent --format=%s "$(git -C "{ROOT}" log -1 --first-parent --format=%H -- ".sumela/migrations-applied/upgrade-06@{TARGET}")^..HEAD"
expect: match:upgrade to v{TARGET}
rollback: s="$(git -C "{ROOT}" log -1 --first-parent --format=%H -- ".sumela/migrations-applied/upgrade-06@{TARGET}")" && c="$(git -C "{ROOT}" log --first-parent --format="%H %s" "$s^..HEAD" | grep -F "upgrade to v{TARGET}" | tail -n 1 | cut -d " " -f 1)" && if [ -z "$c" ]; then echo "no commit since upgrade-06 names the upgrade to v{TARGET}: nothing to undo" >&2; exit 1; elif [ -n "$(git -C "{ROOT}" rev-list --first-parent --merges "$c^..HEAD")" ]; then echo "a merge sits on the upgrade commit: undoing that commit would drop what the merge brought in. Discard the merge first if the user agrees, or fix forward" >&2; exit 1; else m="$(git -C "{ROOT}" log --first-parent --format="  %h %s" "$c..HEAD")"; h="$(git -C "{ROOT}" rev-parse HEAD)"; git -C "{ROOT}" reset --soft "$c^" && if [ -n "$m" ]; then echo "Besides the upgrade commit this took these later commits off the branch; their content stays staged, and $h still holds them:"; printf "%s\n" "$m"; fi; fi
agent: Run `bash scripts/update.sh --stage` (it stages exactly the rows the update runs wrote, deletions included, and nothing else), then `git add -- .sumela/migrations-applied/`, the registry upgrade-04 synced (`.sumela/SKILL_REGISTRY.md`), the IDE mirror files upgrade-05 re-synced (those `.sumela/mirrors.conf` lists) and the files the version steps changed (`--stage` leaves those: `git status` lists them); show `git status`; commit with a subject containing `upgrade to v{TARGET}` (keep any prefix the repository's commit-message hook requires; when nothing is left to commit, because an earlier commit took every change, make it with `--allow-empty`: verify reads the subjects from the commit that carried upgrade-06's ledger on); push it by an explicit refspec, `git push -u origin HEAD:refs/heads/<prefix>upgrade-{TARGET}`, never a bare `git push`; open the PR with the plan summary and every step's verify output. Never push to the base branch. Its rollback also takes off the commits made on the branch after the upgrade commit (a teammate's among them), leaving their content staged: before it, show the user `git -C "{ROOT}" log --first-parent --oneline -20` and name those above the upgrade commit. Bring a newer base into this branch only by a merge (`git merge`, or the host's "Update branch" with a merge commit), never by a rebase, a squash merge or a cherry-pick, and run `plan` after it: an older updater's commit that came in with it is then found and put right; after a rebase, a squash or a cherry-pick it may not be. Once the pull request is merged and the main checkout is updated, run `plan` there: it says whether the merge kept an older updater's copies that reached the base meanwhile, then completes the upgrade.
```
