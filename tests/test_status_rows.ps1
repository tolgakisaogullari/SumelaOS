# tests/test_status_rows.ps1 - the rows scripts/status.ps1 gained in v0.20.0, the PowerShell twin (R1-11).
#
# The Windows-native half of tests/test_status_rows.sh: the same cases against scripts/status.ps1.
#   t_pending_counts_status_line_only (5 IMP-*.md files, 3 pending -> 3; CRLF; README.md never
#   counted), t_partial_upgrade_attention (written by Write-SumelaRecord; pending_rerun, the
#   updater's exit 6, is attention too; complete is ok, unreadable is info), t_pending_steps_info (sumela-migrate.ps1 status; exit code unchanged;
#   status writes nothing), t_parity_attention_names_fixer (sumela-registry-parity.ps1 -Check;
#   unparseable-only names the hand fix), t_exit_code_unchanged_on_clean_fixture,
#   t_governance_mode_as_setup_writes_it (the line setup renders from AGENTS.md.template is read,
#   a plain governance: solo too, and no line gives the whole not-declared line with its section
#   sign, as the bash twin prints it),
#   t_advice_names_the_running_host (status.ps1's host selection evaluated for PSEdition Desktop,
#   Core and none; no advice line names a host of its own; the cases above pin the form for the
#   host this suite runs on), t_bracketed_path (every scripts/*.ps1 entry point carries the 5.1
#   start-directory guard, status.ps1's text, before any location read; an install whose path
#   holds [ ] is found and reads clean, also from where Windows PowerShell 5.1 starts in such a
#   directory; every row status.ps1 reads through -LiteralPath finds its file there),
#   t_start_directory (started where 5.1 leaves it, simulated on every host: from its program
#   directory for [ ] that matches nothing and for a directory named con, from the one other
#   directory [ ] matches, an install itself, and from the drive's root for [ ] that matches
#   several; status.ps1, named by its full path or relative to the install, reads the install it
#   was started in, and under 5.1 the plain start is the real case; on Windows a directory named
#   con may instead stop it with exit 1, naming the directory; where [ ] matches one other
#   install, the copy of status.ps1 that 5.1 runs there stops with exit 1, naming both copies,
#   before it reads any install: simulated on every host (under pwsh 7 with that copy's edition
#   test taken out), and under 5.1 every start of that case; called from a session elsewhere it
#   keeps that location, also when that session was started on another status.ps1 whose path
#   holds [ ], and under pwsh 7 also when that path, read as a pattern, matches it; a start
#   directory it cannot go back to stops it with exit 1). R1-29: t_second_brain_info_rows,
#   t_agents_overlay_suggestion_exact_lines, t_decline_remembered, t_declined_steps_shown and
#   t_plugins_set_up_on_this_machine, as in the bash suite; outside Windows each state's rows are
#   also compared with scripts/status.sh's, line for line, the commands' host and form aside.
#
# Labels and fixtures are ASCII: Windows PowerShell 5.1 reads a BOM-less script in the ANSI code
# page. The assertions never span the em dash status prints: a console code page may not hold it.
#
# Run:  pwsh -NoProfile -File tests/test_status_rows.ps1   (or: powershell -NoProfile -File ...)
# Exit 0 = all assertions passed, 1 = a failure (printed above).

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$repoRoot = Split-Path -Parent $PSScriptRoot
foreach ($f in @('status.ps1', 'sumela-registry-parity.ps1', 'sumela-migrate.ps1', 'lib/sumela-provenance.ps1')) {
    if (-not [IO.File]::Exists((Join-Path (Join-Path $repoRoot 'scripts') $f))) { Write-Host "FAIL: scripts/$f missing"; exit 1 }
}

$script:pass = 0
$script:fail = 0
function Ok([string]$m) { Write-Host "  PASS  $m"; $script:pass++ }
function Bad([string]$m) { Write-Host "  FAIL  $m"; $script:fail++ }
function Same([string]$label, $expected, $got) {
    if ([string]::Equals([string]$expected, [string]$got, [StringComparison]::Ordinal)) { Ok $label } else { Bad "$label (expected '$expected', got '$got')" }
}
function Has([string]$label, [string]$text, [string]$want) {
    if ($text.IndexOf($want, [StringComparison]::Ordinal) -ge 0) { Ok $label } else { Bad "$label (wanted '$want' in:`n$text)" }
}
function Hasnt([string]$label, [string]$text, [string]$unwanted) {
    if ($text.IndexOf($unwanted, [StringComparison]::Ordinal) -lt 0) { Ok $label } else { Bad "$label (unwanted '$unwanted')" }
}

