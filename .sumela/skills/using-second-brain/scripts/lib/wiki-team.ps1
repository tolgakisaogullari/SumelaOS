# lib/wiki-team.ps1 - sumela-wiki.ps1 team (R1-20), twin of lib/wiki-team.sh, which documents the
# focus file, every command, the claims, the team view and the exit codes. Dot-sourced by the
# dispatcher.
#   - show is a full twin: the same stdout, stderr and exit code, byte for byte, and the same cache
#     file (.sumela/.wiki/team-cache.tsv: either twin reads what the other wrote). Its parse is
#     lib/wiki-task.ps1's Get-WtFields (the twin of _WT_AWK_FIELDS) plus Get-WtmRow (the twin of
#     _WTM_AWK_PARSE); Get-WtmView is _WTM_AWK_VIEW, line for line.
#   - key, focus, and any malformed show invocation (a usage error) run sumela-wiki.sh through Git
#     Bash (Invoke-WikiBash; never bash from PATH on Windows) [RU-I9]: the writes, their lock and
#     their messages exist once, in bash.
# Strings compare ordinally, and where bash compares UTF-8 bytes (a path, a stamp), by code point
# (Compare-WtmCp: the order of UTF-8 bytes); output goes through Write-WikiOut/Write-WikiBytes, LF
# only. Keep this file ASCII-only: Windows PowerShell 5.1 reads a script without a BOM as ANSI.

. ([IO.Path]::Combine($script:WikiToolDir, 'lib/wiki-task.ps1'))

$script:WtmDot = [string][char]0x00B7
$script:WtmMd = [string][char]0x2014
$script:WtmTab = [string][char]9
$script:WtmKeyRe = New-Object Regex '\A[a-z0-9][a-z0-9-]*\z'
$script:WtmTaskRe = New-Object Regex '\A[0-9]{4}-[0-9]{2}-[0-9]{2}-[a-z0-9][a-z0-9-]*\.md\z'
$script:WtmTeamRe = New-Object Regex '\A[a-z0-9][a-z0-9-]*\.md\z'
$script:WtmStampRe = New-Object Regex '\A[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z\z'
$script:WtmSurr = New-Object Regex '[\uD800-\uDFFF]'
$script:WtmCpHead = New-Object Regex ('\A- [^ ]+ ' + [char]0x00B7 + ' ')
$script:WtmCk = ' ' + [char]0x00B7 + ' checkpoint: '
$script:WtmHdrRe = New-Object Regex '\A[0-9a-f]+ [0-9a-f]+\z'

function Test-WtmKey([string]$K) { return ($script:WtmKeyRe.IsMatch($K) -and ($K.Length -le 40)) }
function New-WtmSet { return ,(New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)) }
function New-WtmMap { return ,(New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal)) }

function Compare-WtmCp([string]$A, [string]$B) {
    # the order of the strings' UTF-8 bytes (bash's LC_ALL=C compare): by code point; UTF-16's
    # ordinal order differs only where a surrogate meets U+E000-U+FFFF
    if ((-not $script:WtmSurr.IsMatch($A)) -and (-not $script:WtmSurr.IsMatch($B))) { return [string]::CompareOrdinal($A, $B) }
    $n = [Math]::Min($A.Length, $B.Length)
    for ($i = 0; $i -lt $n; $i++) {
        $x = [int]$A[$i]; $y = [int]$B[$i]
        if ($x -eq $y) { continue }
        if (($x -ge 0xD800) -and ($x -le 0xDFFF) -and ($y -ge 0xE000)) { return 1 }
        if (($y -ge 0xD800) -and ($y -le 0xDFFF) -and ($x -ge 0xE000)) { return -1 }
        return ($x - $y)
    }
    return ($A.Length - $B.Length)
}
function Get-WtmCut([string]$S, [int]$N) { return $script:WikiUtf8.GetString((Get-WikiUtf8Cut ($script:WikiUtf8.GetBytes($S)) $N)) }
function Get-WtmCx([string]$S, [int]$N) { return (Get-WtmCut (ConvertTo-WtSan $S) $N) }
function Get-WtmIso([long]$E) {
    return (New-Object DateTime 1970, 1, 1, 0, 0, 0, ([DateTimeKind]::Utc)).AddSeconds($E).ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", [Globalization.CultureInfo]::InvariantCulture)
}
function Get-WtmFmv([string]$S) {
    $i = $S.IndexOf(':')
    if ($i -lt 0) { $v = '' } else { $v = $S.Substring($i + 1).TrimStart(' ', [char]9) }
    return $v.TrimEnd(' ', [char]9)
}
function Get-WtmFmKey([string]$S) { $i = $S.IndexOf(':'); if ($i -lt 0) { return $S }; return $S.Substring(0, $i) }
function Get-WtmTabx([string]$S) { return $S.Replace($script:WtmTab, [string][char]1) }
function Get-WtmShort([string]$R) {
    if ($R.StartsWith('refs/remotes/', $script:WikiOrd)) { return $R.Substring(13) }
    if ($R.StartsWith('refs/heads/', $script:WikiOrd)) { return $R.Substring(11) }
    return $R
}

# kindof (_WTM_AWK_NAMES): T for <prefix>_tasks/<key>.md, F for <prefix>_team/<dev-key>.md, '' else
function Get-WtmKind([string]$P, [string]$Pre) {
    if (-not $P.StartsWith($Pre, $script:WikiOrd)) { return '' }
    $r = $P.Substring($Pre.Length)
    if ($r.StartsWith('_tasks/', $script:WikiOrd)) { $n = $r.Substring(7); if ($script:WtmTaskRe.IsMatch($n) -and ($n.Length -le 63)) { return 'T' }; return '' }
    if ($r.StartsWith('_team/', $script:WikiOrd)) { $n = $r.Substring(6); if ($script:WtmTeamRe.IsMatch($n) -and ($n.Length -le 43)) { return 'F' }; return '' }
    return ''
}
function Get-WtmName([string]$P) { $n = $P.Substring($P.LastIndexOf('/') + 1); if ($n.EndsWith('.md', $script:WikiOrd)) { $n = $n.Substring(0, $n.Length - 3) }; return $n }

# --- The parse (_WTM_AWK_PARSE) ------------------------------------------------------------------

