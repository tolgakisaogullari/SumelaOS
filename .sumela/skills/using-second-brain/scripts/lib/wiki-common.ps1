# lib/wiki-common.ps1 - what every sumela-wiki.ps1 subcommand shares (R1-16). Dot-source it (the
# dispatcher does, at script scope):
#   . (Join-Path $PSScriptRoot 'lib/wiki-common.ps1')
#
# The PowerShell twin of lib/wiki-common.sh, which holds the full contract; the names map as
# below. Windows PowerShell 5.1 and pwsh 7. Culture-independent: the dispatcher runs under the
# invariant culture [RU-M2], and strings are compared ordinally ([string]::Equals with Ordinal,
# -ceq/-cne, never -eq, -like or -match). Output is written as UTF-8 bytes with LF line ends
# straight to the standard streams (Write-WikiOut, Write-WikiErr), never through Write-Output or
# Write-Host, so it is byte for byte what the bash twin prints. Keep this file ASCII-only:
# Windows PowerShell 5.1 reads a script without a BOM as ANSI; non-ASCII text is built from
# char codes.
#
#   variables (script scope)  $WikiTool, $WikiToolDir, $WikiToolRoot, $WikiSub (the dispatcher);
#                             $WikiRoot, $WikiRel, $WikiDir, $WikiSummariesRel, $WikiSummariesDir,
#                             $WikiState (Initialize-WikiAnchor) - as WIKI_* in bash
#   Write-WikiOut <text>      stdout, UTF-8, the text as given (end lines with "`n")
#   Write-WikiErr <text>      "sumela-wiki: <text>" and LF on stderr          (wiki_err)
#   Exit-WikiUsage, Exit-WikiRefuse, Exit-WikiInternal
#                             exit 2, 3, 1 as usage_error, refuse, internal_error
#   Initialize-WikiAnchor [<dir>]                                             (wiki_anchor)
#   ConvertTo-WikiLf <text>   each line without a trailing CR, LF ends        (strip_cr)
#   Read-WikiLines <path>     the file's lines, CRs stripped                  (strip_cr)
#   Get-WikiUtf8Cut <bytes> <max>                                             (utf8_cut)
#   Get-WikiCapSection <path> <cap> <hint>  -> bytes                          (cap_section)
#   Write-WikiLf <path> <text>                                                (write_lf)
#   Get-WikiMissingLines <path> <lines>, Test-WikiReread <path> <lines>       (wiki_reread_check)
#   Write-WikiVerified <path> <text> <lines>                                  (write_verified)
#   Import-WikiBudgets; Get-WikiBudget <kind> <key> [bytes|lines|max_line]    (wiki_budgets_load, wiki_budget)
#   Write-WikiNotice <code> <text>                                            (wiki_notice)
#   Invoke-WikiGit <dir> <args> [-Literal]   git with UTF-8 output and a hook's GIT_* cleared
#   Get-GitBash [-ExecPath <p>]   the bash that a subcommand which changes files runs under
#   Invoke-WikiBash <args>    runs sumela-wiki.sh with it: -C <install read> <args>; returns its exit
#
# Get-GitBash [RU-I9]. On Windows: <git --exec-path>/../../../bin/bash.exe, else
# .../usr/bin/bash.exe, and nothing else. git --exec-path is <install>/mingw64/libexec/git-core
# (or the clangarm64 or mingw32 equivalent), so three levels up is the Git for Windows install
# (a PortableGit or MinGit directory has the same layout); two levels up is <install>/mingw64,
# which has no bash. Never bash from PATH: on Windows that may be WSL's. Returns $null when there
# is none, and $script:WikiGitBashWhy says where it looked. -ExecPath <p> takes <p> as git's
# answer (on any platform, for tests). Outside Windows there is no WSL to mistake for it, and
# no Git for Windows: there it is bash from PATH.

$script:WikiUtf8 = New-Object System.Text.UTF8Encoding $false
$script:WikiOrd = [StringComparison]::Ordinal
$script:WikiOnWindows = ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT)
$script:WikiTab = [string][char]9
$script:WikiLf = [string][char]10
$script:WikiEmDash = [string][char]0x2014
$script:WikiGitBashWhy = ''
$script:WikiGitBashExtraPath = ''
$script:WikiBudgets = $null
$script:WikiRT = $null

