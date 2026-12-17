# lib/wiki-task.ps1 - sumela-wiki.ps1 task (R1-19), twin of lib/wiki-task.sh, which documents the
# record format, "which record", every command, the outputs and the exit codes. Dot-sourced by the
# dispatcher.
#   - show and list are full twins: the same stdout, stderr and exit code, byte for byte (the
#     record path is printed as git spells the work tree, so it is the same string in both).
#   - Every other command, list --legacy-pending, and any malformed show or list invocation (a
#     usage error) runs sumela-wiki.sh through Git Bash (Invoke-WikiBash; never bash from PATH on
#     Windows) [RU-I9]: the writes, their locks and their messages exist once, in bash.
# Strings compare ordinally; output goes through Write-WikiOut/Write-WikiBytes, LF only. Keep
# this file ASCII-only: Windows PowerShell 5.1 reads a script without a BOM as ANSI; the record
# format's U+00B7, U+2014 and U+2192 are built from char codes.

. ([IO.Path]::Combine($script:WikiToolDir, 'lib/wiki-bases.ps1'))

$script:WtDot = [string][char]0x00B7
$script:WtDash = [string][char]0x2014
$script:WtCut = [string][char]0x2014     # the cut marker's dash (Get-WikiCapSection builds its own)
$script:WtKeyRe = '\A[0-9]{4}-[0-9]{2}-[0-9]{2}-[a-z0-9][a-z0-9-]*\z'

function Test-WtKey([string]$Key) {
    return (($Key -cmatch $script:WtKeyRe) -and ($Key.Length -le 60))
}

function Get-WtRel([string]$Key) {
    # _wt_rel: the record's path from the top of the work tree (from the install when the wiki is elsewhere)
    if ($script:WikiTopRel) { return ($script:WikiTopRel + '/_tasks/' + $Key + '.md') }
    return ($script:WikiRel + '/_tasks/' + $Key + '.md')
}

function Get-WtStamp([string]$d) {
    if ($d.Length -eq 10) { return ($d + 'T00:00:00Z') }
    return $d
}

# _WT_AWK_FIELDS: the fields of one record's lines (as Read-WikiLines gives them). updated is derived.
$script:WtEntryRe = New-Object Regex ('\A- (~~)?[RDQN][0-9]+ \u00B7 [0-9]{4}-[0-9]{2}-[0-9]{2}')
$script:WtEntryHeadRe = New-Object Regex ('\A- (~~)?[RDQN][0-9]+ \u00B7 ')
$script:WtStrikeRe = New-Object Regex ('~~ \u2014 (lifted|resolved|pruned) [0-9]{4}-[0-9]{2}-[0-9]{2}')
$script:WtSupRe = New-Object Regex ('~~ \u2014 superseded by D[0-9]+ \(([0-9]{4}-[0-9]{2}-[0-9]{2})\)')
$script:WtStampRe = New-Object Regex ('\A- [0-9]{4}-[0-9]{2}-[0-9]{2}T')

function Get-WtFields([string[]]$Lines, [string]$Cur) {
    $up = ''; $stv = ''; $own = ''; $ti = ''; $key = ''; $br = ''; $hasb = 0; $nb = 0; $ln = 0; $fm = $false; $sec = ''
    foreach ($s in $Lines) {
        $ln++
        if (($ln -eq 1) -and ($s -ceq '---')) { $fm = $true; continue }
        if ($fm) {
            if ($s -ceq '---') { $fm = $false; continue }
            $i = $s.IndexOf(':')
            if ($i -ge 0) { $k = $s.Substring(0, $i); $v = $s.Substring($i + 1).TrimStart(' ', [char]9) } else { $k = $s; $v = '' }
            $v = $v.TrimEnd(' ', [char]9)
            if ($k -ceq 'status') { $stv = $v } elseif ($k -ceq 'owner_key') { $own = $v } elseif ($k -ceq 'title') { $ti = $v }
            elseif ($k -ceq 'task') { $key = $v } elseif ($k -ceq 'created') { $d = Get-WtStamp $v; if ([string]::CompareOrdinal($d, $up) -gt 0) { $up = $d } }
            continue
        }
        if ($s.StartsWith('## ', $script:WikiOrd)) { $sec = $s; continue }
        if (($sec -ceq '## Continue Point') -and $s.StartsWith('### ', $script:WikiOrd)) {
            $b = $s.Substring(4); $nb++
            if ($nb -gt 1) { $br += ',' }
            $br += $b
            if ($b -ceq $Cur) { $hasb = 1 }
            continue
        }
        if ((($sec -ceq '## Continue Point') -or ($sec -ceq '## Close-out')) -and $script:WtStampRe.IsMatch($s)) {
            $d = $s.Substring(2, [Math]::Min(20, $s.Length - 2))
            $d = Get-WtStamp $d
            if ([string]::CompareOrdinal($d, $up) -gt 0) { $up = $d }
            continue
        }
        if ($script:WtEntryRe.IsMatch($s)) {
            $rest = $script:WtEntryHeadRe.Replace($s, '', 1)
            $d = Get-WtStamp ($rest.Substring(0, [Math]::Min(10, $rest.Length)))
            if ([string]::CompareOrdinal($d, $up) -gt 0) { $up = $d }
            $m = $script:WtStrikeRe.Match($s)
            if ($m.Success) { $d = Get-WtStamp ($m.Value.Substring($m.Value.Length - 10)); if ([string]::CompareOrdinal($d, $up) -gt 0) { $up = $d } }
            $m = $script:WtSupRe.Match($s)
            if ($m.Success) { $d = Get-WtStamp $m.Groups[1].Value; if ([string]::CompareOrdinal($d, $up) -gt 0) { $up = $d } }
        }
    }
    $ti = $ti.Replace([string][char]9, ' '); $br = $br.Replace([string][char]9, ' ')
    return [pscustomobject]@{ Key = (Get-WtDash $key); Status = (Get-WtDash $stv); Owner = (Get-WtDash $own); Branches = (Get-WtDash $br); Updated = (Get-WtDash $up); HasB = $hasb; NB = $nb; Title = $ti }
}
function Get-WtDash([string]$x) { if ($x.Length -eq 0) { return '-' }; return $x }

