<#
.SYNOPSIS
    SumelaOS health report (read-only) - PowerShell parity of scripts/status.sh.
    Answers "is my SumelaOS install healthy, and what needs attention?" without
    modifying anything. Every finding routes to the automated fixer that resolves
    it (update, setup, or /evolve): one diagnosis, then one fixer, no hand-editing.
.NOTES
    Exit 0 = all healthy, 1 = one or more items need attention.
    Keep this file ASCII-only: Windows PowerShell 5.1 reads a script without a BOM as ANSI.
    Non-ASCII output characters are built from char codes.
#>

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

# The install root, through [IO.Path] and [IO.Directory], and every path below it -LiteralPath: a
# cmdlet's -Path reads [ ] in a directory name as a wildcard.
$root = (Get-Location -PSProvider FileSystem).ProviderPath
while (-not [IO.Directory]::Exists([IO.Path]::Combine($root, '.sumela'))) {
    $up = [IO.Path]::GetDirectoryName($root)
    if ([string]::IsNullOrEmpty($up)) { break }
    $root = $up
}
if (-not [IO.Directory]::Exists([IO.Path]::Combine($root, '.sumela'))) { Write-Host "status: no .sumela/ found from here upward."; exit 0 }
Set-Location -LiteralPath $root

$scriptsDir = Join-Path $root "scripts"
$wikiPath = if ($env:WIKI_PATH) { $env:WIKI_PATH } else { "docs/second-brain/wiki" }
$havePy3 = [bool](Get-Command python3 -ErrorAction SilentlyContinue)
$haveBash = [bool](Get-Command bash -ErrorAction SilentlyContinue)
# The PowerShell twins of the readers below write straight to the console, so they run in a
# child process of this host for their output to be captured.
$psExe = [Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
# Every command this report advises runs on the host that printed it: Windows has no pwsh by
# default, and Windows PowerShell (PSEdition Desktop; 5.0 and older have no PSEdition) is
# powershell. tests/test_status_rows.ps1 evaluates this line for both editions.
$psRun = if ([string]::Equals([string]$PSVersionTable.PSEdition, 'Core', [StringComparison]::Ordinal)) { 'pwsh -NoProfile -File' } else { 'powershell -NoProfile -File' }
$dash = [string][char]0x2014

$script:attention = 0
function Ok($m)        { Write-Host "  ok        $m" -ForegroundColor Green }
function Info($m)      { Write-Host "  info      $m" -ForegroundColor Cyan }
function Attn($m)      { Write-Host "  attention $m" -ForegroundColor Yellow; $script:attention++ }
function Section($m)   { Write-Host ""; Write-Host $m -ForegroundColor White }

Write-Host "SumelaOS status  ($root)"

# --- 1. Version + governance ------------------------------------------------
Section "Framework"
$verPath = Join-Path $root ".sumela/VERSION"
if (Test-Path -LiteralPath $verPath) {
    $ver = (Get-Content -LiteralPath $verPath | Select-Object -First 1).Trim()
    Info "version $ver  (to upgrade: ask your agent to follow the release's scripts/sumela-migrations/README.md)"
} else {
    Attn ".sumela/VERSION missing $dash restore it from git: git checkout -- .sumela/VERSION"
}
$agents = Join-Path $root "AGENTS.md"
if (Test-Path -LiteralPath $agents) {
    # "governance: team", or the line setup renders from AGENTS.md.template: **Governance mode:** `team`
    $gm = Select-String -LiteralPath $agents -Pattern '^\s*(\*\*)?governance( mode)?(:\*\*|\*\*:|:)\s*`?(?<m>solo|team)' -AllMatches | Select-Object -First 1
    if ($gm) { Info ("governance: " + $gm.Matches[0].Groups['m'].Value.ToLowerInvariant() + "  (AGENTS.md " + [char]0xA7 + "8)") }
    else { Info ("governance mode not declared in AGENTS.md " + [char]0xA7 + "8") }
}

# --- Upgrade: an unfinished update, pending migration steps ------------------
Section "Upgrade"
$provLib = Join-Path $scriptsDir "lib/sumela-provenance.ps1"
if (Test-Path -LiteralPath $provLib) {
    . $provLib
    $rec = Join-Path $root ".sumela/.last-update.json"
    if (-not (Test-Path -LiteralPath $rec)) {
        Info "no upgrade recorded (.sumela/.last-update.json is written by the updater)"
    } else {
        $recWarn = $null
        $partial = @(Get-SumelaRecordValue -Key 'partial_upgrade' -Record $rec -WarningVariable recWarn -WarningAction SilentlyContinue)
        $rerun = @(Get-SumelaRecordValue -Key 'pending_rerun' -Record $rec -WarningAction SilentlyContinue)
        if ($recWarn) {
            Info ("cannot read .sumela/.last-update.json: " + $recWarn[0].Message + " (update treats it as absent)")
        } elseif (($partial.Count -eq 1) -and [string]::Equals([string]$partial[0], 'true', [StringComparison]::Ordinal)) {
            Attn "partial upgrade: files wait for your decision (.sumela/.last-update.json) $dash resume: $psRun <release clone>/scripts/update.ps1 -SourceDir <release clone> -Resolve <path> -Take <choice>, for each file in .sumela/.upgrade/unresolved.tsv"
        } elseif (($rerun.Count -eq 1) -and [string]::Equals([string]$rerun[0], 'true', [StringComparison]::Ordinal)) {
            # The updater's exit 6: it installed a new updater, which must finish the upgrade.
            Attn "unfinished upgrade: a new updater was installed and must run once more (.sumela/.last-update.json) $dash resume: $psRun <release clone>/scripts/update.ps1 -SourceDir <release clone> (without a terminal it plans; then -ApplyPlan)"
        } else {
            Ok "no partial upgrade (.sumela/.last-update.json)"
        }
    }
} else {
    Info "scripts/lib/sumela-provenance.ps1 not present $dash upgrade record skipped"
}
$migPs = Join-Path $scriptsDir "sumela-migrate.ps1"
if (Test-Path -LiteralPath $migPs) {
    # Read-only and offline: "pending_repo=<n> pending_developer=<n>" on stdout.
    $migAll = @(& $psExe -NoProfile -File $migPs status 2>&1)
    $migRc = $LASTEXITCODE
    $migN = $null
    foreach ($l in $migAll) {
        if ($l -is [System.Management.Automation.ErrorRecord]) { continue }
        $m = [regex]::Match([string]$l, '^pending_repo=([0-9]+) pending_developer=([0-9]+)$')
        if ($m.Success) { $migN = $m; break }
    }
    if (($migRc -eq 0) -and $migN) {
        $migRepo = [int]$migN.Groups[1].Value
        $migDev = [int]$migN.Groups[2].Value
        if (($migRepo + $migDev) -gt 0) {
            Info "$($migRepo + $migDev) migration step(s) pending ($migRepo repo, $migDev developer) $dash see: $psRun scripts/sumela-migrate.ps1 plan"
        } else {
            Ok "no pending migration steps"
        }
    } else {
        $migAll | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] } | Select-Object -First 3 |
            ForEach-Object { Write-Host "  $($_.ToString().Trim())" }
        Info "migration steps not read ($psRun scripts/sumela-migrate.ps1 status: exit $migRc)"
    }
} else {
    Info "sumela-migrate.ps1 not present $dash migration steps skipped"
}

