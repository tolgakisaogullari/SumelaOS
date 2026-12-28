# lib/wiki-team.ps1 - sumela-wiki.ps1 team (R1-20), twin of lib/wiki-team.sh, which documents the
# focus files, every command, the claims, the team view, its caches and the exit codes.
# Dot-sourced by the dispatcher.
#   - show is a full twin: the same stdout, stderr and exit code, byte for byte, and the same cache
#     (<git dir>/sumela-wiki/team-cache.tsv: either twin reads what the other wrote; the stat cache
#     too). Its parse is lib/wiki-task.ps1's Get-WtFields (the twin of _WT_AWK_FIELDS) plus
#     Get-WtmRow (_WTM_AWK_PARSE); Get-WtmView is _WTM_AWK_VIEW, line for line.
#   - Get-WikiTeamText is the library entry (wiki_team_text) for the digest's twin (R1-21). The
#     caller owns the run directory (Get-WikiRT) and cleans it. Its first call in a process costs
#     what a digest pays (0.6-0.9 s on R1-21's wsf_build, measured by tests/test_wiki_team.ps1), a
#     second call about 0.4 s.
#   - An own task binds as lib/wiki-task.ps1's Get-WtTierPick binds a copy (R1-19b's refname tie
#     included), from the rows' places (P, W, R) and rank-date, as Get-WtmView reads them.
#   - key, focus, and any malformed show invocation (a usage error) run sumela-wiki.sh through Git
#     Bash (Invoke-WikiBash; never bash from PATH on Windows) [RU-I9]: the writes, their lock and
#     their messages exist once, in bash.
# Strings compare ordinally, and where bash compares UTF-8 bytes (a path, a stamp), by code point
# (Compare-WtmCp: the order of UTF-8 bytes); a search for a character is IndexOf([char]), never a
# culture-aware IndexOf([string]); output goes through Write-WikiOut/Write-WikiBytes, LF only. Keep
# this file ASCII-only: Windows PowerShell 5.1 reads a script without a BOM as ANSI.

. ([IO.Path]::Combine($script:WikiToolDir, 'lib/wiki-task.ps1'))

$script:WtmDot = [string][char]0x00B7
$script:WtmMd = [string][char]0x2014
$script:WtmTab = [string][char]9
$script:WtmKeyRe = [Regex]::new('\A[a-z0-9][a-z0-9-]*\z')
$script:WtmTaskRe = [Regex]::new('\A[0-9]{4}-[0-9]{2}-[0-9]{2}-[a-z0-9][a-z0-9-]*\.md\z')
$script:WtmTaskKeyRe = [Regex]::new('\A[0-9]{4}-[0-9]{2}-[0-9]{2}-[a-z0-9][a-z0-9-]*\z')
$script:WtmSlugRe = [Regex]::new('\A[a-z0-9][a-z0-9-]*\.md\z')
$script:WtmStampRe = [Regex]::new('\A[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z\z')
$script:WtmBlobRe = [Regex]::new('\A([0-9a-f]{40}|[0-9a-f]{64})\z')
$script:WtmDigitsRe = [Regex]::new('\A[0-9]+\z')
$script:WtmPullRe = [Regex]::new('\A(pr|pull|mr|merge-requests)/')
$script:WtmSurr = [Regex]::new('[\uD800-\uDFFF]')
$script:WtmCpHead = [Regex]::new('\A- [^ ]+ ' + [char]0x00B7 + ' ')
$script:WtmCk = ' ' + [char]0x00B7 + ' checkpoint: '
$script:WtmHdrRe = [Regex]::new('\A[0-9a-f]+ [0-9a-f]+\z')
$script:WtmMaxBlob = 262144
$script:WtmSectionCap = 400        # the budget wiki-output digest-team-section (Get-WikiTeamText reads it)
$script:WtmOwnOut = $null          # a List: the reader's own open tasks (lib/wiki-team.sh: WTM_OWN_OUT)

function Test-WtmKey([string]$K) { return ($script:WtmKeyRe.IsMatch($K) -and ($K.Length -le 40)) }
function Test-WtmSlug([string]$N) { return ($script:WtmSlugRe.IsMatch($N) -and ($N.Length -le 52)) }
function New-WtmSet { return ,([System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)) }
function New-WtmMap { return ,([System.Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)) }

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
    return ([DateTime]::new(1970, 1, 1, 0, 0, 0, ([DateTimeKind]::Utc))).AddSeconds($E).ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", [Globalization.CultureInfo]::InvariantCulture)
}
function Get-WtmFmv([string]$S) {
    $i = $S.IndexOf([char]':')
    if ($i -lt 0) { $v = '' } else { $v = $S.Substring($i + 1).TrimStart(' ', [char]9) }
    return $v.TrimEnd(' ', [char]9)
}
function Get-WtmFmKey([string]$S) { $i = $S.IndexOf([char]':'); if ($i -lt 0) { return $S }; return $S.Substring(0, $i) }
function Get-WtmTabx([string]$S) { return $S.Replace($script:WtmTab, [string][char]1) }
function Get-WtmShort([string]$R) {
    if ($R.StartsWith('refs/remotes/', $script:WikiOrd)) { return $R.Substring(13) }
    if ($R.StartsWith('refs/heads/', $script:WikiOrd)) { return $R.Substring(11) }
    return $R
}
function Get-WtmEpoch([DateTime]$T) { return [long][Math]::Floor(($T - ([DateTime]::new(1970, 1, 1, 0, 0, 0, ([DateTimeKind]::Utc)))).TotalSeconds) }

# kindof / nameof (_WTM_AWK_NAMES)
function Get-WtmKind([string]$P, [string]$Pre) {
    if (-not $P.StartsWith($Pre, $script:WikiOrd)) { return '' }
    $r = $P.Substring($Pre.Length)
    if ($r.StartsWith('_tasks/', $script:WikiOrd)) { $n = $r.Substring(7); if ($script:WtmTaskRe.IsMatch($n) -and ($n.Length -le 63)) { return 'T' }; return '' }
    if ($r.StartsWith('_team/', $script:WikiOrd)) {
        $n = $r.Substring(6); $i = $n.IndexOf([char]'/'); if ($i -lt 0) { return '' }
        if ((Test-WtmKey $n.Substring(0, $i)) -and (Test-WtmSlug $n.Substring($i + 1))) { return 'F' }
        return ''
    }
    return ''
}
function Get-WtmName([string]$P, [string]$K) {
    $n = $P
    if ($n.EndsWith('.md', $script:WikiOrd)) { $n = $n.Substring(0, $n.Length - 3) }
    if ($K -ceq 'T') { return $n.Substring($n.LastIndexOf([char]'/') + 1) }
    $i = $n.LastIndexOf('/_team/', $script:WikiOrd)
    if ($i -ge 0) { return $n.Substring($i + 7) }
    if ($n.StartsWith('_team/', $script:WikiOrd)) { return $n.Substring(6) }
    return $n
}

# --- The parse (_WTM_AWK_PARSE) ------------------------------------------------------------------

function Get-WtmRow([string]$Kind, [string]$Meta, [string[]]$Lines) {
    $t = $script:WtmTab
    if ($Kind -ceq 'T') {
        $f = Get-WtFields $Lines ''
        foreach ($v in @($f.Key, $f.Status, $f.Owner, $f.Updated, $f.Fut)) { if ($v.Contains($t)) { return ('X' + $t + $Meta) } }
        foreach ($v in @($f.Key, $f.Status, $f.Owner)) { if ($v.IndexOf([char]1) -ge 0) { return ('X' + $t + $Meta) } }
        $save = $script:WtNow1; $script:WtNow1 = $script:WtNow
        try { $g = Get-WtFields $Lines '' } finally { $script:WtNow1 = $save }
        $up = '-'; if ($script:WtmStampRe.IsMatch($f.Updated)) { $up = $f.Updated }
        $upn = '-'; if ($script:WtmStampRe.IsMatch($g.Updated)) { $upn = $g.Updated }
        $cr = ''; $fm = $false; $ln = 0; $sec = ''; $seen = New-WtmSet; $bst = ''; $bbr = ''; $bnx = ''; $br = ''; $obst = ''; $oraw = ''; $obr = ''; $onx = ''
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
                if (-not $script:WtmStampRe.IsMatch($st)) { continue }
                $nx = $script:WtmCpHead.Replace($s, '', 1)
                $p = $nx.LastIndexOf($script:WtmCk, $script:WikiOrd)
                if ($p -ge 0) { $nx = $nx.Substring(0, $p) }
                if ((-not $script:WtNow1) -or ([string]::CompareOrdinal($st, $script:WtNow1) -le 0)) {
                    $c = $st; if ([string]::CompareOrdinal($st, $script:WtNow) -gt 0) { $c = $script:WtNow }
                    if (($obst.Length -eq 0) -or ([string]::CompareOrdinal($c, $obst) -gt 0) -or (([string]::CompareOrdinal($c, $obst) -eq 0) -and ([string]::CompareOrdinal($st, $oraw) -gt 0))) { $obst = $c; $oraw = $st; $obr = $br; $onx = $nx }
                }
                if ([string]::CompareOrdinal($st, $script:WtNow) -gt 0) { continue }
                if (($bst.Length -eq 0) -or ([string]::CompareOrdinal($st, $bst) -gt 0)) { $bst = $st; $bbr = $br; $bnx = $nx }
            }
        }
        if ($bst.Length -eq 0) { $cs = '-'; $cb = '-'; $cn = '-' } else { $cs = $bst; $cb = Get-WtmTabx $bbr; $cn = Get-WtmTabx $bnx }
        if ($obst.Length -eq 0) { $os = '-'; $ob = '-'; $on = '-' } else { $os = $obst; $ob = Get-WtmTabx $obr; $on = Get-WtmTabx $onx }
        $rk = [string]$f.Rank; $rk = $rk.Substring(0, [Math]::Min(10, $rk.Length))
        return ('T' + $t + $Meta + $t + $f.Status + $t + $f.Owner + $t + $up + $t + $upn + $t + $f.Title + $t + (Get-WtmTabx $cr) + $t + $cs + $t + $cb + $t + $cn + $t + $f.Fut + $t + $rk + $t + $os + $t + $ob + $t + $on)
    }
    $dk = ''; $bn = ''; $up = ''; $l1 = ''; $l2 = ''; $nl = 0; $fm = $false; $ln = 0; $sec = ''; $fut = '-'; $hu = $false; $seen = New-WtmSet
    foreach ($s in $Lines) {
        $ln++
        if (($ln -eq 1) -and ($s -ceq '---')) { $fm = $true; continue }
        if ($fm) {
            if ($s -ceq '---') { $fm = $false; continue }
            $k = Get-WtmFmKey $s
            if (-not $seen.Add($k)) { continue }
            if ($k -ceq 'developer_key') { $dk = Get-WtmFmv $s } elseif ($k -ceq 'branch') { $bn = Get-WtmFmv $s }
            continue
        }
        if ($s.StartsWith('## ', $script:WikiOrd)) { $sec = $s; continue }
        if (-not ($sec -ceq '## Focus')) { continue }
        if ($s.StartsWith('- ', $script:WikiOrd) -and ($nl -lt 2)) { $nl++; if ($nl -eq 1) { $l1 = $s.Substring(2) } else { $l2 = $s.Substring(2) }; continue }
        if ((-not $hu) -and $s.StartsWith('updated:', $script:WikiOrd)) { $hu = $true; $up = Get-WtmFmv $s }
    }
    if (-not $script:WtmStampRe.IsMatch($up)) { $up = '-' }
    elseif ($script:WtNow1 -and ([string]::CompareOrdinal($up, $script:WtNow1) -gt 0)) { $fut = $up; $up = '-' }
    return ('F' + $t + $Meta + $t + (Get-WtmTabx $dk) + $t + (Get-WtmTabx $bn) + $t + $up + $t + (Get-WtmTabx $l1) + $t + (Get-WtmTabx $l2) + $t + $fut)
}