function Get-WtmRow([string]$Kind, [string]$Meta, [string[]]$Lines) {
    $t = $script:WtmTab
    if ($Kind -ceq 'T') {
        $f = Get-WtFields $Lines ''
        foreach ($v in @($f.Key, $f.Status, $f.Owner, $f.Updated, $f.Fut)) { if ($v.Contains($t)) { return ('X' + $t + $Meta) } }
        $cr = ''; $fm = $false; $ln = 0; $sec = ''; $seen = New-WtmSet; $bst = ''; $bbr = ''; $bnx = ''; $br = ''
        foreach ($s in $Lines) {
            $ln++
            if (($ln -eq 1) -and ($s -ceq '---')) { $fm = $true; continue }
            if ($fm) {
                if ($s -ceq '---') { $fm = $false; continue }
                $k = Get-WtmFmKey $s
                if (-not $seen.Add($k)) { continue }
                if ($k -ceq 'created') { $cr = Get-WtmFmv $s }
                continue
            }
            if ($s.StartsWith('## ', $script:WikiOrd)) { $sec = $s; continue }
            if (-not ($sec -ceq '## Continue Point')) { continue }
            if ($s.StartsWith('### ', $script:WikiOrd)) { $br = $s.Substring(4); continue }
            if ($script:WtStampRe.IsMatch($s)) {
                $b = $script:WikiUtf8.GetBytes($s)
                $st = $script:WikiUtf8.GetString($b, 2, [Math]::Min(20, $b.Length - 2))
                if ($script:WtNow1 -and ((Compare-WtmCp $st $script:WtNow1) -gt 0)) { continue }
                if (($bst.Length -eq 0) -or ((Compare-WtmCp $st $bst) -gt 0)) {
                    $bst = $st; $bbr = $br
                    $nx = $script:WtmCpHead.Replace($s, '', 1)
                    $p = $nx.LastIndexOf($script:WtmCk, $script:WikiOrd)
                    if ($p -ge 0) { $nx = $nx.Substring(0, $p) }
                    $bnx = $nx
                }
            }
        }
        if ($bst.Length -eq 0) { $cs = '-'; $cb = '-'; $cn = '-' } else { $cs = Get-WtmTabx $bst; $cb = Get-WtmTabx $bbr; $cn = Get-WtmTabx $bnx }
        return ('T' + $t + $Meta + $t + $f.Status + $t + $f.Owner + $t + $f.Updated + $t + $f.Title + $t + (Get-WtmTabx $cr) + $t + $cs + $t + $cb + $t + $cn + $t + $f.Fut)
    }
    $dk = ''; $up = ''; $l1 = ''; $l2 = ''; $nl = 0; $fm = $false; $ln = 0; $sec = ''; $fut = '-'; $hu = $false; $seen = New-WtmSet
    foreach ($s in $Lines) {
        $ln++
        if (($ln -eq 1) -and ($s -ceq '---')) { $fm = $true; continue }
        if ($fm) {
            if ($s -ceq '---') { $fm = $false; continue }
            $k = Get-WtmFmKey $s
            if (-not $seen.Add($k)) { continue }
            if ($k -ceq 'developer_key') { $dk = Get-WtmFmv $s }
            continue
        }
        if ($s.StartsWith('## ', $script:WikiOrd)) { $sec = $s; continue }
        if (-not ($sec -ceq '## Focus')) { continue }
        if ($s.StartsWith('- ', $script:WikiOrd) -and ($nl -lt 2)) { $nl++; if ($nl -eq 1) { $l1 = $s.Substring(2) } else { $l2 = $s.Substring(2) }; continue }
        if ((-not $hu) -and $s.StartsWith('updated:', $script:WikiOrd)) { $hu = $true; $up = Get-WtmFmv $s }
    }
    if (-not $script:WtmStampRe.IsMatch($up)) { $up = '-' }
    elseif ($script:WtNow1 -and ([string]::CompareOrdinal($up, $script:WtNow1) -gt 0)) { $fut = $up; $up = '-' }
    return ('F' + $t + $Meta + $t + (Get-WtmTabx $dk) + $t + $up + $t + (Get-WtmTabx $l1) + $t + (Get-WtmTabx $l2) + $t + $fut)
}

# Get-WtmBlobs <ids>: the distinct blobs' bytes, one cat-file --batch (_wiki_frame_blobs's reader);
# $Labels names each copy for the message when a blob is missing
function Get-WtmBlobs($Copies) {
    $need = New-Object System.Collections.Generic.List[string]
    $seen = New-WtmSet
    foreach ($c in $Copies) { if ($c.File -ceq '-' -and $seen.Add($c.Blob)) { $need.Add($c.Blob) } }
    $map = New-WtmMap
    if ($need.Count -eq 0) { return ,$map }
    $sb = New-Object System.Text.StringBuilder
    foreach ($x in $need) { [void]$sb.Append($x).Append([char]10) }
    $r = Invoke-WikiGitRaw @('cat-file', '--batch=%(objecttype) %(objectsize)') $sb.ToString()
    if (@($r.Err).Count -gt 0) { Write-WikiGitErr $r }
    if ($r.ExitCode -ne 0) { Write-WikiErr 'git cat-file --batch failed (reading the refs'' copies)'; return $null }
    $data = $r.Out; $pos = 0; $k = 0
    $miss = New-WtmSet
    while (($pos -lt $data.Length) -and ($k -lt $need.Count)) {
        $e = [Array]::IndexOf($data, [byte]10, $pos)
        if ($e -lt 0) { break }
        $head = $script:WikiUtf8.GetString($data, $pos, $e - $pos)
        $pos = $e + 1
        $id = $need[$k]; $k++
        $m = [regex]::Match($head, '\A[a-z]+ ([0-9]+)\z')
        if (-not $m.Success) { [void]$miss.Add($id); continue }
        $size = [int]$m.Groups[1].Value
        $map[$id] = @($pos, $size)
        $pos += $size + 1
    }
    if ($miss.Count -gt 0) {
        $labs = New-Object System.Collections.Generic.List[string]
        foreach ($c in $Copies) { if (($c.File -ceq '-') -and $miss.Contains($c.Blob)) { $labs.Add($c.N) } }
        $l = [string]::Join(' ', $labs.ToArray())
        if ($script:WikiPartial) {
            Write-WikiNotice 'partial-clone' ('this clone is partial (git clone --filter): the copy on ' + $l + ' was never fetched, and the tool never fetches; git fetch, or reading the file once (git show <ref>:<path>), brings it')
            Write-WikiErr 'cannot read every copy: a blob was never fetched into this partial clone'
        } else { Write-WikiErr ('cannot read the copy on ' + $l + ': its blob is missing or damaged (git fsck names it)') }
        return $null
    }
    $script:WtmBlobData = $data
    return ,$map
}

# Get-WtmParse <copies> <what>: one row per copy (Get-WtmRow), the blobs first then the files, as
# _wtm_frame orders them; a failure exits 1 naming <what>
function Get-WtmParse($Copies, [string]$What) {
    $rows = New-Object System.Collections.Generic.List[string]
    if (@($Copies).Count -eq 0) { return ,($rows.ToArray()) }
    $map = Get-WtmBlobs $Copies
    if ($null -eq $map) { Exit-WikiInternal ('cannot read ' + $What + ' (git''s message is above)') }
    foreach ($c in $Copies) {
        if (-not ($c.File -ceq '-')) { continue }
        $se = $map[$c.Blob]
        $lines = Get-WikiCopyLines $script:WtmBlobData ([int]$se[0]) ([int]$se[1])
        $rows.Add((Get-WtmRow $c.Kind $c.Meta $lines))
    }
    foreach ($c in $Copies) {
        if ($c.File -ceq '-') { continue }
        try { $b = [IO.File]::ReadAllBytes($c.File) } catch { Write-WikiErr 'cannot read a worktree copy (the message above names it)'; Exit-WikiInternal ('cannot read ' + $What + ' (the message above names it)') }
        $rows.Add((Get-WtmRow $c.Kind $c.Meta (Get-WikiCopyLines $b 0 $b.Length)))
    }
    return ,($rows.ToArray())
}
function New-WtmCopy([string]$N, [string]$Kind, [string]$Src, [string]$Where, [string]$Name, [string]$Blob, [string]$Local, [string]$File) {
    $t = $script:WtmTab
    return [pscustomobject]@{ N = $N; Kind = $Kind; Blob = $Blob; File = $File; Meta = ($Src + $t + (Get-WtmTabx $Where) + $t + $Name + $t + $Blob + $t + $Local) }
}

# --- Sources --------------------------------------------------------------------------------------

function Get-WtmGitLines([string[]]$GitArgs, [string]$InputText, [string]$Fail) {
    $r = Invoke-WikiGitRaw $GitArgs $InputText
    if (@($r.Err).Count -gt 0) { Write-WikiGitErr $r }
    if ($r.ExitCode -ne 0) { Exit-WikiInternal $Fail }
    $s = $script:WikiUtf8.GetString($r.Out)
    if ($s.Length -eq 0) { return ,([string[]]@()) }
    if ($s.EndsWith([string][char]10, $script:WikiOrd)) { $s = $s.Substring(0, $s.Length - 1) }
    return ,([string[]]$s.Split([char]10))
}

