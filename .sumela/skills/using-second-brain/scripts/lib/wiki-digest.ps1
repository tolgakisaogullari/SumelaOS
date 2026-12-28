# lib/wiki-digest.ps1 - sumela-wiki.ps1 digest (R1-21), twin of lib/wiki-digest.sh, which documents
# the page, its sections and caps, the notices, the caches and the speed plan in full. Dot-sourced
# by the dispatcher.
#   - Every variant is a full twin: the same stdout, byte for byte, and the same exit codes. The
#     two twins share the caches and the notices' state.
#   - The merges the integrity cache has not checked yet, and a remembered loss whose record file changed
#     or that another HEAD may bring back, are judged by lib/wiki-task-merge.sh through Git Bash
#     (sumela-wiki.sh digest --integrity, silent on stdout; its answer comes through the file
#     $env:SUMELA_DIGEST_INT_OUT names): one implementation of the merge rules. Nothing is run when no merge
#     since the last run changed a record, the usual case. Without Git Bash the Health line says so.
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
$script:WdgRun = [System.Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
$script:WdgNotes = [System.Collections.Generic.List[object]]::new()
$script:WdgUsage = 'digest takes --branch [--if-record], --wip, --team or --fallback, or nothing'
$script:WdgCut = New-WtmSet
$script:WdgCaps = @{ header = 300; notices = 380; wip = 2900; current = 3040; catalog = 450; team = 400; landed = 200; log = 120; health = 120 }
$script:WdgPicked = $null; $script:WdgHome = ''; $script:WdgIfRec = $false
$script:WdgFenceRe = [Regex]::new('\A {0,3}(```|~~~)')
$script:WdgRuleRe = [Regex]::new('\A {0,3}(-{3,}|\*{3,}|_{3,})[ \t]*\z')
$script:WdgBlankRe = [Regex]::new('\A[ \t]*\z')
$script:WdgGuardRe = [Regex]::new('\A(your current task|applies when you work on|then read |task ground rules|next \(|lifted in the last|decisions in force|(open|other) tasks of yours|no (open )?task record|which task|last summary|pointers:|core pages:|health:|team:|tool(:| \()|\[cut:|(sumelaos wiki )?digest:|--+ *end of wiki digest)')
$script:WdgHideRe = [Regex]::new('[\u00AD\u200C\u200D\uFE00-\uFE0F]')
$script:WdgSpaceRe = [Regex]::new('[\u00A0\u2000-\u200A\u202F\u205F\u3000]')
$script:WdgHashRe = [Regex]::new('\A#(\z|[ \t?])')
$script:WdgMarksRe = [Regex]::new('\A#+[ \t]*')
$script:WdgPlainRe = [Regex]::new('\A~?[A-Za-z0-9_./:@%+=,-]+\z')
$script:WdgDateRe = [Regex]::new('\A[0-9]{4}-[0-9]{2}-[0-9]{2}\z')
$script:WdgShaRe = [Regex]::new('\A([0-9a-f]{40}|[0-9a-f]{64})\z')

# --- The shared git inputs ----------------------------------------------------------------------------

function New-WdgProcess([string]$Dir, [string[]]$GitArgs, [string]$InputText, [bool]$Literal) {
    # one git, started: its stdout and stderr read in the background; run as Invoke-WikiGitRaw runs it
    if ($null -eq $script:WikiGitExe) {
        $g = @(Get-Command git -CommandType Application -ErrorAction SilentlyContinue)
        if ($g.Count -eq 0) { return @{ Fail = 'git is not on PATH' } }
        $script:WikiGitExe = $g[0].Path
    }
    $psi = [System.Diagnostics.ProcessStartInfo]::new()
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
    $ms = [IO.MemoryStream]::new()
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
    $errs = [System.Collections.Generic.List[string]]::new()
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
function Get-WdgGuard([string]$S) {
    # guard(): judged without the characters that do not show, the blanks before it and its heading marks
    $t = $script:WdgHideRe.Replace((ConvertTo-WtLowerAscii $S), '')
    $t = $script:WdgSpaceRe.Replace($t, ' ').TrimStart(' ', [char]9, '?')
    if ($script:WdgHashRe.IsMatch($t)) { return '| ' + $S }
    if ($script:WdgGuardRe.IsMatch($script:WdgMarksRe.Replace($t, '', 1))) { return '| ' + $S }
    return $S
}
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
    $t = [System.Collections.Generic.List[string]]::new(); $f = [System.Collections.Generic.List[bool]]::new()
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
    $o = [System.Collections.Generic.List[string]]::new(); $acc = 0; $om = 0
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
    $tot = 0; $left = 0; $some = $false; $len = [int[]]::new($L.Count)
    for ($i = 0; $i -lt $L.Count; $i++) {
        if (Test-WdgLeft $L[$i]) { $n = [int]$L[$i].Substring(1); $some = $true; $left += $n; $len[$i] = (Get-WdgLen (Get-WdgCutMark $n $Hint)) + 1 } else { $left++; $len[$i] = (Get-WdgLen $L[$i]) + 1 }
        $tot += $len[$i]
    }
    if ($tot -le $Cap) { foreach ($x in $L) { if (Test-WdgLeft $x) { $Out.Add((Get-WdgCutMark ([int]$x.Substring(1)) $Hint)) } else { $Out.Add($x) } }; return $some }
    $used = 0; $k = 0
    while (($k -lt $L.Count) -and (-not (Test-WdgLeft $L[$k])) -and ($used + $len[$k] + (Get-WdgLen (Get-WdgCutMark ($left - 1) $Hint)) + 1 -le $Cap)) { $used += $len[$k]; $Out.Add($L[$k]); $left--; $k++ }
    if ($Cap - $used -gt 4) { $Out.Add((Get-WdgEll (Get-WdgCutMark $left $Hint) ($Cap - $used - 1))) }
    return $true
}

# --- Inputs -------------------------------------------------------------------------------------------------------

function Test-WdgRepoHere {
    # _wdg_repo_here: a .git at the install or above it, where git would look [R1-21 review: A3]
    $d = ([string]$script:WikiRoot).Replace('\', '/')
    $ceil = New-WtmSet; foreach ($c in ([string]$env:GIT_CEILING_DIRECTORIES).Split([IO.Path]::PathSeparator)) { if ($c) { [void]$ceil.Add($c.Replace('\', '/')) } }
    while ($true) {
        if ([IO.Directory]::Exists($d + '/.git') -or [IO.File]::Exists($d + '/.git')) { return $true }
        $i = $d.LastIndexOf([char]'/'); if ($i -lt 0) { return $false }
        $u = $d.Substring(0, $i); if (-not $u) { $u = '/' }
        if (($u -ceq $d) -or $ceil.Contains($u)) { return $false }
        if ($u -ceq '/') { return ([IO.Directory]::Exists('/.git') -or [IO.File]::Exists('/.git')) }
        $d = $u
    }
}
function Update-WdgWorktreeSelf {
    # _wdg_worktree_self: this worktree's entry in git worktree list, under git's own top path [R1-21 review: A6]
    [void](Get-WdgOut 'worktree list --porcelain' 'git worktree list failed')
    $h = Get-WdgHit 'worktree list --porcelain'
    $ls = [string[]](Get-WikiTextLines (ConvertTo-WdgText $h.Bytes)); $at = [System.Collections.Generic.List[int]]::new(); $k = -1
    for ($i = 0; $i -lt $ls.Length; $i++) {
        if (-not $ls[$i].StartsWith('worktree ', $script:WikiOrd)) { continue }
        if ($ls[$i].Substring(9) -ceq $script:WikiTop) { return }
        $at.Add($i)
    }
    $t = ConvertTo-WtLowerAscii $script:WikiTop
    foreach ($i in $at) { if ((ConvertTo-WtLowerAscii $ls[$i].Substring(9)) -ceq $t) { $k = $i; break } }
    if (($k -lt 0) -and ($at.Count -gt 0) -and ($script:WtmGitPath -ceq ($script:WtmCommon + '/sumela-wiki'))) { $k = $at[0] }
    if ($k -lt 0) { return }
    $ls[$k] = 'worktree ' + $script:WikiTop
    $h.Bytes = $script:WikiUtf8.GetBytes([string]::Join("`n", $ls) + "`n")
}
function Get-WdgOut([string]$Key, [string]$What) {
    # _wdg_out: the bytes of a call started ahead, $null when it was never started. A failed one ends the run,
    # naming $What; without it, $false
    if (-not $script:WdgRun.ContainsKey($Key)) { return $null }
    $h = Get-WdgHit $Key
    if ($h.ExitCode -eq 0) { return ,([byte[]]$h.Bytes) }
    if (-not $What) { return $false }
    Write-WikiGitErr $h; Exit-WikiInternal ($What + ' (git''s message is above)')
}
function Initialize-WdgInputs {
    # _wdg_inputs
    $r = $script:WikiRoot
    $a = [string[]]@('rev-parse', '--show-toplevel', '--show-prefix')
    # one git for two answers, twice: each start costs more than what it asks. The install's place and the
    # git directories come from one rev-parse (split below); the settings of the bases and of the developer
    # from one config, whose readers each skip the other's keys
    $c = [string[]]@('rev-parse', '--path-format=absolute', '--git-common-dir', '--git-path', 'sumela-wiki')
    $both = 'plain both'; Start-WdgGit $both $r ($a + $c[1..4])
    if ([IO.Directory]::Exists($script:WikiDir)) { Start-WdgGit ('plain ' + $script:WikiDir + ' ' + [string]::Join(' ', $a)) $script:WikiDir $a }
    foreach ($x in @(
            , [string[]]@('config', '--show-scope', '--get-regexp', '^(sumela\.(baserefs|devkey|devkeyclaimed|teamremotes|teampullrefs)|init\.defaultbranch|remote\..+\.url|remote\..+\.promisor|extensions\.partialclone)$')
            , [string[]]@('worktree', 'list', '--porcelain'))) {
        Start-WdgGit ([string]::Join(' ', $x)) $r $x
        if ($x[0] -ceq 'config') { foreach ($k in @('^(sumela\.baserefs|init\.defaultbranch|remote\..+\.url|remote\..+\.promisor|extensions\.partialclone)$', '^sumela\.(devkey|devkeyclaimed|teamremotes|teampullrefs)$')) { $script:WdgRun['config --show-scope --get-regexp ' + $k] = $script:WdgRun[[string]::Join(' ', $x)] } }
    }
    $script:WdgGit = $false; $script:WdgHave = $false; $script:WdgTaskBr = $false; $script:WdgOnBr = $false; $script:WdgHead = ''; $script:WtBranch = ''; $script:WtTaskBr = $false
    $script:WtmMeRaw = ''; $script:WtmMe = ''
    $script:WtmEpoch = Get-WikiUnixNow
    $script:WtNow = Get-WtmIso $script:WtmEpoch
    $script:WtNow1 = Get-WtmIso ($script:WtmEpoch + 86400)
    $script:WtmC14 = Get-WtmIso ($script:WtmEpoch - 14 * 86400)
    $h = Get-WdgHit $both; $n = -1; for ($i = 0; ($i -lt 2) -and ($h.Bytes.Length -gt 0); $i++) { $n = [Array]::IndexOf($h.Bytes, [byte]10, $n + 1); if ($n -lt 0) { $n = $h.Bytes.Length - 1; break } }
    foreach ($x in @(@(('plain ' + $r + ' ' + [string]::Join(' ', $a)), 0, ($n + 1)), @([string]::Join(' ', $c), ($n + 1), ($h.Bytes.Length - $n - 1)))) {
        $b = [byte[]]::new([int]$x[2]); [Array]::Copy($h.Bytes, [int]$x[1], $b, 0, $b.Length)
        $script:WdgRun[[string]$x[0]] = @{ R = $null; Done = [pscustomobject]@{ ExitCode = $h.ExitCode; Bytes = $b; Err = $h.Err } }
    }
    if (-not (Initialize-WikiWorkTree)) {
        if (-not (Test-WdgRepoHere)) { return }
        $h = Get-WdgHit ('plain ' + $r + ' ' + [string]::Join(' ', $a)); $m = 'no message'; if (($null -ne $h) -and (@($h.Err).Count -gt 0)) { $m = [string]@($h.Err)[0] }
        Exit-WikiInternal ('there is a .git here, and git cannot read the repository: ' + (Get-WtmCx $m 300))
    }
    $script:WdgGit = $true
    Initialize-WtmPaths
    Update-WdgWorktreeSelf
    $script:WdgWts = [System.Collections.Generic.List[object]]::new()
    $cur = $null
    foreach ($l in (Get-WikiTextLines (Invoke-WikiTopGit @('worktree', 'list', '--porcelain')).Out)) {
        if ($l.StartsWith('worktree ', $script:WikiOrd)) { $cur = @{ P = $l.Substring(9); B = '-'; H = '' }; $script:WdgWts.Add($cur) }
        elseif ($null -eq $cur) { continue }
        elseif ($l.StartsWith('HEAD ', $script:WikiOrd)) { $cur.H = $l.Substring(5) }
        elseif ($l.StartsWith('branch ', $script:WikiOrd)) { $cur.B = $l.Substring(7) }
    }
    $selfAt = $false
    foreach ($w in $script:WdgWts) {
        if (($w.P -cne $script:WikiTop) -or -not $w.H) { continue }
        if ($w.B -cne '-') { Set-WdgAnswer 'symbolic-ref -q HEAD' 0 $w.B } else { Set-WdgAnswer 'symbolic-ref -q HEAD' 1 '' }
        if ($w.H.Trim('0').Length -gt 0) { $script:WdgHead = $w.H; Set-WdgAnswer 'rev-parse -q --verify HEAD^{commit}' 0 $w.H }
        $selfAt = $true; break
    }
    if (-not $selfAt) { $o = Invoke-WikiTopGit @('rev-parse', '-q', '--verify', 'HEAD^{commit}'); if ($o.ExitCode -eq 0) { $script:WdgHead = ([string]$o.Out).Trim() } }
    Initialize-WtmCfg
    if ($script:WtmMeRaw) { Set-WdgAnswer 'config --local --get sumela.devKey' 0 $script:WtmMeRaw } else { Set-WdgAnswer 'config --local --get sumela.devKey' 1 '' }
    if (-not (Import-WikiBases)) { Exit-WikiInternal 'cannot read the bases (git''s message is above)' }
    if (-not (Find-WikiHeadBase)) { Exit-WikiInternal 'cannot read HEAD and the bases (git''s message is above)' }
    Initialize-WtBranch
    $script:WdgTaskBr = $script:WtTaskBr
    $script:WdgHave = [bool]$script:WikiTopRel -and [bool]$script:WikiFirstBase
    $script:WdgOnBr = [bool]$script:WikiHeadRef -and -not $script:WikiFirstBase
    if ($script:WikiTopRel -and ($script:WdgTaskBr -or -not $script:WikiFirstBase) -and [IO.Directory]::Exists([IO.Path]::Combine($script:WikiDir, '_tasks'))) {
        $x = [string[]]@('ls-files', '--', ($script:WikiTopRel + '/_tasks'))
        Start-WdgGit ([string]::Join(' ', $x)) $script:WikiTop $x
    }
}
function Get-WdgNotBases {
    $o = [System.Collections.Generic.List[string]]::new()
    $o.Add('--not'); foreach ($b in $script:WikiBaseRefs) { $o.Add($b) }; $o.Add('--')
    return ,($o.ToArray())
}
function Start-WdgRefs {
    $x = [System.Collections.Generic.List[string]]::new()
    foreach ($y in @('for-each-ref', '--sort=-committerdate', '--format=%(refname)%09%(committerdate:unix)%09%(symref)%09%(tree)')) { $x.Add($y) }
    foreach ($b in $script:WikiBaseRefs) { $x.Add('--no-merged=' + $b) }
    $x.Add('refs/heads'); $x.Add('refs/remotes')
    $script:WdgFerKey = [string]::Join(' ', $x.ToArray())
    Start-WdgGit $script:WdgFerKey $script:WikiTop $x.ToArray()
}
function Start-WdgBranch([string]$Dir, [string]$Rev, [bool]$Status) {
    Start-WdgGit 'wdg-commits' $Dir (@('log', '--no-merges', '--no-renames', '--name-only', '--format=%x01%ct', '-n', '100', $Rev) + (Get-WdgNotBases))
    if ($Status) { Start-WdgGit 'wdg-status' $Dir @('--no-optional-locks', 'status', '--porcelain=v1', '-z', '--no-renames', '--untracked-files=normal') }
}
$script:WdgPageNames = @('active-project-context', '_INDEX', '_LOG', 'architecture-decisions')
function Start-WdgPages {
    if (-not $script:WdgHave) { return }
    $t = ''
    foreach ($p in $script:WdgPageNames) { $t += $script:WikiHeadBase + ':' + $script:WikiTopRel + '/' + $p + '.md' + "`n" }
    Start-WdgGit 'wdg-pages' $script:WikiTop @('cat-file', '--batch=%(objecttype) %(objectsize)') $t
}
function Get-WdgActive([string[]]$Lines, [string]$Key, [string]$Br) {
    # the bullets of "## Active Work" that name this branch or "@<the developer key>", each with the lines indented
    # under it (_wdg_pages: active()): N, how many, and Lines, two at most, those that name the branch first
    $o = [System.Collections.Generic.List[object]]::new(); $on = $false; $inc = $false; $kr = $null; $bc = $null; $cur = $null; $ind = 0
    if ($Key) { $kr = [Regex]::new('@' + [regex]::Escape($Key) + '[^a-z0-9_-]') }
    if ($Br) { $bc = [Regex]::new('(?<![A-Za-z0-9_./-])' + [regex]::Escape($Br) + '(?![A-Za-z0-9_/-])') }
    foreach ($s in $Lines) {
        if ($s -cmatch '\A##? ') { $on = $s.StartsWith('## Active Work', $script:WikiOrd); $cur = $null; continue }
        if (-not $on) { continue }
        if ($inc) { if ($s.IndexOf('-->', $script:WikiOrd) -ge 0) { $inc = $false }; continue }
        if ($s.IndexOf('<!--', $script:WikiOrd) -ge 0) { if ($s.IndexOf('-->', $script:WikiOrd) -lt 0) { $inc = $true }; continue }
        $x = $s.TrimStart(' ', [char]9); if (-not $x) { continue }
        $d = $s.Length - $x.Length
        if (($null -ne $cur) -and ($d -gt $ind)) { if ((Get-WdgLen $cur.T) -lt 900) { $cur.T += ' / ' + ($x -creplace '\A[-*+][ \t]+', '') }; continue }
        $cur = $null; if (-not ($x -cmatch '\A[-*+][ \t]')) { continue }
        $h = 0; if (($null -ne $bc) -and $bc.IsMatch($s)) { $h = 2 } elseif (($null -ne $kr) -and $kr.IsMatch((ConvertTo-WtLowerAscii $s) + ' ')) { $h = 1 }
        if ($h -gt 0) { $cur = [pscustomobject]@{ T = $x; H = $h }; $ind = $d; $o.Add($cur) }
    }
    $l = [System.Collections.Generic.List[string]]::new()
    foreach ($h in @(2, 1)) { foreach ($x in $o) { if (($x.H -eq $h) -and ($l.Count -lt 2)) { $l.Add($x.T) } } }
    return [pscustomobject]@{ N = $o.Count; Lines = $l }
}
function Read-WdgPages {
    # _wdg_pages: WdgPage (per page: Size, Where, Data), WdgDiffers, WdgActive (Here, Lines), WdgLint, WdgLog
    # (the 2 newest headers), WdgAds
    $pg = [object[]]::new(4)
    $d = Get-WdgOut 'wdg-pages' 'cannot read the base''s pages'
    if ($null -ne $d) {
        $pos = 0; $whole = $true
        for ($n = 0; $n -lt 4; $n++) {
            $e = -1; if ($pos -lt $d.Length) { $e = [Array]::IndexOf($d, [byte]10, $pos) }
            if ($e -lt 0) { $whole = $false; break }
            $hd = $script:WikiUtf8.GetString($d, $pos, $e - $pos); $pos = $e + 1
            if ($hd -cmatch '\Ablob [0-9]+\z') { $sz = [int]$hd.Substring(5); if ($pos + $sz + 1 -gt $d.Length) { $whole = $false; break }; $pg[$n] = @{ Size = $sz; Where = 'base'; Data = (Get-WtSlice $d $pos $sz) }; $pos += $sz + 1 }
        }
        if (-not $whole) { Exit-WikiInternal 'git''s answer with the base''s pages is not whole' }
    }
    $script:WdgDiffers = $false; $mine = $null
    $f = [IO.Path]::Combine($script:WikiDir, $script:WdgPageNames[0] + '.md')
    if (($null -ne $pg[0]) -and (Test-WikiCopyFile $script:WikiDir ($script:WdgPageNames[0] + '.md'))) {
        # this checkout's copy against the base's, line ends aside
        $raw = { param([byte[]]$b) $t = $script:WikiUtf8.GetString($b); if ($t.EndsWith("`n", $script:WikiOrd)) { $t = $t.Substring(0, $t.Length - 1) }; $o = $t.Split([char]10); for ($i = 0; $i -lt $o.Length; $i++) { if ($o[$i].EndsWith("`r", $script:WikiOrd)) { $o[$i] = $o[$i].Substring(0, $o[$i].Length - 1) } }; return [string]::Join("`n", $o) }
        $own = [IO.File]::ReadAllBytes($f)
        if ((& $raw $own) -cne (& $raw $pg[0].Data)) { $script:WdgDiffers = $true; $mine = ConvertTo-WtLines $own }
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
    $br = ''; if ($script:WdgTaskBr) { $br = $script:WtBranch }
    $script:WdgActive = @{ Here = $false; N = 0; Lines = ([System.Collections.Generic.List[string]]::new()) }
    if ($script:WtmMe -or $br) {
        if ($null -ne $mine) { $a = Get-WdgActive $mine $script:WtmMe $br; if ($a.N -gt 0) { $script:WdgActive = @{ Here = $true; N = $a.N; Lines = $a.Lines } } }
        if ((-not $script:WdgActive.Here) -and ($pg[0].Size -ge 0)) { $a = Get-WdgActive (ConvertTo-WtLines $pg[0].Data) $script:WtmMe $br; $script:WdgActive.N = $a.N; $script:WdgActive.Lines = $a.Lines }
    }
    # the log's headers
    $script:WdgLint = ''; $d1 = ''; $d2 = ''; $t1 = ''; $t2 = ''
    $b = $pg[2].Data; $o = Get-WikiBodyStart $b
    foreach ($m in [regex]::Matches($script:WikiUtf8.GetString($b, $o, $b.Length - $o).Replace([char]0, [char]1), '(?m)^## \[([0-9]{4}-[0-9]{2}-[0-9]{2})\][ \t]*([^\n]*)')) {
        $dt = $m.Groups[1].Value; $t = $m.Groups[2].Value; if ($t.EndsWith("`r", $script:WikiOrd)) { $t = $t.Substring(0, $t.Length - 1) }
        if (($t -cmatch '\Alint([ \t|]|\z)') -and ($t -cnotmatch '\Alint[ \t]*\|[ \t]*Auto memory update') -and ([string]::CompareOrdinal($dt, $script:WdgLint) -gt 0)) { $script:WdgLint = $dt }
        if ([string]::CompareOrdinal($dt, $d1) -ge 0) { $d2 = $d1; $t2 = $t1; $d1 = $dt; $t1 = $t } elseif ([string]::CompareOrdinal($dt, $d2) -ge 0) { $d2 = $dt; $t2 = $t }
    }
    $script:WdgLog = [System.Collections.Generic.List[object]]::new()
    if ($d1) { $script:WdgLog.Add(@($d1, $t1)) }; if ($d2) { $script:WdgLog.Add(@($d2, $t2)) }
    # the decision register's entries
    $b = $pg[3].Data; $o = Get-WikiBodyStart $b
    $fence = $false; $id = -1
    $ad = [System.Collections.Generic.Dictionary[int,object]]::new()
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
    $keys = [int[]]::new($ad.Count); $ad.Keys.CopyTo($keys, 0); [Array]::Sort($keys); [Array]::Reverse($keys)
    $script:WdgAds = [System.Collections.Generic.List[object]]::new()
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
    # the path runs as it is printed: with $HOME as ~, or whole and quoted; a long one is shortened, and says so
    $p = [string]$script:WdgTool; $t = Get-WdgHomePath $p
    if (-not $script:WdgPlainRe.IsMatch($t)) { $t = Get-WtPasteQ $p }
    if ((-not $t) -or ((Get-WdgLen $t) -gt 150)) {
        $t = ConvertTo-WtSan $p
        if ((Get-WdgLen $t) -gt 120) {
            $e = $t
            while ((Get-WdgLen $e) -gt 70) { $k = -1; if ($e.Length -gt 1) { $k = $e.IndexOf([char]'/', 1) }; if ($k -lt 0) { break }; $e = $e.Substring($k) }
            if ((Get-WdgLen $e) -gt 80) { $e = '' }
            $t = (Get-WtmCut $t (117 - (Get-WdgLen $e))) + $script:WdgEll + $e
        }
        $t += ' (digest --fallback: whole)'
    }
    $t2 = 'tool (runs the commands below): ' + $t + ' (PowerShell: .ps1)'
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
    $out = [System.Collections.Generic.List[string]]::new()
    $pg = $script:WdgPage[0]; $sz = [int]$pg.Size; $bud = [int](Get-WikiBudget 'wiki-page' 'active-project-context.md'); $cap = 3040
    $rel = Get-WdgEll (ConvertTo-WtSan ($script:WikiRel + '/active-project-context.md')) 120
    if ($sz -lt 0) { $out.Add('# Current state'); $out.Add('(no active-project-context.md on the base or in this checkout)'); return ,$out }
    $raw = Get-WdgReduced $pg.Data $sz
    $mx = 0; if ($sz -le 16000) { foreach ($x in $raw) { $n = Get-WdgLen $x; if ($n -gt $mx) { $mx = $n } } }
    $p = Read-WdgPage $raw
    $src = 'this checkout'; if ($pg.Where -ceq 'base') { $src = 'base' }
    $l = '# Current state (' + $src; if ($p.Du) { $l += ', ' + $p.Du }
    # the heading, and what it says when this checkout holds another text
    $hds = [System.Collections.Generic.List[string]]::new(); $hds.Add($l + ')')
    if ($script:WdgDiffers) {
        $hds.Add($l + '; this checkout''s copy differs)')
        $tr = $script:WikiTopRel + '/active-project-context.md'; if ($script:WikiPrefix) { $tr = ':/' + $tr }
        $a = Get-WtPasteQ (Get-WikiShortRef $script:WikiHeadBase); $b = Get-WtPasteQ $tr
        if ($a -and $b -and ((Get-WdgLen $a) + (Get-WdgLen $b) -le 200)) { $hds.Add($l + '; this checkout''s copy differs: git diff ' + $a + ' -- ' + $b + ')') }
    }
    $heads = [System.Collections.Generic.List[string]]::new(); $secs = [System.Collections.Generic.List[object]]::new()
    $heads.Add(''); $secs.Add(([System.Collections.Generic.List[string]]::new()))
    $focus = $false; $old = $false
    for ($i = 0; $i -lt $p.T.Length; $i++) {
        $s = $p.T[$i]
        if (-not $p.F[$i]) {
            if ($s.StartsWith('# ', $script:WikiOrd)) { continue }
            if ($s.StartsWith('## ', $script:WikiOrd)) {
                $heads.Add((Get-WdgGuard (Get-WdgEll (ConvertTo-WtSan $s) 120))); $secs.Add(([System.Collections.Generic.List[string]]::new()))
                if ($s -cmatch '\A## Focus[ \t]*\z') { $focus = $true }
                if ($s -cmatch '\A## Active (Work|Sprint)') { $old = $true }
                continue
            }
            if (($heads.Count -eq 1) -and $s.StartsWith('>', $script:WikiOrd)) { continue }
        }
        if (Test-WdgLeft $s) { $secs[$secs.Count - 1].Add($s) } else { $secs[$secs.Count - 1].Add((Get-WdgGuard (ConvertTo-WtSan $s))) }
    }
    if ($focus -and -not $old) {
        $sl = [System.Collections.Generic.List[string]]::new()
        for ($k = 0; $k -lt $heads.Count; $k++) { if ($k -gt 0) { $sl.Add($heads[$k]) }; foreach ($x in $secs[$k]) { $sl.Add($x) } }
        $tot = 0; foreach ($x in $sl) { if (Test-WdgLeft $x) { $tot += $bud } else { $tot += (Get-WdgLen $x) + 1 } }
        # a page within its budget is whole: the longest heading that leaves it room
        $w = [Math]::Min($tot, $bud); $h = $hds.Count - 1
        while (($h -gt 0) -and ((Get-WdgLen $hds[$h]) + 1 + $w -gt $cap)) { $h-- }
        $out.Add($hds[$h]); $room = [Math]::Min($bud, $cap - (Get-WdgLen $hds[$h]) - 1)
        if ($tot -gt $room) { for ($i = 0; $i -lt $sl.Count; $i++) { $sl[$i] = Get-WdgEll $sl[$i] 400 } }
        if ($sl.Count -eq 0) { $out.Add('(the page is empty)') }
        $hint = $rel; if ($sz -gt $bud) { $hint = 'over the page budget (W01): ' + $rel }
        if (Add-WdgCapped $out $sl $room $hint) { [void]$script:WdgCut.Add('current') }
        if ($sz -gt $bud) { $script:WdgW01 = $sz }
        return ,$out
    }
    # a legacy page: Active Work left out but for the lines of the reader, the other sections within 2,500 B and the cap
    $out.Add($hds[$hds.Count - 1]); $used = (Get-WdgLen $hds[$hds.Count - 1]) + 1
    $skip = $false; $ks = [System.Collections.Generic.List[int]]::new(); $z = [System.Collections.Generic.List[int]]::new(); $tot = 0
    for ($k = 0; $k -lt $heads.Count; $k++) {
        if ($heads[$k].StartsWith('## Active Work', $script:WikiOrd)) { $skip = $true; continue }
        if ($secs[$k].Count -eq 0) { continue }
        $n = 0; if ($k -gt 0) { $n = (Get-WdgLen $heads[$k]) + 1 }
        for ($i = 0; $i -lt $secs[$k].Count; $i++) { $secs[$k][$i] = Get-WdgEll $secs[$k][$i] 400; if (Test-WdgLeft $secs[$k][$i]) { $n += 2500 } else { $n += (Get-WdgLen $secs[$k][$i]) + 1 } }
        $ks.Add($k); $z.Add($n); $tot += $n
    }
    $act = [System.Collections.Generic.List[string]]::new()
    foreach ($x in $script:WdgActive.Lines) { $x = ConvertTo-WtSan $x; if ((Get-WdgLen $x) -gt 300) { $x = (Get-WdgEll $x 294) + ' [cut]' }; $act.Add($x) }
    $n = $script:WdgActive.N - $act.Count; if ($n -gt 0) { $act.Add('+' + (Get-WdgPlural $n 'more line') + ' of yours in that section') }
    $l1 = '[' + $rel + ', a page of the 0.19 layout, ' + $sz + ' B, until it is compacted.'
    if ($skip) {
        if ($act.Count -gt 0) { $l1 += ' Of its "## Active Work", a line per developer or branch, only what names you or this branch is here: the rest is in' } else { $l1 += ' Its "## Active Work", a line per developer or branch, is left out, and yours may be there: read' }
        $l1 += ' that section of the file (grep -n "^## " finds it).'
    }
    $l2 = ''; if (($sz -le 16000) -and ($raw.Length -le 2000) -and ($mx -le 2000)) { $l2 = '[when the task needs the rest, you may Read that file whole, later]' }
    $need = (Get-WdgLen $l1) + 1; if ($l2) { $need += $l2.Length + 1 }
    if ($act.Count -gt 0) {
        $la = 'From its "## Active Work"'; if ($script:WdgActive.Here) { $la += ', in this checkout''s copy' }; $la += ':'
        $need += $la.Length + 1; foreach ($x in $act) { $need += (Get-WdgLen $x) + 1 }
    }
    $room = $cap - $used - $need; $c1 = ' Its sections are cut to fit.'
    $cutn = ($tot -gt 2500) -or ($tot -gt $room); if ($cutn) { $room -= $c1.Length; $l1 += $c1 }
    if ($room -gt 2500) { $room = 2500 }
    if ($skip -or $cutn) { $out.Add($l1 + ']'); if ($l2) { $out.Add($l2) }; [void]$script:WdgCut.Add('current') }
    if ($act.Count -gt 0) { $out.Add($la); foreach ($x in $act) { $out.Add($x) } }
    $m = $ks.Count
    if (($m -eq 0) -and -not $skip) { $out.Add('(the page is empty)') }
    # the sections shown: as many, from the first, as can have $min bytes or all of theirs
    $min = 220; $drop = 0
    if ($tot -gt $room) {
        $r = $room - 60; $n = 0; $i = 0
        for (; $i -lt $m; $i++) { $n += [Math]::Min($z[$i], $min); if ($n -gt $r) { break } }
        if ($i -lt $m) { $drop = $m - $i; $m = $i; $room = $r }
    }
    $got = [int[]]::new($m); $left = $room; $open = $m
    while ($open -gt 0) {
        $share = [int][Math]::Floor($left / $open); $hit = $false
        for ($i = 0; $i -lt $m; $i++) { if (($got[$i] -eq 0) -and ($z[$i] -le $share)) { $got[$i] = $z[$i]; $left -= $z[$i]; $open--; $hit = $true } }
        if (-not $hit) { for ($i = 0; $i -lt $m; $i++) { if ($got[$i] -eq 0) { $got[$i] = $share } }; break }
    }
    for ($j = 0; $j -lt $m; $j++) {
        $sl = [System.Collections.Generic.List[string]]::new(); $hint = 'the top of ' + $rel
        if ($ks[$j] -gt 0) { $sl.Add($heads[$ks[$j]]); $hint = '"' + (Get-WdgEll $heads[$ks[$j]].Replace('"', "'") 50) + '" of ' + $rel }
        foreach ($x in $secs[$ks[$j]]) { $sl.Add($x) }
        [void](Add-WdgCapped $out $sl $got[$j] $hint)
    }
    if ($drop -gt 0) { $x = '[+' + $drop + ' more section'; if ($drop -ne 1) { $x += 's' }; $out.Add($x + ' of that page]') }
    return ,$out
}
# --- Sections 5, 7 and 8: the catalog head, recently landed, the log ----------------------------------------------------

function Get-WdgCatalog {
    $dot = $script:WdgSep; $ar = $script:WdgAr
    $out = [System.Collections.Generic.List[string]]::new()
    $out.Add('# Catalog')
    $p = 'Pointers: decisions' + $ar + 'entry architecture-decisions --list' + $dot + 'debt' + $ar + 'entry tech-debt-and-known-issues --list' + $dot + 'pages' + $ar + 'catalog index' + $dot + 'anything' + $ar + 'search "<terms>"'
    $out.Add($p)
    $room = 450 - 10 - (Get-WdgLen $p) - 1
    $d = ''; $n = $script:WdgAds.Count; $f = 0; $tl = [System.Collections.Generic.List[string]]::new()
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
    $core = $false; $C2 = [System.Collections.Generic.List[string]]::new(); $seen = New-WtmSet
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
    $out = [System.Collections.Generic.List[string]]::new()
    $h = Get-WdgOut 'wdg-landed' 'cannot read what landed on the base'
    if ($null -eq $h) { return ,$out }
    $t = ConvertTo-WdgText $h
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
        $out.Add((Get-WdgEll ('- ' + (Get-WtmIso ([long]$l.Substring(0, $k))).Substring(0, 10) + ' ' + (ConvertTo-WtSan $x)) 59))
    }
    return ,$out
}
function Get-WdgLogLines {
    $out = [System.Collections.Generic.List[string]]::new()
    foreach ($x in $script:WdgLog) { if ($out.Count -eq 0) { $out.Add('# Log') }; $out.Add((Get-WdgEll ('- ' + $x[0] + ' ' + (ConvertTo-WtSan $x[1])) 56)) }
    return ,$out
}

# --- Section 3: your work --------------------------------------------------------------------------------------------------

function Get-WdgOwn {
    # _wdg_own: the reader's open tasks, the copy that speaks for each and where it is
    $rows = [System.Collections.Generic.List[object]]::new()
    if ($script:WtmOwnOut.Count -eq 0) { return ,($rows.ToArray()) }
    $br = New-WtmMap; $held = New-WtmSet; $alive = New-WtmSet; $pushed = New-WtmSet
    foreach ($w in $script:WdgWts) { $br[$w.P] = [string]$w.B; if ($w.B -cne '-') { [void]$held.Add($w.B) } }
    $fer = Get-WdgOut $script:WdgFerKey 'git for-each-ref failed (the refs merged into no base)'
    foreach ($l in (Get-WikiTextLines (ConvertTo-WdgText $fer))) {
        $f = $l.Split([char]9); if (($f.Length -lt 3) -or $f[2]) { continue }
        if ($f[0].StartsWith('refs/heads/', $script:WikiOrd)) { [void]$alive.Add($f[0].Substring(11)) }
        elseif ($f[0].StartsWith('refs/remotes/', $script:WikiOrd)) {
            $x = $f[0].Substring(13); $best = ''
            foreach ($r in $script:WikiRemotes) { if ($r -and $x.StartsWith($r + '/', $script:WikiOrd) -and ($r.Length -gt $best.Length)) { $best = $r } }
            if ($best) { [void]$pushed.Add($x.Substring($best.Length + 1)) }
        }
    }
    $me = $script:WtmMe; $by = New-WtmMap; $keys = [System.Collections.Generic.List[string]]::new()
    foreach ($o in $script:WtmOwnOut) {
        $lv = $false
        if ($o.CpS -cne '-') {
            if ($o.Kind -ceq 'w') { $lv = $br.ContainsKey($o.Place) -and ([string]$br[$o.Place] -ceq ('refs/heads/' + $o.CpB)) }
            elseif ($o.Kind -ceq 'h') { $lv = ($o.Place -ceq ('refs/heads/' + $o.CpB)) }
        }
        $od = 3; if ($o.Kind -ceq 'w') { $od = 1; if ($o.Place -ceq $script:WikiTop) { $od = 0 } } elseif ($o.Kind -ceq 'b') { $od = 2 }
        $up = $o.Upd; if ($up -ceq '-') { $up = '' }; $cs = $o.CpS; if ($cs -ceq '-') { $cs = '' }
        $c = [pscustomobject]@{ O = $o; Lv = $lv; Od = $od; Up = $up; Cs = $cs; Cl = (($o.Status -ceq 'done') -or ($o.Status -ceq 'abandoned')) }
        if (-not $by.ContainsKey($o.Key)) { $by[$o.Key] = [System.Collections.Generic.List[object]]::new(); $keys.Add($o.Key) }
        $by[$o.Key].Add($c)
    }
    $better = { param($i, $j)
        $c = Compare-WtmCp $i.Cs $j.Cs; if ($c -ne 0) { return ($c -gt 0) }
        $c = Compare-WtmCp $i.Up $j.Up; if ($c -ne 0) { return ($c -gt 0) }
        if ($i.Lv -ne $j.Lv) { return $i.Lv }
        if ($i.Od -ne $j.Od) { return ($i.Od -lt $j.Od) }
        if ($i.O.Sec -ne $j.O.Sec) { return ($i.O.Sec -gt $j.O.Sec) }
        return ((Compare-WtmCp $i.O.Ord $j.O.Ord) -lt 0) }
    foreach ($k in $keys) {
        $w = $null; $r = $null
        foreach ($c in $by[$k]) {
            if ($c.O.Kind -ceq 'r') { if (($c.O.Owner -ceq $me) -and (-not $c.Cl) -and (($null -eq $r) -or (& $better $c $r))) { $r = $c } }
            elseif (($null -eq $w) -or (& $better $c $w)) { $w = $c }
        }
        if ($null -eq $w) {
            if ($null -ne $r) { $o = $r.O; $rows.Add([pscustomobject]@{ G = 2; RDate = $o.RDate; RSec = $o.Sec; Key = $k; Status = $o.Status; Where = 'R'; File = $o.Place; Wt = ''; Br = ''; Fl = 'P'; CpS = '-'; CpB = '-'; CpN = '-'; Title = $o.Title; Blob = $o.Blob; Note = ''; NoteN = 0; Tie = $false; PNote = ''; PNoteN = 0 }) }
            continue
        }
        # the newest word of a copy here on whether the task is open; a task handed over is not the reader's
        $cl = $w.Cl; foreach ($c in $by[$k]) { if (($c.O.Kind -cne 'r') -and $c.Cl -and ((Compare-WtmCp $c.Up $w.Up) -ge 0)) { $cl = $true } }
        if ($cl -or ($w.O.Owner -cne $me)) { continue }
        $rd = ''; $sc = [long]0; $ol = ''; $on = 0; $pl = ''; $pn = 0; $tie = $false; $here = $false; $so = New-WtmSet
        $nm = { param($o) if ($o.Kind -ceq 'w') { return 'worktree ' + $o.Place }; return ($o.Place -creplace '\Arefs/(heads|remotes)/', '') }
        foreach ($c in $by[$k]) {
            $o = $c.O
            if (($o.Kind -ceq 'h') -and $script:WdgTaskBr -and ($o.Place -ceq ('refs/heads/' + $script:WtBranch))) { $here = $true }
            if (($o.Kind -ceq 'w') -or ($o.Kind -ceq 'h')) { $x = Compare-WtmCp $o.RDate $rd; if ((-not $rd) -or ($x -gt 0) -or (($x -eq 0) -and ($o.Sec -gt $sc))) { $rd = $o.RDate; $sc = $o.Sec } }
            if ([object]::ReferenceEquals($c, $w) -or ($o.Kind -ceq 'r') -or ($o.Blob -ceq $w.O.Blob) -or $so.Contains($o.Blob)) { continue }
            if ($c.Lv -or ((Compare-WtmCp $o.RDate $w.O.RDate) -ge 0)) { [void]$so.Add($o.Blob); if ($on -eq 0) { $ol = & $nm $o }; $on++; if (((Compare-WtmCp $c.Cs $w.Cs) -eq 0) -and ((Compare-WtmCp $c.Up $w.Up) -eq 0)) { $tie = $true } }
        }
        foreach ($c in $by[$k]) {
            $o = $c.O; if (($o.Kind -cne 'r') -or ($o.Blob -ceq $w.O.Blob) -or $so.Contains($o.Blob) -or ((Compare-WtmCp $c.Up $w.Up) -le 0)) { continue }
            [void]$so.Add($o.Blob); if ($pn -eq 0) { $pl = & $nm $o }; $pn++
        }
        $o = $w.O; if (-not $rd) { $rd = $o.RDate; $sc = $o.Sec }
        $wh = 'B'; $f = $o.Place; $wt = ''
        if ($o.Kind -ceq 'w') { $wh = 'W'; $wt = $o.Place; if ($wt -ceq $script:WikiTop) { $wh = 'H' }; $f = $wt + '/' + $script:WikiTopRel + '/_tasks/' + $k + '.md' } elseif ($o.Kind -ceq 'h') { $wh = 'L' }
        $b = $o.CpB; if ($b -ceq '-') { $b = '' }
        if ($w.Lv) { $fl = 'A' } elseif (-not $b) { $fl = 'N' } elseif ($held.Contains('refs/heads/' + $b) -or $alive.Contains($b)) { $fl = 'O' } elseif ($pushed.Contains($b)) { $fl = 'P' } elseif ($here) { $fl = 'O' } else { $fl = 'F' }
        $g = 0; if ($fl -ceq 'F') { $g = 1 }
        $rows.Add([pscustomobject]@{ G = $g; RDate = $rd; RSec = $sc; Key = $k; Status = $o.Status; Where = $wh; File = $f; Wt = $wt; Br = $b; Fl = $fl; CpS = $o.CpS; CpB = $o.CpB; CpN = $o.CpN; Title = $o.Title; Blob = $o.Blob; Note = $ol; NoteN = $on; Tie = $tie; PNote = $pl; PNoteN = $pn })
    }
    $a = $rows.ToArray()
    [Array]::Sort($a, [Comparison[object]]{ param($x, $y)
        if ($x.G -ne $y.G) { return ($x.G - $y.G) }
        $c = Compare-WtmCp $y.RDate $x.RDate; if ($c -ne 0) { return $c }
        if ($x.RSec -ne $y.RSec) { if ($y.RSec -gt $x.RSec) { return 1 }; return -1 }
        return [string]::CompareOrdinal($y.Key, $x.Key) })
    return ,$a
}
function Get-WdgHeldBy([string]$Ref) {
    # heldby(): where a task whose copy is on that ref can be closed: 'pull', or the branch to be on
    if (-not $Ref.StartsWith('refs/remotes/', $script:WikiOrd)) { return (Get-WdgEll (ConvertTo-WtSan ($Ref -creplace '\Arefs/heads/', '')) 40) }
    $co = [string]$script:WtBranch; if ($co -and $Ref.EndsWith('/' + $co, $script:WikiOrd)) { return 'pull' }
    return ((Get-WdgEll (ConvertTo-WtSan ($Ref -creplace '\Arefs/remotes/[^/]*/', '')) 40) + ' after git pull')
}
function Get-WdgClosed([string]$Key, [string]$Where, [string]$Dir, [string]$Held) {
    # closed(): what closes it, for a list line
    if ($Held -ceq 'pull') { return 'git pull, then task close ' + $Key }
    $l = 'task close ' + $Key; if ($Where -ceq 'H') { return $l }
    if ($Where -ceq 'W') { if (-not $Dir) { $Dir = 'its worktree (git worktree list)' }; return $l + ' in ' + $Dir }
    return $l + ' on ' + $Held
}
function Get-WdgCounts($Rows, [int]$Max) {
    # _wdg_counts: N (each with Rules, Decisions, Superseded and its place) and More
    $n = [Math]::Min($Rows.Count, $Max)
    $need = [System.Text.StringBuilder]::new(); $nb = 0
    for ($i = 0; $i -lt $n; $i++) { if (($Rows[$i].Where -ceq 'L') -or ($Rows[$i].Where -ceq 'B')) { [void]$need.Append($Rows[$i].Blob).Append("`n"); $nb++ } }
    $data = $null; $pos = 0
    if ($nb -gt 0) {
        $r = Invoke-WikiGitRaw @('cat-file', '--batch') $need.ToString()
        if ($r.ExitCode -ne 0) { Write-WikiGitErr $r; Exit-WikiInternal 'git cat-file failed (the reader''s tasks)' }
        $data = $r.Out
    }
    $out = [System.Collections.Generic.List[object]]::new()
    for ($i = 0; $i -lt $n; $i++) {
        $x = $Rows[$i]; $ls = [string[]]@()
        if (($x.Where -ceq 'L') -or ($x.Where -ceq 'B')) {
            $e = [Array]::IndexOf($data, [byte]10, $pos)
            if ($e -ge 0) { $m = [regex]::Match($script:WikiUtf8.GetString($data, $pos, $e - $pos), ' blob ([0-9]+)\z'); $pos = $e + 1; if ($m.Success) { $sz = [int]$m.Groups[1].Value; $ls = ConvertTo-WtLines (Get-WtSlice $data $pos $sz); $pos += $sz + 1 } }
        } elseif ($x.Where -cne 'R') { if ([IO.File]::Exists($x.File)) { $ls = Read-WtLines $x.File } }
        $sc = Get-WtScan $ls; $nr = 0; $nd = 0; $ns = 0
        foreach ($id in $sc.Ids) { $lt = $sc.Lt[$id]; foreach ($c in $sc.Cl[$id]) { if ($lt -ceq 'R') { if (-not $c.St) { $nr++ } } elseif ($lt -ceq 'D') { if ($c.St) { $ns++ } else { $nd++ } } } }
        $w = $x.Wt; if (-not $w) { $w = $x.File -creplace '\Arefs/(heads|remotes)/', '' }
        $q = ''; if (($x.Where -ceq 'L') -or ($x.Where -ceq 'B')) { $q = Get-WdgHeldBy $x.File }
        $out.Add([pscustomobject]@{ Held = $q; Key = $x.Key; Status = $x.Status; Where = $x.Where; Place = $w; Br = $x.Br; Fl = $x.Fl; R = $nr; D = $nd; S = $ns; CpS = $x.CpS; CpB = $x.CpB; CpN = $x.CpN; Title = $x.Title })
    }
    return @{ N = $out; More = ($Rows.Count - $n) }
}
function Test-WdgStale([string]$Dir, [string]$Stamp) {
    # _wdg_stale: '1', '' or '?' (git could not say)
    if (-not $script:WtmStampRe.IsMatch($Stamp)) { return '' }
    $t0 = [DateTime]::ParseExact($Stamp, "yyyy-MM-dd'T'HH:mm:ss'Z'", [Globalization.CultureInfo]::InvariantCulture, ([Globalization.DateTimeStyles]::AssumeUniversal -bor [Globalization.DateTimeStyles]::AdjustToUniversal))
    $lim = (Get-WtmEpoch $t0) + 60; $pre = $script:WikiTopRel + '/'
    $o = Get-WdgOut 'wdg-commits' ''
    if ($o -is [bool]) { return '?' }
    if ($null -ne $o) {
        $new = $false
        foreach ($l in (Get-WikiTextLines (ConvertTo-WdgText $o))) {
            if ($l.StartsWith([string][char]1, $script:WikiOrd)) { $v = 0L; [void][long]::TryParse($l.Substring(1), [ref]$v); $new = ($v -gt $lim); continue }
            if ($new -and ($l.Length -gt 0) -and -not $l.StartsWith($pre, $script:WikiOrd)) { return '1' }
        }
    }
    if (-not $Dir) { return '' }
    $o = Get-WdgOut 'wdg-status' ''
    if ($o -is [bool]) { return '?' }
    if ($null -eq $o) { return '' }
    $n = 0
    foreach ($e in $script:WikiUtf8.GetString($o).Split([char]0)) {
        if (($e.Length -lt 4) -or ($e[2] -ne ' ')) { continue }
        $x = $e.Substring(0, 2); $p = $e.Substring(3)
        if ($x.EndsWith('D', $script:WikiOrd) -or ($x -ceq 'D ') -or $p.StartsWith($pre, $script:WikiOrd)) { continue }
        $n++; if ($n -gt 300) { break }
        $f = $Dir + '/' + $p
        if ([IO.File]::Exists($f) -or [IO.Directory]::Exists($f)) { if ((Get-WtmEpoch ([IO.File]::GetLastWriteTimeUtc($f))) -gt $lim) { return '1' } }
    }
    return ''
}
function Get-WdgRules($Pg) {
    # rules(): the lines of a page's ground-rules section, $null when it has none
    $on = $false; $lv = 0; $t = [System.Collections.Generic.List[string]]::new()
    for ($i = 0; $i -lt $Pg.T.Length; $i++) {
        $x = $Pg.T[$i]
        if ((-not $Pg.F[$i]) -and ($x -cmatch '\A##?#? ')) {
            $n = $x.IndexOf([char]' ')
            if ($on) { if ($n -le $lv) { break } }
            elseif ($x -cmatch '\A###? Task Ground Rules') { $on = $true; $lv = $n; continue }
            else { continue }
        }
        if ($on) { $t.Add($x) }
    }
    if (-not $on) { return $null }
    return ,$t
}
function Get-WdgUnquoted([string]$Value) {
    # a frontmatter value without its outer blanks and one pair of quotes
    $v = $Value.Trim(' ', [char]9)
    foreach ($q in @('"', "'")) { if (($v.Length -ge 2) -and $v.StartsWith($q, $script:WikiOrd) -and $v.EndsWith($q, $script:WikiOrd)) { return $v.Substring(1, $v.Length - 2) } }
    return $v
}
function Get-WdgLegacy {
    # _wdg_legacy: Kind, Path and Lines of this branch's legacy ground rules (Kind '' when there are none), Plan
    # (another plan with such a section) and Summary (the branch's newest)
    $res = @{ Kind = ''; Path = ''; Lines = $null; Plan = ''; Summary = '' }
    if ((-not $script:WdgTaskBr) -or ($script:WikiHeadBaseHow -ceq 'unborn')) { return $res }
    $sr = $script:WikiSummariesRel; $srel = ''; $art = 'docs/second-brain/artifacts/plans'
    if ($sr.StartsWith($script:WikiRel + '/', $script:WikiOrd)) { if ($script:WikiTopRel) { $srel = $script:WikiTopRel + $sr.Substring($script:WikiRel.Length) } }
    elseif (-not (Test-WikiAbsolute $sr)) { $srel = $script:WikiPrefix + $sr }
    if ((-not [IO.Directory]::Exists($script:WikiSummariesDir)) -or (Test-WikiIsLink $script:WikiSummariesDir)) { $srel = '' }
    $pd = [IO.Path]::Combine($script:WikiRoot, $art); $prel = $script:WikiPrefix + $art
    if ((-not [IO.Directory]::Exists($pd)) -or (Test-WikiIsLink $pd)) { $prel = '' }
    $ps = [string[]]@(@($srel, $prel) | Where-Object { $_ } | ForEach-Object { $_ + '/' })
    if ($ps.Length -eq 0) { return $res }
    Start-WdgGit 'wdg-sum-added' $script:WikiTop (@('log', '--first-parent', '--no-merges', '--no-renames', '--diff-filter=A', '--name-only', '--format=', ($script:WikiHeadBase + '..HEAD'), '--') + $ps)
    Start-WdgGit 'wdg-sum-new' $script:WikiTop (@('ls-files', '-o', '--') + $ps)
    $names = @{ s = (New-WtmSet); p = (New-WtmSet) }
    foreach ($k in @('wdg-sum-added', 'wdg-sum-new')) {
        $what = 'git could not list the summaries and plans this branch added'; if ($k -ceq 'wdg-sum-new') { $what = 'git could not list this checkout''s untracked summaries and plans' }
        foreach ($l in (Get-WikiTextLines (ConvertTo-WdgText (Get-WdgOut $k $what)))) {
            foreach ($q in @(@('s', $srel), @('p', $prel))) {
                if ((-not $q[1]) -or -not $l.StartsWith($q[1] + '/', $script:WikiOrd)) { continue }
                $n = $l.Substring($q[1].Length + 1)
                if ($n.EndsWith('.md', $script:WikiOrd) -and ($n.IndexOf([char]'/') -lt 0)) { [void]$names[$q[0]].Add($n) }
            }
        }
    }
    $order = { param($set, [string]$dir) $a = [string[]]@($set); [Array]::Sort($a, [StringComparer]::Ordinal); [Array]::Reverse($a); $o = [System.Collections.Generic.List[string]]::new(); foreach ($n in $a) { if ($o.Count -ge 20) { break }; if (Test-WikiRegularFile ([IO.Path]::Combine($dir, $n))) { $o.Add($n) } }; return ,$o }
    $best = ''; $bestb = $false; $lines = $null; $new = ''; $newb = $false
    foreach ($n in (& $order $names['s'] $script:WikiSummariesDir)) {
        $raw = Read-WtLines ([IO.Path]::Combine($script:WikiSummariesDir, $n)); if ($raw.Length -eq 0) { continue }
        $b = ''; $era = $false; $tk = $false
        if ($raw[0] -ceq '---') { for ($k = 1; $k -lt $raw.Length; $k++) { if ($raw[$k] -ceq '---') { break }; if ((-not $tk) -and $raw[$k].StartsWith('task:', $script:WikiOrd)) { $tk = $true; $era = Test-WtKey (Get-WdgUnquoted $raw[$k].Substring(5)) }; if ((-not $b) -and $raw[$k].StartsWith('branch:', $script:WikiOrd)) { $b = $raw[$k].Substring(7).Trim(' ', [char]9); if (($b.Length -ge 2) -and (($b.StartsWith('"', $script:WikiOrd) -and $b.EndsWith('"', $script:WikiOrd)) -or ($b.StartsWith("'", $script:WikiOrd) -and $b.EndsWith("'", $script:WikiOrd)))) { $b = $b.Substring(1, $b.Length - 2) } } } }
        if ($b -and ($b -cne $script:WtBranch)) { continue }
        if ($b -and -not $newb) { $newb = $true; $new = $n } elseif (-not $new) { $new = $n }
        if ($era -or $bestb -or ((-not $b) -and $best)) { continue }
        $t = Get-WdgRules (Read-WdgPage $raw)
        if ($null -eq $t) { continue }
        $best = $n; $bestb = [bool]$b; $lines = $t
    }
    if ($new) { $res.Summary = $sr + '/' + $new }
    $show = { param([string]$kind, [string]$path, $t)
        if (($t.Count -eq 0) -or (($t.Count -eq 1) -and ((ConvertTo-WtLowerAscii $t[0]) -cmatch '\A[-* ]*(none|n/a|-)[ .]*\z'))) { return }
        $o = [System.Collections.Generic.List[string]]::new(); foreach ($x in $t) { $o.Add((Get-WdgGuard (ConvertTo-WtSan $x))) }
        $res.Kind = $kind; $res.Path = $path; $res.Lines = $o }
    if ($best) { & $show 'summary' ($sr + '/' + $best) $lines }
    foreach ($n in (& $order $names['p'] $pd)) {
        $t = Get-WdgRules (Read-WdgPage (Read-WtLines ([IO.Path]::Combine($pd, $n))))
        if ($null -eq $t) { continue }
        if (-not $best) { & $show 'plan' ($art + '/' + $n) $t } else { $res.Plan = $art + '/' + $n }
        break
    }
    return $res
}
function Get-WdgLegacyUnheld([string]$File) {
    # _wdg_legacy_unheld: $null when there is nothing to show. Whether a record holds the rules, and whether the
    # user declined them, is judged by the bash twin (digest --legacy), asked only when this branch has such a
    # section; without Git Bash, or when it fails, the rules are shown: unseen, they would be broken
    if (-not $script:WdgTaskBr) { return $null }
    $cp = $false; foreach ($s in (Read-WtLines $File)) { if ($s.StartsWith('## ', $script:WikiOrd)) { $cp = ($s -ceq '## Continue Point') } elseif ($cp -and ($s -ceq ('### ' + $script:WtBranch))) { return $null } }
    $any = $false
    foreach ($d in @($script:WikiSummariesDir, [IO.Path]::Combine($script:WikiRoot, 'docs/second-brain/artifacts/plans'))) {
        if ($any -or -not [IO.Directory]::Exists($d)) { continue }
        foreach ($f in [IO.Directory]::GetFiles($d, '*', [IO.SearchOption]::AllDirectories)) { try { if ((([IO.FileInfo]::new($f)).Length -gt 0) -and [IO.File]::ReadAllText($f).Contains('Task Ground Rules')) { $any = $true; break } } catch { continue } }
    }
    if (-not $any) { return $null }
    $lg = Get-WdgLegacy
    if ((-not $lg.Kind) -and -not $lg.Plan) { return $null }
    if (-not (Get-GitBash)) { if ($lg.Kind) { return $lg }; return $null }
    $f = ([IO.Path]::Combine((Get-WikiRT), 'leg.out')).Replace('\', '/')
    [Environment]::SetEnvironmentVariable('SUMELA_DIGEST_INT_OUT', $f)
    try { $rc = Invoke-WikiBash @('digest', '--legacy') } finally { [Environment]::SetEnvironmentVariable('SUMELA_DIGEST_INT_OUT', [NullString]::Value) }
    $ls = [string[]]@(); if ([IO.File]::Exists($f)) { $ls = Read-WikiLines $f }
    if (($rc -ne 0) -or ($ls.Length -lt 1) -or ($ls[$ls.Length - 1] -cne '--')) { if ($lg.Kind) { return $lg }; return $null }
    if ($ls.Length -lt 4) { return $null }
    if (-not $lg.Kind) { $lg.Plan = '' }
    $lg.Kind = $ls[0]; $lg.Path = $ls[1]; $lg.Lines = [System.Collections.Generic.List[string]]::new()
    for ($i = 2; $i -lt $ls.Length - 1; $i++) { $lg.Lines.Add($ls[$i]) }
    return $lg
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

function Get-WdgSummaryPath([string]$Root, [string]$Path) {
    # _wdg_summary: the path a "## Sessions" line gives, when it is a regular file in the summaries directory of
    # the worktree $Root, else '' [R1-21 review: B10]
    $sr = $script:WikiSummariesRel
    if ((-not $Root) -or -not ($Path.StartsWith($sr + '/', $script:WikiOrd) -and $Path.EndsWith('.md', $script:WikiOrd))) { return '' }
    $n = $Path.Substring($sr.Length + 1); if (($n.Length -lt 4) -or ($n.IndexOf([char]'/') -ge 0)) { return '' }
    $d = $sr; if (-not (Test-WikiAbsolute $sr)) { $d = $Root + '/' + $sr }
    if ((Test-WikiIsLink $d) -or -not (Test-WikiRegularFile ($d + '/' + $n))) { return '' }
    return $Path
}
function Get-WdgDirWord([string]$P, [int]$Plain, [int]$Quoted) {
    # dirword(): the worktree as a word that can be pasted, '' when it has none
    $h = Get-WdgHomePath $P
    if ($script:WdgPlainRe.IsMatch($h) -and ((Get-WdgLen $h) -le $Plain)) { return $h }
    $h = Get-WtPasteQ $P; if ((Get-WdgLen $h) -le $Quoted) { return $h }
    return ''
}
function Get-WdgOneView([string]$Key, [string]$Where, [string]$File, [string]$Blob) {
    # _wdg_one: that one copy, read as the read view reads one (D-b); no other copy is read
    $script:WtViewLocal = $true; $script:WtViewDiffN = 0; $script:WtViewDiffAt = @(); $script:WtViewSource = ''; $script:WtViewTier = 0
    if (($Where -ceq 'H') -or ($Where -ceq 'W')) {
        if (-not (Test-WikiRegularFile $File)) { Exit-WikiInternal ('the record ' + $Key + ' cannot be read') }
        $ls = Read-WtLines $File
    } else {
        $r = Invoke-WikiGitRaw @('cat-file', 'blob', $Blob) ''
        if ($r.ExitCode -ne 0) { Write-WikiGitErr $r; Exit-WikiInternal ('cannot read the record ' + $Key + ' (git''s message is above)') }
        $ls = ConvertTo-WtLines $r.Out
    }
    $c = [System.Collections.Generic.List[object]]::new()
    $c.Add([pscustomobject]@{ Kind = 'worktree'; Where = 'one'; Lines = [string[]]$ls; Upd = '-' })
    $v = Get-WtViewCore $c.ToArray() $Key '' $true $false 0
    foreach ($n in $v.Notes) { Write-WikiNotice $n[0] $n[1] }
    $script:WdgView = [string[]]$v.Lines
}

function Get-WdgWork([string]$Variant, [int]$Cap, $Own) {
    # _wdg_work and _WDG_AWK_WORK; $null when there is nothing to print (--if-record)
    $sd = $script:WdgSep; $md = $script:WdgMd
    $script:WdgMain = ''; $script:WdgThere = ''; $script:WdgView = [string[]]@(); $script:WdgLegacy = $null; $script:WdgConflict = $false
    $key = ''; $file = ''; $label = 'current'; $where = ''; $b = ''; $wd = ''; $flag = ''; $blob = ''; $note = ''; $noteN = 0; $tie = $false; $pnote = ''; $pnoteN = 0; $stamp = ''; $cb = ''; $cn = ''; $sm = ''; $stale = ''; $handoff = ''; $root = ''; $oldwork = $false
    if ($script:WdgTaskBr -or ($script:WdgOnBr -and (Test-WdgPick) -and ($script:WtHow -ceq '1'))) { if (Test-WdgPick) { $key = $script:WtKey; $file = $script:WtFile; $where = 'H'; $b = $script:WtBranch; $wd = $script:WikiTop } }
    elseif ($script:WdgHave) {
        $label = 'applies'
        if (($Own.Count -gt 0) -and ($Own[0].Where -cne 'R')) { $o = $Own[0]; $key = $o.Key; $file = $o.File; $where = $o.Where; $b = $o.Br; $wd = $o.Wt; $flag = $o.Fl; $blob = $o.Blob; $note = $o.Note; $noteN = $o.NoteN; $tie = $o.Tie; $pnote = $o.PNote; $pnoteN = $o.PNoteN }
    }
    else { $label = 'applies'; $flag = 'N'; if ($script:WdgGit -and (Test-WdgPick)) { $key = $script:WtKey; $file = $script:WtFile; $where = 'H' } }
    if ($key) {
        $script:WdgMain = $key; if ($where -cne 'H') { $script:WdgThere = ', where that copy is' }
        if ($label -ceq 'current') {
            Get-WtView $key $file $false ''
            if ($script:WtViewN -eq 0) { Exit-WikiInternal ('the record ' + $key + ' cannot be read') }
            $script:WdgView = [string[]]$script:WtViewLines
            $script:WdgLegacy = Get-WdgLegacyUnheld $file
        } else { Get-WdgOneView $key $where $file $blob }
        # the Continue Point line, and the newest "## Sessions" line's path
        $me = ''; if ($label -ceq 'current') { $me = $script:WtBranch }
        $cp = $false; $se = $false; $br = ''; $bs = ''; $bm = $false; $bt = ''; $smd = ''
        foreach ($s in $script:WdgView) {
            if ($s.StartsWith('## ', $script:WikiOrd)) { $cp = ($s -ceq '## Continue Point'); $se = ($s -ceq '## Sessions'); $br = ''; continue }
            if ($se -and ($s -cmatch ('\A- [0-9]{4}-[0-9]{2}-[0-9]{2} ' + [char]0x00B7 + ' ')) -and ([string]::CompareOrdinal($s.Substring(2, 10), $smd) -ge 0)) { $smd = $s.Substring(2, 10); $sm = $s.Substring($s.LastIndexOf($sd, $script:WikiOrd) + 3); continue }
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
        if ($label -ceq 'current') {
            if ($stamp) { $stale = Test-WdgStale $script:WikiTop $stamp }
            $o = Get-WdgOut 'wdg-status' ''
            if (($null -ne $o) -and -not ($o -is [bool])) { $rl = Get-WtRel $key; foreach ($e in $script:WikiUtf8.GetString($o).Split([char]0)) { if (($e -cmatch '\A(DD|AU|UD|UA|DU|AA|UU) ') -and ($e.Substring(3) -ceq $rl)) { $script:WdgConflict = $true } } }
            elseif ($o -is [bool]) { foreach ($e in (Read-WikiLines $file)) { if ($e.StartsWith('<<<<<<< ', $script:WikiOrd)) { $script:WdgConflict = $true } } }
        } elseif ($stamp -and ($flag -ceq 'A')) {
            $d = $wd; if (-not $d) { $d = $script:WikiTop }
            Start-WdgBranch $d ('refs/heads/' + $b) ([bool]$wd); $stale = Test-WdgStale $wd $stamp
        }
        if ($where -ceq 'H') { $root = $script:WikiRoot } elseif ($where -ceq 'W') { $root = $wd; if ($script:WikiPrefix) { $root += '/' + $script:WikiPrefix.TrimEnd('/') } }
        $sm = Get-WdgSummaryPath $root $sm
    }
    elseif (($Variant -ceq 'branch') -and $script:WdgIfRec -and ((-not $script:WdgTaskBr) -or ($script:WtHow -ceq 'none'))) { return $null }
    elseif ($script:WdgTaskBr -and ($script:WtHow -ceq 'none')) { $script:WdgLegacy = Get-WdgLegacy; $sm = $script:WdgLegacy.Summary; $root = $script:WikiRoot }
    elseif ($script:WdgGit -and -not $script:WdgTaskBr) {
        foreach ($d in @($script:WikiSummariesDir, [IO.Path]::Combine($script:WikiRoot, 'docs/second-brain/artifacts/plans'))) { if ((Get-WdgMdCount $d) -gt 0) { $oldwork = $true } }
    }
    if ($root) {
        $hd = $root + '/.sumela/.handoff'
        if ([IO.Directory]::Exists($hd) -and -not (Test-WikiIsLink ($root + '/.sumela')) -and -not (Test-WikiIsLink $hd)) {
            $best = $null; $fs = [IO.Directory]::GetFiles($hd, 'latest-*.md'); [Array]::Sort($fs, [StringComparer]::Ordinal)
            foreach ($f in $fs) { if (-not (Test-WikiRegularFile $f)) { continue }; $t = [IO.File]::GetLastWriteTimeUtc($f); if (($null -eq $best) -or ($t -gt $best)) { $best = $t; $handoff = '.sumela/.handoff/' + [IO.Path]::GetFileName($f) } }
        }
    }
    $others = [System.Collections.Generic.List[object]]::new()
    if (($Variant -ceq 'full') -or ($label -ceq 'applies') -or (-not $key)) { foreach ($x in @($Own)) { if (($null -ne $x) -and ($x.Key -cne $key)) { $others.Add($x) } } }
    $cnt = Get-WdgCounts $others 6
    $ntot = $others.Count

    $script:WdgO = [System.Collections.Generic.List[string]]::new(); $script:WdgUsed = 0; $script:WdgWCut = $false; $script:WdgRest = 0
    $rcap = [int](Get-WikiBudget 'wiki-record' 'rules-in-force')
    $meRaw = [string]$script:WtmMeRaw
    $add = { param([string]$s) $script:WdgO.Add($s); $script:WdgUsed += $script:WikiUtf8.GetByteCount($s) + 1 }
    $opt = { param([string]$s) if (-not $s) { return }; if ($script:WdgUsed + $script:WikiUtf8.GetByteCount($s) + 1 + $script:WdgRest -le $Cap) { & $add $s } else { $script:WdgWCut = $true } }
    $whole = { param([string]$o) if ($label -ceq 'current') { return 'task show --task ' + $key + ' ' + $o }; return 'in the record named above' }
    $cmark = { param([int]$n) $x = 'continues' + $script:WdgMd; if ($n -gt 0) { $x += '+' + (Get-WdgPlural $n 'rule') + ' in force'; if ($label -ceq 'current') { $x += ': ' } else { $x += ', ' } }; return $x + (& $whole '--rules') }
    $dmark = { param([int]$n) return '[cut: +' + (Get-WdgPlural $n 'decision') + ' in force' + $script:WdgMd + (& $whole '--decisions') + ']' }
    $omark = { param([int]$n) $x = ' more open tasks of yours'; if ($n -eq 1) { $x = ' more open task of yours' }; return '+' + $n + $x + $script:WdgMd + 'digest --wip' }
    $oths = { param([bool]$first)
        if ($ntot -eq 0) { return }
        $h = 'Other tasks of yours:'; if ($first) { $h = 'Open tasks of yours:' }
        $i = 0
        for (; $i -lt $cnt.N.Count; $i++) {
            $a = $cnt.N[$i]
            if ($a.Where -ceq 'R') { $l = $a.Key + $sd + 'pushed copy only (' + (Get-WdgEll (ConvertTo-WtSan $a.Place) 80) + '), unauthenticated' }
            else {
                $l = $a.Key + $sd + (Get-WdgEll (ConvertTo-WtSan $a.Status) 12) + $sd + (Get-WdgPlural $a.R 'rule') + $sd + (Get-WdgPlural $a.D 'decision') + $sd
                $q = ''; if ($a.Where -ceq 'W') { $q = Get-WdgDirWord $a.Place 120 240 }
                if ($a.Fl -ceq 'F') { $l += 'branch ' + (Get-WdgEll (ConvertTo-WtSan $a.Br) 50) + ' merged or gone: if finished, offer ' + (Get-WdgClosed $a.Key $a.Where $q $a.Held) }
                elseif ($a.Where -ceq 'W') { if (-not $q) { $q = 'its worktree (git worktree list)' }; if ($a.Fl -ceq 'A') { $l += 'digest --branch in ' + $q } else { $l += 'task show --task ' + $a.Key + ' in ' + $q } }
                else { $l += 'task show --task ' + $a.Key; if ($a.Where -cne 'H') { $q = Get-WtPasteQ $a.Place; if ($q -and ((Get-WdgLen $q) -le 120)) { $l += ' --copy ' + $q } else { $l += ' --copies' } } }
            }
            $r = 0; if ($ntot -gt $i + 1) { $r = (Get-WdgLen (& $omark ($ntot - $i - 1))) + 1 }
            $hl = 0; if ($i -eq 0) { $hl = $h.Length + 1 }
            if ($script:WdgUsed + $hl + (Get-WdgLen $l) + 1 + $r -gt $Cap) { break }
            if ($i -eq 0) { & $add $h }
            & $add $l
        }
        if ($ntot - $i -gt 0) { $script:WdgWCut = $true; $m = & $omark ($ntot - $i); if ($script:WdgUsed + (Get-WdgLen $m) + 1 -le $Cap) { & $add $m } }
    }
    $oo = 0; if ($ntot -gt 0) { $oo = (Get-WdgLen (& $omark $ntot)) + 1 }
    # legacy_() and legput() of _WDG_AWK_WORK
    $lg = $script:WdgLegacy; $lz = 0; $lq = ''; $lhead = ''; $lmark = ''; $lplan = ''
    if ($null -ne $lg) {
        if ($lg.Plan) { $lplan = 'The plan ' + (Get-WdgTail $lg.Plan 120) + ' has a "## Task Ground Rules" too: read it before the first edit' }
        if ($lg.Kind) {
            # by the branch, when its name is one that command takes; else by the file
            $lq = [string]$script:WtBranch
            if (($lq -cmatch '\A[A-Za-z0-9_@+][A-Za-z0-9._/@+-]*\z') -and ($lq.Length -le 160)) { $lq = '--branch ' + $lq }
            else { $x = '--summary '; if ($lg.Kind -ceq 'plan') { $x = '--plan ' }; $lq = Get-WtPasteQ $lg.Path; if ((-not $lq) -or ((Get-WdgLen $lq) -gt 200)) { $lq = '<that file>' }; $lq = $x + $lq }
            $x = 'newest session summary '; $y = 'summary'; if ($lg.Kind -ceq 'plan') { $x = 'plan '; $y = 'plan' }
            $lhead = 'Task Ground Rules of this branch, from its ' + $x + (Get-WdgTail $lg.Path 120) + ' (IN FORCE until a record holds them):'
            $lmark = 'continues' + $md + 'read that ' + $y + '''s Task Ground Rules'
            foreach ($x in $lg.Lines) { $lz += (Get-WdgLen $x) + 1 }
        }
    }
    $legput = { param([int]$rc)
        if ($rc -gt $rcap) { $rc = $rcap }
        if ($lz -le $rc) { foreach ($x in $lg.Lines) { & $add $x }; return }
        $ml = Get-WdgLen $lmark; $script:WdgWCut = $true; $z = 0; $i = 0
        for (; $i -lt $lg.Lines.Count; $i++) { if ($z + (Get-WdgLen $lg.Lines[$i]) + 1 + $ml + 1 -gt $rc) { break }; & $add $lg.Lines[$i]; $z += (Get-WdgLen $lg.Lines[$i]) + 1 }
        if ($i -eq 0) { & $add (Get-WdgEll $lg.Lines[0] ($rc - $ml - 2)) }
        & $add $lmark
    }
    if ((-not $key) -and ($null -ne $script:WdgLegacy) -and ($script:WdgLegacy.Kind -ceq 'summary') -and ($script:WdgLegacy.Path -ceq $sm)) { $sm = '' }   # named already, as the source of the rules
    $last = ''; if ($sm) { $last = 'Last summary: ' + (Get-WdgEll (ConvertTo-WtSan $sm) 120) }
    if ($handoff) { if ($last) { $last += '; newest handoff' } else { $last = 'Newest handoff' }; $last += ' (of any task): ' + (Get-WdgEll (ConvertTo-WtSan $handoff) 90) }
    if ($last -and ($where -ceq 'W')) { $last = 'In that worktree: ' + $last }
    & $add '# Your work'
    if (-not $key) {
        $co = Get-WdgEll (ConvertTo-WtSan $script:WtBranch) 60; $how = ''; if ($null -ne $script:WdgPicked) { $how = [string]$script:WtHow }
        $script:WdgRest = $oo
        if (-not $script:WdgGit) { & $add 'No task records: not a git work tree' }
        elseif (-not $script:WdgTaskBr) {
            if ($how.StartsWith('many', $script:WikiOrd)) { & $add 'Several untracked records of yours are in this checkout: ask the user which, then task show --task <key> (task list --mine)' }
            else {
                if (-not $meRaw) { & $add 'sumela.devKey is not set, so no task counts as yours (team key --detect, then team key --write <key>)' }
                else { & $add 'No task record of yours is open here (a new task: task new "<title>")' }
                if ($oldwork) { $x = ''; if ($meRaw) { $x = ' --mine' }; & $add ('Work begun before task records existed, if any is left: task list --legacy-pending' + $x) }
            }
        }
        elseif (($how -ceq 'many1') -or ($how -ceq 'many2')) { & $add ('Which task? ' + $script:WtHowN + ' open records fit the branch ' + $co + ': ask the user, then task show --task <key> (task list names them)') }
        elseif (($how -ceq 'both') -or ($how -ceq 'many1b')) {
            $s = $script:WtHowL1b; if ($how -ceq 'both') { $s += ', ' + $script:WtHowL2 }
            & $add ('Which task? Several of your records could be the one of ' + $co + ': ' + (Get-WdgEll (ConvertTo-WtSan $s) 240) + $md + 'ask the user, then task show --task <key>')
        }
        else {
            if ($script:WtHowDead.Count -gt 0) { $x = '<key>'; if ($script:WtHowDead.Count -eq 1) { $x = $script:WtHowDead.Key }; & $add ('The record of ' + $co + ' is closed: ' + (Get-WdgEll (ConvertTo-WtSan $script:WtHowDead.Text) 160) + $md + 'task show --task ' + $x + ' reads it') }
            elseif ($script:WdgLegacy.Kind) { $s = ''; if ($ntot -gt 0) { $s = ': task attach --task <key> brings one of yours here' }; & $add ('No task record for ' + $co + ' in this checkout' + $s) }      # the import is offered below; task new refuses [A-H1t]
            else { $s = ':'; if ($ntot -gt 0) { $s = ': task attach --task <key> brings one of yours here,' }; & $add ('No task record for ' + $co + ' in this checkout' + $s + ' task new "<title>" creates one') }
            if ($lg.Kind) {
                $imp = 'Offer the user: task import-legacy ' + $lq + ' puts them into a task record (it proposes first)'
                $script:WdgRest += (Get-WdgLen $imp) + 1
                & $add $lhead
                if ($lplan) { $script:WdgRest += (Get-WdgLen $lplan) + 1 }
                & $legput ($Cap - $script:WdgUsed - $script:WdgRest)
                $script:WdgRest = $oo; if ($lplan) { & $add $lplan }
                & $add $imp
            } elseif ($lplan) { & $add $lplan }
            & $opt $last
        }
        & $oths $true
        if ($script:WdgWCut) { [void]$script:WdgCut.Add('wip') }
        return ,$script:WdgO
    }
    # the record, as the read view gives it
    $fm = $false; $F2 = New-WtmMap; $lt = ''; $ln = 0; $inc = $false; $stray = 0
    $Ru = [System.Collections.Generic.List[string]]::new(); $Li = [System.Collections.Generic.List[string]]::new(); $De = [System.Collections.Generic.List[string]]::new()
    $ri = [System.Collections.Generic.List[string]]::new(); $di = [System.Collections.Generic.List[string]]::new(); $seen = New-WtmMap
    $ns = 0; $dot = [string][char]0x00B7
    $c7 = [DateTime]::UtcNow.AddDays(-7).ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
    foreach ($s in $script:WdgView) {
        $ln++
        if (($ln -eq 1) -and ($s -ceq '---')) { $fm = $true; continue }
        if ($fm) { if ($s -ceq '---') { $fm = $false; continue }; $k = Get-WtmFmKey $s; if (-not $F2.ContainsKey($k)) { $F2[$k] = Get-WtmFmv $s }; continue }
        if ($s.StartsWith('## ', $script:WikiOrd)) { $lt = Get-WtLetter $s; $inc = $false; continue }
        if ($lt -ceq 'R') {
            if ($inc) { if ($s.IndexOf('-->', $script:WikiOrd) -ge 0) { $inc = $false }; continue }
            if ($s -cmatch ('\A- R[0-9]+ ' + $dot + ' ')) { $id = Get-WtIdOf $s; $x = ConvertTo-WtSan $s; $y = Get-WtMark $x
                # marked(): away from the task's branch, where that command writes to this record and no other
                if (($label -cne 'current') -and ($y.Length -ne $x.Length)) { $z = ' on its branch'; if ($where -ceq 'H') { $z = ' --task ' + $key }
                    $c = '; then task confirm ' + $id + ']'      # a finished task has no branch to run it on
                    if (($where -cne 'H') -and ($flag -ceq 'F') -and $y.EndsWith($c, $script:WikiOrd)) { $y = $y.Substring(0, $y.Length - $c.Length) + ']' }
                    else { $y = $y.Substring(0, $y.Length - 1) + $z + ']' } }
                $Ru.Add($y); $ri.Add($id); if ($seen.ContainsKey($id)) { $seen[$id]++ } else { $seen[$id] = 1 }; continue }
            if ($s -cmatch ('\A- ~~R[0-9]+ ' + $dot + ' ')) { $m = [regex]::Match($s, '~~ ' + [char]0x2014 + ' lifted ([0-9]{4}-[0-9]{2}-[0-9]{2})'); if ($m.Success -and ([string]::CompareOrdinal($m.Groups[1].Value, $c7) -ge 0)) { $Li.Add((ConvertTo-WtSan $s)) }; continue }
            if (($s -cmatch '\A- ~~R[0-9]+([ ~]|\z)') -or $script:WdgBlankRe.IsMatch($s)) { continue }
            if ($s -cmatch '\A[ \t]*<!--') { if ($s.IndexOf('-->', $script:WikiOrd) -lt 0) { $inc = $true }; continue }
            $stray++
        } elseif ($lt -ceq 'D') {
            if ($s -cmatch ('\A- D[0-9]+ ' + $dot + ' ')) { $id = Get-WtIdOf $s; $De.Add((Get-WdgHeadline $s)); $di.Add($id); if ($seen.ContainsKey($id)) { $seen[$id]++ } else { $seen[$id] = 1 } } elseif ($s -cmatch '\A- ~~D[0-9]+') { $ns++ }
        }
    }
    for ($i = 0; $i -lt $Ru.Count; $i++) { if ($seen[$ri[$i]] -gt 1) { $Ru[$i] += ' [' + $ri[$i] + ' is in the record twice]' } }
    for ($i = 0; $i -lt $De.Count; $i++) { if ($seen[$di[$i]] -gt 1) { $De[$i] += ' [' + $di[$i] + ' is in the record twice]' } }
    $fv = { param([string]$k) if ($F2.ContainsKey($k)) { return [string]$F2[$k] }; return '' }
    $relRaw = Get-WtRel $key
    $rel = ConvertTo-WtSan $relRaw; if ((Get-WdgLen $rel) -gt 160) { if ($label -ceq 'current') { $rel = 'its record (task show --task ' + $key + ' names it)' } else { $rel = [string][char]0x2026 + '/_tasks/' + $key + '.md' } }
    # what must follow the label
    $nr = $Ru.Count; $nd = $De.Count; $nl = $Li.Count
    if ($nr -eq 0) { if ($stray -gt 0) { $rh = 'Task Ground Rules: none with an ID' } else { $rh = 'Task Ground Rules: none in force' } }
    elseif ($label -ceq 'current') { $rh = 'Task Ground Rules (IN FORCE):' } else { $rh = 'Task Ground Rules (they bind when you work on that task):' }
    $rs = ''; if ($stray -gt 0) { $rs = '+' + (Get-WdgPlural $stray 'line') + ' without an ID: read the record' }
    $z = 0; foreach ($x in $Ru) { $z += (Get-WdgLen $x) + 1 }
    $zr = [Math]::Min($z, $rcap)
    # the old rules of this branch that no record holds: their fixed lines, what they want, their floor
    $lfix = 0; $lw = 0; $lmin = 0; $limp = ''; $hasl = ($null -ne $lg) -and $lg.Kind
    if ($hasl) {
        if (($nr -eq 0) -and ($stray -eq 0)) { $rh = 'Task Ground Rules: none in force in this record' }
        $limp = 'Offer the user: task import-legacy ' + $lq + ' puts them into a record of their own, with --key ' + $key + ' into this one (it proposes first)'
        $lfix = (Get-WdgLen $lhead) + 1 + (Get-WdgLen $limp) + 1; if ($lplan) { $lfix += (Get-WdgLen $lplan) + 1 }
        $lw = [Math]::Min($lz, $rcap); $lmin = [Math]::Min((Get-WdgLen $lmark) + 123, $lw)
    }
    $owed = $oo; if ($nd -gt 0) { $owed += (Get-WdgLen (& $dmark $nd)) + 1 }
    $nh = ''
    if ($stamp) {
        $nh = 'Next ('; if (-not (($label -ceq 'current') -and ($cb -ceq $b))) { $nh += (Get-WdgEll (ConvertTo-WtSan $cb) 40) + $sd }
        $nh += $stamp.Substring(0, 16) + 'Z'; if ($stale -ceq '1') { $nh += $sd + 'stale: the branch changed after it' } elseif ($stale -ceq '?') { $nh += $sd + 'git could not say whether the branch changed after it' }
        $nh += '): '
    }
    $script:WdgRest = $rh.Length + 1 + $zr + $owed + $lfix + $lw; if ($rs) { $script:WdgRest += $rs.Length + 1 }; if ($stamp) { $script:WdgRest += (Get-WdgLen $nh) + 21 }
    if ($label -ceq 'current') {
        $ow = & $fv 'owner_key'; $x = 'Your current task ' + $key
        if ($meRaw -and ($ow -cne $meRaw)) { if ($ow) { $ow = Get-WdgEll (ConvertTo-WtSan $ow) 40 } else { $ow = 'none' }; $x += ' (owner ' + $ow + ', not you: do not continue it unless the user asks)' }
        & $add ($x + $md + 'read ' + $rel + ' before the first edit')
    } else {
        $lbl = { param([int]$n, [int]$f)
            if ($n -eq 1) {
                $br = 'no branch yet'; if ($b) { $br = 'branch ' + (Get-WdgEll (ConvertTo-WtSan $b) 60) }
                $w = 90; if ($f -eq 3) { $w = 40 }
                $wt = ''; if ($where -ceq 'W') { $wt = Get-WdgTail $wd $w }
                if ($flag -ceq 'F') {
                    $p = $br + ', merged or gone: if finished, offer to close it'
                    if ($where -ceq 'H') { $p += ':' } elseif ($where -ceq 'W') { $p += ' in its worktree:' }
                    else { $q = Get-WdgHeldBy $file; if ($q -ceq 'pull') { $p += ': git pull, then' } else { $p += ' on ' + $q + ':' } }
                    $p += ' task close ' + $key
                }
                elseif ($flag -ceq 'A') { $p = $br; if ($where -ceq 'W') { $p += ', worktree ' + $wt } elseif ($where -ceq 'L') { $p += ', no worktree' } }
                else { $p = $br; if ($flag -ceq 'P') { $p += ', pushed, not in this clone' }; if ($where -ceq 'W') { $p += '; its record is in ' + $wt } elseif ($where -ceq 'L') { $p += '; its record is on ' + (Get-WdgEll (ConvertTo-WtSan ($file -creplace '\Arefs/(heads|remotes)/', '')) 40) } }
                return 'Applies when you work on ' + $key + ' (' + $p + ')'
            }
            if ($where -ceq 'H') { return 'Then read ' + $rel + ' first' }
            if ($where -ceq 'W') {
                $p = ConvertTo-WtSan (Get-WdgHomePath $file); if (($f -eq 1) -and ((Get-WdgLen $p) -le 220)) { return 'Then read ' + $p + ' first' }
                if ($f -eq 3) { return 'Then read its record in that worktree first' }
                return 'Then read, in that worktree, ' + $rel + ' first'
            }
            $q = Get-WtPasteQ (($file -creplace '\Arefs/', '') + ':' + $relRaw)
            if (($f -lt 3) -and $q -and ((Get-WdgLen $q) -le 240)) { return 'Then read it first: git show ' + $q }
            return 'Then read its record on ' + (Get-WdgEll (ConvertTo-WtSan ($file -creplace '\Arefs/(heads|remotes)/', '')) 40) + ' first (task show --task ' + $key + ' --copies names it)'
        }
        $f = 1
        for (; $f -lt 3; $f++) { if ($script:WdgUsed + (Get-WdgLen (& $lbl 1 $f)) + (Get-WdgLen (& $lbl 2 $f)) + 2 + $script:WdgRest -le $Cap) { break } }
        & $add (& $lbl 1 $f); & $add (& $lbl 2 $f)
    }
    $tl = ''
    $lab = { param([string]$s) if ($s.StartsWith('worktree /', $script:WikiOrd)) { return 'worktree ' + (Get-WdgTail $s.Substring(9) 50) }; return (Get-WdgEll $s 60) }
    if ($label -ceq 'current') {
        $dn = [int]$script:WtViewDiffN
        if (-not $script:WtViewLocal) { $tl = 'source ' + (& $lab ([string]$script:WtViewSource)); if ($script:WtViewTier -eq 4) { $tl += ', an unmerged branch outside this branch''s line' } }
        if ($dn -gt 0) {
            $at = @($script:WtViewDiffAt); $on = & $lab ([string]$at[0]); if ($at.Count -gt 1) { $on += ' and ' + ($at.Count - 1) + ' more' }
            if ($tl) { $tl += '; ' }
            $tl += (Get-WdgPlural $dn 'difference') + ' on ' + $on + $md + 'task show --task ' + $key + ' --copies'
        }
    } elseif ($noteN -gt 0) {
        $tl = 'another one differs, on ' + (& $lab (ConvertTo-WtSan $note)); if ($noteN -gt 1) { $tl += ' and ' + ($noteN - 1) + ' more' }
        if (-not $tie) { $tl += $md + 'task show --task ' + $key + ' --copies' }      # on a full tie it would mark that other copy as the one that binds
    }
    if ($tl) { & $opt ('(copies: ' + $tl + ')') }
    if (($label -cne 'current') -and ($pnoteN -gt 0)) { $x = ''; if ($pnoteN -gt 1) { $x = ' and ' + ($pnoteN - 1) + ' more' }; & $opt ('(a copy at least as new is on ' + (& $lab (ConvertTo-WtSan $pnote)) + $x + ', pushed, unauthenticated)') }
    & $opt ('Title: ' + (Get-WdgEll (ConvertTo-WtSan (& $fv 'title')) 80) + $sd + (Get-WdgEll (ConvertTo-WtSan (& $fv 'status')) 20))
    & $add $rh; $script:WdgRest -= $rh.Length + 1 + $zr + $lw - $lmin
    if ($nr -gt 0) {
        $rc = $Cap - $script:WdgUsed - $script:WdgRest; if ($rc -gt $rcap) { $rc = $rcap }
        if ($z -le $rc) { foreach ($x in $Ru) { & $add $x } }
        else {
            $script:WdgWCut = $true; $z = 0; $i = 0
            for (; $i -lt $nr; $i++) { $m = & $cmark ($nr - $i - 1); if ($z + (Get-WdgLen $Ru[$i]) + 1 + (Get-WdgLen $m) + 1 -gt $rc) { break }; & $add $Ru[$i]; $z += (Get-WdgLen $Ru[$i]) + 1 }
            if ($i -eq 0) { $m = (& $cmark ($nr - 1)) + ' (' + $ri[0] + ' above is cut)'; & $add (Get-WdgEll $Ru[0] ($rc - (Get-WdgLen $m) - 2)) } else { $m = & $cmark ($nr - $i) }
            & $add $m
        }
    }
    if ($rs) { & $add $rs; $script:WdgRest -= $rs.Length + 1 }
    if ($hasl) {
        & $add $lhead; $x = (Get-WdgLen $lhead) + 1; $script:WdgRest -= $x + $lmin
        & $legput ($Cap - $script:WdgUsed - $script:WdgRest)
        if ($lplan) { & $add $lplan }
        & $add $limp; $script:WdgRest -= $lfix - $x
    }
    if ($stamp) {
        $script:WdgRest -= (Get-WdgLen $nh) + 21
        $left = $Cap - $script:WdgUsed - $script:WdgRest - (Get-WdgLen $nh) - 1; $w = 200; if ($left -lt 200) { $w = $left }
        if ($w -ge 20) { & $add ($nh + (Get-WdgEll (ConvertTo-WtSan $cn) $w)) } else { $script:WdgWCut = $true }
    }
    if ($nl -gt 0) {
        $h = 'Lifted in the last 7 days (no longer binding):'; $z = $h.Length + 1; $k3 = [Math]::Min($nl, 3)
        for ($i = 0; $i -lt $k3; $i++) { $Li[$i] = Get-WdgStruck $Li[$i] 140; $z += (Get-WdgLen $Li[$i]) + 1 }
        $m = ''; if ($nl -gt 3) { $m = '+' + ($nl - 3) + ' more' + $md + (& $whole '--rules'); $z += (Get-WdgLen $m) + 1 }
        if ($script:WdgUsed + $script:WdgRest + $z -le $Cap) { & $add $h; for ($i = 0; $i -lt $k3; $i++) { & $add $Li[$i] }; if ($m) { & $add $m } }
        else { & $opt ('+' + (Get-WdgPlural $nl 'rule') + ' lifted in the last 7 days' + $md + (& $whole '--rules')); $script:WdgWCut = $true }
    }
    $script:WdgRest = $oo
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
    } elseif ($ns -gt 0) { & $opt ('Decisions: none in force (+' + $ns + ' superseded)') }
    & $opt $last
    & $oths $false
    if ($script:WdgWCut) { [void]$script:WdgCut.Add('wip') }
    return ,$script:WdgO
}
# --- The integrity of merged records ----------------------------------------------------------------------------------------

$script:WdgIntMagic = 'sumela-wiki digest integrity' + [char]9 + '2'
function Read-WdgInt {
    # _wdg_int_load: WdgIt, WdgIf, WdgIw, WdgIs, WdgIr (the rows, split) and WdgIseed (the main worktree's file)
    $script:WdgIt = ''; $script:WdgIf = ''; $script:WdgIw = 0L; $script:WdgIs = ''; $script:WdgIr = [System.Collections.Generic.List[object]]::new(); $script:WdgIseed = $false
    if (-not (Test-WtmCacheDir)) { return }
    $own = [IO.Path]::Combine($script:WtmGitPath, 'digest-integrity.tsv')
    foreach ($f in @($own, (Get-WtmSeed 'digest-integrity.tsv'))) {
        if ($script:WdgIt -or (-not $f) -or -not (Test-WikiRegularFile $f)) { continue }
        try { $t = $script:WikiUtf8.GetString([IO.File]::ReadAllBytes($f)) } catch { continue }
        if ($t.EndsWith("`n", $script:WikiOrd)) { $t = $t.Substring(0, $t.Length - 1) }
        $ls = $t.Split([char]10); $m = $script:WdgIntMagic + $script:WikiTab + $script:WikiTopRel + $script:WikiTab
        if (-not $ls[0].StartsWith($m, $script:WikiOrd)) { continue }
        $h = $ls[0].Substring($m.Length).Split([char]9)
        if (($h.Length -ne 5) -or -not $script:WdgShaRe.IsMatch($h[0]) -or -not (($h[1] -ceq '-') -or $script:WdgDateRe.IsMatch($h[1])) -or -not ($h[2] -cmatch '\A[0-9]{1,12}\z') -or -not ($h[3] -cmatch '\A[-a-z0-9=:, ]+\z') -or -not ($h[4] -cmatch '\A[0-9]{1,9}\z') -or ([int]$h[4] -ne $ls.Length - 1)) { continue }
        $rows = [System.Collections.Generic.List[object]]::new(); $good = $true
        for ($i = 1; $i -lt $ls.Length; $i++) {
            $r = $ls[$i].Split([char]9)
            if (($r[0] -ceq 'C') -and ($r.Length -eq 2) -and $script:WdgShaRe.IsMatch($r[1])) { $rows.Add($r); continue }
            if (($r[0] -ceq 'T') -and ($r.Length -eq 3) -and $script:WdgShaRe.IsMatch($r[1]) -and ($r[2] -cmatch '\A[01]\z')) { $rows.Add($r); continue }
            if (($r[0] -ceq 'I') -and ($r.Length -eq 11) -and $script:WdgShaRe.IsMatch($r[1]) -and ($r[2] -cmatch '\A[0-9a-f]+\z') -and $r[1].StartsWith($r[2], $script:WikiOrd) -and (Test-WtKey $r[3]) -and ($r[4] -cmatch '\A(lost|strike|by|home|dup|twice)\z') -and ($r[5] -cmatch '\A[RDQN]\z') -and ($r[6] -cmatch '\A[RDQN][0-9]+( [RDQN][0-9]+)*\z') -and ($r[9] -cmatch '\A[01]\z') -and ($r[10] -cmatch '\A[01]\z')) { $rows.Add($r); continue }
            $good = $false; break
        }
        if (-not $good) { continue }
        $script:WdgIt = $h[0]; $script:WdgIf = $h[1]; $script:WdgIw = [long]$h[2]; $script:WdgIs = $h[3]; $script:WdgIr = $rows; $script:WdgIseed = ($f -cne $own)
    }
}
function Get-WdgIntFiles {
    # _wdg_int_files: the signature of the record files the losses of HEAD's history were judged over
    $keys = New-WtmSet; foreach ($r in $script:WdgIr) { if (($r[0] -ceq 'I') -and ($r[10] -ceq '1')) { [void]$keys.Add($r[3]) } }
    if ($keys.Count -eq 0) { return '-' }
    $fs = [System.Collections.Generic.List[string]]::new()
    $ad = [IO.Path]::Combine($script:WikiDir, 'archive/tasks')
    foreach ($k in $keys) {
        $f = [IO.Path]::Combine($script:WikiDir, '_tasks/' + $k + '.md'); if ([IO.File]::Exists($f)) { $fs.Add($f) }
        if ([IO.Directory]::Exists($ad)) { foreach ($x in [IO.Directory]::GetFiles($ad, $k + '-*.md')) { $fs.Add($x) } }
    }
    $o = [System.Collections.Generic.List[object]]::new(); $seen = New-WtmSet
    foreach ($f in $fs) {
        $n = [IO.Path]::GetFileNameWithoutExtension($f)
        if (-not ($n -cmatch '\A[a-z0-9-]+\z')) { continue }
        $sm = [string]([IO.FileInfo]::new($f)).Length + ':' + (Get-WtmEpoch ([IO.File]::GetLastWriteTimeUtc($f)))
        if ($seen.Add($n)) { $o.Add(@(($sm + ' ' + $f), ($n + '=' + $sm))) }
    }
    if ($o.Count -eq 0) { return '-' }
    $a = $o.ToArray(); [Array]::Sort($a, [Comparison[object]]{ param($x, $y) return (Compare-WtmCp $x[0] $y[0]) })
    return [string]::Join(',', @($a | ForEach-Object { $_[1] }))
}
function Start-WdgInt {
    $script:WdgInt = ''
    if ((-not $script:WikiTopRel) -or (-not $script:WdgHead)) { return }
    $sf = $script:WtmCommon + '/shallow'
    if ([IO.File]::Exists($sf) -and (([IO.FileInfo]::new($sf)).Length -gt 0)) { $script:WdgInt = 'shallow'; return }
    $script:WdgInt = 'yes'
    Read-WdgInt
    if ($script:WdgIt -ceq $script:WdgHead) { return }
    if ($script:WdgIt) { Start-WdgGit 'wdg-merges' $script:WikiTop @('rev-list', '--merges', '--end-of-options', ($script:WdgIt + '..' + $script:WdgHead)) }
    else {
        $script:WdgIf = [DateTime]::UtcNow.AddDays(-$script:WdgIntDays).ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
        Start-WdgGit 'wdg-merges' $script:WikiTop @('rev-list', '--merges', ('--since=' + $script:WdgIf + 'T00:00:00Z'), '--end-of-options', $script:WdgHead)
    }
}
function Update-WdgIntegrity {
    # _wdg_integrity: WdgLoss (the lines) and WdgRecords (the Health line's words). Whatever must be checked or
    # judged is done by the bash twin (digest --integrity); here only the cache is read, and moved on when no
    # merge since touched a record
    $script:WdgLoss = [System.Collections.Generic.List[string]]::new(); $script:WdgRecords = 'records: not checked'
    if ($script:WdgInt -ceq 'shallow') { $script:WdgRecords = 'records: not checked (shallow clone)'; return }
    if (-not $script:WdgInt) { return }
    $ask = $script:WdgIseed; $lossy = $false
    foreach ($r in $script:WdgIr) { if ($r[0] -ceq 'T') { $ask = $true } elseif ($r[0] -ceq 'I') { $lossy = $true } }
    if ($script:WdgIt -cne $script:WdgHead) {
        $h = Get-WdgHit 'wdg-merges'
        if ($h.ExitCode -ne 0) { $ask = $true }
        elseif (-not $ask) {
            $known = New-WtmSet; foreach ($r in $script:WdgIr) { [void]$known.Add($r[1]) }
            $new = [System.Text.StringBuilder]::new()
            foreach ($l in (Get-WikiTextLines (ConvertTo-WdgText $h.Bytes))) { if ($l -and -not $known.Contains($l)) { [void]$new.Append($l).Append("`n") } }
            if ($lossy) { $ask = $true }
            elseif ($new.Length -gt 0) {
                # lib/wiki-task-merge.sh: wiki_task_merges
                $g = Receive-WdgProcess (New-WdgProcess $script:WikiTop @('log', '--stdin', '--no-walk=unsorted', '--merges', '--full-history', '--format=%H', '--', ($script:WikiTopRel + '/_tasks/')) $new.ToString() $true)
                if (($g.ExitCode -ne 0) -or ($g.Bytes.Length -gt 0)) { $ask = $true }
            }
            if ((-not $ask) -and (Test-WtmCacheDir)) {
                $t = [System.Text.StringBuilder]::new()
                [void]$t.Append([string]::Join($script:WikiTab, @($script:WdgIntMagic, $script:WikiTopRel, $script:WdgHead, $script:WdgIf, [string]$script:WtmEpoch, '-', [string]$script:WdgIr.Count))).Append("`n")
                foreach ($r in $script:WdgIr) { [void]$t.Append([string]::Join($script:WikiTab, [string[]]$r)).Append("`n") }
                Write-WtmCacheFile ([IO.Path]::Combine($script:WtmGitPath, 'digest-integrity.tsv')) $t.ToString()
            }
        }
    } elseif ((-not $ask) -and $lossy) {
        $sig = Get-WdgIntFiles
        if ($sig -cne $script:WdgIs) { $ask = $true }
        elseif ($sig -cne '-') { foreach ($x in $sig.Split([char]',')) { $k = $x.LastIndexOf([char]':'); if (($k -ge 0) -and ([long]$x.Substring($k + 1) -ge $script:WdgIw - 1)) { $ask = $true } } }
    }
    if ($ask) {
        if (-not (Get-GitBash)) { $script:WdgRecords = 'records: not checked (no Git Bash)'; return }
        $f = ([IO.Path]::Combine((Get-WikiRT), 'int.out')).Replace('\', '/')
        [Environment]::SetEnvironmentVariable('SUMELA_DIGEST_INT_OUT', $f)
        try { $rc = Invoke-WikiBash @('digest', '--integrity') } finally { [Environment]::SetEnvironmentVariable('SUMELA_DIGEST_INT_OUT', [NullString]::Value) }
        $ls = [string[]]@(); if ([IO.File]::Exists($f)) { $ls = Read-WikiLines $f }
        if (($rc -ne 0) -or ($ls.Length -lt 2) -or ($ls[$ls.Length - 1] -cne '--')) { $script:WdgRecords = 'records: the check failed (task verify-merge --unrepaired)'; return }
        $script:WdgRecords = $ls[0]
        for ($i = 1; $i -lt $ls.Length - 1; $i++) { $script:WdgLoss.Add($ls[$i]) }
        return
    }
    # _wtm_findings, the findings not repaired
    $ord = [System.Collections.Generic.List[object]]::new(); $g = New-WtmMap
    foreach ($r in $script:WdgIr) {
        if (($r[0] -cne 'I') -or ($r[10] -cne '1') -or ($r[9] -ceq '1')) { continue }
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
    $first = ''; $td = [IO.Path]::Combine($script:WikiDir, '_tasks')
    if ([IO.Directory]::Exists($td)) { foreach ($f in [IO.Directory]::GetFiles($td, '*.md')) { $x = [IO.Path]::GetFileName($f); if (($x -cmatch '\A[0-9]') -and ((-not $first) -or ([string]::CompareOrdinal($x, $first) -lt 0))) { $first = $x } } }
    if ($first.Length -gt 10) { $first = $first.Substring(0, 10) }
    if ($script:WdgIf -and ($script:WdgIf -cne '-') -and $first -and ([string]::CompareOrdinal($first, $script:WdgIf) -lt 0)) { $script:WdgRecords += ' (merges since ' + $script:WdgIf + ')' }
}
# --- Section 9: health ----------------------------------------------------------------------------------------------------------

function Get-WdgMdCount([string]$Dir) {
    if (-not [IO.Directory]::Exists($Dir)) { return 0 }
    $n = 0
    foreach ($f in [IO.Directory]::GetFiles($Dir, '*.md')) { $x = [IO.Path]::GetFileName($f); if ($x.EndsWith('.md', $script:WikiOrd) -and -not $x.StartsWith('.', $script:WikiOrd) -and ((([IO.FileInfo]::new($f)).Length -gt 0) -or (Test-WikiRegularFile $f))) { $n++ } }
    return $n
}
function Get-WdgHealth {
    $last = $script:WdgLint; if (-not $last) { $last = 'never' }
    # the last run of lint over the whole wiki (lib/wiki-lint.sh: THE LAST RUN)
    $lint = 'lint not run'; $short = $lint
    if ($script:WdgGit -and (Test-WtmCacheDir)) {
        $f = [IO.Path]::Combine($script:WtmGitPath, 'lint-last.tsv')
        if (Test-WikiRegularFile $f) {
            $t = $script:WikiUtf8.GetString([IO.File]::ReadAllBytes($f)); if ($t.EndsWith("`n", $script:WikiOrd)) { $t = $t.Substring(0, $t.Length - 1) }; if ($t.EndsWith("`r", $script:WikiOrd)) { $t = $t.Substring(0, $t.Length - 1) }
            $a = $t.Split([char]9)
            if (($t.IndexOf([char]10) -lt 0) -and ($a.Length -eq 6) -and ($a[0] -ceq 'sumela-lint') -and ($a[1] -ceq '1') -and $script:WtmStampRe.IsMatch($a[2]) -and ($a[3] -cmatch '\A[0-9]+\z') -and ($a[5] -cmatch '\Alint: .')) {
                $d = ' ' + $a[2].Substring(0, 10); $n = $a[3].TrimStart('0'); if (-not $n) { $n = '0' }
                $lint = 'lint ' + (Get-WdgEll (ConvertTo-WtSan $a[5].Substring(6)) 80) + $d
                $short = 'lint ' + $n + ' finding'; if ($n -cne '1') { $short += 's' }; $short += $d
            }
        }
    }
    $pages = 0
    if ([IO.Directory]::Exists($script:WikiDir)) {
        foreach ($f in [IO.Directory]::GetFiles($script:WikiDir, '*.md')) { $x = [IO.Path]::GetFileName($f); if ($x.EndsWith('.md', $script:WikiOrd) -and -not $x.StartsWith('_', $script:WikiOrd) -and -not $x.StartsWith('.', $script:WikiOrd)) { $pages++ } }
        foreach ($d in [IO.Directory]::GetDirectories($script:WikiDir)) { $x = [IO.Path]::GetFileName($d); if ($x.StartsWith('_', $script:WikiOrd) -or $x.StartsWith('.', $script:WikiOrd) -or ($x -ceq 'archive') -or ($x -ceq 'session-summaries')) { continue }; $pages += Get-WdgMdCount $d }
    }
    $art = [IO.Path]::Combine($script:WikiRoot, 'docs/second-brain/artifacts')
    # what does not fit goes from the end: the counts, the log's lint entry, the codes of the lint summary
    $a = 'Health: ' + $script:WdgRecords; $x = '; ' + $lint
    if ((Get-WdgLen $a) + (Get-WdgLen $x) -gt 119) { $x = '; ' + $short }
    if ((Get-WdgLen $a) + (Get-WdgLen $x) -le 119) { $a += $x }
    $le = '; last lint entry ' + $last; if (($lint -ceq 'lint not run') -and ($last -ceq 'never')) { $le = '' }
    foreach ($x in @($le, ('; pages ' + $pages + ', specs ' + (Get-WdgMdCount ($art + '/specs')) + ', plans ' + (Get-WdgMdCount ($art + '/plans')) + ', summaries ' + (Get-WdgMdCount $script:WikiSummariesDir)))) { if ((Get-WdgLen $a) + (Get-WdgLen $x) -gt 119) { break }; $a += $x }
    return ,([string[]]@($a))
}

# --- Section 2: notices ------------------------------------------------------------------------------------------------------------

function Remove-WdgStaleRT {
    # _wdg_sweep: the temporary directories (Get-WikiRT's name) of runs killed outright, over a day old, never a link,
    # and only with Get-WikiRT's mark in it: a name alone (sumela-wiki.projects.old) proves nothing
    try {
        $old = [DateTime]::UtcNow.AddDays(-2)
        foreach ($d in [IO.Directory]::GetDirectories([IO.Path]::GetTempPath(), 'sumela-wiki.*')) {
            if (-not ([IO.Path]::GetFileName($d) -cmatch '\Asumela-wiki\.[a-z0-9]{8}\.[a-z0-9]{3}\z')) { continue }
            $i = [IO.DirectoryInfo]::new($d)
            if ((([int]$i.Attributes -band [int][IO.FileAttributes]::ReparsePoint) -ne 0) -or ($i.LastWriteTimeUtc -gt $old)) { continue }
            $m = $d + '/.sumela-wiki-run'; if (-not (Test-WikiRegularFile $m)) { continue }
            $l = @(Read-WikiLines $m); if (($l.Count -lt 1) -or -not [string]::Equals([string]$l[0], $script:WikiRTMark, $script:WikiOrd)) { continue }
            try { [IO.Directory]::Delete($d, $true) } catch { }
        }
    } catch { }
}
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
    # "#@ platform: windows" in a step: only Windows has it to do
    $win = [string]::Equals([string]$env:OS, 'Windows_NT', $script:WikiOrd)
    foreach ($f in [IO.Directory]::GetFiles($dir, '*.md')) {
        $bn = [IO.Path]::GetFileName($f); if (-not ($bn -cmatch '\A[0-9].*\.md\z') -or -not (Test-WikiRegularFile $f)) { continue }
        $any = $true
        $v = & $vk $bn.Substring(0, $bn.Length - 3); $inb = $false; $id = ''; $scope = ''; $until = ''; $plat = $false
        foreach ($l in (Read-WikiLines $f)) {
            if ($l -ceq '```sumela-step') { $inb = $true; $id = ''; $scope = ''; $until = ''; $plat = $false; continue }
            if (-not $inb) { continue }
            if ($l.StartsWith('```', $script:WikiOrd)) {
                if ($id -and ($scope -ceq 'developer') -and ($win -or -not $plat) -and ([string]::CompareOrdinal($v, $top) -le 0) -and -not ($until -and ([string]::CompareOrdinal((& $vk $until), $top) -le 0))) { $s = ''; if ($st.ContainsKey($id)) { $s = [string]$st[$id] }; if ((-not $s) -or ($s -ceq 'rolled-back')) { $n++ } }
                $inb = $false; continue
            }
            if ($l -ceq '#@ platform: windows') { $plat = $true }
            elseif ($l.StartsWith('id: ', $script:WikiOrd)) { $id = $l.Substring(4) } elseif ($l.StartsWith('scope: ', $script:WikiOrd)) { $scope = $l.Substring(7) } elseif ($l.StartsWith('until: ', $script:WikiOrd)) { $until = $l.Substring(7) }
        }
    }
    if (-not $any) { return }
    if ($n -gt 0) { & $Add 'steps' ($ver + ':' + (Get-WdgBand $n)) ('SumelaOS ' + $ver + ': ' + (Get-WdgPlural $n 'setup step') + ' for you' + $script:WdgMd + 'I can walk you through them (scripts/sumela-migrate.sh plan)') } else { & $Add 'steps' '0' '' }
}
function Get-WdgNotices {
    $md = $script:WdgMd; $notes = [System.Collections.Generic.List[object]]::new()
    $add = { param([string]$c, [string]$b, [string]$t) $notes.Add(@($c, $b, $t)) }
    $script:WdgShown = [System.Collections.Generic.List[string]]::new(); $script:WdgOld = [System.Collections.Generic.List[string]]::new(); $script:WdgDrop = $false
    if ($script:WdgGit) { Initialize-WtmStateDir } else { $script:WikiStateDir = '-' }
    # the losses, those of the task shown first; then the record shown, in conflict or with an ID twice, once
    $mk = 'record ' + $script:WdgMain + ' '
    if ($script:WdgMain) { foreach ($l in $script:WdgLoss) { if ($l.StartsWith($mk, $script:WikiOrd)) { & $add 'loss' '!' $l } } }
    foreach ($l in $script:WdgLoss) { if (-not ($script:WdgMain -and $l.StartsWith($mk, $script:WikiOrd))) { & $add 'loss' '!' $l } }
    if ($script:WdgMain) {
        $dup = $false; foreach ($x in $script:WdgNotes) { if ($x[0] -ceq 'task-dup') { $dup = $true } }
        if ($script:WdgConflict) { & $add 'dup' '!' ('record ' + $script:WdgMain + ' is in conflict, a merge is not finished: before anything else, task merge --resolve --task ' + $script:WdgMain) }
        elseif ($dup) { & $add 'dup' '!' ('record ' + $script:WdgMain + ' holds an ID twice' + $md + 'task merge --repair ' + $script:WdgMain + $script:WdgThere) }
    }
    if ($script:WdgW01 -gt 0) { $k = 3000; while ($script:WdgW01 -gt $k * 2) { $k *= 2 }; & $add 'w01' ([string]$k) ('active-project-context.md is ' + $script:WdgW01 + ' B, over its 3,000 B budget (W01): revise it in place') } else { & $add 'w01' '0' '' }
    Get-WdgSteps $add
    if ($script:WdgMain) {
        $on = $false; $n = 0; $o = ''
        $re = [Regex]::new('\A- [0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z ' + [char]0x00B7 + ' renumbered ' + [char]0x00B7 + ' ([RDQN][0-9]+' + [char]0x2192 + '[RDQN][0-9]+)\z')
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
    if ([IO.Directory]::Exists($qd)) { foreach ($f in [IO.Directory]::GetFiles($qd, 'IMP-*.md')) { if ((([IO.FileInfo]::new($f)).Length -gt 0) -and [regex]::IsMatch($script:WikiUtf8.GetString([IO.File]::ReadAllBytes($f)), '(?m)^status: pending')) { $n++ } } }
    & $add 'evolve' (Get-WdgBand $n) ((Get-WdgPlural $n 'self-improvement signal') + ' pending' + $md + 'review with /evolve')
    $n = 0; $rd = [IO.Path]::Combine($script:WikiRoot, 'docs/second-brain/raw_sources')
    if ([IO.Directory]::Exists($rd)) {
        foreach ($f in [IO.Directory]::GetFiles($rd)) {
            $x = [IO.Path]::GetFileName($f); if ($x.StartsWith('.', $script:WikiOrd) -or ($x -ceq 'README.md')) { continue }
            if ((([IO.FileInfo]::new($f)).Length -eq 0) -and -not (Test-WikiRegularFile $f)) { continue }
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
    }
    $seen = New-WtmSet; $old = [System.Collections.Generic.List[object]]::new()
    if ([string]$script:WikiStateDir -cne '-') {
        $f = [IO.Path]::Combine($script:WikiStateDir, 'digest-notices')
        if (Test-WikiRegularFile $f) { foreach ($l in (Read-WikiLines $f)) { $a = $l.Split([char]9); if ($a.Length -ne 3) { continue }; [void]$seen.Add($a[0] + [char]28 + $a[1]); $old.Add(@($a[0], $l)) } }
    }
    $zero = New-WtmSet; $LO = [System.Collections.Generic.List[string]]::new(); $X2 = [System.Collections.Generic.List[object]]::new()
    foreach ($a in $notes) {
        if ($a[1] -ceq '0') { [void]$zero.Add($a[0]); continue }
        if (($a[1] -cne '!') -and $seen.Contains($a[0] + [char]28 + $a[1])) { continue }
        if ($a[0] -ceq 'loss') { $LO.Add('- ' + (Get-WdgEll (ConvertTo-WtSan $a[2]) 200)); continue }
        $X2.Add(@($a[0], $a[1], ('- ' + (Get-WdgEll (ConvertTo-WtSan $a[2]) 170))))
    }
    $out = [System.Collections.Generic.List[string]]::new(); $script:WdgNU = 10; $cap = 380; $tail = 34; $lines = 0; $cut = $false
    $put = { param([string]$s) $out.Add($s); $script:WdgNU += (Get-WdgLen $s) + 1 }
    $fix = '  repair: task merge --repair <key>'; $nl = $LO.Count
    if ($nl -gt 0) {
        $more = ' more losses' + $md + 'all of them: task verify-merge --unrepaired'; $ml = Get-WdgLen $more
        $z = $fix.Length + 1; foreach ($x in $LO) { $z += (Get-WdgLen $x) + 1 }
        if (($z -le $cap - $script:WdgNU - $tail) -and ($nl -le 6)) { foreach ($x in $LO) { & $put $x } }
        else {
            $i = 0
            for (; ($i -lt $nl) -and ($i -lt 5); $i++) { if ($script:WdgNU + (Get-WdgLen $LO[$i]) + 1 + $fix.Length + 1 + $ml + 10 + $tail -gt $cap) { break }; & $put $LO[$i] }
            & $put ('+' + ($nl - $i) + $more); $cut = $true
        }
        $lines = $out.Count; & $put $fix
    }
    $n = $X2.Count; $i = 0
    for (; $i -lt $n; $i++) {
        $r = 0; if ($i -lt $n - 1) { $r = $tail }
        if (($lines -ge 6) -or ($script:WdgNU + (Get-WdgLen $X2[$i][2]) + 1 + $r -gt $cap)) { break }
        & $put $X2[$i][2]; $lines++
        if ($X2[$i][1] -cne '!') { $script:WdgShown.Add($X2[$i][0] + $script:WikiTab + $X2[$i][1] + $script:WikiTab + $script:WtNow) }
    }
    if ($i -lt $n) { & $put ('+' + ($n - $i) + ' more, in the next sessions'); $cut = $true }
    if ($cut) { [void]$script:WdgCut.Add('notices') }
    foreach ($o in $old) { if ($zero.Contains($o[0])) { $script:WdgDrop = $true } else { $script:WdgOld.Add($o[1]) } }
    if ($out.Count -gt 0) { $out.Insert(0, '# Notices') }
    return ,$out
}
function Save-WdgNotices {
    if ((-not $script:WikiStateDir) -or ([string]$script:WikiStateDir -ceq '-') -or (($script:WdgShown.Count -eq 0) -and -not $script:WdgDrop)) { return }
    $f = [IO.Path]::Combine($script:WikiStateDir, 'digest-notices')
    $t = [System.Text.StringBuilder]::new()
    foreach ($l in $script:WdgOld) { [void]$t.Append($l).Append("`n") }; foreach ($l in $script:WdgShown) { [void]$t.Append($l).Append("`n") }
    if (Write-WikiLf $f $t.ToString()) { try { Set-WikiUnixMode $f 384 } catch { } }
}

# --- Assembly ------------------------------------------------------------------------------------------------------------------------------

function Get-WdgPageText([int]$Total, $Parts) {
    # _wdg_assemble: the whole text, the last line included
    $sb = [System.Text.StringBuilder]::new(); $cut = 0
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
    $c = Get-WdgCounts $Own 40; $out = [System.Collections.Generic.List[string]]::new()
    $out.Add('# Your open tasks (newest first)'); $used = 34; $n = $c.N.Count
    if ($n -eq 0) { if (-not $script:WtmMeRaw) { $out.Add('sumela.devKey is not set, so no task counts as yours (team key --detect)') } else { $out.Add('none (task new "<title>" creates one)') } }
    $i = 0
    for (; $i -lt $n; $i++) {
        $a = $c.N[$i]
        if ($a.Where -ceq 'R') { $l = $a.Key + $sd + 'pushed copy only (' + (Get-WdgEll (ConvertTo-WtSan $a.Place) 80) + '), unauthenticated' }
        else {
            $l = $a.Key + $sd + (Get-WdgEll (ConvertTo-WtSan $a.Status) 12) + $sd + (Get-WdgEll (ConvertTo-WtSan $a.Title) 80) + "`n  " + (Get-WdgPlural $a.R 'rule') + $sd + (Get-WdgPlural $a.D 'decision')
            if ($a.S -gt 0) { $l += ' (+' + $a.S + ' superseded)' }
            $l += $sd
            if ($a.Where -ceq 'H') { $l += 'in this checkout' }
            elseif ($a.Where -ceq 'W') { $q = Get-WdgDirWord $a.Place 200 220; if (-not $q) { $q = 'its worktree (git worktree list)' }; if ($a.Fl -ceq 'A') { $l += 'digest --branch in ' + $q } else { $l += 'task show --task ' + $a.Key + ' in ' + $q } }
            else { $l += 'on ' + (Get-WdgEll (ConvertTo-WtSan $a.Place) 80) + ', no worktree'; $q = Get-WtPasteQ $a.Place; $l += ': task show --task ' + $a.Key; if ($q -and ((Get-WdgLen $q) -le 120)) { $l += ' --copy ' + $q } else { $l += ' --copies' } }
            if ($a.Fl -ceq 'F') { $q = ''; if ($a.Where -ceq 'W') { $q = Get-WdgDirWord $a.Place 200 220 }; $l += "`n  branch " + (Get-WdgEll (ConvertTo-WtSan $a.Br) 60) + ' merged or gone: if finished, offer ' + (Get-WdgClosed $a.Key $a.Where $q $a.Held) }
            if ($a.CpS -and ($a.CpS -cne '-')) { $l += "`n  next (" + (Get-WdgEll (ConvertTo-WtSan $a.CpB) 40) + $sd + $a.CpS.Substring(0, 16) + 'Z): ' + (Get-WdgEll (ConvertTo-WtSan $a.CpN) 120) }
        }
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
    $tw = Get-WtPasteQ $t; if ((-not $tw) -or ((Get-WdgLen $tw) -gt 1000)) { $tw = Get-WtmCx $t 1000 }
    return ,([string[]]@(
        '# Fallback for a digest without its end line (contract STEP 2); tell the user once'
        ('tool: ' + $tw)
        '1. The line for your shell tool (never bash from PowerShell: it may be WSL):'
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
        if (($a -ceq '--branch') -or ($a -ceq '--wip') -or ($a -ceq '--team') -or ($a -ceq '--fallback') -or ($a -ceq '--integrity') -or ($a -ceq '--legacy')) { if ($mode -cne 'full') { Exit-WikiUsage $script:WdgUsage }; $mode = $a.Substring(2) }
        elseif ($a -ceq '--if-record') { if ($script:WdgIfRec) { Exit-WikiUsage $script:WdgUsage }; $script:WdgIfRec = $true }
        else { Exit-WikiUsage ('digest: unknown argument ''' + (ConvertTo-WikiSafe $a) + ''' (' + $script:WdgUsage + ')') }
    }
    if ($script:WdgIfRec -and ($mode -cne 'branch')) { Exit-WikiUsage $script:WdgUsage }
    if (($mode -ceq 'integrity') -or ($mode -ceq 'legacy')) { return (Invoke-WikiBash @('digest', ('--' + $mode))) }
    $script:WdgCwd = $ExecutionContext.SessionState.Path.CurrentFileSystemLocation.ProviderPath
    $script:WdgCore = ($null -ne ([Diagnostics.ProcessStartInfo].GetProperty('ArgumentList')))
    $script:WdgW01 = 0
    if ($mode -ceq 'fallback') { Write-WikiOut (Get-WdgPageText 4000 @(, @('fallback', (Get-WdgFallback)))); return 0 }
    Import-WikiBudgets
    Initialize-WdgInputs
    if (($mode -ceq 'branch') -and $script:WdgIfRec -and (-not $script:WdgTaskBr) -and -not ($script:WdgOnBr -and (Test-WdgPick) -and ($script:WtHow -ceq '1'))) { return 0 }
    if ($script:WdgGit) {
        Start-WdgRefs
        if (($mode -cne 'wip') -and ($mode -cne 'team') -and ($script:WdgTaskBr -or -not $script:WikiFirstBase)) { Start-WdgPick }
        if (($mode -cne 'wip') -and ($mode -cne 'team') -and $script:WdgHead -and ($script:WdgTaskBr -or $script:WdgOnBr)) {
            Start-WdgBranch $script:WikiTop 'HEAD' $true
            # the team view's path overlap
            if (($mode -ceq 'full') -and $script:WdgTaskBr) { $x = [string[]]@('diff', '--name-only', '--no-renames', ($script:WikiHeadBase + '...HEAD')); Start-WdgGit ([string]::Join(' ', $x)) $script:WikiTop $x }
        }
        if ($mode -ceq 'full') {
            Start-WdgPages
            if ($script:WdgHave) { Start-WdgGit 'wdg-landed' $script:WikiTop @('log', '--first-parent', '--merges', '-n', '3', '--format=%ct%x09%s', $script:WikiHeadBase, '--') }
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
        $script:WtmOwnOut = [System.Collections.Generic.List[object]]::new()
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
            Initialize-WtmPaths; Set-WtmFetchTime
        }
    } else { $script:WtmFetch = 'no git'; $script:WdgInt = '' }
    $head = Get-WdgHeader
    $work = Get-WdgWork 'full' 2900 $own
    Update-WdgIntegrity
    $health = Get-WdgHealth; $notes = Get-WdgNotices
    $page = Get-WdgPageText ([int](Get-WikiBudget 'wiki-output' 'digest')) @(@('header', $head), @('notices', $notes), @('wip', $work), @('current', $cur), @('catalog', $cat), @('team', $team), @('landed', $land), @('log', $lg), @('health', $health))
    Write-WikiOut $page
    if (New-WikiStateDir) { [void](Write-WikiLf ([IO.Path]::Combine($script:WikiState, 'digest.md')) $page) }
    Save-WdgNotices
    Remove-WdgStaleRT
    return 0
}
