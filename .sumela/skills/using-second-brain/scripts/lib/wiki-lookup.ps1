# lib/wiki-lookup.ps1 - what the read-only lookups share (R1-18), twin of lib/wiki-lookup.sh, which
# documents the folding, the terms, the dates, reading a file and the line structure in full.
# Dot-sourced at the top level of lib/wiki-catalog.ps1, lib/wiki-search.ps1 and lib/wiki-entry.ps1
# (never inside a function). Loading it defines classes and a few functions; it runs nothing.
#
# The per-line work lives in classes: a PowerShell function call costs tens of microseconds, a
# static method a few, and a 512 KB register has ten thousand lines. Every comparison is ordinal
# and every case change ASCII-only, so the answers are the bash twin's byte for byte under any
# culture [RU-M2]: bash folds UTF-8 bytes under LC_ALL=C, this twin folds the decoded characters,
# which is the same for valid UTF-8 (a file that is not valid UTF-8 is read with U+FFFD in place of
# its bad bytes here, and may print differently). Keep this file ASCII-only: Windows PowerShell 5.1
# reads a script without a BOM as ANSI.
#
#   [WikiLookup]::LoadFold(<fold-latin.tsv>), ::FoldText(s), ::Hit(folded, term), ::Terms(query),
#   ::IsDate(s), ::NameDate(stem), ::Clean(s), ::Trim(s), ::Trim3(s), ::Cut(s, maxBytes),
#   ::Bound(s, maxBytes), ::Bytes(s), ::AsciiLower(s), ::CompareUtf8(a, b), ::ByteKey(s),
#   ::DescDate(d) (ordinal sort keys), ::ReadLines(path) -> [WikiLines] (L: the lines, CRs and a
#   leading BOM dropped, each cut at its first NUL; Off: 1 when a first line holding only the BOM
#   was skipped, so line i (0-based) is physical line i + 1 + Off; Ok: $false when the file
#   cannot be read)
#   [WikiParse]::Parse(<lines>) -> K (fm-open fm-close fm fence comment heading setext blank
#   text), Lv, Tx, Fk, Fv, one per line (wiki-lookup.sh doc_parse, the recall re-parse included)
#   [WikiSearchState]: search's state (lib/wiki-search.ps1); [WikiEntryParse]: entry's parser
#   (lib/wiki-entry.ps1). Every class lives here: PowerShell resolves the types a class names when
#   it parses the file that holds it, before any dot-source in that file has run.
#   Get-WikiLookupTerms <query>      the terms ([string[]], empty when none)
#   Initialize-WikiLookupFold        loads the fold table once; an internal error when it is missing
#   Get-WikiLookupMdFiles <dir> [-Deep]   wiki_lookup_md_files (paths with /, sorted by UTF-8 bytes;
#                                    <dir> read physically, printed as given; links, names starting
#                                    with "." and anything but a regular file left out)
#   Get-WikiLookupCollection <name> <root> <dir>   wiki_lookup_collection: <dir>, or '' after the
#                                    notice when it (or a directory between <root> and it) is a link;
#                                    the root itself is read physically, a link above it allowed
#   Get-WikiLookupKey <path>, Get-WikiLookupArtifacts, Get-WikiLookupReviews (@(<base>, <dir>)),
#   Get-WikiLookupSlash <path>

class WikiLines {
    [string[]]$L
    [int]$Off
    [bool]$Ok
    WikiLines([string[]]$l, [int]$off, [bool]$ok) { $this.L = $l; $this.Off = $off; $this.Ok = $ok }
}

class WikiLookup {
    static [System.Collections.Generic.Dictionary[string, string]]$Fold = $null
    static [regex]$NonAscii = [regex]::new('[^\x00-\x7F]')
    static [regex]$NonAsciiRun = [regex]::new('([^\x00-\x7F]+)')
    static [regex]$Control = [regex]::new('[\x01-\x1F\x7F-\x9F]')
    static [System.Text.UTF8Encoding]$Utf8 = [System.Text.UTF8Encoding]::new($false)
    static [char[]]$Blank = [char[]]@([char]32, [char]9)

    static [void] LoadFold([string]$Path) {
        $d = [System.Collections.Generic.Dictionary[string, string]]::new([StringComparer]::Ordinal)
        $text = [WikiLookup]::Utf8.GetString([IO.File]::ReadAllBytes($Path))
        foreach ($raw in $text.Split([char]10)) {
            $line = $raw
            if ($line.EndsWith([string][char]13, [StringComparison]::Ordinal)) { $line = $line.Substring(0, $line.Length - 1) }
            if ($line.StartsWith('#', [StringComparison]::Ordinal) -or ($line.Trim([WikiLookup]::Blank).Length -eq 0)) { continue }
            $n = $line.IndexOf([char]9)
            if ($n -lt 1) { continue }
            $k = $line.Substring(0, $n)
            if ($k.StartsWith([string][char]0xFEFF, [StringComparison]::Ordinal)) { $k = $k.Substring(1) }
            $d[$k] = $line.Substring($n + 1)
        }
        [WikiLookup]::Fold = $d
    }

    static [string] AsciiLower([string]$s) {
        if (-not [WikiLookup]::NonAscii.IsMatch($s)) { return $s.ToLowerInvariant() }
        $parts = [WikiLookup]::NonAsciiRun.Split($s)
        $sb = [System.Text.StringBuilder]::new()
        for ($i = 0; $i -lt $parts.Length; $i++) {
            if (($i % 2) -eq 0) { [void]$sb.Append($parts[$i].ToLowerInvariant()) } else { [void]$sb.Append($parts[$i]) }
        }
        return $sb.ToString()
    }

    # What one non-ASCII character folds to (wiki-lookup.sh fold_of): the table, a combining mark
    # to nothing, a Unicode space or punctuation mark to a space, anything else to itself.
    static [string] FoldChar([char]$ch) {
        [string]$v = $null
        if ([WikiLookup]::Fold.TryGetValue([string]$ch, [ref]$v)) { return $v }
        $c = [int]$ch
        if (($c -ge 0xA0) -and ($c -le 0xBF)) { if (($c -eq 0xAA) -or ($c -eq 0xB5) -or ($c -eq 0xBA)) { return [string]$ch }; return ' ' }
        if (($c -ge 0x300) -and ($c -le 0x36F)) { return '' }
        if (($c -ge 0x2000) -and ($c -le 0x206F)) { return ' ' }
        if (($c -ge 0x3000) -and ($c -le 0x303F)) {
            if ((($c -ge 0x3005) -and ($c -le 0x3007)) -or (($c -ge 0x3021) -and ($c -le 0x3029)) -or (($c -ge 0x3031) -and ($c -le 0x3035)) -or (($c -ge 0x3038) -and ($c -le 0x303C))) { return [string]$ch }
            return ' '
        }
        return [string]$ch
    }