function Get-WtmRefs([int]$Cap) {
    # _wtm_refs: Ref, Tree, Kind (p | l)
    $a = New-Object System.Collections.Generic.List[string]
    foreach ($x in @('for-each-ref', '--sort=-committerdate', '--format=%(refname)%09%(committerdate:unix)%09%(symref)%09%(tree)')) { $a.Add($x) }
    foreach ($b in $script:WikiBaseRefs) { $a.Add('--no-merged=' + $b) }
    $a.Add('refs/heads'); $a.Add('refs/remotes')
    $r = Invoke-WikiTopGit $a.ToArray()
    if (@($r.Err).Count -gt 0) { Write-WikiGitErr $r }
    if ($r.ExitCode -ne 0) { Exit-WikiInternal 'git for-each-ref failed (the refs merged into no base)' }
    $cut = $script:WtmEpoch - 14 * 86400
    $p = New-Object System.Collections.Generic.List[object]
    $l = New-Object System.Collections.Generic.List[object]
    foreach ($line in (Get-WikiTextLines $r.Out)) {
        $f = $line.Split([char]9)
        if (($f.Length -lt 4) -or ($f[0].Length -eq 0) -or ($f[2].Length -ne 0) -or (Test-WikiOrdinalIn $script:WikiBaseRefs $f[0])) { continue }
        if ($f[0].StartsWith('refs/remotes/', $script:WikiOrd)) {
            $t = 0L
            if (-not [long]::TryParse($f[1], [Globalization.NumberStyles]::Integer, [Globalization.CultureInfo]::InvariantCulture, [ref]$t)) { $t = 0L }
            if (($t -ge $cut) -and ($p.Count -lt $Cap)) { $p.Add([pscustomobject]@{ Ref = $f[0]; Tree = $f[3]; Kind = 'p' }) }
            continue
        }
        if ($f[0].StartsWith('refs/heads/', $script:WikiOrd)) { $l.Add([pscustomobject]@{ Ref = $f[0]; Tree = $f[3]; Kind = 'l' }) }
    }
    foreach ($x in $l) { $p.Add($x) }
    return ,($p.ToArray())
}

function Get-WtmEmptyTree([string]$First) {
    if ($First.Length -eq 64) { return '6ef19b41225c5369f1c104d45d8d85efa9b057b53b14b4b9b939dd74decc5321' }
    return '4b825dc642cb6eb9a060e54bf8d69288fbee4904'
}

function Get-WtmBaseRows {
    # _wtm_base: the bases' rows, from the cache when it matches
    $parts = New-Object System.Collections.Generic.List[string]
    for ($i = 0; $i -lt $script:WikiBaseRefs.Length; $i++) {
        $tr = ''
        if ($i -lt $script:WikiBaseTrees.Length) { $tr = $script:WikiBaseTrees[$i] }
        $parts.Add($script:WikiBaseRefs[$i] + '=' + $tr)
    }
    $key = 'sumela-wiki team cache' + $script:WtmTab + '1' + $script:WtmTab + $script:WikiTopRel + $script:WtmTab + [string]::Join(' ', $parts.ToArray())
    $cache = [IO.Path]::Combine($script:WikiState, 'team-cache.tsv')
    if (Test-WikiRegularFile $cache) {
        $ok = $true
        try { $txt = $script:WikiUtf8.GetString([IO.File]::ReadAllBytes($cache)) } catch { $ok = $false; $txt = '' }
        if ($txt.EndsWith([string][char]10, $script:WikiOrd)) { $txt = $txt.Substring(0, $txt.Length - 1) }
        $ls = $txt.Split([char]10)
        if ((-not $ok) -or ($txt.Length -eq 0) -or (-not ($ls[0] -ceq $key))) { $ok = $false }
        if ($ok) {
            for ($i = 1; $i -lt $ls.Length; $i++) {
                $n = $ls[$i].Split([char]9).Length
                $k0 = ''; if ($ls[$i].Length -gt 0) { $k0 = $ls[$i].Substring(0, 1) }
                $tab1 = ($ls[$i].Length -gt 1) -and ($ls[$i][1] -eq [char]9)
                if (-not ($tab1 -and ((($k0 -ceq 'T') -and ($n -eq 15)) -or (($k0 -ceq 'F') -and ($n -eq 11)) -or (($k0 -ceq 'X') -and ($n -eq 6))))) { $ok = $false; break }
            }
        }
        if ($ok) {
            $rows = New-Object System.Collections.Generic.List[string]
            for ($i = 1; $i -lt $ls.Length; $i++) { $rows.Add($ls[$i]) }
            return ,($rows.ToArray())
        }
    }
    $trees = New-Object System.Collections.Generic.List[string]
    $seenT = New-WtmSet
    foreach ($tr in $script:WikiBaseTrees) { if (($tr.Length -gt 0) -and $seenT.Add($tr)) { $trees.Add($tr) } }
    $rows = [string[]]@()
    if ($trees.Count -gt 0) {
        $e = Get-WtmEmptyTree $trees[0]
        $sb = New-Object System.Text.StringBuilder
        foreach ($tr in $trees) { [void]$sb.Append($e).Append(' ').Append($tr).Append([char]10) }
        $top = $script:WikiTopRel
        $dt = Get-WtmGitLines @('diff-tree', '--stdin', '-r', '--raw', '--no-relative', '--no-renames', '--', ($top + '/_tasks/'), ($top + '/_team/')) $sb.ToString() 'git diff-tree failed (the bases'' records)'
        $by = New-WtmMap
        $t = ''
        foreach ($l in $dt) {
            if ($script:WtmHdrRe.IsMatch($l)) { $t = $l.Split(' ')[1]; continue }
            if (-not $l.StartsWith(':', $script:WikiOrd)) { continue }
            $tab = $l.IndexOf([char]9); if ($tab -lt 0) { continue }
            $p = $l.Substring($tab + 1); $m = $l.Substring(0, $tab).Split(' ')
            if (-not (($m[1] -ceq '100644') -or ($m[1] -ceq '100755'))) { continue }
            $k = Get-WtmKind $p ($top + '/'); if ($k.Length -eq 0) { continue }
            if (-not $by.ContainsKey($t)) { $by[$t] = New-Object System.Collections.Generic.List[object] }
            $by[$t].Add(@($k, (Get-WtmName $p), $m[3]))
        }
        $copies = New-Object System.Collections.Generic.List[object]
        $seen = New-WtmSet
        $n = 0
        for ($i = 0; $i -lt $script:WikiBaseRefs.Length; $i++) {
            $tr = ''; if ($i -lt $script:WikiBaseTrees.Length) { $tr = $script:WikiBaseTrees[$i] }
            if (-not $by.ContainsKey($tr)) { continue }
            foreach ($x in $by[$tr]) {
                if (-not $seen.Add($x[1] + [char]28 + $x[2])) { continue }
                $n++
                $copies.Add((New-WtmCopy ([string]$n) $x[0] 'base' $script:WikiBaseRefs[$i] $x[1] $x[2] '0' '-'))
            }
        }
        $rows = Get-WtmParse $copies.ToArray() 'the bases'' records'
    }
    $fut = $false
    foreach ($r in $rows) { $f = $r.Split([char]9); if ((($f[0] -ceq 'T') -and ($f[14] -cne '-')) -or (($f[0] -ceq 'F') -and ($f[10] -cne '-'))) { $fut = $true; break } }
    if (-not $fut) {
        $okDir = $true
        try { [void][IO.Directory]::CreateDirectory($script:WikiState) } catch { $okDir = $false }
        if (-not $okDir) { Write-WikiErr ('notice: the team cache was not written (' + (ConvertTo-WikiSafe $script:WikiState) + ' cannot be created)') }
        else {
            $gi = [IO.Path]::Combine($script:WikiState, '.gitignore')
            if (-not ([IO.File]::Exists($gi) -or [IO.Directory]::Exists($gi))) { try { [IO.File]::WriteAllBytes($gi, $script:WikiUtf8.GetBytes('*' + [char]10)) } catch { } }
            $sb = New-Object System.Text.StringBuilder
            [void]$sb.Append($key).Append([char]10)
            foreach ($r in $rows) { [void]$sb.Append($r).Append([char]10) }
            $w = $false
            try { $w = Write-WikiLf $cache $sb.ToString() } catch { $w = $false }
            if (-not $w) { Write-WikiErr ('notice: the team cache was not written (' + (ConvertTo-WikiSafe $cache) + ')') }
        }
    }
    return ,$rows
}

