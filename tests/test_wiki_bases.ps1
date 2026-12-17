# tests/test_wiki_bases.ps1 - the PowerShell twin of sumela-wiki bases (R1-17) and its shared ref
# helpers, against the bash twin, byte for byte, under any culture.
#
#   t_ps_show_equals_bash_show                --show's lines, notices and exit code: configured,
#                                             missing, ambiguous, the fallback chain (a dangling
#                                             origin/HEAD), nearest and its ties, base checkouts (by
#                                             name, another remote, a / in its name), branches started
#                                             from origin/<base>, detached, unborn, a shallow clone,
#                                             GIT_CONFIG in the environment
#   t_ps_detect_equals_bash_detect            git-flow with and without back-merges, branches at the
#                                             bases' tips, a synced feature, an epic that out-counts
#                                             main, a stale synced branch, a release line, nothing to
#                                             propose, the scale fixture with 12 more merge targets
#   t_ps_helpers_equal_bash_helpers           Import-WikiBases, Find-WikiHeadBase, Get-WikiHeadBase,
#                                             Get-WikiCandidateRefs, Get-WikiCopySources, Get-WikiCopies
#                                             (framed as bash frames) and Get-WikiAllCopies print what
#                                             the bash helpers print (CRLF, BOM, NUL in a blob and a
#                                             file, no final newline, a tree, a forged frame, an empty
#                                             copy, links, a missing copy, an install in a subdirectory)
#   t_ps_copies_all_and_distinct              -All finds a record beyond the 40 newest or 30 days;
#                                             -Distinct prints each ref blob once (review 2)
#   t_ps_helpers_fail_as_bash                 git failing, a partial clone (a blob, a tree never
#                                             fetched), a missing root tree, subtree and blob, an
#                                             unreadable worktree copy: $null, the same messages
#   t_ps_ahead_behind_fallback                a git that rejects %(ahead-behind:...) (outside Windows:
#                                             a script named git first on PATH)
#   t_ps_write_runs_through_bash              --write delegates and changes the config
#   t_ps_usage_and_refusals                   exit 2 and 3, the same messages
#   t_ps_helpers_load_twice                   dot-sourcing twice keeps what was loaded; Reset-WikiBases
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
function Show-Diff($s, $p) { return "`n    bash exit $($s.Code):`n$($s.Out)$($s.Err)    pwsh exit $($p.Code):`n$($p.Out)$($p.Err)" }
# Both twins with the same arguments: the same stdout, stderr and exit code.
function Compare-Twins([string]$label, [string[]]$argList, [hashtable]$envs) {
    $s = Invoke-Sh $argList $envs
    $p = Invoke-Ps $argList $envs
    if ([string]::Equals($s.Out, $p.Out, [StringComparison]::Ordinal) -and [string]::Equals($s.Err, $p.Err, [StringComparison]::Ordinal) -and ($s.Code -eq $p.Code)) {
        Ok "$label (exit $($s.Code))"
    } else { Bad ($label + (Show-Diff $s $p)) }
    return $s
}
function Show-Line([string]$text, [int]$n) { $l = $text.Split([char]10); if ($l.Length -ge $n) { return $l[$n - 1] } else { return '' } }

