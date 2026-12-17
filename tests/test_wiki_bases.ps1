# tests/test_wiki_bases.ps1 - the PowerShell twin of sumela-wiki bases (R1-17) and its shared ref
# helpers, against the bash twin, byte for byte, under any culture.
#
#   t_ps_show_equals_bash_show                --show's lines, notices and exit code: configured,
#                                             missing, the fallback chain, nearest, ties, base
#                                             checkouts, detached, a stacked branch, a shallow clone
#   t_ps_detect_equals_bash_detect            git-flow with and without back-merges, nothing to
#                                             propose, the scale fixture with 12 more merge targets
#   t_ps_helpers_equal_bash_helpers           Import-WikiBases, Find-WikiHeadBase, Get-WikiHeadBase,
#                                             Get-WikiCandidateRefs, Get-WikiCopySources and
#                                             Get-WikiAllCopies print what the bash helpers print
#                                             (CRLF, BOM, NUL, no final newline, a tree, a missing
#                                             copy, an install in a subdirectory)
#   t_ps_ahead_behind_fallback                a git that rejects %(ahead-behind:...) (outside Windows:
#                                             a script named git first on PATH)
#   t_ps_write_runs_through_bash              --write delegates and changes the config
#   t_ps_usage_and_refusals                   exit 2 and 3, the same messages
#   t_ps_helpers_load_twice                   dot-sourcing twice keeps what was loaded
# The repositories come from the bash builders (tests/lib/wiki-bases-fixture.sh), run with bash
# (Git Bash on Windows, Get-GitBash). Without bash the suite SKIPs.
#
# Run:  pwsh -NoProfile -File tests/test_wiki_bases.ps1   (or: powershell -NoProfile -File ...)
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
    Write-Host "  SKIP  no bash ($($script:WikiGitBashWhy)): the bases twins are not compared"
    Write-Host ''
    Write-Host 'test_wiki_bases.ps1: 0 passed, 0 failed (skipped)'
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
function Invoke-Ps([string[]]$argList, [hashtable]$envs) { return Invoke-Child $hostExe (@('-NoProfile', '-File', $toolPs) + $argList) $work $envs }
function Invoke-Sh([string[]]$argList, [hashtable]$envs) { return Invoke-Child $bash (@((P $toolSh)) + $argList) $work $envs }
function Invoke-BashText([string]$text) {
    $f = Join-Path $work ('sh-' + [guid]::NewGuid().ToString('N') + '.sh')
    Write-Text $f ('set -u' + $LF + $text + $LF)
    return Invoke-Child $bash @((P $f)) $work $null
}
function Invoke-PsText([string]$text) {
    $f = Join-Path $work ('ps-' + [guid]::NewGuid().ToString('N') + '.ps1')
    $head = '$ErrorActionPreference = ''Stop''' + $LF + 'Set-StrictMode -Version Latest' + $LF +
        '$script:WikiToolDir = ''' + $toolDir + '''' + $LF + '$script:WikiToolRoot = ''' + $repoRoot + '''' + $LF +
        '$script:WikiSub = ''test''' + $LF + '. (Join-Path $script:WikiToolDir ''lib/wiki-common.ps1'')' + $LF +
        '. (Join-Path $script:WikiToolDir ''lib/wiki-bases.ps1'')' + $LF
    Write-Text $f ($head + $text + $LF)
    return Invoke-Child $hostExe @('-NoProfile', '-File', $f) $work $null
}
# Both twins with the same arguments: the same stdout, stderr and exit code.
function Compare-Twins([string]$label, [string[]]$argList, [hashtable]$envs) {
    $s = Invoke-Sh $argList $envs
    $p = Invoke-Ps $argList $envs
    if ([string]::Equals($s.Out, $p.Out, [StringComparison]::Ordinal) -and [string]::Equals($s.Err, $p.Err, [StringComparison]::Ordinal) -and ($s.Code -eq $p.Code)) {
        Ok "$label (exit $($s.Code))"
    } else {
        Bad "$label`n    bash exit $($s.Code):`n$($s.Out)$($s.Err)    pwsh exit $($p.Code):`n$($p.Out)$($p.Err)"
    }
    return $s
}