    static [string] FoldText([string]$s) {
        if (-not [WikiLookup]::NonAscii.IsMatch($s)) { return $s.ToLowerInvariant() }
        $parts = [WikiLookup]::NonAsciiRun.Split($s)
        $sb = [System.Text.StringBuilder]::new()
        for ($i = 0; $i -lt $parts.Length; $i++) {
            if (($i % 2) -eq 0) { [void]$sb.Append($parts[$i].ToLowerInvariant()); continue }
            foreach ($ch in $parts[$i].ToCharArray()) { [void]$sb.Append([WikiLookup]::FoldChar($ch)) }
        }
        return $sb.ToString()
    }

    static [bool] Hit([string]$s, [string]$t) {
        $p = 0
        while ($p -le $s.Length) {
            $i = $s.IndexOf($t, $p, [StringComparison]::Ordinal)
            if ($i -lt 0) { return $false }
            if ($i -eq 0) { return $true }
            $c = [int]$s[$i - 1]
            if (-not ((($c -ge 97) -and ($c -le 122)) -or (($c -ge 48) -and ($c -le 57)) -or ($c -ge 128))) { return $true }
            $p = $i + 1
        }
        return $false
    }

    static [string[]] Terms([string]$q) {
        $f = [WikiLookup]::FoldText($q) + ' '
        $all = [System.Collections.Generic.List[string]]::new()
        $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        $cur = [System.Text.StringBuilder]::new()
        $joiners = [char[]]@([char]95, [char]46, [char]47, [char]45)
        foreach ($ch in $f.ToCharArray()) {
            $c = [int]$ch
            if ((($c -ge 97) -and ($c -le 122)) -or (($c -ge 48) -and ($c -le 57)) -or ($c -eq 95) -or ($c -eq 46) -or ($c -eq 47) -or ($c -eq 45) -or ($c -ge 128)) {
                [void]$cur.Append($ch); continue
            }
            if ($cur.Length -gt 0) {
                $w = $cur.ToString().Trim($joiners)
                if (($w.Length -gt 0) -and $seen.Add($w)) { $all.Add($w) }
                [void]$cur.Clear()
            }
        }
        $short = 0
        foreach ($w in $all) { if ([WikiLookup]::Utf8.GetByteCount($w) -lt 2) { $short++ } }
        $out = [System.Collections.Generic.List[string]]::new()
        foreach ($w in $all) {
            if ($out.Count -ge 16) { break }
            if (([WikiLookup]::Utf8.GetByteCount($w) -ge 2) -or ($short -eq $all.Count)) { $out.Add($w) }
        }
        return $out.ToArray()
    }

    static [bool] IsDate([string]$s) {
        if (-not [regex]::IsMatch($s, '\A[0-9][0-9][0-9][0-9]-[01][0-9]-[0-3][0-9]\z')) { return $false }
        $m = [int]$s.Substring(5, 2)
        $d = [int]$s.Substring(8, 2)
        return (($m -ge 1) -and ($m -le 12) -and ($d -ge 1) -and ($d -le 31))
    }

    static [string] NameDate([string]$b) {
        if ($b.Length -lt 10) { return '' }
        if ($b.Length -gt 10) {
            $c = $b[10]
            if (($c -ne [char]45) -and ($c -ne [char]95) -and ($c -ne [char]84) -and ($c -ne [char]46)) { return '' }
        }
        $d = $b.Substring(0, 10)
        if ([WikiLookup]::IsDate($d)) { return $d }
        return ''
    }

    # A TAB as a space; every other C0 control, DEL and every C1 control (U+0080-U+009F) as ?.
    static [string] Clean([string]$s) {
        if (-not [WikiLookup]::Control.IsMatch($s)) { return $s }
        $s = $s.Replace([string][char]9, ' ')
        return [WikiLookup]::Control.Replace($s, '?')
    }

    static [string] Trim([string]$s) { return $s.Trim([WikiLookup]::Blank) }

    static [string] Trim3([string]$L) {
        $k = 0
        while (($k -lt 3) -and ($k -lt $L.Length) -and ($L[$k] -eq [char]32)) { $k++ }
        return $L.Substring($k)
    }

    static [int] Bytes([string]$s) { return [WikiLookup]::Utf8.GetByteCount($s) }

    static [string] Cut([string]$s, [int]$lim) {
        $b = [WikiLookup]::Utf8.GetBytes($s)
        if ($b.Length -le $lim) { return $s }
        if ($lim -le 0) { return '' }
        $i = $lim
        while (($i -gt 0) -and (($b[$i - 1] -band 0xC0) -eq 0x80)) { $i-- }
        $n = $lim
        if ($i -gt 0) {
            $c = [int]$b[$i - 1]
            $need = 1
            if ($c -ge 0xF0) { $need = 4 } elseif ($c -ge 0xE0) { $need = 3 } elseif ($c -ge 0xC0) { $need = 2 }
            if (($lim - $i + 1) -lt $need) { $n = $i - 1 }
        }
        return [WikiLookup]::Utf8.GetString($b, 0, $n)
    }

    static [string] Bound([string]$s, [int]$lim) {
        $t = [WikiLookup]::Cut($s, $lim)
        if ([string]::Equals($t, $s, [StringComparison]::Ordinal)) { return $s }
        return $t + '...'
    }

    static [int] CompareUtf8([string]$a, [string]$b) {
        $x = [WikiLookup]::Utf8.GetBytes($a)
        $y = [WikiLookup]::Utf8.GetBytes($b)
        $n = [Math]::Min($x.Length, $y.Length)
        for ($i = 0; $i -lt $n; $i++) { if ($x[$i] -ne $y[$i]) { return ([int]$x[$i] - [int]$y[$i]) } }
        return ($x.Length - $y.Length)
    }

    # Sort keys compared with [StringComparer]::Ordinal: ByteKey orders as the UTF-8 bytes do
    # (LC_ALL=C sort), DescDate puts a newer YYYY-MM-DD first and an undated one ("") last. Sort
    # with [Array]::Sort([Array]$keys, [Array]$items, [Collections.IComparer]<comparer>): without
    # the casts PowerShell binds an overload that sorts the keys and leaves the items.
    static [string] ByteKey([string]$s) {
        $b = [WikiLookup]::Utf8.GetBytes($s)
        $c = [char[]]::new($b.Length)
        for ($i = 0; $i -lt $b.Length; $i++) { $c[$i] = [char]$b[$i] }
        return [string]::new($c)
    }
    static [string] DescDate([string]$d) {
        if ($d.Length -ne 10) { return '~~~~~~~~~~' }
        $c = [char[]]::new(10)
        for ($i = 0; $i -lt 10; $i++) { $c[$i] = [char](0x70 - [int]$d[$i]) }
        return [string]::new($c)
    }

