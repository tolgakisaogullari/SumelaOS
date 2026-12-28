# tests/test_wiki_lookup.ps1 - the PowerShell twins of sumela-wiki catalog, search and entry (R1-18)
# against the bash twin, byte for byte, under any culture. The bash suite (tests/test_wiki_lookup.sh)
# holds the full assertions; this one runs the same named cases through both twins and checks the
# PowerShell output.
#
#   t_fold_parity_bash_ps                     cafe/cafe-acute, munchen/Muenchen-umlaut, icerik/Icerik
#                                             (dotted I) through search, catalog --match, entry --grep
#   t_idf_order                               the order and the score sum; a heading x2 a body line
#   t_catalog_paging_cut_marker               200 specs: the cut marker, every page within 16,000 B,
#                                             paging lists each once; one date larger than a page
#   t_entry_list_cut_and_grep                 the 512 KB register: --list cut, --grep, --open
#   t_entry_duplicate_id_prints_all           both entries and the W10 notice
#   t_legacy_index_skips_per_artifact_lines   the note and the curated lines; a v0.20.1 index whole
#   t_catalog_tasks_lists_records             task records newest first; summaries; reviews
#   t_outputs_within_caps                     every lookup within its budget, a smaller local budget
#   t_entry_without_status_in_force           "(none - in force)" (an em dash); a table register
#   t_next_id_across_refs                     a ref's copy and another worktree's copy count; a git
#                                             failure exits 1 with no ID (Get-WikiAllCopies $null)
#   t_search_finds_task_decision_line         Task Decisions by default, Agent Notes with --deep
#   t_deep_includes_archive                   archive/ with --deep or --type archive only
#   t_a12_register_readable_at_any_size       first, middle and last entry; --grep; --next-id; timings
#   t_ps_lookups_under_tr_TR                  run from a tr-TR session (LC_ALL=tr_TR.UTF-8 outside
#                                             Windows): "ICERIK", "ONBELLEK" and an I-bearing --grep
#                                             still fold to ASCII i [RU-M2]
#   t_ps_timings                              pwsh on the scale fixture and the register, the process
#                                             start (measured with --help) subtracted, within 2 s
#   t_ps_review_round_1                       the R1-18 review's shapes (C1-C4, I1-I7, M1-M12; the
#                                             FIFO behind a timeout guard), both twins byte for byte
#   t_ps_review_round_2                       the round-2 shapes (N1-N4, N6), both twins
#   t_ps_usage_and_refusals                   exit 2 and 3, the same messages
# The repositories come from the bash builders (tests/lib/*.sh), run with bash (Git Bash on
# Windows, Get-GitBash). Without bash the suite SKIPs.
#
# Run:  pwsh -NoProfile -File tests/test_wiki_lookup.ps1   (or: powershell -NoProfile -File ...)
# Exit 0 = all assertions passed, 1 = a failure (printed above).
# Keep this file ASCII-only: Windows PowerShell 5.1 reads a script without a BOM as ANSI.

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$repoRoot = Split-Path -Parent $PSScriptRoot
$toolDir = Join-Path $repoRoot '.sumela/skills/using-second-brain/scripts'
$toolPs = Join-Path $toolDir 'sumela-wiki.ps1'
$toolSh = Join-Path $toolDir 'sumela-wiki.sh'

$script:WikiToolDir = $toolDir
$script:WikiToolRoot = $repoRoot
$script:WikiSub = 'test'
. (Join-Path $toolDir 'lib/wiki-common.ps1')

$script:pass = 0
$script:fail = 0
function Ok([string]$m) { Write-Host "  PASS  $m"; $script:pass++ }
function Bad([string]$m) { Write-Host "  FAIL  $m"; $script:fail++ }
function Skip([string]$m) { Write-Host "  SKIP  $m" }
function Same([string]$label, $expected, $got) {
    if ([string]::Equals([string]$expected, [string]$got, [StringComparison]::Ordinal)) { Ok $label } else { Bad "$label (expected '$expected', got '$got')" }
}
function Has([string]$label, [string]$text, [string]$want) {
    if ($text.IndexOf($want, [StringComparison]::Ordinal) -ge 0) { Ok $label } else { Bad "$label (wanted '$want' in '$text')" }
}
function Hasnt([string]$label, [string]$text, [string]$want) {
    if ($text.IndexOf($want, [StringComparison]::Ordinal) -lt 0) { Ok $label } else { Bad "$label ('$want' found)" }
}
function Le([string]$label, [long]$got, [long]$max) { if ($got -le $max) { Ok "$label ($got <= $max)" } else { Bad "$label ($got > $max)" } }
. (Join-Path $PSScriptRoot 'lib/wiki-twin-diff.ps1')
$utf8 = New-Object System.Text.UTF8Encoding $false
$onWindows = ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT)
# the time limits: as written on a developer's machine, twice that on a shared CI runner, two and a half
# times on Windows (Windows PowerShell 5.1 is the slowest host; R1-32 measured it there)
$timeFactor = 1.0; if ($env:CI) { $timeFactor = 2.0 }; if ($onWindows) { $timeFactor = 2.5 }
$LF = [string][char]10
$MID = ' ' + [char]0x00B7 + ' '
$EM = [string][char]0x2014
function U([int[]]$codes) { return [string]::new([char[]]$codes) }
function Write-Text([string]$path, [string]$text) { [IO.File]::WriteAllText($path, $text, $utf8) }
function Bytes([string]$s) { return $utf8.GetByteCount($s) }
function Lines([string]$s) { if ($s.Length -eq 0) { return @() }; return @($s.TrimEnd([char]10).Split([char]10)) }