# --- 2. Structure -----------------------------------------------------------
Section "Structure"
$validator = Join-Path $scriptsDir "validate-structure.sh"
if ((Test-Path -LiteralPath $validator) -and $haveBash) {
    $out = & bash $validator 2>&1
    $rc = $LASTEXITCODE
    $summary = ($out | Select-String -Pattern 'All .* checks passed|check.* failed|FAIL' | Select-Object -Last 1)
    if ($rc -eq 0) { Ok ($(if ($summary) { $summary.Line.Trim() } else { "structure valid" })) }
    else { Attn (($(if ($summary) { $summary.Line.Trim() } else { "structure invalid" })) + " $dash see: bash scripts/validate-structure.sh  (missing framework files: $psRun <release clone>/scripts/update.ps1 -SourceDir <release clone> -Plan -Force, then -ApplyPlan)") }
} else {
    Info "validate-structure.sh / bash unavailable $dash skipped"
}

# --- 3. Skill registry drift ------------------------------------------------
Section "Skill registry"
$reconcile = Join-Path $scriptsDir "reconcile-registry.py"
if ((Test-Path -LiteralPath $reconcile) -and $havePy3) {
    $regOut = & python3 $reconcile --check 2>&1
    if ($LASTEXITCODE -eq 0) {
        Ok "SKILL_REGISTRY.md in sync with skills on disk"
    } else {
        $regOut | Select-String -Pattern 'unregistered|ORPHAN' | ForEach-Object { Write-Host "  $($_.Line.Trim())" }
        Attn "registry out of sync $dash fix: python3 scripts/reconcile-registry.py  (also run by update)"
    }
} else {
    Info "reconcile-registry.py / python3 unavailable $dash skipped"
}
# Each registry <description> must equal its skill's frontmatter description (the routing surface).
$parityPs = Join-Path $scriptsDir "sumela-registry-parity.ps1"
if (Test-Path -LiteralPath $parityPs) {
    $parOut = @(& $psExe -NoProfile -File $parityPs -Check 2>&1 | ForEach-Object { $_.ToString() })
    $parRc = $LASTEXITCODE
    if ($parRc -eq 0) {
        $parN = '0'
        foreach ($l in $parOut) {
            $m = [regex]::Match($l, '^sumela-registry-parity: ([0-9]+) checked')
            if ($m.Success) { $parN = $m.Groups[1].Value; break }
        }
        Ok "skill descriptions match their frontmatter ($parN checked)"
    } elseif ($parRc -eq 3) {
        $parRows = @($parOut | Where-Object { $_ -cmatch '^(DRIFT|ATTENTION|UNPARSEABLE) ' })
        $parRows | ForEach-Object { Write-Host "  $_" }
        $parFix = @($parRows | Where-Object { $_ -cmatch '^(DRIFT|ATTENTION) ' }).Count
        $parUnp = $parRows.Count - $parFix
        if ($parFix -gt 0) {
            $parHand = if ($parUnp -gt 0) { "; $parUnp unparseable: fix those by hand, as each row says" } else { "" }
            Attn "$parFix skill description(s) drifted from their frontmatter $dash fix: $psRun scripts/sumela-registry-parity.ps1 -Sync$parHand"
        } else {
            Attn "$parUnp registry entry(ies) unparseable $dash fix them by hand, as each row says (-Sync never rewrites them)"
        }
    } else {
        $parOut | Select-Object -First 3 | ForEach-Object { Write-Host "  $($_.Trim())" }
        Attn "skill-description parity not checked (exit $parRc) $dash see: $psRun scripts/sumela-registry-parity.ps1 -Check"
    }
} else {
    Info "sumela-registry-parity.ps1 not present $dash description parity skipped"
}

