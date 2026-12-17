# lib/wiki-lookup.ps1 - what the read-only lookups share (R1-18), twin of lib/wiki-lookup.sh, which
# documents the folding, the terms, the dates and the line structure in full. Dot-sourced at the
# top level of lib/wiki-catalog.ps1, lib/wiki-search.ps1 and lib/wiki-entry.ps1 (never inside a
# function). Loading it defines two classes and a few functions; it runs nothing.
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
#   ::IsDate(s), ::NameDate(stem), ::Clean(s), ::Trim(s), ::Cut(s, maxBytes), ::Bytes(s),
#   ::AsciiLower(s), ::CompareUtf8(a, b), ::ByteKey(s), ::DescDate(d) (ordinal sort keys),
#   ::ReadLines(path) -> [WikiLines] (L: the lines, CRs and
#   a leading BOM dropped; Off: 1 when a first line holding only the BOM was skipped, so line i
#   (0-based) is physical line i + 1 + Off; Ok: $false when the file cannot be read)
#   [WikiDoc]: Reset(), Line(<line>) -> sets Kind (fm-open fm-close fm fence comment heading blank
#   text), FmKey, FmVal, Level, Text (wiki-lookup.sh _WIKI_AWK_DOC)
#   [WikiSearchState]: search's state (lib/wiki-search.ps1); [WikiEntryParse]: entry's parser
#   (lib/wiki-entry.ps1). Every class lives here: PowerShell resolves the types a class names when
#   it parses the file that holds it, before any dot-source in that file has run.
#   Get-WikiLookupTerms <query>      the terms ([string[]], empty when none)
#   Initialize-WikiLookupFold        loads the fold table once; an internal error when it is missing
#   Get-WikiLookupMdFiles <dir> [-Deep]   wiki_lookup_md_files (paths with /, sorted by UTF-8 bytes)
#   Get-WikiLookupKey <path>, Get-WikiLookupArtifacts, Get-WikiLookupReviews, Get-WikiLookupSlash <path>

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
    static [regex]$Control = [regex]::new('[\x01-\x1F\x7F]')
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

    static [string] FoldText([string]$s) {
        if (-not [WikiLookup]::NonAscii.IsMatch($s)) { return $s.ToLowerInvariant() }
        $parts = [WikiLookup]::NonAsciiRun.Split($s)
        $sb = [System.Text.StringBuilder]::new()
        [string]$v = $null
        for ($i = 0; $i -lt $parts.Length; $i++) {
            if (($i % 2) -eq 0) { [void]$sb.Append($parts[$i].ToLowerInvariant()); continue }
            foreach ($ch in $parts[$i].ToCharArray()) {
                if ([WikiLookup]::Fold.TryGetValue([string]$ch, [ref]$v)) { [void]$sb.Append($v) } else { [void]$sb.Append($ch) }
            }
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

    static [string] Clean([string]$s) {
        if (-not [WikiLookup]::Control.IsMatch($s)) { return $s }
        $s = $s.Replace([string][char]9, ' ')
        return [WikiLookup]::Control.Replace($s, '?')
    }

    static [string] Trim([string]$s) { return $s.Trim([WikiLookup]::Blank) }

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

class WikiDoc {
    [int]$N = 0
    [bool]$Fm = $false
    [string]$Fence = ''
    [bool]$Comment = $false
    [string]$Kind = ''
    [string]$FmKey = ''
    [string]$FmVal = ''
    [int]$Level = 0
    [string]$Text = ''
    static [regex]$FmKeyRx = [regex]::new('\A[A-Za-z_][A-Za-z0-9_-]*:')
    static [regex]$FmItemRx = [regex]::new('\A[ \t]*- ')
    static [regex]$HeadRx = [regex]::new('\A#+[ \t]')
    static [regex]$CloseHashRx = [regex]::new('[ \t]+#+\z')

    [void] Reset() { $this.N = 0; $this.Fm = $false; $this.Fence = ''; $this.Comment = $false }

    static [string] Trim3([string]$L) {
        $k = 0
        while (($k -lt 3) -and ($k -lt $L.Length) -and ($L[$k] -eq [char]32)) { $k++ }
        return $L.Substring($k)
    }

    [void] Line([string]$L) {
        $this.N++
        $this.FmKey = ''; $this.FmVal = ''; $this.Level = 0; $this.Text = ''
        if (($this.N -eq 1) -and [string]::Equals($L, '---', [StringComparison]::Ordinal)) { $this.Fm = $true; $this.Kind = 'fm-open'; return }
        if ($this.Fm) {
            if ([string]::Equals($L, '---', [StringComparison]::Ordinal) -or [string]::Equals($L, '...', [StringComparison]::Ordinal)) { $this.Fm = $false; $this.Kind = 'fm-close'; return }
            $this.Kind = 'fm'
            $m = [WikiDoc]::FmKeyRx.Match($L)
            if ($m.Success) { $this.FmKey = $L.Substring(0, $m.Length - 1); $this.FmVal = [WikiLookup]::Trim($L.Substring($m.Length)) }
            else {
                $m = [WikiDoc]::FmItemRx.Match($L)
                if ($m.Success) { $this.FmVal = [WikiLookup]::Trim($L.Substring($m.Length)) }
            }
            return
        }
        if ($this.Fence.Length -gt 0) {
            $this.Kind = 'fence'
            if ([WikiDoc]::Trim3($L).StartsWith($this.Fence, [StringComparison]::Ordinal)) { $this.Fence = '' }
            return
        }
        if ($this.Comment) {
            $this.Kind = 'comment'
            if ($L.IndexOf('-->', [StringComparison]::Ordinal) -ge 0) { $this.Comment = $false }
            return
        }
        $t3 = [WikiDoc]::Trim3($L)
        if ($t3.StartsWith('```', [StringComparison]::Ordinal)) { $this.Fence = '```'; $this.Kind = 'fence'; return }
        if ($t3.StartsWith('~~~', [StringComparison]::Ordinal)) { $this.Fence = '~~~'; $this.Kind = 'fence'; return }
        $c = $L.IndexOf('<!--', [StringComparison]::Ordinal)
        if (($c -ge 0) -and ($L.IndexOf('-->', $c + 4, [StringComparison]::Ordinal) -lt 0)) { $this.Comment = $true; $this.Kind = 'comment'; return }
        $h = [WikiDoc]::HeadRx.Match($L)
        if ($h.Success -and ($h.Length -le 7)) {
            $this.Kind = 'heading'
            $this.Level = $h.Length - 1
            $this.Text = [WikiDoc]::CloseHashRx.Replace([WikiLookup]::Trim($L.Substring($h.Length)), '')
            return
        }
        if ($L.Trim([WikiLookup]::Blank).Length -eq 0) { $this.Kind = 'blank' } else { $this.Kind = 'text' }
    }
}

# search's per-document state (lib/wiki-search.ps1): the best multiplier per term, the first own
# and index line per document, and the index-line link targets.
class WikiSearchState {
    [string[]]$Terms
    [System.Collections.Generic.Dictionary[string, int[]]]$Best
    [System.Collections.Generic.Dictionary[string, string]]$Own
    [System.Collections.Generic.Dictionary[string, string]]$Idx
    [System.Collections.Generic.HashSet[string]]$Docs
    [string]$WikiKey

    WikiSearchState([string[]]$terms, [string]$wikiKey) {
        $this.Terms = $terms
        $this.WikiKey = $wikiKey
        $this.Best = [System.Collections.Generic.Dictionary[string, int[]]]::new([StringComparer]::Ordinal)
        $this.Own = [System.Collections.Generic.Dictionary[string, string]]::new([StringComparer]::Ordinal)
        $this.Idx = [System.Collections.Generic.Dictionary[string, string]]::new([StringComparer]::Ordinal)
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
        $i = $p.LastIndexOf('/')
        if ($i -lt 0) { return '' }
        return $p.Substring(0, $i)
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
            $j = $u.IndexOf(')')
            if ($j -lt 0) { break }
            $t = $u.Substring(0, $j)
            $u = $u.Substring($j + 1)
            if ($t.StartsWith('<', [StringComparison]::Ordinal)) { $t = $t.Substring(1) }
            $c = $t.IndexOfAny([char[]]@([char]32, [char]9))
            if ($c -ge 0) { $t = $t.Substring(0, $c) }
            if ($t.EndsWith('>', [StringComparison]::Ordinal)) { $t = $t.Substring(0, $t.Length - 1) }
            $c = $t.IndexOf('#')
            if ($c -ge 0) { $t = $t.Substring(0, $c) }
            if (($t.Length -eq 0) -or [regex]::IsMatch($t, '\A[A-Za-z][A-Za-z0-9+.-]*:') -or $t.StartsWith('/', [StringComparison]::Ordinal)) { continue }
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
        if ((-not $idx) -and -not $this.Own.ContainsKey($u)) { $this.Own[$u] = $line }
        if ($idx -and -not $this.Idx.ContainsKey($u)) { $this.Idx[$u] = $line }
    }
}

# entry's parser (lib/wiki-entry.ps1), wiki-entry.sh's _WIKI_AWK_ENTRY: the lines are 1-based
# (A[0] unused); per entry j (0-based lists) its first and last line, ID, title, Status, kind
# (h heading, t table row) and a table row's header and separator lines (0 when none).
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
    static [regex]$IdRx = [regex]::new('\A[A-Z][A-Z0-9]*-[0-9][A-Za-z0-9]*(-[A-Za-z0-9]+)*\z')
    static [regex]$LeadRx = [regex]::new('\A[A-Z][A-Z0-9]*-[0-9][A-Za-z0-9]*(-[A-Za-z0-9]+)*')
    static [regex]$MarkupRx = [regex]::new('\*\*|__|`|~~|\[\[|\]\]')
    static [regex]$SepRx = [regex]::new('\A[ \t]*\|?[ \t:|-]*-[ \t:|-]*\z')
    static [regex]$PipeRx = [regex]::new('\A[ \t]*\|')
    static [regex]$BulletRx = [regex]::new('\A[ \t]*([-*+][ \t]+)?')
    static [regex]$Status1Rx = [regex]::new('\A\*\*[Ss]tatus:?\*\*:?')
    static [regex]$Status2Rx = [regex]::new('\A__[Ss]tatus:?__:?')
    static [regex]$Status3Rx = [regex]::new('\A[Ss]tatus:')
    static [regex]$EdgeRx = [regex]::new('\A[*_`]+|[*_`]+\z')
    static [regex]$BlankRx = [regex]::new('\A[ \t]*\z')

    static [bool] IsId([string]$s) { return [WikiEntryParse]::IdRx.IsMatch($s) }
    static [string] LeadId([string]$s) {
        $m = [WikiEntryParse]::LeadRx.Match($s)
        if (-not $m.Success) { return '' }
        if ($m.Length -lt $s.Length) {
            $c = [int]$s[$m.Length]
            if ((($c -ge 65) -and ($c -le 90)) -or (($c -ge 97) -and ($c -le 122)) -or (($c -ge 48) -and ($c -le 57)) -or ($c -eq 95)) { return '' }
        }
        return $m.Value
    }
    static [string] StripSep([string]$s) {
        while ($s.Length -gt 0) {
            $c = [int]$s[0]
            if (($c -eq 32) -or ($c -eq 9) -or ($c -eq 58) -or ($c -eq 45) -or ($c -eq 46) -or ($c -eq 41) -or ($c -eq 0x2014) -or ($c -eq 0x2013) -or ($c -eq 0x00B7)) { $s = $s.Substring(1); continue }
            break
        }
        return $s
    }
    static [string] CellClean([string]$s) { return [WikiLookup]::Trim([WikiEntryParse]::MarkupRx.Replace($s, '')) }
    static [string[]] Cells([string]$s) {
        $s = [WikiLookup]::Trim($s)
        if ($s.StartsWith('|', [StringComparison]::Ordinal)) { $s = $s.Substring(1) }
        if ($s.EndsWith('|', [StringComparison]::Ordinal)) { $s = $s.Substring(0, $s.Length - 1) }
        if ($s.Length -eq 0) { return [string[]]@() }
        return $s.Split([char]124)
    }
    static [bool] IsSep([string]$s) { return ([WikiEntryParse]::SepRx.IsMatch($s) -and ($s.IndexOf([char]124) -ge 0)) }
    static [bool] IsBlank([string]$s) { return [WikiEntryParse]::BlankRx.IsMatch($s) }
    # $null when the line is no Status line
    static [string] StatusOf([string]$s) {
        $s = $s.Substring([WikiEntryParse]::BulletRx.Match($s).Length)
        $m = [WikiEntryParse]::Status1Rx.Match($s)
        if (-not $m.Success) { $m = [WikiEntryParse]::Status2Rx.Match($s) }
        if (-not $m.Success) { $m = [WikiEntryParse]::Status3Rx.Match($s) }
        if (-not $m.Success) { return $null }
        $v = [WikiLookup]::Trim($s.Substring($m.Length))
        return [WikiLookup]::Trim([WikiEntryParse]::EdgeRx.Replace($v, ''))
    }
    static [string] IdNorm([string]$s) {
        $p = $s.ToUpperInvariant().Split([char]45)
        for ($i = 0; $i -lt $p.Length; $i++) {
            if ([regex]::IsMatch($p[$i], '\A[0-9]+\z')) { $p[$i] = $p[$i].TrimStart([char]48); if ($p[$i].Length -eq 0) { $p[$i] = '0' } }
        }
        return [string]::Join('-', $p)
    }

    WikiEntryParse([WikiLines]$r) {
        $this.Off = $r.Off
        $this.N = $r.L.Length
        $this.A = [string[]]::new($this.N + 1)
        $this.A[0] = ''
        for ($i = 0; $i -lt $this.N; $i++) { $this.A[$i + 1] = $r.L[$i] }
        $doc = [WikiDoc]::new()
        $cur = -1; $curlev = 0; $tab = $false; $hdr = 0; $sepl = 0; $scol = 0; $lastPipe = 0; $fmst = ''
        $gotst = [System.Collections.Generic.List[bool]]::new()
        for ($i = 1; $i -le $this.N; $i++) {
            $L = $this.A[$i]
            $doc.Line($L)
            $kind = $doc.Kind
            if ([string]::Equals($kind, 'fm', [StringComparison]::Ordinal)) {
                if ([string]::Equals($doc.FmKey, 'decision_status', [StringComparison]::Ordinal) -and ($fmst.Length -eq 0)) { $fmst = $doc.FmVal }
                continue
            }
            if ([string]::Equals($kind, 'heading', [StringComparison]::Ordinal)) {
                $tab = $false
                $id = [WikiEntryParse]::LeadId($doc.Text)
                if (($cur -ge 0) -and (($id.Length -gt 0) -or ($doc.Level -le $curlev))) { $this.EE[$cur] = $i - 1; $cur = -1 }
                if ($id.Length -gt 0) {
                    $this.ES.Add($i); $this.EE.Add($i); $this.EID.Add($id); $this.ET.Add('h'); $this.EST.Add(''); $this.EH.Add(0); $this.ESP.Add(0)
                    $this.ETI.Add([WikiEntryParse]::StripSep($doc.Text.Substring($id.Length))); $gotst.Add($false)
                    $cur = $this.ES.Count - 1; $curlev = $doc.Level
                }
                continue
            }
            if (-not [string]::Equals($kind, 'text', [StringComparison]::Ordinal)) {
                if (-not ([string]::Equals($kind, 'fence', [StringComparison]::Ordinal) -or [string]::Equals($kind, 'comment', [StringComparison]::Ordinal))) { $tab = $false }
                continue
            }
            if ($cur -ge 0) {
                if (-not $gotst[$cur]) {
                    $v = [WikiEntryParse]::StatusOf($L)
                    if ($null -ne $v) { $this.EST[$cur] = $v; $gotst[$cur] = $true }
                }
                continue
            }
            if (-not [WikiEntryParse]::PipeRx.IsMatch($L)) { $tab = $false; continue }
            if ([WikiEntryParse]::IsSep($L)) {
                if ($tab -and ($i - 1 -eq $lastPipe)) {
                    $hdr = $i - 1; $sepl = $i; $scol = 0
                    $h = [WikiEntryParse]::Cells($this.A[$i - 1])
                    for ($k = 0; $k -lt $h.Length; $k++) {
                        if ([string]::Equals([WikiLookup]::AsciiLower([WikiEntryParse]::CellClean($h[$k])), 'status', [StringComparison]::Ordinal)) { $scol = $k + 1; break }
                    }
                }
                $tab = $true; $lastPipe = $i; continue
            }
            if (-not $tab) { $tab = $true; $hdr = 0; $sepl = 0; $scol = 0 }
            $lastPipe = $i
            $c = [WikiEntryParse]::Cells($L)
            $c1 = ''
            if ($c.Length -ge 1) { $c1 = [WikiEntryParse]::CellClean($c[0]) }
            if (-not [WikiEntryParse]::IsId($c1)) { continue }
            $this.ES.Add($i); $this.EE.Add($i); $this.EID.Add($c1); $this.ET.Add('t'); $this.EH.Add($hdr); $this.ESP.Add($sepl); $gotst.Add($true)
            $t = ''
            if ($c.Length -ge 2) { $t = [WikiEntryParse]::CellClean($c[1]) }
            $this.ETI.Add($t)
            $v = ''
            if (($scol -gt 0) -and ($scol -le $c.Length)) { $v = [WikiEntryParse]::CellClean($c[$scol - 1]) }
            $this.EST.Add([WikiLookup]::Trim([WikiEntryParse]::EdgeRx.Replace($v, '')))
        }
        if ($cur -ge 0) { $this.EE[$cur] = $this.N }
        for ($k = 0; $k -lt $this.ES.Count; $k++) {
            if ([string]::Equals($this.ET[$k], 'h', [StringComparison]::Ordinal)) {
                while (($this.EE[$k] -gt $this.ES[$k]) -and [WikiEntryParse]::IsBlank($this.A[$this.EE[$k]])) { $this.EE[$k]-- }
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
    if (Initialize-WikiWorkTree) {
        $r = Invoke-WikiTopGit @('rev-parse', '--path-format=absolute', '--git-common-dir')
        if ($r.ExitCode -ne 0) { Write-WikiGitErr $r }
        else {
            $common = $r.Out.Split([char]10)[0]
            if ($common.EndsWith('/.git', [StringComparison]::Ordinal)) {
                $main = $common.Substring(0, $common.Length - 5)
                $d = $main + '/' + $script:WikiPrefix + '.sumela/reviews'
                if ([IO.Directory]::Exists($d)) { return $d }
            }
        }
    }
    return (Get-WikiLookupSlash $script:WikiRoot).TrimEnd('/') + '/.sumela/reviews'
}

function Get-WikiLookupMdFiles([string]$Dir, [switch]$Deep) {
    # wiki_lookup_md_files: the *.md regular files in $Dir (-Deep: at any depth); names starting with
    # "." (files or directories) and links left out; paths with /, sorted by UTF-8 bytes.
    $out = New-Object System.Collections.Generic.List[string]
    $d0 = Get-WikiLookupSlash $Dir
    if (-not [IO.Directory]::Exists($d0)) { return ,($out.ToArray()) }
    $todo = New-Object System.Collections.Generic.Stack[string]
    $todo.Push($d0.TrimEnd('/'))
    $link = [int][IO.FileAttributes]::ReparsePoint
    while ($todo.Count -gt 0) {
        $d = $todo.Pop()
        try { $items = (New-Object IO.DirectoryInfo $d).GetFileSystemInfos() } catch { continue }
        foreach ($it in $items) {
            if ($it.Name.StartsWith('.', [StringComparison]::Ordinal)) { continue }
            if (([int]$it.Attributes -band $link) -ne 0) { continue }
            $p = $d + '/' + $it.Name
            if ($it -is [IO.DirectoryInfo]) { if ($Deep) { $todo.Push($p) }; continue }
            if ($it.Name.EndsWith('.md', [StringComparison]::Ordinal)) { $out.Add($p) }
        }
    }
    $arr = $out.ToArray()
    $keys = [string[]]::new($arr.Length)
    for ($i = 0; $i -lt $arr.Length; $i++) { $keys[$i] = [WikiLookup]::ByteKey($arr[$i]) }
    [Array]::Sort([Array]$keys, [Array]$arr, [Collections.IComparer][StringComparer]::Ordinal)
    return ,$arr
}
