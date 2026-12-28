# tests/test_update_merge.ps1 - scripts/update.ps1, the PowerShell entry point of scripts/update.sh (R1-06).
#
# update.ps1 maps its parameters to update.sh's options and runs the update.sh beside it through
# Git Bash, so the plan, the record and every line printed are update.sh's (tests/test_update_merge.sh
# pins those). This suite pins the wrapper:
#   t01  every parameter's option, in update.sh's order whatever order they come in (a stub
#        update.sh writes its argv); -Source is -SourceDir; -Without joins a list; a switch set to
#        false passes nothing; a relative -SourceDir is resolved from the current location, and
#        update.sh starts in the install root; also from a path with [ ] and from a directory named
#        con, where Windows PowerShell 5.1 can start in its own program directory (run there, and run
#        as 5.1 starts there, through a shim started with -File); on Windows a con run may instead
#        stop with exit 1, naming the directory, before update.sh runs; a relative -SourceDir keeps
#        the [ ] of the location; a release clone under [ ] that matches another clone: the copy
#        of update.ps1 that 5.1 runs there stops with exit 1, naming both, before any update.sh
#        runs (simulated on every host, under pwsh 7 with that copy's edition test taken out, and
#        the plain start under 5.1)
#   t02  update.sh's exit code comes back unchanged, 0 to 6; its stdout and stderr stay apart
#   t03  values reach update.sh intact: paths with spaces, quotes, [1], non-ASCII and non-BMP
#        letters and U+FF02; *, {a,b}, ~, @file and a URL with ?, &, %, !, $ and a backtick
#   t04  stdin reaches update.sh: redirected, it is no terminal and its bytes arrive; on a pty
#        (Unix, python3) it is a terminal
#   t05  refused before anything runs: an empty value, an unknown parameter, no update.sh beside
#        the script, an update.sh that predates v0.20.0, CRLF line ends in update.sh or its
#        library, no Git Bash (a PATH without it; on Windows also a git whose --exec-path fails or
#        names a layout without bash); nothing is written. A leading ./ of a path is dropped.
#        Windows: a path goes over with /, another value with a backslash is refused, and Git
#        Bash's usr/bin/bash.exe runs with its tools on PATH; elsewhere a backslash is kept
#   t06  the real update.sh on scratch consumers: -Plan writes the plan.tsv a direct bash run writes
#        on an identical fixture (its # source and # fingerprint lines aside), and the commands it
#        prints are update.ps1's; -PlanCheck and -ApplyPlan pass, and the consumer's own
#        update.ps1 then runs -VerifyApplied and -Status; with stdin redirected and no mode, only
#        the plan is written and the exit is 2
#   t07  the floor marker: update.ps1 holds update.sh's UPDATER_MARK_PS1 and v0.19.0's does not
#        (the tag must be here); a release that ships it gets a floor row, this one an add row
#   t08  update.ps1 is ASCII-only without a BOM; on Windows every argument goes in double quotes
# Runs under Windows PowerShell 5.1 and pwsh 7, and under the tr-TR culture. Only t01 names a
# fixture directory con: Windows reserves that device name, and Windows PowerShell may not start
# in such a directory or enter it.
#
# Run:  pwsh -NoProfile -File tests/test_update_merge.ps1   (or: powershell -NoProfile -File ...)
# Exit 0 = all assertions passed, 1 = a failure (printed above). Keep this file ASCII-only.

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$repoRoot = Split-Path -Parent $PSScriptRoot
$wrapper = Join-Path $repoRoot 'scripts/update.ps1'
$updateSh = Join-Path $repoRoot 'scripts/update.sh'
$fxLib = Join-Path $repoRoot 'tests/lib/upgrade-fixture.sh'
$utf8 = New-Object System.Text.UTF8Encoding $false
try { [Console]::OutputEncoding = $utf8 } catch { }
$ord = [StringComparison]::Ordinal
$onWindows = ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT)
$psHost = [Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
# Every git call here and in the processes started reads no system config, and the updater's
# Qdrant step meets a closed port (as tests/lib/upgrade-fixture.sh's fx_env does).
$env:GIT_CONFIG_NOSYSTEM = '1'; $env:QDRANT_HOST = '127.0.0.1'; $env:QDRANT_PORT = '1'

$script:pass = 0; $script:fail = 0
$script:rc = 0; $script:out = ''; $script:err = ''
function Get-Tail([string]$t) { $l = $t.Split([char]10); $n = [Math]::Max(0, $l.Length - 12); return [string]::Join(' | ', $l[$n..($l.Length - 1)]) }
function Ok([string]$m) { Write-Host "  PASS  $m"; $script:pass++ }
function Bad([string]$m) { Write-Host "  FAIL  $m"; $script:fail++ }
function Same([string]$label, $expected, $got) {
    if ([string]::Equals([string]$expected, [string]$got, $ord)) { Ok $label } else { Bad "$label (expected '$expected', got '$got')" }
}
function Has([string]$label, [string]$text, [string]$want) {
    if ($text.IndexOf($want, $ord) -ge 0) { Ok $label } else { Bad "$label (wanted '$want' in: $(Get-Tail $text))" }
}
function Lacks([string]$label, [string]$text, [string]$want) {
    if ($text.IndexOf($want, $ord) -lt 0) { Ok $label } else { Bad "$label (did not want '$want' in: $(Get-Tail $text))" }
}
function RcIs([string]$label, [int]$want) {
    if ($script:rc -eq $want) { Ok $label } else { Bad "$label (expected exit $want, got $($script:rc): $(Get-Tail ($script:out + "`n" + $script:err)))" }
}

$work = Join-Path ([IO.Path]::GetTempPath()) ('sumela-update-ps-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($work)
$work = ((Resolve-Path -LiteralPath $work).ProviderPath).Replace('\', '/')
if (-not $onWindows) {
    # The physical path, as bash's pwd -P prints it (macOS: /var is a link to /private/var).
    $ErrorActionPreference = 'Continue'
    $phys = [string](& /bin/sh -c 'cd "$1" && pwd -P' sh $work)
    $ErrorActionPreference = 'Stop'
    if ($phys) { $work = $phys.Trim() }
}

function Write-Text([string]$path, [string]$text) {
    # LF and UTF-8 without BOM, whatever line ends this script was checked out with.
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
    [IO.File]::WriteAllText($path, $text.Replace("`r`n", "`n"), $utf8)
}
function Read-Text([string]$path) { if ([IO.File]::Exists($path)) { return [IO.File]::ReadAllText($path, $utf8).Replace("`r", '') }; return $null }
function Remove-Work([string]$dir) {
    # git writes its objects read-only, which Windows will not delete as they are. A link (a
    # junction, a symbolic link) is removed itself and never walked into: what it points at is
    # not the suite's (t05 links Git's own usr/), and .NET's recursive delete fails on a junction.
    if (-not [IO.Directory]::Exists($dir)) { return }
    $todo = New-Object System.Collections.Generic.Stack[string]
    $todo.Push($dir)
    while ($todo.Count -gt 0) {
        $d = $todo.Pop()
        foreach ($f in [IO.Directory]::GetFiles($d)) { [IO.File]::SetAttributes($f, [IO.FileAttributes]::Normal) }
        foreach ($s in [IO.Directory]::GetDirectories($d)) {
            if (([IO.File]::GetAttributes($s) -band [IO.FileAttributes]::ReparsePoint) -eq 0) { $todo.Push($s) }
            elseif ($onWindows) { [IO.Directory]::Delete($s) }
            else { [IO.File]::Delete($s) }
        }
    }
    [IO.Directory]::Delete($dir, $true)
}
function Get-Listing([string]$dir) {
    $all = @([IO.Directory]::GetFileSystemEntries($dir, '*', [IO.SearchOption]::AllDirectories) | ForEach-Object { $_.Replace('\', '/') })
    [Array]::Sort($all, [StringComparer]::Ordinal)
    return [string]::Join("`n", $all)
}
function ConvertTo-ArgString([string[]]$list) {
    # The command line a Windows program's C runtime splits back into $list (Windows PowerShell 5.1
    # has no ProcessStartInfo.ArgumentList).
    $sb = New-Object System.Text.StringBuilder
    foreach ($a in $list) {
        if ($sb.Length -gt 0) { [void]$sb.Append(' ') }
        if ($a.Length -gt 0 -and $a.IndexOfAny([char[]]@(' ', "`t", '"')) -lt 0) { [void]$sb.Append($a); continue }
        [void]$sb.Append('"'); $bs = 0
        foreach ($ch in $a.ToCharArray()) {
            if ($ch -eq [char]92) { $bs++; continue }
            if ($ch -eq [char]34) { [void]$sb.Append([char]92, 2 * $bs + 1); [void]$sb.Append($ch); $bs = 0; continue }
            if ($bs -gt 0) { [void]$sb.Append([char]92, $bs); $bs = 0 }
            [void]$sb.Append($ch)
        }
        if ($bs -gt 0) { [void]$sb.Append([char]92, 2 * $bs) }
        [void]$sb.Append('"')
    }
    return $sb.ToString()
}
function Invoke-Proc {
    # Runs <Exe> from <Dir> with stdin closed (no terminal) and stdout and stderr read apart, as
    # UTF-8; sets $script:rc, $script:out and $script:err (CRs dropped).
    param([string]$Exe, [string[]]$ArgList, [string]$Dir, [hashtable]$Env = @{}, [string]$Stdin = '')
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Exe
    $psi.WorkingDirectory = $Dir
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = $utf8; $psi.StandardErrorEncoding = $utf8
    if ($null -ne $psi.PSObject.Properties['ArgumentList']) { foreach ($a in $ArgList) { $psi.ArgumentList.Add($a) } }
    else { $psi.Arguments = ConvertTo-ArgString $ArgList }
    foreach ($k in $Env.Keys) { $psi.EnvironmentVariables[$k] = [string]$Env[$k] }
    $p = [Diagnostics.Process]::Start($psi)
    if ($Stdin.Length -gt 0) { $in = $utf8.GetBytes($Stdin); $p.StandardInput.BaseStream.Write($in, 0, $in.Length); $p.StandardInput.BaseStream.Flush() }
    $p.StandardInput.Close()
    $o = $p.StandardOutput.ReadToEndAsync(); $e = $p.StandardError.ReadToEndAsync()
    $p.WaitForExit()
    $script:rc = $p.ExitCode
    $script:out = $o.Result.Replace("`r", ''); $script:err = $e.Result.Replace("`r", '')
}
function Invoke-Wrapper {
    param([string]$Dir, [string[]]$WArgs = @(), [string]$Script = $wrapper, [hashtable]$Env = @{}, [string]$Stdin = '')
    Invoke-Proc -Exe $psHost -ArgList (@('-NoProfile', '-NonInteractive', '-File', $Script) + $WArgs) -Dir $Dir -Env $Env -Stdin $Stdin
}
function Find-Bash {
    # The suite's own bash, found as update.ps1 finds it.
    if ($onWindows) {
        $ErrorActionPreference = 'Continue'
        $exec = [string](& git --exec-path)
        foreach ($rel in @('../../../bin/bash.exe', '../../../usr/bin/bash.exe')) {
            $p = [IO.Path]::GetFullPath((Join-Path $exec $rel))
            if ([IO.File]::Exists($p)) { return $p }
        }
        return $null
    }
    $cmd = @(Get-Command bash -CommandType Application -ErrorAction SilentlyContinue)
    if ($cmd.Count -gt 0) { return $cmd[0].Path }
    return $null
}
$script:bash = Find-Bash

# --- The stub release: update.ps1 beside a update.sh that records how it was run -----------------
$stubText = @'
#!/usr/bin/env bash
# A stand-in for a v0.20.0+ update.sh (it names sumela_record_write) that records how it was run.
d="$(cd "$(dirname "$0")" && pwd)"
for a in "$@"; do printf '%s\n' "$a"; done > "$d/argv.txt"
cat ./root.txt > "$d/cwd.txt" 2>/dev/null || echo "not the install root: $(pwd -W 2>/dev/null || pwd -P)" > "$d/cwd.txt"
if [ -t 0 ]; then echo terminal > "$d/stdin.txt"; else echo no-terminal > "$d/stdin.txt"; cat > "$d/stdin-bytes"; fi
echo "stub stdout"
echo "stub stderr" >&2
rc=0; [ -f "$d/rc" ] && rc="$(cat "$d/rc")"
exit "$rc"
'@
function New-StubRelease([string]$dir) {
    Write-Text "$dir/scripts/update.sh" $stubText
    [IO.File]::Copy($wrapper, "$dir/scripts/update.ps1", $true)
}
function New-StubConsumer([string]$dir) {
    [void][IO.Directory]::CreateDirectory("$dir/.sumela/skills")
    Write-Text "$dir/root.txt" "install root`n"
}
function Get-Stub([string]$rel, [string]$name) { return ([string](Read-Text "$rel/scripts/$name")).TrimEnd([char]10) }
function Get-Argv([string]$rel) { return Get-Stub $rel 'argv.txt' }
function NotRun([string]$label, [string]$rel) {
    if ([IO.File]::Exists("$rel/scripts/argv.txt")) { Bad "$label (it ran with: $(Get-Argv $rel))" } else { Ok $label }
}
function Clear-Stub([string]$rel) { foreach ($n in @('argv.txt', 'cwd.txt', 'stdin.txt', 'stdin-bytes', 'rc')) { $p = "$rel/scripts/$n"; if ([IO.File]::Exists($p)) { [IO.File]::Delete($p) } } }
function Join-Lines([string[]]$l) { return [string]::Join("`n", $l) }

function t01_parameter_map {
    $rel = "$work/t01/rel"; $con = "$work/t01/consumer"
    New-StubRelease $rel; New-StubConsumer $con
    $stub = "$rel/scripts/update.ps1"
    $given = @('-AllowUntaggedSource', '-From', 'abc123', '-Stage', '-Take', 'merged', '-Status', '-Yes', '-RollbackTo', '0.19.0',
        '-ConfirmPath', '.sumela/skills/a/SKILL.md', '-PlanCheck', '-Without', 'schema,readd', '-UndoPlan', '-VerifyApplied',
        '-RecoverForks', '-Resolve', '.sumela/skills/a/SKILL.md', '-ApplyPlan', '-Plan', '-Force', '-DryRun', '-AllowDirtySource',
        '-RepoUrl', 'https://example.com/up.git', '-SourceDir', $rel)
    Invoke-Wrapper -Dir $con -Script $stub -WArgs $given
    RcIs 't01: every parameter: exit 0' 0
    Same 't01: every option, in update.sh''s order' (Join-Lines @('--source', $rel, '--repo', 'https://example.com/up.git', '--dry-run',
        '--yes', '--force', '--plan', '--plan-check', '--apply-plan', '--without', 'schema,readd', '--resolve', '.sumela/skills/a/SKILL.md',
        '--take', 'merged', '--confirm-path', '.sumela/skills/a/SKILL.md', '--status', '--undo-plan', '--rollback-to', '0.19.0',
        '--verify-applied', '--stage', '--recover-forks', '--from', 'abc123', '--allow-dirty-source', '--allow-untagged-source')) (Get-Argv $rel)
    Same 't01: update.sh runs in the install root' 'install root' (Get-Stub $rel 'cwd.txt')

    Clear-Stub $rel
    Invoke-Wrapper -Dir $con -Script $stub -WArgs @('-Help')
    RcIs 't01: -Help: exit 0' 0
    Same 't01: ... is --help' '--help' (Get-Argv $rel)

    Clear-Stub $rel
    Invoke-Wrapper -Dir $con -Script $stub
    RcIs 't01: no parameter: exit 0' 0
    Same 't01: ... and no option' '' (Get-Argv $rel)

    Clear-Stub $rel
    Invoke-Wrapper -Dir $con -Script $stub -WArgs @('-Source', $rel, '-Plan')
    Same 't01: -Source is -SourceDir' (Join-Lines @('--source', $rel, '--plan')) (Get-Argv $rel)

    Clear-Stub $rel
    Invoke-Wrapper -Dir "$con/.sumela/skills" -Script $stub -WArgs @('-SourceDir', '../../../rel', '-PlanCheck')
    Same 't01: a relative -SourceDir is resolved from the current location' (Join-Lines @('--source', $rel, '--plan-check')) (Get-Argv $rel)
    Same 't01: ... and update.sh still starts in the install root' 'install root' (Get-Stub $rel 'cwd.txt')

    Clear-Stub $rel
    $cmd = "& '" + $stub.Replace("'", "''") + "' -Without schema,readd -Plan:`$false -Status; exit `$LASTEXITCODE"
    Invoke-Proc -Exe $psHost -ArgList @('-NoProfile', '-NonInteractive', '-Command', $cmd) -Dir $con
    RcIs 't01: called from PowerShell: exit 0' 0
    Same 't01: -Without joins its list; -Plan:$false passes nothing' (Join-Lines @('--without', 'schema,readd', '--status')) (Get-Argv $rel)

    # Where Windows PowerShell 5.1 does not start in the directory it was started in, update.ps1
    # goes back there. A consumer whose path holds [ ] (5.1 starts in its own program directory)
    # and one named con, a device name (5.1 can start there too): under 5.1 the first run of each
    # is that case; the second starts as 5.1 does, on every host, through a shim started with -File
    # (so the command line names update.ps1) that moves to the program directory and runs it.
    # Only for con, and only on Windows, may a run instead find that no process starts there, or
    # stop with exit 1 because the host cannot enter it, naming it, before update.sh runs: that is
    # safe too.
    $shim = "$work/start-elsewhere.ps1"
    Write-Text $shim "param([string]`$Script, [string]`$Location)`nSet-Location -LiteralPath `$Location`n& `$Script @args`nexit `$LASTEXITCODE`n"
    $hostDir = [IO.Path]::GetDirectoryName($psHost)
    foreach ($case in @(@('a path with [ ]', "$work/t01/c[1]/consumer", '../../rel'), @('a consumer named con', "$work/t01/con", '../rel'))) {
        $what = $case[0]; $dir = $case[1]
        $mayRefuse = $onWindows -and $dir.EndsWith('/con', $ord)
        try { New-StubConsumer $dir }
        catch { if ($mayRefuse) { Write-Host "  SKIP  t01: ${what}: this Windows cannot make one ($($_.Exception.Message))"; continue }; throw }
        foreach ($how in @('started in', 'run from where Windows PowerShell 5.1 starts in')) {
            Clear-Stub $rel
            $label = "t01: $how $what"
            $argList = @('-NoProfile', '-NonInteractive', '-File', $stub, '-SourceDir', $case[2], '-Status')
            if ($how -ne 'started in') { $label += ' (its program directory)'; $argList = @('-NoProfile', '-NonInteractive', '-File', $shim, $stub, $hostDir, '-SourceDir', $case[2], '-Status') }
            try { Invoke-Proc -Exe $psHost -ArgList $argList -Dir $dir }
            catch { if ($mayRefuse) { Write-Host "  SKIP  ${label}: no process starts there on this Windows ($($_.Exception.Message))"; continue }; throw }
            if ($mayRefuse -and ($script:err.IndexOf('update.ps1: cannot go back to ', $ord) -ge 0)) {
                Has "${label}: this Windows cannot enter it, and update.ps1 stops, naming it" $script:err.Replace('\', '/') '/t01/con, the directory it was started in: '
                RcIs 't01: ... exit 1' 1
                NotRun 't01: ... before update.sh runs' $rel
                continue
            }
            RcIs "${label}: exit 0" 0
            Same 't01: ... a relative -SourceDir is resolved from the consumer' (Join-Lines @('--source', $rel, '--status')) (Get-Argv $rel)
            Same 't01: ... and update.sh starts in its install root' 'install root' (Get-Stub $rel 'cwd.txt')
        }
    }

    # A relative -SourceDir that keeps the [ ] of the location (../rel2 from c[1]/consumer; the
    # ../../rel above leaves it): update.ps1 joins it to the location before PowerShell resolves
    # it. This case guards the result; it does not show the join is needed: it passes without the
    # join on macOS, and whether Windows PowerShell 5.1 would fail without it is not known.
    Clear-Stub $rel
    Invoke-Wrapper -Dir "$work/t01/c[1]/consumer" -Script $stub -WArgs @('-SourceDir', '../rel2', '-Status')
    RcIs 't01: a relative -SourceDir under a path with [ ]: exit 0' 0
    Same 't01: ... it keeps the [ ] of the consumer''s path' (Join-Lines @('--source', "$work/t01/c[1]/rel2", '--status')) (Get-Argv $rel)

    # A release clone whose path holds [ ] that matches one other clone: Windows PowerShell 5.1
    # likely runs the other clone's update.ps1 instead (the Windows CI log fits this for status.ps1,
    # whose start guard is the same: its starts read the sibling install), and that copy stops with
    # exit 1, naming both, before any update.sh runs. pwsh 7 runs the named file, so the stop acts
    # under Windows PowerShell only. The pick shim runs the file 5.1 picks, on every host: it reads
    # the directory part as a wildcard pattern and, when that matches one directory, runs the file
    # of that name there. Under pwsh 7 the edition test is taken out of the other clone's copy, so
    # that copy stops as it does under 5.1.
    $pick = "$work/start-as-51-runs.ps1"
    Write-Text $pick ("param([string]`$Script)`n`$Script = [IO.Path]::GetFullPath([IO.Path]::Combine([Environment]::CurrentDirectory, `$Script))`n" +
        "`$dirs = @(Get-Item -Path ([IO.Path]::GetDirectoryName(`$Script)) -ErrorAction SilentlyContinue)`n" +
        "if (`$dirs.Count -eq 1) { `$Script = [IO.Path]::Combine(`$dirs[0].FullName, [IO.Path]::GetFileName(`$Script)) }`n& `$Script @args`nexit `$LASTEXITCODE`n")
    $relA = "$work/t01/r[12]"; $relB = "$work/t01/r1"
    New-StubRelease $relA; New-StubRelease $relB
    $core = [string]::Equals([string]$PSVersionTable.PSEdition, 'Core', $ord)
    if ($core) {
        $stopLine = 'if (($null -ne $sumelaNamed) -and -not [string]::Equals([string]$PSVersionTable.PSEdition, ''Core'', [StringComparison]::Ordinal)) {'
        $t = [IO.File]::ReadAllText("$relB/scripts/update.ps1")
        Same 't01: update.ps1 holds the guard''s stop line once' 1 ($t.Split(@($stopLine), [StringSplitOptions]::None).Count - 1)
        Write-Text "$relB/scripts/update.ps1" $t.Replace($stopLine, 'if ($null -ne $sumelaNamed) {')
    }
    foreach ($how in @('started', 'run as Windows PowerShell 5.1 runs it')) {
        Clear-Stub $relA; Clear-Stub $relB
        $label = "t01: a release clone under [ ] that matches another clone, $how"
        $argList = @('-NoProfile', '-NonInteractive', '-File', "$relA/scripts/update.ps1", '-Status')
        if ($how -ne 'started') { $argList = @('-NoProfile', '-NonInteractive', '-File', $pick, "$relA/scripts/update.ps1", '-Status') }
        Invoke-Proc -Exe $psHost -ArgList $argList -Dir $con
        if (($how -ne 'started') -or -not $core) {
            RcIs "${label}: the other clone's update.ps1 stops: exit 1" 1
            Has 't01: ... naming the update.ps1 the command line names' $script:err.Replace('\', '/') '/t01/r[12]/scripts/update.ps1, but this is '
            Has 't01: ... and itself' $script:err.Replace('\', '/') '/t01/r1/scripts/update.ps1: Windows PowerShell reads the [ ] in that path as a wildcard and can run another file that matches it.'
            NotRun 't01: ... before the named clone''s update.sh runs' $relA
            NotRun 't01: ... and before its own runs' $relB
        } else {
            RcIs "${label}: exit 0" 0
            Same 't01: ... the named clone''s update.sh runs' '--status' (Get-Argv $relA)
            NotRun 't01: ... and never the other clone''s' $relB
        }
    }
}

function t02_exit_codes {
    $rel = "$work/t02/rel"; $con = "$work/t02/consumer"
    New-StubRelease $rel; New-StubConsumer $con
    foreach ($code in 0..6) {
        Write-Text "$rel/scripts/rc" ([string]$code)
        Invoke-Wrapper -Dir $con -Script "$rel/scripts/update.ps1" -WArgs @('-Status')
        RcIs "t02: update.sh's exit $code comes back" $code
    }
    Has 't02: its stdout reaches stdout' $script:out 'stub stdout'
    Lacks 't02: ... and only that' $script:out 'stub stderr'
    Has 't02: its stderr reaches stderr' $script:err 'stub stderr'
}

function t03_special_values {
    $e = [string][char]0x00E9; $smile = [char]::ConvertFromUtf32(0x1F600); $fq = [string][char]0xFF02
    $rel = "$work/t03/rel O'Neil $e"; $con = "$work/t03/con s'x $e"
    New-StubRelease $rel; New-StubConsumer $con
    Write-Text "$con/argv.txt" "a file @argv.txt would expand to`n"   # an unquoted @file argument is read from the file
    $src = "$work/t03/src [1] $e$smile"
    $p = ".sumela/skills/a b [1]/O'Neil $e$smile$fq.md"
    $url = 'https://h/a?b=1&c=%PATH%!x!$HOME`y'
    Invoke-Wrapper -Dir $con -Script "$rel/scripts/update.ps1" -WArgs @('-SourceDir', $src, '-RepoUrl', $url, '-Without', '~',
        '-Resolve', $p, '-Take', '*', '-ConfirmPath', $p, '-RollbackTo', '{a,b}', '-From', '@argv.txt')
    RcIs 't03: a release path with a space, a quote and a non-ASCII letter runs' 0
    Same 't03: ... and every value arrives byte for byte (no glob, brace, tilde or @file expansion)' (Join-Lines @('--source', $src,
        '--repo', $url, '--without', '~', '--resolve', $p, '--take', '*', '--confirm-path', $p, '--rollback-to', '{a,b}', '--from', '@argv.txt')) (Get-Argv $rel)
    Same 't03: ... from the install root' 'install root' (Get-Stub $rel 'cwd.txt')
}

function t04_stdin_reaches_update_sh {
    $rel = "$work/t04/rel"; $con = "$work/t04/consumer"
    New-StubRelease $rel; New-StubConsumer $con
    Invoke-Wrapper -Dir $con -Script "$rel/scripts/update.ps1" -Stdin "an answer $([char]0x00E9)`nand a second line`n"
    Same 't04: with stdin redirected, update.sh sees no terminal' 'no-terminal' (Get-Stub $rel 'stdin.txt')
    Same 't04: ... and reads what was sent, byte for byte' "an answer $([char]0x00E9)`nand a second line" (Get-Stub $rel 'stdin-bytes')
    $py = @(Get-Command python3 -CommandType Application -ErrorAction SilentlyContinue)
    if ($onWindows -or $py.Count -eq 0) { Write-Host '  SKIP  t04: the pty case needs python3 and a Unix pty'; return }
    Clear-Stub $rel
    Invoke-Proc -Exe $py[0].Path -ArgList @('-I', "$repoRoot/tests/lib/pty_run.py", '--timeout', '60', '--cwd', $con, '--',
        $psHost, '-NoProfile', '-NonInteractive', '-File', "$rel/scripts/update.ps1") -Dir $con
    RcIs 't04: (setup) the run on a pty exits 0' 0
    Same 't04: on a terminal, update.sh sees the terminal' 'terminal' (Get-Stub $rel 'stdin.txt')
}

function t05_refusals {
    $rel = "$work/t05/rel"; $con = "$work/t05/consumer"
    New-StubRelease $rel; New-StubConsumer $con
    $stub = "$rel/scripts/update.ps1"
    $before = Get-Listing $con

    Invoke-Wrapper -Dir $con -Script $stub -WArgs @('-Resolve', '', '-Take', 'merged')
    RcIs 't05: an empty value: exit 1' 1
    Has 't05: ... named' $script:err 'update.ps1: -Resolve needs a value'
    NotRun 't05: ... and update.sh never ran' $rel

    Clear-Stub $rel
    Invoke-Wrapper -Dir $con -Script $stub -WArgs @('-Bogus')
    if ($script:rc -ne 0) { Ok 't05: an unknown parameter is refused' } else { Bad 't05: an unknown parameter is refused (exit 0)' }
    NotRun 't05: ... and update.sh never ran' $rel

    $lonely = "$work/t05/lonely"
    [void][IO.Directory]::CreateDirectory("$lonely/scripts")
    [IO.File]::Copy($wrapper, "$lonely/scripts/update.ps1", $true)
    Invoke-Wrapper -Dir $con -Script "$lonely/scripts/update.ps1" -WArgs @('-Plan')
    RcIs 't05: no update.sh beside the script: exit 1' 1
    Has 't05: ... named' $script:err 'update.sh is missing: update.ps1 runs the update.sh beside it'

    $old = "$work/t05/old"
    New-StubRelease $old; Write-Text "$old/scripts/update.sh" "#!/usr/bin/env bash`necho 'an updater from before v0.20.0'`n"
    Invoke-Wrapper -Dir $con -Script "$old/scripts/update.ps1" -WArgs @('-Plan')
    RcIs 't05: an update.sh beside it that predates v0.20.0: exit 1' 1
    Has 't05: ... named, with the release clone''s command' $script:err 'predates v0.20.0, so update.ps1 cannot run it; nothing was run. Run the release''s own updater: powershell -NoProfile -File <release clone>/scripts/update.ps1'
    NotRun 't05: ... and it never ran' $old

    $crlf = "$work/t05/crlf"
    New-StubRelease $crlf; Write-Text "$crlf/scripts/update.sh" $stubText
    [IO.File]::WriteAllText("$crlf/scripts/update.sh", ([IO.File]::ReadAllText("$crlf/scripts/update.sh", $utf8)).Replace("`n", "`r`n"), $utf8)
    Invoke-Wrapper -Dir $con -Script "$crlf/scripts/update.ps1" -WArgs @('-Plan')
    RcIs 't05: an update.sh with CRLF line ends: exit 1' 1
    Has 't05: ... named, with the remedy' $script:err "has CRLF line ends (checked out with core.autocrlf=true, before developer step 0.20.0-03?); nothing was run: update.ps1 runs update.sh and its library only in their LF form, the one every bash runs."
    Has 't05: ... the remedy: the LF re-checkout, run directly (the shared ledger may already hold 0.20.0-03)' $script:err 'Check the framework''s scripts out again with LF line ends, in every worktree: powershell -NoProfile -File scripts/lib/sumela-eol.ps1 -Recheckout -AllWorktrees (it needs the LF pins that migration step 0.20.0-02 adds to .gitattributes).'
    Has 't05: ... or the release clone''s updater' $script:err 'Or run a release clone''s update.ps1 with -SourceDir <release clone> instead.'
    NotRun 't05: ... and it never ran' $crlf
    New-StubRelease $crlf; [void][IO.Directory]::CreateDirectory("$crlf/scripts/lib")
    [IO.File]::WriteAllText("$crlf/scripts/lib/sumela-provenance.sh", "# a library`r`nx=1`r`n", $utf8)
    Invoke-Wrapper -Dir $con -Script "$crlf/scripts/update.ps1" -WArgs @('-Plan')
    RcIs 't05: a library with CRLF line ends: exit 1' 1
    Has 't05: ... named' $script:err 'sumela-provenance.sh has CRLF line ends'
    NotRun 't05: ... and update.sh never ran' $crlf

    Clear-Stub $rel
    Invoke-Wrapper -Dir $con -Script $stub -WArgs @('-Resolve', './.sumela/skills/a/SKILL.md', '-Take', 'local')
    Same 't05: a leading ./ of a path is dropped' (Join-Lines @('--resolve', '.sumela/skills/a/SKILL.md', '--take', 'local')) (Get-Argv $rel)

    $noBash = "$work/t05/empty-path"
    [void][IO.Directory]::CreateDirectory($noBash)
    Clear-Stub $rel
    Invoke-Wrapper -Dir $con -Script $stub -WArgs @('-Plan') -Env @{ PATH = $noBash }
    RcIs 't05: no Git Bash: exit 1' 1
    if ($onWindows) { Has 't05: ... the error names Git for Windows' $script:err 'Install Git for Windows' }
    else { Has 't05: ... the error says bash was not found' $script:err 'bash was not found (bash is not on PATH)' }
    Has 't05: ... and that nothing ran' $script:err 'Nothing was run.'
    NotRun 't05: ... and update.sh never ran' $rel
    Same 't05: nothing was written in the project by any refusal' $before (Get-Listing $con)

    if ($onWindows) {
        Invoke-Wrapper -Dir $con -Script $stub -WArgs @('-Resolve', '.\.sumela\skills\a\SKILL.md', '-Take', 'local')
        Same 't05: a Windows path goes over with /, tab completion''s .\ dropped' (Join-Lines @('--resolve', '.sumela/skills/a/SKILL.md', '--take', 'local')) (Get-Argv $rel)
        Clear-Stub $rel
        Invoke-Wrapper -Dir $con -Script $stub -WArgs @('-RecoverForks', '-From', 'a\b')
        RcIs 't05: a backslash in a value that is no path: exit 1' 1
        Has 't05: ... named' $script:err 'update.ps1: -From cannot hold a double quote or a backslash'
        NotRun 't05: ... and update.sh never ran' $rel
        Test-WindowsGitLayouts $rel $con $stub
    } else {
        Invoke-Wrapper -Dir $con -Script $stub -WArgs @('-Resolve', 'a\b.md', '-Take', 'local')
        Same 't05: outside Windows a backslash is a file name character' (Join-Lines @('--resolve', 'a\b.md', '--take', 'local')) (Get-Argv $rel)
    }
}

function Test-WindowsGitLayouts([string]$rel, [string]$con, [string]$stub) {
    # Windows only: a git on PATH (a .cmd) that names a Git layout through --exec-path.
    $ErrorActionPreference = 'Continue'
    $realExec = ([string](& git --exec-path)).Trim()
    $ErrorActionPreference = 'Stop'
    $realUsr = [IO.Path]::GetFullPath([IO.Path]::Combine($realExec, '../../../usr'))
    $fbin = "$work/t05/fakebin"; $sys = [Environment]::GetFolderPath('System')
    # A layout with usr/ (a junction to the real one) and no bin/bash.exe: usr/bin/bash.exe runs,
    # with usr/bin on PATH (the stub needs its dirname and cat).
    $fake = "$work/t05/fakegit"; $fakeExec = "$fake/mingw64/libexec/git-core"
    [void][IO.Directory]::CreateDirectory($fakeExec)
    New-Item -ItemType Junction -Path "$fake/usr" -Target $realUsr | Out-Null
    try {
        Write-Text "$fbin/git.cmd" ("@echo " + $fakeExec.Replace('/', '\') + "`r`n")
        Clear-Stub $rel
        Invoke-Wrapper -Dir $con -Script $stub -WArgs @('-Status') -Env @{ PATH = "$($fbin.Replace('/', '\'));$sys" }
        RcIs 't05: Git Bash''s usr/bin/bash.exe runs when bin/bash.exe is missing' 0
        Same 't05: ... with its tools on PATH' '--status' (Get-Argv $rel)
    } finally {
        # The junction only (a non-recursive delete removes the link, never Git's usr/ it points at).
        if ([IO.Directory]::Exists("$fake/usr")) { [IO.Directory]::Delete("$fake/usr") }
    }
    # A layout with neither: named.
    $none = "$work/t05/nogit/mingw64/libexec/git-core"; [void][IO.Directory]::CreateDirectory($none)
    Write-Text "$fbin/git.cmd" ("@echo " + $none.Replace('/', '\') + "`r`n")
    Clear-Stub $rel
    Invoke-Wrapper -Dir $con -Script $stub -WArgs @('-Status') -Env @{ PATH = "$($fbin.Replace('/', '\'));$sys" }
    RcIs 't05: a Git layout without bash: exit 1' 1
    Has 't05: ... the places looked at are named' $script:err 'Git Bash was not found (not at '
    NotRun 't05: ... and update.sh never ran' $rel
    # A git whose --exec-path fails.
    Write-Text "$fbin/git.cmd" "@exit /b 1`r`n"
    Invoke-Wrapper -Dir $con -Script $stub -WArgs @('-Status') -Env @{ PATH = "$($fbin.Replace('/', '\'));$sys" }
    RcIs 't05: a git whose --exec-path fails: exit 1' 1
    Has 't05: ... named' $script:err 'Git Bash was not found (git --exec-path failed)'
    NotRun 't05: ... and update.sh never ran' $rel
}

# --- The real update.sh -------------------------------------------------------------------------
$fixtureText = @'
# <fixture lib> upstream <dir> <repo root> <update.ps1 to ship> | consumer <dir> <upstream> | old-ps1 <repo root> <out>
set -e
. "$1"; cmd="$2"; shift 2
A=.sumela/skills/alpha/SKILL.md B=.sumela/skills/beta/SKILL.md G=.sumela/skills/gamma/SKILL.md
case "$cmd" in
  upstream)
    fx_upstream "$1"; fx_release "$1" 0.19.0
    fx_set_line "$1/$A" 25 "alpha upstream twenty-five"; fx_set_line "$1/$G" 25 "gamma upstream twenty-five"
    mkdir -p "$1/scripts/lib"
    cp "$2/scripts/update.sh" "$1/scripts/update.sh"
    cp "$2/scripts/lib/sumela-provenance.sh" "$1/scripts/lib/sumela-provenance.sh"
    cp "$3" "$1/scripts/update.ps1"
    fx_release "$1" 0.20.0 ;;
  consumer)
    fx_consumer "$1" "$2" v0.19.0
    fx_set_line "$1/$A" 3 "alpha local three"; fx_set_line "$1/$B" 3 "beta local three"
    fx_commit "$1" "forks" ;;
  old-ps1)
    git -C "$1" cat-file -e v0.19.0:scripts/update.ps1 2>/dev/null ||
      { echo "this checkout has no tag v0.19.0 (fetch the tags: git fetch --tags)" >&2; exit 1; }
    git -C "$1" show v0.19.0:scripts/update.ps1 > "$2" ;;
esac
'@
function Invoke-Fixture([string]$label, [string[]]$fxArgs) {
    Invoke-Proc -Exe $script:bash -ArgList (@("$work/fixture.sh", $fxLib.Replace('\', '/')) + $fxArgs) -Dir $work
    if ($script:rc -ne 0) { Bad "(setup) $label (exit $($script:rc): $(Get-Tail ($script:out + "`n" + $script:err)))"; return $false }
    return $true
}
function Get-PlanText([string]$c) {
    $t = Read-Text "$c/.sumela/.upgrade/plan.tsv"
    if ($null -eq $t) { return '(no plan.tsv)' }
    $keep = @($t.Split([char]10) | Where-Object { -not ($_.StartsWith('# source ', $ord) -or $_.StartsWith('# fingerprint ', $ord)) })
    return [string]::Join("`n", $keep)
}
function Get-Row([string]$c, [string]$path) {
    $t = Read-Text "$c/.sumela/.upgrade/plan.tsv"
    if ($null -eq $t) { return '' }
    foreach ($l in $t.Split([char]10)) { $f = $l.Split([char]9); if ($f.Length -gt 1 -and [string]::Equals($f[1], $path, $ord)) { return $f[0] } }
    return ''
}
function Get-Summary([string]$text) {
    # The output, the command after "Apply it:" cut: it differs by design between update.ps1 and bash
    # (t06 checks each), and names the consumer in Git Bash's spelling.
    $l = $text.Split([char]10)
    for ($i = 0; $i -lt $l.Length; $i++) { $k = $l[$i].IndexOf('Apply it: ', $ord); if ($k -ge 0) { $l[$i] = $l[$i].Substring(0, $k + 10) + '<command>' } }
    return [string]::Join("`n", $l)
}
function Get-Status([string]$c) {
    $ErrorActionPreference = 'Continue'
    $o = @(& git -C $c status --porcelain --untracked-files=all 2>$null)
    return [string]::Join("`n", [string[]]$o)
}

function t06_real_update_sh {
    $d = "$work/t06"; $up = "$d/up"; $fup = "$d/floor-up"; $old = "$d/update.ps1.v019"
    [void][IO.Directory]::CreateDirectory($d)
    $repo = $repoRoot.Replace('\', '/')
    if (-not (Invoke-Fixture 'v0.19.0''s update.ps1' @('old-ps1', $repo, $old))) { return }
    $script:oldPs1 = $old   # t07 reads it, whatever fails below
    if (-not (Invoke-Fixture 'the upstream' @('upstream', $up, $repo, $wrapper.Replace('\', '/')))) { return }
    if (-not (Invoke-Fixture 'the upstream with an old update.ps1' @('upstream', $fup, $repo, $old))) { return }
    foreach ($c in @('c1', 'c2', 'c3')) { if (-not (Invoke-Fixture "consumer $c" @('consumer', "$d/$c", $up))) { return } }
    if (-not (Invoke-Fixture 'consumer c4' @('consumer', "$d/c4", $fup))) { return }

    Invoke-Wrapper -Dir "$d/c1" -WArgs @('-SourceDir', $up, '-Plan')
    RcIs 't06: -Plan through update.ps1: exit 0' 0
    $o1 = Get-Summary $script:out
    Has 't06: ... update.sh''s summary reaches the caller as UTF-8' $o1 ('=== SumelaOS core update plan: 0.19.0 ' + [char]0x2192 + ' 0.20.0 ===')
    $psName = 'pwsh'; if ($onWindows) { $psName = 'powershell' }
    Has 't06: ... its command to apply the plan is update.ps1''s, in one script block' $script:out "Apply it: & { Set-Location -LiteralPath '"
    Has 't06: ... naming this update.ps1 and the source, quoted for PowerShell' $script:out ("' -ErrorAction Stop; " + $psName + " -NoProfile -File '" +
        $repo + "/scripts/update.ps1' -SourceDir '" + $up + "' -ApplyPlan }")
    $applyLine = @($script:out.Split([char]10) | Where-Object { $_.IndexOf('Apply it: ', $ord) -ge 0 })
    $perr = $null
    if ($applyLine.Count -gt 0) {
        $applyCmd = $applyLine[0].Substring($applyLine[0].IndexOf('Apply it: ', $ord) + 10)
        [void][Management.Automation.Language.Parser]::ParseInput($applyCmd, [ref]$null, [ref]$perr)
    }
    if ($applyLine.Count -gt 0 -and @($perr).Count -eq 0) { Ok 't06: ... and this PowerShell parses it' } else { Bad "t06: ... and this PowerShell parses it ($(@($perr) -join '; '))" }
    Lacks 't06: ... and no bash form' $script:out '&& bash'
    Invoke-Proc -Exe $script:bash -ArgList @($updateSh.Replace('\', '/'), '--source', $up, '--plan') -Dir "$d/c2"
    RcIs 't06: (setup) the direct bash --plan: exit 0' 0
    Has 't06: a direct bash run prints the bash form' $script:out 'scripts/update.sh --source '
    Has 't06: ... from the install root' $script:out ' && bash '
    Same 't06: ... and it is the direct bash run''s output (the command it ends with aside)' (Get-Summary $script:out) $o1
    $p1 = Get-PlanText "$d/c1"; $p2 = Get-PlanText "$d/c2"
    if ($p1.IndexOf("`t", $ord) -lt 0) { Bad "t06: (setup) the plan has rows (got: $(Get-Tail $p1))" }
    Same 't06: plan.tsv is the one a direct bash run writes' $p2 $p1
    Same 't06: the release''s update.ps1 is installed (add)' 'add' (Get-Row "$d/c1" 'scripts/update.ps1')

    Invoke-Wrapper -Dir "$d/c1" -WArgs @('-SourceDir', $up, '-PlanCheck')
    RcIs 't06: -PlanCheck: exit 0' 0
    Has 't06: ... plan ok' $script:out 'plan ok: '
    Invoke-Wrapper -Dir "$d/c1" -WArgs @('-SourceDir', $up, '-ApplyPlan')
    RcIs 't06: -ApplyPlan: exit 0' 0
    Same 't06: ... VERSION is stamped' '0.20.0' ([string](Read-Text "$d/c1/.sumela/VERSION")).Trim()
    Same 't06: ... the fork kept its line' 'alpha local three' ((Read-Text "$d/c1/.sumela/skills/alpha/SKILL.md").Split([char]10)[2])
    Invoke-Wrapper -Dir "$d/c1" -Script "$d/c1/scripts/update.ps1" -WArgs @('-VerifyApplied')
    RcIs 't06: the consumer''s own update.ps1 -VerifyApplied: exit 0' 0
    Has 't06: ... verified' $script:out 'verified: upgrade complete 0.20.0;'
    Invoke-Wrapper -Dir "$d/c1/.sumela/skills" -Script "$d/c1/scripts/update.ps1" -WArgs @('-Status')
    RcIs 't06: ... -Status from a subdirectory: exit 0' 0
    Has 't06: ... upgrade complete' $script:out 'upgrade complete 0.20.0'

    Invoke-Wrapper -Dir "$d/c3" -WArgs @('-SourceDir', $up)
    RcIs 't06: stdin redirected, no mode: exit 2' 2
    Has 't06: ... update.sh says there is no terminal' $script:out 'No terminal: review the plan, then run --apply-plan'
    Same 't06: ... the plan is written' 'merge' (Get-Row "$d/c3" '.sumela/skills/alpha/SKILL.md')
    Same 't06: ... and nothing else (git status is empty)' '' (Get-Status "$d/c3")
    Same 't06: ... VERSION is unchanged' '0.19.0' ([string](Read-Text "$d/c3/.sumela/VERSION")).Trim()

    # t07's end-to-end half: the floor.
    Invoke-Wrapper -Dir "$d/c4" -WArgs @('-SourceDir', $fup, '-Plan')
    RcIs 't07: -Plan of a release with a v0.19-shaped update.ps1: exit 0' 0
    Same 't07: ... its update.ps1 is a floor row' 'floor' (Get-Row "$d/c4" 'scripts/update.ps1')
}

function t07_floor_marker {
    $m = [regex]::Match([IO.File]::ReadAllText($updateSh, $utf8), '(?m)^UPDATER_MARK_PS1="([^"]+)"')
    if (-not $m.Success) { Bad 't07: update.sh defines UPDATER_MARK_PS1'; return }
    $mark = $m.Groups[1].Value
    Has 't07: update.ps1 holds update.sh''s UPDATER_MARK_PS1, so a release installs it' ([IO.File]::ReadAllText($wrapper, $utf8)) $mark
    if ($script:oldPs1 -and [IO.File]::Exists($script:oldPs1)) {
        Lacks 't07: v0.19.0''s update.ps1 does not, so it is floored' ([IO.File]::ReadAllText($script:oldPs1, $utf8)) $mark
    } else { Bad 't07: (setup) no v0.19-shaped update.ps1 to check' }
}

function t08_ascii_and_quoting {
    $b = [IO.File]::ReadAllBytes($wrapper)
    $bad = -1
    for ($i = 0; $i -lt $b.Length; $i++) { if ($b[$i] -gt 127) { $bad = $i; break } }
    Same 't08: update.ps1 is ASCII-only (no BOM either)' -1 $bad
    $ast = [Management.Automation.Language.Parser]::ParseFile($wrapper, [ref]$null, [ref]$null)
    $def = $ast.Find({ param($n) ($n -is [Management.Automation.Language.FunctionDefinitionAst]) -and ($n.Name -ceq 'ConvertTo-CommandLine') }, $true)
    if ($null -eq $def) { Bad 't08: update.ps1 defines ConvertTo-CommandLine'; return }
    . ([ScriptBlock]::Create($def.Extent.Text))
    Same 't08: on Windows every argument goes in double quotes' "`"C:/a b/update.sh`" `"O'Neil`" `"--plan`"" (ConvertTo-CommandLine @('C:/a b/update.sh', "O'Neil", '--plan'))
}

$cases = @('t01_parameter_map', 't02_exit_codes', 't03_special_values', 't04_stdin_reaches_update_sh', 't05_refusals',
    't06_real_update_sh', 't07_floor_marker', 't08_ascii_and_quoting')
$script:oldPs1 = $null
try {
    if (-not $script:bash) { Bad 'no bash: the suite needs Git Bash (Windows) or bash on PATH' }
    else {
        Write-Text "$work/fixture.sh" $fixtureText
        foreach ($t in $cases) {
            Write-Host $t
            try { & $t } catch { Bad "$t threw: $($_.Exception.Message) ($($_.InvocationInfo.PositionMessage))" }
        }
    }
} finally {
    try { Remove-Work $work } catch { Write-Host "  (could not remove $work`: $($_.Exception.Message))" }
}
Write-Host ''
Write-Host "update.ps1: $($script:pass) passed, $($script:fail) failed"
if ($script:fail -gt 0) { exit 1 }
exit 0