    static [WikiLines] ReadLines([string]$Path) {
        [byte[]]$b = $null
        try { $b = [IO.File]::ReadAllBytes($Path) } catch { return [WikiLines]::new([string[]]@(), 0, $false) }
        $text = [WikiLookup]::Utf8.GetString($b)
        if ($text.Length -eq 0) { return [WikiLines]::new([string[]]@(), 0, $true) }
        $parts = $text.Split([char]10)
        $n = $parts.Length
        if ($text.EndsWith([string][char]10, [StringComparison]::Ordinal)) { $n-- }
        for ($i = 0; $i -lt $n; $i++) {
            $z = $parts[$i].IndexOf([char]0)
            if ($z -ge 0) { $parts[$i] = $parts[$i].Substring(0, $z) }
        }
        $start = 0
        $off = 0
        if (($n -gt 0) -and $parts[0].StartsWith([string][char]0xFEFF, [StringComparison]::Ordinal)) {
            $first = $parts[0].Substring(1)
            if (($first.Length -eq 0) -or [string]::Equals($first, [string][char]13, [StringComparison]::Ordinal)) { $start = 1; $off = 1 } else { $parts[0] = $first }
        }
        $out = [string[]]::new([Math]::Max(0, $n - $start))
        for ($i = $start; $i -lt $n; $i++) {
            $l = $parts[$i]
            if ($l.EndsWith([string][char]13, [StringComparison]::Ordinal)) { $l = $l.Substring(0, $l.Length - 1) }
            $out[$i - $start] = $l
        }
        return [WikiLines]::new($out, $off, $true)
    }
}

# The line structure (wiki-lookup.sh _WIKI_AWK_DOC, doc_parse), 0-based: frontmatter, fences,
# comment blocks opened only at a line start, ATX and setext headings, and the recall re-parse
# when the file ends inside an unclosed frontmatter, comment or fence.
class WikiParse {
    [string[]]$K
    [int[]]$Lv
    [string[]]$Tx
    [string[]]$Fk
    [string[]]$Fv
    static [regex]$FmKeyRx = [regex]::new('\A[A-Za-z_][A-Za-z0-9_-]*:')
    static [regex]$FmItemRx = [regex]::new('\A[ \t]*- ')
    static [regex]$CloseHashRx = [regex]::new('[ \t]+#+\z')
    static [regex]$UnderRx = [regex]::new('\A(=+|-+)\z')
    static [regex]$NotTextRx = [regex]::new('\A([-*+]|[0-9]+[.)])([ \t]|\z)')

    static [bool] SetextUnder([string]$s) { return [WikiParse]::UnderRx.IsMatch([WikiLookup]::Trim3($s).TrimEnd([WikiLookup]::Blank)) }
    static [bool] SetextText([string]$s) {
        if ($s.Trim([WikiLookup]::Blank).Length -eq 0) { return $false }
        $t = [WikiLookup]::Trim3($s)
        if ($t.StartsWith(' ', [StringComparison]::Ordinal) -or $t.StartsWith([string][char]9, [StringComparison]::Ordinal)) { return $false }
        if ([WikiParse]::NotTextRx.IsMatch($t) -or $t.StartsWith('|', [StringComparison]::Ordinal) -or $t.StartsWith('>', [StringComparison]::Ordinal)) { return $false }
        return $true
    }

    static [WikiParse] Parse([string[]]$A) {
        $p = [WikiParse]::new()
        $n = $A.Length
        $p.K = [string[]]::new($n); $p.Lv = [int[]]::new($n); $p.Tx = [string[]]::new($n); $p.Fk = [string[]]::new($n); $p.Fv = [string[]]::new($n)
        $noopen = [System.Collections.Generic.HashSet[int]]::new()
        for ($pass = 1; $pass -le 200; $pass++) {
            $u = $p.Pass($A, $noopen)
            if ($u -lt 0) { break }
            [void]$noopen.Add($u)
        }
        return $p
    }

    # One pass; returns the index of an unclosed opener (-1 when everything closed).
    [int] Pass([string[]]$A, [System.Collections.Generic.HashSet[int]]$noopen) {
        $n = $A.Length
        $fm = $false; $fence = ''; $com = $false; $fopen = -1; $copen = -1
        for ($i = 0; $i -lt $n; $i++) {
            $L = $A[$i]
            $this.Lv[$i] = 0; $this.Tx[$i] = ''; $this.Fk[$i] = ''; $this.Fv[$i] = ''
            if (($i -eq 0) -and [string]::Equals($L, '---', [StringComparison]::Ordinal) -and -not $noopen.Contains(0)) { $fm = $true; $this.K[$i] = 'fm-open'; continue }
            if ($fm) {
                if ([string]::Equals($L, '---', [StringComparison]::Ordinal) -or [string]::Equals($L, '...', [StringComparison]::Ordinal)) { $fm = $false; $this.K[$i] = 'fm-close'; continue }
                $this.K[$i] = 'fm'
                $m = [WikiParse]::FmKeyRx.Match($L)
                if ($m.Success) { $this.Fk[$i] = $L.Substring(0, $m.Length - 1); $this.Fv[$i] = [WikiLookup]::Trim($L.Substring($m.Length)) }
                else {
                    $m = [WikiParse]::FmItemRx.Match($L)
                    if ($m.Success) { $this.Fv[$i] = [WikiLookup]::Trim($L.Substring($m.Length)) }
                }
                continue
            }
            if ($fence.Length -gt 0) {
                $this.K[$i] = 'fence'
                if ([WikiLookup]::Trim3($L).StartsWith($fence, [StringComparison]::Ordinal)) { $fence = '' }
                continue
            }
            if ($com) {
                $this.K[$i] = 'comment'
                if ($L.IndexOf('-->', [StringComparison]::Ordinal) -ge 0) { $com = $false }
                continue
            }
            $t3 = [WikiLookup]::Trim3($L)
            if (($t3.StartsWith('```', [StringComparison]::Ordinal) -or $t3.StartsWith('~~~', [StringComparison]::Ordinal)) -and -not $noopen.Contains($i)) {
                $fence = $t3.Substring(0, 3); $fopen = $i; $this.K[$i] = 'fence'; continue
            }
            if ($t3.StartsWith('<!--', [StringComparison]::Ordinal)) {
                $this.K[$i] = 'comment'
                if ($t3.IndexOf('-->', 4, [StringComparison]::Ordinal) -lt 0) {
                    if ($noopen.Contains($i)) { $this.K[$i] = 'text' } else { $com = $true; $copen = $i }
                }
                continue
            }
            $hl = 0
            while (($hl -lt $t3.Length) -and ($t3[$hl] -eq [char]35)) { $hl++ }
            if (($hl -ge 1) -and ($hl -le 6) -and (($hl -eq $t3.Length) -or ($t3[$hl] -eq [char]32) -or ($t3[$hl] -eq [char]9))) {
                $this.K[$i] = 'heading'; $this.Lv[$i] = $hl
                $this.Tx[$i] = [WikiParse]::CloseHashRx.Replace([WikiLookup]::Trim($t3.Substring($hl)), '')
                continue
            }
            if (($i + 1 -lt $n) -and [WikiParse]::SetextText($L) -and [WikiParse]::SetextUnder($A[$i + 1])) {
                $this.K[$i] = 'heading'; $this.Tx[$i] = [WikiLookup]::Trim($L)
                if ([WikiLookup]::Trim3($A[$i + 1]).StartsWith('=', [StringComparison]::Ordinal)) { $this.Lv[$i] = 1 } else { $this.Lv[$i] = 2 }
                $i++
                $this.K[$i] = 'setext'; $this.Lv[$i] = 0; $this.Tx[$i] = ''; $this.Fk[$i] = ''; $this.Fv[$i] = ''
                continue
            }
            if ($L.Trim([WikiLookup]::Blank).Length -eq 0) { $this.K[$i] = 'blank' } else { $this.K[$i] = 'text' }
        }
        if ($com) { return $copen }
        if ($fm) { return 0 }
        if ($fence.Length -gt 0) { return $fopen }
        return -1
    }
}