function Get-WtmRefRows($Refs) {
    # _wtm_ref_rows: what the refs' own commits changed
    $rows = [string[]]@()
    if (@($Refs).Count -eq 0) { return ,$rows }
    $top = $script:WikiTopRel
    $sb = New-Object System.Text.StringBuilder
    foreach ($x in $Refs) { [void]$sb.Append($x.Ref).Append([char]10) }
    foreach ($b in $script:WikiBaseRefs) { [void]$sb.Append('^').Append($b).Append([char]10) }
    $lg = Get-WtmGitLines @('log', '--stdin', '--no-renames', '--name-only', '--source', '--format=%x01%S', '--', ($top + '/_tasks/'), ($top + '/_team/')) $sb.ToString() 'git log failed (the records the refs changed)'
    $attr = New-Object System.Collections.Generic.List[object]
    $seen = New-WtmSet
    $cur = ''
    foreach ($l in $lg) {
        if ($l.StartsWith([string][char]1, $script:WikiOrd)) { $cur = $l.Substring(1); continue }
        if (($l.Length -eq 0) -or ($cur.Length -eq 0)) { continue }
        if ((Get-WtmKind $l ($top + '/')).Length -eq 0) { continue }
        if ($seen.Add($cur + [char]28 + $l)) { $attr.Add(@($cur, $l)) }
    }
    if ($attr.Count -eq 0) { return ,$rows }
    $treeOf = New-WtmMap; $kindOf = New-WtmMap
    foreach ($x in $Refs) { $treeOf[$x.Ref] = $x.Tree; $kindOf[$x.Ref] = $x.Kind }
    $bt = $script:WikiBaseTrees[0]
    $sb = New-Object System.Text.StringBuilder
    $seenT = New-WtmSet
    foreach ($a in $attr) {
        $tr = ''; if ($treeOf.ContainsKey($a[0])) { $tr = [string]$treeOf[$a[0]] }
        if (($tr.Length -gt 0) -and $seenT.Add($tr)) { [void]$sb.Append($bt).Append(' ').Append($tr).Append([char]10) }
    }
    $dt = Get-WtmGitLines @('diff-tree', '--stdin', '-r', '--raw', '--no-relative', '--no-renames', '--', ($top + '/_tasks/'), ($top + '/_team/')) $sb.ToString() 'git diff-tree failed (the refs'' records)'
    $bl = New-WtmMap
    $t = ''
    foreach ($l in $dt) {
        if ($script:WtmHdrRe.IsMatch($l)) { $t = $l.Split(' ')[1]; continue }
        if (-not $l.StartsWith(':', $script:WikiOrd)) { continue }
        $tab = $l.IndexOf([char]9); if ($tab -lt 0) { continue }
        $m = $l.Substring(0, $tab).Split(' ')
        if (-not (($m[1] -ceq '100644') -or ($m[1] -ceq '100755'))) { continue }
        $bl[$t + [char]28 + $l.Substring($tab + 1)] = $m[3]
    }
    $copies = New-Object System.Collections.Generic.List[object]
    $n = 0
    foreach ($a in $attr) {
        $tr = ''; if ($treeOf.ContainsKey($a[0])) { $tr = [string]$treeOf[$a[0]] }
        $k = $tr + [char]28 + $a[1]
        if (-not $bl.ContainsKey($k)) { continue }
        $n++
        $src = 'head'; if ([string]$kindOf[$a[0]] -ceq 'p') { $src = 'ref' }
        $copies.Add((New-WtmCopy ([string]$n) (Get-WtmKind $a[1] ($top + '/')) $src $a[0] (Get-WtmName $a[1]) ([string]$bl[$k]) '0' '-'))
    }
    return ,(Get-WtmParse $copies.ToArray() 'the refs'' records')
}

function Test-WtmDirOk([string]$Wt, [string]$Rel) {
    # _wtm_dir_ok: no part of <rel> below <wt> is a symbolic link
    $p = $Wt
    foreach ($c in $Rel.Split('/')) { if ($c.Length -eq 0) { continue }; $p = $p + '/' + $c; if (Test-WikiIsLink $p) { return $false } }
    return $true
}

function Get-WtmPending {
    # _wtm_pending_read: Key, Upd, L1, L2 ($null when there is no state directory or no file)
    if ($null -eq $script:WikiStateDir) {
        $script:WikiStateDir = '-'
        $script:WikiStateWhy = 'no state directory'
        $lib = [IO.Path]::Combine($script:WikiToolRoot, 'scripts/lib/sumela-state.ps1')
        if (-not [IO.File]::Exists($lib)) { $script:WikiStateWhy = $lib + ' is missing' }
        else {
            if (-not (Get-Command Get-SumelaStateDir -CommandType Function -ErrorAction SilentlyContinue)) { . $lib }
            $warnings = @()
            $d = $null
            if ($script:WikiRoot) {
                try { $d = Get-SumelaStateDir -Create -Root $script:WikiRoot -WarningVariable warnings -WarningAction SilentlyContinue }
                catch { $warnings += [string]$_.Exception.Message; $d = $null }
            }
            foreach ($w in @($warnings)) { Write-WikiErrRaw ([string]$w) }
            if ($d) { $script:WikiStateDir = $d }
        }
    }
    if ([string]::Equals($script:WikiStateDir, '-', $script:WikiOrd)) { return $null }
    $f = [IO.Path]::Combine($script:WikiStateDir, 'team-focus-pending')
    if (-not (Test-WikiRegularFile $f)) { return $null }
    $k = ''; $u = ''; $ls = New-Object System.Collections.Generic.List[string]; $hk = $false; $hu = $false
    foreach ($l in (Read-WikiLines $f)) {
        $c = $l.IndexOf([char]9); if ($c -lt 0) { $c0 = $l } else { $c0 = $l.Substring(0, $c) }
        if (($c0 -ceq 'key') -and (-not $hk)) { $hk = $true; $k = $l.Substring([Math]::Min(4, $l.Length)); continue }
        if (($c0 -ceq 'updated') -and (-not $hu)) { $hu = $true; $u = $l.Substring([Math]::Min(8, $l.Length)); continue }
        if (($c0 -ceq 'line') -and ($ls.Count -lt 2)) { $ls.Add($l.Substring([Math]::Min(5, $l.Length))) }
    }
    $l1 = ''; $l2 = ''
    if ($ls.Count -ge 1) { $l1 = $ls[0] }
    if ($ls.Count -ge 2) { $l2 = $ls[1] }
    return [pscustomobject]@{ Key = $k; Upd = $u; L1 = $l1; L2 = $l2 }
}

