# tests/test_wiki_tasks.ps1 - the PowerShell twin of sumela-wiki task (R1-19): show and list against
# the bash twin, byte for byte (stdout, stderr and exit code), under any culture.
#
#   t_ps_show_equals_bash_show     every show mode (default, --rules, --decisions, --open-items,
#                                  --handoff-block, --payload, --json) on a record with every entry
#                                  state (an unconfirmed rule, a recent and an old lift, a compacted
#                                  stub, a superseded decision, open and resolved questions, notes,
#                                  two Continue Point blocks, non-ASCII text); found by its block
#                                  (rule 1), by rule 3 on the base, by --task in this checkout, in
#                                  another worktree and on a remote-tracking ref only; a CRLF record
#                                  with a BOM; the refusals (which record, no record, no dev key,
#                                  not a git work tree); usage errors (run by bash for both)
#   t_ps_list_equals_bash_list     list and list --mine (worktrees, refs, newest copy per key)
#   t_ps_writes_run_through_bash   a write from PowerShell lands, through Git Bash
#   t_ps_scale_list                the scale fixture: list from both twins, timed (SKIP_SCALE=1 skips)
# The repositories come from a bash builder run with bash (Git Bash on Windows, Get-GitBash); the
# records are written by the bash twin itself. Without bash the suite SKIPs.
#
# Run:  pwsh -NoProfile -File tests/test_wiki_tasks.ps1   (or: powershell -NoProfile -File ...)
# Exit 0 = all assertions passed, 1 = a failure (printed above).
# Keep this file ASCII-only: Windows PowerShell 5.1 reads a script without a BOM as ANSI.

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$repoRoot = Split-Path -Parent $PSScriptRoot
$toolDir = Join-Path $repoRoot '.sumela/skills/using-second-brain/scripts'
$toolPs = Join-Path $toolDir 'sumela-wiki.ps1'
$toolSh = Join-Path $toolDir 'sumela-wiki.sh'

$script:WikiToolDir = $toolDir
$script:WikiToolRoot = $repoRoot
$script:WikiSub = 'test'
. (Join-Path $toolDir 'lib/wiki-common.ps1')

$script:pass = 0
$script:fail = 0
function Ok([string]$m) { Write-Host "  PASS  $m"; $script:pass++ }
function Bad([string]$m) { Write-Host "  FAIL  $m"; $script:fail++ }
function Skip([string]$m) { Write-Host "  SKIP  $m" }
function Same([string]$label, $expected, $got) {
    if ([string]::Equals([string]$expected, [string]$got, [StringComparison]::Ordinal)) { Ok $label } else { Bad "$label (expected '$expected', got '$got')" }
}
function Has([string]$label, [string]$text, [string]$want) {
    if ($text.IndexOf($want, [StringComparison]::Ordinal) -ge 0) { Ok $label } else { Bad "$label (wanted '$want' in '$text')" }
}
$utf8 = New-Object System.Text.UTF8Encoding $false
$onWindows = ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT)
$LF = [string][char]10
function Write-Text([string]$path, [string]$text) { [IO.File]::WriteAllText($path, $text, $utf8) }
function tgit {
    $ErrorActionPreference = 'Continue'
    $out = & git @args 2>&1
    if ($LASTEXITCODE -ne 0) { throw "git $($args -join ' ') failed: $out" }
    return (@($out | ForEach-Object { [string]$_ }) -join $LF)
}

if ($PSVersionTable.PSEdition -ceq 'Desktop') { $hostExe = Join-Path $PSHOME 'powershell.exe' }
elseif ($onWindows) { $hostExe = Join-Path $PSHOME 'pwsh.exe' }
else { $hostExe = Join-Path $PSHOME 'pwsh' }
if (-not [IO.File]::Exists($hostExe)) { $hostExe = [Diagnostics.Process]::GetCurrentProcess().MainModule.FileName }
$bash = Get-GitBash
$bashPath = $script:WikiGitBashExtraPath
if (-not $bash) {
    Write-Host "  SKIP  no bash ($($script:WikiGitBashWhy)): the task twins are not compared"
    Write-Host ''
    Write-Host 'test_wiki_tasks.ps1: 0 passed, 0 failed (skipped)'
    exit 0
}