# search's per-document state (lib/wiki-search.ps1): the best multiplier per term, the first own
# (unstruck), index and struck line per document, whether a live line matched, the index-line
# link targets.
class WikiSearchState {
    [string[]]$Terms
    [System.Collections.Generic.Dictionary[string, int[]]]$Best
    [System.Collections.Generic.Dictionary[string, string]]$Own
    [System.Collections.Generic.Dictionary[string, string]]$Idx
    [System.Collections.Generic.Dictionary[string, string]]$Strk
    [System.Collections.Generic.HashSet[string]]$Live
    [System.Collections.Generic.HashSet[string]]$Docs
    [string]$WikiKey
    static [regex]$ListRx = [regex]::new('\A[-*+][ \t]+')
    static [regex]$SchemeRx = [regex]::new('\A[A-Za-z][A-Za-z0-9+.-]*:')

    WikiSearchState([string[]]$terms, [string]$wikiKey) {
        $this.Terms = $terms
        $this.WikiKey = $wikiKey
        $this.Best = [System.Collections.Generic.Dictionary[string, int[]]]::new([StringComparer]::Ordinal)
        $this.Own = [System.Collections.Generic.Dictionary[string, string]]::new([StringComparer]::Ordinal)
        $this.Idx = [System.Collections.Generic.Dictionary[string, string]]::new([StringComparer]::Ordinal)
        $this.Strk = [System.Collections.Generic.Dictionary[string, string]]::new([StringComparer]::Ordinal)
        $this.Live = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        $this.Docs = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    }

    static [string] Norm([string]$p) {
        $parts = $p.Split([char]47)
        $o = [System.Collections.Generic.List[string]]::new()
        for ($i = 0; $i -lt $parts.Length; $i++) {
            $s = $parts[$i]
            if ([string]::Equals($s, '.', [StringComparison]::Ordinal) -or (($s.Length -eq 0) -and ($i -gt 0))) { continue }
            if ([string]::Equals($s, '..', [StringComparison]::Ordinal) -and ($o.Count -gt 0) -and -not [string]::Equals($o[$o.Count - 1], '..', [StringComparison]::Ordinal) -and ($o[$o.Count - 1].Length -gt 0)) {
                $o.RemoveAt($o.Count - 1); continue
            }
            $o.Add($s)
        }
        return [string]::Join('/', $o.ToArray())
    }

    static [string] DirOf([string]$p) {
        $i = $p.LastIndexOf([char]47)
        if ($i -lt 0) { return '' }
        return $p.Substring(0, $i)
    }

    static [bool] Struck([string]$L) {
        $t = [WikiLookup]::Trim($L)
        $m = [WikiSearchState]::ListRx.Match($t)
        if ($m.Success) { $t = $t.Substring($m.Length) }
        return $t.StartsWith('~~', [StringComparison]::Ordinal)
    }

    [string] Target([string]$s, [string]$self) {
        $u = $s
        while ($true) {
            $i = $u.IndexOf('[[', [StringComparison]::Ordinal)
            if ($i -lt 0) { break }
            $u = $u.Substring($i + 2)
            $j = $u.IndexOf(']]', [StringComparison]::Ordinal)
            if ($j -lt 0) { break }
            $t = $u.Substring(0, $j)
            $u = $u.Substring($j + 2)
            $c = $t.IndexOfAny([char[]]@([char]124, [char]35))
            if ($c -ge 0) { $t = $t.Substring(0, $c) }
            $t = [WikiLookup]::Trim($t)
            if ($t.Length -eq 0) { continue }
            if (-not $t.EndsWith('.md', [StringComparison]::Ordinal)) { $t += '.md' }
            $t = [WikiSearchState]::Norm($this.WikiKey + '/' + $t)
            if ($this.Docs.Contains($t)) { return $t }
        }
        $u = $s
        while ($true) {
            $i = $u.IndexOf('](', [StringComparison]::Ordinal)
            if ($i -lt 0) { break }
            $u = $u.Substring($i + 2)
            $j = $u.IndexOf([char]41)
            if ($j -lt 0) { break }
            $t = $u.Substring(0, $j)
            $u = $u.Substring($j + 1)
            if ($t.StartsWith('<', [StringComparison]::Ordinal)) { $t = $t.Substring(1) }
            $c = $t.IndexOfAny([char[]]@([char]32, [char]9))
            if ($c -ge 0) { $t = $t.Substring(0, $c) }
            if ($t.EndsWith('>', [StringComparison]::Ordinal)) { $t = $t.Substring(0, $t.Length - 1) }
            $c = $t.IndexOf([char]35)
            if ($c -ge 0) { $t = $t.Substring(0, $c) }
            if (($t.Length -eq 0) -or [WikiSearchState]::SchemeRx.IsMatch($t) -or $t.StartsWith('/', [StringComparison]::Ordinal)) { continue }
            $t = [WikiSearchState]::Norm([WikiSearchState]::DirOf($self) + '/' + $t)
            if ($this.Docs.Contains($t)) { return $t }
        }
        return $self
    }

