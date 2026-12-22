# lib/wiki-digest.ps1 - sumela-wiki.ps1 digest (R1-21), twin of lib/wiki-digest.sh, which documents
# the page, its sections and caps, the notices, the caches and the speed plan in full. Dot-sourced
# by the dispatcher.
#   - Every variant is a full twin: the same stdout, byte for byte, and the same exit codes. The
#     two twins share the caches and the notices' state.
#   - The merges the integrity cache has not checked yet, and a remembered finding whose record file
#     changed, are judged by lib/wiki-task-merge.sh through Git Bash (sumela-wiki.sh digest
#     --integrity, silent on stdout): one implementation of the merge rules. Nothing is run when the
#     cache is up to date, the usual case. Without Git Bash the Health line says so.
#   - Invoke-WikiGit and Write-WikiNotice are redefined here, for this process only: a git call that
#     was started ahead (Start-WdgGit) answers the helper that asks for it; the helpers' notices are
#     collected.
#   - One git grep, started with the other calls, names the record files that could matter to the
#     reader; only those are read whole.
# Strings compare ordinally; lengths are UTF-8 bytes. Keep this file ASCII-only: Windows PowerShell
# 5.1 reads a script without a BOM as ANSI.

. ([IO.Path]::Combine($script:WikiToolDir, 'lib/wiki-team.ps1'))

$script:WdgSep = ' ' + [char]0x00B7 + ' '
$script:WdgMd = ' ' + [char]0x2014 + ' '
$script:WdgAr = ' ' + [char]0x2192 + ' '
$script:WdgEll = [string][char]0x2026
$script:WdgIntMax = 20; $script:WdgIntDays = 180
$script:WdgRun = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal)
$script:WdgNotes = New-Object System.Collections.Generic.List[object]
$script:WdgUsage = 'digest takes --branch [--if-record], --wip, --team or --fallback, or nothing'
$script:WdgCut = New-WtmSet
$script:WdgCaps = @{ header = 300; notices = 380; wip = 2900; current = 3040; catalog = 450; team = 400; landed = 200; log = 120; health = 120 }
$script:WdgPicked = $null; $script:WdgHome = ''; $script:WdgIfRec = $false
$script:WdgFenceRe = New-Object Regex '\A {0,3}(```|~~~)'
$script:WdgRuleRe = New-Object Regex '\A {0,3}(-{3,}|\*{3,}|_{3,})[ \t]*\z'
$script:WdgBlankRe = New-Object Regex '\A[ \t]*\z'
$script:WdgGuardRe = New-Object Regex '\A(# |Your current task|Applies when you work on|Task Ground Rules|-- end of wiki digest|tool: )'
$script:WdgDateRe = New-Object Regex '\A[0-9]{4}-[0-9]{2}-[0-9]{2}\z'
$script:WdgShaRe = New-Object Regex '\A([0-9a-f]{40}|[0-9a-f]{64})\z'

# --- The shared git inputs ----------------------------------------------------------------------------

function New-WdgProcess([string]$Dir, [string[]]$GitArgs, [string]$InputText, [bool]$Literal) {
    # one git, started: its stdout and stderr read in the background; run as Invoke-WikiGitRaw runs it
    if ($null -eq $script:WikiGitExe) {
        $g = @(Get-Command git -CommandType Application -ErrorAction SilentlyContinue)
        if ($g.Count -eq 0) { return @{ Fail = 'git is not on PATH' } }
        $script:WikiGitExe = $g[0].Path
    }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $script:WikiGitExe
    $argv = @('-C', $Dir, '-c', 'core.quotepath=off', '-c', 'core.hooksPath=/dev/null/sumela-wiki-no-hooks', '-c', 'core.fsmonitor=false') + @($GitArgs)
    if ($null -ne $psi.PSObject.Properties['ArgumentList']) { foreach ($x in $argv) { $psi.ArgumentList.Add([string]$x) } }
    else { $psi.Arguments = [string]::Join(' ', @($argv | ForEach-Object { ConvertTo-WikiArgText ([string]$_) })) }
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.StandardErrorEncoding = $script:WikiUtf8
    $psi.WorkingDirectory = $script:WdgCwd
    foreach ($n in @('GIT_DIR', 'GIT_WORK_TREE', 'GIT_COMMON_DIR', 'GIT_INDEX_FILE', 'GIT_PREFIX', 'GIT_CONFIG', 'GIT_LITERAL_PATHSPECS')) {
        if ($psi.EnvironmentVariables.ContainsKey($n)) { $psi.EnvironmentVariables.Remove($n) }
    }
    if ($Literal) { $psi.EnvironmentVariables['GIT_LITERAL_PATHSPECS'] = '1' }
    $psi.EnvironmentVariables['GIT_NO_LAZY_FETCH'] = '1'
    # the console's input encoding without a BOM while the process starts (Invoke-WikiGitRaw says why)
    $savedIn = $null
    if ($InputText -and -not $script:WdgCore) { try { $savedIn = [Console]::InputEncoding; [Console]::InputEncoding = $script:WikiUtf8 } catch { $savedIn = $null } }
    try {
        try { $p = [Diagnostics.Process]::Start($psi) } catch { return @{ Fail = [string]$_.Exception.Message } }
    } finally { if ($null -ne $savedIn) { try { [Console]::InputEncoding = $savedIn } catch { } } }
    $ms = New-Object IO.MemoryStream
    $r = @{ P = $p; Ms = $ms; Copy = $p.StandardOutput.BaseStream.CopyToAsync($ms); Err = $p.StandardError.ReadToEndAsync(); Fail = $null }
    try {
        if ($InputText) { $b = $script:WikiUtf8.GetBytes($InputText); $p.StandardInput.BaseStream.Write($b, 0, $b.Length); $p.StandardInput.BaseStream.Flush() }
    } catch [IO.IOException] { }
    try { $p.StandardInput.Close() } catch { }
    return $r
}
function Receive-WdgProcess($R) {
    # its result once: ExitCode, Bytes, Err (lines)
    if ($null -ne $R.Fail) { return [pscustomobject]@{ ExitCode = 127; Bytes = [byte[]]@(); Err = [string[]]@([string]$R.Fail) } }
    $R.P.WaitForExit(); $R.Copy.Wait()
    $errs = New-Object System.Collections.Generic.List[string]
    $et = [string]$R.Err.Result
    if ($et.Length -gt 0) { foreach ($l in $et.Split([char]10)) { $t = $l.TrimEnd([char]13); if ($t.Length -gt 0) { $errs.Add($t) } } }
    $o = [pscustomobject]@{ ExitCode = $R.P.ExitCode; Bytes = $R.Ms.ToArray(); Err = $errs.ToArray() }
    $R.P.Dispose()
    return $o
}
function Start-WdgGit([string]$Key, [string]$Dir, [string[]]$GitArgs, [string]$InputText) {
    $script:WdgRun[$Key] = @{ R = (New-WdgProcess $Dir $GitArgs $InputText (-not $Key.StartsWith('plain ', $script:WikiOrd))); Done = $null }
}
function Set-WdgAnswer([string]$Key, [int]$Rc, [string]$Line) {
    # an answer another call's output gives already
    if ($Line) { $Line += "`n" }
    $script:WdgRun[$Key] = @{ R = $null; Done = [pscustomobject]@{ ExitCode = $Rc; Bytes = $script:WikiUtf8.GetBytes($Line); Err = [string[]]@() } }
}
function Get-WdgHit([string]$Key) {
    # the result of a git call started ahead, $null when it was not
    $h = $null
    if (-not $script:WdgRun.TryGetValue($Key, [ref]$h)) { return $null }
    if ($null -eq $h.Done) { $h.Done = Receive-WdgProcess $h.R }
    return $h.Done
}
function ConvertTo-WdgText([byte[]]$Bytes) {
    # stdout as Invoke-WikiGit gives it: its lines joined with LF
    $s = $script:WikiUtf8.GetString($Bytes)
    if ($s.IndexOf([char]13) -ge 0) { $s = $s.Replace("`r`n", "`n") }
    if ($s.EndsWith("`n", $script:WikiOrd)) { $s = $s.Substring(0, $s.Length - 1) }
    return $s
}
function Invoke-WikiGit([string]$Dir, [string[]]$GitArgs, [switch]$Literal) {
    $key = [string]::Join(' ', $GitArgs)
    if (-not $Literal) { $key = 'plain ' + $Dir + ' ' + $key }
    $o = Get-WdgHit $key
    if ($null -eq $o) { $o = Receive-WdgProcess (New-WdgProcess $Dir $GitArgs '' ([bool]$Literal)) }
    return [pscustomobject]@{ ExitCode = $o.ExitCode; Out = (ConvertTo-WdgText $o.Bytes); Err = $o.Err }
}
function Write-WikiNotice([string]$Code, [string]$Text) { $script:WdgNotes.Add(@($Code, (ConvertTo-WikiSafe $Text))) }

# --- Text (_WDG_AWK_LIB) -----------------------------------------------------------------------------------

function Get-WdgLen([string]$S) { return $script:WikiUtf8.GetByteCount($S) }
function Get-WdgEll([string]$S, [int]$N) {
    # ell(): cut to N bytes with an ellipsis
    if ($script:WikiUtf8.GetByteCount($S) -le $N) { return $S }
    if ($N -lt 4) { return '' }
    return ((Get-WtmCut $S ($N - 3)) + $script:WdgEll)
}
function Get-WdgGuard([string]$S) { if ($script:WdgGuardRe.IsMatch($S)) { return '| ' + $S }; return $S }
function Get-WdgPlural([int]$N, [string]$W) { if ($N -eq 1) { return '1 ' + $W }; return [string]$N + ' ' + $W + 's' }
function Get-WdgHomePath([string]$P) { if ($script:WdgHome -and $P.StartsWith($script:WdgHome + '/', $script:WikiOrd)) { return '~' + $P.Substring($script:WdgHome.Length) }; return $P }
function Get-WdgTail([string]$P, [int]$N) {
    # tailcut(): a path's end, from a "/"
    $p1 = ConvertTo-WtSan (Get-WdgHomePath $P)
    if ((Get-WdgLen $p1) -le $N) { return $p1 }
    while ((Get-WdgLen $p1) -gt $N - 3) {
        $k = -1; if ($p1.Length -gt 1) { $k = $p1.IndexOf([char]'/', 1) }
        if ($k -lt 0) { return (Get-WdgEll $p1 $N) }
        $p1 = $p1.Substring($k)
    }
    return $script:WdgEll + $p1
}
function Read-WdgPage([string[]]$Raw) {
    # page(): T (the lines), F (in a fenced block) and Du (date_updated)
    $t = New-Object System.Collections.Generic.List[string]; $f = New-Object System.Collections.Generic.List[bool]
    $du = ''; $i = 0; $n = $Raw.Length; $lastc = -1
    if (($n -gt 0) -and ($Raw[0] -ceq '---')) {
        for ($k = 1; $k -lt $n; $k++) { if ($Raw[$k] -ceq '---') { break } }
        if ($k -lt $n) {
            for ($i = 1; $i -lt $k; $i++) {
                if ((-not $du) -and $Raw[$i].StartsWith('date_updated:', $script:WikiOrd)) {
                    $d = $Raw[$i].Substring(13).TrimStart(' ', [char]9)
                    if ($d.Length -gt 10) { $d = $d.Substring(0, 10) }
                    if ($script:WdgDateRe.IsMatch($d)) { $du = $d }
                }
            }
            $i = $k + 1
        }
    }
    for ($k = $i; $k -lt $n; $k++) { if ($Raw[$k].IndexOf('-->', $script:WikiOrd) -ge 0) { $lastc = $k } }
    $fence = ''; $inc = $false
    for (; $i -lt $n; $i++) {
        $s = $Raw[$i]
        if ($fence) { $t.Add($s); $f.Add($true); if ($s.TrimStart(' ').StartsWith($fence, $script:WikiOrd)) { $fence = '' }; continue }
        if ((-not $inc) -and $script:WdgFenceRe.IsMatch($s)) { $fence = $s.TrimStart(' ').Substring(0, 3); $t.Add($s); $f.Add($true); continue }
        $o = ''
        while ($true) {
            if ($inc) { $b = $s.IndexOf('-->', $script:WikiOrd); if ($b -lt 0) { break }; $s = $s.Substring($b + 3); $inc = $false; continue }
            $a = $s.IndexOf('<!--', $script:WikiOrd)
            if (($a -lt 0) -or (($lastc -le $i) -and ($s.IndexOf('-->', $a + 4, $script:WikiOrd) -lt 0))) { $o += $s; break }
            $o += $s.Substring(0, $a); $s = $s.Substring($a + 4); $inc = $true
        }
        if ($script:WdgBlankRe.IsMatch($o) -or $script:WdgRuleRe.IsMatch($o)) { continue }
        $t.Add($o); $f.Add($false)
    }
    return @{ T = $t.ToArray(); F = $f.ToArray(); Du = $du }
}
function Get-WdgReduced([byte[]]$Data, [int]$Size) {
    # a page's lines; of one over 32,000 B only the first 4,000 B of each "## " section, and then a
    # line U+0002 with the count of the lines after them (_wdg_pages)
    $ls = ConvertTo-WtLines $Data
    if ($Size -le 32000) { return ,$ls }
    $o = New-Object System.Collections.Generic.List[string]; $acc = 0; $om = 0
    foreach ($s in $ls) {
        if ($s.StartsWith('## ', $script:WikiOrd)) { if ($om -gt 0) { $o.Add([string][char]2 + $om); $om = 0 }; $acc = 0 }
        elseif ($acc -gt 4000) { $om++; continue }
        else { $acc += $script:WikiUtf8.GetByteCount($s) + 1; if ($acc -gt 4000) { $om++; continue } }
        $o.Add($s)
    }
    if ($om -gt 0) { $o.Add([string][char]2 + $om) }
    return ,($o.ToArray())
}
function Test-WdgLeft([string]$S) { return (($S.Length -gt 0) -and ($S[0] -eq [char]2)) }
function Get-WdgCutMark([int]$N, [string]$Hint) { $w = ' lines'; if ($N -eq 1) { $w = ' line' }; return '[cut: +' + $N + $w + $script:WdgMd + $Hint + ']' }
function Add-WdgCapped($Out, $L, [int]$Cap, [string]$Hint) {
    # capfit(): the lines within Cap bytes into $Out, whole lines, then the marker; $true when it cut
    $tot = 0; $left = 0; $some = $false; $len = New-Object int[] $L.Count
    for ($i = 0; $i -lt $L.Count; $i++) {
        if (Test-WdgLeft $L[$i]) { $n = [int]$L[$i].Substring(1); $some = $true; $left += $n; $len[$i] = (Get-WdgLen (Get-WdgCutMark $n $Hint)) + 1 } else { $left++; $len[$i] = (Get-WdgLen $L[$i]) + 1 }
        $tot += $len[$i]
    }
    if ($tot -le $Cap) { foreach ($x in $L) { if (Test-WdgLeft $x) { $Out.Add((Get-WdgCutMark ([int]$x.Substring(1)) $Hint)) } else { $Out.Add($x) } }; return $some }
    $used = 0; $k = 0
    while (($k -lt $L.Count) -and (-not (Test-WdgLeft $L[$k])) -and ($used + $len[$k] + (Get-WdgLen (Get-WdgCutMark ($left - 1) $Hint)) + 1 -le $Cap)) { $used += $len[$k]; $Out.Add($L[$k]); $left--; $k++ }
    $Out.Add((Get-WdgEll (Get-WdgCutMark $left $Hint) ($Cap - $used - 1)))
    return $true
}

