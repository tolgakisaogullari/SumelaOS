# lib/wiki-task.ps1 - sumela-wiki.ps1 task (R1-19), twin of lib/wiki-task.sh, which documents the
# record format, the read view, "which record", every command, the outputs and the exit codes.
# Dot-sourced by the dispatcher.
#   - show and list are full twins: the same stdout, stderr and exit code, byte for byte (paths as
#     git spells them; invalid UTF-8 read with .NET's replacement, which the bash twin's u8fix
#     follows; Get-WtViewCore mirrors _WT_AWK_VIEW, Get-WtScan and Get-WtRep _WT_AWK_ENT, line
#     for line; Get-WtCpCopies _wt_cp_framed; Resolve-WtRecord _wt_resolve).
#   - Every other command, list --legacy-pending, and any malformed show or list invocation (a
#     usage error) runs sumela-wiki.sh through Git Bash (Invoke-WikiBash; never bash from PATH on
#     Windows) [RU-I9]: the writes, their locks and their messages exist once, in bash. So do
#     R1-19b's merge, verify-merge, compact and import-legacy (lib/wiki-task-merge.sh and
#     lib/wiki-task-legacy.sh), read-only verify-merge and the import's proposal included: one
#     implementation of the merge and its postcheck.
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
$script:WtNow = [DateTime]::UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", [Globalization.CultureInfo]::InvariantCulture)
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

# --- Text safety (_WT_AWK_SAN) [R1-19 review 3][R1-19 review 4] ------------------------------------
# ConvertTo-WtSan: the bash twin's san(), byte for byte: controls (a tab included), C1, U+2028,
# U+2029, the bidi controls and the invisible format characters as "?" (a run of two or more
# variation selectors U+FE00-U+FE0F: each; since R1-19b, the rest of Unicode's Default_Ignorable set
# too), then the secret shapes as "[redacted]" (lib/wiki-task.sh documents them). Letters match as
# ASCII only (no culture folds them); lengths are UTF-8 bytes.
$script:WtSanRe = New-Object Regex '[\u0000-\u001F\u007F-\u009F\u034F\u061C\u115F\u1160\u17B4\u17B5\u180B-\u180F\u200B\u200E\u200F\u2028-\u202E\u2060-\u206F\u3164\uFEFF\uFFA0\uFFF0-\uFFFB]|\uD82F[\uDCA0-\uDCA3]|\uD834[\uDD73-\uDD7A]|[\uDB40-\uDB43][\uDC00-\uDFFF]'
$script:WtVsRunRe = New-Object Regex '[\uFE00-\uFE0F]{2,}'
$script:WtSanGate = New-Object Regex '-----begin|://|akia|asia|bearer|eyj|gh[opsu]_|github_pat_|sk-ant-|sk-proj-|xox|glpat-|pass|pwd|token|secret|api', ([Text.RegularExpressions.RegexOptions]::IgnoreCase -bor [Text.RegularExpressions.RegexOptions]::CultureInvariant)
$script:WtUrlRe = New-Object Regex '[A-Za-z]+://[^/:]+:[^@/]+@'
$script:WtKvRe = New-Object Regex '(password|passwd|pwd|token|secret|api[_-]?key)[ \t]*[:=]'
$script:WtKey16Re = New-Object Regex '\A[0-9A-Z]{16}\z'
function ConvertTo-WtLowerAscii([string]$S) {
    $a = $S.ToCharArray()
    for ($i = 0; $i -lt $a.Length; $i++) { $c = [int]$a[$i]; if (($c -ge 65) -and ($c -le 90)) { $a[$i] = [char]($c + 32) } }
    return (New-Object string (, $a))
}
function Test-WtAlnum([char]$C) { $c = [int]$C; return ((($c -ge 48) -and ($c -le 57)) -or (($c -ge 65) -and ($c -le 90)) -or (($c -ge 97) -and ($c -le 122))) }
function Test-WtTokChar([char]$C) { return ((Test-WtAlnum $C) -or ('._~+/=-'.IndexOf($C) -ge 0)) }
function Test-WtJwtChar([char]$C) { return ((Test-WtAlnum $C) -or ($C -eq '_') -or ($C -eq '-')) }
function Get-WtRedPem([string]$S) {
    $p = (ConvertTo-WtLowerAscii $S).IndexOf('-----begin', [StringComparison]::Ordinal)
    if ($p -ge 0) { return ($S.Substring(0, $p) + '[redacted]') }
    return $S
}
function Get-WtRedUrl([string]$S) {
    $o = New-Object System.Text.StringBuilder
    $from = 0
    while ($true) {
        $m = $script:WtUrlRe.Match($S, $from)
        if (-not $m.Success) { break }
        $q = $m.Value.IndexOf('://', [StringComparison]::Ordinal)
        [void]$o.Append($S.Substring($from, $m.Index - $from)).Append($m.Value.Substring(0, $q + 3)).Append('[redacted]@')
        $from = $m.Index + $m.Length
    }
    return ($o.ToString() + $S.Substring($from))
}
function Get-WtRedAkia([string]$S) {
    $o = New-Object System.Text.StringBuilder
    $from = 0; $n = $S.Length; $i = 0
    while ($i -le $n - 20) {
        $t = $S.Substring($i, 4)
        if ((($t -ceq 'AKIA') -or ($t -ceq 'ASIA')) -and (($i -eq 0) -or -not (Test-WtAlnum $S[$i - 1])) -and $script:WtKey16Re.IsMatch($S.Substring($i + 4, 16)) -and (($i + 20 -ge $n) -or -not (Test-WtAlnum $S[$i + 20]))) {
            [void]$o.Append($S.Substring($from, $i - $from)).Append('[redacted]'); $from = $i + 20; $i += 20; continue
        }
        $i++
    }
    return ($o.ToString() + $S.Substring($from))
}
function Get-WtRedBearer([string]$S) {
    $l = ConvertTo-WtLowerAscii $S
    $o = New-Object System.Text.StringBuilder
    $from = 0; $n = $S.Length
    while ($true) {
        $p = $l.IndexOf('bearer', $from, [StringComparison]::Ordinal)
        if ($p -lt 0) { break }
        $i = $p + 6
        if ((($p -eq 0) -or -not (Test-WtAlnum $S[$p - 1])) -and ($i -lt $n) -and ($S[$i] -eq ' ')) {
            $j = $i; while (($j -lt $n) -and ($S[$j] -eq ' ')) { $j++ }
            $k = $j; while (($k -lt $n) -and (Test-WtTokChar $S[$k])) { $k++ }
            if (($k - $j -ge 8) -and (($k - $j -ge 20) -or ($S.Substring($j, $k - $j) -cmatch '[0-9]'))) { [void]$o.Append($S.Substring($from, $j - $from)).Append('[redacted]'); $from = $k; continue }
        }
        [void]$o.Append($S.Substring($from, $i - $from)); $from = $i
    }
    return ($o.ToString() + $S.Substring($from))
}
function Get-WtRedJwt([string]$S) {
    $o = New-Object System.Text.StringBuilder
    $from = 0; $n = $S.Length
    while ($true) {
        $p = $S.IndexOf('eyJ', $from, [StringComparison]::Ordinal)
        if ($p -lt 0) { break }
        if (($p -eq 0) -or -not (Test-WtJwtChar $S[$p - 1])) {
            $i = $p; while (($i -lt $n) -and (Test-WtJwtChar $S[$i])) { $i++ }
            if (($i -lt $n) -and ($S[$i] -eq '.')) {
                $j = $i + 1; while (($j -lt $n) -and (Test-WtJwtChar $S[$j])) { $j++ }
                if (($j -gt $i + 1) -and ($j -lt $n) -and ($S[$j] -eq '.')) {
                    $k = $j + 1; while (($k -lt $n) -and (Test-WtJwtChar $S[$k])) { $k++ }
                    if ($k -gt $j + 1) { [void]$o.Append($S.Substring($from, $p - $from)).Append('[redacted]'); $from = $k; continue }
                }
            }
        }
        [void]$o.Append($S.Substring($from, $p + 3 - $from)); $from = $p + 3
    }
    return ($o.ToString() + $S.Substring($from))
}
$script:WtTokRe = New-Object Regex '(gh[opsu]_|github_pat_|sk-ant-|sk-proj-|xox[a-z]-|glpat-)([A-Za-z0-9_-]+)'
function Get-WtRedTok([string]$S) {
    # red_tok(): an access token by its host's prefix [R1-21 review: B13]
    $o = New-Object System.Text.StringBuilder; $from = 0
    while ($true) {
        $m = $script:WtTokRe.Match($S, $from)
        if (-not $m.Success) { break }
        $min = 16; if ($m.Value.StartsWith('xox', $script:WikiOrd)) { $min = 10 }
        if ((($m.Index -eq 0) -or -not (Test-WtAlnum $S[$m.Index - 1])) -and ($m.Groups[2].Length -ge $min) -and ($m.Groups[2].Value -cmatch '[0-9]')) { [void]$o.Append($S.Substring($from, $m.Index - $from)).Append('[redacted]'); $from = $m.Index + $m.Length }
        else { $e = $m.Groups[2].Index; [void]$o.Append($S.Substring($from, $e - $from)); $from = $e }
    }
    return ($o.ToString() + $S.Substring($from))
}
function Get-WtRedKv([string]$S) {
    $o = New-Object System.Text.StringBuilder
    $from = 0; $n = $S.Length
    while ($true) {
        $m = $script:WtKvRe.Match((ConvertTo-WtLowerAscii $S.Substring($from)))
        if (-not $m.Success) { break }
        $i = $from + $m.Index + $m.Length
        $sp = ($i -lt $n) -and (($S[$i] -eq ' ') -or ($S[$i] -eq [char]9))
        $j = $i; while (($j -lt $n) -and (($S[$j] -eq ' ') -or ($S[$j] -eq [char]9))) { $j++ }
        $k = $j; while (($k -lt $n) -and ($S[$k] -ne ' ') -and ($S[$k] -ne [char]9)) { $k++ }
        $v = $S.Substring($j, $k - $j)
        if (($v.Length -gt 0) -and -not ($v -cmatch '\A[0-9]+[,.;:)]*\z') -and -not $v.StartsWith('/', $script:WikiOrd) -and -not $v.StartsWith('[redacted]', $script:WikiOrd) -and (($v -cmatch '[0-9]') -or ((-not $sp) -and ($script:WikiUtf8.GetByteCount($v) -ge 6)))) {
            [void]$o.Append($S.Substring($from, $j - $from)).Append('[redacted]'); $from = $k
        } else { [void]$o.Append($S.Substring($from, $i - $from)); $from = $i }
    }
    return ($o.ToString() + $S.Substring($from))
}
function ConvertTo-WtSan([string]$S) {
    if ($null -eq $S) { return '' }
    $S = $script:WtSanRe.Replace($S, '?')
    if ($script:WtVsRunRe.IsMatch($S)) { $S = $script:WtVsRunRe.Replace($S, [Text.RegularExpressions.MatchEvaluator]{ param($m) New-Object string ([char]'?', $m.Length) }) }
    if (-not $script:WtSanGate.IsMatch($S)) { return $S }
    return (Get-WtRedKv (Get-WtRedTok (Get-WtRedJwt (Get-WtRedBearer (Get-WtRedAkia (Get-WtRedUrl (Get-WtRedPem $S)))))))
}

