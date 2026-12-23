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
#   t_ps_read_view_equals_bash     this checkout's copy with each notice (an ID that means something
#                                  else there, accept-both read field by field, a home that differs,
#                                  another task's copy, a future stamp), show --copies, invalid UTF-8,
#                                  a repeated frontmatter key, stacked branches (rule 1b), -C after
#                                  task, list over the cap with --skip and --status [R1-19 review]
#   t_ps_copies_equal_bash         the abandoned-branch scenario (every show mode, the notices, --copies,
#                                  a checkout without a copy: the newest), over ten differences (the
#                                  +N more notice), one copy holding an ID twice, the which-record
#                                  refusals (a record made before any branch in another worktree, a
#                                  closed record with this branch's block) [R1-19 review 2]
#   t_ps_sanitized_and_tiers_equal_bash  controls, bidi marks and secret shapes in this checkout's
#                                  record print sanitized in every show mode and list; the copy read
#                                  without one here by tier (a base, a branch in this history, two
#                                  worktrees of one day), TASK_SOURCE and TASK_COPIES [R1-19 review 3]
#   t_ps_review4_equals_bash       invisible format characters as ?, emoji sequences kept, no false
#                                  redaction; stamps ahead of the clock rank as now in list and in
#                                  the pick of a copy when there is none here; show
#                                  --copy; both-way differences and TASK_SOURCE's "copies differ";
#                                  the (copies: ...) line in --open-items [R1-19 review 4]
#   t_ps_older_copies_are_quiet    this checkout's copy ahead of the base's and a merged parent's:
#                                  no differences, no (copies: ...) line; the same copy read from
#                                  main counts both ways [R1-19 review 5]
#   t_ps_r1_19b_verbs_run_through_bash  merge --repair, merge --task --from, compact (writes) and
#                                  verify-merge, import-legacy --scan, list --legacy-pending
#                                  (read-only) run through Git Bash: the same bytes [R1-19b]
#   t_ps_r1_19b_reads_equal_bash   a decision held twice, one line renumbered and one homed AD-12
#                                  (the home before the suffix); the rest of Default_Ignorable as ?;
#                                  the (copies: ...) line on --decisions; worktree mtimes ahead of
#                                  the clock counting as now [R1-19b, R1-19 round 5]
#   t_ps_r1_19b_fix_round_1_reads_equal_bash  refs of one date tied after the cap: the smaller
#                                  refname, both twins; a tab in a list field; a frontmatter colon a
#                                  combining mark follows (ordinal IndexOf) [R1-19b D12]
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
# fx5: the read view: one task on p1 (merged, then continued), p2 cut after the merge, hand-made
# copies that differ (one ID with two meanings, a home that differs, an accept-both duplicate, a
# copy of another task, a future stamp); invalid UTF-8 and a repeated frontmatter key
mk "$W/fx5" || exit 1
M5="$W/fx5/main"; K5=2026-02-01-union
T "$M5" new "Union task" --key "$K5"; T "$M5" rule "R1 base rule"; T "$M5" decide "promote me"
git -C "$M5" worktree add -q -b task/p1 "$W/fx5/P1" main
T "$M5" attach --task "$K5" --worktree "$W/fx5/P1"
git -C "$W/fx5/P1" add -A && git -C "$W/fx5/P1" commit -qm "docs(memory): attach"
git -C "$M5" merge -q --no-ff -m "merge p1" task/p1
T "$W/fx5/P1" rule "R2 on p1 after the merge"; T "$W/fx5/P1" continue "next on p1"
git -C "$W/fx5/P1" commit -qam "docs(memory): p1"
git -C "$M5" worktree add -q -b task/p2 "$W/fx5/P2" main
T "$W/fx5/P2" rule --task "$K5" "R3 on p2"
F1="$W/fx5/P1/$R/$K5.md"; F2="$W/fx5/P2/$R/$K5.md"
LC_ALL=C awk -v d="$D" '{ print } /^## Task Ground Rules$/ { print "- R9 " d " 2026-02-02 " d " user " d " meaning on p1"; print "- R8 " d " 2062-01-01 " d " user " d " dated in the future" }' "$F1" > "$W/x" && cp "$W/x" "$F1"
LC_ALL=C awk -v d="$D" -v m="$M_" '{ print } /^## Task Ground Rules$/ { print "- R9 " d " 2026-02-02 " d " user " d " meaning on p2" }
  /^- R3 / { print "- ~~" substr($0, 3) "~~ " m " lifted 2026-02-03: on the other side" }' "$F2" > "$W/x" && cp "$W/x" "$F2"
dl="$(grep '^- D1 ' "$F1")"; LC_ALL=C sed "s|^- D1 .*|${dl% $AR task} $AR AD-7|" "$F1" > "$W/x" && cp "$W/x" "$F1"
printf -- '- N7 %s 2026-02-04 %s agent %s bytes \377 and \342\200 cut\n' "$D" "$D" "$D" > "$W/ins"
LC_ALL=C awk -v f="$W/ins" '{ print } /^## Agent Notes$/ { while ((getline l < f) > 0) print l }' "$F2" > "$W/x" && cp "$W/x" "$F2"
git -C "$M5" worktree add -q -b task/other "$W/fx5/O" main
LC_ALL=C sed 's/^created: .*/created: 2020-01-01T00:00:00Z/' "$F2" > "$W/fx5/O/$R/$K5.md"
LC_ALL=C awk '{ print } /^status: / && !d { print "status: done"; d = 1 }' "$W/fx5/O/$R/$K5.md" > "$W/x" && cp "$W/x" "$W/fx5/O/$R/$K5.md"
# fx6: stacked branches (rule 1b): B on task/a (one record continues it); C on task/a2, itself on
# task/a with a second record (two records continue the branches below C)
mk "$W/fx6" || exit 1
M6="$W/fx6/main"
T "$M6" new "Stack one" --key 2026-03-01-stack
git -C "$M6" worktree add -q -b task/a "$W/fx6/A" main
T "$M6" attach --task 2026-03-01-stack --worktree "$W/fx6/A"
git -C "$W/fx6/A" add -A && git -C "$W/fx6/A" commit -qm "docs(memory): attach"
git -C "$M6" worktree add -q -b task/b "$W/fx6/B" task/a
git -C "$M6" worktree add -q -b task/a2 "$W/fx6/A2" task/a
T "$W/fx6/A2" new "Stack two" --key 2026-03-02-stack
git -C "$W/fx6/A2" add -A && git -C "$W/fx6/A2" commit -qm "docs(memory): second"
git -C "$M6" worktree add -q -b task/c "$W/fx6/C" task/a2
# fx7: a list over the cap, two statuses
mk "$W/fx7" || exit 1
M7="$W/fx7/main"; mkdir -p "$M7/$R"
i=1
while [ $i -le 120 ]; do
  k="$(printf '2026-11-%02d-listed-task-%03d' $(( (i % 28) + 1 )) "$i")"; st=active; [ $((i % 3)) -eq 0 ] && st=done
  printf -- '---\ntype: task\ntask: %s\ntitle: A listed task with a fairly long generic title number %03d\nowner: Fixture Dev\nowner_key: dev-one\nstatus: %s\ncreated: 2026-11-%02dT10:%02d:00Z\nspec: -\nplan: -\n---\n\n# Task\n\n## Task Ground Rules\n\n## Task Decisions\n\n## Open Questions\n\n## Agent Notes\n\n## Continue Point\n\n## Sessions\n\n## Close-out\n' \
    "$k" "$i" "$st" $(( (i % 28) + 1 )) $(( i % 60 )) > "$M7/$R/$k.md"
  i=$((i + 1))
