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
#   variables (script scope)  $WikiTool, $WikiToolDir, $WikiToolRoot, $WikiSub, $WikiC (the -C as
#                             given) (the dispatcher); $WikiRoot, $WikiRel, $WikiDir,
#                             $WikiSummariesRel, $WikiSummariesDir, $WikiState
#                             (Initialize-WikiAnchor, no git; physical paths); $WikiTop,
#                             $WikiPrefix, $WikiTopRel, $WikiDirTop (Initialize-WikiWorkTree,
#                             git's own strings) - as WIKI_* in bash
#   Write-WikiOut <text>      stdout, UTF-8, the text as given (end lines with "`n")
#   Write-WikiErr <text>      "sumela-wiki: <text>" and LF on stderr          (wiki_err)
#   ConvertTo-WikiSafe <text> control characters as '?'                       (wiki_safe)
#   Exit-WikiUsage, Exit-WikiRefuse, Exit-WikiInternal
#                             exit 2, 3, 1 as usage_error, refuse, internal_error
#   Get-WikiRT                this run's temporary directory, made on first use, 0700 (wiki_rt)
#   Resolve-WikiPhysical <path>  the path with every symbolic link or junction resolved (pwd -P)
#   Initialize-WikiAnchor [<dir>]                                             (wiki_anchor)
#   Initialize-WikiWorkTree   $true when in a git work tree; sets the git values (wiki_work_tree)
#   Test-WikiRegularFile <path>  a regular file, not a link or a device       (wiki_regular_file)
#   Read-WikiTextFile <path> [-DropBomLine]  its text, a UTF-8 BOM dropped (and a first line that
#                             holds only the BOM); $null when it is UTF-16
#   ConvertTo-WikiLf <text>   each line without a trailing CR, LF ends        (strip_cr)
#   Read-WikiLines <path>     the file's lines, CRs and a BOM stripped        (strip_cr)
#   Get-WikiUtf8Cut <bytes> <max>                                             (utf8_cut)
#   Get-WikiCapSection <path> <cap> <hint>  -> bytes                          (cap_section)
#   Write-WikiLf <path> <text>                                                (write_lf)
#   Get-WikiMissingLines <path> <lines>, Test-WikiReread <path> <lines>       (wiki_reread_check)
#   Write-WikiChecked <path> <text> <lines>                                   (wiki_write_checked)
#   Import-WikiBudgets; Get-WikiBudget <kind> <key> [bytes|lines|max_line]    (wiki_budgets_load, wiki_budget)
#   Write-WikiNotice <code> <text>                                            (wiki_notice)
#   New-WikiStateDir          creates $WikiState as wiki_state_mkdir does: refuses links, writes
#                             its .gitignore ("*"); $true or $false (said why) (wiki_state_mkdir)
#   Invoke-WikiGit <dir> <args> [-Literal]   git with UTF-8 output, a hook's GIT_* cleared, hooks
#                             and the fsmonitor off; Invoke-WikiTopGit <args>: the same at $WikiTop
#                             with literal pathspecs                          (wiki_git)
#   Get-GitBash [-ExecPath <p>]   the bash that a subcommand which changes files runs under
#   Invoke-WikiBash <args>    runs sumela-wiki.sh with it and returns its exit code. The
#                             arguments, and the -C given to this run (else none: bash starts in
#                             the same directory), travel in a file of NUL-terminated UTF-8
#                             strings (sumela-wiki.sh --argv-file), so quotes, backslashes and
#                             empty arguments arrive as written [R1-16 review]
#
# Get-GitBash [RU-I9]. On Windows: <git --exec-path>/../../../bin/bash.exe, else
# .../usr/bin/bash.exe, and nothing else. git --exec-path is <install>/mingw64/libexec/git-core
# (or the clangarm64 or mingw32 equivalent), so three levels up is the Git for Windows install
# (a PortableGit or MinGit directory has the same layout); two levels up is <install>/mingw64,
# which has no bash. Never bash from PATH: on Windows that may be WSL's. Returns $null when there
# is none, and $script:WikiGitBashWhy says where it looked. -ExecPath <p> takes <p> as git's
# answer (on any platform, for tests). Outside Windows there is no WSL to mistake for it, and
# no Git for Windows: there it is bash from PATH.

# No cmdlet of the Utility or Management module on a path every run takes: New-Object, Get-Variable,
# Get-Location and Get-Item among them. The first one loads its module, 0.1 s here and more on
# Windows, for what [T]::new(), $ExecutionContext.SessionState and [IO.FileInfo] do without it
# (tests/test_wiki_common.ps1 checks that no module is loaded).
$script:WikiUtf8 = [System.Text.UTF8Encoding]::new($false)
$script:WikiOrd = [StringComparison]::Ordinal
$script:WikiOnWindows = ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT)
$script:WikiWorkTreeDone = $false
$script:WikiTab = [string][char]9
$script:WikiLf = [string][char]10
$script:WikiEmDash = [string][char]0x2014
$script:WikiGitBashWhy = ''
$script:WikiGitBashExtraPath = ''
$script:WikiBudgets = $null
$script:WikiRT = $null
$script:WikiRTMark = 'a temporary directory of sumela-wiki; safe to delete'      # what proves it (the digest's Remove-WdgStaleRT)
$script:WikiTmp = $null
$script:WikiStateDir = $null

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
function ConvertTo-WikiSafe([string]$Text) {
    $sb = [System.Text.StringBuilder]::new()
    foreach ($ch in $Text.ToCharArray()) { if (([int]$ch -lt 32) -or ([int]$ch -eq 127)) { [void]$sb.Append('?') } else { [void]$sb.Append($ch) } }
    return $sb.ToString()
}
function Exit-WikiUsage([string]$Text) { Write-WikiErr $Text; exit 2 }
function Exit-WikiRefuse([string]$Text) { Write-WikiErr $Text; exit 3 }
function Exit-WikiInternal([string]$Reason) {
    $sub = 'sumela-wiki'
    if ($script:WikiSub) { $sub = $script:WikiSub }
    Write-WikiErrRaw ('sumela-wiki: ' + $sub + ' failed to run (' + $Reason + ')')
    exit 1
}

