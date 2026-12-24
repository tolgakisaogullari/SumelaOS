<#
.SYNOPSIS
    Add, look up or remove ONE Claude Code permission rule: the one that lets a session run the
    wiki digest without an approval prompt. PowerShell twin of scripts/sumela-claude-settings.sh.
.DESCRIPTION
    THE USER DECIDES. A permission rule widens what an agent may do without asking: -AddRule writes
    nothing and prints the exact rule, the file and what the rule allows. An agent shows the user
    those lines, waits for their yes to exactly that, and only then runs it again with
    -ConfirmedByUser. Passing it without that yes is adding a permission behind the user's back.

    scripts/sumela-claude-settings.sh's header is the contract: the rule, the file, the refusals,
    the exit codes (0 done or nothing to do, 1 error, 2 usage, 3 refused or waiting for the user's
    yes). Same output, byte for byte; the commands it prints are the .sh ones, since the rule is for
    sessions whose shell tool is Bash. It needs no python3: ConvertFrom-Json and ConvertTo-Json
    would rewrite the file (dates, depth, layout), so the strict reader below finds the place and
    the edit is the same one splice.
.EXAMPLE
    powershell -NoProfile -File scripts/sumela-claude-settings.ps1 -AddRule wiki-digest-bash [-Target <worktree>] [-ConfirmedByUser]
.EXAMPLE
    powershell -NoProfile -File scripts/sumela-claude-settings.ps1 -HasRule wiki-digest-bash [-Target <worktree>]
.EXAMPLE
    powershell -NoProfile -File scripts/sumela-claude-settings.ps1 -RemoveRule wiki-digest-bash [-Target <worktree>]
.NOTES
    The --add-rule form of each option works too. Keep this file ASCII-only and 5.1-compatible.
#>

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

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$ord = [StringComparison]::Ordinal
$LF = [string][char]10
$utf8 = New-Object System.Text.UTF8Encoding $false, $true
$onWindows = [string]::Equals([string]$env:OS, 'Windows_NT', $ord)
$stdout = [Console]::OpenStandardOutput()
$stderr = [Console]::OpenStandardError()

function Say([string]$m) { $b = $utf8.GetBytes($m + $LF); $stdout.Write($b, 0, $b.Length); $stdout.Flush() }
function Err([string]$m) { $b = $utf8.GetBytes('claude-settings: ' + $m + $LF); $stderr.Write($b, 0, $b.Length); $stderr.Flush() }
function Refuse([string]$m) { Err ($m + '. Nothing was changed.'); exit 3 }
function Usage([string]$m) {
    Err $m
    $b = $utf8.GetBytes('usage: sumela-claude-settings --add-rule|--has-rule|--remove-rule wiki-digest-bash [--target <worktree>] [--confirmed-by-user]' + $LF)
    $stderr.Write($b, 0, $b.Length)
    exit 2
}

$mode = ''; $id = ''; $target = ''; $confirmed = $false
$argList = @($args | ForEach-Object { [string]$_ })
for ($k = 0; $k -lt $argList.Count; $k++) {
    $o = $argList[$k]
    $name = ''
    if ($o.StartsWith('-', $ord)) { $name = $o.Replace('-', '').ToLowerInvariant() }
    if (@('addrule', 'hasrule', 'removerule') -ccontains $name) {
        if ($mode) { Usage 'one of --add-rule, --has-rule and --remove-rule' }
        $mode = $name.Substring(0, $name.Length - 4)
        if ($k + 1 -ge $argList.Count) { Usage "--$mode-rule needs a rule id" }
        $k++; $id = $argList[$k]
    } elseif ($name -ceq 'target') {
        if ($target -or ($k + 1 -ge $argList.Count) -or -not $argList[$k + 1]) { Usage '--target needs one worktree' }
        $k++; $target = $argList[$k]
    } elseif ($name -ceq 'confirmedbyuser') { $confirmed = $true }
    else { Usage 'unknown argument' }
}
if (-not $mode) { Usage 'one of --add-rule, --has-rule and --remove-rule' }
if ($confirmed -and ($mode -cne 'add')) { Usage '--confirmed-by-user goes with --add-rule' }
$scriptRel = '.sumela/skills/using-second-brain/scripts/sumela-wiki.sh'
$rule = "Bash(bash $scriptRel digest:*)"
if ([string]::Equals($id, 'wiki-digest-pwsh', $ord)) { Refuse 'wiki-digest-pwsh is not in this release: its form is not verified in a session. Add a rule with /permissions in Claude Code instead' }
if (-not [string]::Equals($id, 'wiki-digest-bash', $ord)) { Usage 'unknown rule id: only wiki-digest-bash' }