$script:WtUsersRe = New-Object Regex ('\A- (~~)?[RDQN][0-9]+ ' + [char]0x00B7 + ' [^ ]+ ' + [char]0x00B7 + ' user ' + [char]0x00B7 + ' ')
function Get-WtMark([string]$S) {
    # mark(): a rule in force as every view prints it, with the marker when its <by> is not exactly
    # user [R1-21 review: B9]
    if ($script:WtUsersRe.IsMatch($S)) { return $S }
    return ($S + ' [unconfirmed: binds only once the user agrees; then task confirm ' + (Get-WtIdOf $S) + ']')
}
$script:WtPasteRe = New-Object Regex '\A[A-Za-z0-9_./:@%+=,-]+\z'
function Get-WtPasteQ([string]$S) {
    # pasteq(): a name as one word of a command the reader may paste, '' when no command may name it
    # [R1-21 review: B5]. ConvertTo-WtSan changes what textbad() refuses, and nothing else.
    if (($S.Length -eq 0) -or $S.StartsWith('-', $script:WikiOrd) -or ($S.IndexOf([char]39) -ge 0) -or ((ConvertTo-WtSan $S) -cne $S) -or ($S.IndexOf([char]0xFFFD) -ge 0)) { return '' }
    if ($script:WtPasteRe.IsMatch($S)) { return $S }
    return "'" + $S + "'"
}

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
            $i = $s.IndexOf([char]':')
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
    # Rank: updated capped at now, what every ranking of copies uses [R1-19 review 4]
    $rank = $up
    if (($rank.Length -gt 0) -and ([string]::CompareOrdinal($rank, $script:WtNow) -gt 0)) { $rank = $script:WtNow }
    return [pscustomobject]@{ Key = (Get-WtDash $key); Status = (Get-WtDash $stv); Owner = (Get-WtDash $own); Branches = (Get-WtDash $br); Updated = (Get-WtDash $up); HasB = $hasb; NB = $nb; Title = $ti; Fut = (Get-WtDash $fut); Rank = (Get-WtDash $rank) }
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

# --- Entries and the read view (_WT_AWK_ENT, _WT_AWK_VIEW) ---------------------------------------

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
$script:WtStubRe = New-Object Regex '\A- ~~[RDQN][0-9]+~~'
$script:WtRenRe = New-Object Regex ' \(renumbered from [RDQN][0-9]+ on [0-9-]+\)\z'
$script:WtAgentRe = New-Object Regex ('\A- [RDQN][0-9]+ ' + $script:WtDot + ' [^ ]+ ' + $script:WtDot + ' agent ' + $script:WtDot + ' ')
$script:WtAgentStRe = New-Object Regex ('\A- ~~[RDQN][0-9]+ ' + $script:WtDot + ' [^ ]+ ' + $script:WtDot + ' agent ' + $script:WtDot + ' ')
$script:WtScanCache = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal)

function Get-WtHRank([string]$H) {
    if ($H.Length -eq 0) { return 0 }
    if ($H -ceq 'task') { return 1 }
    if ($H -ceq 'session') { return 2 }
    if ($H.StartsWith('IMP-', $script:WikiOrd)) { return 3 }
    if ($H -ceq 'wiki candidate (deferred)') { return 4 }
    if ($H -ceq 'AD candidate (deferred)') { return 5 }
    if ($H.StartsWith('AD declined ', $script:WikiOrd)) { return 6 }
    return 7
}
function Get-WtEnt([string]$S, [string]$L) {
    # parse(): an entry line's ID, strike, stub, <by>, home, text, identity and strike verb
    $e = @{ Id = (Get-WtIdOf $S); St = $S.StartsWith('- ~~', $script:WikiOrd); Stub = $script:WtStubRe.IsMatch($S); By = ''; Home = ''; Txt = ''; Ident = ''; Verb = '' }
    if ($e.Stub) { return $e }
    if ($e.St) {
        $p = $S.LastIndexOf($script:WtTil, [StringComparison]::Ordinal)
        if ($p -ge 0) {
            if ($p -ge 4) { $inner = $S.Substring(4, $p - 4) } else { $inner = '' }
            $v = $S.Substring($p + $script:WtTil.Length)
            $m = [regex]::Match($v, '\Asuperseded by D[0-9]+')
            if ($m.Success) { $e.Verb = $m.Value }
            else { $m = [regex]::Match($v, '\A(lifted|resolved|pruned)'); if ($m.Success) { $e.Verb = $m.Value } }
        } else { $inner = $S.Substring(4) }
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
    $e.Txt = $rest; $e.Ident = $d + [char]2 + $rest
    return $e
}
function New-WtCluster { return @{ Ci = ''; Ct = ''; FL = ''; SL = ''; SlStub = $false; St = $false; Vb = ''; By = ''; Hr = 0; Hm = '' } }
function Get-WtScan([string[]]$Lines) {
    # scan() and add(): per ID, one cluster per identity (a stub joins the first); a text read
    # once more is scanned once
    $ck = [string]::Join([string][char]10, $Lines)
    $v = $null
    if ($script:WtScanCache.TryGetValue($ck, [ref]$v)) { return $v }
    $sc = @{ Ids = (New-Object System.Collections.Generic.List[string])
             Cl = (New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal))
             Cnt = (New-Object 'System.Collections.Generic.Dictionary[string,int]' ([StringComparer]::Ordinal))
             Lt = (New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal)) }
    $lt = ''
    foreach ($s in $Lines) {
        if ($s.StartsWith('## ', $script:WikiOrd)) { $lt = Get-WtLetter $s; continue }
        if (-not (Test-WtEntry $s $lt)) { continue }
        $e = Get-WtEnt $s $lt
        $id = $e.Id
        if (-not $sc.Cl.ContainsKey($id)) { $sc.Cl[$id] = New-Object System.Collections.Generic.List[object]; $sc.Ids.Add($id); $sc.Lt[$id] = $lt; $sc.Cnt[$id] = 0 }
        $sc.Cnt[$id] = $sc.Cnt[$id] + 1
        $cl = $sc.Cl[$id]
        $f = $null
        if ($e.Stub) {
            if ($cl.Count -eq 0) { $f = New-WtCluster; $cl.Add($f) } else { $f = $cl[0] }
        } else {
            foreach ($x in $cl) { if (($x.Ci -ceq $e.Ident) -or ($x.Ci.Length -eq 0)) { $f = $x; break } }
            if ($null -eq $f) { $f = New-WtCluster; $cl.Add($f) }
            if ($f.Ci.Length -eq 0) { $f.Ci = $e.Ident; $f.Ct = $e.Txt }
        }
        if ($f.FL.Length -eq 0) { $f.FL = $s }
        if ($e.St) {
            $f.St = $true
            if (($f.SL.Length -eq 0) -or ($f.SlStub -and -not $e.Stub)) { $f.SL = $s; $f.SlStub = $e.Stub }
            if (($f.Vb.Length -eq 0) -and ($e.Verb.Length -gt 0)) { $f.Vb = $e.Verb }
        }
        if ($e.By -ceq 'user') { $f.By = 'user' } elseif (($e.By -ceq 'agent') -and ($f.By.Length -eq 0)) { $f.By = 'agent' }
        $hr = Get-WtHRank $e.Home
        if ($hr -gt $f.Hr) { $f.Hr = $hr; $f.Hm = $e.Home }
    }
    $script:WtScanCache[$ck] = $sc
    return $sc
}
function Set-WtBy([string]$S, [bool]$St) {
    if ($St) { $m = $script:WtAgentStRe.Match($S) } else { $m = $script:WtAgentRe.Match($S) }
    if (-not $m.Success) { return $S }
    $tail = 'agent ' + $script:WtDot + ' '
    return ($m.Value.Substring(0, $m.Value.Length - $tail.Length) + 'user ' + $script:WtDot + ' ' + $S.Substring($m.Length))
}
function Set-WtHome([string]$S, [bool]$St, [string]$H) {
    if ($St) {
        $p = $S.LastIndexOf($script:WtTil, [StringComparison]::Ordinal)
        if ($p -lt 0) { return $S }
        $a = $S.Substring(0, $p); $t = $S.Substring($p)
    } else { $a = $S; $t = '' }
    # a renumbering suffix (task merge, R1-19b) stays last
    $r = ''; $m = $script:WtRenRe.Match($a)
    if ($m.Success) { $r = $m.Value; $a = $a.Substring(0, $m.Index) }
    $q = $a.LastIndexOf($script:WtArw, [StringComparison]::Ordinal)
    if (($q -ge 0) -and $script:WtHomeRe.IsMatch($a.Substring($q + 3))) { $a = $a.Substring(0, $q) }
    return ($a + $script:WtArw + $H + $r + $t)
}
function Get-WtRep($K, [string]$L) {
    # rep(): the cluster's one line: struck when any line is, the user's <by>, the most promoted home
    if ($K.St) { $s = $K.SL } else { $s = $K.FL }
    if ($script:WtStubRe.IsMatch($s)) { return $s }
    if ($K.By -ceq 'user') { $s = Set-WtBy $s $K.St }
    if (($L -ceq 'D') -and ($K.Hr -gt 0)) {
        $e = Get-WtEnt $s $L
        if ($K.Hr -gt (Get-WtHRank $e.Home)) { $s = Set-WtHome $s $K.St $K.Hm }
    }
    return $s
}
function Get-WtLabel([string]$Kind, [string]$Where, [string]$Rel) {
    $w = $Where
    if ($Kind -ceq 'worktree') {
        if (($Rel.Length -gt 0) -and ($w.Length -gt $Rel.Length + 1) -and $w.EndsWith('/' + $Rel, $script:WikiOrd)) { $w = $w.Substring(0, $w.Length - $Rel.Length - 1) }
        return ('worktree ' + $w)
    }
    if ($w.StartsWith('refs/heads/', $script:WikiOrd)) { return $w.Substring(11) }
    if ($w.StartsWith('refs/remotes/', $script:WikiOrd)) { return $w.Substring(13) }
    return $w
}
function Get-WtQuote([string]$S) { return ('"' + $script:WikiUtf8.GetString((Get-WikiUtf8Cut ($script:WikiUtf8.GetBytes((ConvertTo-WtSan $S))) 80)) + '"') }
function Get-WtCreated([string[]]$Lines) {
    $fm = $false
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    for ($i = 0; $i -lt $Lines.Length; $i++) {
        $s = $Lines[$i]
        if (($i -eq 0) -and ($s -ceq '---')) { $fm = $true; continue }
        if ((-not $fm) -or ($s -ceq '---')) { break }
        $j = $s.IndexOf([char]':')
        if ($j -ge 0) { $k = $s.Substring(0, $j) } else { $k = $s }
        if (-not $seen.Add($k)) { continue }
        if ($k -ceq 'created') {
            if ($j -ge 0) { $v = $s.Substring($j + 1).TrimStart(' ', [char]9) } else { $v = '' }
            return $v.TrimEnd(' ', [char]9)
        }
    }
    return ''
}