function ConvertTo-WtLines([byte[]]$Data) {
    # The lines awk reads after strip_cr's rules: a leading BOM (and a first line holding only it)
    # dropped, split at LF, a trailing CR dropped, a last line without LF kept; NUL as U+0001.
    $o = Get-WikiBodyStart $Data
    $t = $script:WikiUtf8.GetString($Data, $o, $Data.Length - $o).Replace([string][char]0, [string][char]1)
    if ($t.Length -eq 0) { return ,([string[]]@()) }
    $parts = $t.Split([char]10)
    $n = $parts.Length
    if ($t.EndsWith([string][char]10, $script:WikiOrd)) { $n-- }
    $out = New-Object string[] $n
    for ($i = 0; $i -lt $n; $i++) {
        $l = $parts[$i]
        if ($l.EndsWith([string][char]13, $script:WikiOrd)) { $l = $l.Substring(0, $l.Length - 1) }
        $out[$i] = $l
    }
    return ,$out
}
function Read-WtLines([string]$Path) { return ,(ConvertTo-WtLines ([IO.File]::ReadAllBytes($Path))) }
function Get-WtSlice([byte[]]$Data, [int]$Start, [int]$Count) {
    $b = New-Object byte[] $Count
    [Array]::Copy($Data, $Start, $b, 0, $Count)
    return ,$b
}

# The fields of a copy, by its bytes: most worktree copies are byte-identical (the scale fixture:
# 14 worktrees of 500 records), so each distinct text is parsed once.
$script:WtFieldCache = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal)
function Get-WtBytesFields([byte[]]$Data) {
    $k = [Convert]::ToBase64String($Data)
    $v = $null
    if ($script:WtFieldCache.TryGetValue($k, [ref]$v)) { return $v }
    $v = Get-WtFields (ConvertTo-WtLines $Data) ''
    $script:WtFieldCache[$k] = $v
    return $v
}

# --- Which record (as _wt_resolve) ---------------------------------------------------------------

function Initialize-WtBranch {
    if (-not (Find-WikiHeadBase)) { Exit-WikiInternal 'cannot read HEAD and the bases (git''s message is above)' }
    $script:WtBranch = ''
    if ($script:WikiHeadRef.StartsWith('refs/heads/', $script:WikiOrd)) { $script:WtBranch = $script:WikiHeadRef.Substring(11) }
    $script:WtTaskBr = ([bool]$script:WikiHeadRef) -and (-not $script:WikiHeadOnBase) -and ([bool]$script:WikiFirstBase)
}

function Get-WtMe {
    $r = Invoke-WikiTopGit @('config', '--local', '--get', 'sumela.devKey')
    if ($r.ExitCode -gt 1) { Write-WikiGitErr $r; Exit-WikiInternal ('git config failed (exit ' + $r.ExitCode + ') reading sumela.devKey') }
    if ($r.ExitCode -ne 0) { return '' }
    return [string]$r.Out
}

