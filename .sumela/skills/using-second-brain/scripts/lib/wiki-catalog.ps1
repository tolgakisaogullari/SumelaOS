# lib/wiki-catalog.ps1 - sumela-wiki.ps1 catalog (R1-18), twin of lib/wiki-catalog.sh, which
# documents the subcommand: the same lines on stdout and stderr, byte for byte, and the same exit
# codes. Dot-sourced by the dispatcher. Read-only. Keep this file ASCII-only.

. ([IO.Path]::Combine($script:WikiToolDir, 'lib/wiki-lookup.ps1'))

function Invoke-WikiCatalog([string[]]$Arguments) {
    $a = @($Arguments)
    $kinds = 'index, specs, plans, summaries, reviews or tasks'
    if ($a.Count -eq 0) { Exit-WikiUsage ('catalog takes one of ' + $kinds) }
    $kind = [string]$a[0]
    if (@('index', 'specs', 'plans', 'summaries', 'reviews', 'tasks') -cnotcontains $kind) {
        Exit-WikiUsage ("catalog: unknown kind '" + (ConvertTo-WikiSafe $kind) + "' (" + $kinds + ')')
    }
    [string[]]$terms = @()
    $query = ''; $since = ''; $before = ''
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    $k = 1
    while ($k -lt $a.Count) {
        $o = [string]$a[$k]
        if ([string]::Equals($o, '--match', [StringComparison]::Ordinal) -or [string]::Equals($o, '--since', [StringComparison]::Ordinal) -or [string]::Equals($o, '--before', [StringComparison]::Ordinal)) {
            if ([string]::Equals($kind, 'index', [StringComparison]::Ordinal)) { Exit-WikiUsage 'catalog index takes no option' }
            if (-not $seen.Add($o)) { Exit-WikiUsage ('catalog: ' + $o + ' is given twice') }
            if ($k + 1 -ge $a.Count) { Exit-WikiUsage ('catalog: ' + $o + ' needs a value') }
            $v = [string]$a[$k + 1]
            if ([string]::Equals($o, '--match', [StringComparison]::Ordinal)) {
                $query = $v
                $terms = Get-WikiLookupTerms $query
                if ($terms.Length -eq 0) { Exit-WikiUsage ("catalog: --match '" + (ConvertTo-WikiSafe $query) + "' holds no term") }
            } else {
                if (-not [WikiLookup]::IsDate($v)) { Exit-WikiUsage ('catalog: ' + $o + " takes a date YYYY-MM-DD, not '" + (ConvertTo-WikiSafe $v) + "'") }
                if ([string]::Equals($o, '--since', [StringComparison]::Ordinal)) { $since = $v } else { $before = $v }
            }
            $k += 2
            continue
        }
        if ([string]::Equals($kind, 'index', [StringComparison]::Ordinal)) { Exit-WikiUsage 'catalog index takes no argument' }
        Exit-WikiUsage ("catalog: unknown argument '" + (ConvertTo-WikiSafe $o) + "' (--match `"<terms>`", --since YYYY-MM-DD, --before YYYY-MM-DD)")
    }
    $cap = [int](Get-WikiBudget 'wiki-output' 'catalog')
    if ([string]::Equals($kind, 'index', [StringComparison]::Ordinal)) { Show-WikiCatalogIndex $cap; return 0 }
    switch -CaseSensitive ($kind) {
        'specs' { $dir = (Get-WikiLookupArtifacts) + '/specs' }
        'plans' { $dir = (Get-WikiLookupArtifacts) + '/plans' }
        'summaries' { $dir = Get-WikiLookupSlash $script:WikiSummariesDir }
        'reviews' { $dir = Get-WikiLookupReviews }
        'tasks' { $dir = (Get-WikiLookupSlash $script:WikiDir) + '/_tasks' }
    }
    Initialize-WikiLookupFold
    $files = Get-WikiLookupMdFiles $dir
    $dateKeys = @('date', 'session_date', 'created', 'date_created', 'date_updated', 'reviewed_at')
    $rows = [System.Collections.Generic.List[object]]::new()
    $sortKeys = [System.Collections.Generic.List[string]]::new()
    $doc = [WikiDoc]::new()
    $fd = [System.Collections.Generic.Dictionary[string, string]]::new([StringComparer]::Ordinal)
    $hay = [System.Collections.Generic.List[string]]::new()
    $root = (Get-WikiLookupSlash $script:WikiRoot).TrimEnd('/') + '/'
    foreach ($f in $files) {
        $stem = $f.Substring($f.LastIndexOf('/') + 1)
        $stem = $stem.Substring(0, $stem.Length - 3)
        $r = [WikiLookup]::ReadLines($f)
        if (-not $r.Ok) { Write-WikiErrRaw ('sumela-wiki: cannot read ' + [WikiLookup]::Clean((Get-WikiLookupKey $f)) + '; it is not listed'); continue }
        $doc.Reset()
        $h1 = ''; $title = ''
        $fd.Clear(); $hay.Clear()
        $hay.Add([WikiLookup]::FoldText($stem))
        $gotTitle = $false
        foreach ($line in $r.L) {
            $doc.Line($line)
            if ([string]::Equals($doc.Kind, 'fm', [StringComparison]::Ordinal)) {
                if (($doc.FmKey.Length -gt 0) -and -not $fd.ContainsKey($doc.FmKey)) {
                    $v10 = $doc.FmVal
                    if ($v10.Length -gt 10) { $v10 = $v10.Substring(0, 10) }
                    if ([WikiLookup]::IsDate($v10)) { $fd[$doc.FmKey] = $v10 }
                }
                if ([string]::Equals($doc.FmKey, 'title', [StringComparison]::Ordinal) -and -not $gotTitle -and ($doc.FmVal.Length -gt 0)) { $title = $doc.FmVal; $gotTitle = $true }
                if (($terms.Length -gt 0) -and ($doc.FmVal.Length -gt 0)) { $hay.Add([WikiLookup]::FoldText($doc.FmVal)) }
            } elseif ([string]::Equals($doc.Kind, 'heading', [StringComparison]::Ordinal) -and ($doc.Level -eq 1)) { $h1 = $doc.Text; break }
        }
        $d = [WikiLookup]::NameDate($stem)
        $slug = $stem
        if ($d.Length -gt 0) {
            $slug = $stem.Substring(10)
            if ($slug.StartsWith('T', [StringComparison]::Ordinal)) {
                $z = $slug.IndexOf('Z-', [StringComparison]::Ordinal)
                if ($z -ge 0) { $slug = $slug.Substring($z + 1) }
            }
            if (($slug.Length -gt 0) -and ('-_.'.IndexOf($slug[0]) -ge 0)) { $slug = $slug.Substring(1) }
            if ($slug.Length -eq 0) { $slug = $stem }
        } else {
            foreach ($dk in $dateKeys) { if ($fd.ContainsKey($dk)) { $d = $fd[$dk]; break } }
        }
        if ($h1.Length -eq 0) {
            if ($title.Length -gt 0) {
                $h1 = $title
                if (($h1.Length -ge 2) -and ((($h1[0] -eq [char]34) -and ($h1[$h1.Length - 1] -eq [char]34)) -or (($h1[0] -eq [char]39) -and ($h1[$h1.Length - 1] -eq [char]39)))) { $h1 = $h1.Substring(1, $h1.Length - 2) }
            } else { $h1 = '(no title)' }
        }
        if (($since.Length -gt 0) -and (($d.Length -eq 0) -or ([string]::CompareOrdinal($d, $since) -lt 0))) { continue }
        if (($before.Length -gt 0) -and ($d.Length -gt 0) -and ([string]::CompareOrdinal($d, $before) -ge 0)) { continue }
        if ($terms.Length -gt 0) {
            $hay.Add([WikiLookup]::FoldText($h1))
            $ok = $false
            foreach ($t in $terms) {
                foreach ($h in $hay) { if ([WikiLookup]::Hit($h, $t)) { $ok = $true; break } }
                if ($ok) { break }
            }
            if (-not $ok) { continue }
        }
        $key = $f
        if ($f.StartsWith($root, [StringComparison]::Ordinal)) { $key = $f.Substring($root.Length) }
        $rows.Add([pscustomobject]@{ D = $d; Slug = [WikiLookup]::Cut([WikiLookup]::Clean($slug), 120); H1 = [WikiLookup]::Cut([WikiLookup]::Clean($h1), 120) })
        $sortKeys.Add([WikiLookup]::DescDate($d) + [char]1 + [WikiLookup]::ByteKey($key))
    }
    # Newest first, then by path (bytes): sort -t TAB -k1,1r -k2,2 in the bash twin.
    $arr = $rows.ToArray()
    [Array]::Sort([Array]$sortKeys.ToArray(), [Array]$arr, [Collections.IComparer][StringComparer]::Ordinal)
    $mid = ' ' + [char]0x00B7 + ' '
    $em = [string][char]0x2014
    $n = $arr.Length
    $head = $kind + ' in ' + [WikiLookup]::Clean((Get-WikiLookupKey $dir) + '/') + ': ' + $n + ' document'
    if ($n -ne 1) { $head += 's' }
    $head += ', newest first'
    if ($terms.Length -gt 0) { $head += ' (match "' + [WikiLookup]::Clean([string]::Join(' ', $terms)) + '")' }
    if ($since.Length -gt 0) { $head += ' (since ' + $since + ')' }
    if ($before.Length -gt 0) { $head += ' (before ' + $before + ')' }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append($head).Append([char]10)
    $used = [WikiLookup]::Bytes($head) + 1
    $lines = New-Object 'string[]' $n
    for ($i = 0; $i -lt $n; $i++) {
        $dd = $arr[$i].D
        if ($dd.Length -eq 0) { $dd = 'undated' }
        $lines[$i] = $dd + $mid + $arr[$i].Slug + $mid + $arr[$i].H1
    }
    $kk = 0
    while ($kk -lt $n) {
        $room = 0
        if ($kk + 1 -lt $n) { $room = 120 }
        if ($used + [WikiLookup]::Bytes($lines[$kk]) + 1 + $room -gt $cap) { break }
        $used += [WikiLookup]::Bytes($lines[$kk]) + 1
        $kk++
    }
    # $kk lines kept (indexes 0 .. $kk-1). A page never ends inside a date group when an earlier
    # group was shown.
    if (($kk -lt $n) -and ($kk -gt 0) -and ($arr[$kk - 1].D.Length -gt 0) -and [string]::Equals($arr[$kk].D, $arr[$kk - 1].D, [StringComparison]::Ordinal)) {
        $j = $kk - 1
        while (($j -ge 0) -and [string]::Equals($arr[$j].D, $arr[$kk - 1].D, [StringComparison]::Ordinal)) { $j-- }
        if ($j -ge 0) {
            for ($i = $j + 1; $i -lt $kk; $i++) { $used -= [WikiLookup]::Bytes($lines[$i]) + 1 }
            $kk = $j + 1
        }
    }
    for ($i = 0; $i -lt $kk; $i++) { [void]$sb.Append($lines[$i]).Append([char]10) }
    if ($kk -lt $n) {
        $rest = $n - $kk
        if (($kk -eq 0) -or ($arr[$kk - 1].D.Length -eq 0)) { $m = '[cut: +' + $rest + ' undated ' + $em + ' narrow with --match]' }
        else {
            $last = $arr[$kk - 1].D
            $m = '[cut: +' + $rest + ' older ' + $em + ' --before ' + $last
            $same = 0
            for ($i = $kk; ($i -lt $n) -and [string]::Equals($arr[$i].D, $last, [StringComparison]::Ordinal); $i++) { $same++ }
            if ($same -gt 0) { $m += '; ' + $same + ' more dated ' + $last + ': narrow with --match' }
            $m += ']'
        }
        [void]$sb.Append([WikiLookup]::Cut($m + [char]10, $cap - $used))
    }
    Write-WikiOut $sb.ToString()
    return 0
}

function Test-WikiCatalogArtTarget([string]$t, [string]$sump) {
    $h = $t.IndexOf('#')
    if ($h -ge 0) { $t = $t.Substring(0, $h) }
    if ($t.StartsWith('<', [StringComparison]::Ordinal)) { $t = $t.Substring(1) }
    if ($t.EndsWith('>', [StringComparison]::Ordinal)) { $t = $t.Substring(0, $t.Length - 1) }
    $t = [WikiLookup]::Trim($t)
    while ($t.StartsWith('./', [StringComparison]::Ordinal)) { $t = $t.Substring(2) }
    if ([regex]::IsMatch($t, '(\A|/)artifacts/.*\.md\z')) { return $true }
    return (($sump.Length -gt 0) -and $t.StartsWith($sump, [StringComparison]::Ordinal) -and ($t.Length -gt $sump.Length))
}

function Test-WikiCatalogPerArtifact([string]$s, [string]$sump) {
    $u = $s
    while ($true) {
        $i = $u.IndexOf('](', [StringComparison]::Ordinal)
        if ($i -lt 0) { break }
        $u = $u.Substring($i + 2)
        $j = $u.IndexOf(')')
        if ($j -lt 0) { break }
        if (Test-WikiCatalogArtTarget $u.Substring(0, $j) $sump) { return $true }
        $u = $u.Substring($j + 1)
    }
    $u = $s
    while ($true) {
        $i = $u.IndexOf('[[', [StringComparison]::Ordinal)
        if ($i -lt 0) { break }
        $u = $u.Substring($i + 2)
        $j = $u.IndexOf(']]', [StringComparison]::Ordinal)
        if ($j -lt 0) { break }
        $t = $u.Substring(0, $j)
        $c = $t.IndexOfAny([char[]]@([char]124, [char]35))
        if ($c -ge 0) { $t = $t.Substring(0, $c) }
        $t = [WikiLookup]::Trim($t)
        if ([regex]::IsMatch($t, '(\A|/)artifacts/') -or (($sump.Length -gt 0) -and $t.StartsWith($sump, [StringComparison]::Ordinal) -and ($t.Length -gt $sump.Length))) { return $true }
        $u = $u.Substring($j + 2)
    }
    return $false
}

function Show-WikiCatalogIndex([int]$Cap) {
    $f = (Get-WikiLookupSlash $script:WikiDir) + '/_INDEX.md'
    if (-not (Test-WikiRegularFile $f)) { Exit-WikiRefuse ('catalog index: no _INDEX.md in ' + (ConvertTo-WikiSafe $script:WikiRel) + ' (WIKI_PATH), or it is not a regular file') }
    $sump = ''
    if ($script:WikiSummariesRel.StartsWith($script:WikiRel + '/', [StringComparison]::Ordinal) -and ($script:WikiSummariesRel.Length -gt $script:WikiRel.Length + 1)) {
        $sump = $script:WikiSummariesRel.Substring($script:WikiRel.Length + 1) + '/'
    }
    $r = [WikiLookup]::ReadLines($f)
    if (-not $r.Ok) { Exit-WikiInternal ('cannot read ' + (ConvertTo-WikiSafe $script:WikiRel) + '/_INDEX.md') }
    $keep = New-Object System.Collections.Generic.List[string]
    $cut = 0
    $skip = $false
    foreach ($line in $r.L) {
        if ($skip -and [regex]::IsMatch($line, '\A[ \t]+[^ \t]')) { $cut++; continue }
        $skip = $false
        if (Test-WikiCatalogPerArtifact $line $sump) { $cut++; $skip = $true; continue }
        $keep.Add($line)
    }
    $sb = New-Object System.Text.StringBuilder
    if ($cut -gt 0) {
        $s = ''
        if ($cut -ne 1) { $s = 's' }
        [void]$sb.Append('[legacy _INDEX.md: ' + $cut + ' per-artifact line' + $s + ' not shown; catalog specs, plans, reviews or summaries list them]').Append([char]10)
    }
    foreach ($l in $keep) { [void]$sb.Append($l).Append([char]10) }
    $tmp = [IO.Path]::Combine((Get-WikiRT), 'index.out')
    [IO.File]::WriteAllBytes($tmp, $script:WikiUtf8.GetBytes($sb.ToString()))
    Write-WikiBytes (Get-WikiCapSection $tmp $Cap 'search "<terms>" finds a page')
}