# --- Inputs -------------------------------------------------------------------------------------------------------

function Initialize-WdgInputs {
    # _wdg_inputs
    $r = $script:WikiRoot
    $a = [string[]]@('rev-parse', '--show-toplevel', '--show-prefix')
    Start-WdgGit ('plain ' + $r + ' ' + [string]::Join(' ', $a)) $r $a
    if ([IO.Directory]::Exists($script:WikiDir)) { Start-WdgGit ('plain ' + $script:WikiDir + ' ' + [string]::Join(' ', $a)) $script:WikiDir $a }
    foreach ($x in @(
            , [string[]]@('config', '--show-scope', '--get-regexp', '^(sumela\.baserefs|init\.defaultbranch|remote\..+\.url|remote\..+\.promisor|extensions\.partialclone)$')
            , [string[]]@('config', '--show-scope', '--get-regexp', '^sumela\.(devkey|devkeyclaimed|teamremotes|teampullrefs)$')
            , [string[]]@('worktree', 'list', '--porcelain')
            , [string[]]@('rev-parse', '--path-format=absolute', '--git-common-dir', '--git-path', 'sumela-wiki'))) {
        Start-WdgGit ([string]::Join(' ', $x)) $r $x
    }
    $script:WdgGit = $false; $script:WdgHave = $false; $script:WdgTaskBr = $false; $script:WdgHead = ''; $script:WtBranch = ''; $script:WtTaskBr = $false
    $script:WtmMeRaw = ''; $script:WtmMe = ''
    $script:WtmEpoch = Get-WikiUnixNow
    $script:WtNow = Get-WtmIso $script:WtmEpoch
    $script:WtNow1 = Get-WtmIso ($script:WtmEpoch + 86400)
    $script:WtmC14 = Get-WtmIso ($script:WtmEpoch - 14 * 86400)
    if (-not (Initialize-WikiWorkTree)) { return }
    $script:WdgGit = $true
    $script:WdgWts = New-Object System.Collections.Generic.List[object]
    $cur = $null
    foreach ($l in (Get-WikiTextLines (Invoke-WikiTopGit @('worktree', 'list', '--porcelain')).Out)) {
        if ($l.StartsWith('worktree ', $script:WikiOrd)) { $cur = @{ P = $l.Substring(9); B = '-'; H = '' }; $script:WdgWts.Add($cur) }
        elseif ($null -eq $cur) { continue }
        elseif ($l.StartsWith('HEAD ', $script:WikiOrd)) { $cur.H = $l.Substring(5) }
        elseif ($l.StartsWith('branch ', $script:WikiOrd)) { $cur.B = $l.Substring(7) }
    }
    foreach ($w in $script:WdgWts) {
        if (($w.P -cne $script:WikiTop) -or -not $w.H) { continue }
        if ($w.B -cne '-') { Set-WdgAnswer 'symbolic-ref -q HEAD' 0 $w.B } else { Set-WdgAnswer 'symbolic-ref -q HEAD' 1 '' }
        if ($w.H.Trim('0').Length -gt 0) { $script:WdgHead = $w.H; Set-WdgAnswer 'rev-parse -q --verify HEAD^{commit}' 0 $w.H }
        break
    }
    Initialize-WtmCfg
    if ($script:WtmMeRaw) { Set-WdgAnswer 'config --local --get sumela.devKey' 0 $script:WtmMeRaw } else { Set-WdgAnswer 'config --local --get sumela.devKey' 1 '' }
    if (-not (Import-WikiBases)) { Exit-WikiInternal 'cannot read the bases (git''s message is above)' }
    if (-not (Find-WikiHeadBase)) { Exit-WikiInternal 'cannot read HEAD and the bases (git''s message is above)' }
    Initialize-WtBranch
    $script:WdgTaskBr = $script:WtTaskBr
    $script:WdgHave = [bool]$script:WikiTopRel -and [bool]$script:WikiFirstBase
    if ($script:WikiTopRel -and ($script:WdgTaskBr -or -not $script:WikiFirstBase) -and [IO.Directory]::Exists([IO.Path]::Combine($script:WikiDir, '_tasks'))) {
        $x = [string[]]@('ls-files', '--', ($script:WikiTopRel + '/_tasks'))
        Start-WdgGit ([string]::Join(' ', $x)) $script:WikiTop $x
    }
}
function Get-WdgNotBases {
    $o = New-Object System.Collections.Generic.List[string]
    $o.Add('--not'); foreach ($b in $script:WikiBaseRefs) { $o.Add($b) }; $o.Add('--')
    return ,($o.ToArray())
}
function Start-WdgRefs {
    $x = New-Object System.Collections.Generic.List[string]
    foreach ($y in @('for-each-ref', '--sort=-committerdate', '--format=%(refname)%09%(committerdate:unix)%09%(symref)%09%(tree)')) { $x.Add($y) }
    foreach ($b in $script:WikiBaseRefs) { $x.Add('--no-merged=' + $b) }
    $x.Add('refs/heads'); $x.Add('refs/remotes')
    Start-WdgGit ([string]::Join(' ', $x.ToArray())) $script:WikiTop $x.ToArray()
}
function Start-WdgBranch([string]$Dir, [string]$Rev) {
    Start-WdgGit 'wdg-commits' $Dir (@('log', '--no-merges', '--no-renames', '--name-only', '--format=%x01%ct', '-n', '100', $Rev) + (Get-WdgNotBases))
    Start-WdgGit 'wdg-status' $Dir @('--no-optional-locks', 'status', '--porcelain=v1', '-z', '--no-renames', '--untracked-files=normal')
}
$script:WdgPageNames = @('active-project-context', '_INDEX', '_LOG', 'architecture-decisions')
function Start-WdgPages {
    if (-not $script:WdgHave) { return }
    $t = ''
    foreach ($p in $script:WdgPageNames) { $t += $script:WikiHeadBase + ':' + $script:WikiTopRel + '/' + $p + '.md' + "`n" }
    Start-WdgGit 'wdg-pages' $script:WikiTop @('cat-file', '--batch=%(objecttype) %(objectsize)') $t
}
function Read-WdgPages {
    # _wdg_pages: WdgPage (per page: Size, Where, Data), WdgLint, WdgLog (the 2 newest headers), WdgAds
    $pg = New-Object object[] 4
    $h = Get-WdgHit 'wdg-pages'
    if ($null -ne $h) {
        $d = $h.Bytes; $pos = 0
        for ($n = 0; $n -lt 4; $n++) {
            if ($pos -ge $d.Length) { break }
            $e = [Array]::IndexOf($d, [byte]10, $pos); if ($e -lt 0) { break }
            $hd = $script:WikiUtf8.GetString($d, $pos, $e - $pos); $pos = $e + 1
            if ($hd -cmatch '\Ablob [0-9]+\z') { $sz = [int]$hd.Substring(5); $pg[$n] = @{ Size = $sz; Where = 'base'; Data = (Get-WtSlice $d $pos $sz) }; $pos += $sz + 1 }
        }
    }
    for ($n = 0; $n -lt 4; $n++) {
        if ($null -ne $pg[$n]) { continue }
        $f = [IO.Path]::Combine($script:WikiDir, $script:WdgPageNames[$n] + '.md')
        $pg[$n] = @{ Size = -1; Where = 'here'; Data = [byte[]]@() }
        if (Test-WikiCopyFile $script:WikiDir ($script:WdgPageNames[$n] + '.md')) {
            $b = [IO.File]::ReadAllBytes($f)
            $sz = $b.Length; if (($sz -gt 0) -and ($b[$sz - 1] -ne 10)) { $sz++ }
            if ($b.Length -gt 0) { $pg[$n].Size = $sz; $pg[$n].Data = $b }
        }
    }
    $script:WdgPage = $pg
    # the log's headers
    $script:WdgLint = ''; $d1 = ''; $d2 = ''; $t1 = ''; $t2 = ''
    $b = $pg[2].Data; $o = Get-WikiBodyStart $b
    foreach ($m in [regex]::Matches($script:WikiUtf8.GetString($b, $o, $b.Length - $o).Replace([char]0, [char]1), '(?m)^## \[([0-9]{4}-[0-9]{2}-[0-9]{2})\][ \t]*([^\n]*)')) {
        $dt = $m.Groups[1].Value; $t = $m.Groups[2].Value; if ($t.EndsWith("`r", $script:WikiOrd)) { $t = $t.Substring(0, $t.Length - 1) }
        if (($t -cmatch '\Alint([ \t|]|\z)') -and ($t -cnotmatch '\Alint[ \t]*\|[ \t]*Auto memory update') -and ([string]::CompareOrdinal($dt, $script:WdgLint) -gt 0)) { $script:WdgLint = $dt }
        if ([string]::CompareOrdinal($dt, $d1) -ge 0) { $d2 = $d1; $t2 = $t1; $d1 = $dt; $t1 = $t } elseif ([string]::CompareOrdinal($dt, $d2) -ge 0) { $d2 = $dt; $t2 = $t }
    }
    $script:WdgLog = New-Object System.Collections.Generic.List[object]
    if ($d1) { $script:WdgLog.Add(@($d1, $t1)) }; if ($d2) { $script:WdgLog.Add(@($d2, $t2)) }
    # the decision register's entries
    $b = $pg[3].Data; $o = Get-WikiBodyStart $b
    $fence = $false; $id = -1
    $ad = New-Object 'System.Collections.Generic.Dictionary[int,object]'
    foreach ($m in [regex]::Matches($script:WikiUtf8.GetString($b, $o, $b.Length - $o).Replace([char]0, [char]1), '(?m)^(?:(?<f> {0,3}(?:```|~~~))|(?<h>##+[ \t]+AD-)(?<n>[0-9]+)|(?<s>[ \t]*(?:[-*][ \t]+)?(?:\*\*)?[Ss]tatus(?:\*\*)?:))(?<r>[^\n]*)')) {
        if ($m.Groups['f'].Success) { $fence = -not $fence; continue }
        if ($fence) { continue }
        $x = $m.Groups['r'].Value; if ($x.EndsWith("`r", $script:WikiOrd)) { $x = $x.Substring(0, $x.Length - 1) }
        if ($m.Groups['h'].Success) {
            if ($m.Groups['n'].Length -gt 9) { $id = -1; continue }
            $id = [int]$m.Groups['n'].Value
            $x = $x -creplace ('\A[ \t]*(:|\.|-|' + [char]0x2014 + '|' + [char]0x2013 + ')?[ \t]*'), ''
            $ad[$id] = @{ T = $x; S = '' }
        } elseif (($id -ge 0) -and (-not $ad[$id].S)) {
            $x = (ConvertTo-WtLowerAscii $x) -creplace '\A(\*\*)?[ \t]*', ''
            if (-not $x) { $x = '-' }
            $ad[$id].S = $x
        }
    }
    $keys = New-Object int[] $ad.Count; $ad.Keys.CopyTo($keys, 0); [Array]::Sort($keys); [Array]::Reverse($keys)
    $script:WdgAds = New-Object System.Collections.Generic.List[object]
    foreach ($k in $keys) { $script:WdgAds.Add(@($k, ($ad[$k].S -cnotmatch '\A(superseded|deprecated|rejected|withdrawn)'), $ad[$k].T)) }
}

# --- Section 1: the header -------------------------------------------------------------------------------------

function Initialize-WdgTool {
    if ($script:WdgGit) { $script:WdgTool = Get-WtToolPath } else { $script:WdgTool = $script:WikiToolDir + '/sumela-wiki.sh' }
    $script:WdgHome = ''
    $h = [string]$env:HOME
    if (($h.Length -gt 1) -and $h.StartsWith('/', $script:WikiOrd)) { if ($h.EndsWith('/', $script:WikiOrd)) { $h = $h.Substring(0, $h.Length - 1) }; $script:WdgHome = $h }
}
function Get-WdgHeader {
    $dot = $script:WdgSep
    $t = ConvertTo-WtSan (Get-WdgHomePath $script:WdgTool)
    if ((Get-WdgLen $t) -gt 160) {
        $e = $t
        while ((Get-WdgLen $e) -gt 100) { $k = $e.IndexOf([char]'/', 1); if ($k -lt 0) { break }; $e = $e.Substring($k) }
        if ((Get-WdgLen $e) -gt 110) { $e = '' }
        $t = (Get-WtmCut $t (157 - (Get-WdgLen $e) - 27)) + $script:WdgEll + $e + ' (digest --fallback: whole)'
    }
    $t2 = 'tool: ' + $t + ' (PowerShell: .ps1)'
    if (-not $script:WdgGit) { $l = 'SumelaOS wiki digest: not a git work tree' }
    else {
        if ($script:WtBranch) { $b = Get-WdgEll (ConvertTo-WtSan $script:WtBranch) 60 } else { $b = 'detached HEAD' }
        if ($script:WdgHead) { $hd = ' @ ' + $script:WdgHead.Substring(0, 10) } else { $hd = ' (no commit yet)' }
        $ft = $script:WtmFetch; if ($ft -cmatch '\A[0-9]') { $ft = 'last fetch ' + $ft.Substring(0, 16) + 'Z' }
        $avail = 300 - (Get-WdgLen $t2) - 2
        $bn = ''; if ($script:WikiHeadBase) { $bn = ConvertTo-WtSan (Get-WikiShortRef $script:WikiHeadBase) }
        $bh = ''; if ($script:WikiHeadBaseHow -ceq 'nearest') { $bh = 'nearest of ' + $script:WikiBaseRefs.Length }
        $l = 'SumelaOS wiki digest: ' + $b + $hd
        if ($bn) { $base = 'base ' } else { $base = 'no base' }
        $dl = Get-WdgLen $dot
        $room = $avail - (Get-WdgLen $l) - $dl - $base.Length - $dl - $ft.Length
        if (($room -lt 12) -and ($b -cne 'detached HEAD')) { $l = 'digest: ' + $b + $hd; $room = $avail - (Get-WdgLen $l) - $dl - $base.Length - $dl - $ft.Length }
        if ($bn) {
            if ($room -lt 8) { $base = ''; $bn = '' }
            else {
                $w = 40; if ($room -lt 40) { $w = $room }
                $bn = Get-WdgEll $bn $w
                if ($bh -and ((Get-WdgLen $bn) + $bh.Length + 3 -le $room)) { $bn += ' (' + $bh + ')' }
            }
        }
        if ($base) { $l += $dot + $base + $bn }
        if ((Get-WdgLen $l) + $dl + $ft.Length -le $avail) { $l += $dot + $ft }
        $l = Get-WtmCut $l $avail
    }
    return ,([string[]]@($l, $t2))
}

