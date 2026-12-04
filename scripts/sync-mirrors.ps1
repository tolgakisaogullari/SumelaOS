<#
.SYNOPSIS
    Keep verbatim IDE mirrors of .sumela/sumela-prompt.md in sync (PowerShell parity
    of scripts/sync-mirrors.sh). Only the content between the
    <!-- SUMELA-MIRROR:BEGIN --> / <!-- SUMELA-MIRROR:END --> markers is rewritten.
.PARAMETER Check  Exit 1 if any listed mirror has drifted (for CI / pre-commit).
.PARAMETER Init   Scaffold any listed-but-missing mirror file.
.NOTES
    Keep this file ASCII-only: Windows PowerShell 5.1 reads a script without a BOM as ANSI.
    Text is read and written as UTF-8 without a BOM through [IO.File] (5.1's Get-Content and
    Set-Content would use ANSI), line ends are read as sync-mirrors.sh's Python reads them (CRLF
    and CR become LF) and written as LF, so both twins write the same bytes
    (tests/test_sync_mirrors.ps1).
#>
param([switch]$Check, [switch]$Init)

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

$mode =if ($Check) { "check" } elseif ($Init) { "init" } else { "sync" }
$dash = [string][char]0x2014
$utf8 = New-Object System.Text.UTF8Encoding $false
# Decoding throws on bytes that are not UTF-8, as Python's utf-8 codec does in sync-mirrors.sh:
# such a file is refused, never written back with U+FFFD in place of the user's bytes.
$utf8Strict = New-Object System.Text.UTF8Encoding($false, $true)
# A file's text as UTF-8 (a BOM, if any, stays as U+FEFF, as Python's utf-8 codec keeps it), with
# CRLF and CR turned into LF; $null when the file is not UTF-8.
function Read-MirrorText([string]$Path) {
    $bytes = [IO.File]::ReadAllBytes($Path)
    try { $t = $utf8Strict.GetString($bytes) }
    catch {
        $e = $_.Exception
        while ($null -ne $e) { if ($e -is [System.Text.DecoderFallbackException]) { return $null }; $e = $e.InnerException }
        throw
    }
    return $t.Replace("`r`n", "`n").Replace("`r", "`n")
}
function Write-MirrorText([string]$Path, [string]$Text) { [IO.File]::WriteAllText($Path, $Text, $utf8) }

# Paths go through [IO.Path] and [IO.File] only: a cmdlet's -Path would read [ ] * ? in a
# directory name as a wildcard.
function Test-Exists([string]$Path) { return ([IO.File]::Exists($Path) -or [IO.Directory]::Exists($Path)) }
$root =(Get-Location -PSProvider FileSystem).ProviderPath
while (-not [IO.Directory]::Exists([IO.Path]::Combine($root, '.sumela'))) {
    $up = [IO.Path]::GetDirectoryName($root)
    if ([string]::IsNullOrEmpty($up)) { break }
    $root = $up
}
if (-not [IO.Directory]::Exists([IO.Path]::Combine($root, '.sumela'))) { Write-Host "sync-mirrors: no .sumela/ found."; exit 0 }

$promptPath = [IO.Path]::Combine($root, '.sumela', 'sumela-prompt.md')
$confPath = [IO.Path]::Combine($root, '.sumela', 'mirrors.conf')
if (-not [IO.File]::Exists($promptPath)) { Write-Host "sync-mirrors: sumela-prompt.md missing $dash nothing to mirror."; exit 0 }
if (-not [IO.File]::Exists($confPath)) {
    if ($mode -eq "check") { exit 0 }
    Write-Host "sync-mirrors: no .sumela/mirrors.conf (copy .sumela/mirrors.conf.example) $dash nothing to do."; exit 0
}

$mirrors = @()
$confText = Read-MirrorText $confPath
if ($null -eq $confText) { Write-Host "sync-mirrors: .sumela/mirrors.conf is not UTF-8 text $dash nothing was changed."; exit 1 }
foreach ($raw in $confText.Split([char]10)) {
    $line = ($raw -replace '#.*', '').Trim()
    if ($line) { $mirrors += $line }
}
if ($mirrors.Count -eq 0) {
    if ($mode -eq "check") { exit 0 }
    Write-Host "sync-mirrors: .sumela/mirrors.conf has no entries $dash nothing to do."; exit 0
}

