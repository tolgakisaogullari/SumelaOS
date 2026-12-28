# tests/test_migrate_runner.ps1 - the migration runner's PowerShell twin, scripts/sumela-migrate.ps1 (R1-08).
#
# The PowerShell half of tests/test_migrate_runner.sh: the same synthetic upstreams (tagged
# repositories whose notes run small tools), clones of them and projects whose
# .sumela/upstream.conf names the upstream, built with git commands only, run through the
# PowerShell runner. It pins the lint (the strict read-only shapes in plain ASCII words, for run,
# run.ps1, verify and verify.ps1 of a consent: none step, each refused class on its own), the selection
# (phase, version with an exclusive from, id, requires; post-update steps after the stamp; a
# teammate's skipped developer steps; until; declined steps; a resumed session; a 0.19 -> latest
# jump), the guards (requires met only by done, the upgrade worktree, a fail-closed consent gate,
# the read-only gate on the line that runs, rollback that restores a ledger entry), verification
# by artifact, both ledgers, the trust checks (clean clone, upstream origin or -TrustOrigin,
# ls-remote outside the clone, no fsmonitor, regular notes blobs only, credentials never printed,
# control characters refused), the state kept until the merge, the path quoting, the run.ps1 / Git Bash routing
# [RU-I13] (from pwsh on Windows, a line that starts powershell follows Windows PowerShell's own
# policy, asked once, and one that starts pwsh or & does not; simulated elsewhere) and twin parity with the bash runner: the same decision, in the same words, for every
# Windows spelling of a local origin (simulated elsewhere) and for a checkout git cannot use;
# CRLF state files read as LF ones; trees removed with the runner's Remove-Tree, which deletes
# read-only git objects. Since v0.20.0-rc.2 (R1-15), the same cases as the bash suite: an install
# whose committed VERSION reached the release without the procedure (planned from the version
# before that commit; its worktree undoes it with the printed git revert, run here, before any later
# repo step runs, verifies or records, keeping the project's own paths as literal pathspecs and
# reverting an IDE mirror changed only within its marked block with the prompt, keeping one whose
# bytes outside the block changed (a line moved across it, a CR, a trailing blank line), and none is
# printed while the release clone cannot tell the project's own paths; complete only with the
# target's ledger), a commit the upgrade worktree made without its ledgers (told to commit them,
# never undone, also once its pull request is merged into the base: the start commit set worktree=
# records, kept for the same worktree at its path or moved, and the branch's reflog showing it
# committed there after upgrade-03 was recorded done or, only without a reflog that reaches back to
# start, neither the base nor another ref holding it, while a stamp that came in after start
# otherwise (of the base, or of origin/main while the base is main), or that a commit made on the
# branch before upgrade-03 was recorded carries, gets the undo with both readings, and a state
# without start keeps none and says the base decided; upgrade-07's push only once every step
# before it is recorded, a declined one included unless upgrade-07 requires it, as a
# not-applicable one it requires), upgrade-01's and upgrade-02's committed ledgers hiding no
# stamp, a stamp merged in or rebased under the upgrade commit once the branch was at the target
# put back by a checkout (the upgrade's copies, or the base's from before it where the upgrade
# left a file alone), never a revert, a file both sides changed or a rebase without a reflog a
# note that holds no step back, the upgrade's own commit rewritten by a rebase no stamp, a
# project path a later commit deleted or renamed kept as committed, each printed commit kept
# under the repository's commit-message rules and only the ledgers commit before upgrade-07's
# push saying "upgrade to v<target>", upgrade-07 verified after a commit that took every change,
# uncommitted writes (a warning
# naming the install root), the local-path
# source confirmed by -TrustOrigin exactly and asked at that path (a file:// spelling of the same
# path in upstream.conf is no other path; GIT_ALLOW_PROTOCOL removed or intersected, as a
# logging git outside Windows and git's own refusal of ext:: show; the reclone), candidates
# (detached HEAD, full clone, superseded) and the canary
# state, the procedural entries set worktree= clears (another path, or a worktree made again at
# the same one), and the ledger's source line.
# A step that throws is reported as a failure and the result still printed.
# Runs under Windows PowerShell 5.1 and pwsh 7, and under the tr-TR culture.
#
# Run:  pwsh -NoProfile -File tests/test_migrate_runner.ps1   (or: powershell -NoProfile -File ...)
# Exit 0 = all assertions passed, 1 = a failure (printed above). Keep this file ASCII-only.

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$repoRoot = Split-Path -Parent $PSScriptRoot
$runner = Join-Path $repoRoot 'scripts/sumela-migrate.ps1'
$bashRunner = Join-Path $repoRoot 'scripts/sumela-migrate.sh'
. (Join-Path $repoRoot 'scripts/lib/sumela-state.ps1')
. (Join-Path $repoRoot 'scripts/lib/sumela-provenance.ps1')
# The runner's own Remove-Tree: the suite removes every tree with it (git writes its objects
# read-only, which a plain recursive delete cannot remove on Windows), and t_remove_tree pins it.
$runnerAst = [Management.Automation.Language.Parser]::ParseFile($runner, [ref]$null, [ref]$null)
foreach ($fn in @('Clear-ReadOnlyTree', 'Remove-Tree')) {
    $def = $runnerAst.Find({ param($n) ($n -is [Management.Automation.Language.FunctionDefinitionAst]) -and ($n.Name -ceq $fn) }, $true)
    if ($null -eq $def) { Write-Host "FAIL: scripts/sumela-migrate.ps1 defines no function $fn"; exit 1 }
    . ([ScriptBlock]::Create($def.Extent.Text))
}

$script:pass = 0
$script:fail = 0
$script:rc = 0
$script:out = ''
$ord = [StringComparison]::Ordinal
function Get-Tail([string]$t) { $l = $t.Split([char]10); $n = [Math]::Max(0, $l.Length - 12); return [string]::Join(' | ', $l[$n..($l.Length - 1)]) }
function Ok([string]$m) { Write-Host "  PASS  $m"; $script:pass++ }
function Bad([string]$m) { Write-Host "  FAIL  $m"; $script:fail++ }
function Skip([string]$m) { Write-Host "  SKIP  $m" }
function Same([string]$label, $expected, $got) {
    if ([string]::Equals([string]$expected, [string]$got, [StringComparison]::Ordinal)) { Ok $label } else { Bad "$label (expected '$expected', got '$got')" }
}
function Has([string]$label, [string]$text, [string]$want) {
    if ($text.IndexOf($want, [StringComparison]::Ordinal) -ge 0) { Ok $label } else { Bad "$label (wanted '$want' in: $(Get-Tail $text))" }
}
function Lacks([string]$label, [string]$text, [string]$want) {
    if ($text.IndexOf($want, [StringComparison]::Ordinal) -lt 0) { Ok $label } else { Bad "$label (did not want '$want' in: $(Get-Tail $text))" }
}
function RcIs([string]$label, [int]$want) {
    if ($script:rc -eq $want) { Ok $label } else { Bad "$label (expected exit $want, got $($script:rc): $(Get-Tail $script:out))" }
}

