<#
.SYNOPSIS
    The framework's pinned scripts and hooks, checked out again with LF line ends (migration
    steps 0.20.0-02 and 0.20.0-03). Twin of scripts/lib/sumela-eol.sh: the same checks, output and
    exit codes.
.DESCRIPTION
    Run from the install root. "Pinned": every tracked file under scripts/ and .sumela/ whose eol
    attribute is lf, once .gitattributes holds every line of scripts/lib/sumela-gitattributes.list.
      -Pins          prints "pins ok", or each list line .gitattributes lacks (exit 1).
      -AddPins       adds to .gitattributes (created when absent) each list line it lacks as a
                     whole line, in the list's order: at the end of the block under the comment
                     line sumela-eol.sh calls MARKER, so a rule the project wrote after that block
                     still wins; with no such line, at the end of the file, below a blank line and
                     that comment. It uses the file's own line ends (CRLF when most lines have it),
                     changes no other byte, names each line added, and ends with "pins ok"; a
                     second run adds nothing. It refuses, changing nothing, when .gitattributes is
                     a link, not a regular file, read-only or UTF-16 (git reads none of its rules
                     then). It stages nothing. Setup runs it too.
      -Check         prints "crlf=<n> missing=<m> unreadable=<u> pending=<w>": pinned files
                     holding a CR byte their index entry does not hold, pinned files that are not a
                     regular file in the working tree, pinned files that cannot be read, and (with
                     -AllWorktrees) worktrees that lack the pins.
      -Recheckout    first checks every pinned file and refuses, changing nothing, while one is
                     missing or unreadable, or one that holds a CR is hidden from git status
                     (assume-unchanged, skip-worktree), unmerged, committed with CRLF line ends, or
                     different from its index entry (compared through the eol rules, by hash: a
                     local change). Then, file by file, it writes the LF bytes into a temporary
                     copy beside the file, checks that they hash to the index entry exactly, and
                     replaces the file with it. A read-only file, or one that cannot be replaced,
                     is left as it was and named; the others are still done. Last, the index's
                     cached file sizes and times are refreshed for every pinned file whose content
                     equals its entry (never its content or mode), on every run, so a re-run
                     repairs an earlier failed refresh. Nothing is deleted, and git runs no hook.
      -AllWorktrees  with -Check or -Recheckout: the install in every worktree of the repository,
                     this one first. A worktree whose directory is gone is skipped; one that lacks
                     the pins is named as pending and counted, so the step's verify fails until it
                     merges the upgrade or is removed.
    Exit: 0 done; 1 refused, a file left, no pins here, or not a git checkout; 2 usage.
.NOTES
    Keep this file ASCII-only: Windows PowerShell 5.1 reads a script without a BOM as ANSI.
    Dot-sourced (. sumela-eol.ps1), it only defines its functions: tests/test_migration_notes.sh
    calls Complete-Replace that way.
#>
param([switch]$Pins, [switch]$AddPins, [switch]$Check, [switch]$Recheckout, [switch]$AllWorktrees)

# Native stderr must never stop the run (Windows PowerShell 5.1 turns it into error records).
$ErrorActionPreference = 'Continue'
$ord = [StringComparison]::Ordinal
$latin1 = [System.Text.Encoding]::GetEncoding(28591)
$listRel = 'scripts/lib/sumela-gitattributes.list'

function Get-Here { return (Get-Location -PSProvider FileSystem).ProviderPath }
function Get-Full([string]$Rel) { return [IO.Path]::Combine((Get-Here), $Rel) }
function Clear-ReadOnly([string]$Full) {
    try {
        $a = [IO.File]::GetAttributes($Full)
        if (($a -band [IO.FileAttributes]::ReadOnly) -ne 0) { [IO.File]::SetAttributes($Full, ($a -band (-bnot [IO.FileAttributes]::ReadOnly))) }
    } catch { }
}
# Complete-Replace <full> <tmp>: the state after a replace attempt, made true. While the file is
# still there, the temporary copy is removed ("kept"; "stranded" when it cannot be). When the file
# is gone (Windows' ReplaceFile can fail with 1176 or 1177 after it removed the original), the
# copy, whose bytes were checked, is moved into place ("moved"; "stranded" when it cannot be).
function Complete-Replace([string]$Full, [string]$Tmp) {
    if (-not [IO.File]::Exists($Tmp)) { if ([IO.File]::Exists($Full)) { return 'kept' } else { return 'gone' } }
    if ([IO.File]::Exists($Full)) {
        Clear-ReadOnly $Tmp
        try { [IO.File]::Delete($Tmp) } catch { }
        if ([IO.File]::Exists($Tmp)) { return 'stranded' }
        return 'kept'
    }
    try { [IO.File]::Move($Tmp, $Full) } catch { }
    if ([IO.File]::Exists($Full)) { return 'moved' }
    return 'stranded'
}
if ($MyInvocation.InvocationName -eq '.') { return }