# --- Shared rules (monorepo / org) ------------------------------------------
Section "Shared rules"
$shr = Join-Path $scriptsDir "sync-shared-rules.py"
if ((Test-Path -LiteralPath $shr) -and $havePy3) {
    $shrOut = & python3 $shr --check 2>&1 | Out-String
    if ($shrOut -match 'no \.sumela-shared/rules') {
        Info "no org-shared rules configured (.sumela-shared/rules/ above this install)"
    } elseif ($LASTEXITCODE -eq 0) {
        Ok "in sync with .sumela-shared/rules/"
    } else {
        $shrOut -split "`n" | Select-String -Pattern 'out of date|not registered|ORPHAN' | ForEach-Object { Write-Host "  $($_.Line.Trim())" }
        Attn "org-shared rules drifted $dash fix: python3 scripts/sync-shared-rules.py"
    }
} else {
    Info "sync-shared-rules.py / python3 unavailable $dash skipped"
}

# --- 4. IDE mirror drift ----------------------------------------------------
Section "IDE mirrors"
$conf = Join-Path $root ".sumela/mirrors.conf"
$syncPs = Join-Path $scriptsDir "sync-mirrors.ps1"
if ((Test-Path -LiteralPath $conf) -and (Test-Path -LiteralPath $syncPs)) {
    & $syncPs -Check *> $null
    if ($LASTEXITCODE -eq 0) { Ok "all configured mirrors match .sumela/sumela-prompt.md" }
    else {
        Attn "a mirror has drifted $dash fix: $psRun scripts/sync-mirrors.ps1  (also enforced by pre-commit)"
    }
} else {
    Info "no .sumela/mirrors.conf $dash no IDE mirrors configured"
}

# --- 5. Improvement queue ---------------------------------------------------
Section "Improvement queue"
$qdir = Join-Path $root "$wikiPath/_improvement-queue"
if (Test-Path -LiteralPath $qdir) {
    # Only open signals: applied, rejected and superseded entries stay in the queue.
    $pending = @(Get-ChildItem -LiteralPath $qdir -Filter 'IMP-*.md' -File -ErrorAction SilentlyContinue |
        Select-String -Pattern '^status: pending' -CaseSensitive -List).Count
    if ($pending -gt 0) { Attn "$pending pending signal(s) $dash review with /evolve" }
    else { Ok "no pending signals" }
} else {
    Info "no _improvement-queue/ under $wikiPath $dash second-brain not initialized here"
}

