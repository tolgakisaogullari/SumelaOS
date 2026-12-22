# lib/wiki-lint.ps1 - sumela-wiki.ps1 lint (R1-22), twin of lib/wiki-lint.sh, which documents the
# checks, the modes, the output, the last-run record and the exit codes. Dot-sourced by the
# dispatcher.
#   - The page checks (W01-W18, diff-scoped and whole-file), the output, the summary and the
#     last-run record are a full twin: the same bytes and exit codes.
#   - The task-record and focus-file checks (W20-W25) and --merges run lib/wiki-lint.sh through Git
#     Bash (lint --record-rows): what tells one entry from another exists once, in
#     lib/wiki-task-merge.sh, as for task verify-merge. A project that has records has Git Bash
#     (every record write runs through it); without one, a line says that they were not checked.
# Like the bash twin, a failure is one line and exit 0 (1 with --strict).
#
# File and git text is handled as byte strings here: bytes decoded as Latin-1, one character per
# byte, so lengths, cuts and character classes are those of awk under LC_ALL=C. Output converts
# them to UTF-8 text (Get-WlText) before the sanitizer. Keep this file ASCII-only.

. ([IO.Path]::Combine($script:WikiToolDir, 'lib/wiki-entry.ps1'))
. ([IO.Path]::Combine($script:WikiToolDir, 'lib/wiki-catalog.ps1'))
. ([IO.Path]::Combine($script:WikiToolDir, 'lib/wiki-task.ps1'))

# The shared helpers end a run with Exit-WikiInternal, which exits 1: here it throws, so that
# Invoke-WikiLint turns it into the one line and the exit code of this subcommand.
function Exit-WikiInternal([string]$Reason) { throw (New-Object InvalidOperationException $Reason) }

$script:WlL1 = [Text.Encoding]::GetEncoding(28591)
$script:WlDash = ' ' + [string][char]0x2014 + ' fix: '
$script:WlInv = [Text.RegularExpressions.RegexOptions]::CultureInvariant
$script:WlUsage = 'lint takes at most one of --staged, --changed, --branch, --merges <rev-range>, --file <path>; and --summary, --strict [--new-only], --no-budget, --all'
$script:WlRxCode = New-Object Regex '`[^`]*`'
$script:WlRxDone = New-Object Regex '\A[ \t]*[-*+][ \t]+\[[xX]\]'
$script:WlRxTil = New-Object Regex '~~[^~]+~~'
$script:WlRxAt = New-Object Regex '\A[ \t]*[-*+][ \t]+(\*\*|__)?@[A-Za-z0-9_][A-Za-z0-9_.-]*([^A-Za-z0-9_./-]|\z)'
$script:WlRxDate = New-Object Regex '\A[ \t]*([-*+]|#+|[0-9]+[.)])[ \t]+[*_\[(]*([0-9]{4}-[0-9]{2}-[0-9]{2})(?![0-9])'
$script:WlRxRowSep = New-Object Regex '\A[ \t|:-]+\z'
$script:WlRxPipeRow = New-Object Regex '\A[ \t]*\|'
$script:WlRxAlias = New-Object Regex '\[\[[^\]|]*\|'
$script:WlRxLog = New-Object Regex '\A## \[([0-9]{4}-[0-9]{2}-[0-9]{2})\] ([a-z-]+) \| [^ ]'
$script:WlRxLogDate = New-Object Regex '\A## \[([0-9]{4}-[0-9]{2}-[0-9]{2})\] '
$script:WlRxExample = New-Object Regex '[<>{}]|YYYY|XX|NN|\.\.\.|\u00E2\u0080\u00A6'
$script:WlRxHead = New-Object Regex '\A(Focus|Next|Risks & Blockers|Pointers|Active Sprint|Active Work.*|Next Steps|Latest Maintenance|Last Completed Sprint|Infrastructure Updates|Open Tech Debt)\z'
$script:WlOnDemand = @('domain-entities', 'tech-debt-and-known-issues', 'api-registry')
$script:WlTypes = @('code-commit', 'decision', 'evolve', 'ingest', 'lint', 'migration', 'query')

function Get-WlText([string]$B) { return $script:WikiUtf8.GetString($script:WlL1.GetBytes($B)) }
function Get-WlBytes([string]$U) { return $script:WlL1.GetString($script:WikiUtf8.GetBytes($U)) }
function New-WlMap { return ,(New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal)) }
function New-WlSet { return ,(New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)) }
function Add-WlCount($Map, [string]$Key) { if ($Map.ContainsKey($Key)) { $Map[$Key] = [int]$Map[$Key] + 1 } else { $Map[$Key] = 1 }; return }
function Get-WlCount($Map, [string]$Key) { if ($Map.ContainsKey($Key)) { return [int]$Map[$Key] }; return 0 }
function Test-WlEq([string]$A, [string]$B) { return [string]::Equals($A, $B, $script:WikiOrd) }
function Get-WlPlural([int]$N, [string]$One, [string]$Many) { if ($N -eq 1) { return ([string]$N + ' ' + $One) }; return ([string]$N + ' ' + $Many) }

function Get-WlLines([byte[]]$Data, [switch]$Blob) {
    # rd_all: the lines of a file (a blob: NUL as U+0001, as the bash twin's tr; a file: a line ends
    # at its first NUL), as byte strings: a trailing CR and a leading BOM dropped
    $t = $script:WlL1.GetString($Data)
    if ($Blob) { $t = $t.Replace([string][char]0, [string][char]1) }
    if ($t.Length -eq 0) { return ,([WikiLines]::new([string[]]@(), 0, $true)) }
    $parts = $t.Split([char]10)
    $n = $parts.Length
    if ($t.EndsWith([string][char]10, $script:WikiOrd)) { $n-- }
    $out = New-Object System.Collections.Generic.List[string]
    $off = 0
    $bom = [string][char]0xEF + [string][char]0xBB + [string][char]0xBF
    for ($i = 0; $i -lt $n; $i++) {
        $l = $parts[$i]
        if (($i -eq 0) -and $l.StartsWith($bom, $script:WikiOrd)) { $l = $l.Substring(3); if (($l.Length -eq 0) -or (Test-WlEq $l ([string][char]13))) { $off = 1; continue } }
        $z = $l.IndexOf([char]0)
        if ($z -ge 0) { $l = $l.Substring(0, $z) }
        if ($l.EndsWith([string][char]13, $script:WikiOrd)) { $l = $l.Substring(0, $l.Length - 1) }
        $out.Add($l)
    }
    return ,([WikiLines]::new($out.ToArray(), $off, $true))
}
function Get-WlCut([string]$S, [int]$Lim) {
    # wiki_cut on a byte string
    if ($S.Length -le $Lim) { return $S }
    $n = $Lim; $i = $Lim - 1
    while (($i -ge 0) -and ([int]$S[$i] -ge 0x80) -and ([int]$S[$i] -le 0xBF)) { $i-- }
    if ($i -ge 0) {
        $c = [int]$S[$i]; $need = 1
        if ($c -ge 0xF0) { $need = 4 } elseif ($c -ge 0xE0) { $need = 3 } elseif ($c -ge 0xC0) { $need = 2 }
        if (($Lim - $i) -lt $need) { $n = $i }
    }
    return $S.Substring(0, $n)
}
function Get-WlBound([string]$S, [int]$Lim) { $t = Get-WlCut $S $Lim; if ($t.Length -eq $S.Length) { return $S }; return ($t + '...') }

function Get-WlUnq([string]$S) {
    # unq: a path as git prints it, its quoting undone
    if (-not $S.StartsWith('"', $script:WikiOrd)) { return $S }
    $o = New-Object Text.StringBuilder
    $i = 1; $n = $S.Length - 1
    while ($i -lt $n) {
        $c = $S[$i]
        if ($c -ne [char]92) { [void]$o.Append($c); $i++; continue }
        $i++; $c = $S[$i]
        if (([int]$c -ge 48) -and ([int]$c -le 55)) { [void]$o.Append([char]((([int]$S[$i] - 48) * 64) + (([int]$S[$i + 1] - 48) * 8) + ([int]$S[$i + 2] - 48))); $i += 3; continue }
        $k = 'ntrabvf'.IndexOf($c)
        if ($k -ge 0) { [void]$o.Append([char](@(10, 9, 13, 7, 8, 11, 12)[$k])) } else { [void]$o.Append($c) }
        $i++
    }
    return $o.ToString()
}
function Get-WlKind([string]$P) {
    # kindof
    if (-not $P.EndsWith('.md', $script:WikiOrd) -or $P.StartsWith('.', $script:WikiOrd) -or ($P.IndexOf('/.', $script:WikiOrd) -ge 0)) { return '' }
    if ($script:WlSump -and $P.StartsWith($script:WlSump, $script:WikiOrd)) { return 'sum' }
    if ((Test-WlEq $P '_INDEX.md') -or ($P -cmatch '\Aindex/[^/]+\.md\z')) { return 'index' }
    if (Test-WlEq $P 'active-project-context.md') { return 'active' }
    if (Test-WlEq $P '_SEARCH_INDEX.md') { return 'search' }
    if (Test-WlEq $P '_LOG.md') { return 'log' }
    if ($P -cmatch '\A_tasks/[0-9]{4}-[0-9]{2}-[0-9]{2}-[a-z0-9][a-z0-9-]*\.md\z') { return 'rec' }
    if ($P -cmatch '\A_team/[^/]+/[^/]+\.md\z') { return 'focus' }
    if ($P -cmatch '\Aarchive/tasks/[^/]+\.md\z') { return 'arch' }
    if (($P -cmatch '(\A|/)_') -or ($P -cmatch '(\A|/)archive/') -or ($P -cmatch '(\A|/)README\.md\z')) { return '' }
    if ((Test-WlEq $P 'architecture-decisions.md') -or (Test-WlEq $P 'tech-debt-and-known-issues.md')) { return 'reg' }
    return 'page'
}
function Add-WlRow([int]$Rank, [string]$Sev, [string]$Code, [string]$Cls, [string]$Path, [int]$Line, [string]$Text, [string]$Fix) {
    $script:WlRows.Add([object[]]@($Rank, $Sev, $Code, $Cls, $Path, $Line, $Text, $Fix)); return
}
function Get-WlLimit([string]$Kind, [string]$Key, [string]$Column, [int]$Default) {
    # _wl_limit: a budget, or the default where the table has no row or pins nothing
    Import-WikiBudgets
    $k = $Kind + $script:WikiTab + $Key
    if (-not $script:WikiBudgets.ContainsKey($k)) { return $Default }
    $b = $script:WikiBudgets[$k]
    $v = $b.Bytes
    if (Test-WlEq $Column 'lines') { $v = $b.Lines } elseif (Test-WlEq $Column 'max_line') { $v = $b.MaxLine }
    if (Test-WlEq $v '-') { return $Default }
    return [int]$v
}