# Windows PowerShell 5.1 does not always start in the directory it is started in. It reads that
# path as a wildcard pattern: with [ or ] in it, 5.1 starts in its own program directory, in
# another directory the pattern matches, or elsewhere. A path whose last part is a device name
# (con, nul, aux, prn, com1, lpt1 and the like) can leave it in its program directory too. The
# process directory still names the right one. When the command line started this script (it
# names the script), go back there, and stop if that fails. A location asked for with pwsh 7's
# -WorkingDirectory (-wd) is kept. So is a running session's when it calls this script, unless
# that session's own command line names this script too (-NoExit -File, or the ISE opened on
# the file): then the session goes back to the directory it was started in.
# 5.1 reads the script path on its command line as a pattern too: when the directory part
# matches another directory that holds a file of the same name, 5.1 can run that file instead,
# and no line of the named script runs. pwsh 7 runs the named file, so only Windows PowerShell
# acts on this. A copy run that way finds on the command line an existing file whose path holds
# [ or ] and, read as a pattern, matches its own path: it stops with exit 1, naming both, before
# it reads or writes anything. A Windows PowerShell session whose command line names such a file
# stops the same way if it calls this copy later. A -Command start (Explorer's Run with
# PowerShell) has the script path inside the command text, not as an argument of its own, so
# this guard does nothing there.
$sumelaStartDir = [Environment]::CurrentDirectory
$sumelaCase = [StringComparison]::Ordinal
if ([IO.Path]::DirectorySeparatorChar -eq '\') { $sumelaCase = [StringComparison]::OrdinalIgnoreCase }
$sumelaNamed = $null
foreach ($sumelaArg in [Environment]::GetCommandLineArgs()) {
    $sumelaKey = $sumelaArg.TrimStart('-', '/').ToLowerInvariant()
    if (($sumelaKey.Length -ge 2) -and ($sumelaKey.Length -lt $sumelaArg.Length) -and (($sumelaKey -eq 'wd') -or 'workingdirectory'.StartsWith($sumelaKey, [StringComparison]::Ordinal))) { break }
    try { $sumelaFull = [IO.Path]::GetFullPath([IO.Path]::Combine($sumelaStartDir, $sumelaArg)); $sumelaSelf = [string]::Equals($sumelaFull, [IO.Path]::GetFullPath($PSCommandPath), $sumelaCase) } catch { continue }
    if (-not $sumelaSelf) {
        try { if (($null -eq $sumelaNamed) -and ($sumelaFull.IndexOfAny([char[]]'[]') -ge 0) -and [IO.File]::Exists($sumelaFull) -and ([IO.Path]::GetFullPath($PSCommandPath) -like $sumelaFull)) { $sumelaNamed = $sumelaFull } } catch { }
        continue
    }
    $sumelaNamed = $null
    if (-not [string]::Equals((Get-Location -PSProvider FileSystem).ProviderPath.TrimEnd('\', '/'), $sumelaStartDir.TrimEnd('\', '/'), $sumelaCase)) {
        try { Set-Location -LiteralPath $sumelaStartDir -ErrorAction Stop }
        catch { [Console]::Error.WriteLine([IO.Path]::GetFileName($PSCommandPath) + ': cannot go back to ' + $sumelaStartDir + ', the directory it was started in: ' + $_.Exception.Message); exit 1 }
    }
    break
}
if (($null -ne $sumelaNamed) -and -not [string]::Equals([string]$PSVersionTable.PSEdition, 'Core', [StringComparison]::Ordinal)) {
    $sumelaWay = 'Run ' + $sumelaNamed + ' with pwsh 7'
    if ([IO.File]::Exists([IO.Path]::ChangeExtension($sumelaNamed, '.sh'))) { $sumelaWay += ', or ' + [IO.Path]::ChangeExtension($sumelaNamed, '.sh') + ' with Git Bash' }
    [Console]::Error.WriteLine([IO.Path]::GetFileName($PSCommandPath) + ': stopped before reading anything. The command line names ' + $sumelaNamed + ', but this is ' + $PSCommandPath + ': Windows PowerShell reads the [ ] in that path as a wildcard and can run another file that matches it. ' + $sumelaWay + '.')
    exit 1
}

$nModes = 0
foreach ($m in @($Pins.IsPresent, $AddPins.IsPresent, $Check.IsPresent, $Recheckout.IsPresent)) { if ($m) { $nModes++ } }
if ($nModes -ne 1 -or (($Pins.IsPresent -or $AddPins.IsPresent) -and $AllWorktrees.IsPresent)) {
    [Console]::Error.WriteLine('usage: sumela-eol.ps1 -Pins | -AddPins | -Check [-AllWorktrees] | -Recheckout [-AllWorktrees]'); exit 2
}

# The list lines .gitattributes (here) lacks, as whole lines, CRs aside.
function Get-PinsReport {
    $out = New-Object System.Collections.Generic.List[string]
    $list = Get-Full $listRel
    if (-not [IO.File]::Exists($list)) { $out.Add("$listRel is missing"); return ,$out }
    $have = @()
    $ga = Get-Full '.gitattributes'
    if ([IO.File]::Exists($ga)) { $have = $latin1.GetString([IO.File]::ReadAllBytes($ga)).Replace([string][char]13, '').Split([char]10) }
    foreach ($l in $latin1.GetString([IO.File]::ReadAllBytes($list)).Replace([string][char]13, '').Split([char]10)) {
        if ($l -match '^\s*(#|$)') { continue }
        if (-not ($have -ccontains $l)) { $out.Add("missing from .gitattributes: $l") }
    }
    return ,$out
}
if ($Pins) {
    $r = Get-PinsReport
    if ($r.Count -eq 0) { 'pins ok'; exit 0 }
    foreach ($x in $r) { $x }
    exit 1
}

# -AddPins (header), on the .gitattributes here. The text is read and written as Latin-1, a byte a
# character, so every byte it does not add stays as it is.
function Add-Pins {
    $no = 'refused, nothing was changed: '
    $f = Get-Full '.gitattributes'
    $listFile = Get-Full $listRel
    if (-not [IO.File]::Exists($listFile)) { $no + "$listRel is missing"; $script:rc = 1; return }
    $attr = -1; try { $attr = [int](New-Object IO.FileInfo $f).Attributes } catch { $attr = -1 }
    if ($attr -ne -1 -and ($attr -band [int][IO.FileAttributes]::ReparsePoint) -ne 0) { $no + '.gitattributes is a symbolic link, which git does not follow: make it a regular file first'; $script:rc = 1; return }
    $text = ''
    $there = [IO.File]::Exists($f)
    if ([IO.Directory]::Exists($f)) { $no + '.gitattributes is not a regular file'; $script:rc = 1; return }
    if ($there) {
        $ok = ($attr -band [int][IO.FileAttributes]::ReadOnly) -eq 0
        try { $text = $latin1.GetString([IO.File]::ReadAllBytes($f)) } catch { $ok = $false }
        if (-not $ok) { $no + '.gitattributes is read-only or cannot be read'; $script:rc = 1; return }
        if ($text.IndexOf([char]0) -ge 0) { $no + '.gitattributes holds NUL bytes (UTF-16?), so git reads no rule in it: save it as UTF-8 first'; $script:rc = 1; return }
    }
    $pre = 'missing from .gitattributes: '
    $miss = @((Get-PinsReport) | ForEach-Object { $_.Substring($pre.Length) })
    if ($miss.Count -eq 0) { 'pins ok'; return }
    $lf = [string][char]10; $cr = [string][char]13
    $marker = $latin1.GetString((New-Object System.Text.UTF8Encoding $false).GetBytes('# SumelaOS ' + [char]0x2014 + ' LF line ends for framework files: bash in WSL, Linux or macOS cannot run them with CRLF'))
    $listed = @($latin1.GetString([IO.File]::ReadAllBytes($listFile)).Replace($cr, '').Split([char]10) | Where-Object { $_ -notmatch '^\s*(#|$)' })
    # $end: where the added lines go; the end of the block (the marker and the list lines right below it), else of the file
    $total = 0; $crs = 0; $end = -1; $on = $false; $p = 0
    while ($p -lt $text.Length) {
        $q = $text.IndexOf([char]10, $p); $next = if ($q -lt 0) { $text.Length } else { $q + 1 }
        $l = $text.Substring($p, $next - $p).TrimEnd([char]10)
        $total++; if ($l.EndsWith($cr, $ord)) { $crs++; $l = $l.Substring(0, $l.Length - 1) }
        if ($end -lt 0 -and [string]::Equals($l, $marker, $ord)) { $end = $next; $on = $true }
        elseif ($on) { if ($listed -ccontains $l) { $end = $next } else { $on = $false } }
        $p = $next
    }
    $nl = $lf; if ($crs * 2 -gt $total) { $nl = $cr + $lf }
    $add = ''
    if ($end -lt 0) { $end = $text.Length; if ($text.Length -gt 0) { $add = $nl }; $add += $marker + $nl }
    foreach ($l in $miss) { $add += $l + $nl }
    if ($end -gt 0 -and $text[$end - 1] -ne [char]10) { $add = $nl + $add }      # an unterminated last line is ended first
    $new = $text.Substring(0, $end) + $add + $text.Substring($end)
    $tmp = $f + '.sumela-tmp.' + $PID
    try {
        if ($there) { [IO.File]::Copy($f, $tmp, $true) }                           # mode and attributes
        [IO.File]::WriteAllBytes($tmp, $latin1.GetBytes($new))
        if ($there) { [IO.File]::Replace($tmp, $f, [NullString]::Value) } else { [IO.File]::Move($tmp, $f) }
    } catch {
        $state = Complete-Replace $f $tmp
        if ($state -ne 'moved') {
            if ($state -eq 'stranded') { "refused: .gitattributes could not be replaced; its new text is in $tmp" } else { $no + 'cannot replace .gitattributes' }
            $script:rc = 1; return
        }
    }
    foreach ($l in $miss) { "added to .gitattributes: $l" }
    $r = Get-PinsReport
    if ($r.Count -eq 0) { 'pins ok' } else { foreach ($x in $r) { $x }; $script:rc = 1 }
}
if ($AddPins) { $script:rc = 0; Add-Pins; exit $script:rc }

try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false } catch { }
$env:GIT_LITERAL_PATHSPECS = '1'

function Get-Pinned {
    $raw = [string]::Join("`n", @(& git -c core.quotepath=off ls-files -z --eol -- scripts .sumela))
    $res = New-Object System.Collections.Generic.List[object]
    foreach ($r in $raw.Split([char]0)) {
        $t = $r.IndexOf([char]9)
        if ($t -lt 0) { continue }
        $i = $r.Substring(0, $t)
        if ($i.Contains('eol=lf')) { $res.Add(@($r.Substring($t + 1), $i)) }
    }
    return ,$res
}
function Get-IndexEntry([string]$Rel) {
    $f = ([string](@(& git ls-files -s -v -- $Rel) | Select-Object -First 1)).Split([char[]]@([char]32, [char]9))
    if ($f.Count -lt 4) { return @('', '', '', '') }
    return @($f[0], $f[1], $f[2], $f[3])
}
# missing, unreadable, clean (no CR, or exactly the committed bytes of a -text blob) or cr
function Get-FileState([string]$Rel, [string]$Info) {
    $full = Get-Full $Rel
    if (-not [IO.File]::Exists($full)) { return 'missing' }
    if (([IO.File]::GetAttributes($full) -band [IO.FileAttributes]::ReparsePoint) -ne 0) { return 'missing' }
    try { $b = [IO.File]::ReadAllBytes($full) } catch { return 'unreadable' }
    if ([Array]::IndexOf($b, [byte]13) -lt 0) { return 'clean' }
    if ($Info.StartsWith('i/-text ', $ord)) {
        $e = Get-IndexEntry $Rel
        $h = [string](@(& git hash-object --no-filters -- $Rel 2>$null) | Select-Object -First 1)
        if ([string]::Equals($h, $e[2], $ord)) { return 'clean' }
    }
    return 'cr'
}

function Invoke-CheckTree {
    $c = @{ crlf = 0; missing = 0; unreadable = 0 }
    foreach ($e in (Get-Pinned)) {
        $s = Get-FileState $e[0] $e[1]
        if ($s -eq 'cr') { $c.crlf++ } elseif ($s -eq 'missing') { $c.missing++ } elseif ($s -eq 'unreadable') { $c.unreadable++ }
    }
    return $c
}

# The index still holds the CRLF copies' sizes and times, and git takes a changed size for a
# change without reading the file, so git status would call a rewritten file modified. Every
# pinned file git lists that way, unflagged, regular, CR-free and equal to its index entry through
# the eol rules (each rewritten one, and any an earlier run left) gets its entry written back with
# its own mode and blob, which only clears the cached size and time; then
# `git update-index -q --refresh` reads them again. No content or mode is ever staged. An entry
# with the empty blob is left alone: an intent-to-add entry (git add -N) has it, and --cacheinfo
# would stage it. --cacheinfo reads its path from the top of the repository, not from here, so
# the path gets this directory's prefix: without it, an install in a subdirectory would write
# its blob over the entry of a same-named file at the top.
function Invoke-RefreshTree($Pinned) {
    $ok = $true
    $tprefix = [string](@(& git rev-parse --show-prefix 2>$null) | Select-Object -First 1)
    if ($LASTEXITCODE -ne 0) { return $false }
    $emptyFile = [IO.Path]::GetTempFileName()
    $empty = [string](@(& git hash-object -t blob --no-filters -- $emptyFile 2>$null) | Select-Object -First 1)
    try { [IO.File]::Delete($emptyFile) } catch { }
    $set = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach ($e in $Pinned) { [void]$set.Add([string]$e[0]) }
    $raw = [string]::Join("`n", @(& git diff-files --name-only -z --relative -- scripts .sumela 2>$null))
    foreach ($f in $raw.Split([char]0)) {
        if ($f.Length -eq 0 -or -not $set.Contains($f)) { continue }
        if ((Get-FileState $f 'i/lf ') -ne 'clean') { continue }
        $x = Get-IndexEntry $f
        if (-not [string]::Equals($x[0], 'H', $ord) -or -not [string]::Equals($x[3], '0', $ord)) { continue }
        if ($empty.Length -eq 0 -or [string]::Equals($x[2], $empty, $ord)) { continue }
        $h = [string](@(& git -c core.safecrlf=false hash-object -- $f 2>$null) | Select-Object -First 1)
        if (-not [string]::Equals($h, $x[2], $ord)) { continue }
        & git update-index --cacheinfo $x[1] $x[2] ($tprefix + $f) *> $null
        if ($LASTEXITCODE -ne 0) { $ok = $false }
    }
    & git update-index -q --refresh *> $null
    if ($LASTEXITCODE -ne 0) { $ok = $false }
    return $ok
}

function Invoke-RecheckoutTree {
    $problems = New-Object System.Collections.Generic.List[string]
    $work = New-Object System.Collections.Generic.List[object]
    $pinned = Get-Pinned
    foreach ($e in $pinned) {
        $p = $e[0]; $i = $e[1]
        $s = Get-FileState $p $i
        if ($s -eq 'missing') { $problems.Add("  missing from the working tree, or not a regular file: $p (git checkout -- <path> brings it back)"); continue }
        if ($s -eq 'unreadable') { $problems.Add("  cannot be read: $p (check its permissions, or whether another program holds it)"); continue }
        if ($s -eq 'clean') { continue }
        if ($i.StartsWith('i/crlf ', $ord) -or $i.StartsWith('i/mixed ', $ord)) {
            $problems.Add("  committed with CRLF line ends, so a checkout keeps them: $p (renormalize it in a commit: git add --renormalize -- <path>)"); continue
        }
        if ($i.StartsWith('i/none ', $ord)) { $problems.Add("  has local changes (its index entry is empty, or it was added with git add -N): $p (commit or stash them)"); continue }
        if (-not $i.StartsWith('i/lf ', $ord)) { $problems.Add("  holds a CR, and its index entry is not plain text ($i): $p"); continue }
        $x = Get-IndexEntry $p
        $tag = $x[0]; $fmode = $x[1]; $sha = $x[2]; $stage = $x[3]
        if (-not [string]::Equals($tag, 'H', $ord)) {
            $problems.Add("  hidden from git status (flag $($tag): assume-unchanged or skip-worktree), so a change in it would be lost: $p (git update-index --no-assume-unchanged --no-skip-worktree -- <path>, then check it)"); continue
        }
        if (-not [string]::Equals($stage, '0', $ord)) { $problems.Add("  unmerged: $p"); continue }
        if (-not (@('100644', '100755') -ccontains $fmode)) { $problems.Add("  not a regular file in the index (mode $($fmode)): $p"); continue }
        $h = [string](@(& git -c core.safecrlf=false hash-object -- $p 2>$null) | Select-Object -First 1)
        if (-not [string]::Equals($h, $sha, $ord)) { $problems.Add("  has local changes: $p (commit or stash them)"); continue }
        $work.Add(@($p, $sha))
    }
    if ($problems.Count -gt 0) {
        'refused, nothing was changed:'
        foreach ($x in $problems) { $x }
        return 1
    }
    # File by file, never deleting one.
    $done = 0
    $left = New-Object System.Collections.Generic.List[string]
    foreach ($w in $work) {
        $p = $w[0]; $full = Get-Full $p; $tmp = $full + '.sumela-tmp.' + $PID
        if (([IO.File]::GetAttributes($full) -band [IO.FileAttributes]::ReadOnly) -ne 0) {
            $left.Add("  not rewritten, left as it was (read-only): $p"); continue
        }
        $replaced = $false
        try {
            [IO.File]::Copy($full, $tmp, $true)                                    # mode and attributes
            Clear-ReadOnly $tmp
            $bytes = $latin1.GetBytes($latin1.GetString([IO.File]::ReadAllBytes($full)).Replace([string][char]13, ''))
            [IO.File]::WriteAllBytes($tmp, $bytes)
            $h = [string](@(& git hash-object --no-filters -- $tmp 2>$null) | Select-Object -First 1)
            if ([string]::Equals($h, $w[1], $ord)) {
                [IO.File]::Replace($tmp, $full, [NullString]::Value)             # $null would arrive as ''
                $replaced = $true
            }
        } catch { $replaced = $false }
        $state = Complete-Replace $full $tmp
        if ($replaced -and $state -eq 'kept') { $done++; continue }
        if ($state -eq 'moved') { $done++; $left.Add("  rewritten, though its replace was interrupted (the checked copy was moved into place): $p; the original may remain in the same folder under another name Windows gave it (delete it once this file checks out)"); continue }
        if ($state -eq 'stranded' -and [IO.File]::Exists($full)) { $left.Add("  not rewritten, left as it was: $p; a temporary copy is left beside it: $tmp (delete it)"); continue }
        if ($state -eq 'stranded') { $left.Add("  NOT IN PLACE: $p; its checked LF copy is $tmp (move it back to $p)"); continue }
        $left.Add("  not rewritten, left as it was: $p")
    }
    if (-not (Invoke-RefreshTree $pinned)) { $left.Add('  the index could not be refreshed (git status shows rewritten files as modified, with no diff, until this step runs again)') }
    if ($work.Count -eq 0) { 'crlf=0: nothing to check out again' } else { "checked out again with LF: $done files" }
    if ($left.Count -gt 0) { foreach ($x in $left) { $x }; return 1 }
    return 0
}

$top = [string](@(& git rev-parse --show-toplevel 2>$null) | Select-Object -First 1)
if ($LASTEXITCODE -ne 0 -or $top.Length -eq 0) { "not a git checkout: $(Get-Here)"; exit 1 }
$prefix = [string](@(& git rev-parse --show-prefix 2>$null) | Select-Object -First 1)
$here = Get-Here
$script:rc = 0
$script:tot = @{ crlf = 0; missing = 0; unreadable = 0; pending = 0 }
$cmp = [StringComparison]::Ordinal
if ([string]::Equals([string]$env:OS, 'Windows_NT', $ord)) { $cmp = [StringComparison]::OrdinalIgnoreCase }

function Invoke-OneTree([string]$Dir, [string]$Label, [bool]$Current) {
    if ($Label.Length -gt 0) { "worktree $($Label):" }
    try { Set-Location -LiteralPath $Dir -ErrorAction Stop } catch { "  skipped: cannot enter $Dir"; if ($Current) { $script:rc = 1 }; return }
    try {
        $pr = Get-PinsReport
        if ($pr.Count -gt 0) {
            if ($Current) {
                'this checkout lacks the LF pins of repo step 0.20.0-02 (or lines a later release added; -AddPins adds them in the upgrade): pull the merged upgrade first'
                foreach ($x in $pr) { $x }
                $script:rc = 1
            } else {
                $script:tot.pending++
                '  pending: this worktree lacks the LF pins (its branch predates the upgrade). Merge the upgrade into its branch, or remove the worktree (git worktree remove <path>), then run this step again; once the step is recorded, run it directly: powershell -NoProfile -File scripts/lib/sumela-eol.ps1 -Recheckout -AllWorktrees'
            }
            return
        }
        if ($Check) {
            $c = Invoke-CheckTree
            $script:tot.crlf += $c.crlf; $script:tot.missing += $c.missing; $script:tot.unreadable += $c.unreadable
            if ($Label.Length -gt 0) { "  crlf=$($c.crlf) missing=$($c.missing) unreadable=$($c.unreadable)" }
        } else {
            $out = @(Invoke-RecheckoutTree)
            $code = $out[$out.Count - 1]
            for ($j = 0; $j -lt $out.Count - 1; $j++) { $out[$j] }
            if ($code -ne 0) { $script:rc = 1 }
        }
    } finally { Set-Location -LiteralPath $here }
}

if (-not $AllWorktrees) {
    Invoke-OneTree $here '' $true
} else {
    $topFull = [IO.Path]::GetFullPath($top)
    Invoke-OneTree $here $topFull $true
    # The other worktrees, from `git worktree list --porcelain -z` (a NUL ends each line; an empty
    # field ends each record): not the bare entry, not this one; one whose directory is gone is named.
    $raw = [string]::Join("`n", @(& git worktree list --porcelain -z 2>$null))
    $wts = New-Object System.Collections.Generic.List[string]
    $cur = ''; $skip = $false
    foreach ($f in ($raw.Split([char]0))) {
        if ($f.StartsWith('worktree ', $ord)) { $cur = $f.Substring(9); $skip = $false }
        elseif ($f -ceq 'bare') { $skip = $true }
        elseif ($f.Length -eq 0) { if ($cur.Length -gt 0 -and -not $skip) { $wts.Add($cur) }; $cur = '' }
    }
    if ($cur.Length -gt 0 -and -not $skip) { $wts.Add($cur) }
    foreach ($w in $wts) {
        $wf = [IO.Path]::GetFullPath($w)
        if ([string]::Equals($wf.TrimEnd('\', '/'), $topFull.TrimEnd('\', '/'), $cmp)) { continue }
        if (-not [IO.Directory]::Exists($wf)) { "worktree $($wf):"; '  skipped: its directory is gone (git worktree prune forgets it)'; continue }
        $d = [IO.Path]::Combine($wf, $prefix)
        # No SumelaOS there (its .sumela/VERSION is absent): nothing to fix, nothing pending. A branch
        # on an older release has the install, so it lacks only the pins and counts as pending.
        if (-not [IO.File]::Exists([IO.Path]::Combine($d, '.sumela/VERSION'))) {
            $at = if ($prefix.Length -gt 0) { $prefix } else { 'the top' }
            "worktree $($wf):"; "  skipped: no SumelaOS install at $at in it"; continue
        }
        Invoke-OneTree $d $wf $false
    }
}
# The total, only when every count could be taken here.
if ($Check -and $script:rc -eq 0) { "crlf=$($script:tot.crlf) missing=$($script:tot.missing) unreadable=$($script:tot.unreadable) pending=$($script:tot.pending)" }
exit $script:rc