function Get-WtmLocalRows([string]$Me, [string[]]$Known) {
    # _wtm_local_rows: my own files in every worktree, and the pending focus; a (kind, name, blob)
    # $Known (the bases' and the refs' rows) or an earlier worktree gave is not read again, and one
    # in this checkout marks that copy ("L" rows, after the parsed ones)
    $rows = [string[]]@()
    if (-not $Me) { return ,$rows }
    $r = Invoke-WikiTopGit @('worktree', 'list', '--porcelain')
    if ($r.ExitCode -ne 0) { Write-WikiGitErr $r; Exit-WikiInternal 'git worktree list failed' }
    $wts = New-Object System.Collections.Generic.List[string]
    $p = $null
    foreach ($l in (Get-WikiTextLines $r.Out)) {
        if ($l.StartsWith('worktree ', $script:WikiOrd)) { if ($null -ne $p) { $wts.Add($p) }; $p = $l.Substring(9); continue }
        if ($l -ceq 'bare') { $p = $null }
    }
    if ($null -ne $p) { $wts.Add($p) }
    $top = $script:WikiTopRel
    $files = New-Object System.Collections.Generic.List[object]
    foreach ($wt in $wts) {
        $d = $wt + '/' + $top + '/_tasks'
        if ([IO.Directory]::Exists($d) -and (Test-WtmDirOk $wt ($top + '/_tasks'))) {
            foreach ($fp in [IO.Directory]::GetFiles($d)) {
                $nm = [IO.Path]::GetFileName($fp)
                if (-not ($script:WtmTaskRe.IsMatch($nm) -and ($nm.Length -le 63))) { continue }
                $full = $d + '/' + $nm
                if (-not (Test-WikiRegularFile $full)) { continue }
                try { $b = [IO.File]::ReadAllBytes($full) } catch { Exit-WikiInternal ('reading the worktrees'' records failed: ' + (ConvertTo-WikiSafe $_.Exception.Message)) }
                if ($script:WikiUtf8.GetString($b).IndexOf($Me, $script:WikiOrd) -lt 0) { continue }
                $files.Add(@($full, $wt, 'T'))
            }
        }
        if (Test-WikiCopyFile $wt ($top + '/_team/' + $Me + '.md')) { $files.Insert(0, @(($wt + '/' + $top + '/_team/' + $Me + '.md'), $wt, 'F')) }
    }
    $copies = New-Object System.Collections.Generic.List[object]
    $marks = New-Object System.Collections.Generic.List[string]
    if ($files.Count -gt 0) {
        $seen = New-WtmSet
        foreach ($r in $Known) { $f = $r.Split([char]9); if (($f[0] -ceq 'T') -or ($f[0] -ceq 'F')) { [void]$seen.Add($f[0] + [char]28 + $f[3] + [char]28 + $f[4]) } }
        $sb = New-Object System.Text.StringBuilder
        foreach ($x in $files) { [void]$sb.Append($x[0]).Append([char]10) }
        $bl = Get-WtmGitLines @('hash-object', '--no-filters', '--stdin-paths') $sb.ToString() 'git hash-object failed (the worktrees'' records)'
        for ($i = 0; $i -lt $files.Count; $i++) {
            $x = $files[$i]; $bid = ''; if ($i -lt $bl.Length) { $bid = $bl[$i] }
            $loc = '0'; if ([string]::Equals($x[1], $script:WikiTop, $script:WikiOrd)) { $loc = '1' }
            $nm = Get-WtmName $x[0]
            if (-not $seen.Add($x[2] + [char]28 + $nm + [char]28 + $bid)) {
                if ($loc -ceq '1') { $marks.Add('L' + $script:WtmTab + $x[2] + $script:WtmTab + $nm + $script:WtmTab + $bid) }
                continue
            }
            $copies.Add((New-WtmCopy ([string]($copies.Count + 1)) $x[2] 'wt' $x[1] $nm $bid $loc $x[0]))
        }
    }
    $pend = Get-WtmPending
    if (($null -ne $pend) -and ($pend.Key -ceq $Me) -and $pend.L1 -and $script:WtmStampRe.IsMatch($pend.Upd)) {
        $txt = '---' + "`n" + 'type: team-member' + "`n" + 'developer_key: ' + $Me + "`n" + '---' + "`n`n" + '## Focus' + "`n" + '- ' + $pend.L1 + "`n"
        if ($pend.L2) { $txt += '- ' + $pend.L2 + "`n" }
        $txt += 'updated: ' + $pend.Upd + "`n"
        $pf = [IO.Path]::Combine((Get-WikiRT), 'pending.md')
        [IO.File]::WriteAllBytes($pf, $script:WikiUtf8.GetBytes($txt))
        $copies.Add((New-WtmCopy ([string]($copies.Count + 1)) 'F' 'pending' 'pending' $Me '!' '0' $pf))
    }
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($r in (Get-WtmParse $copies.ToArray() 'the worktrees'' records')) { $out.Add($r) }
    foreach ($r in $marks) { $out.Add($r) }
    return ,($out.ToArray())
}

function Get-WtmOverlap($RefRows, [string]$Me, [bool]$TaskBr) {
    # _wtm_overlap: My (HEAD's paths), RefP (ref -> paths), Own (ref -> dev, task)
    $res = [pscustomobject]@{ My = (New-Object System.Collections.Generic.List[string]); RefP = (New-Object System.Collections.Generic.List[object]); Own = (New-WtmMap) }
    if (-not ($TaskBr -and $script:WikiHeadBase -and ($script:WikiHeadBaseHow -cne 'unborn'))) { return $res }
    $order = New-Object System.Collections.Generic.List[string]
    foreach ($r in $RefRows) {
        $f = $r.Split([char]9)
        if (($f[0] -cne 'T') -or ($f[1] -cne 'ref') -or (-not (Test-WtmKey $f[7])) -or ($f[7] -ceq $Me)) { continue }
        if (-not $res.Own.ContainsKey($f[2])) { $res.Own[$f[2]] = @($f[7], $f[3]); $order.Add($f[2]) }
        elseif ((Compare-WtmCp $f[3] ([string]$res.Own[$f[2]][1])) -lt 0) { $res.Own[$f[2]] = @($f[7], $f[3]) }
    }
    if ($order.Count -eq 0) { return $res }
    $d = Invoke-WikiTopGit @('diff', '--name-only', '--no-renames', ($script:WikiHeadBase + '...HEAD'))
    if (@($d.Err).Count -gt 0) { Write-WikiGitErr $d }
    if ($d.ExitCode -ne 0) { Exit-WikiInternal 'git diff failed (the paths this branch changed)' }
    foreach ($l in (Get-WikiTextLines $d.Out)) { $res.My.Add($l) }
    if ($res.My.Count -eq 0) { return $res }
    $sb = New-Object System.Text.StringBuilder
    foreach ($x in $order) { [void]$sb.Append($x).Append([char]10) }
    foreach ($b in $script:WikiBaseRefs) { [void]$sb.Append('^').Append($b).Append([char]10) }
    [void]$sb.Append('^HEAD').Append([char]10)
    $lg = Get-WtmGitLines @('log', '--stdin', '--no-renames', '--name-only', '--source', '--format=%x01%S') $sb.ToString() 'git log failed (the paths the pushed refs changed)'
    $cur = ''; $seen = New-WtmSet
    foreach ($l in $lg) {
        if ($l.StartsWith([string][char]1, $script:WikiOrd)) { $cur = $l.Substring(1); continue }
        if (($l.Length -eq 0) -or ($cur.Length -eq 0)) { continue }
        if ($seen.Add($cur + [char]28 + $l)) { $res.RefP.Add(@($cur, $l)) }
    }
    return $res
}