$BEGIN = "SUMELA-MIRROR:BEGIN"; $END = "SUMELA-MIRROR:END"
$BEGIN_LINE = "<!-- SUMELA-MIRROR:BEGIN $dash auto-generated from .sumela/sumela-prompt.md; do not edit between the markers. Run scripts/sync-mirrors.sh to regenerate. -->"
$END_LINE = "<!-- SUMELA-MIRROR:END -->"
$prompt = Read-MirrorText $promptPath
if ($null -eq $prompt) { Write-Host "sync-mirrors: .sumela/sumela-prompt.md is not UTF-8 text $dash nothing was changed."; exit 1 }
$prompt = $prompt.TrimEnd([char]10)
$promptLines = $prompt.Split([char]10)

$rc = 0
foreach ($rel in $mirrors) {
    $norm = $rel -replace '\\', '/'
    if ([System.IO.Path]::IsPathRooted($rel) -or $norm.StartsWith('/') -or ($norm -split '/') -contains '..') {
        Write-Host "  REFUSED $rel (absolute or '..' path not allowed)"; $rc = 1; continue
    }
    $path = [IO.Path]::Combine($root, $rel)
    if ($mode -eq "init") {
        if (Test-Exists $path) { Write-Host "  exists  $rel (left as-is)"; continue }
        $hdr = "<!-- This file mirrors .sumela/sumela-prompt.md for an IDE that needs the prompt body`n     verbatim. Put any IDE-specific frontmatter/wrapper OUTSIDE the markers. -->`n`n"
        # The file ends in a single LF on every OS, byte-matching sync-mirrors.sh: no cross-OS EOF churn.
        # A failed write stops the run with exit 1, as the bash twin's Python stops on it.
        try {
            $dir = [IO.Path]::GetDirectoryName($path)
            if ($dir) { [void][IO.Directory]::CreateDirectory($dir) }
            Write-MirrorText $path ($hdr + $BEGIN_LINE + "`n" + $prompt + "`n" + $END_LINE + "`n")
        } catch { Write-Host "  FAILED  $rel (cannot write it: $($_.Exception.Message))"; exit 1 }
        Write-Host "  created $rel"; continue
    }
    if (-not (Test-Exists $path)) { Write-Host "  MISSING $rel (run: scripts/sync-mirrors.ps1 -Init)"; $rc = 1; continue }

    # Split as sync-mirrors.sh splits: a final line end leaves an empty last element.
    try { $text = Read-MirrorText $path } catch { Write-Host "  FAILED  $rel (cannot read it: $($_.Exception.Message))"; exit 1 }
    if ($null -eq $text) { Write-Host "  NOT-UTF8 $rel (not UTF-8 text: left as it is)"; $rc = 1; continue }
    $lines = $text.Split([char]10)
    $bi = -1; $ei = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i].Contains($BEGIN) -and ($bi -eq -1)) { $bi = $i }
        elseif ($lines[$i].Contains($END) -and ($bi -ne -1) -and ($ei -eq -1)) { $ei = $i }
    }
    if (($bi -eq -1) -or ($ei -eq -1) -or ($ei -le $bi)) {
        Write-Host "  NO-MARKERS $rel (add SUMELA-MIRROR:BEGIN/END, or run -Init)"; $rc = 1; continue
    }
    $innerList = New-Object System.Collections.Generic.List[string]
    for ($i = $bi + 1; $i -lt $ei; $i++) { $innerList.Add($lines[$i]) }
    $inner = [string]::Join("`n", $innerList.ToArray()).TrimEnd([char]10)
    if ([string]::Equals($inner, $prompt, [StringComparison]::Ordinal)) {
        Write-Host "  ok      $rel"
    }
    elseif ($mode -eq "check") {
        Write-Host "  DRIFT   $rel (mirror block differs $dash run scripts/sync-mirrors.ps1)"; $rc = 1
    }
    else {
        # The lines before the BEGIN line, the marked block, then the END line and everything after it.
        $new = New-Object System.Collections.Generic.List[string]
        for ($i = 0; $i -lt $bi; $i++) { $new.Add($lines[$i]) }
        $new.Add($BEGIN_LINE)
        foreach ($l in $promptLines) { $new.Add($l) }
        $new.Add($END_LINE)
        for ($i = $ei + 1; $i -lt $lines.Count; $i++) { $new.Add($lines[$i]) }
        try { Write-MirrorText $path ([string]::Join("`n", $new.ToArray()).TrimEnd([char]10) + "`n") }
        catch { Write-Host "  FAILED  $rel (cannot write it: $($_.Exception.Message))"; exit 1 }
        Write-Host "  synced  $rel"
    }
}
exit $rc