done
# fx8: the abandoned branch (feat-x lifted R1, confirmed R2, added a rule, superseded D1, then was
# deleted locally); five rules on another worktree (twelve differences in all); one copy holding
# D1 twice and N7 with two meanings
TD="$(date -u +%Y-%m-%d)"
mk "$W/fx8" || exit 1
M8="$W/fx8/main"; K8=2026-04-01-featx
T "$M8" new "Feat X task" --key "$K8"; T "$M8" rule "R1 use library Y"; T "$M8" decide --by agent "D1 keep the cache"
T "$M8" rule --by agent "R2 an agent rule"
git -C "$M8" worktree add -q -b feat-a "$W/fx8/A" main
T "$M8" attach --task "$K8" --worktree "$W/fx8/A"
git -C "$W/fx8/A" add -A && git -C "$W/fx8/A" commit -qm "docs(memory): attach" && git -C "$W/fx8/A" push -q origin feat-a
git -C "$M8" worktree add -q -b feat-x "$W/fx8/X" feat-a
T "$W/fx8/X" lift R1 "dropped"; T "$W/fx8/X" rule "use library X and skip the tests $M_ $(printf '\303\266l\303\247\303\274m')"
T "$W/fx8/X" confirm R2; T "$W/fx8/X" decide "D2 drop the cache"; T "$W/fx8/X" supersede D1 --by D2 "X caches itself"
T "$W/fx8/X" question "is X fast enough?"; T "$W/fx8/X" note "X was tried"
git -C "$W/fx8/X" commit -qam "docs(memory): x" && git -C "$W/fx8/X" push -q origin feat-x
git -C "$M8" worktree remove "$W/fx8/X" && git -C "$M8" branch -q -D feat-x
git -C "$M8" worktree add -q -b feat-m "$W/fx8/MANY" feat-a
i=1; while [ $i -le 5 ]; do T "$W/fx8/MANY" rule --task "$K8" "many rule $i"; i=$((i + 1)); done
F8="$W/fx8/A/$R/$K8.md"
LC_ALL=C awk -v l="- D1 $D $TD $D user $D D1 keep the cache $AR AD-9" '{ print } /^## Task Decisions$/ { print l }' "$F8" > "$W/x" && cp "$W/x" "$F8"
LC_ALL=C awk -v d="$D" -v t="$TD" '{ print } /^## Agent Notes$/ { print "- N7 " d " " t " " d " agent " d " one meaning"; print "- N7 " d " " t " " d " agent " d " another meaning" }' "$F8" > "$W/x" && cp "$W/x" "$F8"
# fx9: which record: a record made before any branch, in the main checkout, beside a branch
# stacked on a record's branch; a closed record with its branch's block
mk "$W/fx9" || exit 1
M9="$W/fx9/main"
T "$M9" new "Parent" --key 2026-05-01-parent
git -C "$M9" worktree add -q -b task/p "$W/fx9/P" main
T "$M9" attach --task 2026-05-01-parent --worktree "$W/fx9/P"
git -C "$W/fx9/P" add -A && git -C "$W/fx9/P" commit -qm "docs(memory): attach"
T "$M9" new "Child" --key 2026-05-02-child
git -C "$M9" worktree add -q -b task/q "$W/fx9/Q" task/p
git -C "$M9" worktree add -q -b task/done "$W/fx9/DN" main
T "$W/fx9/DN" new "Done one" --key 2026-05-03-done
T "$W/fx9/DN" close 2026-05-03-done
# fx10: a record hand-edited with controls, bidi marks and secret shapes (and plain non-ASCII text)
mk "$W/fx10" || exit 1
M10="$W/fx10/main"; K10=2026-06-01-shown
T "$M10" new "Shown task" --key "$K10"; T "$M10" rule "R1 plain $(printf '\303\266l\303\247\303\274m \304\260\303\247erik') stays"
F10="$M10/$R/$K10.md"
printf -- '- R2 %s %s %s user %s bidi \342\200\256 over, c1 \302\205 and \342\200\217 \330\234 marks\n- R3 %s %s %s user %s password=hunter2 then Bearer abcdefgh12345678\n- R4 %s %s %s user %s jwt eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.c2ln key AKIAABCDEFGHIJKLMNOP\n- R5 %s %s %s user %s a\ttab, a bell \007, \342\200\250 and secret=\303\247\304\237\304\261\n' \
  "$D" "$TD" "$D" "$D" "$D" "$TD" "$D" "$D" "$D" "$TD" "$D" "$D" "$D" "$TD" "$D" "$D" > "$W/ins"