    [void] Hit([string]$u, [int]$m, [string]$text, [string]$line, [bool]$idx) {
        $f = [WikiLookup]::FoldText($text)
        $nt = $this.Terms.Length
        $h = [bool[]]::new($nt)
        $any = $false
        for ($i = 0; $i -lt $nt; $i++) { if ([WikiLookup]::Hit($f, $this.Terms[$i])) { $h[$i] = $true; $any = $true } }
        if (-not $any) { return }
        if ($idx) { $u = $this.Target($line, $u) }
        [int[]]$b = $null
        if (-not $this.Best.TryGetValue($u, [ref]$b)) { $b = [int[]]::new($nt); $this.Best[$u] = $b }
        for ($i = 0; $i -lt $nt; $i++) { if ($h[$i] -and ($b[$i] -lt $m)) { $b[$i] = $m } }
        $st = (-not $idx) -and [WikiSearchState]::Struck($line)
        if (-not $st) { [void]$this.Live.Add($u) }
        if ($st -and -not $this.Strk.ContainsKey($u)) { $this.Strk[$u] = $line }
        if ((-not $idx) -and (-not $st) -and -not $this.Own.ContainsKey($u)) { $this.Own[$u] = $line }
        if ($idx -and -not $this.Idx.ContainsKey($u)) { $this.Idx[$u] = $line }
    }
}

# entry's parser (lib/wiki-entry.ps1), wiki-entry.sh's _WIKI_AWK_ENTRY. The lines are 1-based
# (A[0] unused); per entry j (0-based lists) its first and last line, ID, title, Status, kind
# (h heading, b bullet line, t table row) and a table row's header and separator lines (0 when none).
class WikiEntryParse {
    [string[]]$A
    [int]$N
    [int]$Off
    [System.Collections.Generic.List[int]]$ES = [System.Collections.Generic.List[int]]::new()
    [System.Collections.Generic.List[int]]$EE = [System.Collections.Generic.List[int]]::new()
    [System.Collections.Generic.List[int]]$EH = [System.Collections.Generic.List[int]]::new()
    [System.Collections.Generic.List[int]]$ESP = [System.Collections.Generic.List[int]]::new()
    [System.Collections.Generic.List[string]]$EID = [System.Collections.Generic.List[string]]::new()
    [System.Collections.Generic.List[string]]$ETI = [System.Collections.Generic.List[string]]::new()
    [System.Collections.Generic.List[string]]$EST = [System.Collections.Generic.List[string]]::new()
    [System.Collections.Generic.List[string]]$ET = [System.Collections.Generic.List[string]]::new()
    [System.Collections.Generic.List[bool]]$Got = [System.Collections.Generic.List[bool]]::new()
    static [regex]$IdRx = [regex]::new('\A[A-Z][A-Z0-9]*-[0-9][A-Za-z0-9]*(-[A-Za-z0-9]+)*\z')
    static [regex]$LeadRx = [regex]::new('\A[A-Z][A-Z0-9]*-[0-9][A-Za-z0-9]*(-[A-Za-z0-9]+)*')
    static [regex]$MarkupRx = [regex]::new('\*\*|__|`|~~|\[\[|\]\]')
    static [regex]$SepRx = [regex]::new('\A[ \t]*\|?[ \t:|-]*-[ \t:|-]*\z')
    static [regex]$PipeRx = [regex]::new('\A[ \t]*\|')
    static [regex]$BulletLineRx = [regex]::new('\A[ \t]*([-*+]|[0-9]+[.)])[ \t]+')
    static [regex]$TaskBoxRx = [regex]::new('\A\[[ xX]\][ \t]+')
    static [regex]$IndentRx = [regex]::new('\A[ \t]')
    static [regex]$BulletRx = [regex]::new('\A[ \t]*([-*+][ \t]+)?')
    static [regex]$Status1Rx = [regex]::new('\A\*\*[Ss]tatus:?\*\*:?')
    static [regex]$Status2Rx = [regex]::new('\A__[Ss]tatus:?__:?')
    static [regex]$Status3Rx = [regex]::new('\A[Ss]tatus:')
    static [regex]$EdgeRx = [regex]::new('\A[*_`]+|[*_`]+\z')
    static [regex]$BlankRx = [regex]::new('\A[ \t]*\z')
    static [string]$LidRest = ''
    static [bool]$LeadMk = $false
    static [bool]$StOk = $false
    static [bool]$IsBul = $false