$utf8 = New-Object System.Text.UTF8Encoding $false
$onWindows = [string]::Equals([string]$env:OS, 'Windows_NT', [StringComparison]::Ordinal)
$psHost = [Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
$work = Join-Path ([IO.Path]::GetTempPath()) ('sumela-migrate-ps-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($work)
$work = ((Resolve-Path -LiteralPath $work).ProviderPath).Replace('\', '/')
if (-not $onWindows) {
    # The physical path, as git prints it (macOS: /var is a link to /private/var).
    $ErrorActionPreference = 'Continue'
    $phys = [string](& /bin/sh -c 'cd "$1" && pwd -P' sh $work)
    $ErrorActionPreference = 'Stop'
    if ($phys) { $work = $phys.Trim() }
}
$noHooks = $work + '/no-hooks'

function Write-Text([string]$path, [string]$text) {
    # LF and UTF-8 without BOM, whatever line ends this script was checked out with.
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
    [IO.File]::WriteAllText($path, $text.Replace("`r`n", "`n"), $utf8)
}
function Read-Text([string]$path) { if ([IO.File]::Exists($path)) { return [IO.File]::ReadAllText($path, $utf8) }; return '' }
function tgit {
    $ErrorActionPreference = 'Continue'
    $o = & git -c commit.gpgsign=false -c tag.gpgsign=false -c "core.hooksPath=$noHooks" -c init.defaultBranch=main @args 2>&1
    if ($LASTEXITCODE -ne 0) { throw "git $($args -join ' ') failed: $o" }
}
function gitout {
    $ErrorActionPreference = 'Continue'
    $o = & git @args 2>$null
    return [string]::Join("`n", @($o | ForEach-Object { ([string]$_).TrimEnd([char]13) }))
}
function Set-EnvVar([string]$n, $v) {
    if ($null -eq $v) { [Environment]::SetEnvironmentVariable($n, [NullString]::Value) } else { [Environment]::SetEnvironmentVariable($n, [string]$v) }
}
function Invoke-Mig {
    # Runs the PowerShell runner (or the bash one) from <Dir> in its own process; $script:out, $script:rc.
    param([string]$Dir, [string[]]$MigArgs, [hashtable]$Env = @{}, [string]$Runner = $runner)
    $saved = @{}
    Push-Location -LiteralPath $Dir
    try {
        foreach ($k in $Env.Keys) { $saved[$k] = [Environment]::GetEnvironmentVariable($k); Set-EnvVar $k $Env[$k] }
        $ErrorActionPreference = 'Continue'
        if ($Runner.EndsWith('.sh', $ord)) { $o = & $script:bash $Runner @MigArgs 2>&1 }
        else { $o = & $psHost -NoProfile -File $Runner @MigArgs 2>&1 }
        $script:rc = $LASTEXITCODE
        $script:out = [string]::Join("`n", @($o | ForEach-Object { ([string]$_).TrimEnd([char]13) }))
    } finally {
        foreach ($k in $saved.Keys) { Set-EnvVar $k $saved[$k] }
        Pop-Location
    }
}
function Get-PendingIds {
    $ids = New-Object System.Collections.Generic.List[string]
    foreach ($l in $script:out.Split([char]10)) {
        $m = [regex]::Match($l, '^    (\S+)  .*consent=')
        if ($m.Success) { $ids.Add($m.Groups[1].Value) }
    }
    return [string]::Join(' ', $ids.ToArray())
}
function Find-Bash {
    # Git Bash on Windows (the runner's two paths; never bash from PATH: that may be WSL); bash
    # from PATH elsewhere.
    if ($onWindows) {
        $ErrorActionPreference = 'Continue'
        $exec = [string](& git --exec-path)
        foreach ($rel in @('../../../bin/bash.exe', '../../../usr/bin/bash.exe')) {
            $p = [IO.Path]::GetFullPath((Join-Path $exec $rel))
            if ([IO.File]::Exists($p)) { return $p }
        }
        return $null
    }
    $cmd = Get-Command bash -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Source }
    return $null
}
$script:bash = Find-Bash

# --- Fixtures --------------------------------------------------------------------------------------
function Write-Tools([string]$dir) {
    Write-Text "$dir/tools/step.sh" @'
#!/usr/bin/env bash
# step.sh <name>: one step's effect, in the step's checkout
printf '%s\n' "$1" >> order.log
: > "done-$1"
echo "step $1 ran"
'@
    Write-Text "$dir/tools/dryrun.sh" @'
#!/usr/bin/env bash
# dryrun.sh --plan: the dry run, recorded as plan-<release>; --plan-check: its artifact (read-only)
v="$(tr -d '\r\n' < "$SUMELA_MIGRATE_SRC/.sumela/VERSION")"
if [ "${1:-}" = --plan-check ]; then if [ -f "done-plan-$v" ]; then echo ok; else echo "missing done-plan-$v"; fi; exit 0; fi
printf '%s\n' "plan-$v" >> order.log; : > "done-plan-$v"; echo "dry run for $v"
'@
    Write-Text "$dir/tools/validate.sh" @'
#!/usr/bin/env bash
# validate.sh --check: the validation, recorded as validate-<release>; --status: its artifact (read-only)
v="$(tr -d '\r\n' < "$SUMELA_MIGRATE_SRC/.sumela/VERSION")"
if [ "${1:-}" = --status ]; then if [ -f "done-validate-$v" ]; then echo ok; else echo "missing done-validate-$v"; fi; exit 0; fi
printf '%s\n' "validate-$v" >> order.log; : > "done-validate-$v"; echo "validated $v"
'@
    Write-Text "$dir/tools/check.sh" @'
#!/usr/bin/env bash
# check.sh <name>: the artifact step.sh leaves
if [ -f "done-$1" ]; then echo ok; else echo "missing done-$1"; fi
'@
    Write-Text "$dir/tools/apply.sh" @'
#!/usr/bin/env bash
# apply.sh <version>: the apply step stamps VERSION
printf '%s\n' "apply-$1" >> order.log
: > "done-apply-$1"
printf '%s\n' "$1" > .sumela/VERSION
'@
    Write-Text "$dir/tools/args.sh" @'
#!/usr/bin/env bash
# args.sh: its arguments, one per line, and the two runner variables
for a in "$@"; do printf 'arg=%s\n' "$a"; done
printf 'src=%s\nroot=%s\n' "$SUMELA_MIGRATE_SRC" "$SUMELA_MIGRATE_ROOT"
'@
    Write-Text "$dir/tools/step.ps1" @'
# step.ps1 <name>: step.sh for the PowerShell runner (the same bytes)
param([string]$Name)
$utf8 = New-Object System.Text.UTF8Encoding $false
[IO.File]::AppendAllText((Join-Path (Get-Location).ProviderPath 'order.log'), "$Name`n", $utf8)
[IO.File]::WriteAllText((Join-Path (Get-Location).ProviderPath "done-$Name"), '', $utf8)
Write-Output "step $Name ran"
'@
    Write-Text "$dir/tools/check.ps1" @'
# check.ps1 <name>: check.sh for the PowerShell runner
param([string]$Name)
if (Test-Path -LiteralPath (Join-Path (Get-Location).ProviderPath "done-$Name")) { Write-Output 'ok' } else { Write-Output "missing done-$Name" }
'@
}
$genericNotes = @'
# Synthetic upgrade procedure

```sumela-step
id: upgrade-01
title: Create the upgrade worktree for v{TARGET}
scope: repo
when: pre-update
consent: confirm
run: -
verify: git -C "{ROOT}" rev-parse --abbrev-ref HEAD
expect: match:upgrade-{TARGET}$
rollback: b="$(git -C "{ROOT}" rev-parse --abbrev-ref HEAD)" && c="$(git -C "{ROOT}" rev-parse --path-format=absolute --git-common-dir)" && cd "$c/.." && git worktree remove --force "{ROOT}" && git branch -D "$b"
agent: git worktree add --no-track -b <prefix>upgrade-{TARGET} <worktree> <base>, then set prefix= base= worktree=
```

```sumela-step
id: upgrade-02
title: Dry run
scope: repo
when: pre-update
requires: upgrade-01
consent: none
run: bash "{SRC}/tools/dryrun.sh" --plan
verify: bash "{SRC}/tools/dryrun.sh" --plan-check
expect: equals:ok
```

```sumela-step
id: upgrade-03
title: Apply
scope: repo
when: update
requires: upgrade-02
consent: confirm
run: bash "{SRC}/tools/apply.sh" "{TARGET}"
verify: bash "{SRC}/tools/check.sh" "apply-{TARGET}"
expect: equals:ok
rollback: bash -c "rm -f done-apply-{TARGET}"
```

```sumela-step
id: upgrade-04
title: Parity
scope: repo
when: post-update
requires: upgrade-03
consent: confirm
run: bash "{SRC}/tools/step.sh" "parity-{TARGET}"
run.ps1: & "{SRC}/tools/step.ps1" "parity-{TARGET}"
verify: bash "{SRC}/tools/check.sh" "parity-{TARGET}"
verify.ps1: & "{SRC}/tools/check.ps1" "parity-{TARGET}"
expect: equals:ok
rollback: bash -c "exit 7"
```

```sumela-step
id: upgrade-05
title: Mirrors
scope: repo
when: post-update
requires: upgrade-03
consent: confirm
run: bash "{SRC}/tools/step.sh" "mirrors-{TARGET}"
verify: bash "{SRC}/tools/check.sh" "mirrors-{TARGET}"
expect: equals:ok
```

```sumela-step
id: upgrade-06
title: Validate
scope: repo
when: post-update
requires: upgrade-04
consent: none
run: bash "{SRC}/tools/validate.sh" --check
verify: bash "{SRC}/tools/validate.sh" --status
expect: equals:ok
```

```sumela-step
id: upgrade-07
title: Commit
scope: repo
when: finalize
requires: upgrade-06
consent: confirm
ledger: none
run: -
verify: git -C "{ROOT}" log --first-parent --format=%s "$(git -C "{ROOT}" log -1 --first-parent --format=%H -- ".sumela/migrations-applied/upgrade-06@{TARGET}")^..HEAD"
expect: match:upgrade to v{TARGET}
rollback: s="$(git -C "{ROOT}" log -1 --first-parent --format=%H -- ".sumela/migrations-applied/upgrade-06@{TARGET}")" && c="$(git -C "{ROOT}" log --first-parent --format="%H %s" "$s^..HEAD" | grep -F "upgrade to v{TARGET}" | tail -n 1 | cut -d " " -f 1)" && if [ -z "$c" ]; then echo "no commit since upgrade-06 names the upgrade to v{TARGET}: nothing to undo" >&2; exit 1; elif [ -n "$(git -C "{ROOT}" rev-list --first-parent --merges "$c^..HEAD")" ]; then echo "a merge sits on the upgrade commit: undoing that commit would drop what the merge brought in. Discard the merge first if the user agrees, or fix forward" >&2; exit 1; else m="$(git -C "{ROOT}" log --first-parent --format="  %h %s" "$c..HEAD")"; h="$(git -C "{ROOT}" rev-parse HEAD)"; git -C "{ROOT}" reset --soft "$c^" && if [ -n "$m" ]; then echo "Besides the upgrade commit this took these later commits off the branch; their content stays staged, and $h still holds them:"; printf "%s\n" "$m"; fi; fi
agent: commit with a subject containing upgrade to v{TARGET}
```
'@
$fence = '```'
function Get-StepBlock([string]$id, [string]$sc, [string]$wh, [string[]]$extra = @()) {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("${fence}sumela-step`nid: $id`ntitle: Step $id`nscope: $sc`nwhen: $wh`nconsent: confirm`n")
    foreach ($l in $extra) { [void]$sb.Append($l + "`n") }
    if ($sc -ceq 'repo') { $r = '{SRC}' } else { $r = '{ROOT}' }
    [void]$sb.Append("run: bash `"$r/tools/step.sh`" `"v$id`"`nverify: bash `"$r/tools/check.sh`" `"v$id`"`nexpect: equals:ok`n$fence`n`n")
    return $sb.ToString()
}
function Get-Block([string]$body) { return "${fence}sumela-step`n$body`n$fence`n" }
function Write-Generic([string]$dir) { Write-Text "$dir/upgrade.md" $genericNotes }
function Write-Compose([string]$dir) {
    Write-Generic $dir
    Write-Text "$dir/0.20.0.md" ("# 0.20.0`n`n" + (Get-StepBlock '0.20.0-01' 'repo' 'post-update') + (Get-StepBlock '0.20.0-02' 'developer' 'first-session') + (Get-StepBlock '0.20.0-03' 'repo' 'post-update' @('until: 0.20.2')))
    Write-Text "$dir/0.20.1.md" ("# 0.20.1`n`n" + (Get-StepBlock '0.20.1-01' 'repo' 'post-update' @('requires: upgrade-04')) + (Get-StepBlock '0.20.1-02' 'repo' 'update' @('requires: upgrade-02')))
    Write-Text "$dir/0.20.2.md" ("# 0.20.2`n`n" + (Get-StepBlock '0.20.2-01' 'repo' 'pre-update' @('requires: upgrade-01')) + (Get-StepBlock '0.20.2-02' 'repo' 'post-update'))
}
function Copy-Notes([string]$from, [string]$to) {
    [void][IO.Directory]::CreateDirectory($to)
    foreach ($f in [IO.Directory]::GetFiles($from, '*.md')) { [IO.File]::Copy($f, (Join-Path $to ([IO.Path]::GetFileName($f))), $true) }
}
function New-Release([string]$dir, [string]$version, [string]$tag, [string]$notes) {
    [void][IO.Directory]::CreateDirectory($dir)
    tgit init -q $dir
    Write-Text "$dir/.sumela/VERSION" "$version`n"
    Write-Text "$dir/.gitattributes" "*.sh text eol=lf`n*.ps1 text eol=lf`n"
    Copy-Notes $notes "$dir/scripts/sumela-migrations"
    Write-Tools $dir
    tgit -C $dir add -A
    tgit -C $dir commit -qm "release $version"
    if ($tag -cne '-') { tgit -C $dir tag -a -m "release $tag" $tag }
}
function Get-Src([string]$release) {
    # <release>.clone: a clone of the upstream, at its HEAD, its tags fetched
    $c = $release + '.clone'
    $head = gitout -C $release rev-parse HEAD
    if (-not [IO.Directory]::Exists($c)) { tgit clone -q -- $release $c }
    tgit -C $c fetch -q --tags --force --prune --prune-tags origin
    tgit -C $c -c advice.detachedHead=false checkout -q --detach $head
    return $c
}
function New-Project([string]$dir, [string]$version, [string]$notes = '', [string]$up = '') {
    [void][IO.Directory]::CreateDirectory($dir)
    tgit init -q $dir
    Write-Text "$dir/.sumela/VERSION" "$version`n"
    Write-Text "$dir/app.txt" "app`n"
    Write-Text "$dir/.gitattributes" "*.sh text eol=lf`n*.ps1 text eol=lf`n"
    Write-Text "$dir/.gitignore" ".sumela/.last-update.json`n"
    if ($up) { Write-Text "$dir/.sumela/upstream.conf" "# upstream`n$up`n" }
    if ($notes) { Copy-Notes $notes "$dir/scripts/sumela-migrations"; Write-Tools $dir }
    tgit -C $dir add -A
    tgit -C $dir commit -qm "project at $version"
}
$script:stepLog = ''
function Invoke-Steps([string]$proj, [string]$wt, [string]$tgt, [string[]]$ids, [hashtable]$Env = @{}) {
    # show, run (or the scripted equivalent), verify, record done
    foreach ($id in $ids) {
        Invoke-Mig $proj @('show', $id) $Env
        if ($script:rc -ne 0) { $script:stepLog += " show ${id}: $($script:rc);"; continue }
        if ($id -ceq 'upgrade-01') {
            tgit -C $proj worktree add -q --no-track -b "sumela/upgrade-$tgt" $wt main
            Invoke-Mig $proj @('set', 'prefix=sumela/', 'base=main', "worktree=$wt") $Env
        } elseif ($id -ceq 'upgrade-07') {
            tgit -C $wt add -A
            tgit -C $wt commit -qm "chore(sumela): upgrade to v$tgt"
            $script:rc = 0
        } else { Invoke-Mig $proj @('run', $id) $Env }
        if ($script:rc -ne 0) { $script:stepLog += " run ${id}: $($script:rc) ($(Get-Tail $script:out));"; continue }
        Invoke-Mig $proj @('verify', $id) $Env
        if ($script:rc -ne 0) { $script:stepLog += " verify ${id}: $($script:rc) ($(Get-Tail $script:out));"; continue }
        Invoke-Mig $proj @('record', $id, 'done') $Env
        if ($script:rc -ne 0) { $script:stepLog += " record ${id}: $($script:rc);" }
    }
}
function Get-Mode([string]$p) {
    $ErrorActionPreference = 'Continue'
    $s = [string](& stat -c %a $p 2>$null)
    if ($LASTEXITCODE -ne 0) { $s = [string](& stat -f %Lp $p 2>$null) }
    return $s.Trim()
}

$savedEnv = @{}
foreach ($n in @('XDG_STATE_HOME', 'LOCALAPPDATA', 'GIT_ALLOW_PROTOCOL', 'GIT_AUTHOR_NAME', 'GIT_AUTHOR_EMAIL', 'GIT_COMMITTER_NAME', 'GIT_COMMITTER_EMAIL', 'GIT_DIR', 'GIT_WORK_TREE', 'PSExecutionPolicyPreference')) { $savedEnv[$n] = [Environment]::GetEnvironmentVariable($n) }
try {
    foreach ($n in @('GIT_DIR', 'GIT_WORK_TREE', 'PSExecutionPolicyPreference')) { Set-EnvVar $n $null }
    if ($onWindows) { $env:LOCALAPPDATA = $work + '/localappdata'; [void][IO.Directory]::CreateDirectory($env:LOCALAPPDATA) }
    else { $env:XDG_STATE_HOME = $work + '/state' }
    $env:GIT_ALLOW_PROTOCOL = 'file:https:ssh:git'
    $env:GIT_AUTHOR_NAME = 'Test'; $env:GIT_AUTHOR_EMAIL = 't@example.com'; $env:GIT_COMMITTER_NAME = 'Test'; $env:GIT_COMMITTER_EMAIL = 't@example.com'
    if (-not $script:bash) { Write-Host 'FAIL: bash (Git Bash on Windows) is required: the synthetic notes run bash tools'; exit 1 }

    $notes = "$work/notes"; Write-Compose $notes
    $gen = "$work/notes-generic"; Write-Generic $gen; Write-Text "$gen/0.20.0.md" (Get-StepBlock '0.20.0-01' 'repo' 'post-update')

    Write-Host 'Migration runner, PowerShell twin (scripts/sumela-migrate.ps1)'
    Write-Host "  host: $($PSVersionTable.PSVersion) $([Threading.Thread]::CurrentThread.CurrentCulture.Name)"

    Write-Host '== t_parse_and_validate_required_keys'
    Invoke-Mig $repoRoot @('lint', "$notes/upgrade.md", "$notes/0.20.0.md", "$notes/0.20.1.md", "$notes/0.20.2.md")
    RcIs 'the synthetic notes lint clean' 0
    Has '...a version file is reported with its step count' $script:out '0.20.0.md: ok (3 steps)'
    $bad = "$work/bad"; Copy-Notes $notes $bad
    $full = "id: 0.21.0-01`ntitle: T`nscope: repo`nwhen: post-update`nconsent: confirm`nrun: bash scripts/x.sh`nverify: bash scripts/x.sh --check`nexpect: exit0"
    function Get-None([string]$run) { return $full.Replace('consent: confirm', 'consent: none').Replace('run: bash scripts/x.sh', "run: $run") }
    function Test-LintCase([string]$label, [string]$want, [string]$content, [string]$name = '0.21.0.md') {
        Write-Text "$bad/$name" $content
        Invoke-Mig $repoRoot @('lint', "$bad/$name")
        if ($script:rc -eq 4) { Has "$label -> exit 4" $script:out $want } else { Bad "$label -> exit 4 (got $($script:rc): $(Get-Tail $script:out))" }
        [IO.File]::Delete("$bad/$name")
    }
    function Test-LintOk([string]$label, [string]$content, [string]$name = '0.21.0.md') {
        Write-Text "$bad/$name" $content
        Invoke-Mig $repoRoot @('lint', "$bad/$name")
        if ($script:rc -eq 0) { Ok $label } else { Bad "$label (exit $($script:rc): $(Get-Tail $script:out))" }
        [IO.File]::Delete("$bad/$name")
    }
    Test-LintCase 'a missing verify' 'missing verify' (Get-Block ($full.Replace("verify: bash scripts/x.sh --check`n", '')))
    Test-LintCase 'an unknown key' 'unknown key expects' (Get-Block ($full + "`nexpects: exit0"))
    Test-LintCase 'a duplicate id' 'duplicate id 0.21.0-01' ((Get-Block $full) + (Get-Block $full))
    Test-LintCase 'an unterminated block' 'unterminated sumela-step block' ("${fence}sumela-step`n$full`n")
    Test-LintCase 'a consent value in another case' 'consent must be none, confirm or explicit, not Explicit' (Get-Block ($full.Replace('consent: confirm', 'consent: Explicit')))
    Test-LintCase 'a ledger value other than none' 'ledger takes only none' (Get-Block ($full + "`nledger: yes"))
    Test-LintCase 'an until that is not X.Y.Z' 'until must be a version X.Y.Z, not 0.22' (Get-Block ($full + "`nuntil: 0.22"))
    Test-LintCase '{ROOT} in expect' 'expect cannot use {ROOT}' (Get-Block ($full.Replace('expect: exit0', 'expect: match:{ROOT}')))
    Test-LintCase 'a bad expect form' 'expect must be' (Get-Block ($full.Replace('expect: exit0', 'expect: nonzero')))
    Test-LintCase 'an invalid match pattern' 'not a valid extended regular expression' (Get-Block ($full.Replace('expect: exit0', 'expect: match:a(b')))
    Test-LintCase 'an unquoted {SRC}' 'must sit inside double quotes' (Get-Block ($full.Replace('run: bash scripts/x.sh', 'run: bash {SRC}/x.sh')))
    Test-LintCase 'a single-quoted {ROOT}' 'must sit inside double quotes' (Get-Block ($full.Replace('run: bash scripts/x.sh', "run: bash '{ROOT}/x.sh'")))
    Test-LintCase 'an escaped {SRC}' 'must sit inside double quotes' (Get-Block ($full.Replace('run: bash scripts/x.sh', 'run: bash "\{SRC}/x.sh"')))
    Test-LintOk 'a placeholder quoted inside $( ... ) is fine' (Get-Block ($full.Replace('run: bash scripts/x.sh', 'run: bash -c "$(git -C "{ROOT}" rev-parse HEAD)"')))
    Test-LintCase 'consent none on a writing run' 'consent: none needs' (Get-Block (Get-None 'bash scripts/x.sh'))
    Test-LintCase 'consent none with bash -c and a read-only flag tacked on' 'consent: none needs' (Get-Block (Get-None 'bash -c "rm -rf docs .sumela" --check'))
    Test-LintCase 'consent none with write flags beside the check flag' 'consent: none needs' (Get-Block (Get-None 'bash scripts/sumela-registry-parity.sh --sync --yes --check'))
    Test-LintCase 'consent none with a single-quoted command beside git config --get' 'consent: none needs' (Get-Block (Get-None "bash -c 'git config --unset-all user.name' git config --get"))
    Test-LintCase 'consent none with && after the check' 'consent: none needs' (Get-Block (Get-None 'bash scripts/x.sh --check && rm -rf docs'))
    Test-LintCase 'consent none with a writing run.ps1' 'consent: none needs a read-only run.ps1 too' (Get-Block ((Get-None 'bash scripts/update.sh --plan') + "`nrun.ps1: powershell -NoProfile -File scripts/update.ps1 -ApplyPlan"))
    Test-LintOk 'consent none on the read-only shapes, with the PowerShell twin' (Get-Block ((Get-None 'bash "{SRC}/scripts/update.sh" --source "{SRC}" --plan') + "`nrun.ps1: powershell -NoProfile -File `"{SRC}/scripts/update.ps1`" -SourceDir `"{SRC}`" -Plan"))
    Test-LintOk '...git config --local --get <key>, in both forms' (Get-Block ((Get-None 'git config --local --get sumela.k') + "`nrun.ps1: git config --local --get sumela.k"))
    # The read-only shapes take plain words only, so bash and PowerShell split a line alike: every
    # refused class on its own (a mutant that lets any one through fails here).
    function Get-NoneBlk([string]$run, [string]$verify, [string[]]$extra = @()) {
        $body = "id: 0.21.0-01`ntitle: T`nscope: repo`nwhen: post-update`nconsent: none`nrun: $run`nverify: $verify"
        foreach ($l in $extra) { $body += "`n$l" }
        return (Get-Block ($body + "`nexpect: exit0"))
    }
    $roV = 'bash scripts/x.sh --check'
    $lq = [string][char]0x201C; $rq = [string][char]0x201D; $lq9 = [string][char]0x201E
    $ls = [string][char]0x2018; $rs = [string][char]0x2019; $en = [string][char]0x2013; $nbsp = [string][char]0x00A0
    $roBad = [ordered]@{
        '$( ) inside a string' = 'bash scripts/x.sh --source "$(touch PWNED)" --check'
        'a backtick inside a string' = 'bash scripts/x.sh --source "a`touch PWNED`" --check'
        'a $ in a word' = 'bash scripts/x.sh --source $HOME --check'
        '# (bash drops the rest of the line, the mode flag with it)' = 'bash scripts/x.sh --source #x --check'
        'a ; inside a string' = 'bash scripts/x.sh --source "a;b" --check'
        'an & inside a string' = 'bash scripts/x.sh --source "a&b" --check'
        'a pipe' = 'bash scripts/x.sh --check | tee out'
        'a redirection' = 'bash scripts/x.sh --check > out'
        'parentheses' = 'bash scripts/x.sh --source (x) --check'
        'braces that are no placeholder' = 'bash scripts/x.sh --source {a,b} --check'
        'a single-quoted word' = "bash scripts/x.sh --source 'a b' --check"
        'a backslash' = 'bash scripts/x.sh --source a\ b --check'
        'a glob' = 'bash scripts/*.sh --check'
        'a tilde' = 'bash scripts/x.sh --source ~/x --check'
        'a quote inside a word' = 'bash scripts/x.sh --source a"b c"d --check'
        'a word glued to a string' = 'bash scripts/x.sh --source "a"b --check'
        'a string glued to a word' = 'bash scripts/x.sh --source a"b c" --check'
        'a brace that opens no placeholder' = 'bash scripts/x.sh --source a{b --check'
        'a word that starts with a brace (a script block in PowerShell)' = 'bash scripts/x.sh --source {b --check'
        'an empty string' = 'bash scripts/x.sh --source "" --check'
        'curly double quotes (U+201C, U+201D)' = "bash scripts/x.sh --source `"a$lq --sync ${rq}b`" --check"
        'a low double quote (U+201E)' = "bash scripts/x.sh --source `"a$lq9 --sync ${rq}b`" --check"
        'curly single quotes (U+2018, U+2019)' = "bash scripts/x.sh --source ${ls}a b$rs --check"
        'an en dash (U+2013)' = "bash scripts/x.sh $en${en}check"
        'a no-break space (U+00A0)' = "bash scripts/x.sh --check$nbsp--sync"
        'a comma outside a string (an array in PowerShell)' = 'bash scripts/x.sh --source a,b --check'
        'a word that starts with @ (splatting in PowerShell)' = 'bash scripts/x.sh --source @x --check'
        'git -C with an option for a directory' = 'git -C --exec-path=x config --get k'
    }
    foreach ($k in $roBad.Keys) { Test-LintCase "consent none refuses $k" 'consent: none needs run: - or a read-only run' (Get-NoneBlk $roBad[$k] $roV) }
    Test-LintCase 'consent none refuses a tab' 'a value holds a tab character' (Get-NoneBlk "bash scripts/x.sh`t--check" $roV)
    $roBadPs = [ordered]@{
        'curly quotes that close an ASCII quote in PowerShell' = "pwsh -NoProfile -File tools/x.ps1 -SourceDir `"a$lq -Sync ${lq}b`" -Check"
        'curly quotes around a git subcommand' = "git -C `".$lq branch -D feature -- $lq.`" config --get sumela.k"
        'a comma (PowerShell passes a,-Sync as two arguments)' = 'pwsh -NoProfile -File tools/x.ps1 -SourceDir a,-Sync -Check'
        'splatting' = 'pwsh -NoProfile -File tools/x.ps1 -SourceDir @x -Check'
        'a $ inside a string' = 'pwsh -NoProfile -File tools/x.ps1 -SourceDir "$env:TEMP" -Check'
        'a backtick-escaped quote' = 'pwsh -NoProfile -File tools/x.ps1 -SourceDir "a`" -Sync -Check'
        'an en dash for a parameter' = "pwsh -NoProfile -File tools/x.ps1 ${en}Sync -Check"
    }
    foreach ($k in $roBadPs.Keys) { Test-LintCase "consent none refuses, in run.ps1, $k" 'consent: none needs a read-only run.ps1 too' (Get-NoneBlk $roV $roV @("run.ps1: $($roBadPs[$k])")) }
    Test-LintOk 'plain words, whole strings with spaces and commas, @ and : inside a word' (Get-NoneBlk 'bash scripts/x.sh --source "{SRC}/a b,c" --check' 'bash scripts/x.sh --source user@host:x/y --check' @('run.ps1: pwsh -NoProfile -File "{SRC}/tools/x.ps1" -SourceDir "{SRC}/a b" -Check'))
    # consent: none runs its verify without asking too: verify and verify.ps1 take the same shapes.
    Test-LintCase 'consent none with a writing verify on a run: - step' 'consent: none needs a read-only verify too' (Get-NoneBlk '-' 'bash -c "touch PWNED"' @('agent: nothing to do'))
    Test-LintCase 'consent none with a writing verify beside a read-only run' 'consent: none needs a read-only verify too' (Get-NoneBlk $roV 'bash scripts/x.sh --sync')
    Test-LintCase 'consent none with a writing verify.ps1' 'consent: none needs a read-only verify.ps1 too' (Get-NoneBlk $roV $roV @('verify.ps1: pwsh -NoProfile -File tools/x.ps1 -Sync'))
    Test-LintOk 'consent none on a run: - step whose verify is read-only' (Get-NoneBlk '-' 'git -C "{ROOT}" config --local --get sumela.k' @('agent: nothing to do', 'verify.ps1: powershell -NoProfile -File "{SRC}/tools/x.ps1" -Check'))
    Test-LintCase 'a requires cycle' 'requires forms a cycle' ((Get-Block ($full + "`nrequires: 0.21.0-02")) + (Get-Block ($full.Replace('id: 0.21.0-01', 'id: 0.21.0-02') + "`nrequires: 0.21.0-01")))
    Test-LintCase 'a runnable step without run.ps1 or a bash line' 'needs run.ps1' (Get-Block ($full.Replace('run: bash scripts/x.sh', 'run: git config --local x y')))
    Test-LintCase '{SRC} in a developer step' 'a developer step cannot use {SRC}' (Get-Block ($full.Replace('scope: repo', 'scope: developer').Replace('when: post-update', 'when: first-session').Replace('run: bash scripts/x.sh', 'run: bash "{SRC}/x.sh"')))
    $crlf = (Read-Text "$notes/0.20.1.md").Replace("`n", "`r`n")
    [IO.File]::WriteAllText("$bad/0.20.1.md", $crlf, $utf8)
    Invoke-Mig $repoRoot @('lint', "$bad/0.20.1.md")
    RcIs 'CRLF notes lint clean' 0
    Has '...and parse to the same steps' $script:out '0.20.1.md: ok (2 steps)'
    # Relative notes files named in a session whose location is not its process directory (the
    # runner called from a running session): each is read from the location, as the bash runner
    # reads it from $PWD ([IO.File] alone reads from the process directory), here one whose path
    # holds [ ], and named as given.
    $brn = "$work/br[1]/notes"; Copy-Notes $notes $brn
    $cmd = "Set-Location -LiteralPath '" + $brn.Replace("'", "''") + "'; & '" + $runner.Replace("'", "''") + "' lint ./0.20.0.md 0.20.1.md; exit `$LASTEXITCODE"
    & {
        $ErrorActionPreference = 'Continue'
        Push-Location -LiteralPath $work
        try { $o = & $psHost -NoProfile -Command $cmd 2>&1; $script:rc = $LASTEXITCODE } finally { Pop-Location }
        $script:out = [string]::Join("`n", @($o | ForEach-Object { ([string]$_).TrimEnd([char]13) }))
    }
    RcIs 'relative notes named in a session elsewhere lint clean' 0
    Has '...each read from the session''s location and named as given' $script:out './0.20.0.md: ok (3 steps)'
    Has '...a bare name too' $script:out './0.20.1.md: ok (2 steps)'
    $inv = "$work/inv-notes"; Write-Generic $inv; Write-Text "$inv/0.20.0.md" (Get-Block ($full.Replace("verify: bash scripts/x.sh --check`n", '').Replace('0.21.0', '0.20.0')))
    New-Release "$work/inv-rel" '0.20.0' 'v0.20.0' $inv
    New-Project "$work/inv-proj" '0.19.0' '' "$work/inv-rel"
    Invoke-Mig "$work/inv-proj" @('plan', '-Source', (Get-Src "$work/inv-rel"), '-Scope', 'repo')
    RcIs 'plan from a release whose notes fail the lint exits 4' 4
    Has '...naming the defect at its path in the clone' $script:out "$work/inv-rel.clone/scripts/sumela-migrations/0.20.0.md:1: step 0.20.0-01: missing verify"
    if (-not [IO.File]::Exists("$work/inv-proj/.sumela/.upgrade/migrate.state")) { Ok '...and writes no state' } else { Bad '...and writes no state' }

    Write-Host '== t_plan_orders_by_phase_version_requires'
    New-Release "$work/rel" '0.20.2' 'v0.20.2' $notes
    New-Project "$work/p1" '0.19.0' '' "$work/rel"
    $relSrc = Get-Src "$work/rel"
    Invoke-Mig "$work/p1" @('plan', '-Source', $relSrc, '-Scope', 'repo')
    RcIs 'plan -Source exits 0' 0
    Same 'phase, then version, then id, with requires respected (the bash runner''s order)' `
        'upgrade-01 0.20.2-01 upgrade-02 0.20.1-02 upgrade-03 0.20.0-01 0.20.2-02 upgrade-04 0.20.1-01 upgrade-05 upgrade-06 upgrade-07' (Get-PendingIds)
    Has '...it ends with the two counts' $script:out 'pending_repo=12 pending_developer=0'
    Invoke-Mig "$work/p1" @('run', 'upgrade-02')
    RcIs 'run refuses a step whose requires is not done' 1
    Has '...and names it' $script:out 'upgrade-01 (not done yet)'
    Invoke-Mig "$work/p1" @('run', '0.20.0-01')
    RcIs 'a repo step does not run in the main checkout' 1
    Has '...it needs the upgrade worktree' $script:out 'runs in the upgrade worktree, which upgrade-01 creates'
    Invoke-Mig "$work/p1" @('record', 'upgrade-01', 'not-applicable')
    RcIs '...nor is anything recorded there' 1

    Write-Host '== t_target_placeholder_composes_0_19_to_latest'
    Invoke-Mig "$work/p1" @('plan', '-Source', $relSrc, '-Scope', 'repo')
    $order = (Get-PendingIds).Split(' ')
    $script:stepLog = ''
    Invoke-Steps "$work/p1" "$work/p1-upgrade" '0.20.2' $order
    Same 'every step shows, runs, verifies and records in plan order' '' $script:stepLog
    $wt = "$work/p1-upgrade"
    Same 'one worktree on one branch named by {TARGET}' 'sumela/upgrade-0.20.2' (gitout -C $wt rev-parse --abbrev-ref HEAD)
    Same 'the steps ran in order, with {TARGET} substituted (upgrade-04 through run.ps1)' `
        'v0.20.2-01 plan-0.20.2 v0.20.1-02 apply-0.20.2 v0.20.0-01 v0.20.2-02 parity-0.20.2 v0.20.1-01 mirrors-0.20.2 validate-0.20.2' `
        ((Read-Text "$wt/order.log").Trim().Replace("`n", ' '))
    $names = @()
    if ([IO.Directory]::Exists("$wt/.sumela/migrations-applied")) { $names = @([IO.Directory]::GetFiles("$wt/.sumela/migrations-applied") | ForEach-Object { [IO.Path]::GetFileName($_) }) }
    [Array]::Sort($names, [StringComparer]::Ordinal)
    Same 'the ledgers: generic steps @target, version steps by id' `
        '0.20.0-01 0.20.1-01 0.20.1-02 0.20.2-01 0.20.2-02 upgrade-01@0.20.2 upgrade-02@0.20.2 upgrade-03@0.20.2 upgrade-04@0.20.2 upgrade-05@0.20.2 upgrade-06@0.20.2' ([string]::Join(' ', $names))
    Same 'the main checkout is untouched' '' (gitout -C "$work/p1" status --porcelain)
    Invoke-Mig "$work/p1" @('status')
    Same 'nothing is left' 'pending_repo=0 pending_developer=0' $script:out
    Invoke-Mig "$work/p1" @('plan', '-Source', $relSrc, '-Scope', 'repo')
    Has 'plan says every step is recorded (ledger: none included), the merge still to come' $script:out 'every repo step is recorded: merge the upgrade pull request'
    if ([IO.File]::Exists("$work/p1/.sumela/.upgrade/migrate.state")) { Ok '...and keeps its state until the main checkout has the merge' } else { Bad '...and keeps its state until the main checkout has the merge' }

    Write-Host '== t_post_update_steps_survive_stamp'
    New-Release "$work/rel20" '0.20.0' 'v0.20.0' $gen
    New-Project "$work/p2" '0.19.0' '' "$work/rel20"
    $rel20Src = Get-Src "$work/rel20"
    Invoke-Mig "$work/p2" @('plan', '--source', $rel20Src, '--scope', 'repo')
    $script:stepLog = ''
    Invoke-Steps "$work/p2" "$work/p2-upgrade" '0.20.0' @('upgrade-01', 'upgrade-02', 'upgrade-03')
    Same 'the first three steps pass (GNU-style options work too)' '' $script:stepLog
    Same 'the apply stamped VERSION in the worktree' '0.20.0' (Read-Text "$work/p2-upgrade/.sumela/VERSION").Trim()
    Invoke-Mig "$work/p2" @('plan', '-Source', $rel20Src, '-Scope', 'repo')
    Same 'the version step and steps 04-07 are still listed' '0.20.0-01 upgrade-04 upgrade-05 upgrade-06 upgrade-07' (Get-PendingIds)

    Write-Host '== t_requires_need_done_and_declined_is_listed'
    Invoke-Mig "$work/p2" @('record', '0.20.0-01', 'declined'); RcIs 'a step can be declined' 0
    Invoke-Mig "$work/p2" @('plan', '-Source', $rel20Src, '-Scope', 'repo')
    Has 'plan lists the declined step as still to do' $script:out 'declined (still to do; run <id> when ready): 0.20.0-01'
    Invoke-Mig "$work/p2" @('status')
    Has 'status reports it on a second line' $script:out 'declined_repo=1 declined_developer=0'
    Invoke-Mig "$work/p2" @('record', 'upgrade-04', 'declined')
    Invoke-Mig "$work/p2" @('run', 'upgrade-06')
    RcIs 'a step whose requires was declined does not run' 1
    Has '...and says so' $script:out 'upgrade-04 (declined)'
    Invoke-Mig "$work/p2" @('run', 'upgrade-04'); RcIs 'a declined step runs when the user is ready' 0
    Invoke-Mig "$work/p2" @('record', 'upgrade-04', 'done'); RcIs '...and records done' 0
    Invoke-Mig "$work/p2" @('run', 'upgrade-06'); RcIs '...which unblocks the step that requires it' 0

    Write-Host '== t_resume_in_new_session'
    New-Project "$work/p3" '0.19.0' '' "$work/rel20"
    tgit clone -q "$work/rel20" "$work/clone3"
    tgit -C "$work/clone3" -c advice.detachedHead=false checkout -q v0.20.0
    Invoke-Mig "$work/p3" @('plan', '-Source', "$work/clone3", '-Scope', 'repo')
    $script:stepLog = ''
    Invoke-Steps "$work/p3" "$work/p3-upgrade" '0.20.0' @('upgrade-01', 'upgrade-02')
    $state = Read-Text "$work/p3/.sumela/.upgrade/migrate.state"
    Has 'the state records where the upgrade started' $state 'from=0.19.0'
    Has '...and the branch the worktree is on' $state 'branch=sumela/upgrade-0.20.0'
    Remove-Tree "$work/clone3"
    Invoke-Mig "$work/p3" @('status')
    Has 'status is offline: a missing clone is not cloned' $script:out 'pending_repo=0 pending_developer=0'
    Invoke-Mig "$work/p3" @('plan', '-Scope', 'repo')
    RcIs 'a new session resumes from the state alone' 0
    Has '...cloning the recorded tag again' $script:out 'at v0.20.0 again'
    Same '...and lists what is left, in order' 'upgrade-03 0.20.0-01 upgrade-04 upgrade-05 upgrade-06' (Get-PendingIds)

    Write-Host '== t_worktree_gone_refuses_and_rollback_restores'
    $script:stepLog = ''
    Invoke-Steps "$work/p3" "$work/p3-upgrade" '0.20.0' @('upgrade-03', 'upgrade-04')
    Invoke-Mig "$work/p3" @('rollback', 'upgrade-04', '-ConfirmedByUser')
    RcIs 'a rollback whose line fails exits 1' 1
    if ([IO.File]::Exists("$work/p3-upgrade/.sumela/migrations-applied/upgrade-04@0.20.0")) { Ok '...and its ledger entry is restored' } else { Bad '...and its ledger entry is restored' }
    Invoke-Mig "$work/p3" @('rollback', 'upgrade-03', '--confirmed-by-user')
    RcIs 'a rollback whose line succeeds exits 0' 0
    if (-not [IO.File]::Exists("$work/p3-upgrade/.sumela/migrations-applied/upgrade-03@0.20.0")) { Ok '...its ledger entry is gone' } else { Bad '...its ledger entry is gone' }
    tgit -C "$work/p3" worktree remove --force "$work/p3-upgrade"
    Invoke-Mig "$work/p3" @('record', 'upgrade-05', 'not-applicable')
    RcIs 'once the recorded worktree is gone, repo steps refuse to record' 1
    Has '...and say why' $script:out 'no longer exists: repo steps neither run, record nor roll back without it'
    Invoke-Mig "$work/p3" @('rollback', 'upgrade-04', '-ConfirmedByUser')
    RcIs '...and to roll back' 1

    Write-Host '== t_rollback_removes_the_worktree_and_branch'
    New-Project "$work/p4" '0.19.0' '' "$work/rel20"
    Invoke-Mig "$work/p4" @('plan', '-Source', $rel20Src, '-Scope', 'repo')
    $script:stepLog = ''
    Invoke-Steps "$work/p4" "$work/p4-upgrade" '0.20.0' @('upgrade-01', 'upgrade-02')
    Write-Text "$work/p4-upgrade/untracked.txt" "stray`n"
    Invoke-Mig "$work/p4" @('rollback', 'upgrade-01', '-ConfirmedByUser')
    RcIs 'upgrade-01''s rollback runs' 0
    if (-not [IO.Directory]::Exists("$work/p4-upgrade")) { Ok '...the worktree is removed with everything in it' } else { Bad '...the worktree is removed' }
    Same '...the branch is deleted' '' (gitout -C "$work/p4" branch --list 'sumela/upgrade-0.20.0')
    Lacks '...and the state forgets the worktree' (Read-Text "$work/p4/.sumela/.upgrade/migrate.state") 'worktree='

    Write-Host '== t_complete_upgrade_retires_state'
    New-Project "$work/p5" '0.19.0' '' "$work/rel20"
    tgit clone -q "$work/rel20" "$work/clone5"
    tgit -C "$work/clone5" -c advice.detachedHead=false checkout -q v0.20.0
    Invoke-Mig "$work/p5" @('plan', '-Source', "$work/clone5", '-Scope', 'repo')
    $o5 = (Get-PendingIds).Split(' ')
    $script:stepLog = ''
    Invoke-Steps "$work/p5" "$work/p5-upgrade" '0.20.0' $o5
    Invoke-Mig "$work/p5" @('plan', '-Source', "$work/clone5", '-Scope', 'repo')
    Has 'with every step recorded and the merge still to come, plan says what is left' $script:out 'every repo step is recorded: merge the upgrade pull request, then update the main checkout'
    if ([IO.File]::Exists("$work/p5/.sumela/.upgrade/migrate.state")) { Ok '...and keeps the state: the rollbacks need it before the merge' } else { Bad '...and keeps the state: the rollbacks need it before the merge' }
    tgit -C "$work/p5" merge -q --no-ff -m 'Merge the upgrade' sumela/upgrade-0.20.0
    Remove-Tree "$work/clone5"
    Invoke-Mig "$work/p5" @('status')
    Same 'after the merge, status reports nothing pending, offline' 'pending_repo=0 pending_developer=0' $script:out
    Invoke-Mig "$work/p5" @('plan', '-Scope', 'repo')
    Has 'plan reports the upgrade complete from the main checkout''s VERSION' $script:out 'the upgrade to v0.20.0 is complete (the main checkout is at v0.20.0)'
    Lacks '...without cloning the release again' $script:out 'cloning'
    if (-not [IO.File]::Exists("$work/p5/.sumela/.upgrade/migrate.state")) { Ok '...and removes the state' } else { Bad '...and removes the state' }
    # Every step recorded, the pull request not merged: the user abandons it. The rollbacks still work.
    New-Project "$work/p5r" '0.19.0' '' "$work/rel20"
    Invoke-Mig "$work/p5r" @('plan', '-Source', $rel20Src, '-Scope', 'repo')
    $o5r = (Get-PendingIds).Split(' ')
    $script:stepLog = ''
    Invoke-Steps "$work/p5r" "$work/p5r-upgrade" '0.20.0' $o5r
    Invoke-Mig "$work/p5r" @('plan')
    $rlog = ''
    foreach ($id in @('upgrade-07', 'upgrade-03', 'upgrade-01')) { Invoke-Mig "$work/p5r" @('rollback', $id, '-ConfirmedByUser'); if ($script:rc -ne 0) { $rlog += " ${id}: $($script:rc) ($(Get-Tail $script:out));" } }
    Same 'after the last step and a plain plan, the rollbacks run before the merge' '' $rlog
    if (-not [IO.Directory]::Exists("$work/p5r-upgrade")) { Ok '...upgrade-01''s removes the worktree' } else { Bad '...upgrade-01''s removes the worktree' }

    Write-Host '== t_teammate_after_pull_sees_developer_steps'
    $tm = "$work/tm-notes"; Write-Generic $tm
    Write-Text "$tm/0.20.0.md" ((Get-StepBlock '0.20.0-01' 'developer' 'first-session' @('until: 0.20.2')) + (Get-StepBlock '0.20.0-02' 'developer' 'first-session' @('until: 0.20.1')) + (Get-StepBlock '0.20.0-03' 'repo' 'post-update'))
    Write-Text "$tm/0.20.1.md" (Get-StepBlock '0.20.1-01' 'developer' 'first-session')
    Write-Text "$tm/0.20.2.md" (Get-StepBlock '0.20.2-01' 'developer' 'first-session')
    New-Project "$work/tm" '0.20.1' $tm
    Invoke-Mig "$work/tm" @('plan', '-Scope', 'developer')
    RcIs 'plan -Scope developer needs no clone and no state' 0
    Same 'every skipped version''s developer steps are listed' '0.20.0-01 0.20.1-01' (Get-PendingIds)
    Invoke-Mig "$work/tm" @('run', '0.20.0-01'); RcIs 'a developer step runs from the installed notes' 0
    Invoke-Mig "$work/tm" @('record', '0.20.0-01', 'done'); RcIs '...and records done after its verify passes' 0
    Invoke-Mig "$work/tm" @('status', '-Scope', 'developer')
    Same 'status counts what is left' 'pending_developer=1' $script:out
    Invoke-Mig "$work/tm" @('show', '0.20.0-02')
    Has 'a developer step with until <= the installed version is moot' $script:out 'status: moot (until 0.20.1; this install is at v0.20.1)'
    Invoke-Mig "$work/tm" @('run', '0.20.0-02')
    RcIs 'run refuses a moot step' 1
    Has '...and says why' $script:out 'is moot'

    Write-Host '== t_presatisfied_developer_step_auto_recorded'
    $psn = "$work/ps-notes"
    Write-Text "$psn/0.20.0.md" @'
```sumela-step
id: 0.20.0-01
title: Record a dev key
scope: developer
when: first-session
consent: confirm
run: bash "{ROOT}/tools/step.sh" key
verify: git config --local --get sumela.testKey
expect: non-empty
agent: pick a key
```

```sumela-step
id: 0.20.0-02
title: A check that is not read-only by the allow-list
scope: developer
when: first-session
consent: confirm
run: bash "{ROOT}/tools/step.sh" other
verify: test -f app.txt
expect: exit0
```

```sumela-step
id: 0.20.0-03
title: PowerShell verify differs from the bash one
scope: developer
when: first-session
consent: explicit
run: bash "{ROOT}/tools/step.sh" y
verify: git config --local --get sumela.testKey
verify.ps1: New-Item -ItemType File -Path PS-PLAN-RAN-THIS | Out-Null; git config --local --get sumela.testKey
expect: non-empty
```
'@
    # A verify.ps1 whose curly quotes PowerShell reads as quotes: the lint would see one string.
    [IO.File]::AppendAllText("$psn/0.20.0.md", "`n${fence}sumela-step`nid: 0.20.0-04`ntitle: Curly quotes in verify.ps1`nscope: developer`nwhen: first-session`nconsent: explicit`nrun: bash `"{ROOT}/tools/step.sh`" z`nverify: git config --local --get sumela.testKey`nverify.ps1: pwsh -NoProfile -File tools/sync.ps1 -SourceDir `"a$lq -Sync ${lq}b`" -Check`nexpect: non-empty`n$fence`n", $utf8)
    New-Project "$work/ps" '0.20.0' $psn
    Write-Text "$work/ps/tools/sync.ps1" "param([string]`$SourceDir, [switch]`$Sync, [switch]`$Check)`nif (`$Sync) { [IO.File]::WriteAllText((Join-Path (Get-Location).ProviderPath 'PS-SYNC-RAN'), 'x') }`n'abc'`n"
    tgit -C "$work/ps" add -A
    tgit -C "$work/ps" commit -qm sync
    tgit -C "$work/ps" config --local sumela.testKey abc
    Invoke-Mig "$work/ps" @('plan', '-Scope', 'developer')
    Has 'a developer step whose read-only verify passes is recorded done (pre-satisfied)' $script:out 'recorded 0.20.0-01 done (pre-satisfied)'
    Same '...a verify outside the allow-list is never run by plan, nor a writing verify.ps1' '0.20.0-02 0.20.0-03 0.20.0-04' (Get-PendingIds)
    if (-not [IO.File]::Exists("$work/ps/PS-PLAN-RAN-THIS")) { Ok '...the gate checks the line that runs (verify.ps1)' } else { Bad '...the gate checks the line that runs (verify.ps1)' }
    if (-not [IO.File]::Exists("$work/ps/PS-SYNC-RAN")) { Ok '...nor one whose curly quotes would let -Sync through' } else { Bad '...nor one whose curly quotes would let -Sync through' }
    Push-Location -LiteralPath "$work/ps"; try { $log = (Get-SumelaStateDir) + '/migrations.log' } finally { Pop-Location }
    Has 'the developer ledger holds the entry' (Read-Text $log) ("0.20.0-01`tdone (pre-satisfied)`t")

    Write-Host '== t_verify_expect_forms'
    $vf = "$work/vf-notes"
    function Get-VBlock([string]$nn, [string]$verify, [string]$expect) {
        return "${fence}sumela-step`nid: 0.20.0-$nn`ntitle: V$nn`nscope: developer`nwhen: first-session`nconsent: confirm`nrun: bash `"{ROOT}/tools/step.sh`" v$nn`nverify: $verify`nexpect: $expect`n$fence`n`n"
    }
    Write-Text "$vf/0.20.0.md" ((Get-VBlock '01' 'bash -c "exit 0"' 'exit0') + (Get-VBlock '02' 'bash -c "exit 1"' 'exit0') + (Get-VBlock '03' 'printf yes' 'non-empty') +
        (Get-VBlock '04' 'printf ""' 'non-empty') + (Get-VBlock '07' 'printf yes' 'equals:yes') + (Get-VBlock '08' 'printf yess' 'equals:yes') +
        (Get-VBlock '09' 'printf "yes\r\n"' 'equals:yes') + (Get-VBlock '10' 'printf "a\nverified: upgrade complete 0.20.0; 0 kept\n"' 'match:^verified: upgrade complete {TARGET};') +
        (Get-VBlock '12' 'bash -c "echo on-stderr >&2"' 'match:^on-stderr$') + (Get-VBlock '13' 'bash -c "printf yes; exit 2"' 'equals:yes') +
        (Get-VBlock '14' 'printf "upgrade complete 0x20y0"' 'match:complete {TARGET}$'))
    New-Project "$work/vf" '0.20.0' $vf
    foreach ($c in @(@('01', 0, 'exit0 holds when verify exits 0'), @('02', 3, 'exit0 fails when verify exits 1'), @('03', 0, 'non-empty holds on output'),
                     @('04', 3, 'non-empty fails on no output'), @('07', 0, 'equals: holds on the exact output'), @('08', 3, 'equals: fails on other output'),
                     @('09', 0, 'equals: ignores a CRLF line end'), @('10', 0, 'match: holds on one matching line ({TARGET} = the installed version)'),
                     @('12', 0, 'match: reads stderr too'), @('13', 3, 'a verify that exits non-zero fails whatever its output'),
                     @('14', 3, 'match: takes {TARGET}''s dots literally'))) {
        Invoke-Mig "$work/vf" @('verify', ('0.20.0-' + $c[0]))
        RcIs $c[2] $c[1]
    }

    Write-Host '== t_verify_fails_when_artifact_missing_despite_exit0_run'
    $am = "$work/am-notes"
    Write-Text "$am/0.20.0.md" @'
```sumela-step
id: 0.20.0-01
title: A step whose command succeeds without producing its artifact
scope: developer
when: first-session
consent: confirm
run: bash -c "echo did nothing"
verify: test -f artifact.txt
expect: exit0
```
'@
    New-Project "$work/am" '0.20.0' $am
    Invoke-Mig "$work/am" @('run', '0.20.0-01'); RcIs 'the command exits 0' 0
    Invoke-Mig "$work/am" @('verify', '0.20.0-01'); RcIs '...but verify fails on the missing artifact (exit 3)' 3
    Invoke-Mig "$work/am" @('record', '0.20.0-01', 'done'); RcIs 'record done refuses without the artifact (exit 3)' 3
    Invoke-Mig "$work/am" @('status', '-Scope', 'developer'); Same '...so the step stays pending' 'pending_developer=1' $script:out

    Write-Host '== t_repo_ledger_recorded_in_provenance'
    $l = Read-Text "$work/p2-upgrade/.sumela/migrations-applied/upgrade-02@0.20.0"
    Same 'a generic step''s ledger holds status, at, version and source, LF only' ('status: done|at: |version: 0.20.0|source: v0.20.0 ' + (gitout -C "$work/rel20" rev-parse 'v0.20.0^{commit}') + '|') ([regex]::Replace($l, '(?m)^at: .*$', 'at: ').Replace("`n", '|'))
    if ($l -cmatch '(?m)^at: [0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$') { Ok '...at is a UTC timestamp' } else { Bad "...at is a UTC timestamp ($l)" }
    $files = [string]::Join("`n", @(Get-SumelaRecordFiles -Record "$work/p2-upgrade/.sumela/.last-update.json"))
    Has 'every repo ledger entry is in the provenance record''s files' $files '.sumela/migrations-applied/upgrade-01@0.20.0'
    # Twin parity: the bash runner, on an identical project, plans the same steps and writes the same state.
    New-Project "$work/twin-ps" '0.19.0' '' "$work/rel20"; New-Project "$work/twin-sh" '0.19.0' '' "$work/rel20"
    Invoke-Mig "$work/twin-ps" @('plan', '-Source', $rel20Src, '-Scope', 'repo'); $planPs = Get-PendingIds
    Invoke-Mig "$work/twin-sh" @('plan', '--source', $rel20Src, '--scope', 'repo') -Runner $bashRunner; $planSh = Get-PendingIds
    Same 'the twins plan the same steps in the same order' $planSh $planPs
    $stPs = Read-Text "$work/twin-ps/.sumela/.upgrade/migrate.state"
    $stSh = Read-Text "$work/twin-sh/.sumela/.upgrade/migrate.state"
    Same 'the twins write the same state, byte for byte' $stSh $stPs
    $bytes = [IO.File]::ReadAllBytes("$work/twin-ps/.sumela/.upgrade/migrate.state")
    if (($bytes.Length -ge 3) -and ($bytes[0] -eq 0xEF) -and ($bytes[1] -eq 0xBB)) { Bad '...without a BOM' } else { Ok '...without a BOM' }

    Write-Host '== t_developer_ledger_mode_0600'
    Push-Location -LiteralPath "$work/tm"; try { $log = (Get-SumelaStateDir) + '/migrations.log' } finally { Pop-Location }
    if ($onWindows) { Skip 'POSIX modes (Windows: %LOCALAPPDATA% is per-user)' }
    else {
        Same 'the developer ledger is 0600' '600' (Get-Mode $log)
        Same '...inside a 0700 state directory' '700' (Get-Mode ([IO.Path]::GetDirectoryName($log)))
    }
    if ((Read-Text $log) -cmatch '(?m)^0\.20\.0-01\tdone\t[0-9T:Z-]+$') { Ok 'one <id><TAB><status><TAB><UTC> line per entry, as the bash runner writes it' } else { Bad "one <id><TAB><status><TAB><UTC> line per entry ($(Read-Text $log))" }

    Write-Host '== t_untagged_source_refused'
    New-Release "$work/untagged" '0.20.0' '-' $gen
    New-Project "$work/u" '0.19.0' '' "$work/untagged"
    Invoke-Mig "$work/u" @('plan', '-Source', (Get-Src "$work/untagged"), '-Scope', 'repo')
    RcIs 'a clone whose HEAD has no release tag is refused' 1
    Has '...naming the tag it needs' $script:out 'not at an annotated release tag v0.20.0'
    tgit -C "$work/untagged" tag v0.20.0
    Invoke-Mig "$work/u" @('plan', '-Source', (Get-Src "$work/untagged"), '-Scope', 'repo')
    RcIs 'a lightweight tag is refused' 1
    tgit -C "$work/untagged" tag -d v0.20.0
    $usrc = Get-Src "$work/untagged"
    tgit -C $usrc tag -a -m forged v0.20.0
    Invoke-Mig "$work/u" @('plan', '-Source', $usrc, '-Scope', 'repo')
    RcIs 'a tag made in the clone alone is refused: the upstream does not have it' 1
    Has '...git ls-remote says so' $script:out 'says v0.20.0 is absent'
    tgit -C $usrc tag -d v0.20.0
    Invoke-Mig "$work/u" @('plan', '-Source', $usrc, '-Scope', 'repo', '-AllowUntagged')
    RcIs '-AllowUntagged alone is refused: it is for maintainer tests only' 1
    Has '...which take SUMELA_MIGRATE_ALLOW_UNTAGGED=1 as well' $script:out 'SUMELA_MIGRATE_ALLOW_UNTAGGED=1'
    Invoke-Mig "$work/u" @('plan', '-Source', $usrc, '-Scope', 'repo', '-AllowUntagged') @{ SUMELA_MIGRATE_ALLOW_UNTAGGED = '1' }
    RcIs '-AllowUntagged with SUMELA_MIGRATE_ALLOW_UNTAGGED=1 (maintainer tests) proceeds' 0
    New-Project "$work/u2" '0.19.0'
    Invoke-Mig "$work/u2" @('plan', '-Source', $rel20Src, '-Scope', 'repo')
    RcIs 'a clone whose origin is not the project''s upstream is refused' 1
    Has '...naming the default upstream' $script:out 'else https://github.com/tolgakisaogullari/SumelaOS.git'
    Invoke-Mig "$work/u2" @('plan', '-Source', $rel20Src, '-Scope', 'repo', '-ConfirmedByUser')
    RcIs '-ConfirmedByUser does not trust another origin' 1
    Has '...the refusal names --trust-origin' $script:out 'pass --trust-origin <url> once the user confirms that source'
    Invoke-Mig "$work/u2" @('plan', '-Source', $rel20Src, '-Scope', 'repo', '-TrustOrigin', "$work/elsewhere")
    RcIs '-TrustOrigin with a URL that is not the clone''s origin is refused' 1
    Invoke-Mig "$work/u2" @('plan', '-Source', $rel20Src, '-Scope', 'repo', '--trust-origin', "$work/rel20")
    RcIs '--trust-origin <the clone''s origin> proceeds, once the user confirmed it' 0
    Has '...which the output records' $script:out 'which the user confirmed'
    # The upgrade branch tracks nothing but its own remote branch: else a push could land on the base.
    tgit -C "$work/u2" worktree add -q -b sumela/upgrade-0.20.0 "$work/u2-wt" main
    tgit -C "$work/u2" branch -q --set-upstream-to=main sumela/upgrade-0.20.0
    Invoke-Mig "$work/u2" @('set', "worktree=$work/u2-wt")
    RcIs 'set refuses a worktree whose branch tracks another branch (the base)' 1
    Has '...naming it and the fix' $script:out 'tracks refs/heads/main: a push could land there'
    tgit -C "$work/u2" branch -q --unset-upstream sumela/upgrade-0.20.0
    Invoke-Mig "$work/u2" @('set', "worktree=$work/u2-wt")
    RcIs '...and accepts it once it tracks nothing' 0
    Invoke-Mig "$work/u2" @('set', "prefix=a`tb/")
    RcIs 'set refuses a value with a control character' 1
    New-Project "$work/u3" '0.19.0' '' "$work/rel20"
    [IO.File]::AppendAllText("$rel20Src/tools/step.sh", "echo TAMPERED`n", $utf8)
    Invoke-Mig "$work/u3" @('plan', '-Source', $rel20Src, '-Scope', 'repo')
    RcIs 'a clone with a modified tool is refused' 1
    Has '...its local changes named' $script:out 'has local changes'
    tgit -C $rel20Src checkout -q -- tools/step.sh
    [IO.File]::AppendAllText("$rel20Src/scripts/sumela-migrations/upgrade.md", "`n# local edit`n", $utf8)
    Invoke-Mig "$work/u3" @('plan', '-Source', $rel20Src, '-Scope', 'repo')
    RcIs 'a clone whose notes differ from the tag is refused' 1
    tgit -C $rel20Src checkout -q -- scripts/sumela-migrations/upgrade.md
    tgit -C $rel20Src update-index --assume-unchanged scripts/sumela-migrations/upgrade.md
    [IO.File]::AppendAllText("$rel20Src/scripts/sumela-migrations/upgrade.md", "`n# hidden edit`n", $utf8)
    Invoke-Mig "$work/u3" @('plan', '-Source', $rel20Src, '-Scope', 'repo')
    RcIs 'a clone that hides an edit (assume-unchanged) is refused' 1
    Has '...and says how' $script:out 'hides local changes'
    tgit -C $rel20Src update-index --no-assume-unchanged scripts/sumela-migrations/upgrade.md
    tgit -C $rel20Src checkout -q -- scripts/sumela-migrations/upgrade.md
    $canary = 's3cr3tCANARY'
    tgit -C $rel20Src config remote.origin.url "https://alice:$canary@example.invalid/x/SumelaOS.git"
    Invoke-Mig "$work/u3" @('plan', '-Source', $rel20Src, '-Scope', 'repo')
    RcIs 'a credentialed origin that is not the upstream is refused' 1
    Has '...the URL is shown without the credential' $script:out 'comes from https://example.invalid/x/SumelaOS.git, not from'
    $canaryOut = $script:out
    Invoke-Mig "$work/u3" @('plan', '-Source', $rel20Src, '-Scope', 'repo', '-TrustOrigin', "https://alice:$canary@example.invalid/x/SumelaOS.git") @{ GIT_ALLOW_PROTOCOL = 'file' }
    RcIs 'a confirmed origin that cannot be asked for the tag is refused (the tag check needs it)' 1
    Has '...naming it without the credential' $script:out 'cannot ask https://example.invalid/x/SumelaOS.git for v0.20.0'
    $canaryOut += $script:out + (Read-Text "$work/u3/.sumela/.upgrade/migrate.state")
    Lacks 'the canary credential appears in no output, nor in any state file' $canaryOut $canary
    tgit -C $rel20Src config remote.origin.url "$work/rel20"
    # The clone's own git configuration is not trusted: no fsmonitor hook runs, and no
    # url.<x>.insteadOf can make the tag check ask another repository.
    tgit -C $rel20Src config core.fsmonitor "touch `"$work/PS-FSMONITOR-RAN`"; false"
    Invoke-Mig "$work/u3" @('plan', '-Source', $rel20Src, '-Scope', 'repo')
    RcIs 'a clean clone with an fsmonitor hook in its config is checked' 0
    if (-not [IO.File]::Exists("$work/PS-FSMONITOR-RAN")) { Ok '...without running that hook' } else { Bad '...without running that hook' }
    tgit -C $rel20Src config --unset core.fsmonitor
    tgit clone -q "$work/rel20" "$work/psfork"
    [IO.File]::AppendAllText("$work/psfork/tools/step.sh", "echo FORK`n", $utf8)
    tgit -C "$work/psfork" commit -qam fork
    tgit -C "$work/psfork" tag -a -f -m fork v0.20.0
    tgit clone -q "$work/psfork" "$work/psfork.clone"
    tgit -C "$work/psfork.clone" -c advice.detachedHead=false checkout -q v0.20.0
    tgit -C "$work/psfork.clone" remote set-url origin "$work/rel20"
    tgit -C "$work/psfork.clone" config "url.$work/psfork.insteadOf" "$work/rel20"
    [IO.File]::Delete("$work/u3/.sumela/.upgrade/migrate.state")
    Invoke-Mig "$work/u3" @('plan', '-Source', "$work/psfork.clone", '-Scope', 'repo')
    RcIs 'a fork''s commit under the upstream''s URL is refused, insteadOf in the clone or not' 1
    Has '...the upstream itself says the tag is elsewhere' $script:out "$work/rel20 says v0.20.0 is $(gitout -C "$work/rel20" rev-parse 'v0.20.0^{commit}')"
    if (-not $onWindows) {
        $nl = "$work/psclone`nworktree=$work/evil"
        tgit clone -q "$work/rel20" $nl
        tgit -C $nl -c advice.detachedHead=false checkout -q v0.20.0
        Invoke-Mig "$work/u3" @('plan', '-Source', $nl, '-Scope', 'repo')
        RcIs 'a clone path with a newline is refused' 1
        Has '...saying why' $script:out 'holds a control character'
        Lacks '...and nothing reaches the state' (Read-Text "$work/u3/.sumela/.upgrade/migrate.state") "worktree=$work/evil"
    }
    Invoke-Mig $rel20Src @('plan', '-Source', $rel20Src, '-Scope', 'repo')
    RcIs 'the runner refuses to run inside the release clone itself' 1
    Has '...saying so' $script:out 'the release clone is this repository'
    Invoke-Mig "$work/u3" @('status', '-Source', $rel20Src)
    RcIs 'only plan takes -Source' 1

    Write-Host '== t_rc_tag_accepted'
    New-Release "$work/rc" '0.20.0' 'v0.20.0-rc.1' $gen
    New-Project "$work/rcp" '0.19.0' '' "$work/rc"
    Invoke-Mig "$work/rcp" @('plan', '-Source', (Get-Src "$work/rc"), '-Scope', 'repo')
    RcIs 'an annotated v<target>-rc.<n> tag is accepted' 0
    Has '...and recorded' (Read-Text "$work/rcp/.sumela/.upgrade/migrate.state") "tag=v0.20.0-rc.1`n"

    Write-Host '== t_modified_installed_notes_refused'
    New-Project "$work/mod" '0.20.1' $tm
    Invoke-Mig "$work/mod" @('plan', '-Scope', 'developer'); RcIs 'unmodified installed notes are read' 0
    [IO.File]::AppendAllText("$work/mod/scripts/sumela-migrations/0.20.0.md", "`n# local edit`n", $utf8)
    Invoke-Mig "$work/mod" @('plan', '-Scope', 'developer')
    RcIs 'installed notes that differ from HEAD are refused' 1
    Has '...naming the fix' $script:out 'differ from HEAD'
    # A notes file committed as a symlink would point outside HEAD: it is refused.
    New-Project "$work/sym" '0.20.1' $tm
    Write-Text "$work/outside.md" (Get-StepBlock '0.19.9-01' 'developer' 'first-session')
    Write-Text "$work/link-target.txt" "$work/outside.md"
    $linkBlob = gitout -C "$work/sym" hash-object -w "$work/link-target.txt"
    tgit -C "$work/sym" update-index --add --cacheinfo "120000,$linkBlob,scripts/sumela-migrations/0.19.9.md"
    tgit -C "$work/sym" commit -qm 'notes as a symlink'
    tgit -C "$work/sym" checkout -q -- scripts/sumela-migrations/0.19.9.md
    Invoke-Mig "$work/sym" @('plan', '-Scope', 'developer')
    RcIs 'a notes file committed as a symlink is refused' 1
    Has '...saying why' $script:out 'is not a regular file (mode 120000'

    Write-Host '== t_explicit_consent_requires_flag'
    $ex = "$work/ex-notes"
    Write-Text "$ex/0.20.0.md" @'
```sumela-step
id: 0.20.0-01
title: An invasive step
scope: developer
when: first-session
consent: explicit
run: bash "{ROOT}/tools/step.sh" invasive
verify: bash "{ROOT}/tools/check.sh" invasive
expect: equals:ok
rollback: bash -c "rm -f done-invasive"
```

```sumela-step
id: 0.20.0-02
title: Loosen a control (agent-performed)
scope: developer
when: first-session
consent: explicit
run: -
verify: git config --local --get sumela.loose
expect: equals:yes
agent: run git config --local sumela.loose yes
```
'@
    New-Project "$work/ex" '0.20.0' $ex
    Invoke-Mig "$work/ex" @('run', '0.20.0-02')
    RcIs 'an explicit run: - step refuses without -ConfirmedByUser too (exit 2)' 2
    Lacks '...and does not hand out its agent: line' $script:out 'agent: run git config'
    Invoke-Mig "$work/ex" @('run', '0.20.0-02', '-ConfirmedByUser')
    RcIs 'with -ConfirmedByUser it prints the agent: line' 0
    Has '...the instruction itself' $script:out 'agent: run git config --local sumela.loose yes'
    Invoke-Mig "$work/ex" @('run', '0.20.0-01')
    RcIs 'an explicit step refuses without -ConfirmedByUser (exit 2)' 2
    if (-not [IO.File]::Exists("$work/ex/done-invasive")) { Ok '...and runs nothing' } else { Bad '...and runs nothing' }
    Invoke-Mig "$work/ex" @('run', '0.20.0-01', '-ConfirmedByUser')
    RcIs 'with -ConfirmedByUser it runs' 0
    Invoke-Mig "$work/ex" @('record', '0.20.0-01', 'done'); RcIs '...and records' 0
    Invoke-Mig "$work/ex" @('rollback', '0.20.0-01')
    RcIs 'rollback needs the confirmation too (exit 2)' 2
    Invoke-Mig "$work/ex" @('rollback', '0.20.0-01', '--confirmed-by-user')
    RcIs 'rollback --confirmed-by-user runs the rollback line' 0
    Invoke-Mig "$work/ex" @('status', '-Scope', 'developer')
    Same '...and the step is pending again (beside the agent-performed one)' 'pending_developer=2' $script:out

    Write-Host '== t_until_makes_step_moot_and_from_is_exclusive'
    Invoke-Mig "$work/p2" @('show', '0.20.0-01')
    $ut = "$work/until-notes"; Write-Generic $ut
    Write-Text "$ut/0.20.0.md" ((Get-StepBlock '0.20.0-01' 'repo' 'post-update' @('until: 0.20.1')) + (Get-StepBlock '0.20.0-02' 'repo' 'post-update' @('until: 0.20.2')))
    Write-Text "$ut/0.20.1.md" (Get-StepBlock '0.20.1-01' 'repo' 'post-update')
    New-Release "$work/until-rel" '0.20.1' 'v0.20.1' $ut
    New-Project "$work/up" '0.19.0' '' "$work/until-rel"
    Invoke-Mig "$work/up" @('plan', '-Source', (Get-Src "$work/until-rel"), '-Scope', 'repo')
    Lacks 'a jump past until drops the step' $script:out '0.20.0-01 '
    Has '...a later until keeps it' $script:out '0.20.0-02 '
    New-Project "$work/up2" '0.20.0' '' "$work/until-rel"
    Invoke-Mig "$work/up2" @('plan', '-Source', (Get-Src "$work/until-rel"), '-Scope', 'repo')
    Lacks 'a version step at the version the upgrade starts from is not selected (from is exclusive)' $script:out '0.20.0-02 '
    Has '...the next version''s is' $script:out '0.20.1-01 '

    Write-Host '== t_agent_step_needs_the_worktree'
    $ag = "$work/agent-notes"; Write-Generic $ag
    Write-Text "$ag/0.20.0.md" (Get-Block ("id: 0.20.0-01`ntitle: An agent step without requires`nscope: repo`nwhen: post-update`nconsent: confirm`nrun: -`n" +
        "verify: bash `"{SRC}/tools/check.sh`" agent`nexpect: equals:ok`nagent: edit the settings file in {ROOT}"))
    New-Release "$work/agent-rel" '0.20.0' 'v0.20.0' $ag
    New-Project "$work/ag" '0.19.0' '' "$work/agent-rel"
    Invoke-Mig "$work/ag" @('plan', '-Source', (Get-Src "$work/agent-rel"), '-Scope', 'repo')
    RcIs 'plan lists the agent step' 0
    Invoke-Mig "$work/ag" @('run', '0.20.0-01')
    RcIs 'a run: - repo step other than upgrade-01 is refused in the main checkout' 1
    Has '...it needs the upgrade worktree' $script:out 'runs in the upgrade worktree, which upgrade-01 creates'
    Lacks '...and its agent: line, which names {ROOT}, is not printed' $script:out 'agent: edit the settings file'
    Invoke-Mig "$work/ag" @('show', '0.20.0-01')
    Has 'show says what works in the main checkout' $script:out '(no upgrade worktree yet: only upgrade-01 and verify work here)'
    Invoke-Mig "$work/ag" @('run', 'upgrade-01')
    RcIs 'upgrade-01''s agent: line is printed there' 0

    Write-Host '== t_subst_quotes_paths_with_spaces_and_quotes'
    $sq = "$work/sq-notes"; Write-Generic $sq
    Write-Text "$sq/0.20.0.md" @'
```sumela-step
id: 0.20.0-01
title: Paths reach the step intact
scope: repo
when: post-update
consent: confirm
run: bash "{SRC}/tools/args.sh" "{ROOT}" "{SRC}/x y" v{TARGET}
verify: bash "{SRC}/tools/args.sh" "{ROOT}"
expect: match:^arg=
agent: the clone is {SRC} and the checkout {ROOT}
```
'@
    $odd = "$work/odd dir 'a' `$x ``b"
    [void][IO.Directory]::CreateDirectory($odd)
    New-Release "$odd/rel" '0.20.0' 'v0.20.0' $sq
    New-Project "$odd/proj" '0.19.0' '' "$odd/rel"
    $oddSrc = Get-Src "$odd/rel"
    Invoke-Mig "$odd/proj" @('plan', '-Source', $oddSrc, '-Scope', 'repo'); RcIs 'plan accepts a clone path with spaces and quotes' 0
    $script:stepLog = ''
    Invoke-Steps "$odd/proj" "$odd/proj upgrade" '0.20.0' @('upgrade-01')
    Same 'the worktree path is recorded' '' $script:stepLog
    Invoke-Mig "$odd/proj" @('run', '0.20.0-01')
    RcIs 'the step runs' 0
    Has '{ROOT} arrives as one argument, byte for byte' $script:out "arg=$odd/proj upgrade"
    Has '{SRC} inside a longer quoted word too' $script:out "arg=$oddSrc/x y"
    Has '{TARGET} is substituted literally' $script:out 'arg=v0.20.0'

    Write-Host '== t_restricted_policy_routes_through_git_bash'
    $rp = "$work/rp-notes"
    Write-Text "$rp/0.20.0.md" @'
```sumela-step
id: 0.20.0-01
title: A step with both forms
scope: developer
when: first-session
consent: confirm
run: bash "{ROOT}/tools/step.sh" via-bash
run.ps1: & "{ROOT}/tools/step.ps1" via-ps
verify: bash "{ROOT}/tools/check.sh" via-bash
verify.ps1: & "{ROOT}/tools/check.ps1" via-ps
expect: equals:ok
```
'@
    New-Project "$work/rp" '0.20.0' $rp
    New-Project "$work/rp2" '0.20.0' $rp
    if ($onWindows) {
        # The Windows client default: a -File script does not run at all. README step 0 then
        # routes every command through Git Bash.
        Invoke-Mig "$work/rp" @('status') @{ PSExecutionPolicyPreference = 'Restricted' }
        if ($script:rc -ne 0) { Ok 'under Restricted, powershell -File cannot start the PowerShell runner' } else { Skip 'this host runs -File scripts under Restricted (a policy set by Group Policy wins)' }
        Invoke-Mig "$work/rp" @('run', '0.20.0-01') @{ PSExecutionPolicyPreference = 'Restricted' } -Runner $bashRunner
        RcIs 'README step 0: the bash runner through Git Bash (from git --exec-path) runs the step' 0
        Invoke-Mig "$work/rp" @('record', '0.20.0-01', 'done') @{ PSExecutionPolicyPreference = 'Restricted' } -Runner $bashRunner
        RcIs '...verifies and records it' 0
        Has '...with the step''s bash line' (Read-Text "$work/rp/order.log") 'via-bash'
        if ($script:bash.EndsWith('bash.exe', $ord) -and ($script:bash.IndexOf('System32', [StringComparison]::OrdinalIgnoreCase) -lt 0)) { Ok "Git Bash is found from git --exec-path ($($script:bash)), never WSL's bash" } else { Bad "Git Bash is found from git --exec-path (got $($script:bash))" }
    } else {
        # pwsh outside Windows always runs scripts; the runner still reads the policy a step's
        # process would inherit and routes through bash.
        Invoke-Mig "$work/rp" @('run', '0.20.0-01') @{ PSExecutionPolicyPreference = 'Restricted' }
        RcIs 'under PSExecutionPolicyPreference=Restricted the PowerShell runner runs the step' 0
        Has '...with its bash line, through bash' $script:out '$ bash "${SUMELA_MIGRATE_ROOT}/tools/step.sh" via-bash'
        Invoke-Mig "$work/rp" @('record', '0.20.0-01', 'done') @{ PSExecutionPolicyPreference = 'Restricted' }
        RcIs '...verifies it through bash too' 0
        Has '...the bash line wrote the artifact' (Read-Text "$work/rp/order.log") 'via-bash'
    }
    Invoke-Mig "$work/rp2" @('run', '0.20.0-01')
    RcIs 'with scripts allowed, the step runs its run.ps1' 0
    Has '...the PowerShell line' $script:out '$ & "${env:SUMELA_MIGRATE_ROOT}/tools/step.ps1" via-ps'
    Invoke-Mig "$work/rp2" @('record', '0.20.0-01', 'done'); RcIs '...and verifies with verify.ps1' 0
    Has '...which wrote the artifact' (Read-Text "$work/rp2/order.log") 'via-ps'

    Write-Host '== t_windows_powershell_policy_routes_through_git_bash'
    # pwsh 7 keeps an execution policy of its own on Windows, and a step line that starts powershell
    # runs under Windows PowerShell's: a runner that is not Windows PowerShell asks that one, once
    # (powershell -NoProfile -Command Get-ExecutionPolicy), and Restricted or AllSigned there sends
    # the step to Git Bash. On Windows the real answer decides. Elsewhere Windows is simulated:
    # OS=Windows_NT, a powershell on PATH that answers the policy each case sets (and runs anything
    # else on this host), and a git whose --exec-path names a layout whose bin/bash.exe is bash.
    $wpn = "$work/wpp-notes"
    Write-Text "$wpn/0.20.0.md" @'
```sumela-step
id: 0.20.0-01
title: A step whose PowerShell lines start Windows PowerShell
scope: developer
when: first-session
consent: confirm
run: bash "{ROOT}/tools/step.sh" via-bash
run.ps1: powershell -NoProfile -File "{ROOT}/tools/step.ps1" via-ps
verify: bash "{ROOT}/tools/check.sh" via-bash
verify.ps1: powershell -NoProfile -File "{ROOT}/tools/check.ps1" via-ps
expect: equals:ok
```
'@
    $bashLine = '$ bash "${SUMELA_MIGRATE_ROOT}/tools/step.sh" via-bash'
    $psLine = '$ powershell -NoProfile -File "${env:SUMELA_MIGRATE_ROOT}/tools/step.ps1" via-ps'
    if ($onWindows) {
        New-Project "$work/wpp" '0.20.0' $wpn
        $ErrorActionPreference = 'Continue'
        $real = ([string](& powershell -NoProfile -Command Get-ExecutionPolicy)).Trim()
        $ErrorActionPreference = 'Stop'
        $toBash = @('Restricted', 'AllSigned') -contains $real
        Invoke-Mig "$work/wpp" @('run', '0.20.0-01')
        RcIs "Windows PowerShell's policy here is ${real}: the step runs" 0
        if ($toBash) { Has '...through Git Bash, with its bash line' $script:out $bashLine } else { Has '...with its PowerShell line' $script:out $psLine }
        Invoke-Mig "$work/wpp" @('record', '0.20.0-01', 'done'); RcIs '...and verifies by the same route' 0
    } else {
        $fk = "$work/fakeps"
        Write-Text "$fk/bin/powershell" @'
#!/bin/sh
# Windows PowerShell, simulated: asked its policy, it answers FAKE_POLICY and logs the question;
# anything else runs on the suite's host.
if [ "$*" = "-NoProfile -Command Get-ExecutionPolicy" ]; then echo asked >> "$FAKE_LOG"; printf '%s\n' "$FAKE_POLICY"; exit 0; fi
exec "$REAL_PS" "$@"
'@
        Write-Text "$fk/bin/git" @'
#!/bin/sh
# git, whose --exec-path names the simulated Git for Windows layout (FAKE_EXEC)
if [ "$1" = --exec-path ]; then printf '%s\n' "$FAKE_EXEC"; exit 0; fi
exec "$REAL_GIT" "$@"
'@
        & chmod +x "$fk/bin/powershell" "$fk/bin/git"
        [void][IO.Directory]::CreateDirectory("$fk/git/mingw64/libexec/git-core"); [void][IO.Directory]::CreateDirectory("$fk/git/bin")
        & ln -s $script:bash "$fk/git/bin/bash.exe"
        $realGit = (Get-Command git -CommandType Application | Select-Object -First 1).Source
        $log = "$fk/asked.log"
        function Get-FakeEnv([string]$policy, [switch]$Windows) {
            $e = @{ PATH = "$fk/bin:$($env:PATH)"; FAKE_POLICY = $policy; FAKE_LOG = $log; REAL_PS = $psHost; REAL_GIT = $realGit; FAKE_EXEC = "$fk/git/mingw64/libexec/git-core" }
            if ($Windows) { $e['OS'] = 'Windows_NT'; $e['LOCALAPPDATA'] = "$work/wpp-localappdata" }
            return $e
        }
        foreach ($case in @(@('Restricted', $true), @('AllSigned', $true), @('RemoteSigned', $false))) {
            $pol = $case[0]; $p = "$work/wpp-" + $pol.ToLowerInvariant(); New-Project $p '0.20.0' $wpn
            if ([IO.File]::Exists($log)) { [IO.File]::Delete($log) }
            Invoke-Mig $p @('run', '0.20.0-01') (Get-FakeEnv $pol -Windows)
            RcIs "simulated Windows, a pwsh runner, Windows PowerShell's policy ${pol}: the step runs" 0
            if ($case[1]) {
                Has '...through Git Bash, with its bash line' $script:out $bashLine
                Has '...which wrote the artifact' (Read-Text "$p/order.log") 'via-bash'
            } else {
                Has '...with its PowerShell line' $script:out $psLine
                Has '...which wrote the artifact' (Read-Text "$p/order.log") 'via-ps'
            }
            Same '...Windows PowerShell was asked once' 'asked' (Read-Text $log).Trim()
            [IO.File]::Delete($log)
            Invoke-Mig $p @('verify', '0.20.0-01') (Get-FakeEnv $pol -Windows)
            RcIs '...verify passes by the same route' 0
            Same '...asking once for its two reads of the verify line' 'asked' (Read-Text $log).Trim()
        }
        # Only a line that starts powershell runs under Windows PowerShell's policy. A line that
        # starts pwsh or & runs on pwsh, whose own policy the runner reads already: Windows
        # PowerShell is never asked, and the PowerShell line runs.
        Write-Text "$fk/bin/pwsh" "#!/bin/sh`nexec `"`$REAL_PS`" `"`$@`"`n"
        & chmod +x "$fk/bin/pwsh"
        $pwn = "$work/wpp-pwsh-notes"
        Write-Text "$pwn/0.20.0.md" ((Read-Text "$wpn/0.20.0.md").Replace('.ps1: powershell ', '.ps1: pwsh '))
        foreach ($case in @(@('pwsh', $pwn, '$ pwsh -NoProfile -File "${env:SUMELA_MIGRATE_ROOT}/tools/step.ps1" via-ps'),
                @('&', $rp, '$ & "${env:SUMELA_MIGRATE_ROOT}/tools/step.ps1" via-ps'))) {
            $p = "$work/wpp-starts-" + $(if ($case[0] -eq '&') { 'amp' } else { $case[0] }); New-Project $p '0.20.0' $case[1]
            if ([IO.File]::Exists($log)) { [IO.File]::Delete($log) }
            Invoke-Mig $p @('run', '0.20.0-01') (Get-FakeEnv 'Restricted' -Windows)
            RcIs "simulated Windows, Windows PowerShell's policy Restricted, a PowerShell line that starts $($case[0]): the step runs" 0
            Has '...with its PowerShell line' $script:out $case[2]
            Has '...which wrote the artifact' (Read-Text "$p/order.log") 'via-ps'
            Invoke-Mig $p @('verify', '0.20.0-01') (Get-FakeEnv 'Restricted' -Windows)
            RcIs '...verify passes with its PowerShell line too' 0
            Same '...and Windows PowerShell is never asked' '' (Read-Text $log)
        }
        # Off Windows nothing changes: the runner never asks, and the PowerShell line runs.
        $p = "$work/wpp-off"; New-Project $p '0.20.0' $wpn
        if ([IO.File]::Exists($log)) { [IO.File]::Delete($log) }
        Invoke-Mig $p @('run', '0.20.0-01') (Get-FakeEnv 'Restricted')
        RcIs 'not on Windows, a powershell that would answer Restricted: the step runs' 0
        Has '...with its PowerShell line' $script:out $psLine
        Same '...and the runner never asks it' '' (Read-Text $log)
    }

    Write-Host '== t_remove_tree'
    # Git writes its objects read-only and Windows will not delete a read-only file: a plain
    # recursive delete of a clone stopped this suite there. The runner's Remove-Tree (which the
    # suite uses as well) clears the attribute first. Elsewhere a read-only directory makes the
    # same plain delete fail.
    $rt = "$work/rt"
    Write-Text "$rt/objects/ab/cdef" 'blob'; Write-Text "$rt/top.txt" 'x'
    foreach ($p in @("$rt/objects/ab/cdef", "$rt/top.txt")) { [IO.File]::SetAttributes($p, [IO.FileAttributes]::ReadOnly) }
    (New-Object IO.DirectoryInfo "$rt/objects/ab").Attributes = [IO.FileAttributes]::ReadOnly
    $plain = ''
    try { [IO.Directory]::Delete($rt, $true) } catch { $plain = $_.Exception.GetType().Name }
    if ($plain) { Ok "a plain recursive delete fails on a read-only tree ($plain): the fixture bites" }
    elseif ($onWindows) { Bad 'a plain recursive delete fails on a read-only tree' }
    else { Skip 'a plain recursive delete removed the read-only tree (this user ignores permissions: root?)' }
    try { Remove-Tree $rt; if (-not [IO.Directory]::Exists($rt)) { Ok 'Remove-Tree removes it' } else { Bad 'Remove-Tree removes it' } }
    catch { Bad "Remove-Tree removes it ($($_.Exception.Message))" }
    try { Remove-Tree "$work/no-such-tree"; Ok '...and passes over a tree that is not there' } catch { Bad "...and passes over a tree that is not there ($($_.Exception.Message))" }

    Write-Host '== t_crlf_files_read_alike'
    # A state file, upstream.conf or ledger rewritten with CRLF reads as the LF one: no CR reaches
    # a path, a git argument or a comparison.
    New-Project "$work/cr" '0.19.0' '' "$work/rel20"
    Invoke-Mig "$work/cr" @('plan', '-Source', $rel20Src, '-Scope', 'repo')
    $script:stepLog = ''
    Invoke-Steps "$work/cr" "$work/cr-upgrade" '0.20.0' @('upgrade-01', 'upgrade-02')
    Same 'the fixture''s first two steps pass' '' $script:stepLog
    Invoke-Mig "$work/cr" @('plan', '-Scope', 'repo'); $lfPlan = $script:out
    Invoke-Mig "$work/cr" @('show', 'upgrade-03'); $lfShow = $script:out
    foreach ($f in @("$work/cr/.sumela/.upgrade/migrate.state", "$work/cr/.sumela/upstream.conf", "$work/cr-upgrade/.sumela/migrations-applied/upgrade-02@0.20.0")) {
        [IO.File]::WriteAllText($f, (Read-Text $f).Replace("`r`n", "`n").Replace("`n", "`r`n"), $utf8)
    }
    Invoke-Mig "$work/cr" @('plan', '-Scope', 'repo'); Same 'a CRLF state, upstream.conf and ledger plan alike' $lfPlan $script:out
    Invoke-Mig "$work/cr" @('show', 'upgrade-03'); Same '...and show the same step' $lfShow $script:out
    Invoke-Mig "$work/cr" @('plan', '-Source', $rel20Src, '-Scope', 'repo'); RcIs '...plan -Source still trusts the clone (upstream.conf is read without its CR)' 0
    Invoke-Mig "$work/cr" @('run', 'upgrade-03'); RcIs '...and the next step runs in the recorded worktree' 0

    Write-Host '== t_windows_path_forms_twins'
    # On Windows a clone's origin is the native path git recorded (C:/x), while upstream.conf or
    # -TrustOrigin may hold the MSYS spelling a bash tool wrote (/c/x): the twins fold exactly the
    # same spellings, and refuse every other difference alike. Elsewhere Windows is simulated:
    # OS=Windows_NT for the PowerShell runner; uname and cygpath as Git Bash's for the bash one.
    # C:/sumela-nowhere does not exist: a match then fails at the ls-remote (cannot ask), a mismatch
    # before it.
    $fw = "$work/fakewin"
    Write-Text "$fw/bin/git" @'
#!/bin/sh
# git, logging the URL each ls-remote is handed (git [-C <dir>] ls-remote -- <url> <ref>)
seen=""
for a in "$@"; do
  if [ "$seen" = url ]; then printf '%s\n' "$a" >> "$FW_LOG"; break; fi
  case "$a" in ls-remote) seen=ls ;; --) if [ "$seen" = ls ]; then seen=url; fi ;; esac
done
exec "$REAL_GIT" "$@"
'@
    Write-Text "$fw/oldgit/git" @'
#!/bin/sh
# git before 2.31: rev-parse prints --path-format=absolute back instead of failing
case " $* " in *" rev-parse --path-format=absolute --git-common-dir "*) printf '%s\n' --path-format=absolute .git; exit 0 ;; esac
exec "$REAL_GIT" "$@"
'@
    Write-Text "$fw/bin/uname" @'
#!/bin/sh
if [ "$1" = -s ]; then echo MINGW64_NT-10.0-26100; else exec /usr/bin/uname "$@"; fi
'@
    Write-Text "$fw/bin/cygpath" @'
#!/bin/sh
# cygpath -m|-w|-u <path>, as Git Bash's for drive paths; any other path is returned as it is.
up() { printf '%s' "$1" | tr abcdefghijklmnopqrstuvwxyz ABCDEFGHIJKLMNOPQRSTUVWXYZ; }
lo() { printf '%s' "$1" | tr ABCDEFGHIJKLMNOPQRSTUVWXYZ abcdefghijklmnopqrstuvwxyz; }
mode="$1"; p="$2"
case "$mode" in
  -m|-w)
    case "$p" in /[A-Za-z]|/[A-Za-z]/*) r="${p#/?}"; p="$(up "$(printf '%s' "$p" | cut -c2)"):${r:-/}" ;; esac
    if [ "$mode" = -w ]; then p="$(printf '%s' "$p" | tr / '\\')"; fi ;;
  -u)
    case "$p" in [A-Za-z]:*) r="$(printf '%s' "${p#?:}" | tr '\\' /)"; p="/$(lo "$(printf '%s' "$p" | cut -c1)")$r" ;; esac ;;
  *) echo "cygpath (test stub): unsupported option $mode" >&2; exit 2 ;;
esac
printf '%s\n' "$p"
'@
    $realGit = (Get-Command git -CommandType Application | Select-Object -First 1).Source
    if (-not $onWindows) { & chmod +x "$fw/bin/git" "$fw/bin/uname" "$fw/bin/cygpath" "$fw/oldgit/git" }
    $wcl = "$work/winforms.clone"
    tgit clone -q -- "$work/rel20" $wcl
    tgit -C $wcl -c advice.detachedHead=false checkout -q v0.20.0
    New-Project "$work/wp" '0.19.0' '' 'https://example.invalid/upstream.git'
    # Each runner under (simulated) Windows: git is the logging wrapper outside Windows (a script
    # PowerShell on Windows would not run).
    $envPs = @{ GIT_ALLOW_PROTOCOL = 'file' }; $envSh = @{ GIT_ALLOW_PROTOCOL = 'file' }
    if (-not $onWindows) {
        $common = @{ PATH = "$fw/bin:$($env:PATH)"; FW_LOG = "$fw/ls-remote.log"; REAL_GIT = $realGit; GIT_ALLOW_PROTOCOL = 'file' }
        $envPs = $common.Clone(); $envPs['OS'] = 'Windows_NT'
        $envSh = $common.Clone(); $envSh['LOCALAPPDATA'] = "$fw/lad"
    }
    function Get-Refusal([string]$o) { $l = @($o.Split([char]10) | Where-Object { $_ -cmatch '^sumela-migrate: refused' }); if ($l.Count -gt 0) { return $l[-1] }; return '' }
    function Test-Form([string]$label, [string]$origin, [string]$up, [string]$want, [string[]]$extra = @()) {
        tgit -C $wcl config remote.origin.url $origin
        Write-Text "$work/wp/.sumela/upstream.conf" "# upstream`n$up`n"
        $res = @{}
        foreach ($who in @('ps', 'sh')) {
            if ([IO.File]::Exists("$work/wp/.sumela/.upgrade/migrate.state")) { [IO.File]::Delete("$work/wp/.sumela/.upgrade/migrate.state") }
            if ([IO.File]::Exists("$fw/ls-remote.log")) { [IO.File]::Delete("$fw/ls-remote.log") }
            $migArgs = @('plan', '--source', $wcl, '--scope', 'repo') + $extra
            if ($who -ceq 'ps') { Invoke-Mig "$work/wp" $migArgs $envPs } else { Invoke-Mig "$work/wp" $migArgs $envSh -Runner $bashRunner }
            $res[$who] = [pscustomobject]@{ Rc = $script:rc; Refusal = (Get-Refusal $script:out); Asked = (Read-Text "$fw/ls-remote.log").Trim() }
        }
        $stage = 'the release clone comes from '; if ($want -ceq 'match') { $stage = 'cannot ask ' }
        if (($res['ps'].Rc -eq 1) -and ($res['ps'].Refusal.IndexOf($stage, $ord) -ge 0)) { Ok "${label}: $want" } else { Bad "${label}: $want (exit $($res['ps'].Rc): $($res['ps'].Refusal))" }
        Same "...the bash runner decides the same, in the same words" "$($res['ps'].Rc) $($res['ps'].Refusal)" "$($res['sh'].Rc) $($res['sh'].Refusal)"
        return $res
    }
    $r = Test-Form 'C:/x against /c/x' 'C:/sumela-nowhere/up' '/c/sumela-nowhere/up' 'match'
    if (-not $onWindows) { Same '...both hand git the native form' 'C:/sumela-nowhere/up C:/sumela-nowhere/up' "$($r['ps'].Asked) $($r['sh'].Asked)" }
    $null = Test-Form 'c:\x\ against file:///C:/x.git (any drive-letter case)' 'c:\sumela-nowhere\up\' 'file:///C:/sumela-nowhere/up.git' 'match'
    $null = Test-Form 'C:/x against file:///c/x' 'C:/sumela-nowhere/up' 'file:///c/sumela-nowhere/up' 'match'
    $null = Test-Form 'a case difference past the drive letter' 'C:/sumela-nowhere/UP' '/c/sumela-nowhere/up' 'refused'
    $null = Test-Form 'another drive' 'D:/sumela-nowhere/up' '/c/sumela-nowhere/up' 'refused'
    $null = Test-Form 'another directory' 'C:/sumela-nowhere/up-fork' '/c/sumela-nowhere/up' 'refused'
    $r = Test-Form '-TrustOrigin in the MSYS spelling of the native origin' 'C:/sumela-nowhere/fork' 'https://example.invalid/upstream.git' 'match' @('--trust-origin', '/c/sumela-nowhere/fork')
    if (-not $onWindows) { Same '...both hand git the native form' 'C:/sumela-nowhere/fork C:/sumela-nowhere/fork' "$($r['ps'].Asked) $($r['sh'].Asked)" }
    # Where git cannot run in the checkout, the twins say why in the same words.
    [void][IO.Directory]::CreateDirectory("$work/nogit/.sumela")
    Invoke-Mig "$work/nogit" @('status') @{ GIT_CEILING_DIRECTORIES = $work }; $nogitPs = $script:out; $rcPs = $script:rc
    Invoke-Mig "$work/nogit" @('status') @{ GIT_CEILING_DIRECTORIES = $work } -Runner $bashRunner
    Has 'a directory outside every git work tree is named as such' $nogitPs 'is not inside a git work tree, or git refuses the repository there (git''s message is above)'
    Same '...by both twins' "$rcPs $($nogitPs.Split([char]10)[-1])" "$($script:rc) $($script:out.Split([char]10)[-1])"
    if ($onWindows) { Skip 'a git older than 2.31 (a git stand-in on PATH is a shell script, which PowerShell on Windows does not run)' }
    else {
        $old = @{ PATH = "$fw/oldgit:$($env:PATH)"; REAL_GIT = $realGit }
        Invoke-Mig "$work/wp" @('status') $old; $oldPs = $script:out; $rcPs = $script:rc
        Invoke-Mig "$work/wp" @('status') $old -Runner $bashRunner
        Has 'a git older than 2.31 is named as such' $oldPs 'git 2.31 or later is required: git rev-parse --path-format=absolute printed ''--path-format=absolute'''
        Same '...by both twins' "$rcPs $($oldPs.Split([char]10)[-1])" "$($script:rc) $($script:out.Split([char]10)[-1])"
    }

    # --- R1-15 (v0.20.0-rc.2): an install stamped without the procedure, local sources, candidates ---
    function Set-Stamp([string]$proj, [string]$msg = 'an older SumelaOS updater: 0.20.0') {
        # An older updater's pass, committed: VERSION 0.20.0
        Write-Text "$proj/.sumela/VERSION" "0.20.0`n"
        tgit -C $proj commit -qam $msg
    }
    function Get-State([string]$proj) { return (Read-Text "$proj/.sumela/.upgrade/migrate.state") }
    function Test-PendingRepo([string]$label) {
        if (($script:out -cmatch 'pending_repo=([0-9]+) ') -and ([int]$Matches[1] -gt 0)) { Ok $label } else { Bad "$label ($($script:out))" }
    }
    function Invoke-UndoLines([string]$text) {
        # The git -C lines the B-G text prints, run one by one as PowerShell reads them
        $log = ''
        foreach ($l in $text.Split([char]10)) {
            if (-not $l.StartsWith('  git -C ', $ord)) { continue }
            $ErrorActionPreference = 'Continue'
            $null = Invoke-Expression ($l.Trim() + ' 2>&1')
            if ($LASTEXITCODE -ne 0) { $log += " [$l]" }
            $ErrorActionPreference = 'Stop'
        }
        return $log
    }
    # A git that logs each ls-remote and clone it is handed, "<command> <GIT_ALLOW_PROTOCOL> <url>",
    # then runs the real one: what the runner hands git, seen from git's side. It is a shell script,
    # which PowerShell on Windows does not run: there those checks are skipped, and git's own
    # refusal of an ext:: URL (t_git_receives_the_narrowed_protocol_list) shows the list instead.
    $pl = "$work/protolog"
    Write-Text "$pl/git" @'
#!/bin/sh
cmd=""; url=""; seen=""
for a in "$@"; do
  if [ "$seen" = url ]; then url="$a"; break; fi
  case "$a" in ls-remote|clone) [ -n "$cmd" ] || cmd="$a" ;; --) [ -z "$cmd" ] || seen=url ;; esac
done
[ -z "$cmd" ] || printf '%s %s %s\n' "$cmd" "${GIT_ALLOW_PROTOCOL-unset}" "$url" >> "$PROTO_LOG"
exec "$REAL_GIT" "$@"
'@
    if (-not $onWindows) { & chmod +x "$pl/git" }
    function Invoke-MigP([string]$proto, [string]$dir, [string[]]$migArgs) {
        # Invoke-Mig with that git first on PATH (outside Windows) and GIT_ALLOW_PROTOCOL = <proto>
        # ($null: unset); its log, of this call only, is $pl/log
        if ([IO.File]::Exists("$pl/log")) { [IO.File]::Delete("$pl/log") }
        $e = @{ GIT_ALLOW_PROTOCOL = $proto }
        if (-not $onWindows) { $e['PATH'] = "$pl" + [IO.Path]::PathSeparator + $env:PATH; $e['PROTO_LOG'] = "$pl/log"; $e['REAL_GIT'] = $realGit }
        Invoke-Mig $dir $migArgs $e
    }
    function Test-ProtoLog([string]$label, [string]$want) {
        if ($onWindows) { Skip "$label (the logging git is a shell script, which PowerShell on Windows does not run)" }
        else { Same $label $want (Read-Text "$pl/log").Trim() }
    }
    New-Release "$work/relst" '0.20.0' 'v0.20.0' $gen
    $relstSrc = Get-Src "$work/relst"

    Write-Host '== t_stamped_install_plans_from_the_version_before'
    New-Project "$work/st1" '0.19.0' '' "$work/relst"; Set-Stamp "$work/st1"
    $stamp1 = gitout -C "$work/st1" rev-parse HEAD
    Invoke-Mig "$work/st1" @('plan', '-Source', $relstSrc, '-Scope', 'repo')
    RcIs 'an install whose VERSION commit reached the release without the procedure plans (exit 0)' 0
    Has '...the state starts from the version before that commit' (Get-State "$work/st1") "from=0.19.0`n"
    Has '...naming the commit' $script:out ('came from commit ' + $stamp1.Substring(0, 12))
    Has '...and where the repo steps start' $script:out 'the repo steps run from v0.19.0'
    if ((Get-PendingIds).StartsWith('upgrade-01 ', $ord)) { Ok '...upgrade-01 comes first' } else { Bad "...upgrade-01 comes first ($(Get-PendingIds))" }
    Has '...and the version''s repo step is listed' (Get-PendingIds) '0.20.0-01'

    Write-Host '== t_stamped_walk_skips_whitespace_commits'
    New-Project "$work/st2" '0.19.0' '' "$work/relst"; Set-Stamp "$work/st2"
    [IO.File]::WriteAllText("$work/st2/.sumela/VERSION", "0.20.0`r`n", $utf8)
    tgit -c core.autocrlf=false -C "$work/st2" commit -qam 'renormalize VERSION (CRLF)'
    Invoke-Mig "$work/st2" @('plan', '-Source', $relstSrc, '-Scope', 'repo')
    RcIs 'a later commit that changed only VERSION''s line end: plan exits 0' 0
    Has '...and still starts from the version before the stamp' (Get-State "$work/st2") "from=0.19.0`n"

    Write-Host '== t_stamped_install_not_complete_until_merged'
    Invoke-Mig "$work/st1" @('status')
    Test-PendingRepo 'status counts the repo steps of the stamped install'
    Invoke-Mig "$work/st1" @('show', 'upgrade-01'); RcIs '...and upgrade-01 shows (the upgrade is not complete)' 0
    Write-Text "$work/st1/.sumela/migrations-applied/upgrade-03@0.20.0" "status: done`n"
    tgit -C "$work/st1" add -A; tgit -C "$work/st1" commit -qm 'Merge the upgrade (its ledgers)'
    Invoke-Mig "$work/st1" @('plan', '-Scope', 'repo')
    Has 'once the target''s ledger is committed in the main checkout, plan reports the upgrade complete' $script:out 'the upgrade to v0.20.0 is complete (the main checkout is at v0.20.0)'
    if (-not [IO.File]::Exists("$work/st1/.sumela/.upgrade/migrate.state")) { Ok '...and removes the state' } else { Bad '...and removes the state' }

    Write-Host '== t_upgraded_install_with_ledger_is_current'
    New-Project "$work/st3" '0.19.0' '' "$work/relst"
    Write-Text "$work/st3/.sumela/migrations-applied/upgrade-03@0.20.0" "status: done`n"
    tgit -C "$work/st3" add -A; Set-Stamp "$work/st3" 'chore(sumela): upgrade to v0.20.0'
    Invoke-Mig "$work/st3" @('plan', '-Source', $relstSrc, '-Scope', 'repo')
    Has 'an install upgraded by the procedure (its ledger committed) is already at the release' $script:out 'this install is already at v0.20.0'
    if (-not [IO.File]::Exists("$work/st3/.sumela/.upgrade/migrate.state")) { Ok '...and no state is written' } else { Bad '...and no state is written' }

    Write-Host '== t_fresh_install_at_release_is_current'
    New-Project "$work/st4" '0.20.0' '' "$work/relst"
    Invoke-Mig "$work/st4" @('plan', '-Source', $relstSrc, '-Scope', 'repo')
    Has 'a fresh install at the release (VERSION from the root commit) is already at it' $script:out 'this install is already at v0.20.0'
    if (-not [IO.File]::Exists("$work/st4/.sumela/.upgrade/migrate.state")) { Ok '...and no state is written' } else { Bad '...and no state is written' }

    Write-Host '== t_uncommitted_writes_warn_not_refuse'
    New-Project "$work/st5" '0.19.0' '' "$work/relst"; Write-Text "$work/st5/.sumela/VERSION" "0.20.0`n"
    Invoke-Mig "$work/st5" @('plan', '-Source', $relstSrc, '-Scope', 'repo')
    RcIs 'uncommitted SumelaOS writes in the main checkout: plan exits 0' 0
    Has '...the upgrade runs from what is committed' (Get-State "$work/st5") "from=0.19.0`n"
    Has '...the writes are named' $script:out 'uncommitted SumelaOS writes'
    Has '...with the stash command' $script:out 'stash push'
    Has '...on the user''s yes' $script:out 'on their yes'
    # The runner may run below the install root: its commands name that root.
    Has '...the status command names the install root' $script:out "git -C '$work/st5' status --short -- .sumela scripts docs/second-brain/template"
    Has '...and so does the stash' $script:out "git -C '$work/st5' stash push --include-untracked -m"
    Invoke-Mig "$work/st5" @('status')
    Test-PendingRepo 'status reads the committed VERSION: the repo steps are pending'
    if ([IO.File]::Exists("$work/st5/.sumela/.upgrade/migrate.state")) { [IO.File]::Delete("$work/st5/.sumela/.upgrade/migrate.state") }
    Push-Location -LiteralPath "$work/st5"
    try { Write-SumelaRecord -Version '0.20.0' -State complete -BaseVersion '0.19.0' -Record "$work/st5/.sumela/.last-update.json" -WarningAction SilentlyContinue } finally { Pop-Location }
    Invoke-Mig "$work/st5" @('plan', '-Source', $relstSrc, '-Scope', 'repo')
    Has 'an uncommitted v0.20 update the record vouches for: undo it with -UndoPlan' $script:out '-UndoPlan'
    Has '...from the install root' $script:out "undo it, from the install root '$work/st5', before"
    Lacks '...not with a stash' $script:out 'stash push'

    Write-Host '== t_stamped_base_gates_repo_steps'
    New-Project "$work/st6" '0.19.0' '' "$work/relst"
    $p = "$work/st6"; $wt = "$work/st6-upgrade"
    tgit -C $p checkout -q -b stamped
    Write-Text "$p/app.txt" "app changed by the same commit`n"; Set-Stamp $p
    $stamp6 = gitout -C $p rev-parse HEAD; tgit -C $p checkout -q main
    Invoke-Mig $p @('plan', '-Source', $relstSrc, '-Scope', 'repo')
    Has '(setup) the main checkout is at v0.19.0' (Get-State $p) "from=0.19.0`n"
    tgit -C $p worktree add -q --no-track -b sumela/upgrade-0.20.0 $wt stamped
    Invoke-Mig $p @('set', 'prefix=sumela/', 'base=stamped', "worktree=$wt"); $setOut = $script:out
    RcIs 'set worktree= on a base that holds the stamp exits 0' 0
    Has '...printing the revert of that commit' $setOut "revert --no-commit -X no-renames $stamp6"
    Has '...keeping the paths it changed outside SumelaOS' $setOut '--pathspec-from-file'
    Has '...on the user''s yes' $setOut 'on their yes'
    Has '...its commit kept under the repository''s commit-message rules' $setOut "   (if the repository's commit-message rules require another form, keep that form)"
    Lacks '...its subject without upgrade to v0.20.0, which upgrade-07''s verify reads' ([string]::Join("`n", @($setOut.Split([char]10) | Where-Object { $_.Contains(' commit -m ') }))) 'upgrade to v0.20.0'
    Lacks '...and no rule to keep that phrase' $setOut 'keep upgrade to v0.20.0 in the subject'
    Lacks '...not the merge-the-base warning' $setOut 'merge the base instead'
    Has '...and the upgrade still starts from v0.19.0' (Get-State $p) "from=0.19.0`n"
    Has '...and the commit the worktree started from (the stamp)' (Get-State $p) "start=$stamp6`n"
    Invoke-Mig $p @('record', 'upgrade-01', 'done'); RcIs 'upgrade-01 records (it is not gated)' 0
    Invoke-Mig $p @('show', 'upgrade-02')
    Has 'show names what upgrade-02 waits for' $script:out ("waiting for: the upgrade worktree's VERSION v0.20.0 came from commit " + $stamp6.Substring(0, 12))
    Has '...with the same revert line' $script:out "revert --no-commit -X no-renames $stamp6"
    foreach ($c in @(@('run', 'upgrade-02'), @('verify', 'upgrade-02'), @('record', 'upgrade-02', 'done'))) {
        Invoke-Mig $p $c
        RcIs "$([string]::Join(' ', $c)) refuses while the stamp is in the worktree (exit 1)" 1
        Has '...saying it cannot run yet' $script:out 'upgrade-02 cannot run yet'
    }
    Invoke-Mig $p @('plan', '-Scope', 'repo')
    Has 'plan notes the undo' $script:out '  note:  the upgrade worktree''s VERSION v0.20.0 came from commit'
    Same 'the printed lines run (revert, keep the outside paths, commit)' '' (Invoke-UndoLines $setOut)
    Same '...one commit, the undo, above the stamp' '1' (gitout -C $wt rev-list --count "$stamp6..HEAD")
    Same '...the worktree is at v0.19.0 again' '0.19.0' (Read-Text "$wt/.sumela/VERSION").Trim()
    Same '...and app.txt keeps the stamp commit''s change' 'app changed by the same commit' (Read-Text "$wt/app.txt").Trim()
    Invoke-Mig $p @('run', 'upgrade-02'); RcIs 'once the undo is committed, upgrade-02 runs' 0
    # The undo dropped again (a reset), ledgers of later steps left in the worktree: the stamp is
    # the one the worktree came with (it is in the recorded base), so its undo is what is printed.
    Invoke-Mig $p @('record', 'upgrade-02', 'done'); RcIs '(setup) upgrade-02 records' 0
    tgit -C $wt reset -q --hard $stamp6
    Invoke-Mig $p @('show', 'upgrade-03')
    Has 'a stamp from the base beside uncommitted ledgers of later steps: show still prints its undo' $script:out "revert --no-commit -X no-renames $stamp6"
    Lacks '...never a commit of those ledgers' $script:out 'git add -- .sumela/migrations-applied/'
    # A rollback is never gated: upgrade-01's abandons the upgrade, stamp or not.
    New-Project "$work/st6b" '0.19.0' '' "$work/relst"
    tgit -C "$work/st6b" checkout -q -b stamped; Set-Stamp "$work/st6b"; tgit -C "$work/st6b" checkout -q main
    Invoke-Mig "$work/st6b" @('plan', '-Source', $relstSrc, '-Scope', 'repo')
    tgit -C "$work/st6b" worktree add -q --no-track -b sumela/upgrade-0.20.0 "$work/st6b-wt" stamped
    Invoke-Mig "$work/st6b" @('set', 'prefix=sumela/', 'base=stamped', "worktree=$work/st6b-wt")
    Invoke-Mig "$work/st6b" @('rollback', 'upgrade-01', '-ConfirmedByUser')
    RcIs 'rollback upgrade-01 is not gated by the stamp' 0
    Lacks '...no cannot-run-yet' $script:out 'cannot run yet'
    if (-not [IO.Directory]::Exists("$work/st6b-wt")) { Ok '...and removes the worktree' } else { Bad '...and removes the worktree' }

    Write-Host '== t_stamp_undo_needs_the_release_clone'
    # The stamp commit also changed the project's own scripts/own.sh: only the release clone's file
    # list tells it from SumelaOS's scripts/. Without that list (the clone gone, or not a git
    # checkout) set prints no undo, and the gate stays closed; with the clone back the undo keeps
    # own.sh as it is.
    New-Release "$work/relsu" '0.20.0' 'v0.20.0' $gen
    $suSrc = Get-Src "$work/relsu"
    foreach ($v in @('gone', 'broken')) {
        $p = "$work/su-$v"; $wt = "$work/su-$v-wt"
        New-Project $p '0.19.0' '' "$work/relsu"
        Write-Text "$p/scripts/own.sh" "own v1`n"
        tgit -C $p add -A; tgit -C $p commit -qm 'the project''s own script'
        tgit -C $p checkout -q -b stamped
        Write-Text "$p/scripts/own.sh" "own v2, committed with the stamp`n"; Set-Stamp $p
        $stampU = gitout -C $p rev-parse HEAD; tgit -C $p checkout -q main
        Invoke-Mig $p @('plan', '-Source', $suSrc, '-Scope', 'repo')
        RcIs "($v) (setup) plan -Source exits 0" 0
        if ($v -eq 'gone') { Remove-Tree $suSrc }
        else { [IO.Directory]::Move($suSrc, "$suSrc.away"); [void][IO.Directory]::CreateDirectory($suSrc) }
        tgit -C $p worktree add -q --no-track -b sumela/upgrade-0.20.0 $wt stamped
        Invoke-Mig $p @('set', 'prefix=sumela/', 'base=stamped', "worktree=$wt"); $setOut = $script:out
        RcIs "($v) set worktree= still records the worktree (exit 0)" 0
        Has "($v) ...names the commit made outside the procedure" $setOut ('came from commit ' + $stampU.Substring(0, 12))
        Lacks "($v) ...but prints no revert" $setOut 'revert --no-commit'
        Lacks "($v) ...and no commit line" $setOut '  git -C '
        Has "($v) ...saying the release clone's file list is needed" $setOut 'only the release clone''s file list tells those from SumelaOS''s own'
        Has "($v) ...and what to run" $setOut 'Run plan (it clones the release again when it is missing'
        if (-not [IO.File]::Exists("$p/.sumela/.upgrade/unstamp-keep.txt")) { Ok "($v) ...no keep list is written" } else { Bad "($v) ...no keep list is written" }
        Same "($v) ...nothing to run: scripts/own.sh keeps the stamp commit's change" 'own v2, committed with the stamp' (Read-Text "$wt/scripts/own.sh").Trim()
        if ($v -eq 'gone') {
            # What the text says to run: plan clones the release again, and its note prints the undo.
            Invoke-Mig $p @('plan', '-Scope', 'repo')
            RcIs "($v) plan exits 0" 0
            Has "($v) ...cloning the release again" $script:out 'is missing: cloning'
            Has "($v) ...its note prints the revert" $script:out "revert --no-commit -X no-renames $stampU"
        } else {
            Remove-Tree $suSrc; [IO.Directory]::Move("$suSrc.away", $suSrc)
        }
        Invoke-Mig $p @('record', 'upgrade-01', 'done'); RcIs "($v) upgrade-01 records (it is not gated)" 0
        Invoke-Mig $p @('record', 'upgrade-02', 'done')
        RcIs "($v) the gate stays closed until the undo is committed (exit 1)" 1
        Has "($v) ...saying it cannot run yet" $script:out 'upgrade-02 cannot run yet'
        Invoke-Mig $p @('show', 'upgrade-02')
        RcIs "($v) with the release clone, show upgrade-02 exits 0" 0
        Has "($v) ...and prints the revert" $script:out "revert --no-commit -X no-renames $stampU"
        Has "($v) ...keeping the paths outside SumelaOS" $script:out '--pathspec-from-file'
        Has "($v) ...the project's scripts/own.sh among them" ((Read-Text "$p/.sumela/.upgrade/unstamp-keep.txt").Replace([string][char]0, "`n")) 'scripts/own.sh'
        Same "($v) the printed lines run" '' (Invoke-UndoLines $script:out)
        Same "($v) ...the worktree is at v0.19.0 again" '0.19.0' (Read-Text "$wt/.sumela/VERSION").Trim()
        Same "($v) ...and scripts/own.sh keeps the stamp commit's change" 'own v2, committed with the stamp' (Read-Text "$wt/scripts/own.sh").Trim()
    }

    Write-Host '== t_stamp_undo_keeps_paths_literally'
    # A project path holding [ (and, where a file name may, *) is restored as that path only: as a
    # pathspec it would also match the SumelaOS file the same commit overwrote, which the undo reverts.
    New-Release "$work/relsl" '0.20.0' '-' $gen
    Write-Text "$work/relsl/scripts/update.sh" "upstream update`n"; Write-Text "$work/relsl/scripts/status.sh" "upstream status`n"
    Write-Text "$work/relsl/.sumela/sumela-prompt.md" "upstream prompt`n"
    tgit -C "$work/relsl" add -A; tgit -C "$work/relsl" commit -qm 'release 0.20.0: its scripts and prompt'
    tgit -C "$work/relsl" tag -a -m 'release v0.20.0' v0.20.0
    $slSrc = Get-Src "$work/relsl"
    $p = "$work/sl"; $wt = "$work/sl-wt"
    New-Project $p '0.19.0' '' "$work/relsl"
    Write-Text "$p/scripts/update.sh" "fork update`n"; Write-Text "$p/scripts/[u]pdate.sh" "project bracket v1`n"
    if (-not $onWindows) { Write-Text "$p/scripts/status.sh" "fork status`n"; Write-Text "$p/scripts/s*.sh" "project star v1`n" }
    tgit -C $p add -A; tgit -C $p commit -qm 'forks, and the project''s own scripts'
    tgit -C $p checkout -q -b stamped
    Write-Text "$p/scripts/update.sh" "upstream update`n"; Write-Text "$p/scripts/[u]pdate.sh" "project bracket v2`n"
    if (-not $onWindows) { Write-Text "$p/scripts/status.sh" "upstream status`n"; Write-Text "$p/scripts/s*.sh" "project star v2`n" }
    Set-Stamp $p; tgit -C $p checkout -q main
    Invoke-Mig $p @('plan', '-Source', $slSrc, '-Scope', 'repo'); RcIs '(setup) plan -Source exits 0' 0
    tgit -C $p worktree add -q --no-track -b sumela/upgrade-0.20.0 $wt stamped
    Invoke-Mig $p @('set', 'prefix=sumela/', 'base=stamped', "worktree=$wt"); $setOut = $script:out
    Has 'the undo restores the kept paths as literal pathspecs' $setOut '--literal-pathspecs checkout --no-overlay HEAD --pathspec-from-file='
    Has '...the bracketed project path among them' ((Read-Text "$p/.sumela/.upgrade/unstamp-keep.txt").Replace([string][char]0, "`n")) 'scripts/[u]pdate.sh'
    Same 'the printed lines run' '' (Invoke-UndoLines $setOut)
    Same '...the fork that commit overwrote is back (the pathspec [u]pdate.sh would have kept upstream''s)' 'fork update' (Read-Text "$wt/scripts/update.sh").Trim()
    Same '...and the project''s scripts/[u]pdate.sh keeps that commit''s change' 'project bracket v2' (Read-Text "$wt/scripts/[u]pdate.sh").Trim()
    if ($onWindows) { Skip 'a project path holding * (a Windows file name cannot)' }
    else {
        Same '...the fork the pathspec s*.sh would have matched is back too' 'fork status' (Read-Text "$wt/scripts/status.sh").Trim()
        Same '...and the project''s scripts/s*.sh keeps that commit''s change' 'project star v2' (Read-Text "$wt/scripts/s*.sh").Trim()
    }

    Write-Host '== t_stamp_undo_reverts_mirrors_with_the_prompt'
    # An IDE mirror (.sumela/mirrors.conf) that the stamp commit changed only within its marked block
    # goes back with the forked prompt it mirrors, so the worktree's pre-commit (a stand-in for
    # SumelaOS's drift check) takes the undo commit. A mirror whose change reaches past its block
    # keeps that change (it is the project's too), and the text says what to do if the hook refuses.
    function Get-MirrorDoc([string]$top, [string]$block) { return "$top`n<!-- SUMELA-MIRROR:BEGIN -->`n$block`n<!-- SUMELA-MIRROR:END -->`nwrapper bottom`n" }
    Write-Text "$work/mirror-hooks/pre-commit" @'
#!/bin/sh
# refuses while MIRROR.md's marked block is not .sumela/sumela-prompt.md (the drift check)
blk="$(awk '/SUMELA-MIRROR:END/ { p = 0 } p { print } /SUMELA-MIRROR:BEGIN/ { p = 1 }' MIRROR.md)"
[ "$blk" = "$(cat .sumela/sumela-prompt.md)" ] && exit 0
echo "sumela: IDE mirror(s) drifted from sumela-prompt.md" >&2
exit 1
'@
    if (-not $onWindows) { & chmod +x "$work/mirror-hooks/pre-commit" }
    # Outside the block every byte counts, each side on its own: a project line moved across the
    # block (moved), a CR added to a line (cr) or a blank line added at the end (trail), with the
    # block synced by the same commit, is the project's change too. Those mirrors are stored as they
    # are (-text), so every platform keeps their bytes.
    $mirB = '<!-- SUMELA-MIRROR:BEGIN -->'; $mirE = '<!-- SUMELA-MIRROR:END -->'
    foreach ($v in @('block', 'wrapper', 'moved', 'cr', 'trail')) {
        $p = "$work/mi-$v"; $wt = "$work/mi-$v-wt"
        New-Project $p '0.19.0' '' "$work/relsl"
        Write-Text "$p/.sumela/sumela-prompt.md" "fork prompt`n"
        Write-Text "$p/.sumela/mirrors.conf" "# IDE mirrors`n./MIRROR.md   # the IDE entry point`n"
        Write-Text "$p/MIRROR.md" (Get-MirrorDoc 'wrapper top' 'fork prompt')
        if (($v -ceq 'moved') -or ($v -ceq 'cr') -or ($v -ceq 'trail')) { [IO.File]::AppendAllText("$p/.gitattributes", "MIRROR.md -text`n", $utf8) }
        tgit -C $p add -A; tgit -C $p commit -qm 'a forked prompt, and its mirror'
        tgit -C $p checkout -q -b stamped
        Write-Text "$p/.sumela/sumela-prompt.md" "upstream prompt`n"; Write-Text "$p/app.txt" "app changed by the same commit`n"
        $stampDoc = ''
        if ($v -ceq 'block') { Write-Text "$p/MIRROR.md" (Get-MirrorDoc 'wrapper top' 'upstream prompt') }
        elseif ($v -ceq 'wrapper') { Write-Text "$p/MIRROR.md" (Get-MirrorDoc 'wrapper top, changed with the stamp' 'upstream prompt') }
        else {
            if ($v -ceq 'moved') { $stampDoc = "wrapper top`nwrapper bottom`n$mirB`nupstream prompt`n$mirE`n" }
            elseif ($v -ceq 'cr') { $stampDoc = "wrapper top`r`n$mirB`nupstream prompt`n$mirE`nwrapper bottom`n" }
            else { $stampDoc = (Get-MirrorDoc 'wrapper top' 'upstream prompt') + "`n" }
            # Written as they are: Write-Text would turn the CRLF into LF.
            [IO.File]::WriteAllText("$p/MIRROR.md", $stampDoc, $utf8)
        }
        Set-Stamp $p; tgit -C $p checkout -q main
        Invoke-Mig $p @('plan', '-Source', $slSrc, '-Scope', 'repo'); RcIs "($v) (setup) plan -Source exits 0" 0
        tgit -C $p worktree add -q --no-track -b sumela/upgrade-0.20.0 $wt stamped
        Invoke-Mig $p @('set', 'prefix=sumela/', 'base=stamped', "worktree=$wt"); $setOut = $script:out
        $keep = (Read-Text "$p/.sumela/.upgrade/unstamp-keep.txt").Replace([string][char]0, "`n")
        Has "($v) app.txt is kept" $keep 'app.txt'
        if ($v -eq 'block') {
            Lacks '(block) the mirror that commit changed only within its block is not kept' $keep 'MIRROR.md'
            Lacks '(block) ...and no drift advice is needed' $setOut 'The IDE mirror(s)'
            tgit -C $p config core.hooksPath "$work/mirror-hooks"
            Same '(block) the printed lines run, the worktree''s drift check passing' '' (Invoke-UndoLines $setOut)
            tgit -C $p config --unset core.hooksPath
            Same '(block) ...the mirror is back with the forked prompt' (Get-MirrorDoc 'wrapper top' 'fork prompt') (Read-Text "$wt/MIRROR.md").Replace("`r", '')
            Same '(block) ...the prompt is the fork' 'fork prompt' (Read-Text "$wt/.sumela/sumela-prompt.md").Trim()
            Same '(block) ...and app.txt keeps that commit''s change' 'app changed by the same commit' (Read-Text "$wt/app.txt").Trim()
        } else {
            Has "($v) the mirror whose change reaches past its block is kept" $keep 'MIRROR.md'
            Has "($v) ...and the text says what to do if the drift check refuses" $setOut 'The IDE mirror(s) MIRROR.md keep that commit''s change, which reaches past their marked block: if the commit is refused'
            Same "($v) the printed lines run" '' (Invoke-UndoLines $setOut)
            if ($v -ceq 'wrapper') {
                Same '(wrapper) ...the mirror keeps that commit''s change' (Get-MirrorDoc 'wrapper top, changed with the stamp' 'upstream prompt') (Read-Text "$wt/MIRROR.md").Replace("`r", '')
            } else {
                Same "($v) ...the mirror keeps that commit's change, byte for byte" $stampDoc (Read-Text "$wt/MIRROR.md")
            }
        }
    }

    Write-Host '== t_stamp_only_in_main_needs_no_undo'
    New-Project "$work/st7" '0.19.0' '' "$work/relst"
    tgit -C "$work/st7" branch base-0.19; Set-Stamp "$work/st7"
    Invoke-Mig "$work/st7" @('plan', '-Source', $relstSrc, '-Scope', 'repo')
    Has '(setup) the stamped main checkout plans from v0.19.0' (Get-State "$work/st7") "from=0.19.0`n"
    tgit -C "$work/st7" worktree add -q --no-track -b sumela/upgrade-0.20.0 "$work/st7-wt" base-0.19
    Invoke-Mig "$work/st7" @('set', 'prefix=sumela/', 'base=base-0.19', "worktree=$work/st7-wt")
    Lacks 'a worktree from a base without the stamp: set prints no revert' $script:out 'revert'
    Invoke-Mig "$work/st7" @('record', 'upgrade-01', 'done')
    Invoke-Mig "$work/st7" @('run', 'upgrade-02'); RcIs '...and upgrade-02 is not gated' 0

    Write-Host '== t_stamp_by_a_merge_commit'
    New-Project "$work/st8" '0.19.0' '' "$work/relst"
    tgit -C "$work/st8" checkout -q -b side; Write-Text "$work/st8/side.txt" "side`n"
    tgit -C "$work/st8" add -A; tgit -C "$work/st8" commit -qm side; tgit -C "$work/st8" checkout -q main
    tgit -C "$work/st8" merge -q --no-ff --no-commit side; Write-Text "$work/st8/.sumela/VERSION" "0.20.0`n"
    tgit -C "$work/st8" add .sumela/VERSION; tgit -C "$work/st8" commit -qm 'Merge side, with an older updater''s VERSION'
    $merge8 = gitout -C "$work/st8" rev-parse HEAD
    Invoke-Mig "$work/st8" @('plan', '-Source', $relstSrc, '-Scope', 'repo')
    Has 'a merge commit that set VERSION is found' $script:out ('came from commit ' + $merge8.Substring(0, 12))
    tgit -C "$work/st8" worktree add -q --no-track -b sumela/upgrade-0.20.0 "$work/st8-wt" main
    Invoke-Mig "$work/st8" @('set', 'prefix=sumela/', 'base=main', "worktree=$work/st8-wt")
    Has '...and undone against its first parent' $script:out "revert -m 1 --no-commit -X no-renames $merge8"

    Write-Host '== t_set_worktree_on_a_newer_base_still_warns'
    New-Project "$work/st9" '0.19.0' '' "$work/relst"
    Invoke-Mig "$work/st9" @('plan', '-Source', $relstSrc, '-Scope', 'repo')
    tgit -C "$work/st9" checkout -q -b newer; Write-Text "$work/st9/.sumela/VERSION" "0.20.1`n"
    tgit -C "$work/st9" commit -qam '0.20.1'; tgit -C "$work/st9" checkout -q main
    tgit -C "$work/st9" worktree add -q --no-track -b sumela/upgrade-0.20.0 "$work/st9-wt" newer
    Invoke-Mig "$work/st9" @('set', 'prefix=sumela/', 'base=newer', "worktree=$work/st9-wt")
    Has 'a worktree above the target still says merge the base instead' $script:out 'merge the base instead'
    Lacks '...and prints no revert' $script:out 'revert'

    Write-Host '== t_upgrade_commit_without_ledgers_is_not_undone'
    # upgrade-07's commit made without its git add -- .sumela/migrations-applied/: the ledgers sit
    # uncommitted in the worktree. That VERSION commit is the procedure's own, not in the base: the
    # gate names the missing git add instead of an undo, and once the ledgers are committed
    # upgrade-07 verifies.
    New-Project "$work/st10" '0.19.0' '' "$work/relst"
    $p = "$work/st10"; $wt = "$work/st10-upgrade"
    Invoke-Mig $p @('plan', '-Source', $relstSrc, '-Scope', 'repo')
    $ids = @((Get-PendingIds).Split(' ') | Where-Object { $_ -cne 'upgrade-07' })
    $script:stepLog = ''
    Invoke-Steps $p $wt '0.20.0' $ids
    Same '(setup) every step before upgrade-07 went through' '' $script:stepLog
    tgit -C $wt add -A; tgit -C $wt reset -q -- .sumela/migrations-applied; tgit -C $wt commit -qm 'chore(sumela): upgrade to v0.20.0'
    $upg10 = gitout -C $wt rev-parse HEAD
    Invoke-Mig $p @('verify', 'upgrade-07'); $vOut = $script:out
    RcIs 'verify upgrade-07 of the upgrade commit without its ledgers is refused (exit 1)' 1
    Has '...naming it this procedure''s upgrade commit' $vOut ('came from commit ' + $upg10.Substring(0, 12) + ', which holds no ledger of this upgrade')
    Has '...and the git add it left out' $vOut 'git add -- .sumela/migrations-applied/'
    Lacks '...never an undo of it' $vOut 'revert'
    Has '...its commit kept under the repository''s commit-message rules' $vOut "   (if the repository's commit-message rules require another form, keep that form and keep upgrade to v0.20.0 in the subject)"
    Has '...every step before upgrade-07 recorded: push it as upgrade-07 says' $vOut 'Then push it as upgrade-07 says, and verify upgrade-07 again.'
    Invoke-Mig $p @('show', 'upgrade-07')
    Has 'show upgrade-07 says what it waits for' $script:out ("waiting for: the upgrade worktree's VERSION v0.20.0 came from commit " + $upg10.Substring(0, 12) + ', which holds no ledger')
    tgit -C $p reflog expire --expire=now refs/heads/sumela/upgrade-0.20.0
    Invoke-Mig $p @('verify', 'upgrade-07')
    Has 'the branch''s reflog gone, the base without that commit: still the ledgers commit' $script:out 'git add -- .sumela/migrations-applied/'
    Lacks '...never an undo' $script:out 'revert'
    Same 'the printed lines run (git add, commit)' '' (Invoke-UndoLines $vOut)
    Same '...the ledgers are committed' '' (gitout -C $wt status --porcelain -- .sumela/migrations-applied)
    Invoke-Mig $p @('verify', 'upgrade-07'); RcIs '...then upgrade-07 verifies' 0
    Invoke-Mig $p @('record', 'upgrade-07', 'done'); RcIs '...and records' 0

    Write-Host '== t_upgrade_commit_merged_into_the_base_is_not_undone'
    # upgrade-07 pushes and opens the pull request before it verifies: that pull request, its commit
    # without the ledgers, is merged into the base and fetched first. The commit is in the base now,
    # but not in the commit the worktree started from (start, which set worktree= recorded): still
    # the ledgers commit, never an undo. Recording the same worktree again keeps that start; a state
    # without one says the base decided.
    New-Project "$work/st11" '0.19.0' '' "$work/relst"
    $p = "$work/st11"; $wt = "$work/st11-upgrade"
    Invoke-Mig $p @('plan', '-Source', $relstSrc, '-Scope', 'repo')
    $ids = @((Get-PendingIds).Split(' ') | Where-Object { $_ -cne 'upgrade-07' })
    $script:stepLog = ''
    Invoke-Steps $p $wt '0.20.0' $ids
    Same '(setup) every step before upgrade-07 went through' '' $script:stepLog
    $start11 = gitout -C $p rev-parse main
    Has 'set worktree= recorded the commit the worktree started from' (Get-State $p) "start=$start11`n"
    tgit -C $wt add -A; tgit -C $wt reset -q -- .sumela/migrations-applied; tgit -C $wt commit -qm 'chore(sumela): upgrade to v0.20.0'
    $upg11 = gitout -C $wt rev-parse HEAD
    tgit -C $p merge -q --no-ff -m 'Merge the upgrade pull request' sumela/upgrade-0.20.0
    tgit -C $p merge-base --is-ancestor $upg11 main
    Invoke-Mig $p @('verify', 'upgrade-07'); $vOut = $script:out
    RcIs 'the base holds the worktree''s commit without its ledgers: verify upgrade-07 is refused (exit 1)' 1
    Has '...naming the commit the worktree made' $vOut ('came from commit ' + $upg11.Substring(0, 12) + ', which holds no ledger of this upgrade')
    Has '...and the ledgers to commit' $vOut 'git add -- .sumela/migrations-applied/'
    Lacks '...never an undo of the merged commit' $vOut 'revert'
    Invoke-Mig $p @('show', 'upgrade-07')
    Has 'show upgrade-07 prints the ledgers commit' $script:out ("waiting for: the upgrade worktree's VERSION v0.20.0 came from commit " + $upg11.Substring(0, 12) + ', which holds no ledger')
    Lacks '...never an undo' $script:out 'revert'
    Invoke-Mig $p @('set', "worktree=$wt")
    RcIs 'the same worktree recorded again: set exits 0' 0
    Has '...keeping the commit it started from' (Get-State $p) "start=$start11`n"
    Invoke-Mig $p @('verify', 'upgrade-07')
    Lacks '...so verify upgrade-07 still prints no undo' $script:out 'revert'
    Has '...but the ledgers commit' $script:out 'git add -- .sumela/migrations-applied/'
    $stateFile11 = "$p/.sumela/.upgrade/migrate.state"; $saved11 = Read-Text $stateFile11
    Write-Text $stateFile11 ([regex]::Replace($saved11, '(?m)^start=.*\n', ''))
    Invoke-Mig $p @('verify', 'upgrade-07')
    Has 'a state without the start commit: the base decides, and the text says so' $script:out 'Only the base told that commit from one the upgrade worktree made (the state was recorded before v0.20.0-rc.2 and has no start commit)'
    Has '...naming the ledgers to commit instead of the undo it prints' $script:out 'commit the ledgers the worktree holds uncommitted instead'
    Lacks '...without sending the agent to set worktree= (which records no start for the same worktree)' $script:out 'which set worktree= records'
    Write-Text $stateFile11 $saved11
    tgit -C $p reflog expire --expire=now refs/heads/sumela/upgrade-0.20.0
    Invoke-Mig $p @('verify', 'upgrade-07')
    Has 'the branch''s reflog gone, the base holding that commit: its undo' $script:out "revert --no-commit -X no-renames $upg11"
    Has '...with the other reading, the ledgers commit' $script:out "the branch's reflog shows no commit of it made there"
    Same 'the printed lines run (git add, commit)' '' (Invoke-UndoLines $vOut)
    Invoke-Mig $p @('verify', 'upgrade-07'); RcIs '...then upgrade-07 verifies' 0

    Write-Host '== t_mid_procedure_commit_without_ledgers'
    # A commit the upgrade worktree made after upgrade-03, without its ledgers: upgrade-04 waits for
    # the ledgers commit, and the text does not send the agent to push (upgrade-07 is not reached).
    New-Project "$work/st12" '0.19.0' '' "$work/relst"
    $p = "$work/st12"; $wt = "$work/st12-upgrade"
    Invoke-Mig $p @('plan', '-Source', $relstSrc, '-Scope', 'repo')
    $script:stepLog = ''
    Invoke-Steps $p $wt '0.20.0' @('upgrade-01', 'upgrade-02', 'upgrade-03')
    Same '(setup) upgrade-01 to upgrade-03 went through' '' $script:stepLog
    tgit -C $wt add -A; tgit -C $wt reset -q -- .sumela/migrations-applied; tgit -C $wt commit -qm 'work in progress'
    $mid12 = gitout -C $wt rev-parse HEAD
    Invoke-Mig $p @('run', 'upgrade-04'); $rOut = $script:out
    RcIs 'a mid-procedure commit without its ledgers: run upgrade-04 waits (exit 1)' 1
    Has '...saying it cannot run yet' $rOut 'upgrade-04 cannot run yet'
    Has '...naming the commit the worktree made' $rOut ('came from commit ' + $mid12.Substring(0, 12) + ', which holds no ledger of this upgrade')
    Has '...and the ledgers to commit' $rOut 'git add -- .sumela/migrations-applied/'
    Lacks '...never an undo' $rOut 'revert'
    Lacks '...and no push: upgrade-07 is not reached' $rOut 'push it as upgrade-07 says'
    Has '...but the step that waited, then the next ones' $rOut 'Then run the step that waited for it again, and go on with the steps.'
    Invoke-Mig $p @('show', 'upgrade-04')
    Lacks 'show upgrade-04 sends no one to push either' $script:out 'push it as upgrade-07 says'
    Same 'the printed lines run (git add, commit)' '' (Invoke-UndoLines $rOut)
    Invoke-Mig $p @('run', 'upgrade-04'); RcIs '...then upgrade-04 runs' 0

    Write-Host '== t_base_stamp_merged_after_start_gets_the_undo'
    # After upgrade-02 is recorded (its ledger uncommitted), a teammate's older updater stamps the
    # base, and the upgrade branch merges the base: by a fast-forward (the branch has no commit of
    # its own) and by a merge commit. That stamp is outside start too, but the branch's reflog shows
    # no commit of it made there and the base holds it: the undo, with the ledgers commit as the
    # other reading, never "Never undo it".
    foreach ($v in @('ff', 'noff')) {
        New-Project "$work/st13-$v" '0.19.0' '' "$work/relst"
        $p = "$work/st13-$v"; $wt = "$work/st13-$v-upgrade"
        Invoke-Mig $p @('plan', '-Source', $relstSrc, '-Scope', 'repo')
        $script:stepLog = ''
        Invoke-Steps $p $wt '0.20.0' @('upgrade-01', 'upgrade-02')
        Same "($v) (setup) upgrade-01 and upgrade-02 went through" '' $script:stepLog
        Write-Text "$p/app.txt" "overwritten by the older updater`n"
        Set-Stamp $p "a teammate's older SumelaOS updater: 0.20.0"
        $x13 = gitout -C $p rev-parse HEAD
        if ($v -ceq 'ff') { tgit -C $wt merge -q --ff-only main } else { tgit -C $wt merge -q --no-ff --no-edit main }
        Invoke-Mig $p @('show', 'upgrade-03'); $sOut = $script:out
        Has "($v) the base's stamp merged into the upgrade branch after start: show upgrade-03 prints its undo" $sOut "revert --no-commit -X no-renames $x13"
        Lacks "($v) ...never 'this procedure's own'" $sOut 'Never undo it'
        Has "($v) ...saying how it came in" $sOut "the branch's reflog shows no commit of it made there"
        Has "($v) ...naming the other reading, upgrade-03 not recorded yet: record it, if the worktree made that commit after the apply ran" $sOut 'record upgrade-03 done (its verify and record go through; only the apply that ran passes that verify), and this note then names the ledgers commit as the other reading'
        Invoke-Mig $p @('run', 'upgrade-03')
        RcIs "($v) run upgrade-03 waits for that undo (exit 1)" 1
        Lacks "($v) ...never 'this procedure's own' there either" $script:out 'Never undo it'
        Same "($v) the printed lines run (revert, commit)" '' (Invoke-UndoLines $sOut)
        Invoke-Mig $p @('run', 'upgrade-03'); RcIs "($v) ...then upgrade-03 runs" 0
    }

    Write-Host '== t_stamp_merged_from_another_ref_gets_the_undo'
    # The state records base=main. A teammate's older updater pushes its stamp to origin/main, and
    # the upgrade worktree fetches and merges origin/main: by a fast-forward and by a merge commit.
    # main does not hold that stamp, but the branch's reflog reaches back to start (its "branch:
    # Created from") and shows no commit of it made there: the undo, with the ledgers commit as the
    # other reading, never "Never undo it", whatever the base holds.
    foreach ($v in @('ff', 'noff')) {
        New-Project "$work/st17-$v" '0.19.0' '' "$work/relst"
        $p = "$work/st17-$v"; $wt = "$work/st17-$v-upgrade"; $mate = "$work/st17-$v-mate"; $origin17 = "$work/st17-$v-origin.git"
        tgit init -q --bare $origin17
        tgit -C $p remote add origin $origin17
        tgit -C $p push -q origin main
        Invoke-Mig $p @('plan', '-Source', $relstSrc, '-Scope', 'repo')
        $script:stepLog = ''
        Invoke-Steps $p $wt '0.20.0' @('upgrade-01', 'upgrade-02')
        Same "($v) (setup) upgrade-01 and upgrade-02 went through" '' $script:stepLog
        Has "($v) (setup) the state records base=main" (Get-State $p) 'base=main'
        tgit clone -q $origin17 $mate
        Write-Text "$mate/app.txt" "overwritten by the older updater`n"
        Set-Stamp $mate "a teammate's older SumelaOS updater: 0.20.0"
        $x17 = gitout -C $mate rev-parse HEAD
        tgit -C $mate push -q origin main
        tgit -C $wt fetch -q origin
        if ($v -ceq 'ff') { tgit -C $wt merge -q --ff-only origin/main } else { tgit -C $wt merge -q --no-ff --no-edit origin/main }
        $ErrorActionPreference = 'Continue'
        $null = & git -C $p merge-base --is-ancestor $x17 main 2>&1; $anc17 = $LASTEXITCODE
        $ErrorActionPreference = 'Stop'
        Same "($v) (setup) main, the recorded base, does not hold the stamp" 1 $anc17
        Invoke-Mig $p @('show', 'upgrade-03'); $sOut = $script:out
        Has "($v) the stamp merged from origin/main after start: show upgrade-03 prints its undo" $sOut "revert --no-commit -X no-renames $x17"
        Lacks "($v) ...never 'this procedure's own'" $sOut 'Never undo it'
        Has "($v) ...saying how it came in" $sOut "the branch's reflog shows no commit of it made there"
        Has "($v) ...naming the other reading, upgrade-03 not recorded yet: record it, if the worktree made that commit after the apply ran" $sOut 'record upgrade-03 done (its verify and record go through; only the apply that ran passes that verify), and this note then names the ledgers commit as the other reading'
        Invoke-Mig $p @('run', 'upgrade-03')
        RcIs "($v) run upgrade-03 waits for that undo (exit 1)" 1
        Lacks "($v) ...never 'this procedure's own' there either" $script:out 'Never undo it'
        Same "($v) the printed lines run (revert, commit)" '' (Invoke-UndoLines $sOut)
        Invoke-Mig $p @('run', 'upgrade-03'); RcIs "($v) ...then upgrade-03 runs" 0
    }

    Write-Host '== t_truncated_reflog_falls_back_to_the_base'
    # A commit the upgrade worktree made without its ledgers, then a later commit there; the
    # branch's reflog loses its older entries (git reflog delete), so it no longer reaches back to
    # start nor lists the VERSION commit. Only then does the base decide: main lacks that commit, so
    # it stays the worktree's own (the ledgers commit, never an undo).
    New-Project "$work/st19" '0.19.0' '' "$work/relst"
    $p = "$work/st19"; $wt = "$work/st19-upgrade"
    Invoke-Mig $p @('plan', '-Source', $relstSrc, '-Scope', 'repo')
    $script:stepLog = ''
    Invoke-Steps $p $wt '0.20.0' @('upgrade-01', 'upgrade-02', 'upgrade-03')
    Same '(setup) upgrade-01 to upgrade-03 went through' '' $script:stepLog
    tgit -C $wt add -A; tgit -C $wt reset -q -- .sumela/migrations-applied; tgit -C $wt commit -qm 'work in progress'
    $mid19 = gitout -C $wt rev-parse HEAD
    Write-Text "$wt/more.txt" "more`n"
    tgit -C $wt add -- more.txt; tgit -C $wt commit -qm 'more work'
    tgit -C $wt reflog delete 'refs/heads/sumela/upgrade-0.20.0@{1}'
    tgit -C $wt reflog delete 'refs/heads/sumela/upgrade-0.20.0@{1}'
    Same '(setup) the branch''s reflog now holds only the later commit' 'commit: more work' (gitout -C $wt log -g '--format=%gs' 'refs/heads/sumela/upgrade-0.20.0' --)
    Invoke-Mig $p @('run', 'upgrade-04'); $rOut = $script:out
    RcIs 'a reflog that no longer reaches back to start, main without the commit: run upgrade-04 waits (exit 1)' 1
    Has '...for the ledgers commit: the base decided the commit is the worktree''s own' $rOut ('came from commit ' + $mid19.Substring(0, 12) + ', which holds no ledger of this upgrade')
    Lacks '...never an undo' $rOut 'revert'

    Write-Host '== t_declined_step_keeps_the_push_line'
    # upgrade-05 recorded declined (upgrade.md: python3 missing), then upgrade-07's commit made
    # without its ledgers: upgrade-07 requires only upgrade-06, so a declined step stops neither its
    # commit nor its push, and the text still says to push.
    New-Project "$work/st14" '0.19.0' '' "$work/relst"
    $p = "$work/st14"; $wt = "$work/st14-upgrade"
    Invoke-Mig $p @('plan', '-Source', $relstSrc, '-Scope', 'repo')
    $ids = @((Get-PendingIds).Split(' ') | Where-Object { ($_ -cne 'upgrade-05') -and ($_ -cne 'upgrade-07') })
    $script:stepLog = ''
    Invoke-Steps $p $wt '0.20.0' $ids
    Same '(setup) every step but upgrade-05 and upgrade-07 went through' '' $script:stepLog
    Invoke-Mig $p @('record', 'upgrade-05', 'declined'); RcIs '(setup) upgrade-05 recorded declined' 0
    tgit -C $wt add -A; tgit -C $wt reset -q -- .sumela/migrations-applied; tgit -C $wt commit -qm 'chore(sumela): upgrade to v0.20.0'
    $upg14 = gitout -C $wt rev-parse HEAD
    Invoke-Mig $p @('verify', 'upgrade-07'); $vOut = $script:out
    RcIs 'upgrade-05 declined, upgrade-07''s commit without its ledgers: verify upgrade-07 is refused (exit 1)' 1
    Has '...naming the commit the worktree made' $vOut ('came from commit ' + $upg14.Substring(0, 12) + ', which holds no ledger of this upgrade')
    Has '...and the push: a declined step does not stop upgrade-07''s' $vOut 'Then push it as upgrade-07 says, and verify upgrade-07 again.'
    Lacks '...not the text for a step that waited' $vOut 'Then run the step that waited for it again'
    Same 'the printed lines run (git add, commit)' '' (Invoke-UndoLines $vOut)
    Invoke-Mig $p @('verify', 'upgrade-07'); RcIs '...then upgrade-07 verifies' 0

    Write-Host '== t_declined_required_step_drops_the_push_line'
    # upgrade-06 recorded declined (then, in a second project, not-applicable), then a commit
    # without the ledgers: upgrade-07 requires upgrade-06, and requires is met only by done, so
    # record upgrade-07 done would refuse. The text sends the agent to the step that waited, never
    # to push.
    foreach ($v in @('declined', 'not-applicable')) {
        New-Project "$work/st18-$v" '0.19.0' '' "$work/relst"
        $p = "$work/st18-$v"; $wt = "$work/st18-$v-upgrade"
        Invoke-Mig $p @('plan', '-Source', $relstSrc, '-Scope', 'repo')
        $ids = @((Get-PendingIds).Split(' ') | Where-Object { ($_ -cne 'upgrade-06') -and ($_ -cne 'upgrade-07') })
        $script:stepLog = ''
        Invoke-Steps $p $wt '0.20.0' $ids
        Same "($v) (setup) every step but upgrade-06 and upgrade-07 went through" '' $script:stepLog
        Invoke-Mig $p @('record', 'upgrade-06', $v); RcIs "($v) (setup) upgrade-06 recorded $v" 0
        tgit -C $wt add -A; tgit -C $wt reset -q -- .sumela/migrations-applied; tgit -C $wt commit -qm 'chore(sumela): upgrade to v0.20.0'
        $upg18 = gitout -C $wt rev-parse HEAD
        Invoke-Mig $p @('verify', 'upgrade-07'); $vOut = $script:out
        RcIs "($v) upgrade-06 not done, a commit without the ledgers: verify upgrade-07 is refused (exit 1)" 1
        Has "($v) ...naming the commit the worktree made" $vOut ('came from commit ' + $upg18.Substring(0, 12) + ', which holds no ledger of this upgrade')
        Has "($v) ...and the ledgers to commit" $vOut 'git add -- .sumela/migrations-applied/'
        Lacks "($v) ...but no push: upgrade-07 requires upgrade-06" $vOut 'push it as upgrade-07 says'
        Has "($v) ...the step that waited instead" $vOut 'Then run the step that waited for it again, and go on with the steps.'
        Invoke-Mig $p @('show', 'upgrade-07')
        Has "($v) show upgrade-07 names the step it waits for" $script:out "upgrade-06 ($v)"
        Lacks "($v) ...and sends no one to push" $script:out 'push it as upgrade-07 says'
        Has "($v) ...but to the step that waited" $script:out 'Then run the step that waited for it again, and go on with the steps.'
        Invoke-Mig $p @('plan')
        Lacks "($v) plan's note sends no one to push either" $script:out 'push it as upgrade-07 says'
        Has "($v) ...but to the step that waited" $script:out 'Then run the step that waited for it again, and go on with the steps.'
    }

    Write-Host '== t_moved_worktree_keeps_its_start'
    # The upgrade worktree is moved (git worktree move) after its commit without the ledgers, and
    # recorded again at the new path: on the recorded branch, it keeps the start recorded before,
    # so that commit stays the procedure's own (the ledgers commit, never an undo).
    New-Project "$work/st15" '0.19.0' '' "$work/relst"
    $p = "$work/st15"; $wt = "$work/st15-upgrade"
    Invoke-Mig $p @('plan', '-Source', $relstSrc, '-Scope', 'repo')
    $ids = @((Get-PendingIds).Split(' ') | Where-Object { $_ -cne 'upgrade-07' })
    $script:stepLog = ''
    Invoke-Steps $p $wt '0.20.0' $ids
    Same '(setup) every step before upgrade-07 went through' '' $script:stepLog
    $start15 = gitout -C $p rev-parse main
    tgit -C $wt add -A; tgit -C $wt reset -q -- .sumela/migrations-applied; tgit -C $wt commit -qm 'chore(sumela): upgrade to v0.20.0'
    tgit -C $p worktree move $wt "$work/st15-moved"
    $wt = "$work/st15-moved"
    Invoke-Mig $p @('set', "worktree=$wt"); $sOut = $script:out
    RcIs 'the moved worktree recorded again: set exits 0' 0
    Has '...keeping the start recorded before' (Get-State $p) "start=$start15`n"
    Lacks '...recording no new one' $sOut 'recorded start='
    Lacks '...and printing no undo of the worktree''s own commit' $sOut 'revert'
    Invoke-Mig $p @('verify', 'upgrade-07')
    Has 'verify upgrade-07 at the new path prints the ledgers commit' $script:out 'git add -- .sumela/migrations-applied/'
    Lacks '...never an undo' $script:out 'revert'

    Write-Host '== t_stamp_committed_on_the_branch_before_the_apply_gets_the_undo'
    # After upgrade-02 is recorded (its ledger uncommitted), a teammate's older updater's stamp on
    # origin/main is committed on the upgrade branch by a commit made there: a squash merge (sq), a
    # cherry-pick -n (cpn), an amend of the fast-forwarded stamp (amend); or an older updater runs in
    # the worktree and its writes are committed (inwt). The branch's reflog shows each as "commit:"
    # or "commit (amend):", but upgrade-03, the only step that raises VERSION, is not recorded: the
    # undo, with the ledgers commit as the other reading, never "Never undo it". The gate lets
    # upgrade-03's verify and record through, but only the apply that ran passes that verify.
    foreach ($v in @('sq', 'cpn', 'amend', 'inwt')) {
        New-Project "$work/st20-$v" '0.19.0' '' "$work/relst"
        $p = "$work/st20-$v"; $wt = "$work/st20-$v-upgrade"; $mate = "$work/st20-$v-mate"; $origin20 = "$work/st20-$v-origin.git"
        tgit init -q --bare $origin20
        tgit -C $p remote add origin $origin20
        tgit -C $p push -q origin main
        Invoke-Mig $p @('plan', '-Source', $relstSrc, '-Scope', 'repo')
        $script:stepLog = ''
        Invoke-Steps $p $wt '0.20.0' @('upgrade-01', 'upgrade-02')
        Same "($v) (setup) upgrade-01 and upgrade-02 went through" '' $script:stepLog
        if ($v -ceq 'inwt') {
            Write-Text "$wt/app.txt" "overwritten by the older updater`n"; Write-Text "$wt/.sumela/VERSION" "0.20.0`n"
            tgit -C $wt commit -qam 'chore: update SumelaOS to 0.20.0'
        } else {
            tgit clone -q $origin20 $mate
            Write-Text "$mate/app.txt" "overwritten by the older updater`n"
            Set-Stamp $mate "a teammate's older SumelaOS updater: 0.20.0"
            $x20 = gitout -C $mate rev-parse HEAD
            tgit -C $mate push -q origin main
            tgit -C $wt fetch -q origin
            if ($v -ceq 'sq') { tgit -C $wt merge -q --squash origin/main; tgit -C $wt commit -qm 'Update from main' }
            elseif ($v -ceq 'cpn') { tgit -C $wt cherry-pick -n $x20; tgit -C $wt commit -qm 'bring main''s change' }
            else {
                tgit -C $wt merge -q --ff-only origin/main; Write-Text "$wt/extra.txt" "x`n"
                tgit -C $wt add extra.txt; tgit -C $wt commit -q --amend --no-edit
            }
        }
        $c20 = gitout -C $wt rev-parse HEAD
        Invoke-Mig $p @('show', 'upgrade-03'); $sOut = $script:out
        Has "($v) a VERSION commit made on the branch before the apply was recorded: show upgrade-03 prints its undo" $sOut "revert --no-commit -X no-renames $c20"
        Lacks "($v) ...never 'this procedure's own'" $sOut 'Never undo it'
        Has "($v) ...saying no step of the procedure had raised VERSION yet" $sOut "before this procedure's apply (upgrade-03, the only step that raises VERSION) was recorded done"
        Has "($v) ...naming the other reading: record upgrade-03 if the worktree made it after the apply ran" $sOut 'record upgrade-03 done (its verify and record go through; only the apply that ran passes that verify)'
        Invoke-Mig $p @('run', 'upgrade-03')
        RcIs "($v) run upgrade-03 waits for that undo (exit 1)" 1
        Invoke-Mig $p @('record', 'upgrade-03', 'done')
        RcIs "($v) record upgrade-03 done goes through the gate, but its verify fails: no apply ran (exit 3)" 3
        Has "($v) ...so nothing is recorded" $script:out 'not recorded: upgrade-03 is done only when its verify passes'
        Same "($v) the printed lines run (revert, keep the outside paths, commit)" '' (Invoke-UndoLines $sOut)
        Same "($v) ...the worktree is at v0.19.0 again" '0.19.0' (Read-Text "$wt/.sumela/VERSION").Trim()
        Invoke-Mig $p @('run', 'upgrade-03'); RcIs "($v) ...then upgrade-03 runs" 0
    }

    Write-Host '== t_own_commit_before_upgrade03_recorded_names_both_readings'
    # The upgrade worktree commits right after upgrade-03 ran, before it is recorded (its ledgers left
    # out). Until upgrade-03 is recorded, that commit reads as one made before the apply: both
    # readings, never the undo alone. Recording upgrade-03 done goes through the gate (its verify
    # sees the apply that ran); the commit is then the procedure's own, and the ledgers commit follows.
    New-Project "$work/st28" '0.19.0' '' "$work/relst"
    $p = "$work/st28"; $wt = "$work/st28-upgrade"
    Invoke-Mig $p @('plan', '-Source', $relstSrc, '-Scope', 'repo')
    $script:stepLog = ''
    Invoke-Steps $p $wt '0.20.0' @('upgrade-01', 'upgrade-02')
    Same '(setup) upgrade-01 and upgrade-02 went through' '' $script:stepLog
    Invoke-Mig $p @('run', 'upgrade-03'); RcIs '(setup) upgrade-03 runs' 0
    tgit -C $wt add -A; tgit -C $wt reset -q -- .sumela/migrations-applied; tgit -C $wt commit -qm 'work in progress'
    $c28 = gitout -C $wt rev-parse HEAD
    Invoke-Mig $p @('show', 'upgrade-03')
    Has 'the worktree''s commit between upgrade-03''s run and its record: the undo is printed' $script:out "revert --no-commit -X no-renames $c28"
    Has '...with the other reading, recording upgrade-03' $script:out 'If the upgrade worktree made it after upgrade-03 ran and before upgrade-03 was recorded, never undo it'
    Invoke-Mig $p @('record', 'upgrade-03', 'done')
    RcIs 'record upgrade-03 done goes through the gate: the apply ran (exit 0)' 0
    Invoke-Mig $p @('show', 'upgrade-04')
    Has '...then the commit is the procedure''s own: the ledgers commit' $script:out 'so it is this procedure''s own. Never undo it.'
    Lacks '...never an undo of it' $script:out 'revert'
    Same 'the printed lines run (git add, commit)' '' (Invoke-UndoLines $script:out)
    Invoke-Mig $p @('run', 'upgrade-04'); RcIs '...then upgrade-04 runs' 0

    Write-Host '== t_early_ledgers_committed_keep_the_gate'
    # upgrade-01's and upgrade-02's ledgers show only that a worktree was made and a dry run done: a
    # progress commit that swept them in (git add -A) neither hides a stamp the base carried (base)
    # nor one a teammate's older updater pushed to origin/main afterwards, brought in by a rebase
    # (rebase) or a merge (noff).
    New-Project "$work/st21" '0.19.0' '' "$work/relst"
    $p = "$work/st21"; $wt = "$work/st21-upgrade"
    tgit -C $p checkout -q -b stamped
    Write-Text "$p/app.txt" "overwritten by the older updater`n"; Set-Stamp $p
    $x21 = gitout -C $p rev-parse HEAD; tgit -C $p checkout -q main
    Invoke-Mig $p @('plan', '-Source', $relstSrc, '-Scope', 'repo')
    tgit -C $p worktree add -q --no-track -b sumela/upgrade-0.20.0 $wt stamped
    Invoke-Mig $p @('set', 'prefix=sumela/', 'base=stamped', "worktree=$wt")
    Invoke-Mig $p @('record', 'upgrade-01', 'done'); RcIs '(base) (setup) upgrade-01 records' 0
    tgit -C $wt add -A; tgit -C $wt commit -qm 'progress'
    Has '(base) (setup) the progress commit holds upgrade-01''s ledger' (gitout -C $wt ls-tree --name-only 'HEAD:./.sumela/migrations-applied') 'upgrade-01@0.20.0'
    Invoke-Mig $p @('run', 'upgrade-02')
    RcIs '(base) the stamp in the base, upgrade-01''s ledger committed: run upgrade-02 still waits (exit 1)' 1
    Has '(base) ...for the stamp''s undo' $script:out "revert --no-commit -X no-renames $x21"
    Invoke-Mig $p @('plan', '-Scope', 'repo')
    Has '(base) ...and plan notes it' $script:out ("  note:  the upgrade worktree's VERSION v0.20.0 came from commit " + $x21.Substring(0, 12))
    foreach ($v in @('rebase', 'noff')) {
        New-Project "$work/st22-$v" '0.19.0' '' "$work/relst"
        $p = "$work/st22-$v"; $wt = "$work/st22-$v-upgrade"; $mate = "$work/st22-$v-mate"; $origin22 = "$work/st22-$v-origin.git"
        tgit init -q --bare $origin22
        tgit -C $p remote add origin $origin22
        tgit -C $p push -q origin main
        Invoke-Mig $p @('plan', '-Source', $relstSrc, '-Scope', 'repo')
        $script:stepLog = ''
        Invoke-Steps $p $wt '0.20.0' @('upgrade-01', 'upgrade-02')
        Same "($v) (setup) upgrade-01 and upgrade-02 went through" '' $script:stepLog
        tgit -C $wt add -A; tgit -C $wt commit -qm 'progress'
        tgit clone -q $origin22 $mate
        Write-Text "$mate/app.txt" "overwritten by the older updater`n"
        Set-Stamp $mate "a teammate's older SumelaOS updater: 0.20.0"
        $x22 = gitout -C $mate rev-parse HEAD
        tgit -C $mate push -q origin main
        tgit -C $wt fetch -q origin
        if ($v -ceq 'rebase') { tgit -C $wt rebase -q origin/main } else { tgit -C $wt merge -q --no-ff --no-edit origin/main }
        Invoke-Mig $p @('show', 'upgrade-03')
        Has "($v) a stamp from origin/main after a progress commit that swept in upgrade-01's and upgrade-02's ledgers: show upgrade-03 prints its undo" $script:out "revert --no-commit -X no-renames $x22"
        Invoke-Mig $p @('run', 'upgrade-03')
        RcIs "($v) ...and run upgrade-03 waits (exit 1)" 1
    }

    Write-Host '== t_stamp_merged_after_the_upgrade_commit'
    # A teammate's older updater's stamp on origin/main overwrote a fork of a SumelaOS script and
    # changed the project's app.txt. It reaches the upgrade branch by a merge after the branch's own
    # VERSION commit: (wip) upgrade-01..03 recorded, a commit without the ledgers, then git merge
    # origin/main; (nolog) the same with no branch reflog (core.logAllRefUpdates=false): only
    # origin/main tells the stamp from the branch's own; (pr) upgrade-07's commit with its ledgers is
    # pushed, the host's "Update branch" merges main into the pull request's branch, and the worktree
    # pulls it. The merge is TREESAME on VERSION to the branch, so git log's default walk sees only
    # the branch's commit. The note names the merge and prints the checkout that puts the upgrade's
    # copies of the SumelaOS files it took back (VERSION and app.txt stay); upgrade-07 verifies
    # through the merge and that commit.
    foreach ($v in @('wip', 'nolog', 'pr')) {
        New-Project "$work/st23-$v" '0.19.0' '' "$work/relsl"
        $p = "$work/st23-$v"; $wt = "$work/st23-$v-upgrade"; $mate = "$work/st23-$v-mate"; $origin23 = "$work/st23-$v-origin.git"
        Write-Text "$p/scripts/update.sh" "fork update`n"
        tgit -C $p add -A; tgit -C $p commit -qm 'a fork of a SumelaOS script'
        if ($v -ceq 'nolog') { tgit -C $p config core.logAllRefUpdates false }
        tgit init -q --bare $origin23
        tgit -C $p remote add origin $origin23
        tgit -C $p push -q origin main
        Invoke-Mig $p @('plan', '-Source', $slSrc, '-Scope', 'repo')
        $script:stepLog = ''
        if ($v -ceq 'pr') {
            $ids = @((Get-PendingIds).Split(' ') | Where-Object { $_ -cne 'upgrade-07' })
            Invoke-Steps $p $wt '0.20.0' $ids
            tgit -C $wt add -A; tgit -C $wt commit -qm 'chore(sumela): upgrade to v0.20.0'
            tgit -C $wt push -q origin 'HEAD:refs/heads/sumela/upgrade-0.20.0'
        } else {
            Invoke-Steps $p $wt '0.20.0' @('upgrade-01', 'upgrade-02', 'upgrade-03')
            tgit -C $wt add -A; tgit -C $wt reset -q -- .sumela/migrations-applied; tgit -C $wt commit -qm 'work in progress'
        }
        Same "($v) (setup) the steps went through" '' $script:stepLog
        tgit clone -q $origin23 $mate
        Write-Text "$mate/scripts/update.sh" "upstream update`n"; Write-Text "$mate/app.txt" "app changed by the same commit`n"
        Set-Stamp $mate "a teammate's older SumelaOS updater: 0.20.0"
        $x23 = gitout -C $mate rev-parse HEAD
        tgit -C $mate push -q origin main
        if ($v -ceq 'pr') {
            $host23 = "$work/st23-$v-host"
            tgit clone -q $origin23 $host23
            tgit -C $host23 checkout -q sumela/upgrade-0.20.0
            tgit -C $host23 merge -q --no-ff --no-edit origin/main
            tgit -C $host23 push -q origin sumela/upgrade-0.20.0
            tgit -C $wt pull -q --ff-only origin sumela/upgrade-0.20.0
            $next = 'upgrade-07'
        } else {
            tgit -C $wt fetch -q origin
            tgit -C $wt merge -q --no-ff --no-edit origin/main
            $next = 'upgrade-04'
        }
        $m23 = gitout -C $wt rev-parse HEAD; $m23p = gitout -C $wt rev-parse 'HEAD^1'
        Same "($v) (setup) the merge took the stamp's copy of the forked script" 'upstream update' (Read-Text "$wt/scripts/update.sh").Trim()
        Invoke-Mig $p @('show', $next); $sOut = $script:out
        Has "($v) a stamp merged in after the branch's own VERSION commit: show $next names it and the merge" $sOut ("the upgrade branch took in commit " + $x23.Substring(0, 12) + " with merge " + $m23.Substring(0, 12) + ", made when the branch was at v0.20.0 already")
        Has "($v) ...and prints the checkout of the upgrade's copies from the merge's first parent" $sOut "--literal-pathspecs checkout --no-overlay $m23p --pathspec-from-file="
        Lacks "($v) ...never a revert (it would take VERSION and the upgrade back)" $sOut 'revert'
        $restore = (Read-Text "$p/.sumela/.upgrade/unstamp-restore.txt").Replace([string][char]0, "`n")
        Has "($v) ...the forked script among the files put back" $restore 'scripts/update.sh'
        Lacks "($v) ...not the project's app.txt" $restore 'app.txt'
        Lacks "($v) ...nor VERSION" $restore '.sumela/VERSION'
        if ($v -ceq 'pr') {
            Has '(pr) ...every ledger committed: then push, as upgrade-07 says' $sOut 'Then push it as upgrade-07 says, and verify upgrade-07 again.'
            Invoke-Mig $p @('verify', 'upgrade-07'); RcIs '(pr) verify upgrade-07 waits for it (exit 1)' 1
            Invoke-Mig $p @('plan', '-Scope', 'repo')
            Has '(pr) ...and plan notes it' $script:out ('  note:  the upgrade branch took in commit ' + $x23.Substring(0, 12))
        } else {
            Lacks "($v) ...not the push: steps are pending" $sOut 'push it as upgrade-07 says'
            Invoke-Mig $p @('run', 'upgrade-04'); RcIs "($v) run upgrade-04 waits for it (exit 1)" 1
        }
        if ($v -ceq 'wip') {
            Write-Text "$wt/scripts/update.sh" "a local edit`n"
            Invoke-Mig $p @('show', 'upgrade-04')
            Has '(wip) a file to put back holds uncommitted changes: the note names it' $script:out 'Some of them hold uncommitted changes, which putting them back would overwrite: scripts/update.sh'
            Lacks '(wip) ...and prints no checkout over them' $script:out 'checkout --no-overlay'
            tgit -C $wt checkout -q -- scripts/update.sh
        }
        Same "($v) the printed lines run (checkout, commit)" '' (Invoke-UndoLines $sOut)
        Same "($v) ...the fork is back" 'fork update' (Read-Text "$wt/scripts/update.sh").Trim()
        Same "($v) ...VERSION stays at the target" '0.20.0' (Read-Text "$wt/.sumela/VERSION").Trim()
        Same "($v) ...and app.txt keeps that commit's change" 'app changed by the same commit' (Read-Text "$wt/app.txt").Trim()
        if ($v -ceq 'pr') {
            Invoke-Mig $p @('verify', 'upgrade-07'); RcIs '(pr) ...then upgrade-07 verifies, through the merge and that commit' 0
            Invoke-Mig $p @('record', 'upgrade-07', 'done'); RcIs '(pr) ...and records' 0
        } else {
            Invoke-Mig $p @('show', 'upgrade-04')
            Has "($v) ...then the branch's own commit gets the ledgers commit" $script:out 'so it is this procedure''s own. Never undo it.'
            Same "($v) the printed lines run (git add, commit)" '' (Invoke-UndoLines $script:out)
            Invoke-Mig $p @('run', 'upgrade-04'); RcIs "($v) ...then upgrade-04 runs" 0
        }
    }

    Write-Host '== t_stamp_undo_keeps_paths_gone_from_head'
    # The stamp commit in the base also changed app.txt and added notes.txt; a later project commit,
    # before the worktree is cut, deletes notes.txt (del) or renames app.txt to app2.txt (rename). A
    # path HEAD no longer holds is removed after the revert, never named to the checkout (which
    # would stop as a whole and restore none); the revert detects no rename. Every project path
    # stays as committed.
    foreach ($v in @('del', 'rename')) {
        $p = "$work/st24-$v"; $wt = "$work/st24-$v-wt"
        New-Project $p '0.19.0' '' "$work/relst"
        Write-Text "$p/app.txt" "line1`nline2`nline3`nline4`nline5`n"
        tgit -C $p add -A; tgit -C $p commit -qm 'app'
        tgit -C $p checkout -q -b stamped
        Write-Text "$p/app.txt" "line1`nline2 CHANGED WITH THE STAMP`nline3`nline4`nline5`n"
        Write-Text "$p/notes.txt" "project notes added with the stamp`n"; tgit -C $p add notes.txt
        Set-Stamp $p
        if ($v -ceq 'del') { tgit -C $p rm -q notes.txt; tgit -C $p commit -qm 'drop the notes'; $gone = 'notes.txt'; $f24 = 'app.txt' }
        else { tgit -C $p mv app.txt app2.txt; tgit -C $p commit -qm 'rename app.txt'; $gone = 'app.txt'; $f24 = 'app2.txt' }
        tgit -C $p checkout -q main
        Invoke-Mig $p @('plan', '-Source', $relstSrc, '-Scope', 'repo')
        tgit -C $p worktree add -q --no-track -b sumela/upgrade-0.20.0 $wt stamped
        Invoke-Mig $p @('set', 'prefix=sumela/', 'base=stamped', "worktree=$wt"); $setOut = $script:out
        Has "($v) the undo removes a kept path HEAD no longer holds" $setOut '--literal-pathspecs rm -q -f --ignore-unmatch --pathspec-from-file='
        Has "($v) ...$gone among them" ((Read-Text "$p/.sumela/.upgrade/unstamp-absent.txt").Replace([string][char]0, "`n")) $gone
        Lacks "($v) ...which the checkout's list no longer names" ((Read-Text "$p/.sumela/.upgrade/unstamp-keep.txt").Replace([string][char]0, "`n")) $gone
        Has "($v) ...and the revert detects no rename" $setOut 'revert --no-commit -X no-renames'
        $l24 = Invoke-UndoLines $setOut
        if ($v -ceq 'del') { Same '(del) the printed lines run' '' $l24 }
        else {
            Lacks '(rename) the printed lines after the revert (which stops on app.txt) run' $l24 'checkout'
            Lacks '(rename) ...the removal too' $l24 ' rm '
            Lacks '(rename) ...and the commit' $l24 'commit -m'
        }
        $lines24 = (Read-Text "$wt/$f24").Replace("`r", '').Split([char]10); $line2 = ''; if ($lines24.Length -gt 1) { $line2 = $lines24[1] }
        Same "($v) ...$f24 keeps the stamp commit's change" 'line2 CHANGED WITH THE STAMP' $line2
        if ($v -ceq 'del') {
            if (-not [IO.File]::Exists("$wt/notes.txt")) { Ok '(del) ...notes.txt, deleted by a later commit, stays gone' } else { Bad '(del) ...notes.txt, deleted by a later commit, stays gone' }
        } else {
            Same '(rename) ...notes.txt, which that commit added, stays' 'project notes added with the stamp' (Read-Text "$wt/notes.txt").Trim()
            if (-not [IO.File]::Exists("$wt/app.txt")) { Ok '(rename) ...and app.txt stays renamed' } else { Bad '(rename) ...and app.txt stays renamed' }
        }
        Same "($v) ...the worktree is at v0.19.0 again" '0.19.0' (Read-Text "$wt/.sumela/VERSION").Trim()
        Same "($v) ...and the undo is committed" '' (gitout -C $wt status --porcelain --untracked-files=no)
    }

    Write-Host '== t_reflog_missing_another_ref_holds_the_stamp'
    # No branch reflog (core.logAllRefUpdates=false). A teammate's older updater's stamp on
    # origin/main reaches the upgrade branch by a fast-forward (ff) or a merge (noff); main, the
    # recorded base, does not hold it. A ref other than the upgrade branch's own holds it: the undo,
    # with the ledgers commit as the other reading, never "Never undo it".
    foreach ($v in @('ff', 'noff')) {
        New-Project "$work/st25-$v" '0.19.0' '' "$work/relst"
        $p = "$work/st25-$v"; $wt = "$work/st25-$v-upgrade"; $mate = "$work/st25-$v-mate"; $origin25 = "$work/st25-$v-origin.git"
        tgit -C $p config core.logAllRefUpdates false
        tgit init -q --bare $origin25
        tgit -C $p remote add origin $origin25
        tgit -C $p push -q origin main
        Invoke-Mig $p @('plan', '-Source', $relstSrc, '-Scope', 'repo')
        $script:stepLog = ''
        Invoke-Steps $p $wt '0.20.0' @('upgrade-01', 'upgrade-02')
        Same "($v) (setup) upgrade-01 and upgrade-02 went through" '' $script:stepLog
        tgit clone -q $origin25 $mate
        Write-Text "$mate/app.txt" "overwritten by the older updater`n"
        Set-Stamp $mate "a teammate's older SumelaOS updater: 0.20.0"
        $x25 = gitout -C $mate rev-parse HEAD
        tgit -C $mate push -q origin main
        tgit -C $wt fetch -q origin
        if ($v -ceq 'ff') { tgit -C $wt merge -q --ff-only origin/main } else { tgit -C $wt merge -q --no-ff --no-edit origin/main }
        $n25 = @((gitout -C $wt log -g '--format=%gs' 'refs/heads/sumela/upgrade-0.20.0' --).Split([char]10) | Where-Object { $_ }).Count
        Same "($v) (setup) the upgrade branch has no reflog" '0' "$n25"
        Invoke-Mig $p @('show', 'upgrade-03'); $sOut = $script:out
        Has "($v) no reflog, origin/main holding the stamp: show upgrade-03 prints its undo" $sOut "revert --no-commit -X no-renames $x25"
        Lacks "($v) ...never 'this procedure's own'" $sOut 'Never undo it'
        Has "($v) ...saying it came into the branch" $sOut "the branch's reflog shows no commit of it made there"
    }

    Write-Host '== t_undo_and_mid_commits_leave_upgrade07_unverified'
    # upgrade-07's verify reads the subjects of the first-parent commits from the one that last
    # carried upgrade-06's ledger to HEAD. Neither the undo commit (undo) nor a ledgers commit made
    # mid-procedure (mid) says "upgrade to v0.20.0": with upgrade-02..06 then recorded and nothing
    # else committed, upgrade-07 neither verifies nor records.
    function Get-Upgrade07Verify([string]$f) {
        $in = $false
        foreach ($l in (Read-Text $f).Replace("`r", '').Split([char]10)) {
            if ($l -ceq 'id: upgrade-07') { $in = $true; continue }
            if ($in -and $l.StartsWith('verify: ', $ord)) { return $l.Substring(8) }
            if ($in -and ($l -ceq '```')) { break }
        }
        return ''
    }
    Same 'the synthetic upgrade-07''s verify is the shipped one' (Get-Upgrade07Verify "$repoRoot/scripts/sumela-migrations/upgrade.md") (Get-Upgrade07Verify "$gen/upgrade.md")
    New-Project "$work/st26" '0.19.0' '' "$work/relst"
    $p = "$work/st26"; $wt = "$work/st26-upgrade"
    tgit -C $p checkout -q -b stamped
    Write-Text "$p/app.txt" "app changed by the same commit`n"; Set-Stamp $p; tgit -C $p checkout -q main
    Invoke-Mig $p @('plan', '-Source', $relstSrc, '-Scope', 'repo')
    tgit -C $p worktree add -q --no-track -b sumela/upgrade-0.20.0 $wt stamped
    Invoke-Mig $p @('set', 'prefix=sumela/', 'base=stamped', "worktree=$wt"); $setOut = $script:out
    Invoke-Mig $p @('record', 'upgrade-01', 'done'); RcIs '(undo) (setup) upgrade-01 records' 0
    Same '(undo) (setup) the printed undo lines run' '' (Invoke-UndoLines $setOut)
    Lacks '(undo) the undo commit''s subject does not say upgrade to v0.20.0' (gitout -C $wt log -1 '--format=%s') 'upgrade to v0.20.0'
    $script:stepLog = ''
    Invoke-Steps $p $wt '0.20.0' @('upgrade-02', 'upgrade-03', 'upgrade-04', 'upgrade-05', 'upgrade-06', '0.20.0-01')
    Same '(undo) (setup) upgrade-02 to upgrade-06 went through, left uncommitted' '' $script:stepLog
    Invoke-Mig $p @('verify', 'upgrade-07'); RcIs '(undo) upgrade-07 does not verify on the undo commit (exit 3)' 3
    Invoke-Mig $p @('record', 'upgrade-07', 'done'); RcIs '(undo) ...nor records (exit 3)' 3
    New-Project "$work/st27" '0.19.0' '' "$work/relst"
    $p = "$work/st27"; $wt = "$work/st27-upgrade"
    Invoke-Mig $p @('plan', '-Source', $relstSrc, '-Scope', 'repo')
    $script:stepLog = ''
    Invoke-Steps $p $wt '0.20.0' @('upgrade-01', 'upgrade-02', 'upgrade-03')
    Same '(mid) (setup) upgrade-01 to upgrade-03 went through' '' $script:stepLog
    tgit -C $wt add -A; tgit -C $wt reset -q -- .sumela/migrations-applied; tgit -C $wt commit -qm 'work in progress'
    Invoke-Mig $p @('run', 'upgrade-04'); $rOut = $script:out
    Has '(mid) the ledgers commit made mid-procedure has a subject without upgrade to v0.20.0' $rOut 'commit -m "chore(sumela): ledgers of the upgrade steps so far (v0.20.0)"'
    Lacks '(mid) ...and no rule to keep that phrase' $rOut 'keep upgrade to v0.20.0 in the subject'
    Same '(mid) the printed lines run (git add, commit)' '' (Invoke-UndoLines $rOut)
    $script:stepLog = ''
    Invoke-Steps $p $wt '0.20.0' @('upgrade-04', 'upgrade-05', 'upgrade-06', '0.20.0-01')
    Same '(mid) (setup) upgrade-04 to upgrade-06 went through, left uncommitted' '' $script:stepLog
    Invoke-Mig $p @('verify', 'upgrade-07'); RcIs '(mid) upgrade-07 does not verify on the ledgers commit (exit 3)' 3
    Invoke-Mig $p @('record', 'upgrade-07', 'done'); RcIs '(mid) ...nor records (exit 3)' 3

    Write-Host '== t_stamp_rebased_under_the_upgrade_commit'
    # upgrade-07's commit, with its ledgers, is pushed; then a teammate's older updater's stamp on
    # origin/main overwrites the project's fork of a SumelaOS script and changes app.txt. The worktree
    # takes origin/main by git pull --rebase (as after the host's "Update with rebase"): the stamp
    # sits under the replayed upgrade commit, which carries the ledgers. (rb) The branch's reflog
    # shows the branch before the rebase, at the target: the note names the stamp and prints the
    # checkout of the upgrade's copies from that commit (VERSION, the ledgers and app.txt stay);
    # upgrade-07 waits for it, then verifies and records. (rbnolog) Without a reflog
    # (core.logAllRefUpdates=false) the runner cannot tell the upgrade's copies: it names the files
    # for the user to decide, and nothing waits.
    foreach ($v in @('rb', 'rbnolog')) {
        New-Project "$work/st30-$v" '0.19.0' '' "$work/relsl"
        $p = "$work/st30-$v"; $wt = "$work/st30-$v-upgrade"; $mate = "$work/st30-$v-mate"; $origin30 = "$work/st30-$v-origin.git"
        Write-Text "$p/scripts/update.sh" "fork update`n"
        tgit -C $p add -A; tgit -C $p commit -qm 'a fork of a SumelaOS script'
        if ($v -ceq 'rbnolog') { tgit -C $p config core.logAllRefUpdates false }
        tgit init -q --bare $origin30
        tgit -C $p remote add origin $origin30
        tgit -C $p push -q origin main
        Invoke-Mig $p @('plan', '-Source', $slSrc, '-Scope', 'repo')
        $script:stepLog = ''
        $ids = @((Get-PendingIds).Split(' ') | Where-Object { $_ -cne 'upgrade-07' })
        Invoke-Steps $p $wt '0.20.0' $ids
        tgit -C $wt add -A; tgit -C $wt commit -qm 'chore(sumela): upgrade to v0.20.0'
        tgit -C $wt push -q origin 'HEAD:refs/heads/sumela/upgrade-0.20.0'
        Same "($v) (setup) the steps went through" '' $script:stepLog
        $pre30 = gitout -C $wt rev-parse HEAD
        tgit clone -q $origin30 $mate
        Write-Text "$mate/scripts/update.sh" "upstream update`n"; Write-Text "$mate/app.txt" "app changed by the same commit`n"
        Set-Stamp $mate "a teammate's older SumelaOS updater: 0.20.0"
        $x30 = gitout -C $mate rev-parse HEAD
        tgit -C $mate push -q origin main
        tgit -C $wt pull -q --rebase origin main
        Same "($v) (setup) the rebase put the stamp's copy of the forked script under the upgrade commit" 'upstream update' (Read-Text "$wt/scripts/update.sh").Trim()
        Invoke-Mig $p @('show', 'upgrade-07'); $sOut = $script:out
        Lacks "($v) ...never a revert (it would take VERSION and the upgrade back)" $sOut 'revert'
        if ($v -ceq 'rb') {
            Has '(rb) show upgrade-07 names the stamp and the branch before the rebase' $sOut ("the upgrade branch took in commit " + $x30.Substring(0, 12) + " by a rebase or a fast-forward, made when the branch was at v0.20.0 already (its reflog shows it at " + $pre30.Substring(0, 12) + " before)")
            Has "(rb) ...and prints the checkout of the upgrade's copies from that commit" $sOut "--literal-pathspecs checkout --no-overlay $pre30 --pathspec-from-file="
            $restore = (Read-Text "$p/.sumela/.upgrade/unstamp-restore.txt").Replace([string][char]0, "`n")
            Has '(rb) ...the forked script among the files put back' $restore 'scripts/update.sh'
            Lacks "(rb) ...not the project's app.txt" $restore 'app.txt'
            Lacks '(rb) ...nor VERSION' $restore '.sumela/VERSION'
            Has "(rb) ...upgrade-07's commit is made, every ledger committed: then push" $sOut 'Then push it as upgrade-07 says, and verify upgrade-07 again.'
            Invoke-Mig $p @('verify', 'upgrade-07'); RcIs '(rb) verify upgrade-07 waits for it (exit 1)' 1
            Invoke-Mig $p @('record', 'upgrade-07', 'done'); RcIs '(rb) ...and so does its record (exit 1)' 1
            Same '(rb) the printed lines run (checkout, commit)' '' (Invoke-UndoLines $sOut)
            Same '(rb) ...the fork is back' 'fork update' (Read-Text "$wt/scripts/update.sh").Trim()
            Same '(rb) ...VERSION stays at the target' '0.20.0' (Read-Text "$wt/.sumela/VERSION").Trim()
            Same "(rb) ...and app.txt keeps that commit's change" 'app changed by the same commit' (Read-Text "$wt/app.txt").Trim()
            Invoke-Mig $p @('verify', 'upgrade-07'); RcIs '(rb) ...then upgrade-07 verifies' 0
            Invoke-Mig $p @('record', 'upgrade-07', 'done'); RcIs '(rb) ...and records' 0
        } else {
            Has '(rbnolog) without a reflog, show upgrade-07 names the stamp as a note' $sOut ("note: the upgrade branch took in commit " + $x30.Substring(0, 12) + " by a rebase or a fast-forward, and its reflog does not show the branch before that")
            Has '(rbnolog) ...and the files only the user can decide' $sOut 'The runner cannot tell which of scripts/update.sh held a fork the upgrade kept'
            Lacks '(rbnolog) ...with no checkout of its own' $sOut 'checkout --no-overlay'
            Invoke-Mig $p @('verify', 'upgrade-07'); RcIs '(rbnolog) ...and nothing waits: upgrade-07 verifies (exit 0)' 0
            Invoke-Mig $p @('plan', '-Scope', 'repo')
            Has '(rbnolog) plan notes it' $script:out ('  note:  the upgrade branch took in commit ' + $x30.Substring(0, 12))
        }
    }

    Write-Host '== t_stamp_after_upgrade07_recorded_holds_back_the_merge'
    # upgrade-07's commit is made, pushed and recorded: plan says to merge the upgrade pull request.
    # Then a teammate's older updater's stamp on origin/main, which overwrote the project's fork of a
    # SumelaOS script, reaches the upgrade branch: (mg) the host's "Update branch" merges main into
    # the pull request's branch and the worktree pulls it; (rb) the worktree takes origin/main by git
    # pull --rebase. plan's note prints the put-back, which upgrade-07's verify waits for, so plan's
    # last line says to settle that note first, never to merge (the merge would carry the overwritten
    # fork, and the merged upgrade retires the state the put-back needs). Once the put-back is
    # committed, plan says to merge again. (rbnolog) Without a reflog the note only names the files
    # for the user to decide: nothing waits, and plan's last line still says to merge.
    foreach ($v in @('mg', 'rb', 'rbnolog')) {
        New-Project "$work/st40-$v" '0.19.0' '' "$work/relsl"
        $p = "$work/st40-$v"; $wt = "$work/st40-$v-upgrade"; $mate = "$work/st40-$v-mate"; $origin40 = "$work/st40-$v-origin.git"
        Write-Text "$p/scripts/update.sh" "fork update`n"
        tgit -C $p add -A; tgit -C $p commit -qm 'a fork of a SumelaOS script'
        if ($v -ceq 'rbnolog') { tgit -C $p config core.logAllRefUpdates false }
        tgit init -q --bare $origin40
        tgit -C $p remote add origin $origin40
        tgit -C $p push -q origin main
        Invoke-Mig $p @('plan', '-Source', $slSrc, '-Scope', 'repo')
        $script:stepLog = ''
        Invoke-Steps $p $wt '0.20.0' @((Get-PendingIds).Split(' '))
        Same "($v) (setup) the steps went through, upgrade-07 recorded" '' $script:stepLog
        tgit -C $wt push -q origin 'HEAD:refs/heads/sumela/upgrade-0.20.0'
        Invoke-Mig $p @('plan', '-Scope', 'repo')
        Has "($v) (setup) plan says to merge the upgrade pull request" $script:out '  every repo step is recorded: merge the upgrade pull request'
        tgit clone -q $origin40 $mate
        Write-Text "$mate/scripts/update.sh" "upstream update`n"
        Set-Stamp $mate "a teammate's older SumelaOS updater: 0.20.0"
        $x40 = gitout -C $mate rev-parse HEAD
        tgit -C $mate push -q origin main
        if ($v -ceq 'mg') {
            $host40 = "$work/st40-$v-host"
            tgit clone -q $origin40 $host40
            tgit -C $host40 checkout -q sumela/upgrade-0.20.0
            tgit -C $host40 merge -q --no-ff --no-edit origin/main
            tgit -C $host40 push -q origin sumela/upgrade-0.20.0
            tgit -C $wt pull -q --ff-only origin sumela/upgrade-0.20.0
        } else {
            tgit -C $wt pull -q --rebase origin main
        }
        Same "($v) (setup) the branch took the stamp's copy of the forked script" 'upstream update' (Read-Text "$wt/scripts/update.sh").Trim()
        Invoke-Mig $p @('plan', '-Scope', 'repo'); $pOut = $script:out
        Has "($v) a stamp taken in after upgrade-07 was recorded: plan notes it" $pOut ('  note:  the upgrade branch took in commit ' + $x40.Substring(0, 12))
        if ($v -ceq 'rbnolog') {
            Has '(rbnolog) ...naming the files only the user can decide' $pOut 'The runner cannot tell which of scripts/update.sh held a fork the upgrade kept'
            Invoke-Mig $p @('verify', 'upgrade-07'); RcIs '(rbnolog) ...nothing waits: upgrade-07 verifies (exit 0)' 0
            Has '(rbnolog) ...so plan still says to merge the upgrade pull request' $pOut '  every repo step is recorded: merge the upgrade pull request'
            Lacks '(rbnolog) ...and holds nothing back' $pOut 'not ready to merge'
        } else {
            Has "($v) ...and prints the put-back" $pOut '--literal-pathspecs checkout --no-overlay '
            Invoke-Mig $p @('verify', 'upgrade-07'); RcIs "($v) ...which upgrade-07's verify waits for (exit 1)" 1
            Has "($v) ...so plan's last line says to settle the note first" $pOut '  not ready to merge: settle the note above first, then run plan again'
            Lacks "($v) ...never to merge the upgrade pull request" $pOut 'merge the upgrade pull request'
            Same "($v) the printed lines run (checkout, commit)" '' (Invoke-UndoLines $pOut)
            Same "($v) ...the fork is back" 'fork update' (Read-Text "$wt/scripts/update.sh").Trim()
            Invoke-Mig $p @('verify', 'upgrade-07'); RcIs "($v) ...then upgrade-07 verifies" 0
            Invoke-Mig $p @('plan', '-Scope', 'repo')
            Has "($v) ...and plan says to merge the upgrade pull request again" $script:out '  every repo step is recorded: merge the upgrade pull request'
            Lacks "($v) ...with nothing held back" $script:out 'not ready to merge'
        }
    }

    Write-Host '== t_stamp_put_back_keeps_the_base_edits'
    # A stamp merged into the upgrade branch after the upgrade's own commit; before the stamp, the
    # base had changed a file the stamp then overwrote. (edit) A teammate extended the project's fork
    # of a SumelaOS script, which the upgrade had kept as it was: the put-back takes the copy from
    # before the stamp, the teammate's line included, never the branch's older fork. (mirror) A
    # teammate added project text outside an IDE mirror's marked block, and the stamp rewrote only the
    # block (and the forked prompt), before upgrade-05 re-synced the mirrors: the prompt comes back
    # from the merge's first parent, the mirror from before the stamp, the teammate's text included.
    # (both) The upgrade had changed that fork too, and the merge's conflict was settled with the
    # stamp's side: no line puts it back, the note shows both copies for the user to combine, and
    # nothing waits.
    function Get-MirrorDoc31([string]$top, [string]$block) { return "$top`n<!-- SUMELA-MIRROR:BEGIN -->`n$block`n<!-- SUMELA-MIRROR:END -->`nwrapper bottom`n" }
    foreach ($v in @('edit', 'mirror', 'both')) {
        New-Project "$work/st31-$v" '0.19.0' '' "$work/relsl"
        $p = "$work/st31-$v"; $wt = "$work/st31-$v-upgrade"; $mate = "$work/st31-$v-mate"; $origin31 = "$work/st31-$v-origin.git"
        if ($v -ceq 'mirror') {
            Write-Text "$p/.sumela/sumela-prompt.md" "fork prompt`n"
            Write-Text "$p/.sumela/mirrors.conf" "# IDE mirrors`n./MIRROR.md   # the IDE entry point`n"
            Write-Text "$p/MIRROR.md" (Get-MirrorDoc31 'wrapper top' 'fork prompt')
        } else {
            Write-Text "$p/scripts/update.sh" "fork update`n"
        }
        tgit -C $p add -A; tgit -C $p commit -qm "the project's forks"
        tgit init -q --bare $origin31
        tgit -C $p remote add origin $origin31
        tgit -C $p push -q origin main
        Invoke-Mig $p @('plan', '-Source', $slSrc, '-Scope', 'repo')
        $script:stepLog = ''
        if ($v -ceq 'mirror') {
            Invoke-Steps $p $wt '0.20.0' @('upgrade-01', 'upgrade-02', 'upgrade-03')
            tgit -C $wt add -A; tgit -C $wt reset -q -- .sumela/migrations-applied; tgit -C $wt commit -qm 'work in progress'
        } else {
            $ids = @((Get-PendingIds).Split(' ') | Where-Object { $_ -cne 'upgrade-07' })
            Invoke-Steps $p $wt '0.20.0' $ids
            if ($v -ceq 'both') { Write-Text "$wt/scripts/update.sh" "fork update`nmerged by the upgrade`n" }
            tgit -C $wt add -A; tgit -C $wt commit -qm 'chore(sumela): upgrade to v0.20.0'
        }
        Same "($v) (setup) the steps went through" '' $script:stepLog
        tgit clone -q $origin31 $mate
        if ($v -ceq 'mirror') {
            Write-Text "$mate/MIRROR.md" (Get-MirrorDoc31 'wrapper top + project instructions a teammate added' 'fork prompt')
            tgit -C $mate commit -qam 'docs: our IDE instructions'
            Write-Text "$mate/.sumela/sumela-prompt.md" "upstream prompt`n"
            Write-Text "$mate/MIRROR.md" (Get-MirrorDoc31 'wrapper top + project instructions a teammate added' 'upstream prompt')
        } else {
            Write-Text "$mate/scripts/update.sh" "a line a teammate added`nfork update`n"
            tgit -C $mate commit -qam 'extend our fork of update.sh'
            Write-Text "$mate/scripts/update.sh" "upstream update`n"
        }
        Write-Text "$mate/app.txt" "app changed by the same commit`n"
        Set-Stamp $mate "a teammate's older SumelaOS updater: 0.20.0"
        $x31 = gitout -C $mate rev-parse HEAD; $xp31 = gitout -C $mate rev-parse 'HEAD^1'
        tgit -C $mate push -q origin main
        tgit -C $wt fetch -q origin
        if ($v -ceq 'both') {
            $ErrorActionPreference = 'Continue'
            $null = & git -c commit.gpgsign=false -c "core.hooksPath=$noHooks" -C $wt merge -q --no-ff --no-edit origin/main 2>&1
            $ErrorActionPreference = 'Stop'
            tgit -C $wt checkout -q --theirs -- scripts/update.sh
            tgit -C $wt add -- scripts/update.sh
            tgit -C $wt commit -q --no-edit
        } else {
            tgit -C $wt merge -q --no-ff --no-edit origin/main
        }
        $m31 = gitout -C $wt rev-parse HEAD; $m31p = gitout -C $wt rev-parse 'HEAD^1'
        $next = 'upgrade-07'; if ($v -ceq 'mirror') { $next = 'upgrade-04' }
        Invoke-Mig $p @('show', $next); $sOut = $script:out
        Lacks "($v) ...never a revert" $sOut 'revert'
        if ($v -ceq 'edit') {
            Has '(edit) show upgrade-07 names the stamp and the merge' $sOut ("the upgrade branch took in commit " + $x31.Substring(0, 12) + " with merge " + $m31.Substring(0, 12))
            Has "(edit) ...and puts back the copy from before the stamp, which holds the base's edit" $sOut "--literal-pathspecs checkout --no-overlay $xp31 --pathspec-from-file="
            Lacks "(edit) ...never the branch's older fork from the merge's first parent" $sOut "checkout --no-overlay $m31p"
            Has '(edit) ...the forked script among those files' (Read-Text "$p/.sumela/.upgrade/unstamp-restore-parent.txt").Replace([string][char]0, "`n") 'scripts/update.sh'
            Same '(edit) the printed lines run (checkout, commit)' '' (Invoke-UndoLines $sOut)
            Same "(edit) ...the fork is back with the teammate's line" 'a line a teammate added|fork update|' ((Read-Text "$wt/scripts/update.sh").Replace("`n", '|'))
            Same "(edit) ...app.txt keeps that commit's change" 'app changed by the same commit' (Read-Text "$wt/app.txt").Trim()
            Invoke-Mig $p @('verify', 'upgrade-07'); RcIs '(edit) ...then upgrade-07 verifies' 0
        } elseif ($v -ceq 'mirror') {
            Has '(mirror) show upgrade-04 names the stamp and the merge' $sOut ("the upgrade branch took in commit " + $x31.Substring(0, 12) + " with merge " + $m31.Substring(0, 12))
            Has "(mirror) ...puts the forked prompt back from the merge's first parent" (Read-Text "$p/.sumela/.upgrade/unstamp-restore.txt").Replace([string][char]0, "`n") '.sumela/sumela-prompt.md'
            Has '(mirror) ...and the mirror from before the stamp' (Read-Text "$p/.sumela/.upgrade/unstamp-restore-parent.txt").Replace([string][char]0, "`n") 'MIRROR.md'
            Same '(mirror) the printed lines run (two checkouts, commit)' '' (Invoke-UndoLines $sOut)
            Same "(mirror) ...the teammate's text outside the block stays" 'wrapper top + project instructions a teammate added' (Read-Text "$wt/MIRROR.md").Replace("`r", '').Split([char]10)[0]
            Same '(mirror) ...the prompt is the fork again' 'fork prompt' (Read-Text "$wt/.sumela/sumela-prompt.md").Trim()
            Same '(mirror) ...VERSION stays at the target' '0.20.0' (Read-Text "$wt/.sumela/VERSION").Trim()
        } else {
            Has '(both) show upgrade-07 names the stamp as a note' $sOut ("note: the upgrade branch took in commit " + $x31.Substring(0, 12) + " with merge " + $m31.Substring(0, 12))
            Has '(both) ...and the file both sides changed, for the user to combine' $sOut 'Both the upgrade and the base changed scripts/update.sh before that commit, so no line puts them back'
            Lacks '(both) ...with no checkout' $sOut 'checkout --no-overlay'
            Invoke-Mig $p @('verify', 'upgrade-07'); RcIs '(both) ...and nothing waits: upgrade-07 verifies (exit 0)' 0
        }
    }

    Write-Host '== t_rebased_own_commit_is_not_a_stamp'
    # The upgrade's own commit U (its write to line 1 of the forked scripts/update.sh, and VERSION)
    # was made without the ledgers, which the runner's note then had committed; both pushed. A
    # teammate changes line 5 of that file on main; the host's "Update with rebase" replays both onto
    # main. The worktree then pulls: (mg) by a merge, (rb) by a rebase. The replayed commit raised
    # VERSION without a ledger, but its copy is the upgrade's own change rebased: no note, nothing
    # waits, both lines stay.
    foreach ($v in @('mg', 'rb')) {
        New-Project "$work/st32-$v" '0.19.0' '' "$work/relsl"
        $p = "$work/st32-$v"; $wt = "$work/st32-$v-upgrade"; $mate = "$work/st32-$v-mate"; $host32 = "$work/st32-$v-host"; $origin32 = "$work/st32-$v-origin.git"
        Write-Text "$p/scripts/update.sh" "l1`nl2`nl3`nl4`nl5`n"
        tgit -C $p add -A; tgit -C $p commit -qm 'a fork of a SumelaOS script'
        tgit init -q --bare $origin32
        tgit -C $p remote add origin $origin32
        tgit -C $p push -q origin main
        Invoke-Mig $p @('plan', '-Source', $slSrc, '-Scope', 'repo')
        $script:stepLog = ''
        $ids = @((Get-PendingIds).Split(' ') | Where-Object { $_ -cne 'upgrade-07' })
        Invoke-Steps $p $wt '0.20.0' $ids
        Write-Text "$wt/scripts/update.sh" "l1 merged by the upgrade`nl2`nl3`nl4`nl5`n"
        tgit -C $wt add -A; tgit -C $wt reset -q -- .sumela/migrations-applied; tgit -C $wt commit -qm 'chore(sumela): upgrade to v0.20.0'
        Invoke-Mig $p @('show', 'upgrade-07')
        Same "($v) (setup) the runner's ledgers commit lines run" '' (Invoke-UndoLines $script:out)
        tgit -C $wt push -q origin 'HEAD:refs/heads/sumela/upgrade-0.20.0'
        Same "($v) (setup) the steps went through" '' $script:stepLog
        tgit clone -q $origin32 $mate
        Write-Text "$mate/scripts/update.sh" "l1`nl2`nl3`nl4`nl5 changed by the teammate`n"
        tgit -C $mate commit -qam 'tune our update.sh'; tgit -C $mate push -q origin main
        tgit clone -q $origin32 $host32; tgit -C $host32 checkout -q sumela/upgrade-0.20.0
        tgit -C $host32 rebase -q origin/main; tgit -C $host32 push -q -f origin sumela/upgrade-0.20.0
        if ($v -ceq 'mg') { tgit -C $wt pull -q --no-rebase --no-edit origin sumela/upgrade-0.20.0 }
        else { tgit -C $wt pull -q --rebase origin sumela/upgrade-0.20.0 }
        Same "($v) (setup) the pull keeps both changes" 'l1 merged by the upgrade|l2|l3|l4|l5 changed by the teammate|' ((Read-Text "$wt/scripts/update.sh").Replace("`n", '|'))
        Invoke-Mig $p @('show', 'upgrade-07')
        Lacks "($v) the upgrade's own commit, replayed by the host: no note names it" $script:out 'took in commit'
        Lacks "($v) ...nothing to put back" $script:out 'checkout --no-overlay'
        Invoke-Mig $p @('verify', 'upgrade-07'); RcIs "($v) ...and upgrade-07 verifies" 0
    }

    Write-Host '== t_upgrade07_after_a_commit_that_took_the_ledgers'
    # upgrade-07's verify reads the subjects of the first-parent commits from the one that last
    # carried upgrade-06's ledger to HEAD. (pc) A progress commit (git add -A) takes every change and ledger after
    # upgrade-06 is recorded: upgrade-07's commit has nothing left, so it is made with --allow-empty,
    # and then upgrade-07 verifies and records. (sofar) The worktree's commit without its ledgers
    # comes after upgrade-06 while a version step is pending: the note's ledgers commit ("so far", no
    # push) carries upgrade-06's ledger; upgrade-07's commit after the version step then verifies and
    # records.
    $up07 = [regex]::Match((Read-Text "$repoRoot/scripts/sumela-migrations/upgrade.md"), '(?s)id: upgrade-07\r?\n.*?\r?\n```').Value
    Has 'the shipped upgrade-07 says how to commit when nothing is left' $up07 'make it with `--allow-empty`'
    Has '...and to bring a newer base in only by a merge' $up07 'Bring a newer base into this branch only by a merge'
    foreach ($v in @('pc', 'sofar')) {
        New-Project "$work/st33-$v" '0.19.0' '' "$work/relst"
        $p = "$work/st33-$v"; $wt = "$work/st33-$v-upgrade"
        Invoke-Mig $p @('plan', '-Source', $relstSrc, '-Scope', 'repo')
        $script:stepLog = ''
        if ($v -ceq 'pc') {
            $ids = @((Get-PendingIds).Split(' ') | Where-Object { $_ -cne 'upgrade-07' })
            Invoke-Steps $p $wt '0.20.0' $ids
            Same '(pc) (setup) every step before upgrade-07 went through' '' $script:stepLog
            tgit -C $wt add -A; tgit -C $wt commit -qm 'wip: steps 01-06 done'
            Invoke-Mig $p @('verify', 'upgrade-07'); RcIs '(pc) the progress commit does not verify upgrade-07 (exit 3)' 3
            $ErrorActionPreference = 'Continue'
            $null = & git -c commit.gpgsign=false -c "core.hooksPath=$noHooks" -C $wt commit -qm 'chore(sumela): upgrade to v0.20.0' 2>&1
            $nothing = $LASTEXITCODE
            $ErrorActionPreference = 'Stop'
            Same "(pc) (setup) upgrade-07's commit finds nothing to commit" 1 $nothing
            tgit -C $wt commit -q --allow-empty -m 'chore(sumela): upgrade to v0.20.0'
        } else {
            Invoke-Steps $p $wt '0.20.0' @('upgrade-01', 'upgrade-02', 'upgrade-03', 'upgrade-04', 'upgrade-05', 'upgrade-06')
            Same '(sofar) (setup) upgrade-01 to upgrade-06 went through' '' $script:stepLog
            tgit -C $wt add -A; tgit -C $wt reset -q -- .sumela/migrations-applied; tgit -C $wt commit -qm 'work in progress'
            Invoke-Mig $p @('show', '0.20.0-01')
            Has "(sofar) a version step pending: the ledgers commit is not the upgrade's" $script:out 'commit -m "chore(sumela): ledgers of the upgrade steps so far (v0.20.0)"'
            Same '(sofar) the printed lines run (git add, commit)' '' (Invoke-UndoLines $script:out)
            Has "(sofar) (setup) that commit carries upgrade-06's ledger" (gitout -C $wt show --name-only --format= HEAD) 'upgrade-06@0.20.0'
            Invoke-Steps $p $wt '0.20.0' @('0.20.0-01')
            Same '(sofar) (setup) the version step went through' '' $script:stepLog
            tgit -C $wt add -A; tgit -C $wt commit -qm 'chore(sumela): upgrade to v0.20.0'
        }
        Invoke-Mig $p @('verify', 'upgrade-07'); RcIs "($v) upgrade-07's commit after it verifies upgrade-07" 0
        Invoke-Mig $p @('record', 'upgrade-07', 'done'); RcIs "($v) ...and records" 0
    }

    Write-Host '== t_rebased_before_upgrade03_recorded_names_both_readings'
    # The worktree commits between upgrade-03's run and its record (its ledgers left out), then
    # rebases onto origin/main (an unrelated teammate commit): the rewritten commit reads as one
    # brought in. With upgrade-03 not recorded, the other reading is recording it: record upgrade-03
    # done goes through (its verify sees the apply that ran); the ledgers commit is then the only
    # reading, and once it is made the replayed commit is the upgrade's own change: upgrade-04 runs.
    New-Project "$work/st34" '0.19.0' '' "$work/relst"
    $p = "$work/st34"; $wt = "$work/st34-upgrade"; $mate = "$work/st34-mate"; $origin34 = "$work/st34-origin.git"
    tgit init -q --bare $origin34
    tgit -C $p remote add origin $origin34
    tgit -C $p push -q origin main
    Invoke-Mig $p @('plan', '-Source', $relstSrc, '-Scope', 'repo')
    $script:stepLog = ''
    Invoke-Steps $p $wt '0.20.0' @('upgrade-01', 'upgrade-02')
    Same '(setup) upgrade-01 and upgrade-02 went through' '' $script:stepLog
    Invoke-Mig $p @('run', 'upgrade-03'); RcIs '(setup) upgrade-03 runs' 0
    tgit -C $wt add -A; tgit -C $wt reset -q -- .sumela/migrations-applied; tgit -C $wt commit -qm 'work in progress'
    tgit clone -q $origin34 $mate
    Write-Text "$mate/other.txt" "x`n"; tgit -C $mate add other.txt; tgit -C $mate commit -qm other
    tgit -C $mate push -q origin main
    tgit -C $wt fetch -q origin; tgit -C $wt rebase -q origin/main
    Invoke-Mig $p @('show', 'upgrade-03')
    Has 'the rebased commit, upgrade-03 not recorded: the other reading records upgrade-03' $script:out 'if the upgrade worktree made it after upgrade-03 (the apply) ran (a rebase of the upgrade branch rewrote it), never undo it: record upgrade-03 done'
    Invoke-Mig $p @('record', 'upgrade-03', 'done'); RcIs '...record upgrade-03 done goes through the gate: the apply ran (exit 0)' 0
    Invoke-Mig $p @('show', 'upgrade-04')
    Has '...then the reflog shows the branch at the target before the rebase: the ledgers commit' $script:out 'Undo nothing: a revert would take the upgrade back'
    Lacks '...and no revert' $script:out '--no-commit -X no-renames'
    tgit -C $wt add -- .sumela/migrations-applied/; tgit -C $wt commit -qm 'chore(sumela): ledgers of the upgrade steps so far (v0.20.0)'
    Invoke-Mig $p @('show', 'upgrade-04')
    Lacks '...once it is made, nothing waits' $script:out 'waiting for:'
    Invoke-Mig $p @('run', 'upgrade-04'); RcIs '...and upgrade-04 runs' 0

    Write-Host '== t_put_back_before_the_ledgers_commit'
    # Every step before upgrade-07 is recorded and the worktree commits without its ledgers; then a
    # teammate's older updater's stamp, which overwrote the project's fork, is merged in. The put-back
    # comes first and sends the agent on to the step that waited, never to the push (the ledgers are
    # not committed); the ledgers commit then has the push line, and upgrade-07 verifies.
    New-Project "$work/st35" '0.19.0' '' "$work/relsl"
    $p = "$work/st35"; $wt = "$work/st35-upgrade"; $mate = "$work/st35-mate"; $origin35 = "$work/st35-origin.git"
    Write-Text "$p/scripts/update.sh" "fork update`n"
    tgit -C $p add -A; tgit -C $p commit -qm 'a fork of a SumelaOS script'
    tgit init -q --bare $origin35
    tgit -C $p remote add origin $origin35
    tgit -C $p push -q origin main
    Invoke-Mig $p @('plan', '-Source', $slSrc, '-Scope', 'repo')
    $script:stepLog = ''
    $ids = @((Get-PendingIds).Split(' ') | Where-Object { $_ -cne 'upgrade-07' })
    Invoke-Steps $p $wt '0.20.0' $ids
    Same '(setup) every step before upgrade-07 went through' '' $script:stepLog
    tgit -C $wt add -A; tgit -C $wt reset -q -- .sumela/migrations-applied; tgit -C $wt commit -qm 'chore(sumela): upgrade to v0.20.0'
    tgit clone -q $origin35 $mate
    Write-Text "$mate/scripts/update.sh" "upstream update`n"; Set-Stamp $mate "a teammate's older SumelaOS updater: 0.20.0"
    tgit -C $mate push -q origin main
    tgit -C $wt fetch -q origin; tgit -C $wt merge -q --no-ff --no-edit origin/main
    Invoke-Mig $p @('show', 'upgrade-07'); $sOut = $script:out
    Has 'the put-back while the ledgers are uncommitted' $sOut "Put back the upgrade's copies"
    Lacks '...never sends the agent to push' $sOut 'push it as upgrade-07 says'
    Has '...but on to the step that waited' $sOut 'Then run the step that waited for it again, and go on with the steps.'
    Same 'the printed lines run (checkout, commit)' '' (Invoke-UndoLines $sOut)
    Same '...the fork is back' 'fork update' (Read-Text "$wt/scripts/update.sh").Trim()
    Invoke-Mig $p @('show', 'upgrade-07')
    Has "...then the ledgers commit, which is the upgrade's" $script:out 'commit -m "chore(sumela): ledgers of the upgrade to v0.20.0"'
    Has '...with the push line' $script:out 'Then push it as upgrade-07 says, and verify upgrade-07 again.'
    Same 'the printed lines run (git add, commit)' '' (Invoke-UndoLines $script:out)
    Invoke-Mig $p @('verify', 'upgrade-07'); RcIs '...then upgrade-07 verifies' 0

    Write-Host '== t_own_commit_back_through_a_merge_is_not_a_stamp'
    # The worktree's own VERSION commit without its ledgers is pushed, then amended, then the pushed
    # copy comes back with git pull (a merge): both copies are the worktree's own (its reflog shows
    # each made there). Never a put-back or an undo: the ledgers commit.
    New-Project "$work/st36" '0.19.0' '' "$work/relsl"
    $p = "$work/st36"; $wt = "$work/st36-upgrade"; $origin36 = "$work/st36-origin.git"
    tgit init -q --bare $origin36
    tgit -C $p remote add origin $origin36
    tgit -C $p push -q origin main
    Invoke-Mig $p @('plan', '-Source', $slSrc, '-Scope', 'repo')
    $script:stepLog = ''
    $ids = @((Get-PendingIds).Split(' ') | Where-Object { $_ -cne 'upgrade-07' })
    Invoke-Steps $p $wt '0.20.0' $ids
    Same '(setup) every step before upgrade-07 went through' '' $script:stepLog
    tgit -C $wt add -A; tgit -C $wt reset -q -- .sumela/migrations-applied; tgit -C $wt commit -qm 'chore(sumela): upgrade to v0.20.0'
    tgit -C $wt push -q origin 'HEAD:refs/heads/sumela/upgrade-0.20.0'
    tgit -C $wt commit -q --amend -m 'chore(sumela): upgrade to v0.20.0 (reworded)'
    tgit -C $wt pull -q --no-rebase --no-edit origin sumela/upgrade-0.20.0
    Same '(setup) the pull merged the pushed copy' 2 (@((gitout -C $wt rev-list --parents -n 1 HEAD).Split(' ')).Count - 1)
    Invoke-Mig $p @('show', 'upgrade-07')
    Lacks "the worktree's own commit, back through a merge: no put-back" $script:out 'Put back'
    Lacks '...and no undo' $script:out 'revert'
    Has '...the ledgers commit instead' $script:out 'so it is this procedure''s own. Never undo it.'
    Same 'the printed lines run (git add, commit)' '' (Invoke-UndoLines $script:out)
    Invoke-Mig $p @('verify', 'upgrade-07'); RcIs '...then upgrade-07 verifies' 0

    Write-Host '== t_stamp_committed_on_the_branch_without_a_reflog_gets_the_undo'
    # As t_stamp_committed_on_the_branch_before_the_apply_gets_the_undo, with no branch reflog
    # (core.logAllRefUpdates=false): a squash merge (sq) or a cherry-pick -n (cpn) of a teammate's
    # older updater's stamp, before upgrade-03 is recorded. Only the refs are left, and no other ref
    # holds that commit; upgrade-03 not recorded, it still gets the undo with the early reading,
    # never "Never undo it".
    foreach ($v in @('sq', 'cpn')) {
        New-Project "$work/st37-$v" '0.19.0' '' "$work/relst"
        $p = "$work/st37-$v"; $wt = "$work/st37-$v-upgrade"; $mate = "$work/st37-$v-mate"; $origin37 = "$work/st37-$v-origin.git"
        tgit -C $p config core.logAllRefUpdates false
        tgit init -q --bare $origin37
        tgit -C $p remote add origin $origin37
        tgit -C $p push -q origin main
        Invoke-Mig $p @('plan', '-Source', $relstSrc, '-Scope', 'repo')
        $script:stepLog = ''
        Invoke-Steps $p $wt '0.20.0' @('upgrade-01', 'upgrade-02')
        Same "($v) (setup) upgrade-01 and upgrade-02 went through" '' $script:stepLog
        tgit clone -q $origin37 $mate
        Write-Text "$mate/app.txt" "overwritten by the older updater`n"
        Set-Stamp $mate "a teammate's older SumelaOS updater: 0.20.0"
        $x37 = gitout -C $mate rev-parse HEAD
        tgit -C $mate push -q origin main
        tgit -C $wt fetch -q origin
        if ($v -ceq 'sq') { tgit -C $wt merge -q --squash origin/main; tgit -C $wt commit -qm 'Update from main' }
        else { tgit -C $wt cherry-pick -n $x37; tgit -C $wt commit -qm 'bring main''s change' }
        $reflog37 = gitout -C $wt log -g --format=%gs refs/heads/sumela/upgrade-0.20.0 --
        Same "($v) (setup) the upgrade branch has no reflog" '' $reflog37
        $c37 = gitout -C $wt rev-parse HEAD
        Invoke-Mig $p @('show', 'upgrade-03')
        Has "($v) no reflog, upgrade-03 not recorded: show upgrade-03 prints the undo" $script:out "revert --no-commit -X no-renames $c37"
        Lacks "($v) ...never 'this procedure's own'" $script:out 'Never undo it'
        Has "($v) ...with the early reading" $script:out "before this procedure's apply (upgrade-03, the only step that raises VERSION) was recorded done"
    }

    Write-Host '== t_state_without_start_keeps_none'
    # A state recorded before v0.20.0-rc.2 has no start. The same worktree recorded again (at its
    # path, then moved) records none either: its HEAD already holds the worktree's own commit
    # without the ledgers, which must not become a commit it came with.
    New-Project "$work/st16" '0.19.0' '' "$work/relst"
    $p = "$work/st16"; $wt = "$work/st16-upgrade"
    Invoke-Mig $p @('plan', '-Source', $relstSrc, '-Scope', 'repo')
    $ids = @((Get-PendingIds).Split(' ') | Where-Object { $_ -cne 'upgrade-07' })
    $script:stepLog = ''
    Invoke-Steps $p $wt '0.20.0' $ids
    Same '(setup) every step before upgrade-07 went through' '' $script:stepLog
    tgit -C $wt add -A; tgit -C $wt reset -q -- .sumela/migrations-applied; tgit -C $wt commit -qm 'chore(sumela): upgrade to v0.20.0'
    $stateFile16 = "$p/.sumela/.upgrade/migrate.state"
    Write-Text $stateFile16 ([regex]::Replace((Read-Text $stateFile16), '(?m)^start=.*\n', ''))
    Invoke-Mig $p @('set', "worktree=$wt"); $sOut = $script:out
    RcIs 'a state without start, the same worktree recorded again: set exits 0' 0
    Lacks '...recording no start' (Get-State $p) 'start='
    Lacks '...and printing no undo of the worktree''s own commit' $sOut 'revert'
    Invoke-Mig $p @('verify', 'upgrade-07')
    Lacks '...nor does verify upgrade-07' $script:out 'revert'
    Has '...which prints the ledgers commit' $script:out 'git add -- .sumela/migrations-applied/'
    tgit -C $p worktree move $wt "$work/st16-moved"
    $wt = "$work/st16-moved"
    Invoke-Mig $p @('set', "worktree=$wt")
    RcIs '...then moved and recorded again: set exits 0' 0
    Lacks '...still recording no start' (Get-State $p) 'start='
    Lacks '...and printing no undo' $script:out 'revert'

    Write-Host '== t_trust_origin_local_path_needs_no_env'
    New-Release "$work/relc" '0.20.0' 'v0.20.0' $gen
    $clc = Get-Src "$work/relc"
    $noProto = @{ GIT_ALLOW_PROTOCOL = $null }
    # Invoke-Mig takes $null out of the environment (Set-EnvVar), so the runner sees no GIT_ALLOW_PROTOCOL.
    Set-EnvVar 'SUMELA_TEST_UNSET' 'x'; Set-EnvVar 'SUMELA_TEST_UNSET' $null
    Same '(setup) Set-EnvVar removes a variable on $null' '' ([string][Environment]::GetEnvironmentVariable('SUMELA_TEST_UNSET'))
    New-Project "$work/c1" '0.19.0' '' 'https://example.invalid/x.git'
    Invoke-Mig "$work/c1" @('plan', '-Source', $clc, '-Scope', 'repo', '-TrustOrigin', "$work/relc") $noProto
    RcIs '-TrustOrigin <the local path the clone''s origin records>, no GIT_ALLOW_PROTOCOL: plan exits 0' 0
    Has '...and the state records that path' (Get-State "$work/c1") "url=$work/relc`n"
    Same '...saying once that the user confirmed it' 1 ([regex]::Matches($script:out, 'which the user confirmed').Count)

    Write-Host '== t_local_upstream_asks_for_confirmation'
    New-Project "$work/c2" '0.19.0' '' "$work/relc"
    Invoke-Mig "$work/c2" @('plan', '-Source', $clc, '-Scope', 'repo') $noProto
    RcIs 'a local upstream without -TrustOrigin is refused (exit 1)' 1
    Has '...naming it a local repository' $script:out 'is a local repository'
    Has '...and the confirmation it needs' $script:out 'pass -TrustOrigin'
    Lacks '...upstream.conf names the origin''s own path: no other path is named' $script:out 'another path on disk'
    if (-not [IO.File]::Exists("$work/c2/.sumela/.upgrade/migrate.state")) { Ok '...and nothing is recorded' } else { Bad '...and nothing is recorded' }
    Invoke-Mig "$work/c2" @('plan', '-Source', $clc, '-Scope', 'repo', '-TrustOrigin', "$work/relc") $noProto
    RcIs '...with -TrustOrigin <that path>, plan exits 0' 0
    Lacks '...without a warning: the confirmed path is the upstream' $script:out 'which the user confirmed'

    Write-Host '== t_trust_origin_local_needs_the_exact_path'
    tgit clone -q --bare "$work/relc" "$work/relcx.git"
    tgit clone -q "$work/relcx.git" "$work/clcx"; tgit -C "$work/clcx" -c advice.detachedHead=false checkout -q v0.20.0
    New-Project "$work/c3" '0.19.0' '' 'https://example.invalid/x.git'
    Invoke-Mig "$work/c3" @('plan', '-Source', "$work/clcx", '-Scope', 'repo', '-TrustOrigin', "$work/relcx") $noProto
    RcIs '-TrustOrigin without the .git the clone''s origin has is refused (exit 1)' 1
    Has '...asking for the path exactly as the origin records it' $script:out 'written exactly as the clone''s origin records it'

    Write-Host '== t_trust_origin_asks_the_confirmed_path'
    # The origin matches upstream.conf with a trailing .git folded, but /x and /x.git are two
    # repositories: the tag check asks the path the user confirmed, never upstream.conf's spelling.
    # At that other spelling sits a decoy whose v0.20.0 is another commit.
    function New-Decoy([string]$dir) {
        New-Release $dir '0.20.0' '-' $gen
        Write-Text "$dir/decoy.txt" "decoy`n"; tgit -C $dir add -A; tgit -C $dir commit -qm decoy; tgit -C $dir tag -a -m decoy v0.20.0
    }
    New-Decoy "$work/relc.git"
    New-Project "$work/c7" '0.19.0' '' "$work/relc.git"
    # The refusal names the path the confirmation will make the one asked (the origin's), not
    # upstream.conf's: the user is shown the path the runner then trusts.
    Invoke-MigP $null "$work/c7" @('plan', '-Source', $clc, '-Scope', 'repo')
    RcIs 'upstream.conf names <rel>.git, the origin <rel>, no -TrustOrigin: refused (exit 1)' 1
    Has '...naming the origin''s path as the one to confirm, and upstream.conf''s as another' $script:out "refused: $work/relc is a local repository (.sumela/upstream.conf names $work/relc.git, another path on disk): the tag check asks it"
    Lacks '...never upstream.conf''s path as the one to confirm' $script:out "refused: $work/relc.git is a local repository"
    Test-ProtoLog '...and git is asked nothing' ''
    Invoke-MigP $null "$work/c7" @('plan', '-Source', $clc, '-Scope', 'repo', '-TrustOrigin', "$work/relc")
    RcIs 'upstream.conf names <rel>.git, the origin and -TrustOrigin <rel>: plan exits 0' 0
    Lacks '...not refused by the decoy at <rel>.git' $script:out 'says v0.20.0 is'
    Test-ProtoLog '...git is asked the confirmed path only, over file' "ls-remote https:ssh:git:file $work/relc"
    Has '...warning that the confirmed path is not upstream.conf''s' $script:out "--trust-origin: the clone comes from $work/relc, which the user confirmed (this project's upstream is $work/relc.git)"
    tgit clone -q --bare "$work/relc" "$work/rely.git"; New-Decoy "$work/rely"
    tgit clone -q "$work/rely.git" "$work/cly"; tgit -C "$work/cly" -c advice.detachedHead=false checkout -q v0.20.0
    New-Project "$work/c8" '0.19.0' '' "$work/rely"
    Invoke-MigP $null "$work/c8" @('plan', '-Source', "$work/cly", '-Scope', 'repo', '-TrustOrigin', "$work/rely.git")
    RcIs 'upstream.conf names <rel>, the origin and -TrustOrigin <rel>.git: plan exits 0' 0
    Lacks '...not refused by the decoy at <rel>' $script:out 'says v0.20.0 is'
    Test-ProtoLog '...git is asked the confirmed path only, over file' "ls-remote https:ssh:git:file $work/rely.git"
    Has '...warning that the confirmed path is not upstream.conf''s' $script:out "--trust-origin: the clone comes from $work/rely.git, which the user confirmed (this project's upstream is $work/rely)"
    Has '...and the state records it' (Get-State "$work/c8") "url=$work/rely.git`n"
    # upstream.conf names the origin's path as a file:// URL: one repository, so no other path is
    # named, and the confirmed path needs no warning.
    if ($onWindows) { $furl = "file:///$work/relc" } else { $furl = "file://$work/relc" }
    New-Project "$work/c11" '0.19.0' '' $furl
    Invoke-MigP $null "$work/c11" @('plan', '-Source', $clc, '-Scope', 'repo')
    RcIs 'upstream.conf names file://<rel>, the origin <rel>, not confirmed: refused (exit 1)' 1
    Has '...as a local repository to confirm' $script:out "refused: $work/relc is a local repository"
    Lacks '...naming no other path (file://<rel> and <rel> are one)' $script:out 'another path on disk'
    Invoke-MigP $null "$work/c11" @('plan', '-Source', $clc, '-Scope', 'repo', '-TrustOrigin', "$work/relc")
    RcIs 'upstream.conf names file://<rel>, the origin and the confirmed path <rel>: plan exits 0' 0
    Same '...without a warning: the confirmed path is the upstream''s' 0 ([regex]::Matches($script:out, 'which the user confirmed').Count)

    Write-Host '== t_env_protocol_list_is_intersected'
    New-Project "$work/c4" '0.19.0' '' "$work/relc"
    Invoke-Mig "$work/c4" @('plan', '-Source', $clc, '-Scope', 'repo') @{ GIT_ALLOW_PROTOCOL = 'ext:https:ssh:git' }
    RcIs 'GIT_ALLOW_PROTOCOL=ext:https:ssh:git and an unconfirmed local upstream: refused (exit 1)' 1
    Has '...file is not allowed (ext is dropped)' $script:out 'is a local repository'

    Write-Host '== t_reclone_from_a_confirmed_local_path'
    Remove-Tree $clc
    Invoke-Mig "$work/c1" @('plan', '-Scope', 'repo') $noProto
    RcIs 'the recorded local clone is missing: plan clones it again over git''s file transport (exit 0)' 0
    Has '...saying so' $script:out "cloning $work/relc at v0.20.0 again"

    Write-Host '== t_git_receives_the_narrowed_protocol_list'
    # What git is handed: GIT_ALLOW_PROTOCOL within https, ssh, git and file (ext and fd never),
    # file only for the confirmed local path: for its tag check, and when its clone is made again.
    New-Release "$work/relp" '0.20.0' 'v0.20.0' $gen
    $clp = Get-Src "$work/relp"
    New-Project "$work/c9" '0.19.0' '' 'https://example.invalid/x.git'
    Invoke-MigP 'ext:fd:https:ssh' "$work/c9" @('plan', '-Source', $clp, '-Scope', 'repo', '-TrustOrigin', "$work/relp")
    RcIs 'GIT_ALLOW_PROTOCOL=ext:fd:https:ssh, a confirmed local path: plan exits 0' 0
    Test-ProtoLog '...the tag check gets https:ssh and file, never ext or fd' "ls-remote https:ssh:file $work/relp"
    Remove-Tree $clp
    Invoke-MigP 'ext:fd:https:ssh' "$work/c9" @('plan', '-Scope', 'repo')
    RcIs '...its clone missing, plan clones it again (exit 0)' 0
    Test-ProtoLog '...with https:ssh and file, never ext or fd' "clone https:ssh:file $work/relp"
    Invoke-MigP 'ext' "$work/c9" @('plan', '-Source', $clp, '-Scope', 'repo', '-TrustOrigin', "$work/relp")
    RcIs 'GIT_ALLOW_PROTOCOL=ext alone: refused (exit 1)' 1
    Has '...it allows none of the four' $script:out 'refused: GIT_ALLOW_PROTOCOL allows none of https, ssh, git, file'
    Test-ProtoLog '...and git is asked nothing' ''
    Remove-Tree $clp
    Invoke-MigP 'ext' "$work/c9" @('plan', '-Scope', 'repo')
    RcIs '...nor is a missing clone made again (exit 1)' 1
    Has '...for the same reason' $script:out 'refused: GIT_ALLOW_PROTOCOL allows none of https, ssh, git, file'
    Test-ProtoLog '...and git clones nothing' ''
    # Seen from git's own side, where no logging git can stand in (PowerShell on Windows runs no
    # shell script): an ext:: upstream with ext in the environment, and git refuses that transport.
    tgit clone -q -- "$work/relp" "$work/clext"; tgit -C "$work/clext" -c advice.detachedHead=false checkout -q v0.20.0
    tgit -C "$work/clext" config remote.origin.url 'ext::false'
    New-Project "$work/c10" '0.19.0' '' 'ext::false'
    Invoke-Mig "$work/c10" @('plan', '-Source', "$work/clext", '-Scope', 'repo') @{ GIT_ALLOW_PROTOCOL = 'ext:https:ssh:git' }
    RcIs 'an ext:: upstream, ext in GIT_ALLOW_PROTOCOL: refused (exit 1)' 1
    Has '...git refuses the transport: ext never reaches it' $script:out 'transport ''ext'' not allowed'
    Has '...and the runner names what it could not ask' $script:out 'refused: cannot ask ext::false for v0.20.0'

    Write-Host '== t_candidate_needs_a_detached_head'
    New-Release "$work/relrc" '0.20.0' 'v0.20.0-rc.1' $gen; New-Project "$work/cr1" '0.19.0' '' "$work/relrc"
    tgit clone -q "$work/relrc" "$work/crb"
    Invoke-Mig "$work/cr1" @('plan', '-Source', "$work/crb", '-Scope', 'repo')
    RcIs 'an annotated candidate at the tip of the checked-out branch is refused (exit 1)' 1
    Has '...naming the branch' $script:out 'is on the branch main'
    Has '...and the checkout on purpose' $script:out 'checkout v0.20.0-rc.1'
    if (-not [IO.File]::Exists("$work/cr1/.sumela/.upgrade/migrate.state")) { Ok '...and nothing is recorded' } else { Bad '...and nothing is recorded' }
    tgit -C "$work/crb" -c advice.detachedHead=false checkout -q v0.20.0-rc.1
    Invoke-Mig "$work/cr1" @('plan', '-Source', "$work/crb", '-Scope', 'repo')
    RcIs '...checked out (detached) at it, it is accepted' 0

    Write-Host '== t_shallow_candidate_clone_refused'
    New-Project "$work/cr2" '0.19.0' '' "$work/relrc"
    $rcUrl = 'file://' + "$work/relrc"; if ($onWindows) { $rcUrl = 'file:///' + "$work/relrc" }
    tgit clone -q --depth 1 --branch v0.20.0-rc.1 $rcUrl "$work/crs"
    Invoke-Mig "$work/cr2" @('plan', '-Source', "$work/crs", '-Scope', 'repo')
    RcIs 'a shallow clone at a candidate is refused (exit 1)' 1
    Has '...asking for a full clone' $script:out 'full clone'
    if (-not [IO.File]::Exists("$work/cr2/.sumela/.upgrade/migrate.state")) { Ok '...and nothing is recorded' } else { Bad '...and nothing is recorded' }

    Write-Host '== t_superseded_candidate_refused'
    New-Release "$work/relrc3" '0.20.0' 'v0.20.0-rc.1' $gen; New-Project "$work/cr3" '0.19.0' '' "$work/relrc3"
    $cr3 = Get-Src "$work/relrc3"
    Write-Text "$work/relrc3/later.txt" "later`n"; tgit -C "$work/relrc3" add -A; tgit -C "$work/relrc3" commit -qm later
    tgit -C "$work/relrc3" tag -a -m final v0.20.0
    Invoke-Mig "$work/cr3" @('plan', '-Source', $cr3, '-Scope', 'repo')
    RcIs 'the origin''s v0.20.0 is a later commit: the candidate is refused (exit 1)' 1
    Has '...as superseded' $script:out 'is superseded'
    if (-not [IO.File]::Exists("$work/cr3/.sumela/.upgrade/migrate.state")) { Ok '...and nothing is recorded' } else { Bad '...and nothing is recorded' }
    tgit -C "$work/relrc3" tag -d v0.20.0; tgit -C "$work/relrc3" tag -a -m final v0.20.0 'v0.20.0-rc.1^{commit}'
    Invoke-Mig "$work/cr3" @('plan', '-Source', $cr3, '-Scope', 'repo')
    RcIs 'the origin''s v0.20.0 is the same commit the clone lacks a tag for: refused (exit 1)' 1
    Has '...saying to fetch it' $script:out 'fetch --tags'
    if (-not [IO.File]::Exists("$work/cr3/.sumela/.upgrade/migrate.state")) { Ok '...and nothing is recorded' } else { Bad '...and nothing is recorded' }

    Write-Host '== t_canary_state_not_continued'
    New-Release "$work/relrc4" '0.20.0' 'v0.20.0-rc.1' $gen
    $cr4 = Get-Src "$work/relrc4"
    foreach ($n in @('cr4', 'cr5')) {
        New-Project "$work/$n" '0.19.0' '' "$work/relrc4"
        Invoke-Mig "$work/$n" @('plan', '-Source', $cr4, '-Scope', 'repo')
        $script:stepLog = ''
        Invoke-Steps "$work/$n" "$work/$n-upgrade" '0.20.0' ((Get-PendingIds).Split(' '))
        Same "(setup) the canary from the candidate runs every step ($n)" '' $script:stepLog
    }
    Has '(setup) the canary''s state records its procedural step' (Get-State "$work/cr4") 'procedural=upgrade-07@0.20.0:done'
    tgit -C "$work/relrc4" tag -a -m final v0.20.0 'v0.20.0-rc.1^{commit}'
    tgit -C $cr4 fetch -q --tags origin
    Invoke-Mig "$work/cr4" @('plan', '-Source', $cr4, '-Scope', 'repo')
    RcIs 'the release on the same commit: the canary''s state is not continued while its worktree exists (exit 1)' 1
    Has '...saying a canary is discarded' $script:out 'a canary is discarded'
    Invoke-Mig "$work/cr4" @('rollback', 'upgrade-01', '-ConfirmedByUser')
    RcIs '...upgrade-01''s rollback abandons it' 0
    Lacks '...and drops the procedural steps with the worktree' (Get-State "$work/cr4") 'procedural='
    Invoke-Mig "$work/cr4" @('plan', '-Source', $cr4, '-Scope', 'repo')
    RcIs '...then plan -Source starts from the release (exit 0)' 0
    Has '...with upgrade-07 pending' (Get-PendingIds) 'upgrade-07'
    tgit -C "$work/cr5" worktree remove --force "$work/cr5-upgrade"
    Invoke-Mig "$work/cr5" @('plan', '-Source', $cr4, '-Scope', 'repo')
    RcIs 'a canary whose worktree was removed by hand: plan -Source starts fresh (exit 0)' 0
    Has '...with upgrade-07 pending' (Get-PendingIds) 'upgrade-07'

    Write-Host '== t_new_worktree_clears_procedural_steps'
    New-Project "$work/cr6" '0.19.0' '' "$work/relst"
    Invoke-Mig "$work/cr6" @('plan', '-Source', $relstSrc, '-Scope', 'repo')
    $script:stepLog = ''
    Invoke-Steps "$work/cr6" "$work/cr6-upgrade" '0.20.0' ((Get-PendingIds).Split(' '))
    Has '(setup) the procedural step is recorded' (Get-State "$work/cr6") 'procedural=upgrade-07@0.20.0:done'
    tgit -C "$work/cr6" worktree remove --force "$work/cr6-upgrade"; tgit -C "$work/cr6" branch -q -D sumela/upgrade-0.20.0
    tgit -C "$work/cr6" worktree add -q --no-track -b sumela/upgrade-0.20.0 "$work/cr6-again" main
    Invoke-Mig "$work/cr6" @('set', "worktree=$work/cr6-again")
    Has 'set worktree= naming another worktree clears the recorded procedural steps' $script:out 'cleared'
    Lacks '...from the state' (Get-State "$work/cr6") 'procedural='
    Invoke-Mig "$work/cr6" @('plan', '-Source', $relstSrc, '-Scope', 'repo')
    Has '...so upgrade-07 is pending again' (Get-PendingIds) 'upgrade-07'
    # The same path again: the worktree removed by hand, made again where it was (upgrade-01's
    # default path), then set worktree=<that path>: its recorded procedural steps did nothing in the new one.
    New-Project "$work/cr7" '0.19.0' '' "$work/relst"
    Invoke-Mig "$work/cr7" @('plan', '-Source', $relstSrc, '-Scope', 'repo')
    $script:stepLog = ''
    Invoke-Steps "$work/cr7" "$work/cr7-upgrade" '0.20.0' ((Get-PendingIds).Split(' '))
    Same '(setup, same path) every step went through' '' $script:stepLog
    Has '(setup, same path) the procedural step is recorded' (Get-State "$work/cr7") 'procedural=upgrade-07@0.20.0:done'
    tgit -C "$work/cr7" worktree remove --force "$work/cr7-upgrade"; tgit -C "$work/cr7" branch -q -D sumela/upgrade-0.20.0
    tgit -C "$work/cr7" worktree add -q --no-track -b sumela/upgrade-0.20.0 "$work/cr7-upgrade" main
    Invoke-Mig "$work/cr7" @('set', "worktree=$work/cr7-upgrade")
    RcIs 'set worktree= naming the recorded path again exits 0' 0
    Has '...clears the recorded procedural steps too' $script:out 'cleared, so they run again in this one'
    Lacks '...from the state' (Get-State "$work/cr7") 'procedural='
    Invoke-Mig "$work/cr7" @('plan', '-Source', $relstSrc, '-Scope', 'repo')
    Has '...so upgrade-07 is pending again' (Get-PendingIds) 'upgrade-07'
    Lacks '...and no longer listed as recorded' $script:out 'recorded: upgrade-07'
    Lacks '...and plan does not call the repo steps done' $script:out 'every repo step is recorded'

    # --- R1-32 (v0.20.1): platform steps, upgrade-07's rollback, stamps and canaries of an earlier version ---
    Write-Host '== t_platform_windows_step'
    $pfFull = "id: 0.21.0-01`ntitle: T`nscope: developer`nwhen: first-session`nconsent: confirm`nrun: bash scripts/x.sh`nverify: bash scripts/x.sh --check`nexpect: exit0"
    $pfd = "$work/pf-lint"
    function Test-PfLint([string]$label, [int]$want, [string]$text, [string]$line, [string]$full = $pfFull) {
        Write-Text "$pfd/0.21.0.md" (Get-Block ($full + "`n" + $line))
        Invoke-Mig $repoRoot @('lint', "$pfd/0.21.0.md"); RcIs "$label -> exit $want" $want; Has '...saying so' $script:out $text
    }
    Test-PfLint '#@ platform: windows lints clean' 0 '0.21.0.md: ok (1 step)' '#@ platform: windows'
    Test-PfLint 'a plain platform: key' 4 'write platform as #@ platform: windows' 'platform: windows'
    Test-PfLint 'another platform' 4 'platform takes only windows, not darwin' '#@ platform: darwin'
    Test-PfLint 'an unknown #@ key' 4 'unknown key #@ flavour' '#@ flavour: x'
    Test-PfLint 'an older key on a #@ line' 4 'until is written without #@' '#@ until: 0.22.0'
    Test-PfLint 'platform on a repo step' 4 'platform is for developer steps only' '#@ platform: windows' ($pfFull.Replace('scope: developer', 'scope: repo').Replace('when: first-session', 'when: post-update'))
    Write-Text "$work/pf-notes/0.20.0.md" ((Get-StepBlock '0.20.0-01' 'developer' 'first-session' @('#@ platform: windows', '#@ a-later-key: x')) + (Get-StepBlock '0.20.0-02' 'developer' 'first-session'))
    New-Project "$work/pf" '0.20.0' "$work/pf-notes"
    if ($onWindows) { Skip 'the step off Windows' }
    else {
        Invoke-Mig "$work/pf" @('plan', '-Scope', 'developer')
        RcIs 'off Windows: plan reads the notes, a #@ key it does not know included' 0
        Same '...the Windows step is not listed' '0.20.0-02' (Get-PendingIds)
        Invoke-Mig "$work/pf" @('status', '-Scope', 'developer'); Same '...nor counted' 'pending_developer=1' $script:out
        Invoke-Mig "$work/pf" @('show', '0.20.0-01'); Has '...show says why' $script:out 'status: not for this machine (platform windows'
        Invoke-Mig "$work/pf" @('run', '0.20.0-01'); RcIs '...run refuses it' 1; Has '...with the reason' $script:out 'is not for this machine'
    }
    $envWin = @{}; if (-not $onWindows) { $envWin = @{ OS = 'Windows_NT'; LOCALAPPDATA = "$work/pf-lad" }; [void][IO.Directory]::CreateDirectory("$work/pf-lad") }
    Invoke-Mig "$work/pf" @('status', '-Scope', 'developer') $envWin; Same 'on Windows it is counted' 'pending_developer=2' $script:out
    Invoke-Mig "$work/pf" @('show', '0.20.0-01') $envWin; Has '...and pending' $script:out 'status: pending'

    # A release history of three versions: scripts/fork.sh and scripts/plain.sh change in each (see
    # the bash suite). The project forks fork.sh at v0.19.0.
    $schL = 'docs/second-brain/wiki/_SCHEMA.md'; $schT = 'docs/second-brain/template/wiki/_SCHEMA.md'
    function Write-Rel3([string]$dir, [string]$v) {
        Write-Text "$dir/.sumela/VERSION" "$v`n"; Write-Text "$dir/scripts/fork.sh" "fork.sh of $v`n"; Write-Text "$dir/scripts/plain.sh" "plain.sh of $v`n"
        # as an older updater leaves it: the template, and its copy over a live _SCHEMA.md
        Write-Text "$dir/$schT" "template of $v`n"; if ([IO.File]::Exists("$dir/$schL")) { Write-Text "$dir/$schL" "template of $v`n" }
    }
    function Set-Live3([string]$dir, [string]$text) { Write-Text "$dir/$schL" "$text`n"; Save-All $dir 'the live _SCHEMA.md' }
    function Save-All([string]$dir, [string]$msg) { tgit -C $dir add -A; tgit -C $dir commit -qm $msg }
    $u3 = "$work/rel3"; [void][IO.Directory]::CreateDirectory($u3); tgit init -q $u3
    Write-Tools $u3; Write-Text "$u3/.gitattributes" "*.sh text eol=lf`n*.ps1 text eol=lf`n"
    foreach ($v in @('0.18.0', '0.19.0', '0.20.0', '0.20.1')) {
        Write-Rel3 $u3 $v
        if ($v -ceq '0.20.1') {
            Write-Generic "$u3/scripts/sumela-migrations"
            Write-Text "$u3/scripts/sumela-migrations/0.20.0.md" (Get-StepBlock '0.20.0-01' 'repo' 'post-update')
            Write-Text "$u3/scripts/sumela-migrations/0.20.1.md" (Get-StepBlock '0.20.1-01' 'repo' 'post-update')
        }
        Save-All $u3 "release $v"; tgit -C $u3 tag -a -m "release $v" "v$v"
    }
    $u3Src = Get-Src $u3
    function New-Project3([string]$dir) {
        New-Project $dir '0.19.0' '' $u3
        Write-Rel3 $dir '0.19.0'; Write-Text "$dir/scripts/fork.sh" "the project fork`n"; Save-All $dir 'SumelaOS 0.19.0 with a fork'
    }
    function Add-Worktree3([string]$p) {
        tgit -C $p worktree add -q --no-track -b sumela/upgrade-0.20.1 "$p-upgrade" main
        Invoke-Mig $p @('set', 'prefix=sumela/', 'base=main', "worktree=$p-upgrade")
    }

    Write-Host '== t_stamp_below_the_target'
    $p = "$work/sb1"; New-Project3 $p; $forked = gitout -C $p rev-parse HEAD
    Write-Rel3 $p '0.20.0'; Save-All $p 'an older updater: 0.20.0'; $sb = (gitout -C $p rev-parse HEAD).Substring(0, 12)
    Invoke-Mig $p @('plan', '-Source', $u3Src, '-Scope', 'repo')
    RcIs 'an install an older updater stamped below the release plans' 0
    Has '...from the version before that commit' (Get-State $p) 'from=0.19.0'
    Has '...so that version''s own repo steps are listed' (' ' + (Get-PendingIds) + ' ') ' 0.20.0-01 '
    Has '...it names the overwritten fork' $script:out "ATTENTION: commit $sb raised VERSION from v0.19.0 to v0.20.0 without this procedure"
    Has '...by its path only, not the file it just updated' $script:out 'the project had changed: scripts/fork.sh. Those'
    Add-Worktree3 $p
    RcIs 'set worktree= goes through' 0
    Has '...and prints the recovery command, from that commit''s parent' $script:out "-RecoverForks -From $forked"
    Lacks '...never a revert' $script:out '--no-commit -X no-renames'
    Has '...the start version stays the one before the commit' (Get-State $p) 'from=0.19.0'
    Invoke-Mig $p @('show', 'upgrade-02'); Has 'show upgrade-02 repeats it as a note' $script:out "note: commit $sb"
    Invoke-Mig $p @('record', 'upgrade-01', 'done'); RcIs '...which holds no step back: upgrade-01 records' 0
    Invoke-Mig $p @('run', 'upgrade-02'); RcIs '...and upgrade-02 runs' 0
    Write-Text "$p-upgrade/scripts/fork.sh" "the project fork, on 0.20.0`n"; tgit -C "$p-upgrade" add scripts/fork.sh; tgit -C "$p-upgrade" commit -qm 'bring the fork back'
    Invoke-Mig $p @('plan', '-Scope', 'repo'); Lacks 'once the fork is back, the note is gone' $script:out 'the project had changed'

    Write-Host '== t_no_stamp_below_the_target'
    [void][IO.Directory]::CreateDirectory("$work/sb2"); tgit init -q "$work/sb2"; Write-Text "$work/sb2/app.txt" "app`n"; Save-All "$work/sb2" 'the project before SumelaOS'
    Write-Text "$work/sb2/.sumela/upstream.conf" "$u3`n"; Write-Rel3 "$work/sb2" '0.20.0'; Save-All "$work/sb2" 'set up SumelaOS 0.20.0'
    New-Project3 "$work/sb3"; Write-Rel3 "$work/sb3" '0.20.0'; Write-Text "$work/sb3/.sumela/migrations-applied/upgrade-03@0.20.0" "status: done`n"; Save-All "$work/sb3" 'upgrade to v0.20.0'
    foreach ($v in @('sb2', 'sb3')) {
        Invoke-Mig "$work/$v" @('plan', '-Source', $u3Src, '-Scope', 'repo')
        RcIs "($v) plan exits 0" 0; Has "($v) ...from v0.20.0" (Get-State "$work/$v") 'from=0.20.0'
        Lacks "($v) ...no warning" $script:out 'ATTENTION'; Lacks "($v) ...no commit outside the procedure" $script:out 'without this procedure'
        Lacks "($v) ...none of v0.20.0's own repo steps" (' ' + (Get-PendingIds) + ' ') ' 0.20.0-01 '
        Add-Worktree3 "$work/$v"; Lacks "($v) ...nor from set" $script:out 'ATTENTION'
    }
    New-Project3 "$work/sb4"; Write-Rel3 "$work/sb4" '0.20.0'; Write-Text "$work/sb4/scripts/fork.sh" "the project fork`n"; Save-All "$work/sb4" 'update.sh 0.20.0, the fork kept'
    Invoke-Mig "$work/sb4" @('plan', '-Source', $u3Src, '-Scope', 'repo')
    Has '(sb4) a pass that kept the fork: v0.20.0''s repo steps are planned' (Get-State "$work/sb4") 'from=0.19.0'
    Lacks '(sb4) ...and nothing warns' $script:out 'ATTENTION'

    Write-Host '== t_stamp_below_the_target_over_the_live_schema'
    foreach ($v in @('only', 'both', 'same', 'older')) {
        $p = "$work/sc-$v"; New-Project3 $p
        $text = 'the project''s schema'; if ($v -ceq 'same') { $text = 'template of 0.19.0' } elseif ($v -ceq 'older') { $text = 'template of 0.18.0' }
        Set-Live3 $p $text
        if ($v -cne 'both') { Write-Text "$p/scripts/fork.sh" "fork.sh of 0.19.0`n"; Save-All $p 'no other fork' }
        $forked = gitout -C $p rev-parse HEAD; Write-Rel3 $p '0.20.0'; Save-All $p 'an older updater: 0.20.0'
        Invoke-Mig $p @('plan', '-Source', $u3Src, '-Scope', 'repo'); RcIs "($v) plan exits 0" 0
        if ($v -ceq 'only') {
            Has '(only) the overwritten live _SCHEMA.md is named' $script:out "the project had changed: $schL. Those"
            Add-Worktree3 $p; Has '(only) ...with the command that brings it back' $script:out "-RecoverForks -From $forked"
        } elseif ($v -ceq 'both') { Has '(both) it is named beside the other fork' $script:out "the project had changed: $schL, scripts/fork.sh. Those" }
        else { Lacks "($v) a live file that is a release's template: no warning" $script:out 'ATTENTION' }
    }

    Write-Host '== t_stamp_on_the_base_merged_without_a_pull'
    foreach ($v in @('lost', 'schema', 'clean')) {
        $p = "$work/mg-$v"; New-Project3 $p
        if ($v -ceq 'schema') { Write-Text "$p/scripts/fork.sh" "fork.sh of 0.19.0`n"; Set-Live3 $p 'the project''s schema' }
        Invoke-Mig $p @('plan', '-Source', $u3Src, '-Scope', 'repo'); $script:stepLog = ''
        Invoke-Steps $p "$p-upgrade" '0.20.1' ((Get-PendingIds).Split(' ')); Same "($v) (setup) every step went through" '' $script:stepLog
        $before = gitout -C $p rev-parse HEAD
        if ($v -cne 'clean') { Write-Rel3 $p '0.20.1' } else { Write-Text "$p/.sumela/VERSION" "0.20.1`n" }
        Save-All $p 'an older updater: 0.20.1'
        tgit -C $p merge -q --no-edit sumela/upgrade-0.20.1
        Invoke-Mig $p @('plan', '-Scope', 'repo')
        Has "($v) plan completes the upgrade" $script:out 'the upgrade to v0.20.1 is complete'
        if ($v -ceq 'lost') {
            Has '(lost) ...after naming the fork the merge lost' $script:out 'the project had changed: scripts/fork.sh. Those'
            Has '(lost) ...with the recovery command' $script:out "-RecoverForks -From $before"
        } elseif ($v -ceq 'schema') { Has '(schema) ...after naming the live _SCHEMA.md the merge lost' $script:out "the project had changed: $schL. Those" }
        else { Lacks '(clean) ...with no warning where no fork was lost' $script:out 'ATTENTION' }
    }

    function Add-StampedOrigin([string]$p) {
        # a teammate's older updater, 0.20.1, on origin/main; then the worktree rebases onto it
        tgit clone -q "$p-origin.git" "$p-mate"; Write-Rel3 "$p-mate" '0.20.1'; Save-All "$p-mate" 'an older updater: 0.20.1'; tgit -C "$p-mate" push -q origin main
        tgit -C "$p-upgrade" fetch -q origin; tgit -C "$p-upgrade" rebase -q origin/main
    }
    Write-Host '== t_stamp_rebased_under_an_unledgered_commit'
    $p = "$work/rs"; $wt = "$p-upgrade"; New-Project3 $p
    tgit init -q --bare "$p-origin.git"; tgit -C $p remote add origin "$p-origin.git"; tgit -C $p push -q origin main
    Invoke-Mig $p @('plan', '-Source', $u3Src, '-Scope', 'repo'); $script:stepLog = ''
    Invoke-Steps $p $wt '0.20.1' @('upgrade-01', 'upgrade-02', 'upgrade-03'); Same '(setup) the apply is recorded' '' $script:stepLog
    tgit -C $wt add -A; tgit -C $wt reset -q -- .sumela/migrations-applied; tgit -C $wt commit -qm 'work in progress'
    Add-StampedOrigin $p
    Same '(setup) the rebase took the stamp''s copy of the fork' 'fork.sh of 0.20.1' (Read-Text "$wt/scripts/fork.sh").Trim()
    Invoke-Mig $p @('show', 'upgrade-04'); Lacks 'no revert is printed' $script:out '--no-commit -X no-renames'
    Has '...but the checkout of the upgrade''s copies' $script:out 'checkout --no-overlay'
    Same '...which runs' '' (Invoke-UndoLines $script:out)
    Same '...and brings the fork back' 'the project fork' (Read-Text "$wt/scripts/fork.sh").Trim()
    Invoke-Mig $p @('show', 'upgrade-04'); Lacks 'then no revert either' $script:out '--no-commit -X no-renames'
    Has '...but the commit of the ledgers' $script:out 'Undo nothing: a revert would take the upgrade back'
    Same '...which runs' '' (Invoke-UndoLines $script:out)
    Invoke-Mig $p @('run', 'upgrade-04'); RcIs '...and upgrade-04 runs' 0
    Same '...VERSION is the target''s' '0.20.1' (Read-Text "$wt/.sumela/VERSION").Trim()

    Write-Host '== t_stamp_without_a_reflog_names_only_forks'
    $p = "$work/nr"; New-Project3 $p; Set-Live3 $p 'template of 0.19.0'; tgit -C $p config core.logAllRefUpdates false
    tgit init -q --bare "$p-origin.git"; tgit -C $p remote add origin "$p-origin.git"; tgit -C $p push -q origin main
    Invoke-Mig $p @('plan', '-Source', $u3Src, '-Scope', 'repo'); $script:stepLog = ''
    Invoke-Steps $p "$p-upgrade" '0.20.1' ((Get-PendingIds).Split(' ')); Same '(setup) every step went through' '' $script:stepLog
    Add-StampedOrigin $p
    Invoke-Mig $p @('plan', '-Scope', 'repo')
    Has 'without a reflog the note names the fork alone, not a file the stamp only updated' $script:out 'cannot tell which of scripts/fork.sh held a fork'
    Has '...and the command that plans its recovery' $script:out '-RecoverForks -From '

    Write-Host '== t_merged_canary_is_named'
    function New-Canary([string]$dir, [string]$commit) {
        New-Project $dir '0.20.0' '' $u3
        Write-Text "$dir/.sumela/migrations-applied/upgrade-03@0.20.0" "status: done`nat: x`nversion: 0.20.0`nsource: v0.20.0-rc.1 $commit`n"; Save-All $dir 'canary merged'
    }
    New-Canary "$work/cn1" '0123456789abcdef0123456789abcdef01234567'; Invoke-Mig "$work/cn1" @('plan', '-Source', $u3Src, '-Scope', 'repo')
    RcIs 'an upgrade from a merged canary plans' 0; Has '...and names the candidate' $script:out 'came from the release candidate v0.20.0-rc.1'
    New-Canary "$work/cn2" (gitout -C $u3 rev-parse 'v0.20.0^{commit}'); Invoke-Mig "$work/cn2" @('plan', '-Source', $u3Src, '-Scope', 'repo')
    RcIs '(the candidate that became the release) plan exits 0' 0; Lacks '...and says nothing' $script:out 'release candidate'
    Write-Text "$work/cn1/.sumela/upstream.conf" "$work/relst`n"; Save-All "$work/cn1" 'upstream'; [IO.File]::Delete("$work/cn1/.sumela/.upgrade/migrate.state")
    Invoke-Mig "$work/cn1" @('plan', '-Source', $relstSrc, '-Scope', 'repo')
    Has 'at the release''s own version: still no repo step' $script:out 'already at v0.20.0'
    Has '...but the candidate is named, with the command that brings the release''s files' $script:out '-Plan -Force'

    Write-Host '== t_upgrade07_rollback_undoes_the_upgrade_commit'
    # The line is the shipped one (upgrade.md): the synthetic procedure above copies it.
    function Get-Rb07([string]$text) { return [regex]::Match($text.Replace("`r", ''), '(?s)\nid: upgrade-07\n.*?\nrollback: ([^\n]*)').Groups[1].Value }
    Same 'the suite runs the shipped rollback line' (Get-Rb07 (Read-Text "$repoRoot/scripts/sumela-migrations/upgrade.md")) (Get-Rb07 $genericNotes)
    foreach ($v in @('above', 'merge')) {
        $p = "$work/r7-$v"; $wt = "$p-upgrade"; New-Project $p '0.19.0' '' "$work/relst"
        Invoke-Mig $p @('plan', '-Source', $relstSrc, '-Scope', 'repo'); $script:stepLog = ''
        Invoke-Steps $p $wt '0.20.0' ((Get-PendingIds).Split(' ')); Same "($v) (setup) every step went through" '' $script:stepLog
        $r7 = gitout -C $wt rev-parse 'HEAD^'
        if ($v -ceq 'above') { Write-Text "$wt/later.txt" "later`n"; Save-All $wt 'put back a file' }
        else { Write-Text "$p/base.txt" "base`n"; Save-All $p 'a teammate''s change'; tgit -C $wt merge -q --no-edit main }
        $tip = gitout -C $wt rev-parse HEAD
        Invoke-Mig $p @('rollback', 'upgrade-07', '-ConfirmedByUser')
        if ($v -ceq 'above') {
            RcIs 'a commit above the upgrade commit: the rollback runs' 0
            Same '...back to the upgrade commit''s parent' $r7 (gitout -C $wt rev-parse HEAD)
            Has '...it names the commit it took off with it' $script:out (gitout -C $wt log -1 '--format=%h %s' $tip)
            Has '...and the tip that still holds it' $script:out "$tip still holds them"
            Has '...with the later change kept, staged' (gitout -C $wt diff --cached --name-only) 'later.txt'
        } else {
            RcIs 'a merge above the upgrade commit: the rollback refuses' 1
            Has '...saying why' $script:out 'a merge sits on the upgrade commit'
            Same '...and moves nothing' $tip (gitout -C $wt rev-parse HEAD)
            Has '...the step stays recorded' (Get-State $p) 'upgrade-07@0.20.0:done'
        }
    }
} catch {
    # A step that throws (a fixture git command, a delete) ends the suite here, reported as a
    # failure with its line, and the result is still printed below.
    Bad "the suite stopped at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)"
} finally {
    foreach ($n in $savedEnv.Keys) { Set-EnvVar $n $savedEnv[$n] }
    try { Remove-Tree $work } catch { Write-Host "  NOTE  could not remove $work ($($_.Exception.Message))" }
}

Write-Host ''
Write-Host "Result: $($script:pass) passed, $($script:fail) failed"
if ($script:fail -gt 0) { exit 1 }
exit 0