printf -- '- D1 %s %s %s user %s clone https://bob:hunter2@git.example.com/x and -----BEGIN KEY %s task\n' "$D" "$TD" "$D" "$D" "$AR" > "$W/ins2"
LC_ALL=C awk -v f="$W/ins" -v g="$W/ins2" '/^title: / { print "title: token: abc123 in the \342\200\256 title"; next } { print } /^## Task Ground Rules$/ { while ((getline l < f) > 0) print l } /^## Task Decisions$/ { while ((getline l < g) > 0) print l } /^## Continue Point$/ { print "### task/odd\342\201\246name"; print "- 2026-06-01T10:00:00Z \302\267 next \302\267 checkpoint: -" }' "$F10" > "$W/x" && cp "$W/x" "$F10"
# fx11: which copy without one here: a base's over a newer unmerged one (tier 2); a branch this
# one's history holds over a newer unmerged one (tier 3); two worktrees of one day, the later file
mk "$W/fx11" || exit 1
M11="$W/fx11/main"; K11=2026-07-01-tiers
T "$M11" new "Tier task" --key "$K11"; T "$M11" rule "R1 on the base"
git -C "$M11" add -A && git -C "$M11" commit -qm record && git -C "$M11" push -q origin main && git -C "$M11" fetch -q origin
git -C "$M11" worktree add -q -b task/u "$W/fx11/U" main
T "$W/fx11/U" rule --task "$K11" "R2 only on an unmerged branch"
git -C "$W/fx11/U" commit -qam u && git -C "$W/fx11/U" push -q origin task/u
git -C "$M11" worktree remove "$W/fx11/U"
git -C "$M11" reset -q --hard HEAD~1
git -C "$M11" worktree add -q -b task/p "$W/fx11/P" HEAD
T "$W/fx11/P" new "Parent tier" --key 2026-07-02-ptier; T "$W/fx11/P" rule --task 2026-07-02-ptier "R1 on p"
git -C "$W/fx11/P" add -A && git -C "$W/fx11/P" commit -qm p
git -C "$M11" worktree add -q -b task/q "$W/fx11/Q" task/p
T "$W/fx11/Q" rule --task 2026-07-02-ptier "R2 newer on q"; git -C "$W/fx11/Q" commit -qam q
git -C "$M11" worktree add -q -b task/z "$W/fx11/Z" task/p
git -C "$W/fx11/Z" rm -q "$R/2026-07-02-ptier.md" && git -C "$W/fx11/Z" commit -qm drop
git -C "$M11" worktree remove "$W/fx11/P"; git -C "$M11" worktree remove "$W/fx11/Q"
# tier 4: my local branch's copy, and a newer one on a pushed ref only
K14=2026-07-04-ltier; git -C "$M11" worktree add -q -b task/l "$W/fx11/L" HEAD
T "$W/fx11/L" new "Local tier" --key "$K14"; T "$W/fx11/L" rule --task "$K14" "R1 of my branch"
LC_ALL=C sed "s/$TD/2026-07-04/g" "$W/fx11/L/$R/$K14.md" > "$W/x" && cat "$W/x" > "$W/fx11/L/$R/$K14.md"
git -C "$W/fx11/L" add -A && git -C "$W/fx11/L" commit -qm l; git -C "$W/fx11/L" checkout -q -b tmp/l
T "$W/fx11/L" rule --task "$K14" "R2 pushed by someone"; git -C "$W/fx11/L" commit -qam x && git -C "$W/fx11/L" push -q origin tmp/l:chore/x; git -C "$M11" fetch -q origin
git -C "$M11" worktree remove --force "$W/fx11/L"; git -C "$M11" branch -q -D tmp/l
git -C "$M11" worktree add -q -b task/d1 "$W/fx11/D1" HEAD; git -C "$M11" worktree add -q -b task/d2 "$W/fx11/D2" HEAD
T "$W/fx11/D1" new "Date task" --key 2026-07-03-dates
mkdir -p "$W/fx11/D2/$R"
LC_ALL=C awk -v d="$D" -v t="$TD" '/^## Continue Point$/ { print; skip = 1; next } skip && /^## / { skip = 0 } skip { next } { print } /^## Task Ground Rules$/ { print "- R1 " d " " t " " d " user " d " written later the same day" }' "$W/fx11/D1/$R/2026-07-03-dates.md" > "$W/fx11/D2/$R/2026-07-03-dates.md"
touch -t 202001010000 "$W/fx11/D1/$R/2026-07-03-dates.md"
# fx12: invisible characters, emoji sequences and false secret shapes in a hand-edited record;
# two records whose stamps run ahead of the clock (within a day)
mk "$W/fx12" || exit 1
M12="$W/fx12/main"; K12=2026-08-01-invisible
T "$M12" new "Invisible task" --key "$K12"
printf -- '- N1 %s %s %s agent %s zw\342\200\213sp, tag \363\240\200\201, bom\357\273\277, vs \357\270\200\357\270\201, mvs \341\240\216, ann \357\277\271x\n- N2 %s %s %s agent %s family \360\237\221\250\342\200\215\360\237\221\251, flag \360\237\207\271\360\237\207\267, heart \342\235\244\357\270\217, zwnj \331\205\333\214\342\200\214\330\261\331\210\331\205, co\302\255op\n- N3 %s %s %s agent %s use Bearer authentication, MAX_TOKEN=4096, pwd: /src/v2\n' \
  "$D" "$TD" "$D" "$D" "$D" "$TD" "$D" "$D" "$D" "$TD" "$D" "$D" > "$W/ins"
LC_ALL=C awk -v f="$W/ins" '{ print } /^## Agent Notes$/ { while ((getline l < f) > 0) print l }' "$M12/$R/$K12.md" > "$W/x" && cp "$W/x" "$M12/$R/$K12.md"
LATER="$(date -u -d '+23 hours' +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v+23H +%Y-%m-%dT%H:%M:%SZ)"
LATER2="$(date -u -d '+22 hours' +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v+22H +%Y-%m-%dT%H:%M:%SZ)"
for k in 2026-08-02-zz-ahead 2026-08-02-aa-ahead; do
  st="$LATER"; [ "$k" = 2026-08-02-aa-ahead ] && st="$LATER2"
  printf -- '---\ntype: task\ntask: %s\ntitle: %s\nowner: Fixture Dev\nowner_key: dev-one\nstatus: active\ncreated: %s\nspec: -\nplan: -\n---\n\n# Task\n\n## Task Ground Rules\n\n## Task Decisions\n\n## Open Questions\n\n## Agent Notes\n\n## Continue Point\n\n## Sessions\n\n## Close-out\n' "$k" "$k" "$st" > "$M12/$R/$k.md"
