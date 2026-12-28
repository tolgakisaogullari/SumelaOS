<#
.SYNOPSIS
    SumelaOS Template Interactive Setup (PowerShell).

.DESCRIPTION
    Generates project-specific files from templates. Asks the user for
    configuration, copies selected rule templates, generates IDE pointer files,
    optionally registers memory plugins, and runs validation.

.PARAMETER NonInteractive
    Run without prompts. Requires ProjectName and other parameters.

.PARAMETER ProjectName
    Name of the project (required in non-interactive mode).

.PARAMETER ProjectPurpose
    Purpose/description of the project.

.PARAMETER InteractionLanguage
    Language for user interaction (default: English).

.PARAMETER CodeLanguage
    Fallback language for code naming + documentation (default: English).

.PARAMETER NamingLanguage
    Language for code names (services, methods, classes, files). Defaults to CodeLanguage.

.PARAMETER DocumentationLanguage
    Language for code comments and docstrings. Defaults to CodeLanguage.

.PARAMETER Stacks
    Comma-separated list of tech stacks: backend, frontend, mobile, ai, infra.

.PARAMETER RuleVariant
    Rule template variant: empty or best-practice (default: best-practice).

.PARAMETER Plugins
    Comma-separated list of plugins: qdrant-session-memory, graphify-code-graph.

.PARAMETER IDEs
    Comma-separated list of IDEs: claude, cursor, cline, kilo-code, trae, opencode.

.PARAMETER Governance
    Governance mode: solo (apply /evolve changes directly) or team (PR-gate the
    agent-control surface). Default: solo.

.PARAMETER Domains
    Team mode only: comma-separated business-domain taxonomy (e.g. "Card,Payments").
    Optional - domains can be added later via /onboardSumela or /evolve.

.PARAMETER HooksOnly
    Wire core.hooksPath ONLY (no config generation). Used by /onboardSumela for a
    teammate's clone - never regenerates tracked team config.

.PARAMETER Ci
    Opt in to creating the GitHub Actions validation workflow (default: off).

.EXAMPLE
    pwsh -File scripts/setup.ps1

.EXAMPLE
    pwsh -File scripts/setup.ps1 -NonInteractive -ProjectName "MyApp" -Stacks "backend,frontend" -IDEs "claude,cursor"
#>

