# tests/test_sync_mirrors.ps1 - scripts/sync-mirrors.ps1 writes what scripts/sync-mirrors.sh writes.
#
# sync-mirrors.ps1 used to hold its marker's em dash as UTF-8 text, so Windows PowerShell 5.1
# could not parse it, and read and wrote with Get-Content/Set-Content, which use ANSI there. It is
# ASCII-only now and reads and writes UTF-8 without a BOM through [IO.File], with LF line ends.
#   t_init_writes_the_expected_bytes   -Init scaffolds each listed mirror: header, BEGIN line (its
#                                      em dash in UTF-8), the prompt (non-ASCII text, a non-BMP
#                                      character), END line, one final LF; an existing file is left
#   t_check                            -Check: 0 on an in-sync mirror (also in-process, as
#                                      status.ps1 runs it), 1 on a drifted one, and nothing written
#   t_sync_rewrites_only_the_block     sync replaces the block and keeps the wrapper around it
#                                      (non-ASCII, CRLF lines read as LF, trailing blank lines
#                                      dropped as the bash twin drops them); then -Check says 0
#   t_not_utf8_is_refused              a mirror that is not UTF-8 is named and left byte for byte
#                                      (the bash twin's Python stops on it too), the other mirror
#                                      is still synced, exit 1; a prompt that is not UTF-8 stops
#                                      the run before anything is written
#   t_write_failure_stops              a mirror that cannot be written (read-only) is named, and the
#                                      run stops with exit 1 before the next mirror, as the bash
#                                      twin's Python stops
#   t_bracketed_path                   a project whose path holds [ ] is found and checked (no
#                                      cmdlet reads its path as a wildcard), also when the run
#                                      starts where Windows PowerShell 5.1 starts in such a
#                                      directory (its own program directory)
#   t_twins_agree                      the bash twin (bash and python3, when both are here) writes
#                                      the same bytes for -Init and sync, and the two -Check each
#                                      other's output; on Windows the twins are compared without CRs
#                                      (Windows Python writes CRLF)
# Under pwsh 7 every child runs with Windows PowerShell 5.1's ANSI default emulated (cp1252 through
# $PSDefaultParameterValues); under 5.1 the real default applies.
#
# Keep this file ASCII-only: the non-ASCII fixture text is built from char codes.
# Run:  pwsh -NoProfile -File tests/test_sync_mirrors.ps1   (or: powershell -NoProfile -File ...)
# Exit 0 = all assertions passed, 1 = a failure (printed above).

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$repoRoot = Split-Path -Parent $PSScriptRoot
$toolPs = Join-Path $repoRoot 'scripts/sync-mirrors.ps1'
$toolSh = (Join-Path $repoRoot 'scripts/sync-mirrors.sh').Replace('\', '/')

$script:pass = 0
$script:fail = 0
function Ok([string]$m) { Write-Host "  PASS  $m"; $script:pass++ }
function Bad([string]$m) { Write-Host "  FAIL  $m"; $script:fail++ }
function Skip([string]$m) { Write-Host "  SKIP  $m" }
function Same([string]$label, $expected, $got) {
    if ([string]::Equals([string]$expected, [string]$got, [StringComparison]::Ordinal)) { Ok $label } else { Bad "$label (expected '$expected', got '$got')" }
}
$utf8 = New-Object System.Text.UTF8Encoding $false
$latin1 = [System.Text.Encoding]::GetEncoding(28591)
$hostExe = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
$onWindows = [string]::Equals([string]$env:OS, 'Windows_NT', [StringComparison]::Ordinal)
$LF = [string][char]10
$EM = [string][char]0x2014
$TR = [string][char]0x015E + [char]0x0131 + [char]0x011F + [char]0x0130 + [char]0x00FC
$NONBMP = [char]::ConvertFromUtf32(0x1F600)

function Write-Bytes([string]$Path, [string]$Text) {
    $dir = [IO.Path]::GetDirectoryName($Path)
    if (-not [IO.Directory]::Exists($dir)) { [void][IO.Directory]::CreateDirectory($dir) }
    [IO.File]::WriteAllBytes($Path, $utf8.GetBytes($Text))
}
# A file's bytes as a string of the same length (one char per byte).
function Get-ByteText([string]$Path) { return $latin1.GetString([IO.File]::ReadAllBytes($Path)) }
function Get-Utf8ByteText([string]$Text) { return $latin1.GetString($utf8.GetBytes($Text)) }
function Invoke-Child([string]$Exe, [string[]]$ArgList, [string]$Dir) {
    # Arguments here hold no double quote (one with a space is quoted). stdin is closed at once.
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Exe
    $psi.Arguments = [string]::Join(' ', @($ArgList | ForEach-Object { if ($_.IndexOf(' ') -ge 0) { '"' + $_ + '"' } else { $_ } }))
    $psi.WorkingDirectory = $Dir
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = $utf8
    $psi.StandardErrorEncoding = $utf8
    $p = [System.Diagnostics.Process]::Start($psi)
    $o = $p.StandardOutput.ReadToEndAsync()
    $e = $p.StandardError.ReadToEndAsync()
    $p.StandardInput.Close()
    $p.WaitForExit()
    return [pscustomobject]@{ Code = $p.ExitCode; Out = $o.Result.Replace([string][char]13, ''); Err = $e.Result }
}
function Find-Bash {
    if ($onWindows) {
        $ErrorActionPreference = 'Continue'
        $exec = [string](& git --exec-path)
        foreach ($rel in @('../../../bin/bash.exe', '../../../usr/bin/bash.exe', '../../bin/bash.exe', '../../usr/bin/bash.exe')) {
            $p = [IO.Path]::GetFullPath((Join-Path $exec $rel))
            if ([IO.File]::Exists($p)) { return $p }
        }
        return $null
    }
    $cmd = Get-Command bash -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Source }
    return $null
}