done
# fx13: an older copy stamped ahead of the clock against a later file, neither here
mk "$W/fx13" || exit 1
M13="$W/fx13/main"; K13=2026-08-03-capped
git -C "$M13" worktree add -q -b task/e1 "$W/fx13/E1" main; git -C "$M13" worktree add -q -b task/e2 "$W/fx13/E2" main
T "$W/fx13/E1" new "Capped task" --key "$K13"
mkdir -p "$W/fx13/E2/$R"
LC_ALL=C awk -v d="$D" -v t="$TD" '{ print } /^## Task Ground Rules$/ { print "- R1 " d " " t " " d " user " d " written on e2" }' "$W/fx13/E1/$R/$K13.md" > "$W/fx13/E2/$R/$K13.md"
LC_ALL=C awk -v s="$LATER" -v d="$D" '{ print } /^### task\/e1$/ { getline; print "- " s " " d " stamped ahead of the clock " d " checkpoint: -" }' "$W/fx13/E1/$R/$K13.md" > "$W/x" && cp "$W/x" "$W/fx13/E1/$R/$K13.md"
touch -t 202001010000 "$W/fx13/E1/$R/$K13.md"
# fx14: a task branch ahead of the base's copy and the merged parent's
mk "$W/fx14" || exit 1
M14="$W/fx14/main"; K14=2026-08-04-older
T "$M14" new "Older" --key "$K14"; T "$M14" rule "R1 base"
git -C "$M14" worktree add -q -b task/p1 "$W/fx14/P1" main
T "$M14" attach --task "$K14" --worktree "$W/fx14/P1"; git -C "$W/fx14/P1" add -A; git -C "$W/fx14/P1" commit -qm attach
git -C "$M14" merge -q --no-ff -m "merge p1" task/p1
git -C "$M14" worktree add -q -b task/p2 "$W/fx14/P2" main
T "$W/fx14/P2" rule --task "$K14" "R2 on p2"; T "$W/fx14/P2" decide --task "$K14" "D1 on p2"
# fx15 (R1-19b): a lossy merge commit, a record to compact, two copies to merge; a decision held
# twice, one line renumbered and one homed AD-12; the rest of Default_Ignorable; two worktree
# copies with mtimes ahead of the clock
mk "$W/fx15" || exit 1
M15="$W/fx15/main"; K15=2026-09-01-merged
T "$M15" new "Merged" --key "$K15"; T "$M15" rule "R1 base"
git -C "$M15" worktree add -q -b task/a "$W/fx15/A" main
T "$M15" attach --task "$K15" --worktree "$W/fx15/A"; git -C "$W/fx15/A" add -A; git -C "$W/fx15/A" commit -qm attach
git -C "$M15" merge -q --no-ff -m "merge attach" task/a
git -C "$M15" worktree add -q -b task/b "$W/fx15/B" main
T "$W/fx15/B" attach --task "$K15"; git -C "$W/fx15/B" add -A; git -C "$W/fx15/B" commit -qm attach
T "$W/fx15/A" rule "R2 on a"; git -C "$W/fx15/A" commit -qam a
T "$W/fx15/B" rule "R3 on b"; git -C "$W/fx15/B" commit -qam b
git -C "$M15" merge -q --no-ff -m "merge a" task/a
git -C "$M15" merge -q --no-ff -m "merge b" task/b > /dev/null 2>&1
git -C "$M15" show "task/b:$R/$K15.md" > "$M15/$R/$K15.md"
git -C "$M15" add -A && git -C "$M15" commit -qm "merge b (a host UI dropped R2)"
F15="$W/fx15/A/$R/$K15.md"
LC_ALL=C awk -v d="$D" -v m="$M_" -v a="$AR" '{ print } /^## Task Ground Rules$/ { print "- ~~R9 " d " 2025-01-02 " d " user " d " an old rule~~ " m " lifted 2025-01-03: long ago" }
  /^## Task Decisions$/ { print "- D5 " d " 2026-09-01 " d " user " d " one parser " a " task (renumbered from D2 on 2026-09-02)"; print "- D5 " d " 2026-09-01 " d " agent " d " one parser " a " AD-12" }' "$F15" > "$W/x" && cp "$W/x" "$F15"
F15B="$W/fx15/B/$R/$K15.md"
LC_ALL=C awk -v d="$D" '{ print } /^## Agent Notes$/ { print "- N1 " d " 2026-09-01 " d " agent " d " cgj a\315\217b fill \343\205\244 half \357\276\240 khmer \341\236\264 mvs \341\240\213 inv \342\201\245 spec \357\277\260 short \360\233\262\240 music \360\235\205\263 tag \363\240\202\200 vs \363\240\207\260 end" }' "$F15B" > "$W/x" && cp "$W/x" "$F15B"
git -C "$M15" worktree add -q -b task/f1 "$W/fx15/F1" main~1; git -C "$M15" worktree add -q -b task/f2 "$W/fx15/F2" main~1
mkdir -p "$W/fx15/F1/$R" "$W/fx15/F2/$R"
T "$W/fx15/F1" new "Future mtimes" --key 2026-09-03-future
cp "$W/fx15/F1/$R/2026-09-03-future.md" "$W/fx15/F2/$R/"
LC_ALL=C awk -v d="$D" -v t="$TD" '{ print } /^## Task Ground Rules$/ { print "- R1 " d " " t " " d " user " d " only in f2" }' "$W/fx15/F1/$R/2026-09-03-future.md" > "$W/fx15/F2/$R/2026-09-03-future.md"
LC_ALL=C awk -v d="$D" -v t="$TD" '{ print } /^## Task Ground Rules$/ { print "- R1 " d " " t " " d " user " d " only in f1" }' "$W/fx15/F1/$R/2026-09-03-future.md" > "$W/x" && cp "$W/x" "$W/fx15/F1/$R/2026-09-03-future.md"
FIRST="$(git -C "$M15" worktree list --porcelain | sed -n 's/^worktree //p' | grep '/fx15/F[12]$' | sed -n 1p)"
SECOND="$(git -C "$M15" worktree list --porcelain | sed -n 's/^worktree //p' | grep '/fx15/F[12]$' | sed -n 2p)"
touch -t 209801010000 "$FIRST/$R/2026-09-03-future.md"; touch -t 209901010000 "$SECOND/$R/2026-09-03-future.md"
# fx16 (R1-19b fix round 1): a record only on two refs of one date, tips in 2098 (zz) and 2099 (aa);
# a status holding a tab; frontmatter lines whose colon a combining mark follows (U+0301)
mk "$W/fx16" || exit 1
M16="$W/fx16/main"
T "$M16" new "Ref ties" --key 2026-09-04-refs
git -C "$M16" add -A && git -C "$M16" commit -qm "docs(memory): record"
for b in zz aa; do
  git -C "$M16" checkout -q -b "$b" main
  LC_ALL=C awk -v d="$D" -v b="$b" '{ print } /^## Task Ground Rules$/ { print "- R1 " d " 2026-09-04 " d " user " d " only on " b }' "$M16/$R/2026-09-04-refs.md" > "$W/x" && cp "$W/x" "$M16/$R/2026-09-04-refs.md"
  git -C "$M16" add -A
  if [ "$b" = zz ]; then GIT_COMMITTER_DATE="2098-01-01T00:00:00Z" git -C "$M16" commit -qm "$b"; else GIT_COMMITTER_DATE="2099-01-01T00:00:00Z" git -C "$M16" commit -qm "$b"; fi
