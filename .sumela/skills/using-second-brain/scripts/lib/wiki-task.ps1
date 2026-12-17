# lib/wiki-task.ps1 - sumela-wiki.ps1 task (R1-19), twin of lib/wiki-task.sh, which documents the
# record format, the read view, "which record", every command, the outputs and the exit codes.
# Dot-sourced by the dispatcher.
#   - show and list are full twins: the same stdout, stderr and exit code, byte for byte (paths as
#     git spells them; invalid UTF-8 read with .NET's replacement, which the bash twin's u8fix
#     follows; Get-WtUnion mirrors _WT_AWK_UNION line for line).
#   - Every other command, list --legacy-pending, and any malformed show or list invocation (a
#     usage error) runs sumela-wiki.sh through Git Bash (Invoke-WikiBash; never bash from PATH on
#     Windows) [RU-I9]: the writes, their locks and their messages exist once, in bash.
# Strings compare ordinally; output goes through Write-WikiOut/Write-WikiBytes, LF only. Keep
# this file ASCII-only: Windows PowerShell 5.1 reads a script without a BOM as ANSI; the record
# format's U+00B7, U+2014 and U+2192 are built from char codes.

. ([IO.Path]::Combine($script:WikiToolDir, 'lib/wiki-bases.ps1'))

$script:WtDot = [string][char]0x00B7
$script:WtDash = [string][char]0x2014
$script:WtArrow = [string][char]0x2192
$script:WtKeyRe = '\A[0-9]{4}-[0-9]{2}-[0-9]{2}-[a-z0-9][a-z0-9-]*\z'
$script:WtHomeRe = New-Object Regex '\A(task|session|AD-[0-9]+|AD candidate \(deferred\)|AD declined \([0-9]{4}-[0-9]{2}-[0-9]{2}\)|wiki candidate \(deferred\)|IMP-[A-Za-z0-9._-]+)\z'
$script:WtSep = ' ' + $script:WtDot + ' '                       # " . " between an entry's fields
$script:WtTil = '~~ ' + $script:WtDash + ' '                    # "~~ - " before a strike's reason
$script:WtArw = ' ' + $script:WtArrow + ' '                     # " -> " before a decision's home
$D = $script:WtDot
$script:WtEntryRe = New-Object Regex (('\A- (~~)?[RDQN][0-9]+ ' + $D + ' [0-9]{4}-[0-9]{2}-[0-9]{2}'), [Text.RegularExpressions.RegexOptions]::Compiled)
$script:WtEntryHeadRe = New-Object Regex ('\A- (~~)?[RDQN][0-9]+ ' + $D + ' ')
$script:WtStrikeRe = New-Object Regex ('~~ ' + $script:WtDash + ' (lifted|resolved|pruned) [0-9]{4}-[0-9]{2}-[0-9]{2}')
$script:WtSupRe = New-Object Regex ('~~ ' + $script:WtDash + ' superseded by D[0-9]+ \(([0-9]{4}-[0-9]{2}-[0-9]{2})\)')
$script:WtStampRe = New-Object Regex '\A- [0-9]{4}-[0-9]{2}-[0-9]{2}T'
$script:WtNow1 = [DateTime]::UtcNow.AddDays(1).ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", [Globalization.CultureInfo]::InvariantCulture)
Remove-Variable D

function Test-WtKey([string]$Key) {
    return (($Key -cmatch $script:WtKeyRe) -and ($Key.Length -le 60))
}

function Get-WtRel([string]$Key) {
    # _wt_rel: the record's path from the top of the work tree (from the install when the wiki is elsewhere)
    if ($script:WikiTopRel) { return ($script:WikiTopRel + '/_tasks/' + $Key + '.md') }
    return ($script:WikiRel + '/_tasks/' + $Key + '.md')
}
function Get-WtAbs([string]$Key) {
    # _wt_abs: this checkout's record path as git spells the work tree
    if ($script:WikiTopRel) { return ($script:WikiTop + '/' + (Get-WtRel $Key)) }
    return ($script:WikiDir + '/_tasks/' + $Key + '.md')
}
function Get-WtStamp([string]$d) {
    if ($d.Length -eq 10) { return ($d + 'T00:00:00Z') }
    return $d
}
function Get-WtDash([string]$x) { if ($x.Length -eq 0) { return '-' }; return $x }

# --- Reading ------------------------------------------------------------------------------------

function ConvertTo-WtLines([byte[]]$Data) {
    # The lines awk reads after strip_cr's rules: a leading BOM (and a first line holding only it)
    # dropped, split at LF, a trailing CR dropped, a last line without LF kept; NUL as U+0001;
    # invalid UTF-8 as .NET's replacement (the bash twin's u8fix follows the same rule).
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

function Get-WtFields([string[]]$Lines, [string]$Cur) {
    # _WT_AWK_FIELDS: a frontmatter key counts the first time; a stamp later than now plus one
    # day is ignored (Fut: the newest one ignored).
    $now1 = $script:WtNow1; $ord = $script:WikiOrd
    $stampRe = $script:WtStampRe; $entryRe = $script:WtEntryRe; $headRe = $script:WtEntryHeadRe; $strikeRe = $script:WtStrikeRe; $supRe = $script:WtSupRe
    $up = ''; $fut = ''
    $stv = ''; $own = ''; $ti = ''; $key = ''; $br = ''; $hasb = 0; $nb = 0; $ln = 0; $fm = $false; $sec = ''
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    $cands = New-Object System.Collections.Generic.List[string]
    foreach ($s in $Lines) {
        $ln++
        if (($ln -eq 1) -and ($s -ceq '---')) { $fm = $true; continue }
        if ($fm) {
            if ($s -ceq '---') { $fm = $false; continue }
            $i = $s.IndexOf(':')
            if ($i -ge 0) { $k = $s.Substring(0, $i); $v = $s.Substring($i + 1).TrimStart(' ', [char]9) } else { $k = $s; $v = '' }
            $v = $v.TrimEnd(' ', [char]9)
            if (-not $seen.Add($k)) { continue }
            if ($k -ceq 'status') { $stv = $v } elseif ($k -ceq 'owner_key') { $own = $v } elseif ($k -ceq 'title') { $ti = $v }
            elseif ($k -ceq 'task') { $key = $v } elseif ($k -ceq 'created') { $cands.Add($v) }
            continue
        }
        if (-not $s.StartsWith('#', $ord) -and -not $s.StartsWith('- ', $ord)) { continue }
        if ($s.StartsWith('## ', $ord)) { $sec = $s; continue }
        if (($sec -ceq '## Continue Point') -and $s.StartsWith('### ', $ord)) {
            $b = $s.Substring(4); $nb++
            if ($nb -gt 1) { $br += ',' }
            $br += $b
            if ($b -ceq $Cur) { $hasb = 1 }
            continue
        }
        if (-not $s.StartsWith('- ', $ord)) { continue }
        if ((($sec -ceq '## Continue Point') -or ($sec -ceq '## Close-out')) -and $stampRe.IsMatch($s)) {
            $cands.Add($s.Substring(2, [Math]::Min(20, $s.Length - 2)))
            continue
        }
        if ($entryRe.IsMatch($s)) {
            $rest = $headRe.Replace($s, '', 1)
            $cands.Add($rest.Substring(0, [Math]::Min(10, $rest.Length)))
            if ($s.IndexOf('~~', [StringComparison]::Ordinal) -ge 0) {      # as the awk twin: any entry line
                $m = $strikeRe.Match($s)
                if ($m.Success) { $cands.Add($m.Value.Substring($m.Value.Length - 10)) }
                $m = $supRe.Match($s)
                if ($m.Success) { $cands.Add($m.Groups[1].Value) }
            }
        }
    }
    foreach ($d in $cands) {
        if ($d.Length -eq 10) { $d = $d + 'T00:00:00Z' }
        if ($now1 -and ([string]::CompareOrdinal($d, $now1) -gt 0)) { if ([string]::CompareOrdinal($d, $fut) -gt 0) { $fut = $d }; continue }
        if ([string]::CompareOrdinal($d, $up) -gt 0) { $up = $d }
    }
    $ti = $ti.Replace([string][char]9, ' '); $br = $br.Replace([string][char]9, ' ')
    return [pscustomobject]@{ Key = (Get-WtDash $key); Status = (Get-WtDash $stv); Owner = (Get-WtDash $own); Branches = (Get-WtDash $br); Updated = (Get-WtDash $up); HasB = $hasb; NB = $nb; Title = $ti; Fut = (Get-WtDash $fut) }
}

# The fields of a text, by its bytes: most worktree copies are byte-identical, so each distinct text
# is parsed once (the bash twin caches by path and by text the same way).
$script:WtFieldCache = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal)
function Get-WtBytesFields([byte[]]$Data) {
    $k = [Convert]::ToBase64String($Data)
    $v = $null
    if ($script:WtFieldCache.TryGetValue($k, [ref]$v)) { return $v }
    $v = Get-WtFields (ConvertTo-WtLines $Data) ''
    $script:WtFieldCache[$k] = $v
    return $v
}