# --- Section 4: current state --------------------------------------------------------------------------------------

function Get-WdgCurrent {
    $out = New-Object System.Collections.Generic.List[string]
    $pg = $script:WdgPage[0]; $sz = [int]$pg.Size; $bud = [int](Get-WikiBudget 'wiki-page' 'active-project-context.md')
    $rel = Get-WdgEll (ConvertTo-WtSan ($script:WikiRel + '/active-project-context.md')) 120
    if ($sz -lt 0) { $out.Add('# Current state'); $out.Add('(no active-project-context.md on the base or in this checkout)'); return ,$out }
    $raw = Get-WdgReduced $pg.Data $sz
    $mx = 0; if ($sz -le 16000) { foreach ($x in $raw) { $n = Get-WdgLen $x; if ($n -gt $mx) { $mx = $n } } }
    $p = Read-WdgPage $raw
    $src = 'this checkout'; if ($pg.Where -ceq 'base') { $src = 'base' }
    $l = '# Current state (' + $src; if ($p.Du) { $l += ', ' + $p.Du }
    $out.Add($l + ')')
    $heads = New-Object System.Collections.Generic.List[string]; $secs = New-Object System.Collections.Generic.List[object]
    $heads.Add(''); $secs.Add((New-Object System.Collections.Generic.List[string]))
    $focus = $false; $old = $false
    for ($i = 0; $i -lt $p.T.Length; $i++) {
        $s = $p.T[$i]
        if (-not $p.F[$i]) {
            if ($s.StartsWith('# ', $script:WikiOrd)) { continue }
            if ($s.StartsWith('## ', $script:WikiOrd)) {
                $heads.Add((ConvertTo-WtSan $s)); $secs.Add((New-Object System.Collections.Generic.List[string]))
                if ($s -cmatch '\A## Focus[ \t]*\z') { $focus = $true }
                if ($s -cmatch '\A## Active (Work|Sprint)') { $old = $true }
                continue
            }
            if (($heads.Count -eq 1) -and $s.StartsWith('>', $script:WikiOrd)) { continue }
        }
        if (Test-WdgLeft $s) { $secs[$secs.Count - 1].Add($s) } else { $secs[$secs.Count - 1].Add((Get-WdgGuard (ConvertTo-WtSan $s))) }
    }
    if ($focus -and -not $old) {
        $L2 = New-Object System.Collections.Generic.List[string]
        for ($k = 0; $k -lt $heads.Count; $k++) { if ($k -gt 0) { $L2.Add($heads[$k]) }; foreach ($x in $secs[$k]) { $L2.Add($x) } }
        $tot = 0; foreach ($x in $L2) { if (Test-WdgLeft $x) { $tot += $bud } else { $tot += (Get-WdgLen $x) + 1 } }
        if ($tot -gt $bud) { for ($i = 0; $i -lt $L2.Count; $i++) { $L2[$i] = Get-WdgEll $L2[$i] 400 } }
        if ($L2.Count -eq 0) { $out.Add('(the page is empty)') }
        if (Add-WdgCapped $out $L2 $bud ('over the page budget (W01): ' + $rel)) { [void]$script:WdgCut.Add('current') }
        if ($sz -gt $bud) { $script:WdgW01 = $sz }
        return ,$out
    }
    # a legacy page
    $skip = $false; $ks = New-Object System.Collections.Generic.List[int]; $z = New-Object System.Collections.Generic.List[int]
    for ($k = 0; $k -lt $heads.Count; $k++) {
        if ($heads[$k].StartsWith('## Active Work', $script:WikiOrd)) { $skip = $true; continue }
        if ($secs[$k].Count -eq 0) { continue }
        $n = 0; if ($k -gt 0) { $n = (Get-WdgLen $heads[$k]) + 1 }
        for ($i = 0; $i -lt $secs[$k].Count; $i++) { $secs[$k][$i] = Get-WdgEll $secs[$k][$i] 400; if (Test-WdgLeft $secs[$k][$i]) { $n += 2500 } else { $n += (Get-WdgLen $secs[$k][$i]) + 1 } }
        $ks.Add($k); $z.Add($n)
    }
    $m = $ks.Count; $got = New-Object int[] $m; $left = 2500; $open = $m; $cutn = 0
    while ($open -gt 0) {
        $share = [int][Math]::Floor($left / $open); $hit = $false
        for ($i = 0; $i -lt $m; $i++) { if (($got[$i] -eq 0) -and ($z[$i] -le $share)) { $got[$i] = $z[$i]; $left -= $z[$i]; $open--; $hit = $true } }
        if (-not $hit) { for ($i = 0; $i -lt $m; $i++) { if ($got[$i] -eq 0) { $got[$i] = $share; $cutn++ } }; break }
    }
    if ($skip -or ($cutn -gt 0)) {
        $x = '[a legacy page, ' + $sz + ' B: '
        if ($skip) { $x += 'its per-developer section is left out'; if ($cutn -gt 0) { $x += ' and ' } }
        if ($cutn -gt 0) { $x += 'the rest is cut to 2,500 B' }
        $out.Add($x + ' until it is compacted]')
        if (($sz -le 16000) -and ($raw.Length -le 2000) -and ($mx -le 2000)) { $out.Add('[when the task needs the rest, you may Read ' + $rel + ' whole, later]') }
        [void]$script:WdgCut.Add('current')
    }
    if (($m -eq 0) -and -not $skip) { $out.Add('(the page is empty)') }
    for ($j = 0; $j -lt $m; $j++) {
        $L2 = New-Object System.Collections.Generic.List[string]
        if ($ks[$j] -gt 0) { $L2.Add($heads[$ks[$j]]) }
        foreach ($x in $secs[$ks[$j]]) { $L2.Add($x) }
        [void](Add-WdgCapped $out $L2 $got[$j] 'the page')
    }
    return ,$out
}

# --- Sections 5, 7 and 8: the catalog head, recently landed, the log ----------------------------------------------------

function Get-WdgCatalog {
    $dot = $script:WdgSep; $ar = $script:WdgAr
    $out = New-Object System.Collections.Generic.List[string]
    $out.Add('# Catalog')
    $p = 'Pointers: decisions' + $ar + 'entry architecture-decisions --list' + $dot + 'debt' + $ar + 'entry tech-debt-and-known-issues --list' + $dot + 'pages' + $ar + 'catalog index' + $dot + 'anything' + $ar + 'search "<terms>"'
    $out.Add($p)
    $room = 450 - 10 - (Get-WdgLen $p) - 1
    $d = ''; $n = $script:WdgAds.Count; $f = 0; $tl = New-Object System.Collections.Generic.List[string]
    foreach ($a in $script:WdgAds) {
        if (-not $a[1]) { continue }
        $f++
        if ($tl.Count -lt 3) { $tl.Add('AD-' + ([int]$a[0]).ToString('00', [Globalization.CultureInfo]::InvariantCulture) + ' ' + (ConvertTo-WtSan $a[2])) }
    }
    if ($n -gt 0) {
        $d = 'Decisions: ' + $f + ' in force'; if ($n -gt $f) { $d += ' of ' + $n }
        $k = $tl.Count
        if ($k -gt 0) {
            $d += '; newest: '; $w = [int][Math]::Truncate((170 - (Get-WdgLen $d) - ($k - 1) * (Get-WdgLen $dot)) / $k)
            for ($i = 0; $i -lt $k; $i++) { if ($i -gt 0) { $d += $dot }; $d += Get-WdgEll $tl[$i] $w }
        }
        $room -= (Get-WdgLen $d) + 1
    }
    $pg = Read-WdgPage (Get-WdgReduced $script:WdgPage[1].Data ([int]$script:WdgPage[1].Size))
    $core = $false; $C2 = New-Object System.Collections.Generic.List[string]; $seen = New-WtmSet
    for ($i = 0; $i -lt $pg.T.Length; $i++) {
        if ($pg.F[$i]) { continue }
        $s = $pg.T[$i]
        if ($s.StartsWith('## ', $script:WikiOrd)) { $core = $s.StartsWith('## Core', $script:WikiOrd); continue }
        if (-not $core) { continue }
        $x = ''
        $a1 = $s.IndexOf('[[', $script:WikiOrd)
        if ($a1 -ge 0) { $x = $s.Substring($a1 + 2); $b1 = $x.IndexOf(']]', $script:WikiOrd); if ($b1 -ge 0) { $x = $x.Substring(0, $b1) } else { $x = '' }; $b1 = $x.IndexOfAny([char[]]@([char]'|', [char]'#')); if ($b1 -ge 0) { $x = $x.Substring(0, $b1) } }
        else {
            $a1 = $s.IndexOf('](', $script:WikiOrd)
            if ($a1 -ge 0) { $x = $s.Substring($a1 + 2); $b1 = $x.IndexOf([char]')'); if ($b1 -ge 0) { $x = $x.Substring(0, $b1) } else { $x = '' }; $b1 = $x.IndexOf([char]'#'); if ($b1 -ge 0) { $x = $x.Substring(0, $b1) }; if ($x.EndsWith('.md', $script:WikiOrd)) { $x = $x.Substring(0, $x.Length - 3) } }
        }
        $x = ConvertTo-WtSan $x
        if ($x -and $seen.Add($x)) { $C2.Add((Get-WdgEll $x 60)) }
    }
    $m = $C2.Count
    if ($m -gt 0) {
        $l = 'Core pages: '; $k = 0
        for ($i = 0; $i -lt $m; $i++) {
            $t = $C2[$i]; if ($k -gt 0) { $t = ', ' + $t }
            $r = 0; if ($i -lt $m - 1) { $r = (', +' + ($m - $i - 1) + ' more').Length }
            if ((Get-WdgLen $l) + (Get-WdgLen $t) + $r + 1 -gt $room) { break }
            $l += $t; $k++
        }
        if ($k -lt $m) { if ($k -gt 0) { $l += ', ' }; $l += '+' + ($m - $k) + ' more'; [void]$script:WdgCut.Add('catalog') }
        if ((Get-WdgLen $l) + 1 -le $room) { $out.Add($l) }
    }
    if ($d) { $out.Add($d) }
    return ,$out
}
function Get-WdgLanded {
    $out = New-Object System.Collections.Generic.List[string]
    $h = Get-WdgHit 'wdg-landed'
    if ($null -eq $h) { return ,$out }
    $t = ConvertTo-WdgText $h.Bytes
    foreach ($l in (Get-WikiTextLines $t)) {
        $k = $l.IndexOf([char]9); if ($k -lt 0) { continue }
        if ($out.Count -eq 0) { $out.Add('# Recently landed') }
        $x = $l.Substring($k + 1)
        $m = [regex]::Match($x, '\AMerge (?:remote-tracking )?branch ''([^'']+)''')
        if ($m.Success) { $x = $m.Groups[1].Value + ($x.Substring($m.Length) -creplace '\A into [^ ]+', '') }
        else {
            $m = [regex]::Match($x, '\AMerge pull request (#[0-9]+) from [^ /]+/([^ ]+)\z')
            if (-not $m.Success) { $m = [regex]::Match($x, '\AMerged in (?<2>[^ ]+) \(pull request (?<1>#[0-9]+)\)\z') }
            if ($m.Success) { $x = $m.Groups[2].Value + ' (' + $m.Groups[1].Value + ')' }
        }
        $out.Add((Get-WdgEll ('- ' + $l.Substring(0, $k) + ' ' + (ConvertTo-WtSan $x)) 59))
    }
    return ,$out
}
function Get-WdgLogLines {
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($x in $script:WdgLog) { if ($out.Count -eq 0) { $out.Add('# Log') }; $out.Add((Get-WdgEll ('- ' + $x[0] + ' ' + (ConvertTo-WtSan $x[1])) 56)) }
    return ,$out
}

# --- Section 3: your work --------------------------------------------------------------------------------------------------