param(
    [switch]$NonInteractive,
    [string]$ProjectName = "",
    [string]$ProjectPurpose = "A software project",
    [string]$InteractionLanguage = "English",
    [string]$CodeLanguage = "English",
    [string]$NamingLanguage = "",
    [string]$DocumentationLanguage = "",
    [string]$Stacks = "",
    [string]$RuleVariant = "best-practice",
    [string]$Plugins = "",
    [string]$IDEs = "",
    [string]$Governance = "solo",
    [string]$Domains = "",
    [switch]$HooksOnly,
    [switch]$Ci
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

$ErrorActionPreference = "Stop"

# Text this script writes into generated files keeps its em dash (U+2014), byte for byte the
# same as setup.sh writes, while this source stays ASCII: Windows PowerShell 5.1 reads a
# script without a BOM as ANSI.
$EmDash = [string][char]0x2014

# --- Text files: UTF-8 without a BOM on every host ---
# Every file this script reads or writes goes through these helpers, so Windows PowerShell 5.1
# and pwsh 7 read and write the same bytes. 5.1's Get-Content, Set-Content, Add-Content and
# Select-String use the ANSI code page instead: a non-ASCII project name or a marker's em dash
# would land as cp1252 (or a best-fit look-alike), and a marker setup.sh wrote in UTF-8 would not
# be found on the next run. Each helper keeps what the cmdlet it replaces did, so the newline
# style is unchanged: lines end with this platform's newline, as Add-Content ends them.
# Relative paths resolve against PowerShell's location, as the cmdlets resolve them ([IO.File]
# alone would use the process's working directory), and every path then goes through [IO.Path],
# [IO.File] and [IO.Directory] only: a cmdlet's -Path reads [ ] in a path as a wildcard, and
# Windows PowerShell 5.1 does not find a relative -LiteralPath when the location holds [ or ].
# tests/test_setup_encoding.ps1 checks that no other reader or writer comes back.
$Utf8NoBom = New-Object System.Text.UTF8Encoding $false
function Get-SetupPath([string]$Path) { return [IO.Path]::GetFullPath([IO.Path]::Combine((Get-Location -PSProvider FileSystem).ProviderPath, $Path)) }
# Whether a file or a directory is there (Test-Path).
function Test-SetupPath([string]$Path) { $full = Get-SetupPath $Path; return ([IO.File]::Exists($full) -or [IO.Directory]::Exists($full)) }
# A directory, with any missing parent (New-Item -ItemType Directory -Force).
function New-SetupDirectory([string]$Path) { [void][IO.Directory]::CreateDirectory((Get-SetupPath $Path)) }
# [IO.File] does not replace a read-only file, or on Windows a hidden one. Copy-Item -Force and
# Move-Item -Force do: they clear those attributes of the file in the way first, as this does.
function Unlock-SetupFile([string]$Full) {
    if (-not [IO.File]::Exists($Full)) { return }
    $lock = [int][IO.FileAttributes]::ReadOnly
    if ([IO.Path]::DirectorySeparatorChar -eq '\') { $lock = $lock -bor [int][IO.FileAttributes]::Hidden }
    $attr = [int][IO.File]::GetAttributes($Full)
    if (($attr -band $lock) -ne 0) { [IO.File]::SetAttributes($Full, [IO.FileAttributes]($attr -band (-bnot $lock))) }
}
# A file copied over any file already there (Copy-Item -Force).
function Copy-SetupFile([string]$From, [string]$To) { $dst = Get-SetupPath $To; Unlock-SetupFile $dst; [IO.File]::Copy((Get-SetupPath $From), $dst, $true) }
# The whole text (Get-Content -Raw); a BOM, if any, is dropped.
function Read-Utf8Text([string]$Path) { return [IO.File]::ReadAllText((Get-SetupPath $Path), $Utf8NoBom) }
# The lines (Get-Content): CRLF, LF and CR each end one; a final line end adds no empty line.
function Read-Utf8Lines([string]$Path) { return [IO.File]::ReadAllLines((Get-SetupPath $Path), $Utf8NoBom) }
# The text exactly, nothing added (Set-Content -NoNewline).
function Write-Utf8Text([string]$Path, [string]$Text) { [IO.File]::WriteAllText((Get-SetupPath $Path), $Text, $Utf8NoBom) }
# One line and this platform's newline, appended; the file is created when absent (Add-Content).
# A file that starts with a UTF-16 byte order mark is appended to in UTF-16, as Add-Content kept
# it: UTF-8 bytes in it would garble the file.
function Add-Utf8Line([string]$Path, [string]$Line) {
    $full = Get-SetupPath $Path
    $enc = $Utf8NoBom
    if ([IO.File]::Exists($full)) {
        $head = New-Object byte[] 2
        $fs = [IO.File]::OpenRead($full)
        try { $n = $fs.Read($head, 0, 2) } finally { $fs.Dispose() }
        if ($n -eq 2 -and $head[0] -eq 0xFF -and $head[1] -eq 0xFE) { $enc = New-Object System.Text.UnicodeEncoding($false, $false) }
        elseif ($n -eq 2 -and $head[0] -eq 0xFE -and $head[1] -eq 0xFF) { $enc = New-Object System.Text.UnicodeEncoding($true, $false) }
    }
    [IO.File]::AppendAllText($full, $Line + [Environment]::NewLine, $enc)
}
# Whether the text holds $Needle, ignoring case (Select-String -SimpleMatch -Quiet; $Needle holds
# no line break, so a search of the whole text finds what a search line by line finds). A file an
# earlier setup.ps1 wrote under Windows PowerShell 5.1 holds its markers in the ANSI code page
# (the em dash as byte 0x97): that form counts too, so a re-run does not append the block again.
$Cp1252 = $null
try { $Cp1252 = [Text.Encoding]::GetEncoding(1252) } catch { $Cp1252 = $null }
function Test-Utf8Contains([string]$Path, [string]$Needle) {
    if ((Read-Utf8Text $Path).IndexOf($Needle, [StringComparison]::OrdinalIgnoreCase) -ge 0) { return $true }
    if ($null -eq $Cp1252) { return $false }
    return ($Cp1252.GetString([IO.File]::ReadAllBytes((Get-SetupPath $Path))).IndexOf($Needle, [StringComparison]::OrdinalIgnoreCase) -ge 0)
}

# The executable of the PowerShell running this script, from $PSHOME: powershell.exe for Windows
# PowerShell 5.1, pwsh for PowerShell 7 (pwsh.exe on Windows). The process path itself could be a
# host such as the ISE, which cannot run -File. Falls back to the name only if $PSHOME lacks it.
function Get-PowerShellExe {
    $name = if ([string]::Equals([string]$PSVersionTable.PSEdition, 'Core', [StringComparison]::Ordinal)) { 'pwsh' } else { 'powershell' }
    foreach ($n in @("$name.exe", $name)) {
        $p = Join-Path $PSHOME $n
        if (Test-Path -LiteralPath $p -PathType Leaf) { return $p }
    }
    return $name
}

# --- Colors ---
function Write-Info  { param([string]$msg) Write-Host "[INFO] $msg" -ForegroundColor Cyan }
function Write-Ok    { param([string]$msg) Write-Host "[OK]   $msg" -ForegroundColor Green }
function Write-Warn  { param([string]$msg) Write-Host "[WARN] $msg" -ForegroundColor Yellow }
function Write-Err   { param([string]$msg) Write-Host "[ERROR] $msg" -ForegroundColor Red }

# --- Git hook wiring (core.hooksPath) - used by the full install AND by -HooksOnly ---
$HooksWired = $false
# Helpers for the multi-install (monorepo) dispatcher - core.hooksPath holds ONE path,
# so a second SumelaOS install in the same repo is handled by a root dispatcher that
# fans each git event out to every registered install (see .sumela/git-hooks/_dispatch.sh).
function Register-SumelaInstall($gitRoot, $installRel) {   # $installRel "" => repo root
    $reg = Join-Path $gitRoot ".sumela-hooks/installs"
    $entry = if ([string]::IsNullOrEmpty($installRel)) { "." } else { $installRel }
    if (-not (Test-SetupPath $reg)) { New-SetupDirectory ([IO.Path]::GetDirectoryName((Get-SetupPath $reg))); Write-Utf8Text $reg '' }
    # Whole-line match (parity with bash `grep -qxF`): a substring match would wrongly
    # skip "packages/app" when "packages/app-extra" is already listed.
    if (-not (@(Read-Utf8Lines $reg) -contains $entry)) { Add-Utf8Line $reg $entry }
}
function Setup-SumelaDispatch($gitRoot, $installAbs) {     # copy _dispatch.sh as the 4 hooks
    $dh = Join-Path $gitRoot ".sumela-hooks"
    New-SetupDirectory $dh
    foreach ($hk in @("pre-commit", "post-merge", "post-checkout", "post-commit")) {
        Copy-SetupFile (Join-Path $installAbs ".sumela/git-hooks/_dispatch.sh") (Join-Path $dh $hk)
    }
}
# Wire core.hooksPath for THIS install (unset / already-this-install / existing-dispatcher /
# other-SumelaOS-install / non-SumelaOS cases). Sets $script:HooksWired. NEVER regenerates
# config - safe for -HooksOnly (teammate onboarding) as well as the full install flow.
function Wire-GitHooks {
    if (Test-SetupPath ".sumela/git-hooks") {
        Write-Info "Wiring git hooks (pre-commit validation + memory sync)..."
        $isGitRepo = $false
        try { $null = & git rev-parse --is-inside-work-tree 2>$null; if ($LASTEXITCODE -eq 0) { $isGitRepo = $true } } catch { $isGitRepo = $false }
        if ($isGitRepo) {
            $gitRoot = (& git rev-parse --show-toplevel 2>$null | Out-String).Trim()
            # The file system path: on a PowerShell drive or a UNC share, (Get-Location).Path is a
            # PowerShell path that [IO.Path] cannot use.
            $installAbs = (Get-Location -PSProvider FileSystem).ProviderPath
            # --show-prefix gives cwd relative to the repo root ("packages/app/" or "" at root).
            $installRel = (& git rev-parse --show-prefix 2>$null | Out-String).Trim().TrimEnd('/')
            $hooksRel = if ($installRel) { "$installRel/.sumela/git-hooks" } else { ".sumela/git-hooks" }
            # .Trim() because `& git` keeps the trailing newline that bash $(...) strips.
            $existingHooksPath = (& git config --local --get core.hooksPath 2>$null | Out-String).Trim()

            if ((-not $existingHooksPath) -or ($existingHooksPath -eq $hooksRel)) {
                & git config core.hooksPath $hooksRel
                $script:HooksWired = $true
                Write-Ok "Git hooks enabled (core.hooksPath = $hooksRel) - pre-commit validation active (bypass: git commit --no-verify)"
            }
            elseif ($existingHooksPath -eq ".sumela-hooks" -or $existingHooksPath -like "*/.sumela-hooks") {
                Setup-SumelaDispatch $gitRoot $installAbs   # refresh dispatcher scripts
                Register-SumelaInstall $gitRoot $installRel
                $script:HooksWired = $true
                Write-Ok "Registered this install with the existing SumelaOS hook dispatcher (.sumela-hooks/)."
            }
            elseif ($existingHooksPath -like "*.sumela/git-hooks") {
                # Another SumelaOS install owns core.hooksPath -> promote to a dispatcher running BOTH.
                $otherRel = $existingHooksPath -replace '/?\.sumela/git-hooks$', ''
                Setup-SumelaDispatch $gitRoot $installAbs
                Register-SumelaInstall $gitRoot $otherRel
                Register-SumelaInstall $gitRoot $installRel
                & git config core.hooksPath ".sumela-hooks"
                $script:HooksWired = $true
                Write-Ok "Multiple SumelaOS installs detected - installed a hook dispatcher at .sumela-hooks/ that runs all of them."
                Write-Info "Commit .sumela-hooks/ so teammates share the dispatcher (each runs setup once to wire core.hooksPath)."
            }
            else {
                Write-Warn "core.hooksPath already set to '$existingHooksPath' (non-SumelaOS) - not overriding."
                Write-Warn "To enable SumelaOS hooks, merge .sumela/git-hooks/{pre-commit,post-merge,post-checkout,post-commit} into '$existingHooksPath', or unset it and re-run setup."
            }
        }
        else {
            Write-Warn "Not a git repository - skipping git hook setup."
            Write-Warn "After 'git init', run setup again (it wires core.hooksPath automatically)."
        }
    }
}

# --- Cleanup on Ctrl+C ---
$cleanupRegistered = $false
try {
    [Console]::TreatControlCAsInput = $false
} catch {
    # Not all terminals support this
}

# --- Template existence preflight (skipped for -HooksOnly: it generates nothing) ---
if (-not $HooksOnly) {
    $RequiredTemplates = @(
        "AGENTS.md.template",
        ".sumela/RULE_REGISTRY.md.template",
        "CLAUDE.md.template",
        ".clinerules.template",
        ".cursor/rules/00-agent.md.template",
        ".kilocode/rules.md.template",
        ".trae/rules/00-agent.md.template",
        ".opencode/AGENTS.md.template",
        "docs/second-brain/template/wiki/_INDEX.md.template",
        "docs/second-brain/template/wiki/_LOG.md.template",
        "docs/second-brain/template/wiki/_SEARCH_INDEX.md.template",
        "docs/second-brain/template/wiki/_improvement-queue/README.md",
        "docs/second-brain/template/wiki/_SCHEMA.md",
        "docs/second-brain/template/wiki/active-project-context.md.template",
        "docs/second-brain/template/wiki/architecture-decisions.md.template",
        "docs/second-brain/template/wiki/task.md.template",
        "docs/second-brain/template/wiki/team-member.md.template"
    )

    $MissingTemplates = @()
    foreach ($tmpl in $RequiredTemplates) {
        if (-not (Test-SetupPath $tmpl)) {
            $MissingTemplates += $tmpl
        }
    }

    if ($MissingTemplates.Count -gt 0) {
        Write-Err "Missing template files:"
        foreach ($m in $MissingTemplates) {
            Write-Host "  - $m"
        }
        exit 1
    }
}

# --- Helper: prompt with default ---
function Read-WithDefault {
    param([string]$Prompt, [string]$Default)
    $result = Read-Host "$Prompt [$Default]"
    if ([string]::IsNullOrWhiteSpace($result)) { return $Default }
    return $result
}

# --- Helper: multi-select ---
function Read-MultiSelect {
    param([string]$Prompt, [string[]]$Options)
    Write-Host $Prompt
    for ($i = 0; $i -lt $Options.Count; $i++) {
        Write-Host "  $($i + 1). $($Options[$i])"
    }
    $selection = Read-Host "Enter numbers separated by commas (e.g. 1,3)"
    $result = @()
    foreach ($num in ($selection -split ",")) {
        $num = $num.Trim()
        if ($num -match '^\d+$' -and [int]$num -ge 1 -and [int]$num -le $Options.Count) {
            $result += $Options[[int]$num - 1]
        }
    }
    return $result
}

# --- Helper: yes/no ---
function Read-YesNo {
    param([string]$Prompt, [string]$Default = "n")
    $result = Read-Host "$Prompt [y/n, default: $Default]"
    if ([string]::IsNullOrWhiteSpace($result)) { $result = $Default }
    return $result -match '^[yY]'
}

# --- -HooksOnly: wire git hooks and stop (no config generation). Used by
# /onboardSumela so a teammate's clone gets the SAME hook-wiring logic WITHOUT
# regenerating any tracked team config. ---
if ($HooksOnly) {
    Write-Info "Wiring git hooks only (no config generation)..."
    Wire-GitHooks
    exit 0
}

# =============================================================================
# 1. COLLECT CONFIGURATION
# =============================================================================
Write-Host ""
Write-Host "=== SumelaOS Template Setup ===" -ForegroundColor White
Write-Host ""

if ($NonInteractive) {
    if ([string]::IsNullOrWhiteSpace($ProjectName)) {
        Write-Err "-ProjectName is required in non-interactive mode"
        exit 1
    }
    $StackArray = if ($Stacks) { $Stacks -split "," } else { @() }
    $PluginArray = if ($Plugins) { $Plugins -split "," } else { @() }
    $IDEArray = if ($IDEs) { $IDEs -split "," } else { @() }
}
else {
    $ProjectName = Read-WithDefault "Project name" ""
    if ([string]::IsNullOrWhiteSpace($ProjectName)) {
        Write-Err "Project name is required"
        exit 1
    }

    $ProjectPurpose = Read-WithDefault "Project purpose" "A software project"
    $InteractionLanguage = Read-WithDefault "Interaction language (agent chat/explanations)" "English"
    $NamingLanguage = Read-WithDefault "Code naming language (services, methods, classes, files)" "English"
    $DocumentationLanguage = Read-WithDefault "Code documentation language (comments, docstrings)" "English"
    # CodeLanguage retained for backward-compat consumers; mirrors the naming language.
    $CodeLanguage = $NamingLanguage

    Write-Host ""
    # AI and infra stacks coming soon - not yet available
    $StackArray = Read-MultiSelect "Select tech stacks:" @("backend", "frontend", "mobile")

    Write-Host ""
    $RuleVariant = Read-WithDefault "Rule variant for selected stacks (empty/best-practice)" "best-practice"

    Write-Host ""
    $PluginArray = @()
    if (Read-YesNo "Enable qdrant-session-memory plugin?" "n") { $PluginArray += "qdrant-session-memory" }
    if (Read-YesNo "Enable graphify-code-graph plugin?" "n") { $PluginArray += "graphify-code-graph" }

    Write-Host ""
    $IDEArray = Read-MultiSelect "IDEs to generate pointer files for:" @("claude", "cursor", "cline", "kilo-code", "trae", "opencode")

    Write-Host ""
    Write-Host "Governance mode controls how /evolve applies changes to the agent-control surface (rules/skills/prompt/schema):"
    Write-Host "  solo - apply directly (one developer owns the config)"
    Write-Host "  team - route through a pull request so a code owner reviews before it becomes everyone's standard"
    $Governance = Read-WithDefault "Governance mode (solo/team)" "solo"

    Write-Host ""
    Write-Host "Optional: a GitHub Actions workflow that runs the structure validation on push/PR."
    Write-Host "(Skip if you use GitLab/Azure/no CI - see ADOPTION_GUIDE for those.)"
    if (Read-YesNo "Add the GitHub Actions CI workflow?" "n") { $Ci = $true }
}

# CI workflow is opt-in (-Ci switch, or 'y' at the interactive prompt).
$WithCi = [bool]$Ci

# Default naming/documentation languages to CodeLanguage when not supplied (non-interactive parity).
if ([string]::IsNullOrWhiteSpace($NamingLanguage)) { $NamingLanguage = $CodeLanguage }
if ([string]::IsNullOrWhiteSpace($DocumentationLanguage)) { $DocumentationLanguage = $CodeLanguage }

# Normalize / validate governance value.
$Governance = $Governance.ToLower().Trim()
if ($Governance -ne "team") { $Governance = "solo" }

# Slugify a domain name -> filesystem-safe slug (lowercase, non-alnum -> single hyphen).
function Get-Slug {
    # NFD (FormD) strips diacritics across languages; a few Latin letters that do NOT
    # decompose (dotless i, eszett, slashed/stroked letters) are mapped first so they are
    # not dropped. Mirrors bash slugify(). ASCII input yields the same slug as a plain replace.
    param([string]$s)
    # Chained String.Replace (ordinal, case-sensitive) - NOT a hashtable: PowerShell
    # hashtable keys are case-insensitive, so paired-case entries would collide. Single
    # line on purpose: trailing-dot method-chain continuation isn't valid in PS 5.1.
    $s = $s.Replace([string][char]0x0131,'i').Replace([string][char]0x00DF,'ss').Replace([string][char]0x00F8,'o').Replace([string][char]0x00D8,'o').Replace([string][char]0x0142,'l').Replace([string][char]0x0141,'l').Replace([string][char]0x0111,'d').Replace([string][char]0x0110,'d')
    $d = $s.Normalize([Text.NormalizationForm]::FormD)
    $sb = New-Object System.Text.StringBuilder
    foreach ($ch in $d.ToCharArray()) {
        if ([Globalization.CharUnicodeInfo]::GetUnicodeCategory($ch) -ne [Globalization.UnicodeCategory]::NonSpacingMark) {
            [void]$sb.Append($ch)
        }
    }
    ($sb.ToString().ToLower() -replace '[^a-z0-9]+', '-').Trim('-')
}

# --- Business-domain taxonomy (team mode only) ---
# The SET of domains is team-wide and TRACKED; which domain(s) a developer works in
# is per-developer and UNTRACKED (.sumela/local.md), asked during onboarding.
$DomainArray = @()
if ($Governance -eq "team") {
    if ($NonInteractive) {
        $DomainArray = if ($Domains) { $Domains -split "," } else { @() }
    }
    else {
        Write-Host ""
        Write-Host "Does your team organize work by business domain (e.g. Card, Payments, Onboarding)?"
        Write-Host "Each one gets a rule file the agent loads for developers who work in that domain."
        Write-Host "Leave blank to skip - domains can be added later via /onboardSumela or /evolve."
        $domainCsv = Read-WithDefault "Domains (comma-separated)" ""
        $DomainArray = if ($domainCsv) { $domainCsv -split "," } else { @() }
    }
}

# Validate the domain taxonomy BEFORE generating: reject metacharacters + slug collisions
# (two distinct names -> one file would pass every parity check silently). Fail fast.
$seenSlugs = @{}
foreach ($dom in $DomainArray) {
    $dom = $dom.Trim()
    if ([string]::IsNullOrWhiteSpace($dom)) { continue }
    if ($dom -match '[|<>"]') {
        Write-Err "Domain name '$dom' contains an unsupported character (one of | < > `"). Rename it and re-run."; exit 1
    }
    $slug = Get-Slug $dom
    if ([string]::IsNullOrWhiteSpace($slug)) {
        Write-Err "Domain name '$dom' has no usable (alphanumeric) characters. Rename it and re-run."; exit 1
    }
    if ($seenSlugs.ContainsKey($slug)) {
        Write-Err "Domain names collide on slug '$slug' (e.g. '$dom'). Pick names that stay distinct after lowercasing + hyphenation."; exit 1
    }
    $seenSlugs[$slug] = $true
}

$DateCreated = Get-Date -Format "yyyy-MM-dd"

Write-Info "Project: $ProjectName"
Write-Info "Governance: $Governance"
Write-Info "Stacks: $(if ($StackArray.Count) { $StackArray -join ', ' } else { 'none' })"
if ($Governance -eq "team") { Write-Info "Domains: $(if ($DomainArray.Count) { $DomainArray -join ', ' } else { 'none' })" }
Write-Info "Rule variant: $RuleVariant"
Write-Info "Plugins: $(if ($PluginArray.Count) { $PluginArray -join ', ' } else { 'none' })"
Write-Info "IDEs: $(if ($IDEArray.Count) { $IDEArray -join ', ' } else { 'none' })"
Write-Host ""

# =============================================================================
# 2. GENERATE AGENTS.md
# =============================================================================
Write-Info "Generating AGENTS.md from template..."

# Build tech stack summary
$TechSummary = @()
if ($StackArray -contains "backend") { $TechSummary += "Backend" }
if ($StackArray -contains "frontend") { $TechSummary += "Frontend" }
if ($StackArray -contains "mobile") { $TechSummary += "Mobile" }
$TechSummaryStr = if ($TechSummary.Count) { $TechSummary -join " + " } else { "TBD" }

# Build package boundaries
$PkgBoundaries = @()
if ($StackArray -contains "backend")  { $PkgBoundaries += "| ``src/`` | Backend | ``main`` |" }
if ($StackArray -contains "frontend") { $PkgBoundaries += "| ``web/`` | Frontend | ``npm run dev`` |" }
if ($StackArray -contains "mobile")   { $PkgBoundaries += "| ``mobile/`` | Mobile | ``npx expo start`` |" }
$PkgBoundariesStr = if ($PkgBoundaries.Count) { $PkgBoundaries -join "`n" } else { "| TBD | TBD | TBD |" }

# Build commands
$BackendCmds = "# Add your backend build/run/test commands here"
$FrontendCmds = "# Add your frontend build/run/test commands here"
$MobileCmds = "# Add your mobile build/run/test commands here"
$InfraCmds = "# Add your Docker infrastructure commands here"

if ($StackArray -contains "backend") {
    $BackendCmds = @"
``````bash
# Build
./gradlew build   # or: dotnet build / mvn package / go build
# Run
./gradlew run     # or: dotnet run / mvn spring-boot:run / go run .
# Test
./gradlew test    # or: dotnet test / mvn test / go test ./...
``````
"@
}

if ($StackArray -contains "frontend") {
    $FrontendCmds = @"
``````bash
# Install dependencies
npm install       # or: yarn / pnpm install
# Run dev server
npm run dev
# Build
npm run build
# Test
npm run test
``````
"@
}

if ($StackArray -contains "mobile") {
    $MobileCmds = @"
``````bash
# Install dependencies
npx expo install
# Start dev server
npx expo start
# Build for Android
npx expo run:android
# Build for iOS
npx expo run:ios
``````
"@
}

# Dependency flow
$DepFlow = @"
``````$ProjectName -> Application -> Domain
         ^
   Infrastructure
``````
"@
if ($StackArray -notcontains "backend") {
    $DepFlow = "# Define your project dependency flow here"
}

# Project-specific security
$ProjectSecurity = ""
if ($StackArray -contains "backend") {
    $ProjectSecurity = "`n- Skill path: ``.sumela/rules/backend_standards.md`` $EmDash backend-specific security patterns."
}

# Non-destructive guard: setup.ps1 is the deterministic (greenfield-oriented) path and
# does NOT do the brownfield merge /initSumela does. Back up a pre-existing AGENTS.md
# rather than silently clobbering it, and point the user at the merge flow.
if ((Test-SetupPath "AGENTS.md") -and -not (Test-Utf8Contains "AGENTS.md" "SumelaOS")) {
    $agentsBak = "AGENTS.md.bak"
    if (Test-SetupPath $agentsBak) { $agentsBak = "AGENTS.md.bak.$(Get-Date -Format yyyyMMddHHmmss)" }
    Copy-SetupFile "AGENTS.md" $agentsBak
    Write-Warn "Existing AGENTS.md detected - backed up to $agentsBak (gitignored). For a proper merge of your existing config, use the /initSumela agent flow (brownfield merge) instead of setup.ps1."
}

# Perform replacements
$content = Read-Utf8Text "AGENTS.md.template"
$content = $content.Replace('{{project_name}}', [string]($ProjectName))
$content = $content.Replace('{{project_purpose}}', [string]($ProjectPurpose))
$content = $content.Replace('{{tech_stack_summary}}', [string]($TechSummaryStr))
$content = $content.Replace('{{interaction_language}}', [string]($InteractionLanguage))
$content = $content.Replace('{{naming_language}}', [string]($NamingLanguage))
$content = $content.Replace('{{documentation_language}}', [string]($DocumentationLanguage))
$content = $content.Replace('{{backend_commands}}', [string]($BackendCmds))
$content = $content.Replace('{{frontend_commands}}', [string]($FrontendCmds))
$content = $content.Replace('{{mobile_commands}}', [string]($MobileCmds))
$content = $content.Replace('{{infrastructure_commands}}', [string]($InfraCmds))
$content = $content.Replace('{{dependency_flow}}', [string]($DepFlow))
$content = $content.Replace('{{package_boundaries}}', [string]($PkgBoundariesStr))
$content = $content.Replace('{{governance_mode}}', [string]($Governance))
$content = $content.Replace('{{naming_conventions}}', [string]("# Define your naming conventions here"))
$content = $content.Replace('{{technical_constraints}}', [string]("# Define your technical constraints here"))
$content = $content.Replace('{{project_specific_security}}', [string]($ProjectSecurity))
Write-Utf8Text "AGENTS.md" $content

Write-Ok "AGENTS.md generated"

# =============================================================================
# 3. GENERATE RULE_REGISTRY.md
# =============================================================================
Write-Info "Generating RULE_REGISTRY.md from template..."

# Build stack scopes
$StackScopes = @()
if ($StackArray -contains "backend")  { $StackScopes += "| ``backend`` | ``src/``, ``*.cs``, ``*.java``, ``*.go``, ``*.py``, ``api/``, ``server/`` |" }
if ($StackArray -contains "frontend") { $StackScopes += "| ``frontend`` | ``web/``, ``*.tsx``, ``*.jsx``, ``*.vue``, ``*.svelte`` |" }
if ($StackArray -contains "mobile")   { $StackScopes += "| ``mobile`` | ``mobile/``, ``*.swift``, ``*.kt``, ``app/`` |" }
$StackScopesStr = if ($StackScopes.Count) { $StackScopes -join "`n" } else { "| ``default`` | All project files |" }

# Build stack rules
$StackRules = ""
$StackRuleMap = @{
    "backend"  = @("backend_standards", "architecture layers, naming conventions, data access, API design, error handling, testing, security")
    "frontend" = @("frontend_standards", "component architecture, state management, styling, accessibility, build tooling, testing")
    "mobile"   = @("mobile_standards", "navigation, offline-first, push notifications, platform conventions, performance, testing")
}

foreach ($stack in $StackArray) {
    $stack = $stack.Trim()
    if ($StackRuleMap.ContainsKey($stack)) {
        $ruleName = $StackRuleMap[$stack][0]
        $ruleDesc = $StackRuleMap[$stack][1]
        $StackRules += @"

<rule activation="stack-conditional" applies_phases="planning,implementation,verification,code_review,debugging" stack="$stack">
<name>$ruleName</name>
<description>Use when the task scope includes $stack $EmDash $ruleDesc.</description>
<path>.sumela/rules/$ruleName.md</path>
</rule>
"@
    }
}

# Build domain scopes + domain-conditional rule entries (team-mode taxonomy).
$DomainScopes = @()
$DomainRules = ""
foreach ($dom in $DomainArray) {
    $dom = $dom.Trim()
    if ([string]::IsNullOrWhiteSpace($dom)) { continue }
    $domSlug = Get-Slug $dom
    if ([string]::IsNullOrWhiteSpace($domSlug)) { continue }
    $domName = ($domSlug -replace '-', '_') + "_domain"
    $DomainScopes += "| ``$dom`` | Work scoped to the $dom domain (from a developer's ``domains:`` or an explicit mention) |"
    $DomainRules += @"

<rule activation="domain-conditional" applies_phases="all" domain="$dom">
<name>$domName</name>
<description>Use when the task scope includes the $dom domain $EmDash business rules, vocabulary, invariants, and conventions specific to $dom (applies across all stacks).</description>
<path>.sumela/rules/domains/$domSlug.md</path>
</rule>
"@
}
$DomainScopesStr = if ($DomainScopes.Count) { $DomainScopes -join "`n" } else { "| ``(none)`` | No domains configured $EmDash add via /onboardSumela or /evolve |" }

# Build phase matrix (5 columns: Phase | Universal | Phase-conditional | Stack-conditional | Domain-conditional)
$PhaseMatrix = @"
| ``ideation`` | engineering_philosophy, identity_and_behavior | architecture_patterns | (load matching stack rules) | (load matching domain rules) |
| ``specification`` | engineering_philosophy, identity_and_behavior | architecture_patterns | (load matching stack rules) | (load matching domain rules) |
| ``planning`` | engineering_philosophy, identity_and_behavior | architecture_patterns, operational_excellence_maintenance | (load matching stack rules) | (load matching domain rules) |
| ``implementation`` | engineering_philosophy, identity_and_behavior | audit_and_output | (load matching stack rules) | (load matching domain rules) |
| ``verification`` | engineering_philosophy, identity_and_behavior | audit_and_output | (load matching stack rules) | (load matching domain rules) |
| ``code_review`` | engineering_philosophy, identity_and_behavior | audit_and_output, git_workflow_mandatory_review_protocol | (load matching stack rules) | (load matching domain rules) |
| ``branch_finish`` | engineering_philosophy, identity_and_behavior | git_workflow_mandatory_review_protocol, operational_excellence_maintenance | (load matching stack rules) | (load matching domain rules) |
| ``shipping`` | engineering_philosophy, identity_and_behavior | operational_excellence_maintenance | (load matching stack rules) | (load matching domain rules) |
| ``debugging`` | engineering_philosophy, identity_and_behavior | audit_and_output | (load matching stack rules) | (load matching domain rules) |
"@

$content = Read-Utf8Text ".sumela/RULE_REGISTRY.md.template"
$content = $content.Replace('{{stack_scopes}}', [string]($StackScopesStr))
$content = $content.Replace('{{stack_rules}}', [string]($StackRules))
$content = $content.Replace('{{domain_scopes}}', [string]($DomainScopesStr))
$content = $content.Replace('{{domain_rules}}', [string]($DomainRules))
$content = $content.Replace('{{phase_matrix_rows}}', [string]($PhaseMatrix))
$content = $content.Replace('{{example_override}}', [string]("backend"))
Write-Utf8Text ".sumela/RULE_REGISTRY.md" $content

Write-Ok "RULE_REGISTRY.md generated"

# =============================================================================
# 4. COPY RULE TEMPLATES
# =============================================================================
Write-Info "Copying rule templates (variant: $RuleVariant)..."

$StackRuleFileMap = @{
    "backend"  = "backend_standards"
    "frontend" = "frontend_standards"
    "mobile"   = "mobile_standards"
}

foreach ($stack in $StackArray) {
    $stack = $stack.Trim()
    if ($StackRuleFileMap.ContainsKey($stack)) {
        $ruleName = $StackRuleFileMap[$stack]
        $src = ".sumela/rules/templates/$ruleName.md.$RuleVariant"
        $dst = ".sumela/rules/$ruleName.md"
        if (Test-SetupPath $src) {
            $content = Read-Utf8Text $src
            $content = $content.Replace('{{date_created}}', [string]($DateCreated))
            Write-Utf8Text $dst $content
            Write-Ok "Copied $dst"
        }
        else {
            Write-Warn "Template not found: $src - skipping"
        }
    }
    else {
        Write-Warn "No rule template for stack '$stack' - skipping"
    }
}

# Copy operational_excellence_maintenance (always needed)
$OpSrc = ".sumela/rules/templates/operational_excellence_maintenance.md.$RuleVariant"
$OpDst = ".sumela/rules/operational_excellence_maintenance.md"
if (Test-SetupPath $OpSrc) {
    $content = Read-Utf8Text $OpSrc
    $content = $content.Replace('{{date_created}}', [string]($DateCreated))
    Write-Utf8Text $OpDst $content
    Write-Ok "Copied $OpDst"
}
else {
    Write-Warn "Template not found: $OpSrc - skipping"
}

# Copy domain rule templates (team-mode taxonomy). One .empty file per domain; NEVER
# clobber an existing (possibly customized) domain rule - generation is idempotent.
$DomainTmpl = ".sumela/rules/templates/domain_standards.md.empty"
foreach ($dom in $DomainArray) {
    $dom = $dom.Trim()
    if ([string]::IsNullOrWhiteSpace($dom)) { continue }
    $domSlug = Get-Slug $dom
    if ([string]::IsNullOrWhiteSpace($domSlug)) { continue }
    $dst = ".sumela/rules/domains/$domSlug.md"
    if (Test-SetupPath $dst) {
        Write-Info "Domain rule exists, leaving as-is: $dst"
        continue
    }
    if (Test-SetupPath $DomainTmpl) {
        New-SetupDirectory ".sumela/rules/domains"
        $content = Read-Utf8Text $DomainTmpl
        $content = $content.Replace('{{date_created}}', $DateCreated)
        $content = $content.Replace('{{domain_name}}', $dom)
        Write-Utf8Text $dst $content
        Write-Ok "Copied $dst"
    }
    else {
        Write-Warn "Template not found: $DomainTmpl - skipping"
    }
}

# Prune orphaned domain rules (re-run with a NARROWER list): quarantine to the gitignored
# _migration dir rather than leaving them unregistered (which fails parity + blocks commits).
if (Test-SetupPath ".sumela/rules/domains") {
    $curSlugs = @()
    foreach ($dom in $DomainArray) {
        $dom = $dom.Trim()
        if ([string]::IsNullOrWhiteSpace($dom)) { continue }
        $curSlugs += (Get-Slug $dom)
    }
    foreach ($f in (Get-ChildItem -LiteralPath (Get-SetupPath ".sumela/rules/domains") -Filter *.md -File)) {
        if ($curSlugs -notcontains $f.BaseName) {
            $qdir = ".sumela/_migration/domains-$DateCreated"
            New-SetupDirectory $qdir
            $qdst = Get-SetupPath (Join-Path $qdir $f.Name)
            Unlock-SetupFile $qdst
            if ([IO.File]::Exists($qdst)) { [IO.File]::Delete($qdst) }   # Move-Item -Force replaced it
            [IO.File]::Move($f.FullName, $qdst)
            Write-Warn "Domain '$($f.BaseName)' is no longer in the taxonomy - quarantined to $qdir/ (gitignored). If unintended, move it back and re-add the domain."
        }
    }
}

# =============================================================================
# 5. GENERATE IDE POINTER FILES
# =============================================================================
Write-Info "Generating IDE pointer files..."

$IDEFileMap = @{
    "claude"    = @{ Dst = "CLAUDE.md"; Tmpl = "CLAUDE.md.template" }
    "cursor"    = @{ Dst = ".cursor/rules/00-agent.md"; Tmpl = ".cursor/rules/00-agent.md.template" }
    "cline"     = @{ Dst = ".clinerules"; Tmpl = ".clinerules.template" }
    "kilo-code" = @{ Dst = ".kilocode/rules.md"; Tmpl = ".kilocode/rules.md.template" }
    "trae"      = @{ Dst = ".trae/rules/00-agent.md"; Tmpl = ".trae/rules/00-agent.md.template" }
    "opencode"  = @{ Dst = ".opencode/AGENTS.md"; Tmpl = ".opencode/AGENTS.md.template" }
}

foreach ($ide in $IDEArray) {
    $ide = $ide.Trim()
    if ($IDEFileMap.ContainsKey($ide)) {
        $dst = $IDEFileMap[$ide].Dst
        $tmpl = $IDEFileMap[$ide].Tmpl
        if (Test-SetupPath $tmpl) {
            $parentDir = Split-Path $dst -Parent
            if ($parentDir -and -not (Test-SetupPath $parentDir)) {
                New-SetupDirectory $parentDir
            }
            $content = Read-Utf8Text $tmpl
            $content = $content.Replace('{{project_name}}', [string]($ProjectName))
            Write-Utf8Text $dst $content
            Write-Ok "Generated $dst"
        }
        else {
            Write-Warn "Template not found: $tmpl - skipping"
        }
    }
    else {
        Write-Warn "Unknown IDE: $ide - skipping"
    }
}

# =============================================================================
# 6. COPY WIKI TEMPLATES
# =============================================================================
Write-Info "Copying wiki templates..."

$wikiDirs = @(
    "docs/second-brain/wiki",
    "docs/second-brain/wiki/_improvement-queue",
    "docs/second-brain/raw_sources",
    "docs/second-brain/artifacts/plans",
    "docs/second-brain/artifacts/specs"
)

foreach ($dir in $wikiDirs) {
    if (-not (Test-SetupPath $dir)) {
        New-SetupDirectory $dir
    }
}

# task.md.template and team-member.md.template are not in this list (see setup.sh).
$WikiTemplates = @(
    @{ Src = "_INDEX.md.template"; Dst = "_INDEX.md" }
    @{ Src = "_LOG.md.template"; Dst = "_LOG.md" }
    @{ Src = "_SEARCH_INDEX.md.template"; Dst = "_SEARCH_INDEX.md" }
    @{ Src = "_SCHEMA.md"; Dst = "_SCHEMA.md" }
    @{ Src = "active-project-context.md.template"; Dst = "active-project-context.md" }
    @{ Src = "architecture-decisions.md.template"; Dst = "architecture-decisions.md" }
    @{ Src = "_improvement-queue/README.md"; Dst = "_improvement-queue/README.md" }
)

# See setup.sh: decide per page by asking whether the indexes already link it - linked means
# the page must exist (or the link dangles); unlinked means writing it would orphan it.
$WikiPagesWritten = 0
$WikiPagesKept = 0
$LinkedOnCreate = @("architecture-decisions.md")

function Test-WikiPageLinked([string]$PageName) {
    $slug = [IO.Path]::GetFileNameWithoutExtension($PageName)
    foreach ($idx in @("docs/second-brain/wiki/_INDEX.md", "docs/second-brain/wiki/_SEARCH_INDEX.md")) {
        if ((Test-SetupPath $idx) -and (Test-Utf8Contains $idx $slug)) { return $true }
    }
    return $false
}

foreach ($entry in $WikiTemplates) {
    $src = "docs/second-brain/template/wiki/$($entry.Src)"
    $dst = "docs/second-brain/wiki/$($entry.Dst)"
    $needsLink = $LinkedOnCreate -contains $entry.Dst
    if (-not (Test-SetupPath $src)) {
        Write-Warn "Template not found: $src - skipping"
    }
    elseif ((-not (Test-SetupPath $dst)) -and $needsLink -and (-not (Test-WikiPageLinked $entry.Dst))) {
        Write-Ok "Skipped $dst (indexes do not link it - the first AD write creates page + rows together)"
    }
    elseif ((Test-SetupPath $dst) -and ($entry.Dst -ne "_SCHEMA.md") -and ($entry.Dst -ne "_improvement-queue/README.md")) {
        # See setup.sh: wiki pages accumulate (sprint state, the AD record, the _LOG
        # ledger) and setup is re-runnable, so never overwrite an existing one.
        # _SCHEMA.md is framework-derived and is the single exception.
        $WikiPagesKept++
        Write-Ok "Kept $dst (already present - not overwritten)"
    }
    else {
        $content = Read-Utf8Text $src
        $content = $content.Replace('{{project_name}}', [string]($ProjectName))
        $content = $content.Replace('{{date_created}}', [string]($DateCreated))
        Write-Utf8Text $dst $content
        $WikiPagesWritten++
        Write-Ok "Copied $dst"
    }
}

# =============================================================================
# 6b. CONFIGURE .gitattributes (append-only ledger merge; LF for the framework scripts)
# =============================================================================
Write-Info "Ensuring .gitattributes union-merge for the append-only log..."
$gitAttrLine = "docs/second-brain/wiki/_LOG.md merge=union"
if ((Test-SetupPath .gitattributes) -and (Test-Utf8Contains .gitattributes $gitAttrLine)) {
    Write-Ok ".gitattributes already has the union-merge rule"
}
else {
    if (Test-SetupPath .gitattributes) { Add-Utf8Line .gitattributes "" }
    Add-Utf8Line .gitattributes "# SumelaOS $EmDash append-only ledger: concurrent log appends combine instead of conflicting"
    Add-Utf8Line .gitattributes $gitAttrLine
    Write-Ok ".gitattributes union-merge rule added"
}

# LF line ends for the wiki (see setup.sh): text=auto, so git leaves an image there as it is;
# the first line, so a rule the project already has still wins.
$gitAttrWikiLine = "docs/second-brain/wiki/** text=auto eol=lf"
if (@(Read-Utf8Lines .gitattributes) -ccontains $gitAttrWikiLine) {
    Write-Ok ".gitattributes already keeps the wiki on LF line ends"
}
else {
    $gaPath = Get-SetupPath .gitattributes
    [byte[]]$gaBytes = [IO.File]::ReadAllBytes($gaPath)
    if ([Array]::IndexOf($gaBytes, [byte]0) -ge 0) { Add-Utf8Line .gitattributes $gitAttrWikiLine }   # UTF-16: git reads no rule in it
    else {
        # git reads a UTF-8 byte order mark only at the start: it stays there
        $gaBom = 0
        if ($gaBytes.Length -ge 3 -and $gaBytes[0] -eq 0xEF -and $gaBytes[1] -eq 0xBB -and $gaBytes[2] -eq 0xBF) { $gaBom = 3 }
        [byte[]]$gaLine = [Text.Encoding]::ASCII.GetBytes($gitAttrWikiLine + "`n")
        $gaNew = New-Object byte[] ($gaBytes.Length + $gaLine.Length)
        [Array]::Copy($gaBytes, 0, $gaNew, 0, $gaBom)
        [Array]::Copy($gaLine, 0, $gaNew, $gaBom, $gaLine.Length)
        [Array]::Copy($gaBytes, $gaBom, $gaNew, $gaBom + $gaLine.Length, $gaBytes.Length - $gaBom)
        [IO.File]::WriteAllBytes($gaPath, $gaNew)
    }
    Write-Ok ".gitattributes keeps the wiki on LF line ends"
}

# LF line ends for the framework's own scripts and hooks (see setup.sh): the lines of the single
# source scripts/lib/sumela-gitattributes.list, written by scripts/lib/sumela-eol.ps1 -AddPins.
$gaListFile = Join-Path $PSScriptRoot "lib/sumela-gitattributes.list"
$gaTool = Join-Path $PSScriptRoot "lib/sumela-eol.ps1"
if (-not (Test-SetupPath $gaListFile) -or -not (Test-SetupPath $gaTool)) {
    Write-Warn "scripts/lib/sumela-gitattributes.list or sumela-eol.ps1 missing - skipping the line-ending rules"
}
else {
    $gaOut = @(& $gaTool -AddPins)
    $gaRc = $LASTEXITCODE
    $gaAdded = @($gaOut | Where-Object { ([string]$_).StartsWith('added to ', [StringComparison]::Ordinal) }).Count
    if ($gaRc -ne 0) { Write-Warn "the line-ending rules were not added to .gitattributes: $($gaOut -join '; ')" }
    elseif ($gaAdded -eq 0) { Write-Ok ".gitattributes already pins the framework's scripts and hooks to LF" }
    else { Write-Ok ".gitattributes pins the framework's scripts and hooks to LF ($gaAdded lines added)" }
}

# =============================================================================
# 6c. CONFIGURE .gitignore (per-developer / runtime artifacts - never commit)
# =============================================================================
Write-Info "Ensuring .gitignore covers per-developer / runtime artifacts..."
$gitignoreMarker = "# SumelaOS $EmDash per-developer / runtime artifacts"
# The managed pattern list is the SINGLE SOURCE shared with update.sh's reconcile
# (scripts/lib/sumela-gitignore.list), so new entries can't reach fresh installs while
# silently missing on the upgrade path.
$giListFile = Join-Path $PSScriptRoot "lib/sumela-gitignore.list"
if (-not (Test-SetupPath $giListFile)) {
    Write-Warn "scripts/lib/sumela-gitignore.list missing - skipping .gitignore artifact seeding"
}
else {
    $giPatterns = Read-Utf8Lines $giListFile | Where-Object { $_ -notmatch '^\s*(#|$)' } | ForEach-Object { $_.Trim() }
    # First-time: grouped, marked block. Guard on the stable marker so re-runs and the
    # framework repo's own .gitignore don't duplicate it.
    if (-not ((Test-SetupPath .gitignore) -and (Test-Utf8Contains .gitignore $gitignoreMarker))) {
        if ((Test-SetupPath .gitignore) -and ((New-Object IO.FileInfo (Get-SetupPath .gitignore)).Length -gt 0)) { Add-Utf8Line .gitignore "" }
        Add-Utf8Line .gitignore "$gitignoreMarker (never commit)"
        foreach ($ln in $giPatterns) { Add-Utf8Line .gitignore $ln }
        Write-Ok ".gitignore SumelaOS block added"
    }
    # Backfill any managed pattern missing - covers upgraded projects whose block
    # predates newer entries. Whole-line, case-sensitive match (-ccontains) so it is
    # idempotent and never duplicates; never touches the user's own lines.
    $added = 0
    foreach ($ln in $giPatterns) {
        $giNow = if (Test-SetupPath .gitignore) { Read-Utf8Lines .gitignore } else { @() }
        if ($giNow -cnotcontains $ln) { Add-Utf8Line .gitignore $ln; $added++ }
    }
    if ($added -gt 0) { Write-Ok ".gitignore backfilled (+$added managed entries)" } else { Write-Ok ".gitignore already covers per-developer artifacts" }
}

# Secret-file baseline - never commit credentials. Idempotent via its own marker
# (not a single content line) so all patterns land even when the project already
# ignored `.env`. The pre-commit hook adds a gitleaks scan on top if it's installed.
$secretMarker = "# SumelaOS $EmDash common secret files"
if ((Test-SetupPath .gitignore) -and (Test-Utf8Contains .gitignore $secretMarker)) {
    Write-Ok ".gitignore already covers secret files"
} else {
    if ((Test-SetupPath .gitignore) -and ((New-Object IO.FileInfo (Get-SetupPath .gitignore)).Length -gt 0)) { Add-Utf8Line .gitignore "" }
    Add-Utf8Line .gitignore "$secretMarker (never commit; see .sumela/rules/security_protocol.md)"
    Add-Utf8Line .gitignore ".env"
    Add-Utf8Line .gitignore ".env.*"
    Add-Utf8Line .gitignore "!.env.example"
    Add-Utf8Line .gitignore "!.env.*.example"
    Add-Utf8Line .gitignore "*.pem"
    Add-Utf8Line .gitignore "*.key"
    Add-Utf8Line .gitignore "*.p12"
    Add-Utf8Line .gitignore "*.pfx"
    Add-Utf8Line .gitignore "*.secret"
    Add-Utf8Line .gitignore "secrets.json"
    Write-Ok ".gitignore secret-file baseline added"
}

# =============================================================================
# 7. REGISTER MEMORY PLUGINS
# =============================================================================
# One writer for every plugin registration: Register-SumelaRegistryPlugin
# (scripts/lib/sumela-registry.ps1, shared with setup-memory.ps1) copies the plugin's
# frontmatter description verbatim (the registry <description> is the dispatcher's routing
# surface; scripts/sumela-registry-parity.ps1 checks it), reading and writing the registry
# as bytes through [IO.File] and keeping every other byte, then records the write in the
# provenance record. Windows PowerShell 5.1's Get-Content reads UTF-8 without a BOM as ANSI
# and its Set-Content writes ANSI, which turns every non-ASCII description into permanent
# drift [RU-M1].
if ($PluginArray.Count -gt 0) {
    Write-Info "Registering memory plugins in SKILL_REGISTRY.md..."
    $regLib = Join-Path $PSScriptRoot "lib/sumela-registry.ps1"
    if (-not (Test-SetupPath $regLib)) {
        Write-Warn "scripts/lib/sumela-registry.ps1 missing - memory plugins not registered (re-run bootstrap)"
    }
    elseif (-not (Test-SetupPath ".sumela/SKILL_REGISTRY.md")) {
        Write-Warn ".sumela/SKILL_REGISTRY.md not found - memory plugins not registered"
    }
    else {
        . $regLib
        $installRoot = (Get-Location -PSProvider FileSystem).ProviderPath
        foreach ($plugin in $PluginArray) {
            $plugin = $plugin.Trim()
            $skillPath = ".sumela/memory-plugins/$plugin/SKILL.md"
            if (-not (Test-SetupPath $skillPath)) { Write-Warn "Plugin SKILL.md not found: $skillPath"; continue }
            $res = Register-SumelaRegistryPlugin -Root $installRoot -Name $plugin
            if ($res.Code -eq 0) { Write-Ok "Registered plugin: $plugin" }
            elseif ($res.Code -eq 5) { Write-Info "Plugin already registered: $plugin - skipping" }   # the shipped registry may list it
            elseif ($res.Code -eq 3) { Write-Warn "Plugin $plugin not registered: its SKILL.md has no one-line frontmatter description" }
            elseif ($res.Code -eq 4) { Write-Warn "Plugin $plugin not registered: its name or description cannot be held by the registry ($($res.Message))" }
            elseif ($res.Code -eq 7) {
                Write-Ok "Registered plugin: $plugin"
                Write-Warn "Plugin ${plugin}: the provenance record (.sumela/.last-update.json) was not updated: $($res.Message)"
            }
            else { Write-Warn "Plugin $plugin not registered in .sumela/SKILL_REGISTRY.md: $($res.Message)" }
        }
    }
}

# =============================================================================
# 7b-memory. BRING UP THE MEMORY RUNTIME (auto-safe + confirm-invasive)
# =============================================================================
# Copying plugin files isn't enough - setup-memory.ps1 auto-installs the cheap deps
# (pip) and confirms-and-runs the invasive ones (start Qdrant via Docker, pull the
# Ollama model, install the graphify CLI), leaving no manual homework.
# It runs in a new process of the PowerShell that runs this script, never `pwsh` by name: a
# machine with only Windows PowerShell 5.1 has no pwsh, and a pwsh on PATH may be another version
# than the one the user chose. When it fails (exit not 0: no Python, say), setup says so and names
# the command that runs it again, then goes on: memory is optional, so this is a warning like the
# other optional parts' and setup's exit code stays as it was (setup.sh does the same).
if ($PluginArray.Count -gt 0 -and (Test-SetupPath "scripts/setup-memory.ps1") -and (-not $env:SUMELA_SKIP_MEMORY_SETUP)) {
    $memList = ($PluginArray | ForEach-Object { $_.Trim() }) -join ","
    Write-Info "Setting up the memory runtime (auto-installs safe deps; asks before invasive steps)..."
    $psExe = Get-PowerShellExe
    if ($NonInteractive) {
        & $psExe -File scripts/setup-memory.ps1 -Plugins $memList -NonInteractive
    } else {
        & $psExe -File scripts/setup-memory.ps1 -Plugins $memList
    }
    $memRc = $LASTEXITCODE
    if ($memRc -ne 0) {
        $memPs = if ([string]::Equals([string]$PSVersionTable.PSEdition, 'Core', [StringComparison]::Ordinal)) { 'pwsh' } else { 'powershell' }
        Write-Warn "Memory setup did not finish (setup-memory.ps1 exited $memRc). Run it again: $memPs -NoProfile -File scripts/setup-memory.ps1 -Plugins `"$memList`""
    }
}

# =============================================================================
# 7c. INSTALL GIT HOOKS (core.hooksPath - pre-commit validation + memory sync)
# =============================================================================
# Wired whenever the project is a git repo. Logic lives in Wire-GitHooks near the
# top (shared with the -HooksOnly path).
Wire-GitHooks

# =============================================================================
# 7d. GOVERNANCE - CODEOWNERS for the agent-control surface (team mode only)
# =============================================================================
if ($Governance -eq "team") {
    Write-Info "Ensuring CODEOWNERS covers the agent-control surface (team mode)..."
    $codeownersFile = ".github/CODEOWNERS"
    $codeownersMarker = "# SumelaOS agent-control surface"
    if ((Test-SetupPath $codeownersFile) -and (Test-Utf8Contains $codeownersFile $codeownersMarker)) {
        Write-Ok "CODEOWNERS already covers the agent-control surface"
    }
    else {
        if (-not (Test-SetupPath ".github")) { New-SetupDirectory ".github" }
        if ((Test-SetupPath $codeownersFile) -and ((New-Object IO.FileInfo (Get-SetupPath $codeownersFile)).Length -gt 0)) { Add-Utf8Line $codeownersFile "" }
        Add-Utf8Line $codeownersFile "$codeownersMarker $EmDash changes here alter every developer's agent."
        Add-Utf8Line $codeownersFile "# Replace @OWNER with your team/maintainer handle (e.g. @org/maintainers)."
        Add-Utf8Line $codeownersFile "/AGENTS.md                          @OWNER"
        Add-Utf8Line $codeownersFile "/.sumela/rules/                     @OWNER"
        Add-Utf8Line $codeownersFile "/.sumela/skills/                    @OWNER"
        Add-Utf8Line $codeownersFile "/.sumela/sumela-prompt.md           @OWNER"
        Add-Utf8Line $codeownersFile "/.sumela/RULE_REGISTRY.md           @OWNER"
        Add-Utf8Line $codeownersFile "/.sumela/SKILL_REGISTRY.md          @OWNER"
        Add-Utf8Line $codeownersFile "/.sumela/git-hooks/                 @OWNER"
        Add-Utf8Line $codeownersFile "/docs/second-brain/wiki/_SCHEMA.md  @OWNER"
        Write-Ok "CODEOWNERS updated ($codeownersFile) - replace @OWNER with your handle"
    }
}

# =============================================================================
# 7e. CI WORKFLOW - run validate-structure on push/PR (opt-in: -Ci / prompt)
# =============================================================================
if ($WithCi) {
    $ciFile = ".github/workflows/sumela-validate.yml"
    if (Test-SetupPath $ciFile) {
        Write-Ok "CI workflow already present ($ciFile)"
    }
    else {
        Write-Info "Adding CI validation workflow ($ciFile)..."
        if (-not (Test-SetupPath ".github/workflows")) { New-SetupDirectory ".github/workflows" }
        $ciContent = @'
name: SumelaOS Validate

# Enforces the SumelaOS structure contract on every push / PR. Mirrors
# scripts/validate-structure.sh - the same check the pre-commit hook runs locally.
# Not on GitHub? See docs/second-brain/ADOPTION_GUIDE.md for a GitLab / Azure equivalent.

on:
  push:
    branches: ["**"]
  pull_request:

permissions:
  contents: read

jobs:
  validate:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - name: Validate SumelaOS structure (+ unfilled placeholders)
        run: bash scripts/validate-structure.sh --check-placeholders
      - name: IDE mirror drift check (no-op unless .sumela/mirrors.conf lists mirrors)
        run: bash scripts/sync-mirrors.sh --check
      - name: Shell script syntax check
        run: |
          set -e
          # Every tracked shell script of the framework, then its hooks (they have no extension).
          git ls-files -z -- 'scripts/*.sh' '.sumela/*.sh' | xargs -0 -n1 bash -n
          for h in .sumela/git-hooks/*; do
            case "${h##*/}" in *.*) ;; *) bash -n "$h" ;; esac
          done
      - name: PowerShell script parse check
        shell: pwsh
        run: |
          # git ls-files: on Linux, Get-ChildItem -Recurse never enters a dot-directory such as .sumela/.
          $bad = 0
          git -c core.quotepath=off ls-files -- '*.ps1' | ForEach-Object {
            $file = Join-Path $PWD $_; $tokens = $null; $errs = $null
            [void][System.Management.Automation.Language.Parser]::ParseFile($file, [ref]$tokens, [ref]$errs)
            if ($errs) { Write-Host "::error::Parse errors in $file"; $errs | ForEach-Object { Write-Host "  $($_.Extent.StartLineNumber): $($_.Message)" }; $bad = 1 }
          }
          if ($bad) { exit 1 } else { Write-Host "PowerShell scripts parse clean." }
'@
        Write-Utf8Text $ciFile ($ciContent + [Environment]::NewLine)   # Set-Content -Value: the text and a newline
        Write-Ok "CI workflow added - GitHub Actions; delete it if you use other CI (GitLab/Azure: see ADOPTION_GUIDE)"
    }
}

# =============================================================================
# 7f. SYNC ORG-SHARED RULES (monorepo - no-op unless .sumela-shared/rules/ exists)
# =============================================================================
$syncShared = "scripts/sync-shared-rules.py"
if ((Test-SetupPath $syncShared) -and (Get-Command python3 -ErrorAction SilentlyContinue)) {
    $shrOut = & python3 $syncShared --check 2>&1 | Out-String
    if ($shrOut -notmatch 'no \.sumela-shared/rules') {
        Write-Info "Syncing org-shared rules from .sumela-shared/rules/ ..."
        & python3 $syncShared | ForEach-Object { Write-Host "  $_" }
        Write-Ok "Org-shared rules synced + registered (universal)."
    }
}

# =============================================================================
# 8. RUN VALIDATION
# =============================================================================
Write-Host ""
Write-Info "Running structure validation..."
Write-Host ""

# Check if bash is available (Git Bash, WSL, etc.)
$bashAvailable = $false
try {
    $null = Get-Command bash -ErrorAction Stop
    $bashAvailable = $true
} catch {
    $bashAvailable = $false
}

$ValidationFailed = $false
if ($bashAvailable) {
    & bash scripts/validate-structure.sh --check-placeholders --post-setup
    if ($LASTEXITCODE -eq 0) {
        Write-Host ""
        Write-Ok "Validation passed"
    }
    else {
        Write-Host ""
        Write-Warn "Validation had failures - review output above"
        $ValidationFailed = $true
    }
}
else {
    Write-Warn "bash not available - skipping validation. Run manually: bash scripts/validate-structure.sh --check-placeholders --post-setup"
}

# =============================================================================
# 9. SUMMARY
# =============================================================================
Write-Host ""
Write-Host "=== Setup Complete ===" -ForegroundColor White
Write-Host ""
Write-Host "  Project:    $ProjectName"
Write-Host "  Purpose:    $ProjectPurpose"
Write-Host "  Governance: $Governance"
Write-Host "  Stacks:     $(if ($StackArray.Count) { $StackArray -join ', ' } else { 'none' })"
Write-Host "  Rule variant: $RuleVariant"
Write-Host "  Plugins:    $(if ($PluginArray.Count) { $PluginArray -join ', ' } else { 'none' })"
Write-Host "  IDEs:       $(if ($IDEArray.Count) { $IDEArray -join ', ' } else { 'none' })"
Write-Host ""
Write-Host "  Files generated:"
Write-Host "    - AGENTS.md"
Write-Host "    - .sumela/RULE_REGISTRY.md"
Write-Host "    - .sumela/rules/ (stack-specific rules)"
if ($WikiPagesKept -gt 0) {
    Write-Host "    - docs/second-brain/wiki/ ($WikiPagesWritten written, $WikiPagesKept kept)"
} else {
    Write-Host "    - docs/second-brain/wiki/ ($WikiPagesWritten wiki pages)"
}
if ($IDEArray.Count) { Write-Host "    - IDE pointer files" }
if ($PluginArray.Count) { Write-Host "    - SKILL_REGISTRY.md (plugins appended)" }
if ($HooksWired) { Write-Host "    - git hooks wired (core.hooksPath = .sumela/git-hooks; pre-commit validation)" }
if ($Governance -eq "team") { Write-Host "    - .github/CODEOWNERS (agent-control surface - replace @OWNER)" }
if ($WithCi) { Write-Host "    - .github/workflows/sumela-validate.yml (CI structure check)" }
Write-Host ""
Write-Host "  Next steps:"
Write-Host "    1. Edit AGENTS.md - fill in project-specific commands and conventions"
Write-Host "    2. Edit .sumela/rules/*.md - customize stack standards"
Write-Host "    3. Edit docs/second-brain/wiki/active-project-context.md - add current sprint"
Write-Host "    4. Review .sumela/RULE_REGISTRY.md - adjust stack scopes if needed"
if ($PluginArray.Count) { Write-Host "    5. Install plugin dependencies: pip install -r .sumela/memory-plugins/*/requirements.txt" }
Write-Host ""

# Exit non-zero if our own validation failed (don't let "Setup Complete" mask a broken project).
if ($ValidationFailed) {
    Write-Err "Setup finished but structure validation FAILED - fix the issues listed above before committing (the pre-commit hook will otherwise block you)."
    exit 1
}