if ($PSVersionTable.PSEdition -ceq 'Desktop') { $hostExe = Join-Path $PSHOME 'powershell.exe' }
elseif ($onWindows) { $hostExe = Join-Path $PSHOME 'pwsh.exe' }
else { $hostExe = Join-Path $PSHOME 'pwsh' }
if (-not [IO.File]::Exists($hostExe)) { $hostExe = [Diagnostics.Process]::GetCurrentProcess().MainModule.FileName }
$bash = Get-GitBash
$bashPath = $script:WikiGitBashExtraPath
if (-not $bash) {
    Write-Host "  SKIP  no bash ($($script:WikiGitBashWhy)): the lookup twins are not compared"
    Write-Host ''
    Write-Host 'test_wiki_lookup.ps1: 0 passed, 0 failed (skipped)'
    exit 0
}

function ConvertTo-ArgumentText([string]$Value) {
    if ($Value.Length -gt 0 -and $Value.IndexOfAny([char[]]" `t`n`v`"") -lt 0) { return $Value }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append([char]34)
    $slashes = 0
    foreach ($ch in $Value.ToCharArray()) {
        if ([int]$ch -eq 92) { $slashes++; continue }
        if ([int]$ch -eq 34) { [void]$sb.Append([char]92, 2 * $slashes + 1) }
        elseif ($slashes -gt 0) { [void]$sb.Append([char]92, $slashes) }
        $slashes = 0
        [void]$sb.Append($ch)
    }
    [void]$sb.Append([char]92, 2 * $slashes)
    [void]$sb.Append([char]34)
    return $sb.ToString()
}
function Invoke-Child([string]$exe, [string[]]$argList, [string]$dir, [hashtable]$envs, [int]$TimeoutMs = -1) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    $psi.WorkingDirectory = $dir
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = $utf8
    $psi.StandardErrorEncoding = $utf8
    if ($onWindows -and [string]::Equals([IO.Path]::GetFileName($exe), 'bash.exe', [StringComparison]::OrdinalIgnoreCase)) {
        $psi.Arguments = [string]::Join(' ', @($argList | ForEach-Object { '"' + $_.Replace('\', '/') + '"' }))
        if ($bashPath) { $psi.EnvironmentVariables['PATH'] = $bashPath + ';' + $psi.EnvironmentVariables['PATH'] }
    } else {
        $psi.Arguments = [string]::Join(' ', @($argList | ForEach-Object { ConvertTo-ArgumentText $_ }))
    }
    if ($envs) { foreach ($k in $envs.Keys) { $psi.EnvironmentVariables[$k] = [string]$envs[$k] } }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $p = [Diagnostics.Process]::Start($psi)
    try {
        $p.StandardInput.Close()
        $o = $p.StandardOutput.ReadToEndAsync(); $e = $p.StandardError.ReadToEndAsync()
        if (-not $p.WaitForExit($TimeoutMs)) {
            # A guard: a reader that blocks (on a FIFO, say) must not hang the suite.
            try { $p.Kill() } catch { }
            $p.WaitForExit()
            return [pscustomobject]@{ Out = ''; Err = 'TIMEOUT'; Code = 124; Ms = $TimeoutMs }
        }
        $p.WaitForExit()
        $sw.Stop()
        return [pscustomobject]@{ Out = $o.Result; Err = $e.Result; Code = $p.ExitCode; Ms = $sw.ElapsedMilliseconds }
    } finally { $p.Dispose() }
}
function P([string]$path) { return $path.Replace('\', '/') }
function Invoke-Ps([string[]]$argList, [hashtable]$envs) { return Invoke-Child $hostExe (@('-NoProfile', '-File', $toolPs) + $argList) $work $envs }
function Invoke-Sh([string[]]$argList, [hashtable]$envs) { return Invoke-Child $bash (@((P $toolSh)) + $argList) $work $envs }
function Invoke-BashText([string]$text) {
    $f = Join-Path $work ('sh-' + [guid]::NewGuid().ToString('N') + '.sh')
    Write-Text $f ('set -u' + $LF + $text + $LF)
    return Invoke-Child $bash @((P $f)) $work $null
}
# Both twins with the same arguments: the same stdout, stderr and exit code. Returns the pwsh run.
function Compare-Twins([string]$label, [string[]]$argList, [hashtable]$envs) {
    $s = Invoke-Sh $argList $envs
    $p = Invoke-Ps $argList $envs
    $po = $p.Out; $pe = $p.Err
    if ($onWindows) { $po = $po.Replace((P $work), $wsh); $pe = $pe.Replace((P $work), $wsh) }
    if ([string]::Equals($s.Out, $po, [StringComparison]::Ordinal) -and [string]::Equals($s.Err, $pe, [StringComparison]::Ordinal) -and ($s.Code -eq $p.Code)) {
        Ok "$label (exit $($s.Code))"
    } else {
        Bad ($label + (Format-TwinDiff $s $p))
    }
    return $p
}
function C([string]$dir) { return @('-C', $dir) }

$work = Join-Path ([IO.Path]::GetTempPath()) ('wiki-lookup-ps-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($work)
$work = Resolve-WikiPhysical ((Resolve-Path -LiteralPath $work).ProviderPath)
$w = P $work
$wsh = $w
$savedEnv = @{}
$envNames = @('XDG_STATE_HOME', 'LOCALAPPDATA', 'GIT_DIR', 'GIT_WORK_TREE', 'WIKI_PATH', 'SUMELA_SUMMARIES_DIR', 'GIT_CONFIG_NOSYSTEM', 'GIT_CONFIG_GLOBAL', 'WF_GITCONFIG', 'TMPDIR', 'TMP', 'TEMP')
foreach ($n in $envNames) { $savedEnv[$n] = [Environment]::GetEnvironmentVariable($n) }
try {
    foreach ($n in @('GIT_DIR', 'GIT_WORK_TREE', 'WIKI_PATH', 'SUMELA_SUMMARIES_DIR')) { [Environment]::SetEnvironmentVariable($n, [NullString]::Value) }
    $workTmp = Join-Path $work 'tmp'
    [void][IO.Directory]::CreateDirectory($workTmp)
    foreach ($n in @('TMPDIR', 'TMP', 'TEMP')) { [Environment]::SetEnvironmentVariable($n, $workTmp) }
    $env:GIT_CONFIG_NOSYSTEM = '1'
    $ErrorActionPreference = 'Continue'
    $callerAutocrlf = (@(& git config --global --get core.autocrlf 2>$null) -join '').Trim()
    $ErrorActionPreference = 'Stop'
    $gitconfig = Join-Path $work 'gitconfig'
    $gitEmpty = Join-Path $work 'git-empty'
    Write-Text $gitconfig ''; Write-Text $gitEmpty ''
    & git config --file $gitconfig core.attributesFile $gitEmpty
    & git config --file $gitconfig core.excludesFile $gitEmpty
    if ($callerAutocrlf.Length -gt 0) { & git config --file $gitconfig core.autocrlf $callerAutocrlf }
    $env:GIT_CONFIG_GLOBAL = $gitconfig
    $env:WF_GITCONFIG = $gitconfig
    if ($onWindows) { $env:LOCALAPPDATA = Join-Path $work 'localappdata'; [void][IO.Directory]::CreateDirectory($env:LOCALAPPDATA) }
    else { $env:XDG_STATE_HOME = Join-Path $work 'state' }

    # The repositories and pages, from the bash builders, in one bash run.
    $lib = P (Join-Path $repoRoot 'tests/lib')
    $r = Invoke-BashText ('. "' + $lib + '/wiki-scale-fixture.sh"; . "' + $lib + '/wiki-lookup-fixture.sh"' + $LF +
        'cd "' + $w + '" && wf_build "' + $w + '/fx" > /dev/null && wlf_extend "' + $w + '/fx/main" || exit 1' + $LF +
        'mk() { mkdir -p "$1/.sumela" "$1/docs/second-brain/wiki" && printf ''0.20.1\n'' > "$1/.sumela/VERSION"; }' + $LF +
        'mk "' + $w + '/paging" && wlf_many_specs "' + $w + '/paging" 200 && mk "' + $w + '/paging2" && wlf_many_specs "' + $w + '/paging2" 200 150 || exit 1' + $LF +
        'mk "' + $w + '/big" && wlf_big_register "' + $w + '/big/docs/second-brain/wiki/tech-debt-big.md" 524288 > "' + $w + '/big/n" || exit 1' + $LF +
        'wsf_build "' + $w + '/sc" > /dev/null && cp "' + $w + '/big/docs/second-brain/wiki/tech-debt-big.md" "' + $w + '/sc/main/docs/second-brain/wiki/" || exit 1')
    if ($r.Code -ne 0) { Bad ('building the fixtures: ' + $r.Out + $r.Err); throw 'no fixtures' }
    Ok 'the fixtures (the small one with the lookup pages, 200 specs twice, the 512 KB register, the scale fixture)'
    $F = Join-Path $work 'fx/main'
    $Wk = Join-Path $F 'docs/second-brain/wiki'
    $BR = Join-Path $work 'big'
    $SC = Join-Path $work 'sc/main'
    $nBig = [int]([IO.File]::ReadAllText((Join-Path $BR 'n')).Trim())
    $cafe = 'Caf' + (U 0xE9); $munchen = 'M' + (U 0xFC) + 'nchen'; $icerik = (U 0x130) + (U 0xE7) + 'erik'

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_fold_parity_bash_ps'
    $p = Compare-Twins 'search cafe' ((C $F) + @('search', 'cafe')) $null
    Has '"cafe" finds "Cafe" with an e-acute' $p.Out ('tech-debt-and-known-issues.md' + $MID + 'cafe' + $MID + '## TD-02: ' + $cafe + ' menu export drops ' + $munchen + ' entries')
    $p = Compare-Twins 'search MUNCHEN' ((C $F) + @('search', 'MUNCHEN')) $null
    Has '"MUNCHEN" finds "Munchen" with a u-umlaut' $p.Out ($MID + 'munchen' + $MID + '## TD-02')
    $p = Compare-Twins 'search icerik' ((C $F) + @('search', 'icerik')) $null
    Has '"icerik" finds the dotted capital I spelling' $p.Out ('## TD-04: The ' + $icerik)
    $p = Compare-Twins 'search with an accented query' ((C $F) + @('search', ('caf' + (U 0xE9)))) $null
    Has '...the term prints folded' $p.Out ($MID + 'cafe' + $MID)
    $p = Compare-Twins 'catalog specs --match ONBELLEK' ((C $F) + @('catalog', 'specs', '--match', 'ONBELLEK')) $null
    Has 'catalog --match folds' $p.Out ('2026-01-02' + $MID + 'cache-layer-design' + $MID + 'Cache layer design (' + (U 0xD6) + 'nbellek')
    $p = Compare-Twins 'entry --grep cafe' ((C $F) + @('entry', 'tech-debt-and-known-issues', '--list', '--grep', 'cafe')) $null
    Same 'entry --grep folds' ('L14' + $MID + 'TD-02' + $MID + $cafe + ' menu export drops ' + $munchen + ' entries' + $MID + 'status: open' + $LF) $p.Out

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_idf_order'
    $p = Compare-Twins 'search ledger quasar' ((C $F) + @('search', 'ledger quasar')) $null
    $order = @(Lines $p.Out | ForEach-Object { ($_ -split ([regex]::Escape($MID)))[1] -replace '^docs/second-brain/wiki/insights/', '' }) -join ' '
    Same 'both terms, then the rarer, then the common one newest first' '2026-01-04-ledger-quasar.md 2026-01-08-quasar-probe.md 2026-01-07-ledger-export.md 2026-01-06-ledger-audit.md 2026-01-05-ledger-sync.md' $order
    $scores = @(Lines $p.Out | ForEach-Object { [int](($_ -split ([regex]::Escape($MID)))[0].Replace('.', '')) })
    Same 'the score of both is the sum of the two' ($scores[1] + $scores[2]) $scores[0]
    $p = Compare-Twins 'search quasar --deep' ((C $F) + @('search', 'quasar', '--deep')) $null
    $hs = 0; $bs = 0
    foreach ($l in (Lines $p.Out)) { $v = [int](($l -split ([regex]::Escape($MID)))[0].Replace('.', '')); if ($l.Contains('quasar-probe')) { $hs = $v }; if ($l.Contains('ledger-sync')) { $bs = $v } }
    Same 'a heading counts twice a body line' (2 * $bs) $hs

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_catalog_paging_cut_marker'
    $P1 = Join-Path $work 'paging'
    $p = Compare-Twins 'catalog specs, 200 specs' ((C $P1) + @('catalog', 'specs')) $null
    Le 'the first page within 16,000 B' (Bytes $p.Out) 16000
    $last = @(Lines $p.Out)[-1]
    if ($last -cmatch ('\A\[cut: \+[0-9]+ older ' + $EM + ' --before [0-9]{4}-[0-9]{2}-[0-9]{2}\]\z')) { Ok ('the cut marker: ' + $last) } else { Bad ('the cut marker (got ' + $last + ')') }
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    $before = ''; $pages = 0; $total = 0
    while ($true) {
        $a = (C $P1) + @('catalog', 'specs')
        if ($before) { $a += @('--before', $before) }
        $p = Invoke-Ps $a $null
        $pages++
        if ((Bytes $p.Out) -gt 16000) { Bad "page $pages over 16,000 B" }
        $ls = @(Lines $p.Out)
        foreach ($l in $ls[1..($ls.Length - 1)]) { if (-not $l.StartsWith('[cut: ', [StringComparison]::Ordinal)) { $total++; [void]$seen.Add(($l -split ([regex]::Escape($MID)))[1]) } }
        $last = $ls[-1]
        if (-not $last.StartsWith('[cut: ', [StringComparison]::Ordinal)) { break }
        $before = ([regex]::Match($last, '--before ([0-9-]+)\]')).Groups[1].Value
        if ($pages -ge 20) { Bad 'paging does not end'; break }
    }
    Same 'paging lists 200 lines' 200 $total
    Same '...each spec once' 200 $seen.Count
    $p = Compare-Twins 'catalog specs, one date larger than a page' ((C (Join-Path $work 'paging2')) + @('catalog', 'specs')) $null
    Has '...says how many more it holds' @(Lines $p.Out)[-1] ' more dated 2027-01-01: narrow with --match]'

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_entry_list_cut_and_grep'
    $p = Compare-Twins 'entry --list on the 512 KB register' ((C $BR) + @('entry', 'tech-debt-big', '--list')) $null
    Le '--list within 8,000 B' (Bytes $p.Out) 8000
    $ls = @(Lines $p.Out)
    Same '...the cut marker names the rest' ('[cut: +' + ($nBig - $ls.Length + 1) + ' lines ' + $EM + ' narrow with --grep "<terms>" (several synonyms) or --open]') $ls[-1]
    $p = Compare-Twins 'entry --list --grep needlework' ((C $BR) + @('entry', 'tech-debt-big', '--list', '--grep', 'needlework')) $null
    Has '--grep finds TD-1500' $p.Out ($MID + 'TD-1500' + $MID)
    Same '...only it' 1 @(Lines $p.Out).Length
    $p = Compare-Twins 'entry --list --open' ((C $BR) + @('entry', 'tech-debt-big', '--list', '--open')) $null
    Hasnt '--open drops resolved entries' $p.Out 'status: resolved'

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_entry_duplicate_id_prints_all'
    $p = Compare-Twins 'entry TD-02' ((C $F) + @('entry', 'tech-debt-and-known-issues', 'TD-02')) $null
    Has 'the first TD-02' $p.Out ('## TD-02: ' + $cafe + ' menu')
    Has '...and the second' $p.Out ('## TD-02: Duplicate number given on another branch')
    Same '...and a W10 notice' ('sumela-wiki: notice: W10 duplicate ID: tech-debt-and-known-issues.md holds 2 entries with the ID TD-02 (L14, L18); all are printed above. Give the newer one the next free ID (entry tech-debt-and-known-issues --next-id)' + $LF) $p.Err

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_legacy_index_skips_per_artifact_lines'
    $p = Compare-Twins 'catalog index (legacy)' ((C $F) + @('catalog', 'index')) $null
    Same 'the note first' '[legacy _INDEX.md: 4 per-artifact lines not shown; catalog specs, plans, reviews or summaries list them]' @(Lines $p.Out)[0]
    Hasnt 'no artifact link' $p.Out '../artifacts/'
    Has 'curated lines kept' $p.Out '- [[architecture-decisions]]'
    $NI = Join-Path $work 'newindex'
    [void][IO.Directory]::CreateDirectory((Join-Path $NI '.sumela')); [void][IO.Directory]::CreateDirectory((Join-Path $NI 'docs/second-brain/wiki'))
    $idx = '# Wiki Index' + [char]13 + $LF + '- [[architecture-decisions]] - decisions' + [char]13 + $LF + '- [plans/](../artifacts/plans/) - a directory' + [char]13 + $LF
    Write-Text (Join-Path $NI 'docs/second-brain/wiki/_INDEX.md') $idx
    $p = Compare-Twins 'catalog index (v0.20.1 shape, CRLF)' ((C $NI) + @('catalog', 'index')) $null
    Same 'printed whole, LF' $idx.Replace([string][char]13, '') $p.Out

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_catalog_tasks_lists_records'
    $p = Compare-Twins 'catalog tasks' ((C $F) + @('catalog', 'tasks')) $null
    Same 'the records, newest first' ('tasks in docs/second-brain/wiki/_tasks/: 2 documents, newest first' + $LF +
        '2026-01-07' + $MID + 'export-queue' + $MID + 'Task ' + $EM + ' Export queue for the beta flow' + $LF +
        '2026-01-03' + $MID + 'cache-warmup' + $MID + 'Task ' + $EM + ' Cache warmup at deploy time' + $LF) $p.Out
    $p = Compare-Twins 'catalog summaries' ((C $F) + @('catalog', 'summaries')) $null
    Has 'a summary dated by its session_date' $p.Out ('2026-01-08' + $MID + 'beta-kickoff')
    $p = Compare-Twins 'catalog reviews from a worktree' ((C (Join-Path $work 'fx/wt-beta')) + @('catalog', 'reviews')) $null
    Has 'the main checkout''s review reports' $p.Out ('2026-01-09' + $MID + 'feature-beta-export' + $MID + 'Review ' + $EM + ' feature/beta-export')

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_outputs_within_caps'
    foreach ($c in @(@('catalog', 'tasks', 16000), @('catalog', 'summaries', 16000), @('search', 'generic task fold', 4000), @('entry', 'tech-debt-big', 8000))) {
        if ([string]::Equals($c[0], 'search', [StringComparison]::Ordinal)) { $a = @('search', $c[1], '--deep') }
        elseif ([string]::Equals($c[0], 'entry', [StringComparison]::Ordinal)) { $a = @('entry', $c[1], '--list') }
        else { $a = @($c[0], $c[1]) }
        $p = Compare-Twins ([string]::Join(' ', $a) + ' on the scale fixture') ((C $SC) + $a) $null
        Le '...within its budget' (Bytes $p.Out) ([int]$c[2])
    }
    Write-Text (Join-Path $SC '.sumela/context-budgets.local.tsv') ("wiki-output`tcatalog`t3000`t-`t-`tyes`tsmaller" + $LF + "wiki-output`tsearch`t1000`t5`t-`tyes`tsmaller" + $LF)
    $p = Compare-Twins 'catalog tasks, local budget 3,000 B' ((C $SC) + @('catalog', 'tasks')) $null
    Le '...holds' (Bytes $p.Out) 3000
    $p = Compare-Twins 'search, local budget 1,000 B and 5 lines' ((C $SC) + @('search', 'generic task', '--deep')) $null
    Le '...holds' (Bytes $p.Out) 1000
    Le '...5 lines, the marker included [R1-18 review]' @(Lines $p.Out).Length 5
    [IO.File]::Delete((Join-Path $SC '.sumela/context-budgets.local.tsv'))

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_entry_without_status_in_force'
    $p = Compare-Twins 'entry architecture-decisions --list' ((C $F) + @('entry', 'architecture-decisions', '--list')) $null
    Same 'no Status line: in force' ('L38' + $MID + 'AD-04' + $MID + 'Text is stored as UTF-8' + $MID + 'status: (none ' + $EM + ' in force)') @(Lines $p.Out)[3]
    $p = Compare-Twins 'entry risk-register --list' ((C $F) + @('entry', 'risk-register', '--list')) $null
    Same 'a table register' ('L14' + $MID + 'RISK-03' + $MID + 'Gateway retries hide outages' + $MID + 'status: closed') @(Lines $p.Out)[2]

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_next_id_across_refs'
    $p = Compare-Twins '--next-id' ((C $F) + @('entry', 'architecture-decisions', '--next-id')) $null
    Same 'AD-05' ('AD-05' + $LF) $p.Out
    $r = Invoke-BashText ('F="' + $w + '/fx/main"; W="$F/docs/second-brain/wiki"' + $LF +
        'blob="$( { cat "$W/architecture-decisions.md"; printf ''\n## AD-08: On a side branch\n''; } | git -C "$F" hash-object -w --stdin)" &&' + $LF +
        'rm -f "' + $w + '/idx" && GIT_INDEX_FILE="' + $w + '/idx" git -C "$F" read-tree main &&' + $LF +
        'GIT_INDEX_FILE="' + $w + '/idx" git -C "$F" update-index --add --cacheinfo "100644,$blob,docs/second-brain/wiki/architecture-decisions.md" &&' + $LF +
        't="$(GIT_INDEX_FILE="' + $w + '/idx" git -C "$F" write-tree)" &&' + $LF +
        'c="$(GIT_AUTHOR_NAME=F GIT_AUTHOR_EMAIL=f@example.com GIT_COMMITTER_NAME=F GIT_COMMITTER_EMAIL=f@example.com git -C "$F" commit-tree "$t" -p main -m side)" &&' + $LF +
        'git -C "$F" update-ref refs/heads/feature/side "$c" && printf ''\n## AD-10: Uncommitted\n'' >> "' + $w + '/fx/wt-beta/docs/second-brain/wiki/architecture-decisions.md"')
    if ($r.Code -ne 0) { Bad ('making the side branch: ' + $r.Err) }
    $p = Compare-Twins '--next-id with AD-08 on a ref and AD-10 in a worktree' ((C $F) + @('entry', 'architecture-decisions', '--next-id')) $null
    Same 'both copies count: AD-11' ('AD-11' + $LF) $p.Out
    if ($onWindows) { Skip 'a failing git (a script named git first on PATH): not set up on Windows' }
    else {
        $gw = Join-Path $work 'gitw'
        [void][IO.Directory]::CreateDirectory($gw)
        $realGit = (Get-Command git -CommandType Application)[0].Path
        Write-Text (Join-Path $gw 'git') ('#!/bin/sh' + $LF + 'for a in "$@"; do case "$a" in "$GITW_FAIL") echo "fatal: simulated failure" >&2; exit 128 ;; esac; done' + $LF + 'exec "' + $realGit + '" "$@"' + $LF)
        & chmod +x (Join-Path $gw 'git')
        # Any git failure: no ID from a partial read [R1-18 review: cat-file a hard assertion now].
        foreach ($g in @('for-each-ref', 'worktree', 'cat-file')) {
            $p = Compare-Twins ('git ' + $g + ' fails') ((C $F) + @('entry', 'architecture-decisions', '--next-id')) @{ PATH = ($gw + [IO.Path]::PathSeparator + $env:PATH); GITW_FAIL = $g }
            Same '...exit 1, no ID' '1|' ([string]$p.Code + '|' + $p.Out)
            Has '...the one-line error' $p.Err 'sumela-wiki: entry failed to run (cannot read the copies of architecture-decisions.md on the visible refs)'
        }
        # git refused inside a repository (dubious ownership, git missing): exit 1, never the local
        # file alone [R1-18 review, C3].
        $p = Compare-Twins 'git rev-parse refused' ((C $F) + @('entry', 'architecture-decisions', '--next-id')) @{ PATH = ($gw + [IO.Path]::PathSeparator + $env:PATH); GITW_FAIL = 'rev-parse' }
        Same '...exit 1, no ID' '1|' ([string]$p.Code + '|' + $p.Out)
        Has '...the tool''s line' $p.Err ('sumela-wiki: entry failed to run (git cannot read the repository of ' + (P $F) + ' (its message is above): --next-id reads every copy of architecture-decisions.md)')
    }

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_search_finds_task_decision_line'
    $p = Compare-Twins 'search idempotently' ((C $F) + @('search', 'idempotently')) $null
    Has 'a Task Decisions line by default' $p.Out ('_tasks/2026-01-07-export-queue.md' + $MID + 'idempotently' + $MID + '- D2 ')
    $p = Compare-Twins 'search kuyruk' ((C $F) + @('search', 'kuyruk')) $null
    Has 'an Agent Notes line is not in the default set' $p.Out 'no match for "kuyruk"'
    $p = Compare-Twins 'search kuyruk --deep' ((C $F) + @('search', 'kuyruk', '--deep')) $null
    Has '...--deep reads it' $p.Out ('- N1 ')

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_deep_includes_archive'
    $p = Compare-Twins 'search zeppelin' ((C $F) + @('search', 'zeppelin')) $null
    Has 'no hit by default; --deep suggested' $p.Out 'try: search "zeppelin" --deep'
    $p = Compare-Twins 'search zeppelin --deep' ((C $F) + @('search', 'zeppelin', '--deep')) $null
    Has '--deep reads the archive' $p.Out 'docs/second-brain/wiki/archive/2025-sprint-history.md'
    $p = Compare-Twins 'search sprint --type archive' ((C $F) + @('search', 'sprint', '--type', 'archive')) $null
    Has '--type archive without --deep' $p.Out '# Sprint history (archived)'

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_a12_register_readable_at_any_size'
    $base = (Invoke-Ps @('--help') $null).Ms
    foreach ($id in @('TD-0001', 'TD-1500', ('TD-' + $nBig.ToString('0000')))) {
        $p = Compare-Twins ('entry ' + $id) ((C $BR) + @('entry', 'tech-debt-big', $id)) $null
        Has '...its heading' $p.Out ('## ' + $id + ': Generic issue')
        Has '...its body' $p.Out ('Issue ' + $id.Substring(3) + ': a synthetic paragraph')
        Le ('...pwsh, the process start (' + $base + ' ms) aside, within the limit (ms)') ([Math]::Max(0, $p.Ms - $base)) ([int](2000 * $timeFactor))
    }
    $p = Compare-Twins '--next-id on the register' ((C $BR) + @('entry', 'tech-debt-big', '--next-id')) $null
    Same '...the next ID' ('TD-' + ($nBig + 1).ToString('0000') + $LF) $p.Out
    Write-Host ('  note: A12, pwsh: entry --next-id on the 512 KB register: ' + $p.Ms + ' ms (process start ' + $base + ' ms)')

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_lookups_under_tr_TR'
    try { $tr = [Globalization.CultureInfo]::GetCultureInfo('tr-TR') } catch { $tr = $null }
    if ($null -eq $tr) { Skip 'tr-TR is not available here (invariant globalization)' }
    else {
        foreach ($a in @(@('search', 'ICERIK'), @('catalog', 'specs', '--match', 'ONBELLEK'), @('entry', 'tech-debt-and-known-issues', '--list', '--grep', 'ICERIK INCI'), @('entry', 'architecture-decisions', 'ad-4'))) {
            $s = Invoke-Sh ((C $F) + $a) $null
            $cmd = '[Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]::GetCultureInfo(''tr-TR''); ' +
                '[Threading.Thread]::CurrentThread.CurrentUICulture = [Globalization.CultureInfo]::GetCultureInfo(''tr-TR''); ' +
                '& ''' + $toolPs.Replace("'", "''") + ''' ' + [string]::Join(' ', @((C $F) + $a | ForEach-Object { '''' + $_.Replace("'", "''") + '''' })) + '; exit $LASTEXITCODE'
            $p = Invoke-Child $hostExe @('-NoProfile', '-Command', $cmd) $work @{ 'LC_ALL' = 'tr_TR.UTF-8' }
            Same ([string]::Join(' ', $a) + ' from a tr-TR session prints what bash prints') ([string]$s.Code + '|' + $s.Out + '|' + $s.Err) ([string]$p.Code + '|' + $p.Out + '|' + $p.Err)
        }
        $p = Invoke-Child $hostExe @('-NoProfile', '-Command', ('[Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]::GetCultureInfo(''tr-TR''); & ''' + $toolPs.Replace("'", "''") + ''' -C ''' + $F.Replace("'", "''") + ''' search ICERIK; exit $LASTEXITCODE')) $work @{ 'LC_ALL' = 'tr_TR.UTF-8' }
        Has '"ICERIK" still folds to "icerik" under tr-TR' $p.Out ($MID + 'icerik' + $MID)
    }

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_timings'
    foreach ($a in @(@('catalog', 'tasks'), @('catalog', 'summaries'), @('search', 'fold text'), @('search', 'generic decision', '--deep'), @('entry', 'tech-debt-big', '--list', '--grep', 'needlework'), @('entry', 'tech-debt-big', '--next-id'))) {
        $p = Invoke-Ps ((C $SC) + $a) $null
        Same ([string]::Join(' ', $a) + ' on the scale fixture: exit 0') 0 $p.Code
        Le ('...pwsh, the process start (' + $base + ' ms) aside, within the limit (ms)') ([Math]::Max(0, $p.Ms - $base)) ([int](2000 * $timeFactor))
        Write-Host ('  note: pwsh, scale fixture: ' + [string]::Join(' ', $a) + ': ' + $p.Ms + ' ms in all')
    }

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_review_round_1'
    # The R1-18 review's shapes (C1-C4, I1-I7, M1-M12), both twins byte for byte.
    $RV = Join-Path $work 'rv'
    $r = Invoke-BashText ('. "' + $lib + '/wiki-lookup-fixture.sh"' + $LF + 'mkdir -p "' + $w + '/rv/.sumela" && wlf_review_pages "' + $w + '/rv/docs/second-brain/wiki"')
    if ($r.Code -ne 0) { Bad ('wlf_review_pages: ' + $r.Err) }
    $p = Compare-Twins 'entry review-ad --list (C1, C2, M12, I1)' ((C $RV) + @('entry', 'review-ad', '--list')) $null
    Has '...an entry after a mid-line "<!--" (C1)' $p.Out ($MID + 'AD-12' + $MID + 'Parent' + $MID + 'status: accepted')
    Has '...a bold ID (C2)' $p.Out ('L9' + $MID + 'AD-02' + $MID + 'Bold ID in the heading')
    Has '...a setext heading (M12)' $p.Out ('L22' + $MID + 'AD-05' + $MID + 'Setext heading' + $MID + 'status: accepted')
    Has '...Status after a sub-heading (I1)' $p.Out ('AD-06' + $MID + 'Status after a sub-heading' + $MID + 'status: deprecated')
    $p = Compare-Twins 'entry review-ad --list --open (I1, I2)' ((C $RV) + @('entry', 'review-ad', '--list', '--open')) $null
    Same '...partly superseded or done kept, closed ones dropped' 'AD-01 AD-02 AD-05 AD-07 AD-08 AD-12' ([string]::Join(' ', @(Lines $p.Out | ForEach-Object { ($_ -split ([regex]::Escape($MID)))[1] })))
    $p = Compare-Twins 'entry review-uncom --list (C1 recall)' ((C $RV) + @('entry', 'review-uncom', '--list')) $null
    Same '...both entries' 2 @(Lines $p.Out).Length
    $p = Compare-Twins 'entry review-unfm --list (I6)' ((C $RV) + @('entry', 'review-unfm', '--list')) $null
    Has '...AD-61' $p.Out ($MID + 'AD-61' + $MID)
    $p = Compare-Twins 'entry review-bullets --list (C2 bullets)' ((C $RV) + @('entry', 'review-bullets', '--list')) $null
    Has '...TD-01 with its nested Status' $p.Out ('L3' + $MID + 'TD-01' + $MID + 'First bullet issue' + $MID + 'status: resolved')
    $p = Compare-Twins 'entry review-table --list (I4, I5)' ((C $RV) + @('entry', 'review-table', '--list')) $null
    Has '...an escaped pipe in its cell' $p.Out ('TD-41' + $MID + 'Remove the | flag')
    $p = Compare-Twins 'entry review-table AD-31 (I4)' ((C $RV) + @('entry', 'review-table', 'AD-31')) $null
    Same '...no W10' '' $p.Err
    $p = Compare-Twins 'entry review-ad AD-12 (M6)' ((C $RV) + @('entry', 'review-ad', 'AD-12')) $null
    Same '...no W10' '' $p.Err
    foreach ($q in @('gateway', 'queue', 'cache', 'ledger', 'vault')) {
        $p = Compare-Twins ('search ' + $q + ' (I3)') ((C $RV) + @('search', $q)) $null
        Has ('...' + $q + ' next to Unicode punctuation') $p.Out ('review-punct.md' + $MID + $q + $MID)
    }
    $p = Compare-Twins 'search munchen (M2, NFD)' ((C $RV) + @('search', 'munchen')) $null
    Has '...the decomposed page' $p.Out ('review-nfd.md' + $MID + 'munchen' + $MID)
    $p = Compare-Twins 'entry review-ad --next-id (C2)' ((C $RV) + @('entry', 'review-ad', '--next-id')) $null
    Same '...AD-13' ('AD-13' + $LF) $p.Out
    $p = Compare-Twins 'search poll (M3)' ((C $F) + @('search', 'poll')) $null
    Has '...(struck)' $p.Out ($MID + 'poll' + $MID + '(struck) - ~~D1')
    $p = Compare-Twins 'entry by an absolute path (M10)' ((C $F) + @('entry', (P (Join-Path $Wk 'architecture-decisions.md')), '--list')) $null
    Same '...exit 0' 0 $p.Code
    $p = Compare-Twins 'a prefix holding a newline (M11)' ((C $F) + @('entry', 'architecture-decisions', '--next-id', ('AD' + $LF + 'X'))) $null
    Same '...exit 2' 2 $p.Code
    $TI = Join-Path $work 'tindex'
    [void][IO.Directory]::CreateDirectory((Join-Path $TI '.sumela')); [void][IO.Directory]::CreateDirectory((Join-Path $TI 'docs/second-brain/wiki'))
    $tpl = [IO.File]::ReadAllText((Join-Path $repoRoot 'docs/second-brain/template/wiki/_INDEX.md.template'), $utf8).Replace('{{project_name}}', 'fixture')
    Write-Text (Join-Path $TI 'docs/second-brain/wiki/_INDEX.md') $tpl
    $p = Compare-Twins 'catalog index on the shipped template (M1)' ((C $TI) + @('catalog', 'index')) $null
    Same '...whole, no legacy note' $tpl $p.Out
    if ($onWindows) { Skip 'no FIFO on Windows (I7)' }
    else {
        $FI = Join-Path $work 'fifo'
        [void][IO.Directory]::CreateDirectory((Join-Path $FI '.sumela')); [void][IO.Directory]::CreateDirectory((Join-Path $FI 'docs/second-brain/wiki'))
        Write-Text (Join-Path $FI 'docs/second-brain/wiki/page.md') ('# Page' + $LF + $LF + '## AD-1: One' + $LF)
        & mkfifo (Join-Path $FI 'docs/second-brain/wiki/fifo.md')
        foreach ($a in @(@('entry', 'fifo', '--list'), @('search', 'one', '--deep'), @('catalog', 'index'))) {
            $q = Invoke-Child $hostExe (@('-NoProfile', '-File', $toolPs) + (C $FI) + $a) $work $null 120000
            if ($q.Code -eq 124) { Bad ('pwsh ' + [string]::Join(' ', $a) + ': blocked on the FIFO (I7)') } else { Ok ('pwsh ' + [string]::Join(' ', $a) + ': did not block on the FIFO (exit ' + $q.Code + ')') }
            $s = Invoke-Child $bash (@((P $toolSh)) + (C $FI) + $a) $work $null 60000
            Same ('...the same bytes as bash (' + [string]::Join(' ', $a) + ')') ([string]$s.Code + '|' + $s.Out + '|' + $s.Err) ([string]$q.Code + '|' + $q.Out + '|' + $q.Err)
        }
    }

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_review_round_2'
    foreach ($pg in @('review-prose', 'review-rfc')) {
        $p = Compare-Twins ('--next-id on ' + $pg + ' (N1)') ((C $RV) + @('entry', $pg, '--next-id')) $null
        Same '...no prefix from prose: exit 3, no ID' '3|' ([string]$p.Code + '|' + $p.Out)
    }
    $p = Compare-Twins 'entry review-rule --list (N2)' ((C $RV) + @('entry', 'review-rule', '--list')) $null
    Has '...the Status line above --- read' $p.Out ('L3' + $MID + 'AD-1' + $MID + 'One' + $MID + 'status: superseded')
    $p = Compare-Twins 'entry review-rule AD-3 (N2)' ((C $RV) + @('entry', 'review-rule', 'AD-3')) $null
    Has '...the last paragraph kept' $p.Out ('The last paragraph of AD-3.' + $LF + '---')
    $p = Compare-Twins 'entry review-list --list (N6)' ((C $RV) + @('entry', 'review-list', '--list')) $null
    Same '...nine entries' 9 @(Lines $p.Out).Length
    Has '...a linked ID, its target dropped' $p.Out ('TD-07' + $MID + 'linked bullet' + $MID)
    $p = Compare-Twins 'entry review-list TD-02 (N6)' ((C $RV) + @('entry', 'review-list', 'TD-02')) $null
    Has '...the nested item inside it' $p.Out '  - TD-03 nested follow-up item'
    $p = Compare-Twins 'entry --list --grep with a 9,000 B term (N4)' ((C $BR) + @('entry', 'tech-debt-big', '--list', '--grep', ('module ' + ('z' * 9000)))) $null
    Le '...within 8,000 B' (Bytes $p.Out) 8000
    Has '...entries listed' @(Lines $p.Out)[0] ('L10' + $MID + 'TD-0001')
    if ($onWindows) { Skip 'no symbolic links set up on Windows (N3)' }
    else {
        $LA = Join-Path $work 'linkabove'; $RD = Join-Path $work 'realdocs'
        [void][IO.Directory]::CreateDirectory((Join-Path $LA '.sumela')); [void][IO.Directory]::CreateDirectory((Join-Path $RD 'second-brain/artifacts/specs'))
        Write-Text (Join-Path $RD 'second-brain/artifacts/specs/2026-01-01-s.md') ('# Spec alpha' + $LF)
        & ln -s $RD (Join-Path $LA 'docs')
        $p = Compare-Twins 'catalog specs, docs/ a link (N3)' ((C $LA) + @('catalog', 'specs')) $null
        Same '...read, no notice' ('0|1|') ([string]$p.Code + '|' + @(Lines $p.Out | Where-Object { $_.Contains('Spec alpha') }).Length + '|' + $p.Err)
    }

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_usage_and_refusals'
    foreach ($a in @(@('catalog'), @('catalog', 'nope'), @('catalog', 'specs', '--since', '2026-13-01'), @('catalog', 'index', '--match', 'x'), @('search'), @('search', '!!'), @('search', 'x', '--type', 'nope'),
            @('search', 'x', '--limit', '0'), @('entry'), @('entry', 'architecture-decisions'), @('entry', 'architecture-decisions', 'gateway'), @('entry', 'architecture-decisions', '--open'),
            @('entry', '../x', '--list'), @('entry', 'nope', '--list'), @('entry', 'architecture-decisions', 'AD-99'), @('entry', 'C:/x', '--list'))) {
        $p = Compare-Twins ([string]::Join(' ', $a)) ((C $F) + $a) $null
        if (($p.Code -ne 2) -and ($p.Code -ne 3)) { Bad ('...exit 2 or 3 (got ' + $p.Code + ')') }
        Same '...nothing on stdout' '' $p.Out
    }
} catch {
    Bad ('the suite stopped: ' + $_.Exception.Message + ' ' + $_.InvocationInfo.PositionMessage)
} finally {
    foreach ($n in $envNames) {
        if ($null -eq $savedEnv[$n]) { [Environment]::SetEnvironmentVariable($n, [NullString]::Value) } else { [Environment]::SetEnvironmentVariable($n, [string]$savedEnv[$n]) }
    }
    try { [IO.Directory]::Delete($work, $true) } catch { Write-Host "  note: could not remove $work" }
}

Write-Host ''
Write-Host "test_wiki_lookup.ps1: $($script:pass) passed, $($script:fail) failed"
if ($script:fail -gt 0) { exit 1 }
exit 0
