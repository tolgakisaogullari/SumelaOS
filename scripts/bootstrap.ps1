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
$sumelaStartDir = [Environment]::CurrentDirectory
$sumelaCase = [StringComparison]::Ordinal
if ([IO.Path]::DirectorySeparatorChar -eq '\') { $sumelaCase = [StringComparison]::OrdinalIgnoreCase }
foreach ($sumelaArg in [Environment]::GetCommandLineArgs()) {
    $sumelaKey = $sumelaArg.TrimStart('-', '/').ToLowerInvariant()
    if (($sumelaKey.Length -ge 2) -and ($sumelaKey.Length -lt $sumelaArg.Length) -and (($sumelaKey -eq 'wd') -or 'workingdirectory'.StartsWith($sumelaKey, [StringComparison]::Ordinal))) { break }
    try { $sumelaSelf = [string]::Equals([IO.Path]::GetFullPath([IO.Path]::Combine($sumelaStartDir, $sumelaArg)), [IO.Path]::GetFullPath($PSCommandPath), $sumelaCase) } catch { continue }
    if (-not $sumelaSelf) { continue }
    if (-not [string]::Equals((Get-Location -PSProvider FileSystem).ProviderPath.TrimEnd('\', '/'), $sumelaStartDir.TrimEnd('\', '/'), $sumelaCase)) {
        try { Set-Location -LiteralPath $sumelaStartDir -ErrorAction Stop }
        catch { [Console]::Error.WriteLine([IO.Path]::GetFileName($PSCommandPath) + ': cannot go back to ' + $sumelaStartDir + ', the directory it was started in: ' + $_.Exception.Message); exit 1 }
    }
    break
}

$ErrorActionPreference = "Stop"
$REPO_URL = "https://github.com/tolgakisaogullari/SumelaOS.git"
$TEMP_DIR = Join-Path $env:TEMP "SumelaOS-bootstrap-$(Get-Random)"

try {
    Write-Host "Cloning SumelaOS..." -ForegroundColor Cyan
    git clone --depth 1 $REPO_URL $TEMP_DIR
    if ($LASTEXITCODE -ne 0) { throw "Failed to clone $REPO_URL - check your network and that git is installed." }

    Write-Host "Copying files to current project..." -ForegroundColor Cyan
    # Essential payload - stop if these don't land (a half-install is worse than none).
    Copy-Item -Path "$TEMP_DIR\.sumela"  -Destination "." -Recurse -Force
    Copy-Item -Path "$TEMP_DIR\scripts"  -Destination "." -Recurse -Force
    # Template / IDE pointer files + second-brain template - best-effort.
    # ("docs" carries docs/second-brain/template/, which /initSumela materializes into the live wiki.)
    foreach ($item in @("AGENTS.md.template", "CLAUDE.md.template", ".clinerules.template",
                        ".cursor", ".kilocode", ".trae", ".opencode", "docs")) {
        Copy-Item -Path "$TEMP_DIR\$item" -Destination "." -Recurse -Force -ErrorAction SilentlyContinue
    }

    # Create empty-directory placeholders (parity with bootstrap.sh).
    foreach ($d in @("docs/second-brain/template/raw_sources",
                     "docs/second-brain/template/artifacts/plans",
                     "docs/second-brain/template/artifacts/specs")) {
        New-Item -ItemType Directory -Force -Path $d | Out-Null
        New-Item -ItemType File -Force -Path (Join-Path $d ".gitkeep") | Out-Null
    }
}
finally {
    if (Test-Path $TEMP_DIR) { Remove-Item -Path $TEMP_DIR -Recurse -Force -ErrorAction SilentlyContinue }
}

Write-Host ""
Write-Host "SumelaOS installed! Next steps:" -ForegroundColor Green
Write-Host ""
Write-Host "  1. In your AI coding assistant, run:  /initSumela"
Write-Host "     (If it isn't a slash command yet, tell the agent to read and follow"
Write-Host "      .sumela/skills/init-sumela/SKILL.md - AGENTS.md doesn't exist until it runs.)"
Write-Host "  2. Or run setup manually:             pwsh scripts/setup.ps1"
Write-Host ""