# --- The target file ---------------------------------------------------------------------------
# Every GIT_* variable goes, as in the .sh: each can make git answer for another repository, or find
# no tracked file where there is one.
foreach ($n in @([Environment]::GetEnvironmentVariables().Keys | ForEach-Object { [string]$_ } | Where-Object { $_.StartsWith('GIT_', [StringComparison]::OrdinalIgnoreCase) })) { [Environment]::SetEnvironmentVariable($n, [NullString]::Value) }
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false } catch { }
function G([string]$Dir) {
    # git in <Dir>: $script:gitRc, and its output, LF between lines
    $ErrorActionPreference = 'Continue'
    $o = @()
    try { $o = @(& git -c core.fsmonitor=false -c core.hooksPath=/dev/null/none -C $Dir @args 2>$null); $script:gitRc = $LASTEXITCODE } catch { $script:gitRc = 127 }
    return [string]::Join($LF, @($o | ForEach-Object { ([string]$_).TrimEnd([char]13) }))
}
function Test-Link([string]$Path) {
    try { return (([IO.File]::GetAttributes($Path) -band [IO.FileAttributes]::ReparsePoint) -ne 0) } catch { return $false }
}
function Test-SameDir([string]$A, [string]$B) {
    if (-not ($A -and $B)) { return $false }
    if (-not $onWindows) { & test $A -ef $B; return ($LASTEXITCODE -eq 0) }
    try { return [string]::Equals([IO.Path]::GetFullPath($A).TrimEnd('\', '/'), [IO.Path]::GetFullPath($B).TrimEnd('\', '/'), [StringComparison]::OrdinalIgnoreCase) } catch { return $false }
}
$root = (Get-Location -PSProvider FileSystem).ProviderPath
while (-not [IO.Directory]::Exists([IO.Path]::Combine($root, '.sumela'))) {
    $root = [IO.Path]::GetDirectoryName($root)
    if ([string]::IsNullOrEmpty($root)) { Refuse 'no .sumela/ found from here upward' }
}
if (($mode -ceq 'add') -and -not [IO.File]::Exists([IO.Path]::Combine($root, $scriptRel))) { Refuse "this install has no $scriptRel, so the rule would name nothing" }
$prefix = G $root rev-parse --show-prefix; $rcA = $script:gitRc
$common = G $root rev-parse --path-format=absolute --git-common-dir
if (($rcA -ne 0) -or ($script:gitRc -ne 0)) { Refuse 'not a git work tree, so a tracked settings file could not be told' }
if ($target) {
    $t = $target
    if (-not [IO.Path]::IsPathRooted($t)) { $t = [IO.Path]::Combine((Get-Location -PSProvider FileSystem).ProviderPath, $t) }
    $base = G $t rev-parse --show-toplevel
    if (-not $base -or -not [string]::Equals((G $t rev-parse --path-format=absolute --git-common-dir), $common, $ord)) { Refuse '--target is no worktree of this repository' }
} else {
    $base = ''
    if ($common.EndsWith('/.git', $ord)) { $base = $common.Substring(0, $common.Length - 5) }
    if (-not $base -or -not [string]::Equals((G $base rev-parse --show-toplevel), $base, $ord)) { Refuse 'the main checkout cannot be told here; name a worktree with --target' }
}
if ($onWindows -and $prefix) {
    $base = $base + '/' + $prefix.TrimEnd('/')
    if (-not [IO.Directory]::Exists($base)) { Refuse 'the main checkout has no copy of this install''s directory' }
}
if ($base -cmatch '[\x00-\x1f\x7f]') { Refuse 'the checkout''s path holds a control character' }
$dir = "$base/.claude"; $file = "$base/.claude/settings.local.json"
$account = ''      # the account's own home, whatever HOME says
if ($onWindows) { $account = [Environment]::GetFolderPath('UserProfile') } else { try { $account = [string](& bash -c 'unset HOME; printf %s ~' 2>$null) } catch { } }
foreach ($h in @($env:HOME, $env:USERPROFILE, $account)) { if (Test-SameDir $base $h) { Refuse 'that is the home directory''s .claude, which holds for every project' } }
if (Test-SameDir $dir $env:CLAUDE_CONFIG_DIR) { Refuse 'that is Claude Code''s own configuration directory, which holds for every project' }
if (Test-Link $dir) { Refuse "$dir is a symbolic link" }
if ([IO.File]::Exists($dir)) { Refuse "$dir is no directory" }
if (Test-Link $file) { Refuse "$file is a symbolic link" }
if ([IO.Directory]::Exists($file)) { Refuse "$file is no regular file" }
if ($mode -cne 'has') {
    $top = G $base rev-parse --show-toplevel
    if ([IO.Directory]::Exists($dir) -and (-not $top -or -not [string]::Equals((G $dir rev-parse --show-toplevel), $top, $ord))) { Refuse "$dir belongs to another git repository" }
    $tracked = G $base ls-files -- ':(icase).claude/settings.local.json'
    if ($script:gitRc -ne 0) { Refuse "git cannot say whether $file is tracked" }
    if ($tracked -and ($mode -cne 'add')) { Refuse "$file is tracked by git, so removing the rule would change a file others share: take the line out with /permissions in Claude Code or by hand, and commit that" }
    if ($tracked) { Refuse "$file is tracked by git, so a rule in it would reach everyone who pulls" }
}

# --- The JSON: a strict RFC 8259 reader that keeps positions ------------------------------------
# A refusal is thrown as 'No:<why>'. $script:t is the text, $script:p the position.
$maxBytes = 256 * 1024; $maxDepth = 64
$rxWs = [regex]'\G[ \t\r\n]*'
$rxStr = [regex]'\G"(?:[^"\\\x00-\x1f]|\\(?:["\\/bfnrt]|u[0-9a-fA-F]{4}))*"'
$rxLit = [regex]'\G(?:true|false|null|-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?)'
function No([string]$why) { throw ('No:' + $why) }
function Step-Ws { $script:p += $rxWs.Match($script:t, $script:p).Length }
function Test-At([string]$c) { return (($script:p -lt $script:t.Length) -and ([string]$script:t[$script:p] -ceq $c)) }
function Read-Str {
    # the string at $script:p, decoded; moves past it
    $m = $rxStr.Match($script:t, $script:p)
    if (-not $m.Success) { No 'is not valid JSON' }
    $script:p += $m.Length
    $s = $m.Value.Substring(1, $m.Length - 2)
    if ($s.IndexOf([char]92) -lt 0) { return $s }
    $sb = New-Object System.Text.StringBuilder
    for ($n = 0; $n -lt $s.Length; $n++) {
        if ($s[$n] -ne [char]92) { [void]$sb.Append($s[$n]); continue }
        $n++
        switch -CaseSensitive ([string]$s[$n]) {
            'b' { [void]$sb.Append([char]8) } 'f' { [void]$sb.Append([char]12) } 'n' { [void]$sb.Append([char]10) }
            'r' { [void]$sb.Append([char]13) } 't' { [void]$sb.Append([char]9) }
            'u' { [void]$sb.Append([char][Convert]::ToInt32($s.Substring($n + 1, 4), 16)); $n += 4 }
            default { [void]$sb.Append($s[$n]) }
        }
    }
    return $sb.ToString()
}
function Read-Value([int]$depth) {
    # The value at $script:p: Kind (object, array, string, other), Start, End, Text (a string's),
    # Kids (Key, Start, Value). Moves past it.
    $v = [pscustomobject]@{ Kind = 'other'; Start = $script:p; End = 0; Text = $null; Kids = (New-Object System.Collections.Generic.List[object]) }
    $isObj = Test-At '{'
    if ($isObj -or (Test-At '[')) {
        $v.Kind = $(if ($isObj) { 'object' } else { 'array' })
        $close = $(if ($isObj) { '}' } else { ']' })
        if ($depth -gt $maxDepth) { $script:deep = $true }
        if ($depth -gt 500) { No 'is not valid JSON' }
        $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
        $script:p++; Step-Ws
        if (Test-At $close) { $script:p++ }
        else {
            while ($true) {
                $kid = [pscustomobject]@{ Key = $null; Start = $script:p; Value = $null }
                if ($isObj) {
                    $kid.Key = Read-Str
                    if (-not $seen.Add($kid.Key)) { $script:twice = $true }
                    Step-Ws
                    if (-not (Test-At ':')) { No 'is not valid JSON' }
                    $script:p++; Step-Ws
                }
                $kid.Value = Read-Value ($depth + 1)
                $v.Kids.Add($kid)
                Step-Ws
                if (Test-At $close) { $script:p++; break }
                if (-not (Test-At ',')) { No 'is not valid JSON' }
                $script:p++; Step-Ws
            }
        }
    } elseif (Test-At '"') { $v.Kind = 'string'; $v.Text = Read-Str }
    else {
        $m = $rxLit.Match($script:t, $script:p)
        if (-not $m.Success) { No 'is not valid JSON' }
        $script:p += $m.Length
    }
    $v.End = $script:p
    return $v
}
function Get-Kid($v, [string]$key) {
    foreach ($c in $v.Kids) { if ([string]::Equals($c.Key, $key, $ord)) { return $c.Value } }
    return $null
}
function Read-Settings([byte[]]$raw) {
    # Top, Perm, Allow (values, $null when absent) and Text
    if ($raw.Length -gt $maxBytes) { No 'is over 256 KiB' }
    if (($raw.Length -ge 3) -and ($raw[0] -eq 0xEF) -and ($raw[1] -eq 0xBB) -and ($raw[2] -eq 0xBF)) { No 'starts with a byte-order mark' }
    try { $script:t = $utf8.GetString($raw) } catch { No 'is not valid JSON' }
    $script:p = 0; $script:deep = $false; $script:twice = $false
    Step-Ws
    $top = Read-Value 1
    Step-Ws
    if ($script:p -ne $script:t.Length) { No 'is not valid JSON' }
    if ($script:twice) { No 'holds a key twice in one object' }
    if ($script:deep) { No 'is nested too deeply' }
    if ($top.Kind -cne 'object') { No 'is no JSON object' }
    $perm = Get-Kid $top 'permissions'
    $allow = $null
    if ($null -ne $perm) {
        if ($perm.Kind -cne 'object') { No 'holds a "permissions" that is no object' }
        $allow = Get-Kid $perm 'allow'
        if ($null -ne $allow) {
            $isList = $allow.Kind -ceq 'array'
            if ($isList) { foreach ($c in $allow.Kids) { if ($c.Value.Kind -cne 'string') { $isList = $false } } }
            if (-not $isList) { No 'holds a "permissions.allow" that is no list of strings' }
        }
    }
    return [pscustomobject]@{ Text = $script:t; Top = $top; Perm = $perm; Allow = $allow }
}
function Get-Rules($s) {
    $l = New-Object System.Collections.Generic.List[string]
    if ($null -ne $s.Allow) { foreach ($c in $s.Allow.Kids) { $l.Add($c.Value.Text) } }
    return , $l
}
function Add-Last([string]$text, $box, [string]$new) {
    # <new> as the last member or element of the container <box>, laid out as the last one
    if ($box.Kids.Count -eq 0) { return $text.Insert($box.Start + 1, $new) }
    $last = $box.Kids[$box.Kids.Count - 1]
    $gap = $last.Start
    while (" `t`r`n".IndexOf($text[$gap - 1]) -ge 0) { $gap-- }
    return $text.Insert($last.Value.End, ',' + $text.Substring($gap, $last.Start - $gap) + $new)
}
function Read-Raw {
    if (-not [IO.File]::Exists($file)) { return $null }
    return , ([IO.File]::ReadAllBytes($file))
}
function Test-SameBytes($a, $b) {
    if (($null -eq $a) -or ($null -eq $b)) { return (($null -eq $a) -and ($null -eq $b)) }
    return [string]::Equals([BitConverter]::ToString($a), [BitConverter]::ToString($b), $ord)
}
function Edit-Settings([string]$what) {
    # Edit-Once, again while the file changes under it
    for ($try = 0; $try -lt 20; $try++) {
        $r = Edit-Once $what
        if ($r -cne 'changed') { return $r }
        [Threading.Thread]::Sleep(20)
    }
    No 'keeps changing while it is edited; run this again'
}
function Edit-Once([string]$what) {
    # yes or no (check); or the edit (add, remove): done, already (a parallel run was first), or
    # changed (the file is not what was read: nothing written)
    $raw = Read-Raw
    $s = $null
    $rules = New-Object System.Collections.Generic.List[string]
    if ($null -ne $raw) { $s = Read-Settings $raw; $rules = Get-Rules $s }
    if ($what -ceq 'check') { if ($rules.Contains($rule)) { return 'yes' } else { return 'no' } }
    if ($rules.Contains($rule) -eq ($what -ceq 'add')) { return 'already' }
    $q = '"' + $rule + '"'
    $want = New-Object System.Collections.Generic.List[string]
    if ($what -ceq 'add') {
        $want.AddRange($rules); $want.Add($rule)
        if ($null -eq $s) { $new = [string]::Join($LF, @('{', '  "permissions": {', '    "allow": [', ('      ' + $q), '    ]', '  }', '}', '')) }
        elseif ($null -eq $s.Perm) { $new = Add-Last $s.Text $s.Top ('"permissions": {"allow": [' + $q + ']}') }
        elseif ($null -eq $s.Allow) { $new = Add-Last $s.Text $s.Perm ('"allow": [' + $q + ']') }
        else { $new = Add-Last $s.Text $s.Allow $q }
    } else {
        foreach ($r in $rules) { if (-not [string]::Equals($r, $rule, $ord)) { $want.Add($r) } }
        $new = $s.Text
        while ($true) {
            $kids = $s.Allow.Kids
            $n = -1
            for ($k = 0; $k -lt $kids.Count; $k++) { if ([string]::Equals($kids[$k].Value.Text, $rule, $ord)) { $n = $k; break } }
            if ($n -lt 0) { break }
            if ($kids.Count -eq 1) { $from = $s.Allow.Start + 1; $to = $s.Allow.End - 1 }
            elseif ($n + 1 -lt $kids.Count) { $from = $kids[$n].Start; $to = $kids[$n + 1].Start }
            else { $from = $kids[$n - 1].Value.End; $to = $kids[$n].Value.End }
            $new = $new.Remove($from, $to - $from)
            $s = Read-Settings ($utf8.GetBytes($new))
        }
    }
    $out = $utf8.GetBytes($new)
    $got = Get-Rules (Read-Settings $out)
    if (-not [string]::Equals([string]::Join($LF, $got.ToArray()), [string]::Join($LF, $want.ToArray()), $ord)) { throw 'the edited text does not read back as expected' }
    $tmp = "$dir/.sumela-settings.$PID"
    $fs = New-Object IO.FileStream $tmp, ([IO.FileMode]::CreateNew), ([IO.FileAccess]::Write), ([IO.FileShare]::None)
    try {
        try {
            if (-not $onWindows) {      # the mode first, the bytes after it
                $octal = '600'
                if ($null -ne $raw) {
                    $octal = [string](& stat -c '%a' $file 2>$null)
                    if ($octal -cnotmatch '^[0-7]{3,4}\z') { $octal = [string](& stat -f '%Lp' $file 2>$null) }
                    if ($octal -cnotmatch '^[0-7]{3,4}\z') { throw 'the file mode cannot be read' }
                }
                & chmod $octal $tmp
                if ($LASTEXITCODE -ne 0) { throw 'chmod failed' }
            }
            $fs.Write($out, 0, $out.Length); $fs.Flush($true)
        } finally { $fs.Dispose() }
        if ((Test-Link $file) -or -not (Test-SameBytes (Read-Raw) $raw)) { return 'changed' }
        if ($null -eq $raw) {
            try { [IO.File]::Move($tmp, $file) } catch { if ([IO.File]::Exists($file)) { return 'changed' }; throw }
        } else { [IO.File]::Replace($tmp, $file, [NullString]::Value) }
    } finally { if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) } }
    $now = Read-Raw
    if (($null -eq $now) -or ((Get-Rules (Read-Settings $now)).Contains($rule) -ne ($what -ceq 'add'))) { throw 'the file does not read back as written' }
    return 'done'
}
function Edit([string]$what) {
    # Edit-Settings; leaves on a refusal or an error. An error names its type only: a message could quote the file.
    try { return (Edit-Settings $what) }
    catch {
        $m = [string]$_.Exception.Message
        if ($m.StartsWith('No:', $ord)) { Refuse ($file + ' ' + $m.Substring(3)) }
        Err "editing or reading $file failed ($($_.Exception.GetBaseException().GetType().Name))"
        exit 1
    }
}
function Get-Q([string]$s) { if ($s -cmatch '^[A-Za-z0-9_./:+-]+\z') { return $s }; return "'" + $s.Replace("'", "'\''") + "'" }
$cmd = 'bash scripts/sumela-claude-settings.sh'; $at = ''
if ($target) { $at = ' --target ' + (Get-Q $target) }
function Show-IgnoredNote {
    [void](G $base check-ignore -q -- .claude/settings.local.json)
    if ($script:gitRc -ne 0) { Say 'note: git does not ignore this file here. Never commit it: the rule would reach everyone who pulls.' }
}

function Exit-There { Say 'claude-settings: the rule is there already; nothing was changed'; Say "  file: $file"; exit 0 }
function Show-Elsewhere { Say 'Another settings file or a wider rule may still allow the command: /permissions in Claude Code shows them.' }
function Exit-Gone { Say 'claude-settings: the rule is not in this file; nothing was changed'; Say "  file: $file"; Show-Elsewhere; exit 0 }

$said = Edit 'check'
if ($mode -ceq 'has') { Say $said; exit 0 }
if ($mode -ceq 'add') {
    if ($said -ceq 'yes') { Exit-There }
    if (-not $confirmed) {
        Say 'claude-settings: NOTHING IS WRITTEN YET. This is a permission for Claude Code, and the user decides on it, not the agent.'
        Say ("  file:   $file" + $(if ([IO.File]::Exists($file)) { '' } else { ' (new)' }))
        Say '  adds:   one line in permissions.allow, and nothing else:'
        Say "          $rule"
        Say '  allows: Claude Code runs that command, with any options after "digest", without asking you.'
        # only a linked worktree reads a file of its own; the main checkout's reaches every one
        $linked = $false; if ($target) { $linked = ([string](G $t rev-parse --path-format=absolute --git-dir)).StartsWith($common + '/worktrees/', $ord) }
        if ($linked) { Say '  where:  in every session that reads this file: those started in that worktree, whatever branch is checked out there.' }
        else { Say '  where:  in every worktree and on every branch of this repository, not only this one.' }
        Say '  risk:   the rule names the script by its path, not its content. On a branch you did not review, that branch''s'
        Say '          sumela-wiki.sh and its lib/ files run without asking; so do changes an agent makes to them.'
        Say "  undo:   $cmd --remove-rule $id$at"
        Show-IgnoredNote
        Say 'Agent: show the user these lines and wait. Only after their yes to exactly this, run:'
        Say "  $cmd --add-rule $id$at --confirmed-by-user"
        exit 3
    }
    $made = $false
    if (-not [IO.Directory]::Exists($dir)) {
        try { [void][IO.Directory]::CreateDirectory($dir) } catch { Err "cannot create $dir"; exit 1 }
        $made = $true
    }
    try { $said = Edit 'add' } finally { if ($made -and ([IO.Directory]::GetFileSystemEntries($dir).Length -eq 0)) { [IO.Directory]::Delete($dir) } }
    if ($said -cne 'done') { Exit-There }
    Say 'claude-settings: added one permission rule for Claude Code, as the user decided'
    Say "  file: $file"
    Say "  rule: $rule"
    Say "  undo: $cmd --remove-rule $id$at"
    Show-IgnoredNote
    exit 0
}
if ($said -ceq 'no') { Exit-Gone }
if ((Edit 'remove') -cne 'done') { Exit-Gone }
Say 'claude-settings: removed the rule from this file'
Say "  file: $file"
Say "  rule: $rule"
Show-Elsewhere
exit 0