$work = Join-Path ([IO.Path]::GetTempPath()) ('sumela-mirrors-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($work)
$work = (Resolve-Path -LiteralPath $work).ProviderPath
# The child runs the tool with 5.1's ANSI default for the text cmdlets emulated under pwsh 7.
# -Start51: it first moves to where Windows PowerShell 5.1 starts when the directory it is started
# in holds [ or ] (its own program directory; the process directory still names the real one).
# The wrapper is started with -File and its command line names the tool, as a -File start of the
# tool does: the tool's guard takes the run for a fresh start.
$wrapper = Join-Path $work 'run-tool.ps1'
[IO.File]::WriteAllText($wrapper, ((@(
    'param([string]$Tool, [string]$Mode, [switch]$Start51)'
    'if ($Start51) { Set-Location -LiteralPath ([IO.Path]::GetDirectoryName([Diagnostics.Process]::GetCurrentProcess().MainModule.FileName)) }'
    'if ($PSVersionTable.PSVersion.Major -ge 6) {'
    '    $ansi = [Text.Encoding]::GetEncoding(1252)'
    '    foreach ($k in @(''Get-Content:Encoding'', ''Set-Content:Encoding'', ''Add-Content:Encoding'', ''Out-File:Encoding'')) { $global:PSDefaultParameterValues[$k] = $ansi }'
    '}'
    'if ($Mode -eq ''check'') { & $Tool -Check } elseif ($Mode -eq ''init'') { & $Tool -Init } else { & $Tool }'
    'exit $LASTEXITCODE'
) -join $LF) + $LF), $utf8)
function Invoke-Ps([string]$Dir, [string]$Mode, [switch]$Start51) {
    $a = @('-NoProfile', '-NonInteractive', '-File', $wrapper, '-Tool', $toolPs, '-Mode', $Mode)
    if ($Start51) { $a += '-Start51' }
    return Invoke-Child -Exe $hostExe -ArgList $a -Dir $Dir
}
$bash = Find-Bash
function Invoke-Sh([string]$Dir, [string]$Flag) {
    $a = @($toolSh); if ($Flag) { $a += $Flag }
    return Invoke-Child -Exe $bash -ArgList $a -Dir $Dir
}

# The fixture: a prompt with non-ASCII text and two mirrors, one in a directory that does not exist yet.
$prompt = '# Agent prompt' + $LF + ('Rules ' + $EM + ' ' + $TR + ' ' + $NONBMP) + $LF + $LF + 'Last line.' + $LF + $LF
$promptBody = $prompt.TrimEnd([char]10)
$conf = '# mirrors' + $LF + 'CLAUDE.md' + $LF + '  .github/copilot-instructions.md   # nested' + $LF
$BEGIN_LINE = '<!-- SUMELA-MIRROR:BEGIN ' + $EM + ' auto-generated from .sumela/sumela-prompt.md; do not edit between the markers. Run scripts/sync-mirrors.sh to regenerate. -->'
$END_LINE = '<!-- SUMELA-MIRROR:END -->'
$hdr = '<!-- This file mirrors .sumela/sumela-prompt.md for an IDE that needs the prompt body' + $LF +
    '     verbatim. Put any IDE-specific frontmatter/wrapper OUTSIDE the markers. -->' + $LF + $LF
$mirrorList = @('CLAUDE.md', '.github/copilot-instructions.md')
function New-MirrorProject([string]$Dir) {
    Write-Bytes (Join-Path $Dir '.sumela/sumela-prompt.md') $prompt
    Write-Bytes (Join-Path $Dir '.sumela/mirrors.conf') $conf
    return $Dir
}

Write-Host "sync-mirrors.ps1 ($($PSVersionTable.PSEdition) $($PSVersionTable.PSVersion), culture $([System.Globalization.CultureInfo]::CurrentCulture.Name))"
try {
    # -----------------------------------------------------------------------------------------
    Write-Host '== t_init_writes_the_expected_bytes'
    $a = New-MirrorProject (Join-Path $work 'a')
    $r = Invoke-Ps $a 'init'
    Same '-Init exits 0' 0 $r.Code
    $want = Get-Utf8ByteText ($hdr + $BEGIN_LINE + $LF + $promptBody + $LF + $END_LINE + $LF)
    foreach ($m in $mirrorList) {
        $p = Join-Path $a $m
        if ([IO.File]::Exists($p) -and [string]::Equals($want, (Get-ByteText $p), [StringComparison]::Ordinal)) { Ok "-Init wrote $m byte for byte (UTF-8, no BOM, LF)" }
        else { Bad "-Init wrote $m byte for byte (UTF-8, no BOM, LF)" }
    }
    $before = Get-ByteText (Join-Path $a 'CLAUDE.md')
    $r = Invoke-Ps $a 'init'
    if ($r.Out.IndexOf('exists  CLAUDE.md (left as-is)', [StringComparison]::Ordinal) -ge 0 -and
        [string]::Equals($before, (Get-ByteText (Join-Path $a 'CLAUDE.md')), [StringComparison]::Ordinal)) { Ok '...a second -Init leaves an existing mirror as it is' }
    else { Bad '...a second -Init leaves an existing mirror as it is' }

    # -----------------------------------------------------------------------------------------
    Write-Host '== t_check'
    Same '-Check on in-sync mirrors: exit 0' 0 (Invoke-Ps $a 'check').Code
    # In-process, as status.ps1 runs it.
    Push-Location -LiteralPath $a
    try { & $toolPs -Check *> $null; $inProc = $LASTEXITCODE } finally { Pop-Location }
    Same '...and in-process, as status.ps1 runs it' 0 $inProc
    Write-Bytes (Join-Path $a '.sumela/sumela-prompt.md') ($prompt + ('A new line ' + $EM + ' ' + $TR) + $LF)
    $snap = Get-ByteText (Join-Path $a 'CLAUDE.md')
    $r = Invoke-Ps $a 'check'
    Same '-Check after the prompt changed: exit 1' 1 $r.Code
    if ($r.Out.IndexOf('DRIFT   CLAUDE.md', [StringComparison]::Ordinal) -ge 0) { Ok '...naming the drifted mirror' } else { Bad "...naming the drifted mirror ($($r.Out))" }
    Same '...and writing nothing' $snap (Get-ByteText (Join-Path $a 'CLAUDE.md'))
    Write-Bytes (Join-Path $a '.sumela/sumela-prompt.md') $prompt
    $caseOnly = $hdr + $BEGIN_LINE + $LF + $promptBody.Replace('Last line.', 'LAST LINE.') + $LF + $END_LINE + $LF
    Write-Bytes (Join-Path $a 'CLAUDE.md') $caseOnly
    Same '-Check finds a drift in letter case only (ordinal, as the bash twin compares)' 1 (Invoke-Ps $a 'check').Code

    # -----------------------------------------------------------------------------------------
    Write-Host '== t_sync_rewrites_only_the_block'
    $b = New-MirrorProject (Join-Path $work 'b')
    $wrapped = ('---' + "`r`n" + 'title: ' + $TR + "`r`n" + '---' + $LF + 'Before ' + $EM + $LF + '<!-- SUMELA-MIRROR:BEGIN old -->' + $LF + 'old body' + $LF +
        '<!-- SUMELA-MIRROR:END -->' + $LF + 'After ' + $NONBMP + $LF + $LF + $LF)
    foreach ($m in $mirrorList) { Write-Bytes (Join-Path $b $m) $wrapped }
    $r = Invoke-Ps $b 'sync'
    Same 'sync exits 0' 0 $r.Code
    $wantSync = Get-Utf8ByteText ('---' + $LF + 'title: ' + $TR + $LF + '---' + $LF + 'Before ' + $EM + $LF + $BEGIN_LINE + $LF + $promptBody + $LF + $END_LINE + $LF +
        'After ' + $NONBMP + $LF)
    foreach ($m in $mirrorList) {
        Same "sync rewrote $m's block and kept its wrapper, byte for byte" $wantSync (Get-ByteText (Join-Path $b $m))
    }
    Same '...then -Check exits 0' 0 (Invoke-Ps $b 'check').Code

    # -----------------------------------------------------------------------------------------
    Write-Host '== t_not_utf8_is_refused'
    $u = New-MirrorProject (Join-Path $work 'u')
    $bad = [byte[]]($utf8.GetBytes('Before ') + [byte[]]@(0xFF, 0xFE, 0x41) + $utf8.GetBytes($LF + '<!-- SUMELA-MIRROR:BEGIN old -->' + $LF + 'old' + $LF + '<!-- SUMELA-MIRROR:END -->' + $LF))
    [IO.File]::WriteAllBytes((Join-Path $u 'CLAUDE.md'), $bad)
    Write-Bytes (Join-Path $u '.github/copilot-instructions.md') $wrapped
    $r = Invoke-Ps $u 'sync'
    Same 'sync with a mirror that is not UTF-8: exit 1' 1 $r.Code
    if ($r.Out.IndexOf('NOT-UTF8 CLAUDE.md', [StringComparison]::Ordinal) -ge 0) { Ok '...naming it' } else { Bad "...naming it ($($r.Out))" }
    Same '...which is left byte for byte' ([Convert]::ToBase64String($bad)) ([Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $u 'CLAUDE.md'))))
    Same '...while the other mirror is synced' $wantSync (Get-ByteText (Join-Path $u '.github/copilot-instructions.md'))
    Same '-Check names it too: exit 1' 1 (Invoke-Ps $u 'check').Code
    $v = New-MirrorProject (Join-Path $work 'v')
    foreach ($m in $mirrorList) { Write-Bytes (Join-Path $v $m) $wrapped }
    [IO.File]::WriteAllBytes((Join-Path $v '.sumela/sumela-prompt.md'), [byte[]]@(0x23, 0x20, 0xC3, 0x28, 0x0A))
    $r = Invoke-Ps $v 'sync'
    Same 'a prompt that is not UTF-8: exit 1' 1 $r.Code
    $same = @($mirrorList | Where-Object { [string]::Equals((Get-ByteText (Join-Path $v $_)), (Get-Utf8ByteText $wrapped), [StringComparison]::Ordinal) }).Count
    Same '...and no mirror is written' $mirrorList.Count $same

    # -----------------------------------------------------------------------------------------
    Write-Host '== t_write_failure_stops'
    if ((-not $onWindows) -and [string]::Equals([Environment]::UserName, 'root', [StringComparison]::Ordinal)) { Skip 'running as root: a read-only file stays writable' }
    else {
        $wf = New-MirrorProject (Join-Path $work 'wf')
        foreach ($m in $mirrorList) { Write-Bytes (Join-Path $wf $m) $wrapped }
        [IO.File]::SetAttributes((Join-Path $wf 'CLAUDE.md'), [IO.FileAttributes]::ReadOnly)
        $r = Invoke-Ps $wf 'sync'
        Same 'sync with a read-only mirror: exit 1' 1 $r.Code
        if ($r.Out.IndexOf('FAILED  CLAUDE.md (cannot write it', [StringComparison]::Ordinal) -ge 0) { Ok '...naming it' } else { Bad "...naming it ($($r.Out))" }
        if ($r.Out.IndexOf('synced  CLAUDE.md', [StringComparison]::Ordinal) -lt 0) { Ok '...never claiming it synced' } else { Bad '...never claiming it synced' }
        Same '...it stays as it was' (Get-Utf8ByteText $wrapped) (Get-ByteText (Join-Path $wf 'CLAUDE.md'))
        Same '...and the run stops there, as the bash twin does (the next mirror is not written)' (Get-Utf8ByteText $wrapped) (Get-ByteText (Join-Path $wf '.github/copilot-instructions.md'))
        [IO.File]::SetAttributes((Join-Path $wf 'CLAUDE.md'), [IO.FileAttributes]::Normal)
        if ($bash) {
            $ws = New-MirrorProject (Join-Path $work 'ws')
            foreach ($m in $mirrorList) { Write-Bytes (Join-Path $ws $m) $wrapped }
            [IO.File]::SetAttributes((Join-Path $ws 'CLAUDE.md'), [IO.FileAttributes]::ReadOnly)
            $r = Invoke-Sh $ws ''
            if ($r.Out.IndexOf('python3 not found', [StringComparison]::Ordinal) -lt 0) {
                Same '...the bash twin also exits 1 and leaves the next mirror' "1 $(Get-Utf8ByteText $wrapped)" "$($r.Code) $(Get-ByteText (Join-Path $ws '.github/copilot-instructions.md'))"
            }
            [IO.File]::SetAttributes((Join-Path $ws 'CLAUDE.md'), [IO.FileAttributes]::Normal)
        }
    }

    # -----------------------------------------------------------------------------------------
    Write-Host '== t_bracketed_path'
    $br = New-MirrorProject (Join-Path $work 'br[1]/proj')
    foreach ($m in $mirrorList) { Write-Bytes (Join-Path $br $m) $wrapped }
    $r = Invoke-Ps $br 'check'
    Same 'a drifted mirror under a path with [ ]: -Check exits 1' 1 $r.Code
    if ($r.Out.IndexOf('DRIFT   CLAUDE.md', [StringComparison]::Ordinal) -ge 0) { Ok '...naming it' } else { Bad "...naming it ($($r.Out))" }
    # Windows PowerShell 5.1 started there starts in its own program directory (on 5.1 the run
    # above is that case too): the tool goes back to the process directory.
    $r = Invoke-Ps $br 'check' -Start51
    Same '...also from where Windows PowerShell 5.1 starts there (its program directory): -Check exits 1' 1 $r.Code
    if ($r.Out.IndexOf('DRIFT   CLAUDE.md', [StringComparison]::Ordinal) -ge 0) { Ok '...naming it' } else { Bad "...naming it ($($r.Out))" }
    Same '...sync exits 0' 0 (Invoke-Ps $br 'sync').Code
    Same '...and writes the expected bytes' $wantSync (Get-ByteText (Join-Path $br 'CLAUDE.md'))
    Same '...then -Check exits 0' 0 (Invoke-Ps $br 'check').Code

    # -----------------------------------------------------------------------------------------
    Write-Host '== t_twins_agree'
    if (-not $bash) { Skip 'the bash twin: no bash on this host' }
    else {
        $c = New-MirrorProject (Join-Path $work 'c')
        $r = Invoke-Sh $c '--init'
        if ($r.Out.IndexOf('python3 not found', [StringComparison]::Ordinal) -ge 0) { Skip 'the bash twin: no python3 on this host' }
        else {
            $note = ''
            if ($onWindows) { $note = ' (CRs aside: Windows Python writes CRLF)' }
            function Get-Comparable([string]$Path) { $t = Get-ByteText $Path; if ($onWindows) { $t = $t.Replace([string][char]13, '') }; return $t }
            $d = New-MirrorProject (Join-Path $work 'd')
            [void](Invoke-Ps $d 'init')
            foreach ($m in $mirrorList) {
                $x = Join-Path $c $m; $y = Join-Path $d $m
                if ([IO.File]::Exists($x) -and [IO.File]::Exists($y) -and [string]::Equals((Get-Comparable $x), (Get-ByteText $y), [StringComparison]::Ordinal)) { Ok "--init and -Init write the same $m$note" }
                else { Bad "--init and -Init write the same $m$note" }
            }
            Same 'sync-mirrors.sh --check accepts what -Init wrote' 0 (Invoke-Sh $d '--check').Code
            Same 'sync-mirrors.ps1 -Check accepts what --init wrote' 0 (Invoke-Ps $c 'check').Code
            Write-Bytes (Join-Path $c '.sumela/sumela-prompt.md') ($prompt + 'Drift.' + $LF)
            Write-Bytes (Join-Path $d '.sumela/sumela-prompt.md') ($prompt + 'Drift.' + $LF)
            Same 'both twins exit 1 on the same drift (bash)' 1 (Invoke-Sh $c '--check').Code
            Same '...(PowerShell)' 1 (Invoke-Ps $d 'check').Code
            foreach ($m in $mirrorList) { Write-Bytes (Join-Path $c $m) $wrapped; Write-Bytes (Join-Path $d $m) $wrapped }
            Same 'sync: the bash twin exits 0' 0 (Invoke-Sh $c '').Code
            Same 'sync: the PowerShell twin exits 0' 0 (Invoke-Ps $d 'sync').Code
            foreach ($m in $mirrorList) {
                Same "sync writes the same $m$note" (Get-Comparable (Join-Path $c $m)) (Get-ByteText (Join-Path $d $m))
            }
        }
    }
}
finally {
    try { [IO.Directory]::Delete($work, $true) } catch { Write-Host "  NOTE  could not remove $work ($($_.Exception.Message))" }
}

Write-Host ''
Write-Host "Result: $($script:pass) passed, $($script:fail) failed"
if ($script:fail -gt 0) { exit 1 }
exit 0
