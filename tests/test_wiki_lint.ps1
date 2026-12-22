# tests/test_wiki_lint.ps1 - the PowerShell twin of sumela-wiki lint (R1-22) against the bash twin,
# byte for byte (stdout, stderr and exit code), under any culture.
#
#   t_ps_lint_equals_bash_lint   every mode over the states of tests/lib/wiki-lint-fixture.sh
#                                (wl_states): a clean wiki, every whole-file finding, every
#                                diff-scoped one staged, committed, unstaged and untracked (odd names),
#                                a CRLF checkout, a merge, a cherry-pick and a squash in progress, a
#                                base nothing names, pages renamed and split, no commit yet, no wiki, no
#                                git, an install in a subdirectory, no developer key, another WIKI_PATH;
#                                --all, --summary, --strict, --no-budget, --file; usage errors
#   t_ps_last_run_record         the record of the last run: the same fields from either twin
#   t_ps_errors_exit_0           no budgets table, a missing module: one line, exit 0; --strict 1; no
#                                Git Bash: the page checks print, one line says what was not checked
#   t_ps_hook_index              GIT_INDEX_FILE names the index --staged judges
# The repositories come from a bash builder run with bash (Git Bash on Windows, Get-GitBash).
# Without bash the suite SKIPs.
#
# Run:  pwsh -NoProfile -File tests/test_wiki_lint.ps1   (or: powershell -NoProfile -File ...)
# Exit 0 = all assertions passed, 1 = a failure (printed above).
# Keep this file ASCII-only: Windows PowerShell 5.1 reads a script without a BOM as ANSI.

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$repoRoot = Split-Path -Parent $PSScriptRoot
$toolDir = Join-Path $repoRoot '.sumela/skills/using-second-brain/scripts'
$toolPs = Join-Path $toolDir 'sumela-wiki.ps1'
$toolSh = Join-Path $toolDir 'sumela-wiki.sh'

$script:WikiToolDir = $toolDir
$script:WikiToolRoot = $repoRoot
$script:WikiSub = 'test'
. (Join-Path $toolDir 'lib/wiki-common.ps1')

$script:pass = 0
$script:fail = 0
function Ok([string]$m) { Write-Host "  PASS  $m"; $script:pass++ }
function Bad([string]$m) { Write-Host "  FAIL  $m"; $script:fail++ }
function Skip([string]$m) { Write-Host "  SKIP  $m" }
function Same([string]$label, $expected, $got) {
    if ([string]::Equals([string]$expected, [string]$got, [StringComparison]::Ordinal)) { Ok $label } else { Bad "$label (expected '$expected', got '$got')" }
}
function Has([string]$label, [string]$text, [string]$want) {
    if ($text.IndexOf($want, [StringComparison]::Ordinal) -ge 0) { Ok $label } else { Bad "$label (wanted '$want' in '$text')" }
}
$utf8 = New-Object System.Text.UTF8Encoding $false
$onWindows = ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT)
$LF = [string][char]10
function Write-Text([string]$path, [string]$text) { [IO.File]::WriteAllText($path, $text, $utf8) }
function tgit {
    $ErrorActionPreference = 'Continue'
    $out = & git @args 2>&1
    if ($LASTEXITCODE -ne 0) { throw "git $($args -join ' ') failed: $out" }
    return (@($out | ForEach-Object { [string]$_ }) -join $LF)
}

if ($PSVersionTable.PSEdition -ceq 'Desktop') { $hostExe = Join-Path $PSHOME 'powershell.exe' }
elseif ($onWindows) { $hostExe = Join-Path $PSHOME 'pwsh.exe' }
else { $hostExe = Join-Path $PSHOME 'pwsh' }
if (-not [IO.File]::Exists($hostExe)) { $hostExe = [Diagnostics.Process]::GetCurrentProcess().MainModule.FileName }
$bash = Get-GitBash
$bashPath = $script:WikiGitBashExtraPath
if (-not $bash) {
    Write-Host "  SKIP  no bash ($($script:WikiGitBashWhy)): the lint twins are not compared"
    Write-Host ''
    Write-Host 'test_wiki_lint.ps1: 0 passed, 0 failed (skipped)'
    exit 0
}