function Get-WdgOwn {
    # _wdg_own: the reader's open tasks, the most recently updated first, with where each goes on
    $rows = New-Object System.Collections.Generic.List[object]
    $br = New-WtmMap; foreach ($w in $script:WdgWts) { $br[$w.P] = $w.B }
    foreach ($o in $script:WtmOwnOut) {
        $as = ''; $aw = ''; $ab = ''
        foreach ($c in $o.Places) { if ($br.ContainsKey($c[0]) -and ([string]$br[$c[0]] -ceq ('refs/heads/' + $c[2])) -and ([string]::CompareOrdinal($c[1], $as) -gt 0)) { $as = $c[1]; $aw = $c[0]; $ab = $c[2] } }
        $k = 'r'; $f = $o.Place; $wt = ''; $b = ''
        if ($o.Kind -ceq 'w') { $wt = $o.Place; $f = $wt + '/' + $script:WikiTopRel + '/_tasks/' + $o.Key + '.md'; $k = 'b'; if ($wt -ceq $script:WikiTop) { $k = 'h' } }
        if ($as) { $wt = $aw; $b = $ab; $k = 'w'; if ($wt -ceq $script:WikiTop) { $k = 'h' }; $f = $wt + '/' + $script:WikiTopRel + '/_tasks/' + $o.Key + '.md' }
        $rows.Add([pscustomobject]@{ Key = $o.Key; Status = $o.Status; Where = $k; File = $f; Wt = $wt; Br = $b; CpS = $o.CpS; CpB = $o.CpB; CpN = $o.CpN; Title = $o.Title; Blob = $o.Blob; RDate = $o.RDate; RSec = $o.RSec })
    }
    $a = $rows.ToArray()
    [Array]::Sort($a, [Comparison[object]]{ param($x, $y)
        $c = Compare-WtmCp $y.RDate $x.RDate; if ($c -ne 0) { return $c }
        if ($x.RSec -ne $y.RSec) { if ($y.RSec -gt $x.RSec) { return 1 }; return -1 }
        return [string]::CompareOrdinal($y.Key, $x.Key) })
    return ,$a
}
function Get-WdgCounts($Rows, [int]$Max) {
    # _wdg_counts: N (each with Rules, Decisions, Superseded and its place) and More
    $n = [Math]::Min($Rows.Count, $Max)
    $need = New-Object System.Text.StringBuilder; $nb = 0
    for ($i = 0; $i -lt $n; $i++) { if ($Rows[$i].File -cnotmatch '\A(/|[A-Za-z]:/)') { [void]$need.Append($Rows[$i].Blob).Append("`n"); $nb++ } }
    $data = $null; $pos = 0
    if ($nb -gt 0) {
        $r = Invoke-WikiGitRaw @('cat-file', '--batch') $need.ToString()
        if ($r.ExitCode -ne 0) { Write-WikiGitErr $r; Exit-WikiInternal 'git cat-file failed (the reader''s tasks)' }
        $data = $r.Out
    }
    $out = New-Object System.Collections.Generic.List[object]
    for ($i = 0; $i -lt $n; $i++) {
        $x = $Rows[$i]; $ls = [string[]]@()
        if ($x.File -cmatch '\A(/|[A-Za-z]:/)') { if ([IO.File]::Exists($x.File)) { $ls = Read-WtLines $x.File } }
        else {
            $e = [Array]::IndexOf($data, [byte]10, $pos)
            if ($e -ge 0) { $m = [regex]::Match($script:WikiUtf8.GetString($data, $pos, $e - $pos), ' blob ([0-9]+)\z'); $pos = $e + 1; if ($m.Success) { $sz = [int]$m.Groups[1].Value; $ls = ConvertTo-WtLines (Get-WtSlice $data $pos $sz); $pos += $sz + 1 } }
        }
        $sc = Get-WtScan $ls; $nr = 0; $nd = 0; $ns = 0
        foreach ($id in $sc.Ids) { $lt = $sc.Lt[$id]; foreach ($c in $sc.Cl[$id]) { if ($lt -ceq 'R') { if (-not $c.St) { $nr++ } } elseif ($lt -ceq 'D') { if ($c.St) { $ns++ } else { $nd++ } } } }
        $w = $x.Wt; if ($x.Where -ceq 'r') { $w = Get-WikiShortRef $x.File }
        $out.Add([pscustomobject]@{ Key = $x.Key; Status = $x.Status; Where = $x.Where; Place = $w; R = $nr; D = $nd; S = $ns; CpS = $x.CpS; CpB = $x.CpB; CpN = $x.CpN; Title = $x.Title })
    }
    return @{ N = $out; More = ($Rows.Count - $n) }
}
function Test-WdgStale([string]$Dir, [string]$Stamp) {
    # _wdg_stale
    if (-not $script:WtmStampRe.IsMatch($Stamp)) { return $false }
    $t0 = [DateTime]::ParseExact($Stamp, "yyyy-MM-dd'T'HH:mm:ss'Z'", [Globalization.CultureInfo]::InvariantCulture, ([Globalization.DateTimeStyles]::AssumeUniversal -bor [Globalization.DateTimeStyles]::AdjustToUniversal))
    $lim = (Get-WtmEpoch $t0) + 60; $pre = $script:WikiTopRel + '/'
    $h = Get-WdgHit 'wdg-commits'
    if ($null -ne $h) {
        $new = $false
        foreach ($l in (Get-WikiTextLines (ConvertTo-WdgText $h.Bytes))) {
            if ($l.StartsWith([string][char]1, $script:WikiOrd)) { $v = 0L; [void][long]::TryParse($l.Substring(1), [ref]$v); $new = ($v -gt $lim); continue }
            if ($new -and ($l.Length -gt 0) -and -not $l.StartsWith($pre, $script:WikiOrd)) { return $true }
        }
    }
    if (-not $Dir) { return $false }
    $h = Get-WdgHit 'wdg-status'
    if ($null -eq $h) { return $false }
    $n = 0
    foreach ($e in $script:WikiUtf8.GetString($h.Bytes).Split([char]0)) {
        if (($e.Length -lt 4) -or ($e[2] -ne ' ')) { continue }
        $x = $e.Substring(0, 2); $p = $e.Substring(3)
        if ($x.EndsWith('D', $script:WikiOrd) -or ($x -ceq 'D ') -or $p.StartsWith($pre, $script:WikiOrd)) { continue }
        $n++; if ($n -gt 300) { break }
        $f = $Dir + '/' + $p
        if ([IO.File]::Exists($f) -or [IO.Directory]::Exists($f)) { if ((Get-WtmEpoch ([IO.File]::GetLastWriteTimeUtc($f))) -gt $lim) { return $true } }
    }
    return $false
}
function Get-WdgLegacy {
    # _wdg_legacy: Path and Lines of this branch's newest legacy ground rules, $null when there are none
    if ((-not $script:WdgTaskBr) -or ($script:WikiHeadBaseHow -ceq 'unborn')) { return $null }
    $sr = $script:WikiSummariesRel
    if ($sr.StartsWith($script:WikiRel + '/', $script:WikiOrd)) { if (-not $script:WikiTopRel) { return $null }; $rel = $script:WikiTopRel + $sr.Substring($script:WikiRel.Length) }
    elseif (Test-WikiAbsolute $sr) { return $null }
    else { $rel = $script:WikiPrefix + $sr }
    if (-not [IO.Directory]::Exists($script:WikiSummariesDir) -or (Test-WikiIsLink $script:WikiSummariesDir)) { return $null }
    Start-WdgGit 'wdg-sum-added' $script:WikiTop @('log', '--first-parent', '--no-merges', '--no-renames', '--diff-filter=A', '--name-only', '--format=', ($script:WikiHeadBase + '..HEAD'), '--', ($rel + '/'))
    Start-WdgGit 'wdg-sum-new' $script:WikiTop @('ls-files', '-o', '--', ($rel + '/'))
    $names = New-WtmSet
    foreach ($k in @('wdg-sum-added', 'wdg-sum-new')) {
        $h = Get-WdgHit $k
        if ($h.ExitCode -ne 0) { Write-WikiGitErr $h; Exit-WikiInternal 'git could not list this branch''s session summaries' }
        foreach ($l in (Get-WikiTextLines (ConvertTo-WdgText $h.Bytes))) {
            if (-not $l.StartsWith($rel + '/', $script:WikiOrd)) { continue }
            $n = $l.Substring($rel.Length + 1)
            if ($n.EndsWith('.md', $script:WikiOrd) -and ($n.IndexOf([char]'/') -lt 0)) { [void]$names.Add($n) }
        }
    }
    $a = @($names); [Array]::Sort($a, [StringComparer]::Ordinal); [Array]::Reverse($a)
    $best = $null; $lines = $null; $c = 0
    foreach ($n in $a) {
        $f = [IO.Path]::Combine($script:WikiSummariesDir, $n)
        if (-not (Test-WikiRegularFile $f)) { continue }
        $c++; if ($c -gt 20) { break }
        $raw = Read-WtLines $f; if ($raw.Length -eq 0) { continue }
        $b = ''
        if ($raw[0] -ceq '---') { for ($k = 1; $k -lt $raw.Length; $k++) { if ($raw[$k] -ceq '---') { break }; if ((-not $b) -and $raw[$k].StartsWith('branch:', $script:WikiOrd)) { $b = $raw[$k].Substring(7).Trim(' ', [char]9); if (($b.Length -ge 2) -and (($b.StartsWith('"', $script:WikiOrd) -and $b.EndsWith('"', $script:WikiOrd)) -or ($b.StartsWith("'", $script:WikiOrd) -and $b.EndsWith("'", $script:WikiOrd)))) { $b = $b.Substring(1, $b.Length - 2) } } } }
        if ($b -and ($b -cne $script:WtBranch)) { continue }
        if ((-not $b) -and $best) { continue }
        $pg = Read-WdgPage $raw; $on = $false; $has = $false; $t = New-Object System.Collections.Generic.List[string]
        for ($i = 0; $i -lt $pg.T.Length; $i++) {
            if ((-not $pg.F[$i]) -and ($pg.T[$i] -cmatch '\A##? ')) { if ($on) { break }; $on = $pg.T[$i].StartsWith('## Task Ground Rules', $script:WikiOrd); if ($on) { $has = $true }; continue }
            if ($on) { $t.Add($pg.T[$i]) }
        }
        if (-not $has) { continue }
        $best = $sr + '/' + $n; $lines = $t
        if ($b) { break }
    }
    if ((-not $best) -or ($lines.Count -eq 0) -or (($lines.Count -eq 1) -and ((ConvertTo-WtLowerAscii $lines[0]) -cmatch '\A[-* ]*(none|n/a|-)[ .]*\z'))) { return $null }
    $o = New-Object System.Collections.Generic.List[string]
    foreach ($x in $lines) { $o.Add((Get-WdgGuard (ConvertTo-WtSan $x))) }
    return @{ Path = $best; Lines = $o }
}
function Start-WdgPick {
    # the records a rule can pick, asked with the other inputs: the files, tracked or not, that hold
    # the branch's block heading or the reader's key (the filter bash runs as one grep)
    if ((-not $script:WikiTopRel) -or -not ($script:WtBranch -or $script:WtmMeRaw)) { return }
    $x = @('grep', '-l', '-z', '-F', '--untracked', '--no-exclude-standard')
    if ($script:WtBranch) { $x += @('-e', ('### ' + $script:WtBranch)) }
    if ($script:WtmMeRaw) { $x += @('-e', $script:WtmMeRaw) }
    Start-WdgGit 'wdg-pick' $script:WikiTop ($x + @('--', ($script:WikiTopRel + '/_tasks/')))
}
function Test-WdgPick {
    # _wt_resolve_pick, once per run
    if ($null -eq $script:WdgPicked) {
        $script:WtScanFew = $true; $h = Get-WdgHit 'wdg-pick'
        if (($null -ne $h) -and ($h.ExitCode -le 1)) {
            $script:WtScanNames = New-WtmSet
            foreach ($f in $script:WikiUtf8.GetString($h.Bytes).Split([char]0)) { if ($f) { [void]$script:WtScanNames.Add($f.Substring($f.LastIndexOf([char]'/') + 1)) } }
        }
        $script:WdgPicked = [bool](Find-WtRecord)
    }
    return $script:WdgPicked
}
function Get-WdgHeadline([string]$S) {
    $id = Get-WtIdOf $S; $dot = [string][char]0x00B7
    $t = $S -creplace ('\A- D[0-9]+ ' + $dot + ' [^ ]+ ' + $dot + ' '), ''
    $by = ''
    if ($t.StartsWith('user ' + $dot + ' ', $script:WikiOrd)) { $t = $t.Substring(7) } elseif ($t.StartsWith('agent ' + $dot + ' ', $script:WikiOrd)) { $t = $t.Substring(8); $by = ' [agent]' }
    $e = Get-WtEnt $S 'D'; $h = ''
    if ($e.Home -and ($e.Home -cne 'task') -and ($e.Home -cne 'session')) { $h = $script:WdgAr + $e.Home }
    if ($e.Home) { $t = $e.Txt }
    $h = Get-WdgEll (ConvertTo-WtSan ($h + $by)) 60
    return '- ' + $id + $script:WdgSep + (Get-WdgEll (ConvertTo-WtSan $t) (114 - $id.Length - (Get-WdgLen $h))) + $h
}
function Get-WdgStruck([string]$S, [int]$N) {
    if ((Get-WdgLen $S) -le $N) { return $S }
    $p = $S.LastIndexOf($script:WtTil, [StringComparison]::Ordinal)
    if ($p -lt 0) { return (Get-WdgEll $S $N) }
    $q = $S.Substring($p); if ($q.Length -gt $script:WtTil.Length + 17) { $q = $q.Substring(0, $script:WtTil.Length + 17) }
    return (Get-WdgEll $S.Substring(0, $p) ($N - (Get-WdgLen $q))) + $q
}