function Get-WtHereRows([string]$Cur) {
    # _wt_scan_here: one row per record file in this checkout's _tasks/ (Label: tracked|untracked:<key>)
    $rows = New-Object System.Collections.Generic.List[object]
    $dir = [IO.Path]::Combine($script:WikiDir, '_tasks')
    if (-not [IO.Directory]::Exists($dir)) { return ,($rows.ToArray()) }
    $tracked = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    if ($script:WikiTopRel) {
        $r = Invoke-WikiTopGit @('ls-files', '--', ($script:WikiTopRel + '/_tasks'))
        if ($r.ExitCode -ne 0) { Write-WikiGitErr $r; Exit-WikiInternal 'git ls-files failed (listing the tracked task records)' }
        foreach ($l in (Get-WikiTextLines $r.Out)) { [void]$tracked.Add($l) }
    }
    $names = New-Object System.Collections.Generic.List[string]
    foreach ($fi in (New-Object IO.DirectoryInfo $dir).GetFiles('*.md')) {
        if (([int]$fi.Attributes -band [int][IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
        if (-not $fi.Name.EndsWith('.md', $script:WikiOrd)) { continue }
        $n = $fi.Name.Substring(0, $fi.Name.Length - 3)
        if (-not (Test-WtKey $n)) { continue }
        $names.Add($n)
    }
    foreach ($n in $names) {
        $f = [IO.Path]::Combine($dir, $n + '.md')
        $x = Get-WtFields (Read-WtLines $f) $Cur
        $lab = 'untracked:'
        if ($tracked.Contains($script:WikiTopRel + '/_tasks/' + $n + '.md')) { $lab = 'tracked:' }
        $x | Add-Member -NotePropertyName Label -NotePropertyValue ($lab + $n)
        $x | Add-Member -NotePropertyName Name -NotePropertyValue $n
        $x | Add-Member -NotePropertyName Tracked -NotePropertyValue ($lab -ceq 'tracked:')
        $rows.Add($x)
    }
    return ,($rows.ToArray())
}

function Compare-WtUpdatedDescKey($a, $b) {
    $c = [string]::CompareOrdinal([string]$b.Updated, [string]$a.Updated)
    if ($c -ne 0) { return $c }
    return [string]::CompareOrdinal([string]$a.Name, [string]$b.Name)
}

function Write-WtCandidates($Rows, [string]$Me) {
    $c = New-Object System.Collections.Generic.List[object]
    foreach ($x in $Rows) {
        $live = ($x.Status -ceq 'active') -or ($x.Status -ceq 'paused')
        if (($x.HasB -eq 1) -or ((-not $x.Tracked) -and $live) -or ($live -and $Me -and ($x.Owner -ceq $Me))) { $c.Add($x) }
    }
    $arr = $c.ToArray()
    [Array]::Sort($arr, [Comparison[object]]{ param($a, $b) Compare-WtUpdatedDescKey $a $b })
    $k = 0
    foreach ($x in $arr) {
        $k++
        if ($k -gt 20) { break }
        Write-WikiErrRaw ('  ' + $x.Name + ' ' + $script:WtDot + ' ' + $x.Status + ' ' + $script:WtDot + ' ' + $x.Branches + ' ' + $script:WtDot + ' ' + $x.Updated)
    }
    if ($arr.Length -gt 20) { Write-WikiErrRaw ('  +' + ($arr.Length - 20) + ' more ' + $script:WtDash + ' task list --mine') }
    if ($arr.Length -eq 0) { Write-WikiErrRaw '  (none)' }
}

function Resolve-WtRecord {
    # _wt_resolve no: sets $script:WtKey and $script:WtFile, or exits 3 with the candidates
    Initialize-WtBranch
    $me = Get-WtMe
    $rows = Get-WtHereRows $script:WtBranch
    $r1 = @(); $r2 = @(); $r3 = @()
    foreach ($x in $rows) {
        $live = ($x.Status -ceq 'active') -or ($x.Status -ceq 'paused')
        $mine = [bool]$me -and ($x.Owner -ceq $me)
        if ($script:WtBranch -and ($x.HasB -eq 1) -and $live) { $r1 += $x.Name }
        if ($script:WtTaskBr -and (-not $x.Tracked) -and $live -and $mine -and ($x.NB -eq 0)) { $r2 += $x.Name }
        if ((-not $script:WtTaskBr) -and (-not $x.Tracked) -and $live -and $mine) { $r3 += $x.Name }
    }
    $pick = $null; $how = 'none'; $n = 0
    if ($r1.Count -eq 1) { $pick = $r1[0] }
    elseif ($r1.Count -gt 1) { $how = 'many1'; $n = $r1.Count }
    elseif ($script:WtTaskBr) { if ($r2.Count -eq 1) { $pick = $r2[0] } elseif ($r2.Count -gt 1) { $how = 'many2'; $n = $r2.Count } }
    else { if ($r3.Count -eq 1) { $pick = $r3[0] } elseif ($r3.Count -gt 1) { $how = 'many3'; $n = $r3.Count } }
    if ($null -ne $pick) {
        $script:WtKey = $pick
        $script:WtFile = [IO.Path]::Combine([IO.Path]::Combine($script:WikiDir, '_tasks'), $pick + '.md')
        return
    }
    if ($script:WtBranch) { $where = 'branch ' + (ConvertTo-WikiSafe $script:WtBranch) } else { $where = 'a detached HEAD' }
    $cands = 'Candidates (key ' + $script:WtDot + ' status ' + $script:WtDot + ' branch ' + $script:WtDot + ' updated):'
    if ($how -ceq 'many1') { Write-WikiErr ('task: which record? ' + $n + ' active or paused records have a Continue Point block for ' + $where + '. Pass --task <key>. ' + $cands) }
    elseif (($how -ceq 'many2') -or ($how -ceq 'many3')) { Write-WikiErr ('task: which record? ' + $n + ' untracked active or paused records of yours are in this checkout. Pass --task <key>. ' + $cands) }
    elseif (-not $me) { Write-WikiErr ('task: no record for ' + $where + ' in this checkout, and sumela.devKey is not set, so no record counts as yours. Pass --task <key> (task list shows the keys), or set the key: git config --local sumela.devKey <key>. ' + $cands) }
    else { Write-WikiErr ('task: no record for ' + $where + ' in this checkout. Pass --task <key> (task list --mine shows yours; task attach --task <key> brings one here), or create one with task new. ' + $cands) }
    Write-WtCandidates $rows $me
    exit 3
}

# --- Copies (as _wt_copy_texts / _wt_copies) ------------------------------------------------------

function Get-WtCopies([string]$Key) {
    # Every visible copy of the record, newest first by derived updated (ties: the copy-sources
    # order). Each: Kind, Source, Lines, Fields. $null when git fails (said why). The ONE place
    # that reads a record's copies, to be swapped for R1-17's framed per-copy reader.
    $src = Get-WikiCopySources ('_tasks/' + $Key + '.md')
    if ($null -eq $src) { return $null }
    $copies = New-Object System.Collections.Generic.List[object]
    $refs = New-Object System.Collections.Generic.List[object]
    foreach ($l in $src) {
        $t = $l.IndexOf([char]9)
        $kind = $l.Substring(0, $t); $s = $l.Substring($t + 1)
        $o = [pscustomobject]@{ Kind = $kind; Source = $s; Lines = $null; Fields = $null; Index = $copies.Count }
        if ($kind -ceq 'worktree') { $o.Lines = Read-WtLines $s } else { $refs.Add($o) }
        $copies.Add($o)
    }
    if ($refs.Count -gt 0) {
        $sb = New-Object System.Text.StringBuilder
        foreach ($o in $refs) { [void]$sb.Append($o.Source).Append(':').Append($script:WikiTopRel).Append('/_tasks/').Append($Key).Append('.md').Append([char]10) }
        $r = Invoke-WikiGitRaw @('cat-file', '--batch=%(objecttype) %(objectsize)') $sb.ToString()
        if (@($r.Err).Count -gt 0) { Write-WikiGitErr $r }
        if ($r.ExitCode -ne 0) { Write-WikiErr ('git cat-file --batch failed (reading the copies of ' + $Key + ')'); return $null }
        $data = $r.Out; $pos = 0; $i = 0
        while (($pos -lt $data.Length) -and ($i -lt $refs.Count)) {
            $k = [Array]::IndexOf($data, [byte]10, $pos)
            if ($k -lt 0) { break }
            $head = $script:WikiUtf8.GetString($data, $pos, $k - $pos)
            $pos = $k + 1
            $m = [regex]::Match($head, '\A([a-z]+) ([0-9]+)\z')
            $o = $refs[$i]; $i++
            if (-not $m.Success) { $o.Lines = [string[]]@(); continue }
            $size = [int]$m.Groups[2].Value
            $o.Lines = [string[]]@()
            if ([string]::Equals($m.Groups[1].Value, 'blob', $script:WikiOrd)) { $o.Lines = ConvertTo-WtLines (Get-WtSlice $data $pos ([Math]::Min($size, $data.Length - $pos))) }
            $pos += $size + 1
        }
        if ($i -ne $refs.Count) { Write-WikiErr ('reading the copies of ' + $Key + ' from git failed'); return $null }
    }
    foreach ($o in $copies) { $o.Fields = Get-WtFields $o.Lines '' }
    $arr = $copies.ToArray()
    [Array]::Sort($arr, [Comparison[object]]{ param($a, $b)
        $c = [string]::CompareOrdinal([string]$b.Fields.Updated, [string]$a.Fields.Updated)
        if ($c -ne 0) { return $c }
        return ($a.Index - $b.Index) })
    return ,$arr
}

# --- show ---------------------------------------------------------------------------------------

function Get-WtToolPath {
    $r = Invoke-WikiTopGit @('worktree', 'list', '--porcelain')
    $main = ''
    if ($r.ExitCode -eq 0) {
        $l = Get-WikiTextLines $r.Out
        for ($i = 0; $i -lt $l.Length; $i++) {
            if ($l[$i].StartsWith('worktree ', $script:WikiOrd)) {
                $next = ''
                if ($i + 1 -lt $l.Length) { $next = $l[$i + 1] }
                if (-not ($next -ceq 'bare')) { $main = $l[$i].Substring(9) }
                break
            }
        }
    }
    $t = $main + '/' + $script:WikiPrefix + '.sumela/skills/using-second-brain/scripts/sumela-wiki.sh'
    if ($main -and (Test-WikiRegularFile $t)) { return $t }
    return ($script:WikiToolDir + '/sumela-wiki.sh')
}

function ConvertTo-WtJson([string]$s) {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('"')
    foreach ($ch in $s.ToCharArray()) {
        $c = [int]$ch
        if ($c -eq 92) { [void]$sb.Append('\\') }
        elseif ($c -eq 34) { [void]$sb.Append('\"') }
        elseif ($c -lt 32) { [void]$sb.Append('\u' + $c.ToString('x4', [Globalization.CultureInfo]::InvariantCulture)) }
        else { [void]$sb.Append($ch) }
    }
    [void]$sb.Append('"')
    return $sb.ToString()
}
function ConvertTo-WtJsonArray($a) {
    $p = New-Object System.Collections.Generic.List[string]
    foreach ($x in $a) { $p.Add((ConvertTo-WtJson $x)) }
    return ('[' + [string]::Join(', ', $p.ToArray()) + ']')
}

function Get-WtShowText([string[]]$Lines, [string]$Mode, [string]$Key, [string]$Rel, [string]$Abs, [string]$Tool, [string]$Cutoff, [string]$Updated) {
    # _WT_AWK_SHOW
    $D = $script:WtDot
    $idRe = New-Object Regex '\A- (~~)?([RDQN][0-9]+)'
    $unRe = New-Object Regex ('\A- R[0-9]+ \u00B7 [^ ]+ \u00B7 agent \u00B7 ')
    $liftRe = New-Object Regex ('~~ \u2014 lifted ([0-9]{4}-[0-9]{2}-[0-9]{2})')
    $f = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal)
    $ri = New-Object System.Collections.Generic.List[string]; $rid = New-Object System.Collections.Generic.List[string]
    $un = New-Object System.Collections.Generic.List[string]
    $rs = New-Object System.Collections.Generic.List[string]; $lid = New-Object System.Collections.Generic.List[string]
    $rr = New-Object System.Collections.Generic.List[string]
    $di = New-Object System.Collections.Generic.List[string]; $did = New-Object System.Collections.Generic.List[string]
    $sup = New-Object System.Collections.Generic.List[string]
    $qi = New-Object System.Collections.Generic.List[string]; $qid = New-Object System.Collections.Generic.List[string]
    $ni = New-Object System.Collections.Generic.List[string]; $nid = New-Object System.Collections.Generic.List[string]
    $cp = New-Object System.Collections.Generic.List[string]; $br = New-Object System.Collections.Generic.List[string]
    $ln = 0; $fm = $false; $sec = ''
    function IdOf([string]$s) { return $idRe.Match($s).Groups[2].Value }
    foreach ($s in $Lines) {
        $ln++
        if (($ln -eq 1) -and ($s -ceq '---')) { $fm = $true; continue }
        if ($fm) {
            if ($s -ceq '---') { $fm = $false; continue }
            $i = $s.IndexOf(':')
            if ($i -ge 0) { $k = $s.Substring(0, $i); $v = $s.Substring($i + 1).TrimStart(' ', [char]9) } else { $k = $s; $v = '' }
            $v = $v.TrimEnd(' ', [char]9)
            if (-not $f.ContainsKey($k)) { $f[$k] = $v }
            continue
        }
        if ($s.StartsWith('## ', $script:WikiOrd)) { $sec = $s; continue }
        if ($sec -ceq '## Task Ground Rules') {
            if ($s -cmatch '\A- R[0-9]+ \u00B7 ') { $ri.Add($s); $rid.Add((IdOf $s)); if ($unRe.IsMatch($s)) { $un.Add((IdOf $s)) }; continue }
            if ($s -cmatch '\A- ~~R[0-9]+([ ~]|\z)') {
                $rs.Add($s); $lid.Add((IdOf $s))
                $m = $liftRe.Match($s)
                if ($m.Success -and ([string]::CompareOrdinal($m.Groups[1].Value, $Cutoff) -ge 0)) { $rr.Add($s) }
                continue
            }
        }
        if ($sec -ceq '## Task Decisions') {
            if ($s -cmatch '\A- D[0-9]+ \u00B7 ') { $di.Add($s); $did.Add((IdOf $s)); continue }
            if ($s -cmatch '\A- ~~D[0-9]+([ ~]|\z)') { $sup.Add((IdOf $s)); continue }
        }
        if (($sec -ceq '## Open Questions') -and ($s -cmatch '\A- Q[0-9]+ \u00B7 ')) { $qi.Add($s); $qid.Add((IdOf $s)); continue }
        if (($sec -ceq '## Agent Notes') -and ($s -cmatch '\A- N[0-9]+ \u00B7 ')) { $ni.Add($s); $nid.Add((IdOf $s)); continue }
        if (($sec -ceq '## Continue Point') -and ($s.StartsWith('### ', $script:WikiOrd) -or $s.StartsWith('- ', $script:WikiOrd))) {
            $cp.Add($s)
            if ($s.StartsWith('### ', $script:WikiOrd)) { $br.Add($s.Substring(4)) }
            continue
        }
    }
    $o = New-Object System.Text.StringBuilder
    $LF = [char]10
    function P([string]$x) { [void]$o.Append($x).Append($LF) }
    function Mark([string]$x) {
        if ($unRe.IsMatch($x)) { return ($x + ' [unconfirmed: binds only after task confirm ' + (IdOf $x) + ']') }
        return $x
    }
    function Lines($a, [string]$none) { if ($a.Count -eq 0) { P $none; return }; foreach ($x in $a) { P $x } }
    function MLines($a, [string]$none) { if ($a.Count -eq 0) { P $none; return }; foreach ($x in $a) { P (Mark $x) } }
    function F([string]$k) { if ($f.ContainsKey($k)) { return [string]$f[$k] }; return '' }
    function FD([string]$k) { $v = F $k; if ($v.Length -eq 0) { return '-' }; return $v }
    $noneRel = 'None (record ' + $Rel + ')'
    $noneAbs = 'None (record ' + $Abs + ')'
    if ($Mode -ceq 'rules') {
        if (($ri.Count + $rs.Count) -eq 0) { P $noneRel }
        else { foreach ($x in $ri) { P (Mark $x) }; foreach ($x in $rs) { P $x } }
    } elseif ($Mode -ceq 'decisions') {
        Lines $di $noneRel; P ('superseded: ' + $sup.Count)
    } elseif ($Mode -ceq 'handoff') {
        P ('### Task Ground Rules ' + $script:WtDash + ' in force for this task (from ' + $Rel + ')')
        MLines $ri 'None.'
        foreach ($x in $rr) { P $x }
    } elseif ($Mode -ceq 'payload') {
        P ('TASK_KEY: ' + $Key); P ('TASK_RECORD: ' + $Abs); P ('TASK_TOOL: ' + $Tool)
        if ($ri.Count -eq 0) { P ('TASK_GROUND_RULES: ' + $noneAbs) } else { P 'TASK_GROUND_RULES:'; foreach ($x in $ri) { P (Mark $x) } }
        if ($di.Count -eq 0) { P ('TASK_DECISIONS: ' + $noneAbs) } else { P 'TASK_DECISIONS:'; foreach ($x in $di) { P $x } }
    } elseif ($Mode -ceq 'open') {
        P 'Task Ground Rules (in force):'; MLines $ri 'None.'
        P 'Task Decisions (in force):'; Lines $di 'None.'
        P 'Open Questions:'; Lines $qi 'None.'
        P 'Agent Notes:'; Lines $ni 'None.'
    } elseif ($Mode -ceq 'json') {
        P '{'
        P ('  "key": ' + (ConvertTo-WtJson $Key) + ','); P ('  "record": ' + (ConvertTo-WtJson $Abs) + ',')
        P ('  "title": ' + (ConvertTo-WtJson (F 'title')) + ','); P ('  "owner": ' + (ConvertTo-WtJson (F 'owner')) + ','); P ('  "owner_key": ' + (ConvertTo-WtJson (F 'owner_key')) + ',')
        P ('  "status": ' + (ConvertTo-WtJson (F 'status')) + ','); P ('  "created": ' + (ConvertTo-WtJson (F 'created')) + ','); P ('  "updated": ' + (ConvertTo-WtJson $Updated) + ',')
        P ('  "spec": ' + (ConvertTo-WtJson (F 'spec')) + ','); P ('  "plan": ' + (ConvertTo-WtJson (F 'plan')) + ',')
        P ('  "branches": ' + (ConvertTo-WtJsonArray $br) + ','); P ('  "rules": ' + (ConvertTo-WtJsonArray $rid) + ','); P ('  "unconfirmed": ' + (ConvertTo-WtJsonArray $un) + ',')
        P ('  "lifted": ' + (ConvertTo-WtJsonArray $lid) + ','); P ('  "decisions": ' + (ConvertTo-WtJsonArray $did) + ','); P ('  "superseded": ' + (ConvertTo-WtJsonArray $sup) + ',')
        P ('  "questions": ' + (ConvertTo-WtJsonArray $qid) + ','); P ('  "notes": ' + (ConvertTo-WtJsonArray $nid))
        P '}'
    } else {
        P ('task ' + $Key + ' ' + $D + ' ' + (FD 'status') + ' ' + $D + ' owner_key ' + (FD 'owner_key') + ' ' + $D + ' updated ' + $Updated)
        P ('record: ' + $Abs)
        P ('title: ' + (F 'title'))
        P ('spec: ' + (FD 'spec') + ' ' + $D + ' plan: ' + (FD 'plan'))
        P 'Task Ground Rules (in force):'; MLines $ri 'None.'
        P ('Task Decisions (in force; ' + $sup.Count + ' superseded):'); Lines $di 'None.'
        P 'Open Questions:'; Lines $qi 'None.'
        P 'Continue Point:'; Lines $cp 'None.'
    }
    return $o.ToString()
}

function Write-WtCapped([string]$Text, [int]$Cap, [string]$Hint) {
    $f = [IO.Path]::Combine((Get-WikiRT), 'out.' + [IO.Path]::GetRandomFileName())
    [IO.File]::WriteAllBytes($f, $script:WikiUtf8.GetBytes($Text))
    Write-WikiBytes (Get-WikiCapSection $f $Cap $Hint)
}

function Assert-WtGit {
    if (-not (Initialize-WikiWorkTree)) { Exit-WikiRefuse ('task: ' + (ConvertTo-WikiSafe $script:WikiRoot) + ' is not in a git work tree') }
}

function Invoke-WtShow([string]$Task, [string]$Mode) {
    Assert-WtGit
    [void](Get-WikiRT)
    if ($Task) {
        $script:WtKey = $Task
        $here = [IO.Path]::Combine([IO.Path]::Combine($script:WikiDir, '_tasks'), $Task + '.md')
        $file = $null
        if (Test-WikiRegularFile $here) { $file = $here }
    } else {
        Resolve-WtRecord
        $file = $script:WtFile
    }
    $rel = Get-WtRel $script:WtKey
    if ($file) {
        if ($script:WikiTopRel) { $abs = $script:WikiTop + '/' + $rel } else { $abs = $file }
        $lines = Read-WtLines $file
        $upd = (Get-WtFields $lines '').Updated
    } else {
        $copies = Get-WtCopies $script:WtKey
        if ($null -eq $copies) { Exit-WikiInternal ('cannot list the copies of ' + $script:WtKey + ' (git''s message is above)') }
        if ($copies.Length -eq 0) { Exit-WikiRefuse ('task show: no record ' + $script:WtKey + ' (looked in this checkout, its worktrees and the candidate refs)') }
        $top = $copies[0]
        if ($top.Kind -ceq 'worktree') { $abs = $top.Source } else { $abs = $top.Source + ':' + $rel }
        $lines = $top.Lines
        $upd = $top.Fields.Updated
    }
    $rec = [int](Get-WikiBudget 'wiki-record' 'task')
    $cut = [DateTime]::UtcNow.AddDays(-7).ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
    $text = Get-WtShowText $lines $Mode $script:WtKey $rel $abs (Get-WtToolPath) $cut $upd
    Write-WtCapped $text ($rec + 4000) ('read ' + $rel)
    return 0
}

# --- list ---------------------------------------------------------------------------------------

# Get-WtRefRecords <candidate refs>: the records on the candidate refs, as bash's _wt_ref_records
# (the ONE place list reads refs: to be swapped for R1-17's framed reader if it grows a
# whole-directory form). One ls-tree per ref; each blob read once (one cat-file --batch). Each:
# Name (the file name), Where ("ref <name>"), Bytes. Exits 1 when git fails.
function Get-WtRefRecords([string[]]$Cands) {
    $entries = New-Object System.Collections.Generic.List[object]
    foreach ($ref in $Cands) {
        $r = Invoke-WikiTopGit @('ls-tree', $ref, '--', ($script:WikiTopRel + '/_tasks/'))
        if ($r.ExitCode -ne 0) { Write-WikiGitErr $r; Exit-WikiInternal 'listing the task records failed' }
        foreach ($l in (Get-WikiTextLines $r.Out)) {
            $t = $l.IndexOf([char]9)
            if ($t -lt 0) { continue }
            $m = $l.Substring(0, $t).Split(' ')
            if (($m.Length -lt 3) -or -not ($m[1] -ceq 'blob')) { continue }
            $entries.Add([pscustomobject]@{ Ref = $ref; Sha = $m[2]; Path = $l.Substring($t + 1) })
        }
    }
    $out = New-Object System.Collections.Generic.List[object]
    if ($entries.Count -eq 0) { return ,($out.ToArray()) }
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    $sb = New-Object System.Text.StringBuilder
    foreach ($e in $entries) { if ($seen.Add($e.Sha)) { [void]$sb.Append($e.Sha).Append([char]10) } }
    $r = Invoke-WikiGitRaw @('cat-file', '--batch=%(objectname) %(objecttype) %(objectsize)') $sb.ToString()
    if (@($r.Err).Count -gt 0) { Write-WikiGitErr $r }
    if ($r.ExitCode -ne 0) { Exit-WikiInternal 'listing the task records failed' }
    $blobs = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal)
    $data = $r.Out; $pos = 0
    while ($pos -lt $data.Length) {
        $k = [Array]::IndexOf($data, [byte]10, $pos)
        if ($k -lt 0) { break }
        $head = $script:WikiUtf8.GetString($data, $pos, $k - $pos)
        $pos = $k + 1
        $m = [regex]::Match($head, '\A([0-9a-f]+) ([a-z]+) ([0-9]+)\z')
        if (-not $m.Success) { continue }
        $size = [int]$m.Groups[3].Value
        $blobs[$m.Groups[1].Value] = Get-WtSlice $data $pos ([Math]::Min($size, $data.Length - $pos))
        $pos += $size + 1
    }
    foreach ($e in $entries) {
        $bytes = [byte[]]@()
        if ($blobs.ContainsKey($e.Sha)) { $bytes = $blobs[$e.Sha] }
        $out.Add([pscustomobject]@{ Name = $e.Path.Substring($e.Path.LastIndexOf('/') + 1); Where = ('ref ' + $e.Ref.Substring(5)); Bytes = $bytes })
    }
    return ,($out.ToArray())
}

function Invoke-WtList([bool]$Mine) {
    Assert-WtGit
    [void](Get-WikiRT)
    $me = Get-WtMe
    if ($Mine -and (-not $me)) { Exit-WikiRefuse 'task list --mine: sumela.devKey is not set, so no record counts as yours: git config --local sumela.devKey <key>' }
    $cands = Get-WikiCandidateRefs
    if ($null -eq $cands) { Exit-WikiInternal 'cannot list the candidate refs (git''s message is above)' }
    # sources in order: worktrees (git's order), then the candidate refs' records
    $src = New-Object System.Collections.Generic.List[object]
    function Add-Src([string]$name, [string]$where, [byte[]]$bytes) {
        if (-not $name.EndsWith('.md', $script:WikiOrd)) { return }
        $k = $name.Substring(0, $name.Length - 3)
        if (-not (Test-WtKey $k)) { return }
        $src.Add([pscustomobject]@{ Key = $k; Where = $where; Bytes = $bytes; Index = $src.Count })
    }
    function Add-Dir([string]$dir, [string]$where) {
        if (-not [IO.Directory]::Exists($dir)) { return }
        foreach ($fi in (New-Object IO.DirectoryInfo $dir).GetFiles('*.md')) {
            if (([int]$fi.Attributes -band [int][IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
            if (-not (Test-WtKey ($fi.Name.Substring(0, [Math]::Max(0, $fi.Name.Length - 3))))) { continue }
            Add-Src $fi.Name $where ([IO.File]::ReadAllBytes($fi.FullName))
        }
    }
    $wl = Invoke-WikiTopGit @('worktree', 'list', '--porcelain')
    if ($wl.ExitCode -ne 0) { Write-WikiGitErr $wl; Exit-WikiInternal 'git worktree list failed' }
    if (-not $script:WikiTopRel) {
        Add-Dir ([IO.Path]::Combine($script:WikiDir, '_tasks')) ('worktree ' + $script:WikiTop)
    } else {
        $p = $null
        foreach ($l in (Get-WikiTextLines $wl.Out)) {
            if ($l.StartsWith('worktree ', $script:WikiOrd)) { if ($null -ne $p) { Add-Dir ($p + '/' + $script:WikiTopRel + '/_tasks') ('worktree ' + $p) }; $p = $l.Substring(9); continue }
            if ($l -ceq 'bare') { $p = $null }
        }
        if ($null -ne $p) { Add-Dir ($p + '/' + $script:WikiTopRel + '/_tasks') ('worktree ' + $p) }
        foreach ($e in (Get-WtRefRecords $cands)) { Add-Src $e.Name $e.Where $e.Bytes }
    }
    # per key, the newest copy (ties: the first source)
    $best = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal)
    foreach ($x in $src) {
        $fl = Get-WtBytesFields $x.Bytes
        if ((-not $best.ContainsKey($x.Key)) -or ([string]::CompareOrdinal($fl.Updated, $best[$x.Key].Fields.Updated) -gt 0)) {
            $best[$x.Key] = [pscustomobject]@{ Key = $x.Key; Where = $x.Where; Fields = $fl }
        }
    }
    $arr = @($best.Values)
    [Array]::Sort($arr, [Comparison[object]]{ param($a, $b)
        $c = [string]::CompareOrdinal([string]$b.Fields.Updated, [string]$a.Fields.Updated)
        if ($c -ne 0) { return $c }
        return [string]::CompareOrdinal([string]$a.Key, [string]$b.Key) })
    $D = ' ' + $script:WtDot + ' '
    $sb = New-Object System.Text.StringBuilder
    foreach ($x in $arr) {
        $fl = $x.Fields
        if ($Mine -and -not ($fl.Owner -ceq $me)) { continue }
        $t = $script:WikiUtf8.GetString((Get-WikiUtf8Cut ($script:WikiUtf8.GetBytes($fl.Title)) 80))
        [void]$sb.Append($x.Key + $D + $fl.Status + $D + $fl.Owner + $D + $fl.Branches + $D + $fl.Updated + $D + $x.Where + $D + $t).Append([char]10)
    }
    $rec = [int](Get-WikiBudget 'wiki-record' 'task')
    Write-WtCapped $sb.ToString() $rec 'task list --mine'
    return 0
}

# --- Entry point ---------------------------------------------------------------------------------

function Invoke-WikiTask([string[]]$Arguments) {
    $a = @($Arguments)
    $toBash = $true
    $task = ''; $mode = 'default'; $mine = $false
    if (($a.Count -ge 1) -and (($a[0] -ceq 'show') -or ($a[0] -ceq 'list'))) {
        $toBash = $false
        $cmd = $a[0]
        $i = 1
        while ($i -lt $a.Count) {
            $x = [string]$a[$i]
            if ($x -ceq '--task') {
                if (($i + 1 -ge $a.Count) -or $task -or -not (Test-WtKey ([string]$a[$i + 1]))) { $toBash = $true; break }
                $task = [string]$a[$i + 1]; $i += 2; continue
            }
            if ($cmd -ceq 'show') {
                $mm = $null
                switch -CaseSensitive ($x) {
                    '--rules' { $mm = 'rules' } '--decisions' { $mm = 'decisions' } '--open-items' { $mm = 'open' }
                    '--handoff-block' { $mm = 'handoff' } '--payload' { $mm = 'payload' } '--json' { $mm = 'json' }
                }
                if (($null -eq $mm) -or -not ($mode -ceq 'default')) { $toBash = $true; break }
                $mode = $mm
            } else {
                if ($x -ceq '--mine') { $mine = $true } else { $toBash = $true; break }       # --legacy-pending, "--", anything else
            }
            $i++
        }
        if (($cmd -ceq 'list') -and $task) { $toBash = $true }
    }
    if ($toBash) { return (Invoke-WikiBash (@('task') + $a)) }
    if ($a[0] -ceq 'show') { return (Invoke-WtShow $task $mode) }
    return (Invoke-WtList $mine)
}
