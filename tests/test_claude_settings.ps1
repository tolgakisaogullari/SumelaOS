# tests/test_claude_settings.ps1 - scripts/sumela-claude-settings.ps1 (R1-30), the PowerShell twin.
#
# The Windows-native half of tests/test_claude_settings.sh (which also compares the two twins,
# where pwsh is there): t_nothing_without_the_user, t_exactly_one_narrow_rule, t_idempotent,
# t_merge_keeps_other_keys_and_order, t_ps_depth_preserved (40 levels, dates, number forms and keys
# that differ in case only: what ConvertFrom-Json and ConvertTo-Json would change),
# t_malformed_json_no_write, t_tracked_target_refused, t_home_refused, t_target,
# t_unknown_rule_id_refused, t_canary_value_never_printed. No parser is missing here: the script has
# its own, so t_no_parser_refuses is the bash suite's. Fixtures only; HOME is a scratch directory.
#
# Run:  pwsh -NoProfile -File tests/test_claude_settings.ps1   (or: powershell -NoProfile -File ...)
# Exit 0 = all assertions passed, 1 = a failure (printed above). ASCII only, 5.1-compatible.

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$repoRoot = (Split-Path -Parent $PSScriptRoot).Replace('\', '/')
$hostExe = [Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
$onWindows = [string]::Equals([string]$env:OS, 'Windows_NT', [StringComparison]::Ordinal)
$utf8 = New-Object System.Text.UTF8Encoding $false
$LF = [string][char]10
$script:pass = 0; $script:fail = 0
function Ok([string]$m) { Write-Host "  PASS  $m"; $script:pass++ }
function Bad([string]$m) { Write-Host "  FAIL  $m"; $script:fail++ }
function Same([string]$label, $expected, $got) {
    if ([string]::Equals([string]$expected, [string]$got, [StringComparison]::Ordinal)) { Ok $label } else { Bad "$label (expected '$expected', got '$got')" }
}
function Has([string]$label, [string]$text, [string]$want) {
    if ($text.IndexOf($want, [StringComparison]::Ordinal) -ge 0) { Ok $label } else { Bad "$label (wanted '$want' in:`n$text)" }
}
foreach ($n in @('GIT_DIR', 'GIT_WORK_TREE', 'GIT_COMMON_DIR', 'GIT_INDEX_FILE', 'GIT_PREFIX', 'CLAUDE_CONFIG_DIR')) { [Environment]::SetEnvironmentVariable($n, [NullString]::Value) }
$work = [IO.Path]::Combine([IO.Path]::GetTempPath(), 'sumela-claude-ps-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($work)
$work = ((Resolve-Path -LiteralPath $work).ProviderPath).Replace('\', '/')
$oldHome = @($env:HOME, $env:USERPROFILE)
$env:HOME = $work + '/home'; $env:USERPROFILE = $env:HOME
[void][IO.Directory]::CreateDirectory($env:HOME)

$wrel = '.sumela/skills/using-second-brain/scripts/sumela-wiki.sh'
$rule = "Bash(bash $wrel digest:*)"
$id = 'wiki-digest-bash'
function Write-Utf8([string]$Path, [string]$Text) {
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Path))
    [IO.File]::WriteAllBytes($Path, $utf8.GetBytes($Text))
}
function Read-Text([string]$Path) { return $utf8.GetString([IO.File]::ReadAllBytes($Path)) }
function tgit {
    $ErrorActionPreference = 'Continue'
    $o = & git -c commit.gpgsign=false @args 2>&1
    if ($LASTEXITCODE -ne 0) { throw "git $($args -join ' ') failed: $o" }
}
function New-Install([string]$Dir) {
    Write-Utf8 "$Dir/$wrel" ('exit 0' + $LF)
    Write-Utf8 "$Dir/.gitignore" ('.claude/' + $LF)
    [void][IO.Directory]::CreateDirectory("$Dir/scripts")
    [IO.File]::Copy("$repoRoot/scripts/sumela-claude-settings.ps1", "$Dir/scripts/sumela-claude-settings.ps1")
    tgit -C $Dir init -q -b main
    tgit -C $Dir config user.email t@example.com
    tgit -C $Dir config user.name Test
    tgit -C $Dir add -A
    tgit -C $Dir commit -qm init
}
function CS {
    # the script in its own process of this host, started in $i: $script:out, $script:rc
    $ErrorActionPreference = 'Continue'
    Push-Location -LiteralPath $script:i
    try {
        $o = @(& $hostExe -NoProfile -File "$($script:i)/scripts/sumela-claude-settings.ps1" @args 2>&1)
        $script:rc = $LASTEXITCODE
    } finally { Pop-Location }
    $script:out = [string]::Join($LF, @($o | ForEach-Object { ([string]$_).TrimEnd([char]13) }))
}

try {
    $script:i = $work + '/a'; New-Install $i
    $f = $i + '/.claude/settings.local.json'

    Write-Host 't_nothing_without_the_user'
    CS -AddRule $id
    Same 'exit 3' 3 $rc
    Same 'nothing is written, .claude included' $false ([IO.Directory]::Exists("$i/.claude"))
    Has 'it says who decides' $out 'NOTHING IS WRITTEN YET. This is a permission for Claude Code, and the user decides on it, not the agent.'
    Has 'the exact rule' $out $rule
    Has 'the file' $out '/a/.claude/settings.local.json (new)'
    Has 'it holds everywhere in the repository' $out 'in every worktree and on every branch of this repository'
    Has '...and an unreviewed branch''s script and lib/ run' $out 'sumela-wiki.sh and its lib/ files run without asking'
    Has 'the undo' $out "--remove-rule $id"
    CS -HasRule $id
    Same '-HasRule: no' '0 no' "$rc $out"

    Write-Host 't_exactly_one_narrow_rule'
    CS -AddRule $id -ConfirmedByUser
    Same 'exit 0' 0 $rc
    $j = (Read-Text $f) | ConvertFrom-Json
    Same 'the file holds that rule and nothing else' "$rule|1|1|1" "$(@($j.permissions.allow)[0])|$(@($j.permissions.allow).Count)|$(@($j.PSObject.Properties).Count)|$(@($j.permissions.PSObject.Properties).Count)"
    Same 'nothing else in .claude' 1 ([IO.Directory]::GetFileSystemEntries("$i/.claude").Length)
    CS --has-rule $id
    Same '--has-rule, the bash form: yes' '0 yes' "$rc $out"

    Write-Host 't_idempotent'
    $t = Read-Text $f
    CS -AddRule $id -ConfirmedByUser
    Same 'again: exit 0' 0 $rc
    Same '...the same bytes' $t (Read-Text $f)
    CS -RemoveRule $id
    Same 'removed: exit 0' 0 $rc
    Has '...from this file only' $out 'removed the rule from this file'
    Has '...another rule may still allow it' $out 'may still allow the command: /permissions in Claude Code shows them.'
    $t = Read-Text $f
    CS -RemoveRule $id
    Same 'removing again: exit 0' 0 $rc
    Same '...the same bytes' $t (Read-Text $f)

    Write-Host 't_merge_keeps_other_keys_and_order'
    $a = '{' + $LF + '  "z": 1.50,' + $LF + '  "permissions": {' + $LF + '    "allow": [' + $LF + '      "A"'
    $b = $LF + '    ],' + $LF + '    "deny": ["Bash(rm *)"]' + $LF + '  },' + $LF + '  "a": "\u00e9"' + $LF + '}'
    Write-Utf8 $f ($a + $b)
    CS -AddRule $id -ConfirmedByUser
    Same 'one insertion, every other byte kept' ($a + ',' + $LF + '      "' + $rule + '"' + $b) (Read-Text $f)
    CS -RemoveRule $id
    Same '-RemoveRule gives the old bytes back' ($a + $b) (Read-Text $f)

    Write-Host 't_ps_depth_preserved'
    $a = '{"d":"2026-12-01T00:00:00Z","K":1e2,"k":' + ('[' * 40) + '"in"' + (']' * 40) + ',"permissions":{"allow":["A"'
    $b = '],"ask":[]}}'
    Write-Utf8 $f ($a + $b)
    CS -AddRule $id -ConfirmedByUser
    Same '40 levels, a date, 1e2, K beside k: as they were' ($a + ',"' + $rule + '"' + $b) (Read-Text $f)

    Write-Host 't_malformed_json_no_write'
    foreach ($c in @(
            @('cut off', '{"permissions": {"allow": ["A"', 'is not valid JSON'),
            @('empty', '', 'is not valid JSON'),
            @('a comment', ('{ // x' + $LF + '}'), 'is not valid JSON'),
            @('a trailing comma', '{"a":1,}', 'is not valid JSON'),
            @('single quotes', "{'a':1}", 'is not valid JSON'),
            @('a leading zero', '{"a":01}', 'is not valid JSON'),
            @('two values', '{} {}', 'is not valid JSON'),
            @('a key twice', '{"a":1,"a":2}', 'holds a key twice'),
            @('an array', '[]', 'is no JSON object'),
            @('permissions null', '{"permissions":null}', 'that is no object'),
            @('allow with a number', '{"permissions":{"allow":["A",1]}}', 'is no list of strings'),
            @('too deep', ('{"a":' + ('[' * 70) + (']' * 70) + '}'), 'is nested too deeply'),
            @('a BOM', ([string][char]0xFEFF + '{}'), 'starts with a byte-order mark'))) {
        Write-Utf8 $f $c[1]
        CS -AddRule $id -ConfirmedByUser
        Same "$($c[0]): exit 3, untouched, nothing left beside it" ('3|1|' + $c[1]) ("$rc|" + [IO.Directory]::GetFileSystemEntries("$i/.claude").Length + '|' + (Read-Text $f))
        Has "$($c[0]): why" $out $c[2]
    }

    Write-Host 't_tracked_target_refused'
    Write-Utf8 $f ('{}' + $LF)
    tgit -C $i add -f .claude/settings.local.json
    foreach ($m in '-AddRule', '-RemoveRule') {
        if ($m -ceq '-AddRule') { CS $m $id -ConfirmedByUser } else { CS $m $id }
        Same "${m}: exit 3, untouched" ('3|{}' + $LF) ("$rc|" + (Read-Text $f))
        Has '...why' $out 'is tracked by git'
    }
    Has 'removal has its own words' $out 'take the line out with /permissions in Claude Code or by hand'
    foreach ($v in @(@('GIT_LITERAL_PATHSPECS', '1'), @('GIT_NOGLOB_PATHSPECS', '1'), @('GIT_INDEX_FILE', "$work/none"), @('GIT_DIR', "$work/none"), @('GIT_CEILING_DIRECTORIES', $i))) {
        [Environment]::SetEnvironmentVariable($v[0], $v[1])
        try { CS -AddRule $id -ConfirmedByUser } finally { [Environment]::SetEnvironmentVariable($v[0], [NullString]::Value) }
        Same "$($v[0]) does not blind the guard" ('3|True|{}' + $LF) ("$rc|" + $out.Contains('is tracked by git') + '|' + (Read-Text $f))
    }
    $index = [IO.File]::ReadAllBytes("$i/.git/index")
    Write-Utf8 "$i/.git/index" 'broken'
    CS -AddRule $id -ConfirmedByUser
    [IO.File]::WriteAllBytes("$i/.git/index", $index)
    Same 'git cannot answer: refused' ('3|True|{}' + $LF) ("$rc|" + $out.Contains('git cannot say whether') + '|' + (Read-Text $f))
    tgit -C $i rm -q --cached .claude/settings.local.json

    Write-Host 't_home_refused'
    $keep = $env:HOME
    $env:HOME = $i; $env:USERPROFILE = $i
    CS -AddRule $id -ConfirmedByUser
    $env:HOME = $keep; $env:USERPROFILE = $keep
    Has 'the home directory' "$rc $out" 'that is the home directory''s .claude'
    Same '...exit 3, untouched' ('3|{}' + $LF) ("$rc|" + (Read-Text $f))

    Write-Host 't_parallel_adds_leave_one'
    [IO.File]::Delete($f)
    $ps = @(1..4 | ForEach-Object {
            $si = New-Object Diagnostics.ProcessStartInfo $hostExe, ('-NoProfile -File "' + $i + '/scripts/sumela-claude-settings.ps1" -AddRule ' + $id + ' -ConfirmedByUser')
            $si.UseShellExecute = $false; $si.WorkingDirectory = $i; $si.RedirectStandardOutput = $true
            [Diagnostics.Process]::Start($si) })
    foreach ($p in $ps) { [void]$p.StandardOutput.ReadToEnd(); $p.WaitForExit() }
    Same 'four at once: all exit 0, one copy, no leftover' '0,0,0,0 1 1' "$([string]::Join(',', @($ps | ForEach-Object { $_.ExitCode }))) $(@((Read-Text $f) -split [regex]::Escape($rule)).Count - 1) $([IO.Directory]::GetFileSystemEntries("$i/.claude").Length)"

    Write-Host 't_target'
    [IO.File]::Delete($f)
    $main = $i
    tgit -C $main worktree add -q "$work/wt" -b side
    New-Install "$work/other"
    $script:i = "$work/wt"
    CS -AddRule $id -ConfirmedByUser
    Same 'from a worktree: the main checkout''s file' '0 True False' "$rc $([IO.File]::Exists($f)) $([IO.Directory]::Exists("$work/wt/.claude"))"
    CS -AddRule $id -Target "$work/wt"
    Has '-Target: where that one holds' $out 'those started in that worktree, whatever branch is checked out there.'
    CS -RemoveRule $id; CS -AddRule $id -Target $main
    Has '-Target naming the main checkout: its file reaches every worktree' $out 'in every worktree and on every branch of this repository'
    CS -AddRule $id -ConfirmedByUser
    CS -AddRule $id -Target "$work/wt" -ConfirmedByUser
    Same '-Target: the worktree''s file' '0 True' "$rc $([IO.File]::Exists("$work/wt/.claude/settings.local.json"))"
    CS -AddRule $id -Target "$work/other" -ConfirmedByUser
    Same 'another repository: exit 3, untouched' '3 False' "$rc $([IO.Directory]::Exists("$work/other/.claude"))"
    $script:i = $main

    Write-Host 't_unknown_rule_id_refused'
    Write-Utf8 $f '{}'
    foreach ($x in 'other', 'Bash(*)', 'Wiki-digest-bash') { CS -AddRule $x -ConfirmedByUser; Same "id '$x': usage" 2 $rc }
    CS -AddRule wiki-digest-pwsh -ConfirmedByUser
    Same 'wiki-digest-pwsh: not in this release' 3 $rc
    CS -AddRule; Same 'no id' 2 $rc
    CS; Same 'no mode' 2 $rc
    Same 'none of them wrote' '{}' (Read-Text $f)

    Write-Host 't_canary_value_never_printed'
    $all = ''
    foreach ($t in '{"env":{"K":"CANARY-1"},"permissions":{"allow":["CANARY-2"]}}', '{"env":{"CANARY-3":CANARY-4}}', '{"permissions":"CANARY-5"}') {
        Write-Utf8 $f $t
        CS -AddRule $id; $all += $out
        CS -AddRule $id -ConfirmedByUser; $all += $out
        CS -HasRule $id; $all += $out
    }
    Same 'no value of the file in any output' -1 ($all.IndexOf('CANARY', [StringComparison]::Ordinal))
} finally {
    $env:HOME = $oldHome[0]; $env:USERPROFILE = $oldHome[1]
    if ([IO.Directory]::Exists($work)) {
        Get-ChildItem -LiteralPath $work -Recurse -Force -File -ErrorAction SilentlyContinue | ForEach-Object { $_.IsReadOnly = $false }
        [IO.Directory]::Delete($work, $true)
    }
}
Write-Host ''
Write-Host "test_claude_settings.ps1: $($script:pass) passed, $($script:fail) failed"
if ($script:fail -gt 0) { exit 1 }
exit 0
