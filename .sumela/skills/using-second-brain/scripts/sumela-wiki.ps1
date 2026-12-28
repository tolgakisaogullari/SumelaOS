<#
.SYNOPSIS
    The second brain's one tool (SumelaOS 0.20.1+), PowerShell twin of sumela-wiki.sh: the same
    subcommands, output and exit codes.

.DESCRIPTION
    sumela-wiki.sh's header is the contract: the subcommands and the release that ships each, -C,
    anchoring (the nearest .sumela/ at or above -C <dir> or the current location; WIKI_PATH,
    SUMELA_SUMMARIES_DIR), runtime state, notices, budgets and exit codes.

    Usage:  powershell -NoProfile -File <path>/sumela-wiki.ps1 [-C <dir>] <subcommand> [<argument>...]
            pwsh -NoProfile -File <path>/sumela-wiki.ps1 --help
    Use -File: with -Command the exit code becomes 0 or 1 unless the command ends in
    "; exit $LASTEXITCODE". Called inside a PowerShell session, read $LASTEXITCODE.

    How a subcommand runs here:
      - lib/wiki-<module>.ps1 exists: a twin. It is dot-sourced and Invoke-Wiki<Module> (the module
        name with its first letter upper-cased) is called with the subcommand's arguments as one
        [string[]] parameter, after the anchor is set (lib/wiki-common.ps1). Its pipeline output
        is exactly one [int], the exit code; it prints only through Write-WikiOut and
        Write-WikiErr. Read-only subcommands are full twins; a twin may hand an action that
        changes files to Invoke-WikiBash.
      - only lib/wiki-<module>.sh exists: the whole subcommand runs through Invoke-WikiBash.
      - neither: exit 3, naming the release that ships it, or exit 1 when this install's
        .sumela/VERSION is that release or later (the module is missing from it).
    Invoke-WikiBash runs sumela-wiki.sh with Git Bash on Windows, found at
    <git --exec-path>/../../../bin/bash.exe or .../usr/bin/bash.exe, never bash from PATH,
    which may be WSL [RU-I9]; elsewhere with bash from PATH. It starts in the current location
    and gets the -C given here, unchanged, and every argument through a file of NUL-terminated
    UTF-8 strings (sumela-wiki.sh --argv-file), so both twins resolve the same install and an
    argument with quotes or backslashes arrives as written [R1-16 review]. It holds this
    process's standard handles, so its output reaches the caller byte for byte. Paths are
    physical (links resolved) in both twins.

    The invariant culture is set first [RU-M2] (under tr-TR, "I".ToLower() is a dotless i), and
    standard output is UTF-8 without BOM; both are restored on the way out.

.NOTES
    Exit: 0 ok; 1 internal error, one line "sumela-wiki: <sub> failed to run (<reason>)";
    2 usage; 3 precondition refused, nothing changed. Windows PowerShell 5.1 and pwsh 7.
    Keep this file ASCII-only: Windows PowerShell 5.1 reads a script without a BOM as ANSI.
#>