$work = Join-Path ([IO.Path]::GetTempPath()) ('wiki-bases-ps-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($work)
$work = Resolve-WikiPhysical ((Resolve-Path -LiteralPath $work).ProviderPath)
$w = P $work
$savedEnv = @{}
$envNames = @('XDG_STATE_HOME', 'LOCALAPPDATA', 'GIT_DIR', 'GIT_WORK_TREE', 'GIT_CONFIG', 'WIKI_PATH', 'SUMELA_SUMMARIES_DIR', 'GIT_CONFIG_NOSYSTEM', 'GIT_CONFIG_GLOBAL', 'WF_GITCONFIG', 'TMPDIR', 'TMP', 'TEMP',
    'GIT_AUTHOR_NAME', 'GIT_AUTHOR_EMAIL', 'GIT_COMMITTER_NAME', 'GIT_COMMITTER_EMAIL')
foreach ($n in $envNames) { $savedEnv[$n] = [Environment]::GetEnvironmentVariable($n) }
try {
    foreach ($n in @('GIT_DIR', 'GIT_WORK_TREE', 'GIT_CONFIG', 'WIKI_PATH', 'SUMELA_SUMMARIES_DIR')) { [Environment]::SetEnvironmentVariable($n, [NullString]::Value) }
    $workTmp = Join-Path $work 'tmp'
    [void][IO.Directory]::CreateDirectory($workTmp)
    foreach ($n in @('TMPDIR', 'TMP', 'TEMP')) { [Environment]::SetEnvironmentVariable($n, $workTmp) }
    $env:GIT_CONFIG_NOSYSTEM = '1'
    foreach ($n in @('GIT_AUTHOR_NAME', 'GIT_COMMITTER_NAME')) { [Environment]::SetEnvironmentVariable($n, 'Fixture') }
    foreach ($n in @('GIT_AUTHOR_EMAIL', 'GIT_COMMITTER_EMAIL')) { [Environment]::SetEnvironmentVariable($n, 'fixture@example.com') }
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
    $url = 'file://' + $w + '/fx/origin.git'
    if ($onWindows) { $url = 'file:///' + $w + '/fx/origin.git' }
    $r = Invoke-BashText ('. "' + $lib + '/wiki-scale-fixture.sh"; . "' + $lib + '/wiki-bases-fixture.sh"' + $LF +
        'w="' + $w + '"; m="$w/fx/main"' + $LF +
        'wbf_gitflow "$w/gfy" yes && wbf_gitflow "$w/gfn" no && wbf_trunk "$w/syn" synced && wbf_trunk "$w/rel" release && wf_build "$w/fx" &&' + $LF +
        'wbf_trunk "$w/epic" epic && wbf_trunk "$w/stale" stale && wbf_many "$w/many" &&' + $LF +
        'wsf_build "$w/sc" && wbf_lines "$w/sc/main" 12 11 60 || exit 1' + $LF +
        'wf_git "$m" worktree add -q -b feature/stack "$w/fx/wt-stack" feature/beta-export &&' + $LF +
        'wf_write "$w/fx/wt-stack/src/stack.txt" stack && wf_commit "$w/fx/wt-stack" "feat: stacked" &&' + $LF +
        'wf_git "$m" worktree add -q "$w/fx/wt-dev" develop &&' + $LF +
        'wf_git "$m" worktree add -q --detach "$w/fx/wt-det" feature/beta-export &&' + $LF +
        'wf_git "$m" worktree add -q --detach "$w/fx/wt-sw" refs/remotes/origin/develop && git -C "$w/fx/wt-sw" switch -q -c feature/sw origin/develop &&' + $LF +
        'wf_git "$m" worktree add -q -b feature/wa "$w/fx/wt-wa" origin/main &&' + $LF +
        'git -C "$m" remote add upstream "' + $url + '" && git -C "$m" remote add team/up "' + $url + '" &&' + $LF +
        'git -C "$m" update-ref refs/remotes/upstream/develop refs/remotes/origin/develop &&' + $LF +
        'git -C "$m" update-ref refs/remotes/team/up/release refs/remotes/origin/main && git -C "$m" branch -q --no-track release refs/remotes/origin/main &&' + $LF +
        'wf_git "$m" worktree add -q "$w/fx/wt-rel" release &&' + $LF +
        'wf_git "$w/gfy/main" worktree add -q -b hotfix/crash "$w/gfy/wt-hot" refs/remotes/origin/main && git -C "$w/gfy/wt-hot" commit -q --allow-empty -m fix &&' + $LF +
        'u="$w/unborn"; mkdir -p "$u/.sumela" && git init -q -b main "$u" && printf "0.20.0\n" > "$u/.sumela/VERSION" && git -C "$u" add -A && git -C "$u" commit -qm init &&' + $LF +
        'git -C "$u" update-ref refs/remotes/origin/main HEAD && git -C "$u" update-ref refs/remotes/origin/develop HEAD && git -C "$u" config --local sumela.baseRefs "origin/main origin/develop" && git -C "$u" checkout -q --orphan fresh &&' + $LF +
        'd="$w/dang"; mkdir -p "$d/.sumela" && git init -q -b main "$d" && printf "0.20.0\n" > "$d/.sumela/VERSION" && git -C "$d" add -A && git -C "$d" commit -qm init &&' + $LF +
        'git -C "$d" update-ref refs/remotes/origin/main HEAD && git -C "$d" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/trunk &&' + $LF +
        't="$w/tie"; mkdir -p "$t/.sumela" && git init -q -b main "$t" && printf "0.20.0\n" > "$t/.sumela/VERSION" && git -C "$t" add -A && git -C "$t" commit -qm init &&' + $LF +
        'git -C "$t" update-ref refs/remotes/origin/main HEAD && git -C "$t" update-ref refs/remotes/origin/develop HEAD && git -C "$t" checkout -q -b feature/t && git -C "$t" commit -q --allow-empty -m t &&' + $LF +
        'git -C "$t" config --local sumela.baseRefs "origin/develop origin/main"')
    if ($r.Code -ne 0) { Bad ('building the repositories: ' + $r.Out + $r.Err); throw 'no fixtures' }
    Ok 'the repositories (git-flow twice, two trunks, the small fixture, the scale fixture, unborn, dangling, a tie)'
    $F = Join-Path $work 'fx/main'

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_show_equals_bash_show'
    $s = Compare-Twins 'no configuration: the fallback chain' @('-C', $F, 'bases', '--show') $null
    Same '...its base checkout names origin/HEAD''s target' 'HEAD: main -> origin/HEAD (a base checkout of origin/HEAD (= origin/main): the first base)' (Show-Line $s.Out 4)
    [void](Compare-Twins 'a worktree, one base' @('-C', (Join-Path $work 'fx/wt-beta'), 'bases', '--show') $null)
    [void](tgit -C $F config --local sumela.baseRefs 'origin/main origin/develop')
    foreach ($d in @('main', 'wt-beta', 'wt-gamma', 'wt-stack', 'wt-dev', 'wt-det', 'wt-sw', 'wt-wa')) {
        [void](Compare-Twins ('two bases, ' + $d) @('-C', (Join-Path $work ('fx/' + $d)), 'bases', '--show') $null)
    }
    $s = Invoke-Sh @('-C', (Join-Path $work 'fx/wt-sw'), 'bases', '--show') $null
    Has 'a branch started from origin/develop is no base checkout (bash)' (Show-Line $s.Out 4) 'HEAD: feature/sw -> origin/develop (the nearest base'
    [void](tgit -C $F config --local sumela.baseRefs 'origin/main upstream/develop')
    $s = Compare-Twins 'a base on another remote' @('-C', (Join-Path $work 'fx/wt-dev'), 'bases', '--show') $null
    Same '...a base checkout of upstream/develop' 'HEAD: develop -> origin/main (a base checkout of upstream/develop: the first base)' (Show-Line $s.Out 4)
    [void](tgit -C $F config --local sumela.baseRefs 'origin/develop team/up/release')
    [void](Compare-Twins 'a remote whose name holds a /' @('-C', (Join-Path $work 'fx/wt-rel'), 'bases', '--show') $null)
    [void](tgit -C $F config --local sumela.baseRefs 'origin/develop origin/main')
    [void](Compare-Twins 'a tie in <base>..HEAD, broken by HEAD..<base>' @('-C', (Join-Path $work 'fx/wt-gamma'), 'bases', '--show') $null)
    [void](Compare-Twins 'a full tie: the configured order' @('-C', (Join-Path $work 'tie'), 'bases', '--show') $null)
    [void](tgit -C (Join-Path $work 'gfy/main') config --local sumela.baseRefs 'origin/develop origin/main')
    $s = Compare-Twins 'a hotfix from main in git-flow' @('-C', (Join-Path $work 'gfy/wt-hot'), 'bases', '--show') $null
    Has '...goes to main' (Show-Line $s.Out 4) 'HEAD: hotfix/crash -> origin/main (the nearest base'
    $s = Compare-Twins 'a branch with no commit yet' @('-C', (Join-Path $work 'unborn'), 'bases', '--show') $null
    Same '...said, no git error' ('HEAD: fresh -> origin/main (HEAD has no commit yet: the first base)|') ((Show-Line $s.Out 4) + '|' + $s.Err)
    $s = Compare-Twins 'a dangling origin/HEAD' @('-C', (Join-Path $work 'dang'), 'bases', '--show') $null
    Has '...says how to set it again' (Show-Line $s.Out 2) 'git remote set-head origin -a sets it again'
    [void](tgit -C $F config --local sumela.baseRefs 'origin/gone a*b origin/main')
    $s = Compare-Twins 'a missing and a malformed configured name: the same notices' @('-C', $F, 'bases', '--show') $null
    Has '...the notice names the missing ref' $s.Err 'sumela.baseRefs names origin/gone, which is not a branch here'
    [void](tgit -C $F branch -q --no-track origin/develop refs/remotes/origin/develop)
    [void](tgit -C $F config --local sumela.baseRefs 'origin/develop origin/main')
    $s = Compare-Twins 'an ambiguous short name: the same notice' @('-C', $F, 'bases', '--show') $null
    Has '...naming both refs' $s.Err 'which is both refs/heads/origin/develop and refs/remotes/origin/develop'
    $p = Invoke-Ps @('-C', $F, 'bases', '--write', 'origin/develop') $null
    Same '...and --write (through bash) refuses it, exit 3' 3 $p.Code
    [void](tgit -C $F branch -q -D origin/develop)
    [void](tgit -C $F config --local sumela.baseRefs ' ')
    [void](Compare-Twins 'an empty value' @('-C', $F, 'bases', '--show') $null)
    [void](tgit -C $F config --local sumela.baseRefs 'origin/main origin/develop')
    $evil = Join-Path $work 'elsewhere.cfg'
    Write-Text $evil ('[sumela]' + $LF + "`tbaseRefs = origin/develop" + $LF)
    $s = Compare-Twins 'GIT_CONFIG in the environment: the local config is read' @('-C', $F, 'bases', '--show') @{ GIT_CONFIG = $evil }
    Same '...the configured line' 'configured: origin/main origin/develop' (Show-Line $s.Out 1)
    $sh = Join-Path $work 'shallow'
    $url = 'file://' + (P (Join-Path $work 'fx/origin.git'))
    if ($onWindows) { $url = 'file:///' + (P (Join-Path $work 'fx/origin.git')) }
    [void](tgit clone -q --depth 1 $url $sh)
    $s = Compare-Twins 'a shallow clone: the same lines and note' @('-C', $sh, 'bases', '--show') $null
    Has '...the shallow note' $s.Err 'notice: this clone is shallow'

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_detect_equals_bash_detect'
    $g = Join-Path $work 'gfy/main'
    $s = Compare-Twins 'git-flow with back-merges' @('-C', $g, 'bases', '--detect') $null
    Same '...origin/develop first' ('origin/develop origin/main' + $LF) $s.Out
    $s = Compare-Twins 'git-flow without back-merges' @('-C', (Join-Path $work 'gfn/main'), 'bases', '--detect') $null
    Same '...origin/main first' ('origin/main origin/develop' + $LF) $s.Out
    [void](tgit -C $g update-ref refs/remotes/origin/chore/bump-deps refs/remotes/origin/develop)
    [void](tgit -C $g update-ref refs/remotes/origin/bugfix/a refs/remotes/origin/main)
    [void](tgit -C $g update-ref refs/remotes/fork/main refs/remotes/origin/main)
    $s = Compare-Twins 'branches at the bases'' tips' @('-C', $g, 'bases', '--detect') $null
    Same '...never replace the bases' ('origin/develop origin/main' + $LF) $s.Out
    foreach ($x in @('refs/remotes/origin/chore/bump-deps', 'refs/remotes/origin/bugfix/a', 'refs/remotes/fork/main')) { [void](tgit -C $g update-ref -d $x) }
    $s = Compare-Twins 'a feature kept current by merging main' @('-C', (Join-Path $work 'syn/main'), 'bases', '--detect') $null
    Same '...is no base' ('origin/main' + $LF) $s.Out
    $s = Compare-Twins 'a release line cut from the trunk' @('-C', (Join-Path $work 'rel/main'), 'bases', '--detect') $null
    Same '...the trunk first' ('origin/main origin/release/2.x' + $LF) $s.Out
    $s = Compare-Twins 'an epic that out-counts main by merging it' @('-C', (Join-Path $work 'epic/main'), 'bases', '--detect') $null
    Same '...is no base (a second pass)' ('origin/main' + $LF) $s.Out
    [void](tgit -C (Join-Path $work 'epic/main') symbolic-ref -d refs/remotes/origin/HEAD)
    $s = Compare-Twins '...also without origin/HEAD' @('-C', (Join-Path $work 'epic/main'), 'bases', '--detect') $null
    Same '...still main alone' ('origin/main' + $LF) $s.Out
    $s = Compare-Twins 'a stale synced branch (the documented limit)' @('-C', (Join-Path $work 'stale/main'), 'bases', '--detect') $null
    Same '...is proposed, first' ('origin/feature/legacy origin/main' + $LF) $s.Out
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
    $wd = 'docs/second-brain/wiki'
    $tp = $wd + '/_tasks/2026-01-10-sample.md'
    $rel = '_tasks/2026-01-10-sample.md'
    foreach ($d in @('fx/main', 'fx/wt-beta')) { [void][IO.Directory]::CreateDirectory((Join-Path $work ($d + '/' + $wd + '/_tasks'))) }
    [IO.File]::WriteAllBytes((Join-Path $work ('fx/main/' + $tp)), $utf8.GetBytes('main wt' + [char]13 + $LF + 'line two'))
    [IO.File]::WriteAllBytes((Join-Path $work ('fx/wt-beta/' + $tp)), [byte[]](@(0xEF, 0xBB, 0xBF) + $utf8.GetBytes('beta wt ' + [char]0x00F6 + [char]0x015F + $LF)))
    [IO.File]::WriteAllBytes((Join-Path $work ('fx/main/' + $wd + '/_tasks/forge.md')), $utf8.GetBytes('@' + "`t" + 'ref' + "`t" + 'refs/remotes/origin/main' + $LF + '|x' + $LF))
    [IO.File]::WriteAllBytes((Join-Path $work ('fx/wt-beta/' + $wd + '/_tasks/forge.md')), [byte[]]@())
    [IO.File]::WriteAllBytes((Join-Path $work ('fx/main/' + $wd + '/_tasks/nul.md')), [byte[]](@() + $utf8.GetBytes('nul') + @(0) + $utf8.GetBytes('wt' + $LF + 'end')))
    # The refs' copies, written with plumbing in bash: no final newline; a directory at the path;
    # CRLF and a NUL; a link blob. Links in the worktrees too.
    $put = 'put() { r="$1" ref="$2" p="$3" mode="${5:-100644}" blob="$(printf "$4" | git -C "$1" hash-object -w --stdin)" &&' + $LF +
        '  rm -f "' + $w + '/idx" && GIT_INDEX_FILE="' + $w + '/idx" git -C "$r" read-tree "$ref" &&' + $LF +
        '  GIT_INDEX_FILE="' + $w + '/idx" git -C "$r" update-index --add --cacheinfo "$mode,$blob,$p" &&' + $LF +
        '  t="$(GIT_INDEX_FILE="' + $w + '/idx" git -C "$r" write-tree)" &&' + $LF +
        '  c="$(git -C "$r" commit-tree "$t" -p "$ref" -m put)" && git -C "$r" update-ref "$ref" "$c"; }' + $LF +
        'm="' + $w + '/fx/main"' + $LF +
        'put "$m" refs/remotes/origin/main "' + $tp + '" "origin main\nno final newline" &&' + $LF +
        'put "$m" refs/remotes/origin/develop "' + $tp + '/inner.md" "a directory here\n" &&' + $LF +
        'put "$m" refs/remotes/origin/feature/beta-export "' + $tp + '" "beta blob\r\nnul\000byte\n" &&' + $LF +
        'put "$m" refs/remotes/origin/feature/beta-export "' + $wd + '/_tasks/linkblob.md" "../../../../outside/x.md" 120000 &&' + $LF +
        'mkdir -p "' + $w + '/outside" && printf "outside\n" > "' + $w + '/outside/x.md" &&' + $LF +
        'ln -s "' + $w + '/outside/x.md" "$m/' + $wd + '/_tasks/link.md" && mkdir -p "' + $w + '/fx/wt-gamma/' + $wd + '" && ln -s "' + $w + '/outside" "' + $w + '/fx/wt-gamma/' + $wd + '/_lnk"'
    $r = Invoke-BashText $put
    if ($r.Code -ne 0) { Bad ('writing the refs'' copies: ' + $r.Err) }
    $r = Invoke-BashText ('u="' + $w + '/sub"; mkdir -p "$u/app/.sumela" "$u/app/' + $wd + '/_tasks" && git init -q -b main "$u" &&' + $LF +
        'printf "0.20.0\n" > "$u/app/.sumela/VERSION" && printf "sub copy\r\n" > "$u/app/' + $wd + '/' + $rel + '" &&' + $LF +
        'git -C "$u" add -A && git -C "$u" commit -qm init && git -C "$u" update-ref refs/remotes/origin/main main')
    if ($r.Code -ne 0) { Bad ('the subdirectory install: ' + $r.Err) }
    $dumpSh = 'WIKI_TOOL_DIR="' + (P $toolDir) + '"; WIKI_TOOL_ROOT="' + (P $repoRoot) + '"; WIKI_TOOL="$WIKI_TOOL_DIR/sumela-wiki.sh"; WIKI_SUB=test' + $LF +
        '. "$WIKI_TOOL_DIR/lib/wiki-common.sh"; . "$WIKI_TOOL_DIR/lib/wiki-bases.sh"' + $LF +
        'wiki_anchor "$1" && wiki_bases_load || exit 1' + $LF +
        'printf "refs=%s\nnames=%s\nfirst=%s\nsource=%s\nremotes=%s\n" "$BASE_REFS" "$BASE_NAMES" "$FIRST_BASE" "$BASE_SOURCE" "$(printf "%s" "$WIKI_REMOTES" | tr "\n" " ")"' + $LF +
        'wiki_head_base_find || exit 1' + $LF +
        'printf "head=%s|%s|%s|%s|%s|%s|%s|%s\n" "$HEAD_BASE" "$HEAD_BASE_NAME" "$HEAD_BASE_HOW" "$HEAD_ON_BASE" "$HEAD_SELF_BASE" "$HEAD_REF" "$HEAD_BASE_COUNTS" "$(wiki_head_base)"' + $LF +
        'A=""; X=""; case "${3:-}" in *all*) A=--all ;; esac; case "${3:-}" in *distinct*) X=--distinct ;; esac' + $LF +
        'echo candidates:; wiki_candidate_refs $A || exit 1' + $LF +
        'echo sources:; wiki_copy_sources $A "$2" || exit 1' + $LF +
        'echo framed:; wiki_copies_framed $A "$2" || exit 1' + $LF +
        'echo copies:; wiki_all_copies $X $A "$2" || exit 1'
    $dumpPs = 'param([string]$Dir, [string]$Rel, [string]$Mode)' + $LF +
        '$ErrorActionPreference = ''Stop''' + $LF + 'Set-StrictMode -Version Latest' + $LF +
        '$script:WikiToolDir = ''' + $toolDir + '''' + $LF + '$script:WikiToolRoot = ''' + $repoRoot + '''' + $LF + '$script:WikiSub = ''test''' + $LF +
        '. (Join-Path $script:WikiToolDir ''lib/wiki-common.ps1'')' + $LF + '. (Join-Path $script:WikiToolDir ''lib/wiki-bases.ps1'')' + $LF +
        'Initialize-WikiAnchor $Dir' + $LF +
        'if (-not (Import-WikiBases)) { exit 1 }' + $LF +
        '$rm = ''''; foreach ($x in $script:WikiRemotes) { $rm += $x + '' '' }' + $LF +
        '$o = ''refs='' + [string]::Join('' '', $script:WikiBaseRefs) + "`n" + ''names='' + [string]::Join('' '', $script:WikiBaseNames) + "`n" + ''first='' + $script:WikiFirstBase + "`n" + ''source='' + $script:WikiBaseSource + "`n" + ''remotes='' + $rm + "`n"' + $LF +
        'Write-WikiOut $o; $o = ''''' + $LF +
        'if (-not (Find-WikiHeadBase)) { exit 1 }' + $LF +
        '$on = ''false''; if ($script:WikiHeadOnBase) { $on = ''true'' }' + $LF +
        '$hb = Get-WikiHeadBase; if ($null -eq $hb) { $hb = '''' }' + $LF +
        '$o += ''head='' + $script:WikiHeadBase + ''|'' + $script:WikiHeadBaseName + ''|'' + $script:WikiHeadBaseHow + ''|'' + $on + ''|'' + $script:WikiHeadSelfBase + ''|'' + $script:WikiHeadRef + ''|'' + $script:WikiHeadBaseCounts + ''|'' + $hb + "`n"' + $LF +
        '$modeAll = ($Mode.IndexOf(''all'', [StringComparison]::Ordinal) -ge 0); $modeDistinct = ($Mode.IndexOf(''distinct'', [StringComparison]::Ordinal) -ge 0)' + $LF +
        '$o += "candidates:`n"; $c = Get-WikiCandidateRefs -All:$modeAll; if ($null -eq $c) { Write-WikiOut $o; exit 1 }' + $LF +
        'foreach ($x in $c) { $o += $x + "`n" }' + $LF +
        '$o += "sources:`n"; $s = Get-WikiCopySources $Rel -All:$modeAll; if ($null -eq $s) { Write-WikiOut $o; exit 1 }' + $LF +
        'foreach ($x in $s) { $o += $x + "`n" }' + $LF +
        '$o += "framed:`n"; $f = Get-WikiCopies $Rel -All:$modeAll; if ($null -eq $f) { Write-WikiOut $o; exit 1 }' + $LF +
        'foreach ($x in $f) { $o += ''@'' + "`t" + $x.Kind + "`t" + $x.Where + "`n"; foreach ($l in $x.Lines) { $o += ''|'' + $l + "`n" } }' + $LF +
        '$o += "copies:`n"; $a = Get-WikiAllCopies $Rel -All:$modeAll -Distinct:$modeDistinct; if ($null -eq $a) { Write-WikiOut $o; exit 1 }' + $LF +
        'foreach ($x in $a) { $o += $x + "`n" }' + $LF +
        'Write-WikiOut $o' + $LF
    $fSh = Join-Path $work 'dump.sh'; Write-Text $fSh ('set -u' + $LF + $dumpSh + $LF)
    $fPs = Join-Path $work 'dump.ps1'; Write-Text $fPs $dumpPs
    function Compare-Dump([string]$label, [string]$dir, [string]$path, [hashtable]$envs, [string]$mode = '') {
        $s = Invoke-Child $bash @((P $fSh), (P $dir), $path, $mode) $work $envs
        $p = Invoke-Child $hostExe @('-NoProfile', '-File', $fPs, $dir, $path, $mode) $work $envs
        if ([string]::Equals($s.Out, $p.Out, [StringComparison]::Ordinal) -and ($s.Code -eq $p.Code) -and [string]::Equals($s.Err, $p.Err, [StringComparison]::Ordinal)) {
            Ok ($label + ' (exit ' + $s.Code + ')')
        } else { Bad ($label + (Show-Diff $s $p)) }
        return $s
    }
    $mainDump = (Compare-Dump 'the helpers agree in fx/main' $F $rel $null).Out
    foreach ($case in @(@('fx/wt-stack', $rel), @('fx/wt-det', $rel), @('fx/wt-dev', $rel), @('fx/wt-sw', $rel), @('fx/wt-gamma', '_tasks/none.md'),
            @('fx/main', '_tasks/forge.md'), @('fx/main', '_tasks/nul.md'), @('fx/main', '_tasks/link.md'), @('fx/main', '_tasks/linkblob.md'),
            @('fx/main', '_lnk/x.md'), @('sub/app', $rel), @('unborn', $rel))) {
        [void](Compare-Dump ('the helpers agree in ' + $case[0] + ' for ' + $case[1]) (Join-Path $work $case[0]) $case[1] $null)
    }
    Has 'the framed copies: worktree text first, CR and BOM dropped, every text line behind |' $mainDump ('framed:' + $LF + '@' + "`t" + 'worktree' + "`t" + (P $F) + '/' + $tp + $LF + '|main wt' + $LF + '|line two' + $LF)
    Has 'the copies: then the refs, NUL as U+0001' $mainDump ('origin main' + $LF + 'no final newline' + $LF + 'beta blob' + $LF + 'nul' + [char]1 + 'byte' + $LF)
    Has 'the bases: origin/HEAD resolved' $mainDump ('refs=refs/remotes/origin/main refs/remotes/origin/develop' + $LF + 'names=origin/HEAD origin/develop' + $LF)
    $r = Invoke-PsText ('Initialize-WikiAnchor ''' + $F + '''' + $LF + '$n = 0; foreach ($p in @(''../x'', ''_tasks/./n.md'', ''_tasks//n.md'', ''_tasks/n.md/'', ''/a.md'', ''a"b.md'', ''a\b.md'')) { if ($null -eq (Get-WikiCopySources $p)) { $n++ } }; exit $n')
    Same 'seven paths that are no plain path under the wiki: $null each, said why' '7 7' ($r.Code.ToString() + ' ' + ([regex]::Matches($r.Err, 'is not a path relative to the wiki directory')).Count)
    $r = Invoke-PsText ('Initialize-WikiAnchor ''' + $F + '''' + $LF + '$c = Get-WikiCopies ''_tasks/forge.md''' + $LF +
        'Write-WikiOut ([string]$c.Count + '' '' + $c[0].Kind + '' '' + $c[0].Lines.Count + '' '' + $c[1].Kind + '' '' + $c[1].Lines.Count + "`n")')
    Same 'Get-WikiCopies: objects with Kind, Where and Lines (an empty copy has no line)' ('2 worktree 2 worktree 0' + $LF) $r.Out

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_copies_all_and_distinct'
    $mm = Join-Path $work 'many/main'
    $s = Compare-Dump 'a record on the 45th newest unmerged ref, without -All' $mm '_tasks/2026-01-01-far.md' $null ''
    Has '...not read' $s.Out ('sources:' + $LF + 'framed:' + $LF + 'copies:' + $LF)
    $s = Compare-Dump '...with -All: found and read' $mm '_tasks/2026-01-01-far.md' $null 'all'
    Has '...the ref' $s.Out ('sources:' + $LF + 'ref' + [char]9 + 'refs/remotes/origin/topic/45' + $LF)
    $s = Compare-Dump 'a record on a ref older than 30 days, with -All' $mm '_tasks/2026-01-01-old.md' $null 'all'
    Has '...read' $s.Out ('copies:' + $LF + '- D4 old' + $LF)
    $r = Invoke-BashText ('d="' + $w + '/dist"; mkdir -p "$d/.sumela" "$d/' + $wd + '/_tasks" && git init -q -b main "$d" && printf "0.20.0\n" > "$d/.sumela/VERSION" &&' + $LF +
        'printf "D1 same\nD2 same\n" > "$d/' + $wd + '/_tasks/r.md" && git -C "$d" add -A && git -C "$d" commit -qm r && git -C "$d" update-ref refs/remotes/origin/main main &&' + $LF +
        'for i in 1 2 3 4 5; do git -C "$d" update-ref "refs/remotes/origin/s$i" "$(git -C "$d" commit-tree -p main -m "s$i" "$(git -C "$d" rev-parse "main^{tree}")")" || exit 1; done &&' + $LF +
        'b="$(printf "D1 same\nD3 other\n" | git -C "$d" hash-object -w --stdin)" && rm -f "' + $w + '/didx" && GIT_INDEX_FILE="' + $w + '/didx" git -C "$d" read-tree main &&' + $LF +
        'GIT_INDEX_FILE="' + $w + '/didx" git -C "$d" update-index --add --cacheinfo "100644,$b,' + $wd + '/_tasks/r.md" && t="$(GIT_INDEX_FILE="' + $w + '/didx" git -C "$d" write-tree)" &&' + $LF +
        'git -C "$d" update-ref refs/remotes/origin/s6 "$(git -C "$d" commit-tree -p refs/remotes/origin/s5 -m s6 "$t")"')
    if ($r.Code -ne 0) { Bad ('the repository for -Distinct: ' + $r.Err) }
    $dd = Join-Path $work 'dist'
    $s = Compare-Dump 'the same blob on six refs, another on one: without -Distinct' $dd '_tasks/r.md' $null ''
    $s = Compare-Dump '...with -Distinct' $dd '_tasks/r.md' $null 'distinct'
    Has '...the worktree copy, the shared blob once, the other' $s.Out ('copies:' + $LF + 'D1 same' + $LF + 'D2 same' + $LF + 'D1 same' + $LF + 'D2 same' + $LF + 'D1 same' + $LF + 'D3 other' + $LF)
    [void](Compare-Dump '...with -All -Distinct' $dd '_tasks/r.md' $null 'all-distinct')

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_helpers_fail_as_bash'
    if ($onWindows) { Skip 'a git wrapper script on PATH: outside Windows only' }
    else {
        $gw = Join-Path $work 'gitw'
        [void][IO.Directory]::CreateDirectory($gw)
        $real = (Get-Command git -CommandType Application)[0].Path
        Write-Text (Join-Path $gw 'git') ('#!/bin/sh' + $LF + 'printf ''%s\n'' "$*" >> "' + (P $gw) + '/git.log"' + $LF +
            'for a in "$@"; do' + $LF +
            '  case "$a" in *ahead-behind*) [ -n "${GITW_NO_AB:-}" ] && { echo "fatal: unknown field name: ahead-behind:HEAD" >&2; exit 128; } ;; esac' + $LF +
            '  if [ -n "${GITW_FAIL:-}" ]; then case "$a" in *"$GITW_FAIL"*) echo "fatal: simulated failure ($GITW_FAIL)" >&2; exit 128 ;; esac; fi' + $LF +
            'done' + $LF + 'exec "' + $real + '" "$@"' + $LF)
        & chmod 755 (Join-Path $gw 'git')
        foreach ($failOn in @('--batch=', 'diff-tree', 'worktree')) {
            $s = Compare-Dump ('git failing on ' + $failOn + ': the same output, messages and exit') $F $rel @{ PATH = ($gw + [IO.Path]::PathSeparator + $env:PATH); GITW_FAIL = $failOn }
            Same ('...exit 1') 1 $s.Code
        }
        # A blob-less partial clone whose remote is gone.
        $r = Invoke-BashText ('s="' + $w + '/pc-src"; mkdir -p "$s/.sumela" "$s/' + $wd + '/_tasks" && git init -q -b main "$s" && printf "0.20.0\n" > "$s/.sumela/VERSION" &&' + $LF +
            'printf "log\n" > "$s/' + $wd + '/_LOG.md" && git -C "$s" add -A && git -C "$s" commit -qm init && git -C "$s" checkout -q -b feat &&' + $LF +
            'printf -- "- D7 x\n" > "$s/' + $wd + '/_tasks/k.md" && git -C "$s" add -A && git -C "$s" commit -qm f && git -C "$s" checkout -q main &&' + $LF +
            'git -C "$s" config uploadpack.allowFilter true && git clone -q --filter=blob:none "file://$s" "' + $w + '/pc" && mv "$s" "' + $w + '/pc-gone"')
        if ($r.Code -ne 0) { Bad ('the partial clone: ' + $r.Err) }
        $s = Compare-Dump 'a partial clone: the same notice, exit 1' (Join-Path $work 'pc') '_tasks/k.md' $null
        Has '...the notice' $s.Err 'notice: this clone is partial (git clone --filter)'
    }
    # A treeless clone whose remote is gone: the ref's tree was never fetched (review 2).
    $r = Invoke-BashText ('s="' + $w + '/tl-src"; mkdir -p "$s/.sumela" "$s/' + $wd + '/_tasks" && git init -q -b main "$s" && printf "0.20.0\n" > "$s/.sumela/VERSION" &&' + $LF +
        'printf "log\n" > "$s/' + $wd + '/_LOG.md" && git -C "$s" add -A && git -C "$s" commit -qm init && git -C "$s" checkout -q -b feat &&' + $LF +
        'printf -- "- D7 x\n" > "$s/' + $wd + '/_tasks/k.md" && git -C "$s" add -A && git -C "$s" commit -qm f && git -C "$s" checkout -q main &&' + $LF +
        'git -C "$s" config uploadpack.allowFilter true && u="file://$s" && case "$(uname -s)" in MINGW*|MSYS*) u="file:///$(cygpath -m "$s")" ;; esac &&' + $LF +
        'git clone -q --filter=tree:0 "$u" "' + $w + '/tl" && mv "$s" "' + $w + '/tl-gone"')
    if ($r.Code -ne 0) { Bad ('the treeless clone: ' + $r.Err) }
    else {
        $s = Compare-Dump 'a tree never fetched: the same notice, exit 1 (never "no copy")' (Join-Path $work 'tl') '_tasks/k.md' $null
        Same '...exit 1' 1 $s.Code
        $s = Compare-Dump '...and with -All' (Join-Path $work 'tl') '_tasks/k.md' $null 'all'
        Same '...exit 1' 1 $s.Code
        Has '...the notice names the ref' $s.Err 'the tree of refs/remotes/origin/feat was never fetched'
    }
    # An ordinary clone with a missing root tree, then a missing subtree, then a missing blob.
    $x = $w + '/broken'
    $r = Invoke-BashText ('x="' + $x + '"; mkdir -p "$x/.sumela" && git init -q -b main "$x" && printf "0.20.0\n" > "$x/.sumela/VERSION" && git -C "$x" add -A && git -C "$x" commit -qm init &&' + $LF +
        'for b in roottree subtree blob; do git -C "$x" checkout -q -b "$b" main && mkdir -p "$x/' + $wd + '/_tasks" && printf "only %s\n" "$b" > "$x/' + $wd + '/_tasks/k.md" && git -C "$x" add -A && git -C "$x" commit -qm "$b" && git -C "$x" checkout -q main || exit 1; done' + $LF +
        'o() { rm -f "$x/.git/objects/$(printf "%s" "$1" | cut -c1-2)/$(printf "%s" "$1" | cut -c3-)"; }' + $LF +
        'git -C "$x" rev-parse "subtree:' + $wd + '/_tasks" > "$x/.git/subt" && git -C "$x" rev-parse "blob:' + $wd + '/_tasks/k.md" > "$x/.git/blobo" && o "$(git -C "$x" rev-parse "roottree^{tree}")"')
    if ($r.Code -ne 0) { Bad ('the broken repository: ' + $r.Err) }
    $s = Compare-Dump 'a missing root tree: the same message, exit 1' $x '_tasks/k.md' $null
    Has '...naming the ref' $s.Err 'cannot read the tree of refs/heads/roottree'
    $r = Invoke-BashText ('x="' + $x + '"; git -C "$x" update-ref -d refs/heads/roottree && s="$(cat "$x/.git/subt")" && rm -f "$x/.git/objects/$(printf "%s" "$s" | cut -c1-2)/$(printf "%s" "$s" | cut -c3-)"')
    $s = Compare-Dump 'a missing subtree: the same message, exit 1' $x '_tasks/k.md' $null
    Same '...exit 1' 1 $s.Code
    $r = Invoke-BashText ('x="' + $x + '"; git -C "$x" update-ref -d refs/heads/subtree && s="$(cat "$x/.git/blobo")" && rm -f "$x/.git/objects/$(printf "%s" "$s" | cut -c1-2)/$(printf "%s" "$s" | cut -c3-)"')
    $s = Compare-Dump 'a missing blob: the same message, exit 1' $x '_tasks/k.md' $null
    Has '...a missing or damaged blob' $s.Err 'cannot read the copy on refs/heads/blob: its blob is missing or damaged'
    # An unreadable worktree copy: the reader's own message differs (wc, .NET), the tool's line not.
    $locked = Join-Path $F ($wd + '/_tasks/locked.md')
    Write-Text $locked ('secret' + $LF)
    if ($onWindows) { Skip 'an unreadable worktree copy: chmod 000 outside Windows only' }
    else {
        & chmod 000 $locked
        $s = Invoke-Child $bash @((P $fSh), (P $F), '_tasks/locked.md') $work $null
        $p = Invoke-Child $hostExe @('-NoProfile', '-File', $fPs, $F, '_tasks/locked.md') $work $null
        $ls = @($s.Err.TrimEnd([char]10).Split([char]10)); $lp = @($p.Err.TrimEnd([char]10).Split([char]10))
        Same 'an unreadable worktree copy: the same output, exit 1 and tool line' ($s.Out + '|' + $s.Code + '|' + $ls[$ls.Count - 1]) ($p.Out + '|' + $p.Code + '|' + $lp[$lp.Count - 1])
        Same '...the line' 'sumela-wiki: cannot read a worktree copy (the message above names it)' $lp[$lp.Count - 1]
        & chmod 644 $locked
    }
    [IO.File]::Delete($locked)

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_ahead_behind_fallback'
    [void](tgit -C $F config --local sumela.baseRefs 'origin/main origin/develop')
    if ($onWindows) { Skip 'a git wrapper script on PATH: outside Windows only' }
    else {
        $gw = Join-Path $work 'gitw'
        Write-Text (Join-Path $gw 'git.log') ''
        $envs = @{ PATH = ($gw + [IO.Path]::PathSeparator + $env:PATH); GITW_NO_AB = '1' }
        $plain = Invoke-Sh @('-C', (Join-Path $work 'fx/wt-stack'), 'bases', '--show') $null
        $s = Compare-Twins 'a git without %(ahead-behind:...): the same lines' @('-C', (Join-Path $work 'fx/wt-stack'), 'bases', '--show') $envs
        Same '...as with it' $plain.Out $s.Out
        $log = [IO.File]::ReadAllText((Join-Path $gw 'git.log'))
        Same '...both counted with rev-list --left-right --count (2 bases, 2 twins)' 4 ([regex]::Matches($log, 'rev-list --left-right --count')).Count
        [void](Compare-Twins '...and a branch with no commit yet' @('-C', (Join-Path $work 'unborn'), 'bases', '--show') $envs)
    }

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_write_runs_through_bash'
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
    $r = Invoke-PsText ('Initialize-WikiAnchor ''' + $F + '''' + $LF +
        '$a = Get-WikiCandidateRefs' + $LF +
        '$t = (& git -C ''' + $F + ''' commit-tree -p HEAD -m late (& git -C ''' + $F + ''' rev-parse ''HEAD^{tree}'')); & git -C ''' + $F + ''' update-ref refs/remotes/origin/late $t' + $LF +
        '$b = Get-WikiCandidateRefs; Reset-WikiBases; $c = Get-WikiCandidateRefs' + $LF +
        'Write-WikiOut ([string]($a -ccontains ''refs/remotes/origin/late'') + '' '' + [string]($b -ccontains ''refs/remotes/origin/late'') + '' '' + [string]($c -ccontains ''refs/remotes/origin/late'') + "`n")')
    Same 'Reset-WikiBases: the cache holds until it, then git is read again' ('False False True' + $LF) $r.Out
    [void](tgit -C $F update-ref -d refs/remotes/origin/late)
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