    static [bool] IsId([string]$s) { return [WikiEntryParse]::IdRx.IsMatch($s) }
    static [string] LeadMarkup([string]$s) {
        [WikiEntryParse]::LeadMk = $false
        while ($s.Length -gt 0) {
            if ($s.StartsWith('**', [StringComparison]::Ordinal) -or $s.StartsWith('__', [StringComparison]::Ordinal) -or $s.StartsWith('~~', [StringComparison]::Ordinal)) { $s = $s.Substring(2); [WikiEntryParse]::LeadMk = $true; continue }
            if (($s[0] -eq [char]96) -or ($s[0] -eq [char]91)) { $s = $s.Substring(1); [WikiEntryParse]::LeadMk = $true; continue }
            break
        }
        return $s
    }
    # The ID <s> starts with, markup first dropped ('' when none); LidRest the text after it.
    static [string] LeadId([string]$s) {
        [WikiEntryParse]::LidRest = ''
        $t = [WikiEntryParse]::LeadMarkup($s)
        $m = [WikiEntryParse]::LeadRx.Match($t)
        if (-not $m.Success) { return '' }
        if ($m.Length -lt $t.Length) {
            $c = [int]$t[$m.Length]
            if ((($c -ge 65) -and ($c -le 90)) -or (($c -ge 97) -and ($c -le 122)) -or (($c -ge 48) -and ($c -le 57)) -or ($c -eq 95)) { return '' }
            if (($c -eq 46) -and ($m.Length + 1 -lt $t.Length) -and ([int]$t[$m.Length + 1] -ge 48) -and ([int]$t[$m.Length + 1] -le 57)) { return '' }
        }
        [WikiEntryParse]::LidRest = $t.Substring($m.Length)
        return $m.Value
    }
    static [string] Closers([string]$s) {
        while ($s.Length -gt 0) {
            if ($s.StartsWith('**', [StringComparison]::Ordinal) -or $s.StartsWith('__', [StringComparison]::Ordinal) -or $s.StartsWith('~~', [StringComparison]::Ordinal)) { $s = $s.Substring(2); continue }
            if (($s[0] -eq [char]96) -or ($s[0] -eq [char]93)) { $s = $s.Substring(1); continue }
            break
        }
        return $s
    }
    static [string] TailClosers([string]$s) {
        while ($s.Length -gt 0) {
            if ($s.EndsWith('**', [StringComparison]::Ordinal) -or $s.EndsWith('__', [StringComparison]::Ordinal) -or $s.EndsWith('~~', [StringComparison]::Ordinal)) { $s = $s.Substring(0, $s.Length - 2); continue }
            $c = $s[$s.Length - 1]
            if (($c -eq [char]96) -or ($c -eq [char]93)) { $s = $s.Substring(0, $s.Length - 1); continue }
            break
        }
        return $s
    }
    static [string] StripSep([string]$s) {
        while ($s.Length -gt 0) {
            $c = [int]$s[0]
            if (($c -eq 32) -or ($c -eq 9) -or ($c -eq 58) -or ($c -eq 45) -or ($c -eq 46) -or ($c -eq 41) -or ($c -eq 0x2014) -or ($c -eq 0x2013) -or ($c -eq 0x00B7)) { $s = $s.Substring(1); continue }
            break
        }
        return $s
    }
    static [string] TitleOf([string]$r) {
        $mk = [WikiEntryParse]::LeadMk
        if ($mk -and $r.StartsWith('](', [StringComparison]::Ordinal)) {
            # [ID](target): the target dropped [R1-18 review 2]
            $j = $r.IndexOf([char]41)
            if ($j -ge 0) { $r = $r.Substring($j + 1) } else { $r = $r.Substring(2) }
        }
        if ($mk) { $r = [WikiEntryParse]::Closers($r) }
        $r = [WikiEntryParse]::StripSep($r)
        if ($mk) { $r = [WikiEntryParse]::TailClosers([WikiLookup]::Trim($r)) }
        return [WikiLookup]::Trim($r)
    }
    static [string] CellClean([string]$s) { return [WikiLookup]::Trim([WikiEntryParse]::MarkupRx.Replace($s, '')) }
    # The cells of a table row: split at a | that is not escaped (\| is a pipe inside a cell).
    static [string[]] Cells([string]$s) {
        $s = [WikiLookup]::Trim($s)
        if ($s.StartsWith('|', [StringComparison]::Ordinal)) { $s = $s.Substring(1) }
        if ($s.EndsWith('|', [StringComparison]::Ordinal) -and -not $s.EndsWith('\|', [StringComparison]::Ordinal)) { $s = $s.Substring(0, $s.Length - 1) }
        if ($s.Length -eq 0) { return [string[]]@() }
        $s = $s.Replace('\|', [string][char]1)
        $c = $s.Split([char]124)
        for ($i = 0; $i -lt $c.Length; $i++) { $c[$i] = $c[$i].Replace([string][char]1, '|') }
        return $c
    }
    static [bool] IsSep([string]$s) { return ([WikiEntryParse]::SepRx.IsMatch($s) -and ($s.IndexOf([char]124) -ge 0)) }
    static [bool] IsBlank([string]$s) { return [WikiEntryParse]::BlankRx.IsMatch($s) }
    # The Status value of a line; StOk says whether the line is a Status line at all [R1-18 review]
    # (a [string] method returns '' for $null, so the flag, as bash's STOK, carries it).
    static [string] StatusOf([string]$s) {
        [WikiEntryParse]::StOk = $false
        $s = $s.Substring([WikiEntryParse]::BulletRx.Match($s).Length)
        $m = [WikiEntryParse]::Status1Rx.Match($s)
        if (-not $m.Success) { $m = [WikiEntryParse]::Status2Rx.Match($s) }
        if (-not $m.Success) { $m = [WikiEntryParse]::Status3Rx.Match($s) }
        if (-not $m.Success) { return '' }
        [WikiEntryParse]::StOk = $true
        $v = [WikiLookup]::Trim($s.Substring($m.Length))
        return [WikiLookup]::Trim([WikiEntryParse]::EdgeRx.Replace($v, ''))
    }
    # The text of a list item ("-", "*", "+", "1." or "1)", any indent) after its marker and a task
    # box ("[ ]", "[x]"); IsBul says whether the line is a list item at all.
    static [string] BulletText([string]$s) {
        [WikiEntryParse]::IsBul = $false
        $m = [WikiEntryParse]::BulletLineRx.Match($s)
        if (-not $m.Success) { return '' }
        [WikiEntryParse]::IsBul = $true
        $t = $s.Substring($m.Length)
        $b = [WikiEntryParse]::TaskBoxRx.Match($t)
        if ($b.Success) { $t = $t.Substring($b.Length) }
        return $t
    }
    static [int] IndentOf([string]$s) {
        $k = 0
        foreach ($ch in $s.ToCharArray()) { if ($ch -eq [char]32) { $k++ } elseif ($ch -eq [char]9) { $k += 4 } else { break } }
        return $k
    }
    static [string] IdNorm([string]$s) {
        $p = [WikiLookup]::AsciiLower($s).ToUpperInvariant().Split([char]45)
        for ($i = 0; $i -lt $p.Length; $i++) {
            if ([regex]::IsMatch($p[$i], '\A[0-9]+\z')) { $p[$i] = $p[$i].TrimStart([char]48); if ($p[$i].Length -eq 0) { $p[$i] = '0' } }
        }
        return [string]::Join('-', $p)
    }

    [int] Add([int]$i, [string]$id, [string]$kind, [string]$title, [int]$hdr, [int]$sepl) {
        $this.ES.Add($i); $this.EE.Add($i); $this.EID.Add($id); $this.ET.Add($kind); $this.ETI.Add($title); $this.EST.Add(''); $this.EH.Add($hdr); $this.ESP.Add($sepl); $this.Got.Add($false)
        return $this.ES.Count - 1
    }