# The invariant culture, first [RU-M2]: every comparison and format below runs under it.
$sumelaWikiThread = [Threading.Thread]::CurrentThread
$sumelaWikiCulture = $sumelaWikiThread.CurrentCulture
$sumelaWikiUICulture = $sumelaWikiThread.CurrentUICulture
$sumelaWikiThread.CurrentCulture = [Globalization.CultureInfo]::InvariantCulture
$sumelaWikiThread.CurrentUICulture = [Globalization.CultureInfo]::InvariantCulture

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
    if (-not [string]::Equals($ExecutionContext.SessionState.Path.CurrentFileSystemLocation.ProviderPath.TrimEnd('\', '/'), $sumelaStartDir.TrimEnd('\', '/'), $sumelaCase)) {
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

# <subcommand>:<module, lib/wiki-<module>.ps1 or .sh>:<the SumelaOS release that ships it>
# (the same table as sumela-wiki.sh's WIKI_SUBCOMMANDS)
$sumelaWikiTable = @('digest:digest:0.20.1', 'bases:bases:0.20.1', 'catalog:catalog:0.20.1', 'search:search:0.20.1',
    'entry:entry:0.20.1', 'lint:lint:0.20.1', 'task:task:0.20.1', 'team:team:0.20.1', 'eol:eol:0.20.1',
    'review-tree:reviewtree:0.20.1', 'compact:compact:0.20.2', 'resolve-legacy:legacy:0.20.2')
$sumelaWikiUsage = "usage: sumela-wiki [-C <dir>] <subcommand> [<argument>...]`n" +
    "subcommands: digest bases catalog search entry lint task team eol review-tree compact resolve-legacy`n" +
    "the header of sumela-wiki.sh documents them, their exit codes and the environment`n"
$sumelaWikiUtf8 = [System.Text.UTF8Encoding]::new($false)

function Write-SumelaWikiStart([string]$Text, [switch]$Err) {
    # Before lib/wiki-common.ps1 is loaded: UTF-8 bytes, LF, straight to the stream.
    $b = $sumelaWikiUtf8.GetBytes($Text)
    if ($Err) { $s = [Console]::OpenStandardError() } else { $s = [Console]::OpenStandardOutput() }
    $s.Write($b, 0, $b.Length); $s.Flush()
}
function Stop-SumelaWikiUsage([string]$Text) {
    $safe = [System.Text.StringBuilder]::new()
    foreach ($ch in $Text.ToCharArray()) { if (([int]$ch -lt 32) -or ([int]$ch -eq 127)) { [void]$safe.Append('?') } else { [void]$safe.Append($ch) } }
    Write-SumelaWikiStart ('sumela-wiki: ' + $safe.ToString() + "`n" + $sumelaWikiUsage) -Err
    exit 2
}

$sumelaWikiEncoding = $null
try { $sumelaWikiEncoding = [Console]::OutputEncoding; [Console]::OutputEncoding = $sumelaWikiUtf8 } catch { $sumelaWikiEncoding = $null }
$sumelaWikiRc = 1
$script:WikiSub = ''
try {
    # The arguments are read here, not by a param block: the parameter binder exits 1 on a bad
    # one, and every usage error must exit 2.
    $sumelaWikiArgs = @($args | ForEach-Object { [string]$_ })
    $sumelaWikiC = ''
    $sumelaWikiHaveC = $false
    $k = 0
    while ($k -lt $sumelaWikiArgs.Count) {
        $a = $sumelaWikiArgs[$k]
        if ([string]::Equals($a, '-C', [StringComparison]::Ordinal)) {
            if ($sumelaWikiHaveC) { Stop-SumelaWikiUsage '-C is given twice' }
            if (($k + 1 -ge $sumelaWikiArgs.Count) -or ($sumelaWikiArgs[$k + 1].Length -eq 0)) { Stop-SumelaWikiUsage '-C needs a directory' }
            $sumelaWikiC = $sumelaWikiArgs[$k + 1]; $sumelaWikiHaveC = $true; $k += 2; continue
        }
        if ([string]::Equals($a, '-h', [StringComparison]::Ordinal) -or [string]::Equals($a, '--help', [StringComparison]::Ordinal) -or
            [string]::Equals($a, 'help', [StringComparison]::Ordinal)) {
            Write-SumelaWikiStart $sumelaWikiUsage
            exit 0
        }
        if ($a.StartsWith('-', [StringComparison]::Ordinal)) { Stop-SumelaWikiUsage ("unknown option '" + $a + "'") }
        break
    }
    if ($k -ge $sumelaWikiArgs.Count) { Stop-SumelaWikiUsage 'no subcommand' }
    $script:WikiSub = $sumelaWikiArgs[$k]
    [string[]]$sumelaWikiRest = @()
    if ($k + 1 -lt $sumelaWikiArgs.Count) { $sumelaWikiRest = $sumelaWikiArgs[($k + 1)..($sumelaWikiArgs.Count - 1)] }
    $sumelaWikiSpec = $null
    foreach ($s in $sumelaWikiTable) {
        if ([string]::Equals($s.Split(':')[0], $script:WikiSub, [StringComparison]::Ordinal)) { $sumelaWikiSpec = $s; break }
    }
    if ($null -eq $sumelaWikiSpec) { Stop-SumelaWikiUsage ("unknown subcommand '" + $script:WikiSub + "'") }
    $sumelaWikiModule = $sumelaWikiSpec.Split(':')[1]
    $sumelaWikiShips = $sumelaWikiSpec.Split(':')[2]

    $script:WikiC = $sumelaWikiC
    $sumelaWikiCommon = [IO.Path]::Combine($PSScriptRoot, 'lib/wiki-common.ps1')
    if (-not [IO.File]::Exists($sumelaWikiCommon)) {
        Write-SumelaWikiStart ('sumela-wiki: ' + $script:WikiSub + ' failed to run (lib/wiki-common.ps1 is missing beside ' + $PSCommandPath + ")`n") -Err
        exit 1
    }
    . $sumelaWikiCommon
    # Physical, as bash's `pwd -P`: both twins name the same files [R1-16 review].
    $script:WikiToolDir = ConvertTo-WikiFwd (Resolve-WikiPhysical $PSScriptRoot)
    $script:WikiTool = $script:WikiToolDir + '/' + [IO.Path]::GetFileName($PSCommandPath)
    $script:WikiToolRoot = (ConvertTo-WikiFwd (Resolve-WikiPhysical ([IO.Path]::Combine($script:WikiToolDir, '../../../..')))).TrimEnd('/')

    $sumelaWikiPs = [IO.Path]::Combine($PSScriptRoot, 'lib/wiki-' + $sumelaWikiModule + '.ps1')
    $sumelaWikiSh = [IO.Path]::Combine($PSScriptRoot, 'lib/wiki-' + $sumelaWikiModule + '.sh')
    if ([IO.File]::Exists($sumelaWikiPs)) {
        . $sumelaWikiPs
        $sumelaWikiFn = 'Invoke-Wiki' + $sumelaWikiModule.Substring(0, 1).ToUpperInvariant() + $sumelaWikiModule.Substring(1)
        if (-not (Get-Command $sumelaWikiFn -CommandType Function -ErrorAction SilentlyContinue)) {
            Exit-WikiInternal ('lib/wiki-' + $sumelaWikiModule + '.ps1 defines no ' + $sumelaWikiFn)
        }
        Initialize-WikiAnchor $sumelaWikiC
        $sumelaWikiOut = @(& $sumelaWikiFn $sumelaWikiRest)
        if (($sumelaWikiOut.Count -ne 1) -or -not ($sumelaWikiOut[0] -is [int])) {
            Exit-WikiInternal ($sumelaWikiFn + ' returned ' + $sumelaWikiOut.Count + ' values, not one exit code')
        }
        $sumelaWikiRc = [int]$sumelaWikiOut[0]
    } elseif ([IO.File]::Exists($sumelaWikiSh)) {
        Initialize-WikiAnchor $sumelaWikiC
        [string[]]$sumelaWikiBashArgs = @($script:WikiSub) + $sumelaWikiRest
        $sumelaWikiRc = Invoke-WikiBash $sumelaWikiBashArgs
    } else {
        # Not built yet in this version, or missing from an install whose version has it.
        $have = ''
        $versionFile = [IO.Path]::Combine($script:WikiToolRoot, '.sumela/VERSION')
        if (Test-WikiRegularFile $versionFile) { $have = [string](Read-WikiTextFile $versionFile); $have = $have.Replace([string][char]13, '').Replace([string][char]10, '') }
        $m = [regex]::Match($have, '^([0-9]+)\.([0-9]+)\.([0-9]+)')
        if ($m.Success) {
            $x = @([long]$m.Groups[1].Value, [long]$m.Groups[2].Value, [long]$m.Groups[3].Value)
            $y = @($sumelaWikiShips.Split('.') | ForEach-Object { [long]$_ })
            $ge = $true
            for ($j = 0; $j -lt 3; $j++) {
                if ($x[$j] -gt $y[$j]) { break }
                if ($x[$j] -lt $y[$j]) { $ge = $false; break }
            }
            if ($ge) { Exit-WikiInternal ('lib/wiki-' + $sumelaWikiModule + '.sh is missing from this install of SumelaOS ' + (ConvertTo-WikiSafe $have)) }
        }
        $shown = ConvertTo-WikiSafe $have
        if (-not $shown) { $shown = 'of unknown version' }
        Exit-WikiRefuse ($script:WikiSub + ' is not in this version of the tool (SumelaOS ' + $shown + '); it ships with SumelaOS ' + $sumelaWikiShips + '. Nothing was done.')
    }
} catch {
    $why = ([string]$_.Exception.Message).Replace([string][char]13, ' ').Replace([string][char]10, ' ')
    $sub = $script:WikiSub
    if (-not $sub) { $sub = 'sumela-wiki' }
    Write-SumelaWikiStart ('sumela-wiki: ' + $sub + ' failed to run (' + $why + ")`n") -Err
    $sumelaWikiRc = 1
} finally {
    # Also when the run is cut short (Ctrl+C runs this block): the write primitives' temporary file
    # and the run's directory go.
    if (($null -ne $ExecutionContext.SessionState.PSVariable.Get('script:WikiTmp')) -and $script:WikiTmp -and [IO.File]::Exists($script:WikiTmp)) {
        try { [IO.File]::Delete($script:WikiTmp) } catch { }
    }
    if (($null -ne $ExecutionContext.SessionState.PSVariable.Get('script:WikiRT')) -and $script:WikiRT -and [IO.Directory]::Exists($script:WikiRT)) {
        try { [IO.Directory]::Delete($script:WikiRT, $true) } catch { }
    }
    if ($null -ne $sumelaWikiEncoding) { try { [Console]::OutputEncoding = $sumelaWikiEncoding } catch { } }
    $sumelaWikiThread.CurrentCulture = $sumelaWikiCulture
    $sumelaWikiThread.CurrentUICulture = $sumelaWikiUICulture
}
exit $sumelaWikiRc