function Get-WtSig($Sc) {
    # sig(): a copy's entries, one line each, sorted: two copies agree when equal
    $a = New-Object System.Collections.Generic.List[string]
    foreach ($id in $Sc.Ids) { foreach ($k in $Sc.Cl[$id]) { $a.Add((Get-WtRep $k $Sc.Lt[$id])) } }
    $arr = $a.ToArray()
    [Array]::Sort($arr, [StringComparer]::Ordinal)
    return [string]::Join([string][char]10, $arr)
}

function Get-WtViewCore($Cs, [string]$Key, [string]$Rel, [bool]$Local, [bool]$CopiesMode, [int]$Tier) {
    # _WT_AWK_VIEW. $Cs: Kind, Where, Upd, Lines; the skeleton first. Returns Lines (the skeleton,
    # read per D-b), Notes (code, text, through ConvertTo-WtSan), Copies (the show --copies listing),
    # Source (the skeleton's where), DiffN, DiffAt (each copy with a difference) and Labels.
    $notes = New-Object System.Collections.Generic.List[object]
    $out = New-Object System.Collections.Generic.List[string]
    $nc = @($Cs).Count
    $res = @{ Lines = [string[]]@(); Notes = $notes; Copies = ''; Source = ''; DiffN = 0; Differs = $false; DiffAt = (New-Object System.Collections.Generic.List[string]); Labels = (New-Object System.Collections.Generic.List[string]) }
    if ($nc -eq 0) { return $res }
    $Dt = $script:WtDot
    $tt = @('', 'a live worktree', 'a base', 'a branch in this branch''s history', 'an unmerged branch outside this branch''s line')
    $lab = New-Object string[] $nc
    for ($c = 0; $c -lt $nc; $c++) { $lab[$c] = Get-WtLabel ([string]$Cs[$c].Kind) ([string]$Cs[$c].Where) $Rel }
    if ($Local) { $which = 'this checkout''s copy' } else { $which = 'the copy shown' }
    if ($Tier -eq 5) { $notes.Add(@('task-source', (ConvertTo-WtSan ('record ' + $Key + ': reading the copy on ' + $lab[0] + ' (chosen with --copy)')))) }
    elseif (-not $Local) { $notes.Add(@('task-source', (ConvertTo-WtSan ('record ' + $Key + ': this checkout has no copy; reading the copy on ' + $lab[0] + ' (' + $tt[$Tier] + ')')))) }
    $cr = New-Object string[] $nc
    $same = New-Object bool[] $nc
    $sc = New-Object object[] $nc
    for ($c = 0; $c -lt $nc; $c++) {
        $cr[$c] = Get-WtCreated $Cs[$c].Lines
        $same[$c] = (($c -eq 0) -or ($cr[$c] -ceq $cr[0]))
        if ($same[$c]) { $sc[$c] = Get-WtScan $Cs[$c].Lines }
    }
    $sk = $sc[0]
    # the skeleton, one line per entry (D-b)
    $done = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    $lt = ''
    foreach ($s in $Cs[0].Lines) {
        if ($s.StartsWith('## ', $script:WikiOrd)) { $lt = Get-WtLetter $s; $out.Add($s); continue }
        if (Test-WtEntry $s $lt) {
            $id = Get-WtIdOf $s
            if (-not $done.Add($id)) { continue }
            foreach ($k in $sk.Cl[$id]) { $out.Add((Get-WtRep $k $lt)) }
            continue
        }
        $out.Add($s)
    }
    $res.Lines = $out.ToArray()
    # an ID twice in the skeleton
    $pl = New-Object System.Collections.Generic.List[string]; $pc = New-Object System.Collections.Generic.List[string]; $dl = New-Object System.Collections.Generic.List[string]
    foreach ($id in $sk.Ids) {
        if ($sk.Cnt[$id] -lt 2) { continue }
        if ($sk.Cl[$id].Count -gt 1) { $dl.Add($id); continue }
        $k = $sk.Cl[$id][0]
        $pl.Add($id)
        $t = $id + ': '
        if ($k.St) { $t += 'struck' } else { $t += 'in force' }
        if ($k.By.Length -gt 0) { $t += ', by ' + $k.By }
        if ($k.Hm.Length -gt 0) { $t += ', home ' + $k.Hm }
        $pc.Add($t)
    }
    if ($pl.Count -gt 0) { $notes.Add(@('task-dup', (ConvertTo-WtSan ('record ' + $Key + ': ' + [string]::Join(', ', $pl.ToArray()) + ' appear more than once in ' + $which + ' (a merge kept both sides); each reads as one entry (' + [string]::Join('; ', $pc.ToArray()) + '). Run: task merge --repair ' + $Key)))) }
    if ($dl.Count -gt 0) { $notes.Add(@('task-dup', (ConvertTo-WtSan ('record ' + $Key + ': ' + [string]::Join(', ', $dl.ToArray()) + ': different entries share one ID in ' + $which + '; each is shown. Run: task merge --repair ' + $Key)))) }
    # copies of another task
    $no = 0; $ol = ''
    for ($c = 1; $c -lt $nc; $c++) { if (-not $same[$c]) { $no++; if ($no -le 2) { if ($ol) { $ol += ', ' }; $ol += $lab[$c] } } }
    if ($no -gt 0) {
        $t = 'record ' + $Key + ': another task has this key (its created differs) on ' + $ol
        if ($no -gt 2) { $t += ' and ' + ($no - 2) + ' more' }
        $notes.Add(@('task-other', (ConvertTo-WtSan ($t + '; it is not compared (task merge keeps both)'))))
    }
    # what the other copies of this task hold that the skeleton does not: information, never applied
    $gi = New-Object 'System.Collections.Generic.Dictionary[string,int]' ([StringComparer]::Ordinal)
    $gt = New-Object System.Collections.Generic.List[string]; $gl = New-Object System.Collections.Generic.List[string]; $gn = New-Object System.Collections.Generic.List[int]
    $gs = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    $citem = New-Object object[] $nc
    $nl = -not $Local
    for ($c = 1; $c -lt $nc; $c++) {
        $citem[$c] = New-Object System.Collections.Generic.List[string]
        if (-not $same[$c]) { continue }
        $cs2 = $sc[$c]
        $cset = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
        $items = New-Object System.Collections.Generic.List[string]
        foreach ($id in $cs2.Ids) {
            $l = $cs2.Lt[$id]
            foreach ($k in $cs2.Cl[$id]) {
                $struck = $null
                if ($k.St) {
                    if ($k.Vb.StartsWith('superseded by ', $script:WikiOrd)) { $struck = $id + ' superseded there by ' + $k.Vb.Substring(14) }
                    elseif ($k.Vb.Length -gt 0) { $struck = $id + ' ' + $k.Vb + ' there' }
                    else { $struck = $id + ' struck there' }
                }
                if (-not $sk.Cl.ContainsKey($id)) {
                    if ($k.St) { $items.Add($struck); continue }
                    if ($l -ceq 'Q') { $t = $id + ' open only there' } elseif ($l -ceq 'N') { $t = $id + ' only there' } else { $t = $id + ' in force only there' }
                    if (($l -ceq 'R') -and ($k.By -cne 'user')) { $t += ' (unconfirmed)' }
                    $items.Add($t + ': ' + (Get-WtQuote $k.Ct))
                    continue
                }
                $h = $null
                foreach ($x in $sk.Cl[$id]) { if (($k.Ci.Length -eq 0) -or ($x.Ci.Length -eq 0) -or ($x.Ci -ceq $k.Ci)) { $h = $x; break } }
                if ($null -eq $h) { $items.Add($id + ' means something else there: ' + (Get-WtQuote $k.Ct)); continue }
                if ($h.St -and $k.St) { continue }
                if ($h.St) { if ($nl) { $items.Add($id + ' still in force there') }; continue }
                if ($k.St) { $items.Add($struck); continue }
                if (($k.By -ceq 'user') -and ($h.By -ceq 'agent')) { $items.Add($id + ' confirmed there') }
                if ($nl -and ($h.By -ceq 'user') -and ($k.By -ceq 'agent')) { $items.Add($id + ' unconfirmed there') }
                if (($l -ceq 'D') -and ($k.Hr -gt $h.Hr)) { $items.Add($id + ' homed there as ' + $k.Hm) }
                if ($nl -and ($l -ceq 'D') -and ($h.Hr -gt $k.Hr)) { if ($k.Hm.Length -gt 0) { $items.Add($id + ' homed there as ' + $k.Hm) } else { $items.Add($id + ' has no home there') } }
            }
        }
        # what the skeleton holds that this copy does not hold at all [R1-19 review 4]
        # (only when the skeleton is not this checkout's copy [R1-19 review 5])
        if ($nl) {
            foreach ($id in $sk.Ids) {
                if ($cs2.Cl.ContainsKey($id)) { continue }
                foreach ($h in $sk.Cl[$id]) {
                    if (-not $h.St) { $items.Add($id + ' only in the copy shown') }
                    else { $items.Add($id + ' only in the copy shown, struck') }
                }
            }
        }
        foreach ($t in $items) {
            if ($cset.Add($t)) { $citem[$c].Add($t) }
            if (-not $gi.ContainsKey($t)) { $gi[$t] = $gt.Count; $gt.Add($t); $gl.Add($lab[$c]); $gn.Add(1); [void]$gs.Add([string]($gt.Count - 1) + [char]28 + $lab[$c]); continue }
            $j = $gi[$t]
            if ($gs.Add([string]$j + [char]28 + $lab[$c])) { $gn[$j] = $gn[$j] + 1; if ($gn[$j] -le 2) { $gl[$j] = $gl[$j] + ', ' + $lab[$c] } }
        }
    }
    # what the reader is told on stdout
    $res.Source = ConvertTo-WtSan $lab[0]
    $s1 = Get-WtSig $sk
    for ($c = 1; $c -lt $nc; $c++) { if ((-not $same[$c]) -or -not ((Get-WtSig $sc[$c]) -ceq $s1)) { $res.Differs = $true; break } }
    $res.DiffN = $gt.Count
    for ($c = 1; $c -lt $nc; $c++) { if ($citem[$c].Count -gt 0) { $res.DiffAt.Add((ConvertTo-WtSan $lab[$c])) } }
    for ($c = 0; $c -lt $nc; $c++) { $res.Labels.Add((ConvertTo-WtSan $lab[$c])) }
    if (-not $CopiesMode) {
        for ($g = 0; ($g -lt $gt.Count) -and ($g -lt 10); $g++) {
            $l = $gl[$g]
            if ($gn[$g] -gt 2) { $l += ' and ' + ($gn[$g] - 2) + ' more' }
            $notes.Add(@('task-copy', (ConvertTo-WtSan ('record ' + $Key + ': on ' + $l + ': ' + $gt[$g]))))
        }
        if ($gt.Count -gt 10) { $notes.Add(@('task-copy', ('record ' + $Key + ': +' + ($gt.Count - 10) + ' more ' + $script:WtDash + ' task show --task ' + $Key + ' --copies'))) }
        return $res
    }
    $sb = New-Object System.Text.StringBuilder
    $LF = [string][char]10
    [void]$sb.Append('copies of ' + $Key + ' (the one shown binds; the others are information, never applied):' + $LF)
    for ($c = 0; $c -lt $nc; $c++) {
        if (-not $same[$c]) {
            $x = $cr[$c]; if ($x.Length -eq 0) { $x = '-' }
            [void]$sb.Append((ConvertTo-WtSan ($lab[$c] + ' ' + $Dt + ' another task (created ' + $x + ')')) + $LF)
            continue
        }
        $f1 = @{ R = 0; D = 0; Q = 0; N = 0 }; $s1 = @{ R = 0; D = 0; Q = 0; N = 0 }
        foreach ($id in $sc[$c].Ids) {
            $l = $sc[$c].Lt[$id]
            foreach ($k in $sc[$c].Cl[$id]) { if ($k.St) { $s1[$l] = $s1[$l] + 1 } else { $f1[$l] = $f1[$l] + 1 } }
        }
        $t = $lab[$c] + ' ' + $Dt + ' updated ' + $Cs[$c].Upd + ' ' + $Dt + ' rules ' + $f1['R'] + ' in force, ' + $s1['R'] + ' lifted ' + $Dt + ' decisions ' + $f1['D'] + ' in force, ' + $s1['D'] + ' superseded ' + $Dt + ' questions ' + $f1['Q'] + ' open, ' + $s1['Q'] + ' resolved ' + $Dt + ' notes ' + $f1['N'] + ' open, ' + $s1['N'] + ' pruned'
        if ($c -eq 0) { if ($Local) { $t += ' ' + $Dt + ' this checkout''s copy, shown' } elseif ($Tier -eq 5) { $t += ' ' + $Dt + ' chosen with --copy, shown' } else { $t += ' ' + $Dt + ' ' + $tt[$Tier] + ', shown' } }
        [void]$sb.Append((ConvertTo-WtSan $t) + $LF)
        if ($c -gt 0) { foreach ($x in $citem[$c]) { [void]$sb.Append('  ' + (ConvertTo-WtSan $x) + $LF) } }
    }
    $res.Copies = $sb.ToString()
    return $res
}

