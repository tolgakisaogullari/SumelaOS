# tests/test_status_rows.ps1 - the rows scripts/status.ps1 gained in v0.20.0, the PowerShell twin (R1-11).
#
# The Windows-native half of tests/test_status_rows.sh: the same cases against scripts/status.ps1.
#   t_pending_counts_status_line_only (5 IMP-*.md files, 3 pending -> 3; CRLF; README.md never
#   counted), t_partial_upgrade_attention (written by Write-SumelaRecord; pending_rerun, the
#   updater's exit 6, is attention too; complete is ok, unreadable is info), t_pending_steps_info (sumela-migrate.ps1 status; exit code unchanged;
#   status writes nothing), t_parity_attention_names_fixer (sumela-registry-parity.ps1 -Check;
#   unparseable-only names the hand fix), t_exit_code_unchanged_on_clean_fixture,
#   t_advice_names_the_running_host (status.ps1's host selection evaluated for PSEdition Desktop,
#   Core and none; no advice line names a host of its own; the cases above pin the form for the
#   host this suite runs on).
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
function New-Install([string]$Dir) {
    # The bash suite's mkinstall: a clean install at v0.20.0 with status's scripts, the parity and
    # migration twins and their libraries; two skills in parity; an improvement queue with no
    # pending signal; every other section info. A git repository with one commit.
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
    tgit -C $Dir init -q -b main | Out-Null
    tgit -C $Dir config user.email t@example.com | Out-Null
    tgit -C $Dir config user.name Test | Out-Null
    tgit -C $Dir config core.autocrlf false | Out-Null
    tgit -C $Dir add -A | Out-Null
    tgit -C $Dir commit -qm init | Out-Null
}
function Invoke-Status([string]$Dir) {
    # status.ps1 in its own process of this host, from <Dir>: $script:out (LF lines), $script:rc.
    Push-Location -LiteralPath $Dir
    try {
        $ErrorActionPreference = 'Continue'
        $o = & $hostExe -NoProfile -File (Join-Path $Dir 'scripts/status.ps1') 2>&1
        $script:rc = $LASTEXITCODE
        $script:out = [string]::Join($LF, @($o | ForEach-Object { ([string]$_).TrimEnd([char]13) }))
    } finally {
        Pop-Location
    }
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
    Same 'the sections, in order' 'Framework|Upgrade|Structure|Skill registry|Shared rules|IDE mirrors|Improvement queue|Git hooks|Secret scanning|Memory plugins' ([string]::Join('|', $titles.ToArray()))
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