$utf8 = New-Object System.Text.UTF8Encoding $false
$onWindows = [string]::Equals([string]$env:OS, 'Windows_NT', [StringComparison]::Ordinal)
$hostExe = [Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
# status.ps1 runs on this same host, so its advice names it: pwsh under PowerShell 7, powershell
# under Windows PowerShell.
$hostRun = if ([string]::Equals([string]$PSVersionTable.PSEdition, 'Core', [StringComparison]::Ordinal)) { 'pwsh -NoProfile -File' } else { 'powershell -NoProfile -File' }
$LF = [string][char]10
$CR = [string][char]13
[Environment]::SetEnvironmentVariable('GIT_AUTHOR_DATE', '2026-10-14T00:00:00 +0000')
[Environment]::SetEnvironmentVariable('GIT_COMMITTER_DATE', '2026-10-14T00:00:00 +0000')
foreach ($n in @('GIT_DIR', 'GIT_WORK_TREE', 'GIT_COMMON_DIR', 'GIT_INDEX_FILE', 'GIT_PREFIX', 'WIKI_PATH')) { [Environment]::SetEnvironmentVariable($n, [NullString]::Value) }

$work = Join-Path ([IO.Path]::GetTempPath()) ('sumela-status-ps-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($work)
$work = ((Resolve-Path -LiteralPath $work).ProviderPath).Replace('\', '/')
$stateDir = $work + '/state'
if ($onWindows) { $env:LOCALAPPDATA = $work + '/localappdata'; [void][IO.Directory]::CreateDirectory($env:LOCALAPPDATA); $stateDir = $env:LOCALAPPDATA }
else { $env:XDG_STATE_HOME = $stateDir }

function Write-Utf8([string]$Path, [string]$Text) {
    $dir = [IO.Path]::GetDirectoryName($Path)
    if (-not [IO.Directory]::Exists($dir)) { [void][IO.Directory]::CreateDirectory($dir) }
    [IO.File]::WriteAllBytes($Path, $utf8.GetBytes($Text))
}
function New-Skill([string]$File, [string]$Name, [string]$Value) {
    Write-Utf8 $File ("---" + $LF + "name: $Name" + $LF + "description: $Value" + $LF + "---" + $LF + $LF + "# $Name" + $LF + $LF + "Body text." + $LF)
}
function tgit {
    $ErrorActionPreference = 'Continue'
    $out = & git -c commit.gpgsign=false @args 2>&1
    if ($LASTEXITCODE -ne 0) { throw "git $($args -join ' ') failed: $out" }
    return $out
}
function Get-GitLines {
    $ErrorActionPreference = 'Continue'
    $o = & git @args 2>$null
    return [string]::Join($LF, @($o | ForEach-Object { ([string]$_).TrimEnd([char]13) }))
}

$registryLines = @(
    '<skills_system priority="1">', '<available_skills>', '',
    '<skill activation="eager">', '<name>alpha</name>', '<description>Use when alpha work starts.</description>',
    '<path>.sumela/skills/alpha/SKILL.md</path>', '</skill>', '',
    '<skill activation="lazy">', '<name>beta</name>', '<description>Use when beta work starts.</description>',
    '<path>.sumela/skills/beta/SKILL.md</path>', '</skill>', '',
    '</available_skills>', '</skills_system>')
function New-Install([string]$Dir, [switch]$NoGit) {
    # The bash suite's mkinstall: a clean install at v0.20.0 with status's scripts, the parity and
    # migration twins and their libraries; two skills in parity; an improvement queue with no
    # pending signal; every other section info. A git repository with one commit (-NoGit: none).
    Write-Utf8 (Join-Path $Dir '.sumela/VERSION') ('0.20.0' + $LF)
    [void][IO.Directory]::CreateDirectory((Join-Path $Dir 'scripts'))
    foreach ($f in @('status.sh', 'status.ps1', 'sumela-registry-parity.sh', 'sumela-registry-parity.ps1', 'sumela-migrate.sh', 'sumela-migrate.ps1')) {
        [IO.File]::Copy((Join-Path (Join-Path $repoRoot 'scripts') $f), (Join-Path (Join-Path $Dir 'scripts') $f))
    }
    $libSrc = Join-Path (Join-Path $repoRoot 'scripts') 'lib'
    [void][IO.Directory]::CreateDirectory((Join-Path $Dir 'scripts/lib'))
    foreach ($fi in (Get-ChildItem -LiteralPath $libSrc -File)) { [IO.File]::Copy($fi.FullName, (Join-Path (Join-Path $Dir 'scripts/lib') $fi.Name)) }
    New-Skill (Join-Path $Dir '.sumela/skills/alpha/SKILL.md') 'alpha' '"Use when alpha work starts."'
    New-Skill (Join-Path $Dir '.sumela/skills/beta/SKILL.md') 'beta' '"Use when beta work starts."'
    Write-Utf8 (Join-Path $Dir '.sumela/SKILL_REGISTRY.md') (([string]::Join($LF, $registryLines)) + $LF)
    Write-Utf8 (Join-Path $Dir 'docs/second-brain/wiki/_improvement-queue/README.md') ('# Queue' + $LF + $LF + 'Example entry:' + $LF + $LF + 'status: pending' + $LF)
    Write-Utf8 (Join-Path $Dir '.gitignore') ('.sumela/.last-update.json' + $LF)
    if ($NoGit) { return }
    tgit -C $Dir init -q -b main | Out-Null
    tgit -C $Dir config user.email t@example.com | Out-Null
    tgit -C $Dir config user.name Test | Out-Null
    tgit -C $Dir config core.autocrlf false | Out-Null
    tgit -C $Dir add -A | Out-Null
    tgit -C $Dir commit -qm init | Out-Null
}
# The start of a script that Windows PowerShell 5.1 does not start where it was started (see the
# guard in scripts/status.ps1), on any host: started with -File, so its command line names the
# script as a -File start of the script does, this shim moves to <Location> and runs the script.
# A relative <Script> is named from the process directory, as -File names it. Under 5.1 its &
# likely reads [ ] in the path as 5.1's -File does, so there it can run another copy too (the
# Windows CI log fits this: its starts read the sibling install as the plain starts did).
$startShim = $work + '/start-elsewhere.ps1'
Write-Utf8 $startShim ([string]::Join($LF, @('param([string]$Script, [string]$Location)', '$Script = [IO.Path]::GetFullPath([IO.Path]::Combine([Environment]::CurrentDirectory, $Script))',
    'Set-Location -LiteralPath $Location', '& $Script @args', 'exit $LASTEXITCODE')) + $LF)
# The start of a script whose path holds [ ] as Windows PowerShell 5.1 runs it, on any host: 5.1
# reads the directory part as a wildcard pattern and, when that matches one other directory, runs
# the file of that name there. This shim, started with -File as the one above, picks the file that
# way, moves to <Location> and runs the file it picked; pwsh 7 runs the named file.
$pickShim = $work + '/start-as-51-runs.ps1'
Write-Utf8 $pickShim ([string]::Join($LF, @('param([string]$Script, [string]$Location)', '$Script = [IO.Path]::GetFullPath([IO.Path]::Combine([Environment]::CurrentDirectory, $Script))',
    '$dirs = @(Get-Item -Path ([IO.Path]::GetDirectoryName($Script)) -ErrorAction SilentlyContinue)',
    'if ($dirs.Count -eq 1) { $Script = [IO.Path]::Combine($dirs[0].FullName, [IO.Path]::GetFileName($Script)) }',
    'Set-Location -LiteralPath $Location', '& $Script @args', 'exit $LASTEXITCODE')) + $LF)
# The guard's stop acts under Windows PowerShell only: pwsh 7 runs the named file. Under pwsh 7 a
# case that simulates 5.1's pick takes the edition test out of the copy the pick shim runs, so that
# copy stops as it does under 5.1.
$stopLine = 'if (($null -ne $sumelaNamed) -and -not [string]::Equals([string]$PSVersionTable.PSEdition, ''Core'', [StringComparison]::Ordinal)) {'
function Set-StopAsUnder51([string]$File) {
    $t = [IO.File]::ReadAllText($File)
    $at = $t.IndexOf($stopLine, [StringComparison]::Ordinal)
    if (($at -lt 0) -or ($t.IndexOf($stopLine, $at + 1, [StringComparison]::Ordinal) -ge 0)) { Bad "$File holds the guard's stop line once"; return }
    Write-Utf8 $File $t.Replace($stopLine, 'if ($null -ne $sumelaNamed) {')
}
$hostDir = [IO.Path]::GetDirectoryName($hostExe)
function Invoke-Status([string]$Dir, [string]$StartIn = '', [string]$CallIn = '', [string]$WorkDir = '') {
    # status.ps1 in its own process of this host, started in <Dir> (the process directory):
    # $script:out (LF lines), $script:rc, $script:errOut. -StartIn <loc>: started as 5.1 starts
    # when it does not start in <Dir>, at <loc> (the shim above). -CallIn <loc>: called from a
    # running session whose location is <loc> (pwsh -Command, which names no script). -WorkDir
    # <loc>: started with pwsh 7's -WorkingDirectory <loc>.
    Push-Location -LiteralPath $Dir
    try {
        $ErrorActionPreference = 'Continue'
        $ps1 = Join-Path $Dir 'scripts/status.ps1'
        if ($StartIn) {
            $o = & $hostExe -NoProfile -File $startShim $ps1 $StartIn 2>&1
        } elseif ($WorkDir) {
            $o = & $hostExe -NoProfile -WorkingDirectory $WorkDir -File $ps1 2>&1
        } elseif ($CallIn) {
            $cmd = 'Set-Location -LiteralPath ''' + $CallIn.Replace("'", "''") + '''; & ''' + $ps1.Replace("'", "''") + '''; exit $LASTEXITCODE'
            $o = & $hostExe -NoProfile -Command $cmd 2>&1
        } else {
            $o = & $hostExe -NoProfile -File $ps1 2>&1
        }
        $script:rc = $LASTEXITCODE
        $script:out = [string]::Join($LF, @($o | ForEach-Object { ([string]$_).TrimEnd([char]13) }))
        # What it wrote to stderr: status.ps1 captures or discards every tool's stderr, so any line
        # here is an error of its own (a cmdlet that could not read a path, say).
        $script:errOut = [string]::Join($LF, @($o | Where-Object { $_ -is [Management.Automation.ErrorRecord] } | ForEach-Object { ([string]$_).TrimEnd([char]13) }))
    } finally {
        Pop-Location
    }
}
function Start-Status([string]$Dir, [string[]]$ArgList) {
    # A new process of this host, run as <host> -NoProfile <ArgList>, its process directory <Dir>,
    # without this process entering <Dir> (Windows PowerShell may not enter a directory named
    # con): $script:out (stdout, LF lines), $script:errOut (stderr), $script:rc, and
    # $script:startError, why no process could start there ($null when one did).
    $script:out = ''; $script:errOut = ''; $script:rc = -1; $script:startError = $null
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $hostExe
    $psi.WorkingDirectory = $Dir
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $all = @('-NoProfile') + $ArgList
    if ($null -ne $psi.PSObject.Properties['ArgumentList']) { foreach ($a in $all) { $psi.ArgumentList.Add($a) } }
    else {
        # Windows PowerShell 5.1's .NET has no ArgumentList: the command line its C runtime splits
        # back into the list (a quote and the backslashes before it, or at the end, escaped).
        $psi.Arguments = [string]::Join(' ', @($all | ForEach-Object { '"' + ([regex]::Replace($_, '(\\*)"', '$1$1\"') -replace '(\\+)$', '$1$1') + '"' }))
    }
    try { $p = [Diagnostics.Process]::Start($psi) } catch { $script:startError = $_.Exception.Message; return }
    $p.StandardInput.Close()
    $o = $p.StandardOutput.ReadToEndAsync(); $e = $p.StandardError.ReadToEndAsync()
    $p.WaitForExit()
    $script:rc = $p.ExitCode
    $script:out = $o.Result.Replace($CR, '').TrimEnd([char]10)
    $script:errOut = $e.Result.Replace($CR, '').TrimEnd([char]10)
}
function Get-Rows([string]$Text, [string]$Section) {
    # The rows of one section: the lines after its title, up to the next blank line.
    $rows = New-Object System.Collections.Generic.List[string]
    $on = $false
    foreach ($l in $Text.Split([char]10)) {
        if ($on) { if ($l.Length -eq 0) { break }; $rows.Add($l) }
        elseif ([string]::Equals($l, $Section, [StringComparison]::Ordinal)) { $on = $true }
    }
    return [string]::Join($LF, $rows.ToArray())
}
function HasLine([string]$label, [string]$text, [string]$want) {
    # <want> is one whole line of <text>
    foreach ($l in $text.Split([char]10)) { if ([string]::Equals($l, $want, [StringComparison]::Ordinal)) { Ok $label; return } }
    Bad "$label (wanted the line '$want' in:`n$text)"
}
function Get-AttentionCount([string]$Text) {
    return @($Text.Split([char]10) | Where-Object { $_.StartsWith('  attention ', [StringComparison]::Ordinal) }).Count
}
function New-Imp([string]$Dir, [string]$Name, [string]$StatusLine) {
    $id = $Name.Substring(0, $Name.Length - 3)
    Write-Utf8 (Join-Path $Dir "docs/second-brain/wiki/_improvement-queue/$Name") ('---' + $LF + "id: $id" + $LF + 'signal_type: correction' + $LF + $StatusLine + $LF + '---' + $LF + $LF + '## Proposed Change' + $LF + $LF + 'Text.' + $LF)
}
. (Join-Path $repoRoot 'scripts/lib/sumela-provenance.ps1')

try {
    Write-Host 't_advice_names_the_running_host'
    $src = [IO.File]::ReadAllLines((Join-Path $repoRoot 'scripts/status.ps1'))
    $sel = @($src | Where-Object { $_ -cmatch '^\$psRun = ' })
    Same 'status.ps1 picks the advised host on one line' 1 $sel.Count
    $expr = $sel[0].Substring(9)
    Same 'the selection reads PSEdition once' 1 (([regex]::Matches($expr, [regex]::Escape('$PSVersionTable.PSEdition'))).Count)
    $pick = [scriptblock]::Create('param($e) ' + $expr.Replace('$PSVersionTable.PSEdition', '$e'))
    Same 'PSEdition Desktop (Windows PowerShell 5.1) advises powershell' 'powershell -NoProfile -File' ([string](& $pick 'Desktop'))
    Same 'PSEdition Core (PowerShell 7) advises pwsh' 'pwsh -NoProfile -File' ([string](& $pick 'Core'))
    Same 'no PSEdition (Windows PowerShell 5.0 and older) advises powershell' 'powershell -NoProfile -File' ([string](& $pick $null))
    $fixed = @($src | Where-Object { (-not $_.TrimStart().StartsWith('#', [StringComparison]::Ordinal)) -and ($_ -cmatch '\b(pwsh|powershell) (-NoProfile|-File|scripts/)') -and ($_ -cnotmatch '^\$psRun = ') })
    Same 'no advice line names a host of its own' '' ([string]::Join(' | ', $fixed))

    Write-Host 't_pending_counts_status_line_only'
    $i = $work + '/queue'; New-Install $i
    $q = $i + '/docs/second-brain/wiki/_improvement-queue'
    New-Imp $i 'IMP-20261001-aaaa.md' 'status: pending'
    New-Imp $i 'IMP-20261002-bbbb.md' 'status: pending'
    New-Imp $i 'IMP-20261003-cccc.md' 'status: pending'
    New-Imp $i 'IMP-20261004-dddd.md' 'status: applied'
    New-Imp $i 'IMP-20261005-eeee.md' 'status: rejected'
    $crlf = $q + '/IMP-20261003-cccc.md'
    Write-Utf8 $crlf (($utf8.GetString([IO.File]::ReadAllBytes($crlf))).Replace($LF, $CR + $LF))
    Same 'the CRLF fixture holds CRs' 9 (@([IO.File]::ReadAllBytes($crlf) | Where-Object { $_ -eq 13 }).Count)
    Write-Utf8 ($q + '/notes.md') ('status: pending' + $LF)
    Invoke-Status $i
    Has '5 entries, 3 pending -> 3' (Get-Rows $out 'Improvement queue') 'attention 3 pending signal(s)'
    Same 'the queue is one attention' 1 (Get-AttentionCount $out)
    Same 'exit 1' 1 $rc
    foreach ($f in @('IMP-20261001-aaaa.md', 'IMP-20261002-bbbb.md', 'IMP-20261003-cccc.md')) { New-Imp $i $f 'status: superseded' }
    Invoke-Status $i
    Has 'no entry pending -> ok' (Get-Rows $out 'Improvement queue') 'ok        no pending signals'
    Same 'no entry pending -> exit 0' 0 $rc

    Write-Host 't_partial_upgrade_attention'
    $i = $work + '/partial'; New-Install $i
    $rec = $i + '/.sumela/.last-update.json'
    Push-Location -LiteralPath $i
    try { Write-SumelaRecord -Version '0.20.0' -State complete -Record $rec -WarningAction SilentlyContinue } finally { Pop-Location }
    Invoke-Status $i
    Has 'a complete record is ok' (Get-Rows $out 'Upgrade') 'ok        no partial upgrade (.sumela/.last-update.json)'
    Same 'a complete record: exit 0' 0 $rc
    Push-Location -LiteralPath $i
    try { Write-SumelaRecord -Version '0.19.0' -State partial -Record $rec -WarningAction SilentlyContinue } finally { Pop-Location }
    Same 'the fixture record says partial' 'true' ([string](Get-SumelaRecordValue -Key 'partial_upgrade' -Record $rec))
    Invoke-Status $i
    $rows = Get-Rows $out 'Upgrade'
    Has 'partial_upgrade is attention' $rows 'attention partial upgrade: files wait for your decision'
    Has 'the attention names the resume command' $rows ('resume: ' + $hostRun + ' <release clone>/scripts/update.ps1 -SourceDir <release clone> -Resolve <path> -Take <choice>, for each file in .sumela/.upgrade/unresolved.tsv')
    Hasnt 'partial upgrade: no bare update.ps1' $rows '-File scripts/update.ps1'
    Same 'partial upgrade: one attention' 1 (Get-AttentionCount $out)
    Same 'partial upgrade: exit 1' 1 $rc
    # The updater's exit 6: it installed a new updater, which must finish the upgrade.
    Push-Location -LiteralPath $i
    try { Write-SumelaRecord -Version '0.19.0' -State complete -PendingRerun -Record $rec -WarningAction SilentlyContinue } finally { Pop-Location }
    Same 'the fixture record says pending_rerun, not partial' 'true false' (([string](Get-SumelaRecordValue -Key 'pending_rerun' -Record $rec)) + ' ' + ([string](Get-SumelaRecordValue -Key 'partial_upgrade' -Record $rec)))
    Invoke-Status $i
    $rows = Get-Rows $out 'Upgrade'
    Has 'pending_rerun is attention' $rows 'attention unfinished upgrade: a new updater was installed and must run once more'
    Has 'the rerun attention names the resume command' $rows ('resume: ' + $hostRun + ' <release clone>/scripts/update.ps1 -SourceDir <release clone> (without a terminal it plans; then -ApplyPlan)')
    Hasnt 'pending rerun: no bare update.ps1' $rows '-File scripts/update.ps1'
    Hasnt 'pending_rerun is not called partial' $rows 'partial upgrade'
    Same 'pending rerun: one attention' 1 (Get-AttentionCount $out)
    Same 'pending rerun: exit 1' 1 $rc
    Write-Utf8 $rec ('{' + $LF + '  "partial_upgrade": tr' + $LF)
    Invoke-Status $i
    Has 'an unreadable record is info' (Get-Rows $out 'Upgrade') 'info      cannot read .sumela/.last-update.json'
    Same 'an unreadable record: exit 0' 0 $rc

    Write-Host 't_pending_steps_info'
    $i = $work + '/steps'; New-Install $i
    $one = [string]::Join($LF, @(
        '```sumela-step', 'id: 0.20.0-01', 'title: First fixture step', 'scope: developer', 'when: first-session',
        'until: 0.20.1', 'consent: confirm', 'run: bash scripts/fixture-step.sh one',
        'run.ps1: powershell -NoProfile -File scripts/fixture-step.ps1 one', 'verify: bash scripts/fixture-step.sh --check one',
        'expect: equals:yes', '```'))
    $two = [string]::Join($LF, @(
        '```sumela-step', 'id: 0.20.0-02', 'title: Second fixture step', 'scope: developer', 'when: first-session',
        'requires: 0.20.0-01', 'until: 0.20.1', 'consent: confirm', 'run: bash scripts/fixture-step.sh two',
        'run.ps1: powershell -NoProfile -File scripts/fixture-step.ps1 two', 'verify: bash scripts/fixture-step.sh --check two',
        'expect: equals:yes', '```'))
    Write-Utf8 ($i + '/scripts/sumela-migrations/0.20.0.md') ('# Fixture notes: two developer steps for the installed version.' + $LF + $LF + $one + $LF + $LF + $two + $LF)
    tgit -C $i add -A | Out-Null
    tgit -C $i commit -qm notes | Out-Null
    Push-Location -LiteralPath $i
    try {
        $ErrorActionPreference = 'Continue'
        $o = & $hostExe -NoProfile -File ($i + '/scripts/sumela-migrate.ps1') status 2>$null
        $ErrorActionPreference = 'Stop'
    } finally { Pop-Location }
    Same 'the runner counts them' 'pending_repo=0 pending_developer=2' ([string](@($o)[0]))
    Invoke-Status $i
    $rows = Get-Rows $out 'Upgrade'
    Has 'pending steps are info' $rows 'info      2 migration step(s) pending (0 repo, 2 developer)'
    Has "the info names the runner's plan" $rows ('see: ' + $hostRun + ' scripts/sumela-migrate.ps1 plan')
    Same 'pending steps: no attention' 0 (Get-AttentionCount $out)
    Same 'pending steps: exit 0' 0 $rc
    Has 'pending steps: Healthy' $out 'Healthy. Nothing needs attention.'
    Same 'status wrote nothing (git status clean)' '' (Get-GitLines -C $i status --porcelain --untracked-files=all)
    Same 'status created no state directory' $false ([IO.Directory]::Exists($stateDir + '/sumela'))
    $n = $work + '/nogit'; New-Install $n
    Get-ChildItem -LiteralPath ($n + '/.git') -Recurse -Force -File | ForEach-Object { $_.IsReadOnly = $false }
    [IO.Directory]::Delete($n + '/.git', $true)
    Invoke-Status $n
    Has 'no git: the steps are not read (info)' (Get-Rows $out 'Upgrade') ('info      migration steps not read (' + $hostRun + ' scripts/sumela-migrate.ps1 status: exit 1)')
    Same 'no git: exit 0' 0 $rc

    Write-Host 't_parity_attention_names_fixer'
    $i = $work + '/parity'; New-Install $i
    New-Skill ($i + '/.sumela/skills/beta/SKILL.md') 'beta' '"Use when beta work starts (new text)."'
    $reg = $i + '/.sumela/SKILL_REGISTRY.md'
    $before = [Convert]::ToBase64String([IO.File]::ReadAllBytes($reg))
    Invoke-Status $i
    $rows = Get-Rows $out 'Skill registry'
    Has "the drifted entry's row is shown" $rows '  DRIFT       beta  .sumela/skills/beta/SKILL.md'
    Has 'drift is attention' $rows 'attention 1 skill description(s) drifted from their frontmatter'
    Has 'the attention names -Sync' $rows ('fix: ' + $hostRun + ' scripts/sumela-registry-parity.ps1 -Sync')
    Same 'drift: one attention' 1 (Get-AttentionCount $out)
    Same 'drift: exit 1' 1 $rc
    Same 'status never syncs the registry' $before ([Convert]::ToBase64String([IO.File]::ReadAllBytes($reg)))
    New-Skill ($i + '/.sumela/skills/beta/SKILL.md') 'beta' '"Use when beta work starts."'
    Write-Utf8 $reg (([string]::Join($LF, @($registryLines | Where-Object { -not [string]::Equals($_, '<description>Use when alpha work starts.</description>', [StringComparison]::Ordinal) }))) + $LF)
    Invoke-Status $i
    $rows = Get-Rows $out 'Skill registry'
    Has 'unparseable: its row is shown' $rows '  UNPARSEABLE alpha'
    Has 'unparseable: attention with the hand fix' $rows 'attention 1 registry entry(ies) unparseable'
    Hasnt 'unparseable: no fix: line' $rows ('fix: ' + $hostRun + ' scripts/sumela-registry-parity.ps1 -Sync')
    Same 'unparseable: exit 1' 1 $rc

    Write-Host 't_exit_code_unchanged_on_clean_fixture'
    $i = $work + '/clean'; New-Install $i
    Invoke-Status $i
    Same 'a clean install exits 0' 0 $rc
    Has 'a clean install is Healthy' $out 'Healthy. Nothing needs attention.'
    Same 'no attention row' 0 (Get-AttentionCount $out)
    $rows = Get-Rows $out 'Upgrade'
    Has 'no record yet is info' $rows 'info      no upgrade recorded (.sumela/.last-update.json is written by the updater)'
    Has 'the version row names the agent procedure' (Get-Rows $out 'Framework') "(to upgrade: ask your agent to follow the release's scripts/sumela-migrations/README.md)"
    Hasnt 'a clean install names no bare update.ps1' $out '-File scripts/update.ps1'
    Has 'no pending steps is ok' $rows 'ok        no pending migration steps'
    Has 'parity is ok' (Get-Rows $out 'Skill registry') 'ok        skill descriptions match their frontmatter (2 checked)'
    Has 'the queue is ok' (Get-Rows $out 'Improvement queue') 'ok        no pending signals'
    $titles = New-Object System.Collections.Generic.List[string]
    $prev = 'x'
    foreach ($l in $out.Split([char]10)) {
        if (($prev.Length -eq 0) -and ($l -cmatch '^[A-Z]') -and (-not $l.StartsWith('Healthy', [StringComparison]::Ordinal))) { $titles.Add($l) }
        $prev = $l
    }
    Same 'the sections, in order' 'Framework|Upgrade|Structure|Skill registry|Shared rules|IDE mirrors|Improvement queue|Second brain|Git hooks|Secret scanning|Memory plugins' ([string]::Join('|', $titles.ToArray()))

    Write-Host 't_governance_mode_as_setup_writes_it'
    $i = $work + '/governance'; New-Install $i
    # The line as setup renders it from the template: a template change breaks this case.
    $tpl = [IO.File]::ReadAllLines((Join-Path $repoRoot 'AGENTS.md.template'))
    $gl = @($tpl | Where-Object { $_.Contains('{{governance_mode}}') } | ForEach-Object { $_.Replace('{{governance_mode}}', 'team') } | Where-Object { $_ -match 'governance mode' })
    Same 'the template renders one governance mode line' 1 $gl.Count
    $sect = [string][char]0xA7
    Write-Utf8 ($i + '/AGENTS.md') ('# Agents' + $LF + $LF + '## 8. Governance' + $LF + $LF + $gl[0] + $LF)
    Invoke-Status $i
    $rows = Get-Rows $out 'Framework'
    HasLine 'setup''s governance line is read' $rows ('  info      governance: team  (AGENTS.md ' + $sect + '8)')
    Hasnt '...and not reported as not declared' $rows 'not declared'
    Write-Utf8 ($i + '/AGENTS.md') ('# Agents' + $LF + $LF + 'governance: solo' + $LF)
    Invoke-Status $i
    HasLine 'a plain governance: line is still read' (Get-Rows $out 'Framework') ('  info      governance: solo  (AGENTS.md ' + $sect + '8)')
    Write-Utf8 ($i + '/AGENTS.md') ('# Agents' + $LF + $LF + 'No mode here.' + $LF)
    Invoke-Status $i
    HasLine 'no line: not declared, naming the section' (Get-Rows $out 'Framework') ('  info      governance mode not declared in AGENTS.md ' + $sect + '8')

    # --- R1-29 ---
    $tool = '.sumela/skills/using-second-brain'
    $toolPs = "$tool/scripts/sumela-wiki.ps1"
    $run = "$hostRun $toolPs"
    function New-SbInstall([string]$Dir) {
        # New-Install plus the wiki tool, a wiki log and one more commit
        New-Install $Dir
        Copy-Item -LiteralPath "$repoRoot/$tool" -Destination "$Dir/.sumela/skills" -Recurse
        Write-Utf8 "$Dir/docs/second-brain/wiki/_LOG.md" ('# Log' + $LF)
        tgit -C $Dir add -A | Out-Null
        tgit -C $Dir commit -qm wiki | Out-Null
    }
    function Get-Plain([string]$Text) { return [regex]::Replace($Text, '[^ -~\n]|\?', '') }   # a console code page may not hold a dash or an arrow
    function Compare-Shells([string]$Label, [string]$Dir, [string]$Section) {
        # the rows $out holds for <Section> are status.sh's
        if ($onWindows) { Write-Host "  SKIP  ${Label}: as status.sh prints it (bash here may be WSL)"; return }
        Push-Location -LiteralPath $Dir
        try { $b = [string]::Join($LF, @(& bash scripts/status.sh 2>&1 | ForEach-Object { [string]$_ })) } finally { Pop-Location }
        $w = Get-Rows $b $Section
        $w = $w.Replace("bash $tool/scripts/sumela-wiki.sh", $run).Replace("$tool/scripts/sumela-wiki.sh", $toolPs)
        $w = $w.Replace('bash scripts/status.sh --decline', "$hostRun scripts/status.ps1 -Decline").Replace('bash scripts/setup-memory.sh --plugins', "$hostRun scripts/setup-memory.ps1 -Plugins")
        $w = $w.Replace('bash scripts/sumela-migrate.sh', "$hostRun scripts/sumela-migrate.ps1")
        Same "${Label}: as status.sh prints it" (Get-Plain $w) (Get-Plain (Get-Rows $out $Section))
    }
    function Set-LintRecord([string]$Dir, [string]$Text) { Write-Utf8 "$Dir/.git/sumela-wiki/lint-last.tsv" $Text }
    $tab = [string][char]9

    Write-Host 't_second_brain_info_rows'
    $i = $work + '/sb'; New-SbInstall $i
    Invoke-Status $i
    $s = Get-Rows $out 'Second brain'
    Has 'lint never run' $s 'info      lint not run in this checkout yet '
    Has 'baseRefs unset' $s 'info      sumela.baseRefs unset '
    Has 'devKey unset' $s 'info      sumela.devKey unset, so no task counts as yours '
    Has 'no LF rule for the wiki' $s 'add "docs/second-brain/wiki/** text=auto eol=lf" (migration step 0.20.1-02)'
    Same 'all of it is info: exit 0' '0 0' "$rc $(Get-AttentionCount $out)"
    Same 'status wrote nothing' '' (Get-GitLines -C $i status --porcelain --untracked-files=all)
    Compare-Shells 'nothing set' $i 'Second brain'
    Set-LintRecord $i ([string]::Join($tab, @('sumela-lint', '1', '2026-12-01T10:00:00Z', '4', 'W01=1 W25=3', 'lint: 4 findings (W25 3, W01 1)')) + $LF)
    Write-Utf8 "$i/.gitattributes" ('docs/second-brain/wiki/** text=auto eol=lf' + $LF)
    tgit -C $i config sumela.baseRefs main | Out-Null
    tgit -C $i config sumela.devKey dev-01 | Out-Null
    tgit -C $i config sumela.checkoutDigest off | Out-Null
    tgit -C $i checkout -q -b feature/legacy | Out-Null
    $now = [DateTime]::UtcNow
    $inv = [Globalization.CultureInfo]::InvariantCulture
    Write-Utf8 ("$i/docs/second-brain/wiki/session-summaries/" + $now.ToString('yyyy-MM-dd', $inv) + '-session-001.md') ([string]::Join($LF, @('---', 'developer: Test', '---', '', '## Task Ground Rules', '- Keep the old endpoint', '')))
    tgit -C $i add -A | Out-Null
    $env:GIT_AUTHOR_DATE = $now.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", $inv); $env:GIT_COMMITTER_DATE = $env:GIT_AUTHOR_DATE
    tgit -C $i commit -qm legacy | Out-Null
    $env:GIT_AUTHOR_DATE = '2026-10-14T00:00:00 +0000'; $env:GIT_COMMITTER_DATE = '2026-10-14T00:00:00 +0000'
    Invoke-Status $i
    $s = Get-Rows $out 'Second brain'
    Has 'lint''s summary and day' $s 'info      lint: 4 findings (W25 3, W01 1) (last run 2026-12-01) '
    Has 'zombies from that run' $s 'info      tasks still marked active after their branches landed or went (W25) in that run '
    Has 'a legacy task in flight' $s 'info      1 branch(es) in flight with ground rules of the old format and no task record '
    Has 'checkoutDigest off, with its scope' $s 'info      sumela.checkoutDigest is off (local git configuration): '
    Has '...and the undo for that scope' $s 'on again: git config --local --unset-all sumela.checkoutDigest'
    Hasnt 'baseRefs set: no row' $s 'baseRefs'
    Hasnt 'devKey set: no row' $s 'devKey'
    Hasnt 'the LF rule is there: no row' $s 'LF rule'
    Same 'still exit 0, no attention' '0 0' "$rc $(Get-AttentionCount $out)"
    Compare-Shells 'everything set' $i 'Second brain'
    tgit -C $i config --local --unset-all sumela.checkoutDigest | Out-Null
    $g0 = $env:GIT_CONFIG_GLOBAL
    $env:GIT_CONFIG_GLOBAL = "$work/global.cfg"
    Write-Utf8 "$work/inc.cfg" ('[sumela]' + $LF + "${tab}checkoutDigest = no" + $LF)
    foreach ($c in @(@('global', ('[sumela]' + $LF + "${tab}checkoutDigest = no" + $LF), 'on again: git config --global --unset-all sumela.checkoutDigest'),
            @('included', ('[include]' + $LF + "${tab}path = $work/inc.cfg" + $LF), 'set in a file it includes; this names the file'))) {
        Write-Utf8 "$work/global.cfg" $c[1]
        Invoke-Status $i
        $s = Get-Rows $out 'Second brain'
        Has "checkoutDigest, $($c[0]): the scope" $s 'sumela.checkoutDigest is off (global git configuration): '
        Has "...$($c[0]): what undoes it" $s $c[2]
        Compare-Shells "checkoutDigest, $($c[0])" $i 'Second brain'
    }
    if ($null -eq $g0) { [Environment]::SetEnvironmentVariable('GIT_CONFIG_GLOBAL', [NullString]::Value) } else { $env:GIT_CONFIG_GLOBAL = $g0 }
    tgit -C $i config sumela.devKey 'Not A Key' | Out-Null
    foreach ($bad in @(@('sumela-lint', '1', '2026-12-01T10:00:00Z', '4', 'W01=4', ('lint: ' + [char]27 + '[31mred')), @('sumela-lint', '2', '2026-12-01T10:00:00Z', '0', '-', 'lint: clean'), @(''))) {
        Set-LintRecord $i ([string]::Join($tab, $bad) + $LF)
        Invoke-Status $i
        Has 'a record that is not lint''s counts as none' (Get-Rows $out 'Second brain') 'lint not run in this checkout yet'
    }
    Has 'a malformed devKey' $out 'sumela.devKey is not a valid key'
    Compare-Shells 'a malformed record and key' $i 'Second brain'
    Set-LintRecord $i ([string]::Join($tab, @('sumela-lint', '1', '2026-12-01T10:00:00Z', '0', '-', 'lint: clean')) + $LF)
    Write-Utf8 "$i/$toolPs" ('exit 9' + $LF)
    Invoke-Status $i
    Has 'a clean run is ok' $out 'ok        lint: clean (last run 2026-12-01)'
    Same 'a broken tool never fails the report' '0 0' "$rc $(Get-AttentionCount $out)"
    [IO.File]::Delete("$i/$toolPs"); Invoke-Status $i
    Has 'no tool: one row' (Get-Rows $out 'Second brain') "  info      the wiki tool ($toolPs) is not in this install "
    [IO.Directory]::Move("$i/docs", "$i/docs-gone"); Invoke-Status $i
    Has 'no wiki: one row' (Get-Rows $out 'Second brain') '  info      no wiki at docs/second-brain/wiki '
    Same 'no wiki: exit 0' 0 $rc

    Write-Host 't_agents_overlay_suggestion_exact_lines'
    $em = [string][char]0x2014
    $o1 = '| `wiki/_INDEX.md` | Human-readable catalog |'
    $o2 = '| `wiki/_SEARCH_INDEX.md` | Agent-optimized keyword search table |'
    $o3 = '| 3 | Obsidian wiki (`_SEARCH_INDEX.md` + pages) | Curated knowledge ' + $em + ' ADRs, sprint plans, entity definitions | Architectural rationale, sprint state, domain entities |'
    $i = $work + '/agents'; New-SbInstall $i
    Write-Utf8 "$i/AGENTS.md" ([string]::Join($CR + $LF, @('# Agents', $o1, $o2, $o3, '')))
    Invoke-Status $i
    $s = Get-Rows $out 'Second brain'
    Same 'the three old lines, exactly' (Get-Plain ([string]::Join($LF, @($o1, $o2, $o3)))) (Get-Plain ([string]::Join($LF, @($s.Split([char]10) | Where-Object { $_.StartsWith('            old: ', [StringComparison]::Ordinal) } | ForEach-Object { $_.Substring(17) }))))
    Has 'the row asks for the user''s consent and names the decline' $s "If the user agrees, replace each old line with its new one; if not: $hostRun scripts/status.ps1 -Decline agents-tier3"
    Compare-Shells 'the suggestion' $i 'Second brain'
    Write-Utf8 "$i/AGENTS.md" ('# Agents' + $LF + $o2 + $LF); Invoke-Status $i
    Same 'only a line the file holds' 1 (@($out.Split([char]10) | Where-Object { $_.StartsWith('            old: ', [StringComparison]::Ordinal) }).Count)

    Write-Host 't_decline_remembered'
    $before = Get-GitLines -C $i status --porcelain
    foreach ($k in 1, 2) { Start-Status $i @('-File', "$i/scripts/status.ps1", '-Decline', 'agents-tier3'); Same "decline ${k}: exit 0" 0 $script:rc }
    $f = $script:out.Substring($script:out.LastIndexOf(' from ', [StringComparison]::Ordinal) + 6)
    Same 'recorded once' ('agents-tier3' + $LF) ([IO.File]::ReadAllText($f))
    Invoke-Status $i
    Hasnt 'declined: no suggestion' $out 'names whole index files'
    Compare-Shells 'declined, read by both shells' $i 'Second brain'
    Same 'nothing written in the project' $before (Get-GitLines -C $i status --porcelain)
    Start-Status $i @('-File', "$i/scripts/status.ps1", '-Decline', 'other'); Same 'another name: usage' 2 $script:rc

    Write-Host 't_declined_steps_shown'
    $i = $work + '/steps'
    foreach ($id in '0.20.0-01', '0.20.0-02') { Start-Status $i @('-File', "$i/scripts/sumela-migrate.ps1", 'record', $id, 'declined') }
    Invoke-Status $i
    Has 'nothing pending' (Get-Rows $out 'Upgrade') 'ok        no pending migration steps'
    Has 'the declined steps are named' (Get-Rows $out 'Upgrade') 'info      2 migration step(s) declined (0 repo, 2 developer); they can still be run '
    Same 'declined steps: exit 0' 0 $rc
    Compare-Shells 'declined steps' $i 'Upgrade'

    Write-Host 't_plugins_set_up_on_this_machine'
    $i = $work + '/plug'; New-Install $i
    foreach ($n in 'graphify-code-graph', 'qdrant-session-memory') { Write-Utf8 "$i/.sumela/memory-plugins/$n/README.md" ('x' + $LF) }
    tgit -C $i add -A | Out-Null
    tgit -C $i commit -qm plugins | Out-Null
    Invoke-Status $i
    Has 'vendored only: not set up' (Get-Rows $out 'Memory plugins') '  info      files only, not set up on this machine (optional): graphify-code-graph qdrant-session-memory '
    Hasnt '...and none set up' $out 'info      set up on this machine'
    Compare-Shells 'vendored only' $i 'Memory plugins'
    Write-Utf8 "$i/.sumela/_migration/.migrated" ('localhost:6333' + $tab + 'slug' + $LF)
    tgit -C $i worktree add -q "$work/plug-wt" -b other | Out-Null
    Invoke-Status "$work/plug-wt"
    Has 'qdrant reached, seen from a worktree: set up' (Get-Rows $out 'Memory plugins') 'info      set up on this machine: qdrant-session-memory'
    Compare-Shells 'one set up' "$work/plug-wt" 'Memory plugins'

    if (-not $onWindows) {
        [void][IO.Directory]::CreateDirectory("$i/.sumela/memory-plugins/x" + [char]27 + '[31m' + $LF + 'y')
        Invoke-Status $i
        HasLine 'a plugin directory''s name is sanitized' (Get-Rows $out 'Memory plugins') '  info      present: x?31m?y'
    } else { Write-Host '  SKIP  no control characters in file names on Windows' }

    Write-Host 't_bracketed_path'
    # Every .ps1 under scripts/ is an entry point that a user, an agent, a migration step or another
    # script starts with -File, except the dot-sourced libraries listed here (each header says
    # "Dot-source it"; their callers carry the guard). The entry points are read from disk, so a
    # new one is checked without editing this list. Each carries the same guard (where Windows
    # PowerShell 5.1 does not start in the directory it was started in, it goes back there; see
    # t_start_directory), its comment and code status.ps1's, before anything reads the location:
    # no top-level statement above it does (function definitions run nothing there).
    $scriptsSrc = Join-Path $repoRoot 'scripts'
    $libraries = @('lib/sumela-provenance.ps1', 'lib/sumela-registry.ps1', 'lib/sumela-state.ps1')
    foreach ($f in $libraries) {
        $p = Join-Path $scriptsSrc $f
        $isLib = [IO.File]::Exists($p) -and ([IO.File]::ReadAllText($p).IndexOf('Dot-source it', [StringComparison]::Ordinal) -ge 0)
        if ($isLib) { Ok "scripts/$f is a dot-sourced library" } else { Bad "scripts/$f is a dot-sourced library (missing, or its header does not say 'Dot-source it')" }
    }
    $entries = New-Object System.Collections.Generic.List[string]
    foreach ($p in [IO.Directory]::GetFiles($scriptsSrc, '*.ps1', [IO.SearchOption]::AllDirectories)) {
        # .NET Framework's *.ps1 also matches *.ps1xml.
        if (-not $p.EndsWith('.ps1', [StringComparison]::OrdinalIgnoreCase)) { continue }
        $rel = $p.Substring($scriptsSrc.Length).TrimStart([char[]]'\/').Replace('\', '/')
        if ([Array]::IndexOf($libraries, $rel) -lt 0) { $entries.Add($rel) }
    }
    $entries.Sort([StringComparer]::Ordinal)
    Same 'the entry points are read from scripts/ (status.ps1 among them)' $true $entries.Contains('status.ps1')
    function Get-Guard([string]$Path) {
        # The guard as text, from the comment lines right above "$sumelaStartDir = " through the
        # foreach over the command line and the stop right after it (when 5.1 ran another copy),
        # and the top-level statements above it that read the location; $null without it.
        $ast = [Management.Automation.Language.Parser]::ParseFile($Path, [ref]$null, [ref]$null)
        $top = @($ast.EndBlock.Statements)
        for ($k = 0; $k -lt $top.Count; $k++) {
            if (-not $top[$k].Extent.Text.StartsWith('$sumelaStartDir = ', [StringComparison]::Ordinal)) { continue }
            $end = $k
            while (($end -lt $top.Count - 1) -and -not $top[$end].Extent.Text.StartsWith('foreach ($sumelaArg in ', [StringComparison]::Ordinal)) { $end++ }
            if (($end -lt $top.Count - 1) -and $top[$end + 1].Extent.Text.StartsWith('if (($null -ne $sumelaNamed) ', [StringComparison]::Ordinal)) { $end++ }
            $lines = [IO.File]::ReadAllText($Path).Replace($CR, '').Split([char]10)
            $first = $top[$k].Extent.StartLineNumber - 1
            while (($first -gt 0) -and $lines[$first - 1].StartsWith('#', [StringComparison]::Ordinal)) { $first-- }
            $above = @()
            if ($k -gt 0) {
                $above = @($top[0..($k - 1)] | Where-Object { ($_ -isnot [Management.Automation.Language.FunctionDefinitionAst]) -and
                    ($_.Extent.Text -match '(Get|Set|Push)-Location|GetUnresolvedProviderPath|Resolve-Path|Test-Path|Get-ChildItem|Get-Content|Copy-Item|New-Item|Join-Path|\$PWD|CurrentDirectory') } | ForEach-Object { $_.Extent.Text })
            }
            return [pscustomobject]@{ Text = [string]::Join($LF, $lines[$first..($top[$end].Extent.EndLineNumber - 1)]); Above = $above }
        }
        return $null
    }
    $guardText = (Get-Guard (Join-Path $scriptsSrc 'status.ps1')).Text
    Has 'status.ps1''s guard goes back to the process directory on a fresh start' $guardText 'Set-Location -LiteralPath $sumelaStartDir -ErrorAction Stop'
    Has '...and stops, under Windows PowerShell only, when 5.1 ran another copy of the script' $guardText ($stopLine + $LF)
    foreach ($f in $entries) {
        $g = Get-Guard (Join-Path $scriptsSrc $f)
        if ($null -eq $g) { Bad "scripts/$f carries the 5.1 start-directory guard (it has none: put status.ps1's guard, its comment included, first, after any param block)"; continue }
        $same = [string]::Equals($g.Text, $guardText, [StringComparison]::Ordinal)
        if ($same -and $g.Above.Count -eq 0) { Ok "scripts/$f carries the 5.1 start-directory guard, before any location read" }
        else { Bad "scripts/$f carries the 5.1 start-directory guard, before any location read (same text: $same; read above it: $($g.Above -join ' | '))" }
    }
    # An install whose path holds [ ] is found (a cmdlet's -Path reads [1] as a wildcard) and reads
    # as a clean install anywhere else does. Windows PowerShell 5.1 started there starts in its own
    # program directory, so under 5.1 the first run is that case; the second starts as 5.1 does.
    $i = $work + '/br[1]/clean'; New-Install $i
    foreach ($how in @('started there', 'from where Windows PowerShell 5.1 starts there (its program directory)')) {
        if ($how -eq 'started there') { Invoke-Status $i } else { Invoke-Status $i -StartIn $hostDir }
        Has "a path with [ ], $($how): the install is found" $out.Replace('\', '/') '/br[1]/clean)'
        Same '...exit 0' 0 $rc
        Same '...no error output' '' $errOut
        Has '...Healthy' $out 'Healthy. Nothing needs attention.'
        Has '...its version is read' (Get-Rows $out 'Framework') 'info      version 0.20.0'
        Has '...its migration steps are read' (Get-Rows $out 'Upgrade') 'ok        no pending migration steps'
        Has '...its descriptions are checked' (Get-Rows $out 'Skill registry') 'ok        skill descriptions match their frontmatter (2 checked)'
        Has '...its queue is read' (Get-Rows $out 'Improvement queue') 'ok        no pending signals'
    }
    # Every other row status.ps1 reads through -LiteralPath, under a path with [ ]: a -Path read
    # finds nothing there, and the row turns silently into its "absent" or "skipped" form, so each
    # assertion names the form a found file gives. The rows that run bash or python3 are checked
    # where status.ps1 finds them: any outcome but "unavailable" (python3 may be a stub there).
    $haveBash = [bool](Get-Command bash -ErrorAction SilentlyContinue)
    $havePy3 = [bool](Get-Command python3 -ErrorAction SilentlyContinue)
    $i = $work + '/br[2]/full'; New-Install $i
    Write-Utf8 ($i + '/AGENTS.md') ('# Agents' + $LF + $LF + 'governance: team' + $LF)
    Push-Location -LiteralPath $i
    try { Write-SumelaRecord -Version '0.20.0' -State complete -Record ($i + '/.sumela/.last-update.json') -WarningAction SilentlyContinue } finally { Pop-Location }
    Write-Utf8 ($i + '/scripts/validate-structure.sh') ('echo "All 1 checks passed"' + $LF)
    Write-Utf8 ($i + '/scripts/reconcile-registry.py') ('print("in sync")' + $LF)
    Write-Utf8 ($i + '/scripts/sync-shared-rules.py') ('print("no .sumela-shared/rules/ above this install")' + $LF)
    [IO.File]::Copy((Join-Path $scriptsSrc 'sync-mirrors.ps1'), ($i + '/scripts/sync-mirrors.ps1'))
    Write-Utf8 ($i + '/.sumela/sumela-prompt.md') ('Prompt body.' + $LF)
    Write-Utf8 ($i + '/.sumela/mirrors.conf') ('MIRROR.md' + $LF)
    Write-Utf8 ($i + '/MIRROR.md') ('<!-- SUMELA-MIRROR:BEGIN -->' + $LF + 'Prompt body.' + $LF + '<!-- SUMELA-MIRROR:END -->' + $LF)
    Write-Utf8 ($i + '/.sumela/git-hooks/pre-commit') ('#!/bin/sh' + $LF)
    tgit -C $i config core.hooksPath .sumela/git-hooks | Out-Null
    Write-Utf8 ($i + '/.sumela/memory-plugins/qdrant-session-memory/scripts/resolve-ingest-dirs.py') ('print("docs/extra")' + $LF)
    Invoke-Status $i
    Same 'a path with [ ], every optional file present: no error output' '' $errOut
    Has '...AGENTS.md is read (governance)' (Get-Rows $out 'Framework') 'info      governance: team'
    Has '...the upgrade record is read' (Get-Rows $out 'Upgrade') 'ok        no partial upgrade (.sumela/.last-update.json)'
    Has '...the mirrors are checked' (Get-Rows $out 'IDE mirrors') 'ok        all configured mirrors match .sumela/sumela-prompt.md'
    Has '...the hooks directory is found' (Get-Rows $out 'Git hooks') 'ok        core.hooksPath = .sumela/git-hooks (validation + memory-sync active)'
    Has '...the memory plugins are listed' (Get-Rows $out 'Memory plugins') 'not set up on this machine (optional): qdrant-session-memory '
    if ($haveBash) { Hasnt '...validate-structure.sh is run' (Get-Rows $out 'Structure') 'validate-structure.sh / bash unavailable' }
    else { Write-Host '  SKIP  ...validate-structure.sh is run (no bash here)' }
    if ($havePy3) {
        Hasnt '...reconcile-registry.py is run' (Get-Rows $out 'Skill registry') 'reconcile-registry.py / python3 unavailable'
        Hasnt '...sync-shared-rules.py is run' (Get-Rows $out 'Shared rules') 'sync-shared-rules.py / python3 unavailable'
        Has '...the ingest resolver is run' (Get-Rows $out 'Memory plugins') 'extra ingest dir'
    } else { Write-Host '  SKIP  ...reconcile-registry.py, sync-shared-rules.py and the ingest resolver are run (no python3 here)' }
    # The multi-install dispatcher's registration file, a drifted mirror and a pending signal.
    tgit -C $i config core.hooksPath .sumela-hooks | Out-Null
    Write-Utf8 ($i + '/.sumela-hooks/installs') ('.' + $LF)
    Write-Utf8 ($i + '/MIRROR.md') ('<!-- SUMELA-MIRROR:BEGIN -->' + $LF + 'Old body.' + $LF + '<!-- SUMELA-MIRROR:END -->' + $LF)
    New-Imp $i 'IMP-20261006-ffff.md' 'status: pending'
    Invoke-Status $i
    Same 'a path with [ ], the dispatcher, drift and a signal: no error output' '' $errOut
    Has '...the dispatcher finds this install registered' (Get-Rows $out 'Git hooks') 'ok        core.hooksPath = .sumela-hooks (multi-install dispatcher; this install registered)'
    Has '...the drifted mirror is attention' (Get-Rows $out 'IDE mirrors') 'attention a mirror has drifted'
    Has '...the pending signal is counted' (Get-Rows $out 'Improvement queue') 'attention 1 pending signal(s)'
    Same '...exit 1' 1 $rc

    Write-Host 't_start_directory'
    # Windows PowerShell 5.1 does not always start in the directory it was started in; status.ps1
    # then goes back there, and a call from a running session keeps that session's location. Each
    # case starts status.ps1 in an install (the process directory) with the location where 5.1
    # leaves it, through the start shim on every host, and with the file 5.1 runs, through the pick
    # shim; under 5.1 the plain start after them is the real case. Each start names status.ps1 by
    # its full path, and once more relative to the install, as status's advice names it. The first
    # line names the install status.ps1 reads.
    $sd = $work + '/sd'
    $onCore = [string]::Equals([string]$PSVersionTable.PSEdition, 'Core', [StringComparison]::Ordinal)
    function Test-Start([string]$Label, [string]$Dir, [string]$Loc, [int]$WantRc, [switch]$MayRefuse, [string]$OtherCopy = '') {
        # -MayRefuse (only a directory named con): on Windows, no process may start there, or the
        # host may not enter it. Then status.ps1 must stop with exit 1 and name it before it reads
        # any install, which is safe too.
        # -OtherCopy <dir>: the one other directory the [ ] in <Dir> matches, an install too. Run as
        # 5.1 runs it (the pick shim, on every host; under pwsh 7 the caller has taken the edition
        # test out of that copy), and under 5.1 also with -File or the start shim's &, the copy of
        # status.ps1 in <dir> runs instead. It must stop with exit 1, naming the script the command
        # line names and itself, before it reads any install. pwsh 7 runs the named file, so there
        # the other starts read <Dir>.
        $tail = $Dir.Substring($work.Length) + ')'
        $refuse = $MayRefuse -and $onWindows
        foreach ($how in @('as 5.1 leaves it', 'as 5.1 leaves it, named relative to it', 'started there', 'started there, named relative to it',
                'as 5.1 runs it', 'as 5.1 runs it, named relative to it')) {
            $file = if ($how.EndsWith(', named relative to it', [StringComparison]::Ordinal)) { 'scripts/status.ps1' } else { $Dir + '/scripts/status.ps1' }
            $picked = $how.StartsWith('as 5.1 runs', [StringComparison]::Ordinal)
            if ($picked) { Start-Status $Dir @('-File', $pickShim, $file, $Loc) }
            elseif ($how.StartsWith('as 5.1', [StringComparison]::Ordinal)) { Start-Status $Dir @('-File', $startShim, $file, $Loc) }
            else { Start-Status $Dir @('-File', $file) }
            if ($null -ne $script:startError) {
                if ($refuse) { Write-Host "  SKIP  ${Label}, ${how}: no process starts there on this Windows ($($script:startError))" }
                else { Bad "${Label}, ${how}: a process starts there ($($script:startError))" }
                continue
            }
            if ($refuse -and ($script:errOut.IndexOf('status.ps1: cannot go back to ', [StringComparison]::Ordinal) -ge 0)) {
                Has "${Label}, ${how}: this Windows cannot enter it, and status.ps1 stops, naming it" $script:errOut.Replace('\', '/') ($tail.TrimEnd(')') + ', the directory it was started in: ')
                Same '...exit 1' 1 $script:rc
                Hasnt '...before it reads any install' $script:out 'SumelaOS status'
                continue
            }
            if ($OtherCopy -and ($picked -or -not $onCore)) {
                $e = $script:errOut.Replace('\', '/')
                Has "${Label}, ${how}: the other directory's copy runs and stops, naming the script the command line names" $e ($Dir.Substring($work.Length) + '/scripts/status.ps1, but this is ')
                Has '...and itself' $e ($OtherCopy.Substring($work.Length) + '/scripts/status.ps1: Windows PowerShell reads the [ ] in that path as a wildcard and can run another file that matches it.')
                Same '...exit 1' 1 $script:rc
                Hasnt '...before it reads any install' $script:out 'SumelaOS status'
                continue
            }
            $head = $script:out.Split([char]10)[0].Replace('\', '/')
            if ($head.EndsWith($tail, [StringComparison]::Ordinal)) { Ok "${Label}, ${how}: status.ps1 reads the install it was started in" }
            else { Bad "${Label}, ${how}: status.ps1 reads the install it was started in (wanted '...$tail', got '$head'; $($script:errOut))" }
            Same "...exit $WantRc" $WantRc $script:rc
            Same '...no error output' '' $script:errOut
        }
    }
    # [ ] that matches no directory: 5.1 starts in its own program directory.
    $i = $sd + '/one[1]/app'; New-Install $i
    Test-Start 'a path with [ ] that matches nothing' $i $hostDir 0
    # [ ] that matches exactly one other directory: 5.1 starts in that one, here another install
    # (with a pending signal, so reading it would also change the exit code). Before the stop, every
    # 5.1 start of this case read that install on the Windows CI lane; the likely reason, which this
    # case assumes, is that 5.1 ran that install's copy of status.ps1. That copy now stops. Under
    # pwsh 7 its edition test is taken out, so the pick shim's starts stop as they do under 5.1.
    $i = $sd + '/app[12]'; New-Install $i
    $sib = $sd + '/app1'; New-Install $sib; New-Imp $sib 'IMP-20261007-abcd.md' 'status: pending'
    if ($onCore) { Set-StopAsUnder51 ($sib + '/scripts/status.ps1') }
    Test-Start 'a path with [ ] that matches one other directory' $i $sib 0 -OtherCopy $sib
    # [ ] that matches several directories: 5.1 stays elsewhere, here the root of the drive.
    $i = $sd + '/multi[ab]'; New-Install $i
    foreach ($d in @('multia', 'multib')) { [void][IO.Directory]::CreateDirectory($sd + '/' + $d) }
    Test-Start 'a path with [ ] that matches several directories' $i ([IO.Path]::GetPathRoot($i)) 0
    # A last part that is a device name: 5.1 can start in its own program directory. No git
    # repository here (Git for Windows may not enter it either): status.ps1 reads it all the same.
    # A Windows that cannot make such a directory skips the case.
    $i = $sd + '/con'
    $why = $null
    try { New-Install $i -NoGit } catch { $why = $_.Exception.Message }
    if ($null -eq $why) { Test-Start 'a directory named con' $i $hostDir 0 -MayRefuse }
    elseif ($onWindows) { Write-Host "  SKIP  a directory named con: this Windows cannot make one ($why)" }
    else { Bad "a directory named con can be made ($why)" }
    # Called from a running session (pwsh -Command names no script), in another install than the
    # process directory: status.ps1 reads the install of the location it was called from.
    $a = $sd + '/session-a'; New-Install $a
    $b = $sd + '/session-b'; New-Install $b; New-Imp $b 'IMP-20261008-abcd.md' 'status: pending'
    Invoke-Status $a -CallIn $b
    $head = $out.Split([char]10)[0].Replace('\', '/')
    if ($head.EndsWith('/sd/session-b)', [StringComparison]::Ordinal)) { Ok 'called from a session elsewhere: status.ps1 keeps the location it was called from' }
    else { Bad "called from a session elsewhere: status.ps1 keeps the location it was called from (got '$head')" }
    Same '...exit 1 (that install''s pending signal)' 1 $rc
    # Called from a session started on another file named status.ps1 whose path holds [ ] (it
    # calls this one): this copy's path does not match that path read as a pattern, so 5.1 did not
    # run it in place of that file, and it keeps the session's location.
    $o = $sd + '/other[1]/scripts/status.ps1'
    Write-Utf8 $o ("Set-Location -LiteralPath '" + $b.Replace("'", "''") + "'" + $LF + "& '" + ($a + '/scripts/status.ps1').Replace("'", "''") + "'" + $LF + 'exit $LASTEXITCODE' + $LF)
    Start-Status $a @('-File', $o)
    $head = $script:out.Split([char]10)[0].Replace('\', '/')
    if ($head.EndsWith('/sd/session-b)', [StringComparison]::Ordinal)) { Ok 'called from a session started on another status.ps1 under [ ]: status.ps1 keeps the location it was called from' }
    else { Bad "called from a session started on another status.ps1 under [ ]: status.ps1 keeps the location it was called from (got '$head'; $($script:errOut))" }
    Same '...exit 1 (that install''s pending signal)' 1 $script:rc
    # pwsh 7 runs the file it is named, so the stop is for Windows PowerShell only. A pwsh 7 session
    # started on core[1]/scripts/status.ps1, a path with [ ] that matches core1, calls core1's
    # copy: that copy does not stop, and it reads the session's location. Under 5.1 that start runs
    # core1's copy itself, which stops (the app[12] case above).
    if ($onCore) {
        $c1 = $sd + '/core1'; New-Install $c1
        $o = $sd + '/core[1]/scripts/status.ps1'
        Write-Utf8 $o ("Set-Location -LiteralPath '" + $b.Replace("'", "''") + "'" + $LF + "& '" + ($c1 + '/scripts/status.ps1').Replace("'", "''") + "'" + $LF + 'exit $LASTEXITCODE' + $LF)
        Start-Status $a @('-File', $o)
        $head = $script:out.Split([char]10)[0].Replace('\', '/')
        if ($head.EndsWith('/sd/session-b)', [StringComparison]::Ordinal)) { Ok 'pwsh 7, called from a session started on a status.ps1 under [ ] that matches it: status.ps1 keeps the location it was called from' }
        else { Bad "pwsh 7, called from a session started on a status.ps1 under [ ] that matches it: status.ps1 keeps the location it was called from (got '$head'; $($script:errOut))" }
        Same '...exit 1 (that install''s pending signal)' 1 $script:rc
        Hasnt '...and does not stop' $script:errOut 'stopped before reading anything'
    } else { Write-Host '  SKIP  called from a pwsh 7 session started on a status.ps1 under [ ] that matches it (pwsh 7 only)' }
    # pwsh 7's -WorkingDirectory names the location to start in, and status.ps1 keeps it (Windows
    # PowerShell has no such switch).
    if ([string]::Equals([string]$PSVersionTable.PSEdition, 'Core', [StringComparison]::Ordinal)) {
        Invoke-Status $a -WorkDir $b
        $head = $out.Split([char]10)[0].Replace('\', '/')
        if ($head.EndsWith('/sd/session-b)', [StringComparison]::Ordinal)) { Ok 'started with -WorkingDirectory: status.ps1 keeps the location it names' }
        else { Bad "started with -WorkingDirectory: status.ps1 keeps the location it names (got '$head')" }
        Same '...exit 1 (that install''s pending signal)' 1 $rc
    } else { Write-Host '  SKIP  started with -WorkingDirectory (pwsh 7 only)' }
    # When it cannot go back (Set-Location fails, as it may on Windows for a device name),
    # status.ps1 stops (exit 1) and names the directory, rather than read the install where it is.
    # Simulated on every host: the shim makes Set-Location throw for the directory the process
    # started in, which only the guard asks for, and move as usual to any other.
    $i = $sd + '/refused'; New-Install $i -NoGit
    $refuseShim = $work + '/start-refused.ps1'
    Write-Utf8 $refuseShim ([string]::Join($LF, @('param([string]$Script, [string]$Location)', '$global:refusedDir = [Environment]::CurrentDirectory', 'Set-Location -LiteralPath $Location',
        'function global:Set-Location { [CmdletBinding()] param([string]$LiteralPath) if ([string]::Equals($LiteralPath, $global:refusedDir, [StringComparison]::Ordinal)) { throw "no entry: $LiteralPath" }; Microsoft.PowerShell.Management\Set-Location -LiteralPath $LiteralPath }',
        '& $Script', 'exit $LASTEXITCODE')) + $LF)
    Start-Status $i @('-File', $refuseShim, ($i + '/scripts/status.ps1'), $a)
    Same 'a start directory it cannot go back to: exit 1' 1 $script:rc
    Has '...naming it as the directory it was started in' $script:errOut.Replace('\', '/') '/sd/refused, the directory it was started in: no entry: '
    Hasnt '...before it reads any install' $script:out 'SumelaOS status'
} finally {
    # git writes its object files read-only: clear that first, or Windows refuses the delete.
    if ([IO.Directory]::Exists($work)) {
        Get-ChildItem -LiteralPath $work -Recurse -Force -File -ErrorAction SilentlyContinue | ForEach-Object { $_.IsReadOnly = $false }
        [IO.Directory]::Delete($work, $true)
    }
}

Write-Host ''
Write-Host "test_status_rows.ps1: $($script:pass) passed, $($script:fail) failed"
if ($script:fail -gt 0) { exit 1 }
exit 0