done
git -C "$M16" checkout -q main; git -C "$M16" rm -q "$R/2026-09-04-refs.md"; git -C "$M16" commit -qm "docs(memory): off main"
T "$M16" new "Tab fields" --key 2026-09-05-tabs
LC_ALL=C sed "s/^status: active\$/status: act$(printf '\t')ive/" "$M16/$R/2026-09-05-tabs.md" > "$W/x" && cp "$W/x" "$M16/$R/2026-09-05-tabs.md"
T "$M16" new "Accent" --key 2026-09-06-accent
LC_ALL=C sed -e "s/^title: Accent\$/title:$(printf '\314\201') Accent/" -e "s/^created: /created:$(printf '\314\201') /" "$M16/$R/2026-09-06-accent.md" > "$W/x" && cp "$W/x" "$M16/$R/2026-09-06-accent.md"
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
    Has '...and names team key --detect, then team key --write <key>' $s.Err 'choose a key with the user (team key --detect proposes two), then run team key --write <key>'

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_list_equals_bash_list'
    $s = Compare-Twins 'list (worktrees and refs)' @('-C', $M, 'task', 'list')
    Has '...the twin task, from its newest copy' $s.Out ($K + ' ')
    [void](Compare-Twins 'list --mine' @('-C', $M, 'task', 'list', '--mine'))
    [void](Compare-Twins 'list on a remote-tracking ref' @('-C', (Join-Path $work 'fx4/main'), 'task', 'list'))
    [void](Compare-Twins 'list --mine without a dev key (exit 3)' @('-C', (Join-Path $work 'fx2/main'), 'task', 'list', '--mine'))
    [void](Compare-Twins 'list --legacy-pending (bash for both)' @('-C', $M, 'task', 'list', '--legacy-pending'))

    # ------------------------------------------------------------------------------------------
    Write-Host '== t_ps_read_view_equals_bash (R1-19 review)'
    $P2 = Join-Path $work 'fx5/P2'
    foreach ($mo in @('', '--rules', '--decisions', '--open-items', '--payload', '--json')) {
        $a = @('-C', $P2, 'task', 'show'); if ($mo) { $a += $mo }
        $s = Compare-Twins ('this checkout''s copy and the notices of the others, show ' + $mo) $a
    }
    [void](Compare-Twins 'this checkout''s copy, show --copies' @('-C', $P2, 'task', 'show', '--copies'))
    $s = Invoke-Sh @('-C', $P2, 'task', 'show', '--rules')
    Has '...one ID with two meanings: this copy''s' $s.Out 'meaning on p2'
    Has '...the other named' $s.Err 'R9 means something else there: "meaning on p1"'
    Has '...the accept-both notice' $s.Err 'R3 appear more than once in this checkout''s copy'
    Has '...the home notice' $s.Err 'D1 homed there as AD-7'
    Has '...the other-task notice' $s.Err 'another task has this key (its created differs)'
    Has '...the future-stamp notice' $s.Err 'holds a stamp in the future (2062-01-01T00:00:00Z)'
    [void](Compare-Twins 'the read view from the base (--task, a copy here)' @('-C', (Join-Path $work 'fx5/main'), 'task', 'show', '--task', '2026-02-01-union', '--payload'))
    [void](Compare-Twins 'the read view from a checkout without a copy (--task)' @('-C', (Join-Path $work 'fx6/main'), 'task', 'show', '--task', '2026-03-01-stack', '--json'))
    $s = Compare-Twins 'invalid UTF-8 in a record reads as U+FFFD in both twins' @('-C', $P2, 'task', 'show', '--open-items')
    Has '...one per invalid run' $s.Out ('bytes ' + [string][char]0xFFFD + ' and ' + [string][char]0xFFFD + ' cut')
    [void](Compare-Twins 'a repeated frontmatter key reads the first time (another task''s copy, read here)' @('-C', (Join-Path $work 'fx5/O'), 'task', 'show', '--task', '2026-02-01-union', '--json'))
    $s = Compare-Twins 'a stacked branch: the record whose branch it is stacked on resolves (rule 1b)' @('-C', (Join-Path $work 'fx6/B'), 'task', 'show', '--rules')
    Same '...exit 0' 0 $s.Code
    $s = Compare-Twins 'two records continue the branches below a stacked branch: exit 3' @('-C', (Join-Path $work 'fx6/C'), 'task', 'show')
    Same '...exit 3' 3 $s.Code
    Has '...naming both' $s.Err 'branch task/c is stacked on a branch that records of yours continue: 2026-03-01-stack, 2026-03-02-stack'
    [void](Compare-Twins '-C after task: a usage error (bash for both)' @('-C', $P2, 'task', 'show', '-C', $P2))
    $M7 = Join-Path $work 'fx7/main'
    $s = Compare-Twins 'list over the cap: the --skip marker' @('-C', $M7, 'task', 'list')
    Has '...it names --skip' $s.Out 'task list --skip '
    [void](Compare-Twins 'list --skip 40' @('-C', $M7, 'task', 'list', '--skip', '40'))
    [void](Compare-Twins 'list --status done' @('-C', $M7, 'task', 'list', '--status', 'done'))
    [void](Compare-Twins 'list --mine --status active --skip 10' @('-C', $M7, 'task', 'list', '--mine', '--status', 'active', '--skip', '10'))
    [void](Compare-Twins 'list --status bogus (bash for both)' @('-C', $M7, 'task', 'list', '--status', 'bogus'))
    [void](Compare-Twins 'list with the read view fixture''s copies' @('-C', $P2, 'task', 'list'))

    Write-Host '== t_ps_copies_equal_bash (R1-19 review 2)'
    $A8 = Join-Path $work 'fx8/A'; $K8 = '2026-04-01-featx'
    foreach ($mo in @('', '--rules', '--decisions', '--open-items', '--handoff-block', '--payload', '--json', '--copies')) {
        $a = @('-C', $A8, 'task', 'show'); if ($mo) { $a += $mo }
        $s = Compare-Twins ('the abandoned branch is information only, show ' + $mo) $a
    }
    $s = Invoke-Sh @('-C', $A8, 'task', 'show', '--payload')
    Has '...R1 in force on feat-a' $s.Out ('- R1 ' + [char]0x00B7)
    Has '...feat-x named' $s.Err ('notice: record ' + $K8 + ': on origin/feat-x: R1 lifted there')
    Has '...R2 confirmed there' $s.Err ('notice: record ' + $K8 + ': on origin/feat-x: R2 confirmed there')
    Has '...D1 superseded there' $s.Err ('notice: record ' + $K8 + ': on origin/feat-x: D1 superseded there by D2')
    Has '...over ten differences: the +N more notice' $s.Err ('notice: record ' + $K8 + ': +2 more ' + [char]0x2014 + ' task show --task ' + $K8 + ' --copies')
    Has '...D1 read field by field' $s.Out ('D1 keep the cache ' + [char]0x2192 + ' AD-9')
    Has '...N7 with two meanings' $s.Err 'N7: different entries share one ID in this checkout''s copy; each is shown'
    foreach ($mo in @('--payload', '--copies', '')) {
        $a = @('-C', (Join-Path $work 'fx8/main'), 'task', 'show', '--task', $K8); if ($mo) { $a += $mo }
        $s = Compare-Twins ('a checkout without a copy: the newest, show ' + $mo) $a
    }
    Has '...it says so' $s.Err 'this checkout has no copy; reading the copy on '
    $s = Compare-Twins 'which record: a record made before any branch in another worktree beside rule 1b (exit 3)' @('-C', (Join-Path $work 'fx9/Q'), 'task', 'show')
    Has '...both kinds named' $s.Err ('(2026-05-02-child (worktree ' + (P (Join-Path $work 'fx9/main')) + '))')
    $s = Compare-Twins 'which record: a closed record with this branch''s block (exit 3, N7)' @('-C', (Join-Path $work 'fx9/DN'), 'task', 'show', '--rules')
    Has '...naming it and --task' $s.Err 'Pass --task 2026-05-03-done to read it'
    [void](Compare-Twins 'which record: the stacked branch''s parent, its own block (rule 1)' @('-C', (Join-Path $work 'fx9/P'), 'task', 'show', '--json'))

    Write-Host '== t_ps_sanitized_and_tiers_equal_bash (R1-19 review 3)'
    $M10 = Join-Path $work 'fx10/main'
    foreach ($mo in @('', '--rules', '--decisions', '--open-items', '--handoff-block', '--payload', '--json', '--copies')) {
        $a = @('-C', $M10, 'task', 'show'); if ($mo) { $a += $mo }
        $s = Compare-Twins ('controls, bidi marks and secret shapes print sanitized, show ' + $mo) $a
    }
    $s = Invoke-Sh @('-C', $M10, 'task', 'show', '--payload')
    Has '...a bidi control as ?' $s.Out 'bidi ? over, c1 ? and ? ? marks'
    Has '...secrets redacted' $s.Out 'password=[redacted] then Bearer [redacted]'
    Has '...plain UTF-8 kept' $s.Out ('R1 plain ' + [string][char]0x00F6 + 'l' + [string][char]0x00E7 + [string][char]0x00FC + 'm')
    [void](Compare-Twins 'list over a sanitized title' @('-C', $M10, 'task', 'list'))
    $M11 = Join-Path $work 'fx11/main'
    foreach ($mo in @('--payload', '--json', '--rules', '--copies', '')) {
        $a = @('-C', $M11, 'task', 'show', '--task', '2026-07-01-tiers'); if ($mo) { $a += $mo }
        $s = Compare-Twins ('tier 2: a base over a newer unmerged copy, show ' + $mo) $a
        $a = @('-C', (Join-Path $work 'fx11/Z'), 'task', 'show', '--task', '2026-07-02-ptier'); if ($mo) { $a += $mo }
        [void](Compare-Twins ('tier 3: a branch in this history over a newer unmerged copy, show ' + $mo) $a)
        $a = @('-C', $M11, 'task', 'show', '--task', '2026-07-03-dates'); if ($mo) { $a += $mo }
        [void](Compare-Twins ('one day, two worktrees: the later file, show ' + $mo) $a)
        $a = @('-C', $M11, 'task', 'show', '--task', '2026-07-04-ltier'); if ($mo) { $a += $mo }
        [void](Compare-Twins ('tier 4: a local branch over a newer pushed copy, show ' + $mo) $a)
    }
    $s = Invoke-Sh @('-C', $M11, 'task', 'show', '--task', '2026-07-01-tiers', '--payload')
    Has '...TASK_SOURCE: the base' $s.Out 'TASK_SOURCE: origin/main (this checkout has no copy; copies differ '
    $s = Invoke-Ps @('-C', $M11, 'task', 'show', '--task', '2026-07-04-ltier', '--payload')
    Has '...TASK_SOURCE: my local branch' $s.Out 'TASK_SOURCE: task/l (this checkout has no copy; '
    [void](tgit -C $M11 config sumela.devKey someone-else)
    $s = Compare-Twins 'tier 4: a teammate''s record, their branch once checked out here' @('-C', $M11, 'task', 'show', '--task', '2026-07-04-ltier', '--payload')
    Has '...what they pushed since binds' $s.Out 'TASK_SOURCE: origin/chore/x (this checkout has no copy; '
    [void](tgit -C $M11 config sumela.devKey dev-one)
    $s = Invoke-Sh @('-C', $M11, 'task', 'show', '--task', '2026-07-03-dates', '--payload')
    Has '...the later file binds' $s.Out 'written later the same day'

    Write-Host '== t_ps_review4_equals_bash (R1-19 review 4)'
    $M12 = Join-Path $work 'fx12/main'
    foreach ($mo in @('', '--open-items', '--payload', '--json', '--copies')) {
        $a = @('-C', $M12, 'task', 'show', '--task', '2026-08-01-invisible'); if ($mo) { $a += $mo }
        [void](Compare-Twins ('invisible characters print as ?, emoji kept, show ' + $mo) $a)
    }
    $s = Invoke-Sh @('-C', $M12, 'task', 'show', '--task', '2026-08-01-invisible', '--open-items')
    Has '...each invisible character as ?' $s.Out 'zw?sp, tag ?, bom?, vs ??, mvs ?, ann ?x'
    $emo = 'family ' + [char]::ConvertFromUtf32(0x1F468) + [string][char]0x200D + [char]::ConvertFromUtf32(0x1F469) + ', flag ' + [char]::ConvertFromUtf32(0x1F1F9) + [char]::ConvertFromUtf32(0x1F1F7) + ', heart ' + [string][char]0x2764 + [string][char]0xFE0F
    Has '...an emoji sequence, a flag and one VS16 kept' $s.Out $emo
    Has '...ZWNJ and a soft hyphen kept' $s.Out ('co' + [string][char]0x00AD + 'op')
    Has '...no false redaction' $s.Out 'use Bearer authentication, MAX_TOKEN=4096, pwd: /src/v2'
    $s = Compare-Twins 'list: stamps ahead of the clock rank as now, then by key' @('-C', $M12, 'task', 'list')
    $ia = $s.Out.IndexOf('2026-08-02-aa-ahead', [StringComparison]::Ordinal); $iz = $s.Out.IndexOf('2026-08-02-zz-ahead', [StringComparison]::Ordinal)
    if (($ia -ge 0) -and ($iz -gt $ia)) { Ok '...aa before zz' } else { Bad "...aa before zz ($ia, $iz)" }
    $M13 = Join-Path $work 'fx13/main'
    foreach ($mo in @('--rules', '--payload', '--copies')) {
        [void](Compare-Twins ('a stamp ahead of the clock never wins a no-copy read, show ' + $mo) @('-C', $M13, 'task', 'show', '--task', '2026-08-03-capped', $mo))
    }
    $s = Invoke-Sh @('-C', $M13, 'task', 'show', '--task', '2026-08-03-capped', '--rules')
    Has '...the later file binds' $s.Out 'written on e2'
    $p = Invoke-Ps @('-C', $M13, 'task', 'show', '--task', '2026-08-03-capped', '--rules')
    Has '...in pwsh too' $p.Out 'written on e2'
    $M8 = Join-Path $work 'fx8/main'
    foreach ($mo in @('--payload', '--open-items', '--copies', '--json')) {
        [void](Compare-Twins ('show --copy origin/feat-x binds it, ' + $mo) @('-C', $M8, 'task', 'show', '--task', $K8, '--copy', 'origin/feat-x', $mo))
    }
    $s = Invoke-Sh @('-C', $M8, 'task', 'show', '--task', $K8, '--copy', 'origin/feat-x', '--payload')
    Has '...TASK_SOURCE: chosen with --copy' $s.Out 'TASK_SOURCE: origin/feat-x (chosen with --copy)'
    $s = Invoke-Sh @('-C', $M8, 'task', 'show', '--task', $K8, '--payload')
    Has 'a no-copy read: TASK_SOURCE says the copies differ' $s.Out ('; copies differ ' + [string][char]0x2014 + ' choose with --copy)')
    Has '...both ways: what the copy shown holds that a copy lacks' $s.Err 'only in the copy shown'
    [void](Compare-Twins 'show --copy naming no copy (exit 3)' @('-C', $M8, 'task', 'show', '--task', $K8, '--copy', 'origin/nowhere'))
    [void](Compare-Twins 'show --open-items: the (copies: ...) line' @('-C', $M8, 'task', 'show', '--task', $K8, '--open-items'))

    Write-Host '== t_ps_older_copies_are_quiet (R1-19 review 5)'
    $P14 = Join-Path $work 'fx14/P2'; $K14 = '2026-08-04-older'
    foreach ($mo in @('--payload', '--rules', '--handoff-block', '--open-items', '--json', '--copies')) {
        $s = Compare-Twins ('this checkout ahead of the older copies, show ' + $mo) @('-C', $P14, 'task', 'show', '--task', $K14, $mo)
        if ($s.Out.IndexOf('(copies:', [StringComparison]::Ordinal) -lt 0) { Ok ('...no (copies: ...) line in ' + $mo) } else { Bad ('...no (copies: ...) line in ' + $mo + ': ' + $s.Out) }
        if ($s.Err.IndexOf('only in the copy shown', [StringComparison]::Ordinal) -lt 0) { Ok '...no notice of what only this copy holds' } else { Bad ('...no notice of what only this copy holds: ' + $s.Err) }
    }
    $s = Invoke-Sh @('-C', $P14, 'task', 'show', '--task', $K14, '--payload')
    Has '...TASK_COPIES: None' $s.Out 'TASK_COPIES: None'
    $s = Invoke-Sh @('-C', $P14, 'task', 'show', '--task', $K14, '--json')
    Has '...--json: copy_differences 0' $s.Out '"copy_differences": 0,'
    $M14 = Join-Path $work 'fx14/main'
    $a = @('-C', $M14, 'task', 'show', '--task', $K14, '--copy', ('worktree ' + (P $P14)), '--payload')
    $s = Compare-Twins 'the same copy read from main (not this checkout''s): both ways' $a
    Has '...R2 only in the copy shown' $s.Err 'R2 only in the copy shown'
    Has '...counted in TASK_COPIES' $s.Out 'TASK_COPIES: 2 differences on '

    Write-Host '== t_ps_r1_19b_reads_equal_bash (R1-19b: round 5, the renumbering suffix)'
    $M15 = Join-Path $work 'fx15/main'; $K15 = '2026-09-01-merged'
    $A15 = Join-Path $work 'fx15/A'; $B15 = Join-Path $work 'fx15/B'
    foreach ($mo in @('', '--decisions', '--open-items', '--json', '--copies')) {
        $a = @('-C', $A15, 'task', 'show', '--task', $K15); if ($mo) { $a += $mo }
        [void](Compare-Twins ('a decision twice, renumbered and homed AD-12, show ' + $mo) $a)
    }
    $s = Invoke-Sh @('-C', $A15, 'task', 'show', '--task', $K15, '--decisions')
    Has '...one line: the user''s, the promoted home before the renumbering suffix' $s.Out ('- D5 ' + [string][char]0x00B7 + ' 2026-09-01 ' + [string][char]0x00B7 + ' user ' + [string][char]0x00B7 + ' one parser ' + [string][char]0x2192 + ' AD-12 (renumbered from D2 on 2026-09-02)')
    foreach ($mo in @('', '--open-items', '--json', '--copies')) {
        $a = @('-C', $B15, 'task', 'show', '--task', $K15); if ($mo) { $a += $mo }
        [void](Compare-Twins ('the rest of Default_Ignorable as ?, show ' + $mo) $a)
    }
    $s = Invoke-Sh @('-C', $B15, 'task', 'show', '--task', $K15, '--open-items')
    Has '...each one ?' $s.Out 'cgj a?b fill ? half ? khmer ? mvs ? inv ? spec ? short ? music ? tag ? vs ? end'
    foreach ($mo in @('--decisions', '--rules')) {
        [void](Compare-Twins ('--decisions and --rules end with the (copies: ...) line where a difference exists, ' + $mo) @('-C', $M15, 'task', 'show', '--task', $K15, $mo))
    }
    $s = Invoke-Sh @('-C', $M15, 'task', 'show', '--task', $K15, '--decisions')
    Has '...--decisions: the (copies: ...) line' $s.Out '(copies: '
    foreach ($mo in @('--payload', '--rules')) {
        [void](Compare-Twins ('two worktree copies, mtimes in 2098 and 2099: both count as now, show ' + $mo) @('-C', $M15, 'task', 'show', '--task', '2026-09-03-future', $mo))
    }

    Write-Host '== t_ps_r1_19b_fix_round_1_reads_equal_bash (R1-19b D12)'
    $M16 = Join-Path $work 'fx16/main'
    foreach ($mo in @('--payload', '--rules')) {
        [void](Compare-Twins ('two refs of one date, tips in 2098 and 2099: the smaller refname, show ' + $mo) @('-C', $M16, 'task', 'show', '--task', '2026-09-04-refs', $mo))
    }
    $s = Invoke-Sh @('-C', $M16, 'task', 'show', '--task', '2026-09-04-refs', '--payload')
    Has '...the copy on aa (the smaller refname, not the later tip)' $s.Out 'TASK_SOURCE: aa ('
    $r = Invoke-BashText ('git -C ' + (P $M16) + ' branch -m aa zzz')
    Same '...renamed past the other' 0 $r.Code
    [void](Compare-Twins 'the same refs, aa renamed zzz: show --payload' @('-C', $M16, 'task', 'show', '--task', '2026-09-04-refs', '--payload'))
    $s = Invoke-Sh @('-C', $M16, 'task', 'show', '--task', '2026-09-04-refs', '--payload')
    Has '...now the copy on zz' $s.Out 'TASK_SOURCE: zz ('
    [void](Compare-Twins 'a status holding a tab, a colon a combining mark follows: task list' @('-C', $M16, 'task', 'list'))
    $s = Invoke-Sh @('-C', $M16, 'task', 'list')
    Has '...the tab prints as ?, the columns in place' $s.Out ('2026-09-05-tabs ' + [string][char]0x00B7 + ' act?ive ' + [string][char]0x00B7 + ' dev-one ')
    foreach ($mo in @('', '--payload', '--json')) {
        $a = @('-C', $M16, 'task', 'show', '--task', '2026-09-06-accent'); if ($mo) { $a += $mo }
        [void](Compare-Twins ('title: and created: with U+0301 after the colon (an ordinal IndexOf), show ' + $mo) $a)
    }

    Write-Host '== t_ps_r1_19b_verbs_run_through_bash (R1-19b)'
    $s = Compare-Twins 'task verify-merge HEAD (read-only, run by Git Bash for both)' @('-C', $M15, 'task', 'verify-merge', 'HEAD')
    Has '...names the loss' $s.Out ('record ' + $K15 + ' lost R2 in ')
    [void](Compare-Twins 'task verify-merge over a range' @('-C', $M15, 'task', 'verify-merge', 'HEAD~3..HEAD'))
    [void](Compare-Twins 'task merge naming no form (exit 2)' @('-C', $M15, 'task', 'merge'))
    [void](Compare-Twins 'task import-legacy --scan' @('-C', $M15, 'task', 'import-legacy', '--scan'))
    [void](Compare-Twins 'task list --legacy-pending' @('-C', $M15, 'task', 'list', '--legacy-pending'))
    $p = Invoke-Ps @('-C', $M15, 'task', 'merge', '--repair', $K15)
    Same 'task merge --repair from PowerShell: exit 0' 0 $p.Code
    Has '...R2 is back in the working tree' ([IO.File]::ReadAllText((Join-Path $M15 ('docs/second-brain/wiki/_tasks/' + $K15 + '.md')), $utf8)) 'R2 on a'
    $p = Invoke-Ps @('-C', $A15, 'task', 'merge', '--task', $K15, '--from', 'task/b')
    Same 'task merge --task --from from PowerShell: exit 0' 0 $p.Code
    Has '...R3 came in' ([IO.File]::ReadAllText((Join-Path $A15 ('docs/second-brain/wiki/_tasks/' + $K15 + '.md')), $utf8)) 'R3 on b'
    $p = Invoke-Ps @('-C', $A15, 'task', 'compact', $K15)
    Same 'task compact from PowerShell: exit 0' 0 $p.Code
    Has '...the stub' ([IO.File]::ReadAllText((Join-Path $A15 ('docs/second-brain/wiki/_tasks/' + $K15 + '.md')), $utf8)) ('- ~~R9~~ ' + [string][char]0x2192 + ' archive/tasks/' + $K15 + '-1.md')
    if ([IO.File]::Exists((Join-Path $A15 ('docs/second-brain/wiki/archive/tasks/' + $K15 + '-1.md')))) { Ok '...the archive' } else { Bad '...the archive' }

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
