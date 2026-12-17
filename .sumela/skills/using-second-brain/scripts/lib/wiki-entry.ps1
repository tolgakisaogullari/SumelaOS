# lib/wiki-entry.ps1 - sumela-wiki.ps1 entry (R1-18), twin of lib/wiki-entry.sh, which documents
# the subcommand: the same lines on stdout and stderr, byte for byte, and the same exit codes.
# Dot-sourced by the dispatcher. Read-only. Its parser, class WikiEntryParse, lives in
# lib/wiki-lookup.ps1 (PowerShell resolves the types a class names when it parses its file).
# --next-id reads every visible copy through lib/wiki-bases.ps1's Get-WikiAllCopies.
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
    while ($rel.StartsWith('./', [StringComparison]::Ordinal)) { $rel = $rel.Substring(2) }
    while ($rel.IndexOf('//', [StringComparison]::Ordinal) -ge 0) { $rel = $rel.Replace('//', '/') }
    if ($rel.StartsWith($script:WikiRel + '/', [StringComparison]::Ordinal)) { $rel = $rel.Substring($script:WikiRel.Length + 1) }
    $w = '/' + $rel + '/'
    if ([string]::Equals($w, '//', [StringComparison]::Ordinal) -or ($w.IndexOf('/../', [StringComparison]::Ordinal) -ge 0) -or ($w.IndexOf('/./', [StringComparison]::Ordinal) -ge 0)) { Exit-WikiRefuse $bad }
    if ($rel.StartsWith('/', [StringComparison]::Ordinal) -or [regex]::IsMatch($rel, '\A[A-Za-z]:') -or [regex]::IsMatch($rel, '[\x00-\x1F\x7F]')) { Exit-WikiRefuse $bad }
    if (-not $rel.EndsWith('.md', [StringComparison]::Ordinal)) { $rel += '.md' }
    $wikiDir = (Get-WikiLookupSlash $script:WikiDir).TrimEnd('/')
    $f = $wikiDir + '/' + $rel
    if (-not (Test-WikiRegularFile $f)) {
        Exit-WikiRefuse ('entry: no page ' + (ConvertTo-WikiSafe $rel) + ' in ' + (ConvertTo-WikiSafe $script:WikiRel) + ' (WIKI_PATH), or it is not a regular file')
    }
    $wd = (Get-WikiLookupSlash (Resolve-WikiPhysical $wikiDir)).TrimEnd('/')
    $d = (Get-WikiLookupSlash (Resolve-WikiPhysical ($f.Substring(0, $f.LastIndexOf('/'))))).TrimEnd('/')
    $case = [StringComparison]::Ordinal
    if ($script:WikiOnWindows) { $case = [StringComparison]::OrdinalIgnoreCase }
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

function Show-WikiEntryList([string]$Path, [string]$Rel, [string[]]$Terms, [bool]$Open, [string]$Grep) {
    $cap = [int](Get-WikiBudget 'wiki-output' 'entry-list')
    $e = Get-WikiEntryParse $Path $Rel
    $mid = ' ' + [char]0x00B7 + ' '
    $sb = New-Object System.Text.StringBuilder
    $ne = $e.ES.Count
    if ($ne -eq 0) {
        [void]$sb.Append('no entries in ' + [WikiLookup]::Clean($Rel) + ': an entry is a heading "## <ID>: <title>" (an ID such as AD-12 or TD-3) or a table row whose first cell is an ID').Append([char]10)
    } else {
        $closed = [regex]::new('\A(superseded|deprecated|resolved|closed|fixed|done|retired|rejected|withdrawn|obsolete|wontfix|won''t)')
        $shown = 0
        for ($j = 0; $j -lt $ne; $j++) {
            if ($Open -and $closed.IsMatch([WikiLookup]::AsciiLower($e.EST[$j]))) { continue }
            if ($Terms.Length -gt 0) {
                $ok = $false
                for ($i = $e.ES[$j]; ($i -le $e.EE[$j]) -and -not $ok; $i++) {
                    $s = [WikiLookup]::FoldText($e.A[$i])
                    foreach ($t in $Terms) { if ([WikiLookup]::Hit($s, $t)) { $ok = $true; break } }
                }
                if (-not $ok) { continue }
            }
            $ti = [WikiLookup]::Cut([WikiLookup]::Clean($e.ETI[$j]), 120)
            if ($ti.Length -eq 0) { $ti = '(no title)' }
            $st = [WikiLookup]::Cut([WikiLookup]::Clean($e.EST[$j]), 60)
            if ($st.Length -eq 0) { $st = '(none ' + [char]0x2014 + ' in force)' }
            [void]$sb.Append('L' + ($e.ES[$j] + $e.Off) + $mid + [WikiLookup]::Clean($e.EID[$j]) + $mid + $ti + $mid + 'status: ' + $st).Append([char]10)
            $shown++
        }
        if ($shown -eq 0) {
            if (($Terms.Length -gt 0) -and $Open) { $by = '--grep and --open' } elseif ($Terms.Length -gt 0) { $by = '--grep' } else { $by = '--open' }
            $all = 'entries'
            if ($ne -eq 1) { $all = 'entry' }
            [void]$sb.Append('no entry in ' + [WikiLookup]::Clean($Rel) + ' is left by ' + $by + ' (' + $ne + ' ' + $all + ' in all)').Append([char]10)
        }
    }
    if ($Grep.Length -gt 0) { $hint = 'narrow with --grep "' + (ConvertTo-WikiSafe $Grep) + '" (more terms) or --open' }
    else { $hint = 'narrow with --grep "<terms>" (several synonyms) or --open' }
    $tmp = [IO.Path]::Combine((Get-WikiRT), 'entry.out')
    [IO.File]::WriteAllBytes($tmp, $script:WikiUtf8.GetBytes($sb.ToString()))
    Write-WikiBytes (Get-WikiCapSection $tmp $cap $hint)
}