function ConvertTo-ArgumentText([string]$Value) {
    if ($Value.Length -gt 0 -and $Value.IndexOfAny([char[]]" `t`n`v`"") -lt 0) { return $Value }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append([char]34)
    $slashes = 0
    foreach ($ch in $Value.ToCharArray()) {
        if ([int]$ch -eq 92) { $slashes++; continue }
        if ([int]$ch -eq 34) { [void]$sb.Append([char]92, 2 * $slashes + 1) }
        elseif ($slashes -gt 0) { [void]$sb.Append([char]92, $slashes) }
        $slashes = 0
        [void]$sb.Append($ch)
    }
    [void]$sb.Append([char]92, 2 * $slashes)
    [void]$sb.Append([char]34)
    return $sb.ToString()
}
function Invoke-Child([string]$exe, [string[]]$argList, [string]$dir, [hashtable]$envs) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    $psi.WorkingDirectory = $dir
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = $utf8
    $psi.StandardErrorEncoding = $utf8
    if ($onWindows -and [string]::Equals([IO.Path]::GetFileName($exe), 'bash.exe', [StringComparison]::OrdinalIgnoreCase)) {
        $psi.Arguments = [string]::Join(' ', @($argList | ForEach-Object { '"' + $_.Replace('\', '/') + '"' }))
        if ($bashPath) { $psi.EnvironmentVariables['PATH'] = $bashPath + ';' + $psi.EnvironmentVariables['PATH'] }
    } else {
        $psi.Arguments = [string]::Join(' ', @($argList | ForEach-Object { ConvertTo-ArgumentText $_ }))
    }
    if ($envs) { foreach ($k in $envs.Keys) { $psi.EnvironmentVariables[$k] = [string]$envs[$k] } }
    $p = [Diagnostics.Process]::Start($psi)
    try {
        $p.StandardInput.Close()
        $o = $p.StandardOutput.ReadToEndAsync(); $e = $p.StandardError.ReadToEndAsync()
        $p.WaitForExit()
        return [pscustomobject]@{ Out = $o.Result; Err = $e.Result; Code = $p.ExitCode }
    } finally { $p.Dispose() }
}
function P([string]$path) { return $path.Replace('\', '/') }
function Invoke-Ps([string[]]$argList) { return Invoke-Child $hostExe (@('-NoProfile', '-File', $toolPs) + $argList) $work $null }
function Invoke-Sh([string[]]$argList) { return Invoke-Child $bash (@((P $toolSh)) + $argList) $work $null }
function Invoke-BashText([string]$text) {
    $f = Join-Path $work ('sh-' + [guid]::NewGuid().ToString('N') + '.sh')
    Write-Text $f ('set -u' + $LF + $text + $LF)
    return Invoke-Child $bash @((P $f)) $work $null
}
# Both twins with the same arguments: the same stdout, stderr and exit code.
function Compare-Twins([string]$label, [string[]]$argList) {
    $s = Invoke-Sh $argList
    $p = Invoke-Ps $argList
    if ([string]::Equals($s.Out, $p.Out, [StringComparison]::Ordinal) -and [string]::Equals($s.Err, $p.Err, [StringComparison]::Ordinal) -and ($s.Code -eq $p.Code)) {
        Ok "$label (exit $($s.Code))"
    } else {
        Bad "$label`n    bash exit $($s.Code):`n$($s.Out)$($s.Err)    pwsh exit $($p.Code):`n$($p.Out)$($p.Err)"
    }
    return $s
}

$work = Join-Path ([IO.Path]::GetTempPath()) ('wiki-tasks-ps-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($work)
$work = Resolve-WikiPhysical ((Resolve-Path -LiteralPath $work).ProviderPath)
$w = P $work
$savedEnv = @{}
$envNames = @('XDG_STATE_HOME', 'LOCALAPPDATA', 'GIT_DIR', 'GIT_WORK_TREE', 'WIKI_PATH', 'SUMELA_SUMMARIES_DIR', 'GIT_CONFIG_NOSYSTEM', 'GIT_CONFIG_GLOBAL', 'WF_GITCONFIG', 'TMPDIR', 'TMP', 'TEMP')
foreach ($n in $envNames) { $savedEnv[$n] = [Environment]::GetEnvironmentVariable($n) }
try {
    foreach ($n in @('GIT_DIR', 'GIT_WORK_TREE', 'WIKI_PATH', 'SUMELA_SUMMARIES_DIR')) { [Environment]::SetEnvironmentVariable($n, [NullString]::Value) }
    $workTmp = Join-Path $work 'tmp'
    [void][IO.Directory]::CreateDirectory($workTmp)
    foreach ($n in @('TMPDIR', 'TMP', 'TEMP')) { [Environment]::SetEnvironmentVariable($n, $workTmp) }
    $env:GIT_CONFIG_NOSYSTEM = '1'
    $ErrorActionPreference = 'Continue'
    $callerAutocrlf = (@(& git config --global --get core.autocrlf 2>$null) -join '').Trim()
    $ErrorActionPreference = 'Stop'
    $gitconfig = Join-Path $work 'gitconfig'
    $gitEmpty = Join-Path $work 'git-empty'
    Write-Text $gitconfig ''; Write-Text $gitEmpty ''
    [void](tgit config --file $gitconfig core.attributesFile $gitEmpty)
    [void](tgit config --file $gitconfig core.excludesFile $gitEmpty)
    if ($callerAutocrlf.Length -gt 0) { [void](tgit config --file $gitconfig core.autocrlf $callerAutocrlf) }
    $env:GIT_CONFIG_GLOBAL = $gitconfig
    $env:WF_GITCONFIG = $gitconfig
    if ($onWindows) { $env:LOCALAPPDATA = Join-Path $work 'localappdata'; [void][IO.Directory]::CreateDirectory($env:LOCALAPPDATA) }
    else { $env:XDG_STATE_HOME = Join-Path $work 'state' }

    $ci = [Globalization.CultureInfo]::CurrentCulture.Name
    $r = Invoke-Child $hostExe @('-NoProfile', '-Command', '[Globalization.CultureInfo]::CurrentCulture.Name') $work $null
    Write-Host ("  note  culture: this suite " + $ci + ", a child pwsh " + $r.Out.Trim())

    # The repositories, from one bash run; the records are written by the bash twin.
    $b = @'
W="__W__"; TOOL="__TOOL__"
D="$(printf '\302\267')"; M_="$(printf '\342\200\224')"; AR="$(printf '\342\206\222')"
T() { local d="$1"; shift; bash "$TOOL" -C "$d" task "$@" > /dev/null || { echo "task $* failed in $d" >&2; exit 1; }; }
mk() {
  local d="$1" m="$1/main"
  mkdir -p "$d" && git init -q --bare -b main "$d/origin.git" && git init -q -b main "$m" &&
    git -C "$m" config user.name "Fixture Dev" && git -C "$m" config user.email fixture.dev@example.com &&
    git -C "$m" config sumela.devKey dev-one && git -C "$m" config commit.gpgsign false &&
    mkdir -p "$m/.git/fx-no-hooks" && git -C "$m" config core.hooksPath "$m/.git/fx-no-hooks" &&
    git -C "$m" remote add origin "$d/origin.git" &&
    mkdir -p "$m/.sumela" "$m/docs/second-brain/wiki" && printf '0.20.1\n' > "$m/.sumela/VERSION" &&
    printf '.sumela/.wiki/\n' > "$m/.gitignore" && printf '# Log\n' > "$m/docs/second-brain/wiki/_LOG.md" &&
    git -C "$m" add -A && git -C "$m" commit -qm init && git -C "$m" push -q origin main &&
    git -C "$m" fetch -q origin && git -C "$m" remote set-head origin main > /dev/null
}
R=docs/second-brain/wiki/_tasks
K=2026-01-05-twin-task
mk "$W/fx" || exit 1
M="$W/fx/main"
TITLE="$(printf 'Twin task: \303\226nbellek \304\260\303\247erik \342\200\224 a\304\237 zaman a\305\237\304\261m\304\261')"
T "$M" new "$TITLE" --key "$K"
T "$M" rule "keep the public API unchanged $M_ callers depend on it"
T "$M" rule --by agent "the parser stays in one file"
T "$M" rule "no new dependency"
T "$M" lift R3 "the user allowed one"
T "$M" decide "one parser $M_ simpler" --home "AD candidate (deferred)"
T "$M" decide "two parsers share a lexer $M_ $(printf '\304\260\303\247erik')"
T "$M" supersede D1 --by D2 "the lexer is shared"
T "$M" question "does the parser stream?"
T "$M" question "is UTF-16 input possible?"
T "$M" resolve Q2 "no; inputs are UTF-8"
T "$M" note "the lexer is table-driven"
F="$M/$R/$K.md"
# an old lift (outside the 7-day window) and a compacted stub, by hand
awk -v d="$D" -v m="$M_" -v a="$AR" '{ print } /^## Task Ground Rules$/ {
  print "- ~~R9 " d " 2025-01-01 " d " user " d " an old rule~~ " m " lifted 2025-01-02: long gone"
  print "- ~~R10~~ " a " archive/tasks/x-1.md" }' "$F" > "$W/x" && cp "$W/x" "$F"
git -C "$M" worktree add -q -b task/twin "$W/fx/wt" main
T "$M" attach --task "$K" --worktree "$W/fx/wt"
git -C "$W/fx/wt" add -- "$R/$K.md" && git -C "$W/fx/wt" commit -qm "docs(memory): attach" -- "$R/$K.md"
T "$W/fx/wt" continue "next: the lexer tests"
git -C "$M" worktree add -q -b task/twin-2 "$W/fx/wt2" main
T "$W/fx/wt" attach --task "$K" --branch task/twin-2
T "$M" new "Second record, pre-branch" --key 2026-01-06-second
T "$M" rule "a rule in the second record"
# fx2: two pre-branch records (ambiguous); fx3: a CRLF record with a BOM
mk "$W/fx2" || exit 1
T "$W/fx2/main" new "First" --key 2026-01-07-first
T "$W/fx2/main" new "Second" --key 2026-01-07-second
mk "$W/fx3" || exit 1
T "$W/fx3/main" new "CRLF record" --key 2026-01-08-crlf
T "$W/fx3/main" rule "a rule written before the CRLF"
f3="$W/fx3/main/$R/2026-01-08-crlf.md"
{ printf '\357\273\277'; LC_ALL=C sed 's/$/\r/' "$f3"; } > "$W/x" && cp "$W/x" "$f3"
# fx4: a record on a remote-tracking ref only
mk "$W/fx4" || exit 1
git -C "$W/fx4/main" worktree add -q -b task/pushed "$W/fx4/wt" main
T "$W/fx4/main" new "Pushed record" --key 2026-01-09-pushed
T "$W/fx4/main" attach --task 2026-01-09-pushed --worktree "$W/fx4/wt"
T "$W/fx4/wt" rule "a rule that was pushed"
git -C "$W/fx4/wt" add -- "$R/2026-01-09-pushed.md" && git -C "$W/fx4/wt" commit -qm "docs(memory): pushed" -- "$R/2026-01-09-pushed.md"
git -C "$W/fx4/wt" push -q origin task/pushed
git -C "$W/fx4/main" worktree remove "$W/fx4/wt" && git -C "$W/fx4/main" branch -q -D task/pushed
mkdir -p "$W/nogit/.sumela"
'@
    $b = $b.Replace('__W__', $w).Replace('__TOOL__', (P $toolSh))
    $r = Invoke-BashText $b
    if ($r.Code -ne 0) { Bad ('building the repositories: ' + $r.Out + $r.Err); throw 'no fixtures' }
    Ok 'the repositories (records written by the bash twin)'
    $K = '2026-01-05-twin-task'
    $M = Join-Path $work 'fx/main'
    $WT = Join-Path $work 'fx/wt'

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_show_equals_bash_show'
    $modes = @('', '--rules', '--decisions', '--open-items', '--handoff-block', '--payload', '--json')
    foreach ($mo in $modes) {
        $a = @('-C', $WT, 'task', 'show'); if ($mo) { $a += $mo }
        [void](Compare-Twins ('rule 1 (the branch block), show ' + $mo) $a)
    }
    foreach ($mo in $modes) {
        $a = @('-C', $WT, 'task', 'show', '--task', $K); if ($mo) { $a += $mo }
        [void](Compare-Twins ('--task, this checkout, show ' + $mo) $a)
    }
    $s = Compare-Twins 'rule 3: the one untracked record on the base' @('-C', $M, 'task', 'show', '--payload')
    Has '...it is the second record' $s.Out 'TASK_KEY: 2026-01-06-second'
    foreach ($mo in @('', '--payload', '--rules')) {
        $a = @('-C', $M, 'task', 'show', '--task', $K); if ($mo) { $a += $mo }
        $s = Compare-Twins ('--task, the newest copy in another worktree, show ' + $mo) $a
    }
    Has '...it reads the first worktree''s copy (the newest)' $s.Out '- R1 '
    $s = Compare-Twins 'a copy on a remote-tracking ref only (--payload)' @('-C', (Join-Path $work 'fx4/main'), 'task', 'show', '--task', '2026-01-09-pushed', '--payload')
    Has '...TASK_RECORD is <ref>:<path>' $s.Out 'TASK_RECORD: refs/remotes/origin/task/pushed:docs/second-brain/wiki/_tasks/2026-01-09-pushed.md'
    [void](Compare-Twins 'the same, default show' @('-C', (Join-Path $work 'fx4/main'), 'task', 'show', '--task', '2026-01-09-pushed'))
    foreach ($mo in @('', '--rules', '--json')) {
        $a = @('-C', (Join-Path $work 'fx3/main'), 'task', 'show'); if ($mo) { $a += $mo }
        [void](Compare-Twins ('a CRLF record with a BOM, show ' + $mo) $a)
    }
    $s = Compare-Twins 'two pre-branch records: which record? (exit 3)' @('-C', (Join-Path $work 'fx2/main'), 'task', 'show')
    Same '...exit 3' 3 $s.Code
    Has '...the candidates' $s.Err '  2026-01-07-first '
    $s = Compare-Twins 'no record for the key (exit 3)' @('-C', $M, 'task', 'show', '--task', '2026-02-02-nothing')
    Has '...says no record' $s.Err 'no record 2026-02-02-nothing'
    [void](Compare-Twins 'not a git work tree (exit 3)' @('-C', (Join-Path $work 'nogit'), 'task', 'show'))
    [void](Compare-Twins 'usage: an unknown show option (bash for both)' @('-C', $M, 'task', 'show', '--bogus'))
    [void](Compare-Twins 'usage: two modes' @('-C', $M, 'task', 'show', '--rules', '--json'))
    [void](Compare-Twins 'usage: a bad key' @('-C', $M, 'task', 'show', '--task', '../x'))
    [void](tgit -C (Join-Path $work 'fx2/main') config --unset sumela.devKey)
    $s = Compare-Twins 'no dev key: nothing is mine (exit 3)' @('-C', (Join-Path $work 'fx2/main'), 'task', 'show')
    Has '...says sumela.devKey is not set' $s.Err 'sumela.devKey is not set'

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_list_equals_bash_list'
    $s = Compare-Twins 'list (worktrees and refs)' @('-C', $M, 'task', 'list')
    Has '...the twin task, from its newest copy' $s.Out ($K + ' ')
    [void](Compare-Twins 'list --mine' @('-C', $M, 'task', 'list', '--mine'))
    [void](Compare-Twins 'list on a remote-tracking ref' @('-C', (Join-Path $work 'fx4/main'), 'task', 'list'))
    [void](Compare-Twins 'list --mine without a dev key (exit 3)' @('-C', (Join-Path $work 'fx2/main'), 'task', 'list', '--mine'))
    [void](Compare-Twins 'list --legacy-pending (bash for both)' @('-C', $M, 'task', 'list', '--legacy-pending'))

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_writes_run_through_bash'
    $p = Invoke-Ps @('-C', $WT, 'task', 'rule', 'a rule written from PowerShell -- through bash')
    Same 'task rule from PowerShell: exit 0' 0 $p.Code
    Has '...it landed' ([IO.File]::ReadAllText((Join-Path $WT ('docs/second-brain/wiki/_tasks/' + $K + '.md')), $utf8)) 'a rule written from PowerShell -- through bash'
    [void](Compare-Twins 'show --rules after it' @('-C', $WT, 'task', 'show', '--rules'))

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_scale_list'
    if ($env:SKIP_SCALE) { Skip 'SKIP_SCALE is set' }
    else {
        $lib = P (Join-Path $repoRoot 'tests/lib')
        $r = Invoke-BashText ('. "' + $lib + '/wiki-scale-fixture.sh"' + $LF + 'wsf_build "' + $w + '/sc" > /dev/null || exit 1' + $LF + 'git -C "' + $w + '/sc/main" config sumela.devKey dev-02')
        if ($r.Code -ne 0) { Bad ('building the scale fixture: ' + $r.Err) }
        else {
            $sw = Join-Path $work 'sc/wt-01'
            $t0 = [Diagnostics.Stopwatch]::StartNew(); $s = Invoke-Sh @('-C', $sw, 'task', 'list'); $ts = $t0.ElapsedMilliseconds
            $t0 = [Diagnostics.Stopwatch]::StartNew(); $p = Invoke-Ps @('-C', $sw, 'task', 'list'); $tp = $t0.ElapsedMilliseconds
            if ([string]::Equals($s.Out, $p.Out, [StringComparison]::Ordinal) -and [string]::Equals($s.Err, $p.Err, [StringComparison]::Ordinal) -and ($s.Code -eq $p.Code)) { Ok "list on the scale fixture: both twins agree (exit $($s.Code))" }
            else { Bad "list on the scale fixture differs`n    bash:`n$($s.Out)$($s.Err)    pwsh:`n$($p.Out)$($p.Err)" }
            Write-Host "  time  list: bash $ts ms, pwsh $tp ms"
            $t0 = [Diagnostics.Stopwatch]::StartNew(); $p = Invoke-Ps @('-C', $sw, 'task', 'show', '--task', '2026-09-09-task-008', '--payload'); $tp = $t0.ElapsedMilliseconds
            $s = Invoke-Sh @('-C', $sw, 'task', 'show', '--task', '2026-09-09-task-008', '--payload')
            Same 'show --payload on the scale fixture: both twins agree' ($s.Code.ToString() + $s.Out + $s.Err) ($p.Code.ToString() + $p.Out + $p.Err)
            Write-Host "  time  show --payload: pwsh $tp ms"
        }
    }
} catch {
    Bad ('the suite stopped: ' + $_.Exception.Message + ' ' + $_.InvocationInfo.PositionMessage)
} finally {
    foreach ($n in $envNames) {
        if ($null -eq $savedEnv[$n]) { [Environment]::SetEnvironmentVariable($n, [NullString]::Value) } else { [Environment]::SetEnvironmentVariable($n, [string]$savedEnv[$n]) }
    }
    try { [IO.Directory]::Delete($work, $true) } catch { Write-Host "  note: could not remove $work" }
}

Write-Host ''
Write-Host "test_wiki_tasks.ps1: $($script:pass) passed, $($script:fail) failed"
if ($script:fail -gt 0) { exit 1 }
exit 0
