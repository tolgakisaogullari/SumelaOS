# lib/wiki-entry.ps1 - sumela-wiki.ps1 entry (R1-18), twin of lib/wiki-entry.sh, which documents
# the subcommand: the same lines on stdout and stderr, byte for byte, and the same exit codes.
# Dot-sourced by the dispatcher. Read-only. Its parser, class WikiEntryParse, lives in
# lib/wiki-lookup.ps1 (PowerShell resolves the types a class names when it parses its file).
# --next-id reads every visible copy through lib/wiki-bases.ps1's Get-WikiAllCopies -All -Distinct.
# Keep this file ASCII-only.

. ([IO.Path]::Combine($script:WikiToolDir, 'lib/wiki-lookup.ps1'))
. ([IO.Path]::Combine($script:WikiToolDir, 'lib/wiki-bases.ps1'))

function Invoke-WikiEntry([string[]]$Arguments) {
    $usage = 'entry takes <page> --list [--grep "<terms>"] [--open], <page> --next-id [<PREFIX>] or <page> <ID>'
    $a = @($Arguments)
    if ($a.Count -eq 0) { Exit-WikiUsage $usage }
    $page = [string]$a[0]
    if ($page.StartsWith('-', [StringComparison]::Ordinal)) { Exit-WikiUsage ($usage + ' (the page comes first)') }
    $mode = ''; $id = ''; $grep = ''; $haveGrep = $false; $open = $false; $prefix = ''
    $k = 1
    while ($k -lt $a.Count) {
        $o = [string]$a[$k]
        if ([string]::Equals($o, '--list', [StringComparison]::Ordinal) -or [string]::Equals($o, '--next-id', [StringComparison]::Ordinal)) {
            if ($mode.Length -gt 0) { Exit-WikiUsage 'entry: one of --list, --next-id or an ID, not two' }
            $mode = $o.Substring(2); $k++
            if ([string]::Equals($mode, 'next-id', [StringComparison]::Ordinal) -and ($k -lt $a.Count) -and -not ([string]$a[$k]).StartsWith('-', [StringComparison]::Ordinal)) {
                $prefix = [string]$a[$k]; $k++
                if (-not [regex]::IsMatch($prefix, '\A[A-Z][A-Z0-9]*\z')) { Exit-WikiUsage ("entry: --next-id takes an ID prefix such as AD, not '" + (ConvertTo-WikiSafe $prefix) + "'") }
            }
            continue
        }
        if ([string]::Equals($o, '--grep', [StringComparison]::Ordinal)) {
            if ($haveGrep) { Exit-WikiUsage 'entry: --grep is given twice' }
            if ($k + 1 -ge $a.Count) { Exit-WikiUsage 'entry: --grep needs terms' }
            $haveGrep = $true; $grep = [string]$a[$k + 1]; $k += 2; continue
        }
        if ([string]::Equals($o, '--open', [StringComparison]::Ordinal)) {
            if ($open) { Exit-WikiUsage 'entry: --open is given twice' }
            $open = $true; $k++; continue
        }
        if ($o.StartsWith('-', [StringComparison]::Ordinal)) { Exit-WikiUsage ("entry: unknown option '" + (ConvertTo-WikiSafe $o) + "' (" + $usage + ')') }
        if ($mode.Length -gt 0) { Exit-WikiUsage 'entry: one of --list, --next-id or an ID, not two' }
        $mode = 'id'; $id = $o; $k++
        if (-not [regex]::IsMatch($id, '\A[A-Za-z][A-Za-z0-9]*-[0-9][A-Za-z0-9]*(-[A-Za-z0-9]+)*\z')) {
            Exit-WikiUsage ("entry: '" + (ConvertTo-WikiSafe $id) + "' is not an entry ID such as AD-12; find entries with entry <page> --list --grep `"<terms>`"")
        }
    }
    if ($mode.Length -eq 0) { Exit-WikiUsage $usage }
    if ((-not [string]::Equals($mode, 'list', [StringComparison]::Ordinal)) -and ($haveGrep -or $open)) { Exit-WikiUsage 'entry: --grep and --open go with --list' }
    [string[]]$terms = @()
    if ($haveGrep) {
        $terms = Get-WikiLookupTerms $grep
        if ($terms.Length -eq 0) { Exit-WikiUsage ("entry: --grep '" + (ConvertTo-WikiSafe $grep) + "' holds no term") }
    }
    # The page: inside the wiki, a regular file.
    $bad = 'entry: ''' + (ConvertTo-WikiSafe $page) + ''' does not name a page inside the wiki'
    $rel = $page.Replace('\', '/')
    if ([regex]::IsMatch($rel, '[\x00-\x1F\x7F]')) { Exit-WikiRefuse $bad }
    $wikiDir = (Get-WikiLookupSlash $script:WikiDir).TrimEnd('/')
    $wd = ''
    if ([IO.Directory]::Exists($wikiDir)) { $wd = (Get-WikiLookupSlash (Resolve-WikiPhysical $wikiDir)).TrimEnd('/') }
    $case = [StringComparison]::Ordinal
    if ($script:WikiOnWindows) { $case = [StringComparison]::OrdinalIgnoreCase }
    if ($rel.StartsWith('/', [StringComparison]::Ordinal) -or [regex]::IsMatch($rel, '\A[A-Za-z]:/')) {
        # An absolute path: taken when its directory resolves inside the wiki directory [R1-18 review].
        $p = $rel
        if (-not $p.EndsWith('.md', [StringComparison]::Ordinal)) { $p += '.md' }
        $pdir = $p.Substring(0, $p.LastIndexOf([char]47))
        if ($pdir.Length -eq 0) { $pdir = '/' }
        $pd = ''
        if ([IO.Directory]::Exists($pdir)) { $pd = (Get-WikiLookupSlash (Resolve-WikiPhysical $pdir)).TrimEnd('/') }
        if (($wd.Length -eq 0) -or ($pd.Length -eq 0)) { Exit-WikiRefuse $bad }
        $base = $p.Substring($p.LastIndexOf([char]47) + 1)
        if ([string]::Equals($pd, $wd, $case)) { $rel = $base }
        elseif (($pd + '/').StartsWith($wd + '/', $case)) { $rel = $pd.Substring($wd.Length + 1) + '/' + $base }
        else { Exit-WikiRefuse $bad }
    }
    while ($rel.StartsWith('./', [StringComparison]::Ordinal)) { $rel = $rel.Substring(2) }
    while ($rel.IndexOf('//', [StringComparison]::Ordinal) -ge 0) { $rel = $rel.Replace('//', '/') }
    if ($rel.StartsWith($script:WikiRel + '/', [StringComparison]::Ordinal)) { $rel = $rel.Substring($script:WikiRel.Length + 1) }
    $w = '/' + $rel + '/'
    if ([string]::Equals($w, '//', [StringComparison]::Ordinal) -or ($w.IndexOf('/../', [StringComparison]::Ordinal) -ge 0) -or ($w.IndexOf('/./', [StringComparison]::Ordinal) -ge 0)) { Exit-WikiRefuse $bad }
    if ($rel.StartsWith('/', [StringComparison]::Ordinal) -or [regex]::IsMatch($rel, '\A[A-Za-z]:')) { Exit-WikiRefuse $bad }
    if (-not $rel.EndsWith('.md', [StringComparison]::Ordinal)) { $rel += '.md' }
    $f = $wikiDir + '/' + $rel
    if (-not (Test-WikiRegularFile $f)) {
        Exit-WikiRefuse ('entry: no page ' + (ConvertTo-WikiSafe $rel) + ' in ' + (ConvertTo-WikiSafe $script:WikiRel) + ' (WIKI_PATH), or it is not a regular file')
    }
    if ($wd.Length -eq 0) { Exit-WikiInternal ('cannot resolve the directory of ' + (ConvertTo-WikiSafe $rel)) }
    $d = (Get-WikiLookupSlash (Resolve-WikiPhysical ($f.Substring(0, $f.LastIndexOf([char]47))))).TrimEnd('/')
    if (-not ($d + '/').StartsWith($wd + '/', $case)) { Exit-WikiRefuse ('entry: ''' + (ConvertTo-WikiSafe $page) + ''' leads out of the wiki through a link') }
    Initialize-WikiLookupFold
    switch -CaseSensitive ($mode) {
        'list' { Show-WikiEntryList $f $rel $terms $open $grep }
        'id' { Show-WikiEntryId $f $rel $id }
        'next-id' { Show-WikiEntryNext $f $rel $prefix }
    }
    return 0
}

function Get-WikiEntryParse([string]$Path, [string]$Rel) {
    $r = [WikiLookup]::ReadLines($Path)
    if (-not $r.Ok) { Exit-WikiInternal ('cannot read ' + (ConvertTo-WikiSafe $Rel)) }
    return [WikiEntryParse]::new($r)
}

function Test-WikiEntryClosed([string]$Status) {
    # wiki-entry.sh closed(): a closed status word, whole, and no "part" in the value [R1-18 review]
    $s = [WikiLookup]::AsciiLower($Status)
    if ($s.IndexOf('part', [StringComparison]::Ordinal) -ge 0) { return $false }
    return [regex]::IsMatch($s, '\A(superseded|deprecated|resolved|closed|fixed|done|retired|rejected|withdrawn|obsolete|wontfix|won''t)([^a-z0-9_]|\z)')
}

function Show-WikiEntryList([string]$Path, [string]$Rel, [string[]]$Terms, [bool]$Open, [string]$Grep) {
    $cap = [int](Get-WikiBudget 'wiki-output' 'entry-list')
    $e = Get-WikiEntryParse $Path $Rel
    $mid = ' ' + [char]0x00B7 + ' '
    $sb = [System.Text.StringBuilder]::new()
    $ne = $e.ES.Count; $ranked = $false
    if ($ne -eq 0) {
        [void]$sb.Append('no entries in ' + [WikiLookup]::Clean($Rel) + ': an entry is a heading "## <ID>: <title>" (an ID such as AD-12 or TD-3), a bullet line "- <ID>: <title>" or a table row whose first cell is an ID').Append([char]10)
    } else {
        $shown = 0; $total = 0; $nt = $Terms.Length
        $df = [int[]]::new($nt)
        $outLine = [System.Collections.Generic.List[string]]::new()
        $outHit = [System.Collections.Generic.List[int[]]]::new()
        for ($j = 0; $j -lt $ne; $j++) {
            $hit = [int[]]::new($nt)
            if ($nt -gt 0) {
                # $hit[t]: 2 on the entry line itself, 1 below it; every entry counts for the weights
                $left = $nt
                for ($i = $e.ES[$j]; ($i -le $e.EE[$j]) -and ($left -gt 0); $i++) {
                    $s = [WikiLookup]::FoldText($e.A[$i])
                    for ($t = 0; $t -lt $nt; $t++) {
                        if (($hit[$t] -eq 0) -and [WikiLookup]::Hit($s, $Terms[$t])) {
                            $hit[$t] = 1
                            if ($i -eq $e.ES[$j]) { $hit[$t] = 2 }
                            $df[$t]++; $left--
                        }
                    }
                }
                if ($left -eq $nt) { continue }
            }
            if ($Open -and (Test-WikiEntryClosed $e.EST[$j])) { continue }
            $ti = [WikiLookup]::Cut([WikiLookup]::Clean($e.ETI[$j]), 120)
            if ($ti.Length -eq 0) { $ti = '(no title)' }
            $st = [WikiLookup]::Cut([WikiLookup]::Clean($e.EST[$j]), 60)
            if ($st.Length -eq 0) { $st = '(none ' + [char]0x2014 + ' in force)' }
            $line = 'L' + ($e.ES[$j] + $e.Off) + $mid + [WikiLookup]::Clean($e.EID[$j]) + $mid + $ti + $mid + 'status: ' + $st
            $outLine.Add($line); $outHit.Add($hit)
            $total += $script:WikiUtf8.GetByteCount($line) + 1
            $shown++
        }
        $done = [bool[]]::new($shown)
        if (($nt -gt 0) -and ($total -gt $cap)) {
            # over the budget: the best matches first, as many as the budget can hold; the rest, which
            # the cut drops, follows in page order
            $ranked = $true
            $sc = [long[]]::new($shown)
            for ($t = 0; $t -lt $nt; $t++) {
                $w = [long][Math]::Floor(100 * [Math]::Log(($ne + 1) / ($df[$t] + 0.5)) + 0.5)
                if ($w -lt 1) { $w = 1 }
                for ($k = 0; $k -lt $shown; $k++) { $sc[$k] += $w * $outHit[$k][$t] }
            }
            for ($used = 0; $used -le $cap; ) {
                $b = -1
                for ($k = 0; $k -lt $shown; $k++) { if ((-not $done[$k]) -and (($b -lt 0) -or ($sc[$k] -gt $sc[$b]))) { $b = $k } }
                $done[$b] = $true
                [void]$sb.Append($outLine[$b]).Append([char]10)
                $used += $script:WikiUtf8.GetByteCount($outLine[$b]) + 1
            }
        }
        for ($k = 0; $k -lt $shown; $k++) { if (-not $done[$k]) { [void]$sb.Append($outLine[$k]).Append([char]10) } }
        if ($shown -eq 0) {
            if (($Terms.Length -gt 0) -and $Open) { $by = '--grep and --open' } elseif ($Terms.Length -gt 0) { $by = '--grep' } else { $by = '--open' }
            $all = 'entries'
            if ($ne -eq 1) { $all = 'entry' }
            [void]$sb.Append('no entry in ' + [WikiLookup]::Clean($Rel) + ' is left by ' + $by + ' (' + $ne + ' ' + $all + ' in all)').Append([char]10)
        }
    }
    # the terms shown at most 200 B ("..." when cut), so the marker always fits [R1-18 review 2]
    if ($Grep.Length -gt 0) { $hint = 'narrow with --grep "' + [WikiLookup]::Bound((ConvertTo-WikiSafe $Grep), 200) + '" (more terms) or --open'; if ($ranked) { $hint = 'best matches first; ' + $hint } }
    else { $hint = 'narrow with --grep "<terms>" (several synonyms) or --open' }
    $tmp = [IO.Path]::Combine((Get-WikiRT), 'entry.out')
    [IO.File]::WriteAllBytes($tmp, $script:WikiUtf8.GetBytes($sb.ToString()))
    Write-WikiBytes (Get-WikiCapSection $tmp $cap $hint)
}

function Show-WikiEntryId([string]$Path, [string]$Rel, [string]$Id) {
    $cap = [int](Get-WikiBudget 'wiki-output' 'entry-id')
    $e = Get-WikiEntryParse $Path $Rel
    $want = [WikiEntryParse]::IdNorm($Id)
    $sb = [System.Text.StringBuilder]::new()
    $m = 0; $lines = [System.Collections.Generic.List[string]]::new(); $found = ''
    for ($j = 0; $j -lt $e.ES.Count; $j++) {
        if (-not [string]::Equals([WikiEntryParse]::IdNorm($e.EID[$j]), $want, [StringComparison]::Ordinal)) { continue }
        if ($m -gt 0) { [void]$sb.Append([char]10) }
        $m++
        if ([string]::Equals($e.ET[$j], 't', [StringComparison]::Ordinal)) {
            if ($e.EH[$j] -gt 0) { [void]$sb.Append($e.A[$e.EH[$j]]).Append([char]10) }
            if ($e.ESP[$j] -gt 0) { [void]$sb.Append($e.A[$e.ESP[$j]]).Append([char]10) }
        }
        for ($i = $e.ES[$j]; $i -le $e.EE[$j]; $i++) { [void]$sb.Append($e.A[$i]).Append([char]10) }
        $lines.Add('L' + ($e.ES[$j] + $e.Off))
        $found = $e.EID[$j]
    }
    if ($m -eq 0) { Exit-WikiRefuse ('entry: no entry ' + (ConvertTo-WikiSafe $Id) + ' in ' + (ConvertTo-WikiSafe $Rel) + '; entry ' + $Rel.Substring(0, $Rel.Length - 3) + ' --list lists them') }
    $tmp = [IO.Path]::Combine((Get-WikiRT), 'entry.out')
    [IO.File]::WriteAllBytes($tmp, $script:WikiUtf8.GetBytes($sb.ToString()))
    Write-WikiBytes (Get-WikiCapSection $tmp $cap ('read the rest in ' + (ConvertTo-WikiSafe (Get-WikiLookupKey $Path))))
    if ($m -gt 1) {
        Write-WikiNotice 'W10' ('W10 duplicate ID: ' + (ConvertTo-WikiSafe $Rel) + ' holds ' + $m + ' entries with the ID ' + (ConvertTo-WikiSafe $found) + ' (' + [string]::Join(', ', $lines.ToArray()) + '); all are printed above. Give the newer one the next free ID (entry ' + $Rel.Substring(0, $Rel.Length - 3) + ' --next-id)')
    }
}

function Test-WikiEntryInRepo {
    # _wiki_entry_in_repo: a .git (a directory or a file) at or above the install
    $p = (Get-WikiLookupSlash $script:WikiRoot).TrimEnd('/')
    while ($true) {
        $g = $p + '/.git'
        if ($p.Length -eq 0) { $g = '/.git' }
        if ([IO.Directory]::Exists($g) -or [IO.File]::Exists($g)) { return $true }
        $i = $p.LastIndexOf([char]47)
        if ($i -lt 0) { return $false }
        if ($p.Length -eq 0) { return $false }
        $p = $p.Substring(0, $i)
    }
    return $false
}

function Show-WikiEntryNext([string]$Path, [string]$Rel, [string]$Prefix) {
    [string[]]$copy = $null
    if (Initialize-WikiWorkTree) {
        if ($script:WikiTopRel.Length -gt 0) {
            $copy = Get-WikiAllCopies $Rel -All -Distinct
            if ($null -eq $copy) { Exit-WikiInternal ('cannot read the copies of ' + (ConvertTo-WikiSafe $Rel) + ' on the visible refs') }
        } else {
            Write-WikiErr ('notice: the wiki is not in the install''s work tree: only this checkout''s ' + (ConvertTo-WikiSafe $Rel) + ' was read')
            $r = [WikiLookup]::ReadLines($Path)
            if (-not $r.Ok) { Exit-WikiInternal ('cannot read ' + (ConvertTo-WikiSafe $Rel)) }
            $copy = $r.L
        }
    } elseif (Test-WikiEntryInRepo) {
        $g = Invoke-WikiGit $script:WikiRoot @('rev-parse', '--show-toplevel')
        Write-WikiGitErr $g
        Exit-WikiInternal ('git cannot read the repository of ' + (ConvertTo-WikiSafe $script:WikiRoot) + ' (its message is above): --next-id reads every copy of ' + (ConvertTo-WikiSafe $Rel))
    } else {
        Write-WikiErr ('notice: ' + (ConvertTo-WikiSafe $script:WikiRoot) + ' is in no git repository: only this checkout''s ' + (ConvertTo-WikiSafe $Rel) + ' was read')
        $r = [WikiLookup]::ReadLines($Path)
        if (-not $r.Ok) { Exit-WikiInternal ('cannot read ' + (ConvertTo-WikiSafe $Rel)) }
        $copy = $r.L
    }
    $did = [regex]::new('\Adecision_id:[ \t]*')
    $quote = [regex]::new('\A["'']|["'']\z')
    $num = [regex]::new('-[0-9]')
    $phRx = [regex]::new('[A-Z][A-Z0-9]*-(NN|XX)')
    $p = $Prefix
    if ($p.Length -eq 0) {
        # The prefix comes from entries (ID headings, ID list items, ID table cells, decision_id
        # lines) or placeholders only, never from prose (UTF-8, ISO-8601) [R1-18 review 2]: the
        # prefix most of them carry (ties: the first seen), else the first placeholder.
        $cnt = [System.Collections.Generic.Dictionary[string,int]]::new([StringComparer]::Ordinal)
        $ord = [System.Collections.Generic.List[string]]::new()
        $ph = ''
        $pv = ''; $icol = 0
        foreach ($s in $copy) {
            $pipe = [WikiEntryParse]::PipeRx.IsMatch($s)
            if ($pipe -and [WikiEntryParse]::IsSep($s)) {
                $icol = 0
                if ([WikiEntryParse]::PipeRx.IsMatch($pv)) {
                    $hc = [WikiEntryParse]::Cells($pv)
                    for ($q = 0; $q -lt $hc.Length; $q++) { if ([string]::Equals([WikiLookup]::AsciiLower([WikiEntryParse]::CellClean($hc[$q])), 'id', [StringComparison]::Ordinal)) { $icol = $q + 1; break } }
                }
                $pv = $s; continue
            }
            if (-not $pipe) { $icol = 0 }
            $pv = $s
            if ($s.IndexOf([char]45) -lt 0) { continue }       # no ID or placeholder without a "-"
            $id = ''
            $t = [WikiLookup]::Trim3($s)
            $lv = 0
            while (($lv -lt $t.Length) -and ($t[$lv] -eq [char]35)) { $lv++ }
            if (($lv -ge 1) -and ($lv -le 6) -and (($lv -eq $t.Length) -or ($t[$lv] -eq [char]32) -or ($t[$lv] -eq [char]9))) { $id = [WikiEntryParse]::LeadId([WikiLookup]::Trim($t.Substring($lv))) }
            elseif ($pipe) {
                $c = [WikiEntryParse]::Cells($s)
                $ic = 1
                if ($icol -gt 0) { $ic = $icol }
                if ($ic -le $c.Length) { $id = [WikiEntryParse]::CellClean($c[$ic - 1]) }
                if (-not [WikiEntryParse]::IsId($id)) { $id = '' }
            } else {
                $m = $did.Match($s)
                if ($m.Success) { $id = $quote.Replace([WikiLookup]::Trim($s.Substring($m.Length)), ''); if (-not [WikiEntryParse]::IsId($id)) { $id = '' } }
                else {
                    $bt = [WikiEntryParse]::BulletText($s)
                    if ([WikiEntryParse]::IsBul) { $id = [WikiEntryParse]::LeadId($bt) }
                }
            }
            if ($id.Length -gt 0) {
                $m = $num.Match($id)
                if ($m.Success) {
                    $pre = $id.Substring(0, $m.Index)
                    if (-not $cnt.ContainsKey($pre)) { $ord.Add($pre); $cnt[$pre] = 0 }
                    $cnt[$pre]++
                }
                continue
            }
            if ($ph.Length -eq 0) {
                $m = $phRx.Match($s)
                if ($m.Success) { $ph = $m.Value.Substring(0, $m.Value.Length - 3) }
            }
        }
        $best = 0
        foreach ($o in $ord) { if ($cnt[$o] -gt $best) { $best = $cnt[$o]; $p = $o } }
        if ($p.Length -eq 0) { $p = $ph }
        if ($p.Length -eq 0) { Exit-WikiRefuse ('entry: ' + (ConvertTo-WikiSafe $Rel) + ' holds no entry ID to number from; name the prefix: entry ' + $Rel.Substring(0, $Rel.Length - 3) + ' --next-id AD') }
    }
    # Every <prefix>-<digits> token on any line of any copy, the prefix in any case, not after a
    # letter, digit or _ [R1-18 review]; scanned as bash does (each match, then the rest of the line).
    $rx = [regex]::new('(?:\A|[^a-z0-9_])' + [WikiLookup]::AsciiLower($p) + '-([0-9]+)')
    $have = $false; [decimal]$max = 0; $wid = 2
    $pl = [WikiLookup]::AsciiLower($p) + '-'
    foreach ($s in $copy) {
        if ($s.IndexOf($pl, [StringComparison]::OrdinalIgnoreCase) -lt 0) { continue }
        $rest = [WikiLookup]::AsciiLower($s)
        while ($true) {
            $m = $rx.Match($rest)
            if (-not $m.Success) { break }
            $tok = $m.Groups[1].Value
            if ($tok.Length -le 15) {
                $v = [decimal]::Parse($tok, [Globalization.CultureInfo]::InvariantCulture)
                if ((-not $have) -or ($v -gt $max)) { $max = $v; $wid = $tok.Length; $have = $true }
            }
            $rest = $rest.Substring($m.Index + $m.Length)
        }
    }
    if ($have) { $next = ($max + 1).ToString('0', [Globalization.CultureInfo]::InvariantCulture); $width = $wid } else { $next = '1'; $width = 2 }
    while ($next.Length -lt $width) { $next = '0' + $next }
    Write-WikiOut ($p + '-' + $next + [char]10)
}