# --- Text (the bash twin's _WL_AWK_TEXT) ------------------------------------------------------------

function Get-WlNoCode([string]$S) { return $script:WlRxCode.Replace($S, ' ') }
function Get-WlArts([string]$S) {
    # arts: the artifact and session-summary targets a line links
    $o = New-Object System.Collections.Generic.List[string]
    $u = $S
    while (($i = $u.IndexOf('](', $script:WikiOrd)) -ge 0) {
        $u = $u.Substring($i + 2); $j = $u.IndexOf([char]41); if ($j -lt 0) { break }
        $t = $u.Substring(0, $j); $u = $u.Substring($j + 1)
        if (Test-WikiCatalogArtTarget $t $script:WlSump) { $h = $t.IndexOf([char]35); if ($h -ge 0) { $t = $t.Substring(0, $h) }; $o.Add($t) }
    }
    $u = $S
    while (($i = $u.IndexOf('[[', $script:WikiOrd)) -ge 0) {
        $u = $u.Substring($i + 2); $j = $u.IndexOf(']]', $script:WikiOrd); if ($j -lt 0) { break }
        $t = $u.Substring(0, $j); $u = $u.Substring($j + 2)
        if (Test-WlWikiArt $t) { $h = $t.IndexOfAny([char[]]@([char]124, [char]35)); if ($h -ge 0) { $t = $t.Substring(0, $h) }; $o.Add([WikiLookup]::Trim($t)) }
    }
    return ,($o.ToArray())
}
function Test-WlWikiArt([string]$T) { return (Test-WikiCatalogPerArtifact ('[[' + $T + ']]') $script:WlSump) }
function Get-WlLast([string]$T) {
    # lastpart
    $t = [WikiLookup]::Trim($T)
    if ($t.StartsWith('<', $script:WikiOrd)) { $t = $t.Substring(1) }
    if ($t.EndsWith('>', $script:WikiOrd)) { $t = $t.Substring(0, $t.Length - 1) }
    $i = $t.LastIndexOf([char]47); if ($i -ge 0) { $t = $t.Substring($i + 1) }
    return (Get-WlBound $t 80)
}
function Read-WlRow([string]$S) {
    # srow: WlSrKey, WlSrN, WlSrArt; $false for a line that is no row
    $script:WlSrKey = ''; $script:WlSrN = 0; $script:WlSrArt = $false
    if (-not $script:WlRxPipeRow.IsMatch($S) -or $script:WlRxRowSep.IsMatch($S)) { return $false }
    $two = [string][char]2
    $s = $S.Replace('\|', $two)
    while (($m = $script:WlRxAlias.Match($s)).Success) { $s = $s.Substring(0, $m.Index + $m.Length - 1) + $two + $s.Substring($m.Index + $m.Length) }
    $a = ''
    while (($m = $script:WlRxCode.Match($s)).Success) { $a += $s.Substring(0, $m.Index) + $m.Value.Replace('|', $two); $s = $s.Substring($m.Index + $m.Length) }
    $s = [WikiLookup]::Trim($a + $s)
    if ($s.StartsWith('|', $script:WikiOrd)) { $s = $s.Substring(1) }
    if ($s.EndsWith('|', $script:WikiOrd)) { $s = $s.Substring(0, $s.Length - 1) }
    $c = $s.Split([char]124)
    if ($s.Length -eq 0) { $script:WlSrN = 0; $t = '' } else { $script:WlSrN = $c.Length; $t = [WikiLookup]::Trim($c[0]) }
    if (Test-WlEq ([WikiLookup]::AsciiLower($t)) 'page') { return $false }
    $script:WlSrArt = Test-WikiCatalogPerArtifact $t $script:WlSump
    $i = $t.LastIndexOf('](', $script:WikiOrd)
    if ($i -ge 0) { $t = $t.Substring($i + 2); $j = $t.IndexOf([char]41); if ($j -ge 0) { $t = $t.Substring(0, $j) } }
    $t = $t.Replace('[[', '').Replace(']]', '').Replace('**', '').Replace('`', '')
    $h = $t.IndexOfAny([char[]]@([char]2, [char]35)); if ($h -ge 0) { $t = $t.Substring(0, $h) }
    $t = [WikiLookup]::Trim($t)
    if ($t.EndsWith('.md', $script:WikiOrd)) { $t = $t.Substring(0, $t.Length - 3) }
    if ($t.Length -eq 0) { $t = '?' }
    $script:WlSrKey = $t
    return $true
}
function Test-WlDone([string]$S) { $s = Get-WlNoCode $S; return (($s.IndexOf(([string][char]0xE2 + [string][char]0x9C + [string][char]0x85), $script:WikiOrd) -ge 0) -or $script:WlRxDone.IsMatch($s) -or $script:WlRxTil.IsMatch($s)) }
function Test-WlAt([string]$S) { return $script:WlRxAt.IsMatch($S) }
function Test-WlDate([string]$S) {
    $m = $script:WlRxDate.Match($S); if (-not $m.Success) { return $false }
    $d = $m.Groups[2].Value
    return ([WikiLookup]::IsDate($d) -and ([string]::CompareOrdinal($d, $script:WlToday) -le 0))
}
function Test-WlBranch([string]$S) {
    $b = $script:WlBranch; if ($b.Length -eq 0) { return $false }
    $slash = ($b.IndexOf([char]47) -ge 0); $p = 0
    while (($p = $S.IndexOf($b, $p, $script:WikiOrd)) -ge 0) {
        $x = ' '; if ($p -gt 0) { $x = [string]$S[$p - 1] }
        $y = ''; if ($p + $b.Length -lt $S.Length) { $y = [string]$S[$p + $b.Length] }
        if ($slash) { if (-not ($x -cmatch '[A-Za-z0-9_/-]') -and -not ($y -cmatch '[A-Za-z0-9_/-]')) { return $true } }
        elseif (($x -cmatch '[`(\[]') -and ($y -cmatch '[\]`)]')) { return $true }
        $p += $b.Length
    }
    return $false
}

# --- The diff modes ---------------------------------------------------------------------------------

function Invoke-WlGit([string[]]$GitArgs, [string]$InputText, [string]$Fail) {
    # the bash twin's _wl_git: the caller's index in --staged, no index refresh; stdout as a byte string
    $GitArgs = @('-c', 'diff.autoRefreshIndex=false') + $GitArgs
    if (Test-WlEq $script:WlMode 'staged') { $r = Invoke-WikiGitRaw $GitArgs $InputText -KeepIndex } else { $r = Invoke-WikiGitRaw $GitArgs $InputText }
    if ($r.ExitCode -ne 0) {
        if ($Fail) { foreach ($l in @($r.Err)) { $script:WlErr.Add([string]$l) }; Exit-WikiInternal $Fail }
        return $null
    }
    return $script:WlL1.GetString($r.Out)
}
function Get-WlGitLines([string]$T) { if ([string]::IsNullOrEmpty($T)) { return ,([string[]]@()) }; return ,([string[]]$T.TrimEnd([char]10).Split([char]10)) }