# --- Output and exits ----------------------------------------------------------------------

function Write-WikiBytes([byte[]]$Bytes, [switch]$Err) {
    if ($null -eq $Bytes -or $Bytes.Length -eq 0) { return }
    if ($Err) { $s = [Console]::OpenStandardError() } else { $s = [Console]::OpenStandardOutput() }
    $s.Write($Bytes, 0, $Bytes.Length)
    $s.Flush()
}
function Write-WikiOut([string]$Text) { Write-WikiBytes ($script:WikiUtf8.GetBytes($Text)) }
function Write-WikiErrRaw([string]$Text) { Write-WikiBytes ($script:WikiUtf8.GetBytes($Text + $script:WikiLf)) -Err }
function Write-WikiErr([string]$Text) { Write-WikiErrRaw ('sumela-wiki: ' + $Text) }
function Exit-WikiUsage([string]$Text) { Write-WikiErr $Text; exit 2 }
function Exit-WikiRefuse([string]$Text) { Write-WikiErr $Text; exit 3 }
function Exit-WikiInternal([string]$Reason) {
    $sub = 'sumela-wiki'
    if ($script:WikiSub) { $sub = $script:WikiSub }
    Write-WikiErrRaw ('sumela-wiki: ' + $sub + ' failed to run (' + $Reason + ')')
    exit 1
}

function Get-WikiRT {
    # This run's temporary directory, made once; the dispatcher removes it.
    if ($script:WikiRT -and [IO.Directory]::Exists($script:WikiRT)) { return $script:WikiRT }
    $d = [IO.Path]::Combine([IO.Path]::GetTempPath(), 'sumela-wiki.' + [IO.Path]::GetRandomFileName())
    try { [void][IO.Directory]::CreateDirectory($d) } catch { Exit-WikiInternal ('cannot create a temporary directory: ' + $_.Exception.Message) }
    $script:WikiRT = $d
    return $d
}

# --- Anchoring -------------------------------------------------------------------------------

function ConvertTo-WikiRel([string]$Path) {
    # A leading ./ (any number), doubled slashes and a trailing / dropped (wiki_norm_rel).
    $p = $Path
    while ($p.StartsWith('./', $script:WikiOrd)) { $p = $p.Substring(2) }
    while ($p.IndexOf('//', $script:WikiOrd) -ge 0) { $p = $p.Replace('//', '/') }
    while ($p.Length -gt 1 -and $p.EndsWith('/', $script:WikiOrd)) { $p = $p.Substring(0, $p.Length - 1) }
    return $p
}

function Test-WikiBadRel([string]$Rel) {
    $w = '/' + $Rel + '/'
    return ([string]::Equals($w, '//', $script:WikiOrd) -or [string]::Equals($w, '///', $script:WikiOrd) -or
        [string]::Equals($w, '/./', $script:WikiOrd) -or ($w.IndexOf('/../', $script:WikiOrd) -ge 0))
}

function Test-WikiAbsolute([string]$Path) {
    return ($Path.StartsWith('/', $script:WikiOrd) -or ($Path -cmatch '^[A-Za-z]:/'))
}

