# Release 1 follow-ups (open items found while implementing)

Companion to `2026-10-14-r1-second-brain-foundation-plan.md`. Each item names where it was
found and the task that should absorb it. Remove an item in the commit that resolves it.

## A. Review findings not yet applied

The fix agents received a truncated findings list for two tasks. All critical and important
findings were applied; these minor ones were not.

| Task | Finding | Summary |
|---|---|---|
| R1-13b | R13b-07 | A quoted `{PROMPT}` placeholder is accepted and silently corrupts runs |
| R1-13b | R13b-08 | `$CMP_DIR` is a logical path containing `//` on a default macOS `TMPDIR` |
| R1-13b | R13b-09 | The rule-phrase list misses common paraphrases (false fails in C3, C5) |
| R1-13b | R13b-10 | The shell write heuristic over-detects and misses writes (C5 ordering) |
| R1-13b | R13b-11 | Mismatched baselines only warn; the bypass refusal misses `--permission-mode auto` |
| R1-13b | R13b-12 | A duplicated `--scenario` reuses run directories with a confusing error |
| R1-13b | R13b-13 | Small accuracy gaps: XDG wording, handoff-file fallback scope, a hidden missing-handoff note, no re-read of the saved result |
| R1-03 | F8 | The `files` reader turns non-array shapes into paths (only the visible part was applied) |
| ~~R1-03~~ | ~~F9~~ | ~~An interrupted record write leaves a temp file that is not gitignored~~ — resolved in R1-07 (`.sumela/*.sumela-tmp.*` in the gitignore list) |
| R1-31 | review 4 | Filtering `_tasks/`/`_team/` deletions leaves points indexed before v0.20.0 un-pruned until R1-38's `--reconcile`; R1-38 must narrow this filter when closed records become ingestible (the 0.20.0 notes now say existing `_tasks/`/`_team/` pages stop being indexed, R1-14) |
| R1-08 | verify-2 #1 | Test gap: no lint case for a quote opened mid-word (`--source a"b --check"`); the code refuses it, but mutant `sh_quote_in_word` survives — add the case to both suites |
| R1-08 | verify-2 #2 | Nit: URL normalisation (`url_key`) treats `x` and `x.git` (and a trailing slash) as the same repository. Local paths: resolved in v0.20.0-rc.2. When the clone's origin is a local `x.git` and `.sumela/upstream.conf` names `x` (or the reverse), `--trust-origin` with the origin's exact path makes the tag check ask that confirmed path, never the upstream.conf spelling, and a warning names the project's upstream (`t_trust_origin_asks_the_confirmed_path`, both runner suites); without `--trust-origin` the consent refusal names the path that will be asked (the origin's) and says that `.sumela/upstream.conf` names another path on disk. Remote URLs: still open. A remote origin that differs from `.sumela/upstream.conf`'s URL only by a trailing `.git` or slash counts as the upstream, so the tag check asks upstream.conf's spelling and `--trust-origin` changes nothing: it cannot name a remote `x.git` fork of upstream `x` (safe: the plan is refused unless upstream.conf's URL has the tag on the clone's commit) |
| R1-03 | via R1-04 | The provenance library does not clean up its own scratch directory when interrupted (R1-04 routes template-less `mktemp -d` into its work dir as a workaround) |
| R1-31 | review 6 | Pre-existing: an extra ingest dir that contains the wiki brings back `_INDEX`, `_LOG`, `_SEARCH_INDEX`, `_SCHEMA` and `_improvement-queue/` (apply the resolved-path exclusion to the wiki-only exclusions too) |
| R1-33 | R1-10 review | Decide before v0.20.1's S1 (moved from R1-15, which closed without it). (1) The §3.3 gate rule, which `--compare` follows literally, fails identical data at §6.1's minimum samples: a 5 pp margin on a 10% share needs about 200 sessions a side (identical 3 of 30 for Q14 gives an upper bound of 13 pp; identical 16 of 20 for Q16 fails too), and an absolute floor fails unless the interval's lower end clears it (A4 19 of 20, A15 28 of 30 fail). Options: wider margins, larger samples, or a different interval level. (2) Q14 reads exit codes only (§4.G). A run whose exit code a pipe or a later command decides (`\| tail` without pipefail, `; echo`, `&& git commit`) is now unclassified rather than a pass. The flagship's test runs are usually piped, so Q14 may stay `insufficient_sample` there unless test commands set pipefail. The Day-0 Q14 share came from output markers, so a comparison with it is loose. A rejected or `<tool_use_error>` test call still counts as a fail |
| R1-05 | rev2 5 | `--resolve` still acquires the source for every take (`merged` needs the release's merge pins, the stamp its commit), so offline it exits 1. It now clones the release the rows wait for, and upgrade-03 names `{SRC}`; skipping the clone for local, keep and drop would need the pins and the commit from the plan. Since v0.20.0-rc.2 a release candidate (`vX.Y.Z-rc.N`) can be installed from a full clone checked out at it: `--resolve` without `--source` after its partial apply clones `v<VERSION>`, which does not exist before the release (exit 1). upgrade.md's lines always pass `--source`, so the procedure is unaffected; recording the candidate's tag in `unresolved.tsv` would fix the bare form |
| R1-05 | rev2 16 | Per-row cost left: `classify` and `local_of` run in a `$( )` subshell per candidate, and `same_text` forks `cmp`/`tr`; the pending, exec-bit and symlink sets are precomputed now. A `classify` that sets a variable saves about two forks a row on Git for Windows |
| R1-05 | verify M-a | `--undo-plan` can put the pre-run bytes back over a committed upgrade when the developer committed the run's write together with an edit of their own and then edited the file again: HEAD holds neither `wrote` blob, so the entry stays. Nothing is lost (the current file goes to `.sumela/.upgrade/undone/`); a refinement could rebuild it with `git merge-file <HEAD's copy> <pre-run> <wrote>` |
| R1-33 | R1-14 Windows CI | The 5.1 start guard (every `.ps1` under `scripts/` but the dot-sourced libraries) is only simulated on macOS. From the Windows CI log so far: in a `[ ]` directory that matches nothing or several directories, and in `con`, the 5.1 starts read the right install, the relative `-File scripts/status.ps1` starts included; where `[ ]` matched a sibling install, every 5.1 start form read the sibling install. Shown by the powershell-5.1 lane of run 47448864947 on 2068e464, from its exit status only (the fixtures step passed; its job log was not read; each suite exits 1 on any failed assertion, and neither case named here has a skip path under 5.1): 5.1 runs the sibling's copy of the script, not the named file, and that copy stops with exit 1 before it reads any install, naming the script the command line names and itself (the sibling's path). `tests/test_status_rows.ps1` t_start_directory's one-other-directory case asserts this for all six starts (the start shim's `&`, a plain `-File` and the pick shim, each by full path and relative to the install), and `tests/test_update_merge.ps1` t01's release clone under `[ ]` for the plain `-File` start and the pick shim, before either clone's `update.sh` runs; the guard's stop rests on that. The stop acts under Windows PowerShell only, since pwsh 7 runs the named file (CI pwsh 7 lane); under pwsh 7 the tests take the edition test out of the copy the pick shim runs. Still to read from a 5.1 job log: which way each `con` start went in t_start_directory and t01 (entered; refused with exit 1, the directory named; or SKIP, no process starts there). All three pass, so a green step does not tell them apart |
| R1-33 | R1-14 Windows CI | Reasoned, not run: the guard compares the script path on the command line with `$PSCommandPath`, both through `GetFullPath`, and when they differ matches the first, read as a pattern, against the second. Whether .NET Framework's `GetFullPath` treats an 8.3 name such as `RUNNER~1` the same on both sides is not verified. If 5.1 ever gives the two in forms it does not reconcile, the guard does not fire and the script runs where 5.1 started it, and a copy 5.1 ran in place of the named one does not stop. Check on a 5.1 lane whose TEMP is in short form |
| R1-33 | R1-14 Windows CI | `status.ps1` calls `sync-mirrors.ps1` in its own session (`& $syncPs -Check`). On the 5.1 lane that call found the script in an install whose path holds `[ ]` that matches no other directory (t_bracketed_path's IDE-mirrors rows passed). Shown by the powershell-5.1 lane of run 47448864947, from its exit status only (see the start-guard row above): where `[ ]` matches a sibling install, 5.1's `&` ran the sibling's copy of `status.ps1` (t_start_directory's start-shim starts), and a `-File` start of `status.ps1` runs the sibling's copy, which stops with exit 1 before it reads anything, so such a start never reaches the `sync-mirrors.ps1` call. Reasoned, not run: a `status.ps1` started another way (`-Command`) can reach it; where the sibling install has `scripts/sync-mirrors.ps1`, 5.1's `&` then likely runs the sibling's copy in this session, as it did for `status.ps1`, and the guard does not stop a call made in a session |
| R1-33 | R1-14 Windows CI | Not covered by the start guard, reasoned, not run: a `-Command` start (Explorer's Run with PowerShell) has the script path inside the command text, not as an argument of its own, so the script neither goes back nor stops. Where `[ ]` matches a sibling install, 5.1's `&` then likely runs the sibling's copy, which works on the sibling. Covering it would mean reading the command text |
| R1-33 | R1-14 Windows CI | What a green 5.1 run shows. The powershell-5.1 lane of run 47448864947 on 2068e464 passed (from its exit status only: the job log was not read; each suite exits 1 on any failed assertion). `setup-memory.ps1` under `[ ]` finding its plugins (`tests/test_setup_encoding.ps1` t_memory_setup_bracketed_path) failed on an earlier 5.1 run and passes on that lane, where the case has no skip path, so its fix works on 5.1. `update.ps1`'s relative `-SourceDir` under `[ ]` (t01) and `bootstrap.ps1` under `[ ]` (t_bootstrap_bracketed_path) pass on macOS with and without their changes, and on that 5.1 lane with them (no skip path): they guard the result but do not show the changes were needed. Reasoned, not run: on 5.1 they may pass without the changes too; the earlier failing log shows only a relative `Test-Path -LiteralPath` failing, and `GetUnresolvedProviderPathFromPSPath`, `Copy-Item -Destination .` and `New-Item -Path` on relative paths under `[ ]` are untested there. `setup.ps1` under `[ ]` (t_setup_bracketed_path) and the lint of relative notes files (`tests/test_migrate_runner.ps1`) fail on macOS without theirs. Of the read-only cases (a hook, a quarantined domain rule and a bootstrap copy in the way), only the domain rule's needs Windows to fail without its fix: elsewhere a read-only file can still be deleted. That assertion in t_setup_bracketed_path has a SKIP branch for a date change during the run, and that lane's fixtures step spanned midnight UTC (23:42 to 00:02), so only its job log can show the assertion ran there |
| R1-33 | R1-14 Windows CI | Reasoned, not run on Windows: upgrade step 0's `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned -Force` skips the yes/no question an agent's shell cannot answer, and a policy set by Group Policy still wins (step 0 says to read the policy again); the guard comment's ISE case (a session opened on the script goes back to the directory it was started in) |
| R1-05 | R1-15 rc.2 design (TW-12) | Nit, pre-existing: a `--resolve` decision stands only while its file's raw blob equals the one `decisions.tsv` recorded (`standing()`), and `--verify-applied`'s kept loop compares raw blobs too, so a later CRLF re-checkout of such a file makes the next `--plan` ask about it again and fails that verify line (safe, never lossy). Since v0.20.0-rc.2 `decisions.tsv` carries a fourth column, the CR-stripped blob, which the decided-rows check of `--verify-applied` uses; `standing()` and the kept loop could use it as well |
| R1-04 | R1-14 Windows CI | Test gap: `materialize_index` in `scripts/update.sh` now resolves its `<ref>:<path>` to an object id, as `materialize` does, but only defensively. Its callers pass `HEAD:<prefix>` and `<commit id>:<prefix>`, which MSYS2 leaves alone, so no caller or test passes a ref with a `/` (t82 covers `materialize` and the base checks). A caller that names such a ref needs a t82 case |
| R1-05 | R1-14 Windows CI | Optional hardening: `scripts/sync-shared-rules.py` prints CR LF on Windows (Python's text-mode stdout). `update.sh` drops the CR since R1-14 (t47); adding `newline="\n"` to its `sys.stdout.reconfigure(...)` would let every reader (`status.sh`, `status.ps1`, `setup.sh`) skip that care |
| undecided | R1-15 rc.2 review (A, R5-1) | Not detected: an older updater's commit brought onto the upgrade branch after the upgrade's own commit by a squash merge (`git merge --squash`) or a cherry-pick. Neither leaves the stamp in the branch's history; the commit that brings its copies cannot be told by trees from a commit of the upgrade's own later steps that wrote the same copy (upgrade-05's mirror re-sync, upgrade-04's registry sync, committed after the VERSION commit), so a rule on trees alone would put back the old mirror block over a recorded upgrade-05. Since rc.2 upgrade-07's agent line, README step 8, ADOPTION_GUIDE and CHANGELOG say to bring a newer base into the upgrade branch only by a merge, then run `plan`. v0.20.1: once upgrade-03 is recorded, a content check (upgrade-03's own verify, `update.sh --verify-applied`, names a kept fork that changed since the apply) with a consented `update.sh --recover-forks --from <the commit before the one that changed it>`, provided the happy path stays green (upgrade-04 and upgrade-05 may change files the apply wrote) and the user can accept a change as their own; tests for squash and cherry-pick in both suites |
| undecided | R1-15 rc.2 review (B, R5-2) | Since rc.2 a late stamp's files that only the user can decide hold no step back (a note, `stamp_note` exit 3, `stampGate` false): a file both the upgrade and the base changed before the stamp (no clean three-way merge into the stamp's copy), and every file after a rebase whose branch reflog is gone (`core.logAllRefUpdates=false`, or expired), where the branch's copy before the rebase is unknown. Gating them would leave no way forward when the user keeps the stamp's copy (or the copy is the upgrade's own, rewritten by a rebase of its pushed branch). v0.20.1: for the no-reflog rebase, tell a fork from a release update by the release clone (the stamp's parent's copy against the release's copy at `v<from>`: unchanged means the stamp only installed the release's copy), so the forks can be put back and gated; for both-changed files, a recorded "kept as is" answer that clears the note |
| R1-32 | R1-16 review (Windows) | R1-16 ran on macOS only (bash 3.2, pwsh 7); its Windows-only paths are reasoned, not run: `Get-GitBash` against a real Git for Windows install (its two real-machine tests self-skip elsewhere), `core.hooksPath=/dev/null/sumela-wiki-no-hooks` as Git Bash passes it to git (path conversion), the PowerShell ReadOnly-attribute and mode handling of the write primitives, the case-mismatch tests (they self-skip on a case-sensitive file system) against 8.3 short names under `%TEMP%`, and the whole of `tests/test_wiki_common.ps1` on Windows PowerShell 5.1. Read the Windows lanes of the first CI run before the v0.20.1 candidate tag |
| R1-32 | R1-17 review (Windows) | `Invoke-WikiGitRaw` (lib/wiki-bases.ps1) is the first code that writes to a child's stdin from PowerShell. On Windows PowerShell 5.1 (.NET Framework), `Process.StandardInput` takes `Console.InputEncoding`, and under code page 65001 its preamble (a BOM) may reach git before the first line; the fix sets `[Console]::InputEncoding` to UTF-8 without BOM around `Start` and restores it, unverified. Run `tests/test_wiki_bases.ps1` under 5.1 once with `chcp 65001` in the first Windows CI run before the v0.20.1 candidate tag. Also on git < 2.44 `GIT_NO_LAZY_FETCH` is ignored, so a partial clone can still lazy-fetch there (documented in the module header) |
| R1-36 | R1-18 review (perf) | `entry --next-id` over many DISTINCT large copies is dominated by the copy reader: 13 different 512 KB registers take about 3 s (identical copies are read once through `--distinct`, about 0.4 s). Accepted for v0.20.1 (numbering runs at close-out, rarely); revisit with a `git grep`-style token scan if a flagship register grows that way |
| R1-38 | R1-19 review | A record's frontmatter `title:` is written raw, not as strict YAML. A title with `: ` or a leading quote reads fine in the tool but not in a strict YAML parser. Quote it on write (and read both forms), or document that records are not strict YAML |
| R1-32 | R1-19 review (Windows) | R1-19 ran on macOS only (bash 3.2, pwsh 7, tr-TR and en-US). Not run on Windows: the timing of task writes under Git Bash (about 0.5–0.6 s on macOS against a 1 s gate) and under PS 5.1 reads; the lock's boot identity from `/proc/stat` btime (Cygwin/MSYS); `stat` mtime in the tier pick; and pid liveness through Git Bash. Run `tests/test_wiki_tasks.{sh,ps1}` on the Windows lanes before the v0.20.1 candidate tag |
| R1-36 | R1-19 review (perf) | On the scale fixture, R1-19's reads grew across four review rounds. They are within the gates (`task rule` ≤1 s; the digest's 2 s), with little headroom on PowerShell:<br>• `show --payload --task`: 0.64–0.69 s in bash, 1.1 s in pwsh<br>• `show --payload` by resolution: 0.8 s in bash, 1.4–1.6 s in pwsh<br>• `list`: 0.75–0.83 s in bash, 1.3–1.4 s in pwsh<br>The cost is the two-way difference pass and the entry signatures. The digest reads through the same view |
| R1-36 | R1-20 review | A shared state-directory finder: `wiki_notice` and R1-20's `_wtm_state_dir` both find it, and the two twins overwrite each other's remembered `state-dir` entry (2 git calls on a twin switch) |
| R1-32 | R1-19b (Windows) | R1-19b ran on macOS only. The Windows lanes run `tests/test_wiki_task_merge.sh` and `tests/test_wiki_task_legacy.sh` (picked up by `tests/test_wiki_*.sh`) under Git Bash with `core.autocrlf=true`. Read them before the v0.20.1 candidate tag:<br>• `--resolve` on a CRLF conflicted file (the stages are LF blobs; the line numbers of hand lines). Reasoned, not run: it writes the result as LF and stages it;<br>• import-legacy's temporary worktree under `TMPDIR` and `git worktree move` into `<git common dir>/sumela-import/` through Git Bash path conversion;<br>• archive reads under MSYS awk's text mode;<br>• the timed checks (`verify-merge` over 50 merges ≤10 s, `merge --from` ≤5 s) and the suites' share of the windows job's 60-minute limit |
| R1-32 | R1-19b (Linux) | `t_entry_core_and_postcheck` compares `entry_core` and `merge_postcheck` under gawk and mawk when installed. It SKIPs on macOS, so GNU awk/mawk parity is pending: read the first Linux CI run |
| R1-32 | R1-20 (Windows) | R1-20 ran on macOS only: run `tests/test_wiki_team.{sh,ps1}` on the Windows lanes; check the stat-flavor guess under Git Bash (`$OSTYPE` msys → GNU) and the stat shims' PowerShell test (it self-skips on Windows); count processes (the bash CLI spawns about 60–75 on wsf_build, 29 of them awk); measure pwsh spawn cost (about 30–40 ms per git call from .NET on macOS) and the CLI (about 1.2–1.3 s on macOS on wsf_build) |
| R1-32 | R1-21, R1-22 (Windows) | Both ran on macOS only. Run the digest and lint suites on the Windows lanes (Git Bash, PS 5.1) before the v0.20.1 candidate tag:<br>• times: an empty PowerShell start takes 300+ ms there, so the PowerShell suite prints its times without judging them. Measure the digest, and decide on a speed-up of the PowerShell twin before v0.20.1;<br>• the `:(glob)` pathspecs in lint, which Git Bash's path conversion may rewrite;<br>• `touch -t` and `-nt`; `~` in paths; the integrity check the PowerShell digest runs through Git Bash; `env -i` |
| R1-32 | R1-21, R1-22 (Linux) | The digest and lint suites have not run under gawk and mawk: read the first Linux CI run |
| R1-36 | R1-21, R1-22 (perf) | • The team section is about half of a PowerShell digest.<br>• The digest's first run in a clone: 2.0–2.5 s in bash, 2.6–3.8 s in PowerShell.<br>• lint: 17 s on a 5 MB `_LOG.md`, 9.5 s when 500 records change in one commit |
| R1-24 | R1-21, R1-22 | An agent's `task lift` of a user's rule is not reported at commit; the digest shows it for 7 days, and `task-records.md` says so. Still to decide: whether lint should report it |
| undecided | R1-22 | A rule dropped in a rebase resolution that goes straight to `git rebase --continue` is reported by nothing when only the branch held it: no pre-commit hook runs there, and no merge commit exists for `verify-merge` |
| undecided | R1-32 (updater) | Two limits of the search for files an older updater overwrote: a file is named only while HEAD still holds that updater's exact copy; and from a shallow source, where the older releases' templates may be missing, a live `_SCHEMA.md` that is one of them could be offered for recovery without need (reasoned, not run; the step asks first) |
| undecided | R1-32 (lock) | Two MSYS installs on one machine do not see each other's process ids, so one can take the other's live lock for a dead one. The 60 s total limit of the lock's wait has no test of its own |
| R1-20 | R1-21, R1-22 | • The push offer quotes a single quote the POSIX way; PowerShell reads it differently.<br>• `team show` misses the reader's own pushed branch past 8 newer pushed refs.<br>• `_wtm_cache_dir`'s symlink check may never fire, because `--path-format=absolute` resolves links: verify |
| R1-32 | R1-28b (Windows) | `tests/test_wiki_reviewtree.sh` and `tests/test_memory_commit_flow.sh` ran on macOS only: read them on the Windows lanes before the v0.20.1 candidate tag |
| R1-30 | R1-30 | Before the sign-off, verify in a live default-mode session that the rule `wiki-digest-bash` matches the digest command, so that no approval prompt appears (needs the user) |
| undecided | R1-26 | On a branch without a task record, finishing promotes `AD candidate (deferred)` lines of its summaries to ADs without a new ask, as v0.19 did |
| R1-32 | R1-22b, R1-30 (Windows, Linux) | The hooks (`tests/test_hook_task_block.sh`: process groups, the 8 s limit, the printed repair command) and the settings helper (`tests/test_claude_settings.{sh,ps1}`) ran on macOS only: read them on the Windows and Linux lanes before the v0.20.1 candidate tag |

## B. Pre-existing defects found during Release 1 work

1. **Windows PowerShell 5.1 cannot parse five shipped scripts** (found by R1-02):
   `scripts/setup.ps1`, `setup-memory.ps1`, `status.ps1`, `sync-mirrors.ps1`, `update.ps1`. They
   are UTF-8 without a BOM and contain non-ASCII characters, so 5.1 reads them as ANSI and a
   string ends early. `powershell -File scripts/setup.ps1` (as ADOPTION_GUIDE documents) fails
   on such machines. The CI 5.1 parse step tolerates exactly these five by name; each owner
   deletes its line when fixing the file. **Fixed in R1-07:** `setup.ps1`, `setup-memory.ps1`
   (ASCII-only, removed from the exemption list). **Fixed in R1-11:** `status.ps1` (ASCII-only,
   its em dashes printed from `[char]0x2014`; removed from the exemption list). **Fixed in
   R1-06:** `update.ps1` (now an ASCII-only wrapper that runs `update.sh` through Git Bash;
   removed from the exemption list). **Fixed in R1-14:** `sync-mirrors.ps1` (ASCII-only, UTF-8
   `[IO.File]` IO, `tests/test_sync_mirrors.ps1` checks it against `sync-mirrors.sh` byte for byte);
   the CI exemption list is now empty. Left open: on Windows, Windows Python makes
   `sync-mirrors.sh` write CRLF while the `.ps1` writes LF (the twin test strips CRs there).
   Also fixed in R1-14: `setup.ps1` ran `setup-memory.ps1` through `pwsh` by name, which stops
   setup on a machine with only 5.1; it now uses the running host, and when it fails both setups
   print a [WARN] line naming the command that runs it again (setup's exit code is unchanged).
1b. ~~`setup.ps1` writes ANSI on Windows PowerShell 5.1~~ — **fixed in R1-14:** every text read
   and write (55 calls, `Select-String` included) goes through `[IO.File]` UTF-8-without-BOM
   helpers; `tests/test_setup_encoding.ps1` scans for bare calls and emulates 5.1's cp1252 default.
1c. **Tests talk to the real local Qdrant.** Setup/update fixtures (incl. smoke's setup runs)
   create collections on `localhost:6333` when Qdrant is up; about 19 all-empty test groups
   (`inst-*`, `proj-*`, `skipall-*`, `applyall-*`, `a-*` …) were found on the maintainer's
   machine. Every fixture must export `QDRANT_HOST=127.0.0.1 QDRANT_PORT=1` (R1-04's `fx_env`
   already does); then offer the maintainer a one-time cleanup of the empty test groups.
3. **pre-commit skips renames and deletions**: `.sumela/git-hooks/pre-commit` uses
   `git diff --cached --diff-filter=ACM`, so a commit whose only agent-surface changes are
   renames or deletions is not validated (R1-12 review F7, verified, not applied). Since R1-22
   such a commit gets lint's warnings when it touches the wiki; the validation still skips it.
4. **Control-weakening list**: add `SUMELA_DISABLE_PRECOMMIT=1` to the lists in
   `.sumela/skills/secure-coding-standard/SKILL.md` (line ~16 and the step-7 grep ~99) and in
   `.sumela/rules/security_protocol.md` (R1-12 review F2).
5. **Monorepo-subdirectory installs**: the `wiki_pages` and `code_chunks` prunes never match
   and the incremental code ingest skips changed files, because the hook passes
   repo-root-relative paths (R1-12 review F6).
6. **Self-modification guard**: the gitignored provenance record outlives the upgrade commit,
   so the guard vouches for any changed path listed in its `files` (R1-03). Consider with the
   Release 2 review work.
7. **Doc alignment**: the plan's R1-03 text and the spec still describe the wider
   "preserve every path in `files`" rule; the library header is the narrower, correct one.

7b. **Git for Windows' awk (MSYS2 gawk) opens files and stdin in TEXT mode** (found by the
   Windows CI run of R1-07): any bash script that reads a tracked file with awk and writes the
   result back silently turns CRLF into LF there. R1-07 now passes `-v BINMODE=3` to every awk
   and refuses a rendering that lost CRs. **Audit every other awk that rewrites files** —
   `scripts/sumela-migrate.sh`,
   `scripts/lib/sumela-provenance.sh`, `scripts/lib/sumela-gitignore.sh`, the hooks — and
   apply the same rule, with a stub-awk test like R1-07's. Two more Git Bash traits for tests
   (found by the Windows CI): grep does not see the CR of a CRLF line (count CRs with `tr -cd '\r'`),
   and `$( )` drops at most the CR of the last line and keeps every other one (map CR to a
   visible character before capturing; strip it from each line a script parses, as `update.sh`
   does for the shared-rule sync since the Windows CI failed t47).
8. ~~Hooks and `scripts/*.sh` checked out with CRLF in Windows consumers~~ — **fixed in R1-14:**
   `scripts/lib/sumela-gitattributes.list` (framework paths only, never a repo-wide `*.sh`) is written
   by both setups for new installs; existing installs get it through repo step 0.20.0-02 and each
   Windows developer re-checks out the pinned CRLF files with step 0.20.0-03. Left open:
   - `update.sh` reconciles `.gitignore` but not these lines, so a later framework script under
     `scripts/` whose name lacks the `sumela-` prefix needs a list line (tests/test_setup_gitattributes.sh
     fails until it has one) plus a migration step, unless the updater learns to reconcile them.
   - In a monorepo (two or more installs), setup copies `_dispatch.sh` to `<git root>/.sumela-hooks/`
     (four extension-less hooks it asks you to commit); a subdirectory install's `.gitattributes`
     cannot pin them and 0.20.0-03 scans only `scripts/` and `.sumela/`, so a Windows teammate's
     CRLF copies break every hook that bash in WSL or a container runs (Git Bash runs them) while
     the step verifies (R1-14 review round 2, rated important; re-running setup re-copies them as
     LF). Needs a root-level pin written by setup plus a step.
   - `sumela-eol` treats OneDrive cloud placeholders (reparse points) as missing, and a
     sparse-checkout gap gets the wrong advice (`git checkout -- <path>`) and never verifies.

## C. Operational notes

- **R1-06 (2026-11-19):** `update.ps1` runs `update.sh` through Git Bash, so plan.tsv, applied.tsv,
  decisions.tsv, unresolved.tsv, the record and every output line have one source, `update.sh`;
  there is no PowerShell twin to keep in step. Its floor marker is `Invoke-GitBashUpdater`. It
  exports `SUMELA_UPDATER_PS1` (its own path) so `update.sh` prints next-step commands in
  `update.ps1`'s form (internal plumbing: `tests/test_env_tables.sh` lists it).
- **R1-06 review, left open:** `scripts/sumela-migrate.ps1`'s `Find-GitBash` falls back to
  `usr/bin/bash.exe` without putting `usr/bin` and `mingw64/bin` on the step's PATH (bash lines
  then miss `dirname`, `awk`, `git`); `update.ps1` prepends them, the runner needs the same in
  `Invoke-StepLine` (more than a one-line change). The runner and `scripts/lib/sumela-state.ps1`
  still detect Windows by `$env:OS`; `update.ps1` uses `[Environment]::OSVersion.Platform`, but
  the runner's suite simulates Windows through `OS=Windows_NT`, so switching it needs that suite
  changed too.
- **Verify on real Windows when tests are switched back on (release task):** `tests/test_update_merge.ps1`
  under 5.1 and pwsh 7 through `bin/bash.exe` (t03's values: `'`, `*`, `{a,b}`, `~`, `@file`,
  `%PATH%`, `!x!`, a backtick, `[1]`, non-BMP, U+FF02; t05's Windows-only fake-git layouts: the
  `usr/bin` fallback through a junction, no bash, a failing `--exec-path`); 5.1 `-Bogus` and a
  missing value exit 1, and Stop-Update inside try/finally keeps 1; exit codes 0–6 through the
  launcher; terminal detection (stdin NUL or a pipe: no terminal, exit 2; a cmd.exe console: a
  terminal; mintty without winpty); a PowerShell with no console (DETACHED: does bash get a new
  console and lose the pipes?); Ctrl+C at a prompt (exit code, launcher vs update.sh, code page
  restored); a CRLF consumer checkout (the refusal); a UNC root and a `\\server\share`
  `-SourceDir`; a non-ASCII profile in TEMP; an 8.3 TEMP path (t06's path comparisons).
- **Release tasks (R1-14/R1-32/R1-41) must:** keep the token report's framework-file manifest
  current (it fails once VERSION passes the last tag), and add a scripted equivalent for any new
  `run: -` migration step (the notes e2e names it otherwise).
- R1-08's `0.20.0-01` rollback (`--drop-baseline`) has no end-to-end test until R1-10 exists.

- The compliance harness (R1-13b) refuses Claude Code older than 2.1.257 unless
  `--allow-unfenced-reads` is passed; update Claude Code before the R1-15 old-text baseline.
  The baseline and the candidate must run on the same version.
- CI runs the Git Bash suites twice (plain and tr-TR); watch the 180-minute limit of a Windows lane (`timeout-minutes` in the workflow).
- Release bullets (R1-14, R1-32, R1-41) must also carry `moved out: <slug> <k>` when lines move
  to a non-unit instruction file; the normative-floor gate prints the exact text.