function ConvertTo-ArgumentText([string]$Value) {
    if ($Value.Length -gt 0 -and $Value.IndexOfAny([char[]]" `t`n`v`"") -lt 0) { return $Value }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append([char]34)
    $slashes = 0
    foreach ($ch in $Value.ToCharArray()) {
        if ([int]$ch -eq 92) { $slashes++; continue }
        if ([int]$ch -eq 34) { [void]$sb.Append([char]92, 2 * $slashes + 1) }
        elseif ($slashes -gt 0) { [void]$sb.Append([char]92, $slashes) }
        $slashes = 0
        [void]$sb.Append($ch)
    }
    [void]$sb.Append([char]92, 2 * $slashes)
    [void]$sb.Append([char]34)
    return $sb.ToString()
}
function Invoke-Child([string]$exe, [string[]]$argList, [string]$dir, [hashtable]$envs) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    $psi.WorkingDirectory = $dir
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = $utf8
    $psi.StandardErrorEncoding = $utf8
    if ($onWindows -and [string]::Equals([IO.Path]::GetFileName($exe), 'bash.exe', [StringComparison]::OrdinalIgnoreCase)) {
        $psi.Arguments = [string]::Join(' ', @($argList | ForEach-Object { '"' + $_.Replace('\', '/') + '"' }))
        if ($bashPath) { $psi.EnvironmentVariables['PATH'] = $bashPath + ';' + $psi.EnvironmentVariables['PATH'] }
    } else {
        $psi.Arguments = [string]::Join(' ', @($argList | ForEach-Object { ConvertTo-ArgumentText $_ }))
    }
    if ($envs) { foreach ($k in $envs.Keys) { $psi.EnvironmentVariables[$k] = [string]$envs[$k] } }
    $p = [Diagnostics.Process]::Start($psi)
    try {
        $p.StandardInput.Close()
        $o = $p.StandardOutput.ReadToEndAsync(); $e = $p.StandardError.ReadToEndAsync()
        $p.WaitForExit()
        return [pscustomobject]@{ Out = $o.Result; Err = $e.Result; Code = $p.ExitCode }
    } finally { $p.Dispose() }
}
function P([string]$path) { return $path.Replace('\', '/') }
function Invoke-Ps([string[]]$argList) { return Invoke-Child $hostExe (@('-NoProfile', '-File', $toolPs) + $argList) $work $null }
function Invoke-Sh([string[]]$argList) { return Invoke-Child $bash (@((P $toolSh)) + $argList) $work $null }
function Invoke-BashText([string]$text) {
    $f = Join-Path $work ('sh-' + [guid]::NewGuid().ToString('N') + '.sh')
    Write-Text $f ('set -u' + $LF + $text + $LF)
    return Invoke-Child $bash @((P $f)) $work $null
}
# Both twins with the same arguments: the same stdout, stderr and exit code.
function Compare-Twins([string]$label, [string[]]$argList) {
    $s = Invoke-Sh $argList
    $p = Invoke-Ps $argList
    if ([string]::Equals($s.Out, $p.Out, [StringComparison]::Ordinal) -and [string]::Equals($s.Err, $p.Err, [StringComparison]::Ordinal) -and ($s.Code -eq $p.Code)) {
        Ok "$label (exit $($s.Code), $($utf8.GetByteCount($s.Out)) B)"
    } else {
        Bad "$label`n    bash exit $($s.Code):`n$($s.Out)$($s.Err)    pwsh exit $($p.Code):`n$($p.Out)$($p.Err)"
    }
    return $s
}

$work = Join-Path ([IO.Path]::GetTempPath()) ('wiki-lint-ps-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($work)
$work = Resolve-WikiPhysical ((Resolve-Path -LiteralPath $work).ProviderPath)
$w = P $work
$savedEnv = @{}
$envNames = @('XDG_STATE_HOME', 'LOCALAPPDATA', 'GIT_DIR', 'GIT_WORK_TREE', 'WIKI_PATH', 'SUMELA_SUMMARIES_DIR', 'GIT_CONFIG_NOSYSTEM', 'GIT_CONFIG_GLOBAL', 'WF_GITCONFIG', 'TMPDIR', 'TMP', 'TEMP', 'GIT_AUTHOR_EMAIL', 'GIT_INDEX_FILE')
foreach ($n in $envNames) { $savedEnv[$n] = [Environment]::GetEnvironmentVariable($n) }
try {
    foreach ($n in @('GIT_DIR', 'GIT_WORK_TREE', 'WIKI_PATH', 'SUMELA_SUMMARIES_DIR', 'GIT_AUTHOR_EMAIL', 'GIT_INDEX_FILE')) { [Environment]::SetEnvironmentVariable($n, [NullString]::Value) }
    $workTmp = Join-Path $work 'tmp'
    [void][IO.Directory]::CreateDirectory($workTmp)
    foreach ($n in @('TMPDIR', 'TMP', 'TEMP')) { [Environment]::SetEnvironmentVariable($n, $workTmp) }
    $env:GIT_CONFIG_NOSYSTEM = '1'
    $gitconfig = Join-Path $work 'gitconfig'
    $gitEmpty = Join-Path $work 'git-empty'
    Write-Text $gitconfig ''; Write-Text $gitEmpty ''
    [void](tgit config --file $gitconfig core.attributesFile $gitEmpty)
    [void](tgit config --file $gitconfig core.excludesFile $gitEmpty)
    $env:GIT_CONFIG_GLOBAL = $gitconfig
    $env:WF_GITCONFIG = $gitconfig
    if ($onWindows) { $env:LOCALAPPDATA = Join-Path $work 'localappdata'; [void][IO.Directory]::CreateDirectory($env:LOCALAPPDATA) }
    else { $env:XDG_STATE_HOME = Join-Path $work 'state' }

    $ci = [Globalization.CultureInfo]::CurrentCulture.Name
    $r = Invoke-Child $hostExe @('-NoProfile', '-Command', '[Globalization.CultureInfo]::CurrentCulture.Name') $work $null
    Write-Host ("  note  culture: this suite " + $ci + ", a child pwsh " + $r.Out.Trim())
    $r = Invoke-BashText ('WORK="' + $w + '"; . "' + (P $repoRoot) + '/tests/lib/wiki-fixture.sh"; . "' + (P $repoRoot) + '/tests/lib/wiki-lint-fixture.sh"; WF_T0="$(( $(date +%s) - 3600 ))"; wl_states "$WORK/s"')
    if ($r.Code -ne 0) { throw ('building the repositories: ' + $r.Out + $r.Err) }
    $s = $w + '/s'

    Write-Host '== t_ps_lint_equals_bash_lint'
    # state -> the modes compared on it, one per string
    $states = @(
        @('clean', '', '--summary', '--staged', '--branch'), @('nokey', '--summary', '--branch --summary'),
        @('whole', '', '--summary', '--strict', '--no-budget'),
        @('staged', '', '--staged', '--staged --all', '--staged --summary', '--staged --no-budget --all', '--changed --all', '--branch --all', '--strict --new-only'),
        @('committed', '--staged', '--branch --all'), @('crlf', '', '--staged --all'), @('merge', '--staged', '--changed --all'), @('squash', '--staged', '--branch'), @('pick', '--staged', '--changed --all'), @('nobase', '--branch', '--branch --summary', '--strict --new-only'), @('moved', '--staged', '--branch'),
        @('orphan', '--staged --all', '--changed', '--branch'), @('nowiki', '', '--staged', '--summary'), @('plain', '', '--staged', '--changed', '--strict --new-only'), @('sub/pkg', '', '--staged --all'))
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach ($st in $states) {
        $d = $st[0]
        for ($k = 1; $k -lt $st.Length; $k++) {
            [string[]]$m = @($st[$k].Split([char]32) | Where-Object { $_.Length -gt 0 })
            $x = Compare-Twins ($d + ': lint ' + $st[$k]) (@('-C', ($s + '/' + $d), 'lint') + $m)
            foreach ($l in $x.Out.Split([char]10)) { if ($l -cmatch '\A(W[0-9]{2})( \(info\))? ') { [void]$seen.Add($Matches[1]) } }
        }
    }
    $want = @('W01', 'W03', 'W04', 'W05', 'W06', 'W07', 'W08', 'W09', 'W10', 'W11', 'W12', 'W13', 'W14', 'W15', 'W16', 'W18', 'W20', 'W21', 'W22', 'W23', 'W24')
    Same 'the states bring out every check but W02, W17 and W25 (their own cases)' '' ([string]::Join(' ', @($want | Where-Object { -not $seen.Contains($_) })))
    $env:WIKI_PATH = 'kb [a] b'
    $x = Compare-Twins 'moved, WIKI_PATH with a space and brackets: lint --staged' @('-C', ($s + '/moved'), 'lint', '--staged'); Has '...its page is found' $x.Out 'W03 kb [a] b/sub/p.md:1:'
    [Environment]::SetEnvironmentVariable('WIKI_PATH', [NullString]::Value)
    [void](Compare-Twins 'committed: lint --merges HEAD~1..HEAD' @('-C', ($s + '/committed'), 'lint', '--merges', 'HEAD~1..HEAD'))
    foreach ($f in @('_INDEX.md', 'docs/second-brain/wiki/insights/a-page.md', 'insights/b c.md', '_tasks/2026-01-08-old.md', '_team/dev-one/wrong.md', 'topic.md', 'architecture-decisions.md', 'nope.md')) { [void](Compare-Twins ('whole: lint --file ' + $f) @('-C', ($s + '/whole'), 'lint', '--file', $f)) }
    foreach ($u in @(@('--staged', '--changed'), @('--file'), @('--merges'), @('--merges', '--x'), @('--new-only'), @('--strict', '--new-only', '--merges', 'x'), @('--nope'), @('x'))) { [void](Compare-Twins ('usage: lint ' + ($u -join ' ')) (@('-C', ($s + '/clean'), 'lint') + $u)) }
    # W02 and W17: a line budget a local row pins; a current state without a heading the digest knows
    [void][IO.Directory]::CreateDirectory($s + '/clean/.sumela')
    Write-Text ($s + '/clean/.sumela/context-budgets.local.tsv') ("wiki-page`t_INDEX.md`t500`t20`t150`tyes`tsmall`nwiki-page`tactive-project-context.md`t9`t-`t-`tyes`tno`n")
    Write-Text ($s + '/clean/docs/second-brain/wiki/active-project-context.md') ("---`ntype: core`n---`n`n# Durum`n`n## Odak`n`n- x`n")
    $x = Compare-Twins 'clean, a local budgets row and a translated current state: lint' @('-C', ($s + '/clean'), 'lint'); Has '...W02' $x.Out 'W02 (info)'; Has '...W17' $x.Out 'W17 (info)'
    [void](tgit -C ($s + '/clean') config sumela.looseningWords 'ohne test')

    Write-Host '== t_ps_last_run_record'
    $rec = $s + '/whole/.git/sumela-wiki/lint-last.tsv'
    [IO.File]::Delete($rec); [void](Invoke-Sh @('-C', ($s + '/whole'), 'lint', '--summary')); $a = [IO.File]::ReadAllText($rec, $utf8).Split([char]9)
    [IO.File]::Delete($rec); $x = Invoke-Ps @('-C', ($s + '/whole'), 'lint', '--summary'); $b = [IO.File]::ReadAllText($rec, $utf8).Split([char]9)
    Same 'six fields from each twin' '6 6' ([string]$a.Length + ' ' + $b.Length)
    Same '...the same but for the stamp' ($a[0] + $a[1] + $a[3] + $a[4] + $a[5]) ($b[0] + $b[1] + $b[3] + $b[4] + $b[5]); Same '...the last is the summary line' $x.Out $b[5]
    Same '...the stamp is a UTC one' $true ($b[2] -cmatch '\A[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z\z')

    Write-Host '== t_ps_errors_exit_0'
    $bt = $w + '/bt'
    $r = Invoke-BashText ('mkdir -p "' + $bt + '/.sumela" "' + $bt + '/scripts/lib"; . "' + (P $repoRoot) + '/tests/lib/wiki-fixture.sh"; wf_install_tool "' + $bt + '"')
    $btPs = $bt + '/.sumela/skills/using-second-brain/scripts/sumela-wiki.ps1'
    [IO.File]::Move($bt + '/scripts/lib/sumela-context-budgets.tsv', $bt + '/kept.tsv')
    foreach ($m in @(@('--staged'), @())) {
        $x = Invoke-Child $hostExe (@('-NoProfile', '-File', $btPs, '-C', ($s + '/staged'), 'lint') + $m) $work $null
        Same ('no budgets table, lint ' + ($m -join ' ') + ': exit 0, no finding') '0||1' ([string]$x.Code + '|' + $x.Out + '|' + ($x.Err.Split([char]10).Length - 1)); Has '...one line' $x.Err 'sumela-wiki: lint failed to run ('
    }
    $x = Invoke-Child $hostExe @('-NoProfile', '-File', $btPs, '-C', ($s + '/staged'), 'lint', '--staged', '--strict') $work $null; Same '...--strict: exit 1' 1 $x.Code
    [IO.File]::Move($bt + '/kept.tsv', $bt + '/scripts/lib/sumela-context-budgets.tsv'); [IO.File]::Delete($bt + '/.sumela/skills/using-second-brain/scripts/lib/wiki-task-merge.sh')
    $x = Invoke-Child $hostExe @('-NoProfile', '-File', $btPs, '-C', ($s + '/staged'), 'lint', '--staged') $work $null
    Same 'the record module missing: exit 0' 0 $x.Code; Has '...said' $x.Err 'lint failed to run (the task-record checks: '; Has '...the page checks stand' $x.Out 'W18 docs/second-brain/wiki/_INDEX.md'
    if (-not $onWindows) {
        $nb = $w + '/nobash'; [void][IO.Directory]::CreateDirectory($nb); $gitExe = (Get-Command git -CommandType Application)[0].Path
        [void](New-Item -ItemType SymbolicLink -Path ($nb + '/git') -Target $gitExe)
        $x = Invoke-Child $hostExe @('-NoProfile', '-File', $toolPs, '-C', ($s + '/staged'), 'lint', '--staged') $work @{ PATH = $nb }
        Same 'no bash: exit 0' 0 $x.Code; Has '...says what was not checked' $x.Err 'they run through Git Bash, and there is none here'; Has '...the page checks stand' $x.Out 'W18 docs/second-brain/wiki/_INDEX.md'
    }

    Write-Host '== t_ps_hook_index'
    $idx = $w + '/other.index'; [IO.File]::Copy($s + '/committed/.git/index', $idx)
    $r = Invoke-Child 'git' @('-C', ($s + '/committed'), 'rm', '-q', '--cached', 'docs/second-brain/wiki/_tasks/2026-01-05-alpha.md') $work @{ GIT_INDEX_FILE = $idx }
    foreach ($e in @(@{ GIT_INDEX_FILE = $idx }, @{})) {
        $x = Invoke-Child $hostExe @('-NoProfile', '-File', $toolPs, '-C', ($s + '/committed'), 'lint', '--staged') $work $e
        if ($e.Count) { Has 'the index GIT_INDEX_FILE names: judged' $x.Out 'the record is deleted' } else { Same 'the repository''s own: nothing' '' $x.Out }
    }
} catch {
    Bad ('the suite stopped: ' + $_.Exception.Message + ' ' + $_.InvocationInfo.PositionMessage)
} finally {
    foreach ($n in $envNames) {
        if ($null -eq $savedEnv[$n]) { [Environment]::SetEnvironmentVariable($n, [NullString]::Value) } else { [Environment]::SetEnvironmentVariable($n, [string]$savedEnv[$n]) }
    }
    try { [IO.Directory]::Delete($work, $true) } catch { Write-Host "  note: could not remove $work" }
}

Write-Host ''
Write-Host "test_wiki_lint.ps1: $($script:pass) passed, $($script:fail) failed"
if ($script:fail -gt 0) { exit 1 }
exit 0