function Initialize-WikiAnchor([string]$Dir) {
    $here = (Get-Location -PSProvider FileSystem).ProviderPath
    $d = $Dir
    if (-not $d) { $d = $here }
    elseif (-not [IO.Path]::IsPathRooted($d)) { $d = [IO.Path]::Combine($here, $d) }
    if (-not [IO.Directory]::Exists($d)) { Exit-WikiRefuse ('no such directory: ' + $Dir) }
    $start = [IO.Path]::GetFullPath($d).TrimEnd('\', '/')
    if ($start.Length -eq 0 -or $start -cmatch '^[A-Za-z]:\z') { $start += [string][IO.Path]::DirectorySeparatorChar }
    $p = $start
    while (-not [IO.Directory]::Exists([IO.Path]::Combine($p, '.sumela'))) {
        $parent = [IO.Path]::GetDirectoryName($p)
        if ([string]::IsNullOrEmpty($parent) -or [string]::Equals($parent, $p, $script:WikiOrd)) {
            Exit-WikiRefuse ('no SumelaOS install (.sumela/) at or above ' + $start)
        }
        $p = $parent
    }
    $script:WikiRoot = $p
    $raw = [string]$env:WIKI_PATH
    if (-not $raw) { $raw = 'docs/second-brain/wiki' }
    $rel = ConvertTo-WikiRel $raw
    if (Test-WikiBadRel $rel) { Exit-WikiRefuse ("WIKI_PATH must name the wiki directory, not '" + [string]$env:WIKI_PATH + "'") }
    $script:WikiRel = $rel
    if (Test-WikiAbsolute $rel) { $script:WikiDir = $rel } else { $script:WikiDir = [IO.Path]::Combine($p, $rel) }
    $raw = [string]$env:SUMELA_SUMMARIES_DIR
    if (-not $raw) { $raw = $rel + '/session-summaries' }
    $rel = ConvertTo-WikiRel $raw
    if (Test-WikiBadRel $rel) { Exit-WikiRefuse ("SUMELA_SUMMARIES_DIR must name the summaries directory, not '" + [string]$env:SUMELA_SUMMARIES_DIR + "'") }
    $script:WikiSummariesRel = $rel
    if (Test-WikiAbsolute $rel) { $script:WikiSummariesDir = $rel } else { $script:WikiSummariesDir = [IO.Path]::Combine($p, $rel) }
    $script:WikiState = [IO.Path]::Combine($p, '.sumela/.wiki')
}

# --- Text: CRLF in, LF out, bounded output ------------------------------------------------------

function ConvertTo-WikiLf([string]$Text) {
    # As awk '{ sub(/\r$/, ""); print }': every line without a trailing CR, each ended by LF.
    if ([string]::IsNullOrEmpty($Text)) { return '' }
    $parts = $Text.Split([char]10)
    $n = $parts.Length
    if ($Text.EndsWith($script:WikiLf, $script:WikiOrd)) { $n-- }
    $sb = New-Object System.Text.StringBuilder
    for ($k = 0; $k -lt $n; $k++) {
        $line = $parts[$k]
        if ($line.EndsWith([string][char]13, $script:WikiOrd)) { $line = $line.Substring(0, $line.Length - 1) }
        [void]$sb.Append($line).Append([char]10)
    }
    return $sb.ToString()
}

function Read-WikiLines([string]$Path) {
    $t = ConvertTo-WikiLf ([IO.File]::ReadAllText($Path, $script:WikiUtf8))
    if ($t.Length -eq 0) { return ,([string[]]@()) }
    return ,([string[]]$t.Substring(0, $t.Length - 1).Split([char]10))
}

function Get-WikiUtf8Cut([byte[]]$Bytes, [int]$Max) {
    # utf8_cut: at most $Max bytes, never ending inside a UTF-8 sequence. Backs off over
    # continuation bytes (($b -band 0xC0) -eq 0x80), then drops a lead byte whose sequence is cut.
    if ($null -eq $Bytes) { $Bytes = [byte[]]@() }
    if ($Bytes.Length -le $Max) { return ,$Bytes }
    if ($Max -le 0) { return ,([byte[]]@()) }
    $i = $Max
    while (($i -gt 0) -and (($Bytes[$i - 1] -band 0xC0) -eq 0x80)) { $i-- }
    $n = $Max
    if ($i -gt 0) {
        $c = [int]$Bytes[$i - 1]
        if ($c -ge 0xF0) { $need = 4 } elseif ($c -ge 0xE0) { $need = 3 } elseif ($c -ge 0xC0) { $need = 2 } else { $need = 1 }
        if (($Max - $i + 1) -lt $need) { $n = $i - 1 }
    }
    $out = New-Object byte[] $n
    [Array]::Copy($Bytes, $out, $n)
    return ,$out
}

function Get-WikiCutMarker([int]$Count, [string]$Hint) {
    return ,$script:WikiUtf8.GetBytes('[cut: +' + $Count + ' lines ' + $script:WikiEmDash + ' ' + $Hint + ']' + $script:WikiLf)
}

function Get-WikiCapSection([string]$Path, [int]$Cap, [string]$Hint) {
    # cap_section: the file whole when it fits; else the most whole lines that leave room for
    # the marker, then "[cut: +N lines <em dash> <hint>]", all within $Cap bytes. Lines as bash's
    # read -r sees them: split at LF, a last line without one counted.
    $data = [IO.File]::ReadAllBytes($Path)
    $starts = New-Object System.Collections.Generic.List[int]
    $ends = New-Object System.Collections.Generic.List[int]
    $s = 0
    for ($k = 0; $k -lt $data.Length; $k++) {
        if ($data[$k] -eq 10) { $starts.Add($s); $ends.Add($k); $s = $k + 1 }
    }
    if ($s -lt $data.Length) { $starts.Add($s); $ends.Add($data.Length) }
    $total = $starts.Count
    $size = 0
    for ($k = 0; $k -lt $total; $k++) { $size += $ends[$k] - $starts[$k] + 1 }
    $out = New-Object System.IO.MemoryStream
    if ($size -le $Cap) {
        # Fits whole: every line, LF-terminated, no marker.
        for ($k = 0; $k -lt $total; $k++) { $out.Write($data, $starts[$k], $ends[$k] - $starts[$k]); $out.WriteByte(10) }
        return ,($out.ToArray())
    }
    $kept = 0; $used = 0
    for ($k = 0; $k -lt $total; $k++) {
        $len = $ends[$k] - $starts[$k]
        $n = $len + 1
        $m = (Get-WikiCutMarker ($total - $kept - 1) $Hint).Length
        if (($used + $n + $m) -gt $Cap) { break }
        $out.Write($data, $starts[$k], $len)
        $out.WriteByte(10)
        $used += $n; $kept++
    }
    if ($kept -lt $total) {
        $mark = Get-WikiUtf8Cut (Get-WikiCutMarker ($total - $kept) $Hint) ($Cap - $used)
        $out.Write($mark, 0, $mark.Length)
    }
    return ,($out.ToArray())
}

# --- Writes: LF only, temporary file and rename, read back ---------------------------------------

function Get-WikiTmpOf([string]$Path) {
    $dir = [IO.Path]::GetDirectoryName($Path)
    if ([string]::IsNullOrEmpty($dir)) { $dir = '.' }
    return [IO.Path]::Combine($dir, '.' + [IO.Path]::GetFileName($Path) + '.sumela-tmp.' + $PID)
}

function Write-WikiTmp([string]$Path, [string]$Tmp, [string]$Text) {
    # $Text, LF only, into $Tmp, with $Path's mode when it exists. $true written; $false said why.
    $dir = [IO.Path]::GetDirectoryName($Tmp)
    if (-not [IO.Directory]::Exists($dir)) { Write-WikiErr ('cannot write ' + $Path + ': no directory ' + $dir); return $false }
    try {
        [IO.File]::WriteAllText($Tmp, (ConvertTo-WikiLf $Text), $script:WikiUtf8)
        $modeType = 'System.IO.UnixFileMode' -as [type]
        if ((-not $script:WikiOnWindows) -and ($null -ne $modeType) -and [IO.File]::Exists($Path)) {
            [IO.File]::SetUnixFileMode($Tmp, [IO.File]::GetUnixFileMode($Path))
        }
        return $true
    } catch {
        if ([IO.File]::Exists($Tmp)) { try { [IO.File]::Delete($Tmp) } catch { } }
        Write-WikiErr ('cannot write ' + $Path + ': ' + $_.Exception.Message)
        return $false
    }
}

function Move-WikiTmp([string]$Tmp, [string]$Path) {
    try {
        if ([IO.File]::Exists($Path)) { [IO.File]::Replace($Tmp, $Path, [NullString]::Value) }
        else { [IO.File]::Move($Tmp, $Path) }
        return $true
    } catch {
        if ([IO.File]::Exists($Tmp)) { try { [IO.File]::Delete($Tmp) } catch { } }
        Write-WikiErr ('cannot write ' + $Path + ': the rename failed: ' + $_.Exception.Message)
        return $false
    }
}

function Write-WikiLf([string]$Path, [string]$Text) {
    $tmp = Get-WikiTmpOf $Path
    if (-not (Write-WikiTmp $Path $tmp $Text)) { return $false }
    return (Move-WikiTmp $tmp $Path)
}

function Get-WikiMissingLines([string]$Path, [string[]]$Lines) {
    $have = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach ($l in (Read-WikiLines $Path)) { [void]$have.Add($l) }
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    $missing = New-Object System.Collections.Generic.List[string]
    foreach ($l in @($Lines)) {
        $w = [string]$l
        if ($w.EndsWith([string][char]13, $script:WikiOrd)) { $w = $w.Substring(0, $w.Length - 1) }
        if (-not $seen.Add($w)) { continue }
        if (-not $have.Contains($w)) { $missing.Add($w) }
    }
    return ,($missing.ToArray())
}

function Test-WikiReread([string]$Path, [string[]]$Lines) {
    if (-not [IO.File]::Exists($Path)) { Write-WikiErr ($Path + ' is missing'); return $false }
    $missing = Get-WikiMissingLines $Path $Lines
    foreach ($l in $missing) { Write-WikiErr ($Path + ': a line is missing: ' + $l) }
    return ($missing.Length -eq 0)
}

function Write-WikiVerified([string]$Path, [string]$Text, [string[]]$Lines) {
    $tmp = Get-WikiTmpOf $Path
    if (-not (Write-WikiTmp $Path $tmp $Text)) { return $false }
    $missing = Get-WikiMissingLines $tmp $Lines
    if ($missing.Length -gt 0) {
        try { [IO.File]::Delete($tmp) } catch { }
        foreach ($l in $missing) { Write-WikiErr ($Path + ': the new text is missing a line: ' + $l) }
        Write-WikiErr ($Path + ' was not written')
        return $false
    }
    if (-not (Move-WikiTmp $tmp $Path)) { return $false }
    if (-not (Test-WikiReread $Path $Lines)) { Write-WikiErr ($Path + ' was written, but reading it back misses a line (above)'); return $false }
    return $true
}

# --- Budgets -----------------------------------------------------------------------------------

function Test-WikiNum([string]$v) { return ($v -cmatch '^(0|[1-9][0-9]*)\z') }
function Test-WikiPin([string]$v) { return ([string]::Equals($v, '-', $script:WikiOrd) -or (Test-WikiNum $v)) }

function Read-WikiTsvRows([string]$Path) {
    # Every line of the file with its 1-based number, CR stripped (blank and '#' lines included,
    # so the numbers are awk's FNR).
    $text = [IO.File]::ReadAllText($Path, $script:WikiUtf8)
    $parts = $text.Split([char]10)
    $n = $parts.Length
    if ($text.EndsWith($script:WikiLf, $script:WikiOrd)) { $n-- }
    $rows = New-Object System.Collections.Generic.List[object]
    for ($k = 0; $k -lt $n; $k++) {
        $line = $parts[$k]
        if ($line.EndsWith([string][char]13, $script:WikiOrd)) { $line = $line.Substring(0, $line.Length - 1) }
        $rows.Add([pscustomobject]@{ No = $k + 1; Text = $line })
    }
    return ,($rows.ToArray())
}

function Import-WikiBudgets {
    if ($null -ne $script:WikiBudgets) { return }
    $tsv = [IO.Path]::Combine($script:WikiToolRoot, 'scripts/lib/sumela-context-budgets.tsv')
    if (-not [IO.File]::Exists($tsv)) { Exit-WikiInternal ('the budgets table is missing: ' + $tsv) }
    $localName = '.sumela/context-budgets.local.tsv'
    $budgets = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal)
    foreach ($r in (Read-WikiTsvRows $tsv)) {
        $t = $r.Text
        if ($t.StartsWith('#', $script:WikiOrd) -or ($t -cmatch '^[ \t]*\z')) { continue }
        $f = $t.Split([char]9)
        if (-not $f[0].StartsWith('wiki-', $script:WikiOrd)) { continue }
        if (($f.Length -ne 7) -or -not (Test-WikiNum $f[2]) -or -not (Test-WikiPin $f[3]) -or -not (Test-WikiPin $f[4]) -or
            -not ([string]::Equals($f[5], 'yes', $script:WikiOrd) -or [string]::Equals($f[5], 'no', $script:WikiOrd)) -or ($f[1].Length -eq 0)) {
            Exit-WikiInternal ('line ' + $r.No + ' of the budgets table is malformed: ' + $t)
        }
        $budgets[$f[0] + $script:WikiTab + $f[1]] = [pscustomobject]@{ Bytes = $f[2]; Lines = $f[3]; MaxLine = $f[4]; Overridable = $f[5] }
    }
    $local = $null
    if ($script:WikiRoot) { $local = [IO.Path]::Combine($script:WikiRoot, $localName) }
    if ($local -and [IO.File]::Exists($local)) {
        foreach ($r in (Read-WikiTsvRows $local)) {
            $t = $r.Text
            if ($t.StartsWith('#', $script:WikiOrd) -or ($t -cmatch '^[ \t]*\z')) { continue }
            $f = $t.Split([char]9)
            if (-not $f[0].StartsWith('wiki-', $script:WikiOrd)) { continue }
            $k = $f[0] + $script:WikiTab
            if ($f.Length -ge 2) { $k += $f[1] }
            if (-not $budgets.ContainsKey($k)) { continue }
            if (($f.Length -ne 7) -or -not (Test-WikiNum $f[2]) -or -not (Test-WikiPin $f[3]) -or -not (Test-WikiPin $f[4])) {
                Write-WikiNotice 'budget-local-invalid' ($localName + ' line ' + $r.No + ' is malformed and was ignored (7 TAB-separated columns; bytes a whole number; lines and max_line a whole number or -)')
                continue
            }
            $b = $budgets[$k]
            if ([string]::Equals($f[2], $b.Bytes, $script:WikiOrd) -and [string]::Equals($f[3], $b.Lines, $script:WikiOrd) -and [string]::Equals($f[4], $b.MaxLine, $script:WikiOrd)) { continue }
            if ([string]::Equals($b.Overridable, 'no', $script:WikiOrd)) {
                Write-WikiNotice 'budget-override-refused' ($localName + ' line ' + $r.No + ' changes the budget ' + $f[0] + ' ' + $f[1] + ', which cannot be overridden; ' + $b.Bytes + ' B stands')
                continue
            }
            $budgets[$k] = [pscustomobject]@{ Bytes = $f[2]; Lines = $f[3]; MaxLine = $f[4]; Overridable = $b.Overridable }
        }
    }
    $script:WikiBudgets = $budgets
}