# --- The copies of R-2's scope (_wt_cp_framed, _wt_view) ------------------------------------------

function Test-WtBranchName([string]$B) {
    return (($B -cmatch '\A[A-Za-z0-9._/@+-]+\z') -and -not $B.StartsWith('-', $script:WikiOrd) -and ($B.IndexOf('..', [StringComparison]::Ordinal) -lt 0))
}
function Get-WtCpCopies([string]$Key, $Have, $MineLines) {
    # _wt_cp_framed: the copies on the refs the Continue Point headings name, not read yet. Sets
    # $script:WtCpRefs (every such ref that exists).
    $script:WtCpRefs = [string[]]@()
    $res = New-Object System.Collections.Generic.List[object]
    if (-not $script:WikiTopRel) { return ,($res.ToArray()) }
    if (-not (Import-WikiBases)) { Exit-WikiInternal 'cannot read the bases (git''s message is above)' }
    $names = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    $texts = New-Object System.Collections.Generic.List[object]
    foreach ($c in @($Have)) { $texts.Add([string[]]@($c.Lines)) }
    if ($null -ne $MineLines) { $texts.Add([string[]]@($MineLines)) }
    foreach ($ls in $texts) {
        $cp = $false
        foreach ($s in $ls) {
            if ($s.StartsWith('## ', $script:WikiOrd)) { $cp = ($s -ceq '## Continue Point'); continue }
            if ($cp -and $s.StartsWith('### ', $script:WikiOrd)) { [void]$names.Add($s.Substring(4)) }
        }
    }
    $pats = New-Object System.Collections.Generic.List[string]
    $sorted = @($names); [Array]::Sort($sorted, [StringComparer]::Ordinal)
    foreach ($b in $sorted) {
        if (-not (Test-WtBranchName $b)) { continue }
        $pats.Add('refs/heads/' + $b)
        foreach ($r in $script:WikiRemotes) { if ($r) { $pats.Add('refs/remotes/' + $r + '/' + $b) } }
    }
    if ($pats.Count -eq 0) { return ,($res.ToArray()) }
    $r = Invoke-WikiTopGit (@('for-each-ref', '--format=%(refname)') + $pats.ToArray())
    if ($r.ExitCode -ne 0) { Write-WikiGitErr $r; Exit-WikiInternal 'git for-each-ref failed (the branches the record names)' }
    $pset = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach ($p in $pats) { [void]$pset.Add($p) }
    $cps = New-Object System.Collections.Generic.List[string]
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach ($l in (Get-WikiTextLines $r.Out)) { if ($pset.Contains($l) -and $seen.Add($l)) { $cps.Add($l) } }
    $script:WtCpRefs = $cps.ToArray()
    if ($cps.Count -eq 0) { return ,($res.ToArray()) }
    $framed = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach ($c in @($Have)) { if ([string]$c.Kind -ceq 'ref') { [void]$framed.Add([string]$c.Where) } }
    $want = New-Object System.Collections.Generic.List[string]
    foreach ($x in $cps) { if (-not $framed.Contains($x)) { $want.Add($x) } }
    if ($want.Count -eq 0) { return ,($res.ToArray()) }
    $sb = New-Object System.Text.StringBuilder
    foreach ($x in $want) { [void]$sb.Append($x + ':' + $script:WikiTopRel + '/_tasks/' + $Key + '.md').Append([char]10) }
    $r = Invoke-WikiGitRaw @('cat-file', '--batch-check=%(objectname) %(objecttype)') $sb.ToString()
    if (@($r.Err).Count -gt 0) { Write-WikiGitErr $r }
    if ($r.ExitCode -ne 0) { Exit-WikiInternal 'git cat-file failed (the branches the record names)' }
    $chk = $script:WikiUtf8.GetString($r.Out).Split([char]10)
    $map = New-Object System.Collections.Generic.List[object]
    for ($i = 0; $i -lt $want.Count; $i++) {
        if ($i -ge $chk.Length) { break }
        $a = $chk[$i].Split(' ')
        if (($a.Length -ge 2) -and ($a[1] -ceq 'blob')) { $map.Add(@($want[$i], $a[0])) }
    }
    if ($map.Count -eq 0) { return ,($res.ToArray()) }
    $sb = New-Object System.Text.StringBuilder
    $seenO = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach ($x in $map) { if ($seenO.Add($x[1])) { [void]$sb.Append($x[1]).Append([char]10) } }
    $r = Invoke-WikiGitRaw @('cat-file', '--batch=%(objectname) %(objecttype) %(objectsize)') $sb.ToString()
    if (@($r.Err).Count -gt 0) { Write-WikiGitErr $r }
    if ($r.ExitCode -ne 0) { Exit-WikiInternal 'git cat-file failed (the branches the record names)' }
    $text = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal)
    $data = $r.Out; $pos = 0
    while ($pos -lt $data.Length) {
        $k = [Array]::IndexOf($data, [byte]10, $pos)
        if ($k -lt 0) { break }
        $head = $script:WikiUtf8.GetString($data, $pos, $k - $pos)
        $pos = $k + 1
        $m = [regex]::Match($head, '\A([0-9a-f]+) ([a-z]+) ([0-9]+)\z')
        if (-not $m.Success) {
            if ($head.EndsWith(' missing', $script:WikiOrd)) { Exit-WikiInternal ('cannot read a copy of ' + $Key + ' on a branch the record names (a blob was never fetched into this partial clone?)') }
            continue
        }
        $size = [int]$m.Groups[3].Value
        $text[$m.Groups[1].Value] = Get-WikiCopyLines $data $pos ([Math]::Min($size, $data.Length - $pos))
        $pos += $size + 1
    }
    foreach ($x in $map) {
        $ls = [string[]]@()
        if ($text.ContainsKey($x[1])) { $ls = [string[]]$text[$x[1]] }
        $res.Add([pscustomobject]@{ Kind = 'ref'; Where = $x[0]; Lines = $ls })
    }
    return ,($res.ToArray())
}