function Show-WikiEntryId([string]$Path, [string]$Rel, [string]$Id) {
    $cap = [int](Get-WikiBudget 'wiki-output' 'entry-id')
    $e = Get-WikiEntryParse $Path $Rel
    $want = [WikiEntryParse]::IdNorm($Id)
    $sb = New-Object System.Text.StringBuilder
    $m = 0; $lines = New-Object System.Collections.Generic.List[string]; $found = ''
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

function Show-WikiEntryNext([string]$Path, [string]$Rel, [string]$Prefix) {
    [string[]]$copy = $null
    if ((Initialize-WikiWorkTree) -and ($script:WikiTopRel.Length -gt 0)) {
        $copy = Get-WikiAllCopies $Rel
        if ($null -eq $copy) { Exit-WikiInternal ('cannot read the copies of ' + (ConvertTo-WikiSafe $Rel) + ' on the visible refs') }
    } else {
        $r = [WikiLookup]::ReadLines($Path)
        if (-not $r.Ok) { Exit-WikiInternal ('cannot read ' + (ConvertTo-WikiSafe $Rel)) }
        $copy = $r.L
    }
    $head = [regex]::new('\A#+[ \t]')
    $did = [regex]::new('\Adecision_id:[ \t]*')
    $quote = [regex]::new('\A["'']|["'']\z')
    $num = [regex]::new('-[0-9]+')
    $phRx = [regex]::new('[A-Z][A-Z0-9]*-(NN|XX)')
    $cnt = New-Object 'System.Collections.Generic.Dictionary[string,int]' ([StringComparer]::Ordinal)
    $max = New-Object 'System.Collections.Generic.Dictionary[string,decimal]' ([StringComparer]::Ordinal)
    $wid = New-Object 'System.Collections.Generic.Dictionary[string,int]' ([StringComparer]::Ordinal)
    $ord = New-Object System.Collections.Generic.List[string]
    $ph = ''
    foreach ($s in $copy) {
        $id = ''
        $h = $head.Match($s)
        if ($h.Success -and ($h.Length -le 7)) { $id = [WikiEntryParse]::LeadId([WikiLookup]::Trim($s.Substring($h.Length))) }
        elseif ([WikiEntryParse]::PipeRx.IsMatch($s)) {
            $c = [WikiEntryParse]::Cells($s)
            if ($c.Length -ge 1) { $id = [WikiEntryParse]::CellClean($c[0]) }
            if (-not [WikiEntryParse]::IsId($id)) { $id = '' }
        } else {
            $m = $did.Match($s)
            if ($m.Success) { $id = $quote.Replace([WikiLookup]::Trim($s.Substring($m.Length)), ''); if (-not [WikiEntryParse]::IsId($id)) { $id = '' } }
        }
        if ($id.Length -gt 0) {
            $m = $num.Match($id)
            if (-not $m.Success) { continue }
            $p = $id.Substring(0, $m.Index); $n = $m.Value.Substring(1)
            if (-not $cnt.ContainsKey($p)) { $ord.Add($p); $cnt[$p] = 0 }
            $cnt[$p]++
            $v = [decimal]::Parse($n, [Globalization.CultureInfo]::InvariantCulture)
            if ((-not $max.ContainsKey($p)) -or ($v -gt $max[$p])) { $max[$p] = $v; $wid[$p] = $n.Length }
            continue
        }
        if ($ph.Length -eq 0) {
            $m = $phRx.Match($s)
            if ($m.Success) { $ph = $m.Value.Substring(0, $m.Value.Length - 3) }
        }
    }
    $p = $Prefix
    if ($p.Length -eq 0) {
        $best = 0
        foreach ($o in $ord) { if ($cnt[$o] -gt $best) { $best = $cnt[$o]; $p = $o } }
    }
    if ($p.Length -eq 0) { $p = $ph }
    if ($p.Length -eq 0) { Exit-WikiRefuse ('entry: ' + (ConvertTo-WikiSafe $Rel) + ' holds no entry ID to number from; name the prefix: entry ' + $Rel.Substring(0, $Rel.Length - 3) + ' --next-id AD') }
    if ($max.ContainsKey($p)) { $next = ($max[$p] + 1).ToString([Globalization.CultureInfo]::InvariantCulture); $width = $wid[$p] } else { $next = '1'; $width = 2 }
    while ($next.Length -lt $width) { $next = '0' + $next }
    Write-WikiOut ($p + '-' + $next + [char]10)
}