# --- The view (_WTM_AWK_VIEW) -------------------------------------------------------------------

function Get-WtmRk([string]$U) { if (($U -ceq '-') -or ($U.Length -eq 0)) { return '' }; if ((Compare-WtmCp $U $script:WtNow) -gt 0) { return $script:WtNow }; return $U }
function Test-WtmBeats([string]$R1, [string]$B1, [string]$R2, [string]$B2) {
    $c = Compare-WtmCp $R1 $R2
    if ($c -ne 0) { return ($c -gt 0) }
    return ((Compare-WtmCp $B1 $B2) -lt 0)
}
function Get-WtmDay([string]$R) { if ($R.Length -eq 0) { return '-' }; return (Get-WtmCx (Get-WtmCut $R 10) 10) }

function Get-WtmView($Refs, $Ovd, [string[]]$Rows, [string]$Me, [string]$Mode, [string]$Hdr, [string]$TopRel, [int]$SCap) {
    $Sep = $script:WtmDot; $MD = $script:WtmMd
    $c14 = $script:WtmC14; $c30 = $script:WtmC30
    $T = New-Object System.Collections.Generic.List[object]
    $tg = New-WtmMap; $names = New-Object System.Collections.Generic.List[string]
    $fg = New-WtmMap; $fnames = New-Object System.Collections.Generic.List[string]
    foreach ($row in $Rows) {
        $f = $row.Split([char]9)
        if (($f[0] -ceq 'T') -and ($f.Length -eq 15)) {
            $o = [pscustomobject]@{ S = $f[1]; W = $f[2]; N = $f[3]; B = $f[4]; L = $f[5]; St = $f[6]; O = $f[7]; U = $f[8]; Ti = $f[9]; C = $f[10]; Cs = $f[11]; Cb = $f[12]; Cn = $f[13] }
            $T.Add($o)
            if (-not $tg.ContainsKey($f[3])) { $tg[$f[3]] = New-Object System.Collections.Generic.List[object]; $names.Add($f[3]) }
            $tg[$f[3]].Add($o)
        } elseif (($f[0] -ceq 'F') -and ($f.Length -eq 11)) {
            if (-not ($f[6] -ceq $f[3])) { continue }
            $o = [pscustomobject]@{ S = $f[1]; N = $f[3]; B = $f[4]; U = $f[7]; L1 = $f[8]; L2 = $f[9] }
            if (-not $fg.ContainsKey($f[3])) { $fg[$f[3]] = New-Object System.Collections.Generic.List[object]; $fnames.Add($f[3]) }
            $fg[$f[3]].Add($o)
        }
    }
    $DV = New-WtmMap; $DEVS = New-Object System.Collections.Generic.List[string]
    $VIS = New-Object System.Collections.Generic.List[object]
    $DT = New-WtmMap
    $addev = { param([string]$d, [string]$r)
        if (-not $DV.ContainsKey($d)) { $DV[$d] = $r; $DEVS.Add($d) } elseif ((Compare-WtmCp $r ([string]$DV[$d])) -gt 0) { $DV[$d] = $r } }
    foreach ($nm in $names) {
        $ix = $tg[$nm]; $w = $null
        foreach ($i in $ix) { if ($Me -and ($i.L -ceq '1') -and ($i.O -ceq $Me)) { $w = $i; break } }
        if ($null -eq $w) { foreach ($i in $ix) { if (($null -eq $w) -or (Test-WtmBeats (Get-WtmRk $i.U) $i.B (Get-WtmRk $w.U) $w.B)) { $w = $i } } }
        $cb = $null
        foreach ($i in $ix) {
            if ((-not ($i.C -ceq $w.C)) -or ($i.Cs -ceq '-')) { continue }
            if ($null -eq $cb) { $cb = $i; continue }
            $a = Get-WtmRk $i.Cs; $b = Get-WtmRk $cb.Cs
            $c = Compare-WtmCp $a $b
            if ($c -eq 0) { $c = Compare-WtmCp $i.Cs $cb.Cs }
            if ($c -eq 0) { $c = -(Compare-WtmCp $i.B $cb.B) }
            if ($c -gt 0) { $cb = $i }
        }
        $st = $w.St
        if (($st -ceq 'done') -or ($st -ceq 'abandoned')) { continue }
        $own = ($Me -and ($w.O -ceq $Me)); $r = Get-WtmRk $w.U; $stl = $false
        if (-not $own) { if (($r.Length -eq 0) -or ((Compare-WtmCp $r $c30) -lt 0)) { continue }; if ((Compare-WtmCp $r $c14) -lt 0) { $stl = $true } }
        $d = '-'; if (Test-WtmKey $w.O) { $d = $w.O }
        $cbb = '-'; $cnn = '-'; if ($null -ne $cb) { $cbb = $cb.Cb; $cnn = $cb.Cn }
        $v = [pscustomobject]@{ D = $d; N = $nm; R = $r; S = $st; Stl = $stl; T = $w.Ti; Cb = $cbb; Cn = $cnn }
        $VIS.Add($v)
        if (-not $DT.ContainsKey($d)) { $DT[$d] = New-Object System.Collections.Generic.List[object] }
        $DT[$d].Add($v)
        & $addev $d $r
    }
    $FOC = New-WtmMap
    foreach ($nm in $fnames) {
        $w = $null
        foreach ($i in $fg[$nm]) { if (($null -eq $w) -or (Test-WtmBeats (Get-WtmRk $i.U) $i.B (Get-WtmRk $w.U) $w.B)) { $w = $i } }
        $own = ($Me -and ($nm -ceq $Me)); $r = Get-WtmRk $w.U; $stl = $false
        if (-not $own) { if (($r.Length -eq 0) -or ((Compare-WtmCp $r $c30) -lt 0)) { continue }; if ((Compare-WtmCp $r $c14) -lt 0) { $stl = $true } }
        $FOC[$nm] = [pscustomobject]@{ L1 = $w.L1; L2 = $w.L2; R = $r; Stl = $stl; P = ($w.S -ceq 'pending') }
        & $addev $nm $r
    }
    if (($Mode -ceq 'mine') -and (-not $DV.ContainsKey($Me))) { $DV[$Me] = ''; $DEVS.Add($Me) }
    $devArr = $DEVS.ToArray()
    $cmpDev = [Comparison[string]]{ param($a, $b)
        if ($a -ceq $b) { return 0 }
        if ($a -ceq $Me) { return -1 }; if ($b -ceq $Me) { return 1 }
        $c = Compare-WtmCp ([string]$DV[$b]) ([string]$DV[$a])
        if ($c -ne 0) { return $c }
        return (Compare-WtmCp $a $b) }
    [Array]::Sort($devArr, $cmpDev)
    # overlap flags
    $MY = New-WtmSet
    foreach ($p in $Ovd.My) { if (($p.Length -gt 0) -and (-not $p.StartsWith($TopRel + '/', $script:WikiOrd))) { [void]$MY.Add($p) } }
    $RP = New-WtmMap
    foreach ($x in $Ovd.RefP) {
        if ($x[1].StartsWith($TopRel + '/', $script:WikiOrd) -or (-not $MY.Contains($x[1]))) { continue }
        if (-not $RP.ContainsKey($x[0])) { $RP[$x[0]] = New-Object System.Collections.Generic.List[string] }
        if (-not $RP[$x[0]].Contains($x[1])) { $RP[$x[0]].Add($x[1]) }
    }
    $OV = New-Object System.Collections.Generic.List[object]
    foreach ($x in $Refs) {
        if ($x.Kind -cne 'p') { continue }
        $r = $x.Ref
        if ((-not $Ovd.Own.ContainsKey($r)) -or (-not $RP.ContainsKey($r))) { continue }
        $ps = $RP[$r].ToArray()
        [Array]::Sort($ps, [Comparison[string]]{ param($a, $b) return (Compare-WtmCp $a $b) })
        $OV.Add([pscustomobject]@{ P = $ps[0]; D = [string]$Ovd.Own[$r][0]; N = [string]$Ovd.Own[$r][1]; R = (Get-WtmShort $r); M = ($ps.Length - 1) })
    }
    $sbo = New-Object System.Text.StringBuilder
    $emit = { param([string]$s) [void]$sbo.Append($s).Append([char]10) }
    $ovline = { param($o, [int]$w)
        $s = 'overlap: ' + (Get-WtmCx $o.P $w) + ' ' + $Sep + ' also changed by ' + $o.D + ' (' + $o.N + ') on ' + (Get-WtmCx $o.R 60)
        if ($o.M -gt 0) { $s += ' ' + $Sep + ' +' + $o.M + ' more path'; if ($o.M -gt 1) { $s += 's' } }
        return $s }
    $dlab = { param([string]$d) if ($d -ceq '-') { return '(no valid owner_key)' }; return $d }
    $sortTasks = { param($list)
        $arr = $list.ToArray()
        [Array]::Sort($arr, [Comparison[object]]{ param($a, $b)
            $c = Compare-WtmCp $b.R $a.R
            if ($c -ne 0) { return $c }
            return (Compare-WtmCp $a.N $b.N) })
        return ,$arr }
    if ($Mode -cne 'section') {
        & $emit $Hdr
        $shown = 0
        foreach ($d in $devArr) {
            if (($Mode -ceq 'mine') -and ($d -cne $Me)) { continue }
            $shown++
            $line = (& $dlab $d)
            if ($d -ceq $Me) { $line += ' (you)' }
            $line += ' ' + $Sep + ' focus: '
            if ($FOC.ContainsKey($d)) {
                $fo = $FOC[$d]
                $line += (Get-WtmCx $fo.L1 120)
                if ($fo.L2.Length -gt 0) { $line += ' / ' + (Get-WtmCx $fo.L2 120) }
                $line += ' ' + $Sep + ' ' + (Get-WtmDay $fo.R)
                if ($fo.Stl) { $line += ' ' + $Sep + ' stale' }
                if ($fo.P) { $line += ' ' + $Sep + ' pending (team focus --flush on a task branch writes it)' }
            } else { $line += '-' }
            & $emit $line
            $ts = @(); if ($DT.ContainsKey($d)) { $ts = & $sortTasks $DT[$d] }
            $nt = @($ts).Count
            for ($k = 0; ($k -lt $nt) -and ($k -lt 6); $k++) {
                $v = $ts[$k]
                $l = '  ' + $v.N + ' ' + $Sep + ' ' + (Get-WtmCx $v.S 20) + ' ' + $Sep + ' ' + (Get-WtmDay $v.R)
                if ($v.Stl) { $l += ' ' + $Sep + ' stale' }
                $l += ' ' + $Sep + ' ' + (Get-WtmCx $v.T 60) + ' ' + $Sep + ' next: '
                if ($v.Cn -ceq '-') { $l += '-' } else { $l += (Get-WtmCx $v.Cn 100) + ' (' + (Get-WtmCx $v.Cb 40) + ')' }
                & $emit $l
            }
            if ($nt -gt 6) { & $emit ('  +' + ($nt - 6) + ' more ' + $MD + ' task list') }
            if (($nt -eq 0) -and ($Mode -ceq 'mine')) { & $emit '  (no open task)' }
        }
        if ($shown -eq 0) { & $emit '(no open task and no focus on the base or the pushed branches)' }
        for ($i = 0; ($i -lt $OV.Count) -and ($i -lt 5); $i++) { & $emit (& $ovline $OV[$i] 80) }
        return $sbo.ToString()
    }
    # --section
    $H = 'team: as of base; pushed branches included; local work is invisible'
    $SL = New-Object System.Collections.Generic.List[string]; $SD = New-Object System.Collections.Generic.List[string]
    foreach ($d in $devArr) {
        if ($SL.Count -ge 4) { break }
        $na = 0; $np = 0; $nx = 0; $ns = 0; $k = 0
        if ($DT.ContainsKey($d)) { foreach ($v in $DT[$d]) { $k++; if ($v.S -ceq 'active') { $na++ } elseif ($v.S -ceq 'paused') { $np++ } else { $nx++ }; if ($v.Stl) { $ns++ } } }
        $line = (& $dlab $d)
        if ($d -ceq $Me) { $line += ' (you)' }
        $line += ': '
        if ($k -eq 0) { $line += 'no open task' }
        else {
            $line += [string]$na + ' active, ' + $np + ' paused'
            if ($nx) { $line += ', ' + $nx + ' other' }
            if ($ns) { $line += ' (' + $ns + ' stale)' }
        }
        $line += ' ' + $Sep + ' focus: '
        if ($FOC.ContainsKey($d)) { $line += (Get-WtmCx $FOC[$d].L1 64) } else { $line += '-' }
        $SL.Add((Get-WtmCut $line 64)); $SD.Add($d)
    }
    $nov = [Math]::Min($OV.Count, 2)
    $OL = New-Object System.Collections.Generic.List[string]
    for ($i = 0; $i -lt $nov; $i++) { $OL.Add((Get-WtmCut ('overlap: ' + (Get-WtmCx $OV[$i].P 30) + ' ' + $Sep + ' ' + $OV[$i].D + ' (' + $OV[$i].N + ')') 64)) }
    $drop = ($devArr.Length - $SL.Count) + ($OV.Count - $nov)
    $u8 = $script:WikiUtf8
    while ($true) {
        $tot = $u8.GetByteCount($H) + 1
        foreach ($s in $SL) { if ($s.Length -gt 0) { $tot += $u8.GetByteCount($s) + 1 } }
        foreach ($s in $OL) { if ($s.Length -gt 0) { $tot += $u8.GetByteCount($s) + 1 } }
        $mk = '+' + $drop + ' more ' + $MD + ' team show'
        if ($drop -gt 0) { $tot += $u8.GetByteCount($mk) + 1 }
        if ($tot -le $SCap) { break }
        $last = -1
        for ($i = $SL.Count - 1; $i -ge 0; $i--) { if (($SL[$i].Length -gt 0) -and ($SD[$i] -cne $Me)) { $last = $i; break } }
        if ($last -ge 0) { $SL[$last] = ''; $drop++; continue }
        $last = -1
        for ($i = $OL.Count - 1; $i -ge 0; $i--) { if ($OL[$i].Length -gt 0) { $last = $i; break } }
        if ($last -ge 0) { $OL[$last] = ''; $drop++; continue }
        break
    }
    & $emit $H
    foreach ($s in $SL) { if ($s.Length -gt 0) { & $emit $s } }
    if ($devArr.Length -eq 0) { & $emit '(no open task and no focus on the base or the pushed branches)' }
    foreach ($s in $OL) { if ($s.Length -gt 0) { & $emit $s } }
    if ($drop -gt 0) { & $emit $mk }
    return $sbo.ToString()
}