function Get-WikiBudget([string]$Kind, [string]$Key, [string]$Column = 'bytes') {
    Import-WikiBudgets
    $k = $Kind + $script:WikiTab + $Key
    if (-not $script:WikiBudgets.ContainsKey($k)) {
        Exit-WikiInternal ('no budget ' + $Kind + ' ' + $Key + ' in ' + [IO.Path]::Combine($script:WikiToolRoot, 'scripts/lib/sumela-context-budgets.tsv').Replace('\', '/'))
    }
    $b = $script:WikiBudgets[$k]
    if ([string]::Equals($Column, 'bytes', $script:WikiOrd)) { return $b.Bytes }
    if ([string]::Equals($Column, 'lines', $script:WikiOrd)) { return $b.Lines }
    if ([string]::Equals($Column, 'max_line', $script:WikiOrd)) { return $b.MaxLine }
    Exit-WikiInternal ("Get-WikiBudget: unknown column '" + $Column + "'")
}

# --- Notices -----------------------------------------------------------------------------------

function Write-WikiNotice([string]$Code, [string]$Text) {
    $lib = [IO.Path]::Combine($script:WikiToolRoot, 'scripts/lib/sumela-state.ps1')
    if (-not [IO.File]::Exists($lib)) { Write-WikiErr ('notice: ' + $Text + ' (not recorded: ' + $lib + ' is missing)'); return }
    if (-not (Get-Command Get-SumelaStateDir -CommandType Function -ErrorAction SilentlyContinue)) { . $lib }
    $d = $null
    $warnings = @()
    if ($script:WikiRoot) {
        try { $d = Get-SumelaStateDir -Create -Root $script:WikiRoot -WarningVariable warnings -WarningAction SilentlyContinue }
        catch { $warnings += [string]$_.Exception.Message; $d = $null }
    }
    # The state library's warnings are shown, on stderr, as bash shows its messages.
    foreach ($w in @($warnings)) { Write-WikiErrRaw ([string]$w) }
    if (-not $d) { Write-WikiErr ('notice: ' + $Text + ' (not recorded: no state directory)'); return }
    Write-WikiErr ('notice: ' + $Text)
    $line = $Code + $script:WikiTab + $Text
    $file = [IO.Path]::Combine($d, 'wiki-notices')
    if ([IO.File]::Exists($file)) {
        foreach ($l in (Read-WikiLines $file)) { if ([string]::Equals($l, $line, $script:WikiOrd)) { return } }
    }
    try { Write-SumelaStateFile -Name 'wiki-notices' -Content ($line + $script:WikiLf) -Append -Root $script:WikiRoot }
    catch { Write-WikiErr ('the notice above was not recorded in ' + $file + ': ' + $_.Exception.Message) }
}

# --- git and Git Bash --------------------------------------------------------------------------

function Invoke-WikiGit([string]$Dir, [string[]]$GitArgs, [switch]$Literal) {
    # git -C <dir> <args>, UTF-8 output, a hook's GIT_* cleared, pathspecs literal with -Literal.
    # Returns ExitCode, Out (stdout, its lines joined with LF) and Err (stderr lines). Never throws
    # for a git failure.
    $ErrorActionPreference = 'Continue'
    $names = @('GIT_DIR', 'GIT_WORK_TREE', 'GIT_COMMON_DIR', 'GIT_INDEX_FILE', 'GIT_PREFIX', 'GIT_LITERAL_PATHSPECS')
    $saved = @{}
    foreach ($n in $names) {
        $saved[$n] = [Environment]::GetEnvironmentVariable($n)
        [Environment]::SetEnvironmentVariable($n, [NullString]::Value)
    }
    if ($Literal) { [Environment]::SetEnvironmentVariable('GIT_LITERAL_PATHSPECS', '1') }
    $prevEnc = $null
    $all = $null
    $code = 1
    $failure = $null
    try {
        try { $prevEnc = [Console]::OutputEncoding; [Console]::OutputEncoding = $script:WikiUtf8 } catch { $prevEnc = $null }
        $all = & git -C $Dir -c core.quotepath=off @GitArgs 2>&1
        $code = $LASTEXITCODE
    } catch {
        $code = 127
        $failure = $_.Exception.Message
    } finally {
        if ($null -ne $prevEnc) { try { [Console]::OutputEncoding = $prevEnc } catch { } }
        foreach ($n in $names) {
            if ($null -eq $saved[$n]) { [Environment]::SetEnvironmentVariable($n, [NullString]::Value) }
            else { [Environment]::SetEnvironmentVariable($n, [string]$saved[$n]) }
        }
    }
    $out = New-Object System.Collections.Generic.List[string]
    $err = New-Object System.Collections.Generic.List[string]
    if ($null -ne $failure) { $err.Add([string]$failure) }
    foreach ($o in @($all)) {
        if ($null -eq $o) { continue }
        if ($o -is [System.Management.Automation.ErrorRecord]) { $err.Add(([string]$o).TrimEnd([char]13)) }
        else { $out.Add([string]$o) }
    }
    return [pscustomobject]@{ ExitCode = $code; Out = [string]::Join($script:WikiLf, $out.ToArray()); Err = $err.ToArray() }
}

function Write-WikiGitErr($Result) {
    # git's own message, first, as bash shows it.
    foreach ($l in @($Result.Err)) { Write-WikiErrRaw ([string]$l) }
}

function Get-GitBash {
    param([string]$ExecPath)
    $script:WikiGitBashExtraPath = ''
    if (-not $PSBoundParameters.ContainsKey('ExecPath')) {
        if (-not $script:WikiOnWindows) {
            $c = @(Get-Command bash -CommandType Application -ErrorAction SilentlyContinue)
            if ($c.Count -gt 0) { return $c[0].Path }
            $script:WikiGitBashWhy = 'bash is not on PATH'
            return $null
        }
        $git = @(Get-Command git -CommandType Application -ErrorAction SilentlyContinue)
        if ($git.Count -eq 0) { $script:WikiGitBashWhy = 'git is not on PATH'; return $null }
        $ErrorActionPreference = 'Continue'
        $exec = @(& $git[0].Path --exec-path 2>$null)
        if (($LASTEXITCODE -ne 0) -or ($exec.Count -eq 0)) { $script:WikiGitBashWhy = 'git --exec-path failed'; return $null }
        $ExecPath = ([string]$exec[0]).Trim()
    }
    $tried = @()
    foreach ($rel in @('../../../bin/bash.exe', '../../../usr/bin/bash.exe')) {
        $p = [IO.Path]::GetFullPath([IO.Path]::Combine($ExecPath, $rel))
        if ([IO.File]::Exists($p)) {
            # usr/bin/bash.exe, unlike the bin/bash.exe launcher, puts no Git tools on PATH.
            if ($rel.StartsWith('../../../usr/', $script:WikiOrd)) {
                $script:WikiGitBashExtraPath = [IO.Path]::GetDirectoryName($p) + [IO.Path]::PathSeparator +
                    [IO.Path]::GetFullPath([IO.Path]::Combine($ExecPath, '../../bin'))
            }
            return $p
        }
        $tried += $p.Replace('\', '/')
    }
    $script:WikiGitBashWhy = 'not at ' + [string]::Join(' or ', [string[]]$tried)
    return $null
}

function Invoke-WikiBash([string[]]$Arguments) {
    # Runs sumela-wiki.sh -C <install read> <arguments> with Get-GitBash's bash, holding this
    # process's standard handles (its output reaches the caller unconverted). Returns its exit.
    $bash = Get-GitBash
    if (-not $bash) {
        if ($script:WikiOnWindows) { Exit-WikiRefuse ('Git for Windows bash not found; install Git for Windows (' + $script:WikiGitBashWhy + '). ' + $script:WikiSub + ' changes files and runs sumela-wiki.sh with Git Bash, never bash from PATH, which may be WSL. Nothing was done.') }
        Exit-WikiRefuse ('bash not found (' + $script:WikiGitBashWhy + '): ' + $script:WikiSub + ' changes files and runs sumela-wiki.sh with bash. Nothing was done.')
    }
    $list = New-Object System.Collections.Generic.List[string]
    $list.Add([IO.Path]::Combine($script:WikiToolDir, 'sumela-wiki.sh'))
    $list.Add('-C'); $list.Add($script:WikiRoot)
    foreach ($a in @($Arguments)) { $list.Add([string]$a) }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $bash
    $psi.WorkingDirectory = (Get-Location -PSProvider FileSystem).ProviderPath
    $psi.UseShellExecute = $false
    if ($script:WikiOnWindows) {
        # Every argument in double quotes: started from a Windows process, Git Bash's MSYS2 runtime
        # also takes ' as a quote and expands *, ? and [ in an unquoted argument. Paths go over
        # as Git for Windows prints them (C:/x). No argument may hold a double quote or a backslash.
        $quoted = New-Object System.Collections.Generic.List[string]
        for ($k = 0; $k -lt $list.Count; $k++) {
            $a = $list[$k]
            if ($k -lt 3) { $a = $a.Replace('\', '/') }
            if (($a.IndexOf('"', $script:WikiOrd) -ge 0) -or ($a.IndexOf('\', $script:WikiOrd) -ge 0)) {
                Exit-WikiUsage ('an argument for Git Bash cannot hold a double quote or a backslash: ' + $a)
            }
            $quoted.Add('"' + $a + '"')
        }
        $psi.Arguments = [string]::Join(' ', $quoted.ToArray())
    } else {
        foreach ($a in $list) { $psi.ArgumentList.Add($a) }
    }
    if ($script:WikiGitBashExtraPath) { $psi.EnvironmentVariables['PATH'] = $script:WikiGitBashExtraPath + [IO.Path]::PathSeparator + $psi.EnvironmentVariables['PATH'] }
    try { $p = [Diagnostics.Process]::Start($psi) }
    catch { Exit-WikiInternal ('cannot start ' + $bash + ': ' + $_.Exception.Message) }
    $p.WaitForExit()
    return $p.ExitCode
}
