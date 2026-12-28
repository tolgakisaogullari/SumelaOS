# tests/test_setup_encoding.ps1 - setup.ps1 and the scripts it ships beside it run on Windows
# PowerShell 5.1: UTF-8 without a BOM on every host, and no `pwsh` by name.
#
# Windows PowerShell 5.1's Get-Content, Set-Content, Add-Content, Select-String and Out-File
# use the ANSI code page. Once setup.ps1 became ASCII-only (so 5.1 can parse it), those cmdlets
# still wrote the text it builds itself in ANSI: the em dash of every marker landed as cp1252
# 0x97, a Turkish project name lost its letters to best-fit look-alikes, and validate's
# post-setup check could not find the .gitignore secret-files marker (follow-up B.1b).
#   t_scripts_are_ascii           setup.ps1, setup-memory.ps1, sync-mirrors.ps1,
#                                 lib/sumela-eol.ps1 and bootstrap.ps1 hold ASCII only (5.1 reads
#                                 a BOM-less script as ANSI)
#   t_no_ansi_file_io             no file read or write through those cmdlets or a > / >>
#                                 redirection in those three scripts (a redirection to $null and
#                                 a Select-String over piped strings are not file I/O), and no
#                                 call of pwsh or powershell by name
#   t_setup_writes_utf8           a whole setup.ps1 install with a non-ASCII project name and
#                                 domain, team mode and the CI workflow: every file it writes is
#                                 UTF-8 without a BOM, the markers carry the UTF-8 em dash, the
#                                 values keep their letters, template copies are byte for byte,
#                                 and a second run changes none of the appended files. Under pwsh 7
#                                 (UTF-8 by default) the child runs with 5.1's ANSI default
#                                 emulated (cp1252 through $PSDefaultParameterValues); under 5.1
#                                 the real default applies.
#   t_existing_files_keep_their_encoding  a .gitignore an earlier setup.ps1 wrote under 5.1 (its
#                                 markers' em dash as cp1252 0x97) gets no second copy of its
#                                 blocks, and a UTF-16 .gitattributes is appended to in UTF-16; the
#                                 LF pins, which git would not read in it, are not claimed written
#   t_memory_setup_runs_on_this_host  with a memory plugin selected, setup.ps1 runs
#                                 setup-memory.ps1 with the PowerShell running setup.ps1 (its
#                                 edition, from $PSHOME), never a `pwsh` found by name: a machine
#                                 with only Windows PowerShell 5.1 has none. A fake pwsh first on
#                                 PATH (with $PSHOME taken off it) must not run; a stub
#                                 setup-memory.ps1 records its host. A run that exits 0 is not
#                                 named as failed.
#   t_memory_setup_failure_is_named  a setup-memory.ps1 that exits 3: setup.ps1 says the memory
#                                 setup did not finish, names the command that runs it again on
#                                 this host, goes on, and exits as the run above did
#   t_memory_setup_bracketed_path  the real setup-memory.ps1 in a project whose path holds [ ]:
#                                 it finds the install, both plugins, a requirements file and the
#                                 registry (registers the plugins), also when the run starts in
#                                 this host's program directory as Windows PowerShell 5.1 starts
#                                 there (a shim started with -File)
#   t_setup_bracketed_path        setup.ps1 in a project whose path holds [ ]: the same output, exit
#                                 code and files as in one whose path does not, over two runs (the
#                                 second moves a dropped domain's rule, over a read-only one moved
#                                 there earlier the same day)
#   t_setup_dispatcher_from_a_drive  setup.ps1 -HooksOnly with SumelaOS's hook dispatcher, run from
#                                 a session whose location is a PowerShell drive: it registers and
#                                 refreshes the four hooks, a read-only one among them
#   t_bootstrap_bracketed_path    bootstrap.ps1 in a project whose path holds [ ] (git a stand-in
#                                 whose clone copies a small tree): every file and placeholder lands;
#                                 a second run replaces a file made read-only
#
# Keep this file ASCII-only: the non-ASCII fixture text is built from char codes.
# Run:  pwsh -NoProfile -File tests/test_setup_encoding.ps1   (or: powershell -NoProfile -File ...)
# Exit 0 = all assertions passed, 1 = a failure (printed above).

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$repoRoot = Split-Path -Parent $PSScriptRoot
$setupPs1 = Join-Path $repoRoot 'scripts/setup.ps1'
$setupMemoryPs1 = Join-Path $repoRoot 'scripts/setup-memory.ps1'
$syncMirrorsPs1 = Join-Path $repoRoot 'scripts/sync-mirrors.ps1'
$eolPs1 = Join-Path $repoRoot 'scripts/lib/sumela-eol.ps1'
$onWindows = [string]::Equals([string]$env:OS, 'Windows_NT', [StringComparison]::Ordinal)

$script:pass = 0
$script:fail = 0
function Ok([string]$m) { Write-Host "  PASS  $m"; $script:pass++ }
function Bad([string]$m) { Write-Host "  FAIL  $m"; $script:fail++ }
function Same([string]$label, $expected, $got) {
    if ([string]::Equals([string]$expected, [string]$got, [StringComparison]::Ordinal)) { Ok $label } else { Bad "$label (expected '$expected', got '$got')" }
}
$utf8 = New-Object System.Text.UTF8Encoding $false
$latin1 = [System.Text.Encoding]::GetEncoding(28591)
$hostExe = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
$EM = [string][char]0x2014
foreach ($n in @('GIT_DIR', 'GIT_WORK_TREE', 'GIT_COMMON_DIR', 'GIT_INDEX_FILE', 'GIT_PREFIX')) { [Environment]::SetEnvironmentVariable($n, [NullString]::Value) }
[Environment]::SetEnvironmentVariable('SUMELA_SKIP_MEMORY_SETUP', '1')