function New-WtmCopy([string]$N, [string]$Kind, [string]$Src, [string]$Where, [string]$Name, [string]$Blob, [string]$Local, [string]$Tier, [string]$File) {
    $t = $script:WtmTab
    return [pscustomobject]@{ N = $N; Kind = $Kind; Src = $Src; Where = $Where; Name = $Name; Blob = $Blob; File = $File; Meta = ($Src + $t + (Get-WtmTabx $Where) + $t + $Name + $t + $Blob + $t + $Local + $t + $Tier) }
}

# Get-WtmParse <copies> <what>: one row per copy (_wtm_frame, _wtm_parse): the blobs first (one
# cat-file --batch-check: a blob over the limit is left out, "O" lines into $script:WtmOversize;
# one cat-file --batch), then the files; a failure exits 1 naming <what>
function Get-WtmParse($Copies, [string]$What) {
    $rows = [System.Collections.Generic.List[string]]::new()
    if (@($Copies).Count -eq 0) { return ,($rows.ToArray()) }
    $need = [System.Collections.Generic.List[string]]::new()
    $seen = New-WtmSet
    foreach ($c in $Copies) { if (($c.File -ceq '-') -and $seen.Add($c.Blob)) { $need.Add($c.Blob) } }
    $size = New-WtmMap
    if ($need.Count -gt 0) {
        $sb = [System.Text.StringBuilder]::new()
        foreach ($x in $need) { [void]$sb.Append($x).Append([char]10) }
        $r = Invoke-WikiGitRaw @('cat-file', '--batch-check=%(objectname) %(objectsize)') $sb.ToString()
        if (@($r.Err).Count -gt 0) { Write-WikiGitErr $r }
        if ($r.ExitCode -ne 0) { Exit-WikiInternal ('git cat-file --batch-check failed (' + $What + ')') }
        foreach ($l in $script:WikiUtf8.GetString($r.Out).Split([char]10)) {
            $a = $l.Split(' ')
            if (($a.Length -ge 2) -and $script:WtmDigitsRe.IsMatch($a[1])) { $size[$a[0]] = [long]$a[1] }
        }
    }
    $blobs = [System.Collections.Generic.List[object]]::new()
    foreach ($c in $Copies) {
        if (-not ($c.File -ceq '-')) { continue }
        if ($size.ContainsKey($c.Blob) -and ([long]$size[$c.Blob] -gt $script:WtmMaxBlob)) {
            if ($c.Src -ceq 'held') { continue }
            $script:WtmOversize.Add('O' + $script:WtmTab + $c.Src + $script:WtmTab + $c.Where + $script:WtmTab + $c.Name + $script:WtmTab + [string]$size[$c.Blob]); continue
        }
        $blobs.Add($c)
    }
    if ($blobs.Count -gt 0) {
        $order = [System.Collections.Generic.List[string]]::new()
        $seen = New-WtmSet
        foreach ($c in $blobs) { if ($seen.Add($c.Blob)) { $order.Add($c.Blob) } }
        $sb = [System.Text.StringBuilder]::new()
        foreach ($x in $order) { [void]$sb.Append($x).Append([char]10) }
        $r = Invoke-WikiGitRaw @('cat-file', '--batch=%(objecttype) %(objectsize)') $sb.ToString()
        if (@($r.Err).Count -gt 0) { Write-WikiGitErr $r }
        if ($r.ExitCode -ne 0) { Write-WikiErr 'git cat-file --batch failed (reading the refs'' copies)'; Exit-WikiInternal ('cannot read ' + $What + ' (git''s message is above)') }
        $data = $r.Out; $pos = 0; $k = 0
        $map = New-WtmMap; $miss = New-WtmSet
        while (($pos -lt $data.Length) -and ($k -lt $order.Count)) {
            $e = [Array]::IndexOf($data, [byte]10, $pos)
            if ($e -lt 0) { break }
            $head = $script:WikiUtf8.GetString($data, $pos, $e - $pos)
            $pos = $e + 1
            $id = $order[$k]; $k++
            $m = [regex]::Match($head, '\A[a-z]+ ([0-9]+)\z')
            if (-not $m.Success) { [void]$miss.Add($id); continue }
            $sz = [int]$m.Groups[1].Value
            $map[$id] = @($pos, $sz)
            $pos += $sz + 1
        }
        if ($miss.Count -gt 0) {
            $labs = [System.Collections.Generic.List[string]]::new()
            foreach ($c in $blobs) { if ($miss.Contains($c.Blob)) { $labs.Add($c.N) } }
            $l = [string]::Join(' ', $labs.ToArray())
            if ($script:WikiPartial) {
                Write-WikiNotice 'partial-clone' ('this clone is partial (git clone --filter): the copy on ' + $l + ' was never fetched, and the tool never fetches; git fetch, or reading the file once (git show <ref>:<path>), brings it')
                Write-WikiErr 'cannot read every copy: a blob was never fetched into this partial clone'
            } else { Write-WikiErr ('cannot read the copy on ' + $l + ': its blob is missing or damaged (git fsck names it)') }
            Exit-WikiInternal ('cannot read ' + $What + ' (git''s message is above)')
        }
        foreach ($c in $blobs) {
            $se = $map[$c.Blob]
            $rows.Add((Get-WtmRow $c.Kind $c.Meta (Get-WikiCopyLines $data ([int]$se[0]) ([int]$se[1]))))
        }
    }
    foreach ($c in $Copies) {
        if ($c.File -ceq '-') { continue }
        $b = [byte[]]@()
        if (([IO.FileInfo]::new($c.File)).Length -gt 0) {
            try { $b = [IO.File]::ReadAllBytes($c.File) } catch { Write-WikiErr 'cannot read a worktree copy (the message above names it)'; Exit-WikiInternal ('cannot read ' + $What + ' (the message above names it)') }
        }
        $rows.Add((Get-WtmRow $c.Kind $c.Meta (Get-WikiCopyLines $b 0 $b.Length)))
    }
    return ,($rows.ToArray())
}

# --- Sources --------------------------------------------------------------------------------------

function Get-WtmGitLines([string[]]$GitArgs, [string]$InputText, [string]$Fail) { return ,(Receive-WtmGitLines (Start-WikiGitRaw $GitArgs $InputText) $Fail) }
function Receive-WtmGitLines($Started, [string]$Fail) {
    $r = Receive-WikiGitRaw $Started
    if (@($r.Err).Count -gt 0) { Write-WikiGitErr $r }
    if ($r.ExitCode -ne 0) { Exit-WikiInternal $Fail }
    $s = $script:WikiUtf8.GetString($r.Out)
    if ($s.Length -eq 0) { return ,([string[]]@()) }
    if ($s.EndsWith([string][char]10, $script:WikiOrd)) { $s = $s.Substring(0, $s.Length - 1) }
    return ,([string[]]$s.Split([char]10))
}

function Initialize-WtmCfg {
    # _wtm_cfg: one git config call
    if ($script:WtmCfgDone) { return }
    $r = Invoke-WikiTopGit @('config', '--show-scope', '--get-regexp', '^sumela\.(devkey|devkeyclaimed|teamremotes|teampullrefs)$')
    if ($r.ExitCode -gt 1) { Write-WikiGitErr $r; Exit-WikiInternal ('git config failed (exit ' + $r.ExitCode + ') reading the sumela settings') }
    $me = ''; $cl = ''; $tr = ''; $pr = ''
    if ($r.ExitCode -eq 0) {
        foreach ($l in (Get-WikiTextLines $r.Out)) {
            $tb = $l.IndexOf([char]9); if ($tb -lt 0) { continue }
            $scope = $l.Substring(0, $tb); $kv = $l.Substring($tb + 1)
            $sp = $kv.IndexOf([char]' ')
            if ($sp -ge 0) { $k = $kv.Substring(0, $sp); $v = $kv.Substring($sp + 1) } else { $k = $kv; $v = '' }
            if (($k -ceq 'sumela.devkey') -and ($scope -ceq 'local')) { $me = $v }
            elseif (($k -ceq 'sumela.devkeyclaimed') -and ($scope -ceq 'local')) { $cl = $v }
            elseif ($k -ceq 'sumela.teamremotes') { $tr = $v }
            elseif ($k -ceq 'sumela.teampullrefs') { $pr = (ConvertTo-WtLowerAscii $v) }
        }
    }
    $script:WtmMeRaw = $me; $script:WtmClaimed = $cl; $script:WtmTeamRemotes = $tr
    $script:WtmPullRefs = (($pr -ceq 'true') -or ($pr -ceq 'yes') -or ($pr -ceq 'on') -or ($pr -ceq '1'))
    $script:WtmMe = ''; if (Test-WtmKey $me) { $script:WtmMe = $me }
    $script:WtmCfgDone = $true
}

function Initialize-WtmPaths {
    # _wtm_paths: the common dir and this worktree's sumela-wiki directory, one rev-parse
    if ($script:WtmCommon -and $script:WtmGitPath) { return }
    $r = Invoke-WikiTopGit @('rev-parse', '--path-format=absolute', '--git-common-dir', '--git-path', 'sumela-wiki')
    if ($r.ExitCode -ne 0) { Write-WikiGitErr $r; Exit-WikiInternal 'git rev-parse --git-common-dir failed' }
    $ls = ([string]$r.Out).Split([char]10)
    if (([string]$r.Out).IndexOf('--path-format', $script:WikiOrd) -ge 0) { Exit-WikiRefuse 'team: needs git 2.31 or later (git rev-parse --path-format=absolute)' }
    if ($ls.Length -ne 2 -or ($ls[1].Length -eq 0)) { Exit-WikiRefuse 'team: needs git 2.31 or later (git rev-parse --path-format=absolute); this git answered with something else' }
    foreach ($x in $ls) { if (-not ($x.StartsWith('/', $script:WikiOrd) -or ($x -cmatch '\A[A-Za-z]:/'))) { Exit-WikiRefuse 'team: needs git 2.31 or later (git rev-parse --path-format=absolute); this git answered with a relative path' } }
    $script:WtmCommon = $ls[0]; $script:WtmGitPath = $ls[1]
}
function Test-WtmCacheDir {
    # _wtm_cache_dir: the git dir's sumela-wiki directory, no link, created when missing
    Initialize-WtmPaths
    if (Test-WikiIsLink $script:WtmGitPath) { return $false }
    if (-not [IO.Directory]::Exists($script:WtmGitPath)) { try { [void][IO.Directory]::CreateDirectory($script:WtmGitPath) } catch { return $false } }
    return ([IO.Directory]::Exists($script:WtmGitPath) -and -not (Test-WikiIsLink $script:WtmGitPath))
}
function Set-WtmFetchTime {
    # _wtm_fetch_time: the newer FETCH_HEAD of the common directory and of this worktree's own [R1-21 review: A10]
    $script:WtmFetch = 'no fetch yet'; $t = $null
    $own = $script:WtmGitPath; $i = $own.LastIndexOf([char]'/'); if ($i -ge 0) { $own = $own.Substring(0, $i) }
    foreach ($f in @(($script:WtmCommon + '/FETCH_HEAD'), ($own + '/FETCH_HEAD'))) {
        if ([IO.File]::Exists($f)) { $x = [IO.File]::GetLastWriteTimeUtc($f); if (($null -eq $t) -or ($x -gt $t)) { $t = $x } }
    }
    if ($null -ne $t) { $script:WtmFetch = Get-WtmIso (Get-WtmEpoch $t) }
}
function Get-WtmSeed([string]$Name) {
    # _wtm_seed: the main worktree's cache of that name, '' when there is none to read [R1-21 review: A14]
    $d = $script:WtmCommon + '/sumela-wiki'
    if (($d -ceq $script:WtmGitPath) -or -not [IO.Directory]::Exists($d) -or (Test-WikiIsLink $d)) { return '' }
    $f = $d + '/' + $Name
    if (Test-WikiRegularFile $f) { return $f }
    return ''
}
function Write-WtmCacheFile([string]$Path, [string]$Text) {
    # write_lf 2>/dev/null: a temporary file beside it and a rename, silently skipped on a failure
    $tmp = $Path + '.sumela-tmp.' + [IO.Path]::GetRandomFileName().Replace('.', '')
    try {
        $fs = [IO.FileStream]::new($tmp, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
        try { $b = $script:WikiUtf8.GetBytes($Text); $fs.Write($b, 0, $b.Length) } finally { $fs.Dispose() }
        if ($null -ne ([IO.File].GetMethod('Move', [type[]]@([string], [string], [bool])))) { [IO.File]::Move($tmp, $Path, $true) }
        else { if ([IO.File]::Exists($Path)) { [IO.File]::Delete($Path) }; [IO.File]::Move($tmp, $Path) }
    } catch { try { if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) } } catch { } }
}