# --- show -----------------------------------------------------------------------------------------

function Invoke-WtmShow([bool]$All, [string]$Mode) {
    $cap = 8; if ($All) { $cap = 20 }
    if (-not (Initialize-WikiWorkTree)) { Exit-WikiRefuse ('team show: ' + (ConvertTo-WikiSafe $script:WikiRoot) + ' is not in a git work tree') }
    if (-not $script:WikiTopRel) { Exit-WikiRefuse ('team show: the wiki (' + (ConvertTo-WikiSafe $script:WikiDir) + ') is outside this install''s git work tree; focus files and the team view live in the repository''s history') }
    [void](Get-WikiBudget 'wiki-output' 'digest-team')
    $scap = 400                     # digest section 6's cap (lib/wiki-team.sh: WTM_SECTION_CAP)
    [void](Get-WikiRT)
    $script:WtmEpoch = Get-WikiUnixNow
    $script:WtNow = Get-WtmIso $script:WtmEpoch
    $script:WtNow1 = Get-WtmIso ($script:WtmEpoch + 86400)
    $script:WtmC14 = Get-WtmIso ($script:WtmEpoch - 14 * 86400)
    $script:WtmC30 = Get-WtmIso ($script:WtmEpoch - 30 * 86400)
    $meRaw = Get-WtMe
    $me = ''; if (Test-WtmKey $meRaw) { $me = $meRaw }
    if (($Mode -ceq 'mine') -and (-not $me)) { Exit-WikiRefuse 'team show --mine: sumela.devKey is not set (or not a key), so nothing counts as yours: team key --detect, then team key --write <key>' }
    if (-not (Import-WikiBases)) { Exit-WikiInternal 'cannot read the bases (git''s message is above)' }
    if (-not $script:WikiFirstBase) { Exit-WikiRefuse 'team show: this clone has no base (bases --show says why; bases --detect proposes one), and the team view is read from the base' }
    if (-not (Find-WikiHeadBase)) { Exit-WikiInternal 'cannot read HEAD and the bases (git''s message is above)' }
    $taskBr = ([bool]$script:WikiHeadRef) -and (-not $script:WikiHeadOnBase)
    if (-not $me) {
        if ($meRaw) { Write-WikiNotice 'team-no-key' 'team: sumela.devKey is not a key ([a-z0-9-], at most 40), so your local work is not in the team view: team key --detect, then team key --write <key>' }
        else { Write-WikiNotice 'team-no-key' 'team: sumela.devKey is not set, so your local work is not in the team view: team key --detect, then team key --write <key>' }
    }
    # the header: the common dir's FETCH_HEAD
    $cd = Invoke-WikiTopGit @('rev-parse', '--path-format=absolute', '--git-common-dir')
    if ($cd.ExitCode -ne 0) { Write-WikiGitErr $cd; Exit-WikiInternal 'git rev-parse --git-common-dir failed' }
    $common = [string]$cd.Out
    if (($common.IndexOf([char]10) -ge 0) -or ($common.Length -eq 0) -or $common.StartsWith('-', $script:WikiOrd)) { Exit-WikiRefuse 'team: needs git 2.31 or later (git rev-parse --path-format=absolute); this git answered with something else' }
    if (-not ($common.StartsWith('/', $script:WikiOrd) -or ($common -cmatch '\A[A-Za-z]:/'))) { Exit-WikiRefuse 'team: needs git 2.31 or later (git rev-parse --path-format=absolute); this git answered with a relative path' }
    $fetch = 'no fetch yet'
    $fh = $common + '/FETCH_HEAD'
    if ([IO.File]::Exists($fh)) { $fetch = [IO.File]::GetLastWriteTimeUtc($fh).ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", [Globalization.CultureInfo]::InvariantCulture) }
    $hdr = 'as of base @ ' + $fetch + '; pushed branches included; local work is invisible'
    $refs = Get-WtmRefs $cap
    $base = Get-WtmBaseRows
    $refRows = Get-WtmRefRows $refs
    $loc = Get-WtmLocalRows $me ([string[]](@($base) + @($refRows)))
    $ov = Get-WtmOverlap $refRows $me $taskBr
    # one copy per (kind, name, blob), this checkout's mark kept; the notices of copies left out
    $at = New-WtmMap
    $merged = New-Object System.Collections.Generic.List[string]
    $xs = New-Object System.Collections.Generic.List[string]
    foreach ($row in (@($base) + @($refRows) + @($loc))) {
        $f = $row.Split([char]9)
        if ($f[0] -ceq 'X') {
            $w = $f[2]
            if ($f[1] -ceq 'wt') { $w = 'worktree ' + $w } else { $w = Get-WtmShort $w }
            $t = 'team: the record ' + $f[3] + ' on ' + (ConvertTo-WtSan $w) + ' has a tab in its task, status, owner_key or created line; it is left out of the view'
            if (-not $xs.Contains($t)) { $xs.Add($t) }
            continue
        }
        if ($f[0] -ceq 'L') {
            $k = $f[1] + [char]28 + $f[2] + [char]28 + $f[3]
            if ($at.ContainsKey($k)) { $j = [int]$at[$k]; $g = $merged[$j].Split([char]9); $g[5] = '1'; $merged[$j] = [string]::Join($script:WtmTab, $g) }
            continue
        }
        if (($f[0] -cne 'T') -and ($f[0] -cne 'F')) { continue }
        if (($f[0] -ceq 'T') -and (($f[1] -ceq 'head') -or ($f[1] -ceq 'wt')) -and ($f[7] -cne $me)) { continue }
        if (($f[0] -ceq 'F') -and (($f[1] -ceq 'head') -or ($f[1] -ceq 'wt')) -and ($f[3] -cne $me)) { continue }
        $k = $f[0] + [char]28 + $f[3] + [char]28 + $f[4]
        if ($at.ContainsKey($k)) {
            if ($f[5] -ceq '1') { $j = [int]$at[$k]; $g = $merged[$j].Split([char]9); $g[5] = '1'; $merged[$j] = [string]::Join($script:WtmTab, $g) }
            continue
        }
        $at[$k] = $merged.Count
        $merged.Add($row)
    }
    $xa = $xs.ToArray()
    [Array]::Sort($xa, [Comparison[string]]{ param($a, $b) return (Compare-WtmCp $a $b) })
    foreach ($t in $xa) { Write-WikiNotice 'team-malformed' $t }
    $text = Get-WtmView $refs $ov $merged.ToArray() $me $Mode $hdr $script:WikiTopRel $scap
    if ($Mode -ceq 'section') {
        $n = $script:WikiUtf8.GetByteCount($text)
        if ($n -gt $scap) { Exit-WikiInternal ('the team section broke its bound (' + $scap + ' B)') }
        Write-WikiOut $text
        return 0
    }
    $f = [IO.Path]::Combine((Get-WikiRT), 'view.' + [IO.Path]::GetRandomFileName())
    [IO.File]::WriteAllBytes($f, $script:WikiUtf8.GetBytes($text))
    Write-WikiBytes (Get-WikiCapSection $f ([int](Get-WikiBudget 'wiki-output' 'digest-team')) 'team show --mine; task list')
    return 0
}

# --- Entry point ---------------------------------------------------------------------------------

function Invoke-WikiTeam([string[]]$Arguments) {
    $a = @($Arguments)
    if (($a.Count -ge 1) -and ($a[0] -ceq 'show')) {
        $all = $false; $mode = 'full'; $ok = $true
        for ($i = 1; $i -lt $a.Count; $i++) {
            $x = [string]$a[$i]
            if ($x -ceq '--all') { if ($all) { $ok = $false; break }; $all = $true }
            elseif (($x -ceq '--mine') -or ($x -ceq '--section')) { if ($mode -cne 'full') { $ok = $false; break }; $mode = $x.Substring(2) }
            else { $ok = $false; break }
        }
        if ($ok) { return (Invoke-WtmShow $all $mode) }
    }
    return (Invoke-WikiBash (@('team') + $a))
}