# --- The union (_WT_AWK_UNION) -------------------------------------------------------------------

function Get-WtLetter([string]$Sec) {
    if ($Sec -ceq '## Task Ground Rules') { return 'R' }
    if ($Sec -ceq '## Task Decisions') { return 'D' }
    if ($Sec -ceq '## Open Questions') { return 'Q' }
    if ($Sec -ceq '## Agent Notes') { return 'N' }
    return ''
}
function Test-WtEntry([string]$S, [string]$L) { return (($L.Length -gt 0) -and ($S -cmatch ('\A- (~~)?' + $L + '[0-9]+([ ~]|\z)'))) }
function Get-WtIdOf([string]$S) {
    $t = $S -creplace '\A- (~~)?', ''
    return ($t -creplace '[ ~].*\z', '')
}

function Get-WtUnion($Copies, [string]$Key) {
    # Copies: objects (Kind, Where, Lines), the skeleton first. Returns Lines and Notes (code, text).
    $notes = New-Object System.Collections.Generic.List[object]
    $nc = @($Copies).Count
    $cps = @($Copies)
    $out = New-Object System.Collections.Generic.List[string]
    if ($nc -eq 0) { return [pscustomobject]@{ Lines = $out.ToArray(); Notes = $notes } }
    $keep = New-Object bool[] ($nc)
    $cr = New-Object string[] ($nc); $ok = New-Object string[] ($nc)
    for ($c = 0; $c -lt $nc; $c++) {
        $fm = $false; $sn = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal); $cr[$c] = ''; $ok[$c] = ''
        $lines = @($cps[$c].Lines)
        for ($i = 0; $i -lt $lines.Count; $i++) {
            $s = [string]$lines[$i]
            if (($i -eq 0) -and ($s -ceq '---')) { $fm = $true; continue }
            if (-not $fm) { break }
            if ($s -ceq '---') { break }
            $j = $s.IndexOf(':')
            if ($j -ge 0) { $k = $s.Substring(0, $j); $v = $s.Substring($j + 1).TrimStart(' ', [char]9) } else { $k = $s; $v = '' }
            if (-not $sn.Add($k)) { continue }
            $v = $v.TrimEnd(' ', [char]9)
            if ($k -ceq 'created') { $cr[$c] = $v } elseif ($k -ceq 'owner_key') { $ok[$c] = $v }
        }
        $keep[$c] = ($c -eq 0) -or (($cr[$c] -ceq $cr[0]) -and ($ok[$c] -ceq $ok[0]))
        if (-not $keep[$c]) { $notes.Add(@('task-other', ('record ' + $Key + ': the copy in ' + $cps[$c].Kind + ' ' + $cps[$c].Where + ' belongs to another task (its created or owner_key differs); it is left out (task merge keeps both)'))) }
    }
    # every entry, copy by copy (the skeleton first)
    $ents = New-Object System.Collections.Generic.List[object]
    $idord = New-Object System.Collections.Generic.List[string]; $idseen = @{}
    $dupord = New-Object System.Collections.Generic.List[string]; $dupseen = @{}
    $cnt = @{}
    $brord = New-Object System.Collections.Generic.List[string]; $brseen = @{}
    $cpbest = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal)
    $cpstamp = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal)
    $sl = @{}
    $idseen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    $dupseen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    $brseen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    $cnt = New-Object 'System.Collections.Generic.Dictionary[string,int]' ([StringComparer]::Ordinal)
    $sl = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal)
    for ($c = 0; $c -lt $nc; $c++) {
        if (-not $keep[$c]) { continue }
        $sc = ''; $lt = ''; $cb = ''; $got = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
        foreach ($s in @($cps[$c].Lines)) {
            $s = [string]$s
            if ($s.StartsWith('## ', $script:WikiOrd)) { $sc = $s; $lt = Get-WtLetter $s; $cb = ''; continue }
            if (Test-WtEntry $s $lt) {
                $e = Get-WtParse $s $lt
                $e | Add-Member -NotePropertyName Copy -NotePropertyValue $c
                $ents.Add($e)
                if ($idseen.Add($e.Id)) { $idord.Add($e.Id) }
                $ck = [string]$c + [char]28 + $e.Id
                $x = 0; [void]$cnt.TryGetValue($ck, [ref]$x); $x++; $cnt[$ck] = $x
                if (($x -eq 2) -and $dupseen.Add($e.Id)) { $dupord.Add($e.Id) }
                continue
            }
            if ($sc -ceq '## Continue Point') {
                if ($s.StartsWith('### ', $script:WikiOrd)) { $cb = $s.Substring(4); if ($brseen.Add($cb)) { $brord.Add($cb) }; [void]$got.Remove($cb); continue }
                if ($s.StartsWith('- ', $script:WikiOrd) -and ($cb.Length -gt 0) -and -not $got.Contains($cb)) {
                    [void]$got.Add($cb)
                    $stp = ''
                    if ($script:WtStampRe.IsMatch($s)) { $stp = $s.Substring(2, [Math]::Min(20, $s.Length - 2)) }
                    $have = $cpstamp.ContainsKey($cb)
                    if ((-not $have) -or ([string]::CompareOrdinal($stp, $cpstamp[$cb]) -gt 0)) { $cpbest[$cb] = $s; $cpstamp[$cb] = $stp }
                }
                continue
            }
            if ((($sc -ceq '## Sessions') -or ($sc -ceq '## Close-out')) -and -not ($s -cmatch '\A[ \t]*\z')) {
                $sk = [string]$c + [char]28 + $sc
                if (-not $sl.ContainsKey($sk)) { $sl[$sk] = New-Object System.Collections.Generic.List[string] }
                $sl[$sk].Add($s)
            }
        }
    }
    # clusters
    $ncl = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal)     # id -> List of identities
    foreach ($e in $ents) {
        if ($e.Stub) { continue }
        if (-not $ncl.ContainsKey($e.Id)) { $ncl[$e.Id] = New-Object System.Collections.Generic.List[string] }
        $lst = $ncl[$e.Id]; $f = -1
        for ($k = 0; $k -lt $lst.Count; $k++) { if ($lst[$k] -ceq $e.Ident) { $f = $k; break } }
        if ($f -lt 0) { $lst.Add($e.Ident); $f = $lst.Count - 1 }
        $e | Add-Member -NotePropertyName Cl -NotePropertyValue $f
    }
    foreach ($e in $ents) {
        if (-not $e.Stub) { continue }
        if (-not $ncl.ContainsKey($e.Id)) { $ncl[$e.Id] = New-Object System.Collections.Generic.List[string]; $ncl[$e.Id].Add([string][char]3) }
        $e | Add-Member -NotePropertyName Cl -NotePropertyValue 0
    }
    $srep = @{}; $sstub = @{}; $urep = @{}; $uscore = @{}; $nh = @{}; $hseen = @{}
    $srep = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal)
    $sstub = New-Object 'System.Collections.Generic.Dictionary[string,bool]' ([StringComparer]::Ordinal)
    $urep = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal)
    $uscore = New-Object 'System.Collections.Generic.Dictionary[string,int]' ([StringComparer]::Ordinal)
    $nh = New-Object 'System.Collections.Generic.Dictionary[string,int]' ([StringComparer]::Ordinal)
    $hseen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach ($e in $ents) {
        $ik = $e.Id + [char]28 + [string]$e.Cl
        if ($e.Struck) {
            if ((-not $srep.ContainsKey($ik)) -or ($sstub[$ik] -and -not $e.Stub)) { $srep[$ik] = $e.Line; $sstub[$ik] = $e.Stub }
        } else {
            $sc2 = $e.Score
            if ((-not $urep.ContainsKey($ik)) -or ($sc2 -gt $uscore[$ik])) { $urep[$ik] = $e.Line; $uscore[$ik] = $sc2 }
        }
        if ($e.Home.Length -gt 0) {
            if ($hseen.Add($ik + [char]28 + $e.Home)) { $x = 0; [void]$nh.TryGetValue($ik, [ref]$x); $nh[$ik] = $x + 1 }
        }
    }
    $rep = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal)      # id -> List of lines
    $dl = New-Object System.Collections.Generic.List[string]; $hl = New-Object System.Collections.Generic.List[string]
    foreach ($id in $idord) {
        $lst = New-Object System.Collections.Generic.List[string]
        $hn = $false
        for ($k = 0; $k -lt $ncl[$id].Count; $k++) {
            $ik = $id + [char]28 + [string]$k
            if ($srep.ContainsKey($ik)) { $lst.Add($srep[$ik]) } else { $lst.Add($urep[$ik]) }
            $x = 0; [void]$nh.TryGetValue($ik, [ref]$x)
            if (($x -gt 1) -and -not $hn) { $hn = $true; $hl.Add($id) }
        }
        $rep[$id] = $lst
        if ($ncl[$id].Count -gt 1) { $dl.Add($id) }
    }
    if ($dl.Count -gt 0) { $notes.Add(@('task-differ', ('record ' + $Key + ': ' + [string]::Join(', ', $dl.ToArray()) + ' name different entries in different copies; each is shown. Run: task merge --repair ' + $Key))) }
    if ($dupord.Count -gt 0) { $notes.Add(@('task-dup', ('record ' + $Key + ': ' + [string]::Join(', ', $dupord.ToArray()) + ' appear more than once in one copy (a merge kept both sides); a struck line wins. Run: task merge --repair ' + $Key))) }
    if ($hl.Count -gt 0) { $notes.Add(@('task-home', ('record ' + $Key + ': the home of ' + [string]::Join(', ', $hl.ToArray()) + ' differs between copies; the promoted one is shown'))) }
    # the skeleton, with the union in place
    $u = [pscustomobject]@{ Out = $out; Emitted = (New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)); Nbk = 0; Mode = ''; L = ''; Sec = '';
        CpSeen = (New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)); Pl = (New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal));
        IdOrd = $idord; Rep = $rep; BrOrd = $brord; CpBest = $cpbest; Sl = $sl; Keep = $keep; Nc = $nc }
    $secseen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    $curb = ''
    foreach ($s in @($cps[0].Lines)) {
        $s = [string]$s
        if ($s.StartsWith('## ', $script:WikiOrd)) {
            Close-WtSection $u
            $u.Sec = $s; $u.L = Get-WtLetter $s; [void]$secseen.Add($s)
            if ($u.L.Length -gt 0) { $u.Mode = 'entry' } elseif ($s -ceq '## Continue Point') { $u.Mode = 'cp' } elseif (($s -ceq '## Sessions') -or ($s -ceq '## Close-out')) { $u.Mode = 'lines' } else { $u.Mode = '' }
            $out.Add($s); $u.Nbk = 0; $curb = ''
            continue
        }
        if ($u.Mode.Length -eq 0) { $out.Add($s); continue }
        if ($s -cmatch '\A[ \t]*\z') { $u.Nbk++; continue }
        Write-WtBlanks $u
        if ($u.Mode -ceq 'entry') {
            if (Test-WtEntry $s $u.L) { $id = Get-WtIdOf $s; if (-not $u.Emitted.Contains($id)) { Add-WtEmit $u $id }; continue }
            $out.Add($s); continue
        }
        if ($u.Mode -ceq 'cp') {
            if ($s.StartsWith('### ', $script:WikiOrd)) { $curb = $s.Substring(4); [void]$u.CpSeen.Add($curb); $out.Add($s); if ($cpbest.ContainsKey($curb)) { $out.Add($cpbest[$curb]) }; continue }
            if ($s.StartsWith('- ', $script:WikiOrd) -and ($curb.Length -gt 0)) { continue }
            $out.Add($s); continue
        }
        $out.Add($s); [void]$u.Pl.Add($u.Sec + [char]28 + $s)
    }
    Close-WtSection $u
    foreach ($h in @('## Task Ground Rules', '## Task Decisions', '## Open Questions', '## Agent Notes')) {
        if ($secseen.Contains($h)) { continue }
        $L = Get-WtLetter $h; $o = $false
        foreach ($id in $idord) {
            if ((-not $u.Emitted.Contains($id)) -and $id.StartsWith($L, $script:WikiOrd)) { if (-not $o) { $out.Add(''); $out.Add($h); $o = $true }; Add-WtEmit $u $id }
        }
    }
    if ((-not $secseen.Contains('## Continue Point')) -and ($brord.Count -gt 0)) { $out.Add(''); $out.Add('## Continue Point'); $u.Mode = 'cp'; $u.Nbk = 0; Close-WtSection $u }
    foreach ($h in @('## Sessions', '## Close-out')) {
        if ($secseen.Contains($h)) { continue }
        $o = $false
        for ($c = 1; $c -lt $nc; $c++) {
            if (-not $keep[$c]) { continue }
            $sk = [string]$c + [char]28 + $h
            if (-not $sl.ContainsKey($sk)) { continue }
            foreach ($x in $sl[$sk]) { if ($u.Pl.Add($h + [char]28 + $x)) { if (-not $o) { $out.Add(''); $out.Add($h); $o = $true }; $out.Add($x) } }
        }
    }
    return [pscustomobject]@{ Lines = $out.ToArray(); Notes = $notes }
}
function Get-WtParse([string]$S, [string]$L) {
    # parse(): the entry's ID, strike, stub, identity (date and text: strike, renumbering, ID, <by>
    # and a decision's home aside), <by>, home and score
    $e = [pscustomobject]@{ Id = (Get-WtIdOf $S); Struck = $S.StartsWith('- ~~', $script:WikiOrd); Stub = ($S -cmatch '\A- ~~[RDQN][0-9]+~~'); Line = $S; By = ''; Home = ''; Ident = ''; Score = 0 }
    if ($e.Stub) { return $e }
    if ($e.Struck) {
        $p = $S.LastIndexOf($script:WtTil, [StringComparison]::Ordinal)
        if ($p -ge 4) { $inner = $S.Substring(4, $p - 4) } elseif ($p -ge 0) { $inner = '' } else { $inner = $S.Substring(4) }
    } else { $inner = $S.Substring(2) }
    $inner = $inner -creplace ' \(renumbered from [RDQN][0-9]+ on [0-9-]+\)\z', ''
    $inner = $inner -creplace ('\A[RDQN][0-9]+ ' + $script:WtDot + ' '), ''
    $p = $inner.IndexOf($script:WtSep, [StringComparison]::Ordinal)
    if ($p -ge 0) { $d = $inner.Substring(0, $p); $rest = $inner.Substring($p + 3) } else { $d = ''; $rest = $inner }
    $p = $rest.IndexOf($script:WtSep, [StringComparison]::Ordinal)
    if ($p -ge 0) { $b = $rest.Substring(0, $p); if (($b -ceq 'user') -or ($b -ceq 'agent')) { $e.By = $b; $rest = $rest.Substring($p + 3) } }
    if ($L -ceq 'D') {
        $p = $rest.LastIndexOf($script:WtArw, [StringComparison]::Ordinal)
        if (($p -ge 0) -and $script:WtHomeRe.IsMatch($rest.Substring($p + 3))) { $e.Home = $rest.Substring($p + 3); $rest = $rest.Substring(0, $p) }
    }
    $e.Ident = $d + [char]2 + $rest
    $sc = 0
    if ($e.By -ceq 'user') { $sc += 4 }
    if ($e.Home.Length -gt 0) { $sc += 2; if (-not ($e.Home -ceq 'task')) { $sc += 1 } }
    $e.Score = $sc
    return $e
}
function Write-WtBlanks($U) { while ($U.Nbk -gt 0) { $U.Out.Add(''); $U.Nbk-- } }
function Add-WtEmit($U, [string]$Id) { foreach ($x in $U.Rep[$Id]) { $U.Out.Add($x) }; [void]$U.Emitted.Add($Id) }
function Close-WtSection($U) {
    if ($U.Mode -ceq 'entry') {
        foreach ($id in $U.IdOrd) { if ((-not $U.Emitted.Contains($id)) -and $id.StartsWith($U.L, $script:WikiOrd)) { Add-WtEmit $U $id } }
        Write-WtBlanks $U
    } elseif ($U.Mode -ceq 'cp') {
        Write-WtBlanks $U
        $new = New-Object System.Collections.Generic.List[string]
        foreach ($b in $U.BrOrd) { if (-not $U.CpSeen.Contains($b)) { $new.Add($b) } }
        $arr = $new.ToArray()
        [Array]::Sort($arr, [StringComparer]::Ordinal)
        foreach ($b in $arr) { $U.Out.Add('### ' + $b); if ($U.CpBest.ContainsKey($b)) { $U.Out.Add($U.CpBest[$b]) }; $U.Out.Add(''); [void]$U.CpSeen.Add($b) }
    } elseif ($U.Mode -ceq 'lines') {
        for ($c = 1; $c -lt $U.Nc; $c++) {
            if (-not $U.Keep[$c]) { continue }
            $sk = [string]$c + [char]28 + $U.Sec
            if (-not $U.Sl.ContainsKey($sk)) { continue }
            foreach ($x in $U.Sl[$sk]) { if ($U.Pl.Add($U.Sec + [char]28 + $x)) { $U.Out.Add($x) } }
        }
        Write-WtBlanks $U
    }
    $U.Mode = ''
}