function Initialize-WtmStateDir {
    # _wtm_state_dir: as Write-WikiNotice finds it, remembered in <git-path>/state-dir (keyed as bash keys it, ps| first)
    if ($null -ne $script:WikiStateDir) { return }
    Initialize-WtmPaths
    $f = [IO.Path]::Combine($script:WtmGitPath, 'state-dir')
    $k0 = 'ps|' + $script:WtmCommon + '|' + $script:WikiPrefix + '|' + [string]$env:XDG_STATE_HOME + '|' + [string]$env:HOME + '|' + [string]$env:LOCALAPPDATA
    if (Test-WikiRegularFile $f) {
        $ls = Read-WikiLines $f
        if (($ls.Count -ge 2) -and ($ls[0] -ceq $k0) -and $ls[1] -and [IO.Directory]::Exists($ls[1]) -and -not (Test-WikiIsLink $ls[1])) { $script:WikiStateDir = $ls[1]; return }
    }
    $script:WikiStateDir = '-'
    $script:WikiStateWhy = 'no state directory'
    $lib = [IO.Path]::Combine($script:WikiToolRoot, 'scripts/lib/sumela-state.ps1')
    if (-not [IO.File]::Exists($lib)) { $script:WikiStateWhy = $lib + ' is missing'; return }
    if (-not (Get-Command Get-SumelaStateDir -CommandType Function -ErrorAction SilentlyContinue)) { . $lib }
    $warnings = @()
    $d = $null
    if ($script:WikiRoot) {
        try { $d = Get-SumelaStateDir -Create -Root $script:WikiRoot -WarningVariable warnings -WarningAction SilentlyContinue }
        catch { $warnings += [string]$_.Exception.Message; $d = $null }
    }
    foreach ($w in @($warnings)) { Write-WikiErrRaw ([string]$w) }
    if ($d) {
        $script:WikiStateDir = $d
        if (Test-WtmCacheDir) { Write-WtmCacheFile $f ($k0 + "`n" + $d + "`n") }
    }
}

function Get-WtmFeeds {
    # _wtm_feeds: the remotes that feed the view; the two headers
    $feeds = [System.Collections.Generic.List[string]]::new()
    foreach ($b in $script:WikiBaseRefs) {
        $best = ''
        foreach ($r in $script:WikiRemotes) { if ($r -and $b.StartsWith('refs/remotes/' + $r + '/', $script:WikiOrd) -and ($r.Length -gt $best.Length)) { $best = $r } }
        if ($best -and -not $feeds.Contains($best)) { $feeds.Add($best) }
    }
    foreach ($r in ($script:WtmTeamRemotes -split ' ')) {
        if ($r -and (Test-WikiOrdinalIn $script:WikiRemotes $r) -and -not $feeds.Contains($r)) { $feeds.Add($r) }
    }
    $script:WtmFeeds = $feeds.ToArray()
    if ($feeds.Count -gt 0) {
        $names = Get-WtmCut (ConvertTo-WtSan ([string]::Join(' ', $feeds.ToArray()))) 60
        if ($script:WtmPullRefs) { $names = 'pushed branches and pull requests of ' + $names } else { $names = 'pushed branches of ' + $names }
        $script:WtmHdr = 'as of base @ ' + $script:WtmFetch + '; ' + $names + ' included, unauthenticated; local work is invisible'
        $script:WtmSHdr = 'team: as of base; ' + $names + ', unauthenticated; local work is invisible'
    } else {
        $script:WtmHdr = 'as of base @ ' + $script:WtmFetch + '; no pushed branches (no base is a remote''s branch); local work is invisible'
        $script:WtmSHdr = 'team: as of base; no pushed branches; local work is invisible'
    }
}

function Get-WtmRefs([string[]]$ForEachRef) {
    # _wtm_refs: Ref, Tree, Kind (p | l), Date; $script:WtmFuture counts the refs dated after tomorrow
    if ($null -eq $ForEachRef) {
        $a = [System.Collections.Generic.List[string]]::new()
        foreach ($x in @('for-each-ref', '--sort=-committerdate', '--format=%(refname)%09%(committerdate:unix)%09%(symref)%09%(tree)')) { $a.Add($x) }
        foreach ($b in $script:WikiBaseRefs) { $a.Add('--no-merged=' + $b) }
        $a.Add('refs/heads'); $a.Add('refs/remotes')
        $r = Invoke-WikiTopGit $a.ToArray()
        if (@($r.Err).Count -gt 0) { Write-WikiGitErr $r }
        if ($r.ExitCode -ne 0) { Exit-WikiInternal 'git for-each-ref failed (the refs merged into no base)' }
        $ForEachRef = Get-WikiTextLines $r.Out
    }
    $cut = $script:WtmEpoch - 14 * 86400; $top = $script:WtmEpoch + 86400
    $prefixes = @($script:WtmFeeds | ForEach-Object { 'refs/remotes/' + $_ + '/' })
    $p = [System.Collections.Generic.List[object]]::new()
    $l = [System.Collections.Generic.List[object]]::new()
    $script:WtmFuture = 0
    foreach ($line in $ForEachRef) {
        $f = $line.Split([char]9)
        if (($f.Length -lt 4) -or ($f[0].Length -eq 0) -or ($f[2].Length -ne 0) -or (Test-WikiOrdinalIn $script:WikiBaseRefs $f[0])) { continue }
        $t = 0L
        if (-not [long]::TryParse($f[1], [Globalization.NumberStyles]::Integer, [Globalization.CultureInfo]::InvariantCulture, [ref]$t)) { $t = 0L }
        if ($f[0].StartsWith('refs/remotes/', $script:WikiOrd)) {
            $ok = ''
            foreach ($x in $prefixes) { if ($f[0].StartsWith($x, $script:WikiOrd) -and ($x.Length -gt $ok.Length)) { $ok = $x } }
            if (-not $ok) { continue }
            if ((-not $script:WtmPullRefs) -and $script:WtmPullRe.IsMatch($f[0].Substring($ok.Length))) { continue }
            if ($t -gt $top) { $script:WtmFuture++; continue }
            if ($t -ge $cut) { $p.Add([pscustomobject]@{ Ref = $f[0]; Tree = $f[3]; Kind = 'p'; Date = $t }) }
            continue
        }
        if ($f[0].StartsWith('refs/heads/', $script:WikiOrd)) { $l.Add([pscustomobject]@{ Ref = $f[0]; Tree = $f[3]; Kind = 'l'; Date = $t }) }
    }
    foreach ($x in $l) { $p.Add($x) }
    return ,($p.ToArray())
}

function Get-WtmEmptyTree([string]$First) {
    if ($First.Length -eq 64) { return '6ef19b41225c5369f1c104d45d8d85efa9b057b53b14b4b9b939dd74decc5321' }
    return '4b825dc642cb6eb9a060e54bf8d69288fbee4904'
}

function Test-WtmCacheRow([string[]]$f) {
    # _wtm_base's validation of one cached row
    $st = { param([string]$s) return (($s -ceq '-') -or $script:WtmStampRe.IsMatch($s)) }
    if ($f[0] -ceq 'P') { return (($f.Length -eq 5) -and $script:WtmTaskKeyRe.IsMatch($f[1]) -and ($f[1].Length -le 60) -and $script:WtmBlobRe.IsMatch($f[2]) -and ($f[3] -ceq '2') -and (Test-WikiOrdinalIn $script:WikiBaseRefs $f[4])) }
    if (($f[1] -cne 'base') -or -not (Test-WikiOrdinalIn $script:WikiBaseRefs $f[2]) -or ($f[5] -cne '0') -or ($f[6] -cne '2') -or -not $script:WtmBlobRe.IsMatch($f[4])) { return $false }
    if (($f[0] -ceq 'T') -and ($f.Length -eq 21) -and (& $st $f[18]) -and (($f[18] -ceq '-') -eq ($f[13] -ceq '-')) -and ($script:WikiUtf8.GetByteCount($f[17]) -ge 1) -and ($script:WikiUtf8.GetByteCount($f[17]) -le 10) -and $script:WtmTaskKeyRe.IsMatch($f[3]) -and ($f[3].Length -le 60) -and (& $st $f[9]) -and ($f[9] -ceq $f[10]) -and (& $st $f[13]) -and ($f[16] -ceq '-')) { return $true }
    if (($f[0] -ceq 'F') -and ($f.Length -eq 13)) {
        $i = $f[3].IndexOf([char]'/')
        if (($i -gt 0) -and (Test-WtmKey $f[3].Substring(0, $i)) -and (Test-WtmSlug ($f[3].Substring($i + 1) + '.md')) -and (& $st $f[9]) -and ($f[12] -ceq '-')) { return $true }
        return $false
    }
    if (($f[0] -ceq 'X') -and ($f.Length -eq 7)) { return $true }
    return $false
}