$work = Join-Path ([IO.Path]::GetTempPath()) ('wiki-bases-ps-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($work)
$work = Resolve-WikiPhysical ((Resolve-Path -LiteralPath $work).ProviderPath)
$w = P $work
$savedEnv = @{}
$envNames = @('XDG_STATE_HOME', 'LOCALAPPDATA', 'GIT_DIR', 'GIT_WORK_TREE', 'WIKI_PATH', 'SUMELA_SUMMARIES_DIR', 'GIT_CONFIG_NOSYSTEM', 'GIT_CONFIG_GLOBAL', 'WF_GITCONFIG', 'TMPDIR', 'TMP', 'TEMP')
foreach ($n in $envNames) { $savedEnv[$n] = [Environment]::GetEnvironmentVariable($n) }
try {
    foreach ($n in @('GIT_DIR', 'GIT_WORK_TREE', 'WIKI_PATH', 'SUMELA_SUMMARIES_DIR')) { [Environment]::SetEnvironmentVariable($n, [NullString]::Value) }
    $workTmp = Join-Path $work 'tmp'
    [void][IO.Directory]::CreateDirectory($workTmp)
    foreach ($n in @('TMPDIR', 'TMP', 'TEMP')) { [Environment]::SetEnvironmentVariable($n, $workTmp) }
    $env:GIT_CONFIG_NOSYSTEM = '1'
    # Only the caller's global core.autocrlf reaches the repositories (tests/lib/wiki-fixture.sh);
    # WF_GITCONFIG tells the bash builders the hermetic config is set already.
    $ErrorActionPreference = 'Continue'
    $callerAutocrlf = (@(& git config --global --get core.autocrlf 2>$null) -join '').Trim()
    $ErrorActionPreference = 'Stop'
    $gitconfig = Join-Path $work 'gitconfig'
    $gitEmpty = Join-Path $work 'git-empty'
    Write-Text $gitconfig ''; Write-Text $gitEmpty ''
    [void](tgit config --file $gitconfig core.attributesFile $gitEmpty)
    [void](tgit config --file $gitconfig core.excludesFile $gitEmpty)
    if ($callerAutocrlf.Length -gt 0) { [void](tgit config --file $gitconfig core.autocrlf $callerAutocrlf) }
    $env:GIT_CONFIG_GLOBAL = $gitconfig
    $env:WF_GITCONFIG = $gitconfig
    if ($onWindows) { $env:LOCALAPPDATA = Join-Path $work 'localappdata'; [void][IO.Directory]::CreateDirectory($env:LOCALAPPDATA) }
    else { $env:XDG_STATE_HOME = Join-Path $work 'state' }

    # The repositories, from the bash builders, in one bash run.
    $lib = P (Join-Path $repoRoot 'tests/lib')
    $r = Invoke-BashText ('. "' + $lib + '/wiki-scale-fixture.sh"; . "' + $lib + '/wiki-bases-fixture.sh"' + $LF +
        'wbf_gitflow "' + $w + '/gfy" yes && wbf_gitflow "' + $w + '/gfn" no && wf_build "' + $w + '/fx" &&' + $LF +
        'wsf_build "' + $w + '/sc" && wbf_lines "' + $w + '/sc/main" 12 11 60 || exit 1' + $LF +
        'wf_git "' + $w + '/fx/main" worktree add -q -b feature/stack "' + $w + '/fx/wt-stack" feature/beta-export &&' + $LF +
        'wf_write "' + $w + '/fx/wt-stack/src/stack.txt" stack && wf_commit "' + $w + '/fx/wt-stack" "feat: stacked" &&' + $LF +
        'wf_git "' + $w + '/fx/main" worktree add -q "' + $w + '/fx/wt-dev" develop &&' + $LF +
        'wf_git "' + $w + '/fx/main" worktree add -q --detach "' + $w + '/fx/wt-det" feature/beta-export')
    if ($r.Code -ne 0) { Bad ('building the repositories: ' + $r.Out + $r.Err); throw 'no fixtures' }
    Ok 'the repositories (git-flow twice, the small fixture, the scale fixture)'
    $F = Join-Path $work 'fx/main'

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_show_equals_bash_show'
    [void](Compare-Twins 'no configuration: the fallback chain' @('-C', (Join-Path $work 'fx/main'), 'bases', '--show') $null)
    [void](Compare-Twins 'a worktree, one base' @('-C', (Join-Path $work 'fx/wt-beta'), 'bases', '--show') $null)
    [void](tgit -C $F config --local sumela.baseRefs 'origin/main origin/develop')
    foreach ($d in @('main', 'wt-beta', 'wt-gamma', 'wt-stack', 'wt-dev', 'wt-det')) {
        [void](Compare-Twins ('two bases, ' + $d) @('-C', (Join-Path $work ('fx/' + $d)), 'bases', '--show') $null)
    }
    $s = Invoke-Sh @('-C', (Join-Path $work 'fx/wt-stack'), 'bases', '--show') $null
    Has 'the stacked branch finds develop (bash)' $s.Out 'HEAD: feature/stack -> origin/develop (the nearest base'
    [void](tgit -C $F config --local sumela.baseRefs 'origin/develop origin/main')
    [void](Compare-Twins 'a tie, in configured order' @('-C', (Join-Path $work 'fx/wt-gamma'), 'bases', '--show') $null)
    [void](tgit -C $F config --local sumela.baseRefs 'origin/gone a*b origin/main')
    $s = Compare-Twins 'a missing and a malformed configured name: the same notices' @('-C', $F, 'bases', '--show') $null
    Has '...the notice names the missing ref' $s.Err 'sumela.baseRefs names origin/gone, which is not a branch here'
    [void](tgit -C $F config --local sumela.baseRefs ' ')
    [void](Compare-Twins 'an empty value' @('-C', $F, 'bases', '--show') $null)
    [void](tgit -C $F config --local --unset sumela.baseRefs)
    $sh = Join-Path $work 'shallow'
    $url = 'file://' + (P (Join-Path $work 'fx/origin.git'))
    if ($onWindows) { $url = 'file:///' + (P (Join-Path $work 'fx/origin.git')) }
    [void](tgit clone -q --depth 1 $url $sh)
    $s = Compare-Twins 'a shallow clone: the same lines and note' @('-C', $sh, 'bases', '--show') $null
    Has '...the shallow note' $s.Err 'notice: this clone is shallow'

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_detect_equals_bash_detect'
    $s = Compare-Twins 'git-flow with back-merges' @('-C', (Join-Path $work 'gfy/main'), 'bases', '--detect') $null
    Same '...origin/develop first' ('origin/develop origin/main' + $LF) $s.Out
    $s = Compare-Twins 'git-flow without back-merges' @('-C', (Join-Path $work 'gfn/main'), 'bases', '--detect') $null
    Same '...origin/main first' ('origin/main origin/develop' + $LF) $s.Out
    [void](Compare-Twins 'nothing qualifies: the same message' @('-C', $F, 'bases', '--detect') $null)
    [void](Compare-Twins 'a shallow clone' @('-C', $sh, 'bases', '--detect') $null)
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $p = Invoke-Ps @('-C', (Join-Path $work 'sc/main'), 'bases', '--detect') $null
    $sw.Stop()
    $s = Invoke-Sh @('-C', (Join-Path $work 'sc/main'), 'bases', '--detect') $null
    Same 'the scale fixture: the same 10 refs' ($s.Code.ToString() + ' ' + $s.Out) ($p.Code.ToString() + ' ' + $p.Out)
    Same '...10 of them' 10 (@($s.Out.Trim().Split(' ')).Count)
    Write-Host ('  note: pwsh --detect on the scale fixture: ' + $sw.ElapsedMilliseconds + ' ms, process start included')

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_helpers_equal_bash_helpers'
    [void](tgit -C $F config --local sumela.baseRefs 'origin/HEAD origin/develop')
    $tp = 'docs/second-brain/wiki/_tasks/2026-01-10-sample.md'
    $rel = '_tasks/2026-01-10-sample.md'
    [void][IO.Directory]::CreateDirectory((Join-Path $work 'fx/main/docs/second-brain/wiki/_tasks'))
    [void][IO.Directory]::CreateDirectory((Join-Path $work 'fx/wt-beta/docs/second-brain/wiki/_tasks'))
    [IO.File]::WriteAllBytes((Join-Path $work ('fx/main/' + $tp)), $utf8.GetBytes('main wt' + [char]13 + $LF + 'line two'))
    [IO.File]::WriteAllBytes((Join-Path $work ('fx/wt-beta/' + $tp)), [byte[]](@(0xEF, 0xBB, 0xBF) + $utf8.GetBytes('beta wt ' + [char]0x00F6 + [char]0x015F + $LF)))
    # The refs' copies, written with plumbing in bash: no final newline; a directory at the path;
    # CRLF and a NUL.
    $put = 'put() { r="$1" ref="$2" p="$3" blob="$(printf "$4" | git -C "$1" hash-object -w --stdin)" &&' + $LF +
        '  rm -f "' + $w + '/idx" && GIT_INDEX_FILE="' + $w + '/idx" git -C "$r" read-tree "$ref" &&' + $LF +
        '  GIT_INDEX_FILE="' + $w + '/idx" git -C "$r" update-index --add --cacheinfo "100644,$blob,$p" &&' + $LF +
        '  t="$(GIT_INDEX_FILE="' + $w + '/idx" git -C "$r" write-tree)" &&' + $LF +
        '  c="$(GIT_AUTHOR_NAME=F GIT_AUTHOR_EMAIL=f@example.com GIT_COMMITTER_NAME=F GIT_COMMITTER_EMAIL=f@example.com git -C "$r" commit-tree "$t" -p "$ref" -m put)" &&' + $LF +
        '  git -C "$r" update-ref "$ref" "$c"; }' + $LF +
        'm="' + $w + '/fx/main"' + $LF +
        'put "$m" refs/remotes/origin/main "' + $tp + '" "origin main\nno final newline" &&' + $LF +
        'put "$m" refs/remotes/origin/develop "' + $tp + '/inner.md" "a directory here\n" &&' + $LF +
        'put "$m" refs/remotes/origin/feature/beta-export "' + $tp + '" "beta blob\r\nnul\000byte\n"'
    $r = Invoke-BashText $put
    if ($r.Code -ne 0) { Bad ('writing the refs'' copies: ' + $r.Err) }
    # A repository whose install is in a subdirectory.
    $u = Join-Path $work 'sub'
    $r = Invoke-BashText ('u="' + $w + '/sub"; mkdir -p "$u/app/.sumela" "$u/app/docs/second-brain/wiki/_tasks" && git init -q -b main "$u" &&' + $LF +
        'mkdir -p "$u/.git/fx-no-hooks" && git -C "$u" config core.hooksPath "$u/.git/fx-no-hooks" &&' + $LF +
        'printf "0.20.0\n" > "$u/app/.sumela/VERSION" && printf "sub copy\r\n" > "$u/app/docs/second-brain/wiki/' + $rel + '" &&' + $LF +
        'git -C "$u" add -A && GIT_AUTHOR_NAME=F GIT_AUTHOR_EMAIL=f@example.com GIT_COMMITTER_NAME=F GIT_COMMITTER_EMAIL=f@example.com git -C "$u" commit -qm init &&' + $LF +
        'git -C "$u" update-ref refs/remotes/origin/main main')
    if ($r.Code -ne 0) { Bad ('the subdirectory install: ' + $r.Err) }
    $dumpSh = 'WIKI_TOOL_DIR="' + (P $toolDir) + '"; WIKI_TOOL_ROOT="' + (P $repoRoot) + '"; WIKI_TOOL="$WIKI_TOOL_DIR/sumela-wiki.sh"; WIKI_SUB=test' + $LF +
        '. "$WIKI_TOOL_DIR/lib/wiki-common.sh"; . "$WIKI_TOOL_DIR/lib/wiki-bases.sh"' + $LF +
        'wiki_anchor "$1" && wiki_bases_load || exit 1' + $LF +
        'printf "refs=%s\nnames=%s\nfirst=%s\nsource=%s\n" "$BASE_REFS" "$BASE_NAMES" "$FIRST_BASE" "$BASE_SOURCE"' + $LF +
        'wiki_head_base_find || exit 1' + $LF +
        'printf "head=%s|%s|%s|%s|%s|%s|%s\n" "$HEAD_BASE" "$HEAD_BASE_NAME" "$HEAD_BASE_HOW" "$HEAD_ON_BASE" "$HEAD_REF" "$HEAD_BASE_COUNTS" "$(wiki_head_base)"' + $LF +
        'echo candidates:; wiki_candidate_refs || exit 1' + $LF +
        'echo sources:; wiki_copy_sources "$2" || exit 1' + $LF +
        'echo copies:; wiki_all_copies "$2" || exit 1'
    # The PowerShell dump: param() first, then the libraries loaded as a module loads them.
    $dumpPs = 'param([string]$Dir, [string]$Rel)' + $LF +
        '$ErrorActionPreference = ''Stop''' + $LF + 'Set-StrictMode -Version Latest' + $LF +
        '$script:WikiToolDir = ''' + $toolDir + '''' + $LF + '$script:WikiToolRoot = ''' + $repoRoot + '''' + $LF + '$script:WikiSub = ''test''' + $LF +
        '. (Join-Path $script:WikiToolDir ''lib/wiki-common.ps1'')' + $LF + '. (Join-Path $script:WikiToolDir ''lib/wiki-bases.ps1'')' + $LF +
        'Initialize-WikiAnchor $Dir' + $LF +
        'if (-not (Import-WikiBases)) { exit 1 }' + $LF +
        '$o = ''refs='' + [string]::Join('' '', $script:WikiBaseRefs) + "`n" + ''names='' + [string]::Join('' '', $script:WikiBaseNames) + "`n" + ''first='' + $script:WikiFirstBase + "`n" + ''source='' + $script:WikiBaseSource + "`n"' + $LF +
        'if (-not (Find-WikiHeadBase)) { exit 1 }' + $LF +
        '$on = ''false''; if ($script:WikiHeadOnBase) { $on = ''true'' }' + $LF +
        '$hb = Get-WikiHeadBase; if ($null -eq $hb) { $hb = '''' }' + $LF +
        '$o += ''head='' + $script:WikiHeadBase + ''|'' + $script:WikiHeadBaseName + ''|'' + $script:WikiHeadBaseHow + ''|'' + $on + ''|'' + $script:WikiHeadRef + ''|'' + $script:WikiHeadBaseCounts + ''|'' + $hb + "`n"' + $LF +
        '$c = Get-WikiCandidateRefs; if ($null -eq $c) { exit 1 }' + $LF +
        '$o += "candidates:`n"; foreach ($x in $c) { $o += $x + "`n" }' + $LF +
        '$s = Get-WikiCopySources $Rel; if ($null -eq $s) { exit 1 }' + $LF +
        '$o += "sources:`n"; foreach ($x in $s) { $o += $x + "`n" }' + $LF +
        '$a = Get-WikiAllCopies $Rel; if ($null -eq $a) { exit 1 }' + $LF +
        '$o += "copies:`n"; foreach ($x in $a) { $o += $x + "`n" }' + $LF +
        'Write-WikiOut $o' + $LF
    $fSh = Join-Path $work 'dump.sh'; Write-Text $fSh ('set -u' + $LF + $dumpSh + $LF)
    $fPs = Join-Path $work 'dump.ps1'; Write-Text $fPs $dumpPs
    foreach ($case in @(@('fx/main', $rel), @('fx/wt-stack', $rel), @('fx/wt-det', $rel), @('fx/wt-gamma', '_tasks/none.md'), @('sub/app', $rel))) {
        $dir = Join-Path $work $case[0]
        $s = Invoke-Child $bash @((P $fSh), (P $dir), $case[1]) $work $null
        $p = Invoke-Child $hostExe @('-NoProfile', '-File', $fPs, $dir, $case[1]) $work $null
        if ([string]::Equals($s.Out, $p.Out, [StringComparison]::Ordinal) -and ($s.Code -eq 0) -and ($p.Code -eq 0) -and [string]::Equals($s.Err, $p.Err, [StringComparison]::Ordinal)) {
            Ok ('the helpers agree in ' + $case[0])
        } else {
            Bad ('the helpers in ' + $case[0] + "`n    bash exit $($s.Code):`n$($s.Out)$($s.Err)    pwsh exit $($p.Code):`n$($p.Out)$($p.Err)")
        }
        if ($case[0] -ceq 'fx/main') { $mainDump = $s.Out }
    }
    Has 'the copies: worktree text first, CR and BOM dropped' $mainDump ('copies:' + $LF + 'main wt' + $LF + 'line two' + $LF + 'beta wt ' + [char]0x00F6 + [char]0x015F + $LF + 'origin main' + $LF + 'no final newline' + $LF + 'beta blob' + $LF + 'nul' + [char]1 + 'byte' + $LF)
    Has 'the sources: one line per copy' $mainDump ('ref' + [char]9 + 'refs/remotes/origin/main' + $LF + 'ref' + [char]9 + 'refs/remotes/origin/feature/beta-export' + $LF + 'copies:')
    Has 'the bases: origin/HEAD resolved' $mainDump ('refs=refs/remotes/origin/main refs/remotes/origin/develop' + $LF + 'names=origin/HEAD origin/develop' + $LF)
    $r = Invoke-PsText ('Initialize-WikiAnchor ''' + $F + '''' + $LF + '$x = Get-WikiCopySources ''../x''; if ($null -eq $x) { exit 7 }')
    Same 'a path outside the wiki: $null, said why' '7 True' ($r.Code.ToString() + ' ' + $r.Err.Contains('is not a path relative to the wiki directory'))

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_ahead_behind_fallback'
    [void](tgit -C $F config --local sumela.baseRefs 'origin/main origin/develop')
    if ($onWindows) { Skip 'a git wrapper script on PATH: outside Windows only' }
    else {
        $gw = Join-Path $work 'gitw'
        [void][IO.Directory]::CreateDirectory($gw)
        $real = (Get-Command git -CommandType Application)[0].Path
        Write-Text (Join-Path $gw 'git') ('#!/bin/sh' + $LF + 'printf ''%s\n'' "$*" >> "' + (P $gw) + '/git.log"' + $LF +
            'for a in "$@"; do case "$a" in *ahead-behind*) echo "fatal: unknown field name: ahead-behind:HEAD" >&2; exit 128 ;; esac; done' + $LF +
            'exec "' + $real + '" "$@"' + $LF)
        & chmod 755 (Join-Path $gw 'git')
        $envs = @{ PATH = ($gw + [IO.Path]::PathSeparator + $env:PATH) }
        $plain = Invoke-Sh @('-C', (Join-Path $work 'fx/wt-stack'), 'bases', '--show') $null
        $s = Compare-Twins 'a git without %(ahead-behind:...): the same lines' @('-C', (Join-Path $work 'fx/wt-stack'), 'bases', '--show') $envs
        Same '...as with it' $plain.Out $s.Out
        $log = [IO.File]::ReadAllText((Join-Path $gw 'git.log'))
        Same '...both counted with rev-list --count (2 bases, 2 twins)' 4 ([regex]::Matches($log, 'rev-list --count')).Count
    }

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_write_runs_through_bash'
    $g = Join-Path $work 'gfy/main'
    $p = Invoke-Ps @('-C', $g, 'bases', '--write', 'origin/develop  origin/main') $null
    Same '--write through bash: exit 0 and its line' ('0 sumela.baseRefs: origin/develop origin/main' + $LF) ($p.Code.ToString() + ' ' + $p.Out)
    Same '...the config holds it' 'origin/develop origin/main' (tgit -C $g config --local --get sumela.baseRefs)
    $p = Invoke-Ps @('-C', $g, 'bases', '--write', 'origin/nope') $null
    Same '...an unknown ref: exit 3, unchanged' '3 origin/develop origin/main' ($p.Code.ToString() + ' ' + (tgit -C $g config --local --get sumela.baseRefs))
    [void](Compare-Twins 'the configured git-flow bases' @('-C', $g, 'bases', '--show') $null)

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_usage_and_refusals'
    [void](Compare-Twins 'no argument' @('-C', $F, 'bases') $null)
    [void](Compare-Twins 'an unknown argument' @('-C', $F, 'bases', '--bogus') $null)
    [void](Compare-Twins '--show with an argument' @('-C', $F, 'bases', '--show', 'x') $null)
    [void](Compare-Twins '--detect with an argument' @('-C', $F, 'bases', '--detect', 'x') $null)
    $ng = Join-Path $work 'nogit'
    [void][IO.Directory]::CreateDirectory((Join-Path $ng '.sumela'))
    $s = Compare-Twins 'not a git work tree' @('-C', $ng, 'bases', '--show') $null
    Same '...exit 3' 3 $s.Code

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_helpers_load_twice'
    $r = Invoke-PsText ('Initialize-WikiAnchor ''' + $F + '''' + $LF +
        '[void](Import-WikiBases); $a = [string]::Join('' '', $script:WikiBaseRefs)' + $LF +
        '. (Join-Path $script:WikiToolDir ''lib/wiki-bases.ps1'')' + $LF +
        'if (-not $script:WikiBasesLoaded) { exit 5 }' + $LF +
        '[void](Import-WikiBases); Write-WikiOut ($a + ''|'' + [string]::Join('' '', $script:WikiBaseRefs) + "`n")')
    Same 'a second dot-source keeps what was loaded' ('0 refs/remotes/origin/main refs/remotes/origin/develop|refs/remotes/origin/main refs/remotes/origin/develop' + $LF) ($r.Code.ToString() + ' ' + $r.Out)
    $r = Invoke-PsText ('$x = 1')
    Same 'loading prints nothing' '0||' ($r.Code.ToString() + '|' + $r.Out + '|' + $r.Err)
} catch {
    Bad ('the suite stopped: ' + $_.Exception.Message + ' ' + $_.InvocationInfo.PositionMessage)
} finally {
    foreach ($n in $envNames) {
        if ($null -eq $savedEnv[$n]) { [Environment]::SetEnvironmentVariable($n, [NullString]::Value) } else { [Environment]::SetEnvironmentVariable($n, [string]$savedEnv[$n]) }
    }
    try { [IO.Directory]::Delete($work, $true) } catch { Write-Host "  note: could not remove $work" }
}

Write-Host ''
Write-Host "test_wiki_bases.ps1: $($script:pass) passed, $($script:fail) failed"
if ($script:fail -gt 0) { exit 1 }
exit 0