# A file's bytes as a string of the same length (one char per byte), for byte searches.
function Get-ByteText([string]$Path) { return $latin1.GetString([IO.File]::ReadAllBytes($Path)) }
function Get-Utf8ByteText([string]$Text) { return $latin1.GetString($utf8.GetBytes($Text)) }
function Test-HasUtf8([string]$Path, [string]$Text) { return ((Get-ByteText $Path).IndexOf((Get-Utf8ByteText $Text), [StringComparison]::Ordinal) -ge 0) }
function Test-Bom([string]$Path) {
    $b = [IO.File]::ReadAllBytes($Path)
    return ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF)
}
function tgit {
    $ErrorActionPreference = 'Continue'
    $out = & git @args 2>&1
    if ($LASTEXITCODE -ne 0) { throw "git $($args -join ' ') failed: $out" }
    return $out
}
function Invoke-Child([string]$Exe, [string[]]$ArgList, [string]$Dir, [hashtable]$Env = @{}) {
    # Arguments here hold no double quote (one with a space is quoted). stdin is closed at once,
    # so a prompt fails fast.
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Exe
    $psi.Arguments = [string]::Join(' ', @($ArgList | ForEach-Object { if ($_.IndexOf(' ') -ge 0) { '"' + $_ + '"' } else { $_ } }))
    foreach ($k in $Env.Keys) {
        if ($null -eq $Env[$k]) { [void]$psi.EnvironmentVariables.Remove([string]$k) } else { $psi.EnvironmentVariables[[string]$k] = [string]$Env[$k] }
    }
    $psi.WorkingDirectory = $Dir
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = $utf8
    $psi.StandardErrorEncoding = $utf8
    $p = [System.Diagnostics.Process]::Start($psi)
    $o = $p.StandardOutput.ReadToEndAsync()
    $e = $p.StandardError.ReadToEndAsync()
    $p.StandardInput.Close()
    $p.WaitForExit()
    return [pscustomobject]@{ Code = $p.ExitCode; Out = $o.Result.Replace([string][char]13, ''); Err = $e.Result }
}
function Remove-Tree([string]$Path) {
    if (-not [IO.Directory]::Exists($Path)) { return }
    foreach ($f in [IO.Directory]::GetFiles($Path, '*', [IO.SearchOption]::AllDirectories)) { [IO.File]::SetAttributes($f, [IO.FileAttributes]::Normal) }
    try { [IO.Directory]::Delete($Path, $true) } catch { Write-Host "  NOTE  could not remove $Path ($($_.Exception.Message))" }
}