# --- The read view (_wt_view) --------------------------------------------------------------------

function Get-WtView([string]$Key, [string]$LocalFile) {
    # Sets $script:WtViewN, WtViewKind, WtViewWhere, WtViewUpd and WtViewLines; prints the notices.
    $copies = Get-WikiCopies ('_tasks/' + $Key + '.md') -All
    if ($null -eq $copies) { Exit-WikiInternal ('cannot read every copy of ' + $Key + ' (git''s message is above)') }
    $list = New-Object System.Collections.Generic.List[object]
    $want = ''
    if ($LocalFile) {
        $want = Get-WtAbs $Key
        $found = $false
        foreach ($c in @($copies)) { if (([string]$c.Kind -ceq 'worktree') -and ([string]$c.Where -ceq $want)) { $found = $true; break } }
        if (-not $found) { $list.Add([pscustomobject]@{ Kind = 'worktree'; Where = $want; Lines = (Read-WtLines $LocalFile) }) }
    }
    foreach ($c in @($copies)) { $list.Add([pscustomobject]@{ Kind = [string]$c.Kind; Where = [string]$c.Where; Lines = [string[]]@($c.Lines) }) }
    $script:WtViewN = $list.Count
    if ($list.Count -eq 0) { return }
    $mine = -1; $best = -1; $bu = ''
    for ($i = 0; $i -lt $list.Count; $i++) {
        $f = Get-WtFields $list[$i].Lines ''
        $list[$i] | Add-Member -NotePropertyName Fields -NotePropertyValue $f
        if (-not ($f.Fut -ceq '-')) { Write-WikiNotice 'task-future' ('record ' + $Key + ': the copy in ' + $list[$i].Kind + ' ' + $list[$i].Where + ' holds a stamp in the future (' + $f.Fut + '); it is ignored when choosing the newest copy') }
        if ($want -and ($list[$i].Kind -ceq 'worktree') -and ($list[$i].Where -ceq $want) -and ($mine -lt 0)) { $mine = $i }
        if (($best -lt 0) -or ([string]::CompareOrdinal($f.Updated, $bu) -gt 0)) { $best = $i; $bu = $f.Updated }
    }
    $p = $best
    if ($mine -ge 0) { $p = $mine }
    $script:WtViewKind = $list[$p].Kind; $script:WtViewWhere = $list[$p].Where; $script:WtViewUpd = $list[$p].Fields.Updated
    $ord = New-Object System.Collections.Generic.List[object]
    $ord.Add($list[$p])
    for ($i = 0; $i -lt $list.Count; $i++) { if ($i -ne $p) { $ord.Add($list[$i]) } }
    $un = Get-WtUnion $ord.ToArray() $Key
    $script:WtViewLines = $un.Lines
    foreach ($n in $un.Notes) { Write-WikiNotice $n[0] $n[1] }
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
    foreach ($fi in (New-Object IO.DirectoryInfo $dir).GetFiles('*.md')) {
        if (([int]$fi.Attributes -band [int][IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
        if (-not $fi.Name.EndsWith('.md', $script:WikiOrd)) { continue }
        $n = $fi.Name.Substring(0, $fi.Name.Length - 3)
        if (-not (Test-WtKey $n)) { continue }
        $x = Get-WtFields (Read-WtLines $fi.FullName) $Cur
        $t = $tracked.Contains($script:WikiTopRel + '/_tasks/' + $n + '.md')
        $x | Add-Member -NotePropertyName Name -NotePropertyValue $n
        $x | Add-Member -NotePropertyName Tracked -NotePropertyValue $t
        $rows.Add($x)
    }
    return ,($rows.ToArray())
}

function Write-WtCandidates($Rows, [string]$Me) {
    $c = New-Object System.Collections.Generic.List[object]
    foreach ($x in $Rows) {
        $live = ($x.Status -ceq 'active') -or ($x.Status -ceq 'paused')
        if (($x.HasB -eq 1) -or ((-not $x.Tracked) -and $live) -or ($live -and $Me -and ($x.Owner -ceq $Me))) { $c.Add($x) }
    }
    $arr = $c.ToArray()
    [Array]::Sort($arr, [Comparison[object]]{ param($a, $b)
        $r = [string]::CompareOrdinal([string]$b.Updated, [string]$a.Updated)
        if ($r -ne 0) { return $r }
        return [string]::CompareOrdinal([string]$a.Name, [string]$b.Name) })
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
    $chg = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    if ($script:WtTaskBr -and $script:WikiHeadBase -and $script:WikiTopRel) {
        $r = Invoke-WikiTopGit @('diff', '--name-only', '--no-renames', ($script:WikiHeadBase + '...HEAD'), '--', ($script:WikiTopRel + '/_tasks/'))
        if ($r.ExitCode -ne 0) { Write-WikiGitErr $r; Exit-WikiInternal 'git diff failed (the records changed on this branch since its base)' }
        foreach ($l in (Get-WikiTextLines $r.Out)) { [void]$chg.Add($l) }
    }
    $r1 = @(); $r1b = @(); $r2 = @(); $r3 = @()
    foreach ($x in $rows) {
        $live = ($x.Status -ceq 'active') -or ($x.Status -ceq 'paused')
        $mine = [bool]$me -and ($x.Owner -ceq $me)
        if ($script:WtBranch -and ($x.HasB -eq 1) -and $live) { $r1 += $x.Name }
        if ($script:WtTaskBr -and $live -and $mine -and $chg.Contains($script:WikiTopRel + '/_tasks/' + $x.Name + '.md')) { $r1b += $x.Name }
        if ($script:WtTaskBr -and (-not $x.Tracked) -and $live -and $mine -and ($x.NB -eq 0)) { $r2 += $x.Name }
        if ((-not $script:WtTaskBr) -and (-not $x.Tracked) -and $live -and $mine) { $r3 += $x.Name }
    }
    $pick = $null; $how = 'none'; $n = ''
    if ($r1.Count -eq 1) { $pick = $r1[0] }
    elseif ($r1.Count -gt 1) { $how = 'many1'; $n = [string]$r1.Count }
    elseif ($script:WtTaskBr) {
        if ($r1b.Count -eq 1) { $pick = $r1b[0] }
        elseif ($r1b.Count -gt 1) { $how = 'many1b'; $n = [string]::Join(', ', [string[]]$r1b) }
        elseif ($r2.Count -eq 1) { $pick = $r2[0] }
        elseif ($r2.Count -gt 1) { $how = 'many2'; $n = [string]$r2.Count }
    }
    else { if ($r3.Count -eq 1) { $pick = $r3[0] } elseif ($r3.Count -gt 1) { $how = 'many3'; $n = [string]$r3.Count } }
    if ($null -ne $pick) {
        $script:WtKey = $pick
        $script:WtFile = [IO.Path]::Combine([IO.Path]::Combine($script:WikiDir, '_tasks'), $pick + '.md')
        return
    }
    if ($script:WtBranch) { $where = 'branch ' + (ConvertTo-WikiSafe $script:WtBranch) } else { $where = 'a detached HEAD' }
    $cands = 'Candidates (key ' + $script:WtDot + ' status ' + $script:WtDot + ' branch ' + $script:WtDot + ' updated):'
    if ($how -ceq 'many1') { Write-WikiErr ('task: which record? ' + $n + ' active or paused records have a Continue Point block for ' + $where + '. Pass --task <key>. ' + $cands) }
    elseif ($how -ceq 'many1b') { Write-WikiErr ('task: which record? records of yours changed on ' + $where + ' since its base: ' + $n + '. Pass --task <key>. ' + $cands) }
    elseif (($how -ceq 'many2') -or ($how -ceq 'many3')) { Write-WikiErr ('task: which record? ' + $n + ' untracked active or paused records of yours are in this checkout. Pass --task <key>. ' + $cands) }
    elseif (-not $me) { Write-WikiErr ('task: no record for ' + $where + ' in this checkout, and sumela.devKey is not set, so no record counts as yours. Pass --task <key> (task list shows the keys), or set the key: git config --local sumela.devKey <key>. ' + $cands) }
    else { Write-WikiErr ('task: no record for ' + $where + ' in this checkout. Pass --task <key> (task list --mine shows yours; task attach --task <key> brings one here), or create one with task new. ' + $cands) }
    Write-WtCandidates $rows $me
    exit 3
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
    $bs = [string][char]92
    foreach ($ch in $s.ToCharArray()) {
        $c = [int]$ch
        if ($c -eq 92) { [void]$sb.Append($bs + $bs) }
        elseif ($c -eq 34) { [void]$sb.Append($bs + '"') }
        elseif ($c -lt 32) { [void]$sb.Append($bs + 'u' + $c.ToString('x4', [Globalization.CultureInfo]::InvariantCulture)) }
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
    $unRe = New-Object Regex ('\A- R[0-9]+ ' + $D + ' [^ ]+ ' + $D + ' agent ' + $D + ' ')
    $liftRe = New-Object Regex ('~~ ' + $script:WtDash + ' lifted ([0-9]{4}-[0-9]{2}-[0-9]{2})')
    $inR = New-Object Regex ('\A- R[0-9]+ ' + $D + ' ')
    $inD = New-Object Regex ('\A- D[0-9]+ ' + $D + ' ')
    $inQ = New-Object Regex ('\A- Q[0-9]+ ' + $D + ' ')
    $inN = New-Object Regex ('\A- N[0-9]+ ' + $D + ' ')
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
            if ($inR.IsMatch($s)) { $ri.Add($s); $rid.Add((IdOf $s)); if ($unRe.IsMatch($s)) { $un.Add((IdOf $s)) }; continue }
            if ($s -cmatch '\A- ~~R[0-9]+([ ~]|\z)') {
                $rs.Add($s); $lid.Add((IdOf $s))
                $m = $liftRe.Match($s)
                if ($m.Success -and ([string]::CompareOrdinal($m.Groups[1].Value, $Cutoff) -ge 0)) { $rr.Add($s) }
                continue
            }
        }
        if ($sec -ceq '## Task Decisions') {
            if ($inD.IsMatch($s)) { $di.Add($s); $did.Add((IdOf $s)); continue }
            if ($s -cmatch '\A- ~~D[0-9]+([ ~]|\z)') { $sup.Add((IdOf $s)); continue }
        }
        if (($sec -ceq '## Open Questions') -and $inQ.IsMatch($s)) { $qi.Add($s); $qid.Add((IdOf $s)); continue }
        if (($sec -ceq '## Agent Notes') -and $inN.IsMatch($s)) { $ni.Add($s); $nid.Add((IdOf $s)); continue }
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
        MLines $ri ('None in force (record ' + $Rel + ')')
        foreach ($x in $rr) { P $x }
        if (($rs.Count - $rr.Count) -gt 0) { P ('+' + ($rs.Count - $rr.Count) + ' lifted earlier (read ' + $Rel + ')') }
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
    $file = $null
    if ($Task) {
        $script:WtKey = $Task
        $here = [IO.Path]::Combine([IO.Path]::Combine($script:WikiDir, '_tasks'), $Task + '.md')
        if (Test-WikiRegularFile $here) { $file = $here }
    } else {
        Resolve-WtRecord
        $file = $script:WtFile
    }
    Get-WtView $script:WtKey $file
    if ($script:WtViewN -eq 0) { Exit-WikiRefuse ('task show: no record ' + $script:WtKey + ' (looked in this checkout, its worktrees, the bases and every unmerged ref)') }
    $rel = Get-WtRel $script:WtKey
    if ($file) { $abs = Get-WtAbs $script:WtKey }
    elseif ($script:WtViewKind -ceq 'worktree') { $abs = $script:WtViewWhere }
    else { $abs = $script:WtViewWhere + ':' + $rel }
    $rec = [int](Get-WikiBudget 'wiki-record' 'task')
    $cut = [DateTime]::UtcNow.AddDays(-7).ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
    $text = Get-WtShowText $script:WtViewLines $Mode $script:WtKey $rel $abs (Get-WtToolPath) $cut $script:WtViewUpd
    Write-WtCapped $text ($rec + 4000) ('read ' + $rel)
    return 0
}

# --- list ---------------------------------------------------------------------------------------

# Get-WtListSources: the sources of list, in the bash twin's order and with its policies
# (_wt_wt_records, _wt_ref_records, _wt_visible): one git ls-files -s -m -o -t per worktree (a clean
# tracked file is its index blob; a modified, untracked or otherwise tagged one is read from disk),
# one rev-parse and one path-limited diff-tree --stdin for the candidate refs, one cat-file --batch
# for the distinct blobs; a key-shaped name only, a (name, blob) once, a file only when regular.
# Each: Key, Where, Fields.
# Invoke-WtGitEach <dirs> <args>: git -C <dir> <args> for each dir, all at once (Invoke-WikiGitRaw's
# settings: a hook's GIT_* and GIT_CONFIG cleared, GIT_NO_LAZY_FETCH=1, literal pathspecs, hooks and
# the fsmonitor off, core.quotepath=off); one result per dir, in order: ExitCode, Out (UTF-8 text),
# Err (lines).
function Invoke-WtGitEach([string[]]$Dirs, [string[]]$GitArgs) {
    if ($null -eq $script:WikiGitExe) {
        $g = @(Get-Command git -CommandType Application -ErrorAction SilentlyContinue)
        if ($g.Count -eq 0) { Exit-WikiInternal 'git is not on PATH' }
        $script:WikiGitExe = $g[0].Path
    }
    $procs = New-Object System.Collections.Generic.List[object]
    foreach ($d in $Dirs) {
        $all = @('-C', $d, '-c', 'core.quotepath=off', '-c', 'core.hooksPath=/dev/null/sumela-wiki-no-hooks', '-c', 'core.fsmonitor=false') + @($GitArgs)
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $script:WikiGitExe
        if ($null -ne $psi.PSObject.Properties['ArgumentList']) { foreach ($x in $all) { $psi.ArgumentList.Add([string]$x) } }
        else { $psi.Arguments = [string]::Join(' ', @($all | ForEach-Object { ConvertTo-WikiArgText ([string]$_) })) }
        $psi.UseShellExecute = $false
        $psi.RedirectStandardInput = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.StandardOutputEncoding = $script:WikiUtf8
        $psi.StandardErrorEncoding = $script:WikiUtf8
        $psi.WorkingDirectory = (Get-Location -PSProvider FileSystem).ProviderPath
        foreach ($n in @('GIT_DIR', 'GIT_WORK_TREE', 'GIT_COMMON_DIR', 'GIT_INDEX_FILE', 'GIT_PREFIX', 'GIT_CONFIG')) {
            if ($psi.EnvironmentVariables.ContainsKey($n)) { $psi.EnvironmentVariables.Remove($n) }
        }
        $psi.EnvironmentVariables['GIT_NO_LAZY_FETCH'] = '1'
        $psi.EnvironmentVariables['GIT_LITERAL_PATHSPECS'] = '1'
        try { $pr = [Diagnostics.Process]::Start($psi) } catch { Exit-WikiInternal ('cannot start git: ' + $_.Exception.Message) }
        $pr.StandardInput.Close()
        $procs.Add([pscustomobject]@{ P = $pr; O = $pr.StandardOutput.ReadToEndAsync(); E = $pr.StandardError.ReadToEndAsync() })
    }
    $res = New-Object System.Collections.Generic.List[object]
    foreach ($x in $procs) {
        $x.P.WaitForExit()
        $errLines = New-Object System.Collections.Generic.List[string]
        foreach ($l in ([string]$x.E.Result).Split([char]10)) { $t = $l.TrimEnd([char]13); if ($t.Length -gt 0) { $errLines.Add($t) } }
        $out = ([string]$x.O.Result).Replace([string][char]13 + [string][char]10, [string][char]10).TrimEnd([char]10)
        $res.Add([pscustomobject]@{ ExitCode = $x.P.ExitCode; Out = $out; Err = $errLines.ToArray() })
        $x.P.Dispose()
    }
    return ,($res.ToArray())
}

function Get-WtListSources([string[]]$Cands) {
    $rows = New-Object System.Collections.Generic.List[object]
    $need = New-Object System.Collections.Generic.List[string]
    # a (name, blob) an earlier source gave is dropped here already (the bash twin drops it when it
    # numbers the sources: the same rows survive, in the same order)
    $done = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    $wl = Invoke-WikiTopGit @('worktree', 'list', '--porcelain')
    if ($wl.ExitCode -ne 0) { Write-WikiGitErr $wl; Exit-WikiInternal 'git worktree list failed' }
    $wts = New-Object System.Collections.Generic.List[string]
    $p = $null
    foreach ($l in (Get-WikiTextLines $wl.Out)) {
        if ($l.StartsWith('worktree ', $script:WikiOrd)) { if ($null -ne $p) { $wts.Add($p) }; $p = $l.Substring(9); continue }
        if ($l -ceq 'bare') { $p = $null }
    }
    if ($null -ne $p) { $wts.Add($p) }
    if (-not $script:WikiTopRel) {
        $dir = [IO.Path]::Combine($script:WikiDir, '_tasks')
        if ([IO.Directory]::Exists($dir)) {
            foreach ($fi in (New-Object IO.DirectoryInfo $dir).GetFiles('*.md')) {
                $rows.Add([pscustomobject]@{ Name = $fi.Name; Blob = ''; File = $fi.FullName; Where = ('worktree ' + $script:WikiTop) })
            }
        }
    } else {
        $pre = $script:WikiTopRel + '/_tasks/'
        $lsWts = New-Object System.Collections.Generic.List[string]
        foreach ($wt in $wts) {
            $d = $wt + '/' + $script:WikiTopRel + '/_tasks'
            if (-not [IO.Directory]::Exists($d)) { continue }
            if ((([int](New-Object IO.DirectoryInfo $d).Attributes) -band [int][IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
            $lsWts.Add($wt)
        }
        $lsOut = Invoke-WtGitEach $lsWts.ToArray() @('ls-files', '-s', '-m', '-o', '-t', '--', $pre)
        for ($w = 0; $w -lt $lsWts.Count; $w++) {
            $wt = $lsWts[$w]; $r = $lsOut[$w]
            if ($r.ExitCode -ne 0) { Write-WikiGitErr $r; Write-WikiErr ('git ls-files failed in ' + (ConvertTo-WikiSafe $wt)); Exit-WikiInternal 'listing the task records failed' }
            $ord = New-Object System.Collections.Generic.List[string]
            $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
            $hb = @{}; $hm = @{}; $odd = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
            $hb = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal)
            $hm = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal)
            foreach ($l in (Get-WikiTextLines $r.Out)) {
                if ($l.Length -lt 2) { continue }
                $tag = $l.Substring(0, 1); $rest = $l.Substring(2)
                if ($tag -ceq '?') { $q = $rest; $t = -1 } else { $t = $rest.IndexOf([char]9); if ($t -lt 0) { continue }; $q = $rest.Substring($t + 1) }
                if ($seen.Add($q)) { $ord.Add($q) }
                if ($tag -ceq 'H') { $m = $rest.Substring(0, $t).Split(' '); $hm[$q] = $m[0]; $hb[$q] = $m[1] } else { [void]$odd.Add($q) }
            }
            foreach ($q in $ord) {
                if (-not $q.StartsWith($pre, $script:WikiOrd)) { continue }
                $nm = $q.Substring($pre.Length)
                if ($nm.IndexOf('/') -ge 0) { continue }
                if ($hb.ContainsKey($q) -and -not $odd.Contains($q)) {
                    if ((($hm[$q] -ceq '100644') -or ($hm[$q] -ceq '100755')) -and $done.Add($nm + [char]28 + $hb[$q])) { $rows.Add([pscustomobject]@{ Name = $nm; Blob = $hb[$q]; File = ''; Where = ('worktree ' + $wt) }); $need.Add($hb[$q]) }
                } else {
                    $rows.Add([pscustomobject]@{ Name = $nm; Blob = ''; File = ($wt + '/' + $q); Where = ('worktree ' + $wt) })
                }
            }
        }
        if (@($Cands).Count -gt 0) {
            $args2 = New-Object System.Collections.Generic.List[string]
            $args2.Add('rev-parse')
            foreach ($c in $Cands) { $args2.Add($c + '^{tree}') }
            $r = Invoke-WikiTopGit $args2.ToArray()
            if ($r.ExitCode -ne 0) { Write-WikiGitErr $r; Write-WikiErr 'git rev-parse failed (the candidate refs'' trees)'; Exit-WikiInternal 'listing the task records failed' }
            $trees = Get-WikiTextLines $r.Out
            $e = '4b825dc642cb6eb9a060e54bf8d69288fbee4904'
            if (($trees.Length -gt 0) -and ($trees[0].Length -eq 64)) { $e = '6ef19b41225c5369f1c104d45d8d85efa9b057b53b14b4b9b939dd74decc5321' }
            $sb = New-Object System.Text.StringBuilder
            $seenT = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
            $first = ''
            foreach ($t in $trees) {
                if ($t.Length -gt 0 -and $seenT.Add($t)) {
                    if (-not $first) { $first = $t; [void]$sb.Append($e).Append(' ').Append($t).Append([char]10) }
                    else { [void]$sb.Append($first).Append(' ').Append($t).Append([char]10) }
                }
            }
            $r = Invoke-WikiGitRaw @('diff-tree', '--stdin', '-r', '--raw', '--no-relative', '--', $pre) $sb.ToString()
            if (@($r.Err).Count -gt 0) { Write-WikiGitErr $r }
            if ($r.ExitCode -ne 0) { Write-WikiErr 'git diff-tree failed (the candidate refs'' records)'; Exit-WikiInternal 'listing the task records failed' }
            $byTree = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal)
            $t = ''
            foreach ($l in $script:WikiUtf8.GetString($r.Out).Split([char]10)) {
                if ($l -cmatch '\A[0-9a-f]+ [0-9a-f]+\z') { $t = $l.Split(' ')[1]; continue }
                if (-not $l.StartsWith(':', $script:WikiOrd)) { continue }
                $tab = $l.IndexOf([char]9)
                if ($tab -lt 0) { continue }
                $q = $l.Substring($tab + 1)
                if (-not $q.StartsWith($pre, $script:WikiOrd)) { continue }
                $nm = $q.Substring($pre.Length)
                if ($nm.IndexOf('/') -ge 0) { continue }
                $m = $l.Substring(0, $tab).Split(' ')
                if (-not (($m[1] -ceq '100644') -or ($m[1] -ceq '100755'))) { continue }
                if (-not $byTree.ContainsKey($t)) { $byTree[$t] = New-Object System.Collections.Generic.List[object] }
                $byTree[$t].Add(@($m[3], $nm)); $need.Add($m[3])
            }
            for ($i = 0; $i -lt @($Cands).Count; $i++) {
                if ($i -ge $trees.Length) { break }
                if (-not $byTree.ContainsKey($trees[$i])) { continue }
                foreach ($x in $byTree[$trees[$i]]) { if ($done.Add($x[1] + [char]28 + $x[0])) { $rows.Add([pscustomobject]@{ Name = $x[1]; Blob = $x[0]; File = ''; Where = ('ref ' + $Cands[$i]) }) } }
            }
        }
    }
    # the distinct blobs, one cat-file --batch
    $bytes = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal)
    if ($need.Count -gt 0) {
        $sb = New-Object System.Text.StringBuilder
        $seenB = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
        foreach ($x in $need) { if ($seenB.Add($x)) { [void]$sb.Append($x).Append([char]10) } }
        $r = Invoke-WikiGitRaw @('cat-file', '--batch=%(objectname) %(objecttype) %(objectsize)') $sb.ToString()
        if (@($r.Err).Count -gt 0) { Write-WikiGitErr $r }
        if ($r.ExitCode -ne 0) { Exit-WikiInternal 'listing the task records failed' }
        $data = $r.Out; $pos = 0
        while ($pos -lt $data.Length) {
            $k = [Array]::IndexOf($data, [byte]10, $pos)
            if ($k -lt 0) { break }
            $head = $script:WikiUtf8.GetString($data, $pos, $k - $pos)
            $pos = $k + 1
            $m = [regex]::Match($head, '\A([0-9a-f]+) ([a-z]+) ([0-9]+)\z')
            if (-not $m.Success) {
                if ($head.EndsWith(' missing', $script:WikiOrd)) {
                    Write-WikiErr 'cannot read every task record: a blob was never fetched into this partial clone (the tool never fetches; git fetch brings it)'
                    Exit-WikiInternal 'listing the task records failed'
                }
                continue
            }
            $size = [int]$m.Groups[3].Value
            $bytes[$m.Groups[1].Value] = Get-WtSlice $data $pos ([Math]::Min($size, $data.Length - $pos))
            $pos += $size + 1
        }
    }
    # numbering: a key-shaped name, a (name, blob) once, a regular file
    $out = New-Object System.Collections.Generic.List[object]
    $blobFields = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal)
    foreach ($x in $rows) {
        if (-not $x.Name.EndsWith('.md', $script:WikiOrd)) { continue }
        $k = $x.Name.Substring(0, $x.Name.Length - 3)
        if (-not (Test-WtKey $k)) { continue }
        if ($x.Blob) {
            if (-not $blobFields.ContainsKey($x.Blob)) {
                $bb = [byte[]]@()
                if ($bytes.ContainsKey($x.Blob)) { $bb = $bytes[$x.Blob] }
                $blobFields[$x.Blob] = Get-WtFields (ConvertTo-WtLines $bb) ''
            }
            $f = $blobFields[$x.Blob]
        } else {
            if (-not (Test-WikiRegularFile $x.File)) { continue }
            $f = Get-WtBytesFields ([IO.File]::ReadAllBytes($x.File))
        }
        $out.Add([pscustomobject]@{ Key = $k; Where = $x.Where; Fields = $f })
    }
    return ,($out.ToArray())
}

function Invoke-WtList([bool]$Mine, [string]$Status, [int]$Skip) {
    Assert-WtGit
    [void](Get-WikiRT)
    $me = Get-WtMe
    if ($Mine -and (-not $me)) { Exit-WikiRefuse 'task list --mine: sumela.devKey is not set, so no record counts as yours: git config --local sumela.devKey <key>' }
    $cands = Get-WikiCandidateRefs
    if ($null -eq $cands) { Exit-WikiInternal 'cannot list the candidate refs (git''s message is above)' }
    $src = Get-WtListSources ([string[]]@($cands))
    # per key, the newest copy (ties: the first source)
    $best = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal)
    foreach ($x in $src) {
        if ((-not $best.ContainsKey($x.Key)) -or ([string]::CompareOrdinal($x.Fields.Updated, $best[$x.Key].Fields.Updated) -gt 0)) { $best[$x.Key] = $x }
    }
    $arr = @($best.Values)
    [Array]::Sort($arr, [Comparison[object]]{ param($a, $b)
        $c = [string]::CompareOrdinal([string]$b.Fields.Updated, [string]$a.Fields.Updated)
        if ($c -ne 0) { return $c }
        return [string]::CompareOrdinal([string]$a.Key, [string]$b.Key) })
    $Dt = ' ' + $script:WtDot + ' '
    $lines = New-Object System.Collections.Generic.List[string]
    $seen = 0
    foreach ($x in $arr) {
        $fl = $x.Fields
        if ($Mine -and -not ($fl.Owner -ceq $me)) { continue }
        if ($Status -and -not ($fl.Status -ceq $Status)) { continue }
        $seen++
        if ($seen -le $Skip) { continue }
        $t = $script:WikiUtf8.GetString((Get-WikiUtf8Cut ($script:WikiUtf8.GetBytes($fl.Title)) 80))
        $lines.Add($x.Key + $Dt + $fl.Status + $Dt + $fl.Owner + $Dt + $fl.Branches + $Dt + $fl.Updated + $Dt + $x.Where + $Dt + $t)
    }
    $cap = [int](Get-WikiBudget 'wiki-record' 'task')
    $hint = 'task list'
    if ($Mine) { $hint += ' --mine' }
    if ($Status) { $hint += ' --status ' + $Status }
    $mk = { param([int]$left, [int]$at) return ('[cut: +' + $left + ' lines ' + $script:WtDash + ' ' + $hint + ' --skip ' + $at + ']') }
    $size = 0
    foreach ($l in $lines) { $size += $script:WikiUtf8.GetByteCount($l) + 1 }
    $sb = New-Object System.Text.StringBuilder
    $n = $lines.Count
    if ($size -le $cap) {
        foreach ($l in $lines) { [void]$sb.Append($l).Append([char]10) }
    } else {
        $k = 0; $used = 0
        while (($k -lt $n) -and (($used + $script:WikiUtf8.GetByteCount($lines[$k]) + 1 + $script:WikiUtf8.GetByteCount((& $mk ($n - $k - 1) ($Skip + $k + 1))) + 1) -le $cap)) {
            $used += $script:WikiUtf8.GetByteCount($lines[$k]) + 1; $k++
        }
        for ($i = 0; $i -lt $k; $i++) { [void]$sb.Append($lines[$i]).Append([char]10) }
        [void]$sb.Append((& $mk ($n - $k) ($Skip + $k))).Append([char]10)
    }
    Write-WikiOut $sb.ToString()
    return 0
}

# --- Entry point ---------------------------------------------------------------------------------

function Invoke-WikiTask([string[]]$Arguments) {
    $a = @($Arguments)
    $toBash = $true
    $task = ''; $mode = 'default'; $mine = $false; $status = ''; $skip = 0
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
                if ($x -ceq '--mine') { $mine = $true }
                elseif (($x -ceq '--status') -and ($i + 1 -lt $a.Count) -and ([string]$a[$i + 1] -cmatch '\A(active|paused|done|abandoned)\z')) { $status = [string]$a[$i + 1]; $i++ }
                elseif (($x -ceq '--skip') -and ($i + 1 -lt $a.Count) -and ([string]$a[$i + 1] -cmatch '\A[0-9]{1,6}\z')) { $skip = [int]$a[$i + 1]; $i++ }
                else { $toBash = $true; break }       # --legacy-pending, "--", -C, anything else
            }
            $i++
        }
        if (($cmd -ceq 'list') -and $task) { $toBash = $true }
    }
    if ($toBash) { return (Invoke-WikiBash (@('task') + $a)) }
    if ($a[0] -ceq 'show') { return (Invoke-WtShow $task $mode) }
    return (Invoke-WtList $mine $status $skip)
}