function Get-WdgWork([string]$Variant, [int]$Cap, $Own) {
    # _wdg_work and _WDG_AWK_WORK; $null when there is nothing to print (--if-record)
    $sd = $script:WdgSep; $md = $script:WdgMd
    $script:WdgMain = ''; $script:WdgView = [string[]]@(); $script:WdgLegacy = $null
    $key = ''; $file = $null; $label = 'current'; $row = $null; $b = ''; $wd = ''; $stamp = ''; $cb = ''; $cn = ''; $stale = $false; $handoff = ''
    $here = { param([string]$k) $f = [IO.Path]::Combine([IO.Path]::Combine($script:WikiDir, '_tasks'), $k + '.md'); if (Test-WikiRegularFile $f) { return $f }; return $null }
    if ($script:WdgTaskBr) { if (Test-WdgPick) { $key = $script:WtKey; $file = $script:WtFile } }
    elseif ($script:WdgHave) { $label = 'applies'; if ($Own.Count -gt 0) { $row = $Own[0]; $key = $row.Key; $file = & $here $key } }
    else { $label = 'applies'; if ($script:WdgGit -and (Test-WdgPick)) { $key = $script:WtKey; $file = $script:WtFile } }
    if ($key) {
        $script:WdgMain = $key
        Get-WtView $key $file $false ''
        if ($script:WtViewN -eq 0) { Exit-WikiInternal ('the record ' + $key + ' cannot be read') }
        $script:WdgView = [string[]]$script:WtViewLines
        # the Continue Point line
        $me = ''; if ($label -ceq 'current') { $me = $script:WtBranch }
        $cp = $false; $br = ''; $bs = ''; $bm = $false; $bt = ''
        foreach ($s in $script:WdgView) {
            if ($s.StartsWith('## ', $script:WikiOrd)) { $cp = ($s -ceq '## Continue Point'); $br = ''; continue }
            if (-not $cp) { continue }
            if ($s.StartsWith('### ', $script:WikiOrd)) { $br = $s.Substring(4); continue }
            if (-not ($s -cmatch '\A- [0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z')) { continue }
            $st = $s.Substring(2, 20); if ([string]::CompareOrdinal($st, $script:WtNow1) -gt 0) { continue }
            $c = $st; if ([string]::CompareOrdinal($st, $script:WtNow) -gt 0) { $c = $script:WtNow }
            $m = ($me -and ($br -ceq $me))
            if ((-not $bs) -or ($m -and -not $bm) -or (($m -eq $bm) -and ([string]::CompareOrdinal($c, $bs) -gt 0))) { $bs = $c; $bm = $m; $cb = $br; $bt = $s }
        }
        if ($bs) {
            $stamp = $bs; $cn = $bt -creplace ('\A- [^ ]+ ' + [char]0x00B7 + ' '), ''
            $p = $cn.LastIndexOf($script:WtmCk, $script:WikiOrd); if ($p -ge 0) { $cn = $cn.Substring(0, $p) }
        }
        if ($label -ceq 'applies') {
            if (($null -ne $row) -and (($row.Where -ceq 'w') -or ($row.Where -ceq 'h')) -and $row.Br) { $b = $row.Br; $wd = $row.Wt }
            if (-not $b) {
                $b = $cb
                if ((-not $b) -and (-not $script:WtViewLocal) -and ([string]$script:WtViewKind -ceq 'worktree')) { $wd = [string]$script:WtViewWhere; $sfx = '/' + $script:WikiTopRel + '/_tasks/' + $key + '.md'; if ($wd.EndsWith($sfx, $script:WikiOrd)) { $wd = $wd.Substring(0, $wd.Length - $sfx.Length) } }
            }
        } else { $b = $script:WtBranch; $wd = $script:WikiTop }
        if ($stamp) {
            if ($label -ceq 'current') { $stale = Test-WdgStale $script:WikiTop $stamp }
            elseif ($b -and $wd) { Start-WdgBranch $wd ('refs/heads/' + $b); $stale = Test-WdgStale $wd $stamp }
        }
        $hd = $script:WikiRoot; if ($wd) { $hd = $wd; if ($script:WikiPrefix) { $hd += '/' + $script:WikiPrefix.TrimEnd('/') } }
        $hd += '/.sumela/.handoff'
        if ([IO.Directory]::Exists($hd)) {
            $best = $null; $fs = [IO.Directory]::GetFiles($hd, 'latest-*.md'); [Array]::Sort($fs, [StringComparer]::Ordinal)
            foreach ($f in $fs) { if (Test-WikiIsLink $f) { continue }; $t = [IO.File]::GetLastWriteTimeUtc($f); if (($null -eq $best) -or ($t -gt $best)) { $best = $t; $handoff = $hd + '/' + [IO.Path]::GetFileName($f) } }
        }
    }
    elseif (($Variant -ceq 'branch') -and $script:WdgIfRec -and ((-not $script:WdgTaskBr) -or ($script:WtHow -ceq 'none'))) { return $null }
    elseif ($script:WdgTaskBr -and ($script:WtHow -ceq 'none')) { $script:WdgLegacy = Get-WdgLegacy }
    $others = New-Object System.Collections.Generic.List[object]
    if (($Variant -ceq 'full') -or ($label -ceq 'applies') -or (-not $key)) { foreach ($x in @($Own)) { if (($null -ne $x) -and ($x.Key -cne $key)) { $others.Add($x) } } }
    $cnt = Get-WdgCounts $others 6
    $ntot = $others.Count

    $script:WdgO = New-Object System.Collections.Generic.List[string]; $script:WdgUsed = 0; $script:WdgWCut = $false
    $rcap = [int](Get-WikiBudget 'wiki-record' 'rules-in-force')
    $meRaw = [string]$script:WtmMeRaw
    $add = { param([string]$s) $script:WdgO.Add($s); $script:WdgUsed += $script:WikiUtf8.GetByteCount($s) + 1 }
    $cmark = { param([int]$n) $x = 'continues' + $script:WdgMd; if ($n -gt 0) { $x += '+' + (Get-WdgPlural $n 'rule') + ' in force: ' }; return $x + 'task show --task ' + $key + ' --rules' }
    $dmark = { param([int]$n) return '[cut: +' + (Get-WdgPlural $n 'decision') + ' in force' + $script:WdgMd + 'task show --task ' + $key + ' --decisions]' }
    $omark = { param([int]$n) $x = ' more open tasks of yours'; if ($n -eq 1) { $x = ' more open task of yours' }; return '+' + $n + $x + $script:WdgMd + 'digest --wip' }
    $oths = { param([bool]$first)
        if ($ntot -eq 0) { return }
        $h = 'Other tasks of yours:'; if ($first) { $h = 'Open tasks of yours:' }
        $i = 0
        for (; $i -lt $cnt.N.Count; $i++) {
            $a = $cnt.N[$i]
            $l = $a.Key + $sd + (Get-WdgEll (ConvertTo-WtSan $a.Status) 12) + $sd + (Get-WdgPlural $a.R 'rule') + $sd + (Get-WdgPlural $a.D 'decision') + $sd
            if ($a.Where -ceq 'w') { $l += 'digest --branch in ' + (Get-WdgTail $a.Place 90) }
            else { $l += 'task show --task ' + $a.Key; if ($a.Where -ceq 'r') { $l += ' (on ' + (Get-WdgEll (ConvertTo-WtSan $a.Place) 60) + ')' } elseif ($a.Where -ceq 'b') { $l += ' (in ' + (Get-WdgTail $a.Place 60) + ')' } }
            $r = 0; if ($ntot -gt $i + 1) { $r = (Get-WdgLen (& $omark ($ntot - $i - 1))) + 1 }
            $hl = 0; if ($i -eq 0) { $hl = $h.Length + 1 }
            if ($script:WdgUsed + $hl + (Get-WdgLen $l) + 1 + $r -gt $Cap) { break }
            if ($i -eq 0) { & $add $h }
            & $add $l
        }
        if ($ntot - $i -gt 0) { $script:WdgWCut = $true; $m = & $omark ($ntot - $i); if ($script:WdgUsed + (Get-WdgLen $m) + 1 -le $Cap) { & $add $m } }
    }
    & $add '# Your work'
    if (-not $key) {
        $co = Get-WdgEll (ConvertTo-WtSan $script:WtBranch) 60; $how = ''; if ($null -ne $script:WdgPicked) { $how = [string]$script:WtHow }
        if (-not $script:WdgGit) { & $add 'No task records: not a git work tree' }
        elseif (-not $script:WdgTaskBr) {
            if ($how.StartsWith('many', $script:WikiOrd)) { & $add 'Several untracked records of yours are in this checkout: pass --task <key> (task list --mine)' }
            elseif (-not $meRaw) { & $add 'sumela.devKey is not set, so no task counts as yours (team key --detect, then team key --write <key>)' }
            else { & $add 'No open task of yours here (task new "<title>" creates one)' }
        }
        elseif (($how -ceq 'many1') -or ($how -ceq 'many2')) { & $add ('Which task? ' + $script:WtHowN + ' open records fit the branch ' + $co + ': ask the user, then pass --task <key> (task list --mine)') }
        elseif (($how -ceq 'both') -or ($how -ceq 'many1b')) {
            $s = $script:WtHowL1b; if ($how -ceq 'both') { $s += ', ' + $script:WtHowL2 }
            & $add ('Which task? Several of your records could be the one of ' + $co + ': ' + (Get-WdgEll (ConvertTo-WtSan $s) 240) + $md + 'ask the user, then pass --task <key>')
        }
        else {
            if ($script:WtHowDead.Count -gt 0) { & $add ('The record of ' + $co + ' is closed: ' + (Get-WdgEll (ConvertTo-WtSan $script:WtHowDead.Text) 160) + $md + 'task show --task <key> reads it') }
            else { $s = ':'; if ($ntot -gt 0) { $s = ': task attach --task <key> brings one of yours here,' }; & $add ('No task record for ' + $co + ' in this checkout' + $s + ' task new "<title>" creates one') }
            if ($null -ne $script:WdgLegacy) {
                $lg = $script:WdgLegacy.Lines
                & $add ('Task Ground Rules of this branch, from its newest session summary ' + (Get-WdgTail $script:WdgLegacy.Path 120) + ' (IN FORCE until a record holds them):')
                $z = 0; foreach ($x in $lg) { $z += (Get-WdgLen $x) + 1 }
                $m = 'continues' + $md + 'read that summary''s Task Ground Rules'; $ml = Get-WdgLen $m
                if ($z -le $rcap) { foreach ($x in $lg) { & $add $x } }
                else {
                    $script:WdgWCut = $true; $z = 0; $i = 0
                    for (; $i -lt $lg.Count; $i++) { if ($z + (Get-WdgLen $lg[$i]) + 1 + $ml + 1 -gt $rcap) { break }; & $add $lg[$i]; $z += (Get-WdgLen $lg[$i]) + 1 }
                    if ($i -eq 0) { & $add (Get-WdgEll $lg[0] ($rcap - $ml - 2)) }
                    & $add $m
                }
                & $add ('Offer the user: task import-legacy --branch ' + $co + ' puts them into a task record (it proposes first)')
            }
        }
        & $oths $true
        if ($script:WdgWCut) { [void]$script:WdgCut.Add('wip') }
        return ,$script:WdgO
    }
    # the record, as the read view gives it
    $fm = $false; $F2 = New-WtmMap; $sec = ''; $lt = ''; $ln = 0
    $Ru = New-Object System.Collections.Generic.List[string]; $Li = New-Object System.Collections.Generic.List[string]; $De = New-Object System.Collections.Generic.List[string]
    $ns = 0; $sm = ''; $smd = ''; $dot = [string][char]0x00B7
    $c7 = [DateTime]::UtcNow.AddDays(-7).ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
    foreach ($s in $script:WdgView) {
        $ln++
        if (($ln -eq 1) -and ($s -ceq '---')) { $fm = $true; continue }
        if ($fm) { if ($s -ceq '---') { $fm = $false; continue }; $k = Get-WtmFmKey $s; if (-not $F2.ContainsKey($k)) { $F2[$k] = Get-WtmFmv $s }; continue }
        if ($s.StartsWith('## ', $script:WikiOrd)) { $sec = $s; $lt = Get-WtLetter $s; continue }
        if (-not $s.StartsWith('- ', $script:WikiOrd)) { continue }
        if ($lt -ceq 'R') {
            if ($s -cmatch ('\A- R[0-9]+ ' + $dot + ' ')) { $x = ConvertTo-WtSan $s; if ($script:WtAgentRe.IsMatch($x)) { $x += ' [unconfirmed: binds only after task confirm ' + (Get-WtIdOf $x) + ']' }; $Ru.Add($x) }
            elseif ($s -cmatch ('\A- ~~R[0-9]+ ' + $dot + ' ')) { $m = [regex]::Match($s, '~~ ' + [char]0x2014 + ' lifted ([0-9]{4}-[0-9]{2}-[0-9]{2})'); if ($m.Success -and ([string]::CompareOrdinal($m.Groups[1].Value, $c7) -ge 0)) { $Li.Add((ConvertTo-WtSan $s)) } }
        } elseif ($lt -ceq 'D') {
            if ($s -cmatch ('\A- D[0-9]+ ' + $dot + ' ')) { $De.Add((Get-WdgHeadline $s)) } elseif ($s -cmatch '\A- ~~D[0-9]+') { $ns++ }
        } elseif (($sec -ceq '## Sessions') -and ($s -cmatch ('\A- [0-9]{4}-[0-9]{2}-[0-9]{2} ' + $dot + ' '))) {
            if ([string]::CompareOrdinal($s.Substring(2, 10), $smd) -ge 0) { $smd = $s.Substring(2, 10); $sm = $s.Substring($s.LastIndexOf($sd, $script:WikiOrd) + 3) }
        }
    }
    $fv = { param([string]$k) if ($F2.ContainsKey($k)) { return [string]$F2[$k] }; return '' }
    $rel = ConvertTo-WtSan (Get-WtRel $key); if ((Get-WdgLen $rel) -gt 160) { $rel = 'its record (task show --task ' + $key + ' names it)' }
    if ($label -ceq 'current') { & $add ('Your current task ' + $key + $md + 'read ' + $rel + ' before the first edit') }
    else {
        if (-not $b) { $p = 'no branch yet'; if ($wd) { $p += '; its record is in ' + (Get-WdgTail $wd 90) } }
        else { $p = 'branch ' + (Get-WdgEll (ConvertTo-WtSan $b) 60); if ($wd) { $p += ', worktree ' + (Get-WdgTail $wd 90) } else { $p += ', no worktree' } }
        & $add ('Applies when you work on ' + $key + ' (' + $p + ')')
        $x = 'its record'; if ($script:WtViewLocal) { $x = $rel } elseif ([string]$script:WtViewKind -ceq 'worktree') { $x = 'its record in that worktree' }
        & $add ('Then read ' + $x + ' first (task show --task ' + $key + ')')
    }
    $dn = [int]$script:WtViewDiffN; $tl = ''
    $lab = { param([string]$s) if ($s.StartsWith('worktree /', $script:WikiOrd)) { return 'worktree ' + (Get-WdgTail $s.Substring(9) 50) }; return (Get-WdgEll $s 60) }
    if (-not $script:WtViewLocal) { $tl = 'source ' + (& $lab ([string]$script:WtViewSource)); if ($script:WtViewTier -eq 4) { $tl += ', an unmerged branch outside this branch''s line' } }
    if ($dn -gt 0) {
        $at = @($script:WtViewDiffAt); $on = & $lab ([string]$at[0]); if ($at.Count -gt 1) { $on += ' and ' + ($at.Count - 1) + ' more' }
        if ($tl) { $tl += '; ' }
        $tl += (Get-WdgPlural $dn 'difference') + ' on ' + $on + $md + 'task show --task ' + $key + ' --copies'
    }
    if ($tl) { & $add ('(copies: ' + $tl + ')') }
    $ow = & $fv 'owner_key'
    $ti = 'Title: ' + (Get-WdgEll (ConvertTo-WtSan (& $fv 'title')) 80) + $sd + (Get-WdgEll (ConvertTo-WtSan (& $fv 'status')) 20)
    if ($ow -cne $meRaw) { if (-not $ow) { $ow = '-' }; $ti += $sd + 'owner ' + (Get-WdgEll (ConvertTo-WtSan $ow) 40) }
    $nr = $Ru.Count; $nd = $De.Count; $nl = $Li.Count
    $oo = 0; if ($ntot -gt 0) { $oo = (Get-WdgLen (& $omark $ntot)) + 1 }
    $owed = $oo; if ($nd -gt 0) { $owed += (Get-WdgLen (& $dmark $nd)) + 1 }
    $z = 0; foreach ($x in $Ru) { $z += (Get-WdgLen $x) + 1 }
    $zr = $z; if ($zr -gt $rcap) { $zr = $rcap }
    $nx = 0; if ($stamp) { $nx = 260 }
    if ($script:WdgUsed + (Get-WdgLen $ti) + 1 + 60 + $zr + $nx + $owed -le $Cap) { & $add $ti }
    if ($nr -eq 0) { & $add 'Task Ground Rules: none in force' }
    else {
        if ($label -ceq 'current') { & $add 'Task Ground Rules (IN FORCE):' } else { & $add 'Task Ground Rules (they bind when you work on that task):' }
        if ($z -le $rcap) { foreach ($x in $Ru) { & $add $x } }
        else {
            $script:WdgWCut = $true; $z = 0; $i = 0
            for (; $i -lt $nr; $i++) { $m = & $cmark ($nr - $i - 1); if ($z + (Get-WdgLen $Ru[$i]) + 1 + (Get-WdgLen $m) + 1 -gt $rcap) { break }; & $add $Ru[$i]; $z += (Get-WdgLen $Ru[$i]) + 1 }
            if ($i -eq 0) { $m = (& $cmark ($nr - 1)) + ' (' + (Get-WtIdOf $Ru[0]) + ' above is cut)'; & $add (Get-WdgEll $Ru[0] ($rcap - (Get-WdgLen $m) - 2)) } else { $m = & $cmark ($nr - $i) }
            & $add $m
        }
    }
    if ($stamp) {
        $h = 'Next ('; if (-not (($label -ceq 'current') -and ($cb -ceq $b))) { $h += (Get-WdgEll (ConvertTo-WtSan $cb) 40) + $sd }
        $h += $stamp.Substring(0, 16) + 'Z'; if ($stale) { $h += $sd + 'stale: the branch changed after it' }
        $h += '): '
        $left = $Cap - $script:WdgUsed - $owed - (Get-WdgLen $h) - 1; $w = 200; if ($left -lt 200) { $w = $left }
        if ($w -ge 20) { & $add ($h + (Get-WdgEll (ConvertTo-WtSan $cn) $w)) } else { $script:WdgWCut = $true }
    }
    if ($nl -gt 0) {
        $h = 'Lifted in the last 7 days (no longer binding):'; $z = $h.Length + 1; $k3 = [Math]::Min($nl, 3)
        for ($i = 0; $i -lt $k3; $i++) { $Li[$i] = Get-WdgStruck $Li[$i] 140; $z += (Get-WdgLen $Li[$i]) + 1 }
        $m = ''; if ($nl -gt 3) { $m = '+' + ($nl - 3) + ' more' + $md + 'task show --task ' + $key + ' --rules'; $z += (Get-WdgLen $m) + 1 }
        if ($script:WdgUsed + $owed + $z -le $Cap) { & $add $h; for ($i = 0; $i -lt $k3; $i++) { & $add $Li[$i] }; if ($m) { & $add $m } }
        else { $m = '+' + (Get-WdgPlural $nl 'rule') + ' lifted in the last 7 days' + $md + 'task show --task ' + $key + ' --rules'; if ($script:WdgUsed + $owed + (Get-WdgLen $m) + 1 -le $Cap) { & $add $m }; $script:WdgWCut = $true }
    }
    if ($nd -gt 0) {
        $h = 'Decisions in force'; if ($ns -gt 0) { $h += ' (+' + $ns + ' superseded)' }; $h += ':'
        $z = $h.Length + 1; foreach ($x in $De) { $z += (Get-WdgLen $x) + 1 }
        if ($script:WdgUsed + $oo + $z -le $Cap) { & $add $h; foreach ($x in $De) { & $add $x } }
        else {
            $script:WdgWCut = $true; $dl = (Get-WdgLen (& $dmark $nd)) + 1
            if ($script:WdgUsed + $oo + $h.Length + 1 + (Get-WdgLen $De[0]) + 1 + $dl -le $Cap) {
                & $add $h; $i = 0
                for (; $i -lt $nd; $i++) { if ($script:WdgUsed + $oo + (Get-WdgLen $De[$i]) + 1 + $dl -gt $Cap) { break }; & $add $De[$i] }
                & $add (& $dmark ($nd - $i))
            } else { & $add (& $dmark $nd) }
        }
    } elseif ($ns -gt 0) { $h = 'Decisions: none in force (+' + $ns + ' superseded)'; if ($script:WdgUsed + $oo + $h.Length + 1 -le $Cap) { & $add $h } }
    $p = ''; if ($sm) { $p = 'Last summary: ' + (Get-WdgTail $sm 100) }
    if ($handoff) { if ($p) { $p += $sd + 'handoff: '; $p += Get-WdgTail $handoff (150 - (Get-WdgLen $p)) } else { $p = 'Handoff: ' + (Get-WdgTail $handoff 130) } }
    if ($p) { $p = Get-WdgEll $p 149; if ($script:WdgUsed + $oo + (Get-WdgLen $p) + 1 -le $Cap) { & $add $p } }
    & $oths $false
    if ($script:WdgWCut) { [void]$script:WdgCut.Add('wip') }
    return ,$script:WdgO
}

