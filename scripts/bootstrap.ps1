# SumelaOS Bootstrap - Windows/PowerShell
# Brings a fresh project to parity with bootstrap.sh: clones the framework, copies
# the essential payload (.sumela + scripts) and every IDE template, then prints
# next steps. Essential copies fail loudly; optional IDE files are best-effort.
# Keep this file ASCII-only: Windows PowerShell 5.1 reads a script without a BOM as ANSI.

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

$ErrorActionPreference = "Stop"
$REPO_URL = "https://github.com/tolgakisaogullari/SumelaOS.git"
$TEMP_DIR = Join-Path $env:TEMP "SumelaOS-bootstrap-$(Get-Random)"

try {
    Write-Host "Cloning SumelaOS..." -ForegroundColor Cyan
    git clone --depth 1 $REPO_URL $TEMP_DIR
    if ($LASTEXITCODE -ne 0) { throw "Failed to clone $REPO_URL - check your network and that git is installed." }

    Write-Host "Copying files to current project..." -ForegroundColor Cyan
    # Every path is absolute, from the current location, and goes through [IO.Path], [IO.File]
    # and [IO.Directory] only: a cmdlet's -Path reads [ ] in a path as a wildcard, and Windows
    # PowerShell 5.1 does not find a relative -LiteralPath when the location holds [ or ].
    $here = (Get-Location -PSProvider FileSystem).ProviderPath
    function Copy-File([string]$From, [string]$To) {
        # [IO.File] does not replace a read-only file, or on Windows a hidden one. Copy-Item -Force
        # does: it clears those attributes of the file in the way first, as this does.
        if ([IO.File]::Exists($To)) {
            $lock = [int][IO.FileAttributes]::ReadOnly
            if ([IO.Path]::DirectorySeparatorChar -eq '\') { $lock = $lock -bor [int][IO.FileAttributes]::Hidden }
            $attr = [int][IO.File]::GetAttributes($To)
            if (($attr -band $lock) -ne 0) { [IO.File]::SetAttributes($To, [IO.FileAttributes]($attr -band (-bnot $lock))) }
        }
        [IO.File]::Copy($From, $To, $true)
    }
    function Copy-Tree([string]$From, [string]$To) {
        # Copy-Item -Recurse -Force: a file replaces its copy; a directory is merged into its copy.
        if ([IO.File]::Exists($From)) { Copy-File $From $To; return }
        if (-not [IO.Directory]::Exists($From)) { throw "$From is missing from the clone" }
        [void][IO.Directory]::CreateDirectory($To)
        foreach ($f in [IO.Directory]::GetFiles($From)) { Copy-File $f ([IO.Path]::Combine($To, [IO.Path]::GetFileName($f))) }
        foreach ($s in [IO.Directory]::GetDirectories($From)) { Copy-Tree $s ([IO.Path]::Combine($To, [IO.Path]::GetFileName($s))) }
    }
    # Essential payload - stop if these don't land (a half-install is worse than none).
    Copy-Tree ([IO.Path]::Combine($TEMP_DIR, ".sumela")) ([IO.Path]::Combine($here, ".sumela"))
    Copy-Tree ([IO.Path]::Combine($TEMP_DIR, "scripts")) ([IO.Path]::Combine($here, "scripts"))
    # Template / IDE pointer files + second-brain template - best-effort.
    # ("docs" carries docs/second-brain/template/, which /initSumela materializes into the live wiki.)
    foreach ($item in @("AGENTS.md.template", "CLAUDE.md.template", ".clinerules.template",
                        ".cursor", ".kilocode", ".trae", ".opencode", "docs")) {
        try { Copy-Tree ([IO.Path]::Combine($TEMP_DIR, $item)) ([IO.Path]::Combine($here, $item)) } catch { }
    }

    # Create empty-directory placeholders (parity with bootstrap.sh, whose touch leaves one that is
    # there as it is).
    foreach ($d in @("docs/second-brain/template/raw_sources",
                     "docs/second-brain/template/artifacts/plans",
                     "docs/second-brain/template/artifacts/specs")) {
        $dir = [IO.Path]::Combine($here, $d)
        [void][IO.Directory]::CreateDirectory($dir)
        $keep = [IO.Path]::Combine($dir, ".gitkeep")
        if (-not [IO.File]::Exists($keep)) { [IO.File]::WriteAllBytes($keep, (New-Object byte[] 0)) }
    }
}
finally {
    if ([IO.Directory]::Exists($TEMP_DIR)) { Remove-Item -LiteralPath $TEMP_DIR -Recurse -Force -ErrorAction SilentlyContinue }
}

Write-Host ""
Write-Host "SumelaOS installed! Next steps:" -ForegroundColor Green
Write-Host ""
Write-Host "  1. In your AI coding assistant, run:  /initSumela"
Write-Host "     (If it isn't a slash command yet, tell the agent to read and follow"
Write-Host "      .sumela/skills/init-sumela/SKILL.md - AGENTS.md doesn't exist until it runs.)"
Write-Host "  2. Or run setup manually:             pwsh scripts/setup.ps1"
Write-Host ""