function Get-WtTierPick($List) {
    # _wt_tier_pick: for a checkout without a copy, the first tier that has one (1: a worktree's;
    # 2: a base's; 3: a ref whose tip HEAD's history holds, one for-each-ref --merged; 4: any other, a
    # local branch's copy of the reader's own task before a pushed ref's), within it the newest by the DATE of the derived updated, then the file's mtime (a worktree's) or
    # the tip's committer time (a ref's), then the readers' order. Returns @(index, tier).
    $refs = New-Object System.Collections.Generic.List[string]
    $wts = 0
    foreach ($c in $List) { if ([string]$c.Kind -ceq 'ref') { $refs.Add([string]$c.Where) } else { $wts++ } }
    $mt = New-Object 'System.Collections.Generic.Dictionary[string,long]' ([StringComparer]::Ordinal)
    if ($wts -ge 2) {
        foreach ($c in $List) {
            if (-not ([string]$c.Kind -ceq 'worktree')) { continue }
            try {
                if (-not [IO.File]::Exists([string]$c.Where)) { continue }
                $t = [IO.File]::GetLastWriteTimeUtc([string]$c.Where).Ticks
                $mt[[string]$c.Where] = [long][Math]::Floor(($t - 621355968000000000) / 10000000.0)
            } catch { }
        }
    }
    $tm = New-Object 'System.Collections.Generic.Dictionary[string,long]' ([StringComparer]::Ordinal)
    $mg = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    $base = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    if ($refs.Count -gt 0) {
        if (-not (Import-WikiBases)) { Exit-WikiInternal 'cannot read the bases (git''s message is above)' }
        foreach ($b in $script:WikiBaseRefs) { [void]$base.Add($b) }
        $r = Invoke-WikiTopGit (@('for-each-ref', '--format=%(refname)%09%(committerdate:unix)') + $refs.ToArray())
        if ($r.ExitCode -ne 0) { Write-WikiGitErr $r; Exit-WikiInternal 'git for-each-ref failed (the refs that hold a copy)' }
        foreach ($l in (Get-WikiTextLines $r.Out)) { $t = $l.IndexOf([char]9); if ($t -gt 0) { $tm[$l.Substring(0, $t)] = [long]$l.Substring($t + 1) } }
        $r = Invoke-WikiTopGit @('rev-parse', '-q', '--verify', 'HEAD^{commit}')
        if ($r.ExitCode -eq 0) {
            $r = Invoke-WikiTopGit (@('for-each-ref', '--merged=HEAD', '--format=%(refname)') + $refs.ToArray())
            if ($r.ExitCode -ne 0) { Write-WikiGitErr $r; Exit-WikiInternal 'git for-each-ref --merged failed (the refs that hold a copy)' }
            foreach ($l in (Get-WikiTextLines $r.Out)) { [void]$mg.Add($l) }
        }
    }
    # a tip's committer time or a file's mtime ahead of the clock counts as now [R1-19 review 5: R1-19b]
    $nowE = [long][Math]::Floor(([DateTime]::UtcNow.Ticks - 621355968000000000) / 10000000.0)
    $me = ''; foreach ($c in $List) { if (([string]$c.Where).StartsWith('refs/heads/', $script:WikiOrd)) { $me = Get-WtMe; break } }
    $best = -1; $bt = 0; $bl = 0; $bd = ''; $bx = [long]0; $bw = ''
    for ($i = 0; $i -lt $List.Count; $i++) {
        $c = $List[$i]; $w = [string]$c.Where
        $u = [string]$c.Rank; $d = $u.Substring(0, [Math]::Min(10, $u.Length))
        if ([string]$c.Kind -ceq 'worktree') { $t = 1; $x = [long]0; if ($mt.ContainsKey($w)) { $x = $mt[$w] } }
        else {
            if ($base.Contains($w)) { $t = 2 } elseif ($mg.Contains($w)) { $t = 3 } else { $t = 4 }
            $x = [long]0; if ($tm.ContainsKey($w)) { $x = $tm[$w] }
        }
        if ($x -gt $nowE) { $x = $nowE }
        $hd = 0; if (($t -eq 4) -and $me -and ([string]$c.Owner -ceq $me) -and $w.StartsWith('refs/heads/', $script:WikiOrd)) { $hd = 1 }
        $dc = [string]::CompareOrdinal($d, $bd)
        # a tie between refs after the cap: the smaller full refname, never git's order [R1-19b D12]
        $wc = [string]::CompareOrdinal($w, $bw)
        $tie = ($x -eq $bx) -and ($t -ge 2) -and ($wc -lt 0)
        if (($best -lt 0) -or ($t -lt $bt) -or (($t -eq $bt) -and (($hd -gt $bl) -or (($hd -eq $bl) -and (($dc -gt 0) -or (($dc -eq 0) -and (($x -gt $bx) -or $tie))))))) { $best = $i; $bt = $t; $bl = $hd; $bd = $d; $bx = $x; $bw = $w }
    }
    return @($best, $bt)
}