# --- The integrity of merged records ----------------------------------------------------------------------------------------

function Read-WdgInt {
    # _wdg_int_load: WdgIt, WdgIf, WdgIw, WdgIs and WdgIr (the rows, split)
    $script:WdgIt = ''; $script:WdgIf = ''; $script:WdgIw = 0L; $script:WdgIs = ''; $script:WdgIr = New-Object System.Collections.Generic.List[object]
    if (-not (Test-WtmCacheDir)) { return }
    $f = [IO.Path]::Combine($script:WtmGitPath, 'digest-integrity.tsv')
    if (-not (Test-WikiRegularFile $f)) { return }
    try { $t = $script:WikiUtf8.GetString([IO.File]::ReadAllBytes($f)) } catch { return }
    if ($t.EndsWith("`n", $script:WikiOrd)) { $t = $t.Substring(0, $t.Length - 1) }
    $ls = $t.Split([char]10); $m = $script:WdgIntMagic + $script:WikiTab + $script:WikiTopRel + $script:WikiTab
    if (-not $ls[0].StartsWith($m, $script:WikiOrd)) { return }
    $h = $ls[0].Substring($m.Length).Split([char]9)
    if (($h.Length -ne 5) -or -not $script:WdgShaRe.IsMatch($h[0]) -or -not (($h[1] -ceq '-') -or $script:WdgDateRe.IsMatch($h[1])) -or -not ($h[2] -cmatch '\A[0-9]{1,12}\z') -or -not ($h[3] -cmatch '\A[-a-z0-9=:, ]+\z') -or -not ($h[4] -cmatch '\A[0-9]{1,9}\z') -or ([int]$h[4] -ne $ls.Length - 1)) { return }
    $rows = New-Object System.Collections.Generic.List[object]
    for ($i = 1; $i -lt $ls.Length; $i++) {
        $r = $ls[$i].Split([char]9)
        if (($r[0] -ceq 'T') -and ($r.Length -eq 2) -and $script:WdgShaRe.IsMatch($r[1])) { $rows.Add($r); continue }
        if (($r[0] -ceq 'I') -and ($r.Length -eq 10) -and $script:WdgShaRe.IsMatch($r[1]) -and ($r[2] -cmatch '\A[0-9a-f]+\z') -and $r[1].StartsWith($r[2], $script:WikiOrd) -and (Test-WtKey $r[3]) -and ($r[4] -cmatch '\A(lost|strike|by|home|dup|twice)\z') -and ($r[5] -cmatch '\A[RDQN]\z') -and ($r[6] -cmatch '\A[RDQN][0-9]+( [RDQN][0-9]+)*\z') -and ($r[9] -cmatch '\A[01]\z')) { $rows.Add($r); continue }
        return
    }
    $script:WdgIt = $h[0]; $script:WdgIf = $h[1]; $script:WdgIw = [long]$h[2]; $script:WdgIs = $h[3]; $script:WdgIr = $rows
}
function Get-WdgIntFiles {
    # _wdg_int_files: the signature of the record files the findings were judged over
    $keys = New-WtmSet; foreach ($r in $script:WdgIr) { if ($r[0] -ceq 'I') { [void]$keys.Add($r[3]) } }
    if ($keys.Count -eq 0) { return '-' }
    $fs = New-Object System.Collections.Generic.List[string]
    $ad = [IO.Path]::Combine($script:WikiDir, 'archive/tasks')
    foreach ($k in $keys) {
        $f = [IO.Path]::Combine($script:WikiDir, '_tasks/' + $k + '.md'); if ([IO.File]::Exists($f)) { $fs.Add($f) }
        if ([IO.Directory]::Exists($ad)) { foreach ($x in [IO.Directory]::GetFiles($ad, $k + '-*.md')) { $fs.Add($x) } }
    }
    $o = New-Object System.Collections.Generic.List[object]; $seen = New-WtmSet
    foreach ($f in $fs) {
        $n = [IO.Path]::GetFileNameWithoutExtension($f)
        if (-not ($n -cmatch '\A[a-z0-9-]+\z')) { continue }
        $sm = [string](New-Object IO.FileInfo $f).Length + ':' + (Get-WtmEpoch ([IO.File]::GetLastWriteTimeUtc($f)))
        if ($seen.Add($n)) { $o.Add(@(($sm + ' ' + $f), ($n + '=' + $sm))) }
    }
    if ($o.Count -eq 0) { return '-' }
    $a = $o.ToArray(); [Array]::Sort($a, [Comparison[object]]{ param($x, $y) return (Compare-WtmCp $x[0] $y[0]) })
    return [string]::Join(',', @($a | ForEach-Object { $_[1] }))
}
$script:WdgIntMagic = 'sumela-wiki digest integrity' + [char]9 + '1'
function Start-WdgInt {
    $script:WdgInt = $false
    if ((-not $script:WikiTopRel) -or (-not $script:WdgHead)) { return }
    $script:WdgInt = $true
    Initialize-WtmPaths
    Read-WdgInt
    if ($script:WdgIt -ceq $script:WdgHead) { return }
    if ($script:WdgIt) { Start-WdgGit 'wdg-merges' $script:WikiTop @('log', '--merges', '--full-history', '--format=%H', ($script:WdgIt + '..HEAD'), '--', ($script:WikiTopRel + '/_tasks/')) }
    else {
        $script:WdgIf = [DateTime]::UtcNow.AddDays(-$script:WdgIntDays).ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
        Start-WdgGit 'wdg-merges' $script:WikiTop @('log', '--merges', '--full-history', '--format=%H', ('--since=' + $script:WdgIf + 'T00:00:00Z'), 'HEAD', '--', ($script:WikiTopRel + '/_tasks/'))
    }
}
function Update-WdgIntegrity {
    # _wdg_integrity: WdgLoss (the lines) and WdgRecords (the Health line's words)
    $script:WdgLoss = New-Object System.Collections.Generic.List[string]; $script:WdgRecords = 'records not checked'
    if (-not $script:WdgInt) { return }
    $ask = $false; $n = $script:WdgIr.Count
    foreach ($r in $script:WdgIr) { if ($r[0] -ceq 'T') { $ask = $true } }
    if ($script:WdgIt -cne $script:WdgHead) {
        $h = Get-WdgHit 'wdg-merges'
        if (($h.ExitCode -ne 0) -or ($h.Bytes.Length -gt 0) -or ($n -gt 0)) { $ask = $true }
        elseif (Test-WtmCacheDir) {
            # nothing touched a record since: only the last commit checked moves
            Write-WtmCacheFile ([IO.Path]::Combine($script:WtmGitPath, 'digest-integrity.tsv')) ([string]::Join($script:WikiTab, @($script:WdgIntMagic, $script:WikiTopRel, $script:WdgHead, $script:WdgIf, [string]$script:WtmEpoch, '-', '0')) + "`n")
        }
    } elseif ((-not $ask) -and ($n -gt 0)) {
        $sig = Get-WdgIntFiles
        if ($sig -cne $script:WdgIs) { $ask = $true }
        else { foreach ($x in $sig.Split([char]',')) { $k = $x.LastIndexOf([char]':'); if (($k -ge 0) -and ([long]$x.Substring($k + 1) -ge $script:WdgIw - 1)) { $ask = $true } } }
    }
    if ($ask) {
        if (-not (Get-GitBash)) { $script:WdgRecords = 'records not checked (no Git Bash)'; return }
        $rc = Invoke-WikiBash @('digest', '--integrity')
        Read-WdgInt
        if (($rc -ne 0) -or ($script:WdgIt -cne $script:WdgHead)) { $script:WdgRecords = 'records: the check failed (task verify-merge HEAD)'; return }
    }
    # _wtm_findings, the findings not repaired
    $ord = New-Object System.Collections.Generic.List[object]; $g = New-WtmMap; $wait = 0
    foreach ($r in $script:WdgIr) {
        if ($r[0] -ceq 'T') { $wait++; continue }
        if ($r[9] -ceq '1') { continue }
        $k = $r[2] + [char]28 + $r[3] + [char]28 + $r[4]; $v = $r[6]; if ($r[4] -ceq 'twice') { $v = $v.Replace(' ', ' and ') }
        if ($g.ContainsKey($k)) { $g[$k].V += ', ' + $v } else { $o = @{ M = $r[2]; K = $r[3]; T = $r[4]; V = $v }; $g[$k] = $o; $ord.Add($o) }
    }
    foreach ($o in $ord) {
        if ($o.T -ceq 'lost') { $t = 'lost ' + $o.V + ' in ' } elseif ($o.T -ceq 'strike') { $t = 'lost the strike of ' + $o.V + ' in ' }
        elseif ($o.T -ceq 'by') { $t = 'lost the confirmation of ' + $o.V + ' in ' } elseif ($o.T -ceq 'home') { $t = 'lost the home of ' + $o.V + ' in ' }
        elseif ($o.T -ceq 'dup') { $t = 'holds ' + $o.V + ' more than once after ' } else { $t = 'holds one entry as ' + $o.V + ' after ' }
        $script:WdgLoss.Add('record ' + $o.K + ' ' + $t + $o.M)
    }
    if ($script:WdgLoss.Count -gt 0) { $script:WdgRecords = 'records: ' + $script:WdgLoss.Count + ' not repaired' } else { $script:WdgRecords = 'records ok' }
    if ($wait -gt 0) { $script:WdgRecords += ', ' + $wait + ' older merges to check'; return }
    $first = ''; $td = [IO.Path]::Combine($script:WikiDir, '_tasks')
    if ([IO.Directory]::Exists($td)) { foreach ($f in [IO.Directory]::GetFiles($td, '*.md')) { $x = [IO.Path]::GetFileName($f); if (($x -cmatch '\A[0-9]') -and ((-not $first) -or ([string]::CompareOrdinal($x, $first) -lt 0))) { $first = $x } } }
    if ($first.Length -gt 10) { $first = $first.Substring(0, 10) }
    if ($script:WdgIf -and ($script:WdgIf -cne '-') -and $first -and ([string]::CompareOrdinal($first, $script:WdgIf) -lt 0)) { $script:WdgRecords += ' (merges since ' + $script:WdgIf + ')' }
}

