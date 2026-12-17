# lib/wiki-search.ps1 - sumela-wiki.ps1 search (R1-18), twin of lib/wiki-search.sh, which documents
# the subcommand: the same lines on stdout and stderr, byte for byte, and the same exit codes.
# Dot-sourced by the dispatcher. Read-only. Keep this file ASCII-only. Its per-line state, class
# WikiSearchState, lives in lib/wiki-lookup.ps1: PowerShell resolves the types a class names when
# it parses the file that holds the class, before a dot-source in that file has run.

. ([IO.Path]::Combine($script:WikiToolDir, 'lib/wiki-lookup.ps1'))

function Invoke-WikiSearch([string[]]$Arguments) {
    $a = @($Arguments)
    $known = @('wiki', 'tasks', 'summaries', 'specs', 'plans', 'archive', 'reviews')
    $query = ''
    $deep = $false; $limit = 0; $hasLimit = $false
    $types = New-Object System.Collections.Generic.List[string]
    $typed = $false
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    $k = 0
    while ($k -lt $a.Count) {
        $o = [string]$a[$k]
        if ([string]::Equals($o, '--deep', [StringComparison]::Ordinal)) {
            if (-not $seen.Add($o)) { Exit-WikiUsage 'search: --deep is given twice' }
            $deep = $true; $k++; continue
        }
        if ([string]::Equals($o, '--type', [StringComparison]::Ordinal) -or [string]::Equals($o, '--limit', [StringComparison]::Ordinal)) {
            if (-not $seen.Add($o)) { Exit-WikiUsage ('search: ' + $o + ' is given twice') }
            if ($k + 1 -ge $a.Count) { Exit-WikiUsage ('search: ' + $o + ' needs a value') }
            $v = [string]$a[$k + 1]
            if ([string]::Equals($o, '--limit', [StringComparison]::Ordinal)) {
                if (-not [regex]::IsMatch($v, '\A[1-9][0-9]{0,5}\z')) { Exit-WikiUsage ("search: --limit takes a whole number from 1, not '" + (ConvertTo-WikiSafe $v) + "'") }
                $limit = [int]$v; $hasLimit = $true
            } else {
                $typed = $true
                foreach ($t in $v.Split([char[]]@([char]44, [char]32, [char]9, [char]10), [StringSplitOptions]::RemoveEmptyEntries)) {
                    if ($known -cnotcontains $t) { Exit-WikiUsage ("search: --type takes " + [string]::Join(', ', $known) + ", not '" + (ConvertTo-WikiSafe $t) + "'") }
                    if (-not $types.Contains($t)) { $types.Add($t) }
                }
                if ($types.Count -eq 0) { Exit-WikiUsage 'search: --type needs a collection' }
            }
            $k += 2; continue
        }
        if ([string]::Equals($o, '--', [StringComparison]::Ordinal)) {
            for ($j = $k + 1; $j -lt $a.Count; $j++) { if ($query.Length -gt 0) { $query += ' ' }; $query += [string]$a[$j] }
            break
        }
        if ($o.StartsWith('-', [StringComparison]::Ordinal)) { Exit-WikiUsage ("search: unknown option '" + (ConvertTo-WikiSafe $o) + "' (--type, --deep, --limit)") }
        if ($query.Length -gt 0) { $query += ' ' }
        $query += $o
        $k++
    }
    if ($query.Length -eq 0) { Exit-WikiUsage 'search takes "<terms>" [--type T] [--deep] [--limit N]' }
    $terms = Get-WikiLookupTerms $query
    if ($terms.Length -eq 0) { Exit-WikiUsage ("search: '" + (ConvertTo-WikiSafe $query) + "' holds no term") }
    if (-not [IO.Directory]::Exists($script:WikiDir)) { Exit-WikiRefuse ('search: no wiki directory at ' + (ConvertTo-WikiSafe $script:WikiRel) + ' (WIKI_PATH)') }
    $cap = [int](Get-WikiBudget 'wiki-output' 'search')
    $linesBudget = Get-WikiBudget 'wiki-output' 'search' 'lines'
    if ([string]::Equals($linesBudget, '-', [StringComparison]::Ordinal)) { $maxLines = 20 } else { $maxLines = [int]$linesBudget }
    if ((-not $hasLimit) -or ($limit -gt $maxLines)) { $limit = $maxLines }
    if ($types.Count -eq 0) {
        foreach ($t in @('wiki', 'tasks', 'summaries', 'specs', 'plans')) { $types.Add($t) }
        if ($deep) { $types.Add('archive') }
    }
    $art = Get-WikiLookupArtifacts
    $wikiDir = (Get-WikiLookupSlash $script:WikiDir).TrimEnd('/')
    $sumDir = (Get-WikiLookupSlash $script:WikiSummariesDir).TrimEnd('/')
    $rootDir = (Get-WikiLookupSlash $script:WikiRoot).TrimEnd('/')
    # Collections that are links (or lie under one) are not read, with one notice each [R1-18 review].
    if ($types.Contains('tasks')) { [void](Get-WikiLookupCollection 'tasks' $wikiDir ($wikiDir + '/_tasks')) }
    if ($types.Contains('archive')) { [void](Get-WikiLookupCollection 'archive' $wikiDir ($wikiDir + '/archive')) }
    $sdir = ''
    if ($types.Contains('summaries')) {
        if (($sumDir + '/').StartsWith($wikiDir + '/', [StringComparison]::Ordinal)) { [void](Get-WikiLookupCollection 'summaries' $wikiDir $sumDir) }
        elseif (($sumDir + '/').StartsWith($rootDir + '/', [StringComparison]::Ordinal)) { $sdir = Get-WikiLookupCollection 'summaries' $rootDir $sumDir }
        else { $sdir = $sumDir }
    }
    $specs = ''; $plans = ''; $reviews = ''
    if ($types.Contains('specs')) { $specs = Get-WikiLookupCollection 'specs' $rootDir ($art + '/specs') }
    if ($types.Contains('plans')) { $plans = Get-WikiLookupCollection 'plans' $rootDir ($art + '/plans') }
    if ($types.Contains('reviews')) { $rv = Get-WikiLookupReviews; $reviews = Get-WikiLookupCollection 'reviews' $rv[0] $rv[1] }
    $list = New-Object System.Collections.Generic.List[object]
    foreach ($p in (Get-WikiLookupMdFiles $wikiDir -Deep)) { $list.Add(@('w', $p)) }
    if ($sdir.Length -gt 0) { foreach ($p in (Get-WikiLookupMdFiles $sdir -Deep)) { $list.Add(@('summaries', $p)) } }
    if ($specs.Length -gt 0) { foreach ($p in (Get-WikiLookupMdFiles $specs)) { $list.Add(@('specs', $p)) } }
    if ($plans.Length -gt 0) { foreach ($p in (Get-WikiLookupMdFiles $plans)) { $list.Add(@('plans', $p)) } }
    if ($reviews.Length -gt 0) { foreach ($p in (Get-WikiLookupMdFiles $reviews)) { $list.Add(@('reviews', $p)) } }

    $st = [WikiSearchState]::new($terms, (Get-WikiLookupKey $wikiDir))
    $files = [System.Collections.Generic.List[object]]::new()
    $root = (Get-WikiLookupSlash $script:WikiRoot).TrimEnd('/') + '/'
    foreach ($e in $list) {
        $c = $e[0]; $p = $e[1]; $cls = 'page'
        if ([string]::Equals($c, 'w', [StringComparison]::Ordinal)) {
            $r = $p.Substring($wikiDir.Length + 1)
            $b = $r.Substring($r.LastIndexOf([char]47) + 1)
            if ($p.StartsWith($sumDir + '/', [StringComparison]::Ordinal)) { $c = 'summaries' }
            elseif ($r.StartsWith('archive/', [StringComparison]::Ordinal)) { $c = 'archive' }
            elseif ($r.StartsWith('_team/', [StringComparison]::Ordinal)) { continue }
            elseif ($r.StartsWith('_tasks/', [StringComparison]::Ordinal)) { $c = 'tasks'; $cls = 'task' }
            else {
                $c = 'wiki'
                if ([regex]::IsMatch($r, '\A_[^/]*/') -or [string]::Equals($r, '_LOG.md', [StringComparison]::Ordinal) -or [string]::Equals($r, '_SCHEMA.md', [StringComparison]::Ordinal)) { if (-not $deep) { continue } }
                elseif ($b.StartsWith('_INDEX', [StringComparison]::Ordinal) -or $b.StartsWith('_SEARCH_INDEX', [StringComparison]::Ordinal)) { $cls = 'index' }
            }
        }
        if (-not $types.Contains($c)) { continue }
        $files.Add(@($p, $cls))
        if ($p.StartsWith($root, [StringComparison]::Ordinal)) { [void]$st.Docs.Add($p.Substring($root.Length)) } else { [void]$st.Docs.Add($p) }
    }
    $dateKeys = @('date', 'session_date', 'created', 'date_created', 'date_updated', 'reviewed_at')
    $dates = [System.Collections.Generic.Dictionary[string, string]]::new([StringComparer]::Ordinal)
    $fd = [System.Collections.Generic.Dictionary[string, string]]::new([StringComparer]::Ordinal)
    $blank = [char[]]@([char]32, [char]9)
    foreach ($e in $files) {
        $p = $e[0]; $cls = $e[1]
        $key = $p
        if ($p.StartsWith($root, [StringComparison]::Ordinal)) { $key = $p.Substring($root.Length) }
        $stem = $p.Substring($p.LastIndexOf([char]47) + 1); $stem = $stem.Substring(0, $stem.Length - 3)
        $fd.Clear()
        $rl = [WikiLookup]::ReadLines($p)
        if (-not $rl.Ok) { Write-WikiErrRaw ('sumela-wiki: cannot read ' + [WikiLookup]::Clean($key) + '; it is not searched') }
        $pp = [WikiParse]::Parse($rl.L)
        $sec = ''
        $isIndex = [string]::Equals($cls, 'index', [StringComparison]::Ordinal)
        $isTask = [string]::Equals($cls, 'task', [StringComparison]::Ordinal)
        for ($li = 0; $li -lt $rl.L.Length; $li++) {
            $L = $rl.L[$li]
            $kind = $pp.K[$li]
            if ([string]::Equals($kind, 'fm-open', [StringComparison]::Ordinal) -or [string]::Equals($kind, 'fm-close', [StringComparison]::Ordinal) -or [string]::Equals($kind, 'blank', [StringComparison]::Ordinal) -or [string]::Equals($kind, 'setext', [StringComparison]::Ordinal)) { continue }
            if ([string]::Equals($kind, 'fm', [StringComparison]::Ordinal)) {
                $fk = $pp.Fk[$li]; $fv = $pp.Fv[$li]
                if (($fk.Length -gt 0) -and -not $fd.ContainsKey($fk)) {
                    $v10 = $fv
                    if ($v10.Length -gt 10) { $v10 = $v10.Substring(0, 10) }
                    if ([WikiLookup]::IsDate($v10)) { $fd[$fk] = $v10 }
                }
                if ($fv.Length -gt 0) { $st.Hit($key, 2, $fv, $L, $false) }
                continue
            }
            if ($isIndex) {
                if ([string]::Equals($kind, 'comment', [StringComparison]::Ordinal) -or [regex]::IsMatch($L, '\A[ \t|:-]+\z')) { continue }
                $st.Hit($key, 2, $L, $L, $true)
                continue
            }
            if ([string]::Equals($kind, 'heading', [StringComparison]::Ordinal)) {
                if ($pp.Lv[$li] -eq 2) { $sec = $pp.Tx[$li] }
                $st.Hit($key, 2, $pp.Tx[$li], $L, $false)
                continue
            }
            if ($isTask -and [string]::Equals($sec, 'Task Decisions', [StringComparison]::Ordinal) -and $L.StartsWith('- ', [StringComparison]::Ordinal)) { $st.Hit($key, 1, $L, $L, $false); continue }
            if ($deep) { $st.Hit($key, 1, $L, $L, $false) }
        }
        $d = [WikiLookup]::NameDate($stem)
        if ($d.Length -eq 0) { foreach ($dk in $dateKeys) { if ($fd.ContainsKey($dk)) { $d = $fd[$dk]; break } } }
        $dates[$key] = $d
    }
    $nt = $terms.Length
    $nf = $files.Count
    $df = New-Object 'int[]' $nt
    foreach ($b in $st.Best.Values) { for ($i = 0; $i -lt $nt; $i++) { if ($b[$i] -gt 0) { $df[$i]++ } } }
    $w = New-Object 'long[]' $nt
    for ($i = 0; $i -lt $nt; $i++) {
        $w[$i] = [long][Math]::Truncate(100.0 * [Math]::Log(([double]($nf + 1)) / ([double]$df[$i] + 0.5)) + 0.5)
        if ($w[$i] -lt 1) { $w[$i] = 1 }
    }
    $rows = [System.Collections.Generic.List[object]]::new()
    $sortKeys = [System.Collections.Generic.List[string]]::new()
    foreach ($u in $st.Best.Keys) {
        $b = $st.Best[$u]
        [long]$s = 0
        $tl = New-Object System.Collections.Generic.List[string]
        for ($i = 0; $i -lt $nt; $i++) { if ($b[$i] -gt 0) { $s += $w[$i] * $b[$i]; $tl.Add($terms[$i]) } }
        if ($st.Own.ContainsKey($u)) { $line = $st.Own[$u] } elseif ($st.Idx.ContainsKey($u)) { $line = $st.Idx[$u] } else { $line = $st.Strk[$u] }
        $line = $line.TrimStart($blank)
        # Matched in struck entries only: half the score, and the excerpt says so [R1-18 review].
        if (-not $st.Live.Contains($u)) { $s = [long][Math]::Truncate($s / 2); $line = '(struck) ' + $line }
        $d = ''
        if ($dates.ContainsKey($u)) { $d = $dates[$u] }
        $ck = [WikiLookup]::Clean($u)
        $rows.Add([pscustomobject]@{ S = $s; Key = $ck; Terms = [WikiLookup]::Clean([string]::Join(',', $tl.ToArray())); Line = [WikiLookup]::Cut([WikiLookup]::Clean($line), 160) })
        # Highest score first, then the newer date, then by path (bytes): sort -k1,1nr -k2,2r -k3,3.
        $sortKeys.Add((999999999999999 - $s).ToString('000000000000000', [Globalization.CultureInfo]::InvariantCulture) + [WikiLookup]::DescDate($d) + [char]1 + [WikiLookup]::ByteKey($ck))
    }
    $arr = $rows.ToArray()
    [Array]::Sort([Array]$sortKeys.ToArray(), [Array]$arr, [Collections.IComparer][StringComparer]::Ordinal)
    $em = [string][char]0x2014
    $mid = ' ' + [char]0x00B7 + ' '
    $q = [WikiLookup]::Bound([WikiLookup]::Clean([string]::Join(' ', $terms)), 200)
    $sb = New-Object System.Text.StringBuilder
    $n = $arr.Length
    if ($n -eq 0) {
        if ($deep) { $where = 'any line' } else { $where = 'frontmatter, headings, index lines and task decisions' }
        if ($typed) { $where += ' of ' + [string]::Join(', ', $types.ToArray()) }
        [void]$sb.Append('no match for "' + $q + '" in ' + $where).Append([char]10)
        $try = 'try: '
        if (-not $deep) { $try += 'search "' + $q + '" --deep' + $mid }
        [void]$sb.Append($try + 'catalog specs|plans|summaries|reviews|tasks --match "' + $q + '"' + $mid + 'Tier-1b, the session-memory plugin''s wiki_pages (when it is installed)').Append([char]10)
        Write-WikiOut ([WikiLookup]::Cut($sb.ToString(), $cap))
        return 0
    }
    $lines = New-Object 'string[]' $n
    for ($i = 0; $i -lt $n; $i++) {
        $r = $arr[$i]
        $lines[$i] = [string][Math]::Truncate($r.S / 100) + '.' + ($r.S % 100).ToString('00', [Globalization.CultureInfo]::InvariantCulture) + $mid + $r.Key + $mid + $r.Terms + $mid + $r.Line + [char]10
    }
    $used = 0; $kk = 0
    # At most $limit results; with the marker, at most $maxLines lines in all.
    while (($kk -lt $n) -and ($kk -lt $limit) -and (($kk + 1 -eq $n) -or ($kk + 2 -le $maxLines))) {
        $room = 0
        if ($kk + 1 -lt $n) { $room = [WikiLookup]::Bytes('[cut: +' + ($n - $kk - 1) + ' more ' + $em + ' narrow the terms or add --type]' + [char]10) }
        if ($used + [WikiLookup]::Bytes($lines[$kk]) + $room -gt $cap) { break }
        $used += [WikiLookup]::Bytes($lines[$kk])
        $kk++
    }
    for ($i = 0; $i -lt $kk; $i++) { [void]$sb.Append($lines[$i]) }
    if ($kk -lt $n) { [void]$sb.Append([WikiLookup]::Cut('[cut: +' + ($n - $kk) + ' more ' + $em + ' narrow the terms or add --type]' + [char]10, $cap - $used)) }
    Write-WikiOut $sb.ToString()
    return 0
}