function Get-WtmBaseRows {
    # _wtm_base: the bases' rows, from the cache when it matches and every row passes
    $parts = [System.Collections.Generic.List[string]]::new()
    for ($i = 0; $i -lt $script:WikiBaseRefs.Length; $i++) {
        $tr = ''
        if ($i -lt $script:WikiBaseTrees.Length) { $tr = $script:WikiBaseTrees[$i] }
        $parts.Add($script:WikiBaseRefs[$i] + '=' + $tr)
    }
    $ver = '-'
    $vf = [IO.Path]::Combine($script:WikiToolRoot, '.sumela/VERSION')
    if (Test-WikiRegularFile $vf) { $vl = Read-WikiLines $vf; if (($vl.Count -gt 0) -and $vl[0]) { $ver = $vl[0] } }
    $key = 'sumela-wiki team cache' + $script:WtmTab + '4' + $script:WtmTab + $ver + $script:WtmTab + $script:WikiTopRel + $script:WtmTab + [string]::Join(' ', $parts.ToArray())
    $cache = $null
    if (Test-WtmCacheDir) { $cache = [IO.Path]::Combine($script:WtmGitPath, 'team-cache.tsv') }
    foreach ($from in @($cache, (Get-WtmSeed 'team-cache.tsv'))) {
        if ((-not $from) -or -not (Test-WikiRegularFile $from)) { continue }
        $ok = $true
        try { $txt = $script:WikiUtf8.GetString([IO.File]::ReadAllBytes($from)) } catch { $ok = $false; $txt = '' }
        if ($txt.EndsWith([string][char]10, $script:WikiOrd)) { $txt = $txt.Substring(0, $txt.Length - 1) }
        $ls = $txt.Split([char]10)
        if ((-not $ok) -or ($txt.Length -eq 0) -or -not $ls[0].StartsWith($key + $script:WtmTab, $script:WikiOrd)) { $ok = $false }
        if ($ok) {
            $want = $ls[0].Substring($key.Length + 1)
            if (-not $script:WtmDigitsRe.IsMatch($want)) { $ok = $false }
            elseif ([long]$want -ne ($ls.Length - 1)) { $ok = $false }
        }
        if ($ok) { for ($i = 1; $i -lt $ls.Length; $i++) { if (-not (Test-WtmCacheRow ($ls[$i].Split([char]9)))) { $ok = $false; break } } }
        if ($ok) {
            $rows = [System.Collections.Generic.List[string]]::new()
            for ($i = 1; $i -lt $ls.Length; $i++) { $rows.Add($ls[$i]) }
            if ($cache -and ($from -cne $cache)) { Write-WtmCacheFile $cache ($txt + "`n") }
            return ,($rows.ToArray())
        }
    }
    $trees = [System.Collections.Generic.List[string]]::new()
    $seenT = New-WtmSet
    foreach ($tr in $script:WikiBaseTrees) { if (($tr.Length -gt 0) -and $seenT.Add($tr)) { $trees.Add($tr) } }
    $rows = [string[]]@()
    $ovBefore = $script:WtmOversize.Count
    if ($trees.Count -gt 0) {
        $e = Get-WtmEmptyTree $trees[0]
        $sb = [System.Text.StringBuilder]::new()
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
            if (-not $by.ContainsKey($t)) { $by[$t] = [System.Collections.Generic.List[object]]::new() }
            $by[$t].Add(@($k, (Get-WtmName $p $k), $m[3]))
        }
        $copies = [System.Collections.Generic.List[object]]::new()
        $dup = [System.Collections.Generic.List[string]]::new()
        $seen = New-WtmSet
        $n = 0
        for ($i = 0; $i -lt $script:WikiBaseRefs.Length; $i++) {
            $tr = ''; if ($i -lt $script:WikiBaseTrees.Length) { $tr = $script:WikiBaseTrees[$i] }
            if (-not $by.ContainsKey($tr)) { continue }
            foreach ($x in $by[$tr]) {
                if (-not $seen.Add($x[0] + [char]28 + $x[1] + [char]28 + $x[2])) {
                    if ($x[0] -ceq 'T') { $dup.Add('P' + $script:WtmTab + $x[1] + $script:WtmTab + $x[2] + $script:WtmTab + '2' + $script:WtmTab + $script:WikiBaseRefs[$i]) }
                    continue
                }
                $n++
                $copies.Add((New-WtmCopy ([string]$n) $x[0] 'base' $script:WikiBaseRefs[$i] $x[1] $x[2] '0' '2' '-'))
            }
        }
        $rows = Get-WtmParse $copies.ToArray() 'the bases'' records'
        $rows = [string[]](@($rows) + @($dup.ToArray()))
    }
    $fut = ($script:WtmOversize.Count -ne $ovBefore)
    foreach ($r in $rows) {
        $f = $r.Split([char]9)
        if (($f[0] -ceq 'T') -and (($f[16] -cne '-') -or ($f[9] -cne $f[10]))) { $fut = $true; break }
        if (($f[0] -ceq 'F') -and (($f[12] -cne '-') -or (($f[9] -cne '-') -and ([string]::CompareOrdinal($f[9], $script:WtNow) -gt 0)))) { $fut = $true; break }
    }
    if ($cache -and -not $fut) {
        $sb = [System.Text.StringBuilder]::new()
        [void]$sb.Append($key).Append($script:WtmTab).Append([string]@($rows).Count).Append([char]10)
        foreach ($r in $rows) { [void]$sb.Append($r).Append([char]10) }
        Write-WtmCacheFile $cache $sb.ToString()
    }
    return ,$rows
}

function Start-WtmRefLog($Refs) {
    # the git log Get-WtmRefRows reads, started while the bases' rows are read; $null when it needs none
    if (@($Refs).Count -eq 0) { return $null }
    $top = $script:WikiTopRel
    $sb = [System.Text.StringBuilder]::new()
    foreach ($x in $Refs) { [void]$sb.Append($x.Ref).Append([char]10) }
    foreach ($b in $script:WikiBaseRefs) { [void]$sb.Append('^').Append($b).Append([char]10) }
    return (Start-WikiGitRaw @('log', '--stdin', '--no-renames', '--name-only', '--source', '--format=%x01%S', '--', ($top + '/_tasks/'), ($top + '/_team/')) $sb.ToString())
}
function Get-WtmRefRows($Refs, [int]$Cap, $Log) {
    # _wtm_ref_rows: what the windowed refs' own commits changed; $script:WtmWin, the window; for the
    # digest $script:WtmHeld, the rows of the copies local branches hold whose commits a pushed ref holds too
    $script:WtmWin = [object[]]@(); $script:WtmHeld = [string[]]@()
    $rows = [string[]]@()
    if (@($Refs).Count -eq 0) { return ,$rows }
    $top = $script:WikiTopRel
    $lg = Receive-WtmGitLines $Log 'git log failed (the records the refs changed)'
    $na = New-WtmMap
    $seen = New-WtmSet
    $cur = ''
    foreach ($l in $lg) {
        if ($l.StartsWith([string][char]1, $script:WikiOrd)) { $cur = $l.Substring(1); continue }
        if (($l.Length -eq 0) -or ($cur.Length -eq 0)) { continue }
        if ((Get-WtmKind $l ($top + '/')).Length -eq 0) { continue }
        if ($seen.Add($cur + [char]28 + $l)) {
            if (-not $na.ContainsKey($cur)) { $na[$cur] = [System.Collections.Generic.List[string]]::new() }
            $na[$cur].Add($l)
        }
    }
    $win = [System.Collections.Generic.List[object]]::new()
    $attr = [System.Collections.Generic.List[object]]::new()
    $np = 0
    foreach ($x in $Refs) {
        if (-not $na.ContainsKey($x.Ref)) { continue }
        if ($x.Kind -ceq 'p') { $np++; if ($np -gt $Cap) { continue } }
        $win.Add($x)
        foreach ($p in $na[$x.Ref]) { $attr.Add(@($x.Ref, $p)) }
    }
    $script:WtmWin = $win.ToArray()
    $held = [System.Collections.Generic.List[string]]::new(); $locals = [object[]]@()
    if ($null -ne $script:WtmOwnOut) {
        $hs = New-WtmSet
        foreach ($l in $lg) { if ($l.StartsWith($top + '/_tasks/', $script:WikiOrd) -and $hs.Add($l) -and ((Get-WtmKind $l ($top + '/')) -ceq 'T')) { $held.Add($l) } }
        if ($hs.Count -gt 0) { $locals = [object[]]@($Refs | Where-Object { $_.Kind -ceq 'l' }) }
    }
    if (($attr.Count -eq 0) -and ($locals.Count -eq 0)) { return ,$rows }
    $treeOf = New-WtmMap; $kindOf = New-WtmMap
    foreach ($x in $win) { $treeOf[$x.Ref] = $x.Tree; $kindOf[$x.Ref] = $x.Kind }
    $bt = $script:WikiBaseTrees[0]
    $sb = [System.Text.StringBuilder]::new()
    $seenT = New-WtmSet
    foreach ($a in $attr) {
        $tr = [string]$treeOf[$a[0]]
        if (($tr.Length -gt 0) -and $seenT.Add($tr)) { [void]$sb.Append($bt).Append(' ').Append($tr).Append([char]10) }
    }
    foreach ($x in $locals) { if ($x.Tree -and $seenT.Add([string]$x.Tree)) { [void]$sb.Append($bt).Append(' ').Append($x.Tree).Append([char]10) } }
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
    $copies = [System.Collections.Generic.List[object]]::new()
    $n = 0
    $done = New-WtmSet
    foreach ($a in $attr) {
        [void]$done.Add($a[0] + [char]28 + $a[1])
        $k = [string]$treeOf[$a[0]] + [char]28 + $a[1]
        if (-not $bl.ContainsKey($k)) { continue }
        $n++
        $src = 'head'; if ([string]$kindOf[$a[0]] -ceq 'p') { $src = 'ref' }
        $kd = Get-WtmKind $a[1] ($top + '/')
        $copies.Add((New-WtmCopy ([string]$n) $kd $src $a[0] (Get-WtmName $a[1] $kd) ([string]$bl[$k]) '0' '4' '-'))
    }
    foreach ($x in $locals) {
        foreach ($q in $held) {
            $k = [string]$x.Tree + [char]28 + $q
            if ($done.Contains($x.Ref + [char]28 + $q) -or -not $bl.ContainsKey($k)) { continue }
            $n++; $copies.Add((New-WtmCopy ([string]$n) 'T' 'held' $x.Ref (Get-WtmName $q 'T') ([string]$bl[$k]) '0' '4' '-'))
        }
    }
    $all = Get-WtmParse $copies.ToArray() 'the refs'' records'
    if ($locals.Count -eq 0) { return ,$all }
    $keep = [System.Collections.Generic.List[string]]::new(); $hr = [System.Collections.Generic.List[string]]::new()
    foreach ($x in $all) { if ($x.Split([char]9)[1] -ceq 'held') { $hr.Add($x) } else { $keep.Add($x) } }
    $script:WtmHeld = $hr.ToArray()
    return ,($keep.ToArray())
}
function Add-WtmHeld([string]$Me, $Refs) {
    # _wtm_held_out: the places in $script:WtmHeld of the reader's own tasks, into $script:WtmOwnOut
    if (($null -eq $script:WtmOwnOut) -or (-not $Me) -or ($script:WtmHeld.Length -eq 0)) { return }
    $sec = New-WtmMap; $own = New-WtmSet
    foreach ($x in @($Refs)) { if ($x.Kind -ceq 'l') { $d = [long]$x.Date; if (($script:WtmEpoch -gt 0) -and ($d -gt $script:WtmEpoch)) { $d = [long]$script:WtmEpoch }; $sec[[string]$x.Ref] = $d } }
    foreach ($o in $script:WtmOwnOut) { [void]$own.Add($o.Key) }
    $r = [System.Collections.Generic.List[object]]::new()
    foreach ($x in $script:WtmHeld) { $f = $x.Split([char]9); if ($f[0] -cne 'T') { continue }; if ($f[8] -ceq $Me) { [void]$own.Add($f[3]) }; $r.Add($f) }
    foreach ($f in $r) {
        if (-not $own.Contains($f[3])) { continue }
        $script:WtmOwnOut.Add([pscustomobject]@{ Key = $f[3]; Kind = 'h'; Place = $f[2]; Ord = $f[2]; Blob = $f[4]; Status = $f[7]; Owner = $f[8]; Upd = $f[10]; RDate = $f[17]; Sec = [long]$sec[$f[2]]; CpS = $f[18]; CpB = $f[19]; CpN = $f[20]; Title = $f[11] })
    }
}

function Get-WtmWorktrees([string[]]$Worktrees) {
    # the worktree paths, from the caller's git worktree list --porcelain or git
    if ($null -eq $Worktrees) {
        $r = Invoke-WikiTopGit @('worktree', 'list', '--porcelain')
        if ($r.ExitCode -ne 0) { Write-WikiGitErr $r; Exit-WikiInternal 'git worktree list failed' }
        $Worktrees = Get-WikiTextLines $r.Out
    }
    $wts = [System.Collections.Generic.List[string]]::new()
    $p = $null
    foreach ($l in $Worktrees) {
        if ($l.StartsWith('worktree ', $script:WikiOrd)) { if ($null -ne $p) { $wts.Add($p) }; $p = $l.Substring(9); continue }
        if ($l -ceq 'bare') { $p = $null }
    }
    if ($null -ne $p) { $wts.Add($p) }
    return ,($wts.ToArray())
}
function Test-WtmDirOk([string]$Wt, [string]$Rel) {
    $p = $Wt
    foreach ($c in $Rel.Split([char]'/')) { if ($c.Length -eq 0) { continue }; $p = $p + '/' + $c; if (Test-WikiIsLink $p) { return $false } }
    return $true
}