# --- Section 9: health ----------------------------------------------------------------------------------------------------------

function Get-WdgMdCount([string]$Dir) {
    if (-not [IO.Directory]::Exists($Dir)) { return 0 }
    $n = 0
    foreach ($f in [IO.Directory]::GetFiles($Dir, '*.md')) { $x = [IO.Path]::GetFileName($f); if ($x.EndsWith('.md', $script:WikiOrd) -and -not $x.StartsWith('.', $script:WikiOrd)) { $n++ } }
    return $n
}
function Get-WdgHealth {
    $last = $script:WdgLint; if (-not $last) { $last = 'never' }
    $lint = 'lint not run'
    if ($script:WdgGit -and (Test-WtmCacheDir)) {
        $f = [IO.Path]::Combine($script:WtmGitPath, 'lint-summary')
        if (Test-WikiRegularFile $f) {
            $t = $script:WikiUtf8.GetString([IO.File]::ReadAllBytes($f)); if ($t.EndsWith("`n", $script:WikiOrd)) { $t = $t.Substring(0, $t.Length - 1) }; if ($t.EndsWith("`r", $script:WikiOrd)) { $t = $t.Substring(0, $t.Length - 1) }
            $a = $t.Split([char]9)
            if (($t.IndexOf([char]10) -lt 0) -and ($a.Length -eq 6) -and ($a[0] -ceq 'sumela-wiki lint summary') -and ($a[1] -ceq '1') -and $script:WtmStampRe.IsMatch($a[2]) -and ($a[3] -cmatch '\A[0-9]{1,6}\z') -and ($a[4] -cmatch '\A[0-9]{1,6}\z') -and ($a[5] -cmatch '\A(-|[A-Z0-9,]{1,60})\z')) { $lint = 'lint ' + [int]$a[3] + ' warn, ' + [int]$a[4] + ' info' }
        }
    }
    $pages = 0
    if ([IO.Directory]::Exists($script:WikiDir)) {
        foreach ($f in [IO.Directory]::GetFiles($script:WikiDir, '*.md')) { $x = [IO.Path]::GetFileName($f); if ($x.EndsWith('.md', $script:WikiOrd) -and -not $x.StartsWith('_', $script:WikiOrd) -and -not $x.StartsWith('.', $script:WikiOrd)) { $pages++ } }
        foreach ($d in [IO.Directory]::GetDirectories($script:WikiDir)) { $x = [IO.Path]::GetFileName($d); if ($x.StartsWith('_', $script:WikiOrd) -or $x.StartsWith('.', $script:WikiOrd) -or ($x -ceq 'archive') -or ($x -ceq 'session-summaries')) { continue }; $pages += Get-WdgMdCount $d }
    }
    $art = [IO.Path]::Combine($script:WikiRoot, 'docs/second-brain/artifacts')
    $l = 'Health: ' + $script:WdgRecords + '; last lint ' + $last + '; ' + $lint
    $a = $l + '; pages ' + $pages + ', specs ' + (Get-WdgMdCount ($art + '/specs')) + ', plans ' + (Get-WdgMdCount ($art + '/plans')) + ', summaries ' + (Get-WdgMdCount $script:WikiSummariesDir)
    if ($a.Length -gt 119) { $a = $l }
    if ($a.Length -gt 119) { $a = $a.Substring(0, 119) }
    return ,([string[]]@($a))
}

# --- Section 2: notices ------------------------------------------------------------------------------------------------------------

function Get-WdgBand([int]$N) { $b = 0; foreach ($t in @(1, 5, 10, 25, 50, 100)) { if ($N -ge $t) { $b = $t } }; return [string]$b }
function Get-WdgSteps($Add) {
    # _wdg_steps: the pending developer steps of the installed release
    $f = [IO.Path]::Combine($script:WikiRoot, '.sumela/VERSION')
    if (-not (Test-WikiRegularFile $f)) { return }
    $vl = Read-WikiLines $f; if ($vl.Length -eq 0) { return }
    $ver = $vl[0]; if (-not ($ver -cmatch '\A[0-9]+[0-9.]*\.[0-9]+[0-9.]*\.[0-9]+[0-9.]*\z')) { return }
    $dir = [IO.Path]::Combine($script:WikiRoot, 'scripts/sumela-migrations'); if (-not [IO.Directory]::Exists($dir)) { return }
    $st = New-WtmMap
    if ([string]$script:WikiStateDir -cne '-') {
        $f = [IO.Path]::Combine($script:WikiStateDir, 'migrations.log')
        if (Test-WikiRegularFile $f) { foreach ($l in (Read-WikiLines $f)) { $a = $l.Split([char]9); if ($a.Length -ge 2) { $st[$a[0]] = $a[1] } } }
    }
    $vk = { param([string]$v) $o = ''; $a = $v.Split([char]'.'); for ($i = 0; $i -lt 3; $i++) { $x = 0; if ($i -lt $a.Length) { [void][int]::TryParse($a[$i], [ref]$x) }; $o += $x.ToString('00000', [Globalization.CultureInfo]::InvariantCulture) }; return $o }
    $top = & $vk $ver; $n = 0; $any = $false
    foreach ($f in [IO.Directory]::GetFiles($dir, '*.md')) {
        $bn = [IO.Path]::GetFileName($f); if (-not ($bn -cmatch '\A[0-9].*\.md\z') -or -not (Test-WikiRegularFile $f)) { continue }
        $any = $true
        $v = & $vk $bn.Substring(0, $bn.Length - 3); $inb = $false; $id = ''; $scope = ''; $until = ''
        foreach ($l in (Read-WikiLines $f)) {
            if ($l -ceq '```sumela-step') { $inb = $true; $id = ''; $scope = ''; $until = ''; continue }
            if (-not $inb) { continue }
            if ($l.StartsWith('```', $script:WikiOrd)) {
                if ($id -and ($scope -ceq 'developer') -and ([string]::CompareOrdinal($v, $top) -le 0) -and -not ($until -and ([string]::CompareOrdinal((& $vk $until), $top) -le 0))) { $s = ''; if ($st.ContainsKey($id)) { $s = [string]$st[$id] }; if ((-not $s) -or ($s -ceq 'rolled-back')) { $n++ } }
                $inb = $false; continue
            }
            if ($l.StartsWith('id: ', $script:WikiOrd)) { $id = $l.Substring(4) } elseif ($l.StartsWith('scope: ', $script:WikiOrd)) { $scope = $l.Substring(7) } elseif ($l.StartsWith('until: ', $script:WikiOrd)) { $until = $l.Substring(7) }
        }
    }
    if (-not $any) { return }
    if ($n -gt 0) { & $Add 'steps' ($ver + ':' + (Get-WdgBand $n)) ('SumelaOS ' + $ver + ': ' + (Get-WdgPlural $n 'setup step') + ' for you' + $script:WdgMd + 'I can walk you through them (scripts/sumela-migrate.sh plan)') } else { & $Add 'steps' '0' '' }
}
function Get-WdgNotices {
    $md = $script:WdgMd; $notes = New-Object System.Collections.Generic.List[object]
    $add = { param([string]$c, [string]$b, [string]$t) $notes.Add(@($c, $b, $t)) }
    $script:WdgShown = New-Object System.Collections.Generic.List[string]; $script:WdgOld = New-Object System.Collections.Generic.List[string]; $script:WdgDrop = $false
    if ($script:WdgGit) { Initialize-WtmStateDir } else { $script:WikiStateDir = '-' }
    foreach ($l in $script:WdgLoss) { & $add 'loss' '!' $l }
    foreach ($x in $script:WdgNotes) { if (($x[0] -ceq 'task-dup') -and $script:WdgMain) { & $add 'dup' '!' ('record ' + $script:WdgMain + ' holds an ID twice' + $md + 'task merge --repair ' + $script:WdgMain) } }
    if ($script:WdgW01 -gt 0) { $k = 3000; while ($script:WdgW01 -gt $k * 2) { $k *= 2 }; & $add 'w01' ([string]$k) ('active-project-context.md is ' + $script:WdgW01 + ' B, over its 3,000 B budget (W01): revise it in place') } else { & $add 'w01' '0' '' }
    Get-WdgSteps $add
    if ($script:WdgMain) {
        $on = $false; $n = 0; $o = ''
        $re = New-Object Regex ('\A- [0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z ' + [char]0x00B7 + ' renumbered ' + [char]0x00B7 + ' ([RDQN][0-9]+' + [char]0x2192 + '[RDQN][0-9]+)\z')
        foreach ($s in $script:WdgView) {
            if ($s.StartsWith('## ', $script:WikiOrd)) { $on = ($s -ceq '## Close-out'); continue }
            if (-not $on) { continue }
            $m = $re.Match($s); if ((-not $m.Success) -or ([string]::CompareOrdinal($s.Substring(2, 20), $script:WtmC14) -lt 0)) { continue }
            $n++; if ($n -le 8) { if ($o) { $o += ', ' }; $o += $m.Groups[1].Value }
        }
        if ($n -gt 0) { if ($n -gt 8) { $o += ' and ' + ($n - 8) + ' more' }; & $add 'renumbered' '!' ('record ' + $script:WdgMain + ': a merge renumbered ' + $o + ' (update references)') }
    }
    if ($script:WdgGit -and $script:WtmMe) {
        $p = Get-WtmPending
        if (($null -ne $p) -and ($p.Key -ceq $script:WtmMe) -and $p.L1 -and $script:WtmStampRe.IsMatch($p.Upd)) { & $add 'focus' $p.Upd 'a focus line waits: team focus --flush on a task branch writes it' } else { & $add 'focus' '0' '' }
    }
    $n = 0; $qd = [IO.Path]::Combine($script:WikiDir, '_improvement-queue')
    if ([IO.Directory]::Exists($qd)) { foreach ($f in [IO.Directory]::GetFiles($qd, 'IMP-*.md')) { if ([regex]::IsMatch($script:WikiUtf8.GetString([IO.File]::ReadAllBytes($f)), '(?m)^status: pending')) { $n++ } } }
    & $add 'evolve' (Get-WdgBand $n) ((Get-WdgPlural $n 'self-improvement signal') + ' pending' + $md + 'review with /evolve')
    $n = 0; $rd = [IO.Path]::Combine($script:WikiRoot, 'docs/second-brain/raw_sources')
    if ([IO.Directory]::Exists($rd)) {
        foreach ($f in [IO.Directory]::GetFiles($rd)) {
            $x = [IO.Path]::GetFileName($f); if ($x.StartsWith('.', $script:WikiOrd) -or ($x -ceq 'README.md')) { continue }
            $k = $x.LastIndexOf([char]'.'); if ($k -ge 0) { $x = $x.Substring(0, $k) }
            if ([IO.File]::Exists([IO.Path]::Combine($script:WikiDir, 'summaries/' + $x + '.md'))) { continue }
            $s = ((ConvertTo-WtLowerAscii $x) -creplace '[\u0001-\u002F\u003A-\u0060\u007B-\u007F]+', '-').Trim('-')
            if ($s -and [IO.File]::Exists([IO.Path]::Combine($script:WikiDir, 'summaries/' + $s + '.md'))) { continue }
            $n++
        }
    }
    & $add 'raw' (Get-WdgBand $n) ((Get-WdgPlural $n 'raw source') + ' without a summary page' + $md + 'offer to ingest (never automatic)')
    if ($script:WdgGit) {
        if ($script:WikiBasesSkipped) { & $add 'bases' $script:WikiBasesSkipped ('sumela.baseRefs names what is no branch here' + $md + 'bases --show') } else { & $add 'bases' '0' '' }
        if ($script:WikiBaseSource -ceq 'fallback') { & $add 'offer-bases' '1' ('sumela.baseRefs is not set; ' + (Get-WtmCx (Get-WikiShortRef $script:WikiHeadBase) 40) + ' is assumed' + $md + 'offer bases --detect') }
        if (-not $script:WtmMe) { $x = 'not set'; if ($script:WtmMeRaw) { $x = 'no valid key' }; & $add 'offer-key' '1' ('sumela.devKey is ' + $x + ', so no task counts as yours' + $md + 'offer team key --detect') }
        if ($null -ne $script:WdgLegacy) { & $add 'offer-legacy' (Get-WtmCx $script:WtBranch 80) ('this branch has legacy ground rules and no record' + $md + 'offer task import-legacy') }
    }
    $seen = New-WtmSet; $old = New-Object System.Collections.Generic.List[object]
    if ([string]$script:WikiStateDir -cne '-') {
        $f = [IO.Path]::Combine($script:WikiStateDir, 'digest-notices')
        if (Test-WikiRegularFile $f) { foreach ($l in (Read-WikiLines $f)) { $a = $l.Split([char]9); if ($a.Length -ne 3) { continue }; [void]$seen.Add($a[0] + [char]28 + $a[1]); $old.Add(@($a[0], $l)) } }
    }
    $zero = New-WtmSet; $LO = New-Object System.Collections.Generic.List[string]; $LM = New-Object System.Collections.Generic.List[string]; $X2 = New-Object System.Collections.Generic.List[object]
    foreach ($a in $notes) {
        if ($a[1] -ceq '0') { [void]$zero.Add($a[0]); continue }
        if (($a[1] -cne '!') -and $seen.Contains($a[0] + [char]28 + $a[1])) { continue }
        if ($a[0] -ceq 'loss') { $LO.Add('- ' + (Get-WdgEll (ConvertTo-WtSan $a[2]) 200)); $LM.Add($a[2].Substring($a[2].LastIndexOf([char]' ') + 1)); continue }
        $X2.Add(@($a[0], $a[1], ('- ' + (Get-WdgEll (ConvertTo-WtSan $a[2]) 170))))
    }
    $out = New-Object System.Collections.Generic.List[string]; $script:WdgNU = 10; $cap = 380; $lines = 0; $cut = $false
    $put = { param([string]$s) $out.Add($s); $script:WdgNU += (Get-WdgLen $s) + 1 }
    $fix = '  repair: task merge --repair <key>'; $nl = $LO.Count
    if ($nl -gt 0) {
        $more = ' more losses' + $md + 'task verify-merge --unrepaired'; $ml = (Get-WdgLen $more) + 3
        $z = $fix.Length + 1; foreach ($x in $LO) { $z += (Get-WdgLen $x) + 1 }
        if (($z -le $cap - $script:WdgNU - 24) -and ($nl -le 6)) { foreach ($x in $LO) { & $put $x } }
        else {
            $i = 0
            for (; ($i -lt $nl) -and ($i -lt 5); $i++) { if ($script:WdgNU + (Get-WdgLen $LO[$i]) + 1 + $fix.Length + 1 + $ml + 40 + 24 -gt $cap) { break }; & $put $LO[$i] }
            $t = '+' + ($nl - $i) + $more; $ms = New-WtmSet
            for (; $i -lt $nl; $i++) { if (($ms.Count -lt 3) -and $ms.Add($LM[$i])) { $t += ' ' + $LM[$i] } }
            & $put $t; $cut = $true
        }
        $lines = $out.Count; & $put $fix
    }
    $n = $X2.Count; $i = 0
    for (; $i -lt $n; $i++) {
        $r = 0; if ($i -lt $n - 1) { $r = 24 }
        if (($lines -ge 6) -or ($script:WdgNU + (Get-WdgLen $X2[$i][2]) + 1 + $r -gt $cap)) { break }
        & $put $X2[$i][2]; $lines++
        if ($X2[$i][1] -cne '!') { $script:WdgShown.Add($X2[$i][0] + $script:WikiTab + $X2[$i][1] + $script:WikiTab + $script:WtNow) }
    }
    if ($i -lt $n) { & $put ('+' + ($n - $i) + ' more' + $md + 'status'); $cut = $true }
    if ($cut) { [void]$script:WdgCut.Add('notices') }
    foreach ($o in $old) { if ($zero.Contains($o[0])) { $script:WdgDrop = $true } else { $script:WdgOld.Add($o[1]) } }
    if ($out.Count -gt 0) { $out.Insert(0, '# Notices') }
    return ,$out
}
function Save-WdgNotices {
    if ((-not $script:WikiStateDir) -or ([string]$script:WikiStateDir -ceq '-') -or (($script:WdgShown.Count -eq 0) -and -not $script:WdgDrop)) { return }
    $f = [IO.Path]::Combine($script:WikiStateDir, 'digest-notices')
    $t = New-Object System.Text.StringBuilder
    foreach ($l in $script:WdgOld) { [void]$t.Append($l).Append("`n") }; foreach ($l in $script:WdgShown) { [void]$t.Append($l).Append("`n") }
    if (Write-WikiLf $f $t.ToString()) { try { Set-WikiUnixMode $f 384 } catch { } }
}