# --- 6. Git hooks -----------------------------------------------------------
Section "Git hooks"
$isGit = $false
if (Get-Command git -ErrorAction SilentlyContinue) {
    git -C $root rev-parse --git-dir *> $null; if ($LASTEXITCODE -eq 0) { $isGit = $true }
}
if ($isGit) {
    # Recognize ALL three wiring forms setup produces (root / subdir / dispatcher),
    # not just the root one - else a monorepo install is mis-flagged as "not wired"
    # and the old fix would break it. The one correct fixer is rerunning setup.
    $hp = (git -C $root config --get core.hooksPath 2>$null)
    $gitRoot = (git -C $root rev-parse --show-toplevel 2>$null)
    $instRel = (git -C $root rev-parse --show-prefix 2>$null)
    if ($instRel) { $instRel = $instRel.TrimEnd('/') }
    $expected = if ($instRel) { "$instRel/.sumela/git-hooks" } else { ".sumela/git-hooks" }
    $regEntry = if ($instRel) { $instRel } else { "." }
    $hpLeaf = if ($hp) { ($hp -split '/')[-1] } else { "" }
    if (-not (Test-Path -LiteralPath (Join-Path $root ".sumela/git-hooks"))) {
        Info "no .sumela/git-hooks present $dash skipped"
    } elseif ($hp -eq $expected) {
        Ok "core.hooksPath = $hp (validation + memory-sync active)"
    } elseif ($hpLeaf -eq ".sumela-hooks") {
        $installsFile = Join-Path $gitRoot ".sumela-hooks/installs"
        if ((Test-Path -LiteralPath $installsFile) -and ((Get-Content -LiteralPath $installsFile) -contains $regEntry)) {
            Ok "core.hooksPath = $hp (multi-install dispatcher; this install registered)"
        } else {
            Attn "dispatcher active but this install isn't registered $dash fix: $psRun scripts/setup.ps1 -HooksOnly (or run /onboardSumela)"
        }
    } elseif ($hp) {
        Attn "core.hooksPath = '$hp' (not this install) $dash fix: $psRun scripts/setup.ps1 -HooksOnly (or run /onboardSumela)"
    } else {
        Attn "hooks not wired $dash fix: $psRun scripts/setup.ps1 -HooksOnly (or run /onboardSumela)"
    }
} else {
    Info "not a git repository $dash hooks skipped"
}

# --- 7. Secret scanning -----------------------------------------------------
Section "Secret scanning"
if (Get-Command gitleaks -ErrorAction SilentlyContinue) {
    Ok "gitleaks installed $dash pre-commit scans staged changes for secrets"
} else {
    Info "no secret scanner $dash install gitleaks to auto-scan commits (see .sumela/rules/security_protocol.md)"
}

# --- 8. Memory plugins ------------------------------------------------------
Section "Memory plugins"
$plugDir = Join-Path $root ".sumela/memory-plugins"
if (Test-Path -LiteralPath $plugDir) {
    $names = @(Get-ChildItem -LiteralPath $plugDir -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
    if ($names.Count -gt 0) { Info ("installed: " + ($names -join " ")) }
    else { Info "no memory plugins installed (optional)" }
} else {
    Info "no memory-plugins directory (optional)"
}

# Extra documentation ingest dirs (project-configured; default none).
$resolver = Join-Path $plugDir "qdrant-session-memory/scripts/resolve-ingest-dirs.py"
$py = Get-Command python3 -ErrorAction SilentlyContinue
if ((Test-Path -LiteralPath $resolver) -and $py) {
    Push-Location -LiteralPath $root
    $extra = @(& $py.Source $resolver 2>$null | Where-Object { $_ -ne "" })
    Pop-Location
    if ($extra.Count -gt 0) { $extra | ForEach-Object { Ok "extra ingest dir: $_" } }
    else { Info "no extra ingest dirs configured (.sumela/ingest.conf $dash optional)" }
}

# --- Summary ----------------------------------------------------------------
Write-Host ""
if ($script:attention -eq 0) {
    Write-Host "Healthy. Nothing needs attention." -ForegroundColor Green
    exit 0
} else {
    Write-Host "$($script:attention) item(s) need attention $dash each line above lists the one command that fixes it." -ForegroundColor Yellow
    exit 1
}