function Set-WikiUnixMode([string]$Path, [int]$Mode) {
    # Outside Windows: a POSIX mode (448 = 0700, 384 = 0600); pwsh 7.3+ has the API, older pwsh chmod.
    if ($script:WikiOnWindows) { return }
    $modeType = 'System.IO.UnixFileMode' -as [type]
    if ($null -ne $modeType) { [IO.File]::SetUnixFileMode($Path, [Enum]::ToObject($modeType, $Mode)); return }
    & chmod ([Convert]::ToString($Mode, 8)) $Path
    if ($LASTEXITCODE -ne 0) { throw ('chmod failed on ' + $Path) }
}

function Get-WikiRT {
    # This run's temporary directory, made on first use, 0700 outside Windows (%TEMP% is per-user
    # there); the dispatcher removes it.
    if ($script:WikiRT -and [IO.Directory]::Exists($script:WikiRT)) { return $script:WikiRT }
    $d = [IO.Path]::Combine([IO.Path]::GetTempPath(), 'sumela-wiki.' + [IO.Path]::GetRandomFileName())
    try { [void][IO.Directory]::CreateDirectory($d); Set-WikiUnixMode $d 448; [IO.File]::WriteAllText($d + '/.sumela-wiki-run', $script:WikiRTMark + $script:WikiLf, $script:WikiUtf8) } catch { Exit-WikiInternal ('cannot create a temporary directory: ' + $_.Exception.Message) }
    $script:WikiRT = $d
    return $d
}

# --- Paths ---------------------------------------------------------------------------------------

function Get-WikiLinkTarget([string]$Path) {
    # The target of a symbolic link or junction at $Path, as stored; $null when it is not one.
    try { $info = [IO.DirectoryInfo]::new($Path); $attr = [int]$info.Attributes } catch { return $null }
    if (($attr -eq -1) -or (($attr -band [int][IO.FileAttributes]::ReparsePoint) -eq 0)) { return $null }
    if ($null -ne $info.PSObject.Properties['LinkTarget']) { return [string]$info.LinkTarget }   # .NET 6+
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if ($item -and $item.PSObject.Properties['Target'] -and $item.Target) { return [string]@($item.Target)[0] }
    return $null
}

