# tests/test_wiki_common.ps1 - the PowerShell twins of the sumela-wiki skeleton (R1-16).
#
# The Windows-native half of tests/test_wiki_common.sh. sumela-wiki.ps1 and lib/wiki-common.ps1
# must give what the bash twins give, byte for byte, under any culture:
#   t_ps_cut_equals_bash_cut                  Get-WikiUtf8Cut and Get-WikiCapSection = utf8_cut and cap_section
#   t_git_bash_locator_finds_bash             <git --exec-path>/../../../bin/bash.exe, else .../usr/bin/bash.exe,
#                                             on a standard, a PortableGit and a clangarm64 layout [RU-I9]
#   t_git_bash_locator_never_uses_wsl         no bash in the layout: none, never bash from PATH, and the refusal
#   t_crlf_input_lf_output                    ConvertTo-WikiLf, Read-WikiLines, Write-WikiLf [RU-C3]
#   t_write_verified_fails_on_missing_heading Write-WikiChecked [RU-C3]
#   t_state_mkdir_refuses_links               New-WikiStateDir = wiki_state_mkdir: links refused, nothing
#                                             written; the .gitignore "*", the same bytes [R1-20 review]
#   t_unknown_subcommand_exit2                the dispatcher's usage errors, as bash prints them
#   t_dispatch_contract                       twin modules, delegation to bash, not built yet, missing
#   t_budgets_from_tsv_and_local_override     the twin reads what bash reads
#   t_non_overridable_rows_refuse_override    the same notice, recorded once for both twins
#   t_eol_check_and_recheckout_refuses_dirty_wiki
#                                             --check is a twin; --recheckout runs through bash
#   t_twin_review_fixes                       [R1-16 review]: work-tree anchoring, links, backslashes,
#                                             another checkout's wiki, --argv-file, control characters,
#                                             BOM/UTF-16/device local tables, $null lines, links at a target
#   t_twin_second_review                      [R1-16 review, second pass]: the walk, case spellings, NUL,
#                                             0600/0700, permissions, BOM-only, empty lines, VERSION, fsmonitor
#   t_ps_invariant_culture_under_tr_TR        a module runs under the invariant culture [RU-M2]
# The parts that need Windows (the real Git for Windows layout) self-skip elsewhere; the layout
# cases are plain path logic and run everywhere. bash is Git Bash on Windows (Get-GitBash), bash
# from PATH elsewhere; without it the parity checks SKIP.
#
# Run:  pwsh -NoProfile -File tests/test_wiki_common.ps1   (or: powershell -NoProfile -File ...)
# Exit 0 = all assertions passed, 1 = a failure (printed above).
# Keep this file ASCII-only: Windows PowerShell 5.1 reads a script without a BOM as ANSI.

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$repoRoot = Split-Path -Parent $PSScriptRoot
$toolDir = Join-Path $repoRoot '.sumela/skills/using-second-brain/scripts'
$toolPs = Join-Path $toolDir 'sumela-wiki.ps1'
$toolSh = Join-Path $toolDir 'sumela-wiki.sh'
$tsv = Join-Path $repoRoot 'scripts/lib/sumela-context-budgets.tsv'

# The library, for the in-process checks; its functions that exit are only called in children.
$script:WikiToolDir = $toolDir
$script:WikiToolRoot = $repoRoot
$script:WikiSub = 'test'
. (Join-Path $toolDir 'lib/wiki-common.ps1')
. (Join-Path $repoRoot 'scripts/lib/sumela-state.ps1')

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
function SameBytes([string]$label, [byte[]]$a, [byte[]]$b) {
    $eq = ($a.Length -eq $b.Length)
    if ($eq) { for ($i = 0; $i -lt $a.Length; $i++) { if ($a[$i] -ne $b[$i]) { $eq = $false; break } } }
    if ($eq) { Ok $label } else { Bad "$label (expected $($a.Length) B, got $($b.Length) B)" }
}
function tgit {
    # git for fixtures; stderr is progress chatter, not an error
    $ErrorActionPreference = 'Continue'
    $out = & git @args 2>&1
    if ($LASTEXITCODE -ne 0) { throw "git $($args -join ' ') failed: $out" }
}
$utf8 = New-Object System.Text.UTF8Encoding $false
$onWindows = ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT)
$CR = [string][char]13; $LF = [string][char]10
function U([int[]]$cps) { $sb = New-Object System.Text.StringBuilder; foreach ($c in $cps) { [void]$sb.Append([char]::ConvertFromUtf32($c)) }; return $sb.ToString() }
$oUml = U 0xF6; $OUml = U 0xD6; $sCed = U 0x15F; $gBrv = U 0x11F; $iDotless = U 0x131; $IDot = U 0x130
$euro = U 0x20AC; $emoji = U 0x1F600; $emDash = U 0x2014
function Write-Bytes([string]$path, [byte[]]$bytes) { [IO.File]::WriteAllBytes($path, $bytes) }
function Write-Text([string]$path, [string]$text) { [IO.File]::WriteAllText($path, $text, $utf8) }
$modeType = 'System.IO.UnixFileMode' -as [type]
function Get-Mode([string]$p) {
    if ($onWindows -or ($null -eq $modeType)) { return '' }
    return [Convert]::ToString([int][IO.File]::GetUnixFileMode($p), 8)
}

# --- Child processes ---------------------------------------------------------------------------
if ($PSVersionTable.PSEdition -ceq 'Desktop') { $hostExe = Join-Path $PSHOME 'powershell.exe' }
elseif ($onWindows) { $hostExe = Join-Path $PSHOME 'pwsh.exe' }
else { $hostExe = Join-Path $PSHOME 'pwsh' }
if (-not [IO.File]::Exists($hostExe)) { $hostExe = [Diagnostics.Process]::GetCurrentProcess().MainModule.FileName }
$bash = Get-GitBash
$bashPath = $script:WikiGitBashExtraPath