    WikiEntryParse([WikiLines]$r) {
        $this.Off = $r.Off
        $this.N = $r.L.Length
        $this.A = [string[]]::new($this.N + 1)
        $this.A[0] = ''
        for ($i = 0; $i -lt $this.N; $i++) { $this.A[$i + 1] = $r.L[$i] }
        $pp = [WikiParse]::Parse($r.L)
        $cur = -1; $curlev = 0; $tab = $false; $hdr = 0; $sepl = 0; $scol = 0; $icol = 0; $tcol = 0; $lastPipe = -1; $fmst = ''
        $bst = [System.Collections.Generic.List[int]]::new(); $bind = [System.Collections.Generic.List[int]]::new()
        for ($i = 1; $i -le $this.N; $i++) {
            $kd = $pp.K[$i - 1]
            $L = $this.A[$i]
            if ([string]::Equals($kd, 'fm', [StringComparison]::Ordinal)) {
                if ([string]::Equals($pp.Fk[$i - 1], 'decision_status', [StringComparison]::Ordinal) -and ($fmst.Length -eq 0)) { $fmst = $pp.Fv[$i - 1] }
                continue
            }
            # A setext heading without an ID is read as text: it never ends an entry, and it can be
            # the Status line of the entry [R1-18 review 2].
            if ([string]::Equals($kd, 'heading', [StringComparison]::Ordinal) -and ($i -lt $this.N) -and [string]::Equals($pp.K[$i], 'setext', [StringComparison]::Ordinal) -and ([WikiEntryParse]::LeadId($pp.Tx[$i - 1]).Length -eq 0)) { $kd = 'text' }
            if ([string]::Equals($kd, 'heading', [StringComparison]::Ordinal)) {
                $tab = $false; $bst.Clear(); $bind.Clear()
                $id = [WikiEntryParse]::LeadId($pp.Tx[$i - 1])
                if (($cur -ge 0) -and (($id.Length -gt 0) -or ($pp.Lv[$i - 1] -le $curlev))) { $this.EE[$cur] = $i - 1; $cur = -1 }
                if ($id.Length -gt 0) { $cur = $this.Add($i, $id, 'h', [WikiEntryParse]::TitleOf([WikiEntryParse]::LidRest), 0, 0); $curlev = $pp.Lv[$i - 1] }
                continue
            }
            if ([string]::Equals($kd, 'setext', [StringComparison]::Ordinal)) { continue }
            if (-not [string]::Equals($kd, 'text', [StringComparison]::Ordinal)) {
                if (-not ([string]::Equals($kd, 'fence', [StringComparison]::Ordinal) -or [string]::Equals($kd, 'comment', [StringComparison]::Ordinal))) { $tab = $false; $bst.Clear(); $bind.Clear() }
                continue
            }
            if ($cur -ge 0) {
                if (-not $this.Got[$cur]) {
                    $v = [WikiEntryParse]::StatusOf($L)
                    if ([WikiEntryParse]::StOk) { $this.EST[$cur] = $v; $this.Got[$cur] = $true }
                }
                continue
            }
            # Bullet register lines: an ID item at any indent is an entry of its own (a nested one
            # too); an indented line belongs to the innermost open item indented less than it.
            $bt = [WikiEntryParse]::BulletText($L)
            $listItem = [WikiEntryParse]::IsBul
            if ($listItem) {
                $id = [WikiEntryParse]::LeadId($bt)
                if ($id.Length -gt 0) {
                    $k = [WikiEntryParse]::IndentOf($L)
                    while (($bst.Count -gt 0) -and ($bind[$bind.Count - 1] -ge $k)) { $bst.RemoveAt($bst.Count - 1); $bind.RemoveAt($bind.Count - 1) }
                    $j = $this.Add($i, $id, 'b', [WikiEntryParse]::TitleOf([WikiEntryParse]::LidRest), 0, 0)
                    $bst.Add($j); $bind.Add($k); $tab = $false
                    continue
                }
            }
            if (($bst.Count -gt 0) -and [WikiEntryParse]::IndentRx.IsMatch($L)) {
                $k = [WikiEntryParse]::IndentOf($L)
                while (($bst.Count -gt 0) -and ($bind[$bind.Count - 1] -ge $k)) { $bst.RemoveAt($bst.Count - 1); $bind.RemoveAt($bind.Count - 1) }
                if ($bst.Count -gt 0) {
                    foreach ($o in $bst) { $this.EE[$o] = $i }
                    $top = $bst[$bst.Count - 1]
                    if (-not $this.Got[$top]) {
                        $v = [WikiEntryParse]::StatusOf($L)
                        if ([WikiEntryParse]::StOk) { $this.EST[$top] = $v; $this.Got[$top] = $true }
                    }
                    continue
                }
            }
            $bst.Clear(); $bind.Clear()
            if ($listItem) { $tab = $false; continue }
            if (-not [WikiEntryParse]::PipeRx.IsMatch($L)) { $tab = $false; continue }
            if ([WikiEntryParse]::IsSep($L)) {
                if ($tab -and ($i - 1 -eq $lastPipe)) {
                    $hdr = $i - 1; $sepl = $i; $scol = 0; $icol = 0; $tcol = 0
                    $h = [WikiEntryParse]::Cells($this.A[$i - 1])
                    for ($k = 0; $k -lt $h.Length; $k++) {
                        $hn = [WikiLookup]::AsciiLower([WikiEntryParse]::CellClean($h[$k]))
                        if ([string]::Equals($hn, 'status', [StringComparison]::Ordinal) -and ($scol -eq 0)) { $scol = $k + 1 }
                        if ([string]::Equals($hn, 'id', [StringComparison]::Ordinal) -and ($icol -eq 0)) { $icol = $k + 1 }
                        if ([string]::Equals($hn, 'title', [StringComparison]::Ordinal) -and ($tcol -eq 0)) { $tcol = $k + 1 }
                    }
                }
                $tab = $true; $lastPipe = $i; continue
            }
            if (-not $tab) { $tab = $true; $hdr = 0; $sepl = 0; $scol = 0; $icol = 0; $tcol = 0 }
            $lastPipe = $i
            $c = [WikiEntryParse]::Cells($L)
            $ic = 1
            if ($icol -gt 0) { $ic = $icol }
            $c1 = ''
            if ($ic -le $c.Length) { $c1 = [WikiEntryParse]::CellClean($c[$ic - 1]) }
            if (-not [WikiEntryParse]::IsId($c1)) { continue }
            $tc = $ic + 1
            if ($tcol -gt 0) { $tc = $tcol }
            $t = ''
            if ($tc -le $c.Length) { $t = [WikiEntryParse]::CellClean($c[$tc - 1]) }
            $j = $this.Add($i, $c1, 't', $t, $hdr, $sepl)
            $v = ''
            if (($scol -gt 0) -and ($scol -le $c.Length)) { $v = [WikiEntryParse]::CellClean($c[$scol - 1]) }
            $this.EST[$j] = [WikiLookup]::Trim([WikiEntryParse]::EdgeRx.Replace($v, ''))
        }
        if ($cur -ge 0) { $this.EE[$cur] = $this.N }
        for ($k = 0; $k -lt $this.ES.Count; $k++) {
            if ([string]::Equals($this.ET[$k], 'h', [StringComparison]::Ordinal)) {
                while (($this.EE[$k] -gt $this.ES[$k]) -and [WikiEntryParse]::IsBlank($this.A[$this.EE[$k]])) { $this.EE[$k]-- }
            }
        }
        # A table row or bullet line whose ID a heading entry has is a summary of that entry.
        $hid = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        for ($k = 0; $k -lt $this.ES.Count; $k++) { if ([string]::Equals($this.ET[$k], 'h', [StringComparison]::Ordinal)) { [void]$hid.Add([WikiEntryParse]::IdNorm($this.EID[$k])) } }
        for ($k = $this.ES.Count - 1; $k -ge 0; $k--) {
            if ((-not [string]::Equals($this.ET[$k], 'h', [StringComparison]::Ordinal)) -and $hid.Contains([WikiEntryParse]::IdNorm($this.EID[$k]))) {
                $this.ES.RemoveAt($k); $this.EE.RemoveAt($k); $this.EID.RemoveAt($k); $this.ET.RemoveAt($k); $this.ETI.RemoveAt($k); $this.EST.RemoveAt($k); $this.EH.RemoveAt($k); $this.ESP.RemoveAt($k); $this.Got.RemoveAt($k)
            }
        }
        if (($this.ES.Count -eq 1) -and ($this.EST[0].Length -eq 0) -and ($fmst.Length -gt 0)) { $this.EST[0] = $fmst }
    }
}

