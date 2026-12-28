<#
.SYNOPSIS
    Refresh the SumelaOS framework CORE in an adopting project, from PowerShell: runs the
    scripts/update.sh beside this file through Git Bash (v0.20.0+).

.DESCRIPTION
    There is one updater, scripts/update.sh, and its header is the contract: the CORE and
    OVERLAY lists, how each file is decided, agent mode (the plan, its artifacts, the stamp
    rule) and the exit codes. This script passes its parameters on as update.sh's options, in
    this order, runs that file with Git Bash and exits with its exit code. Every file written,
    every line printed and every decision taken is update.sh's; the commands it prints to run
    next are in this script's form.

      -SourceDir <dir> (or -Source)  --source <dir>   (relative to the current location)
      -RepoUrl <url>                 --repo <url>
      -DryRun                        --dry-run
      -Yes                           --yes
      -Force                         --force
      -Plan                          --plan
      -PlanCheck                     --plan-check
      -ApplyPlan                     --apply-plan
      -Without <a,b>                 --without <a,b>
      -Resolve <path>                --resolve <path>   (a leading ./ is dropped)
      -Take <choice>                 --take <choice>
      -ConfirmPath <path>            --confirm-path <path>   (a leading ./ is dropped)
      -Status                        --status
      -UndoPlan                      --undo-plan
      -RollbackTo <X.Y.Z>            --rollback-to <X.Y.Z>
      -VerifyApplied                 --verify-applied
      -Stage                         --stage
      -RecoverForks                  --recover-forks
      -From <commit>                 --from <commit>
      -Help                          --help            (update.sh's usage; nothing else runs)
      -AllowDirtySource              --allow-dirty-source      (maintainer tests only)
      -AllowUntaggedSource           --allow-untagged-source   (maintainer tests only)

    update.sh starts in the install root (the nearest directory at or above the current
    location that holds .sumela/) with this process's standard input, output and error. So it
    decides itself whether a terminal answers (without one, a run with no mode, -Yes or -DryRun
    writes only the plan and exits 2), and its output reaches the caller byte for byte, never
    through a PowerShell pipeline. On Windows a path goes over as git for Windows prints it
    (C:/x); no value may hold a double quote, and only a path a backslash.

    Nothing runs (exit 1) when the update.sh beside this file predates v0.20.0, or when it or
    its library has CRLF line ends (a checkout with core.autocrlf=true, before developer step
    0.20.0-03): update.ps1 runs them only in their LF form, the one every bash runs.

    Git Bash: on Windows <git --exec-path>/../../../bin/bash.exe or .../usr/bin/bash.exe, never
    bash from PATH (which may be WSL); elsewhere bash from PATH. Without it nothing runs.

    Usage, from inside the project (when the execution policy blocks scripts, see step 0 of
    scripts/sumela-migrations/README.md):
      powershell -NoProfile -File scripts/update.ps1 -Plan
      powershell -NoProfile -File <release clone>/scripts/update.ps1 -SourceDir <release clone> -Plan
    Use -File: with -Command the exit code becomes 0 or 1 unless the command ends in
    "; exit $LASTEXITCODE". Called inside a PowerShell session, read $LASTEXITCODE.

.NOTES
    Exit: update.sh's (0 to 6, see its header); also 1, with nothing run, when a parameter is
    invalid, Git Bash is missing, or the update.sh beside this file is missing or cannot run.
    Windows PowerShell 5.1 and pwsh 7. Keep this file ASCII-only: Windows PowerShell 5.1 reads a
    script without a BOM as ANSI.
#>
[CmdletBinding(PositionalBinding = $false)]
param(
    [Alias('Source')][string]$SourceDir,
    [string]$RepoUrl,
    [switch]$DryRun,
    [switch]$Yes,
    [switch]$Force,
    [switch]$Plan,
    [switch]$PlanCheck,
    [switch]$ApplyPlan,
    [string[]]$Without,
    [string]$Resolve,
    [string]$Take,
    [string]$ConfirmPath,
    [switch]$Status,
    [switch]$UndoPlan,
    [string]$RollbackTo,
    [switch]$VerifyApplied,
    [switch]$Stage,
    [switch]$RecoverForks,
    [string]$From,
    [switch]$Help,
    [switch]$AllowDirtySource,
    [switch]$AllowUntaggedSource
)

# Windows PowerShell 5.1 does not always start in the directory it is started in. It reads that
# path as a wildcard pattern: with [ or ] in it, 5.1 starts in its own program directory, in
# another directory the pattern matches, or elsewhere. A path whose last part is a device name
# (con, nul, aux, prn, com1, lpt1 and the like) can leave it in its program directory too. The
# process directory still names the right one. When the command line started this script (it
# names the script), go back there, and stop if that fails. A location asked for with pwsh 7's
# -WorkingDirectory (-wd) is kept. So is a running session's when it calls this script, unless
# that session's own command line names this script too (-NoExit -File, or the ISE opened on
# the file): then the session goes back to the directory it was started in.
# 5.1 reads the script path on its command line as a pattern too: when the directory part
# matches another directory that holds a file of the same name, 5.1 can run that file instead,
# and no line of the named script runs. pwsh 7 runs the named file, so only Windows PowerShell
# acts on this. A copy run that way finds on the command line an existing file whose path holds
# [ or ] and, read as a pattern, matches its own path: it stops with exit 1, naming both, before
# it reads or writes anything. A Windows PowerShell session whose command line names such a file
# stops the same way if it calls this copy later. A -Command start (Explorer's Run with
# PowerShell) has the script path inside the command text, not as an argument of its own, so
# this guard does nothing there.
$sumelaStartDir = [Environment]::CurrentDirectory
$sumelaCase = [StringComparison]::Ordinal
if ([IO.Path]::DirectorySeparatorChar -eq '\') { $sumelaCase = [StringComparison]::OrdinalIgnoreCase }
$sumelaNamed = $null
foreach ($sumelaArg in [Environment]::GetCommandLineArgs()) {
    $sumelaKey = $sumelaArg.TrimStart('-', '/').ToLowerInvariant()
    if (($sumelaKey.Length -ge 2) -and ($sumelaKey.Length -lt $sumelaArg.Length) -and (($sumelaKey -eq 'wd') -or 'workingdirectory'.StartsWith($sumelaKey, [StringComparison]::Ordinal))) { break }
    try { $sumelaFull = [IO.Path]::GetFullPath([IO.Path]::Combine($sumelaStartDir, $sumelaArg)); $sumelaSelf = [string]::Equals($sumelaFull, [IO.Path]::GetFullPath($PSCommandPath), $sumelaCase) } catch { continue }
    if (-not $sumelaSelf) {
        try { if (($null -eq $sumelaNamed) -and ($sumelaFull.IndexOfAny([char[]]'[]') -ge 0) -and [IO.File]::Exists($sumelaFull) -and ([IO.Path]::GetFullPath($PSCommandPath) -like $sumelaFull)) { $sumelaNamed = $sumelaFull } } catch { }
        continue
    }
    $sumelaNamed = $null
    if (-not [string]::Equals((Get-Location -PSProvider FileSystem).ProviderPath.TrimEnd('\', '/'), $sumelaStartDir.TrimEnd('\', '/'), $sumelaCase)) {
        try { Set-Location -LiteralPath $sumelaStartDir -ErrorAction Stop }
        catch { [Console]::Error.WriteLine([IO.Path]::GetFileName($PSCommandPath) + ': cannot go back to ' + $sumelaStartDir + ', the directory it was started in: ' + $_.Exception.Message); exit 1 }
    }
    break
}
if (($null -ne $sumelaNamed) -and -not [string]::Equals([string]$PSVersionTable.PSEdition, 'Core', [StringComparison]::Ordinal)) {
    $sumelaWay = 'Run ' + $sumelaNamed + ' with pwsh 7'
    if ([IO.File]::Exists([IO.Path]::ChangeExtension($sumelaNamed, '.sh'))) { $sumelaWay += ', or ' + [IO.Path]::ChangeExtension($sumelaNamed, '.sh') + ' with Git Bash' }
    [Console]::Error.WriteLine([IO.Path]::GetFileName($PSCommandPath) + ': stopped before reading anything. The command line names ' + $sumelaNamed + ', but this is ' + $PSCommandPath + ': Windows PowerShell reads the [ ] in that path as a wildcard and can run another file that matches it. ' + $sumelaWay + '.')
    exit 1
}

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ord = [StringComparison]::Ordinal
$onWindows = ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT)

# <parameter> <option> [<kind>]: no kind is a switch; dir is made absolute from the current
# location; dir, url and path go over with / on Windows; list joins its values with commas.
$options = @(
    'SourceDir --source dir', 'RepoUrl --repo url', 'DryRun --dry-run', 'Yes --yes', 'Force --force',
    'Plan --plan', 'PlanCheck --plan-check', 'ApplyPlan --apply-plan', 'Without --without list',
    'Resolve --resolve path', 'Take --take word', 'ConfirmPath --confirm-path path', 'Status --status',
    'UndoPlan --undo-plan', 'RollbackTo --rollback-to word', 'VerifyApplied --verify-applied',
    'Stage --stage', 'RecoverForks --recover-forks', 'From --from word',
    'Help --help',
    'AllowDirtySource --allow-dirty-source', 'AllowUntaggedSource --allow-untagged-source'
)
# What every update.sh from v0.20.0 on holds (its UPDATER_MARK_SH): an older one takes none of
# the options above and overwrites forks on an empty answer.
$updaterMark = 'sumela_record_write'

function Stop-Update([string]$msg) { [Console]::Error.WriteLine('update.ps1: ' + $msg); exit 1 }

function Find-GitBash {
    # Git Bash on Windows: <git --exec-path>/../../../bin/bash.exe or .../usr/bin/bash.exe, and
    # nothing else (never bash from PATH: that may be WSL) [RU-I9]. Sets $script:looked, and
    # $script:extraPath for usr/bin/bash.exe, which (unlike the bin/bash.exe launcher) puts no
    # Git tools on PATH.
    if (-not $onWindows) {
        $c = @(Get-Command bash -CommandType Application -ErrorAction SilentlyContinue)
        if ($c.Count -gt 0) { return $c[0].Path }
        $script:looked = 'bash is not on PATH'
        return $null
    }
    $git = @(Get-Command git -CommandType Application -ErrorAction SilentlyContinue)
    if ($git.Count -eq 0) { $script:looked = 'git is not on PATH'; return $null }
    $ErrorActionPreference = 'Continue'
    $exec = @(& $git[0].Path --exec-path 2>$null)
    if ($LASTEXITCODE -ne 0 -or $exec.Count -eq 0) { $script:looked = 'git --exec-path failed'; return $null }
    $exec = ([string]$exec[0]).Trim()
    $tried = @()
    foreach ($rel in @('../../../bin/bash.exe', '../../../usr/bin/bash.exe')) {
        $p = [IO.Path]::GetFullPath([IO.Path]::Combine($exec, $rel))
        if ([IO.File]::Exists($p)) {
            if ($rel.StartsWith('../../../usr/', $ord)) {
                $script:extraPath = [IO.Path]::GetDirectoryName($p) + ';' + [IO.Path]::GetFullPath([IO.Path]::Combine($exec, '../../bin'))
            }
            return $p
        }
        $tried += $p.Replace('\', '/')
    }
    $script:looked = 'not at ' + [string]::Join(' or ', [string[]]$tried)
    return $null
}

function ConvertTo-CommandLine([string[]]$list) {
    # Windows: every argument in double quotes. Started from a Windows process, Git Bash's
    # MSYS2 runtime also takes ' as a quote and expands *, ? and [ as a glob in an unquoted
    # argument; inside double quotes it takes each character as it is. No argument holds a
    # double quote or a backslash (refused before).
    $quoted = foreach ($a in $list) { '"' + $a + '"' }
    return [string]::Join(' ', [string[]]@($quoted))
}

function Invoke-GitBashUpdater([string]$bash, [string]$dir, [string[]]$argList) {
    # Started with no redirection: update.sh holds this process's standard handles, so it sees
    # the terminal (or none) and writes to the caller unconverted. It starts in the install
    # root, which no run removes: Git Bash's bin/bash.exe launcher stays in the directory it
    # was started in, and Windows cannot remove a directory a process is in.
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $bash
    $psi.WorkingDirectory = $dir
    $psi.UseShellExecute = $false
    if ($onWindows) { $psi.Arguments = ConvertTo-CommandLine $argList }
    else { foreach ($a in $argList) { $psi.ArgumentList.Add($a) } }
    # update.sh prints the commands to run next in this script's form.
    $self = $PSCommandPath
    if ($onWindows) { $self = $self.Replace('\', '/') }
    $psi.EnvironmentVariables['SUMELA_UPDATER_PS1'] = $self
    if ($script:extraPath) { $psi.EnvironmentVariables['PATH'] = $script:extraPath + ';' + $psi.EnvironmentVariables['PATH'] }
    try { $p = [Diagnostics.Process]::Start($psi) }
    catch { Stop-Update ('cannot start ' + $bash + ': ' + $_.Exception.Message) }
    $p.WaitForExit()
    return $p.ExitCode
}

$thread = [Threading.Thread]::CurrentThread
$savedCulture = $thread.CurrentCulture; $savedUICulture = $thread.CurrentUICulture
$savedEncoding = $null
try { $savedEncoding = [Console]::OutputEncoding; [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false } catch { }
$thread.CurrentCulture = [Globalization.CultureInfo]::InvariantCulture
$thread.CurrentUICulture = [Globalization.CultureInfo]::InvariantCulture
try {
    $updArgs = New-Object System.Collections.Generic.List[string]
    foreach ($o in $options) {
        $f = $o.Split(' ')
        $name = $f[0]; $kind = ''
        if ($f.Length -gt 2) { $kind = $f[2] }
        if (-not $PSBoundParameters.ContainsKey($name)) { continue }
        if ($kind.Length -eq 0) {
            if ([bool]$PSBoundParameters[$name]) { $updArgs.Add($f[1]) }
            continue
        }
        if ([string]::Equals($kind, 'list', $ord)) { $v = [string]::Join(',', [string[]]@($PSBoundParameters[$name])) }
        else { $v = [string]$PSBoundParameters[$name] }
        if ($v.Length -eq 0) { Stop-Update "-$name needs a value" }
        if ([string]::Equals($kind, 'dir', $ord)) {
            # A plain relative path is joined to the current location first ([IO.Path]), so the
            # resolver gets an absolute path: Windows PowerShell 5.1 does not find a relative
            # -LiteralPath when the location holds [ or ], and may resolve a relative path here
            # the same way. A rooted path, ~ and a drive name (C:x, Temp:\x) go to it as given.
            try {
                if (-not ([IO.Path]::IsPathRooted($v) -or $v.StartsWith('~', $ord) -or ($v.IndexOf(':', $ord) -ge 0))) { $v = [IO.Path]::Combine((Get-Location -PSProvider FileSystem).ProviderPath, $v) }
                $v = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($v)
            }
            catch { Stop-Update "-$name '$v' is not a path: $($_.Exception.Message)" }
        }
        if ($onWindows) {
            if ([string]::Equals($kind, 'dir', $ord) -or [string]::Equals($kind, 'url', $ord) -or [string]::Equals($kind, 'path', $ord)) {
                $v = $v.Replace('\', '/')
            }
            if ($v.IndexOf('"', $ord) -ge 0 -or $v.IndexOf('\', $ord) -ge 0) { Stop-Update "-$name cannot hold a double quote or a backslash: '$v'" }
        }
        # A path in the install, as plan.tsv names it: tab completion writes .\.sumela\...
        if ([string]::Equals($kind, 'path', $ord)) { while ($v.StartsWith('./', $ord) -and $v.Length -gt 2) { $v = $v.Substring(2) } }
        $updArgs.Add($f[1]); $updArgs.Add($v)
    }

    $updater = [IO.Path]::Combine($PSScriptRoot, 'update.sh')
    $lib = [IO.Path]::Combine($PSScriptRoot, 'lib/sumela-provenance.sh')
    if (-not [IO.File]::Exists($updater)) { Stop-Update "$updater is missing: update.ps1 runs the update.sh beside it" }
    $bytes = [IO.File]::ReadAllBytes($updater)
    if ([Text.Encoding]::UTF8.GetString($bytes).IndexOf($updaterMark, $ord) -lt 0) {
        Stop-Update ("$updater predates v0.20.0, so update.ps1 cannot run it; nothing was run. Run the release's own " +
            'updater: powershell -NoProfile -File <release clone>/scripts/update.ps1 -SourceDir <release clone> -Plan')
    }
    foreach ($s in @($updater, $lib)) {
        if (-not [IO.File]::Exists($s)) { continue }
        if ([Array]::IndexOf([IO.File]::ReadAllBytes($s), [byte]13) -ge 0) {
            Stop-Update ("$s has CRLF line ends (checked out with core.autocrlf=true, before developer step 0.20.0-03?); " +
                'nothing was run: update.ps1 runs update.sh and its library only in their LF form, the one every bash runs. ' +
                'Check the framework''s scripts out again with LF line ends, in every worktree: powershell -NoProfile -File ' +
                'scripts/lib/sumela-eol.ps1 -Recheckout -AllWorktrees (it needs the LF pins that migration step 0.20.0-02 adds ' +
                'to .gitattributes). Or run a release clone''s update.ps1 with -SourceDir <release clone> instead.')
        }
    }
    if ($onWindows) { $updater = $updater.Replace('\', '/') }

    # The install root, found as update.sh finds it; with none, update.sh says so from here.
    $here = (Get-Location -PSProvider FileSystem).ProviderPath
    $root = $here
    while (-not [IO.Directory]::Exists([IO.Path]::Combine($root, '.sumela'))) {
        $up = [IO.Path]::GetDirectoryName($root)
        if ([string]::IsNullOrEmpty($up)) { $root = $here; break }
        $root = $up
    }

    $script:looked = ''; $script:extraPath = ''
    $bash = Find-GitBash
    if (-not $bash) {
        if ($onWindows) {
            Stop-Update ("Git Bash was not found ($($script:looked)). Install Git for Windows (https://gitforwindows.org): " +
                'update.ps1 runs update.sh with its bash, <git --exec-path>/../../../bin/bash.exe or .../usr/bin/bash.exe ' +
                '(never bash from PATH, which may be WSL). Nothing was run.')
        }
        Stop-Update "bash was not found ($($script:looked)): update.ps1 runs update.sh with it. Nothing was run."
    }
    $all = New-Object System.Collections.Generic.List[string]
    $all.Add($updater); $all.AddRange($updArgs)
    $rc = Invoke-GitBashUpdater $bash $root $all.ToArray()
} finally {
    $thread.CurrentCulture = $savedCulture; $thread.CurrentUICulture = $savedUICulture
    if ($null -ne $savedEncoding) { try { [Console]::OutputEncoding = $savedEncoding } catch { } }
}
exit $rc