function ConvertTo-ArgumentText([string]$Value) {
    # One argument, quoted by the rule Windows programs and .NET use to split a command line.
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
    # Runs <exe> <args> in <dir>; stdout and stderr as UTF-8 text (CRs kept), and the exit code.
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
        # MSYS2 splits the command line itself: double quotes, no backslash in an argument.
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
function Invoke-Ps([string[]]$argList, [string]$dir, [hashtable]$envs) { return Invoke-Child $hostExe (@('-NoProfile', '-File', $toolPs) + $argList) $dir $envs }
function Invoke-PsTool([string]$tool, [string[]]$argList, [string]$dir) { return Invoke-Child $hostExe (@('-NoProfile', '-File', $tool) + $argList) $dir $null }
function Invoke-Sh([string[]]$argList, [string]$dir, [hashtable]$envs) { return Invoke-Child $bash (@($toolSh.Replace('\', '/')) + $argList) $dir $envs }
function Invoke-ShTool([string]$tool, [string[]]$argList, [string]$dir) { return Invoke-Child $bash (@($tool.Replace('\', '/')) + $argList) $dir $null }
function Invoke-PsScript([string]$text, [string]$dir) {
    # A child PowerShell running <text> after loading lib/wiki-common.ps1 the way the dispatcher does.
    $f = Join-Path $work ('child-' + [guid]::NewGuid().ToString('N') + '.ps1')
    $head = '$ErrorActionPreference = ''Stop''' + $LF + 'Set-StrictMode -Version Latest' + $LF +
        '$script:WikiToolDir = ''' + $toolDir + '''' + $LF + '$script:WikiToolRoot = ''' + $repoRoot + '''' + $LF +
        '$script:WikiSub = ''test''' + $LF + '. (Join-Path $script:WikiToolDir ''lib/wiki-common.ps1'')' + $LF
    Write-Text $f ($head + $text + $LF)
    return Invoke-Child $hostExe @('-NoProfile', '-File', $f) $dir $null
}
function Invoke-ShScript([string]$text, [string]$dir) {
    # A child bash running <text> after loading lib/wiki-common.sh the way the dispatcher does.
    $f = Join-Path $work ('child-' + [guid]::NewGuid().ToString('N') + '.sh')
    $head = 'set -u' + $LF + 'WIKI_TOOL_DIR=''' + $toolDir.Replace('\', '/') + '''; WIKI_TOOL_ROOT=''' + $repoRoot.Replace('\', '/') + '''; WIKI_SUB=test' + $LF +
        '. "$WIKI_TOOL_DIR/lib/wiki-common.sh"' + $LF
    Write-Text $f ($head + $text + $LF)
    return Invoke-Child $bash @($f.Replace('\', '/')) $dir $null
}
function New-Install([string]$dir) {
    [void][IO.Directory]::CreateDirectory((Join-Path $dir '.sumela'))
    [void][IO.Directory]::CreateDirectory((Join-Path $dir 'docs/second-brain/wiki'))
    tgit init -q -b main $dir
    tgit -C $dir config user.email fixture@example.com
    tgit -C $dir config user.name Fixture
    tgit -C $dir config commit.gpgsign false
    [void][IO.Directory]::CreateDirectory((Join-Path $dir '.git/fx-no-hooks'))
    tgit -C $dir config core.hooksPath (Join-Path $dir '.git/fx-no-hooks')
    Write-Text (Join-Path $dir '.sumela/VERSION') ('0.20.0' + $LF)
    Write-Text (Join-Path $dir 'docs/second-brain/wiki/_LOG.md') ('# Log' + $LF)
    tgit -C $dir add -A
    tgit -C $dir commit -qm init
}

$work = Join-Path ([IO.Path]::GetTempPath()) ('wiki-common-ps-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($work)
$work = Resolve-WikiPhysical ((Resolve-Path -LiteralPath $work).ProviderPath)   # physical, as the tool reports paths
$savedEnv = @{}
foreach ($n in @('XDG_STATE_HOME', 'LOCALAPPDATA', 'GIT_DIR', 'GIT_WORK_TREE', 'WIKI_PATH', 'SUMELA_SUMMARIES_DIR', 'GIT_CONFIG_NOSYSTEM', 'GIT_CONFIG_GLOBAL', 'TMPDIR', 'TMP', 'TEMP')) { $savedEnv[$n] = [Environment]::GetEnvironmentVariable($n) }
try {
    foreach ($n in @('GIT_DIR', 'GIT_WORK_TREE', 'WIKI_PATH', 'SUMELA_SUMMARIES_DIR')) { [Environment]::SetEnvironmentVariable($n, [NullString]::Value) }
    # The child scripts below call Invoke-WikiBash without the dispatcher, whose finally block is
    # what removes a run's temporary directory: keep every temporary path inside $work, which goes.
    $workTmp = Join-Path $work 'tmp'
    [void][IO.Directory]::CreateDirectory($workTmp)
    foreach ($n in @('TMPDIR', 'TMP', 'TEMP')) { [Environment]::SetEnvironmentVariable($n, $workTmp) }
    $env:GIT_CONFIG_NOSYSTEM = '1'
    # Only the caller's global core.autocrlf reaches the repositories here (the CI CRLF lane sets
    # it); a global hooksPath, excludes file or signing setting does not (tests/lib/wiki-fixture.sh).
    $ErrorActionPreference = 'Continue'
    $callerAutocrlf = (@(& git config --global --get core.autocrlf 2>$null) -join '').Trim()   # nothing when unset
    $ErrorActionPreference = 'Stop'
    $gitconfig = Join-Path $work 'gitconfig'
    $gitEmpty = Join-Path $work 'git-empty'
    Write-Text $gitconfig ''; Write-Text $gitEmpty ''
    # git reads ~/.config/git/attributes and .../ignore (XDG) even with GIT_CONFIG_GLOBAL set.
    tgit config --file $gitconfig core.attributesFile $gitEmpty
    tgit config --file $gitconfig core.excludesFile $gitEmpty
    if ($callerAutocrlf.Length -gt 0) { tgit config --file $gitconfig core.autocrlf $callerAutocrlf }
    $env:GIT_CONFIG_GLOBAL = $gitconfig
    if ($onWindows) { $env:LOCALAPPDATA = Join-Path $work 'localappdata'; [void][IO.Directory]::CreateDirectory($env:LOCALAPPDATA) }
    else { $env:XDG_STATE_HOME = Join-Path $work 'state' }
    if (-not $bash) { Write-Host "  note: no bash ($($script:WikiGitBashWhy)); the parity checks SKIP" }

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_cut_equals_bash_cut'
    $in = Join-Path $work 'cut-in'; $outSh = Join-Path $work 'cut-sh'
    [void][IO.Directory]::CreateDirectory($in); [void][IO.Directory]::CreateDirectory($outSh)
    Write-Bytes (Join-Path $in 'u.txt') ($utf8.GetBytes('a' + $oUml + $euro + $emoji + $IDot + $sCed + $LF + 'x' + $gBrv))
    $cases = @(
        @{ Name = 'cap1'; Text = ('## State' + $LF + '- ' + $OUml + 'deme ' + $emDash + ' ' + $sCed + 'ema' + $LF + '- ' + $IDot + (U 0xE7) + 'erik ' + $emoji + $LF + '- last' + $LF); Hint = 'task show --rules' },
        @{ Name = 'cap1h'; Text = ('## State' + $LF + '- ' + $OUml + 'deme ' + $emDash + ' ' + $sCed + 'ema' + $LF + '- ' + $IDot + (U 0xE7) + 'erik ' + $emoji + $LF + '- last' + $LF); Hint = ('g' + $oUml + 'rev ' + $emDash + ' ayr' + $iDotless + 'nt' + $iDotless) },
        @{ Name = 'cap2'; Text = (('a' * 40) + $LF + ('b' * 50)); Hint = 'h'; Caps = @(0, 21, 22, 62, 63, 64, 91, 92, 93) },
        @{ Name = 'cap3'; Text = ('x' + $CR + $LF + 'y' + $CR + $LF + $LF + 'z'); Hint = 'crlf lines' },
        @{ Name = 'cap4'; Text = ''; Hint = 'empty' },
        @{ Name = 'cap5'; Text = ([string][char]0xFEFF + 'bom' + $CR + $LF + 'two' + $CR + $LF); Hint = 'bom and crlf' },
        @{ Name = 'cap6'; Text = [string][char]0xFEFF; Hint = 'bom only' },
        @{ Name = 'cap7'; Text = ([string][char]0xFEFF + $CR + $LF + 'x'); Hint = 'bom line' }
    )
    foreach ($c in $cases) {
        $b = $utf8.GetBytes($c.Text)
        Write-Bytes (Join-Path $in ($c.Name + '.txt')) $b
        Write-Text (Join-Path $in ($c.Name + '.hint')) $c.Hint
        # Every cap up to the size and a little over (bash's cap_section forks per line: keep
        # the count low for Git Bash on Windows); the long-line case at its boundaries.
        if ($c.ContainsKey('Caps')) { $caps = $c.Caps } else { $caps = @(0..($b.Length + 3)) }
        Write-Text (Join-Path $in ($c.Name + '.caps')) (($caps -join ' ') + $LF)
    }
    if (-not $bash) { Skip 'no bash: the twins are not compared' }
    else {
        $r = Invoke-ShScript ('in=''' + $in.Replace('\', '/') + '''; out=''' + $outSh.Replace('\', '/') + '''' + $LF +
            'i=0; while [ $i -le 20 ]; do utf8_cut $i < "$in/u.txt" > "$out/u.$i"; i=$((i + 1)); done' + $LF +
            'for n in cap1 cap1h cap2 cap3 cap4 cap5 cap6 cap7; do h="$(cat "$in/$n.hint")"; for c in $(cat "$in/$n.caps"); do cap_section "$in/$n.txt" "$c" "$h" > "$out/$n.$c"; done; done') $work
        Same 'bash ran utf8_cut and cap_section' '0' ([string]$r.Code + $r.Err)
        $u = [IO.File]::ReadAllBytes((Join-Path $in 'u.txt'))
        $bad = @()
        for ($i = 0; $i -le 20; $i++) {
            $ps = Get-WikiUtf8Cut $u $i
            $sh = [IO.File]::ReadAllBytes((Join-Path $outSh ('u.' + $i)))
            if ([Convert]::ToBase64String($ps) -cne [Convert]::ToBase64String($sh)) { $bad += $i }
        }
        if ($bad.Count -eq 0) { Ok 'utf8_cut: every cut point 0..20 gives the same bytes in both twins' } else { Bad ('utf8_cut differs at ' + ($bad -join ' ')) }
        foreach ($c in $cases) {
            $f = Join-Path $in ($c.Name + '.txt')
            $bad = @()
            foreach ($cap in ([IO.File]::ReadAllText((Join-Path $in ($c.Name + '.caps'))).Trim().Split(' '))) {
                $ps = Get-WikiCapSection $f ([int]$cap) $c.Hint
                $sh = [IO.File]::ReadAllBytes((Join-Path $outSh ($c.Name + '.' + $cap)))
                if ([Convert]::ToBase64String($ps) -cne [Convert]::ToBase64String($sh)) { $bad += $cap }
            }
            if ($bad.Count -eq 0) { Ok ('cap_section, ' + $c.Name + ': every cap gives the same bytes in both twins') } else { Bad ('cap_section, ' + $c.Name + ' differs at caps ' + ($bad -join ' ')) }
        }
    }
    $ps = Get-WikiCapSection (Join-Path $in 'cap2.txt') 63 'h'
    Same 'Get-WikiCapSection: the first line and the marker when only they fit' (('a' * 40) + $LF + '[cut: +1 lines ' + $emDash + ' h]' + $LF) $utf8.GetString($ps)

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_git_bash_locator_finds_bash'
    $lay = Join-Path $work 'layouts'
    function New-Layout([string]$root, [string]$exec, [string[]]$bashes) {
        [void][IO.Directory]::CreateDirectory((Join-Path $root $exec))
        foreach ($b in $bashes) { $p = Join-Path $root $b; [void][IO.Directory]::CreateDirectory((Split-Path -Parent $p)); Write-Text $p 'stub' }
        return (Join-Path $root $exec)
    }
    $e = New-Layout (Join-Path $lay 'Git') 'mingw64/libexec/git-core' @('bin/bash.exe', 'usr/bin/bash.exe')
    Same 'a standard install: <exec-path>/../../../bin/bash.exe' ([IO.Path]::GetFullPath((Join-Path $lay 'Git/bin/bash.exe'))) (Get-GitBash -ExecPath $e)
    Same '...with no extra PATH (the bin/bash.exe launcher sets it)' '' $script:WikiGitBashExtraPath
    $e = New-Layout (Join-Path $lay 'PortableGit') 'mingw64/libexec/git-core' @('usr/bin/bash.exe')
    Same 'a PortableGit layout with only usr/bin/bash.exe: that one' ([IO.Path]::GetFullPath((Join-Path $lay 'PortableGit/usr/bin/bash.exe'))) (Get-GitBash -ExecPath $e)
    Has '...and its Git tools go on PATH' $script:WikiGitBashExtraPath ([IO.Path]::GetFullPath((Join-Path $lay 'PortableGit/mingw64/bin')))
    $e = New-Layout (Join-Path $lay 'Arm') 'clangarm64/libexec/git-core' @('bin/bash.exe')
    Same 'a clangarm64 install' ([IO.Path]::GetFullPath((Join-Path $lay 'Arm/bin/bash.exe'))) (Get-GitBash -ExecPath $e)
    if ($onWindows) {
        $real = Get-GitBash
        if ($real -and [IO.File]::Exists($real) -and $real.EndsWith('bash.exe', [StringComparison]::OrdinalIgnoreCase)) { Ok "this machine's Git for Windows bash: $real" }
        else { Bad "this machine's Git for Windows bash ($($script:WikiGitBashWhy))" }
    } else { Skip "this machine's Git for Windows bash (Windows only)" }

    Write-Host '== t_git_bash_locator_never_uses_wsl'
    # Bash two levels up (in mingw64) and bash on PATH are decoys: neither may be taken.
    $e = New-Layout (Join-Path $lay 'NoBash') 'mingw64/libexec/git-core' @('mingw64/bin/bash.exe', 'mingw64/bash.exe')
    $decoy = Join-Path $lay 'wsl'; [void][IO.Directory]::CreateDirectory($decoy)
    Write-Text (Join-Path $decoy 'bash.exe') 'stub'; Write-Text (Join-Path $decoy 'bash') 'stub'
    $savedPath = $env:PATH
    try {
        $env:PATH = $decoy + [IO.Path]::PathSeparator + $env:PATH
        $got = Get-GitBash -ExecPath $e
    } finally { $env:PATH = $savedPath }
    Same 'no bash in the Git for Windows layout: none, though bash is on PATH and in mingw64' '' ([string]$got)
    Has '...and it says where it looked' $script:WikiGitBashWhy ([IO.Path]::GetFullPath((Join-Path $lay 'NoBash/usr/bin/bash.exe')).Replace('\', '/'))
    $r = Invoke-PsScript ('$script:WikiOnWindows = $true' + $LF + 'function Get-GitBash { $script:WikiGitBashWhy = ''not at X''; return $null }' + $LF +
        '$script:WikiRoot = ''' + $work + '''' + $LF + '$script:WikiSub = ''eol''' + $LF + 'exit (Invoke-WikiBash @(''eol'', ''--recheckout''))') $work
    Same 'Invoke-WikiBash without Git Bash on Windows: refused (exit 3)' 3 $r.Code
    Has '...with the plan''s words' $r.Err 'sumela-wiki: Git for Windows bash not found; install Git for Windows (not at X).'
    Has '...and never bash from PATH' $r.Err 'never bash from PATH, which may be WSL. Nothing was done.'
    if ($onWindows) {
        $real = [string](Get-GitBash)
        $sys = [string]$env:SystemRoot
        if ($real -and -not ($sys -and $real.StartsWith($sys, [StringComparison]::OrdinalIgnoreCase)) -and ($real.IndexOf('WindowsApps', [StringComparison]::OrdinalIgnoreCase) -lt 0)) { Ok "this machine: not WSL's bash ($real)" }
        else { Bad "this machine: not WSL's bash ($real)" }
    } else { Skip "this machine: not WSL's bash (Windows only)" }

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_crlf_input_lf_output'
    Same 'ConvertTo-WikiLf drops each trailing CR' ('a' + $LF + 'b' + $LF) (ConvertTo-WikiLf ('a' + $CR + $LF + 'b' + $CR + $LF))
    Same '...ends an unterminated last line with LF' ('a' + $LF + 'b' + $LF) (ConvertTo-WikiLf ('a' + $CR + $LF + 'b'))
    Same '...keeps a CR inside a line' ('a' + $CR + 'b' + $LF) (ConvertTo-WikiLf ('a' + $CR + 'b' + $CR + $LF))
    Same '...and gives nothing for nothing' '' (ConvertTo-WikiLf '')
    $d = Join-Path $work 'crlf'; [void][IO.Directory]::CreateDirectory($d)
    $rec = Join-Path $d 'record.md'
    $crlfText = '---' + $CR + $LF + 'type: task' + $CR + $LF + '---' + $CR + $LF + '## Task Ground Rules' + $CR + $LF + '- R1 ' + $sCed + ' ' + $IDot + $CR + $LF
    Write-Text $rec $crlfText
    $lines = Read-WikiLines $rec
    Same 'Read-WikiLines: a heading matches on a CRLF record' '1' ([string]@($lines | Where-Object { [string]::Equals($_, '## Task Ground Rules', [StringComparison]::Ordinal) }).Count)
    if ((-not $onWindows) -and ($null -ne $modeType)) { [IO.File]::SetUnixFileMode($rec, [Enum]::ToObject($modeType, 493)) }
    $before = Get-Mode $rec
    Same 'Write-WikiLf: written' $true (Write-WikiLf $rec $crlfText)
    $bytes = [IO.File]::ReadAllBytes($rec)
    Same '...no CR on disk' 0 @($bytes | Where-Object { $_ -eq 13 }).Count
    Same '...the text, LF line ends' (ConvertTo-WikiLf $crlfText) ($utf8.GetString($bytes))
    if ($before) { Same '...the file''s mode is kept' '755' (Get-Mode $rec) } else { Skip '...the file''s mode is kept (no POSIX modes here)' }
    Same '...no temporary file is left beside it' 'record.md' ([string]::Join(' ', @([IO.Directory]::GetFiles($d) | ForEach-Object { [IO.Path]::GetFileName($_) })))
    if ($bash) {
        $r = Invoke-ShScript ('printf ''a\r\nb'' | write_lf ''' + (Join-Path $d 'sh.md').Replace('\', '/') + '''') $work
        Write-Text (Join-Path $d 'ps.md') ('a' + $CR + $LF + 'b'); [void](Write-WikiLf (Join-Path $d 'ps.md') ('a' + $CR + $LF + 'b'))
        SameBytes 'write_lf and Write-WikiLf write the same bytes' ([IO.File]::ReadAllBytes((Join-Path $d 'sh.md'))) ([IO.File]::ReadAllBytes((Join-Path $d 'ps.md')))
    } else { Skip 'write_lf and Write-WikiLf write the same bytes (no bash)' }

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_state_mkdir_refuses_links'
    $sm = Join-Path $work 'statemk'
    foreach ($x in @('a', 'b', 'c', 'd', 'sh')) { [void][IO.Directory]::CreateDirectory((Join-Path $sm ($x + '/.sumela'))) }
    $out = Join-Path $work 'sm-outside'; [void][IO.Directory]::CreateDirectory($out)
    $mk = { param([string]$d) return (Invoke-PsScript ('Initialize-WikiAnchor ''' + $d + '''' + $LF + 'if (New-WikiStateDir) { Write-WikiOut (''ok'' + [char]10) } else { Write-WikiOut (''refused'' + [char]10) }') $work) }
    $r = & $mk (Join-Path $sm 'a')
    Same 'a fresh install: created' ('ok' + $LF) $r.Out
    $gi = Join-Path $sm 'a/.sumela/.wiki/.gitignore'
    Same '...its .gitignore holds * and LF' '42,10' (([IO.File]::ReadAllBytes($gi)) -join ',')
    Same '...no temporary file is left' '.gitignore' ([string]::Join(' ', @([IO.Directory]::GetFiles((Join-Path $sm 'a/.sumela/.wiki')) | ForEach-Object { [IO.Path]::GetFileName($_) })))
    if ($bash) {
        $r = Invoke-ShScript 'wiki_anchor ""; wiki_state_mkdir' (Join-Path $sm 'sh')
        SameBytes '...the same bytes as wiki_state_mkdir writes' ([IO.File]::ReadAllBytes((Join-Path $sm 'sh/.sumela/.wiki/.gitignore'))) ([IO.File]::ReadAllBytes($gi))
    } else { Skip '...the same bytes as wiki_state_mkdir writes (no bash)' }
    $old = New-Object DateTime 2020, 1, 1, 0, 0, 0, ([DateTimeKind]::Utc)
    [IO.File]::SetLastWriteTimeUtc($gi, $old)
    $r = & $mk (Join-Path $sm 'a')
    Same 'a second call leaves a correct .gitignore as it is' 2020 ([IO.File]::GetLastWriteTimeUtc($gi).Year)
    Write-Text $gi ('notes' + $LF + '!keep' + $LF)
    $r = & $mk (Join-Path $sm 'a')
    Same 'an edited .gitignore is written back to *' '42,10' (([IO.File]::ReadAllBytes($gi)) -join ',')
    if ($onWindows) { Skip 'links (creating them needs a privilege on Windows)' }
    else {
        [void](New-Item -ItemType SymbolicLink -Path (Join-Path $sm 'b/.sumela/.wiki') -Target $out)
        $r = & $mk (Join-Path $sm 'b')
        Same '.sumela/.wiki a link to a directory outside: refused' ('refused' + $LF) $r.Out
        Has '...saying why' $r.Err 'is a symbolic link; nothing is written there'
        Same '...nothing written outside' 0 @([IO.Directory]::GetFileSystemEntries($out)).Count
        [void](New-Item -ItemType Directory -Path (Join-Path $sm 'd/.sumela/.wiki'))
        [void](New-Item -ItemType SymbolicLink -Path (Join-Path $sm 'd/.sumela/.wiki/.gitignore') -Target (Join-Path $out 'planted'))
        $r = & $mk (Join-Path $sm 'd')
        Same 'a dangling .gitignore link: refused, its target never created' ('refused' + $LF + '0') ($r.Out + @([IO.Directory]::GetFileSystemEntries($out)).Count)
        [IO.Directory]::Delete((Join-Path $sm 'c/.sumela'))
        [void](New-Item -ItemType SymbolicLink -Path (Join-Path $sm 'c/.sumela') -Target $out)
        $r = & $mk (Join-Path $sm 'c')
        Same '.sumela itself a link: refused or not anchored, nothing written outside' 0 @([IO.Directory]::GetFileSystemEntries($out)).Count
        Same '...not created' $false ($r.Out -ceq ('ok' + $LF))
    }

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_write_verified_fails_on_missing_heading'
    $v = Join-Path $d 'task.md'
    $orig = '# Task' + $LF + $LF + '## Task Ground Rules' + $LF + $LF + '- R1 first' + $LF
    Write-Text $v $orig
    $r = Invoke-PsScript ('if (Write-WikiChecked ''' + $v + ''' (''# Task'' + [char]10 + ''## Task Decisions'' + [char]10 + ''- R2 second'' + [char]10) @(''## Task Ground Rules'', ''- R2 second'')) { exit 0 } else { exit 1 }') $work
    Same 'the new text lacks a heading it must have: not written (exit 1)' 1 $r.Code
    Same '...the file is left as it was' $orig ([IO.File]::ReadAllText($v, $utf8))
    Same '...stderr names only the missing line, and that nothing was written' ('sumela-wiki: ' + $v.Replace('\', '/') + ': the new text is missing a line: ## Task Ground Rules' + $LF + 'sumela-wiki: ' + $v.Replace('\', '/') + ' was not written' + $LF) $r.Err
    Same '...no temporary file is left' 'ps.md record.md sh.md task.md' ([string]::Join(' ', @([IO.Directory]::GetFiles($d) | ForEach-Object { [IO.Path]::GetFileName($_) } | Sort-Object)))
    $ok = Write-WikiChecked $v ('# Task' + $CR + $LF + '## Task Ground Rules' + $CR + $LF + '- R2 second' + $CR + $LF) @('## Task Ground Rules', '- R2 second')
    Same 'CRLF text with every line it must have: written' $true $ok
    Same '...with LF line ends' ('# Task' + $LF + '## Task Ground Rules' + $LF + '- R2 second' + $LF) ([IO.File]::ReadAllText($v, $utf8))
    Same 'Get-WikiMissingLines names the missing ones' 'and this' ([string]::Join('|', (Get-WikiMissingLines $v @('# Task', 'and this'))))

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_unknown_subcommand_exit2'
    $B = Join-Path $work 'budgets'; New-Install $B
    $usageCases = @(@('frobnicate'), @(), @('--verbose', 'eol', '--check'), @('-C'), @('-C', '.', '-C', '.', 'eol', '--check'), @('eol'), @('eol', '--fix'),
        @('eol', '--check', '--recheckout'), @('EOL', '--check'))
    foreach ($a in $usageCases) {
        $label = 'sumela-wiki.ps1 ' + ($a -join ' ')
        $p = Invoke-Ps $a $B $null
        if (($p.Code -eq 2) -and ($p.Out.Length -eq 0) -and $p.Err.StartsWith('sumela-wiki: ', [StringComparison]::Ordinal)) { Ok "${label}: exit 2, stdout empty" }
        else { Bad "${label}: exit 2, stdout empty (exit $($p.Code); out '$($p.Out)'; err '$($p.Err)')" }
        if ($bash) {
            $s = Invoke-Sh $a $B $null
            Same "...the same stderr as sumela-wiki.sh" $s.Err $p.Err
        }
    }
    $p = Invoke-Ps @('--help') $B $null
    Same '--help exits 0' 0 $p.Code
    Has '...with the usage on stdout' $p.Out 'usage: sumela-wiki [-C <dir>] <subcommand> [<argument>...]'

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_dispatch_contract'
    $tc = Join-Path $work 'toolcopy'
    $tcDir = Join-Path $tc '.sumela/skills/using-second-brain/scripts'
    [void][IO.Directory]::CreateDirectory((Join-Path $tcDir 'lib')); [void][IO.Directory]::CreateDirectory((Join-Path $tc 'scripts/lib'))
    foreach ($f in @('sumela-wiki.ps1', 'sumela-wiki.sh', 'lib/wiki-common.ps1', 'lib/wiki-common.sh')) { [IO.File]::Copy((Join-Path $toolDir $f), (Join-Path $tcDir $f)) }
    foreach ($f in @('sumela-context-budgets.tsv', 'sumela-state.sh', 'sumela-state.ps1')) { [IO.File]::Copy((Join-Path $repoRoot ('scripts/lib/' + $f)), (Join-Path $tc ('scripts/lib/' + $f))) }
    $tcPs = Join-Path $tcDir 'sumela-wiki.ps1'
    Write-Text (Join-Path $tc '.sumela/VERSION') ('0.20.0' + $LF)
    $p = Invoke-PsTool $tcPs @('digest', '--branch') $B
    Same 'a subcommand this version has not built yet: exit 3' 3 $p.Code
    Same '...naming the release that ships it' ('sumela-wiki: digest is not in this version of the tool (SumelaOS 0.20.0); it ships with SumelaOS 0.20.1. Nothing was done.' + $LF) $p.Err
    Write-Text (Join-Path $tc '.sumela/VERSION') ('0.20.1' + $CR + $LF)
    $p = Invoke-PsTool $tcPs @('digest') $B
    Same 'missing from an install whose version ships it: exit 1' 1 $p.Code
    Same '...one line' ('sumela-wiki: digest failed to run (lib/wiki-digest.sh is missing from this install of SumelaOS 0.20.1)' + $LF) $p.Err
    $p = Invoke-PsTool $tcPs @('compact') $B
    Same 'a 0.20.2 subcommand under 0.20.1: exit 3' 3 $p.Code
    # A twin module: resolve-legacy lives in lib/wiki-legacy.ps1, its function is Invoke-WikiLegacy.
    Write-Text (Join-Path $tcDir 'lib/wiki-legacy.ps1') (
        'function Invoke-WikiLegacy([string[]]$Arguments) {' + $LF +
        '    Write-WikiOut (''root='' + $script:WikiRoot + [char]10 + ''wiki='' + $script:WikiRel + [char]10 + ''sub='' + $script:WikiSub + [char]10 + ''argc='' + @($Arguments).Count + [char]10)' + $LF +
        '    foreach ($a in $Arguments) { Write-WikiOut (''arg='' + $a + [char]10) }' + $LF +
        '    return 7' + $LF + '}' + $LF)
    [void][IO.Directory]::CreateDirectory((Join-Path $B 'sub/deeper'))
    $p = Invoke-PsTool $tcPs @('-C', (Join-Path $B 'sub/deeper'), 'resolve-legacy', '--scan', 'two words') $work
    Same 'a twin module''s return value is the exit code' 7 $p.Code
    Same '...it gets the arguments as given and the anchor from -C' ('root=' + $B.Replace('\', '/') + $LF + 'wiki=docs/second-brain/wiki' + $LF + 'sub=resolve-legacy' + $LF + 'argc=2' + $LF + 'arg=--scan' + $LF + 'arg=two words' + $LF) $p.Out
    Same '...nothing on stderr' '' $p.Err
    Write-Text (Join-Path $tcDir 'lib/wiki-legacy.ps1') ('function Invoke-WikiLegacy([string[]]$Arguments) { 1; return 0 }' + $LF)
    $p = Invoke-PsTool $tcPs @('resolve-legacy') $B
    Same 'a twin that returns more than its exit code: exit 1' 1 $p.Code
    Has '...as an internal error' $p.Err 'sumela-wiki: resolve-legacy failed to run (Invoke-WikiLegacy returned 2 values, not one exit code)'
    [IO.File]::Delete((Join-Path $tcDir 'lib/wiki-legacy.ps1'))
    if ($bash) {
        Write-Text (Join-Path $tcDir 'lib/wiki-legacy.sh') ('wiki_legacy_main() { printf ''bash root=%s args=%s|%s\n'' "$WIKI_ROOT" "$1" "$2"; return 5; }' + $LF)
        $p = Invoke-PsTool $tcPs @('-C', $B, 'resolve-legacy', '--scan', 'two words') $work
        Same 'a module with no twin runs through bash: its exit code' 5 $p.Code
        Has '...its output, with -C and the arguments passed on' $p.Out 'args=--scan|two words'
    } else { Skip 'a module with no twin runs through bash (no bash)' }

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_budgets_from_tsv_and_local_override'
    $listing = ''
    foreach ($line in [IO.File]::ReadAllLines($tsv)) {
        if ($line.StartsWith('#', [StringComparison]::Ordinal) -or -not $line.StartsWith('wiki-', [StringComparison]::Ordinal)) { continue }
        $f = $line.Split([char]9); $listing += $f[0] + ' ' + $f[1] + ';'
    }
    $psRead = 'Initialize-WikiAnchor ''''' + $LF + 'foreach ($kk in ''' + $listing + '''.TrimEnd('';'').Split('';'')) { $x = $kk.Split('' ''); Write-WikiOut ($kk + '' '' + (Get-WikiBudget $x[0] $x[1]) + ''/'' + (Get-WikiBudget $x[0] $x[1] ''lines'') + ''/'' + (Get-WikiBudget $x[0] $x[1] ''max_line'') + [char]10) }'
    $shRead = 'wiki_anchor ""' + $LF + 'echo ''' + $listing + ''' | tr '';'' ''\n'' | while read -r k key; do [ -n "$k" ] || continue; wiki_budget b "$k" "$key"; wiki_budget l "$k" "$key" lines; wiki_budget m "$k" "$key" max_line; printf ''%s %s %s/%s/%s\n'' "$k" "$key" "$b" "$l" "$m"; done'
    $p = Invoke-PsScript $psRead $B
    Same 'the twin reads every wiki row: exit 0, nothing on stderr' '0|' ([string]$p.Code + '|' + $p.Err)
    Has '...the digest at 8000' $p.Out ('wiki-output digest 8000/-/-' + $LF)
    Has '..._INDEX.md lines at most 200 B' $p.Out ('wiki-page _INDEX.md 8000/120/200' + $LF)
    if ($bash) { $s = Invoke-ShScript $shRead $B; Same '...and reads what bash reads' $s.Out $p.Out } else { Skip '...and reads what bash reads (no bash)' }
    Write-Text (Join-Path $B '.sumela/context-budgets.local.tsv') ("wiki-output`tcatalog`t12000`t-`t-`tyes`tsmaller" + $CR + $LF + "wiki-output`tsearch`t12k`t-`t-`tyes`tbad" + $CR + $LF + "eager-member`tCLAUDE.md.template`t1`t-`t-`tyes`tnot the tool's" + $LF)
    $p = Invoke-PsScript $psRead $B
    Has 'a local row replaces an overridable row (CRLF local file)' $p.Out ('wiki-output catalog 12000/-/-' + $LF)
    Has 'a malformed local row is ignored' $p.Out ('wiki-output search 4000/20/-' + $LF)
    Has '...with a notice' $p.Err 'sumela-wiki: notice: .sumela/context-budgets.local.tsv line 2 is malformed and was ignored'
    if ($bash) { $s = Invoke-ShScript $shRead $B; Same '...values as bash reads them' $s.Out $p.Out; Same '...the same notice text' $s.Err $p.Err } else { Skip '...as bash reads them (no bash)' }

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_non_overridable_rows_refuse_override'
    Write-Text (Join-Path $B '.sumela/context-budgets.local.tsv') ("wiki-output`tdigest`t9000`t-`t-`tyes`tmore" + $LF + "wiki-page`tactive-project-context.md`t5000`t-`t-`tno`tbigger" + $LF + "wiki-output`tdigest-team-section`t900`t-`t-`tyes`twider" + $LF)
    $p = Invoke-PsScript $psRead $B
    Has 'the digest keeps 8000' $p.Out ('wiki-output digest 8000/-/-' + $LF)
    Has 'its team section keeps 400' $p.Out ('wiki-output digest-team-section 400/-/-' + $LF)
    Has 'current state keeps 3000' $p.Out ('wiki-page active-project-context.md 3000/45/300' + $LF)
    $n1 = 'sumela-wiki: notice: .sumela/context-budgets.local.tsv line 1 changes the budget wiki-output digest, which cannot be overridden; 8000 B stands'
    Has '...with a notice' $p.Err $n1
    $sd = Get-SumelaStateDir -Root $B
    $notices = Join-Path $sd 'wiki-notices'
    $count = @([IO.File]::ReadAllLines($notices) | Where-Object { $_.StartsWith('budget-override-refused', [StringComparison]::Ordinal) }).Count
    Same '...recorded in the state directory, once each' 3 $count
    if ($bash) {
        $s = Invoke-ShScript $shRead $B
        Same '...bash prints the same notices' $s.Err $p.Err
        $count = @([IO.File]::ReadAllLines($notices) | Where-Object { $_.StartsWith('budget-override-refused', [StringComparison]::Ordinal) }).Count
        Same '...and the twins share the record: still once each' 3 $count
    } else { Skip '...bash prints the same notices (no bash)' }

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_eol_check_and_recheckout_refuses_dirty_wiki'
    $E = Join-Path $work 'eol'; New-Install $E
    tgit -C $E config core.autocrlf true
    $W = Join-Path $E 'docs/second-brain/wiki'
    [void][IO.Directory]::CreateDirectory((Join-Path $W '_tasks')); [void][IO.Directory]::CreateDirectory((Join-Path $E 'docs/other'))
    Write-Text (Join-Path $W '_LOG.md') ('# Log' + $CR + $LF + '## [2026-01-01] note | one' + $CR + $LF)
    Write-Text (Join-Path $W '_tasks/2026-01-01-task-one.md') ('---' + $CR + $LF + 'type: task' + $CR + $LF)
    Write-Text (Join-Path $W ('notes-' + $oUml + $gBrv + 'renim.md')) ('# ' + $OUml + $gBrv + 'renim' + $CR + $LF)
    Write-Text (Join-Path $E 'docs/other/outside.md') ('# Outside' + $CR + $LF)
    tgit -C $E add -A
    tgit -C $E commit -qm 'wiki with CRLF in the working tree'
    Write-Text (Join-Path $E '.gitattributes') ('docs/second-brain/wiki/** text eol=lf' + $LF)
    tgit -C $E add .gitattributes
    tgit -C $E commit -qm 'pin the wiki to LF'
    $p = Invoke-Ps @('eol', '--check') $E $null
    Same 'eol --check: exactly crlf=3, exit 0, nothing on stderr' ('0|crlf=3' + $LF + '|') ([string]$p.Code + '|' + $p.Out + '|' + $p.Err)
    if ($bash) { $s = Invoke-Sh @('eol', '--check') $E $null; Same '...what sumela-wiki.sh prints' $s.Out $p.Out } else { Skip '...what sumela-wiki.sh prints (no bash)' }
    $p = Invoke-Ps @('-C', (Join-Path $E 'docs'), 'eol', '--check') $work $null
    Same '...from elsewhere with -C' ('crlf=3' + $LF) $p.Out
    if ($bash) {
        $outside = [IO.File]::ReadAllBytes((Join-Path $E 'docs/other/outside.md'))
        Write-Text (Join-Path $W '_LOG.md') ('# Log' + $CR + $LF + '## [2026-01-01] note | one' + $CR + $LF + 'more' + $CR + $LF)
        $p = Invoke-Ps @('eol', '--recheckout') $E $null
        Same 'a modified wiki file: --recheckout (through bash) refuses, exit 3' 3 $p.Code
        Has '...saying a checkout would overwrite it and nothing was changed' $p.Err 'eol --recheckout refused: these wiki files have changes beyond their line ends, which a checkout would overwrite; nothing was changed'
        Write-Text (Join-Path $W '_LOG.md') ('# Log' + $CR + $LF + '## [2026-01-01] note | one' + $CR + $LF)
        $p = Invoke-Ps @('eol', '--recheckout') $E $null
        Same 'a clean wiki: exit 0, says what it did, crlf=0' ('0|checked out again: 3 files under docs/second-brain/wiki' + $LF + 'crlf=0' + $LF + '|') ([string]$p.Code + '|' + $p.Out + '|' + $p.Err)
        Same '...the wiki files hold no CR' 0 @([IO.File]::ReadAllBytes((Join-Path $W '_LOG.md')) | Where-Object { $_ -eq 13 }).Count
        SameBytes '...the file outside the wiki is untouched' $outside ([IO.File]::ReadAllBytes((Join-Path $E 'docs/other/outside.md')))
        Same '...and the twin now counts crlf=0' ('crlf=0' + $LF) (Invoke-Ps @('eol', '--check') $E $null).Out
    } else { Skip 'eol --recheckout through bash (no bash)' }

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_twin_review_fixes'
    # [R1-16 review] The fixes of the review, in the PowerShell twin and against bash where both run.
    $notWin = -not $onWindows
    # One spelling of a path for both twins on Windows: git's, D:/a/b; elsewhere a backslash is a letter.
    Same 'a Windows path is spelled as git and Git Bash''s pwd -W spell it' 'D:/a/b c|C:/|//host/share/x' ((ConvertTo-WikiFwd 'D:\a\b c' $true) + '|' + (ConvertTo-WikiFwd 'C:\' $true) + '|' + (ConvertTo-WikiFwd '\\host\share\x' $true))
    Same '...and a backslash elsewhere stays' '/a\b' (ConvertTo-WikiFwd '/a\b' $false)
    # A nested linked worktree without .sumela/ (item 3).
    $treeId = '4b825dc642cb6eb9a060e54bf8d69288fbee4904'     # the empty tree, which git knows without an object
    $env:GIT_AUTHOR_NAME = 'F'; $env:GIT_AUTHOR_EMAIL = 'f@example.com'; $env:GIT_COMMITTER_NAME = 'F'; $env:GIT_COMMITTER_EMAIL = 'f@example.com'
    $bareC = ((Invoke-Child 'git' @('-C', $B, 'commit-tree', '-m', 'no install', $treeId) $work $null).Out).Trim()
    foreach ($n in @('GIT_AUTHOR_NAME', 'GIT_AUTHOR_EMAIL', 'GIT_COMMITTER_NAME', 'GIT_COMMITTER_EMAIL')) { [Environment]::SetEnvironmentVariable($n, [NullString]::Value) }
    $nested = Join-Path $B '.claude/worktrees/wt'
    tgit -C $B worktree add -q --detach $nested $bareC
    $p = Invoke-Ps @('-C', $nested, 'eol', '--check') $work $null
    Same 'a nested linked worktree without .sumela/: exit 3' 3 $p.Code
    Has '...not the main checkout''s install' $p.Err ('no SumelaOS install (.sumela/) in this linked worktree (' + $nested.Replace('\', '/') + ')')
    if ($bash) { $s = Invoke-Sh @('-C', $nested, 'eol', '--check') $work $null; Same '...bash says the same' $s.Err $p.Err }
    tgit -C $B worktree remove --force $nested
    # Backslashes (item 9).
    $p = Invoke-Ps @('eol', '--check') $B @{ 'WIKI_PATH' = 'docs\..\..\x' }
    Same 'WIKI_PATH=docs\..\..\x is refused (exit 3)' 3 $p.Code
    if ($bash) { $s = Invoke-Sh @('eol', '--check') $B @{ 'WIKI_PATH' = 'docs\..\..\x' }; Same '...as in bash' $s.Err $p.Err }
    $r = Invoke-PsScript ('$env:WIKI_PATH = ''C:\wiki''; Initialize-WikiAnchor ''' + $B + '''; Write-WikiOut ($script:WikiRel + ''|'' + $script:WikiDir)') $work
    Same 'WIKI_PATH=C:\wiki is absolute' 'C:/wiki|C:/wiki' $r.Out
    # The wiki in another checkout (item 2).
    $other = Join-Path $work 'other'; New-Install $other
    $p = Invoke-Ps @('eol', '--check') $B @{ 'WIKI_PATH' = (Join-Path $other 'docs/second-brain/wiki') }
    Same 'WIKI_PATH naming another checkout''s wiki: --check refuses (exit 3)' 3 $p.Code
    Has '...naming both work trees' $p.Err ('is not in this install''s work tree (' + $B.Replace('\', '/') + ') but in ' + $other.Replace('\', '/'))
    if ($bash) { $s = Invoke-Sh @('eol', '--check') $B @{ 'WIKI_PATH' = (Join-Path $other 'docs/second-brain/wiki') }; Same '...as in bash' $s.Err $p.Err }
    # Links: both twins anchor at the physical install, also when PowerShell hands the run to bash (item 8).
    if ($notWin) {
        $link = Join-Path $work 'link-to-budgets'
        [void](New-Item -ItemType SymbolicLink -Path $link -Target $B)
        Write-Text (Join-Path $tcDir 'lib/wiki-legacy.ps1') ('function Invoke-WikiLegacy([string[]]$Arguments) { Write-WikiOut (''root='' + $script:WikiRoot + [char]10); return 0 }' + $LF)
        $p = Invoke-PsTool $tcPs @('-C', (Join-Path $link 'sub'), 'resolve-legacy') $work
        Same '-C through a link: the twin anchors at the physical install' ('root=' + $B + $LF) $p.Out
        [IO.File]::Delete((Join-Path $tcDir 'lib/wiki-legacy.ps1'))
        if ($bash) {
            Write-Text (Join-Path $tcDir 'lib/wiki-legacy.sh') ('wiki_legacy_main() { printf ''root=%s\n'' "$WIKI_ROOT"; printf ''arg=[%s]\n'' "$@"; return 0; }' + $LF)
            $p = Invoke-PsTool $tcPs @('-C', (Join-Path $link 'sub'), 'resolve-legacy', 'x') $work
            Same '...and so does bash, given the same -C' ('root=' + $B + $LF + 'arg=[x]' + $LF) $p.Out
        }
    } else { Skip 'links (they need privileges on Windows)' }
    # Arguments that a command line would mangle reach bash intact (item 16).
    if ($bash) {
        Write-Text (Join-Path $tcDir 'lib/wiki-legacy.sh') ('wiki_legacy_main() { printf ''arg=[%s]\n'' "$@"; return 0; }' + $LF)
        $tricky = @('Use "pnpm"', 'C:\build\out', 'two  spaces', ($sCed + ' ' + $IDot + ' ' + $iDotless), '', 'it''s')
        $p = Invoke-PsTool $tcPs (@('-C', $B, 'resolve-legacy') + $tricky) $work
        $want = ''
        foreach ($t in $tricky) { $want += 'arg=[' + $t + ']' + $LF }
        Same 'quotes, backslashes, spaces, non-ASCII, an empty argument: all arrive as written' ($want + '|0') ($p.Out + '|' + $p.Code)
        Same '...and the argument file is gone' 0 @([IO.Directory]::GetFiles([IO.Path]::GetTempPath(), 'argv.*', [IO.SearchOption]::AllDirectories) | Where-Object { $_.IndexOf('sumela-wiki.', [StringComparison]::Ordinal) -ge 0 }).Count
        [IO.File]::Delete((Join-Path $tcDir 'lib/wiki-legacy.sh'))
    } else { Skip 'arguments through Git Bash (no bash)' }
    # Control characters in what is printed (item 11).
    $p = Invoke-Ps @(('fr' + [char]27 + '[31m' + [char]7 + 'ob')) $B $null
    Has 'an unknown subcommand with control characters is printed with ''?''' $p.Err "unknown subcommand 'fr?[31m?ob'"
    if ($bash) { $s = Invoke-Sh @(('fr' + [char]27 + '[31m' + [char]7 + 'ob')) $B $null; Same '...as bash prints it' $s.Err $p.Err }
    # Local tables: a BOM, UTF-16, a device (items 12, 19).
    $bi = Join-Path $work 'bom-install'; New-Install $bi
    $lt = Join-Path $bi '.sumela/context-budgets.local.tsv'
    Write-Bytes $lt ([byte[]]@(0xEF, 0xBB, 0xBF) + $utf8.GetBytes("wiki-output`tcatalog`t12000`t-`t-`tyes`tafter a BOM" + $LF))
    $one = 'Initialize-WikiAnchor ''''' + $LF + 'Write-WikiOut (Get-WikiBudget wiki-output catalog)'
    Same 'a local table after a UTF-8 BOM is read' '12000' (Invoke-PsScript $one $bi).Out
    if ($bash) { Same '...as bash reads it' '12000' (Invoke-ShScript ('wiki_anchor ""; wiki_budget v wiki-output catalog; printf %s "$v"') $bi).Out }
    Write-Bytes $lt ([byte[]]@(0xFF, 0xFE, 0x77, 0x00, 0x69, 0x00))
    $r = Invoke-PsScript $one $bi
    Same 'a UTF-16 local table is ignored' '16000' $r.Out
    Has '...with a notice' $r.Err 'sumela-wiki: notice: .sumela/context-budgets.local.tsv is UTF-16 and was ignored (save it as UTF-8)'
    if ($bash) { $s = Invoke-ShScript ('wiki_anchor ""; wiki_budget v wiki-output catalog; printf %s "$v"') $bi; Same '...bash prints the same notice' $s.Err $r.Err }
    if ($notWin -and [IO.File]::Exists('/dev/zero')) {
        [IO.File]::Delete($lt)
        [void](New-Item -ItemType SymbolicLink -Path $lt -Target '/dev/zero')
        $r = Invoke-PsScript $one $bi
        Same 'a local table that is a link to /dev/zero is never read (no hang)' '16000' $r.Out
        Has '...with a notice' $r.Err 'is not a regular file (a link or a device) and was ignored'
    } else { Skip 'a local table linked to /dev/zero (no device here)' }
    # Write-WikiChecked with no line to require writes (item 21); a link at the target is replaced (item 5).
    $wc = Join-Path $work 'checked.md'
    Same 'Write-WikiChecked with $null lines: written' $true (Write-WikiChecked $wc ('x' + $LF) $null)
    if ($notWin) {
        $outside = Join-Path $work 'outside-target'; Write-Text $outside ('outside' + $LF)
        $lk = Join-Path $work 'linked.md'
        [void](New-Item -ItemType SymbolicLink -Path $lk -Target $outside)
        [void](Write-WikiLf $lk ('replaced' + $LF))
        Same 'a link at the target is replaced, never followed' ('outside' + $LF + '|regular') ([IO.File]::ReadAllText($outside) + '|' + $(if (Test-WikiRegularFile $lk) { 'regular' } else { 'link' }))
        $od = Join-Path $work 'outside-dir'; [void][IO.Directory]::CreateDirectory($od); $lk = Join-Path $work 'dirlink.md'
        [void](New-Item -ItemType SymbolicLink -Path $lk -Target $od)
        [void](Write-WikiLf $lk ('replaced' + $LF))
        Same 'a link to a directory is replaced, never followed' '0|regular' ([string]@([IO.Directory]::GetFileSystemEntries($od)).Count + '|' + $(if (Test-WikiRegularFile $lk) { 'regular' } else { 'link' }))
    } else { Skip 'a link at the target (Windows)' }
    $dd = Join-Path $work 'dir.md'; [void][IO.Directory]::CreateDirectory($dd)
    Same 'a directory at the target: refused, nothing in it' 'False|0' ([string](Write-WikiLf $dd ('x' + $LF)) + '|' + @([IO.Directory]::GetFileSystemEntries($dd)).Count)
    Same '...no temporary file is left' 0 @([IO.Directory]::GetFiles($work) | Where-Object { $_.IndexOf('.sumela-tmp.', [StringComparison]::Ordinal) -ge 0 }).Count

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_twin_second_review'
    # [R1-16 review, second pass]
    # The walk: a broken worktree link stops it; a nested clone and a submodule do not.
    $bw = Join-Path $B 'broken-wt'; [void][IO.Directory]::CreateDirectory($bw)
    Write-Text (Join-Path $bw '.git') ('gitdir: ' + $B + '/.git/worktrees/gone' + $LF)
    $p = Invoke-Ps @('-C', $bw, 'eol', '--check') $work $null
    Same 'a broken linked-worktree link: exit 3' 3 $p.Code
    if ($bash) { $s = Invoke-Sh @('-C', $bw, 'eol', '--check') $work $null; Same '...as bash says it' $s.Err $p.Err }
    $vl = Join-Path $B 'vendor/lib'; [void][IO.Directory]::CreateDirectory($vl); tgit init -q $vl
    $p = Invoke-Ps @('-C', $vl, 'eol', '--check') $work $null
    Same 'inside a nested clone under the install: the install''s wiki' ('0|crlf=0' + $LF) ([string]$p.Code + '|' + $p.Out)
    $vs = Join-Path $B 'vendor/sub'; [void][IO.Directory]::CreateDirectory($vs); Write-Text (Join-Path $vs '.git') ('gitdir: ../../.git/modules/sub' + $LF)
    $p = Invoke-Ps @('-C', $vs, 'eol', '--check') $work $null
    Same 'inside a submodule under the install: the install''s wiki' ('0|crlf=0' + $LF) ([string]$p.Code + '|' + $p.Out)
    # Spellings in another case (a case-insensitive disk only).
    [void][IO.Directory]::CreateDirectory((Join-Path $work 'CaseProbe'))
    if ([IO.Directory]::Exists((Join-Path $work 'caseprobe'))) {
        $caseRepo = Join-Path $work 'v/CaseRepo'; New-Install $caseRepo
        tgit -C $caseRepo config core.autocrlf true
        Write-Text (Join-Path $caseRepo 'docs/second-brain/wiki/page.md') ('x' + $CR + $LF)
        tgit -C $caseRepo add -A; tgit -C $caseRepo commit -qm crlf
        $p = Invoke-Ps @('-C', (Join-Path $work 'v/caserepo/docs'), 'eol', '--check') $work $null
        Same '-C spelled in another case: eol --check counts as usual' ('0|crlf=1' + $LF) ([string]$p.Code + '|' + $p.Out)
        $p = Invoke-Ps @('eol', '--check') (Join-Path $work 'v/CASEREPO') $null
        Same '...and a working directory spelled so' ('0|crlf=1' + $LF) ([string]$p.Code + '|' + $p.Out)
    } else { Skip 'spellings in another case (this file system tells case apart)' }
    # Arguments: one holding NUL is refused (it would reach bash as two).
    $r = Invoke-PsScript ('$script:WikiRoot = ''' + $B + '''; $script:WikiSub = ''resolve-legacy''' + $LF + 'exit (Invoke-WikiBash @(''resolve-legacy'', (''a'' + [char]0 + ''b'')))') $work
    Same 'Invoke-WikiBash: an argument with a NUL character: usage, exit 2' 2 $r.Code
    Has '...saying why' $r.Err 'an argument holds a NUL character, which cannot reach bash intact: a?b'
    if ($notWin) {
        # The run directory and the argument file belong to the user alone, as bash's mktemp -d. (GNU stat
        # first: it takes -f for the file system and prints that on stdout before it fails.)
        $fake = Join-Path $work 'fake-bash.sh'
        Write-Text $fake ('#!/bin/sh' + $LF + 'stat -c %a "$3" 2>/dev/null || stat -f %Lp "$3"; d=$(dirname "$3"); stat -c %a "$d" 2>/dev/null || stat -f %Lp "$d"' + $LF)
        Set-WikiUnixMode $fake 493
        $r = Invoke-PsScript ('$script:WikiRoot = ''' + $B + '''; $script:WikiSub = ''resolve-legacy''' + $LF + 'function Get-GitBash { return ''' + $fake + ''' }' + $LF + 'exit (Invoke-WikiBash @(''resolve-legacy''))') $work
        Same 'the argument file is 0600 and the run directory 0700' ('600' + $LF + '700' + $LF) $r.Out
        # Permissions: an existing file keeps its bits; a file the user cannot write is refused.
        foreach ($m in @(384, 416)) {
            $pf = Join-Path $work ('perm-' + $m + '.md'); Write-Text $pf ('old' + $LF); Set-WikiUnixMode $pf $m
            [void](Write-WikiLf $pf ('new' + $LF))
            Same ('a ' + [Convert]::ToString($m, 8) + ' file keeps its mode') ([Convert]::ToString($m, 8) + '|new' + $LF) ((Get-Mode $pf) + '|' + [IO.File]::ReadAllText($pf))
        }
        $ro = Join-Path $work 'perm-444.md'; Write-Text $ro ('locked' + $LF); Set-WikiUnixMode $ro 292
        $r = Invoke-PsScript ('if (Write-WikiLf ''' + $ro + ''' (''new'' + [char]10)) { exit 0 } else { exit 1 }') $work
        Same 'a 0444 file: refused, unchanged' ('1|locked' + $LF + '|444') ([string]$r.Code + '|' + [IO.File]::ReadAllText($ro) + '|' + (Get-Mode $ro))
        Has '...saying it is read-only' $r.Err 'perm-444.md is read-only; it was not written'
    } else { Skip 'POSIX modes of the run directory, the argument file and written files (Windows)' }
    # A BOM-only file and a missing empty line read as in bash.
    $bo = Join-Path $work 'bom-only.md'; Write-Bytes $bo ([byte[]]@(0xEF, 0xBB, 0xBF))
    Same 'Read-WikiLines: a file holding only a BOM has no line' 0 (Read-WikiLines $bo).Length
    $bh = (Join-Path $work 'bom-h.md').Replace('\', '/'); Write-Bytes $bh ([byte[]]@(0xEF, 0xBB, 0xBF) + $utf8.GetBytes('## H' + $CR + $LF + 'body' + $CR + $LF))
    $r = Invoke-PsScript ('if (Test-WikiReread ''' + $bh + ''' @(''## H'', '''')) { exit 0 } else { exit 1 }') $work
    Same 'a BOM''d CRLF file: the heading is found, a missing empty line is reported' ('1|sumela-wiki: ' + $bh + ': a line is missing: ' + $LF) ([string]$r.Code + '|' + $r.Err)
    if ($bash) {
        $s = Invoke-ShScript ('wiki_reread_check ''' + $bh + ''' ''## H'' ''''') $work
        Same '...as bash reports it' $r.Err $s.Err
    }
    # A BOM'd VERSION reads as its version in both twins.
    Write-Bytes (Join-Path $tc '.sumela/VERSION') ([byte[]]@(0xEF, 0xBB, 0xBF) + $utf8.GetBytes('0.20.2' + $CR + $LF))
    foreach ($f in @('lib/wiki-legacy.ps1', 'lib/wiki-legacy.sh')) { if ([IO.File]::Exists((Join-Path $tcDir $f))) { [IO.File]::Delete((Join-Path $tcDir $f)) } }
    $p = Invoke-PsTool $tcPs @('resolve-legacy') $B
    Same 'a VERSION with a BOM: its version (0.20.2 ships resolve-legacy: missing, exit 1)' 1 $p.Code
    if ($bash) { $s = Invoke-ShTool (Join-Path $tcDir 'sumela-wiki.sh') @('resolve-legacy') $B; Same '...as bash reads it' $s.Err $p.Err }
    Write-Text (Join-Path $tc '.sumela/VERSION') ('0.20.0' + $LF)
    # A configured fsmonitor command never runs from the twin's git calls.
    $fsm = Join-Path $work 'fsmonitor.sh'
    Write-Text $fsm ('#!/bin/sh' + $LF + 'echo ran >> "' + $work + '/fsmonitor-ran"' + $LF + 'exit 1' + $LF)
    if ($notWin) { Set-WikiUnixMode $fsm 493 }
    tgit -C $E config core.fsmonitor $fsm
    $p = Invoke-Ps @('eol', '--check') $E $null
    tgit -C $E config --unset core.fsmonitor
    Same 'with core.fsmonitor set, eol --check runs and the command never ran' '0|no' ([string]$p.Code + '|' + $(if ([IO.File]::Exists((Join-Path $work 'fsmonitor-ran'))) { 'yes' } else { 'no' }))

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_invariant_culture_under_tr_TR'
    $tr = $null
    try { $tr = [Globalization.CultureInfo]::GetCultureInfo('tr-TR') } catch { $tr = $null }
    if (($null -eq $tr) -or -not [string]::Equals($tr.TextInfo.ToLower('I'), [string][char]0x131, [StringComparison]::Ordinal)) {
        Skip 'tr-TR is not available here (invariant globalization)'
    } else {
        Write-Text (Join-Path $tcDir 'lib/wiki-legacy.ps1') (
            'function Invoke-WikiLegacy([string[]]$Arguments) {' + $LF +
            '    $t = [Globalization.CultureInfo]::CurrentCulture.Name + ''|'' + ([int][char](''I''.ToLower())).ToString(''X4'') + ''|'' + (1.5).ToString() + ''|'' + [Globalization.CultureInfo]::CurrentUICulture.Name' + $LF +
            '    [IO.File]::WriteAllText($Arguments[0], $t)' + $LF + '    return 0' + $LF + '}' + $LF)
        $probe = Join-Path $work 'culture.probe'
        $thread = [Threading.Thread]::CurrentThread
        $c0 = $thread.CurrentCulture; $u0 = $thread.CurrentUICulture
        try {
            $thread.CurrentCulture = $tr; $thread.CurrentUICulture = $tr
            & $tcPs -C $B resolve-legacy $probe
            $rc = $LASTEXITCODE
            $after = $thread.CurrentCulture.Name + '|' + $thread.CurrentUICulture.Name
        } finally { $thread.CurrentCulture = $c0; $thread.CurrentUICulture = $u0 }
        Same 'run in a tr-TR session: exit 0' 0 $rc
        Same '...the module ran under the invariant culture: "I" lowercases to i, 1.5 prints with a dot' '|0069|1.5|' ([IO.File]::ReadAllText($probe))
        Same '...and the session''s culture is tr-TR again afterwards' 'tr-TR|tr-TR' $after
        $cmd = '[Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]::GetCultureInfo(''tr-TR''); ' +
            '[Threading.Thread]::CurrentThread.CurrentUICulture = [Globalization.CultureInfo]::GetCultureInfo(''tr-TR''); ' +
            '& ''' + $toolPs + ''' eol --check; exit $LASTEXITCODE'
        $want = (Invoke-Ps @('eol', '--check') $E $null).Out
        $p = Invoke-Child $hostExe @('-NoProfile', '-Command', $cmd) $E @{ 'LC_ALL' = 'tr_TR.UTF-8' }
        Same 'eol --check from a tr-TR session prints what it prints elsewhere' ('0|' + $want + '|') ([string]$p.Code + '|' + $p.Out + '|' + $p.Err)
        $p = Invoke-Child $hostExe @('-NoProfile', '-Command', ('[Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]::GetCultureInfo(''tr-TR''); & ''' + $toolPs + ''' FROBNICATE; exit $LASTEXITCODE')) $E $null
        Same '...and a usage error there exits 2' 2 $p.Code
    }
} finally {
    foreach ($n in $savedEnv.Keys) {
        if ($null -eq $savedEnv[$n]) { [Environment]::SetEnvironmentVariable($n, [NullString]::Value) }
        else { [Environment]::SetEnvironmentVariable($n, [string]$savedEnv[$n]) }
    }
    try { [IO.Directory]::Delete($work, $true) } catch { Write-Host "  note: could not remove ${work}: $($_.Exception.Message)" }
}

Write-Host ''
Write-Host "test_wiki_common.ps1: $($script:pass) passed, $($script:fail) failed"
if ($script:fail -gt 0) { exit 1 }
exit 0