function Read-WlDiff {
    # _wl_diff: $script:WlTab (the changed files); $false when nothing in the wiki changed
    if (-not (Initialize-WikiWorkTree)) { $script:WlBlind = $true; $script:WlErr.Add('sumela-wiki: lint --' + $script:WlMode + ': ' + (ConvertTo-WikiSafe $script:WikiRoot) + ' is not in a git work tree; nothing was checked'); return $false }
    if (-not $script:WikiTopRel) { return $false }
    $rel = $script:WikiTopRel + '/'
    # the wiki's .md files, at any depth: no check reads anything else, and git diffs no large asset
    $script:WlSpec = ':(glob)' + $script:WikiTopRel.Replace('\', '\\').Replace('*', '\*').Replace('?', '\?').Replace('[', '\[') + '/**/*.md'
    $others = [string[]]@()
    if (Test-WlEq $script:WlMode 'staged') { $script:WlDiffArgs = @('--cached') }
    else {
        $from = Invoke-WlGit @('rev-parse', '-q', '--verify', 'HEAD^{commit}') '' ''
        if ($null -eq $from) { $from = Invoke-WlGit @('hash-object', '-t', 'tree', '--stdin') '' 'git hash-object failed'; $script:WlMode = 'changed' }
        $from = $from.TrimEnd([char]10)
        if (Test-WlEq $script:WlMode 'branch') {
            if (-not (Find-WikiHeadBase)) { Exit-WikiInternal 'cannot read HEAD and the bases' }
            $base = $script:WikiHeadSelfBase; if (-not $base) { $base = $script:WikiHeadBase }
            if (-not $base) { $script:WlBlind = $true; $script:WlErr.Add('sumela-wiki: lint --branch: no base is known here (bases --detect proposes one), so only the uncommitted changes were checked') }
            else {
                $mb = Invoke-WlGit @('merge-base', 'HEAD', $base) '' ''
                if ($mb) { $from = $mb.TrimEnd([char]10).Split([char]10)[0] }
                else { $script:WlBlind = $true; $script:WlErr.Add('sumela-wiki: lint --branch: HEAD and its base ' + (ConvertTo-WikiSafe $script:WikiHeadBaseName) + ' have no common commit here (a shallow clone?), so only the uncommitted changes were checked') }
            }
        }
        $script:WlDiffArgs = @($from)
        $others = Get-WlGitLines (Invoke-WlGit @('--no-literal-pathspecs', 'ls-files', '--others', '--exclude-standard', '--', $script:WlSpec) '' 'git ls-files failed')
    }
    $raw = Get-WlGitLines (Invoke-WlGit (@('--no-literal-pathspecs', 'diff') + $script:WlDiffArgs + @('--raw', '--no-renames', '--no-abbrev', '--no-color', '--no-ext-diff', '--no-textconv', '--ignore-submodules', '--', $script:WlSpec)) '' 'git diff failed (the wiki''s changes)')
    if (($raw.Length -eq 0) -and ($others.Length -eq 0)) { return $false }
    Import-WikiBudgets
    $g = Invoke-WikiTopGit @('rev-parse', '--path-format=absolute', '--git-path', 'MERGE_HEAD', '--git-path', 'CHERRY_PICK_HEAD', '--git-path', 'rebase-merge', '--git-path', 'rebase-apply', '--git-path', 'SQUASH_MSG')
    if ($g.ExitCode -ne 0) { Exit-WikiInternal 'git rev-parse failed (is a merge in progress?)' }
    foreach ($f in $g.Out.Split([char]10)) {
        if (($f.Length -eq 0) -or -not ([IO.File]::Exists($f) -or [IO.Directory]::Exists($f))) { continue }
        if ($f.EndsWith('/MERGE_HEAD', $script:WikiOrd)) { $script:WlBusy = $true }
        elseif ($f.EndsWith('/SQUASH_MSG', $script:WikiOrd)) { if (-not $script:WlLand) { $script:WlLand = 'a squash merge waits for its commit' } }
        else { $script:WlLand = 'a rebase or cherry-pick is in progress' }
    }
    if ($script:WlBusy) { $script:WlErr.Add('sumela-wiki: lint --' + $script:WlMode + ': a merge is in progress; only W10 is checked') }
    elseif ($script:WlLand) { $script:WlErr.Add('sumela-wiki: lint --' + $script:WlMode + ': ' + $script:WlLand + '; only W10 and W22 are checked') }
    $w = Get-WlBytes $rel
    foreach ($l in $raw) {
        if (-not $l.StartsWith(':', $script:WikiOrd)) { continue }
        $t = $l.IndexOf([char]9); $m = $l.Substring(1, $t - 1).Split([char]32)
        $st = $m[4].Substring(0, 1)
        if ((Test-WlEq $st 'U') -or ($m[1] -cmatch '\A1[26]0000\z')) { continue }
        if (Test-WlEq $st 'T') { $st = 'M' }
        Add-WlFile $w $st $m[2] $m[3] $l.Substring($t + 1) $false
    }
    foreach ($l in $others) { Add-WlFile $w 'A' '0' '' $l $true }
    return ($script:WlTab.Count -gt 0)
}
function Add-WlFile([string]$W, [string]$St, [string]$Ob, [string]$Nb, [string]$Q, [bool]$New) {
    $p = Get-WlUnq $Q
    if (-not $p.StartsWith($W, $script:WikiOrd)) { return }
    $k = Get-WlKind $p.Substring($W.Length)
    if (($k.Length -eq 0) -or (Test-WlEq $k 'sum')) { return }
    if ($Ob -cmatch '\A0+\z') { $Ob = '' }
    $script:WlTab.Add([pscustomobject]@{ Kind = $k; St = $St; Ob = $Ob; Nb = $Nb; P = $p; New = $New; Added = (New-Object System.Collections.Generic.List[object]); Rem = (New-WlMap); Nd = 0; Hc = (New-WlMap); OldT = (New-WlSet) })
}
function Read-WlBlobs([string[]]$Ids) {
    # the blobs as byte arrays, by id
    $map = New-WlMap
    if ($Ids.Length -eq 0) { return ,$map }
    if (Test-WlEq $script:WlMode 'staged') { $r = Invoke-WikiGitRaw @('cat-file', '--batch') ([string]::Join($script:WikiLf, $Ids) + $script:WikiLf) -KeepIndex } else { $r = Invoke-WikiGitRaw @('cat-file', '--batch') ([string]::Join($script:WikiLf, $Ids) + $script:WikiLf) }
    if ($r.ExitCode -ne 0) { Exit-WikiInternal 'git cat-file failed (the changed wiki files)' }
    $d = $r.Out; $p = 0
    while ($p -lt $d.Length) {
        $e = [Array]::IndexOf($d, [byte]10, $p); if ($e -lt 0) { break }
        $h = $script:WlL1.GetString($d, $p, $e - $p).Split([char]32)
        if (($h.Length -ne 3) -or -not (Test-WlEq $h[1] 'blob')) { Exit-WikiInternal 'git cat-file failed (the changed wiki files)' }
        $n = [int]$h[2]; $b = New-Object byte[] $n; [Array]::Copy($d, $e + 1, $b, 0, $n); $map[$h[0]] = $b; $p = $e + 2 + $n
    }
    return ,$map
}
function Get-WlNewLines($F) {
    if (Test-WlEq $script:WlMode 'staged') { return ,(Get-WlLines ([byte[]]$script:WlBlobs[$F.Nb]) -Blob) }
    return ,(Get-WlLines ([IO.File]::ReadAllBytes($script:WikiTop + '/' + (Get-WlText $F.P))))
}
function Get-WlMaxLine([string]$K) {
    switch -CaseSensitive ($K) { 'index' { return $script:WlXidx } 'active' { return $script:WlXact } 'log' { return $script:WlXlog } 'page' { return $script:WlXpag } 'reg' { return $script:WlXpag } }
    return 0
}
function Add-WlRemoved($F, [string]$S, [int]$H) {
    Add-WlCount $F.Rem $S; $F.Nd++
    $x = Get-WlMaxLine $F.Kind
    if (($x -gt 0) -and ($S.Length -gt $x)) { Add-WlCount $F.Hc ([string]$H + ' long') }
    if ((Test-WlEq $F.Kind 'index') -or (Test-WlEq $F.Kind 'active')) { foreach ($t in (Get-WlArts (Remove-WikiCatalogComments $S))) { [void]$F.OldT.Add($t) } }
    if (Test-WlEq $F.Kind 'active') {
        if (Test-WlDone $S) { Add-WlCount $F.Hc ([string]$H + ' done') }
        if (Test-WlAt $S) { Add-WlCount $F.Hc ([string]$H + ' at') }
        if (Test-WlDate $S) { Add-WlCount $F.Hc ([string]$H + ' date') }
        if (Test-WlBranch $S) { Add-WlCount $F.Hc ([string]$H + ' br') }
    }
}
function Test-WlCredit($F, [int]$H, [string]$C) { $k = [string]$H + ' ' + $C; $n = Get-WlCount $F.Hc $k; if ($n -gt 0) { $F.Hc[$k] = $n - 1; return $true }; return $false }
function Add-WlHit($F, [int]$Rank, [string]$Code, [string]$Cls, [int]$Line, [string]$Why, [string]$Fix, [string]$What) {
    $k = $F.P + [string][char]0 + $Code + [string][char]0 + $Why
    if (-not $script:WlHits.ContainsKey($k)) {
        $t = $Why; if ($What.Length -gt 0) { $t += ' (' + $What + ')' }
        $h = [pscustomobject]@{ Rank = $Rank; Code = $Code; Cls = $Cls; P = $F.P; Line = $Line; Text = $t; Fix = $Fix; N = 0 }
        $script:WlHits[$k] = $h; $script:WlHitList.Add($h)
    }
    $script:WlHits[$k].N++
}
function Get-WlRowCounts([WikiLines]$R) {
    $c = New-WlMap; $p = [WikiParse]::Parse($R.L)
    for ($i = 0; $i -lt $R.L.Length; $i++) { if ((Test-WlEq $p.K[$i] 'text') -and (Read-WlRow $R.L[$i])) { Add-WlCount $c $script:WlSrKey } }
    return ,$c
}
function Get-WlIds([WikiLines]$R) {
    # ids_of: [normalized ID] -> its physical lines, for AD, ADR and TD
    $c = New-WlMap; $e = [WikiEntryParse]::new($R)
    for ($j = 0; $j -lt $e.EID.Count; $j++) {
        if (-not ($e.EID[$j] -cmatch '\A(AD|ADR|TD)-')) { continue }
        $u = [WikiEntryParse]::IdNorm($e.EID[$j])
        if (-not $c.ContainsKey($u)) { $c[$u] = New-Object System.Collections.Generic.List[string] }
        $c[$u].Add([string]($e.ES[$j] + $R.Off))
    }
    return ,$c
}
function Test-WlFile($F, [bool]$Quiet, [bool]$Task) {
    # check: the diff-scoped page checks of one file
    $k = $F.Kind; $act = Test-WlEq $k 'active'; $w = (Get-WlBytes $script:WikiTopRel).Length + 1
    if (Test-WlEq $k 'reg') {
        $new = Get-WlIds (Get-WlNewLines $F); $old = New-WlMap
        if ($F.Ob) { $old = Get-WlIds (Get-WlLines ([byte[]]$script:WlBlobs[$F.Ob]) -Blob) }
        foreach ($u in $new.Keys) {
            $n = $new[$u].Count; $o = 0; if ($old.ContainsKey($u)) { $o = $old[$u].Count }
            if (($n -gt 1) -and ($n -gt $o)) { Add-WlRow 40 'W' 'W10' '-' $F.P 0 ($u + ' names ' + $n + ' entries (lines ' + [string]::Join(', ', $new[$u].ToArray()) + ')') ('renumber the newer one (entry ' + $F.P.Substring($w) + ' --next-id prints a free ID); a heading that only details its entry starts with another word than the ID') }
        }
    }
    if ($Quiet) { return }
    $isPage = Test-WlEq $k 'page'
    $r = $null; $p = $null
    if (-not $isPage) { $r = Get-WlNewLines $F; $p = [WikiParse]::Parse($r.L) }
    if ((Test-WlEq $F.St 'A') -and -not $isPage -and -not (Test-WlEq $k 'reg')) { return }
    $lim = Get-WlMaxLine $k
    $fresh = New-Object 'System.Collections.Generic.HashSet[int]'
    foreach ($a in $F.Added) {
        $s = [string]$a[1]; $ln = [int]$a[0]; $h = [int]$a[2]
        $n = Get-WlCount $F.Rem $s
        $g = 0; if ($s.Length -gt $script:WlXidx) { $g = Get-WlCount $script:WlGone $s }
        if ($n -gt 0) { $F.Rem[$s] = $n - 1; if ($g -gt 0) { $script:WlGone[$s] = $g - 1 }; continue }
        [void]$fresh.Add($ln)
        $c = 'text'
        if (-not $isPage) { $i = $ln - 1 - $r.Off; $c = ''; if (($i -ge 0) -and ($i -lt $p.K.Length)) { $c = $p.K[$i] } }
        if (@('fm', 'fm-open', 'fm-close', 'blank', 'comment') -ccontains $c) { continue }
        if (($lim -gt 0) -and ($s.Length -gt $lim) -and -not (Test-WlCredit $F $h 'long')) {
            $x = 'shorten it, or move the detail to a page of its own; only a plain paragraph can be broken over several lines'
            if (Test-WlEq $k 'index') { $x = 'one line per page: shorten it to a one-line summary' } elseif (Test-WlEq $k 'log') { $x = 'shorten it, or keep the detail in the session summary' } elseif ($act) { $x = 'shorten it, or move the detail to a topic page or the task record' }
            if ($g -gt 0) { $script:WlGone[$s] = $g - 1 } else { Add-WlHit $F 70 'W03' 'B' $ln ('an added line is over ' + $lim + ' B') $x '' }
        }
        if (Test-WlEq $c 'fence') { continue }
        if ($act -or (Test-WlEq $k 'index')) {
            $art = $null
            foreach ($t in (Get-WlArts (Remove-WikiCatalogComments $s))) { if (-not $F.OldT.Contains($t)) { $art = $t; break } }
            if ($null -ne $art) {
                $rank = 62; $code = 'W04'; $cls = 'B'; if ($Task) { $rank = 60; $code = 'W18'; $cls = '-' }
                Add-WlHit $F $rank $code $cls $ln 'an added line links one artifact or session summary' 'drop the line: the task record names it (task set --spec|--plan, task session) and catalog specs, plans or summaries lists it' (Get-WlLast $art)
                continue
            }
        }
        if ($act -and $Task) {
            if (Test-WlAt $s) { if (-not (Test-WlCredit $F $h 'at')) { Add-WlHit $F 60 'W18' '-' $ln 'an added line is one developer''s (a "- @name" bullet)' 'drop it; on the developer''s request: team focus "<line>"' '' }; continue }
            if (Test-WlBranch $s) { if (-not (Test-WlCredit $F $h 'br')) { Add-WlHit $F 60 'W18' '-' $ln 'an added line names this branch' 'move it to the task record: task continue "<next step>" or task note "<text>"' '' }; continue }
            if (Test-WlDone $s) { if (-not (Test-WlCredit $F $h 'done')) { Add-WlHit $F 60 'W18' '-' $ln 'an added line is a completed item' 'drop the line: _LOG.md and the session summary record what is done' '' }; continue }
            if (Test-WlDate $s) { if (-not (Test-WlCredit $F $h 'date')) { Add-WlHit $F 60 'W18' '-' $ln 'an added line is a dated entry' 'revise the text in place; the entry belongs in the task record (task note, task decide) or the session summary' '' }; continue }
        }
    }
    $grow = $F.Added.Count - $F.Nd
    if ($act -and $Task -and ($grow -gt 10)) { Add-WlRow 61 'W' 'W18' '-' $F.P 0 ('this change grows current state by ' + $grow + ' lines') 'revise it in place; move the detail to a topic page or the task record' }
    if (Test-WlEq $k 'search') {
        $old = New-WlMap; if ($F.Ob) { $old = Get-WlRowCounts (Get-WlLines ([byte[]]$script:WlBlobs[$F.Ob]) -Blob) }
        $new = Get-WlRowCounts $r
        for ($i = 0; $i -lt $r.L.Length; $i++) {
            $ln = $i + 1 + $r.Off
            if (-not $fresh.Contains($ln) -or -not (Test-WlEq $p.K[$i] 'text') -or -not (Read-WlRow $r.L[$i])) { continue }
            if ($script:WlSrArt) { Add-WlHit $F 64 'W09' '-' $ln 'an added row is for a session summary or an artifact' 'drop the row: curated pages only; catalog summaries --match "<terms>" finds it' ''; continue }
            if ($script:WlSrN -ne 5) { Add-WlHit $F 64 'W09' '-' $ln 'an added row does not have 5 cells' 'Page | Type | Tags | Key Terms | Summary; write a pipe inside a cell as \|' ''; continue }
            $n = Get-WlCount $new $script:WlSrKey
            if (($n -gt 1) -and ($n -gt (Get-WlCount $old $script:WlSrKey))) { Add-WlHit $F 64 'W09' '-' $ln 'an added row repeats a page that has a row' 'keep one row per page: revise the row it has' (Get-WlBound $script:WlSrKey 80) }
        }
    }
    if (Test-WlEq $k 'log') {
        for ($i = 0; $i -lt $r.L.Length; $i++) {
            $ln = $i + 1 + $r.Off
            if (-not (Test-WlEq $p.K[$i] 'heading') -or ($p.Lv[$i] -ne 2) -or -not $fresh.Contains($ln)) { continue }
            $m = $script:WlRxLog.Match($r.L[$i])
            if (-not ($m.Success -and [WikiLookup]::IsDate($m.Groups[1].Value) -and ($script:WlTypes -ccontains $m.Groups[2].Value))) { Add-WlHit $F 66 'W13' '-' $ln 'an added entry''s header does not parse' '## [YYYY-MM-DD] type | topic, type one of code-commit, decision, evolve, ingest, lint, migration, query' '' }
            $sz = 0
            for ($j = $i + 1; ($j -lt $r.L.Length) -and -not ((Test-WlEq $p.K[$j] 'heading') -and ($p.Lv[$j] -le 2)); $j++) { $sz += $r.L[$j].Length + 1 }
            if ($sz -gt $script:WlEnts) { Add-WlHit $F 66 'W13' '-' $ln ('an added entry is over ' + $script:WlEnts + ' B') 'keep a few bullets; the detail goes to the session summary' '' }
        }
    }
}
function Invoke-WlDiffPages {
    $pages = @($script:WlTab | Where-Object { @('index', 'active', 'search', 'log', 'reg', 'page') -ccontains $_.Kind })
    if ($pages.Count -eq 0) { return }
    $quiet = ($script:WlBusy -or [bool]$script:WlLand); $task = $false; $script:WlBranch = ''
    if (-not $quiet -and (@($pages | Where-Object { (Test-WlEq $_.Kind 'index') -or (Test-WlEq $_.Kind 'active') }).Count -gt 0)) {
        Initialize-WtBranch
        if ($script:WtTaskBr) { $task = $true; $script:WlBranch = Get-WlBytes $script:WtBranch }
    }
    Set-WlLimits
    $script:WlEnts = Get-WlLimit 'wiki-record' 'log-entry' 'bytes' 1500
    $ids = New-WlSet
    foreach ($f in $pages) {
        if (Test-WlEq $f.Kind 'page') { continue }
        if ($f.Ob) { [void]$ids.Add($f.Ob) }
        if ((Test-WlEq $script:WlMode 'staged') -and -not (Test-WlEq $f.St 'D')) { [void]$ids.Add($f.Nb) }
    }
    $script:WlBlobs = Read-WlBlobs ([string[]]@($ids))
    $ix = New-WlMap; foreach ($f in $pages) { $ix[$f.P] = $f }
    $patch = Invoke-WlGit (@('--no-literal-pathspecs', 'diff') + $script:WlDiffArgs + @('-U0', '--inter-hunk-context=0', '--text', '--no-renames', '--src-prefix=a/', '--dst-prefix=b/', '--no-color', '--no-ext-diff', '--no-textconv', '--ignore-submodules', '--', $script:WlSpec)) '' 'git diff failed (the wiki''s added lines)'
    $cur = $null; $inold = 0; $innew = 0; $ln = 0; $h = 0
    foreach ($raw in $patch.Split([char]10)) {
        if (($inold -gt 0) -and $raw.StartsWith('-', $script:WikiOrd)) { $inold--; $s = $raw.Substring(1); if ($s.EndsWith([string][char]13, $script:WikiOrd)) { $s = $s.Substring(0, $s.Length - 1) }; if ($s.Length -gt $script:WlXidx) { Add-WlCount $script:WlGone $s }; if ($null -ne $cur) { Add-WlRemoved $cur $s $h }; continue }
        if (($innew -gt 0) -and $raw.StartsWith('+', $script:WikiOrd)) { $innew--; $ln++; if ($null -ne $cur) { $s = $raw.Substring(1); if ($s.EndsWith([string][char]13, $script:WikiOrd)) { $s = $s.Substring(0, $s.Length - 1) }; $cur.Added.Add([object[]]@($ln, $s, $h)) }; continue }
        if ($raw.StartsWith('+++ ', $script:WikiOrd)) {
            $s = $raw.Substring(4); if ($s.EndsWith([string][char]9, $script:WikiOrd)) { $s = $s.Substring(0, $s.Length - 1) }
            $s = Get-WlUnq $s; $cur = $null
            if ($s.StartsWith('b/', $script:WikiOrd) -and $ix.ContainsKey($s.Substring(2))) { $cur = $ix[$s.Substring(2)] }
            continue
        }
        if ($raw.StartsWith('diff --git ', $script:WikiOrd)) { $cur = $null; $inold = 0; $innew = 0; continue }
        if ($raw.StartsWith('@@ -', $script:WikiOrd)) {
            $m = [regex]::Match($raw, '\A@@ -[0-9]+(,([0-9]+))? \+([0-9]+)(,([0-9]+))? @@'); if (-not $m.Success) { continue }
            $h++; $inold = 1; $innew = 1
            if ($m.Groups[2].Success) { $inold = [int]$m.Groups[2].Value }
            if ($m.Groups[5].Success) { $innew = [int]$m.Groups[5].Value }
            $ln = [int]$m.Groups[3].Value - 1
        }
    }
    foreach ($f in $pages) {
        if (Test-WlEq $f.St 'D') { continue }
        if ($f.New) { $h++; $r = Get-WlNewLines $f; for ($i = 0; $i -lt $r.L.Length; $i++) { $f.Added.Add([object[]]@(($i + 1 + $r.Off), $r.L[$i], $h)) } }
        Test-WlFile $f $quiet $task
    }
    foreach ($x in $script:WlHitList) {
        $t = $x.Text; if ($x.N -gt 1) { $t += ' (+' + (Get-WlPlural ($x.N - 1) 'more line' 'more lines') + ')' }
        Add-WlRow $x.Rank 'W' $x.Code $x.Cls $x.P $x.Line $t $x.Fix
    }
}
function Set-WlLimits {
    $script:WlXidx = Get-WlLimit 'wiki-page' '_INDEX.md' 'max_line' 200; $script:WlXact = Get-WlLimit 'wiki-page' 'active-project-context.md' 'max_line' 300
    $script:WlXlog = Get-WlLimit 'wiki-page' '_LOG.md' 'max_line' 500; $script:WlXpag = Get-WlLimit 'wiki-page' '*' 'max_line' 2000
}

# --- The whole wiki (the bash twin's _wl_whole_pages, _WL_AWK_WHOLE, _WL_AWK_LINKS) --------------------

function Get-WlNorm([string]$P) {
    $b = New-Object System.Collections.Generic.List[string]
    foreach ($a in $P.Split([char]47)) {
        if (($a.Length -eq 0) -or (Test-WlEq $a '.')) { continue }
        if ((Test-WlEq $a '..') -and ($b.Count -gt 0) -and -not (Test-WlEq $b[$b.Count - 1] '..')) { $b.RemoveAt($b.Count - 1); continue }
        $b.Add($a)
    }
    return [string]::Join('/', $b.ToArray())
}
function Get-WlPct([string]$S) {
    if ($S.IndexOf([char]37) -lt 0) { return $S }
    return [regex]::Replace($S, '%([0-9A-Fa-f]{2})', [Text.RegularExpressions.MatchEvaluator]{ param($m) $v = [Convert]::ToInt32($m.Groups[1].Value, 16); if ($v -gt 0) { [string][char]$v } else { '' } })
}
function Add-WlLink($F, [int]$Line, [string]$Shown, [string]$Path, [string]$State, [int]$Pos) {
    # link: one link; the first of a line (by position) says which page an index line lists
    $script:WlLinks.Add([pscustomobject]@{ Kind = $F.Kind; Rel = $F.Rel; Line = $Line; Shown = (Get-WlCut $Shown 120); Path = $Path; State = $State })
    $k = $F.Rel + [string][char]0 + $Line
    if (-not $script:WlFirst.ContainsKey($k) -or ($Pos -lt $script:WlFirst[$k][0])) { $t = '-'; if (Test-WlEq $State 'ok') { $t = $Path }; $script:WlFirst[$k] = [object[]]@($Pos, $t) }
}
function Add-WlLinksOf($F, [int]$Line, [string]$Raw) {
    $s = Get-WlNoCode (Remove-WikiCatalogComments $Raw)
    $i = $F.Rel.LastIndexOf([char]47); $d = ''; if ($i -ge 0) { $d = $F.Rel.Substring(0, $i) }
    $at = 0
    while (($i = $s.IndexOf('[[', $at, $script:WikiOrd)) -ge 0) {
        $j = $s.IndexOf(']]', $i + 2, $script:WikiOrd); if ($j -lt 0) { break }
        $t = $s.Substring($i + 2, $j - $i - 2); $at = $j + 2
        $m = [regex]::Match($t, '\\?[|#]'); if ($m.Success) { $t = $t.Substring(0, $m.Index) }
        $t = [WikiLookup]::Trim($t); if ($t.EndsWith('.md', $script:WikiOrd)) { $t = $t.Substring(0, $t.Length - 3) }
        if (($t.Length -eq 0) -or $script:WlRxExample.IsMatch($t) -or ($t -cmatch '\.[A-Za-z0-9]+\z')) { continue }
        if ((Test-WlEq $F.Kind 'active') -and ($script:WlOnDemand -ccontains $t) -and -not $script:WlSuf.ContainsKey($t)) { continue }
        $l = [WikiLookup]::AsciiLower($t); $sh = '[[' + $t + ']]'
        if ($script:WlSuf.ContainsKey($l)) { Add-WlLink $F $Line $sh $script:WlSuf[$l] 'ok' $i; continue }
        if ($t -cmatch '\A\.\.?/') {
            $l = Get-WlNorm ($d + '/' + $t)
            if ($l.StartsWith('../', $script:WikiOrd)) { Add-WlLink $F $Line $sh ($l + '.md') 'check' $i; continue }
            $l = [WikiLookup]::AsciiLower($l)
            if ($script:WlSuf.ContainsKey($l)) { Add-WlLink $F $Line $sh $script:WlSuf[$l] 'ok' $i; continue }
        }
        Add-WlLink $F $Line $sh $t 'miss' $i
    }
    $at = 0
    while (($i = $s.IndexOf('](', $at, $script:WikiOrd)) -ge 0) {
        $j = $s.IndexOf([char]41, $i + 2); if ($j -lt 0) { break }
        $t = [WikiLookup]::Trim($s.Substring($i + 2, $j - $i - 2)); $at = $j + 1
        if ($t.StartsWith('<', $script:WikiOrd)) { $t = $t.Substring(1); $g = $t.IndexOf([char]62); if ($g -ge 0) { $t = $t.Substring(0, $g) } }
        else { $g = $t.IndexOfAny([char[]]@([char]32, [char]9)); if ($g -ge 0) { $t = $t.Substring(0, $g) } }
        if (($t.Length -eq 0) -or $script:WlRxExample.IsMatch($t) -or ($t -cmatch '\A[A-Za-z][A-Za-z0-9+.-]*:') -or ($t -cmatch '\A[/#]')) { continue }
        $g = $t.IndexOfAny([char[]]@([char]63, [char]35)); if ($g -ge 0) { $t = $t.Substring(0, $g) }
        if (-not ($t -cmatch '[/.]') -or $t.EndsWith('/', $script:WikiOrd)) { continue }
        $l = Get-WlNorm ($d + '/' + (Get-WlPct $t)); $st = 'check'; if ($script:WlKnown.Contains($l)) { $st = 'ok' }
        Add-WlLink $F $Line $t $l $st $i
    }
}
function Add-WlInfo([int]$N, [string]$Code, [string]$Cls, $F, [int]$Line, [string]$Text, [string]$Fix) { Add-WlRow (100 + $N) 'I' $Code $Cls ($script:WlW + $F.Rel) $Line $Text $Fix }
function Get-WlMany([int]$N, [string]$List) { if ($N -gt 3) { return ($List + ', +' + ($N - 3) + ' more') }; return $List }
function Test-WlPage($F, $B) {
    # page: the whole-file checks of one page
    $k = $F.Kind; $idx = Test-WlEq $k 'index'; $act = Test-WlEq $k 'active'; $log = Test-WlEq $k 'log'; $srch = Test-WlEq $k 'search'; $reg = Test-WlEq $k 'reg'
    try { $r = Get-WlLines ([IO.File]::ReadAllBytes($F.Full)) } catch { return }
    $p = [WikiParse]::Parse($r.L); $n = $r.L.Length
    $sz = 0; $over = 0; $ov1 = 0; $art = 0; $art1 = 0; $dn = 0; $dn1 = 0; $at = 0; $at1 = 0; $sec = $false; $heads = 0; $bad = 0; $bad1 = 0; $arow = 0; $arow1 = 0; $dupn = 0; $dupl = ''; $first = ''; $newest = ''
    $c1 = New-WlMap; $lim = $script:WlXpag
    if ($idx) { $lim = $script:WlXidx } elseif ($act) { $lim = $script:WlXact } elseif ($log) { $lim = $script:WlXlog } elseif ($srch) { $lim = 0 }
    for ($i = 0; $i -lt $n; $i++) {
        $s = $r.L[$i]; $kd = $p.K[$i]; $ln = $i + 1 + $r.Off; $sz += $s.Length + 1
        if (($lim -gt 0) -and ($s.Length -gt $lim) -and -not (Test-WlEq $kd 'comment') -and -not $kd.StartsWith('fm', $script:WikiOrd) -and -not $s.StartsWith('>', $script:WikiOrd)) { if ($over -eq 0) { $ov1 = $ln }; $over++ }
        if ($log) {
            if ((Test-WlEq $kd 'heading') -and ($p.Lv[$i] -eq 2)) {
                $m = $script:WlRxLogDate.Match($s)
                if ($m.Success) {
                    $h = $m.Groups[1].Value
                    if (($first.Length -eq 0) -or ([string]::CompareOrdinal($h, $first) -lt 0)) { $first = $h }
                    if ($s.Substring($m.Length).StartsWith('lint | ', $script:WikiOrd) -and ($s.IndexOf('| Auto memory update', $script:WikiOrd) -lt 0) -and ([string]::CompareOrdinal($h, $newest) -gt 0)) { $newest = $h }
                }
            }
            continue
        }
        if ($act -and (Test-WlEq $kd 'fm') -and (Test-WlEq $p.Fk[$i] 'date_updated') -and ($p.Fv[$i].Length -ge 10) -and [WikiLookup]::IsDate($p.Fv[$i].Substring(0, 10)) -and -not $script:WlUpd) { $script:WlUpd = $p.Fv[$i].Substring(0, 10) }
        if ($idx) { foreach ($u in $script:WlArtDirs) { if (($s.IndexOf('artifacts/' + $u + '/', $script:WikiOrd) -ge 0) -or [regex]::IsMatch($s, 'artifacts/' + [regex]::Escape($u) + '[^A-Za-z0-9_-]') -or ($s.IndexOf('catalog ' + $u, $script:WikiOrd) -ge 0)) { [void]$script:WlArtSeen.Add($u) } } }
        $isHead = Test-WlEq $kd 'heading'
        if (-not $isHead -and -not (Test-WlEq $kd 'text')) { continue }
        if ($srch) {
            if (-not (Read-WlRow $s)) { continue }
            if ($script:WlSrArt) { if ($arow -eq 0) { $arow1 = $ln }; $arow++; continue }
            if ($script:WlSrN -ne 5) { if ($bad -eq 0) { $bad1 = $ln }; $bad++; continue }
            Add-WlCount $c1 $script:WlSrKey
            if ((Get-WlCount $c1 $script:WlSrKey) -eq 2) { $dupn++; if ($dupn -le 3) { if ($dupl.Length -gt 0) { $dupl += ', ' }; $dupl += Get-WlBound $script:WlSrKey 60 } }
            continue
        }
        if ($idx -or $act) { if ((Get-WlArts (Remove-WikiCatalogComments $s)).Length -gt 0) { if ($art -eq 0) { $art1 = $ln }; $art++; continue } }
        if ($act) {
            if ($isHead) { $sec = (($p.Lv[$i] -eq 2) -and $p.Tx[$i].StartsWith('Active Work', $script:WikiOrd)); if (($p.Lv[$i] -eq 2) -and $script:WlRxHead.IsMatch($p.Tx[$i])) { $heads++ } }
            if ($sec -and (Test-WlAt $s)) { if ($at -eq 0) { $at1 = $ln }; $at++ }
            if (Test-WlDone (Remove-WikiCatalogComments $s)) { if ($dn -eq 0) { $dn1 = $ln }; $dn++ }
        }
        Add-WlLinksOf $F $ln $s
        if ($idx -and (($s -cmatch '\A[ \t]*[-*+][ \t]') -or $s.StartsWith('[[', $script:WikiOrd))) { [void]$script:WlEntryLines.Add($F.Rel + [string][char]0 + $ln) }
    }
    if ($log) {
        if ((($newest.Length -eq 0) -and ($first.Length -gt 0) -and ([string]::CompareOrdinal($first, $script:WlCut30) -lt 0)) -or (($newest.Length -gt 0) -and ([string]::CompareOrdinal($newest, $script:WlCut30) -lt 0))) {
            $t = 'no lint entry in the log'; if ($newest.Length -gt 0) { $t = 'the last lint entry is from ' + $newest }
            Add-WlInfo 14 'W14' '-' $F 0 $t 'run the LINT operation of using-second-brain and record it'
        }
        return
    }
    $root = Test-WlEq $F.Rel '_INDEX.md'
    $bud = $B.Page; $lb = 0; $h = 'split it by topic, or move closed parts to a page under archive/'
    if ($idx) { $bud = $B.Sub; if ($root) { $bud = $B.Idx; $lb = $B.IdxLines }; $h = 'keep one short line per page; catalog index leaves the per-artifact lines out' }
    elseif ($act) { $bud = $B.Act; $lb = $B.ActLines; $h = 'revise it in place: what the whole team needs now; detail goes to topic pages and task records' }
    elseif ($srch) { $bud = $B.Search; $h = 'keep one row per curated page' }
    elseif ($reg) { $bud = 0 }
    if (($bud -gt 0) -and ($sz -gt $bud)) { Add-WlInfo 1 'W01' 'B' $F 0 ('the page is ' + $sz + ' B, over its ' + $bud + ' B budget') $h }
    if (($lb -gt 0) -and ($n -gt $lb)) { Add-WlInfo 2 'W02' 'B' $F 0 ('the page has ' + $n + ' lines, over its ' + $lb) $h }
    if ($over) { Add-WlInfo 3 'W03' 'B' $F $ov1 ((Get-WlPlural $over 'line is' 'lines are') + ' over ' + $lim + ' B') 'shorten them when you next revise the page' }
    if ($art) { Add-WlInfo 4 'W04' 'B' $F $art1 ((Get-WlPlural $art 'line links' 'lines link') + ' one artifact or session summary') 'add none; catalog specs, plans and summaries list them, and catalog index leaves them out' }
    if ($at) { Add-WlInfo 5 'W05' 'B' $F $at1 ('the per-developer section holds ' + (Get-WlPlural $at 'bullet' 'bullets')) 'a developer''s work belongs in task records and a focus file (task new, team focus)' }
    if ($dn) { Add-WlInfo 6 'W06' '-' $F $dn1 ((Get-WlPlural $dn 'completed item is' 'completed items are') + ' left in current state') 'drop them at the next revision: _LOG.md records what is done' }
    if ($arow) { Add-WlInfo 9 'W09' '-' $F $arow1 ((Get-WlPlural $arow 'row is' 'rows are') + ' for session summaries or artifacts') 'add none; catalog summaries --match "<terms>" finds them' }
    if ($bad) { Add-WlInfo 9 'W09' '-' $F $bad1 ((Get-WlPlural $bad 'row does' 'rows do') + ' not have 5 cells') 'Page | Type | Tags | Key Terms | Summary; write a pipe inside a cell as \|' }
    if ($dupn) { Add-WlInfo 9 'W09' '-' $F 0 ((Get-WlPlural $dupn 'page has' 'pages have') + ' more than one row: ' + (Get-WlMany $dupn $dupl)) 'keep the last row of each' }
    if (($sz -gt 262144) -and -not $reg) { Add-WlInfo 15 'W15' 'B' $F 0 ('the page is ' + $sz + ' B, too large to read whole') 'never read it whole: search and catalog index read it in parts' }
    if ($reg) {
        if ($sz -gt $B.Reg) { Add-WlInfo 16 'W16' '-' $F 0 ('the register is ' + $sz + ' B, over ' + $B.Reg + ' B') ('read it with entry ' + $F.Rel + ' --list and entry ' + $F.Rel + ' <ID>, never whole') }
        $e = [WikiEntryParse]::new($r); $cn = New-WlMap; $ids = ''; $dupn = 0
        for ($j = 0; $j -lt $e.EID.Count; $j++) {
            if (-not ($e.EID[$j] -cmatch '\A(AD|ADR|TD)-')) { continue }
            $u = [WikiEntryParse]::IdNorm($e.EID[$j]); Add-WlCount $cn $u
            if ((Get-WlCount $cn $u) -eq 2) { $dupn++; if ($dupn -le 3) { if ($ids.Length -gt 0) { $ids += ', ' }; $ids += $u } }
        }
        if ($dupn) { Add-WlInfo 10 'W10' '-' $F 0 ((Get-WlPlural $dupn 'ID names' 'IDs name') + ' more than one entry: ' + (Get-WlMany $dupn $ids)) ('renumber the newer one (entry ' + $F.Rel + ' --next-id prints a free ID); a heading that only details its entry starts with another word than the ID') }
    }
    if ($act -and ($heads -eq 0)) { Add-WlInfo 17 'W17' '-' $F 0 'none of the headings the digest reads by is there' 'use the template''s: ## Focus, ## Next, ## Risks & Blockers, ## Pointers' }
}
function Get-WlNames($Set) {
    $a = [string[]]@($Set); [Array]::Sort($a, [StringComparer]::Ordinal)
    $o = [string]::Join(', ', [string[]]@($a | Select-Object -First 3))
    if ($a.Length -gt 3) { $o += ', +' + ($a.Length - 3) + ' more' }
    return $o
}
function Invoke-WlWholePages {
    Set-WlLimits
    $b = [pscustomobject]@{ Idx = (Get-WlLimit 'wiki-page' '_INDEX.md' 'bytes' 8000); Sub = (Get-WlLimit 'wiki-page' 'index/*' 'bytes' 24000); Act = (Get-WlLimit 'wiki-page' 'active-project-context.md' 'bytes' 3000)
        Search = (Get-WlLimit 'wiki-page' '_SEARCH_INDEX.md' 'bytes' 24000); Page = (Get-WlLimit 'wiki-page' '*' 'bytes' 24000); Reg = (Get-WlLimit 'wiki-page' 'registers' 'bytes' 48000)
        IdxLines = (Get-WlLimit 'wiki-page' '_INDEX.md' 'lines' 0); ActLines = (Get-WlLimit 'wiki-page' 'active-project-context.md' 'lines' 0) }
    $script:WlCut30 = [DateTime]::UtcNow.AddDays(-30).ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
    $script:WlLinks = New-Object System.Collections.Generic.List[object]; $script:WlFirst = New-WlMap; $script:WlEntryLines = New-WlSet
    $script:WlSuf = New-WlMap; $script:WlKnown = New-WlSet; $script:WlArtSeen = New-WlSet; $script:WlUpd = ''
    $dirs = New-Object System.Collections.Generic.List[string]
    $ad = Get-WikiLookupArtifacts
    if ([IO.Directory]::Exists($ad)) {
        foreach ($d in (New-Object IO.DirectoryInfo $ad).GetDirectories()) {
            if ($d.Name.StartsWith('.', $script:WikiOrd) -or (([int]$d.Attributes -band [int][IO.FileAttributes]::ReparsePoint) -ne 0)) { continue }
            if (@($d.GetFileSystemInfos() | Where-Object { -not $_.Name.StartsWith('.', $script:WikiOrd) }).Count -gt 0) { $dirs.Add((Get-WlBytes $d.Name)) }
        }
    }
    $script:WlArtDirs = $dirs.ToArray()
    $dir = (Get-WikiLookupSlash $script:WikiDir).TrimEnd('/') + '/'
    $files = New-Object System.Collections.Generic.List[object]; $hasIndex = $false
    foreach ($f in (Get-WikiLookupMdFiles $script:WikiDir -Deep)) {
        $rel = Get-WlBytes $f.Substring($dir.Length)
        $files.Add([pscustomobject]@{ Full = $f; Rel = $rel; Kind = (Get-WlKind $rel) }); [void]$script:WlKnown.Add($rel)
        if (Test-WlEq $rel '_INDEX.md') { $hasIndex = $true }
        $s = [WikiLookup]::AsciiLower($rel); if ($s.EndsWith('.md', $script:WikiOrd)) { $s = $s.Substring(0, $s.Length - 3) }
        while ($true) { if (-not $script:WlSuf.ContainsKey($s)) { $script:WlSuf[$s] = $rel }; $i = $s.IndexOf([char]47); if ($i -lt 0) { break }; $s = $s.Substring($i + 1) }
    }
    foreach ($f in $files) { if (@('index', 'active', 'search', 'log', 'reg', 'page') -ccontains $f.Kind) { Test-WlPage $f $b } }
    # the links: what is on disk, then W08, W11 and W12
    $disk = New-WlMap; $listed = New-WlSet; $inb = New-WlSet; $broken = New-Object System.Collections.Generic.List[object]; $bix = New-WlMap
    foreach ($l in $script:WlLinks) {
        $st = $l.State
        if (Test-WlEq $st 'check') {
            if (-not $disk.ContainsKey($l.Path)) { $x = $script:WikiDir + '/' + (Get-WlText $l.Path); $disk[$l.Path] = ([IO.File]::Exists($x) -or [IO.Directory]::Exists($x)) }
            $st = 'miss'; if ($disk[$l.Path]) { $st = 'ok' }
        }
        if (Test-WlEq $st 'ok') { if (-not (Test-WlEq $l.Path $l.Rel)) { [void]$inb.Add($l.Path) }; if (Test-WlEq $l.Kind 'index') { [void]$listed.Add($l.Path) }; continue }
        if (-not $bix.ContainsKey($l.Rel)) { $x = [pscustomobject]@{ Rel = $l.Rel; Line = $l.Line; Names = (New-WlSet); Index = (Test-WlEq $l.Kind 'index') }; $bix[$l.Rel] = $x; $broken.Add($x) }
        [void]$bix[$l.Rel].Names.Add($l.Shown)
    }
    $c = New-WlMap; $twice = New-WlSet
    foreach ($k in $script:WlEntryLines) { if ($script:WlFirst.ContainsKey($k) -and -not (Test-WlEq $script:WlFirst[$k][1] '-')) { $t = [string]$script:WlFirst[$k][1]; Add-WlCount $c $t; if ((Get-WlCount $c $t) -eq 2) { [void]$twice.Add($t) } } }
    $ixp = $script:WlW + '_INDEX.md'
    if ($twice.Count) { Add-WlRow 108 'I' 'W08' '-' $ixp 0 ((Get-WlPlural $twice.Count 'page is' 'pages are') + ' listed by more than one line: ' + (Get-WlNames $twice)) 'keep one line per page' }
    foreach ($x in $broken) {
        if ($x.Index) { Add-WlRow 111 'I' 'W11' '-' ($script:WlW + $x.Rel) $x.Line ((Get-WlPlural $x.Names.Count 'link names' 'links name') + ' a page or file that is not there: ' + (Get-WlNames $x.Names)) 'drop the line, or correct the name' }
        else { Add-WlRow 112 'I' 'W12' '-' ($script:WlW + $x.Rel) $x.Line ((Get-WlPlural $x.Names.Count 'link' 'links') + ' to a page or file that is not there: ' + (Get-WlNames $x.Names)) 'correct the name, or drop the link' }
    }
    if ($hasIndex) {
        $un = New-WlSet; $no = 0
        foreach ($f in $files) {
            if (-not (@('reg', 'page', 'active') -ccontains $f.Kind) -or $listed.Contains($f.Rel)) { continue }
            [void]$un.Add($f.Rel); $lone = -not $inb.Contains($f.Rel); if ($lone) { $no++ }
            if (Test-WlEq $f.Rel $script:WlSel) { $t = 'no line of _INDEX.md lists this page'; if ($lone) { $t += ', and no page links it' }; Add-WlRow 111 'I' 'W11' '-' ($script:WlW + $f.Rel) 0 $t 'add one line for it to _INDEX.md' }
        }
        if ($un.Count) { $t = ''; if ($no) { $t = ' (' + $no + ' linked from nowhere)' }; Add-WlRow 111 'I' 'W11' '-' $ixp 0 ((Get-WlPlural $un.Count 'page has' 'pages have') + ' no line here' + $t + ': ' + (Get-WlNames $un)) 'add one line per page' }
        $na = New-WlSet; foreach ($u in $script:WlArtDirs) { if (-not $script:WlArtSeen.Contains($u)) { [void]$na.Add($u) } }
        if ($na.Count) { Add-WlRow 111 'I' 'W11' '-' $ixp 0 ((Get-WlPlural $na.Count 'artifacts folder is' 'artifacts folders are') + ' not named here: ' + (Get-WlNames $na)) 'add one line per folder under Collections' }
    }
    # W07
    if ($script:WlUpd -and ([string]::CompareOrdinal($script:WlUpd, $script:WlCut30) -lt 0) -and (Initialize-WikiWorkTree) -and (Find-WikiHeadBase) -and $script:WikiFirstBase) {
        $g = Invoke-WikiTopGit @('rev-list', '--count', '--first-parent', '--merges', ('--since=' + $script:WlUpd), $script:WikiFirstBase)
        if (($g.ExitCode -eq 0) -and ($g.Out -cmatch '\A[0-9]+\z') -and -not (Test-WlEq $g.Out '0')) {
            Add-WlRow 107 'I' 'W07' '-' ($script:WlW + 'active-project-context.md') 0 ('last revised ' + $script:WlUpd + '; ' + $g.Out + ' merges into the base since') 'nothing when it still holds; else revise it in place at the next finish'
        }
    }
}

# --- The record checks, through Git Bash -----------------------------------------------------------------

function Read-WlRecordRows {
    # lint --record-rows of the bash twin, its stdout read; its rows are sanitized already
    $bash = Get-GitBash
    if (-not $bash) { $script:WlFailed = $true; $script:WlErr.Add('sumela-wiki: lint failed to run (the task-record checks: they run through Git Bash, and there is none here: ' + $script:WikiGitBashWhy + ')'); return }
    $list = New-Object System.Collections.Generic.List[string]
    $list.Add([IO.Path]::Combine($script:WikiToolDir, 'sumela-wiki.sh').Replace('\', '/')); $list.Add('-C'); $list.Add((Get-WikiLookupSlash $script:WikiRoot)); $list.Add('lint'); $list.Add('--record-rows')
    if (Test-WlEq $script:WlMode 'file') { $list.Add('--file'); $list.Add((Get-WikiLookupSlash $script:WikiDir).TrimEnd('/') + '/' + (Get-WlText $script:WlSel)) } elseif (-not (Test-WlEq $script:WlMode 'whole')) { $list.Add('--' + $script:WlMode) }
    if ($script:WlNoBudget) { $list.Add('--no-budget') }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $bash; $psi.UseShellExecute = $false; $psi.WorkingDirectory = (Get-Location -PSProvider FileSystem).ProviderPath
    $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = $script:WikiUtf8; $psi.StandardErrorEncoding = $script:WikiUtf8
    # Windows: every argument in double quotes (a path cannot hold one), as Invoke-WikiBash does
    if ($script:WikiOnWindows) { $psi.Arguments = [string]::Join(' ', @($list | ForEach-Object { '"' + $_ + '"' })) } else { foreach ($a in $list) { $psi.ArgumentList.Add($a) } }
    if ($script:WikiGitBashExtraPath) { $psi.EnvironmentVariables['PATH'] = $script:WikiGitBashExtraPath + [IO.Path]::PathSeparator + $psi.EnvironmentVariables['PATH'] }
    $p = [Diagnostics.Process]::Start($psi)
    try {
        $p.StandardInput.Close(); $o = $p.StandardOutput.ReadToEndAsync(); $e = $p.StandardError.ReadToEndAsync(); $p.WaitForExit()
        foreach ($l in $o.Result.Split([char]10)) {
            $f = $l.Split([char]9); if ($f.Length -ne 8) { continue }
            $script:WlSafe.Add([object[]]@([int]$f[0], $f[1], $f[2], $f[3], $f[4], [int]$f[5], $f[6], $f[7]))
        }
        foreach ($l in $e.Result.Split([char]10)) {
            if ($l.Length -eq 0) { continue }
            if ($l.StartsWith('sumela-wiki: lint failed to run (', $script:WikiOrd)) { $script:WlFailed = $true; $script:WlErr.Add($l) }
            elseif (-not $l.StartsWith('sumela-wiki: lint --', $script:WikiOrd)) { $script:WlErr.Add($l) }     # that one is said here already
        }
    } finally { $p.Dispose() }
}

# --- The output ----------------------------------------------------------------------------------------

function Get-WlSafe([string]$S, [int]$W) {
    $u = ConvertTo-WtSan (Get-WlText $S.Replace([string][char]9, [string][char]1).Replace([string][char]10, [string][char]1))
    $b = $script:WikiUtf8.GetBytes($u)
    if ($b.Length -le $W) { return $u }
    return ($script:WikiUtf8.GetString((Get-WikiUtf8Cut $b $W)) + '...')
}
function Get-WlHow {
    # _wl_how: the closing line; the .sh in both twins, as task show --payload names the tool
    $t = (Get-WikiLookupSlash $script:WikiToolDir).TrimEnd('/') + '/sumela-wiki.sh'
    if ($script:WikiTop -and (Test-WlEq (Get-WikiLookupSlash $script:WikiToolRoot).TrimEnd('/') (Get-WikiLookupSlash $script:WikiRoot).TrimEnd('/'))) { $t = $script:WikiPrefix + '.sumela/skills/using-second-brain/scripts/sumela-wiki.sh' }
    $t = ConvertTo-WtSan $t
    if (-not ($t -cmatch '\A[A-Za-z0-9_./:@%+=,-]+\z')) { $t = "'" + $t.Replace("'", "'\''") + "'" }
    if ($script:WikiTop -and $script:WikiPrefix) {
        $c = ConvertTo-WtSan $script:WikiPrefix.TrimEnd('/')
        if (-not ($c -cmatch '\A[A-Za-z0-9_./:@%+=,-]+\z')) { $c = "'" + $c.Replace("'", "'\''") + "'" }
        $t += ' -C ' + $c
    }
    return ('run the commands above from the top of the work tree; task, team, entry, catalog, search and lint are: bash ' + $t + ' <command>')
}
function Get-WlRowKey($R) {
    # the order of the bash twin's sort, as one ordinal key
    $sep = [string][char]1
    return ($R[0].ToString('D6') + $sep + [WikiLookup]::ByteKey($R[4]) + $sep + $R[5].ToString('D10') + $sep + $R[2] + $sep + [WikiLookup]::ByteKey($R[6]) + $sep + [WikiLookup]::ByteKey($R[7]))
}
function Write-WlFindings {
    # _wl_print; returns $true when --strict finds what it stops at
    $only = ''; if (Test-WlEq $script:WlMode 'file') { $only = $script:WlW + $script:WlSel }
    foreach ($r in $script:WlRows) {
        if ($script:WlNoBudget -and (Test-WlEq $r[3] 'B')) { continue }
        if ($only -and -not (Test-WlEq $r[4] $only)) { continue }
        $script:WlSafe.Add([object[]]@($r[0], $r[1], $r[2], $r[3], (Get-WlSafe $r[4] 200), $r[5], (Get-WlSafe $r[6] 300), (Get-WlSafe $r[7] 700)))
    }
    $rows = $script:WlSafe.ToArray(); $keys = New-Object string[] $rows.Length
    for ($i = 0; $i -lt $rows.Length; $i++) { $keys[$i] = Get-WlRowKey $rows[$i] }
    [Array]::Sort([Array]$keys, [Array]$rows, [Collections.IComparer][StringComparer]::Ordinal)
    $nokey = $false; $n = 0; $cnt = New-WlMap; $sb = New-Object Text.StringBuilder; $strict = 0
    $cap = 60; if (Test-WlEq $script:WlMode 'staged') { $cap = 10 }; if ($script:WlAll) { $cap = 999999 }
    $whole = ((Test-WlEq $script:WlMode 'whole') -or (Test-WlEq $script:WlMode 'file'))
    foreach ($r in $rows) {
        if (Test-WlEq $r[1] 'N') { $nokey = $true; continue }
        $n++; Add-WlCount $cnt $r[2]
        if ($whole) { if ($r[2] -cmatch '\A(W0[1-5]|W15)\z') { $strict++ } } elseif (-not (Test-WlEq $r[3] 'A')) { $strict++ }
        if ($n -gt $cap) { continue }
        [void]$sb.Append($r[2]); if (Test-WlEq $r[1] 'I') { [void]$sb.Append(' (info)') }
        [void]$sb.Append(' ').Append($r[4]); if ($r[5] -gt 0) { [void]$sb.Append(':').Append($r[5]) }
        [void]$sb.Append(': ').Append($r[6]).Append($script:WlDash).Append($r[7]).Append([char]10)
    }
    if ($n -gt $cap) {
        $more = 'the same command with --all lists them'; if (Test-WlEq $script:WlMode 'staged') { $more = 'lint --staged --all lists them before the commit, lint --branch --all after it' }
        [void]$sb.Append('+' + ($n - $cap) + ' more ' + [string][char]0x2014 + ' ' + $more).Append([char]10)
    }
    if ($n -gt 0) { [void]$sb.Append((Get-WlHow)).Append([char]10) }
    $codes = [string[]]@($cnt.Keys); [Array]::Sort($codes, [StringComparer]::Ordinal)
    $all = [string]::Join(' ', @($codes | ForEach-Object { $_ + '=' + $cnt[$_] })); if ($all.Length -eq 0) { $all = '-' }
    # by count, then by number: an insertion sort, stable as the bash twin's
    for ($i = 1; $i -lt $codes.Length; $i++) { $v = $codes[$i]; $j = $i - 1; while (($j -ge 0) -and ([int]$cnt[$codes[$j]] -lt [int]$cnt[$v])) { $codes[$j + 1] = $codes[$j]; $j-- }; $codes[$j + 1] = $v }
    $sum = 'lint'; if (-not (Test-WlEq $script:WlMode 'whole')) { $sum += ' --' + $script:WlMode }
    if ($n -eq 0) { $sum += ': clean' }
    else {
        $sum += ': ' + (Get-WlPlural $n 'finding' 'findings') + ' (' + [string]::Join(', ', @($codes | Select-Object -First 3 | ForEach-Object { $_ + ' ' + $cnt[$_] }))
        if ($codes.Length -gt 3) { $sum += ', +' + (Get-WlPlural ($codes.Length - 3) 'code' 'codes') }
        $sum += ')'
    }
    if ($nokey) { $sum += '; W20 off: no dev key' }
    if ($script:WlSummary) { Write-WikiOut ($sum + $script:WikiLf) } elseif ($sb.Length -gt 0) { Write-WikiOut $sb.ToString() }
    if ((Test-WlEq $script:WlMode 'whole') -and -not $script:WlNoBudget -and -not $script:WlFailed) { Save-WlRun $n $all $sum }
    return ($script:WlStrict -and ($strict -gt 0))
}
function Save-WlRun([int]$N, [string]$Codes, [string]$Sum) {
    # _wl_record_run: a cache that cannot be written is skipped
    if (-not (Initialize-WikiWorkTree)) { return }
    $g = Invoke-WikiTopGit @('rev-parse', '--absolute-git-dir')
    if (($g.ExitCode -ne 0) -or -not (Test-WikiAbsolute $g.Out)) { return }
    $d = $g.Out + '/sumela-wiki'
    try {
        if ($null -ne (Get-WikiLinkTarget $d)) { return }
        [void][IO.Directory]::CreateDirectory($d)
        $t = $script:WikiTab
        $now = [DateTime]::UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", [Globalization.CultureInfo]::InvariantCulture)
        [void](Write-WikiLf ($d + '/lint-last.tsv') ('sumela-lint' + $t + '1' + $t + $now + $t + $N + $t + $Codes + $t + $Sum + $script:WikiLf))
    } catch { }
}

# --- Entry point ---------------------------------------------------------------------------------------

function Set-WlFileArg([string]$F) {
    # _wl_file_arg
    $wd = ''; if ([IO.Directory]::Exists($script:WikiDir)) { $wd = (Get-WikiLookupSlash (Resolve-WikiPhysical $script:WikiDir)).TrimEnd('/') }
    if (-not $wd) { Exit-WikiRefuse ('lint --file: no wiki directory (' + (ConvertTo-WikiSafe $script:WikiRel) + ')') }
    $p = $F.Replace('\', '/')
    foreach ($b in @((Get-Location -PSProvider FileSystem).ProviderPath, $script:WikiRoot, $script:WikiDir)) {
        $c = $p; if (-not (Test-WikiAbsolute $p)) { $c = (Get-WikiLookupSlash $b).TrimEnd('/') + '/' + $p }
        if (-not (Test-WikiRegularFile $c)) { continue }
        $i = $c.LastIndexOf([char]47)
        $d = (Get-WikiLookupSlash (Resolve-WikiPhysical $c.Substring(0, $i + 1))).TrimEnd('/')
        $x = $d + $c.Substring($i)
        if (-not $x.StartsWith($wd + '/', $script:WikiOrd) -or -not $x.EndsWith('.md', $script:WikiOrd)) { continue }
        $script:WlSel = Get-WlBytes $x.Substring($wd.Length + 1); return
    }
    Exit-WikiRefuse ('lint --file: ' + (ConvertTo-WikiSafe $F) + ' is no page of the wiki (' + (ConvertTo-WikiSafe $script:WikiRel) + ')')
}
function Invoke-WikiLint([string[]]$Arguments) {
    $a = @($Arguments); $script:WlMode = ''; $script:WlSummary = $false; $script:WlStrict = $false; $script:WlNoBudget = $false; $script:WlAll = $false; $script:WlSel = ''
    $new = $false; $file = ''; $range = ''; $k = 0
    while ($k -lt $a.Count) {
        $o = [string]$a[$k]; $k++
        if (@('--staged', '--changed', '--branch', '--merges', '--file') -ccontains $o) {
            if ($script:WlMode) { Exit-WikiUsage $script:WlUsage }
            $script:WlMode = $o.Substring(2)
            if (Test-WlEq $o '--merges') {
                if (($k -ge $a.Count) -or ([string]$a[$k]).Length -eq 0) { Exit-WikiUsage 'lint: --merges needs a revision range (ORIG_HEAD..HEAD)' }
                $range = [string]$a[$k]; $k++
                if ($range -cmatch '\A-|[\x01-\x1F\x7F]') { Exit-WikiUsage 'lint: --merges takes a revision range (ORIG_HEAD..HEAD)' }
            } elseif (Test-WlEq $o '--file') {
                if (($k -ge $a.Count) -or ([string]$a[$k]).Length -eq 0) { Exit-WikiUsage 'lint: --file needs a path' }
                $file = [string]$a[$k]; $k++
            }
        }
        elseif (Test-WlEq $o '--summary') { $script:WlSummary = $true }
        elseif (Test-WlEq $o '--strict') { $script:WlStrict = $true }
        elseif (Test-WlEq $o '--new-only') { $new = $true }
        elseif (Test-WlEq $o '--no-budget') { $script:WlNoBudget = $true }
        elseif (Test-WlEq $o '--all') { $script:WlAll = $true }
        else { Exit-WikiUsage ("lint: unknown argument '" + (ConvertTo-WikiSafe $o) + "'; " + $script:WlUsage) }
    }
    if ($new) {
        if (-not $script:WlStrict) { Exit-WikiUsage 'lint: --new-only goes with --strict' }
        if (-not $script:WlMode) { $script:WlMode = 'branch' }
        elseif (-not (@('staged', 'changed', 'branch') -ccontains $script:WlMode)) { Exit-WikiUsage 'lint: --strict --new-only takes a diff mode (--branch, --staged or --changed)' }
    }
    if (-not $script:WlMode) { $script:WlMode = 'whole' }
    if (Test-WlEq $script:WlMode 'file') { Set-WlFileArg $file }
    $script:WlErr = New-Object System.Collections.Generic.List[string]; $script:WlRows = New-Object System.Collections.Generic.List[object]; $script:WlSafe = New-Object System.Collections.Generic.List[object]
    $script:WlTab = New-Object System.Collections.Generic.List[object]; $script:WlHits = New-WlMap; $script:WlHitList = New-Object System.Collections.Generic.List[object]
    $script:WlBusy = $false; $script:WlLand = ''; $script:WlBlind = $false; $script:WlFailed = $false; $script:WlGone = New-WlMap; $script:WlBranch = ''
    $script:WlToday = [DateTime]::UtcNow.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
    $script:WlSump = ''
    if ($script:WikiSummariesRel.StartsWith($script:WikiRel + '/', $script:WikiOrd) -and ($script:WikiSummariesRel.Length -gt $script:WikiRel.Length + 1)) { $script:WlSump = Get-WlBytes ($script:WikiSummariesRel.Substring($script:WikiRel.Length + 1) + '/') }
    $stop = $false; $why = ''
    try {
        [Environment]::SetEnvironmentVariable('GIT_OPTIONAL_LOCKS', '0')
        if (Test-WlEq $script:WlMode 'merges') {
            if (-not (Get-GitBash)) { Exit-WikiInternal ('--merges runs through Git Bash, and there is none here: ' + $script:WikiGitBashWhy) }
            return (Invoke-WikiBash (@('lint') + $a))
        }
        [void](Initialize-WikiWorkTree)
        $script:WlW = Get-WlBytes ($script:WikiRel + '/'); if ($script:WikiTopRel) { $script:WlW = Get-WlBytes ($script:WikiTopRel + '/') }
        if ((Test-WlEq $script:WlMode 'whole') -or (Test-WlEq $script:WlMode 'file')) {
            if (-not [IO.Directory]::Exists($script:WikiDir)) { if ($script:WlSummary) { Write-WikiOut ('lint: no wiki' + $script:WikiLf) }; return 0 }
            Import-WikiBudgets
            try { Invoke-WlWholePages } catch { Add-WlFailure 'page' $_ }
            if ([IO.Directory]::Exists($script:WikiDir + '/_tasks') -or [IO.Directory]::Exists($script:WikiDir + '/_team')) { Read-WlRecordRows }
        } else {
            if (-not (Read-WlDiff)) {
                if ($script:WlSummary) { Write-WikiOut ('lint --' + $script:WlMode + ': clean' + $script:WikiLf) }
                if (-not (Test-WlEq $script:WlMode 'staged')) { foreach ($l in $script:WlErr) { Write-WikiErrRaw $l } }
                if ($script:WlStrict -and $script:WlBlind) { return 1 }
                return 0
            }
            try { Invoke-WlDiffPages } catch { Add-WlFailure 'page' $_ }
            if (-not $script:WlBusy -and (@($script:WlTab | Where-Object { (Test-WlEq $_.Kind 'rec') -or (Test-WlEq $_.Kind 'focus') }).Count -gt 0)) { Read-WlRecordRows }
        }
        $stop = Write-WlFindings
        if ($script:WlFailed) { $why = [string]($script:WlErr | Where-Object { $_.StartsWith('sumela-wiki: lint failed to run (', $script:WikiOrd) } | Select-Object -First 1) }
    } catch {
        $why = 'sumela-wiki: lint failed to run (' + (Get-WlWhy $_) + ')'
    }
    if ($why) { Write-WikiErrRaw (ConvertTo-WikiSafe $why); if ($script:WlStrict) { return 1 }; return 0 }
    if (-not (Test-WlEq $script:WlMode 'staged')) { foreach ($l in $script:WlErr) { Write-WikiErrRaw $l } }
    if ($stop -or ($script:WlStrict -and $script:WlBlind)) { return 1 }
    return 0
}
function Get-WlWhy($E) { $t = [string]$E.Exception.Message; if ($t.Length -gt 300) { $t = $t.Substring(0, 300) }; return $t }
function Add-WlFailure([string]$Group, $E) { $script:WlFailed = $true; $script:WlErr.Add('sumela-wiki: lint failed to run (the ' + $Group + ' checks: ' + (Get-WlWhy $E) + ')') }