function Get-WtmPending {
    # _wtm_pending_read: Key, Upd, L1, L2 ($null when there is no state directory or no file)
    Initialize-WtmStateDir
    if ([string]::Equals($script:WikiStateDir, '-', $script:WikiOrd)) { return $null }
    $f = [IO.Path]::Combine($script:WikiStateDir, 'team-focus-pending')
    if (-not (Test-WikiRegularFile $f)) { return $null }
    $k = ''; $u = ''; $ls = [System.Collections.Generic.List[string]]::new(); $hk = $false; $hu = $false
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

function Get-WtmLocalRows([string]$Me, [string[]]$Known, [string[]]$Worktrees) {
    # _wtm_local_rows: my own files in every worktree, through the stat cache, and the pending focus
    $rows = [string[]]@()
    if (-not $Me) { return ,$rows }
    $top = $script:WikiTopRel
    $dirs = [System.Collections.Generic.List[object]]::new()
    foreach ($wt in (Get-WtmWorktrees $Worktrees)) {
        foreach ($d in @(($top + '/_tasks'), ($top + '/_team/' + $Me))) {
            $full = $wt + '/' + $d
            if ([IO.Directory]::Exists($full) -and (Test-WtmDirOk $wt $d)) { $dirs.Add(@($full, $wt, $d.EndsWith('/_tasks', $script:WikiOrd))) }
        }
    }
    $copies = [System.Collections.Generic.List[object]]::new()
    $marks = [System.Collections.Generic.List[string]]::new()
    $places = [System.Collections.Generic.List[string]]::new()
    $wo = New-WtmMap
    $wol = [System.Collections.Generic.List[string]]::new()
    foreach ($dd in $dirs) { if (-not $wo.ContainsKey([string]$dd[1])) { $wo[[string]$dd[1]] = $wo.Count; $wol.Add([string]$dd[1]) } }
    $script:WtmWtOrder = $wol.ToArray()
    if ($dirs.Count -gt 0) {
        # one pass, no function call per file (7,500 files in a large clone): the join with the
        # stat cache; misses are read for the key and hashed after it; the cache is written only
        # when a file was new, changed or gone (lib/wiki-team.sh: _wtm_local_rows)
        $sc = $null; $fl = $null; $wr = 0L; $nc = 0; $seeded = $false
        # keyed by "<path><TAB><size><TAB><mtime>", each holding "<blob><TAB><holds the key>": a hit is
        # one lookup, and its row needs no parts until a cache is written
        $C = [System.Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
        if (Test-WtmCacheDir) { $sc = [IO.Path]::Combine($script:WtmGitPath, 'team-stat.tsv') }
        foreach ($sf in @($sc, (Get-WtmSeed 'team-stat.tsv'))) {
            if ($fl -or (-not $sf) -or -not (Test-WikiRegularFile $sf)) { continue }
            $ls = Read-WikiLines $sf
            if ($ls.Count -gt 0) {
                $h = $ls[0].Split([char]9)
                if (($h.Length -eq 5) -and ($h[0] -ceq 'sumela-wiki team stat') -and ($h[1] -ceq '2') -and ($h[2] -ceq $Me) -and (($h[3] -ceq 'gnu') -or ($h[3] -ceq 'bsd') -or ($h[3] -ceq '-')) -and $script:WtmDigitsRe.IsMatch($h[4])) {
                    $fl = $h[3]; $wr = [long]$h[4]; $seeded = ($sf -cne $sc)
                    $rre = [Regex]::new('\A[^\t]*\t[0-9]+\t[0-9]+\t(-|[0-9a-f]{40}|[0-9a-f]{64})\t[01]\z')
                    for ($i = 1; $i -lt $ls.Count; $i++) {
                        $a = $ls[$i]
                        if (-not $rre.IsMatch($a)) { continue }
                        $q = $a.LastIndexOf([char]9, $a.Length - 3); $C[$a.Substring(0, $q)] = $a.Substring($q + 1); $nc++
                    }
                }
            }
        }
        if ($seeded) { $nc = -1 }          # read from the main worktree: this one writes its own
        if (-not $fl) { $fl = '-' }
        $ep = [DateTime]::new(1970, 1, 1, 0, 0, 0, ([DateTimeKind]::Utc))
        $tre = $script:WtmTaskRe; $sre = $script:WtmSlugRe; $skip = [int]([IO.FileAttributes]::ReparsePoint -bor [IO.FileAttributes]::Directory)
        $ent = [System.Collections.Generic.List[object]]::new()
        $miss = 0
        foreach ($dd in $dirs) {
            $dp = [string]$dd[0]; $dw = [string]$dd[1]; $isT = [bool]$dd[2]
            foreach ($fi in ([IO.DirectoryInfo]::new($dp)).GetFiles()) {
                if ((([int]$fi.Attributes) -band $skip) -ne 0) { continue }
                $n = $fi.Name
                if ($isT) { if (-not ($tre.IsMatch($n) -and ($n.Length -le 63))) { continue }; $k = 'T' }
                else { if (-not ($sre.IsMatch($n) -and ($n.Length -le 52))) { continue }; $k = 'F' }
                $p = $dp + '/' + $n
                if ($p.IndexOf([char]9) -ge 0) { continue }
                $s = [long]$fi.Length
                if (($s -eq 0) -and -not (Test-WikiRegularFile $p)) { continue }          # a FIFO would never answer
                if ($s -gt $script:WtmMaxBlob) { $script:WtmOversize.Add('O' + $script:WtmTab + 'wt' + $script:WtmTab + $dw + $script:WtmTab + $p.Substring($dw.Length + 1) + $script:WtmTab + [string]$s); continue }
                $m = [long][Math]::Floor(($fi.LastWriteTimeUtc - $ep).TotalSeconds)
                $c0 = $null; $ck = $p + "`t" + $s + "`t" + $m
                if ($C.TryGetValue($ck, [ref]$c0) -and ($m -lt ($wr - 1))) { if ($c0.EndsWith('0', $script:WikiOrd)) { $ent.Add($ck + "`t" + $c0) } else { $ent.Add(@($p, $dw, $k, $s, $m, $c0.Substring(0, $c0.Length - 2), '1')) } }
                else { $miss++; if ($k -ceq 'F') { $ent.Add(@($p, $dw, $k, $s, $m, '?', '1')) } else { $ent.Add(@($p, $dw, $k, $s, $m, '?', '?')) } }
            }
        }
        if ($miss -gt 0) {
            $hin = [System.Collections.Generic.List[object]]::new()
            foreach ($e in $ent) {
                if ($e -is [string]) { continue }          # a hit that does not hold the key: its row as cached
                if ($e[6] -ceq '?') {
                    $e[6] = '0'
                    if ($e[3] -gt 0) {
                        try { $bb = [IO.File]::ReadAllBytes($e[0]) } catch { Exit-WikiInternal ('reading the worktrees'' records failed: ' + (Get-WtmCut (ConvertTo-WtSan $_.Exception.Message) 400)) }
                        if ($script:WikiUtf8.GetString($bb).IndexOf($Me, $script:WikiOrd) -ge 0) { $e[6] = '1' }
                    }
                }
                if ($e[5] -ceq '?') { if ($e[6] -ceq '1') { $hin.Add($e) } else { $e[5] = '-' } }
            }
            if ($hin.Count -gt 0) {
                $sb = [System.Text.StringBuilder]::new()
                foreach ($e in $hin) { [void]$sb.Append($e[0]).Append([char]10) }
                $bl = Get-WtmGitLines @('hash-object', '--no-filters', '--stdin-paths') $sb.ToString() 'git hash-object failed (the worktrees'' records)'
                for ($i = 0; $i -lt $hin.Count; $i++) { if ($i -lt $bl.Length) { $hin[$i][5] = $bl[$i] } }
            }
        }
        if ($sc -and (($miss -gt 0) -or ($ent.Count -ne $nc))) {
            $sb = [System.Text.StringBuilder]::new()
            [void]$sb.Append('sumela-wiki team stat').Append($script:WtmTab).Append('2').Append($script:WtmTab).Append($Me).Append($script:WtmTab).Append($fl).Append($script:WtmTab).Append([string]$script:WtmEpoch).Append([char]10)
            foreach ($e in $ent) { if ($e -is [string]) { [void]$sb.Append($e).Append([char]10); continue }; [void]$sb.Append($e[0]).Append($script:WtmTab).Append([string]$e[3]).Append($script:WtmTab).Append([string]$e[4]).Append($script:WtmTab).Append($e[5]).Append($script:WtmTab).Append($e[6]).Append([char]10) }
            Write-WtmCacheFile $sc $sb.ToString()
        }
        $seen = New-WtmSet
        foreach ($r in $Known) { $f = $r.Split([char]9); if (($f[0] -ceq 'T') -or ($f[0] -ceq 'F')) { [void]$seen.Add($f[0] + [char]28 + $f[3] + [char]28 + $f[4]) } }
        foreach ($e in $ent) {
            if (($e -is [string]) -or ($e[6] -cne '1')) { continue }
            $nm = $e[0].Substring(0, $e[0].Length - 3)
            if ($e[2] -ceq 'T') { $nm = $nm.Substring($nm.LastIndexOf([char]'/') + 1) } else { $nm = $nm.Substring($nm.LastIndexOf('/_team/', $script:WikiOrd) + 7) }
            $loc = '0'; if ([string]::Equals($e[1], $script:WikiTop, $script:WikiOrd)) { $loc = '1' }
            if ($e[2] -ceq 'T') { $tw = '1'; if ($loc -ceq '1') { $tw = '0' }; $places.Add('W' + $script:WtmTab + $nm + $script:WtmTab + $e[5] + $script:WtmTab + $tw + $script:WtmTab + [string]$e[4] + $script:WtmTab + [string]$wo[$e[1]]) }
            if (-not $seen.Add($e[2] + [char]28 + $nm + [char]28 + $e[5])) {
                if ($loc -ceq '1') { $marks.Add('L' + $script:WtmTab + $e[2] + $script:WtmTab + $nm + $script:WtmTab + $e[5]) }
                continue
            }
            $tier = '1'; if ($loc -ceq '1') { $tier = '0' }
            $copies.Add((New-WtmCopy ([string]($copies.Count + 1)) $e[2] 'wt' $e[1] $nm $e[5] $loc $tier $e[0]))
        }
    }
    $pend = Get-WtmPending
    if (($null -ne $pend) -and ($pend.Key -ceq $Me) -and $pend.L1 -and $script:WtmStampRe.IsMatch($pend.Upd)) {
        $txt = '---' + "`n" + 'type: team-member' + "`n" + 'developer_key: ' + $Me + "`n" + 'branch: -' + "`n" + '---' + "`n`n" + '## Focus' + "`n" + '- ' + $pend.L1 + "`n"
        if ($pend.L2) { $txt += '- ' + $pend.L2 + "`n" }
        $txt += 'updated: ' + $pend.Upd + "`n"
        $pf = [IO.Path]::Combine((Get-WikiRT), 'pending.md')
        [IO.File]::WriteAllBytes($pf, $script:WikiUtf8.GetBytes($txt))
        $copies.Add((New-WtmCopy ([string]($copies.Count + 1)) 'F' 'pending' 'pending' ($Me + '/pending') '!' '0' '1' $pf))
    }
    $out = [System.Collections.Generic.List[string]]::new()
    foreach ($r in (Get-WtmParse $copies.ToArray() 'the worktrees'' records')) { $out.Add($r) }
    foreach ($r in $marks) { $out.Add($r) }
    foreach ($r in $places) { $out.Add($r) }
    return ,($out.ToArray())
}

function Get-WtmTiers([string]$Me, [string[]]$Rows) {
    # _wtm_tiers: Merged, the refs holding a copy of an own task with no copy in a worktree or on a
    # base whose tip HEAD's history holds; Rt, "R<TAB><base ref><TAB><committer time>" rows for the
    # bases when an own task's best tier is the bases' and two of them hold different blobs of it
    $set = New-WtmSet
    $rt = [System.Collections.Generic.List[string]]::new()
    $res = [pscustomobject]@{ Merged = $set; Rt = $rt }
    if (-not $Me) { return $res }
    $own = New-WtmSet; $r = New-WtmMap; $rs = New-WtmSet; $near = New-WtmSet; $wt = New-WtmSet
    $bb = New-WtmSet; $br = New-WtmSet; $nb = New-WtmMap; $nbr = New-WtmMap
    $addb = { param([string]$k, [string]$blob, [string]$ref)
        if ($bb.Add($k + [char]28 + $blob)) { $nb[$k] = 1 + $(if ($nb.ContainsKey($k)) { [int]$nb[$k] } else { 0 }) }
        if ($br.Add($k + [char]28 + $ref)) { $nbr[$k] = 1 + $(if ($nbr.ContainsKey($k)) { [int]$nbr[$k] } else { 0 }) } }
    foreach ($row in $Rows) {
        $f = $row.Split([char]9)
        if ($f[0] -ceq 'T') {
            if ($f[8] -ceq $Me) { [void]$own.Add($f[3]) }
            if (($f[1] -ceq 'ref') -or ($f[1] -ceq 'head')) {
                if ($rs.Add($f[3] + [char]28 + $f[2])) { if (-not $r.ContainsKey($f[3])) { $r[$f[3]] = [System.Collections.Generic.List[string]]::new() }; $r[$f[3]].Add($f[2]) }
            } elseif ($f[1] -ceq 'base') { [void]$near.Add($f[3]); & $addb $f[3] $f[4] $f[2] }
            else { [void]$near.Add($f[3]) }
        } elseif ($f[0] -ceq 'P') { [void]$near.Add($f[1]); & $addb $f[1] $f[2] $f[4] }
        elseif ($f[0] -ceq 'W') { [void]$wt.Add($f[1]) }
    }
    $refs = [System.Collections.Generic.List[string]]::new()
    $sr = New-WtmSet
    $needB = $false
    foreach ($k in $own) {
        if ((-not $wt.Contains($k)) -and $nb.ContainsKey($k) -and ([int]$nb[$k] -ge 2) -and ([int]$nbr[$k] -ge 2)) { $needB = $true }
        if ($near.Contains($k) -or -not $r.ContainsKey($k)) { continue }
        foreach ($x in $r[$k]) { if ($sr.Add($x)) { $refs.Add($x) } }
    }
    if ($refs.Count -gt 0) {
        $v = Invoke-WikiTopGit @('rev-parse', '-q', '--verify', 'HEAD^{commit}')
        if ($v.ExitCode -eq 0) {
            $g = Invoke-WikiTopGit (@('for-each-ref', '--merged=HEAD', '--format=%(refname)') + $refs.ToArray())
            if (@($g.Err).Count -gt 0) { Write-WikiGitErr $g }
            if ($g.ExitCode -ne 0) { Exit-WikiInternal 'git for-each-ref --merged failed (the refs that hold my records)' }
            foreach ($l in (Get-WikiTextLines $g.Out)) { [void]$set.Add($l) }
        }
    }
    if ($needB) {
        $g = Invoke-WikiTopGit (@('for-each-ref', '--format=R%09%(refname)%09%(committerdate:unix)') + $script:WikiBaseRefs)
        if (@($g.Err).Count -gt 0) { Write-WikiGitErr $g }
        if ($g.ExitCode -ne 0) { Exit-WikiInternal 'git for-each-ref failed (the bases'' commit times)' }
        foreach ($l in (Get-WikiTextLines $g.Out)) { if ($l.Length -gt 0) { $rt.Add($l) } }
    }
    return $res
}

function Start-WtmOverlap($RefRows, [string]$Me, [bool]$TaskBr) {
    # _wtm_overlap: My (HEAD's paths), RefP (ref -> paths), Own (ref -> dev, task). Its git log runs while
    # the caller reads the local copies; Receive-WtmOverlap adds what it says
    $res = [pscustomobject]@{ Log = $null; My = ([System.Collections.Generic.List[string]]::new()); RefP = ([System.Collections.Generic.List[object]]::new()); Own = (New-WtmMap) }
    if (-not ($TaskBr -and $script:WikiHeadBase -and ($script:WikiHeadBaseHow -cne 'unborn'))) { return $res }
    $order = [System.Collections.Generic.List[string]]::new()
    foreach ($r in $RefRows) {
        $f = $r.Split([char]9)
        if (($f[0] -cne 'T') -or ($f[1] -cne 'ref') -or (-not (Test-WtmKey $f[8])) -or ($f[8] -ceq $Me)) { continue }
        if (-not $res.Own.ContainsKey($f[2])) { $res.Own[$f[2]] = @($f[8], $f[3]); $order.Add($f[2]) }
        elseif ((Compare-WtmCp $f[3] ([string]$res.Own[$f[2]][1])) -lt 0) { $res.Own[$f[2]] = @($f[8], $f[3]) }
    }
    if ($order.Count -eq 0) { return $res }
    $d = Invoke-WikiTopGit @('diff', '--name-only', '--no-renames', ($script:WikiHeadBase + '...HEAD'))
    if (@($d.Err).Count -gt 0) { Write-WikiGitErr $d }
    if ($d.ExitCode -ne 0) { Exit-WikiInternal 'git diff failed (the paths this branch changed)' }
    foreach ($l in (Get-WikiTextLines $d.Out)) { $res.My.Add($l) }
    if ($res.My.Count -eq 0) { return $res }
    $sb = [System.Text.StringBuilder]::new()
    foreach ($x in $order) { [void]$sb.Append($x).Append([char]10) }
    foreach ($b in $script:WikiBaseRefs) { [void]$sb.Append('^').Append($b).Append([char]10) }
    [void]$sb.Append('^HEAD').Append([char]10)
    $res.Log = Start-WikiGitRaw @('log', '--stdin', '--no-renames', '--name-only', '--source', '--format=%x01%S') $sb.ToString()
    return $res
}
function Receive-WtmOverlap($Res) {
    if ($null -eq $Res.Log) { return $res }
    $lg = Receive-WtmGitLines $res.Log 'git log failed (the paths the pushed refs changed)'
    $cur = ''; $seen = New-WtmSet
    foreach ($l in $lg) {
        if ($l.StartsWith([string][char]1, $script:WikiOrd)) { $cur = $l.Substring(1); continue }
        if (($l.Length -eq 0) -or ($cur.Length -eq 0)) { continue }
        if ($seen.Add($cur + [char]28 + $l)) { $res.RefP.Add(@($cur, $l)) }
    }
    return $res
}

# --- The view (_WTM_AWK_VIEW) -------------------------------------------------------------------

function Get-WtmRk([string]$U) { if (($U -ceq '-') -or ($U.Length -eq 0) -or ((Compare-WtmCp $U $script:WtNow) -gt 0)) { return '' }; return $U }
function Test-WtmAhd([string]$U) { return (($U -cne '-') -and ($U.Length -gt 0) -and ((Compare-WtmCp $U $script:WtNow) -gt 0)) }
function Test-WtmTBeats($I, $J, [bool]$Own) {
    if ($Own -and ($I.Ti -ne $J.Ti)) { return ($I.Ti -lt $J.Ti) }
    $c = Compare-WtmCp (Get-WtmRk $I.Un) (Get-WtmRk $J.Un)
    if ($c -ne 0) { return ($c -gt 0) }
    $a = Test-WtmAhd $I.U; $b = Test-WtmAhd $J.U
    if ($a -ne $b) { return (-not $a) }
    return ((Compare-WtmCp $I.B $J.B) -lt 0)
}
function Test-WtmFBeats($I, $J) {
    $c = Compare-WtmCp (Get-WtmRk $I.U) (Get-WtmRk $J.U)
    if ($c -ne 0) { return ($c -gt 0) }
    $a = Test-WtmAhd $I.U; $b = Test-WtmAhd $J.U
    if ($a -ne $b) { return (-not $a) }
    return ((Compare-WtmCp $I.B $J.B) -lt 0)
}
function Get-WtmDay([string]$R) { if ($R.Length -eq 0) { return '-' }; return (Get-WtmCx (Get-WtmCut $R 10) 10) }

function Get-WtmView($Win, $Ovd, [string[]]$Rows, [string]$Me, [string]$Mode, [int]$SCap) {
    $Sep = $script:WtmDot; $MD = $script:WtmMd
    $c14 = $script:WtmC14; $c30 = $script:WtmC30
    $tg = New-WtmMap; $names = [System.Collections.Generic.List[string]]::new()
    $fg = New-WtmMap; $fnames = [System.Collections.Generic.List[string]]::new()
    # an own task's places (P: a base's or a ref's; W: a worktree's), the refs' commit times (R and
    # the window) and each copy by (name, blob): THE TEAM VIEW's binding of an own task
    $pg = New-WtmMap; $rtm = [System.Collections.Generic.Dictionary[string,long]]::new([StringComparer]::Ordinal); $tk = New-WtmMap
    foreach ($x in @($Win)) { if ($null -ne $x) { $rtm[[string]$x.Ref] = [long]$x.Date } }
    foreach ($row in $Rows) {
        $f = $row.Split([char]9)
        if (($f[0] -ceq 'R') -and ($f.Length -eq 3)) { $rv = [long]0; [void][long]::TryParse($f[2], [ref]$rv); $rtm[$f[1]] = $rv; continue }
        if ((($f[0] -ceq 'P') -and ($f.Length -eq 5)) -or (($f[0] -ceq 'W') -and ($f.Length -eq 6))) {
            if ($f[0] -ceq 'P') { $o = [pscustomobject]@{ B = $f[2]; T = [int]$f[3]; R = $true; X = [long]0; W = $f[4] } }
            else { $xv = [long]0; [void][long]::TryParse($f[4], [ref]$xv); $o = [pscustomobject]@{ B = $f[2]; T = [int]$f[3]; R = $false; X = $xv; W = ([long]$f[5]).ToString('0000000000', [Globalization.CultureInfo]::InvariantCulture) } }
            if (-not $pg.ContainsKey($f[1])) { $pg[$f[1]] = [System.Collections.Generic.List[object]]::new() }
            $pg[$f[1]].Add($o); continue
        }
        if (($f[0] -ceq 'T') -and ($f.Length -eq 21)) {
            $o = [pscustomobject]@{ S = $f[1]; N = $f[3]; B = $f[4]; L = $f[5]; Ti = [int]$f[6]; St = $f[7]; O = $f[8]; U = $f[9]; Un = $f[10]; Tt = $f[11]; C = $f[12]; Cs = $f[13]; Cb = $f[14]; Cn = $f[15]; Rk = $f[17]; Os = $f[18]; Ob = $f[19]; On = $f[20] }
            if (-not $tg.ContainsKey($f[3])) { $tg[$f[3]] = [System.Collections.Generic.List[object]]::new(); $names.Add($f[3]) }
            $tg[$f[3]].Add($o)
            $tk[$f[3] + [char]28 + $f[4]] = $o
        } elseif (($f[0] -ceq 'F') -and ($f.Length -eq 13)) {
            $i = $f[3].IndexOf([char]'/'); if ($i -lt 0) { $d0 = $f[3] } else { $d0 = $f[3].Substring(0, $i) }
            if (-not ($f[7] -ceq $d0)) { continue }
            $o = [pscustomobject]@{ S = $f[1]; B = $f[4]; Ti = [int]$f[6]; Br = $f[8]; U = $f[9]; L1 = $f[10]; L2 = $f[11] }
            if (-not $fg.ContainsKey($d0)) { $fg[$d0] = [System.Collections.Generic.List[object]]::new(); $fnames.Add($d0) }
            $fg[$d0].Add($o)
        }
    }
    $DV = New-WtmMap; $DEVS = [System.Collections.Generic.List[string]]::new()
    $DT = New-WtmMap
    $addev = { param([string]$d, [string]$r)
        if (-not $DV.ContainsKey($d)) { $DV[$d] = $r; $DEVS.Add($d) } elseif ((Compare-WtmCp $r ([string]$DV[$d])) -gt 0) { $DV[$d] = $r } }
    foreach ($nm in $names) {
        $ix = $tg[$nm]; $w = $null; $own = $false
        foreach ($i in $ix) { if ($Me -and ($i.O -ceq $Me)) { $own = $true } }
        if ($own -and $pg.ContainsKey($nm)) {
            $bt = -1; $bd = ''; $bx = [long]0; $bw = ''; $bh = $false
            foreach ($q in $pg[$nm]) {
                $kk = $nm + [char]28 + $q.B
                if (-not $tk.ContainsKey($kk)) { continue }
                $i = $tk[$kk]
                if ($q.R) { $x = [long]0; if ($rtm.ContainsKey($q.W)) { $x = $rtm[$q.W] } } else { $x = $q.X }
                if (($script:WtmEpoch -gt 0) -and ($x -gt $script:WtmEpoch)) { $x = [long]$script:WtmEpoch }
                if ($null -ne $script:WtmOwnOut) {
                    # a place of a copy of an own task (lib/wiki-team.sh: WTM_OWN_OUT)
                    if (-not $q.R) { $ok = 'w'; $op = $script:WtmWtOrder[[int]$q.W] } else { $op = $q.W; if ($q.T -eq 2) { $ok = 'b' } elseif ($q.W.StartsWith('refs/heads/', $script:WikiOrd)) { $ok = 'h' } else { $ok = 'r' } }
                    $script:WtmOwnOut.Add([pscustomobject]@{ Key = $nm; Kind = $ok; Place = $op; Ord = $q.W; Blob = $i.B; Status = $i.St; Owner = $i.O; Upd = $i.Un; RDate = $i.Rk; Sec = $x; CpS = $i.Os; CpB = $i.Ob; CpN = $i.On; Title = $i.Tt })
                }
                $hd = ($q.T -eq 4) -and ([string]$i.O -ceq $Me) -and ([string]$q.W).StartsWith('refs/heads/', $script:WikiOrd)
                $better = $false
                if ($bt -lt 0) { $better = $true }
                elseif ($q.T -ne $bt) { $better = ($q.T -lt $bt) }
                else {
                    $c = Compare-WtmCp $i.Rk $bd
                    if ($hd -ne $bh) { $better = $hd }
                    elseif ($c -ne 0) { $better = ($c -gt 0) }
                    elseif ($x -ne $bx) { $better = ($x -gt $bx) }
                    else { $better = ((Compare-WtmCp $q.W $bw) -lt 0) }
                }
                if ($better) { $w = $i; $bh = $hd; $bt = $q.T; $bd = $i.Rk; $bx = $x; $bw = $q.W }
            }
        }
        if ($null -eq $w) { foreach ($i in $ix) { if (($null -eq $w) -or (Test-WtmTBeats $i $w $own)) { $w = $i } } }
        $cb = $null
        if ($own) { if ($w.Os -cne '-') { $cb = $w } }
        else {
            foreach ($i in $ix) {
                if ((-not ($i.C -ceq $w.C)) -or ($i.Cs -ceq '-')) { continue }
                if ($null -eq $cb) { $cb = $i; continue }
                $c = Compare-WtmCp $i.Cs $cb.Cs
                if ($c -eq 0) { $c = -(Compare-WtmCp $i.B $cb.B) }
                if ($c -gt 0) { $cb = $i }
            }
        }
        $st = $w.St
        if (($st -ceq 'done') -or ($st -ceq 'abandoned')) { continue }
        $mine = ($Me -and ($w.O -ceq $Me)); $r = Get-WtmRk $w.Un; $stl = $false
        if (-not $mine) { if (($r.Length -eq 0) -or ((Compare-WtmCp $r $c30) -lt 0)) { continue }; if ((Compare-WtmCp $r $c14) -lt 0) { $stl = $true } }
        $d = '-'; if (Test-WtmKey $w.O) { $d = $w.O }
        $cbb = '-'; $cnn = '-'; if ($null -ne $cb) { if ($own) { $cbb = $cb.Ob; $cnn = $cb.On } else { $cbb = $cb.Cb; $cnn = $cb.Cn } }
        $v = [pscustomobject]@{ D = $d; N = $nm; R = $r; S = $st; Stl = $stl; T = $w.Tt; Cb = $cbb; Cn = $cnn }
        if (-not $DT.ContainsKey($d)) { $DT[$d] = [System.Collections.Generic.List[object]]::new() }
        $DT[$d].Add($v)
        & $addev $d $r
    }
    $FOC = New-WtmMap
    foreach ($d0 in $fnames) {
        $w = $null; $oo = $false
        if ($Me -and ($d0 -ceq $Me)) { foreach ($i in $fg[$d0]) { if ($i.Ti -le 1) { $oo = $true } } }
        foreach ($i in $fg[$d0]) { if ($oo -and ($i.Ti -gt 1)) { continue }; if (($null -eq $w) -or (Test-WtmFBeats $i $w)) { $w = $i } }
        $mine = ($Me -and ($d0 -ceq $Me)); $r = Get-WtmRk $w.U; $stl = $false
        if (-not $mine) { if (($r.Length -eq 0) -or ((Compare-WtmCp $r $c30) -lt 0)) { continue }; if ((Compare-WtmCp $r $c14) -lt 0) { $stl = $true } }
        $FOC[$d0] = [pscustomobject]@{ L1 = $w.L1; L2 = $w.L2; R = $r; Stl = $stl; P = ($w.S -ceq 'pending'); Br = $w.Br }
        & $addev $d0 $r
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
    $TopRel = $script:WikiTopRel
    $MY = New-WtmSet
    foreach ($p in $Ovd.My) { if (($p.Length -gt 0) -and (-not $p.StartsWith($TopRel + '/', $script:WikiOrd))) { [void]$MY.Add($p) } }
    $RP = New-WtmMap
    foreach ($x in $Ovd.RefP) {
        if ($x[1].StartsWith($TopRel + '/', $script:WikiOrd) -or (-not $MY.Contains($x[1]))) { continue }
        if (-not $RP.ContainsKey($x[0])) { $RP[$x[0]] = [System.Collections.Generic.List[string]]::new() }
        if (-not $RP[$x[0]].Contains($x[1])) { $RP[$x[0]].Add($x[1]) }
    }
    $OVL = [System.Collections.Generic.List[object]]::new()
    foreach ($x in $Win) {
        if ($x.Kind -cne 'p') { continue }
        $r = $x.Ref
        if ((-not $Ovd.Own.ContainsKey($r)) -or (-not $RP.ContainsKey($r))) { continue }
        $ps = $RP[$r].ToArray()
        [Array]::Sort($ps, [Comparison[string]]{ param($a, $b) return (Compare-WtmCp $a $b) })
        $OVL.Add([pscustomobject]@{ P = $ps[0]; D = [string]$Ovd.Own[$r][0]; N = [string]$Ovd.Own[$r][1]; R = (Get-WtmShort $r); M = ($ps.Length - 1) })
    }
    $sbo = [System.Text.StringBuilder]::new()
    $emit = { param([string]$s) [void]$sbo.Append($s).Append([char]10) }
    $ovline = { param($o, [int]$wd)
        $s = 'overlap: ' + (Get-WtmCx $o.P $wd) + ' ' + $Sep + ' also changed by ' + (Get-WtmCx $o.D 40) + ' (' + (Get-WtmCx $o.N 60) + ') on ' + (Get-WtmCx $o.R 60)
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
        & $emit $script:WtmHdr
        $shown = 0
        foreach ($d in $devArr) {
            if (($Mode -ceq 'mine') -and ($d -cne $Me)) { continue }
            $shown++
            $line = Get-WtmCx (& $dlab $d) 40
            if ($d -ceq $Me) { $line += ' (you)' }
            $line += ' ' + $Sep + ' focus: '
            if ($FOC.ContainsKey($d)) {
                $fo = $FOC[$d]
                $line += (Get-WtmCx $fo.L1 120)
                if ($fo.L2.Length -gt 0) { $line += ' / ' + (Get-WtmCx $fo.L2 120) }
                $line += ' ' + $Sep + ' ' + (Get-WtmDay $fo.R)
                if (($fo.Br -cne '-') -and ($fo.Br.Length -gt 0)) { $line += ' ' + $Sep + ' ' + (Get-WtmCx $fo.Br 40) }
                if ($fo.Stl) { $line += ' ' + $Sep + ' stale' }
                if ($fo.P) { $line += ' ' + $Sep + ' pending (team focus --flush on a task branch writes it)' }
            } else { $line += '-' }
            & $emit $line
            $ts = @(); if ($DT.ContainsKey($d)) { $ts = & $sortTasks $DT[$d] }
            $nt = @($ts).Count
            for ($k = 0; ($k -lt $nt) -and ($k -lt 6); $k++) {
                $v = $ts[$k]
                $l = '  ' + (Get-WtmCx $v.N 60) + ' ' + $Sep + ' ' + (Get-WtmCx $v.S 20) + ' ' + $Sep + ' ' + (Get-WtmDay $v.R)
                if ($v.Stl) { $l += ' ' + $Sep + ' stale' }
                $l += ' ' + $Sep + ' ' + (Get-WtmCx $v.T 60) + ' ' + $Sep + ' next: '
                if ($v.Cn -ceq '-') { $l += '-' } else { $l += (Get-WtmCx $v.Cn 100) + ' (' + (Get-WtmCx $v.Cb 40) + ')' }
                & $emit $l
            }
            if ($nt -gt 6) { & $emit ('  +' + ($nt - 6) + ' more ' + $MD + ' task list') }
            if (($nt -eq 0) -and ($Mode -ceq 'mine')) { & $emit '  (no open task)' }
        }
        if ($shown -eq 0) { & $emit '(no open task and no focus on the base or the pushed branches)' }
        for ($i = 0; ($i -lt $OVL.Count) -and ($i -lt 5); $i++) { & $emit (& $ovline $OVL[$i] 80) }
        return $sbo.ToString()
    }
    # --section
    $H = Get-WtmCut $script:WtmSHdr 100
    $SL = [System.Collections.Generic.List[string]]::new(); $SD = [System.Collections.Generic.List[string]]::new()
    foreach ($d in $devArr) {
        if ($SL.Count -ge 4) { break }
        $na = 0; $np = 0; $nx = 0; $ns = 0; $k = 0
        if ($DT.ContainsKey($d)) { foreach ($v in $DT[$d]) { $k++; if ($v.S -ceq 'active') { $na++ } elseif ($v.S -ceq 'paused') { $np++ } else { $nx++ }; if ($v.Stl) { $ns++ } } }
        $line = Get-WtmCx (& $dlab $d) 40
        if ($d -ceq $Me) { $line += ' (you)' }
        $line += ': '
        if ($d -ceq $Me) { $line += 'focus: ' }          # no count: the digest lists the reader's tasks itself
        elseif ($k -eq 0) { $line += 'no open task' }
        else {
            $line += [string]$na + ' active, ' + $np + ' paused'
            if ($nx) { $line += ', ' + $nx + ' other' }
            if ($ns) { $line += ' (' + $ns + ' stale)' }
        }
        if ($d -cne $Me) { $line += ' ' + $Sep + ' focus: ' }
        if ($FOC.ContainsKey($d)) { $line += (Get-WtmCx $FOC[$d].L1 64) } else { $line += '-' }
        $SL.Add((Get-WtmCut $line 64)); $SD.Add($d)
    }
    $nov = [Math]::Min($OVL.Count, 2)
    $OL = [System.Collections.Generic.List[string]]::new()
    for ($i = 0; $i -lt $nov; $i++) { $OL.Add((Get-WtmCut ('overlap: ' + (Get-WtmCx $OVL[$i].P 30) + ' ' + $Sep + ' ' + (Get-WtmCx $OVL[$i].D 40) + ' (' + (Get-WtmCx $OVL[$i].N 60) + ')') 64)) }
    $drop = ($devArr.Length - $SL.Count) + ($OVL.Count - $nov)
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

# --- show and the library entry -------------------------------------------------------------------

function Get-WikiTeamText([string]$Mode, [bool]$All, [string[]]$ForEachRef, [string[]]$Worktrees, [string]$CommonDir, [string]$GitPath) {
    # wiki_team_text: the view as show prints it; exits as show does. -ForEachRef, -Worktrees,
    # -CommonDir and -GitPath: what the caller read already (lib/wiki-team.sh: LIBRARY ENTRY)
    $cap = 8; if ($All) { $cap = 20 }
    if (-not (Initialize-WikiWorkTree)) { Exit-WikiRefuse ('team show: ' + (Get-WtmCut (ConvertTo-WtSan $script:WikiRoot) 400) + ' is not in a git work tree') }
    if (-not $script:WikiTopRel) { Exit-WikiRefuse ('team show: the wiki (' + (Get-WtmCut (ConvertTo-WtSan $script:WikiDir) 400) + ') is outside this install''s git work tree; focus files and the team view live in the repository''s history') }
    if ($CommonDir) { $script:WtmCommon = $CommonDir }
    if ($GitPath) { $script:WtmGitPath = $GitPath }
    [void](Get-WikiBudget 'wiki-output' 'digest-team')
    $script:WtmSectionCap = [int](Get-WikiBudget 'wiki-output' 'digest-team-section')
    [void](Get-WikiRT)
    $script:WtmEpoch = Get-WikiUnixNow
    $script:WtNow = Get-WtmIso $script:WtmEpoch
    $script:WtNow1 = Get-WtmIso ($script:WtmEpoch + 86400)
    $script:WtmC14 = Get-WtmIso ($script:WtmEpoch - 14 * 86400)
    $script:WtmC30 = Get-WtmIso ($script:WtmEpoch - 30 * 86400)
    $script:WtmOversize = [System.Collections.Generic.List[string]]::new()
    Initialize-WtmCfg
    $me = $script:WtmMe
    if (($Mode -ceq 'mine') -and (-not $me)) { Exit-WikiRefuse 'team show --mine: sumela.devKey is not set (or not a key), so nothing counts as yours: team key --detect, then team key --write <key>' }
    if (-not (Import-WikiBases)) { Exit-WikiInternal 'cannot read the bases (git''s message is above)' }
    if (-not $script:WikiFirstBase) { Exit-WikiRefuse 'team show: this clone has no base (bases --show says why; bases --detect proposes one), and the team view is read from the base' }
    if (-not (Find-WikiHeadBase)) { Exit-WikiInternal 'cannot read HEAD and the bases (git''s message is above)' }
    $taskBr = ([bool]$script:WikiHeadRef) -and (-not $script:WikiHeadOnBase)
    if (-not $me) {
        if ($script:WtmMeRaw) { Write-WikiNotice 'team-no-key' 'team: sumela.devKey is not a key ([a-z0-9-], at most 40), so your local work is not in the team view: team key --detect, then team key --write <key>' }
        else { Write-WikiNotice 'team-no-key' 'team: sumela.devKey is not set, so your local work is not in the team view: team key --detect, then team key --write <key>' }
    }
    Initialize-WtmPaths
    Set-WtmFetchTime
    Get-WtmFeeds
    $refs = Get-WtmRefs $ForEachRef
    $log = Start-WtmRefLog $refs
    $base = Get-WtmBaseRows
    $refRows = Get-WtmRefRows $refs $cap $log
    $ov = Start-WtmOverlap $refRows $me $taskBr
    $win = $script:WtmWin
    $loc = Get-WtmLocalRows $me ([string[]](@($base) + @($refRows))) $Worktrees
    $ti = Get-WtmTiers $me ([string[]](@($base) + @($refRows) + @($loc)))
    $merged = $ti.Merged
    $ov = Receive-WtmOverlap $ov
    # one copy per (kind, name, blob), this checkout's mark and the tiers set; the notices
    $at = New-WtmMap
    $rowsOut = [System.Collections.Generic.List[string]]::new()
    $tiers = [System.Collections.Generic.List[int]]::new()
    $xs = [System.Collections.Generic.List[string]]::new()
    $setcol = { param([int]$j, [int]$c, [string]$v) $g = $rowsOut[$j].Split([char]9); $g[$c] = $v; $rowsOut[$j] = [string]::Join($script:WtmTab, $g) }
    $allRows = @($base) + @($refRows) + @($loc) + @($ti.Rt.ToArray())
    $ownN = New-WtmSet
    if ($me) { foreach ($row in $allRows) { if ($row.StartsWith('T' + $script:WtmTab, $script:WikiOrd)) { $f = $row.Split([char]9); if ($f[8] -ceq $me) { [void]$ownN.Add($f[3]) } } } }
    $pl = [System.Collections.Generic.List[string]]::new()
    foreach ($row in $allRows) {
        $f = $row.Split([char]9)
        if ($f[0] -ceq 'X') { $xs.Add($row); continue }
        if (($f[0] -ceq 'P') -or ($f[0] -ceq 'W')) { if ($ownN.Contains($f[1])) { $pl.Add($row) }; continue }
        if ($f[0] -ceq 'R') { $pl.Add($row); continue }
        if ($f[0] -ceq 'L') {
            $k = $f[1] + [char]28 + $f[2] + [char]28 + $f[3]
            if ($at.ContainsKey($k)) { $j = [int]$at[$k]; & $setcol $j 5 '1'; & $setcol $j 6 '0' }
            continue
        }
        if (($f[0] -cne 'T') -and ($f[0] -cne 'F')) { continue }
        if (($f[0] -ceq 'T') -and (($f[1] -ceq 'head') -or ($f[1] -ceq 'wt')) -and -not $ownN.Contains($f[3])) { continue }
        if (($f[0] -ceq 'F') -and (($f[1] -ceq 'head') -or ($f[1] -ceq 'wt')) -and ($f[7] -cne $me)) { continue }
        if ($f[0] -ceq 'F') {
            $i = $f[3].IndexOf([char]'/'); if ($i -lt 0) { $d0 = $f[3] } else { $d0 = $f[3].Substring(0, $i) }
            if ($f[7] -cne $d0) { $xs.Add('M' + $script:WtmTab + $row); continue }
        }
        if ((($f[1] -ceq 'ref') -or ($f[1] -ceq 'head')) -and $merged.Contains($f[2])) { $f[6] = '3'; $row = [string]::Join($script:WtmTab, $f) }
        if (($f[0] -ceq 'T') -and ($f[1] -cne 'wt') -and $ownN.Contains($f[3])) { $pl.Add('P' + $script:WtmTab + $f[3] + $script:WtmTab + $f[4] + $script:WtmTab + $f[6] + $script:WtmTab + $f[2]) }
        $k = $f[0] + [char]28 + $f[3] + [char]28 + $f[4]
        if ($at.ContainsKey($k)) {
            $j = [int]$at[$k]
            if ($f[5] -ceq '1') { & $setcol $j 5 '1'; & $setcol $j 6 '0'; $tiers[$j] = 0 }
            elseif ([int]$f[6] -lt $tiers[$j]) { & $setcol $j 6 $f[6]; $tiers[$j] = [int]$f[6] }
            continue
        }
        $at[$k] = $rowsOut.Count
        $rowsOut.Add($row); $tiers.Add([int]$f[6])
    }
    $notes = [System.Collections.Generic.List[string]]::new()
    $where = { param([string]$s, [string]$w) if ($s -ceq 'wt') { return ('worktree ' + $w) }; return (Get-WtmShort $w) }
    $c = { param([string]$s, [int]$n) return (Get-WtmCut (ConvertTo-WtSan $s) $n) }
    foreach ($x in @($xs) + @($script:WtmOversize)) {
        $f = $x.Split([char]9)
        if ($f[0] -ceq 'X') { $t = 'team: the record ' + (& $c $f[3] 60) + ' on ' + (& $c (& $where $f[1] $f[2]) 200) + ' has a tab in its task, status, owner_key or created line; it is left out of the view' }
        elseif ($f[0] -ceq 'M') { $t = 'team: the focus file _team/' + (& $c $f[4] 100) + '.md on ' + (& $c (& $where $f[2] $f[3]) 200) + ' names developer_key ' + (& $c $f[8] 40) + ', not its directory; it is left out of the view' }
        else { $t = 'team: ' + (& $c $f[3] 120) + ' on ' + (& $c (& $where $f[1] $f[2]) 200) + ' is ' + $f[4] + ' B, over the ' + $script:WtmMaxBlob + ' B a record or focus file may be; it is left out of the view' }
        if (-not $notes.Contains($t)) { $notes.Add($t) }
    }
    $na = $notes.ToArray()
    [Array]::Sort($na, [Comparison[string]]{ param($a, $b) return (Compare-WtmCp $a $b) })
    $nl = [System.Collections.Generic.List[string]]::new()
    foreach ($t in $na) { $nl.Add($t) }
    if ($script:WtmFuture -gt 0) { $nl.Add('team: ' + $script:WtmFuture + ' pushed ref(s) dated after tomorrow are left out of the view') }
    foreach ($t in $nl) { Write-WikiNotice 'team-view' $t }
    $text = Get-WtmView $win $ov ([string[]](@($rowsOut.ToArray()) + @($pl.ToArray()))) $me $Mode $script:WtmSectionCap
    Add-WtmHeld $me $refs
    if ($Mode -ceq 'section') {
        if ($script:WikiUtf8.GetByteCount($text) -gt $script:WtmSectionCap) { Exit-WikiInternal ('the team section broke its bound (' + $script:WtmSectionCap + ' B)') }
        return $text
    }
    $f = [IO.Path]::Combine((Get-WikiRT), 'view.' + [IO.Path]::GetRandomFileName())
    [IO.File]::WriteAllBytes($f, $script:WikiUtf8.GetBytes($text))
    return $script:WikiUtf8.GetString((Get-WikiCapSection $f ([int](Get-WikiBudget 'wiki-output' 'digest-team')) 'team show --mine; task list'))
}

# --- Entry point ---------------------------------------------------------------------------------

$script:WtmCfgDone = $false; $script:WtmCommon = ''; $script:WtmGitPath = ''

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
        if ($ok) {
            Write-WikiOut (Get-WikiTeamText $mode $all $null $null '' '')
            return 0
        }
    }
    return (Invoke-WikiBash (@('team') + $a))
}