function Initialize-WikiLookupFold {
    if ($null -ne [WikiLookup]::Fold) { return }
    $f = [IO.Path]::Combine($script:WikiToolDir, 'fold-latin.tsv')
    if (-not (Test-WikiRegularFile $f)) { Exit-WikiInternal ('the fold table is missing, or not a regular file: ' + (Get-WikiLookupSlash $f)) }
    try { [WikiLookup]::LoadFold($f) } catch { Exit-WikiInternal ('cannot read the fold table: ' + $_.Exception.Message) }
}

function Get-WikiLookupTerms([string]$Query) {
    Initialize-WikiLookupFold
    return ,([WikiLookup]::Terms($Query))
}

function Get-WikiLookupSlash([string]$Path) { return $Path.Replace('\', '/') }

function Get-WikiLookupKey([string]$Path) {
    $root = (Get-WikiLookupSlash $script:WikiRoot).TrimEnd('/') + '/'
    $p = Get-WikiLookupSlash $Path
    if ($p.StartsWith($root, [StringComparison]::Ordinal)) { return $p.Substring($root.Length) }
    return $p
}

function Get-WikiLookupArtifacts { return (Get-WikiLookupSlash $script:WikiRoot).TrimEnd('/') + '/docs/second-brain/artifacts' }

function Get-WikiLookupReviews {
    # @(<root>, <dir>): the main checkout's .sumela/reviews and its root, that checkout's .sumela.
    if (Initialize-WikiWorkTree) {
        $r = Invoke-WikiTopGit @('rev-parse', '--path-format=absolute', '--git-common-dir')
        if ($r.ExitCode -ne 0) { Write-WikiGitErr $r }
        else {
            $common = $r.Out.Split([char]10)[0]
            if ($common.EndsWith('/.git', [StringComparison]::Ordinal)) {
                $main = $common.Substring(0, $common.Length - 5)
                $d = $main + '/' + $script:WikiPrefix + '.sumela/reviews'
                if ([IO.Directory]::Exists($d)) { return ,@(($main + '/' + $script:WikiPrefix + '.sumela'), $d) }
            }
        }
    }
    $root = (Get-WikiLookupSlash $script:WikiRoot).TrimEnd('/')
    return ,@(($root + '/.sumela'), ($root + '/.sumela/reviews'))
}

function Test-WikiLookupLinked([string]$Base, [string]$Dir) {
    # wiki_lookup_linked: $Dir, or a directory between $Base and it, is a symbolic link.
    $b = (Get-WikiLookupSlash $Base).TrimEnd('/')
    $d = (Get-WikiLookupSlash $Dir).TrimEnd('/')
    if ([string]::Equals($d, $b, [StringComparison]::Ordinal) -or -not $d.StartsWith($b + '/', [StringComparison]::Ordinal)) {
        return ($null -ne (Get-WikiLinkTarget $d))
    }
    $cur = $b
    foreach ($c in $d.Substring($b.Length + 1).Split([char]47)) {
        $cur = $cur + '/' + $c
        if ($null -ne (Get-WikiLinkTarget $cur)) { return $true }
    }
    return $false
}

function Get-WikiLookupCollection([string]$Name, [string]$Base, [string]$Dir) {
    $d = Get-WikiLookupSlash $Dir
    if (([IO.Directory]::Exists($d) -or [IO.File]::Exists($d)) -and (Test-WikiLookupLinked $Base $d)) {
        Write-WikiErr ('notice: the ' + $Name + ' directory ' + (ConvertTo-WikiSafe (Get-WikiLookupKey $d)) + '/ is a symbolic link or lies under one; it is not read')
        return ''
    }
    return $d
}

function Test-WikiLookupFileItem($Item) {
    # A regular file: no link, no device, no FIFO [R1-18 review]. A FIFO or a device reports a
    # length of 0, and an enumerated FileInfo carries no UnixStat, so a zero-length entry is checked
    # through Test-WikiRegularFile (Get-Item's UnixStat.ItemType); the rest are files.
    if (([int]$Item.Attributes -band [int][IO.FileAttributes]::ReparsePoint) -ne 0) { return $false }
    $len = 0L
    try { $len = $Item.Length } catch { return $false }
    if ($len -gt 0) { return $true }
    return (Test-WikiRegularFile $Item.FullName)
}

function Get-WikiLookupMdFiles([string]$Dir, [switch]$Deep) {
    # wiki_lookup_md_files: the *.md regular files in $Dir (-Deep: at any depth); names starting with
    # "." (files or directories), links and anything but a regular file left out; $Dir itself read
    # through its physical path, the paths printed under $Dir as given, with /, sorted by UTF-8 bytes.
    $out = New-Object System.Collections.Generic.List[string]
    $d0 = (Get-WikiLookupSlash $Dir).TrimEnd('/')
    if (-not [IO.Directory]::Exists($d0)) { return ,($out.ToArray()) }
    $phys = (Get-WikiLookupSlash (Resolve-WikiPhysical $d0)).TrimEnd('/')
    $todo = New-Object System.Collections.Generic.Stack[string]
    $todo.Push($phys)
    $link = [int][IO.FileAttributes]::ReparsePoint
    while ($todo.Count -gt 0) {
        $d = $todo.Pop()
        try { $items = (New-Object IO.DirectoryInfo $d).GetFileSystemInfos() } catch { continue }
        foreach ($it in $items) {
            if ($it.Name.StartsWith('.', [StringComparison]::Ordinal)) { continue }
            if (([int]$it.Attributes -band $link) -ne 0) { continue }
            $p = $d + '/' + $it.Name
            if ($it -is [IO.DirectoryInfo]) { if ($Deep) { $todo.Push($p) }; continue }
            if ($it.Name.EndsWith('.md', [StringComparison]::Ordinal) -and (Test-WikiLookupFileItem $it)) { $out.Add($d0 + $p.Substring($phys.Length)) }
        }
    }
    $arr = $out.ToArray()
    $keys = [string[]]::new($arr.Length)
    for ($i = 0; $i -lt $arr.Length; $i++) { $keys[$i] = [WikiLookup]::ByteKey($arr[$i]) }
    [Array]::Sort([Array]$keys, [Array]$arr, [Collections.IComparer][StringComparer]::Ordinal)
    return ,$arr
}