function Get-WtView([string]$Key, [string]$LocalFile, [bool]$CopiesMode, [string]$Pick) {
    # _wt_view: sets $script:WtViewN, WtViewKind, WtViewWhere, WtViewUpd, WtViewLocal, WtViewLines
    # and WtViewCopies; prints the notices.
    $path = '_tasks/' + $Key + '.md'
    $copies = Get-WikiCopies $path
    if ($null -eq $copies) { Exit-WikiInternal ('cannot read the copies of ' + $Key + ' (git''s message is above)') }
    $list = New-Object System.Collections.Generic.List[object]
    $want = ''
    $mineLines = $null
    if ($LocalFile) {
        $want = Get-WtAbs $Key
        $found = $false
        foreach ($c in @($copies)) { if (([string]$c.Kind -ceq 'worktree') -and ([string]$c.Where -ceq $want)) { $found = $true; break } }
        $mineLines = Read-WtLines $LocalFile
        if (-not $found) { $list.Add([pscustomobject]@{ Kind = 'worktree'; Where = $want; Lines = $mineLines }) }
    }
    foreach ($c in @($copies)) { $list.Add([pscustomobject]@{ Kind = [string]$c.Kind; Where = [string]$c.Where; Lines = [string[]]@($c.Lines) }) }
    foreach ($x in (Get-WtCpCopies $Key $list.ToArray() $mineLines)) { $list.Add($x) }
    if ($list.Count -eq 0) {
        # no copy in the window: every unmerged ref [N9]
        $copies = Get-WikiCopies $path -All
        if ($null -eq $copies) { Exit-WikiInternal ('cannot read every copy of ' + $Key + ' (git''s message is above)') }
        foreach ($c in @($copies)) { $list.Add([pscustomobject]@{ Kind = [string]$c.Kind; Where = [string]$c.Where; Lines = [string[]]@($c.Lines) }) }
        foreach ($x in (Get-WtCpCopies $Key $list.ToArray() $null)) { $list.Add($x) }
    }
    $script:WtViewN = $list.Count
    $script:WtViewLocal = $false
    if ($list.Count -eq 0) { return }
    $mine = -1
    for ($i = 0; $i -lt $list.Count; $i++) {
        $f = Get-WtFields $list[$i].Lines ''
        $list[$i] | Add-Member -NotePropertyName Upd -NotePropertyValue $f.Updated
        $list[$i] | Add-Member -NotePropertyName Rank -NotePropertyValue $f.Rank
        $list[$i] | Add-Member -NotePropertyName Owner -NotePropertyValue $f.Owner
        if (-not ($f.Fut -ceq '-')) { Write-WikiNotice 'task-future' (ConvertTo-WtSan ('record ' + $Key + ': the copy in ' + $list[$i].Kind + ' ' + $list[$i].Where + ' holds a stamp in the future (' + $f.Fut + '); it is ignored when choosing a copy')) }
        if ($want -and ($list[$i].Kind -ceq 'worktree') -and ($list[$i].Where -ceq $want) -and ($mine -lt 0)) { $mine = $i }
    }
    $script:WtViewTier = 0
    $rel = ''
    if ($script:WikiTopRel) { $rel = $script:WikiTopRel + '/_tasks/' + $Key + '.md' }
    if ($Pick) {
        $hits = New-Object System.Collections.Generic.List[int]
        for ($i = 0; $i -lt $list.Count; $i++) { if ((ConvertTo-WtSan (Get-WtLabel ([string]$list[$i].Kind) ([string]$list[$i].Where) $rel)) -ceq $Pick) { $hits.Add($i) } }
        if ($hits.Count -eq 0) { Exit-WikiRefuse ('task: --copy ' + (ConvertTo-WtSan $Pick) + ': no copy of ' + $Key + ' is there (task show --task ' + $Key + ' --copies lists them, as --copy takes them)') }
        if ($hits.Count -gt 1) { Exit-WikiRefuse ('task: --copy ' + (ConvertTo-WtSan $Pick) + ': ' + $hits.Count + ' copies of ' + $Key + ' print as that name (a ? stands for a character that cannot be printed); --copy cannot choose between them: rename or remove one') }
        $p = $hits[0]
        if ($p -eq $mine) { $script:WtViewLocal = $true } else { $script:WtViewTier = 5 }
    }
    elseif ($mine -ge 0) { $p = $mine; $script:WtViewLocal = $true }
    else { $pk = Get-WtTierPick $list; $p = $pk[0]; $script:WtViewTier = $pk[1] }
    $script:WtViewKind = $list[$p].Kind; $script:WtViewWhere = $list[$p].Where; $script:WtViewUpd = $list[$p].Upd
    $ord = New-Object System.Collections.Generic.List[object]
    $ord.Add($list[$p])
    for ($i = 0; $i -lt $list.Count; $i++) { if ($i -ne $p) { $ord.Add($list[$i]) } }
    $v = Get-WtViewCore $ord.ToArray() $Key $rel $script:WtViewLocal $CopiesMode $script:WtViewTier
    $script:WtViewLines = $v.Lines
    $script:WtViewCopies = $v.Copies
    $script:WtViewSource = $v.Source
    $script:WtViewDiffN = $v.DiffN
    $script:WtViewDiffers = $v.Differs
    $script:WtViewDiffAt = $v.DiffAt.ToArray()
    foreach ($n in $v.Notes) { Write-WikiNotice $n[0] $n[1] }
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

$script:WtScanFew = $false       # the digest (R1-21): _wt_scan_here's WT_SCAN_FEW
$script:WtScanNames = $null      # ...and the file names its filter kept, when the caller has them (a set)
function Get-WtHereRows([string]$Cur, [string]$Me) {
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
        if ($script:WtScanFew -and ($null -ne $script:WtScanNames) -and -not $script:WtScanNames.Contains($fi.Name)) { continue }
        $data = [IO.File]::ReadAllBytes($fi.FullName)
        if ($script:WtScanFew -and ($null -eq $script:WtScanNames)) {
            $txt = $script:WikiUtf8.GetString($data)
            if (-not (($Cur -and ($txt.IndexOf('### ' + $Cur, [StringComparison]::Ordinal) -ge 0)) -or ($Me -and ($txt.IndexOf($Me, [StringComparison]::Ordinal) -ge 0)))) { continue }
        }
        $x = Get-WtFields (ConvertTo-WtLines $data) $Cur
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
        $r = [string]::CompareOrdinal([string]$b.Rank, [string]$a.Rank)
        if ($r -ne 0) { return $r }
        return [string]::CompareOrdinal([string]$a.Name, [string]$b.Name) })
    $k = 0
    foreach ($x in $arr) {
        $k++
        if ($k -gt 20) { break }
        Write-WikiErrRaw ('  ' + (ConvertTo-WtSan ($x.Name + ' ' + $script:WtDot + ' ' + $x.Status + ' ' + $script:WtDot + ' ' + $x.Branches + ' ' + $script:WtDot + ' ' + $x.Updated)))
    }
    if ($arr.Length -gt 20) { Write-WikiErrRaw ('  +' + ($arr.Length - 20) + ' more ' + $script:WtDash + ' task list --mine') }
    if ($arr.Length -eq 0) { Write-WikiErrRaw '  (none)' }
}

function Test-WtLive($X) { return (($X.Status -ceq 'active') -or ($X.Status -ceq 'paused')) }

function Get-WtStackParents($Rows, [string]$Me) {
    # _wt_stack_parents (rule 1b): the keys of my live records whose Continue Point names another
    # branch HEAD is stacked on (its tip an ancestor of HEAD and of no base, and of no local branch
    # a remote base is named after)
    $par = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    $names = New-Object System.Collections.Generic.List[string]
    $seenN = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach ($x in $Rows) {
        if (-not ((Test-WtLive $x) -and $Me -and ($x.Owner -ceq $Me) -and -not ($x.Branches -ceq '-'))) { continue }
        foreach ($b in $x.Branches.Split(',')) { if ((-not ($b -ceq $script:WtBranch)) -and $seenN.Add($b)) { $names.Add($b) } }
    }
    if ($names.Count -eq 0) { return ,$par }
    $pmap = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal)
    $pats = New-Object System.Collections.Generic.List[string]
    foreach ($b in $names) {
        if (-not (Test-WtBranchName $b)) { continue }
        $pats.Add('refs/heads/' + $b); $pmap['refs/heads/' + $b] = $b
        foreach ($r in $script:WikiRemotes) { if ($r) { $pats.Add('refs/remotes/' + $r + '/' + $b); $pmap['refs/remotes/' + $r + '/' + $b] = $b } }
    }
    if ($pats.Count -eq 0) { return ,$par }
    $bpats = New-Object System.Collections.Generic.List[string]
    foreach ($base in $script:WikiBaseRefs) {
        if (-not $base.StartsWith('refs/remotes/', $script:WikiOrd)) { continue }
        $rb = $base.Substring(13)
        foreach ($x in $script:WikiRemotes) { if ($x -and $rb.StartsWith($x + '/', $script:WikiOrd) -and ($rb.Length -gt $x.Length + 1)) { $bpats.Add('refs/heads/' + $rb.Substring($x.Length + 1)) } }
    }
    $r = Invoke-WikiTopGit (@('for-each-ref', '--format=%(refname)%09%(objectname)') + $pats.ToArray() + $bpats.ToArray())
    if ($r.ExitCode -ne 0) { Write-WikiGitErr $r; Exit-WikiInternal 'git for-each-ref failed (the branches the records name)' }
    $bset = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach ($x in $bpats) { [void]$bset.Add($x) }
    $tips = New-Object System.Collections.Generic.List[object]
    $bl = New-Object System.Collections.Generic.List[string]
    foreach ($l in (Get-WikiTextLines $r.Out)) {
        $t = $l.IndexOf([char]9)
        if ($t -lt 0) { continue }
        $ref = $l.Substring(0, $t)
        if ($pmap.ContainsKey($ref)) { $tips.Add(@($ref, $l.Substring($t + 1))) }
        if ($bset.Contains($ref)) { $bl.Add($ref) }
    }
    if ($tips.Count -eq 0) { return ,$par }
    $r = Invoke-WikiTopGit (@('rev-list', 'HEAD', '--not') + @($script:WikiBaseRefs) + $bl.ToArray() + @('--'))
    if ($r.ExitCode -ne 0) { Write-WikiGitErr $r; Exit-WikiInternal 'git rev-list failed (the branches HEAD is stacked on)' }
    $st = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach ($l in (Get-WikiTextLines $r.Out)) { [void]$st.Add($l) }
    if ($st.Count -eq 0) { return ,$par }
    $ok = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach ($x in $tips) { if ($st.Contains($x[1])) { [void]$ok.Add($pmap[$x[0]]) } }
    foreach ($x in $Rows) {
        if (-not ((Test-WtLive $x) -and $Me -and ($x.Owner -ceq $Me) -and -not ($x.Branches -ceq '-'))) { continue }
        foreach ($b in $x.Branches.Split(',')) { if ((-not ($b -ceq $script:WtBranch)) -and $ok.Contains($b)) { [void]$par.Add($x.Name); break } }
    }
    return ,$par
}