# --- Assembly ------------------------------------------------------------------------------------------------------------------------------

function Get-WdgPageText([int]$Total, $Parts) {
    # _wdg_assemble: the whole text, the last line included
    $sb = New-Object System.Text.StringBuilder; $cut = 0
    foreach ($p in $Parts) {
        $name = [string]$p[0]
        if ($null -eq $p[1]) { continue }
        $ls = [string[]]$p[1]; if ($ls.Length -eq 0) { continue }
        $t = [string]::Join("`n", $ls) + "`n"
        $cap = $Total; if ($script:WdgCaps.ContainsKey($name)) { $cap = [int]$script:WdgCaps[$name] }
        $n = Get-WdgLen $t
        if ($n -gt $cap) { Exit-WikiInternal ('the renderer of ''' + $name + ''' broke its bound (' + $n + ' B, cap ' + $cap + ' B)') }
        if ($script:WdgCut.Contains($name)) { $cut++ }
        [void]$sb.Append($t)
    }
    $bytes = Get-WdgLen $sb.ToString()
    $n = $bytes
    for ($i = 0; $i -lt 3; $i++) { $line = '-- end of wiki digest (' + $n + ' B; cut: ' + $cut + ' sections) --'; $n = $bytes + $line.Length + 1 }
    if ($n -gt $Total) { Exit-WikiInternal ('the digest is ' + $n + ' B, over its ' + $Total + ' B') }
    [void]$sb.Append($line).Append("`n")
    return $sb.ToString()
}
function Get-WdgWip($Own, [int]$Cap) {
    $sd = $script:WdgSep; $md = $script:WdgMd
    $c = Get-WdgCounts $Own 40; $out = New-Object System.Collections.Generic.List[string]
    $out.Add('# Your open tasks (newest first)'); $used = 34; $n = $c.N.Count
    if ($n -eq 0) { if (-not $script:WtmMeRaw) { $out.Add('sumela.devKey is not set, so no task counts as yours (team key --detect)') } else { $out.Add('none (task new "<title>" creates one)') } }
    $i = 0
    for (; $i -lt $n; $i++) {
        $a = $c.N[$i]
        $l = $a.Key + $sd + (Get-WdgEll (ConvertTo-WtSan $a.Status) 12) + $sd + (Get-WdgEll (ConvertTo-WtSan $a.Title) 80) + "`n  " + (Get-WdgPlural $a.R 'rule') + $sd + (Get-WdgPlural $a.D 'decision')
        if ($a.S -gt 0) { $l += ' (+' + $a.S + ' superseded)' }
        $l += $sd
        if ($a.Where -ceq 'h') { $l += 'in this checkout' } elseif ($a.Where -ceq 'r') { $l += 'on ' + (Get-WdgEll (ConvertTo-WtSan $a.Place) 80) + ', no worktree' }
        else { if ($a.Where -ceq 'w') { $l += 'digest --branch in ' } else { $l += 'in ' }; $l += Get-WdgEll (ConvertTo-WtSan (Get-WdgHomePath $a.Place)) 200 }
        if ($a.CpS -and ($a.CpS -cne '-')) { $l += "`n  next (" + (Get-WdgEll (ConvertTo-WtSan $a.CpB) 40) + $sd + $a.CpS.Substring(0, 16) + 'Z): ' + (Get-WdgEll (ConvertTo-WtSan $a.CpN) 120) }
        $r = $n - $i - 1 + $c.More; $m = 0; if ($r -gt 0) { $m = (Get-WdgLen ('+' + $r + ' more' + $md + 'task list --mine')) + 1 }
        if ($used + (Get-WdgLen $l) + 1 + $m -gt $Cap) { break }
        $out.Add($l); $used += (Get-WdgLen $l) + 1
    }
    $r = $n - $i + $c.More; if ($r -gt 0) { $out.Add('+' + $r + ' more' + $md + 'task list --mine'); [void]$script:WdgCut.Add('wipall') }
    return ,$out
}
function Get-WdgFallback {
    $t = $script:WikiToolDir + '/sumela-wiki.sh'; $d = 'docs/second-brain/wiki'
    if (Initialize-WikiWorkTree) { $t = Get-WtToolPath }
    return ,([string[]]@(
        '# Fallback for a digest without its end line (contract STEP 2); tell the user once'
        ('tool: ' + (Get-WtmCx $t 1000))
        '1. The other shell''s twin of the same command:'
        '  bash .sumela/skills/using-second-brain/scripts/sumela-wiki.sh digest'
        '  powershell -NoProfile -File .sumela/skills/using-second-brain/scripts/sumela-wiki.ps1 digest'
        '2. No tool at all:'
        ('  Bash: head -c 8000 ' + $d + '/active-project-context.md; grep "^## \[" ' + $d + '/_LOG.md | tail -5; grep -l "^status: pending" ' + $d + '/_improvement-queue/IMP-*.md 2>/dev/null | wc -l; grep -l "^### $(git branch --show-current)$" ' + $d + '/_tasks/*.md 2>/dev/null')
        ('  PowerShell: $b=[IO.File]::ReadAllBytes(''' + $d + '/active-project-context.md''); [Text.Encoding]::UTF8.GetString($b,0,[Math]::Min(8000,$b.Length)); Select-String -Path ' + $d + '/_LOG.md -Pattern ''^## \['' | Select-Object -Last 5; @(Get-ChildItem ' + $d + '/_improvement-queue/IMP-*.md -EA SilentlyContinue | Select-String -Pattern ''^status: pending'').Count; Select-String -Path ' + $d + '/_tasks/*.md -Pattern (''^### '' + (git branch --show-current) + ''$'') -List -EA SilentlyContinue | ForEach-Object Path')
        '  A task record path printed: read that record whole before the first edit.'
        ('3. No shell tool: read the first 60 lines of ' + $d + '/active-project-context.md, and the task record a handoff names.')))
}

# --- Entry point ------------------------------------------------------------------------------------------------------------------------------

function Invoke-WikiDigest([string[]]$Arguments) {
    $mode = 'full'
    foreach ($a in @($Arguments)) {
        if ($null -eq $a) { continue }
        if (($a -ceq '--branch') -or ($a -ceq '--wip') -or ($a -ceq '--team') -or ($a -ceq '--fallback') -or ($a -ceq '--integrity')) { if ($mode -cne 'full') { Exit-WikiUsage $script:WdgUsage }; $mode = $a.Substring(2) }
        elseif ($a -ceq '--if-record') { if ($script:WdgIfRec) { Exit-WikiUsage $script:WdgUsage }; $script:WdgIfRec = $true }
        else { Exit-WikiUsage ('digest: unknown argument ''' + (ConvertTo-WikiSafe $a) + ''' (' + $script:WdgUsage + ')') }
    }
    if ($script:WdgIfRec -and ($mode -cne 'branch')) { Exit-WikiUsage $script:WdgUsage }
    if ($mode -ceq 'integrity') { return (Invoke-WikiBash @('digest', '--integrity')) }
    $script:WdgCwd = (Get-Location -PSProvider FileSystem).ProviderPath
    $script:WdgCore = ($null -ne ([Diagnostics.ProcessStartInfo].GetProperty('ArgumentList')))
    $script:WdgW01 = 0
    if ($mode -ceq 'fallback') { Write-WikiOut (Get-WdgPageText 4000 @(, @('fallback', (Get-WdgFallback)))); return 0 }
    Import-WikiBudgets
    Initialize-WdgInputs
    if (($mode -ceq 'branch') -and $script:WdgIfRec -and -not $script:WdgTaskBr) { return 0 }
    if ($script:WdgGit) {
        Start-WdgRefs
        if (($mode -cne 'wip') -and ($mode -cne 'team') -and ($script:WdgTaskBr -or -not $script:WikiFirstBase)) { Start-WdgPick }
        if (($mode -cne 'wip') -and ($mode -cne 'team') -and $script:WdgTaskBr -and ($script:WikiHeadBaseHow -cne 'unborn')) {
            Start-WdgBranch $script:WikiTop 'HEAD'
            # the team view's path overlap
            if ($mode -ceq 'full') { $x = [string[]]@('diff', '--name-only', '--no-renames', ($script:WikiHeadBase + '...HEAD')); Start-WdgGit ([string]::Join(' ', $x)) $script:WikiTop $x }
        }
        if ($mode -ceq 'full') {
            Start-WdgPages
            if ($script:WdgHave) { Start-WdgGit 'wdg-landed' $script:WikiTop @('log', '--first-parent', '--merges', '-n', '3', '--format=%cs%x09%s', $script:WikiHeadBase, '--') }
            Start-WdgInt
        }
    }
    Initialize-WdgTool
    if ($mode -ceq 'team') {
        $cap = [int](Get-WikiBudget 'wiki-output' 'digest-team')
        if ($script:WdgHave) { $t = Get-WikiTeamText 'full' $false $null $null '' '' } else { $t = "no team view: it needs a git work tree that holds the wiki, and a base (bases --show)`n" }
        $f = [IO.Path]::Combine((Get-WikiRT), 'team.full'); [IO.File]::WriteAllBytes($f, $script:WikiUtf8.GetBytes($t))
        $u = $script:WikiUtf8.GetString((Get-WikiCapSection $f ($cap - 80) 'team show'))
        if ($u -cne $t) { [void]$script:WdgCut.Add('teamall') }
        Write-WikiOut (Get-WdgPageText $cap @(, @('teamall', ([string[]]$u.Substring(0, $u.Length - 1).Split([char]10))))); return 0
    }
    if ($mode -ceq 'full') {
        # what needs neither the team view nor the record, while git answers the rest
        Read-WdgPages; $cur = Get-WdgCurrent; $cat = Get-WdgCatalog; $land = Get-WdgLanded; $lg = Get-WdgLogLines
    }
    # --if-record: done, without the team view, when no record fits the branch
    if ($script:WdgIfRec -and (-not (Test-WdgPick)) -and ($script:WtHow -ceq 'none')) { return 0 }
    $own = [object[]]@(); $team = $null
    if ($script:WdgHave -and (($mode -cne 'branch') -or (-not $script:WdgTaskBr) -or -not (Test-WdgPick))) {
        $script:WtmOwnOut = New-Object System.Collections.Generic.List[object]
        $t = Get-WikiTeamText 'section' $false $null $null '' ''
        $team = [string[]]$t.Substring(0, $t.Length - 1).Split([char]10)
        if ($team[$team.Length - 1] -cmatch '\A\+[0-9]+ more .* team show\z') { [void]$script:WdgCut.Add('team') }
        $own = Get-WdgOwn
    }
    if ($mode -ceq 'wip') {
        $cap = [int](Get-WikiBudget 'wiki-output' 'digest-wip')
        Write-WikiOut (Get-WdgPageText $cap @(, @('wipall', (Get-WdgWip $own ($cap - 80))))); return 0
    }
    if ($mode -ceq 'branch') {
        $cap = [int](Get-WikiBudget 'wiki-output' 'digest-branch')
        $w = Get-WdgWork 'branch' ($cap - 80) $own
        if ($null -eq $w) { return 0 }
        Write-WikiOut (Get-WdgPageText $cap @(, @('wip', $w))); return 0
    }
    if ($script:WdgGit) {
        if (-not $script:WdgHave) {
            Initialize-WtmPaths; $script:WtmFetch = 'no fetch yet'; $fh = $script:WtmCommon + '/FETCH_HEAD'
            if ([IO.File]::Exists($fh)) { $script:WtmFetch = Get-WtmIso (Get-WtmEpoch ([IO.File]::GetLastWriteTimeUtc($fh))) }
        }
    } else { $script:WtmFetch = 'no git'; $script:WdgInt = $false }
    $head = Get-WdgHeader
    $work = Get-WdgWork 'full' 2900 $own
    Update-WdgIntegrity
    $health = Get-WdgHealth; $notes = Get-WdgNotices
    $page = Get-WdgPageText ([int](Get-WikiBudget 'wiki-output' 'digest')) @(@('header', $head), @('notices', $notes), @('wip', $work), @('current', $cur), @('catalog', $cat), @('team', $team), @('landed', $land), @('log', $lg), @('health', $health))
    Write-WikiOut $page
    if (New-WikiStateDir) { [void](Write-WikiLf ([IO.Path]::Combine($script:WikiState, 'digest.md')) $page) }
    Save-WdgNotices
    return 0
}