# A project as bootstrap.sh lays it out: the framework's files from this working tree (the current
# setup.ps1, not the last commit's), in a fresh git repository.
function New-Project([string]$Dir) {
    [void][IO.Directory]::CreateDirectory($Dir)
    $paths = @(tgit -C $repoRoot -c core.quotePath=false ls-files -c -o --exclude-standard -- .sumela scripts AGENTS.md.template CLAUDE.md.template `
        .clinerules.template .cursor .kilocode .trae .opencode docs/second-brain/template)
    foreach ($p in $paths) {
        $src = Join-Path $repoRoot ([string]$p)
        if (-not [IO.File]::Exists($src)) { continue }
        $dst = Join-Path $Dir ([string]$p)
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dst))
        [IO.File]::Copy($src, $dst, $true)
    }
    tgit -C $Dir init -q | Out-Null
    tgit -C $Dir config user.email t@example.com | Out-Null
    tgit -C $Dir config user.name Test | Out-Null
    tgit -C $Dir config core.autocrlf false | Out-Null
    tgit -C $Dir add -A | Out-Null
    tgit -C $Dir -c core.hooksPath=no-hooks commit -qm vendor | Out-Null
    return $Dir
}

# The file I/O findings in one script, from its syntax tree (comments and strings never match).
function Get-FileIoFindings([string]$File) {
    $tokens = $null; $errs = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($File, [ref]$tokens, [ref]$errs)
    $found = New-Object System.Collections.Generic.List[string]
    $cmdlets = @('Get-Content', 'Set-Content', 'Add-Content', 'Out-File', 'Tee-Object', 'Export-Csv', 'Import-Csv',
        'Export-Clixml', 'Import-Clixml', 'gc', 'sc', 'ac', 'cat', 'type')
    foreach ($c in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true)) {
        $name = $c.GetCommandName()
        if (-not $name) { continue }
        $name = $name.Substring($name.LastIndexOf('\') + 1)
        $params = @($c.CommandElements | Where-Object { $_ -is [System.Management.Automation.Language.CommandParameterAst] } | ForEach-Object { $_.ParameterName })
        $where = "$([IO.Path]::GetFileName($File)):$($c.Extent.StartLineNumber)"
        if ($cmdlets -contains $name) { $found.Add("$where $name"); continue }
        if (@('pwsh', 'pwsh.exe', 'powershell', 'powershell.exe') -contains $name) { $found.Add("$where $name called by name"); continue }
        if ($name -eq 'New-Item' -and ($params -contains 'Value')) { $found.Add("$where New-Item -Value"); continue }
        if ($name -eq 'Select-String') {
            # Over piped strings it reads no file; first in its pipeline (or given -Path) it does.
            $first = ($c.Parent -is [System.Management.Automation.Language.PipelineAst]) -and ($c.Parent.PipelineElements[0] -eq $c)
            if (($params -contains 'Path') -or ($params -contains 'LiteralPath') -or ($first -and -not ($params -contains 'InputObject'))) { $found.Add("$where Select-String on a file") }
        }
    }
    foreach ($r in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FileRedirectionAst] }, $true)) {
        $loc = $r.Location
        if (($loc -is [System.Management.Automation.Language.VariableExpressionAst]) -and ($loc.VariablePath.UserPath -eq 'null')) { continue }
        $found.Add("$([IO.Path]::GetFileName($File)):$($r.Extent.StartLineNumber) redirection to $($loc.Extent.Text)")
    }
    return ,$found
}

$work = Join-Path ([IO.Path]::GetTempPath()) ('sumela-setup-enc-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($work)
$work = (Resolve-Path -LiteralPath $work).ProviderPath
Write-Host "setup.ps1 text encoding ($($PSVersionTable.PSEdition) $($PSVersionTable.PSVersion), culture $([System.Globalization.CultureInfo]::CurrentCulture.Name))"
try {
    # -----------------------------------------------------------------------------------------
    Write-Host '== t_scripts_are_ascii'
    foreach ($f in @($setupPs1, $setupMemoryPs1, $syncMirrorsPs1, $eolPs1, (Join-Path $repoRoot 'scripts/bootstrap.ps1'))) {
        $hi = 0
        foreach ($b in [IO.File]::ReadAllBytes($f)) { if ($b -gt 127) { $hi++ } }
        Same "$([IO.Path]::GetFileName($f)) holds no byte above 127" 0 $hi
    }

    # -----------------------------------------------------------------------------------------
    Write-Host '== t_no_ansi_file_io'
    foreach ($f in @($setupPs1, $setupMemoryPs1, $syncMirrorsPs1, $eolPs1)) {
        $found = Get-FileIoFindings $f
        if ($found.Count -eq 0) { Ok "$([IO.Path]::GetFileName($f)): every file read and write goes through [IO.File] (UTF-8), and no PowerShell is called by name" }
        else {
            Bad "$([IO.Path]::GetFileName($f)): $($found.Count) file read(s) or write(s) through a cmdlet that uses ANSI on Windows PowerShell 5.1, or a PowerShell called by name"
            foreach ($x in ($found | Select-Object -First 12)) { Write-Host "        $x" }
        }
    }
    # The check bites: a planted Add-Content, a file Select-String and a redirection are found.
    $planted = Join-Path $work 'planted.ps1'
    [IO.File]::WriteAllText($planted, ("Add-Content .gitignore 'x'`n" + "if (Select-String -Path a -Pattern b -Quiet) { }`n" +
        "'x' | Select-String 'y'`n" + "& git status > out.txt`n" + "& git status 2>`$null`n" + "& pwsh -File x.ps1`n" + "& `$exe -File x.ps1`n"), $utf8)
    Same 'the check finds a planted Add-Content, a file Select-String, a redirection and a pwsh by name (and nothing else)' 4 (Get-FileIoFindings $planted).Count

    # -----------------------------------------------------------------------------------------
    Write-Host '== t_setup_writes_utf8'
    $fx = New-Project (Join-Path $work 'project')

    # The child: setup.ps1 with a Turkish project name and domain (handed over in the environment,
    # which carries them intact on every host). Under pwsh 7 it runs with Windows PowerShell 5.1's
    # ANSI default for the text cmdlets emulated.
    $name = 'Proje ' + [char]0x015E + [char]0x0131 + [char]0x011F + [char]0x00FC + ' ' + $EM + ' demo'
    $domain = [string][char]0x00D6 + 'deme'
    $childEnv = @{ SETUP_TEST_PROJECT = $name; SETUP_TEST_DOMAIN = $domain; QDRANT_HOST = '127.0.0.1'; QDRANT_PORT = '1' }
    $wrapper = Join-Path $work 'run-setup.ps1'
    $wrapperText = @(
        'param([string]$Setup)'
        'if ($PSVersionTable.PSVersion.Major -ge 6) {'
        '    $ansi = [Text.Encoding]::GetEncoding(1252)'
        '    foreach ($k in @(''Get-Content:Encoding'', ''Set-Content:Encoding'', ''Add-Content:Encoding'', ''Select-String:Encoding'', ''Out-File:Encoding'')) { $global:PSDefaultParameterValues[$k] = $ansi }'
        '}'
        '& $Setup -NonInteractive -ProjectName $env:SETUP_TEST_PROJECT -Governance team -Domains $env:SETUP_TEST_DOMAIN -IDEs claude -Stacks backend -Ci'
        'exit $LASTEXITCODE'
    ) -join "`n"
    [IO.File]::WriteAllText($wrapper, $wrapperText + "`n", $utf8)
    $sp = Join-Path $fx 'scripts/setup.ps1'
    $dates = @(Get-Date -Format 'yyyy-MM-dd')
    $r = Invoke-Child -Exe $hostExe -ArgList @('-NoProfile', '-NonInteractive', '-File', $wrapper, '-Setup', $sp) -Dir $fx -Env $childEnv
    $dates += (Get-Date -Format 'yyyy-MM-dd')
    if ($r.Out.IndexOf('Ensuring .gitattributes union-merge', [StringComparison]::Ordinal) -lt 0) {
        Bad "setup.ps1 stopped before it wrote .gitattributes (exit $($r.Code)): $($r.Err.Trim())"
        Write-Host ($r.Out.Split([char]10) | Select-Object -Last 15 | Out-String)
    } else {
        Ok "setup.ps1 ran through its file writes (exit $($r.Code))"
        if ($r.Code -ne 0) { Write-Host "  NOTE  setup.ps1 exited $($r.Code): $(@($r.Out.Split([char]10) | Where-Object { $_ -match 'FAIL|ERROR' }) -join ' | ')" }
        $written = @('AGENTS.md', 'CLAUDE.md', '.sumela/RULE_REGISTRY.md', '.sumela/rules/backend_standards.md',
            '.sumela/rules/operational_excellence_maintenance.md', '.sumela/rules/domains/odeme.md', '.gitignore', '.gitattributes',
            '.github/CODEOWNERS', '.github/workflows/sumela-validate.yml', 'docs/second-brain/wiki/_SCHEMA.md', 'docs/second-brain/wiki/_LOG.md')
        $missing = @($written | Where-Object { -not [IO.File]::Exists((Join-Path $fx $_)) })
        Same 'setup.ps1 wrote every file this case reads' '' ($missing -join ' ')
        $boms = @($written | Where-Object { [IO.File]::Exists((Join-Path $fx $_)) -and (Test-Bom (Join-Path $fx $_)) })
        Same '...none of them starts with a BOM' '' ($boms -join ' ')
        $p = Join-Path $fx 'AGENTS.md'
        if ([IO.File]::Exists($p) -and (Test-HasUtf8 $p $name)) { Ok 'AGENTS.md: the project name keeps its letters, as UTF-8' }
        else { Bad 'AGENTS.md: the project name keeps its letters, as UTF-8' }
        $p = Join-Path $fx 'CLAUDE.md'
        if ([IO.File]::Exists($p) -and (Test-HasUtf8 $p $name)) { Ok 'CLAUDE.md: the project name, as UTF-8' } else { Bad 'CLAUDE.md: the project name, as UTF-8' }
        $p = Join-Path $fx '.sumela/rules/domains/odeme.md'
        if ([IO.File]::Exists($p) -and (Test-HasUtf8 $p $domain)) { Ok 'the domain rule: the domain name, as UTF-8' } else { Bad 'the domain rule: the domain name, as UTF-8' }
        $p = Join-Path $fx '.sumela/RULE_REGISTRY.md'
        if ([IO.File]::Exists($p) -and (Test-HasUtf8 $p ('includes the ' + $domain + ' domain ' + $EM + ' business rules'))) { Ok 'RULE_REGISTRY.md: the domain entry and its em dash, as UTF-8' }
        else { Bad 'RULE_REGISTRY.md: the domain entry and its em dash, as UTF-8' }
        foreach ($m in @(
                @('.gitignore', 'runtime artifacts', ('# SumelaOS ' + $EM + ' per-developer / runtime artifacts (never commit)')),
                @('.gitignore', 'secret files', ('# SumelaOS ' + $EM + ' common secret files')),
                @('.gitattributes', 'append-only ledger', ('# SumelaOS ' + $EM + ' append-only ledger: concurrent log appends')),
                @('.gitattributes', 'LF line ends', ('# SumelaOS ' + $EM + ' LF line ends for framework files')),
                @('.github/CODEOWNERS', 'agent-control surface', ('# SumelaOS agent-control surface ' + $EM + ' changes here')))) {
            $p = Join-Path $fx $m[0]
            if ([IO.File]::Exists($p) -and (Test-HasUtf8 $p $m[2])) { Ok "$($m[0]): the $($m[1]) marker, its em dash in UTF-8" }
            else { Bad "$($m[0]): the $($m[1]) marker, its em dash in UTF-8" }
        }
        foreach ($t in @('_SCHEMA.md', '_improvement-queue/README.md')) {
            $a = Join-Path $fx "docs/second-brain/template/wiki/$t"; $b = Join-Path $fx "docs/second-brain/wiki/$t"
            if ([IO.File]::Exists($b) -and [string]::Equals((Get-ByteText $a), (Get-ByteText $b), [StringComparison]::Ordinal)) { Ok "wiki/$t is its template, byte for byte (non-ASCII text included)" }
            else { Bad "wiki/$t is its template, byte for byte" }
        }
        $tpl = Join-Path $fx '.sumela/rules/templates/backend_standards.md.best-practice'; $out = Join-Path $fx '.sumela/rules/backend_standards.md'
        if ([IO.File]::Exists($out)) {
            $got = Get-ByteText $out
            $hit = @($dates | Where-Object { [string]::Equals($latin1.GetString($utf8.GetBytes($utf8.GetString([IO.File]::ReadAllBytes($tpl)).Replace('{{date_created}}', $_))), $got, [StringComparison]::Ordinal) })
            if ($hit.Count -gt 0) { Ok 'backend_standards.md is its template with the date filled in, every other byte kept' }
            else { Bad 'backend_standards.md is its template with the date filled in, every other byte kept' }
        }
        $p = Join-Path $fx '.gitattributes'
        $list = Join-Path $repoRoot 'scripts/lib/sumela-gitattributes.list'
        if (-not [IO.File]::Exists($list)) { Bad 'scripts/lib/sumela-gitattributes.list exists' }
        elseif (-not [IO.File]::Exists($p)) { Bad 'setup.ps1 wrote .gitattributes' }
        else {
            $have = @($utf8.GetString([IO.File]::ReadAllBytes($p)).Replace([string][char]13, '').Split([char]10))
            $want = @([IO.File]::ReadAllLines($list) | Where-Object { $_ -notmatch '^\s*(#|$)' })
            $bad = @($want | Where-Object { $ln = $_; @($have | Where-Object { [string]::Equals($_, $ln, [StringComparison]::Ordinal) }).Count -ne 1 })
            Same ".gitattributes: each of the $($want.Count) LF lines once" '' ($bad -join ' | ')
            $attr = @(tgit -C $fx check-attr eol -- scripts/update.sh .sumela/git-hooks/pre-commit) -join ' '
            Same '...git check-attr: a framework script and a hook are eol=lf' 'scripts/update.sh: eol: lf .sumela/git-hooks/pre-commit: eol: lf' $attr
        }

        # A second run: every appended file stays as it is (each marker is found again).
        $keep = @('.gitignore', '.gitattributes', '.github/CODEOWNERS') | Where-Object { [IO.File]::Exists((Join-Path $fx $_)) }
        $before = @{}
        foreach ($k in $keep) { $before[$k] = Get-ByteText (Join-Path $fx $k) }
        $r2 = Invoke-Child -Exe $hostExe -ArgList @('-NoProfile', '-NonInteractive', '-File', $wrapper, '-Setup', $sp) -Dir $fx -Env $childEnv
        $changed = @($keep | Where-Object { -not [string]::Equals($before[$_], (Get-ByteText (Join-Path $fx $_)), [StringComparison]::Ordinal) })
        Same "a second run changes none of $($keep -join ', ')" '' ($changed -join ' ')
        Same '...and its closing validation passes as the first one did' $r.Code $r2.Code
    }

    # -----------------------------------------------------------------------------------------
    Write-Host '== t_existing_files_keep_their_encoding'
    $fx = New-Project (Join-Path $work 'legacy')
    $cp = [Text.Encoding]::GetEncoding(1252)
    $giOld = '# SumelaOS ' + $EM + ' per-developer / runtime artifacts (never commit)' + "`r`n" + '.sumela/local.md' + "`r`n" + "`r`n" +
        '# SumelaOS ' + $EM + ' common secret files (never commit; see .sumela/rules/security_protocol.md)' + "`r`n" + '.env' + "`r`n"
    [IO.File]::WriteAllBytes((Join-Path $fx '.gitignore'), $cp.GetBytes($giOld))
    $u16 = New-Object System.Text.UnicodeEncoding($false, $true)
    [IO.File]::WriteAllBytes((Join-Path $fx '.gitattributes'), [byte[]]($u16.GetPreamble() + $u16.GetBytes('*.png binary' + "`r`n")))
    $r = Invoke-Child -Exe $hostExe -ArgList @('-NoProfile', '-NonInteractive', '-File', (Join-Path $fx 'scripts/setup.ps1'), '-NonInteractive', '-ProjectName', 'Legacy', '-IDEs', 'claude') -Dir $fx -Env @{ QDRANT_HOST = '127.0.0.1'; QDRANT_PORT = '1' }
    if ($r.Out.IndexOf('Ensuring .gitattributes union-merge', [StringComparison]::Ordinal) -lt 0) { Bad "setup.ps1 reached its .gitattributes step (exit $($r.Code)): $($r.Err.Trim())" }
    else {
        $gi = $cp.GetString([IO.File]::ReadAllBytes((Join-Path $fx '.gitignore')))
        $n1 = ([regex]::Matches($gi, 'per-developer / runtime artifacts')).Count
        $n2 = ([regex]::Matches($gi, 'common secret files')).Count
        Same '.gitignore with cp1252 markers: neither block is appended again' '1 1' "$n1 $n2"
        $b = [IO.File]::ReadAllBytes((Join-Path $fx '.gitattributes'))
        $t = $u16.GetString($b, 2, $b.Length - 2)
        $okU16 = ($b.Length % 2 -eq 0) -and $t.StartsWith('*.png binary', [StringComparison]::Ordinal) -and
            ($t.IndexOf('docs/second-brain/wiki/_LOG.md merge=union', [StringComparison]::Ordinal) -ge 0) -and
            ($t.IndexOf('docs/second-brain/wiki/** text=auto eol=lf', [StringComparison]::Ordinal) -ge 0) -and ($t.IndexOf([char]0xFFFD) -lt 0)
        if ($okU16) { Ok 'a UTF-16 .gitattributes stays UTF-16, the lines appended to it readable' } else { Bad 'a UTF-16 .gitattributes stays UTF-16, the lines appended to it readable' }
        if ($r.Out.IndexOf('[WARN] the line-ending rules were not added to .gitattributes: refused, nothing was changed: .gitattributes holds NUL bytes (UTF-16?)', [StringComparison]::Ordinal) -ge 0) { Ok '...git reads no rule in it, so setup says the LF pins were not added, and why' } else { Bad '...git reads no rule in it, so setup says the LF pins were not added, and why' }
    }

    # -----------------------------------------------------------------------------------------
    Write-Host '== t_memory_setup_runs_on_this_host'
    $fx = New-Project (Join-Path $work 'host')
    # The stub records the PowerShell it runs on and what it was given.
    $stub = @(
        'param([string]$Plugins, [switch]$NonInteractive)'
        '$exe = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName'
        '$line = [string]::Join(''|'', @([string]$PSVersionTable.PSEdition, $exe, $Plugins, [string][bool]$NonInteractive))'
        '[IO.File]::WriteAllText((Join-Path (Get-Location).Path ''memory-ran.txt''), $line)'
        'exit 0'
    ) -join "`n"
    [IO.File]::WriteAllText((Join-Path $fx 'scripts/setup-memory.ps1'), $stub + "`n", $utf8)
    # A fake pwsh first on PATH: what a by-name call finds (on a 5.1-only machine, nothing at all).
    $fake = Join-Path $work 'fake-bin'
    [void][IO.Directory]::CreateDirectory($fake)
    $fakeMark = Join-Path $work 'fake-pwsh-ran.txt'
    if ($onWindows) {
        [IO.File]::WriteAllText((Join-Path $fake 'pwsh.cmd'), "@echo fake> `"%FAKE_MARK%`"`r`n@exit /b 97`r`n", $latin1)
    } else {
        [IO.File]::WriteAllText((Join-Path $fake 'pwsh'), "#!/bin/sh`necho fake > `"`$FAKE_MARK`"`nexit 97`n", $latin1)
        & chmod +x (Join-Path $fake 'pwsh')
    }
    $hostEnv = @{ PATH = $fake + [IO.Path]::PathSeparator + $env:PATH; FAKE_MARK = $fakeMark; SUMELA_SKIP_MEMORY_SETUP = $null;
        QDRANT_HOST = '127.0.0.1'; QDRANT_PORT = '1' }
    # pwsh 7 puts its own $PSHOME first on PATH as it starts, so `pwsh` by name would find itself
    # there. The wrapper takes $PSHOME off PATH again before it runs setup.ps1: PATH is then what a
    # machine without that PowerShell on PATH has, and the fake pwsh is the first one found.
    $hostWrapper = Join-Path $work 'run-setup-host.ps1'
    $hostWrapperText = @(
        'param([string]$Setup)'
        '$sep = [IO.Path]::PathSeparator'
        '$own = [IO.Path]::GetFullPath($PSHOME).TrimEnd([char]92, [char]47)'
        '$keep = @($env:PATH.Split($sep) | Where-Object { $d = $_; try { $d -and -not [string]::Equals([IO.Path]::GetFullPath($d).TrimEnd([char]92, [char]47), $own, [StringComparison]::OrdinalIgnoreCase) } catch { $true } })'
        '$env:PATH = [string]::Join([string]$sep, $keep)'
        '& $Setup -NonInteractive -ProjectName HostProbe -Plugins qdrant-session-memory -IDEs claude'
        'exit $LASTEXITCODE'
    ) -join "`n"
    [IO.File]::WriteAllText($hostWrapper, $hostWrapperText + "`n", $utf8)
    $r = Invoke-Child -Exe $hostExe -ArgList @('-NoProfile', '-NonInteractive', '-File', $hostWrapper, '-Setup', (Join-Path $fx 'scripts/setup.ps1')) -Dir $fx -Env $hostEnv
    if ($r.Out.IndexOf('Setting up the memory runtime', [StringComparison]::Ordinal) -lt 0) {
        Bad "setup.ps1 reached its memory step (exit $($r.Code)): $($r.Err.Trim())"
    } else {
        Same 'a pwsh found by name never runs' $false ([IO.File]::Exists($fakeMark))
        $ran = Join-Path $fx 'memory-ran.txt'
        if (-not [IO.File]::Exists($ran)) { Bad "setup-memory.ps1 ran (exit $($r.Code)): $($r.Err.Trim())" }
        else {
            $f = [IO.File]::ReadAllText($ran).Split('|')
            Same 'setup-memory.ps1 ran on the edition running setup.ps1' ([string]$PSVersionTable.PSEdition) $f[0]
            $dir = [IO.Path]::GetDirectoryName($f[1])
            Same '...from its $PSHOME' ([IO.Path]::GetFullPath($PSHOME).TrimEnd([IO.Path]::DirectorySeparatorChar)) ([IO.Path]::GetFullPath($dir).TrimEnd([IO.Path]::DirectorySeparatorChar))
            Same '...with the plugins and -NonInteractive' 'qdrant-session-memory|True' ($f[2] + '|' + $f[3])
        }
        if ($r.Out.IndexOf('Wiring git hooks', [StringComparison]::Ordinal) -ge 0) { Ok 'setup.ps1 goes on after the memory step' } else { Bad "setup.ps1 goes on after the memory step (exit $($r.Code))" }
        if ($r.Out.IndexOf('Memory setup did not finish', [StringComparison]::Ordinal) -lt 0) { Ok '...and says nothing of it when it exits 0' } else { Bad '...and says nothing of it when it exits 0' }
    }
    $okCode = $r.Code

    # -----------------------------------------------------------------------------------------
    Write-Host '== t_memory_setup_failure_is_named'
    # setup-memory.ps1 exits 3 (a stub): setup.ps1 says the memory setup did not finish, names the
    # command that runs it again on this host, and goes on; its exit code is the one the same run
    # gets when the memory setup succeeds (above).
    $fx = New-Project (Join-Path $work 'memfail')
    [IO.File]::WriteAllText((Join-Path $fx 'scripts/setup-memory.ps1'), ('param([string]$Plugins, [switch]$NonInteractive)' + "`n" + 'exit 3' + "`n"), $utf8)
    $r = Invoke-Child -Exe $hostExe -ArgList @('-NoProfile', '-NonInteractive', '-File', $hostWrapper, '-Setup', (Join-Path $fx 'scripts/setup.ps1')) -Dir $fx -Env $hostEnv
    $rerun = if ([string]::Equals([string]$PSVersionTable.PSEdition, 'Core', [StringComparison]::Ordinal)) { 'pwsh' } else { 'powershell' }
    $want = '[WARN] Memory setup did not finish (setup-memory.ps1 exited 3). Run it again: ' + $rerun + ' -NoProfile -File scripts/setup-memory.ps1 -Plugins "qdrant-session-memory"'
    if ($r.Out.IndexOf($want, [StringComparison]::Ordinal) -ge 0) { Ok 'a failed memory setup is named, with the command that runs it again' }
    else { Bad "a failed memory setup is named, with the command that runs it again (exit $($r.Code)): $(@($r.Out.Split([char]10) | Where-Object { $_ -match 'emory' }) -join ' | ')" }
    if ($r.Out.IndexOf('Wiring git hooks', [StringComparison]::Ordinal) -ge 0) { Ok '...setup.ps1 goes on' } else { Bad "...setup.ps1 goes on (exit $($r.Code))" }
    Same '...and its exit code is the one a run whose memory setup succeeds gets' $okCode $r.Code

    # -----------------------------------------------------------------------------------------
    Write-Host '== t_memory_setup_bracketed_path'
    # The real setup-memory.ps1 finds an install whose path holds [ ] (a cmdlet's -Path reads [1]
    # as a wildcard), the plugins, their requirements files and the registry under it, also when
    # the run starts where Windows PowerShell 5.1 starts in such a directory (its own program
    # directory; simulated by a shim started with -File, so the command line names
    # setup-memory.ps1). On the 5.1 lane this case failed while setup-memory.ps1 tested paths
    # relative to the install with -LiteralPath, which 5.1 does not find under [ ]. Ollama and
    # Qdrant are pointed at a closed port; the requirements files are empty, so pip installs
    # nothing (it may also be missing or refuse: either outcome shows the file was found).
    $shim = Join-Path $work 'start-elsewhere.ps1'
    [IO.File]::WriteAllText($shim, ('param([string]$Script, [string]$Location)' + "`n" + 'Set-Location -LiteralPath $Location' + "`n" + '& $Script @args' + "`n" + 'exit $LASTEXITCODE' + "`n"), $utf8)
    $memEnv = @{ QDRANT_HOST = '127.0.0.1'; QDRANT_PORT = '1'; OLLAMA_HOST = '127.0.0.1:1' }
    $hostDir = [IO.Path]::GetDirectoryName($hostExe)
    foreach ($how in @('started there', 'as 5.1 starts there')) {
        $fx = Join-Path $work ('br[1]/' + $how.Replace(' ', '-').Replace('.', ''))
        foreach ($f in @('scripts/setup-memory.ps1', 'scripts/lib/sumela-registry.ps1', 'scripts/lib/sumela-provenance.ps1', 'scripts/lib/sumela-state.ps1')) {
            $dst = Join-Path $fx $f
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dst))
            [IO.File]::Copy((Join-Path $repoRoot $f), $dst, $true)
        }
        foreach ($pn in @('qdrant-session-memory', 'graphify-code-graph')) {
            $plug = Join-Path $fx ".sumela/memory-plugins/$pn"
            [void][IO.Directory]::CreateDirectory($plug)
            [IO.File]::WriteAllText((Join-Path $plug 'SKILL.md'), ("---`nname: $pn`ndescription: Use when a session needs $pn.`n---`n`n# Memory`n"), $utf8)
            [IO.File]::WriteAllText((Join-Path $plug 'requirements.txt'), '', $utf8)
        }
        [IO.File]::WriteAllText((Join-Path $fx '.sumela/SKILL_REGISTRY.md'), ("<skills_system priority=`"1`">`n<available_skills>`n`n</available_skills>`n</skills_system>`n"), $utf8)
        $sm = Join-Path $fx 'scripts/setup-memory.ps1'
        if ($how -eq 'started there') { $a = @('-NoProfile', '-NonInteractive', '-File', $sm) } else { $a = @('-NoProfile', '-NonInteractive', '-File', $shim, $sm, $hostDir) }
        $r = Invoke-Child -Exe $hostExe -ArgList ($a + @('-Plugins', 'qdrant-session-memory,graphify-code-graph', '-NonInteractive')) -Dir $fx -Env $memEnv
        $label = "setup-memory.ps1 in a path with [ ], $($how)"
        Same "${label}: exit 0" 0 $r.Code
        if ($r.Out.Replace('\', '/').IndexOf(('SumelaOS memory setup  (' ), [StringComparison]::Ordinal) -ge 0 -and
            $r.Out.Replace('\', '/').IndexOf(('/br[1]/' + $how.Replace(' ', '-').Replace('.', '') + ')'), [StringComparison]::Ordinal) -ge 0) { Ok '...the install is found' }
        else { Bad "...the install is found: $($r.Out.Trim()) $($r.Err.Trim())" }
        foreach ($pn in @('qdrant-session-memory', 'graphify-code-graph')) {
            if ($r.Out.IndexOf("Registered $pn in SKILL_REGISTRY.md", [StringComparison]::Ordinal) -ge 0) { Ok "...the plugin $pn is found and registered" }
            else { Bad "...the plugin $pn is found and registered: $($r.Out.Trim())" }
        }
        if ($r.Out.IndexOf('Qdrant session memory', [StringComparison]::Ordinal) -ge 0) { Ok '...its section runs' } else { Bad '...its section runs' }
        $reqSeen = ($r.Out.IndexOf('Python deps installed (', [StringComparison]::Ordinal) -ge 0) -or ($r.Out.IndexOf('pip install failed - run: ', [StringComparison]::Ordinal) -ge 0)
        if ($reqSeen) { Ok '...its requirements file is found' } else { Bad "...its requirements file is found: $($r.Out.Trim())" }
        if ($r.Out.IndexOf('Graphify code graph', [StringComparison]::Ordinal) -ge 0) { Ok '...the graphify section runs' } else { Bad '...the graphify section runs' }
    }

    # -----------------------------------------------------------------------------------------
    Write-Host '== t_setup_bracketed_path'
    # setup.ps1 in a project whose path holds [ ] does what it does in one whose path does not: the
    # same output, exit code and files. A cmdlet's -Path reads [ ] in a path as a wildcard on every
    # host (setup.ps1 reported the lists under scripts/lib/ missing, and the closing validation
    # failed), and Windows PowerShell 5.1 does not find a relative -LiteralPath under [ ]. Team
    # mode, two domains, two IDEs, a plugin and the CI workflow; a second run with one domain
    # moves the dropped domain's rule to .sumela/_migration/ in both. There a read-only copy of
    # that rule, moved there earlier the same day, is replaced, as Move-Item -Force replaced it
    # (only Windows refuses to delete a read-only file, so only there does this case bite).
    $pair = @((New-Project (Join-Path $work 'brset/plain')), (New-Project (Join-Path $work 'brset/br[1]')))
    $today = ''
    $setupRuns = @(
        @('-NonInteractive', '-ProjectName', 'Bracket', '-Governance', 'team', '-Domains', 'billing,auth', '-IDEs', 'claude,cursor', '-Plugins', 'qdrant-session-memory', '-Ci'),
        @('-NonInteractive', '-ProjectName', 'Bracket', '-Governance', 'team', '-Domains', 'billing', '-IDEs', 'claude,cursor', '-Plugins', 'qdrant-session-memory', '-Ci'))
    $n = 0
    foreach ($ra in $setupRuns) {
        $n++
        $res = @()
        if ($n -eq 2) {
            $today = Get-Date -Format 'yyyy-MM-dd'
            foreach ($fx in $pair) {
                $q = Join-Path $fx ".sumela/_migration/domains-$today/auth.md"
                [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($q))
                [IO.File]::WriteAllText($q, "old`n", $utf8)
                [IO.File]::SetAttributes($q, [IO.FileAttributes]::ReadOnly)
            }
        }
        foreach ($fx in $pair) {
            $r = Invoke-Child -Exe $hostExe -ArgList (@('-NoProfile', '-NonInteractive', '-File', (Join-Path $fx 'scripts/setup.ps1')) + $ra) -Dir $fx -Env @{ QDRANT_HOST = '127.0.0.1'; QDRANT_PORT = '1' }
            $files = @([IO.Directory]::GetFiles($fx, '*', [IO.SearchOption]::AllDirectories) | ForEach-Object { $_.Substring($fx.Length).Replace('\', '/') } |
                Where-Object { -not $_.StartsWith('/.git/', [StringComparison]::Ordinal) })
            [Array]::Sort($files, [StringComparer]::Ordinal)
            $res += [pscustomobject]@{ Code = $r.Code; Out = $r.Out.Replace('\', '/').Replace($fx.Replace('\', '/'), '<project>'); Files = [string]::Join("`n", $files) }
        }
        Same "run ${n}: setup.ps1 under [ ] exits as it does elsewhere" $res[0].Code $res[1].Code
        $want = $res[0].Out.Split([char]10); $got = $res[1].Out.Split([char]10); $diff = ''
        for ($k = 0; $k -lt [Math]::Max($want.Length, $got.Length); $k++) {
            $w = if ($k -lt $want.Length) { $want[$k] } else { '(none)' }; $g = if ($k -lt $got.Length) { $got[$k] } else { '(none)' }
            if (-not [string]::Equals($w, $g, [StringComparison]::Ordinal)) { $diff = "line $($k + 1): elsewhere '$w', under [ ] '$g'"; break }
        }
        Same '...prints what it prints elsewhere' '' $diff
        Same '...and leaves the same files' $res[0].Files $res[1].Files
        if ($n -eq 1) {
            if ($res[1].Out.IndexOf("[OK]   .gitattributes pins the framework's scripts and hooks to LF", [StringComparison]::Ordinal) -ge 0) { Ok '...the LF pins are written from scripts/lib/' }
            else { Bad '...the LF pins are written from scripts/lib/' }
        } elseif ([string]::Equals($today, (Get-Date -Format 'yyyy-MM-dd'), [StringComparison]::Ordinal)) {
            $mig = Join-Path $pair[1] '.sumela/_migration'
            $moved = 0; if ([IO.Directory]::Exists($mig)) { $moved = @([IO.Directory]::GetFiles($mig, 'auth.md', [IO.SearchOption]::AllDirectories)).Count }
            Same '...the dropped domain''s rule is moved to .sumela/_migration/' 1 $moved
            $q = Join-Path $mig "domains-$today/auth.md"
            if ([IO.File]::Exists($q) -and -not [string]::Equals([IO.File]::ReadAllText($q), "old`n", [StringComparison]::Ordinal)) { Ok '...over the read-only one moved there earlier the same day' }
            else { Bad '...over the read-only one moved there earlier the same day' }
        } else { Write-Host '  SKIP  ...the dropped domain''s rule is moved to .sumela/_migration/ (the date changed during the run)' }
    }

    # -----------------------------------------------------------------------------------------
    Write-Host '== t_setup_dispatcher_from_a_drive'
    # setup.ps1 -HooksOnly in a project whose core.hooksPath is SumelaOS's hook dispatcher
    # (.sumela-hooks), called from a session whose location is a PowerShell drive: it copies the
    # dispatcher from the install's file system path ((Get-Location).Path would be the drive's
    # path, which [IO.Path] cannot use; a UNC location on Windows is the same case), and it
    # replaces a hook that is read-only, as Copy-Item -Force did.
    $fx = New-Project (Join-Path $work 'drive/proj')
    tgit -C $fx config core.hooksPath .sumela-hooks | Out-Null
    $hooks = Join-Path $fx '.sumela-hooks'
    [void][IO.Directory]::CreateDirectory($hooks)
    [IO.File]::WriteAllText((Join-Path $hooks 'pre-commit'), "old`n", $utf8)
    [IO.File]::SetAttributes((Join-Path $hooks 'pre-commit'), [IO.FileAttributes]::ReadOnly)
    $driver = Join-Path $work 'from-a-drive.ps1'
    [IO.File]::WriteAllText($driver, ('param([string]$Root)' + "`n" + 'New-PSDrive -Name SumelaPJ -PSProvider FileSystem -Root $Root | Out-Null' + "`n" +
        'Set-Location SumelaPJ:/' + "`n" + '& ([IO.Path]::Combine($Root, ''scripts'', ''setup.ps1'')) -HooksOnly' + "`n" + 'exit $LASTEXITCODE' + "`n"), $utf8)
    $r = Invoke-Child -Exe $hostExe -ArgList @('-NoProfile', '-NonInteractive', '-File', $driver, $fx) -Dir $work
    Same 'setup.ps1 -HooksOnly from a PowerShell drive: exit 0' 0 $r.Code
    if ($r.Out.IndexOf('Registered this install with the existing SumelaOS hook dispatcher', [StringComparison]::Ordinal) -ge 0) { Ok '...it registers this install with the dispatcher' }
    else { Bad "...it registers this install with the dispatcher: $($r.Out.Trim()) $($r.Err.Trim())" }
    $disp = [IO.File]::ReadAllText((Join-Path $fx '.sumela/git-hooks/_dispatch.sh'))
    $stale = @(@('pre-commit', 'post-merge', 'post-checkout', 'post-commit') | Where-Object { $hp = Join-Path $hooks $_; -not ([IO.File]::Exists($hp) -and [string]::Equals([IO.File]::ReadAllText($hp), $disp, [StringComparison]::Ordinal)) })
    Same '...each of the four hooks is the dispatcher, the read-only one replaced' '' ($stale -join ' ')
    $listed = @(); if ([IO.File]::Exists((Join-Path $hooks 'installs'))) { $listed = @([IO.File]::ReadAllLines((Join-Path $hooks 'installs'))) }
    Same '...and the install is listed' '.' ($listed -join ' ')

    # -----------------------------------------------------------------------------------------
    Write-Host '== t_bootstrap_bracketed_path'
    # bootstrap.ps1 copies the framework into a project whose path holds [ ]: every path it uses is
    # absolute and goes through [IO.Path], [IO.File] and [IO.Directory] (Windows PowerShell 5.1 does
    # not find a relative -LiteralPath under [ ]). This case guards the result; it passed with the
    # relative Copy-Item and New-Item calls too on macOS, and whether those failed under 5.1 is not
    # known. git is a stand-in first on PATH whose clone copies a small release tree, so nothing is
    # fetched.
    $bootSrc = Join-Path $work 'boot-src'
    $bootFiles = @('.sumela/VERSION', 'scripts/setup.ps1', 'CLAUDE.md.template', '.cursor/rules/00-agent.md.template', 'docs/second-brain/template/wiki/_SCHEMA.md')
    foreach ($f in $bootFiles) {
        $p = Join-Path $bootSrc $f
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($p))
        [IO.File]::WriteAllText($p, "$f`n", $utf8)
    }
    $fakeGit = Join-Path $work 'fake-git'
    [void][IO.Directory]::CreateDirectory($fakeGit)
    if ($onWindows) {
        [IO.File]::WriteAllText((Join-Path $fakeGit 'git.cmd'), "@echo off`r`nxcopy /E /I /Q /H /Y `"%FAKE_CLONE_SRC%`" `"%~5`" >nul`r`nexit /b %ERRORLEVEL%`r`n", $latin1)
    } else {
        [IO.File]::WriteAllText((Join-Path $fakeGit 'git'), "#!/bin/sh`ncp -R `"`$FAKE_CLONE_SRC`" `"`$5`"`n", $latin1)
        & chmod +x (Join-Path $fakeGit 'git')
    }
    $bootTmp = Join-Path $work 'boot-tmp'
    [void][IO.Directory]::CreateDirectory($bootTmp)
    $proj = Join-Path $work 'boot/p[1]'
    [void][IO.Directory]::CreateDirectory($proj)
    $r = Invoke-Child -Exe $hostExe -ArgList @('-NoProfile', '-NonInteractive', '-File', (Join-Path $repoRoot 'scripts/bootstrap.ps1')) -Dir $proj `
        -Env @{ PATH = $fakeGit + [IO.Path]::PathSeparator + $env:PATH; FAKE_CLONE_SRC = $bootSrc; TEMP = $bootTmp }
    Same 'bootstrap.ps1 in a path with [ ]: exit 0' 0 $r.Code
    $missing = @(($bootFiles + @('docs/second-brain/template/raw_sources/.gitkeep', 'docs/second-brain/template/artifacts/plans/.gitkeep',
        'docs/second-brain/template/artifacts/specs/.gitkeep')) | Where-Object { -not [IO.File]::Exists((Join-Path $proj $_)) })
    Same '...every file of the clone and each placeholder lands in the project' '' ($missing -join ' ')
    Same '...and the clone is removed' 0 @([IO.Directory]::GetDirectories($bootTmp)).Count
    # A second run replaces a file the first one copied, also when it is read-only (a workspace
    # whose tracked files are read-only), as Copy-Item -Force did; a read-only placeholder stays.
    $ro = @('scripts/setup.ps1', 'docs/second-brain/template/raw_sources/.gitkeep')
    foreach ($f in $ro) { [IO.File]::SetAttributes((Join-Path $proj $f), [IO.FileAttributes]::ReadOnly) }
    [IO.File]::WriteAllText((Join-Path $bootSrc 'scripts/setup.ps1'), "second`n", $utf8)
    $r = Invoke-Child -Exe $hostExe -ArgList @('-NoProfile', '-NonInteractive', '-File', (Join-Path $repoRoot 'scripts/bootstrap.ps1')) -Dir $proj `
        -Env @{ PATH = $fakeGit + [IO.Path]::PathSeparator + $env:PATH; FAKE_CLONE_SRC = $bootSrc; TEMP = $bootTmp }
    Same 'bootstrap.ps1 again, over a read-only copy: exit 0' 0 $r.Code
    Same '...the read-only file is replaced' "second`n" ([IO.File]::ReadAllText((Join-Path $proj 'scripts/setup.ps1')))
}
finally {
    Remove-Tree $work
}

Write-Host ''
Write-Host "Result: $($script:pass) passed, $($script:fail) failed"
if ($script:fail -gt 0) { exit 1 }
exit 0