function Get-WtOtherPreBranch([string]$Me) {
    # _wt_other_pre_branch: the untracked, live records of mine with no block in the OTHER worktrees
    $rows = New-Object System.Collections.Generic.List[object]
    if ((-not $script:WikiTopRel) -or (-not $Me)) { return ,($rows.ToArray()) }
    $wl = Invoke-WikiTopGit @('worktree', 'list', '--porcelain')
    if ($wl.ExitCode -ne 0) { Write-WikiGitErr $wl; Exit-WikiInternal 'git worktree list failed' }
    $wts = New-Object System.Collections.Generic.List[string]
    $p = $null
    foreach ($l in (Get-WikiTextLines $wl.Out)) {
        if ($l.StartsWith('worktree ', $script:WikiOrd)) { if ($null -ne $p) { $wts.Add($p) }; $p = $l.Substring(9); continue }
        if ($l -ceq 'bare') { $p = $null }
    }
    if ($null -ne $p) { $wts.Add($p) }
    $dirs = New-Object System.Collections.Generic.List[string]
    foreach ($wt in $wts) {
        if ($wt -ceq $script:WikiTop) { continue }
        $d = $wt + '/' + $script:WikiTopRel + '/_tasks'
        if (-not [IO.Directory]::Exists($d)) { continue }
        if ((([int](New-Object IO.DirectoryInfo $d).Attributes) -band [int][IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
        $dirs.Add($wt)
    }
    if ($dirs.Count -eq 0) { return ,($rows.ToArray()) }
    $res = Invoke-WtGitEach $dirs.ToArray() @('ls-files', '-o', '--', ($script:WikiTopRel + '/_tasks/'))
    for ($i = 0; $i -lt $dirs.Count; $i++) {
        $wt = $dirs[$i]
        if ($res[$i].ExitCode -ne 0) { Write-WikiGitErr $res[$i]; Exit-WikiInternal ('git ls-files failed in ' + (ConvertTo-WikiSafe $wt)) }
        foreach ($f in (Get-WikiTextLines $res[$i].Out)) {
            $n = $f.Substring($f.LastIndexOf([char]'/') + 1)
            if (-not $n.EndsWith('.md', $script:WikiOrd)) { continue }
            $n = $n.Substring(0, $n.Length - 3)
            if (-not ($f -ceq ($script:WikiTopRel + '/_tasks/' + $n + '.md'))) { continue }
            if (-not (Test-WtKey $n)) { continue }
            $full = $wt + '/' + $f
            if (-not (Test-WikiRegularFile $full)) { continue }
            $x = Get-WtFields (Read-WtLines $full) ''
            if (-not ((Test-WtLive $x) -and ($x.Owner -ceq $Me) -and ($x.NB -eq 0))) { continue }
            $x | Add-Member -NotePropertyName Name -NotePropertyValue ($n + ' (worktree ' + $wt + ')')
            $x | Add-Member -NotePropertyName Tracked -NotePropertyValue $false
            $rows.Add($x)
        }
    }
    return ,($rows.ToArray())
}

function Join-WtSorted($List) {
    $a = @($List)
    [Array]::Sort($a, [StringComparer]::Ordinal)
    return [string]::Join(', ', [string[]]$a)
}

function Find-WtRecord {
    # _wt_resolve_pick: sets $script:WtHow (the rule that picked: '1', '1b', '2' or '3', then
    # $script:WtKey and $script:WtFile too and $true is returned; else why none did), WtHowN,
    # WtHowL1b, WtHowL2, WtHowDead (the closed records with this branch's block: Text, Key, Status)
    # and WtResRows, the records looked at. No message, no exit.
    Initialize-WtBranch
    $me = Get-WtMe
    $rows = Get-WtHereRows $script:WtBranch $me
    $par = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    if ($script:WtTaskBr -and -not ($script:WikiHeadBaseHow -ceq 'unborn')) { $par = Get-WtStackParents $rows $me }
    $r1 = @(); $r1b = @(); $r2 = @(); $r3 = @(); $dead = @(); $dk = ''; $ds = ''
    foreach ($x in $rows) {
        $live = Test-WtLive $x
        $mine = [bool]$me -and ($x.Owner -ceq $me)
        if ($script:WtBranch -and ($x.HasB -eq 1) -and $live) { $r1 += $x.Name }
        if ($script:WtBranch -and ($x.HasB -eq 1) -and -not $live) { $dead += ($x.Name + ' (' + $x.Status + ')'); $dk = $x.Name; $ds = $x.Status }
        if ($script:WtTaskBr -and $live -and $mine -and $par.Contains($x.Name)) { $r1b += $x.Name }
        if ($script:WtTaskBr -and (-not $x.Tracked) -and $live -and $mine -and ($x.NB -eq 0)) { $r2 += $x.Name }
        if ((-not $script:WtTaskBr) -and (-not $x.Tracked) -and $live -and $mine) { $r3 += $x.Name }
    }
    $pick = $null; $how = 'none'; $n = ''; $l1b = Join-WtSorted $r1b; $l2 = Join-WtSorted $r2
    if ($r1.Count -eq 1) { $pick = $r1[0]; $how = '1' }
    elseif ($r1.Count -gt 1) { $how = 'many1'; $n = [string]$r1.Count }
    elseif ($script:WtTaskBr -and ($r1b.Count -ge 1)) {
        # rule 1b yields to a record made before any branch existed, here or in another worktree
        $other = Get-WtOtherPreBranch $me
        if ($other.Count -gt 0) {
            $ol = New-Object System.Collections.Generic.List[string]
            foreach ($x in $other) { $ol.Add($x.Name) }
            if ($l2) { $l2 += ', ' }
            $l2 += [string]::Join(', ', $ol.ToArray())
            $rows = @($rows) + @($other)
        }
        if ($l2) { $how = 'both' }
        elseif ($r1b.Count -eq 1) { $pick = $r1b[0]; $how = '1b' }
        else { $how = 'many1b'; $n = $l1b }
    }
    elseif ($script:WtTaskBr) { if ($r2.Count -eq 1) { $pick = $r2[0]; $how = '2' } elseif ($r2.Count -gt 1) { $how = 'many2'; $n = [string]$r2.Count } }
    else { if ($r3.Count -eq 1) { $pick = $r3[0]; $how = '3' } elseif ($r3.Count -gt 1) { $how = 'many3'; $n = [string]$r3.Count } }
    $script:WtHow = $how; $script:WtHowN = $n; $script:WtHowL1b = $l1b; $script:WtHowL2 = $l2; $script:WtResRows = $rows; $script:WtResMe = $me
    $script:WtHowDead = [pscustomobject]@{ Count = $dead.Count; Text = (Join-WtSorted $dead); Key = $dk; Status = $ds }
    if ($null -eq $pick) { return $false }
    $script:WtKey = $pick
    $script:WtFile = [IO.Path]::Combine([IO.Path]::Combine($script:WikiDir, '_tasks'), $pick + '.md')
    return $true
}

function Resolve-WtRecord {
    # _wt_resolve no: sets $script:WtKey and $script:WtFile, or exits 3 with the candidates
    if (Find-WtRecord) { return }
    $how = $script:WtHow; $n = $script:WtHowN; $l1b = $script:WtHowL1b; $l2 = $script:WtHowL2; $rows = $script:WtResRows; $me = $script:WtResMe
    $dead = $script:WtHowDead; $dk = $dead.Key; $ds = $dead.Status
    if ($script:WtBranch) { $where = 'branch ' + (ConvertTo-WikiSafe $script:WtBranch) } else { $where = 'a detached HEAD' }
    $cands = 'Candidates (key ' + $script:WtDot + ' status ' + $script:WtDot + ' branch ' + $script:WtDot + ' updated):'
    if ($how -ceq 'many1') { Write-WikiErr ('task: which record? ' + $n + ' active or paused records have a Continue Point block for ' + $where + '. Pass --task <key>. ' + $cands) }
    elseif ($how -ceq 'both') { Write-WikiErr ('task: which record? ' + $where + ' is stacked on a branch that records of yours continue (' + (ConvertTo-WikiSafe $l1b) + '), and records of yours made before any branch existed have no branch yet (' + (ConvertTo-WikiSafe $l2) + '); either could be this branch''s. Pass --task <key>. ' + $cands) }
    elseif ($how -ceq 'many1b') { Write-WikiErr ('task: which record? ' + $where + ' is stacked on a branch that records of yours continue: ' + (ConvertTo-WikiSafe $n) + '. Pass --task <key>. ' + $cands) }
    elseif (($how -ceq 'many2') -or ($how -ceq 'many3')) { Write-WikiErr ('task: which record? ' + $n + ' untracked active or paused records of yours are in this checkout. Pass --task <key>. ' + $cands) }
    elseif ($dead.Count -eq 1) { Write-WikiErr ('task: no active or paused record for ' + $where + ' in this checkout: ' + $dk + ' has this branch''s Continue Point block but is ' + $ds + '. Pass --task ' + $dk + ' to read it (a write with --task ' + $dk + ' reopens it). ' + $cands) }
    elseif ($dead.Count -gt 1) { Write-WikiErr ('task: no active or paused record for ' + $where + ' in this checkout: the records with this branch''s Continue Point block are closed (' + $dead.Text + '). Pass --task <key> to read one (a write with --task <key> reopens it). ' + $cands) }
    elseif (-not $me) { Write-WikiErr ('task: no record for ' + $where + ' in this checkout, and sumela.devKey is not set, so no record counts as yours. Pass --task <key> (task list shows the keys), or set your key: choose a key with the user (team key --detect proposes two), then run team key --write <key>; if focus files or task records of that key exist already, it asks you to confirm with the user that they are theirs (team key --write <key> --confirm). ' + $cands) }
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

function Get-WtShowText([string[]]$Lines, [string]$Mode, [string]$Key, [string]$Rel, [string]$Abs, [string]$Tool, [string]$Cutoff, [string]$Updated, [string]$Src, [bool]$SrcT4, [int]$DiffN, [string]$DiffOn, [string[]]$DiffAt, [bool]$SrcPick, [bool]$SrcDiff) {
    # _WT_AWK_SHOW: every line and name through ConvertTo-WtSan; TASK_SOURCE, TASK_COPIES and the
    # "(copies: ...)" line as the bash twin writes them
    $D = $script:WtDot
    $idRe = New-Object Regex '\A- (~~)?([RDQN][0-9]+)'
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
    $Rel = ConvertTo-WtSan $Rel; $Abs = ConvertTo-WtSan $Abs; $Tool = ConvertTo-WtSan $Tool; $Updated = ConvertTo-WtSan $Updated
    if ($Src.Length -eq 0) { $srcv = 'this checkout' }
    elseif ($SrcPick) { $srcv = $Src + ' (chosen with --copy)' }
    else {
        $srcv = $Src + ' (this checkout has no copy'
        if ($SrcT4) { $srcv += '; an unmerged branch outside this branch''s line' }
        if ($SrcDiff) { $srcv += '; copies differ ' + $script:WtDash + ' choose with --copy' }
        $srcv += ')'
    }
    if ($DiffN -eq 0) { $copv = 'None' }
    else { $copv = [string]$DiffN + ' difference'; if ($DiffN -ne 1) { $copv += 's' }; $copv += ' on ' + $DiffOn + ' ' + $script:WtDash + ' task show --task ' + $Key + ' --copies' }
    $tl = ''
    if ($Src.Length -gt 0) { $tl = 'source ' + $srcv }
    if ($DiffN -gt 0) { if ($tl) { $tl += '; ' }; $tl += $copv }
    if ($tl) { $tl = '(copies: ' + $tl + ')' }
    function IdOf([string]$s) { return $idRe.Match($s).Groups[2].Value }
    foreach ($s0 in $Lines) {
        $s = ConvertTo-WtSan $s0
        $ln++
        if (($ln -eq 1) -and ($s -ceq '---')) { $fm = $true; continue }
        if ($fm) {
            if ($s -ceq '---') { $fm = $false; continue }
            $i = $s.IndexOf([char]':')
            if ($i -ge 0) { $k = $s.Substring(0, $i); $v = $s.Substring($i + 1).TrimStart(' ', [char]9) } else { $k = $s; $v = '' }
            $v = $v.TrimEnd(' ', [char]9)
            if (-not $f.ContainsKey($k)) { $f[$k] = $v }
            continue
        }
        if ($s.StartsWith('## ', $script:WikiOrd)) { $sec = $s; continue }
        if ($sec -ceq '## Task Ground Rules') {
            if ($inR.IsMatch($s)) { $ri.Add($s); $rid.Add((IdOf $s)); if (-not $script:WtUsersRe.IsMatch($s)) { $un.Add((IdOf $s)) }; continue }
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
    function Lines($a, [string]$none) { if ($a.Count -eq 0) { P $none; return }; foreach ($x in $a) { P $x } }
    function MLines($a, [string]$none) { if ($a.Count -eq 0) { P $none; return }; foreach ($x in $a) { P (Get-WtMark $x) } }
    function F([string]$k) { if ($f.ContainsKey($k)) { return [string]$f[$k] }; return '' }
    function FD([string]$k) { $v = F $k; if ($v.Length -eq 0) { return '-' }; return $v }
    $noneRel = 'None (record ' + $Rel + ')'
    $noneAbs = 'None (record ' + $Abs + ')'
    if ($Mode -ceq 'rules') {
        MLines $ri ('None in force (record ' + $Rel + ')')
        foreach ($x in $rr) { P $x }
        if (($rs.Count - $rr.Count) -gt 0) { P ('+' + ($rs.Count - $rr.Count) + ' lifted earlier (read ' + $Rel + ')') }
        if ($tl) { P $tl }
    } elseif ($Mode -ceq 'decisions') {
        Lines $di $noneRel; P ('superseded: ' + $sup.Count)
        if ($tl) { P $tl }
    } elseif ($Mode -ceq 'handoff') {
        P ('### Task Ground Rules ' + $script:WtDash + ' in force for this task (from ' + $Rel + ')')
        MLines $ri 'None.'
        foreach ($x in $rr) { P $x }
        if ($tl) { P $tl }
    } elseif ($Mode -ceq 'payload') {
        P ('TASK_KEY: ' + $Key); P ('TASK_RECORD: ' + $Abs); P ('TASK_TOOL: ' + $Tool)
        if ($ri.Count -eq 0) { P ('TASK_GROUND_RULES: ' + $noneAbs) } else { P 'TASK_GROUND_RULES:'; foreach ($x in $ri) { P (Get-WtMark $x) } }
        if ($di.Count -eq 0) { P ('TASK_DECISIONS: ' + $noneAbs) } else { P 'TASK_DECISIONS:'; foreach ($x in $di) { P $x } }
        P ('TASK_SOURCE: ' + $srcv); P ('TASK_COPIES: ' + $copv)
    } elseif ($Mode -ceq 'open') {
        P 'Task Ground Rules (in force):'; MLines $ri 'None.'
        P 'Task Decisions (in force):'; Lines $di 'None.'
        P 'Open Questions:'; Lines $qi 'None.'
        P 'Agent Notes:'; Lines $ni 'None.'
        if ($tl) { P $tl }
    } elseif ($Mode -ceq 'json') {
        P '{'
        P ('  "key": ' + (ConvertTo-WtJson $Key) + ','); P ('  "record": ' + (ConvertTo-WtJson $Abs) + ',')
        P ('  "title": ' + (ConvertTo-WtJson (F 'title')) + ','); P ('  "owner": ' + (ConvertTo-WtJson (F 'owner')) + ','); P ('  "owner_key": ' + (ConvertTo-WtJson (F 'owner_key')) + ',')
        P ('  "status": ' + (ConvertTo-WtJson (F 'status')) + ','); P ('  "created": ' + (ConvertTo-WtJson (F 'created')) + ','); P ('  "updated": ' + (ConvertTo-WtJson $Updated) + ',')
        P ('  "spec": ' + (ConvertTo-WtJson (F 'spec')) + ','); P ('  "plan": ' + (ConvertTo-WtJson (F 'plan')) + ',')
        P ('  "branches": ' + (ConvertTo-WtJsonArray $br) + ','); P ('  "rules": ' + (ConvertTo-WtJsonArray $rid) + ','); P ('  "unconfirmed": ' + (ConvertTo-WtJsonArray $un) + ',')
        P ('  "lifted": ' + (ConvertTo-WtJsonArray $lid) + ','); P ('  "decisions": ' + (ConvertTo-WtJsonArray $did) + ','); P ('  "superseded": ' + (ConvertTo-WtJsonArray $sup) + ',')
        P ('  "questions": ' + (ConvertTo-WtJsonArray $qid) + ',')
        if ($Src.Length -eq 0) { $js = 'this checkout' } else { $js = $Src }
        P ('  "source": ' + (ConvertTo-WtJson $js) + ','); if ($SrcT4) { P '  "source_outside_line": true,' } else { P '  "source_outside_line": false,' }
        P ('  "copy_differences": ' + $DiffN + ','); P ('  "copy_differences_on": ' + (ConvertTo-WtJsonArray @($DiffAt)) + ',')
        P ('  "notes": ' + (ConvertTo-WtJsonArray $nid))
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
        if ($tl) { P $tl }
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

function Invoke-WtShow([string]$Task, [string]$Mode, [string]$Pick) {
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
    Get-WtView $script:WtKey $file ($Mode -ceq 'copies') $Pick
    if ($script:WtViewN -eq 0) { Exit-WikiRefuse ('task show: no record ' + $script:WtKey + ' (looked in this checkout, its worktrees, the bases and every unmerged ref)') }
    $rel = Get-WtRel $script:WtKey
    $rec = [int](Get-WikiBudget 'wiki-record' 'task')
    if ($Mode -ceq 'copies') { Write-WtCapped $script:WtViewCopies ($rec + 4000) ('read ' + $rel); return 0 }
    if ($script:WtViewLocal) { $abs = Get-WtAbs $script:WtKey }
    elseif ($script:WtViewKind -ceq 'worktree') { $abs = $script:WtViewWhere }
    else { $abs = $script:WtViewWhere + ':' + $rel }
    $cut = [DateTime]::UtcNow.AddDays(-7).ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
    $src = ''
    if (-not $script:WtViewLocal) { $src = $script:WtViewSource }
    $at = @($script:WtViewDiffAt)
    $on = ''
    for ($i = 0; ($i -lt $at.Count) -and ($i -lt 2); $i++) { if ($i -gt 0) { $on += ', ' }; $on += $at[$i] }
    if ($at.Count -gt 2) { $on += ' and ' + ($at.Count - 2) + ' more' }
    $text = Get-WtShowText $script:WtViewLines $Mode $script:WtKey $rel $abs (Get-WtToolPath) $cut $script:WtViewUpd $src ($script:WtViewTier -eq 4) $script:WtViewDiffN $on ([string[]]$at) ($script:WtViewTier -eq 5) ([bool]$script:WtViewDiffers)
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
                if ($nm.IndexOf([char]'/') -ge 0) { continue }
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
                if ($nm.IndexOf([char]'/') -ge 0) { continue }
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
    if ($Mine -and (-not $me)) { Exit-WikiRefuse 'task list --mine: sumela.devKey is not set, so no record counts as yours: choose a key with the user (team key --detect proposes two), then run team key --write <key>; if focus files or task records of that key exist already, it asks you to confirm with the user that they are theirs (team key --write <key> --confirm)' }
    $cands = Get-WikiCandidateRefs
    if ($null -eq $cands) { Exit-WikiInternal 'cannot list the candidate refs (git''s message is above)' }
    $src = Get-WtListSources ([string[]]@($cands))
    # per key, the newest copy (ties: the first source)
    $best = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal)
    foreach ($x in $src) {
        if ((-not $best.ContainsKey($x.Key)) -or ([string]::CompareOrdinal($x.Fields.Rank, $best[$x.Key].Fields.Rank) -gt 0)) { $best[$x.Key] = $x }
    }
    $arr = @($best.Values)
    [Array]::Sort($arr, [Comparison[object]]{ param($a, $b)
        $c = [string]::CompareOrdinal([string]$b.Fields.Rank, [string]$a.Fields.Rank)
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
        $lines.Add((ConvertTo-WtSan ($x.Key + $Dt + $fl.Status + $Dt + $fl.Owner + $Dt + $fl.Branches + $Dt + $fl.Updated + $Dt + $x.Where + $Dt + $t)))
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
    $task = ''; $mode = 'default'; $mine = $false; $status = ''; $skip = 0; $copy = $null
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
                if ($x -ceq '--copy') {
                    if (($i + 1 -ge $a.Count) -or ([string]$a[$i + 1]).Length -eq 0 -or ($null -ne $copy)) { $toBash = $true; break }
                    $copy = [string]$a[$i + 1]; $i += 2; continue
                }
                $mm = $null
                switch -CaseSensitive ($x) {
                    '--rules' { $mm = 'rules' } '--decisions' { $mm = 'decisions' } '--open-items' { $mm = 'open' }
                    '--handoff-block' { $mm = 'handoff' } '--payload' { $mm = 'payload' } '--json' { $mm = 'json' } '--copies' { $mm = 'copies' }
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
    if ($a[0] -ceq 'show') { return (Invoke-WtShow $task $mode ([string]$copy)) }
    return (Invoke-WtList $mine $status $skip)
}