function Resolve-WikiPhysical([string]$Path) {
    # Every component that is a link replaced by its target, as `pwd -P` does: both twins anchor
    # through links alike [R1-16 review].
    $full = [IO.Path]::GetFullPath($Path)
    $root = [IO.Path]::GetPathRoot($full)
    $seps = [char[]]@([char]'/', [char]'\')
    $todo = [System.Collections.Generic.List[string]]::new()
    foreach ($c in $full.Substring($root.Length).Split($seps, [StringSplitOptions]::RemoveEmptyEntries)) { $todo.Add($c) }
    $cur = $root
    $hops = 0
    while ($todo.Count -gt 0) {
        $c = $todo[0]; $todo.RemoveAt(0)
        if ([string]::Equals($c, '.', $script:WikiOrd)) { continue }
        if ([string]::Equals($c, '..', $script:WikiOrd)) { $up = [IO.Path]::GetDirectoryName($cur); if ($up) { $cur = $up }; continue }
        $next = [IO.Path]::Combine($cur, $c)
        $t = Get-WikiLinkTarget $next
        if ([string]::IsNullOrEmpty($t)) { $cur = $next; continue }
        $hops++
        if ($hops -gt 40) { return $full }          # a loop of links: give the logical path
        if ([IO.Path]::IsPathRooted($t)) {
            $tf = [IO.Path]::GetFullPath($t)
            $cur = [IO.Path]::GetPathRoot($tf)
            $parts = $tf.Substring($cur.Length).Split($seps, [StringSplitOptions]::RemoveEmptyEntries)
        } else {
            $parts = $t.Split($seps, [StringSplitOptions]::RemoveEmptyEntries)
        }
        for ($k = $parts.Length - 1; $k -ge 0; $k--) { $todo.Insert(0, $parts[$k]) }
    }
    return $cur
}

function ConvertTo-WikiRel([string]$Path) {
    # \ as /, a leading ./ (any number), doubled slashes and a trailing / dropped (wiki_norm_rel).
    $p = $Path.Replace('\', '/')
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

function Test-WikiLinkedWorktree([string]$GitFile) {
    # The .git file names a linked worktree's git directory (gitdir: <...>/worktrees/<name>), even
    # one whose directory is gone; a submodule's (<...>/modules/<name>) is not one.
    try { $t = Read-WikiTextFile $GitFile } catch { return $false }
    if ($null -eq $t) { return $false }
    $line = $t.Split([char]10)[0]
    if ($line.EndsWith([string][char]13, $script:WikiOrd)) { $line = $line.Substring(0, $line.Length - 1) }
    if (-not $line.StartsWith('gitdir: ', $script:WikiOrd)) { return $false }
    $gd = $line.Substring(8).Replace('\', '/')
    while (($gd.Length -gt 1) -and $gd.EndsWith('/', $script:WikiOrd)) { $gd = $gd.Substring(0, $gd.Length - 1) }
    $i = $gd.LastIndexOf([char]'/')
    if ($i -ge 0) { $gd = $gd.Substring(0, $i) }
    $j = $gd.LastIndexOf([char]'/')
    if ($j -ge 0) { $gd = $gd.Substring($j + 1) }
    return [string]::Equals($gd, 'worktrees', $script:WikiOrd)
}

function ConvertTo-WikiFwd([string]$Path, [bool]$Windows = $script:WikiOnWindows) {
    # On Windows, D:\a\b as D:/a/b: git's spelling and the bash twin's (`pwd -W`), and one that both
    # shells take. Elsewhere a backslash is a character of the name.
    if ($Windows) { return $Path.Replace('\', '/') }
    return $Path
}
function Initialize-WikiAnchor([string]$Dir) {
    # wiki_anchor: no git. The walk up stops at .sumela/ or refuses at the top of a linked worktree
    # (a .git FILE naming <...>/worktrees/<name>); a nested clone or a submodule does not stop it.
    $here = $ExecutionContext.SessionState.Path.CurrentFileSystemLocation.ProviderPath
    $d = $Dir
    if (-not $d) { $d = $here }
    elseif (-not [IO.Path]::IsPathRooted($d)) { $d = [IO.Path]::Combine($here, $d) }
    if (-not [IO.Directory]::Exists($d)) { Exit-WikiRefuse ('no such directory: ' + (ConvertTo-WikiSafe $Dir)) }
    $start = (Resolve-WikiPhysical $d).TrimEnd('\', '/')
    if ($start.Length -eq 0 -or $start -cmatch '^[A-Za-z]:\z') { $start += [string][IO.Path]::DirectorySeparatorChar }
    $p = $start
    while (-not [IO.Directory]::Exists([IO.Path]::Combine($p, '.sumela'))) {
        $gf = [IO.Path]::Combine($p, '.git')
        if ([IO.File]::Exists($gf) -and (Test-WikiLinkedWorktree $gf)) {
            Exit-WikiRefuse ('no SumelaOS install (.sumela/) in this linked worktree (' + (ConvertTo-WikiSafe (ConvertTo-WikiFwd $p)) + '), at or above ' + (ConvertTo-WikiSafe (ConvertTo-WikiFwd $start)) + ': a worktree of a branch without one never reads the main checkout''s install. Run with -C <a checkout that has one>')
        }
        $parent = [IO.Path]::GetDirectoryName($p)
        if ([string]::IsNullOrEmpty($parent) -or [string]::Equals($parent, $p, $script:WikiOrd)) {
            Exit-WikiRefuse ('no SumelaOS install (.sumela/) at or above ' + (ConvertTo-WikiSafe (ConvertTo-WikiFwd $start)))
        }
        $p = $parent
    }
    $p = ConvertTo-WikiFwd $p
    $script:WikiRoot = $p
    $slash = $p; if (-not $slash.EndsWith('/', $script:WikiOrd)) { $slash += '/' }
    $script:WikiWorkTreeDone = $false
    $raw = [string]$env:WIKI_PATH
    if (-not $raw) { $raw = 'docs/second-brain/wiki' }
    $rel = ConvertTo-WikiRel $raw
    if (Test-WikiBadRel $rel) { Exit-WikiRefuse ("WIKI_PATH must name the wiki directory, not '" + (ConvertTo-WikiSafe ([string]$env:WIKI_PATH)) + "'") }
    $script:WikiRel = $rel
    if (Test-WikiAbsolute $rel) { $script:WikiDir = $rel } else { $script:WikiDir = $slash + $rel }
    $raw = [string]$env:SUMELA_SUMMARIES_DIR
    if (-not $raw) { $raw = $rel + '/session-summaries' }
    $rel = ConvertTo-WikiRel $raw
    if (Test-WikiBadRel $rel) { Exit-WikiRefuse ("SUMELA_SUMMARIES_DIR must name the summaries directory, not '" + (ConvertTo-WikiSafe ([string]$env:SUMELA_SUMMARIES_DIR)) + "'") }
    $script:WikiSummariesRel = $rel
    if (Test-WikiAbsolute $rel) { $script:WikiSummariesDir = $rel } else { $script:WikiSummariesDir = $slash + $rel }
    $script:WikiState = $slash + '.sumela/.wiki'
}

function Initialize-WikiWorkTree {
    # wiki_work_tree: $WikiTop, $WikiPrefix, $WikiTopRel and $WikiDirTop from git, once per run;
    # $true when the install is in a git work tree. git's strings are compared with git's only.
    if ($script:WikiWorkTreeDone) { return [bool]$script:WikiTop }
    $script:WikiWorkTreeDone = $true
    $script:WikiTop = ''; $script:WikiPrefix = ''; $script:WikiTopRel = ''; $script:WikiDirTop = ''
    $g = Invoke-WikiGit $script:WikiRoot @('rev-parse', '--show-toplevel', '--show-prefix')
    if (($g.ExitCode -ne 0) -or ($g.Out.Length -eq 0)) { return $false }
    $l = $g.Out.Split([char]10)
    $script:WikiTop = $l[0]
    if ($l.Length -gt 1) { $script:WikiPrefix = $l[1] }
    if ([IO.Directory]::Exists($script:WikiDir)) {
        $w = Invoke-WikiGit $script:WikiDir @('rev-parse', '--show-toplevel', '--show-prefix')
        if (($w.ExitCode -eq 0) -and ($w.Out.Length -gt 0)) {
            $wl = $w.Out.Split([char]10)
            $script:WikiDirTop = $wl[0]
            if ([string]::Equals($script:WikiDirTop, $script:WikiTop, $script:WikiOrd) -and ($wl.Length -gt 1)) {
                $script:WikiTopRel = $wl[1].TrimEnd('/')
            }
        }
    } elseif (-not (Test-WikiAbsolute $script:WikiRel)) {
        $script:WikiTopRel = $script:WikiPrefix + $script:WikiRel
    }
    return $true
}

function New-WikiStateDir {
    # wiki_state_mkdir: $WikiState (.sumela/.wiki) created; $false, saying why and creating nothing,
    # when .sumela, .sumela/.wiki or its .gitignore is a link; .gitignore holding "*" written through
    # a temporary file and a rename unless it is a regular file holding exactly that.
    $st = $script:WikiState
    $p = [IO.Path]::GetDirectoryName($st)
    $gi = [IO.Path]::Combine($st, '.gitignore')
    $isLink = { param([string]$x) try { $i = [IO.FileInfo]::new($x); return (([int]$i.Attributes -ne -1) -and ((([int]$i.Attributes) -band [int][IO.FileAttributes]::ReparsePoint) -ne 0)) } catch { return $false } }
    if ((& $isLink $p) -or (& $isLink $st) -or (& $isLink $gi)) { Write-WikiErr ((ConvertTo-WikiSafe $st) + ', or its parent or its .gitignore, is a symbolic link; nothing is written there'); return $false }
    try { [void][IO.Directory]::CreateDirectory($st) } catch { Write-WikiErr ('cannot create ' + (ConvertTo-WikiSafe $st)); return $false }
    if ((& $isLink $p) -or (& $isLink $st) -or -not [IO.Directory]::Exists($st)) { Write-WikiErr ((ConvertTo-WikiSafe $st) + ' became a symbolic link or is no directory; nothing is written there'); return $false }
    if ((Test-WikiRegularFile $gi) -and ((([IO.File]::ReadAllBytes($gi)) -join ',') -ceq '42,10')) { return $true }
    if ([IO.Directory]::Exists($gi)) { Write-WikiErr ((ConvertTo-WikiSafe $gi) + ' is a directory; nothing is written there'); return $false }
    if (-not (Write-WikiLf $gi ('*' + $script:WikiLf))) { Write-WikiErr ('cannot write ' + (ConvertTo-WikiSafe $gi)); return $false }
    return $true
}

# --- Text: CRLF in, LF out, bounded output ------------------------------------------------------

function Test-WikiRegularFile([string]$Path) {
    # A regular file: not a link (even to a regular file, as bash's test refuses it too), not a
    # device (reading /dev/zero would never end).
    try {
        if (-not [IO.File]::Exists($Path)) { return $false }
        # A FIFO and a device report a length of 0, so a file with bytes in it that is no link is one.
        # Only an empty one needs Get-Item, whose first call loads a module (0.1 s and more).
        $fi = [IO.FileInfo]::new($Path)
        if (([int]$fi.Attributes -band [int]([IO.FileAttributes]::ReparsePoint -bor [IO.FileAttributes]::Directory -bor [IO.FileAttributes]::Device)) -ne 0) { return $false }
        if (($fi.Length -gt 0) -or $script:WikiOnWindows) { return $true }
        $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
        # pwsh 7 reports a FIFO's UnixMode as a regular file's ("-rw-r--r--"); UnixStat.ItemType
        # says what it is (File, NamedPipe, CharacterDevice, SymbolicLink...) [R1-18 review].
        if ($null -ne $item.PSObject.Properties['UnixStat']) {
            $st = $item.UnixStat
            if (($null -ne $st) -and ($null -ne $st.PSObject.Properties['ItemType'])) { return [string]::Equals([string]$st.ItemType, 'File', $script:WikiOrd) }
        }
        if (($null -ne $item.PSObject.Properties['UnixMode']) -and $item.UnixMode) { return ([string]$item.UnixMode).StartsWith('-', $script:WikiOrd) }
        $bad = [int]([IO.FileAttributes]::ReparsePoint -bor [IO.FileAttributes]::Directory -bor [IO.FileAttributes]::Device)
        return (([int]$item.Attributes -band $bad) -eq 0)
    } catch { return $false }
}

function Get-WikiBodyStart([byte[]]$Data) {
    # Where the text starts: after a UTF-8 BOM, and after a first line that holds only the BOM (a
    # CR aside), which is no line: a file holding only a BOM reads as empty, as in bash.
    if (($Data.Length -lt 3) -or ($Data[0] -ne 0xEF) -or ($Data[1] -ne 0xBB) -or ($Data[2] -ne 0xBF)) { return 0 }
    $k = [Array]::IndexOf($Data, [byte]10, 3)
    $end = $Data.Length
    if ($k -ge 0) { $end = $k }
    $len = $end - 3
    if (($len -eq 0) -or (($len -eq 1) -and ($Data[3] -eq 13))) { if ($k -lt 0) { return $Data.Length } else { return $k + 1 } }
    return 3
}

function Read-WikiTextFile([string]$Path, [switch]$DropBomLine) {
    # The file's text as UTF-8, a leading UTF-8 BOM dropped (-DropBomLine: also a first line that
    # holds only the BOM); $null when it starts with a UTF-16 BOM.
    $b = [IO.File]::ReadAllBytes($Path)
    if (($b.Length -ge 2) -and ((($b[0] -eq 0xFF) -and ($b[1] -eq 0xFE)) -or (($b[0] -eq 0xFE) -and ($b[1] -eq 0xFF)))) { return $null }
    $o = 0
    if ($DropBomLine) { $o = Get-WikiBodyStart $b }
    elseif (($b.Length -ge 3) -and ($b[0] -eq 0xEF) -and ($b[1] -eq 0xBB) -and ($b[2] -eq 0xBF)) { $o = 3 }
    return $script:WikiUtf8.GetString($b, $o, $b.Length - $o)
}

function ConvertTo-WikiLf([string]$Text) {
    # As awk '{ sub(/\r$/, ""); print }': every line without a trailing CR, each ended by LF.
    if ([string]::IsNullOrEmpty($Text)) { return '' }
    $parts = $Text.Split([char]10)
    $n = $parts.Length
    if ($Text.EndsWith($script:WikiLf, $script:WikiOrd)) { $n-- }
    $sb = [System.Text.StringBuilder]::new()
    for ($k = 0; $k -lt $n; $k++) {
        $line = $parts[$k]
        if ($line.EndsWith([string][char]13, $script:WikiOrd)) { $line = $line.Substring(0, $line.Length - 1) }
        [void]$sb.Append($line).Append([char]10)
    }
    return $sb.ToString()
}

function Read-WikiLines([string]$Path) {
    $raw = Read-WikiTextFile $Path -DropBomLine
    if ($null -eq $raw) { throw ($Path + ' is UTF-16; it must be UTF-8') }
    $t = ConvertTo-WikiLf $raw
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
    $out = [byte[]]::new($n)
    [Array]::Copy($Bytes, $out, $n)
    return ,$out
}

function Get-WikiCutMarker([int]$Count, [string]$Hint) {
    return ,$script:WikiUtf8.GetBytes('[cut: +' + $Count + ' lines ' + $script:WikiEmDash + ' ' + $Hint + ']' + $script:WikiLf)
}

function Get-WikiCapSection([string]$Path, [int]$Cap, [string]$Hint) {
    # cap_section: the file (CRs and a BOM dropped) whole when it fits; else the most whole lines
    # that leave room for the marker, then "[cut: +N lines <em dash> <hint>]", all within $Cap
    # bytes. Lines as awk reads them: split at LF, a last line without one counted.
    $data = [IO.File]::ReadAllBytes($Path)
    $s = Get-WikiBodyStart $data
    $starts = [System.Collections.Generic.List[int]]::new()
    $lens = [System.Collections.Generic.List[int]]::new()
    for ($k = $s; $k -lt $data.Length; $k++) {
        if ($data[$k] -eq 10) {
            $len = $k - $s
            if (($len -gt 0) -and ($data[$k - 1] -eq 13)) { $len-- }
            $starts.Add($s); $lens.Add($len); $s = $k + 1
        }
    }
    if ($s -lt $data.Length) {
        $len = $data.Length - $s
        if ($data[$data.Length - 1] -eq 13) { $len-- }
        $starts.Add($s); $lens.Add($len)
    }
    $total = $starts.Count
    $size = 0
    for ($k = 0; $k -lt $total; $k++) { $size += $lens[$k] + 1 }
    $out = [System.IO.MemoryStream]::new()
    if ($size -le $Cap) {
        for ($k = 0; $k -lt $total; $k++) { $out.Write($data, $starts[$k], $lens[$k]); $out.WriteByte(10) }
        return ,($out.ToArray())
    }
    # A marker's size without building it: "[cut: +" N " lines " <em dash, 3 B> " " hint "]" LF
    $hintBytes = $script:WikiUtf8.GetByteCount($Hint)
    $kept = 0; $used = 0
    for ($k = 0; $k -lt $total; $k++) {
        $n = $lens[$k] + 1
        $m = 20 + ([string]($total - $kept - 1)).Length + $hintBytes
        if (($used + $n + $m) -gt $Cap) { break }
        $out.Write($data, $starts[$k], $lens[$k])
        $out.WriteByte(10)
        $used += $n; $kept++
    }
    $mark = Get-WikiUtf8Cut (Get-WikiCutMarker ($total - $kept) $Hint) ($Cap - $used)
    $out.Write($mark, 0, $mark.Length)
    return ,($out.ToArray())
}

# --- Writes: LF only, an exclusive temporary file and a rename, read back ---------------------

function New-WikiTmpFile([string]$Path, [byte[]]$Bytes) {
    # Writes $Bytes to <dir>/.<name>.sumela-tmp.<random>, created exclusively (CreateNew: nothing
    # there beforehand, a link included, is used), with the target's permission bits when it
    # exists; refuses a target the user cannot write. Sets and returns $script:WikiTmp; $null when
    # it cannot (said why).
    $dir = [IO.Path]::GetDirectoryName($Path)
    if ([string]::IsNullOrEmpty($dir)) { $dir = '.' }
    if (-not [IO.Directory]::Exists($dir)) { Write-WikiErr ('cannot write ' + (ConvertTo-WikiSafe (ConvertTo-WikiFwd $Path)) + ': no directory ' + (ConvertTo-WikiSafe (ConvertTo-WikiFwd $dir))); return $null }
    $modeType = 'System.IO.UnixFileMode' -as [type]
    $oldMode = $null
    if (Test-WikiRegularFile $Path) {
        if ($script:WikiOnWindows) {
            if (([int][IO.File]::GetAttributes($Path) -band [int][IO.FileAttributes]::ReadOnly) -ne 0) { Write-WikiErr ((ConvertTo-WikiSafe (ConvertTo-WikiFwd $Path)) + ' is read-only; it was not written'); return $null }
        } elseif ($null -ne $modeType) {
            $oldMode = [int][IO.File]::GetUnixFileMode($Path)
            if (($oldMode -band 128) -eq 0) { Write-WikiErr ((ConvertTo-WikiSafe (ConvertTo-WikiFwd $Path)) + ' is read-only; it was not written'); return $null }
        }
    }
    $fs = $null; $tmp = $null
    for ($try = 0; ($try -lt 20) -and ($null -eq $fs); $try++) {
        $tmp = [IO.Path]::Combine($dir, '.' + [IO.Path]::GetFileName($Path) + '.sumela-tmp.' + [IO.Path]::GetRandomFileName().Replace('.', '').Substring(0, 6))
        try { $fs = [IO.FileStream]::new($tmp, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None) } catch [IO.IOException] { $fs = $null }
    }
    if ($null -eq $fs) { Write-WikiErr ('cannot write ' + (ConvertTo-WikiSafe (ConvertTo-WikiFwd $Path)) + ': cannot create a temporary file in ' + (ConvertTo-WikiSafe (ConvertTo-WikiFwd $dir))); return $null }
    $script:WikiTmp = $tmp
    try {
        try { $fs.Write($Bytes, 0, $Bytes.Length) } finally { $fs.Dispose() }
        if ($null -ne $oldMode) { [IO.File]::SetUnixFileMode($tmp, [Enum]::ToObject($modeType, $oldMode)) }
        return $tmp
    } catch {
        Remove-WikiTmp
        Write-WikiErr ('cannot write ' + (ConvertTo-WikiSafe (ConvertTo-WikiFwd $Path)) + ': ' + $_.Exception.Message)
        return $null
    }
}

function Remove-WikiTmp {
    if ($script:WikiTmp -and [IO.File]::Exists($script:WikiTmp)) { try { [IO.File]::Delete($script:WikiTmp) } catch { } }
    $script:WikiTmp = $null
}

function Move-WikiTmp([string]$Path) {
    # $script:WikiTmp over $Path: a link at $Path is replaced, never followed; a directory is refused.
    if ([IO.Directory]::Exists($Path)) {
        if (([int]([IO.DirectoryInfo]::new($Path)).Attributes -band [int][IO.FileAttributes]::ReparsePoint) -ne 0) { try { [IO.Directory]::Delete($Path) } catch { } }
        else {
            Remove-WikiTmp
            Write-WikiErr ('cannot write ' + (ConvertTo-WikiSafe (ConvertTo-WikiFwd $Path)) + ': it is a directory')
            return $false
        }
    }
    try {
        if ($null -ne ([IO.File].GetMethod('Move', [type[]]@([string], [string], [bool])))) { [IO.File]::Move($script:WikiTmp, $Path, $true) }
        elseif ([IO.File]::Exists($Path)) { [IO.File]::Replace($script:WikiTmp, $Path, [NullString]::Value) }
        else { [IO.File]::Move($script:WikiTmp, $Path) }
        $script:WikiTmp = $null
        return $true
    } catch {
        Remove-WikiTmp
        Write-WikiErr ('cannot write ' + (ConvertTo-WikiSafe (ConvertTo-WikiFwd $Path)) + ': the rename failed: ' + $_.Exception.Message)
        return $false
    }
}

function Write-WikiLf([string]$Path, [string]$Text) {
    if ($null -eq (New-WikiTmpFile $Path ($script:WikiUtf8.GetBytes((ConvertTo-WikiLf $Text))))) { return $false }
    return (Move-WikiTmp $Path)
}

function Get-WikiMissingLines([string]$Path, [string[]]$Lines) {
    $have = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($l in (Read-WikiLines $Path)) { [void]$have.Add($l) }
    $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $missing = [System.Collections.Generic.List[string]]::new()
    foreach ($l in @($Lines)) {
        if ($null -eq $l) { continue }             # no line given is no line required (as bash)
        $w = [string]$l
        if ($w.EndsWith([string][char]13, $script:WikiOrd)) { $w = $w.Substring(0, $w.Length - 1) }
        if (-not $seen.Add($w)) { continue }
        if (-not $have.Contains($w)) { $missing.Add($w) }
    }
    return ,($missing.ToArray())
}

function Test-WikiReread([string]$Path, [string[]]$Lines) {
    if (-not (Test-WikiRegularFile $Path)) { Write-WikiErr ((ConvertTo-WikiSafe (ConvertTo-WikiFwd $Path)) + ' is missing (or not a regular file)'); return $false }
    $missing = Get-WikiMissingLines $Path $Lines
    foreach ($l in $missing) { Write-WikiErr ((ConvertTo-WikiSafe (ConvertTo-WikiFwd $Path)) + ': a line is missing: ' + (ConvertTo-WikiSafe $l)) }
    return ($missing.Length -eq 0)
}

function Write-WikiChecked([string]$Path, [string]$Text, [string[]]$Lines) {
    $tmp = New-WikiTmpFile $Path ($script:WikiUtf8.GetBytes((ConvertTo-WikiLf $Text)))
    if ($null -eq $tmp) { return $false }
    $missing = Get-WikiMissingLines $tmp $Lines
    if ($missing.Length -gt 0) {
        Remove-WikiTmp
        foreach ($l in $missing) { Write-WikiErr ((ConvertTo-WikiSafe (ConvertTo-WikiFwd $Path)) + ': the new text is missing a line: ' + (ConvertTo-WikiSafe $l)) }
        Write-WikiErr ((ConvertTo-WikiSafe (ConvertTo-WikiFwd $Path)) + ' was not written')
        return $false
    }
    if (-not (Move-WikiTmp $Path)) { return $false }
    if (-not (Test-WikiReread $Path $Lines)) { Write-WikiErr ((ConvertTo-WikiSafe (ConvertTo-WikiFwd $Path)) + ' was written, but reading it back misses a line (above)'); return $false }
    return $true
}

# --- Budgets -----------------------------------------------------------------------------------

function Test-WikiNum([string]$v) { return ($v -cmatch '^(0|[1-9][0-9]*)\z') }
function Test-WikiPin([string]$v) { return ([string]::Equals($v, '-', $script:WikiOrd) -or (Test-WikiNum $v)) }

function Read-WikiTsvRows([string]$Text) {
    # Every line of the text with its 1-based number, CR stripped (blank and '#' lines included,
    # so the numbers are awk's FNR).
    $parts = $Text.Split([char]10)
    $n = $parts.Length
    if ($Text.EndsWith($script:WikiLf, $script:WikiOrd)) { $n-- }
    $rows = [System.Collections.Generic.List[object]]::new()
    for ($k = 0; $k -lt $n; $k++) {
        $line = $parts[$k]
        if ($line.EndsWith([string][char]13, $script:WikiOrd)) { $line = $line.Substring(0, $line.Length - 1) }
        $rows.Add([pscustomobject]@{ No = $k + 1; Text = $line })
    }
    return ,($rows.ToArray())
}

function Import-WikiBudgets {
    if ($null -ne $script:WikiBudgets) { return }
    $tsv = $script:WikiToolRoot.TrimEnd('\', '/') + '/scripts/lib/sumela-context-budgets.tsv'
    if (-not (Test-WikiRegularFile $tsv)) { Exit-WikiInternal ('the budgets table is missing, or not a regular file: ' + $tsv) }
    $localName = '.sumela/context-budgets.local.tsv'
    $text = Read-WikiTextFile $tsv
    if ($null -eq $text) { Exit-WikiInternal 'the budgets table is UTF-16; it must be UTF-8' }
    $budgets = [System.Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    foreach ($r in (Read-WikiTsvRows $text)) {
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
    $localText = $null
    if ($local -and ([IO.File]::Exists($local) -or [IO.Directory]::Exists($local))) {
        if (-not (Test-WikiRegularFile $local)) {
            Write-WikiNotice 'budget-local-invalid' ($localName + ' is not a regular file (a link or a device) and was ignored')
        } else {
            $localText = Read-WikiTextFile $local
            if ($null -eq $localText) { Write-WikiNotice 'budget-local-invalid' ($localName + ' is UTF-16 and was ignored (save it as UTF-8)') }
        }
    }
    if ($null -ne $localText) {
        foreach ($r in (Read-WikiTsvRows $localText)) {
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
        Exit-WikiInternal ('no budget ' + $Kind + ' ' + $Key + ' in ' + $script:WikiToolRoot.TrimEnd('\', '/') + '/scripts/lib/sumela-context-budgets.tsv')
    }
    $b = $script:WikiBudgets[$k]
    if ([string]::Equals($Column, 'bytes', $script:WikiOrd)) { return $b.Bytes }
    if ([string]::Equals($Column, 'lines', $script:WikiOrd)) { return $b.Lines }
    if ([string]::Equals($Column, 'max_line', $script:WikiOrd)) { return $b.MaxLine }
    Exit-WikiInternal ("Get-WikiBudget: unknown column '" + $Column + "'")
}

# --- Notices -----------------------------------------------------------------------------------

function Write-WikiNotice([string]$Code, [string]$Text) {
    $Text = ConvertTo-WikiSafe $Text
    if ($null -eq $script:WikiStateDir) {
        # Found once per run; '-' when there is none.
        $script:WikiStateDir = '-'
        $script:WikiStateWhy = 'no state directory'
        $lib = [IO.Path]::Combine($script:WikiToolRoot, 'scripts/lib/sumela-state.ps1')
        if (-not [IO.File]::Exists($lib)) { $script:WikiStateWhy = $lib + ' is missing' }
        else {
            if (-not (Get-Command Get-SumelaStateDir -CommandType Function -ErrorAction SilentlyContinue)) { . $lib }
            $warnings = @()
            $d = $null
            if ($script:WikiRoot) {
                try { $d = Get-SumelaStateDir -Create -Root $script:WikiRoot -WarningVariable warnings -WarningAction SilentlyContinue }
                catch { $warnings += [string]$_.Exception.Message; $d = $null }
            }
            # The state library's warnings are shown, on stderr, as bash shows its messages.
            foreach ($w in @($warnings)) { Write-WikiErrRaw ([string]$w) }
            if ($d) { $script:WikiStateDir = $d }
        }
    }
    if ([string]::Equals($script:WikiStateDir, '-', $script:WikiOrd)) { Write-WikiErr ('notice: ' + $Text + ' (not recorded: ' + $script:WikiStateWhy + ')'); return }
    Write-WikiErr ('notice: ' + $Text)
    $line = $Code + $script:WikiTab + $Text
    $file = [IO.Path]::Combine($script:WikiStateDir, 'wiki-notices')
    if ([IO.File]::Exists($file)) {
        foreach ($l in (Read-WikiLines $file)) { if ([string]::Equals($l, $line, $script:WikiOrd)) { return } }
    }
    if (-not (Get-Command Write-SumelaStateFile -CommandType Function -ErrorAction SilentlyContinue)) { . ([IO.Path]::Combine($script:WikiToolRoot, 'scripts/lib/sumela-state.ps1')) }
    try { Write-SumelaStateFile -Name 'wiki-notices' -Content ($line + $script:WikiLf) -Append -Root $script:WikiRoot }
    catch { Write-WikiErr ('the notice above was not recorded in ' + $file + ': ' + $_.Exception.Message) }
}

# --- git and Git Bash --------------------------------------------------------------------------

function Invoke-WikiGit([string]$Dir, [string[]]$GitArgs, [switch]$Literal) {
    # git -C <dir> <args>, UTF-8 output, a hook's GIT_* cleared, pathspecs literal with -Literal,
    # and nothing the repository configures runs: hooks off (core.hooksPath names a path that
    # cannot exist) and core.fsmonitor=false. Returns ExitCode, Out (stdout, its lines joined with
    # LF) and Err (stderr lines). Never throws for a git failure. [R1-17 review] GIT_CONFIG is
    # cleared (git config would read and write another file) and GIT_NO_LAZY_FETCH=1 set (a
    # partial clone never fetches a missing object; git 2.44 and later), as in bash.
    $ErrorActionPreference = 'Continue'
    $names = @('GIT_DIR', 'GIT_WORK_TREE', 'GIT_COMMON_DIR', 'GIT_INDEX_FILE', 'GIT_PREFIX', 'GIT_LITERAL_PATHSPECS', 'GIT_CONFIG', 'GIT_NO_LAZY_FETCH')
    $saved = @{}
    foreach ($n in $names) {
        $saved[$n] = [Environment]::GetEnvironmentVariable($n)
        [Environment]::SetEnvironmentVariable($n, [NullString]::Value)
    }
    if ($Literal) { [Environment]::SetEnvironmentVariable('GIT_LITERAL_PATHSPECS', '1') }
    [Environment]::SetEnvironmentVariable('GIT_NO_LAZY_FETCH', '1')
    $pre = @('-C', $Dir, '-c', 'core.quotepath=off', '-c', 'core.hooksPath=/dev/null/sumela-wiki-no-hooks', '-c', 'core.fsmonitor=false')
    $prevEnc = $null
    $all = $null
    $code = 1
    $failure = $null
    try {
        try { $prevEnc = [Console]::OutputEncoding; [Console]::OutputEncoding = $script:WikiUtf8 } catch { $prevEnc = $null }
        $all = & git @pre @GitArgs 2>&1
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
    $out = [System.Collections.Generic.List[string]]::new()
    $err = [System.Collections.Generic.List[string]]::new()
    if ($null -ne $failure) { $err.Add([string]$failure) }
    foreach ($o in @($all)) {
        if ($null -eq $o) { continue }
        if ($o -is [System.Management.Automation.ErrorRecord]) { $err.Add(([string]$o).TrimEnd([char]13)) }
        else { $out.Add([string]$o) }
    }
    return [pscustomobject]@{ ExitCode = $code; Out = [string]::Join($script:WikiLf, $out.ToArray()); Err = $err.ToArray() }
}

function Invoke-WikiTopGit([string[]]$GitArgs) {
    # wiki_git: git at the top of the install's work tree, literal pathspecs, nothing configured runs.
    if (-not (Initialize-WikiWorkTree)) { Exit-WikiInternal ('wiki_git: ' + (ConvertTo-WikiSafe $script:WikiRoot) + ' is not in a git work tree') }
    return (Invoke-WikiGit $script:WikiTop $GitArgs -Literal)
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
    # Runs sumela-wiki.sh --argv-file <file> with Get-GitBash's bash in the current location,
    # holding this process's standard handles (its output reaches the caller unconverted), and
    # returns its exit code. <file> holds [-C <the -C given to this run>] and the arguments as
    # NUL-terminated UTF-8 strings: bash resolves the -C as this run did.
    $bash = Get-GitBash
    if (-not $bash) {
        if ($script:WikiOnWindows) { Exit-WikiRefuse ('Git for Windows bash not found; install Git for Windows (' + $script:WikiGitBashWhy + '). ' + $script:WikiSub + ' changes files and runs sumela-wiki.sh with Git Bash, never bash from PATH, which may be WSL. Nothing was done.') }
        Exit-WikiRefuse ('bash not found (' + $script:WikiGitBashWhy + '): ' + $script:WikiSub + ' changes files and runs sumela-wiki.sh with bash. Nothing was done.')
    }
    $argv = [System.Collections.Generic.List[string]]::new()
    if (($null -ne $ExecutionContext.SessionState.PSVariable.Get('script:WikiC')) -and $script:WikiC) {
        $c = [string]$script:WikiC
        if ($script:WikiOnWindows) { $c = $c.Replace('\', '/') }
        $argv.Add('-C'); $argv.Add($c)
    }
    foreach ($a in @($Arguments)) { if ($null -eq $a) { $argv.Add('') } else { $argv.Add([string]$a) } }
    foreach ($a in $argv) {
        # The file separates the arguments with NUL: one that holds a NUL would arrive as two.
        if ($a.IndexOf([char]0) -ge 0) { Exit-WikiUsage ('an argument holds a NUL character, which cannot reach bash intact: ' + (ConvertTo-WikiSafe $a)) }
    }
    $ms = [IO.MemoryStream]::new()
    foreach ($a in $argv) { $b = $script:WikiUtf8.GetBytes($a); $ms.Write($b, 0, $b.Length); $ms.WriteByte(0) }
    $file = [IO.Path]::Combine((Get-WikiRT), 'argv.' + [IO.Path]::GetRandomFileName())
    try {
        $fs = [IO.FileStream]::new($file, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
        try { Set-WikiUnixMode $file 384; $bytes = $ms.ToArray(); $fs.Write($bytes, 0, $bytes.Length) } finally { $fs.Dispose() }
    } catch { Exit-WikiInternal ('cannot write the argument file for Git Bash: ' + $_.Exception.Message) }
    $list = @([IO.Path]::Combine($script:WikiToolDir, 'sumela-wiki.sh'), '--argv-file', $file)
    $psi = [System.Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = $bash
    $psi.WorkingDirectory = $ExecutionContext.SessionState.Path.CurrentFileSystemLocation.ProviderPath
    $psi.UseShellExecute = $false
    if ($script:WikiOnWindows) {
        # Every argument (a path) in double quotes, as Git for Windows prints it (C:/x): started
        # from a Windows process, Git Bash's MSYS2 runtime also takes ' as a quote and expands *, ?
        # and [ in an unquoted argument. A path cannot hold a double quote.
        $psi.Arguments = [string]::Join(' ', @($list | ForEach-Object { '"' + ([string]$_).Replace('\', '/') + '"' }))
    } else {
        foreach ($a in $list) { $psi.ArgumentList.Add($a) }
    }
    if ($script:WikiGitBashExtraPath) { $psi.EnvironmentVariables['PATH'] = $script:WikiGitBashExtraPath + [IO.Path]::PathSeparator + $psi.EnvironmentVariables['PATH'] }
    try {
        try { $p = [Diagnostics.Process]::Start($psi) }
        catch { Exit-WikiInternal ('cannot start ' + $bash + ': ' + $_.Exception.Message) }
        $p.WaitForExit()
        return $p.ExitCode
    } finally {
        try { [IO.File]::Delete($file) } catch { }
    }
}
