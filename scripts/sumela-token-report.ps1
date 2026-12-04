# sumela-token-report.ps1 - run scripts/sumela-token-report.py with the first Python >= 3.9.
#
# The PowerShell twin of sumela-token-report.sh, for Windows PowerShell 5.1 and pwsh 7. The token
# report (SumelaOS v0.20.0+) is an optional tool: Python 3.9 or later, the standard library only,
# always run isolated (-I). It runs on demand only, never from a git hook, the bootstrap or CI.
# It reads this install's local Claude Code transcripts, makes no network call and prints
# aggregates (ASCII) to stdout; it writes only what --save-baseline and --import-baseline save,
# into the per-developer state directory. The options and the privacy contract:
#   powershell -File scripts\sumela-token-report.ps1 --help
#   (the header of scripts/sumela-token-report.py documents every section and metric)
#
# Python is probed in order: python3, py -3, python; each must report 3.9 or later (the Microsoft
# Store "python3" stub fails the probe). PYTHONUTF8=1 is set for child processes, and -X utf8 is
# passed (python -I ignores PYTHON* variables). The script runs under the invariant culture.
#
# Exit codes: the report's own (0 printed; 2 degraded: no transcripts, another IDE or no session
# in the window, with a --static hint; 1 could not run); 1 with
# "optional tool: needs Python >=3.9" when no suitable Python is on PATH.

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

$ErrorActionPreference = 'Continue'
[Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]::InvariantCulture
[Threading.Thread]::CurrentThread.CurrentUICulture = [Globalization.CultureInfo]::InvariantCulture

$reportArgs = @($args)
$script = Join-Path $PSScriptRoot 'sumela-token-report.py'
if (-not [IO.File]::Exists($script)) {
    [Console]::Error.WriteLine('sumela-token-report: sumela-token-report.py is missing next to this wrapper')
    exit 1
}
# Set for the child process only: a caller that ran .\sumela-token-report.ps1 keeps its own value.
$savedUtf8 = [Environment]::GetEnvironmentVariable('PYTHONUTF8')
function Restore-SumelaPythonUtf8 {
    # [NullString]::Value, never $null: PowerShell passes $null to a .NET string parameter as "",
    # and from .NET 9 an empty value SETS the variable instead of removing it.
    if ($null -eq $savedUtf8) { [Environment]::SetEnvironmentVariable('PYTHONUTF8', [NullString]::Value) }
    else { [Environment]::SetEnvironmentVariable('PYTHONUTF8', [string]$savedUtf8) }
}
$env:PYTHONUTF8 = '1'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false } catch { }

$probeCode = 'import sys; sys.exit(0 if sys.version_info >= (3, 9) else 1)'
$candidates = @(@('python3'), @('py', '-3'), @('python'))
foreach ($c in $candidates) {
    $name = [string]$c[0]
    $pre = @()
    if ($c.Count -gt 1) { $pre = @($c[1..($c.Count - 1)]) }
    $cmd = Get-Command -Name $name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -eq $cmd) { continue }
    $exe = [string]$cmd.Path
    $ok = $false
    try {
        # The probe's own output is not the report's (the Store stub prints an install hint).
        $null = & $exe @pre -I -c $probeCode 2>&1
        $ok = ($LASTEXITCODE -eq 0)
    } catch {
        $ok = $false
    }
    if (-not $ok) { continue }
    try {
        & $exe @pre -I -X utf8 $script @reportArgs
        $code = $LASTEXITCODE
    } finally {
        Restore-SumelaPythonUtf8
    }
    exit $code
}
Restore-SumelaPythonUtf8
[Console]::Error.WriteLine('sumela-token-report: optional tool: needs Python >=3.9 (python3, py -3 or python on PATH)')
exit 1
